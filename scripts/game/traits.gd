## Traits: CBN's starting traits (mutations with "starting_trait"), as the
## Outpost 6 mod's rules allow (own/traits.json: a blacklist with reasons,
## and what each one does here). A survivor's traits are ids in `s.traits`;
## cosmetic ones (hair, eyes, skin, facial hair) in `s.appearance`.
##
## Effects are looked up where the thing happens (speed, HP, carrying,
## learning, healing, needs, sight and hearing, morale, food, combat…) by
## the helpers below, so they can be found by name: Traits.speed_mult(s)…
## Where CBN gives a number (hp_modifier, weight_capacity_modifier,
## packmule_modifier, dodge_modifier, metabolism_modifier, thirst_modifier,
## fatigue_modifier, healing_resting, reading_speed_multiplier, armor…) it's
## used as it is.
extends RefCounted



static func cfg() -> Dictionary:
	return Content.o6.get("o6_traits", {}).get("default", {})


static func data(id: String) -> Dictionary:
	return Content.mutations.get(id, {})


static func name_of(id: String) -> String:
	return Content.tr_name(data(id).get("name", id))


static func points(id: String) -> int:
	return int(data(id).get("points", 0))


static func description(id: String) -> String:
	return Content.tr_name(data(id).get("description", ""))


## What it does in Outpost 6 (from the mod's rules).
static func effect_text(id: String) -> String:
	return Lang.c(str(cfg().get("effects", {}).get(id, "")))


static func blacklist_reason(id: String) -> String:
	var bl: Dictionary = cfg().get("blacklist", {})
	if bl.has(id):
		return str(bl[id])
	if not is_appearance(id) and effect_text(id) == "" and data(id).get("starting_trait", false):
		return "not in Outpost 6 yet"
	return ""


static func _types(id: String) -> Array:
	return Content.as_array(data(id).get("types", []))


static func is_appearance(id: String) -> bool:
	if points(id) != 0:
		return false   # (Albino shares the skin tone slot, but it's a real trait)
	var at: Array = cfg().get("appearance_types", [])
	for t in _types(id):
		if at.has(t):
			return true
	return false


static var _all := []
static var _app := {}


## Every trait that can be picked, positive first, by points.
static func all() -> Array:
	if _all.is_empty():
		for id in Content.mutations:
			var o: Dictionary = Content.mutations[id]
			if o.get("starting_trait", false) and not is_appearance(id) and blacklist_reason(id) == "":
				_all.append(id)
		_all.sort_custom(func(a, b): return points(a) > points(b) or (points(a) == points(b) and name_of(a) < name_of(b)))
	return _all


## Trait ids CBN offers that Outpost 6 leaves out: {id: reason}.
static func left_out() -> Dictionary:
	var out := {}
	for id in Content.mutations:
		if Content.mutations[id].get("starting_trait", false) and not is_appearance(id):
			var r := blacklist_reason(id)
			if r != "":
				out[id] = r
	return out


## Appearance options: {type: [ids]} (hair_color, hair_style, eye_color…).
static func appearance_options() -> Dictionary:
	if _app.is_empty():
		for t in cfg().get("appearance_types", []):
			_app[t] = []
		for id in Content.mutations:
			if Content.mutations[id].get("starting_trait", false) and is_appearance(id):
				for t in _types(id):
					if _app.has(t):
						_app[t].append(id)
		for t in _app:
			_app[t].sort()
	return _app


static func type_name(t: String) -> String:
	return {"hair_color": Lang.t("Hair colour"), "hair_style": Lang.t("Hair style"), "eye_color": Lang.t("Eyes"), "skin_tone": Lang.t("Skin"), "facial_hair": Lang.t("Facial hair")}.get(t, t.capitalize())


## The short name of an appearance option ("Hair color: black" -> "black").
static func short_name(id: String) -> String:
	var n := name_of(id)
	return n.get_slice(": ", 1) if n.contains(": ") else n


## Can't be taken together (CBN cancels, either way, or a shared type).
static func conflicts(a: String, b: String) -> bool:
	if a == b:
		return false
	if Content.as_array(data(a).get("cancels", [])).has(b) or Content.as_array(data(b).get("cancels", [])).has(a):
		return true
	return false


static func conflict_with(list: Array, id: String) -> String:
	for t in list:
		if conflicts(str(t), id):
			return str(t)
	return ""


static func negative_points(list: Array) -> int:
	var n := 0
	for t in list:
		if points(t) < 0:
			n -= points(t)
	return n


static func cost(list: Array) -> int:
	var c := 0
	for t in list:
		c += points(t)
	return c


## Why it can't be added to these ("" if it can).
static func why_not_add(list: Array, id: String) -> String:
	if list.has(id):
		return Lang.t("already taken")
	var c := conflict_with(list, id)
	if c != "":
		return Lang.t("conflicts with %s") % name_of(c)
	if list.size() >= int(cfg().get("max_traits", 6)):
		return Lang.t("at most %d traits") % int(cfg().get("max_traits", 6))
	if points(id) < 0 and negative_points(list) - points(id) > int(cfg().get("max_negative_points", 12)):
		return Lang.t("at most %d points from negative traits") % int(cfg().get("max_negative_points", 12))
	return ""


## Random traits for someone met out there (recruits, strangers, bandits).
static func random_traits(rng: RandomNumberGenerator) -> Array:
	var nc: Dictionary = cfg().get("npc_traits", {})
	if rng.randf() < float(nc.get("chance_none", 0.25)):
		return []
	var n: int = rng.randi_range(1, int(nc.get("max", 3)))
	var pos: Array = all().filter(func(t): return points(t) > 0)
	var neg: Array = all().filter(func(t): return points(t) < 0 and points(t) >= -6)
	var out: Array = []
	var guard := 0
	while out.size() < n and guard < 40:
		guard += 1
		var pool: Array = neg if rng.randf() < float(nc.get("negative_chance", 0.5)) else pos
		if pool.is_empty():
			continue
		var t: String = pool[rng.randi() % pool.size()]
		if why_not_add(out, t) == "":
			out.append(t)
	return out


## A random look: one of each kind (facial hair: mostly men, and often none).
static func random_appearance(rng: RandomNumberGenerator, male: bool) -> Array:
	var out: Array = []
	var opts := appearance_options()
	for t in opts:
		var ids: Array = opts[t]
		if ids.is_empty():
			continue
		if t == "facial_hair":
			if not male or rng.randf() < 0.45:
				if ids.has("FACIAL_HAIR_NONE"):
					out.append("FACIAL_HAIR_NONE")
				continue
		out.append(ids[rng.randi() % ids.size()])
	return out


## What to draw for a look (CBN tileset overlay ids, in order): skin, then
## hair (colour and style together: mutation_hair_<colour>_<style>), then
## facial hair.
static func overlay_ids(app: Array) -> Array:
	var out: Array = []
	var colour := ""
	var style := ""
	var albino: bool = app.has("ALBINO")
	if albino:
		out.append("mutation_ALBINO")
	for id in app:
		if _types(id).has("skin_tone") and not albino and id != "ALBINO":
			out.append("mutation_" + id)
		elif _types(id).has("hair_color"):
			colour = str(id).trim_prefix("hair_")
		elif _types(id).has("hair_style"):
			style = str(id).trim_prefix("hair_")
	if style != "" and style != "BALD" and colour != "":
		# the tilesets have the common colours only
		colour = {"light_brown": "brown", "platinum_blond": "blond"}.get(colour, colour)
		out.append("mutation_hair_%s_%s" % [colour, style])
	for id in app:
		if _types(id).has("facial_hair") and id != "FACIAL_HAIR_NONE":
			out.append("mutation_" + id)
	return out


## Items CBN guarantees with a trait (glasses for the near-sighted…).
static func starting_items(list: Array) -> Array:
	var out: Array = []
	var si: Dictionary = cfg().get("starting_items", {})
	for t in list:
		for id in si.get(t, []):
			if Content.items.has(str(id)):
				out.append(str(id))
	return out


# ================================================================ effects

static func has(s, id: String) -> bool:
	var t = s.get("traits")
	return t != null and (t as Array).has(id)


static func _num(s, field: String, combine := "mult", base := 1.0) -> float:
	var v := base
	var t = s.get("traits")
	if t == null:
		return v
	for id in t:
		var o := data(id)
		if o.has(field):
			if combine == "mult":
				v *= float(o[field])
			else:
				v += float(o[field])
	return v


## Speed (QUICK, FLEET, SLOWRUNNER).
static func speed_mult(s) -> float:
	var m := _num(s, "speed_modifier")
	m /= _num(s, "movecost_flatground_modifier")
	return m


static func hp_mult(s) -> float:
	return maxf(0.2, _num(s, "hp_modifier", "add", 1.0) + _num(s, "hp_modifier_secondary", "add", 0.0))


static func carry_mult(s) -> float:
	return _num(s, "weight_capacity_modifier")


static func volume_mult(s) -> float:
	return _num(s, "packmule_modifier")


static func dodge_bonus(s) -> float:
	var d := _num(s, "dodge_modifier", "add", 0.0)
	if s.get("bionics") != null and load("res://scripts/game/bionics.gd").is_on(s, "bio_uncanny_dodge"):
		d += 4.0
	return d


static func melee_speed_mult(s) -> float:
	return _num(s, "attackcost_modifier")


## Damage taken per hit, after armour (THICKSKIN -2, THINSKIN +2).
static func armor(s) -> float:
	var a := 0.0
	var t = s.get("traits")
	if t == null:
		return 0.0
	for id in t:
		for e in Content.as_array(data(id).get("armor", [])):
			if typeof(e) == TYPE_DICTIONARY:
				a += float(e.get("physical", e.get("bash", 0)))
	return a


static func heal_mult(s, asleep: bool) -> float:
	var m := 1.0 + _num(s, "healing_resting" if asleep else "healing_awake", "add", 0.0)
	if s.get("bionics") != null and load("res://scripts/game/bionics.gd").is_on(s, "bio_leukocyte"):
		m *= 1.5
	return maxf(0.05, m)


static func kcal_mult(s) -> float:
	return maxf(0.2, 1.0 + _num(s, "metabolism_modifier", "add", 0.0)) * _recycler(s)


static func thirst_mult(s) -> float:
	return maxf(0.2, 1.0 + _num(s, "thirst_modifier", "add", 0.0)) * _recycler(s)


static func _recycler(s) -> float:
	return 0.8 if s.get("bionics") != null and load("res://scripts/game/bionics.gd").installed(s, "bio_recycler") else 1.0


## Tiring while awake (WAKEFUL, SLEEPY; GOODCARDIO, BADCARDIO while working).
static func fatigue_mult(s, exerting: bool) -> float:
	var m := 1.0 + _num(s, "fatigue_modifier", "add", 0.0)
	if exerting:
		if has(s, "GOODCARDIO"):
			m *= 0.8
		if has(s, "BADCARDIO"):
			m *= 1.25
	return maxf(0.1, m)


## How fast sleep rests them.
static func sleep_mult(s) -> float:
	var m := 1.0 + _num(s, "fatigue_regen_modifier", "add", 0.0)
	if has(s, "EASYSLEEPER"):
		m *= 1.2
	if has(s, "INSOMNIA"):
		m *= 0.75
	return m


## Feels warmer (BODYHAIR, HUNGER).
static func warmth(s) -> float:
	return (2.0 if has(s, "BODYHAIR") else 0.0) + (3.0 if has(s, "HUNGER") else 0.0)


## Skill learning.
static func learn_mult(s, skill: String) -> float:
	var m := 1.0
	if has(s, "FASTLEARNER"):
		m *= 1.5
	if has(s, "SLOWLEARNER"):
		m *= 0.67
	if has(s, "SAVANT"):
		var best := ""
		var bl := -1.0
		for k in s.skills:
			if float(s.skills[k]) > bl:
				bl = float(s.skills[k])
				best = k
		if skill != best:
			m *= 0.5
	if has(s, "PACIFIST") and skill in ["melee", "unarmed", "bashing", "cutting", "stabbing", "gun", "pistol", "rifle", "shotgun", "smg", "archery", "launcher", "throw"]:
		m *= 0.5
	return m


## Reading time (FASTREADER 0.8, SLOWREADER 1.3; far-sighted without reading glasses 2).
static func read_time_mult(s) -> float:
	var m := _num(s, "reading_speed_multiplier")
	if s.get("ench_ver") != null:
		m /= maxf(0.2, load("res://scripts/game/enchant.gd").mult(s, "READING_SPEED"))
	if has(s, "HYPEROPIC") and not _wears_flag(s, "FIX_FARSIGHT"):
		m *= 2.0
	return m


static func can_read(s) -> bool:
	return not has(s, "ILLITERATE")


static func craft_time_mult(s) -> float:
	return 1.25 if has(s, "HYPEROPIC") and not _wears_flag(s, "FIX_FARSIGHT") else 1.0


static func _wears_flag(s, f: String) -> bool:
	for it in s.worn:
		if Content.as_array(Content.item(it.id).get("flags", [])).has(f):
			return true
	return false


## Sight radius (tiles) for the fog.
static func sight(s, base: int) -> int:
	var r := base
	if has(s, "EAGLEEYED"):
		r += 10
	if s.get("bionics") != null and load("res://scripts/game/bionics.gd").installed(s, "bio_eye_optic"):
		r += 10   # (telescopic lenses)
	if has(s, "MYOPIC") and not _wears_flag(s, "FIX_NEARSIGHT"):
		r = mini(r, 12)
	return r


## Light needed to see by (the fog's DIM): night vision makes do with less.
static func dim(s, base: float) -> float:
	var nv := night_range(s) * 0.5
	return base / (1.0 + nv * 0.5) if nv > 0.0 else base


## Tiles they see even in the pitch dark (CBN night_vision_range; night
## vision bionics, glowing eyes...: enchantment NIGHT_VISION).
static func night_range(s) -> float:
	var nv := _num(s, "night_vision_range", "add", 0.0)
	if s.get("ench_ver") != null:
		nv += load("res://scripts/game/enchant.gd").add(s, "NIGHT_VISION")
	return nv


## Unseen monsters this close are heard.
static func hear(s, base: float) -> float:
	var m := _num(s, "hearing_modifier")
	if s.get("bionics") != null and load("res://scripts/game/bionics.gd").is_on(s, "bio_ears"):
		m *= 2.0   # (enhanced hearing)
	return base * m


## Zombies notice them this close even without seeing them (footsteps).
static func noticed_within(s, base: float) -> float:
	if s.get("bionics") != null:
		var B = load("res://scripts/game/bionics.gd")
		if B.is_on(s, "bio_cloak"):
			return base * 0.15
		if B.is_on(s, "bio_scent_mask"):
			base *= 0.7
	if has(s, "LIGHTSTEP"):
		return base * 0.5
	if has(s, "CLUMSY"):
		return base * 1.5
	return base


## Climbing over obstacles (move cost): PARKOUR 0.5, BADKNEES 1.25.
static func obstacle_mult(s) -> float:
	return _num(s, "movecost_obstacle_modifier")


static func fall_mult(s) -> float:
	return _num(s, "falling_damage_multiplier")


## Social: talking strangers into joining.
static func recruit_bonus(s) -> float:
	var b := 0.0
	if s.get("ench_ver") != null:
		b += load("res://scripts/game/enchant.gd").add(s, "PERSUADE") / 100.0
	if has(s, "LIAR"):
		b += 0.1
	if has(s, "PRETTY"):
		b += 0.05
	if has(s, "UGLY"):
		b -= 0.05
	return b


## Would they use this weapon? "" if yes, else why not.
static func refuses_weapon(s, id: String) -> String:
	if id == "" or not Content.is_gun(id):
		return ""
	var skill := str(Content.item(id).get("skill", ""))
	var primitive: bool = skill == "archery" or id.contains("sling") or id.contains("crossbow") or id.contains("bow")
	if has(s, "BRAWLER") and skill != "throw":
		return Lang.t("%s refuses to use ranged weapons") % s.sname
	if has(s, "GUNSHY") and not primitive:
		return Lang.t("%s refuses to use guns") % s.sname
	if has(s, "GUNNUT") and primitive:
		return Lang.t("%s only uses real guns") % s.sname
	return ""


## Would they wear this? "" if yes.
static func refuses_wear(s, id: String) -> String:
	# mutations that leave no room for some clothes (claws and gloves, a
	# shell and a shirt): CBN restricts_gear, unless the item allows it
	# (allowed_items flags, or soft gear where allow_soft_gear)
	var covers: Array = []
	for c in Content.as_array(Content.item(id).get("covers", [])):
		covers.append(str(c))
	for p in Content.as_array(Content.item(id).get("armor", [])):
		if typeof(p) == TYPE_DICTIONARY:
			for c2 in Content.as_array(p.get("covers", [])):
				covers.append(str(c2))
	if not covers.is_empty() and s.get("traits") != null:
		var iflags: Array = Content.as_array(Content.item(id).get("flags", []))
		for t in s.traits:
			var o := data(str(t))
			var rg: Array = Content.as_array(o.get("restricts_gear", []))
			if rg.is_empty():
				continue
			var hit := false
			for c3 in covers:
				if rg.has(c3) or (c3 == "hands" and (rg.has("hand_l") or rg.has("hand_r"))) or (c3 == "feet" and (rg.has("foot_l") or rg.has("foot_r"))) or (c3 == "arms" and (rg.has("arm_l") or rg.has("arm_r"))) or (c3 == "legs" and (rg.has("leg_l") or rg.has("leg_r"))):
					hit = true
			if not hit:
				continue
			var ok := false
			for af in Content.as_array(o.get("allowed_items", [])):
				if iflags.has(str(af)):
					ok = true
			if o.get("allow_soft_gear", false) and iflags.has("SOFT"):
				ok = true
			if not ok:
				return Lang.t("%s's %s leave no room for it") % [s.sname, name_of(str(t))]
	if has(s, "WOOLALLERGY"):
		for m in Content.as_array(Content.item(id).get("material", [])):
			if str(m) == "wool" or (typeof(m) == TYPE_DICTIONARY and str(m.get("type", "")) == "wool"):
				return Lang.t("%s is allergic to wool") % s.sname
	return ""


## Effects they're spared or that hit them differently.
static func filter_effect(s, id: String, duration_h: float) -> float:
	if id == "foodpoison" and (has(s, "POISRESIST") or eats_rotten(s)):
		return 0.0
	if id == "foodpoison" and has(s, "STRONGSTOMACH") and duration_h > 0.0:
		return duration_h * 0.5
	if id == "infected" and has(s, "INFRESIST"):
		return 0.0
	if id == "foodpoison" and s.get("bionics") != null and load("res://scripts/game/bionics.gd").installed(s, "bio_digestion"):
		return 0.0
	return duration_h if duration_h != 0.0 else -1.0


## Effects that wear off faster (TOLERANCE: alcohol and drugs).
static func effect_decay_mult(s, id: String) -> float:
	if has(s, "TOLERANCE") and id in ["drunk", "high", "stimulated", "depressants", "pkill1", "pkill2", "pkill3", "pkill_l", "cig"]:
		return 2.0
	return 1.0


# ---------------------------------------------------------------- food

## What a food is made of: meat (flesh, eggs), plant (vegetables, fruit,
## grain, nuts), junk (CBN materials and allergen flags).
static var _kinds := {}


static func food_kind(id: String) -> Dictionary:
	if _kinds.has(id):
		return _kinds[id]
	var o := Content.item(id)
	var mats: Array = []
	for m in Content.as_array(o.get("material", [])):
		mats.append(str(m.get("type", "")) if typeof(m) == TYPE_DICTIONARY else str(m))
	var flags: Array = Content.as_array(o.get("flags", []))
	var k := {
		"meat": mats.has("flesh") or mats.has("hflesh") or mats.has("iflesh") or mats.has("egg") or flags.has("ALLERGEN_MEAT") or flags.has("ALLERGEN_EGG"),
		"plant": mats.has("veggy") or mats.has("fruit") or mats.has("wheat") or mats.has("nut") or flags.has("ALLERGEN_VEGGY") or flags.has("ALLERGEN_FRUIT") or flags.has("ALLERGEN_WHEAT") or flags.has("ALLERGEN_NUT"),
		"junk": mats.has("junk") or flags.has("ALLERGEN_JUNK"),
		"carnivore_ok": flags.has("CARNIVORE_OK"),
	}
	_kinds[id] = k
	return k


## Can their stomach take it at all (CBN Carnivore: no plants; Herbivore: no
## meat; rotten food only for a Saprovore or Saprophage)?
static func diet_ok(s, id: String, rotten := false) -> bool:
	if rotten and not eats_rotten(s):
		return false
	var k := food_kind(id)
	if has(s, "CARNIVORE") and k.plant and not k.carnivore_ok:
		return false
	if has(s, "HERBIVORE") and k.meat:
		return false
	return true


static func eats_rotten(s) -> bool:
	return has(s, "SAPROVORE") or has(s, "SAPROPHAGE")


## Ruminant and Grazer: plants growing here make a meal (shrubs and
## underbrush; grass too for a grazer).
static func can_graze_on(s, ter_or_furn: String) -> bool:
	if not (has(s, "RUMINANT") or has(s, "GRAZER")):
		return false
	if ter_or_furn.contains("underbrush") or ter_or_furn.contains("shrub"):
		return true
	return has(s, "GRAZER") and ter_or_furn.contains("grass")


## Morale from eating it, for their traits: [[morale type, value]].
static func food_morale(s, id: String) -> Array:
	var out: Array = []
	var o := Content.item(id)
	var mats: Array = []
	for m in Content.as_array(o.get("material", [])):
		mats.append(str(m.get("type", "")) if typeof(m) == TYPE_DICTIONARY else str(m))
	var flags: Array = Content.as_array(o.get("flags", []))
	var meat: bool = mats.has("flesh") or mats.has("hflesh") or mats.has("iflesh")
	var veg: bool = mats.has("veggy")
	var fruit: bool = mats.has("fruit")
	var wheat: bool = mats.has("wheat")
	var milk: bool = mats.has("milk")
	var junk: bool = mats.has("junk") or flags.has("ALLERGEN_JUNK")
	if has(s, "VEGETARIAN") and (meat or flags.has("ALLERGEN_MEAT")):
		out.append(["morale_vegetarian", -15.0])
	if has(s, "MEATARIAN") and (veg or flags.has("ALLERGEN_VEGGY")):
		out.append(["morale_meatarian", -15.0])
	if has(s, "ANTIFRUIT") and (fruit or flags.has("ALLERGEN_FRUIT")):
		out.append(["morale_antifruit", -15.0])
	if has(s, "ANTIWHEAT") and (wheat or flags.has("ALLERGEN_WHEAT")):
		out.append(["morale_antiwheat", -15.0])
	if has(s, "LACTOSE") and (milk or flags.has("ALLERGEN_MILK")):
		out.append(["morale_lactose", -15.0])
	if has(s, "ANTIJUNK") and junk:
		out.append(["morale_antijunk", -10.0])
	if has(s, "PROJUNK2") and junk:
		out.append(["morale_sweettooth", 12.0])
	elif has(s, "PROJUNK") and junk:
		out.append(["morale_sweettooth", 6.0])
	return out


## Food fun, for their tastes (GOURMAND).
static func food_fun_mult(s, fun: float) -> float:
	if has(s, "GOURMAND"):
		return 1.5 if fun > 0.0 else 0.5
	return 1.0


static func book_fun(s, fun: float) -> float:
	if has(s, "LOVES_BOOKS"):
		return maxf(fun * 1.5, 1.0) if fun >= 0.0 else 1.0
	return fun


# ---------------------------------------------------------------- morale

## The "hurt" morale for their traits (PAINRESIST, MORE_PAIN, MASOCHIST).
static func hurt_morale(s, v: float) -> float:
	if has(s, "MASOCHIST"):
		return minf(8.0, -v * 0.5)
	if has(s, "PAINRESIST"):
		v *= 0.67
	if has(s, "MORE_PAIN"):
		v *= 1.25
	return v


## Standing morale from traits and where they are: [[label, value]].
static func morale_parts(s) -> Array:
	var out: Array = []
	var t = s.get("traits")
	if t == null or (t as Array).is_empty():
		return out
	var world = s.world
	if has(s, "OPTIMISTIC"):
		out.append([name_of("OPTIMISTIC"), 6.0])
	if has(s, "BADTEMPER"):
		out.append([name_of("BADTEMPER"), -6.0])
	if world == null or not s.alive:
		return out
	var c: Vector2i = s.cell()
	var indoors: bool = load("res://scripts/game/needs.gd").is_indoors(world, c)
	if has(s, "CLAUSTROPHOBIA") and indoors:
		out.append([Content.morale_text("o6_morale_indoors"), -8.0])
	if has(s, "AGORAPHOBIA") and not indoors:
		out.append([Content.morale_text("o6_morale_outdoors"), -8.0])
	if has(s, "NYCTOPHOBIA") and is_dark(s):
		out.append([Content.morale_text("o6_morale_dark"), -10.0])
	if (has(s, "ALBINO") or has(s, "SUNBURN")) and sunburn(s):
		out.append([Content.morale_text("o6_morale_sunburn"), -12.0 if has(s, "SUNBURN") else -6.0])
	if has(s, "NOMAD") and world.mode == "base":
		var days: float = (Game.time - float(s.trait_t.get("last_raid", Game.time))) / 86400.0
		if days >= 2.0:
			out.append([Content.morale_text("morale_perm_nomad"), -clampf(days - 1.0, 1.0, 20.0)])
	if has(s, "HOARDER"):
		var fill: float = s.carried_volume_ml() / maxf(1.0, s.volume_capacity_ml())
		if fill < 0.5:
			out.append([Content.morale_text("morale_perm_hoarder"), -round((0.5 - fill) * 30.0)])
	if has(s, "CLUTTER_INTOLERANT"):
		var n := clutter_near(s)
		if n >= 5:
			out.append([Content.morale_text("morale_clutter_intolerant"), -clampf(float(n) / 2.0, 2.0, 15.0)])
	if has(s, "PYROMANIA"):
		var since: float = (Game.time - float(s.trait_t.get("saw_fire", Game.time))) / 3600.0
		if near_fire(s):
			out.append([Content.morale_text("morale_pyromania_nearfire"), 5.0])
		elif since > 24.0:
			out.append([Content.morale_text("morale_pyromania_nofire"), -clampf((since - 24.0) / 4.0, 2.0, 20.0)])
	return out


static func is_dark(s) -> bool:
	return s.world.light_at(s.cell()) < 3.5


## How much sun is on them: 0 none (indoors, night), 1 outdoors by day,
## 2 outdoors with the sun out (sunny or clear).
static func sun_level(s) -> int:
	var world = s.world
	if world == null or world.lighting == null or world.lighting.daylight() < 50.0 or bool(s.get("on_expedition")):
		return 0
	if load("res://scripts/game/needs.gd").is_indoors(world, s.cell()):
		return 0
	var wx: String = str(world.env.weather) if world.get("env") != null and world.env != null else "sunny"
	return 2 if wx in ["sunny", "clear"] else 1


## Light-sensitive mutations (CBN Light Sensitive, Very Light Sensitive,
## Troglobite): all stats down by this much in the sun.
static func sun_penalty(s) -> int:
	var lv := sun_level(s)
	if lv == 0:
		return 0
	if has(s, "TROGLO3"):
		return 4 if lv == 2 else 3
	if has(s, "TROGLO2"):
		return lv
	if has(s, "TROGLO"):
		return 1 if lv == 2 else 0
	return 0


## Sunlight Dependent: slower out of the sun (a little in the shade, more
## in the dark). 1.0 for everyone else.
static func sun_speed(s) -> float:
	if not has(s, "SUNLIGHT_DEPENDENT") or s.world == null or sun_level(s) > 0:
		return 1.0
	return 0.9 if is_dark(s) else 0.95


static func near_fire(s) -> bool:
	return load("res://scripts/game/fire.gd").heat_at(s.world, s.cell()) > 0.5


## Loose items on the floor within 3 tiles.
static func clutter_near(s) -> int:
	var map = s.world.map
	var c: Vector2i = s.cell()
	var n := 0
	for dy in range(-3, 4):
		for dx in range(-3, 4):
			var p := c + Vector2i(dx, dy)
			if map.in_bounds(p) and not map.has_furn(p):   # (not what is on shelves and in lockers)
				n += map.items_at(p).size()
	return n


## Albino: outdoors in daylight with arms, head or legs uncovered.
static func sunburn(s) -> bool:
	var world = s.world
	if world.lighting == null or world.lighting.daylight() < 50.0:
		return false
	if load("res://scripts/game/needs.gd").is_indoors(world, s.cell()):
		return false
	var Armor = load("res://scripts/game/armor.gd")
	var cover := {}
	for it in s.worn:
		for p in Armor.portions(it.id):
			for part in p.parts:
				cover[part] = maxf(float(cover.get(part, 0.0)), float(p.coverage))
	for part in ["head", "arm_l", "arm_r", "leg_l", "leg_r", "torso"]:
		if float(cover.get(part, 0.0)) < 50.0:
			return true
	return false


# ---------------------------------------------------------------- events

## Once a game minute or so (Needs.tick): the traits that happen now and then.
static func tick(s, gdt: float) -> void:
	var t = s.get("traits")
	if t == null or (t as Array).is_empty() or not s.alive:
		return
	var Needs = load("res://scripts/game/needs.gd")
	var h := gdt / 3600.0
	var fighting: bool = s.target != null and is_instance_valid(s.target)
	if s.world.mode != "base" or s.on_expedition:
		s.trait_t["last_raid"] = Game.time
	if has(s, "PYROMANIA") and near_fire(s):
		s.trait_t["saw_fire"] = Game.time
	if (has(s, "ALBINO") or has(s, "SUNBURN")) and sunburn(s):
		s.hp = maxf(1.0, s.hp - (3.0 if has(s, "SUNBURN") else 0.5) * h)   # (Solar Sensitivity: it really burns)
	if has(s, "JITTERY"):
		if Needs.hunger_level(s) >= 1:
			Needs.add_effect(s, "shakes", 1, 0.25)
	if has(s, "NYCTOPHOBIA") and is_dark(s) and not s.sleeping:
		Needs.add_effect(s, "shakes", 1, 0.1)
	if has(s, "MOODSWINGS") and randf() < 0.25 * h:
		var v := randf_range(-20.0, 20.0)
		Needs.add_morale(s, "morale_moodswing", v, randf_range(2.0, 8.0))
	if has(s, "CHEMIMBALANCE") and randf() < 0.1 * h:
		match randi() % 3:
			0:
				s.kcal_deficit += 400.0
				Game.note("other", Lang.t("%s feels hungry all of a sudden.") % s.sname, Color(0.8, 0.8, 0.7))
			1:
				s.fatigue += 40.0
				Game.note("other", Lang.t("%s feels drained for no reason.") % s.sname, Color(0.8, 0.8, 0.7))
			_:
				Needs.add_morale(s, "morale_moodswing", randf_range(-15.0, 10.0), 4.0)
	if has(s, "NARCOLEPTIC") and not s.sleeping and randf() < 0.08 * h:
		s.stun_t = maxf(s.stun_t, randf_range(4.0, 10.0))
		Game.alert("hurt", Lang.t("%s suddenly nods off!") % s.sname, Color(1, 0.75, 0.5), s.cell())
	if has(s, "SCHIZOPHRENIC") and not s.sleeping and randf() < 0.15 * h:
		_hallucinate(s)
	if has(s, "ASTHMA") and fighting and not s.effects.has("asthma") and randf() < 3.0 * h:
		if s.has_item("inhaler") or s.has_item("oxygen_tank") or s.has_item("smoxygen_tank"):
			Game.note("other", Lang.t("%s takes a puff from the inhaler.") % s.sname, Color(0.75, 0.85, 1.0), s.cell())
		else:
			Needs.add_effect(s, "asthma", 2, 0.2)
			Game.alert("hurt", Lang.t("%s is having an asthma attack!") % s.sname, Color(1, 0.7, 0.45), s.cell())


static func _hallucinate(s) -> void:
	var lines := [
		Lang.t("%s swears they saw someone watching from the dark."),
		Lang.t("%s hears whispering that no one else can hear."),
		Lang.t("%s is sure the walls are breathing."),
		Lang.t("%s hears a horde coming, but there is nothing there."),
		Lang.t("%s keeps talking to someone who is not there."),
	]
	Game.note("other", lines[randi() % lines.size()] % s.sname, Color(0.85, 0.7, 1.0), s.cell())
	load("res://scripts/game/needs.gd").add_morale(s, "o6_morale_hallucination", -8.0, 3.0)


## Badly hurt (HIGH ADRENALINE): a rush, once every few hours.
static func on_hurt(s) -> void:
	if not has(s, "ADRENALINE") or s.hp > s.max_hp * 0.25 or s.hp <= 0.0:
		return
	if Game.time - float(s.trait_t.get("adrenaline", -1e9)) < 4.0 * 3600.0:
		return
	s.trait_t["adrenaline"] = Game.time
	load("res://scripts/game/needs.gd").add_effect(s, "adrenaline", 1, 5.0 / 60.0)
	Game.note("other", Lang.t("%s feels a surge of adrenaline!") % s.sname, Color(1, 0.85, 0.5), s.cell())


## They killed something.
static func on_kill(s, _victim) -> void:
	if s == null or not is_instance_valid(s) or s.get("traits") == null:
		return
	var Needs = load("res://scripts/game/needs.gd")
	if has(s, "KILLER"):
		Needs.add_morale(s, "morale_killer_has_killed", 4.0, 2.0)
	if has(s, "PACIFIST"):
		Needs.add_morale(s, "morale_killed_monster", -5.0, 6.0)


## Grief when a survivor dies: a multiplier for their traits.
static func grief_mult(s) -> float:
	if has(s, "PSYCHOPATH"):
		return 0.0
	if has(s, "SPIRITUAL"):
		return 0.5
	return 1.0


## Animals and them (ANIMALEMPATH: left alone; TERRIFYING: feared).
static func animals_ignore(s) -> bool:
	return has(s, "ANIMALEMPATH")


static func terrifying(s) -> bool:
	return has(s, "TERRIFYING")


## For the stat tooltips: [[label, text]] of what their traits change.
static func summary(s) -> Array:
	var out: Array = []
	for id in s.get("traits") if s.get("traits") != null else []:
		out.append([name_of(id), effect_text(id)])
	return out
