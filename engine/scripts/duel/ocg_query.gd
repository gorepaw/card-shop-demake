class_name OcgQuery
extends RefCounted
## Decodes OcgDuel query results and builds a whole-board snapshot.
##
## Card query layout (card.cpp get_infos): a run of blocks
## [u16 size][u32 flag][size-4 bytes of value] ending with a QUERY_END block.
## The core always adds QUERY_IS_PUBLIC. query_location() prefixes the cards
## with a u32 byte count, and writes an empty slot (zone) as a u16 0.
##
## Card dict keys, present when their flag was asked: code, position, alias,
## type, level, rank, attribute, race, attack, defense, base_attack,
## base_defense, reason, cover, reason_card / equip_card (loc or null),
## target_cards ([loc]), overlay_cards ([code]), counters ({type: count}),
## owner, status, is_public (bool, always), lscale, rscale, link, link_marker,
## is_hidden (bool). A loc is {controller, location, sequence, position}.

## Flags board() asks for cards on the field.
const FIELD_FLAGS := Ocg.QUERY_CODE | Ocg.QUERY_POSITION | Ocg.QUERY_ALIAS | Ocg.QUERY_TYPE \
		| Ocg.QUERY_LEVEL | Ocg.QUERY_RANK | Ocg.QUERY_ATTRIBUTE | Ocg.QUERY_RACE | Ocg.QUERY_ATTACK \
		| Ocg.QUERY_DEFENSE | Ocg.QUERY_BASE_ATTACK | Ocg.QUERY_BASE_DEFENSE | Ocg.QUERY_EQUIP_CARD \
		| Ocg.QUERY_TARGET_CARD | Ocg.QUERY_OVERLAY_CARD | Ocg.QUERY_COUNTERS | Ocg.QUERY_OWNER \
		| Ocg.QUERY_STATUS | Ocg.QUERY_IS_PUBLIC
## Flags board() asks for cards in hand, graveyard, banished and extra deck.
const PILE_FLAGS := Ocg.QUERY_CODE | Ocg.QUERY_POSITION | Ocg.QUERY_ALIAS | Ocg.QUERY_TYPE \
		| Ocg.QUERY_LEVEL | Ocg.QUERY_ATTRIBUTE | Ocg.QUERY_RACE | Ocg.QUERY_ATTACK | Ocg.QUERY_DEFENSE \
		| Ocg.QUERY_OWNER | Ocg.QUERY_STATUS | Ocg.QUERY_IS_PUBLIC

const _U32_KEYS := {Ocg.QUERY_CODE: "code", Ocg.QUERY_POSITION: "position", Ocg.QUERY_ALIAS: "alias",
	Ocg.QUERY_TYPE: "type", Ocg.QUERY_LEVEL: "level", Ocg.QUERY_RANK: "rank",
	Ocg.QUERY_ATTRIBUTE: "attribute", Ocg.QUERY_REASON: "reason", Ocg.QUERY_STATUS: "status",
	Ocg.QUERY_LSCALE: "lscale", Ocg.QUERY_RSCALE: "rscale", Ocg.QUERY_COVER: "cover"}
const _S32_KEYS := {Ocg.QUERY_ATTACK: "attack", Ocg.QUERY_DEFENSE: "defense",
	Ocg.QUERY_BASE_ATTACK: "base_attack", Ocg.QUERY_BASE_DEFENSE: "base_defense"}


## One card from OcgDuel.query(); {} when the slot is empty.
static func parse_card(buf: PackedByteArray) -> Dictionary:
	if buf.size() < 2:
		return {}
	return _card_at(buf, 0)[0]


## Cards from OcgDuel.query_location(), in slot order; null for empty zones
## (MZONE gives 7 slots, SZONE 8, piles one entry per card).
static func parse_location(buf: PackedByteArray) -> Array:
	var out := []
	if buf.size() < 4:
		return out
	var end := mini(4 + buf.decode_u32(0), buf.size())
	var p := 4
	while p + 2 <= end:
		if buf.decode_u16(p) == 0:
			out.append(null)
			p += 2
			continue
		var res := _card_at(buf, p)
		out.append(res[0])
		p = res[1]
	return out


## OcgDuel.query_field():
## {options, players: [{lp, mzone: [7 x null | {position, overlays}],
##  szone: [8 x ...], deck, hand, grave, removed, extra, extra_p}],
##  chain: [{code, card: loc, triggering_controller, triggering_location,
##  triggering_sequence, description}]}
static func parse_field(buf: PackedByteArray) -> Dictionary:
	var r := OcgMessages.Reader.new(buf)
	var f := {"options": r.u32(), "players": [], "chain": []}
	for pl in 2:
		var p := {"lp": r.u32()}
		for key in ["mzone", "szone"]:
			var zones := []
			for i in (Ocg.MZONE_COUNT if key == "mzone" else Ocg.SZONE_COUNT):
				if r.u8() != 0:
					zones.append({"position": r.u8(), "overlays": r.u32()})
				else:
					zones.append(null)
			p[key] = zones
		for key in ["deck", "hand", "grave", "removed", "extra", "extra_p"]:
			p[key] = r.u32()
		f["players"].append(p)
	for i in r.u32():
		if r.overrun:
			break
		f["chain"].append({"code": r.u32(), "card": r.loc(), "triggering_controller": r.u8(),
			"triggering_location": r.u8(), "triggering_sequence": r.u32(), "description": r.u64()})
	if r.overrun:
		f["truncated"] = true
	return f


## Snapshot of both duelists' cards, enough to draw the field:
## {lp: [p0, p1], chain: (as parse_field), players: [{lp, hand: [card],
##  monsters: [5 x card|null], extra_monsters: [2 x card|null],
##  spells: [5 x card|null], field: card|null, pendulums: [2 x card|null],
##  grave: [card], banished: [card], extra: [card], deck: int,
##  extra_count: int}]}
## With viewer 0 or 1, cards that duelist can't see (the other duelist's
## non-public hand, extra deck, face-down field and banished cards) become
## {"code": 0, "position", "controller", "hidden": true}.
static func board(duel: Object, viewer := -1) -> Dictionary:
	var field := parse_field(duel.query_field())
	var out := {"lp": [], "chain": field["chain"], "players": []}
	for p in 2:
		var fp: Dictionary = field["players"][p]
		var mz := parse_location(duel.query_location(FIELD_FLAGS, p, Ocg.LOCATION_MZONE))
		var sz := parse_location(duel.query_location(FIELD_FLAGS, p, Ocg.LOCATION_SZONE))
		mz.resize(Ocg.MZONE_COUNT)
		sz.resize(Ocg.SZONE_COUNT)
		var pl := {
			"lp": fp["lp"],
			"hand": _pile(duel, p, Ocg.LOCATION_HAND, viewer),
			"monsters": _mask_all(mz.slice(0, 5), p, viewer),
			"extra_monsters": _mask_all(mz.slice(5, 7), p, viewer),
			"spells": _mask_all(sz.slice(0, 5), p, viewer),
			"field": _mask(sz[Ocg.SZONE_FIELD], p, viewer),
			"pendulums": _mask_all(sz.slice(6, 8), p, viewer),
			"grave": _pile(duel, p, Ocg.LOCATION_GRAVE, -1),
			"banished": _pile(duel, p, Ocg.LOCATION_REMOVED, viewer),
			"extra": _pile(duel, p, Ocg.LOCATION_EXTRA, viewer),
			"deck": fp["deck"],
			"extra_count": fp["extra"],
		}
		out["lp"].append(fp["lp"])
		out["players"].append(pl)
	return out


static func _pile(duel: Object, p: int, location: int, viewer: int) -> Array:
	var cards := parse_location(duel.query_location(PILE_FLAGS, p, location))
	return _mask_all(cards, p, viewer)


static func _mask_all(cards: Array, controller: int, viewer: int) -> Array:
	var out := []
	for c in cards:
		out.append(_mask(c, controller, viewer))
	return out


static func _mask(c: Variant, controller: int, viewer: int) -> Variant:
	if c == null or viewer < 0 or viewer == controller or bool(c.get("is_public", true)):
		return c
	return {"code": 0, "position": c.get("position", 0), "controller": controller, "hidden": true}


## Decodes the card starting at p; returns [card, next offset].
static func _card_at(buf: PackedByteArray, p: int) -> Array:
	var c := {}
	while p + 6 <= buf.size():
		var size := buf.decode_u16(p)
		if size < 4:
			p += 2
			break
		var flag := buf.decode_u32(p + 2)
		var data := buf.slice(p + 6, mini(p + 2 + size, buf.size()))
		p += 2 + size
		if flag == Ocg.QUERY_END:
			break
		var r := OcgMessages.Reader.new(data)
		if _U32_KEYS.has(flag):
			c[_U32_KEYS[flag]] = r.u32()
		elif _S32_KEYS.has(flag):
			c[_S32_KEYS[flag]] = r.s32()
		else:
			match flag:
				Ocg.QUERY_RACE:
					c["race"] = r.u64()
				Ocg.QUERY_REASON_CARD:
					c["reason_card"] = OcgMessages._loc_or_null(r.loc())
				Ocg.QUERY_EQUIP_CARD:
					c["equip_card"] = OcgMessages._loc_or_null(r.loc())
				Ocg.QUERY_TARGET_CARD:
					c["target_cards"] = r.locs(r.u32())
				Ocg.QUERY_OVERLAY_CARD:
					var codes := []
					for i in r.u32():
						codes.append(r.u32())
					c["overlay_cards"] = codes
				Ocg.QUERY_COUNTERS:
					var counters := {}
					for i in r.u32():
						var v := r.u32()
						counters[v & 0xffff] = v >> 16
					c["counters"] = counters
				Ocg.QUERY_OWNER:
					c["owner"] = r.u8()
				Ocg.QUERY_IS_PUBLIC:
					c["is_public"] = r.u8() != 0
				Ocg.QUERY_IS_HIDDEN:
					c["is_hidden"] = r.u8() != 0
				Ocg.QUERY_LINK:
					c["link"] = r.u32()
					c["link_marker"] = r.u32()
	return [c, p]
