class_name TouchPad
extends Control
## On-screen GBA buttons for touchscreens (Android, touch laptops): a d-pad,
## A/B, L/R and Start/Select drawn over the game, half transparent. Each
## touch presses the action under it (multi-touch; sliding over the d-pad
## changes direction) through the same input actions the keyboard uses.
## Game adds it when a touchscreen is present, or with --touch.

const DPAD_CENTER := Vector2(36, 166)
const DPAD_CELL := 15.0
const ROUND := {               # action -> [center, radius, label]
	"gba_a": [Vector2(358, 160), 13.0, "A"],
	"gba_b": [Vector2(330, 180), 13.0, "B"],
}
const PILLS := {               # action -> [rect, label]
	"gba_l": [Rect2(0, 16, 26, 12), "L"],
	"gba_r": [Rect2(358, 16, 26, 12), "R"],
	"debug_report": [Rect2(326, 16, 28, 12), "BUG"],
	"gba_select": [Rect2(14, 124, 26, 9), "SEL"],
	"gba_start": [Rect2(344, 128, 30, 9), "START"],
}
const DIRS := {"ui_up": Vector2(0, -1), "ui_down": Vector2(0, 1), "ui_left": Vector2(-1, 0), "ui_right": Vector2(1, 0)}
const IDLE := Color(0.97, 0.97, 0.94, 0.28)
const LIT := Color(0.97, 0.97, 0.94, 0.62)
const INK := Color(0.13, 0.09, 0.16, 0.5)

var _touches := {}             # touch index -> action held


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	process_mode = Node.PROCESS_MODE_ALWAYS


## The action under a point in viewport pixels, or "".
static func action_at(p: Vector2) -> String:
	var d := (p - DPAD_CENTER) / DPAD_CELL
	if absf(d.x) <= 1.6 and absf(d.y) <= 1.6 and d.length() > 0.35:
		if absf(d.x) > absf(d.y):
			return "ui_right" if d.x > 0 else "ui_left"
		return "ui_down" if d.y > 0 else "ui_up"
	for action in ROUND:
		if p.distance_to(ROUND[action][0]) <= ROUND[action][1] + 4:
			return action
	for action in PILLS:
		if (PILLS[action][0] as Rect2).grow(3).has_point(p):
			return action
	return ""


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventScreenTouch:
		var held: String = _touches.get(event.index, "")
		if event.pressed:
			var action := action_at(event.position)
			if action != "":
				_hold(event.index, action)
				get_viewport().set_input_as_handled()
		elif held != "":
			_hold(event.index, "")
			get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag and _touches.has(event.index):
		var held: String = _touches[event.index]
		if DIRS.has(held):  # slide between directions
			var action := action_at(event.position)
			if DIRS.has(action) and action != held:
				_hold(event.index, action)
		get_viewport().set_input_as_handled()


func _hold(index: int, action: String) -> void:
	var old: String = _touches.get(index, "")
	if old != "":
		_touches.erase(index)
		if not _touches.values().has(old):
			_send(old, false)
	if action != "":
		_touches[index] = action
		_send(action, true)
	queue_redraw()


static func _send(action: String, pressed: bool) -> void:
	var ev := InputEventAction.new()
	ev.action = action
	ev.pressed = pressed
	Input.parse_input_event(ev)


## Lets go of everything (the window lost focus, the pad was hidden).
func release_all() -> void:
	for i in _touches.keys():
		_hold(i, "")


func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_VISIBILITY_CHANGED]:
		release_all()


func _draw() -> void:
	var held := _touches.values()
	# d-pad: a plus of three-by-three cells
	for action in DIRS:
		var c: Vector2 = DPAD_CENTER + DIRS[action] * DPAD_CELL
		var r := Rect2(c - Vector2.ONE * DPAD_CELL / 2, Vector2.ONE * DPAD_CELL)
		draw_rect(r, LIT if held.has(action) else IDLE)
		draw_rect(r, INK, false)
		_arrow(c, DIRS[action])
	draw_rect(Rect2(DPAD_CENTER - Vector2.ONE * DPAD_CELL / 2, Vector2.ONE * DPAD_CELL), IDLE)
	var font := UITheme.font()
	for action in ROUND:
		var c: Vector2 = ROUND[action][0]
		var rad: float = ROUND[action][1]
		draw_circle(c, rad, LIT if held.has(action) else IDLE)
		draw_arc(c, rad, 0, TAU, 24, INK, 1.0)
		_label(font, ROUND[action][2], c)
	for action in PILLS:
		var r: Rect2 = PILLS[action][0]
		draw_rect(r, LIT if held.has(action) else IDLE)
		draw_rect(r, INK, false)
		_label(font, PILLS[action][1], r.get_center())


func _arrow(c: Vector2, dir: Vector2) -> void:
	var side := Vector2(-dir.y, dir.x)
	var tip := c + dir * 4
	draw_colored_polygon(PackedVector2Array([tip, c - dir * 2 + side * 3, c - dir * 2 - side * 3]), INK)


func _label(font: Font, text: String, center: Vector2) -> void:
	if font == null:
		return
	var size := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, UITheme.FONT_SIZE)
	draw_string(font, (center + Vector2(-size.x / 2, 3)).round(), text, HORIZONTAL_ALIGNMENT_LEFT, -1,
		UITheme.FONT_SIZE, INK)
