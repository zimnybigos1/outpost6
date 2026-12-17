## Needs and health: food, water, sleep, temperature,
## wounds (bleeding, bites, infection), sickness (vitamin deficiencies, flu)
## and morale. State lives on the survivor; these functions update it.
## Effects use CBN effect_type ids so their names come from CBN data.
extends RefCounted
const Prof = preload("res://scripts/core/prof.gd")

const Medicine = preload("res://scripts/game/medicine.gd")
const Traits = preload("res://scripts/game/traits.gd")

const ItemGroups = preload("res://scripts/core/itemgroups.gd")
const Supplies = preload("res://scripts/game/supplies.gd")
const Units = preload("res://scripts/core/units.gd")
const Req = preload("res://scripts/core/requirements.gd")

const VITAMINS := ["vitA", "vitB", "vitC", "iron", "calcium"]


static func cfg() -> Dictionary:
	return Content.balance().get("needs", {})


static func c(key: String, default_v):
	return cfg().get(key, default_v)


static func init(s) -> void:
	s.kcal_deficit = 300.0
	s.thirst = 30.0
	s.fatigue = 40.0
	s.vit = {}
	for v in VITAMINS:
		s.vit[v] = 0.0
	s.effects = {}
	s.morale_events = []
	s.morale = 0
	s.morale_parts = []
	s.feels_like = 18.0
	var sched := str(c("default_schedule", "SSSSSSWWWWWWBWWWWWBWWWSS"))
	s.schedule = []
	for i in 24:
		s.schedule.append(sched[i] if i < sched.length() else "W")


# --------------------------------------------------------------- effects

static func has(s, id: String) -> bool:
	return s.effects.has(id)


static func intensity(s, id: String) -> int:
	return int(s.effects[id].i) if s.effects.has(id) else 0


static func add_effect(s, id: String, i: int = 1, duration_h: float = -1.0) -> void:
	# traits that spare them (Infection Immune, Poison Resistant) or shorten it
	var fd: float = Traits.filter_effect(s, id, duration_h)
	if fd == 0.0:
		return
	duration_h = fd
	var was: bool = s.effects.has(id)
	if was:
		s.effects[id].i = max(int(s.effects[id].i), i)
		if duration_h > 0.0:
			s.effects[id].t = max(float(s.effects[id].t), duration_h * 3600.0)
	else:
		s.effects[id] = {"i": i, "t": duration_h * 3600.0 if duration_h > 0.0 else -1.0, "age": 0.0}
		if id in ["bleed", "infected", "o6_flu"]:
			Game.alert("hurt", "%s: %s." % [s.sname, Content.effect_name(id, i)], Color(1, 0.65, 0.45), s.cell())


## Called by combat when a survivor is hurt.
static func on_wounded(s, dmg: float, kind: String) -> void:
	if kind in ["cut", "bullet", "bite", "stab"]:
		var p: float = float(c("bleed_chance_per_10_damage", 0.25)) * dmg / 10.0
		if randf() < p:
			add_effect(s, "bleed", clampi(int(dmg / 12.0) + 1, 1, 3))
	# BN: a bite that gets through gives a deep bite one time in (14 - damage)
	if kind == "bite" and dmg > 0.0 and not s.effects.has("bite"):
		var one_in: float = max(1.0, float(c("deep_bite_one_in", 14)) - dmg)
		if randf() < 1.0 / one_in:
			add_effect(s, "bite", 1)
			s.effects["bite"].age = 0.0
			Game.alert("hurt", Lang.t("%s has a deep bite. Disinfect it within %d hours to prevent infection.") % [s.sname, int(c("bite_to_infection_hours", 6))], Color(1, 0.65, 0.45), s.cell())


static func add_morale(s, id: String, value: float, hours: float, arg: String = "", by_arg := false) -> void:
	for e in s.morale_events:
		if e.id == id and (not by_arg or str(e.get("arg", "")) == arg):
			e.value = value if abs(value) > abs(e.value) else e.value
			e.t = max(float(e.t), hours * 3600.0)
			return
	s.morale_events.append({"id": id, "arg": arg, "value": value, "t": hours * 3600.0})


## Has this mood now (of this thing, if `arg` isn't "": enjoyed the pool table).
static func has_morale(s, id: String, arg: String = "") -> bool:
	for e in s.morale_events:
		if e.id == id and (arg == "" or str(e.get("arg", "")) == arg) and float(e.get("t", 0.0)) > 0.0:
			return true
	return false


# ------------------------------------------------------------ simulation

static func is_indoors(world, cell: Vector2i) -> bool:
	if world.map.indoors(cell):
		return true
	# under a vehicle's roof (CBN: a roof keeps the rain and the wind off)
	return not world.map.veh_cells.is_empty() and load("res://scripts/vehicles/vehicle_systems.gd").roof_over(world, cell) != null


static func clothing_warmth(s) -> float:
	var w := 0.0
	for it in s.worn:
		w += float(Content.item(it.id).get("warmth", 0))
	return w


## Called with elapsed game seconds (about once per real second).
static func tick(s, gdt: float) -> void:
	var world = s.world
	var h := gdt / 3600.0
	var _pn := Prof.td()
	var asleep: bool = s.sleeping
	# --- food, water, sleep
	var activity := 0.8 if asleep else (1.2 if s.working or s.moving else 1.0)
	s.kcal_deficit += float(c("kcal_per_day", 2500)) / 24.0 * h * activity * Traits.kcal_mult(s)
	var thirst_mult := 1.0
	if s.feels_like > float(c("hot", 32)):
		thirst_mult = 1.6
	s.thirst += float(c("quench_per_day", 500)) / 24.0 * h * thirst_mult * (0.7 if asleep else 1.0) * Traits.thirst_mult(s)
	if asleep:
		var rec := float(c("sleep_recovery_bed", 50)) if s.bed.x >= 0 else float(c("sleep_recovery_floor", 30))
		s.fatigue = max(0.0, s.fatigue - rec * h * Traits.sleep_mult(s))
	else:
		s.fatigue += float(c("fatigue_per_hour", 12)) * h * (1.15 if s.working else 1.0) * Traits.fatigue_mult(s, s.working or s.moving)
	_pn = Prof.add("n.food", _pn)
	# --- vitamins (CBN: one unit lost per "rate")
	for v in VITAMINS:
		var vd: Dictionary = Content.vitamins.get(v, {})
		var rate := Units.time_s(vd.get("rate", "15 m"))
		s.vit[v] = max(float(vd.get("min", -12000)), s.vit[v] - gdt / max(1.0, rate))
		var dz: Array = vd.get("disease", [])
		var lvl := 0
		for k in dz.size():
			var rng_v: Array = dz[k]
			if s.vit[v] <= float(rng_v[0]):
				lvl = k + 1
		var eff := str(vd.get("deficiency", ""))
		if eff != "":
			if lvl > 0:
				s.effects[eff] = {"i": lvl, "t": -1.0, "age": 0.0}
			else:
				s.effects.erase(eff)
	_pn = Prof.add("n.vitamins", _pn)
	# --- temperature
	var cell: Vector2i = s.cell()
	var indoors := is_indoors(world, cell)
	var feels: float = world.env.temperature + clothing_warmth(s) * float(c("clothing_warmth_factor", 0.15))
	if indoors:
		feels += float(c("indoor_bonus", 7))
	feels += load("res://scripts/game/fire.gd").heat_at(world, cell)
	if world.grid != null and not world.grid.heaters.is_empty():
		feels += world.grid.heat_at(cell)
	if not world.map.veh_cells.is_empty():
		feels += load("res://scripts/vehicles/vehicle_systems.gd").warmth_at(world, cell)
	if asleep and s.bed.x >= 0:
		feels += world.bed_warmth(s.bed) / float(c("bed_warmth_divisor", 300))
	feels += Traits.warmth(s)
	# climate control and heat sinks (bionics), CLIMATE_CONTROL enchantments
	s.set_meta("feels_raw", feels)   # (before climate control: whether it's needed)
	if s.get("bionics") != null and not s.bionics.is_empty():
		var B = load("res://scripts/game/bionics.gd")
		if B.is_on(s, "bio_climate") or load("res://scripts/game/enchant.gd").add(s, "CLIMATE_CONTROL") > 0.0:
			feels = clampf(feels, 12.0, 26.0)
		elif B.is_on(s, "bio_heatsink"):
			feels = minf(feels, 26.0)
	s.feels_like = feels
	var cold := 0
	if feels < float(c("freezing", -2)):
		cold = 3
	elif feels < float(c("cold", 6)):
		cold = 2
	elif feels < float(c("chilly", 12)):
		cold = 1
	if cold > 0:
		s.effects["cold"] = {"i": cold, "t": -1.0, "age": 0.0}
	else:
		s.effects.erase("cold")
	_pn = Prof.add("n.warmth", _pn)
	# --- wounds and sickness
	var hp_delta := 0.0
	for id in s.effects.keys():
		var e: Dictionary = s.effects[id]
		e.age += gdt
		if e.t > 0.0:
			e.t -= gdt * Traits.effect_decay_mult(s, id)
			if e.t <= 0.0:
				s.effects.erase(id)
				if id == "antibiotic" and s.effects.has("infected"):
					s.effects.erase("infected")
					add_effect(s, "recover", 1, 24.0)
					Game.note("other", Lang.t("%s has fought off the infection.") % s.sname, Color(0.6, 1, 0.6))
				continue
	if s.effects.has("bleed"):
		var b: Dictionary = s.effects.bleed
		hp_delta -= float(c("bleed_hp_per_hour", 4.0)) * b.i * h
		if randf() < 0.3 * h:
			b.i -= 1
			if b.i <= 0:
				s.effects.erase("bleed")
	if s.effects.has("bite") and not s.effects.has("disinfected"):
		if s.effects.bite.age > float(c("bite_to_infection_hours", 6)) * 3600.0:
			s.effects.erase("bite")
			add_effect(s, "infected", 1)
	if s.effects.has("infected"):
		var inf: Dictionary = s.effects.infected
		if not s.effects.has("antibiotic"):
			inf.i = clampi(1 + int(inf.age / (float(c("infection_stage_hours", 24)) * 3600.0)), 1, 3)
			var per: Array = c("infection_hp_per_hour", [1, 2, 4])
			hp_delta -= float(per[inf.i - 1]) * h
	if s.effects.has("o6_flu"):
		hp_delta -= 0.3 * h
		for o in world.survivors:
			if o != s and o.alive and not o.effects.has("o6_flu") and o.position.distance_to(s.position) < world.map.T * 2.5:
				if randf() < float(c("flu_contagion_per_hour", 0.04)) * h:
					var fh: Array = c("flu_hours", [36, 72])
					add_effect(o, "o6_flu", 1, randf_range(float(fh[0]), float(fh[1])))
	# --- starving / dehydration / freezing
	if s.kcal_deficit > float(c("starving", 4000)):
		hp_delta -= float(c("starving_hp_per_hour", 2.0)) * h
	if s.thirst > float(c("dehydrated", 500)):
		hp_delta -= float(c("dehydrated_hp_per_hour", 4.0)) * h
	if cold >= 3:
		hp_delta -= 2.0 * h
	# --- healing
	var can_heal: bool = s.kcal_deficit < float(c("starving", 4000)) and s.thirst < float(c("dehydrated", 500)) and not s.effects.has("bleed")
	if can_heal and hp_delta >= 0.0:
		var regen := float(c("regen_sleep_per_hour", 3.0)) if asleep else float(c("regen_awake_per_hour", 1.0))
		if s.effects.has("bandaged"):
			regen *= 2.0
		if asleep and s.bed.x >= 0:
			regen *= 1.5
		regen *= 1.0 + 0.1 * s.skill("firstaid")
		var hb := intensity(s, "hypovitB")
		regen *= [1.0, 0.6, 0.25, 0.0][clampi(hb, 0, 3)]
		regen *= Traits.heal_mult(s, asleep)
		hp_delta += regen * h
	if hp_delta != 0.0:
		s.hp = min(s.max_hp, s.hp + hp_delta)
		if s.hp <= 0.0 and s.alive:
			s.death_cause = _cause(s)
			s.die()
			return
	_pn = Prof.add("n.health", _pn)
	Medicine.tick(s, gdt)
	_pn = Prof.add("n.medicine", _pn)
	Traits.tick(s, gdt)
	_pn = Prof.add("n.traits", _pn)
	_update_morale(s, gdt)
	_pn = Prof.add("n.morale", _pn)
	_update_stats(s)
	Prof.add("n.stats", _pn)


static func _cause(s) -> String:
	if s.effects.has("infected"):
		return Lang.t("an infection")
	if s.effects.has("bleed"):
		return Lang.t("blood loss")
	if s.thirst > float(c("dehydrated", 500)):
		return "dehydration"
	if s.kcal_deficit > float(c("starving", 4000)):
		return "starvation"
	if intensity(s, "cold") >= 3:
		return Lang.t("the cold")
	return Lang.t("their wounds")


static func _update_morale(s, gdt: float) -> void:
	var parts: Array = []
	var keep: Array = []
	for e in s.morale_events:
		e.t -= gdt
		if e.t > 0.0:
			keep.append(e)
			parts.append([Content.morale_text(e.id, e.arg), e.value])
	s.morale_events = keep
	var hg := hunger_level(s)
	if hg >= 2:
		parts.append([Content.morale_text("o6_morale_hungry"), -6.0 * (hg - 1)])
	var th := thirst_level(s)
	if th >= 2:
		parts.append([Content.morale_text("o6_morale_thirsty"), -6.0 * (th - 1)])
	var ft := fatigue_level(s)
	if ft >= 2:
		parts.append([Content.morale_text("o6_morale_tired"), -5.0 * (ft - 1)])
	var cold := intensity(s, "cold")
	if cold > 0:
		parts.append([Content.morale_text("morale_cold"), -5.0 * cold])
	if s.feels_like > float(c("hot", 32)):
		parts.append([Content.morale_text("morale_hot"), -5.0])
	if s.hp < s.max_hp * 0.6:
		var hurt: float = 15.0 * (1.0 - s.hp / s.max_hp)
		hurt = max(0.0, hurt - s.painkiller * 0.5)
		if hurt > 0.5:
			var hm: float = Traits.hurt_morale(s, -hurt)
			parts.append([Content.morale_text("morale_perm_masochist") if hm > 0.0 else Content.morale_text("o6_morale_hurt"), hm])
	for mp in Medicine.effect_mods(s).morale:
		parts.append(mp)
	if s.effects.has("infected") or s.effects.has("o6_flu"):
		parts.append([Content.morale_text("o6_morale_sick"), -10.0])
	parts.append_array(Traits.morale_parts(s))
	var total := 0.0
	for p in parts:
		total += p[1]
	s.morale = int(clamp(total, -100.0, 100.0))
	s.morale_parts = parts


static func _update_stats(s) -> void:
	# every change, with its reason, for the stat tooltips (s.stat_why)
	var why := {"str": [], "dex": [], "int": [], "per": [], "speed": []}
	var d := {"str": 0, "dex": 0, "int": 0, "per": 0}
	var add := func(k: String, v: int, reason: String) -> void:
		if v != 0:
			d[k] += v
			why[k].append([reason, v])
	var pen := 0
	if s.morale <= int(c("morale_very_low", -50)):
		pen = -2
	elif s.morale <= int(c("morale_low", -20)):
		pen = -1
	for k in d.keys():
		add.call(k, pen, Lang.t("low morale"))
	var inf := intensity(s, "infected")
	add.call("str", -inf, "infection")
	add.call("dex", -inf, "infection")
	if intensity(s, "cold") >= 2:
		add.call("dex", -1, "cold")
	if s.kcal_deficit > float(c("starving", 4000)):
		add.call("str", -2, "starving")
	if s.thirst > float(c("dehydrated", 500)):
		add.call("per", -2, "dehydrated")
		add.call("int", -1, "dehydrated")
	if fatigue_level(s) >= 3:
		add.call("int", -2, "exhausted")
		add.call("per", -2, "exhausted")
	if s.effects.has("o6_flu"):
		add.call("str", -1, "flu")
	var sunp: int = Traits.sun_penalty(s)
	if sunp > 0:
		for k in ["str", "dex", "int", "per"]:
			add.call(k, -sunp, Lang.t("sunlight"))
	add.call("per", -max(0, intensity(s, "hypovitA") - 1), Lang.t("vitamin A deficiency"))
	add.call("str", -max(0, intensity(s, "anemia") - 1), "anemia")
	add.call("dex", -max(0, intensity(s, "scurvy") - 1), "scurvy")
	# effects with CBN stat mods (drugs, medicine, adrenaline, shakes…), one by one
	var em: Dictionary = Medicine.effect_mods(s)
	for id in s.effects:
		if id in Medicine.HANDLED:
			continue
		var et: Dictionary = Content.effects.get(id, {})
		if et.is_empty():
			continue
		var ei := int(s.effects[id].i)
		for k in ["str", "dex", "int", "per"]:
			add.call(k, int(round(Medicine._mod(et, k + "_mod", ei))), Content.effect_name(id, ei))
		var sp: float = Medicine._mod(et, "speed_mod", ei)
		if sp != 0.0:
			why.speed.append([Content.effect_name(id, ei), "%+d" % int(sp)])
	# bionics (Muscle Augmentation...), mutations (passive_mods) and what
	# their enchantments add
	if s.get("bionics") != null:
		for b in s.bionics:
			for sb in Content.as_array(Content.bionics.get(str(b.id), {}).get("stat_bonus", [])):
				if typeof(sb) == TYPE_ARRAY and sb.size() >= 2:
					add.call({"STR": "str", "DEX": "dex", "INT": "int", "PER": "per"}.get(str(sb[0]), "str"), int(sb[1]), Content.tr_name(Content.bionics[str(b.id)].get("name", b.id)))
		for t in s.traits:
			var pm = Traits.data(str(t)).get("passive_mods", {})
			if typeof(pm) == TYPE_DICTIONARY:
				for k2 in pm:
					var stk: String = {"str_mod": "str", "dex_mod": "dex", "int_mod": "int", "per_mod": "per"}.get(str(k2), "")
					if stk != "":
						add.call(stk, int(pm[k2]), Traits.name_of(str(t)))
		var E = load("res://scripts/game/enchant.gd")
		for pair in [["str", "STRENGTH"], ["dex", "DEXTERITY"], ["int", "INTELLIGENCE"], ["per", "PERCEPTION"]]:
			add.call(pair[0], int(round(E.add(s, pair[1]))), Lang.t("bionics and mutations"))
	s.st = max(1, s.base_stats.str + d.str)
	s.dx = max(1, s.base_stats.dex + d.dex)
	s.iq = max(1, s.base_stats.int + d.int)
	s.pe = max(1, s.base_stats.per + d.per)
	s.stat_mods = d
	var acc := {"m": 1.0}   # (a lambda can't change a float it captured)
	var mul := func(f: float, reason: String) -> void:
		if absf(f - 1.0) > 0.001:
			acc.m *= f
			why.speed.append([reason, "×%.2f" % f])
	if fatigue_level(s) >= 3:
		mul.call(0.85, "exhausted")
	if s.kcal_deficit > float(c("starving", 4000)):
		mul.call(0.85, "starving")
	if intensity(s, "cold") >= 3:
		mul.call(0.85, "freezing")
	if inf >= 2:
		mul.call(0.85, "infection")
	mul.call(Traits.sun_speed(s), Lang.t("out of the sun"))
	# leg and foot encumbrance slow you down; so does carrying too much
	mul.call(1.0 - clamp((s.enc("Legs") + s.enc("Feet") * 0.5) / 200.0, 0.0, 0.4), Lang.t("leg and foot encumbrance"))
	var over: float = s.carried_weight_g() / max(1.0, s.carry_capacity_g())
	if over > 1.0:
		mul.call(clamp(1.0 / over, 0.4, 1.0), Lang.t("carrying too much"))
	for t in s.traits:
		var o: Dictionary = Traits.data(t)
		if o.has("speed_modifier") or o.has("movecost_flatground_modifier"):
			mul.call(float(o.get("speed_modifier", 1.0)) / float(o.get("movecost_flatground_modifier", 1.0)), Traits.name_of(t))
	var ench_speed := 0.0
	if s.get("bionics") != null:
		for t in s.traits:
			var mc = Traits.data(str(t)).get("movecost_modifier", null)
			if mc != null and float(mc) > 0.0:
				mul.call(1.0 / float(mc), Traits.name_of(str(t)))
		var E2 = load("res://scripts/game/enchant.gd")
		mul.call(E2.mult(s, "SPEED"), Lang.t("bionics and mutations"))
		mul.call(1.0 / maxf(0.2, E2.mult(s, "MOVE_COST")), Lang.t("bionics and mutations"))
		ench_speed = E2.add(s, "SPEED")
		if load("res://scripts/game/bionics.gd").is_on(s, "bio_jointservo"):
			mul.call(1.1, Lang.t("joint servo"))
	if s.dx != 8:
		why.speed.push_front([Lang.t("dexterity %d") % s.dx, "%+d" % ((s.dx - 8) * 2)])
	s.speed = max(20.0, (100.0 + (s.dx - 8) * 2.0 + em.speed + ench_speed) * float(acc.m))
	s.stat_why = why


# ---------------------------------------------------------------- levels

## 0 fine, 1 hungry, 2 very hungry, 3 starving
static func hunger_level(s) -> int:
	if s.kcal_deficit >= float(c("starving", 4000)):
		return 3
	if s.kcal_deficit >= float(c("very_hungry", 1800)):
		return 2
	if s.kcal_deficit >= float(c("hungry", 700)):
		return 1
	return 0


static func thirst_level(s) -> int:
	if s.thirst >= float(c("dehydrated", 500)):
		return 3
	if s.thirst >= float(c("very_thirsty", 300)):
		return 2
	if s.thirst >= float(c("thirsty", 100)):
		return 1
	return 0


static func fatigue_level(s) -> int:
	if s.fatigue >= float(c("exhausted", 350)):
		return 3
	if s.fatigue >= float(c("very_tired", 250)):
		return 2
	if s.fatigue >= float(c("tired", 150)):
		return 1
	return 0


static func level_text(kind: String, lvl: int) -> String:
	var t := {"food": [Lang.t("Fed"), Lang.t("Hungry"), Lang.t("Very hungry"), Lang.t("Starving")], "water": [Lang.t("Hydrated"), Lang.t("Thirsty"), Lang.t("Very thirsty"), Lang.t("Dehydrated")],
		"rest": [Lang.t("Rested"), Lang.t("Tired"), Lang.t("Very tired"), Lang.t("Exhausted")]}
	return t[kind][clampi(lvl, 0, 3)]


# ----------------------------------------------------------------- food

static func food_value(id: String) -> Dictionary:
	var o := Content.item(id)
	return {"kcal": float(o.get("calories", 0)), "quench": float(o.get("quench", 0)), "fun": float(o.get("fun", 0)),
		"type": str(o.get("comestible_type", "")), "vit": o.get("vitamins", [])}


## Drugs (alcohol, sizzurp, Marloss…): a survivor takes them when told to,
## never as a meal or for thirst on their own.
static func is_drug(id: String) -> bool:
	var o := Content.item(id)
	if str(o.get("category", "")) in ["drugs", "mutagen"]:
		return true
	return not (str(o.get("addiction_type", "")) in ["", "caffeine", "alcohol"])


static func is_food(id: String) -> bool:
	var o := Content.item(id)
	if o.get("type", "") != "COMESTIBLE":
		return false
	if str(o.get("comestible_type", "")) == "MED":
		return false
	for f in Content.as_array(o.get("flags", [])):
		if f in ["NO_INGEST", "INEDIBLE", "UNSAFE_CONSUME", "RAW"]:
			return false
	return float(o.get("calories", 0)) > 0.0


static func is_drink(id: String) -> bool:
	var o := Content.item(id)
	if o.get("type", "") != "COMESTIBLE" or str(o.get("comestible_type", "")) == "MED":
		return false
	for f in Content.as_array(o.get("flags", [])):
		if f in ["NO_INGEST", "UNSAFE_CONSUME"]:
			return false
	return float(o.get("quench", 0)) > 10.0


## Sealed food packages that CBN opens with an uncraft (MREs).
static func is_food_package(id: String) -> bool:
	var o := Content.item(id)
	return str(o.get("category", "")) == "food" and Content.uncrafts.has(id)


static func unpack(id: String, rng: RandomNumberGenerator) -> Array:
	var u: Dictionary = Content.uncrafts.get(id, {})
	var req := Req.resolve(u)
	var out: Array = []
	for g in req.components:
		var a: Array = g[rng.randi() % g.size()]
		var inst: Dictionary = ItemGroups.make(a[0], int(a[1]))
		if Supplies.is_liquid(str(inst.id)):
			out.append_array(Supplies.in_default_container(str(inst.id), int(inst.n)))   # (a drink comes in something)
		else:
			out.append(inst)
	return ItemGroups._merge(out)


## Eats or drinks one portion (one charge) of an item instance.
static func consume_portion(s, id: String) -> void:
	var f := food_value(id)
	# BN: eating at a table (any FLAT_SURF furniture next to you) is nicer
	if f.kcal > 50.0 and s.world != null and s.world.map != null:
		var table := false
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				var tc: Vector2i = s.cell() + Vector2i(dx, dy)
				if s.world.map.in_bounds(tc) and s.world.map.has_furn(tc) and s.world.map.fi(tc).get("table", false):
					table = true
		if table:
			add_morale(s, "morale_ate_with_table", 3.0, 3.0)
	s.kcal_deficit = max(-500.0, s.kcal_deficit - f.kcal)
	s.thirst = max(-100.0, s.thirst - f.quench)
	for v in f.vit:
		if typeof(v) == TYPE_ARRAY and v.size() >= 2 and s.vit.has(str(v[0])):
			var vd: Dictionary = Content.vitamins.get(str(v[0]), {})
			var per_day: float = 86400.0 / max(1.0, Units.time_s(vd.get("rate", "15 m")))
			s.vit[str(v[0])] = min(float(vd.get("max", 3600)), s.vit[str(v[0])] + float(v[1]) * per_day / 100.0)
	var ua = Content.item(id).get("use_action", null)
	if typeof(ua) == TYPE_STRING:
		Medicine._named(s, ua)
	Medicine._stim_fun(s, Content.item(id))
	var fun: float = f.fun * Traits.food_fun_mult(s, f.fun)
	if fun > 0.0:
		add_morale(s, "morale_food_good", fun * 2.0, 6.0, Content.item_name(id))
	elif fun < 0.0:
		add_morale(s, "morale_food_bad", fun * 2.0, 4.0, Content.item_name(id))
	# their tastes and intolerances (CBN: meat, vegetables, fruit, grain, milk, junk food)
	for fm in Traits.food_morale(s, id):
		add_morale(s, str(fm[0]), float(fm[1]), 6.0, Content.item_name(id))


# ------------------------------------------------------------- medicine

static func apply_medicine(s, id: String) -> bool:
	var got: Array = []
	if Medicine.use_label(id) == "" or Medicine.use(s, id, got) != "":
		return false
	if not got.is_empty() and s.world != null:
		s.world.map.add_items(s._drop_cell(), got)   # a kit's contents go on the floor
	return true


static var _disinf: Array = []


## Everything that cleans a wound (antiseptic, alcohol wipes, first aid kits...).
static func disinfectants() -> Array:
	if _disinf.is_empty():
		var best: Array = []
		for id in Content.items:
			var ua = Content.item(id).get("use_action", {})
			if typeof(ua) == TYPE_ARRAY:
				for a in ua:
					if typeof(a) == TYPE_DICTIONARY and a.get("type", "") == "heal":
						ua = a
			if typeof(ua) != TYPE_DICTIONARY or ua.get("type", "") != "heal":
				continue
			var p: float = Content.num(ua.get("disinfectant_power", 0)) + Content.num(ua.get("bite", 0)) * 4.0
			if p > 0.0:
				best.append([id, p])
		best.sort_custom(func(a, b): return a[1] > b[1])
		for b in best:
			_disinf.append(b[0])
		for id in ["disinfectant", "alcohol_wipes", "1st_aid"]:
			if not id in _disinf and Content.items.has(id):
				_disinf.append(id)
	return _disinf


static var _heal_lists := {}


## Healing items by what they do (CBN "heal" use actions): "bleed" (stops
## bleeding: quikclot, bandages, gauze, even a rag), "bandage" (heals:
## bandages_power), best first.
static func healers(what: String) -> Array:
	if _heal_lists.is_empty():
		var bl: Array = []
		var bd: Array = []
		for id in Content.items:
			var ua = Content.item(id).get("use_action", {})
			if typeof(ua) == TYPE_ARRAY:
				for a in ua:
					if typeof(a) == TYPE_DICTIONARY and a.get("type", "") == "heal":
						ua = a
			if typeof(ua) != TYPE_DICTIONARY or ua.get("type", "") != "heal":
				continue
			var bp: float = Content.num(ua.get("bandages_power", 0))
			var bleed: float = Content.num(ua.get("bleed", 0))
			if bleed > 0.0:
				bl.append([id, bleed + bp * 0.01])
			if bp > 0.0:
				bd.append([id, bp])
		bl.sort_custom(func(a, b): return a[1] > b[1])
		bd.sort_custom(func(a, b): return a[1] > b[1])
		_heal_lists["bleed"] = bl.map(func(e): return e[0])
		_heal_lists["bandage"] = bd.map(func(e): return e[0])
	return _heal_lists.get(what, [])


## What medicine would help right now: [item ids in order of preference].
static func wanted_medicine(s) -> Array:
	var want: Array = []
	if s.effects.has("infected") and not s.effects.has("antibiotic"):
		want.append_array(["antibiotics", "weak_antibiotic"])
	if s.effects.has("bite"):
		want.append_array(disinfectants())
	if s.effects.has("bleed"):
		want.append_array(healers("bleed"))
		if not "1st_aid" in want and Content.items.has("1st_aid"):
			want.append("1st_aid")
	elif s.hp < s.max_hp * float(c("bandage_below_hp", 0.5)) and not s.effects.has("bandaged"):
		want.append_array(healers("bandage"))
		if not "1st_aid" in want and Content.items.has("1st_aid"):
			want.append("1st_aid")
	return want
