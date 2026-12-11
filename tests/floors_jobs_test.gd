## Floors in play: building on the roof via stairs, hauling down from the
## roof, following across floors, and saving and loading on another floor.
extends "res://tests/lib/test_case.gd"
const SaveGame = preload("res://scripts/game/save_game.gd")




func ticks(w, secs: float) -> void:
	var t := 0.0
	while t < secs:
		w._tick(0.1)
		t += 0.1


func run(main) -> void:
	var w = main.world
	var map = w.map
	w.horde.next_time = Game.time + 1e9
	for m in w.monsters.duplicate():
		m.hp = 0.0
		m.die()
	for o in w.survivors:
		o.fatigue = 0.0
		o.sleeping = false
	# stairs from an indoor floor to the roof
	var spot := Vector2i(-1, -1)
	for y in range(w.base_rect.position.y, w.base_rect.end.y):
		for x in range(w.base_rect.position.x, w.base_rect.end.x):
			var c := Vector2i(x, y)
			if map.ti(c).roof != "" and map.move_cost(c) > 0 and not map.has_furn(c) and map.move_cost(map.shifted(c, 1)) > 0 \
					and map.region(c) == map.region(w.survivors[0].cell()):
				spot = c
				break
		if spot.x >= 0:
			break
	check("an indoor spot under a roof", spot.x >= 0)
	map.set_ter(spot, "t_wood_stairs_up")
	map.set_ter(map.shifted(spot, 1), "t_wood_stairs_down")
	w.on_tile_rebuilt(spot)
	w.on_tile_rebuilt(map.shifted(spot, 1))
	# something left on the roof: a hauler fetches it down to storage
	var top: Vector2i = map.shifted(spot, 1)
	var drop := Vector2i(-1, -1)
	for d in [Vector2i(2, 0), Vector2i(-2, 0), Vector2i(0, 2), Vector2i(0, -2), Vector2i(1, 1)]:
		if map.move_cost(top + d) > 0 and map.reachable(top, top + d):
			drop = top + d
			break
	check("roof room to drop things on", drop.x >= 0)
	if drop.x >= 0:
		var z: Dictionary = w.new_zone()
		z.name = "Pebbles"
		z.filter = "pebble"
		var zc: Vector2i = map.nearest_passable(w.base_center + Vector2i(3, 3))
		for dx in 3:
			z.cells[map.idx(zc + Vector2i(dx, 0))] = true
		var iid := "pebble"
		map.add_item(drop, {"id": iid, "n": 1})
		print("  spot ", spot, " z", map.level_of(spot), " top ", top, " z", map.level_of(top), " drop ", drop, " z", map.level_of(drop), " links at spot ", map.stair_target(spot), " raw ", map._region_raw(spot), "/", map._region_raw(top), " alias ", map._alias)
		print("  can reach roof: ", w.survivors[0].can_reach(drop), " reachable: ", map.reachable(w.survivors[0].cell(), drop), " rank: ", w.zone_rank_for(iid), " free: ", map.free_at(drop, iid), " region s/d ", map.region(w.survivors[0].cell()), "/", map.region(drop), " items at drop ", map.items_at(drop))
		var b = w.survivors[0]
		for o in w.survivors:
			o.priorities = {"build": 0, "haul": 1 if o == b else 0, "combat": 0, "craft": 0, "patrol": 0}
			o._cancel_job()
		var t := 0.0
		var up_seen := false
		while t < 400.0 and map.count_at(drop, iid) > 0:
			w._tick(0.1)
			if map.level_of(b.cell()) == 1:
				up_seen = true
			t += 0.1
		print("  hauler went up: ", up_seen, ", left on the roof: ", map.count_at(drop, iid), " after ", int(t), " s; job ", b.job_text)
		check("a hauler climbs the stairs and brings it down", up_seen and map.count_at(drop, iid) == 0)
	# following across floors
	var lead = w.survivors[1]
	var fol = w.survivors[2]
	lead.position = map.center(top)
	fol.position = map.center(map.nearest_passable(spot + Vector2i(2, 2)))
	Game.set_controlled(lead)
	fol.order = "follow"
	fol.job = null
	var t2 := 0.0
	while t2 < 40.0 and map.level_of(fol.cell()) != 1:
		w._tick(0.1)
		t2 += 0.1
	check("a follower comes up the stairs after you", map.level_of(fol.cell()) == 1, [fol.cell(), t2, fol.job_text, fol.path.size(), fol.path_goal, lead.cell()])
	Game.set_controlled(null)
	fol.order = ""
	# save and load with someone upstairs and the view up there
	w.set_view_z(1)
	var err: String = SaveGame.save(main, "zjob")
	var where: Vector2i = lead.cell()
	print("  save: ", err)
	main.load_game(SaveGame.file_for("zjob"))
	var w2 = main.world
	var lead2 = null
	for s in w2.survivors:
		if s.sname == lead.sname:
			lead2 = s
	check("after loading: floors, view and who's upstairs", w2.map.has_levels() and w2.view_z == 1 and lead2 != null and lead2.cell() == where, [w2.view_z, lead2.cell() if lead2 else null, where])
	w2._sort_floors()
	check("they sit in their floor's node", lead2 != null and lead2.get_parent() == w2.floor_nodes.get(1))
	finish()
