@tool
extends EditorExportPlugin
## Adds data that lives outside engine/ to every export (plus
## res://build_info.json, the commit it was built from):
##   <repo>/packs/{default,sets}/*.json   -> res://packs/<id>/
##   <repo>/engine-data/engine_cards.json -> res://engine-data/   (if built)
##   the card scripts that file lists     -> res://card-scripts/  (if fetched)
## Packs built from the player's own dumps (packs/local, user://packs) are
## never bundled. engine-data/ and card-scripts/ are gitignored: they ship in
## release builds only (maintainer decision 2026-12-23); see
## tools/scripts/build_engine_data.py.

const BUNDLED := ["default", "sets"]


func _get_name() -> String:
	return "PackBundler"


func _export_begin(_features: PackedStringArray, _is_debug: bool, _path: String, _flags: int) -> void:
	var repo := ProjectSettings.globalize_path("res://").path_join("..").simplify_path()
	_add_build_info(repo)
	for id in BUNDLED:
		var dir := repo.path_join("packs").path_join(id)
		for f in DirAccess.get_files_at(dir):
			if f.get_extension() == "json":
				_add(dir.path_join(f), "res://packs/%s/%s" % [id, f])
	var engine_cards := repo.path_join("engine-data/engine_cards.json")
	if not FileAccess.file_exists(engine_cards):
		push_warning("PackBundler: engine-data/engine_cards.json not built; the export has no duel data")
		return
	_add(engine_cards, "res://engine-data/engine_cards.json")
	var data = JSON.parse_string(FileAccess.get_file_as_string(engine_cards))
	var missing := 0
	for rel in data.get("scripts", []):
		var src := repo.path_join("card-scripts").path_join(rel)
		if FileAccess.file_exists(src):
			_add(src, "res://card-scripts/" + rel)
		else:
			missing += 1
	if missing > 0:
		push_warning("PackBundler: %d card scripts missing; run tools/scripts/fetch_card_scripts.py" % missing)


## res://build_info.json: the commit and date the export was made from, for
## bug reports (BuildInfo reads it).
func _add_build_info(repo: String) -> void:
	var out := []
	var commit := ""
	if OS.execute("git", ["-C", repo, "rev-parse", "--short", "HEAD"], out) == 0 and not out.is_empty():
		commit = str(out[0]).strip_edges()
	var info := {"commit": commit, "built": Time.get_datetime_string_from_system(true)}
	add_file("res://build_info.json", JSON.stringify(info).to_utf8_buffer(), false)


func _add(src: String, dest: String) -> void:
	add_file(dest, FileAccess.get_file_as_bytes(src), false)
