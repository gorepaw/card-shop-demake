class_name Regulars
extends RefCounted
## Regulars: recurring customers with a look, a habit, a wishlist card and
## loyalty. They're generated per save (original names, a look, a duelist
## tier and three favourite deck archetypes); they play the first archetype
## that's viable by the in-game date, so their decks change as sets come out.
## More turn up as the shop's reputation grows, and ones whose loyalty
## bottoms out stop coming. No story cast.
##
## Tiers: kid / casual buy packs; competitive chase their wish card in the
## singles case; collector hunts high rarities. Loyalty (0..100) grows with
## good visits and events, drops when they leave unhappy. Loyal regulars
## (LOYAL+) never miss locals and wait longer in line.
##
## A record in state.regulars: {name, variant, tier, decks, visit, loyalty,
## visits, wish}.

const LOYAL := 60.0
const WISH_PREMIUM := 1.5          # competitive regulars pay up to this x value for their wish
const START_LOYALTY := 30.0
const START_COUNT := 4
const MAX_COUNT := 10
const NEW_CHANCE := 0.25           # chance a day that a new regular appears, when there's room
const DRIFT_BELOW := 10.0          # loyalty under which a regular may stop coming
const DRIFT_CHANCE := 0.3
## Tier odds for a new regular.
const TIER_ODDS := {"kid": 0.3, "casual": 0.25, "competitive": 0.3, "collector": 0.15}
## Original first names.
const NAMES := ["Ash", "Bea", "Cal", "Dee", "Eli", "Fay", "Gus", "Hal", "Ivy", "Jo", "Kit", "Lou",
	"Max", "Nia", "Oz", "Pip", "Quin", "Ray", "Sal", "Tam", "Uma", "Vic", "Wes", "Xan", "Yuri",
	"Zed", "Ari", "Bo", "Cy", "Dax", "Em", "Finn", "Gia", "Hux", "Isa", "Jax", "Kai", "Lia",
	"Mo", "Ned", "Ora", "Pax", "Rex", "Sky", "Teo", "Val", "Wren", "Zoe"]
const LINES := {
	"kid": {"greet": ["Did the new packs come in?", "I'm gonna pull a holo today!",
			"My big brother says this shop is legit.", "Just one more pack..."],
		"happy": ["Best shop ever!", "Yesss!"], "unhappy": ["Aww...", "My allowance..."]},
	"casual": {"greet": ["My kid won't stop talking about this game.", "Which of these is good for beginners?",
			"Just here for a few packs."],
		"happy": ["That'll make someone's week.", "Nice."], "unhappy": ["Pricier than I thought."]},
	"competitive": {"greet": ["Testing a new build for locals.", "Prices on staples are wild this month.",
			"Nationals results are out. Everyone's copying the winner.", "Got any trades?"],
		"happy": ["Exactly what I needed.", "Deck's finally done."], "unhappy": ["I'll check the other shop.", "Too rich for me."]},
	"collector": {"greet": ["Anything shiny in the case?", "1st Editions only, if you've got them."],
		"happy": ["This one's going in the binder."], "unhappy": ["Nothing worth it today."]},
}


## Today's regulars, generating the first ones for a new (or pre-procedural)
## save.
static func ids(state: ShopState) -> Array:
	ensure(state)
	var out := state.regulars.keys()
	out.sort()
	return out


static func ensure(state: ShopState) -> void:
	for id in state.regulars.keys():
		if not state.regulars[id].has("name"):     # an old save's fixed cast
			state.regulars.erase(id)
	if state.regulars.is_empty():
		var rng := RandomNumberGenerator.new()
		rng.seed = hash("regulars|%d|%s" % [state.day, state.pacing])
		for i in START_COUNT:
			add_new(state, rng)


## Generates a new regular. Returns its id.
static func add_new(state: ShopState, rng: RandomNumberGenerator) -> String:
	var n := 1
	while state.regulars.has("r%d" % n):
		n += 1
	var id := "r%d" % n
	var taken := state.regulars.values().map(func(r): return r.get("name", ""))
	var free := NAMES.filter(func(x): return not x in taken)
	var new_tier := "casual"
	var roll := rng.randf()
	for t in TIER_ODDS:
		roll -= TIER_ODDS[t]
		if roll <= 0.0:
			new_tier = t
			break
	var decks := Archetypes.ids()
	RandomAgent._shuffle(decks, rng)
	state.regulars[id] = {"name": free[rng.randi_range(0, free.size() - 1)] if not free.is_empty() else "Regular %d" % n,
		"variant": rng.randi_range(0, SpriteSheets.CUSTOMER_VARIANTS - 1), "tier": new_tier,
		"decks": decks.slice(0, 3), "visit": snappedf(rng.randf_range(0.25, 0.55), 0.01),
		"loyalty": START_LOYALTY, "visits": 0, "wish": ""}
	return id


## End of day: a new regular may appear when reputation has room for one;
## one whose loyalty bottomed out may stop coming. Notes names in today.
static func daily(state: ShopState, rng: RandomNumberGenerator) -> void:
	ensure(state)
	var room := clampi(START_COUNT + int(state.reputation / 16.0), START_COUNT, MAX_COUNT)
	if state.regulars.size() < room and rng.randf() < NEW_CHANCE:
		var id := add_new(state, rng)
		state.today["regulars_new"] = state.today.get("regulars_new", []) + [name(state, id)]
	for id in state.regulars.keys():
		var r: Dictionary = state.regulars[id]
		if float(r["loyalty"]) < DRIFT_BELOW and int(r["visits"]) >= 3 and rng.randf() < DRIFT_CHANCE:
			state.today["regulars_left"] = state.today.get("regulars_left", []) + [r["name"]]
			state.regulars.erase(id)


static func record(state: ShopState, id: String) -> Dictionary:
	ensure(state)
	return state.regulars.get(id, {"name": "?", "variant": 0, "tier": "casual", "decks": [], "visit": 0.0,
		"loyalty": START_LOYALTY, "visits": 0, "wish": ""})


static func name(state: ShopState, id: String) -> String:
	return str(record(state, id)["name"])


static func tier(state: ShopState, id: String) -> String:
	return str(record(state, id)["tier"])


static func is_loyal(state: ShopState, id: String) -> bool:
	return float(record(state, id)["loyalty"]) >= LOYAL


static func adjust(state: ShopState, id: String, delta: float) -> void:
	if not state.regulars.has(id):
		return
	var r := record(state, id)
	r["loyalty"] = clampf(float(r["loyalty"]) + delta, 0.0, 100.0)


## Which regulars come in today. Loyalty nudges the odds.
static func todays_visitors(state: ShopState, rng: RandomNumberGenerator) -> Array:
	var out := []
	for id in ids(state):
		var chance: float = float(record(state, id)["visit"]) * (0.7 + float(record(state, id)["loyalty"]) / 100.0)
		if rng.randf() < chance:
			out.append(id)
	return out


## Customer kind for a regular's visit (Economy kinds: packs / singles).
static func kind_for(state: ShopState, id: String) -> String:
	var rt := tier(state, id)
	if rt in ["competitive", "collector"] and not state.inventory.singles.is_empty():
		return "singles"
	return "packs"


## Competitive regulars want one of the best cards for their archetype (the
## meta when they have none yet); a new one after they get it or at month
## end. Returns the card key or "".
static func wish(state: ShopState, catalog: Node, id: String, rng: RandomNumberGenerator) -> String:
	if tier(state, id) != "competitive":
		return ""
	var r := record(state, id)
	if r["wish"] == "" or not catalog.cards.has(r["wish"]):
		var arch := archetype(catalog, state, id)
		var picks := Archetypes.best(catalog, arch, state.date(), 5) if arch != "" else []
		if picks.is_empty():
			picks = Events.meta_picks(catalog, state.date(), 1, rng)
		r["wish"] = picks[rng.randi_range(0, picks.size() - 1)] if not picks.is_empty() else ""
	return r["wish"]


## The archetype a regular plays this date: their first viable favourite,
## else "" (a mixed deck).
static func archetype(catalog: Node, state: ShopState, id: String) -> String:
	return Archetypes.first_viable(catalog, state.date(), record(state, id).get("decks", []))


## A regular at the singles case. Competitive: their wish card at up to
## WISH_PREMIUM x value. Collector: the priciest super-rare-or-better they can
## afford. Otherwise the crowd's logic.
static func decide_single(state: ShopState, catalog: Node, id: String, rng: RandomNumberGenerator) -> Dictionary:
	var date := state.date()
	var rt := tier(state, id)
	var best := ""
	var best_value := -1
	var want := wish(state, catalog, id, rng)
	for k in state.inventory.singles:
		var s := Inventory.parse_single(k)
		if rt == "competitive" and s["card"] != want:
			continue
		if rt == "collector" and Economy.RARITY_RANK.get(s["rarity"], 0) < Economy.HIT_RANK:
			continue
		var v := state.market.single_price(catalog, k, date, Banlists.market_limit(catalog, s["card"], date))
		if (rt == "competitive" and (best == "" or v < best_value)) or (rt == "collector" and v > best_value):
			best = k
			best_value = v
	if best == "":
		return Economy.decide_single(state, catalog, rng)
	var asking := best_value * state.singles_markup / 100
	var limit := best_value * (WISH_PREMIUM if rt == "competitive" else 1.25)
	if asking > limit:
		return {"action": "leave", "reason": "pricey"}
	var plan := {"action": "buy", "single": best, "price": asking}
	if rt == "competitive":
		plan["wish"] = true
	return plan


## After a regular's wish is fulfilled.
static func wish_granted(state: ShopState, id: String) -> void:
	record(state, id)["wish"] = ""
	adjust(state, id, 8.0)


## Month end: competitive regulars chase the new meta.
static func new_month(state: ShopState) -> void:
	for id in state.regulars:
		state.regulars[id]["wish"] = ""


static func line(state: ShopState, id: String, mood: String, rng: RandomNumberGenerator) -> String:
	var lines: Array = LINES.get(tier(state, id), LINES["casual"]).get(mood, [""])
	return lines[rng.randi_range(0, lines.size() - 1)]


## Loyal regulars who'll always play locals.
static func locals_regulars(state: ShopState) -> int:
	var n := 0
	for id in ids(state):
		if tier(state, id) != "collector" and is_loyal(state, id):
			n += 1
	return n
