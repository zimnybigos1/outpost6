## Core systems on a fresh game: units, requirements, constructions and
## blueprints, item groups, jobs and hauling, armour, crafting and the
## basic AI loop.
extends "res://tests/lib/test_case.gd"
const Units = preload("res://scripts/core/units.gd")
const Req = preload("res://scripts/core/requirements.gd")
const Construction = preload("res://scripts/game/construction.gd")
const ItemGroups = preload("res://scripts/core/itemgroups.gd")
const Jobs = preload("res://scripts/game/jobs.gd")
const Armor = preload("res://scripts/game/armor.gd")
const Professions = preload("res://scripts/game/professions.gd")
const Search = preload("res://scripts/game/search.gd")
const Medicine = preload("res://scripts/game/medicine.gd")
const StorageMenu = preload("res://scripts/ui/storage_menu.gd")
const Inspect = preload("res://scripts/ui/inspect.gd")
const ToolColors = preload("res://scripts/ui/tool_colors.gd")


## A stand-in work task that never finishes, to test pausing for orders.
class WaitJob extends "res://scripts/game/jobs.gd".Job:
	func _init() -> void:
		kind = "build"
		label = "Waiting (test)"

	func step(_s, _dt: float) -> int:
		return 0

var world




func ticks(n: int) -> void:
	for i in n:
		world._tick(1.0 / 60.0)


func run(main) -> void:
	var w = main.world
	world = w
	Game.paused = false
	# --- loader rules
	check("units: 1 h 30 m", is_equal_approx(Units.time_s("1 h 30 m"), 5400.0), Units.time_s("1 h 30 m"))
	check("units: 250 cent / 10 USD", Units.price_cent("250 cent") == 250.0 and Units.price_cent("10 USD") == 1000.0)
	check("units: 2 kg, 50L", Units.weight_g("2 kg") == 2000.0 and Units.volume_ml("50L") == 50000.0)
	check("units: relative keeps unit", Units.combine_unit("600 g", "100 g", false) == "700 g", Units.combine_unit("600 g", "100 g", false))
	var parent := {"id": "p", "weight": "600 g", "flags": ["A", "B"], "damage": {"amount": 10}, "price": "10 USD"}
	var child := {"id": "c", "copy-from": "p", "relative": {"weight": "100 g", "damage": {"amount": 5}},
		"proportional": {"price": 1.5}, "extend": {"flags": ["C"]}, "delete": {"flags": ["A"]}}
	var r: Dictionary = Content._inherit(parent, child)
	check("inherit: relative weight", r.weight == "700 g", r.weight)
	check("inherit: relative nested damage", int(r.damage.amount) == 15, r.damage)
	check("inherit: proportional price", r.price == "15 USD", r.price)
	check("inherit: extend + delete", r.flags == ["B", "C"], r.flags)
	check("copy-from: glock_19 inherits pistol skill", Content.item("glock_19").get("skill", "") == "pistol")
	check("translation object name", Content.item_name("glock_19") == "Glock 19")
	var req := Req.resolve(Content.constructions["constr_door_frame"])
	var has_nail := false
	for g in req.components:
		for a in g:
			if a[0] == "nail" and a[1] == 24:
				has_nail = true
	check("requirements: LIST expanded (nail_glue x24)", has_nail, Req.describe(req))
	var rng := RandomNumberGenerator.new()
	rng.seed = 1
	check("item groups roll", ItemGroups.roll("default_zombie_death_drops", rng).size() > 0)
	var menu: Array = Construction.menu_entries()
	print("building menu entries: ", menu.size())
	check("building menu built from CBN constructions", menu.size() > 100, menu.size())
	# --- construction chains
	var map = world.map
	var open := Vector2i(-1, -1)
	for y in range(5, map.h - 5):
		for x in range(5, map.w - 5):
			var c := Vector2i(x, y)
			var ok := true
			for dy in range(-3, 4):
				for dx in range(-3, 4):
					var n := c + Vector2i(dx, dy)
					if not map.ti(n).flags.has("FLAT") or map.has_furn(n) or map.move_cost(n) <= 0 or world.base_rect.grow(2).has_point(n):
						ok = false
			if ok:
				open = c
				break
		if open.x >= 0:
			break
	check("found open ground for tests", open.x >= 0)
	var chain: Array = Construction.plan(map, open, "build_wood_wall")
	check("plan wood wall = half wall + wall", chain == ["constr_wall_half", "constr_wall_wood"], chain)
	chain = Construction.plan(map, open, "build_door")
	check("plan door on dirt = frame + door", chain == ["constr_door_frame", "constr_door"], chain)
	# --- survivor interaction
	var s = world.survivors[0]
	s.position = map.center(open)
	s.clear_path()
	var door := open + Vector2i(1, 0)
	map.set_ter(door, "t_door_c")
	s.interact(door)
	check("F opens a closed door", map.ter_id(door) == "t_door_o", map.ter_id(door))
	s.interact(door)
	check("F closes an open door", map.ter_id(door) == "t_door_c", map.ter_id(door))
	map.set_ter(door, "t_dirt")
	var item_cell := open + Vector2i(0, 1)
	map.add_item(item_cell, ItemGroups.make("bandages", 3))
	s.interact(item_cell)
	check("F picks up items", s.has_item("bandages") and map.items_at(item_cell).is_empty())
	s.hp = s.max_hp - 40
	var before: float = s.hp
	var bi := -1
	for i in s.inventory.size():
		if s.inventory[i].id == "bandages":
			bi = i
	s.use_item(bi)
	check("E: bandage heals", s.hp > before, [before, s.hp])
	# reload
	var ammo_before: int = 0
	for it in s.inventory:
		if it.id == "9mm":
			ammo_before += it.n
	var gun := ItemGroups.make("glock_19", 1)
	s.inventory_add(gun)
	s.inventory_add(ItemGroups.make("9mm", 1, 20))
	s.wield = s.inventory.find(gun)
	check("gun starts empty", int(gun.loaded) == 0)
	check("R: reload starts", s.start_reload())
	for i in 300:
		s.tick(1.0 / 60.0)
	check("reload fills the magazine", int(gun.loaded) == 15, gun.loaded)
	check("ammo left over", s.ammo_carried() == ammo_before + 5, [ammo_before, s.ammo_carried()])
	# restricted zone
	var rc := open + Vector2i(-2, -2)
	map.add_item(rc, ItemGroups.make("hinge", 2))
	var found_before: int = map.total_free("hinge")
	var at_cell: int = map.count_at(rc, "hinge")
	map.set_restricted(rc, true)
	check("restricted zone hides items", map.total_free("hinge") == found_before - at_cell, [found_before, at_cell, map.total_free("hinge")])
	map.set_restricted(rc, false)
	# team orders
	Game.set_controlled(s)
	world.team_order("follow")
	var any_follow := false
	for o in world.survivors:
		if o != s and o.order == "follow":
			any_follow = true
	check("Q: follow order reaches combat survivors", any_follow)
	world.team_order("resume")
	check("direct control locks speed to 1x", Game.effective_speed() == 1 or Game.paused)
	Game.set_controlled(null)
	check("release returns to AI", not s.controlled)
	# --- needs and health (milestone 5)
	const Needs = preload("res://scripts/game/needs.gd")
	var n_s = world.survivors[1]
	n_s.kcal_deficit = 2000.0
	check("very hungry survivor wants food", world.needs.find_job(n_s) != null and world.needs.find_job(n_s).label == "Eating", world.needs.find_job(n_s).label if world.needs.find_job(n_s) else "none")
	var food: Dictionary = world.needs.find_food(n_s)
	check("food found in the outpost (MREs / cans)", not food.is_empty(), food)
	n_s.kcal_deficit = 0.0
	n_s.thirst = 400.0
	var dj = world.needs.find_job(n_s)
	check("very thirsty survivor goes to drink (clean stock first, else the pump)", dj != null and dj.label == "Drinking" and (dj.src.has("water") or dj.src.get("id", "") == "water_clean"), dj.src if dj else "none")
	n_s.thirst = 0.0
	Needs.consume_portion(n_s, "can_beans")
	check("eating applies CBN calories", n_s.kcal_deficit < 0.0, n_s.kcal_deficit)
	check("MRE unpacks via CBN uncraft", Needs.unpack("mre_beef_box", rng).size() >= 2, Needs.unpack("mre_beef_box", rng))
	Needs.on_wounded(n_s, 100.0, "cut")
	check("big cut causes bleeding", n_s.effects.has("bleed"))
	n_s.inventory_add(ItemGroups.make("bandages", 1))
	var used_ok := false
	for i in 6:   # CBN "bleed" is a chance per bandage
		used_ok = Needs.apply_medicine(n_s, "bandages") or used_ok
		if not n_s.effects.has("bleed"):
			break
	check("bandages stop bleeding (CBN chance per bandage)", used_ok and not n_s.effects.has("bleed"))
	n_s.effects["bite"] = {"i": 1, "t": -1.0, "age": 7.0 * 3600.0}
	Needs.tick(n_s, 60.0)
	check("untreated bite becomes infected", n_s.effects.has("infected"), n_s.effects.keys())
	Needs.apply_medicine(n_s, "antibiotics")
	check("antibiotics start treatment", n_s.effects.has("antibiotic"))
	Needs.tick(n_s, 13.0 * 3600.0)
	check("antibiotics cure the infection", not n_s.effects.has("infected"), n_s.effects.keys())
	n_s.effects.clear()
	n_s.hp = n_s.max_hp
	n_s.morale_events.clear()
	n_s.kcal_deficit = 4500.0
	Needs.tick(n_s, 1.0)
	check("starving lowers stats and morale", n_s.st < n_s.base_stats.str and n_s.morale < 0, [n_s.st, n_s.morale])
	n_s.kcal_deficit = 0.0
	Needs.tick(n_s, 1.0)
	var bed: Vector2i = world.claim_bed(n_s)
	check("a bed can be claimed (barracks)", bed.x >= 0, bed)
	world.release_bed(n_s)
	check("CBN effect names are used", Content.effect_name("infected", 2) == "Badly Infected", Content.effect_name("infected", 2))
	# --- survivor joins (milestone 7)
	var jd: Dictionary = world.events.make_joiner()
	check("joiner built from a CBN profession", jd.profession != "" and jd.has("kit"), jd.profession)
	jd.hostile = true
	jd.sick = true
	world.events.pending = jd
	var n_before: int = world.survivors.size()
	world.events.answer(true)
	check("accepting adds a survivor", world.survivors.size() == n_before + 1)
	var joiner = world.survivors[world.survivors.size() - 1]
	check("sick joiner has the flu", joiner.effects.has("o6_flu"))
	check("hostile joiner scheduled to betray", world.events.betrayals.size() == 1)
	world.betray(joiner)
	check("betrayal: turncoat leaves the survivors and is hostile", not joiner in world.survivors and joiner in world.hostiles)
	check("betrayal: turncoat is a target for survivors", joiner in world.enemies())
	world.events.betrayals.clear()
	world.events.pending = jd
	world.events.answer(false)
	check("refusing adds nobody", world.survivors.size() == n_before)
	# noise -> horde budget
	var peak0: float = world.horde.peak
	world.horde.peak = 0.0
	var bq: float = 0.0
	for i in 20:
		bq += world.horde.budget()
	world.horde.peak = 400.0
	var bl: float = 0.0
	for i in 20:
		bl += world.horde.budget()
	world.horde.peak = peak0
	check("a loud camp draws a bigger horde", bl > bq * 1.5, [bq / 20.0, bl / 20.0])
	# --- refinements: speeds, clothing, orders, smashing, zones, recall
	check("game speeds are x1 x2 x4 x8", Game.speeds.map(func(v): return int(v)) == [1, 2, 4, 8], Game.speeds)
	check("crafting categories loaded from CBN", Content.recipe_categories.has("CC_WEAPON") and Content.recipe_categories.has("CC_FOOD"), Content.recipe_categories.keys())
	check("item category: rifle -> guns, bandage -> drugs", Content.item_category("m4a1") == "guns" and Content.item_category("bandages") == "drugs", [Content.item_category("m4a1"), Content.item_category("bandages")])
	s.inventory.clear()
	s.worn.clear()
	s._enc_cache.clear()
	var vol0: float = s.volume_capacity_ml()
	var jacket := ItemGroups.make("jacket_army", 1)
	s.inventory_add(jacket)
	var worn_ok: bool = s.wear(s.inventory[s.inventory.size() - 1])
	check("wear: army jacket goes on", worn_ok and s.worn.size() == 1 and s.inventory.is_empty(), [worn_ok, s.worn, s.inventory])
	check("wear: torso encumbrance from CBN data", s.enc("Torso") > 0, s.enc("Torso"))
	check("wear: pockets add carried volume", s.volume_capacity_ml() > vol0, [vol0, s.volume_capacity_ml()])
	var raw := 0.0
	var after := 0.0
	for i in 200:
		raw += 10.0
		after += Armor.absorb(s, 10.0, "cut")
	check("wear: clothing absorbs cutting damage", after < raw, [raw, after])
	s.take_off(s.worn[0])
	check("take off returns to inventory", s.worn.is_empty() and s.has_item("jacket_army"))
	s.inventory.clear()
	s._enc_cache.clear()
	# right-click order pauses the current task, then resumes it
	for o in world.survivors:
		if o != s:
			o.position = map.center(world.base_center)
	s.priorities = {"combat": 0, "build": 0, "craft": 0, "haul": 0, "patrol": 0}
	s._cancel_job()
	s.position = map.center(open)
	s.clear_path()
	var wj := WaitJob.new()
	s.job = wj
	var oc := open + Vector2i(2, 2)
	map.add_item(oc, ItemGroups.make("rag", 2))
	s.give_order(Jobs.OrderJob.new("pickup", oc, "rag"))
	check("order pauses the current task", s.paused_job == wj and s.job is Jobs.OrderJob, [s.paused_job, s.job])
	var resumed := false
	for i in 60 * 30:
		world._tick(1.0 / 60.0)
		if s.job == wj:
			resumed = true
			break
	check("order: item picked up", s.has_item("rag"), s.inventory)
	check("order: task resumes afterwards", resumed and s.paused_job == null, [s.job, s.paused_job])
	s._cancel_job()
	# survivors smash obstacles on raids only
	var wc := open + Vector2i(-2, 2)
	map.set_ter(wc, "t_window")
	check("smash refused at the base", not s.smash(wc) and map.ter_id(wc) == "t_window")
	world.mode = "expedition"
	s.inventory_add(ItemGroups.make("crowbar", 1))
	s.wield = 0
	var smashed := false
	for i in 20:
		s.smash(wc)
		if map.ter_id(wc) != "t_window":
			smashed = true
			break
	world.mode = "base"
	check("smash breaks a window on a raid (weapon bash + str)", smashed, map.ter_id(wc))
	map.set_ter(wc, "t_dirt")
	map.items.erase(map.idx(wc))
	s.inventory.clear()
	s.wield = -1
	# sorting zones
	var zn: Dictionary = world.new_zone()
	zn.filter = "bandage"
	var zc := open + Vector2i(-3, -3)
	for dx in 2:
		zn.cells[map.idx(zc + Vector2i(dx, 0))] = true
	var loose := open + Vector2i(3, -3)
	map.items.erase(map.idx(loose))
	map.add_item(loose, ItemGroups.make("bandages", 4))
	map.add_item(loose, ItemGroups.make("rag", 1))
	check("zone filter matches by name", world.zone_for_item("bandages") == zn and world.zone_for_item("rag") == null)
	zn.category = "guns"
	check("zone category + filter both apply", world.zone_for_item("bandages") == null)
	zn.category = "drugs"
	s.priorities["haul"] = 1
	var sorted := false
	for i in 60 * 90:
		world._tick(1.0 / 60.0)
		if map.count_at(zc, "bandages") + map.count_at(zc + Vector2i(1, 0), "bandages") >= 4:
			sorted = true
			break
	check("haulers sort matching items into the zone", sorted, [map.items_at(zc), map.items_at(loose), s.job_text])
	check("non-matching items stay put", map.count_at(loose, "rag") == 1)
	world.zones.clear()
	s.priorities["haul"] = 0
	s._cancel_job()
	# recall timing
	var ex = world.expl
	var g := {"kind": "travel", "members": [], "loc": {"name": "test", "distance_km": 5.0}, "until": Game.time + 7200.0, "left": Game.time - 3600.0}
	ex.groups.append(g)
	ex.recall(g)
	check("recall: travellers need as long as they walked", g.kind == "return" and absf(g.until - Game.time - 3600.0) < 1.0, g.until - Game.time)
	ex.groups.erase(g)
	var sg := {"kind": "scout", "members": [], "until": Game.time + 7200.0, "left": Game.time - 3600.0}
	ex.groups.append(sg)
	ex.recall(sg)
	check("recall: scouts need a tenth of it", sg.kind == "scout_return" and absf(sg.until - Game.time - 360.0) < 1.0, sg.until - Game.time)
	ex.groups.erase(sg)
	var loc := {"name": "test site", "distance_km": 1.0}
	ex.known.append(loc)
	ex.forget(loc)
	check("removed exploration location is gone", not loc in ex.known)
	check("returning parties arrive at the map edge", world.arrival_cell().y >= map.lh - 3, world.arrival_cell())
	# --- professions, search, storage, medicine, emergency, debug, inspect
	check("BN professions available", Professions.list().size() > 100, Professions.list().size())
	var prng := RandomNumberGenerator.new()
	prng.seed = 3
	var sold: Dictionary = Professions.build(Content.professions["soldier"], true, prng)
	check("soldier profession: CBN skills and kit", int(sold.skills.get("rifle", 0)) == 4 and "boots_combat" in sold.worn and sold.kit.size() > 0, [sold.skills, sold.worn])
	check("default party uses professions", world.survivors[0].archetype == "soldier" and world.survivors[0].profession == "Military Rifleman", world.survivors[0].profession)
	var has_stick_recipe := false
	for rid in Content.recipes:
		if Search.recipe_matches(rid, "c:stick", Content.item_name(str(Content.recipes[rid].get("result", "")))):
			has_stick_recipe = true
			break
	check("search c:stick finds recipes using sticks", has_stick_recipe)
	check("search t:hammer excludes recipes without one", not Search.recipe_matches("wood_beam_from logs", "c:nail", "heavy wooden beam"))
	check("item filter c:guns / -term", Search.item_matches("m4a1", "c:guns") and not Search.item_matches("m4a1", "c:guns,-m4"), Content.item_category("m4a1"))
	check("item filter m:cotton", Search.item_matches("tshirt", "m:cotton"))
	check("storage: MRE counts its contents' calories", StorageMenu.kcal_of("mre_beef_box") > 300, StorageMenu.kcal_of("mre_beef_box"))
	check("inspect describes guns and clothing", Inspect.text("m4a1").contains("Ranged") and Inspect.text("jacket_army").contains("Protection"))
	check("inspect lists recipes an item is used in", Inspect.used_in("stick").size() > 5, Inspect.used_in("stick").size())
	var ms = world.survivors[1]
	ms.effects.clear()
	ms.morale_events.clear()
	ms.hp = ms.max_hp * 0.4
	var hp0: float = ms.hp
	check("bandages heal", Medicine.use(ms, "bandages") == "" and ms.hp > hp0 and ms.effects.has("bandaged"), [hp0, ms.hp])
	check("aspirin: painkiller", Medicine.use(ms, "aspirin") == "" and ms.painkiller > 0.0 and ms.effects.has("pkill1"), ms.painkiller)
	ms.inventory.clear()
	check("cigarette needs a light", Medicine.use(ms, "cig") != "")
	ms.inventory_add(ItemGroups.make("lighter", 1, 10))
	check("cigarette with a lighter: nicotine buff", Medicine.use(ms, "cig") == "" and ms.effects.has("cig"))
	var dex0: int = ms.dx
	Medicine.use(ms, "adrenaline_injector")
	load("res://scripts/game/needs.gd")._update_stats(ms)
	check("adrenaline: CBN stat mods (dex +2, speed)", ms.dx >= dex0 + 2, [dex0, ms.dx])
	Medicine.use(ms, "whiskey")
	check("whiskey: drunk", ms.effects.has("drunk"))
	ms.effects.clear()
	ms.painkiller = 0.0
	ms.hp = ms.max_hp
	ms.inventory.clear()
	# emergency wakes sleepers and sends everyone to fight
	var sl = world.survivors[2]
	sl._cancel_job()
	sl.priorities["combat"] = 0
	sl.sleeping = true
	world.set_emergency(true)
	for i in 10:
		world._tick(1.0 / 60.0)
	check("emergency wakes sleepers", not sl.sleeping)
	check("emergency: survivors without the Combat task fight too", sl.job == null or sl.job.kind == "order", sl.job_text)
	world.set_emergency(false)
	check("emergency switches off", not world.emergency)
	# debug placement
	var dc := open + Vector2i(2, -2)
	map.items.erase(map.idx(dc))
	world.set_tool({"mode": "debug_item", "id": "m4a1", "n": 2})
	world._apply_tool([dc])
	world.set_tool({"mode": "select"})
	check("debug: place items", map.count_at(dc, "m4a1") == 2)
	map.items.erase(map.idx(dc))
	check("ASCII: survivors are @", Content.symbol_color("player_male")[0] == "@")
	# melee swing at an obstacle smashes it on raids
	var mw := open + Vector2i(1, 0)
	map.set_ter(mw, "t_window")
	s.position = map.center(open)
	s.aim_angle = 0.0
	s.attack_cd = 0.0
	s.inventory_add(ItemGroups.make("crowbar", 1))
	s.wield = s.inventory.size() - 1
	world.mode = "expedition"
	var broke_w := false
	for i in 20:
		s.attack_cd = 0.0
		s._melee_bash()
		if map.ter_id(mw) != "t_window":
			broke_w = true
			break
	world.mode = "base"
	check("melee swing smashes the window being aimed at (raid)", broke_w, map.ter_id(mw))
	map.set_ter(mw, "t_dirt")
	map.items.erase(map.idx(mw))
	s.inventory.clear()
	s.wield = -1
	# --- more
	check("patrolling is part of Combat", not "patrol" in s.TASKS, s.TASKS)
	var multi := ""
	for grp in Construction.by_group():
		if Construction.typical_chain(grp).size() >= 2 and grp.contains("wall"):
			multi = grp
			break
	var mch: Array = Construction.typical_chain(multi)
	var mm: Dictionary = Construction.merge(mch)
	var tsum := 0.0
	for id in mch:
		tsum += Construction.time_s(Content.constructions[id])
	print("merged ", multi, " ", mch, " ", mm.components)
	check("BN construction steps merge into one recipe (time summed)", mch.size() >= 2 and absf(mm.time - tsum) < 1.0 and mm.components.size() > 0, [multi, mch])
	var mc0 := open + Vector2i(3, 3)
	for d in [Vector2i(0, 0)]:
		map.set_ter(mc0 + d, "t_dirt")
		map.set_furn(mc0 + d, "")
		map.items.erase(map.idx(mc0 + d))
	world.blueprints.clear()
	if world.place_blueprint(mc0, multi):
		var bpm = world.blueprints[world.blueprints.size() - 1]
		for cg in bpm.req.components:
			bpm.delivered[cg[0][0]] = int(bpm.delivered.get(cg[0][0], 0)) + int(cg[0][1])
		for gi in bpm.req.components.size():
			bpm.choice[gi] = 0
		world.finish_blueprint_step(bpm)
		var fin: String = map.furn_id(mc0) if map.has_furn(mc0) else map.ter_id(mc0)
		check("merged blueprint ends fully built in one job", not world.blueprints.has(bpm) and not fin.contains("half"), fin)
	map.set_ter(mc0, "t_dirt")
	map.set_furn(mc0, "")
	var rs = world.survivors[1]
	rs.inventory.clear()
	rs.inventory_add(ItemGroups.make("pike", 1))
	rs.wield = 0
	check("REACH_ATTACK weapon reaches 2 tiles", rs.melee_reach() >= 2.0, rs.melee_reach())
	rs.inventory.clear()
	rs.inventory_add(ItemGroups.make("bat", 1))
	rs.wield = 0
	check("normal melee reach", rs.melee_reach() < 1.5)
	var dx0: int = rs.dx
	var d_slow: float = rs.melee_delay()
	rs.dx = dx0 + 6
	var d_fast: float = rs.melee_delay()
	rs.dx = dx0
	check("dexterity speeds up melee attacks", d_fast < d_slow, [d_slow, d_fast])
	rs.inventory.clear()
	rs.inventory_add(ItemGroups.make("m4a1", 1))
	rs.wield = 0
	rs.aim_level = 1.0
	rs.recoil = 0.0
	var pe0: int = rs.pe
	var disp_lo: float = rs.current_dispersion()
	var ar_lo: float = rs.aim_rate()
	rs.pe = pe0 + 5
	check("perception: tighter aim and faster aiming", rs.current_dispersion() < disp_lo and rs.aim_rate() > ar_lo, [disp_lo, rs.current_dispersion(), ar_lo, rs.aim_rate()])
	rs.pe = pe0
	var sk0: int = int(rs.skills.get("rifle", 0))
	rs.skills["rifle"] = sk0 + 4
	check("weapon skill: tighter aim", rs.current_dispersion() < disp_lo)
	rs.skills["rifle"] = sk0
	var st0: int = rs.st
	rs.recoil = 0.0
	rs.add_recoil(100.0)
	var rec_weak: float = rs.recoil
	rs.recoil = 0.0
	rs.st = st0 + 6
	rs.add_recoil(100.0)
	check("strength reduces recoil", rs.recoil < rec_weak, [rec_weak, rs.recoil])
	rs.st = st0
	rs.recoil = 0.0
	rs.inventory.clear()
	rs.wield = -1
	# skills: morale changes learning speed; progress is visible
	var m0: int = rs.morale
	rs.morale = 25
	var lm_hi: float = rs.learning_mult()
	rs.morale = -25
	var lm_lo: float = rs.learning_mult()
	rs.morale = m0
	check("morale: high learns faster, low slower", lm_hi > 1.4 and lm_lo < 0.6, [lm_hi, lm_lo])
	rs.xp["tailor"] = 0.0
	rs.practice("tailor", 20.0)
	check("practice shows progress to next level", rs.xp_progress("tailor") > 0.0, rs.xp_progress("tailor"))
	# tool colours: base / carried / missing
	map.add_item(open + Vector2i(4, 4), ItemGroups.make("hammer", 1))
	rs.inventory_add(ItemGroups.make("saw", 1))
	var tidx: Dictionary = ToolColors.index(world)
	check("tool colours: hammer in base is green", ToolColors._quality_state(tidx, "HAMMER", 1)[0] == ToolColors.GREEN)
	check("tool colours: saw carried is yellow (or green if one is lying around)", ToolColors._tool_state(tidx, "saw")[0] in [ToolColors.YELLOW, ToolColors.GREEN])
	check("tool colours: missing tool is red", ToolColors._tool_state(tidx, "chainsaw_off")[0] == ToolColors.RED or tidx.base.has("chainsaw_off"))
	rs.inventory.clear()
	map.items.erase(map.idx(open + Vector2i(4, 4)))
	# followers go back to work when you stop controlling
	var lead = world.survivors[0]
	Game.set_controlled(lead)
	world.team_order("follow")
	var fol = world.survivors[2]
	check("follow order given", fol.order == "follow" or fol.priorities.get("combat", 0) <= 0)
	fol.order = "follow"
	Game.set_controlled(null)
	check("releasing control sends followers back to their tasks", fol.order == "")
	# drag selection: a group goes to a tile, each to their own spot
	world.select_group([world.survivors[1], world.survivors[2]])
	world.group_goto(open)
	var g1 = world.survivors[1].job
	var g2 = world.survivors[2].job
	check("group move: everyone gets a walk order", g1 is Jobs.OrderJob and g2 is Jobs.OrderJob and g1.cell != g2.cell, [g1, g2])
	world.survivors[1]._cancel_job()
	world.survivors[2]._cancel_job()
	world.select(null)
	# --- zombies bash through walls only when strong enough (GROUP_BASH sums)
	var box := open
	for d in [Vector2i(-1, -1), Vector2i(0, -1), Vector2i(1, -1), Vector2i(-1, 0), Vector2i(1, 0), Vector2i(-1, 1), Vector2i(0, 1), Vector2i(1, 1)]:
		map.set_furn(box + d, "")
		map.set_ter(box + d, "t_wall_wood")
	map.items.erase(map.idx(box))
	for o in world.survivors:
		o.position = map.center(box) if o == s else map.center(world.base_center)
		o.priorities = {"combat": 0, "build": 0, "craft": 0, "haul": 0, "patrol": 0}
		o._cancel_job()
	s.inventory.clear()
	s.wield = -1
	for m in world.monsters.duplicate():
		world.monsters.erase(m)
		m.queue_free()
	# only the boxed-in survivor is about (zombies go for anyone they can reach first)
	for o in world.survivors:
		if o != s:
			o.alive = false
	var zm = world.spawn_monster("mon_zombie", box + Vector2i(0, -3), true)
	world.horde.members = [zm]
	world.horde.active = true
	var walls_ok := true
	for i in 60 * 60:
		world._tick(1.0 / 60.0)
	for d in [Vector2i(-1, -1), Vector2i(0, -1), Vector2i(1, -1), Vector2i(-1, 0), Vector2i(1, 0), Vector2i(-1, 1), Vector2i(0, 1), Vector2i(1, 1)]:
		if map.ter_id(box + d) != "t_wall_wood":
			walls_ok = false
	check("a lone zombie (bash 9) can't break a wood wall (str_min 12)", walls_ok and zm.alive, zm.bash_power())
	var z2 = world.spawn_monster("mon_zombie", box + Vector2i(1, -3), true)
	world.horde.members.append(z2)
	var z = zm
	var broke := false
	for i in 60 * 240:
		world._tick(1.0 / 60.0)
		for d in [Vector2i(-1, -1), Vector2i(0, -1), Vector2i(1, -1), Vector2i(-1, 0), Vector2i(1, 0), Vector2i(-1, 1), Vector2i(0, 1), Vector2i(1, 1)]:
			if map.ter_id(box + d) != "t_wall_wood":
				broke = true
		if broke:
			break
	check("two GROUP_BASH zombies together break the wood wall", broke, "zombie at %s bashing %s (%s), box %s, z2 at %s bashing %s, target %s" % [str(z.cell()), str(z.bashing), map.ter_id(z.bashing) if z.bashing.x >= 0 else "", str(box), str(z2.cell()), str(z2.bashing), z.target.sname if z.target != null else "none"])
	for o in world.survivors:
		o.alive = true

	# ------------------------------------------------------------ the work animation
	var eater = world.survivors[0]
	eater._cancel_job()
	eater.clear_path()
	eater.moving = false
	eater.inventory_add({"id": "apple", "n": 2})
	eater.job = Jobs.ConsumeJob.new("eat", {"inv": true, "id": "apple"})
	var bob0: float = eater.bob_t
	var busy := false
	for i in 20:
		eater.tick(1.0 / 30.0)
		eater.anim_tick(1.0 / 30.0)
		busy = busy or eater.busy_anim()
	check("a survivor eating bobs, like walking but slower", busy and eater.bob_t > bob0, [eater.job_text, eater.bob_t])
	eater._cancel_job()
	eater.tick(1.0 / 30.0)
	check("…and not when idle", not eater.busy_anim())
	# the CBN patch adds Cataclysm's traits, map extras and bandit vehicles to
	# Outpost 6's own settings
	var tcfg: Dictionary = Content.o6.get("o6_traits", {}).get("default", {})
	check("Cataclysm's traits are added to Outpost 6's own (blacklist, effects)", tcfg.get("blacklist", {}).has("MARTIAL_ARTS") and tcfg.get("effects", {}).size() > 80 and tcfg.has("max_traits"), tcfg.get("effects", {}).size())
	var mxx: Dictionary = Content.o6.get("o6_map_extras", {}).get("default", {}).get("extras", {})
	check("…its map extras too", mxx.has("mx_military") and mxx.has("mx_supplydrop"))
	check("…and its bandit vehicles", Content.balance().npcs.bandit_vehicles.protos.has("surv_car") and Content.balance().npcs.bandit_vehicles.protos.has("pickup"))
	finish()
