## Installing (or removing) a bionic on an Autodoc, after CBN: the patient lies on the
## Autodoc couch (furniture next to the Autodoc, flag AUTODOC_COUCH) under
## anesthetic (an anesthesia kit's charges: CBN's rate of 3 per kg of the
## patient per 100 minutes), and the Autodoc - only as skilled as whoever
## runs it - takes difficulty x 20 minutes. The operator is the colony's best
## at it (the patient too: CBN lets you operate it on yourself).
##
## The odds are CBN's bionic_manip_cos: the operator's adjusted skill
## (Intelligence x4, First Aid x4, Computers x3, Electronics x1, eased as
## CBN does) against 4 x the CBM's difficulty, times the furniture's
## surgery_skill_multiplier. A failure goes from a ruined CBM to injuries and
## a faulty bionic left inside (o6_bionics "failure"). Taking one out is
## harder (CBN: its difficulty + 2) and gives the CBM back; a failure there
## leaves it in and can hurt the patient.
extends RefCounted

const Bionics = preload("res://scripts/game/bionics.gd")


static func cfg() -> Dictionary:
	return Bionics.cfg().get("surgery", {})


## The Autodoc and its couch on this map: {doc, couch} ({} if none).
static func find(world) -> Dictionary:
	var map = world.map
	for i in Content.furn_list.size():
		var fid: String = Content.furn_list[i]
		if not Content.as_array(Content.furniture.get(fid, {}).get("flags", [])).has("AUTODOC"):
			continue
		var at: int = map.furn.find(i)
		while at >= 0:
			var c: Vector2i = map.cell_of_idx(at)
			for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1)]:
				var n: Vector2i = c + d
				if map.in_bounds(n) and map.has_furn(n) and Content.as_array(Content.furniture.get(map.furn_id(n), {}).get("flags", [])).has("AUTODOC_COUCH"):
					return {"doc": c, "couch": n}
			at = map.furn.find(i, at + 1)
	return {}


static func pl_skill(s) -> float:
	return s.iq * 4.0 + s.skill("firstaid") * 4.0 + s.skill("computer") * 3.0 + s.skill("electronics") * 1.0


## CBN bionics_adjusted_skill: the raw sum eased down (most of it past 40).
static func adjusted_skill(s, mult := 1.0) -> float:
	var pl := pl_skill(s)
	return (pl - minf(40.0, pl - pl / 10.0)) * mult


## CBN bionic_manip_cos: % chance of a clean install.
static func chance(adjusted: float, difficulty: int) -> int:
	if bool(cfg().get("always_succeeds", false)):
		return 100
	var p: float = adjusted / (4.0 * maxf(1.0, float(difficulty)))
	if p <= 0.0:
		return 0
	return clampi(int((100.0 * p) / (p + sqrt(1.0 / p))), 0, 100)


## Who'd run it best: the colony's (at the base, awake, not on a trip).
static func best_operator(world, patient):
	var best = null
	var bv := -1.0
	for o in world.survivors:
		if not o.alive or o.hostile or o.on_expedition or o.npc_kind != "":
			continue
		var v := adjusted_skill(o)
		if v > bv:
			bv = v
			best = o
	return best if best != null else patient


static func minutes(item_id: String) -> float:
	return float(Bionics.difficulty(item_id)) * float(cfg().get("minutes_per_difficulty", 20.0))


## A bionic's difficulty (its CBM's; a faulty one with no CBM: 2).
static func bionic_difficulty(bid: String) -> int:
	return Bionics.difficulty(bid) if Content.item(bid).get("type", "") == "BIONIC_ITEM" else 2


static func removal_minutes(bid: String) -> float:
	return float(bionic_difficulty(bid)) * float(cfg().get("minutes_per_difficulty", 20.0))


## Anesthetic charges the operation takes (CBN: 3 x kg x minutes / 100).
static func anesthetic_needed(item_id: String) -> int:
	return anesthetic_for(minutes(item_id))


static func anesthetic_for(mins: float) -> int:
	return int(ceil(float(cfg().get("anesthetic_rate", 3.0)) * float(cfg().get("patient_kg", 70.0)) * mins / 100.0))


## An anesthesia kit in the base with enough in it: {cell, it} ({} if none).
static func find_anesthetic(world, need: int) -> Dictionary:
	var map = world.map
	for i in map.items:
		if map.restricted.has(i):
			continue
		for it in map.items[i]:
			var q: Dictionary = Content.item_qualities(str(it.id))
			if int(q.get("ANESTHESIA", 0)) >= 1 and int(it.get("loaded", 0)) >= need:
				return {"cell": map.cell_of_idx(i), "it": it}
	return {}


## What happens if they go ahead: {chance, operator, why} (why: what's
## missing, "" if it can start).
static func plan(world, patient, item_id: String) -> Dictionary:
	var bid := Bionics.of_item(item_id)
	var out := {"chance": 0, "operator": null, "why": ""}
	var w := Bionics.why_not_install(patient, bid)
	if w != "":
		out.why = w
		return out
	var ad := find(world)
	if ad.is_empty():
		out.why = Lang.t("there is no Autodoc with a couch beside it")
		return out
	var need := anesthetic_needed(item_id)
	if not bool(cfg().get("no_anesthetic_needed", false)) and find_anesthetic(world, need).is_empty():
		out.why = Lang.t("no anesthesia kit with %d charges") % need
		return out
	var op = best_operator(world, patient)
	var mult: float = float(Content.furniture.get(world.map.furn_id(ad.doc), {}).get("surgery_skill_multiplier", 1.0))
	out.operator = op
	out.chance = chance(adjusted_skill(op, mult), Bionics.difficulty(item_id))
	return out


## Taking a bionic out: {chance, operator, why}, as plan().
static func plan_removal(world, patient, bid: String) -> Dictionary:
	var out := {"chance": 0, "operator": null, "why": Bionics.why_not_remove(patient, bid)}
	if out.why != "":
		return out
	var ad := find(world)
	if ad.is_empty():
		out.why = Lang.t("there is no Autodoc with a couch beside it")
		return out
	var need := anesthetic_for(removal_minutes(bid))
	if not bool(cfg().get("no_anesthetic_needed", false)) and find_anesthetic(world, need).is_empty():
		out.why = Lang.t("no anesthesia kit with %d charges") % need
		return out
	var op = best_operator(world, patient)
	var mult: float = float(Content.furniture.get(world.map.furn_id(ad.doc), {}).get("surgery_skill_multiplier", 1.0))
	out.operator = op
	out.chance = chance(adjusted_skill(op, mult), bionic_difficulty(bid) + 2)
	return out


## The removal's end: out (and the CBM on the floor by the couch), or left
## in, with the patient maybe hurt. Returns the log line.
static func finish_removal(world, patient, bid: String, chance_pct: int, operator) -> String:
	var op_name: String = operator.sname if operator != null and is_instance_valid(operator) else patient.sname
	var nm := Bionics.name_of(bid)
	if not Bionics.installed(patient, bid):
		return ""
	if randi() % 100 < chance_pct:
		var cbm := Bionics.uninstall(patient, bid)
		if cbm != "" and Content.items.has(cbm):
			world.map.add_item(patient.cell(), {"id": cbm, "n": 1})
		if operator != null and is_instance_valid(operator):
			operator.practice("firstaid", 20.0 + 4.0 * bionic_difficulty(bid))
			operator.practice("electronics", 10.0)
		return Lang.t("The Autodoc removes the %s from %s (run by %s).") % [nm, patient.sname, op_name]
	var f: Dictionary = cfg().get("failure", {})
	var sev: int = randi_range(1, clampi(1 + (bionic_difficulty(bid) + 2) / 3, 1, 5))
	if operator != null and is_instance_valid(operator):
		operator.practice("firstaid", 8.0)
	if sev <= 1:
		return Lang.t("The removal fails: the %s stays in, but %s is unharmed.") % [nm, patient.sname]
	_hurt(patient, randf_range(8.0, 20.0) * sev * 0.5 * float(f.get("damage_mult", 1.0)))
	return Lang.t("The removal fails: the %s stays in, and %s is hurt.") % [nm, patient.sname]


## Hurt on the table, but the Autodoc keeps them alive.
static func _hurt(patient, dmg: float) -> void:
	patient.take_damage(minf(dmg, maxf(0.0, patient.hp - 1.0)), null)


## The operation's end: installed, or a failure of some degree. Returns
## the log line.
static func finish(_world, patient, item_id: String, chance_pct: int, operator) -> String:
	var bid := Bionics.of_item(item_id)
	var op_name: String = operator.sname if operator != null and is_instance_valid(operator) else patient.sname
	if randi() % 100 < chance_pct:
		Bionics.install(patient, bid)
		if operator != null and is_instance_valid(operator):
			operator.practice("firstaid", 20.0 + 4.0 * Bionics.difficulty(item_id))
			operator.practice("electronics", 10.0)
		return Lang.t("The Autodoc installs the %s in %s (run by %s).") % [Bionics.name_of(bid), patient.sname, op_name]
	# failed: how badly grows with the difficulty
	var diff: int = Bionics.difficulty(item_id)
	var worst: int = clampi(1 + diff / 3, 1, 5)
	var sev: int = randi_range(1, worst)
	var f: Dictionary = cfg().get("failure", {})
	var msg := ""
	match sev:
		1:
			msg = Lang.t("The installation fails without harm, but the %s is ruined.") % Bionics.name_of(bid)
		2:
			_hurt(patient, randf_range(8.0, 20.0) * float(f.get("damage_mult", 1.0)))
			msg = Lang.t("The installation fails: the %s is ruined and %s is hurt.") % [Bionics.name_of(bid), patient.sname]
		_:
			_hurt(patient, randf_range(15.0, 35.0) * float(f.get("damage_mult", 1.0)) * (1.0 + 0.3 * (sev - 3)))
			var faulty: Array = Content.bionics.keys().filter(func(k): return Bionics.has_flag(str(k), "BIONIC_FAULTY") and not Bionics.installed(patient, str(k)) and Bionics.not_working(str(k)) == "")
			if not faulty.is_empty() and sev >= 3:
				var fb: String = str(faulty[randi() % faulty.size()])
				Bionics.install(patient, fb)
				msg = Lang.t("The installation goes badly wrong: %s is hurt, and left with a faulty bionic (%s).") % [patient.sname, Bionics.name_of(fb)]
			else:
				msg = Lang.t("The installation goes badly wrong: %s is badly hurt.") % patient.sname
	if operator != null and is_instance_valid(operator):
		operator.practice("firstaid", 8.0)
	return msg
