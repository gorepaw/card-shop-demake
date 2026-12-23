class_name Growth
extends RefCounted
## Staff and renovations. Pure rules over ShopState; the shop scene applies
## the visible side (clerk sprite, new shelves).
##
## Staff are paid every day they're on the payroll, at close. Renovations are
## one-off purchases that take effect immediately.

const STAFF := {
	"clerk": {"name": "Clerk", "wage": 3000, "desc": "rings up the line"},
	"stocker": {"name": "Stocker", "wage": 2000, "desc": "refills shelves"},
}
const STAFF_ORDER := ["clerk", "stocker"]

const UPGRADES := [
	{"id": "shelf_5", "name": "Fifth shelf", "cost": 40000, "shelf": true},
	{"id": "sign", "name": "Window sign", "cost": 25000, "desc": "+15% visitors"},
	{"id": "tables", "name": "Tournament tables", "cost": 30000, "desc": "+8 event seats"},
	{"id": "shelf_6", "name": "Sixth shelf", "cost": 70000, "shelf": true, "requires": "shelf_5"},
]
const SIGN_VISITORS := 1.15

const CLERK_MINUTES := 5.0      # game minutes per customer rung up
const CLERK_OFFER := 1          # index into Economy.OFFERS the clerk makes to sellers
const STOCK_EVERY := 30.0       # game minutes between stocker rounds
const STOCK_BELOW := 4          # stocker tops up shelves holding fewer than this


static func has_staff(state: ShopState, role: String) -> bool:
	return role in state.staff


static func toggle_staff(state: ShopState, role: String) -> bool:
	if role in state.staff:
		state.staff.erase(role)
		return false
	state.staff.append(role)
	return true


static func wages(state: ShopState) -> int:
	var total := 0
	for role in state.staff:
		total += int(STAFF.get(role, {}).get("wage", 0))
	return total


static func owned(state: ShopState, id: String) -> bool:
	return id in state.upgrades


## Upgrades not yet bought whose prerequisite is met.
static func available(state: ShopState) -> Array:
	var out := []
	for u in UPGRADES:
		if not owned(state, u["id"]) and (not u.has("requires") or owned(state, u["requires"])):
			out.append(u)
	return out


static func find(id: String) -> Dictionary:
	for u in UPGRADES:
		if u["id"] == id:
			return u
	return {}


## Pays for and applies an upgrade. False if unknown, owned or unaffordable.
static func buy(state: ShopState, id: String) -> bool:
	var u := find(id)
	if u.is_empty() or owned(state, id) or int(u["cost"]) > state.cash:
		return false
	state.cash -= int(u["cost"])
	state.today["spent"] += int(u["cost"])
	state.upgrades.append(id)
	if u.get("shelf", false):
		state.shelves.append(ShopState._empty_shelf())
	return true


static func visitor_multiplier(state: ShopState) -> float:
	return SIGN_VISITORS if owned(state, "sign") else 1.0


## One stocker round: tops up running-low shelves with the same product from
## the backroom. Returns units moved.
static func restock(state: ShopState) -> int:
	var moved := 0
	for i in state.shelves.size():
		var s: Dictionary = state.shelves[i]
		if s["product"] != "" and int(s["count"]) < STOCK_BELOW and Inventory.count(state.inventory.sealed, s["product"]) > 0:
			moved += state.stock_shelf(i, s["product"], int(s["price"]))
	return moved
