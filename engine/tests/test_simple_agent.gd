extends RefCounted
## SimpleAgent beats RandomAgent most of the time with the same decks, and
## never gives an answer the engine rejects. Needs the native extension,
## local packs and card scripts.

const DUELS := 20
const TURN_CAP := 40


func run(t) -> void:
	if not t.needs_local():
		return
	var ed := EngineData.new(t.catalog)
	if not ClassDB.class_exists("OcgDuel") or not ed.has_scripts():
		t.skipped += 1
		print("SKIP test_simple_agent (no native extension or card scripts)")
		return
	var smart_wins := 0
	var retries := 0
	for i in DUELS:
		var rng := RandomNumberGenerator.new()
		rng.seed = 3100 + i
		var smart_seat := i % 2
		var duel: Object = ed.new_duel(rng.randi(), ClassDB.class_call_static("OcgDuel", "get_goat_flags"))
		# both duelists get decks of the same style
		for p in 2:
			var d := DeckBuilder.build(t.catalog, "2004-09-01", "casual", rng)
			var main: Array = d["main"].map(func(c): return ed.duel_code(int(c)))
			RandomAgent._shuffle(main, rng)
			for code in main:
				duel.add_card(p, 0, code, p, Ocg.LOCATION_DECK, 0, Ocg.POS_FACEDOWN_DEFENSE)
		var agents := [RandomAgent.new(), RandomAgent.new()]
		agents[smart_seat] = SimpleAgent.new(duel, ed, smart_seat)
		for a in agents:
			a.announce_pool = ed.announce_pool()
		duel.start()
		var turns := 0
		var done := false
		var guard := 0
		while not done and guard < 20000:
			guard += 1
			duel.process()
			for m in OcgMessages.parse(duel.get_message()):
				for a in agents:
					a.observe(m)
				match int(m["type"]):
					Ocg.MSG_RETRY:
						retries += 1
						done = true
					Ocg.MSG_WIN:
						if int(m["player"]) == smart_seat:
							smart_wins += 1
						done = true
					Ocg.MSG_NEW_TURN:
						turns += 1
						done = done or turns > TURN_CAP
				if not done and OcgMessages.is_prompt(m):
					duel.set_response(agents[int(m["player"])].respond(m, rng))
	print("  simple agent won %d/%d" % [smart_wins, DUELS])
	t.check("no retries", retries == 0)
	t.check("simple agent wins most duels (%d/%d)" % [smart_wins, DUELS], smart_wins >= 13)
