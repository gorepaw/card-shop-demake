extends RefCounted
## Accessories: always orderable, never opened, lower demand.


func run(t) -> void:
	var p: Node = t.catalog
	var early := Distributor.available(p, "2002-01-01")
	t.check("accessories orderable before any release", early.has("acc:sleeves") and early.has("acc:playmat"))
	t.check("listed after card products", Distributor.available(p, "2004-01-01")[-1].begins_with("acc:"))
	t.check("no editions", Distributor.edition_for(p.boosters["acc:binder"], "2002-03-10") == "unl")
	t.check("box cost", Distributor.box_cost(p.boosters["acc:sleeves"]) == 2000)
	var inv := Inventory.new()
	Inventory.add(inv.sealed, "acc:sleeves|unl", 3)
	t.check("can't open", inv.open_sealed("acc:sleeves|unl", p, t.rng).is_empty() and Inventory.count(inv.sealed, "acc:sleeves|unl") == 3)

	var st := ShopState.new()
	Inventory.add(st.inventory.sealed, "acc:playmat|unl", 4)
	st.stock_shelf(0, "acc:playmat|unl", 1999)
	var buys := 0
	for i in 400:
		if Economy.decide(st, p.boosters, t.rng)["action"] == "buy":
			buys += 1
	t.check("playmats sell rarely at MSRP (%d/400)" % buys, buys > 20 and buys < 120)
	var st2 := ShopState.new()
	Inventory.add(st2.inventory.sealed, "acc:sleeves|unl", 10)
	st2.stock_shelf(0, "acc:sleeves|unl", 399)
	var buys2 := 0
	for i in 400:
		if Economy.decide(st2, p.boosters, t.rng)["action"] == "buy":
			buys2 += 1
	t.check("sleeves outsell playmats", buys2 > buys)
