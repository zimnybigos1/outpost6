## Food and water on the road: travellers eat and drink from their packs as
## they walk (a full day's worth per 24 hours each), out and back. Packing
## enough for both ways is the party's job; what they can't cover turns into
## hunger and thirst.
extends RefCounted

const Needs = preload("res://scripts/game/needs.gd")
const Supplies = preload("res://scripts/game/supplies.gd")
const Devices = preload("res://scripts/game/devices.gd")


static func _rates() -> Vector2:
	var n: Dictionary = Content.balance().get("needs", {})
	return Vector2(float(n.get("kcal_per_day", 2500)), float(n.get("quench_per_day", 500))) / 24.0


## How much of a day's food and water scouts eat: the rest they find on the way.
static func scout_mult() -> float:
	return float(Content.balance().get("exploration", {}).get("scout_food_mult", 0.5))


## What one traveller needs for the whole trip (there and back). mult < 1:
## part of it is scavenged along the way (scouting).
static func need_each(hours_one_way: float, mult: float = 1.0) -> Dictionary:
	var r := _rates() * mult
	return {"kcal": r.x * hours_one_way * 2.0, "quench": r.y * hours_one_way * 2.0}


## What the party needs to carry for the whole trip: what it eats and drinks,
## less what's already in them: what's in their food and water bars, down to
## the "very hungry" / "very thirsty" lines (a full bar covers a day's trip
## out and back). The hungriest and thirstiest one sets it for all.
static func need(members: Array, hours_one_way: float, mult: float = 1.0) -> Dictionary:
	var e := need_each(hours_one_way, mult)
	var b := body_reserve(members)
	return {"kcal": max(0.0, (e.kcal - b.x) * members.size()), "quench": max(0.0, (e.quench - b.y) * members.size()),
		"body_kcal": min(e.kcal, b.x) * members.size(), "body_quench": min(e.quench, b.y) * members.size()}


## Calories and quench each has in them to spend on the road (their food and
## water bars down to "very hungry" / "very thirsty"): the least of anyone.
static func body_reserve(members: Array) -> Vector2:
	if members.is_empty():
		return Vector2.ZERO
	var k := INF
	var q := INF
	for s in members:
		k = min(k, max(0.0, float(Needs.c("very_hungry", 1800)) - s.kcal_deficit))
		q = min(q, max(0.0, float(Needs.c("very_thirsty", 300)) - s.thirst))
	return Vector2(k, q)


## Calories and quench in an item that can be had on the road (not rotten,
## not untreated water).
static func value(inst: Dictionary) -> Vector2:
	var id: String = inst.id
	if Supplies.is_rotten(inst) or id == Supplies.DIRTY or Needs.is_drug(id):
		return Vector2.ZERO
	if Needs.is_food(id) or Needs.is_drink(id):
		var f := Needs.food_value(id)
		return Vector2(max(0.0, f.kcal), max(0.0, f.quench))
	return Vector2.ZERO


## Quench as litres of clean water.
static func litres(quench: float) -> float:
	var per: float = max(1.0, Needs.food_value(Supplies.CLEAN).quench)
	return quench / per * Content.item_volume_ml(Supplies.CLEAN, 1) / 1000.0


static func carried_by(s) -> Dictionary:
	return _in(s.inventory)


## Calories and quench in a list of items (the drinks in their containers too).
static func _in(arr: Array) -> Dictionary:
	var k := 0.0
	var q := 0.0
	for it in Supplies.flat(arr):
		var v := value(it) * int(it.n)
		k += v.x
		q += v.y
	return {"kcal": k, "quench": q}


## What the party carries, and the vehicle they take (its cargo) if any.
static func carried(members: Array, vh = null) -> Dictionary:
	var k := 0.0
	var q := 0.0
	for s in members:
		var c := carried_by(s)
		k += c.kcal
		q += c.quench
	if vh != null and is_instance_valid(vh):
		var c2 := _in(vh.cargo_items())
		k += c2.kcal
		q += c2.quench
	return {"kcal": k, "quench": q}


## "" if the party (with its vehicle) carries enough for both ways, else what's short.
static func short(members: Array, hours_one_way: float, mult: float = 1.0, vh = null) -> String:
	var nd := need(members, hours_one_way, mult)
	var hv := carried(members, vh)
	var out: PackedStringArray = []
	if hv.kcal + 0.5 < nd.kcal:
		out.append(Lang.t("%d kcal of food") % int(ceil(nd.kcal - hv.kcal)))
	if hv.quench + 0.5 < nd.quench:
		out.append(Lang.t("%.1f L of water") % litres(nd.quench - hv.quench))
	return Lang.t(" and ").join(out)


## The party takes what it needs for both ways from storage, shared out (they
## share on the road too): water into the containers they carry first, then
## into empty bottles from storage, and only then in a full container;
## food that keeps first, most calories for its weight. What the packs
## can't take goes in the vehicle they take, if any.
## Returns "" or what storage couldn't provide.
static func auto_pack(world, members: Array, hours_one_way: float, mult: float = 1.0, vh = null) -> String:
	var nd := need(members, hours_one_way, mult)
	var hv := carried(members, vh)
	var want_q: float = nd.quench - hv.quench
	var want_k: float = nd.kcal - hv.kcal
	var per_ml: float = Content.item_volume_ml(Supplies.CLEAN, 1)
	# water: into the room they already have, then into empty containers
	for step in 2:
		for s in members:
			if want_q <= 0.0:
				break
			if step == 1 and Supplies.pack_room_ml(s, Supplies.CLEAN) < per_ml:
				_grab_container(world.map, s, _ml_for(want_q))
			if Supplies.pack_room_ml(s, Supplies.CLEAN) >= per_ml:
				want_q -= _take_best(world, s, want_q, true, false)
	# then water that comes in its container
	for s in members:
		if want_q <= 0.0:
			break
		want_q -= _take_best(world, s, want_q, true, true)
	for s in members:
		if want_k <= 0.0:
			break
		want_k -= _take_best(world, s, want_k, false)
	# what the packs can't take: in the vehicle
	if vh != null and is_instance_valid(vh) and vh.stats().cargo_l > 0.0:
		if want_q > 0.0:
			want_q -= _take_best(world, vh, want_q, true, true)
		if want_k > 0.0:
			want_k -= _take_best(world, vh, want_k, false)
	var out: PackedStringArray = []
	if want_k > 0.5:
		out.append(Lang.t("%d kcal of food") % int(ceil(want_k)))
	if want_q > 0.5:
		out.append(Lang.t("%.1f L of water") % litres(want_q))
	return Lang.t(" and ").join(out)


static func _ml_for(quench: float) -> float:
	return litres(quench) * 1000.0


## How many of `id` fit with `into` (a survivor's pack, or a vehicle's cargo).
static func _can_take(into, id: String, n: int) -> int:
	if into.has_method("can_take"):
		return into.can_take(id, n)
	var per: float = max(1.0, Content.item_volume_ml(id, 1))
	return clampi(int(into.cargo_free_l() * 1000.0 / per), 0, n)


## Takes items worth `amount` kcal (or quench) from the base into a pack (or
## a vehicle's cargo). Water: just the water, into their own containers, or
## (with_container) the containers holding it.
static func _take_best(world, into, amount: float, water: bool, with_container: bool = false) -> float:
	var map = world.map
	var veh: bool = not into.has_method("inventory_add")
	var cands: Array = []
	for i in map.items:
		if map.restricted.has(i):
			continue
		var c: Vector2i = map.cell_of_idx(i)
		if Devices.sealed(map, c):
			continue
		var seen := {}
		for it in Supplies.flat(map.items[i]):
			var v := value(it)
			var per: float = v.y if water else v.x
			if per <= 0.0 or seen.has(it.id) or map.free_at(c, it.id) <= 0:
				continue
			if not water and Needs.is_drink(it.id) and not Needs.is_food(it.id):
				continue
			if Supplies.is_liquid(it.id) and not it.has("in") and with_container:
				continue   # (a tank's water can't be carried off in the tank)
			seen[it.id] = true
			var keeps: bool = not Content.item(it.id).has("spoils_in")
			var per_g: float = per / max(1.0, Content.item_weight_g(it.id))
			cands.append({"c": c, "id": it.id, "per": per, "score": (1000.0 if keeps else 0.0) + per_g * 100.0})
	cands.sort_custom(func(a, b): return a.score > b.score)
	var got := 0.0
	for cd in cands:
		if got >= amount:
			break
		var units: int = int(ceil((amount - got) / cd.per))
		units = min(units, map.free_at(cd.c, cd.id), _can_take(into, cd.id, units))
		if units <= 0:
			continue
		var taken: Array
		if Supplies.is_liquid(cd.id) and not with_container:
			# into the containers they carry
			units = min(units, Supplies.room_charges(into.inventory, cd.id) if not veh else 0)
			if units <= 0:
				continue
			taken = map.take(cd.c, cd.id, units, false)
		else:
			taken = map.take(cd.c, cd.id, units)
		var back: Array = []
		if veh:
			back = into.cargo_add(taken)
			if not back.is_empty():
				map.add_items(cd.c, back)
		else:
			for inst in taken:
				into.inventory_add(inst)
		var kept: Array = taken.filter(func(t): return not back.any(func(x): return is_same(x, t)))
		for inst in Supplies.flat(kept):
			var v := value(inst) * int(inst.n)
			got += v.y if water else v.x
	return got


## An empty bottle, canteen or jug from storage (the smallest that holds
## `ml`, else the biggest there is), so water doesn't come in a full tank.
static func _grab_container(map, s, ml: float) -> void:
	var best := {}
	for i in map.items:
		if map.restricted.has(i):
			continue
		var c: Vector2i = map.cell_of_idx(i)
		if Devices.sealed(map, c):
			continue
		for it in map.items[i]:
			var cap: float = Supplies.container_ml(it.id)
			if cap <= 0.0 or not Supplies.contents(it).is_empty() or Supplies.free_containers(map.items[i], it.id) <= map.reserved_at(c, it.id) or s.can_take(it.id, 1) <= 0:
				continue
			var better: bool = best.is_empty() or (cap >= ml and (best.cap < ml or cap < best.cap)) or (best.cap < ml and cap > best.cap)
			if better:
				best = {"c": c, "id": it.id, "cap": cap}
	if not best.is_empty():
		for inst in map.take(best.c, best.id, 1):   # (the empty ones come first)
			s.inventory_add(inst)


## A stretch of road: the party eats and drinks from all its packs until the
## stretch is covered (rations don't split exactly: a little extra makes them
## less hungry); whatever is short is shared out as hunger and thirst.
static func eat_leg(members: Array, hours: float, mult: float = 1.0, cargo: Array = []) -> void:
	var alive: Array = members.filter(func(s): return is_instance_valid(s) and s.alive)
	if alive.is_empty() or hours <= 0.0:
		return
	var r := _rates() * mult
	var want := Vector2(r.x, r.y) * hours * alive.size()
	# water first (drinks, not meals), then food (which may also quench):
	# from their packs, then from the vehicle they took (its cargo, as data)
	var stores: Array = []
	for p in alive:
		stores.append(p)
	for d in cargo:
		if typeof(d) == TYPE_DICTIONARY:
			for part in d.get("parts", []):
				if not part.get("items", []).is_empty():
					stores.append(part.items)
	for pass_i in 2:
		for st in stores:
			var arr: Array = st if st is Array else st.inventory
			var again := true
			while again:
				again = false
				if (pass_i == 0 and want.y <= 0.0) or (pass_i == 1 and want.x <= 0.0):
					break
				for it in Supplies.flat(arr):
					var v := value(it)
					var useful: bool = (v.y > 0.0 and not (Needs.is_food(it.id) and v.x > 100.0)) if pass_i == 0 else v.x > 0.0
					if not useful or Supplies.units(it, it.id) <= 0:
						continue
					var took: int = st.inventory_take(it.id, 1) if not (st is Array) else _take_one(arr, it.id)
					if took > 0:
						want -= v
						again = true
						break
	var per := want / alive.size()
	for s in alive:
		s.kcal_deficit = max(0.0, s.kcal_deficit + per.x)
		s.thirst = max(0.0, s.thirst + per.y)


## One of `id` out of a list of items (a drink: out of its container).
static func _take_one(arr: Array, id: String) -> int:
	if Supplies.is_liquid(id):
		return int(Supplies.drain(arr, id, 1).n)
	for it in arr:
		if it.id == id and not it.has("loaded") and int(it.n) > 0:
			it.n = int(it.n) - 1
			if int(it.n) <= 0:
				arr.erase(it)
			return 1
	return 0
