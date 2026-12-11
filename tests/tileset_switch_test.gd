## Switching tilesets keeps everything in place (vehicles included, ASCII
## too), painted roofs, roofs hidden when someone is inside, zombies against
## vehicles.
## suites: core cbn (the checks marked "if cbn()" are on Cataclysm's own content)
extends "res://tests/lib/test_case.gd"
const V = preload("res://scripts/vehicles/vehicles.gd")
const Paint = preload("res://scripts/vehicles/paint.gd")
const Drive = preload("res://tests/cbn/vehicle_driving_test.gd")




func sim(w, secs: float) -> void:
	for i in int(secs / 0.05):
		w._tick(0.05)


## Where everything is, in tiles.
func layout(w) -> Dictionary:
	var out := {"veh": {}, "surv": {}, "mon": 0, "T": w.map.T}
	for vh in w.vehicles:
		out.veh[vh.uid] = [w.map.cell_at(vh.position), snappedf(vh.facing, 0.001), vh.parts.size()]
	for s in w.survivors:
		out.surv[s.sname] = w.map.cell_at(s.position)
	out.mon = w.monsters.filter(func(m): return m.alive).size()
	return out


func same(a: Dictionary, b: Dictionary) -> Array:
	var diffs: Array = []
	for k in a.veh:
		if not b.veh.has(k):
			diffs.append(["vehicle gone", k, a.veh[k]])
		elif a.veh[k] != b.veh[k]:
			diffs.append(["vehicle moved", a.veh[k], b.veh[k]])
	for k in a.surv:
		if b.surv.get(k) != a.surv[k]:
			diffs.append(["survivor moved", k, a.surv[k], b.surv.get(k)])
	if a.mon != b.mon:
		diffs.append(["monsters", a.mon, b.mon])
	return diffs


func run(main) -> void:
	var w = main.world
	w.horde.next_time = Game.time + 1e9
	var t26 = Drive.new()
	# a few vehicles about, one painted
	var c0: Vector2i = w.base_center + Vector2i(0, 16)
	var vh = w.spawn_vehicle("car", c0, 0.7, 0, 50)
	Paint.apply(vh, Color.html("#BB1E10"), 999)
	w.spawn_vehicle("pickup" if Content.vehicle_protos.has("pickup") else "car", c0 + Vector2i(8, 3), -PI / 2.0, 0, 50)
	sim(w, 1.0)
	var before: Dictionary = layout(w)
	var painted_uid: int = vh.uid
	check("(there are vehicles to check)", before.veh.size() >= 3, before.veh.size())
	Game.paused = true
	for ts in ["RetroDaysTileset", "None", "MSX++UnDeadPeopleEdition"]:
		before = layout(w)
		main.switch_tileset(ts)
		for i in 4:
			await get_tree().process_frame
		w = main.world
		var now: Dictionary = layout(w)
		var d: Array = same(before, now)
		check("switching to %s (tiles of %d px) keeps every vehicle, survivor and zombie where it was" % [ts, now.T], d.is_empty(), d)
		var painted = null
		for v2 in w.vehicles:
			if v2.uid == painted_uid:
				painted = v2
		check("…and the paint (%s)" % ts, painted != null and Paint.main_color(painted) != null)
	vh = null
	Game.paused = false
	w = main.world
	var map = w.map
	var Zones = load("res://scripts/game/zones.gd")
	var VCare = load("res://scripts/game/vehicle_care.gd")
	var Vehicle = load("res://scripts/vehicles/vehicle.gd")
	var _VSys = load("res://scripts/vehicles/vehicle_systems.gd")

	# ------------------------------------------------------------ saved and loaded
	var pz: Dictionary = Zones.new_zone(w, "parking")
	pz.auto_repair = true
	for x in 4:
		Zones.paint(w, "parking", pz, c0 + Vector2i(x - 10, 6))
	var car = null
	for v2 in w.vehicles:
		if v2.uid == painted_uid:
			car = v2
	car.park_zone = int(pz.id)
	var tz: Dictionary = Zones.new_zone(w, "trap")
	tz["item"] = "beartrap"
	Game.paused = true
	main.switch_tileset(Settings.tileset)
	for i in 4:
		await get_tree().process_frame
	w = main.world
	map = w.map
	Game.paused = false
	var car2 = null
	for v2 in w.vehicles:
		if v2.uid == painted_uid:
			car2 = v2
	check("saved and loaded: parking zones keep their settings and their vehicles", w.parking_zones.size() >= 1 and w.parking_zones.any(func(z): return z.get("auto_repair", false) and z.cells.size() == 4) \
		and car2 != null and car2.park_zone == int(w.parking_zones.filter(func(z): return z.get("auto_repair", false))[0].id))
	check("…trap zones their trap", w.trap_zones.any(func(z): return str(z.get("item", "")) == "beartrap"))
	check("…and paint, part by part", car2 != null and Paint.main_color(car2) != null)

	# ------------------------------------------------------------ roof
	var area: Vector2i = t26.clear_area(w, w.base_center + Vector2i(0, 26), 60, 14)
	var rc = t26.ready_car(w, "car", area + Vector2i(-10, 0), 0.0, null)
	sim(w, 1.2)
	var roofed_before: bool = rc.roofed_view
	var who = w.survivors[0]
	who._cancel_job()
	rc.board(who, rc.free_seat(true), true)
	check("getting in: the roof comes off at once (not a second later)", roofed_before and not rc.roofed_view)
	rc.unboard(who)
	who.position = map.center(area + Vector2i(10, 6))
	sim(w, 0.1)
	check("…and goes back on once they're out", rc.roofed_view)

	# ------------------------------------------------------------ zombies against a vehicle
	t26.kill_all(w)
	var drv = w.survivors[1]
	drv._cancel_job()
	var truck = t26.ready_car(w, "car", area + Vector2i(-20, 8), 0.0, drv)
	var zc: Vector2i = truck.mount_cell(Vector2i(int(truck.stats().xmax), 0)) + Vector2i(4, 0)
	var z = w.spawn_monster("mon_zombie", zc, true)
	z.position = map.center(zc)
	var max_jump := 0.0
	var prev: Vector2 = z.position
	var hit := false
	for i in 80:
		truck.throttle = 1.0
		truck.tick(0.05)
		z.tick(0.05)
		if z.knock != Vector2.ZERO:
			hit = true
		var jmp: float = z.position.distance_to(prev)
		max_jump = maxf(max_jump, jmp)
		prev = z.position
	check("a zombie hit by a car is thrown smoothly (never more than half a tile a tick)", hit and max_jump <= map.T * 0.5 + 0.01, [hit, max_jump / map.T])
	truck.unboard(drv)
	t26.kill_all(w)

	# ------------------------------------------------------------ ASCII vehicles
	check("ASCII vehicles: CBN's letters turned to the heading and drawn as lines", Vehicle.ascii_symbol("h", 0, 0) == "│" and Vehicle.ascii_symbol("j", 0, 0) == "─" and Vehicle.ascii_symbol("j", 2, 4) == "─" and Vehicle.ascii_symbol("y", 0, 0) == "┐",
		[Vehicle.ascii_symbol("h", 0, 0), Vehicle.ascii_symbol("j", 0, 0), Vehicle.ascii_symbol("y", 0, 0)])

	# ------------------------------------------------------------ taking a car apart
	var trunk_i := -1
	for i in rc.parts.size():
		if V.cargo_l(rc.parts[i].id) > 0.0:
			trunk_i = i
	if trunk_i >= 0:
		rc.parts[trunk_i].items.append({"id": "rock", "n": 3})
	check("a part with things in it can come off (they come out with it, as in CBN)", trunk_i >= 0 and rc.can_remove(trunk_i) in ["", "take everything else off this mount first"] and rc.can_remove(trunk_i) != "empty it first", rc.can_remove(trunk_i) if trunk_i >= 0 else "")
	var mech = w.survivors[2]
	mech.skills["mechanics"] = 0
	var _xp0: float = float(mech.xp.get("mechanics", 0.0))
	VCare.queue_deconstruct(w, rc)
	var seat_t = null
	for t in rc.tasks:
		if t.what == "remove" and str(t.pid).contains("seat") and not str(t.pid).contains("belt"):
			seat_t = t
	if cbn():   # (Cataclysm's own content)
		check("a job nobody can do says why (needs Mechanics 2), not just \"waiting for a mechanic\"", seat_t != null and seat_t.status(map).begins_with("needs Mechanics"), seat_t.status(map) if seat_t != null else "")
	for i in 600:
		w._tick(0.05)
	var learned := false
	for sv in w.survivors:
		if float(sv.xp.get("mechanics", 0.0)) > 0.0 or sv.skill("mechanics") > 0:
			learned = true
	check("…taking off what needs no skill teaches Mechanics", learned)

	finish()
