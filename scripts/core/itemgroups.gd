## Rolls CBN item groups (distribution / collection, inline or by id) and
## inline item lists such as bash and deconstruct results.
## An item instance is {"id": String, "n": int} plus "ammo"/"loaded" for guns.
extends RefCounted

const Supplies = preload("res://scripts/game/supplies.gd")
const Power = preload("res://scripts/game/power.gd")


static var trace = null   # audits: set to {} to record every top-level roll


static func roll(ref, rng: RandomNumberGenerator, depth: int = 0) -> Array:
	if trace != null and depth == 0:
		trace[ref if typeof(ref) == TYPE_STRING else JSON.stringify(ref)] = ref
	var got := _roll(ref, rng, depth)
	if depth == 0:
		_finish(got, rng)
	return got


## Spawned liquids come in their CBN default container; spawned food has
## been lying there since the Cataclysm.
static func _finish(out: Array, rng: RandomNumberGenerator, container: String = "") -> void:
	# CBN's "null" item is nothing at all
	for it in out.duplicate():
		if str(it.get("id", "")) == "null":
			out.erase(it)
	var extra: Array = []
	for it in out.duplicate():
		if Supplies.is_liquid(it.id) and not it.has("liquid"):
			# in its container: full ones, and one with the rest
			out.erase(it)
			var cid: String = container if container != "" else str(Content.item(it.id).get("container", "bottle_plastic"))
			if not Content.items.has(cid) or Supplies.per_container(cid, it.id) <= 0:
				cid = "bottle_plastic"
			var per: int = Supplies.per_container(cid, it.id)
			if per <= 0 or not Content.items.has(cid):
				continue
			var age: float = Supplies.found_age(it.id, rng) if Supplies.spoils_s(it.id) > 0.0 else 0.0
			var full: int = int(it.n) / per
			var rest: int = int(it.n) % per
			for k in [[full, per], [1 if rest > 0 else 0, rest]]:
				if int(k[0]) <= 0:
					continue
				var held := {"id": str(it.id), "n": int(k[1])}
				if age > 0.0:
					held["age"] = age
				extra.append({"id": cid, "n": int(k[0]), "liquid": held})
		elif Supplies.spoils_s(it.id) > 0.0:
			it["age"] = Supplies.found_age(it.id, rng)
	out.append_array(extra)
	# food that rotted where it lay is gone (and a drink gone off, from its bottle)
	for it in out.duplicate():
		if Supplies.is_rotten(it):
			out.erase(it)
		elif not Supplies.contents(it).is_empty() and Supplies.is_rotten(Supplies.contents(it)):
			it.erase("liquid")


static func _roll(ref, rng: RandomNumberGenerator, depth: int = 0) -> Array:
	var out: Array = []
	if depth > 16 or ref == null:
		return out
	match typeof(ref):
		TYPE_STRING:
			var g: Dictionary = Content.item_groups.get(ref, {})
			if g.is_empty():
				if Content.items.has(ref):
					out.append(make(ref, 1))
				else:
					Content.warn("item group missing: " + ref)
				return out
			return _roll_group(g, rng, depth)
		TYPE_DICTIONARY:
			if ref.has("subtype") or ref.has("entries") or ref.has("items") or ref.has("groups"):
				return _roll_group(ref, rng, depth)
			return _roll_entry(ref, rng, depth, {})
		TYPE_ARRAY:
			# Inline list (bash/deconstruct "items"): a collection.
			for e in ref:
				out.append_array(_roll_collection_entry(e, rng, depth, {}))
	return out


static func make(id: String, count: int, charges: int = -1) -> Dictionary:
	if Content.is_charged(id):
		var n := charges if charges >= 0 else Content.default_charges(id) * count
		return {"id": id, "n": n}
	var inst := {"id": id, "n": count}
	if Content.is_gun(id):
		inst["loaded"] = 0
		inst["ammo"] = ""
	elif count == 1:
		Power.init_instance(inst)   # (a battery tool with nothing in it, a flat cell)
		# a tool with charges of its own that it doesn't reload (the base
		# game's spray can): made full, as CBN makes it
		var o := Content.item(id)
		if not inst.has("loaded") and str(o.get("type", "")) == "TOOL" and int(o.get("initial_charges", 0)) > 0:
			inst["loaded"] = int(o.initial_charges)
	return inst


static func _entries(g: Dictionary) -> Array:
	var es: Array = []
	for e in g.get("entries", []):
		es.append(e)
	for e in g.get("items", []):
		if typeof(e) == TYPE_STRING:
			es.append({"item": e})
		elif typeof(e) == TYPE_ARRAY and e.size() >= 1:
			es.append({"item": e[0], "prob": e[1] if e.size() > 1 else 100})
		else:
			es.append(e)
	for e in g.get("groups", []):
		if typeof(e) == TYPE_STRING:
			es.append({"group": e})
		elif typeof(e) == TYPE_ARRAY and e.size() >= 1:
			es.append({"group": e[0], "prob": e[1] if e.size() > 1 else 100})
		else:
			es.append(e)
	return es


static func _roll_group(g: Dictionary, rng: RandomNumberGenerator, depth: int) -> Array:
	var es := _entries(g)
	var sub: String = g.get("subtype", "old")
	var mods := {"ammo": int(g.get("ammo", 0)), "magazine": int(g.get("magazine", 0))}
	var out: Array = []
	if sub == "collection":
		for e in es:
			out.append_array(_roll_collection_entry(e, rng, depth, mods))
	else:
		var total := 0.0
		for e in es:
			total += _prob(e)
		if total <= 0.0:
			return out
		var r := rng.randf() * total
		for e in es:
			r -= _prob(e)
			if r <= 0.0:
				out.append_array(_roll_entry(e, rng, depth, mods))
				break
	return out


static func _prob(e) -> float:
	if typeof(e) == TYPE_DICTIONARY:
		return float(e.get("prob", 100))
	return 100.0


static func _roll_collection_entry(e, rng: RandomNumberGenerator, depth: int, mods: Dictionary) -> Array:
	if rng.randf() * 100.0 >= _prob(e):
		return []
	return _roll_entry(e, rng, depth, mods)


static func _range(e: Dictionary, key: String, default_v: int, rng: RandomNumberGenerator) -> int:
	if e.has(key):
		var v = e[key]
		if typeof(v) == TYPE_ARRAY:
			return rng.randi_range(int(v[0]), int(v[v.size() - 1]))
		return int(v)
	if e.has(key + "-min") or e.has(key + "-max"):
		return rng.randi_range(int(e.get(key + "-min", default_v)), int(e.get(key + "-max", e.get(key + "-min", default_v))))
	return default_v


static func _roll_entry(e, rng: RandomNumberGenerator, depth: int, mods: Dictionary) -> Array:
	var out: Array = []
	if typeof(e) == TYPE_STRING:
		return roll(e, rng, depth + 1)
	if typeof(e) == TYPE_ARRAY:
		return roll(e[0] if e.size() > 0 else null, rng, depth + 1)
	if typeof(e) != TYPE_DICTIONARY:
		return out
	var count := _range(e, "count", 1, rng)
	if e.has("item"):
		var id := str(e.item)
		if not Content.items.has(id):
			Content.warn("item missing in group: " + id)
			return out
		var charges := _range(e, "charges", -1, rng)
		# a battery cell in a tool (CBN: {"item": cell, "ammo-item": "battery",
		# "container-item": tool}): the tool, with the cell in it
		var cont := str(e.get("container-item", ""))
		if Power.is_cell(id) and Content.items.has(cont) and Power.powered(cont):
			for i in count:
				var tool := make(cont, 1)
				var cell := make(id, 1)
				cell["loaded"] = charges if charges >= 0 else Power.capacity(cell)
				Power.put_cell(tool, cell)
				out.append(tool)
			return out
		if Content.is_charged(id):
			if charges < 0:
				charges = Content.default_charges(id)
			if charges > 0:
				out.append(make(id, 1, charges * count))
		else:
			for i in count:
				var inst := make(id, 1)
				if Content.is_gun(id) and inst.has("loaded") and rng.randi_range(0, 99) < int(mods.get("ammo", 0)):
					_load_gun(inst)
				elif inst.has("loaded") and not Content.is_gun(id):
					Power.init_found(inst, rng)   # tools found now and then with a charged cell in
				out.append(inst)
	elif e.has("group"):
		for i in count:
			out.append_array(roll(str(e.group), rng, depth + 1))
	elif e.has("distribution"):
		for i in count:
			out.append_array(_roll_group({"subtype": "distribution", "entries": e.distribution}, rng, depth + 1))
	elif e.has("collection"):
		for i in count:
			out.append_array(_roll_group({"subtype": "collection", "entries": e.collection}, rng, depth + 1))
	return _merge(out)


static func _load_gun(inst: Dictionary) -> void:
	var gi := Content.gun_info(inst.id)
	for t in gi.ammo_types:
		var at: Dictionary = Content.ammo_types.get(t, {})
		var def := str(at.get("default", ""))
		if def != "" and Content.items.has(def):
			inst.ammo = def
			inst.loaded = gi.capacity
			return


## Merges stacks of the same stackable item.
static func _merge(arr: Array) -> Array:
	var out: Array = []
	for it in arr:
		var merged := false
		if not it.has("loaded"):
			for o in out:
				if o.id == it.id and not o.has("loaded") and str(o.get("liquid", {})) == str(it.get("liquid", {})):
					o.n += it.n
					merged = true
					break
		if not merged:
			out.append(it)
	return out
