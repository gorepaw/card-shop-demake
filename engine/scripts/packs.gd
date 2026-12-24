extends Node
## Loads every pack and merges them into one catalog. The game never touches
## ROMs or raw third-party data: only packs (see docs/pack-format.md).
##
## Catalog model:
##   cards      canonical cards, one per real card. Key = passcode as a string,
##              or "name:<normalized name>" for cards without one. Packs are
##              merged in descending priority: the highest-priority source
##              defines a card, lower ones only fill missing fields and add art.
##   boosters   "pack:booster" -> booster, with `cards` resolved to card keys and
##              `rarities` (card key -> rarity within this set).
##   printings  "booster uid|card key|rarity" -> {set, card, rarity, number}. Edition and
##              condition are per-copy inventory attributes layered on top.

const SUPPORTED_FORMAT := 1
const RARITIES := ["common", "rare", "super", "ultra", "secret"]

var packs: Array[Dictionary] = []      # pack.json contents, highest priority first
var cards: Dictionary = {}             # card key -> canonical card
var boosters: Dictionary = {}          # "pack:booster" -> booster
var printings: Dictionary = {}         # printing key -> {set, card, rarity}
var alias: Dictionary = {}             # "pack:card id" -> card key
var banlists: Array = []               # [{id, date, limits: {card key: copies}}]

var _by_name: Dictionary = {}          # normalized name -> card key
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	reload()


## Repo checkout: <repo>/packs. Exported build: <exe dir>/packs.
func packs_dir() -> String:
	if OS.has_feature("editor"):
		return ProjectSettings.globalize_path("res://").path_join("../packs").simplify_path()
	return OS.get_executable_path().get_base_dir().path_join("packs")


## Where the in-game importer writes packs built from the player's dumps.
const USER_PACKS := "user://packs"


static func normalize_name(n: String) -> String:
	var out := ""
	for ch in n.to_lower():
		if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9"):
			out += ch
	return out


## Folders that may hold a pack: <packs>/<id>, <packs>/local/<id> (Python
## importer), res://packs/<id> (bundled into exports) and user://packs/<id>
## (in-game importer). Missing roots are skipped: web and Android builds have
## no folder next to the executable.
func _candidates() -> PackedStringArray:
	var out: PackedStringArray = []
	for root in [packs_dir(), packs_dir().path_join("local"), "res://packs", USER_PACKS]:
		var dir := DirAccess.open(root)
		if dir == null:
			continue
		for sub in dir.get_directories():
			out.append(root.path_join(sub))
	return out


func reload() -> void:
	packs.clear()
	cards.clear()
	boosters.clear()
	printings.clear()
	alias.clear()
	banlists.clear()
	_by_name.clear()

	var candidates := _candidates()
	if candidates.is_empty():
		push_warning("Packs: no pack folders found")

	var found: Array[Dictionary] = []
	for path in candidates:
		var meta = _read_json(path.path_join("pack.json"))
		if meta is Dictionary and int(meta.get("format", 0)) == SUPPORTED_FORMAT:
			if found.any(func(m): return m.get("id") == meta.get("id")):
				continue   # same pack in two places: the first one found wins
			meta["_path"] = path
			found.append(meta)
		elif meta != null:
			push_warning("Packs: skipping %s (unsupported format)" % path)
	found.sort_custom(func(a, b): return int(a.get("priority", 0)) > int(b.get("priority", 0)))

	for meta in found:
		_load_cards(meta)
		packs.append(meta)
	for meta in found:
		_load_boosters(meta)
		_load_banlists(meta)
	Accessories.register(self)


func _load_cards(meta: Dictionary) -> void:
	var pid: String = meta["id"]
	var path: String = meta["_path"]
	var data = _read_json(path.path_join("cards.json"))
	if not data is Dictionary:
		return
	for c in data.get("cards", []):
		var norm := normalize_name(str(c.get("name", "")))
		var key := ""
		if c.get("passcode") != null:
			key = str(int(c["passcode"]))
		if key == "" or not cards.has(key):
			# Join by name when there's no passcode, or when a higher-priority
			# source knew this card only by name.
			var named: String = _by_name.get(norm, "")
			if named != "":
				key = named
		if key == "":
			key = "name:" + norm

		var art_path := ""
		if c.has("art"):
			art_path = path.path_join(c["art"])
		if cards.has(key):
			var canon: Dictionary = cards[key]
			for field in c:
				if not canon.has(field) or canon[field] == null or str(canon[field]) == "":
					canon[field] = c[field]
			if art_path != "":
				canon["art_paths"].append(art_path)
			canon["sources"].append(pid)
		else:
			var canon: Dictionary = c.duplicate(true)
			canon["key"] = key
			canon["art_paths"] = [art_path] if art_path != "" else []
			canon["sources"] = [pid]
			canon.erase("art")
			canon.erase("id")
			cards[key] = canon
			_by_name[norm] = key
		alias["%s:%s" % [pid, c["id"]]] = key


func _load_boosters(meta: Dictionary) -> void:
	var pid: String = meta["id"]
	var data = _read_json(meta["_path"].path_join("boosters.json"))
	if not data is Dictionary:
		return
	for b in data.get("boosters", []):
		var uid := "%s:%s" % [pid, b["id"]]
		# Normalize to a list of [local id, rarity, set number] entries.
		var entries: Array = []
		if b.has("printings"):
			entries = b["printings"]
		else:
			var local_ids: Array = b.get("cards", [])
			if local_ids.is_empty():  # whole pack
				for a in alias:
					if a.begins_with(pid + ":"):
						local_ids.append(a.trim_prefix(pid + ":"))
			var set_rarities: Dictionary = b.get("card_rarities", {})
			for local_id in local_ids:
				entries.append([local_id, set_rarities.get(local_id, ""), ""])

		var keys: Array[String] = []
		var rarities := {}
		var plist: Array[Dictionary] = []
		var seen := {}
		var missing := 0
		for e in entries:
			var key := _resolve(pid, str(e[0]))
			if key == "":
				missing += 1   # cut by design: no local data for it (docs/design.md)
				continue
			var rarity: String = str(e[1]) if e.size() > 1 and str(e[1]) != "" else str(cards[key].get("rarity", "common"))
			var pkey := "%s|%s|%s" % [uid, key, rarity]
			if seen.has(pkey):
				continue
			seen[pkey] = true
			if not rarities.has(key):
				keys.append(key)
				rarities[key] = rarity
			var number: String = str(e[2]) if e.size() > 2 else ""
			# fixed decks: copies of this card in the deck (structure decks run playsets)
			var count := int(b.get("copies", {}).get(str(e[0]), 1))
			plist.append({"card": key, "rarity": rarity, "number": number, "count": count})
			printings[pkey] = {"set": uid, "card": key, "rarity": rarity, "number": number}
		b["uid"] = uid
		b["pack"] = pid
		b["cards"] = keys
		b["rarities"] = rarities
		b["printing_list"] = plist
		b["missing_cards"] = missing   # printings whose card isn't in any loaded pack
		b.erase("card_rarities")
		b.erase("printings")
		boosters[uid] = b


func _load_banlists(meta: Dictionary) -> void:
	var pid: String = meta["id"]
	if pid != Banlists.SOURCE_PACK:
		return      # only the curated snapshot; dumps' own lists are ignored
	var data = _read_json(meta["_path"].path_join("banlists.json"))
	if not data is Dictionary:
		return
	for l in data.get("banlists", []):
		var limits := {}
		for local_id in l.get("limits", {}):
			var key := _resolve(pid, str(local_id))
			if key != "":
				limits[key] = int(l["limits"][local_id])
		var id := str(l.get("id", ""))
		banlists.append({"id": id, "date": str(l.get("date", "")), "limits": limits})


## Local card id -> canonical key: pack alias first, then a bare passcode.
func _resolve(pid: String, local_id: String) -> String:
	var key: String = alias.get("%s:%s" % [pid, local_id], "")
	if key == "" and cards.has(local_id):
		key = local_id
	return key


## Opens one product. Returns pulled printings:
## [{ "card": <canonical card dict>, "rarity": String, "set": uid, "number": String }]
## Fixed products (starter/structure decks) yield their full contents.
func open_booster(booster_uid: String) -> Array[Dictionary]:
	var b: Dictionary = boosters[booster_uid]
	var pulls: Array[Dictionary] = []
	if b.get("fixed", false):
		for p in b["printing_list"]:
			for i in int(p.get("count", 1)):
				pulls.append({"card": cards[p["card"]], "rarity": p["rarity"], "set": booster_uid, "number": p["number"]})
		return pulls
	var pool := _booster_pool(b)
	for slot in b.get("slots", []):
		for i in int(slot.get("count", 1)):
			var rarity: String = slot["pool"] if slot.has("pool") else _roll_weights(slot["weights"])
			var candidates: Array = pool.get(rarity, [])
			if candidates.is_empty():
				candidates = pool.get("common", [])  # fall back rather than give an empty slot
			if candidates.is_empty():
				continue
			var p: Dictionary = candidates[_rng.randi_range(0, candidates.size() - 1)]
			pulls.append({"card": cards[p["card"]], "rarity": p["rarity"], "set": booster_uid, "number": p["number"]})
	return pulls


func _booster_pool(b: Dictionary) -> Dictionary:
	var by_rarity := {}
	for p in b["printing_list"]:
		by_rarity.get_or_add(p["rarity"], []).append(p)
	return by_rarity


func _roll_weights(weights: Dictionary) -> String:
	var total := 0
	for w in weights.values():
		total += int(w)
	var roll := _rng.randi_range(1, total)
	for rarity in weights:
		roll -= int(weights[rarity])
		if roll <= 0:
			return rarity
	return "common"


func _read_json(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		return null
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	if parsed == null:
		push_error("Packs: invalid JSON in %s" % path)
	return parsed
