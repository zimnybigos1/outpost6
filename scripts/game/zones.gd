## Zones: one place for every kind of zone, each a list of
## {id, name, cells: {idx: true}, color, …} painted on the map:
##   sort     haulers bring matching items here (world.zones; category, filter)
##   trap     every tile gets a trap of the zone's kind (item): builders set
##            them, and set a new one when one's used up
##   farm     every tile a farm plot for the zone's seed (Farming)
##   parking  vehicles back from raids park here (world.parking is all of
##            them together); auto repair, auto deconstruct; vehicles can be
##            given a zone of their own (vehicle.park_zone)
extends RefCounted

const Farming = preload("res://scripts/game/farming.gd")
const Devices = preload("res://scripts/game/devices.gd")

const KINDS := ["sort", "trap", "farm", "parking"]
const COLORS := [Color(0.95, 0.55, 0.3), Color(0.45, 0.75, 1.0), Color(0.6, 0.9, 0.4), Color(0.9, 0.45, 0.85),
	Color(1.0, 0.85, 0.35), Color(0.4, 0.9, 0.85), Color(0.85, 0.85, 0.85), Color(1.0, 0.5, 0.55)]


static func list(world, kind: String) -> Array:
	match kind:
		"trap":
			return world.trap_zones
		"farm":
			return world.farm_zones
		"parking":
			return world.parking_zones
	return world.zones


static func title(kind: String) -> String:
	return {"sort": Lang.t("Sorting"), "trap": Lang.t("Traps"), "farm": Lang.t("Farming"), "parking": Lang.t("Parking")}.get(kind, kind)


static func new_zone(world, kind: String) -> Dictionary:
	if kind == "sort":
		var z0: Dictionary = world.new_zone()
		z0["id"] = _uid(world)
		return z0
	var zs := list(world, kind)
	var z := {"id": _uid(world), "name": "%s %d" % [{"trap": Lang.t("Traps"), "farm": Lang.t("Field"), "parking": Lang.t("Parking")}[kind], zs.size() + 1],
		"auto_name": true, "cells": {}, "color": COLORS[(zs.size() + KINDS.find(kind) * 2) % COLORS.size()]}
	match kind:
		"trap":
			z["item"] = ""
		"farm":
			z["seed"] = ""
		"parking":
			z["auto_repair"] = false
			z["auto_deconstruct"] = false
	zs.append(z)
	return z


static func _uid(world) -> int:
	world.zone_uid += 1
	return world.zone_uid


static func by_id(world, kind: String, id: int):
	for z in list(world, kind):
		if int(z.get("id", -1)) == id:
			return z
	return null


## Can tile c be part of a zone of this kind?
static func valid(world, kind: String, c: Vector2i) -> bool:
	var map = world.map
	if not map.in_bounds(c):
		return false
	match kind:
		"trap":
			return map.passable_s(c)
		"farm":
			return Farming.plot_ok(world, c) or world.plots.has(map.idx(c))
		"parking":
			# (a vehicle standing there blocks walking, not parking)
			var open: bool = map.passable_s(c) or map.rammable(c) or (world.vehicle_at(c) != null and map.move_cost_raw(c) > 0)
			return open and not map.indoors(c) and (not map.has_levels() or map.level_of(c) == 0)
	return true


## Paints tile c into zone z (taking it out of any other zone of the kind).
static func paint(world, kind: String, z: Dictionary, c: Vector2i) -> bool:
	if not valid(world, kind, c):
		return false
	var i: int = world.map.idx(c)
	for o in list(world, kind):
		o.cells.erase(i)
	z.cells[i] = true
	match kind:
		"farm":
			if str(z.get("seed", "")) != "":
				if world.plots.has(i):
					world.plots[i].seed = str(z.seed)
				else:
					Farming.add_plot(world, c, str(z.seed))
		"trap":
			_trap_cell(world, z, c)
		"parking":
			rebuild_parking(world)
	return true


static func erase(world, kind: String, c: Vector2i) -> void:
	var i: int = world.map.idx(c)
	for o in list(world, kind):
		o.cells.erase(i)
	match kind:
		"farm":
			world.plots.erase(i)   # (what's planted keeps growing)
		"trap":
			var d = world.designations.get(i)
			if d != null and d.kind == "trap":
				world.designations.erase(i)
		"parking":
			rebuild_parking(world)


static func delete(world, kind: String, z: Dictionary) -> void:
	for i in z.cells.keys():
		erase(world, kind, world.map.cell_of_idx(int(i)))
	list(world, kind).erase(z)
	if kind == "parking":
		for vh in world.vehicles:
			if int(vh.park_zone) == int(z.get("id", -2)):
				vh.park_zone = -1
		rebuild_parking(world)


## A farm zone's seed changed: its plots grow that next.
static func set_seed(world, z: Dictionary, seed: String) -> void:
	z.seed = seed
	for i in z.cells:
		var c: Vector2i = world.map.cell_of_idx(int(i))
		if world.plots.has(int(i)):
			world.plots[int(i)].seed = seed
		elif seed != "":
			Farming.add_plot(world, c, seed)


## A trap zone's kind of trap changed: the spots not set yet get the new one.
static func set_trap(world, z: Dictionary, item: String) -> void:
	z.item = item
	for i in z.cells:
		var d = world.designations.get(int(i))
		if d != null and d.kind == "trap" and d.worker == null:
			world.designations.erase(int(i))
		_trap_cell(world, z, world.map.cell_of_idx(int(i)))


static func _trap_cell(world, z: Dictionary, c: Vector2i) -> void:
	var item := str(z.get("item", ""))
	var i: int = world.map.idx(c)
	if item == "" or world.traps.has(i) or world.designations.has(i):
		return
	# one spot marked per trap in storage (the rest tried again when there are more)
	var pending := 0
	for d in world.designations.values():
		if d.kind == "trap" and str(d.get("item", "")) == item and d.worker == null:
			pending += 1
	if world.map.total_free(item) <= pending:
		return
	world.designate_trap(c, item)


static func rebuild_parking(world) -> void:
	world.parking.clear()
	for z in world.parking_zones:
		for i in z.cells:
			world.parking[int(i)] = true


## Where this vehicle may park: its own zone if it has one, else any.
static func parking_cells_for(world, vh) -> Dictionary:
	var z = by_id(world, "parking", int(vh.get("park_zone") if vh.get("park_zone") != null else -1))
	return z.cells if z != null and not z.cells.is_empty() else world.parking


## The parking zone the vehicle stands in (most of it), or null.
static func zone_under(world, vh):
	if vh.cells.is_empty():
		return null
	for z in world.parking_zones:
		var n := 0
		for i in vh.cells:
			if z.cells.has(int(i)):
				n += 1
		if n * 2 >= vh.cells.size():
			return z
	return null


# ---------------------------------------------------------------- upkeep

## Every half a minute or so: used-up traps set again, farm zones' plots,
## and parked vehicles repaired or taken apart where the zone says so.
static func tick(world) -> void:
	for z in world.trap_zones:
		for i in z.cells:
			_trap_cell(world, z, world.map.cell_of_idx(int(i)))
	for z in world.farm_zones:
		if str(z.get("seed", "")) == "":
			continue
		for i in z.cells:
			if not world.plots.has(int(i)):
				Farming.add_plot(world, world.map.cell_of_idx(int(i)), str(z.seed))
	var Care = load("res://scripts/game/vehicle_care.gd")
	for vh in world.vehicles:
		if vh.driver != null or not vh.home.is_empty() or absf(vh.v) > 0.1 or not vh.owned_by_player():
			continue
		var z = zone_under(world, vh)
		if z == null:
			continue
		if z.get("auto_deconstruct", false):
			Care.queue_deconstruct(world, vh)
		elif z.get("auto_repair", false):
			Care.queue_repair_all(world, vh)


## Saves from before the parking tiles become one zone, farm plots
## a zone per seed.
static func migrate(world) -> void:
	if world.parking_zones.is_empty() and not world.parking.is_empty():
		var z := new_zone(world, "parking")
		z.name = "Parking"
		for i in world.parking:
			z.cells[int(i)] = true
	if world.farm_zones.is_empty() and not world.plots.is_empty():
		var by_seed := {}
		for i in world.plots:
			var sd := str(world.plots[i].seed)
			if not by_seed.has(sd):
				var z2 := new_zone(world, "farm")
				z2.seed = sd
				z2.name = Farming.plant_name(sd)
				by_seed[sd] = z2
			by_seed[sd].cells[int(i)] = true
	for z in world.zones:
		if not z.has("id"):
			z["id"] = _uid(world)
	rebuild_parking(world)


# ---------------------------------------------------------------- choices

## Trap kinds (CBN place_trap items): [[item id, name, in storage]], those
## in storage first.
static func trap_choices(world) -> Array:
	var out: Array = []
	for id in Content.items:
		if Devices.trap_for_item(str(id)) == "":
			continue
		out.append([str(id), Content.item_name(str(id)), world.map.total_free(str(id))])
	out.sort_custom(func(a, b): return a[2] > b[2] if (a[2] > 0) != (b[2] > 0) else a[1] < b[1])
	return out


## Seeds: those in storage, plus the zone's own: [[id, name, count]].
static func seed_choices(world, current: String = "") -> Array:
	var counts: Dictionary = Farming.seeds_in_storage(world)
	if current != "" and not counts.has(current):
		counts[current] = 0
	var out: Array = []
	for id in counts:
		out.append([str(id), Farming.plant_name(str(id)), int(counts[id])])
	out.sort_custom(func(a, b): return a[1] < b[1])
	return out
