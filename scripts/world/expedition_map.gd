## Builds an expedition map: the location's CBN mapgen tiles (24x24 each,
## multi-tile mapgen placed once) in a border of wilderness.
extends RefCounted

const Mapgen = preload("res://scripts/world/mapgen.gd")
const Spawns = preload("res://scripts/game/spawns.gd")
const LabGen = preload("res://scripts/world/lab_gen.gd")
const Locations = preload("res://scripts/game/locations.gd")

const MARGIN := 14
const OMT := 24


## Chooses the mapgen for each tile and where it goes (in overmap tiles), on
## every floor. Returns {"placements": [[mapgen, origin_omt, z]], "size": one
## floor's size in tiles, "zmin", "zmax"}.
## CBN's ITEM_SPAWNRATE for a raid, by distance (exploration.item_spawn_rate:
## [km, rate] points, straight lines between): about CBN's own (1.0) at
## ~10 km, much less close to home (picked over), much more far out.
static func item_rate(km: float) -> float:
	var pts: Array = Content.balance().get("exploration", {}).get("item_spawn_rate", [[0, 0.3], [10, 1.0], [30, 1.8], [60, 2.5]])
	if km <= float(pts[0][0]):
		return float(pts[0][1])
	for i in range(1, pts.size()):
		if km <= float(pts[i][0]):
			var a: Array = pts[i - 1]
			var b: Array = pts[i]
			return lerp(float(a[1]), float(b[1]), (km - float(a[0])) / max(0.001, float(b[0]) - float(a[0])))
	return float(pts[pts.size() - 1][1])


static func plan(loc: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	var placements: Array = []
	var placed := {}
	var mn := Vector2i(9999, 9999)
	var mx := Vector2i(-9999, -9999)
	var zlo := 0
	var zhi := 0
	var tiles: Array = loc.get("tiles", [])
	var lab := {}
	if not loc.get("labs", []).is_empty():
		# CBN's classic labs: laid out now (lab_gen.gd)
		tiles = tiles.duplicate()
		var taken := _omap(loc, tiles)
		lab = {"stairs": [], "finales": [], "tiles": []}
		for lb in loc.labs:
			var L := LabGen.layout(rng, lb.roots, int(lb.z), str(lb.get("kind", "lab")), bool(lb.get("up", true)), taken)
			tiles.append_array(L.tiles)
			lab.stairs.append_array(L.stairs)
			lab.finales.append_array(L.finales)
			lab.tiles.append_array(L.tiles)
			for t in L.tiles:
				taken[Vector3i(t[0].x, t[0].y, t[2])] = t[1]
	var names := {}
	for t in tiles:
		names[Vector3i(t[0].x, t[0].y, int(t[2]) if t.size() > 2 else 0)] = str(t[1])
	for t in tiles:
		var base: String = t[1]
		var z: int = int(t[2]) if t.size() > 2 else 0
		var mgs: Array = Content.mapgen_for(base)
		if mgs.is_empty():
			if z == 0:
				Content.warn("location %s: no mapgen for %s, its 24×24 is left as wilderness" % [str(loc.get("name", "?")), base])
			continue
		var mg := Mapgen.pick_weighted(mgs, rng)
		var om = mg.get("om_terrain", base)
		var off := Vector2i.ZERO
		var block := Vector2i.ONE
		if typeof(om) == TYPE_ARRAY and om.size() > 0 and typeof(om[0]) == TYPE_ARRAY:
			block = Vector2i(om[0].size(), om.size())
			for r in om.size():
				var c: int = om[r].find(base)
				if c >= 0:
					off = Vector2i(c, r)
					break
		var origin: Vector2i = t[0] - off
		var key := "%d|%s|%d" % [mg.hash(), str(origin), z]
		if placed.has(key):
			continue
		placed[key] = true
		# a block of several tiles: only those that are this place's, here.
		# (CBN's prison is one 3x6 mapgen for its ground floor and basement
		# both: it was built whole on each floor, cells and basement rooms
		# side by side, and over the prison's hidden-lab basement.)
		var mask = null
		if block != Vector2i.ONE:
			mask = {}
			for r in om.size():
				for cc in om[r].size():
					var at: Vector2i = origin + Vector2i(cc, r)
					var have: String = names.get(Vector3i(at.x, at.y, z), "")
					if have != "" and (have == str(om[r][cc]) or have == Locations.base_oter(str(om[r][cc]))):
						mask[Vector2i(cc, r)] = true
			if mask.size() == block.x * block.y:
				mask = null
		placements.append([mg, origin, z, mask])
		zlo = min(zlo, z)
		zhi = max(zhi, z)
		if mask == null:
			mn = Vector2i(min(mn.x, origin.x), min(mn.y, origin.y))
			mx = Vector2i(max(mx.x, origin.x + block.x - 1), max(mx.y, origin.y + block.y - 1))
		else:
			for mc in mask:
				mn = Vector2i(min(mn.x, origin.x + mc.x), min(mn.y, origin.y + mc.y))
				mx = Vector2i(max(mx.x, origin.x + mc.x), max(mx.y, origin.y + mc.y))
	if placements.is_empty():
		return {"placements": [], "size": Vector2i(OMT + MARGIN * 2, OMT + MARGIN * 2), "min": Vector2i.ZERO, "zmin": 0, "zmax": 0}
	# each overmap tile, for its own static spawns
	var omts: Array = []
	for t in tiles:
		var tz: int = int(t[2]) if t.size() > 2 else 0
		if not Content.mapgen_for(t[1]).is_empty():
			omts.append([t[0] - mn, t[3] if t.size() > 3 else t[1], tz])   # (a lab tile: CBN's own name, for its spawns)
	return {"placements": placements, "size": (mx - mn + Vector2i.ONE) * OMT + Vector2i(MARGIN * 2, MARGIN * 2), "min": mn,
		"loc_name": str(loc.get("name", "")), "shaft": bool(loc.get("shaft", false)), "zmin": zlo, "zmax": zhi, "omts": omts, "mon_density": Spawns.density(loc), "item_rate": item_rate(float(loc.get("distance_km", 10.0))),
		"omap": _omap(loc, tiles), "lab": lab}


## The place's overmap terrain by tile, {Vector3i(x, y, z): name}: every
## tile the CBN special or city building lists (those without mapgen of
## their own too: a microlab's rock border), then the ones being built.
## For mapgen that looks at the tiles round it (CBN nested "neighbors").
static func _omap(loc: Dictionary, tiles: Array) -> Dictionary:
	var out := {}
	var key := str(loc.get("key", ""))
	var src = null
	if str(loc.get("kind", "")) == "special":
		src = Content.overmap_specials.get(key, {}).get("overmaps", null)
	elif Content.city_buildings.has(key):
		src = Content.city_buildings[key].get("overmaps", null)
	if typeof(src) == TYPE_ARRAY:
		for e in src:
			if typeof(e) != TYPE_DICTIONARY or str(e.get("overmap", "")) == "":
				continue
			var pt: Array = e.get("point", [0, 0, 0])
			out[Vector3i(int(pt[0]), int(pt[1]), int(pt[2]) if pt.size() > 2 else 0)] = Locations.base_oter(str(e.overmap))
	for t in tiles:
		out[Vector3i(t[0].x, t[0].y, int(t[2]) if t.size() > 2 else 0)] = str(t[1])
	return out


## Returns {"spawns": [[cell, who, n]], "entry": cell, "rect": Rect2i}.
## The map must be set up with the plan's size and floors.
static func build(map, p: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	var noise := FastNoiseLite.new()
	noise.seed = rng.randi()
	noise.frequency = 0.05
	map.begin_batch()
	var _t0 := Time.get_ticks_msec()
	var _tt := {}
	var W: int = map.lw
	var H: int = map.lh
	var inner := Rect2i(Vector2i(MARGIN - 3, MARGIN - 3), Vector2i(W - (MARGIN - 3) * 2, H - (MARGIN - 3) * 2))
	for y in H:
		for x in W:
			var c := Vector2i(x, y)
			var id := Content.resolve_region_id("t_region_groundcover", rng)
			if not inner.has_point(c) and abs(x - W / 2) > 2:
				var n := noise.get_noise_2d(x, y)
				if n > 0.1 and rng.randf() < 0.45:
					id = Content.resolve_region_id("t_region_tree", rng)
				elif rng.randf() < 0.06:
					id = Content.resolve_region_id("t_region_shrub", rng)
			map.set_ter(c, id)
	_tt["ground"] = Time.get_ticks_msec() - _t0
	_t0 = Time.get_ticks_msec()
	var road_r := road(map, rng)
	var ctx := {"spawns": [], "mon_density": float(p.get("mon_density", 0.12)), "item_rate": float(p.get("item_rate", 1.0))}
	map.trace_on = Settings.debug_mode or map.trace_on
	# lowest floor first, so each floor's roofs and holes sit over what's below
	var pls: Array = p.placements.duplicate()
	pls.sort_custom(func(a, b): return int(a[2] if a.size() > 2 else 0) < int(b[2] if b.size() > 2 else 0))
	for pl in pls:
		var z: int = int(pl[2]) if pl.size() > 2 else 0
		if z < map.zmin or z > map.zmax:
			continue   # a map set up without that floor
		var o: Vector2i = map.origin(z) if map.has_levels() else Vector2i.ZERO
		ctx["clip"] = map.level_rect(z) if map.has_levels() else Rect2i(0, 0, map.w, map.h)
		if p.has("omap"):
			ctx["omap"] = p.omap
			ctx["om_o"] = o + Vector2i(MARGIN, MARGIN) - p.min * OMT
			ctx["om_z"] = z
		Mapgen.set_mask(ctx, pl, o + Vector2i(MARGIN, MARGIN) + (pl[1] - p.min) * OMT)
		Mapgen.apply(map, pl[0], o + Vector2i(MARGIN, MARGIN) + (pl[1] - p.min) * OMT, rng, 0, ctx)
	ctx.erase("clip")
	ctx.erase("mask")
	LabGen.finish(map, p, rng, MARGIN)
	_tt["mapgen"] = Time.get_ticks_msec() - _t0
	_t0 = Time.get_ticks_msec()
	ctx["loc"] = p.get("loc_name", "")
	_fill_open_air(map, ctx)
	_tt["open air"] = Time.get_ticks_msec() - _t0
	_t0 = Time.get_ticks_msec()
	Mapgen.add_roofs(map)
	_tt["roofs"] = Time.get_ticks_msec() - _t0
	if p.get("shaft", false) and map.has_levels():
		_dig_shaft(map, p)
	_t0 = Time.get_ticks_msec()
	map.end_batch()
	_tt["end_batch"] = Time.get_ticks_msec() - _t0
	if OS.get_cmdline_user_args().has("--buildtimes"):
		print("[expmap build] ", _tt, " placements ", pls.size())
	# overmap tiles as rectangles on their floor
	var omts: Array = []
	for om in p.get("omts", []):
		var z: int = om[2]
		if z < map.zmin or z > map.zmax:
			continue
		var o: Vector2i = map.origin(z) if map.has_levels() else Vector2i.ZERO
		omts.append([Rect2i(o + Vector2i(MARGIN, MARGIN) + om[0] * OMT, Vector2i(OMT, OMT)), om[1], z])
	return {"spawns": ctx.spawns, "omts": omts, "entry": map.nearest_passable(Vector2i(W / 2, H - 3)), "road": road_r, "vehicles": ctx.get("vehicles", []),
		"rect": Rect2i(Vector2i(MARGIN, MARGIN), Vector2i(W - MARGIN * 2, H - MARGIN * 2))}


## A place with nothing on the surface (a microlab off the subway, the lab
## under a lake): a manhole on a concrete pad over its way in, and ladders
## down to it through the floors and rock between.
static func _dig_shaft(map, p: Dictionary) -> void:
	var best_om = null
	var best_score := -9999
	for om in p.get("omts", []):
		var z: int = om[2]
		if z >= 0 or z < map.zmin:
			continue
		var nm: String = String(om[1])
		var score: int = z * 10
		if nm.contains("roof"):
			score -= 1000
		elif nm.contains("sub_station") or nm.contains("entrance") or nm.contains("sub_entry"):
			score += 500
		if score > best_score:
			best_score = score
			best_om = om
	if best_om == null:
		return
	var tz: int = best_om[2]
	var local0: Vector2i = Vector2i(MARGIN, MARGIN) + best_om[0] * OMT
	var o: Vector2i = map.origin(tz)
	# the walkable spot nearest the tile's middle
	var spot := Vector2i(-1, -1)
	var bd := 1 << 30
	for y in OMT:
		for x in OMT:
			var lc: Vector2i = local0 + Vector2i(x, y)
			var c: Vector2i = o + lc
			if not map.in_bounds(c) or map.move_cost_raw(c) <= 0 or map.ti(c).flags.has("GOES_UP") or map.ti(c).flags.has("GOES_DOWN"):
				continue
			var d: int = (x - OMT / 2) * (x - OMT / 2) + (y - OMT / 2) * (y - OMT / 2)
			if d < bd:
				bd = d
				spot = lc
	if spot.x < 0:
		return
	for z in range(tz, 1):
		if z > map.zmax:
			break
		var c: Vector2i = map.origin(z) + spot
		var id := "t_ladder_up" if z == tz else ("t_manhole" if z == 0 else "t_ladder_up_down")
		map.set_ter(c, id)
		map.set_furn(c, "")
	# a concrete pad round the manhole, so it can be found
	var o0: Vector2i = map.origin(0)
	for dy in range(-2, 3):
		for dx in range(-2, 3):
			var c: Vector2i = o0 + spot + Vector2i(dx, dy)
			if (dx != 0 or dy != 0) and map.in_bounds(c):
				map.set_ter(c, "t_concrete")
				map.set_furn(c, "")


## Open air with nothing to fall to (the lowest floor, or solid rock or a
## wall below): upper-floor data or holes meant to show the floor below. It
## gets the commonest walkable terrain around it. Logged in the Debug tab.
static func _fill_open_air(map, ctx: Dictionary) -> void:
	var air := [Content.tidx("t_open_air"), Content.tidx("t_open_air_rooved")]
	var a0: int = air[0]
	var a1: int = air[1]
	var n := 0
	var ter: PackedInt32Array = map.ter
	# (jumping from one open-air tile to the next: most of a big map isn't)
	var found: PackedInt32Array = PackedInt32Array()
	for av in [a0, a1]:
		var j: int = ter.find(av)
		while j >= 0:
			found.append(j)
			j = ter.find(av, j + 1)
	found.sort()
	for i in found:
		var c: Vector2i = map.cell_of_idx(i)
		if map.has_levels():
			var b: Vector2i = map.shifted(c, -1)
			if b.x >= 0 and (map.ter[map.idx(b)] in air or map.move_cost(b) > 0 or map.ti(b).flags.has("GOES_UP")):
				continue   # a real drop to the floor below
			if map.level_of(c) > 0 and b.x >= 0:
				continue   # over a wall or a roof edge: leave the drop (nothing to stand on is lost)
		var counts := {}
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(-1, -1), Vector2i(1, -1), Vector2i(-1, 1)]:
			var nc: Vector2i = c + d
			if map.in_bounds(nc) and not map.ter[map.idx(nc)] in air and map.ti(nc).move_cost > 0:
				counts[map.ter[map.idx(nc)]] = int(counts.get(map.ter[map.idx(nc)], 0)) + 1
		var best := Content.tidx("t_floor") if map.ter[i] == air[1] else Content.tidx("t_dirt")
		var bn := 0
		for k in counts:
			if counts[k] > bn:
				bn = counts[k]
				best = k
		map.ter[i] = best
		if map.trace_on:
			map.trace[i] = Lang.t("open air with nothing below → %s") % Content.ter_list[best]
		n += 1
	if n > 0:
		Content.warn("raid map %s: %d open-air tiles with nothing below filled in" % [str(ctx.get("loc", "")), n])


## A road along the south edge (where parties arrive, in the wilderness
## margin): every raid map has one, so vehicles can drive in and out. Two
## lanes of pavement with a centre line and sidewalks, and a driveway
## towards the middle. Returns the lanes' rectangle.
static func road(map, rng: RandomNumberGenerator) -> Rect2i:
	var _side := 2
	var length: int = map.lw
	var off := 1   # distance from the edge
	var ids := {"pave": "t_pavement", "line": "t_pavement_y", "walk": "t_sidewalk"}
	for k in ids:
		if Content.tidx(ids[k]) < 0:
			ids[k] = "t_pavement" if Content.tidx("t_pavement") >= 0 else "t_dirt"
	# lanes: walk, pave, pave, line, pave, pave, walk (from the outside in)
	var profile := ["walk", "pave", "pave", "line", "pave", "pave", "walk"]
	for i in profile.size():
		var d: int = off + i
		for t in length:
			var c := Vector2i(t, map.lh - 1 - d)
			if not map.in_bounds(c):
				continue
			var id: String = ids[profile[i]]
			if profile[i] == "line" and t % 4 >= 2:
				id = ids.pave   # dashed
			map.set_ter(c, id)
			map.set_furn(c, "")
	# the outermost strip too: nothing to snag on at the edge
	for t in length:
		var c := Vector2i(t, map.lh - 1)
		map.set_ter(c, ids.walk)
		map.set_furn(c, "")
	# a driveway from the road to the building
	var mid: int = length / 2 + rng.randi_range(-4, 4)
	var inner: int = off + profile.size()
	for d in range(inner, MARGIN):
		for w in 3:
			var c := Vector2i(mid + w - 1, map.lh - 1 - d)
			if map.in_bounds(c):
				map.set_ter(c, ids.walk if Content.tidx("t_dirt") < 0 else "t_dirt")
				map.set_furn(c, "")
	return Rect2i(Vector2i(0, map.lh - 1 - off - 5), Vector2i(length, 5))
