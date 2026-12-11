## The starting map (supplies, rocks, boulders) and mining.
extends "res://tests/lib/test_case.gd"
const SM = preload("res://scripts/ui/storage_menu.gd")
const IG = preload("res://scripts/core/itemgroups.gd")




func run(main) -> void:
	var world = main.world
	var map = world.map
	world.horde.next_time = Game.time + 1e9
	await get_tree().process_frame
	# everything the outpost starts with can be got at, and every bed slept in
	var s0 = world.survivors[0]
	var stuck_items: Array = []
	for i in map.items:
		var c: Vector2i = map.cell_of_idx(i)
		if world.base_rect.has_point(c) and not s0.can_reach(c) and map.adjacent_standable(c, s0.cell()).x < 0:
			stuck_items.append([c, map.items[i][0].id])
	var beds: Array = []
	for y in map.h:
		for x in map.w:
			var c := Vector2i(x, y)
			if map.has_furn(c) and map.furn_id(c) == "f_bed" and not s0.can_reach(c):
				beds.append(c)
	check("the starting supplies and beds can all be reached (no locked or broken doors in the way)", stuck_items.is_empty() and beds.is_empty(), [stuck_items.slice(0, 6), beds])
	# what's on the ground at the start (survivors' own kits aside)
	var tools := []
	var rocks := 0
	var food_kcal := 0.0
	var quench := 0.0
	for i in map.items:
		for it in load("res://scripts/game/supplies.gd").flat(map.items[i]):   # (water is in its bottles)
			var q: Dictionary = Content.item_qualities(it.id)
			for k in ["HAMMER", "SAW_W", "AXE", "PRY", "SCREW", "DIG", "CUT"]:
				if int(q.get(k, 0)) >= 2 and it.id != "rock":
					tools.append(it.id)
			if Content.is_gun(it.id):
				tools.append(it.id)
			if it.id == "rock":
				rocks += it.n
			food_kcal += SM.kcal_of(it.id) * it.n
			quench += SM.quench_of(it.id) * it.n if it.id != "water" else 0.0
	print("  ground: tools ", tools, " rocks ", rocks, " kcal ", food_kcal, " quench ", quench)
	check("no water well or pump", world.water_cells.filter(func(c): return world.base_rect.has_point(c)).is_empty(), world.water_cells.size())
	check("no tools or guns lying around", tools.is_empty(), tools)
	check("about 7 days of food for 4 (%.1f days)" % (food_kcal / 10000.0), food_kcal >= 66000.0 and food_kcal <= 80000.0, food_kcal)
	check("about 7 days of water for 4 (%.1f days)" % (quench / 2000.0), quench >= 13000.0 and quench <= 15000.0, quench)
	check("rocks lying around", rocks >= 15, rocks)
	check("planks and nails", map.find_item("2x4").size() > 0 and map.find_item("nail").size() > 0)
	var boulders := []
	for i in map.furn.size():
		if map.furn[i] != 0 and Content.furn_info[map.furn[i]].id.begins_with("f_boulder"):
			boulders.append(map.cell_of_idx(i))
	check("a few boulders outside the base", boulders.size() >= 3 and boulders.all(func(c): return not world.base_rect.has_point(c)), boulders)
	var f = SM.supply_forecast(world)
	print("  forecast: ", f)
	check("forecast agrees: 7+ days of food and water", f.food_days >= 7.0 and f.water_days >= 6.5, f)
	# mining with a pickaxe (rocks and hammers don't break boulders)
	var s = world.survivors[0]
	for sv in world.survivors:
		sv.priorities = {"combat": 0, "build": 0, "craft": 0, "haul": 0}
		sv._cancel_job()
		sv.schedule = []
		for h in 24:
			sv.schedule.append("W")
	var b: Vector2i = boulders[boulders.size() - 1]
	var _small: bool = map.furn_id(b) == "f_boulder_small"
	check("boulders are mineable", world.mineable(b))
	check("mine order accepted", world.designate(b, "mine"))
	s.inventory = s.inventory.filter(func(x): return int(Content.item_qualities(x.id).get("MINE", 0)) <= 0)
	var stand: Vector2i = map.adjacent_standable(b, b)
	map.add_item(stand, IG.make("pickaxe", 1))
	s.position = map.center(stand)
	s.priorities["build"] = 1
	var before: int = 0
	for dy in range(-2, 3):
		for dx in range(-2, 3):
			before += map.count_at(b + Vector2i(dx, dy), "rock")
	var done := false
	for i in 400:
		for k in 30:
			world._tick(1.0 / 30.0)
		await get_tree().process_frame
		if not world.mineable(b):
			done = true
			break
	print("  job ", s.job_text, " furn ", map.furn_id(b), " MINE ", s.quality_level("MINE"))
	check("a survivor with a pickaxe mines the boulder", done, [s.job_text, map.furn_id(b)])
	var after: int = 0
	for dy in range(-2, 3):
		for dx in range(-2, 3):
			after += map.count_at(b + Vector2i(dx, dy), "rock")
	check("mining drops rocks", after > before + 10, [before, after])
	check("mining tools: pickaxe 3, sledgehammer 2, a rock none", int(Content.item_qualities("pickaxe").get("MINE", 0)) == 3 and int(Content.item_qualities("hammer_sledge").get("MINE", 0)) == 2 and int(Content.item_qualities("rock").get("MINE", 0)) <= 0)
	check("pickaxe has mining 3", int(Content.item_qualities("pickaxe").get("MINE", 0)) == 3)
	finish()
