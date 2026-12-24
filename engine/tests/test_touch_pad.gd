extends RefCounted
## Touch pad hit areas: each button maps to its input action.


func run(t) -> void:
	var c := TouchPad.DPAD_CENTER
	var cell := TouchPad.DPAD_CELL
	t.check("d-pad up", TouchPad.action_at(c + Vector2(0, -cell)) == "ui_up")
	t.check("d-pad down", TouchPad.action_at(c + Vector2(0, cell)) == "ui_down")
	t.check("d-pad left", TouchPad.action_at(c + Vector2(-cell, 0)) == "ui_left")
	t.check("d-pad right", TouchPad.action_at(c + Vector2(cell, 0)) == "ui_right")
	t.check("d-pad centre is dead", TouchPad.action_at(c) == "")
	t.check("A", TouchPad.action_at(TouchPad.ROUND["gba_a"][0]) == "gba_a")
	t.check("B", TouchPad.action_at(TouchPad.ROUND["gba_b"][0]) == "gba_b")
	for action in TouchPad.PILLS:
		t.check(action, TouchPad.action_at((TouchPad.PILLS[action][0] as Rect2).get_center()) == action)
	t.check("middle of the screen is free", TouchPad.action_at(Vector2(192, 108)) == "")
