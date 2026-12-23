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


# ------------------------------------------------------------------ drawing

func _draw() -> void:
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
		var card := selected_card()
		if not card.is_empty():
			inspect.emit(card)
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
