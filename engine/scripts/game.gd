extends Node
## Global game session: shop state, save/load, GBA-style input actions.

const SAVE_PATH := "user://save.json"
const DEV_SAVE_PATH := "user://dev_save.json"   # any dev arg: never touch the real save

var save_path := SAVE_PATH
var state: ShopState
var rng := RandomNumberGenerator.new()


func _ready() -> void:
	rng.randomize()
	_setup_input()
	if not OS.get_cmdline_user_args().is_empty():
		save_path = DEV_SAVE_PATH
	if has_user_flag("--new-game"):
		new_game()
	else:
		load_game()   # state stays null without a save: the title menu offers a new game
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--day=") and state:
			state.day = arg.trim_prefix("--day=").to_int()
	_run_cmdline_hooks()


## Dev hooks, passed after `--` on the Godot command line:
##   --screenshot=<png path>  --screenshot-delay=<seconds>  --new-game  --day=<n>
##   (shop.gd: --stock-shelves --skip-to-open --terminal --open-pack --fill-case
##    --case --buylist --deck --deck-add --renovate --growth --speed=<x>
##    --rep=<0..100> --locals --events --trade (needs --fill-case)
##    --field (board preview) --duel (practice duel; needs --day past the
##    first set, uses a generated deck if yours is not legal)
##    --auto-days=<n>: play n days unattended, print each summary, quit)
func has_user_flag(flag: String) -> bool:
	return OS.get_cmdline_user_args().has(flag)


## Value of a `--name=value` dev arg, or `fallback`.
func user_value(prefix: String, fallback := "") -> String:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with(prefix):
			return arg.trim_prefix(prefix)
	return fallback


func _run_cmdline_hooks() -> void:
	var shot := ""
	var delay := 1.0
	for arg in OS.get_cmdline_user_args():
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
func _setup_input() -> void:
	var binds := {
		"gba_a": [KEY_Z, KEY_J, JOY_BUTTON_A],
		"gba_b": [KEY_X, KEY_K, JOY_BUTTON_B],
		"gba_start": [KEY_ENTER, JOY_BUTTON_START],
		"gba_select": [KEY_BACKSPACE, JOY_BUTTON_BACK],
		"gba_l": [KEY_A, JOY_BUTTON_LEFT_SHOULDER],
		"gba_r": [KEY_S, JOY_BUTTON_RIGHT_SHOULDER],
	}
	for action in binds:
		if InputMap.has_action(action):
			continue
		InputMap.add_action(action)
		for code in binds[action]:
			var ev: InputEvent
			if code > 32:  # joypad button indices are small; keycodes are not
				ev = InputEventKey.new()
				ev.physical_keycode = code
			else:
				ev = InputEventJoypadButton.new()
				ev.button_index = code
			InputMap.action_add_event(action, ev)
