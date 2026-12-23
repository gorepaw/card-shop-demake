class_name EngineData
extends RefCounted
## What the rules engine needs that the catalog doesn't have: per-card engine
## data (type bits, setcodes, ...) and the Lua card scripts.
##
## Sources, first found wins:
##   res://engine-data/engine_cards.json, res://card-scripts/   (release builds)
##   <repo>/engine-data/engine_cards.json, <repo>/card-scripts/ (checkout; see tools/scripts/)
## Cards missing from engine data fall back to the catalog's ROM-derived
## stats (no setcodes, no script: they play as vanilla-ish cards).

const TYPE_BITS := {"normal": 0x10, "effect": 0x20, "fusion": 0x40, "ritual": 0x80, "spirit": 0x200,
	"union": 0x400, "gemini": 0x800, "tuner": 0x1000, "flip": 0x200000, "toon": 0x400000}
const SPELL_BITS := {"quick": 0x10000, "continuous": 0x20000, "equip": 0x40000, "field": 0x80000, "ritual": 0x80}
const TRAP_BITS := {"continuous": 0x20000, "counter": 0x100000}
const ATTRIBUTES := {"earth": 0x1, "water": 0x2, "fire": 0x4, "wind": 0x8, "light": 0x10, "dark": 0x20, "divine": 0x40}
const RACES := {"warrior": 0x1, "spellcaster": 0x2, "fairy": 0x4, "fiend": 0x8, "zombie": 0x10, "machine": 0x20,
	"aqua": 0x40, "pyro": 0x80, "rock": 0x100, "winged_beast": 0x200, "plant": 0x400, "insect": 0x800,
	"thunder": 0x1000, "dragon": 0x2000, "beast": 0x4000, "beast_warrior": 0x8000, "dinosaur": 0x10000,
	"fish": 0x20000, "sea_serpent": 0x40000, "reptile": 0x80000, "psychic": 0x100000, "divine_beast": 0x200000}

var cards := {}             # code string -> engine card data
var goat := {}              # original passcode string -> Goat-variant code
var system := {}            # system string id -> text (prompt wording)
var _script_roots: PackedStringArray = []
var _catalog: Node


func _init(catalog: Node) -> void:
	_catalog = catalog
	var repo := ProjectSettings.globalize_path("res://").path_join("..").simplify_path()
	for path in ["res://engine-data/engine_cards.json", repo.path_join("engine-data/engine_cards.json")]:
		if FileAccess.file_exists(path):
			var d = JSON.parse_string(FileAccess.get_file_as_string(path))
			if d is Dictionary:
				cards = d.get("cards", {})
				goat = d.get("goat", {})
				system = d.get("system", {})
				break
	for root in ["res://card-scripts", repo.path_join("card-scripts")]:
		if FileAccess.file_exists(root.path_join("utility.lua")):
			_script_roots.append(root)
			break


func has_scripts() -> bool:
	return not _script_roots.is_empty()


## The code to put in a deck for a card: its Goat-format variant if any.
func duel_code(passcode: int) -> int:
	return int(goat.get(str(passcode), passcode))


var _announce_pool: Array[Dictionary] = []


## Every card as {code, alias, type, race, attribute, setcodes}, for agents
## that must name a card (RandomAgent.announce_pool). Built once.
func announce_pool() -> Array[Dictionary]:
	if _announce_pool.is_empty():
		for k in cards:
			var d: Dictionary = cards[k].duplicate()
			d["code"] = int(k)
			_announce_pool.append(d)
	return _announce_pool


## Text for an effect description: a card string (card code * 16 + index) or
## a system string; "%ls" becomes `name`. "" when unknown.
func describe(desc: int, name := "") -> String:
	if desc <= 0:
		return ""
	var text := ""
	if desc < 0x10000:
		text = str(system.get(str(desc), ""))
	else:
		var code := desc >> 4
		var e: Dictionary = cards.get(str(code), {})
		var strs: Array = e.get("strings", [])
		if strs.is_empty() and int(e.get("alias", 0)) != 0:
			strs = cards.get(str(int(e["alias"])), {}).get("strings", [])
		if (desc & 0xF) < strs.size():
			text = str(strs[desc & 0xF])
	return text.replace("%ls", name)


## Card reader for OcgDuel.set_card_reader.
func read_card(code: int) -> Dictionary:
	var e: Dictionary = cards.get(str(code), {})
	if not e.is_empty():
		var out := e.duplicate()
		out["code"] = code
		return out
	return from_catalog(_catalog.cards.get(str(code), {}), code)


## Engine data from a catalog card (ROM-derived): used when the community
## database has no entry.
static func from_catalog(c: Dictionary, code: int) -> Dictionary:
	if c.is_empty():
		return {}
	var t := 0
	match c.get("kind", ""):
		"monster":
			t = 0x1
			for mt in c.get("monster_types", []):
				t |= int(TYPE_BITS.get(mt, 0))
		"spell":
			t = 0x2 | int(SPELL_BITS.get(c.get("spell_type", ""), 0))
		"trap":
			t = 0x4 | int(TRAP_BITS.get(c.get("trap_type", ""), 0))
	return {"code": code, "type": t, "level": int(c.get("level", 0)), "attack": int(c.get("atk", 0)),
		"defense": int(c.get("def", 0)), "attribute": int(ATTRIBUTES.get(c.get("attribute", ""), 0)),
		"race": int(RACES.get(c.get("race", ""), 0)), "setcodes": []}


## Script reader for OcgDuel.set_script_reader: "c<code>.lua" or a helper
## like "utility.lua". "" when not found.
func read_script(name: String) -> String:
	for root in _script_roots:
		for sub in ["", "goat/", "official/"]:
			var path := root.path_join(sub + name)
			if FileAccess.file_exists(path):
				return FileAccess.get_file_as_string(path)
	return ""


## A duel with readers wired and the base scripts loaded, or null.
func new_duel(seed: int, flags: int, lp := 8000, hand := 5, draw := 1) -> Object:
	if not ClassDB.class_exists("OcgDuel"):
		return null
	var d: Object = ClassDB.instantiate("OcgDuel")
	d.set_card_reader(read_card)
	d.set_script_reader(read_script)
	if d.create(seed, flags, lp, hand, draw) != 0:
		return null
	for f in ["constant.lua", "utility.lua"]:
		d.load_script(read_script(f), f)
	return d
