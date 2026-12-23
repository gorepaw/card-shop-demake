class_name SpriteSheets
extends RefCounted
## Builds SpriteFrames / AtlasTextures from the placeholder sheets in
## engine/assets (layouts documented in tools/art/gen_placeholders.py).

const CHAR_W := 16
const CHAR_H := 24
const DIRS := ["down", "left", "right", "up"]       # sheet row order
const CUSTOMER_VARIANTS := 6

static var _furniture: Dictionary = {}
static var _tiles: Dictionary = {}


## Character sheet block: rows = DIRS, columns = stand, step A, step B.
## Animations: idle_<dir> and walk_<dir> (stand, A, stand, B).
static func character_frames(sheet_path: String, block := 0) -> SpriteFrames:
	var tex: Texture2D = load(sheet_path)
	var frames := SpriteFrames.new()
	frames.remove_animation("default")
	for row in DIRS.size():
		var cells: Array[AtlasTexture] = []
		for col in 3:
			var a := AtlasTexture.new()
			a.atlas = tex
			a.region = Rect2(block * CHAR_W * 3 + col * CHAR_W, row * CHAR_H, CHAR_W, CHAR_H)
			cells.append(a)
		var idle: String = "idle_" + DIRS[row]
		var walk: String = "walk_" + DIRS[row]
		frames.add_animation(idle)
		frames.add_frame(idle, cells[0])
		frames.add_animation(walk)
		frames.set_animation_speed(walk, 8.0)
		for i in [0, 1, 0, 2]:
			frames.add_frame(walk, cells[i])
	return frames


static func dir_name(v: Vector2) -> String:
	if absf(v.x) > absf(v.y):
		return "right" if v.x > 0 else "left"
	return "down" if v.y > 0 else "up"


static func furniture(name: String) -> AtlasTexture:
	if _furniture.is_empty():
		_furniture = JSON.parse_string(FileAccess.get_file_as_string("res://assets/sprites/furniture.json"))
	var r: Array = _furniture[name]
	var a := AtlasTexture.new()
	a.atlas = load("res://assets/sprites/furniture.png")
	a.region = Rect2(r[0], r[1], r[2], r[3])
	return a


static func tile_index(name: String) -> int:
	if _tiles.is_empty():
		_tiles = JSON.parse_string(FileAccess.get_file_as_string("res://assets/tiles/shop_tiles.json"))
	return int(_tiles["tiles"][name])


static func tile_set() -> TileSet:
	var ts := TileSet.new()
	ts.tile_size = Vector2i(16, 16)
	var src := TileSetAtlasSource.new()
	src.texture = load("res://assets/tiles/shop_tiles.png")
	src.texture_region_size = Vector2i(16, 16)
	var cols := src.texture.get_width() / 16
	var rows := src.texture.get_height() / 16
	for y in rows:
		for x in cols:
			src.create_tile(Vector2i(x, y))
	ts.add_source(src, 0)
	return ts


static func tile_coords(name: String) -> Vector2i:
	var i := tile_index(name)
	return Vector2i(i % 8, i / 8)
