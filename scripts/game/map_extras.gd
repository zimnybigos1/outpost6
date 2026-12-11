## Map extras as places: CBN's map extras - supply drops,
## crashed helicopters and planes, military and bandit roadblocks, road
## mayhem, lost squads and campers, nests - each a small raid map of its own,
## spotted by scouts or by the "location spotted" event, and there only for
## a while (they're picked over, they burn out, the dead get up and leave):
## past its time the place is gone from the list.
##
## The Outpost 6 mod's own/map_extras.json says which, where (the land it
## lies in), for how long, and how: "mapgen" applies CBN's own update_mapgen
## for it; "function" is Outpost 6's version of the CBN C++ map extra, made
## from CBN's own item, monster and vehicle groups (map_extra_supplydrop,
## crashed_helicopters, military_vehicles, GROUP_SPIDER…).
extends RefCounted

const ItemGroups = preload("res://scripts/core/itemgroups.gd")
const WildMap = preload("res://scripts/world/wild_map.gd")
const Mapgen = preload("res://scripts/world/mapgen.gd")


static func cfg() -> Dictionary:
	return Content.o6.get("o6_map_extras", {}).get("default", {})


static func info(id: String) -> Dictionary:
	return cfg().get("extras", {}).get(id, {})


static func name_of(id: String) -> String:
	return Content.tr_name(Content.map_extras.get(id, {}).get("name", id.trim_prefix("mx_").capitalize()))


## The ones that can be spotted (the mod lists them, CBN has them, and
## they're not blacklisted).
static func enabled() -> Array:
	var out: Array = []
	var bl: Dictionary = cfg().get("blacklist", {})
	for id in cfg().get("extras", {}):
		if Content.map_extras.has(id) and not bl.has(id):
			if str(info(id).get("how", "")) == "mapgen" and Content.mapgen_for(str(info(id).get("mapgen", id))).is_empty():
				continue
			out.append(id)
	return out


## CBN map extras the mod leaves out, with why ({id: reason}).
static func left_out() -> Dictionary:
	var out := {}
	var bl: Dictionary = cfg().get("blacklist", {})
	for id in Content.map_extras:
		if bl.has(id):
			out[id] = str(bl[id])
		elif not cfg().get("extras", {}).has(id):
			out[id] = "not in Outpost 6 yet"
	return out


## A newly spotted one, as a known location.
static func make_location(rng: RandomNumberGenerator, id: String = "") -> Dictionary:
	var ids := enabled()
	if ids.is_empty():
		return {}
	if id == "" or not ids.has(id):
		var table := {}
		for k in ids:
			table[k] = float(info(k).get("weight", 1))
		id = Content.weighted_pick(table, rng)
	var e := info(id)
	var hrs: Array = e.get("hours", [48, 96])
	var d: Array = cfg().get("distance_km", [1.0, 6.0])
	var host := str(e.get("host", "field"))
	return {"key": "%s_%d" % [id, rng.randi() % 100000], "kind": "extra", "extra": id, "host": host,
		"wild": "field" if host == "road" else host, "name": name_of(id), "tiles": [], "weight": 0.0, "spawns": {}, "visited": 0,
		"distance_km": snappedf(rng.randf_range(float(d[0]), float(d[1])), 0.1),
		"spotted": Game.time, "expires": Game.time + rng.randf_range(float(hrs[0]), float(hrs[1])) * 3600.0}


## Hours until it's gone (or INF for a place that stays).
static func hours_left(loc: Dictionary) -> float:
	if not loc.has("expires"):
		return INF
	return (float(loc.expires) - Game.time) / 3600.0


# ================================================================ building

## Puts it on a wild map just built (WildMap.build): `info` gets its monster
## spawns, vehicles, and the fields and NPCs for the world to add once the
## map is set up ("fields": [[cell, id, intensity]], "npcs": [[cell, class, kind]]).
static func build(map, loc: Dictionary, inf: Dictionary, rng: RandomNumberGenerator) -> void:
	var id := str(loc.get("extra", ""))
	var e := info(id)
	var n := int(WildMap.cfg().get("size_omt", 3))
	var o := Vector2i(WildMap.MARGIN, WildMap.MARGIN) + Vector2i(n / 2, n / 2) * WildMap.OMT   # the middle tile
	if str(e.get("host", "")) == "road":
		_road(map, o, n)
	var ctx := {"spawns": [], "vehicles": [], "mon_density": 0.12, "item_rate": 1.0}
	if str(e.get("how", "")) == "mapgen":
		var mgs: Array = Content.mapgen_for(str(e.get("mapgen", id)))
		if not mgs.is_empty():
			map.begin_batch()
			Mapgen.apply(map, Mapgen.pick_weighted(mgs, rng), o, rng, 0, ctx)
			map.end_batch()
	else:
		map.begin_batch()
		match id:
			"mx_supplydrop": _supplydrop(map, o, rng, ctx)
			"mx_helicopter": _crash(map, o, rng, ctx, "crashed_helicopters", "map_extra_military", "mon_zombie_soldier")
			"mx_aircraft": _crash(map, o, rng, ctx, "crashed_aircraft", "map_extra_corpse", "")
			"mx_crater": _crater(map, o, rng)
			"mx_roadblock": _roadblock(map, o, rng, ctx, true)
			"mx_bandits_block": _roadblock(map, o, rng, ctx, false)
			"mx_mayhem": _mayhem(map, o, rng, ctx)
			"mx_roadworks": _roadworks(map, o, rng, ctx)
			"mx_spider": _spiders(map, o, rng, ctx)
		map.end_batch()
	for sp in ctx.spawns:
		inf.spawns.append(sp)
	if not inf.has("vehicles"):
		inf["vehicles"] = []
	inf.vehicles.append_array(ctx.vehicles)
	inf["fields"] = ctx.get("fields", [])
	inf["npcs"] = ctx.get("npcs", [])
	inf["extra_center"] = o + Vector2i(WildMap.OMT / 2, WildMap.OMT / 2)


## A road east-west through the middle tile (a CBN road: two lanes, a
## dashed yellow line), clear of trees.
static func _road(map, o: Vector2i, _n: int) -> void:
	map.begin_batch()
	var y0: int = o.y + 6
	for x in range(WildMap.MARGIN - 4, map.w - WildMap.MARGIN + 4):
		for dy in 12:
			var c := Vector2i(x, y0 + dy)
			if not map.in_bounds(c):
				continue
			map.set_furn(c, "")
			map.set_ter(c, "t_pavement_y" if (dy == 5 or dy == 6) and x % 4 < 2 else "t_pavement")
	map.end_batch()


static func _free(map, c: Vector2i) -> bool:
	return map.in_bounds(c) and map.move_cost(c) > 0 and not map.has_furn(c)


static func _near(map, at: Vector2i, r: int, rng: RandomNumberGenerator) -> Vector2i:
	for i in 40:
		var c := at + Vector2i(rng.randi_range(-r, r), rng.randi_range(-r, r))
		if _free(map, c):
			return c
	return at


static func _loot(map, c: Vector2i, group: String, rng: RandomNumberGenerator, rolls: int = 1) -> void:
	if not Content.item_groups.has(group):
		return
	for i in rolls:
		for it in ItemGroups.roll(group, rng):
			map.add_item(c, it)


## A dead body with what they had on them.
static func _body(map, c: Vector2i, group: String, rng: RandomNumberGenerator) -> void:
	if Content.items.has("corpse_generic_human"):
		map.add_item(c, ItemGroups.make("corpse_generic_human", 1))
	if group != "":
		_loot(map, c, group, rng)


static func _field(ctx: Dictionary, c: Vector2i, id: String, i: int = 1) -> void:
	if not ctx.has("fields"):
		ctx["fields"] = []
	ctx.fields.append([c, id, i])


static func _veh(ctx: Dictionary, c: Vector2i, group: String, deg: int, status: int, wreck := false) -> void:
	ctx.vehicles.append([c, group, deg, -1, status, "wreck" if wreck else ""])


static func _mon(ctx: Dictionary, c: Vector2i, who: String, n: int) -> void:
	if n > 0 and who != "":
		ctx.spawns.append([c, who, n])


## CBN mx_supplydrop: crates dropped from the air, a few apart, full of
## military supplies (map_extra_supplydrop); the noise drew a few of the dead.
static func _supplydrop(map, o: Vector2i, rng: RandomNumberGenerator, ctx: Dictionary) -> void:
	var mid := o + Vector2i(12, 12)
	for i in rng.randi_range(3, 6):
		var c := _near(map, mid, 7, rng)
		map.set_furn(c, "f_crate_c")
		_loot(map, c, "map_extra_supplydrop", rng, rng.randi_range(1, 2))
	_mon(ctx, _near(map, mid, 10, rng), "GROUP_ZOMBIE", rng.randi_range(2, 5))


## CBN mx_helicopter / mx_aircraft: a wreck (crashed_helicopters,
## crashed_aircraft), torn-off metal strewn round it, scorched ground, the
## crew dead about it (some of them back on their feet).
static func _crash(map, o: Vector2i, rng: RandomNumberGenerator, ctx: Dictionary, group: String, crew_items: String, crew_zombie: String) -> void:
	var mid := o + Vector2i(12, 12)
	for i in 70:
		var c := mid + Vector2i(rng.randi_range(-8, 8), rng.randi_range(-8, 8))
		if not _free(map, c) or Vector2(c - mid).length() > 8.0:
			continue
		if rng.randf() < 0.35:
			map.set_ter(c, "t_dirt")
			if rng.randf() < 0.3 and Content.fidx("f_ash") >= 0:
				map.set_furn(c, "f_ash")
		elif rng.randf() < 0.25 and Content.fidx("f_wreckage") >= 0:
			map.set_furn(c, "f_wreckage")
		elif rng.randf() < 0.3:
			for it_id in ["scrap", "steel_chunk", "wire", "sheet_metal_small"]:
				if Content.items.has(it_id) and rng.randf() < 0.4:
					map.add_item(c, ItemGroups.make(it_id, rng.randi_range(1, 3)))
	_veh(ctx, mid, group, [0, 90, 180, 270][rng.randi() % 4], 1, true)
	for i in rng.randi_range(2, 5):
		_body(map, _near(map, mid, 9, rng), crew_items, rng)
	if crew_zombie != "" and Content.monsters.has(crew_zombie):
		_mon(ctx, _near(map, mid, 9, rng), crew_zombie, rng.randi_range(1, 3))
	_mon(ctx, _near(map, mid, 12, rng), "GROUP_ZOMBIE", rng.randi_range(2, 6))
	for i in 3:
		_field(ctx, _near(map, mid, 4, rng), "fd_smoke", 2)


## CBN mx_crater: a blast crater with rubble round it.
static func _crater(map, o: Vector2i, rng: RandomNumberGenerator) -> void:
	var mid := o + Vector2i(12, 12)
	var r := rng.randi_range(4, 7)
	for dy in range(-r - 1, r + 2):
		for dx in range(-r - 1, r + 2):
			var c := mid + Vector2i(dx, dy)
			var d := Vector2(dx, dy).length()
			if not map.in_bounds(c) or d > r + 1:
				continue
			map.set_furn(c, "")
			if d <= r:
				map.set_ter(c, "t_pit_shallow" if d < r - 1 else "t_dirtmound")
			elif rng.randf() < 0.5:
				for it_id in ["rock", "scrap"]:
					if Content.items.has(it_id) and rng.randf() < 0.5:
						map.add_item(c, ItemGroups.make(it_id, 1))


## CBN mx_roadblock (military: sandbags across the road, a military
## vehicle, turrets, dead soldiers and the ones who got up) or
## mx_bandits_block (a barricade of wrecks, the bandits who hold it).
static func _roadblock(map, o: Vector2i, rng: RandomNumberGenerator, ctx: Dictionary, military: bool) -> void:
	var x: int = o.x + rng.randi_range(8, 15)
	for y in range(o.y + 6, o.y + 18):
		var c := Vector2i(x, y)
		if (y - o.y) in [11, 12] and military:
			continue   # a gap for their vehicle
		map.set_furn(c, "f_sandbag_half" if military else ("f_barricade_road" if rng.randf() < 0.6 else "f_wreckage"))
	if military:
		_veh(ctx, Vector2i(x - 4, o.y + 9), "military_vehicles", 0, 1)
		for i in rng.randi_range(1, 2):
			if Content.monsters.has("mon_turret_rifle"):
				_mon(ctx, Vector2i(x + 1, o.y + rng.randi_range(7, 16)), "mon_turret_rifle", 1)
		for i in rng.randi_range(2, 5):
			_body(map, _near(map, Vector2i(x - 2, o.y + 12), 5, rng), "map_extra_military", rng)
		_mon(ctx, Vector2i(x - 3, o.y + 12), "mon_zombie_soldier", rng.randi_range(2, 5))
	else:
		_veh(ctx, Vector2i(x + 5, o.y + 9), "bandit_vehicles", 90, 1)
		for i in rng.randi_range(3, 5):
			if not ctx.has("npcs"):
				ctx["npcs"] = []
			ctx.npcs.append([_near(map, Vector2i(x + 2, o.y + 12), 4, rng), "NC_BANDIT" if rng.randf() < 0.7 else "NC_THUG", "bandit"])
		for i in rng.randi_range(1, 3):
			_body(map, _near(map, Vector2i(x - 5, o.y + 12), 6, rng), "map_extra_corpse", rng)
		_loot(map, _near(map, Vector2i(x + 3, o.y + 12), 2, rng), "NC_BANDIT_misc", rng, 2)


## CBN mx_mayhem: a pile-up on the road, the dead in and round the cars,
## blood on the tarmac, and the ones that got up.
static func _mayhem(map, o: Vector2i, rng: RandomNumberGenerator, ctx: Dictionary) -> void:
	var y: int = o.y + 9
	var x0: int = o.x - 6
	for i in rng.randi_range(3, 5):
		_veh(ctx, Vector2i(x0 + i * 7 + rng.randi_range(-1, 1), y + rng.randi_range(-1, 3)), "city_vehicles", rng.randi_range(0, 359), 1)
	for i in rng.randi_range(3, 7):
		var c := _near(map, Vector2i(o.x + 12, y + 2), 10, rng)
		_body(map, c, "map_extra_corpse", rng)
		_field(ctx, c, "fd_blood", 1)
	_mon(ctx, Vector2i(o.x + 12, y + 2), "GROUP_ZOMBIE", rng.randi_range(4, 10))


## CBN mx_roadworks: a stretch of road being dug up, the machines left
## there, barriers, tools (mx_roadworks items), and the workers.
static func _roadworks(map, o: Vector2i, rng: RandomNumberGenerator, ctx: Dictionary) -> void:
	var x0: int = o.x + 4
	for x in range(x0, x0 + 16):
		for y in range(o.y + 6, o.y + 12):
			var c := Vector2i(x, y)
			if rng.randf() < 0.5:
				map.set_ter(c, "t_dirt")
			elif rng.randf() < 0.15:
				map.set_ter(c, "t_dirtmound")
	for x in [x0 - 1, x0 + 16]:
		for y in range(o.y + 6, o.y + 12):
			map.set_furn(Vector2i(x, y), "f_barricade_road")
	for vid in ["road_roller", "excavator"]:
		if Content.vehicle_protos.has(vid) and rng.randf() < 0.7:
			_veh(ctx, _near(map, Vector2i(x0 + rng.randi_range(2, 13), o.y + 14), 1, rng), vid, 0, 1)
	for i in rng.randi_range(2, 4):
		_loot(map, _near(map, Vector2i(x0 + 8, o.y + 9), 6, rng), "mx_roadworks", rng)
	_mon(ctx, Vector2i(x0 + 8, o.y + 9), "GROUP_ZOMBIE", rng.randi_range(2, 6))


## CBN mx_spider: a stand of trees thick with webs, egg sacs, and the spiders.
static func _spiders(map, o: Vector2i, rng: RandomNumberGenerator, ctx: Dictionary) -> void:
	var mid := o + Vector2i(12, 12)
	for i in 60:
		var c := mid + Vector2i(rng.randi_range(-9, 9), rng.randi_range(-9, 9))
		if map.in_bounds(c) and map.move_cost(c) > 0:
			_field(ctx, c, "fd_web", 1)
	for i in rng.randi_range(1, 3):
		var c := _near(map, mid, 6, rng)
		if Content.fidx("f_egg_sackws") >= 0:
			map.set_furn(c, "f_egg_sackws")
	_loot(map, _near(map, mid, 4, rng), "spider", rng, 2)
	_mon(ctx, mid, "GROUP_SPIDER", rng.randi_range(3, 7))
