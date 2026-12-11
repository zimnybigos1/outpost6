## Performance: the world tick broken down by system in a few scenarios.
## Headless it times the simulation; with a display it also times drawing.
extends Node
const Locations = preload("res://scripts/game/locations.gd")
const Drive = preload("res://tests/cbn/vehicle_driving_test.gd")

var secs := 20.0
var only := ""


func _bench(w, label: String, s: float, speed: int = 1) -> void:
	load("res://scripts/core/prof.gd").clear()
	load("res://scripts/core/prof.gd").detail = true
	w.prof_on = true
	var steps: int = mini(speed, 4)
	var sdt: float = (1.0 / 60.0) * speed / steps
	var n := int(s * 60.0)
	var t0 := Time.get_ticks_usec()
	var worst := 0
	var _frame_t0 := t0
	var _frames := 0
	for i in n:
		var a := Time.get_ticks_usec()
		for k in steps:
			w._tick(sdt)
		worst = maxi(worst, Time.get_ticks_usec() - a)
		if i % 6 == 0:
			await get_tree().process_frame
			_frames += 1
	var total := Time.get_ticks_usec() - t0
	var prof: Dictionary = w.prof
	var tick_us: float = float(total) / n
	var keys: Array = prof.keys().filter(func(k): return not str(k).ends_with("_max") and not str(k).ends_with("#"))
	keys.sort_custom(func(a, b): return int(prof[a]) > int(prof[b]))
	var parts: PackedStringArray = []
	var sum := 0
	for k in keys:
		sum += int(prof[k])
	for k in keys.slice(0, 30 if label.begins_with("raid") else 14):
		parts.append("%s %.0fus(%d%%)%s" % [k, float(prof[k]) / n, int(100.0 * prof[k] / max(1, sum)),
			(" max%.1fms" % (prof.get(k + "_max", 0) / 1000.0)) if prof.has(k + "_max") else ""])
	print("PERF %-34s %6.2f ms/frame (%dx), worst %.1f ms | mons %d surv %d veh %d" % [label, tick_us / 1000.0, speed, worst / 1000.0,
		w.monsters.filter(func(m): return m.alive).size(), w.survivors.size(), w.vehicles.size()])
	print("     ", ", ".join(parts))
	print("     calls/frame: map chunks %.2f, actors %.1f, paths(mon) %.2f, paths(surv) %.2f, area relabels %d" % [float(prof.get("draw: map chunks#", 0)) / n, float(prof.get("draw: actors#", 0)) / n,
		float(prof.get("path(mon)#", 0)) / n, float(prof.get("path(surv)#", 0)) / n, int(prof.get("map.areas (floor)#", 0)) + int(prof.get("map.areas (all)#", 0))])
	w.prof_on = false


func run(main) -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--secs="):
			secs = float(a.substr(7))
		if a.begins_with("--only="):
			only = a.substr(7)
	var w = main.world
	w.horde.next_time = Game.time + 1e9
	Game.time += 3600.0 * 2
	var t26 = Drive.new()
	if only in ["", "base"]:
		await _bench(w, "base, day, working", secs)
		await _bench(w, "base, day, working (again)", secs)
		await _bench(w, "base, day, working (8x)", secs * 0.5, 8)
	if only in ["", "horde"]:
		var h: Dictionary = Content.balance().horde
		h["budget_base"] = 300.0
		h["max_zombies"] = 80
		w.horde.launch()
		await _bench(w, "base, horde %d" % w.horde.count, secs)
		await _bench(w, "base, horde (4x)", secs * 0.5, 4)
		t26.kill_all(w)
	if only in ["", "vehicles"]:
		var area: Vector2i = t26.clear_area(w, w.base_center + Vector2i(0, 30), 70, 16)
		var cars := []
		for i in 6:
			var vh = w.spawn_vehicle("car", area + Vector2i(-25 + (i % 3) * 9, -4 + (i / 3) * 8), 0.0, 0, 80)
			cars.append(vh)
		var d = w.survivors[0]
		d._cancel_job()
		cars[0].board(d, cars[0].free_seat(true), true)
		for i in 60:
			w._tick(0.05)
		for vh in cars:
			vh.throttle = 0.6
		await _bench(w, "base, 6 vehicles (1 driven)", secs * 0.5)
		cars[0].unboard(d)
		for vh in cars:
			w.remove_vehicle(vh)
	if only in ["", "raid"]:
		var key := "4x4_microlab_vent_shaft"
		var loc := {}
		for l in Locations.candidates():
			if l.key == key:
				loc = l.duplicate(true)
		if loc.is_empty():
			loc = Locations.candidates()[0].duplicate(true)
		loc["distance_km"] = 8.0
		var party: Array = w.survivors.slice(0, 3)
		for s in party:
			w.detach_survivor(s)
		var t0 := Time.get_ticks_msec()
		main.start_expedition({"loc": loc, "members": party, "kind": "travel"})
		var sw = main.site_world
		print("PERF raid build: %d ms (%s, map %dx%d, floors %d..%d)" % [Time.get_ticks_msec() - t0, key, sw.map.lw, sw.map.lh, sw.map.zmin, sw.map.zmax])
		Game.set_controlled(null)
		await _bench(sw, "raid %s (%d monsters)" % [key, sw.monsters.size()], secs)
		await _bench(sw, "raid (4x)", secs * 0.5, 4)
	print("PERFBENCH done")
	get_tree().quit()
