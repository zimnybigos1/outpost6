## Right-click menus with nobody or several survivors selected, followers
## taking seats with the leader, bandits arriving by vehicle, friendly bots
## and turrets set up from items, and what the Driving skill does.
extends "res://tests/lib/test_case.gd"
const V = preload("res://scripts/vehicles/vehicles.gd")
const VS = preload("res://scripts/vehicles/vehicle_systems.gd")
const Jobs = preload("res://scripts/game/jobs.gd")
const ItemGroups = preload("res://scripts/core/itemgroups.gd")
const Bots = preload("res://scripts/game/bots.gd")
const NpcAi = preload("res://scripts/game/npc_ai.gd")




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


func kill_all(w) -> void:
	for m in w.monsters.duplicate():
		m.hp = 0.0
		m.die()


func park_all_others(w, keep: Array) -> void:
	for s in w.survivors:
		if s in keep:
			continue
		if s.in_vehicle != null:
			s.in_vehicle.unboard(s)
		s.position = w.map.center(w.map.nearest_passable(w.base_center + Vector2i(0, -30)))
		s._cancel_job()
		s.order = ""
		for k in s.priorities:
			s.priorities[k] = 0


func ctx_texts(hud) -> Array:
	var out: Array = []
	if hud._ctx == null:
		return out
	for i in hud._ctx.item_count:
		out.append(hud._ctx.get_item_text(i))
	return out


func press(hud, prefix: String) -> bool:
	for i in hud._ctx.item_count:
		if hud._ctx.get_item_text(i).begins_with(prefix):
			hud._on_ctx(hud._ctx.get_item_id(i))
			return true
	return false


func run(main) -> void:
	var w = main.world
	var map = w.map
	var hud = main.hud
	w.horde.next_time = Game.time + 1e9
	w.horde.attention = 0.0
	w.env.next_change = Game.time + 1e9
	w.env.weather = "sunny"
	kill_all(w)
	Game.time += 86400.0
	Game.time += fposmod(12.0 - Game.hour_of_day(), 24.0) * 3600.0
	w._update_daylight()
	for s in w.survivors:
		s.kcal_deficit = 0.0
		s.thirst = 0.0
		s.fatigue = 0.0
		for k in s.priorities:
			s.priorities[k] = 0
	var a = w.survivors[0]
	var b = w.survivors[1]
	park_all_others(w, [a, b])

	# ------------------------------------------------------------ menus with nobody selected
	var area: Vector2i = clear_area(w, w.base_center + Vector2i(0, 26), 60, 20)
	var item_c: Vector2i = area + Vector2i(-6, 0)
	map.add_item(item_c, {"id": "rock" if Content.items.has("rock") else "stick", "n": 2})
	w.select(null)
	check("nobody selected: an item on the ground has something to offer", hud.has_free_actions(item_c))
	hud.open_context(null, item_c)
	var t1: Array = ctx_texts(hud)
	check("…a look at it (Inspect)", t1.any(func(t): return str(t).begins_with("Inspect")), t1)
	var tree_c: Vector2i = area + Vector2i(8, 0)
	var tree_id := "t_tree" if Content.tidx("t_tree") >= 0 else "t_tree_young"
	map.set_ter(tree_c, tree_id)
	hud.open_context(null, tree_c)
	var t2: Array = ctx_texts(hud)
	check("…a tree: mark it to be chopped (for whoever's free)", t2.any(func(t): return str(t).begins_with("Mark to chop")), t2)
	press(hud, "Mark to chop")
	check("…which marks the order", w.designations.has(map.idx(tree_c)) and str(w.designations[map.idx(tree_c)].kind) == "chop")
	hud.open_context(null, tree_c)
	check("…and then offers to cancel it", ctx_texts(hud).any(func(t): return str(t).begins_with("Cancel")), ctx_texts(hud))
	press(hud, "Cancel")
	check("…cancelled", not w.designations.has(map.idx(tree_c)))
	check("plain empty ground: nothing to offer (the right-click just deselects)", not hud.has_free_actions(area + Vector2i(0, 5)))
	if hud._ctx != null:
		hud._ctx.hide()

	# ------------------------------------------------------------ menus with several selected
	var door_c: Vector2i = area + Vector2i(0, -4)
	map.set_ter(door_c, "t_door_c")
	a.position = map.center(area + Vector2i(-2, 0))
	b.position = map.center(area + Vector2i(4, 2))
	hud.open_group_context([a, b], door_c)
	var t3: Array = ctx_texts(hud)
	check("several selected: a closed door can be opened (by the nearest)", t3.any(func(t): return str(t).begins_with("Open the")), t3)
	check("…and the menu says who that is", t3.any(func(t): return str(t).contains("Nearest: %s" % a.sname.get_slice(" ", 0))), t3)
	press(hud, "Open the")
	check("…the nearest one goes to open it", a.job != null and a.job.kind == "order" and (b.job == null or b.job.kind != "order"), [a.job_text, b.job_text])
	for i in 200:
		w._tick(0.05)
		if map.is_open_door(door_c):
			break
	check("…and opens it", map.is_open_door(door_c))
	# throwing: all who can
	var tw := "rock" if Content.items.has("rock") else ""
	if tw != "":
		for s in [a, b]:
			var it = ItemGroups.make(tw, 3)
			s.inventory_add(it)
			for i in s.inventory.size():
				if s.inventory[i].id == tw:
					s.wield = i
		hud.open_group_context([a, b], area + Vector2i(0, 6))
		var t4: Array = ctx_texts(hud)
		check("several selected: throwing is for all of them", t4.any(func(t): return str(t).begins_with("Throw") and str(t).contains("(everyone)")), t4)
		press(hud, "Throw")
		check("…both get the order", a.job != null and b.job != null and a.job.label.contains("hrow") and b.job.label.contains("hrow"), [a.job_text, b.job_text])
		a._cancel_job()
		b._cancel_job()
	hud.open_group_context([a, b], tree_c)
	check("several selected: the survivor-free ones are there too (mark to chop)", ctx_texts(hud).any(func(t): return str(t).begins_with("Mark to chop")), ctx_texts(hud))
	if hud._ctx != null:
		hud._ctx.hide()

	# ------------------------------------------------------------ followers take a seat
	area = clear_area(w, w.base_center + Vector2i(0, 26), 60, 20)
	var car = w.spawn_vehicle("car", area, 0.0, 0, 80)
	a.position = map.center(area + Vector2i(0, 5))
	b.position = map.center(area + Vector2i(3, 6))
	Game.set_controlled(a)
	w.team_order("follow")
	b.order = "follow"   # (whatever their combat priority)
	car.board(a, car.free_seat(true), true)
	for i in 300:
		w._tick(0.05)
		if b.in_vehicle == car:
			break
	check("following: when the leader gets into a vehicle, the follower takes a seat too", b.in_vehicle == car, b.job_text)
	car.unboard(a)
	a.position = map.center(area + Vector2i(0, 7))
	for i in 200:
		w._tick(0.05)
		if b.in_vehicle == null:
			break
	check("…and gets out when the leader does", b.in_vehicle == null, [b.job_text, b.job.get_script().resource_path if b.job != null else "", b.order, Game.controlled == a, a.in_vehicle])
	Game.set_controlled(null)
	b.order = ""
	w.remove_vehicle(car)

	# ------------------------------------------------------------ friendly bots
	area = clear_area(w, w.base_center + Vector2i(0, 26), 60, 20)
	park_all_others(w, [a])
	a.iq = 14
	a.skills["electronics"] = 8
	a.skills["computer"] = 8
	check("bot items are recognised (manhack, light turret)", Bots.is_bot("bot_manhack") and Bots.is_bot("bot_turret_light"))
	var fc: float = Bots.friendly_chance(a, "bot_manhack")
	a.skills["electronics"] = 0
	a.skills["computer"] = 0
	var fc0: float = Bots.friendly_chance(a, "bot_turret_light")
	a.skills["electronics"] = 8
	a.skills["computer"] = 8
	print("  friendly chance: skilled manhack %.0f%%, unskilled turret %.0f%%" % [fc * 100.0, fc0 * 100.0])
	check("skill makes it come up friendly (CBN roll)", fc > 0.95 and fc0 < 0.8, [fc, fc0])
	a.position = map.center(area)
	a.inventory.clear()
	a.wield = -1
	a.inventory_add(ItemGroups.make("bot_manhack", 1))
	a.inventory_add(ItemGroups.make("bot_turret_light", 1))
	hud.open_context(a, area + Vector2i(2, 0))
	var t5: Array = ctx_texts(hud)
	check("right-click a spot: switch on a bot you carry here", t5.any(func(t): return str(t).begins_with("Switch on the")), t5)
	var man = Bots.activate(w, a, "bot_manhack", area + Vector2i(2, 0))
	var tur = Bots.activate(w, a, "bot_turret_light", area + Vector2i(-2, 0))
	check("switched on: a friendly manhack and turret", man != null and man.friendly and tur != null and tur.friendly and w.allies.size() == 2)
	check("…not counted among the monsters", not w.monsters.has(man) and not w.enemies().has(man))
	check("…out of your pack", not a.inventory.any(func(it): return it.id == "bot_manhack"))
	check("the turret has its gun and rounds", not tur.gun.is_empty() and int(tur.ammo.get(str(tur.gun.ammo), 0)) > 0, [tur.gun, tur.ammo])
	var z = w.spawn_monster("mon_zombie", area + Vector2i(0, 7), false)
	z.hp = 99999.0
	z.max_hp = 99999.0
	var zh: float = z.hp
	var r0: int = int(tur.ammo.get(str(tur.gun.ammo), 0))
	for i in 300:
		w._tick(0.05)
	print("  bots vs zombie: zombie hp %.0f -> %.0f, turret rounds %d -> %d, manhack at %.1f tiles" % [zh, z.hp, r0, int(tur.ammo.get(str(tur.gun.ammo), 0)), man.position.distance_to(z.position) / map.T])
	check("the turret shoots the zombie", int(tur.ammo.get(str(tur.gun.ammo), 0)) < r0)
	check("the bots hurt it", z.hp < zh)
	check("…and the zombie goes for the bots too (they're on your side)", z.target == man or z.target == tur or z.target == a, z.target)
	check("survivors don't treat your bots as targets", w.nearest_monster(a.position, map.T * 40.0, a.cell()) != man)
	kill_all(w)
	# switching off
	a.position = map.center(man.cell() + Vector2i(1, 0))
	hud.open_context(a, tur.cell())
	check("right-click your turret: switch it off", ctx_texts(hud).any(func(t): return str(t).begins_with("Switch off")), ctx_texts(hud))
	if hud._ctx != null:
		hud._ctx.hide()
	var tcell0: Vector2i = tur.cell()
	w.deactivate_ally(tur, a)
	var tcell: Vector2i = tcell0
	check("switched off: the turret is the item again (in their pack, or at their feet if too heavy)", (a.inventory.any(func(it): return it.id == "bot_turret_light") or map.count_at(tcell, "bot_turret_light") > 0) and not w.allies.has(tur))
	for m in w.allies.duplicate():
		w.deactivate_ally(m, null)
	a.inventory.clear()
	a.inventory_add(ItemGroups.make("bot_manhack", 1))
	var _man2 = Bots.activate(w, a, "bot_manhack", a.cell() + Vector2i(1, 0))
	var bot_left: int = w.allies.size()
	w.pack_allies([])
	check("leaving a raid: the party packs its bots", w.allies.is_empty() and bot_left == 1 and w.survivors.any(func(sv): return sv.inventory.any(func(it): return it.id == "bot_manhack")), [w.allies.size(), bot_left, man.alive if is_instance_valid(man) else "freed"])

	# ------------------------------------------------------------ bandits by road
	area = clear_area(w, w.base_center + Vector2i(0, 26), 20, 10)
	for s in w.survivors:
		s.position = map.center(map.nearest_passable(w.base_center))
	if Game.days_since_arrival() < 25.0:
		Game.time += (25.0 - Game.days_since_arrival()) * 86400.0
	var days0: float = Game.days_since_arrival()
	var bandits: Array = NpcAi.spawn_bandits(w, 9)
	var vehs: Array = NpcAi.spawn_bandit_vehicles(w, bandits)
	print("  %d bandits, day %.0f: %d vehicles %s" % [bandits.size(), days0, vehs.size(), str(vehs.map(func(v): return v.vname))])
	check("a big late raid comes with vehicles", days0 >= 21.0 and vehs.size() >= 1, days0)
	if not vehs.is_empty():
		var bv = vehs[0]
		check("…a bandit at the wheel, others aboard", bv.driver != null and bv.driver.hostile and bv.riders.size() >= 2, bv.riders.size())
		hud.open_context(a, bv.mount_cell(Vector2i.ZERO))
		check("…you can't get into it while they're aboard", ctx_texts(hud).any(func(t): return str(t).contains("bandits in the")), ctx_texts(hud))
		if hud._ctx != null:
			hud._ctx.hide()
		var p0: Vector2 = bv.center_point()
		var got_out := false
		for i in 1200:
			w._tick(0.05)
			if bv.riders.size() <= 1 and bandits.any(func(h): return h.alive and h.in_vehicle == null):
				got_out = true
				break
		print("  bandit car: drove %.1f tiles, riders %d, stop '%s'" % [bv.center_point().distance_to(p0) / map.T, bv.riders.size(), bv.stop_why])
		check("…it drives in towards the camp", bv.center_point().distance_to(p0) > map.T * 6.0)
		check("…and they pile out to raid on foot", got_out, bv.riders.size())
	for h in w.hostiles.duplicate():
		h.hp = 0.0
		h.die()

	# ------------------------------------------------------------ the close button
	w.select(a)
	hud._refresh_info(true)
	var xb = null
	for n in _all(hud.info_box):
		if n is Button and n.text == "×":
			xb = n
	check("the survivor panel has a close button", xb != null)
	if xb != null:
		xb.pressed.emit()
	check("…which closes it", w.selected == null and not hud.info.visible)

	# ------------------------------------------------------------ the Driving skill
	area = clear_area(w, w.base_center + Vector2i(0, 26), 100, 50)
	var turn := {}
	var slide := {}
	for sk in [0, 8]:
		var vc = w.spawn_vehicle("car", area + Vector2i(-20, 0), 0.0, 0, 100)
		for p in vc.parts:
			if V.battery_kj(p.id) > 0.0:
				p.fuel = V.battery_kj(p.id)
		a.skills["driving"] = sk
		vc.board(a, vc.free_seat(true), true)
		sim(w, 3.0)
		var f0: float = vc.facing
		for i in 20:
			vc.v = 4.0
			vc.steer = 1.0
			vc.throttle = 0.1
			vc.tick(0.05)
		turn[sk] = absf(angle_difference(f0, vc.facing))
		# on a wet road, hard at speed
		w.env.weather = "rain"
		vc._tm = {}
		vc.slide = Vector2.ZERO
		vc.lost_t = 0.0
		var tot := 0.0
		for i in 12:
			vc.v = 16.0
			vc.steer = 1.0
			vc.throttle = 0.2
			vc.tick(0.05)
			tot += vc.lost_t   # (out of control, not sliding)
		slide[sk] = tot
		w.env.weather = "sunny"
		vc.unboard(a)
		w.remove_vehicle(vc)
	print("  driving 0 vs 8: turned %.2f vs %.2f rad; slid %.2f vs %.2f" % [turn[0], turn[8], slide[0], slide[8]])
	check("a skilled driver turns tighter", turn[8] > turn[0] * 1.2, turn)
	check("…and loses control less", slide[8] < slide[0] * 0.6, slide)

	finish()


func _all(n: Node) -> Array:
	var out: Array = []
	for c in n.get_children():
		out.append(c)
		out.append_array(_all(c))
	return out
