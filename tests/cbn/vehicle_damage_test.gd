## Debug FPS and placing, hand-held guns blocked by their own car, run-overs
## that hurt cars, steering by Driving level, raid chains, vehicles found
## damaged, the cargo list, turrets without a control unit, armoured noses,
## cars on two wheels, and towing kept in saves.
extends "res://tests/lib/test_case.gd"
const V = preload("res://scripts/vehicles/vehicles.gd")
const VSys = preload("res://scripts/vehicles/vehicle_systems.gd")
const Combat = preload("res://scripts/game/combat.gd")
const Jobs = preload("res://scripts/game/jobs.gd")
const DebugMenu = preload("res://scripts/ui/debug_menu.gd")
const WildMap = preload("res://scripts/world/wild_map.gd")
const Exploration = preload("res://scripts/game/exploration.gd")
const VMenu = preload("res://scripts/ui/vehicles_menu.gd")
const S = preload("res://scripts/actors/survivor.gd")
var Drive = load("res://tests/cbn/vehicle_driving_test.gd").new()




func sim(w, secs: float, dt: float = 0.05) -> void:
	for i in int(secs / dt):
		w._tick(dt)


func run(main) -> void:
	var w = main.world
	var map = w.map
	var hud = main.hud
	w.horde.next_time = Game.time + 1e9
	w.horde.attention = 0.0
	w.env.next_change = Game.time + 1e9
	w.env.weather = "sunny"
	Drive.kill_all(w)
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
	Drive.park_all_others(w, [])

	# ------------------------------------------------------------ FPS / TPS
	hud.set_debug_mode(true)
	check("debug mode: the FPS/TPS readout shows", hud.perf_label != null and hud.perf_label.visible)
	var tc0: int = w.tick_count
	for i in 40:
		await get_tree().physics_frame
	hud._perf_t = 0.6
	hud._perf_tick(0.0)
	check("…frames and world ticks a second, and the tick's cost", hud.perf_label.text.begins_with("FPS ") and hud.perf_label.text.contains("TPS ") and w.tick_count > tc0, hud.perf_label.text)
	hud.set_debug_mode(false)
	check("…gone when debug mode is off", not hud.perf_label.visible)
	hud.set_debug_mode(true)

	# ------------------------------------------------------------ debug placing
	var menu = DebugMenu.new(w, hud)
	add_child(menu)
	await get_tree().process_frame
	w.set_tool({"mode": "select"})
	menu.item_list.select(0)
	menu.item_list.item_selected.emit(0)
	check("picking an item arms placing it (no Place button needed)", str(w.tool.get("mode", "")) == "debug_item")
	menu.mon_list.select(0)
	menu.mon_list.item_selected.emit(0)
	check("…a monster", str(w.tool.get("mode", "")) == "debug_monster")
	menu.tile_list.select(0)
	menu.tile_list.item_selected.emit(0)
	check("…a tile", str(w.tool.get("mode", "")) == "debug_tile")
	menu.veh_list.select(0)
	menu.veh_list.item_selected.emit(0)
	check("…a vehicle", str(w.tool.get("mode", "")) == "debug_vehicle")
	menu.veh_status.select(1)
	menu.veh_status.item_selected.emit(1)
	check("…changing its options re-arms it with them", str(w.tool.get("mode", "")) == "debug_vehicle" and int(w.tool.get("status", 0)) == -1)
	menu._give_item()
	check("another button after it: placing stops", str(w.tool.get("mode", "")) == "select")
	# placing while controlling someone
	var area: Vector2i = Drive.clear_area(w, w.base_center + Vector2i(0, 30), 70, 18)
	a.position = map.center(area + Vector2i(-20, 0))
	b.position = map.center(area + Vector2i(-20, 2))
	Game.set_controlled(a)
	var item_id: String = "rock" if Content.items.has("rock") else str(Content.items.keys()[0])
	w.set_tool({"mode": "debug_item", "id": item_id, "n": 1})
	check("a debug tool in hand: the mouse isn't for shooting", not w.mouse_for_control())
	var spot: Vector2i = area + Vector2i(-15, 3)
	var n_before: int = map.items.get(map.idx(spot), []).size()
	w.drag_start = spot
	w.dragging = true
	w._apply_tool(w.tool_cells(spot))
	check("…placing works while controlling someone", map.items.get(map.idx(spot), []).size() > n_before)
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	ev.position = Vector2(10, 10)
	w._unhandled_input(ev)
	check("…left-clicks reach the placing tool under direct control", w.dragging)
	w.dragging = false
	w.set_tool({"mode": "select"})
	check("no tool: the mouse is for shooting again", w.debug_tool_on() == false)
	Game.set_controlled(null)
	# teleport everyone selected
	w.group_sel = [a, b]
	w.selected = a
	w.set_tool({"mode": "debug_teleport"})
	var dest: Vector2i = area + Vector2i(10, 0)
	w._apply_tool([dest])
	check("teleport moves every selected survivor", a.position.distance_to(map.center(dest)) < map.T * 2.5 and b.position.distance_to(map.center(dest)) < map.T * 2.5,
		[a.cell(), b.cell(), dest])
	check("…side by side", a.cell() != b.cell())
	w.set_tool({"mode": "select"})
	w.group_sel = []
	menu.queue_free()

	# ------------------------------------------------------------ shooting out of a car
	Drive.kill_all(w)
	var car = Drive.ready_car(w, "car", area + Vector2i(0, 0), 0.0, null)
	car.board(a, car.free_seat(false), false)
	var blocked := 0
	for k in 8:
		var r: Dictionary = Combat._projectile(w, a, a.position, Vector2.from_angle(k * TAU / 8.0), map.T * 10.0)
		if r.get("veh") == car:
			blocked += 1
	check("a hand-held gun fired from inside a car hits the car (doors, panels, glass)", blocked >= 4, blocked)
	car.unboard(a)
	w.remove_vehicle(car)
	var ac = Drive.ready_car(w, "armored_car", area + Vector2i(0, 0), 0.0, null)
	var tur_seat := -1
	for i in ac.parts.size():
		if V.has_flag(ac.parts[i].id, "SEAT") and ac.parts_at(ac.parts[i].mount).any(func(p): return V.has_flag(p.id, "TURRET")):
			tur_seat = i
	ac.board(a, tur_seat, false)
	check("(sat under the armoured car's turret)", a.manned_turret() != null)
	var own_hits := 0
	for k in 8:
		var r2: Dictionary = Combat._projectile(w, a, a.position, Vector2.from_angle(k * TAU / 8.0), map.T * 10.0)
		if r2.get("veh") == ac:
			own_hits += 1
	check("…a turret fires over its own vehicle", own_hits == 0, own_hits)

	# ------------------------------------------------------------ turrets without a control unit
	var tps: Array = VSys.turrets(ac)
	var st0: Dictionary = VSys.turret_status(ac, tps[0])
	check("turret list: no control unit means not automatic", not st0.controls and VSys.auto_turrets(ac).is_empty())
	var manned_tp = a.manned_turret()
	var stm: Dictionary = VSys.turret_status(ac, manned_tp)
	check("…the one with a survivor under it shows who mans it", stm.gunner == a)
	VSys.set_turret_auto(ac, tps[0], true)
	check("…no automatic switch without a control unit", not tps[0].has("auto"))
	# ammo counter
	var g: Dictionary = S.turret_gun(manned_tp)
	g.ammo = "556"
	g.loaded = 50
	ac.cargo_add([{"id": "556", "n": 120}])
	var st2: Dictionary = VSys.turret_status(ac, manned_tp)
	check("…ammo: loaded and spare (in the cargo)", st2.loaded == 50 and st2.spare >= 120, st2)
	ac.unboard(a)
	# an unmanned, loaded turret without controls doesn't fire
	for tp in tps:
		var tg: Dictionary = S.turret_gun(tp)
		tg.ammo = "556"
		tg.loaded = 50
	var z = w.spawn_monster("mon_zombie", area + Vector2i(8, 4), false)
	sim(w, 4.0)
	check("…unmanned, it doesn't fire on its own", tps.all(func(tp): return int(S.turret_gun(tp).loaded) == 50), tps.map(func(tp): return S.turret_gun(tp).loaded))
	z.hp = 0.0
	z.die()
	w.remove_vehicle(ac)
	a.position = map.center(area + Vector2i(-20, 0))

	# ------------------------------------------------------------ run-overs
	Drive.kill_all(w)
	var res := {}
	for vid in ["car", "humvee"]:
		var road: Vector2i = Drive.clear_area(w, w.base_center + Vector2i(0, 30), 110, 16)
		var vh = Drive.ready_car(w, vid, road + Vector2i(-48, 0), 0.0, a)
		var hp0 := 0.0
		for p in vh.parts:
			hp0 += float(p.hp)
		for k in 12:
			w.spawn_monster("mon_zombie", road + Vector2i(-20 + (k / 3) * 2, -1 + k % 3), false)
		vh.v = 14.0
		vh.throttle = 0.6
		vh.steer = 0.0
		var vmin := 99.0
		for i in 80:
			w._tick(0.05)
			if i > 20:
				vmin = min(vmin, absf(vh.v))
		var hp1 := 0.0
		for p in vh.parts:
			hp1 += float(p.hp)
		res[vid] = [vmin, hp0 - hp1]
		vh.unboard(a)
		w.remove_vehicle(vh)
		Drive.kill_all(w)
	check("a car hitting a dozen zombies is slowed to a crawl", res.car[0] < 6.0, res)
	check("…and badly knocked about", res.car[1] > 120.0, res)
	check("an armoured Humvee keeps going", res.humvee[0] > 6.5, res)   # (torque-limited, it picks up speed again slower)
	check("…with some wear", res.humvee[1] > 20.0, res)

	# ------------------------------------------------------------ steering
	var car2 = Drive.ready_car(w, "car", area + Vector2i(0, 0), 0.0, a)
	a.skills["driving"] = 0
	var s0: float = car2._max_steer()
	var g0: float = car2._driver_grip()
	a.skills["driving"] = 10
	var s10: float = car2._max_steer()
	var g10: float = car2._driver_grip()
	check("Driving 10 turns the wheels twice as far as an untrained driver", s10 / s0 > 2.0, [s0, s10])
	check("…and uses nearly all the grip there is at speed (not 80%)", g10 >= 0.95 and g0 > 1.15, [g0, g10])
	car2.unboard(a)
	w.remove_vehicle(car2)

	# ------------------------------------------------------------ found vehicles
	var drv := 0
	var mint := 0
	var N := 150
	var cc: Vector2i = area
	for i in N:
		var vid2: String = V.pick_from_group("city_vehicles", w.rng)
		if vid2 == "" or not V.land_vehicle(vid2):
			vid2 = "car"
		var fv = w.spawn_vehicle(vid2, cc, 0.0, -1, -1)
		var batt_ok: bool = VSys.battery_cap(fv) <= 0.0 or VSys.battery_left(fv) > VSys.battery_cap(fv) * 0.05
		if fv.why_not_drivable() == "" and batt_ok:
			drv += 1
		if fv.condition() > 0.999:
			mint += 1
		w.remove_vehicle(fv)
	check("vehicles found in the world: most don't drive (%d of %d do)" % [drv, N], drv < N * 0.45)
	check("…perfect ones are rare (%d of %d)" % [mint, N], mint < N * 0.1 and mint >= 1)
	var asnew = w.spawn_vehicle("car", cc, 0.0, 0, 50)
	check("…'as new' still means as new", asnew.condition() > 0.999)
	# a car on two wheels
	var wheels: Array = asnew.parts.filter(func(p): return V.has_flag(p.id, "WHEEL"))
	wheels[0].hp = 0.0
	wheels[1].hp = 0.0
	asnew.dirty()
	check("a car with two wheels gone doesn't drive", asnew.why_not_drivable() != "", asnew.why_not_drivable())
	w.remove_vehicle(asnew)
	var bike = w.spawn_vehicle("bicycle", cc, 0.0, 0, 50) if Content.vehicle_protos.has("bicycle") else null
	if bike != null:
		bike.hotwired = true
		check("…a bicycle on its two still does", not bike.why_not_drivable().begins_with("unbalanced"), bike.why_not_drivable())
		w.remove_vehicle(bike)

	# ------------------------------------------------------------ cargo
	var cv = Drive.ready_car(w, "car", area + Vector2i(0, 0), 0.0, null)
	cv.locked = false
	var cp = null
	for p in cv.parts:
		if V.cargo_l(p.id) > 0.0 and not cv.broken(p):
			cp = p
			break
	cp.items.append({"id": item_id, "n": 3})
	var txt: String = VMenu.cargo_text(cv)
	check("cargo list: every cargo space and what's in it", txt.contains(Content.item_name(item_id, 3)) and txt.contains(V.pname(cp.id)), txt.substr(0, 200))
	a.position = map.center(cv.mount_cell(cp.mount)) + Vector2(0, map.T * 1.2)
	var had: int = a.inventory.filter(func(it): return it.id == item_id).reduce(func(acc, it): return acc + int(it.n), 0)
	hud._ctx = PopupMenu.new()
	hud.add_child(hud._ctx)
	hud._ctx_actions = []
	hud._ctx_group = []
	hud._stow_ctx(a, cv, cv.mount_cell(cp.mount))
	var labels: Array = []
	for i in hud._ctx.item_count:
		labels.append(hud._ctx.get_item_text(i))
	check("right-click a cargo space: 'Take out of…'", labels.any(func(t): return t.begins_with("Take out of the")), labels)
	a.give_order(Jobs.VehicleUnstowJob.new(cv, cp, item_id))
	sim(w, 6.0)
	var now_n: int = a.inventory.filter(func(it): return it.id == item_id).reduce(func(acc, it): return acc + int(it.n), 0)
	check("…the survivor takes them out into their pack", now_n == had + 3 and not cp.items.any(func(it): return it.id == item_id), [had, now_n])
	hud._ctx.queue_free()
	hud._ctx = null
	# towing kept in saves
	var cv2 = w.spawn_vehicle("car", area + Vector2i(-12, 0), 0.0, 0, 50)
	cv.towing = cv2
	cv2.tow_by = cv
	check("towing goes into the save", int(cv.to_data().get("tows", 0)) == int(cv2.uid))
	cv.towing = null
	cv2.tow_by = null
	w.remove_vehicle(cv2)
	w.remove_vehicle(cv)

	# ------------------------------------------------------------ armoured noses
	# (a tileset that draws the humvee: Undead People; Outpost 6's own draws only the base game's vehicles)
	var ts_was: String = Content.tileset_name
	if Content.available_tilesets().has("MSX++UnDeadPeopleEdition"):
		Content.load_tileset("MSX++UnDeadPeopleEdition")
	var ts = Content.tileset
	if ts != null and not ts.ascii and ts.id != "outpost6":
		var hv = w.spawn_vehicle("humvee", area, 0.0, 0, 50)
		var front: Array = hv.parts.filter(func(p): return V.location(p.id) == "armor")
		var ids: Array = hv._sprite_ids(str(front[0].id))
		var rid: String = ""
		for cand in ids:
			if ts.has_tile(cand):
				rid = cand
				break
		var def: Dictionary = ts.tiles[ts.resolve(rid)]
		var layer: Array = def.fg if not def.fg.is_empty() else def.bg
		var sp = ts._sprite_keyed(ts._pick(layer, 0)[0])
		check("armour plating can be drawn over its frame (black keyed out)", sp != null and sp[0] is ImageTexture)
		w.remove_vehicle(hv)
	Content.load_tileset(ts_was)

	# ------------------------------------------------------------ raid chains
	var l1: Dictionary = WildMap.make_location("field", w.rng)
	var l2: Dictionary = WildMap.make_location("forest", w.rng)
	l1.distance_km = 2.0
	l2.distance_km = 4.0
	w.expl.known.append(l1)
	w.expl.known.append(l2)
	check("a chain goes closest first", Exploration.chain_order([l2, l1])[0] == l1)
	check("…km: out to the first, a quarter of the next, home from the last", absf(Exploration.chain_km([l1, l2]) - (2.0 + 4.0 * 0.25 + 4.0)) < 0.01, Exploration.chain_km([l1, l2]))
	var party: Array = [w.survivors[2], w.survivors[3]]
	for s in party:
		s.position = map.center(w.arrival_cell())
	w.expl.send_expedition(l1, party, {}, null, [l2])
	var g1: Dictionary = w.expl.groups[w.expl.groups.size() - 1]
	check("the expedition carries the rest of its chain", g1.get("chain", []).size() == 1)
	for s in party:
		w.detach_survivor(s)
	g1.walking_out = false
	g1.until = Game.time
	w.expl.tick()
	check("it reaches the first place", main.site_world != null and main.site_group.loc == l1)
	if main.site_world != null:
		main.end_expedition()
		check("leaving it with more on the list: where next?", hud.popup != null and is_instance_valid(hud.popup) and Game.paused)
		var on_btn = null
		var home_btn = null
		for n in hud.popup.find_children("*", "Button", true, false):
			if n.text.begins_with("On to the"):
				on_btn = n
			elif n.text.begins_with("Head home"):
				home_btn = n
		check("…on to the next, or home", on_btn != null and home_btn != null)
		if on_btn != null:
			on_btn.pressed.emit()
			var g2 = null
			for gg in w.expl.groups:
				if gg.get("loc") == l2:
					g2 = gg
			check("on to the next place: travelling there", g2 != null and g2.kind == "travel" and not Game.paused)
			if g2 != null:
				var want: float = w.expl.travel_hours(l2) * 0.25 * 3600.0
				check("…a quarter of its distance away (time)", absf((g2.until - g2.left) - want) < 60.0, [(g2.until - g2.left) / 3600.0, want / 3600.0])
				check("…difficulty and loot still go by the real distance", float(g2.loc.distance_km) == 4.0)
				g2.until = Game.time
				w.expl.tick()
				check("it reaches the next place", main.site_world != null and main.site_group.loc == l2)
				if main.site_world != null:
					main.end_expedition()
					var g3 = null
					for gg in w.expl.groups:
						if gg.get("loc") == l2:
							g3 = gg
					check("the last place: home from there (its whole distance)", g3 != null and g3.kind == "return" and absf((g3.until - g3.left) - w.expl.travel_hours(l2) * 3600.0) < 60.0)
	finish()
