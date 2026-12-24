class_name DuelSession
extends RefCounted
## One duel between you (player 0) and an agent (player 1): runs the rules
## engine, answers the agent's prompts, turns events into short lines for the
## UI and the board into DuelField's state dict. No UI here; see DuelScreen.
##
##   var s := DuelSession.new()
##   s.start(engine_data, Packs, [my_deck, rival_deck], seed)
##   while s.step() != "end":
##       if s.prompt: s.answer(<response for s.prompt>)

const HUMAN := 0

var duel: Object
var ed: EngineData
var catalog: Object
var ai: Object                      # respond(m, rng) -> PackedByteArray, observe(m)
var rng := RandomNumberGenerator.new()
var names: Array[String] = ["YOU", "RIVAL"]

var prompt: Dictionary = {}         # waiting for your answer; {} otherwise
var retried := false                # the engine rejected your last answer
var winner := -1                    # -1 ongoing, 0 you, 1 rival, 2 draw
var win_reason := 0
var turn := 0
var phase := "draw"
var active := 0
const HISTORY_KEEP := 80
var history: Array[String] = []     # the last lines shown, for bug reports
var events: Array[String] = []      # new lines since take_events()
var last_hint := 0                  # description of the latest "select ..." hint
var sounds: Array[String] = []     # sound names since take_sounds()
var marks: Array[Dictionary] = []   # locs summoned, activated or attacking since take_marks()

var _ai_prompt: Dictionary = {}
var _last_human: Dictionary = {}


## How often each tier's AI answers like RandomAgent instead of thinking.
const BLUNDER := {"kid": 1.0, "casual": 0.35, "collector": 0.25, "competitive": 0.1, "rival": 0.0}


## The opponent for a customer tier (see DeckBuilder tiers).
static func agent_for(tier: String) -> RandomAgent:
	var blunder: float = BLUNDER.get(tier, 0.35)
	if blunder >= 1.0:
		return RandomAgent.new()
	var a := SimpleAgent.new()
	a.blunder = blunder
	return a


## Decks are {"main": [passcode], "extra": [passcode]}; the opponent defaults
## to a casual SimpleAgent. False if the engine is unavailable.
func start(p_ed: EngineData, p_catalog: Object, decks: Array, seed: int, opponent: Object = null) -> bool:
	ed = p_ed
	catalog = p_catalog
	rng.seed = seed
	ai = opponent if opponent else agent_for("casual")
	ai.announce_pool = ed.announce_pool()
	if ClassDB.class_exists("OcgDuel"):
		duel = ed.new_duel(seed, ClassDB.class_call_static("OcgDuel", "get_goat_flags"))
	if duel == null:
		return false
	if ai is SimpleAgent:
		ai.duel = duel
		ai.ed = ed
		ai.me = 1
	for p in 2:
		var main: Array = decks[p].get("main", []).map(func(c): return ed.duel_code(int(c)))
		RandomAgent._shuffle(main, rng)   # the core doesn't shuffle at start
		for code in main:
			duel.add_card(p, 0, code, p, Ocg.LOCATION_DECK, 0, Ocg.POS_FACEDOWN_DEFENSE)
		for code in decks[p].get("extra", []):
			duel.add_card(p, 0, ed.duel_code(int(code)), p, Ocg.LOCATION_EXTRA, 0, Ocg.POS_FACEDOWN_DEFENSE)
	duel.start()
	return true


## Runs the engine until you must answer ("prompt"), the rival made a move the
## view may want to show ("ai"), or the duel is over ("end").
func step() -> String:
	if winner >= 0:
		return "end"
	if not prompt.is_empty():
		return "prompt"
	for guard in 200:
		duel.process()
		var acted := false
		for m in OcgMessages.parse(duel.get_message()):
			ai.observe(m)
			_note(m)
			if winner >= 0:
				return "end"
			var t := int(m["type"])
			if t == Ocg.MSG_RETRY:
				if not _ai_prompt.is_empty():
					# should not happen (the agent answers legally); try again
					duel.set_response(ai.respond(_ai_prompt, rng))
					acted = true
					continue
				retried = true
				prompt = _last_human
				return "prompt"
			if OcgMessages.is_prompt(m):
				if int(m["player"]) == HUMAN:
					prompt = m
					_last_human = m
					_ai_prompt = {}
					retried = false
					return "prompt"
				_ai_prompt = m
				duel.set_response(ai.respond(m, rng))
				acted = true
		if acted:
			return "ai"
	return "ai"


func answer(response: PackedByteArray) -> void:
	duel.set_response(response)
	prompt = {}


func take_marks() -> Array[Dictionary]:
	var out := marks.duplicate()
	marks.clear()
	return out


func take_events() -> Array[String]:
	var out := events.duplicate()
	events.clear()
	history.append_array(out)
	if history.size() > HISTORY_KEEP:
		history = history.slice(-HISTORY_KEEP)
	return out


func take_sounds() -> Array[String]:
	var out := sounds.duplicate()
	sounds.clear()
	return out


# ------------------------------------------------------------------ cards

## The catalog card for an engine code (Goat variants map back through their
## alias); a stub for tokens and cards the catalog lacks; {} for hidden (0).
func catalog_card(code: int) -> Dictionary:
	if code == 0:
		return {}
	var c: Dictionary = catalog.cards.get(str(code), {})
	if not c.is_empty():
		return c
	var e: Dictionary = ed.cards.get(str(code), {})
	var alias := int(e.get("alias", 0))
	if alias != 0:
		c = catalog.cards.get(str(alias), {})
		if not c.is_empty():
			return c
	if e.is_empty():
		return {"name": "Card %d" % code, "kind": "monster"}
	var t := int(e.get("type", 0))
	var kind := "monster" if t & 0x1 else ("spell" if t & 0x2 else "trap")
	return {"name": "Token" if t & 0x4000 else "Card %d" % code, "kind": kind, "monster_types": ["normal"],
		"atk": int(e.get("attack", 0)), "def": int(e.get("defense", 0)), "level": int(e.get("level", 0))}


func card_name(code: int) -> String:
	return str(catalog_card(code).get("name", "a card")) if code != 0 else "a card"


# ------------------------------------------------------------------ view

## DuelField state, as you see it (the rival's hidden cards are face-down).
func field_state() -> Dictionary:
	var b := OcgQuery.board(duel, HUMAN)
	var players := []
	for p in 2:
		var pb: Dictionary = b["players"][p]
		players.append({
			"name": names[p], "lp": int(pb["lp"]),
			"hand": pb["hand"].map(func(c): return _face(c)),
			"deck": int(pb["deck"]), "extra": int(pb["extra_count"]),
			"grave": pb["grave"].map(func(c): return _face(c)),
			"banished": pb["banished"].map(func(c): return _face(c)),
			"monsters": pb["monsters"].map(func(c): return _slot(c)),
			"spells": pb["spells"].map(func(c): return _slot(c)),
			"field": _slot(pb["field"]),
		})
	var chain := []
	for link in b.get("chain", []):
		chain.append(card_name(int(link.get("code", 0))))
	return {"turn": maxi(turn, 1), "phase": phase, "active": active, "players": players, "chain": chain}


## A card as the view draws it: the catalog card with live ATK/DEF.
func _face(c) -> Dictionary:
	if c == null or c.get("hidden", false):
		return {}
	var card := catalog_card(int(c.get("code", 0))).duplicate()
	if c.has("attack") and card.get("kind") == "monster":
		card["atk"] = int(c["attack"])
		card["def"] = int(c["defense"])
	return card


func _slot(c) -> Variant:
	if c == null:
		return null
	var pos := int(c.get("position", Ocg.POS_FACEUP_ATTACK))
	return {"card": _face(c), "face_up": pos & Ocg.POS_FACEUP != 0 and not c.get("hidden", false),
		"defense": pos & Ocg.POS_DEFENSE != 0}


# ------------------------------------------------------------------ events

const PHASE_NAMES := {Ocg.PHASE_DRAW: "draw", Ocg.PHASE_STANDBY: "standby", Ocg.PHASE_MAIN1: "main1",
	Ocg.PHASE_MAIN2: "main2", Ocg.PHASE_END: "end"}


func _who(p: int) -> String:
	return "You" if p == HUMAN else names[1].capitalize()


## A loc tagged with what happened there: "use", "attack" or "target".
static func _mark(loc: Dictionary, kind: String) -> Dictionary:
	var out := loc.duplicate()
	out["mark"] = kind
	return out


func _note(m: Dictionary) -> void:
	match int(m["type"]):
		Ocg.MSG_HINT:
			if int(m["hint_type"]) == Ocg.HINT_SELECTMSG and int(m["player"]) == HUMAN:
				last_hint = int(m["data"])
		Ocg.MSG_NEW_TURN:
			turn += 1
			active = int(m["player"])
			events.append("Turn %d: %s" % [turn, "your turn" if active == HUMAN else _who(active)])
		Ocg.MSG_NEW_PHASE:
			var ph := int(m["phase"])
			phase = PHASE_NAMES.get(ph, "battle" if ph & 0xF8 else phase)
		Ocg.MSG_WIN:
			winner = int(m["player"])
			win_reason = int(m.get("reason", 0))
		Ocg.MSG_SUMMONING, Ocg.MSG_SPSUMMONING, Ocg.MSG_FLIPSUMMONING:
			var how: String = {Ocg.MSG_SUMMONING: "summons", Ocg.MSG_SPSUMMONING: "special summons",
				Ocg.MSG_FLIPSUMMONING: "flip summons"}[int(m["type"])]
			events.append("%s %s %s." % [_who(int(m["card"]["controller"])), how, card_name(int(m["code"]))])
			marks.append(_mark(m["card"], "use"))
			sounds.append("sfx_summon")
		Ocg.MSG_SET:
			events.append("%s sets a card." % _who(int(m["card"]["controller"])))
			sounds.append("sfx_card_flip")
		Ocg.MSG_CHAINING:
			events.append("%s activates %s." % [_who(int(m["card"]["controller"])), card_name(int(m["code"]))])
			marks.append(_mark(m["card"], "use"))
			sounds.append("sfx_activate")
		Ocg.MSG_ATTACK:
			var a: Dictionary = m["attacker"]
			var who := _who(int(a["controller"]))
			marks.append(_mark(a, "attack"))
			sounds.append("sfx_attack")
			if m.get("target") != null:
				marks.append(_mark(m["target"], "target"))
			if m.get("target") == null:
				events.append("%s attacks directly." % who)
			else:
				events.append("%s attacks." % who)
		Ocg.MSG_DAMAGE:
			sounds.append("sfx_damage")
			events.append("%s %d damage." % ["You take" if int(m["player"]) == HUMAN else _who(int(m["player"])) + " takes",
				int(m["amount"])])
		Ocg.MSG_RECOVER:
			sounds.append("sfx_recover")
			events.append("%s %d LP." % ["You gain" if int(m["player"]) == HUMAN else _who(int(m["player"])) + " gains",
				int(m["amount"])])
