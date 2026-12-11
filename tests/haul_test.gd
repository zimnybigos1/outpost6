## Hauling trips carry several stacks.
extends "res://tests/lib/test_case.gd"
const IG = preload("res://scripts/core/itemgroups.gd")




func run(main) -> void:
	var world = main.world
	var map = world.map
	world.horde.next_time = Game.time + 1e9
	for m in world.monsters.duplicate():
		m.hp = 0.0
		m.die()
	var s = world.survivors[0]
	for o in world.survivors:
		o.priorities = {"combat": 0, "build": 0, "craft": 0, "haul": 0}
		o._cancel_job()
		o.schedule = []
		for h in 24:
			o.schedule.append("W")
	world.zones.clear()
	world.blueprints.clear()
	# a zone for everything, and six small stacks lying around
	var zc: Vector2i = map.nearest_passable(world.base_center + Vector2i(-3, 3))
	var z: Dictionary = world.new_zone()
	z.name = "All"
	for dx in 3:
		z.cells[map.idx(zc + Vector2i(dx, 0))] = true
	var o: Vector2i = map.nearest_passable(world.base_center + Vector2i(6, 8))
	var ids := ["rag", "string_36", "scrap", "nail", "rock", "stick"]
	var placed := {}
	var mine := {}
	for i in ids.size():
		var c: Vector2i = map.nearest_passable(o + Vector2i(i % 3, i / 3))
		mine[map.idx(c)] = true
		map.items.erase(map.idx(c))
		var it: Dictionary = IG.make(ids[i], 3 if ids[i] != "nail" else 1)
		map.add_item(c, it)
		placed[ids[i]] = int(placed.get(ids[i], 0)) + int(it.n)
	# everything else already counts as sorted
	for i in map.items:
		if not z.cells.has(i) and not mine.has(i):
			map.restricted[i] = true
	var before := {}
	for id in ids:
		before[id] = 0
		for zi in z.cells:
			before[id] += map.count_at(map.cell_of_idx(zi), id)
	s.position = map.center(o + Vector2i(0, 2))
	s.priorities["haul"] = 1
	var trips := 0
	var last_job = null
	for i in 300:
		for k in 30:
			world._tick(1.0 / 30.0)
			if s.job != null and s.job != last_job and s.job.kind == "haul":
				last_job = s.job
				trips += 1
				if trips == 1:
					print("  first trip: ", s.job.label, " pickups ", s.job.get("pickups").size() if s.job.get("pickups") != null else "?")
		await get_tree().process_frame
		var done := true
		for id in ids:
			var inz := 0
			for zi in z.cells:
				inz += map.count_at(map.cell_of_idx(zi), id)
			if inz - before[id] < placed[id]:
				done = false
		if done:
			break
	var moved := {}
	for id in ids:
		var inz := 0
		for zi in z.cells:
			inz += map.count_at(map.cell_of_idx(zi), id)
		moved[id] = inz - before[id]
	check("all six stacks reached the zone", moved.keys().all(func(id): return moved[id] >= placed[id]), [moved, placed])
	check("in fewer trips than stacks (%d trips)" % trips, trips >= 1 and trips < ids.size(), trips)
	check("nothing left in hands", s.carrying.is_empty(), s.carrying)
	map.restricted.clear()
	# blueprint: several materials in one trip
	world.zones.clear()
	s.priorities["haul"] = 0
	s._cancel_job()
	var bc: Vector2i = map.nearest_passable(world.base_center + Vector2i(8, 12))
	var grp := ""
	for e in load("res://scripts/game/construction.gd").menu_entries():
		if e.group == "build_wood_wall" or e.group.contains("wood_wall"):
			grp = e.group
			break
	check("found a wooden wall blueprint", grp != "" and world.place_blueprint(bc, grp), grp)
	if world.blueprints.size() > 0:
		var bp = world.blueprints[0]
		var needs: Array = bp.needs(map)
		print("  wall needs: ", needs)
		for nd in needs:
			for alt in bp.req.components[nd[0]]:
				var sc: Vector2i = map.nearest_passable(bc + Vector2i(3, 2))
				map.add_item(sc, IG.make(str(alt[0]), int(alt[1])))
		s.position = map.center(bc + Vector2i(3, 3))
		s.priorities["haul"] = 1
		var first_pickups := -1
		for i in 200:
			for k in 30:
				world._tick(1.0 / 30.0)
				if first_pickups < 0 and s.job != null and s.job.get("pickups") != null and s.job.kind == "haul":
					first_pickups = s.job.pickups.size() + s.job.loads.size()
			await get_tree().process_frame
			if bp.materials_complete():
				break
		check("one haul trip carries several materials (%d)" % first_pickups, first_pickups >= min(2, needs.size()), first_pickups)
		check("blueprint gets all its materials", bp.materials_complete(), [bp.delivered, bp.incoming, s.job_text])
		check("incoming counts settle at zero", bp.incoming.values().all(func(v): return v == 0), bp.incoming)
	finish()
