extends RefCounted
## Ante: random cards from both decks, winner takes both.


func run(t) -> void:
	var p: Node = t.catalog
	if not t.needs_local():
		return
	var st := ShopState.new()
	st.day = 300
	var mine := Inventory.single_key("sets:LOB", "89631139", "ultra", "1st", "nm")
	Inventory.add(st.inventory.deck, mine, 1)
	t.check("your ante comes from your deck", Ante.pick_mine(st, t.rng) == mine)
	var deck := DeckBuilder.build(p, st.date(), "casual", t.rng)
	var theirs := Ante.pick_theirs(p, deck, st.date(), t.rng)
	var s := Inventory.parse_single(theirs)
	t.check("their ante is a card from their deck (%s)" % theirs, theirs != "" and int(s["card"]) in deck["main"])
	t.check("as a real printing", p.printings.has("%s|%s|%s" % [s["set"], s["card"], s["rarity"]]))
	t.check("draw: nothing moves", Ante.settle(st, mine, theirs, 2) == "" and Inventory.count(st.inventory.deck, mine) == 1)
	t.check("win: theirs goes in the case", Ante.settle(st, mine, theirs, 0) == "won" and Inventory.count(st.inventory.singles, theirs) == 1)
	t.check("loss: yours leaves the deck", Ante.settle(st, mine, theirs, 1) == "lost" and Inventory.count(st.inventory.deck, mine) == 0)
	t.check("empty deck: no ante", Ante.pick_mine(st, t.rng) == "")
