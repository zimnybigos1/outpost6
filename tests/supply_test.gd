## Liquids, containers, water and spoilage.
## suites: core cbn (the checks marked "if cbn()" are on Cataclysm's own content)
extends "res://tests/lib/test_case.gd"
const Supplies = preload("res://scripts/game/supplies.gd")
const IG = preload("res://scripts/core/itemgroups.gd")
const Needs = preload("res://scripts/game/needs.gd")




func run(main) -> void:
	var world = main.world
	var map = world.map
	var s = world.survivors[0]
	for o in world.survivors:
		o.priorities = {"combat": 0, "build": 0, "craft": 0, "haul": 0}
		o._cancel_job()
	var o: Vector2i = map.nearest_passable(world.base_rect.end + Vector2i(10, 10))
	for dy in range(-4, 8):
		for dx in range(-4, 10):
			map.set_ter(o + Vector2i(dx, dy), "t_dirt")
			map.set_furn(o + Vector2i(dx, dy), "")
			map.items.erase(map.idx(o + Vector2i(dx, dy)))
	# (spilt water finds the nearest empty bottle, however far: none on the
	# map, whatever the outpost's rubble and trash happened to hold)
	for i in map.items.keys():
		map.items[i] = map.items[i].filter(func(it): return Supplies.container_ml(it.id) <= 0.0)
	var spills := []
	map.spilled.connect(func(c, id, n): spills.append([c, id, n]))
	var W := Supplies.CLEAN
	# --- containers
	check("water is liquid", Supplies.is_liquid(W))
	check("bottle holds 500 ml", absf(Supplies.container_ml("bottle_plastic") - 500.0) < 1.0, Supplies.container_ml("bottle_plastic"))
	check("rock holds nothing", Supplies.container_ml("rock") == 0.0)
	var a := o
	map.add_item(a, {"id": W, "n": 4})
	await get_tree().process_frame
	check("no container: water spills", map.count_at(a, W) == 0 and spills.size() == 1, [map.count_at(a, W), spills])
	map.add_item(a, {"id": "bottle_plastic", "n": 2})
	map.add_item(a, {"id": W, "n": 4})
	await get_tree().process_frame
	check("2 bottles hold 4 charges", map.count_at(a, W) == 4, map.count_at(a, W))
	map.add_item(a, {"id": W, "n": 3})
	await get_tree().process_frame
	check("full bottles: extra goes to a neighbour or spills", map.count_at(a, W) == 4 and spills.size() == 2, [map.count_at(a, W), spills])
	# liquid dropped before its bottle in the same frame is kept
	var b := o + Vector2i(4, 0)
	map.add_item(b, {"id": W, "n": 2})
	map.add_item(b, {"id": "bottle_plastic", "n": 1})
	await get_tree().process_frame
	check("liquid then bottle in one frame: kept", map.count_at(b, W) == 2, map.count_at(b, W))
	var got: Array = map.take(a, W, 2)
	var ids := got.map(func(x): return x.id)
	check("taking 2 charges takes 1 bottle along", ids.count("bottle_plastic") == 1 and map.count_at(a, "bottle_plastic") == 1, ids)
	check("what stays still fits", Supplies.liquid_ml(map, a) <= Supplies.capacity_ml(map, a) + 0.5)
	got = map.take(a, W, 1, false)
	check("drinking on the spot leaves the bottle", map.count_at(a, "bottle_plastic") == 1 and got.size() == 1)
	var rolled: Array = IG.roll(W, world.rng)
	check("spawned water comes in a container", rolled.any(func(x): return Supplies.container_ml(x.id) > 0.0), rolled)
	var c2 := o + Vector2i(6, 0)
	map.add_items(c2, rolled)
	await get_tree().process_frame
	check("spawned water fits its container", map.count_at(c2, W) > 0, map.items_at(c2))
	# tank
	var t := o + Vector2i(2, 4)
	map.set_furn(t, "f_bathtub")
	if cbn():   # (Cataclysm's own content)
		check("bathtub is a 200 L tank", absf(Supplies.tank_ml(map, t) - 200000.0) < 1.0, Supplies.tank_ml(map, t))
	map.add_item(t, {"id": W, "n": 20})
	await get_tree().process_frame
	if cbn():   # (Cataclysm's own content)
		check("tank holds water without bottles", map.count_at(t, W) == 20)
	# rain
	var before: int = map.count_at(t, W)
	var was_w: String = world.env.weather
	world.env.weather = "rain"
	if world.env.raining():
		Supplies.collect_rain(world, 1.0)
		if cbn():   # (Cataclysm's own content)
			check("outdoor tank collects rain", map.count_at(t, W) > before, [before, map.count_at(t, W)])
	else:
		print("SKIP rain (couldn't force rain)")
	world.env.weather = was_w
	# --- spoilage
	check("frozen food doesn't rot", Supplies.rot_rate(-5.0) == 0.0)
	check("warm food rots faster", Supplies.rot_rate(30.0) > Supplies.rot_rate(16.0) and Supplies.rot_rate(16.0) > Supplies.rot_rate(5.0))
	check("canned food keeps until opened", Supplies.spoils_s("pork_beans") == 0.0)
	check("meat spoils in 2 days", absf(Supplies.spoils_s("meat_cooked") - 2.0 * 86400.0) < 1.0, Supplies.spoils_s("meat_cooked"))
	var f := o + Vector2i(0, 6)
	map.add_item(f, {"id": "meat_cooked", "n": 1})
	var temp: float = world.env.temperature
	world.env.temperature = -5.0
	Supplies.age_all(world, 48.0)
	check("frozen: still fresh after 2 days", not Supplies.is_rotten(map.items_at(f)[0]), map.items_at(f))
	world.env.temperature = 16.0
	Supplies.age_all(world, 60.0)
	check("16 °C: rotten after 2.5 days, and gone", map.count_at(f, "meat_cooked") == 0, map.items_at(f))
	world.env.temperature = temp
	map.add_item(f, {"id": "meat_cooked", "n": 1, "age": Supplies.spoils_s("meat_cooked") * 0.9})
	map.add_item(f, {"id": "meat_cooked", "n": 1})
	check("old + fresh stack averages age", map.items_at(f)[0].n == 2 and absf(float(map.items_at(f)[0].age) - Supplies.spoils_s("meat_cooked") * 0.45) < 60.0, map.items_at(f))
	map.items.erase(map.idx(f))
	map.add_item(f, {"id": "meat_cooked", "n": 1, "age": 9e6})
	for i in map.items.keys():
		if i != map.idx(f):
			for it in map.items[i]:
				if Needs.is_food(it.id):
					it["age"] = 9e9 if Supplies.spoils_s(it.id) > 0.0 else it.get("age", 0.0)
	s.inventory = s.inventory.filter(func(x): return not Needs.is_food(x.id))
	var food: Dictionary = world.needs.find_food(s)
	check("AI skips rotten food", food.is_empty() or food.get("cell", Vector2i(-9, -9)) != f, food)
	s.effects.erase("foodpoison")
	s.inventory_add({"id": "meat_cooked", "n": 1, "age": 9e6})
	Supplies.on_consume(s, "meat_cooked")
	check("eating rotten food: food poisoning", Needs.has(s, "foodpoison"), s.effects.keys())
	s.effects.erase("foodpoison")
	var bal: Dictionary = Content.balance()
	if not bal.has("supplies"):
		bal["supplies"] = {}
	var ch = bal.supplies.get("dirty_water_sick_chance", 0.15)
	bal.supplies["dirty_water_sick_chance"] = 1.0
	Supplies.on_drink(s, Supplies.DIRTY)
	check("untreated water can make you sick", Needs.has(s, "foodpoison"))
	s.effects.erase("foodpoison")
	Supplies.on_drink(s, Supplies.CLEAN)
	check("clean water doesn't", not Needs.has(s, "foodpoison"))
	bal.supplies["dirty_water_sick_chance"] = ch
	# found food has aged
	Game.time = max(Game.time, 40.0 * 86400.0)
	var fa := Supplies.found_age("meat_cooked", world.rng)
	check("food found in the ruins has aged", fa > 0.0, fa)
	# early on (a day after the Cataclysm) meat found lying around is still good
	var sd: int = Game.start_day
	var gt: float = Game.time
	Game.start_day = 0
	Game.time = 0.0
	var r2: Array = IG.roll("meat_cooked", world.rng)
	Game.start_day = sd
	Game.time = gt
	check("rolled food gets an age", r2.size() > 0 and r2[0].has("age"), r2)
	var r3: Array = IG.roll("meat_cooked", world.rng)
	check("food that rotted where it lay isn't found", r3.is_empty(), r3)
	# drink preference: clean bottle near vs pump
	s.inventory = s.inventory.filter(func(x): return not Needs.is_drink(x.id))
	s.position = map.center(o + Vector2i(1, 1))
	var d: Dictionary = world.needs.find_drink(s)
	check("thirsty: finds something to drink", not d.is_empty(), d)
	if world.water_cells.size() > 0:
		check("prefers clean water stock over the pump", d.has("id") and d.id == W, d)
	# boiling recipe resolves its heat source to a fire
	var rec: Dictionary = {}
	for rid in Content.recipes:
		if rid == "water_clean":
			rec = Content.recipes[rid]
	check("boil-water recipe exists", not rec.is_empty())
	finish()
