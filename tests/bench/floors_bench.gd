## Frame time on a big multi-floor raid (run with a display).
extends Node
const Locations = preload("res://scripts/game/locations.gd")


func measure(label: String, secs: float) -> void:
	var frames := 0
	var worst := 0.0
	var t0 := Time.get_ticks_usec()
	var last := t0
	while Time.get_ticks_usec() - t0 < int(secs * 1e6):
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		worst = max(worst, (now - last) / 1000.0)
		last = now
		frames += 1
	var avg: float = (Time.get_ticks_usec() - t0) / 1000.0 / max(1, frames)
	print("PERF %s: %.1f ms/frame avg, worst %.1f ms, %d frames" % [label, avg, worst, frames])


func run(main) -> void:
	var key := "4x4_microlab_vent_shaft"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--loc="):
			key = a.substr(6)
		if a.begins_with("--cap="):
			Content.balance()["exploration"]["max_monsters_cap"] = int(a.substr(6))
			Content.balance()["exploration"]["max_monsters_per_floor"] = 1000
	var w = main.world
	w.horde.next_time = Game.time + 1e9
	await measure("base, ground floor", 3.0)
	var loc := {}
	for l in Locations.candidates():
		if l.key == key:
			loc = l.duplicate(true)
	loc["distance_km"] = 3.0
	var party: Array = [w.survivors[0], w.survivors[1], w.survivors[2]]
	for s in party:
		w.detach_survivor(s)
		s.inventory_add({"id": "flashlight", "n": 1})
	var t0 := Time.get_ticks_msec()
	main.start_expedition({"loc": loc, "members": party, "kind": "travel"})
	var sw = main.site_world
	print("PERF build %s: %d ms, map %dx%d, floors %d..%d, monsters %d" % [key, Time.get_ticks_msec() - t0, sw.map.w, sw.map.h, sw.map.zmin, sw.map.zmax, sw.monsters.size()])
	Game.set_controlled(null)
	Game.paused = false
	Game.set_speed(1)
	sw.prof_on = true
	await measure("raid ground, 1x", 4.0)
	print("PROF ", sw.prof)
	load("res://scripts/core/prof.gd").clear()
	# down to the lowest floor
	var deep := Vector2i(-1, -1)
	for l in sw.map.stair_links():
		if sw.map.level_of(l[1]) == sw.map.zmin:
			deep = l[1]
	if deep.x >= 0:
		for s in sw.survivors:
			s.position = sw.map.center(sw.map.nearest_passable(deep))
		sw.camera.position = sw.survivors[0].position
		await measure("raid lowest floor, 1x", 4.0)
	print("PROF ", sw.prof)
	load("res://scripts/core/prof.gd").clear()
	Game.set_speed(4)
	await measure("raid lowest floor, 4x", 4.0)
	print("PROF ", sw.prof)
	get_tree().quit()
