## Butchering corpses, after CBN (Bright Nights activity_handlers butchery).
##
## Quick butchery: on the spot, with any butchering tool (BUTCHER quality).
## A quarter of the meat, half the bones (and the skin of anything medium or
## bigger), a fifth of the offal; no fat, no organs, no blood.
## Full butchery: everything the corpse's CBN harvest list gives, six times as
## long. A small corpse can be done anywhere; a medium or bigger one needs a
## butchering rack (or a tree and a rope) and a table or other flat surface
## within 2 tiles, so it's carried to one when it can be (up to twice what the
## butcher can carry; CBN lets you go overburdened), and done quickly on the
## spot when it can't.
##
## Time: CBN's turns for the corpse's size (tiny 150, small 300, medium 450,
## large 600, huge 1800 seconds), shortened by a better tool (BUTCHER quality
## q: x(1 - q/100), at least x0.25), x6 for full butchery.
## Yields: for each harvest entry by weight (mass_ratio), the corpse's weight
## (+-10%) x ratio x a roll for skill (Survival), tool and dexterity, as CBN's
## roll_drops; by count (base_num, scale_num, max) with CBN's butchery roll.
## Liquids (blood) and bionics are left out.
extends RefCounted

const SIZE_TURNS := [150.0, 300.0, 450.0, 600.0, 1800.0]
const Units = preload("res://scripts/core/units.gd")
const ROPES := ["rope_30", "rope_makeshift_30", "vine_30", "hd_tow_cable", "grapnel", "chain"]


static func cfg() -> Dictionary:
	return Content.balance().get("butchery", {})


## Can this corpse item be butchered at all? (Animals and the dead; not people.)
static func can(id: String) -> bool:
	var mid := Content.corpse_of(id)
	if mid == "" or mid == "human":
		return false
	var m: Dictionary = Content.monsters.get(mid, {})
	if "HUMAN" in Content.as_array(m.get("species", [])) and not "ZOMBIE" in Content.as_array(m.get("species", [])):
		return false   # (feral humans, NPC monsters: people)
	var h = m.get("harvest", "")
	return typeof(h) == TYPE_STRING and h != "" and Content.harvests.has(str(h)) and not Content.harvests[str(h)].get("entries", []).is_empty()


static func size_of(id: String) -> int:
	return Content.monster_size(Content.corpse_of(id))


## Does a full butchery of this corpse need a rack and a table?
static func needs_rack(id: String) -> bool:
	return size_of(id) >= 2


## Seconds (game time) to butcher it with this BUTCHER quality.
static func time_s(id: String, full: bool, quality: int) -> float:
	var t: float = SIZE_TURNS[clampi(size_of(id), 0, 4)]
	t *= maxf(0.25, 1.0 - float(quality) / 100.0)
	if full:
		t *= 6.0
	return t * float(cfg().get("time_mult", 1.0))


## What it gives: [[item id, n], ...].
static func drops(id: String, full: bool, survival: float, dex: float, quality: int, rng: RandomNumberGenerator) -> Array:
	var mid := Content.corpse_of(id)
	var m: Dictionary = Content.monsters.get(mid, {})
	var h: Dictionary = Content.harvests.get(str(m.get("harvest", "")), {})
	var weight_g: float = Units.weight_g(m.get("weight", "40 kg"))
	weight_g *= 1.0 + rng.randf_range(-0.1, 0.1)
	var size := size_of(id)
	var factor := maxi(quality, -50)
	var roll_drops := func() -> float:
		return 0.5 * survival / 10.0 + 0.3 * float(factor + 50) / 100.0 + 0.2 * dex / 20.0
	var roll_butchery := func() -> int:
		var sh: float = rng.randf_range(0.0, survival - 3.0) + rng.randf_range(0.0, dex - 8.0) / 4.0
		sh += -rng.randf_range(0.0, -quality / 5.0) if quality < 0 else float(mini(quality, 4))
		return roundi(sh)
	var out: Array = []
	for e in h.get("entries", []):
		if typeof(e) != TYPE_DICTIONARY:
			continue
		var typ := str(e.get("type", "flesh"))
		var drop := str(e.get("drop", ""))
		if typ in ["bionic", "bionic_group", "blood"] or not Content.items.has(drop):
			continue
		var ratio := float(e.get("mass_ratio", 0.0))
		var roll := 0.0
		if ratio > 0.0:
			roll = ratio * weight_g
		else:
			var b: int = roll_butchery.call()
			var bn = e.get("base_num", [1, 1])
			var sn = e.get("scale_num", [0, 0])
			var lo: float = float(bn[0]) + b * float(sn[0])
			var hi: float = float(bn[1]) + b * float(sn[1])
			roll = minf(float(e.get("max", 1000)), roundf(rng.randf_range(minf(lo, hi), maxf(lo, hi))))
			roll = maxf(roll, float(bn[0]))
		if not full:
			match typ:
				"flesh":
					roll /= 4.0
				"bone":
					roll /= 2.0
				"skin":
					if size >= 2:
						roll /= 2.0
				"offal":
					roll /= 5.0
				_:
					continue
		var n := 0
		if ratio > 0.0:
			roll *= roll_drops.call()
			var per: float = maxf(1.0, Content.item_weight_g(drop))
			n = int(ceil(roll / per)) if roll >= per * 0.5 else 0
		else:
			n = int(floor(roll))
		if n > 0:
			out.append([drop, n])
	return out


## Practice in Survival for one corpse (bigger and fuller: more).
static func practice_xp(id: String, full: bool) -> float:
	return (8.0 + 4.0 * size_of(id)) * (2.0 if full else 1.0) * float(cfg().get("practice_mult", 1.0))


# ---------------------------------------------------------------- places

static func _flag_near(map, c: Vector2i, flag: String, r: int, furn_only: bool) -> bool:
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			var n: Vector2i = c + Vector2i(dx, dy)
			if not map.in_bounds(n) or (map.has_levels() and not map.same_level(n, c)):
				continue
			if map.fi(n).flags.has(flag) or (not furn_only and map.ti(n).flags.has(flag)):
				return true
	return false


## A rack (BUTCHER_EQ furniture) and a flat surface within 2 tiles of c.
static func rack_spot(map, c: Vector2i) -> bool:
	return _flag_near(map, c, "BUTCHER_EQ", 2, true) and _flag_near(map, c, "FLAT_SURF", 2, false)


## A tree and a flat surface within 2 tiles (with a rope, a corpse is hung there).
static func tree_spot(map, c: Vector2i) -> bool:
	return _flag_near(map, c, "TREE", 2, false) and _flag_near(map, c, "FLAT_SURF", 2, false)


## Standable cells next to the map's butchering racks that also have a flat
## surface near. (A scan of the furniture: kept a little while by the world.)
static func rack_spots(map) -> Array:
	var racks := {}
	for fid in Content.furniture:
		if Content.as_array(Content.furniture[fid].get("flags", [])).has("BUTCHER_EQ"):
			var k: int = Content.fidx(fid)
			if k >= 0:
				racks[k] = true
	var out: Array = []
	if racks.is_empty():
		return out
	for i in map.furn.size():
		if racks.has(map.furn[i]):
			var rc: Vector2i = map.cell_of_idx(i)
			for dy in range(-1, 2):
				for dx in range(-1, 2):
					var n: Vector2i = rc + Vector2i(dx, dy)
					if map.in_bounds(n) and map.passable_s(n) and not n in out and rack_spot(map, n):
						out.append(n)
	return out
