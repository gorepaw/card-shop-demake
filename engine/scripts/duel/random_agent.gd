class_name RandomAgent
extends RefCounted
## Answers any prompt (OcgMessages dict) with a random LEGAL response. Meant
## for soak tests and as a placeholder opponent. It leans towards progress:
## the longer a duelist idles in one phase, the likelier it moves on.
##
##   var agent := RandomAgent.new()
##   agent.announce_pool = [...]        # engine card dicts, for announce_card
##   for m in OcgMessages.parse(duel.get_message()):
##       agent.observe(m)
##       if OcgMessages.is_prompt(m):
##           duel.set_response(agent.respond(m, rng))

## Engine card data ({code, alias, type, race, attribute, setcodes}) to pick
## from when asked to name a card. Empty: announce_card answers 0 (the core
## retries).
var announce_pool: Array[Dictionary] = []
## Chance to activate an optional effect when asked to chain.
var chain_chance := 0.35

var _idle_steps := 0


## Feed every message: resets the idle counter on a new phase or turn.
func observe(m: Dictionary) -> void:
	var t := int(m.get("type", 0))
	if t == Ocg.MSG_NEW_PHASE or t == Ocg.MSG_NEW_TURN:
		_idle_steps = 0


func respond(m: Dictionary, rng: RandomNumberGenerator) -> PackedByteArray:
	match int(m["type"]):
		Ocg.MSG_SELECT_IDLECMD:
			return _idle(m, rng)
		Ocg.MSG_SELECT_BATTLECMD:
			return _battle(m, rng)
		Ocg.MSG_SELECT_EFFECTYN, Ocg.MSG_SELECT_YESNO:
			return OcgResponses.yes_no(rng.randf() < 0.6)
		Ocg.MSG_SELECT_OPTION:
			return OcgResponses.option(rng.randi_range(0, maxi(0, m["options"].size() - 1)))
		Ocg.MSG_SELECT_CARD:
			return _select_card(m, rng)
		Ocg.MSG_SELECT_UNSELECT_CARD:
			return _unselect(m, rng)
		Ocg.MSG_SELECT_CHAIN:
			var n: int = m["chains"].size()
			if n > 0 and (m["forced"] or rng.randf() < chain_chance):
				return OcgResponses.chain(rng.randi_range(0, n - 1))
			return OcgResponses.no_chain()
		Ocg.MSG_SELECT_PLACE, Ocg.MSG_SELECT_DISFIELD:
			var zs := OcgResponses.zones(m)
			_shuffle(zs, rng)
			return OcgResponses.place(zs.slice(0, int(m["count"])))
		Ocg.MSG_SELECT_POSITION:
			return OcgResponses.position(_random_bit(int(m["positions"]) & 0xf, rng))
		Ocg.MSG_SELECT_TRIBUTE:
			return _tribute(m, rng)
		Ocg.MSG_SELECT_COUNTER:
			return _counters(m, rng)
		Ocg.MSG_SELECT_SUM:
			return _sum(m, rng)
		Ocg.MSG_SORT_CARD, Ocg.MSG_SORT_CHAIN:
			if rng.randf() < 0.5:
				return OcgResponses.sort_default()
			var order := range(m["cards"].size())
			_shuffle(order, rng)
			return OcgResponses.sort(order)
		Ocg.MSG_ANNOUNCE_RACE:
			return OcgResponses.announce_race(_random_bits(int(m["available"]), int(m["count"]), 64, rng))
		Ocg.MSG_ANNOUNCE_ATTRIB:
			return OcgResponses.announce_attrib(_random_bits(int(m["available"]), int(m["count"]), 32, rng))
		Ocg.MSG_ANNOUNCE_CARD:
			var ok: Array[int] = []
			for c in announce_pool:
				if OcgMessages.is_declarable(c, m["opcodes"]):
					ok.append(int(c["code"]))
			return OcgResponses.announce_card(ok[rng.randi_range(0, ok.size() - 1)] if not ok.is_empty() else 0)
		Ocg.MSG_ANNOUNCE_NUMBER:
			return OcgResponses.announce_number(rng.randi_range(0, maxi(0, m["options"].size() - 1)))
		Ocg.MSG_ROCK_PAPER_SCISSORS:
			return OcgResponses.rock_paper_scissors(rng.randi_range(1, 3))
	push_error("RandomAgent: not a prompt: %s" % m.get("name", ""))
	return PackedByteArray()


# ------------------------------------------------------------------ prompts

func _idle(m: Dictionary, rng: RandomNumberGenerator) -> PackedByteArray:
	_idle_steps += 1
	var choices: Array = []   # [weight, kind, index]
	var lists := [["summonable", Ocg.IDLE_SUMMON, 3.0], ["spsummonable", Ocg.IDLE_SPSUMMON, 3.0],
		["repositionable", Ocg.IDLE_REPOSITION, 0.5], ["msetable", Ocg.IDLE_MSET, 1.0],
		["ssetable", Ocg.IDLE_SSET, 1.0], ["activatable", Ocg.IDLE_ACTIVATE, 1.5]]
	for l in lists:
		var entries: Array = m[l[0]]
		for i in entries.size():
			choices.append([l[2] / entries.size() * minf(entries.size(), 3.0), l[1], i])
	var move_on := 0.5 + 0.5 * _idle_steps
	if m["can_battle"]:
		choices.append([move_on, Ocg.IDLE_TO_BATTLE, 0])
	if m["can_end"]:
		choices.append([move_on * (0.5 if m["can_battle"] else 1.0), Ocg.IDLE_TO_END, 0])
	if m["can_shuffle"]:
		choices.append([0.05, Ocg.IDLE_SHUFFLE, 0])
	var c: Array = _weighted(choices, rng)
	return OcgResponses.idle_cmd(c[1], c[2])


func _battle(m: Dictionary, rng: RandomNumberGenerator) -> PackedByteArray:
	_idle_steps += 1
	var choices: Array = []
	for i in m["attackable"].size():
		choices.append([3.0, Ocg.BATTLE_ATTACK, i])
	for i in m["activatable"].size():
		choices.append([0.5, Ocg.BATTLE_ACTIVATE, i])
	var move_on := 0.3 + 0.5 * _idle_steps
	if m["can_main2"]:
		choices.append([move_on, Ocg.BATTLE_TO_MAIN2, 0])
	if m["can_end"]:
		choices.append([move_on, Ocg.BATTLE_TO_END, 0])
	if choices.is_empty():   # the core always offers something; be defensive
		return OcgResponses.battle_cmd(Ocg.BATTLE_TO_END)
	var c: Array = _weighted(choices, rng)
	return OcgResponses.battle_cmd(c[1], c[2])


func _select_card(m: Dictionary, rng: RandomNumberGenerator) -> PackedByteArray:
	var n: int = m["cards"].size()
	if m["cancelable"] and (n == 0 or rng.randf() < 0.05):
		return OcgResponses.cancel()
	var lo := clampi(int(m["min"]), 0, n)
	var hi := clampi(int(m["max"]), lo, n)
	var count := rng.randi_range(maxi(lo, mini(1, hi)), hi)
	var idx := range(n)
	_shuffle(idx, rng)
	return OcgResponses.select_cards(idx.slice(0, count))


func _unselect(m: Dictionary, rng: RandomNumberGenerator) -> PackedByteArray:
	var ns: int = m["selectable"].size()
	var nu: int = m["unselectable"].size()
	if m["finishable"] and (ns == 0 or rng.randf() < 0.4):
		return OcgResponses.unselect_finish()
	if ns > 0 and (nu == 0 or rng.randf() < 0.9):
		return OcgResponses.unselect_card(rng.randi_range(0, ns - 1))
	if nu > 0:
		return OcgResponses.unselect_card(ns + rng.randi_range(0, nu - 1))
	return OcgResponses.unselect_finish()


func _tribute(m: Dictionary, rng: RandomNumberGenerator) -> PackedByteArray:
	var cards: Array = m["cards"]
	var need := int(m["min"])
	var cap := int(m["max"])
	var idx := range(cards.size())
	for attempt in 24:
		if attempt == 23:   # last try: biggest tributes first
			idx.sort_custom(func(a, b): return int(cards[a]["release"]) > int(cards[b]["release"]))
		else:
			_shuffle(idx, rng)
		var pick := []
		var total := 0
		for i in idx:
			if total >= need or pick.size() >= cap:
				break
			pick.append(i)
			total += int(cards[i]["release"])
		if total >= need and pick.size() <= cap:
			return OcgResponses.select_cards(pick)
	if m["cancelable"]:
		return OcgResponses.cancel()
	return OcgResponses.select_cards(idx.slice(0, cap))


func _counters(m: Dictionary, rng: RandomNumberGenerator) -> PackedByteArray:
	var cards: Array = m["cards"]
	var amounts := []
	amounts.resize(cards.size())
	amounts.fill(0)
	for k in int(m["count"]):
		var open := []
		for i in cards.size():
			if amounts[i] < int(cards[i]["counters"]):
				open.append(i)
		if open.is_empty():
			break
		amounts[open[rng.randi_range(0, open.size() - 1)]] += 1
	return OcgResponses.counters(amounts)


func _sum(m: Dictionary, rng: RandomNumberGenerator) -> PackedByteArray:
	var cards: Array = m["cards"]
	var acc := int(m["acc"])
	var idx := range(cards.size())
	_shuffle(idx, rng)
	if m["at_least"]:
		# Add cards until their larger values reach acc, then drop the
		# smallest picks while they are superfluous (the core wants
		# sum of smaller values - smallest card < acc).
		var must: Array = m["must"]
		for attempt in 32:
			if attempt > 0:
				_shuffle(idx, rng)
			var mx := 0
			for c in must:
				mx += _sum_hi(int(c["param"]))
			var pick := []
			for i in idx:
				if mx >= acc:
					break
				pick.append(i)
				mx += _sum_hi(int(cards[i]["param"]))
			pick.sort_custom(func(a, b): return _sum_lo(int(cards[a]["param"])) < _sum_lo(int(cards[b]["param"])))
			while not pick.is_empty() and not _sum_at_least_ok(must, cards, pick, acc) \
					and _sum_at_least_ok(must, cards, pick.slice(1), acc, true):
				pick.pop_front()
			if _sum_at_least_ok(must, cards, pick, acc):
				return OcgResponses.select_cards(pick)
		return OcgResponses.select_cards([])
	# Exact: randomized depth-first search over subsets, tracking the sums
	# reachable with each card's one or two values.
	var start := {0: true}
	for c in m["must"]:
		start = _sum_step(start, int(c["param"]), acc)
	var budget := [20000]
	var found: Variant = _sum_dfs(cards, idx, 0, [], start, acc, int(m["min"]), int(m["max"]), budget)
	return OcgResponses.select_cards(found if found != null else [])


func _sum_dfs(cards: Array, idx: Array, i: int, pick: Array, sums: Dictionary, acc: int, lo: int, hi: int,
		budget: Array) -> Variant:
	budget[0] -= 1
	if sums.is_empty() or budget[0] < 0:
		return null
	if pick.size() >= lo and pick.size() <= hi and acc > 0 and sums.has(acc):
		return pick.duplicate()
	if i >= idx.size() or pick.size() >= hi:
		return null
	var with := _sum_step(sums, int(cards[idx[i]]["param"]), acc)
	pick.append(idx[i])
	var r: Variant = _sum_dfs(cards, idx, i + 1, pick, with, acc, lo, hi, budget)
	pick.pop_back()
	if r != null:
		return r
	return _sum_dfs(cards, idx, i + 1, pick, sums, acc, lo, hi, budget)


## Sums reachable after adding a card, dropping those past acc.
static func _sum_step(sums: Dictionary, param: int, acc: int) -> Dictionary:
	var out := {}
	var o1 := param & 0xffff
	var o2 := (param >> 16) & 0xffff
	for s in sums:
		if s + o1 <= acc:
			out[s + o1] = true
		if o2 > 0 and s + o2 <= acc:
			out[s + o2] = true
	return out


static func _sum_hi(param: int) -> int:
	return maxi(param & 0xffff, (param >> 16) & 0xffff)


static func _sum_lo(param: int) -> int:
	var o1 := param & 0xffff
	var o2 := (param >> 16) & 0xffff
	return o2 if o2 > 0 and o2 < o1 else o1


## The core's at-least check (playerop.cpp SelectSum) on must + picked cards;
## reach_only: only the "larger values reach acc" half.
static func _sum_at_least_ok(must: Array, cards: Array, pick: Array, acc: int, reach_only := false) -> bool:
	var params: Array[int] = []
	for c in must:
		params.append(int(c["param"]))
	for i in pick:
		params.append(int(cards[i]["param"]))
	var sum := 0
	var mx := 0
	var mn := 0x7fffffff
	for p in params:
		var lo := _sum_lo(p)
		sum += lo
		mx += _sum_hi(p)
		mn = mini(mn, lo)
	if mx < acc:
		return false
	return reach_only or sum - mn < acc


# ------------------------------------------------------------------ helpers

static func _weighted(choices: Array, rng: RandomNumberGenerator) -> Array:
	var total := 0.0
	for c in choices:
		total += float(c[0])
	var roll := rng.randf() * total
	for c in choices:
		roll -= float(c[0])
		if roll <= 0.0:
			return c
	return choices[-1]


static func _shuffle(a: Array, rng: RandomNumberGenerator) -> void:
	for i in range(a.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var t: Variant = a[i]
		a[i] = a[j]
		a[j] = t


static func _random_bit(mask: int, rng: RandomNumberGenerator) -> int:
	return _random_bits(mask, 1, 32, rng)


## A mask of `count` random bits taken from `mask` (all of them if fewer).
static func _random_bits(mask: int, count: int, width: int, rng: RandomNumberGenerator) -> int:
	var bits: Array = []
	for b in width:
		if (mask >> b) & 1:
			bits.append(b)
	_shuffle(bits, rng)
	var out := 0
	for b in bits.slice(0, count):
		out |= 1 << b
	return out
