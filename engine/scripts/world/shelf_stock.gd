class_name ShelfStock
extends Node2D
## Draws the products sitting on one shelf (child of the shelf sprite, origin
## at the sprite's top-left). The shelf sprite has three recesses at y=4/13/22.

const ROW_Y := [1, 10, 19]       # icon tops, so 10px icons sit in 7px recesses
const PER_ROW := 4

var index := 0
var _icons := {}


func _init(shelf_index: int) -> void:
	index = shelf_index
	position = Vector2(0, -32)
	for name in ["pack_icon", "deck_icon", "tin_icon"]:
		_icons[name] = SpriteSheets.furniture(name)


static func product_color(uid: String) -> Color:
	return Color.from_hsv(float(absi(hash(uid)) % 1000) / 1000.0, 0.55, 1.0)


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	if Game.state == null or index >= Game.state.shelves.size():
		return
	var s: Dictionary = Game.state.shelves[index]
	if s["product"] == "" or int(s["count"]) <= 0:
		return
	var uid: String = Inventory.split_sealed(s["product"])[0]
	var ptype := str(Packs.boosters.get(uid, {}).get("product_type", "booster"))
	var icon: Texture2D = _icons["deck_icon" if ptype in ["starter", "structure"] else ("tin_icon" if ptype in ["tin", "accessory"] else "pack_icon")]
	var col := product_color(uid)
	for n in mini(int(s["count"]), PER_ROW * ROW_Y.size()):
		var x := 3 + (n % PER_ROW) * 7
		var y: int = ROW_Y[n / PER_ROW]
		draw_texture(icon, Vector2(x, y), col)
