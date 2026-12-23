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
## With an archetype (see Archetypes), a share of each kind's slots goes to
## cards that fit it: most of the monsters for a type deck, about half of
## every kind for an effect deck.
static func build(catalog: Node, date: String, tier: String, rng: RandomNumberGenerator, archetype := "") -> Dictionary:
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
	var arch: Dictionary = Archetypes.ALL.get(archetype, {})
	var type_deck := arch.has("races") or arch.has("types")
	var copies := {}
	var main: Array[int] = []
	for kind in MIX:
		var pool: Array = by_kind[kind]
		var want: int = MIX[kind]
		if not arch.is_empty():
			var share := (0.75 if kind == "monster" else 0.25) if type_deck else 0.5
			var fitting := pool.filter(func(k): return Archetypes.fits(archetype, catalog.cards[k]))
			want -= _fill(catalog, fitting, roundi(want * share), date, tier, restricted, rng, copies, main)
		want -= _fill(catalog, pool, want, date, tier, restricted, rng, copies, main)
	if main.size() < SIZE:
		return {"main": [], "extra": []}
	return {"main": main, "extra": []}


## Adds up to `want` cards from `pool` to `main`, weighted by tier and within
## banlist limits. Returns how many were added.
static func _fill(catalog: Node, pool: Array, want: int, date: String, tier: String, restricted: Dictionary,
		rng: RandomNumberGenerator, copies: Dictionary, main: Array[int]) -> int:
	var weights := pool.map(func(k): return _weight(catalog, k, date, tier, restricted))
	var added := 0
	var guard := 0
	while added < want and guard < 2000:
		guard += 1
		var k := _pick(pool, weights, rng)
		if k == "":
			break
		var limit := Banlists.limit(catalog, k, date)
		var have := int(copies.get(k, 0))
		if have >= limit:
			continue
		# competitive decks run playsets of good cards; others spread out
		var n := mini(mini(limit - have, want - added), rng.randi_range(1, 3) if tier in ["competitive", "rival"] else 1)
		for i in n:
			main.append(int(k))
		copies[k] = have + n
		added += n
	return added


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
	return build(catalog, state.date(), Regulars.CAST[id]["tier"], rng, Regulars.archetype(catalog, state, id))


## A sealed deck from a pool of card keys (what someone opened): the
## strongest cards by the usual mix, then the best of the rest, up to 40.
## Fusions in the pool go to the extra deck; ritual monsters stay out, and
## at most two monsters need two tributes.
static func from_pool(catalog: Node, keys: Array, date: String) -> Dictionary:
	var restricted := Banlists.ever_restricted(catalog)
	var by_kind := {"monster": [], "spell": [], "trap": []}
	var extra: Array[int] = []
	for k in keys:
		var key := str(k)
		var c: Dictionary = catalog.cards.get(key, {})
		if not key.is_valid_int() or c.is_empty():
			continue
		var types: Array = c.get("monster_types", [])
		if "fusion" in types:
			if extra.size() < 15:
				extra.append(int(key))
			continue
		if "ritual" in types or not by_kind.has(c.get("kind", "")):
			continue
		by_kind[c["kind"]].append(key)
	var score := func(k: String) -> float: return Events.power(catalog, k, date, restricted)
	var main: Array[int] = []
	var rest: Array = []
	var big := 0
	for kind in MIX:
		var pool: Array = by_kind[kind]
		pool.sort_custom(func(a, b): return score.call(a) > score.call(b))
		var taken := 0
		for k in pool:
			var heavy: bool = kind == "monster" and int(catalog.cards[k].get("level", 0)) >= 7
			if taken < int(MIX[kind]) and (not heavy or big < 2):
				main.append(int(k))
				taken += 1
				big += 1 if heavy else 0
			elif not heavy:
				rest.append(k)
	rest.sort_custom(func(a, b): return score.call(a) > score.call(b))
	for k in rest:
		if main.size() >= SIZE:
			break
		main.append(int(k))
	return {"main": main, "extra": extra}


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
