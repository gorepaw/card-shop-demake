class_name Events
extends RefCounted
## In-store events and the wider tournament scene.
##
## Tonight's event is picked at the terminal and runs at close:
##   locals  entry fee (adjustable), one backroom pack per PRIZE_EVERY players
##           as prize support; the winning archetype becomes the local meta
##           (singles demand, copycat decks) and its best cards get a bump
##   sealed  each player buys SEALED_PACKS packs of one product at MSRP
##   release a launch night in a set's release week: players each buy
##           RELEASE_PACKS packs of the new set at MSRP and open them on the
##           spot; the set's chase cards get hyped
##   sanctioned  a bigger official tournament, once a month once the shop
##           has the reputation and the tables: fixed higher fee, a
##           sanctioning cost, more prize support, bigger reputation swings
##           and a stronger push on the meta
## Release week: a set's first week brings extra visitors.
## Nationals: at each month's end the "national" winning deck's cards spike
## and last month's hot cards cool off. Half the time the local scene copies
## the national winner.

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
const RELEASE_PACKS := 3
const RELEASE_HYPE := 1.6              # interest multiplier for launch nights
const SANCTION_REP := 65.0             # reputation needed to host
const SANCTION_FEE := 1500             # per player
const SANCTION_COST := 6000            # paid to the organizer each time
const SANCTION_ROUNDS := 4             # rounds you play if you join (locals: 3)
const SHARP_FIELD := 0.6               # share of competitive players at sanctioned events
## Tournament kinds that play like locals, and how they pay out.
const TOURNEYS := {
	"locals": {"prize_every": 3, "rep_per": 0.3, "rep_cap": 4.0, "short": 2.0, "nudge": [1.05, 1.15], "loyalty": 2.0},
	"sanctioned": {"prize_every": 2, "rep_per": 0.6, "rep_cap": 8.0, "short": 3.0, "nudge": [1.1, 1.25], "loyalty": 4.0},
}


static func seats(state: ShopState) -> int:
	return SEATS + (TABLE_SEATS if Growth.owned(state, "tables") else 0)


## Players who'd show up before seats and stock limits.
static func interest(state: ShopState, kind: String, fee: int, rng: RandomNumberGenerator) -> int:
	var base := 3.0 + state.reputation / 8.0 + rng.randi_range(-2, 2)
	if kind == "locals":
		base *= clampf(1.4 - fee / 1000.0, 0.2, 1.4)
	elif kind == "sanctioned":
		base *= 1.8      # players travel for these; the fee doesn't put them off
	elif kind == "release":
		base *= RELEASE_HYPE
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
## Returns {"kind", "players", "revenue", "prizes", "short_prizes", "rep",
## "meta", "cost"} ("meta": the winning archetype; "cost": the sanctioning
## cost, already paid). With
## event["player_first"] the shop owner took first: no archetype wins.
static func run(state: ShopState, catalog: Node, event: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	var kind: String = event.get("kind", "")
	var fee := SANCTION_FEE if kind == "sanctioned" else int(event.get("fee", FEE_DEFAULT))
	var res := {"kind": kind, "players": 0, "revenue": 0, "prizes": 0, "short_prizes": 0, "rep": 0.0}
	var regulars := Regulars.locals_regulars(state) if TOURNEYS.has(kind) else 0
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
	elif kind == "release":
		var key: String = event.get("product", "")
		var uid: String = Inventory.split_sealed(key)[0]
		var b: Dictionary = catalog.boosters.get(uid, {})
		if key == "" or b.is_empty():
			return res
		players = mini(players, Inventory.count(state.inventory.sealed, key) / RELEASE_PACKS)
		Inventory.take(state.inventory.sealed, key, players * RELEASE_PACKS)
		res["revenue"] = players * RELEASE_PACKS * int(b.get("msrp", 399))
		res["rep"] = minf(0.5 * players, 6.0)
		if players >= 4:
			for card_key in set_chase(catalog, uid, state.date(), 3):
				state.market.nudge(card_key, rng.randf_range(1.1, 1.25))
	elif TOURNEYS.has(kind):
		var rules: Dictionary = TOURNEYS[kind]
		res["revenue"] = players * fee
		if kind == "sanctioned":
			state.meta["sanctioned_month"] = state.date().substr(0, 7)
			res["cost"] = SANCTION_COST
			state.cash -= SANCTION_COST
			state.today["spent"] += SANCTION_COST
		var prizes := players / int(rules["prize_every"])
		var given := 0
		while given < prizes:
			var k := best_booster(state, catalog)
			if k == "":
				break
			given += Inventory.take(state.inventory.sealed, k, prizes - given)
		res["prizes"] = given
		res["short_prizes"] = prizes - given
		res["rep"] = minf(float(rules["rep_per"]) * players, float(rules["rep_cap"])) - float(rules["short"]) * res["short_prizes"]
		for id in Regulars.ids(state):
			if Regulars.tier(state, id) in ["competitive", "kid"]:
				Regulars.adjust(state, id, float(rules["loyalty"]))
		res["meta"] = "" if event.get("player_first", false) else locals_winner(state, catalog, players, rng,
			SHARP_FIELD if kind == "sanctioned" else 0.3)
		if res["meta"] != "":
			state.meta["local"] = res["meta"]
			if players >= 4:
				var best := Archetypes.best(catalog, res["meta"], state.date(), 6)
				RandomAgent._shuffle(best, rng)
				for card_key in best.slice(0, 3):
					state.market.nudge(card_key, rng.randf_range(rules["nudge"][0], rules["nudge"][1]))
	else:
		return res
	res["players"] = players
	state.cash += res["revenue"]
	state.today["revenue"] += res["revenue"]
	state.reputation = clampf(state.reputation + res["rep"], 0.0, 100.0)
	return res


## The archetype that takes tonight's locals: loyal regulars bring their
## decks, the rest of the field is crowd decks (some copying the local meta).
static func locals_winner(state: ShopState, catalog: Node, players: int, rng: RandomNumberGenerator, sharp := 0.3) -> String:
	var date := state.date()
	var field := []
	for id in Regulars.ids(state):
		if field.size() < players and Regulars.tier(state, id) != "collector" and Regulars.is_loyal(state, id):
			field.append({"archetype": Regulars.archetype(catalog, state, id), "tier": Regulars.tier(state, id)})
	while field.size() < players:
		field.append({"archetype": Archetypes.crowd(catalog, date, str(state.meta["local"]), rng),
			"tier": crowd_tier(rng.randf(), sharp)})
	return Archetypes.winner(catalog, date, field, rng)


## A tournament crowd duelist's tier from a roll in [0, 1): `sharp` of them
## are competitive, a fifth kids, the rest casual.
static func crowd_tier(roll: float, sharp := 0.3) -> String:
	return "competitive" if roll < sharp else ("kid" if roll < sharp + 0.2 else "casual")


## The backroom product for a launch night: a booster released within the
## release window with packs for at least two players, newest first. "" if none.
static func release_product(state: ShopState, catalog: Node) -> String:
	var best := ""
	var best_rel := ""
	var since := GameDate.add_days(state.date(), -RELEASE_WINDOW)
	for k in state.inventory.sealed:
		var b: Dictionary = catalog.boosters.get(Inventory.split_sealed(k)[0], {})
		var rel := str(b.get("release_date", ""))
		if b.is_empty() or b.get("fixed", false) or str(b.get("product_type", "booster")) != "booster":
			continue
		if rel == "" or rel <= since or rel > state.date() or Inventory.count(state.inventory.sealed, k) < RELEASE_PACKS * 2:
			continue
		if rel > best_rel:
			best = k
			best_rel = rel
	return best


## A set's `n` strongest cards: what everyone's opening packs for.
static func set_chase(catalog: Node, uid: String, date: String, n: int) -> Array:
	var restricted := Banlists.ever_restricted(catalog)
	var keys := {}
	for pk in catalog.printings:
		var pr: Dictionary = catalog.printings[pk]
		if pr["set"] == uid and catalog.cards.has(pr["card"]):
			keys[pr["card"]] = power(catalog, pr["card"], date, restricted)
	var out := keys.keys()
	out.sort_custom(func(a, b): return keys[a] > keys[b])
	return out.slice(0, n)


## Can the shop host a sanctioned tournament tonight? "" if so, else why not.
static func sanction_block(state: ShopState) -> String:
	if not Growth.owned(state, "tables"):
		return "needs tournament tables"
	if state.reputation < SANCTION_REP:
		return "needs reputation %d" % int(SANCTION_REP)
	if str(state.meta.get("sanctioned_month", "")) == state.date().substr(0, 7):
		return "one a month"
	return ""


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
	var date := state.date()
	var field := Archetypes.viable(catalog, date).map(func(id): return {"archetype": id, "tier": "competitive"})
	var arch := Archetypes.winner(catalog, date, field, rng)
	state.meta["national"] = arch
	if arch != "" and rng.randf() < 0.5:
		state.meta["local"] = arch
	# the winning list: the archetype's best cards plus the format's staples
	var picks := []
	if arch != "":
		var best := Archetypes.best(catalog, arch, date, 8)
		RandomAgent._shuffle(best, rng)
		picks = best.slice(0, NATIONALS_PICKS / 2)
	for k in meta_picks(catalog, date, NATIONALS_PICKS, rng):
		if picks.size() < NATIONALS_PICKS and not k in picks:
			picks.append(k)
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
