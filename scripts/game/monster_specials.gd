## CBN monster special attacks and zombie evolution.
##
## Specials come from a monster's `special_attacks`. Melee ones defined in
## monster_attacks.json (smash, slam, impale, longswipe, stretch_attack, ...)
## use their damage, range, effects and throw_strength. The common zombie
## specials are hand-written: BOOMER bile, ACID spit, ACID_BARF, SHRIEK,
## SHRIEK_ALERT, SHRIEK_STUN, leap, LUNGE, GRAB_DRAG, RANGED_PULL, SHOCKSTORM,
## TAZER, FEAR_PARALYZE, PULL_METAL_WEAPON.
##
## Evolution: a monster with `upgrades` {half_life (days), into_group | into}
## has upgraded with chance 1 - 0.5^(days / (half_life x factor)), repeatedly,
## as in BN (factor = o6_balance.monster_upgrade_factor, BN's default is 4).
## An upgrade group's entries count only from their "starts" on (as when
## they spawn), so the evolved kinds don't turn up in the first weeks.
extends RefCounted

const Sfx = preload("res://scripts/core/sfx.gd")

const Needs = preload("res://scripts/game/needs.gd")
const Armor = preload("res://scripts/game/armor.gd")
const Spawns = preload("res://scripts/game/spawns.gd")

## Hand-written specials: name -> [min range, max range] in tiles (0 = melee only).
const HANDLED := {
	"bite": [0, 0], "scratch": [0, 0], "GRAB": [0, 0], "GRAB_DRAG": [0, 0], "TAZER": [0, 1.5], "ACID_BARF": [0, 1.5],
	"BOOMER": [1.5, 4.5], "ACID": [2.0, 10.0], "SHRIEK": [0, 20.0], "SHRIEK_ALERT": [0, 20.0], "SHRIEK_STUN": [0, 4.0],
	"leap": [2.0, 5.0], "LUNGE": [2.0, 4.0], "RANGED_PULL": [2.0, 5.0], "SHOCKSTORM": [2.0, 12.0],
	"FEAR_PARALYZE": [1.5, 6.0], "PULL_METAL_WEAPON": [1.5, 6.0],
	"gun": [0.0, 60.0],
}


static func supported(name: String) -> bool:
	return HANDLED.has(name) or Content.monster_attacks.has(name) or BUILTIN_ATTACKS.has(name)


static func range_of(name: String) -> Array:
	if HANDLED.has(name):
		return HANDLED[name]
	var a: Dictionary = attack_def(name)
	return [float(a.get("min_range", 0)), float(a.get("max_range", 0))]


# ------------------------------------------------------------- ranged

## Called while the monster has a target it isn't touching. Returns true if it did something.
static func try_ranged(world, m, target, d: float) -> bool:
	for k in m.specials:
		var sp: Dictionary = m.specials[k]
		if sp.t > 0.0:
			continue
		if k == "gun":
			if m.fire_gun(target, d):
				sp.t = sp.cd
				return true
			continue
		# (the rest are for people: not against monsters)
		if target.get("mid") != null:
			continue
		var r: Array = range_of(k)
		if float(r[1]) < 1.5 or d < float(r[0]) or d > float(r[1]):
			continue
		if k not in ["SHRIEK", "SHRIEK_ALERT", "SHRIEK_STUN"] and not world.clear_sight(m.position, target.position):
			continue
		if _ranged(world, m, target, k, d):
			sp.t = sp.cd
			return true
	return false


static func _ranged(world, m, target, k: String, d: float) -> bool:
	var T: float = world.map.T
	Sfx.monster_special(m, k)
	var name := Content.tr_name(m.mtype.get("name", "monster"))
	match k:
		"BOOMER":
			world.effects.tracer(m.position, target.position)
			for c in _line(world, m.cell(), target.cell()):
				world.fields.add(c, "fd_bile", 1)
			if randf() < 0.75 - 0.05 * target.dodge_level():
				_boomer(target)
				Game.note("combat", Lang.t("The %s spews bile at %s!") % [name, target.sname], Color(0.9, 0.55, 0.8), target.cell())
			return true
		"ACID":
			world.effects.tracer(m.position, target.position)
			var hit: Vector2i = target.cell() if randf() < 0.65 else target.cell() + Vector2i(randi_range(-1, 1), randi_range(-1, 1))
			world.fields.add(hit, "fd_acid", 2)
			if hit == target.cell():
				target.take_damage(randf_range(3, 7), m)
			return true
		"SHRIEK", "SHRIEK_ALERT":
			world.noise(m.position, 30)
			world.effects.float_text(m.position + Vector2(0, -T), Lang.t("SHRIEK!"), Color(1, 0.4, 0.4))
			if not m.has_meta("shrieked"):
				m.set_meta("shrieked", true)
				Game.note("combat", Lang.t("A %s shrieks.") % name, Color(1, 0.55, 0.45), m.cell())
			return true
		"SHRIEK_STUN":
			for s in world.survivors:
				if s.alive and s.position.distance_to(m.position) < 4.0 * T:
					stun(s, 1.5)
			world.effects.float_text(m.position + Vector2(0, -T), Lang.t("SCREECH!"), Color(1, 0.4, 0.4))
			return true
		"leap", "LUNGE":
			var to: Vector2 = target.position - (target.position - m.position).normalized() * T * 0.8
			m.leap_to(to)
			if k == "LUNGE" and randf() < 0.6 - 0.05 * target.dodge_level():
				target.take_damage(Armor.absorb(target, randf_range(4, 9), "bash"), m)
				stun(target, 0.6)
			return true
		"RANGED_PULL":
			world.effects.tracer(m.position, target.position)
			if randf() < 0.6 - 0.05 * target.dodge_level():
				var dir: Vector2 = (m.position - target.position).normalized()
				push(world, target, dir, max(0.0, d - 1.0))
				Game.note("combat", Lang.t("The %s drags %s closer!") % [name, target.sname], Color(1, 0.6, 0.4), target.cell())
			return true
		"SHOCKSTORM":
			world.effects.tracer(m.position, target.position)
			for c in _line(world, m.cell(), target.cell()):
				world.fields.add(c, "fd_electricity", 1, 0.6)
			if randf() < 0.7 - 0.05 * target.dodge_level():
				target.take_damage(randf_range(6, 12), m)
				stun(target, 0.8)
			return true
		"FEAR_PARALYZE":
			if randf() < 0.5:
				stun(target, 2.0)
				Game.note("combat", Lang.t("%s freezes in terror at the sight of the %s.") % [target.sname, name], Color(1, 0.6, 0.4), target.cell())
			return true
		"PULL_METAL_WEAPON":
			var w: Dictionary = target.wielded()
			if w.is_empty() or not _metal(w.id) or w.has("bionic") or target.wield < 0:
				return false
			if randf() < 0.5:
				target.inventory.erase(w)
				target.wield = -1
				target._auto_wield()
				world.map.add_item(m.cell(), w)
				Game.note("combat", Lang.t("The %s yanks the %s out of %s's hands!") % [name, Content.item_name(w.id), target.sname], Color(1, 0.6, 0.4), target.cell())
			return true
	# generic ranged melee from monster_attacks.json (longswipe, stretch_attack, tentacle)
	if Content.monster_attacks.has(k):
		melee(world, m, target, k)
		return true
	return false


# -------------------------------------------------------------- melee

## Damage and effects of a monster_attacks.json attack. Returns damage dealt.
## Attacks Bright Nights 0.13.0 has built in, where later versions moved them
## to monster_attacks.json (a brute's SMASH): as the JSON ones are.
const BUILTIN_ATTACKS := {
	"SMASH": {"damage_max_instance": [{"damage_type": "bash", "amount": 30}], "throw_strength": 100, "cooldown": 20,
		"hit_dmg_npc": "The %1$s takes a powerful swing at <npcname>!"},
	"STRETCH_ATTACK": {"damage_max_instance": [{"damage_type": "stab", "amount": 10}], "max_range": 3, "cooldown": 20},
	"LONGSWIPE": {"damage_max_instance": [{"damage_type": "cut", "amount": 7}], "min_range": 2, "max_range": 3, "cooldown": 20},
	"TENTACLE": {"damage_max_instance": [{"damage_type": "bash", "amount": 20}], "max_range": 3, "cooldown": 5},
}


static func attack_def(k: String) -> Dictionary:
	return Content.monster_attacks.get(k, BUILTIN_ATTACKS.get(k, {}))


static func melee(world, m, target, k: String) -> float:
	var a: Dictionary = attack_def(k)
	var acc := float(a.get("accuracy", 0))
	if randf() > clamp(0.6 + 0.05 * acc + 0.06 * float(m.mtype.get("melee_skill", 0)) - 0.07 * target.dodge_level(), 0.08, 0.95):
		world.effects.float_text(target.position + Vector2(0, -world.map.T * 0.6), "dodged", Color(0.7, 0.85, 1.0))
		return 0.0
	var dmg := 0.0
	for di in Content.as_array(a.get("damage_max_instance", [])):
		if typeof(di) != TYPE_DICTIONARY:
			continue
		var amt := randf_range(0.5, 1.0) * Content.num(di.get("amount", 0))
		var dtype := str(di.get("damage_type", "bash"))
		amt = Armor.absorb(target, amt, "cut" if dtype in ["cut", "stab"] else ("bullet" if dtype == "bullet" else "bash"))
		dmg += amt
	dmg = max(1.0, dmg)
	target.take_damage(dmg, m)
	Needs.on_wounded(target, dmg, "cut")
	for e in Content.as_array(a.get("effects", [])):
		if typeof(e) != TYPE_DICTIONARY:
			continue
		if randf() * 100.0 > float(e.get("chance", 100)):
			continue
		match str(e.get("id", "")):
			"bleed":
				Needs.add_effect(target, "bleed", 1, 0.0)
			"downed", "stunned", "dazed":
				stun(target, 1.2)
	var throw := float(a.get("throw_strength", 0))
	if throw > 0.0:
		push(world, target, (target.position - m.position).normalized(), throw / 40.0)
	var msg := str(a.get("hit_dmg_npc", ""))
	if msg != "" and dmg >= 10.0:
		msg = msg.replace("%1$s", Content.tr_name(m.mtype.get("name", "monster"))).replace("<npcname>", target.sname)
		Game.note("combat", msg, Color(1, 0.55, 0.4), target.cell())
	return dmg


## Melee-range specials (used by Combat.monster_attack when one is ready).
static func melee_special(world, m, target, k: String) -> bool:
	if HANDLED.has(k) or not attack_def(k).is_empty():
		Sfx.monster_special(m, k)
	match k:
		"GRAB_DRAG":
			target.slow_t = 2.5
			push(world, target, (m.position - target.position).normalized(), 0.6)
			return true
		"TAZER":
			target.take_damage(randf_range(3, 7), m)
			stun(target, 1.5)
			world.effects.float_text(target.position + Vector2(0, -world.map.T * 0.6), Lang.t("zap!"), Color(0.6, 0.9, 1.0))
			return true
		"ACID_BARF":
			world.fields.add(target.cell(), "fd_acid", 2)
			target.take_damage(randf_range(4, 9), m)
			return true
	if not attack_def(k).is_empty() and not HANDLED.has(k):
		melee(world, m, target, k)
		return true
	return false


# ------------------------------------------------------------ helpers

static func stun(a, secs: float) -> void:
	a.stun_t = max(a.stun_t, secs)
	if a.world != null and a.world.effects != null:
		a.world.effects.float_text(a.position + Vector2(0, -a.world.map.T * 0.8), "stunned", Color(1, 0.85, 0.4))


static func _boomer(s) -> void:
	Needs.add_effect(s, "boomered", 1, 0.0)
	s.effects["boomered"].t = 30.0 * Game.clock_scale   # ~30 s of action


## Shoves an actor `tiles` along `dir`, stopping at anything solid.
static func push(world, a, dir: Vector2, tiles: float) -> void:
	var T: float = world.map.T
	var steps := int(ceil(tiles * 4.0))
	for i in steps:
		var np: Vector2 = a.position + dir * T * 0.25
		var c: Vector2i = world.map.cell_at(np)
		if not world.map.in_bounds(c) or not world.map.passable_s(c):
			break
		a.position = np
	a.clear_path()


static func _line(world, a: Vector2i, b: Vector2i) -> Array:
	var out: Array = []
	var n: int = max(abs(b.x - a.x), abs(b.y - a.y))
	for i in range(1, n + 1):
		var c := Vector2i(Vector2(a).lerp(Vector2(b), float(i) / n).round())
		if world.map.in_bounds(c):
			out.append(c)
	return out


static func _metal(id: String) -> bool:
	for mm in Content.as_array(Content.item(id).get("material", [])):
		var mid := str(mm.get("type", "")) if typeof(mm) == TYPE_DICTIONARY else str(mm)
		if mid in ["steel", "iron", "hardsteel", "aluminum", "copper", "lead", "budget_steel", "qt_steel", "superalloy", "silver", "gold"]:
			return true
	return false


# ---------------------------------------------------------- death

## CBN death_function effects: acid pools, bile bursts, smoke, blood.
static func on_death(world, m) -> void:
	var df: Array = Content.as_array(m.mtype.get("death_function", ["NORMAL"]))
	var c: Vector2i = m.cell()
	for f in df:
		match str(f):
			"ACID":
				for d in [Vector2i.ZERO, Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
					world.fields.add(c + d, "fd_acid", 2 if d == Vector2i.ZERO else 1)
			"BOOMER":
				for dy in range(-1, 2):
					for dx in range(-1, 2):
						world.fields.add(c + Vector2i(dx, dy), "fd_bile", 1)
				for s in world.survivors:
					if s.alive and s.position.distance_to(m.position) < 1.8 * world.map.T:
						_boomer(s)
				Game.note("combat", Lang.t("The boomer bursts, spraying bile everywhere!"), Color(0.9, 0.55, 0.8), c)
			"SMOKEBURST":
				for dy in range(-2, 3):
					for dx in range(-2, 3):
						world.fields.add(c + Vector2i(dx, dy), "fd_smoke", 2)
			"NORMAL":
				if randf() < 0.5 and not m.flags.has("NO_BREATHE"):
					world.fields.add(c, "fd_blood", 1, 600.0)


# ---------------------------------------------------------- evolution

## The monster `id` turns into after `days` (CBN upgrades), or `id` itself.
static func evolve(id: String, days: float, rng: RandomNumberGenerator) -> String:
	var factor: float = Content.balance().get("monster_upgrade_factor", 4.0)
	var left := days
	# (the hours that group entries' "starts" count, now)
	var now_h: float = Spawns.hours()   # (a far-off place evolves further, but only into what's about by now)
	for i in 8:
		var up = Content.monsters.get(id, {}).get("upgrades", null)
		if typeof(up) != TYPE_DICTIONARY:
			return id
		var hl: float = Content.num(up.get("half_life", 0)) * factor
		if hl <= 0.0 or left <= 0.0:
			return id
		# when did it upgrade (exponential), if within the time left?
		var t: float = -hl * log(max(1e-6, rng.randf())) / log(2.0)
		if t > left:
			return id
		left -= t
		var at_h: float = now_h - left * 24.0   # (when it happened)
		var nxt := str(up.get("into", ""))
		if up.has("into_group"):
			var g: Dictionary = Content.monster_groups.get(str(up.into_group), {})
			var pool := {}
			var gated := false
			for e in g.get("monsters", []):
				var mid := str(e.get("monster", ""))
				if not Content.monsters.has(mid):
					continue
				if not Spawns.entry_active(e, at_h):
					gated = true
					continue
				pool[mid] = pool.get(mid, 0) + max(1, int(e.get("freq", 1)))
			if pool.is_empty() and gated:
				continue   # (nothing it can turn into yet: it stays as it is for now)
			nxt = Content.weighted_pick(pool, rng) if not pool.is_empty() else str(g.get("default", ""))
		if nxt == "" or nxt == "mon_null" or not Content.monsters.has(nxt) or Content.monster_blocked(nxt):
			return id   # (or a mod took what it turns into out of the game)
		id = nxt
	return id


## Days since the Cataclysm as the rules count them: the World setting's
## "Days since the Cataclysm" (none by default: the month in the story isn't
## counted, so the game starts as easy as it gets) plus the days played.
static func days_since_start() -> float:
	return Spawns.hours() / 24.0
