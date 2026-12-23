extends RefCounted
## Dates, distributor, inventory, save round-trip (no ROM data needed), then
## pack opening with the real set snapshot (needs local packs).


func run(t) -> void:
	t.check("add_months clamps", GameDate.add_months("2002-01-31", 1) == "2002-02-28")
	t.check("days_between", GameDate.days_between("2002-03-08", "2002-05-07") == 60)
	t.check("money", GameDate.money(39) == "$0.39" and GameDate.money(-1250) == "-$12.50")
	var st := ShopState.new()
	t.check("compressed day 0", st.date() == "2002-03-01")
	st.day = 9
	t.check("compressed week 2 day 2", st.date() == "2002-04-09")
	st.pacing = "real_days"
	st.day = 4
	t.check("real day 4", st.date() == "2002-03-08")
	t.check("old save rejected", ShopState.from_dict({"version": 1}) == null)

	var p: Node = t.catalog
	var lob: Dictionary = p.boosters.get("sets:LOB", {})
	t.check("LOB from snapshot", lob.get("release_date") == "2002-03-08")
	var cards_only := func(uids: Array) -> Array: return uids.filter(func(u): return not Accessories.is_accessory(p.boosters[u]))
	t.check("nothing before LOB", cards_only.call(Distributor.available(p, "2002-03-04")).is_empty())
	t.check("44 dated products by 2006", cards_only.call(Distributor.available(p, "2006-12-31")).size() == 44)
	t.check("1st edition at launch", Distributor.edition_for(lob, "2002-03-10") == "1st")
	t.check("unlimited later", Distributor.edition_for(lob, "2002-08-01") == "unl")
	if not t.needs_local():
		return

	t.check("ROM boosters hidden when real sets exist", not Distributor.available(p, "2006-12-31").has("wc2006_usa:wc2006_00"))
	t.check("LOB secret rare", lob["rarities"].get("39111158", "") == "secret")
	var pulls: Array = p.open_booster("sets:LOB")
	t.check("LOB pack has 9 cards", pulls.size() == 9)

	var inv := Inventory.new()
	var key := Inventory.sealed_key("sets:LOB", "1st")
	Inventory.add(inv.sealed, key, 2)
	inv.open_sealed(key, p, t.rng)
	t.check("open_sealed adds 9 singles", Inventory.total(inv.singles) == 9 and Inventory.count(inv.sealed, key) == 1)
	var sk: String = inv.singles.keys()[0]
	t.check("single key parses", Inventory.parse_single(sk)["edition"] == "1st")
	t.check("move to deck", inv.move_to_deck(sk) == 1 and Inventory.total(inv.deck) == 1)

	var s2 := ShopState.new()
	s2.day = 2
	t.check("order LOB box", s2.order_box("sets:LOB", lob))
	for i in s2.shelves.size():
		if s2.inventory.sealed.is_empty():
			break
		s2.stock_shelf(i, s2.inventory.sealed.keys()[0], lob["msrp"])
	var r := Economy.simulate_day(s2, p.boosters, t.rng)
	t.check("simulated day sells", r["packs_sold"] > 0)
	var rt := ShopState.from_dict(JSON.parse_string(JSON.stringify(s2.to_dict())))
	t.check("save round-trip", rt != null and rt.cash == s2.cash and rt.inventory.sealed == s2.inventory.sealed and rt.shelves == s2.shelves)
