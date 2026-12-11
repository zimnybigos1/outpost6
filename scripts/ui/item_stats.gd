## Stat columns for the storage list: which columns fit a category, and each
## column's value (to sort and filter by) and text. Values come from CBN data.
extends RefCounted

const Armor = preload("res://scripts/game/armor.gd")
const Units = preload("res://scripts/core/units.gd")
const Req = preload("res://scripts/core/requirements.gd")

## Key -> [header, width, tooltip]
# tr-begin
const COLUMNS := {
	"abash": ["Bash", 50, "Bash protection"],
	"acut": ["Cut", 46, "Cut protection"],
	"bullet": ["Bullet", 52, "Bullet protection"],
	"fire": ["Fire", 44, "Fire protection"],
	"acid": ["Acid", 44, "Acid protection"],
	"env": ["Env", 42, "Environmental protection (smoke, gas, spores...)"],
	"warmth": ["Warmth", 58, "Warmth"],
	"enc": ["Encumb.", 60, "Encumbrance (worst body part)"],
	"cover": ["Cover", 54, "Coverage % (best body part)"],
	"storage": ["Storage", 62, "Pocket storage, litres"],
	"bash": ["Bash", 48, "Bash damage"],
	"cut": ["Cut", 48, "Cut or pierce damage"],
	"tohit": ["To-hit", 50, "To-hit bonus"],
	"speed": ["Moves", 54, "Moves per attack (lower is faster)"],
	"gdmg": ["Gun dmg", 62, "Gun damage bonus"],
	"range": ["Range", 52, "Gun range bonus"],
	"cap": ["Rounds", 54, "Rounds per magazine"],
	"rate": ["Rate", 48, "Fire-rate multiplier (fastest mode)"],
	"admg": ["Ammo dmg", 70, "Ammo damage"],
	"ap": ["AP", 40, "Armor-piercing"],
	"kcal": ["kcal", 54, "Calories"],
	"quench": ["Quench", 58, "Quench"],
	"fun": ["Fun", 44, "Enjoyability"],
	"spoil": ["Spoils", 64, "Spoils in (days)"],
	"quals": ["Qualities", 160, "Tool qualities"],
	"skill": ["Skill", 110, "Skill the book teaches and up to which level"],
	"cvol": ["Holds", 56, "Liquid it holds, litres"],
	"vol": ["Volume", 56, "Volume, litres (each)"],
}
# tr-end

## Which columns go with which item category.
const BY_CATEGORY := {
	"clothing": ["abash", "acut", "bullet", "fire", "acid", "env", "warmth", "enc", "cover", "storage"],
	"weapons": ["bash", "cut", "tohit", "speed"],
	"guns": ["gdmg", "range", "cap", "rate"],
	"ammo": ["admg", "ap", "range"],
	"food": ["kcal", "quench", "fun", "spoil"],
	"cooking_ingredients": ["kcal", "quench", "fun", "spoil"],
	"drugs": ["fun", "spoil"],
	"tools": ["quals", "bash", "cut"],
	"tools_workshop": ["quals"],
	"tools_cooking": ["quals", "cvol"],
	"tools_farming": ["quals", "bash", "cut"],
	"tools_entry": ["quals"],
	"tools_chemistry": ["quals"],
	"books": ["skill"],
	"container": ["cvol", "storage", "vol"],
	"magazines": ["cap"],
}

const ALL := ["abash", "acut", "bullet", "fire", "acid", "env", "warmth", "enc", "cover", "storage", "bash", "cut", "tohit", "speed",
	"gdmg", "range", "cap", "rate", "admg", "ap", "kcal", "quench", "fun", "spoil", "quals", "skill", "cvol", "vol"]

const NA := -1e18   # "N/A": sorts last, hidden in the list


static func columns_for(cat: String, all: bool) -> Array:
	if all:
		return ALL
	return BY_CATEGORY.get(cat, [])


static func value(id: String, key: String) -> float:
	var o := Content.item(id)
	match key:
		"abash":
			return Armor.resist(id, "bash") if Armor.is_armor(id) else NA
		"acut":
			return Armor.resist(id, "cut") if Armor.is_armor(id) else NA
		"bullet":
			return Armor.resist(id, "bullet") if Armor.is_armor(id) else NA
		"fire", "acid":
			# BN: the materials' average, not scaled by thickness
			if not Armor.is_armor(id):
				return NA
			var r = o.get("resistance", {})
			if typeof(r) == TYPE_DICTIONARY and r.has(key):
				return Content.num(r[key])
			var mats := Content.as_array(o.get("material", []))
			if mats.is_empty():
				return 0.0
			var tot := 0.0
			for m in mats:
				tot += Content.num(Content.materials.get(str(m), {}).get(key + "_resist", 0))
			return tot / mats.size()
		"env":
			return Content.num(o.get("environmental_protection", 0)) if Armor.is_armor(id) else NA
		"warmth":
			return Content.num(o.get("warmth", 0)) if Armor.is_armor(id) else NA
		"enc":
			if not Armor.is_armor(id):
				return NA
			var e := 0.0
			for p in Armor.portions(id):
				e = max(e, float(p.enc))
			return e
		"cover":
			if not Armor.is_armor(id):
				return NA
			var c := 0.0
			for p in Armor.portions(id):
				c = max(c, float(p.coverage))
			return c
		"storage":
			return Units.volume_ml(o.storage) / 1000.0 if o.has("storage") else (_pockets_l(o) if _pockets_l(o) > 0.0 else NA)
		"bash":
			return Content.num(o.get("bashing", 0)) if _weapon(id, o) else NA
		"cut":
			return Content.num(o.get("cutting", 0)) if _weapon(id, o) else NA
		"tohit":
			if not _weapon(id, o):
				return NA
			var th = o.get("to_hit", 0)
			return Content.num(th) if typeof(th) != TYPE_DICTIONARY else 0.0
		"speed":
			if not _weapon(id, o):
				return NA
			return 65.0 + Content.item_volume_ml(id, 1) / 62.5 + Content.item_weight_g(id) / 60.0
		"gdmg":
			return Content.gun_info(id).damage_bonus if Content.is_gun(id) else NA
		"range":
			if Content.is_gun(id):
				return Content.gun_info(id).range_bonus
			if str(o.get("type", "")) == "AMMO":
				return float(Content.ammo_info(id).get("range", 0))
			return NA
		"cap":
			if Content.is_gun(id):
				return float(Content.gun_info(id).capacity)
			if str(o.get("type", "")) == "MAGAZINE":
				return Content.num(o.get("capacity", 0))
			return NA
		"rate":
			return Content.auto_rate_mult(id) if Content.is_gun(id) else NA
		"admg":
			return float(Content.ammo_info(id).get("damage", 0)) if str(o.get("type", "")) == "AMMO" else NA
		"ap":
			return float(Content.ammo_info(id).get("ap", 0)) if str(o.get("type", "")) == "AMMO" else NA
		"kcal":
			return Content.num(o.get("calories", 0)) if str(o.get("type", "")) == "COMESTIBLE" else NA
		"quench":
			return Content.num(o.get("quench", 0)) if str(o.get("type", "")) == "COMESTIBLE" else NA
		"fun":
			return Content.num(o.get("fun", 0)) if str(o.get("type", "")) == "COMESTIBLE" else NA
		"spoil":
			if not o.has("spoils_in"):
				return NA
			return Units.time_s(o.spoils_in) / 86400.0
		"quals":
			var best := 0.0
			for q in Content.as_array(o.get("qualities", [])):
				if typeof(q) == TYPE_ARRAY and q.size() >= 2:
					best = max(best, Content.num(q[1]))
			return best if best > 0.0 else NA
		"skill":
			return Content.num(o.get("max_level", 0)) if o.has("skill") else NA
		"cvol":
			var l: float = load("res://scripts/game/supplies.gd").container_ml(id) / 1000.0
			return l if l > 0.0 else NA
		"vol":
			return Content.item_volume_ml(id, 1) / 1000.0
	return NA


static func text(id: String, key: String) -> String:
	var v := value(id, key)
	if v <= NA * 0.5:
		return ""
	var o := Content.item(id)
	match key:
		"quals":
			var parts: PackedStringArray = []
			for q in Content.as_array(o.get("qualities", [])):
				if typeof(q) == TYPE_ARRAY and q.size() >= 2:
					parts.append("%s %d" % [Req.quality_name(str(q[0])), int(Content.num(q[1]))])
			return ", ".join(parts)
		"skill":
			var sk := str(o.get("skill", ""))
			return "%s %d" % [Content.tr_name(Content.skills.get(sk, {}).get("name", sk)), int(v)]
		"storage", "cvol", "vol":
			return "%.1f L" % v
		"spoil":
			return "%.1f d" % v if v < 10.0 else "%d d" % int(v)
		"abash", "acut", "bullet", "fire", "acid":
			return "%.1f" % v
		"rate":
			return "%.1fx" % v
		"fun", "tohit":
			return "%+d" % int(v)
	return str(int(round(v)))


## Worth fighting with (as the Wield action decides): not boots with bash 1.
static func _weapon(id: String, o: Dictionary) -> bool:
	return Content.item_category(id) == "weapons" or Content.num(o.get("bashing", 0)) + Content.num(o.get("cutting", 0)) > 4.0


static func _pockets_l(o: Dictionary) -> float:
	var l := 0.0
	for p in Content.as_array(o.get("pocket_data", [])):
		if typeof(p) == TYPE_DICTIONARY and str(p.get("pocket_type", "CONTAINER")) == "CONTAINER" and p.has("max_contains_volume"):
			l += Units.volume_ml(p.max_contains_volume) / 1000.0
	return l
