## Crafting at a fire (lit first if needed), workbench speed, and furniture
## anywhere on the map counting as tools.
## suites: core cbn (the checks marked "if cbn()" are on Cataclysm's own content)
extends "res://tests/lib/test_case.gd"
const Jobs = preload("res://scripts/game/jobs.gd")
const Req = preload("res://scripts/core/requirements.gd")
const Fire = preload("res://scripts/game/fire.gd")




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
			map.items.erase(map.idx(c))


func queue(w, rid: String, n: int):
	var b := Jobs.Batch.new()
	b.recipe_id = rid
	b.mode = "count"
	b.target = n
	w.batches.append(b)
	return b


func run(main) -> void:
	var w = main.world
	var map = w.map
	w.horde.next_time = Game.time + 1e9
	for m in w.monsters.duplicate():
		m.hp = 0.0
		m.die()
	Game.time = floor(Game.time / 86400.0) * 86400.0 + 12 * 3600.0   # midday
	for s in w.survivors:
		s.priorities = {"combat": 0, "build": 0, "craft": 0, "haul": 0}
		s._cancel_job()
		s.thirst = 0.0
	w.batches.clear()
	var a = w.survivors[0]
	a.skills["cooking"] = 4
	# remove every hearth and fire, then add one fireplace far from the stock
	for i in map.furn.size():
		if map.furn[i] != 0 and Fire.is_hearth(map, map.cell_of_idx(i)):
			map.set_furn(map.cell_of_idx(i), "")
	for k in w.fields.cells.keys():
		w.fields.cells.erase(k)
	var fc: Vector2i = map.nearest_passable(w.base_center + Vector2i(-7, 4))
	clear(map, fc - Vector2i(1, 1), Vector2i(3, 3))
	map.set_furn(fc, "f_fireplace")
	var sc: Vector2i = map.nearest_passable(w.base_center + Vector2i(6, 4))
	clear(map, sc, Vector2i(1, 1))
	var rid := "meat_cooked"
	var req := Req.resolve(Content.recipes[rid])
	print("  %s tools %s qualities %s comps %s" % [rid, str(req.tools).substr(0, 160), str(req.qualities), str(req.components).substr(0, 100)])
	map.add_item(sc, {"id": "meat", "n": 2})
	w._rebuild_benches()
	check("unlit fireplace: no fire on the map", not w.map_tools().has("fire"))
	var TC = load("res://scripts/ui/tool_colors.gd")
	map.add_item(fc, {"id": "2x4", "n": 6})
	# (someone has to have something to light it with)
	if not Fire.has_firestarter(w.survivors[0]):
		w.survivors[0].inventory_add({"id": "matches", "n": 20})
	var unlit_txt: String = TC.tools_bbcode(w, req.tools, req.qualities)
	check("crafting menu: an unlit fireplace with fuel shows the fire as to be lit (yellow)", "fireplace to light" in unlit_txt, unlit_txt)
	# light it (with fuel, added above) and craft
	Fire.ignite(w, fc)
	await ticks(w, 2)
	check("lit fireplace gives the fire tool", w.map_tools().has("fire"), w.map_tools())
	var lit_txt: String = TC.tools_bbcode(w, req.tools, req.qualities)
	check("crafting menu: the lit fire shows as available (green)", "[color=%s]%s" % [TC.GREEN, Content.item_name("fire")] in lit_txt, lit_txt)
	var b = queue(w, rid, 1)
	a.priorities["craft"] = 1
	a.position = map.center(map.nearest_passable(w.base_center))
	var spot := {"c": Vector2i(-1, -1), "burnt": 0}
	await ticks(w, 240, func():
		if a.job is Jobs.CraftJob and a.job.phase == 5:
			spot.c = a.job.bench
		if map.is_hazard(a.cell()):
			spot.burnt += 1
		return b.done >= 1)
	check("cooked meat over the fire", b.done >= 1, [b.status, a.job_text])
	check("cooked at the fire", spot.c == fc, [spot.c, fc])
	check("…standing beside it, never in it", spot.burnt == 0 and a.hp >= a.max_hp - 0.5, [spot.burnt, a.hp])
	var made: Array = map.find_item(str(Content.recipes[rid].result))
	check("what's made goes down next to the fire, not in it (it would burn)", not made.is_empty() and made.all(func(e): return e[0] != fc and e[0].distance_to(fc) < 3.0), made)
	# a sorting zone that takes everything: the firewood stays in the fire,
	# and the sorter keeps out of it
	var srt = w.survivors[1]
	srt.priorities["haul"] = 1
	srt.position = map.center(map.nearest_passable(w.base_center))
	var zc: Vector2i = map.nearest_passable(w.base_center + Vector2i(3, -3))
	var zone: Dictionary = w.new_zone()
	for dx in 3:
		zone.cells[map.idx(zc + Vector2i(dx, 0))] = true
	var wood0 := 0
	for it in map.items_at(fc):
		wood0 += int(it.n) if it.id == "2x4" else 0
	var in_fire := {"n": 0}
	await ticks(w, 60, func():
		if map.is_hazard(srt.cell()):
			in_fire.n += 1
		return false)
	var wood1 := 0
	for it in map.items_at(fc):
		wood1 += int(it.n) if it.id == "2x4" else 0
	# (what burns: one plank an hour or so)
	check("sorting leaves the firewood in a burning fireplace", wood0 > 0 and wood1 >= wood0 - 1 and in_fire.n == 0, [wood0, wood1, in_fire.n, srt.job_text])
	w.zones.erase(zone)
	srt.priorities["haul"] = 0
	srt._cancel_job()
	Game.time = floor(Game.time / 86400.0) * 86400.0 + 12 * 3600.0   # (midday again)
	a.sleeping = false
	a.fatigue = 0.0
	# unlit fire: the cook lights it first
	Fire.extinguish(w, fc)
	if not Fire.has_firestarter(a):
		a.inventory_add({"id": "matches", "n": 20})
	map.add_item(sc, {"id": "meat", "n": 1})
	var b2 = queue(w, rid, 1)
	await ticks(w, 300, func(): return b2.done >= 1)
	check("an unlit fireplace gets lit for cooking", b2.done >= 1, [b2.status, a.job_text])
	# a workbench: crafts there, faster; furniture tools count anywhere on the map
	var wb: Vector2i = map.nearest_passable(w.base_center + Vector2i(2, -6))
	clear(map, wb - Vector2i(1, 1), Vector2i(3, 3))
	map.set_furn(wb, "f_workbench")
	w._rebuild_benches()
	check("a workbench is faster than the ground", w.bench_mult(wb) > w.bench_mult(Vector2i(1, 1)), [w.bench_mult(wb), w.bench_mult(Vector2i(1, 1))])
	# furniture tools count from anywhere; where the work happens
	var anv: Vector2i = map.nearest_passable(w.base_center + Vector2i(-9, -6))
	clear(map, anv - Vector2i(1, 1), Vector2i(3, 3))
	map.set_furn(anv, "f_anvil")
	w._rebuild_benches()
	var aq: Dictionary = Content.item_qualities("anvil")
	var qid: String = aq.keys()[0] if not aq.is_empty() else "ANVIL"
	for i in map.furn.size():
		var cc: Vector2i = map.cell_of_idx(i)
		if map.furn[i] != 0 and cc != anv and map.fi(cc).pseudo.any(func(p): return int(Content.item_qualities(str(p)).get(qid, -1)) >= 1):
			print("  also gives ", qid, ": ", map.furn_id(cc))
			map.set_furn(cc, "")
	w._rebuild_benches()
	var r2 := Req.resolve({"qualities": [{"id": qid, "level": 1}], "components": []})
	var sp: Dictionary = w.craft_spot(a, r2)
	if cbn():   # (Cataclysm's own content)
		check("with a workbench, an anvil job is done at the workbench", not sp.is_empty() and sp.cell == wb and sp.mult > 1.0, sp)
	if cbn():   # (Cataclysm's own content)
		check("the anvil counts from anywhere on the map", int(w.map_qualities().get(qid, -1)) >= 1, qid)
	for bb in w.benches.duplicate():
		if w.bench_mult(bb.cell) > 1.0:
			map.set_furn(bb.cell, "")
	w._rebuild_benches()
	sp = w.craft_spot(a, r2)
	if cbn():   # (Cataclysm's own content)
		check("no workbench: at the anvil", not sp.is_empty() and sp.cell == anv, sp)
	map.set_furn(anv, "")
	w._rebuild_benches()
	check("no anvil at all: can't be done", w.craft_spot(a, r2).is_empty())
	var r3 := Req.resolve({"components": [[["2x4", 1]]]})
	sp = w.craft_spot(a, r3)
	check("nothing special needed, no bench: on the spot", sp.cell == a.cell() and sp.mult == 1.0, sp)
	finish()
