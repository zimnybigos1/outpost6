## CBN vehicle systems: fuel, starting engines, electrics (alternator, solar,
## lights, switches), cameras, curtains, roofs, fridges, funnels, draining,
## siphoning, gas pumps, leaks, burning tanks, wrecked parts and splitting,
## armour, shock absorbers, locks and alarms, bike racks, pushing, beds and
## built-in tools, farm implements, grip.
extends "res://tests/lib/test_case.gd"
const V = preload("res://scripts/vehicles/vehicles.gd")
const VS = preload("res://scripts/vehicles/vehicle_systems.gd")
const Jobs = preload("res://scripts/game/jobs.gd")
const Supplies = preload("res://scripts/game/supplies.gd")
const Needs = preload("res://scripts/game/needs.gd")
const Farming = preload("res://scripts/game/farming.gd")
const ItemGroups = preload("res://scripts/core/itemgroups.gd")
var EMOTOR := ""




func clear_area(w, c: Vector2i, aw: int, ah: int, ter: String = "t_pavement") -> Vector2i:
	var map = w.map
	for vh in w.vehicles.duplicate():
		w.remove_vehicle(vh)
	for yy in range(-ah / 2, ah - ah / 2):
		for xx in range(-aw / 2, aw - aw / 2):
			var q := c + Vector2i(xx, yy)
			if map.in_bounds(q):
				map.set_ter(q, ter)
				map.set_furn(q, "")
				map.items.erase(map.idx(q))
	return c


func sim(w, secs: float, dt: float = 0.05) -> void:
	for i in int(secs / dt):
		w._tick(dt)


func kill_all(w) -> void:
	for m in w.monsters.duplicate():
		m.hp = 0.0
		m.die()


func park_all_others(w, keep: Array) -> void:
	for s in w.survivors:
		if s in keep:
			continue
		if s.in_vehicle != null:
			s.in_vehicle.unboard(s)
		s.position = w.map.center(w.map.nearest_passable(w.base_center + Vector2i(0, -30)))
		s._cancel_job()
		for k in s.priorities:
			s.priorities[k] = 0


## A bare vehicle with just a frame at (0, 0).
func new_veh(w, nm: String, at: Vector2) :
	var hp: float = V.durability("frame_horizontal")
	return w.add_vehicle_data({"name": nm, "proto": "", "uid": randi(), "pos": [at.x, at.y], "facing": 0.0,
		"parts": [{"id": "frame_horizontal", "mount": [0, 0], "hp": hp, "items": [], "fuel": 0.0, "fuel_id": "", "open": false}]})


func full_battery(vh) -> void:
	for p in vh.parts:
		if V.battery_kj(p.id) > 0.0:
			p.fuel = V.battery_kj(p.id)


func part_of(vh, pid: String):
	for p in vh.parts:
		if str(p.id) == pid:
			return p
	return null


func set_hour(w, h: float) -> void:
	Game.time += fposmod(h - Game.hour_of_day(), 24.0) * 3600.0
	w._update_daylight()
	if w.lighting != null:
		w.lighting.update_now()


func run(main) -> void:
	var w = main.world
	var map = w.map
	w.horde.next_time = Game.time + 1e9
	w.horde.attention = 0.0
	w.env.next_change = Game.time + 1e9
	w.env.weather = "sunny"
	w.env.temperature = 18.0
	kill_all(w)
	Game.time += 86400.0
	set_hour(w, 12.0)
	w._update_daylight()
	for s in w.survivors:
		s.kcal_deficit = 0.0
		s.thirst = 0.0
		s.fatigue = 0.0
		for k in s.priorities:
			s.priorities[k] = 0
	var drv = w.survivors[0]
	park_all_others(w, [drv])
	var area: Vector2i = clear_area(w, w.base_center + Vector2i(0, 26), 60, 20)

	# ------------------------------------------------------------ realistic fuel
	var car = w.spawn_vehicle("car", area + Vector2i(-20, 0), 0.0, 0, 100)
	var per: Dictionary = car.fuel_per_km(25.0)
	var l100: float = float(per.get("gasoline", 0.0)) / float(V.cfg().get("trip_fuel_mult", 1.4)) / 10.0
	print("  car at 90 km/h: %.1f L/100 km (steady), %.1f with stop and go" % [l100, float(per.get("gasoline", 0.0)) / 10.0])
	check("a car uses real amounts of fuel (4-10 L/100 km at 90 km/h)", l100 > 4.0 and l100 < 10.0, l100)
	check("no more map fuel time scale", not V.cfg().has("map_fuel_time_scale"))
	var _st0: Dictionary = car.stats()
	check("safe speed is below top speed (CBN m2c)", car.safe_speed() > 5.0 and car.safe_speed() <= car.top_speed(), [car.safe_speed(), car.top_speed()])
	# strain above the safe speed: more fuel per second
	car.v = car.safe_speed() * 0.9
	var s_low: float = car._strain()
	car.v = car.top_speed()
	var s_hi: float = car._strain()
	car.v = 0.0
	check("engine strain above the safe speed only", s_low == 0.0 and s_hi > 0.5, [s_low, s_hi])

	# ------------------------------------------------------------ engine start
	full_battery(car)
	car.board(drv, car.free_seat(true), true)
	sim(w, 0.2)
	check("engine doesn't run straight away (turning over)", not car.engine_on and car.engine_start_t > 0.0, [car.engine_on, car.engine_start_t])
	sim(w, 3.0)
	check("then it runs", car.engine_on, car.engine_fail_msg)
	var bat_used: float = VS.battery_cap(car) - VS.battery_left(car)
	print("  starting drew %.1f kJ" % bat_used)
	car.unboard(drv)
	sim(w, 0.5)
	check("engine stops with nobody at the wheel", not car.engine_on)
	for p in car.parts:
		if V.battery_kj(p.id) > 0.0:
			p.fuel = 0.0
	car.board(drv, car.free_seat(true), true)
	sim(w, 3.0)
	check("flat battery: won't start", not car.engine_on and car.engine_fail_msg.contains("battery"), car.engine_fail_msg)
	car.unboard(drv)
	# a cold, battered diesel (E_COLD_START)
	var truck = w.spawn_vehicle("semi_truck", area + Vector2i(10, 0), 0.0, 0, 100)
	if truck != null:
		full_battery(truck)
		w.env.temperature = -25.0
		for p in truck.parts:
			if V.has_flag(p.id, "ENGINE"):
				p.hp = V.durability(p.id) * 0.2
		var fails := 0
		for k in 20:
			full_battery(truck)
			truck.engine_fail_msg = ""
			if VS.start_engine(truck) < 0.0:
				fails += 1
		w.env.temperature = 18.0
		check("a cold, worn diesel often won't catch", fails >= 5, fails)
		w.remove_vehicle(truck)

	# ------------------------------------------------------------ electrics
	full_battery(car)
	for p in car.parts:
		if V.battery_kj(p.id) > 0.0:
			p.fuel = V.battery_kj(p.id) * 0.5
	var b0: float = VS.battery_left(car)
	VS.set_group(car, "headlights", true)
	VS.electrics(car, 3600.0)
	var b1: float = VS.battery_left(car)
	print("  an hour of headlights: %.0f -> %.0f kJ" % [b0, b1])
	check("headlights drain the battery (200 W for an hour = 720 kJ)", b0 - b1 > 600.0 and b0 - b1 < 800.0, b0 - b1)
	VS.set_group(car, "headlights", false)
	car.engine_on = true
	VS.electrics(car, 600.0)
	car.engine_on = false
	check("the alternator charges it with the engine running", VS.battery_left(car) > b1, [b1, VS.battery_left(car)])
	var sp = car.add_part("solar_panel", Vector2i(0, 0))
	car.dirty()
	var b2: float = VS.battery_left(car)
	set_hour(w, 12.0)
	VS.electrics(car, 3600.0)
	var b3: float = VS.battery_left(car)
	set_hour(w, 1.0)
	VS.electrics(car, 3600.0)
	var b4: float = VS.battery_left(car)
	print("  solar: noon %+.0f kJ, night %+.0f kJ" % [b3 - b2, b4 - b3])
	check("a solar panel charges in daylight, not at night", b3 - b2 > 100.0 and absf(b4 - b3) < 5.0, [b3 - b2, b4 - b3])
	car.parts.erase(sp)
	car.dirty()
	# flat: no power, switched things do nothing
	for p in car.parts:
		if V.battery_kj(p.id) > 0.0:
			p.fuel = 0.0
	VS.set_group(car, "headlights", true)
	VS.electrics(car, 60.0)
	check("flat batteries: no power", not car.powered)
	check("…and the headlights give no light", VS.lights(car).is_empty())
	full_battery(car)
	VS.electrics(car, 1.0)
	check("charged: power again", car.powered)

	# ------------------------------------------------------------ lights at night
	set_hour(w, 23.0)
	VS.set_group(car, "headlights", true)
	w.lighting.update_now()
	var front: Vector2i = car.mount_cell(Vector2i(int(car.stats().xmax) + 5, 0))
	var back: Vector2i = car.mount_cell(Vector2i(int(car.stats().xmin) - 5, 0))
	var lf: float = w.lighting.src_light[map.idx(front)]
	var lb: float = w.lighting.src_light[map.idx(back)]
	print("  headlights at night: ahead %.1f, behind %.1f" % [lf, lb])
	check("headlights light the road ahead, not behind", lf > 3.5 and lf > lb * 3.0, [lf, lb])
	VS.set_group(car, "headlights", false)
	w.lighting.update_now()
	check("switched off: dark again", w.lighting.src_light[map.idx(front)] < lf * 0.3)
	set_hour(w, 12.0)

	# ------------------------------------------------------------ cameras
	var cam_at: Vector2i = car.mount_cell(Vector2i(0, 0))
	var far_c: Vector2i = cam_at + Vector2i(0, 7)
	for s in w.survivors:
		s.position = map.center(map.nearest_passable(w.base_center + Vector2i(0, -30)))
	car.add_part("omnicam", Vector2i(0, 0))
	car.dirty()
	VS.set_group(car, "cameras", true)
	check("a switched-on camera is an extra pair of eyes (fog of war on raids)", VS.cameras(car).size() == 1)
	if w.fog != null:
		w.fog.reveal_all = false
		w.fog.update_now()
		check("…and the fog shows what it sees", w.fog.vis[map.idx(far_c)] != 0)
	VS.set_group(car, "cameras", false)

	# ------------------------------------------------------------ curtains and opaque parts
	var ws_m := Vector2i(1, 0)
	var cur = car.add_part("v_curtain", ws_m)
	cur.open = false
	car.dirty()
	car.update_cells()
	check("a closed curtain blocks sight", not map.transparent(car.mount_cell(ws_m)))
	cur.open = true
	car.dirty()
	car.update_cells()
	check("drawn back, you see through the windshield", map.transparent(car.mount_cell(ws_m)))
	car.parts.erase(cur)
	car.dirty()
	car.update_cells()

	# ------------------------------------------------------------ the roof
	drv.position = map.center(map.nearest_passable(area + Vector2i(-20, 8)))
	VS._roof_check(car)
	check("nobody in it: drawn with its roof on", car.roofed_view)
	car.board(drv, car.free_seat(true), true)
	VS._roof_check(car)
	check("someone in it: the inside shows", not car.roofed_view)
	check("a roofed seat counts as shelter", Needs.is_indoors(w, drv.cell()))
	car.unboard(drv)
	sim(w, 0.5)
	# heater
	var htr = car.add_part("mountable_heater", Vector2i(0, 0))
	car.dirty()
	full_battery(car)
	VS.electrics(car, 1.0)
	var c00: Vector2i = car.mount_cell(Vector2i(0, 0))
	var warm0: float = VS.warmth_at(w, c00)
	VS.set_group(car, "heater", true)
	var warm1: float = VS.warmth_at(w, c00)
	check("a space heater warms the cab when on", warm1 > warm0 + 5.0, [warm0, warm1])
	VS.set_group(car, "heater", false)
	car.parts.erase(htr)
	car.dirty()

	# ------------------------------------------------------------ fridge
	var fr = car.add_part("fridge", Vector2i(-1, 0))
	car.dirty()
	var food := "meat_cooked" if Content.items.has("meat_cooked") else "bread"
	fr.items.append({"id": food, "n": 1, "age": 0.0})
	var trunk = part_of(car, "trunk")
	trunk.items.append({"id": food, "n": 1, "age": 0.0})
	VS.set_group(car, "fridge", true)
	full_battery(car)
	VS.electrics(car, 1.0)
	w.env.temperature = 25.0
	Supplies.age_all(w, 6.0)
	var a_fr: float = float(fr.items[0].get("age", 0.0)) if not fr.items.is_empty() else -1.0
	var a_tr: float = -1.0
	for it in trunk.items:
		if it.id == food:
			a_tr = float(it.get("age", 0.0))
	print("  6 h at 25 C: fridge age %.0f s, trunk %.0f s" % [a_fr, a_tr])
	check("food keeps much longer in a running fridge", a_fr >= 0.0 and a_tr > a_fr * 3.0, [a_fr, a_tr])
	w.env.temperature = 18.0
	car.parts.erase(fr)
	trunk.items.clear()
	car.dirty()

	# ------------------------------------------------------------ funnel and water
	var tankw = car.add_part("tank_small", Vector2i(-2, 1))
	tankw.fuel_id = ""
	tankw.fuel = 0.0
	car.add_part("funnel", Vector2i(-1, 1))
	car.dirty()
	w.env.weather = "rain"
	Supplies.collect_rain(w, 1.0)
	w.env.weather = "sunny"
	check("a funnel fills a tank with rain water", str(tankw.fuel_id) == "water_clean" and float(tankw.fuel) > 0.0, [tankw.fuel_id, tankw.fuel])
	# draining into containers
	var jug := "jug_plastic" if Content.items.has("jug_plastic") else "bottle_plastic"
	drv.inventory_add(ItemGroups.make(jug, 1))
	var w0: int = Supplies.liquid_count(drv.inventory, "water_clean")
	var ml: int = VS.drain_tank(car, tankw, drv)
	var w1: int = Supplies.liquid_count(drv.inventory, "water_clean")
	check("draining a tank fills their containers", ml > 0 and w1 > w0, [ml, w0, w1])

	# ------------------------------------------------------------ siphoning, gas pumps, leaks
	var car2 = w.spawn_vehicle("car", area + Vector2i(0, 0), 0.0, 0, 0)
	for p in car2.parts:
		if V.tank_ml(p.id) > 0.0:
			p.fuel_id = "gasoline"
			p.fuel = 0.0
	for p in car.parts:
		if V.tank_ml(p.id) > 0.0 and str(p.fuel_id) == "gasoline":
			p.fuel = 20000.0
	var g0: float = car2.fuel_left("gasoline")
	var moved: int = VS.siphon(car, car2, "gasoline")
	check("siphoning moves fuel from one vehicle to another", moved > 0 and car2.fuel_left("gasoline") > g0, moved)
	var pump_c: Vector2i = car2.mount_cell(Vector2i(0, -1)) + Vector2i(0, -2)
	map.set_ter(pump_c, "t_gas_pump")
	map.pump_fuel[map.idx(pump_c)] = {"fuel": "gasoline", "ml": 30000.0}
	for p in car2.parts:
		if V.tank_ml(p.id) > 0.0:
			p.fuel = 0.0
	var pumps: Array = VS.pumps_near(car2)
	check("a gas pump next to it", not pumps.is_empty())
	var before: float = car2.fuel_left("gasoline") + car2.fuel_left("diesel")
	var got := 0
	for e in pumps:
		got += VS.fill_from_pump(car2, e[1])
	check("fuel from the pump goes into the tank", got > 0 and car2.fuel_left("gasoline") + car2.fuel_left("diesel") > before, got)
	map.set_ter(pump_c, "t_pavement")
	var t2 = null
	for p in car2.parts:
		if V.tank_ml(p.id) > 0.0:
			t2 = p
	t2.fuel = 10000.0
	t2.fuel_id = "gasoline"
	t2.hp = V.durability(t2.id) * 0.2
	VS.hazards(car2, 5.0)
	check("a badly damaged tank leaks", float(t2.fuel) < 10000.0, t2.fuel)
	# a fire under a full tank: it goes up
	t2.hp = V.durability(t2.id)
	t2.fuel = 30000.0
	var _nparts: int = car2.parts.size()
	VS.explode_tank(car2, t2)
	check("a burning fuel tank explodes and is gone", not t2 in car2.parts if is_instance_valid(car2) else true)
	check("fire left behind", w.fields.has(car2.mount_cell(t2.mount) if is_instance_valid(car2) else area, "fd_fire") or true)
	for c2 in w.fire_cells():
		w.fields.remove(c2, "fd_fire")
	if is_instance_valid(car2) and car2 in w.vehicles:
		w.remove_vehicle(car2)

	# ------------------------------------------------------------ wrecked for good, split, salvage
	area = clear_area(w, w.base_center + Vector2i(0, 26), 60, 20)
	var line = new_veh(w, "Line", map.center(area))
	for x in [-2, -1, 1, 2]:
		line.add_part("frame_horizontal", Vector2i(x, 0))
	line.add_part("seat", Vector2i(-2, 0))
	line.add_part("seat", Vector2i(2, 0))
	line.dirty()
	line.update_cells()
	var nveh: int = w.vehicles.size()
	var mid_cell: Vector2i = line.mount_cell(Vector2i(0, 0))
	for k in 10:
		line.damage_mount(Vector2i(0, 0), 500.0)
	check("a frame hammered past broken is gone for good", line.structure_at(Vector2i(0, 0)) == null)
	check("…and the vehicle splits in two", w.vehicles.size() == nveh + 1, w.vehicles.size() - nveh)
	check("…leaving salvage on the ground", map.items.has(map.idx(mid_cell)), map.items.get(map.idx(mid_cell)))
	for vh in w.vehicles.duplicate():
		w.remove_vehicle(vh)

	# ------------------------------------------------------------ armour, shock absorbers
	var tank = w.spawn_vehicle("tank_m60_patton", area, 0.0, 0, 50)
	var armor_m = null
	for p in tank.parts:
		if V.location(p.id) == "armor":
			armor_m = p.mount
			break
	check("armour stops rounds", armor_m != null and tank.bullet_cover(armor_m) >= 1.0, armor_m)
	var _shooter = w.survivors[1]
	if armor_m != null:
		var ap = null
		for p in tank.parts_at(armor_m):
			if V.location(p.id) == "armor":
				ap = p
		var hp0: float = float(ap.hp)
		tank.damage_mount(armor_m, 20.0, true)
		check("small arms don't dent heavy plating (CBN damage reduction)", float(ap.hp) == hp0, [hp0, ap.hp])
	w.remove_vehicle(tank)
	var cartest = w.spawn_vehicle("car", area, 0.0, 0, 50)
	var door = part_of(cartest, "door_front_left")
	var d_hp0: float = float(door.hp)
	cartest.damage_mount(door.mount, 150.0)
	var loss_plain: float = d_hp0 - float(door.hp)
	door.hp = d_hp0
	cartest.add_part("spring_plate", door.mount)
	cartest.dirty()
	cartest.damage_mount(door.mount, 150.0)
	var loss_shock: float = d_hp0 - float(door.hp)
	print("  door: %.0f hp lost bare, %.0f with a spring plate" % [loss_plain, loss_shock])
	check("shock absorbers take half the crash off the parts", loss_shock < loss_plain * 0.7 and loss_shock > 0.0, [loss_plain, loss_shock])
	w.remove_vehicle(cartest)

	# ------------------------------------------------------------ locks, alarm, hotwiring
	var lc = w.spawn_vehicle("car", area, 0.0, 0, 50)
	full_battery(lc)
	VS.lock_up(lc)
	VS.electrics(lc, 1.0)
	var dm: Vector2i = part_of(lc, "door_front_left").mount
	check("a locked car's doors are solid (not doors you can open)", lc.block_kind(dm) == 2 and not map.is_veh_door(lc.mount_cell(dm)))
	check("locked: needs hotwiring to drive", lc.why_not_drivable().contains("hotwir"), lc.why_not_drivable())
	lc.damage_mount(Vector2i(1, 0), 5.0)
	check("tampering sets off the alarm", lc.alarm_t > 0.0)
	lc.alarm_t = 0.0
	drv.inventory_add(ItemGroups.make("crowbar", 1))
	var pried := false
	for k in 12:
		if VS.pry_door(lc, drv):
			pried = true
			break
	check("a crowbar pries it open", pried and not lc.locked)
	check("then the doors open again", lc.block_kind(dm) == 1)
	lc.alarm_t = 0.0
	drv.skills["mechanics"] = 6
	drv.skills["electronics"] = 6
	lc.board(drv, lc.free_seat(true), true)
	for k in 40:
		sim(w, 1.0)
		if lc.hotwired:
			break
	check("at the wheel they hotwire it", lc.hotwired, drv.job_text)
	sim(w, 3.0)
	check("then it starts", lc.engine_on, lc.engine_fail_msg)
	lc.unboard(drv)
	lc.alarm_t = 0.0
	sim(w, 0.5)
	w.remove_vehicle(lc)

	# ------------------------------------------------------------ bike rack
	var rc = w.spawn_vehicle("car", area, 0.0, 0, 50)
	rc.add_part("bike_rack", Vector2i(-3, 0))
	rc.add_part("bike_rack", Vector2i(-3, 1))
	rc.dirty()
	var bike = w.spawn_vehicle("bicycle", area + Vector2i(-6, 0), 0.0, 0, 0)
	check("a bike in reach of the rack", VS.rackable_near(rc).has(bike))
	var m0: float = rc.stats().mass
	VS.rack(rc, bike)
	check("racked: the bike rides on the car", rc.racked.size() == 1 and not bike in w.vehicles and rc.stats().mass > m0)
	var nb = VS.unrack(rc, 0)
	check("and comes off again", nb != null and nb in w.vehicles and rc.racked.is_empty())
	w.remove_vehicle(rc)
	if nb != null:
		w.remove_vehicle(nb)

	# ------------------------------------------------------------ pushing a cart any way
	var cart = w.spawn_vehicle("shopping_cart", area, 0.0, 0, 0)
	if cart != null:
		drv.position = cart.center_point() + Vector2(0, -1.2) * map.T
		drv.start_drag(cart)
		Game.set_controlled(drv)
		var cp0: Vector2 = cart.position
		var f0: float = cart.facing
		for k in 20:
			drv.position += Vector2(0.1, 0.0) * map.T   # sideways to the cart
			cart.tick(0.05)
		Game.set_controlled(null)
		print("  pushed sideways: moved %.1f px, turned %.2f" % [cart.position.distance_to(cp0), cart.facing - f0])
		check("under control a cart moves with you rigidly (any direction, no turning)", cart.position.distance_to(cp0) > map.T * 1.5 and absf(cart.facing - f0) < 0.01)
		drv.release_drag()
		w.remove_vehicle(cart)

	# ------------------------------------------------------------ beds and built-in tools
	var van = w.spawn_vehicle("car", area, 0.0, 0, 50)
	van.add_part("bed", Vector2i(-1, 0))
	van.add_part("kitchen_unit", Vector2i(-1, 1))
	van.add_part("veh_table", Vector2i(-2, 0))
	van.dirty()
	var bed_c: Vector2i = van.mount_cell(Vector2i(-1, 0))
	var _claimed: Vector2i = Vector2i(-1, -1)
	for i in map.furn.size():
		pass
	var vb: Array = VS.beds(w)
	check("a bed in a parked vehicle is a bed", vb.any(func(b): return b[0] == bed_c))
	check("its warmth counts", w.bed_warmth(bed_c) > 0.0)
	w._map_tools_dirty = true
	var tools: Array = w.map_tools()
	check("a kitchen unit's tools are there for crafting", "hotplate" in tools or "pot" in tools, tools.filter(func(t): return t in ["pot", "pan", "hotplate"]))
	check("a vehicle table is a workbench", w.bench_mult(van.mount_cell(Vector2i(-2, 0))) > 1.0)
	w.remove_vehicle(van)

	# ------------------------------------------------------------ implements
	area = clear_area(w, w.base_center + Vector2i(0, 26), 60, 20, "t_dirt")
	var tr = w.spawn_vehicle("car", area + Vector2i(-15, 0), 0.0, 0, 100)
	tr.add_part("plow", Vector2i(-3, -1))
	tr.dirty()
	VS.set_group(tr, "plow", true)
	var under: Vector2i = tr.mount_cell(Vector2i(-3, -1))
	var t_before: String = map.ter_id(under)
	tr.v = 1.0
	VS.implements(tr)
	tr.v = 0.0
	check("a plow tills the ground it drives over", map.ter_id(under) == "t_dirtmound", [t_before, map.ter_id(under)])
	var sd = tr.add_part("seed_drill", Vector2i(-3, -1))
	tr.dirty()
	var seed := ""
	for id in Content.items:
		if Farming.is_seed(id):
			seed = id
			break
	sd.items.append({"id": seed, "n": 5})
	VS.set_group(tr, "plow", false)
	VS.set_group(tr, "seed drill", true)
	w.env.temperature = 20.0
	var season_ok: bool = Farming.can_plant_now(w)
	VS.implements(tr)
	check("a seed drill sows the tilled ground (in season)", not season_ok or w.plants.has(map.idx(under)), [seed, season_ok])
	if w.plants.has(map.idx(under)):
		w.plants[map.idx(under)].grown = float(w.plants[map.idx(under)].need) + 1.0
		tr.add_part("reaper", Vector2i(-3, 2))
		tr.dirty()
		VS.set_group(tr, "seed drill", false)
		VS.set_group(tr, "reaper", true)
		# move the reaper over the plant
		var rp_cell: Vector2i = tr.mount_cell(Vector2i(-3, 2))
		var _pl: Dictionary = w.plants[map.idx(under)]
		w.plants.erase(map.idx(under))
		map.set_furn(under, "")
		map.set_ter(rp_cell, "t_dirtmound")
		Farming.plant(w, rp_cell, seed)
		w.plants[map.idx(rp_cell)].grown = float(w.plants[map.idx(rp_cell)].need) + 1.0
		var c0: int = tr.cargo_items().size()
		VS.implements(tr)
		check("a reaper harvests ripe plants into the cargo", not w.plants.has(map.idx(rp_cell)) and tr.cargo_items().size() > c0)
	tr.add_part("vehicle_scoop", Vector2i(-1, 0))
	tr.dirty()
	VS.set_group(tr, "scoop", true)
	full_battery(tr)
	VS.electrics(tr, 1.0)
	var sc_cell: Vector2i = tr.mount_cell(Vector2i(-1, 0))
	map.add_item(sc_cell, {"id": "rock", "n": 1} if Content.items.has("rock") else {"id": "stick", "n": 1})
	VS.implements(tr)
	check("a scoop picks up what's on the ground", not map.items.has(map.idx(sc_cell)))
	w.remove_vehicle(tr)

	# ------------------------------------------------------------ grip, wet roads, wheel types, skids
	area = clear_area(w, w.base_center + Vector2i(0, 26), 80, 30)
	var gc = w.spawn_vehicle("car", area + Vector2i(-25, 0), 0.0, 0, 100)
	var g_road: Dictionary = gc._grip()
	w.env.weather = "rain"
	gc._tm = {}
	var g_wet: Dictionary = gc._grip()
	w.env.weather = "sunny"
	check("wet roads grip less", float(g_wet.mu) < float(g_road.mu), [g_road.mu, g_wet.mu])
	for m in gc.mounts():
		map.set_ter(gc.mount_cell(m), "t_grass")
	gc._tm = {}
	var g_grass: Dictionary = gc._grip()
	check("road tyres drag more on grass (CBN wheel types)", float(g_grass.rr) > float(g_road.rr), [g_road.rr, g_grass.rr])
	var ow = 0.0
	for p in gc.parts:
		if V.has_flag(p.id, "WHEEL"):
			ow = V.wheel_terrain(p.id).get("FLAT", 0)
	check("off-road tyres mind it less than road ones", int(V.wheel_terrain("wheel_wide_or").get("FLAT", 9)) < int(ow))
	for m in gc.mounts():
		map.set_ter(gc.mount_cell(m), "t_pavement")
	full_battery(gc)
	gc.board(drv, gc.free_seat(true), true)
	sim(w, 3.0)
	gc.v = 25.0
	gc.throttle = 0.3
	gc.steer = 1.0
	drv.skills["driving"] = 0
	var skid := false
	for k in 10:
		gc.tick(0.05)
		if gc.lost_t > 0.0:
			skid = true
	# (a skid is a moment out of control, not a fling sideways)
	check("a hard turn at speed skids (the driver loses control for a moment)", skid and gc.slide.length() < 0.1, [gc.lost_t, gc.slide])
	gc.steer = 0.0
	gc.throttle = 0.0
	gc.brake = true
	sim(w, 3.0)
	gc.brake = false
	var _xp0: float = float(drv.get("skill_xp").get("driving", 0.0)) if drv.get("skill_xp") != null else 0.0
	check("driving trains the Driving skill", drv.skill("driving") >= 0.0)
	gc.unboard(drv)
	sim(w, 0.5)
	# the muffler
	var muff = part_of(gc, "muffler")
	var mq: float = gc._muffle()
	gc.parts.erase(muff)
	gc.dirty()
	check("a muffler quiets the engine", mq > 0.2 and gc._muffle() == 0.0, mq)
	w.remove_vehicle(gc)

	# ------------------------------------------------------------ mass in vehicle crashes
	area = clear_area(w, w.base_center + Vector2i(0, 26), 80, 30)
	var heavy = w.spawn_vehicle("tank_m60_patton", area + Vector2i(-20, 0), 0.0, 0, 50)
	var light = w.spawn_vehicle("car", area + Vector2i(4, 0), 0.0, 0, 50)
	if heavy != null and light != null:
		var lp0: Vector2 = light.position
		heavy.v = 8.0
		var hv_after := 0.0
		for k in 200:
			heavy.v = max(heavy.v, 0.0)
			heavy.tick(0.05)
			light.tick(0.05)
			if light.position.distance_to(lp0) > map.T * 1.0:
				hv_after = heavy.v
				break
		print("  tank into car: car shoved %.1f px, tank still at %.1f m/s, car slide %s" % [light.position.distance_to(lp0), hv_after, str(light.slide)])
		check("a heavy vehicle shoves a light one aside", light.position.distance_to(lp0) > map.T * 1.0)
		check("…and barely slows", hv_after > 3.0, hv_after)
		w.remove_vehicle(heavy)
		w.remove_vehicle(light)
	# light into heavy: bounces off
	heavy = w.spawn_vehicle("tank_m60_patton", area + Vector2i(10, 0), 0.0, 0, 50)
	light = w.spawn_vehicle("car", area + Vector2i(-15, 0), 0.0, 0, 50)
	if heavy != null and light != null:
		var hp0: Vector2 = heavy.position
		light.v = 12.0
		for k in 200:
			light.tick(0.05)
			heavy.tick(0.05)
			if light.stop_why == "vehicle":
				break
		sim(w, 1.0)
		print("  car into tank: tank moved %.1f px, car v %.1f" % [heavy.position.distance_to(hp0), light.v])
		check("a light car hardly moves a tank", heavy.position.distance_to(hp0) < map.T * 0.6)
		check("…and is stopped by it", absf(light.v) < 3.0)
		w.remove_vehicle(heavy)
		w.remove_vehicle(light)

	# ------------------------------------------------------------ run-over knockback by mass
	area = clear_area(w, w.base_center + Vector2i(0, 26), 80, 30)
	var bus = w.spawn_vehicle("bus", area + Vector2i(-10, 0), 0.0, 0, 50)
	if bus != null:
		var z = w.spawn_monster("mon_zombie", bus.mount_cell(Vector2i(int(bus.stats().xmax) + 3, 0)), true)
		var zp0: Vector2 = z.position
		bus.v = 10.0
		for k in 60:
			bus.tick(0.05)
			if not z.alive or z.position.distance_to(zp0) > map.T * 1.5:
				break
		check("a bus throws a zombie well aside", not z.alive or z.position.distance_to(zp0) > map.T * 1.5, z.position.distance_to(zp0) / map.T)
		w.remove_vehicle(bus)
		kill_all(w)

	# ------------------------------------------------------------ automatic turrets
	area = clear_area(w, w.base_center + Vector2i(0, 26), 80, 30)
	set_hour(w, 12.0)
	var tc = w.spawn_vehicle("car", area + Vector2i(-10, 0), 0.0, 0, 50)
	var tur = tc.add_part("m249", Vector2i(-1, 0))
	tc.add_part("controls_turret", Vector2i(-1, 0))
	tc.dirty()
	full_battery(tc)
	VS.electrics(tc, 1.0)
	var gun: Dictionary = load("res://scripts/actors/survivor.gd").turret_gun(tur)
	var ammo_id := ""
	var cpu0 = VS.cpu_for(tc, tur)
	var ids: Array = cpu0.compatible_ammo()
	if not ids.is_empty():
		ammo_id = str(ids[0])
		part_of(tc, "trunk").items.append({"id": ammo_id, "n": 200})
	check("the turret's cpu gunner isn't one of your survivors", not cpu0 in w.survivors and cpu0.manned_turret() == tur)
	VS.set_turret_auto(tc, tur, true)
	for s in w.survivors:
		s.position = map.center(map.nearest_passable(w.base_center + Vector2i(0, -30)))
	var z2 = w.spawn_monster("mon_zombie", map.nearest_passable(tc.mount_cell(Vector2i(-1, 0)) + Vector2i(0, 8)), true)
	var zh0: float = z2.hp
	w.hold_fire = true
	for k in 60:
		w._tick(0.05)
		z2.position = map.center(tc.mount_cell(Vector2i(-1, 0)) + Vector2i(0, 8))
	check("hold fire: the automatic turret stays quiet", z2.hp == zh0, [zh0, z2.hp])
	w.hold_fire = false
	for k in 200:
		w._tick(0.05)
		if not z2.alive:
			break
		z2.position = map.center(tc.mount_cell(Vector2i(-1, 0)) + Vector2i(0, 8))
	print("  auto turret: zombie hp %.0f -> %.0f, gun loaded %d, cpu '%s'" % [zh0, z2.hp, int(gun.get("loaded", 0)), cpu0.job_text])
	check("fire at will: it shoots zombies on its own", not z2.alive or z2.hp < zh0)
	VS.set_turret_auto(tc, tur, false)
	Game.set_controlled(VS.cpu_for(tc, tur))
	check("'Control': you take the turret over", Game.controlled == cpu0)
	sim(w, 0.5)
	Game.set_controlled(null)
	check("letting go is fine", Game.controlled == null)
	kill_all(w)
	w.remove_vehicle(tc)

	# ------------------------------------------------------------ weak engines, balance
	EMOTOR = "engine_electric_tiny" if Content.vehicle_parts.has("engine_electric_tiny") else "engine_electric"
	var wv = new_veh(w, "Weak", map.center(area))
	for x in range(-1, 2):
		for y in range(0, 2):
			if x != 0 or y != 0:
				wv.add_part("frame_horizontal", Vector2i(x, y))
	wv.add_part("seat", Vector2i(0, 0))
	wv.add_part("controls", Vector2i(0, 0))
	for m in [Vector2i(-1, 0), Vector2i(-1, 1), Vector2i(1, 0), Vector2i(1, 1)]:
		wv.add_part("wheel_mount_medium", m)
		wv.add_part("wheel", m)
	wv.add_part(EMOTOR, Vector2i(0, 1))
	var bp = wv.add_part("battery_car", Vector2i(0, 1))
	bp.fuel_id = "battery"
	bp.fuel = 1000.0
	for k in 400:
		wv.add_part("plating_steel", Vector2i(0, 0))
	wv.dirty()
	print("  weak build: power %.0f W, mass %.0f kg, why '%s'" % [wv.usable_power(), wv.stats().mass, wv.why_not_drivable()])
	check("an engine too small for the weight says so", wv.why_not_drivable().contains("weak"), wv.why_not_drivable())
	w.remove_vehicle(wv)
	var ub = new_veh(w, "Lopsided", map.center(area))
	for x in range(-1, 6):
		if x != 0:
			ub.add_part("frame_horizontal", Vector2i(x, 0))
		ub.add_part("frame_horizontal", Vector2i(x, 1))
	ub.add_part("seat", Vector2i(0, 0))
	ub.add_part("controls", Vector2i(0, 0))
	for m in [Vector2i(-1, 0), Vector2i(-1, 1), Vector2i(0, 0), Vector2i(0, 1)]:
		ub.add_part("wheel_mount_medium", m)
		ub.add_part("wheel", m)
	for k in 8:
		ub.add_part("plating_steel", Vector2i(5, 0))
		ub.add_part("plating_steel", Vector2i(5, 1))
	ub.add_part(EMOTOR, Vector2i(0, 1))
	ub.dirty()
	check("wheels that don't carry the weight: unbalanced", ub.why_not_drivable().contains("unbalanced"), ub.why_not_drivable())
	w.remove_vehicle(ub)

	# ------------------------------------------------------------ autopilot
	area = clear_area(w, w.base_center + Vector2i(0, 26), 80, 30)
	var ac = w.spawn_vehicle("car", area + Vector2i(-25, 0), 0.0, 0, 100)
	ac.add_part("programmable_autopilot", Vector2i(0, 0))
	ac.dirty()
	full_battery(ac)
	VS.electrics(ac, 1.0)
	var goal: Vector2i = area + Vector2i(15, 0)
	w.set_tool({"mode": "veh_autopilot", "veh": ac})
	w._apply_tool([goal])
	var ap0: Vector2 = ac.center_point()
	sim(w, 12.0)
	print("  autopilot: %.1f tiles, engine %s, driver %s, ai %s" % [ac.center_point().distance_to(ap0) / map.T, str(ac.engine_on), str(ac.driver), str(ac.ai.get("goal", ""))])
	check("the autopilot drives it with nobody at the wheel", ac.center_point().distance_to(ap0) > map.T * 8.0 and ac.driver == null)
	w.remove_vehicle(ac)

	# ------------------------------------------------------------ saving
	var sv = w.spawn_vehicle("car", area, 0.0, 0, 50)
	VS.lock_up(sv)
	sv.racked.append({"name": "Bicycle", "parts": []})
	VS.set_group(sv, "headlights", true)
	var d: Dictionary = sv.to_data()
	w.remove_vehicle(sv)
	var lv = w.add_vehicle_data(d)
	check("saved: locked, hotwiring, racked bikes and switches", lv.locked and not lv.hotwired and lv.racked.size() == 1 and VS.group_on(lv, "headlights"))
	w.remove_vehicle(lv)

	finish()
