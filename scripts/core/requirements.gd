## Normalises CBN requirement data (recipes, constructions, "requirement"
## objects) into {components, tools, qualities}, expanding "using" and LIST.
##   components: [ [ [item_id, count], ... alternatives ], ... groups ]
##   tools:      [ [ [item_id, charges], ... ], ... ]
##   qualities:  [ [ {id, level}, ... ], ... ]
extends RefCounted


static func resolve(obj: Dictionary, mult: int = 1, depth: int = 0) -> Dictionary:
	var out := {"components": [], "tools": [], "qualities": []}
	if depth > 8:
		return out
	for g in obj.get("components", []):
		if typeof(g) != TYPE_ARRAY:
			continue
		var alts: Array = []
		for alt in g:
			_expand_alt(alt, mult, alts, depth)
		if not alts.is_empty():
			out.components.append(alts)
	for g in obj.get("tools", []):
		if typeof(g) != TYPE_ARRAY:
			continue
		var alts: Array = []
		for alt in g:
			if typeof(alt) == TYPE_ARRAY and alt.size() >= 1:
				if alt.size() >= 3 and str(alt[2]) == "LIST":
					var req: Dictionary = Content.requirements.get(str(alt[0]), {})
					for tg in req.get("tools", []):
						for t in tg:
							if typeof(t) == TYPE_ARRAY:
								alts.append([str(t[0]), int(t[1]) if t.size() > 1 else -1])
				else:
					alts.append([str(alt[0]), int(alt[1]) if alt.size() > 1 else -1])
			elif typeof(alt) == TYPE_STRING:
				alts.append([alt, -1])
		if not alts.is_empty():
			# items that stand in for a listed tool (CBN "sub": an oven or a
			# mess kit for a hotplate, a bone needle for a sewing kit)
			for a in alts.duplicate():
				for sid in tool_subs(str(a[0])):
					if not alts.any(func(x): return x[0] == sid):
						alts.append([sid, a[1], "sub"])
			out.tools.append(alts)
	for g in obj.get("qualities", []):
		if typeof(g) == TYPE_DICTIONARY:
			out.qualities.append([{"id": str(g.get("id", "")), "level": int(g.get("level", 1))}])
		elif typeof(g) == TYPE_ARRAY:
			var alts: Array = []
			for q in g:
				if typeof(q) == TYPE_DICTIONARY:
					alts.append({"id": str(q.get("id", "")), "level": int(q.get("level", 1))})
			if not alts.is_empty():
				out.qualities.append(alts)
	var using = obj.get("using", [])
	if typeof(using) == TYPE_STRING:
		using = [[using, 1]]
	for u in using:
		var rid := ""
		var n := 1
		if typeof(u) == TYPE_ARRAY and u.size() > 0:
			rid = str(u[0])
			n = int(u[1]) if u.size() > 1 else 1
		elif typeof(u) == TYPE_STRING:
			rid = u
		var req: Dictionary = Content.requirements.get(rid, {})
		if req.is_empty():
			Content.warn("requirement missing: " + rid)
			continue
		var sub := resolve(req, mult * n, depth + 1)
		out.components.append_array(sub.components)
		out.tools.append_array(sub.tools)
		out.qualities.append_array(sub.qualities)
	return out


static var _subs := {}
static var _subs_n := -1


## Items whose "sub" names `id`: they do its job as a tool.
static func tool_subs(id: String) -> Array:
	if _subs_n != Content.items.size():
		_subs.clear()
		_subs_n = Content.items.size()
		for iid in Content.items:
			var sb := str(Content.items[iid].get("sub", ""))
			if sb != "":
				if not _subs.has(sb):
					_subs[sb] = []
				_subs[sb].append(iid)
	return _subs.get(id, [])


static func _expand_alt(alt, mult: int, into: Array, depth: int) -> void:
	if typeof(alt) != TYPE_ARRAY or alt.size() < 1:
		return
	var id := str(alt[0])
	var n := int(alt[1]) if alt.size() > 1 else 1
	if alt.size() >= 3 and str(alt[2]) == "LIST":
		var req: Dictionary = Content.requirements.get(id, {})
		if req.is_empty() or depth > 8:
			Content.warn("LIST requirement missing: " + id)
			return
		for g in req.get("components", []):
			for a in g:
				_expand_alt(a, mult * n, into, depth + 1)
		return
	if not Content.items.has(id):
		return
	for e in into:
		if e[0] == id:
			return
	into.append([id, n * mult])


## Short text, e.g. "10 plank, 20 nail · HAMMER 2".
static func describe(req: Dictionary) -> String:
	var parts: PackedStringArray = []
	for g in req.components:
		var alts: PackedStringArray = []
		for a in g:
			alts.append("%d %s" % [a[1], Content.item_name(a[0], a[1])])
		parts.append(Lang.t(" or ").join(alts))
	for g in req.qualities:
		var alts: PackedStringArray = []
		for q in g:
			alts.append("%s %d" % [quality_name(q.id), q.level])
		parts.append(Lang.t(" or ").join(alts))
	for g in req.tools:
		var alts: PackedStringArray = []
		for t in g:
			if t.size() < 3:
				alts.append(Content.item_name(t[0]))
		parts.append(Lang.t(" or ").join(alts))
	return ", ".join(parts)


static func quality_name(id: String) -> String:
	var q: Dictionary = Content.qualities.get(id, {})
	return Content.tr_name(q.get("name", id)) if not q.is_empty() else id


static var _fuelled := {}


## Furniture tools that burn fuel (a charcoal forge, kiln or smoker): the
## pseudo item id -> its fuel item. Recipes use it up like a component.
static func fuelled() -> Dictionary:
	if _fuelled.is_empty():
		for fid in Content.furniture:
			for p in Content.as_array(Content.furniture[fid].get("crafting_pseudo_item", [])):
				var ammo = Content.item(str(p)).get("ammo", null)
				if typeof(ammo) == TYPE_ARRAY and ammo.size() > 0:
					ammo = ammo[0]
				if typeof(ammo) == TYPE_STRING and Content.items.has(str(ammo)):
					_fuelled[str(p)] = str(ammo)
		_fuelled["__done"] = ""
	return _fuelled
