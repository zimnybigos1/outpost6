## Outpost 6's own base content (data/mods/outpost6/json/base), as the game is without
## Cataclysm's: it loads alone, defines every id the game's code and its own
## data use, and each system has what it needs (clothes, guns, food, farming,
## butchery, medicine, building, crafting, hordes, wild places, strangers).
## args: --no-cbn
extends "res://tests/lib/test_case.gd"
const MapData = preload("res://scripts/world/map_data.gd")
const WildMap = preload("res://scripts/world/wild_map.gd")
const Construction = preload("res://scripts/game/construction.gd")
const Farming = preload("res://scripts/game/farming.gd")
const Butchery = preload("res://scripts/game/butchery.gd")
const Medicine = preload("res://scripts/game/medicine.gd")
const NpcAi = preload("res://scripts/game/npc_ai.gd")
const Traits = preload("res://scripts/game/traits.gd")
const Armor = preload("res://scripts/game/armor.gd")
const Throwing = preload("res://scripts/game/throwing.gd")
const Gunmods = preload("res://scripts/game/gunmods.gd")
const Devices = preload("res://scripts/game/devices.gd")
const Supplies = preload("res://scripts/game/supplies.gd")
const Req = preload("res://scripts/core/requirements.gd")
const V = preload("res://scripts/vehicles/vehicles.gd")


func _ids_in(v, out: Array) -> void:
	match typeof(v):
		TYPE_DICTIONARY:
			for k in v:
				if k in ["item", "group"] and typeof(v[k]) == TYPE_STRING:
					out.append([k, v[k]])
				else:
					_ids_in(v[k], out)
		TYPE_ARRAY:
			for e in v:
				_ids_in(e, out)


func run(main) -> void:
	var w = main.world
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	# ------------------------------------------------------------ loading
	var order: Array = Content.load_order().map(func(m): return m.id)
	check("without Cataclysm: Outpost 6's own mod, base content and all", order.slice(0, 1) == ["outpost6"], order)
	check("…and not the Cataclysm compatibility mod", not order.has("o6_bn_rules") and not order.has("bn"), order)
	var warns: Array = Content.report.get("warnings", {}).keys().filter(func(k): return not str(k).contains(" sprite for "))   # (the tileset's, not the content's)
	check("it loaded cleanly (no parse errors or warnings)", Content.report.parse_errors.is_empty() and warns.is_empty(), [Content.report.parse_errors, warns])
	check("a small but complete game: 200+ items, 60+ terrain, 15+ monsters, 50+ recipes, 40+ constructions",
		Content.items.size() > 200 and Content.terrain.size() > 60 and Content.monsters.size() >= 15 and Content.recipes.size() > 50 and Content.constructions.size() > 40,
		[Content.items.size(), Content.terrain.size(), Content.monsters.size(), Content.recipes.size(), Content.constructions.size()])
	check("its own name lists", Content.names.male.size() > 30 and Content.names.female.size() > 30 and Content.names.family.size() > 30)
	var info = Content.available_mods().filter(func(m): return m.id == "outpost6")[0]
	check("one mod: the base content in json/base/ (replaced by later mods), its own in json/own/, names in names/", info.required and str(info.path).ends_with("outpost6/json")
		and str(info.base_content).ends_with("outpost6/json/base") and str(info.names).ends_with("names/en.json") and not DirAccess.dir_exists_absolute("res://data/mods/o6_base"))

	# ------------------------------------------------------------ the ids the game's own data uses
	var sc: Dictionary = Content.scenario()
	var missing: Array = []
	for a in sc.get("archetypes", []):
		for k in a.get("kit", []):
			if not Content.items.has(str(k.item)):
				missing.append(k.item)
		for i in a.get("worn", []):
			if not Content.items.has(str(i)):
				missing.append(i)
	for i in sc.get("fallback_weapons", []):
		if not Content.items.has(str(i)):
			missing.append(i)
	check("every item the starting survivors carry and wear", missing.is_empty(), missing)
	var profs: Array = sc.get("default_professions", []).filter(func(p): return not Content.professions.has(str(p)))
	check("…the default professions", profs.is_empty(), profs)
	var pal: Dictionary = Content.palettes.get("o6_outpost_palette", {})
	var bad: Array = []
	for k in pal.get("terrain", {}):
		var t := str(pal.terrain[k])
		if not t.begins_with("t_region") and Content.tidx(t) < 0:
			bad.append(t)
	for k in pal.get("furniture", {}):
		if Content.fidx(str(pal.furniture[k])) < 0:
			bad.append(pal.furniture[k])
	var refs: Array = []
	_ids_in(pal.get("items", {}), refs)
	for m in Content.mapgen.get("o6_outpost", []):
		_ids_in(m, refs)
	for r in refs:
		if (r[0] == "item" and not Content.items.has(str(r[1])) and not Content.item_groups.has(str(r[1]))) or (r[0] == "group" and not Content.item_groups.has(str(r[1]))):
			bad.append(r[1])
	check("every terrain, furniture, item and item group of the outpost's map", bad.is_empty(), bad)
	var simple: Array = []
	for k in pal.get("terrain", {}):
		var t := str(pal.terrain[k])
		if t in ["t_tree_young", "t_underbrush", "t_reb_cage"]:
			simple.append(t)
	check("the outpost's map: one kind of tree, one kind of bush", simple.is_empty(), simple)
	var fuel: Array = Content.balance().get("fire", {}).get("fuel_items", []).filter(func(i): return Content.items.has(str(i)))
	check("fire has fuel to burn", fuel.size() >= 6, fuel)
	var chop: Dictionary = Content.balance().get("chop_tree", {})
	check("felling a tree: a stump and logs", Content.tidx(str(chop.get("result_ter", ""))) >= 0 and Content.items.has("log") and Content.ter_info[Content.tidx("t_tree")].flags.has("TREE"))
	var code_ids := ["corpse", "corpse_generic_human", "fire", "craft", "water", "water_clean", "battery", "rock", "log", "2x4", "nail", "scrap",
		"bandages", "disinfectant", "antibiotics", "id_science", "molotov", "grenade", "pipebomb", "glock_19", "9mm",
		"inhaler", "glasses_eye", "glasses_reading", "vitamins", "gasoline", "diesel", "spear_wood", "throwing_knife", "javelin"]
	var mi: Array = code_ids.filter(func(i): return not Content.items.has(i))
	check("the items the game's code asks for by name", mi.is_empty(), mi)
	var ct: Array = ["t_open_air", "t_dirt", "t_grass", "t_pavement", "t_concrete_wall", "t_thconc_floor", "t_stairs_up", "t_stairs_down", "t_ladder_up_down",
		"t_door_metal_c", "t_door_metal_locked", "t_card_science", "t_console", "t_rock", "t_pit", "t_dirtmound", "t_water_sh", "t_water_dp", "t_stump"].filter(func(t): return Content.tidx(t) < 0)
	check("…and the terrain", ct.is_empty(), ct)
	var cf: Array = ["f_plant_seed", "f_plant_seedling", "f_plant_mature", "f_plant_harvest", "f_rubble", "f_crate_c", "f_boulder_small", "f_boulder_medium",
		"f_boulder_large", "f_sandbag_half", "f_ash", "f_wreckage", "f_toilet", "f_vending_c", "f_sign", "f_fvat_empty", "f_fvat_full"].filter(func(f): return Content.fidx(f) < 0)
	check("…and the furniture", cf.is_empty(), cf)
	var cm: Array = ["mon_zombie", "mon_zombie_soldier", "mon_turret_rifle"].filter(func(m): return not Content.monsters.has(m))
	var cg: Array = ["GROUP_ZOMBIE", "GROUP_FOREST", "GROUP_SPIDER"].filter(func(g): return not Content.monster_groups.has(g))
	check("…the monsters and monster groups", cm.is_empty() and cg.is_empty(), [cm, cg])
	var cfd: Array = ["fd_fire", "fd_smoke", "fd_blood", "fd_bile", "fd_acid", "fd_web", "fd_electricity"].filter(func(f): return not Content.field_types.has(f))
	check("…the fields", cfd.is_empty(), cfd)
	var ce: Array = ["bleed", "bite", "infected", "bandaged", "disinfected", "downed", "stunned", "boomered", "cold", "hot", "flu", "sleep", "pkill1"].filter(func(e): return not Content.effects.has(e))
	check("…the effects", ce.is_empty(), ce)
	var parts: Array = Armor.PARTS.filter(func(p): return not Content.body_parts.has(p))
	check("…the body parts", parts.is_empty(), parts)
	var sk: Array = ["melee", "bashing", "cutting", "stabbing", "dodge", "gun", "pistol", "rifle", "shotgun", "smg", "archery", "throw", "fabrication",
		"cooking", "tailor", "firstaid", "survival", "mechanics", "electronics", "speech", "computer", "driving", "traps"].filter(func(s): return not Content.skills.has(s))
	check("…the skills", sk.is_empty(), sk)

	# ------------------------------------------------------------ what each system needs
	var gi: Dictionary = Content.gun_info("glock_19")
	check("guns: the compact pistol takes 9mm, 15 in a magazine", gi.ammo_types.has("9mm") and int(gi.capacity) == 15, gi)
	check("…shotguns hold shells in the gun", Content.is_gun("shotgun_d") and int(Content.gun_info("shotgun_d").capacity) == 2)
	check("…bows and crossbows", Content.is_gun("shortbow") and Content.is_gun("crossbow") and Content.items.has("arrow_wood") and Content.items.has("bolt_wood"))
	check("…each kind of ammo has a default round", ["9mm", "223", "shot", "arrow", "bolt"].all(func(a): return Content.items.has(str(Content.ammo_types.get(a, {}).get("default", "")))))
	check("explosives: grenades and pipe bombs blow up, fire bombs burn", Throwing.info("grenade").kind == "grenade" and Throwing.info("pipebomb").kind == "grenade" and Throwing.info("molotov").kind == "molotov",
		[Throwing.info("grenade"), Throwing.info("molotov")])
	var torso_cov := Armor.portions("army_top").any(func(p): return p.parts.has("torso"))
	check("clothes cover body parts and protect", torso_cov and Armor.resist("jacket_leather", "cut") > Armor.resist("tshirt", "cut") and Armor.is_armor("boots"))
	check("bags carry things", Content.items.backpack.has("storage") and Content.items.rucksack.has("storage"))
	check("medicine: bandages stop bleeding, antiseptic cleans bites", Medicine.heal_value("bandages").size() > 0 and Medicine.use_label("disinfectant") != "",
		[Medicine.heal_value("bandages"), Medicine.use_label("disinfectant")])
	var seeds: Array = Content.items.keys().filter(func(i): return Farming.is_seed(i))
	check("farming: 5+ kinds of seed, each growing a crop that exists", seeds.size() >= 5 and seeds.all(func(i): return Content.items.has(str(Farming.seed_data(i).get("fruit", "")))), seeds)
	var bush: Dictionary = Content.terrain.get("t_shrub_blueberry", {})
	check("…and wild berry bushes to pick in summer", not bush.is_empty() and bush.get("harvest_by_season", []).size() > 0)
	check("food: cooked meat beats raw, water needs boiling", int(Content.items.meat_cooked.get("fun", 0)) > int(Content.items.meat.get("fun", 0))
		and Content.items.water.get("flags", []).has("UNSAFE_CONSUME") and not Content.items.water_clean.get("flags", []).has("UNSAFE_CONSUME"))
	check("butchery: a deer can be butchered, a person can't", Butchery.can("corpse_mon_deer") and not Butchery.can("corpse_generic_human"))
	var d: Array = Butchery.drops("corpse_mon_deer", true, 3.0, 8.0, 26, rng)
	check("…and gives meat", d.any(func(e): return str(e[0]) == "meat"), d)
	# building and crafting
	var groups: Array = Construction.menu_entries().map(func(e): return e.group)
	check("building: walls, doors, windows, beds, workbenches, fires, palisades, farming",
		["build_wood_wall", "build_door", "board_up_window", "build_bed", "build_workbench", "build_stone_fireplace", "build_palisade_wall", "till_soil"].all(func(g): return groups.has(g)), groups)
	var unbuildable: Array = []
	for id in Content.constructions:
		var req: Dictionary = Construction.requirements(Content.constructions[id])
		for alt in req.get("components", []):
			if not alt.any(func(c): return Content.items.has(str(c[0]))):
				unbuildable.append(id)
	check("…every construction's materials exist", unbuildable.is_empty(), unbuildable)
	var cats := {}
	var uncraftable: Array = []
	for rid in Content.recipes:
		var r: Dictionary = Content.recipes[rid]
		cats[str(r.get("category", ""))] = true
		var req := Req.resolve(r)
		for alt in req.get("components", []):
			if not alt.any(func(c): return Content.items.has(str(c[0]))):
				uncraftable.append(rid)
	check("crafting: weapons, tools, food, clothing and ammo recipes", ["CC_WEAPON", "CC_OTHER", "CC_FOOD", "CC_ARMOR", "CC_AMMO"].all(func(c): return cats.has(c)), cats.keys())
	check("…every recipe's ingredients exist", uncraftable.is_empty(), uncraftable)
	# hordes, evolution, animals
	var picks: Array = w.horde.pick_members()
	check("hordes come from the base zombie group", picks.size() > 0 and picks.all(func(m): return Content.monsters.has(m)), picks)
	var MS = load("res://scripts/game/monster_specials.gd")
	var evolved := {}
	for i in 200:
		evolved[MS.evolve("mon_zombie", 120.0, rng)] = true
	check("zombies evolve into tougher kinds as time goes on", evolved.size() >= 3, evolved.keys())
	var animals: Array = Content.monster_groups.GROUP_FOREST.monsters.map(func(e): return e.monster)
	check("wild animals to hunt", animals.has("mon_deer") and animals.has("mon_rabbit"), animals)
	# the wild
	for kind in ["forest", "field", "river"]:
		var m = MapData.new()
		var sz: Vector2i = WildMap.size()
		m.setup(sz.x, sz.y, Content.tileset.T)
		WildMap.build(m, kind, rng)
		var trees := 0
		var bushes := 0
		var water := 0
		var unresolved := 0
		for i in m.ter.size():
			var tid: String = Content.ter_list[m.ter[i]]
			trees += int(tid == "t_tree")
			bushes += int(tid.begins_with("t_shrub"))
			water += int(tid.begins_with("t_water"))
			unresolved += int(tid.begins_with("t_region"))
		print("wild %s: %d trees, %d bushes, %d water, %d item stacks" % [kind, trees, bushes, water, m.items.size()])
		check("the %s: built from the base region settings" % kind, unresolved == 0 and m.items.size() > 20 and (trees > 100 if kind == "forest" else true) and (water > 100 if kind == "river" else true),
			[trees, bushes, water, unresolved, m.items.size()])
	# places to raid
	var Locations = load("res://scripts/game/locations.gd")
	var ExpMap = load("res://scripts/world/expedition_map.gd")
	var cands: Array = Locations.candidates()
	var keys: Array = cands.map(func(c): return str(c.key))
	check("towns to raid: houses, shops, a police and a fire station, a church, a park", ["house_01", "house_02", "house_03", "house_04", "s_grocery",
		"s_hardware", "s_pharm", "s_gun", "s_clothes", "s_gas", "police", "fire_station", "church", "park"].all(func(k): return keys.has(k)), keys)
	check("…and out of town: a farm, an army bunker, a science lab with floors below", keys.has("Farm") and keys.has("bunker")
		and cands.any(func(c): return c.key == "Lab" and not c.get("labs", []).is_empty()), keys)
	var empty: Array = []
	var loot := 0
	for c in cands:
		var loc: Dictionary = c.duplicate(true)
		loc["distance_km"] = 10.0
		var pl: Dictionary = ExpMap.plan(loc, rng)
		var m = MapData.new()
		m.setup(pl.size.x, pl.size.y, Content.tileset.T, int(pl.zmin), int(pl.zmax))
		ExpMap.build(m, pl, rng)
		var n := 0
		for i in m.items:
			n += m.items[i].size()
		loot += n
		var raw := 0
		for i in m.ter.size():
			raw += int(Content.ter_list[m.ter[i]].begins_with("t_region"))
		if pl.placements.is_empty() or raw > 0 or (n == 0 and not c.key in ["park", "church"]):
			empty.append([c.key, pl.placements.size(), raw, n])
	check("every place builds, with things to find in it", empty.is_empty() and loot > 200, [empty, loot])
	var all_known := {}
	for k in keys:
		all_known[k] = true
	var more: Array = Locations.scout(rng, 3, all_known)
	var more_trip: Array = Locations.scout_trip(rng, 36.0, 2, all_known, [])
	check("places already known can be found again: another house, another store", more.size() == 3 and more_trip.size() > 0,
		[more.size(), more_trip.size()])
	# vehicles
	var vp: Array = ["car", "pickup", "shopping_cart", "bicycle", "humvee"].filter(func(v): return not Content.vehicle_protos.has(v))
	check("vehicles: a car, a pickup, a shopping cart, a bicycle, an army Humvee", vp.is_empty(), vp)
	var tur: Array = ["m249", "mounted_ar15", "mounted_remington_870", "mounted_huge_crossbow"]
	check("turrets: guns on swivel mounts, each made from its gun", tur.all(func(t): return Content.vehicle_parts.has(t) and V.has_flag(t, "TURRET") and Content.is_gun(V.part_item(t))),
		tur.filter(func(t): return not Content.vehicle_parts.has(t)))
	check("…a turret control unit to fire them by themselves, steel plating, a ram, spikes", ["controls_turret", "plating_steel", "ram_steel", "spike"].all(func(t): return Content.vehicle_parts.has(t))
		and V.has_flag("controls_turret", "TURRET_CONTROLS"))
	check("…the Humvee has a machine gun on top, with its control unit", Content.vehicle_protos.humvee.parts.any(func(e): return str(e).contains("m249")) and str(Content.vehicle_protos.humvee).contains("controls_turret"))
	check("…the parts can be made or found: the heavy crossbow, the control unit, plating and spikes are crafted; the machine gun is army loot",
		["huge_crossbow", "turret_controls", "steel_plate", "spike"].all(func(i): return Content.recipes.keys().any(func(r): return str(r).begins_with(i)))
		and str(Content.item_groups.get("guns_military", {})).contains("m249"))
	check("power: solar panels and storage batteries for vehicles and for a building's grid, lamps that draw from it",
		Content.vehicle_parts.has("solar_panel") and Content.vehicle_parts.has("medium_storage_battery") and Content.furniture.has("f_solar_unit")
		and Content.furniture.has("f_battery") and Content.furniture.has("f_floor_lamp_on") and Content.constructions.has("constr_solar_unit") and Content.constructions.has("constr_battery"))
	check("…the base's starting vehicle", Content.vehicle_protos.has(str(Content.balance().get("vehicles", {}).get("start_vehicle", ""))))
	var vg: Array = ["city_vehicles", "parkinglot", "highway", "bandit_vehicles"].filter(func(g): return not Content.vehicle_groups.has(g))
	check("…and parked about town and on the roads", vg.is_empty(), vg)
	var MapExtras = load("res://scripts/game/map_extras.gd")
	check("places to find: supply drops, crashes, roadblocks…", MapExtras.enabled().size() >= 8, MapExtras.enabled())
	# people
	var own_traits: Array = Traits.all()
	check("Outpost 6's own short list of traits (each with an effect), good and bad, and looks", own_traits.size() >= 14 and own_traits.size() <= 30
		and own_traits.all(func(t): return Traits.effect_text(t) != "") and Traits.appearance_options().values().all(func(l): return l.size() >= 4), [Traits.all().size(), Traits.appearance_options().keys()])
	# loot comes in sensible amounts: no item group throws out more than a few
	# boxes' worth of one kind of round in a single roll
	var IG = load("res://scripts/core/itemgroups.gd")
	var worst := [0, ""]
	var grng := RandomNumberGenerator.new()
	grng.seed = 11
	for gid in Content.item_groups:
		for _r in 25:
			var per := {}
			for it in IG.roll(gid, grng):
				if str(Content.item(it.id).get("type", "")) == "AMMO":
					per[it.id] = int(per.get(it.id, 0)) + int(it.get("charges", 1)) * int(it.get("count", 1))
			for a in per:
				if per[a] > worst[0]:
					worst = [per[a], "%s: %s" % [gid, a]]
	check("loot: no place throws out hundreds of rounds at once", worst[0] <= 300, worst)
	# the evolved kinds come weeks in, not on the first days
	var Sp = load("res://scripts/game/spawns.gd")
	var t_was: float = Game.time
	var evolved_kinds := ["mon_zombie_brute", "mon_zombie_hunter", "mon_boomer", "mon_zombie_screecher"]
	var seen_early := {}
	var erng := RandomNumberGenerator.new()
	erng.seed = 5
	for dd in [0.0, 3.0, 6.0]:
		Game.time = dd * 86400.0
		for _i in 400:
			for kind in ["mon_zombie", "mon_zombie_fat", "mon_zombie_runner", "mon_zombie_soldier"]:
				seen_early[MS.evolve(kind, MS.days_since_start(), erng)] = true
			seen_early[str(Sp.pick("GROUP_ZOMBIE", erng).id)] = true
		for id in w.horde.pick_members():
			seen_early[id] = true
	check("no evolved zombies (brutes, hunters, boomers, screechers) in the first week", evolved_kinds.all(func(k): return not seen_early.has(k)), seen_early.keys())
	Game.time = 40.0 * 86400.0
	var seen_late := {}
	for _i in 600:
		seen_late[MS.evolve("mon_zombie", MS.days_since_start(), erng)] = true
	check("…but they're about after a month", evolved_kinds.all(func(k): return seen_late.has(k)), seen_late.keys())
	Game.time = t_was
	# progression: makeshift tools from the first day, skill books to find,
	# and the harder recipes from a book or more skill
	var Bk = load("res://scripts/game/books.gd")
	var books_n := 0
	var bad_books := []
	for id in Content.items:
		var bo: Dictionary = Content.items[id]
		if str(bo.get("type", "")) == "BOOK":
			books_n += 1
			if not Content.skills.has(str(bo.get("skill", ""))) or int(bo.get("max_level", 0)) <= int(bo.get("required_level", 0)):
				bad_books.append(id)
	check("skill books, from magazines to textbooks", books_n >= 30 and bad_books.is_empty(), [books_n, bad_books])
	var in_groups := {}
	for gid in Content.item_groups:
		for e in Content.item_groups[gid].get("entries", []):
			if typeof(e) == TYPE_DICTIONARY and e.has("item"):
				in_groups[str(e.item)] = true
	var unfound := Content.items.keys().filter(func(id): return str(Content.items[id].get("type", "")) == "BOOK" and not in_groups.has(id))
	check("…every one of them found somewhere", unfound.is_empty(), unfound)
	check("…and a town library to look in", keys.has("s_library"), keys)
	var was_sk := []
	for o in w.survivors:
		was_sk.append(o.skills.duplicate())
		o.skills.clear()
	await get_tree().process_frame   # (the colony's best skills are worked out once a frame)
	var kept_items: Dictionary = w.map.items.duplicate(true)
	for k in w.map.items.keys():
		w.map.items[k] = w.map.items[k].filter(func(it): return not Bk.is_book(it.id))
	var first_day := ["cordage_6", "primitive_hammer", "primitive_knife", "digging_stick", "pointy_stick", "sharp_rock"]
	check("makeshift tools are known from the first day, with no skills", first_day.all(func(rid): return Bk.known(w, rid)), first_day.filter(func(rid): return not Bk.known(w, rid)))
	for o in w.survivors:
		o.skills["fabrication"] = 4
	await get_tree().process_frame
	check("a crossbow needs more skill than it takes to make…", not Bk.known(w, "crossbow"))
	w.map.add_item(w.base_center, IG.make("manual_archery", 1))
	check("…or a book that shows how", Bk.known(w, "crossbow"), Bk.unknown_reason(w, "crossbow", Bk.books_available(w)))
	w.map.items = kept_items
	for k in w.survivors.size():
		w.survivors[k].skills = was_sk[k]
	# battery-powered things last a while on a charge
	var fl: Dictionary = Content.item("flashlight_on")
	var hours: float = 100.0 * float(fl.get("turns_per_charge", 1)) / float(Content.balance().get("power", {}).get("device_drain", 1.0)) / 3600.0
	check("power: a flashlight runs for hours of game time on a small battery's 100 charges", fl.has("turns_per_charge") and hours >= 6.0, hours)
	var bandit: Dictionary = NpcAi.make("NC_BANDIT", rng)
	check("bandits come armed and dressed", not bandit.kit.is_empty() and bandit.worn.size() >= 2, [bandit.kit, bandit.worn])
	var strangers: Array = Content.balance().get("npcs", {}).get("stranger_classes", []).filter(func(c): return not Content.npc_classes.has(str(c)))
	check("every kind of stranger", strangers.is_empty(), strangers)
	check("the starting survivors are dressed and armed", w.survivors.size() > 0 and w.survivors.all(func(s): return s.worn.size() >= 2 and not s.wielded().is_empty()),
		w.survivors.map(func(s): return [s.worn.size(), s.wielded()]))
	# Outpost 6's own tilesets draw all of it
	for tsn in ["Outpostx16", "Outpostx8"]:
		Content.load_tileset(tsn)
		var ts2 = Content.tileset
		var nos: Array = []
		for dd in [Content.terrain, Content.furniture, Content.monsters, Content.items, Content.field_types]:
			for k in dd:
				if k != "f_null" and k != "fd_null" and not str(k).begins_with("corpse_") and not dd[k].get("flags", []).has("PSEUDO") and ts2.resolve(str(k), false) == "":
					nos.append(k)
		for p in Content.vehicle_parts:
			if not ts2.has_tile("vp_" + str(p)):
				nos.append("vp_" + str(p))
		check("Outpost 6's own tileset %s has a sprite for everything in it" % tsn, nos.is_empty(), nos.slice(0, 20))
	Content.load_tileset(Settings.tileset)
	# a Humvee's machine gun fires by itself at a zombie (its control unit, powered)
	var VS = load("res://scripts/vehicles/vehicle_systems.gd")
	var hc: Vector2i = w.base_center + Vector2i(0, 26)
	for vh0 in w.vehicles.duplicate():
		w.remove_vehicle(vh0)
	for yy in range(-6, 14):
		for xx in range(-10, 11):
			var q := hc + Vector2i(xx, yy)
			if w.map.in_bounds(q):
				w.map.set_ter(q, "t_dirt")
				w.map.set_furn(q, "")
	var hv = w.spawn_vehicle("humvee", hc, 0.0, 0, 50)
	for p in hv.parts:
		if V.battery_kj(p.id) > 0.0:
			p.fuel = V.battery_kj(p.id)
	VS.electrics(hv, 1.0)
	var tps: Array = VS.turrets(hv)
	var fired := false
	if not tps.is_empty():
		var am: Array = VS.cpu_for(hv, tps[0]).compatible_ammo()
		for p in hv.parts:
			if V.cargo_l(p.id) > 0.0 and not am.is_empty():
				p.items.append({"id": str(am[0]), "n": 400})
				break
		for s0 in w.survivors:
			s0.position = w.map.center(w.map.nearest_passable(w.base_center + Vector2i(0, -30)))
		var zz = w.spawn_monster("mon_zombie", hc + Vector2i(0, 8), true)
		zz.hp = 99999.0
		w.hold_fire = false
		for i in 200:
			w._tick(0.05)
			zz.position = w.map.center(hc + Vector2i(0, 8))
		fired = zz.hp < 99999.0
		zz.hp = 0.0
		zz.die()
	check("a Humvee's machine gun fires by itself at a zombie (powered, loaded from its cargo)", tps.size() == 1 and fired, [tps.size(), fired])
	w.remove_vehicle(hv)
	# a game on it saves and loads
	var kit: Array = w.survivors.map(func(s): return [s.sname, s.worn.size(), s.inventory.size()])
	var err: String = main.save_game("Base content test")
	check("a game on the base content saves", err == "", err)
	var path: String = load("res://scripts/game/save_game.gd").file_for("Base content test")
	err = main.load_game(path)
	await get_tree().process_frame
	await get_tree().process_frame
	check("…and loads, everyone and everything as it was", err == "" and main.world.survivors.map(func(s): return [s.sname, s.worn.size(), s.inventory.size()]) == kit,
		[err, kit])
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

	# gun mods, traps, brewing, power armour, recipes, stairs: each works with the game's own systems
	check("gun mods fit the base game's guns (a suppressor on the rifle; no scope on a pistol)", Gunmods.why_not({"id": "ar15"}, "suppressor") == ""
		and Gunmods.why_not({"id": "glock_19"}, "red_dot_sight") == "" and Gunmods.why_not({"id": "glock_19"}, "rifle_scope") != "")
	check("traps: a nailboard, caltrops and a bear trap can be set", ["board_trap", "caltrops", "beartrap"].all(func(i): return Devices.trap_for_item(i) != ""))
	check("beer wort ferments into beer in a vat", Supplies.brewable("brew_hb_beer").get("results", []).has("beer"))
	check("power armour: a suit and a helmet, to wear", Armor.is_armor("power_armor_plating_2") and Armor.is_armor("power_armor_helmet_basic"))
	var bad_c: Array = []
	for rid in Content.recipes:
		var r: Dictionary = Content.recipes[rid]
		for alt in r.get("components", []):
			for c in alt:
				if typeof(c) == TYPE_ARRAY and not Content.items.has(str(c[0])) and str(c.size() > 2 and c[2] == "LIST") != "true":
					bad_c.append([rid, c[0]])
	check("every recipe's components are things in the game", bad_c.is_empty(), bad_c)
	check("stairs: up, and mined down; a spiked pit; a metal wall", Content.constructions.has("constr_wood_stairs_up") and Content.constructions.has("constr_mine_downstair")
		and Content.constructions.has("constr_pit_spiked") and Content.constructions.has("constr_scrap_wall"))

	# river water, merged items, the storage tooltips, breaks
	var w7 = main.world
	var m7 = w7.map
	var s7 = w7.survivors[0]
	var rc: Vector2i = m7.nearest_passable(w7.base_center + Vector2i(10, 0))
	m7.set_ter(rc, "t_water_sh")
	check("a river or lake is a water source (untreated water)", Supplies.source_liquid(m7, rc) == Supplies.DIRTY)
	s7.inventory.append({"id": "jerrycan", "n": 1})
	s7.inventory.append({"id": "jerrycan", "n": 1, "liquid": {"id": Supplies.DIRTY, "n": 3}})
	main.hud.open_context(s7, rc)
	var fill_ok := false
	for i in main.hud._ctx.item_count:
		if main.hud._ctx.get_item_text(i).begins_with(tr("Fill containers with %s%s") % [Content.item_name(Supplies.DIRTY), ""]) and not main.hud._ctx.is_item_disabled(i):
			fill_ok = true
	main.hud._ctx.hide()
	check("right-clicking the river offers to fill the jerrycans", fill_ok)
	check("…and fills them, the part-full one too", load("res://scripts/game/jobs.gd").PourJob.fill_now(s7, rc, Supplies.DIRTY) >= 80
		and Supplies.liquid_count(s7.inventory, Supplies.DIRTY) >= 83)
	check("merged: one rope, one lighter, one screwdriver, one pistol, one field ration, one hunting knife",
		["rope_makeshift_30", "ref_lighter", "screwdriver_set", "m9", "m9mag", "mre_chicken_box", "knife_combat"].all(func(i): return not Content.items.has(i))
		and Content.recipes.values().any(func(r): return str(r.get("result", "")) == "rope_30"))
	var SM = load("res://scripts/ui/storage_menu.gd")
	var tips: Dictionary = SM.supply_tips(w7)
	check("the food tooltip: calories, non-perishables, spoilage, first to spoil", ["calories total", "non-perishables", "average spoilage", "starts spoiling in"].all(func(k): return tips.food.contains(Lang.t(k))), tips.food)
	check("the water tooltip: clean, untreated, other drinks, in litres", ["clean water", "water", "other beverages"].all(func(k): return tips.water.contains(Lang.t(k))) and tips.water.contains(" L"), tips.water)
	var det: Dictionary = SM.supply_details(w7)
	check("…counting the river water they carry", float(det.water_l) >= 20.0, det)
	main.hud.toggle_menu("Storage")
	await get_tree().process_frame
	await get_tree().process_frame
	var fc: RichTextLabel = main.hud.menu.forecast
	var tip_f := ""
	var tip_w := ""
	for x in range(0, int(fc.size.x), 8):
		var tt: String = fc.get_tooltip(Vector2(x, fc.size.y * 0.5))
		if tt.contains(Lang.t("calories total")):
			tip_f = tt
		if tt.contains(Lang.t("clean water")):
			tip_w = tt
	main.hud.toggle_menu("Storage")
	check("hovering Food and Water in the storage panel shows them", tip_f != "" and tip_w != "", [tip_f, tip_w])
	# nothing to do: a break, not standing about
	for sv in w7.survivors:
		sv.schedule = []
		for h in 24:
			sv.schedule.append("W")
	var on_break := 0
	Game.paused = false
	for i in 240:
		w7._tick(0.5)
		if i % 20 == 19:
			for sv in w7.survivors:
				if sv.job != null and sv.job.kind == "relax":
					on_break += 1
	check("survivors with nothing to do take a break", on_break > 0, on_break)
	var dd: Dictionary = Content.ter_info[Content.tidx("t_door_b")]
	check("a damaged door is still shut: it blocks the way, you can see through it", dd.move_cost == 0 and dd.flags.has("TRANSPARENT") and Content.looks_like("t_door_b") == "t_door_c", [dd.move_cost, Content.looks_like("t_door_b")])
	var Spw = load("res://scripts/game/spawns.gd")
	check("labs have their own monsters (GROUP_LAB); the wild has animals on trips", Content.monster_groups.has("GROUP_LAB")
		and ["field", "forest", "forest_thick", "forest_water"].all(func(o): return Content.monster_groups.has(str(Spw.oter_spawns(o).get("group", "")))))
	# Outpost 6's own settings name only its own content (Cataclysm's is
	# added by the CBN patch mod, with "extend")
	var tr_cfg: Dictionary = Content.o6.get("o6_traits", {}).get("default", {})
	var named: Array = []
	for k in ["effects", "blacklist", "starting_items"]:
		named.append_array(tr_cfg.get(k, {}).keys())
	check("the traits settings name only the base content's traits", named.all(func(t): return Content.mutations.has(t)), named.filter(func(t): return not Content.mutations.has(t)))
	var mx: Array = Content.o6.get("o6_map_extras", {}).get("default", {}).get("extras", {}).keys()
	check("…and the map extras settings its map extras", not mx.is_empty() and mx.all(func(t): return Content.map_extras.has(t)), mx.filter(func(t): return not Content.map_extras.has(t)))
	var bv: Array = Content.balance().get("npcs", {}).get("bandit_vehicles", {}).get("protos", [])
	check("…and the bandits' vehicles its vehicles", not bv.is_empty() and bv.all(func(v): return Content.vehicle_protos.has(v)), bv)
	# "extend" and "delete" on an o6_* setting
	var into := {"a": {"b": 1, "l": [1, 2]}, "c": 3}
	Content._o6_delete(into, {"c": true, "a": {"l": [1]}})
	Content._o6_extend(into, {"a": {"d": 4, "l": [5]}})
	check("an o6 setting can be added to (\"extend\") and taken from (\"delete\")", into == {"a": {"b": 1, "l": [2, 5], "d": 4}}, into)
	finish()
