class_name RomImporter
## Builds a local card pack from the player's own game dump, inside the game.
## Port of `tools/importer/importer.py build`: same files, same JSON content.
## The output is for the player's own use and must never be committed or shared.
##
##   var entry := RomImporter.identify(bytes)      # {} if unsupported
##   var res := RomImporter.build(bytes, "user://packs/%s/" % entry["key"])

## Mirror of tools/importer/known_roms.json (hashes and game codes only).
## Embedded so that exports need no extra include filter.
const KNOWN_ROMS: Array[Dictionary] = [
	{
		"key": "eds-usa",
		"title": "The Eternal Duelist Soul (USA)",
		"game_code": "AY5E",
		"sha1": ["510fbba212aca9bab95ea12f8fd933e62ee34dea"],
		"size": 8388608,
		"layout": "eds_usa",
		"priority": 10,
		"status": "cards, text, art, boosters (pack names/odds are defaults)",
	},
	{
		"key": "wc2006-usa",
		"title": "Ultimate Masters: World Championship Tournament 2006 (USA)",
		"game_code": "BY6E",
		"sha1": ["9689337d6aac1ce9699ab60aac73fc2cfdccad9b"],
		"size": 33554432,
		"layout": "wc2006_usa",
		"priority": 20,
		"status": "cards, text, art, boosters, banlists",
	},
]
const LAYOUTS := {
	"eds_usa": preload("res://scripts/importer/layout_eds_usa.gd"),
	"wc2006_usa": preload("res://scripts/importer/layout_wc2006_usa.gd"),
}
const PACK_FILES: Array[String] = ["pack.json", "cards.json", "boosters.json", "banlists.json"]


## The KNOWN_ROMS entry for a dump, plus "exact": bool (false when only the
## header game code matched: another revision or a modified dump, so extraction
## may be wrong). {} if the dump is not supported.
static func identify(bytes: PackedByteArray) -> Dictionary:
	if bytes.size() < 0xC0 or bytes[0xB2] != 0x96:  # 0x96 = GBA header fixed byte
		return {}
	var hasher := HashingContext.new()
	hasher.start(HashingContext.HASH_SHA1)
	hasher.update(bytes)
	var sha1 := hasher.finish().hex_encode()
	for entry in KNOWN_ROMS:
		if sha1 in entry["sha1"]:
			return _matched(entry, true)
	var game_code := bytes.slice(0xAC, 0xB0).get_string_from_ascii()
	for entry in KNOWN_ROMS:
		if entry["game_code"] == game_code:
			return _matched(entry, false)
	return {}


static func _matched(entry: Dictionary, exact: bool) -> Dictionary:
	var out := entry.duplicate(true)
	out["exact"] = exact
	return out


## Extracts the dump into `out_dir` (pack.json, cards.json, boosters.json,
## banlists.json if the game has them, art/*.png, ui/ duel graphics if the
## layout has them), replacing a previous import
## there. Blocks until done. Returns
## {"ok": bool, "key": String, "cards": int, "error": String}.
static func build(bytes: PackedByteArray, out_dir: String, with_art := true) -> Dictionary:
	var entry := identify(bytes)
	if entry.is_empty():
		return _result("", 0, "unsupported dump")
	var key: String = entry["key"]
	if bytes.size() < int(entry["size"]):
		return _result(key, 0, "dump is truncated (%d of %d bytes)" % [bytes.size(), entry["size"]])
	var layout: Variant = LAYOUTS.get(entry["layout"])
	if layout == null:
		return _result(key, 0, "no extractor for %s yet" % key)

	var data: Dictionary = layout.extract(bytes)
	if data.is_empty():  # a script error on unexpected data
		return _result(key, 0, "extraction failed; the dump may be modified")
	var cards: Array = data["cards"]
	var art: Dictionary = data["art"] if with_art else {}

	var err := _prepare_dir(out_dir)
	if err != OK:
		return _result(key, 0, "cannot write %s: %s" % [out_dir, error_string(err)])
	for card_id in art:
		var image: Image = layout.card_art(bytes, art[card_id])
		err = image.save_png(out_dir.path_join("art/%s.png" % card_id))
		if err != OK:
			return _result(key, 0, "cannot write card art: %s" % error_string(err))
	for c in cards:
		if art.has(c["id"]):
			c["art"] = "art/%s.png" % c["id"]
	if with_art and _has_static(layout, "ui_assets"):
		var meta: Dictionary = layout.ui_meta(bytes) if _has_static(layout, "ui_meta") else {}
		err = _write_ui(out_dir.path_join("ui"), layout.ui_assets(bytes), layout.get("UI_GLYPH_W"), meta)
		if err != OK:
			return _result(key, 0, "cannot write duel graphics: %s" % error_string(err))

	var files := {
		"cards.json": {"cards": cards},
		"boosters.json": {"boosters": data.get("boosters", [])},
	}
	if not data.get("banlists", []).is_empty():
		files["banlists.json"] = {"banlists": data["banlists"]}
	# pack.json goes last: the game only loads folders that have it, so an
	# interrupted import is ignored.
	files["pack.json"] = {"format": 1, "id": key.replace("-", "_"), "name": entry["title"],
		"priority": entry.get("priority", 10), "source": "local"}
	for file_name in files:
		err = _write_json(out_dir.path_join(file_name), files[file_name])
		if err != OK:
			return _result(key, 0, "cannot write %s: %s" % [file_name, error_string(err)])
	return _result(key, cards.size(), "")


static func _has_static(script: Script, method: String) -> bool:
	return script.get_script_method_list().any(func(m): return m["name"] == method)


## ui/<name>.png plus ui/ui.json ({name: {w, h, glyph_w?}}), like importer.py.
## `meta` (the layout's ui_meta(), e.g. "terrain_for") is merged into the
## manifest as non-image entries; they have no PNG, so DuelSkin skips them.
static func _write_ui(ui_dir: String, images: Dictionary, glyph_w, meta := {}) -> Error:
	var err := DirAccess.make_dir_recursive_absolute(ui_dir)
	if err != OK:
		return err
	var manifest := {}
	for name in images:
		var img: Image = images[name]
		err = img.save_png(ui_dir.path_join("%s.png" % name))
		if err != OK:
			return err
		manifest[name] = {"w": img.get_width(), "h": img.get_height()}
		if glyph_w is Dictionary and glyph_w.has(name):
			manifest[name]["glyph_w"] = glyph_w[name]
	manifest.merge(meta, true)
	return _write_json(ui_dir.path_join("ui.json"), manifest)


static func _result(key: String, cards: int, error: String) -> Dictionary:
	return {"ok": error == "", "key": key, "cards": cards, "error": error}


## Creates out_dir/art and deletes what a previous import left. Only files the
## importer writes are removed, never the folder's other contents.
static func _prepare_dir(out_dir: String) -> Error:
	var art_dir := out_dir.path_join("art")
	var err := DirAccess.make_dir_recursive_absolute(art_dir)
	if err != OK:
		return err
	for file_name in PACK_FILES:
		var path := out_dir.path_join(file_name)
		if FileAccess.file_exists(path):
			err = DirAccess.remove_absolute(path)
			if err != OK:
				return err
	for dir in [art_dir, out_dir.path_join("ui")]:
		if not DirAccess.dir_exists_absolute(dir):
			continue
		for file_name in DirAccess.get_files_at(dir):
			if file_name.ends_with(".png") or (dir.ends_with("ui") and file_name == "ui.json"):
				err = DirAccess.remove_absolute(dir.path_join(file_name))
				if err != OK:
					return err
	return OK


static func _write_json(path: String, content: Dictionary) -> Error:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	# Keys stay in insertion order: slot weights are rolled in that order.
	file.store_string(JSON.stringify(content, " ", false))
	var err := file.get_error()
	file.close()
	return err
