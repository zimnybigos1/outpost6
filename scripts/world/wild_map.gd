## Generic wilderness locations: forest, field, river and swamp, built from
## CBN's regional settings (forest_mapgen_settings, field_coverage, region
## terrain/furniture tables). Few or no zombies; you come here for resources.
extends RefCounted

const ItemGroups = preload("res://scripts/core/itemgroups.gd")

const OMT := 24
const MARGIN := 14
const KINDS := ["forest", "field", "river", "swamp"]


static func cfg() -> Dictionary:
	return Content.balance().get("exploration", {}).get("wild", {})


static func kind_cfg(kind: String) -> Dictionary:
	return cfg().get(kind, {})


## A known-location entry for a wild place.
static func make_location(kind: String, rng: RandomNumberGenerator) -> Dictionary:
	var k := kind_cfg(kind)
	var d: Array = k.get("distance_km", [1.0, 4.0])
	return {"key": "wild_" + kind, "kind": "wild", "wild": kind, "name": str(k.get("name", kind.capitalize())),
		"tiles": [], "weight": 0.0, "spawns": {}, "visited": 0,
		"distance_km": snappedf(rng.randf_range(float(d[0]), float(d[1])), 0.1)}


static func size() -> Vector2i:
	var n := int(cfg().get("size_omt", 3))
	return Vector2i(n * OMT + MARGIN * 2, n * OMT + MARGIN * 2)


static func _put(map, c: Vector2i, id: String, rng: RandomNumberGenerator) -> void:
	id = Content.resolve_region_id(id, rng)
	if id.begins_with("f_"):
		if Content.fidx(id) >= 0:
			map.set_furn(c, id)
	elif Content.tidx(id) >= 0:
		map.set_ter(c, id)


static func _components(map, c: Vector2i, comps: Dictionary, rng: RandomNumberGenerator) -> void:
	var keys: Array = comps.keys()
	keys.sort_custom(func(a, b): return int(comps[a].get("sequence", 0)) < int(comps[b].get("sequence", 0)))
	for k in keys:
		var comp: Dictionary = comps[k]
		var ch: int = max(1, int(Content.num(comp.get("chance", 1))))
		if rng.randi_range(1, ch) == 1:
			_put(map, c, Content.weighted_pick(comp.get("types", {}), rng), rng)
			return


## Returns the same shape as ExpeditionMap.build.
static func build(map, kind: String, rng: RandomNumberGenerator) -> Dictionary:
	var region: Dictionary = Content.region()
	var forests: Dictionary = region.get("forest_mapgen_settings", {})
	var field: Dictionary = region.get("field_coverage", {})
	var noise := FastNoiseLite.new()
	noise.seed = rng.randi()
	noise.frequency = 0.035
	map.begin_batch()
	var river_y: int = map.h / 2
	for y in map.h:
		for x in map.w:
			var c := Vector2i(x, y)
			var n := noise.get_noise_2d(x, y)
			var biome := kind
			# forests have clearings, fields have copses
			if kind == "forest" and n < -0.35:
				biome = "field"
			elif kind == "field" and n > 0.45:
				biome = "forest"
			elif kind == "river":
				biome = "forest" if n > 0.25 else "field"
			match biome:
				"forest", "swamp":
					var fs: Dictionary = forests.get("forest_water" if biome == "swamp" else ("forest_thick" if n > 0.3 else "forest"), {})
					_put(map, c, Content.weighted_pick(fs.get("groundcover", {"t_region_groundcover_forest": 1}), rng), rng)
					_components(map, c, fs.get("components", {}), rng)
					if biome == "swamp" and n > 0.15 and rng.randf() < 0.7:
						map.set_ter(c, "t_water_sh" if n < 0.4 else "t_water_dp")
						map.set_furn(c, "")
						if rng.randf() < 0.05:
							_put(map, c, "f_region_water_plant", rng)
				"field":
					_put(map, c, "t_region_groundcover", rng)
					var cov := float(field.get("percent_coverage", 0.2)) / 100.0 * 10.0
					if rng.randf() < cov:
						var other: Dictionary = field.get("other", {})
						_put(map, c, Content.weighted_pick(other, rng) if not other.is_empty() else str(field.get("default_ter", "t_shrub")), rng)
			if kind == "river":
				var wob := int(noise.get_noise_2d(x * 0.3, 7) * 10.0)
				var dy: int = abs(y - (river_y + wob))
				if dy <= 4:
					map.set_furn(c, "")
					map.set_ter(c, "t_water_dp" if dy <= 2 else "t_water_sh")
				elif dy <= 6:
					map.set_furn(c, "")
					map.set_ter(c, "t_sand" if Content.tidx("t_sand") >= 0 and rng.randf() < 0.6 else "t_dirt")
	# a ford across the river so both banks can be reached
	if kind == "river":
		for y in map.h:
			for dx in range(-1, 2):
				var c := Vector2i(map.w / 2 + dx, y)
				if map.ter_id(c) == "t_water_dp":
					map.set_ter(c, "t_water_sh")
	# a road along the south edge (every raid map has one: vehicles)
	var road_r: Rect2i = load("res://scripts/world/expedition_map.gd").road(map, rng)
	# keep the arrival road open
	for y in range(map.h - 6, map.h):
		for dx in range(-1, 2):
			var c := Vector2i(map.w / 2 + dx, y)
			if map.move_cost(c) <= 0 or map.has_furn(c):
				map.set_furn(c, "")
				map.set_ter(c, "t_dirt")
	map.end_batch()
	# items: the CBN forest item group, plus what the kind is good for
	var k := kind_cfg(kind)
	var omts: int = int(map.w / OMT) * int(map.h / OMT)
	var group := str(k.get("item_group", "forest"))
	for i in int(omts * float(k.get("group_rolls_per_omt", 2))):
		if rng.randf() < 0.6:
			var c := _free_cell(map, rng)
			for it in ItemGroups.roll(group, rng):
				map.add_item(c, it)
	for e in k.get("extra_items", []):
		if not Content.items.has(str(e[0])):
			continue
		for i in int(e[1]):
			map.add_item(_free_cell(map, rng), ItemGroups.make(str(e[0]), 1))
	return {"spawns": [], "entry": map.nearest_passable(Vector2i(map.w / 2, map.h - 3)), "road": road_r,
		"rect": Rect2i(Vector2i(MARGIN, MARGIN), Vector2i(map.w - MARGIN * 2, map.h - MARGIN * 2))}


static func _free_cell(map, rng: RandomNumberGenerator) -> Vector2i:
	for i in 30:
		var c := Vector2i(rng.randi_range(MARGIN, map.w - MARGIN - 1), rng.randi_range(MARGIN, map.h - MARGIN - 1))
		if map.passable_s(c) and map.move_cost(c) > 0 and not map.ti(c).noitem:
			return c
	return map.nearest_passable(Vector2i(map.w / 2, map.h / 2))
