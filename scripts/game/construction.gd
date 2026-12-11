## CBN construction rules: pre-conditions, post-effects, chaining several
## constructions into one blueprint, deconstruction and bashing results.
extends RefCounted

const Req = preload("res://scripts/core/requirements.gd")
const ItemGroups = preload("res://scripts/core/itemgroups.gd")
const Units = preload("res://scripts/core/units.gd")

const SUPPORTED_SPECIALS := ["", "check_empty", "check_empty_lite", "check_support", "check_deconstruct", "check_no_trap",
	"check_up_OK", "check_down_OK", "check_empty_up_OK", "check_ceiling"]
const SUPPORTED_POST := ["", "done_deconstruct", "done_trunk_plank", "done_wood_stairs", "done_mine_downstair", "done_mine_upstair", "done_dig_stair"]
const MENU_CATEGORIES := ["CONSTRUCT", "FURN", "WINDOWS", "REINFORCE", "WORKSHOP", "DECORATE", "REPAIR", "FARM_WOOD", "DIG", "OTHER", "RECREATION"]

static var _by_group := {}
static var _menu_cache: Array = []


static func by_group() -> Dictionary:
	if _by_group.is_empty():
		for id in Content.constructions:
			var c: Dictionary = Content.constructions[id]
			var g := str(c.get("group", id))
			if not _by_group.has(g):
				_by_group[g] = []
			_by_group[g].append(id)
	return _by_group


static func group_name(g: String) -> String:
	var o: Dictionary = Content.construction_groups.get(g, {})
	var n := Content.tr_name(o.get("name", ""))
	return n if n != "" else g.replace("_", " ").capitalize()


static func time_s(con: Dictionary) -> float:
	return Units.time_s(con.get("time", 0), 60.0)


static func _flags_of(state: Dictionary) -> Dictionary:
	var f := {}
	var t: Dictionary = Content.ter_info[max(0, Content.tidx(state.ter))]
	for k in t.flags:
		f[k] = true
	if state.furn != "":
		var fu: Dictionary = Content.furn_info[max(0, Content.fidx(state.furn))]
		for k in fu.flags:
			f[k] = true
	return f


static func state_of(map, c: Vector2i) -> Dictionary:
	return {"ter": map.ter_id(c), "furn": map.furn_id(c) if map.has_furn(c) else ""}


## True if `con` can start on a tile in `state` (a virtual tile state, so we
## can check later steps of a chain).
static func pre_ok(map, c: Vector2i, con: Dictionary, state: Dictionary) -> bool:
	var special := str(con.get("pre_special", ""))
	if not special in SUPPORTED_SPECIALS:
		return false
	if con.has("pre_terrain"):
		var pt := str(con.pre_terrain)
		var a := Content.tidx(pt)
		if a < 0 or Content.tidx(state.ter) != a:
			return false
	if con.has("pre_furniture"):
		if state.furn == "" or Content.fidx(state.furn) != Content.fidx(str(con.pre_furniture)):
			return false
	var flags := _flags_of(state)
	# digging and post holes need ground you can dig in (not a floor or a road)
	if con.get("needs_diggable", false) and not Content.terrain.get(state.ter, {}).has("digging_results"):
		return false
	for f in Content.as_array(con.get("pre_flags", [])):
		if not flags.has(f):
			return false
	for f in Content.as_array(con.get("deny_flags", [])):
		if flags.has(f):
			return false
	match special:
		"check_empty", "check_empty_lite":
			if state.furn != "" or not flags.has("FLAT"):
				return false
		"check_support":
			var ok := false
			for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var n: Vector2i = c + d
				if map.in_bounds(n) and (map.ti(n).flags.has("WALL") or map.ti(n).flags.has("SUPPORTS_ROOF")):
					ok = true
			# a floor over open air also stands on a wall right below it
			if not ok and map.has_levels() and flags.has("NO_FLOOR"):
				var b: Vector2i = map.shifted(c, -1)
				ok = b.x >= 0 and (map.ti(b).flags.has("WALL") or map.ti(b).flags.has("SUPPORTS_ROOF"))
			if not ok:
				return false
		"check_up_OK":
			if not map.has_levels() or map.level_of(c) >= map.zmax:
				return false
		"check_down_OK":
			if not map.has_levels() or map.level_of(c) <= map.zmin:
				return false
			# BN: digging down needs solid ground under it to dig into
			var b2: Vector2i = map.shifted(c, -1)
			if b2.x < 0 or map.ti(b2).flags.has("NO_FLOOR") or map.goes_up(b2):
				return false
		"check_empty_up_OK":
			if state.furn != "" or not flags.has("FLAT"):
				return false
			if not map.has_levels() or map.level_of(c) >= map.zmax:
				return false
			var a: Vector2i = map.shifted(c, 1)
			if a.x < 0 or map.has_furn(a) or not (map.no_floor(a) or map.ti(a).flags.has("FLAT")):
				return false
		"check_ceiling":
			if map.has_levels():
				var a2: Vector2i = map.shifted(c, 1)
				if a2.x < 0 or map.no_floor(a2):
					return false
			elif map.ti(c).roof == "":
				return false
		"check_deconstruct":
			if state.furn != "":
				if Content.furn_info[Content.fidx(state.furn)].deconstruct == null:
					return false
			elif Content.ter_info[Content.tidx(state.ter)].deconstruct == null:
				return false
	return true


static func post_state(con: Dictionary, state: Dictionary) -> Dictionary:
	var s := state.duplicate()
	if con.has("post_terrain"):
		s.ter = str(con.post_terrain)
		if s.ter == "t_null":
			s.ter = "t_dirt"
	if con.has("post_furniture"):
		s.furn = str(con.post_furniture)
	return s


## A list of construction ids that turns the tile into what `group` builds,
## e.g. empty ground -> half-built wall -> wooden wall. Empty if impossible.
static func plan(map, c: Vector2i, group: String) -> Array:
	var bg := by_group()
	if not bg.has(group):
		return []
	var state := state_of(map, c)
	# direct
	for id in bg[group]:
		if pre_ok(map, c, Content.constructions[id], state):
			return _extend_chain(map, c, [id], group)
	# one or two preparatory steps from any construction
	for id in bg[group]:
		var target: Dictionary = Content.constructions[id]
		var pre := _prep_for(map, c, target, state, 2)
		if not pre.is_empty():
			return _extend_chain(map, c, pre + [id], group)
	return []


## After the first step, keep going while the same group has a next step
## (CBN splits walls into "half wall" then "wall" in one group).
static func _extend_chain(map, c: Vector2i, chain: Array, group: String) -> Array:
	var state := state_of(map, c)
	for id in chain:
		state = post_state(Content.constructions[id], state)
	for i in 3:
		if not _unfinished(state):
			break
		var nxt := ""
		for id in by_group()[group]:
			if id in chain:
				continue
			var con: Dictionary = Content.constructions[id]
			if con.has("pre_terrain") or con.has("pre_furniture"):
				if pre_ok(map, c, con, state):
					nxt = id
					break
		if nxt == "":
			break
		chain.append(nxt)
		state = post_state(Content.constructions[nxt], state)
	return chain


## Intermediate states (half walls, frames) that a blueprint keeps building on.
static func _unfinished(state: Dictionary) -> bool:
	for key in ["half", "frame", "skeleton", "_start"]:
		if String(state.ter).contains(key) or String(state.furn).contains(key):
			return true
	return false


static func _prep_for(map, c: Vector2i, target: Dictionary, state: Dictionary, depth: int) -> Array:
	if depth <= 0:
		return []
	var need_ter := str(target.get("pre_terrain", ""))
	var need_furn := str(target.get("pre_furniture", ""))
	if need_ter == "" and need_furn == "":
		return []
	for id in Content.constructions:
		var con: Dictionary = Content.constructions[id]
		if not str(con.get("category", "")) in ["CONSTRUCT", "FURN", "WINDOWS", "REINFORCE", "WORKSHOP"]:
			continue
		var gives_ter := str(con.get("post_terrain", ""))
		var gives_furn := str(con.get("post_furniture", ""))
		if (need_ter != "" and Content.tidx(gives_ter) == Content.tidx(need_ter) and gives_ter != "") or (need_furn != "" and gives_furn == need_furn):
			if pre_ok(map, c, con, state):
				return [id]
			var deeper := _prep_for(map, c, con, state, depth - 1)
			if not deeper.is_empty():
				return deeper + [id]
	return []


## BN splits many constructions into steps (dig a pit, half wall, wall...).
## Outpost 6 builds a chain as one job: materials and tools of every step,
## times added up, the highest skill requirement of each skill.
static func merge(chain: Array) -> Dictionary:
	var comps: Array = []
	var comp_keys := {}
	var tools: Array = []
	var tool_keys := {}
	var quals: Array = []
	var qual_best := {}     # single-quality groups: id -> index in quals
	var qual_keys := {}
	var time := 0.0
	var skills := {}
	for id in chain:
		var con: Dictionary = Content.constructions.get(id, {})
		var r := Req.resolve(con)
		for g in r.components:
			var ids: Array = g.map(func(a): return str(a[0]))
			ids.sort()
			var key := ",".join(PackedStringArray(ids))
			if comp_keys.has(key):
				var prev: Array = comps[comp_keys[key]]
				for a in g:
					for p in prev:
						if p[0] == a[0]:
							p[1] = int(p[1]) + int(a[1])
			else:
				comp_keys[key] = comps.size()
				comps.append(g.map(func(a): return [a[0], int(a[1])]))
		for g in r.tools:
			var key := ",".join(PackedStringArray(g.map(func(a): return str(a[0]))))
			if not tool_keys.has(key):
				tool_keys[key] = true
				tools.append(g)
		for g in r.qualities:
			if g.size() == 1:
				var qid: String = g[0].id
				if qual_best.has(qid):
					var cur: Dictionary = quals[qual_best[qid]][0]
					cur.level = max(int(cur.level), int(g[0].level))
				else:
					qual_best[qid] = quals.size()
					quals.append([g[0].duplicate()])
			else:
				var key := str(g)
				if not qual_keys.has(key):
					qual_keys[key] = true
					quals.append(g)
		time += time_s(con)
		for rs in con.get("required_skills", []):
			if typeof(rs) == TYPE_ARRAY and rs.size() >= 2:
				skills[str(rs[0])] = max(int(skills.get(str(rs[0]), 0)), int(rs[1]))
	var sk: Array = []
	for k in skills:
		sk.append([k, skills[k]])
	return {"components": comps, "tools": tools, "qualities": quals, "time": time, "skills": sk}


## The usual chain of a group from bare ground (for the menu): its steps in
## order, plus the preparation the first step needs (e.g. a pit), if any.
static func typical_chain(group: String) -> Array:
	if _typical.has(group):
		return _typical[group]
	var ids: Array = by_group().get(group, [])
	var made := {}
	for id in ids:
		var con: Dictionary = Content.constructions[id]
		var r := str(con.get("post_terrain", con.get("post_furniture", "")))
		if r != "":
			made[r] = id
	var start := ""
	for id in ids:
		var con: Dictionary = Content.constructions[id]
		var pre := str(con.get("pre_terrain", con.get("pre_furniture", "")))
		if pre == "" or not made.has(pre):
			start = id
			break
	if start == "" and ids.size() > 0:
		start = ids[0]
	var chain: Array = []
	if start != "":
		chain.append(start)
		for i in 4:
			var last: Dictionary = Content.constructions[chain[-1]]
			var out := str(last.get("post_terrain", last.get("post_furniture", "")))
			var nxt := ""
			for id in ids:
				if id in chain:
					continue
				var con: Dictionary = Content.constructions[id]
				if str(con.get("pre_terrain", con.get("pre_furniture", ""))) == out and out != "":
					nxt = id
			if nxt == "":
				break
			chain.append(nxt)
	_typical[group] = chain
	return chain


static var _typical := {}


## Construction groups for the Building menu, by category.
static func menu_entries() -> Array:
	if not _menu_cache.is_empty():
		return _menu_cache
	var out: Array = []
	var bg := by_group()
	for g in bg:
		var first: Dictionary = Content.constructions[bg[g][0]]
		var cat := str(first.get("category", "OTHER"))
		if not cat in MENU_CATEGORIES:
			continue
		var ok_special := false
		var result := ""
		for id in bg[g]:
			var con: Dictionary = Content.constructions[id]
			if str(con.get("pre_special", "")) in SUPPORTED_SPECIALS and str(con.get("post_special", "")) in SUPPORTED_POST:
				ok_special = true
			var r := str(con.get("post_furniture", con.get("post_terrain", {"done_mine_downstair": "t_stairs_down", "done_dig_stair": "t_stairs_down", "done_mine_upstair": "t_stairs_up"}.get(str(con.get("post_special", "")), ""))))
			if result == "" or (_unfinished({"ter": result, "furn": ""}) and r != ""):
				result = r
		if not ok_special or g.begins_with("deconstruct") or result == "" or result == "t_real_fake_air" or g == "makeshift_bridge":
			continue   # (quarrying and air bridges need other z-levels)
		out.append({"group": g, "name": group_name(g), "category": cat, "result": result})
	out.sort_custom(func(a, b): return str(a.name).naturalnocasecmp_to(str(b.name)) < 0)
	_menu_cache = out
	return out


static func requirements(con: Dictionary) -> Dictionary:
	return Req.resolve(con)


## Applies the result of a finished construction to the map.
static func complete(world, c: Vector2i, con: Dictionary, rng: RandomNumberGenerator) -> void:
	var map = world.map
	var special := str(con.get("post_special", ""))
	# BN digging_results: what comes out of the ground here (soil and stones;
	# clay or sand where the ground is clay or sand)
	var dug = null
	if con.get("needs_diggable", false) and str(con.get("post_terrain", "")).begins_with("t_pit"):
		dug = Content.terrain.get(map.ter_id(c), {}).get("digging_results", null)
	if special == "done_deconstruct":
		deconstruct(world, c, rng)
	elif special == "done_trunk_plank":
		map.add_item(c, ItemGroups.make("2x4", 1))
		map.add_items(c, ItemGroups._merge(_many("2x4", rng.randi_range(5, 9))))
	elif special in ["done_wood_stairs", "done_mine_downstair", "done_dig_stair", "done_mine_upstair"]:
		_done_stairs(world, c, special)
	elif special != "":
		Content.warn("post_special not supported: " + special)
	if con.has("post_terrain"):
		map.set_ter(c, str(con.post_terrain))
	if con.has("post_furniture"):
		map.set_furn(c, str(con.post_furniture))
	if con.has("byproducts"):
		map.add_items(c, ItemGroups.roll(con.byproducts, rng))
	if typeof(dug) == TYPE_DICTIONARY:
		var to: Vector2i = map.adjacent_standable(c, c)
		map.add_items(to if to.x >= 0 else c, ItemGroups.roll(dug.get("items", "digging_soil_loam_200L"), rng))
	world.on_tile_rebuilt(c)


## BN's stair constructions. Wooden stairs: the top end goes on the floor
## above. Digging or mining down: stairs down here, stairs up below (the rock
## or earth there is dug out). Mining up: stairs up here, stairs down above.
static func _done_stairs(world, c: Vector2i, special: String) -> void:
	var map = world.map
	if not map.has_levels():
		return
	match special:
		"done_wood_stairs":
			var a: Vector2i = map.shifted(c, 1)
			if a.x >= 0:
				map.set_furn(a, "")
				map.set_ter(a, "t_wood_stairs_down")
				world.on_tile_rebuilt(a)
		"done_mine_downstair", "done_dig_stair":
			var b: Vector2i = map.shifted(c, -1)
			if b.x >= 0:
				map.set_furn(b, "")
				map.set_ter(b, "t_stairs_up")
				world.on_tile_rebuilt(b)
			map.set_ter(c, "t_stairs_down")
		"done_mine_upstair":
			var a: Vector2i = map.shifted(c, 1)
			if a.x >= 0:
				map.set_furn(a, "")
				map.set_ter(a, "t_stairs_down")
				world.on_tile_rebuilt(a)
			map.set_ter(c, "t_stairs_up")


static func _many(id: String, n: int) -> Array:
	var out: Array = []
	for i in n:
		out.append(ItemGroups.make(id, 1))
	return out


## CBN deconstruct: furniture first, then terrain.
static func deconstruct(world, c: Vector2i, rng: RandomNumberGenerator) -> void:
	var map = world.map
	if map.has_furn(c) and map.fi(c).deconstruct != null:
		var d: Dictionary = map.fi(c).deconstruct
		# a grid battery taken apart: its cells take its share of the charge
		var act: Array = world.grid.active_of(map.furn_id(c)) if world.get("grid") != null else []
		var share := 0.0
		if act.size() > 1 and str(act[0]) == "battery" and world.grid.capacity() > 0.0:
			share = world.grid.stored * float(act[1].get("max_stored", 0)) / world.grid.capacity()
		map.set_furn(c, str(d.get("furn_set", "")))
		var got: Array = ItemGroups.roll(d.get("items", []), rng)
		if act.size() > 1 and str(act[0]) == "battery":
			var P = load("res://scripts/game/power.gd")
			for it in got:
				if P.is_cell(str(it.id)):
					var put: int = mini(P.capacity(it), int(maxf(0.0, share)))
					it["loaded"] = put
					it["ammo"] = "battery"
					share -= put
					world.grid.stored = maxf(0.0, world.grid.stored - put)
		map.add_items(c, got)
	elif map.ti(c).deconstruct != null:
		var d: Dictionary = map.ti(c).deconstruct
		map.set_ter(c, str(d.get("ter_set", "t_dirt")))
		map.add_items(c, ItemGroups.roll(d.get("items", []), rng))
	world.on_tile_rebuilt(c)


## Smashing: the CBN bash result (used by zombies and the Demolish order
## when a thing has no deconstruct data).
static func bash_result(world, c: Vector2i, rng: RandomNumberGenerator) -> void:
	var map = world.map
	var b = map.bash_info(c)
	if b == null:
		return
	var bash: Dictionary = b.info.bash
	# an alarmed door or window going in: the alarm goes off (CBN ALARMED:
	# environment alarm, and every zombie around hears it)
	if b.info.get("flags", {}).has("ALARMED"):
		Sound.play("environment", "alarm", map.center(c), 100.0, 3000)
		world.noise(map.center(c), 40.0, 100.0)
		Game.note("other", Lang.t("An alarm goes off!"), Color(1, 0.5, 0.4), c)
	if b.furn:
		map.set_furn(c, str(bash.get("furn_set", "")))
	else:
		map.set_ter(c, str(bash.get("ter_set", "t_dirt")))
	map.add_items(c, ItemGroups.roll(bash.get("items", []), rng))
	world.on_tile_rebuilt(c)


## What the Demolish order will do on a tile:
## {"mode": "deconstruct"/"smash", "con": construction or {}, "time": s}
static func demolish_plan(map, c: Vector2i) -> Dictionary:
	var state := state_of(map, c)
	var has_f: bool = map.has_furn(c)
	var info: Dictionary = map.fi(c) if has_f else map.ti(c)
	if info.deconstruct != null:
		# specific "remove X" constructions first, then the generic ones
		for id in Content.constructions:
			var con: Dictionary = Content.constructions[id]
			if str(con.get("pre_special", "")) != "check_deconstruct":
				continue
			if (con.has("pre_furniture") and has_f) or (con.has("pre_terrain") and not has_f):
				if pre_ok(map, c, con, state):
					return {"mode": "deconstruct", "con": con, "time": time_s(con)}
		for id in ["constr_deconstruct_simple", "constr_deconstruct"]:
			var con: Dictionary = Content.constructions.get(id, {})
			if not con.is_empty() and pre_ok(map, c, con, state):
				return {"mode": "deconstruct", "con": con, "time": max(60.0, time_s(con))}
	if info.bash != null and (has_f or map.move_cost(c) == 0 or info.flags.has("DOOR")):
		var str_min := float(info.bash.get("str_min", 10))
		return {"mode": "smash", "con": {}, "time": 60.0 * (5.0 + str_min * 0.6)}
	return {}
