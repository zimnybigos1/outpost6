## Frame times with drawing (run with a display, e.g. xvfb-run).
extends Node
const Drive = preload("res://tests/cbn/vehicle_driving_test.gd")


func _measure(label: String, secs: float) -> void:
	var frames := 0
	var t0 := Time.get_ticks_usec()
	var last := t0
	var worst := 0
	var proc := 0.0
	var phys := 0.0
	var draws := 0.0
	var objs := 0.0
	while Time.get_ticks_usec() - t0 < int(secs * 1e6):
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		worst = maxi(worst, now - last)
		last = now
		frames += 1
		proc += Performance.get_monitor(Performance.TIME_PROCESS)
		phys += Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)
		draws += Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
		objs += Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)
	var avg: float = (Time.get_ticks_usec() - t0) / 1000.0 / maxi(1, frames)
	var Prof = load("res://scripts/core/prof.gd")
	var r: Dictionary = Prof.recent(frames)
	var ks: Array = r.keys().filter(func(k): return not str(k).ends_with("#"))
	ks.sort_custom(func(a, b): return r[a] > r[b])
	var parts: PackedStringArray = []
	for k in ks.slice(0, 12):
		parts.append("%s %.2fms" % [k, r[k] / 1000.0])
	print("     ", ", ".join(parts), " | map batches/frame ", int(r.get("draw: map batches#", 0)), " actor draws/frame ", int(r.get("draw: actors#", 0)))
	Prof.clear()
	print("DRAW %-30s %6.2f ms/frame, worst %.1f | process %.2f ms, physics %.2f ms, draw calls %d, objects %d, nodes %d" % [label, avg, worst / 1000.0,
		proc / frames * 1000.0, phys / frames * 1000.0, int(draws / frames), int(objs / frames), int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))])


func run(main) -> void:
	var w = main.world
	load("res://scripts/core/prof.gd").on = true
	w.horde.next_time = Game.time + 1e9
	Game.time += 3600.0 * 3
	Game.paused = false
	Game.set_speed(1)
	w.set_zoom(1.0)
	await _measure("base 1x zoom 1", 4.0)
	w.set_zoom(w.min_zoom())
	await _measure("base zoomed out", 4.0)
	w.set_zoom(1.0)
	var h: Dictionary = Content.balance().horde
	h["budget_base"] = 300.0
	h["max_zombies"] = 80
	w.horde.launch()
	for m in w.horde.members:
		m.position = w.map.center(w.map.nearest_passable(w.base_center + Vector2i(randi_range(-14, 14), randi_range(14, 24))))
	await _measure("horde %d near, zoom 1" % w.horde.count, 4.0)
	w.set_zoom(w.min_zoom())
	await _measure("horde, zoomed out", 4.0)
	Game.paused = true
	Game.speed_changed.emit()
	await _measure("horde, paused", 3.0)
	get_tree().quit()
