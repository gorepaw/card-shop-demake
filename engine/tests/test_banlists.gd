extends RefCounted
## Banlists come from the curated snapshot in packs/sets (no ROM needed).


func run(t) -> void:
	var p: Node = t.catalog
	t.check("nothing restricted before 2003", Banlists.current(p, "2002-12-31").is_empty())
	var l := Banlists.current(p, "2004-06-01")
	t.check("the March 2004 list is in force mid-2004", str(l.get("id", "")) == "tcg-2004-03-01")
	t.check("only snapshot lists load", p.banlists.all(func(b): return str(b["id"]).begins_with("tcg-")))
	t.check("lists grow stricter", Banlists.current(p, "2006-10-01")["limits"].size() > l["limits"].size())
	t.check("some cards forbidden by 2005", Banlists.current(p, "2005-06-01")["limits"].values().has(0))
