extends RefCounted
## Regulars: visits, loyalty, wishlist purchases, locals attendance, saves.


func run(t) -> void:
	var st := ShopState.new()
	var seen := {}
	for i in 50:
		for id in Regulars.todays_visitors(st, t.rng):
			seen[id] = true
	t.check("every regular visits sometimes", seen.size() == Regulars.CAST.size())
	t.check("starts unloyal", not Regulars.is_loyal(st, "rosa"))
	Regulars.adjust(st, "rosa", 40.0)
	t.check("loyalty grows", Regulars.is_loyal(st, "rosa"))
	Regulars.adjust(st, "rosa", 500.0)
	t.check("loyalty capped", Regulars.record(st, "rosa")["loyalty"] == 100.0)
	t.check("loyal regular plays locals", Regulars.locals_regulars(st) == 1)
	t.check("kids buy packs", Regulars.kind_for(st, "jun") == "packs")
	var rt := ShopState.from_dict(JSON.parse_string(JSON.stringify(st.to_dict())))
	t.check("saved", rt.regulars["rosa"]["loyalty"] == 100.0)

	var p: Node = t.catalog
	if not t.needs_local():
		return
	st.day = 40
	var want := Regulars.wish(st, p, "rosa", t.rng)
	t.check("competitive regular wants a card", want != "" and p.cards.has(want))
	t.check("wish is stable", Regulars.wish(st, p, "rosa", t.rng) == want)
	t.check("collectors don't wish", Regulars.wish(st, p, "mags", t.rng) == "")
	var key := Inventory.single_key("sets:LOB", want, "common", "unl", "nm")
	Inventory.add(st.inventory.singles, key, 1)
	st.singles_markup = 140
	var plan := Regulars.decide_single(st, p, "rosa", t.rng)
	t.check("buys wish at 140%", plan["action"] == "buy" and plan["single"] == key and plan.get("wish", false))
	st.singles_markup = 200
	t.check("not at 200%", Regulars.decide_single(st, p, "rosa", t.rng)["action"] == "leave")
	Regulars.wish_granted(st, "rosa")
	t.check("new wish after granted", Regulars.record(st, "rosa")["wish"] == "")
	Regulars.wish(st, p, "theo", t.rng)
	Events.nationals(st, p, t.rng)
	t.check("nationals reset wishes", Regulars.record(st, "theo")["wish"] == "")
