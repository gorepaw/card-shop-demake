class_name DuelField
extends Control
## GBA-style duel field view. Engine-agnostic: it draws a plain state
## dictionary, which the rules-engine wrapper will fill from core messages.
##
## state = {
##   "turn": int, "phase": "draw"|"standby"|"main1"|"battle"|"main2"|"end",
##   "active": 0|1,          # whose turn; player 0 is you (bottom)
##   "players": [            # [you, opponent]
##     {"name", "lp", "hand": [card], "deck": int, "extra": int,
##      "grave": [card], "banished": [card],
##      "monsters": [5 x null | {"card", "face_up", "defense"}],
##      "spells":   [5 x null | {"card", "face_up"}],
##      "field": null | {"card", "face_up"}},
##     ...]}
## A card is a catalog card dict ({} when unknown to this side).
##
## Arrows move the cursor over zones and your hand, A inspects, B closes.
## Graphics from an imported dump (DuelSkin) replace the drawn pieces they
## cover; anything missing keeps the drawn look.

signal inspect(card: Dictionary)
signal closed
## Duel mode: A on a zone or hand card, Start, and B.
signal picked(loc: Dictionary)
signal menu_requested
signal back_requested

const ZONE := Vector2(24, 32)
const GAP := 4.0
const COLS_X := 122.0                   # left edge of the 5-zone columns
const ROW_Y := {"opp_spells": 14.0, "opp_monsters": 50.0, "monsters": 98.0, "spells": 134.0}
const HAND_Y := 172.0
const PHASES := ["draw", "standby", "main1", "battle", "main2", "end"]
const PHASE_ABBR := {"draw": "DP", "standby": "SP", "main1": "M1", "battle": "BP", "main2": "M2", "end": "EP"}

const C_FELT := Color("1c3828")
const C_LINE := Color("4c7858")
const C_CURSOR := Color("f8d870")
const C_BACK := Color("6a3818")
const C_BACK_DOT := Color("b06830")
const KIND_FRAME := {"normal": Color("d8b060"), "effect": Color("c86830"), "fusion": Color("8858a8"),
	"ritual": Color("5878c8"), "spell": Color("30a088"), "trap": Color("b04878")}

var state: Dictionary = {}
## In a live duel A picks (see `picked`) and B doesn't leave the field.
var duel_mode := false
## Highlighted spots while choosing cards on the field: loc key -> true
## (see loc_key), and the ones already picked.
var selectable := {}
var chosen := {}
## Spots to flash briefly: loc key -> "use", "attack" or "target".
var flash := {}
## The rival is taking its turn (shows a wait sign if the skin has one).
var thinking := false
var _rows := ["opp_spells", "opp_monsters", "monsters", "spells", "hand"]
var _row := 2
var _col := 0


func _init() -> void:
	size = Vector2(384, 216)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	process_mode = Node.PROCESS_MODE_ALWAYS


func show_state(s: Dictionary) -> void:
	state = s
	_row = 2
	_col = 0
	show()
	queue_redraw()


## New state from the same duel: keeps the cursor where it is.
func update_state(s: Dictionary) -> void:
	state = s
	_col = clampi(_col, 0, maxi(_row_len(_rows[_row]) - 1, 0))
	queue_redraw()


static func loc_key(controller: int, location: int, sequence: int) -> String:
	return "%d:%d:%d" % [controller, location, sequence]


## Puts the cursor on an engine location, if the view shows it.
func focus_loc(loc: Dictionary) -> void:
	var c := int(loc["controller"])
	var l := int(loc["location"])
	var seq := int(loc["sequence"])
	var row := ""
	var col := seq
	match l:
		0x02: row = "hand" if c == 0 else ""
		0x04: row = "monsters" if c == 0 else "opp_monsters"
		0x08: row = "spells" if c == 0 else "opp_spells"
	if row == "" or seq > 4 and l != 0x02:
		return
	if c == 1:
		col = 4 - seq
	_row = _rows.find(row)
	_col = col
	queue_redraw()


## The spot a row/column shows, as a loc key.
func _key_at(row: String, col: int) -> String:
	match row:
		"hand": return loc_key(0, 0x02, col)
		"monsters": return loc_key(0, 0x04, col)
		"spells": return loc_key(0, 0x08, col)
		"opp_monsters": return loc_key(1, 0x04, 4 - col)
		_: return loc_key(1, 0x08, 4 - col)


## The cursor as an engine location: {controller, location, sequence}.
## The rival's rows are mirrored, so their zone 1 is on your right.
func cursor_loc() -> Dictionary:
	match _rows[_row]:
		"hand": return {"controller": 0, "location": 0x02, "sequence": _col}
		"monsters": return {"controller": 0, "location": 0x04, "sequence": _col}
		"spells": return {"controller": 0, "location": 0x08, "sequence": _col}
		"opp_monsters": return {"controller": 1, "location": 0x04, "sequence": 4 - _col}
		_: return {"controller": 1, "location": 0x08, "sequence": 4 - _col}


# ------------------------------------------------------------------ drawing

func _draw() -> void:
	if DuelSkin.has("field"):
		_draw_eds()
		return
	draw_rect(Rect2(Vector2.ZERO, size), C_FELT)
	if state.is_empty():
		return
	var me: Dictionary = state["players"][0]
	var opp: Dictionary = state["players"][1]
	_draw_row(opp["spells"], "opp_spells", true)
	_draw_row(opp["monsters"], "opp_monsters", true)
	_draw_row(me["monsters"], "monsters", false)
	_draw_row(me["spells"], "spells", false)
	# side zones: field + extra on the left, graveyard + deck on the right
	_draw_zone(Rect2(Vector2(COLS_X - ZONE.x - GAP * 2, ROW_Y["monsters"]), ZONE), me.get("field"), false, "FLD")
	_draw_zone(Rect2(Vector2(COLS_X + 5 * (ZONE.x + GAP) + GAP, ROW_Y["opp_monsters"]), ZONE), opp.get("field"), true, "FLD")
	_draw_pile(Rect2(Vector2(COLS_X - ZONE.x - GAP * 2, ROW_Y["spells"]), ZONE), me["extra"], "EX")
	_draw_pile(Rect2(Vector2(COLS_X + 5 * (ZONE.x + GAP) + GAP, ROW_Y["opp_spells"]), ZONE), opp["extra"], "EX")
	_draw_grave(Rect2(Vector2(COLS_X + 5 * (ZONE.x + GAP) + GAP, ROW_Y["monsters"]), ZONE), me["grave"])
	_draw_grave(Rect2(Vector2(COLS_X - ZONE.x - GAP * 2, ROW_Y["opp_monsters"]), ZONE), opp["grave"])
	_draw_pile(Rect2(Vector2(COLS_X + 5 * (ZONE.x + GAP) + GAP, ROW_Y["spells"]), ZONE), me["deck"], "DECK")
	_draw_pile(Rect2(Vector2(COLS_X - ZONE.x - GAP * 2, ROW_Y["opp_spells"]), ZONE), opp["deck"], "DECK")
	# opponent hand: backs along the top edge
	var n_opp: int = opp["hand"].size()
	for i in n_opp:
		_draw_back(Rect2(Vector2(192 - n_opp * 7 + i * 14, -20), ZONE))
	_draw_hand(me["hand"])
	_draw_selection(func(row: String, col: int) -> Rect2:
		if row == "hand":
			var n: int = me["hand"].size()
			var step := minf(30.0, 250.0 / maxf(n, 1))
			return Rect2(Vector2(192.0 - (step * (n - 1) + ZONE.x) / 2.0 + col * step, HAND_Y), ZONE)
		return _zone_rect(row, col))
	_draw_chain(Vector2(4, 70), 18)
	_draw_panel(me, opp)


func _zone_rect(row: String, col: int) -> Rect2:
	return Rect2(Vector2(COLS_X + col * (ZONE.x + GAP), ROW_Y[row]), ZONE)


func _draw_row(slots: Array, row: String, flipped: bool) -> void:
	for col in 5:
		# the opponent's row is mirrored so their zone 1 faces yours
		var c := 4 - col if flipped else col
		_draw_zone(_zone_rect(row, col), slots[c], flipped, "", "spell" if row.ends_with("spells") else "monster")
		if _rows[_row] == row and _col == col:
			_draw_cursor(_zone_rect(row, col))


func _draw_zone(r: Rect2, slot, flipped: bool, label: String, kind := "") -> void:
	var frame := DuelSkin.tex("zone_" + kind) if kind != "" else null
	if frame:
		draw_texture_rect(frame, r, false)
	else:
		draw_rect(r, C_LINE, false, 1.0)
	if slot == null:
		if label != "":
			_text(label, r.position + Vector2(2, 19), C_LINE)
		return
	var card: Dictionary = slot.get("card", {})
	var defense: bool = slot.get("defense", false)
	if defense:
		# sideways: rotate around the zone centre
		draw_set_transform(r.get_center(), PI / 2.0, Vector2.ONE)
		var rr := Rect2(-ZONE / 2.0, ZONE)
		if slot.get("face_up", true): _draw_card_face(rr, card)
		else: _draw_back(rr)
		draw_set_transform(Vector2.ZERO)
	elif slot.get("face_up", true):
		_draw_card_face(r, card)
	else:
		_draw_back(r)


func _draw_card_face(r: Rect2, card: Dictionary) -> void:
	var frame := DuelSkin.tex("frame_" + kind_name(card))
	if frame:
		draw_texture_rect(frame, r, false)
	else:
		draw_rect(r, kind_color(card))
	var art := CardView.art_for(card)
	var art_rect := Rect2(r.position + Vector2(2, 3), Vector2(r.size.x - 4, r.size.x - 4))
	if art:
		draw_texture_rect(art, art_rect, false)
	else:
		draw_rect(art_rect, Color("302838"))
	draw_rect(r, Color("201828"), false, 1.0)


func _draw_back(r: Rect2) -> void:
	var back := DuelSkin.tex("card_back")
	if back:
		draw_texture_rect(back, r, false)
		return
	draw_rect(r, C_BACK)
	draw_rect(r.grow(-3), C_BACK_DOT, false, 1.0)
	draw_circle(r.get_center(), 4.0, C_BACK_DOT)
	draw_rect(r, Color("201828"), false, 1.0)


func _draw_pile(r: Rect2, count: int, label: String) -> void:
	if count > 0:
		_draw_back(r)
		_text(str(count), r.position + Vector2(3, 29), C_CURSOR)
	else:
		draw_rect(r, C_LINE, false, 1.0)
		_text(label, r.position + Vector2(2, 19), C_LINE)


func _draw_grave(r: Rect2, cards: Array) -> void:
	if cards.is_empty():
		draw_rect(r, C_LINE, false, 1.0)
		_text("GY", r.position + Vector2(6, 19), C_LINE)
	else:
		_draw_card_face(r, cards[-1])


func _draw_hand(hand: Array) -> void:
	var n := hand.size()
	var step := minf(30.0, 250.0 / maxf(n, 1))
	var x0 := 192.0 - (step * (n - 1) + ZONE.x) / 2.0
	for i in n:
		var r := Rect2(Vector2(x0 + i * step, HAND_Y), ZONE)
		if _rows[_row] == "hand" and _col == i:
			r.position.y -= 6
		_draw_card_face(r, hand[i])
		if _rows[_row] == "hand" and _col == i:
			_draw_cursor(r)


## Outlines selectable spots (blinking), fills picked ones, and flashes
## spots that were just used.
func _draw_selection(rect_for: Callable) -> void:
	if selectable.is_empty() and flash.is_empty():
		return
	var on := int(Time.get_ticks_msec() / 300) % 2 == 0
	for row in _rows:
		for col in _row_len(row):
			var k := _key_at(row, col)
			if flash.has(k):
				var fr: Rect2 = rect_for.call(row, col)
				var marker: String = {"attack": "marker_sword", "target": "marker_shield"}.get(str(flash[k]), "")
				if marker != "" and DuelSkin.has(marker):
					var mt := DuelSkin.frame(marker)
					draw_texture(mt, fr.get_center() - mt.get_size() / 2.0)
				else:
					draw_rect(fr.grow(2), Color(1, 1, 1, 0.9 if int(Time.get_ticks_msec() / 120) % 2 == 0 else 0.3), false, 2.0)
			if not selectable.has(k):
				continue
			var r: Rect2 = rect_for.call(row, col)
			if chosen.has(k):
				draw_rect(r, Color(C_CURSOR, 0.45))
			var c := Color("70e0f8") if on or chosen.has(k) else Color("70e0f8", 0.45)
			draw_rect(r.grow(1), c, false, 2.0)


func _process(_delta: float) -> void:
	if (not selectable.is_empty() or not flash.is_empty() or thinking) and visible:
		queue_redraw()


## Chain links under way, newest last, in a corner of the panel.
func _draw_chain(pos: Vector2, width_chars: int) -> void:
	var chain: Array = state.get("chain", [])
	if chain.is_empty():
		return
	var shown := chain.slice(-2)
	for i in shown.size():
		var n := chain.size() - shown.size() + i + 1
		_text(("C%d %s" % [n, shown[i]]).substr(0, width_chars), pos + Vector2(0, 10 * i), UITheme.C_BAD)


func _draw_cursor(r: Rect2) -> void:
	var cur := DuelSkin.tex("cursor")
	if cur:
		draw_texture(cur, r.position - cur.get_size() / 2.0)
	draw_rect(r.grow(1), C_CURSOR, false, 1.0)
	draw_rect(r.grow(2), Color(C_CURSOR, 0.4), false, 1.0)


func _draw_panel(me: Dictionary, opp: Dictionary) -> void:
	# LP and phase on the left; selected card details below
	_text("%s" % str(opp.get("name", "RIVAL")).to_upper(), Vector2(4, 10), UITheme.C_HUD)
	_lp(int(opp["lp"]), Vector2(4, 20))
	_text("%s" % str(me.get("name", "YOU")).to_upper(), Vector2(4, 150), UITheme.C_HUD)
	_lp(int(me["lp"]), Vector2(4, 160))
	var phase: String = state.get("phase", "main1")
	var icon := DuelSkin.tex("phase_" + PHASE_ABBR.get(phase, "").to_lower())
	if icon:
		draw_texture(icon, Vector2(40, 80))
	_text("T%d %s" % [int(state.get("turn", 1)), PHASE_ABBR.get(phase, "?")], Vector2(4, 88),
		UITheme.C_HUD_GOLD if int(state.get("active", 0)) == 0 else UITheme.C_BAD)
	var card := selected_card()
	if card.is_empty():
		return
	var name := str(card.get("name", "?"))
	_text(name.substr(0, 17), Vector2(4, 108), UITheme.C_HUD)
	if name.length() > 17:
		_text(name.substr(17, 17), Vector2(4, 118), UITheme.C_HUD)
	if card.get("kind") == "monster":
		_text("L%d %d/%d" % [int(card.get("level", 0)), int(card.get("atk", 0)), int(card.get("def", 0))],
			Vector2(4, 130), UITheme.C_HUD_GOLD)
	else:
		_text(str(card.get("kind", "")).capitalize(), Vector2(4, 130), UITheme.C_HUD_GOLD)


func _lp(lp: int, baseline: Vector2) -> void:
	_text("LP", baseline, UITheme.C_HUD_GOLD)
	var digits := DuelSkin.tex("digits")
	if digits == null or not DuelSkin.draw_number(self, lp, baseline + Vector2(14, -digits.get_height() + 1)):
		_text(str(lp), baseline + Vector2(14, 0), UITheme.C_HUD_GOLD)


func _text(t: String, pos: Vector2, color: Color) -> void:
	draw_string(UITheme.font(), pos, t, HORIZONTAL_ALIGNMENT_LEFT, -1, UITheme.FONT_SIZE, color)


static func kind_color(card: Dictionary) -> Color:
	return KIND_FRAME[kind_name(card)]


## Frame family: normal, effect, fusion, ritual, spell or trap.
static func kind_name(card: Dictionary) -> String:
	match card.get("kind", ""):
		"spell": return "spell"
		"trap": return "trap"
	var types: Array = card.get("monster_types", [])
	for t in ["fusion", "ritual", "effect"]:
		if t in types:
			return t
	return "normal"


# ------------------------------------------------------- imported field
# Layout for the 240x176 field graphic from an imported dump: field on the
# right, details on the left, your hand under the field. Zones are 32x32
# cells holding a card sprite; positions are offsets into the field image.

const EDS_FIELD := Vector2(144, 0)
const EDS_COLS := [40, 72, 104, 136, 168]
const EDS_ROW_Y := {"opp_spells": 8, "opp_monsters": 40, "monsters": 104, "spells": 136}
const EDS_CELL := Vector2(32, 32)
# side slots: [x, y] in the field image
const EDS_SLOTS := {
	"deck": [208, 144], "grave": [208, 112], "field": [208, 80], "extra": [0, 144], "banished": [0, 112],
	"opp_deck": [0, 0], "opp_grave": [0, 32], "opp_field": [0, 64], "opp_extra": [208, 0], "opp_banished": [208, 32]}
const EDS_HAND_Y := 172.0
const EDS_ART := Rect2(8, 7, 15, 16)          # art window inside an upright frame
const EDS_ART_DEF := Rect2(9, 8, 16, 15)      # and a sideways one


func _eds_zone(row: String, col: int) -> Vector2:
	return EDS_FIELD + Vector2(EDS_COLS[col], EDS_ROW_Y[row])


func _eds_slot(name: String) -> Vector2:
	return EDS_FIELD + Vector2(EDS_SLOTS[name][0], EDS_SLOTS[name][1])


func _eds_hand_pos(i: int, n: int) -> Vector2:
	var step := minf(26.0, 220.0 / maxf(n, 1))
	var x0 := EDS_FIELD.x + 120.0 - (step * (n - 1) + EDS_CELL.x) / 2.0
	return Vector2(x0 + i * step, EDS_HAND_Y)


func _draw_eds() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("101820"))
	var terrain := _active_terrain()
	if terrain and DuelSkin.has("field_overlay"):
		# the field spell's terrain repeats under the zone overlay
		var ts := terrain.get_size()
		for ty in range(0, 176, int(ts.y)):
			for tx in range(0, 240, int(ts.x)):
				var part := Vector2(minf(ts.x, 240 - tx), minf(ts.y, 176 - ty))
				draw_texture_rect_region(terrain, Rect2(EDS_FIELD + Vector2(tx, ty), part), Rect2(Vector2.ZERO, part))
		draw_texture(DuelSkin.tex("field_overlay"), EDS_FIELD)
	else:
		draw_texture(DuelSkin.tex("field"), EDS_FIELD)
	if state.is_empty():
		return
	var me: Dictionary = state["players"][0]
	var opp: Dictionary = state["players"][1]
	for side in [["", me, false], ["opp_", opp, true]]:
		var pre: String = side[0]
		var pl: Dictionary = side[1]
		for col in 5:
			var c := 4 - col if side[2] else col
			var m = pl["monsters"][c]
			var sp = pl["spells"][c]
			if m != null:
				_eds_card(_eds_zone(pre + "monsters", col), m.get("card", {}), m.get("face_up", true), m.get("defense", false))
			if sp != null:
				_eds_card(_eds_zone(pre + "spells", col), sp.get("card", {}), sp.get("face_up", true), false)
		if pl.get("field") != null:
			_eds_card(_eds_slot(pre + "field"), pl["field"].get("card", {}), pl["field"].get("face_up", true), false)
		_eds_pile(_eds_slot(pre + "deck"), int(pl["deck"]), "deck_pile")
		_eds_pile(_eds_slot(pre + "extra"), int(pl["extra"]), "card_back")
		if not pl["grave"].is_empty():
			_eds_card(_eds_slot(pre + "grave"), pl["grave"][-1], true, false)
		if not pl.get("banished", []).is_empty():
			_eds_card(_eds_slot(pre + "banished"), pl["banished"][-1], true, false)
	# LP inside the boxes the field draws (opponent right, you left)
	_eds_lp(int(me["lp"]), EDS_FIELD + Vector2(32, 72))
	_eds_lp(int(opp["lp"]), EDS_FIELD + Vector2(136, 72))
	var hand: Array = me["hand"]
	for i in hand.size():
		var pos := _eds_hand_pos(i, hand.size())
		if _rows[_row] == "hand" and _col == i:
			pos.y -= 4
		_eds_card(pos, hand[i], true, false)
	_draw_selection(func(row: String, col: int) -> Rect2:
		if row == "hand":
			var n: int = state["players"][0]["hand"].size()
			return Rect2(_eds_hand_pos(col, n) + Vector2(4, 0), Vector2(24, 32))
		return Rect2(_eds_zone(row, col) + Vector2(4, 0), Vector2(24, 32)))
	_draw_chain(Vector2(6, 176), 22)
	_eds_cursor()
	_eds_panel(me, opp)
	if thinking and DuelSkin.has("wait"):
		var w := DuelSkin.frame("wait", 400)
		draw_texture(w, Vector2(EDS_FIELD.x + 120 - w.get_width() / 2.0, 174))


## The terrain of a face-up field spell (yours first), if the skin maps it.
func _active_terrain() -> Texture2D:
	if state.is_empty():
		return null
	for p in state["players"]:
		var f = p.get("field")
		if f != null and f.get("face_up", false):
			var t := DuelSkin.terrain_for(str(f.get("card", {}).get("key", "")))
			if t:
				return t
	return null


func _eds_card(pos: Vector2, card: Dictionary, face_up: bool, defense: bool) -> void:
	var sfx := "_def" if defense else ""
	if not face_up:
		var back := DuelSkin.tex("card_back" + sfx)
		if back: draw_texture(back, pos)
		return
	var frame := DuelSkin.tex("frame_" + kind_name(card) + sfx)
	if frame:
		draw_texture(frame, pos)
	var art := CardView.art_for(card)
	if art == null:
		return
	if defense:
		# sideways card: the art turns with it
		var w := EDS_ART_DEF
		draw_set_transform(pos + w.get_center(), -PI / 2.0, Vector2.ONE)
		draw_texture_rect(art, Rect2(-w.size.y / 2.0, -w.size.x / 2.0, w.size.y, w.size.x), false)
		draw_set_transform(Vector2.ZERO)
	else:
		draw_texture_rect(art, Rect2(pos + EDS_ART.position, EDS_ART.size), false)


func _eds_pile(pos: Vector2, count: int, tex_name: String) -> void:
	if count <= 0:
		return
	var t := DuelSkin.tex(tex_name)
	if t: draw_texture(t, pos)
	var digits := str(count).length() * 4
	draw_rect(Rect2(pos + Vector2(15 - digits / 2.0 - 1, 22), Vector2(digits + 2, 9)), Color(0, 0, 0, 0.6))
	if not DuelSkin.draw_number(self, count, pos + Vector2(15 - digits / 2.0, 23), Color.WHITE, "digits_small"):
		_text(str(count), pos + Vector2(10, 30), C_CURSOR)


func _eds_lp(lp: int, box: Vector2) -> void:
	var label := DuelSkin.tex("lp_label")
	if label: draw_texture(label, box + Vector2(6, 12))
	var s := str(clampi(lp, 0, 99999))
	if not DuelSkin.draw_number(self, int(s), box + Vector2(26 + (5 - s.length()) * 8, 12)):
		_text(s, box + Vector2(26, 19), Color.BLACK)


func _eds_cursor() -> void:
	var row: String = _rows[_row]
	var pos: Vector2
	if row == "hand":
		var n: int = state["players"][0]["hand"].size()
		if n == 0:
			return
		pos = _eds_hand_pos(_col, n) + Vector2(0, -4)
	else:
		pos = _eds_zone(row, _col)
	var glove := DuelSkin.tex("cursor")
	if glove:
		# the fingertip sits at the glove sprite's left edge
		draw_texture(glove, pos + Vector2(10, 6))
	else:
		_draw_cursor(Rect2(pos, EDS_CELL))


func _eds_panel(me: Dictionary, opp: Dictionary) -> void:
	_text(str(opp.get("name", "RIVAL")).to_upper(), Vector2(6, 10), UITheme.C_HUD)
	var n_opp: int = opp["hand"].size()
	_text("HAND %d" % n_opp, Vector2(96, 10), UITheme.C_HUD)
	# phase strip: highlighted letter for the current phase
	var phase: String = state.get("phase", "main1")
	var x := 6.0
	for ph in PHASES:
		var key: String = PHASE_ABBR[ph].to_lower()
		var t := DuelSkin.tex("phase_" + key + ("" if ph == phase else "_off"))
		if t:
			draw_texture(t, Vector2(x, 196))
		x += 10
	_text("T%d" % int(state.get("turn", 1)), Vector2(70, 203),
		UITheme.C_HUD_GOLD if int(state.get("active", 0)) == 0 else UITheme.C_BAD)
	_text(str(me.get("name", "YOU")).to_upper(), Vector2(96, 203), UITheme.C_HUD)
	var card := selected_card()
	if card.is_empty():
		return
	var art := CardView.art_for(card)
	var frame := Rect2(30, 18, 76, 84)
	draw_rect(frame, kind_color(card))
	if art:
		draw_texture_rect(art, Rect2(frame.position + Vector2(2, 2), Vector2(72, 80)), false)
	var name := str(card.get("name", "?"))
	_text(name.substr(0, 22), Vector2(6, 116), UITheme.C_HUD)
	if name.length() > 22:
		_text(name.substr(22, 22), Vector2(6, 126), UITheme.C_HUD)
	var icon := _eds_icon(card)
	if icon:
		draw_texture(icon, Vector2(6, 132))
	if card.get("kind") == "monster":
		_text("LV %d" % int(card.get("level", 0)), Vector2(26, 144), UITheme.C_HUD_GOLD)
		_text("ATK %d" % int(card.get("atk", 0)), Vector2(6, 160), UITheme.C_HUD_GOLD)
		_text("DEF %d" % int(card.get("def", 0)), Vector2(70, 160), UITheme.C_HUD_GOLD)
	else:
		_text(str(card.get("kind", "")).capitalize(), Vector2(26, 144), UITheme.C_HUD_GOLD)


## Attribute icon for a monster, spell/trap type icon otherwise.
func _eds_icon(card: Dictionary) -> Texture2D:
	match card.get("kind", ""):
		"monster":
			return DuelSkin.tex("icon_attr_" + str(card.get("attribute", "")).to_lower())
		"spell", "trap":
			var sub := str(card.get(str(card["kind"]) + "_type", "normal"))
			if sub == "quick":
				sub = "quickplay"
			return DuelSkin.tex("icon_" + sub) if DuelSkin.has("icon_" + sub) else DuelSkin.tex("icon_" + str(card["kind"]))
	return null


# ------------------------------------------------------------------ cursor

## The card under the cursor, if this side can see it.
func selected_card() -> Dictionary:
	if state.is_empty():
		return {}
	var row: String = _rows[_row]
	var me: Dictionary = state["players"][0]
	var opp: Dictionary = state["players"][1]
	var slot = null
	match row:
		"hand":
			return me["hand"][_col] if _col < me["hand"].size() else {}
		"monsters": slot = me["monsters"][_col]
		"spells": slot = me["spells"][_col]
		"opp_monsters": slot = opp["monsters"][4 - _col]
		"opp_spells": slot = opp["spells"][4 - _col]
	if slot == null or (row.begins_with("opp") and not slot.get("face_up", true)):
		return {}
	return slot.get("card", {})


func _row_len(row: String) -> int:
	return state["players"][0]["hand"].size() if row == "hand" else 5


func _unhandled_input(event: InputEvent) -> void:
	if not visible or state.is_empty():
		return
	if event.is_action_pressed("ui_left"):
		_col = wrapi(_col - 1, 0, maxi(_row_len(_rows[_row]), 1))
	elif event.is_action_pressed("ui_right"):
		_col = wrapi(_col + 1, 0, maxi(_row_len(_rows[_row]), 1))
	elif event.is_action_pressed("ui_up"):
		_row = maxi(_row - 1, 0)
	elif event.is_action_pressed("ui_down"):
		_row = mini(_row + 1, _rows.size() - 1)
	elif event.is_action_pressed("gba_a"):
		if duel_mode:
			picked.emit(cursor_loc())
		else:
			var card := selected_card()
			if not card.is_empty():
				inspect.emit(card)
	elif duel_mode and event.is_action_pressed("gba_start"):
		menu_requested.emit()
	elif duel_mode and event.is_action_pressed("gba_b"):
		back_requested.emit()
	elif event.is_action_pressed("gba_b"):
		hide()
		closed.emit()
	else:
		return
	_col = clampi(_col, 0, maxi(_row_len(_rows[_row]) - 1, 0))
	get_viewport().set_input_as_handled()
	queue_redraw()


# ------------------------------------------------------------------ preview

## A plausible mid-duel board from a list of card dicts (your deck, or any
## cards), for the play table preview until the rules engine is wired up.
static func preview_state(pool: Array, rng: RandomNumberGenerator) -> Dictionary:
	var cards := pool.duplicate()
	cards.shuffle()
	var take := func() -> Dictionary: return cards.pop_back() if not cards.is_empty() else {}
	var side := func(name: String, lp: int) -> Dictionary:
		var monsters := [null, null, null, null, null]
		var spells := [null, null, null, null, null]
		for i in rng.randi_range(1, 3):
			monsters[i] = {"card": take.call(), "face_up": rng.randf() < 0.7, "defense": rng.randf() < 0.3}
		for i in rng.randi_range(0, 2):
			spells[i] = {"card": take.call(), "face_up": rng.randf() < 0.3}
		var hand := []
		for i in rng.randi_range(3, 6):
			hand.append(take.call())
		return {"name": name, "lp": lp, "hand": hand, "deck": rng.randi_range(18, 30), "extra": rng.randi_range(0, 4),
			"grave": [take.call(), take.call()], "banished": [], "monsters": monsters, "spells": spells, "field": null}
	return {"turn": rng.randi_range(3, 8), "phase": "main1", "active": 0,
		"players": [side.call("You", rng.randi_range(3, 8) * 500), side.call("Rival", rng.randi_range(2, 8) * 500)]}
