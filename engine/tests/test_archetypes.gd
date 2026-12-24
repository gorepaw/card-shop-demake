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
	for rid in Regulars.ids(st):
		var arch := Regulars.archetype(p, st, rid)
		t.check("%s plays a favourite (%s)" % [rid, arch], arch in Regulars.record(st, rid)["decks"])
	var comp: String = Regulars.ids(st)[0]
	st.regulars[comp]["tier"] = "competitive"
	var w := Regulars.wish(st, p, comp, t.rng)
	t.check("competitive wish fits their deck", w != "" and Archetypes.fits(Regulars.archetype(p, st, comp), p.cards[w]))
	# tournaments: strong archetypes win more, locals set the local meta
	var date := "2004-06-01"
	var counts := {}
	var field := Archetypes.viable(p, date).map(func(id): return {"archetype": id, "tier": "competitive"})
	for i in 200:
		var win := Archetypes.winner(p, date, field, t.rng)
		counts[win] = counts.get(win, 0) + 1
	var ranked := Archetypes.viable(p, date)
	ranked.sort_custom(func(a, b): return Archetypes.strength(p, a, date) > Archetypes.strength(p, b, date))
	t.check("strongest archetype wins most (%s)" % [counts], int(counts.get(ranked[0], 0)) >= int(counts.get(ranked[-1], 0)))
	var ev := ShopState.new()
	ev.day = 300
	ev.reputation = 80.0
	var r := Events.run(ev, p, {"kind": "locals", "fee": 0}, t.rng)
	t.check("locals crown a meta (%s)" % r.get("meta"), r["players"] == 0 or (r["meta"] != "" and ev.meta["local"] == r["meta"]))
	r = Events.run(ev, p, {"kind": "locals", "fee": 0, "player_first": true}, t.rng)
	t.check("no meta when you take first", r.get("meta", "") == "")
	t.check("meta saved", ShopState.from_dict(ev.to_dict()).meta == ev.meta)
	# singles shoppers lean toward the meta deck's cards
	ev.meta["local"] = "burn"
	var burn: String = Archetypes.best(p, "burn", ev.date(), 1)[0]
	var other := ""
	for k in Events.released_cards(p, ev.date()):
		if k.is_valid_int() and not Archetypes.fits("burn", p.cards[k]) \
				and absf(Market.playability(p.cards[k], 3) - Market.playability(p.cards[burn], 3)) < 0.3:
			other = k
			break
	ev.inventory.singles.clear()
	Inventory.add(ev.inventory.singles, Inventory.single_key("sets:LOB", burn, "common", "unl", "nm"), 1)
	Inventory.add(ev.inventory.singles, Inventory.single_key("sets:LOB", other, "common", "unl", "nm"), 1)
	ev.singles_markup = 0
	var meta_buys := 0
	var buys := 0
	for i in 300:
		var plan := Economy.decide_single(ev, p, t.rng)
		if plan["action"] == "buy":
			buys += 1
			meta_buys += 1 if Inventory.parse_single(plan["single"])["card"] == burn else 0
	t.check("meta cards in demand (%d/%d)" % [meta_buys, buys], buys > 0 and meta_buys > buys * 0.6)
