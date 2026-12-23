class_name DuelPrompts
extends RefCounted
## Turns an engine prompt (OcgMessages dict) into what the player sees.
##
## Idle and battle prompts are card-centred: commands_for(loc) lists what the
## card under the field cursor can do, phase_menu() the rest (phase changes and
## commands for cards the cursor can't reach, like the graveyard).
## Every other prompt becomes a menu:
##   {title, items: [{label, response}], cancel: PackedByteArray or null,
##    multi: null or {min, max, build: Callable(indices) -> PackedByteArray}}
## With "multi", items are toggled and confirmed with a final "OK" item.
## auto() answers prompts that need no decision (placement, sorting, an
## empty chain window); it returns an empty array otherwise.

var session: DuelSession


## Yes/No items; the dump's YES/NO graphics stand in for the words.
static func _yes_no() -> Array:
	return [{"label": "Yes", "response": OcgResponses.yes_no(true), "icon": "prompt_yes", "art": true, "art_only": true},
		{"label": "No", "response": OcgResponses.yes_no(false), "icon": "prompt_no", "art": true, "art_only": true}]


func _init(p_session: DuelSession) -> void:
	session = p_session


# ------------------------------------------------------------ auto answers

func auto(m: Dictionary) -> PackedByteArray:
	match int(m["type"]):
		Ocg.MSG_SELECT_CHAIN:
			if m["chains"].is_empty() and not m["forced"]:
				return OcgResponses.no_chain()
		Ocg.MSG_SELECT_PLACE:
			# the zone rarely matters in this format: first free ones
			return OcgResponses.place(OcgResponses.zones(m).slice(0, int(m["count"])))
		Ocg.MSG_SORT_CARD, Ocg.MSG_SORT_CHAIN:
			return OcgResponses.sort_default()
		Ocg.MSG_SELECT_COUNTER:
			var amounts := []
			var left := int(m["count"])
			for c in m["cards"]:
				var n := mini(left, int(c["counters"]))
				amounts.append(n)
				left -= n
			return OcgResponses.counters(amounts)
		Ocg.MSG_SELECT_POSITION:
			var pos := int(m["positions"]) & 0xF
			if pos & (pos - 1) == 0:   # only one choice
				return OcgResponses.position(pos)
	return PackedByteArray()


# ------------------------------------------------------- idle and battle

static func loc_key(controller: int, location: int, sequence: int) -> String:
	return "%d:%d:%d" % [controller, location, sequence]


## Locations the field cursor can point at.
static func reachable(c: Dictionary) -> bool:
	var loc := int(c["location"])
	var seq := int(c["sequence"])
	return loc == Ocg.LOCATION_HAND and int(c["controller"]) == DuelSession.HUMAN \
		or loc == Ocg.LOCATION_MZONE and seq < 5 or loc == Ocg.LOCATION_SZONE and seq < 5


## [{label, response, card}] for every card command in an idle/battle prompt.
func _card_commands(m: Dictionary) -> Array:
	var out := []
	var add := func(list_name: String, kind: int, label: String, battle: bool, icon: String) -> void:
		var list: Array = m.get(list_name, [])
		var counts := {}
		for c in list:
			var k := loc_key(int(c["controller"]), int(c["location"]), int(c["sequence"]))
			counts[k] = counts.get(k, 0) + 1
		for i in list.size():
			var c: Dictionary = list[i]
			var text := label
			var art := icon
			if list_name == "repositionable":
				var pos := _monster_position(c)
				art = "cmd_flip" if pos & Ocg.POS_FACEDOWN else ("cmd_def_pos" if pos & Ocg.POS_ATTACK else "cmd_atk_pos")
				text = {"cmd_flip": "Flip summon", "cmd_def_pos": "To defense", "cmd_atk_pos": "To attack"}[art]
			if list_name == "attackable" and c.get("direct", false) and _rival_has_no_monsters():
				text = "Attack directly"
			if list_name == "activatable":
				var desc := describe(int(c.get("description", 0)))
				var k := loc_key(int(c["controller"]), int(c["location"]), int(c["sequence"]))
				if desc != "":
					text = desc
				elif counts[k] > 1:
					text = "Activate (%d)" % (i + 1)
			# the icon's label graphic stands in for the text when it says the same
			out.append({"label": text, "card": c, "icon": art, "art": text == label or list_name == "repositionable",
				"response": OcgResponses.battle_cmd(kind, i) if battle else OcgResponses.idle_cmd(kind, i)})
	if int(m["type"]) == Ocg.MSG_SELECT_IDLECMD:
		add.call("summonable", Ocg.IDLE_SUMMON, "Summon", false, "cmd_summon")
		add.call("spsummonable", Ocg.IDLE_SPSUMMON, "Special summon", false, "cmd_sp_summon")
		add.call("msetable", Ocg.IDLE_MSET, "Set", false, "cmd_set")
		add.call("ssetable", Ocg.IDLE_SSET, "Set", false, "cmd_set")
		add.call("repositionable", Ocg.IDLE_REPOSITION, "Change position", false, "")
		add.call("activatable", Ocg.IDLE_ACTIVATE, "Activate", false, "cmd_activate")
	else:
		add.call("attackable", Ocg.BATTLE_ATTACK, "Attack", true, "cmd_attack")
		add.call("activatable", Ocg.BATTLE_ACTIVATE, "Activate", true, "cmd_activate")
	return out


## Position of a monster on the field (0 when not found).
func _monster_position(c: Dictionary) -> int:
	if int(c["location"]) != Ocg.LOCATION_MZONE:
		return 0
	var b := OcgQuery.parse_field(session.duel.query_field())
	var z = b["players"][int(c["controller"])]["mzone"][int(c["sequence"])]
	return int(z["position"]) if z != null else 0


func _rival_has_no_monsters() -> bool:
	var b := OcgQuery.parse_field(session.duel.query_field())
	return b["players"][1 - DuelSession.HUMAN]["mzone"].all(func(z): return z == null)


## Commands for the card at a field-cursor location.
func commands_for(m: Dictionary, controller: int, location: int, sequence: int) -> Array:
	var k := loc_key(controller, location, sequence)
	return _card_commands(m).filter(func(e): return loc_key(int(e["card"]["controller"]),
		int(e["card"]["location"]), int(e["card"]["sequence"])) == k)


## Phase changes plus commands for cards the cursor can't reach.
func phase_menu(m: Dictionary) -> Dictionary:
	var items := []
	for e in _card_commands(m):
		if not reachable(e["card"]):
			items.append({"label": "%s: %s" % [e["label"], _card_label(e["card"])], "response": e["response"], "icon": e["icon"]})
	if int(m["type"]) == Ocg.MSG_SELECT_IDLECMD:
		if m.get("can_battle", false):
			items.append({"label": "Battle phase", "response": OcgResponses.idle_cmd(Ocg.IDLE_TO_BATTLE)})
		if m.get("can_end", false):
			items.append({"label": "End turn", "response": OcgResponses.idle_cmd(Ocg.IDLE_TO_END)})
	else:
		if m.get("can_main2", false):
			items.append({"label": "Main phase 2", "response": OcgResponses.battle_cmd(Ocg.BATTLE_TO_MAIN2)})
		if m.get("can_end", false):
			items.append({"label": "End turn", "response": OcgResponses.battle_cmd(Ocg.BATTLE_TO_END)})
	return {"title": "PHASE", "items": items, "cancel": null, "multi": null}


# ------------------------------------------------------------ other prompts

func menu(m: Dictionary) -> Dictionary:
	var title := ""
	var items := []
	var cancel = null
	var multi = null
	match int(m["type"]):
		Ocg.MSG_SELECT_EFFECTYN:
			var name := session.card_name(int(m["card"]["code"]))
			var desc := session.ed.describe(int(m.get("description", 0)), name)
			title = desc if desc.contains(name) else "%s: %s" % [name, desc if desc != "" else "use effect?"]
			items = _yes_no()
		Ocg.MSG_SELECT_YESNO:
			var desc := describe(int(m.get("description", 0)))
			title = desc if desc != "" else "Yes or no?"
			items = _yes_no()
		Ocg.MSG_SELECT_OPTION:
			title = "Choose one"
			var opts: Array = m["options"]
			for i in opts.size():
				var desc := describe(int(opts[i]))
				items.append({"label": desc if desc != "" else "Option %d" % (i + 1), "response": OcgResponses.option(i)})
		Ocg.MSG_SELECT_CHAIN:
			title = "Chain a card?"
			var chains: Array = m["chains"]
			for i in chains.size():
				var desc := describe(int(chains[i].get("description", 0)))
				items.append({"label": "%s%s" % [_card_label(chains[i]), "" if desc == "" else ": " + desc],
					"response": OcgResponses.chain(i)})
			if not m["forced"]:
				items.append({"label": "Don't chain", "response": OcgResponses.no_chain()})
				cancel = OcgResponses.no_chain()
		Ocg.MSG_SELECT_CARD, Ocg.MSG_SELECT_TRIBUTE:
			var tribute := int(m["type"]) == Ocg.MSG_SELECT_TRIBUTE
			title = "Tribute" if tribute else _hint_title("Select")
			var cards: Array = m["cards"]
			for i in cards.size():
				items.append({"label": _card_label(cards[i]), "response": OcgResponses.select_cards([i])})
			if m.get("cancelable", false):
				cancel = OcgResponses.cancel()
			if tribute or int(m["max"]) > 1 or int(m["min"]) != 1:
				multi = {"min": 1 if tribute else int(m["min"]), "max": int(m["max"]), "build": OcgResponses.select_cards}
			title += " (%s)" % _range_text(int(m["min"]), int(m["max"]))
		Ocg.MSG_SELECT_UNSELECT_CARD:
			title = _hint_title("Select")
			var sel: Array = m["selectable"]
			for i in sel.size():
				items.append({"label": _card_label(sel[i]), "response": OcgResponses.unselect_card(i)})
			var unsel: Array = m["unselectable"]
			for i in unsel.size():
				items.append({"label": "(picked) " + _card_label(unsel[i]),
					"response": OcgResponses.unselect_card(sel.size() + i)})
			if m.get("finishable", false):
				items.append({"label": "Done", "response": OcgResponses.unselect_finish()})
			if m.get("cancelable", false) or m.get("finishable", false):
				cancel = OcgResponses.unselect_finish()
		Ocg.MSG_SELECT_SUM:
			title = "Select cards adding up to %d" % int(m["acc"])
			for c in m["cards"]:
				items.append({"label": "%s [%d]" % [_card_label(c), int(c.get("param", 0)) & 0xFFFF], "response": PackedByteArray()})
			multi = {"min": maxi(int(m["min"]), 1), "max": maxi(int(m["max"]), 1) if int(m["max"]) > 0 else items.size(),
				"build": OcgResponses.select_cards}
		Ocg.MSG_SELECT_DISFIELD, Ocg.MSG_SELECT_PLACE:
			title = "Choose a zone"
			for z in OcgResponses.zones(m):
				var side := "Your" if int(z["player"]) == DuelSession.HUMAN else "Rival's"
				var kind := "monster" if int(z["location"]) == Ocg.LOCATION_MZONE else "spell/trap"
				items.append({"label": "%s %s zone %d" % [side, kind, int(z["sequence"]) + 1], "zone": z,
					"response": OcgResponses.place([z])})
			if int(m["count"]) > 1:
				var zs := items.map(func(e): return e["zone"])
				multi = {"min": int(m["count"]), "max": int(m["count"]),
					"build": func(idx: Array): return OcgResponses.place(idx.map(func(i): return zs[i]))}
		Ocg.MSG_SELECT_POSITION:
			title = "Position for %s" % session.card_name(int(m["code"]))
			var labels := {Ocg.POS_FACEUP_ATTACK: "Attack", Ocg.POS_FACEDOWN_ATTACK: "Face-down attack",
				Ocg.POS_FACEUP_DEFENSE: "Defense", Ocg.POS_FACEDOWN_DEFENSE: "Face-down defense"}
			var icons := {Ocg.POS_FACEUP_ATTACK: "cmd_atk_pos", Ocg.POS_FACEDOWN_ATTACK: "cmd_set",
				Ocg.POS_FACEUP_DEFENSE: "cmd_def_pos", Ocg.POS_FACEDOWN_DEFENSE: "cmd_set"}
			for bit in labels:
				if int(m["positions"]) & bit:
					items.append({"label": labels[bit], "response": OcgResponses.position(bit), "icon": icons[bit]})
		Ocg.MSG_ANNOUNCE_RACE, Ocg.MSG_ANNOUNCE_ATTRIB:
			var race := int(m["type"]) == Ocg.MSG_ANNOUNCE_RACE
			var table: Dictionary = EngineData.RACES if race else EngineData.ATTRIBUTES
			title = "Declare %s%s" % ["a type" if race else "an attribute", "" if int(m["count"]) == 1 else " (%d)" % int(m["count"])]
			var bits := []
			for name in table:
				if int(m["available"]) & int(table[name]):
					bits.append(int(table[name]))
					var r := OcgResponses.announce_race(int(table[name])) if race else OcgResponses.announce_attrib(int(table[name]))
					items.append({"label": str(name).replace("_", " ").capitalize(), "response": r})
			if int(m["count"]) > 1:
				multi = {"min": int(m["count"]), "max": int(m["count"]), "build": func(idx: Array):
					var mask := 0
					for i in idx:
						mask |= bits[i]
					return OcgResponses.announce_race(mask) if race else OcgResponses.announce_attrib(mask)}
		Ocg.MSG_ANNOUNCE_CARD:
			title = "Declare a card"
			var named := []
			for code in session.ed.cards:
				var e: Dictionary = session.ed.cards[code].duplicate()
				e["code"] = int(code)
				if int(e.get("alias", 0)) == 0 and OcgMessages.is_declarable(e, m["opcodes"]):
					named.append([session.card_name(int(code)), int(code)])
			named.sort()
			for n in named:
				items.append({"label": n[0], "response": OcgResponses.announce_card(n[1])})
		Ocg.MSG_ANNOUNCE_NUMBER:
			title = "Declare a number"
			var opts: Array = m["options"]
			for i in opts.size():
				items.append({"label": str(opts[i]), "response": OcgResponses.announce_number(i)})
		Ocg.MSG_ROCK_PAPER_SCISSORS:
			title = "Rock, paper, scissors"
			items = [{"label": "Rock", "response": OcgResponses.rock_paper_scissors(Ocg.RPS_ROCK)},
				{"label": "Paper", "response": OcgResponses.rock_paper_scissors(Ocg.RPS_PAPER)},
				{"label": "Scissors", "response": OcgResponses.rock_paper_scissors(Ocg.RPS_SCISSORS)}]
		_:
			title = str(m.get("name", "?"))
	return {"title": title, "items": items, "cancel": cancel, "multi": multi}


# ------------------------------------------------------------ text

const LOC_NAMES := {Ocg.LOCATION_HAND: "hand", Ocg.LOCATION_MZONE: "field", Ocg.LOCATION_SZONE: "field",
	Ocg.LOCATION_GRAVE: "GY", Ocg.LOCATION_REMOVED: "banished", Ocg.LOCATION_DECK: "deck",
	Ocg.LOCATION_EXTRA: "fusion deck"}


## True when `viewer` may not know this card: the other duelist's hand,
## deck or fusion deck, or their face-down cards. The engine sends real codes
## for these; the UI must not show them.
static func is_hidden(c: Dictionary, viewer: int) -> bool:
	if int(c.get("controller", viewer)) == viewer:
		return false
	var loc := int(c.get("location", 0)) & 0xFF
	if loc in [Ocg.LOCATION_HAND, Ocg.LOCATION_DECK, Ocg.LOCATION_EXTRA]:
		return true
	return int(c.get("position", 0)) & Ocg.POS_FACEDOWN != 0


func _card_label(c: Dictionary) -> String:
	var code := 0 if is_hidden(c, DuelSession.HUMAN) else int(c.get("code", 0))
	var where: String = LOC_NAMES.get(int(c.get("location", 0)) & 0xFF, "")
	if int(c.get("controller", 0)) != DuelSession.HUMAN and where != "":
		where = "rival " + where
	return "%s%s" % [session.card_name(code) if code != 0 else "Face-down card", "" if where == "" else " (%s)" % where]


func _range_text(lo: int, hi: int) -> String:
	return str(lo) if lo == hi else "%d-%d" % [lo, hi]


func _hint_title(fallback: String) -> String:
	var desc := describe(session.last_hint)
	return desc if desc != "" else fallback


## Text for an effect description code: a card string (code * 16 + index)
## from engine data, or a system string. "" when unknown.
func describe(desc: int) -> String:
	return session.ed.describe(desc)
