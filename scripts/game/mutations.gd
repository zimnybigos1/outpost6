## Mutations, after CBN. Mutagen changes a survivor at random, good and bad
## (a bad change one time in three, as CBN); a line's mutagen (a CBN
## mutation_category: MEDICAL, ALPHA...) pushes them along that line: each
## dose gives one or more of that line's mutations, and a serum (mutagen_iv) gives several and
## can carry them over the line's threshold (its threshold_mut), past which
## the line's strongest mutations (threshreq) open up. Purifier takes
## mutations away again.
##
## A mutation is a CBN "mutation" (the same objects as starting traits): once
## gained it goes in s.traits (so everything traits.gd reads from a trait -
## hp_modifier, armor, speed, healing, hearing, needs... - works for it) and
## in s.mutated (to tell it from the traits they started with). How each is
## gained follows CBN: prereqs (and prereqs2) come first, a mutation of the
## same "types" (one pair of ears, one skin) replaces the other, "cancels"
## removes what it can't go with, and an upgrade (in changes_to) replaces
## what it grew from. "valid": false ones can't be gained this way.
##
## Active mutations (CBN "active") are switched on from their Mutations
## window, and go off by themselves when the survivor is starving, parched
## or worn out (see tick()). Their "attacks" are extra blows in a fight
## (combat.gd). A dose makes them ill for a while (o6_mutagen_sick). What
## CBN codes in C++ for some mutations - roots and leaves feeding them,
## shouting, diets, the sun (traits.gd) - is done here by id.
extends RefCounted

const Needs = preload("res://scripts/game/needs.gd")
const Traits = preload("res://scripts/game/traits.gd")


static func cfg() -> Dictionary:
	return Content.o6.get("o6_mutations", {}).get("default", {})


static func data(id: String) -> Dictionary:
	return Content.mutations.get(id, {})


static func cat_name(cat: String) -> String:
	return Content.tr_name(Content.mutation_categories.get(cat, {}).get("name", cat.capitalize()))


static func categories(id: String) -> Array:
	return Content.as_array(data(id).get("category", []))


static func has(s, id: String) -> bool:
	return s.traits.has(id)


## The mutations to list in their Mutations window: those gained, and those
## a profession gave (a mutant's) - not the traits they picked at the start.
static func shown(s) -> Array:
	return s.traits.filter(func(t): return not data(str(t)).is_empty() and (s.mutated.has(t) or (not data(str(t)).get("starting_trait", false) \
		and not data(str(t)).get("profession", false) and not Traits.is_appearance(str(t)))))


## The line's mutations that can be gained by mutagen.
static func line(cat: String) -> Array:
	var out: Array = []
	for id in Content.mutations:
		var o: Dictionary = Content.mutations[id]
		if Content.as_array(o.get("category", [])).has(cat) and o.get("valid", true) != false and not o.get("threshold", false) and not o.get("debug", false):
			out.append(id)
	return out


static func _threshold_ok(s, id: String) -> bool:
	var req: Array = Content.as_array(data(id).get("threshreq", []))
	if req.is_empty():
		return true
	for t in req:
		if has(s, str(t)):
			return true
	return false


## Grows (or works towards) one mutation: a missing prerequisite first.
## Returns the mutation gained ("" if none).
## (good / bad: a good or a bad change is due, so a prerequisite on the way
## is one of that kind too - or none, and nothing is gained.)
static func mutate_towards(s, id: String, depth := 0, good := false, bad := false) -> String:
	if depth > 4 or has(s, id) or data(id).is_empty() or not _threshold_ok(s, id):
		return ""
	if cfg().get("never", {}).has(id):
		return ""
	for key in ["prereqs", "prereqs2"]:
		var pre: Array = Content.as_array(data(id).get(key, []))
		if pre.is_empty():
			continue
		var have := false
		for p in pre:
			if has(s, str(p)):
				have = true
				break
		if not have:
			var can: Array = pre.filter(func(p): return not cfg().get("never", {}).has(str(p)) and (not good or Traits.points(str(p)) > 0) and (not bad or Traits.points(str(p)) <= 0))
			if can.is_empty():
				return ""
			return mutate_towards(s, str(can[randi() % can.size()]), depth + 1, good, bad)
	_gain(s, id)
	return id


## Adds a mutation: what it replaces goes.
static func _gain(s, id: String) -> void:
	var o := data(id)
	var cancels: Array = Content.as_array(o.get("cancels", []))
	var types: Array = Content.as_array(o.get("types", []))
	for t in s.traits.duplicate():
		var to := data(str(t))
		var go := false
		if cancels.has(t) or Content.as_array(to.get("cancels", [])).has(id):
			go = true
		elif Content.as_array(to.get("changes_to", [])).has(id):
			go = true   # (an upgrade: what it grew from)
		else:
			for ty in Content.as_array(to.get("types", [])):
				if types.has(ty):
					go = true
		if go:
			s.traits.erase(t)
			s.mutated.erase(t)
			s.mut_active.erase(t)
	s.traits.append(id)
	s.mutated.append(id)
	if Traits.is_appearance(id) and s.get("appearance") != null:
		# (a look on the way to something - red eyes: it shows, in place of the old one)
		s.appearance = s.appearance.filter(func(a): return not Traits._types(str(a)).any(func(ty): return types.has(ty)))
		s.appearance.append(id)
		s.set("_look_ids", [])
	if o.get("starts_active", false):
		s.mut_active.append(id)
	_changed(s)


static func _changed(s) -> void:
	load("res://scripts/game/bionics.gd").refresh(s)


static func lose(s, id: String) -> void:
	s.traits.erase(id)
	s.mutated.erase(id)
	s.mut_active.erase(id)
	_changed(s)


## Can mutagen give this one now (CBN mutation_ok)? Not one they have or
## have grown past, not one left out here, and not a good one when a bad
## one is due (force_bad: CBN 1 in 3) or a bad one when a good one is.
static func mutation_ok(s, id: String, force_good: bool, force_bad: bool) -> bool:
	var o := data(id)
	if o.is_empty() or o.get("valid", true) == false or o.get("threshold", false) or o.get("debug", false) or o.get("profession", false):
		return false
	if Traits.is_appearance(id) or cfg().get("never", {}).has(id) or has(s, id):
		return false
	if _has_child(s, id):
		return false
	var p := Content.num(o.get("points", 0))
	if force_bad and p > 0.0:
		return false
	if force_good and p <= 0.0:
		return false   # (a good one: one that helps, not only a look)
	return true


## Do they have something grown from it (CBN has_child_flag)?
static func _has_child(s, id: String) -> bool:
	for t in s.traits:
		for key in ["prereqs", "prereqs2"]:
			if Content.as_array(data(str(t)).get(key, [])).has(id):
				return true
	return false


## The line they're furthest along, from the category mutagens they've
## taken ("" for none: the generic mutagen picks from everything).
static func highest_category(s) -> String:
	var best := ""
	var bl := 0.0
	for k in s.mut_levels:
		if str(k) != "ANY" and Content.mutation_categories.has(str(k)) and float(s.mut_levels[k]) > bl:
			bl = float(s.mut_levels[k])
			best = str(k)
	return best


## Everything mutagen can give (CBN: every valid mutation).
static func _all_valid() -> Array:
	var out: Array = []
	for id in Content.mutations:
		var o: Dictionary = Content.mutations[id]
		if o.get("valid", true) != false and not o.get("threshold", false) and not o.get("debug", false) and not Traits.is_appearance(str(id)):
			out.append(str(id))
	return out


## One mutation, as CBN's mutate() and mutate_category(): a bad one is due
## one time in three (CBN one_in(3); o6_mutations bad_chance), a good one
## otherwise - so a dose is twice as likely to help as to harm, whatever
## the mix of the line (Stable Genes makes every one good). The generic
## mutagen (ANY) often grows what they have further, and otherwise picks
## from their strongest line, or from everything. Returns what was gained.
static func mutate_category(s, cat: String) -> String:
	var force_bad := randf() < float(cfg().get("bad_chance", 0.333))
	var force_good := not force_bad
	if force_bad and has(s, "ROBUST"):
		force_bad = false
		force_good = true
	var generic := cat == "" or cat == "ANY"
	if generic:
		cat = highest_category(s)
		if randi() % 2 == 0:
			# growing what they have: its upgrades and additions
			var ups: Array = []
			for t in s.traits:
				for m in Content.as_array(data(str(t)).get("changes_to", [])) + Content.as_array(data(str(t)).get("leads_to", [])):
					if mutation_ok(s, str(m), force_good, force_bad) and _threshold_ok(s, str(m)) and not ups.has(str(m)):
						ups.append(str(m))
			var roll := randi() % (ups.size() + 5)
			if roll < ups.size():
				var g := mutate_towards(s, str(ups[roll]), 0, force_good, force_bad)
				if g != "":
					return g
		elif cat != "":
			# ...or losing one that isn't of their line (CBN: 1 in 4 each)
			var downs: Array = s.mutated.filter(func(m): return not categories(str(m)).has(cat) and not data(str(m)).get("threshold", false) and randi() % 4 == 0)
			var roll2 := randi() % (downs.size() + 5)
			if roll2 < downs.size():
				lose(s, str(downs[roll2]))
				return "-" + str(downs[roll2])
	var pool: Array = line(cat) if cat != "" else _all_valid()
	pool = pool.filter(func(m): return mutation_ok(s, str(m), force_good, force_bad) and _threshold_ok(s, str(m)))
	if pool.is_empty() and cat != "" and generic:
		pool = _all_valid().filter(func(m): return mutation_ok(s, str(m), force_good, force_bad) and _threshold_ok(s, str(m)))
	for _i in 6:   # (CBN: once more if it didn't take; a few more where a prerequisite isn't of the kind due)
		if pool.is_empty():
			break
		var pick: String = str(pool.pop_at(randi() % pool.size()))
		var got := mutate_towards(s, pick, 0, force_good, force_bad)
		if got != "":
			return got
	return ""


## How many of a line's mutations s has.
static func count_in(s, cat: String) -> int:
	var n := 0
	for t in s.mutated:
		if categories(str(t)).has(cat):
			n += 1
	return n


# --------------------------------------------------------- the items

## Is this item a mutagen, serum or purifier? Its use action, or {}.
static func use_of(item_id: String) -> Dictionary:
	var ua = Content.item(item_id).get("use_action", null)
	for a in Content.as_array(ua) if ua != null else []:
		var t: String = str(a.get("type", "")) if typeof(a) == TYPE_DICTIONARY else str(a)
		if t in ["mutagen", "mutagen_iv", "PURIFIER", "PURIFY_IV"]:
			return a if typeof(a) == TYPE_DICTIONARY else {"type": t}
	return {}


static func use_label(item_id: String) -> String:
	var u := use_of(item_id)
	if u.is_empty():
		return ""
	return Lang.t("Inject") if str(u.type) in ["mutagen_iv", "PURIFY_IV"] else Lang.t("Drink")


## Takes it: mutates (or purifies). Returns a message for the log.
static func use(s, item_id: String) -> String:
	var u := use_of(item_id)
	var t := str(u.get("type", ""))
	var c := cfg()
	var cat := str(u.get("mutation_category", "ANY"))
	if t == "PURIFIER" or t == "PURIFY_IV":
		return _purify(s, t == "PURIFY_IV")
	var iv := t == "mutagen_iv"
	var cd: Dictionary = Content.mutation_categories.get(cat, {})
	var n := 1
	if iv:
		n = int(cd.get("iv_min_mutations", c.get("iv_min", 2)))
		for _k in int(cd.get("iv_additional_mutations", c.get("iv_extra", 2))):
			if randi() % maxi(1, int(cd.get("iv_additional_mutations_chance", 3))) == 0:
				n += 1
	elif u.get("is_strong", false):
		n = 1 + (1 if randf() < float(c.get("strong_extra_chance", 0.5)) else 0)
	elif u.get("is_weak", false) and randf() < float(c.get("weak_nothing_chance", 0.5)):
		n = 0
	s.mut_levels[cat] = float(s.mut_levels.get(cat, 0.0)) + float(c.get("level_per_iv" if iv else "level_per_dose", 25.0 if iv else 8.0))
	var got: Array = []
	var lost: Array = []
	for _i in n:
		var m := mutate_category(s, cat)
		if m.begins_with("-"):
			lost.append(Traits.name_of(m.substr(1)))
		elif m != "":
			got.append(Traits.name_of(m))
	# the side effects (CBN: it's hard on the body)
	s.kcal_deficit += float(c.get("kcal_cost", 200.0)) * (2.0 if iv else 1.0)
	s.thirst += float(c.get("thirst_cost", 60.0)) * (2.0 if iv else 1.0)
	if iv:
		s.fatigue += float(cd.get("iv_fatigue", c.get("iv_fatigue", 20)))
	# and it makes them ill for a while: weak, slow, miserable
	var sick_h: float = float(c.get("sickness_hours", 8.0)) * (2.0 if iv else 1.0)
	if sick_h > 0.0:
		Needs.add_effect(s, "o6_mutagen_sick", 1, sick_h)
		if Traits.has(s, "MUT_JUNKIE"):
			Needs.add_morale(s, "o6_morale_mutagen_joy", -float(c.get("sickness_morale", -25)), sick_h)
		else:
			Needs.add_morale(s, "o6_morale_mutagen", float(c.get("sickness_morale", -25)), sick_h)
	var msg := ""
	# crossing the threshold (a serum, far enough along the line)
	var thr := str(cd.get("threshold_mut", ""))
	if iv and thr != "" and Content.mutations.has(thr) and not has(s, thr) and not _crossed_any(s):
		var need: int = int(c.get("threshold_mutations", 8))
		var have: int = count_in(s, cat)
		if have >= need and randf() < clampf(float(c.get("threshold_chance", 0.35)) + 0.05 * (have - need), 0.0, 0.9):
			s.traits.append(thr)
			s.mutated.append(thr)
			_changed(s)
			msg = Lang.t(" %s has crossed a threshold: there is no going back now (%s).") % [s.sname, Traits.name_of(thr)]
	var lost_s: String = (Lang.t(" Lost: %s.") % ", ".join(lost)) if not lost.is_empty() else ""
	if got.is_empty() and lost.is_empty():
		return Lang.t("%s feels strange, but nothing changes.") % s.sname + msg
	if got.is_empty():
		return Lang.t("%s feels strange.") % s.sname + lost_s + msg
	return Lang.t("%s mutates: %s.") % [s.sname, ", ".join(got)] + lost_s + msg


static func _crossed_any(s) -> bool:
	for t in s.traits:
		if data(str(t)).get("threshold", false):
			return true
	return false


## Purifier: takes away a mutation or two (a serum more), never the traits
## they started with or a threshold, and eases them back down the lines.
static func _purify(s, iv: bool) -> String:
	var c := cfg()
	var can: Array = s.mutated.filter(func(m): return data(str(m)).get("purifiable", true) != false and not data(str(m)).get("threshold", false))
	var n: int = int(c.get("purify_iv", 3)) if iv else int(c.get("purify", 1)) + (1 if randf() < 0.5 else 0)
	var gone: Array = []
	for _i in n:
		if can.is_empty():
			break
		var m: String = str(can.pop_at(randi() % can.size()))
		lose(s, m)
		gone.append(Traits.name_of(m))
	for k in s.mut_levels.keys():
		s.mut_levels[k] = maxf(0.0, float(s.mut_levels[k]) - float(c.get("purify_level", 10.0)) * (2.0 if iv else 1.0))
	if gone.is_empty():
		return Lang.t("%s feels cleansed, but nothing changes.") % s.sname
	return Lang.t("%s feels cleansed: %s gone.") % [s.sname, ", ".join(gone)]


# -------------------------------------------------- active mutations

static func is_active_kind(id: String) -> bool:
	return data(id).get("active", false) == true


## Why an active mutation can't be switched on here ("" if it can).
static func not_working(id: String) -> String:
	var nw = cfg().get("not_working", {}).get(id, null)
	return str(nw) if nw != null else ""


## Switch an active mutation on or off (hunger, thirst or tiredness paid
## for it, as CBN: "cost" each "time" turns while on, or once).
static func set_active(s, id: String, on: bool) -> String:
	if not has(s, id) or not is_active_kind(id):
		return ""
	if not_working(id) != "":
		return Lang.t("does nothing here yet")
	var sp = cfg().get("spawn_items", {}).get(id, data(id).get("spawn_item", null))
	if on and typeof(sp) == TYPE_DICTIONARY:
		_pay(s, id)
		var it: Dictionary = load("res://scripts/core/itemgroups.gd").make(str(sp.get("type", "")), 1)
		if not it.is_empty():
			s.world.map.add_item(s.cell(), it)
		return Lang.t(str(sp.get("message", "%s makes a %s."))).replace("You", s.sname) if not str(sp.get("message", "")).contains("%") else Lang.t("%s makes a %s.") % [s.sname, Content.item_name(str(sp.get("type", "")))]
	if on and not s.mut_active.has(id):
		s.mut_active.append(id)
		_pay(s, id)
	elif not on:
		s.mut_active.erase(id)
	_changed(s)
	return ""


static func _pay(s, id: String) -> void:
	var o := data(id)
	var cost: float = float(o.get("cost", 0)) * float(cfg().get("cost_scale", 10.0))
	if o.get("hunger", false):
		s.kcal_deficit += cost
	if o.get("thirst", false):
		s.thirst += cost * 0.2
	if o.get("fatigue", false):
		s.fatigue += cost * 0.1


## Each game second or so: active mutations' upkeep and effects.
static func tick(s, gdt: float) -> void:
	var c := cfg()
	for id in s.mut_active.duplicate():
		var o := data(str(id))
		# (it goes off by itself once they're starving, parched or worn out)
		if o.get("hunger", false) and s.kcal_deficit >= float(Needs.c("very_hungry", 1800)) \
				or o.get("thirst", false) and s.thirst >= float(Needs.c("very_thirsty", 400)) \
				or o.get("fatigue", false) and s.fatigue >= float(Needs.c("exhausted", 800)):
			if not o.get("starts_active", false):
				s.mut_active.erase(id)
				_changed(s)
				Game.note("other", Lang.t("%s cannot keep up their %s any longer.") % [s.sname, Traits.name_of(str(id))], Color(1, 0.8, 0.6), s.cell())
				continue
		var every: float = float(o.get("time", 0)) * float(c.get("time_scale", 0.01))
		if every > 0.0:
			var t: float = float(s.bio_cd.get("mut_" + str(id), 0.0)) + gdt
			if t >= every:
				t -= every
				_pay(s, str(id))
			s.bio_cd["mut_" + str(id)] = t
	# hyper-metabolism: hunger into healing
	if s.mut_active.has("EATHEALTH") and s.hp < s.max_hp and s.kcal_deficit < float(Needs.c("very_hungry", 1800)):
		var h: float = float(c.get("eathealth_hp_per_hour", 12.0)) * gdt / 3600.0
		s.hp = minf(s.max_hp, s.hp + h)
		s.kcal_deficit += h * float(c.get("eathealth_kcal_per_hp", 25.0))
	_plant_feeding(s, gdt)
	# shouting now and then, whether they like it or not (CBN Shouter)
	for id3 in ["SHOUT3", "SHOUT2", "SHOUT1"]:
		if has(s, id3):
			var sh: Array = Content.as_array(c.get("shout", {}).get(id3, [0.5, 12.0]))
			if not s.sleeping and s.world != null and randf() < float(sh[0]) * gdt / 3600.0:
				s.world.noise(s.position, float(sh[1]), float(sh[1]) * 3.0)
				Game.note("other", Lang.t("%s lets out a loud shout.") % s.sname, Color(1, 0.8, 0.6), s.cell())
			break
	# nausea: being sick now and then
	for id2 in ["NAUSEA", "VOMITOUS"]:
		if has(s, id2) and randf() < float(c.get("vomit_chance_per_hour", {}).get(id2, 0.05)) * gdt / 3600.0:
			s.kcal_deficit += 300.0
			s.thirst += 80.0
			Game.note("other", Lang.t("%s throws up.") % s.sname, Color(1, 0.8, 0.6), s.cell())


## Roots (standing still on bare earth, feet bare) and leaves (in the sun)
## feed them a little: CBN Roots, Leaves.
static func _plant_feeding(s, gdt: float) -> void:
	if s.world == null or s.world.map == null:
		return
	var c := cfg()
	var h := gdt / 3600.0
	var kcal := 0.0
	var quench := 0.0
	for id in ["ROOTS3", "ROOTS2", "ROOTS1"]:
		if has(s, id):
			var r: Array = Content.as_array(c.get("roots", {}).get(id, [0, 0]))
			if not s.moving and _on_soil(s) and not _feet_covered(s):
				kcal += float(r[0])
				quench += float(r[1])
			break
	for id in ["LEAVES3", "LEAVES2", "LEAVES"]:
		if has(s, id):
			var lv: int = Traits.sun_level(s)
			if lv > 0:
				kcal += float(c.get("leaves", {}).get(id, 0.0)) * (1.0 if lv == 2 else 0.5)
			break
	if kcal > 0.0 and s.kcal_deficit > -200.0:
		s.kcal_deficit = maxf(-200.0, s.kcal_deficit - kcal * h)
	if quench > 0.0 and s.thirst > -50.0:
		s.thirst = maxf(-50.0, s.thirst - quench * h)


static func _on_soil(s) -> bool:
	var map = s.world.map
	var cl: Vector2i = s.cell()
	if not map.in_bounds(cl) or map.has_furn(cl):
		return false
	var t: String = map.ter_id(cl)
	for k in ["dirt", "grass", "mud", "soil", "sand", "forest", "underbrush", "field"]:
		if t.contains(k):
			return true
	return false


static func _feet_covered(s) -> bool:
	var Armor = load("res://scripts/game/armor.gd")
	for it in s.worn:
		for p in Armor.portions(it.id):
			if "foot_l" in p.parts or "foot_r" in p.parts:
				return true
	return false


## Extra blows from mutations in a fight (claws, fangs, horns...): CBN
## "attacks" [{chance (1 in), base_damage: {damage_type, amount},
## strength_damage, attack_text_u}]. Returns the damage they add.
static func attack_damage(s) -> Array:
	var out: Array = []
	for t in s.traits:
		for a in Content.as_array(data(str(t)).get("attacks", [])):
			if typeof(a) != TYPE_DICTIONARY:
				continue
			if randi() % maxi(1, int(a.get("chance", 1))) != 0:
				continue
			var dmg := 0.0
			for bd in Content.as_array(a.get("base_damage", [])):
				if typeof(bd) == TYPE_DICTIONARY:
					dmg += Content.num(bd.get("amount", 0))
			for sd in Content.as_array(a.get("strength_damage", [])):
				if typeof(sd) == TYPE_DICTIONARY:
					dmg += Content.num(sd.get("amount", 0)) * s.st
			if dmg > 0.0:
				out.append([Traits.name_of(str(t)), dmg])
	return out


## Cutting damage a mutation adds to bare hands (CBN cut_dmg_bonus: claws).
static func unarmed_cut(s) -> float:
	var v := 0.0
	for t in s.traits:
		v += Content.num(data(str(t)).get("cut_dmg_bonus", 0)) + Content.num(data(str(t)).get("pierce_dmg_bonus", 0))
	return v


static func unarmed_bash(s) -> float:
	var v := 0.0
	for t in s.traits:
		v += Content.num(data(str(t)).get("bash_dmg_bonus", 0))
	return v


## One line on what it does here (the sheet).
static func effect_text(id: String) -> String:
	var txt := Traits.effect_text(id)
	if txt != "":
		return txt
	var o := data(id)
	var parts: PackedStringArray = []
	var nw := not_working(id)
	if nw != "":
		return Lang.t("does nothing here yet: %s") % Lang.t(nw)
	if o.get("threshold", false):
		return Lang.t("past the threshold: the line's strongest mutations can come")
	var pm = o.get("passive_mods", {})
	if typeof(pm) == TYPE_DICTIONARY:
		for k in pm:
			parts.append("%s %+d" % [{"str_mod": Lang.t("Strength"), "dex_mod": Lang.t("Dexterity"), "int_mod": Lang.t("Intelligence"), "per_mod": Lang.t("Perception")}.get(str(k), str(k)), int(pm[k])])
	if o.has("hp_modifier") or o.has("hp_modifier_secondary"):
		parts.append(Lang.t("health %+d%%") % int(round((float(o.get("hp_modifier", 0.0)) + float(o.get("hp_modifier_secondary", 0.0))) * 100.0)))
	if o.has("speed_modifier"):
		parts.append(Lang.t("speed ×%.2f") % float(o.speed_modifier))
	if o.has("movecost_flatground_modifier"):
		parts.append(Lang.t("walks ×%.2f") % (1.0 / maxf(0.1, float(o.movecost_flatground_modifier))))
	if o.has("movecost_modifier"):
		parts.append(Lang.t("speed ×%.2f") % (1.0 / maxf(0.1, float(o.movecost_modifier))))
	if o.has("dodge_modifier"):
		parts.append(Lang.t("dodge %+d") % int(o.dodge_modifier))
	if o.has("healing_awake") or o.has("healing_resting"):
		parts.append(Lang.t("heals faster") if float(o.get("healing_awake", o.get("healing_resting", 0))) > 0.0 else Lang.t("heals slower"))
	var arm := 0.0
	for e in Content.as_array(o.get("armor", [])):
		if typeof(e) == TYPE_DICTIONARY:
			var a := Content.num(e.get("bash", e.get("physical", 0)))
			if absf(a) > absf(arm):
				arm = a
	if arm != 0.0:
		parts.append(Lang.t("armour %+d") % int(arm))
	if o.has("cut_dmg_bonus") or o.has("bash_dmg_bonus") or o.has("pierce_dmg_bonus"):
		parts.append(Lang.t("hits harder unarmed"))
	for a in Content.as_array(o.get("attacks", [])):
		# (an extra blow: on a melee hit, one time in "chance", extra damage)
		if typeof(a) == TYPE_DICTIONARY:
			var dmg := 0.0
			for bd in Content.as_array(a.get("base_damage", [])):
				if typeof(bd) == TYPE_DICTIONARY:
					dmg += Content.num(bd.get("amount", 0))
			if dmg > 0.0:
				parts.append(Lang.t("1 in %d melee hits does %d more damage") % [maxi(1, int(a.get("chance", 1))), int(dmg)])
	if o.has("night_vision_range"):
		parts.append(Lang.t("sees in the dark"))
	if o.has("hearing_modifier"):
		parts.append(Lang.t("hears better") if float(o.hearing_modifier) > 1.0 else Lang.t("hears worse"))
	if o.has("weight_capacity_modifier"):
		parts.append(Lang.t("carries ×%.2f") % float(o.weight_capacity_modifier))
	for k in ["metabolism_modifier", "thirst_modifier", "fatigue_modifier"]:
		if o.has(k):
			parts.append({"metabolism_modifier": Lang.t("eats ×%.2f"), "thirst_modifier": Lang.t("drinks ×%.2f"), "fatigue_modifier": Lang.t("tires ×%.2f")}[k] % (1.0 + float(o[k])))
	if not Content.as_array(o.get("restricts_gear", [])).is_empty():
		parts.append(Lang.t("cannot wear some clothes"))
	for e in Content.as_array(o.get("enchantments", [])) + Content.as_array(o.get("mut_enchantments", [])):
		var ed: Dictionary = Content.enchantments.get(e, {}) if typeof(e) == TYPE_STRING else (e if typeof(e) == TYPE_DICTIONARY else {})
		parts.append_array(load("res://scripts/game/enchant.gd").describe(ed))
	if cfg().get("effects", {}).has(id):
		parts.append(Lang.t(str(cfg().effects[id])))
	if is_active_kind(id):
		parts.append(Lang.t("can be switched on"))
	if parts.is_empty():
		return Lang.t("visual only") if is_visual_only(id) else Lang.t("no effect in Outpost 6 yet")
	return "; ".join(parts)


# what a mutation's data can hold that is only how it looks (or who it is)
const VISUAL_KEYS := ["type", "id", "name", "description", "points", "visibility", "ugliness", "player_display", "vanity",
	"category", "types", "prereqs", "prereqs2", "threshreq", "changes_to", "leads_to", "cancels", "valid", "purifiable",
	"starting_trait", "mixed_effect", "wet_protection", "social_modifiers", "vitamin_rates", "vitamins_absorb_multi",
	"//", "//2", "encumbrance_always", "encumbrance_covered", "restricts_gear", "allowed_items", "allow_soft_gear",
	"body_size", "spawn_item", "triggers", "flags", "debug", "profession", "skin_tone", "variants", "copy-from", "extend", "delete", "src"]
# ids whose effect is in the code, not in their data (traits.gd, mutations.gd)
const CODED := ["LIGHTSTEP", "CLUMSY", "ROBUST", "NAUSEA", "VOMITOUS", "EATHEALTH", "HUNGER", "ALBINO", "BADCARDIO", "GOODCARDIO"]


## Only a look, nothing it does (the sheet says "visual only")?
static func is_visual_only(id: String) -> bool:
	var o := data(id)
	if o.is_empty() or is_active_kind(id) or CODED.has(id) or Traits.effect_text(id) != "" or cfg().get("effects", {}).has(id):
		return false
	if o.get("threshold", false):
		return false
	for k in o:
		if not VISUAL_KEYS.has(str(k)):
			return false
	return Content.as_array(o.get("flags", [])).is_empty()
