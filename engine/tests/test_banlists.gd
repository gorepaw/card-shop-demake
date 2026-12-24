extends RefCounted
## The curated snapshot in packs/sets: banlists (no ROM needed) and
## structure deck contents.


func run(t) -> void:
	var p: Node = t.catalog
	t.check("nothing restricted before 2003", Banlists.current(p, "2002-12-31").is_empty())
	var l := Banlists.current(p, "2004-06-01")
	t.check("the March 2004 list is in force mid-2004", str(l.get("id", "")) == "tcg-2004-03-01")
	t.check("only snapshot lists load", p.banlists.all(func(b): return str(b["id"]).begins_with("tcg-")))
	t.check("lists grow stricter", Banlists.current(p, "2006-10-01")["limits"].size() > l["limits"].size())
	t.check("some cards forbidden by 2005", Banlists.current(p, "2005-06-01")["limits"].values().has(0))
	# structure decks open as their real 40-card lists (copy counts from the snapshot)
	if t.needs_local():
		for uid in ["sets:SD1", "sets:SD5"]:
			if p.boosters.has(uid):
				var deck: Array = p.open_booster(uid)
				var n := deck.size() + int(p.boosters[uid].get("missing_cards", 0))
				t.check("%s opens 40 cards (%d)" % [uid, deck.size()], n >= 40 and deck.size() <= 40)
