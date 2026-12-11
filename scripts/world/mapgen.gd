## Applies CBN JSON mapgen (rows + palettes) and generates the wilderness
## around the outpost from CBN's regional settings.
extends RefCounted

const ItemGroups = preload("res://scripts/core/itemgroups.gd")
const Spawns = preload("res://scripts/game/spawns.gd")


static func _pick_value(v, rng: RandomNumberGenerator, ctx: Dictionary = {}) -> String:
	match typeof(v):
		TYPE_STRING:
			return v
		TYPE_ARRAY:
			if v.is_empty():
				return ""
			var table := {}
			for e in v:
				if typeof(e) == TYPE_STRING:
					table[e] = table.get(e, 0) + 1
				elif typeof(e) == TYPE_ARRAY and e.size() >= 1:
					var key: String = _pick_value(e[0], rng, ctx) if typeof(e[0]) == TYPE_DICTIONARY else str(e[0])
					if key != "":
						table[key] = table.get(key, 0) + (int(e[1]) if e.size() > 1 else 1)
				elif typeof(e) == TYPE_DICTIONARY:
					var sub := _pick_value(e, rng, ctx)
					if sub != "":
						table[sub] = table.get(sub, 0) + 1
			if table.is_empty():
				return ""
			return Content.weighted_pick(table, rng)
		TYPE_DICTIONARY:
			# BN paintable terrain/furniture: {"ter": id, "palette": colours} (colour is just a tint)
			for k in ["ter", "furn"]:
				if v.has(k) and typeof(v[k]) == TYPE_STRING:
					return str(v[k])
			if v.has("param"):
				var params: Dictionary = ctx.get("params", {})
				var pv = params.get(v.param, null)
				if typeof(pv) == TYPE_STRING and str(pv).begins_with("{"):
					pv = JSON.parse_string(pv)   # a parameter that is itself a choice
				if typeof(pv) == TYPE_DICTIONARY or typeof(pv) == TYPE_ARRAY:
					pv = _pick_value(pv, rng, {})
				if typeof(pv) == TYPE_STRING and pv != "":
					return pv
				return _pick_value(v.get("fallback", ""), rng, ctx)
			if v.has("switch"):
				var key := _pick_value(v["switch"], rng, ctx)
				var cases: Dictionary = v.get("cases", {})
				if cases.has(key):
					return _pick_value(cases[key], rng, ctx)
				var fb := str(v["switch"].get("fallback", ""))
				return _pick_value(cases[fb], rng, ctx) if cases.has(fb) else fb
			if v.has("distribution"):
				return _pick_value(v.distribution, rng, ctx)
			if v.has("fallback"):
				return str(v.fallback)
			if v.has("default"):
				return _pick_value(v.default, rng, ctx)
	return ""


## A mapgen problem worth knowing about: once per mapgen and kind in the
## Debug tab, with the map position of the first tile it hit.
static func _note(ctx: Dictionary, mg_name: String, what: String, c: Vector2i, map) -> void:
	if map.trace_on:
		map.trace[map.idx(c)] = "%s: %s" % [mg_name, what]
	var key := mg_name + "|" + what
	if not ctx.has("_noted"):
		ctx["_noted"] = {}
	if ctx._noted.has(key):
		return
	ctx._noted[key] = true
	Content.warn("mapgen %s: %s (first at %d,%d)" % [mg_name, what, c.x, c.y])


static func _known_symbol(pal: Dictionary, ch: String) -> bool:
	for k in pal:
		if typeof(pal[k]) == TYPE_DICTIONARY and pal[k].has(ch):
			return true
	return false


static func _merge_palette(dst: Dictionary, pal: Dictionary, depth: int = 0, rng: RandomNumberGenerator = null, ctx: Dictionary = {}) -> void:
	if depth > 6:
		return
	for k in pal.get("parameters", {}):
		var pd = pal.parameters[k]
		if not ctx.has("params"):
			ctx["params"] = {}
		if not ctx.params.has(k) and rng != null:
			ctx.params[k] = _pick_value(pd.get("default", ""), rng, ctx)
	for sub in pal.get("palettes", []):
		var pid := str(sub) if typeof(sub) == TYPE_STRING else ""
		if typeof(sub) == TYPE_DICTIONARY and rng != null:
			pid = _pick_value(sub, rng, ctx)
		if Content.palettes.has(pid):
			_merge_palette(dst, Content.palettes[pid], depth + 1, rng, ctx)
	for key in PALETTE_KEYS:
		if pal.has(key) and typeof(pal[key]) == TYPE_DICTIONARY:
			if not dst.has(key):
				dst[key] = {}
			for sym in pal[key]:
				dst[key][sym] = pal[key][sym]
	# CBN "mapping": the same, by symbol ({"c": {"furniture": .., "items": [..]}}).
	# (The classic labs' rooms and finales keep their loot this way, and some
	# shops, the motel, the power plant...: it used to be skipped.)
	var mp = pal.get("mapping", null)
	if typeof(mp) == TYPE_DICTIONARY:
		for sym in mp:
			var m = mp[sym]
			if typeof(m) != TYPE_DICTIONARY:
				continue
			for key in m:
				if key in PALETTE_KEYS:
					if not dst.has(key):
						dst[key] = {}
					dst[key][sym] = m[key]

const PALETTE_KEYS := ["terrain", "furniture", "items", "item", "monsters", "monster", "nested", "sealed_item", "toilets", "vendingmachines", "gaspumps", "signs", "computers", "vehicles"]


static func _range_val(v, rng: RandomNumberGenerator) -> int:
	if typeof(v) == TYPE_ARRAY:
		if v.is_empty():
			return 0
		return rng.randi_range(int(v[0]), int(v[v.size() - 1]))
	return int(v)


## Picks one mapgen among several for the same id, by "weight".
static func pick_weighted(mgs: Array, rng: RandomNumberGenerator) -> Dictionary:
	if mgs.is_empty():
		return {}
	var total := 0.0
	for m in mgs:
		total += float(m.get("weight", 1000))
	var r := rng.randf() * total
	for m in mgs:
		r -= float(m.get("weight", 1000))
		if r <= 0.0:
			return m
	return mgs[0]


static func _place_chunk(map, chunks, at: Vector2i, rng: RandomNumberGenerator, depth: int, ctx: Dictionary) -> void:
	var id := ""
	if typeof(chunks) == TYPE_DICTIONARY:
		chunks = chunks.get("chunks", chunks.get("else_chunks", []))
	id = _pick_value(chunks, rng, ctx)
	if id == "" or id == "null":
		return
	var mg := pick_weighted(Content.mapgen_for(id), rng)
	if mg.is_empty():
		Content.warn("nested mapgen missing: " + id)
		return
	apply(map, mg, at, rng, depth + 1, ctx)


const NEIGHBOR_DIRS := {"north": Vector3i(0, -1, 0), "east": Vector3i(1, 0, 0), "south": Vector3i(0, 1, 0), "west": Vector3i(-1, 0, 0),
	"north_east": Vector3i(1, -1, 0), "south_east": Vector3i(1, 1, 0), "south_west": Vector3i(-1, 1, 0), "north_west": Vector3i(-1, -1, 0),
	"above": Vector3i(0, 0, 1), "below": Vector3i(0, 0, -1)}


## A nested chunk's "neighbors" test (CBN: each listed direction's overmap
## terrain contains one of the names). ctx.omap: {Vector3i: overmap terrain}
## of the place, ctx.om_o: where its overmap tile (0, 0) starts on this floor,
## ctx.om_z: the floor. Beyond the place: open air above ground, a field on
## it, rock below.
static func _neighbors_ok(nb, at: Vector2i, ctx: Dictionary) -> bool:
	if typeof(nb) != TYPE_DICTIONARY:
		return true
	var rel: Vector2i = at - (ctx.get("om_o", Vector2i.ZERO) as Vector2i)
	var omt := Vector3i(floori(rel.x / 24.0), floori(rel.y / 24.0), int(ctx.get("om_z", 0)))
	var omap: Dictionary = ctx.omap
	for dir in nb:
		var d = NEIGHBOR_DIRS.get(str(dir))
		if d == null:
			continue
		var k: Vector3i = omt + d
		var have := str(omap.get(k, "open_air" if k.z > 0 else ("field" if k.z == 0 else "empty_rock")))
		var ok := false
		var wants = nb[dir]
		for w in (wants if typeof(wants) == TYPE_ARRAY else [wants]):
			if have.contains(str(w)):
				ok = true
				break
		if not ok:
			return false
	return true


## Applies a CBN JSON mapgen object with its top-left at `origin`.
## ctx collects monster spawn requests ("spawns": [[cell, monster or group, count]]).
## Inside the map, and inside the floor being generated.
static func _ok(map, c: Vector2i, ctx: Dictionary) -> bool:
	return map.in_bounds(c) and _in_ctx(c, ctx)


## Inside the floor being generated, and the overmap tiles of a block that
## are being built (ctx.mask: {tile in the block: true}, from ctx.mask_o).
static func _in_ctx(c: Vector2i, ctx: Dictionary) -> bool:
	if ctx.has("clip") and not (ctx.clip as Rect2i).has_point(c):
		return false
	if ctx.has("mask"):
		var r: Vector2i = c - (ctx.mask_o as Vector2i)
		return (ctx.mask as Dictionary).has(Vector2i(floori(r.x / 24.0), floori(r.y / 24.0)))
	return true


## A plan placement's mask (its 4th entry), for the placement at `at`.
static func set_mask(ctx: Dictionary, pl: Array, at: Vector2i) -> void:
	if pl.size() > 3 and pl[3] != null:
		ctx["mask"] = pl[3]
		ctx["mask_o"] = at
	else:
		ctx.erase("mask")


static func apply(map, mg: Dictionary, origin: Vector2i, rng: RandomNumberGenerator, depth: int = 0, ctx: Dictionary = {}) -> void:
	if depth > 5:
		return
	var obj: Dictionary = mg.get("object", {})
	var mg_name := str(mg.get("nested_mapgen_id", mg.get("update_mapgen_id", mg.get("om_terrain", "?"))))
	if mg_name.length() > 60:
		mg_name = mg_name.substr(0, 57) + "…"
	var pal := {}
	_merge_palette(pal, obj, 0, rng, ctx)  # obj "palettes" first, then its own symbols override
	var terr: Dictionary = pal.get("terrain", {})
	var furn: Dictionary = pal.get("furniture", {})
	var fill := str(obj.get("fill_ter", ""))
	if fill != "" and obj.has("fill_ter") and typeof(obj.fill_ter) != TYPE_STRING:
		fill = _pick_value(obj.fill_ter, rng, ctx)
	var rows: Array = obj.get("rows", [])
	var size := Vector2i(24, 24)
	if obj.has("mapgensize"):
		size = Vector2i(int(obj.mapgensize[0]), int(obj.mapgensize[1]))
	if rows.is_empty() and fill != "":
		for y in size.y:
			for x in size.x:
				var c := origin + Vector2i(x, y)
				if _ok(map, c, ctx):
					map.set_ter(c, Content.resolve_region_id(fill, rng))
	var simple := {"toilets": "f_toilet", "vendingmachines": "f_vending_c", "signs": "f_sign", "gaspumps": "t_gas_pump", "computers": "t_console"}
	for y in rows.size():
		var row: String = rows[y]
		for x in row.length():
			var ch := row[x]
			var c := origin + Vector2i(x, y)
			if not _ok(map, c, ctx):
				continue
			var tid := ""
			if terr.has(ch):
				tid = _pick_value(terr[ch], rng, ctx)
				if tid == "":
					_note(ctx, mg_name, Lang.t("symbol '%s' terrain resolved to nothing (%s)") % [ch, str(terr[ch]).substr(0, 60)], c, map)
			elif fill != "":
				tid = fill
			elif depth == 0 and ch != " " and not furn.has(ch) and not _known_symbol(pal, ch):
				_note(ctx, mg_name, Lang.t("symbol '%s' is not in any palette") % ch, c, map)
			# t_null / f_null: leave what's there (nested chunks over a building)
			if tid != "" and tid != "t_null":
				var rid := Content.resolve_region_id(tid, rng)
				if Content.tidx(rid) < 0:
					_note(ctx, mg_name, Lang.t("terrain %s (symbol '%s') does not exist") % [rid, ch], c, map)
				else:
					map.set_ter(c, rid)
					if map.trace_on:
						map.trace[map.idx(c)] = "%s '%s' → %s" % [mg_name, ch, rid]
			if furn.has(ch):
				var fid := _pick_value(furn[ch], rng, ctx)
				if fid != "f_null":
					map.set_furn(c, Content.resolve_region_id(fid, rng))
			for k in simple:
				if pal.has(k) and pal[k].has(ch):
					if simple[k].begins_with("t_"):
						map.set_ter(c, simple[k])
					else:
						map.set_furn(c, simple[k])
					# a sign's words (CBN "signage"), a console's
					# message (Outpost 6's "message"): read with interact
					var sd = pal[k][ch]
					if typeof(sd) == TYPE_DICTIONARY:
						var words := str(sd.get("signage", sd.get("message", "")))
						if words != "":
							map.notes[map.idx(c)] = words
					if k == "gaspumps":
						# CBN place_gas_pump: 10-50 L of gasoline (or diesel)
						var gp = pal[k][ch]
						var fuel := "gasoline" if rng.randf() < 0.75 else "diesel"
						var amt: float = rng.randf_range(10000.0, 50000.0)
						if typeof(gp) == TYPE_DICTIONARY:
							fuel = str(gp.get("fuel", fuel))
							var am = gp.get("amount", null)
							if typeof(am) == TYPE_ARRAY and am.size() >= 2:
								amt = rng.randf_range(float(am[0]), min(float(am[1]), 80000.0))
							elif am != null:
								amt = float(am)
						if Content.items.has(fuel):
							map.pump_fuel[map.idx(c)] = {"fuel": fuel, "ml": amt}
					if k == "toilets" and Content.items.has("water"):
						# Cataclysm toilets still hold some (untreated) water
						map.add_item(c, {"id": "water", "n": rng.randi_range(4, 24)})
			if pal.has("sealed_item") and pal.sealed_item.has(ch):
				var si = pal.sealed_item[ch]
				if typeof(si) == TYPE_DICTIONARY and si.has("furniture"):
					map.set_furn(c, str(si.furniture))
			# palette item groups per symbol
			# (CBN: an item group's chance defaults to 1%; a single item's to 100%)
			if pal.has("items") and pal.items.has(ch):
				for e in Content.as_array(pal.items[ch]):
					if typeof(e) != TYPE_DICTIONARY:
						continue
					var reps := _range_val(e.get("repeat", 1), rng)
					for r in reps:
						for k in _spawn_count(_range_val(e.get("chance", 1), rng), ctx, rng):
							map.add_items(c, ItemGroups.roll(e.get("item", ""), rng))
			if pal.has("item") and pal.item.has(ch):
				for e in Content.as_array(pal.item[ch]):
					if typeof(e) == TYPE_DICTIONARY:
						for k in _spawn_count(_range_val(e.get("chance", 100), rng), ctx, rng):
							_place_item(map, c, e, rng, ctx)
			for mk in ["monsters", "monster"]:
				if pal.has(mk) and pal[mk].has(ch):
					for e in Content.as_array(pal[mk][ch]):
						if typeof(e) == TYPE_DICTIONARY:
							var dens := float(e.get("density", 0.0))
							var chance := int(_range_val(e.get("chance", 1), rng))
							if (dens > 0.0 and rng.randf() < dens * 10.0) or (dens <= 0.0 and rng.randi_range(1, max(1, chance)) == 1):
								_spawn_req(ctx, c, str(e.get("monster", e.get("group", ""))), 1)
			if pal.has("nested") and pal.nested.has(ch) and depth < 4:
				_place_chunk(map, pal.nested[ch], c, rng, depth, ctx)
			if pal.has("vehicles") and pal.vehicles.has(ch):
				for e in Content.as_array(pal.vehicles[ch]):
					if typeof(e) == TYPE_DICTIONARY:
						_vehicle_req(ctx, c, e, rng)
	for e in obj.get("place_item", []):
		for k in _spawn_count(_range_val(e.get("chance", 100), rng), ctx, rng):
			var c := origin + Vector2i(_range_val(e.get("x", 0), rng), _range_val(e.get("y", 0), rng))
			if _ok(map, c, ctx):
				_place_item(map, c, e, rng, ctx)
	for key in ["place_items", "place_loot"]:
		for e in obj.get(key, []):
			var reps := _range_val(e.get("repeat", 1), rng)
			for r in reps:
				# CBN: place_items' chance defaults to 1%, place_loot's to 100%
				for k in _spawn_count(_range_val(e.get("chance", 100 if key == "place_loot" else 1), rng), ctx, rng):
					var c := origin + Vector2i(_range_val(e.get("x", 0), rng), _range_val(e.get("y", 0), rng))
					var ref = e.get("item", e.get("group", ""))
					if not _ok(map, c, ctx):
						continue
					if key == "place_loot" and e.has("item"):
						_place_item(map, c, e, rng, ctx)
					else:
						map.add_items(c, ItemGroups.roll(ref, rng))
	for e in obj.get("set", []):
		var reps := _range_val(e.get("repeat", 1), rng)
		for r in max(1, reps):
			if e.has("chance") and rng.randi_range(1, max(1, int(_range_val(e.chance, rng)))) != 1:
				continue
			var a := origin + Vector2i(_range_val(e.get("x", 0), rng), _range_val(e.get("y", 0), rng))
			var b := origin + Vector2i(_range_val(e.get("x2", e.get("x", 0)), rng), _range_val(e.get("y2", e.get("y", 0)), rng))
			var kind := "point"
			var what := ""
			for k in ["point", "line", "square"]:
				if e.has(k):
					kind = k
					what = str(e[k])
			var id := _pick_value(e.get("id", ""), rng, ctx)
			var cells: Array = []
			if kind == "point":
				cells = [a]
			elif kind == "square":
				for yy in range(min(a.y, b.y), max(a.y, b.y) + 1):
					for xx in range(min(a.x, b.x), max(a.x, b.x) + 1):
						cells.append(Vector2i(xx, yy))
			else:
				var n: int = max(abs(b.x - a.x), abs(b.y - a.y))
				for i in n + 1:
					cells.append(Vector2i(a) + Vector2i(roundi((b.x - a.x) * float(i) / max(1, n)), roundi((b.y - a.y) * float(i) / max(1, n))))
			for cc in cells:
				if not _ok(map, cc, ctx):
					continue
				if what == "terrain" and id != "t_null":
					map.set_ter(cc, Content.resolve_region_id(id, rng))
					if map.trace_on:
						map.trace[map.idx(cc)] = Lang.t("%s set → %s") % [mg_name, id]
				elif what == "furniture" and id != "f_null":
					map.set_furn(cc, id)
	for e in obj.get("place_terrain", []):
		var pt := _pick_value(e.get("ter", ""), rng, ctx)
		var ptc := origin + Vector2i(_range_val(e.get("x", 0), rng), _range_val(e.get("y", 0), rng))
		if pt != "t_null" and _ok(map, ptc, ctx):
			map.set_ter(ptc, pt)
	for e in obj.get("place_furniture", []):
		var pfc := origin + Vector2i(_range_val(e.get("x", 0), rng), _range_val(e.get("y", 0), rng))
		if _ok(map, pfc, ctx):
			map.set_furn(pfc, _pick_value(e.get("furn", ""), rng, ctx))
	# CBN's place_* forms of the palette's toilets, vending machines, gas
	# pumps and computers, and rubble (they used to be skipped)
	for e in obj.get("place_toilets", []):
		var c := origin + Vector2i(_range_val(e.get("x", 0), rng), _range_val(e.get("y", 0), rng))
		if _ok(map, c, ctx):
			map.set_furn(c, "f_toilet")
			if Content.items.has("water"):
				map.add_item(c, {"id": "water", "n": rng.randi_range(4, 24)})
	for e in obj.get("place_vendingmachines", []):
		var c := origin + Vector2i(_range_val(e.get("x", 0), rng), _range_val(e.get("y", 0), rng))
		if _ok(map, c, ctx):
			map.set_furn(c, "f_vending_c")
	for e in obj.get("place_computers", []):
		var c := origin + Vector2i(_range_val(e.get("x", 0), rng), _range_val(e.get("y", 0), rng))
		if _ok(map, c, ctx):
			map.set_ter(c, "t_console")
	for e in obj.get("place_gaspumps", []):
		var c := origin + Vector2i(_range_val(e.get("x", 0), rng), _range_val(e.get("y", 0), rng))
		if _ok(map, c, ctx):
			map.set_ter(c, "t_gas_pump")
			var fuel := str(e.get("fuel", "gasoline" if rng.randf() < 0.75 else "diesel"))
			if Content.items.has(fuel):
				map.pump_fuel[map.idx(c)] = {"fuel": fuel, "ml": rng.randf_range(10000.0, 50000.0)}
	for e in obj.get("place_signs", []):
		var c := origin + Vector2i(_range_val(e.get("x", 0), rng), _range_val(e.get("y", 0), rng))
		if _ok(map, c, ctx):
			map.set_furn(c, "f_sign")
			var words := str(e.get("signage", ""))
			if words != "":
				map.notes[map.idx(c)] = words
	for e in obj.get("place_rubble", []):
		# CBN: rubble over the area (on open floor unless "overwrite")
		var rt := str(e.get("rubble_type", "f_rubble"))
		var floor_t := str(e.get("floor_type", ""))
		for ry in range(_lo(e.get("y", 0)), _hi(e.get("y", 0)) + 1):
			for rx in range(_lo(e.get("x", 0)), _hi(e.get("x", 0)) + 1):
				var c := origin + Vector2i(rx, ry)
				if not _ok(map, c, ctx) or (not bool(e.get("overwrite", false)) and (map.has_furn(c) or map.move_cost_raw(c) <= 0)):
					continue
				if Content.fidx(rt) >= 0:
					map.set_furn(c, rt)
				if floor_t != "" and Content.tidx(floor_t) >= 0:
					map.set_ter(c, floor_t)
	for e in obj.get("place_nested", []):
		if depth < 4:
			var nat := origin + Vector2i(_range_val(e.get("x", 0), rng), _range_val(e.get("y", 0), rng))
			if typeof(e) == TYPE_DICTIONARY and e.has("neighbors") and ctx.has("omap"):
				# CBN: "chunks" if the overmap tiles round this one match,
				# else "else_chunks"
				var nch = e.get("chunks", []) if _neighbors_ok(e.neighbors, nat, ctx) else e.get("else_chunks", [])
				if typeof(nch) == TYPE_ARRAY and not nch.is_empty():
					_place_chunk(map, nch, nat, rng, depth, ctx)
			else:
				_place_chunk(map, e, nat, rng, depth, ctx)
	for e in obj.get("place_monsters", []):
		# CBN map::place_spawns: one_in(chance), then density x 10..50 worth of
		# monster group picks (x SPAWN_DENSITY), each at a random spot in the
		# x/y area. No density of its own: the place's monster density.
		var ch := int(_range_val(e.get("chance", 1), rng))
		var dens := float(e.get("density", -1.0))
		if dens < 0.0:
			dens = float(ctx.get("mon_density", Content.balance().get("exploration", {}).get("mapgen_density", 0.12)))
		var area := Rect2i(origin + Vector2i(_lo(e.get("x", 0)), _lo(e.get("y", 0))), Vector2i.ONE)
		area.end = origin + Vector2i(_hi(e.get("x", 0)), _hi(e.get("y", 0))) + Vector2i.ONE
		for r in _range_val(e.get("repeat", 1), rng):
			if rng.randi_range(1, max(1, ch)) != 1:
				continue
			var budget := Spawns.place_budget(dens, rng)
			if budget > 0 and _in_ctx(area.get_center(), ctx):
				if not ctx.has("spawns"):
					ctx["spawns"] = []
				ctx.spawns.append([area.get_center(), str(e.get("monster", "")), budget, area, true])
	for e in obj.get("place_monster", []):
		var ch := int(_range_val(e.get("chance", 100), rng))
		if rng.randi_range(1, 100) > ch:
			continue
		var c := origin + Vector2i(_range_val(e.get("x", 0), rng), _range_val(e.get("y", 0), rng))
		var who := str(e.get("monster", e.get("group", "")))
		_spawn_req(ctx, c, who, _range_val(e.get("pack_size", 1), rng) * max(1, _range_val(e.get("repeat", 1), rng)))
	for e in obj.get("place_vehicles", []):
		if typeof(e) == TYPE_DICTIONARY:
			_vehicle_req(ctx, origin + Vector2i(_range_val(e.get("x", 0), rng), _range_val(e.get("y", 0), rng)), e, rng)
	# (not: CBN's hostile traps (the game's traps are the colony's own, set
	# against monsters), its NPCs, fields and loose liquids)
	for key in ["place_npcs", "npcs", "place_traps", "traps", "place_fields", "fields", "liquids", "place_liquids"]:
		if obj.has(key):
			Content.warn("mapgen key not supported yet: " + key)


## A vehicle for the world to place after the map is built (CBN
## jmapgen_vehicle: chance in %, default 1; rotation in degrees, 0 east,
## clockwise; fuel % or -1 for CBN's 7-35%; status -1 knocked about, 0 as
## new, 1 wrecked).
static func _vehicle_req(ctx: Dictionary, c: Vector2i, e: Dictionary, rng: RandomNumberGenerator) -> void:
	if rng.randf() * 100.0 >= float(_range_val(e.get("chance", 1), rng)):
		return
	var rot = e.get("rotation", 0)
	var deg: int = int(rot[rng.randi() % rot.size()]) if typeof(rot) == TYPE_ARRAY and not rot.is_empty() else int(rot)
	if not _in_ctx(c, ctx):
		return
	if not ctx.has("vehicles"):
		ctx["vehicles"] = []
	ctx.vehicles.append([c, str(e.get("vehicle", "")), deg, int(_range_val(e.get("fuel", -1), rng)), int(_range_val(e.get("status", -1), rng))])


## CBN map::place_items: roll_remainder(chance x ITEM_SPAWNRATE / 100) spawns.
## Our ITEM_SPAWNRATE is the raid's (by distance: ctx.item_rate), 1 elsewhere.
static func _spawn_count(chance, ctx: Dictionary, rng: RandomNumberGenerator) -> int:
	var v: float = float(chance) * float(ctx.get("item_rate", 1.0)) / 100.0
	return int(v) + (1 if rng.randf() < v - floor(v) else 0)


static func _lo(v) -> int:
	return int(v[0]) if typeof(v) == TYPE_ARRAY and v.size() > 0 else int(v)


static func _hi(v) -> int:
	return int(v[v.size() - 1]) if typeof(v) == TYPE_ARRAY and v.size() > 0 else int(v)


static func _spawn_req(ctx: Dictionary, c: Vector2i, who: String, n: int) -> void:
	if who == "" or not _in_ctx(c, ctx):
		return
	if not ctx.has("spawns"):
		ctx["spawns"] = []
	ctx.spawns.append([c, who, n])


static func _place_item(map, c: Vector2i, e: Dictionary, rng: RandomNumberGenerator, ctx: Dictionary = {}) -> void:
	var iv = e.get("item", "")
	# (a parameter's switch, as for terrain: the lab's security rooms put
	# the science ID card on one side or the other; "null": none)
	var id := _pick_value(iv, rng, ctx) if typeof(iv) == TYPE_DICTIONARY else str(iv)
	if id == "" or id == "null":
		return
	if not Content.items.has(id):
		Content.warn("mapgen item missing: " + id)
		return
	var amount := _range_val(e.get("amount", 1), rng)
	var arr: Array = [ItemGroups.make(id, 1, _range_val(e.charges, rng))] if e.has("charges") else ItemGroups._merge(_n_items(id, amount))
	ItemGroups._finish(arr, rng, str(e.get("container-item", "")))
	map.add_items(c, arr)


static func _n_items(id: String, n: int) -> Array:
	var out: Array = []
	for i in n:
		out.append(ItemGroups.make(id, 1))
	return out


## Outpost ALT (Starting base, in the difficulty settings): Outpost 6 in
## ruins. Its own map, not a place on the overmap, so never raided.
const ALT_OUTPOST := "o6_outpost_alt"


## What the base will be (the difficulty's custom outpost and
## the woods round it): {"size": the map, "osize": the outpost's footprint,
## "mg": Outpost 6's mapgen, or "plan": a CBN location's (expedition_map's
## plan), "zmin", "zmax"}. Plain Outpost 6 at the usual size uses no
## randomness here, so a seed makes the same map as before.
static func base_plan(rng: RandomNumberGenerator) -> Dictionary:
	var bm: Dictionary = Content.scenario().get("base_map", {})
	var D = load("res://scripts/core/difficulty.gd")
	var custom: String = str(D.rule("outpost"))
	var out := {"zmin": base_levels().x, "zmax": base_levels().y}
	var osize := Vector2i.ZERO
	var mg_id := str(bm.get("outpost_mapgen", "o6_outpost"))
	if custom == ALT_OUTPOST and Content.mapgen.has(ALT_OUTPOST):
		mg_id = custom   # (Outpost ALT: Outpost 6 in ruins, a map of its own)
		custom = ""
	if custom != "":
		var EM = load("res://scripts/world/expedition_map.gd")
		var loc: Dictionary = D.outpost_loc(custom)
		var p: Dictionary = EM.plan(loc, rng)
		if not p.placements.is_empty():
			out["plan"] = p
			out["name"] = str(loc.get("name", custom))
			osize = p.size - Vector2i(EM.MARGIN * 2, EM.MARGIN * 2)
			out.zmin = mini(out.zmin, int(p.zmin))
			out.zmax = maxi(out.zmax, int(p.zmax))
		else:
			Content.warn("custom outpost %s: no mapgen, using Outpost 6" % custom)
	if not out.has("plan"):
		var mg: Dictionary = (Content.mapgen.get(mg_id, [{}]) as Array)[0]
		var rows: Array = mg.get("object", {}).get("rows", [])
		out["mg"] = mg
		osize = Vector2i(rows[0].length() if rows.size() > 0 else 0, rows.size())
	out["osize"] = osize
	if str(D.rule("outpost")) in ["", ALT_OUTPOST] and not Game.difficulty.has("outpost_radius"):
		out["size"] = map_size()   # (the usual)
	else:
		var r: int = int(D.rule("outpost_radius"))
		out["size"] = Vector2i(osize.x + r * 2, osize.y + r * 2 - 10)
	return out


## Builds the whole base map: wilderness, road and the outpost.
static func generate_base(map, rng: RandomNumberGenerator, bp: Dictionary = {}) -> Dictionary:
	var sc: Dictionary = Content.scenario()
	var bm: Dictionary = sc.get("base_map", {})
	if bp.is_empty():
		bp = base_plan(rng)
	var noise := FastNoiseLite.new()
	noise.seed = rng.randi()
	noise.frequency = float(bm.get("forest_frequency", 0.035))
	var detail := FastNoiseLite.new()
	detail.seed = rng.randi()
	detail.frequency = 0.2
	var size: Vector2i = bp.size
	var mg: Dictionary = bp.get("mg", {})
	var osize: Vector2i = bp.osize
	var north: int = mini(int(bm.get("outpost_offset_north", 6)), maxi(0, (size.y - osize.y) / 2 - 3))
	var origin := Vector2i((size.x - osize.x) / 2, (size.y - osize.y) / 2 - north)
	var forest_t := float(bm.get("forest_threshold", 0.25))
	var tree_p := float(bm.get("tree_density", 0.55))
	var shrub_p := float(bm.get("shrub_density", 0.04))
	var clear_margin := int(bm.get("clearing_margin", 4))
	var outpost_rect := Rect2i(origin - Vector2i(clear_margin, clear_margin), osize + Vector2i(clear_margin * 2, clear_margin * 2))
	var road_x := origin.x + osize.x / 2 - 2
	map.begin_batch()
	for y in size.y:
		for x in size.x:
			var c := Vector2i(x, y)
			var id := Content.resolve_region_id("t_region_groundcover", rng)
			var n := noise.get_noise_2d(x, y)
			var near_outpost := outpost_rect.has_point(c)
			var on_road := y > origin.y + osize.y - 1 and x >= road_x and x < road_x + 4
			if on_road:
				id = "t_pavement" if detail.get_noise_2d(x, y) > -0.45 else "t_dirt"
			elif not near_outpost:
				if n > forest_t and rng.randf() < tree_p * clamp((n - forest_t) * 3.0, 0.2, 1.0):
					id = Content.resolve_region_id("t_region_tree", rng)
				elif n > forest_t - 0.15 and rng.randf() < 0.12:
					id = Content.resolve_region_id("t_region_shrub", rng)
				elif rng.randf() < shrub_p:
					id = Content.resolve_region_id("t_region_shrub", rng)
				elif rng.randf() < 0.01:
					id = Content.resolve_region_id("t_region_tree", rng)
			map.set_ter(c, id)
	var ctx := {}
	if bp.has("plan"):
		# a CBN location for a base: every floor of it, no
		# monsters, its loot at the difficulty's rate
		var EM = load("res://scripts/world/expedition_map.gd")
		var p: Dictionary = bp.plan
		ctx = {"spawns": [], "mon_density": 0.0, "item_rate": EM.item_rate(10.0)}
		var pls: Array = p.placements.duplicate()
		pls.sort_custom(func(a, b): return int(a[2]) < int(b[2]))
		for pl in pls:
			var z: int = int(pl[2])
			if z < map.zmin or z > map.zmax:
				continue
			var o: Vector2i = map.origin(z) if map.has_levels() else Vector2i.ZERO
			ctx["clip"] = map.level_rect(z) if map.has_levels() else Rect2i(0, 0, map.w, map.h)
			if p.has("omap"):
				ctx["omap"] = p.omap
				ctx["om_o"] = o + origin - p.min * EM.OMT
				ctx["om_z"] = z
			set_mask(ctx, pl, o + origin + (pl[1] - p.min) * EM.OMT)
			apply(map, pl[0], o + origin + (pl[1] - p.min) * EM.OMT, rng, 0, ctx)
		ctx.erase("clip")
		ctx.erase("mask")
		ctx["loc"] = "base"
		EM._fill_open_air(map, ctx)
	else:
		apply(map, mg, origin, rng)
	add_roofs(map)
	map.end_batch()
	var spawn: Vector2i = origin + Vector2i(osize.x / 2, osize.y / 2 + 6)
	if bp.has("plan"):
		spawn = map.nearest_passable(origin + osize / 2)
	return {"origin": origin, "size": osize, "rect": Rect2i(origin, osize),
		"spawn": spawn, "vehicles": ctx.get("vehicles", []), "name": bp.get("name", "Outpost 6")}


## Floors of the base: [lowest, highest] (scenario base_map.z_levels).
static func base_levels() -> Vector2i:
	var z = Content.scenario().get("base_map", {}).get("z_levels", [0, 0])
	return Vector2i(int(z[0]), int(z[1]))


## CBN puts a terrain's "roof" on the floor above wherever that's open air
## (map::add_roofs): roofs over every indoor floor, after mapgen.
static func add_roofs(map) -> void:
	if not map.has_levels():
		return
	var air := Content.tidx("t_open_air")
	# roof terrain index per terrain index (-1: none)
	var roof_of := PackedInt32Array()
	roof_of.resize(Content.ter_list.size())
	for i in Content.ter_list.size():
		var r: String = Content.ter_info[i].roof
		var ri := Content.tidx(r) if r != "" and r != "t_null" else -1
		if ri >= 0 and Content.ter_info[ri].flags.has("Z_TRANSPARENT"):
			ri = -1   # (no tree tops: leaves don't make a floor)
		roof_of[i] = ri
	var ter: PackedInt32Array = map.ter
	var W: int = map.w
	for z in range(map.zmin, map.zmax):
		var r: Rect2i = map.level_rect(z)
		var up: Vector2i = map.origin(z + 1) - map.origin(z)
		var off: int = up.y * W + up.x
		for y in range(r.position.y, r.end.y):
			var row: int = y * W
			for x in range(r.position.x, r.end.x):
				var k: int = row + x
				var ri: int = roof_of[ter[k]]
				if ri >= 0 and ter[k + off] == air:
					ter[k + off] = ri
	map.ter = ter


static func map_size() -> Vector2i:
	var bm: Dictionary = Content.scenario().get("base_map", {})
	var s = bm.get("size", [120, 120])
	return Vector2i(int(s[0]), int(s[1]))
