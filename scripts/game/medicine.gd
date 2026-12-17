## Healing items and drugs, driven by CBN use_action data.
##
## heal          bandages_power / disinfectant_power / bleed / bite / infect:
##               bandaging heals at once and doubles regeneration for a while,
##               disinfecting stops a bite turning into an infection.
## consume_drug  CBN effects (pkill*, cig, weed_high, meth, ...), stat_adjustments,
##               vitamins; needs a light for smoked drugs and a syringe for shots.
## named actions ALCOHOL*, CAFF, PKILL, SLEEP, XANAX, PROZAC, ADRENALINE_INJECTOR,
##               ANTIBIOTIC*, FLUMED, FLUSLEEP, THORAZINE, DATURA.
## Plus the comestible's "stim" and "fun". Drug effects give CBN base_mods /
## scaling_mods (str/dex/int/per/speed, morale) while they last. Painkillers
## dull the "hurt" morale penalty.
##
## CBN durations are scaled by o6_balance.drug_time_scale (the clock runs at
## colony-sim pace, so a 3-minute adrenaline rush would be over in 2 seconds).
extends RefCounted

const ItemGroups = preload("res://scripts/core/itemgroups.gd")
const Units = preload("res://scripts/core/units.gd")

## Effects whose stat penalties needs.gd already handles itself.
const HANDLED := ["infected", "cold", "hot", "o6_flu", "hypovitA", "hypovitB", "anemia", "scurvy", "bleed", "bite",
	"bandaged", "disinfected", "antibiotic", "wet"]
const PKILL := {"pkill1": 15.0, "pkill2": 30.0, "pkill3": 50.0, "pkill_l": 40.0}
const LIGHTS := ["lighter", "matches", "ref_lighter", "zippo", "firestarter"]


static func cfg() -> Dictionary:
	return Content.balance().get("medicine", {})


static func _scale_h(bn_seconds: float) -> float:
	var h := bn_seconds * float(cfg().get("drug_time_scale", 10.0)) / 3600.0
	return clamp(h, float(cfg().get("min_hours", 0.5)), float(cfg().get("max_hours", 24.0)))


static func _dur_s(v) -> float:
	if typeof(v) == TYPE_STRING:
		return Units.time_s(v)
	return Content.num(v, 600.0)   # CBN turns are seconds


static func _ua(id: String):
	return Content.item(id).get("use_action", null)


## Label for the "use" action of an item, or "" if it does nothing here.
static func use_label(id: String) -> String:
	var ml: String = load("res://scripts/game/mutations.gd").use_label(id)
	if ml != "":
		return ml   # (mutagen, serum, purifier)
	var o := Content.item(id)
	var ua = _ua(id)
	if typeof(ua) == TYPE_ARRAY and ua.size() > 0:
		ua = ua[0]
	if typeof(ua) == TYPE_DICTIONARY:
		match str(ua.get("type", "")):
			"heal":
				return Lang.t("Use")
			"consume_drug":
				return Lang.t("Smoke") if ua.has("lit_item") or ua.get("charges_needed", {}).has("fire") else (Lang.t("Inject") if ua.get("tools_needed", {}).has("syringe") else Lang.t("Take"))
			"unpack":
				return Lang.t("Unpack")
	elif typeof(ua) == TYPE_STRING and ua in ["ALCOHOL", "ALCOHOL_WEAK", "ALCOHOL_STRONG", "CAFF", "PKILL", "SLEEP", "XANAX", "PROZAC",
			"ADRENALINE_INJECTOR", "ANTIBIOTIC", "WEAK_ANTIBIOTIC", "STRONG_ANTIBIOTIC", "FLUMED", "FLUSLEEP", "THORAZINE", "DATURA"]:
		return Lang.t("Take")
	if str(o.get("comestible_type", "")) == "MED" and (Content.num(o.get("stim", 0)) != 0.0 or Content.num(o.get("fun", 0)) != 0.0):
		return Lang.t("Take")
	return ""


## What one of an item does for wounds: {hp, clean, infect} (hp with a
## first aid skill of `fa`).
static func heal_value(id: String, fa: float = 0.0) -> Dictionary:
	var ua = _ua(id)
	if typeof(ua) == TYPE_ARRAY:
		for a in ua:
			if typeof(a) == TYPE_DICTIONARY and str(a.get("type", "")) == "heal":
				ua = a
				break
	var out := {"hp": 0.0, "clean": 0.0, "infect": 0.0}
	if typeof(ua) == TYPE_DICTIONARY and str(ua.get("type", "")) == "heal":
		out.hp = maxf(0.0, Content.num(ua.get("bandages_power", 0))) * 3.0 * (1.0 + 0.15 * fa)   # (some CBN items have negative power: it showed "−478 HP")
		out.clean = 1.0 if Content.num(ua.get("disinfectant_power", 0)) > 0.0 or Content.num(ua.get("bite", 0)) > 0.0 else 0.0
		out.infect = 1.0 if Content.num(ua.get("infect", 0)) > 0.0 else 0.0
	elif typeof(ua) == TYPE_STRING and str(ua) in ["ANTIBIOTIC", "WEAK_ANTIBIOTIC", "STRONG_ANTIBIOTIC"]:
		out.infect = 1.0
	return out


## Uses one of an item. Returns "" on success, or why it can't be used.
## Unpacking returns the contents through `out_items`.
static func use(s, id: String, out_items: Array = []) -> String:
	var Mut = load("res://scripts/game/mutations.gd")
	if not Mut.use_of(id).is_empty():
		Game.note("other", Mut.use(s, id), Color(0.85, 0.7, 1.0), s.cell())
		return ""
	var o := Content.item(id)
	var ua = _ua(id)
	if typeof(ua) == TYPE_ARRAY and ua.size() > 0:
		ua = ua[0]
	var did := false
	if typeof(ua) == TYPE_DICTIONARY:
		match str(ua.get("type", "")):
			"heal":
				var why := _heal(s, ua)
				if why != "":
					return why
				did = true
			"consume_drug":
				var why := _drug(s, ua)
				if why != "":
					return why
				did = true
			"unpack":
				out_items.append_array(ItemGroups.roll(ua.get("group", ""), s.world.rng if s.world else RandomNumberGenerator.new()))
				return ""
	elif typeof(ua) == TYPE_STRING:
		did = _named(s, str(ua))
	if not did and use_label(id) == "":
		return Lang.t("cannot use that")
	_stim_fun(s, o)
	return ""


static func _heal(s, ua: Dictionary) -> String:
	var fa: float = s.skill("firstaid")
	var did := false
	var bleed := Content.num(ua.get("bleed", 0))
	if bleed > 0.0 and s.effects.has("bleed"):
		if randf() < bleed + 0.02 * fa:
			s.effects.erase("bleed")
		did = true
	var bp := Content.num(ua.get("bandages_power", 0))
	if bp > 0.0 and (s.hp < s.max_hp or not did):
		if s.hp >= s.max_hp and not s.effects.has("bleed"):
			return Lang.t("not hurt")
		s.hp = min(s.max_hp, s.hp + bp * 3.0 * (1.0 + 0.15 * fa))
		Needs().add_effect(s, "bandaged", int(bp), 6.0 + bp)
		did = true
	var dp := Content.num(ua.get("disinfectant_power", 0))
	if dp > 0.0 or Content.num(ua.get("bite", 0)) > 0.0:
		if s.effects.has("bite") or s.hp < s.max_hp or not did:
			Needs().add_effect(s, "disinfected", max(1, int(dp)), 6.0 + dp)
			if s.effects.has("bite"):
				s.effects.erase("bite")
				Game.note("combat", Lang.t("%s cleans the deep bite.") % s.sname, Color(0.6, 1, 0.6), s.cell())
			did = true
	if Content.num(ua.get("infect", 0)) > 0.0 and s.effects.has("infected") and randf() < Content.num(ua.get("infect", 0)) * 0.3:
		s.effects.erase("infected")
		did = true
	if not did:
		return Lang.t("not hurt")
	s.practice("firstaid", 6)
	return ""


static func _has_light(s) -> bool:
	for it in s.inventory:
		for l in LIGHTS:
			if str(it.id).contains(l):
				return true
		if Content.item(it.id).get("flags", []).has("FIRESTARTER") or Content.item_qualities(it.id).has("FIRESTARTER"):
			return true
	return false


static func _drug(s, ua: Dictionary) -> String:
	var cn = ua.get("charges_needed", {})
	if typeof(cn) == TYPE_DICTIONARY and cn.has("fire") and not _has_light(s):
		return Lang.t("needs a lighter or matches")
	var tn = ua.get("tools_needed", {})
	if typeof(tn) == TYPE_DICTIONARY:
		for t in tn:
			if str(t) == "apparatus":
				continue
			if not s.has_item(str(t)):
				return Lang.t("needs a ") + Content.item_name(str(t))
	for e in Content.as_array(ua.get("effects", [])):
		if typeof(e) == TYPE_DICTIONARY and Content.effects.has(str(e.get("id", ""))):
			add_drug_effect(s, str(e.id), int(e.get("intensity", 1)), _scale_h(_dur_s(e.get("duration", 600))))
	var sa = ua.get("stat_adjustments", {})
	if typeof(sa) == TYPE_DICTIONARY:
		s.kcal_deficit = max(-500.0, s.kcal_deficit + Content.num(sa.get("hunger", 0)) * 10.0)
		s.thirst = max(-100.0, s.thirst + Content.num(sa.get("thirst", 0)))
	for v in Content.as_array(ua.get("vitamins", [])):
		if typeof(v) == TYPE_ARRAY and v.size() >= 2 and s.vit.has(str(v[0])):
			s.vit[str(v[0])] = s.vit[str(v[0])] + Content.num(v[1]) * 60.0
	return ""


static func _named(s, ua: String) -> bool:
	match ua:
		"ALCOHOL_WEAK", "ALCOHOL", "ALCOHOL_STRONG":
			var n: int = {"ALCOHOL_WEAK": 1, "ALCOHOL": 2, "ALCOHOL_STRONG": 3}[ua]
			var cur := int(s.effects.get("drunk", {}).get("i", 0))
			add_drug_effect(s, "drunk", min(5, cur + n), 2.0 + n)
		"CAFF":
			Needs().add_effect(s, "stim", 5, 3.0)
			s.fatigue = max(0.0, s.fatigue - 40.0)
		"PKILL":
			add_drug_effect(s, "pkill1", 1, 3.0)
		"SLEEP", "FLUSLEEP":
			s.fatigue += 80.0
			if ua == "FLUSLEEP" and s.effects.has("o6_flu"):
				s.effects.o6_flu.t = float(s.effects.o6_flu.t) * 0.6
		"FLUMED":
			if s.effects.has("o6_flu"):
				s.effects.o6_flu.t = float(s.effects.o6_flu.t) * 0.6
		"XANAX":
			add_drug_effect(s, "took_xanax", 1, 6.0)
		"PROZAC":
			Needs().add_morale(s, "morale_feeling_good", 15.0, 12.0)
		"THORAZINE":
			s.fatigue += 40.0
		"ADRENALINE_INJECTOR":
			add_drug_effect(s, "adrenaline", 1, 0.5)
		"DATURA":
			add_drug_effect(s, "datura", 1, 4.0)
		"ANTIBIOTIC", "WEAK_ANTIBIOTIC", "STRONG_ANTIBIOTIC":
			var h: float = {"WEAK_ANTIBIOTIC": 18.0, "ANTIBIOTIC": 12.0, "STRONG_ANTIBIOTIC": 8.0}[ua]
			Needs().add_effect(s, "antibiotic", 1, h)
			s.practice("firstaid", 4)
		_:
			return false
	return true


static func _stim_fun(s, o: Dictionary) -> void:
	var stim := Content.num(o.get("stim", 0))
	if stim > 0.0:
		s.fatigue = max(0.0, s.fatigue - stim * 3.0)
		var cur := int(s.effects.get("stim", {}).get("i", 0))
		Needs().add_effect(s, "stim", cur + int(stim), clamp(stim * 0.25, 0.5, 6.0))
		s.effects.stim.i = cur + int(stim)
	elif stim < 0.0:
		s.fatigue += -stim * 2.0
	var fun := Content.num(o.get("fun", 0))
	if fun > 0.0 and str(o.get("comestible_type", "")) == "MED":
		Needs().add_morale(s, "morale_high", fun, clamp(fun * 0.3, 2.0, 8.0))


static func add_drug_effect(s, id: String, i: int, hours: float) -> void:
	Needs().add_effect(s, id, i, hours)
	if PKILL.has(id):
		s.painkiller = max(float(s.painkiller), PKILL[id])


static func Needs():
	return load("res://scripts/game/needs.gd")


# ----------------------------------------------------------- effects

static func _mod(et: Dictionary, key: String, i: int) -> float:
	var v := 0.0
	var b = et.get("base_mods", {}).get(key, null)
	if typeof(b) == TYPE_ARRAY and b.size() > 0:
		v += Content.num(b[0])
	var sc = et.get("scaling_mods", {}).get(key, null)
	if typeof(sc) == TYPE_ARRAY and sc.size() > 0:
		v += Content.num(sc[0]) * (i - 1)
	return v


## Stat, speed and morale changes from active CBN effects (drugs, etc.).
static func effect_mods(s) -> Dictionary:
	var out := {"str": 0.0, "dex": 0.0, "int": 0.0, "per": 0.0, "speed": 0.0, "morale": []}
	for id in s.effects:
		if id in HANDLED:
			continue
		var et: Dictionary = Content.effects.get(id, {})
		if et.is_empty():
			continue
		var i := int(s.effects[id].i)
		out.str += _mod(et, "str_mod", i)
		out.dex += _mod(et, "dex_mod", i)
		out.int += _mod(et, "int_mod", i)
		out.per += _mod(et, "per_mod", i)
		out.speed += _mod(et, "speed_mod", i)
		var m := _mod(et, "morale", i)
		if m != 0.0:
			out.morale.append([Content.effect_name(id, i), m])
	return out


## Painkillers wear off slowly.
static func tick(s, gdt: float) -> void:
	if s.painkiller > 0.0:
		s.painkiller = max(0.0, s.painkiller - float(cfg().get("painkiller_decay_per_hour", 5.0)) * gdt / 3600.0)
