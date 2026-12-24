extends Node2D
## Shop scene controller. The player walks the floor in real time; menus,
## the card viewer and summaries pause the world.
##
## Day: 8:00 prep, door opens 9:00, closes 18:00, summary once everyone's out.

enum Phase { TITLE, DAY, SUMMARY, GAME_OVER }

const START_MIN := 8 * 60
const OPEN_MIN := 9 * 60
const CLOSE_MIN := 18 * 60
const LAST_SPAWN_MIN := 17 * 60 + 30
const MINUTE_SECONDS := 0.4          # real seconds per game minute (x4 holding R)
const PATIENCE_MIN := 45.0           # game minutes a customer waits in line
const PRICE_STEP := 25               # cents; x4 holding L
const OPEN_PACK_CHANCE := 0.35
const PACING_ITEMS := ["1 week = 1 month (~48 weeks)", "Real calendar days (~1,400 days)"]
const CASE_FRONT := Vector2(240, 158)
const TERMINAL_ITEMS := [
	["Order stock", "order"], ["Open a pack", "open"], ["Backroom", "backroom"],
	["Staff & renovation", "growth"], ["Events", "events"], ["Price guide", "guide"],
	["Pre-orders", "soon"], ["How to play", "help"], ["Options", "options"], ["Save game", "save"], ["Log off", "off"],
]
const RARITY_ABBR := {
	"common": "C", "short_print": "SP", "super_short_print": "SSP", "rare": "R", "super": "SR",
	"parallel": "PR", "ultra": "UR", "gold": "GR", "secret": "ScR", "ultimate": "UtR", "ghost": "GhR",
}

const WEB_PICKER_JS := """
(function () {
	var input = document.createElement('input');
	input.type = 'file';
	input.accept = '.gba';
	input.onchange = function () {
		var file = input.files[0];
		if (!file) return;
		var reader = new FileReader();
		reader.onload = function () {
			var bytes = new Uint8Array(reader.result), text = '';
			for (var i = 0; i < bytes.length; i += 0x8000)
				text += String.fromCharCode.apply(null, bytes.subarray(i, i + 0x8000));
			window.cardShopPicked(btoa(text));
		};
		reader.onerror = function () { window.cardShopPicked(''); };
		reader.readAsArrayBuffer(file);
	};
	input.click();
})();
"""

var phase := Phase.TITLE
var minute := float(START_MIN)
var spawn_minutes: Array[float] = []
var regular_spawns: Array = []          # [[minute, regular id], ...] soonest first

var world: Node2D
var layout: Dictionary
var stations: Array[Dictionary]
var player: Player
var customers: Array[Customer] = []
var queue: Array[Customer] = []

var hud: Label
var hint: Label
var menu: MenuList
var card_view: CardView
var duel_field: DuelField
var duel_screen: DuelScreen
var info_panel: PanelContainer
var info_label: Label

var _mode := ""
var _ctx := 0
var _ticker := ""
var _ticker_time := 0.0
var _after_view: Callable           # where the card viewer returns to
var _list_keys: Array = []          # keys behind the current list menu
var _seller: Customer               # customer whose cards are on the buylist
var _clerk: Customer                # staff sprite behind the counter, if hired
var _clerk_timer := 0.0
var _stock_timer := 0.0
var _growth_ids: Array = []         # staff role or upgrade id per growth menu row
var _dev_speed := 1.0               # --speed=<x>
var _guide_uid := ""                # set shown in the price guide
var _title_ids: Array = []          # action id per title menu row
var _guide_rows: Array = []         # [price, printing] behind the price guide list
var _options_ids: Array[String] = []  # rows of the options menu
var _web_pick_cb: JavaScriptObject   # keeps the web picker's callback alive
var _auto_days := 0                 # --auto-days=<n>


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("debug_target")
	add_to_group("report_context")
	world = Node2D.new()
	world.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(world)
	layout = ShopLayout.build(world)
	stations = ShopLayout.stations()
	for i in layout["shelves"].size():
		layout["shelves"][i].add_child(ShelfStock.new(i))

	player = Player.new()
	player.position = ShopLayout.PLAYER_START
	player.interacted.connect(_on_interact)
	layout["sorted"].add_child(player)
	var cam := Camera2D.new()
	cam.limit_left = 0
	cam.limit_top = 0
	cam.limit_right = int(ShopLayout.SIZE.x)
	cam.limit_bottom = int(ShopLayout.SIZE.y)
	player.add_child(cam)

	_build_ui()
	get_window().files_dropped.connect(_on_files_dropped)
	if Game.state == null:
		_show_title()
	else:
		_start_day()
	_dev_flags()


# ------------------------------------------------------------------ debug panel / reports

const DEBUG_SPEEDS := [1.0, 4.0, 10.0]


func debug_actions() -> Array:
	if Game.state == null:
		return []
	var a := []
	if _mode == "duel" and duel_screen.visible:
		a.append_array([["Win this duel", "duel_win"], ["Lose this duel", "duel_lose"]])
	a.append_array([
		["+$100", "cash100"], ["+$1,000", "cash1000"], ["Reputation +10", "rep_up"], ["Reputation -10", "rep_down"],
		["Speed x%s (cycle)" % str(_dev_speed), "speed"],
	])
	if phase == Phase.DAY and _mode != "duel":
		a.append_array([
			["Skip to closing", "close"], ["Customer walks in", "customer"], ["A regular walks in", "regular"],
			["Seller at the register", "seller"], ["Trader at the register", "trader"],
			["Free box of the newest set", "box"], ["Stock all shelves", "stock"], ["Open packs into the case", "fill"],
			["Practice duel now", "duel"],
		])
	if phase in [Phase.DAY, Phase.SUMMARY] and _mode != "duel":
		a.append_array([["Skip 1 day", "skip1"], ["Skip 7 days", "skip7"], ["Skip 30 days", "skip30"]])
	a.append_array([["Save to slot 1", "slot_save1"], ["Load slot 1", "slot_load1"],
		["Save to slot 2", "slot_save2"], ["Load slot 2", "slot_load2"]])
	return a


## Runs a debug action; returns a line for the panel.
func debug_run(id: String) -> String:
	var st: ShopState = Game.state
	match id:
		"duel_win", "duel_lose":
			Game.debug_panel.close()
			duel_screen.debug_end(0 if id == "duel_win" else 1)
			return ""
		"cash100", "cash1000":
			st.cash += 10000 if id == "cash100" else 100000
			return "Cash is now %s." % GameDate.money(st.cash)
		"rep_up", "rep_down":
			st.reputation = clampf(st.reputation + (10.0 if id == "rep_up" else -10.0), 0.0, 100.0)
			return "Reputation %.1f." % st.reputation
		"speed":
			_dev_speed = DEBUG_SPEEDS[(DEBUG_SPEEDS.find(_dev_speed) + 1) % DEBUG_SPEEDS.size()]
			return "Game speed x%s." % str(_dev_speed)
		"close":
			_clear_floor()
			minute = CLOSE_MIN
			Game.debug_panel.close()
			return ""
		"customer":
			_spawn_customer()
			return "A customer is coming in."
		"regular":
			var ids := Regulars.ids(st)
			if ids.is_empty():
				return "No regulars yet."
			var id_r: String = ids[Game.rng.randi() % ids.size()]
			_spawn_customer(id_r)
			return "%s is coming in." % Regulars.name(st, id_r)
		"seller":
			_debug_at_register({"kind": "seller", "action": "sell", "cards": Economy.seller_cards(st, Packs, Game.rng)})
			return "A seller is at the register."
		"trader":
			var trade := Economy.trade_plan(st, Packs, Game.rng)
			if trade.is_empty():
				return "No trade possible (the case needs cards worth trading for)."
			Inventory.take(st.inventory.singles, trade["want"], 1)
			var plan := {"kind": "trader", "action": "trade"}
			plan.merge(trade)
			_debug_at_register(plan)
			return "A trader is at the register."
		"box":
			var avail := Distributor.available(Packs, st.date())
			if avail.is_empty():
				return "Nothing is out yet."
			var uid: String = avail[-1]
			var b: Dictionary = Packs.boosters[uid]
			st.cash += Distributor.box_cost(b)
			st.order_box(uid, b)
			return "A box of %s is in the backroom." % b["name"]
		"stock":
			var n := 0
			for i in st.shelves.size():
				for key in st.inventory.sealed.keys():
					var moved := st.stock_shelf(i, key, _msrp(key))
					if moved > 0:
						n += moved
						break
			_sync_world()
			return "Stocked %d." % n
		"fill":
			var opened := 0
			for key in st.inventory.sealed.keys():
				for n in mini(6, Inventory.count(st.inventory.sealed, key)):
					st.inventory.open_sealed(key, Packs, Game.rng)
					opened += 1
			return "Opened %d packs into the case." % opened
		"duel":
			Game.debug_panel.close()
			var mine := DeckBuilder.from_inventory(Packs, st.inventory.deck)
			if not _deck_status()["ok"]:
				mine = DeckBuilder.build(Packs, st.date(), "competitive", Game.rng)
			_start_duel(mine)
			return ""
		"skip1", "skip7", "skip30":
			var days := int(id.trim_prefix("skip"))
			_debug_skip_days(days)
			return "Skipped %d days: now %s." % [days, GameDate.pretty(st.date())]
		"slot_save1", "slot_save2":
			var path := _debug_slot(id)
			if not Game.save_game():
				return "Save failed."
			DirAccess.copy_absolute(Game.save_path, path)
			return "Saved to slot %s." % id.right(1)
		"slot_load1", "slot_load2":
			var path := _debug_slot(id)
			if not FileAccess.file_exists(path):
				return "Slot %s is empty." % id.right(1)
			DirAccess.copy_absolute(path, Game.save_path)
			Game.debug_panel.close()
			_clear_floor()
			menu.hide()
			duel_screen.hide()
			_mode = ""
			if Game.load_game():
				_start_day()
			return ""
	return ""


static func _debug_slot(id: String) -> String:
	return "user://debug_slot_%s.json" % id.right(1)


## Puts a customer with this plan first in line at the register.
func _debug_at_register(plan: Dictionary) -> void:
	var c := Customer.new(Game.rng)
	c.position = ShopLayout.queue_spot(queue.size())
	layout["sorted"].add_child(c)
	customers.append(c)
	c.tree_exited.connect(func(): customers.erase(c))
	plan["in_line"] = true
	c.plan = plan
	queue.append(c)
	_reflow_queue()


## Empties the floor: no customers in the shop or due today.
func _clear_floor() -> void:
	for c in customers.duplicate():
		c.queue_free()
	customers.clear()
	queue.clear()
	spawn_minutes.clear()
	regular_spawns.clear()


## Lets days pass with the shop closed: the market, regulars and month-end
## nationals move on, rent and wages are paid, no events run.
func _debug_skip_days(days: int) -> void:
	_clear_floor()
	menu.hide()
	info_panel.hide()
	_mode = ""
	var st: ShopState = Game.state
	for i in days:
		st.event_tonight = {}
		st.market.nightly(Game.rng, [])
		if Events.is_month_end(st):
			Events.nationals(st, Packs, Game.rng)
		st.close_day()
	Game.save_game()
	_start_day()


## What a bug report should know about the shop.
func report_context() -> Dictionary:
	var ctx := {"phase": Phase.keys()[phase], "mode": _mode, "clock": "%02d:%02d" % [int(minute) / 60, int(minute) % 60],
		"customers": customers.size(), "in_line": queue.size(), "speed": _dev_speed, "hint": hint.text}
	if menu.visible:
		ctx["menu"] = {"title": menu.title, "items": Array(menu._items), "index": menu.index}
	if info_panel.visible:
		ctx["info_panel"] = info_label.text
	if duel_screen and duel_screen.visible:
		ctx["duel"] = duel_screen.report_context()
	return ctx


func _dev_flags() -> void:
	_dev_speed = maxf(Game.user_value("--speed=", "1").to_float(), 0.1)
	var import_path := Game.user_value("--import=")
	if import_path != "":
		await _import_file(import_path)
		print("cards after import: %d" % Packs.cards.size())
	_auto_days = Game.user_value("--auto-days=", "0").to_int()
	if Game.state == null:
		return
	if Game.has_user_flag("--stock-shelves"):
		for i in Game.state.shelves.size():
			for key in Game.state.inventory.sealed.keys():
				if Game.state.stock_shelf(i, key, _msrp(key)) > 0:
					break
	if Game.has_user_flag("--skip-to-open"):
		minute = OPEN_MIN
	if Game.has_user_flag("--renovate"):
		Game.state.cash += 200000
		for u in Growth.UPGRADES:
			Growth.buy(Game.state, u["id"])
		for role in Growth.STAFF_ORDER:
			if not Growth.has_staff(Game.state, role):
				Growth.toggle_staff(Game.state, role)
		_sync_world()
	if Game.user_value("--rep=") != "":
		Game.state.reputation = clampf(Game.user_value("--rep=").to_float(), 0.0, 100.0)
	if Game.has_user_flag("--growth"):
		_menu_growth()
	if Game.has_user_flag("--locals"):
		Game.state.event_tonight = {"kind": "locals", "fee": Game.state.event_fee}
	if Game.has_user_flag("--events"):
		_menu_events()
	if Game.has_user_flag("--guide"):
		_menu_guide_sets()
		_menu_guide(_list_keys[0])
	if Game.has_user_flag("--fill-case"):
		for key in Game.state.inventory.sealed.keys():
			for n in mini(6, Inventory.count(Game.state.inventory.sealed, key)):
				Game.state.inventory.open_sealed(key, Packs, Game.rng)
	if Game.has_user_flag("--case"):
		_menu_browse()
	if Game.has_user_flag("--deck"):
		var keys: Array = Game.state.inventory.singles.keys()
		for k in keys.slice(0, 30):
			Game.state.inventory.move_to_deck(k)
		_menu_deck()
	if Game.has_user_flag("--deck-add"):
		_menu_deck_add()
	if Game.has_user_flag("--field"):
		_show_field_preview()
	if Game.has_user_flag("--duel"):
		# dev: your deck if it's legal, else a generated one
		var mine := DeckBuilder.from_inventory(Packs, Game.state.inventory.deck)
		if not _deck_status()["ok"]:
			mine = DeckBuilder.build(Packs, Game.state.date(), "competitive", Game.rng)
		_start_duel(mine)
	if Game.has_user_flag("--buylist"):
		var c := Customer.new(Game.rng)
		c.position = ShopLayout.queue_spot(0)
		layout["sorted"].add_child(c)
		customers.append(c)
		c.tree_exited.connect(func(): customers.erase(c))
		c.plan = {"kind": "seller", "action": "sell", "in_line": true,
			"cards": Economy.seller_cards(Game.state, Packs, Game.rng)}
		queue.append(c)
		_menu_buylist(c)
	if Game.has_user_flag("--trade"):
		var trade := Economy.trade_plan(Game.state, Packs, Game.rng)
		if not trade.is_empty():
			var c := Customer.new(Game.rng)
			c.position = ShopLayout.queue_spot(0)
			layout["sorted"].add_child(c)
			customers.append(c)
			c.tree_exited.connect(func(): customers.erase(c))
			c.plan = {"kind": "trader", "action": "trade", "in_line": true}
			c.plan.merge(trade)
			Inventory.take(Game.state.inventory.singles, trade["want"], 1)
			queue.append(c)
			_menu_trade(c)
	if Game.has_user_flag("--open-pack"):
		var keys: Array = Game.state.inventory.sealed.keys()
		if not keys.is_empty():
			_open_pack(keys[0])
	elif Game.has_user_flag("--terminal"):
		_menu_order()
	elif Game.has_user_flag("--options"):
		_menu_options()


# ------------------------------------------------------------------ UI

func _build_ui() -> void:
	var layer := CanvasLayer.new()
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(layer)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = UITheme.get_theme()
	layer.add_child(root)

	var bar := ColorRect.new()
	bar.color = Color("201828e8")
	bar.size = Vector2(384, 11)
	root.add_child(bar)
	hud = Label.new()
	hud.position = Vector2(4, 1)
	hud.add_theme_color_override("font_color", UITheme.C_HUD)
	root.add_child(hud)

	duel_field = DuelField.new()
	duel_field.inspect.connect(_on_field_inspect)
	duel_field.closed.connect(func(): _menu_table(true))
	duel_field.hide()
	root.add_child(duel_field)
	duel_screen = DuelScreen.new()
	duel_screen.message.connect(say)
	duel_screen.inspect.connect(func(card):
		_view("CARD", [{"card": card, "rarity": "", "number": ""}], func():
			_mode = "duel"
			duel_screen.resume()))
	duel_screen.finished.connect(_on_duel_finished)
	duel_screen.hide()
	root.add_child(duel_screen)

	var foot := ColorRect.new()
	foot.color = Color("201828e8")
	foot.position = Vector2(0, 205)
	foot.size = Vector2(384, 11)
	root.add_child(foot)
	hint = Label.new()
	hint.position = Vector2(4, 206)
	root.add_child(hint)

	menu = MenuList.new()
	menu.position = Vector2(8, 16)
	menu.custom_minimum_size = Vector2(170, 0)
	menu.max_visible = 12
	menu.chosen.connect(_on_chosen)
	menu.cancelled.connect(_on_cancelled)
	menu.adjusted.connect(_on_adjusted)
	menu.hide()
	root.add_child(menu)

	card_view = CardView.new()
	card_view.position = Vector2(42, 30)
	card_view.closed.connect(_on_card_view_closed)
	card_view.hide()
	root.add_child(card_view)

	info_panel = PanelContainer.new()
	info_panel.position = Vector2(92, 24)
	info_panel.custom_minimum_size = Vector2(200, 0)
	info_label = Label.new()
	info_panel.add_child(info_label)
	info_panel.hide()
	root.add_child(info_panel)


func say(text: String) -> void:
	_ticker = text
	_ticker_time = 3.0


func _set_paused(p: bool) -> void:
	get_tree().paused = p
	Engine.time_scale = 1.0


func _update_hud() -> void:
	var st: ShopState = Game.state
	if st == null:
		hud.text = "CARD SHOP DEMAKE"
		return
	var m := int(minute)
	hud.text = "%s  %02d:%02d   %s   REP %d" % [GameDate.short(st.date()), m / 60, m % 60, GameDate.money(st.cash), int(st.reputation)]


func _update_hint(delta: float) -> void:
	_set_hint(delta)
	if Game.touch:
		hint.text = Game.keys(hint.text)


func _set_hint(delta: float) -> void:
	if _ticker_time > 0.0:
		_ticker_time -= delta
		hint.text = _ticker
		hint.add_theme_color_override("font_color", UITheme.C_HUD_GOLD)
		return
	hint.add_theme_color_override("font_color", UITheme.C_HUD)
	if duel_screen and duel_screen.visible:
		hint.text = duel_screen.status
		return
	if phase != Phase.DAY:
		hint.text = ""
		return
	var who := _customer_at(player.facing_point())
	var st := _station_at(player.facing_point())
	if who != null:
		var id: String = who.plan.get("regular", "")
		hint.text = "Customer  (Z: talk)" if id == "" else "%s, a regular (loyalty %d)  Z: talk" % [
			Regulars.name(Game.state, id), int(Regulars.record(Game.state, id)["loyalty"])]
	elif not st.is_empty():
		hint.text = _describe(st)
	elif minute < OPEN_MIN:
		hint.text = "Opening at 9:00. Stock the shelves!  Z: use  X: back  S: fast"
	elif minute >= CLOSE_MIN:
		hint.text = "Closed. Waiting for the last customers..."
	else:
		hint.text = "%d in line" % queue.size() if not queue.is_empty() else ""


func _describe(st: Dictionary) -> String:
	match st["kind"]:
		"shelf":
			var s: Dictionary = Game.state.shelves[st["index"]]
			if s["product"] == "":
				return "Shelf %d: empty  (Z: stock)" % (st["index"] + 1)
			return "Shelf %d: %s x%d @ %s" % [st["index"] + 1, _product_label(s["product"]), s["count"], GameDate.money(s["price"])]
		"terminal":
			return "Terminal: order stock, open packs, save"
		"register":
			if queue.is_empty():
				return "Register: nobody waiting"
			var seller: String = {"seller": "  (wants to sell)", "trader": "  (wants to trade)"}.get(queue[0].plan.get("kind"), "")
			return "Register: %d waiting%s  (Z: ring up)" % [queue.size(), seller]
		"singles":
			return "Singles case: %d cards, markup %d%%  (Z: manage)" % [Inventory.total(Game.state.inventory.singles), Game.state.singles_markup]
		"play_table":
			var ev: Dictionary = Game.state.event_tonight
			if ev.is_empty():
				return "Play table: build your deck"
			return "Play table: %s tonight, %d seats" % [EVENT_NAMES.get(ev["kind"], "event"), Events.seats(Game.state)]
	return ""


# ------------------------------------------------------------------ day flow

func _start_day() -> void:
	phase = Phase.DAY
	Audio.music("music_shop")
	info_panel.hide()
	minute = float(START_MIN)
	spawn_minutes.clear()
	var mult := Growth.visitor_multiplier(Game.state) * Events.release_multiplier(Packs, Game.state.date()) \
		* Economy.era_multiplier(Game.state.date())
	for n in Economy.visitors_for_day(Game.state.reputation, Game.rng, mult):
		spawn_minutes.append(Game.rng.randf_range(OPEN_MIN, LAST_SPAWN_MIN))
	spawn_minutes.sort()
	regular_spawns.clear()
	for id in Regulars.todays_visitors(Game.state, Game.rng):
		regular_spawns.append([Game.rng.randf_range(OPEN_MIN, LAST_SPAWN_MIN), id])
	regular_spawns.sort_custom(func(a, b): return a[0] < b[0])
	player.position = ShopLayout.PLAYER_START
	var delivered := Game.state.deliver_preorders(Packs)
	_sync_world()
	_clerk_timer = 0.0
	_stock_timer = 0.0
	if Growth.has_staff(Game.state, "stocker"):
		Growth.restock(Game.state)
	_set_paused(false)
	var today: String = Game.state.date()
	var week_ago := GameDate.add_days(today, -7)
	for uid in Distributor.available(Packs, today):
		if str(Packs.boosters[uid].get("release_date", "")) > week_ago:
			say("New release: %s! Order it at the terminal." % Packs.boosters[uid]["name"])
	for uid in delivered:
		say("Pre-order arrived: %d box%s of %s in the backroom!" % [delivered[uid], "" if delivered[uid] == 1 else "es", Packs.boosters[uid]["name"]])


func _process(delta: float) -> void:
	_update_hud()
	_update_hint(delta)
	if phase != Phase.DAY or get_tree().paused:
		return
	Engine.time_scale = (4.0 if Input.is_action_pressed("gba_r") else 1.0) * _dev_speed
	var mins := delta / MINUTE_SECONDS
	minute += mins
	ShopLayout.set_door(layout["tiles"], layout["door_cells"], minute >= OPEN_MIN and minute < CLOSE_MIN)
	while not spawn_minutes.is_empty() and spawn_minutes[0] <= minute:
		spawn_minutes.pop_front()
		_spawn_customer()
	while not regular_spawns.is_empty() and regular_spawns[0][0] <= minute:
		_spawn_customer(regular_spawns.pop_front()[1])
	for c in queue.duplicate():
		if c.plan.get("in_line", false):
			c.patience -= mins
			if c.patience <= 0.0:
				_give_up(c)
	_staff_tick(mins)
	if minute >= CLOSE_MIN and spawn_minutes.is_empty() and regular_spawns.is_empty() and customers.is_empty():
		_end_day()


func _staff_tick(mins: float) -> void:
	if Growth.has_staff(Game.state, "clerk") and not queue.is_empty() and queue[0].plan.get("in_line", false):
		_clerk_timer += mins
		if _clerk_timer >= Growth.clerk_minutes(Game.state):
			_clerk_timer = 0.0
			_serve(true)
	else:
		_clerk_timer = 0.0
	if Growth.has_staff(Game.state, "stocker"):
		_stock_timer += mins
		if _stock_timer >= Growth.stock_every(Game.state):
			_stock_timer = 0.0
			Growth.restock(Game.state)


## Brings the scene in line with the save: shelf count, stations, clerk.
func _sync_world() -> void:
	for sp in ShopLayout.sync_shelves(layout, Game.state.shelves.size()):
		sp.add_child(ShelfStock.new(layout["shelves"].find(sp)))
	stations = ShopLayout.stations(layout["shelves"].size())
	var want := Growth.has_staff(Game.state, "clerk")
	if want and _clerk == null:
		_clerk = Customer.new(Game.rng)
		_clerk.position = Vector2(330, 126)
		layout["sorted"].add_child(_clerk)
		_clerk.face("down")
	elif not want and _clerk != null:
		_clerk.queue_free()
		_clerk = null


const EVENT_NAMES := {"locals": "locals", "sealed": "sealed night", "release": "release night", "sanctioned": "sanctioned tournament"}


func _end_day() -> void:
	phase = Phase.SUMMARY
	_set_paused(true)
	if _locals_offer():
		var kind := str(Game.state.event_tonight.get("kind", ""))
		_open_menu("locals_join", str(EVENT_NAMES.get(kind, "event")).to_upper() + " TONIGHT", PackedStringArray([
			"Play in it (open %d of your packs)" % Events.SEALED_PACKS if kind == "sealed"
				else "Play in it (%d rounds)" % _rounds_for(kind),
			"Just host"]))
		return
	_finish_day()


static func _rounds_for(kind: String) -> int:
	return Events.SANCTION_ROUNDS if kind == "sanctioned" else LOCALS_ROUNDS


## You can play in your own locals with a legal deck, and in a sealed night
## when there are packs left for you.
func _locals_offer() -> bool:
	if _auto_days > 0 or not _engine_ready():
		return false
	match str(Game.state.event_tonight.get("kind", "")):
		"locals", "sanctioned":
			return _deck_status()["ok"]
		"sealed":
			var key := str(Game.state.event_tonight.get("product", ""))
			return key != "" and Inventory.count(Game.state.inventory.sealed, key) >= Events.SEALED_PACKS
	return false


## Sealed: open your packs (the pulls are yours), build from them, and play
## against decks built from the same product.
func _join_sealed() -> void:
	var key := str(Game.state.event_tonight.get("product", ""))
	var uid: String = Inventory.split_sealed(key)[0]
	var pulls := []
	for i in Events.SEALED_PACKS:
		pulls += Game.state.inventory.open_sealed(key, Packs, Game.rng)
	var date := Game.state.date()
	var mine := DeckBuilder.from_pool(Packs, pulls.map(func(p): return p["card"]["key"]), date)
	var opps := []
	for n in LOCALS_ROUNDS:
		var pool := []
		for i in Events.SEALED_PACKS:
			pool += Packs.open_booster(uid).map(func(p): return p["card"]["key"])
		var r := Game.rng.randf()
		opps.append({"name": "Player %d" % (n + 1), "regular": "",
			"tier": Events.crowd_tier(r),
			"deck": DeckBuilder.from_pool(Packs, pool, date)})
	_locals = {"round": 0, "wins": 0, "losses": 0, "opps": opps, "mine": mine, "rounds": LOCALS_ROUNDS}
	_view("YOUR SEALED POOL", pulls, _next_locals_round)


## Your run at tonight's locals: {round, wins, losses, opps: [{name, tier, deck, regular}]}.
var _locals: Dictionary = {}
const LOCALS_ROUNDS := 3
const SEALED_MIN := 20                 # sealed decks may be smaller than 40
const LOCALS_WIN_REP := 0.5


func _join_locals() -> void:
	var kind := str(Game.state.event_tonight.get("kind", "locals"))
	var rounds := _rounds_for(kind)
	var opps := []
	for id in Regulars.ids(Game.state):
		if Regulars.tier(Game.state, id) in ["competitive", "kid"] and Regulars.is_loyal(Game.state, id):
			opps.append({"name": Regulars.name(Game.state, id), "tier": Regulars.tier(Game.state, id), "regular": id,
				"archetype": Regulars.archetype(Packs, Game.state, id),
				"deck": DeckBuilder.for_regular(Packs, Game.state, id)})
	RandomAgent._shuffle(opps, Game.rng)
	while opps.size() < rounds:
		var tier := Events.crowd_tier(Game.rng.randf(), Events.SHARP_FIELD if kind == "sanctioned" else 0.3)
		var arch := Archetypes.crowd(Packs, Game.state.date(), Game.state.meta["local"], Game.rng)
		opps.append({"name": "Player %d" % (opps.size() + 1), "tier": tier, "regular": "", "archetype": arch,
			"deck": DeckBuilder.build(Packs, Game.state.date(), tier, Game.rng, arch)})
	_locals = {"round": 0, "wins": 0, "losses": 0, "opps": opps.slice(0, rounds), "rounds": rounds}
	_next_locals_round()


func _next_locals_round() -> void:
	if int(_locals["round"]) >= int(_locals["rounds"]):
		_finish_day()
		return
	var opp: Dictionary = _locals["opps"][_locals["round"]]
	_locals["round"] += 1
	var arch: String = opp.get("archetype", "")
	say("Round %d: vs %s%s" % [_locals["round"], opp["name"],
		" (%s deck)" % Archetypes.label(arch) if arch != "" else ""])
	var mine: Dictionary = _locals.get("mine", DeckBuilder.from_inventory(Packs, Game.state.inventory.deck))
	if not _start_duel(mine, opp["deck"],
			{"name": opp["name"], "tier": opp["tier"], "regular": opp["regular"], "locals": true,
			"sealed": _locals.has("mine")}):
		_finish_day()


func _finish_day() -> void:
	menu.hide()
	_mode = ""
	var date: String = Game.state.date()
	var touched := {}
	for bucket in [Game.state.inventory.singles, Game.state.inventory.deck]:
		for k in bucket:
			touched[Inventory.parse_single(k)["card"]] = true
	Game.state.market.nightly(Game.rng, touched.keys())
	var event_line := ""
	var event_rep := 0.0
	if not Game.state.event_tonight.is_empty():
		var event: Dictionary = Game.state.event_tonight.duplicate()
		event["player_first"] = not _locals.is_empty() and int(_locals["wins"]) == int(_locals["rounds"])
		var ev := Events.run(Game.state, Packs, event, Game.rng)
		event_rep = ev["rep"]
		event_line = _event_summary(ev)
	if not _locals.is_empty():
		var w := int(_locals["wins"])
		var l := int(_locals["losses"])
		event_rep += LOCALS_WIN_REP * w
		Game.state.reputation = clampf(Game.state.reputation + LOCALS_WIN_REP * w, 0.0, 100.0)
		event_line += "%sYou went %d-%d%s" % ["  " if event_line != "" else "", w, l,
			" and took first!" if w == int(_locals["rounds"]) else ""]
		_locals = {}
	var national_line := ""
	if Events.is_month_end(Game.state):
		var picks := Events.nationals(Game.state, Packs, Game.rng)
		var arch: String = Game.state.meta["national"]
		national_line = "Nationals: %s%s up" % ["%s deck won. " % Archetypes.label(arch) if arch != "" else "",
			", ".join(picks.slice(0, 2).map(func(k): return _card_name(k, 14)))]
	var s: Dictionary = Game.state.close_day()
	var lines := PackedStringArray([
		"CLOSED  %s" % GameDate.pretty(date), "",
		"Visitors %d   Reputation %+.1f" % [s["visitors"], s["rep_delta"] + event_rep],
		"Sold %d packs, %d singles   Bought %d cards%s" % [s["packs_sold"], s["singles_sold"], s["cards_bought"],
			", %d trades" % s["trades"] if int(s.get("trades", 0)) > 0 else ""],
		"Revenue         %s" % GameDate.money(s["revenue"]),
		"Spent           %s  (rent %s, wages %s)" % [GameDate.money(s["spent"]),
			GameDate.money(s["rent"]), GameDate.money(s["wages"])],
		"Walked out: empty %d  pricey %d  line %d" % [s["left_empty"], s["left_pricey"], s["left_waiting"]],
		"Cash            %s" % GameDate.money(s["cash_end"]),
	])
	if s["best_pull"] != "":
		lines.append("Best pull: " + s["best_pull"])
	var regs: Array = s.get("regulars", [])
	if not regs.is_empty():
		lines.append("Regulars in: " + ", ".join(PackedStringArray(regs)))
	var fresh: Array = s.get("regulars_new", [])
	var gone: Array = s.get("regulars_left", [])
	if not fresh.is_empty():
		lines.append("New regular: " + ", ".join(PackedStringArray(fresh)))
	if not gone.is_empty():
		lines.append("Stopped coming: " + ", ".join(PackedStringArray(gone)))
	for extra in [event_line, national_line]:
		if extra != "":
			lines.append(extra)
	if Game.state.is_bankrupt():
		phase = Phase.GAME_OVER
		lines.append_array(["", "BANKRUPT. The shop is closed for good.", "Z: back to title"])
		Game.delete_save()
	else:
		Game.save_game()
		lines.append_array(["", "Z: next day (saved)"])
	info_label.text = Game.keys("\n".join(lines))
	info_panel.show()
	if phase == Phase.GAME_OVER:
		Audio.stop_music()
		Audio.jingle("jingle_lose")
	else:
		Audio.jingle("jingle_day_end")
	if _auto_days > 0:
		print("\n".join(lines))
		_auto_days -= 1
		if _auto_days == 0 or phase == Phase.GAME_OVER:
			get_tree().quit()
		else:
			_start_day.call_deferred()


func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed("gba_a") or _mode == "duel" or menu.visible:
		return
	if phase == Phase.SUMMARY:
		get_viewport().set_input_as_handled()
		_start_day()
	elif phase == Phase.GAME_OVER:
		get_viewport().set_input_as_handled()
		Game.state = null
		info_panel.hide()
		_show_title()


# ------------------------------------------------------------------ customers

func _spawn_customer(regular := "") -> void:
	var c := Customer.new(Game.rng, int(Regulars.record(Game.state, regular)["variant"]) if regular != "" else -1)
	c.position = ShopLayout.DOOR_OUT
	layout["sorted"].add_child(c)
	Audio.play("sfx_door")
	customers.append(c)
	c.tree_exited.connect(func(): customers.erase(c))
	Game.state.today["visitors"] += 1
	var kind := Economy.customer_kind(Game.state, Game.rng)
	if regular != "":
		kind = Regulars.kind_for(Game.state, regular)
		Regulars.record(Game.state, regular)["visits"] += 1
		Game.state.today["regulars"].append(Regulars.name(Game.state, regular))
		c.say(Regulars.name(Game.state, regular), 2.0)
	c.plan = {"kind": kind, "regular": regular}
	match kind:
		"singles":
			c.walk([ShopLayout.DOOR_IN, Vector2(CASE_FRONT.x, ShopLayout.EXIT_Y), CASE_FRONT], _on_at_case)
			return
		"seller":
			var cards := Economy.seller_cards(Game.state, Packs, Game.rng)
			if not cards.is_empty():
				c.plan["cards"] = cards
				c.plan["action"] = "sell"
				_join_queue(c, [ShopLayout.DOOR_IN, Vector2(ShopLayout.QUEUE_LANE_X, ShopLayout.QUEUE_Y)])
				return
			c.plan["kind"] = "packs"
		"trader":
			var trade := Economy.trade_plan(Game.state, Packs, Game.rng)
			if not trade.is_empty():
				c.plan.merge(trade)
				c.plan["action"] = "trade"
				Inventory.take(Game.state.inventory.singles, trade["want"], 1)   # reserved
				_join_queue(c, [ShopLayout.DOOR_IN, Vector2(ShopLayout.QUEUE_LANE_X, ShopLayout.QUEUE_Y)])
				return
			c.plan["kind"] = "packs"
	var browse := Vector2(Game.rng.randf_range(40, 260), ShopLayout.AISLE_Y)
	c.walk([ShopLayout.DOOR_IN, Vector2(ShopLayout.DOOR_IN.x, ShopLayout.AISLE_Y), browse], _on_browsed)


func _on_at_case(c: Customer) -> void:
	c.face("up")
	var regular: String = c.plan.get("regular", "")
	var plan := Regulars.decide_single(Game.state, Packs, regular, Game.rng) if regular != "" \
		else Economy.decide_single(Game.state, Packs, Game.rng)
	plan["kind"] = "singles"
	plan["regular"] = regular
	c.plan = plan
	if plan["action"] == "buy":
		Inventory.take(Game.state.inventory.singles, plan["single"], 1)   # reserved
		c.say("!")
		_join_queue(c, [Vector2(ShopLayout.QUEUE_LANE_X, CASE_FRONT.y), Vector2(ShopLayout.QUEUE_LANE_X, ShopLayout.QUEUE_Y)])
	else:
		var reason: String = plan["reason"]
		Game.state.today["left_" + reason] += 1
		c.say({"empty": "...", "pricey": "$$?!", "browsing": "hmm"}[reason])
		_regular_mood(c, reason)
		_leave(c, true)


## Loyalty bookkeeping when a regular leaves without buying.
func _regular_mood(c: Customer, reason: String) -> void:
	var id: String = c.plan.get("regular", "")
	if id != "" and reason in ["empty", "pricey", "waiting"]:
		Regulars.adjust(Game.state, id, -4.0 if reason != "waiting" else -6.0)


func _join_queue(c: Customer, via: Array) -> void:
	queue.append(c)
	var id: String = c.plan.get("regular", "")
	c.patience = PATIENCE_MIN * (1.5 if id != "" and Regulars.is_loyal(Game.state, id) else 1.0)
	var pts: Array = via.duplicate()
	pts.append(ShopLayout.queue_spot(queue.find(c)))
	c.walk(pts, _on_in_line)


func _on_browsed(c: Customer) -> void:
	var plan := Economy.decide(Game.state, Packs.boosters, Game.rng)
	plan["kind"] = "packs"
	plan["regular"] = c.plan.get("regular", "")
	if plan["action"] == "buy":
		plan["qty"] = Game.state.take_from_shelf(plan["shelf"], plan["qty"])
		plan["product"] = Game.state.shelves[plan["shelf"]]["product"]
	c.plan = plan
	var front := ShopLayout.shelf_front(plan["shelf"])
	c.walk([Vector2(front.x, ShopLayout.AISLE_Y), front], _on_at_shelf)


func _on_at_shelf(c: Customer) -> void:
	c.face("up")
	if c.plan["action"] == "buy":
		c.say("!" if c.plan["qty"] == 1 else "!!")
		_join_queue(c, [
			Vector2(c.position.x, ShopLayout.AISLE_Y),
			Vector2(ShopLayout.QUEUE_LANE_X, ShopLayout.AISLE_Y),
			Vector2(ShopLayout.QUEUE_LANE_X, ShopLayout.QUEUE_Y),
		])
	else:
		var reason: String = c.plan["reason"]
		Game.state.today["left_" + reason] += 1
		c.say({"empty": "...", "pricey": "$$?!", "browsing": "hmm"}[reason])
		_regular_mood(c, reason)
		_leave(c, false)


func _on_in_line(c: Customer) -> void:
	var spot := ShopLayout.queue_spot(queue.find(c))
	if not c.position.is_equal_approx(spot):   # the line moved while walking
		c.walk([spot], _on_in_line)
		return
	c.plan["in_line"] = true
	c.face("up" if queue.find(c) == 0 else "right")


func _reflow_queue() -> void:
	for i in queue.size():
		var c := queue[i]
		if c.plan.get("in_line", false):
			c.plan["in_line"] = false
			c.walk([ShopLayout.queue_spot(i)], _on_in_line)


func _serve(by_clerk := false) -> void:
	if queue.is_empty() or not queue[0].plan.get("in_line", false):
		say("Nobody's at the register.")
		return
	var c: Customer = queue.front()
	var plan := c.plan
	if plan["kind"] == "seller":
		if by_clerk:
			_seller = c
			c.plan["value"] = Economy.cards_value(Game.state, Packs, plan["cards"])
			_resolve_buylist(Growth.CLERK_OFFER, true)
		else:
			_menu_buylist(c)
		return
	if plan["kind"] == "trader":
		_seller = c
		if by_clerk:
			_resolve_trade(int(plan["value"]) + int(plan["cash"]) >= int(plan["want_value"]), true)
		else:
			_menu_trade(c)
		return
	queue.pop_front()
	var regular: String = plan.get("regular", "")
	if regular != "":
		Regulars.adjust(Game.state, regular, 2.0)
		if plan.get("wish", false):
			Regulars.wish_granted(Game.state, regular)
			say("%s: \"%s\"" % [Regulars.name(Game.state, regular), Regulars.line(Game.state, regular, "happy", Game.rng)])
	if plan["kind"] == "singles":
		Game.state.record_single_sale(plan["price"])
		Audio.play("sfx_cash")
		_float_text("+" + GameDate.money(plan["price"]), Vector2(318, 112))
		_leave(c, true)
		_reflow_queue()
		return
	Game.state.record_sale(plan["qty"], plan["price"])
	Audio.play("sfx_cash")
	_float_text("+" + GameDate.money(plan["qty"] * plan["price"]), Vector2(318, 112))
	var uid: String = Inventory.split_sealed(plan["product"])[0]
	if Game.rng.randf() < OPEN_PACK_CHANCE and Packs.boosters.has(uid) and not Packs.boosters[uid].get("fixed", false):
		var best := Economy.best_rarity(Packs.open_booster(uid))
		if not best.is_empty() and Economy.RARITY_RANK.get(best["rarity"], 0) >= Economy.HIT_RANK:
			var line := "%s %s" % [str(best["rarity"]).replace("_", " ").to_upper(), best["card"]["name"]]
			c.say("WOW!", 2.0)
			say("A customer pulled " + line + "!")
			var prev: String = Game.state.today["best_pull"]
			var prev_rank: int = Economy.RARITY_RANK.get(prev.get_slice(" ", 0).to_lower(), -1) if prev != "" else -1
			if Economy.RARITY_RANK.get(best["rarity"], 0) > prev_rank:
				Game.state.today["best_pull"] = line
	_leave(c, true)
	_reflow_queue()


func _give_up(c: Customer) -> void:
	queue.erase(c)
	Game.state.today["left_waiting"] += 1
	match c.plan["kind"]:
		"singles":
			Inventory.add(Game.state.inventory.singles, c.plan["single"], 1)
		"trader":
			Inventory.add(Game.state.inventory.singles, c.plan["want"], 1)
		"packs":
			var shelf: Dictionary = Game.state.shelves[c.plan["shelf"]]
			if shelf["product"] == c.plan["product"]:
				shelf["count"] += c.plan["qty"]
			else:
				Inventory.add(Game.state.inventory.sealed, c.plan["product"], c.plan["qty"])
	c.say("ugh..", 1.6)
	_regular_mood(c, "waiting")
	_leave(c, true)
	_reflow_queue()


func _leave(c: Customer, from_queue: bool) -> void:
	var pts: Array[Vector2] = []
	var lane_y := ShopLayout.EXIT_Y if from_queue else ShopLayout.AISLE_Y
	pts.append(Vector2(c.position.x, lane_y))
	pts.append(Vector2(ShopLayout.DOOR_IN.x, lane_y))
	pts.append(ShopLayout.DOOR_IN)
	pts.append(ShopLayout.DOOR_OUT)
	c.walk(pts, func(cc): cc.queue_free())


func _float_text(text: String, at: Vector2) -> void:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", UITheme.font())
	l.add_theme_font_size_override("font_size", UITheme.FONT_SIZE)
	l.add_theme_color_override("font_color", UITheme.C_GOOD)
	l.position = at - Vector2(12, 0)
	l.z_index = 20
	world.add_child(l)
	var tw := create_tween()
	tw.tween_property(l, "position:y", at.y - 14, 0.9)
	tw.parallel().tween_property(l, "modulate:a", 0.0, 0.9)
	tw.tween_callback(l.queue_free)


# ------------------------------------------------------------------ stations

func _station_at(point: Vector2) -> Dictionary:
	for st in stations:
		if st["rect"].has_point(point):
			return st
	return {}


func _customer_at(point: Vector2) -> Customer:
	for c in customers:
		if c.position.distance_to(point) < 12.0 or (c.position + Vector2(0, -10)).distance_to(point) < 12.0:
			return c
	return null


const CROWD_LINES := ["Just looking.", "Any new sets out?", "Nice shop.", "Do you do trade-ins?", "Packs are so hyped right now."]


func _talk(c: Customer) -> void:
	var id: String = c.plan.get("regular", "")
	if _can_challenge(c):
		_talk_target = c
		var who := "%s (regular)" % Regulars.name(Game.state, id) if id != "" else "CUSTOMER"
		_open_menu("talk", who, PackedStringArray(["Chat", "Challenge to a duel", "Never mind"]))
		return
	_chat(c)


var _talk_target: Customer


## A duel is on offer when the engine runs, your deck is legal and you
## haven't played this person today.
func _can_challenge(c: Customer) -> bool:
	if not _engine_ready() or not _deck_status()["ok"] or c.has_meta("dueled"):
		return false
	var id: String = c.plan.get("regular", "")
	return id == "" or not id in Game.state.today.get("dueled", [])


func _chat(c: Customer) -> void:
	var id: String = c.plan.get("regular", "")
	if id == "":
		var meta: String = Game.state.meta["local"]
		if meta != "" and Game.rng.randf() < 0.3:
			say("Customer: \"Everyone's on %s decks since locals.\"" % Archetypes.label(meta))
		else:
			c.say(CROWD_LINES[Game.rng.randi_range(0, CROWD_LINES.size() - 1)], 2.0)
		return
	var name: String = Regulars.name(Game.state, id)
	var want := Regulars.wish(Game.state, Packs, id, Game.rng)
	c.say("hi!", 1.2)
	if want != "":
		say("%s: \"Looking for %s. I'd pay over market.\"" % [name, _card_name(want, 24)])
	else:
		var arch := Regulars.archetype(Packs, Game.state, id)
		if arch != "" and Game.rng.randf() < 0.4:
			say("%s: \"I'm running a %s deck these days.\"" % [name, Archetypes.label(arch)])
		else:
			say("%s: \"%s\"" % [name, Regulars.line(Game.state, id, "greet", Game.rng)])


func _on_interact(point: Vector2) -> void:
	if phase != Phase.DAY:
		return
	var who := _customer_at(point)
	if who != null:
		_talk(who)
		return
	var st := _station_at(point)
	if st.is_empty():
		return
	match st["kind"]:
		"shelf": _menu_shelf(st["index"])
		"terminal": _menu_terminal()
		"register": _serve()
		"singles": _menu_case()
		"play_table": _menu_table()


func _product_label(key: String) -> String:
	var parts := Inventory.split_sealed(key)
	var b: Dictionary = Packs.boosters.get(parts[0], {})
	if Accessories.is_accessory(b):
		return str(b["name"])
	var code := str(b.get("set_code", ""))
	if code == "":
		code = str(b.get("name", parts[0])).substr(0, 14)
	return "%s %s" % [code, "1st" if parts[1] == "1st" else "Unl"]


func _msrp(key: String) -> int:
	return int(Packs.boosters.get(Inventory.split_sealed(key)[0], {}).get("msrp", 399))


# ------------------------------------------------------------------ menus

func _open_menu(mode: String, title: String, items: PackedStringArray, keep := false) -> void:
	_mode = mode
	menu.title = title
	menu.set_items(items, keep)
	menu.show()
	_set_paused(true)


func _close_menu() -> void:
	menu.hide()
	_mode = ""
	if phase == Phase.DAY:
		_set_paused(false)


func _show_title() -> void:
	phase = Phase.TITLE
	_set_paused(true)
	Audio.music("music_shop")
	_title_ids = ["new", "import", "help", "options"]
	var items := PackedStringArray(["New shop", "Import game data (%d cards)" % _card_data_count(), "How to play", "Options"])
	if FileAccess.file_exists(Game.save_path):
		_title_ids.insert(0, "continue")
		items.insert(0, "Continue")
	_open_menu("title", "CARD SHOP DEMAKE", items)


## Cards with data from the player's own dumps (the original default pack
## alone has a handful).
func _card_data_count() -> int:
	return Packs.cards.size()


func _open_import_dialog() -> void:
	if OS.has_feature("web"):
		_open_web_picker()
		return
	var dlg := FileDialog.new()
	dlg.use_native_dialog = true
	dlg.access = FileDialog.ACCESS_FILESYSTEM
	dlg.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	dlg.filters = PackedStringArray(["*.gba ; GBA dumps"])
	dlg.title = "Pick a game dump you own"
	dlg.file_selected.connect(func(path): _import_file(path); dlg.queue_free())
	dlg.canceled.connect(func(): dlg.queue_free())
	add_child(dlg)
	dlg.popup_centered()


## Web: the browser's own file picker. The page reads the file and hands it
## over base64-encoded; it stays in the browser (user:// is IndexedDB).
func _open_web_picker() -> void:
	if _web_pick_cb == null:
		_web_pick_cb = JavaScriptBridge.create_callback(_on_web_file)
		JavaScriptBridge.get_interface("window").cardShopPicked = _web_pick_cb
	JavaScriptBridge.eval(WEB_PICKER_JS, true)


func _on_web_file(args: Array) -> void:
	if args.size() < 1 or not (args[0] is String) or args[0] == "":
		say("Couldn't read that file.")
		return
	say("Reading the dump...")
	_import_bytes(Marshalls.base64_to_raw(args[0]))


## Reads a dump the player picked, builds a pack in user://packs/ and reloads
## the catalog. The file is read locally and never leaves the machine.
func _import_file(path: String) -> void:
	_import_bytes(FileAccess.get_file_as_bytes(path))


func _import_bytes(bytes: PackedByteArray) -> void:
	if bytes.is_empty():
		say("Couldn't read that file.")
		return
	var info := RomImporter.identify(bytes)
	if info.is_empty():
		say("Not a supported dump. See the README for the list.")
		return
	menu.hide()
	say("Importing %s... (a few seconds)" % info["key"])
	await get_tree().process_frame
	await get_tree().process_frame
	var res := RomImporter.build(bytes, Packs.USER_PACKS.path_join(info["key"]))
	Packs.reload()
	DuelSkin.reset()
	if res["ok"]:
		say("Imported %s: %d cards.%s" % [res["key"], res["cards"], "" if info.get("exact", true) else " (unverified dump)"])
	else:
		say("Import failed: %s" % res["error"])
	if phase == Phase.TITLE:
		_show_title()


func _on_files_dropped(files: PackedStringArray) -> void:
	if phase == Phase.TITLE and not files.is_empty():
		_import_file(files[0])


func _menu_shelf(i: int, keep := false) -> void:
	_ctx = i
	var s: Dictionary = Game.state.shelves[i]
	var stock := "Stock: (empty)" if s["product"] == "" else "Stock: %s x%d" % [_product_label(s["product"]), s["count"]]
	var price := "Price: -" if s["product"] == "" else "Price: %s  </>" % GameDate.money(s["price"])
	_open_menu("shelf", "SHELF %d" % (i + 1), PackedStringArray([stock, price, "Clear shelf", "Done"]), keep)


func _menu_pick() -> void:
	var items := PackedStringArray()
	for k in Game.state.inventory.sealed:
		items.append("%s  x%d" % [_product_label(k), Game.state.inventory.sealed[k]])
	if items.is_empty():
		say("The backroom is empty. Order at the terminal.")
		_menu_shelf(_ctx, true)
		return
	_open_menu("pick", "STOCK FROM BACKROOM", items)


func _menu_terminal(keep := false) -> void:
	_open_menu("terminal", "TERMINAL  %s" % GameDate.money(Game.state.cash),
		PackedStringArray(TERMINAL_ITEMS.map(func(t): return t[0])), keep)


## Volumes, fullscreen (desktop) and the touch buttons, from the title or
## the terminal. Left/Right changes a row; A toggles the switches.
func _menu_options(keep := false) -> void:
	var bar := func(v: int) -> String: return "%-10s %3d%%" % ["|".repeat(v), v * 100 / Audio.STEPS]
	_options_ids = ["music", "sfx"]
	var items := PackedStringArray(["Music   " + bar.call(Audio.music_volume), "Effects " + bar.call(Audio.sfx_volume)])
	if Game.can_fullscreen():
		_options_ids.append("screen")
		items.append("Screen  " + ("Fullscreen" if Game.fullscreen else "Window"))
	_options_ids.append("touch")
	items.append("Touch buttons  " + {"auto": "Auto", "on": "On", "off": "Off"}[Game.touch_mode])
	_options_ids.append_array(["debug", "report", "done"])
	items.append_array(["Debug panel (F10)", "Bug report (F9)", "Done"])
	_open_menu("options", "OPTIONS  (LEFT/RIGHT)", items, keep)


func _change_option(i: int, delta: int) -> void:
	match _options_ids[i]:
		"music": Audio.music_volume += delta
		"sfx":
			Audio.sfx_volume += delta
			Audio.play("sfx_cursor")
		"screen": Game.set_fullscreen(not Game.fullscreen)
		"touch":
			var modes := Game.TOUCH_MODES
			Game.set_touch_mode(modes[wrapi(modes.find(Game.touch_mode) + delta, 0, modes.size())])
		"debug":
			Game.debug_panel.open()
			return
		"report":
			Game.bug_report.open()
			return
		"done":
			_close_options()
			return
	_menu_options(true)


func _close_options() -> void:
	if Game.state == null or phase == Phase.TITLE:
		_show_title()
	else:
		_menu_terminal(true)


func _menu_preorders(keep := false) -> void:
	var st: ShopState = Game.state
	_list_keys = Distributor.upcoming(Packs, st.date(), 3)
	var items := PackedStringArray()
	for uid in _list_keys:
		var b: Dictionary = Packs.boosters[uid]
		items.append("%s %s  %s  %s/box  [%d/%d]" % [str(b.get("set_code", "")), str(b.get("product_type", "")).substr(0, 7),
			GameDate.short(b["release_date"]), GameDate.money(Distributor.box_cost(b)),
			int(st.preorders.get(uid, 0)), st.preorder_allocation()])
	if items.is_empty():
		say("No more releases announced.")
		_menu_terminal(true)
		return
	_open_menu("preorder", "PRE-ORDERS (1st Ed., arrive on release)", items, keep)


func _menu_guide_sets(keep := false) -> void:
	_list_keys.clear()
	var items := PackedStringArray()
	for uid in Distributor.available(Packs, Game.state.date()):
		var b: Dictionary = Packs.boosters[uid]
		if b.get("fixed", false):
			continue
		_list_keys.append(uid)
		items.append("%s  %s" % [str(b.get("set_code", "")), str(b.get("name", uid)).substr(0, 26)])
	if items.is_empty():
		say("Nothing released yet.")
		_menu_terminal(true)
		return
	_open_menu("guide_sets", "PRICE GUIDE  (unlimited, near mint)", items, keep)


func _menu_guide(uid: String, keep := false) -> void:
	_guide_uid = uid
	var date: String = Game.state.date()
	var rows := []
	for pk in Packs.printings:
		var p: Dictionary = Packs.printings[pk]
		if p["set"] != uid or not Packs.cards.has(p["card"]):
			continue
		rows.append([Game.state.market.price(Packs, p, "unl", "nm", date, Banlists.market_limit(Packs, p["card"], date)), p])
	rows.sort_custom(func(a, b): return a[0] > b[0])
	_guide_rows = rows
	var items := PackedStringArray()
	for r in rows:
		var p: Dictionary = r[1]
		var trend: float = Game.state.market.card_trend(p["card"])
		var arrow := " +" if trend > 1.1 else (" -" if trend < 0.9 else "")
		items.append("%s %s %s%s" % [_card_name(p["card"], 18), RARITY_ABBR.get(p["rarity"], "?"), GameDate.money(r[0]), arrow])
	if items.is_empty():
		say("No card data for that set.")
		_menu_guide_sets(true)
		return
	_open_menu("guide", "%s  %d cards" % [str(Packs.boosters[uid].get("set_code", "")), rows.size()], items, keep)


func _menu_events(keep := false) -> void:
	var st: ShopState = Game.state
	var ev := st.event_tonight
	var on := func(kind): return "  [ON]" if ev.get("kind", "") == kind else ""
	var items := PackedStringArray(["Locals tonight  fee %s  </>%s" % [GameDate.money(st.event_fee), on.call("locals")]])
	var key := Events.best_booster(st, Packs)
	if key != "" and Inventory.count(st.inventory.sealed, key) >= Events.SEALED_PACKS * 2:
		items.append("Sealed night: %s x%d each%s" % [_product_label(key), Events.SEALED_PACKS, on.call("sealed")])
	else:
		items.append("Sealed night (needs %d+ packs)" % (Events.SEALED_PACKS * 2))
	var launch := Events.release_product(st, Packs)
	items.append("Release night: %s x%d each%s" % [_product_label(launch), Events.RELEASE_PACKS, on.call("release")]
		if launch != "" else "Release night (new set's packs)")
	var block := Events.sanction_block(st)
	items.append("Sanctioned  fee %s%s" % [GameDate.money(Events.SANCTION_FEE), on.call("sanctioned")] if block == ""
		else "Sanctioned (%s)" % block)
	items.append_array(["Cancel tonight's event", "Done"])
	_open_menu("events", "EVENTS  %d seats" % Events.seats(st), items, keep)


func _choose_event(i: int) -> void:
	var st: ShopState = Game.state
	match i:
		0:
			st.event_tonight = {"kind": "locals", "fee": st.event_fee}
			say("Locals tonight. Keep 1 pack per %d players in the backroom for prizes." % Events.PRIZE_EVERY)
		1:
			var key := Events.best_booster(st, Packs)
			if key == "" or Inventory.count(st.inventory.sealed, key) < Events.SEALED_PACKS * 2:
				say("Not enough packs in the backroom for a sealed night.")
			else:
				st.event_tonight = {"kind": "sealed", "product": key}
				say("Sealed night tonight with %s." % _product_label(key))
		2:
			var launch := Events.release_product(st, Packs)
			if launch == "":
				say("Release nights need %d+ packs of a set out this week in the backroom." % (Events.RELEASE_PACKS * 2))
			else:
				st.event_tonight = {"kind": "release", "product": launch}
				say("Release night tonight with %s." % _product_label(launch))
		3:
			var block := Events.sanction_block(st)
			if block != "":
				say("Can't host a sanctioned tournament: %s." % block)
			else:
				st.event_tonight = {"kind": "sanctioned"}
				say("Sanctioned tournament tonight: %s to the organizer, 1 prize pack per %d players." % [
					GameDate.money(Events.SANCTION_COST), int(Events.TOURNEYS["sanctioned"]["prize_every"])])
		4:
			st.event_tonight = {}
			say("No event tonight.")
		5:
			_menu_terminal(true)
			return
	_menu_events(true)


func _event_summary(ev: Dictionary) -> String:
	var name := str(EVENT_NAMES.get(ev["kind"], "event")).capitalize()
	if ev["players"] == 0:
		return "%s: nobody came." % name
	if ev["kind"] in ["sealed", "release"]:
		return "%s: %d players, %s" % [name, ev["players"], GameDate.money(ev["revenue"])]
	var line := "%s: %d players, fees %s, %d prizes" % [name, ev["players"], GameDate.money(ev["revenue"]), ev["prizes"]]
	if ev["short_prizes"] > 0:
		line += " (%d short!)" % ev["short_prizes"]
	if str(ev.get("meta", "")) != "":
		line += "\nWinner: a %s deck" % Archetypes.label(ev["meta"])
	return line


func _menu_growth(keep := false) -> void:
	_growth_ids.clear()
	var items := PackedStringArray()
	for role in Growth.STAFF_ORDER:
		var r: Dictionary = Growth.STAFF[role]
		_growth_ids.append(role)
		var hired := Growth.has_staff(Game.state, role)
		items.append("%s%s %s/day: %s" % [r["name"], " Lv%d" % Growth.level(Game.state, role) if hired else "",
			GameDate.money(Growth.wage(Game.state, role)), "HIRED (Z: let go)" if hired else r["desc"]])
	for u in Growth.available(Game.state):
		_growth_ids.append(u["id"])
		items.append("Build %s  %s%s" % [str(u["name"]).to_lower(), GameDate.money(u["cost"]),
			"  (%s)" % u["desc"] if u.has("desc") else ""])
	_growth_ids.append("")
	items.append("Done")
	_open_menu("growth", "STAFF & RENOVATION  cash %s" % GameDate.money(Game.state.cash), items, keep)


func _choose_growth(i: int) -> void:
	var id: String = _growth_ids[i]
	if id == "":
		_menu_terminal(true)
		return
	if Growth.STAFF.has(id):
		var hired := Growth.toggle_staff(Game.state, id)
		var r: Dictionary = Growth.STAFF[id]
		say(("Hired a %s. Wages are paid at close." % str(r["name"]).to_lower()) if hired else
			("Let the %s go." % str(r["name"]).to_lower()))
	elif Growth.buy(Game.state, id):
		say("%s done!" % Growth.find(id)["name"])
	else:
		say("Not enough cash.")
	_sync_world()
	_menu_growth(true)


func _menu_order(keep := false) -> void:
	var items := PackedStringArray()
	var today: String = Game.state.date()
	for uid in Distributor.available(Packs, today):
		var b: Dictionary = Packs.boosters[uid]
		var kind := "" if Accessories.is_accessory(b) else " " + str(b.get("product_type", "booster")).substr(0, 7)
		items.append("%s%s  %s/%d" % [_product_label(Inventory.sealed_key(uid, Distributor.edition_for(b, today))),
			kind, GameDate.money(Distributor.box_cost(b)), Distributor.box_size(b)])
	if items.is_empty():
		items.append("(nothing released yet)")
	_open_menu("order", "ORDER  cash %s" % GameDate.money(Game.state.cash), items, keep)


func _menu_open_pack(keep := false) -> void:
	var items := PackedStringArray()
	_list_keys.clear()
	for k in Game.state.inventory.sealed:
		if Accessories.is_accessory(Packs.boosters.get(Inventory.split_sealed(k)[0], {})):
			continue
		_list_keys.append(k)
		items.append("%s  x%d" % [_product_label(k), Game.state.inventory.sealed[k]])
	if items.is_empty():
		say("No sealed product in the backroom.")
		_menu_terminal(true)
		return
	_open_menu("open", "OPEN WHICH? (costs you a sale)", items, keep)


func _open_pack(key: String) -> void:
	var pulls := Game.state.inventory.open_sealed(key, Packs, Game.rng)
	if pulls.is_empty():
		return
	Audio.play("sfx_pack_open")
	_view(_product_label(key), pulls, func(): _menu_open_pack(true))


func _view(title: String, pulls: Array, after: Callable) -> void:
	menu.hide()
	_set_paused(true)
	_mode = "viewing"
	_after_view = after
	card_view.show_pulls(title, pulls)


func _on_card_view_closed() -> void:
	if _after_view.is_valid():
		_after_view.call()


# ------------------------------------------------------------------ singles & buylist

func _single_value(key: String) -> int:
	var card_key: String = Inventory.parse_single(key)["card"]
	var date: String = Game.state.date()
	return Game.state.market.single_price(Packs, key, date, Banlists.market_limit(Packs, card_key, date))


func _single_label(key: String, price: int) -> String:
	var s := Inventory.parse_single(key)
	var name := str(Packs.cards.get(s["card"], {}).get("name", "?"))
	if name.length() > 17:
		name = name.substr(0, 16) + "."
	return "%s %s %s %s %s" % [name, RARITY_ABBR.get(s["rarity"], "?"), "1st" if s["edition"] == "1st" else "Unl",
		str(s["condition"]).to_upper(), GameDate.money(price)]


func _printing_for_view(key: String) -> Dictionary:
	var s := Inventory.parse_single(key)
	var number := str(Packs.printings.get("%s|%s|%s" % [s["set"], s["card"], s["rarity"]], {}).get("number", ""))
	return {"card": Packs.cards.get(s["card"], {"name": "?"}), "rarity": s["rarity"], "set": s["set"],
		"number": number, "edition": s["edition"], "condition": s["condition"]}


func _menu_case(keep := false) -> void:
	var n := Inventory.total(Game.state.inventory.singles)
	_open_menu("case", "SINGLES CASE", PackedStringArray([
		"Browse case (%d)" % n, "Markup: %d%% of market  </>" % Game.state.singles_markup, "Done"]), keep)


func _menu_browse(keep := false) -> void:
	var priced := []
	for k in Game.state.inventory.singles:
		priced.append([_single_value(k), k])
	priced.sort_custom(func(a, b): return a[0] > b[0])
	_list_keys = priced.map(func(x): return x[1])
	var items := PackedStringArray()
	for x in priced:
		var count := Inventory.count(Game.state.inventory.singles, x[1])
		items.append(_single_label(x[1], x[0] * Game.state.singles_markup / 100) + ("" if count == 1 else " x%d" % count))
	if items.is_empty():
		say("The case is empty. Open packs or buy collections.")
		_menu_case(true)
		return
	_open_menu("browse", "CASE (asking price)", items, keep)


func _menu_single(key: String) -> void:
	_list_keys = [key]
	var name := str(Packs.cards.get(Inventory.parse_single(key)["card"], {}).get("name", "?"))
	_open_menu("single", name.substr(0, 28), PackedStringArray([
		"View card", "Move to my deck", "Market value: %s" % GameDate.money(_single_value(key)), "Back"]))


func _menu_buylist(c: Customer, keep := false) -> void:
	_seller = c
	var cards: Array = c.plan["cards"]
	var value := Economy.cards_value(Game.state, Packs, cards)
	c.plan["value"] = value
	var items := PackedStringArray()
	for pct in Economy.OFFERS:
		items.append("Offer %d%%: %s" % [pct, GameDate.money(value * pct / 100)])
	items.append_array(["Look at the cards", "No thanks"])
	_open_menu("buylist", "BUYING %d cards, value %s" % [cards.size(), GameDate.money(value)], items, keep)


func _resolve_buylist(i: int, by_clerk := false) -> void:
	var c := _seller
	var cards: Array = c.plan["cards"]
	var who := "Your clerk" if by_clerk else "You"
	if i < Economy.OFFERS.size():
		var cost: int = int(c.plan["value"]) * Economy.OFFERS[i] / 100
		if cost > Game.state.cash and by_clerk:
			i = Economy.OFFERS.size()          # can't afford it: the clerk passes
		elif cost > Game.state.cash:
			say("Not enough cash for that offer.")
			_menu_buylist(c, true)
			return
	if i < Economy.OFFERS.size():
		var cost: int = int(c.plan["value"]) * Economy.OFFERS[i] / 100
		if Game.rng.randf() < Economy.accept_chance(Economy.OFFERS[i]):
			Game.state.record_buy(cost, cards.size())
			for p in cards:
				Inventory.add(Game.state.inventory.singles,
					Inventory.single_key(p["set"], p["card"]["key"], p["rarity"], p["edition"], p["condition"]), 1)
			c.say("deal!")
			say("%s bought %d cards for %s. They're in the case." % [who, cards.size(), GameDate.money(cost)])
		else:
			c.say("no way")
			say("A seller turned down %d%%." % Economy.OFFERS[i])
	else:
		c.say("ok...")
	queue.erase(c)
	_leave(c, true)
	_reflow_queue()
	if not by_clerk:
		_close_menu()


## A trader at the register: their cards for one from your case.
func _menu_trade(c: Customer, keep := false) -> void:
	_seller = c
	var plan := c.plan
	var want: String = Inventory.parse_single(plan["want"])["card"]
	var items := PackedStringArray([
		"Get %s%s for %s" % [GameDate.money(plan["value"]),
			" + %s cash" % GameDate.money(plan["cash"]) if int(plan["cash"]) > 0 else "", GameDate.money(plan["want_value"])],
		"Look at their %d cards" % plan["cards"].size(),
		"No thanks"])
	_open_menu("trade", "TRADE for your %s" % _card_name(want, 16), items, keep)


func _resolve_trade(accept: bool, by_clerk := false) -> void:
	var c := _seller
	var plan := c.plan
	if accept:
		for p in plan["cards"]:
			Inventory.add(Game.state.inventory.singles,
				Inventory.single_key(p["set"], p["card"]["key"], p["rarity"], p["edition"], p["condition"]), 1)
		Game.state.today["trades"] = int(Game.state.today.get("trades", 0)) + 1
		Game.state.cash += int(plan["cash"])
		Game.state.today["revenue"] += int(plan["cash"])
		c.say("deal!")
		say("%s traded %s for %d cards (%s). They're in the case." % ["Your clerk" if by_clerk else "You",
			_card_name(Inventory.parse_single(plan["want"])["card"], 16), plan["cards"].size(), GameDate.money(plan["value"])])
	else:
		Inventory.add(Game.state.inventory.singles, plan["want"], 1)
		c.say("ok...")
	queue.erase(c)
	_leave(c, true)
	_reflow_queue()
	if not by_clerk:
		_close_menu()


# ------------------------------------------------------------------ deck building

func _card_name(card_key: String, width := 17) -> String:
	var name := str(Packs.cards.get(card_key, {}).get("name", "?"))
	return name if name.length() <= width else name.substr(0, width - 1) + "."


func _deck_status() -> Dictionary:
	return DeckRules.check(Packs, Game.state.inventory.deck, Game.state.date())


func _deck_counts_label(st: Dictionary) -> String:
	return "%d/%d +%d fusion" % [st["main"], DeckRules.MAIN_MIN, st["extra"]]


func _menu_table(keep := false) -> void:
	var st := _deck_status()
	_open_menu("table", "PLAY TABLE  deck %s" % _deck_counts_label(st), PackedStringArray([
		"My deck (%d)" % Inventory.total(Game.state.inventory.deck), "Add cards from case",
		"Check deck", "Practice duel" if _engine_ready() else "Duel field preview", "Done"]), keep)


func _menu_deck(keep := false) -> void:
	var deck: Dictionary = Game.state.inventory.deck
	_list_keys = DeckRules.sorted_keys(Packs, deck)
	var items := PackedStringArray()
	for k in _list_keys:
		var s := Inventory.parse_single(k)
		var card: Dictionary = Packs.cards.get(s["card"], {})
		var tag := "F" if DeckRules.is_extra(card) else str(card.get("kind", "?")).substr(0, 1).to_upper()
		var n := Inventory.count(deck, k)
		items.append("%s %s %s %s%s" % [tag, _card_name(s["card"]), RARITY_ABBR.get(s["rarity"], "?"),
			str(s["condition"]).to_upper(), "" if n == 1 else " x%d" % n])
	if items.is_empty():
		say("Your deck is empty. Add cards from the case.")
		_menu_table(true)
		return
	_open_menu("deck", "MY DECK  %s" % _deck_counts_label(_deck_status()), items, keep)


func _menu_deck_card(key: String) -> void:
	_list_keys = [key]
	_open_menu("deckcard", _card_name(Inventory.parse_single(key)["card"], 28), PackedStringArray([
		"View card", "Return to case", "Back"]))


func _menu_deck_add(keep := false) -> void:
	var singles: Dictionary = Game.state.inventory.singles
	var in_deck := DeckRules.copies(Game.state.inventory.deck)
	var date: String = Game.state.date()
	_list_keys = DeckRules.sorted_keys(Packs, singles)
	var items := PackedStringArray()
	for k in _list_keys:
		var s := Inventory.parse_single(k)
		var have := int(in_deck.get(s["card"], 0))
		var lim := Banlists.limit(Packs, s["card"], date)
		var mark := "" if lim == Banlists.MAX_COPIES and have == 0 else " [%d/%d]" % [have, lim]
		items.append("%s %s x%d%s" % [_card_name(s["card"]), RARITY_ABBR.get(s["rarity"], "?"),
			Inventory.count(singles, k), mark])
	if items.is_empty():
		say("The case is empty. Open packs or buy collections.")
		_menu_table(true)
		return
	_open_menu("deckadd", "ADD TO DECK  %s" % _deck_counts_label(_deck_status()), items, keep)


func _add_to_deck(key: String) -> void:
	var card_key: String = Inventory.parse_single(key)["card"]
	var have := int(DeckRules.copies(Game.state.inventory.deck).get(card_key, 0))
	var lim := Banlists.limit(Packs, card_key, Game.state.date())
	if lim == 0:
		say("%s is forbidden right now." % _card_name(card_key, 24))
	elif have >= lim:
		say("%s: limit %d in this format." % [_card_name(card_key, 24), lim])
	else:
		Game.state.inventory.move_to_deck(key)
		say("Added %s (%d/%d)." % [_card_name(card_key, 24), have + 1, lim])
	_menu_deck_add(true)


## The duel field laid out with your deck (or the case) until duels exist.
func _show_field_preview() -> void:
	var pool := []
	for bucket in [Game.state.inventory.deck, Game.state.inventory.singles]:
		for k in bucket:
			var card: Dictionary = Packs.cards.get(Inventory.parse_single(k)["card"], {})
			if not card.is_empty():
				pool.append(card)
		if pool.size() >= 30:
			break
	if pool.size() < 20:
		say("Put some cards in your deck or the case first.")
		return
	menu.hide()
	_mode = "duel"
	_set_paused(true)
	duel_field.show_state(DuelField.preview_state(pool, Game.rng))
	say("Preview only: duels arrive with the rules engine. Z: inspect  X: leave")


## Loyalty a regular gains from a duel, and reputation for beating anyone.
const DUEL_LOYALTY := 3.0
const DUEL_WIN_REP := 1.0


func _engine_ready() -> bool:
	return ClassDB.class_exists("OcgDuel") and _engine_data().has_scripts()


var _ed: EngineData
func _engine_data() -> EngineData:
	if _ed == null:
		_ed = EngineData.new(Packs)
	return _ed


func _practice_duel() -> void:
	var st := _deck_status()
	if not st["ok"]:
		say("Your deck isn't legal yet: %s" % ("; ".join(st["problems"]) if not st["problems"].is_empty()
			else "it needs %d+ cards." % DeckRules.MAIN_MIN))
		return
	_start_duel(DeckBuilder.from_inventory(Packs, Game.state.inventory.deck))


## Who you're dueling: {"name", "tier", "regular": id or "", "customer"}.
var _opponent: Dictionary = {}


## A duel against `rival_deck` (default: a casual practice deck from cards
## released by today). `opponent` describes who is across the table.
func _start_duel(mine: Dictionary, rival_deck := {}, opponent := {}) -> bool:
	var tier: String = opponent.get("tier", "casual")
	var rival: Dictionary = rival_deck if not rival_deck.is_empty() else DeckBuilder.build(Packs, Game.state.date(), tier, Game.rng)
	var least := SEALED_MIN if opponent.get("sealed", false) else DeckRules.MAIN_MIN
	if mine["main"].size() < least or rival["main"].size() < least:
		say("Not enough cards are out yet for a duel.")
		return false
	var s := DuelSession.new()
	s.names[1] = str(opponent.get("name", "RIVAL")).to_upper()
	if not s.start(_engine_data(), Packs, [mine, rival], Game.rng.randi(), DuelSession.agent_for(tier)):
		say("The rules engine isn't available in this build.")
		return false
	_opponent = opponent
	var arch: String = opponent.get("archetype", "")
	if arch != "" and not opponent.get("locals", false):
		say("%s is playing a %s deck." % [opponent.get("name", "Rival"), Archetypes.label(arch)])
	menu.hide()
	_mode = "duel"
	_set_paused(true)
	Audio.music("music_duel")
	duel_screen.begin(s)
	return true


## Challenge the customer you're talking to.
func _challenge(c: Customer) -> void:
	var id: String = c.plan.get("regular", "")
	var opponent := {"customer": c, "regular": id}
	var deck := {}
	if id != "":
		opponent["name"] = Regulars.name(Game.state, id)
		opponent["tier"] = Regulars.tier(Game.state, id)
		opponent["archetype"] = Regulars.archetype(Packs, Game.state, id)
		deck = DeckBuilder.for_regular(Packs, Game.state, id)
	else:
		opponent["name"] = "Customer"
		opponent["tier"] = "kid" if Game.rng.randf() < 0.4 else "casual"
		opponent["archetype"] = Archetypes.crowd(Packs, Game.state.date(), Game.state.meta["local"], Game.rng)
		deck = DeckBuilder.build(Packs, Game.state.date(), opponent["tier"], Game.rng, opponent["archetype"])
	opponent["ante"] = {"mine": Ante.pick_mine(Game.state, Game.rng),
		"theirs": Ante.pick_theirs(Packs, deck, Game.state.date(), Game.rng)}
	_pending_duel = {"deck": deck, "opponent": opponent}
	_menu_ante()


## A customer duel waiting on the ante: {deck, opponent}.
var _pending_duel := {}


func _menu_ante(keep := false) -> void:
	var ante: Dictionary = _pending_duel["opponent"]["ante"]
	var name_of := func(k: String) -> String: return _card_name(Inventory.parse_single(k)["card"], 18) if k != "" else "nothing"
	_open_menu("ante", "ANTE: winner takes both", PackedStringArray([
		"You: %s" % name_of.call(ante["mine"]), "Them: %s" % name_of.call(ante["theirs"]), "Duel!", "Back out"]), keep)


func _choose_ante(i: int) -> void:
	var ante: Dictionary = _pending_duel["opponent"]["ante"]
	match i:
		0, 1:
			var k: String = ante["mine" if i == 0 else "theirs"]
			if k != "":
				_view("YOUR ANTE" if i == 0 else "THEIR ANTE", [_printing_for_view(k)], func(): _menu_ante(true))
		2:
			var p := _pending_duel
			_pending_duel = {}
			_start_duel(DeckBuilder.from_inventory(Packs, Game.state.inventory.deck), p["deck"], p["opponent"])
		_:
			_pending_duel = {}
			_close_menu()


func _on_duel_finished(winner: int) -> void:
	var opp := _opponent
	_opponent = {}
	if opp.get("locals", false):
		_locals["wins" if winner == 0 else "losses"] += 1
		if opp.get("regular", "") != "":
			Regulars.adjust(Game.state, opp["regular"], DUEL_LOYALTY)
		say("Round %d vs %s: %s" % [_locals["round"], opp["name"], ["win", "loss", "draw"][clampi(winner, 0, 2)]])
		_next_locals_round()
		return
	var c = opp.get("customer")
	if c == null:
		say(["You won the practice duel.", "You lost the practice duel.", "The duel ended in a draw."][clampi(winner, 0, 2)])
		_menu_table(true)
		return
	# a duel with a customer: they remember it, and a win gets talked about
	var id: String = opp.get("regular", "")
	if is_instance_valid(c):
		c.set_meta("dueled", true)
	if winner == 0:
		Game.state.reputation = clampf(Game.state.reputation + DUEL_WIN_REP, 0.0, 100.0)
	var ante: Dictionary = opp.get("ante", {})
	match Ante.settle(Game.state, ante.get("mine", ""), ante.get("theirs", ""), winner):
		"won": say("You won their ante: %s. It's in the case." % _card_name(Inventory.parse_single(ante["theirs"])["card"], 20))
		"lost": say("You lost your ante: %s." % _card_name(Inventory.parse_single(ante["mine"])["card"], 20))
	if id != "":
		Game.state.today["dueled"] = Game.state.today.get("dueled", []) + [id]
		Regulars.adjust(Game.state, id, DUEL_LOYALTY)
		say("%s: \"%s\"" % [opp["name"], Regulars.line(Game.state, id, "happy" if winner == 1 else "unhappy", Game.rng)
			if winner != 0 else "Good game! You got me."])
	else:
		say("Customer: \"%s\"" % ["Good game!", "Ha, I won!", "A draw?"][clampi(winner, 0, 2)])
	_close_menu()


func _on_field_inspect(card: Dictionary) -> void:
	duel_field.set_process_unhandled_input(false)
	_view("CARD", [{"card": card, "rarity": "", "number": ""}], func():
		duel_field.set_process_unhandled_input(true)
		_mode = "duel")


func _say_deck_check() -> void:
	var st := _deck_status()
	if st["ok"]:
		say("Deck is legal: %d main, %d fusion." % [st["main"], st["extra"]])
	elif not st["problems"].is_empty():
		var p: PackedStringArray = st["problems"][0].split("|")
		if p[2] == "0":
			say("%s is forbidden right now." % _card_name(p[0], 24))
		else:
			say("%s: %s copies, limit %s." % [_card_name(p[0], 24), p[1], p[2]])
	elif st["main"] < DeckRules.MAIN_MIN:
		say("Main deck needs %d more cards (%d/%d)." % [DeckRules.MAIN_MIN - st["main"], st["main"], DeckRules.MAIN_MIN])
	elif st["main"] > DeckRules.MAIN_MAX:
		say("Main deck is over %d cards (%d)." % [DeckRules.MAIN_MAX, st["main"]])
	else:
		say("Too many fusions: %d/%d." % [st["extra"], DeckRules.EXTRA_MAX])


func _on_chosen(i: int) -> void:
	match _mode:
		"title":
			match _title_ids[i]:
				"continue":
					menu.hide()
					if Game.load_game():
						_start_day()
					else:
						_show_title()
				"new":
					_open_menu("pacing", "HOW SHOULD TIME PASS?", PackedStringArray(PACING_ITEMS))
				"import":
					_open_import_dialog()
				"options":
					_menu_options()
				"help":
					Game.help_panel.open()
		"options":
			if _options_ids[i] in ["screen", "touch", "debug", "report", "done"]:
				_change_option(i, 1)
		"pacing":
			_ctx = i
			_open_menu("difficulty", "DIFFICULTY",
				PackedStringArray(["Cozy: no game over", "Hard: bankruptcy ends the run"]))
		"difficulty":
			Game.new_game(ShopState.PACINGS[_ctx], ShopState.DIFFICULTIES[i])
			Game.save_game()
			menu.hide()
			_start_day()
			say("Your first delivery is in the backroom. Stock a shelf!")
			Game.help_panel.open()
		"shelf":
			match i:
				0: _menu_pick()
				2:
					Game.state.clear_shelf(_ctx)
					_menu_shelf(_ctx, true)
				3: _close_menu()
		"pick":
			var key: String = Game.state.inventory.sealed.keys()[i]
			var moved := Game.state.stock_shelf(_ctx, key, _msrp(key))
			say("Stocked %d." % moved)
			_menu_shelf(_ctx)
		"terminal":
			match TERMINAL_ITEMS[i][1]:
				"order": _menu_order()
				"open": _menu_open_pack()
				"backroom":
					var inv: Inventory = Game.state.inventory
					say("Backroom: %d sealed  |  %d singles  |  %d in your deck" % [
						Inventory.total(inv.sealed), Inventory.total(inv.singles), Inventory.total(inv.deck)])
				"growth": _menu_growth()
				"events": _menu_events()
				"guide": _menu_guide_sets()
				"soon": _menu_preorders()
				"options": _menu_options()
				"help": Game.help_panel.open()
				"save": say("Saved." if Game.save_game() else "Save failed!")
				"off": _close_menu()
		"order":
			var avail := Distributor.available(Packs, Game.state.date())
			if i < avail.size():
				var b: Dictionary = Packs.boosters[avail[i]]
				var credit := Game.state.on_credit() and Distributor.box_cost(b) > Game.state.cash
				if Game.state.order_box(avail[i], b):
					say(("The distributor fronted you a box of %s." if credit else "Ordered a box of %s.") % b["name"])
				else:
					say("Not enough cash.")
			_menu_order(true)
		"open":
			_open_pack(_list_keys[i])
		"case":
			match i:
				0: _menu_browse()
				2: _close_menu()
		"browse":
			_menu_single(_list_keys[i])
		"single":
			var key: String = _list_keys[0]
			match i:
				0: _view("SINGLE", [_printing_for_view(key)], func(): _menu_single(key))
				1:
					Game.state.inventory.move_to_deck(key)
					say("Moved to your deck pool.")
					_menu_browse(true)
				3: _menu_browse(true)
		"locals_join":
			if i == 0:
				menu.hide()
				if str(Game.state.event_tonight.get("kind", "")) == "sealed":
					_join_sealed()
				else:
					_join_locals()
			else:
				_finish_day()
		"talk":
			var c := _talk_target
			_talk_target = null
			if not is_instance_valid(c):
				_close_menu()
				return
			match i:
				0:
					_close_menu()
					_chat(c)
				1: _challenge(c)
				_: _close_menu()
		"ante":
			_choose_ante(i)
		"table":
			match i:
				0: _menu_deck()
				1: _menu_deck_add()
				2: _say_deck_check()
				3: _practice_duel() if _engine_ready() else _show_field_preview()
				4: _close_menu()
		"deck":
			_menu_deck_card(_list_keys[i])
		"deckcard":
			var key: String = _list_keys[0]
			match i:
				0: _view("DECK", [_printing_for_view(key)], func(): _menu_deck_card(key))
				1:
					Game.state.inventory.move_to_singles(key)
					say("Back in the case.")
					_menu_deck(true)
				2: _menu_deck(true)
		"deckadd":
			_add_to_deck(_list_keys[i])
		"growth":
			_choose_growth(i)
		"events":
			_choose_event(i)
		"guide_sets":
			_menu_guide(_list_keys[i])
		"preorder":
			var uid: String = _list_keys[i]
			var b: Dictionary = Packs.boosters[uid]
			if Game.state.preorder(uid, b):
				say("Pre-ordered a box of %s." % b["name"])
			elif int(Game.state.preorders.get(uid, 0)) >= Game.state.preorder_allocation():
				say("That's your full allocation. More reputation, more boxes.")
			else:
				say("Not enough cash.")
			_menu_preorders(true)
		"guide":
			var p: Dictionary = _guide_rows[i][1]
			var uid := _guide_uid
			_view("PRICE GUIDE", [{"card": Packs.cards[p["card"]], "rarity": p["rarity"], "set": p["set"],
				"number": p.get("number", "")}], func(): _menu_guide(uid, true))
		"trade":
			if i == 1:
				_view("THEIR CARDS", _seller.plan["cards"], func(): _menu_trade(_seller, true))
			else:
				_resolve_trade(i == 0)
		"buylist":
			if i == Economy.OFFERS.size():
				_view("THEIR CARDS", _seller.plan["cards"], func(): _menu_buylist(_seller, true))
			else:
				_resolve_buylist(i)


func _on_cancelled() -> void:
	match _mode:
		"shelf", "terminal": _close_menu()
		"pick": _menu_shelf(_ctx, true)
		"order", "open", "growth", "events", "guide_sets", "preorder": _menu_terminal(true)
		"guide": _menu_guide_sets(true)
		"case", "buylist", "trade", "table", "talk": _close_menu()
		"ante":
			_pending_duel = {}
			_close_menu()
		"locals_join": _finish_day()
		"deck", "deckadd": _menu_table(true)
		"deckcard": _menu_deck(true)
		"browse": _menu_case(true)
		"single": _menu_browse(true)
		"options": _close_options()
		"pacing": _show_title()
		"difficulty": _open_menu("pacing", "HOW SHOULD TIME PASS?", PackedStringArray(PACING_ITEMS))


func _on_adjusted(i: int, delta: int) -> void:
	if _mode == "options":
		if _options_ids[i] in ["music", "sfx", "screen", "touch"]:
			_change_option(i, delta)
		return
	if _mode == "events" and i == 0:
		var st: ShopState = Game.state
		st.event_fee = clampi(st.event_fee + delta * Events.FEE_STEP, 0, Events.FEE_MAX)
		if st.event_tonight.get("kind", "") == "locals":
			st.event_tonight["fee"] = st.event_fee
		_menu_events(true)
		return
	if _mode == "case" and i == 1:
		Game.state.singles_markup = clampi(Game.state.singles_markup + delta * 10, 50, 300)
		_menu_case(true)
		return
	if _mode != "shelf" or i != 1 or Game.state.shelves[_ctx]["product"] == "":
		return
	var step := PRICE_STEP * (4 if Input.is_action_pressed("gba_l") else 1)
	Game.state.set_price(_ctx, int(Game.state.shelves[_ctx]["price"]) + delta * step)
	_menu_shelf(_ctx, true)
