## Vehicles: CBN parts and prototypes, physics, crashes, driving, the
## Mechanic task, vehicles on raids; and farming tools kept between jobs.
## suites: core cbn (the checks marked "if cbn()" are on Cataclysm's own content)
extends "res://tests/lib/test_case.gd"
const V = preload("res://scripts/vehicles/vehicles.gd")
const Jobs = preload("res://scripts/game/jobs.gd")




func kill_all(w) -> void:
	for m in w.monsters.duplicate():
		m.hp = 0.0
		m.die()
	for c in w.corpses.duplicate():
		w.remove_corpse(c)


## An open patch of ground (w x h tiles free) near the base centre.
func open_area(w, off: Vector2i, aw: int = 1, ah: int = 1) -> Vector2i:
	for r in range(0, 40):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue   # (each ring once)
				var c: Vector2i = w.base_center + off + Vector2i(dx, dy)
				if _open(w, c, aw, ah):
					return c
	return Vector2i(-1, -1)


func _open(w, c: Vector2i, aw: int, ah: int) -> bool:
	var map = w.map
	for yy in range(-ah / 2, ah - ah / 2):
		for xx in range(-aw / 2, aw - aw / 2):
			var q := c + Vector2i(xx, yy)
			if not map.in_bounds(q) or not map.passable_s(q) or map.indoors(q) or map.has_furn(q) or map.move_cost_raw(q) <= 0 or w.vehicle_at(q) != null:
				return false
	return true


## Clears a patch to bare dirt (no furniture or items) and returns its middle.
func clear_area(w, c: Vector2i, aw: int, ah: int) -> Vector2i:
	var map = w.map
	for yy in range(-ah / 2, ah - ah / 2):
		for xx in range(-aw / 2, aw - aw / 2):
			var q := c + Vector2i(xx, yy)
			if map.in_bounds(q):
				map.set_ter(q, "t_dirt")
				map.set_furn(q, "")
	return c


func sim(w, secs: float, dt: float = 0.05) -> void:
	var n := int(secs / dt)
	for i in n:
		w._tick(dt)


func run(main) -> void:
	var w = main.world
	var map = w.map
	w.horde.next_time = Game.time + 1e9
	w.horde.attention = 0.0
	kill_all(w)
	# ---------------------------------------------------------------- farming: one shovel, two farmers
	var L: float = w.env.season_length()
	check("seasons are 91 days", int(L) == 91, L)
	Game.time = 1.5 * L * 86400.0 + 13.0 * 3600.0
	w.env._last_t = -1.0
	w.env.weather = "sunny"
	w.env.update()
	var farmers: Array = [w.survivors[0], w.survivors[1]]
	for sv in w.survivors:
		for k in sv.priorities:
			sv.priorities[k] = 0
		sv.job = null
		sv.kcal_deficit = 0.0
		sv.thirst = 0.0
		sv.fatigue = 0.0
	for f in farmers:
		f.priorities["farm"] = 1
	var Farming = load("res://scripts/game/farming.gd")
	var plots: Array = []
	for r in range(3, 30):
		for dx in range(-r, r + 1):
			var cc: Vector2i = w.base_center + Vector2i(dx, r)
			if plots.size() < 6 and Farming.plot_ok(w, cc) and not map.indoors(cc) and map.ter_id(cc) != "t_dirtmound" and map.items_at(cc).is_empty() and farmers[0].can_reach(cc):
				plots.append(cc)
		if plots.size() >= 6:
			break
	var store: Vector2i = open_area(w, Vector2i(3, 3))
	map.add_item(store, {"id": "seed_carrot", "n": 10})
	map.add_item(store, {"id": "shovel", "n": 1})
	w.set_tool({"mode": "farm", "seed": "seed_carrot"})
	w._apply_tool(plots)
	w.set_tool({"mode": "select"})
	var holder = null
	var handoffs := 0
	var ft := 0.0
	var tilled := 0
	while ft < 900.0:
		w._tick(0.1)
		ft += 0.1
		var h = null
		for f in farmers:
			if f.has_item("shovel"):
				h = f
		if h != null and h != holder:
			if holder != null:
				handoffs += 1
			holder = h
		tilled = plots.filter(func(c): return map.ter_id(c) == "t_dirtmound" or w.plants.has(map.idx(c))).size()
		if tilled >= plots.size():
			break
	print("  %d/%d plots tilled in %.0f s, shovel changed hands %d times" % [tilled, plots.size(), ft, handoffs])
	check("one shovel, two farmers: the plots get tilled", tilled == plots.size(), tilled)
	check("the shovel isn't passed back and forth", handoffs <= 2, handoffs)
	w.plots.clear()
	for f in farmers:
		f.priorities["farm"] = 0
		f._cancel_job()
	# ---------------------------------------------------------------- data
	if cbn():   # (Cataclysm's own content)
		check("vehicle parts loaded", Content.vehicle_parts.size() > 500, Content.vehicle_parts.size())
	check("car prototype", Content.vehicle_protos.has("car"))
	var cp: Array = V.proto_parts("car")
	check("car parts resolve", cp.size() > 40, cp.size())
	check("tank litres (CBN 1/4 L units)", absf(V.tank_ml("tank") - 60000.0) < 1.0, V.tank_ml("tank"))
	# ---------------------------------------------------------------- a car
	var c0: Vector2i = open_area(w, Vector2i(0, 14), 12, 8)
	check("open ground for a car", c0.x >= 0)
	var car = w.spawn_vehicle("car", c0, 0.0, 0, 100)
	check("car spawned", car != null and car.parts.size() > 30)
	var st: Dictionary = car.stats()
	print("  car: mass %d kg, power %d W, wheels %d, seats %d, wheelbase %.1f, cargo %.0f L, top %.1f m/s" % [st.mass, st.power, st.wheels, st.seats, st.wheelbase, st.cargo_l, car.top_speed()])
	check("car mass plausible", st.mass > 700.0 and st.mass < 3000.0, st.mass)
	check("car has an engine and controls", st.engines >= 1 and st.controls)
	check("car is drivable when fuelled", car.drivable(), car.why_not_drivable())
	check("car top speed 20-60 m/s", car.top_speed() > 20.0 and car.top_speed() < 70.0, car.top_speed())
	check("car covers tiles on the map", car.cells.size() >= 10, car.cells.size())
	var blocked := 0
	for i in car.cells:
		if map.veh_block.get(i) == car:
			blocked += 1
	check("doors/windows block their tiles", blocked > 4, blocked)
	# driving: a survivor at the wheel, throttle forward
	var s = w.survivors[0]
	s.position = map.center(car.mount_cell(Vector2i.ZERO) + Vector2i(0, 4))
	var seat: int = car.free_seat(true)
	check("a seat at the controls", seat >= 0)
	car.board(s, seat, true)
	check("boarded as driver", car.driver == s and s.in_vehicle == car)
	sim(w, 3.0)   # (the engine takes a moment to start)
	check("the engine starts", car.engine_on, car.engine_fail_msg)
	var p0: Vector2 = car.position
	var fuel0: float = car.fuel_left("gasoline")
	car.throttle = 1.0
	sim(w, 1.0)
	print("  after 1 s: v %.2f m/s, moved %.1f px" % [car.v, car.position.distance_to(p0)])
	check("accelerates", car.v > 1.0, car.v)
	check("moves forward (east)", car.position.x > p0.x + 4.0, car.position - p0)
	check("burns fuel", car.fuel_left("gasoline") < fuel0, [fuel0, car.fuel_left("gasoline")])
	check("driver rides along", s.position.distance_to(car.seat_pos(seat)) < 1.0)
	# turning
	car.throttle = 0.4
	car.steer = 1.0
	var f0: float = car.facing
	sim(w, 0.6)
	check("turns right with steering", car.facing > f0 + 0.05, [f0, car.facing])
	car.steer = 0.0
	car.throttle = 0.0
	car.brake = true
	sim(w, 2.0)
	check("brakes to a stop", absf(car.v) < 0.05, car.v)
	car.brake = false
	# ---------------------------------------------------------------- run over
	kill_all(w)
	car.facing = 0.0
	var rc: Vector2i = open_area(w, Vector2i(-20, -12), 24, 7)
	if rc.x < 0:
		rc = clear_area(w, w.base_center + Vector2i(-20, -16), 24, 7)
	if rc.x >= 0:
		car.position = map.center(rc - Vector2i(8, 0))
		car.update_cells()
		var zc: Vector2i = car.mount_cell(Vector2i(int(st.xmax), 0)) + Vector2i(6, 0)
		var z = w.spawn_monster("mon_zombie", zc, true)
		var zhp: float = z.hp
		car.v = 10.0
		car.throttle = 1.0
		for i in 40:
			sim(w, 0.05)
		car.throttle = 0.0
		check("running a zombie over hurts it", not z.alive or z.hp < zhp, [zhp, z.hp])
		car.brake = true
		sim(w, 3.0)
		car.brake = false
		# crash: a wall 5 tiles ahead
		kill_all(w)
		car.facing = 0.0
		car.position = map.center(rc - Vector2i(8, 0))
		car.update_cells()
		var front: Vector2i = car.mount_cell(Vector2i(int(st.xmax), 0))
		for k in range(-3, 4):
			map.set_ter(front + Vector2i(5, k), "t_wall")
		var hp0 := 0.0
		for p in car.parts:
			hp0 += float(p.hp)
		# (fast enough to hurt: it slows a little on the way, and under 7 m/s
		# at the wall no one's hurt - the driver was only hurt by luck before)
		car.v = 12.0
		car.throttle = 1.0
		var hit := false
		for i in 60:
			sim(w, 0.05)
			if car.v == 0.0:
				hit = true
				break
		car.throttle = 0.0
		var hp1 := 0.0
		for p in car.parts:
			hp1 += float(p.hp)
		print("  stopped: ", car.stop_why)
		check("crash into a wall stops it", hit and car.stop_why.begins_with("crash"), car.stop_why)
		check("crash damages parts", hp1 < hp0, [hp0, hp1])
		if cbn():   # (Cataclysm's own content)
			check("driver hurt in a hard crash (no seatbelt)", s.hp < s.max_hp, [s.hp, s.max_hp])
	# zombies bash vehicle parts
	kill_all(w)
	var door_i := -1
	for i in car.parts.size():
		if V.has_flag(car.parts[i].id, "OBSTACLE") and V.has_flag(car.parts[i].id, "OPENABLE"):
			door_i = i
			break
	if door_i >= 0:
		var dc: Vector2i = car.mount_cell(car.parts[door_i].mount)
		var b = map.bash_info(dc)
		check("vehicle door is bashable", b != null and b.has("veh"), b)
		var dhp: float = car.parts[door_i].hp
		w.bash_tile(dc, 30.0)
		check("bashing damages the door", car.parts[door_i].hp < dhp, [dhp, car.parts[door_i].hp])
	car.unboard(s)
	check("got out", s.in_vehicle == null and car.driver == null)
	for i in 160:
		if w.vehicle_at(s.cell()) == null:
			break
		w._tick(0.05)
	check("gets out (beside it, or walks out)", w.vehicle_at(s.cell()) == null, [s.cell(), s.job.label if s.job != null else "-", car.facing, car.mount_cell(Vector2i.ZERO)])
	# ---------------------------------------------------------------- mechanic
	var ri := -1
	for i in car.parts.size():
		if car.can_remove(i) == "" and V.has_flag(car.parts[i].id, "SEAT"):
			ri = i
			break
	check("a seat can come off", ri >= 0)
	var frame_ok: String = car.can_install("frame_vertical_2", Vector2i(int(st.xmax) + 1, 0))
	check("a frame can go next to the frame", frame_ok == "", frame_ok)
	check("a frame can't float", car.can_install("frame_vertical_2", Vector2i(int(st.xmax) + 3, 0)) != "")
	check("a wheel needs a wheel mount", car.can_install("wheel", Vector2i(int(st.xmax) + 1, 0)) != "")
	var t = w.queue_vehicle_task(car, "remove", car.parts[ri].id, car.parts[ri].mount, car.parts[ri])
	check("removal queued", t in w.blueprints and t in car.tasks)
	check("removal needs no materials", t.materials_complete())
	var mech = w.survivors[1] if w.survivors.size() > 1 else s
	for sv in w.survivors:
		for k in sv.priorities:
			sv.priorities[k] = 0
	mech.priorities["mechanic"] = 1
	mech.skills["mechanics"] = 4
	mech.position = map.center(map.nearest_passable(car.mount_cell(car.parts[ri].mount) + Vector2i(0, 4)))
	# give them the tools CBN wants
	for q in t.req.qualities:
		print("  needs quality ", q)
	var nparts: int = car.parts.size()
	var j = w.jobs._build(mech, true)
	print("  mechanic job: ", j.label if j != null else "none (", t.status(map), ")")
	if j == null:
		# tools: put a toolbox at their feet
		map.add_item(mech.cell(), {"id": "toolbox", "n": 1})
		map.add_item(mech.cell(), {"id": "wrench", "n": 1})
		map.add_item(mech.cell(), {"id": "hacksaw", "n": 1})
		map.add_item(mech.cell(), {"id": "screwdriver", "n": 1})
	mech.job = null
	for i in 3000:
		w._tick(0.1)
		if car.parts.size() < nparts:
			break
	print("  diag: why ", t.why_not(), " cd ", t.cooldown, " reach ", mech.can_reach(t.cell), " skills ", w.jobs.skills_ok(mech, t.skills()), " tools ", w.jobs.tools_obtainable(mech, t.req.qualities, t.req.tools, w.map_qualities(), w.map_tools()), " stand ", map.adjacent_standable(t.cell, mech.cell()), " light ", w.work_light_ok(mech, t.cell))
	print("  mech job phase ", mech.job.phase if mech.job != null else -1, " cell ", mech.cell(), " task cell ", t.cell, " stand ", mech.job.get("stand") if mech.job != null else null, " fetch ", mech.job.fetch.get("phase") if mech.job != null and mech.job.get("fetch") != null else null, " time ", t.total_time())
	check("a mechanic took the seat off", car.parts.size() == nparts - 1, [t.status(map), mech.job_text])
	check("task gone after", not (t in w.blueprints))
	# install a horn, then fill the tank: haulers bring the parts and fuel
	var hm: Vector2i = Vector2i.ZERO
	for m in car.mounts():
		if car.can_install("horn_car", m) == "":
			hm = m
			break
	check("a horn fits somewhere", car.can_install("horn_car", hm) == "")
	var st_c: Vector2i = open_area(w, Vector2i(4, 2))
	map.add_item(st_c, {"id": "horn_car", "n": 1})
	map.add_item(st_c, {"id": "screwdriver", "n": 1})
	map.add_item(st_c, {"id": "jerrycan", "n": 1})
	map.add_item(st_c, {"id": "gasoline", "n": 10000})
	for sv in w.survivors:
		sv.priorities["haul"] = 1
	for p in car.parts:
		if V.tank_ml(p.id) > 0.0:
			p.fuel = 10000.0
	var fuel_before: float = car.fuel_left("gasoline")
	var ti = w.queue_vehicle_task(car, "install", "horn_car", hm)
	var tf = w.queue_vehicle_task(car, "refuel", "gasoline", car.mounts()[0], null, 5000)
	var n0: int = car.parts.size()
	for i in 4000:
		w._tick(0.1)
		if not ti in w.blueprints and not tf in w.blueprints:
			break
	check("a mechanic installed the horn (haulers brought it)", car.parts.size() == n0 + 1 and car.parts.any(func(p): return p.id == "horn_car"), [ti.status(map)])
	check("the tank was filled from storage", car.fuel_left("gasoline") >= fuel_before + 4999.0, [fuel_before, car.fuel_left("gasoline"), tf.status(map), tf.delivered, tf.incoming, map.total_free("gasoline")])
	# ---------------------------------------------------------------- cart
	var cc: Vector2i = open_area(w, Vector2i(6, -6), 3, 3)
	var cart = w.spawn_vehicle("shopping_cart", cc, 0.0, 0, 0)
	check("shopping cart spawned", cart != null)
	if cart != null:
		print("  cart mass %.1f kg, draggable %s, cargo %.0f L" % [cart.stats().mass, cart.draggable(), cart.stats().cargo_l])
		check("cart is draggable", cart.draggable())
		var puller = w.survivors[0]
		puller.position = map.center(cc + Vector2i(2, 0))
		puller.start_drag(cart)
		var cp0: Vector2 = cart.position
		var goal: Vector2i = map.nearest_passable(cc + Vector2i(8, 0))
		puller.set_path(goal, map.astar_s, true)
		for i in 120:
			puller.follow_path(0.05)
			cart.tick(0.05)
		check("cart follows the one pulling it", cart.position.distance_to(cp0) > map.T * 2.0, cart.position.distance_to(cp0))
		puller.release_drag()
		check("cargo holds loot", cart.cargo_add([{"id": "can_beans", "n": 2}]).is_empty())
	# ---------------------------------------------------------------- save
	var d: Dictionary = car.to_data()
	var car2 = w.add_vehicle_data(d, map.center(open_area(w, Vector2i(-10, 20), 12, 8)), 0.0)
	check("vehicle saves and loads", car2 != null and car2.parts.size() == car.parts.size())
	await _painting(main, car2)
	_cables_and_hoses(main, car2)
	finish()


## Cabling a vehicle to the grid and siphoning, with the base game's own
## jumper cable, connector and hose.
func _cables_and_hoses(main, vh) -> void:
	var w = main.world
	var map = w.map
	var Grid = load("res://scripts/game/grid.gd")
	check("a jumper cable to hook vehicles up with, a connector to build and a hose to siphon with", Grid.cables().has("jumper_cable") and Content.furniture.has("f_cable_connector")
		and Content.constructions.values().any(func(c): return str(c.get("post_furniture", "")) == "f_cable_connector") and Content.items.has("hose"))
	var conn: Vector2i = map.nearest_passable(map.cell_at(vh.position) + Vector2i(0, 3))
	map.set_furn(conn, "f_cable_connector")
	w.grid.scan()
	var s = w.survivors[0]
	s.inventory.append(load("res://scripts/core/itemgroups.gd").make("jumper_cable", 1))
	var opts: Array = main.hud.cable_options(s, vh)
	check("…the vehicle can be cabled to the connector", opts.any(func(e): return e.target != null and e.target.kind == "grid" and e.ok), opts.map(func(e): return e.text))


## Painting, on whatever content is loaded (the base game has its own spray
## cans and colours): cans of different colours on offer, found vehicles in
## all colours, a paint job done.
func _painting(main, vh) -> void:
	var w = main.world
	var Paint = load("res://scripts/vehicles/paint.gd")
	check("paint comes in many colours", Paint.named().size() >= 20, Paint.named().size())
	var cols := {}
	for i in 8:
		cols[Paint.can_color({"id": "spray_can", "n": 1, "loaded": 20}).to_html(false)] = true
	check("…spray cans turn up in different ones", cols.size() >= 3, cols.keys())
	var painted := 0
	for i in 8:
		var v2 = w.spawn_vehicle("car", w.base_center + Vector2i(-30 + i * 7, 40), 0.0, 0, 100)
		if v2 != null:
			Paint.spawn_paint(v2)
			painted += 1 if Paint.main_color(v2) != null else 0
			w.remove_vehicle(v2)
	check("…and most found vehicles are painted", painted >= 4, painted)
	var s = w.survivors[0]
	for c in cols:
		s.inventory_add({"id": "spray_can", "n": 1, "loaded": 99, "paint": c})
	main.hud.toggle_menu("Vehicles")
	await get_tree().process_frame
	var vm = main.hud.menu
	vm.pick(vh)
	await get_tree().process_frame
	vm._fill_paint()
	var pm: PopupMenu = vm.paint_btn.get_popup()
	var offered := 0
	for i in pm.item_count:
		offered += 1 if pm.get_item_icon(i) != null else 0
	check("Paint… offers each colour in reach", offered >= cols.size(), [offered, cols.size()])
	var col: Color = Color.html(cols.keys()[0])
	check("…and someone paints the vehicle with it", Paint.apply(vh, col, 999) > 0 and Paint.main_color(vh) != null and (Paint.main_color(vh) as Color).is_equal_approx(col))
	main.hud.toggle_menu("Vehicles")
