## Passing through one-tile gaps, restricted areas, unreachable items, and
## zone priority.
extends "res://tests/lib/test_case.gd"
const Jobs = preload("res://scripts/game/jobs.gd")
const IG = preload("res://scripts/core/itemgroups.gd")




func ticks(w, secs: float, until: Callable = func(): return false) -> void:
	for i in int(secs * 2):
		for k in 15:
			w._tick(1.0 / 30.0)
		if i % 8 == 0:
			await get_tree().process_frame
		if until.call():
			break


func clear_area(map, o: Vector2i, size: Vector2i) -> void:
	for y in size.y:
		for x in size.x:
			var c := o + Vector2i(x, y)
			map.set_furn(c, "")
			map.set_ter(c, "t_dirt")
			map.items.erase(map.idx(c))


func run(main) -> void:
	var w = main.world
	var map = w.map
	w.horde.next_time = Game.time + 1e9
	for m in w.monsters.duplicate():
		m.hp = 0.0
		m.die()
	w.zones.clear()
	for s in w.survivors:
		s.priorities = {"combat": 0, "build": 0, "craft": 0, "haul": 0}
		s._cancel_job()
		s.thirst = 0.0
	var a = w.survivors[0]
	var b = w.survivors[1]
	# a walled corridor one tile wide, 9 long, out in the open
	var o: Vector2i = Vector2i(w.base_rect.end.x + 6, w.base_center.y - 4)
	clear_area(map, o - Vector2i(1, 2), Vector2i(13, 5))
	for x in range(-1, 12):
		map.set_ter(o + Vector2i(x, -1), "t_wall")
		map.set_ter(o + Vector2i(x, 1), "t_wall")
	map.set_ter(o + Vector2i(-1, 0), "t_wall")
	map.set_ter(o + Vector2i(11, 0), "t_wall")
	a.position = map.center(o)
	b.position = map.center(o + Vector2i(10, 0))
	a.give_order(Jobs.OrderJob.new("goto", o + Vector2i(10, 0), ""))
	b.give_order(Jobs.OrderJob.new("goto", o, ""))
	await ticks(w, 40, func(): return a.cell() == o + Vector2i(10, 0) and b.cell() == o)
	check("two survivors pass each other in a one-tile corridor", a.cell() == o + Vector2i(10, 0) and b.cell() == o, [a.cell() - o, b.cell() - o])
	# restricted tiles: paths go around, and nobody works there
	var open_o: Vector2i = o + Vector2i(0, 6)
	clear_area(map, open_o - Vector2i(2, 4), Vector2i(16, 9))
	for y in range(-3, 4):
		map.set_restricted(open_o + Vector2i(5, y), true)
	var p: Array = map.path(map.astar_s, open_o, open_o + Vector2i(10, 0))
	var through := p.any(func(c): return map.restricted.has(map.idx(c)))
	check("paths go around a restricted strip", not p.is_empty() and not through, p.size())
	for y in range(-4, 5):
		map.set_restricted(open_o + Vector2i(5, y), true)
	# make it a full barrier with walls above and below
	map.set_ter(open_o + Vector2i(5, -5), "t_wall")
	map.set_ter(open_o + Vector2i(5, 5), "t_wall")
	for y in range(-12, -5):
		map.set_ter(open_o + Vector2i(5, y), "t_wall")
	for y in range(6, 12):
		map.set_ter(open_o + Vector2i(5, y), "t_wall")
	var p2: Array = map.path(map.astar_s, open_o, open_o + Vector2i(10, 0))
	print("  barrier path len ", p2.size())
	var inside: Vector2i = open_o + Vector2i(5, 0)
	var p3: Array = map.path(map.astar_s, inside, open_o)
	check("someone standing in a restricted area can still walk out", not p3.is_empty())
	var p4: Array = map.path(map.astar_s, open_o, inside)
	check("an order into a restricted tile still works", not p4.is_empty())
	for y in range(-4, 5):
		map.set_restricted(open_o + Vector2i(5, y), false)
	# an item nobody can reach: walled in
	var box: Vector2i = o + Vector2i(4, 14)
	clear_area(map, box - Vector2i(2, 2), Vector2i(5, 5))
	for d in [Vector2i(-1, -1), Vector2i(0, -1), Vector2i(1, -1), Vector2i(-1, 0), Vector2i(1, 0), Vector2i(-1, 1), Vector2i(0, 1), Vector2i(1, 1)]:
		map.set_ter(box + d, "t_wall")
	map.add_item(box, {"id": "rag", "n": 5})
	var zc: Vector2i = map.nearest_passable(w.base_center + Vector2i(-6, 6))
	map.items.erase(map.idx(zc))
	var z: Dictionary = w.new_zone()
	z.cells[map.idx(zc)] = true
	z.filter = "rag"
	for i in map.items:
		if i != map.idx(box) and not z.cells.has(i):
			map.restricted[i] = true
	check("walled-in item is unreachable", not a.can_reach(box))
	a.priorities["haul"] = 1
	a.position = map.center(map.nearest_passable(w.base_center))
	var tries := 0
	var last = null
	for i in 120:
		for k in 15:
			w._tick(1.0 / 30.0)
			if a.job != null and a.job != last:
				last = a.job
				if str(a.job_text).begins_with("Sorting"):
					tries += 1
		if i % 8 == 0:
			await get_tree().process_frame
	check("nobody tries to sort what they can't reach", tries == 0, tries)
	check("the item stays put", map.count_at(box, "rag") == 5)
	# zone priority: rags in a low zone move up to a better one
	map.items.erase(map.idx(box))
	var zl: Vector2i = map.nearest_passable(w.base_center + Vector2i(6, 6))
	map.items.erase(map.idx(zl))
	map.restricted.erase(map.idx(zl))
	var low: Dictionary = w.new_zone()
	low.cells[map.idx(zl)] = true
	low.filter = "rag"
	map.add_item(zl, {"id": "rag", "n": 4})
	map.restricted.erase(map.idx(zc))
	await ticks(w, 90, func(): return map.count_at(zc, "rag") >= 4)
	check("items move to a higher-priority zone", map.count_at(zc, "rag") >= 4 and map.count_at(zl, "rag") == 0, [map.count_at(zc, "rag"), map.count_at(zl, "rag")])
	# and stay there (the lower zone doesn't pull them back)
	await ticks(w, 30)
	check("and stay there", map.count_at(zc, "rag") >= 4, map.count_at(zc, "rag"))
	finish()
