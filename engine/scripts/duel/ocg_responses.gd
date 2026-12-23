class_name OcgResponses
extends RefCounted
## Response builders for OcgDuel.set_response(), one per prompt (see
## OcgMessages for the prompt shapes). Layouts follow the core's checks in
## playerop.cpp; the core answers anything it rejects with MSG_RETRY and asks
## again. Indices always refer to the order of the lists in the prompt dict.

## select_idlecmd: kind is Ocg.IDLE_* and index the entry in the matching list
## (summonable, spsummonable, repositionable, msetable, ssetable, activatable);
## index is ignored for IDLE_TO_BATTLE / IDLE_TO_END / IDLE_SHUFFLE.
static func idle_cmd(kind: int, index := 0) -> PackedByteArray:
	return i32((index << 16) | kind)


## select_battlecmd: kind is Ocg.BATTLE_* and index the entry in activatable
## (BATTLE_ACTIVATE) or attackable (BATTLE_ATTACK).
static func battle_cmd(kind: int, index := 0) -> PackedByteArray:
	return i32((index << 16) | kind)


## select_chain: activate chains[index].
static func chain(index: int) -> PackedByteArray:
	return i32(index)


## select_chain: pass. Not allowed when the prompt is "forced".
static func no_chain() -> PackedByteArray:
	return i32(-1)


## select_yesno / select_effectyn.
static func yes_no(yes: bool) -> PackedByteArray:
	return i32(1 if yes else 0)


## select_option: options[index].
static func option(index: int) -> PackedByteArray:
	return i32(index)


## select_card / select_tribute / select_sum: pick cards[i] for each index
## (distinct). select_card: min..max cards. select_tribute: at most max cards
## whose "release" values add up to at least min. select_sum: indices into
## "cards" only (the "must" cards count automatically); each card adds its
## param's low 16 bits or, if nonzero, its high 16 bits. Without "at_least":
## min..max cards and must + picked add up to exactly acc. With "at_least":
## the larger values add up to acc or more, and the smaller values minus the
## smallest card's add up to less than acc (no card is superfluous).
static func select_cards(indices: Array) -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(8 + 4 * indices.size())
	b.encode_s32(0, 0)
	b.encode_u32(4, indices.size())
	for i in indices.size():
		b.encode_u32(8 + 4 * i, int(indices[i]))
	return b


## The same selection as a bit field (the core's type 3 form).
static func select_cards_bits(indices: Array, card_count: int) -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(4 + (card_count + 7) / 8)
	b.encode_s32(0, 3)
	for idx in indices:
		b[4 + int(idx) / 8] |= 1 << (int(idx) % 8)
	return b


## select_card / select_tribute: cancel. Only when the prompt is "cancelable"
## (the core also sets that flag when min is 0).
static func cancel() -> PackedByteArray:
	return i32(-1)


## select_unselect_card: toggle one card. index runs over selectable then
## unselectable: index >= selectable.size() picks unselectable[index - size].
static func unselect_card(index: int) -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(8)
	b.encode_s32(0, 1)
	b.encode_s32(4, index)
	return b


## select_unselect_card: finish (when "finishable") or cancel (when "cancelable").
static func unselect_finish() -> PackedByteArray:
	return i32(-1)


## select_place / select_disfield: one {player, location, sequence} per
## "count" (absolute player; location Ocg.LOCATION_MZONE or LOCATION_SZONE),
## all distinct and free in the prompt's flag. See zones().
static func place(picks: Array) -> PackedByteArray:
	var b := PackedByteArray()
	for z in picks:
		b.append(int(z["player"]))
		b.append(int(z["location"]))
		b.append(int(z["sequence"]))
	return b


## Zones a select_place / select_disfield prompt allows, as place() entries.
static func zones(prompt: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var p := int(prompt["player"])
	var flag := int(prompt["flag"])
	for half in 2:
		for seq in Ocg.MZONE_COUNT:
			if flag & (1 << (half * 16 + seq)) == 0:
				out.append({"player": p if half == 0 else 1 - p, "location": Ocg.LOCATION_MZONE, "sequence": seq})
		for seq in Ocg.SZONE_COUNT:
			if flag & (1 << (half * 16 + 8 + seq)) == 0:
				out.append({"player": p if half == 0 else 1 - p, "location": Ocg.LOCATION_SZONE, "sequence": seq})
	return out


## select_position: one Ocg.POS_* bit that is set in the prompt's positions.
static func position(pos: int) -> PackedByteArray:
	return i32(pos)


## select_counter: counters to remove from each of the prompt's cards (same
## order), each at most that card's "counters", adding up to "count".
static func counters(amounts: Array) -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(2 * amounts.size())
	for i in amounts.size():
		b.encode_s16(2 * i, int(amounts[i]))
	return b


## sort_card / sort_chain: order[i] is the new position (0-based) of cards[i];
## a permutation of 0..n-1.
static func sort(order: Array) -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(order.size())
	for i in order.size():
		b.encode_s8(i, int(order[i]))
	return b


## sort_card / sort_chain: keep the default order.
static func sort_default() -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(1)
	b.encode_s8(0, -1)
	return b


## announce_race: a mask of exactly "count" bits, all within "available".
static func announce_race(mask: int) -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(8)
	b.encode_u64(0, mask)
	return b


## announce_attrib: a mask of exactly "count" bits, all within "available".
static func announce_attrib(mask: int) -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(4)
	b.encode_u32(0, mask)
	return b


## announce_card: a passcode the card reader knows and that passes
## OcgMessages.is_declarable() for the prompt's opcodes.
static func announce_card(code: int) -> PackedByteArray:
	return i32(code)


## announce_number: the INDEX of the chosen value in the prompt's options.
static func announce_number(index: int) -> PackedByteArray:
	return i32(index)


## rock_paper_scissors: Ocg.RPS_SCISSORS / RPS_ROCK / RPS_PAPER.
static func rock_paper_scissors(hand: int) -> PackedByteArray:
	return i32(hand)


static func i32(v: int) -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(4)
	b.encode_s32(0, v)
	return b
