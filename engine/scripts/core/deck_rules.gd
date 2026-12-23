class_name DeckRules
extends RefCounted
## Deck legality for the shop's fixed ruleset: 40-60 main deck cards, up to
## 15 fusion monsters in the extra deck, at most 3 copies of a card across all
## printings, fewer if the banlist in force on the date says so.
##
## The player's deck is the inventory's `deck` bucket (printing keys -> count),
## so every copy is a physical card the shop owns.

const MAIN_MIN := 40
const MAIN_MAX := 60
const EXTRA_MAX := 15
const KIND_ORDER := {"monster": 0, "spell": 1, "trap": 2}


static func is_extra(card: Dictionary) -> bool:
	return card.get("kind", "") == "monster" and "fusion" in card.get("monster_types", [])


## Copies per card key, summed over printings, editions and conditions.
static func copies(bucket: Dictionary) -> Dictionary:
	var out := {}
	for key in bucket:
		var card_key: String = Inventory.parse_single(key)["card"]
		out[card_key] = int(out.get(card_key, 0)) + int(bucket[key])
	return out


## {"main": int, "extra": int, "problems": [String], "ok": bool}.
## Problems name cards by key; the UI turns keys into names.
static func check(catalog: Node, bucket: Dictionary, date: String) -> Dictionary:
	var main := 0
	var extra := 0
	var problems: Array[String] = []
	var counts := copies(bucket)
	for card_key in counts:
		var n: int = counts[card_key]
		if is_extra(catalog.cards.get(card_key, {})):
			extra += n
		else:
			main += n
		var allowed := Banlists.limit(catalog, card_key, date)
		if n > allowed:
			problems.append("%s|%d|%d" % [card_key, n, allowed])
	return {"main": main, "extra": extra, "problems": problems,
		"ok": problems.is_empty() and main >= MAIN_MIN and main <= MAIN_MAX and extra <= EXTRA_MAX}


## Deck keys sorted for display: main deck by kind then name, extra deck last.
static func sorted_keys(catalog: Node, bucket: Dictionary) -> Array:
	var keys := bucket.keys()
	keys.sort_custom(func(a, b): return _sort_tuple(catalog, a) < _sort_tuple(catalog, b))
	return keys


static func _sort_tuple(catalog: Node, key: String) -> String:
	var card: Dictionary = catalog.cards.get(Inventory.parse_single(key)["card"], {})
	var group := 3 if is_extra(card) else int(KIND_ORDER.get(card.get("kind", ""), 2))
	return "%d %s %s" % [group, str(card.get("name", "?")).to_lower(), key]
