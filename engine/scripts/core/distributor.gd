class_name Distributor
extends RefCounted
## What the shop can order, when, and in what edition.

const FIRST_EDITION_DAYS := 60          # real days after release that 1st Edition ships
const BOX_SIZES := {"booster": 24, "special_booster": 24, "starter": 6, "structure": 6, "tin": 6, "promo": 10}


## Product uids orderable on `date`. Dated products (real set data) are
## authoritative when present; otherwise every product is orderable.
## Accessories are always orderable and listed last.
static func available(catalog: Node, date: String) -> Array[String]:
	var dated: Array[String] = []
	var undated: Array[String] = []
	var extras: Array[String] = []
	for uid in catalog.boosters:
		var b: Dictionary = catalog.boosters[uid]
		var rel := str(b.get("release_date", ""))
		if Accessories.is_accessory(b):
			extras.append(uid)
		elif rel == "":
			undated.append(uid)
		elif rel <= date:
			dated.append(uid)
	if has_dated(catalog):
		dated.sort_custom(func(a, b): return catalog.boosters[a]["release_date"] < catalog.boosters[b]["release_date"])
		return dated + extras
	return undated + extras


static func has_dated(catalog: Node) -> bool:
	for uid in catalog.boosters:
		if str(catalog.boosters[uid].get("release_date", "")) != "":
			return true
	return false


## Products releasing after `date`, soonest first (for "coming soon" news).
static func upcoming(catalog: Node, date: String, limit := 3) -> Array[String]:
	var out: Array[String] = []
	for uid in catalog.boosters:
		var rel := str(catalog.boosters[uid].get("release_date", ""))
		if rel > date:
			out.append(uid)
	out.sort_custom(func(a, b): return catalog.boosters[a]["release_date"] < catalog.boosters[b]["release_date"])
	return out.slice(0, limit)


static func edition_for(product: Dictionary, date: String) -> String:
	var rel := str(product.get("release_date", ""))
	if rel == "" or str(product.get("product_type", "booster")) in ["tin", "promo", "accessory"]:
		return "unl"
	return "1st" if GameDate.days_between(rel, date) < FIRST_EDITION_DAYS else "unl"


static func box_size(product: Dictionary) -> int:
	return int(product.get("box_size", BOX_SIZES.get(str(product.get("product_type", "booster")), 24)))


static func box_cost(product: Dictionary) -> int:
	return int(product.get("wholesale", 0)) * box_size(product)
