class_name ErrorLog
extends Logger
## Keeps the last errors and output lines so the debug panel can show them
## and bug reports can include them. Added once by Game (OS.add_logger).
## Logger callbacks can come from any thread, hence the mutex.

const KEEP_ERRORS := 40
const KEEP_LINES := 120

var error_count := 0
var _errors: Array[String] = []
var _lines: Array[String] = []
var _lock := Mutex.new()


func _log_error(function: String, file: String, line: int, code: String, rationale: String,
		_editor_notify: bool, error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
	var kind: String = ["ERROR", "WARNING", "SCRIPT ERROR", "SHADER ERROR"][clampi(error_type, 0, 3)]
	var text := "%s %s: %s (%s:%d %s)" % [_clock(), kind, rationale if rationale != "" else code,
		file.get_file(), line, function]
	_lock.lock()
	if error_type != ERROR_TYPE_WARNING:
		error_count += 1
	_errors.append(text)
	if _errors.size() > KEEP_ERRORS:
		_errors.pop_front()
	_lock.unlock()


func _log_message(message: String, _error: bool) -> void:
	_lock.lock()
	for l in message.strip_edges(false, true).split("\n"):
		_lines.append(l)
	while _lines.size() > KEEP_LINES:
		_lines.pop_front()
	_lock.unlock()


func errors() -> Array[String]:
	_lock.lock()
	var out := _errors.duplicate()
	_lock.unlock()
	return out


func lines() -> Array[String]:
	_lock.lock()
	var out := _lines.duplicate()
	_lock.unlock()
	return out


static func _clock() -> String:
	return Time.get_time_string_from_system()
