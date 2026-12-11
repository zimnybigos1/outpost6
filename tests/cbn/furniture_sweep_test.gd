## Furniture and terrain uses: water purification, fuelled furniture tools,
## climbing fences, curtains, the fermenting vat.
extends "res://tests/lib/test_case.gd"
const IG = preload("res://scripts/core/itemgroups.gd")
const Supplies = preload("res://scripts/game/supplies.gd")
const Jobs = preload("res://scripts/game/jobs.gd")
const Req = preload("res://scripts/core/requirements.gd")
const Needs = preload("res://scripts/game/needs.gd")




func ticks(w, secs: float, until: Callable = func(): return false) -> void:
	for i in int(secs * 2):
		for k in 15:
			w._tick(1.0 / 30.0)
		if i % 8 == 0:
			await get_tree().process_frame
		if until.call():
			break


func clear(map, o: Vector2i, size: Vector2i) -> void:
	for y in size.y:
		for x in size.x:
			var c := o + Vector2i(x, y)
			map.set_furn(c, "")
			map.set_ter(c, "t_dirt")
			map.items.erase(map.idx(c))


func run(main) -> void:
	var w = main.world
	var map = w.map
	w.horde.next_time = Game.time + 1e9
	for m in w.monsters.duplicate():
		m.hp = 0.0
		m.die()
	for s in w.survivors:
		s.priorities = {"combat": 0, "build": 0, "craft": 0, "haul": 0}
		s._cancel_job()
		s.thirst = 0.0
	var a = w.survivors[0]
	# --- purification
	check("tablets, LifeStraw and purifiers are known", "pur_tablets" in Supplies.purifiers() and "lifestraw" in Supplies.purifiers())
	a.inventory = a.inventory.filter(func(it): return not it.id in Supplies.purifiers() and not Supplies.is_liquid(it.id))
	a.inventory_add({"id": "jerrycan", "n": 1})
	a.inventory_add({"id": Supplies.DIRTY, "n": 20})
	a.inventory_add({"id": "pur_tablets", "n": 3})
	var k: int = Supplies.purify(a, a)
	check("tablets purify carried water (2 L each)", k == 20 and Supplies.pool_count(a.inventory, Supplies.CLEAN) >= 20 and Supplies.pool_count(a.inventory, Supplies.DIRTY) == 0, [k, Supplies.pool_count(a.inventory, "pur_tablets")])
	check("3 tablets were used for 5 L", Supplies.pool_count(a.inventory, "pur_tablets") == 0, Supplies.pool_count(a.inventory, "pur_tablets"))
	# drinking dirty water with a LifeStraw: never sick
	var bal: Dictionary = Content.balance()
	if not bal.has("supplies"):
		bal["supplies"] = {}
	var ch = bal.supplies.get("dirty_water_sick_chance", 0.15)
	bal.supplies["dirty_water_sick_chance"] = 1.0
	a.inventory_add({"id": "lifestraw", "n": 1})
	a.effects.erase("foodpoison")
	Supplies.on_drink(a, Supplies.DIRTY)
	check("a LifeStraw keeps dirty water safe", not Needs.has(a, "foodpoison"))
	a.inventory = a.inventory.filter(func(it): return it.id != "lifestraw")
	Supplies.on_drink(a, Supplies.DIRTY)
	check("without it, dirty water can make you sick", Needs.has(a, "foodpoison"))
	a.effects.erase("foodpoison")
	bal.supplies["dirty_water_sick_chance"] = ch
	# stored dirty water gets purified by a hauler when tablets are around
	var wc: Vector2i = map.nearest_passable(w.base_center + Vector2i(5, 5))
	var tc: Vector2i = map.nearest_passable(w.base_center + Vector2i(-5, 5))
	map.items.erase(map.idx(wc))
	map.items.erase(map.idx(tc))
	map.add_item(wc, {"id": "jerrycan", "n": 1})
	map.add_item(wc, {"id": Supplies.DIRTY, "n": 40})
	map.add_item(tc, {"id": "pur_tablets", "n": 10})
	for i in map.items:
		if map.count_at(map.cell_of_idx(i), Supplies.DIRTY) > 0 and i != map.idx(wc):
			map.restricted[i] = true
	var b = w.survivors[1]
	b.priorities["haul"] = 1
	w.jobs._purify_t = -1e9
	await ticks(w, 90, func(): return map.count_at(wc, Supplies.DIRTY) == 0)
	check("a hauler purifies stored water with tablets from storage", map.count_at(wc, Supplies.DIRTY) == 0 and map.count_at(wc, Supplies.CLEAN) >= 40, [map.count_at(wc, Supplies.DIRTY), map.count_at(wc, Supplies.CLEAN), b.job_text])
	check("5 tablets used for 10 L", map.count_at(tc, "pur_tablets") + Supplies.pool_count(b.inventory, "pur_tablets") == 5, [map.count_at(tc, "pur_tablets"), Supplies.pool_count(b.inventory, "pur_tablets")])
	b.priorities["haul"] = 0
	b._cancel_job()
	# --- fuelled furniture tools: a smoking rack burns charcoal
	var fu: Dictionary = Req.fuelled()
	check("charcoal forge, kiln and smoker burn charcoal", fu.get("char_forge", "") == "charcoal" and fu.get("char_smoker", "") == "charcoal", fu)
	var rc: Vector2i = map.nearest_passable(w.base_center + Vector2i(0, -9))
	clear(map, rc - Vector2i(2, 2), Vector2i(5, 5))
	map.set_furn(rc, "f_smoking_rack")
	w._rebuild_benches()
	var rec: Dictionary = Content.recipes.get("meat_smoked", {})
	var req := Req.resolve(rec)
	a.position = map.center(rc + Vector2i(0, 1))
	var fc: Array = w.jobs.fuel_components(a, req, rc)
	check("smoking meat at the rack needs charcoal", fc.size() == 1 and fc[0][0][0] == "charcoal", fc)
	# --- climbing fences
	var o: Vector2i = Vector2i(w.base_rect.end.x + 8, w.base_center.y + 6)
	clear(map, o - Vector2i(2, 4), Vector2i(9, 9))
	for y in range(-4, 5):
		map.set_ter(o + Vector2i(2, y), "t_chainfence")
	for y in range(5, 12):
		map.set_ter(o + Vector2i(2, y), "t_wall")
		map.set_ter(o + Vector2i(2, -y), "t_wall")
	check("a chain-link fence is climbable", map.climbable(o + Vector2i(2, 0)))
	check("a tree isn't", not map.climbable(Vector2i(-1, -1)) and (Content.tidx("t_tree") < 0 or not _climb_ter(map, "t_tree")))
	check("zombies can't cross it", not map.passable_z(o + Vector2i(2, 0)))
	var p: Array = map.path(map.astar_s, o, o + Vector2i(4, 0))
	check("survivors path over it", not p.is_empty() and p.has(o + Vector2i(2, 0)), p)
	a._cancel_job()
	a.position = map.center(o)
	a.give_order(Jobs.OrderJob.new("goto", o + Vector2i(4, 0), ""))
	var _t0 := Game.time
	await ticks(w, 30, func(): return a.cell() == o + Vector2i(4, 0))
	check("a survivor climbs over the fence", a.cell() == o + Vector2i(4, 0), a.cell() - o)
	# --- curtains
	var cw: Vector2i = o + Vector2i(0, 3)
	map.set_ter(cw, "t_window_domestic")
	main.hud.open_context(a, cw)
	var labels: Array = []
	for i in main.hud._ctx.item_count:
		labels.append(main.hud._ctx.get_item_text(i))
	main.hud._ctx.hide()
	check("window: open it, or draw the curtains", labels.any(func(t): return t.begins_with("Open the")) and labels.has("Draw the curtains"), labels)
	# --- fermenting vat
	var vc: Vector2i = map.nearest_passable(w.base_center + Vector2i(3, -9))
	clear(map, vc - Vector2i(1, 1), Vector2i(3, 3))
	map.set_furn(vc, "f_fvat_empty")
	check("the vat holds 50 L", Supplies.tank_ml(map, vc) == 50000.0)
	var brew := "brew_hb_beer"
	map.add_item(vc, {"id": brew, "n": 40})
	check("brew sits in the vat without spilling", map.count_at(vc, brew) == 40)
	Supplies.brew_tick(w, 1.0)
	check("the vat shows as full while brewing", map.furn_id(vc) == "f_fvat_full")
	Supplies.brew_tick(w, 10.0)
	check("after the brewing time it's beer", map.count_at(vc, brew) == 0 and map.count_at(vc, "hb_beer") == 40, map.items_at(vc))
	var yeast := 0
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			yeast += map.count_at(vc + Vector2i(dx, dy), "yeast")
	check("and yeast beside the vat", yeast >= 1)
	check("the vat is empty again", map.furn_id(vc) == "f_fvat_empty")
	# items CBN opens by taking apart (MRE boxes, kits) can be taken apart here
	var Dis = load("res://scripts/game/disassembly.gd")
	var boxes: Array = []
	var no: Array = []
	for id in Content.items:
		if JSON.stringify(Content.item(id).get("use_action", "")).contains("\"DISASSEMBLE\""):
			boxes.append(id)
			if not Dis.can(id):
				no.append(id)
	check("boxed kits can be taken apart (%d)" % boxes.size(), no.is_empty(), no)
	finish()


func _climb_ter(map, id: String) -> bool:
	var c := Vector2i(0, 0)
	var was: String = map.ter_id(c)
	var wf: String = map.furn_id(c) if map.has_furn(c) else ""
	map.set_furn(c, "")
	map.set_ter(c, id)
	var r: bool = map.climbable(c)
	map.set_ter(c, was)
	if wf != "":
		map.set_furn(c, wf)
	return r
