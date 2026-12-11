## Loads a save that refers to things no loaded mod defines any more (as when
## a mod used by the save gets switched off): terrain, furniture, items,
## skills, traits, a profession, recipes, a blueprint, vehicle parts and
## a vehicle type, monsters, crops. The game should drop or replace them and
## keep running without errors, with its screens open.
extends "res://tests/ui_sweep_test.gd"

const SaveGameS = preload("res://scripts/game/save_game.gd")


func run(main) -> void:
	OS.add_logger(catch)
	var w = main.world
	w.horde.next_time = Game.time + 1e9
	# real things first, to copy their shape
	var bc: Vector2i = w.base_center
	var placed := false
	for g in Content.construction_groups.keys():
		for dx in range(3, 12):
			if w.place_blueprint(w.map.nearest_passable(bc + Vector2i(dx, 4)), str(g)):
				placed = true
				break
		if placed:
			break
	check("a blueprint to copy", placed)
	var mid: String = ""
	for id in Content.monsters.keys():
		if str(id).begins_with("mon_zombie"):
			mid = id
			break
	w.spawn_monster(mid, w.map.nearest_passable(bc + Vector2i(14, 0)), false)
	await frames(3)
	var d: Dictionary = SaveGameS.snapshot(main)
	var b: Dictionary = d.base
	b.ter_names[1] = "t_from_a_gone_mod"
	if b.furn_names.size() > 1:
		b.furn_names[1] = "f_from_a_gone_mod"
	var s: Dictionary = b.survivors[0]
	s.skills["skill_from_a_gone_mod"] = 4
	s.xp["skill_from_a_gone_mod"] = 40.0
	s.traits.append("TRAIT_FROM_A_GONE_MOD")
	s.appearance.append("LOOK_FROM_A_GONE_MOD")
	s.profession = "prof_from_a_gone_mod"
	s.inventory.append({"id": "item_from_a_gone_mod", "n": 2})
	s.worn.append({"id": "armor_from_a_gone_mod", "n": 1})
	s.effects["effect_from_a_gone_mod"] = {"i": 1, "t": 600.0, "age": 0.0}
	b.known_recipes["recipe_from_a_gone_mod"] = true
	var ck = b.items.keys()[0] if not b.items.is_empty() else str(w.map.idx(bc))
	if not b.items.has(ck):
		b.items[ck] = []
	b.items[ck].append({"id": "loot_from_a_gone_mod", "n": 1})
	if not b.blueprints.is_empty():
		var bp: Dictionary = b.blueprints[0].duplicate(true)
		bp.group = "group_from_a_gone_mod"
		if bp.has("chain"):
			bp.chain = ["con_from_a_gone_mod"]
		bp.cell = bp.cell + Vector2i(0, 2) if bp.cell is Vector2i else bp.cell
		b.blueprints.append(bp)
	if not b.vehicles.is_empty():
		var p: Dictionary = b.vehicles[0].parts[0].duplicate(true)
		p.id = "part_from_a_gone_mod"
		b.vehicles[0].parts.append(p)
		var v2: Dictionary = b.vehicles[0].duplicate(true)
		v2.proto = "vehicle_from_a_gone_mod"
		v2.uid = 98765
		for q in v2.parts:
			q.id = "part_from_a_gone_mod"
		b.vehicles.append(v2)
	if not b.monsters.is_empty():
		var m: Dictionary = b.monsters[0].duplicate(true)
		m.id = "mon_from_a_gone_mod"
		b.monsters.append(m)
	if b.farm.has("plants") and b.farm.plants is Dictionary:
		var pc: Vector2i = bc + Vector2i(2, 2)
		b.farm.plants[w.map.idx(pc)] = {"seed": "seed_from_a_gone_mod", "grown": 5.0, "need": 10.0, "cell": pc, "planted": 0.0}
	catch.errors.clear()
	main._load_data(d)
	await frames(5)
	done("loading the save")
	w = main.world
	var hud = main.hud
	check("the game is running", w != null and w.survivors.size() > 0)
	for n in hud.menu_btns.keys():
		hud.toggle_menu(n)
		await frames()
		await sweep(hud.menu)
		hud.close_menus()
		await frames()
	done("the menus")
	for sv in w.survivors:
		hud.open_survivor_sheet(sv)
		await frames()
		await sweep(hud.popup)
		hud.close_popup()
		hud.open_inventory(sv)
		await frames()
		hud.close_popup()
	done("the survivor screens")
	for vh in w.vehicles:
		hud.open_vehicles(vh)
		await frames()
		hud.close_popup()
		hud.close_menus()
	done("the vehicle screens")
	for i in 3000:
		w._tick(1.0 / 30.0)
	done("an hour and more of play")
	var path := ""
	check("it saves again", main.save_game("gone mod check") == "")
	for h in SaveGameS.list_saves():
		if h.name == "gone mod check":
			path = h.path
	check("and loads again", path != "" and main.load_game(path) == "")
	await frames(5)
	done("saving and loading again")
	if path != "":
		SaveGameS.delete(path)
	finish()
