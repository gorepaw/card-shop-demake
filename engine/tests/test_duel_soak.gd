extends RefCounted
## RandomAgent plays both sides of a few Goat duels between DeckBuilder decks:
## every response must be accepted (no MSG_RETRY) and every message decoded
## cleanly. Needs the native extension, local packs and card scripts.

const DUELS := 4
const TURN_CAP := 40


func run(t) -> void:
	if not t.needs_local():
		return
	var ed := EngineData.new(t.catalog)
	if not ClassDB.class_exists("OcgDuel") or not ed.has_scripts():
		t.skipped += 1
		print("SKIP test_duel_soak (no native extension or card scripts)")
		return
	var agent := RandomAgent.new()
	var retries := 0
	var truncated := 0
	var finished := 0
	var board_ok := true
	var total_turns := 0
	for i in DUELS:
		var rng := RandomNumberGenerator.new()
		rng.seed = 4242 + i
		var duel: Object = ed.new_duel(rng.randi(), ClassDB.class_call_static("OcgDuel", "get_goat_flags"))
		for p in 2:
			var d := DeckBuilder.build(t.catalog, "2005-06-01", ["casual", "competitive"][p], rng)
			var main: Array = d["main"].map(func(c): return ed.duel_code(int(c)))
			RandomAgent._shuffle(main, rng)   # the core does not shuffle at start
			for code in main:
				duel.add_card(p, 0, code, p, Ocg.LOCATION_DECK, 0, Ocg.POS_FACEDOWN_DEFENSE)
		duel.start()
		var turns := 0
		var done := false
		var guard := 0
		while not done and guard < 20000:
			guard += 1
			duel.process()
			for m in OcgMessages.parse(duel.get_message()):
				agent.observe(m)
				if m.get("truncated", false):
					truncated += 1
				match int(m["type"]):
					Ocg.MSG_RETRY:
						retries += 1
						done = true
					Ocg.MSG_WIN:
						finished += 1
						done = true
					Ocg.MSG_NEW_TURN:
						turns += 1
						if turns > TURN_CAP:
							finished += 1
							done = true
						elif turns == 5:
							var b := OcgQuery.board(duel, 0)
							board_ok = board_ok and b["players"].size() == 2 and b["players"][0]["monsters"].size() == 5
				if not done and OcgMessages.is_prompt(m):
					duel.set_response(agent.respond(m, rng))
		total_turns += turns
	print("  soak: %d duels, %d turns" % [DUELS, total_turns])
	t.check("no retries in %d duels" % DUELS, retries == 0)
	t.check("no truncated messages", truncated == 0)
	t.check("every duel ends or reaches the turn cap", finished == DUELS)
	t.check("board snapshot shape", board_ok)
