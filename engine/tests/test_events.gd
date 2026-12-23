extends RefCounted
## Locals, sealed nights, nationals, release-week hype.


func run(t) -> void:
	var p: Node = t.catalog
	if not t.needs_local():
		return
	var rng := RandomNumberGenerator.new(); rng.seed = 7
	var st := ShopState.new()
	st.day = 34   # month_per_week: Jul 25 2002, last day of the month
	t.check("month end", Events.is_month_end(st) and not (func(): st.day = 33; var r = Events.is_month_end(st); st.day = 34; return r).call())
	t.check("released pool grows", Events.released_cards(p, "2002-04-01").size() < Events.released_cards(p, "2004-01-01").size())
	t.check("no pool before LOB", Events.released_cards(p, "2002-01-01").is_empty())
	# meta picks are strong, distinct, released
	var restricted := Banlists.ever_restricted(p)
	var pool := Events.released_cards(p, "2002-07-25")
	var counts := {}
	for i in 30:
		for k in Events.meta_picks(p, "2002-07-25", 6, rng):
			counts[k] = counts.get(k, 0) + 1
	var top := counts.keys()
	top.sort_custom(func(a, b): return counts[a] > counts[b])
	var strong := top.slice(0, 10).filter(func(k): return Events.power(p, k, "2002-07-25", restricted) >= 1.0).size()
	t.check("top picks strong (%d/10)" % strong, strong == 10)
	t.check("picks released", top.all(func(k): return k in pool))
	var picks := Events.meta_picks(p, "2004-06-01", 6, rng)
	t.check("6 distinct", picks.size() == 6 and picks.duplicate().filter(func(k): return picks.count(k) == 1).size() == 6)
	t.check("no forbidden in 2004", picks.all(func(k): return Banlists.limit(p, k, "2004-06-01") > 0))
	# locals with and without prize stock
	st.reputation = 60.0
	Inventory.add(st.inventory.sealed, "sets:LOB|unl", 10)
	var cash := st.cash
	var r := Events.run(st, p, {"kind": "locals", "fee": 500}, rng)
	t.check("seats cap", r["players"] <= Events.SEATS)
	t.check("fees", st.cash == cash + r["players"] * 500 and r["revenue"] == r["players"] * 500)
	t.check("prizes taken", Inventory.count(st.inventory.sealed, "sets:LOB|unl") == 10 - r["players"] / 3 and r["short_prizes"] == 0)
	st.inventory.sealed.clear()
	r = Events.run(st, p, {"kind": "locals", "fee": 0}, rng)
	t.check("short prizes hurt", r["players"] < 3 or (r["short_prizes"] > 0 and r["rep"] < 0.3 * r["players"]))
	# sealed
	Inventory.add(st.inventory.sealed, "sets:MRD|1st", 20)
	cash = st.cash
	r = Events.run(st, p, {"kind": "sealed", "product": "sets:MRD|1st"}, rng)
	t.check("sealed limited by stock", r["players"] <= 3 and Inventory.count(st.inventory.sealed, "sets:MRD|1st") == 20 - r["players"] * 6)
	t.check("sealed revenue", st.cash - cash == r["players"] * 6 * int(p.boosters["sets:MRD"].get("msrp", 399)))
	# tables
	st.upgrades.append("tables")
	t.check("tables add seats", Events.seats(st) == 16)
	# nationals
	var before := st.market.trend.duplicate()
	var np := Events.nationals(st, p, rng)
	t.check("nationals spike", np.size() == 6 and np.all(func(k): return st.market.card_trend(k) > 1.2))
	# release window
	t.check("LOB week hype", Events.release_multiplier(p, "2002-03-10") > 1.0 and Events.release_multiplier(p, "2002-03-25") == 1.0)
	# sanctioned tournaments: gated by tables, reputation and once a month
	var sv := ShopState.new()
	sv.day = 34
	sv.reputation = 80.0
	t.check("sanctioned needs tables", Events.sanction_block(sv) != "")
	sv.upgrades.append("tables")
	sv.reputation = 40.0
	t.check("sanctioned needs reputation", Events.sanction_block(sv) != "")
	sv.reputation = 80.0
	t.check("sanctioned open", Events.sanction_block(sv) == "")
	Inventory.add(sv.inventory.sealed, "sets:LOB|unl", 20)
	var cash0 := sv.cash
	var sr := Events.run(sv, p, {"kind": "sanctioned"}, rng)
	t.check("sanctioned draws a crowd (%d)" % sr["players"], sr["players"] >= 8)
	t.check("sanctioned money", sv.cash == cash0 + sr["players"] * Events.SANCTION_FEE - Events.SANCTION_COST)
	t.check("sanctioned prizes", sr["prizes"] == sr["players"] / 2)
	t.check("one a month", Events.sanction_block(sv) != "")
	sv.day += 7
	t.check("open again next month", Events.sanction_block(sv) == "")
	# release nights: a set out this week, packs opened on the spot
	var rv := ShopState.new()
	var rel := str(p.boosters["sets:MRD"]["release_date"])
	while rv.date() < rel:
		rv.day += 1
	t.check("in MRD's release week (%s)" % rv.date(), rv.date() <= GameDate.add_days(rel, Events.RELEASE_WINDOW))
	t.check("no release night without packs", Events.release_product(rv, p) == "")
	Inventory.add(rv.inventory.sealed, "sets:MRD|1st", 24)
	Inventory.add(rv.inventory.sealed, "sets:LOB|unl", 24)
	t.check("release night picks the new set", Events.release_product(rv, p) == "sets:MRD|1st")
	rv.reputation = 70.0
	var rcash := rv.cash
	var rr := Events.run(rv, p, {"kind": "release", "product": "sets:MRD|1st"}, rng)
	t.check("release night sells packs (%d players)" % rr["players"], rr["players"] > 0
		and Inventory.count(rv.inventory.sealed, "sets:MRD|1st") == 24 - rr["players"] * Events.RELEASE_PACKS
		and rv.cash - rcash == rr["players"] * Events.RELEASE_PACKS * int(p.boosters["sets:MRD"].get("msrp", 399)))
	var chase := Events.set_chase(p, "sets:MRD", rv.date(), 3)
	t.check("chase cards from the set", chase.size() == 3)
	rv.day += 14
	t.check("release week over", Events.release_product(rv, p) == "")
