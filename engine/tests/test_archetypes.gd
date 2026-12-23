extends RefCounted
## Deck archetypes: viability by date, archetype decks are legal and lean on
## matching cards, regulars play one of their favourites.


func run(t) -> void:
	var p: Node = t.catalog
	if not t.needs_local():
		return
	var early := Archetypes.viable(p, "2002-04-01")
	var late := Archetypes.viable(p, "2005-12-01")
	t.check("some archetypes viable at launch (%s)" % [early], early.size() >= 3)
	t.check("more viable later (%d -> %d)" % [early.size(), late.size()], late.size() > early.size())
	t.check("viability only grows", early.all(func(id): return id in late))
	for id in late:
		for tier in ["kid", "competitive"]:
			var d := DeckBuilder.build(p, "2005-12-01", tier, t.rng, id)
			var main: Array = d["main"]
			var bucket := {}
			for code in main:
				Inventory.add(bucket, Inventory.single_key("sets:LOB", str(code), "common", "unl", "nm"), 1)
			var st := DeckRules.check(p, bucket, "2005-12-01")
			t.check("%s %s: 40 legal cards (%s)" % [id, tier, st["problems"]], main.size() == 40 and st["ok"])
			var fit := main.filter(func(c): return Archetypes.fits(id, p.cards[str(c)])).size()
			t.check("%s %s: leans on the archetype (%d fit)" % [id, tier, fit], fit >= 12)
	var st := ShopState.new()
	st.day = 300
	for rid in Regulars.ids():
		var arch := Regulars.archetype(p, st, rid)
		t.check("%s plays a favourite (%s)" % [rid, arch], arch in Regulars.CAST[rid]["decks"])
	var w := Regulars.wish(st, p, "theo", t.rng)
	t.check("competitive wish fits their deck", w != "" and Archetypes.fits(Regulars.archetype(p, st, "theo"), p.cards[w]))
