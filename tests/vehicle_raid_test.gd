## Raids with vehicles: the party drives off the map, gets there faster,
## finds it parked on the road, loads it with loot and drives it home (fuel
## burnt both ways).
extends "res://tests/lib/test_case.gd"
const V = preload("res://scripts/vehicles/vehicles.gd")
const Locations = preload("res://scripts/game/locations.gd")
const VehicleTrips = preload("res://scripts/vehicles/vehicle_trips.gd")




func run(main) -> void:
	var world = main.world
	var map = world.map
	world.horde.next_time = Game.time + 1e9
	world.horde.attention = 0.0
	for m in world.monsters.duplicate():
		m.hp = 0.0
		m.die()
	check("the base starts with a cart", world.vehicles.any(func(v): return v.proto == "shopping_cart"))
	# a fuelled car near the base
	var _c: Vector2i = map.nearest_passable(world.base_center + Vector2i(0, 12))
	var car = null
	# outside the base walls (the gate is too narrow for a car), by the road out
	for dy in range(0, 30, 3):
		var tmpl = world.spawn_vehicle("car", map.nearest_passable(world.arrival_cell() + Vector2i(4, -5 - dy)), PI / 2.0, 0, 100)
		var td: Dictionary = tmpl.to_data()
		world.remove_vehicle(tmpl)
		car = world.park_vehicle_near(td, map.nearest_passable(world.arrival_cell() + Vector2i(4, -5 - dy)), PI / 2.0)
		if car != null and car.can_drive_to(world.arrival_cell()):
			break
		if car != null:
			world.remove_vehicle(car)
			car = null
	check("car parked at the base", car != null)
	if car == null:
		print("RESULT r22raid passed=%d failed=%d" % [passed, failed + 1])
		get_tree().quit()
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var found := Locations.scout(rng, 3, world.expl.known_keys)
	world.expl.known.append_array(found)
	var loc: Dictionary = found[0]
	loc.distance_km = 12.0
	var party: Array = [world.survivors[0], world.survivors[1], world.survivors[2]]
	var inf: Dictionary = VehicleTrips.info(car, 12.0, 3)
	print("  trip: ", inf)
	check("car can take 3 people 12 km", inf.ok and inf.mode == "drive", inf.why)
	check("party of 6 is too many for the car's seats", not VehicleTrips.info(car, 12.0, 6).ok)
	var walk_h: float = world.expl.travel_hours(loc)
	var fuel0: float = car.fuel_left("gasoline")
	var uid: int = car.uid
	world.expl.send_expedition(loc, party, {}, car)
	var g: Dictionary = world.expl.groups[0]
	var drive_h: float = (g.until - g.left) / 3600.0
	print("  walk %.1f h, drive %.1f h" % [walk_h, drive_h])
	check("driving is faster than walking", drive_h < walk_h * 0.5, [walk_h, drive_h])
	g.until += 1e6
	var boarded_all := false
	var gone := -1
	for i in 60 * 120:
		world._tick(1.0 / 60.0)
		if i % 30 == 0:
			await get_tree().process_frame
		if car != null and is_instance_valid(car) and car in world.vehicles and car.riders.size() == 3:
			boarded_all = true
		if i % 600 == 0 and is_instance_valid(car) and car in world.vehicles:
			print("  t=%d riders %d v %.1f at %s %s" % [i / 60, car.riders.size(), car.v, str(car.mount_cell(Vector2i.ZERO)), party[0].job_text])
		if not car in world.vehicles:
			gone = i
			break
	check("the party gets in", boarded_all)
	check("they drive off the map", gone >= 0, gone)
	print("  drove out in %.1f s" % (gone / 60.0))
	check("group carries the car", g.get("veh_data", []).size() == 1 and int(g.veh_data[0].uid) == uid)
	check("everyone left with it", party.all(func(s): return not s in world.survivors))
	for i in 5:
		world.expl.tick()
	check("trip clock running", not g.get("walking_out", true))
	g.until = Game.time
	world.expl.tick()
	var site = main.site_world
	check("arrived on site", site != null)
	if site == null:
		finish()
		return
	var road: Rect2i = site.site.get("road", Rect2i())
	check("raid map has a road on the south edge", road.size.x == site.map.lw and site.map.ter_id(Vector2i(road.position.x + 5, road.position.y + 1)).contains("pavement"), [road, site.map.ter_id(Vector2i(road.position.x + 5, road.position.y + 1))])
	var scar = null
	for vh in site.vehicles:
		if vh.uid == uid:
			scar = vh
	check("the car is parked on site", scar != null)
	if scar != null:
		check("burnt fuel getting there", scar.fuel_left("gasoline") < fuel0, [fuel0, scar.fuel_left("gasoline")])
		print("  fuel %.1f -> %.1f L; site vehicles %d" % [fuel0 / 1000.0, scar.fuel_left("gasoline") / 1000.0, site.vehicles.size()])
		check("loot goes in the cargo", scar.cargo_add([{"id": "can_beans", "n": 3}]).is_empty())
		# the loot screen lists the car's cargo, and takes into it
		var sh = main.site_hud
		sh.open_loot()
		await get_tree().process_frame
		var lp = null
		for n in sh.find_children("*", "VBoxContainer", true, false):
			if n.has_method("_veh"):
				lp = n
		check("loot screen open", lp != null)
		if lp != null:
			check("loot screen: the car we came in", lp._veh() == scar)
			var rows: Array = lp._rows()
			check("loot screen lists the car's cargo", rows.any(func(r): return r.who == scar and r.id == "can_beans"))
			var lc: Vector2i = site.map.nearest_passable(site.party_center() if site.has_method("party_center") else site.survivors[0].cell())
			site.map.add_item(lc, {"id": "rock", "n": 5})
			site.fog.reveal_all = true
			var got: int = lp.take("rock", 5, scar)
			check("loot screen: take into the car", got == 5 and scar.cargo_items().any(func(it): return it.id == "rock"), got)
			var s0 = site.survivors[0]
			lp.give(scar, s0, "rock", 2)
			check("loot screen: from the car to someone", s0.inventory.any(func(it): return it.id == "rock"))
			lp.give(s0, scar, "rock", 2)
			site.map.add_item(lc, {"id": "can_beans", "n": 2})
			var before := 0
			for it in scar.cargo_items():
				if it.id == "can_beans":
					before += int(it.n)
			lp.take("can_beans", 2, null)
			var after := 0
			for it in scar.cargo_items():
				if it.id == "can_beans":
					after += int(it.n)
			check("loot screen: a plain Take goes in the car first", after == before + 2, [before, after])
			lp.show_detail = true
			lp._refresh()
			check("per survivor: the car is listed", lp.detail_box.get_children().any(func(h): return h.get_child_count() > 0 and h.get_child(0) is Label and h.get_child(0).text == scar.vname))
			sh.close_popup()
		# (the car you came in goes home by itself once the place is clear)
		for m in site.monsters.duplicate():
			m.hp = 0.0
			m.die()
		check("leave dialog sees the car", scar in site.vehicles_to_take())
	main.end_expedition()
	var rg: Dictionary = world.expl.groups[0] if not world.expl.groups.is_empty() else {}
	check("going home in the car", rg.get("trip", {}).get("mode", "") == "drive", rg.get("trip", {}))
	check("going home is quick", (float(rg.get("until", 0)) - float(rg.get("left", 0))) / 3600.0 < walk_h * 0.5)
	# a parking zone at home, by the road in
	var pz: Vector2i = world.arrival_cell() + Vector2i(16, -10)
	for yy in range(-6, 7):
		for xx in range(-7, 8):
			var q: Vector2i = pz + Vector2i(xx, yy)
			if map.in_bounds(q):
				map.set_ter(q, "t_dirt")
				map.set_furn(q, "")
				if absi(yy) <= 5 and absi(xx) <= 6:
					world.parking[map.idx(q)] = true
	rg.until = Game.time
	world.expl.tick()
	var back = null
	for vh in world.vehicles:
		if vh.uid == uid:
			back = vh
	check("the car is back at the base", back != null)
	if back != null:
		check("with the loot in it", back.cargo_items().any(func(it): return it.id == "can_beans"))
		check("driven to the parking zone", back.driver != null and not back.home.is_empty(), [back.driver, back.home])
		var spot0 = back.home.get("spot")
		var pt := 0
		for i in 2400:
			world._tick(0.05)
			pt = i
			if i % 100 == 0:
				print("   park t%d at %s spot %s v %.1f stop '%s' blocked %.1f yield %.1f" % [i, map.cell_at(back.center_point()), spot0, back.v, back.stop_why, float(back.ai.get("blocked_t", 0)), float(back.ai.get("yield_t", 0))])
			if back.home.is_empty():
				break
		print("  parking took %.1f s" % (pt * 0.05))
		var inz := 0
		for i in back.cells:
			if world.parking.has(i):
				inz += 1
		check("parked in the zone, everyone out, cargo unloaded", back.home.is_empty() and inz >= back.cells.size() / 2 and back.riders.is_empty() and back.cargo_items().is_empty(), [inz, back.cells.size(), back.riders.size(), back.cargo_items().size()])
		check("fuel burnt coming back too", back.fuel_left("gasoline") < scar.fuel_left("gasoline") if scar != null and is_instance_valid(scar) else true)
	check("party home", party.all(func(s): return s in world.survivors))
	finish()
