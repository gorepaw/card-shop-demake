class_name Inventory
extends RefCounted
## Everything the shop owns. Shop stock is also the player's card pool: cards
## moved into `deck` are still owned but not for sale.
##
##   sealed   "product uid|edition"                         -> count (backroom)
##   singles  "set uid|card key|rarity|edition|condition"   -> count (for sale)
##   deck     same keys as singles                          -> count (player's)

const EDITIONS := ["1st", "unl"]
const CONDITIONS := ["nm", "lp", "mp", "hp", "dmg"]
const CONDITION_NAMES := {"nm": "Near Mint", "lp": "Lightly Played", "mp": "Moderately Played", "hp": "Heavily Played", "dmg": "Damaged"}
const CONDITION_VALUE := {"nm": 1.0, "lp": 0.85, "mp": 0.65, "hp": 0.45, "dmg": 0.25}

var sealed := {}
var singles := {}
var deck := {}


static func sealed_key(product_uid: String, edition: String) -> String:
	return "%s|%s" % [product_uid, edition]


static func split_sealed(key: String) -> Array:
	var i := key.rfind("|")
	return [key.substr(0, i), key.substr(i + 1)]


static func single_key(set_uid: String, card_key: String, rarity: String, edition: String, condition: String) -> String:
	return "|".join([set_uid, card_key, rarity, edition, condition])


static func parse_single(key: String) -> Dictionary:
	var p := key.split("|")
	return {"set": p[0], "card": p[1], "rarity": p[2], "edition": p[3], "condition": p[4]}


static func count(bucket: Dictionary, key: String) -> int:
	return int(bucket.get(key, 0))


static func add(bucket: Dictionary, key: String, n: int) -> void:
	if n <= 0:
		return
	bucket[key] = count(bucket, key) + n


## Removes up to n; returns how many were removed.
static func take(bucket: Dictionary, key: String, n: int) -> int:
	var got := mini(n, count(bucket, key))
	if got <= 0:
		return 0
	if count(bucket, key) == got:
		bucket.erase(key)
	else:
		bucket[key] = count(bucket, key) - got
	return got


static func total(bucket: Dictionary) -> int:
	var t := 0
	for k in bucket:
		t += int(bucket[k])
	return t


## Freshly opened cards: mostly mint, the occasional factory flaw.
static func roll_condition(rng: RandomNumberGenerator) -> String:
	var r := rng.randf()
	return "nm" if r < 0.92 else ("lp" if r < 0.99 else "mp")


## Opens one sealed unit (pack or deck) from the backroom into singles.
## Returns the pulled printings with "edition" and "condition" added, or [].
func open_sealed(key: String, catalog: Node, rng: RandomNumberGenerator) -> Array[Dictionary]:
	var parts := split_sealed(key)
	if Accessories.is_accessory(catalog.boosters.get(parts[0], {})) or take(sealed, key, 1) == 0:
		return []
	var pulls: Array[Dictionary] = catalog.open_booster(parts[0])
	for p in pulls:
		p["edition"] = parts[1]
		p["condition"] = roll_condition(rng)
		add(singles, single_key(p["set"], p["card"]["key"], p["rarity"], parts[1], p["condition"]), 1)
	return pulls


func move_to_deck(key: String, n := 1) -> int:
	var got := take(singles, key, n)
	add(deck, key, got)
	return got


func move_to_singles(key: String, n := 1) -> int:
	var got := take(deck, key, n)
	add(singles, key, got)
	return got


func to_dict() -> Dictionary:
	return {"sealed": sealed, "singles": singles, "deck": deck}


static func from_dict(d: Dictionary) -> Inventory:
	var inv := Inventory.new()
	for bucket in ["sealed", "singles", "deck"]:
		var src: Dictionary = d.get(bucket, {})
		var dst: Dictionary = inv.get(bucket)
		for k in src:
			dst[k] = int(src[k])
	return inv
