## Boarding as a group, steady turrets, treads turning on the spot, debug
## teleport, climbing speed, corner-accurate crashes, engines on any of their
## fuels, the Vehicles screen, packing into cargo, and new frames.
extends "res://tests/lib/test_case.gd"
const V = preload("res://scripts/vehicles/vehicles.gd")
const Jobs = preload("res://scripts/game/jobs.gd")




func clear_area(w, c: Vector2i, aw: int, ah: int) -> Vector2i:
	var map = w.map
	for vh in w.vehicles.duplicate():
		w.remove_vehicle(vh)
	for yy in range(-ah / 2, ah - ah / 2):
		for xx in range(-aw / 2, aw - aw / 2):
			var q := c + Vector2i(xx, yy)
			if map.in_bounds(q):
				map.set_ter(q, "t_pavement")
				map.set_furn(q, "")
				map.items.erase(map.idx(q))
	return c


func sim(w, secs: float, dt: float = 0.05) -> void:
	for i in int(secs / dt):
		w._tick(dt)


func run(main) -> void:
	var w = main.world
	var map = w.map
	w.horde.next_time = Game.time + 1e9
	w.horde.attention = 0.0
	for m in w.monsters.duplicate():
		m.hp = 0.0
		m.die()
	Game.time = floor(Game.time / 86400.0) * 86400.0 + 86400.0 + 11.0 * 3600.0
	w._update_daylight()
	for s in w.survivors:
		s.kcal_deficit = 0.0
		s.thirst = 0.0
		s.fatigue = 0.0
		for k in s.priorities:
			s.priorities[k] = 0
	check("zombies climb at the configured speed (0.125)", is_equal_approx(float(Content.balance().horde.climb_speed), 0.125))
	check("no 'weapon' placeholder skill in the sheet", "contextual_skill" in Content.as_array(Content.skills.get("weapon", {}).get("tags", [])))
	# ------------------------------------------------------------ jp8 in a diesel
	var area: Vector2i = clear_area(w, w.base_center + Vector2i(0, 26), 40, 16)
	var tank = w.spawn_vehicle("tank_m60_patton", area, 0.0, 0, 0)
	check("an M60", tank != null)
	var eng = null
	for p in tank.parts:
		if V.has_flag(p.id, "ENGINE"):
			eng = p
	print("  engine %s takes %s" % [eng.id, V.engine_fuels(eng.id)])
	check("its engine takes several fuels", V.engine_fuels(eng.id).size() > 1)
	for p in tank.parts:
		if V.tank_ml(p.id) > 0.0:
			p.fuel_id = "jp8"
			p.fuel = V.tank_ml(p.id) * 0.5
	tank.dirty()
	var drv = w.survivors[0]
	tank.board(drv, tank.free_seat(true), true)
	check("runs on jp8 (no 'out of fuel')", tank.why_not_drivable() == "" and tank.usable_power() > 0.0, tank.why_not_drivable())
	for p in tank.parts:
		if V.battery_kj(p.id) > 0.0:
			p.fuel = V.battery_kj(p.id)
	sim(w, 4.0)   # (it takes a moment to start)
	var jp0: float = tank.fuel_left("jp8")
	# ------------------------------------------------------------ treads: turning on the spot
	var mid0: Vector2 = tank.center_point()
	var f0: float = tank.facing
	tank.steer = 1.0
	tank.throttle = 0.0
	sim(w, 2.0)
	tank.steer = 0.0
	print("  pivot: facing %.2f -> %.2f, middle moved %.1f px, stop '%s'" % [f0, tank.facing, tank.center_point().distance_to(mid0), tank.stop_why])
	check("tracked: turns on the spot", absf(tank.facing - f0) > 0.3 and tank.center_point().distance_to(mid0) < map.T * 0.6)
	check("burns its jp8 doing it", tank.fuel_left("jp8") < jp0)
	tank.unboard(drv)
	# ------------------------------------------------------------ group boarding
	tank.facing = 0.0
	tank.update_cells()
	var who: Array = [w.survivors[0], w.survivors[1], w.survivors[2]]
	for i in who.size():
		who[i].position = map.center(map.nearest_passable(area + Vector2i(-6 + i * 3, 7)))
		who[i]._cancel_job()
	w.group_sel = who.duplicate()
	w.group_board(tank)
	for i in 900:
		w._tick(0.05)
		if who.all(func(s): return s.in_vehicle == tank):
			break
	var at_wheel = tank.driver
	var on_gun: int = who.filter(func(s): return s.manned_turret() != null).size()
	print("  boarded %d, driver %s, on turrets %d" % [who.filter(func(s): return s.in_vehicle == tank).size(), at_wheel.sname if at_wheel else "-", on_gun])
	check("a group takes the seats", who.all(func(s): return s.in_vehicle == tank))
	check("one at the wheel", at_wheel != null)
	check("the rest on the turrets first", on_gun == 2, on_gun)
	# ------------------------------------------------------------ steady turret
	var gunner = null
	for s in who:
		if s.manned_turret() != null and s != tank.driver:
			gunner = s
	if gunner != null:
		gunner.aim_level = 0.0
		gunner.recoil = 0.0
		var d_turret: float = gunner.current_dispersion()
		gunner.add_recoil(500.0)
		check("a turret doesn't kick (no recoil adds up)", gunner.recoil < 1.0, gunner.recoil)
		var tg: Dictionary = gunner.wielded().duplicate(true)
		var _seat_i: int = tank.seat_part(gunner)
		tank.unboard(gunner)
		gunner.inventory_add(tg)
		gunner.wield = gunner.inventory.find(tg)
		gunner.aim_level = 0.0
		gunner.recoil = 0.0
		var d_hand: float = gunner.current_dispersion()
		print("  dispersion: turret %.0f, by hand %.0f" % [d_turret, d_hand])
		check("a mounted gun is more accurate than the same gun by hand", d_turret < d_hand * 0.7, [d_turret, d_hand])
		gunner.inventory.erase(tg)
		gunner.wield = -1
	for s in who:
		if s.in_vehicle != null:
			s.in_vehicle.unboard(s)
	sim(w, 3.0)
	# ------------------------------------------------------------ corners don't sink into walls
	var car = w.spawn_vehicle("car", area + Vector2i(-12, 0), 0.0, 0, 100)
	var st: Dictionary = car.stats()
	var front_c: Vector2i = car.mount_cell(Vector2i(int(st.xmax), int(st.ymin)))
	# a wall only the car's front corner would catch: one tile, ahead of the outermost row
	var wall := front_c + Vector2i(4, 0)
	map.set_ter(wall, "t_brick_wall")
	car.board(drv, car.free_seat(true), true)
	car.throttle = 0.4
	for i in 200:
		w._tick(0.05)
		if car.v == 0.0 and i > 5:
			break
	car.throttle = 0.0
	var corner: Vector2 = car.mount_point(Vector2i(int(st.xmax), int(st.ymin))) + Vector2(map.T * 0.5, 0)
	var sink: float = corner.x - float(wall.x) * map.T
	print("  front corner stopped %.1f px into the wall's tile (stop '%s')" % [sink, car.stop_why])
	check("a corner doesn't sink into a wall", sink < map.T * 0.2, sink)
	car.unboard(drv)
	# ------------------------------------------------------------ packing into cargo
	var cp = null
	for p in car.parts:
		if V.cargo_l(p.id) > 0.0 and (cp == null or V.cargo_l(p.id) > V.cargo_l(cp.id)):
			cp = p
	drv.inventory_add({"id": "can_beans", "n": 3})
	drv.inventory_add({"id": "rock", "n": 2})
	var n_in: int = Jobs.VehicleStowJob.stow(drv, car, cp, "*")
	check("packs their pack into the cargo", n_in >= 2 and cp.items.any(func(it): return it.id == "can_beans") and not drv.inventory.any(func(it): return it.id == "rock"))
	drv.inventory_add({"id": "rock", "n": 2})
	var walker = w.survivors[3] if w.survivors.size() > 3 else w.survivors[1]
	walker.position = map.center(map.nearest_passable(area + Vector2i(-12, 7)))
	walker.inventory_add({"id": "can_beans", "n": 2})
	walker.give_order(Jobs.VehicleStowJob.new(car, cp, "can_beans"))
	for i in 400:
		w._tick(0.05)
		if i % 40 == 0:
			print("   walker ", walker.cell(), " ", walker.job_text, " ", walker.job.get_script().get_global_name() if walker.job != null else "-", " path ", walker.path.size(), " cargo cell ", car.mount_cell(cp.mount))
		if walker.job == null:
			break
	check("walks over and packs one kind of thing", not walker.inventory.any(func(it): return it.id == "can_beans"))
	# ------------------------------------------------------------ Vehicles screen: links, rename
	main.hud.open_vehicles(car)
	await get_tree().process_frame
	await get_tree().process_frame
	var vm = main.hud.menu
	check("Vehicles screen open on the car", vm != null and vm.veh == car)
	if vm != null:
		vm._on_stat("seats")
		var s1: Vector2i = vm.sel
		vm._on_stat("seats")
		var s2: Vector2i = vm.sel
		check("Seats link: a seat's tile, then the next", car.parts_at(s1).any(func(p): return V.has_flag(p.id, "SEAT")) and car.parts_at(s2).any(func(p): return V.has_flag(p.id, "SEAT")) and s1 != s2, [s1, s2])
		vm._on_stat("wheels")
		check("Wheels link", car.parts_at(vm.sel).any(func(p): return V.has_flag(p.id, "WHEEL")))
		vm._on_stat("engines")
		check("Engine link", car.parts_at(vm.sel).any(func(p): return V.has_flag(p.id, "ENGINE")))
		vm._on_stat("cargo")
		check("Cargo link", car.parts_at(vm.sel).any(func(p): return V.cargo_l(p.id) > 0.0))
		var ft: String = ""
		for p in car.parts:
			if V.tank_ml(p.id) > 0.0:
				ft = p.fuel_id
		vm._on_stat("fuel:" + ft)
		check("Fuel link: the tank", car.parts_at(vm.sel).any(func(p): return V.tank_ml(p.id) > 0.0))
		vm._on_stat("name")
		vm.name_edit.text = "Old Bessie"
		vm._rename_done()
		check("renamed by clicking its name", car.vname == "Old Bessie")
		var names: Array = vm._frames.map(func(pid): return V.pname(pid))
		var uniq := {}
		for n in names:
			uniq[n] = true
		print("  frames: ", ", ".join(names))
		check("new-vehicle frames: one of each", uniq.size() == names.size() and names.size() >= 3)
		main.hud.toggle_menu("Vehicles")
	# ------------------------------------------------------------ a new vehicle: the mechanic fetches the frame
	var mech = w.survivors[1]
	for s in w.survivors:
		for k in s.priorities:
			s.priorities[k] = 0
	mech.priorities["mechanic"] = 1
	mech.skills["mechanics"] = 5
	var fc: Vector2i = map.nearest_passable(area + Vector2i(10, 6))
	map.add_item(fc, {"id": "frame", "n": 1})
	for it in ["welder", "goggles_welding"]:
		var tinst: Dictionary = load("res://scripts/core/itemgroups.gd").make(it, 1)
		load("res://scripts/game/power.gd").init_full(tinst)   # (a welder needs a charged battery)
		map.add_item(fc, tinst)
	var nv = w.new_vehicle_frame(map.nearest_passable(area + Vector2i(14, -4)), "frame_cross")
	var task = nv.tasks[0]
	for i in 3000:
		w._tick(0.1)
		if not task in w.blueprints:
			break
	check("no haulers: the mechanic carries the frame over and builds it", is_instance_valid(nv) and nv.parts.size() == 1, task.status(map))
	# ------------------------------------------------------------ debug teleport
	var tp = w.survivors[2]
	w.select(tp)
	var dest: Vector2i = map.nearest_passable(area + Vector2i(0, -7))
	w.set_tool({"mode": "debug_teleport"})
	w._apply_tool([dest])
	w.set_tool({"mode": "select"})
	check("debug: teleport the selected survivor", tp.cell() == dest, [tp.cell(), dest])
	finish()
