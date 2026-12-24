class_name Ante
extends RefCounted
## Customer duels are played for ante: each side puts up a random card from
## their deck and the winner takes both. Your ante leaves your deck bucket
## when you lose; theirs goes into your singles case when you win.

## A random copy from your deck (single key), or "" if the deck is empty.
static func pick_mine(state: ShopState, rng: RandomNumberGenerator) -> String:
	var keys: Array = state.inventory.deck.keys()
	var total := 0
	for k in keys:
		total += int(state.inventory.deck[k])
	if total <= 0:
		return ""
	var roll := rng.randi_range(1, total)
	for k in keys:
		roll -= int(state.inventory.deck[k])
		if roll <= 0:
			return k
	return keys[-1]


## A random card from the opponent's deck as a single key: its most common
## printing out by `date`, played-in. "" if none fits.
static func pick_theirs(catalog: Node, deck: Dictionary, date: String, rng: RandomNumberGenerator) -> String:
	var main: Array = deck.get("main", [])
	for attempt in 10:
		if main.is_empty():
			return ""
		var key := str(main[rng.randi_range(0, main.size() - 1)])
		var best := {}
		for pk in catalog.printings:
			var pr: Dictionary = catalog.printings[pk]
			if pr["card"] != key:
				continue
			var rel := str(catalog.boosters.get(pr["set"], {}).get("release_date", ""))
			if rel == "" or rel > date:
				continue
			if best.is_empty() or Economy.RARITY_RANK.get(pr["rarity"], 0) < Economy.RARITY_RANK.get(best["rarity"], 0):
				best = pr
		if not best.is_empty():
			return Inventory.single_key(best["set"], key, best["rarity"], "unl", "lp")
	return ""


## Hands the antes over. winner: 0 you, 1 them, else a draw. Returns what
## happened: "won", "lost" or "".
static func settle(state: ShopState, mine: String, theirs: String, winner: int) -> String:
	if winner == 0 and theirs != "":
		Inventory.add(state.inventory.singles, theirs, 1)
		return "won"
	if winner == 1 and mine != "" and Inventory.count(state.inventory.deck, mine) > 0:
		Inventory.take(state.inventory.deck, mine, 1)
		return "lost"
	return ""
