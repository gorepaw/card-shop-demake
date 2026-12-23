class_name ShopLayout
extends RefCounted
## The starter shop room: tiles, furniture, collision, interaction stations and
## customer waypoints. 24x14 tiles of 16px (384x224). Renovations will swap or
## extend this layout later.

const T := 16
const COLS := 24
const ROWS := 14
const SIZE := Vector2(COLS * T, ROWS * T)

const SHELF_COUNT := 4                     # starter shelves; renovations add up to MAX_SHELVES
const MAX_SHELVES := 6
const SHELF_XS := [32.0, 80.0, 128.0, 176.0, 224.0, 0.0]   # the sixth replaces the left plant
const SHELF_Y := 64                        # shelf sprite bottom edge
const PLAYER_START := Vector2(200, 112)

# Customer pathing (straight lines between these points stay clear of furniture)
const DOOR_OUT := Vector2(192, 240)
const DOOR_IN := Vector2(192, 200)
const AISLE_Y := 100.0
const QUEUE_Y := 160.0
const QUEUE_HEAD_X := 312.0
const QUEUE_STEP := 16.0
const QUEUE_LANE_X := 200.0                # vertical lane from aisle to queue row
const EXIT_Y := 182.0


static func shelf_x(i: int) -> float:
	return SHELF_XS[i]


static func shelf_front(i: int) -> Vector2:
	return Vector2(shelf_x(i) + 16.0, 76.0)


static func queue_spot(n: int) -> Vector2:
	return Vector2(QUEUE_HEAD_X - n * QUEUE_STEP, QUEUE_Y)


## Interaction stations: player's facing point must fall inside `rect`.
static func stations(shelf_count := SHELF_COUNT) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for i in shelf_count:
		out.append(shelf_station(i))
	out.append({"kind": "terminal", "index": 0, "rect": Rect2(266, 52, 28, 28)})
	out.append({"kind": "register", "index": 0, "rect": Rect2(296, 98, 32, 36)})
	out.append({"kind": "singles", "index": 0, "rect": Rect2(220, 110, 40, 46)})
	out.append({"kind": "play_table", "index": 0, "rect": Rect2(40, 142, 48, 44)})
	return out


static func shelf_station(i: int) -> Dictionary:
	return {"kind": "shelf", "index": i, "rect": Rect2(shelf_x(i), 52, 32, 30)}


## Builds tiles, furniture sprites and collision under `world`. Returns
## {"tiles": TileMapLayer, "sorted": Node2D (y-sorted layer for actors),
##  "shelves": [Sprite2D], "door_cells": [Vector2i], "plant_left": Sprite2D}.
static func build(world: Node2D) -> Dictionary:
	var tiles := TileMapLayer.new()
	tiles.tile_set = SpriteSheets.tile_set()
	world.add_child(tiles)
	var cell := func(x: int, y: int, name: String) -> void:
		tiles.set_cell(Vector2i(x, y), 0, SpriteSheets.tile_coords(name))

	for x in COLS:
		cell.call(x, 0, "wall_top")
		var face := "wall_face"
		if x in [3, 9, 15]:
			face = "wall_face_window"
		elif x == 6:
			face = "wall_face_poster_a"
		elif x == 12:
			face = "wall_face_poster_b"
		cell.call(x, 1, face)
		cell.call(x, 2, "wall_base_trim")
		cell.call(x, ROWS - 1, "wall_top")
		for y in range(3, ROWS - 1):
			cell.call(x, y, "floor_a" if (x + y) % 2 == 0 else "floor_b")
	cell.call(20, 2, "backroom_door")
	for x in range(1, 7):
		for y in range(9, 13):
			cell.call(x, y, "floor_play_area")
	var door_cells: Array[Vector2i] = [Vector2i(11, ROWS - 1), Vector2i(12, ROWS - 1)]
	for c in door_cells:
		cell.call(c.x, c.y, "door_closed")
	cell.call(11, ROWS - 2, "doormat")
	cell.call(12, ROWS - 2, "doormat")

	var sorted := Node2D.new()
	sorted.y_sort_enabled = true
	world.add_child(sorted)

	var shelves: Array[Sprite2D] = []
	for i in SHELF_COUNT:
		shelves.append(_prop(sorted, "shelf_empty", Vector2(shelf_x(i), SHELF_Y)))
	_prop(sorted, "terminal", Vector2(272, 64))
	var plant_left := _prop(sorted, "plant", Vector2(4, 64))
	_prop(sorted, "plant", Vector2(360, 64))
	_prop(sorted, "singles_case", Vector2(224, 144))
	_prop(sorted, "counter", Vector2(288, 144))
	var reg := _prop(sorted, "register", Vector2(310, 132))
	reg.z_index = 1
	_prop(sorted, "play_table", Vector2(48, 176))
	_prop(sorted, "stool", Vector2(28, 172))
	_prop(sorted, "stool", Vector2(84, 172))
	_prop(sorted, "crate", Vector2(352, 208))
	_prop(sorted, "box_display", Vector2(160, 208))

	var solid := StaticBody2D.new()
	world.add_child(solid)
	var blocks := [
		Rect2(0, 0, SIZE.x, 54),                 # back wall (shelves stand against it)
		Rect2(-16, 0, 16, SIZE.y), Rect2(SIZE.x, 0, 16, SIZE.y),
		Rect2(0, SIZE.y - 16, SIZE.x, 16),       # front wall + door (player can't leave)
		Rect2(224, 130, 32, 14),                 # singles case
		Rect2(288, 130, 48, 14),                 # counter
		Rect2(48, 162, 32, 14),                  # play table
		Rect2(4, 52, 16, 12), Rect2(360, 52, 16, 12),   # plants
		Rect2(272, 52, 16, 12),                  # terminal
		Rect2(352, 196, 16, 12), Rect2(160, 196, 16, 12),
	]
	for r in blocks:
		var shape := CollisionShape2D.new()
		var rect := RectangleShape2D.new()
		rect.size = r.size
		shape.shape = rect
		shape.position = r.get_center()
		solid.add_child(shape)
	return {"tiles": tiles, "sorted": sorted, "shelves": shelves, "door_cells": door_cells, "plant_left": plant_left}


## Makes the layout show `count` shelves (renovations add, a new game can
## remove). Returns the shelf sprites that were added.
static func sync_shelves(layout: Dictionary, count: int) -> Array[Sprite2D]:
	var shelves: Array[Sprite2D] = layout["shelves"]
	var added: Array[Sprite2D] = []
	count = clampi(count, 0, MAX_SHELVES)
	while shelves.size() > count:
		shelves.pop_back().queue_free()
	while shelves.size() < count:
		var sp := _prop(layout["sorted"], "shelf_empty", Vector2(shelf_x(shelves.size()), SHELF_Y))
		shelves.append(sp)
		added.append(sp)
	layout["plant_left"].visible = count < MAX_SHELVES
	return added


## Places a furniture sprite with its bottom-left corner at `bottom_left`.
static func _prop(parent: Node2D, name: String, bottom_left: Vector2) -> Sprite2D:
	var s := Sprite2D.new()
	s.texture = SpriteSheets.furniture(name)
	s.centered = false
	s.offset = Vector2(0, -s.texture.get_height())
	s.position = bottom_left
	parent.add_child(s)
	return s


static func set_door(tiles: TileMapLayer, cells: Array, open: bool) -> void:
	for c in cells:
		tiles.set_cell(c, 0, SpriteSheets.tile_coords("door_open" if open else "door_closed"))
