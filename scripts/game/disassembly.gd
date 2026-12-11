## Taking items apart, the Cataclysm way: an item's "uncraft" recipe, or a
## recipe marked "reversible" run backwards (you get its components back,
## except those flagged UNRECOVERABLE, and need its tools, not its consumables).
## recipe_for() returns a recipe-shaped dictionary that the crafting queue can
## run: one of the item as its only component, the parts in "_results".
extends RefCounted

const Req = preload("res://scripts/core/requirements.gd")
const Units = preload("res://scripts/core/units.gd")

static var _cache := {}
static var _rev := {}   # result id -> reversible recipe id


static func can(id: String) -> bool:
	return not recipe_for(id).is_empty()


static func recipe_for(id: String) -> Dictionary:
	if _cache.has(id):
		return _cache[id]
	var out := {}
	var lb: Dictionary = lumber_cfg(id)
	if not lb.is_empty():
		# cut into planks (and the waste into splinters), more with fabrication
		out = {"time": lb.get("time", "20 m"), "skill_used": "fabrication", "difficulty": 0,
			"qualities": lb.get("qualities", []), "tools": [],
			"_results": [[str(lb.get("into", "2x4")), int(lb.get("base", 2))]], "_lumber": lb}
	elif Content.uncrafts.has(id):
		var u: Dictionary = Content.uncrafts[id]
		var r := Req.resolve(u)
		var results: Array = []
		for g in r.components:
			if g.size() > 0:
				results.append([str(g[0][0]), int(g[0][1])])
		out = {"time": u.get("time", "1 m"), "skill_used": str(u.get("skill_used", "fabrication")),
			"difficulty": int(u.get("difficulty", 0)), "qualities": u.get("qualities", []), "tools": u.get("tools", []),
			"_results": results}
	else:
		var rid := _reversible(id)
		if rid != "":
			var rec: Dictionary = Content.recipes[rid]
			var r := Req.resolve(rec)
			var results: Array = []
			for g in r.components:
				if g.size() == 0:
					continue
				var cid := str(g[0][0])
				if Content.as_array(Content.item(cid).get("flags", [])).has("UNRECOVERABLE"):
					continue
				results.append([cid, int(g[0][1])])
			# tools that aren't used up (a hammer, not a torch's fuel)
			var tools: Array = []
			for g in r.tools:
				var keep: Array = []
				for t in g:
					if int(t[1]) <= 0:
						keep.append([t[0], -1])
				if keep.size() == g.size():
					tools.append(keep)
			var rv = rec.get("reversible", true)
			var t = rv.get("time") if typeof(rv) == TYPE_DICTIONARY and rv.has("time") else rec.get("time", "1 m")
			var quals: Array = []
			for g in r.qualities:
				quals.append(g)
			out = {"time": t, "skill_used": str(rec.get("skill_used", "fabrication")),
				"difficulty": max(0, int(rec.get("difficulty", 0)) - 1), "qualities": quals, "tools": tools,
				"_results": results}
	if out.is_empty():
		out = _salvage(id)
	if not out.is_empty():
		if out._results.is_empty():
			out = {}
		else:
			out["result"] = id
			out["components"] = [[[id, 1]]]
			out["dark_craftable"] = false
			out["_disassemble"] = true
	_cache[id] = out
	return out


static var _mat_quals := {}   # material -> [quality ids that can cut it up]


## BN salvage ("cut up"): an item with no recipe to take it apart comes apart
## into what its materials salvage into (cotton into rags, leather into
## patches, steel into scrap): one piece per 250 ml, shared between its
## materials. Needs a tool quality that lists each material.
static func _salvage(id: String) -> Dictionary:
	var o := Content.item(id)
	if o.is_empty() or Content.is_charged(id) or Content.as_array(o.get("flags", [])).has("NO_SALVAGE"):
		return {}
	if str(o.get("type", "")) in ["COMESTIBLE", "AMMO", "BIONIC_ITEM", "PET_ARMOR"] or o.has("contains"):
		return {}
	var mats: Array = Content.as_array(o.get("material", []))
	var count := int(Content.item_volume_ml(id, 1) / 250.0)
	if mats.is_empty() or count < 1:
		return {}
	if _mat_quals.is_empty():
		for q in Content.qualities:
			for m in Content.as_array(Content.qualities[q].get("salvagable_materials", [])):
				if not _mat_quals.has(m):
					_mat_quals[m] = []
				_mat_quals[m].append(q)
	var results: Array = []
	var quals: Array = []
	var each: int = count / mats.size()
	for m in mats:
		var into := str(Content.materials.get(str(m), {}).get("salvaged_into", ""))
		if into == "" or into == id or not Content.items.has(into) or not _mat_quals.has(str(m)):
			return {}
		if each > 0:
			results.append([into, each * (Content.default_charges(into) if Content.is_charged(into) else 1)])
		var alts: Array = _mat_quals[str(m)].map(func(q): return {"id": q, "level": 1})
		if not quals.any(func(g): return str(g) == str(alts)):
			quals.append(alts)
	if results.is_empty():
		return {}
	return {"time": "%d s" % max(60, count * 20), "skill_used": "fabrication", "difficulty": 0, "qualities": quals, "tools": [],
		"_results": results, "_salvage": true}


## True if the item is cut up for its materials rather than taken apart.
## The Outpost 6 "lumber" rule for this item (a log: into planks), or {}.
static func lumber_cfg(id: String) -> Dictionary:
	var c = Content.balance().get("lumber", {}).get(id, {})
	return c if typeof(c) == TYPE_DICTIONARY else {}


## What cutting one up gives this survivor: [[id, n], ...].
static func lumber_roll(lb: Dictionary, fabrication: float) -> Array:
	var mx := int(lb.get("max", 10))
	var planks: int = clampi(roundi(randfn(float(lb.get("base", 2)) + fabrication, 1.0)), 1, mx)
	var wasted: int = mx - planks
	var out: Array = [[str(lb.get("into", "2x4")), planks]]
	if wasted > 0 and str(lb.get("scrap", "")) != "":
		out.append([str(lb.scrap), randi_range(wasted, wasted * 3)])
	return out


static func is_salvage(id: String) -> bool:
	return recipe_for(id).get("_salvage", false)


static func _reversible(id: String) -> String:
	if _rev.is_empty():
		for rid in Content.recipes:
			var rec: Dictionary = Content.recipes[rid]
			var rv = rec.get("reversible", false)
			if (typeof(rv) == TYPE_BOOL and rv) or typeof(rv) == TYPE_DICTIONARY:
				var res := str(rec.get("result", ""))
				if res != "" and not _rev.has(res):
					_rev[res] = rid
		_rev["__built"] = ""
	return str(_rev.get(id, ""))


## "2 nails, 1 plank" for the inspect screen.
static func results_text(id: String) -> String:
	var r := recipe_for(id)
	var parts: PackedStringArray = []
	if r.has("_lumber"):
		var lb: Dictionary = r._lumber
		return Lang.t("%d+ %s (more with fabrication), %s") % [int(lb.get("base", 2)), Content.item_name(str(lb.get("into", "2x4")), 2), Content.item_name(str(lb.get("scrap", "splinter")), 2)]
	for p in r.get("_results", []):
		parts.append("%d %s" % [p[1], Content.item_name(p[0], p[1])])
	return ", ".join(parts)


## Tools, skill and time, for the inspect screen.
static func needs_text(id: String) -> String:
	var r := recipe_for(id)
	if r.is_empty():
		return ""
	var res := Req.resolve(r)
	var parts: PackedStringArray = []
	for g in res.qualities:
		var alts: PackedStringArray = []
		for q in g:
			alts.append("%s %d" % [Content.tr_name(Content.qualities.get(q.id, {}).get("name", q.id)), q.level])
		parts.append(Lang.t(" or ").join(alts))
	for g in res.tools:
		var alts: PackedStringArray = []
		for t in g:
			alts.append(Content.item_name(t[0]))
		parts.append(Lang.t(" or ").join(alts))
	var sk := str(r.get("skill_used", ""))
	var lvl := int(r.get("difficulty", 0))
	if sk != "" and lvl > 0:
		parts.append("%s %d" % [Content.tr_name(Content.skills.get(sk, {}).get("name", sk)), lvl])
	var secs: float = Units.time_s(r.get("time", "1 m"), 0.01)
	parts.append(Lang.t("%d min") % max(1, int(round(secs / 60.0))) if secs < 5400.0 else "%.1f h" % (secs / 3600.0))
	return ", ".join(parts)
