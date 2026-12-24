extends RefCounted
## Regulars: generated per save, visits, loyalty, wishlist purchases, locals
## attendance, coming and going, saves.


func run(t) -> void:
	var st := ShopState.new()
	for i in Regulars.START_COUNT:
		Regulars.add_new(st, t.rng)
	var ids := Regulars.ids(st)
	t.check("starts with a few regulars", ids.size() == Regulars.START_COUNT)
	var names := ids.map(func(id): return Regulars.name(st, id))
	t.check("distinct names", names.all(func(n): return names.count(n) == 1))
	t.check("each has three archetypes", ids.all(func(id): return Regulars.record(st, id)["decks"].size() == 3))
	var seen := {}
	for i in 60:
		for id in Regulars.todays_visitors(st, t.rng):
			seen[id] = true
	t.check("every regular visits sometimes", seen.size() == ids.size())
	var a: String = ids[0]
	t.check("starts unloyal", not Regulars.is_loyal(st, a))
	Regulars.adjust(st, a, 40.0)
	t.check("loyalty grows", Regulars.is_loyal(st, a))
	Regulars.adjust(st, a, 500.0)
	t.check("loyalty capped", Regulars.record(st, a)["loyalty"] == 100.0)
	st.regulars[a]["tier"] = "kid"
	t.check("loyal regular plays locals", Regulars.locals_regulars(st) == 1)
	t.check("kids buy packs", Regulars.kind_for(st, a) == "packs")
	var rt := ShopState.from_dict(JSON.parse_string(JSON.stringify(st.to_dict())))
	t.check("saved", rt.regulars[a]["loyalty"] == 100.0 and rt.regulars[a]["name"] == st.regulars[a]["name"])
	# old saves' fixed cast is replaced
	var old := ShopState.new()
	old.regulars = {"rosa": {"loyalty": 50.0, "visits": 3, "wish": ""}}
	t.check("old cast replaced", Regulars.ids(old).size() == Regulars.START_COUNT and not old.regulars.has("rosa"))
	# reputation brings more; neglected ones drift off
	var grow := ShopState.new()
	grow.reputation = 100.0
	var g := RandomNumberGenerator.new()
	g.seed = 3
	for i in 80:
		Regulars.daily(grow, g)
	t.check("high reputation fills up (%d)" % grow.regulars.size(), grow.regulars.size() == Regulars.MAX_COUNT)
	var b: String = Regulars.ids(grow)[0]
	grow.regulars[b]["loyalty"] = 0.0
	grow.regulars[b]["visits"] = 5
	grow.reputation = 0.0
	for i in 30:
		Regulars.daily(grow, g)
	t.check("a neglected regular stops coming", not grow.regulars.has(b))

	var p: Node = t.catalog
	if not t.needs_local():
		return
	st.day = 40
	var c: String = ids[1]
	var d: String = ids[2]
	st.regulars[c]["tier"] = "competitive"
	st.regulars[d]["tier"] = "collector"
	var want := Regulars.wish(st, p, c, t.rng)
	t.check("competitive regular wants a card", want != "" and p.cards.has(want))
	t.check("wish is stable", Regulars.wish(st, p, c, t.rng) == want)
	t.check("collectors don't wish", Regulars.wish(st, p, d, t.rng) == "")
	var key := Inventory.single_key("sets:LOB", want, "common", "unl", "nm")
	Inventory.add(st.inventory.singles, key, 1)
	st.singles_markup = 140
	var plan := Regulars.decide_single(st, p, c, t.rng)
	t.check("buys wish at 140%", plan["action"] == "buy" and plan["single"] == key and plan.get("wish", false))
	st.singles_markup = 200
	t.check("not at 200%", Regulars.decide_single(st, p, c, t.rng)["action"] == "leave")
	Regulars.wish_granted(st, c)
	t.check("new wish after granted", Regulars.record(st, c)["wish"] == "")
	Regulars.wish(st, p, c, t.rng)
	Events.nationals(st, p, t.rng)
	t.check("nationals reset wishes", Regulars.record(st, c)["wish"] == "")
