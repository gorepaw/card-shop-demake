extends RefCounted
## In-game importer's duel graphics match the Python importer's, pixel for
## pixel, and so does the field spell -> terrain map. Needs the player's EDS dump at the repo root and a Python build in
## packs/local/eds-usa; skipped otherwise. Prints no card or pixel data.


func run(t) -> void:
	var root := ProjectSettings.globalize_path("res://").path_join("..").simplify_path()
	var rom := root.path_join("eds-usa.gba")
	var ref := root.path_join("packs/local/eds-usa/ui")
	if not FileAccess.file_exists(rom) or not FileAccess.file_exists(ref.path_join("ui.json")):
		t.skipped += 1
		print("SKIP test_importer_ui (no dump or no Python build)")
		return
	var bytes := FileAccess.get_file_as_bytes(rom)
	var ui: Dictionary = LayoutEdsUsa.ui_assets(bytes)
	var meta: Dictionary = LayoutEdsUsa.ui_meta(bytes)
	var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ref.path_join("ui.json")))
	# Non-image entries (ui_meta) sit next to the assets in the manifest.
	var terrain_ref: Dictionary = manifest.get("terrain_for", {})
	for key in meta:
		manifest.erase(key)
	t.check("same asset names", ui.keys().size() == manifest.size() and manifest.keys().all(func(k): return ui.has(k)))
	var terrain: Dictionary = meta["terrain_for"]
	t.check("terrain_for matches Python (%d vs %d)" % [terrain.size(), terrain_ref.size()],
		not terrain.is_empty() and terrain.size() == terrain_ref.size()
		and terrain_ref.keys().all(func(k): return terrain.get(k, -1) == int(terrain_ref[k])))
	t.check("terrain indices are terrain assets",
		terrain.values().all(func(i): return ui.has("terrain_%d" % i)))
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
