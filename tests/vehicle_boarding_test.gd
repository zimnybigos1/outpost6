## Walking into vehicles (doors open), seats, getting out of a tank, bushes,
## harnesses, fuel and engines, getting out of the way, drivers stopping for
## friends, hold fire, turrets, tow cables, a locked car, a vehicle with no way out,
## parking, and the debug spawner.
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


## A bare dirt patch (no furniture, items or vehicles) around c.
func clear_area(w, c: Vector2i, aw: int, ah: int) -> Vector2i:
	var map = w.map
	for vh in w.vehicles.duplicate():
		var mc: Vector2i = vh.mount_cell(Vector2i.ZERO)
		if absi(mc.x - c.x) < aw and absi(mc.y - c.y) < ah:
			w.remove_vehicle(vh)
	for yy in range(-ah / 2, ah - ah / 2):
		for xx in range(-aw / 2, aw - aw / 2):
			var q := c + Vector2i(xx, yy)
			if map.in_bounds(q):
				map.set_ter(q, "t_dirt")
				map.set_furn(q, "")
				map.items.erase(map.idx(q))
	return c


func sim(w, secs: float, dt: float = 0.05) -> void:
	for i in int(secs / dt):
		w._tick(dt)


func park_all_others(w, keep: Array) -> void:
	for s in w.survivors:
		if s in keep:
			continue
		s.position = w.map.center(w.map.nearest_passable(w.base_center + Vector2i(0, -30)))
		s._cancel_job()
		for k in s.priorities:
			s.priorities[k] = 0


func run(main) -> void:
	var w = main.world
	var map = w.map
	w.horde.next_time = Game.time + 1e9
	w.horde.attention = 0.0
	kill_all(w)
	for vh in w.vehicles.duplicate():
		w.remove_vehicle(vh)
	for s in w.survivors:
		s.kcal_deficit = 0.0
		s.thirst = 0.0
		s.fatigue = 0.0
	# ------------------------------------------------------------ bushes
	check("bushes are solid on foot", Content.ter_info[Content.tidx("t_shrub")].move_cost == 0)
	var area: Vector2i = clear_area(w, w.base_center + Vector2i(0, 24), 30, 11)
	var car = w.spawn_vehicle("car", area + Vector2i(-8, 0), 0.0, 0, 100)
	check("car on the cleared patch", car != null)
	var st: Dictionary = car.stats()
	var front_x: int = car.mount_cell(Vector2i(int(st.xmax), 0)).x
	for k in range(int(st.ymin) - 1, int(st.ymax) + 2):
		map.set_ter(Vector2i(front_x + 4, area.y + k), "t_shrub")
	check("a survivor can't walk into a bush", not map.passable_s(Vector2i(front_x + 4, area.y)))
	var s = w.survivors[0]
	park_all_others(w, [s])
	car.board(s, car.free_seat(true), true)
	sim(w, 3.0)
	check("engine starts with a driver", car.engine_on, car.engine_fail_msg)
	car.v = 5.0
	car.throttle = 0.6
	var fuel0: float = car.fuel_left("gasoline")
	var pos0: Vector2 = car.position
	sim(w, 1.5)
	print("  through the bushes: v %.1f, stop '%s', ter %s" % [car.v, car.stop_why, map.ter_id(Vector2i(front_x + 4, area.y))])
	check("the car drives the bushes flat", map.ter_id(Vector2i(front_x + 4, area.y)) != "t_shrub")
	check("and keeps going", car.v > 2.0, car.v)
	check("engine is running", car.engine_on)
	sim(w, 3.0)
	var used: float = fuel0 - car.fuel_left("gasoline")
	var km: float = car.position.distance_to(pos0) / map.T / 1000.0
	var l100: float = used / 1000.0 / max(0.0001, km) * 100.0
	print("  fuel used driving ~4.5 s: %.1f mL over %.0f m = %.1f L/100 km" % [used, km * 1000.0, l100])
	check("driving uses fuel like a real car (3-40 L/100 km, accelerating)", l100 > 3.0 and l100 < 40.0, l100)
	car.throttle = 0.0
	car.brake = true
	sim(w, 3.0)
	car.brake = false
	var idle0: float = car.fuel_left("gasoline")
	sim(w, 3.0)
	check("idling burns a little", car.fuel_left("gasoline") < idle0)
	car.unboard(s)
	sim(w, 2.0)
	check("engine stops when the driver gets out", not car.engine_on)
	# ------------------------------------------------------------ walking in, doors, seats
	car.facing = 0.0
	car.position = map.center(area + Vector2i(-6, 0))
	car.v = 0.0
	car.update_cells()
	var door_cells: Array = []
	for i in car.cells:
		if map.veh_door.get(i) == car:
			door_cells.append(map.cell_of_idx(i))
	check("car doors are doors (survivors pass, zombies don't)", door_cells.size() >= 2 and map.passable_s(door_cells[0]) and not map.passable_z(door_cells[0]), door_cells.size())
	var seat_i := -1
	for i in car.parts.size():
		if V.has_flag(car.parts[i].id, "SEAT") and not car.parts_at(car.parts[i].mount).any(func(o): return V.has_flag(o.id, "CONTROLS")):
			seat_i = i
	check("a passenger seat", seat_i >= 0)
	s.position = map.center(map.nearest_passable(area + Vector2i(4, 4)))
	var sc0: Vector2i = car.mount_cell(car.parts[seat_i].mount)
	print("  path to seat ", sc0, ": ", map.path(map.astar_s, s.cell(), sc0).size(), " solid ", map.astar_s.is_point_solid(sc0), " door solid ", map.astar_s.is_point_solid(door_cells[0]), " pass ", map.passable_s(sc0), " region ", map.region(s.cell()), " ", map.region(sc0))
	s.give_order(Jobs.VehicleUseJob.new(car, "seat", seat_i))
	var opened := false
	for i in 400:
		w._tick(0.05)
		for c in door_cells:
			if not map.is_veh_door(c):
				opened = true
		if s.in_vehicle == car:
			break
	check("walks in (a door opens for them)", opened)
	check("sits in the seat asked for", s.in_vehicle == car and car.seat_part(s) == seat_i, [s.job_text, car.seat_part(s)])
	check("walked in: at the seat", s.position.distance_to(car.seat_pos(seat_i)) < 1.0)
	sim(w, 4.0)
	var closed := door_cells.all(func(c): return map.is_veh_door(c))
	check("the doors close behind them", closed)
	car.unboard(s)
	for i in 200:
		if w.vehicle_at(s.cell()) == null:
			break
		w._tick(0.05)
	check("gets out of the car", w.vehicle_at(s.cell()) == null)
	# ------------------------------------------------------------ harness
	var hs: int = car.free_seat(true)
	var belt = null
	for p in car.parts_at(car.parts[hs].mount):
		if V.has_flag(p.id, "SEATBELT"):
			belt = p
	if belt == null:
		belt = car.add_part("seatbelt_heavyduty", car.parts[hs].mount)
	belt.id = "seatbelt_heavyduty"
	car.dirty()
	car.board(s, hs, true)
	var hp0: float = s.hp
	car._hurt_riders(20.0)
	if cbn():   # (Cataclysm's own content)
		check("a 5-point harness: no hurt in a hard crash", s.hp == hp0, [hp0, s.hp])
	belt.id = "seatbelt"
	car._hurt_riders(20.0)
	check("a plain seatbelt: hurt", s.hp < hp0)
	s.hp = s.max_hp
	car.unboard(s)
	sim(w, 2.0)
	# ------------------------------------------------------------ getting out of the way
	car.facing = 0.0
	car.position = map.center(area + Vector2i(-12, 0))
	car.update_cells()
	var walker = w.survivors[1] if w.survivors.size() > 1 else s
	walker.position = map.center(area + Vector2i(2, 0))
	walker._cancel_job()
	var y0: float = walker.position.y
	car.v = 6.0
	for i in 40:
		w._tick(0.05)
	car.v = 0.0
	print("  walker moved sideways %.1f px, hp %.0f/%.0f" % [absf(walker.position.y - y0), walker.hp, walker.max_hp])
	check("someone in its way gets out of the way", absf(walker.position.y - y0) > map.T * 1.0, absf(walker.position.y - y0))
	check("and isn't run over", walker.hp >= walker.max_hp - 0.01)
	# ------------------------------------------------------------ a driver stops for friends
	car.facing = 0.0
	car.position = map.center(area + Vector2i(-12, 0))
	car.update_cells()
	car.board(s, car.free_seat(true), true)
	var friend = walker
	friend.position = map.center(area + Vector2i(4, 0))
	Game.set_controlled(friend)   # (under your control: they don't step aside)
	car.drive_to(area + Vector2i(12, 0), 6.0)
	var fhp: float = friend.hp
	for i in 200:
		w._tick(0.05)
	print("  driver: v %.1f, %.1f tiles short of the friend" % [car.v, (friend.position.x - car.mount_point(Vector2i(int(st.xmax), 0)).x) / map.T])
	check("an AI driver stops short of a friend", friend.hp >= fhp and absf(car.v) < 0.5, [car.v, friend.hp])
	Game.set_controlled(null)
	car.ai = {}
	car.unboard(s)
	# ------------------------------------------------------------ hold fire
	kill_all(w)
	var gunner = s
	var gun: Dictionary = load("res://scripts/core/itemgroups.gd").make("glock_19", 1)
	if not gun.is_empty():
		gun.loaded = 15
		gun.ammo = "9mm"
		gunner.inventory_add(gun)
		gunner.wield = gunner.inventory.find(gun)
	gunner.position = map.center(map.nearest_passable(area + Vector2i(0, 4)))
	w.team_order("hold_fire")
	check("hold fire: they won't shoot", not gunner.may_shoot() and gunner.can_shoot())
	var _z = w.spawn_monster("mon_zombie", map.nearest_passable(gunner.cell() + Vector2i(5, 0)), true)
	for i in 120:
		w._tick(0.05)
	check("hold fire: no shots fired", int(gunner.wielded().get("loaded", 0)) == 15, gunner.wielded().get("loaded", 0))
	w.team_order("fire_at_will")
	check("fire at will", gunner.may_shoot())
	kill_all(w)
	# ------------------------------------------------------------ turrets
	Game.time = floor(Game.time / 86400.0) * 86400.0 + 86400.0 + 12.0 * 3600.0   # midday: zombies in sight
	w._update_daylight()
	for vh in w.vehicles.duplicate():
		w.remove_vehicle(vh)
	var big: Vector2i = clear_area(w, w.base_center + Vector2i(0, 24), 34, 14)
	var tank = w.spawn_vehicle("tank_m60_patton", big, 0.0, 0, 100)
	if cbn():   # (Cataclysm's own content)
		check("an M60 tank", tank != null)
	if tank != null:
		var ts := -1
		for i in tank.parts.size():
			if V.has_flag(tank.parts[i].id, "SEAT") and tank.parts_at(tank.parts[i].mount).any(func(o): return o.id == "mounted_browning"):
				ts = i
		check("a seat with an M2 turret", ts >= 0)
		# getting out of a big vehicle
		var tk = w.survivors[2] if w.survivors.size() > 2 else s
		tk.position = map.center(map.nearest_passable(big + Vector2i(0, 8)))
		tank.board(tk, ts, false)
		tank.unboard(tk)
		for i in 600:
			if w.vehicle_at(tk.cell()) == null:
				break
			w._tick(0.05)
		check("gets out of the tank", w.vehicle_at(tk.cell()) == null, tk.cell())
		for o in w.survivors:
			if o != gunner:
				o._cancel_job()
				o.position = map.center(map.nearest_passable(big + Vector2i(-16, 8)))
		# on the turret
		tank.board(gunner, ts, false)
		check("on the turret: the gun is the turret's", gunner.manned_turret() != null and gunner.wielded().id == "m2browning", gunner.wielded().get("id", ""))
		var ammo_ids: Array = gunner.compatible_ammo()
		check("the turret takes ammo", not ammo_ids.is_empty())
		if not ammo_ids.is_empty():
			var cargo_p = null
			for p in tank.parts:
				if V.cargo_l(p.id) > 0.0:
					cargo_p = p
					break
			if cargo_p != null:
				cargo_p.items.append({"id": str(ammo_ids[0]), "n": 60})
			var z2 = w.spawn_monster("mon_zombie", map.nearest_passable(tank.mount_cell(Vector2i(int(tank.stats().xmax), 0)) + Vector2i(8, 0)), true)
			var zhp: float = z2.hp
			for i in 300:
				w._tick(0.05)
			var left := 0
			for it in tank.cargo_items():
				if it.id == ammo_ids[0]:
					left += int(it.n)
			print("  turret job '%s', target %s, light %.2f, los %s" % [gunner.job_text, str(gunner.target), w.light_at(z2.cell()), map.los(gunner.cell(), z2.cell())])
			print("  turret: zombie hp %.0f -> %.0f, cargo ammo 60 -> %d, loaded %d" % [zhp, z2.hp, left, int(gunner.wielded().get("loaded", 0))])
			check("reloads from the vehicle's cargo", left < 60, left)
			check("fires at a zombie", not z2.alive or z2.hp < zhp)
			kill_all(w)
		tank.unboard(gunner)
		check("off the turret: their own gun again", gunner.wielded().get("id", "") != "m2browning")
	# ------------------------------------------------------------ tow cables
	check("no tow cable, no towing", not w.has_tow_cable(tank))
	s.inventory_add({"id": "hd_tow_cable", "n": 1})
	check("a tow cable on someone: towing", w.has_tow_cable(tank))
	s.pack_remove("hd_tow_cable", 1)
	# ------------------------------------------------------------ a locked car
	var lc: Vector2i = clear_area(w, w.base_center + Vector2i(0, 24), 16, 10)
	var lcar = w.spawn_vehicle("car", lc, 0.0, 1, 100)
	load("res://scripts/vehicles/vehicle_systems.gd").lock_up(lcar)
	var ls = w.survivors[0]
	ls._cancel_job()
	var lseat: int = lcar.free_seat(true)
	var sc2: Vector2i = lcar.mount_cell(lcar.parts[lseat].mount)
	ls.position = map.center(sc2 + Vector2i(0, -2))
	var r_in: String = ls.vehicle_use(lcar, sc2)
	check("a locked car can't just be got into", ls.in_vehicle == null and r_in != "", r_in)
	lcar.board(ls, lseat, false)   # (got in some other way)
	lcar.unboard(ls)
	check("…but from inside the door opens: out, and it's unlocked", ls.in_vehicle == null and not lcar.cells.has(map.idx(ls.cell())) and not lcar.locked, [ls.cell(), lcar.locked])
	w.remove_vehicle(lcar)
	# ------------------------------------------------------------ no way out
	for vh in w.vehicles.duplicate():
		w.remove_vehicle(vh)
	var box: Vector2i = clear_area(w, w.base_center + Vector2i(0, 24), 16, 10)
	var boxed = w.spawn_vehicle("car", box, 0.0, 0, 100)
	for k in range(-7, 8):
		for kk in [-5, 5]:
			map.set_ter(box + Vector2i(k, kk), "t_brick_wall")
			map.set_ter(box + Vector2i(kk + (1 if kk > 0 else -1) * 2, k / 2), "t_brick_wall")
	for k in range(-5, 6):
		map.set_ter(box + Vector2i(-8, k), "t_brick_wall")
		map.set_ter(box + Vector2i(8, k), "t_brick_wall")
	if cbn():   # (Cataclysm's own content)
		check("walled in: no way out", not boxed.can_drive_to(w.arrival_cell()))
	var loc := {"name": "Test place", "distance_km": 5.0, "kind": "house", "key": "t1"}
	var n0: int = w.expl.groups.size()
	w.expl.send_expedition(loc, [w.survivors[0]], {}, boxed)
	if cbn():   # (Cataclysm's own content)
		check("a vehicle with no way out: the expedition doesn't set out", w.expl.groups.size() == n0)
	w.remove_vehicle(boxed)
	clear_area(w, box, 20, 14)
	# ------------------------------------------------------------ parking
	var pz: Vector2i = clear_area(w, w.arrival_cell() + Vector2i(16, -10), 14, 12)
	for yy in range(-5, 6):
		for xx in range(-6, 7):
			w.set_tool({"mode": "parking"})
			if w.tool_valid(pz + Vector2i(xx, yy)):
				w._apply_tool([pz + Vector2i(xx, yy)])
	w.set_tool({"mode": "select"})
	check("a parking zone", w.parking.size() > 100, w.parking.size())
	var pcar = w.park_vehicle_near(car.to_data() if is_instance_valid(car) else {}, w.arrival_cell())
	if pcar == null:
		var cd = w.spawn_vehicle("car", w.arrival_cell(), -PI / 2.0, 0, 100)
		pcar = cd
	pcar.riders = {}

	var cp = null
	for p in pcar.parts:
		if V.cargo_l(p.id) > 0.0:
			cp = p
			break
	cp.items.append({"id": "can_beans", "n": 4})
	var crew: Array = [w.survivors[0], w.survivors[1]]
	for c2 in crew:
		c2.position = map.center(w.arrival_cell())
		c2._cancel_job()
	var spot: Array = w.find_parking(pcar)
	check("a parking spot it fits and can drive to", not spot.is_empty())
	var left_crew: Array = w.park_home(pcar, crew)
	check("the crew get in and drive it there", pcar.driver != null and left_crew.is_empty(), [pcar.driver, left_crew.size()])
	for i in 1800:
		w._tick(0.05)
		if pcar.home.is_empty():
			break
	var inside := 0
	for i in pcar.cells:
		if w.parking.has(i):
			inside += 1
	print("  parked: %d of %d tiles in the zone, stop '%s'" % [inside, pcar.cells.size(), pcar.stop_why])
	check("parked in the zone", pcar.home.is_empty() and inside >= pcar.cells.size() * 0.6, [inside, pcar.cells.size()])
	check("everyone got out", pcar.riders.is_empty())
	check("cargo unloaded", pcar.cargo_items().is_empty())
	# ------------------------------------------------------------ debug spawner
	var dc: Vector2i = clear_area(w, w.base_center + Vector2i(-14, -14), 14, 10)
	w.set_tool({"mode": "debug_vehicle", "id": "pickup", "status": 1, "fuel": 0, "face": PI / 2.0})
	var nv: int = w.vehicles.size()
	w._apply_tool([dc])
	w.set_tool({"mode": "select"})
	var dv = w.vehicles[-1] if w.vehicles.size() > nv else null
	check("debug: spawn a chosen vehicle, facing south, wrecked, empty", dv != null and dv.proto == "pickup" and absf(dv.facing - PI / 2.0) < 0.01 and dv.fuel_left("gasoline") == 0.0 and dv.condition() < 1.0)
	finish()
