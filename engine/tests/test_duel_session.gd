extends RefCounted
## DuelSession + DuelPrompts: a bot answers your side using only what the UI
## offers (auto answers, card commands, the phase menu, prompt menus), so
## every option the player can pick must be accepted by the engine.
## Needs the native extension, local packs and card scripts.

const DUELS := 4
const TURN_CAP := 30


func run(t) -> void:
	# hidden information: the engine sends real codes, the UI must mask them
	var opp_hand := {"controller": 1, "location": Ocg.LOCATION_HAND, "sequence": 0, "code": 1}
	var opp_set := {"controller": 1, "location": Ocg.LOCATION_SZONE, "sequence": 0, "position": Ocg.POS_FACEDOWN_DEFENSE, "code": 1}
	var opp_up := {"controller": 1, "location": Ocg.LOCATION_MZONE, "sequence": 0, "position": Ocg.POS_FACEUP_ATTACK, "code": 1}
	var my_set := {"controller": 0, "location": Ocg.LOCATION_SZONE, "sequence": 0, "position": Ocg.POS_FACEDOWN_DEFENSE, "code": 1}
	t.check("rival's hand is hidden", DuelPrompts.is_hidden(opp_hand, 0))
	t.check("rival's set card is hidden", DuelPrompts.is_hidden(opp_set, 0))
	t.check("rival's face-up monster is known", not DuelPrompts.is_hidden(opp_up, 0))
	t.check("your own set card is known", not DuelPrompts.is_hidden(my_set, 0))
	if not t.needs_local():
		return
	var ed := EngineData.new(t.catalog)
	if not ClassDB.class_exists("OcgDuel") or not ed.has_scripts():
		t.skipped += 1
		print("SKIP test_duel_session (no native extension or card scripts)")
		return
	t.check("system strings loaded", ed.describe(500) != "")

	var hard_retries := 0       # retries on single-pick options: a UI bug
	var multi_retries := 0      # multi-select the engine judged invalid: allowed, re-asked
	var ended := 0
	var unknown_menus := {}
	var states_ok := true
	var events := 0
	var kinds := {}
	for i in DUELS:
		var rng := RandomNumberGenerator.new()
		rng.seed = 900 + i
		var decks := [DeckBuilder.build(t.catalog, "2005-06-01", "competitive", rng),
			DeckBuilder.build(t.catalog, "2005-06-01", "casual", rng)]
		var s := DuelSession.new()
		if not s.start(ed, t.catalog, decks, 77 + i):
			t.check("session starts", false)
			return
		var ui := DuelPrompts.new(s)
		var last_multi := false
		for guard in 5000:
			var r := s.step()
			events += s.take_events().size()
			if r == "end" or s.turn > TURN_CAP:
				ended += 1
				break
			if r != "prompt":
				continue
			if s.retried:
				if last_multi: multi_retries += 1
				else: hard_retries += 1
			var m := s.prompt
			kinds[m["name"]] = kinds.get(m["name"], 0) + 1
			var auto := ui.auto(m)
			if not auto.is_empty():
				last_multi = false
				s.answer(auto)
				continue
			var options := []
			var multi = null
			if int(m["type"]) in [Ocg.MSG_SELECT_IDLECMD, Ocg.MSG_SELECT_BATTLECMD]:
				var st := s.field_state()
				states_ok = states_ok and st["players"].size() == 2 and st["players"][0]["monsters"].size() == 5
				for row in [[0, Ocg.LOCATION_HAND, 6], [0, Ocg.LOCATION_MZONE, 5], [0, Ocg.LOCATION_SZONE, 5]]:
					for seq in row[2]:
						options += ui.commands_for(m, row[0], row[1], seq)
				var phase_items: Array = ui.phase_menu(m)["items"]
				# lean towards moving on so duels finish
				if phase_items.size() > 0 and (options.is_empty() or rng.randf() < 0.4):
					options = phase_items
			else:
				var menu := ui.menu(m)
				if menu["items"].is_empty():
					unknown_menus[m["name"]] = true
					s.answer(RandomAgent.new().respond(m, rng))
					continue
				options = menu["items"]
				multi = menu["multi"]
			if multi != null:
				var idx := range(options.size())
				RandomAgent._shuffle(idx, rng)
				var n := clampi(rng.randi_range(int(multi["min"]), int(multi["max"])), 1, options.size())
				last_multi = true
				s.answer(multi["build"].call(idx.slice(0, n)))
			else:
				last_multi = false
				s.answer(options[rng.randi_range(0, options.size() - 1)]["response"])
	print("  session: %d events, multi re-asks %d, prompts %s" % [events, multi_retries, kinds])
	t.check("single-pick options always accepted", hard_retries == 0)
	t.check("every prompt has a menu (%s)" % ", ".join(unknown_menus.keys()), unknown_menus.is_empty())
	t.check("duels finish", ended == DUELS)
	t.check("field state shape", states_ok)
	t.check("events reported", events > 0)
