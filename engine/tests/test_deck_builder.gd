extends RefCounted
## Opponent decks: size, legality by date, tier styles, monthly stability.


func run(t) -> void:
	var p: Node = t.catalog
	if not t.needs_local():
		return
	for tier in ["kid", "casual", "competitive"]:
		for date in ["2002-04-01", "2004-06-01", "2005-12-01"]:
			var d := DeckBuilder.build(p, date, tier, t.rng)
			var main: Array = d["main"]
			t.check("%s %s: 40 cards" % [tier, date], main.size() == 40)
			var bucket := {}
			for code in main:
				Inventory.add(bucket, Inventory.single_key("sets:LOB", str(code), "common", "unl", "nm"), 1)
			var st := DeckRules.check(p, bucket, date)
			t.check("%s %s: legal (%s)" % [tier, date, st["problems"]], st["ok"])
			var released := Events.released_cards(p, date)
			t.check("%s %s: only released cards" % [tier, date], main.all(func(c): return str(c) in released))
	# competitive decks are stronger than kids' decks
	var restricted := Banlists.ever_restricted(p)
	var strength := func(d: Dictionary) -> float:
		var s := 0.0
		for c in d["main"]:
			s += Events.power(p, str(c), "2004-06-01", restricted)
		return s
	var kid := 0.0
	var comp := 0.0
	for i in 5:
		kid += strength.call(DeckBuilder.build(p, "2004-06-01", "kid", t.rng))
		comp += strength.call(DeckBuilder.build(p, "2004-06-01", "competitive", t.rng))
	t.check("competitive stronger than kid", comp > kid * 1.3)
	var st := ShopState.new()
	st.day = 40
	t.check("regular's deck stable within a month", DeckBuilder.for_regular(p, st, "rosa") == DeckBuilder.for_regular(p, st, "rosa"))
	var a := DeckBuilder.for_regular(p, st, "rosa")
	st.day = 47
	t.check("and changes next month", DeckBuilder.for_regular(p, st, "rosa") != a)
	# sealed: a deck from six opened packs uses only what was opened
	var pool := []
	for i in 6:
		pool += p.open_booster("sets:LOB").map(func(x): return x["card"]["key"])
	var sd := DeckBuilder.from_pool(p, pool, "2004-06-01")
	var have := {}
	for k in pool:
		have[str(k)] = have.get(str(k), 0) + 1
	var used := {}
	for c in sd["main"] + sd["extra"]:
		used[str(c)] = used.get(str(c), 0) + 1
	t.check("sealed deck up to 40 cards", sd["main"].size() <= 40 and sd["main"].size() >= 20)
	t.check("sealed deck only uses opened copies", used.keys().all(func(k): return used[k] <= int(have.get(k, 0))))
	t.check("sealed deck has no ritual monsters", sd["main"].all(func(c):
		return not "ritual" in p.cards[str(c)].get("monster_types", [])))
