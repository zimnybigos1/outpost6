## Worn clothing, the BN way: each item covers body parts with a coverage
## chance, adds encumbrance (more as its storage fills up) and protects with
## its materials' resistances times material_thickness (or an explicit
## "resistance"). Hit locations use BN body_part hit sizes.
extends RefCounted

const Units = preload("res://scripts/core/units.gd")

const PARTS := ["torso", "head", "eyes", "mouth", "arm_l", "arm_r", "hand_l", "hand_r", "leg_l", "leg_r", "foot_l", "foot_r"]
const GROUPS := {"arms": ["arm_l", "arm_r"], "hands": ["hand_l", "hand_r"], "legs": ["leg_l", "leg_r"], "feet": ["foot_l", "foot_r"],
	"arm_either": ["arm_l"], "hand_either": ["hand_l"], "leg_either": ["leg_l"], "foot_either": ["foot_l"]}
## Regions shown in the UI, as BN groups them.
# tr-begin
const REGIONS := {"Torso": ["torso"], "Head": ["head"], "Eyes": ["eyes"], "Mouth": ["mouth"], "Arms": ["arm_l", "arm_r"],
	"Hands": ["hand_l", "hand_r"], "Legs": ["leg_l", "leg_r"], "Feet": ["foot_l", "foot_r"]}
# tr-end

static var _portion_cache := {}


static func is_armor(id: String) -> bool:
	return Content.item(id).get("type", "") in ["ARMOR", "TOOL_ARMOR"]


static func _parts(names) -> Array:
	var out: Array = []
	for n in Content.as_array(names):
		n = str(n)
		if GROUPS.has(n):
			out.append_array(GROUPS[n])
		elif n in PARTS:
			out.append(n)
	return out


## [{parts, coverage, enc, max_enc}] for an item.
static func portions(id: String) -> Array:
	if _portion_cache.has(id):
		return _portion_cache[id]
	var o := Content.item(id)
	var out: Array = []
	if o.has("armor_portion_data"):
		for p in o.armor_portion_data:
			if typeof(p) == TYPE_DICTIONARY:
				var e := Content.num(p.get("encumbrance", 0))
				out.append({"parts": _parts(p.get("covers", [])), "coverage": Content.num(p.get("coverage", 0)),
					"enc": e, "max_enc": Content.num(p.get("max_encumbrance", e), e)})
	elif o.has("covers"):
		var e := Content.num(o.get("encumbrance", 0))
		out.append({"parts": _parts(o.covers), "coverage": Content.num(o.get("coverage", 0)), "enc": e,
			"max_enc": Content.num(o.get("max_encumbrance", e), e)})
	_portion_cache[id] = out
	return out


## Resistance of an item against bash / cut / bullet damage.
static func resist(id: String, dtype: String) -> float:
	var o := Content.item(id)
	var r = o.get("resistance", {})
	if typeof(r) == TYPE_DICTIONARY and r.has(dtype):
		return Content.num(r[dtype])
	var mats := Content.as_array(o.get("material", []))
	if mats.is_empty():
		return 0.0
	var total := 0.0
	for m in mats:
		total += Content.num(Content.materials.get(str(m), {}).get(dtype + "_resist", 0))
	return total / mats.size() * Content.num(o.get("material_thickness", 1), 1.0)


## BN layers: skin-tight under normal clothes under belted/outer gear.
static func layer(id: String) -> int:
	var f := Content.as_array(Content.item(id).get("flags", []))
	if "SKINTIGHT" in f:
		return 0
	if "OUTER" in f:
		return 3
	if "BELTED" in f or "WAIST" in f:
		return 2
	return 1


static func sort_worn(worn: Array) -> void:
	worn.sort_custom(func(a, b): return layer(a.id) < layer(b.id))


## Encumbrance per body part. Non-rigid storage gets heavier as it fills,
## from encumbrance up to max_encumbrance, like BN.
static func encumbrance(s) -> Dictionary:
	var enc := {}
	for p in PARTS:
		enc[p] = 0.0
	var fill := 0.0
	var cap: float = s.volume_capacity_ml()
	if cap > 0.0:
		fill = clamp(s.carried_volume_ml() / cap, 0.0, 1.0)
	var per_layer := {}
	for it in s.worn:
		var o := Content.item(it.id)
		if not is_armor(it.id):
			# a gun worn on its sling (CBN: it encumbers the torso by its volume)
			enc["torso"] = enc.get("torso", 0.0) + load("res://scripts/game/holsters.gd").sling_enc(it)
			continue
		var storage := Units.volume_ml(o.get("storage", 0))
		for p in portions(it.id):
			var e: float = p.enc
			if storage > 0.0 and not o.get("rigid", false):
				e = lerp(p.enc, p.max_enc, fill)
			for part in p.parts:
				enc[part] += e
				var key := "%s|%d" % [part, layer(it.id)]
				per_layer[key] = per_layer.get(key, 0) + 1
	# layering: every extra item on the same layer of a part adds a little
	for key in per_layer:
		if per_layer[key] > 1:
			enc[key.get_slice("|", 0)] += 2.0 * (per_layer[key] - 1)
	return enc


static func region_enc(enc: Dictionary, region: String) -> float:
	var parts: Array = REGIONS[region]
	var t := 0.0
	for p in parts:
		t += enc[p]
	return t / parts.size()


## Picks where a hit lands (BN hit_size for same-size attackers).
static func hit_part() -> String:
	var weights := {}
	var total := 0.0
	for p in PARTS:
		var bp: Dictionary = Content.body_parts.get(p, {})
		var hs = bp.get("hit_size_relative", [0, 5, 5])
		var w := Content.num(hs[1] if typeof(hs) == TYPE_ARRAY and hs.size() > 1 else bp.get("hit_size", 5), 5.0)
		weights[p] = w
		total += w
	var r := randf() * total
	for p in PARTS:
		r -= weights[p]
		if r <= 0.0:
			return p
	return "torso"


## Reduces incoming damage by the clothing over the part that was hit
## (outer layers first, each roll against its coverage).
static func absorb(s, dmg: float, dtype: String) -> float:
	var part := hit_part()
	var worn: Array = s.worn.duplicate()
	worn.reverse()
	for it in worn:
		for p in portions(it.id):
			if part in p.parts and randf() * 100.0 < p.coverage:
				dmg -= resist(it.id, dtype)
				break
		if dmg <= 0.0:
			return 0.0
	# Thick-Skinned / Thin-Skinned: CBN armor 2 against physical harm
	if dtype in ["bash", "cut", "stab", "bullet"] and s.get("traits") != null:
		dmg = maxf(0.0, dmg - load("res://scripts/game/traits.gd").armor(s))
	# bionics: alloy plating on that part, the defence systems while on
	if s.get("bionics") != null and not s.bionics.is_empty() and dmg > 0.0:
		var B = load("res://scripts/game/bionics.gd")
		var bt: String = "cut" if dtype == "stab" else dtype
		dmg = maxf(0.0, dmg - B.protection(s, part, bt) + load("res://scripts/game/enchant.gd").add(s, "ARMOR_" + dtype.to_upper()))
		if dtype == "bullet" and B.is_on(s, "bio_ads"):
			dmg *= float(B.cfg().get("ads_bullet_mult", 0.5))
		if dtype == "bash" and B.is_on(s, "bio_shock_absorber"):
			dmg *= float(B.cfg().get("shock_absorber_mult", 0.75))
	return dmg


## Summary used by the UI: average protection over the body, weighted by hit size.
static func protection_summary(s) -> Dictionary:
	var out := {"bash": 0.0, "cut": 0.0, "bullet": 0.0}
	var total := 0.0
	for part in PARTS:
		var bp: Dictionary = Content.body_parts.get(part, {})
		var hs = bp.get("hit_size_relative", [0, 5, 5])
		var w := Content.num(hs[1] if typeof(hs) == TYPE_ARRAY and hs.size() > 1 else 5, 5.0)
		total += w
		for dt in out:
			var prot := 0.0
			for it in s.worn:
				for p in portions(it.id):
					if part in p.parts:
						prot += resist(it.id, dt) * p.coverage / 100.0
						break
			out[dt] += prot * w
	for dt in out:
		out[dt] = out[dt] / max(1.0, total)
	return out
