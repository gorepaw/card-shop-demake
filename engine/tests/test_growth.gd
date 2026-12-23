extends RefCounted
## Staff, renovations, wages, stocker, save round-trip.


func run(t) -> void:
	var st := ShopState.new()
	st.cash = 50000
	t.check("sixth shelf locked", Growth.available(st).map(func(u): return u["id"]) == ["shelf_5", "sign", "tables"])
	t.check("buy shelf 5", Growth.buy(st, "shelf_5") and st.shelves.size() == 5 and st.cash == 10000)
	t.check("can't afford shelf 6", not Growth.buy(st, "shelf_6") and st.shelves.size() == 5)
	t.check("no double buy", not Growth.buy(st, "shelf_5"))
	st.cash = 100000
	t.check("buy sign", Growth.buy(st, "sign") and is_equal_approx(Growth.visitor_multiplier(st), 1.15))
	Growth.toggle_staff(st, "clerk"); Growth.toggle_staff(st, "stocker")
	t.check("wages", Growth.wages(st) == 3500)
	var before := st.cash
	var sum := st.close_day()
	t.check("close pays rent+wages", st.cash == before - 2500 - 3500 and sum["wages"] == 3500)
	Growth.toggle_staff(st, "stocker")
	t.check("fire", Array(st.staff) == ["clerk"])
	# stocker restock
	Inventory.add(st.inventory.sealed, "sets:LOB|1st", 20)
	st.stock_shelf(0, "sets:LOB|1st", 399)
	st.set_price(0, 450)
	st.take_from_shelf(0, 10)
	t.check("shelf low", st.shelves[0]["count"] == 2)
	var moved := Growth.restock(st)
	t.check("restocked keeps price", moved == 8 and st.shelves[0]["count"] == 10 and st.shelves[0]["price"] == 450)
	t.check("nothing left to restock", Growth.restock(st) == 0)
	# save round trip
	var d := st.to_dict()
	var st2 := ShopState.from_dict(JSON.parse_string(JSON.stringify(d)))
	t.check("roundtrip", st2.shelves.size() == 5 and Array(st2.staff) == ["clerk"] and "sign" in st2.upgrades)
	var old := d.duplicate(); old.erase("staff"); old.erase("upgrades")
	var st3 := ShopState.from_dict(old)
	t.check("old save loads", st3 != null and st3.staff.is_empty())
	var rng := RandomNumberGenerator.new(); rng.seed = 1
	var a := 0; var b := 0
	for i in 200:
		a += Economy.visitors_for_day(50.0, rng)
		b += Economy.visitors_for_day(50.0, rng, 1.15)
	t.check("sign helps", b > a)

	# cozy safety net
	var broke := ShopState.new()
	broke.cash = -500
	broke.close_day()
	t.check("cozy: no rent in the red", broke.cash == -500)
	t.check("cozy: credit when out of stock", broke.on_credit())
	broke.difficulty = "hard"
	t.check("hard: no credit", not broke.on_credit())
	broke.close_day()
	t.check("hard: rent always due", broke.cash == -3000)
	t.check("era boom", is_equal_approx(Economy.era_multiplier("2002-03-01"), 1.0) and is_equal_approx(Economy.era_multiplier("2005-01-01"), 1.5))
