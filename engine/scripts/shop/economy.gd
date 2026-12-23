class_name Economy
extends RefCounted
## Customer and market rules. Static and deterministic given an RNG, so the
## visual shop and headless simulations share one source of truth.

const RARITY_RANK := {
	"common": 0, "short_print": 1, "super_short_print": 1, "rare": 2, "super": 3,
	"parallel": 3, "ultra": 4, "gold": 4, "secret": 5, "ultimate": 5, "ghost": 6,
}
const HIT_RANK := 3   # super rare or better gets a reaction
const META_DEMAND := 2.5   # singles shoppers' extra interest in the local meta deck's cards


## Chance a customer buys at this price: 100% at 0.7x MSRP, 70% at MSRP,
## 0% at 1.7x MSRP.
static func buy_chance(price: int, msrp: int) -> float:
	if msrp <= 0:
		return 0.0
	return clampf(1.7 - float(price) / float(msrp), 0.0, 1.0)


static func visitors_for_day(reputation: float, rng: RandomNumberGenerator, multiplier := 1.0) -> int:
	return roundi((7 + int(reputation / 5.0) + rng.randi_range(-2, 2)) * multiplier)


const BOOM_START := "2002-03-01"
const BOOM_DAYS := 730               # the card boom builds for two years
const BOOM_PEAK := 1.5


## Foot traffic grows with the era's card boom: x1.0 at launch to x1.5 by 2004.
static func era_multiplier(date: String) -> float:
	var t := clampf(float(GameDate.days_between(BOOM_START, date)) / BOOM_DAYS, 0.0, 1.0)
	return 1.0 + (BOOM_PEAK - 1.0) * t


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
	var product: Dictionary = boosters[product_of(shelf)]
	var msrp: int = int(product.get("msrp", price))
	var demand := float(product.get("demand", 1.0))
	var r := rng.randf()
	if r >= buy_chance(price, msrp) * demand:
		# "pricey" only for the ones who'd have bought at MSRP
		var pricey := r < buy_chance(msrp, msrp) * demand
		return {"action": "leave", "reason": "pricey" if pricey else "browsing", "shelf": i}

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
	for n in visitors_for_day(state.reputation, rng, Growth.visitor_multiplier(state) * era_multiplier(state.date())):
		state.today["visitors"] += 1
		var d := decide(state, boosters, rng)
		if d["action"] == "buy":
			var got := state.take_from_shelf(d["shelf"], d["qty"])
			state.record_sale(got, d["price"])
		else:
			state.today["left_" + d["reason"]] += 1
	return state.close_day()


# ------------------------------------------------------------------ singles & trade-ins

const SELLER_CONDITIONS := {"nm": 0.40, "lp": 0.35, "mp": 0.15, "hp": 0.08, "dmg": 0.02}
const OFFERS := [30, 50, 70]          # buylist offers, percent of market value


## What kind of customer walks in. Singles shoppers need stock in the case;
## sellers start showing up once a few sets are out.
static func customer_kind(state: ShopState, rng: RandomNumberGenerator) -> String:
	var r := rng.randf()
	if r < 0.10 and state.day >= 3:
		return "seller"
	if r < 0.32 and not state.inventory.singles.is_empty():
		return "singles"
	return "packs"


## A singles shopper picks something from the case. Mutates nothing.
## {"action": "buy", "single": key, "price": p} or {"action": "leave", "reason": ...}
static func decide_single(state: ShopState, catalog: Node, rng: RandomNumberGenerator) -> Dictionary:
	var keys: Array = state.inventory.singles.keys()
	if keys.is_empty():
		return {"action": "leave", "reason": "empty"}
	var date := state.date()
	# Weighted by playability: people come in looking for good cards, most
	# of all for the deck that's winning locally.
	var local_meta: String = state.meta.get("local", "")
	var weights: Array[float] = []
	var total := 0.0
	for k in keys:
		var s := Inventory.parse_single(k)
		var w := 1.0 + 2.0 * Market.playability(catalog.cards.get(s["card"], {}), Banlists.market_limit(catalog, s["card"], date))
		if local_meta != "" and Archetypes.fits(local_meta, catalog.cards.get(s["card"], {})):
			w *= META_DEMAND
		weights.append(w)
		total += w
	var roll := rng.randf() * total
	var pick: String = keys[-1]
	for i in keys.size():
		roll -= weights[i]
		if roll <= 0.0:
			pick = keys[i]
			break
	var card_key: String = Inventory.parse_single(pick)["card"]
	var value := state.market.single_price(catalog, pick, date, Banlists.market_limit(catalog, card_key, date))
	var asking := value * state.singles_markup / 100
	var willing := int(value * rng.randf_range(0.8, 1.35))
	var budget := rng.randi_range(300, 8000)
	if asking > willing or asking > budget:
		# "pricey" only if they'd have paid market value
		var pricey := value <= willing and value <= budget
		return {"action": "leave", "reason": "pricey" if pricey else "browsing"}
	return {"action": "buy", "single": pick, "price": asking}


## Cards a seller brings in: a few pulls from released products, played-in.
static func seller_cards(state: ShopState, catalog: Node, rng: RandomNumberGenerator) -> Array[Dictionary]:
	var date := state.date()
	var products: Array[String] = []
	for uid in Distributor.available(catalog, date):
		if not catalog.boosters[uid].get("fixed", false):
			products.append(uid)
	var out: Array[Dictionary] = []
	if products.is_empty():
		return out
	var want := rng.randi_range(3, 8)
	var guard := 0
	while out.size() < want and guard < 20:
		guard += 1
		var uid: String = products[rng.randi_range(0, products.size() - 1)]
		var pulls: Array[Dictionary] = catalog.open_booster(uid)
		pulls.shuffle()
		for p in pulls.slice(0, rng.randi_range(1, 3)):
			p["edition"] = Distributor.edition_for(catalog.boosters[uid], GameDate.add_days(date, -rng.randi_range(0, 200)))
			p["condition"] = _roll(SELLER_CONDITIONS, rng)
			out.append(p)
	return out.slice(0, want)


static func cards_value(state: ShopState, catalog: Node, cards: Array) -> int:
	var date := state.date()
	var total := 0
	for p in cards:
		total += card_value(state, catalog, p, date)
	return total


## Market value of a pulled printing ({"card": card dict, "set", "rarity", "edition", "condition"}).
static func card_value(state: ShopState, catalog: Node, p: Dictionary, date: String) -> int:
	var key: String = p["card"]["key"]
	var printing := {"set": p["set"], "card": key, "rarity": p["rarity"]}
	return state.market.price(catalog, printing, p["edition"], p["condition"], date, Banlists.market_limit(catalog, key, date))


static func accept_chance(offer_pct: int) -> float:
	return clampf((offer_pct - 20) / 50.0, 0.05, 0.97)


static func _roll(weights: Dictionary, rng: RandomNumberGenerator) -> String:
	var r := rng.randf()
	for k in weights:
		r -= float(weights[k])
		if r <= 0.0:
			return k
	return weights.keys()[-1]
