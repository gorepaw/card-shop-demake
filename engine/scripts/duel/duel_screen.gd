class_name DuelScreen
extends Control
## A live duel on screen: DuelField for the board, a MenuList for prompts.
## On your turn, A on a card lists what it can do; Start or B opens the
## phase menu (battle, end turn, cards the cursor can't reach, surrender).
## Choosing cards that are all on the field or in your hand happens on the
## field: the choices blink, A picks, Start confirms, B cancels.
## The rival's moves play out with a short pause per event.

signal finished(winner: int)        # 0 you, 1 rival, 2 draw
signal message(text: String)        # event lines for the footer
signal inspect(card: Dictionary)

const EVENT_PAUSE := 0.45

var session: DuelSession
var prompts: DuelPrompts
var field: DuelField
var menu: MenuList

## What to show in the footer when no event line is up.
var status := ""
var _ctx: Dictionary = {}
var _pick: Dictionary = {}          # field picking: {cards, multi, cancel, picked, title}           # the open menu: {kind, items, multi, picked, cancel}
var _busy := false                  # stepping the engine
var _over := false


func _init() -> void:
	size = Vector2(384, 216)
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	field = DuelField.new()
	field.duel_mode = true
	field.picked.connect(_on_picked)
	field.menu_requested.connect(_on_start)
	field.back_requested.connect(_on_back)
	add_child(field)
	menu = MenuList.new()
	menu.position = Vector2(4, 100)
	menu.custom_minimum_size = Vector2(136, 0)
	menu.max_visible = 6
	menu.process_mode = Node.PROCESS_MODE_ALWAYS
	menu.chosen.connect(_on_chosen)
	menu.cancelled.connect(_on_cancelled)
	menu.adjusted.connect(_on_adjusted)
	menu.hide()
	add_child(menu)


## Starts showing a session that start() already set up.
func begin(s: DuelSession) -> void:
	session = s
	prompts = DuelPrompts.new(s)
	_over = false
	_ctx = {}
	menu.hide()
	show()
	field.show_state(s.field_state())
	field.set_process_unhandled_input(false)
	_advance()


## Re-enables input after the shop showed a card.
func resume() -> void:
	if menu.visible:
		menu.set_process_unhandled_input(true)
	else:
		field.set_process_unhandled_input(true)


func _advance() -> void:
	if _busy:
		return
	_busy = true
	while true:
		var r := session.step()
		var lines := session.take_events()
		for s in session.take_sounds():
			Audio.play(s)
		var keys := {}
		for loc in session.take_marks():
			keys[_key(loc)] = loc.get("mark", "use")
		field.flash = keys
		field.thinking = session.active != DuelSession.HUMAN
		field.update_state(session.field_state())
		if not lines.is_empty():
			message.emit(" ".join(lines.slice(-2)))
		if r == "end":
			_busy = false
			_end()
			return
		if r == "prompt":
			if session.retried:
				message.emit("That can't be done. Choose again.")
			var auto := prompts.auto(session.prompt)
			if not auto.is_empty():
				session.answer(auto)
				continue
			break
		if not lines.is_empty() and is_inside_tree():
			await get_tree().create_timer(EVENT_PAUSE * mini(lines.size(), 3), true).timeout
	field.flash = {}
	field.thinking = false
	_busy = false
	_ask()


## Shows the current prompt: the field for idle/battle, a menu otherwise.
func _ask() -> void:
	var m := session.prompt
	if int(m["type"]) in [Ocg.MSG_SELECT_IDLECMD, Ocg.MSG_SELECT_BATTLECMD]:
		menu.hide()
		field.set_process_unhandled_input(true)
		var where := "Main phase" if int(m["type"]) == Ocg.MSG_SELECT_IDLECMD else "Battle phase"
		status = "%s. Z: act on a card  X/Enter: phase menu" % where
		return
	var p := prompts.menu(m)
	if int(m["type"]) in [Ocg.MSG_SELECT_CARD, Ocg.MSG_SELECT_TRIBUTE] \
			and m["cards"].all(func(c): return DuelPrompts.reachable(c)):
		_begin_pick(m, p)
		return
	status = "Z: choose" + ("  X: cancel" if p["cancel"] != null else "")
	_open(p["title"], p["items"], "prompt", p["multi"], p["cancel"])


func _begin_pick(m: Dictionary, p: Dictionary) -> void:
	_pick = {"cards": m["cards"], "multi": p["multi"], "cancel": p["cancel"], "picked": [], "title": p["title"]}
	var keys := {}
	for c in m["cards"]:
		keys[_key(c)] = true
	field.selectable = keys
	field.chosen = {}
	field.focus_loc(m["cards"][0])
	menu.hide()
	field.set_process_unhandled_input(true)
	_pick_status()


func _pick_status() -> void:
	var multi = _pick["multi"]
	status = "%s  Z: pick%s%s" % [_pick["title"],
		"  Enter: done (%d)" % _pick["picked"].size() if multi != null else "",
		"  X: cancel" if _pick["cancel"] != null else ""]
	message.emit(status)


static func _key(c: Dictionary) -> String:
	return DuelField.loc_key(int(c["controller"]), int(c["location"]), int(c["sequence"]))


func _end_pick() -> void:
	_pick = {}
	field.selectable = {}
	field.chosen = {}
	field.queue_redraw()


func _open(title: String, items: Array, kind: String, multi = null, cancel = null) -> void:
	_ctx = {"kind": kind, "items": items, "multi": multi, "picked": [], "cancel": cancel}
	field.set_process_unhandled_input(false)
	menu.title = title.substr(0, 26)
	menu.set_items(_labels(), false, _graphics())
	menu.show()
	menu.set_process_unhandled_input(true)


func _labels() -> PackedStringArray:
	var out := PackedStringArray()
	for i in _ctx["items"].size():
		var label: String = _ctx["items"][i]["label"]
		if _ctx["multi"] != null:
			label = ("* " if i in _ctx["picked"] else "  ") + label
		out.append(label.substr(0, 24))
	if _ctx["multi"] != null:
		out.append("OK (%d picked)" % _ctx["picked"].size())
	return out


## Per-item menu graphics from the dump's UI, when it's been imported: the
## item's "icon" (16x16 command icon, or a whole label image with
## "art_only"), and its label image when "art" says the text matches it.
func _graphics() -> Array:
	var out := []
	if _ctx["multi"] != null:
		return out
	for item in _ctx["items"]:
		var key: String = item.get("icon", "")
		if key == "" or not DuelSkin.has(key):
			out.append(null)
		elif item.get("art_only", false):
			out.append({"label": DuelSkin.tex(key)})
		else:
			var art: bool = item.get("art", false) and DuelSkin.has(key + "_label")
			out.append({"icon": DuelSkin.tex(key), "label": DuelSkin.tex(key + "_label") if art else null})
	return out


func _close_menu() -> void:
	menu.hide()
	_ctx = {}
	field.set_process_unhandled_input(true)


func _respond(response: PackedByteArray) -> void:
	menu.hide()
	_ctx = {}
	_end_pick()
	session.answer(response)
	_advance()


# ------------------------------------------------------------------ input

func _on_picked(loc: Dictionary) -> void:
	if _busy or _over or session.prompt.is_empty():
		return
	if not _pick.is_empty():
		var k := DuelField.loc_key(int(loc["controller"]), int(loc["location"]), int(loc["sequence"]))
		var idx := -1
		for i in _pick["cards"].size():
			if _key(_pick["cards"][i]) == k:
				idx = i
		if idx < 0:
			return
		var multi = _pick["multi"]
		if multi == null:
			_respond(OcgResponses.select_cards([idx]))
			return
		if idx in _pick["picked"]:
			_pick["picked"].erase(idx)
			field.chosen.erase(k)
		elif _pick["picked"].size() < int(multi["max"]):
			_pick["picked"].append(idx)
			field.chosen[k] = true
		_pick_status()
		return
	var items: Array = prompts.commands_for(session.prompt, int(loc["controller"]), int(loc["location"]),
		int(loc["sequence"]))
	var card := field.selected_card()
	if not card.is_empty():
		items.append({"label": "View card", "view": card, "icon": "cmd_view", "art": true})
	if items.is_empty():
		return
	items.append({"label": "Back", "back": true})
	_open(str(card.get("name", "Card")) if not card.is_empty() else "Card", items, "commands")


func _on_start() -> void:
	if not _pick.is_empty():
		var multi = _pick["multi"]
		if multi == null:
			return
		var n: int = _pick["picked"].size()
		if n < int(multi["min"]) or n > int(multi["max"]):
			message.emit("Pick %s." % prompts._range_text(int(multi["min"]), int(multi["max"])))
			return
		_respond(multi["build"].call(_pick["picked"].duplicate()))
		return
	_on_phase_menu()


func _on_back() -> void:
	if not _pick.is_empty():
		if _pick["cancel"] != null:
			_respond(_pick["cancel"])
		return
	_on_phase_menu()


func _on_phase_menu() -> void:
	if _busy or _over or session.prompt.is_empty():
		return
	var items: Array = prompts.phase_menu(session.prompt)["items"]
	items.append({"label": "Surrender", "surrender": true, "icon": "cmd_surrender", "art": true})
	items.append({"label": "Back", "back": true})
	_open("PHASE", items, "phase")


func _on_chosen(i: int) -> void:
	if _over:
		_finish()
		return
	if _ctx.is_empty():
		return
	var multi = _ctx["multi"]
	if multi != null:
		if i == _ctx["items"].size():   # OK
			var n: int = _ctx["picked"].size()
			if n < int(multi["min"]) or n > int(multi["max"]):
				message.emit("Pick %s." % prompts._range_text(int(multi["min"]), int(multi["max"])))
				return
			_respond(multi["build"].call(_ctx["picked"].duplicate()))
			return
		if i in _ctx["picked"]:
			_ctx["picked"].erase(i)
		elif _ctx["picked"].size() < int(multi["max"]):
			_ctx["picked"].append(i)
		menu.set_items(_labels(), true, _graphics())
		return
	var item: Dictionary = _ctx["items"][i]
	if item.get("back", false):
		_close_menu()
	elif item.has("view"):
		menu.set_process_unhandled_input(false)
		inspect.emit(item["view"])
	elif item.get("surrender", false):
		menu.hide()
		session.winner = 1
		_end()
	elif item.has("response"):
		_respond(item["response"])


## Left/Right in a long list (naming a card) jumps to the previous or next
## starting letter.
func _on_adjusted(i: int, delta: int) -> void:
	if _ctx.is_empty() or _ctx["items"].size() < 20:
		return
	var items: Array = _ctx["items"]
	var first := func(k: int) -> String: return str(items[k]["label"]).substr(0, 1).to_upper()
	var here: String = first.call(i)
	var j := i
	while j + delta >= 0 and j + delta < items.size():
		j += delta
		if first.call(j) != here:
			break
	if delta < 0:   # land on the first item of that letter
		var letter: String = first.call(j)
		while j > 0 and first.call(j - 1) == letter:
			j -= 1
	menu.index = j
	menu.set_items(_labels(), true, _graphics())
	message.emit("Left/Right: jump by letter")


func _on_cancelled() -> void:
	if _over:
		_finish()
		return
	if _ctx.is_empty():
		return
	if _ctx["kind"] in ["commands", "phase"]:
		_close_menu()
	elif _ctx["cancel"] != null:
		_respond(_ctx["cancel"])


# ------------------------------------------------------------------ end

func _end() -> void:
	_over = true
	field.set_process_unhandled_input(false)
	var text: String = ["You win the duel!", "You lost the duel.", "The duel is a draw."][clampi(session.winner, 0, 2)]
	Audio.jingle("jingle_win" if session.winner == 0 else "jingle_lose", "music_shop")
	status = text
	_open(text, [{"label": "Leave the table"}], "end")


## Debug panel: ends the duel now with this winner (0 you, 1 rival, 2 draw).
func debug_end(who: int) -> void:
	if session == null or _over:
		return
	menu.hide()
	session.winner = who
	if not _busy:
		_end()


## What a bug report should know about the duel.
func report_context() -> Dictionary:
	if session == null:
		return {}
	return {"turn": session.turn, "phase": session.phase, "active": session.active, "winner": session.winner,
		"status": status, "board": session.field_state(), "log": session.history + session.events,
		"prompt_type": int(session.prompt.get("type", -1)) if not session.prompt.is_empty() else -1}


func _finish() -> void:
	menu.hide()
	hide()
	finished.emit(session.winner)
