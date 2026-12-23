class_name DuelSkin
extends RefCounted
## Optional duel UI graphics from an imported pack's ui/ folder (the importer
## writes ui/<name>.png plus ui/ui.json, a manifest of {name: {w, h, glyph_w?}}).
## Nothing here ships with the game: without an imported dump every lookup
## returns null and DuelField draws its own look.

static var _loaded := false
static var _tex: Dictionary = {}       # name -> Texture2D
static var _meta: Dictionary = {}      # name -> manifest entry
static var _data: Dictionary = {}      # non-image manifest entries (e.g. terrain_for)


## Drop the cache, e.g. after the in-game importer adds a pack.
static func reset() -> void:
	_loaded = false
	_tex.clear()
	_meta.clear()
	_data.clear()


static func has(name: String) -> bool:
	_ensure()
	return _tex.has(name)


static func tex(name: String) -> Texture2D:
	_ensure()
	return _tex.get(name)


static func meta(name: String) -> Dictionary:
	_ensure()
	return _meta.get(name, {})


## A non-image manifest entry, e.g. "terrain_for" ({passcode: terrain index}).
static func data(key: String) -> Variant:
	_ensure()
	return _data.get(key)


## The 32x32 terrain a field spell shows, or null.
static func terrain_for(card_key: String) -> Texture2D:
	var table = data("terrain_for")
	if not table is Dictionary or not table.has(card_key):
		return null
	return tex("terrain_%d" % int(table[card_key]))


## Folders to look in, best first: packs in priority order.
static func _ui_dirs() -> Array:
	var out := []
	var packs = Engine.get_main_loop().root.get_node_or_null("/root/Packs") if Engine.get_main_loop() else null
	if packs:
		for meta in packs.packs:
			out.append(str(meta.get("_path", "")).path_join("ui"))
	return out


static func _ensure() -> void:
	if _loaded:
		return
	_loaded = true
	for dir in _ui_dirs():
		load_dir(dir)
		if not _tex.is_empty():
			return


## Load every texture a manifest lists. Public for tests.
static func load_dir(dir: String) -> int:
	var f := FileAccess.open(dir.path_join("ui.json"), FileAccess.READ)
	if f == null:
		return 0
	var manifest = JSON.parse_string(f.get_as_text())
	if not manifest is Dictionary:
		return 0
	for name in manifest:
		var png := dir.path_join("%s.png" % name)
		if not FileAccess.file_exists(png):
			var entry = manifest[name]
			if not (entry is Dictionary and entry.has("w")):
				_data[name] = entry
			continue
		var img := Image.load_from_file(png)
		if img == null or img.is_empty():
			continue
		_tex[name] = ImageTexture.create_from_image(img)
		_meta[name] = manifest[name] if manifest[name] is Dictionary else {}
	_loaded = true
	return _tex.size()


## An animation frame: name, name_1, name_2... cycling every `ms`.
static func frame(name: String, ms := 150) -> Texture2D:
	var frames := [tex(name)]
	var i := 1
	while has("%s_%d" % [name, i]):
		frames.append(tex("%s_%d" % [name, i]))
		i += 1
	return frames[int(Time.get_ticks_msec() / ms) % frames.size()]


## Draw a number with the "digits" strip (glyphs 0-9 left to right). Returns
## false when there is no strip, so the caller can fall back to the font.
static func draw_number(canvas: CanvasItem, n: int, pos: Vector2, modulate := Color.WHITE, strip := "digits") -> bool:
	var t := tex(strip)
	if t == null:
		return false
	var gw := int(meta(strip).get("glyph_w", t.get_width() / 10))
	var h := t.get_height()
	var x := pos.x
	for ch in str(n):
		var d := int(ch)
		canvas.draw_texture_rect_region(t, Rect2(x, pos.y, gw, h), Rect2(d * gw, 0, gw, h), modulate)
		x += gw
	return true
