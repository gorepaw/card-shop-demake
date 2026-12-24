class_name ShopState
extends RefCounted
## All persistent shop data. Pure data + invariant-keeping mutations; no nodes.
## Money is in cents.

const SAVE_VERSION := 2
const START_DATE := "2002-03-04"          # the week Legend of Blue Eyes hits shelves
const SHELF_CAPACITY := 12
const PACINGS := ["month_per_week", "real_days"]
const DIFFICULTIES := ["cozy", "hard"]

var day := 0                               # days played since START_DATE
var pacing := "month_per_week"
var difficulty := "cozy"
var cash := 30000
var daily_rent := 2500
var reputation := 50.0                     # 0..100, drives foot traffic
var inventory := Inventory.new()
var market := Market.new()
var singles_markup := 100                  # percent of market value charged for singles
var shelves: Array = []                    # [{ "product": sealed key or "", "count": int, "price": cents }]
var staff: Array[String] = []              # hired roles (Growth.STAFF keys)
var staff_days := {}                       # role -> days worked (skill)
var upgrades: Array[String] = []           # bought renovations (Growth.UPGRADES ids)
var event_tonight := {}                    # {"kind": "locals"|"sealed"|"sanctioned", "fee", "product"} or {}
var event_fee := 500                       # last locals entry fee, remembered
var regulars := {}                         # regular id -> record (see Regulars)
var preorders := {}                        # product uid -> boxes paid for, delivered on release
var meta := {"local": "", "national": "", "sanctioned_month": ""}   # winning archetypes; month of the last sanctioned event
var today := {}
var history: Array = []


func _init(shelf_count := 4) -> void:
	for i in shelf_count:
		shelves.append(_empty_shelf())
	reset_today()


static func _empty_shelf() -> Dictionary:
	return {"product": "", "count": 0, "price": 0}


## In-game date. month_per_week: each week is a month (days fall on the
## 1st, 5th, 9th ... 25th). real_days: one calendar day per day.
func date() -> String:
	return date_for(day)


func date_for(d: int) -> String:
	if pacing == "real_days":
		return GameDate.add_days(START_DATE, d)
	var month_start := GameDate.add_months(START_DATE.substr(0, 8) + "01", d / 7)
	return month_start.substr(0, 8) + "%02d" % (1 + (d % 7) * 4)


func reset_today() -> void:
	today = {
		"visitors": 0, "packs_sold": 0, "revenue": 0, "spent": 0,
		"left_empty": 0, "left_pricey": 0, "left_browsing": 0, "left_waiting": 0, "best_pull": "",
		"singles_sold": 0, "cards_bought": 0, "trades": 0, "wages": 0, "rent": 0, "regulars": [],
	}


## Buys one wholesale box/case of a product. Returns false if cash is short.
func order_box(product_uid: String, product: Dictionary) -> bool:
	var cost := Distributor.box_cost(product)
	if cost > cash and not on_credit():
		return false
	cash -= cost
	today["spent"] += cost
	var edition := Distributor.edition_for(product, date())
	Inventory.add(inventory.sealed, Inventory.sealed_key(product_uid, edition), Distributor.box_size(product))
	return true


## Fills shelf i from the backroom. A different product already on the shelf
## goes back to storage first. Returns units moved onto the shelf.
func stock_shelf(i: int, sealed_key: String, default_price: int) -> int:
	var s: Dictionary = shelves[i]
	if s["product"] != sealed_key:
		clear_shelf(i)
		s["product"] = sealed_key
		s["price"] = default_price
	var moved := Inventory.take(inventory.sealed, sealed_key, SHELF_CAPACITY - int(s["count"]))
	s["count"] += moved
	return moved


func clear_shelf(i: int) -> void:
	var s: Dictionary = shelves[i]
	if s["product"] != "":
		Inventory.add(inventory.sealed, s["product"], int(s["count"]))
	s.merge(_empty_shelf(), true)   # in place: callers may hold this dict


func set_price(i: int, price: int) -> void:
	shelves[i]["price"] = clampi(price, 5, 999995)


func take_from_shelf(i: int, qty: int) -> int:
	var s: Dictionary = shelves[i]
	var taken: int = mini(qty, int(s["count"]))
	s["count"] -= taken
	return taken


func record_sale(qty: int, price: int) -> void:
	cash += qty * price
	today["packs_sold"] += qty
	today["revenue"] += qty * price


func record_single_sale(price: int) -> void:
	cash += price
	today["singles_sold"] += 1
	today["revenue"] += price


func record_buy(cost: int, cards: int) -> void:
	cash -= cost
	today["spent"] += cost
	today["cards_bought"] += cards


## Cozy safety net: with no sealed stock anywhere and no cash for a box, the
## distributor ships one box on credit.
func on_credit() -> bool:
	if difficulty != "cozy" or not inventory.sealed.is_empty():
		return false
	for s in shelves:
		if int(s["count"]) > 0:
			return false
	return true


## Boxes of an upcoming product the distributor will allocate to this shop.
func preorder_allocation() -> int:
	return 1 + int(reputation / 25.0)


func preorder(product_uid: String, product: Dictionary) -> bool:
	var cost := Distributor.box_cost(product)
	if cost > cash or int(preorders.get(product_uid, 0)) >= preorder_allocation():
		return false
	cash -= cost
	today["spent"] += cost
	preorders[product_uid] = int(preorders.get(product_uid, 0)) + 1
	return true


## Moves released pre-orders into the backroom (always 1st Edition).
## Returns {product uid: boxes} delivered.
func deliver_preorders(catalog: Node) -> Dictionary:
	var out := {}
	for uid in preorders.keys():
		var b: Dictionary = catalog.boosters.get(uid, {})
		if b.is_empty() or str(b.get("release_date", "")) > date():
			continue
		var boxes := int(preorders[uid])
		var edition := "unl" if str(b.get("product_type", "")) in ["tin", "promo"] else "1st"
		Inventory.add(inventory.sealed, Inventory.sealed_key(uid, edition), boxes * Distributor.box_size(b))
		out[uid] = boxes
		preorders.erase(uid)
	return out


func is_bankrupt() -> bool:
	return difficulty == "hard" and cash < 0


## Closes the day: pays rent and wages, updates reputation, archives stats.
func close_day() -> Dictionary:
	var wages := Growth.wages(self)
	var rent := 0 if difficulty == "cozy" and cash < 0 else daily_rent   # cozy: the landlord waits
	Growth.work_day(self)
	cash -= rent + wages
	today["spent"] += rent + wages
	today["rent"] = rent
	today["wages"] = wages
	var unhappy: int = int(today["left_empty"]) + int(today["left_pricey"]) + int(today["left_waiting"])
	var happy: int = int(today["visitors"]) - unhappy - int(today["left_browsing"])
	var delta: float = 0.6 * happy - 1.5 * float(today["left_empty"]) - 1.0 * float(today["left_pricey"]) \
		- 2.0 * float(today["left_waiting"])
	reputation = clampf(reputation + delta, 0.0, 100.0)
	var drift := RandomNumberGenerator.new()
	drift.seed = hash("regulars|%d" % day)
	Regulars.daily(self, drift)
	today["date"] = date()
	today["rep_delta"] = delta
	today["cash_end"] = cash
	var summary := today.duplicate()
	history.append(summary)
	event_tonight = {}
	day += 1
	reset_today()
	return summary


func to_dict() -> Dictionary:
	return {
		"version": SAVE_VERSION, "day": day, "pacing": pacing, "difficulty": difficulty,
		"cash": cash, "daily_rent": daily_rent, "reputation": reputation,
		"inventory": inventory.to_dict(), "shelves": shelves, "history": history,
		"market": market.to_dict(), "singles_markup": singles_markup,
		"staff": staff, "staff_days": staff_days, "upgrades": upgrades, "event_tonight": event_tonight, "event_fee": event_fee,
		"regulars": regulars, "preorders": preorders, "meta": meta,
	}


## Returns null for saves from an incompatible version.
static func from_dict(d: Dictionary) -> ShopState:
	if int(d.get("version", 0)) != SAVE_VERSION:
		return null
	var saved: Array = d.get("shelves", [])
	var s := ShopState.new(maxi(saved.size(), 1))
	s.day = int(d.get("day", 0))
	s.pacing = str(d.get("pacing", "month_per_week"))
	s.difficulty = str(d.get("difficulty", "cozy"))
	s.cash = int(d.get("cash", 30000))
	s.daily_rent = int(d.get("daily_rent", 2500))
	s.reputation = float(d.get("reputation", 50.0))
	s.inventory = Inventory.from_dict(d.get("inventory", {}))
	s.market = Market.from_dict(d.get("market", {}))
	s.singles_markup = int(d.get("singles_markup", 100))
	s.staff.assign(d.get("staff", []).map(func(x): return str(x)))
	s.upgrades.assign(d.get("upgrades", []).map(func(x): return str(x)))
	var sd: Dictionary = d.get("staff_days", {})
	for role in sd:
		s.staff_days[role] = int(sd[role])
	s.event_tonight = d.get("event_tonight", {})
	s.event_fee = int(d.get("event_fee", 500))
	var pre: Dictionary = d.get("preorders", {})
	for uid in pre:
		s.preorders[uid] = int(pre[uid])
	var m: Dictionary = d.get("meta", {})
	s.meta = {"local": str(m.get("local", "")), "national": str(m.get("national", "")),
		"sanctioned_month": str(m.get("sanctioned_month", ""))}
	var regs: Dictionary = d.get("regulars", {})
	for id in regs:
		var r: Dictionary = regs[id].duplicate()
		r["loyalty"] = float(r.get("loyalty", 30.0))
		r["visits"] = int(r.get("visits", 0))
		r["wish"] = str(r.get("wish", ""))
		if r.has("variant"):
			r["variant"] = int(r["variant"])
		s.regulars[id] = r
	for i in saved.size():
		s.shelves[i] = {
			"product": str(saved[i].get("product", "")),
			"count": int(saved[i].get("count", 0)),
			"price": int(saved[i].get("price", 0)),
		}
	s.history = d.get("history", [])
	return s
