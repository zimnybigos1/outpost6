## End-to-end flows: building a blueprint start to finish (light needed),
## crafting, survivor counts and other whole-game paths.
## suites: core cbn (the checks marked "if cbn()" are on Cataclysm's own content)
extends "res://tests/lib/test_case.gd"
const Fire = preload("res://scripts/game/fire.gd")
const Supplies = preload("res://scripts/game/supplies.gd")
const Jobs = preload("res://scripts/game/jobs.gd")
const IG = preload("res://scripts/core/itemgroups.gd")
const Lighting = preload("res://scripts/world/lighting.gd")
var world
var map




func ticks(n: int, dt: float = 1.0 / 30.0) -> void:
	for i in n:
		world._tick(dt)
		if i % 30 == 0:
			await get_tree().process_frame


func set_hour(h: float) -> void:
	var add := h - Game.hour_of_day()
	if add < 0.0:
		add += 24.0
	Game.time += add * 3600.0
	world.horde.next_time = Game.time + 1e9
	world.lighting.mark_dirty()
	world.lighting.tick(1.0)


func clear(o: Vector2i, r: int) -> void:
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			var c := o + Vector2i(dx, dy)
			map.set_ter(c, "t_dirt")
			map.set_furn(c, "")
			map.items.erase(map.idx(c))
	world.on_tile_rebuilt(o)


func count_near(o: Vector2i, r: int, id: String) -> int:
	var n := 0
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			n += map.count_at(o + Vector2i(dx, dy), id)
	return n


func run(main) -> void:
	world = main.world
	map = world.map
	world.horde.next_time = Game.time + 1e9
	var s = world.survivors[0]
	for sv in world.survivors:
		sv.priorities = {"combat": 0, "build": 0, "craft": 0, "haul": 0}
		sv._cancel_job()
		sv.kcal_deficit = 0.0
		sv.thirst = 0.0
	for m in world.monsters.duplicate():
		m.hp = 0.0
		m.die()
	# keep the others out of the way
	for sv in world.survivors.slice(1):
		sv.position = map.center(world.base_center)
	# ------------------------------------------------ boil water at a fire
	set_hour(12.0)
	var o: Vector2i = world.base_center + Vector2i(-6, 6)
	o = map.nearest_passable(o)
	clear(o, 4)
	map.set_furn(o, "f_fireplace")
	map.add_item(o, IG.make("log", 4))
	Fire.ignite(world, o)
	map.set_furn(o + Vector2i(2, 0), "f_workbench")
	world.on_tile_rebuilt(o + Vector2i(2, 0))
	var wc := o + Vector2i(0, 2)
	map.add_item(wc, {"id": "bottle_plastic", "n": 2})
	map.add_item(wc, {"id": "water", "n": 4})
	map.add_item(o + Vector2i(1, 2), IG.make("pot", 1))
	await get_tree().process_frame
	check("dirty water sits in its bottles", map.count_at(wc, "water") == 4, map.items_at(wc))
	var rid := ""
	for k in Content.recipes:
		if str(Content.recipes[k].get("result", "")) == "water_clean" and not Content.recipes[k].has("id_suffix"):
			rid = k
	check("CBN boil-water recipe found", rid != "", rid)
	check("burning fireplace gives the fire tool at the bench", "fire" in world._pseudo_near(o + Vector2i(2, 0)), world._pseudo_near(o + Vector2i(2, 0)))
	check("survivor can craft clean water here", world.jobs.can_craft(s, Content.recipes[rid]))
	var spills := []
	map.spilled.connect(func(c, id, n): spills.append([c, id, n]))
	var b := Jobs.Batch.new()
	b.recipe_id = rid
	b.mode = "count"
	b.target = 2
	world.batches.append(b)
	s.position = map.center(o + Vector2i(3, 2))
	s.schedule = []
	for h in 24:
		s.schedule.append("W")
	s._cancel_job()
	s.priorities["craft"] = 1
	var done := false
	for i in 40:
		await ticks(60)
		if i % 8 == 0 and s.job != null:
			print("  craft: ", s.job.label, " phase ", s.job.phase, " pos ", s.cell(), " work ", s.job.get("work"), " bench ", s.job.get("bench"), " stand ", s.job.get("stand"), " staged ", s.job.get("staged"))
		if b.done >= 2:
			done = true
			break
	print("  batch status: ", b.status, " done ", b.done, " job ", s.job_text)
	var fb: Dictionary = world.find_bench(s.cell())
	print("  bench ", fb, " my bench ", o + Vector2i(2, 0), " benches ", world.benches.map(func(x): return x.cell), " burning ", Fire.burning(world, o), " pseudo ", world.bench_pseudo_tools(fb.cell), " light ", world.work_light_ok(s, fb.cell), " can ", world.jobs.can_craft(s, Content.recipes[rid]), " water ", map.total_free("water"), " pos ", s.cell())
	check("boiling water completes", done, [b.status, b.done, s.job_text])
	await get_tree().process_frame
	var clean: int = count_near(o, 4, "water_clean") + s.inventory.filter(func(x): return x.id == "water_clean").reduce(func(a, x): return a + x.n, 0)
	check("clean water ends up in bottles near the bench", clean >= 2, [clean, spills])
	check("nothing spilled while boiling", spills.is_empty(), spills)
	s.priorities["craft"] = 0
	world.batches.erase(b)
	s._cancel_job()
	Fire.extinguish(world, o)
	# ------------------------------------------------ building in the dark
	var bo: Vector2i = map.nearest_passable(world.base_rect.end + Vector2i(14, 14))
	clear(bo, 5)
	set_hour(1.0)
	check("open ground at night is too dark to work", not world.work_light_ok(s, bo), world.light_at(bo))
	world.blueprints.clear()
	var grp := ""
	for e in load("res://scripts/game/construction.gd").menu_entries():
		if e.name.to_lower().contains("wooden") or true:
			grp = e.group
			if grp.contains("palisade") or grp.contains("fence") or grp.contains("wall_log"):
				break
	var placed: bool = world.place_blueprint(bo, grp)
	if cbn():   # (Cataclysm's own content)
		check("blueprint placed (%s)" % grp, placed)
	if placed:
		var bp = world.blueprints[world.blueprints.size() - 1]
		for cg in bp.req.components:
			bp.delivered[cg[0][0]] = int(bp.delivered.get(cg[0][0], 0)) + int(cg[0][1])
		for gi in bp.req.components.size():
			bp.choice[gi] = 0
		s.inventory = s.inventory.filter(func(x): return Lighting.item_lum_on(x) < 20.0)
		for q in ["hammer", "saw", "shovel", "axe", "screwdriver", "crowbar"]:
			if Content.items.has(q):
				s.inventory_add(IG.make(q, 1))
		s.position = map.center(bo + Vector2i(2, 0))
		s.fatigue = 0.0
		s.schedule = []
		for h in 24:
			s.schedule.append("W")
		s.sleeping = false
		for rs in bp.skills():
			s.skills[str(rs[0])] = 10
		s._cancel_job()
		s.priorities["build"] = 1
		await ticks(600)
		check("no building in the dark without a light", world.blueprints.has(bp) and s.job_text != "Building", s.job_text)
		var fl: Dictionary = IG.make("flashlight", 1)
		fl["loaded"] = 100   # (a charged cell in it: a flat flashlight gives no light)
		s.inventory_add(fl)
		check("a flashlight that's off is no help", not world.work_light_ok(s, bo))
		fl = s.inventory.filter(func(x): return x.id == "flashlight")[0]
		fl.id = "flashlight_on"   # (switched on)
		check("a carried flashlight, switched on, is enough light to work", world.work_light_ok(s, bo))
		var built := false
		for i in 60:
			await ticks(60)
			if not world.blueprints.has(bp):
				built = true
				break
		check("…and the survivor builds it", built, [s.job_text, map.ter_id(bo), map.furn_id(bo), "cool", bp.cooldown, "mat", bp.materials_complete(), "skill", world.jobs.skills_ok(s, bp.skills()), "tools", world.jobs.tools_obtainable(s, bp.req.qualities, bp.req.tools), bp.req.qualities, bp.req.tools, "stand", map.adjacent_standable(bp.cell, s.cell()), "builder", bp.builder, "pri", s.priorities])
		s.priorities["build"] = 0
	set_hour(12.0)
	# ------------------------------------------------ auto-pause alerts
	Settings.auto_pause["death"] = true
	Game.paused = false
	Game.alert("death", "test death", Color.RED, o)
	if DisplayServer.get_name() != "headless":
		check("alert with auto-pause on pauses the game", Game.paused)
	else:
		print("SKIP auto-pause (off in headless runs by design)")
	Game.paused = false
	Settings.auto_pause["death"] = false
	Game.alert("death", "test death", Color.RED, o)
	check("alert with auto-pause off doesn't", not Game.paused)
	check("alerts land in the log with their place", Game.log.size() > 0 and Game.log[Game.log.size() - 1].get("cell", Vector2i(-1, -1)) == o, Game.log.back() if Game.log.size() > 0 else null)
	# ------------------------------------------------ storage furniture and zones
	var zo: Vector2i = map.nearest_passable(world.base_center + Vector2i(6, -6))
	clear(zo, 3)
	var z: Dictionary = world.new_zone()
	z.name = "Test"
	z.category = ""
	z.filter = ""
	for dx in 3:
		z.cells[map.idx(zo + Vector2i(dx, 0))] = true
	map.set_furn(zo + Vector2i(2, 0), "f_rack")
	world.on_tile_rebuilt(zo + Vector2i(2, 0))
	var dc: Vector2i = world.zone_drop_cell(z, "rock", zo + Vector2i(-3, 0))
	check("sorting zones prefer storage furniture", dc == zo + Vector2i(2, 0), [dc, zo, map.furn_id(zo + Vector2i(2, 0))])
	var cap: float = map.capacity_ml(zo)
	map.add_item(zo, {"id": "log", "n": 200})
	await get_tree().process_frame
	check("an over-full tile spills to its neighbours", map.volume_ml(zo) <= cap + Content.item_volume_ml("log", 1) and count_near(zo, 4, "log") == 200, [map.volume_ml(zo), cap, count_near(zo, 4, "log")])
	world.zones.erase(z)
	# ------------------------------------------------ new game: one shared points pool
	var NG = load("res://scripts/ui/new_game.gd")
	var ng = NG.new()
	add_child(ng)
	await get_tree().process_frame
	var pool: int = ng.pool()
	for n in [1, 3, 5]:
		ng.build_default(n)
		check("%d survivors stay within the shared %d-point pool" % [n, pool], ng.spent() <= pool, ng.spent())
	# Randomize all also randomizes professions
	ng.build_default(4)
	var defaults: Array = ng.survivors.map(func(x): return x.profession_id)
	var differs := false
	for k in 8:
		ng._randomize_all()
		if ng.survivors.map(func(x): return x.profession_id) != defaults:
			differs = true
		if ng.spent() > pool:
			differs = false
			break
	check("Randomize all picks random professions (within the pool)", differs and ng.survivors.size() == 4, [defaults, ng.spent()])
	ng.queue_free()
	# a moving panel that was freed must not break the next click
	var hud = get_tree().root.find_child("HUD", true, false)
	if hud == null:
		for n in get_tree().root.get_children():
			if n.get("hud") != null:
				hud = n.hud
	if hud != null:
		var pnl := PanelContainer.new()
		hud.add_child(pnl)
		hud._movable(pnl, pnl, "__test_panel")
		pnl.free()
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = true
		ev.position = Vector2(400, 300)
		hud._input(ev)
		check("a click after a movable panel was freed is fine (and forgets it)", not hud._movables.has("__test_panel"))
		# anything can be wielded; Use only shows when it does something else
		var sv = world.survivors[0] if world != null else null
		if sv != null:
			sv.inventory_add({"id": "rock", "n": 1})
			var rk: int = -1
			for i in sv.inventory.size():
				if sv.inventory[i].id == "rock":
					rk = i
			sv.wield_item(rk)
			check("a rock can be wielded", sv.wield == rk and sv.wielded().id == "rock")
			check("a rock has no Use (just Wield)", sv.use_label(sv.inventory[rk]) == "")
			check("bandages: Use is separate from Wield", sv.use_label({"id": "bandages", "n": 1}) != "")
			sv.unwield()
			check("Put away empties the hands", sv.wield == -1)
			# right-click menus build without errors
			hud.open_inventory(sv)
			hud._inv_context(sv, sv.inventory[0], false)
			var pm_ok := false
			for c in hud.get_children():
				if c is PopupMenu and c.visible and c.item_count >= 3:
					pm_ok = true
					c.hide()
			check("right-click in the inventory opens a menu", pm_ok)
			hud.close_popup()
	finish()
