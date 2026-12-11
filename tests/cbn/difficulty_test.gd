## Difficulty settings (presets, profiles, the saved copy, permadeath, a
## custom base), "Show orders", pixel scaling, reversing into zombies, raid
## vehicles coming home on their own, "Grab", and the debug log file.
extends "res://tests/lib/test_case.gd"
const V = preload("res://scripts/vehicles/vehicles.gd")
const Drive = preload("res://tests/cbn/vehicle_driving_test.gd")
const D = preload("res://scripts/core/difficulty.gd")
const PF = preload("res://scripts/core/pixel_filter.gd")
const SaveGame = preload("res://scripts/game/save_game.gd")




func sim(w, secs: float) -> void:
	for i in int(secs / 0.05):
		w._tick(0.05)


## Zombies well inside the vehicle's parts (a quarter tile in from its
## outline: not just leaning on its side), ticks each.
func _inside(car, zs: Array, acc: Dictionary) -> void:
	var inv := Transform2D(car.facing, car.position).affine_inverse()
	var q: float = car.T() * 0.25
	for z in zs:
		if not is_instance_valid(z) or not z.alive:
			continue
		var l: Vector2 = inv * z.position
		var deep := true
		for off in [Vector2(q, 0), Vector2(-q, 0), Vector2(0, q), Vector2(0, -q)]:
			if car._mount_under(l + off) == null:
				deep = false
		if deep:
			acc[z] = int(acc.get(z, 0)) + 1


func run(main) -> void:
	var w = main.world
	var map = w.map
	var hud = main.hud
	w.horde.next_time = Game.time + 1e9
	var t26 = Drive.new()
	t26.kill_all(w)

	# ------------------------------------------------------------ show orders
	check("orders shown by default", w.show_orders == true)
	var om = load("res://scripts/ui/orders_menu.gd")
	check("the orders menu has a Show orders box", FileAccess.get_file_as_string(om.resource_path).contains("\"Show orders\""))
	w.toggle_defense_point(w.base_center + Vector2i(2, 2))
	w.show_orders = false
	var snap: Dictionary = SaveGame.snapshot(main)
	check("Show orders is saved", snap.base.get("show_orders", true) == false)
	w.show_orders = true
	w.toggle_defense_point(w.base_center + Vector2i(2, 2))

	# ------------------------------------------------------------ pixel scaling
	var was_filter: String = Settings.pixel_filter
	Settings.pixel_filter = "smooth"
	var ts = load("res://scripts/core/tileset.gd").new()
	var tdir: String = Content.available_tilesets().get("RetroDaysTileset", {}).get("path", "")
	if tdir != "":
		ts.load_dir(tdir)
		var sp = ts._sprite(5)
		var sheet: Dictionary = ts.sheets[0]
		check("smooth pixels: sprites come from a padded copy of the sheet", sp != null and sheet.has("ptex") and sp[0] == sheet.ptex and int(sp[1].position.x) % (sheet.sw + 2) == 1,
			[sp[1] if sp != null else null, sheet.sw])
		if sheet.has("ptex") and sheet.ptex != null:
			var img: Image = sheet.ptex.get_image()
			var r: Rect2 = sp[1]
			var inside: Color = img.get_pixel(int(r.position.x), int(r.position.y) + 3)
			var pad: Color = img.get_pixel(int(r.position.x) - 1, int(r.position.y) + 3)
			check("…its edge pixels repeated round it (no seams between tiles)", inside.is_equal_approx(pad) or (inside.a == 0.0 and pad.a == 0.0), [inside, pad])
	Settings.pixel_filter = was_filter
	Settings.pixel_zoom = true
	check("pixel-perfect zoom snaps to whole steps", is_equal_approx(PF.snap_zoom(1.37), 1.0) and is_equal_approx(PF.snap_zoom(2.6), 3.0) and is_equal_approx(PF.snap_zoom(0.45), 0.5),
		[PF.snap_zoom(1.37), PF.snap_zoom(2.6), PF.snap_zoom(0.45)])
	w.zoom_f = 1.0
	check("…and the wheel goes 1 → 2 → 1 → 1/2", is_equal_approx(w._zoom_step(1), 2.0) and is_equal_approx(w._zoom_step(-1), 0.5), [w._zoom_step(1), w._zoom_step(-1)])
	Settings.pixel_zoom = false
	check("the smooth filter's shader compiles to something", PF.material() != null and PF.material().shader.code.contains("fwidth"))

	# ------------------------------------------------------------ reversing into zombies
	var area: Vector2i = t26.clear_area(w, w.base_center + Vector2i(0, 26), 60, 14)
	var drv = w.survivors[1]
	drv._cancel_job()
	var car = t26.ready_car(w, "armored_car", area + Vector2i(10, 0), 0.0, drv)
	var back: Vector2i = car.mount_cell(Vector2i(int(car.stats().xmin), 0))
	var zs: Array = []
	for k in range(3, 20, 2):
		for dy in [-1, 0, 1]:
			var zc: Vector2i = back + Vector2i(-k, dy)
			var z = w.spawn_monster("mon_zombie", zc, true)
			z.position = map.center(zc)
			zs.append(z)
	var inside := {}
	var p0: Vector2 = car.position
	for i in 200:
		car.throttle = -1.0
		w._tick(0.05)
		_inside(car, zs, inside)
	var stuck := 0
	for z in inside:
		if inside[z] > 20:
			stuck += 1
	check("an Armored Car reversing through zombies: none end up inside it (more than a moment)", stuck == 0, [inside.size(), stuck])
	check("…and it still backs through them", car.position.distance_to(p0) > map.T * 4.0, car.position.distance_to(p0) / map.T)
	car.throttle = 0.0
	car.unboard(drv)
	w.remove_vehicle(car)   # (out of the way of the next one)
	t26.kill_all(w)
	# forward, fast
	var c2 = t26.ready_car(w, "car", area + Vector2i(-25, 0), 0.0, drv)
	var front: Vector2i = c2.mount_cell(Vector2i(int(c2.stats().xmax), 0))
	zs.clear()
	for k in range(8, 30, 3):
		for dy in [-1, 0, 1]:
			var z2 = w.spawn_monster("mon_zombie", front + Vector2i(k, dy), true)
			z2.position = map.center(front + Vector2i(k, dy))
			zs.append(z2)
	inside.clear()
	for i in 160:
		c2.throttle = 1.0
		w._tick(0.05)
		_inside(c2, zs, inside)
	stuck = 0
	for z in inside:
		if inside[z] > 20:
			stuck += 1
	check("…nor a car driving into them", stuck == 0, [inside.size(), stuck])
	c2.throttle = 0.0
	c2.unboard(drv)
	t26.kill_all(w)

	# ------------------------------------------------------------ raid vehicles
	var cart = null
	for vh in w.vehicles:
		if vh.draggable():
			cart = vh
	if cart == null:
		cart = w.spawn_vehicle("shopping_cart", area + Vector2i(0, 3), 0.0, 0, 0)
	var site0: Dictionary = w.site
	w.site = {"party_vehicles": [float(cart.uid)]}   # (as after loading a save: floats)
	check("what the party came in goes home by itself once the place is clear (even after loading)", cart in w.vehicles_to_take(), w.party_vehicle_uids())
	var thr = w.spawn_monster("mon_zombie", area + Vector2i(-20, 5), true)
	check("…but not with monsters about (nobody pulling it)", not cart in w.vehicles_to_take() and cart in w.party_vehicles_left())
	thr.hp = 0.0
	thr.die()
	w.site = site0
	var hud_src: String = FileAccess.get_file_as_string("res://scripts/ui/hud.gd")
	check("the leave dialog says what stays behind", hud_src.contains("Left behind:"))

	# ------------------------------------------------------------ grab
	var gs = w.survivors[2]
	gs._cancel_job()
	gs.position = map.center(cart.mount_cell(Vector2i.ZERO) + Vector2i(0, 1))
	w.select(gs)
	hud.open_context(gs, cart.mount_cell(Vector2i.ZERO))
	var tx: Array = t26.ctx_texts(hud)
	check("a cart's right-click menu has Grab", tx.any(func(t): return str(t).begins_with("Grab the")), tx)
	gs.start_drag(cart)
	hud.open_context(gs, cart.mount_cell(Vector2i.ZERO))
	tx = t26.ctx_texts(hud)
	check("…and Let go once grabbed", tx.any(func(t): return str(t).begins_with("Let go of the")) and not tx.any(func(t): return str(t).begins_with("Grab the")), tx)
	gs.release_drag()
	if hud._ctx != null:
		hud._ctx.queue_free()
		hud._ctx = null

	# ------------------------------------------------------------ debug log
	check("the debug log has a file", Game.log_path != "" and FileAccess.file_exists(Game.log_path), Game.log_path)
	Game.dlog("test", "r41 marker 12345")
	print("r41 printed line 67890")
	await get_tree().process_frame
	await get_tree().process_frame
	Game._log_file.flush()
	var txt: String = FileAccess.get_file_as_string(Game.log_path)
	check("…with what the game logs and what's printed", txt.contains("r41 marker 12345") and txt.contains("r41 printed line 67890"))
	check("…and a header (versions, video card)", txt.contains("Godot") and txt.contains("Renderer"))
	var snap0: bool = Settings.pixel_snap
	Settings.pixel_snap = not snap0
	Settings.save()
	Settings.pixel_snap = snap0
	Settings.save()
	check("settings changes are logged", Game.debug_log.any(func(e): return e.kind == "settings" and str(e.text).contains("pixel_snap")))
	check("vehicle crashes and horde details are logged", FileAccess.get_file_as_string("res://scripts/vehicles/vehicle.gd").contains("Game.dlog(\"vehicle\"") and FileAccess.get_file_as_string("res://scripts/game/horde.gd").contains("Game.dlog(\"horde\""))

	# ------------------------------------------------------------ difficulty
	check("Normal is the data as it is", D.clean({}).is_empty() and D.name_of({}) == "Normal" and is_equal_approx(float(Content.balance().horde.budget_base), float(D._raw("horde.budget_base"))))
	var bad: Array = []
	for o in D.OPTIONS:
		if o.kind in ["set"]:
			if D._raw(str(o.path)) == null:
				bad.append(o.key)
		elif o.kind == "mult":
			for p in o.paths:
				var ps := str(p)
				if ps.begins_with("difficulty."):
					continue
				if ps.ends_with(".*"):
					ps = ps.substr(0, ps.length() - 2)
				if D._raw(ps) == null:
					bad.append(o.key + ":" + ps)
	check("every option points at a real setting", bad.is_empty(), bad)
	check("options are in tabs", D.OPTIONS.all(func(o): return o.tab in D.TABS) and D.TABS.size() >= 6)
	var hard := D.preset("Hard")
	check("Hard and Easy are presets (and recognised)", D.name_of(hard) == "Hard" and D.name_of(D.preset("Easy")) == "Easy" and not hard.is_empty())
	Game.set_difficulty(hard)
	check("Hard: bigger hordes", float(Content.balance().horde.budget_base) > float(D._raw("horde.budget_base")) * 1.3)
	check("Hard: less loot (the whole curve)", float(Content.balance().exploration.item_spawn_rate[1][1]) < 1.0)
	var zh = w.spawn_monster("mon_zombie", area + Vector2i(5, 5), true)
	check("Hard: tougher monsters", zh.max_hp > float(Content.monsters["mon_zombie"].hp))
	zh.hp = 0.0
	zh.die()
	snap = SaveGame.snapshot(main)
	check("the game's difficulty is saved", snap.get("difficulty", {}) == Game.difficulty)
	Game.set_difficulty({})
	check("…back to Normal", is_equal_approx(float(Content.balance().horde.budget_base), float(D._raw("horde.budget_base"))))
	var custom := {"horde_size": 2.0, "loot": 0.5, "ev_bandits": 0.0, "permadeath": true}
	check("custom values are kept, Normal ones dropped", D.clean({"horde_size": 1.0, "loot": 0.5}).size() == 1 and D.name_of(custom) == "Custom")
	var err := D.save_profile("r41 test profile", custom)
	check("a profile saves", err == "" and "r41 test profile" in D.profiles(), err)
	var back_p := D.load_profile("r41 test profile")
	check("…and loads the same", back_p.size() == custom.size() and back_p.horde_size == 2.0 and back_p.permadeath == true, back_p)
	check("…the built-in ones can't be overwritten", D.save_profile("Hard", custom) != "")
	D.delete_profile("r41 test profile")
	check("…and it can be deleted", not "r41 test profile" in D.profiles())
	Game.set_difficulty({"ev_bandits": 0.0})
	check("an event can be turned off", float(Content.balance().horde.events.bandits) == 0.0)
	Game.set_difficulty({"lock": true})
	check("lock difficulty: locked once the game runs", D.locked())
	var DP = load("res://scripts/ui/difficulty_panel.gd")
	var panel = DP.new("game", Game.difficulty)
	add_child(panel)
	await get_tree().process_frame
	check("…the window is read-only then", panel._read_only)
	panel.queue_free()
	Game.set_difficulty({})
	var panel2 = DP.new("new", {})
	add_child(panel2)
	await get_tree().process_frame
	check("the difficulty window builds (every tab, the base list)", panel2._rows.size() >= D.OPTIONS.size() - 1 and panel2._outpost_list != null and panel2._outpost_list.item_count > 100, [panel2._rows.size(), panel2._outpost_list.item_count if panel2._outpost_list else -1])
	panel2._on_profile(0)   # Easy
	check("…picking a preset sets its values", D.name_of(panel2.vals) == "Easy")
	panel2.queue_free()
	check("the new game screen passes the difficulty on", FileAccess.get_file_as_string("res://scripts/ui/new_game.gd").contains("cfg[\"difficulty\"]"))

	# ------------------------------------------------------------ permadeath
	Game.set_difficulty({"permadeath": true})
	Game.start_config["perma_save"] = "r41 permadeath test"
	main.perma_save("test")
	var pth: String = SaveGame.file_for("r41 permadeath test")
	var h: Dictionary = SaveGame.read_header(pth)
	check("permadeath: its one save is written", FileAccess.file_exists(pth) and h.get("permadeath", false) == true, h)
	Game.game_over = true
	main.perma_save("fallen")
	Game.game_over = false
	var lerr: String = main.load_game(pth)
	check("…a fallen colony's save is kept but can't be continued", FileAccess.file_exists(pth) and lerr.contains("fallen"), lerr)
	SaveGame.delete(pth)
	Game.set_difficulty({})
	Game.start_config.erase("perma_save")
	w = main.world

	# ------------------------------------------------------------ custom base
	var hid := ""
	for c in D.outpost_choices():
		if c.id.begins_with("house_") and not c.id.contains("roof") and not c.id.contains("base"):
			hid = c.id
			break
	check("(a house to build a base from)", hid != "", hid)
	# (the map alone: a whole new game would start this test over)
	var Mapgen = load("res://scripts/world/mapgen.gd")
	var MapData = load("res://scripts/world/map_data.gd")
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	Game.set_difficulty({"outpost": hid, "outpost_radius": 20})
	var bp: Dictionary = Mapgen.base_plan(rng)
	var md = MapData.new()
	md.setup(bp.size.x, bp.size.y, map.T, int(bp.zmin), int(bp.zmax))
	var info: Dictionary = Mapgen.generate_base(md, rng, bp)
	var osz: Vector2i = info.rect.size
	check("a custom base: built from the CBN tile's mapgen", bp.has("plan") and osz.x >= 24 and osz.x <= 24 * 4, [bp.keys(), info.rect])
	check("…the woods round it as wide as asked", md.lw == osz.x + 40, [md.lw, osz])
	var walls := 0
	for y in range(info.rect.position.y, info.rect.end.y):
		for x in range(info.rect.position.x, info.rect.end.x):
			var tid: String = md.ter_id(Vector2i(x, y))
			if tid.contains("wall") or tid.contains("floor"):
				walls += 1
	check("…the house is there (walls and floors)", walls > 20, walls)
	check("…the survivors start on open ground in it", md.passable_s(info.spawn), info.spawn)
	Game.set_difficulty({})
	var bp2: Dictionary = Mapgen.base_plan(rng)
	check("Normal: the usual base and map", bp2.size == Vector2i(120, 110) and bp2.osize == Vector2i(42, 40) and bp2.has("mg"), [bp2.size, bp2.osize])
	var src: String = FileAccess.get_file_as_string("res://scripts/world/world.gd")
	check("the world builds its base from that plan", src.contains("Mapgen.base_plan(rng)") and src.contains("generate_base(map, rng, bp)"))

	finish()
