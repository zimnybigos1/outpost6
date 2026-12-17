## Animals, hunting and butchering: corpses as CBN items that rot away,
## animal attitudes (flee, fight back, attack), animals on raids and in the
## base event, hunting on the aggressive stance, quick and full butchery.
extends "res://tests/lib/test_case.gd"
const IG = preload("res://scripts/core/itemgroups.gd")
const Supplies = preload("res://scripts/game/supplies.gd")
const Butchery = preload("res://scripts/game/butchery.gd")
const Spawns = preload("res://scripts/game/spawns.gd")
const WildMap = preload("res://scripts/world/wild_map.gd")
const SaveGame = preload("res://scripts/game/save_game.gd")




func _ticks(w, n: int, dt: float = 0.05) -> void:
	for i in n:
		w._tick(dt)


func run(main) -> void:
	var w = main.world
	var hud = main.hud
	var map = w.map
	w.horde.next_time = Game.time + 1e9
	for x in w.survivors:
		x.stance = "defensive"

	# ------------------------------------------------------------ corpse items
	check("each monster has its corpse item (CBN tileset id corpse_<monster>)", Content.items.has("corpse_mon_deer") and Content.items.has("corpse_mon_zombie"))
	check("…named and weighed like CBN's", Content.item_name("corpse_mon_deer") == "deer corpse" and is_equal_approx(Content.item_weight_g("corpse_mon_deer"), 87000.0), Content.item_name("corpse_mon_deer"))
	check("…robots leave none", Content.corpse_item("mon_eyebot") == "" and Content.corpse_item("mon_deer") != "")
	check("…CBN sizes from volume (deer large, wolf small, zombie medium)", Content.monster_size("mon_deer") == 3 and Content.monster_size("mon_wolf") == 1 and Content.monster_size("mon_zombie") == 2)
	var c0: Vector2i = map.nearest_passable(w.base_center + Vector2i(14, 14))
	var z = w.spawn_monster("mon_zombie", c0, false)
	z.take_damage(9999, null)
	_ticks(w, 30)
	check("a zombie that dies leaves a corpse item", w.corpses_near(c0, 2) >= 1)
	check("…that counts towards a pile for climbing walls", z.get_script() != null and w.corpses_near(c0, 2) == 1)
	var zz = w.spawn_monster("mon_zombie", c0, false)
	check("…pile_size counts zombies and corpses", zz.pile_size() >= 2, zz.pile_size())
	zz.take_damage(9999, null)
	_ticks(w, 30)
	check("corpse rots in CBN's 24 h (warmth speeds it)", is_equal_approx(Supplies.spoils_s("corpse_mon_zombie"), 86400.0))
	var keep_t: float = w.env.temperature
	w.env.temperature = 25.0
	Supplies.age_all(w, 30.0)
	w.env.temperature = keep_t
	check("…and when it would be rotten, it's gone", w.corpses_near(c0, 2) == 0, w.corpses_near(c0, 2))
	var z1: Dictionary = w.new_zone()
	z1.cells[map.idx(c0)] = true
	check("corpses aren't hauled into an ordinary store", not w.zone_matches(z1, "corpse_mon_deer") and w.zone_matches(z1, "rock"))
	z1.category = "corpses"
	check("…only to a zone for them", w.zone_matches(z1, "corpse_mon_deer"))
	w.zones.erase(z1)

	# ------------------------------------------------------------ animals
	# (everyone stays put: no wandering off for a break, away from the animals)
	for sv in w.survivors:
		sv._cancel_job()
		sv.idle_t = 1e9
		sv.schedule = []
		for h in 24:
			sv.schedule.append("W")
	var s = w.survivors[0]
	var sc: Vector2i = s.cell()
	var deer = w.spawn_monster("mon_deer", map.nearest_passable(sc + Vector2i(4, 0)), false)
	var d0: float = deer.position.distance_to(s.position)
	_ticks(w, 60)
	check("a deer runs from people (CBN: morale < 0, fear PLAYER_CLOSE)", deer.attitude == "flee" and deer.position.distance_to(s.position) > d0 + map.T * 3.0, deer.attitude)
	check("…and isn't something to defend against", not deer in w.enemies())
	var bear = w.spawn_monster("mon_bear", map.nearest_passable(sc + Vector2i(0, 8)), false)
	_ticks(w, 10)
	check("a bear leaves you be (aggression -10)", bear.attitude in ["ignore", "follow"] and not bear.is_threat(), bear.attitude)
	for i in 7:
		bear.take_damage(8, s)
	check("…until it's hurt enough: then it fights back (anger trigger HURT)", bear.attitude == "attack" and bear.foe == s and bear.is_threat(), [bear.attitude, bear.anger])
	bear.think_t = 0.0
	_ticks(w, 9)
	check("…going for whoever hurt it (or a survivor nearer)", bear.target == s or bear.attitude != "attack" or (bear.target != null and bear.target in w.survivors and bear.foe == s), [bear.attitude, bear.target])
	# (the bear out of the way first: the survivors now go after what hurt
	# them, off after the bear and away from the wolf)
	bear.take_damage(bear.hp + 1.0, null)
	for sv in w.survivors:
		sv.hit_by = null
		sv._cancel_job()
		sv.position = s.position   # (back together: some went after the bear)
	sc = s.cell()
	var wolf = w.spawn_monster("mon_wolf", map.nearest_passable(s.cell() + Vector2i(-3, 0)), false)
	for i in 80:
		_ticks(w, 10)
		if wolf.attitude == "attack":
			break
	check("a wolf close to people works itself up and attacks (PLAYER_CLOSE, STALK)", wolf.attitude == "attack", [wolf.attitude, wolf.anger])
	var far: Vector2i = map.nearest_passable(w.base_center + Vector2i(-40, 40))
	var rab = w.spawn_monster("mon_rabbit", far, false)
	var zr = w.spawn_monster("mon_zombie", map.nearest_passable(far + Vector2i(3, 0)), false)
	_ticks(w, 40)
	check("the dead go for animals they see", zr.target == rab or not is_instance_valid(rab) or not rab.alive, zr.target)
	sc = s.cell()   # (where they are now: they've moved since)
	var hc: Vector2i = map.nearest_passable(sc + Vector2i(6, -2))
	for off in [Vector2i(6, -2), Vector2i(-6, 2), Vector2i(5, 5), Vector2i(-5, -5), Vector2i(0, 6), Vector2i(6, 0), Vector2i(-6, 0), Vector2i(0, -6)]:
		var cc: Vector2i = map.nearest_passable(sc + off)
		if map.los(sc, cc):
			hc = cc
			break
	# (by day: in the dark an animal more than 4 tiles off isn't seen)
	Game.time += fposmod(12.0 - Game.hour_of_day(), 24.0) * 3600.0
	w._update_daylight()
	w.lighting.update_now()
	var hare = w.spawn_monster("mon_rabbit", hc, false)
	w.survivors[1].position = s.position
	w.survivors[1].stance = "aggressive"
	var t1 = w.survivors[1]._pick_target()
	w.survivors[2].position = s.position + Vector2(map.T, 0)
	var t2 = w.survivors[2]._pick_target()
	check("aggressive survivors hunt animals in range", t1 != null and t1.get("animal") == true, [t1, w.survivors[1].cur_stance(), w.survivors[1].order, hare.alive, hare.position.distance_to(w.survivors[1].position) / map.T, w.survivors[1].in_vehicle])
	check("…the others don't go after a hare", t2 == null or t2.is_threat(), t2)
	for m in [deer, bear, wolf, rab, zr, hare]:
		if is_instance_valid(m) and m.alive:
			if m.animal:
				w.animal_left(m)
			else:
				w.monsters.erase(m)
				m.queue_free()
	w.survivors[1].stance = "defensive"

	# a hunt: an aggressive survivor with what they have brings one down
	var hunter = w.survivors[3]
	hunter.stance = "aggressive"
	hunter.position = map.center(map.nearest_passable(w.base_center))
	var prey = w.spawn_monster("mon_chicken", map.nearest_passable(hunter.cell() + Vector2i(3, 0)), false)
	var _pc: Vector2i = prey.cell()
	for i in 1200:
		w._tick(0.05)
		if not prey.alive:
			break
	_ticks(w, 20)
	var corpse_here := false
	for dy in range(-12, 13):
		for dx in range(-12, 13):
			if map.count_at(prey.cell() + Vector2i(dx, dy), "corpse_mon_chicken") > 0:
				corpse_here = true
	check("hunting: the prey is killed and leaves its corpse", not prey.alive and corpse_here)
	hunter.stance = "defensive"

	# ------------------------------------------------------------ spawning
	Spawns.now_season = "winter"
	Spawns.now_hour = 12.0
	var ok_w: bool = Spawns.conditions_ok(["SPRING", "SUMMER"])
	Spawns.now_season = "summer"
	Spawns.now_hour = 2.0
	var ok_n: bool = Spawns.conditions_ok(["NIGHT", "SUMMER"])
	var ok_d: bool = Spawns.conditions_ok(["DAY"])
	check("CBN group conditions: season and time of day", not ok_w and ok_n and not ok_d)
	Spawns.now_season = ""
	Spawns.now_hour = -1.0
	var arrived: Array = []
	for i in 8:
		arrived = w.events.animals_arrive()
		if not arrived.is_empty():
			break
	check("'wild animals spotted': animals come in at the map edge", not arrived.is_empty() and arrived.all(func(m): return m.animal and m.leave_at > Game.time))
	if not arrived.is_empty():
		var a0 = arrived[0]
		var ec: Vector2i = a0.cell()
		check("…at the edge, away from the base", ec.x <= 6 or ec.y <= 6 or ec.x >= map.w - 7 or ec.y >= map.h - 7, ec)
		for m in arrived:
			m.leave_at = Game.time - 7300.0
		_ticks(w, 40)
		check("…and go again after a while", arrived.all(func(m): return not is_instance_valid(m) or not m in w.monsters))

	# ------------------------------------------------------------ butchering rules
	check("animals and the dead can be butchered, people can't", Butchery.can("corpse_mon_deer") and Butchery.can("corpse_mon_zombie") and not Butchery.can("corpse_generic_human"))
	check("CBN times: medium/large 450/600 s quick, x6 full", Butchery.time_s("corpse_mon_deer", false, 0) == 600.0 and Butchery.time_s("corpse_mon_deer", true, 0) == 3600.0 and Butchery.time_s("corpse_mon_zombie", false, 0) == 450.0)
	check("…a better knife is quicker", Butchery.time_s("corpse_mon_deer", false, 30) < Butchery.time_s("corpse_mon_deer", false, 10))
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var fm := 0
	var qm := 0
	var q_has_fat := false
	for i in 20:
		for d in Butchery.drops("corpse_mon_deer", true, 2, 8, 25, rng):
			if d[0] == "meat":
				fm += d[1]
		for d in Butchery.drops("corpse_mon_deer", false, 2, 8, 25, rng):
			if d[0] == "meat":
				qm += d[1]
			if d[0] == "raw_leather":
				q_has_fat = true
	check("quick butchery gives about a quarter of the meat", qm > fm * 0.15 and qm < fm * 0.4, [qm, fm])
	check("…and half the skin of a big animal", q_has_fat)
	var zd: Array = Butchery.drops("corpse_mon_zombie", true, 2, 8, 25, rng)
	check("zombies give tainted meat and bones (no bionics or blood)", zd.any(func(d): return d[0] == "meat_tainted") and not zd.any(func(d): return d[0] in ["pheromone", "blood_tainted"]))

	# ------------------------------------------------------------ butchering jobs
	var b = w.survivors[0]
	for x in w.survivors:
		x.priorities["craft"] = 0
		x._cancel_job()
	b.priorities["craft"] = 1
	b.inventory.append(IG.make("knife_butcher", 1))
	b.position = map.center(map.nearest_passable(w.base_center))
	var cr: Vector2i = map.nearest_passable(b.cell() + Vector2i(3, 2))
	map.add_item(cr, {"id": "corpse_mon_rabbit", "n": 1})
	hud.open_context(b, cr)
	var labels: Array = []
	for i in hud._ctx.item_count:
		labels.append(hud._ctx.get_item_text(i))
	check("context menu: Butcher / Mark for butchering", labels.any(func(t): return t.begins_with("Butcher")) and labels.any(func(t): return t.begins_with("Mark for butchering")), labels)
	hud._ctx.hide()
	w.mark_butcher(cr, "corpse_mon_rabbit", true)
	var j = w.jobs.find_job(b)
	check("a marked corpse is Crafting work", j != null and j.kind == "butcher" and j.mode == "full", j.label if j != null else null)
	if j != null:
		j.finish(b, 2)
	for i in 4000:
		w._tick(0.1)
		if map.count_at(cr, "corpse_mon_rabbit") == 0:
			break
	check("…a small one is butchered fully where it lies", map.count_at(cr, "corpse_mon_rabbit") == 0 and map.count_at(cr, "meat_scrap") + map.count_at(cr, "meat") > 0 and not w.butcher_marked(cr, "corpse_mon_rabbit"),
		map.items_at(cr).map(func(it): return it.id))
	check("…and they learn Survival", float(b.xp.get("survival", 0.0)) > 0.0 or b.skill("survival") > 0)
	var cd: Vector2i = map.nearest_passable(b.cell() + Vector2i(-3, 2))
	map.add_item(cd, {"id": "corpse_mon_deer", "n": 1})
	var bj = w.jobs.butcher_job_for(b, cd, "corpse_mon_deer")
	check("a deer with no rack about: a quick job on the spot", not bj is String and bj.mode == "quick" and bj.spot == cd)
	if not bj is String:
		bj.finish(b, 2)
	var rk: Vector2i = map.nearest_passable(b.cell() + Vector2i(8, -6))
	map.set_furn(rk, "f_butcher_rack")
	map.set_furn(map.nearest_passable(rk + Vector2i(2, 0)), "f_table")
	w._bspots_t = -1e9
	var keep_st: int = b.st
	b.st = 6
	bj = w.jobs.butcher_job_for(b, cd, "corpse_mon_deer")
	check("…too heavy to carry to the rack: still quick", not bj is String and bj.mode == "quick")
	if not bj is String:
		bj.finish(b, 2)
	b.st = 13
	bj = w.jobs.butcher_job_for(b, cd, "corpse_mon_deer")
	check("…someone strong enough carries it to the rack for full butchery", not bj is String and bj.mode == "full" and bj.spot != cd and Butchery.rack_spot(map, bj.spot))
	if not bj is String:
		b._cancel_job()
		b.job = bj
		for i in 8000:
			w._tick(0.1)
			if b.job != bj:
				break
		var meat := 0
		for dy in range(-2, 3):
			for dx in range(-2, 3):
				meat += map.count_at(bj.spot + Vector2i(dx, dy), "meat")
		check("…and it's done there: meat by the rack", meat >= 15 and map.count_at(cd, "corpse_mon_deer") == 0, meat)
	b.st = keep_st

	# storage panel button and saved marks
	var cz: Vector2i = map.nearest_passable(w.base_center + Vector2i(-8, 8))
	map.add_item(cz, {"id": "corpse_mon_zombie", "n": 2})
	for x in w.survivors:
		x.priorities["craft"] = 0
	hud.toggle_menu("Storage")
	await get_tree().process_frame
	var sm = hud.menu
	sm._fill()
	await get_tree().process_frame
	var bbtn = null
	for btn in sm.find_children("*", "Button", true, false):
		if btn.text == "Butcher" and btn.tooltip_text.contains("zombie corpse"):
			bbtn = btn
	check("storage panel: Butcher for corpses", bbtn != null)
	if bbtn != null:
		bbtn.pressed.emit()
	check("…marks them", w.butcher_marked(cz, "corpse_mon_zombie"))
	hud.toggle_menu("Storage")
	var data: Dictionary = SaveGame.world_data(w)
	if not data.is_empty():
		check("butchering marks are saved", data.get("butcher_marks", {}).has(map.idx(cz)) or data.get("butcher_marks", {}).has(str(map.idx(cz))))

	finish()
