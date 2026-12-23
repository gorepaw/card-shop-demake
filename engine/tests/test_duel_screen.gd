extends RefCounted
## DuelScreen without a window: plays duels through its own handlers (field
## picks, menus, phase menu) and checks that card choices on the field
## highlight the right spots and get accepted. Needs the native extension,
## local packs and card scripts.

const DUELS := 3
const TURN_CAP := 24


func run(t) -> void:
	if not t.needs_local():
		return
	var ed := EngineData.new(t.catalog)
	if not ClassDB.class_exists("OcgDuel") or not ed.has_scripts():
		t.skipped += 1
		print("SKIP test_duel_screen (no native extension or card scripts)")
		return
	var picks := 0
	var pick_highlight_ok := true
	var retries := 0
	var finished := 0
	var untagged := 0       # card commands without a command icon
	var screen := DuelScreen.new()
	for i in DUELS:
		var rng := RandomNumberGenerator.new()
		rng.seed = 5150 + i
		var s := DuelSession.new()
		var decks := [DeckBuilder.build(t.catalog, "2005-03-01", "competitive", rng),
			DeckBuilder.build(t.catalog, "2005-03-01", "competitive", rng)]
		s.start(ed, t.catalog, decks, 31 + i, DuelSession.agent_for("competitive"))
		screen.begin(s)   # not in a tree: no pauses between events
		for guard in 3000:
			if screen._over or s.turn > TURN_CAP:
				finished += 1
				break
			if screen._busy or s.prompt.is_empty():
				screen._advance()
				continue
			if s.retried:
				retries += 1
			if not screen._pick.is_empty():
				picks += 1
				# every card of the prompt blinks on the field
				pick_highlight_ok = pick_highlight_ok and screen.field.selectable.size() == screen._pick["cards"].size()
				var cards: Array = screen._pick["cards"]
				var multi = screen._pick["multi"]
				var n := 1 if multi == null else clampi(int(multi["min"]), 1, cards.size())
				for k in n:
					screen._on_picked(cards[k])
				if multi != null:
					screen._on_start()
			elif not screen._ctx.is_empty():
				var multi = screen._ctx["multi"]
				if multi != null:
					for k in clampi(int(multi["min"]), 1, screen._ctx["items"].size()):
						screen._on_chosen(k)
					screen._on_chosen(screen._ctx["items"].size())   # OK
				else:
					screen._on_chosen(0)
			else:
				# idle or battle: act on the first card with a command, else move on
				var acted := false
				for loc in [{"controller": 0, "location": Ocg.LOCATION_HAND, "sequence": 0},
						{"controller": 0, "location": Ocg.LOCATION_MZONE, "sequence": 0}]:
					if not screen.prompts.commands_for(s.prompt, 0, int(loc["location"]), 0).is_empty() and rng.randf() < 0.5:
						screen.field.focus_loc(loc)
						screen._on_picked(loc)
						if not screen._ctx.is_empty():
							untagged += screen._ctx["items"].filter(func(it): return it.has("response") and str(it.get("icon", "")) == "").size()
							var g: Array = screen._graphics()
							if g.size() != screen._ctx["items"].size():
								untagged += 100
							screen._on_chosen(0)
							acted = true
						break
				if not acted:
					screen._on_phase_menu()
					screen._on_chosen(0)
	screen.free()
	print("  screen: %d field picks" % picks)
	t.check("duels finish", finished == DUELS)
	t.check("field picks highlight every choice", pick_highlight_ok)
	t.check("no rejected answers", retries == 0)
	t.check("card commands carry icons", untagged == 0)
	var yn := DuelPrompts._yes_no()
	t.check("yes/no use the prompt graphics", yn.all(func(it): return it.get("art_only", false)))
