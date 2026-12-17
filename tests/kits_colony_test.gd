## Starting kits, crafting and building links, dropping what can't be
## carried, eating what spoils first, fleeing bandits, bandit raid sizes,
## bashing at the base, vehicle work, reloading turrets, parking, grid and
## solar charging, battery charge through construction, glass and cover,
## Attack / Defend, log tabs, the game-over screen, text size, trip length.
## suites: core cbn (the checks marked "if cbn()" are on Cataclysm's own content)
extends "res://tests/lib/test_case.gd"
const Locations = preload("res://scripts/game/locations.gd")
const P = preload("res://scripts/game/professions.gd")
const IG = preload("res://scripts/core/itemgroups.gd")
const V = preload("res://scripts/vehicles/vehicles.gd")
const VS = preload("res://scripts/vehicles/vehicle_systems.gd")
const Jobs = preload("res://scripts/game/jobs.gd")
const Combat = preload("res://scripts/game/combat.gd")
const Zones = preload("res://scripts/game/zones.gd")
const NpcAI = preload("res://scripts/game/npc_ai.gd")
const Power = preload("res://scripts/game/power.gd")
const Construction = preload("res://scripts/game/construction.gd")
const UIx = preload("res://scripts/ui/ui.gd")




func labels(hud) -> Array:
	var out: Array = []
	for i in hud._ctx.item_count:
		out.append(hud._ctx.get_item_text(i))
	hud._ctx.hide()
	return out


func clear_area(map, c0: Vector2i, w: int, h: int) -> void:
	for y in h:
		for x in w:
			var c := c0 + Vector2i(x, y)
			if map.in_bounds(c):
				map.set_ter(c, "t_dirt")
				if map.has_furn(c):
					map.set_furn(c, "")


func run(main) -> void:
	var w = main.world
	var hud = main.hud
	var map = w.map
	w.horde.next_time = Game.time + 1e9
	var s = w.survivors[0]
	var rng := RandomNumberGenerator.new()

	# ------------------------------------------------------------ kits
	var sol: Dictionary = P.build(Content.professions["soldier"], true, rng)
	var ids: Array = sol.kit.map(func(k): return str(k.item))
	if cbn():   # (Cataclysm's own content)
		check("the Military Rifleman gets a two-way radio, not loose 'battery' charge", not "battery" in ids and "two_way_radio" in ids, ids)
	var bad: Array = []
	for pid in Content.professions:
		var d: Dictionary = P.build(Content.professions[pid], rng.randf() < 0.5, rng)
		for k in d.kit:
			var o: Dictionary = Content.item(str(k.item))
			if o.is_empty() or Content.as_array(o.get("flags", [])).has("NO_DROP"):
				bad.append([pid, k.item])
	check("every profession's kit builds (count ranges too) and has only real items", bad.is_empty(), bad)

	# ------------------------------------------------------------ crafting back button
	hud.toggle_menu("Crafting")
	await get_tree().process_frame
	var cm = hud.menu
	cm.set_search("Q:" + "Hammering")
	var rid: String = cm.picked
	var _rec: Dictionary = Content.recipes.get(rid, {})
	var comp_id := ""
	for g in cm._req(rid).components:
		for a in g:
			if comp_id == "" and Content.recipes.values().any(func(r): return str(r.get("result", "")) == str(a[0])):
				comp_id = str(a[0])
	if comp_id == "":
		for r2 in Content.recipes:
			if comp_id != "":
				break
			for g in cm._req(r2).components:
				for a in g:
					if comp_id == "" and Content.recipes.values().any(func(r): return str(r.get("result", "")) == str(a[0])) and cm.shown.has(r2):
						comp_id = str(a[0])
						rid = r2
	cm._show(rid)
	cm._on_meta("item:" + comp_id)
	await get_tree().process_frame
	check("following a material's link shows the ← button", cm.back_btn.visible and cm._history.size() == 1 and cm.back_btn.text == "←", [comp_id, cm._history.size()])
	cm._back()
	check("…and ← goes back to the recipe it came from", cm.picked == rid and not cm.back_btn.visible, [cm.picked, rid])
	hud.toggle_menu("Crafting")

	# ------------------------------------------------------------ building prerequisite links
	hud.toggle_menu("Building")
	await get_tree().process_frame
	var bm = hud.menu
	var with_pre = null
	for e in bm.entries:
		var chain: Array = Construction.typical_chain(e.group)
		if chain.is_empty():
			continue
		var first: Dictionary = Content.constructions.get(chain[0], {})
		if first.has("pre_terrain") and bm._group_making(str(first.pre_terrain)) != "":
			with_pre = e
			break
	check("some blueprint needs another tile first (and that tile's blueprint is found)", with_pre != null)
	if with_pre != null:
		bm._go_to(with_pre.group, false)
		var txt: String = bm.detail.text
		check("…its \"on …\" is a link", txt.contains("[url=pre:"), txt.substr(0, 200))
		var pre_g := txt.get_slice("[url=pre:", 1).get_slice("]", 0)
		bm.detail.meta_clicked.emit("pre:" + pre_g)
		check("…clicking it opens that blueprint, with ←", bm.shown[bm._picked].group == pre_g and bm.back_btn.visible, pre_g)
		bm.back_btn.pressed.emit()
		check("…and ← comes back", bm.shown[bm._picked].group == with_pre.group and not bm.back_btn.visible)
	hud.toggle_menu("Building")
	w.set_tool({"mode": "select"})

	# ------------------------------------------------------------ dropping what can't be carried
	var t = w.survivors[1]
	t.inventory.clear()
	var pack := IG.make("backpack", 1)
	t.worn.append(pack)
	t._enc_cache.clear()
	var cap_with: float = t.volume_capacity_ml()
	var filler := "rock"
	for i in 400:
		if t.carried_volume_ml() >= cap_with * 0.9:
			break
		t.inventory.append(IG.make(filler, 1))
	print("  volume %.0f of %.0f ml (%d items), %.0f ml per %s" % [t.carried_volume_ml(), cap_with, t.inventory.size(), Content.item_volume_ml(filler, 1), filler])
	var before: int = t.inventory.size()
	t.take_off(pack)
	check("taking off a backpack: they drop what no longer fits", t.carried_volume_ml() <= t.volume_capacity_ml() + 1.0 and t.inventory.size() < before,
		[t.carried_volume_ml(), t.volume_capacity_ml(), before, t.inventory.size()])
	check("…and it's in the log", Game.log.slice(-3).any(func(e): return str(e.text).contains("cannot carry everything")))
	for it in map.items_at(t._drop_cell()).duplicate():
		map.take(t._drop_cell(), it.id, int(it.n))
	t.inventory.clear()

	# ------------------------------------------------------------ eat what's about to spoil
	var fresh := IG.make("apple", 1)
	var old := IG.make("apple", 1)
	var sp: float = Jobs.NeedsManager.SPOIL_SOON_S
	var Sup = load("res://scripts/game/supplies.gd")
	old["age"] = maxf(0.0, Sup.spoils_s("apple") - 3600.0)
	check("food an hour from spoiling scores far ahead of fresh food", Jobs.NeedsManager.spoil_bonus(old) > Jobs.NeedsManager.spoil_bonus(fresh) + 50.0 and Jobs.NeedsManager.spoil_bonus(IG.make("can_beans", 1)) == 0.0,
		[Jobs.NeedsManager.spoil_bonus(old), Jobs.NeedsManager.spoil_bonus(fresh), sp])
	t.inventory.append(IG.make("can_beans", 1))
	var junk := IG.make("apple", 1)
	junk["age"] = maxf(0.0, Sup.spoils_s("apple") - 3600.0)
	t.inventory.append(junk)
	var ff: Dictionary = w.needs.find_food(t)
	check("…so a survivor reaches for the apple about to go off before the canned beans", ff.get("id", "") == "apple", ff)
	t.inventory.clear()
	if cbn():   # (Cataclysm's own content)
		t.inventory.append(IG.make("sizzurp", 1))
		t.inventory.append(IG.make("whiskey", 1))
		ff = w.needs.find_food(t)
		check("…and never takes a drug for a meal (sizzurp, whiskey)", not ff.has("inv"), ff)
		t.inventory.clear()

	# ------------------------------------------------------------ bandits
	w.horde.attention = 0.0
	var counts: Array = []
	for i in 20:
		counts.append(w.events.bandit_count())
	check("bandit raids are half the size (1 at the start, at most 4)", counts.max() <= 2 and int(Content.balance().get("npcs", {}).get("bandits_max", 0)) == 4, counts)
	var bs: Array = NpcAI.spawn_bandits(w, 1)
	if not bs.is_empty():
		var b = bs[0]
		var bc: Vector2i = map.nearest_passable(w.base_center + Vector2i(6, 0))
		b.position = map.center(bc)
		b.hp = b.max_hp * 0.2
		var d0: float = INF
		var lc: Vector2i = map.local(b.cell()) if map.has_levels() else b.cell()
		d0 = mini(mini(lc.x, map.lw - lc.x), mini(lc.y, map.lh - lc.y))
		for i in 200:
			if not is_instance_valid(b) or not b.alive:
				break
			NpcAI.bandit_tick(b, 0.1)
			b.follow_path(0.0)
		var gone: bool = not is_instance_valid(b) or not b in w.hostiles
		var d1 := 0.0
		if not gone:
			var lc2: Vector2i = map.local(b.cell()) if map.has_levels() else b.cell()
			d1 = mini(mini(lc2.x, map.lw - lc2.x), mini(lc2.y, map.lh - lc2.y))
		check("a badly hurt bandit runs for the map edge instead of standing about", gone or (b.npc.get("fleeing", false) and d1 < d0 - 2 and b.job_text == "Running away"), [gone, d0, d1, b.job_text if not gone else ""])
		if not gone:
			w.npc_escaped(b)

	# ------------------------------------------------------------ bashing at the base
	var wall := Vector2i(-1, -1)
	for dy in range(-12, 13):
		for dx in range(-12, 13):
			var c: Vector2i = w.base_center + Vector2i(dx, dy)
			if wall.x < 0 and map.in_bounds(c) and map.move_cost(c) == 0 and map.bash_info(c) != null and not map.transparent(c) and map.adjacent_standable(c, s.cell()).x >= 0:
				wall = c
	check("there's a wall at the base to try", wall.x >= 0)
	if wall.x >= 0:
		hud.open_context(s, wall)
		var lb := labels(hud)
		check("right-click a wall at the base: \"Smash the …\"", lb.any(func(x): return str(x).begins_with("Smash the")), lb)
		s.attack_cd = 0.0
		check("…but walking or swinging into it does nothing (only the order smashes)", s.smash(wall) == false)

	# ------------------------------------------------------------ vehicle work first, turrets, deep parts
	var vc: Vector2i = map.nearest_passable(w.base_center + Vector2i(16, 14))
	var car = w.spawn_vehicle("car", vc, 0.0)
	check("a car to work on", car != null)
	if car != null:
		var vt = Jobs.VehicleTask.new()
		vt.setup_task(car, "repair", str(car.parts[0].id), car.parts[0].mount, car.parts[0])
		w.blueprints.append(vt)
		hud.open_context(s, car.mount_cell(car.parts[0].mount))
		var lb2 := labels(hud)
		check("right-click a vehicle with work queued: \"Do this first: …\"", lb2.any(func(x): return str(x).begins_with("Do this first: ")), lb2)
		w.blueprints.erase(vt)
		w.remove_vehicle(car)
	var big = w.spawn_vehicle("bus", map.nearest_passable(w.base_center + Vector2i(-20, 16)), 0.0)
	if big == null:
		big = w.spawn_vehicle("schoolbus", map.nearest_passable(w.base_center + Vector2i(-20, 16)), 0.0)
	if big != null:
		var ms: Array = big.mounts()
		var mid: Vector2i = ms[0]
		var best := INF
		var cen := Vector2.ZERO
		for m in ms:
			cen += Vector2(m)
		cen /= float(ms.size())
		for m in ms:
			if Vector2(m).distance_to(cen) < best:
				best = Vector2(m).distance_to(cen)
				mid = m
		var mp: Dictionary = big.parts_at(mid)[0]
		var vt2 = Jobs.VehicleTask.new()
		vt2.setup_task(big, "repair", str(mp.id), mid, mp)
		check("a part in the middle of a bus has somewhere to work from", vt2.work_spot(s).x >= 0, [mid, vt2.cell])
		big.position += Vector2(map.T * 3.0, 0.0)
		big.update_cells()
		var ws: Vector2i = vt2.work_spot(s)
		check("…and the job follows the bus if it's moved after being queued", vt2.cell == big.mount_cell(mid) and ws.x >= 0)
		w.remove_vehicle(big)
	var tech = w.spawn_vehicle("pickup_technical", map.nearest_passable(w.base_center + Vector2i(18, -14)), 0.0)
	if tech != null and not VS.turrets(tech).is_empty():
		var tp: Dictionary = VS.turrets(tech)[0]
		var g: Dictionary = s.turret_gun(tp)
		g.loaded = 0
		var aid: String = Content.ammo_items_for(load("res://scripts/game/gunmods.gd").ammo_types(g))[0]
		s.inventory.append(IG.make(aid, 1, 500))
		hud.open_context(s, tech.mount_cell(tp.mount))
		var lb3 := labels(hud)
		check("right-click a turret with ammo for it in the pack: \"Reload the …\"", lb3.any(func(x): return str(x).begins_with("Reload the")), lb3)
		var n: int = s.reload_turret(tech, tp)
		check("…which loads it from the pack without manning it", n > 0 and int(g.loaded) == n, [n, g.loaded])
		w.remove_vehicle(tech)
	else:
		if cbn():   # (Cataclysm's own content)
			check("a vehicle with a turret to reload", false, tech)

	# ------------------------------------------------------------ parking inside the zone
	var pz: Dictionary = Zones.new_zone(w, "parking")
	var p0: Vector2i = map.nearest_passable(w.base_center + Vector2i(-6, 22))
	clear_area(map, p0 - Vector2i(1, 1), 10, 10)
	for y in 8:
		for x in 8:
			Zones.paint(w, "parking", pz, p0 + Vector2i(x, y))
	Zones.rebuild_parking(w)
	var car2 = w.spawn_vehicle("car", map.nearest_passable(p0 + Vector2i(-6, -6)), 0.0)
	if car2 != null:
		var spot: Array = w.find_parking(car2)
		check("a parking spot where the whole car fits", spot.size() == 3)
		if spot.size() == 3:
			car2.home = {"spot": spot[0], "t": 0.0, "at": spot[2], "face": spot[1]}
			car2.position = map.center(spot[0]) + Vector2(map.T * 1.5, map.T * 1.5)
			car2.update_cells()
			car2._parked()
			var inside: bool = car2.cells.keys().all(func(i): return pz.cells.has(int(i)))
			check("parked: every tile of it is inside the zone, not poking out of the edge", inside, [car2.cells.size()])
		# a zone too small for it is ignored
		var tiny: Dictionary = Zones.new_zone(w, "parking")
		var q0: Vector2i = p0 + Vector2i(20, 0)
		clear_area(map, q0, 3, 3)
		Zones.paint(w, "parking", tiny, q0)
		Zones.rebuild_parking(w)
		car2.park_zone = int(tiny.id)
		var sp2: Array = w.find_parking(car2)
		check("a zone smaller than the vehicle is ignored (it parks in one it fits)", sp2.size() == 3 and pz.cells.has(map.idx(sp2[2])), sp2)
		Zones.delete(w, "parking", tiny)
		w.remove_vehicle(car2)
	Zones.delete(w, "parking", pz)
	Zones.rebuild_parking(w)

	# ------------------------------------------------------------ power
	var car3 = w.spawn_vehicle("car", map.nearest_passable(w.base_center + Vector2i(-14, -12)), 0.0)
	var conn: Vector2i = map.nearest_passable(car3.mount_cell(car3.parts[0].mount) + Vector2i(3, 0))
	map.set_furn(conn, "f_cable_connector")
	var batc: Vector2i = map.nearest_passable(conn + Vector2i(1, 1))
	map.set_furn(batc, "f_battery")
	w.grid.scan()
	w.grid.stored = w.grid.capacity()
	if car3 != null:
		for p in car3.parts:
			if V.battery_kj(p.id) > 0.0:
				p.fuel = 0.0
		w.grid.link(car3, conn, "jumper_cable")
		Game.time += 3600.0
		w.grid.last_t = Game.time - 3600.0
		w.grid.tick()
		print("  grid links ", w.grid.links.keys(), " linked ", w.grid.linked_vehicles().size(), " cap ", VS.battery_cap(car3), " has_grid ", w.grid.has_grid(), " last_t ", w.grid.last_t, " now ", Game.time, " stored ", w.grid.stored)
		if cbn():   # (Cataclysm's own content)
			check("a vehicle plugged into the grid is charged from the grid's batteries", VS.battery_left(car3) > 500.0 and w.grid.stored < w.grid.capacity(), [VS.battery_left(car3), w.grid.stored])
		w.grid.unlink(car3)
		# a battery charger switched on with nothing on it draws nothing
		var ch = null
		for pid in ["recharge_station", "veh_charger"]:
			if V.info(pid).size() > 0 and ch == null:
				ch = car3.add_part(pid, car3.parts[0].mount)
		if ch != null:
			car3.dirty()
			ch["on"] = true
			check("a battery charger with nothing to charge draws no power", float(VS.power_balance(car3).use) == 0.0, VS.power_balance(car3))
		w.remove_vehicle(car3)
	# a grid battery taken apart keeps its share of the charge
	w.grid.scan()
	w.grid.stored = w.grid.capacity()
	var st0: float = w.grid.stored
	Construction.deconstruct(w, batc, rng)
	var cells: Array = map.items_at(batc).filter(func(it): return Power.is_cell(str(it.id)))
	var held := 0
	for it in cells:
		held += Power.charge(it)
	check("a grid battery taken apart: its battery keeps the charge", not cells.is_empty() and held > 0 and absf((st0 - w.grid.stored) - held) < 2.0, [held, st0, w.grid.stored])
	# …and building one from charged cells puts it back
	map.set_furn(batc, "f_battery")
	w.grid.scan()
	w.grid.stored = 0.0
	var bpx = Jobs.Blueprint.new()
	bpx.cell = batc
	bpx.charge = float(held)
	w.keep_battery_charge(bpx)
	check("…and a battery built from charged cells adds their charge to the grid", absf(w.grid.stored - held) < 2.0, [w.grid.stored, held])

	# ------------------------------------------------------------ glass and cover
	var shooter = w.survivors[2] if w.survivors.size() > 2 else s
	var a0: Vector2i = map.nearest_passable(w.base_center + Vector2i(26, -4))
	clear_area(map, a0 - Vector2i(1, 3), 14, 7)
	shooter.position = map.center(a0)
	for k in range(-2, 3):
		map.set_ter(a0 + Vector2i(4, k), "t_window")
	var hits := 0
	for i in 5:
		Combat._projectile(w, shooter, shooter.position, Vector2.RIGHT, map.T * 10.0)
	for k in range(-2, 3):
		if map.ter_id(a0 + Vector2i(4, k)) != "t_window":
			hits += 1
	check("a bullet through a closed window breaks the glass", hits >= 1 and map.ter_id(a0 + Vector2i(4, 0)) != "t_window", map.ter_id(a0 + Vector2i(4, 0)))
	clear_area(map, a0 - Vector2i(1, 3), 14, 7)
	for k in range(-2, 3):
		map.set_ter(a0 + Vector2i(4, k), "t_chainfence")
	var bal: Dictionary = Content.balance()
	var keep_cov = bal.get("cover_chance", 0.5)
	bal["cover_chance"] = 1.0
	var r1: Dictionary = Combat._projectile(w, shooter, shooter.position, Vector2.RIGHT, map.T * 10.0)
	bal["cover_chance"] = 0.0
	var r2: Dictionary = Combat._projectile(w, shooter, shooter.position, Vector2.RIGHT, map.T * 10.0)
	bal["cover_chance"] = 1.0
	shooter.position = map.center(a0 + Vector2i(3, 0))
	var r3: Dictionary = Combat._projectile(w, shooter, shooter.position, Vector2.RIGHT, map.T * 10.0)
	bal["cover_chance"] = keep_cov
	check("cover: a fence stops a bullet at 100% cover effectiveness", r1.end.x < map.center(a0 + Vector2i(5, 0)).x, r1.end)
	check("…none at 0%", r2.end.x > map.center(a0 + Vector2i(6, 0)).x, r2.end)
	check("…and never when shooting from right behind it", r3.end.x > map.center(a0 + Vector2i(6, 0)).x, r3.end)
	check("Cover effectiveness is a difficulty option (50% on Normal)", load("res://scripts/core/difficulty.gd").OPTIONS.any(func(o): return o.key == "cover" and o.label == "Cover effectiveness") and float(keep_cov) == 0.5)
	clear_area(map, a0 - Vector2i(1, 3), 14, 7)

	# ------------------------------------------------------------ Attack / Defend
	for x in w.survivors:
		x.stance = "defensive"
		x.priorities["combat"] = 2
	Game.set_controlled(s)
	w.team_order("attack")
	var others: Array = w.survivors.filter(func(x): return x != s)
	check("team order Attack: every follower goes aggressive", others.all(func(x): return x.stance == "aggressive") and w.team_stance == "aggressive")
	hud.open_team_orders()
	var bl: Array = hud.popup.find_children("*", "Button", true, false).map(func(b): return b.text)
	check("…and the team orders now offer Defend", bl.has("Defend") and not bl.has("Attack"), bl)
	hud.close_popup()
	w.team_order("defend")
	check("Defend: defensive", others.all(func(x): return x.stance == "defensive"))
	others[0].saved_stance = "flee"
	w.team_order("resume")
	check("Back to work: their own stances back", others[0].stance == "flee" and others[0].saved_stance == "" and w.team_stance == "")
	others[0].stance = "defensive"
	Game.set_controlled(null)

	# ------------------------------------------------------------ Sly Marbo
	var dm = load("res://scripts/ui/debug_menu.gd").new(w, hud)
	if dm != null:
		dm._add_marbo()
		var mb = w.survivors.filter(func(x): return x.sname == "Sly Marbo")
		check("Sly Marbo has every skill at 10", not mb.is_empty() and Content.skills.keys().all(func(k): return int(mb[0].skill(k)) >= 10), mb.size())
		for x in mb:
			x.alive = false
			w.survivors.erase(x)
			x.queue_free()
		dm.queue_free()

	# ------------------------------------------------------------ log tabs set in code
	var srcs := 0
	var calls := 0
	for f in _gd_files("res://scripts"):
		var txt: String = FileAccess.get_file_as_string(f)
		if not f.ends_with("lang_tool.gd"):
			srcs += txt.count("Game.msg(")
		calls += txt.count("Game.note(\"")
	check("every message says which log tab it goes to (Game.note(category, …))", srcs == 0 and calls > 300, [srcs, calls])
	Game.note("combat", "test combat line")
	check("…and lands there", Game.log[Game.log.size() - 1].cat == "combat")

	# ------------------------------------------------------------ texts
	check("attention tooltip", hud.attention_label.tooltip_text.begins_with("Noise attracts more attention to the outpost."))
	hud.toggle_menu("Exploration")
	await get_tree().process_frame
	var em = hud.menu
	var btxt: Array = em.find_children("*", "Button", true, false).map(func(b): return b.text)
	check("the raid button says Send raid", btxt.has("Send raid") and not btxt.has("Send expedition"), btxt)
	var spins: Array = em.find_children("*", "SpinBox", true, false)
	check("a box next to the scouting slider takes a longer range (km)", not spins.is_empty() and spins[0].max_value >= 30.0 and spins[0].suffix == "km")
	if not spins.is_empty():
		spins[0].value = 30.0
		check("…typed in, the trip goes that far", absf(em.scout_km - 30.0) < 0.1 and absf(Locations.trip_band(em.scout_h)[1] - 30.0) < 0.2, [em.scout_km, em.scout_h])
		check("…and the time it takes is shown", em.scout_time.text.contains("h"), em.scout_time.text)
	hud.toggle_menu("Exploration")

	# ------------------------------------------------------------ text size
	var lbl: Label = UIx.label("Hello", 14)
	add_child(lbl)
	var old_fs: float = Settings.font_scale
	Settings.font_scale = 1.5
	UIx.rescale_fonts(self, old_fs)
	check("Text size: labels on screen follow it", lbl.get_theme_font_size("font_size") == 21, lbl.get_theme_font_size("font_size"))
	Settings.font_scale = old_fs
	UIx.rescale_fonts(self, 1.5)
	check("…and come back", lbl.get_theme_font_size("font_size") == 14)
	lbl.queue_free()

	# ------------------------------------------------------------ game over: Esc
	Game.game_over = true
	hud.show_game_over()
	var ev := InputEventAction.new()
	ev.action = "cancel"
	ev.pressed = true
	w._unhandled_input(ev)
	check("game over: Esc closes the window", hud.popup == null or not is_instance_valid(hud.popup) or hud.popup.is_queued_for_deletion())
	await get_tree().process_frame
	w._unhandled_input(ev)
	check("…and opens the menu", hud.popup != null and is_instance_valid(hud.popup))
	hud.close_popup()
	Game.game_over = false

	finish()


func _gd_files(dir: String) -> Array:
	var out: Array = []
	var d := DirAccess.open(dir)
	if d == null:
		return out
	for f in d.get_files():
		if f.get_extension() == "gd":
			out.append(dir.path_join(f))
	for sub in d.get_directories():
		out.append_array(_gd_files(dir.path_join(sub)))
	return out
