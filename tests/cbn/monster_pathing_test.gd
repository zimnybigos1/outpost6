## Raid map size caps and monster pathing cost: a broken wall doesn't rescan
## the map, chasers re-plan rarely, unreachable targets aren't searched for,
## bursts of fire don't re-route everyone, and a crowd going between floors
## shares one route.
extends "res://tests/lib/test_case.gd"
const L = preload("res://scripts/game/locations.gd")




func clear_area(w, c: Vector2i, aw: int, ah: int, ter: String = "t_pavement") -> Vector2i:
	var map = w.map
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


func run(main) -> void:
	var w = main.world
	var map = w.map
	w.horde.next_time = Game.time + 1e9
	w.horde.attention = 0.0
	w.env.next_change = Game.time + 1e9
	for m in w.monsters.duplicate():
		m.hp = 0.0
		m.die()
	for s in w.survivors:
		s._cancel_job()
		s.order = ""
		for k in s.priorities:
			s.priorities[k] = 0
		s.position = map.center(map.nearest_passable(w.base_center + Vector2i(0, -30)))

	# ------------------------------------------------------------ the cap
	var cands: Array = L.candidates()
	var keys := cands.map(func(c): return str(c.key))
	var sp: Array = cands.filter(func(c): return str(c.key) == "speedway")
	check("the speedway is still a raid location", not sp.is_empty())
	for k in ["nuclear power plant", "mall", "Central Lab", "mil_base", "lab_mutagen_6_level", "4x4_microlab"]:
		check(("left out: " if k in L.TOO_BIG else "a raid location: ") + k, (k in keys) == (not k in L.TOO_BIG))

	# ------------------------------------------------------------ workbenches
	var area: Vector2i = clear_area(w, w.base_center + Vector2i(0, 40), 30, 12, "t_floor")
	var bc: Vector2i = area + Vector2i(-5, 0)
	map.set_furn(bc, "f_workbench")
	w.on_tile_rebuilt(bc)
	check("a workbench put down is a bench", w.benches.any(func(b): return b.cell == bc))
	var n0: int = w.benches.size()
	var t0 := Time.get_ticks_usec()
	map.set_furn(bc, "")
	w.on_tile_rebuilt(bc)
	var us := Time.get_ticks_usec() - t0
	check("…smashed, it's gone from the list", not w.benches.any(func(b): return b.cell == bc) and w.benches.size() == n0 - 1)
	check("…without a scan of the whole map (%d us)" % us, us < 20000, us)
	if Content.tidx("t_water_pump") >= 0:
		map.set_ter(bc, "t_water_pump")
	w.on_tile_rebuilt(bc)
	check("a water pump built joins the water sources", Content.tidx("t_water_pump") < 0 or bc in w.water_cells)
	map.set_ter(bc, "t_floor")
	w.on_tile_rebuilt(bc)
	check("…and leaves them when it goes", not bc in w.water_cells)

	# ------------------------------------------------------------ blocked tiles
	var room: Vector2i = clear_area(w, w.base_center + Vector2i(32, 40), 21, 9, "t_floor")
	for x in range(-10, 11):
		map.set_ter(room + Vector2i(x, -4), "t_wall")
		map.set_ter(room + Vector2i(x, 4), "t_wall")
	for y in range(-4, 5):
		map.set_ter(room + Vector2i(-10, y), "t_wall")
		map.set_ter(room + Vector2i(10, y), "t_wall")
	# a one-tile-wide doorway between two halves
	for y in range(-3, 4):
		if y != 0:
			map.set_ter(room + Vector2i(0, y), "t_wall")
	var lh: Vector2i = room + Vector2i(-5, 0)
	var rh: Vector2i = room + Vector2i(5, 0)
	check("(two halves joined by a gap)", map.region(lh) == map.region(rh) and map.region(lh) >= 0, [map.region(lh), map.in_bounds(lh)])
	map.set_ter(room + Vector2i(-5, 1), "t_wall")   # rubble in the open: no split
	check("a tile blocked in the open: the floor isn't labelled again", not map._region_dirty and map._dirty_levels.is_empty())
	check("…still one area", map.region(lh) == map.region(rh) and map.region(room + Vector2i(-5, 2)) == map.region(lh))
	map.set_ter(room, "t_wall")   # the gap blocked: split
	check("the gap blocked: two areas", map.region(lh) != map.region(rh), [map.region(lh), map.region(rh), map.prof_lv, map.move_cost(room), map._region[map.idx(room)], map._merge])
	map.set_ter(room, "t_floor")
	check("…cleared: one again", map.region(lh) == map.region(rh))

	# ------------------------------------------------------------ chasing
	var a = w.survivors[0]
	a.position = map.center(area + Vector2i(10, 0))
	var z = w.spawn_monster("mon_zombie", area + Vector2i(-12, 0), false)
	z.target = a
	z._reach_ok = true
	z._path_to(a.cell())
	check("a zombie with a walkable way to someone uses it", not z.using_bash_grid and not z.path.is_empty())
	var g0: Vector2i = z.path_goal
	seed(11)
	var re := 0
	for i in 100:
		if z._need_repath(g0 + Vector2i(1, 0)):
			re += 1
	check("the target a step from where its path goes: it rarely re-plans (%d/100)" % re, re < 20, re)
	check("…a long way off: it does", z._need_repath(g0 + Vector2i(0, -5)) or z._need_repath(g0 + Vector2i(-8, 0)))
	z._reach_ok = false
	z.clear_path()
	z._path_to(a.cell())
	check("known to be out of reach: straight to the bashing grid (no failed walk search)", z.using_bash_grid)
	z.hp = 0.0
	z.die()
	# a burst of fire
	var z2 = w.spawn_monster("mon_zombie", area + Vector2i(-12, 3), false)
	z2.target = null
	w.noise(map.center(area + Vector2i(8, 0)), 40.0)
	var al: Vector2i = z2.alert_cell
	w.noise(map.center(area + Vector2i(9, 1)), 40.0)
	check("heard: it goes to look", al == area + Vector2i(8, 0))
	check("…the next shot from about the same spot doesn't re-route it", z2.alert_cell == al)
	w.noise(map.center(area + Vector2i(-2, 4)), 40.0)
	check("…a shot from somewhere else does", z2.alert_cell == area + Vector2i(-2, 4))
	z2.hp = 0.0
	z2.die()

	# ------------------------------------------------------------ a crowd between floors
	var loc: Dictionary = {}
	for c in cands:
		if str(c.key) == "4x4_microlab":
			loc = c.duplicate(true)
	if loc.is_empty():
		check("microlab to raid", false)
	else:
		loc["distance_km"] = 3.0
		var party: Array = [w.survivors[0], w.survivors[1]]
		for s in party:
			w.detach_survivor(s)
		main.start_expedition({"loc": loc, "members": party, "kind": "travel"})
		var sw = main.site_world
		var sm = sw.map
		# the foot of the shaft, and two spots near it
		var mh := -1
		for i in sm.stairs:
			if sm.ter_id(sm.cell_of_idx(i)) == "t_manhole":
				mh = i
		var foot: Vector2i = sm.cell_of_idx(max(mh, 0))
		for k in 4:
			var nx: Vector2i = sm.stair_target(foot, -1)
			if nx.x < 0:
				break
			foot = nx
		check("the shaft reaches the lab floor", sm.level_of(foot) == sm.zmin, sm.level_of(foot))
		var below: Vector2i = sm.adjacent_standable(foot, foot)
		var below2: Vector2i = sm.adjacent_standable(below, foot)
		var tc: Vector2i = party[0].cell()
		sm.prof_lv = {}
		var p1: Array = sm.path(sm.astar_s, below, tc, false)
		var p2: Array = sm.path(sm.astar_s, below2, tc, false)
		check("a way up to the party from the lab", not p1.is_empty() and p1[p1.size() - 1] == tc, [below, p1.size()])
		check("…a second one from the same area shares the route between floors", int(sm.prof_lv.get("shared", 0)) >= 1 and not p2.is_empty(), sm.prof_lv)
		# break a wall down there: the graph and the areas keep up
		var wall := Vector2i(-1, -1)
		for r in range(1, 12):
			for dy in range(-r, r + 1):
				for dx in range(-r, r + 1):
					var q: Vector2i = foot + Vector2i(dx, dy)
					if wall.x < 0 and sm.in_bounds(q) and sm.level_of(q) == sm.zmin and sm.move_cost(q) == 0 and sm.bash_info(q) != null \
							and sm.move_cost(q + Vector2i(1, 0)) > 0 and sm.move_cost(q - Vector2i(1, 0)) > 0:
						wall = q
		check("(a wall to break near the shaft)", wall.x >= 0)
		if wall.x >= 0:
			var v0: int = sm._graph_ver
			sm.set_ter(wall, "t_floor")
			check("a wall broken down there: no floor relabelled", not sm._region_dirty and sm._dirty_levels.is_empty())
			check("…paths still work", not sm.path(sm.astar_s, wall, tc, false).is_empty(), [sm._graph_ver, v0])
		main.end_expedition()
	finish()
