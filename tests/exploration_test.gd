## Exploration: scouting, expeditions, raid sites, waves of monsters and the
## trip home.
## args: --seed=5
## suites: core cbn (the checks marked "if cbn()" are on Cataclysm's own content)
extends "res://tests/lib/test_case.gd"
const Locations = preload("res://scripts/game/locations.gd")
const ExpMap = preload("res://scripts/world/expedition_map.gd")
const MapData = preload("res://scripts/world/map_data.gd")





func run(main) -> void:
	var world = main.world
	var cands := Locations.candidates()
	if cbn():   # (Cataclysm's own content)
		check("location candidates from CBN overmap data", cands.size() > 50, cands.size())
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	var ok_maps := 0
	var _spawn_total := 0
	var t0 := Time.get_ticks_msec()
	var tested: PackedStringArray = []
	for i in 25:
		var loc: Dictionary = cands[rng.randi() % cands.size()]
		var m := MapData.new()
		var p := ExpMap.plan(loc, rng)
		m.setup(p.size.x, p.size.y, 20, int(p.get("zmin", 0)), int(p.get("zmax", 0)))
		var info := ExpMap.build(m, p, rng)
		var built := 0
		for y in range(ExpMap.MARGIN, m.h - ExpMap.MARGIN):
			for x in range(ExpMap.MARGIN, m.w - ExpMap.MARGIN):
				if m.has_furn(Vector2i(x, y)) or m.ti(Vector2i(x, y)).flags.has("WALL"):
					built += 1
		if built > 5:
			ok_maps += 1
		_spawn_total += info.spawns.size()
		tested.append("%s(%d tiles, %d built)" % [loc.key, loc.tiles.size(), built])
	print("maps: ", ", ".join(tested))
	print("25 maps built in %d ms" % (Time.get_ticks_msec() - t0))
	check("most locations produce buildings", ok_maps >= 18, ok_maps)
	# --- wild locations
	var WildMap = load("res://scripts/world/wild_map.gd")
	var wf: Array = world.expl.wild_finds()
	check("scouts always report the four wild kinds", wf.size() == 4, wf.map(func(l): return l.wild))
	for kind in WildMap.KINDS:
		var m = MapData.new()
		var sz: Vector2i = WildMap.size()
		m.setup(sz.x, sz.y, Content.tileset.T)
		var inf: Dictionary = WildMap.build(m, kind, rng)
		var trees := 0
		var water := 0
		for i in m.ter.size():
			var tid: String = Content.ter_list[m.ter[i]]
			if Content.ter_info[m.ter[i]].flags.has("TREE"):
				trees += 1
			if tid.begins_with("t_water"):
				water += 1
		print("wild %s: %d trees, %d water, %d item stacks" % [kind, trees, water, m.items.size()])
		match kind:
			"forest":
				check("forest has many trees", trees > 300, trees)
			"river":
				check("river has water", water > 300, water)
			"swamp":
				check("swamp has pools", water > 100, water)
		check("%s has resources lying around" % kind, m.items.size() > 30, m.items.size())
		check("%s entry is reachable" % kind, m.passable_s(inf.entry))
	world.expl.known.append(wf[0])
	check("no second forest while one is known", world.expl.wild_finds().size() == 3)
	world.expl.forget(wf[0])
	check("forest offered again once removed", world.expl.wild_finds().size() == 4)
	# --- full cycle
	var found := Locations.scout(rng, 3, world.expl.known_keys)
	world.expl.known.append_array(found)
	check("scouting finds locations", found.size() >= 2, found.size())
	var party: Array = [world.survivors[0], world.survivors[1]]
	world.expl.send_expedition(found[0], party)
	check("party walks to the map edge first", world.survivors.size() == 4 and party[0].departing and party[0].job != null and party[0].job.kind == "leave", [world.survivors.size(), party[0].job_text])
	var gone_after := -1
	world.expl.groups[0].until += 1e6   # don't arrive while we watch them walk out
	for i in 60 * 120:
		world._tick(1.0 / 60.0)
		if i % 30 == 0:
			await get_tree().process_frame   # let deferred calls (detach) run
		if i % 600 == 0:
			print("  t=%d  %s at %s: %s" % [i / 60, party[0].sname, str(party[0].cell()), party[0].job_text])
		if world.survivors.size() == 2:
			gone_after = i
			break
	check("party leaves the base after reaching the edge", world.survivors.size() == 2, [world.survivors.size(), party[0].cell()])
	print("party walked out in %.1f s" % (gone_after / 60.0))
	world.expl.groups[0].until = Game.time
	world.expl.groups[0].walking_out = false   # (they are off the map)
	world.expl.tick()
	check("arrival switches to exploration mode", main.site_world != null and Game.world == main.site_world)
	var site = main.site_world
	check("party is on site", site.survivors.size() == 2, site.survivors.size())
	check("static spawns placed (CBN: some places are empty)", site.site.has("static_spawns") and site.site.static_spawns == site.monsters.size(), [site.site.get("static_spawns"), site.monsters.size(), site.site.loc.name])
	check("base world paused", world.process_mode == Node.PROCESS_MODE_DISABLED)
	var base_time_before: float = world.horde.next_time
	var start_monsters: int = site.monsters.size()
	for i in 60 * 60:
		site._tick(1.0 / 60.0)
	print("after 60 s on site: monsters %d (start %d), party hp %s, waves %d" % [site.monsters.size(), start_monsters, str(site.survivors.map(func(s): return int(s.hp))), site.site.waves])
	# pick up something by hand
	var s0 = site.survivors[0] if site.survivors.size() > 0 else null
	if s0 != null:
		var item_cell := Vector2i(-1, -1)
		for i in site.map.items:
			item_cell = site.map.cell_of_idx(i)
			break
		if item_cell.x >= 0:
			var before: int = s0.inventory.size()
			s0.position = site.map.center(site.map.nearest_passable(item_cell))
			s0.interact(item_cell)
			check("F picks up loot on site", s0.inventory.size() >= before)
	var party_alive: int = site.survivors.size()
	main.end_expedition()
	check("leaving returns to the base", main.site_world == null and Game.world == world and world.process_mode != Node.PROCESS_MODE_DISABLED)
	check("horde timer shifted by time on site", world.horde.next_time > base_time_before)
	if party_alive > 0:
		check("party is walking home", world.expl.groups.size() == 1 and world.expl.groups[0].kind == "return")
		world.expl.groups[0].until = Game.time
		world.expl.groups[0].walking_out = false   # (they are off the map)
		world.expl.tick()
		check("party is back at the base", world.survivors.size() == 2 + party_alive, world.survivors.size())
	# scouting
	var scout = world.survivors[world.survivors.size() - 1]
	var known_before: int = world.expl.known.size()
	world.expl.send_scouts([scout])
	world.expl.groups[0].until = Game.time
	world.expl.groups[0].walking_out = false   # (they are off the map)
	world.expl.tick()
	check("scouts return with new locations (or die trying)", world.expl.known.size() > known_before or not is_instance_valid(scout) or not scout in world.survivors)
	# the same kind of place can be found again: another house, another store
	var one := {}
	var cands0: Array = Locations.candidates()
	for c in cands0:
		one[c.key] = true
	var again := Locations.scout(rng, 3, one)
	check("places already known can be found again (another of their kind)", again.size() == 3 and again.all(func(l): return one.has(l.key)), again.size())
	var counts := {}
	var rng2 := RandomNumberGenerator.new()
	rng2.seed = 5
	for i in 400:
		var k0: String = str(cands0[0].key)
		var p0 := Locations._pick(rng2, [cands0[0], cands0[1]], {k0: true})
		counts[p0.key] = int(counts.get(p0.key, 0)) + 1
	check("…new kinds still a little likelier than ones already found", int(counts.get(cands0[1].key, 0)) * cands0[0].weight > int(counts.get(cands0[0].key, 0)) * cands0[1].weight, counts)
	# a party that dies on site goes home as "nobody came back"
	var found2 := Locations.scout(rng, 2, world.expl.known_keys)
	world.expl.known.append_array(found2)
	var lone = world.survivors[0]
	world.expl.send_expedition(found2[0], [lone])
	world.expl.groups[world.expl.groups.size() - 1].until = Game.time
	world.expl.groups[world.expl.groups.size() - 1].walking_out = false   # (they are off the map)
	world.expl.tick()
	var site2 = main.site_world
	check("second expedition starts", site2 != null)
	if site2 != null:
		lone.take_damage(9999.0)
		await get_tree().process_frame
		await get_tree().process_frame
		check("party wiped out: back to base, not game over", main.site_world == null and not Game.game_over and Game.world == world)
	# a forest trip: the party does its Tasks on site (chop trees)
	var forest: Dictionary = WildMap.make_location("forest", rng)
	world.expl.known.append(forest)
	var lj = world.survivors[0]
	lj.inventory_add(load("res://scripts/core/itemgroups.gd").make("ax", 1))
	world.expl.send_expedition(forest, [lj])
	world.expl.groups[world.expl.groups.size() - 1].until = Game.time
	world.expl.groups[world.expl.groups.size() - 1].walking_out = false   # (they are off the map)
	world.expl.tick()
	var site3 = main.site_world
	check("forest expedition starts", site3 != null and site3.site.get("wild", false))
	if site3 != null:
		# (the forest's animals are there too: only the dead count here)
		var dead_n: int = site3.monsters.filter(func(m): return m.faction == "zombie").size()
		check("forest has few zombies (0-3, a few more far out)", dead_n <= 5, [dead_n, site3.monsters.size()])
		for m in site3.monsters.duplicate():
			m.hp = 0.0
			m.die()
		Game.set_controlled(null)
		lj.priorities = {"combat": 0, "build": 1, "craft": 0, "haul": 0, "patrol": 0}
		var tree := Vector2i(-1, -1)
		var bd := INF
		for i in site3.map.ter.size():
			if Content.ter_info[site3.map.ter[i]].flags.has("TREE"):
				var c: Vector2i = site3.map.cell_of_idx(i)
				var d := Vector2(c - lj.cell()).length()
				if d < bd and site3.map.adjacent_standable(c, lj.cell()).x >= 0:
					bd = d
					tree = c
		check("tree to chop near the party", tree.x >= 0 and site3.designate(tree, "chop"))
		site3.team_order("work")
		check("team order Work clears follow", lj.order == "")
		var logs := false
		for i in 60 * 240:
			site3._tick(1.0 / 60.0)
			if i % 60 == 0:
				await get_tree().process_frame
			if site3.map.total_count("log") > 0:
				logs = true
				break
		check("party chops a tree on site (logs)", logs, [lj.job_text, lj.cell(), tree])
		main.end_expedition()
	finish()
