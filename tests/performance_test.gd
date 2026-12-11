## Performance safeguards (caches, throttles, budgets) and the in-game
## profiler.
extends "res://tests/lib/test_case.gd"
const Prof = preload("res://scripts/core/prof.gd")
const Gunmods = preload("res://scripts/game/gunmods.gd")
const Drive = preload("res://tests/cbn/vehicle_driving_test.gd")




func run(main) -> void:
	var w = main.world
	var map = w.map
	var hud = main.hud
	w.horde.next_time = Game.time + 1e9
	var t26 = Drive.new()

	# ------------------------------------------------------------ the profiler's store
	Prof.on = false
	Prof.clear()
	var t0 := Prof.t()
	Prof.add("x", t0)
	check("timing costs nothing while it's off (nothing kept)", t0 == 0 and Prof.table().is_empty())
	Prof.on = true
	t0 = Prof.t()
	OS.delay_usec(200)
	Prof.add("x", t0)
	Prof.end_frame(16000, 4000)
	check("…and keeps time, calls and the slowest while on", int(Prof.table().get("x", 0)) >= 150 and int(Prof.table().get("x#", 0)) == 1 and int(Prof.table().get("x_max", 0)) >= 150 and Prof.frames.size() == 1, Prof.table())
	check("…per frame too (for the graph and averages)", Prof.recent(10).has("x") and Prof.worst(10).has("x"))
	check("the world's old timing table is the same store (tests and benches read it)", str(w.prof) == str(Prof.table()) and w.prof_on == true)
	check("sub-sections know their parent", Prof.parent_of("s.findjob") == "survivors" and Prof.parent_of("m.move") == "monsters" and Prof.parent_of("v.engine") == "vehicles" and Prof.parent_of("lighting") == "")
	check("…and their group", Prof.category("draw: actors") == "Drawing" and Prof.category("ui: hud (frame)") == "Interface" and Prof.category("monsters") == "AI" and Prof.category("lighting") == "Simulation")
	Prof.clear()
	Prof.detail = true
	for i in 30:
		w._tick(0.05)
		Prof.end_frame(16000, 2000)
	var keys: Array = Prof.table().keys()
	check("the tick is broken down (lighting, survivors, needs, jobs, weather, zones…)", ["lighting", "survivors", "vehicles", "monsters", "weather", "zones"].all(func(k): return keys.has(k)), keys)
	check("…a report for the log", Prof.report(30).contains("survivors") and Prof.report(30).contains("ms/frame"))
	Prof.on = false

	# ------------------------------------------------------------ the profiler window
	Settings.debug_mode = true
	hud.set_debug_mode(true)
	hud.toggle_profiler()
	check("debug mode: F3 / the FPS line opens the profiler", hud.profiler != null and is_instance_valid(hud.profiler) and Prof.on)
	for i in 20:
		w._tick(0.05)
		await get_tree().process_frame
	hud.profiler._refresh()
	check("…with a summary and rows of sections", hud.profiler._summary.text.contains("Frame") and hud.profiler._rows.get_child_count() > 3, hud.profiler._rows.get_child_count())
	hud.profiler._filter.select(3)
	hud.profiler._refresh()
	var shown: Array = hud.profiler._rows.get_children().filter(func(r): return r.visible).map(func(r): return str(r.get_child(0).text).strip_edges().trim_prefix("↳").strip_edges())
	check("…which can be filtered (Drawing)", shown.all(func(t): return t.begins_with("draw:") or t.begins_with("(nothing")), shown)
	var t1 := Time.get_ticks_usec()
	for i in 5:
		hud.profiler._refresh()
	check("…and refreshing it is cheap (it was 120 ms: rows are kept, not rebuilt)", (Time.get_ticks_usec() - t1) / 5000.0 < 30.0, (Time.get_ticks_usec() - t1) / 5000.0)
	Prof.detail = false
	var calls_before: int = 0
	Prof.clear()
	w._tick(0.05)
	Prof.end_frame(16000, 2000)
	for k in Prof.frames[-1].parts:
		if str(k).ends_with("#"):
			calls_before += int(Prof.frames[-1].parts[k])
	check("without Detailed, only a handful of timings a tick (they don't skew the results)", calls_before < 40, calls_before)
	var dm = load("res://scripts/ui/debug_menu.gd")
	check("…and is in the debug menu", FileAccess.get_file_as_string(dm.resource_path).contains("toggle_profiler"))
	hud.toggle_profiler()
	await get_tree().process_frame
	check("closing it turns the timing off", hud.profiler == null and not Prof.on)
	hud.toggle_profiler()
	hud.set_debug_mode(false)
	check("…as does leaving debug mode", hud.profiler == null and not Prof.on)

	# ------------------------------------------------------------ map drawing
	var ts = Content.tileset
	var out: Array = []
	var spr := -1
	for rid in ts.tiles:
		var d: Dictionary = ts.tiles[rid]
		if d.rotates and not d.multitile and d.fg.size() == 1 and d.fg[0].s.size() == 1:
			var sp = ts._sprite(d.fg[0].s[0])
			if sp != null and sp[1].size.x == ts.tile_w and sp[1].size.y == ts.tile_h and sp[2] == Vector2.ZERO:
				spr = d.fg[0].s[0]
				break
	if spr >= 0:
		for q in 4:
			ts._op([spr], Vector2(64, 64), q, true, out)
		var T: float = ts.T
		check("map: quarter turns drawn as flips and transposes (no transform: they batch)", out.size() == 4 and out.all(func(op): return float(op[5]) == 0.0 and op[4]) and not out[0][3] and out[1][3] and not out[2][3] and out[3][3]
			and out[1][1].size == Vector2(T, -T) and out[2][1].size == Vector2(-T, -T) and out[3][1].size == Vector2(-T, T), out.map(func(o): return [o[1], o[3]]))
	var r = w.renderer
	var ck: Vector2i = w.base_center / r.CHUNK
	var ch = r.chunks[ck]
	ch.queue_redraw()
	await get_tree().process_frame
	await get_tree().process_frame
	var cache: Dictionary = r._tc.get(ck, {})
	check("map: each tile's draws are kept, and the block's grouped by sheet", cache.size() > 200 and cache.has(-1), cache.size())
	var cc: Vector2i = w.base_center + Vector2i(1, 1)
	var was: String = map.ter_id(cc)
	map.set_ter(cc, "t_dirt" if was != "t_dirt" else "t_grass")
	check("…a tile that changes is drawn again (and the walls round it)", not cache.has(map.idx(cc)) and not cache.has(map.idx(cc + Vector2i(1, 0))) and not cache.has(-1))
	map.set_ter(cc, was)
	var src: String = FileAccess.get_file_as_string("res://scripts/world/map_renderer.gd")
	check("…and things that change without telling (items rotting away) are noticed when it's drawn", src.contains("e[2] != ik"))

	# ------------------------------------------------------------ actors
	var z = w.spawn_monster("mon_zombie", w.base_center + Vector2i(10, 10), false)
	z.anim_tick(0.016)
	var k1 = z._vis_last
	z.position += Vector2(3, 0)
	z.anim_tick(0.016)
	check("a monster standing still isn't drawn again every frame (moving it is just its position)", k1 != null and z._vis_last == k1)
	z.hurt_t = 0.3
	z.anim_tick(0.016)
	check("…but is when it looks different (hurt)", z._vis_last != k1)
	check("people are drawn every frame (they carry, aim, get selected)", w.survivors[0]._vis_key() == null)
	z.hp = 0.0
	z.die()

	# ------------------------------------------------------------ caches agree with the real thing
	var gun: Dictionary = {}
	for s in w.survivors:
		var wi: Dictionary = s.wielded()
		if not wi.is_empty() and Gunmods.is_gun(wi):
			gun = wi
	if gun.is_empty():
		gun = {"id": "m4a1", "n": 1, "loaded": 0, "ammo": ""}
	check("guns: modes kept by gun and mods match working them out", str(Gunmods.modes(gun)) == str(Gunmods._modes(gun)) and str(Gunmods.stats(gun)) == str(Gunmods._stats(gun)))
	var g2: Dictionary = gun.duplicate(true)
	g2["mods"] = (g2.get("mods", []) as Array) + ["suppressor"]
	check("…and fitting a mod gives its own", str(Gunmods.stats(g2)) == str(Gunmods._stats(g2)))
	var Farming = load("res://scripts/game/farming.gd")
	var brute := 0
	for i in map.ter.size():
		if Farming._harvested_at(map, i) != "":
			brute += 1
	var fast := 0
	for ti in Farming._harvested_kinds(true):
		fast += map.ter.count(ti)
	for fi in Farming._harvested_kinds(false):
		fast += map.furn.count(fi)
	check("regrowth: the quick search finds every harvested plant the slow one did", fast >= brute, [fast, brute])
	var area: Vector2i = t26.clear_area(w, w.base_center + Vector2i(0, 30), 50, 12)
	var car = t26.ready_car(w, "car", area, 0.0, w.survivors[0])
	car._tm = {}
	var g_cached: Dictionary = car._grip()
	car._cache.erase("grip_k")
	car._tm = {}
	check("vehicles: grip kept while the ground's the same", str(g_cached) == str(car._grip()))
	check("…top speed for this power", is_equal_approx(car.top_speed(), car._top_speed_for(car.usable_power(), car.stats())) or car.top_speed() == 0.0)
	car.unboard(w.survivors[0])
	w.remove_vehicle(car)

	# ------------------------------------------------------------ the world
	var s0 = w.survivors[0]
	var m1 = w.spawn_monster("mon_zombie", s0.cell() + Vector2i(3, 0), false)
	var m2 = w.spawn_monster("mon_zombie", s0.cell() + Vector2i(6, 0), false)
	m1.position = map.center(s0.cell() + Vector2i(3, 0))
	m2.position = map.center(s0.cell() + Vector2i(6, 0))
	var _fog_was = w.fog
	check("the nearest monster is still found (cheap distance test first)", w.nearest_monster(s0.position, 10 * map.T, s0.cell()) == m1)
	var Supplies = load("res://scripts/game/supplies.gd")
	var fc: Vector2i = map.nearest_passable(w.base_center + Vector2i(-4, 8))
	map.add_item(fc, {"id": "apple", "n": 1})
	map.add_item(fc, {"id": "rock", "n": 1})
	var apple = null
	for it in map.items_at(fc):
		if it.id == "apple":
			apple = it
	var age0: float = float(apple.get("age", 0.0)) if apple != null else 0.0
	w.env.temperature = 20.0
	Supplies.age_all(w, 2.0)
	check("food still ages (piles with nothing perishable are skipped)", apple != null and float(apple.get("age", 0.0)) > age0, apple)
	for m in [m1, m2]:
		m.hp = 0.0
		m.die()
	check("the walkable areas are worked out while loading, not by the first zombie", FileAccess.get_file_as_string("res://scripts/world/world.gd").contains("map.prewarm_paths()") and FileAccess.get_file_as_string("res://scripts/main.gd").contains("world.map.prewarm_paths()"))

	# ------------------------------------------------------------ speed
	Prof.on = true
	Prof.clear()
	var h: Dictionary = Content.balance().horde
	h["budget_base"] = 300.0
	h["max_zombies"] = 60
	w.horde.launch()
	var tt := Time.get_ticks_usec()
	for i in 300:
		w._tick(1.0 / 60.0)
	var per: float = (Time.get_ticks_usec() - tt) / 300.0 / 1000.0
	check("a horde of %d: the simulation well inside a frame (%.2f ms a tick)" % [w.horde.count, per], per < 8.0, per)
	check("…no hitch from the walkable areas being worked out (%.1f ms)" % (Prof.table().get("map.areas (all)_max", 0) / 1000.0), int(Prof.table().get("map.areas (all)#", 0)) == 0, Prof.table().get("map.areas (all)#", 0))
	var hits := 0
	for i in 60 * 6:
		var a := Time.get_ticks_usec()
		w._tick(1.0 / 60.0)
		if Time.get_ticks_usec() - a > 50000:
			hits += 1
	check("…and no ticks over 50 ms", hits == 0, hits)
	Prof.on = false
	t26.kill_all(w)

	finish()
