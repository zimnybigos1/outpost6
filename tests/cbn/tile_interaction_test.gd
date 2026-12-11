## Tile interactions from the Cataclysm data, tool stand-ins, pits and sealed
## containers.
extends "res://tests/lib/test_case.gd"
const Jobs = preload("res://scripts/game/jobs.gd")
const Req = preload("res://scripts/core/requirements.gd")
const Construction = preload("res://scripts/game/construction.gd")
const Devices = preload("res://scripts/game/devices.gd")
const TileActions = preload("res://scripts/game/tile_actions.gd")




func ticks(w, secs: float, until: Callable = func(): return false) -> void:
	for i in int(secs * 2):
		for k in 15:
			w._tick(1.0 / 30.0)
		if i % 8 == 0:
			await get_tree().process_frame
		if until.call():
			break


func has_action(hud, action: String) -> bool:
	for a in hud._ctx_actions:
		if a[1] == action:
			return true
	return false


func near_count(map, c: Vector2i, id: String) -> int:
	var n := 0
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			n += map.count_at(c + Vector2i(dx, dy), id)
	return n


## Marks the order and has `s` do it now, as the context menu does.
func order(_w, hud, s, c: Vector2i, kind: String) -> void:
	hud._tile_order(s, c, kind)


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
	# --- stand-in tools
	check("hotplate has stand-ins (oven, mess kit...)", Req.tool_subs("hotplate").size() >= 3, Req.tool_subs("hotplate"))
	var rr: Dictionary = Req.resolve({"tools": [[["hotplate", 2]]]})
	check("a hotplate requirement accepts them", rr.tools[0].any(func(t): return t[0] == "mess_kit"), rr.tools)
	check("a bone needle sews", Req.resolve({"tools": [[["sewing_kit", 10]]]}).tools[0].any(func(t): return t[0] == "needle_bone"))
	# --- digging needs diggable ground
	var o: Vector2i = Vector2i(w.base_rect.end.x + 8, w.base_center.y - 6)
	for y in range(-2, 16):
		for x in range(-2, 14):
			var c := o + Vector2i(x, y)
			map.set_furn(c, "")
			map.set_ter(c, "t_dirt")
			map.items.erase(map.idx(c))
	map.set_ter(o, "t_pavement")
	map.set_ter(o + Vector2i(1, 0), "t_floor")
	check("no pit in pavement", Construction.plan(map, o, "dig_a_shallow_pit").is_empty())
	check("no pit through a floor", Construction.plan(map, o + Vector2i(1, 0), "dig_a_shallow_pit").is_empty())
	check("a pit in dirt", not Construction.plan(map, o + Vector2i(2, 0), "dig_a_shallow_pit").is_empty())
	var groups: Array = Construction.menu_entries().map(func(e): return e.group)
	check("spiked pit is in the build menu", "spike_pit" in groups and "glass_pit" in groups)
	check("a spiked pit can be planned on dirt (digs the pit first)", Construction.plan(map, o + Vector2i(2, 0), "spike_pit").size() >= 2, Construction.plan(map, o + Vector2i(2, 0), "spike_pit"))
	# --- pits catch zombies
	var pc: Vector2i = o + Vector2i(4, 0)
	map.set_ter(pc, "t_pit_spiked")
	var z = w.spawn_monster("mon_zombie", pc + Vector2i(1, 0), false)
	var hp0: float = z.hp
	w.monster_entered(z, pc)
	check("a spiked pit hurts and holds a zombie", z.hp < hp0 and z.stun_t > 0.0, [hp0, z.hp, z.stun_t])
	z.hp = 0.0
	z.die()
	# --- sealed things
	var vc: Vector2i = o + Vector2i(6, 0)
	map.set_furn(vc, "f_vending_c")
	map.add_item(vc, {"id": "cola", "n": 1} if Content.items.has("cola") else {"id": "rag", "n": 1})
	check("a vending machine keeps its goods until it's broken open", Devices.sealed(map, vc))
	Construction.bash_result(w, vc, w.rng)
	check("smashed open: the goods can be taken", map.furn_id(vc) == "f_vending_o" and not Devices.sealed(map, vc), map.furn_id(vc))
	map.set_furn(vc, "f_gunsafe_mj")
	check("a jammed gun safe stays shut", Devices.sealed(map, vc))
	map.set_furn(vc, "")
	map.items.erase(map.idx(vc))
	# --- harvest
	a.position = map.center(o + Vector2i(3, 5))
	var tc: Vector2i = o + Vector2i(2, 4)
	map.set_ter(tc, "t_tree_pine")
	w.select(a)
	hud.open_context(a, tc)
	check("context menu offers Harvest on a pine", has_action(hud, "tile:harvest"))
	check("(r45) Smash at the base, from the menu", has_action(hud, "smash"))
	hud._ctx.hide()
	order(w, hud, a, tc, "harvest")
	check("harvest is a marked order the survivor takes on", w.designations.has(map.idx(tc)) and a.job != null, a.job_text)
	await ticks(w, 60, func(): return map.ter_id(tc) != "t_tree_pine")
	check("the pine is picked", map.ter_id(tc) == "t_tree_pine_harvested", map.ter_id(tc))
	check("pine boughs and cones lie by the tree", near_count(map, tc, "pine_bough") >= 2 and near_count(map, tc, "pinecone") >= 1, [near_count(map, tc, "pine_bough"), near_count(map, tc, "pinecone")])
	check("a picked tree can't be harvested again", not TileActions.can(w, tc, "harvest"))
	check("it grows back with the season", TileActions.regrow(w) >= 1 and map.ter_id(tc) == "t_tree_pine")
	# out of season: nothing to pick
	var bc: Vector2i = o + Vector2i(4, 4)
	map.set_ter(bc, "t_shrub_blueberry")
	var in_season: bool = w.env.season() == "spring"
	check("blueberries only in spring", TileActions.can(w, bc, "harvest") == in_season, w.env.season())
	# the Harvest order tool
	w.set_tool({"mode": "gather"})
	check("the Harvest order marks trees and underbrush", w.tool_valid(tc))
	w.set_tool({"mode": "select"})
	# --- forage
	var uc: Vector2i = o + Vector2i(2, 7)
	map.set_ter(uc, "t_underbrush")
	a.skills["survival"] = 10
	a.position = map.center(o + Vector2i(3, 7))
	order(w, hud, a, uc, "forage")
	await ticks(w, 90, func(): return map.ter_id(uc) != "t_underbrush")
	check("foraged underbrush is marked as searched", map.ter_id(uc).begins_with("t_underbrush_harvested"), map.ter_id(uc))
	# --- cutting through metal
	var hc: Vector2i = o + Vector2i(6, 4)
	map.set_ter(hc, "t_window_enhanced")
	a.position = map.center(o + Vector2i(6, 5))
	a._cancel_job()
	a.forced = null
	order(w, hud, a, hc, "hacksaw")
	await get_tree().process_frame
	check("no hacksaw: the log says what's needed", Game.log.slice(-4).any(func(e): return str(e.text).contains("metal sawing")), Game.log.slice(-2).map(func(e): return e.text))
	w.designations.erase(map.idx(hc))
	a.inventory_add({"id": "hacksaw", "n": 1})
	order(w, hud, a, hc, "hacksaw")
	await ticks(w, 120, func(): return map.ter_id(hc) != "t_window_enhanced")
	check("a hacksaw cuts the bars off a window", map.ter_id(hc) == "t_window_reinforced", map.ter_id(hc))
	var gc: Vector2i = o + Vector2i(8, 4)
	map.set_ter(gc, "t_chaingate_l")
	a.position = map.center(o + Vector2i(8, 5))
	a.inventory_add({"id": "boltcutters", "n": 1})
	order(w, hud, a, gc, "boltcut")
	await ticks(w, 60, func(): return map.ter_id(gc) != "t_chaingate_l")
	check("bolt cutters open a locked chain gate", map.ter_id(gc) == "t_chaingate_c", map.ter_id(gc))
	# --- rubble, safe
	var rc: Vector2i = o + Vector2i(2, 10)
	map.set_furn(rc, "f_rubble")
	map.add_item(rc, {"id": "rag", "n": 2})
	check("things under rubble can't be taken", Devices.sealed(map, rc))
	a.position = map.center(o + Vector2i(3, 10))
	a.inventory_add({"id": "shovel", "n": 1})
	order(w, hud, a, rc, "clear")
	await ticks(w, 90, func(): return not map.has_furn(rc))
	check("a shovel clears rubble", not map.has_furn(rc) and map.count_at(rc, "rag") == 2)
	var sc: Vector2i = o + Vector2i(5, 10)
	map.set_furn(sc, "f_safe_l")
	a.position = map.center(o + Vector2i(6, 10))
	a.inventory_add({"id": "stethoscope", "n": 1})
	a.skills["mechanics"] = 10
	order(w, hud, a, sc, "crack")
	check("cracking a safe takes a while", a.job != null and a.job.need >= 1800.0, a.job.need if a.job != null else null)
	await ticks(w, 240, func(): return map.furn_id(sc) != "f_safe_l")
	check("a stethoscope cracks the safe", map.furn_id(sc) == "f_safe_o", [map.furn_id(sc), a.job_text])
	# --- deployed furniture
	var dc: Vector2i = o + Vector2i(8, 10)
	map.set_furn(dc, "f_camp_chair")
	a.position = map.center(o + Vector2i(9, 10))
	order(w, hud, a, dc, "takedown")
	await ticks(w, 60, func(): return not map.has_furn(dc))
	check("a camp chair folds back into an item", not map.has_furn(dc) and near_count(map, dc, "camp_chair") == 1)
	a.inventory_add({"id": "brazier", "n": 1})
	var pc2: Vector2i = o + Vector2i(10, 10)
	hud.open_context(a, pc2)
	check("context menu offers to set up a carried brazier", has_action(hud, "deploy"))
	hud._ctx.hide()
	a.give_order(Jobs.OrderJob.new("deploy", pc2, "brazier"))
	await ticks(w, 40, func(): return map.has_furn(pc2))
	check("a brazier can be set up", map.furn_id(pc2) == "f_brazier" and not a.has_item("brazier"), map.furn_id(pc2))
	# --- direct control: entries in reach work
	Game.set_controlled(a)
	a.position = map.center(o + Vector2i(3, 5))
	hud.open_context(a, tc)
	var enabled := false
	for i in hud._ctx.item_count:
		if hud._ctx.get_item_text(i).begins_with("Harvest") and not hud._ctx.is_item_disabled(i):
			enabled = true
	check("under direct control, entries in reach are enabled", enabled)
	hud._ctx.hide()
	order(w, hud, a, tc, "harvest")
	check("and happen straight away", map.ter_id(tc) == "t_tree_pine_harvested", map.ter_id(tc))
	Game.set_controlled(null)
	# --- cutting things up for materials
	var Disassembly = load("res://scripts/game/disassembly.gd")
	var Supplies = load("res://scripts/game/supplies.gd")
	var cut := ""
	for id in ["jeans", "pants", "hoodie", "sheet", "blanket", "longshirt", "socks", "jacket_light"]:
		if Content.items.has(id) and Disassembly.is_salvage(id):
			cut = id
			break
	print("  cut up: ", cut, " -> ", Disassembly.results_text(cut), " needs ", Disassembly.needs_text(cut), "; tshirt needs ", Disassembly.needs_text("tshirt"))
	check("clothes with no recipe cut up into rags", cut != "" and Disassembly.results_text(cut).contains("rag"), Disassembly.results_text(cut))
	check("which needs a cutting tool", Disassembly.needs_text(cut).to_lower().contains("cutting"), Disassembly.needs_text(cut))
	check("things with a real recipe are taken apart, not cut up", Disassembly.can("mre_beef_box") and not Disassembly.is_salvage("mre_beef_box"))
	check("food can't be cut up", not Disassembly.can("meat_cooked"))
	var cc: Vector2i = o + Vector2i(2, 13)
	map.add_item(cc, {"id": cut, "n": 3})
	var rags0: int = map.total_free("rag") + Supplies.pool_count(a.inventory, "rag")
	a.inventory_add({"id": "knife_combat", "n": 1})
	a.priorities["craft"] = 1
	a.position = map.center(o + Vector2i(3, 13))
	load("res://scripts/ui/storage_menu.gd").queue_disassembly(w, cut, 3)
	var b = w.batches[w.batches.size() - 1]
	await ticks(w, 200, func(): return b.done >= 3)
	var rags1: int = map.total_free("rag") + Supplies.pool_count(a.inventory, "rag")
	check("cutting up runs from the crafting queue and yields rags", b.done >= 3 and rags1 > rags0, [b.done, b.status, rags0, rags1])
	a.priorities["craft"] = 0
	# --- timed processes: a charcoal kiln
	check("a filled kiln can be lit", not Supplies.process_start("kiln_full").is_empty(), Supplies.process_start("kiln_full"))
	a._cancel_job()
	a.inventory_add({"id": "kiln_full", "n": 1})
	if not load("res://scripts/game/fire.gd").has_firestarter(a):
		a.inventory_add({"id": "lighter", "n": 50})
	a.use_item(a.inventory.find(a.inventory.filter(func(it): return it.id == "kiln_full")[0]))
	check("lighting it starts the burn", a.has_item("kiln_lit") and not a.has_item("kiln_full"))
	a.drop_item(a.inventory.filter(func(it): return it.id == "kiln_lit")[0])
	Supplies.age_all(w, 0.5)
	check("still burning after half an hour", map.total_free("kiln_lit") + map.count_at(a.cell(), "kiln_lit") >= 1 and map.count_at(a.cell(), "kiln_done") == 0)
	Supplies.age_all(w, 1.0)
	check("burnt out after its hour", map.count_at(a.cell(), "kiln_done") == 1, map.items_at(a.cell()).map(func(it): return it.id))
	check("the burnt-out kiln comes apart into charcoal", Disassembly.can("kiln_done") and Disassembly.results_text("kiln_done").contains("charcoal"), Disassembly.results_text("kiln_done"))
	# --- found maps
	a.inventory_add({"id": "roadmap", "n": 1})
	var known0: int = w.expl.known.size()
	a.use_item(a.inventory.find(a.inventory.filter(func(it): return it.id == "roadmap")[0]))
	check("studying a road map marks new places", w.expl.known.size() > known0 and not a.has_item("roadmap"), [known0, w.expl.known.size()])
	# --- toilets hold water
	var _Mapgen = load("res://scripts/world/mapgen.gd")
	var tc2: Vector2i = o + Vector2i(8, 13)
	map.set_furn(tc2, "f_toilet")
	map.add_item(tc2, {"id": "water", "n": 12})
	await get_tree().process_frame
	await get_tree().process_frame
	check("a toilet cistern holds water", map.count_at(tc2, "water") == 12 and Supplies.tank_ml(map, tc2) >= 3000.0, [map.count_at(tc2, "water"), Supplies.tank_ml(map, tc2)])
	finish()
