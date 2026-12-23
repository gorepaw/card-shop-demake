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

var phase := Phase.TITLE
var minute := float(START_MIN)
var spawn_minutes: Array[float] = []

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
var info_panel: PanelContainer
var info_label: Label

var _mode := ""
var _ctx := 0
var _ticker := ""
var _ticker_time := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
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
	if Game.state == null:
		_show_title()
	else:
		_start_day()
	_dev_flags()


func _dev_flags() -> void:
	if Game.state == null:
		return
	if Game.has_user_flag("--stock-shelves"):
		for i in Game.state.shelves.size():
			for key in Game.state.inventory.sealed.keys():
				if Game.state.stock_shelf(i, key, _msrp(key)) > 0:
					break
	if Game.has_user_flag("--skip-to-open"):
		minute = OPEN_MIN
	if Game.has_user_flag("--open-pack"):
		var keys: Array = Game.state.inventory.sealed.keys()
		if not keys.is_empty():
			_open_pack(keys[0])
	elif Game.has_user_flag("--terminal"):
		_menu_order()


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
	if _ticker_time > 0.0:
		_ticker_time -= delta
		hint.text = _ticker
		hint.add_theme_color_override("font_color", UITheme.C_HUD_GOLD)
		return
	hint.add_theme_color_override("font_color", UITheme.C_HUD)
	if phase != Phase.DAY:
		hint.text = ""
		return
	var st := _station_at(player.facing_point())
	if not st.is_empty():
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
			return "Register: %d waiting  (Z: ring up)" % queue.size() if not queue.is_empty() else "Register: nobody waiting"
		"singles":
			return "Singles case: %d cards in stock" % Inventory.total(Game.state.inventory.singles)
		"play_table":
			return "Play area: duels arrive with the rules engine"
	return ""


# ------------------------------------------------------------------ day flow

func _start_day() -> void:
	phase = Phase.DAY
	info_panel.hide()
	minute = float(START_MIN)
	spawn_minutes.clear()
	for n in Economy.visitors_for_day(Game.state.reputation, Game.rng):
		spawn_minutes.append(Game.rng.randf_range(OPEN_MIN, LAST_SPAWN_MIN))
	spawn_minutes.sort()
	player.position = ShopLayout.PLAYER_START
	_set_paused(false)
	var today: String = Game.state.date()
	var week_ago := GameDate.add_days(today, -7)
	for uid in Distributor.available(Packs, today):
		if str(Packs.boosters[uid].get("release_date", "")) > week_ago:
			say("New release: %s! Order it at the terminal." % Packs.boosters[uid]["name"])


func _process(delta: float) -> void:
	_update_hud()
	_update_hint(delta)
	if phase != Phase.DAY or get_tree().paused:
		return
	Engine.time_scale = 4.0 if Input.is_action_pressed("gba_r") else 1.0
	var mins := delta / MINUTE_SECONDS
	minute += mins
	ShopLayout.set_door(layout["tiles"], layout["door_cells"], minute >= OPEN_MIN and minute < CLOSE_MIN)
	while not spawn_minutes.is_empty() and spawn_minutes[0] <= minute:
		spawn_minutes.pop_front()
		_spawn_customer()
	for c in queue.duplicate():
		if c.plan.get("in_line", false):
			c.patience -= mins
			if c.patience <= 0.0:
				_give_up(c)
	if minute >= CLOSE_MIN and spawn_minutes.is_empty() and customers.is_empty():
		_end_day()


func _end_day() -> void:
	phase = Phase.SUMMARY
	_set_paused(true)
	var date: String = Game.state.date()
	var s: Dictionary = Game.state.close_day()
	var lines := PackedStringArray([
		"CLOSED  %s" % GameDate.pretty(date), "",
		"Visitors        %d" % s["visitors"],
		"Items sold      %d" % s["packs_sold"],
		"Revenue         %s" % GameDate.money(s["revenue"]),
		"Spent (+rent)   %s" % GameDate.money(s["spent"]),
		"Walked out: empty %d  pricey %d  line %d" % [s["left_empty"], s["left_pricey"], s["left_waiting"]],
		"Reputation      %+.1f" % s["rep_delta"],
		"Cash            %s" % GameDate.money(s["cash_end"]),
	])
	if s["best_pull"] != "":
		lines.append("Best pull: " + s["best_pull"])
	if Game.state.is_bankrupt():
		phase = Phase.GAME_OVER
		lines.append_array(["", "BANKRUPT. The shop is closed for good.", "Z: back to title"])
		Game.delete_save()
	else:
		Game.save_game()
		lines.append_array(["", "Z: next day (saved)"])
	info_label.text = "\n".join(lines)
	info_panel.show()


func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed("gba_a"):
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

func _spawn_customer() -> void:
	var c := Customer.new(Game.rng)
	c.position = ShopLayout.DOOR_OUT
	layout["sorted"].add_child(c)
	customers.append(c)
	c.tree_exited.connect(func(): customers.erase(c))
	Game.state.today["visitors"] += 1
	var browse := Vector2(Game.rng.randf_range(40, 260), ShopLayout.AISLE_Y)
	c.walk([ShopLayout.DOOR_IN, Vector2(ShopLayout.DOOR_IN.x, ShopLayout.AISLE_Y), browse], _on_browsed)


func _on_browsed(c: Customer) -> void:
	var plan := Economy.decide(Game.state, Packs.boosters, Game.rng)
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
		queue.append(c)
		c.patience = PATIENCE_MIN
		c.walk([
			Vector2(c.position.x, ShopLayout.AISLE_Y),
			Vector2(ShopLayout.QUEUE_LANE_X, ShopLayout.AISLE_Y),
			Vector2(ShopLayout.QUEUE_LANE_X, ShopLayout.QUEUE_Y),
			ShopLayout.queue_spot(queue.find(c)),
		], _on_in_line)
	else:
		var reason: String = c.plan["reason"]
		Game.state.today["left_" + reason] += 1
		c.say({"empty": "...", "pricey": "$$?!", "browsing": "hmm"}[reason])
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


func _serve() -> void:
	if queue.is_empty() or not queue[0].plan.get("in_line", false):
		say("Nobody's at the register.")
		return
	var c: Customer = queue.pop_front()
	var plan := c.plan
	Game.state.record_sale(plan["qty"], plan["price"])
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
	var shelf: Dictionary = Game.state.shelves[c.plan["shelf"]]
	if shelf["product"] == c.plan["product"]:
		shelf["count"] += c.plan["qty"]
	else:
		Inventory.add(Game.state.inventory.sealed, c.plan["product"], c.plan["qty"])
	c.say("ugh..", 1.6)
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


func _on_interact(point: Vector2) -> void:
	if phase != Phase.DAY:
		return
	var st := _station_at(point)
	if st.is_empty():
		return
	match st["kind"]:
		"shelf": _menu_shelf(st["index"])
		"terminal": _menu_terminal()
		"register": _serve()
		"singles": say("Selling singles from the case is coming next.")
		"play_table": say("No duels yet: the rules engine lands in M3.")


func _product_label(key: String) -> String:
	var parts := Inventory.split_sealed(key)
	var b: Dictionary = Packs.boosters.get(parts[0], {})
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
	var items := PackedStringArray(["New shop"])
	if FileAccess.file_exists(Game.SAVE_PATH):
		items.insert(0, "Continue")
	_open_menu("title", "CARD SHOP DEMAKE", items)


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
		PackedStringArray(["Order stock", "Open a pack", "Backroom", "Coming soon", "Save game", "Log off"]), keep)


func _menu_order(keep := false) -> void:
	var items := PackedStringArray()
	var today: String = Game.state.date()
	for uid in Distributor.available(Packs, today):
		var b: Dictionary = Packs.boosters[uid]
		items.append("%s %s  %s/%d" % [_product_label(Inventory.sealed_key(uid, Distributor.edition_for(b, today))),
			str(b.get("product_type", "booster")).substr(0, 7), GameDate.money(Distributor.box_cost(b)), Distributor.box_size(b)])
	if items.is_empty():
		items.append("(nothing released yet)")
	_open_menu("order", "ORDER  cash %s" % GameDate.money(Game.state.cash), items, keep)


func _menu_open_pack(keep := false) -> void:
	var items := PackedStringArray()
	for k in Game.state.inventory.sealed:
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
	menu.hide()
	_set_paused(true)
	_mode = "viewing"
	card_view.show_pulls(_product_label(key), pulls)


func _on_card_view_closed() -> void:
	_menu_open_pack(true)


func _on_chosen(i: int) -> void:
	match _mode:
		"title":
			if FileAccess.file_exists(Game.SAVE_PATH) and i == 0:
				menu.hide()
				if Game.load_game():
					_start_day()
				else:
					_show_title()
			else:
				_open_menu("pacing", "HOW SHOULD TIME PASS?", PackedStringArray(PACING_ITEMS))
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
			match i:
				0: _menu_order()
				1: _menu_open_pack()
				2:
					var inv: Inventory = Game.state.inventory
					say("Backroom: %d sealed  |  %d singles  |  %d in your deck" % [
						Inventory.total(inv.sealed), Inventory.total(inv.singles), Inventory.total(inv.deck)])
				3:
					var soon := Distributor.upcoming(Packs, Game.state.date(), 1)
					if soon.is_empty():
						say("No more releases announced.")
					else:
						var b: Dictionary = Packs.boosters[soon[0]]
						say("Next release: %s (%s)" % [b["name"], GameDate.short(b["release_date"])])
				4: say("Saved." if Game.save_game() else "Save failed!")
				5: _close_menu()
		"order":
			var avail := Distributor.available(Packs, Game.state.date())
			if i < avail.size():
				var b: Dictionary = Packs.boosters[avail[i]]
				say(("Ordered a box of %s." % b["name"]) if Game.state.order_box(avail[i], b) else "Not enough cash.")
			_menu_order(true)
		"open":
			_open_pack(Game.state.inventory.sealed.keys()[i])


func _on_cancelled() -> void:
	match _mode:
		"shelf", "terminal": _close_menu()
		"pick": _menu_shelf(_ctx, true)
		"order", "open": _menu_terminal(true)
		"pacing": _show_title()
		"difficulty": _open_menu("pacing", "HOW SHOULD TIME PASS?", PackedStringArray(PACING_ITEMS))


func _on_adjusted(i: int, delta: int) -> void:
	if _mode != "shelf" or i != 1 or Game.state.shelves[_ctx]["product"] == "":
		return
	var step := PRICE_STEP * (4 if Input.is_action_pressed("gba_l") else 1)
	Game.state.set_price(_ctx, int(Game.state.shelves[_ctx]["price"]) + delta * step)
	_menu_shelf(_ctx, true)
