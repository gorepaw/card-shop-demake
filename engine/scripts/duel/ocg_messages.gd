class_name OcgMessages
extends RefCounted
## Decodes the rules engine's message buffer (OcgDuel.get_message()).
##
## The buffer is a run of [u32 length][u8 type][payload of length-1], all
## little-endian. parse() returns one Dictionary per message with "type"
## (Ocg.MSG_*) and "name" (e.g. "select_idlecmd"); messages without a decoder
## below carry their payload as "raw" (PackedByteArray). A decoder that runs
## past its payload sets "truncated": true (a layout mismatch with the core).
##
## Shapes. A "loc" is {controller, location, sequence, position}; for an
## overlay unit location has Ocg.LOCATION_OVERLAY set, sequence is the holder's
## zone and position the unit index. A "card" is a loc plus "code" (cards
## written without a position omit it, see each prompt). Every prompt has
## "player": the duelist who must answer (see OcgResponses).
##
## Prompts:
##   select_idlecmd   {player, summonable, spsummonable, repositionable, msetable,
##                     ssetable: [card], activatable: [chain_card], can_battle,
##                     can_end, can_shuffle: bool}   (no position in these cards)
##   select_battlecmd {player, activatable: [chain_card], attackable: [card +
##                     direct: bool], can_main2, can_end: bool}
##   chain_card       card + {description: int, client_mode: int}
##   select_effectyn  {player, card, description}
##   select_yesno     {player, description}
##   select_option    {player, options: [description]}
##   select_card      {player, cancelable, min, max, cards: [card]}
##   select_unselect_card {player, finishable, cancelable, min, max,
##                     selectable: [card], unselectable: [card]}
##   select_chain     {player, spe_count, forced, hint_timing, hint_timing_opp,
##                     chains: [chain_card]}
##   select_place / select_disfield {player, count, flag}  flag: a set bit is a
##                     zone you may NOT pick; bits 0-6 MZONE / 8-15 SZONE of the
##                     prompted player, the same shifted by 16 for the opponent
##   select_position  {player, code, positions}
##   select_tribute   {player, cancelable, min, max, cards: [card + release: int]}
##   select_counter   {player, counter_type, count, cards: [card + counters: int]}
##   select_sum       {player, at_least: bool, acc, min, max, must: [card + param],
##                     cards: [card + param]}  param: low 16 bits one value, high
##                     16 bits an optional second value
##   sort_card / sort_chain {player, cards: [card]}
##   announce_race    {player, count, available}
##   announce_attrib  {player, count, available}
##   announce_card    {player, opcodes: [int]}   see is_declarable()
##   announce_number  {player, options: [int]}
##   rock_paper_scissors {player}
##
## Events (selection): retry {}, hint {hint_type, player, data}, win {player,
## reason}, new_turn {player}, new_phase {phase}, damage / recover {player,
## amount}, lpupdate {player, lp}, pay_lpcost {player, amount}, draw {player,
## cards: [{code, position}]}, move {code, from: loc, to: loc, reason},
## summoning / spsummoning / flipsummoning / set {code, card: loc} (code 0 for
## a face-down special summon), pos_change {code, card, previous_position},
## chaining {code, card: loc, triggering_controller, triggering_location,
## triggering_sequence, description, chain_count}, chained / chain_solving /
## chain_solved / chain_negated / chain_disabled {chain_count}, attack
## {attacker: loc, target: loc or null}, battle {attacker, attacker_atk,
## attacker_def, attacker_destroyed, target (or null), target_atk, target_def,
## target_destroyed}, shuffle_deck {player}, shuffle_hand / shuffle_extra
## {player, codes}, shuffle_set_card {location, cards: [loc], overlay_moves:
## [loc or null]}, confirm_cards / confirm_decktop / confirm_extratop {player,
## cards}, toss_coin / toss_dice {player, results}, hand_res {hands: [p0, p1]},
## equip / card_target / cancel_target {card: loc, target: loc}, card_hint
## {card: loc, hint_type, value}, become_target / card_selected {cards: [loc]},
## random_selected {player, cards}, add_counter / remove_counter {counter_type,
## card, count}, deck_top {player, index, code, position}, swap {code, card,
## code2, card2}, field_disabled {flag}, player_hint {player, hint_type, value},
## missed_effect {card: loc, code}.

const NAMES := {
	Ocg.MSG_RETRY: "retry", Ocg.MSG_HINT: "hint", Ocg.MSG_WAITING: "waiting", Ocg.MSG_START: "start",
	Ocg.MSG_WIN: "win", Ocg.MSG_UPDATE_DATA: "update_data", Ocg.MSG_UPDATE_CARD: "update_card",
	Ocg.MSG_REQUEST_DECK: "request_deck", Ocg.MSG_SELECT_BATTLECMD: "select_battlecmd",
	Ocg.MSG_SELECT_IDLECMD: "select_idlecmd", Ocg.MSG_SELECT_EFFECTYN: "select_effectyn",
	Ocg.MSG_SELECT_YESNO: "select_yesno", Ocg.MSG_SELECT_OPTION: "select_option",
	Ocg.MSG_SELECT_CARD: "select_card", Ocg.MSG_SELECT_CHAIN: "select_chain",
	Ocg.MSG_SELECT_PLACE: "select_place", Ocg.MSG_SELECT_POSITION: "select_position",
	Ocg.MSG_SELECT_TRIBUTE: "select_tribute", Ocg.MSG_SORT_CHAIN: "sort_chain",
	Ocg.MSG_SELECT_COUNTER: "select_counter", Ocg.MSG_SELECT_SUM: "select_sum",
	Ocg.MSG_SELECT_DISFIELD: "select_disfield", Ocg.MSG_SORT_CARD: "sort_card",
	Ocg.MSG_SELECT_UNSELECT_CARD: "select_unselect_card", Ocg.MSG_CONFIRM_DECKTOP: "confirm_decktop",
	Ocg.MSG_CONFIRM_CARDS: "confirm_cards", Ocg.MSG_SHUFFLE_DECK: "shuffle_deck",
	Ocg.MSG_SHUFFLE_HAND: "shuffle_hand", Ocg.MSG_REFRESH_DECK: "refresh_deck",
	Ocg.MSG_SWAP_GRAVE_DECK: "swap_grave_deck", Ocg.MSG_SHUFFLE_SET_CARD: "shuffle_set_card",
	Ocg.MSG_REVERSE_DECK: "reverse_deck", Ocg.MSG_DECK_TOP: "deck_top",
	Ocg.MSG_SHUFFLE_EXTRA: "shuffle_extra", Ocg.MSG_NEW_TURN: "new_turn", Ocg.MSG_NEW_PHASE: "new_phase",
	Ocg.MSG_CONFIRM_EXTRATOP: "confirm_extratop", Ocg.MSG_MOVE: "move", Ocg.MSG_POS_CHANGE: "pos_change",
	Ocg.MSG_SET: "set", Ocg.MSG_SWAP: "swap", Ocg.MSG_FIELD_DISABLED: "field_disabled",
	Ocg.MSG_SUMMONING: "summoning", Ocg.MSG_SUMMONED: "summoned", Ocg.MSG_SPSUMMONING: "spsummoning",
	Ocg.MSG_SPSUMMONED: "spsummoned", Ocg.MSG_FLIPSUMMONING: "flipsummoning",
	Ocg.MSG_FLIPSUMMONED: "flipsummoned", Ocg.MSG_CHAINING: "chaining", Ocg.MSG_CHAINED: "chained",
	Ocg.MSG_CHAIN_SOLVING: "chain_solving", Ocg.MSG_CHAIN_SOLVED: "chain_solved",
	Ocg.MSG_CHAIN_END: "chain_end", Ocg.MSG_CHAIN_NEGATED: "chain_negated",
	Ocg.MSG_CHAIN_DISABLED: "chain_disabled", Ocg.MSG_CARD_SELECTED: "card_selected",
	Ocg.MSG_RANDOM_SELECTED: "random_selected", Ocg.MSG_BECOME_TARGET: "become_target",
	Ocg.MSG_DRAW: "draw", Ocg.MSG_DAMAGE: "damage", Ocg.MSG_RECOVER: "recover", Ocg.MSG_EQUIP: "equip",
	Ocg.MSG_LPUPDATE: "lpupdate", Ocg.MSG_UNEQUIP: "unequip", Ocg.MSG_CARD_TARGET: "card_target",
	Ocg.MSG_CANCEL_TARGET: "cancel_target", Ocg.MSG_PAY_LPCOST: "pay_lpcost",
	Ocg.MSG_ADD_COUNTER: "add_counter", Ocg.MSG_REMOVE_COUNTER: "remove_counter",
	Ocg.MSG_ATTACK: "attack", Ocg.MSG_BATTLE: "battle", Ocg.MSG_ATTACK_DISABLED: "attack_disabled",
	Ocg.MSG_DAMAGE_STEP_START: "damage_step_start", Ocg.MSG_DAMAGE_STEP_END: "damage_step_end",
	Ocg.MSG_MISSED_EFFECT: "missed_effect", Ocg.MSG_BE_CHAIN_TARGET: "be_chain_target",
	Ocg.MSG_CREATE_RELATION: "create_relation", Ocg.MSG_RELEASE_RELATION: "release_relation",
	Ocg.MSG_TOSS_COIN: "toss_coin", Ocg.MSG_TOSS_DICE: "toss_dice",
	Ocg.MSG_ROCK_PAPER_SCISSORS: "rock_paper_scissors", Ocg.MSG_HAND_RES: "hand_res",
	Ocg.MSG_ANNOUNCE_RACE: "announce_race", Ocg.MSG_ANNOUNCE_ATTRIB: "announce_attrib",
	Ocg.MSG_ANNOUNCE_CARD: "announce_card", Ocg.MSG_ANNOUNCE_NUMBER: "announce_number",
	Ocg.MSG_CARD_HINT: "card_hint", Ocg.MSG_TAG_SWAP: "tag_swap", Ocg.MSG_RELOAD_FIELD: "reload_field",
	Ocg.MSG_AI_NAME: "ai_name", Ocg.MSG_SHOW_HINT: "show_hint", Ocg.MSG_PLAYER_HINT: "player_hint",
	Ocg.MSG_MATCH_KILL: "match_kill", Ocg.MSG_CUSTOM_MSG: "custom_msg", Ocg.MSG_REMOVE_CARDS: "remove_cards",
}


## Little-endian cursor over one payload. Reads past the end return 0 and set
## `overrun`.
class Reader:
	var buf: PackedByteArray
	var pos := 0
	var overrun := false

	func _init(b: PackedByteArray) -> void:
		buf = b

	func _take(n: int) -> bool:
		if pos + n > buf.size():
			overrun = true
			pos = buf.size()
			return false
		return true

	func u8() -> int:
		if not _take(1):
			return 0
		pos += 1
		return buf.decode_u8(pos - 1)

	func u16() -> int:
		if not _take(2):
			return 0
		pos += 2
		return buf.decode_u16(pos - 2)

	func u32() -> int:
		if not _take(4):
			return 0
		pos += 4
		return buf.decode_u32(pos - 4)

	func s32() -> int:
		if not _take(4):
			return 0
		pos += 4
		return buf.decode_s32(pos - 4)

	func u64() -> int:
		if not _take(8):
			return 0
		pos += 8
		return buf.decode_u64(pos - 8)

	## loc_info: controller u8, location u8, sequence u32, position u32.
	func loc() -> Dictionary:
		return {"controller": u8(), "location": u8(), "sequence": u32(), "position": u32()}

	## code u32 + loc_info.
	func card() -> Dictionary:
		var c := {"code": u32()}
		c.merge(loc())
		return c

	## code u32, controller u8, location u8, sequence u32 (no position).
	func card_short() -> Dictionary:
		return {"code": u32(), "controller": u8(), "location": u8(), "sequence": u32()}

	## code u32, controller u8, location u8, sequence u8.
	func card_tiny() -> Dictionary:
		return {"code": u32(), "controller": u8(), "location": u8(), "sequence": u8()}

	## Chain/activation entry with a full loc_info.
	func chain_card() -> Dictionary:
		var c := card()
		c["description"] = u64()
		c["client_mode"] = u8()
		return c

	func cards(n: int) -> Array:
		var out := []
		for i in n:
			if overrun:
				break
			out.append(card())
		return out

	func cards_short(n: int) -> Array:
		var out := []
		for i in n:
			if overrun:
				break
			out.append(card_short())
		return out

	func locs(n: int) -> Array:
		var out := []
		for i in n:
			if overrun:
				break
			out.append(loc())
		return out


## Splits a get_message() buffer and decodes each message.
static func parse(buf: PackedByteArray) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var pos := 0
	while pos + 4 <= buf.size():
		var length := buf.decode_u32(pos)
		pos += 4
		if length == 0 or pos + length > buf.size():
			out.append({"type": -1, "name": "malformed", "raw": buf.slice(pos - 4)})
			break
		out.append(decode(buf[pos], buf.slice(pos + 1, pos + length)))
		pos += length
	return out


## Decodes one message from its type and payload (without the type byte).
static func decode(type: int, payload: PackedByteArray) -> Dictionary:
	var m := {"type": type, "name": NAMES.get(type, "unknown_%d" % type)}
	var r := Reader.new(payload)
	match type:
		# ---------------------------------------------------------- prompts
		Ocg.MSG_SELECT_BATTLECMD:
			m["player"] = r.u8()
			var acts := []
			for i in r.u32():
				if r.overrun:
					break
				var c := r.card_short()
				c["description"] = r.u64()
				c["client_mode"] = r.u8()
				acts.append(c)
			m["activatable"] = acts
			var atk := []
			for i in r.u32():
				if r.overrun:
					break
				var c := r.card_tiny()
				c["direct"] = r.u8() != 0
				atk.append(c)
			m["attackable"] = atk
			m["can_main2"] = r.u8() != 0
			m["can_end"] = r.u8() != 0
		Ocg.MSG_SELECT_IDLECMD:
			m["player"] = r.u8()
			m["summonable"] = r.cards_short(r.u32())
			m["spsummonable"] = r.cards_short(r.u32())
			var repos := []
			for i in r.u32():
				if r.overrun:
					break
				repos.append(r.card_tiny())
			m["repositionable"] = repos
			m["msetable"] = r.cards_short(r.u32())
			m["ssetable"] = r.cards_short(r.u32())
			var acts := []
			for i in r.u32():
				if r.overrun:
					break
				var c := r.card_short()
				c["description"] = r.u64()
				c["client_mode"] = r.u8()
				acts.append(c)
			m["activatable"] = acts
			m["can_battle"] = r.u8() != 0
			m["can_end"] = r.u8() != 0
			m["can_shuffle"] = r.u8() != 0
		Ocg.MSG_SELECT_EFFECTYN:
			m["player"] = r.u8()
			m["card"] = r.card()
			m["description"] = r.u64()
		Ocg.MSG_SELECT_YESNO:
			m["player"] = r.u8()
			m["description"] = r.u64()
		Ocg.MSG_SELECT_OPTION:
			m["player"] = r.u8()
			var opts := []
			for i in r.u8():
				opts.append(r.u64())
			m["options"] = opts
		Ocg.MSG_SELECT_CARD:
			m["player"] = r.u8()
			m["cancelable"] = r.u8() != 0
			m["min"] = r.u32()
			m["max"] = r.u32()
			m["cards"] = r.cards(r.u32())
		Ocg.MSG_SELECT_UNSELECT_CARD:
			m["player"] = r.u8()
			m["finishable"] = r.u8() != 0
			m["cancelable"] = r.u8() != 0
			m["min"] = r.u32()
			m["max"] = r.u32()
			m["selectable"] = r.cards(r.u32())
			m["unselectable"] = r.cards(r.u32())
		Ocg.MSG_SELECT_CHAIN:
			m["player"] = r.u8()
			m["spe_count"] = r.u8()
			m["forced"] = r.u8() != 0
			m["hint_timing"] = r.u32()
			m["hint_timing_opp"] = r.u32()
			var chains := []
			for i in r.u32():
				if r.overrun:
					break
				chains.append(r.chain_card())
			m["chains"] = chains
		Ocg.MSG_SELECT_PLACE, Ocg.MSG_SELECT_DISFIELD:
			m["player"] = r.u8()
			m["count"] = r.u8()
			m["flag"] = r.u32()
		Ocg.MSG_SELECT_POSITION:
			m["player"] = r.u8()
			m["code"] = r.u32()
			m["positions"] = r.u8()
		Ocg.MSG_SELECT_TRIBUTE:
			m["player"] = r.u8()
			m["cancelable"] = r.u8() != 0
			m["min"] = r.u32()
			m["max"] = r.u32()
			var cs := []
			for i in r.u32():
				if r.overrun:
					break
				var c := r.card_short()
				c["release"] = r.u8()
				cs.append(c)
			m["cards"] = cs
		Ocg.MSG_SELECT_COUNTER:
			m["player"] = r.u8()
			m["counter_type"] = r.u16()
			m["count"] = r.u16()
			var cs := []
			for i in r.u32():
				if r.overrun:
					break
				var c := r.card_tiny()
				c["counters"] = r.u16()
				cs.append(c)
			m["cards"] = cs
		Ocg.MSG_SELECT_SUM:
			m["player"] = r.u8()
			m["at_least"] = r.u8() != 0
			m["acc"] = r.u32()
			m["min"] = r.u32()
			m["max"] = r.u32()
			for key in ["must", "cards"]:
				var cs := []
				for i in r.u32():
					if r.overrun:
						break
					var c := r.card()
					c["param"] = r.u32()
					cs.append(c)
				m[key] = cs
		Ocg.MSG_SORT_CARD, Ocg.MSG_SORT_CHAIN:
			m["player"] = r.u8()
			var cs := []
			for i in r.u32():
				if r.overrun:
					break
				cs.append({"code": r.u32(), "controller": r.u8(), "location": r.u32(), "sequence": r.u32()})
			m["cards"] = cs
		Ocg.MSG_ANNOUNCE_RACE:
			m["player"] = r.u8()
			m["count"] = r.u8()
			m["available"] = r.u64()
		Ocg.MSG_ANNOUNCE_ATTRIB:
			m["player"] = r.u8()
			m["count"] = r.u8()
			m["available"] = r.u32()
		Ocg.MSG_ANNOUNCE_CARD, Ocg.MSG_ANNOUNCE_NUMBER:
			m["player"] = r.u8()
			var opts := []
			for i in r.u8():
				opts.append(r.u64())
			m["opcodes" if type == Ocg.MSG_ANNOUNCE_CARD else "options"] = opts
		Ocg.MSG_ROCK_PAPER_SCISSORS:
			m["player"] = r.u8()
		# ---------------------------------------------------------- events
		Ocg.MSG_RETRY, Ocg.MSG_CHAIN_END, Ocg.MSG_SUMMONED, Ocg.MSG_SPSUMMONED, Ocg.MSG_FLIPSUMMONED, \
				Ocg.MSG_ATTACK_DISABLED, Ocg.MSG_DAMAGE_STEP_START, Ocg.MSG_DAMAGE_STEP_END:
			pass
		Ocg.MSG_HINT:
			m["hint_type"] = r.u8()
			m["player"] = r.u8()
			m["data"] = r.u64()
		Ocg.MSG_WIN:
			m["player"] = r.u8()
			m["reason"] = r.u8()
		Ocg.MSG_NEW_TURN:
			m["player"] = r.u8()
		Ocg.MSG_NEW_PHASE:
			m["phase"] = r.u16()
		Ocg.MSG_DAMAGE, Ocg.MSG_RECOVER, Ocg.MSG_PAY_LPCOST:
			m["player"] = r.u8()
			m["amount"] = r.u32()
		Ocg.MSG_LPUPDATE:
			m["player"] = r.u8()
			m["lp"] = r.u32()
		Ocg.MSG_DRAW:
			m["player"] = r.u8()
			var cs := []
			for i in r.u32():
				if r.overrun:
					break
				cs.append({"code": r.u32(), "position": r.u32()})
			m["cards"] = cs
		Ocg.MSG_MOVE:
			m["code"] = r.u32()
			m["from"] = r.loc()
			m["to"] = r.loc()
			m["reason"] = r.u32()
		Ocg.MSG_SUMMONING, Ocg.MSG_SPSUMMONING, Ocg.MSG_FLIPSUMMONING, Ocg.MSG_SET:
			m["code"] = r.u32()
			m["card"] = r.loc()
		Ocg.MSG_POS_CHANGE:
			m["code"] = r.u32()
			m["card"] = {"controller": r.u8(), "location": r.u8(), "sequence": r.u8()}
			m["previous_position"] = r.u8()
			m["card"]["position"] = r.u8()
		Ocg.MSG_CHAINING:
			m["code"] = r.u32()
			m["card"] = r.loc()
			m["triggering_controller"] = r.u8()
			m["triggering_location"] = r.u8()
			m["triggering_sequence"] = r.u32()
			m["description"] = r.u64()
			m["chain_count"] = r.u32()
		Ocg.MSG_CHAINED, Ocg.MSG_CHAIN_SOLVING, Ocg.MSG_CHAIN_SOLVED, Ocg.MSG_CHAIN_NEGATED, \
				Ocg.MSG_CHAIN_DISABLED:
			m["chain_count"] = r.u8()
		Ocg.MSG_ATTACK:
			m["attacker"] = r.loc()
			m["target"] = _loc_or_null(r.loc())
		Ocg.MSG_BATTLE:
			m["attacker"] = r.loc()
			m["attacker_atk"] = r.s32()
			m["attacker_def"] = r.s32()
			m["attacker_destroyed"] = r.u8() != 0
			m["target"] = _loc_or_null(r.loc())
			m["target_atk"] = r.s32()
			m["target_def"] = r.s32()
			m["target_destroyed"] = r.u8() != 0
		Ocg.MSG_SHUFFLE_DECK, Ocg.MSG_SWAP_GRAVE_DECK:
			m["player"] = r.u8()
		Ocg.MSG_SHUFFLE_HAND, Ocg.MSG_SHUFFLE_EXTRA:
			m["player"] = r.u8()
			var codes := []
			for i in r.u32():
				if r.overrun:
					break
				codes.append(r.u32())
			m["codes"] = codes
		Ocg.MSG_SHUFFLE_SET_CARD:
			m["location"] = r.u8()
			var ct := r.u8()
			m["cards"] = r.locs(ct)
			var moves := []
			for l in r.locs(ct):
				moves.append(_loc_or_null(l))
			m["overlay_moves"] = moves
		Ocg.MSG_CONFIRM_CARDS, Ocg.MSG_CONFIRM_DECKTOP, Ocg.MSG_CONFIRM_EXTRATOP:
			m["player"] = r.u8()
			m["cards"] = r.cards_short(r.u32())
		Ocg.MSG_TOSS_COIN, Ocg.MSG_TOSS_DICE:
			m["player"] = r.u8()
			var res := []
			for i in r.u8():
				res.append(r.u8())
			m["results"] = res
		Ocg.MSG_HAND_RES:
			var v := r.u8()
			m["hands"] = [v & 0x3, (v >> 2) & 0x3]
		Ocg.MSG_EQUIP, Ocg.MSG_CARD_TARGET, Ocg.MSG_CANCEL_TARGET:
			m["card"] = r.loc()
			m["target"] = r.loc()
		Ocg.MSG_CARD_HINT:
			m["card"] = r.loc()
			m["hint_type"] = r.u8()
			m["value"] = r.u64()
		Ocg.MSG_PLAYER_HINT:
			m["player"] = r.u8()
			m["hint_type"] = r.u8()
			m["value"] = r.u64()
		Ocg.MSG_BECOME_TARGET, Ocg.MSG_CARD_SELECTED:
			m["cards"] = r.locs(r.u32())
		Ocg.MSG_RANDOM_SELECTED:
			m["player"] = r.u8()
			m["cards"] = r.locs(r.u32())
		Ocg.MSG_ADD_COUNTER, Ocg.MSG_REMOVE_COUNTER:
			m["counter_type"] = r.u16()
			m["card"] = {"controller": r.u8(), "location": r.u8(), "sequence": r.u8()}
			m["count"] = r.u16()
		Ocg.MSG_DECK_TOP:
			m["player"] = r.u8()
			m["index"] = r.u32()
			m["code"] = r.u32()
			m["position"] = r.u32()
		Ocg.MSG_SWAP:
			m["code"] = r.u32()
			m["card"] = r.loc()
			m["code2"] = r.u32()
			m["card2"] = r.loc()
		Ocg.MSG_FIELD_DISABLED:
			m["flag"] = r.u32()
		Ocg.MSG_MISSED_EFFECT:
			m["card"] = r.loc()
			m["code"] = r.u32()
		_:
			m["raw"] = payload
	if r.overrun:
		m["truncated"] = true
		m["raw"] = payload
	return m


## True for messages that wait for a response.
static func is_prompt(m: Dictionary) -> bool:
	return Ocg.PROMPTS.has(int(m.get("type", 0)))


static func _loc_or_null(l: Dictionary) -> Variant:
	return null if int(l["location"]) == 0 else l


## The core's announce check (playerop.cpp is_declarable): whether a card can
## be named for an announce_card prompt. card: engine card data as given to
## the card reader ({code, alias, type, race, attribute, setcodes}).
static func is_declarable(card: Dictionary, opcodes: Array) -> bool:
	var code := int(card.get("code", 0))
	if code == 0:
		return false
	var ctype := int(card.get("type", 0))
	var stack: Array[int] = []
	var allow_alias := false
	var allow_token := false
	for op_v in opcodes:
		var op := int(op_v)
		match op:
			Ocg.OPCODE_ADD, Ocg.OPCODE_SUB, Ocg.OPCODE_MUL, Ocg.OPCODE_DIV, Ocg.OPCODE_AND, Ocg.OPCODE_OR, \
					Ocg.OPCODE_BAND, Ocg.OPCODE_BOR, Ocg.OPCODE_BXOR, Ocg.OPCODE_LSHIFT, Ocg.OPCODE_RSHIFT:
				if stack.size() >= 2:
					var rhs: int = stack.pop_back()
					var lhs: int = stack.pop_back()
					stack.append(_binary(op, lhs, rhs))
			Ocg.OPCODE_NEG, Ocg.OPCODE_NOT, Ocg.OPCODE_BNOT:
				if stack.size() >= 1:
					var v: int = stack.pop_back()
					stack.append(-v if op == Ocg.OPCODE_NEG else (int(v == 0) if op == Ocg.OPCODE_NOT else ~v))
			Ocg.OPCODE_ISCODE:
				if stack.size() >= 1:
					stack.append(int(code == (stack.pop_back() & 0xffffffff)))
			Ocg.OPCODE_ISTYPE:
				if stack.size() >= 1:
					stack.append(ctype & stack.pop_back())
			Ocg.OPCODE_ISRACE:
				if stack.size() >= 1:
					stack.append(int(card.get("race", 0)) & stack.pop_back())
			Ocg.OPCODE_ISATTRIBUTE:
				if stack.size() >= 1:
					stack.append(int(card.get("attribute", 0)) & stack.pop_back())
			Ocg.OPCODE_GETCODE:
				stack.append(code)
			Ocg.OPCODE_GETTYPE:
				stack.append(ctype)
			Ocg.OPCODE_GETRACE:
				stack.append(int(card.get("race", 0)))
			Ocg.OPCODE_GETATTRIBUTE:
				stack.append(int(card.get("attribute", 0)))
			Ocg.OPCODE_ISSETCARD:
				if stack.size() >= 1:
					var set_code: int = stack.pop_back() & 0xffffffff
					var settype := set_code & 0xfff
					var subtype := set_code & 0xf000
					var res := 0
					for sc_v in card.get("setcodes", []):
						var sc := int(sc_v)
						if (sc & 0xfff) == settype and (sc & 0xf000 & subtype) == subtype:
							res = 1
							break
					stack.append(res)
			Ocg.OPCODE_ALLOW_ALIASES:
				allow_alias = true
			Ocg.OPCODE_ALLOW_TOKENS:
				allow_token = true
			_:
				stack.append(op)
	if stack.size() != 1 or stack[0] == 0:
		return false
	if Ocg.ANNOUNCE_ALWAYS.has(code):
		return true
	var token_monster := Ocg.TYPE_MONSTER | Ocg.TYPE_TOKEN
	return (allow_alias or int(card.get("alias", 0)) == 0) and (allow_token or (ctype & token_monster) != token_monster)


static func _binary(op: int, a: int, b: int) -> int:
	match op:
		Ocg.OPCODE_ADD:
			return a + b
		Ocg.OPCODE_SUB:
			return a - b
		Ocg.OPCODE_MUL:
			return a * b
		Ocg.OPCODE_DIV:
			return 0 if b == 0 else a / b
		Ocg.OPCODE_AND:
			return int(a != 0 and b != 0)
		Ocg.OPCODE_OR:
			return int(a != 0 or b != 0)
		Ocg.OPCODE_BAND:
			return a & b
		Ocg.OPCODE_BOR:
			return a | b
		Ocg.OPCODE_BXOR:
			return a ^ b
		Ocg.OPCODE_LSHIFT:
			return a << b
		Ocg.OPCODE_RSHIFT:
			return a >> b
	return 0
