## Gameplay audit against the Cataclysm data: builds the base and every raid
## location, then lists what is on those maps and what the game can do with
## it.
extends Node
const Locations = preload("res://scripts/game/locations.gd")
const ExpMap = preload("res://scripts/world/expedition_map.gd")
const MapData = preload("res://scripts/world/map_data.gd")
const Construction = preload("res://scripts/game/construction.gd")
const IG = preload("res://scripts/core/itemgroups.gd")

var ter_n := {}     # id -> locations containing it
var furn_n := {}
var ter_plan := {}  # id -> demolish mode ("deconstruct"/"smash"/"")
var furn_plan := {}
var items_seen := {}
var monsters_seen := {}
var out_dir := "/tmp/audit"


func tally(map, _in_base: bool) -> void:
	var st := {}
	var sf := {}
	for i in map.ter.size():
		var t: int = map.ter[i]
		if not st.has(t):
			st[t] = i
		var f: int = map.furn[i]
		if f != 0 and not sf.has(f):
			sf[f] = i
	for t in st:
		var id: String = Content.ter_list[t]
		ter_n[id] = int(ter_n.get(id, 0)) + 1
		if not ter_plan.has(id) or ter_plan[id] == "":
			var c: Vector2i = map.cell_of_idx(st[t])
			var keep: int = map.furn[st[t]]
			map.furn[st[t]] = 0
			ter_plan[id] = str(Construction.demolish_plan(map, c).get("mode", ""))
			map.furn[st[t]] = keep
	for f in sf:
		var id: String = Content.furn_list[f]
		furn_n[id] = int(furn_n.get(id, 0)) + 1
		if not furn_plan.has(id) or furn_plan[id] == "":
			furn_plan[id] = str(Construction.demolish_plan(map, map.cell_of_idx(sf[f])).get("mode", ""))
	for i in map.items:
		for it in map.items[i]:
			items_seen[it.id] = true


func save(name: String, lines: Array) -> void:
	DirAccess.make_dir_recursive_absolute(out_dir)
	var f := FileAccess.open("%s/%s.txt" % [out_dir, name], FileAccess.WRITE)
	for l in lines:
		f.store_line(str(l))
	f.close()
	print("AUDIT wrote %s (%d lines)" % [name, lines.size()])


func run(main) -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out_dir = a.substr(6)
	IG.trace = {}
	tally(main.world.map, true)
	var cands := Locations.candidates()
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for loc in cands:
		var m := MapData.new()
		var p := ExpMap.plan(loc, rng)
		m.setup(p.size.x, p.size.y, 20, int(p.get("zmin", 0)), int(p.get("zmax", 0)))
		var ctx = ExpMap.build(m, p, rng)
		tally(m, false)
		if typeof(ctx) == TYPE_DICTIONARY:
			for sp in ctx.get("spawns", []):
				monsters_seen[str(sp[1])] = true
	# ---- terrain and furniture
	var lines: Array = []
	for pass_furn in [true, false]:
		var counts: Dictionary = furn_n if pass_furn else ter_n
		var plans: Dictionary = furn_plan if pass_furn else ter_plan
		var ids: Array = counts.keys()
		ids.sort_custom(func(a, b): return counts[a] > counts[b])
		for id in ids:
			var info: Dictionary = Content.furn_info[Content.fidx(id)] if pass_furn else Content.ter_info[Content.tidx(id)]
			var rawo: Dictionary = (Content.furniture if pass_furn else Content.terrain).get(id, {})
			var solid: bool = pass_furn or int(info.get("move_cost", 2)) == 0
			var keys: PackedStringArray = []
			for k in ["harvest_by_season", "plant_data", "transforms_into", "crafting_pseudo_item", "workbench", "open", "close", "boltcut", "hacksaw", "oxytorch", "prying", "lockpick_result", "shoot", "connects_to", "curtain_transform", "examine_action", "keg_capacity", "bonus_fire_warmth_feet", "emissions", "light_emitted", "max_volume", "deployed_item"]:
				if rawo.has(k):
					keys.append(k)
			lines.append("%s\t%s\t%d\tdecon_data=%s\tbash_data=%s\tplan=%s\tsolid=%s\texamine=%s\tflags=%s\tkeys=%s" % [
				"FURN" if pass_furn else "TER", id, counts[id], info.deconstruct != null, info.bash != null, plans.get(id, ""), solid,
				info.examine, ",".join(PackedStringArray(info.flags.keys() if typeof(info.flags) == TYPE_DICTIONARY else info.flags)), ",".join(keys)])
	save("tiles", lines)
	# ---- item groups rolled, items seen
	var g: Array = []
	for k in IG.trace:
		g.append(k)
	save("groups", g)
	save("items_seen", items_seen.keys())
	save("monsters", monsters_seen.keys())
	var w: Array = []
	for k in Content.report.warnings:
		w.append("%s\t%d" % [k, Content.report.warnings[k]])
	save("warnings", w)
	recipe_audit(main.world)
	construction_audit()
	print("RESULT audit locations=%d ter=%d furn=%d groups=%d items=%d" % [cands.size(), ter_n.size(), furn_n.size(), g.size(), items_seen.size()])
	get_tree().quit(0)


# ------------------------------------------------------------ obtainability

var have := {}        # item id -> where it first came from
var pseudo := {}      # pseudo tools from furniture that is in the base or buildable
var built := {}       # terrain / furniture the player can build
var subs := {}        # tool id -> items that stand in for it


func _add(id: String, src: String) -> bool:
	if id == "" or have.has(id) or not Content.items.has(id):
		return false
	have[id] = src
	return true


func _closure(ref, src: String, depth: int = 0, seen: Dictionary = {}) -> void:
	if depth > 20 or ref == null:
		return
	match typeof(ref):
		TYPE_STRING:
			if Content.item_groups.has(ref):
				if seen.has(ref):
					return
				seen[ref] = true
				_closure(Content.item_groups[ref], src, depth + 1, seen)
			else:
				_add(ref, src)
		TYPE_DICTIONARY:
			if ref.has("item"):
				_add(str(ref.item), src)
				for k in ["container-item", "ammo-item", "contents-item"]:
					if ref.has(k):
						for x in Content.as_array(ref[k]):
							_add(str(x), src)
			if ref.has("group"):
				_closure(str(ref.group), src, depth + 1, seen)
			for k in ["entries", "items", "groups", "distribution", "collection"]:
				if ref.has(k):
					_closure(ref[k], src, depth + 1, seen)
		TYPE_ARRAY:
			for e in ref:
				if typeof(e) == TYPE_ARRAY and e.size() >= 1 and typeof(e[0]) == TYPE_STRING:
					_closure(e[0], src, depth + 1, seen)
				else:
					_closure(e, src, depth + 1, seen)


func _tile_items(id: String, is_furn: bool, src: String) -> void:
	var o: Dictionary = (Content.furniture if is_furn else Content.terrain).get(id, {})
	for k in ["bash", "deconstruct"]:
		if typeof(o.get(k, null)) == TYPE_DICTIONARY:
			_closure(o[k].get("items", []), "%s %s" % [k, id])
	if is_furn:
		for pz in Content.as_array(o.get("crafting_pseudo_item", [])):
			if src != "":
				pseudo[str(pz)] = id


func _tool_ok(id: String) -> bool:
	if have.has(id) or pseudo.has(id) or id == "fire":
		return true
	for sid in subs.get(id, []):
		if have.has(sid) or pseudo.has(sid):
			return true
	return false


var q_best := {}


func _q_ok(q: Dictionary) -> bool:
	return int(q_best.get(q.id, -999)) >= int(q.level)


## "" if the requirement can be met, else what blocks it.
func _blockers(obj: Dictionary) -> Array:
	var Req = load("res://scripts/core/requirements.gd")
	var r: Dictionary = Req.resolve(obj)
	var out: Array = []
	for g in r.components:
		if not g.any(func(a): return have.has(str(a[0]))):
			out.append("item:" + str(g[0][0]) + ("" if g.size() == 1 else " (+%d alt)" % (g.size() - 1)))
	for g in r.tools:
		if not g.any(func(a): return _tool_ok(str(a[0]))):
			out.append("tool:" + str(g[0][0]) + ("" if g.size() == 1 else " (+%d alt)" % (g.size() - 1)))
	for g in r.qualities:
		if not g.any(func(q): return _q_ok(q)):
			out.append("quality:%s %d" % [g[0].id, g[0].level])
	return out


func _learnable(r: Dictionary) -> bool:
	var al = r.get("autolearn", null)
	var bl = r.get("book_learn", null)
	if (typeof(al) == TYPE_BOOL and al) or typeof(al) == TYPE_ARRAY or (al == null and bl == null):
		return true
	if typeof(bl) == TYPE_ARRAY:
		for e in bl:
			if typeof(e) == TYPE_ARRAY and not e.is_empty() and have.has(str(e[0])):
				return true
	elif typeof(bl) == TYPE_DICTIONARY:
		for k in bl:
			if have.has(str(k)):
				return true
	return false


func recipe_audit(world) -> void:
	var Disassembly = load("res://scripts/game/disassembly.gd")
	for id in Content.items:
		var sb := str(Content.items[id].get("sub", ""))
		if sb != "":
			if not subs.has(sb):
				subs[sb] = []
			subs[sb].append(id)
	# --- found in the world
	for id in items_seen:
		_add(id, "loot")
	for k in IG.trace:
		_closure(IG.trace[k], "loot")
	var zs := 0
	for mid in Content.monsters:
		var m: Dictionary = Content.monsters[mid]
		if str(m.get("species", "")).contains("ZOMBIE") or monsters_seen.has(mid) or str(mid).begins_with("mon_zombie"):
			if m.has("death_drops"):
				_closure(m.death_drops, "zombie drops")
				zs += 1
	for id in ter_n:
		_tile_items(id, false, "")
	for id in furn_n:
		_tile_items(id, true, "")
	_closure(Content.balance().get("chop_tree", {}).get("items", []), "chopping trees")
	_add("material_soil", "digging")
	for id in ["water", "salt_water"]:
		_add(id, "water source")
	var loot_n := have.size()
	# base furniture gives its pseudo tools
	var base_map = world.map
	for i in base_map.furn.size():
		if base_map.furn[i] != 0:
			_tile_items(Content.furn_list[base_map.furn[i]], true, "base")
	# --- harvest / forage / butchery: what they would add (not in the game unless implemented)
	var extra := {}   # id -> source
	for pass_furn in [true, false]:
		for id in (furn_n if pass_furn else ter_n):
			var o: Dictionary = (Content.furniture if pass_furn else Content.terrain).get(id, {})
			for hs in o.get("harvest_by_season", []):
				for e in hs.get("entries", []):
					if not extra.has(str(e.get("drop", ""))):
						extra[str(e.drop)] = "harvest " + id
	var _forage := {}
	var keep_have := have.duplicate()
	for gname in ["forage_spring", "forage_summer", "forage_autumn", "forage_winter", "trash_forest"]:
		_closure(gname, "forage")
	for id in have:
		if not keep_have.has(id):
			extra[id] = "forage (underbrush)"
	have = keep_have
	var hv = JSON.parse_string(FileAccess.get_file_as_string("res://data/mods/bn/cataclysm/data/json/harvest.json"))
	var hmap := {}
	for o in hv:
		hmap[str(o.get("id", ""))] = o
	for mid in Content.monsters:
		var m: Dictionary = Content.monsters[mid]
		if not (str(m.get("species", "")).contains("ZOMBIE") or monsters_seen.has(mid)):
			continue
		for e in hmap.get(str(m.get("harvest", "")), {}).get("entries", []):
			var d := str(e.get("drop", ""))
			if Content.items.has(d) and not extra.has(d):
				extra[d] = "butchering " + mid
			elif Content.item_groups.has(d):
				var kh := have.duplicate()
				_closure(d, "x")
				for id in have:
					if not kh.has(id) and not extra.has(id):
						extra[id] = "butchering " + mid
				have = kh
	for id in extra:
		# harvesting and foraging are in the game; butchering isn't
		if not str(extra[id]).begins_with("butchering") or "--with-extra" in OS.get_cmdline_user_args():
			_add(id, extra[id])
	# digging (BN digging_results of the ground on our maps)
	for id in ter_n:
		var dr = Content.terrain.get(id, {}).get("digging_results", null)
		if typeof(dr) == TYPE_DICTIONARY:
			_closure(dr.get("items", "digging_soil_loam_200L"), "digging in " + id)
	# --- fixed point: build, craft, take apart
	var rec_ok := {}
	var con_ok := {}
	var changed := true
	var rounds := 0
	while changed and rounds < 40:
		changed = false
		rounds += 1
		q_best.clear()
		for id in have:
			var iq: Dictionary = Content.item_qualities(id)
			for k in iq:
				q_best[k] = max(int(q_best.get(k, -999)), int(iq[k]))
		for pz in pseudo:
			var iq: Dictionary = Content.item_qualities(pz)
			for k in iq:
				q_best[k] = max(int(q_best.get(k, -999)), int(iq[k]))
		for cid in Content.constructions:
			if con_ok.has(cid):
				continue
			var con: Dictionary = Content.constructions[cid]
			if _blockers(con).is_empty():
				con_ok[cid] = true
				changed = true
				var pt := str(con.get("post_terrain", ""))
				if pt != "":
					built[pt] = true
					_tile_items(pt, pt.begins_with("f_"), "built")
				if con.has("byproducts"):
					_closure(con.byproducts, "construction byproduct")
		for rid in Content.recipes:
			if rec_ok.has(rid):
				continue
			var r: Dictionary = Content.recipes[rid]
			if r.get("never_learn", false) or not _learnable(r):
				continue
			if _blockers(r).is_empty():
				rec_ok[rid] = true
				changed = true
				_add(str(r.get("result", "")), "crafting")
				for bp in r.get("byproducts", []):
					if typeof(bp) == TYPE_ARRAY and bp.size() > 0:
						_add(str(bp[0]), "crafting byproduct")
		for id in have.keys():
			if Disassembly.can(id):
				var dr: Dictionary = Disassembly.recipe_for(id)
				var quick := {"qualities": dr.get("qualities", []), "tools": dr.get("tools", [])}
				if _blockers(quick).is_empty():
					for pr in dr.get("_results", []):
						if _add(str(pr[0]), "taking apart " + id):
							changed = true
	# --- report
	var lines: Array = []
	var by_block := {}
	var n_blocked := 0
	var n_unlearn := 0
	var n_total := 0
	for rid in Content.recipes:
		var r: Dictionary = Content.recipes[rid]
		if r.get("never_learn", false):
			continue
		n_total += 1
		if rec_ok.has(rid):
			continue
		if not _learnable(r):
			n_unlearn += 1
			lines.append("RECIPE\t%s\tno book: %s" % [rid, str(r.get("book_learn", "")).substr(0, 80)])
			continue
		n_blocked += 1
		var bl := _blockers(r)
		lines.append("RECIPE\t%s\t%s" % [rid, "; ".join(PackedStringArray(bl))])
		for b in bl:
			var key: String = str(b).get_slice(" (+", 0)
			if not by_block.has(key):
				by_block[key] = []
			by_block[key].append(rid)
	var con_block := {}
	var n_con := 0
	for cid in Content.constructions:
		if con_ok.has(cid):
			continue
		n_con += 1
		var bl := _blockers(Content.constructions[cid])
		lines.append("CONSTR\t%s\t%s\t%s" % [cid, str(Content.constructions[cid].get("group", "")), "; ".join(PackedStringArray(bl))])
		for b in bl:
			var key: String = str(b).get_slice(" (+", 0)
			if not con_block.has(key):
				con_block[key] = []
			con_block[key].append(cid)
	save("blocked", lines)
	var top: Array = []
	var keys: Array = by_block.keys()
	keys.sort_custom(func(a, b): return by_block[a].size() > by_block[b].size())
	for k in keys:
		var id: String = str(k).get_slice(":", 1)
		top.append("%d\t%s\t%s\t%s" % [by_block[k].size(), k, str(extra.get(id, "")), ",".join(PackedStringArray(by_block[k].slice(0, 4)))])
	save("blockers_recipes", top)
	top = []
	keys = con_block.keys()
	keys.sort_custom(func(a, b): return con_block[a].size() > con_block[b].size())
	for k in keys:
		var id: String = str(k).get_slice(":", 1)
		top.append("%d\t%s\t%s\t%s" % [con_block[k].size(), k, str(extra.get(id, "")), ",".join(PackedStringArray(con_block[k].slice(0, 4)))])
	save("blockers_constructions", top)
	var ex: Array = []
	for id in extra:
		ex.append("%s\t%s\t%s" % [id, extra[id], "have" if have.has(id) else "MISSING"])
	save("extra_sources", ex)
	var hl: Array = []
	for id in have:
		hl.append("%s\t%s" % [id, have[id]])
	save("obtainable", hl)
	# things the data says can be used but the game has no use for
	var checks: Array = []
	var Needs = load("res://scripts/game/needs.gd")
	var Medicine = load("res://scripts/game/medicine.gd")
	for id in have:
		var ua = Content.item(id).get("use_action", null)
		var txt := JSON.stringify(ua)
		if txt.contains("DISASSEMBLE") and not Disassembly.can(id) and not Needs.is_food_package(id):
			checks.append("NO_DISASSEMBLY\t%s" % id)
		if txt.contains("\"unpack\"") and Medicine.use_label(id) == "" and not Needs.is_food_package(id):
			checks.append("NO_UNPACK\t%s" % id)
	for pass_furn in [true, false]:
		var src: Dictionary = Content.furniture if pass_furn else Content.terrain
		for id in src:
			for pz in Content.as_array(src[id].get("crafting_pseudo_item", [])):
				if not Content.items.has(str(pz)):
					checks.append("PSEUDO_ITEM_MISSING\t%s\t%s" % [id, pz])
			var di := str(src[id].get("deployed_item", ""))
			if di != "" and not Content.items.has(di):
				checks.append("DEPLOYED_ITEM_MISSING\t%s\t%s" % [id, di])
	save("checks", checks)
	var ua_n := {}
	var ua_ex := {}
	for id in have:
		var ua = Content.item(id).get("use_action", null)
		if ua == null:
			continue
		for a in (ua if typeof(ua) == TYPE_ARRAY else [ua]):
			var k := str(a.get("type", "?")) if typeof(a) == TYPE_DICTIONARY else (str(a[0]) if typeof(a) == TYPE_ARRAY and a.size() > 0 else str(a))
			ua_n[k] = int(ua_n.get(k, 0)) + 1
			if not ua_ex.has(k):
				ua_ex[k] = []
			if ua_ex[k].size() < 5:
				ua_ex[k].append(id)
	var ul: Array = []
	var uk: Array = ua_n.keys()
	uk.sort_custom(func(a, b): return ua_n[a] > ua_n[b])
	for k in uk:
		ul.append("%d\t%s\t%s" % [ua_n[k], k, ",".join(PackedStringArray(ua_ex[k]))])
	save("use_actions", ul)
	var ql: Array = []
	for k in Content.qualities:
		ql.append("%s\t%d" % [k, int(q_best.get(k, 0))])
	save("qualities", ql)
	print("AUDIT items in data %d, found as loot %d, obtainable %d" % [Content.items.size(), loot_n, have.size()])
	print("AUDIT recipes %d: craftable %d, blocked %d, no book %d" % [n_total, rec_ok.size(), n_blocked, n_unlearn])
	print("AUDIT constructions %d: buildable %d, blocked %d; zombies with drops %d" % [Content.constructions.size(), con_ok.size(), n_con, zs])


# ------------------------------------------------------------ constructions

func construction_audit() -> void:
	var lines: Array = []
	var bg: Dictionary = Construction.by_group()
	var in_menu := {}
	for e in Construction.menu_entries():
		in_menu[e.group] = e
	# a scratch map with the usual ground, a wall to lean on
	var grounds := ["t_dirt", "t_grass", "t_floor", "t_pavement", "t_concrete", "t_sand", "t_rock_floor", "t_dirtfloor", "t_water_sh", "t_pit", "t_pit_shallow", "t_wall", "t_wall_wood", "t_window_frame", "t_door_frame", "t_rock", "t_tree", "t_trunk", "t_fence_post", "t_chainfence_posts", "t_window", "t_door_c", "t_wall_half", "t_dirtmound", "t_stump"]
	var m := MapData.new()
	m.setup(grounds.size() * 3 + 2, 5, 20)
	for i in m.ter.size():
		m.ter[i] = Content.tidx("t_dirt")
	for i in grounds.size():
		if Content.tidx(grounds[i]) >= 0:
			m.set_ter(Vector2i(1 + i * 3, 2), grounds[i])
			m.set_ter(Vector2i(1 + i * 3, 1), "t_wall")
	for g in bg:
		var first: Dictionary = Content.constructions[bg[g][0]]
		var cat := str(first.get("category", ""))
		var where: PackedStringArray = []
		for i in grounds.size():
			if not Construction.plan(m, Vector2i(1 + i * 3, 2), g).is_empty():
				where.append(grounds[i])
		var specials := {}
		var pres := {}
		for id in bg[g]:
			var con: Dictionary = Content.constructions[id]
			specials["%s/%s" % [con.get("pre_special", ""), con.get("post_special", "")]] = true
			pres[str(con.get("pre_terrain", con.get("pre_furniture", con.get("pre_flags", "any"))))] = true
		var status := "MENU" if in_menu.has(g) else "HIDDEN"
		if in_menu.has(g) and where.is_empty():
			status = "MENU_UNPLACEABLE"
		lines.append("%s\t%s\t%s\tspecials=%s\tpre=%s\tplaceable_on=%s\tresult=%s" % [status, g, cat, ",".join(PackedStringArray(specials.keys())), ",".join(PackedStringArray(pres.keys())).substr(0, 60), ",".join(where).substr(0, 80), str(in_menu.get(g, {}).get("result", ""))])
	lines.sort()
	save("constructions", lines)
	# every terrain / furniture in the data that can be built: can it be removed again?
	var out: Array = []
	var m2 := MapData.new()
	m2.setup(5, 5, 20)
	for i in m2.ter.size():
		m2.ter[i] = Content.tidx("t_dirt")
	var buildable := {}
	for cid in Content.constructions:
		var con: Dictionary = Content.constructions[cid]
		for k in ["post_terrain", "post_furniture"]:
			if con.has(k):
				buildable[str(con[k])] = cid
	for id in buildable:
		var is_f: bool = Content.fidx(id) > 0 and Content.furniture.has(id)
		if not is_f and Content.tidx(id) < 0:
			out.append("UNKNOWN_RESULT\t%s\t%s" % [id, buildable[id]])
			continue
		var c := Vector2i(2, 2)
		m2.set_furn(c, "")
		m2.set_ter(c, "t_dirt")
		if is_f:
			m2.set_furn(c, id)
		else:
			m2.set_ter(c, id)
		var plan: Dictionary = Construction.demolish_plan(m2, c)
		var info: Dictionary = m2.fi(c) if is_f else m2.ti(c)
		var solid: bool = is_f or int(info.get("move_cost", 2)) == 0
		var bl: Array = _blockers(plan.con) if plan.get("mode", "") == "deconstruct" else []
		if plan.is_empty() and (solid or info.deconstruct != null):
			out.append("NO_REMOVE\t%s\t%s\tdecon=%s bash=%s" % [id, buildable[id], info.deconstruct != null, info.bash != null])
		elif not bl.is_empty():
			out.append("REMOVE_BLOCKED\t%s\t%s" % [id, "; ".join(PackedStringArray(bl))])
		elif plan.get("mode", "") == "smash" and solid:
			out.append("SMASH_ONLY\t%s\t%s" % [id, buildable[id]])
	out.sort()
	save("buildable_removal", out)
