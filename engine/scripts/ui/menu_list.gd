class_name MenuList
extends PanelContainer
## Keyboard/gamepad list menu with a ">" cursor. Up/Down move, A chooses,
## B cancels, Left/Right emit `adjusted` (for prices, quantities).
## Rows may carry graphics: an icon before the text, and a label image that
## replaces the text (the duel's command icons, YES/NO).

signal chosen(index: int)
signal cancelled
signal adjusted(index: int, delta: int)
signal moved(index: int)

var title := ""
var index := 0
var max_visible := 6            # rows shown before the list scrolls
var _scroll := 0
var _items: PackedStringArray = []
var _graphics: Array = []       # per item: null or {icon: Texture2D|null, label: Texture2D|null}
var _box: VBoxContainer
var _title_label: Label


func _init() -> void:
	add_theme_stylebox_override("panel", UITheme.window_style())
	_box = VBoxContainer.new()
	_box.add_theme_constant_override("separation", 0)
	add_child(_box)
	_title_label = Label.new()
	_title_label.add_theme_color_override("font_color", UITheme.C_GOLD)
	_box.add_child(_title_label)


func set_items(items: PackedStringArray, keep_index := true, graphics := []) -> void:
	_items = items
	_graphics = graphics
	if not keep_index:
		index = 0
		_scroll = 0
	index = clampi(index, 0, max(_items.size() - 1, 0))
	_refresh()


func _refresh() -> void:
	_title_label.text = title
	_title_label.visible = title != ""
	if index < _scroll:
		_scroll = index
	elif index >= _scroll + max_visible:
		_scroll = index - max_visible + 1
	_scroll = clampi(_scroll, 0, max(_items.size() - max_visible, 0))
	var rows: int = min(_items.size(), max_visible)
	while _box.get_child_count() - 1 < rows:
		_box.add_child(_new_row())
	while _box.get_child_count() - 1 > rows:
		var last := _box.get_child(_box.get_child_count() - 1)
		_box.remove_child(last)
		last.queue_free()
	for r in rows:
		var i := _scroll + r
		var row: HBoxContainer = _box.get_child(r + 1)
		var more_up := r == 0 and _scroll > 0
		var more_down := r == rows - 1 and _scroll + rows < _items.size()
		var marker := "^" if more_up else ("v" if more_down else " ")
		var g: Dictionary = _graphics[i] if i < _graphics.size() and _graphics[i] is Dictionary else {}
		var color := UITheme.C_TEXT if i == index else UITheme.C_DIM
		var cursor: Label = row.get_child(0)
		var icon: TextureRect = row.get_child(1)
		var art: TextureRect = row.get_child(2)
		var text: Label = row.get_child(3)
		cursor.text = "> " if i == index else "  "
		icon.texture = g.get("icon")
		icon.visible = icon.texture != null
		art.texture = g.get("label")
		art.visible = art.texture != null
		text.text = ("" if art.visible else _items[i]) + ("" if marker == " " else "  " + marker)
		text.visible = text.text != ""
		for l in [cursor, text]:
			l.add_theme_color_override("font_color", color)
		var tint := Color.WHITE if i == index else Color(0.55, 0.55, 0.65)
		icon.modulate = tint
		art.modulate = tint
	if title != "" and _items.size() > max_visible:
		_title_label.text = "%s  %d/%d" % [title, index + 1, _items.size()]


## A row: cursor, icon, label image, text.
func _new_row() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 1)
	var cursor := Label.new()
	cursor.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(cursor)
	for i in 2:
		var t := TextureRect.new()
		t.stretch_mode = TextureRect.STRETCH_KEEP
		t.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		t.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(t)
	var text := Label.new()
	text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(text)
	return row


func _unhandled_input(event: InputEvent) -> void:
	if not visible or _items.is_empty():
		return
	if event.is_action_pressed("ui_up"):
		index = wrapi(index - 1, 0, _items.size())
		_refresh()
		Audio.play("sfx_cursor")
		moved.emit(index)
	elif event.is_action_pressed("ui_down"):
		index = wrapi(index + 1, 0, _items.size())
		_refresh()
		Audio.play("sfx_cursor")
		moved.emit(index)
	elif event.is_action_pressed("ui_left"):
		adjusted.emit(index, -1)
	elif event.is_action_pressed("ui_right"):
		adjusted.emit(index, 1)
	elif event.is_action_pressed("gba_a"):
		Audio.play("sfx_confirm")
		chosen.emit(index)
	elif event.is_action_pressed("gba_b"):
		Audio.play("sfx_cancel")
		cancelled.emit()
	else:
		return
	get_viewport().set_input_as_handled()
