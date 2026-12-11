## BN-style search filters.
##
## Recipes (crafting menu) and constructions (building menu): terms separated
## by commas must all match; "-" in front of a term negates it.
##   plain   result name          c:  component        t:  tool (item or quality)
##   q:      required quality     s:  skill used/required   p: primary skill
##   Q:      quality of result    d:  result description    l:  difficulty (l:3, l:2-4)
##
## Items (storage tab): terms separated by commas, any may match; "-" excludes.
##   plain   name                 c:  category         m:  material
##   q:      tool quality         f:  flag             d:  description
##   s:      skill (books / gun skill)
extends RefCounted

const Req = preload("res://scripts/core/requirements.gd")
const ITEM_HELP := "Name, or:\nc: category   m: material   q: tool quality\nf: flag   d: description   s: skill\nCommas mean \"or\", -term excludes."   # tr
const RECIPE_HELP := "Name, or:\nc: component   t: tool   q: quality   s: skill   p: primary skill\nQ: result quality   d: description   l: difficulty (l:2-4)\nCommas mean \"or\", -term excludes."   # tr
const BUILD_HELP := "Name, or:\nc: component   t: tool or quality   s: skill\nCommas mean \"or\", -term excludes."   # tr

static var _req_cache := {}


static func req_of(obj_id: String, obj: Dictionary) -> Dictionary:
	if not _req_cache.has(obj_id):
		_req_cache[obj_id] = Req.resolve(obj)
	return _req_cache[obj_id]


static func _terms(q: String) -> Array:
	var out: Array = []
	for t in q.split(","):
		t = t.strip_edges()
		if t == "":
			continue
		var neg := t.begins_with("-")
		if neg:
			t = t.substr(1)
		var pre := ""
		if t.length() > 2 and t[1] == ":":
			pre = t[0]
			t = t.substr(2)
		out.append([pre, t.strip_edges() if pre == "Q" else t.strip_edges().to_lower(), neg])
	return out


static func _skill_names(id: String) -> String:
	return (id + " " + Content.tr_name(Content.skills.get(id, {}).get("name", id))).to_lower()


static var _exact_q := {}


## A term that is exactly a quality's name or id matches only that quality
## ("Q:cutting" doesn't also find fine cutting); otherwise any that contain it.
static func _item_has_quality(id: String, q: String) -> bool:
	var ql := q.to_lower().strip_edges()
	if not _exact_q.has(ql):
		var ex := ""
		for qid in Content.qualities:
			if str(qid).to_lower() == ql or Req.quality_name(str(qid)).to_lower() == ql:
				ex = str(qid)
				break
		_exact_q[ql] = ex
	var exact: String = _exact_q[ql]
	for qd in Content.item(id).get("qualities", []):
		if typeof(qd) == TYPE_ARRAY and qd.size() > 0:
			var qid := str(qd[0])
			if exact != "":
				if qid == exact:
					return true
			elif qid.to_lower().contains(ql) or Req.quality_name(qid).to_lower().contains(ql):
				return true
	return false


# ------------------------------------------------------------- recipes

static func recipe_matches(rid: String, query: String, display_name: String) -> bool:
	var r: Dictionary = Content.recipes[rid]
	for term in _terms(query):
		var ok := _recipe_term(rid, r, term[0], term[1], display_name)
		if ok == term[2]:
			return false
	return true


static func _recipe_term(rid: String, r: Dictionary, pre: String, t: String, display_name: String) -> bool:
	var result := str(r.get("result", ""))
	match pre:
		"":
			return display_name.to_lower().contains(t)
		"c":
			return _req_components_match(req_of("r:" + rid, r), t)
		"t":
			return _req_tools_match(req_of("r:" + rid, r), t)
		"q":
			for g in req_of("r:" + rid, r).qualities:
				for qd in g:
					if str(qd.id).to_lower().contains(t) or Req.quality_name(qd.id).to_lower().contains(t):
						return true
			return false
		"s":
			if _skill_names(str(r.get("skill_used", ""))).contains(t):
				return true
			var sr = r.get("skills_required", [])
			if typeof(sr) == TYPE_ARRAY and sr.size() > 0 and typeof(sr[0]) == TYPE_STRING:
				sr = [sr]
			for x in sr:
				if typeof(x) == TYPE_ARRAY and x.size() > 0 and _skill_names(str(x[0])).contains(t):
					return true
			return false
		"p":
			return _skill_names(str(r.get("skill_used", ""))).contains(t)
		"Q":
			return _item_has_quality(result, t)
		"d":
			return Content.tr_name(Content.item(result).get("description", "")).to_lower().contains(t)
		"l":
			return _num_in(int(r.get("difficulty", 0)), t)
	return display_name.to_lower().contains(t)


static func _num_in(v: int, t: String) -> bool:
	if t.contains("-"):
		var p := t.split("-")
		return v >= int(p[0]) and v <= int(p[1])
	return t.is_valid_int() and v == int(t)


static func _req_components_match(req: Dictionary, t: String) -> bool:
	for g in req.components:
		for a in g:
			if str(a[0]).contains(t) or Content.item_name(a[0]).to_lower().contains(t):
				return true
	return false


static func _req_tools_match(req: Dictionary, t: String) -> bool:
	for g in req.tools:
		for a in g:
			if str(a[0]).contains(t) or Content.item_name(a[0]).to_lower().contains(t):
				return true
	for g in req.qualities:
		for qd in g:
			if str(qd.id).to_lower().contains(t) or Req.quality_name(qd.id).to_lower().contains(t):
				return true
	return false


# -------------------------------------------------------- constructions

static func construction_matches(group: String, ids: Array, query: String, display_name: String) -> bool:
	for term in _terms(query):
		var ok := false
		for id in ids:
			var con: Dictionary = Content.constructions[id]
			var req := req_of("k:" + id, con)
			match term[0]:
				"c":
					ok = _req_components_match(req, term[1])
				"t", "q":
					ok = _req_tools_match(req, term[1])
				"s":
					for rs in con.get("required_skills", []):
						if typeof(rs) == TYPE_ARRAY and _skill_names(str(rs[0])).contains(term[1]):
							ok = true
				_:
					ok = display_name.to_lower().contains(term[1]) or group.contains(term[1])
			if ok:
				break
		if ok == term[2]:
			return false
	return true


# ---------------------------------------------------------------- items

static func item_matches(id: String, query: String) -> bool:
	var terms := _terms(query)
	if terms.is_empty():
		return true
	var any_pos := false
	var pos_ok := false
	for term in terms:
		var ok := _item_term(id, term[0], term[1])
		if term[2]:
			if ok:
				return false
		else:
			any_pos = true
			pos_ok = pos_ok or ok
	return pos_ok or not any_pos


static func _item_term(id: String, pre: String, t: String) -> bool:
	var o := Content.item(id)
	match pre:
		"c":
			var c := Content.item_category(id)
			return c.contains(t) or Content.category_name(c).to_lower().contains(t)
		"m":
			var mats = o.get("material", [])
			if typeof(mats) != TYPE_ARRAY:
				mats = [mats]
			for m in mats:
				var mid := str(m.get("type", "")) if typeof(m) == TYPE_DICTIONARY else str(m)
				if mid.contains(t) or Content.tr_name(Content.materials.get(mid, {}).get("name", "")).to_lower().contains(t):
					return true
			return false
		"q":
			return _item_has_quality(id, t)
		"f":
			for f in o.get("flags", []):
				if str(f).to_lower().contains(t):
					return true
			return false
		"d":
			return Content.tr_name(o.get("description", "")).to_lower().contains(t)
		"s":
			return _skill_names(str(o.get("skill", ""))).contains(t) if o.has("skill") else false
	return Content.item_name(id).to_lower().contains(t) or id.contains(t)
