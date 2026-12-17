## The order context menu (cancel, do this now), combat stances, and the
## Hold fire / Fire at will team orders.
extends "res://tests/lib/test_case.gd"
const Jobs = preload("res://scripts/game/jobs.gd")




func ticks(w, secs: float) -> void:
	for i in int(secs * 2):
		for k in 15:
			w._tick(1.0 / 30.0)
		if i % 8 == 0:
			await get_tree().process_frame


func ctx_index(hud, action: String) -> int:
	for i in hud._ctx_actions.size():
		if hud._ctx_actions[i][1] == action:
			return i
	return -1


func logged(text: String) -> bool:
	for e in Game.log.slice(-12):
		if str(e.text).contains(text):
			return true
	return false


func run(main) -> void:
	var w = main.world
	var map = w.map
	var hud = main.hud
	w.horde.next_time = Game.time + 1e9
	for m in w.monsters.duplicate():
		m.hp = 0.0
		m.die()
	for s in w.survivors:
		s.priorities = {"combat": 0, "build": 0, "craft": 0, "haul": 0}
		s._cancel_job()
		s.thirst = 0.0
	var a = w.survivors[0]
	a.skills["fabrication"] = 5
	a.inventory_add({"id": "hammer", "n": 1})
	a.inventory_add({"id": "saw", "n": 1})
	# a wall blueprint, then "Do this now" from the context menu
	var c: Vector2i = map.nearest_passable(w.base_center + Vector2i(3, -6))
	map.items.erase(map.idx(c))
	for e in load("res://scripts/game/construction.gd").menu_entries():
		if e.group == "build_wood_wall" or e.group.contains("wood_wall"):
			w.place_blueprint(c, e.group)
			break
	var bp = w.blueprint_at(c)
	check("a blueprint to work with", bp != null)
	w.select(a)
	hud.open_context(a, c)
	check("context menu offers Cancel and Do this now", ctx_index(hud, "cancel_order") >= 0 and ctx_index(hud, "force") >= 0)
	hud._on_ctx(ctx_index(hud, "force"))
	hud._ctx.hide()
	check("forced: the survivor takes it on", a.forced == bp and a.job != null and (a.job is Jobs.TripJob or a.job is Jobs.BuildJob), [a.forced, a.job_text])
	await ticks(w, 240)
	check("the forced blueprint gets built, by them", w.blueprint_at(c) == null, [a.job_text, bp.delivered])
	check("forced order clears when done", a.forced == null)
	# something that can't be done: set a trap with no trap in storage
	var tc: Vector2i = map.nearest_passable(w.base_center + Vector2i(-4, -6))
	var tid := ""
	for id in ["beartrap", "tripwire", "board_trap", "crossbow_trap", "caltrops"]:
		if Content.items.has(id) and w.nearest_free_item(id, a.cell()).x < 0 and not a.has_item(id):
			tid = id
			break
	if tid != "" and w.designate_trap(tc, tid):
		hud.open_context(a, tc)
		hud._on_ctx(ctx_index(hud, "force"))
		hud._ctx.hide()
		await get_tree().process_frame
		check("an impossible order says why in the log", logged("cannot") and logged("storage"), Game.log.slice(-3).map(func(e): return e.text))
		check("and isn't kept", a.forced == null)
		# Cancel from the menu
		hud.open_context(a, tc)
		hud._on_ctx(ctx_index(hud, "cancel_order"))
		hud._ctx.hide()
		check("Cancel removes the order", not w.designations.has(map.idx(tc)))
	else:
		print("  (no trap item to test with)")
	# combat stances: a zombie 9 tiles away
	var mid := ""
	for id in ["mon_zombie", "mon_zombie_tough"]:
		if Content.monsters.has(id):
			mid = id
			break
	for st in ["defensive", "aggressive", "flee"]:
		for m in w.monsters.duplicate():
			m.hp = 0.0
			m.die()
		var s = w.survivors[1]
		# the others stay out of it (they'd shoot the zombie first)
		for o in w.survivors:
			if o != s:
				o._cancel_job()
				o.target = null
				o.stance = "flee"
				o.position = map.center(map.nearest_passable(w.base_center + Vector2i(-25, -20)))
		s._cancel_job()
		# (no break in the middle of it: off to a chair indoors, it may not see the zombie at all)
		s.idle_t = 60.0
		s.schedule = []
		for h in 24:
			s.schedule.append("W")
		s.stance = st
		s.order = ""
		# (awake, by day: how long the tests before took in real time
		# decides the hour otherwise, and at night it's not seen at 9 tiles)
		s.sleeping = false
		s.fatigue = 0.0
		# (and fed: a meal in the middle of running away isn't what's tested)
		s.kcal_deficit = 0.0
		s.thirst = 0.0
		Game.time += fposmod(12.0 - Game.hour_of_day(), 24.0) * 3600.0
		w._update_daylight()
		# melee only, so range doesn't decide it (no spare ammo to reload either)
		for it in s.inventory.duplicate():
			if it.has("loaded"):
				it.loaded = 0
			elif str(Content.item(it.id).get("type", "")) == "AMMO":
				s.inventory.erase(it)
		s.wield = -1
		s._auto_wield()
		var home: Vector2i = map.nearest_passable(w.base_center + Vector2i(0, 2))
		s.position = map.center(home)
		# (the fleeing run from what's within 8 tiles: 7 for them, 9 for the others)
		var mc: Vector2i = map.nearest_passable(home + Vector2i(7 if st == "flee" else 9, 0))
		var m = w.spawn_monster(mid, mc, false)
		m.speed = 0.0
		m.position = map.center(mc)
		var d0: float = s.position.distance_to(m.position)
		var texts := {}
		var dmax := d0
		# (long enough to be sure it's been seen: spotting is a roll)
		for i in 20:
			for k in 15:
				w._tick(1.0 / 30.0)
			texts[s.job_text] = true
			dmax = maxf(dmax, s.position.distance_to(m.position))
		print("  ", st, ": ", texts.keys(), " target ", s.target != null)
		var d1: float = s.position.distance_to(m.position)
		match st:
			"defensive":
				check("defensive: doesn't go after it", not texts.has("Charging") and not texts.has("Closing in"), texts.keys())
			"aggressive":
				check("aggressive: goes after it", d1 < d0 - map.T * 3.0, [d0 / map.T, d1 / map.T])
			"flee":
				# (the furthest it got: once out of danger it may wander back to the base for a break)
				# (how far depends on what's in the way round the base: walls, the fence)
				check("flee: runs from it", texts.has("Fleeing") and dmax > d0 + map.T * 0.4, [texts.keys(), d0 / map.T, dmax / map.T, d1 / map.T])
	_hold_fire(main)
	finish()


func _arm(w) -> void:
	for s in w.survivors:
		s.inventory = []
		s.inventory.append({"id": "m4a1", "n": 1, "loaded": 30, "ammo": "556", "mods": []})
		s.wield = 0


## Runs the game for a while and counts the rounds fired.
func _shots(w, n_ticks: int) -> int:
	var n := 0
	for i in n_ticks:
		w._tick(1.0 / 30.0)
		for s in w.survivors:
			var g: Dictionary = s.wielded()
			if int(g.get("loaded", 30)) < 30:
				n += 30 - int(g.loaded)
				g.loaded = 30
	return n


## Hold fire: survivors with loaded guns fight hand to hand instead of
## shooting, even with zombies right next to them; Fire at will lets them
## shoot again.
func _hold_fire(main) -> void:
	var w = main.world
	w.horde.next_time = Game.time + 1e9
	for m in w.monsters.duplicate():
		m.hp = 0.0
		m.die()
	for s in w.survivors:
		s.stance = "defensive"
		s._cancel_job()
	_arm(w)
	w.team_order("defend")
	w.team_order("hold_fire")
	var s0 = w.survivors[0]
	for k in [6, 3, 1]:
		var m = w.spawn_monster("mon_zombie", w.map.nearest_passable(s0.cell() + Vector2i(k, 0)), false)
		m.hp = 5000.0
	check("on Hold fire nobody shoots, even with zombies close", _shots(w, 450) == 0)
	w.team_order("fire_at_will")
	check("on Fire at will they shoot again", _shots(w, 450) > 0)
