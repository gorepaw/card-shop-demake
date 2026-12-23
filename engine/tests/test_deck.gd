extends RefCounted
## Deck legality: sizes, copies across printings, banlist by date.


func run(t) -> void:
	var p: Node = t.catalog
	if not t.needs_local():
		return
	var d := "2004-06-01"
	var lst := Banlists.current(p, d)
	var limited := ""; var forbidden := ""
	for k in lst["limits"]:
		if lst["limits"][k] == 1 and limited == "" and p.cards.has(k): limited = k
		if lst["limits"][k] == 0 and forbidden == "" and p.cards.has(k): forbidden = k
	var fusion := ""; var mains := []
	for k in p.cards:
		var c: Dictionary = p.cards[k]
		if DeckRules.is_extra(c):
			if fusion == "": fusion = k
		elif Banlists.limit(p, k, d) == 3 and mains.size() < 20:
			mains.append(k)
	var deck := {}
	for k in mains:
		Inventory.add(deck, Inventory.single_key("sets:LOB", k, "common", "unl", "nm"), 2)
	var st := DeckRules.check(p, deck, d)
	t.check("40 main ok", st["ok"] and st["main"] == 40 and st["extra"] == 0)
	Inventory.add(deck, Inventory.single_key("sets:LOB", fusion, "common", "unl", "nm"), 2)
	st = DeckRules.check(p, deck, d)
	t.check("fusion counted as extra", st["ok"] and st["main"] == 40 and st["extra"] == 2)
	# copies across printings
	Inventory.add(deck, Inventory.single_key("sets:MRD", mains[0], "rare", "1st", "lp"), 2)
	st = DeckRules.check(p, deck, d)
	t.check("4 copies across printings flagged", st["problems"].size() == 1 and st["problems"][0].begins_with(mains[0] + "|4|3"))
	Inventory.take(deck, Inventory.single_key("sets:MRD", mains[0], "rare", "1st", "lp"), 2)
	Inventory.add(deck, Inventory.single_key("sets:LOB", limited, "rare", "unl", "nm"), 2)
	st = DeckRules.check(p, deck, d)
	t.check("limited x2 flagged in 2004", not st["ok"] and st["problems"].size() == 1)
	st = DeckRules.check(p, deck, "2002-06-01")
	t.check("same deck legal before lists", st["ok"])
	Inventory.take(deck, Inventory.single_key("sets:LOB", limited, "rare", "unl", "nm"), 2)
	Inventory.add(deck, Inventory.single_key("sets:LOB", forbidden, "rare", "unl", "nm"), 1)
	st = DeckRules.check(p, deck, d)
	t.check("forbidden flagged", st["problems"].size() == 1 and st["problems"][0].ends_with("|0"))
	Inventory.take(deck, Inventory.single_key("sets:LOB", forbidden, "rare", "unl", "nm"), 1)
	Inventory.take(deck, Inventory.single_key("sets:LOB", mains[1], "common", "unl", "nm"), 1)
	t.check("39 main not ok", not DeckRules.check(p, deck, d)["ok"])
	var keys := DeckRules.sorted_keys(p, deck)
	t.check("fusion sorted last", Inventory.parse_single(keys[-1])["card"] == fusion)
