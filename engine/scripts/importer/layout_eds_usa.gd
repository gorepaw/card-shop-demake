class_name LayoutEdsUsa
## The Eternal Duelist Soul (USA), game code AY5E. Port of
## tools/importer/layouts/eds_usa.py; offsets and encodings are documented in
## tools/importer/layouts/eds_usa.md.

const N_RECORDS := 821              # record 0 is a placeholder
const NAMES := 0x22C720             # char[N_RECORDS][64]
const TEXTS := 0x2461A0             # char[N_RECORDS][480]
const ART_TILES := 0x2A6500         # 72x80, 6 bits per pixel
const ART_PALETTES := 0x608360      # 64 BGR555 colors per record
const STATS := 0x621DE0             # u32[N_RECORDS], bit-packed
const CARD_NUMBERS := 0x622AB4      # u16[N_RECORDS]
const PASSCODES := 0x623120         # u32[N_RECORDS], big-endian BCD
const PACK_TABLE := 0x1A562C        # 28 x {u32 pointer, u32 pack number}
const PACK_COUNT := 28
const PACK_TIERS := 8               # {u32 pointer, u32 count} per tier

const ART_WIDTH := 72
const ART_HEIGHT := 80
@warning_ignore("integer_division")
const ART_BYTES := ART_WIDTH * ART_HEIGHT * 6 / 8

const ATTRIBUTES := {1: "light", 2: "dark", 3: "water", 4: "fire", 5: "earth", 6: "wind"}
## Race id - 1 -> name.
const RACES: Array[String] = [
	"dragon", "zombie", "fiend", "pyro", "sea_serpent", "rock", "machine", "fish",
	"dinosaur", "insect", "beast", "beast_warrior", "plant", "aqua", "warrior",
	"winged_beast", "fairy", "spellcaster", "thunder", "reptile"]
const RACE_TRAP := 21
const RACE_SPELL := 22
const RACE_TICKET := 23
const RACE_DIVINE := 24
const MONSTER_TYPES := [["normal"], ["effect"], ["fusion"], ["ritual"]]
## Keyed by subtype * 2 + flag bit.
const SPELL_TYPES := {0: "normal", 2: "field", 3: "equip", 4: "continuous", 5: "quick", 6: "ritual"}
## Pack tier index -> rarity (inferred, see eds_usa.md).
const RARITIES: Array[String] = ["secret", "secret", "secret", "secret", "ultra", "super", "rare", "common"]
const TOKEN_SUFFIX := " Token"


## NUL-terminated cp1252 field, stripped of surrounding whitespace.
static func _cstr(data: PackedByteArray, off: int, size: int) -> String:
	var end := GbaData.cstr_end(data, off, off + size)
	while off < end and _is_space(data[off]):
		off += 1
	while end > off and _is_space(data[end - 1]):
		end -= 1
	return GbaData.cp1252(data.slice(off, end))


static func _is_space(b: int) -> bool:
	return b == 32 or (b >= 9 and b <= 13) or (b >= 28 and b <= 31) or b == 0xA0


## The card's password, or 0 if it has none (stored as FFFFFFFF).
static func passcode(data: PackedByteArray, card_id: int) -> int:
	var off := PASSCODES + 4 * card_id
	return GbaData.bcd_to_int((data[off] << 24) | (data[off + 1] << 16) | (data[off + 2] << 8) | data[off + 3])


## `ref` is a value of extract()'s "art" dictionary (here the record index).
static func card_art(data: PackedByteArray, ref: int) -> Image:
	return GbaData.tiled_6bpp_image(data, ART_TILES + ART_BYTES * ref,
		ART_PALETTES + 128 * ref, ART_WIDTH, ART_HEIGHT)


static func _card(data: PackedByteArray, card_id: int, card_key: String, code: int) -> Dictionary:
	var stats := data.decode_u32(STATS + 4 * card_id)
	var attribute := stats >> 29
	var level := (stats >> 25) & 0xF
	var race := (stats >> 20) & 0x1F
	var sub := (stats >> 18) & 3
	var atk := (stats >> 9) & 0x1FF
	var dfn := stats & 0x1FF
	var card_name := _cstr(data, NAMES + 64 * card_id, 64)
	var text := _cstr(data, TEXTS + 480 * card_id, 480)
	var card := {
		"id": card_key,
		"passcode": null,
		"name": card_name,
		"kind": "monster",
		"text": text,
		"rarity": "common",
		"market_value": 0,
	}
	if code != 0:
		card["passcode"] = code
	# For spells and traps the top bit of the ATK field is a subtype flag.
	var flag := atk >> 8
	if race == RACE_SPELL:
		card["kind"] = "spell"
		card["spell_type"] = SPELL_TYPES[sub * 2 + flag]
	elif race == RACE_TRAP:
		card["kind"] = "trap"
		card["trap_type"] = "continuous" if sub == 2 else "counter" if sub == 0 and flag else "normal"
	else:
		var divine := race == RACE_DIVINE
		var types: Array = ["effect"] if divine else MONSTER_TYPES[sub].duplicate()
		if card_name.contains("Toon"):
			types.append("toon")
		if text.begins_with("FLIP"):
			types.append("flip")
		card["monster_types"] = types
		card["attribute"] = "divine" if divine else ATTRIBUTES[attribute]
		card["race"] = "divine_beast" if divine else RACES[race - 1]
		card["level"] = level
		card["atk"] = atk * 10
		card["def"] = dfn * 10
	return card


## `ids` maps card number -> pack card id. Sets card rarity from the first set listing it.
static func _boosters(data: PackedByteArray, ids: Dictionary, cards: Dictionary) -> Array:
	var boosters: Array = []
	var rated := {}
	for i in PACK_COUNT:
		var tiers := GbaData.ptr(data, PACK_TABLE + 8 * i)
		var number := data.decode_u32(PACK_TABLE + 8 * i + 4)
		var members: Array = []
		var rarities := {}
		# Rarest tier first, so a card listed twice keeps its higher rarity.
		for tier in PACK_TIERS:
			var listing := GbaData.ptr(data, tiers + 8 * tier)
			if listing < 0:
				continue
			for n in data.decode_u32(tiers + 8 * tier + 4):
				var card_id: String = ids.get(data.decode_u16(listing + 2 * n), "")
				if card_id == "" or rarities.has(card_id):
					continue
				members.append(card_id)
				rarities[card_id] = RARITIES[tier]
				if not rated.has(card_id):
					cards[card_id]["rarity"] = RARITIES[tier]
					rated[card_id] = true
		boosters.append({
			"id": "eds_%03d" % number,
			"name": "EDS Set %d" % number,  # in-game pack names are not mapped
			# Prices and odds are not mapped; these are shop-sim defaults.
			"msrp": 100,
			"wholesale": 60,
			"cards_per_pack": 5,
			"slots": [
				{"count": 4, "pool": "common"},
				{"count": 1, "weights": {"rare": 70, "super": 20, "ultra": 9, "secret": 1}},
			],
			"cards": members,
			"card_rarities": rarities,  # rarity within this set
		})
	return boosters


## Returns {"cards": Array, "art": {card id: ref for card_art()}, "boosters": Array}.
static func extract(data: PackedByteArray) -> Dictionary:
	var cards := {}
	var art := {}
	var ids := {}      # card number -> card id
	var by_name := {}
	for card_id in range(1, N_RECORDS):
		var card_name := _cstr(data, NAMES + 64 * card_id, 64)
		var race := (data.decode_u32(STATS + 4 * card_id) >> 20) & 0x1F
		if race == RACE_TICKET or card_name.ends_with(TOKEN_SUFFIX):
			continue
		var number := data.decode_u16(CARD_NUMBERS + 2 * card_id)
		# Alternate artworks are extra records; keep the first of each card.
		var key: String = by_name.get(card_name, "")
		if key == "":
			var code := passcode(data, card_id)
			key = str(code) if code != 0 else "eds-%d" % number
			cards[key] = _card(data, card_id, key, code)
			by_name[card_name] = key
			art[key] = card_id
		ids[number] = key
	var boosters := _boosters(data, ids, cards)
	return {"cards": cards.values(), "art": art, "boosters": boosters}
