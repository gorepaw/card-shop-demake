class_name Banlists
extends RefCounted
## Forbidden/Limited lists by in-game date.
##
## Source today: the WC2006 local pack's dated lists (2003-01 .. 2005-09).
## PROVISIONAL: dates are taken from the list names; the four unnamed lists
## (likely 2002) aren't used, so dates before 2003-01 have no restrictions.
## See docs/for-review.md: a curated historical snapshot should replace this.

const DATED := {
	"2003_01": "2003-01-01", "2003_09": "2003-09-01", "2004_03": "2004-03-01",
	"2004_09": "2004-09-01", "2005_03": "2005-03-01", "2005_09": "2005-09-01",
}
const MAX_COPIES := 3


## The list in force on `date`: {"id", "date", "limits": {card key: copies}}
## or an empty dict when none applies.
static func current(catalog: Node, date: String) -> Dictionary:
	var best: Dictionary = {}
	for l in catalog.banlists:
		if l["date"] != "" and l["date"] <= date and (best.is_empty() or l["date"] > best["date"]):
			best = l
	return best


## Copies allowed in a deck (0 forbidden .. 3 unlimited).
static func limit(catalog: Node, card_key: String, date: String) -> int:
	var l := current(catalog, date)
	if l.is_empty():
		return MAX_COPIES
	return int(l["limits"].get(card_key, MAX_COPIES))


## Card keys restricted by any known list: hindsight says they were strong.
static func ever_restricted(catalog: Node) -> Dictionary:
	var out := {}
	for l in catalog.banlists:
		for k in l["limits"]:
			if int(l["limits"][k]) < MAX_COPIES:
				out[k] = true
	return out


## Playability input for the market: -1 unrestricted, else 0/1/2.
static func market_limit(catalog: Node, card_key: String, date: String) -> int:
	var n := limit(catalog, card_key, date)
	return -1 if n >= MAX_COPIES else n
