## Thousands of random liquid moves between tiles, packs and a vehicle's
## cargo (pouring, filling, carrying containers, drinking, stowing). After
## each: no liquid lies loose outside a tank, no container holds more than
## it can, no stack is empty, and nothing appears or vanishes that wasn't
## used up or (with no container anywhere) spilt.
extends "res://tests/lib/test_case.gd"
const Supplies = preload("res://scripts/game/supplies.gd")
const LIQ := ["water_clean", "water", "gasoline"]
const CONT := ["bottle_plastic", "jug_plastic", "jerrycan", "bottle_glass", "canteen"]
var used := {}
var spilt := {}
var added := {}


func total(w, vh, tiles: Array, people: Array, lid: String) -> int:
	var n := 0
	for c in tiles:
		n += Supplies.liquid_count(w.map.items_at(c), lid)
	for s in people:
		n += Supplies.liquid_count(s.inventory + s.carrying, lid)
	for it in vh.cargo_items():
		n += Supplies.units(it, lid)
	return n


func bad(w, vh, tiles: Array, people: Array) -> String:
	var arrs: Array = []
	for c in tiles:
		if Supplies.tank_ml(w.map, c) <= 0.0:
			arrs.append(["tile %s" % c, w.map.items_at(c)])
	for s in people:
		arrs.append([s.sname, s.inventory])
	for p in vh.parts:
		arrs.append(["cargo", p.get("items", [])])
	for a in arrs:
		for it in a[1]:
			if int(it.get("n", 0)) <= 0:
				return "%s: an empty stack %s" % [a[0], it]
			if Supplies.is_liquid(it.id) and not it.has("liquid"):
				return "%s: loose liquid %s" % [a[0], it]
			var l := Supplies.contents(it)
			if it.has("liquid") and l.is_empty():
				return "%s: a container with an empty 'liquid' %s" % [a[0], it]
			if not l.is_empty() and int(l.n) > Supplies.per_container(it.id, str(l.id)):
				return "%s: overfilled %s" % [a[0], it]
	return ""


func run(main) -> void:
	var w = main.world
	var map = w.map
	w.horde.next_time = Game.time + 1e9
	map.spilled.connect(func(_c, id, n): spilt[id] = int(spilt.get(id, 0)) + n)
	var conts: Array = CONT.filter(func(c): return Content.items.has(c) and Supplies.container_ml(c) > 0.0)
	check("containers to test with", conts.size() >= 3, conts)
	var people: Array = w.survivors.slice(0, 3)
	for s in people:
		s.priorities = {"combat": 0, "build": 0, "craft": 0, "haul": 0}
		s._cancel_job()
		s.inventory = s.inventory.filter(func(it): return Supplies.container_ml(it.id) <= 0.0 and not Supplies.is_liquid(it.id))
		s.wield = -1
	var vh = w.spawn_vehicle("car", map.nearest_passable(w.base_center + Vector2i(0, 16)), 0.0, 0, 50)
	for p in vh.parts:
		p.items = []
	var tiles: Array = []
	for k in 8:
		var c: Vector2i = map.nearest_passable(w.base_center + Vector2i(-10 + k * 3, -12))
		map.items.erase(map.idx(c))
		tiles.append(c)
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	for c in tiles:
		map.add_item(c, {"id": conts[rng.randi() % conts.size()], "n": rng.randi_range(1, 4)})
	for s in people:
		s.inventory_add({"id": conts[rng.randi() % conts.size()], "n": 2})
	await get_tree().process_frame
	Game.paused = true   # (nobody drinks or hauls between the moves)
	for lid in LIQ:
		var n0: int = map.total_count(lid)
		for s in w.survivors:
			n0 += Supplies.liquid_count(s.inventory + s.carrying, lid)
		for it in vh.cargo_items():
			n0 += Supplies.units(it, lid)
		_start[lid] = n0
	var problem := ""
	var steps := 3000
	var move_spills := {}   # spills from a move (not from pouring in more than fits)
	for step in steps:
		var sp0 := 0
		for k0 in spilt:
			sp0 += int(spilt[k0])
		var lid: String = LIQ[rng.randi() % LIQ.size()]
		var c: Vector2i = tiles[rng.randi() % tiles.size()]
		var s = people[rng.randi() % people.size()]
		var op := rng.randi() % 12
		match op:
			0:  # liquid poured onto a tile (fills containers there or nearby)
				var n := rng.randi_range(1, 12)
				added[lid] = int(added.get(lid, 0)) + n
				map.add_item(c, {"id": lid, "n": n})
			1:  # used up from a tile
				for it in map.take(c, lid, rng.randi_range(1, 6), false):
					used[lid] = int(used.get(lid, 0)) + int(it.n)
			2:  # carried off: the containers, to another tile
				var got: Array = map.take(c, lid, rng.randi_range(1, 8))
				map.add_items(tiles[rng.randi() % tiles.size()], got)
			3:  # picked up into a pack
				for it in map.take(c, lid, rng.randi_range(1, 8)):
					s.inventory_add(it)
			4:  # into the pack's containers from a tile
				var k: int = mini(Supplies.room_charges(s.inventory, lid), rng.randi_range(1, 6))
				for it in map.take(c, lid, k, false):
					s.inventory_add(it)
			5:  # a drink from the pack
				if s.has_item(lid):
					s.inventory_take(lid, 1)
					used[lid] = int(used.get(lid, 0)) + 1
			6:  # out of the pack in its containers, down on a tile
				map.add_items(c, s.pack_remove(lid, rng.randi_range(1, 6)))
			7:  # poured from the pack onto a tile
				var k2: int = mini(Supplies.liquid_count(s.inventory, lid), rng.randi_range(1, 6))
				for it in s.remove_items(lid, k2):
					map.add_item(c, it)
			8:  # an empty container picked up, or put down
				if rng.randf() < 0.5:
					for it in map.take(c, conts[rng.randi() % conts.size()], 1):
						s.inventory_add(it)
				else:
					map.add_items(c, s.remove_items(conts[rng.randi() % conts.size()], 1))
			9:  # stowed in the vehicle, or taken out
				if rng.randf() < 0.5:
					for it in vh.cargo_add(s.pack_remove(lid, rng.randi_range(1, 6))):
						s.inventory_add(it)
				else:
					for it in vh.cargo_remove(lid, rng.randi_range(1, 6)):
						s.inventory_add(it)
			10:  # used up from the cargo
				used[lid] = int(used.get(lid, 0)) + vh.cargo_take(lid, rng.randi_range(1, 4))
			11:  # a whole container (with what's in it) dropped from the pack
				if not s.inventory.is_empty():
					s.drop_item(s.inventory[rng.randi() % s.inventory.size()])
		if map._settle_queued:
			map._settle_spills()   # (now, so a spill is put down to the step that made it)
		var sp1 := 0
		for k1 in spilt:
			sp1 += int(spilt[k1])
		if sp1 > sp0 and not op in [0, 7]:
			move_spills[op] = int(move_spills.get(op, 0)) + sp1 - sp0
		problem = bad(w, vh, tiles, people)
		if problem != "":
			problem = "step %d (op %d, %s): %s" % [step, op, lid, problem]
			break
	await get_tree().process_frame
	await get_tree().process_frame
	check("every liquid stays in a container", problem == "", problem)
	check("moving liquid about never spills any (only pouring in more than fits can)", move_spills.is_empty(), move_spills)
	# where it all went: in the tiles, packs and cargo, or elsewhere on the
	# map (poured into containers nearby), used, or spilt with nowhere to go
	for lid in LIQ:
		var here: int = map.total_count(lid)
		for s in w.survivors:
			here += Supplies.liquid_count(s.inventory + s.carrying, lid)
		for it in vh.cargo_items():
			here += Supplies.units(it, lid)
		var expect: int = int(added.get(lid, 0)) - int(used.get(lid, 0)) - int(spilt.get(lid, 0))
		check("nothing of %s appears or vanishes (added %d, used %d, spilt %d)" % [lid, int(added.get(lid, 0)), int(used.get(lid, 0)), int(spilt.get(lid, 0))], here == expect + _base0(lid), [here, expect + _base0(lid)])
	finish()


var _start := {}


## What the map held of a liquid before the test began (its own stores).
func _base0(lid: String) -> int:
	return int(_start.get(lid, 0))
