## Power: grids (CBN active furniture, one per map), battery and fuel tool
## charges, grid tools, chargers, fridges and freezers, lights, heaters,
## generator vehicles plugged in; and the wild animals event.
extends "res://tests/lib/test_case.gd"
const IG = preload("res://scripts/core/itemgroups.gd")
const Jobs = preload("res://scripts/game/jobs.gd")
const Power = preload("res://scripts/game/power.gd")
const Supplies = preload("res://scripts/game/supplies.gd")
const SaveGame = preload("res://scripts/game/save_game.gd")




func craft(w, s, rid: String) -> String:
	var b = Jobs.Batch.new()
	b.recipe_id = rid
	b.mode = "count"
	b.target = 1
	w.batches.append(b)
	s.priorities["craft"] = 1
	for i in 2500:
		w._tick(0.1)
		if b.status == "Done":
			break
	w.batches.erase(b)
	return str(b.status)


func run(main) -> void:
	var w = main.world
	var hud = main.hud
	var map = w.map
	w.horde.next_time = Game.time + 1e9

	# ------------------------------------------------------------ the event pool
	var ev: Dictionary = Content.balance().get("horde", {}).get("events", {})
	check("'wild animals spotted' is one of the events (same pool, same noise rules)", ev.has("animals") and not w.events.has_method("next_animals") and w.events.get("next_animals") == null)
	w.horde.start_event("animals")
	var about: bool = w.events.animals_about()
	check("…started from the pool, animals come", about or w.animals.is_empty())
	check("…and while they're about, no other event starts", not about or w.events.busy())
	for m in w.animals.duplicate():
		w.animal_left(m)

	# ------------------------------------------------------------ the grid
	var s = w.survivors[0]
	var c0: Vector2i = map.nearest_passable(w.base_center + Vector2i(10, -10))
	var cs: Array = []
	for i in 6:
		cs.append(map.nearest_passable(c0 + Vector2i(i * 2, 0)))
	map.set_furn(cs[0], "f_battery")
	map.set_furn(cs[1], "f_solar_unit")
	map.set_furn(cs[2], "f_fridge")
	map.set_furn(cs[3], "f_charger")
	map.set_furn(cs[4], "f_floor_lamp")
	map.set_furn(cs[5], "f_space_heater")
	w.grid.scan()
	check("one grid for the map: batteries, solar, chargers, appliances", w.grid.batteries.size() >= 1 and w.grid.solars.size() >= 1 and w.grid.chargers.size() >= 1 and w.grid.watchers.size() >= 3, [w.grid.batteries.size(), w.grid.solars.size(), w.grid.watchers.size()])
	check("…a medium storage battery holds 10,000 kJ (CBN)", w.grid.capacity() >= 10000.0)
	var flat := IG.make("light_battery_cell", 1)
	map.add_item(cs[3], flat)
	w.grid.stored = 100.0
	w.grid.last_t = Game.time
	for h in 6:
		Game.time += 3600.0
		w.grid.tick()
	check("appliances switch on once the grid has power (CBN charge_watcher)", map.furn_id(cs[2]) == "f_fridge_on" and map.furn_id(cs[4]) == "f_floor_lamp_on", [map.furn_id(cs[2]), map.furn_id(cs[4])])
	var on_charger: Array = map.items_at(cs[3]).filter(func(it): return it.id == "light_battery_cell")
	check("a charger charges the cell on it", not on_charger.is_empty() and Power.charge(on_charger[0]) > 0, on_charger)
	w.grid.stored = 5000.0
	map.set_furn(cs[5], "f_space_heater")
	w.grid.scan()
	w.grid.last_t = Game.time - 120.0
	w.grid.tick()
	check("a space heater switches on and warms the room", map.furn_id(cs[5]) == "f_space_heater_on" and w.grid.heat_at(cs[5] + Vector2i(1, 0)) > 3.0, [map.furn_id(cs[5]), w.grid.heat_at(cs[5])])
	w.grid.last_t = Game.time - 120.0
	w.grid.tick()
	check("…it uses 30 kJ a minute (CBN), a big draw", w.grid.used_w > 400.0, w.grid.used_w)
	map.set_furn(cs[1], "")   # (no sun on the panel for the next part)
	w.grid.scan()
	w.grid.stored = 0.0
	w.grid.last_t = Game.time - 600.0
	w.grid.tick()
	check("no power: they shut down (CBN steady_consumer)", map.furn_id(cs[2]) == "f_fridge" and map.furn_id(cs[4]) == "f_floor_lamp", [map.furn_id(cs[2]), map.furn_id(cs[4])])
	# switching by hand: CBN examine "transform"
	map.set_furn(cs[2], "f_fridge_on")
	w.grid.scan()
	hud.open_context(s, cs[2])
	var labels: Array = []
	for i in hud._ctx.item_count:
		labels.append(hud._ctx.get_item_text(i))
	hud._ctx.hide()
	check("context menu: the grid's charge and the appliance's switch", labels.any(func(t): return t.begins_with("Power grid:")) and labels.any(func(t): return t.begins_with("Switch off the fridge")), labels)
	w.grid.stored = 5000.0
	s.give_order(Jobs.OrderJob.new("switch", cs[2], ""))
	for i in 600:
		w._tick(0.05)
		if map.furn_id(cs[2]) != "f_fridge_on":
			break
	check("…a survivor goes and switches it off", map.furn_id(cs[2]) == "f_fridge_off", map.furn_id(cs[2]))

	# ------------------------------------------------------------ spoilage
	map.set_furn(cs[2], "f_fridge_on")
	var fz: Vector2i = map.nearest_passable(c0 + Vector2i(0, 4))
	map.set_furn(fz, "f_freezer_on")
	var out_c: Vector2i = map.nearest_passable(c0 + Vector2i(4, 4))
	for c in [cs[2], fz, out_c]:
		map.add_item(c, IG.make("meat", 1))
	var keep_t: float = w.env.temperature
	w.env.temperature = 20.0
	Supplies.age_all(w, 10.0)
	w.env.temperature = keep_t
	var age := func(c): return map.items_at(c).filter(func(it): return it.id == "meat").map(func(it): return float(it.get("age", 0.0)))
	check("a running fridge slows spoilage", age.call(cs[2])[0] < age.call(out_c)[0] * 0.5, [age.call(cs[2]), age.call(out_c)])
	check("…a running freezer stops it", age.call(fz)[0] == 0.0, age.call(fz))

	# ------------------------------------------------------------ tool charges
	check("battery tools take cells (CBN magazines), fuel tools fill up", Power.takes_cell("welder") and Power.cells_for("welder").has("medium_battery_cell") and Power.ammo_of("chainsaw_off") == "gasoline")
	var nw := IG.make("welder", 1)
	check("a new welder has no battery, a new cell is flat", Power.status(nw) == " (no battery)" and Power.charge(IG.make("light_battery_cell", 1)) == 0)
	var jh := IG.make("jackhammer", 1)
	var s2 = w.survivors[1]
	s2.inventory.append(jh)
	check("a powered tool's quality needs a use's charge (empty jackhammer: no mining)", s2.quality_level("MINE") < 4 or not Content.item_qualities("jackhammer").has("MINE"), s2.quality_level("MINE"))
	jh.loaded = 400
	check("…fuelled, it mines", s2.quality_level("MINE") >= 4 or not Content.item_qualities("jackhammer").has("MINE"))
	s2.inventory.erase(jh)

	# crafting with a welder: a flat one and a charged cell lying about
	for x in w.survivors:
		x.priorities["craft"] = 0
		x.priorities["haul"] = 0
		for it in x.inventory.duplicate():
			if it.id in ["welder", "toolset", "oxy_torch"]:
				x.inventory.erase(it)
	for i in map.items.keys():
		for it in map.items[i].duplicate():
			if it.id in ["welder", "toolset", "oxy_torch"]:
				map.items[i].erase(it)
	s.skills["fabrication"] = 4
	s.inventory.append(IG.make("hammer", 1))
	s.inventory.append(IG.make("goggles_welding", 1))
	var sc: Vector2i = map.nearest_passable(s.cell() + Vector2i(2, 0))
	for i in 9:
		map.add_item(sc, IG.make("sheet_metal_small", 1))
	var wd := IG.make("welder", 1)
	Power.init_full(wd)
	wd.loaded = 3
	s.inventory.append(wd)
	var cell := IG.make("medium_battery_cell", 1)
	cell.loaded = 500
	var cc: Vector2i = map.nearest_passable(s.cell() + Vector2i(-4, 1))
	map.add_item(cc, cell)
	# (appliances off: the grid's power is for the grid welder below)
	for c in cs:
		if map.furn_id(c).ends_with("_on"):
			map.set_furn(c, str(Content.furniture[map.furn_id(c)].get("transforms_into", "")))
	map.set_furn(fz, "")
	map.items.erase(map.idx(cs[3]))   # (nothing left charging)
	w.grid.scan()
	var st := craft(w, s, "metal_tank_little")
	var all_cells: Array = []
	for i in map.items:
		for it in map.items[i]:
			if it.id == "medium_battery_cell":
				all_cells.append([map.cell_of_idx(i), Power.charge(it)])
	for o in w.survivors:   # (or someone's taken it to be seen to)
		for it in o.inventory + o.carrying:
			if it.id == "medium_battery_cell":
				all_cells.append([o.sname, Power.charge(it)])
	var wnow = null
	for it in s.inventory:
		if it.id == "welder":
			wnow = it
	check("crafting uses the recipe's tool charges (welder 10)", st == "Done" and wnow != null and Power.charge(wnow) == 490, [st, Power.status(wnow) if wnow else ""])
	check("…the survivor put the charged cell in it and left the flat one behind (it's been seen to since: on a charger)", all_cells.size() == 1 and int(all_cells[0][1]) < 500, all_cells)
	s.inventory.erase(wnow)
	var gc: Vector2i = map.nearest_passable(s.cell() + Vector2i(6, 6))
	map.set_furn(gc, "f_gridwelder")
	w.on_tile_rebuilt(gc)
	w.grid.scan()
	w.grid.stored = 200.0
	st = craft(w, s, "metal_tank_little")
	check("a grid welder works off the grid's power", st == "Done" and w.grid.stored <= 190.5, [st, w.grid.stored])
	w.grid.stored = 0.0
	st = craft(w, s, "metal_tank_little")
	check("…not with the grid flat", st != "Done", st)
	w.grid.stored = 2000.0

	# flat cells go to a charger
	var h = w.survivors[2]
	h.priorities["haul"] = 1
	h._cancel_job()
	var lc := IG.make("light_battery_cell", 1)
	lc.loaded = 5
	var lcc: Vector2i = map.nearest_passable(h.cell() + Vector2i(1, 1))
	map.add_item(lcc, lc)
	var hj = w.jobs.find_job(h)
	check("hauling: a flat cell is taken to the charger", hj != null and hj.label == "Taking a battery to the charger", hj.label if hj else null)
	if hj != null:
		h.job = hj
		for i in 1500:
			w._tick(0.05)
			if h.job != hj:
				break
	var on_ch := false
	for e in w.grid.chargers:
		if map.items_at(e[0]).any(func(it): return is_same(it, lc) or (it.id == "light_battery_cell" and Power.charge(it) <= 100)):
			on_ch = true
	check("…and it's on the charger", on_ch)

	# a flashlight lights the way only when it's switched on, and then it drains
	var UA = load("res://scripts/game/use_actions.gd")
	var LT = load("res://scripts/world/lighting.gd")
	var fl := IG.make("flashlight", 1)
	Power.init_full(fl)
	var fl0: int = Power.charge(fl)
	var lit = w.survivors[3]
	# (starting kits come with their own lights: only this one here)
	lit.inventory = lit.inventory.filter(func(x): return LT.item_lum_on(x) <= 0.0)
	lit.inventory.append(fl)
	var hour_keep: float = Game.time
	Game.time += (25.0 - Game.hour_of_day()) * 3600.0   # 1 am
	w.lighting.update_now()
	check("a flashlight that's off gives no light", LT.carried_lum(lit) == 0.0 and w.lighting.carried_reach(lit) == 0.0)
	UA.tick(w, 3600.0)
	check("…and doesn't use its battery", Power.charge(fl) == fl0, [fl0, Power.charge(fl)])
	var on_idx := -99
	for a in UA.actions(lit, fl, false):
		if str(a[0]) == "Turn on":
			on_idx = int(a[1])
	check("a flashlight can be switched on", on_idx != -99)
	UA.use(lit, fl, on_idx, false)
	check("switched on, it lights its holder's way", LT.carried_lum(lit) > 0.0 and w.lighting.carried_reach(lit) > 0.0, [fl.id, LT.carried_lum(lit)])
	var c1: int = Power.charge(fl)
	UA.tick(w, 3600.0)
	check("…and uses its battery while it's on (CBN power_draw)", Power.charge(fl) < c1, [c1, Power.charge(fl)])
	Game.time = hour_keep

	# ------------------------------------------------------------ generators
	var conn: Vector2i = map.nearest_passable(w.base_center + Vector2i(-12, 12))
	map.set_furn(conn, "f_cable_connector")
	w.grid.scan()
	var gen = w.spawn_vehicle("portable_generator", map.nearest_passable(conn + Vector2i(2, 0)), 0.0)
	check("CBN's portable generator is a vehicle", gen != null)
	if gen != null:
		for p in gen.parts:
			if w.VParts.tank_ml(p.id) > 0.0:
				p.fuel_id = "gasoline"
				p.fuel = 5000.0
		gen.hotwired = true
		hud.open_context(s, gen.mount_cell(gen.parts[0].mount))
		labels = []
		for i in hud._ctx.item_count:
			labels.append(hud._ctx.get_item_text(i))
		hud._ctx.hide()
		# ("Connect the … to the grid", any cable, or to another vehicle)
		check("context menu: start it, plug it in, refuel it", labels.any(func(t): return t.begins_with("Start the")) and labels.any(func(t): return t.begins_with("Connect the") and t.contains("the grid")) and labels.any(func(t): return t.begins_with("Refuel the")), labels)
		for c in w.grid.cables():
			gen.cargo_take(c, 99)   # (CBN's generator sometimes comes with a cable in it)
		var noc: bool = Jobs.VehicleActJob.do_act(s, gen, gen.parts[0], "plug", null)
		check("…no jumper cable, no plugging in", not noc)
		s.inventory.append(IG.make("jumper_cable", 1))
		check("…with one, it's on the grid", Jobs.VehicleActJob.do_act(s, gen, gen.parts[0], "plug", null) and w.grid.links.has(gen.uid))
		Jobs.VehicleActJob.do_act(s, gen, gen.parts[0], "genstart", null)
		w.grid.stored = 0.0
		for i in 400:
			w._tick(0.1)
		var fuel := 0.0
		for p in gen.parts:
			if w.VParts.tank_ml(p.id) > 0.0:
				fuel += float(p.fuel)
		check("a running generator charges the grid's batteries and burns its fuel", gen.engine_on and w.grid.stored > 1000.0 and fuel < 5000.0, [gen.engine_on, w.grid.stored, fuel])
		Jobs.VehicleActJob.do_act(s, gen, gen.parts[0], "genstop", null)
		for i in 60:
			w._tick(0.1)
		check("…switched off, it stops", not gen.run_parked and not gen.engine_on)
		# saved and loaded
		var d: Dictionary = SaveGame.world_data(w)
		check("the grid (charge, plugged-in vehicles) is saved", float(d.grid.stored) > 0.0 and d.grid.links.has(str(gen.uid)))

	# ------------------------------------------------------------ inventory and inspect
	var tool := IG.make("soldering_iron", 1)
	var c2 := IG.make("light_battery_cell", 1)
	c2.loaded = 80
	Power.put_cell(tool, c2)
	check("a cell put in: the tool has its charge", Power.charge(tool) == 80 and str(tool.mag) == "light_battery_cell")
	var back: Dictionary = Power.take_cell(tool)
	check("…taken out: the cell keeps it", Power.charge(back) == 80 and Power.status(tool) == " (no battery)")
	var Gunmods = load("res://scripts/game/gunmods.gd")
	check("battery tools aren't mistaken for guns", not Gunmods.is_gun(tool) and not Gunmods.is_gun(back))

	finish()
