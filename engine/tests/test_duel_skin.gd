extends RefCounted
## Duel UI skin: loads a ui/ folder by manifest, ignores missing files, and
## DuelField draws without one. Uses generated images, never dump output.


func run(t) -> void:
	var dir := "user://test_duel_skin"
	DirAccess.make_dir_recursive_absolute(dir)
	var back := Image.create(24, 32, false, Image.FORMAT_RGBA8)
	back.fill(Color.RED)
	back.save_png(dir.path_join("card_back.png"))
	var digits := Image.create(40, 7, false, Image.FORMAT_RGBA8)
	digits.save_png(dir.path_join("digits.png"))
	var f := FileAccess.open(dir.path_join("ui.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify({"card_back": {"w": 24, "h": 32}, "digits": {"w": 40, "h": 7, "glyph_w": 4},
		"missing": {"w": 1, "h": 1}}))
	f.close()

	DuelSkin.reset()
	t.check("loads listed textures", DuelSkin.load_dir(dir) == 2)
	t.check("card back size", DuelSkin.tex("card_back").get_size() == Vector2(24, 32))
	t.check("glyph width from manifest", int(DuelSkin.meta("digits")["glyph_w"]) == 4)
	t.check("missing file skipped", not DuelSkin.has("missing"))
	t.check("unknown name is null", DuelSkin.tex("frame_trap") == null)
	DuelSkin.reset()
	t.check("empty folder loads nothing", DuelSkin.load_dir("user://no_such_dir") == 0)

	t.check("kind names", DuelField.kind_name({"kind": "trap"}) == "trap"
		and DuelField.kind_name({"kind": "monster", "monster_types": ["effect"]}) == "effect"
		and DuelField.kind_name({"kind": "monster"}) == "normal")
	for name in ["card_back.png", "digits.png", "ui.json"]:
		DirAccess.remove_absolute(dir.path_join(name))
	DirAccess.remove_absolute(dir)
	DuelSkin.reset()
