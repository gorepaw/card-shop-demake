class_name Accessories
extends RefCounted
## Generic play accessories (original items, no brands). They're registered in
## the catalog as products so shelves, orders and customers treat them like
## sealed product; they're always orderable, have no editions and can't be
## opened. `demand` scales how often a browsing customer buys one.

const ITEMS := {
	"acc:sleeves": {"name": "Card sleeves (50)", "set_code": "SLV", "msrp": 399, "wholesale": 200, "box_size": 10, "demand": 0.6},
	"acc:deck_box": {"name": "Deck box", "set_code": "DBX", "msrp": 299, "wholesale": 140, "box_size": 6, "demand": 0.45},
	"acc:binder": {"name": "9-pocket binder", "set_code": "BND", "msrp": 1299, "wholesale": 650, "box_size": 4, "demand": 0.25},
	"acc:playmat": {"name": "Playmat", "set_code": "MAT", "msrp": 1999, "wholesale": 950, "box_size": 4, "demand": 0.2},
}


static func register(catalog: Node) -> void:
	for uid in ITEMS:
		var item: Dictionary = ITEMS[uid].duplicate()
		item["uid"] = uid
		item["product_type"] = "accessory"
		item["fixed"] = true
		item["printing_list"] = []
		catalog.boosters[uid] = item


static func is_accessory(product: Dictionary) -> bool:
	return str(product.get("product_type", "")) == "accessory"
