class_name BugReport
extends CanvasLayer
## F9 (or the BUG touch button, or Options): freezes the game, takes a
## screenshot and asks what happened. Saving writes one folder per report
## under user://bug_reports/<time>/:
##   report.json     the message, build, where you were, recent errors/output
##   screenshot.png  the screen before the box opened
##   save.json       the full game state at that moment
## Nothing is sent anywhere: tools/dev/reports.py lists new reports from a
## checkout, and the maintainer's Claude session reads them from there.

const DIR := "user://bug_reports"

var _shot: Image
var _was_paused := false
var _box: TextEdit
var _panel: PanelContainer
var _toast: Label
var _toast_time := 0.0


func _ready() -> void:
	layer = 120
	process_mode = Node.PROCESS_MODE_ALWAYS
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = UITheme.get_theme()
	add_child(root)

	_panel = PanelContainer.new()
	_panel.add_theme_stylebox_override("panel", UITheme.window_style())
	_panel.position = Vector2(16, 20)
	_panel.custom_minimum_size = Vector2(352, 150)
	_panel.hide()
	root.add_child(_panel)
	var col := VBoxContainer.new()
	_panel.add_child(col)
	var title := Label.new()
	title.text = "BUG REPORT"
	col.add_child(title)
	var hint := Label.new()
	hint.text = "What happened? What did you expect?"
	col.add_child(hint)
	_box = TextEdit.new()
	_box.custom_minimum_size = Vector2(340, 84)
	_box.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	col.add_child(_box)
	var row := HBoxContainer.new()
	col.add_child(row)
	var send := Button.new()
	send.text = "Send (Ctrl+Enter)"
	send.pressed.connect(_send)
	row.add_child(send)
	var cancel := Button.new()
	cancel.text = "Cancel (Esc)"
	cancel.pressed.connect(close)
	row.add_child(cancel)

	_toast = Label.new()
	_toast.position = Vector2(8, 188)
	_toast.add_theme_color_override("font_color", UITheme.C_HUD_GOLD)
	_toast.hide()
	root.add_child(_toast)


func is_open() -> bool:
	return _panel.visible


func open() -> void:
	if is_open():
		return
	_shot = get_viewport().get_texture().get_image()
	_was_paused = get_tree().paused
	get_tree().paused = true
	_box.text = ""
	_panel.show()
	_box.grab_focus()


func close() -> void:
	if not is_open():
		return
	_panel.hide()
	_box.release_focus()
	get_tree().paused = _was_paused


func _input(event: InputEvent) -> void:
	if not is_open() or not (event is InputEventKey) or not event.pressed:
		return
	if event.keycode == KEY_ESCAPE:
		close()
		get_viewport().set_input_as_handled()
	elif event.keycode in [KEY_SHIFT, KEY_TAB, KEY_CTRL, KEY_ALT]:
		# bare modifiers reach the game's menus behind the box (Shift is B)
		get_viewport().set_input_as_handled()
	elif event.keycode in [KEY_ENTER, KEY_KP_ENTER] and event.ctrl_pressed:
		_send()
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if _toast_time > 0.0:
		_toast_time -= delta
		if _toast_time <= 0.0:
			_toast.hide()


func _send() -> void:
	var msg := _box.text.strip_edges()
	if msg == "":
		_box.placeholder_text = "Type a few words first."
		return
	var path := write(DIR, msg, _shot, Game.report_context())
	close()
	toast("Report saved. Thanks!" if path != "" else "Couldn't save the report!")


func toast(text: String) -> void:
	_toast.text = text
	_toast.show()
	_toast_time = 3.0


## Writes a report folder; returns its path ("" on failure).
static func write(root: String, message: String, shot: Image, context: Dictionary) -> String:
	var stamp := Time.get_datetime_string_from_system(false, true).replace(":", "").replace(" ", "-").replace("T", "-")
	var dir := root.path_join(stamp)
	var n := 1
	while DirAccess.dir_exists_absolute(dir):
		n += 1
		dir = root.path_join("%s-%d" % [stamp, n])
	if DirAccess.make_dir_recursive_absolute(dir) != OK:
		return ""
	var report := {"message": message, "time": Time.get_datetime_string_from_system(false, true)}
	var save = context.get("save", null)
	for k in context:
		if k != "save":
			report[k] = context[k]
	var f := FileAccess.open(dir.path_join("report.json"), FileAccess.WRITE)
	if f == null:
		return ""
	f.store_string(JSON.stringify(report, "  "))
	f.close()
	if save != null:
		var s := FileAccess.open(dir.path_join("save.json"), FileAccess.WRITE)
		if s:
			s.store_string(JSON.stringify(save))
			s.close()
	if shot != null:
		shot.save_png(dir.path_join("screenshot.png"))
	return dir


static func count(root := DIR) -> int:
	if not DirAccess.dir_exists_absolute(root):
		return 0
	return Array(DirAccess.get_directories_at(root)).filter(func(d): return not d.begins_with("_")).size()
