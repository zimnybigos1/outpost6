## Driving: scraping along walls, pushing from a standstill, turning about the
## rear axle, direct orders before fighting, turrets on and off, right-click
## menus, walk / drive here, headlights, and vehicle speeds.
## Its helpers (clear_area, ready_car, kill_all, ...) set up vehicle scenes
## for other tests too.
extends "res://tests/lib/test_case.gd"
const V = preload("res://scripts/vehicles/vehicles.gd")
const VS = preload("res://scripts/vehicles/vehicle_systems.gd")
const Jobs = preload("res://scripts/game/jobs.gd")
const ItemGroups = preload("res://scripts/core/itemgroups.gd")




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
		for k in s.priorities:
			s.priorities[k] = 0


func ready_car(w, vid: String, c: Vector2i, face: float, drv):
	var vh = w.spawn_vehicle(vid, c, face, 0, 100)
	for p in vh.parts:
		if V.battery_kj(p.id) > 0.0:
			p.fuel = V.battery_kj(p.id)
	if drv != null:
		vh.board(drv, vh.free_seat(true), true)
		for i in 80:
			w._tick(0.05)
			if vh.engine_on:
				break
	return vh


func ctx_texts(hud) -> Array:
	var out: Array = []
	if hud._ctx == null:
		return out
	for i in hud._ctx.item_count:
		out.append(hud._ctx.get_item_text(i))
	return out


func run(main) -> void:
	var w = main.world
	var map = w.map
	var hud = main.hud
	w.horde.next_time = Game.time + 1e9
	w.horde.attention = 0.0
	w.env.next_change = Game.time + 1e9
	w.env.weather = "sunny"
	w.env.temperature = 18.0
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
	var drv = w.survivors[0]
	park_all_others(w, [drv])

	# ------------------------------------------------------------ scraping along a wall
	var area: Vector2i = clear_area(w, w.base_center + Vector2i(0, 26), 70, 22)
	var wall_y: int = area.y - 4
	for x in range(area.x - 34, area.x + 35):
		map.set_ter(Vector2i(x, wall_y), "t_wall")
	var car = ready_car(w, "car", area + Vector2i(-22, 0), -deg_to_rad(18.0), drv)
	check("engine running", car.engine_on, car.engine_fail_msg)
	car.v = 9.0
	car.throttle = 0.5
	car.steer = 0.0
	var start: Vector2 = car.position
	var _scraped := false
	for i in 60:
		car.tick(0.05)
		if car.stop_why == "" and car.position.y < start.y - map.T * 2.0:
			_scraped = true
	var moved: float = car.position.x - start.x
	print("  scrape: moved %.1f tiles along, v %.1f, facing %.1f deg, stop '%s'" % [moved / map.T, car.v, rad_to_deg(car.facing), car.stop_why])
	check("glancing into a wall it scrapes along instead of stopping", moved > map.T * 6.0 and car.v > 1.5, [moved / map.T, car.v])
	check("…and stays out of the wall", map.cell_at(car.center_point()).y > wall_y)
	# head on: still a crash
	car.position = map.center(area + Vector2i(0, 2))
	car.facing = -PI / 2.0
	car.slide = Vector2.ZERO
	car.dirty()
	car.v = 8.0
	car.throttle = 0.0
	for i in 40:
		car.tick(0.05)
		if car.v == 0.0:
			break
	check("head on it still crashes and stops", absf(car.v) < 0.5, [car.v, car.stop_why])

	# ------------------------------------------------------------ pushing from a standstill
	area = clear_area(w, w.base_center + Vector2i(0, 26), 70, 22)
	car = ready_car(w, "car", area, 0.0, drv)
	var front: Vector2i = car.mount_cell(Vector2i(int(car.stats().xmax), 0))
	var z = w.spawn_monster("mon_zombie", front, true)
	z.position = car.mount_point(Vector2i(int(car.stats().xmax), 0))
	z.stun_t = 30.0 if z.get("stun_t") != null else 0.0
	car.v = 0.0
	var p0: Vector2 = car.position
	for i in 60:
		car.throttle = 0.6
		car.tick(0.05)
	print("  zombie on the bonnet: car moved %.1f tiles, stop '%s'" % [car.position.distance_to(p0) / map.T, car.stop_why])
	check("a zombie standing on it doesn't stop it from a standstill (it's shoved)", car.position.distance_to(p0) > map.T * 1.0)
	kill_all(w)
	# leaning on a fence from a standstill
	area = clear_area(w, w.base_center + Vector2i(0, 26), 70, 22)
	car = ready_car(w, "car", area, 0.0, drv)
	var fx: int = car.mount_cell(Vector2i(int(car.stats().xmax), 0)).x + 1
	var fence_t: String = "t_door_c"
	for y in range(area.y - 3, area.y + 4):
		map.set_ter(Vector2i(fx, y), fence_t)
	car.v = 0.0
	for i in 400:
		car.throttle = 1.0
		car.tick(0.05)
		if map.ter_id(Vector2i(fx, area.y)) != fence_t or map.ter_id(Vector2i(fx, area.y + 1)) != fence_t or map.ter_id(Vector2i(fx, area.y - 1)) != fence_t:
			break
	var broke: bool = false
	for y in range(area.y - 3, area.y + 4):
		if map.ter_id(Vector2i(fx, y)) != fence_t:
			broke = true
	print("  pushing on a %s (move cost %d, vehicle-solid %d, bash %s): broke %s, stop '%s', moved to x %d (fence %d)" % [fence_t, map.move_cost_raw(Vector2i(fx, area.y)), map.veh_solid(map.idx(Vector2i(fx, area.y))), str(map.bash_info_raw(Vector2i(fx, area.y))), str(broke), car.stop_why, car.mount_cell(Vector2i(int(car.stats().xmax), 0)).x, fx])
	check("a car leaning on a door from a standstill pushes through it", broke)
	car.unboard(drv)
	# a tank against a brick wall
	area = clear_area(w, w.base_center + Vector2i(0, 26), 70, 22)
	var tank = ready_car(w, "tank_m60_patton", area, 0.0, drv)
	var tx: int = tank.mount_cell(Vector2i(int(tank.stats().xmax), 0)).x + 1
	for y in range(area.y - 6, area.y + 7):
		map.set_ter(Vector2i(tx, y), "t_brick_wall" if Content.tidx("t_brick_wall") >= 0 else "t_wall")
	var wall_id: String = map.ter_id(Vector2i(tx, area.y))
	for i in 600:
		tank.throttle = 1.0
		tank.tick(0.05)
		if map.ter_id(Vector2i(tx, area.y)) != wall_id or map.ter_id(Vector2i(tx, area.y + 1)) != wall_id or map.ter_id(Vector2i(tx, area.y - 1)) != wall_id:
			break
	var tbroke := false
	for y in range(area.y - 6, area.y + 7):
		if map.ter_id(Vector2i(tx, y)) != wall_id:
			tbroke = true
	check("a tank pushes through a brick wall", tbroke, tank.stop_why)
	tank.unboard(drv)
	sim(w, 0.5)

	# ------------------------------------------------------------ turning
	area = clear_area(w, w.base_center + Vector2i(0, 26), 90, 40)
	car = ready_car(w, "car", area + Vector2i(-20, 0), 0.0, drv)
	drv.skills["driving"] = 8
	var st: Dictionary = car.stats()
	var rear_l: Vector2 = Vector2(float(st.wx_min), (st.ymin + st.ymax) * 0.5) * map.T
	var r0: Vector2 = car.position + rear_l.rotated(car.facing)
	car.v = 3.0
	car.steer = 1.0
	car.throttle = 0.1
	car.tick(0.05)
	var r1: Vector2 = car.position + rear_l.rotated(car.facing)
	var mv: Vector2 = r1 - r0
	var side: float = absf(mv.normalized().dot(Vector2(cos(car.facing), sin(car.facing)).orthogonal())) if mv.length() > 0.01 else 0.0
	print("  turning: rear axle moved %.2f px, %.2f of it sideways" % [mv.length(), side])
	check("it turns about its rear axle (the back doesn't slide sideways)", mv.length() > 0.1 and side < 0.15, side)
	# a skilled driver on a dry road doesn't skid; on ice everyone slides outwards
	car.v = 18.0
	car.slide = Vector2.ZERO
	for i in 10:
		car.steer = 1.0
		car.throttle = 0.2
		car.tick(0.05)
	check("a skilled driver at speed on a dry road turns without skidding", car.lost_t <= 0.0, car.lost_t)
	# (a skilled driver reads ice too and doesn't skid; a novice does)
	w.env.snow = 10.0
	car._tm = {}
	car.v = 18.0
	var lost_skilled := false
	for i in 16:
		car.steer = 1.0
		car.throttle = 0.2
		car.tick(0.05)
		lost_skilled = lost_skilled or car.lost_t > 0.0
	check("a skilled driver (8) reads the ice and keeps control", not lost_skilled)
	drv.skills["driving"] = 0
	car.skid_cd = 0.0
	car._tm = {}
	car.v = 18.0
	car.slide = Vector2.ZERO
	var _f_before: float = car.facing
	var lost := false
	var steer_at := 0.0
	var moved_while_lost := 0.0
	var first_done := false
	for i in 16:
		car.steer = 1.0 if not lost else -1.0   # (once it's gone, steering back does nothing)
		car.throttle = 0.2
		car.tick(0.05)
		if car.lost_t > 0.0 and not lost:
			lost = true
			steer_at = car.wheel
		elif lost and not first_done:
			if car.lost_t > 0.0:
				moved_while_lost = maxf(moved_while_lost, absf(car.wheel - steer_at))
			else:
				first_done = true
	w.env.snow = 0.0
	print("  on ice: lost control %s, wheel %.2f, moved while out of control %.2f, slide %s" % [str(lost), steer_at, moved_while_lost, str(car.slide)])
	# (a skid is a moment out of control, not a fling sideways)
	drv.skills["driving"] = 8
	check("on ice a novice's hard turn loses control: the wheel stays put, no fling sideways", lost and moved_while_lost < 0.01 and car.slide.length() < 0.1, [lost, steer_at, moved_while_lost, car.slide])
	car.unboard(drv)
	sim(w, 0.5)

	# ------------------------------------------------------------ direct orders first
	area = clear_area(w, w.base_center + Vector2i(0, 26), 70, 22)
	car = w.spawn_vehicle("car", area, 0.0, 0, 50)
	var gunman = w.survivors[1]
	park_all_others(w, [gunman])
	var gun := "glock_19" if Content.items.has("glock_19") else "m1911"
	var gi = ItemGroups.make(gun, 1)
	ItemGroups._load_gun(gi)
	gunman.inventory_add(gi)
	gunman.wield = gunman.inventory.find(gi)
	gunman.position = map.center(area + Vector2i(0, 6))
	var z2 = w.spawn_monster("mon_zombie", area + Vector2i(14, 6), true)
	z2.hp = 99999.0
	var zh: float = z2.hp
	gunman.give_order(Jobs.VehicleUseJob.new(car, "board"))
	for i in 200:
		w._tick(0.05)
		z2.position = map.center(area + Vector2i(14, 6))
		if gunman.in_vehicle == car:
			break
	check("ordered into a car with a zombie in range, they get in (no stopping to shoot)", gunman.in_vehicle == car, gunman.job_text)
	check("…without firing on the way", z2.hp == zh, [zh, z2.hp])
	car.unboard(gunman)
	kill_all(w)
	w.remove_vehicle(car)

	# ------------------------------------------------------------ turrets one by one
	area = clear_area(w, w.base_center + Vector2i(0, 26), 70, 22)
	var tc = w.spawn_vehicle("car", area, 0.0, 0, 50)
	var t1 = tc.add_part("m249", Vector2i(-1, 0))
	tc.add_part("controls_turret", Vector2i(-1, 0))
	var t2 = tc.add_part("m249", Vector2i(0, 1))
	tc.dirty()
	for p in tc.parts:
		if V.battery_kj(p.id) > 0.0:
			p.fuel = V.battery_kj(p.id)
	VS.electrics(tc, 1.0)
	check("turrets fire on their own unless switched off (the default)", bool(t1.get("auto", true)) and bool(t2.get("auto", true)))
	var cpu = VS.cpu_for(tc, t1)
	var ids: Array = cpu.compatible_ammo()
	if not ids.is_empty():
		for p in tc.parts:
			if V.cargo_l(p.id) > 0.0:
				p.items.append({"id": str(ids[0]), "n": 400})
				break
	VS.set_turret_auto(tc, t1, false)
	var gunner = w.survivors[2]
	tc.board(gunner, tc.parts.find(part_seat(tc, Vector2i(0, 1))), false)
	VS.set_turret_auto(tc, t2, false)
	for s in w.survivors:
		if s != gunner:
			s.position = map.center(map.nearest_passable(w.base_center + Vector2i(0, -30)))
	var z3 = w.spawn_monster("mon_zombie", area + Vector2i(0, 8), true)
	z3.hp = 99999.0
	var h3: float = z3.hp
	w.hold_fire = false
	for i in 120:
		w._tick(0.05)
		z3.position = map.center(area + Vector2i(0, 8))
	check("switched off: neither the automatic turret nor its gunner fires (even on fire at will)", z3.hp == h3, [h3, z3.hp])
	VS.set_turret_auto(tc, t2, true)
	for i in 160:
		w._tick(0.05)
		z3.position = map.center(area + Vector2i(0, 8))
	check("switched back on, the gunner fires (fire at will)", z3.hp < h3, gunner.job_text)
	w.team_order("hold_fire")
	for i in 10:
		w._tick(0.05)
	var h4: float = z3.hp
	for i in 80:
		w._tick(0.05)
		z3.position = map.center(area + Vector2i(0, 8))
	check("hold fire still wins over a switched-on turret", z3.hp == h4, [h4, z3.hp])
	w.team_order("fire_at_will")
	# the turrets in the vehicles screen
	hud.open_vehicles(tc)
	await get_tree().process_frame
	var vm = hud.menu
	vm._fill_stats()
	check("the Vehicles screen lists turrets (a link)", vm.stats.text.contains("[url=turrets]Turrets 2"), vm.stats.text)
	vm._on_stat("turrets")
	var sel1: Vector2i = vm.sel
	vm._on_stat("turrets")
	check("clicking it cycles through the turret tiles", sel1 != vm.sel and [sel1, vm.sel].has(t1.mount) and [sel1, vm.sel].has(t2.mount), [sel1, vm.sel])
	vm._show_turrets = true
	vm._sys_sig = ""
	vm._fill_systems()
	var cbs := 0
	var rows := 0
	for c in _all_children(vm.sys_box):
		if (c is CheckBox or c is Label) and str(c.text).contains("M249"):
			rows += 1
			if c is CheckBox:
				cbs += 1
	# (only a turret with a turret control unit gets a switch)
	var with_ctl: int = VS.turrets(tc).filter(func(p): return VS.has_controls(tc, p)).size()
	check("…and lists each turret, a switch for each automatic one", rows == 2 and cbs == with_ctl, [rows, cbs, with_ctl])
	hud.close_menus()
	tc.unboard(gunner)
	kill_all(w)

	# ------------------------------------------------------------ right-click menus
	w.select(null)
	hud.open_context(null, tc.mount_cell(Vector2i(-1, 0)))
	var tx2: Array = ctx_texts(hud)
	check("nobody selected: right-click a vehicle for its screen", tx2.any(func(t): return str(t).contains("Vehicle info")), tx2)
	check("…or to take over an automatic turret", tx2.any(func(t): return str(t).begins_with("Control")), tx2)
	var a = w.survivors[0]
	var b = w.survivors[1]
	tc.board(a, tc.free_seat(true), true)
	tc.board(b, tc.free_seat(false), false)
	sim(w, 0.5)
	var outside: Vector2i = area + Vector2i(0, 8)
	hud.open_group_context([a, b], outside)
	var tx3: Array = ctx_texts(hud)
	check("several selected, in a car, right-click outside: Walk here and Drive here", tx3.any(func(t): return str(t).begins_with("Walk here")) and tx3.any(func(t): return str(t).begins_with("Drive here")), tx3)
	hud.open_group_context([a, b], tc.mount_cell(Vector2i(0, 0)))
	var tx4: Array = ctx_texts(hud)
	check("…right-click their vehicle: Leave", tx4.any(func(t): return str(t).begins_with("Leave")), tx4)
	# do it: walk here
	hud.open_group_context([a, b], outside)
	for i in hud._ctx.item_count:
		if hud._ctx.get_item_text(i).begins_with("Walk here"):
			hud._on_ctx(hud._ctx.get_item_id(i))
	var best_a := 99.0
	var best_b := 99.0
	for i in 300:
		w._tick(0.05)
		best_a = min(best_a, a.cell().distance_to(outside))
		best_b = min(best_b, b.cell().distance_to(outside))
		if best_a < 2.5 and best_b < 2.5:
			break
	check("Walk here: they get out and walk there", a.in_vehicle == null and b.in_vehicle == null and best_a < 2.5 and best_b < 2.5, [best_a, best_b])
	hud.open_context(a, outside + Vector2i(2, 0))
	var tx5: Array = ctx_texts(hud)
	check("one survivor: it's called Walk here now", tx5.has("Walk here"), tx5)
	if hud._ctx != null:
		hud._ctx.hide()
	w.remove_vehicle(tc)

	# ------------------------------------------------------------ headlights in the light world
	area = clear_area(w, w.base_center + Vector2i(0, 26), 70, 22)
	car = w.spawn_vehicle("car", area, 0.0, 0, 50)
	for p in car.parts:
		if V.battery_kj(p.id) > 0.0:
			p.fuel = V.battery_kj(p.id)
	VS.electrics(car, 1.0)
	Game.time += fposmod(23.0 - Game.hour_of_day(), 24.0) * 3600.0
	VS.set_group(car, "headlights", true)
	w.lighting.update_now()
	var ahead: Vector2i = car.mount_cell(Vector2i(int(car.stats().xmax) + 4, 0))
	check("headlights light the road (for the darkness and for seeing)", w.lighting.src_light[map.idx(ahead)] > 3.5)
	check("…but aren't baked into the fixed light (drawn as lights of their own with smooth sight)", w.lighting.src_fixed[map.idx(ahead)] < 1.0, w.lighting.src_fixed[map.idx(ahead)])
	Game.time += fposmod(12.0 - Game.hour_of_day(), 24.0) * 3600.0
	w.remove_vehicle(car)

	# ------------------------------------------------------------ the vehicle maps, kept up to date
	area = clear_area(w, w.base_center + Vector2i(0, 26), 40, 20)
	var g4 = map.vehicle_grid(4)
	check("open ground is open to a 4-wide vehicle", not g4.is_point_solid(area))
	map.set_ter(area, "t_wall")
	g4 = map.vehicle_grid(4)
	check("a wall built there: closed at once (patched, not rebuilt)", g4.is_point_solid(area) and g4.is_point_solid(area + Vector2i(1, 0)) and not g4.is_point_solid(area + Vector2i(4, 0)))
	var full: Array = map._vg_full(4)
	var same := true
	for yy in range(-8, 9):
		for xx in range(-12, 13):
			var q: Vector2i = area + Vector2i(xx, yy)
			if full[0].is_point_solid(q) != g4.is_point_solid(q):
				same = false
	check("…exactly as a full rebuild would have it", same)
	check("vehicles see the wall too", map.veh_solid(map.idx(area)) == 1)
	map.set_ter(area, "t_pavement")
	check("…and it's gone again when it's gone", map.veh_solid(map.idx(area)) == 0 and not map.vehicle_grid(4).is_point_solid(area))

	# ------------------------------------------------------------ speed
	area = clear_area(w, w.base_center + Vector2i(0, 26), 100, 40)
	var vs: Array = []
	for k in 6:
		vs.append(w.spawn_vehicle(["car", "suv", "pickup"][k % 3], area + Vector2i(-36 + k * 10, -10), 0.0, 0, 50))
	var t0: int = Time.get_ticks_usec()
	for i in 100:
		for vh in vs:
			vh.tick(0.05)
	var idle_us: float = float(Time.get_ticks_usec() - t0) / 100.0 / vs.size()
	print("  an idle vehicle's tick: %.0f us" % idle_us)
	check("idle vehicles cost next to nothing (under 150 us a tick each)", idle_us < 150.0, idle_us)
	var dc = ready_car(w, "car", area + Vector2i(-30, 8), 0.0, drv)
	dc.drive_to(area + Vector2i(30, 8))
	sim(w, 1.0)
	t0 = Time.get_ticks_usec()
	var n := 0
	for i in 60:
		dc.tick(0.05)
		n += 1
	var drive_us: float = float(Time.get_ticks_usec() - t0) / n
	print("  an AI-driven car's tick: %.0f us (v %.1f)" % [drive_us, dc.v])
	check("an AI driver costs little (under 2.5 ms a tick)", drive_us < 2500.0, drive_us)
	dc.unboard(drv)

	finish()


func part_seat(vh, m: Vector2i):
	for p in vh.parts_at(m):
		if V.has_flag(p.id, "SEAT"):
			return p
	return null


func _all_children(n: Node) -> Array:
	var out: Array = []
	for c in n.get_children():
		out.append(c)
		out.append_array(_all_children(c))
	return out
