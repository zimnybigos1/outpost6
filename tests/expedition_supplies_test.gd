## Packing supplies for an expedition, the Owned column, putting supplies
## and loot away when the party returns, and food and water on the road.
extends "res://tests/lib/test_case.gd"
const Needs = preload("res://scripts/game/needs.gd")
const TravelFood = preload("res://scripts/game/travel_food.gd")
const Locations = preload("res://scripts/game/locations.gd")
const IG = preload("res://scripts/core/itemgroups.gd")
const Exploration = preload("res://scripts/game/exploration.gd")




func run(main) -> void:
	var dir := "/tmp/shots"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--outdir="):
			dir = a.substr(9)
	var w = main.world
	var map = w.map
	w.horde.next_time = Game.time + 1e9
	for m in w.monsters.duplicate():
		m.hp = 0.0
		m.die()
	var hud = main.hud
	Game.paused = true   # nobody hauls things away between steps
	# a zone for tools only; everything else has no zone
	w.zones.clear()
	var zc: Vector2i = map.nearest_passable(w.base_center + Vector2i(-5, 5))
	map.items.erase(map.idx(zc))
	var z: Dictionary = w.new_zone()
	z.cells[map.idx(zc)] = true
	z.filter = "rag"
	var stash: Vector2i = map.nearest_passable(w.base_center + Vector2i(4, 4))
	map.add_item(stash, IG.make("rag", 1))
	map.add_item(stash, IG.make("bandages", 1, 3))
	var loc: Dictionary = {}
	for c in Locations.candidates():
		if str(c.name) == "house":
			loc = c.duplicate(true)
			break
	loc["distance_km"] = 0.5
	w.expl.known.append(loc)
	var party: Array = [w.survivors[0], w.survivors[1]]
	# the packing screen

	var em = load("res://scripts/ui/exploration_menu.gd").new(w, hud)
	hud.add_child(em)
	em.open_supplies("Supplies", party, w.expl.travel_hours(loc), 1.0, func(st): w.expl.send_expedition(loc, party, st))
	await get_tree().process_frame
	var lp = hud.popup.find_children("*", "VBoxContainer", true, false).filter(func(x): return x.has_method("take"))[0]
	check("packing screen lists storage", int(lp._site_items().get("rag", {}).get("n", 0)) >= 1, lp._site_items().get("rag", {}))
	check("no Owned column when packing", not lp.COLS.any(func(c): return c[0] == "owned"))
	var a = party[0]
	var h0: int = Exploration.pack_counts(a).get("rag", 0)
	check("take a rag for the party", lp.take("rag", 1, a) == 1 and Exploration.pack_counts(a).get("rag", 0) == h0 + 1)
	lp.take("bandages", 3, a)
	for i in 6:
		await get_tree().process_frame
	if DisplayServer.get_name() != "headless":
		get_viewport().get_texture().get_image().save_png("%s/send.png" % dir)
		print("[shot] send")
	# cancelling puts the supplies down
	hud.close_popup()
	await get_tree().process_frame
	await get_tree().process_frame
	check("cancel puts the supplies back down", Exploration.pack_counts(a).get("rag", 0) == h0, Exploration.pack_counts(a))
	# pack again and set out
	em.open_supplies("Supplies", party, w.expl.travel_hours(loc), 1.0, func(st): w.expl.send_expedition(loc, party, st))
	await get_tree().process_frame
	lp = hud.popup.find_children("*", "VBoxContainer", true, false).filter(func(x): return x.has_method("take"))[0]
	lp.take("rag", 1, a)
	var go: Button = hud.popup.find_children("*", "Button", true, false).filter(func(b): return b.text == "Set out")[0]
	go.pressed.emit()
	await get_tree().process_frame
	check("party set out", w.expl.groups.size() == 1 and w.expl.groups[0].kind == "travel")
	# arrive
	var g: Dictionary = w.expl.groups[0]
	for i in 200:
		if main.site_world != null:
			break
		for sv in g.members:
			if sv in w.survivors:
				w.detach_survivor(sv)   # (walked off the map)
		Game.time = max(Game.time, g.until)
		w.expl.tick()
		await get_tree().process_frame
	var sw = main.site_world
	check("arrived at the site", sw != null)
	if sw == null:
		finish()
		return
	for m in sw.monsters.duplicate():
		m.hp = 0.0
		m.die()
	sw.site.cleared = true
	main.site_hud.open_loot()
	await get_tree().process_frame
	var rl = main.site_hud.popup.find_children("*", "VBoxContainer", true, false).filter(func(x): return x.has_method("take"))[0]
	var rows: Array = rl._rows()
	check("raid loot has an Owned column", rl.COLS.any(func(c): return c[0] == "owned"))
	var base_b: int = rl.base_totals(w).get("bandages", 0)
	var brow = rows.filter(func(r): return r.id == "bandages")
	check("Owned counts what the base has", brow.is_empty() or brow[0].owned == base_b, [base_b, brow.map(func(r): return r.owned)])
	# loot something
	var sa = sw.survivors[0]
	sa.inventory_add(IG.make("scrap", 4))
	main.site_hud.close_popup()
	main.end_expedition()
	await get_tree().process_frame
	var rg: Dictionary = w.expl.groups[0] if w.expl.groups.size() > 0 else {}
	check("heading home", not rg.is_empty() and rg.kind == "return")
	Game.time = max(Game.time, rg.until)
	w.expl.tick()
	await get_tree().process_frame
	var back = null
	for s in w.survivors:
		if s.sname == sa.sname:
			back = s
	check("back at the base", back != null)
	check("supplies and loot carried, not dropped in a heap", back != null and back.job != null and back.carrying.size() >= 2, back.carrying if back != null else null)
	check("the wielded weapon stays in hand", back == null or back.wield >= 0 or back.inventory.is_empty())
	var hz0: int = map.count_at(zc, "rag")
	for i in 400:
		for k in 10:
			w._tick(1.0 / 10.0)
		if i % 5 == 0:
			await get_tree().process_frame
		if w.survivors.all(func(o): return o.carrying.is_empty()):
			break
	check("the rag went to its zone", map.count_at(zc, "rag") > hz0, [hz0, map.count_at(zc, "rag")])
	var mid: Vector2i = w.drop_cell()
	var near_mid := 0
	for dy in range(-5, 6):
		for dx in range(-5, 6):
			near_mid += map.count_at(mid + Vector2i(dx, dy), "scrap")
	check("loot with no zone is left in the middle of the base", near_mid >= 4, near_mid)
	check("hands empty afterwards", back.carrying.is_empty(), back.carrying)
	_travel_food(main)
	finish()


func strip_food(s) -> void:
	for it in s.inventory.duplicate():
		if Needs.is_food(it.id) or Needs.is_drink(it.id):
			s.inventory.erase(it)


## Food and water on the road: what a trip needs, packed from storage, eaten
## on the way there and back.
func _travel_food(main) -> void:
	var w = main.world
	w.horde.next_time = Game.time + 1e9
	var a = w.survivors[0]
	var b = w.survivors[1]
	strip_food(a)
	strip_food(b)
	# well fed: a short walk needs nothing packed (what's in them will do)
	for sv in [a, b]:
		sv.kcal_deficit = 0.0
		sv.thirst = 0.0
	check("well fed: a 1 h trip needs no packed food or water", TravelFood.short([a, b], 1.0) == "", TravelFood.need([a, b], 1.0))
	check("full bars cover a 5 h walk each way", TravelFood.short([a, b], 5.0) == "", TravelFood.need([a, b], 5.0))
	b.kcal_deficit = 1750.0
	check("the hungriest sets it: one hungry survivor means packing again", TravelFood.need([a, b], 1.0).kcal > 0.0, TravelFood.need([a, b], 1.0))
	# from here on: no reserve left (at the "very hungry" line)
	for sv in [a, b]:
		sv.kcal_deficit = 1800.0
		sv.thirst = 300.0
	var hrs := 3.0
	var nd := TravelFood.need([a, b], hrs)
	print("  need for 2 people, 3 h each way: %d kcal, %.1f L" % [int(nd.kcal), TravelFood.litres(nd.quench)])
	check("a 3 h trip needs food for there and back", nd.kcal > 1000.0 and nd.quench > 200.0, nd)
	check("empty packs: short of food and water", TravelFood.short([a, b], hrs) != "", TravelFood.short([a, b], hrs))
	var miss: String = TravelFood.auto_pack(w, [a, b], hrs)
	var hv := TravelFood.carried([a, b])
	print("  packed: %d kcal, %.1f L (short: '%s')" % [int(hv.kcal), TravelFood.litres(hv.quench), miss])
	check("auto-packing takes enough from storage", miss == "" and TravelFood.short([a, b], hrs) == "", [miss, hv])
	for sv in [a, b]:
		print("  before ", sv.sname, ": ", sv.inventory.filter(func(x): return TravelFood.value(x) != Vector2.ZERO).map(func(x): return "%s x%d %s" % [x.id, x.n, str(TravelFood.value(x))]))
	var k0: float = a.kcal_deficit
	var t0: float = a.thirst
	TravelFood.eat_leg([a, b], hrs)
	check("the walk there: eaten from the packs, no hunger", a.kcal_deficit <= k0 + 1.0 and a.thirst <= t0 + 1.0, [k0, a.kcal_deficit, t0, a.thirst])
	for sv in [a, b]:
		print("  after ", sv.sname, ": ", sv.inventory.filter(func(x): return TravelFood.value(x) != Vector2.ZERO).map(func(x): return "%s x%d" % [x.id, x.n]))
	var left := TravelFood.carried([a, b])
	check("about half the supplies are left for the way back", left.kcal >= nd.kcal * 0.4 and left.kcal < hv.kcal, [left, hv])
	TravelFood.eat_leg([a, b], hrs)
	check("the walk back: enough too", a.kcal_deficit <= k0 + 1.0, [k0, a.kcal_deficit])
	strip_food(a)
	strip_food(b)
	var k1: float = a.kcal_deficit
	TravelFood.eat_leg([a, b], hrs)
	check("nothing packed: hungry and thirsty", a.kcal_deficit > k1 + 100.0, [k1, a.kcal_deficit])
