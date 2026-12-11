## Liquids are kept in their containers: fill, pour, empty, carry, sort.
extends "res://tests/lib/test_case.gd"
const IG = preload("res://scripts/core/itemgroups.gd")
const Supplies = preload("res://scripts/game/supplies.gd")
const Jobs = preload("res://scripts/game/jobs.gd")
var spills := 0




func ml(map, c, id := "") -> float:
	return Supplies.pool_liquid(map.items_at(c), id)


## Nothing on the tile is liquid lying loose (outside a container).
func none_loose(map, c) -> bool:
	return map.items_at(c).all(func(it): return not Supplies.is_liquid(it.id) or it.has("liquid"))


func tick(world, s, secs: float) -> void:
	var n := int(secs)
	for i in n:
		for k in 30:
			world._tick(1.0 / 30.0)
		if i % 4 == 0:
			await get_tree().process_frame
		if s.job == null:
			break
	await get_tree().process_frame


func run(main) -> void:
	var world = main.world
	var map = world.map
	world.horde.next_time = Game.time + 1e9
	for m in world.monsters.duplicate():
		m.hp = 0.0
		m.die()
	map.spilled.connect(func(_c, _id, n): spills += n)
	var s = world.survivors[0]
	# (what doesn't fit is dropped: room for the cans)
	s.worn.append(IG.make("duffelbag", 1))
	for o in world.survivors:
		o.priorities = {"combat": 0, "build": 0, "craft": 0, "haul": 0}
		o._cancel_job()
	world.zones.clear()
	var can := "jerrycan"
	var W := Supplies.CLEAN
	# start with an empty pack: no kit canteen in the way
	s.inventory = s.inventory.filter(func(it): return not Supplies.is_liquid(it.id) and Supplies.container_ml(it.id) <= 0.0)
	s.wield = -1
	var cm: float = Supplies.container_ml(can)
	var per: float = Content.item_volume_ml(W, 1)
	print("  jerrycan holds ", cm, " ml; water charge ", per, " ml")
	check("jerrycan is a liquid container", cm > 0.0, cm)
	# two cans, 1.5 cans' worth of water
	var a: Vector2i = map.nearest_passable(world.base_center + Vector2i(5, 6))
	map.items.erase(map.idx(a))
	map.add_item(a, {"id": can, "n": 2})
	var nw := int(cm * 1.5 / per)
	map.add_item(a, IG.make(W, 1, nw))
	await get_tree().process_frame
	check("tile holds the water", map.count_at(a, W) == nw, map.count_at(a, W))
	check("the water is in the cans, none of it loose", none_loose(map, a) and Supplies.liquid_count(map.items_at(a), W) == nw, map.items_at(a))
	# taking one can takes the water it holds
	var got: Array = map.take(a, can, 1)
	var got_w := 0
	for it in got:
		got_w += Supplies.units(it, W)
	await get_tree().process_frame
	check("taking a can brings its water along", got_w > 0 and got_w <= int(cm / per), got_w)
	check("what stays fits in the other can", ml(map, a) <= cm + 1.0, ml(map, a))
	check("nothing spilled taking a can", spills == 0, spills)
	# into a pack, then drop just the can
	s._cancel_job()
	s.position = map.center(map.nearest_passable(a + Vector2i(0, 3)))
	for it in got:
		s.inventory_add(it)
	var inv_can: Dictionary = {}
	for it in s.inventory:
		if it.id == can:
			inv_can = it
	s.drop_item(inv_can)
	await get_tree().process_frame
	await get_tree().process_frame
	check("dropping a can drops its water too", Supplies.pool_count(s.inventory, W) == 0, Supplies.pool_count(s.inventory, W))
	check("nothing spilled dropping a can", spills == 0, spills)
	# taking water from the pack takes cans along
	var b: Vector2i = s.cell()
	for it in map.take(b, can, 1):
		s.inventory_add(it)
	var out: Array = s.pack_remove(W, Supplies.pool_count(s.inventory, W))
	var out_can := 0
	for it in out:
		if it.id == can:
			out_can += it.n
	check("water out of a pack takes its can", out_can == 1, out)
	for it in out:
		s.inventory_add(it)
	# empty a can on the ground
	var full: int = map.count_at(a, W)
	s.give_order(Jobs.OrderJob.new("empty", a, can))
	await tick(world, s, 20)
	check("emptying the can pours the water out", map.count_at(a, W) < full and ml(map, a) < 1.0, [full, map.count_at(a, W)])
	check("the can is still there", map.count_at(a, can) == 1, map.count_at(a, can))
	# fill carried containers from a water source
	var pump: Vector2i = map.nearest_passable(world.base_center + Vector2i(-6, 6)) + Vector2i(1, 0)
	map.set_ter(pump, "t_water_pump")
	check("pump is a water source", Supplies.source_liquid(map, pump) == Supplies.DIRTY, Supplies.source_liquid(map, pump))
	Supplies.pour_out_pack(s, 1e9)
	var room0: float = Supplies.pack_room_ml(s)
	s.give_order(Jobs.PourJob.new(pump, null, Supplies.DIRTY))
	await tick(world, s, 40)
	check("fills carried containers at the pump", Supplies.pool_count(s.inventory, Supplies.DIRTY) > 0 and Supplies.pack_room_ml(s) < per, [room0, Supplies.pool_count(s.inventory, Supplies.DIRTY), s.job_text])
	# pour it into the empty can on the ground
	var carried: int = Supplies.pool_count(s.inventory, Supplies.DIRTY)
	s.give_order(Jobs.PourJob.new(null, a, Supplies.DIRTY))
	await tick(world, s, 40)
	check("pours carried water into the can", map.count_at(a, Supplies.DIRTY) > 0 and Supplies.pool_count(s.inventory, Supplies.DIRTY) < carried, [map.count_at(a, Supplies.DIRTY), Supplies.pool_count(s.inventory, Supplies.DIRTY)])
	check("the can isn't overfilled", ml(map, a) <= Supplies.capacity_ml(map, a) + 1.0, [ml(map, a), Supplies.capacity_ml(map, a)])
	# move water from one tile to another (storage screen)
	var c2: Vector2i = map.nearest_passable(world.base_center + Vector2i(9, 6))
	map.items.erase(map.idx(c2))
	map.add_item(c2, {"id": can, "n": 1})
	var before: int = map.count_at(a, Supplies.DIRTY)
	var tot0: int = 0
	for i in map.items:
		tot0 += map.count_at(map.cell_of_idx(i), Supplies.DIRTY)
	tot0 += Supplies.pool_count(s.inventory, Supplies.DIRTY)
	s.give_order(Jobs.PourJob.new(null, c2, Supplies.DIRTY, -1, true))
	await tick(world, s, 120)
	check("water carried over to the other can", map.count_at(c2, Supplies.DIRTY) > 0, [before, map.count_at(c2, Supplies.DIRTY)])
	var tot1: int = 0
	for i in map.items:
		tot1 += map.count_at(map.cell_of_idx(i), Supplies.DIRTY)
	tot1 += Supplies.pool_count(s.inventory, Supplies.DIRTY)
	check("no water lost moving it", tot1 == tot0, [tot0, tot1])
	check("nothing spilled at all", spills == 0, spills)
	# sorting: cans and water in different zones don't ping-pong
	for i in map.items:
		map.restricted[i] = true
	var za: Dictionary = world.new_zone()
	var zb: Dictionary = world.new_zone()
	var zca: Vector2i = map.nearest_passable(world.base_center + Vector2i(-4, 9))
	var zcb: Vector2i = map.nearest_passable(world.base_center + Vector2i(4, 9))
	map.items.erase(map.idx(zca))
	map.items.erase(map.idx(zcb))
	za.cells[map.idx(zca)] = true
	zb.cells[map.idx(zcb)] = true
	za.filter = Content.item_name(can)
	zb.filter = Content.item_name(W)
	var sc: Vector2i = map.nearest_passable(world.base_center + Vector2i(0, 12))
	map.items.erase(map.idx(sc))
	map.add_item(sc, {"id": can, "n": 2})
	map.add_item(sc, IG.make(W, 1, int(cm / per)))
	s._cancel_job()
	s.priorities["haul"] = 1
	var trips := 0
	var last = null
	for i in 240:
		for o in world.survivors:
			o.thirst = 0.0   # nobody drinks the test water
		for k in 30:
			world._tick(1.0 / 30.0)
			if s.job != null and s.job != last and s.job.kind == "haul":
				last = s.job
				trips += 1
		if i % 4 == 0:
			await get_tree().process_frame
	await get_tree().process_frame
	print("  sort: cans A=%d B=%d src=%d, water A=%d B=%d src=%d, trips %d" % [map.count_at(zca, can), map.count_at(zcb, can), map.count_at(sc, can), map.count_at(zca, W), map.count_at(zcb, W), map.count_at(sc, W), trips])
	check("the water went to its zone with a can", map.count_at(zcb, W) == int(cm / per) and map.count_at(zcb, can) >= 1)
	check("the empty can went to the can zone", map.count_at(zca, can) == 1 and map.count_at(zca, W) == 0)
	check("hauling settles (no back and forth)", trips <= 4, trips)
	check("nothing spilled sorting", spills == 0, spills)
	finish()
