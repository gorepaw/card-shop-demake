class_name Archetypes
extends RefCounted
## Deck archetypes, defined only by game mechanics: monster type, attribute,
## card type and effect categories. No card or archetype names live here;
## which cards fit is worked out from the local card data at runtime.
##
## An archetype is viable once enough playable matching cards are out by the
## in-game date (VIABLE_MIN). Regulars prefer a few archetypes and play the
## first viable one; crowd duelists get a random viable one.
##
## Effect categories are the card database's search bits (the deck editor's
## categories, strings 1100+bit), carried in engine data as "category". With
## no engine data, category archetypes simply never become viable.

const VIABLE_MIN := 12
## Pick-weight multiplier for a card that fits the archetype.
const BOOST := 10.0

## Category bits (deck-editor layout).
const C_DESTROY_MONSTER := 1 << 0
const C_DESTROY_ST := 1 << 1
const C_DISCARD := 1 << 3
const C_BANISH := 1 << 7
const C_ATKDEF := 1 << 10
const C_POSITION := 1 << 12
const C_PIERCE := 1 << 13
const C_DIRECT := 1 << 14
const C_NEGATE_ACT := 1 << 16
const C_NEGATE_EFF := 1 << 17
const C_DAMAGE := 1 << 18
const C_RECOVER := 1 << 19
const C_SPSUMMON := 1 << 20
const C_GAMBLE := 1 << 29
const C_CONTROL := 1 << 30

## id -> {label, races, attributes, types (monster_types), cats (any bit),
##        st_cats (category bits that make a spell/trap fit), min_def}
## A monster fits on race OR attribute OR type OR category; a spell/trap fits
## on st_cats (or cats when st_cats is absent).
const ALL := {
	"dragon": {"label": "Dragon", "races": ["dragon"]},
	"warrior": {"label": "Warrior", "races": ["warrior", "beast_warrior"]},
	"spellcaster": {"label": "Spellcaster", "races": ["spellcaster"]},
	"fiend": {"label": "Fiend", "races": ["fiend"]},
	"zombie": {"label": "Zombie", "races": ["zombie"], "st_cats": C_SPSUMMON},
	"machine": {"label": "Machine", "races": ["machine"]},
	"beast": {"label": "Beast", "races": ["beast", "winged_beast", "dinosaur"]},
	"insect": {"label": "Bug", "races": ["insect", "plant"]},
	"fairy": {"label": "Fairy", "races": ["fairy"], "st_cats": C_RECOVER},
	"sea": {"label": "Water", "races": ["aqua", "fish", "sea_serpent"], "attributes": ["water"]},
	"fire": {"label": "Fire", "races": ["pyro"], "attributes": ["fire"], "st_cats": C_DAMAGE},
	"burn": {"label": "Burn", "cats": C_DAMAGE},
	"stall": {"label": "Wall", "cats": C_RECOVER | C_NEGATE_ACT | C_POSITION, "min_def": 2000},
	"control": {"label": "Control", "cats": C_DESTROY_MONSTER | C_DESTROY_ST | C_CONTROL | C_NEGATE_EFF},
	"flip": {"label": "Flip", "types": ["flip"], "st_cats": C_POSITION},
	"gamble": {"label": "Luck", "cats": C_GAMBLE},
	"beatdown": {"label": "Beatdown", "cats": C_ATKDEF | C_PIERCE | C_DIRECT, "min_atk": 1800},
}

static var _cats := {}
static var _cats_loaded := false
static var _counts := {}            # "date|id" -> count
static var _strength := {}          # "date|id" -> strength

## How much a duelist's skill counts when picking a tournament winner.
const SKILL := {"kid": 0.4, "casual": 1.0, "collector": 1.0, "competitive": 2.5, "rival": 3.0}
## Chance a crowd duelist copies the local meta deck.
const COPYCAT := 0.35


static func ids() -> Array:
	var out := ALL.keys()
	out.sort()
	return out


static func label(id: String) -> String:
	return str(ALL.get(id, {}).get("label", "Mixed"))


## A card's category bits, from engine data when present.
static func category(key: String) -> int:
	if not _cats_loaded:
		_cats_loaded = true
		var repo := ProjectSettings.globalize_path("res://").path_join("..").simplify_path()
		for path in ["res://engine-data/engine_cards.json", repo.path_join("engine-data/engine_cards.json")]:
			if FileAccess.file_exists(path):
				var d = JSON.parse_string(FileAccess.get_file_as_string(path))
				if d is Dictionary:
					var cards: Dictionary = d.get("cards", {})
					for k in cards:
						var bits := int(cards[k].get("category", 0))
						if bits != 0:
							_cats[k] = bits
				break
	return int(_cats.get(key, 0))


## Does a catalog card fit the archetype?
static func fits(id: String, c: Dictionary) -> bool:
	var a: Dictionary = ALL.get(id, {})
	if a.is_empty() or c.is_empty():
		return false
	var cats := category(str(int(c.get("passcode", 0))))
	if c.get("kind") == "monster":
		if c.get("race", "") in a.get("races", []) or c.get("attribute", "") in a.get("attributes", []):
			return true
		for t in a.get("types", []):
			if t in c.get("monster_types", []):
				return true
		if a.has("min_def") and int(c.get("def", 0)) >= int(a["min_def"]):
			return true
		if a.has("min_atk") and int(c.get("atk", 0)) >= int(a["min_atk"]) and int(c.get("level", 0)) <= 4:
			return true
		return cats & int(a.get("cats", 0)) != 0
	return cats & int(a.get("st_cats", a.get("cats", 0))) != 0


## Matching monsters out by `date` that an opponent can play.
static func count(catalog: Node, id: String, date: String) -> int:
	var memo := "%s|%s" % [date, id]
	if _counts.has(memo):
		return _counts[memo]
	var n := 0
	var monsters_only: bool = ALL.get(id, {}).has("races") or ALL.get(id, {}).has("types")
	for k in Events.released_cards(catalog, date):
		var c: Dictionary = catalog.cards[k]
		if not k.is_valid_int() or not DeckBuilder._playable(c):
			continue
		if monsters_only and c.get("kind") != "monster":
			continue
		if fits(id, c):
			n += 1
	_counts[memo] = n
	return n


static func viable(catalog: Node, date: String) -> Array:
	return ids().filter(func(id): return count(catalog, id, date) >= VIABLE_MIN)


## A random viable archetype, or "" when none is (very early dates).
static func random(catalog: Node, date: String, rng: RandomNumberGenerator) -> String:
	var v := viable(catalog, date)
	return v[rng.randi_range(0, v.size() - 1)] if not v.is_empty() else ""


## The first of `prefs` that's viable by `date`, else "".
static func first_viable(catalog: Node, date: String, prefs: Array) -> String:
	for id in prefs:
		if count(catalog, id, date) >= VIABLE_MIN:
			return id
	return ""


## The `n` strongest cards out by `date` that fit, strongest first: what a
## competitive player of the archetype would chase.
static func best(catalog: Node, id: String, date: String, n: int) -> Array:
	var restricted := Banlists.ever_restricted(catalog)
	var keys := Events.released_cards(catalog, date).filter(
		func(k): return k.is_valid_int() and fits(id, catalog.cards[k]))
	var power := {}
	for k in keys:
		power[k] = Events.power(catalog, k, date, restricted)
	keys.sort_custom(func(a, b): return power[a] > power[b])
	return keys.slice(0, n)


## How strong the archetype's best cards are by `date` (sum of the top ten
## cards' power).
static func strength(catalog: Node, id: String, date: String) -> float:
	var memo := "%s|%s" % [date, id]
	if not _strength.has(memo):
		var restricted := Banlists.ever_restricted(catalog)
		var total := 0.0
		for k in best(catalog, id, date, 10):
			total += Events.power(catalog, k, date, restricted)
		_strength[memo] = total
	return _strength[memo]


## Who takes a tournament: entrants are {archetype, tier}; odds follow skill
## and the deck's strength. Returns the winning archetype ("" if none).
static func winner(catalog: Node, date: String, entrants: Array, rng: RandomNumberGenerator) -> String:
	var total := 0.0
	var weights := []
	for e in entrants:
		var id: String = e.get("archetype", "")
		var w := 0.0 if id == "" else float(SKILL.get(e.get("tier", "casual"), 1.0)) * strength(catalog, id, date)
		weights.append(w)
		total += w
	if total <= 0.0:
		return ""
	var r := rng.randf() * total
	for i in entrants.size():
		r -= weights[i]
		if r <= 0.0 and weights[i] > 0.0:
			return entrants[i]["archetype"]
	return ""


## A crowd duelist's deck: sometimes a copy of the local meta, else random.
static func crowd(catalog: Node, date: String, local_meta: String, rng: RandomNumberGenerator) -> String:
	if local_meta != "" and rng.randf() < COPYCAT and count(catalog, local_meta, date) >= VIABLE_MIN:
		return local_meta
	return random(catalog, date, rng)
