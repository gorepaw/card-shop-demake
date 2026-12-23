class_name Events
extends RefCounted
## In-store events and the wider tournament scene.
##
## Tonight's event is picked at the terminal and runs at close:
##   locals  entry fee (adjustable), one backroom pack per PRIZE_EVERY players
##           as prize support; the winning deck's cards get a small bump
##   sealed  each player buys SEALED_PACKS packs of one product at MSRP
## Release week: a set's first week brings extra visitors.
## Nationals: at each month's end the "national" winning deck's cards spike
## and last month's hot cards cool off.

const SEATS := 8
const TABLE_SEATS := 8                 # extra seats with the "tables" upgrade
const FEE_DEFAULT := 500
const FEE_STEP := 100
const FEE_MAX := 2000
const PRIZE_EVERY := 3
const SEALED_PACKS := 6
const RELEASE_VISITORS := 1.3
const RELEASE_WINDOW := 7              # days a release stays "new"
const NATIONALS_PICKS := 6


static func seats(state: ShopState) -> int:
	return SEATS + (TABLE_SEATS if Growth.owned(state, "tables") else 0)


## Players who'd show up before seats and stock limits.
static func interest(state: ShopState, kind: String, fee: int, rng: RandomNumberGenerator) -> int:
	var base := 3.0 + state.reputation / 8.0 + rng.randi_range(-2, 2)
	if kind == "locals":
		base *= clampf(1.4 - fee / 1000.0, 0.2, 1.4)
	else:
		base *= 0.7
	return maxi(roundi(base), 0)


## Booster sealed key with the most packs in the backroom, or "".
static func best_booster(state: ShopState, catalog: Node) -> String:
	var best := ""
	for k in state.inventory.sealed:
		var b: Dictionary = catalog.boosters.get(Inventory.split_sealed(k)[0], {})
		if b.is_empty() or b.get("fixed", false) or str(b.get("product_type", "booster")) != "booster":
			continue
		if best == "" or Inventory.count(state.inventory.sealed, k) > Inventory.count(state.inventory.sealed, best):
			best = k
	return best


## Card keys released by `date` (non-fixed products), for meta picks.
static func released_cards(catalog: Node, date: String) -> Array:
	var seen := {}
	for pk in catalog.printings:
		var p: Dictionary = catalog.printings[pk]
		var b: Dictionary = catalog.boosters.get(p["set"], {})
		var rel := str(b.get("release_date", ""))
		if rel != "" and rel <= date and catalog.cards.has(p["card"]):
			seen[p["card"]] = true
	return seen.keys()


## Tournament strength guess: playability, plus a hindsight bonus for cards
## some banlist restricted. Forbidden cards score 0.
static func power(catalog: Node, card_key: String, date: String, restricted: Dictionary) -> float:
	if Banlists.limit(catalog, card_key, date) == 0:
		return 0.0
	var p := Market.playability(catalog.cards[card_key], Banlists.market_limit(catalog, card_key, date))
	return p + (1.5 if restricted.has(card_key) else 0.0)


## Weighted pick of `n` distinct cards, favouring strong ones. Only cards
## with power >= 1 compete when there are enough of them.
static func meta_picks(catalog: Node, date: String, n: int, rng: RandomNumberGenerator) -> Array:
	var restricted := Banlists.ever_restricted(catalog)
	var pool := []
	var powers := []
	for k in released_cards(catalog, date):
		pool.append(k)
		powers.append(power(catalog, k, date, restricted))
	var strong := powers.filter(func(p): return p >= 1.0).size()
	var weights := []
	var total := 0.0
	for p in powers:
		var w: float = 0.0 if (strong >= n * 3 and p < 1.0) else p * p * p
		weights.append(w)
		total += w
	var out := []
	while out.size() < n and total > 0.0:
		var r := rng.randf() * total
		for i in pool.size():
			r -= weights[i]
			if r <= 0.0 and weights[i] > 0.0:
				out.append(pool[i])
				total -= weights[i]
				weights[i] = 0.0
				break
	return out


## Runs tonight's event. Mutates cash, stock, reputation and market.
## Returns {"kind", "players", "revenue", "prizes", "short_prizes", "rep"}.
static func run(state: ShopState, catalog: Node, event: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	var kind: String = event.get("kind", "")
	var fee := int(event.get("fee", FEE_DEFAULT))
	var res := {"kind": kind, "players": 0, "revenue": 0, "prizes": 0, "short_prizes": 0, "rep": 0.0}
	var regulars := Regulars.locals_regulars(state) if kind == "locals" else 0
	var players := mini(interest(state, kind, fee, rng) + regulars, seats(state))
	if kind == "sealed":
		var key: String = event.get("product", "")
		var b: Dictionary = catalog.boosters.get(Inventory.split_sealed(key)[0], {})
		if key == "" or b.is_empty():
			return res
		players = mini(players, Inventory.count(state.inventory.sealed, key) / SEALED_PACKS)
		Inventory.take(state.inventory.sealed, key, players * SEALED_PACKS)
		res["revenue"] = players * SEALED_PACKS * int(b.get("msrp", 399))
		res["rep"] = 0.4 * players
	elif kind == "locals":
		res["revenue"] = players * fee
		var prizes := players / PRIZE_EVERY
		var given := 0
		while given < prizes:
			var k := best_booster(state, catalog)
			if k == "":
				break
			given += Inventory.take(state.inventory.sealed, k, prizes - given)
		res["prizes"] = given
		res["short_prizes"] = prizes - given
		res["rep"] = minf(0.3 * players, 4.0) - 2.0 * res["short_prizes"]
		for id in Regulars.ids():
			if Regulars.CAST[id]["tier"] in ["competitive", "kid"]:
				Regulars.adjust(state, id, 2.0)
		for card_key in meta_picks(catalog, state.date(), 3 if players >= 4 else 0, rng):
			state.market.nudge(card_key, rng.randf_range(1.05, 1.15))
	else:
		return res
	res["players"] = players
	state.cash += res["revenue"]
	state.today["revenue"] += res["revenue"]
	state.reputation = clampf(state.reputation + res["rep"], 0.0, 100.0)
	return res


## True on the last open day of an in-game month.
static func is_month_end(state: ShopState) -> bool:
	return state.date_for(state.day + 1).substr(0, 7) != state.date().substr(0, 7)


## National results: spikes the winning deck's cards, cools last month's
## hot ones. Returns the spiked card keys.
static func nationals(state: ShopState, catalog: Node, rng: RandomNumberGenerator) -> Array:
	Regulars.new_month(state)
	for k in state.market.trend.keys():
		if state.market.trend[k] > 1.3:
			state.market.nudge(k, 0.85)
	var picks := meta_picks(catalog, state.date(), NATIONALS_PICKS, rng)
	for k in picks:
		state.market.nudge(k, rng.randf_range(1.25, 1.6))
	return picks


## Visitor multiplier while a product released within the window.
static func release_multiplier(catalog: Node, date: String) -> float:
	for uid in Distributor.available(catalog, date):
		var rel := str(catalog.boosters[uid].get("release_date", ""))
		if rel != "" and rel > GameDate.add_days(date, -RELEASE_WINDOW):
			return RELEASE_VISITORS
	return 1.0
