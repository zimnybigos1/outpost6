## Setting out (taking over someone on their way out, the timer while
## they walk off), parking zones over vehicles, a new vehicle kept through
## a reload, owned counts, packing supplies with a vehicle, things used on
## the spot and the pack limit, and liquids that live in their containers.
extends "res://tests/lib/test_case.gd"
const IG = preload("res://scripts/core/itemgroups.gd")
const Supplies = preload("res://scripts/game/supplies.gd")
const Jobs = preload("res://scripts/game/jobs.gd")
const Zones = preload("res://scripts/game/zones.gd")
const SG = preload("res://scripts/game/save_game.gd")
const TravelFood = preload("res://scripts/game/travel_food.gd")
const LootPanel = preload("res://scripts/ui/loot_panel.gd")
var spills := 0


func ticks(w, n: int) -> void:
	for i in n:
		w._tick(1.0 / 30.0)
		if i % 60 == 0:
			await get_tree().process_frame


func run(main) -> void:
	var w = main.world
	var map = w.map
	w.horde.next_time = Game.time + 1e9
	for m in w.monsters.duplicate():
		m.hp = 0.0
		m.die()
	map.spilled.connect(func(_c, _id, n): spills += n)
	for o in w.survivors:
		o.priorities = {"combat": 0, "build": 0, "craft": 0, "haul": 0}
		o._cancel_job()

	# --- taking over someone setting out: they don't vanish
	var s = w.survivors[3]
	w.expl.send_scouts([s], 4.0)
	await ticks(w, 30)
	check("setting out", s.departing and s in w.survivors)
	Game.set_controlled(s)
	await ticks(w, 60)
	check("taken over on the way out, they're still here", s in w.survivors and s.alive, [s in w.survivors])
	check("and still setting out", s.departing)
	await get_tree().process_frame
	await get_tree().process_frame
	check("the away list says they're setting out, no timer yet", main.hud.away_label.text.contains(tr("setting out")) and not main.hud.away_label.text.contains(" h"), main.hud.away_label.text)
	Game.set_controlled(null)
	var gone := false
	for i in 120:
		await ticks(w, 30)
		if not s in w.survivors:
			gone = true
			break
	check("let go, they walk off and leave", gone)
	var g = w.expl.groups.filter(func(x): return s in x.members)
	check("the clock starts once they're off the map", not g.is_empty() and not g[0].get("walking_out", true))

	# --- a parking zone over a parked vehicle
	var car = w.spawn_vehicle("car", map.nearest_passable(w.base_center + Vector2i(0, 14)), 0.0, 0, 50)
	var vc: Vector2i = car.mount_cell(Vector2i.ZERO)
	check("a parking zone can go over a vehicle", w.vehicle_at(vc) != null and Zones.valid(w, "parking", vc), [map.ter_id(vc)])

	# --- a new vehicle (no frame yet) is kept through a reload
	var nv = w.new_vehicle_frame(map.nearest_passable(w.base_center + Vector2i(-8, 14)), "frame_cross_ne" if Content.vehicle_parts.has("frame_cross_ne") else "frame_vertical")
	check("new vehicle queued", nv.parts.is_empty() and nv.tasks.size() == 1)
	var nvn: int = w.vehicles.size()
	main._load_data(SG.snapshot(main))
	await get_tree().process_frame
	w = main.world
	map = w.map
	map.spilled.connect(func(_c, _id, n): spills += n)
	w.horde.next_time = Game.time + 1e9
	var empties = w.vehicles.filter(func(x): return x.parts.is_empty())
	check("after loading it's still there, frame still queued", w.vehicles.size() == nvn and empties.size() == 1 and empties[0].tasks.size() == 1, [w.vehicles.size(), nvn, empties.size()])
	for o in w.survivors:
		o.priorities = {"combat": 0, "build": 0, "craft": 0, "haul": 0}
		o._cancel_job()
		o.thirst = 0.0

	# --- owned: storage, packs and cargo
	var a = w.survivors[0]
	var oid := "rock"
	var before: int = w.owned_count(oid)
	map.add_item(map.nearest_passable(w.base_center + Vector2i(3, 3)), {"id": oid, "n": 2})
	a.inventory_add({"id": oid, "n": 3})
	check("owned counts storage and packs", w.owned_count(oid) == before + 5, [before, w.owned_count(oid)])

	# --- things picked up to use right away don't fill the pack
	var b = w.survivors[1]
	var food := "apple" if Content.items.has("apple") else "bread"
	b.inventory_add({"id": food, "n": 1, "using": true})
	var v0: float = b.carried_volume_ml()
	b.inventory_add({"id": food, "n": 1})
	check("a meal being eaten takes no pack room", b.carried_volume_ml() > v0 and b.inventory.any(func(it): return it.get("using", false)), [v0, b.carried_volume_ml()])
	b.end_use()
	check("once done, it counts again (and joins the stack)", not b.inventory.any(func(it): return it.get("using", false)) and b.inventory.filter(func(it): return it.id == food).size() == 1)

	# --- liquids in containers
	var W := Supplies.CLEAN
	var bottle := "bottle_plastic"
	var per: int = Supplies.per_container(bottle, W)
	check("a bottle holds some water", per >= 1, per)
	var t1: Vector2i = map.nearest_passable(w.base_center + Vector2i(6, -6))
	map.items.erase(map.idx(t1))
	map.add_item(t1, {"id": bottle, "n": 3})
	map.add_item(t1, {"id": W, "n": per * 2 + 1})
	var full := 0
	var part := 0
	var empty := 0
	for it in map.items_at(t1):
		var l := Supplies.contents(it)
		if l.is_empty():
			empty += int(it.n)
		elif int(l.n) == per:
			full += int(it.n)
		else:
			part += int(it.n)
	check("water poured onto bottles fills them (2 full, 1 part)", full == 2 and part == 1 and empty == 0, map.items_at(t1))
	check("…and none of it lies loose", map.items_at(t1).all(func(it): return not Supplies.is_liquid(it.id)))
	var taken: Array = map.take(t1, W, 1, false)
	check("using some takes just the water; the bottles stay", taken.size() == 1 and taken[0].id == W and map.count_at(t1, bottle) == 3)
	var carried: Array = map.take(t1, W, per)
	check("carrying water off takes its bottle, full", carried.size() >= 1 and carried.all(func(it): return it.id == bottle and Supplies.units(it, W) > 0))
	var t2: Vector2i = map.nearest_passable(w.base_center + Vector2i(9, -6))
	map.items.erase(map.idx(t2))
	map.add_items(t2, carried)
	check("put down, the bottle still holds it", Supplies.liquid_count(map.items_at(t2), W) == Supplies.liquid_count(carried, W) and Supplies.liquid_count(carried, W) > 0)
	# poured where there's no container: into the nearest one with room, not the ground
	var t3: Vector2i = map.nearest_passable(w.base_center + Vector2i(12, -9))
	map.items.erase(map.idx(t3))
	var total0: int = map.total_count(W)
	var spill0 := spills
	map.add_item(t3, {"id": W, "n": 1})
	await get_tree().process_frame
	await get_tree().process_frame
	check("water with no container here goes into one nearby", map.total_count(W) == total0 + 1 and spills == spill0, [total0, map.total_count(W), spills - spill0])
	# drinking from a bottle on the ground: the bottle stays, with less in it
	var c = w.survivors[2]
	c._cancel_job()
	c.inventory = c.inventory.filter(func(it): return Supplies.container_ml(it.id) <= 0.0)
	c.wield = -1
	c.thirst = 300.0
	var have0: int = map.count_at(t2, W)
	var dj = Jobs.ConsumeJob.new("drink", {"cell": t2, "id": W})
	c.job = dj
	for i in 600:
		w._tick(1.0 / 30.0)
		if c.job != dj:
			break
	check("drinks from the bottle where it stands", c.thirst < 300.0 and map.count_at(t2, W) < have0, [c.thirst, have0, map.count_at(t2, W)])
	check("the bottle is still there", map.count_at(t2, bottle) >= 1)
	# a bottle in the pack: Drink
	c.thirst = 200.0
	c.inventory_add({"id": bottle, "n": 1, "liquid": {"id": W, "n": per}})
	var k: int = c.inventory.find(c.inventory.filter(func(it): return it.id == bottle)[0])
	check("a carried bottle of water offers Drink", c.use_label(c.inventory[k]) == Lang.t("Drink"), c.use_label(c.inventory[k]))
	c.use_item(k)
	check("drinking from it leaves the bottle", c.thirst < 200.0 and c.has_item(bottle) and Supplies.liquid_count(c.inventory, W) == per - 1, [c.thirst, Supplies.liquid_count(c.inventory, W)])
	# water into the pack with no room in its containers goes into containers where they stand
	c.inventory_add({"id": W, "n": 2})
	check("water added to a pack fills its bottle, the rest goes down into containers", Supplies.liquid_count(c.inventory, W) == per and c.inventory.all(func(it): return not Supplies.is_liquid(it.id)))
	# spawned liquids come in their container
	var rng := RandomNumberGenerator.new()
	var spawned: Array = [{"id": W, "n": per * 2}]
	IG._finish(spawned, rng)
	check("found water comes in its container", not spawned.is_empty() and spawned.all(func(it): return not Supplies.is_liquid(it.id) and Supplies.units(it, W) > 0), spawned)
	# old saves: loose water next to bottles goes into them
	var t4: Vector2i = map.nearest_passable(w.base_center + Vector2i(-12, -6))
	map.items.erase(map.idx(t4))
	map.items[map.idx(t4)] = [{"id": bottle, "n": 2}, {"id": W, "n": per}]
	main._load_data(SG.snapshot(main))
	await get_tree().process_frame
	w = main.world
	map = w.map
	check("an old save's loose water ends up in its bottles", map.count_at(t4, W) == per and map.items_at(t4).all(func(it): return not Supplies.is_liquid(it.id)), map.items_at(t4))
	w.horde.next_time = Game.time + 1e9

	# --- packing for a trip with a vehicle: what the packs can't take goes in it
	var party: Array = [w.survivors[0]]
	var vh = w.spawn_vehicle("car", map.nearest_passable(w.base_center + Vector2i(4, 16)), 0.0, 0, 50)
	var st: Vector2i = map.nearest_passable(w.base_center + Vector2i(-4, 4))
	map.items.erase(map.idx(st))
	map.add_item(st, {"id": "jug_plastic" if Content.items.has("jug_plastic") else bottle, "n": 30, "liquid": {"id": W, "n": Supplies.per_container("jug_plastic" if Content.items.has("jug_plastic") else bottle, W)}})
	map.add_item(st, IG.make("can_beans" if Content.items.has("can_beans") else food, 60))
	party[0].inventory = party[0].inventory.filter(func(it): return Supplies.container_ml(it.id) <= 0.0)
	party[0].wield = -1
	var cargo0: int = vh.cargo_items().size()
	var miss: String = TravelFood.auto_pack(w, party, 120.0, 1.0, vh)
	check("a long trip packs into the vehicle too", vh.cargo_items().size() > cargo0, [miss, cargo0, vh.cargo_items().size(), TravelFood.carried(party)])
	check("and its cargo counts as carried", TravelFood.carried(party, vh).quench > TravelFood.carried(party).quench)
	# on the road: once the packs are empty, they drink from the vehicle's cargo
	var trav = w.survivors[2]
	var keep_inv: Array = trav.inventory
	trav.inventory = []
	trav.wield = -1
	trav.thirst = 0.0
	var vd: Dictionary = vh.to_data()
	var in_cargo: int = 0
	for p in vd.parts:
		in_cargo += Supplies.liquid_count(p.get("items", []), W)
	TravelFood.eat_leg([trav], 12.0, 1.0, [vd])
	var after: int = 0
	for p in vd.parts:
		after += Supplies.liquid_count(p.get("items", []), W)
	check("on the road they drink from the vehicle's cargo", in_cargo > 0 and after < in_cargo and trav.thirst < 50.0, [in_cargo, after, trav.thirst])
	trav.inventory = keep_inv
	var lp = LootPanel.new(main.hud, party, "send", vh)
	check("the supplies screen knows the vehicle", lp._veh() == vh)
	lp.free()
	# --- refuelling from a jerrycan: the fuel goes in, the can stays (with what's left)
	var VS = load("res://scripts/vehicles/vehicle_systems.gd")
	var fuel := "gasoline"
	var tank = null
	for p in VS.tanks(vh):
		if str(p.fuel_id) == fuel or str(p.fuel_id) == "":
			tank = p
	if tank != null and Content.items.has("jerrycan"):
		tank.fuel_id = fuel
		tank.fuel = 0.0
		vh.dirty()
		var js: Vector2i = map.nearest_passable(w.base_center + Vector2i(-6, 8))
		map.items.erase(map.idx(js))
		var jper: int = Supplies.per_container("jerrycan", fuel)
		map.add_item(js, {"id": "jerrycan", "n": 1, "liquid": {"id": fuel, "n": jper}})
		var want: int = mini(jper / 2, 8)
		var rt = w.queue_vehicle_task(vh, "refuel", fuel, tank.mount, null, want)
		var mech = w.survivors[1]
		mech._cancel_job()
		mech.priorities = {"combat": 0, "build": 0, "craft": 0, "haul": 1, "mechanic": 1}
		for o in w.survivors:
			o.thirst = 0.0
			o.kcal_deficit = 0.0
			o.fatigue = 0.0
		for i in 9000:
			w._tick(1.0 / 30.0)
			if not w.blueprints.has(rt):
				break
			if i % 300 == 0:
				for o in w.survivors:
					o.thirst = 0.0
					o.kcal_deficit = 0.0
					o.fatigue = 0.0
				await get_tree().process_frame
		check("refuelled from a jerrycan", float(tank.fuel) > 0.0 and not w.blueprints.has(rt), [tank.fuel, rt.status(map) if w.blueprints.has(rt) else "done"])
		var gas_cans := 0
		for ii in map.items:
			for it in map.items[ii]:
				if it.id == "jerrycan" and str(Supplies.contents(it).get("id", "")) == fuel:
					gas_cans += int(it.n)
		check("the jerrycan is still around, with the rest in it", gas_cans == 1 and map.total_count(fuel) == jper - want, [gas_cans, map.total_count(fuel), jper - want])
	# --- a filled container is shown, counted, sorted and searched as its liquid
	var StorageMenu = load("res://scripts/ui/storage_menu.gd")
	var sv: Vector2i = map.nearest_passable(w.base_center + Vector2i(14, 4))
	map.items.erase(map.idx(sv))
	var empties0: int = int(StorageMenu.gather_items(w, false).get(bottle, {"n": 0}).n)
	map.add_item(sv, {"id": bottle, "n": 3, "liquid": {"id": W, "n": per}})
	map.add_item(sv, {"id": bottle, "n": 2})
	var stock: Dictionary = StorageMenu.gather_items(w, false)
	check("storage lists the water, saying it's in the bottles", stock.has(W) and int(stock[W]["in"].get(bottle, 0)) >= 3)
	check("…and the bottles row is just the empty ones", int(stock.get(bottle, {"n": 0}).n) == empties0 + 2, [stock.get(bottle), empties0])
	check("its name says what it's in", Supplies.view_name({"id": W, "n": 6, "in": {bottle: 3}}).contains(Content.item_name(bottle, 3)))
	check("free bottles here are the empty ones", map.free_at(sv, bottle) == 2, map.free_at(sv, bottle))
	var zone := {"name": "drinks", "cells": [map.idx(sv)], "category": Content.item_category(W), "filter": ""}
	check("a zone for drinks takes the bottled water", w.zone_matches(zone, W) and not w.zone_matches(zone, bottle) or Content.item_category(W) == Content.item_category(bottle))
	var tv: Dictionary = main.hud._tile_view(map.items_at(sv))
	check("the tile's menu lists water (in bottles) and empty bottles", tv.has(W) and tv.has(bottle) and int(tv[bottle].n) == 2, tv)
	check("nothing spilled in all of it", spills == 0, spills)
	finish()
