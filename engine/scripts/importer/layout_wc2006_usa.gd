class_name LayoutWc2006Usa
## Ultimate Masters: WCT 2006 (USA), game code BY6E. Port of
## tools/importer/layouts/wc2006_usa.py; offsets and encodings are documented in
## tools/importer/layouts/wc2006_usa.md.

const N_RECORDS := 2098             # record 0 is a placeholder, the last 17 are tokens
const LANG_EN := 1                  # column order: ja, en, de, fr, it, es

const NAME_POOL := 0x15BB594
const NAME_OFFSETS := 0x15F3A5C     # u32[N_RECORDS][6]
const TEXT_POOL := 0x15FFF0C
const TEXT_OFFSETS := 0x180A508     # u32[N_RECORDS][6]
const STATS := 0x18169B8            # 22-byte records (11 x u16)
const PASSCODES := 0x15B94CC        # u32[N_RECORDS], obfuscated
const ART_INDEX := 0x15B5C00        # u16[card_id * 2 + region]
const ART_PALETTES := 0x4C76C0      # 64 BGR555 colors per picture
const ART_TILES := 0x510640         # 80x80, 6 bits per pixel
const ART_SIZE := 80
@warning_ignore("integer_division")
const ART_BYTES := ART_SIZE * ART_SIZE * 6 / 8
const UI_OFFSETS := 0xF40           # u32[1642][6]
const UI_POOL := 0x1DB9C10
const PACK_TABLE := 0x1E5E2E8       # 51 x 16 bytes
const PACK_COUNT := 51
const PACK_STRING_DELTA := -5910    # pack name id -> UI string row
const BANLIST_TABLE := 0x1E5F6CC    # 10 x {u32 pointer, u32 count}

const ATTRIBUTES := {1: "light", 2: "dark", 3: "water", 4: "fire", 5: "earth", 6: "wind", 7: "divine"}
## Race id - 1 -> name.
const RACES: Array[String] = [
	"dragon", "zombie", "fiend", "pyro", "sea_serpent", "rock", "machine", "fish",
	"dinosaur", "insect", "beast", "beast_warrior", "plant", "aqua", "warrior",
	"winged_beast", "fairy", "spellcaster", "thunder", "reptile", "divine_beast"]
const KIND_MONSTER := {
	0: ["normal"], 1: ["effect"], 2: ["fusion"], 3: ["fusion", "effect"], 4: ["ritual"],
	5: ["ritual", "effect"], 6: ["toon", "effect"], 7: ["spirit", "effect"], 8: ["union", "effect"],
}
const KIND_TOKEN := 9
const KIND_SPELL := 13
const KIND_TRAP := 14
const SPELL_TYPES := {0: "normal", 2: "field", 3: "equip", 4: "continuous", 5: "quick", 6: "ritual"}
const TRAP_TYPES := {0: "normal", 1: "counter", 4: "continuous"}
const RARITIES := {0x00: "common", 0x04: "secret", 0x08: "ultra", 0x0C: "super", 0x10: "rare"}
const UNKNOWN_STAT := 0xFFFF        # printed as "?"
## Position in the game's banlist table. 4..9 follow the six dated list names in
## the UI strings; 0..3 are unidentified lists without forbidden cards.
const BANLIST_IDS: Array[String] = ["unnamed_0", "unnamed_1", "unnamed_2", "unnamed_3",
	"2003_01", "2003_09", "2004_03", "2004_09", "2005_03", "2005_09"]


static func _cstr(data: PackedByteArray, off: int) -> String:
	return GbaData.cp1252(data.slice(off, GbaData.cstr_end(data, off, data.size())))


static func _localized(data: PackedByteArray, pool: int, table: int, row: int) -> String:
	return _cstr(data, pool + data.decode_u32(table + 24 * row + 4 * LANG_EN))


## "@4" + one byte introduces a list bullet; other "@<digit>" are color codes.
static func _clean_text(text: String, bullet: RegEx, color: RegEx) -> String:
	if not text.contains("@"):
		return text
	return color.sub(bullet.sub(text, "- ", true), "", true)


## The card's password, or 0 for placeholder and token entries.
static func passcode(data: PackedByteArray, card_id: int) -> int:
	var key := (((card_id * 0x343FD + 0x269EC3) & 0xFFFFFFFF) >> 16) | 0x9EC30000
	return GbaData.bcd_to_int(data.decode_u32(PASSCODES + 4 * card_id) ^ key)


## Picture number of a card's art, or -1 if it has none.
static func _picture(data: PackedByteArray, card_id: int) -> int:
	var picture := data.decode_u16(ART_INDEX + 2 * (card_id * 2 + 1))  # 1 = non-Japanese art
	return -1 if picture == 0xFFFF else picture


## `ref` is a value of extract()'s "art" dictionary (here the picture number).
static func card_art(data: PackedByteArray, ref: int) -> Image:
	return GbaData.tiled_6bpp_image(data, ART_TILES + ART_BYTES * ref,
		ART_PALETTES + 128 * ref, ART_SIZE, ART_SIZE)


static func _card(data: PackedByteArray, card_id: int, code: int, text: String) -> Dictionary:
	var rec := STATS + 22 * card_id
	var atk := data.decode_u16(rec + 6)
	var dfn := data.decode_u16(rec + 8)
	var kind := data.decode_u16(rec + 16)
	var sub := data.decode_u16(rec + 18)
	var card := {
		"id": str(code),
		"passcode": code,
		"name": _localized(data, NAME_POOL, NAME_OFFSETS, card_id),
		"kind": "monster",
		"text": text,
		"rarity": "common",
		"market_value": 0,
	}
	if kind == KIND_SPELL:
		card["kind"] = "spell"
		card["spell_type"] = SPELL_TYPES[sub]
	elif kind == KIND_TRAP:
		card["kind"] = "trap"
		card["trap_type"] = TRAP_TYPES[sub]
	else:
		var types: Array = KIND_MONSTER[kind].duplicate()
		if text.begins_with("FLIP:"):
			types.append("flip")
		card["monster_types"] = types
		card["attribute"] = ATTRIBUTES[data.decode_u16(rec + 14)]
		card["race"] = RACES[data.decode_u16(rec + 12) - 1]
		card["level"] = data.decode_u16(rec + 10)
		card["atk"] = 0 if atk == UNKNOWN_STAT else atk
		card["def"] = 0 if dfn == UNKNOWN_STAT else dfn
	return card


## The last six packs have no card list; the game filters the whole pool.
static func _in_category(pack: int, card: Dictionary) -> bool:
	var types: Array = card.get("monster_types", [])
	match pack:
		45:
			return types.size() == 1 and types[0] == "normal"
		46:
			return types.has("effect")
		47:
			return types.has("fusion")
		48:
			return card["kind"] == "trap"
		49:
			return card["kind"] == "spell"
		50:
			return true
	push_error("LayoutWc2006Usa: pack %d has no card list" % pack)
	return false


## `ids` maps database id -> pack card id. Sets card rarity from the first set listing it.
static func _boosters(data: PackedByteArray, ids: Dictionary, cards: Dictionary) -> Array:
	var boosters: Array = []
	var rated := {}
	for i in PACK_COUNT:
		var entry := PACK_TABLE + 16 * i
		var price := data.decode_u16(entry)
		var per_pack := data.decode_u16(entry + 2)
		var total := data.decode_u16(entry + 4)
		var name_id := data.decode_u16(entry + 6)
		var listing := GbaData.ptr(data, entry + 12)
		@warning_ignore("integer_division")
		var booster := {
			"id": "wc2006_%02d" % i,
			"name": _localized(data, UI_POOL, UI_OFFSETS, name_id + PACK_STRING_DELTA),
			"msrp": price,
			"wholesale": price * 3 / 5,  # not in the ROM; shop-sim default
			"cards_per_pack": per_pack,
			# Slot odds are not mapped in the ROM; these are shop-sim defaults.
			"slots": [
				{"count": per_pack - 1, "pool": "common"},
				{"count": 1, "weights": {"rare": 70, "super": 20, "ultra": 9, "secret": 1}},
			],
		}
		if listing < 0:
			var filtered: Array = []
			for key in cards:
				if _in_category(i, cards[key]):
					filtered.append(key)
			booster["cards"] = filtered
			boosters.append(booster)
			continue
		var members: Array = []
		var rarities := {}
		for n in total:
			var code := data.decode_u16(listing + 4 * n + 2)
			var card_id: String = ids.get(data.decode_u16(listing + 4 * n), "")
			# 0x05 is an extra alternate-art pull of a card listed again at 0x08.
			if card_id == "" or code == 0x05:
				continue
			var rarity: String = RARITIES[code]
			if not rarities.has(card_id):
				members.append(card_id)
				rarities[card_id] = rarity
			if not rated.has(card_id):
				cards[card_id]["rarity"] = rarity
				rated[card_id] = true
		booster["cards"] = members
		booster["card_rarities"] = rarities  # rarity within this set
		boosters.append(booster)
	return boosters


static func _banlists(data: PackedByteArray, ids: Dictionary) -> Array:
	var lists: Array = []
	for i in BANLIST_IDS.size():
		var off := GbaData.ptr(data, BANLIST_TABLE + 8 * i)
		var limits := {}
		for n in data.decode_u32(BANLIST_TABLE + 8 * i + 4):
			var dbid := data.decode_u16(off + 4 * n)
			if ids.has(dbid):
				limits[ids[dbid]] = data.decode_u16(off + 4 * n + 2)  # 0 forbidden, 1 limited, 2 semi-limited
		lists.append({"id": BANLIST_IDS[i], "limits": limits})
	return lists


## Returns {"cards": Array, "art": {card id: ref for card_art()},
## "boosters": Array, "banlists": Array}.
static func extract(data: PackedByteArray) -> Dictionary:
	var bullet := RegEx.create_from_string("@4[^@]")
	var color := RegEx.create_from_string("@[0-9]")
	var cards := {}
	var art := {}
	var ids := {}      # database id -> card id
	var by_name := {}
	for card_id in range(1, N_RECORDS):
		var rec := STATS + 22 * card_id
		var code := passcode(data, card_id)
		if code == 0 or data.decode_u16(rec + 16) == KIND_TOKEN:
			continue
		var card_name := _localized(data, NAME_POOL, NAME_OFFSETS, card_id)
		# Alternate artworks are extra records; keep the first of each card.
		var key: String = by_name.get(card_name, "")
		if key == "" and cards.has(str(code)):
			key = str(code)
		if key == "":
			key = str(code)
			var text := _clean_text(_localized(data, TEXT_POOL, TEXT_OFFSETS, card_id), bullet, color)
			cards[key] = _card(data, card_id, code, text)
			by_name[card_name] = key
			var picture := _picture(data, card_id)
			if picture >= 0:
				art[key] = picture
		ids.get_or_add(data.decode_u16(rec), key)
	var boosters := _boosters(data, ids, cards)
	return {
		"cards": cards.values(),
		"art": art,
		"boosters": boosters,
		"banlists": _banlists(data, ids),
	}
