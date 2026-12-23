class_name Market
extends RefCounted
## Singles prices. A card's value = rarity base x playability x trend, then
## per-copy edition and condition multipliers, plus set-age effects (launch
## hype, out-of-print scarcity). All money in cents.
##
## Only the trend (a slow per-card random walk, later nudged by tournament
## results) is persisted; everything else is derived from the catalog.

const RARITY_BASE := {
	"common": 10, "short_print": 25, "super_short_print": 60, "rare": 35,
	"super": 120, "parallel": 180, "ultra": 300, "gold": 400, "secret": 500,
	"ultimate": 1200, "ghost": 2000,
}
const FIRST_EDITION_MULT := 1.35
const LAUNCH_DAYS := 45              # new-set hype window
const LAUNCH_HYPE := 0.5             # +50% at release, fading to 0
const OOP_DAYS := 365                # after a year a set is "out of print"
const OOP_PER_YEAR := 0.12

var trend := {}                      # card key -> multiplier (default 1.0)


## 0 (filler) .. 3 (format-defining), from banlist status and card shape.
static func playability(card: Dictionary, limit: int) -> float:
	var p := 0.0
	match limit:
		0: p += 2.5            # forbidden: collectors still chase it
		1: p += 2.0
		2: p += 1.2
	if card.get("kind") == "monster":
		var types: Array = card.get("monster_types", [])
		var lvl := int(card.get("level", 0))
		var atk := int(card.get("atk", 0))
		var is_effect := types.has("effect") or types.has("flip")
		if lvl <= 4:
			if atk >= 1900: p += 0.8
			elif atk >= 1600: p += 0.4
			if is_effect: p += 0.4
		elif lvl <= 6:
			if atk >= 2400: p += 0.5
			if is_effect: p += 0.3
		else:
			if atk >= 2800: p += 0.5
			if is_effect: p += 0.2
		if types.has("fusion") or types.has("ritual"):
			p += 0.2
	else:
		p += 0.3
		if card.get("spell_type") == "quick" or card.get("trap_type") == "counter":
			p += 0.3
	return minf(p, 3.0)


func card_trend(card_key: String) -> float:
	return float(trend.get(card_key, 1.0))


## Market value of one copy.
func price(catalog: Node, printing: Dictionary, edition: String, condition: String, date: String, limit := -1) -> int:
	var card: Dictionary = catalog.cards.get(printing["card"], {})
	var base: float = RARITY_BASE.get(printing["rarity"], 10)
	var v := base * (1.0 + 1.5 * playability(card, limit)) * card_trend(printing["card"])
	if edition == "1st":
		v *= FIRST_EDITION_MULT
	v *= Inventory.CONDITION_VALUE.get(condition, 1.0)
	var product: Dictionary = catalog.boosters.get(printing["set"], {})
	var rel := str(product.get("release_date", ""))
	if rel != "":
		var age := GameDate.days_between(rel, date)
		if age >= 0 and age < LAUNCH_DAYS and RARITY_BASE.get(printing["rarity"], 0) >= RARITY_BASE["super"]:
			v *= 1.0 + LAUNCH_HYPE * (1.0 - float(age) / LAUNCH_DAYS)
		elif age >= OOP_DAYS:
			v *= 1.0 + OOP_PER_YEAR * float(age - OOP_DAYS) / 365.0
	return maxi(5, int(round(v / 5.0)) * 5)


## Price of an inventory single by its key.
func single_price(catalog: Node, single_key: String, date: String, limit := -1) -> int:
	var s := Inventory.parse_single(single_key)
	return price(catalog, s, s["edition"], s["condition"], date, limit)


## Nightly drift: mean-reverting random walk on cards that have a trend entry
## or that `touched` lists (cards the shop holds or just saw).
func nightly(rng: RandomNumberGenerator, touched: Array) -> void:
	for k in touched:
		if not trend.has(k):
			trend[k] = 1.0
	for k in trend.keys():
		var t: float = trend[k]
		t = pow(t, 0.92) * exp(rng.randfn(0.0, 0.04))
		trend[k] = clampf(t, 0.4, 4.0)
		if absf(trend[k] - 1.0) < 0.01:
			trend.erase(k)   # keep saves small


## Pushes a card's demand up or down (tournament results, events).
func nudge(card_key: String, factor: float) -> void:
	trend[card_key] = clampf(card_trend(card_key) * factor, 0.4, 4.0)


func to_dict() -> Dictionary:
	return {"trend": trend}


static func from_dict(d: Dictionary) -> Market:
	var m := Market.new()
	for k in d.get("trend", {}):
		m.trend[k] = float(d["trend"][k])
	return m
