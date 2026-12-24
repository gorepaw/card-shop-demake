class_name BuildInfo
extends RefCounted
## Which build this is: the commit an export was made from (written by the
## pack bundler), or "dev" when running from a checkout.

const PATH := "res://build_info.json"

static var _cached := ""


static func version() -> String:
	if _cached != "":
		return _cached
	var v := "dev"
	if FileAccess.file_exists(PATH):
		var info = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		if info is Dictionary and str(info.get("commit", "")) != "":
			v = "%s (%s)" % [info["commit"], str(info.get("built", "")).left(10)]
	_cached = v
	return v
