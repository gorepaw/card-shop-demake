@tool
extends EditorExportPlugin
## Copies <repo>/packs/<id>/*.json for the committed packs into the export as
## res://packs/<id>/, where packs.gd looks on platforms with no folder next
## to the executable (web, Android). Packs built from the player's own dumps
## (packs/local, user://packs) are never bundled.

const BUNDLED := ["default", "sets"]


func _get_name() -> String:
	return "PackBundler"


func _export_begin(_features: PackedStringArray, _is_debug: bool, _path: String, _flags: int) -> void:
	var root := ProjectSettings.globalize_path("res://").path_join("../packs").simplify_path()
	for id in BUNDLED:
		var dir := root.path_join(id)
		for f in DirAccess.get_files_at(dir):
			if f.get_extension() == "json":
				add_file("res://packs/%s/%s" % [id, f], FileAccess.get_file_as_bytes(dir.path_join(f)), false)
