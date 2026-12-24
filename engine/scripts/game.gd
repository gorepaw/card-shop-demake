extends Node
## Global game session: shop state, save/load, GBA-style input actions.

const SAVE_PATH := "user://save.json"
const DEV_SAVE_PATH := "user://dev_save.json"   # any dev arg: never touch the real save

var save_path := SAVE_PATH
var state: ShopState
var rng := RandomNumberGenerator.new()
const TOUCH_MODES := ["auto", "on", "off"]
var fullscreen := false
var touch_mode := "auto"
var _touch_pad: TouchPad
var error_log := ErrorLog.new()
var bug_report: BugReport
var debug_panel: DebugPanel
var help_panel: HelpPanel
var touch := false                  # on-screen buttons are up (keys() names them)


const ANDROID_ARGS := "user://dev_args.txt"
var _user_args: PackedStringArray = []
var _user_args_read := false


## Dev args: the command line after `--`; in web builds, the page URL's query
## (`?--new-game&--day=300&--duel`). Android debug builds also read one flag
## per line from user://dev_args.txt (push it with `adb shell run-as <pkg>`).
func user_args() -> PackedStringArray:
	if not _user_args_read:
		_user_args_read = true
		_user_args = OS.get_cmdline_user_args()
		if OS.has_feature("web"):
			var query = JavaScriptBridge.eval("window.location.search", true)
			if query is String and query.length() > 1:
				for part in query.substr(1).split("&", false):
					_user_args.append(part.uri_decode())
		if OS.has_feature("android") and OS.is_debug_build() and FileAccess.file_exists(ANDROID_ARGS):
			for line in FileAccess.get_file_as_string(ANDROID_ARGS).split("\n", false):
				_user_args.append(line.strip_edges())
	return _user_args


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS   # F9/F10 work while the game is paused
	OS.add_logger(error_log)
	rng.randomize()
	print("Card Shop Demake, build %s" % BuildInfo.version())
	print("Duel engine: %s" % ("ready" if ClassDB.class_exists("OcgDuel") else "not available"))
	if has_user_flag("--engine-check"):
		var r := EngineCheck.run(EngineData.new(get_node("/root/Packs")), 7)
		print("Engine check: %s, %d turns, winner %d%s" % ["ok" if r["ok"] else "FAILED", r["turns"], r["winner"],
			"" if r["error"] == "" else " (%s)" % r["error"]])
		if DisplayServer.get_name() == "headless":
			get_tree().quit.call_deferred(0 if r["ok"] else 1)
	_setup_input()
	bug_report = BugReport.new()
	add_child(bug_report)
	debug_panel = DebugPanel.new()
	add_child(debug_panel)
	help_panel = HelpPanel.new()
	add_child(help_panel)
	_load_settings()
	_apply_fullscreen()
	_apply_touch()
	if has_user_flag("--mute") or user_value("--auto-days=", "0") != "0":
		Audio.muted = true
	if not user_args().is_empty():
		save_path = DEV_SAVE_PATH
	if has_user_flag("--new-game"):
		new_game()
	else:
		load_game()   # state stays null without a save: the title menu offers a new game
	for arg in user_args():
		if arg.begins_with("--day=") and state:
			state.day = arg.trim_prefix("--day=").to_int()
	_run_cmdline_hooks()


## Dev hooks, passed after `--` on the Godot command line:
##   --touch (on-screen buttons, mouse as a finger)
##   --mute (no music or sound effects; --auto-days mutes too)
##   --engine-check (a quick bot duel from engine data; prints the result,
##    and quits when headless: exit code 1 if it failed)
##   --screenshot=<png path>  --screenshot-delay=<seconds>  --new-game  --day=<n>
##   (shop.gd: --stock-shelves --skip-to-open --terminal --open-pack --fill-case
##    --case --buylist --deck --deck-add --renovate --growth --speed=<x>
##    --rep=<0..100> --locals --events --trade (needs --fill-case) --options
##    --field (board preview) --duel (practice duel; needs --day past the
##    first set, uses a generated deck if yours is not legal)
##    --auto-days=<n>: play n days unattended, print each summary, quit)
func has_user_flag(flag: String) -> bool:
	return user_args().has(flag)


## Value of a `--name=value` dev arg, or `fallback`.
func user_value(prefix: String, fallback := "") -> String:
	for arg in user_args():
		if arg.begins_with(prefix):
			return arg.trim_prefix(prefix)
	return fallback


func _run_cmdline_hooks() -> void:
	var shot := ""
	var delay := 1.0
	for arg in user_args():
		if arg.begins_with("--screenshot="):
			shot = arg.trim_prefix("--screenshot=")
		elif arg.begins_with("--screenshot-delay="):
			delay = arg.trim_prefix("--screenshot-delay=").to_float()
	if shot == "":
		return
	await get_tree().create_timer(delay, true, false, true).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(shot)
	get_tree().quit()


func new_game(pacing := "month_per_week", difficulty := "cozy") -> void:
	state = ShopState.new()
	state.pacing = pacing
	state.difficulty = difficulty
	for i in Regulars.START_COUNT:
		Regulars.add_new(state, rng)
	# A starter box of the newest available product so day 1 is playable.
	var uid := starter_product()
	if uid != "":
		var product: Dictionary = Packs.boosters[uid]
		var key := Inventory.sealed_key(uid, Distributor.edition_for(product, state.date()))
		Inventory.add(state.inventory.sealed, key, Distributor.box_size(product))


## What a new shop starts with: the latest product available on the start
## date, or the first upcoming one (an early "pre-release allocation").
func starter_product() -> String:
	var today := state.date() if state else ShopState.START_DATE
	var avail := Distributor.available(Packs, today).filter(
		func(uid): return not Accessories.is_accessory(Packs.boosters[uid]))
	if not avail.is_empty():
		return avail[-1]
	var soon := Distributor.upcoming(Packs, today, 1)
	return soon[0] if not soon.is_empty() else ""


func save_game() -> bool:
	var f := FileAccess.open(save_path, FileAccess.WRITE)
	if f == null:
		push_error("Game: cannot write save (%s)" % error_string(FileAccess.get_open_error()))
		return false
	f.store_string(JSON.stringify(state.to_dict(), "\t"))
	return true


func load_game() -> bool:
	if not FileAccess.file_exists(save_path):
		return false
	var d = JSON.parse_string(FileAccess.get_file_as_string(save_path))
	if not d is Dictionary:
		push_warning("Game: save unreadable, starting fresh")
		return false
	var loaded := ShopState.from_dict(d)
	if loaded == null:
		push_warning("Game: save is from an older version, starting fresh")
		return false
	state = loaded
	return true


func delete_save() -> void:
	if FileAccess.file_exists(save_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(save_path))


## GBA button map. Keyboard: arrows, Z=A, X=B, Enter=Start, Backspace=Select,
## A/S = L/R. Gamepads map to the matching face buttons.
# ------------------------------------------------------------------ settings
# Player options in user://settings.cfg (Audio keeps its volumes there too).

func _load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(Audio.settings_path()) == OK:
		fullscreen = bool(cfg.get_value("display", "fullscreen", false))
		touch_mode = str(cfg.get_value("input", "touch", "auto"))
	if not TOUCH_MODES.has(touch_mode):
		touch_mode = "auto"


func _save_setting(section: String, key: String, value: Variant) -> void:
	var cfg := ConfigFile.new()
	cfg.load(Audio.settings_path())
	cfg.set_value(section, key, value)
	cfg.save(Audio.settings_path())


## Fullscreen is a desktop option; dev runs (flags after --) stay windowed.
func can_fullscreen() -> bool:
	return OS.has_feature("pc") and DisplayServer.get_name() != "headless"


func set_fullscreen(on: bool) -> void:
	fullscreen = on
	_save_setting("display", "fullscreen", on)
	_apply_fullscreen()


func _apply_fullscreen() -> void:
	if not can_fullscreen() or not user_args().is_empty():
		return
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen else DisplayServer.WINDOW_MODE_WINDOWED)


func set_touch_mode(mode: String) -> void:
	touch_mode = mode if TOUCH_MODES.has(mode) else "auto"
	_save_setting("input", "touch", touch_mode)
	_apply_touch()


## On-screen buttons: "auto" shows them on a touchscreen, "on" always (the
## mouse then acts as a finger), "off" never. --touch forces them on.
func _apply_touch() -> void:
	var want := has_user_flag("--touch") or touch_mode == "on" \
		or (touch_mode == "auto" and DisplayServer.is_touchscreen_available())
	if want and _touch_pad == null:
		var layer := CanvasLayer.new()
		layer.layer = 100
		add_child(layer)
		_touch_pad = TouchPad.new()
		layer.add_child(_touch_pad)
	if _touch_pad != null:
		if not want:
			_touch_pad.release_all()
		_touch_pad.visible = want
	touch = want
	Input.emulate_touch_from_mouse = want and not DisplayServer.is_touchscreen_available()


## F9 bug report and F10 debug panel work everywhere, over any menu.
func _input(event: InputEvent) -> void:
	if event.is_action_pressed("debug_report") and not bug_report.is_open():
		get_viewport().set_input_as_handled()
		if debug_panel.is_open():
			debug_panel.close()
		bug_report.open()
	elif event.is_action_pressed("debug_panel") and not bug_report.is_open():
		get_viewport().set_input_as_handled()
		debug_panel.toggle()


## Everything a bug report records besides the message and screenshot.
func report_context() -> Dictionary:
	var ctx := {
		"build": BuildInfo.version(), "platform": OS.get_name(), "godot": Engine.get_version_info()["string"],
		"dev_args": Array(user_args()), "touch": touch, "cards_loaded": Packs.cards.size(),
		"errors": error_log.errors(), "error_count": error_log.error_count, "output": error_log.lines().slice(-60),
	}
	for n in get_tree().get_nodes_in_group("report_context"):
		ctx[str(n.name).to_snake_case()] = n.report_context()
	if state != null:
		ctx["save"] = state.to_dict()
	return ctx


## Hint text names keyboard keys; with the touch pad, name its buttons.
## Hint strings are written with "Z:" (A), "X:" (B), "X/Enter:" (B or
## Start) and "S: fast" (R); this names the keys the player actually has.
func keys(text: String) -> String:
	if touch:
		return text.replace("X/Enter:", "B/START:").replace("Z:", "A:").replace("X:", "B:").replace("S: fast", "R: fast")
	return text.replace("X/Enter:", "Shift/Tab:").replace("Z:", "Space:").replace("X:", "Shift:").replace("S: fast", "E: fast")


## Keyboard: WASD or arrows move; Space/Enter (or Z) is A; Shift, Esc (or X)
## is B; Tab is Start; Backspace is Select; Q/E are L/R. Gamepads map
## their face buttons, Start/Back and shoulders the same way.
const BINDS := {
	"gba_a": [KEY_SPACE, KEY_ENTER, KEY_KP_ENTER, KEY_Z, KEY_J, JOY_BUTTON_A],
	"gba_b": [KEY_SHIFT, KEY_ESCAPE, KEY_X, KEY_K, JOY_BUTTON_B],
	"gba_start": [KEY_TAB, JOY_BUTTON_START],
	"gba_select": [KEY_BACKSPACE, JOY_BUTTON_BACK],
	"gba_l": [KEY_Q, JOY_BUTTON_LEFT_SHOULDER],
	"gba_r": [KEY_E, JOY_BUTTON_RIGHT_SHOULDER],
	"debug_report": [KEY_F9],
	"debug_panel": [KEY_F10],
}
const MOVE_KEYS := {"ui_up": KEY_W, "ui_left": KEY_A, "ui_down": KEY_S, "ui_right": KEY_D}


func _setup_input() -> void:
	for action in MOVE_KEYS:  # the built-in ui_* actions keep their arrows
		var ev := InputEventKey.new()
		ev.physical_keycode = MOVE_KEYS[action]
		if not InputMap.action_has_event(action, ev):
			InputMap.action_add_event(action, ev)
	for action in BINDS:
		if InputMap.has_action(action):
			continue
		InputMap.add_action(action)
		for code in BINDS[action]:
			var ev: InputEvent
			if code >= KEY_SPACE:  # joypad button indices are below 32; keycodes are not
				ev = InputEventKey.new()
				ev.physical_keycode = code
			else:
				ev = InputEventJoypadButton.new()
				ev.button_index = code
			InputMap.action_add_event(action, ev)
