class_name DeckBuilder
extends RefCounted
## Builds opponent decks from cards released by the in-game date, legal under
## that date's banlist. Style follows the duelist's tier: kids grab big
## vanilla monsters, competitive players pick by tournament strength. A
## regular's deck is seeded by their id and the month, so it evolves as new
## sets come out but stays stable within a month.

const SIZE := 40
const MIX := {"monster": 20, "spell": 12, "trap": 8}
## Strength exponent per tier: higher = closer to the meta.
const SHARPNESS := {"kid": 0.0, "casual": 1.0, "collector": 1.0, "competitive": 3.0, "rival": 4.0}


## {"main": [int passcode], "extra": []} or empty arrays if the pool is too small.
static func build(catalog: Node, date: String, tier: String, rng: RandomNumberGenerator) -> Dictionary:
	var restricted := Banlists.ever_restricted(catalog)
	var by_kind := {"monster": [], "spell": [], "trap": []}
	for k in Events.released_cards(catalog, date):
		if not k.is_valid_int():
			continue
		var c: Dictionary = catalog.cards[k]
		var kind: String = c.get("kind", "")
		if not by_kind.has(kind) or not _playable(c):
			continue
		by_kind[kind].append(k)
	var copies := {}
	var main: Array[int] = []
	for kind in MIX:
		var pool: Array = by_kind[kind]
		var weights := pool.map(func(k): return _weight(catalog, k, date, tier, restricted))
		var want: int = MIX[kind]
		var guard := 0
		while want > 0 and guard < 2000:
			guard += 1
			var k := _pick(pool, weights, rng)
			if k == "":
				break
			var limit := Banlists.limit(catalog, k, date)
			var have := int(copies.get(k, 0))
			if have >= limit:
				continue
			# competitive decks run playsets of good cards; others spread out
			var n := mini(mini(limit - have, want), rng.randi_range(1, 3) if tier in ["competitive", "rival"] else 1)
			for i in n:
				main.append(int(k))
			copies[k] = have + n
			want -= n
	if main.size() < SIZE:
		return {"main": [], "extra": []}
	return {"main": main, "extra": []}


## Main-deck cards a simple opponent can use: no fusions (extra deck) or
## ritual monsters (they need their ritual spell), and monsters of level 6 or
## lower so hands aren't clogged.
static func _playable(c: Dictionary) -> bool:
	if c.get("kind") == "monster":
		var types: Array = c.get("monster_types", [])
		return not ("fusion" in types or "ritual" in types) and int(c.get("level", 0)) <= 6
	if c.get("kind") == "spell":
		return c.get("spell_type", "") != "ritual"
	return true


static func _weight(catalog: Node, k: String, date: String, tier: String, restricted: Dictionary) -> float:
	var c: Dictionary = catalog.cards[k]
	if tier == "kid":
		# big numbers on the card are what matter
		return 1.0 + float(c.get("atk", 0)) / 500.0 if c.get("kind") == "monster" else 0.6
	var p := maxf(Events.power(catalog, k, date, restricted), 0.05)
	return pow(p, float(SHARPNESS.get(tier, 1.0)))


static func _pick(pool: Array, weights: Array, rng: RandomNumberGenerator) -> String:
	var total := 0.0
	for w in weights:
		total += w
	if total <= 0.0:
		return ""
	var r := rng.randf() * total
	for i in pool.size():
		r -= weights[i]
		if r <= 0.0:
			return pool[i]
	return pool[-1]


## A regular's deck this month.
static func for_regular(catalog: Node, state: ShopState, id: String) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("%s|%s" % [id, state.date().substr(0, 7)])
	return build(catalog, state.date(), Regulars.CAST[id]["tier"], rng)


## The player's deck as passcodes: main and fusion (extra) separated.
static func from_inventory(catalog: Node, bucket: Dictionary) -> Dictionary:
	var main: Array[int] = []
	var extra: Array[int] = []
	for key in bucket:
		var card_key: String = Inventory.parse_single(key)["card"]
		if not card_key.is_valid_int():
			continue
		var target := extra if DeckRules.is_extra(catalog.cards.get(card_key, {})) else main
		for i in int(bucket[key]):
			target.append(int(card_key))
	return {"main": main, "extra": extra}
