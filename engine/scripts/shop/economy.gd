class_name Economy
extends RefCounted
## Customer and market rules. Static and deterministic given an RNG, so the
## visual shop and headless simulations share one source of truth.

const RARITY_RANK := {
	"common": 0, "short_print": 1, "super_short_print": 1, "rare": 2, "super": 3,
	"parallel": 3, "ultra": 4, "gold": 4, "secret": 5, "ultimate": 5, "ghost": 6,
}
const HIT_RANK := 3   # super rare or better gets a reaction


## Chance a customer buys at this price: 100% at 0.7x MSRP, 70% at MSRP,
## 0% at 1.7x MSRP.
static func buy_chance(price: int, msrp: int) -> float:
	if msrp <= 0:
		return 0.0
	return clampf(1.7 - float(price) / float(msrp), 0.0, 1.0)


static func visitors_for_day(reputation: float, rng: RandomNumberGenerator) -> int:
	return 6 + int(reputation / 6.0) + rng.randi_range(-2, 2)


## What one customer does at the shelves. Mutates nothing.
## Returns {"action": "buy", "shelf": i, "qty": n, "price": p}
##      or {"action": "leave", "reason": "empty" | "pricey" | "browsing", "shelf": i}
## "browsing" = passed on a fairly priced pack (no reputation effect).
static func decide(state: ShopState, boosters: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	var stocked: Array[int] = []
	for i in state.shelves.size():
		var s: Dictionary = state.shelves[i]
		if s["product"] != "" and int(s["count"]) > 0 and boosters.has(product_of(s)):
			stocked.append(i)
	if stocked.is_empty():
		return {"action": "leave", "reason": "empty", "shelf": rng.randi_range(0, state.shelves.size() - 1)}

	var i: int = stocked[rng.randi_range(0, stocked.size() - 1)]
	var shelf: Dictionary = state.shelves[i]
	var price: int = shelf["price"]
	var msrp: int = int(boosters[product_of(shelf)].get("msrp", price))
	if rng.randf() >= buy_chance(price, msrp):
		return {"action": "leave", "reason": "pricey" if price > msrp else "browsing", "shelf": i}

	var budget := rng.randi_range(300, 4000)   # cents
	var qty := 1
	while qty < 3 and (qty + 1) * price <= budget and rng.randf() < 0.35:
		qty += 1
	qty = min(qty, int(shelf["count"]))
	return {"action": "buy", "shelf": i, "qty": qty, "price": price}


static func product_of(shelf: Dictionary) -> String:
	return Inventory.split_sealed(shelf["product"])[0] if shelf["product"] != "" else ""


static func best_rarity(pulls: Array) -> Dictionary:
	var best: Dictionary = {}
	for c in pulls:
		if best.is_empty() or RARITY_RANK.get(c.get("rarity"), 0) > RARITY_RANK.get(best.get("rarity"), 0):
			best = c
	return best


## Runs a whole open-hours day without visuals. Used by tests and future
## "skip day". Returns the closed-day summary.
static func simulate_day(state: ShopState, boosters: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	for n in visitors_for_day(state.reputation, rng):
		state.today["visitors"] += 1
		var d := decide(state, boosters, rng)
		if d["action"] == "buy":
			var got := state.take_from_shelf(d["shelf"], d["qty"])
			state.record_sale(got, d["price"])
		else:
			state.today["left_" + d["reason"]] += 1
	return state.close_day()
