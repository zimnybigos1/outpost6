## BN professions: turns a CBN "profession" object into survivor data
## (skills, starting kit, worn clothing). Used by new game and joiners.
extends RefCounted

const ItemGroups = preload("res://scripts/core/itemgroups.gd")
const Power = preload("res://scripts/game/power.gd")

const EXCLUDE := ["debug", "zombie", "unemployed_dlc", "_dlc"]


static func ok(p: Dictionary) -> bool:
	if p.is_empty() or p.has("abstract"):
		return false
	var low := str(p.get("id", "")).to_lower()
	for k in EXCLUDE:
		if low.contains(k):
			return false
	var flags: Array = p.get("flags", [])
	return not flags.has("SCEN_ONLY")


## Eligible professions, sorted by name.
static func list() -> Array:
	var out: Array = Content.professions.values().filter(ok)
	out.sort_custom(func(a, b): return name_of(a, true) < name_of(b, true))
	return out


## The profession's name for a man or a woman (translations have both, told
## apart by the context "profession_male" / "profession_female", as in Cataclysm).
static func name_of(p: Dictionary, male: bool) -> String:
	var n = p.get("name", "Survivor")
	if typeof(n) == TYPE_DICTIONARY and (n.has("male") or n.has("female")):
		n = n.get("male" if male else "female", n.get("male", ""))
	var s := Lang.c(str(n), "profession_male" if male else "profession_female") if typeof(n) == TYPE_STRING else Content.tr_name(n)
	return s if s != "" else str(p.get("id", "Survivor"))


static func desc_of(p: Dictionary, male: bool) -> String:
	var d = p.get("description", "")
	if typeof(d) == TYPE_DICTIONARY and (d.has("male") or d.has("female")):
		d = d.get("male" if male else "female", "")
	return Lang.c(str(d), "profession_male" if male else "profession_female") if typeof(d) == TYPE_STRING else Content.tr_name(d)


static func points(p: Dictionary) -> int:
	return int(p.get("points", 0))


## Survivor data from a profession: name/stats are left to the caller.
static func build(p: Dictionary, male: bool, rng: RandomNumberGenerator) -> Dictionary:
	var skills := {}
	for sk in p.get("skills", []):
		if typeof(sk) == TYPE_DICTIONARY:
			var k := str(sk.get("name", ""))
			if Content.skills.has(k):
				skills[k] = int(sk.get("level", 1))
	var kit: Array = []
	var worn: Array = []
	var items = p.get("items", {})
	var lists: Array = []
	if typeof(items) == TYPE_DICTIONARY:
		lists.append(items.get("both", {}))
		lists.append(items.get("male" if male else "female", {}))
	for l in lists:
		if typeof(l) == TYPE_ARRAY:
			l = {"items": l}
		if typeof(l) != TYPE_DICTIONARY:
			continue
		for id in l.get("items", []):
			_add(str(id), {}, kit, worn)
		for e in l.get("entries", []):
			if typeof(e) != TYPE_DICTIONARY:
				continue
			var cnt := _count(e, rng)
			if e.has("group"):
				for i in cnt:
					for inst in ItemGroups.roll(e.group, rng):
						_add_inst(inst, kit, worn)
				continue
			if e.has("container-item"):
				_add(str(e["container-item"]), {}, kit, worn)
				# (a cell for that tool: it comes in it, charged)
				if e.has("item") and Power.is_cell(str(e.item)) and Power.powered(str(e["container-item"])):
					continue
			if e.has("item"):
				for i in cnt:
					_add(str(e.item), e, kit, worn)
			if e.has("contents-item"):
				var ci = e["contents-item"]
				for id in (ci if typeof(ci) == TYPE_ARRAY else [ci]):
					_add(str(id), {}, kit, worn)
			if e.has("contents-group"):
				for inst in ItemGroups.roll(e["contents-group"], rng):
					_add_inst(inst, kit, worn)
	# a month into the Cataclysm nobody is unarmed: professions without a
	# weapon get an improvised one (o6_scenario.fallback_weapons)
	var armed := false
	for k in kit:
		var o := Content.item(str(k.item))
		if load("res://scripts/actors/survivor.gd").is_real_gun(str(k.item)) or Content.num(o.get("bashing", 0)) + Content.num(o.get("cutting", 0)) >= 8.0:
			armed = true
	if not armed:
		var fb: Array = Content.scenario().get("fallback_weapons", []).filter(func(x): return Content.items.has(str(x)))
		if fb.size() > 0:
			kit.append({"item": str(fb[rng.randi() % fb.size()])})
	# the traits it comes with (CBN profession "traits"), those Outpost 6 has
	# and its mutations (a mutant's), those that do something here or are a look
	var Traits = load("res://scripts/game/traits.gd")
	var Mut = load("res://scripts/game/mutations.gd")
	var pt: Array = []
	for t in Content.as_array(p.get("traits", [])):
		var tid := str(t)
		if Traits.all().has(tid):
			pt.append(tid)
		elif Content.mutations.has(tid) and not Content.mutations[tid].get("starting_trait", false) and not Content.mutations[tid].get("profession", false) \
				and Traits.blacklist_reason(tid) == "" and not Mut.cfg().get("never", {}).has(tid):
			pt.append(tid)
	# its bionics (CBN "CBMs"), those that work here
	var cbms: Array = []
	var Bio = load("res://scripts/game/bionics.gd")
	for b in Content.as_array(p.get("CBMs", [])):
		if Content.bionics.has(str(b)) and Bio.not_working(str(b)) == "":
			cbms.append(str(b))
	return {"profession_id": str(p.get("id", "")), "profession": name_of(p, male), "description": desc_of(p, male),
		"skills": skills, "kit": kit, "worn": worn, "tasks": tasks_for(skills), "prof_traits": pt, "cbms": cbms}


## An entry's "count": a number or a [min, max] range.
static func _count(e: Dictionary, rng: RandomNumberGenerator) -> int:
	var c = e.get("count", 1)
	if typeof(c) == TYPE_ARRAY:
		return rng.randi_range(int(c[0]), int(c[c.size() - 1])) if c.size() > 0 else 1
	return int(c)


static func _add_inst(inst: Dictionary, kit: Array, worn: Array) -> void:
	var e := {}
	if Content.is_charged(inst.id):
		e["charges"] = inst.n
		_add(inst.id, e, kit, worn)
	else:
		for i in int(inst.get("n", 1)):
			_add(inst.id, {}, kit, worn)


static func _add(id: String, e: Dictionary, kit: Array, worn: Array) -> void:
	if not Content.items.has(id):
		return
	var o := Content.item(id)
	if str(o.get("type", "")) == "MAGAZINE" and not Power.is_cell(id):
		_add_mag_ammo(o, kit)   # magazines aren't modelled: their rounds go in the pack
		return
	if o.get("type", "") in ["ARMOR", "TOOL_ARMOR"] and not e.has("charges"):
		worn.append(id)
		return
	var k := {"item": id}
	if e.has("charges") and Content.is_charged(id):
		var ch = e.charges
		k["charges"] = int(ch[0]) if typeof(ch) == TYPE_ARRAY else int(ch)
	if Content.is_gun(id):
		k["loaded"] = e.has("ammo-item") or e.has("charges")
	kit.append(k)


## Starting task priorities from the profession's skills (1 = first).
static func tasks_for(skills: Dictionary) -> Dictionary:
	var t := {"combat": 3, "build": 3, "mechanic": 3, "farm": 3, "craft": 3, "haul": 3}
	if int(skills.get("mechanics", 0)) >= 2:
		t.mechanic = 2
	if int(skills.get("survival", 0)) >= 2:
		t.farm = 2
	var fight: int = int(skills.get("gun", 0)) + int(skills.get("rifle", 0)) + int(skills.get("pistol", 0)) + int(skills.get("melee", 0)) + int(skills.get("shotgun", 0))
	if fight >= 2:
		t.combat = 1
	if int(skills.get("fabrication", 0)) >= 1 or int(skills.get("mechanics", 0)) >= 2:
		t.build = 1
		t.craft = 2
	if int(skills.get("cooking", 0)) + int(skills.get("tailor", 0)) + int(skills.get("electronics", 0)) + int(skills.get("firstaid", 0)) >= 2:
		t.craft = 1
	return t


## A full magazine becomes its rounds (default ammo for its ammo type).
static func _add_mag_ammo(o: Dictionary, kit: Array) -> void:
	var types: Array = Content.as_array(o.get("ammo_type", []))
	var cap := int(Content.num(o.get("capacity", 0)))
	for pd in Content.as_array(o.get("pocket_data", [])):
		if typeof(pd) == TYPE_DICTIONARY and pd.has("ammo_restriction"):
			for t in pd.ammo_restriction:
				types.append(t)
				cap = max(cap, int(Content.num(pd.ammo_restriction[t])))
	for t in types:
		var def := str(Content.ammo_types.get(str(t), {}).get("default", ""))
		if def != "" and Content.items.has(def) and cap > 0:
			kit.append({"item": def, "charges": cap})
			return
