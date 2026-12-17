## The locations list, zooming out to the whole map, driving (learnt on
## trips, the best driver at the wheel), young trees, the survivor list
## order, the cart on raids, building and crafting on raids, number fields,
## tools for taking things apart and direct orders.
## suites: core cbn (the checks marked "if cbn()" are on Cataclysm's own content)
extends "res://tests/lib/test_case.gd"
const Jobs = preload("res://scripts/game/jobs.gd")
const IG = preload("res://scripts/core/itemgroups.gd")
const WildMap = preload("res://scripts/world/wild_map.gd")
const Exploration = preload("res://scripts/game/exploration.gd")
const Construction = preload("res://scripts/game/construction.gd")
const Disassembly = preload("res://scripts/game/disassembly.gd")
const VehicleTrips = preload("res://scripts/vehicles/vehicle_trips.gd")
const World = preload("res://scripts/world/world.gd")




func _ticks(w, n: int, dt: float = 0.05) -> void:
	for i in n:
		w._tick(dt)
		await get_tree().process_frame


func run(main) -> void:
	var w = main.world
	var hud = main.hud
	var map = w.map
	w.horde.next_time = Game.time + 1e9

	# ------------------------------------------------------------ locations list
	var la: Dictionary = WildMap.make_location("field", w.rng)
	var lb: Dictionary = WildMap.make_location("forest", w.rng)
	la.distance_km = 2.0
	lb.distance_km = 3.0
	lb["visited"] = 1
	w.expl.known.append(la)
	w.expl.known.append(lb)
	hud.toggle_menu("Exploration")
	await get_tree().process_frame
	var em = hud.menu
	var ra: int = em.shown.find(w.expl.known.find(la))
	var rb: int = em.shown.find(w.expl.known.find(lb))
	em.toggle_tick(ra)
	em.toggle_tick(rb)
	check("locations: tick boxes pick several places", em._selected().size() == 2 and la in em._selected() and lb in em._selected(), em._selected().size())
	check("…the box is drawn on the row", em.loc_list.get_item_icon(ra) == em.loc_list.get_theme_icon("checked", "CheckBox"))
	em.toggle_tick(rb)
	check("…and unticked again", em._selected() == [la])
	check("a place been to is [visited], not [cleared]", "[visited" in em.loc_list.get_item_text(rb) and not "cleared" in em.loc_list.get_item_text(rb), em.loc_list.get_item_text(rb))
	hud.toggle_menu("Exploration")

	# ------------------------------------------------------------ zoom
	w.set_zoom(0.01)
	check("zooming out: as far as the whole map fits", is_equal_approx(w.zoom_f, w.min_zoom()) and w.min_zoom() <= 0.75, [w.zoom_f, w.min_zoom()])
	w.set_zoom(1.5)

	# ------------------------------------------------------------ driving
	var crew: Array = [w.survivors[0], w.survivors[1], w.survivors[2]]
	for s in crew:
		s.skills["driving"] = 0
	crew[1].skills["driving"] = 4
	check("the best driver of a party", World.best_driver(crew) == crew[1])
	var car = w.spawn_vehicle("car", w.map.nearest_passable(w.arrival_cell() + Vector2i(0, -8)), 0.0)
	if car != null:
		w.group_sel = crew.duplicate()
		w.group_board(car)
		var wheel = null
		for s in crew:
			if s.job is Jobs.VehicleUseJob and int(s.job.seat) >= 0 and car.parts_at(car.parts[int(s.job.seat)].mount).any(func(o): return load("res://scripts/vehicles/vehicles.gd").has_flag(o.id, "CONTROLS")):
				wheel = s
		check("several put in a vehicle: the best driver takes the wheel", wheel == crew[1], wheel.sname if wheel else null)
		for s in crew:
			s._cancel_job()
		w.group_sel = []
		var trip := {"mode": "drive", "kmh": 30.0, "ids": [car.uid]}
		var loc := {"distance_km": 30.0}
		var slow: float = w.expl.travel_hours(loc, trip, 1.0, [crew[0]])
		var fast: float = w.expl.travel_hours(loc, trip, 1.0, crew)
		check("…a level-4 driver gets there 4% faster", absf(slow / fast - 1.04) < 0.001, [slow, fast])
		check("…on foot, no difference", w.expl.travel_hours(loc, {}, 1.0, crew) == w.expl.travel_hours(loc, {}, 1.0, []))
		var xp0: float = float(crew[1].xp.get("driving", 0.0))
		var lv0: float = crew[1].skill("driving")
		var other0: float = float(crew[0].xp.get("driving", 0.0))
		w.expl.drive_practice(crew, trip, 3.0)
		check("…the driver learns Driving on the road (not the passengers)", (float(crew[1].xp.get("driving", 0.0)) > xp0 or crew[1].skill("driving") > lv0) and float(crew[0].xp.get("driving", 0.0)) == other0)
		var sc: Dictionary = w.expl.scout_trip_info(car, 4.0, 2)
		check("scouts can take a vehicle", str(sc.get("mode", "")) == "drive", sc)
		check("…and get round the same ground quicker", w.expl.scout_speedup(crew, sc) > 1.5 and w.expl.scout_speedup(crew, {}) == 1.0, w.expl.scout_speedup(crew, sc))
		w.remove_vehicle(car)

	# ------------------------------------------------------------ young trees
	var young := ""
	for id in Content.terrain:
		if Content.as_array(Content.terrain[id].get("flags", [])).has("YOUNG"):
			young = id
			break
	var yc: Vector2i = w.map.nearest_passable(w.base_center + Vector2i(12, 12))
	if young != "":
		var was: String = map.ter_id(yc)
		map.set_ter(yc, young)
		check("a young tree can be chopped", w.choppable(yc) and w.designate(yc, "chop"), young)
		check("…quickly, for long sticks", str(w.chop_cfg(yc).get("time", "")) == "10 m")
		w.designations.erase(map.idx(yc))
		map.set_ter(yc, was)

	# ------------------------------------------------------------ the list's order
	var before: Array = w.survivors.duplicate()
	var away = before[1]
	w.detach_survivor(away)
	var fake := {"kind": "travel", "members": [away], "until": Game.time + 1e9, "left": Game.time}
	w.expl.groups.append(fake)
	w.renumber_survivors()   # (the list reordered while they're away)
	w.expl.groups.erase(fake)
	w.attach_survivor(away, w.arrival_cell())
	check("back from a trip: the survivor list keeps its order", w.survivors == before, w.survivors.map(func(s): return s.sname))

	# ------------------------------------------------------------ the cart on a raid
	var cart = null
	for vh in w.vehicles:
		if vh.vname.to_lower().contains("cart") and vh.draggable():
			cart = vh
	if cart == null:
		cart = w.spawn_vehicle("shopping_cart", w.map.nearest_passable(w.arrival_cell() + Vector2i(3, -3)), 0.0)
	var lc: Dictionary = WildMap.make_location("field", w.rng)
	lc.distance_km = 2.0
	w.expl.known.append(lc)
	var party: Array = [w.survivors[0], w.survivors[1]]
	w.expl.send_expedition(lc, party, {}, cart)
	var g: Dictionary = w.expl.groups[w.expl.groups.size() - 1]
	for i in 3000:
		w._tick(0.05)
		await get_tree().process_frame
		if not g.get("walking_out", true) or main.site_world != null:
			break
	check("setting out with a cart: it leaves with them (not left at home)", not (is_instance_valid(cart) and cart in w.vehicles), "still home")
	check("…and the trip's clock starts (never stuck at 0h)", not g.get("walking_out", true) or main.site_world != null)
	if main.site_world == null and g in w.expl.groups:
		g.until = Game.time
		w.expl.tick()
	check("…they get there, cart and all", main.site_world != null and main.site_world.vehicles.size() >= 1)

	# ------------------------------------------------------------ on the raid
	if main.site_world != null:
		var sw = main.site_world
		var sh = main.site_hud
		check("raids have Building and Crafting", sh.menu_btns.has("Building") and sh.menu_btns.has("Crafting"), sh.menu_btns.keys())
		sh.toggle_menu("Building")
		await get_tree().process_frame
		check("…the building menu says 'Only buildable'", sh.menu != null and sh.menu.only_have.text == "Only buildable")
		sh.toggle_menu("Building")
		check("…what's been learnt at home is known out there", is_same(sw.known_recipes, w.known_recipes))
		for m in sw.monsters.duplicate():
			m.alive = false
			m.queue_free()
		sw.monsters.clear()
		var s2 = sw.survivors[sw.survivors.size() - 1]
		for x in sw.survivors:
			x.skills["fabrication"] = 3
		for i in 6:
			s2.inventory.append(IG.make("log", 1))
		s2.inventory.append(IG.make("hatchet", 1))
		check("…materials in the party's packs count", sw.stock_count("log") >= 6)
		var bt = Jobs.Batch.new()
		bt.recipe_id = "wood_beam_from logs"
		bt.mode = "count"
		bt.target = 1
		sw.batches.append(bt)
		sw.team_order("work")
		Game.set_controlled(null)
		for i in 3000:
			sw._tick(0.1)
			if bt.status == "Done":
				break
		if cbn():   # (Cataclysm's own content)
			check("…crafting on a raid from what they carry", bt.status == "Done", bt.status)
		main.end_expedition()
		await get_tree().process_frame
		for gg in w.expl.groups.duplicate():
			gg.until = Game.time
		w.expl.tick()
		await _ticks(w, 20)
	Game.set_controlled(null)
	for s in w.survivors:
		s.position = map.center(w.map.nearest_passable(w.base_center))

	# ------------------------------------------------------------ number fields, Space
	var sb := SpinBox.new()
	hud.add_child(sb)
	check("number fields take what's typed straight away", sb.update_on_text_changed)
	sb.queue_free()
	var sp := InputEventKey.new()
	sp.keycode = KEY_SPACE
	sp.physical_keycode = KEY_SPACE
	sp.pressed = true
	check("Space never presses a button or ticks a box", not sp.is_action("ui_accept") and not sp.is_action("ui_select") and sp.is_action("pause"))

	# ------------------------------------------------------------ taking apart
	var chair := Vector2i(-1, -1)
	for y in map.h:
		for x in map.w:
			if chair.x < 0 and map.has_furn(Vector2i(x, y)) and map.fi(Vector2i(x, y)).id == "f_chair":
				chair = Vector2i(x, y)
	if chair.x >= 0:
		var dp: Dictionary = Construction.demolish_plan(map, chair)
		var q: Array = []
		for gq in dp.con.get("qualities", []):
			for qq in gq:
				q.append(str(qq.id))
		if cbn():   # (Cataclysm's own content)
			check("taking a chair apart needs CBN's tools (prying, screwdriving)", dp.mode == "deconstruct" and "PRY" in q and "SCREW" in q, q)

	# ------------------------------------------------------------ orders before the schedule
	var ws = w.survivors[2]
	var keep_sched: Array = ws.schedule.duplicate()
	for i in 24:
		ws.schedule[i] = "B"
	var tc: Vector2i = w.map.nearest_passable(ws.cell() + Vector2i(3, 0))
	w.map.add_item(tc, IG.make("rock", 1))
	var tc2: Vector2i = Vector2i(-1, -1)
	for y in map.h:
		for x in map.w:
			var c := Vector2i(x, y)
			if tc2.x < 0 and w.choppable(c) and ws.can_reach(c):
				tc2 = c
	if tc2.x >= 0:
		w.designate(tc2, "chop")
		ws.inventory.append(IG.make("ax", 1) if Content.items.has("ax") else IG.make("hatchet", 1))
		ws._cancel_job()
		ws.forced = w.designations[map.idx(tc2)]
		ws.job_think = 0.0
		ws._job_tick(0.1)
		check("told to do something: done even on a break", ws.job != null and ws.job.kind == "designation", ws.job_text)
		ws._cancel_job()
		ws.forced = null
		w.designations.erase(map.idx(tc2))
	ws.schedule = keep_sched

	# ------------------------------------------------------------ the trigger
	Game.set_controlled(w.survivors[0])
	w.ctrl_lmb = false
	Input.action_press("shoot")
	var cd0: float = w.survivors[0].attack_cd
	w.survivors[0]._manual_trigger(0.1)
	Input.action_release("shoot")
	check("controlling someone: a click that wasn't on the map doesn't swing", not w.survivors[0]._click_pending and w.survivors[0].attack_cd == cd0)
	Game.set_controlled(null)

	# ------------------------------------------------------------ tools put back
	var hs = w.survivors[3]
	hs._cancel_job()
	var tool := IG.make("hammer", 1)
	tool["auto_tool"] = true
	tool["from"] = [w.base_center.x, w.base_center.y]
	hs.inventory.append(tool)
	hs.tool_used_t = Game.time - 7200.0
	for i in 5:
		w.map.add_item(w.map.nearest_passable(hs.cell() + Vector2i(-2, 1)), IG.make("rock", 1))
	var fj = w.jobs.find_job(hs)
	check("a fetched tool not used for an hour goes back before more work", fj is Jobs.ReturnToolJob, fj.label if fj != null else null)
	if fj != null:
		fj.finish(hs, Jobs.FAILED)
	hs.inventory.erase(tool)

	# ------------------------------------------------------------ pulling by hand
	var mc = w.spawn_vehicle("motorcycle", w.map.nearest_passable(w.base_center + Vector2i(-6, 6)), 0.0)
	if mc != null:
		check("a motorcycle can be pulled by hand (light, nobody driving)", mc.draggable(), mc.stats().mass)
		for p in mc.parts:
			if p.has("fuel"):
				p.fuel = 0.0
		mc.dirty()
		var ti: Dictionary = VehicleTrips.info(mc, 3.0, 1)
		check("…out of fuel, it's pushed along on a raid", ti.mode == "drag" and ti.ok, ti)
		w.remove_vehicle(mc)
	var qb = w.spawn_vehicle("quad_bike", w.map.nearest_passable(w.base_center + Vector2i(-6, 6)), 0.0)
	if qb != null:
		check("…a quad bike is too heavy", not qb.draggable(), qb.stats().mass)
		w.remove_vehicle(qb)

	# ------------------------------------------------------------ data in the mod
	var door: Dictionary = Construction.merge(Construction.typical_chain("build_door"))
	check("building a door needs no peephole", not str(door.components).contains("peephole"), door.components)
	if cbn():   # (Cataclysm's own content)
		check("…a peephole is added on its own", Content.constructions.get("constr_door_peep", {}).get("group") == "o6_add_peephole" and Content.construction_groups.has("o6_add_peephole"))
	check("…CBN's file untouched", FileAccess.get_file_as_string("user://mods/bn/cataclysm/data/json/construction/construct.json").contains("\"group\": \"build_door\",\n    \"//\": \"Step 3: peephole\"") or FileAccess.get_file_as_string("user://mods/bn/cataclysm/data/json/construction/construct.json").contains("constr_door_peep"))
	var lr: Dictionary = Disassembly.recipe_for("log")
	check("taking a log apart cuts it into planks", lr.has("_lumber") and str(lr._results[0][0]) == "2x4")
	var lo := 0
	var hi := 0
	for i in 100:
		lo += Disassembly.lumber_roll(lr._lumber, 0.0)[0][1]
		hi += Disassembly.lumber_roll(lr._lumber, 5.0)[0][1]
	check("…more planks with Fabrication", hi > lo + 200, [lo, hi])

	# ------------------------------------------------------------ crafting queue
	hud.toggle_menu("Crafting")
	await get_tree().process_frame
	var cm = hud.menu
	w.batches.clear()
	for rid in ["wood_beam_from logs", "2x4_from wooden beams"]:
		var b = Jobs.Batch.new()
		b.recipe_id = rid
		b.mode = "count"
		b.target = 3
		w.batches.append(b)
	var b0 = w.batches[0]
	var b1 = w.batches[1]
	cm._refresh_queue()
	var has_plus := false
	for c in cm.queue_box.get_children().filter(func(x): return x is Control)[0].find_children("*", "Button", true, false):
		if c.text == "+":
			has_plus = true
	check("crafting queue: + and − for the amount", has_plus)
	cm._amount(b0, 1)
	cm._amount(b1, -1)
	check("…they change it", b0.target == 4 and b1.target == 2, [b0.target, b1.target])
	cm._batches_reordered([b1, b0])
	check("…and a batch dragged above another takes its place", w.batches[0] == b1 and w.batches[1] == b0)
	w.batches.clear()
	hud.toggle_menu("Crafting")

	# ------------------------------------------------------------ pick everything up
	var ps = w.survivors[0]
	ps._cancel_job()
	var pc: Vector2i = w.map.nearest_passable(ps.cell() + Vector2i(2, 0))
	for id in ["rock", "stick", "string_36"]:
		if Content.items.has(id):
			w.map.add_item(pc, IG.make(id, 2))
	ps.give_order(Jobs.OrderJob.new("pickup_all", pc, ""))
	for i in 600:
		w._tick(0.05)
		await get_tree().process_frame
		if ps.job == null or ps.job.kind != "order":
			break
	check("'Pick everything up' takes the lot", w.map.items_at(pc).is_empty() and ps.pack_count("rock") >= 2 and ps.pack_count("stick") >= 2, w.map.items_at(pc).map(func(it): return it.id))

	finish()
