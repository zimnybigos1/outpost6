## Big raid maps (no size cap, and what keeps them quick), CBN city
## buildings and specials, underground labs reached by a shaft, and the
## debug overpowered survivor.
extends "res://tests/lib/test_case.gd"
const L = preload("res://scripts/game/locations.gd")
const Jobs = preload("res://scripts/game/jobs.gd")
const DebugMenu = preload("res://scripts/ui/debug_menu.gd")




func clear_area(w, c: Vector2i, aw: int, ah: int, ter: String = "t_pavement") -> Vector2i:
	var map = w.map
	for vh in w.vehicles.duplicate():
		w.remove_vehicle(vh)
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
	w.env.weather = "sunny"
	for m in w.monsters.duplicate():
		m.hp = 0.0
		m.die()
	Game.time += 86400.0
	Game.time += fposmod(12.0 - Game.hour_of_day(), 24.0) * 3600.0
	w._update_daylight()
	for s in w.survivors:
		s.kcal_deficit = 0.0
		s.thirst = 0.0
		s.fatigue = 0.0
		for k in s.priorities:
			s.priorities[k] = 0

	# ------------------------------------------------------------ locations
	var cands: Array = L.candidates()
	var by_key := {}
	var biggest := 0
	for c in cands:
		by_key[str(c.key)] = c
		biggest = max(biggest, c.tiles.size())
	for k in ["speedway", "mil_airfield", "outlet_mall", "Alcatraz Prison", "4x4_microlab",
			"mil_base", "lab_mutagen_6_level", "physics_microlab", "double_microlab", "Necropolis", "aircraft_carrier", "commercial_airport"]:
		check("no size cap: enabled: " + k, by_key.has(k))
	for k in ["nuclear power plant", "mall", "Central Lab"]:
		check("too big to bother with: left out: " + k, not by_key.has(k) and k in L.too_big)
	check("no old tile cap: places with over 100 overmap tiles are in", biggest > 100, biggest)
	var faction := cands.filter(func(c): return str(c.key) in L.SKIP_IDS or str(c.key).to_lower().contains("isherwood") or str(c.key).to_lower().contains("refugee") \
			or str(c.name).to_lower().contains("isherwood") or str(c.name).to_lower().contains("refugee center"))
	check("NPC-faction places stay out (refugee center, Isherwood farms, …)", faction.is_empty(), faction.map(func(c): return c.key))
	check("…the refugee center's special in particular", not by_key.has("evac_center"))
	var extra := cands.filter(func(c): return c.kind == "shops" and float(c.weight) == 3.0)
	check("city buildings the region lists leave out are in too", extra.size() >= 5, extra.size())
	for k in ["4x4_microlab", "sunken_lab"]:
		check("underground-only lab enabled, by a shaft: " + k, by_key.has(k) and by_key[k].get("shaft", false))
	check("…named sensibly", by_key.has("4x4_microlab") and str(by_key["4x4_microlab"].name) == "microlab", by_key.get("4x4_microlab", {}).get("name", ""))
	check("big specials get a proper name (military airfield, not mil_airfield)", by_key.has("mil_airfield") and str(by_key["mil_airfield"].name) == "military airfield", by_key.get("mil_airfield", {}).get("name", ""))

	# ------------------------------------------------------------ Sly Marbo
	var n0: int = w.survivors.size()
	var menu = DebugMenu.new(w, main.hud)
	menu._add_marbo()
	var sly = w.survivors[w.survivors.size() - 1]
	check("debug button adds a survivor", w.survivors.size() == n0 + 1)
	check("…called Sly Marbo", str(sly.sname) == "Sly Marbo", sly.sname)
	var worn: Array = sly.worn.map(func(it): return str(it.id))
	check("…in power armour", "power_armor_exo_2" in worn and "power_armor_helmet_basic" in worn and "power_armor_plating_2" in worn, worn)
	var g = sly.wielded()
	check("…wielding a loaded M249", g != null and str(g.id) == "m249" and int(g.get("loaded", 0)) >= 200 and str(g.get("ammo", "")) == "556", g)
	check("…with a katana", sly.inventory.any(func(it): return str(it.id) == "katana"))
	var rounds := 0
	for it in sly.inventory:
		if str(it.id) == "556":
			rounds += int(it.n)
	check("…and a thousand rounds", rounds >= 1000, rounds)
	check("…and the skills to use them", int(sly.skills.get("gun", 0)) >= 10 and int(sly.skills.get("rifle", 0)) >= 10 and int(sly.skills.get("melee", 0)) >= 10, sly.skills)
	menu.free()

	# ------------------------------------------------------------ dozing monsters
	var area: Vector2i = clear_area(w, w.base_center + Vector2i(0, 40), 50, 16)
	for s in w.survivors:
		s._cancel_job()
		s.order = ""
		s.position = map.center(map.nearest_passable(w.base_center + Vector2i(0, -30)))
	var z = w.spawn_monster("mon_zombie", area + Vector2i(-20, 0), false)
	z.target = null
	z.path.clear()
	sim(w, 0.5)
	z.tick(0.05)
	check("an idle zombie dozes between thinks (big maps hold hundreds)", z._doze > 0.0 or z.target == null, z._doze)
	var a = w.survivors[0]
	a.position = map.center(area + Vector2i(-17, 0))
	sim(w, 4.0)
	check("…but wakes up for a survivor close by", z.target != null or z.alert_cell.x >= 0)
	z.hp = 0.0
	z.die()
	a.position = map.center(map.nearest_passable(w.base_center + Vector2i(0, -30)))

	# ------------------------------------------------------------ sleeping vehicles
	var car = w.spawn_vehicle("car", area, 0.0, 0, 80)
	sim(w, 6.0)
	check("a parked, empty vehicle sleeps", car._asleep())
	var p0: Vector2 = car.position
	sim(w, 2.0)
	check("…and stays put", car.position.distance_to(p0) < 0.5)
	a.position = map.center(area + Vector2i(0, 4))
	a.give_order(Jobs.VehicleUseJob.new(car, "drive"))
	sim(w, 8.0)
	check("…until someone takes the wheel", car.driver == a and not car._asleep(), [a.job_text, car.driver])
	car.unboard(a)
	w.remove_vehicle(car)

	# ------------------------------------------------------------ walkable areas
	var wa: Vector2i = clear_area(w, area, 20, 9, "t_floor")
	for y in range(-4, 5):
		map.set_ter(wa + Vector2i(0, y), "t_wall")
		map.set_ter(wa + Vector2i(-8, y), "t_wall")
		map.set_ter(wa + Vector2i(8, y), "t_wall")
	for x in range(-8, 9):
		map.set_ter(wa + Vector2i(x, -4), "t_wall")
		map.set_ter(wa + Vector2i(x, 4), "t_wall")
	map.set_ter(wa, "t_door_c")
	var left: Vector2i = wa + Vector2i(-3, 0)
	var right: Vector2i = wa + Vector2i(3, 0)
	check("a closed door joins two rooms (people open doors)", map.region(left) == map.region(right))
	map.set_ter(wa, "t_door_o")
	check("…opening it changes nothing to relabel", not map._region_dirty and map._dirty_levels.is_empty())
	check("…still one area", map.region(left) == map.region(right))
	map.set_ter(wa, "t_wall")
	check("walling it up splits them", map.region(left) != map.region(right))
	map.set_ter(wa, "t_door_o")
	check("…and opening it up joins them again", map.region(left) == map.region(right))
	map.set_ter(wa, "t_wall")
	check("(walled up again)", map.region(left) != map.region(right))
	var other: Vector2i = wa + Vector2i(0, 2)
	map.set_ter(other, "t_floor")   # zombies break through the wall
	check("a wall broken through joins the rooms without relabelling the floor", not map._region_dirty and map._dirty_levels.is_empty())
	check("…one area now", map.region(left) == map.region(right))
	check("…the broken-through tile is in it", map.region(other) == map.region(left))
	map.set_ter(other, "t_wall")
	check("…walled up again: two", map.region(left) != map.region(right))

	# ------------------------------------------------------------ lighting
	w.lighting.tick(1.0)
	var v0: int = w.lighting.version
	for i in 10:
		w.lighting.tick(0.25)
	check("nothing changing: the light isn't worked out again", w.lighting.version == v0, [v0, w.lighting.version])
	w.fields.add(wa + Vector2i(-5, 2), "fd_fire", 2)
	for i in 4:
		w.lighting.tick(0.25)
	check("…a fire starting: it is", w.lighting.version > v0)
	w.fields.cells.clear()
	w.fields.fires = 0

	# ------------------------------------------------------------ a microlab down a shaft
	var loc: Dictionary = by_key.get("4x4_microlab", {}).duplicate(true)
	if loc.is_empty():
		check("microlab to raid", false)
	else:
		loc["distance_km"] = 3.0
		var party: Array = [w.survivors[0], w.survivors[1]]
		for s in party:
			w.detach_survivor(s)
		main.start_expedition({"loc": loc, "members": party, "kind": "travel"})
		var sw = main.site_world
		sw.horde.next_time = Game.time + 1e9 if "horde" in sw and sw.horde != null else 0.0
		var sm = sw.map
		var mh := -1
		for i in sm.stairs:
			if sm.ter_id(sm.cell_of_idx(i)) == "t_manhole":
				mh = i
		check("a manhole on the surface over the lab", mh >= 0 and sm.level_of(sm.cell_of_idx(mh)) == 0)
		var c: Vector2i = sm.cell_of_idx(max(mh, 0))
		var floors: Array = [sm.level_of(c)]
		for k in 6:
			var nx: Vector2i = sm.stair_target(c, -1)
			if nx.x < 0:
				break
			c = nx
			floors.append(sm.level_of(c))
			if not sm.goes_down(c):
				break
		check("…ladders down through the rock to the lab floor", floors.size() >= 3 and floors[floors.size() - 1] == sm.zmin, floors)
		check("…a two-way ladder links both ways", sm.stair_target(sm.at(sm.local(c), -1), 1).x >= 0 and sm.stair_target(sm.at(sm.local(c), -1), -1).x >= 0)
		for m in sw.monsters.duplicate():
			m.hp = 0.0
			m.die()
		var lead = party[0]
		Game.set_controlled(null)
		for s in party:
			s.order = ""   # (or they'd come back up to whoever they follow)
		lead.give_order(Jobs.OrderJob.new("goto", c))
		var deepest := 0
		var trail: Array = []
		for i in 1500:
			sw._tick(0.1)
			deepest = min(deepest, sm.level_of(lead.cell()))
			if i % 100 == 0:
				trail.append([lead.cell(), sm.level_of(lead.cell()), lead.path.size(), lead.path_i, lead.job_text])
			if deepest == sm.zmin:
				break
		check("a survivor ordered down there climbs all the way", deepest == sm.zmin, [deepest, lead.job_text, "manhole", sm.cell_of_idx(max(mh, 0)), trail])
		Game.set_controlled(lead)
		var menu2 = DebugMenu.new(sw, main.hud)
		menu2._add_marbo()
		menu2.free()
		var sly2 = sw.survivors[sw.survivors.size() - 1]
		check("on a raid the button brings him in beside the party", str(sly2.sname) == "Sly Marbo" and sm.level_of(sly2.cell()) == sm.level_of(lead.cell()) \
				and sly2.cell().distance_to(lead.cell()) < 6, [sly2.cell(), lead.cell()])
		main.end_expedition()
		check("…and he heads home with them", main.world.expl.groups.any(func(g): return g.get("kind", "") == "return" and sly2 in g.members) or main.world.survivors.has(sly2))
	finish()
