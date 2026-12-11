## Liquids, water and spoilage.
##
## Liquids (CBN `phase: liquid`) on a tile must fit in watertight containers
## there (`contains` of bottles, jugs, jerrycans, buckets...) or in a tank /
## keg (LIQUIDCONT furniture, `keg_capacity` x 250 ml). Taking liquid takes
## the containers holding it along; whatever doesn't fit spills.
##
## Water sources (pumps, rivers) give untreated CBN `water`: drinking it can
## give food poisoning; boiling it (the CBN recipe, at a fire) makes
## `water_clean`. Tanks and kegs standing outside collect rain as clean water.
##
## Food with `spoils_in` rots: age grows with time, faster when warm, not at
## all below 0 °C. Rotten food gives food poisoning and is left alone by the
## AI. Food found in the ruins has aged since the Cataclysm began.
extends RefCounted

const Units = preload("res://scripts/core/units.gd")
const Spawns = preload("res://scripts/game/spawns.gd")
const DIRTY := "water"
const CLEAN := "water_clean"

static var _liquid := {}
static var _cont := {}
static var _spoil := {}


static func is_liquid(id: String) -> bool:
	if not _liquid.has(id):
		_liquid[id] = str(Content.item(id).get("phase", "")) == "liquid"
	return _liquid[id]


## Liquid a container item holds when full (0 if it isn't a watertight container).
static func container_ml(id: String) -> float:
	if not _cont.has(id):
		var o := Content.item(id)
		_cont[id] = Units.volume_ml(o.get("contains", "0 ml")) if o.has("contains") and o.get("watertight", false) else 0.0
	return _cont[id]


static func tank_ml(map, c: Vector2i) -> float:
	if not map.has_furn(c):
		return 0.0
	var f: Dictionary = Content.furniture.get(map.furn_id(c), {})
	if str(f.get("examine_action", "")) in ["fvat_empty", "fvat_full"]:
		return VAT_ML
	if Content.as_array(f.get("flags", [])).has("LIQUIDCONT"):
		if not f.has("keg_capacity") and str(f.get("examine_action", "")) == "toilet":
			return 6000.0   # a cistern: 24 units of water
		return float(f.get("keg_capacity", 0)) * 250.0
	return 0.0


# ------------------------------------------------------------ fermenting
# A fermenting vat holds 50 L like a tank. Anything "brewable" poured in
# turns into its results after the brewing time (CBN brewable.time/results).

const VAT_ML := 50000.0


static func is_vat(map, c: Vector2i) -> bool:
	return map.has_furn(c) and str(Content.furniture.get(map.furn_id(c), {}).get("examine_action", "")) in ["fvat_empty", "fvat_full"]


static func brewable(id: String) -> Dictionary:
	var b = Content.item(id).get("brewable", null)
	return b if typeof(b) == TYPE_DICTIONARY else {}


## Brewing in every vat: `hours` of fermenting.
static func brew_tick(world, hours: float) -> void:
	var map = world.map
	for i in map.items.keys():
		var c: Vector2i = map.cell_of_idx(i)
		if not is_vat(map, c):
			continue
		var arr: Array = map.items[i]
		var brewing := false
		for it in arr.duplicate():
			var b := brewable(it.id)
			if b.is_empty():
				continue
			brewing = true
			it["brew"] = float(it.get("brew", 0.0)) + hours * 3600.0
			if float(it.brew) < Units.time_s(b.get("time", "1 d"), 3600.0):
				continue
			arr.erase(it)
			var n := int(it.n)
			var out: Array = []
			for r in Content.as_array(b.get("results", [])):
				var rid := str(r)
				if not Content.items.has(rid):
					continue
				if is_liquid(rid):
					out.append({"id": rid, "n": n})
				else:
					out.append({"id": rid, "n": max(1, n / 50)})
			for x in out:
				if is_liquid(x.id):
					map.add_item(c, x)
				else:
					var nc: Vector2i = map.adjacent_standable(c, c)
					map.add_item(nc if nc.x >= 0 else c, x)
			Game.note("other", Lang.t("The %s in the fermenting vat is ready: %s.") % [Content.item_name(it.id), ", ".join(PackedStringArray(out.map(func(x): return Content.item_name(x.id))))], Color(0.75, 0.9, 0.7), c)
		brewing = arr.any(func(x): return not brewable(x.id).is_empty())
		var want := "f_fvat_full" if brewing else "f_fvat_empty"
		if Content.fidx(want) >= 0 and map.furn_id(c) != want:
			map.set_furn(c, want)


# ------------------------------------------------- liquids in containers
# A liquid is always in something: a container item holds one liquid,
# {"id": bottle, "n": 2, "liquid": {"id": "water_clean", "n": 2}} being two
# bottles with 2 charges each (a stack's containers all hold the same), or
# a tank / keg / vat (LIQUIDCONT furniture), where it lies on the tile as a
# plain stack of charges. Packs, the ground and vehicle cargo never hold
# loose liquid: what's added there goes into the containers, and what's
# taken out to be used comes out of them. Moving liquid means carrying the
# container it's in, so nothing is spilt by accident.

## What a container instance holds: {} or {"id", "n" (charges each), "age"?}.
static func contents(inst: Dictionary) -> Dictionary:
	var l = inst.get("liquid", null)
	return l if typeof(l) == TYPE_DICTIONARY and int(l.get("n", 0)) > 0 else {}


## Charges of `lid` one container of `cid` holds.
static func per_container(cid: String, lid: String) -> int:
	var cm := container_ml(cid)
	if cm <= 0.0:
		return 0
	return int(floor((cm + 0.5) / max(1.0, Content.item_volume_ml(lid, 1))))


## How many of `id` this instance is: itself, or the liquid in it.
static func units(inst: Dictionary, id: String) -> int:
	if inst.id == id:
		return 1 if inst.has("loaded") else int(inst.n)
	var l := contents(inst)
	if not l.is_empty() and str(l.id) == id:
		return int(l.n) * int(inst.n)
	return 0


## Charges of liquid `lid` in a list of items (in containers, or loose in a tank).
static func liquid_count(arr: Array, lid: String) -> int:
	var n := 0
	for it in arr:
		n += units(it, lid)
	return n


## Charges of `lid` that still fit in the containers of a list.
static func room_charges(arr: Array, lid: String) -> int:
	var n := 0
	for it in arr:
		var per := per_container(it.id, lid)
		if per <= 0 or it.has("loaded"):
			continue
		var l := contents(it)
		if l.is_empty():
			n += per * int(it.n)
		elif str(l.id) == lid:
			n += max(0, per - int(l.n)) * int(it.n)
	return n


## Splits k containers off a stack (into a new stack in the same list).
static func _split(arr: Array, inst: Dictionary, k: int) -> Dictionary:
	if k >= int(inst.n):
		return inst
	var part: Dictionary = inst.duplicate(true)
	part.n = k
	inst.n = int(inst.n) - k
	arr.append(part)
	return part


## Pours n charges of `lid` into the containers of a list (partly filled
## ones first, then the biggest empty ones). Returns what didn't fit.
static func fill(arr: Array, lid: String, n: int, age: float = 0.0) -> int:
	if n <= 0:
		return 0
	# partly filled with the same liquid
	for it in arr.duplicate():
		if n <= 0:
			break
		var l := contents(it)
		if l.is_empty() or str(l.id) != lid:
			continue
		var per := per_container(it.id, lid)
		var room: int = per - int(l.n)
		if room <= 0:
			continue
		var whole: int = mini(int(it.n), n / room)
		if whole > 0:
			var full := _split(arr, it, whole)
			_mix_age(full.liquid, room, age)
			full.liquid.n = per
			n -= room * whole
		if n > 0 and n < room and arr.has(it) and contents(it).size() > 0 and int(contents(it).n) < per:
			var one := _split(arr, it, 1)
			_mix_age(one.liquid, n, age)
			one.liquid.n = int(one.liquid.n) + n
			n = 0
	# empty containers, the biggest first
	var empties: Array = arr.filter(func(it): return per_container(it.id, lid) > 0 and contents(it).is_empty() and not it.has("loaded"))
	empties.sort_custom(func(a, b): return per_container(a.id, lid) > per_container(b.id, lid))
	for it in empties:
		if n <= 0:
			break
		var per := per_container(it.id, lid)
		var whole: int = mini(int(it.n), n / per)
		if whole > 0:
			var full := _split(arr, it, whole)
			full["liquid"] = {"id": lid, "n": per}
			if age > 0.0:
				full.liquid["age"] = age
			n -= per * whole
		if n > 0 and n < per and arr.has(it) and contents(it).is_empty():
			var one := _split(arr, it, 1)
			one["liquid"] = {"id": lid, "n": n}
			if age > 0.0:
				one.liquid["age"] = age
			n = 0
	tidy(arr)
	return n


static func _mix_age(l: Dictionary, add: int, age: float) -> void:
	if age <= 0.0 and not l.has("age"):
		return
	var have := int(l.get("n", 0))
	l["age"] = (float(l.get("age", 0.0)) * have + age * add) / max(1, have + add)


## Takes up to n charges of `lid` out of a list (a tank's loose liquid first,
## then the least full containers, which are left behind empty). Returns
## {"n": charges taken, "age": their age}.
static func drain(arr: Array, lid: String, n: int) -> Dictionary:
	var got := 0
	var age_sum := 0.0
	for it in arr.duplicate():
		if n <= 0:
			break
		if it.id == lid and not it.has("liquid"):
			var k: int = mini(int(it.n), n)
			it.n = int(it.n) - k
			age_sum += float(it.get("age", 0.0)) * k
			got += k
			n -= k
			if int(it.n) <= 0:
				arr.erase(it)
	var holders: Array = arr.filter(func(it): return str(contents(it).get("id", "")) == lid)
	holders.sort_custom(func(a, b): return int(a.liquid.n) < int(b.liquid.n))
	for it in holders:
		if n <= 0:
			break
		var each: int = int(it.liquid.n)
		var a: float = float(it.liquid.get("age", 0.0))
		var whole: int = mini(int(it.n), n / each)
		if whole > 0:
			var out := _split(arr, it, whole)
			out.erase("liquid")
			got += each * whole
			age_sum += a * each * whole
			n -= each * whole
		if n > 0 and n < each and arr.has(it) and not contents(it).is_empty():
			var one := _split(arr, it, 1)
			one.liquid.n = int(one.liquid.n) - n
			got += n
			age_sum += a * n
			n = 0
	tidy(arr)
	return {"n": got, "age": age_sum / max(1, got)}


## Merges stacks that are the same in everything but their count.
static func tidy(arr: Array) -> void:
	var k := 0
	while k < arr.size():
		var a: Dictionary = arr[k]
		if a.has("loaded") or int(a.get("n", 0)) <= 0:
			if int(a.get("n", 0)) <= 0:
				arr.remove_at(k)
				continue
			k += 1
			continue
		var merged := false
		for j in k:
			var b: Dictionary = arr[j]
			if b.id != a.id or b.has("loaded") or b.keys().size() != a.keys().size():
				continue
			var same := true
			for key in a:
				if key != "n" and (not b.has(key) or str(b[key]) != str(a[key])):
					same = false
					break
			if same:
				b.n = int(b.n) + int(a.n)
				arr.remove_at(k)
				merged = true
				break
		if not merged:
			k += 1


## A list with each container's liquid also listed on its own
## ({"id": liquid, "n": charges, "in": container}): for counting and
## finding things by what they are.
static func flat(arr: Array) -> Array:
	var out: Array = []
	for it in arr:
		out.append(it)
		var l := contents(it)
		if not l.is_empty():
			var v := {"id": str(l.id), "n": int(l.n) * int(it.n), "in": it.id}
			if l.has("age"):
				v["age"] = l.age
			out.append(v)
	return out


## A list as the player sees it: a filled container is the liquid it holds
## ({"id": liquid, "n": charges, "in": {container: count}, "g": weight with
## the containers}), an empty one a container. For lists, counts, sorting,
## searching and filtering.
static func view(arr: Array) -> Array:
	var out: Array = []
	for it in arr:
		var l := contents(it)
		if l.is_empty():
			out.append(it)
			continue
		var v := {"id": str(l.id), "n": int(l.n) * int(it.n), "in": {it.id: int(it.n)}, "g": inst_weight_g(it)}
		if l.has("age"):
			v["age"] = l.age
		out.append(v)
	return out


## n charges of liquid `lid` in its usual container (CBN's default for it,
## else a plastic bottle): full ones and one with the rest. [] if nothing holds it.
static func in_default_container(lid: String, n: int, age: float = 0.0) -> Array:
	var cid: String = str(Content.item(lid).get("container", "bottle_plastic"))
	if not Content.items.has(cid) or per_container(cid, lid) <= 0:
		cid = "bottle_plastic"
	var per := per_container(cid, lid)
	if per <= 0 or n <= 0:
		return []
	var out: Array = []
	for k in [[n / per, per], [1 if n % per > 0 else 0, n % per]]:
		if int(k[0]) > 0:
			var held := {"id": lid, "n": int(k[1])}
			if age > 0.0:
				held["age"] = age
			out.append({"id": cid, "n": int(k[0]), "liquid": held})
	return out


## Is this item, as the player sees it, an `id`? (A filled container is the
## liquid in it; an empty one is a container.)
static func is_as(inst: Dictionary, id: String) -> bool:
	var l := contents(inst)
	return str(l.id) == id if not l.is_empty() else inst.id == id


## "in 3 plastic bottles, a jug" for a view entry's containers ({} → "").
static func in_text(holders: Dictionary) -> String:
	if holders.size() > 1:
		# more than one kind: just how many
		var total := 0
		for cid in holders:
			total += int(holders[cid])
		return Lang.t("in %d containers") % total
	var parts: PackedStringArray = []
	for cid in holders:
		var n: int = int(holders[cid])
		parts.append(Content.item_name(cid, n) if n == 1 else "%d %s" % [n, Content.item_name(cid, n)])
	return "" if parts.is_empty() else Lang.t("in %s") % ", ".join(parts)


## A view entry's name: "clean water (in 3 plastic bottles)".
static func view_name(e: Dictionary, n: int = -1) -> String:
	var nm: String = Content.item_name(e.id, int(e.n) if n < 0 else n)
	if e.has("in") and typeof(e["in"]) == TYPE_DICTIONARY and not e["in"].is_empty():
		nm += " (%s)" % in_text(e["in"])
	return nm


## Weight of a view entry (with the containers the liquid is in).
static func view_weight_g(e: Dictionary) -> float:
	return float(e.g) if e.has("g") else Content.item_weight_g(e.id) * int(e.n)


static func inst_weight_g(inst: Dictionary) -> float:
	var g: float = Content.item_weight_g(inst.id) * int(inst.n)
	var l := contents(inst)
	if not l.is_empty():
		g += Content.item_weight_g(str(l.id)) * int(l.n) * int(inst.n)
	return g


## "plastic bottle (clean water, 0.5 L)": a container with what's in it.
static func label(inst: Dictionary, n: int = -1) -> String:
	var nm: String = Content.item_name(inst.id, int(inst.n) if n < 0 else n)
	var l := contents(inst)
	if l.is_empty():
		return nm
	return "%s (%s, %.2f L)" % [nm, Content.item_name(str(l.id)), Content.item_volume_ml(str(l.id), int(l.n)) / 1000.0]


## Loose liquid in a list that isn't a tank (an old save, or something that
## slipped through) goes into the containers there. Returns what didn't fit.
static func absorb(arr: Array) -> Array:
	var left: Array = []
	for it in arr.duplicate():
		if is_liquid(it.id) and not it.has("liquid"):
			arr.erase(it)
			var rest := fill(arr, it.id, int(it.n), float(it.get("age", 0.0)))
			if rest > 0:
				left.append({"id": it.id, "n": rest})
	return left


## Room for liquid `lid` (ml) in all the containers and tanks on the map.
static func base_room_ml(map, lid: String) -> float:
	var per: float = max(1.0, Content.item_volume_ml(lid, 1))
	var n := 0
	for i in map.items:
		if not map.restricted.has(i):
			n += room_charges(map.items[i], lid)
	# tanks (their own room, not the containers on them: counted above)
	for i in map.furn.size():
		if map.furn[i] == 0 or map.restricted.has(i):
			continue
		var c: Vector2i = map.cell_of_idx(i)
		var tm := tank_ml(map, c)
		if tm <= 0.0:
			continue
		var mixed: bool = map.items_at(c).any(func(it): return is_liquid(it.id) and not it.has("liquid") and it.id != lid)
		if not mixed:
			n += int(floor(max(0.0, tm - tank_liquid_ml(map, c)) / per))
	return n * per


static func capacity_ml(map, c: Vector2i) -> float:
	var cap := tank_ml(map, c)
	for it in map.items_at(c):
		cap += container_ml(it.id) * it.n
	return cap


static func liquid_ml(map, c: Vector2i) -> float:
	var v := 0.0
	for it in map.items_at(c):
		if is_liquid(it.id) and not it.has("liquid"):
			v += Content.item_volume_ml(it.id, it.n)
		var l := contents(it)
		if not l.is_empty():
			v += Content.item_volume_ml(str(l.id), int(l.n) * int(it.n))
	return v


## Loose liquid in a tank on this tile (ml).
static func tank_liquid_ml(map, c: Vector2i) -> float:
	var v := 0.0
	for it in map.items_at(c):
		if is_liquid(it.id) and not it.has("liquid"):
			v += Content.item_volume_ml(it.id, it.n)
	return v


## Charges of `id` that fit on this tile: in its tank, then its containers.
static func fits(map, c: Vector2i, id: String, n: int) -> int:
	var per: float = max(1.0, Content.item_volume_ml(id, 1))
	var tank := 0
	var tm := tank_ml(map, c)
	if tm > 0.0:
		var mixed: bool = map.items_at(c).any(func(it): return is_liquid(it.id) and not it.has("liquid") and it.id != id)
		if not mixed:
			tank = int(floor(max(0.0, tm - tank_liquid_ml(map, c)) / per))
	return clampi(tank + room_charges(map.items_at(c), id), 0, n)


## Liquid (ml) in a list, of one kind or all.
static func pool_liquid(arr: Array, id: String = "") -> float:
	var v := 0.0
	for it in flat(arr):
		if is_liquid(it.id) and (id == "" or it.id == id) and (it.has("in") or not it.has("liquid")):
			v += Content.item_volume_ml(it.id, it.n)
	return v


static func pool_count(arr: Array, id: String) -> int:
	if is_liquid(id):
		return liquid_count(arr, id)
	var n := 0
	for it in arr:
		if it.id == id:
			n += int(it.n)
	return n


## Free liquid room in a pack (ml): in empty containers, or for one liquid
## also in those partly filled with it.
static func pack_room_ml(s, lid: String = "") -> float:
	if lid != "":
		return room_charges(s.inventory, lid) * Content.item_volume_ml(lid, 1)
	var v := 0.0
	for it in s.inventory:
		if contents(it).is_empty():
			v += container_ml(it.id) * int(it.n)
	return v


static func tile_room_ml(map, c: Vector2i, lid: String = "") -> float:
	if lid != "":
		return fits(map, c, lid, 1 << 30) * Content.item_volume_ml(lid, 1)
	var v: float = max(0.0, tank_ml(map, c) - tank_liquid_ml(map, c))
	for it in map.items_at(c):
		if contents(it).is_empty():
			v += container_ml(it.id) * int(it.n)
	return v


## Containers of `id` here that are empty.
static func free_containers(arr: Array, id: String) -> int:
	var n := 0
	for it in arr:
		if it.id == id and contents(it).is_empty():
			n += int(it.n)
	return n


## Liquid (ml) the containers of `id` in a list hold (what emptying them pours out).
static func held_by(arr: Array, id: String) -> float:
	var v := 0.0
	for it in arr:
		var l := contents(it)
		if it.id == id and not l.is_empty():
			v += Content.item_volume_ml(str(l.id), int(l.n) * int(it.n))
	return v


## Empties the containers of `cid` in a list (poured out: gone). Returns ml.
static func empty_containers(arr: Array, cid: String) -> float:
	var v := 0.0
	for it in arr:
		var l := contents(it)
		if it.id == cid and not l.is_empty():
			v += Content.item_volume_ml(str(l.id), int(l.n) * int(it.n))
			it.erase("liquid")
	tidy(arr)
	return v


## Pours `ml` of liquid out of a pack (on purpose: it's gone).
static func pour_out_pack(s, ml: float, only: String = "") -> void:
	if s.has_method("_pack_liquid"):
		s._pack_liquid(func(): _pour_out_arr(s.inventory, ml, only); return null)
	else:
		_pour_out_arr(s.inventory, ml, only)


static func _pour_out_arr(arr: Array, ml: float, only: String) -> void:
	for it in flat(arr):
		if ml <= 0.5:
			break
		if not it.has("in") or (only != "" and it.id != only):
			continue
		var per: float = max(1.0, Content.item_volume_ml(it.id, 1))
		var got: Dictionary = drain(arr, it.id, int(ceil(ml / per)))
		ml -= per * int(got.n)


## A short name for what holds liquid on a tile.
static func tile_label(map, c: Vector2i) -> String:
	if tank_ml(map, c) > 0.0:
		return map.fi(c).name
	var names: PackedStringArray = []
	for it in map.items_at(c):
		if container_ml(it.id) > 0.0 and not is_liquid(it.id):
			names.append(Content.item_name(it.id, it.n) + (" ×%d" % it.n if it.n > 1 else ""))
	if names.is_empty():
		return "ground"
	return ", ".join(names.slice(0, 2)) + ("…" if names.size() > 2 else "")


## Tiles with free liquid room, nearest to `near` first: [[cell, room_ml], ...].
static func room_tiles(map, near: Vector2i, most: int = 6, skip: Array = [], lid: String = "") -> Array:
	var seen := {}
	var out: Array = []
	var per: float = 250.0 if lid == "" else max(1.0, Content.item_volume_ml(lid, 1))
	for i in map.items:
		seen[i] = true
		var c: Vector2i = map.cell_of_idx(i)
		var r := tile_room_ml(map, c, lid)
		if r >= per and not c in skip:
			out.append([c, r])
	for i in map.furn.size():
		if map.furn[i] == 0 or seen.has(i):
			continue
		if not Content.furn_info[map.furn[i]].flags.has("LIQUIDCONT") and not is_vat(map, map.cell_of_idx(i)):
			continue
		var c: Vector2i = map.cell_of_idx(i)
		var r := tile_room_ml(map, c, lid)
		if r >= per and not c in skip:
			out.append([c, r])
	out.sort_custom(func(a, b): return Vector2(a[0] - near).length() < Vector2(b[0] - near).length())
	return out.slice(0, most)


## The liquid a water source tile gives ("" if it isn't one): pumps, wells,
## rivers, lakes (untreated); salt water; dispensers (clean).
static func source_liquid(map, c: Vector2i) -> String:
	var t: Dictionary = map.ti(c)
	var ex := str(t.get("examine", ""))
	if ex == "clean_water_source":
		return CLEAN
	if ex != "water_source":
		return ""
	if t.flags.has("SALT_WATER") and Content.items.has("salt_water"):
		return "salt_water"
	if str(t.get("id", "")) == "t_sewage":
		return "water_sewage" if Content.items.has("water_sewage") else ""
	return DIRTY


## Drinking untreated water: BN-style chance of food poisoning.
static func on_drink(s, id: String) -> void:
	if id == DIRTY:
		var p := carried_drink_purifier(s)
		if p != "":
			if purifier_kind(p) == "b_tablet":
				s.inventory_take(p, 1)
			Game.note("other", Lang.t("%s treats the water with %s first.") % [s.sname, Content.item_name(p)], Color(0.6, 0.8, 1.0), s.cell())
			return
	if id == DIRTY and randf() < float(Content.balance().get("supplies", {}).get("dirty_water_sick_chance", 0.15)):
		load("res://scripts/game/needs.gd").add_effect(s, "foodpoison", 1, 6.0)
		Game.note("other", Lang.t("%s feels sick after drinking untreated water.") % s.sname, Color(1, 0.7, 0.4), s.cell())


# ------------------------------------------------------------ purifying water
# CBN WATER_PURIFIER items: tablets (one purifies up to 2 L, 8 charges of
# water), a LifeStraw (only for drinking through), and reusable purifiers.

static var _purifiers: Array = []


static func purifiers() -> Array:
	if _purifiers.is_empty():
		for id in Content.items:
			var ua = Content.item(id).get("use_action", null)
			if JSON.stringify(ua).contains("WATER_PURIFIER"):
				_purifiers.append(id)
		_purifiers.sort_custom(func(a, b): return purifier_kind(a) < purifier_kind(b))
	return _purifiers


## "a_tool" (reusable), "b_tablet" (used up), "c_straw" (drinking only).
static func purifier_kind(id: String) -> String:
	var o := Content.item(id)
	if str(o.get("type", "")) == "COMESTIBLE":
		return "b_tablet"
	if id.contains("straw"):
		return "c_straw"
	return "a_tool"


const WATER_PER_TABLET := 8   # charges (250 ml) of water one tablet treats


## Turns up to `n` dirty water charges in `arr` (a pack or a tile) into clean
## water, using purifiers from `tools` (a pack). Returns how many it treated.
static func purify(arr_owner, tools_owner, n: int = 1 << 30) -> int:
	if not (arr_owner is Array) and arr_owner.has_method("_pack_liquid"):
		# (a survivor's pack: what they hold in hand stays in hand)
		return arr_owner._pack_liquid(func(): return purify(arr_owner.inventory, tools_owner, n))
	var arr: Array = arr_owner if arr_owner is Array else arr_owner.inventory
	var dirty := pool_count(arr, DIRTY)
	n = min(n, dirty)
	if n <= 0:
		return 0
	var tools: Array = tools_owner.inventory
	var can := 0
	var tablet := ""
	for it in tools:
		match purifier_kind(it.id) if it.id in purifiers() else "":
			"a_tool":
				can = n
			"b_tablet":
				if tablet == "":
					tablet = it.id
	if can < n and tablet != "":
		var tabs: int = pool_count(tools, tablet)
		can = max(can, min(n, tabs * WATER_PER_TABLET))
		var used: int = int(ceil(float(can) / WATER_PER_TABLET))
		if can > 0 and tools_owner.has_method("inventory_take"):
			tools_owner.inventory_take(tablet, used)
	if can <= 0:
		return 0
	var left := can
	var done := 0
	# a tank's untreated water, then the containers holding it
	for it in arr.duplicate():
		if left <= 0:
			break
		if it.id == DIRTY and not it.has("liquid"):
			var k: int = min(left, int(it.n))
			it.n = int(it.n) - k
			if int(it.n) <= 0:
				arr.erase(it)
			var merged := false
			for o in arr:
				if o.id == CLEAN and not o.has("liquid"):
					o.n = int(o.n) + k
					merged = true
					break
			if not merged:
				arr.append({"id": CLEAN, "n": k})
			left -= k
			done += k
	var holders: Array = arr.filter(func(o): return str(contents(o).get("id", "")) == DIRTY)
	for it in holders:
		if left <= 0:
			break
		var each: int = int(it.liquid.n)
		# whole containers (one partly treated is treated through)
		var m: int = mini(int(it.n), int(ceil(float(left) / each)))
		var part := _split(arr, it, m)
		part.liquid.id = CLEAN
		left -= each * m
		done += each * m
	tidy(arr)
	return done


## A purifier the survivor carries that works for one drink (any kind).
static func carried_drink_purifier(s) -> String:
	for it in s.inventory:
		if it.id in purifiers():
			return it.id
	return ""


## After eating or drinking `id` from the inventory: untreated water and
## rotten food can make you sick.
static func on_consume(s, id: String) -> void:
	if id == DIRTY:
		on_drink(s, id)
		return
	for it in flat(s.inventory):
		if it.id == id and is_rotten(it):
			load("res://scripts/game/needs.gd").add_effect(s, "foodpoison", 1, 6.0)
			load("res://scripts/game/needs.gd").add_morale(s, "morale_food_bad", -10.0, 6.0, Content.item_name(id))
			Game.note("other", Lang.t("%s ate rotten %s and feels sick.") % [s.sname, Content.item_name(id)], Color(1, 0.7, 0.4), s.cell())
			return


# ------------------------------------------------------------ spoilage

## Seconds until `id` rots (0 = never). Food that comes in a sealed
## container (cans, jars, MREs) keeps until eaten.
static func spoils_s(id: String) -> float:
	if _spoil.has(id):
		return _spoil[id]
	var o := Content.item(id)
	_spoil[id] = 0.0
	if o.has("corpse"):
		# CBN: a corpse of flesh keeps 24 hours (warmth speeds it up); when it
		# would turn rotten, here it's gone
		var made: Array = Content.as_array(o.get("material", ["flesh"]))
		if made.any(func(mm): return str(mm) in ["flesh", "hflesh", "iflesh", "veggy", "bone"]):
			_spoil[id] = Units.time_s(str(Content.balance().get("corpse_rot", "24 h")))
		return _spoil[id]
	if not o.has("spoils_in"):
		return 0.0
	var cid := str(o.get("container", ""))
	if cid != "" and (Content.item(cid).get("preserves", false) or Content.item(cid).get("seals", false)):
		return 0.0
	var v = o.spoils_in
	var s: float = Units.time_s(v) if typeof(v) == TYPE_STRING else float(v) * 3600.0
	_spoil[id] = s
	return s


## Rot multiplier at this temperature (°C): none when frozen.
static func rot_rate(temp: float) -> float:
	if temp <= 0.0:
		return 0.0
	return clamp(pow(2.0, (temp - 16.0) / 10.0), 0.15, 3.0)


static func is_rotten(inst: Dictionary) -> bool:
	var sp := spoils_s(inst.id)
	return sp > 0.0 and float(inst.get("age", 0.0)) >= sp


## Freshness 0..1 (1 = fresh), or -1 for things that don't spoil.
static func freshness(inst: Dictionary) -> float:
	var sp := spoils_s(inst.id)
	if sp <= 0.0:
		return -1.0
	return clamp(1.0 - float(inst.get("age", 0.0)) / sp, 0.0, 1.0)


## Ages what's in containers (milk, juice...): gone off, it's poured away and
## the container is left empty. Returns how many went off.
static func _age_contents(arr: Array, hours: float, rate: float) -> int:
	var n := 0
	for it in arr:
		var l := contents(it)
		if l.is_empty():
			continue
		var sp := spoils_s(str(l.id))
		if sp <= 0.0:
			continue
		l["age"] = float(l.get("age", 0.0)) + hours * 3600.0 * rate
		if float(l.age) >= sp:
			it.erase("liquid")
			n += 1
	if n > 0:
		tidy(arr)
	return n


## Ages everything that can spoil (called every in-game hour).
static func age_all(world, hours: float) -> void:
	var temp: float = world.env.temperature
	var out_rate := rot_rate(temp)
	var in_rate := rot_rate(temp + 4.0)
	var gone := 0
	var NeedsS = load("res://scripts/game/needs.gd")
	for i in world.map.items.keys():
		var arr0: Array = world.map.items[i]
		# (only piles with something that keeps time: the rest
		# need no indoors check)
		var timed := false
		for it in arr0:
			if spoils_s(it.id) > 0.0 or not delayed(it.id).is_empty() or spoils_s(str(contents(it).get("id", ""))) > 0.0:
				timed = true
				break
		if not timed:
			continue
		var c: Vector2i = world.map.cell_of_idx(i)
		var rate := in_rate if NeedsS.is_indoors(world, c) else out_rate
		# a running fridge keeps it at 2.8 °C, a freezer stops it (CBN FRIDGE / FREEZER furniture)
		var ff: Dictionary = world.map.fi(c).flags
		if ff.has("FREEZER"):
			rate = 0.0
		elif ff.has("FRIDGE"):
			rate = minf(rate, rot_rate(2.8))
		var arr: Array = world.map.items[i]
		gone += _age_contents(arr, hours, rate)
		for it in arr.duplicate():
			var dl := delayed(it.id)
			if not dl.is_empty():
				it["tage"] = float(it.get("tage", 0.0)) + hours * 3600.0
				if float(it.tage) >= float(dl.age):
					var nm := Content.item_name(it.id)
					arr.append_array(_process_done(it, dl))
					gone += 1
					if world.mode == "base":
						Game.note("other", Lang.t("The %s is ready: %s.") % [nm, Content.item_name(it.id, it.n)], Color(0.75, 0.9, 0.7), c)
			var sp := spoils_s(it.id)
			if sp <= 0.0:
				continue
			it["age"] = float(it.get("age", 0.0)) + hours * 3600.0 * rate
			# rotten food is gone (if it was reserved, the job just finds less)
			if float(it.age) >= sp:
				arr.erase(it)
				gone += 1
		if arr.is_empty():
			world.map.items.erase(i)
	if gone > 0:
		world.map._free_cache.clear()
	for s in world.survivors:
		if s.has_method("_pack_liquid"):
			s._pack_liquid(func(): return _age_contents(s.inventory, hours, in_rate))
		for it in s.inventory.duplicate():
			var dl := delayed(it.id)
			if not dl.is_empty():
				it["tage"] = float(it.get("tage", 0.0)) + hours * 3600.0
				if float(it.tage) >= float(dl.age):
					for x in _process_done(it, dl):
						s.inventory_add(x)
			if spoils_s(it.id) > 0.0:
				it["age"] = float(it.get("age", 0.0)) + hours * 3600.0 * in_rate
				if float(it.age) >= spoils_s(it.id):
					var k: int = s.inventory.find(it)
					if k >= 0:
						s._remove_index(k)
	# vehicle cargo: a fridge keeps it at 2 C, a freezer stops it; under a
	# roof it's indoors
	if world.get("vehicles") != null:
		var VS = load("res://scripts/vehicles/vehicle_systems.gd")
		var VP = load("res://scripts/vehicles/vehicles.gd")
		for vh in world.vehicles:
			for p in vh.parts:
				if p.items.is_empty():
					continue
				var rate := out_rate
				if VP.has_flag(str(p.id), "FREEZER") and VS.working(vh, p):
					rate = 0.0
				elif VP.has_flag(str(p.id), "FRIDGE") and VS.working(vh, p):
					rate = rot_rate(2.0)
				elif VS.roof_at(vh, p.mount):
					rate = in_rate
				_age_contents(p.items, hours, rate)
				var any := false
				for it in p.items:
					if spoils_s(it.id) > 0.0:
						any = true
						break
				if not any:
					continue
				for it in p.items.duplicate():
					var sp := spoils_s(it.id)
					if sp <= 0.0:
						continue
					it["age"] = float(it.get("age", 0.0)) + hours * 3600.0 * rate
					if float(it.age) >= sp:
						p.items.erase(it)


# ------------------------------------------------- things that take time
# CBN delayed_transform: a lit charcoal kiln, a yeast culture, a sourdough
# starter turn into something else after a while (they keep their own clock
# in "tage"). They are started with a transform use action ("Light wood").

static var _delayed := {}


static func _use_actions(id: String) -> Array:
	var ua = Content.item(id).get("use_action", null)
	return ua if typeof(ua) == TYPE_ARRAY else [ua]


## {target, age (s), charges, container} if `id` turns into something with time.
static func delayed(id: String) -> Dictionary:
	if not _delayed.has(id):
		var out := {}
		for a in _use_actions(id):
			if typeof(a) == TYPE_DICTIONARY and str(a.get("type", "")) == "delayed_transform" and Content.items.has(str(a.get("target", ""))):
				out = {"target": str(a.target), "age": Content.num(a.get("transform_age", 3600), 3600.0),
					"charges": int(Content.num(a.get("target_charges", 0))), "container": str(a.get("container", ""))}
		_delayed[id] = out
	return _delayed[id]


## {target, need_fire, label} if using `id` starts such a process.
static func process_start(id: String) -> Dictionary:
	for a in _use_actions(id):
		if typeof(a) == TYPE_DICTIONARY and str(a.get("type", "")) == "transform" and not delayed(str(a.get("target", ""))).is_empty():
			return {"target": str(a.target), "need_fire": Content.num(a.get("need_fire", 0)) > 0.0, "label": Content.tr_name(a.get("menu_text", "Start"))}
	return {}


## Turns the stack into what it becomes; returns extra items (its container).
static func _process_done(it: Dictionary, dl: Dictionary) -> Array:
	var count := int(it.n)
	it.id = dl.target
	it.erase("tage")
	if Content.is_charged(dl.target):
		it.n = count * max(1, int(dl.charges) if int(dl.charges) > 0 else Content.default_charges(dl.target))
	if spoils_s(dl.target) > 0.0:
		it["age"] = 0.0
	var extra: Array = []
	if dl.container != "" and Content.items.has(dl.container) and not is_liquid(dl.target):
		extra.append({"id": dl.container, "n": count})
	return extra


## Age for food found in the world: it has been there since the Cataclysm
## (as the rules count it: Spawns.hours, from the first day by default).
static func found_age(id: String, rng: RandomNumberGenerator) -> float:
	var sp := spoils_s(id)
	if sp <= 0.0:
		return 0.0
	var days: float = Spawns.hours() / 24.0
	return rng.randf_range(0.5, 1.0) * days * 86400.0 * 0.6


# ---------------------------------------------------------------- rain

## Tanks and kegs under the open sky fill with clean rain water.
static func collect_rain(world, hours: float) -> void:
	if not world.env.raining():
		return
	if world.get("vehicles") != null:
		for vh in world.vehicles:
			load("res://scripts/vehicles/vehicle_systems.gd").collect_rain(vh, hours)
	var lph: float = Content.balance().get("supplies", {}).get("rain_l_per_hour", 4.0)
	var map = world.map
	for k in map.ter.size():
		var c: Vector2i = map.cell_of_idx(k)
		if tank_ml(map, c) <= 0.0 or load("res://scripts/game/needs.gd").is_indoors(world, c):
			continue
		var n := fits(map, c, CLEAN, int(lph * hours * 1000.0 / max(1.0, Content.item_volume_ml(CLEAN, 1))))
		if n > 0:
			map.add_item(c, {"id": CLEAN, "n": n})
