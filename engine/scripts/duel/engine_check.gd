class_name EngineCheck
extends RefCounted
## A quick bot-vs-bot duel straight from engine data, no ROM needed: proves
## the rules engine, card scripts and protocol work on a platform (web,
## Android). Dev hook: --engine-check (prints the result).

const TURN_CAP := 20


## {"ok", "turns", "winner", "retries", "error"}
static func run(ed: EngineData, seed: int) -> Dictionary:
	var res := {"ok": false, "turns": 0, "winner": -1, "retries": 0, "error": ""}
	if not ClassDB.class_exists("OcgDuel"):
		res["error"] = "no OcgDuel class"
		return res
	if not ed.has_scripts() or ed.cards.is_empty():
		res["error"] = "no card scripts or engine data"
		return res
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var pool := []
	for k in ed.cards:
		var t := int(ed.cards[k].get("type", 0))
		var bad := Ocg.TYPE_FUSION | Ocg.TYPE_RITUAL | 0x4000   # extra deck, rituals, tokens
		if t & bad == 0 and (t & (Ocg.TYPE_SPELL | Ocg.TYPE_TRAP) != 0 or int(ed.cards[k].get("level", 0)) <= 4):
			pool.append(int(k))
	var duel: Object = ed.new_duel(rng.randi(), ClassDB.class_call_static("OcgDuel", "get_goat_flags"))
	if duel == null:
		res["error"] = "duel create failed"
		return res
	for p in 2:
		for i in 40:
			duel.add_card(p, 0, pool[rng.randi_range(0, pool.size() - 1)], p, Ocg.LOCATION_DECK, 0, Ocg.POS_FACEDOWN_DEFENSE)
	duel.start()
	var agent := RandomAgent.new()
	agent.announce_pool = ed.announce_pool()
	for guard in 20000:
		duel.process()
		for m in OcgMessages.parse(duel.get_message()):
			agent.observe(m)
			match int(m["type"]):
				Ocg.MSG_RETRY:
					res["retries"] += 1
					res["error"] = "an answer was rejected"
					return res
				Ocg.MSG_WIN:
					res["winner"] = int(m.get("player", -1))
					res["ok"] = true
					return res
				Ocg.MSG_NEW_TURN:
					res["turns"] += 1
					if res["turns"] > TURN_CAP:
						res["ok"] = true
						return res
			if OcgMessages.is_prompt(m):
				duel.set_response(agent.respond(m, rng))
	res["error"] = "no progress"
	return res
