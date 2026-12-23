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


# ------------------------------------------------------------------ duel UI
# Port of ui_assets() in eds_usa.py; see eds_usa.md "Duel UI". All raw 4bpp
# tiles with 16-color palettes, color 0 transparent.

const OBJ_PAL := 0x67793C
const FRAME_PAL := 0x67795C
const CURSOR_CELLS := 0x67797C
const CARD_BACK_CELLS := 0x67817C
const FRAME_CELLS := {"normal": 0x67897C, "effect": 0x67917C, "fusion": 0x67997C,
	"ritual": 0x67A17C, "trap": 0x67A97C, "spell": 0x67B17C}
const DECK_PILE := 0x67B97C
const FIELD_SHEET := 0x67BB7C
const TERRAIN_TABLE := 0x86550
const TERRAIN_COUNT := 15
const FIELD_ROW0 := 9
const FIELD_W := 240
const FIELD_H := 176
const DIGITS := 0x67E6BC
const DIGITS_PAL := 0x67E4BC
const HUD_PAL := 0x67EE3C
const SMALL_FONT := 0x63842C
const SMALL_FONT_PAL := 0x63840C
const ICON_PALS := 0x198950
const ICON_TILES := 0x19897C
const TYPE_ICONS := 0x1989D4
const RACE_ICONS := 0x1989F0
const TYPE_ICON_TILES := 0x637394
const TYPE_ICON_PAL := 0x637454
const SPELL_TRAP_TYPES: Array[String] = ["counter", "field", "equip", "continuous", "quickplay", "ritual"]
const PHASES: Array[String] = ["dp", "sp", "m1", "bp", "m2", "ep"]
const CMD_ICONS := 0x67FC5C
const CMD_ICONS_PAL := 0x67FC3C
const CMD_LABELS := 0x68047C
const CMD_LABELS_PAL := 0x68045C
## Command order (bit order of the duel's command mask, see eds_usa.md).
const COMMANDS: Array[String] = ["view", "def_pos", "atk_pos", "flip", "set", "summon", "activate",
	"attack", "draw", "surrender", "fusion", "sp_summon", "sp_summon_def"]
const MARKERS := 0x68487C
const MARKERS_PAL := 0x68467C
const MARKER_NAMES: Array[String] = ["sword", "shield", "shield_x"]
const PROMPTS := 0x68187C
const PROMPTS_PAL := 0x68167C
const WAIT := 0x68559C
const WAIT_PAL := 0x68557C
const ZONE_LOCKED := 0x684EFC
const FIELD_TERRAIN_FN := 0x8300   # Thumb function: card number -> terrain index (0 = none)
const UI_GLYPH_W := {"digits": 8, "digits_1": 8, "digits_2": 8, "digits_3": 8, "digits_4": 8,
	"digits_5": 8, "digits_small": 4}


static func _ui_pal(data: PackedByteArray, off: int) -> PackedInt32Array:
	var pal := GbaData.read_palette(data, off, 16)
	pal[0] = 0
	return pal


static func _image(w: int, h: int, px: PackedInt32Array) -> Image:
	return Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, px.to_byte_array())


## Row-major 4bpp tiles; glyph_w < 8 keeps the left part of each tile.
static func _ui_tiles(data: PackedByteArray, off: int, wt: int, ht: int, pal_off: int, glyph_w := 8) -> Image:
	var idx := GbaData.tiles_to_indices(data.slice(off, off + wt * ht * 32), wt, ht)
	var pal := _ui_pal(data, pal_off)
	var w := wt * glyph_w
	var h := ht * 8
	var px := PackedInt32Array()
	px.resize(w * h)
	var i := 0
	for y in h:
		for x in wt * 8:
			if x % 8 < glyph_w:
				px[i] = pal[idx[y * wt * 8 + x]]
				i += 1
	return _image(w, h, px)


static func _ui_cell(data: PackedByteArray, base: int, n: int, pal_off: int) -> Image:
	return _ui_tiles(data, base + n * 512, 4, 4, pal_off)


## Tile sheet: u16 colors x4, palette, u16 tiles x4, tiles, u16 cells x4,
## cells {u16 pos (x | y << 8), u16 tile (bits 10/11 flip)}.
static func _sheet_cells(data: PackedByteArray, off: int, canvas: Dictionary, y0 := 0) -> Dictionary:
	var colors := data.decode_u16(off)
	var pal := _ui_pal(data, off + 8)
	var t := off + 8 + 2 * colors
	var tiles := t + 8
	var c := t + 8 + 32 * data.decode_u16(t)
	for k in data.decode_u16(c):
		var pos := data.decode_u16(c + 8 + 4 * k)
		var tile := data.decode_u16(c + 10 + 4 * k)
		var tx := (pos & 0x3F)
		var ty := (pos >> 8) - y0
		var src := tiles + 32 * (tile & 0x3FF)
		var px := GbaData.tiles_to_indices(data.slice(src, src + 32), 1, 1)
		for y in 8:
			for x in 8:
				var sy := 7 - y if tile & 0x800 else y
				var sx := 7 - x if tile & 0x400 else x
				var i := px[sy * 8 + sx]
				if i:
					canvas[Vector2i(tx * 8 + x, ty * 8 + y)] = pal[i]
	return canvas


static func _ui_render(canvas: Dictionary, w: int, h: int, x0 := 0, y0 := 0, under: Image = null) -> Image:
	var px := PackedInt32Array()
	px.resize(w * h)
	var under_px := PackedInt32Array()
	if under:
		under_px = under.get_data().to_int32_array()
	for y in h:
		for x in w:
			var p: int = canvas.get(Vector2i(x0 + x, y0 + y), 0)
			if p == 0 and under:
				p = under_px[((y0 + y) % under.get_height()) * under.get_width() + (x0 + x) % under.get_width()]
			px[y * w + x] = p
	return _image(w, h, px)


static func _sheet_image(data: PackedByteArray, off: int) -> Image:
	# size from the cells' extent (whole tiles), like the Python version
	var c := off + 8 + 2 * data.decode_u16(off)
	c += 8 + 32 * data.decode_u16(c)
	var wt := 0
	var ht := 0
	for k in data.decode_u16(c):
		var pos := data.decode_u16(c + 8 + 4 * k)
		wt = maxi(wt, (pos & 0x3F) + 1)
		ht = maxi(ht, (pos >> 8) + 1)
	return _ui_render(_sheet_cells(data, off, {}), wt * 8, ht * 8)


## Duel-screen graphics -> {name: Image}. Names and sizes match eds_usa.py.
static func ui_assets(data: PackedByteArray) -> Dictionary:
	var ui := {}
	var cursors := ["cursor", "cursor_grab", "cursor_open", "cursor_view"]
	for n in cursors.size():
		ui[cursors[n]] = _ui_cell(data, CURSOR_CELLS, n, OBJ_PAL)
	ui["card_back"] = _ui_cell(data, CARD_BACK_CELLS, 0, OBJ_PAL)
	ui["card_back_def"] = _ui_cell(data, CARD_BACK_CELLS, 3, OBJ_PAL)
	for kind in FRAME_CELLS:
		ui["frame_" + kind] = _ui_cell(data, FRAME_CELLS[kind], 0, FRAME_PAL)
		ui["frame_%s_def" % kind] = _ui_cell(data, FRAME_CELLS[kind], 3, FRAME_PAL)
	ui["deck_pile"] = _ui_tiles(data, DECK_PILE, 4, 4, OBJ_PAL)

	for i in TERRAIN_COUNT:
		ui["terrain_%d" % i] = _ui_render(_sheet_cells(data, GbaData.ptr(data, TERRAIN_TABLE + 4 * i), {}), 32, 32)
	var overlay := _sheet_cells(data, FIELD_SHEET, {}, FIELD_ROW0)
	ui["field"] = _ui_render(overlay, FIELD_W, FIELD_H, 0, 0, ui["terrain_0"])
	ui["field_overlay"] = _ui_render(overlay, FIELD_W, FIELD_H)
	ui["zone_spell"] = _ui_render(overlay, 32, 32, 40, 8)
	ui["zone_monster"] = _ui_render(overlay, 32, 32, 40, 40)
	ui["lp_box_player"] = _ui_render(overlay, 72, 32, 32, 72)
	ui["lp_box_opponent"] = _ui_render(overlay, 72, 32, 136, 72)

	ui["digits"] = _ui_tiles(data, DIGITS, 10, 1, DIGITS_PAL)
	for n in range(1, 6):
		ui["digits_%d" % n] = _ui_tiles(data, DIGITS + 320 * n, 10, 1, DIGITS_PAL)
	ui["digits_small"] = _ui_tiles(data, SMALL_FONT, 10, 1, SMALL_FONT_PAL, 4)
	ui["label_atk"] = _ui_tiles(data, SMALL_FONT + 10 * 32, 2, 1, SMALL_FONT_PAL)
	ui["label_def"] = _ui_tiles(data, SMALL_FONT + 12 * 32, 2, 1, SMALL_FONT_PAL)
	ui["lp_label"] = _ui_tiles(data, HUD_PAL + 0x20, 2, 1, HUD_PAL)
	for n in PHASES.size():
		ui["phase_" + PHASES[n]] = _ui_tiles(data, HUD_PAL + 0x60 + 32 * n, 1, 1, HUD_PAL)
		ui["phase_%s_off" % PHASES[n]] = _ui_tiles(data, HUD_PAL + 0x60 + 32 * (n + 6), 1, 1, HUD_PAL)

	var icons := []
	for a in range(1, 7):
		icons.append(["attr_" + ATTRIBUTES[a], 4 * a])
	icons += [["spell", 0x20], ["trap", 0x24], ["attr_divine", 0x28]]
	for ic in icons:
		ui["icon_" + ic[0]] = _ui_tiles(data, GbaData.ptr(data, ICON_TILES + ic[1]), 2, 2,
			GbaData.ptr(data, ICON_PALS + ic[1]))
	for n in SPELL_TRAP_TYPES.size():
		ui["icon_" + SPELL_TRAP_TYPES[n]] = _sheet_image(data, GbaData.ptr(data, TYPE_ICONS + 4 * n))
		ui["icon_%s_small" % SPELL_TRAP_TYPES[n]] = _ui_tiles(data, TYPE_ICON_TILES + 32 * n, 1, 1, TYPE_ICON_PAL)
	for r in RACES.size():
		ui["icon_race_" + RACES[r]] = _sheet_image(data, GbaData.ptr(data, RACE_ICONS + 4 * r))

	# OBJ cells use 1D mapping (row-major within a cell). Animation frames are
	# <name>, <name>_1, <name>_2, ...
	for n in COMMANDS.size():
		ui["cmd_" + COMMANDS[n]] = _ui_tiles(data, CMD_ICONS + 128 * n, 2, 2, CMD_ICONS_PAL)
		ui["cmd_%s_label" % COMMANDS[n]] = _ui_tiles(data, CMD_LABELS + 256 * n, 4, 2, CMD_LABELS_PAL)
	for n in MARKER_NAMES.size():
		_ui_frames(ui, data, "marker_" + MARKER_NAMES[n], MARKERS + 384 * n, 3, 2, 2, MARKERS_PAL)
	_ui_frames(ui, data, "prompt_a", PROMPTS, 5, 2, 2, PROMPTS_PAL)
	_ui_frames(ui, data, "prompt_b", PROMPTS + 5 * 128, 5, 2, 2, PROMPTS_PAL)
	ui["prompt_yes"] = _ui_tiles(data, PROMPTS + 0x600, 4, 2, PROMPTS_PAL)
	ui["prompt_no"] = _ui_tiles(data, PROMPTS + 0x700, 4, 2, PROMPTS_PAL)
	_ui_frames(ui, data, "wait", WAIT, 2, 8, 4, WAIT_PAL)
	ui["zone_locked"] = _ui_tiles(data, ZONE_LOCKED, 2, 2, OBJ_PAL)
	return ui


static func _ui_frames(ui: Dictionary, data: PackedByteArray, name: String, base: int, n: int,
		wt: int, ht: int, pal_off: int) -> void:
	for f in n:
		ui[name if f == 0 else "%s_%d" % [name, f]] = _ui_tiles(data, base + f * wt * ht * 32, wt, ht, pal_off)


## Non-image duel data for ui.json, like ui_meta() in eds_usa.py.
## "terrain_for": {passcode string: terrain index} for each field spell.
static func ui_meta(data: PackedByteArray) -> Dictionary:
	var terrain_for := {}
	for card_id in range(1, N_RECORDS):
		var code := passcode(data, card_id)
		if code == 0:
			continue
		var terrain := _thumb_call(data, FIELD_TERRAIN_FN, data.decode_u16(CARD_NUMBERS + 2 * card_id))
		if terrain > 0 and terrain < TERRAIN_COUNT and not terrain_for.has(str(code)):
			terrain_for[str(code)] = terrain
	return {"terrain_for": terrain_for}


## Runs a small leaf Thumb function from the ROM with r0 = arg and returns r0,
## or -1 on an unsupported instruction or if it does not return. Only what a
## compiled switch needs; port of _thumb_call() in eds_usa.py.
static func _thumb_call(data: PackedByteArray, entry: int, arg: int, max_steps := 256) -> int:
	const M := 0xFFFFFFFF
	var r := PackedInt64Array([arg & M, 0, 0, 0, 0, 0, 0, 0])
	var f := [0, 0, 0, 0]  # n z c v
	var pc := entry
	for _step in max_steps:
		var h := data.decode_u16(pc)
		var nxt := pc + 2
		var op := h >> 11
		if op <= 1:  # lsls / lsrs rd, rm, #imm5
			var rm := r[(h >> 3) & 7]
			var imm := (h >> 6) & 31
			var res: int
			if op == 0:
				if imm:
					f[2] = (rm >> (32 - imm)) & 1
				res = (rm << imm) & M
			else:
				if imm == 0:
					imm = 32
				f[2] = (rm >> (imm - 1)) & 1
				res = rm >> imm
			r[h & 7] = res
			f[0] = res >> 31
			f[1] = int(res == 0)
		elif op == 3:  # adds / subs rd, rn, rm|#imm3
			var x := (h >> 6) & 7
			var b: int = x if h & 0x400 else r[x]
			r[h & 7] = _thumb_alu(r[(h >> 3) & 7], b, h & 0x200 != 0, f)
		elif op >= 4 and op <= 7:  # movs / cmp / adds / subs rd, #imm8
			var rd := (h >> 8) & 7
			var imm := h & 0xFF
			if op == 4:
				r[rd] = imm
				f[0] = 0
				f[1] = int(imm == 0)
			elif op == 5:
				_thumb_alu(r[rd], imm, true, f)
			else:
				r[rd] = _thumb_alu(r[rd], imm, op == 7, f)
		elif h & 0xFFC0 == 0x4280:  # cmp rn, rm
			_thumb_alu(r[h & 7], r[(h >> 3) & 7], true, f)
		elif op == 9:  # ldr rd, [pc, #imm8 * 4]
			r[(h >> 8) & 7] = data.decode_u32(((pc + 4) & ~3) + 4 * (h & 0xFF))
		elif h >> 12 == 0xD and ((h >> 8) & 0xF) < 14:  # b<cond>
			var n: bool = f[0] == 1
			var z: bool = f[1] == 1
			var c: bool = f[2] == 1
			var v: bool = f[3] == 1
			var take: bool = [z, not z, c, not c, n, not n, v, not v, c and not z, not c or z,
				n == v, n != v, not z and n == v, z or n != v][(h >> 8) & 0xF]
			if take:
				nxt = pc + 4 + 2 * ((h & 0xFF) ^ 0x80) - 0x100
		elif op == 0x1C:  # b
			nxt = pc + 4 + 2 * ((h & 0x7FF) ^ 0x400) - 0x800
		elif h == 0x4770:  # bx lr
			return r[0]
		else:
			return -1
		pc = nxt
	return -1


## a - b (subtract) or a + b on 32-bit values; sets f = [n, z, c, v].
static func _thumb_alu(a: int, b: int, subtract: bool, f: Array) -> int:
	var res: int
	if subtract:
		res = (a - b) & 0xFFFFFFFF
		f[2] = int(a >= b)
		f[3] = ((a ^ b) & (a ^ res)) >> 31
	else:
		res = (a + b) & 0xFFFFFFFF
		f[2] = (a + b) >> 32
		f[3] = (~(a ^ b) & (a ^ res) & 0x80000000) >> 31
	f[0] = res >> 31
	f[1] = int(res == 0)
	return res
