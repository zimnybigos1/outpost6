## Cabling vehicles to the grid and to
## each other, the exploration screen refreshing, vehicle mass and skids,
## map extras as timed places, and smooth line of sight from vehicles.
extends "res://tests/lib/test_case.gd"
const IG = preload("res://scripts/core/itemgroups.gd")
const VSys = preload("res://scripts/vehicles/vehicle_systems.gd")
const V = preload("res://scripts/vehicles/vehicles.gd")
const Grid = preload("res://scripts/game/grid.gd")
const MX = preload("res://scripts/game/map_extras.gd")
const Jobs = preload("res://scripts/game/jobs.gd")
const Drive = preload("res://tests/cbn/vehicle_driving_test.gd")




func sim(w, secs: float) -> void:
	for i in int(secs / 0.05):
		w._tick(0.05)


func run(main) -> void:
	var w = main.world
	var map = w.map
	w.horde.next_time = Game.time + 1e9
	var t26 = Drive.new()

	# ------------------------------------------------------------ cables
	t26.kill_all(w)
	var area: Vector2i = t26.clear_area(w, w.base_center + Vector2i(0, 26), 60, 16)
	var s = w.survivors[0]
	for o in w.survivors:
		o._cancel_job()
	t26.park_all_others(w, [s])
	s.position = map.center(area + Vector2i(-6, 2))
	var car = t26.ready_car(w, "car", area + Vector2i(-4, 0), 0.0, null)
	var car2 = t26.ready_car(w, "car", area + Vector2i(10, 0), 0.0, null)
	check("cables: CBN's jumper cable and heavy-duty cable", Grid.cables().has("jumper_cable") and Grid.cables().has("jumper_cable_heavy") and Grid.cable_length("jumper_cable_heavy") == 20)
	var g = w.grid
	var conn: Vector2i = area + Vector2i(-4, 4)
	map.set_furn(conn, "f_cable_connector")
	g.scan()
	var opts: Array = main.hud.cable_options(s, car)
	check("no cable: the option says what's needed", opts.any(func(e): return not e.ok and str(e.text).contains("needs a cable")), opts.map(func(e): return e.text))
	s.inventory.append(IG.make("jumper_cable", 1))
	opts = main.hud.cable_options(s, car)
	var to_grid: Array = opts.filter(func(e): return e.target != null and e.target.kind == "grid" and e.ok)
	check("with a jumper cable it can be connected to the grid (cable connector in reach)", not to_grid.is_empty(), opts.map(func(e): return e.text))
	var to_car: Array = opts.filter(func(e): return e.target != null and e.target.kind == "vehicle")
	check("…or to the other car, but a 3-tile jumper cable doesn't reach it", not to_car.is_empty() and not to_car[0].ok and str(to_car[0].text).contains("longer than 3"), to_car.map(func(e): return e.text))
	s.give_order(Jobs.VehicleActJob.new(car, car.parts[0], "plug", to_grid[0].target))
	sim(w, 12.0)
	check("plugged in: the car is on the grid", g.linked_vehicles().has(car) and g.is_linked(car))
	check("…and the cable went with it", not s.inventory.any(func(x): return x.id == "jumper_cable"))
	# the heavy-duty cable from storage: fetched, then car to car
	var store_c: Vector2i = area + Vector2i(-10, -4)
	map.add_item(store_c, IG.make("jumper_cable_heavy", 1))
	var t2: Array = g.targets(car2).filter(func(t): return t.kind == "vehicle" and t.veh == car)
	check("a target: the other car", not t2.is_empty())
	var src: Dictionary = g.find_cable(s, [car2, car], t2[0].dist if not t2.is_empty() else 99.0)
	check("a heavy-duty cable in storage reaches it", src.get("from", "") == "storage" and src.get("id", "") == "jumper_cable_heavy", src)
	s.give_order(Jobs.VehicleActJob.new(car2, car2.parts[0], "plug", t2[0]))
	sim(w, 25.0)
	check("…fetched from storage and run car to car", g.linked_to(car, car2) and map.items_at(store_c).is_empty())
	check("a car cabled to a car on the grid is on the grid too (a chain)", g.linked_vehicles().has(car2))
	check("the menu says what it's hooked to", g.link_text(car2).contains("Car") or g.link_text(car2).contains(car.vname), g.link_text(car2))
	# cars cabled together, not to the grid: they even out their charge
	g.unlink(car, s)
	check("unplugged from the grid: the cable comes back", s.inventory.any(func(x): return x.id == "jumper_cable"))
	for p in VSys._batteries(car):
		p.fuel = 0.0
	for p in VSys._batteries(car2):
		p.fuel = V.battery_kj(str(p.id))
	g._share_between_vehicles()
	var f1: float = VSys.battery_left(car) / maxf(1.0, VSys.battery_cap(car))
	var f2: float = VSys.battery_left(car2) / maxf(1.0, VSys.battery_cap(car2))
	check("two cars cabled together share their charge (CBN)", absf(f1 - f2) < 0.02 and f1 > 0.3, [f1, f2])
	var saved: Dictionary = g.to_data()
	var g2 = Grid.new(w)
	g2.from_data(saved)
	check("links between vehicles are saved", g2.linked_to(car, car2))
	# drive one off: the cable drops
	car2.position += Vector2(map.T * 30, 0)
	car2.update_cells()
	g._check_links()
	check("drive off and the cable comes loose (and drops)", not g.linked_to(car, car2))
	w.remove_vehicle(car)
	w.remove_vehicle(car2)

	# ------------------------------------------------------------ exploration screen
	main.hud.toggle_menu("Exploration")
	await get_tree().process_frame
	var em = main.hud.menu
	var is_expl: bool = em != null and em.has_method("_signature")
	check("the exploration screen opens", is_expl)
	if is_expl:
		var n0: int = em.checks.size()
		var n_known: int = w.expl.known.size()
		w.expl.spot_extra("")
		var gone = w.survivors[w.survivors.size() - 1]
		w.detach_survivor(gone)
		for i in 50:
			await get_tree().process_frame
		check("…and refreshes by itself when someone leaves or a place is found", em.checks.size() == n0 - 1 and em.loc_list.item_count >= n_known + 1, [n0, em.checks.size(), n_known, em.loc_list.item_count])
		w.attach_survivor(gone, w.arrival_cell())
		main.hud.toggle_menu("Exploration")

	# ------------------------------------------------------------ vehicle physics
	t26.clear_area(w, w.base_center + Vector2i(0, 26), 80, 12)
	var light = t26.ready_car(w, "car", area + Vector2i(-30, 0), 0.0, s)
	var heavy_id := "military_cargo_truck"
	check("heavier vehicles: wheels turn slower, they swing round slower", light.steer_rate() > 2.5 and light.yaw_tau() < 0.2)
	var hv = w.spawn_vehicle(heavy_id, area + Vector2i(20, 0), 0.0, 0, 100)
	check("…a 6 t truck: under half the car's steering speed, three times its yaw lag", hv.steer_rate() < light.steer_rate() * 0.5 and hv.yaw_tau() > light.yaw_tau() * 3.0, [hv.steer_rate(), hv.yaw_tau(), light.steer_rate(), light.yaw_tau()])
	check("…and brakes that grip less of the road", hv.brake_factor() < 0.8 and light.brake_factor() > 0.99, [hv.brake_factor(), light.brake_factor()])
	w.remove_vehicle(hv)
	# a hard turn on ice: out of control, no fling sideways, the brake does nothing
	w.env.snow = 10.0
	light._tm = {}
	light.v = 18.0
	var lost := false
	for i in 12:
		light.steer = 1.0
		light.throttle = 0.0
		light.tick(0.05)
		if light.lost_t > 0.0:
			lost = true
			break
	check("a hard turn on ice: the driver loses control", lost and light.slide.length() < 0.05, [light.lost_t, light.slide])
	var v0: float = light.v
	light.brake = true
	light.steer = -1.0
	var wh0: float = light.wheel
	light.tick(0.05)
	check("…out of control the brakes and the wheel do nothing", light.wheel == wh0 and light.v > v0 - 0.5, [wh0, light.wheel, v0, light.v])
	light.brake = false
	w.env.snow = 0.0
	light.unboard(s)
	w.remove_vehicle(light)

	# ------------------------------------------------------------ map extras
	var en: Array = MX.enabled()
	check("map extras: a score of CBN's can be spotted", en.size() >= 18 and en.has("mx_supplydrop") and en.has("mx_helicopter") and en.has("mx_roadblock"), en)
	check("…the rest are blacklisted in the Outpost 6 mod, with reasons", MX.left_out().values().all(func(r): return r != "not in Outpost 6 yet") and MX.left_out().has("mx_portal"), MX.left_out())
	var loc: Dictionary = MX.make_location(w.rng, "mx_supplydrop")
	check("a spotted one is a place with a time limit", loc.kind == "extra" and loc.name == "Supply Drop" and MX.hours_left(loc) >= 47.0 and MX.hours_left(loc) <= 97.0, loc)
	w.expl.known.append(loc)
	Game.time = float(loc.expires) + 10.0
	w.expl.tick()
	check("past its time it's gone from the list", not w.expl.known.has(loc))
	check("'location spotted' is in the event pool", w.horde.cfg().get("events", {}).has("location_spotted"))
	var nk: int = w.expl.known.size()
	w.horde.start_event("location_spotted")
	check("…and adds a place when it happens", w.expl.known.size() == nk + 1 and w.expl.known[w.expl.known.size() - 1].has("expires"))
	check("wild places aren't hidden by a map extra in the same land", w.expl.wild_finds().size() == 4 - w.expl.known.filter(func(l): return l.has("wild") and not l.has("extra")).size())
	# a site: a supply drop with its crates
	var drop: Dictionary = MX.make_location(w.rng, "mx_helicopter")
	var party: Array = [w.survivors[0], w.survivors[1], w.survivors[2]]
	for p in party:
		w.detach_survivor(p)
	main.start_expedition({"loc": drop, "members": party, "kind": "travel"})
	var sw = main.site_world
	for i in 20:
		await get_tree().process_frame
	var bodies := 0
	for k in sw.map.items:
		for it in sw.map.items[k]:
			if str(it.id) == "corpse_generic_human":
				bodies += 1
	check("a helicopter crash: the wreck, the dead crew, the smoke", sw.vehicles.size() >= 1 and bodies >= 2 and not sw.fields.cells.is_empty(), [sw.vehicles.map(func(v): return v.vname), bodies, sw.fields.cells.size()])

	# ------------------------------------------------------------ smooth sight in a vehicle
	var f = sw.fog
	Settings.smooth_fog = true
	f.apply_smooth()
	var vc: Vector2i = sw.map.nearest_passable(party[0].cell() + Vector2i(0, -8))
	t26.clear_area(sw, vc, 16, 10)
	var ac = sw.spawn_vehicle("armored_car", vc, 0.0, 0, 100)
	var tseat := -1
	for i in ac.parts.size():
		if V.has_flag(ac.parts[i].id, "SEAT") or V.has_flag(ac.parts[i].id, "BOARDABLE"):
			for q in ac.parts:
				if q.mount == ac.parts[i].mount and V.has_flag(q.id, "TURRET"):
					tseat = i
	ac.board(party[0], ac.free_seat(true), true)
	if tseat >= 0:
		ac.board(party[1], tseat, false)
	for i in 6:
		f._process(0.016)
		sw._tick(0.05)
	check("smooth sight: the armoured car's armour is its own set of occluders", f._veh_occ.has(ac) and f._veh_occ[ac].node.get_child_count() > 0)
	var gm: int = f._mask_for(party[1])
	check("…which its turret gunner sees past (as the tile sight does)", tseat >= 0 and gm & (1 << int(f._veh_occ[ac].bit)) == 0 and f._mask_for(party[0]) & (1 << int(f._veh_occ[ac].bit)) != 0, [tseat, gm])
	f._occ_dirty = false
	ac.v = 6.0
	ac.throttle = 0.3
	for i in 10:
		sw._tick(0.05)
	check("…a moving vehicle doesn't rebuild the map's occluders (it moves its own)", not f._occ_dirty and f._occ_dirty_levels.is_empty())
	f._process(0.016)
	check("…which follow it", f._veh_occ[ac].node.position == ac.position)
	check("the light picture is drawn at half resolution", f._light_vp.size.x <= get_viewport().size.x / 2 + 1)

	finish()
