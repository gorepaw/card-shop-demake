extends RefCounted
## In-game importer's duel graphics match the Python importer's, pixel for
## pixel. Needs the player's EDS dump at the repo root and a Python build in
## packs/local/eds-usa; skipped otherwise. Prints no card or pixel data.


func run(t) -> void:
	var root := ProjectSettings.globalize_path("res://").path_join("..").simplify_path()
	var rom := root.path_join("eds-usa.gba")
	var ref := root.path_join("packs/local/eds-usa/ui")
	if not FileAccess.file_exists(rom) or not FileAccess.file_exists(ref.path_join("ui.json")):
		t.skipped += 1
		print("SKIP test_importer_ui (no dump or no Python build)")
		return
	var ui: Dictionary = LayoutEdsUsa.ui_assets(FileAccess.get_file_as_bytes(rom))
	var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ref.path_join("ui.json")))
	t.check("same asset names", ui.keys().size() == manifest.size() and manifest.keys().all(func(k): return ui.has(k)))
	var differ := []
	for name in manifest:
		if not ui.has(name):
			continue
		var b := Image.load_from_file(ref.path_join(name + ".png"))
		b.convert(Image.FORMAT_RGBA8)
		if ui[name].get_data() != b.get_data():
			differ.append(name)
	t.check("pixels match Python (%s)" % ", ".join(differ), differ.is_empty())
	t.check("field is 240x176", ui["field"].get_size() == Vector2i(240, 176))
	t.check("wc2006 layout has no duel graphics yet",
		not RomImporter._has_static(RomImporter.LAYOUTS["wc2006_usa"], "ui_assets"))
