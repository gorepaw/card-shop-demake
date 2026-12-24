class_name HelpPanel
extends CanvasLayer
## "How to play": a few pages of controls and the shop loop, over a paused
## game. Left/Right turn pages; A or B closes. Opened from the title menu
## and the terminal.

signal closed

const PAGES := [
	["CONTROLS", [
		"WASD / arrows    move, pick in menus",
		"Space / Enter    use, talk, confirm   (A)",
		"Shift / Esc      back, cancel         (B)",
		"Tab              duel phase menu      (START)",
		"E (hold)         speed time up        (R)",
		"Q (hold)         bigger price steps   (L)",
		"F9  bug report        F10  debug panel",
		"Z/X work as A/B too; gamepads and touch work.",
	]],
	["A DAY IN THE SHOP", [
		"Before 9:00, stock the shelves from the backroom",
		"and set prices (Left/Right at a shelf).",
		"Order boxes and open packs at the terminal.",
		"Customers browse, then queue at the register:",
		"ring them up before they give up.",
		"Sellers bring cards: make a buylist offer.",
		"The singles case sells singles at your markup.",
		"The shop closes at 18:00; the summary saves.",
	]],
	["GROWING", [
		"Good prices and short lines build reputation,",
		"and reputation brings more visitors.",
		"Staff & renovation: hire a clerk and a stocker,",
		"add shelves and the tournament tables.",
		"Events: locals, sealed and release nights,",
		"sanctioned tournaments once you're known.",
		"Sets release on their real dates: pre-order.",
		"Regulars come back; keep them happy.",
	]],
	["DUELS", [
		"Build a deck at the play table from your cards.",
		"Talk to a customer (Space) to challenge them;",
		"each side antes a random card from their deck.",
		"Play in your own locals at closing time.",
		"In a duel: Space on a card lists what it can do,",
		"Shift or Tab opens the phase menu.",
		"What wins locals becomes the local meta",
		"and pushes those cards' prices up.",
	]],
	["PLAYTESTING", [
		"F9 (or BUG / Options): type what happened.",
		"It saves a screenshot, your save and recent",
		"errors on this computer for Claude to read.",
		"F10 (or Options): the debug panel. Cash,",
		"reputation, skip days, spawn customers,",
		"win a duel, two save slots, the error log.",
		"Skipping days pays rent and moves the market.",
		"Thanks for testing!",
	]],
]

var _page := 0
var _was_paused := false
var _panel: PanelContainer
var _label: Label


func _ready() -> void:
	layer = 112
	process_mode = Node.PROCESS_MODE_ALWAYS
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = UITheme.get_theme()
	add_child(root)
	_panel = PanelContainer.new()
	_panel.add_theme_stylebox_override("panel", UITheme.window_style())
	_panel.position = Vector2(24, 24)
	_panel.custom_minimum_size = Vector2(336, 0)
	_panel.hide()
	root.add_child(_panel)
	_label = Label.new()
	_panel.add_child(_label)


func is_open() -> bool:
	return _panel.visible


func open(page := 0) -> void:
	_page = clampi(page, 0, PAGES.size() - 1)
	_was_paused = get_tree().paused
	get_tree().paused = true
	_panel.show()
	_refresh()


func close() -> void:
	if not is_open():
		return
	_panel.hide()
	get_tree().paused = _was_paused
	closed.emit()



func _refresh() -> void:
	var p: Array = PAGES[_page]
	var text := "%s   (%d/%d)\n\n%s\n\n< >  page     Z:  close" % [p[0], _page + 1, PAGES.size(), "\n".join(p[1])]
	_label.text = Game.keys(text)


func _input(event: InputEvent) -> void:
	if not is_open() or event is InputEventMouse:
		return
	if event.is_action_pressed("debug_panel") or event.is_action_pressed("debug_report"):
		return
	if event.is_action_pressed("ui_left") or event.is_action_pressed("ui_right"):
		_page = wrapi(_page + (1 if event.is_action_pressed("ui_right") else -1), 0, PAGES.size())
		Audio.play("sfx_cursor")
		_refresh()
	elif event.is_action_pressed("gba_a") or event.is_action_pressed("gba_b"):
		Audio.play("sfx_cancel")
		close()
	get_viewport().set_input_as_handled()
