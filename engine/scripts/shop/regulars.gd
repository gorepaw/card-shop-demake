class_name Regulars
extends RefCounted
## Regulars: recurring customers with a look, a habit, a wishlist card and
## loyalty. Each is a duelist tier plus the deck archetypes they like (see
## Archetypes): they play the first one that's viable by the in-game date, so
## their deck changes as sets come out. Names are placeholders; there's no
## story cast.
##
## Tiers: kid / casual buy packs; competitive chase their wish card in the
## singles case; collector hunts high rarities. Loyalty (0..100) grows with
## good visits and events, drops when they leave unhappy. Loyal regulars
## (LOYAL+) never miss locals and wait longer in line.

const LOYAL := 60.0
const WISH_PREMIUM := 1.5          # competitive regulars pay up to this x value for their wish
const START_LOYALTY := 30.0

const CAST := {
	"jun": {"name": "Jun", "variant": 0, "tier": "kid", "visit": 0.55, "decks": ["dragon", "warrior", "beatdown"],
		"greet": ["Did the new packs come in?", "I'm gonna pull a holo today!"],
		"happy": ["Best shop ever!"], "unhappy": ["Aww..."]},
	"benny": {"name": "Benny", "variant": 3, "tier": "kid", "visit": 0.35, "decks": ["machine", "beast", "beatdown"],
		"greet": ["My big brother says this shop is legit.", "Just one more pack..."],
		"happy": ["Yesss!"], "unhappy": ["My allowance..."]},
	"rosa": {"name": "Rosa", "variant": 1, "tier": "competitive", "visit": 0.45, "decks": ["control", "warrior", "beatdown"],
		"greet": ["Testing a new build for locals.", "Prices on staples are wild this month."],
		"happy": ["Exactly what I needed."], "unhappy": ["I'll check the other shop."]},
	"theo": {"name": "Theo", "variant": 4, "tier": "competitive", "visit": 0.4, "decks": ["burn", "fiend", "control"],
		"greet": ["Nationals results are out. Everyone's copying the winner.", "Got any trades?"],
		"happy": ["Deck's finally done."], "unhappy": ["Too rich for me."]},
	"mags": {"name": "Mags", "variant": 2, "tier": "collector", "visit": 0.3, "decks": ["fairy", "spellcaster", "sea"],
		"greet": ["Anything shiny in the case?", "1st Editions only, if you've got them."],
		"happy": ["This one's going in the binder."], "unhappy": ["Nothing worth it today."]},
	"dale": {"name": "Dale", "variant": 5, "tier": "casual", "visit": 0.3, "decks": ["zombie", "insect", "flip"],
		"greet": ["My kid won't stop talking about this game.", "Which of these is good for beginners?"],
		"happy": ["That'll make someone's week."], "unhappy": ["Pricier than I thought."]},
}


static func ids() -> Array:
	var out := CAST.keys()
	out.sort()
	return out


static func record(state: ShopState, id: String) -> Dictionary:
	if not state.regulars.has(id):
		state.regulars[id] = {"loyalty": START_LOYALTY, "visits": 0, "wish": ""}
	return state.regulars[id]


static func is_loyal(state: ShopState, id: String) -> bool:
	return float(record(state, id)["loyalty"]) >= LOYAL


static func adjust(state: ShopState, id: String, delta: float) -> void:
	var r := record(state, id)
	r["loyalty"] = clampf(float(r["loyalty"]) + delta, 0.0, 100.0)


## Which regulars come in today. Loyalty nudges the odds.
static func todays_visitors(state: ShopState, rng: RandomNumberGenerator) -> Array:
	var out := []
	for id in ids():
		var chance: float = CAST[id]["visit"] * (0.7 + float(record(state, id)["loyalty"]) / 100.0)
		if rng.randf() < chance:
			out.append(id)
	return out


## Customer kind for a regular's visit (Economy kinds: packs / singles).
static func kind_for(state: ShopState, id: String) -> String:
	var tier: String = CAST[id]["tier"]
	if tier in ["competitive", "collector"] and not state.inventory.singles.is_empty():
		return "singles"
	return "packs"


## Competitive regulars want one of the best cards for their archetype (the
## meta when they have none yet); a new one after they get it or at month
## end. Returns the card key or "".
static func wish(state: ShopState, catalog: Node, id: String, rng: RandomNumberGenerator) -> String:
	if CAST[id]["tier"] != "competitive":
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
	return Archetypes.first_viable(catalog, state.date(), CAST[id].get("decks", []))


## A regular at the singles case. Competitive: their wish card at up to
## WISH_PREMIUM x value. Collector: the priciest super-rare-or-better they can
## afford. Otherwise the crowd's logic.
static func decide_single(state: ShopState, catalog: Node, id: String, rng: RandomNumberGenerator) -> Dictionary:
	var date := state.date()
	var tier: String = CAST[id]["tier"]
	var best := ""
	var best_value := -1
	var want := wish(state, catalog, id, rng)
	for k in state.inventory.singles:
		var s := Inventory.parse_single(k)
		if tier == "competitive" and s["card"] != want:
			continue
		if tier == "collector" and Economy.RARITY_RANK.get(s["rarity"], 0) < Economy.HIT_RANK:
			continue
		var v := state.market.single_price(catalog, k, date, Banlists.market_limit(catalog, s["card"], date))
		if (tier == "competitive" and (best == "" or v < best_value)) or (tier == "collector" and v > best_value):
			best = k
			best_value = v
	if best == "":
		return Economy.decide_single(state, catalog, rng)
	var asking := best_value * state.singles_markup / 100
	var limit := best_value * (WISH_PREMIUM if tier == "competitive" else 1.25)
	if asking > limit:
		return {"action": "leave", "reason": "pricey"}
	var plan := {"action": "buy", "single": best, "price": asking}
	if tier == "competitive":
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


static func line(id: String, mood: String, rng: RandomNumberGenerator) -> String:
	var lines: Array = CAST[id].get(mood, [""])
	return lines[rng.randi_range(0, lines.size() - 1)]


## Loyal regulars who'll always play locals.
static func locals_regulars(state: ShopState) -> int:
	var n := 0
	for id in ids():
		if CAST[id]["tier"] != "collector" and is_loyal(state, id):
			n += 1
	return n
