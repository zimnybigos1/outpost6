## Strangers as people (zombies go for them, they defend themselves), items
## by distance, location sorting, seasons and snow, wild plants growing back,
## and farming.
## suites: core cbn (the checks marked "if cbn()" are on Cataclysm's own content)
extends "res://tests/lib/test_case.gd"
const NpcAi = preload("res://scripts/game/npc_ai.gd")
const ExpMap = preload("res://scripts/world/expedition_map.gd")
const Mapgen = preload("res://scripts/world/mapgen.gd")
const Farming = preload("res://scripts/game/farming.gd")
const TileActions = preload("res://scripts/game/tile_actions.gd")
const ExplorationMenu = preload("res://scripts/ui/exploration_menu.gd")
const SnowLayer = preload("res://scripts/world/snow_layer.gd")




func kill_all(w) -> void:
	for m in w.monsters.duplicate():
		m.hp = 0.0
		m.die()
	for c in w.corpses.duplicate():
		w.remove_corpse(c)


func open_cell(w, off: Vector2i) -> Vector2i:
	var map = w.map
	for r in range(0, 30):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var c: Vector2i = w.base_center + off + Vector2i(dx, dy)
				if map.passable_s(c) and not map.indoors(c) and not map.has_furn(c) and map.items_at(c).is_empty():
					return c
	return Vector2i(-1, -1)


func at_day(w, day: float, hour: float = 12.0) -> void:
	Game.time = day * 86400.0 + hour * 3600.0
	w.env._last_t = -1.0
	w.env.update()


func run(main) -> void:
	var w = main.world
	var map = w.map
	w.horde.next_time = Game.time + 1e9
	w.horde.attention = 0.0
	kill_all(w)
	# --- strangers: zombies go for them; they defend themselves, run when hurt
	var nc: Vector2i = open_cell(w, Vector2i(-12, 8))
	var npc = w.add_npc(NpcAi.make("NC_SCAVENGER", w.rng), nc, "neutral")
	for sv in w.survivors:
		sv.position = map.center(w.entry_cell())
	var z = w.spawn_monster("mon_zombie", map.nearest_passable(nc + Vector2i(3, 0)), false)
	z._think()
	check("zombies go for strangers too", z.target == npc, z.target.sname if z.target != null else "none")
	var hp0: float = z.hp
	for i in 300:
		z.tick(0.05)
		NpcAi.neutral_tick(npc, 0.05)
	check("the stranger fights back", z.hp < hp0 or not z.alive, [hp0, z.hp, npc.job_text])
	if z.alive:
		z.hp = 0.0
		z.die()
	var z2 = w.spawn_monster("mon_zombie", map.nearest_passable(npc.cell() + Vector2i(2, 0)), false)
	npc.hp = npc.max_hp * 0.2
	var d0: float = npc.position.distance_to(z2.position)
	var fled := false
	for i in 60:
		NpcAi.neutral_tick(npc, 0.05)
		fled = fled or npc.job_text == "Fleeing"
	check("and runs when badly hurt", fled and npc.position.distance_to(z2.position) > d0 + map.T, [fled, d0, npc.position.distance_to(z2.position)])
	z2.hp = 0.0
	z2.die()
	npc.hp = 0.0
	npc.die()
	kill_all(w)
	# --- items on raids by distance; CBN's 1% default for item groups
	check("close to home: far fewer items than CBN", ExpMap.item_rate(1.0) < 0.5, ExpMap.item_rate(1.0))
	check("about 10 km: CBN's own rate", absf(ExpMap.item_rate(10.0) - 1.0) < 0.01)
	check("far out: far more", ExpMap.item_rate(40.0) > 1.8, ExpMap.item_rate(40.0))
	var rr := RandomNumberGenerator.new()
	var tot := 0
	for i in 10000:
		tot += Mapgen._spawn_count(1, {"item_rate": 1.0}, rr)
	check("an item group with CBN's default chance spawns 1% of the time", tot > 60 and tot < 140, tot)
	var tot2 := 0
	for i in 1000:
		tot2 += Mapgen._spawn_count(150, {"item_rate": 2.0}, rr)
	check("chance x rate over 100 spawns more than once (CBN roll_remainder)", absf(tot2 / 1000.0 - 3.0) < 0.05, tot2)
	# --- location list: sort and search
	w.expl.known = [
		{"name": "zebra farm", "distance_km": 5.0, "tiles": [], "last_visit": 10.0},
		{"name": "apple house", "distance_km": 20.0, "tiles": []},
		{"name": "mid mall", "distance_km": 1.0, "tiles": [], "last_visit": 500.0}]
	var em = ExplorationMenu.new(w, main.hud)
	main.hud.add_child(em)
	await get_tree().process_frame
	ExplorationMenu.sort_key = 1
	em._fill_list()
	check("sort by name", em.shown == [1, 2, 0], em.shown)
	ExplorationMenu.sort_key = 2
	em._fill_list()
	check("sort by distance", em.shown == [2, 0, 1], em.shown)
	ExplorationMenu.sort_key = 3
	em._fill_list()
	check("sort by last visit (latest first, never last)", em.shown == [2, 0, 1], em.shown)
	ExplorationMenu.sort_key = 0
	ExplorationMenu.sort_rev = true
	em._fill_list()
	check("discovery order, reversed", em.shown == [2, 1, 0], em.shown)
	ExplorationMenu.sort_rev = false
	ExplorationMenu.search_text = "HOUSE"
	em._fill_list()
	check("search", em.shown == [1], em.shown)
	em._on_pick(0)
	check("picking from a filtered list picks the right place", em.picked == 1, em.picked)
	ExplorationMenu.search_text = ""
	em.queue_free()
	w.expl.known = []
	# --- seasons
	var L: float = w.env.season_length()
	check("91-day seasons (scenario setting)", L == 91.0, L)
	at_day(w, 1)
	check("spring first", w.env.season() == "spring")
	at_day(w, L + 1)
	check("then summer", w.env.season() == "summer")
	at_day(w, 3 * L + 1)
	check("winter", w.env.season() == "winter")
	var t_a: float = 0.0
	Game.time = (L - 0.01) * 86400.0
	t_a = w.env.season_temp()
	Game.time = (L + 0.01) * 86400.0
	var t_b: float = w.env.season_temp()
	check("temperature blends from season to season (no jump)", absf(t_a - t_b) < 0.2, [t_a, t_b])
	Game.time = (3.5 * L) * 86400.0
	check("mid-winter is below freezing", w.env.season_temp() < -3.0, w.env.season_temp())
	# --- snow: rain falls as snow in the cold, piles up out in the open, melts
	at_day(w, 3.5 * L, 3.0)
	w.env.weather = "rain"
	w.env.next_change = Game.time + 1e9
	w.env.update()
	check("rain falls as snow below freezing", w.env.weather == "snowing", [w.env.weather, w.env.temperature])
	w.env.snow = 0.0
	w.env._last_t = Game.time
	for h in 10:
		Game.time += 3600.0
		w.env.update()
	print("  10 h of snowing: %.1f cm at %.1f C" % [w.env.snow, w.env.temperature])
	check("snow piles up", w.env.snow > 5.0, w.env.snow)
	w.snow_layer.refresh()
	var out_c: Vector2i = open_cell(w, Vector2i(0, 10))
	var in_c := Vector2i(-1, -1)
	for i in map.ter.size():
		var cc: Vector2i = map.cell_of_idx(i)
		if map.level_of(cc) == 0 and map.indoors(cc) and map.passable_s(cc):
			in_c = cc
			break
	check("snow shows on open ground", w.snow_layer.visible and w.snow_layer._img.get_pixelv(out_c).a > 0.2, w.snow_layer._img.get_pixelv(out_c))
	check("not indoors", in_c.x < 0 or w.snow_layer._img.get_pixelv(in_c).a < 0.01)
	var walker = w.survivors[0]
	walker.position = map.center(out_c)
	var _sp_snow: float = walker.tiles_per_sec()
	var keep_snow: float = w.env.snow
	w.env.snow = 40.0
	var sp_deep: float = walker.tiles_per_sec()
	w.env.snow = 0.0
	var sp_none: float = walker.tiles_per_sec()
	check("deep snow slows people down", sp_deep < sp_none * 0.85, [sp_deep, sp_none])
	w.env.snow = keep_snow
	at_day(w, 1.5 * L, 14.0)   # summer afternoon
	w.env.weather = "sunny"
	w.env._last_t = Game.time
	for h in 12:
		Game.time += 3600.0
		w.env.update()
	check("and melts when it's warm", w.env.snow < 0.5, w.env.snow)
	w.snow_layer.refresh()
	check("(gone from the map)", not w.snow_layer.visible)
	# --- wild plants grow back, in season
	at_day(w, 2.0 * L + 0.5)   # early autumn
	var tree := Vector2i(-1, -1)
	for i in map.ter.size():
		var cc: Vector2i = map.cell_of_idx(i)
		if map.level_of(cc) == 0 and TileActions.can(w, cc, "harvest") and map.ti(cc).id.begins_with("t_tree"):
			tree = cc
			break
	if cbn():   # (Cataclysm's own content)
		check("found a tree to pick", tree.x >= 0)
	if tree.x >= 0:
		var tid: String = map.ter_id(tree)
		TileActions.finish(w, tree, "harvest", w.survivors[0])
		check("picked", map.ter_id(tree) != tid and w.regrow.has(map.idx(tree)), map.ter_id(tree))
		Game.time += 86400.0
		Farming.hourly(w, 1.0)
		check("not back the next day", map.ter_id(tree) != tid)
		Game.time += 8.0 * 86400.0
		w.env.update()
		Farming.hourly(w, 1.0)
		print("  tree %s: season %s, picked %.1f days ago, into %s, bears %s" % [tid, w.env.season(), (Game.time - float(w.regrow.get(map.idx(tree), -1))) / 86400.0, Farming._into(map.ter_id(tree)), Farming.bears(tid, w.env.season())])
		if Farming.bears(tid, w.env.season()):
			check("back after its regrowth time (it bears now)", map.ter_id(tree) == tid, map.ter_id(tree))
		else:
			check("not back out of its season", map.ter_id(tree) != tid)
			for dd in [L, 2 * L, 3 * L]:   # winter, then spring, summer
				at_day(w, 2.5 * L + 8.0 + dd)
				Farming.hourly(w, 1.0)
				if map.ter_id(tree) == tid:
					break
			check("back once it's in season (%s)" % w.env.season(), map.ter_id(tree) == tid and w.env.season() != "winter", [map.ter_id(tree), w.env.season()])
		TileActions.finish(w, tree, "harvest", w.survivors[0])
		at_day(w, 3.5 * L)
		Farming.hourly(w, 1.0)
		check("nothing grows back in winter", map.ter_id(tree) != tid)
	# --- farming
	at_day(w, 1.5 * L, 13.0)   # summer, warm
	w.env.weather = "sunny"
	w.env.update()
	var farmer = w.survivors[1]
	for sv in w.survivors:
		sv.priorities = {"combat": 0, "build": 0, "farm": 0, "craft": 0, "haul": 0}
		sv.job = null
		sv.position = map.center(w.entry_cell())
		sv.kcal_deficit = 0.0
		sv.thirst = 0.0
		sv.fatigue = 0.0
	farmer.priorities["farm"] = 1
	var plot_c: Vector2i = Vector2i(-1, -1)
	for r in range(2, 25):
		for dx in range(-r, r + 1):
			var cc: Vector2i = w.base_center + Vector2i(dx, r)
			if Farming.plot_ok(w, cc) and not map.indoors(cc) and map.ter_id(cc) != "t_dirtmound" and map.items_at(cc).is_empty() and farmer.can_reach(cc):
				plot_c = cc
				break
		if plot_c.x >= 0:
			break
	check("found dirt or grass for a plot", plot_c.x >= 0)
	check("not on a floor or rock", not Farming.plot_ok(w, map.nearest_passable(w.base_center)) or map.ter_id(map.nearest_passable(w.base_center)).begins_with("t_dirt") or map.ter_id(map.nearest_passable(w.base_center)).begins_with("t_grass"))
	var store: Vector2i = open_cell(w, Vector2i(3, 3))
	map.add_item(store, {"id": "seed_carrot", "n": 5})
	map.add_item(store, {"id": "shovel", "n": 1})
	check("seeds show up for the Farm order", Farming.seeds_in_storage(w).has("seed_carrot"))
	w.set_tool({"mode": "farm", "seed": "seed_carrot"})
	w._apply_tool([plot_c])
	w.set_tool({"mode": "select"})
	check("a plot", w.plots.has(map.idx(plot_c)))
	var t := 0.0
	while t < 400.0 and not w.plants.has(map.idx(plot_c)):
		w._tick(0.1)
		t += 0.1
	print("  tilled and planted in %.0f s (%s)" % [t, farmer.job_text])
	check("tilled with a shovel", map.ter_id(plot_c) == "t_dirtmound")
	check("and planted", w.plants.has(map.idx(plot_c)) and map.fi(plot_c).id == "f_plant_seed", map.fi(plot_c).id if map.has_furn(plot_c) else "")
	var gh: float = Farming.grow_hours(w, "seed_carrot")
	print("  carrots take %.1f days here (CBN %s x season length / 91)" % [gh / 24.0, Content.item("seed_carrot").seed_data.grow])
	if cbn():   # (Cataclysm's own content)
		check("grow time scaled to the season length", gh < 24.0 * 20.0 and gh > 24.0, gh)
	# grow it: through the stages
	var stages: Array = []
	for k in int(gh) + 2:
		Farming.hourly(w, 1.0)
		var f: String = map.fi(plot_c).id if map.has_furn(plot_c) else ""
		if stages.is_empty() or stages.back() != f:
			stages.append(f)
	check("seed, seedling, mature, ready", stages == ["f_plant_seed", "f_plant_seedling", "f_plant_mature", "f_plant_harvest"], stages)
	farmer.skills["survival"] = 6
	t = 0.0
	while t < 300.0 and w.plants.has(map.idx(plot_c)):
		w._tick(0.1)
		t += 0.1
	var got: Array = map.items_at(plot_c).map(func(it): return "%s×%d" % [it.id, it.n])
	print("  harvest: ", got)
	check("harvested: carrots and seeds on the plot", map.items_at(plot_c).any(func(it): return it.id == "carrot") and map.items_at(plot_c).any(func(it): return it.id == "seed_carrot"), got)
	check("and the plot stays, to plant again", w.plots.has(map.idx(plot_c)) and Farming.plot_need(w, w.plots[map.idx(plot_c)]) == "sow")
	# winter: no planting; frost kills what's growing
	at_day(w, 3.5 * L, 3.0)
	check("too cold to plant in winter", not Farming.can_plant_now(w))
	Farming.plant(w, plot_c, "seed_carrot")
	w.env.temperature = -8.0   # a hard frost
	Farming.hourly(w, 1.0)
	check("frost kills young plants", not w.plants.has(map.idx(plot_c)) and not map.has_furn(plot_c), w.env.temperature)
	# --- the Harvest order is a Farming task
	at_day(w, 2.5 * L)
	var bush := Vector2i(-1, -1)
	for i in map.ter.size():
		var cc: Vector2i = map.cell_of_idx(i)
		if map.level_of(cc) == 0 and TileActions.can(w, cc, "harvest") and farmer.can_reach(cc):
			bush = cc
			break
	w.plots.clear()
	if bush.x >= 0:
		w.designate(bush, "gather")
		var d: Dictionary = w.designations.get(map.idx(bush), {})
		var builder = w.survivors[2]
		builder.priorities = {"combat": 0, "build": 1, "farm": 0, "craft": 0, "haul": 0}
		var jb = w.jobs.find_job(builder)
		check("builders leave the Harvest order alone", jb == null or not (jb.get("d") != null and jb.d == d), jb.label if jb != null else "none")
		if jb != null:
			if builder.job == jb:
				builder._cancel_job()
			else:
				jb.finish(builder, 1)
		var jf = w.jobs.find_job(farmer)
		check("farmers do it", jf != null and jf.get("d") != null and jf.d.cell == bush, jf.label if jf != null else "none")
	finish()
