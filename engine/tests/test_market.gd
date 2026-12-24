extends RefCounted
## Banlists by date, single prices, singles shoppers, sellers.

const ULTRA_DRAGON := "89631139"     # LOB ultra rare, vanilla 3000 ATK
const LIMITED_SPELL := "55144522"    # limited from the first dated list
const COMMON_VANILLA := "91152256"   # LOB common


func run(t) -> void:
	var p: Node = t.catalog
	if not t.needs_local():
		return
	t.check("no list before 2003", Banlists.current(p, "2002-06-01").is_empty())
	t.check("spell limited in 2004", Banlists.limit(p, LIMITED_SPELL, "2004-06-01") == 1)

	var st := ShopState.new()
	st.day = 2
	var m := st.market
	var ultra := {"set": "sets:LOB", "card": ULTRA_DRAGON, "rarity": "ultra"}
	var common := {"set": "sets:LOB", "card": COMMON_VANILLA, "rarity": "common"}
	var launch := m.price(p, ultra, "1st", "nm", "2002-03-09")
	t.check("ultra > 10x common", launch > m.price(p, common, "unl", "nm", "2002-03-09") * 10)
	t.check("1st NM at launch > unlimited HP later", launch > m.price(p, ultra, "unl", "hp", "2002-09-01"))
	var spell := {"set": "sets:LOB", "card": LIMITED_SPELL, "rarity": "rare"}
	t.check("limited status raises price",
		m.price(p, spell, "unl", "nm", "2004-06-01", Banlists.market_limit(p, LIMITED_SPELL, "2004-06-01"))
		> m.price(p, spell, "unl", "nm", "2002-12-01", Banlists.market_limit(p, LIMITED_SPELL, "2002-12-01")))

	Inventory.add(st.inventory.sealed, "sets:LOB|1st", 5)
	for i in 5:
		st.inventory.open_sealed("sets:LOB|1st", p, t.rng)
	t.check("45 singles", Inventory.total(st.inventory.singles) == 45)
	var buys := 0
	for i in 200:
		if Economy.decide_single(st, p, t.rng)["action"] == "buy":
			buys += 1
	t.check("fair markup sells (%d/200)" % buys, buys > 60)
	st.singles_markup = 200
	buys = 0
	for i in 200:
		if Economy.decide_single(st, p, t.rng)["action"] == "buy":
			buys += 1
	t.check("double markup mostly doesn't (%d/200)" % buys, buys < 40)

	st.day = 30
	var cards := Economy.seller_cards(st, p, t.rng)
	t.check("seller brings 3-8 cards", cards.size() >= 3 and cards.size() <= 8)
	# traders: a card from the case for some of theirs, about equal value
	Inventory.add(st.inventory.singles, Inventory.single_key("sets:LOB", ULTRA_DRAGON, "ultra", "1st", "nm"), 1)
	var deals := 0
	var fair := true
	var trng := RandomNumberGenerator.new()
	trng.seed = 11
	for i in 30:
		var tp := Economy.trade_plan(st, p, trng)
		if tp.is_empty():
			continue
		deals += 1
		fair = fair and st.inventory.singles.has(tp["want"]) and tp["cards"].size() >= 1 and tp["cards"].size() <= 4 \
			and tp["value"] == Economy.cards_value(st, p, tp["cards"]) \
			and tp["value"] + tp["cash"] <= tp["want_value"] * Economy.TRADE_OFFER.y * 1.15 + 1 \
			and tp["value"] + tp["cash"] >= tp["want_value"] * Economy.TRADE_OFFER.x - 1 and tp["cash"] <= tp["value"] + 1
	t.check("traders make offers (%d/30)" % deals, deals >= 5)
	t.check("trade offers priced fairly", fair)
	t.check("offers ordered", Economy.accept_chance(30) < Economy.accept_chance(50) and Economy.accept_chance(50) < Economy.accept_chance(70))
	m.nudge(ULTRA_DRAGON, 1.5)
	var rt := ShopState.from_dict(JSON.parse_string(JSON.stringify(st.to_dict())))
	t.check("round-trip market + markup", rt.singles_markup == 200 and is_equal_approx(rt.market.card_trend(ULTRA_DRAGON), m.card_trend(ULTRA_DRAGON)))
