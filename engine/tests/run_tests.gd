extends SceneTree
## Headless test runner. Runs every res://tests/test_*.gd (each a RefCounted
## with `func run(t) -> void`) and exits with the number of failures.
##
##   godot --headless --path engine -s res://tests/run_tests.gd < /dev/null
##
## Tests that need card data from the user's own dumps (packs/local/) call
## `t.needs_local()` first and are skipped when it isn't there. Cards are
## referenced by passcode only; never put card names in tests.

var fails := 0
var passes := 0
var skipped := 0
var catalog: Node
var rng := RandomNumberGenerator.new()
var _current := ""
var _errors := ErrorCounter.new()


## Counts script errors (parse errors, bad calls): a test that hits one fails
## even if its checks passed, since it stopped early.
class ErrorCounter extends Logger:
	var count := 0

	func _log_error(_function: String, _file: String, _line: int, _code: String, _rationale: String,
			_editor_notify: bool, error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		if error_type == ERROR_TYPE_SCRIPT:
			count += 1

	func _log_message(_message: String, _error: bool) -> void:
		pass


func check(name: String, ok: bool) -> void:
	if ok:
		passes += 1
	else:
		fails += 1
		print("FAIL %s: %s" % [_current, name])


## True when ROM-derived card data is loaded; otherwise marks the test skipped.
func needs_local() -> bool:
	if catalog.cards.size() > 500:
		return true
	skipped += 1
	print("SKIP %s (no local packs)" % _current)
	return false


func _initialize() -> void:
	rng.seed = 7
	OS.add_logger(_errors)
	catalog = load("res://scripts/packs.gd").new()
	catalog.reload()
	var files := DirAccess.get_files_at("res://tests")
	for f in files:
		if not (f.begins_with("test_") and f.ends_with(".gd")):
			continue
		_current = f.get_basename()
		var before := fails
		var errors_before := _errors.count
		var script: GDScript = load("res://tests/" + f)
		if script == null or not script.can_instantiate() or _errors.count > errors_before:
			check("script loads", false)
			continue
		script.new().run(self)
		if _errors.count > errors_before:
			check("no script errors (%d)" % (_errors.count - errors_before), false)
		if fails == before:
			print("ok   %s" % _current)
	print("%d passed, %d failed, %d skipped" % [passes, fails, skipped])
	catalog.free()
	quit(fails)
