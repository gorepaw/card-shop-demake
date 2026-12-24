class_name DebugPanel
extends CanvasLayer
## F10 (or Options > Debug panel): playtest tools over a paused game. The top
## shows the build, FPS, errors and the shop's numbers; the list runs actions
## the current scene offers (a node in the "debug_target" group with
## debug_actions() -> [[label, id], ...] and debug_run(id) -> message).

var _was_paused := false
var _panel: PanelContainer
var _info: Label
var _list: MenuList
var _ids: Array[String] = []
var _showing_log := false
var _message := ""
var _reports := 0


func _ready() -> void:
	layer = 115
	process_mode = Node.PROCESS_MODE_ALWAYS
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = UITheme.get_theme()
	add_child(root)
	_panel = PanelContainer.new()
	_panel.add_theme_stylebox_override("panel", UITheme.window_style())
	_panel.position = Vector2(4, 4)
	_panel.custom_minimum_size = Vector2(376, 0)
	_panel.hide()
	root.add_child(_panel)
	_info = Label.new()
	_panel.add_child(_info)
	_list = MenuList.new()
	_list.title = "ACTIONS"
	_list.max_visible = 11
	_list.position = Vector2(4, 50)
	_list.set_process_unhandled_input(false)   # driven from _input, ahead of the game's menus
	_list.chosen.connect(_on_chosen)
	_list.cancelled.connect(close)
	_list.hide()
	root.add_child(_list)


func is_open() -> bool:
	return _panel.visible


func toggle() -> void:
	if is_open():
		close()
	else:
		open()


func open() -> void:
	_was_paused = get_tree().paused
	get_tree().paused = true
	_showing_log = false
	_message = ""
	_panel.show()
	_list.show()
	_rebuild(false)


func close() -> void:
	if not is_open():
		return
	_panel.hide()
	_list.hide()
	get_tree().paused = _was_paused


func _input(event: InputEvent) -> void:
	if not is_open() or event is InputEventMouse:
		return
	if event.is_action_pressed("debug_panel") or event.is_action_pressed("debug_report"):
		return  # Game handles these
	if _showing_log and (event.is_action_pressed("gba_a") or event.is_action_pressed("gba_b")):
		_showing_log = false
		_rebuild(true)
	else:
		_list._unhandled_input(event)
	get_viewport().set_input_as_handled()


func _process(_delta: float) -> void:
	if is_open() and not _showing_log:
		_info.text = _header()


func _target() -> Node:
	return get_tree().get_first_node_in_group("debug_target")


func _rebuild(keep: bool) -> void:
	var labels := PackedStringArray()
	_ids.clear()
	var t := _target()
	if t != null:
		for a in t.debug_actions():
			labels.append(a[0])
			_ids.append(a[1])
	for a in [["Error log (%d)" % Game.error_log.error_count, "_log"], ["Close (F10)", "_close"]]:
		labels.append(a[0])
		_ids.append(a[1])
	_reports = BugReport.count()
	_list.show()
	_list.set_items(labels, keep)
	_info.text = _header()


func _header() -> String:
	var lines := PackedStringArray(["DEBUG  build %s  %d fps  errors %d  reports %d" % [
		BuildInfo.version(), Engine.get_frames_per_second(), Game.error_log.error_count, _reports]])
	var st: ShopState = Game.state
	if st != null:
		lines.append("%s  day %d  %s  rep %.1f" % [st.date(), st.day, GameDate.money(st.cash), st.reputation])
	lines.append(_message if _message != "" else "A: run   B/F10: close   F9: bug report")
	return "\n".join(lines)


func _on_chosen(i: int) -> void:
	match _ids[i]:
		"_close":
			close()
		"_log":
			_showing_log = true
			var errs := Game.error_log.errors()
			_info.text = "ERRORS (newest last)  A/B: back\n" + ("\n".join(errs.slice(-14).map(func(e): return e.left(74))) if not errs.is_empty() else "None so far.")
			_list.hide()
		var id:
			var t := _target()
			_message = str(t.debug_run(id)) if t != null else ""
			if is_open():
				_rebuild(true)
