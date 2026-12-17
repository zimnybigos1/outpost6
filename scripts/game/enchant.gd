## Enchantments, after CBN: numbers a survivor's bionics and mutations
## change - strength, speed, night vision, armour, light... Each source is a
## CBN enchantment, inline ({"condition"/"conditions": "ALWAYS"/"ACTIVE"/
## "INACTIVE", "values": [{"value": "SPEED", "add": 10 / "multiply": 0.1}]})
## or by id (an "enchantment" object): a bionic's bio_enchantments and
## enchantments, a mutation's enchantments. ACTIVE ones count while the
## bionic is switched on (or the mutation is active).
##
## What Outpost 6 does with each value is where the number is used
## (needs.gd for stats and speed, survivor.gd for sight and light, combat for
## armour and aim...), through Enchant.add(s, "STRENGTH") and
## Enchant.mult(s, "SPEED"). The values it reads are in KNOWN.
extends RefCounted

const KNOWN := ["STRENGTH", "DEXTERITY", "PERCEPTION", "INTELLIGENCE", "SPEED", "MOVE_COST",
	"LUMINATION", "NIGHT_VISION", "RANGED_DISPERSION", "ARMOR_BASH", "ARMOR_CUT", "ARMOR_STAB",
	"ARMOR_BULLET", "ARMOR_HEAT", "ARMOR_ELEC", "CARRY_STORAGE", "FOOD_FUN", "READING_SPEED",
	"PAIN_GAIN", "NOISE", "CLIMATE_CONTROL", "INTIMIDATE", "PERSUADE", "LIE", "MAX_HP", "REGEN_HP",
	"ATTACK_SPEED", "FLASH_PROTECTION", "SIGHT_RANGE"]

static var _cache := {}   # survivor instance id -> [version, totals]


## Every enchantment in force for s: [enchantment dict].
static func active(s) -> Array:
	var out: Array = []
	for b in s.get("bionics") if s.get("bionics") != null else []:
		var bd: Dictionary = Content.bionics.get(str(b.id), {})
		var on: bool = bool(b.get("on", false))
		for e in Content.as_array(bd.get("bio_enchantments", [])) + Content.as_array(bd.get("enchantments", [])):
			var ed := _resolve(e)
			if _applies(ed, on):
				out.append(ed)
	var mact: Array = s.get("mut_active") if s.get("mut_active") != null else []
	for t in s.get("traits") if s.get("traits") != null else []:
		var md: Dictionary = Content.mutations.get(str(t), {})
		for e in Content.as_array(md.get("enchantments", [])) + Content.as_array(md.get("mut_enchantments", [])):
			var ed2 := _resolve(e)
			if _applies(ed2, mact.has(t)):
				out.append(ed2)
	return out


static func _resolve(e) -> Dictionary:
	if typeof(e) == TYPE_STRING:
		return Content.enchantments.get(e, {})
	return e if typeof(e) == TYPE_DICTIONARY else {}


static func _applies(e: Dictionary, on: bool) -> bool:
	if e.is_empty():
		return false
	var c = e.get("condition", e.get("conditions", "ALWAYS"))
	var cs: Array = Content.as_array(c) if c != null else ["ALWAYS"]
	if cs.is_empty():
		cs = ["ALWAYS"]
	for x in cs:
		match str(x):
			"ACTIVE":
				if not on:
					return false
			"INACTIVE":
				if on:
					return false
	return true


## {value: [add, multiply]} for s (cached until their bionics or mutations change).
static func totals(s) -> Dictionary:
	var key: int = s.get_instance_id()
	var ver: int = int(s.get("ench_ver")) if s.get("ench_ver") != null else 0
	if _cache.has(key) and int(_cache[key][0]) == ver:
		return _cache[key][1]
	var t := {}
	for e in active(s):
		for v in Content.as_array(e.get("values", [])):
			if typeof(v) != TYPE_DICTIONARY:
				continue
			var k := str(v.get("value", ""))
			if not t.has(k):
				t[k] = [0.0, 0.0]
			t[k][0] += Content.num(v.get("add", v.get("max", 0)))
			t[k][1] += Content.num(v.get("multiply", 0))
	_cache[key] = [ver, t]
	return t


static func add(s, k: String) -> float:
	return float(totals(s).get(k, [0.0, 0.0])[0])


static func mult(s, k: String) -> float:
	return 1.0 + float(totals(s).get(k, [0.0, 0.0])[1])


## base, changed: (base + add) x (1 + multiply).
static func apply(s, k: String, base: float) -> float:
	var t: Array = totals(s).get(k, [0.0, 0.0])
	return (base + float(t[0])) * (1.0 + float(t[1]))


## The flags enchantments give (CBN "flags": FLASH_PROTECTION...).
static func flags(s) -> Array:
	var out: Array = []
	for e in active(s):
		for f in Content.as_array(e.get("flags", [])):
			if not out.has(str(f)):
				out.append(str(f))
	return out


## Short words for a value, for the survivor sheet ("+2 Strength").
static func describe(e: Dictionary) -> PackedStringArray:
	var out: PackedStringArray = []
	for v in Content.as_array(e.get("values", [])):
		if typeof(v) != TYPE_DICTIONARY:
			continue
		var k := str(v.get("value", ""))
		if not k in KNOWN:
			continue
		var a := Content.num(v.get("add", v.get("max", 0)))
		var m := Content.num(v.get("multiply", 0))
		var nm: String = {"LUMINATION": Lang.t("light"), "NIGHT_VISION": Lang.t("night vision"), "RANGED_DISPERSION": Lang.t("aim spread"),
			"CARRY_STORAGE": Lang.t("carries (ml)"), "MOVE_COST": Lang.t("move cost"), "STRENGTH": Lang.t("Strength"), "DEXTERITY": Lang.t("Dexterity"),
			"INTELLIGENCE": Lang.t("Intelligence"), "PERCEPTION": Lang.t("Perception"), "SPEED": Lang.t("speed"), "READING_SPEED": Lang.t("reading speed"),
			"ARMOR_BASH": Lang.t("bash damage taken"), "ARMOR_CUT": Lang.t("cut damage taken"), "ARMOR_STAB": Lang.t("stab damage taken"), "ARMOR_BULLET": Lang.t("bullet damage taken")}.get(k, Lang.t(k.capitalize().to_lower()))
		if k in ["LUMINATION", "NIGHT_VISION"] and a > 0.0:
			out.append(nm + (Lang.t(" while on") if _active_only(e) else ""))
			continue
		if a != 0.0:
			out.append("%s %+d" % [nm, int(a)] if absf(a - roundf(a)) < 0.01 else "%s %+.1f" % [nm, a])
		if m != 0.0:
			out.append("%s %+d%%" % [nm, int(round(m * 100.0))])
	return out


static func _active_only(e: Dictionary) -> bool:
	var c = e.get("condition", e.get("conditions", "ALWAYS"))
	return Content.as_array(c).has("ACTIVE") if c != null else false
