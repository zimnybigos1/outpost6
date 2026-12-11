## Which items can be obtained, and how: the start, raid loot, tiles you can
## take apart or harvest, mining, digging, zombies, disassembly, crafting.
extends Node
const Locations = preload("res://scripts/game/locations.gd")
const ExpMap = preload("res://scripts/world/expedition_map.gd")
const MapData = preload("res://scripts/world/map_data.gd")
const IG = preload("res://scripts/core/itemgroups.gd")
const Req = preload("res://scripts/core/requirements.gd")
const Construction = preload("res://scripts/game/construction.gd")
const Disassembly = preload("res://scripts/game/disassembly.gd")
const Supplies = preload("res://scripts/game/supplies.gd")

var have := {}        # item id -> where it first came from
var tiles := {}       # ter/furn id -> true (seen on a map)
var pseudo := {}      # pseudo tool ids available from furniture
var _seen_groups := {}


func add(id: String, why: String) -> bool:
	if id == "" or have.has(id) or not Content.items.has(id):
		return false
	have[id] = why
	return true


## Every item a group (or inline list / entry) can give.
func expand(ref, why: String, depth := 0) -> void:
	if depth > 30:
		return
	match typeof(ref):
		TYPE_STRING:
			if Content.item_groups.has(ref):
				if _seen_groups.has(ref):
					return
				_seen_groups[ref] = true
				expand(Content.item_groups[ref], why, depth + 1)
			else:
				add(ref, why)
		TYPE_ARRAY:
			for e in ref:
				expand(e, why, depth + 1)
		TYPE_DICTIONARY:
			for e in IG._entries(ref):
				expand(e, why, depth + 1)
			for k in ["item", "group", "drop", "container-item", "ammo-item"]:
				if ref.has(k) and typeof(ref[k]) == TYPE_STRING:
					expand(ref[k], why, depth + 1)
			for k in ["distribution", "collection"]:
				if ref.has(k):
					expand(ref[k], why, depth + 1)


func _tiles_of(map) -> void:
	for i in map.ter.size():
		tiles[Content.ter_list[map.ter[i]]] = true
		if map.furn[i] != 0:
			tiles[Content.furn_list[map.furn[i]]] = true


func _tile_sources(id: String) -> void:
	var raw: Dictionary = Content.terrain.get(id, Content.furniture.get(id, {}))
	for k in ["bash", "deconstruct"]:
		var b = raw.get(k, null)
		if typeof(b) == TYPE_DICTIONARY and b.has("items"):
			expand(b.items, k + " " + id)
	for hs in Content.as_array(raw.get("harvest_by_season", [])):
		if typeof(hs) == TYPE_DICTIONARY:
			expand(Content.as_array(hs.get("entries", [])), "harvest " + id)
	var dr = raw.get("digging_results", null)
	if dr != null:
		expand(dr, "digging " + id)
	for p in Content.as_array(raw.get("crafting_pseudo_item", [])):
		pseudo[str(p)] = true


func q_ok(qid: String, level: int) -> bool:
	for id in have:
		if int(Content.item_qualities(id).get(qid, -99)) >= level:
			return true
	for id in pseudo:
		if int(Content.item_qualities(id).get(qid, -99)) >= level:
			return true
	return false


## Empty if `req` (a resolved requirement) can be met, else what's missing.
func missing(r: Dictionary) -> Array:
	var out: Array = []
	for g in r.components:
		if not g.any(func(e): return have.has(str(e[0]))):
			out.append("item:" + str(g.map(func(e): return str(e[0])).slice(0, 3)))
	for g in r.tools:
		if not g.any(func(e): return have.has(str(e[0])) or pseudo.has(str(e[0]))):
			out.append("tool:" + str(g.map(func(e): return str(e[0])).slice(0, 3)))
	for g in r.qualities:
		if not g.any(func(q): return q_ok(str(q.id), int(q.level))):
			out.append("quality:" + str(g.map(func(q): return "%s %d" % [q.id, q.level])))
	return out


func run(main) -> void:
	var w = main.world
	# start: the map and the kits
	for i in w.map.items:
		for it in w.map.items[i]:
			add(it.id, "start")
	for s in w.survivors:
		for it in s.inventory:
			add(it.id, "kit")
	_tiles_of(w.map)
	# raid maps: record every item group their mapgen rolls
	IG.trace = {}
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for loc in Locations.candidates():
		var m := MapData.new()
		var p := ExpMap.plan(loc, rng)
		m.setup(p.size.x, p.size.y, 20, int(p.get("zmin", 0)), int(p.get("zmax", 0)))
		ExpMap.build(m, p, rng)
		_tiles_of(m)
	var refs: Dictionary = IG.trace
	IG.trace = null
	for k in refs:
		expand(refs[k], "raid loot")
	var after_loot := have.size()
	for t in tiles:
		_tile_sources(t)
	# fixed sources
	for id in ["water", "salt_water", "rock", "sharp_rock", "material_soil", "log", "stick", "splinter"]:
		add(id, "world")
	for k in ["forage_spring", "forage_summer", "forage_autumn", "forage_winter", "trash_forest"]:
		expand(k, "forage")
	var ct: Dictionary = Content.balance().get("chop_tree", {})
	expand(ct.get("items", [{"item": "log", "count": 3}]), "chop")
	for mid in Content.monsters:
		if str(mid).begins_with("mon_zombie") and Content.monsters[mid].has("death_drops"):
			expand(Content.monsters[mid].death_drops, "zombie")
		# butchering: what its harvest gives (not blood or bionics)
		var h: Dictionary = Content.harvests.get(str(Content.monsters[mid].get("harvest", "")), {})
		for e in h.get("entries", []):
			if typeof(e) == TYPE_DICTIONARY and not str(e.get("type", "flesh")) in ["bionic", "bionic_group", "blood"] and Content.items.has(str(e.get("drop", ""))):
				add(str(e.drop), "butcher " + str(mid))
	# buildable furniture gives its pseudo tools (if the build itself is possible: checked below)
	var built := {}
	# fixpoint: crafting, disassembly, processing, constructions
	var changed := true
	var rounds := 0
	while changed and rounds < 30:
		changed = false
		rounds += 1
		for id in have.keys():
			if Disassembly.can(id):
				var dr := Disassembly.recipe_for(id)
				if missing(Req.resolve(dr)).filter(func(x): return not x.begins_with("item:")).is_empty():
					for p in dr._results:
						if add(str(p[0]), "disassemble " + id):
							changed = true
			var ps := Supplies.process_start(id)
			if not ps.is_empty() and add(str(ps.target), "process " + id):
				changed = true
			# farming: a seed grows its fruit and byproducts
			var sd = Content.item(id).get("seed_data", null)
			if typeof(sd) == TYPE_DICTIONARY:
				for fr in [str(sd.get("fruit", ""))] + Content.as_array(sd.get("byproducts", [])).map(func(x): return str(x)):
					if Content.items.has(fr) and add(fr, "grow " + id):
						changed = true
			var dl := Supplies.delayed(id)
			if not dl.is_empty() and add(str(dl.get("target", "")), "process " + id):
				changed = true
		for rid in Content.recipes:
			var rec: Dictionary = Content.recipes[rid]
			var res := str(rec.get("result", ""))
			if res == "" or have.has(res) and not rec.has("byproducts"):
				continue
			if missing(Req.resolve(rec)).is_empty():
				if add(res, "craft " + rid):
					changed = true
				if rec.has("byproducts"):
					var before := have.size()
					expand(rec.byproducts, "byproduct " + rid)
					if have.size() > before:
						changed = true
		for e in Construction.menu_entries():
			if built.has(e.group):
				continue
			for cid in Construction.by_group().get(e.group, []):
				var con: Dictionary = Content.constructions[cid]
				if missing(Req.resolve(con)).is_empty():
					built[e.group] = true
					var pf := str(con.get("post_furniture", con.get("post_terrain", "")))
					for p in Content.as_array(Content.furniture.get(pf, Content.terrain.get(pf, {})).get("crafting_pseudo_item", [])):
						if not pseudo.has(str(p)):
							pseudo[str(p)] = true
							changed = true
					if con.has("byproducts"):
						expand(con.byproducts, "byproduct " + cid)
					break
	print("AUDIT_SUMMARY obtainable=%d (loot+start %d) tiles=%d pseudo=%d rounds=%d" % [have.size(), after_loot, tiles.size(), pseudo.size(), rounds])
	# recipes that can't be made, and what blocks them most
	var blockers := {}
	var dead := 0
	var learnable := 0
	for rid in Content.recipes:
		var rec: Dictionary = Content.recipes[rid]
		if rec.get("never_learn", false) or rec.get("obsolete", false):
			continue
		learnable += 1
		var miss := missing(Req.resolve(rec))
		if miss.is_empty():
			continue
		dead += 1
		for m in miss:
			if not blockers.has(m):
				blockers[m] = []
			blockers[m].append(rid)
	var bk: Array = blockers.keys()
	bk.sort_custom(func(a, b): return blockers[a].size() > blockers[b].size())
	for k in bk.slice(0, 70):
		print("AUDIT_BLOCK %s blocks %d e.g. %s" % [k, blockers[k].size(), str(blockers[k].slice(0, 3))])
	print("AUDIT_RECIPES %d of %d recipes can never be made" % [dead, learnable])
	# recipes only learnable from books that can't be found
	var unlearn := 0
	var _Books = load("res://scripts/game/books.gd")
	for rid in Content.recipes:
		var rec: Dictionary = Content.recipes[rid]
		if rec.get("never_learn", false) or rec.get("obsolete", false):
			continue
		var al = rec.get("autolearn", null)
		var bl = rec.get("book_learn", null)
		if (typeof(al) == TYPE_BOOL and al) or typeof(al) == TYPE_ARRAY or (al == null and bl == null):
			continue
		var books: Array = []
		if typeof(bl) == TYPE_ARRAY:
			for e in bl:
				if typeof(e) == TYPE_ARRAY and not e.is_empty():
					books.append(str(e[0]))
		elif typeof(bl) == TYPE_DICTIONARY:
			books = bl.keys()
		if not books.any(func(b): return have.has(b)):
			unlearn += 1
			if unlearn <= 25:
				print("AUDIT_UNLEARNABLE %s (books %s)" % [rid, str(books.slice(0, 3))])
	print("AUDIT_UNLEARNABLE_TOTAL %d" % unlearn)
	# constructions in the build menu that can't be built
	for e in Construction.menu_entries():
		if not built.has(e.group):
			var why: Array = []
			for cid in Construction.by_group().get(e.group, []):
				why.append_array(missing(Req.resolve(Content.constructions[cid])))
			print("AUDIT_BUILD %s: %s" % [e.group, str(why.slice(0, 4))])
	# use actions on obtainable items
	var acts := {}
	for id in have:
		var ua = Content.item(id).get("use_action", null)
		for a in (ua if typeof(ua) == TYPE_ARRAY else [ua]):
			var t := ""
			if typeof(a) == TYPE_STRING:
				t = str(a)
			elif typeof(a) == TYPE_DICTIONARY:
				t = "{%s}" % str(a.get("type", "?"))
			if t == "":
				continue
			if not acts.has(t):
				acts[t] = []
			acts[t].append(id)
	var ak: Array = acts.keys()
	ak.sort_custom(func(a, b): return acts[a].size() > acts[b].size())
	for k in ak:
		print("AUDIT_USE %s x%d e.g. %s" % [k, acts[k].size(), str(acts[k].slice(0, 4))])
	print("RESULT audit_items")
	get_tree().quit(0)
