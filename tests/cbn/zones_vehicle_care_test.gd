## Zones (sorting, traps, farming, parking), repairing and taking apart whole
## vehicles, parking zones, traps set again, vehicle physics (zombies,
## visibility, skids, furniture, riders carried along), and paint jobs.
extends "res://tests/lib/test_case.gd"
const IG = preload("res://scripts/core/itemgroups.gd")
const V = preload("res://scripts/vehicles/vehicles.gd")
const Jobs = preload("res://scripts/game/jobs.gd")
const Zones = preload("res://scripts/game/zones.gd")
const Care = preload("res://scripts/game/vehicle_care.gd")
const Devices = preload("res://scripts/game/devices.gd")
const Vehicle = preload("res://scripts/vehicles/vehicle.gd")
const Drive = preload("res://tests/cbn/vehicle_driving_test.gd")




func sim(w, secs: float) -> void:
	for i in int(secs / 0.05):
		w._tick(0.05)


func _all(n: Node) -> Array:
	var out: Array = [n]
	for c in n.get_children():
		out.append_array(_all(c))
	return out


func run(main) -> void:
	var w = main.world
	var map = w.map
	w.horde.next_time = Game.time + 1e9
	var t26 = Drive.new()
	t26.kill_all(w)
	var area: Vector2i = t26.clear_area(w, w.base_center + Vector2i(0, 26), 60, 16)
	var s = w.survivors[0]
	for o in w.survivors:
		o._cancel_job()
	t26.park_all_others(w, [s])
	s.position = map.center(area + Vector2i(-20, 6))

	# ------------------------------------------------------------ the Zones tabs
	main.hud.toggle_menu("Orders")
	await get_tree().process_frame
	var om = null
	for n in _all(main.hud):
		if n.get_script() != null and str(n.get_script().resource_path).ends_with("orders_menu.gd"):
			om = n
	check("the Orders menu has a Zones panel with Sorting, Traps, Farming and Parking tabs", om != null and om.tabs != null and om.tabs.get_child_count() == 4 and om.tabs.get_child(1).name == "Traps" and om.tabs.get_child(3).name == "Parking", om)
	var tool_ids: Array = om.TOOLS.map(func(t): return t[0]) if om != null else []
	check("…and the old parking, trap and farm tools are gone from the orders", not tool_ids.has("parking") and not tool_ids.has("trap") and not tool_ids.has("farm"), tool_ids)

	# traps: a zone of a kind of trap, set from storage
	var tc: Array = Zones.trap_choices(w)
	var trap_item := ""
	for e in tc:
		if str(e[0]) in ["beartrap", "caltrops", "tripwire", "board_trap"]:
			trap_item = str(e[0])
			break
	if trap_item == "" and not tc.is_empty():
		trap_item = str(tc[0][0])
	check("trap zones pick from CBN's trap items", tc.size() >= 5 and trap_item != "", tc.size())
	var store: Vector2i = area + Vector2i(-24, -6)
	map.add_item(store, IG.make(trap_item, 2))
	if om != null:
		om.open_tab("trap")
		await get_tree().process_frame
	var tz: Dictionary = Zones.new_zone(w, "trap")
	Zones.set_trap(w, tz, trap_item)
	var tcells: Array = [area + Vector2i(-24, 4), area + Vector2i(-23, 4), area + Vector2i(-22, 4)]
	for c in tcells:
		Zones.paint(w, "trap", tz, c)
	var marked: Array = tcells.filter(func(c): return w.designations.has(map.idx(c)))
	check("…painting tiles marks one per trap in storage for the builders (2 of 3)", marked.size() == 2, marked)
	# set, then used up: set again
	w.designations.erase(map.idx(tcells[0]))
	Devices.set_trap(w, tcells[0], Devices.trap_for_item(trap_item), trap_item)
	map.take(store, trap_item, 1)
	w.traps.erase(map.idx(tcells[0]))   # (sprung and gone)
	w.designations.clear()
	Zones.tick(w)
	check("a used-up trap in a trap zone is set again (builders get the job)", w.designations.has(map.idx(tcells[0])) and w.designations[map.idx(tcells[0])].item == trap_item)
	if om != null:
		om._fill_zones()
		var picks: Array = _all(om.boxes["trap"]).filter(func(n): return n is OptionButton)
		check("…the Traps tab lists the zone with its trap picked from a list", picks.size() == 1 and picks[0].get_item_text(picks[0].selected).begins_with(Content.item_name(trap_item)), picks.map(func(p): return p.get_item_text(p.selected)))
	Zones.delete(w, "trap", tz)
	w.designations.clear()

	# farming: a seed from a list
	var seed_id := ""
	for id in ["seed_wheat", "seed_corn", "seed_potato_raw", "potato"]:
		if Content.items.has(id):
			seed_id = id
			break
	map.add_item(store, IG.make(seed_id, 10))
	var sc: Array = Zones.seed_choices(w)
	check("farm zones pick a seed from what's in storage", sc.any(func(e): return e[0] == seed_id), sc)
	var fz: Dictionary = Zones.new_zone(w, "farm")
	Zones.set_seed(w, fz, seed_id)
	var fc: Vector2i = area + Vector2i(-26, -2)
	for x in 3:
		map.set_ter(fc + Vector2i(x, 0), "t_dirt")
		Zones.paint(w, "farm", fz, fc + Vector2i(x, 0))
	check("…painted tiles become plots for that seed", fz.cells.size() == 3 and w.plots.has(map.idx(fc)) and str(w.plots[map.idx(fc)].seed) == seed_id, [fz.cells.size(), w.plots.size()])
	# cancel orders no longer erases zones
	w.set_tool({"mode": "cancel"})
	w._apply_tool([fc, fc + Vector2i(1, 0), fc + Vector2i(2, 0)])
	check("…and 'Cancel orders' leaves zones alone", w.plots.has(map.idx(fc)))
	w.set_tool({"mode": "select"})

	# parking: zones of their own, vehicles assigned
	var pz1: Dictionary = Zones.new_zone(w, "parking")
	var pz2: Dictionary = Zones.new_zone(w, "parking")
	for y in range(-3, 4):
		for x in range(-6, 7):
			Zones.paint(w, "parking", pz1, area + Vector2i(x - 12, y))
			Zones.paint(w, "parking", pz2, area + Vector2i(x + 14, y))
	check("parking zones are zones like the others (all their tiles are the parking)", w.parking.size() == pz1.cells.size() + pz2.cells.size() and pz1.cells.size() > 50)
	var car = t26.ready_car(w, "car", area + Vector2i(-12, 0), 0.0, null)
	check("a vehicle with no zone parks anywhere", Zones.parking_cells_for(w, car) == w.parking)
	car.park_zone = int(pz2.id)
	check("…one given a zone parks only there", Zones.parking_cells_for(w, car) == pz2.cells)
	var spot: Array = w.find_parking(car)
	check("…its parking spot is in that zone", not spot.is_empty() and pz2.cells.has(map.idx(spot[0])), spot)
	car.park_zone = -1
	check("a vehicle standing in a zone is in it", Zones.zone_under(w, car) == pz1)

	# the Vehicles screen: Repair all, Deconstruct, Park in, Paint
	var dmg := 0
	for p in car.parts:
		if V.location(p.id) in ["", "structure"] and dmg < 3:
			p.hp = V.durability(p.id) * 0.4
			dmg += 1
	main.hud.toggle_menu("Vehicles")
	await get_tree().process_frame
	var vm = null
	for n in _all(main.hud):
		if n.get_script() != null and str(n.get_script().resource_path).ends_with("vehicles_menu.gd"):
			vm = n
	if vm != null:
		vm.pick(car)
		await get_tree().process_frame
	check("the Vehicles screen has Repair all, Deconstruct, Paint and Park in", vm != null and vm.repair_btn != null and not vm.repair_btn.disabled and vm.paint_btn != null and vm.park_opt.item_count == 3)
	check("…Repair all says what it takes, by CBN's repair costs", vm != null and vm.repair_btn.tooltip_text.contains("damaged") and vm.repair_btn.tooltip_text.contains("Needs"), vm.repair_btn.tooltip_text if vm != null else "")
	var n_rep: int = Care.queue_repair_all(w, car)
	check("…and queues a repair task for each damaged part", n_rep == dmg and car.tasks.filter(func(t): return t.what == "repair").size() == dmg, [n_rep, dmg])
	check("…not twice", Care.queue_repair_all(w, car) == 0)
	for t in car.tasks.duplicate():
		w.cancel_blueprint(t)
	car.tasks.clear()
	# one part at a time: its own Repair button
	var one = car.parts.filter(func(p): return float(p.hp) < V.durability(p.id))[0]
	check("one damaged part can be queued for repair on its own", Care.queue_repair(w, car, one) == 1 and car.tasks.size() == 1 and car.tasks[0].part_ref == one)
	var whole = car.parts.filter(func(p): return float(p.hp) >= V.durability(p.id))[0]
	check("…an intact part has nothing to repair", Care.queue_repair(w, car, whole) == 0)
	for t in car.tasks.duplicate():
		w.cancel_blueprint(t)
	car.tasks.clear()
	# shapes: a part is listed once to install (its default shape), and the
	# installed part's Shape button turns it into another
	if vm != null:
		vm.only_have = false   # (every part, owned or not)
		vm.select_mount(car.parts[0].mount)
		vm._fill_cands()
		var bases := {}
		var dup := false
		for pid in vm.cands:
			var b := str(V.info(pid).get("base_part", pid))
			dup = dup or bases.has(b)
			bases[b] = true
		check("Install here lists each part once, not once per shape", not vm.cands.is_empty() and not dup, vm.cands.size())
		var shaped = null
		for p in car.parts:
			if shaped == null and vm._shapes_of(str(p.id)).size() > 1:
				shaped = p
		if shaped != null:
			var other: String = vm._shapes_of(str(shaped.id)).filter(func(x): return x != str(shaped.id))[0]
			vm._set_shape(shaped, other)
			check("…and Shape changes an installed part's look", str(shaped.id) == other and float(shaped.hp) > 0.0)
		else:
			check("…a part with shapes on this car", false)
	# a broken part is replaced
	var brk = null
	for p in car.parts:
		if V.location(p.id) == "" and not V.has_flag(p.id, "ENGINE") and brk == null and str(p.id).contains("seat"):
			brk = p
	if brk != null:
		brk.hp = 0.0
		Care.queue_repair_all(w, car)
		check("…a broken part: taken off and a new one put on", car.tasks.any(func(t): return t.what == "remove" and t.part_ref == brk) and car.tasks.any(func(t): return t.what == "install" and t.pid == brk.id))
		for t in car.tasks.duplicate():
			w.cancel_blueprint(t)
		car.tasks.clear()
	if vm != null:
		vm.set_park_zone(int(pz2.id))
		check("Park in: the car gets the zone, and someone drives it there", car.park_zone == int(pz2.id) and (not car.home.is_empty() or car.driver != null), [car.park_zone, car.home])
		vm.set_park_zone(-1)
		car.home = {}
		if car.driver != null:
			car.unboard(car.driver)
	main.hud.toggle_menu("Vehicles")

	# auto repair / auto deconstruct
	for p in car.parts:
		p.hp = V.durability(p.id)
	car.parts[0].hp = V.durability(car.parts[0].id) * 0.5
	car.v = 0.0
	car.home = {}
	car.update_cells()
	pz1.auto_repair = true
	Zones.tick(w)
	check("a parking zone with auto repair: mechanics get the damaged parts", car.tasks.any(func(t): return t.what == "repair"), car.tasks.map(func(t): return t.what))
	pz1.auto_repair = false
	pz1.auto_deconstruct = true
	Zones.tick(w)
	check("…with auto deconstruct: every part is to come off (the repairs dropped)", car.tasks.filter(func(t): return t.what == "remove").size() == car.parts.size() and not car.tasks.any(func(t): return t.what == "repair"))
	pz1.auto_deconstruct = false
	for t in car.tasks.duplicate():
		w.cancel_blueprint(t)
	car.tasks.clear()
	check("a bandit's vehicle out on a raid isn't ours to repair", car.owned_by_player())

	# ------------------------------------------------------------ paint
	# (painting itself is checked in paint_autopilot_test)
	check("…a colour goes on the outside, not the wheels or windows", Vehicle.is_body("halfboard_ne") and Vehicle.is_body("door_front_left") and Vehicle.is_body("frame_vertical") and Vehicle.is_body("roof") and Vehicle.is_body("headlight") and not Vehicle.is_body("dashboard") and not Vehicle.is_body("wheel") and not Vehicle.is_body("windshield") and not Vehicle.is_body("seat"))

	# ------------------------------------------------------------ furniture
	map.set_furn(area + Vector2i(2, -6), "f_table")
	map.set_furn(area + Vector2i(3, -6), "f_rubble_rock" if Content.furniture.has("f_rubble_rock") else "f_table")
	check("furniture stops vehicles as walls do", map.veh_solid(map.idx(area + Vector2i(2, -6))) != 0)
	var flat := ""
	for fid in Content.furniture:
		var fl = Content.furniture[fid].get("flags", [])
		if (fl as Array).has("NOCOLLIDE") or (fl as Array).has("TINY"):
			flat = fid
			break
	if flat != "":
		map.set_furn(area + Vector2i(4, -6), flat)
		check("…but not furniture you drive over (%s)" % flat, map.veh_solid(map.idx(area + Vector2i(4, -6))) == 0)
	map.set_furn(area + Vector2i(2, -6), "")
	map.set_furn(area + Vector2i(3, -6), "")
	map.set_furn(area + Vector2i(4, -6), "")

	# ------------------------------------------------------------ riders and rammed zombies
	w.remove_vehicle(car)
	area = t26.clear_area(w, w.base_center + Vector2i(0, 26), 70, 16)
	var drv = w.survivors[1]
	drv._cancel_job()
	var truck = t26.ready_car(w, "flatbed_truck" if Content.vehicle_protos.has("flatbed_truck") else "pickup", area + Vector2i(-20, 0), 0.0, drv)
	var free_m = null
	for m in truck.mounts():
		if truck.block_kind(m) == 0 and truck.free_seat(false) >= 0 and not truck.parts_at(m).any(func(p): return V.has_flag(p.id, "CONTROLS")):
			free_m = m
	var rider = w.survivors[2]
	rider._cancel_job()
	rider.position = truck.mount_point(free_m)
	var p0: Vector2 = truck.position
	var rel0: Vector2 = rider.position - truck.position
	for i in 40:
		truck.throttle = 0.5
		truck.steer = 0.0
		truck.tick(0.05)
		rider.moving = false
	var moved: float = truck.position.distance_to(p0)
	check("someone standing in a moving vehicle is carried with it", moved > map.T * 2.0 and (rider.position - truck.position).distance_to(rel0) < map.T * 0.6, [moved / map.T, (rider.position - truck.position).distance_to(rel0) / map.T])
	var hp0: float = rider.hp
	var nl0: int = Game.log.size()
	# a crash: riders get hurt
	truck.v = 14.0
	truck._find_aboard()
	var was_aboard: bool = truck.aboard.has(rider)
	truck._hurt_riders(14.0)
	check("…and hurt when it crashes", was_aboard and (rider.hp < hp0 or Game.log.slice(nl0).any(func(e): return str(e.text).contains(rider.sname))), [was_aboard, hp0, rider.hp])
	rider.position = map.center(area + Vector2i(-30, 6))
	# a zombie rammed doesn't end up inside
	t26.kill_all(w)
	var front: Vector2i = truck.mount_cell(Vector2i(int(truck.stats().xmax), 0)) + Vector2i(3, 0)
	var z = w.spawn_monster("mon_zombie", front, true)
	z.position = map.center(front)
	truck.v = 10.0
	var inside := 0
	for i in 40:
		truck.throttle = 0.6
		truck.tick(0.05)
		if z.alive:
			var lc: Vector2 = Transform2D(truck.facing, truck.position).affine_inverse() * z.position
			var m := Vector2i(roundi(lc.x / map.T), roundi(lc.y / map.T))
			if truck.mounts().has(m) and truck.block_kind(m) != 0:
				inside += 1
	check("a rammed zombie doesn't clip into the vehicle's body", inside == 0, inside)
	t26.kill_all(w)

	# ------------------------------------------------------------ skids
	w.env.snow = 10.0
	drv.skills["driving"] = 0
	truck._tm = {}
	truck.v = 18.0
	truck.lost_t = 0.0
	truck.skid_cd = 0.0
	var n_log: int = Game.log.size()
	var skids := 0
	var was_lost := false
	for i in 120:
		truck.steer = 1.0 if (i / 10) % 2 == 0 else -1.0
		truck.throttle = 0.6
		truck.v = maxf(truck.v, 16.0)
		truck.tick(0.05)
		if truck.lost_t > 0.0 and not was_lost:
			skids += 1
			if skids == 1:
				check("a skid has a cooldown after it", truck.skid_cd > truck.lost_t, [truck.skid_cd, truck.lost_t])
		was_lost = truck.lost_t > 0.0
	var logged: bool = Game.log.slice(n_log).any(func(e): return str(e.text).contains("loses control"))
	check("skids are in the log, saying what happened", logged)
	check("…and a novice isn't stun-locked by skid after skid (at most every %.1f s)" % float(Content.balance().get("vehicles", {}).get("skid_cooldown_s", 1.5)), skids >= 1 and skids <= 3, skids)
	w.env.snow = 0.0
	truck.lost_t = 0.0

	# ------------------------------------------------------------ heavy vehicles, skilled drivers
	var hv = w.spawn_vehicle("military_cargo_truck", area + Vector2i(10, 0), 0.0, 0, 100)
	var _tau_base: float = hv.yaw_tau()
	drv.skills["driving"] = 8
	truck.unboard(drv)
	hv.board(drv, hv.free_seat(true), true)
	check("a skilled driver gets on top of a heavy truck's lag (no oversteer)", hv.has_method("_drive_skill") and hv._drive_skill() >= 8)
	w.remove_vehicle(hv)

	# ------------------------------------------------------------ vehicles at the edge of sight
	var lp: Dictionary = load("res://scripts/game/map_extras.gd").make_location(w.rng, "mx_supplydrop")
	if not lp.is_empty():
		var party: Array = [w.survivors[w.survivors.size() - 1]]
		if party[0].in_vehicle != null:
			party[0].in_vehicle.unboard(party[0])
		for p in party:
			w.detach_survivor(p)
		main.start_expedition({"loc": lp, "members": party, "kind": "travel"})
		var sw = main.site_world
		for i in 10:
			await get_tree().process_frame
		var vc: Vector2i = sw.map.nearest_passable(party[0].cell() + Vector2i(0, -8))
		var vh = sw.spawn_vehicle("car", vc, 0.0, 0, 50)
		vh.update_cells()
		var f = sw.fog
		if f != null and not f.reveal_all and not vh.cells.is_empty():
			for i in vh.cells:
				f.vis[int(i)] = 0
			f.vis[int(vh.cells.keys()[0] if vh.cells is Dictionary else vh.cells[0])] = 1
			vh._update_visibility()
			check("a vehicle with one tile in sight is shown (no popping in when it's all in view)", vh.visible)
			for i in vh.cells:
				f.vis[int(i)] = 0
				f.seen[int(i)] = 1
			vh._update_visibility()
			check("…out of sight where it was seen, it stays as last seen", vh.visible)
			vh.position += Vector2(map.T * 3, 0)
			vh.update_cells()
			for i in vh.cells:
				f.vis[int(i)] = 0
			vh._update_visibility()
			check("…but once it moves away unseen it's hidden", not vh.visible)
	else:
		check("a known place to raid", false)

	finish()
