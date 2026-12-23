class_name SimpleAgent
extends RandomAgent
## A rule-based duelist: summons its strongest monster (tributing its weakest),
## sets traps, attacks only when it wins the fight, picks the rival's best
## cards as targets and its own worst as costs, chains traps on the other
## duelist's turn. `blunder` is the chance to answer a prompt like
## RandomAgent instead, which sets the difficulty.
##
##   var ai := SimpleAgent.new(duel, engine_data, 1)
##   ai.blunder = 0.3

## Face-down monsters are guessed at this DEF.
const FACE_DOWN_GUESS := 1500
## Select hints where picking your own best cards is good (add to hand,
## special summon, set, place).
const GOOD_PICKS := [506, 509, 510, 527]
const HINT_ATTACK_TARGET := 549

var duel: Object
var ed: EngineData
var me := 1
var blunder := 0.0

var _hint := 0
var _turn_player := -1
var _used := {}                    # commands already tried this turn
var _attacker_atk := 0


func _init(p_duel: Object = null, p_ed: EngineData = null, player := 1) -> void:
	duel = p_duel
	ed = p_ed
	me = player


func observe(m: Dictionary) -> void:
	super.observe(m)
	match int(m.get("type", 0)):
		Ocg.MSG_NEW_TURN:
			_turn_player = int(m["player"])
			_used.clear()
		Ocg.MSG_HINT:
			if int(m["hint_type"]) == Ocg.HINT_SELECTMSG and int(m["player"]) == me:
				_hint = int(m["data"])


func respond(m: Dictionary, rng: RandomNumberGenerator) -> PackedByteArray:
	if duel == null or rng.randf() < blunder:
		return super.respond(m, rng)
	match int(m["type"]):
		Ocg.MSG_SELECT_IDLECMD:
			return _smart_idle(m, rng)
		Ocg.MSG_SELECT_BATTLECMD:
			return _smart_battle(m)
		Ocg.MSG_SELECT_CHAIN:
			var n: int = m["chains"].size()
			if n > 0 and (m["forced"] or rng.randf() < (0.75 if _turn_player != me else 0.3)):
				return OcgResponses.chain(0)
			return OcgResponses.no_chain()
		Ocg.MSG_SELECT_EFFECTYN:
			return OcgResponses.yes_no(rng.randf() < 0.9)
		Ocg.MSG_SELECT_CARD:
			return _smart_select(m)
		Ocg.MSG_SELECT_TRIBUTE:
			return _smart_tribute(m, rng)
		Ocg.MSG_SELECT_POSITION:
			return _smart_position(m)
	return super.respond(m, rng)


# ------------------------------------------------------------------ board

func _board() -> Dictionary:
	return OcgQuery.board(duel, me)


func _stat(code: int, key: String) -> int:
	return int(ed.cards.get(str(code), {}).get(key, 0)) if ed else 0


## The rival's strongest monster, as a number to beat.
func _opp_best(b: Dictionary) -> int:
	var best := 0
	for c in b["players"][1 - me]["monsters"]:
		if c != null:
			best = maxi(best, _defending_value(c))
	return best


## What an attacker must exceed to destroy this monster.
func _defending_value(c: Dictionary) -> int:
	var pos := int(c.get("position", 0))
	if c.get("hidden", false) or pos & Ocg.POS_FACEDOWN:
		return FACE_DOWN_GUESS
	return int(c.get("defense", 0)) if pos & Ocg.POS_DEFENSE else int(c.get("attack", 0))


func _my_monster(b: Dictionary, seq: int) -> Variant:
	var mons: Array = b["players"][me]["monsters"]
	return mons[seq] if seq < mons.size() else null


func _key(kind: String, c: Dictionary) -> String:
	return "%s:%d:%d:%d:%d" % [kind, int(c.get("code", 0)), int(c["location"]), int(c["sequence"]),
		int(c.get("description", 0))]


# ------------------------------------------------------------------ main phase

func _smart_idle(m: Dictionary, rng: RandomNumberGenerator) -> PackedByteArray:
	var b := _board()
	var opp_best := _opp_best(b)
	# 1. special summons and activations, each once per turn
	for i in m["spsummonable"].size():
		var c: Dictionary = m["spsummonable"][i]
		if not _used.has(_key("sp", c)):
			_used[_key("sp", c)] = true
			return OcgResponses.idle_cmd(Ocg.IDLE_SPSUMMON, i)
	for i in m["activatable"].size():
		var c: Dictionary = m["activatable"][i]
		if not _used.has(_key("act", c)):
			_used[_key("act", c)] = true
			if rng.randf() < 0.85:
				return OcgResponses.idle_cmd(Ocg.IDLE_ACTIVATE, i)
	# 2. the normal summon: the strongest monster worth its tributes
	var best_i := -1
	var best_score := -INF
	for i in m["summonable"].size():
		var code := int(m["summonable"][i]["code"])
		var atk := _stat(code, "attack")
		var score := float(atk - _tribute_cost(b, int(_stat(code, "level"))))
		if score > best_score:
			best_score = score
			best_i = i
	var weak := best_i >= 0 and _stat(int(m["summonable"][best_i]["code"]), "attack") < opp_best \
		and _stat(int(m["summonable"][best_i]["code"]), "level") <= 4
	if weak and not m["msetable"].is_empty():
		var def_i := 0
		for i in m["msetable"].size():
			if _stat(int(m["msetable"][i]["code"]), "defense") > _stat(int(m["msetable"][def_i]["code"]), "defense"):
				def_i = i
		return OcgResponses.idle_cmd(Ocg.IDLE_MSET, def_i)
	if best_i >= 0 and best_score > 0:
		return OcgResponses.idle_cmd(Ocg.IDLE_SUMMON, best_i)
	# 3. set traps and spells that can't be used yet
	for i in m["ssetable"].size():
		var c: Dictionary = m["ssetable"][i]
		if _stat(int(c["code"]), "type") & 0x4 and not _used.has(_key("set", c)):
			_used[_key("set", c)] = true
			return OcgResponses.idle_cmd(Ocg.IDLE_SSET, i)
	# 4. positions: attack when stronger than anything they have, else defend
	for i in m["repositionable"].size():
		var c: Dictionary = m["repositionable"][i]
		if _used.has(_key("pos", c)):
			continue
		var mon = _my_monster(b, int(c["sequence"]))
		if mon == null:
			continue
		var pos := int(mon.get("position", 0))
		var atk := int(mon.get("attack", 0))
		var wants_attack := atk > opp_best
		if (pos & Ocg.POS_DEFENSE != 0) == wants_attack:
			_used[_key("pos", c)] = true
			return OcgResponses.idle_cmd(Ocg.IDLE_REPOSITION, i)
	# 5. battle if any attack pays off, else end
	if m["can_battle"] and _any_good_attack(b):
		return OcgResponses.idle_cmd(Ocg.IDLE_TO_BATTLE)
	if m["can_end"]:
		return OcgResponses.idle_cmd(Ocg.IDLE_TO_END)
	return super.respond(m, rng)


## ATK lost by tributing the weakest monsters a level needs.
func _tribute_cost(b: Dictionary, level: int) -> int:
	var need := 0 if level <= 4 else (1 if level <= 6 else 2)
	if need == 0:
		return 0
	var atks := []
	for c in b["players"][me]["monsters"]:
		if c != null:
			atks.append(int(c.get("attack", 0)))
	atks.sort()
	var cost := 0
	for i in mini(need, atks.size()):
		cost += atks[i]
	return cost


func _any_good_attack(b: Dictionary) -> bool:
	for c in b["players"][me]["monsters"]:
		if c != null and int(c.get("position", 0)) & Ocg.POS_FACEUP_ATTACK and _beats_something(b, int(c.get("attack", 0))):
			return true
	return false


func _beats_something(b: Dictionary, atk: int) -> bool:
	var opp: Array = b["players"][1 - me]["monsters"]
	if opp.all(func(c): return c == null):
		return atk > 0
	return opp.any(func(c): return c != null and atk > _defending_value(c))


# ------------------------------------------------------------------ battle

func _smart_battle(m: Dictionary) -> PackedByteArray:
	var b := _board()
	var best := -1
	var best_atk := -1
	for i in m["attackable"].size():
		var c: Dictionary = m["attackable"][i]
		var mon = _my_monster(b, int(c["sequence"]))
		var atk := int(mon.get("attack", 0)) if mon != null else 0
		if atk > best_atk and _beats_something(b, atk):
			best_atk = atk
			best = i
	if best >= 0:
		_attacker_atk = best_atk
		return OcgResponses.battle_cmd(Ocg.BATTLE_ATTACK, best)
	if m["can_main2"]:
		return OcgResponses.battle_cmd(Ocg.BATTLE_TO_MAIN2)
	return OcgResponses.battle_cmd(Ocg.BATTLE_TO_END)


# ------------------------------------------------------------------ choices

## A card's worth for picking: monsters by ATK, others a flat amount.
func _value(c: Dictionary) -> int:
	var code := int(c.get("code", 0))
	if code == 0 or DuelPrompts.is_hidden(c, me):
		return 1200
	return _stat(code, "attack") if _stat(code, "type") & 0x1 else 1000


func _smart_select(m: Dictionary) -> PackedByteArray:
	var cards: Array = m["cards"]
	var n := cards.size()
	var lo := clampi(int(m["min"]), 0, n)
	var count := maxi(lo, mini(1, clampi(int(m["max"]), lo, n)))
	var idx := range(n)
	if _hint == HINT_ATTACK_TARGET:
		# the strongest target this attacker still destroys, else the weakest
		var b := _board()
		idx.sort_custom(func(a, c): return _target_score(b, cards[a]) > _target_score(b, cards[c]))
		return OcgResponses.select_cards(idx.slice(0, count))
	var good := _hint in GOOD_PICKS
	idx.sort_custom(func(a, c): return _pick_score(cards[a], good) > _pick_score(cards[c], good))
	return OcgResponses.select_cards(idx.slice(0, count))


func _target_score(b: Dictionary, c: Dictionary) -> float:
	var mon = b["players"][int(c["controller"])]["monsters"][int(c["sequence"])] \
		if int(c["location"]) == Ocg.LOCATION_MZONE and int(c["sequence"]) < 5 else null
	if mon == null:
		return 0.0
	var v := _defending_value(mon)
	return 10000.0 + v if _attacker_atk > v else -float(v)


## Higher is picked first: the rival's best cards, then your own worst
## (or your best, when the pick is good for you).
func _pick_score(c: Dictionary, good: bool) -> float:
	var v := float(_value(c))
	if int(c["controller"]) != me:
		return 100000.0 + v if not good else -v
	return 50000.0 + v if good else -v


func _smart_tribute(m: Dictionary, rng: RandomNumberGenerator) -> PackedByteArray:
	var cards: Array = m["cards"]
	var idx := range(cards.size())
	idx.sort_custom(func(a, c): return _value(cards[a]) < _value(cards[c]))
	var pick := []
	var total := 0
	for i in idx:
		if total >= int(m["min"]) or pick.size() >= int(m["max"]):
			break
		pick.append(i)
		total += int(cards[i]["release"])
	if total >= int(m["min"]):
		return OcgResponses.select_cards(pick)
	return super.respond(m, rng)


func _smart_position(m: Dictionary) -> PackedByteArray:
	var positions := int(m["positions"])
	var atk := _stat(int(m["code"]), "attack")
	var strong := atk >= 1600 or atk > _opp_best(_board())
	for pos in ([Ocg.POS_FACEUP_ATTACK, Ocg.POS_FACEDOWN_DEFENSE, Ocg.POS_FACEUP_DEFENSE] if strong
			else [Ocg.POS_FACEDOWN_DEFENSE, Ocg.POS_FACEUP_DEFENSE, Ocg.POS_FACEUP_ATTACK]):
		if positions & pos:
			return OcgResponses.position(pos)
	return OcgResponses.position(_random_bit(positions & 0xF, RandomNumberGenerator.new()))
