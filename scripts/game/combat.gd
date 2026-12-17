## Ranged and melee resolution. Ranged uses a real-time model built from CBN
## stats: dispersion (arcminutes) sets the width of the aiming cone, range is
## in tiles, recoil widens the cone after each shot and decays over time.
extends RefCounted

const Sfx = preload("res://scripts/core/sfx.gd")

const Needs = preload("res://scripts/game/needs.gd")
const Armor = preload("res://scripts/game/armor.gd")
const MonsterSpecials = preload("res://scripts/game/monster_specials.gd")
const Gunmods = preload("res://scripts/game/gunmods.gd")
const Construction = preload("res://scripts/game/construction.gd")


static func _armor(m: Dictionary, dtype: String) -> float:
	match dtype:
		"bullet":
			return float(m.get("armor_bullet", m.get("armor_cut", 0)))
		"cut":
			return float(m.get("armor_cut", 0))
		"stab":
			return float(m.get("armor_stab", m.get("armor_cut", 0)))
		_:
			return float(m.get("armor_bash", 0))


## Fires the shooter's wielded gun along `angle`. Returns true if a round was
## fired. Shot shells fire their pellets (CBN "shot": count, half_angle) in a
## spread; ammo effects (explosions, fire, gas, trails...) act where each
## projectile ends up.
static func fire(world, shooter, angle: float) -> bool:
	if shooter.has_method("free_hands"):
		shooter.free_hands()   # (a load in the hands is put down first)
	var gun: Dictionary = shooter.active_gun() if shooter.has_method("active_gun") else shooter.wielded()
	if gun.is_empty() or not load("res://scripts/game/gunmods.gd").is_gun(gun) or int(gun.loaded) <= 0:
		return false
	if gun.has("bionic"):
		return load("res://scripts/game/bionics.gd").fire_angle(shooter, angle, gun)   # (a bionic gun: paid in power)
	var gi: Dictionary = load("res://scripts/game/gunmods.gd").stats(gun)
	var ai: Dictionary = Content.ammo_info(str(gun.get("ammo", "")))
	var T: float = world.map.T
	var disp: float = shooter.current_dispersion()
	var dev := (randf() + randf() - 1.0) * deg_to_rad(disp / 60.0)
	var start: Vector2 = shooter.position + Vector2.from_angle(angle) * T * 0.35
	var range_px: float = (ai.range + gi.range_bonus) * T
	gun.loaded = int(gun.loaded) - 1
	shooter.add_recoil(ai.recoil)
	if shooter == Game.controlled and Settings.screen_shake and world.has_method("shake"):
		world.shake(ai.recoil * float(gi.get("recoil_mult", 1.0)))
	var pellets: int = int(ai.get("pellets", 1))
	var ha: float = deg_to_rad(float(ai.get("half_angle", 0.0)))
	for k in pellets:
		# each pellet strays within the shell's cone (more of them near the middle)
		var pd: float = 0.0 if pellets == 1 else (randf() + randf() - 1.0) * ha
		var dir := Vector2.from_angle(angle + dev + pd)
		var r := _projectile(world, shooter, start, dir, range_px)
		world.effects.tracer(start, r.end)
		if r.hit != null:
			Sfx.bullet_hit(world, r.end, r.hit, null)
			_hit(world, shooter, r.hit, ai, gi)
		elif r.has("veh") and is_instance_valid(r.veh):
			r.veh.damage_mount(r.mount, max(1.0, ai.damage + gi.damage_bonus) * 0.5, true)
			Sound.play("smash_success", "hit_vehicle", r.end, 50.0, 150)
			Sound.play("bullet_hit", "hit_metal", r.end, 80.0, 30)
		elif r.get("wall", false):
			Sfx.bullet_hit(world, r.end, null, world.map.cell_at(r.end + dir * T * 0.25))
		_impact(world, shooter, r, ai)
	world.effects.flash(start, angle)
	if ai.effects.has("MUZZLE_SMOKE"):
		world.fields.add(shooter.cell(), "fd_smoke", 2)
	Sfx.gun(shooter, gun)
	world.noise(shooter.position, int(clamp(18.0 + float(gi.get("loudness", 0.0)) * 0.2, 5.0, 24.0)), gun_volume(gun) if shooter.faction == "survivor" and not shooter.get("hostile") else 0.0)
	shooter.practice(gi.skill, 6)
	shooter.practice("gun", 4)
	return true


## One projectile: the first actor on the line, or what stops it (walls,
## cover). Returns {end: Vector2, hit: actor or null, cells: Array}.
static func _projectile(world, shooter, start: Vector2, dir: Vector2, range_px: float) -> Dictionary:
	var T: float = world.map.T
	var best = null
	var best_t := range_px
	var lv: bool = world.map.has_levels()
	var sz: int = world.level_of(shooter) if lv else 0
	var own = shooter.get("in_vehicle")   # (from a vehicle: not into it, nor anyone in it)
	if own != null and not is_instance_valid(own):
		own = null
	var turret: bool = own != null and shooter.has_method("manned_turret") and shooter.manned_turret() != null
	var own_m = own.mount_at_cell(shooter.cell()) if own != null else null   # (their own seat)
	for a in world.all_actors():
		if a == shooter or not a.alive:
			continue
		if own != null and a.get("in_vehicle") == own:
			continue
		var ap: Vector2 = a.position
		if lv:
			var az: int = world.level_of(a)
			if az != sz:
				# below, straight down through open air: hit where it shows from up here
				if az > sz or not world.seen_from_above(a, sz):
					continue
				ap = world.view_pos(a, sz)
		var v: Vector2 = ap - start
		var t := v.dot(dir)
		if t < 0.0 or t > best_t:
			continue
		var perp := (v - dir * t).length()
		if perp <= a.radius * T * 1.15:
			best = a
			best_t = t
	# terrain and furniture in the way
	var end_t := best_t
	var shooter_cell: Vector2i = shooter.cell()
	var seen := {}
	var cells: Array = []
	var d := T * 0.25
	var t2 := d
	var wall := false
	while t2 < best_t:
		var p := start + dir * t2
		var c: Vector2i = world.map.cell_at(p)
		if not world.map.in_bounds(c):
			end_t = t2
			best = null
			break
		if own != null and world.map.veh_cells.get(world.map.idx(c)) == own:
			# out of its own vehicle: a turret fires from the roof, over it
			# all; a gun in someone's hands goes through the car's sides
			if not turret and not seen.has(c):
				seen[c] = true
				var om = own.mount_at_cell(c)
				if om != null and om != own_m and own.blocks_own_shot(om):
					cells.append(c)
					return {"end": start + dir * t2, "hit": null, "cells": cells, "wall": true, "cell": c, "veh": own, "mount": om}
			t2 += d
			continue
		# another vehicle: its armour and boards stop rounds (CBN: parts take
		# the hit by coverage; armour is there for that); people in it behind
		# them are covered
		var ovh = world.map.veh_cells.get(world.map.idx(c)) if not world.map.veh_cells.is_empty() else null
		if ovh != null and is_instance_valid(ovh) and ovh != own and not seen.has(c):
			var vm = ovh.mount_at_cell(c)
			var cover: float = ovh.bullet_cover(vm) if vm != null else 0.0
			if cover > 0.0 and randf() < cover:
				seen[c] = true
				cells.append(c)
				end_t = t2
				best = null
				return {"end": start + dir * end_t, "hit": null, "cells": cells, "wall": true, "cell": c, "veh": ovh, "mount": vm}
		if c != shooter_cell and not seen.has(c):
			seen[c] = true
			cells.append(c)
			var near_shooter := Vector2(c - shooter_cell).length() < 1.6
			var map = world.map
			# open air (past a roof's edge, over a drop): nothing there to stop it
			if map.has_levels() and map.ti(c).flags.has("NO_FLOOR") and not map.has_furn(c):
				t2 += d
				continue
			var cov: int = map.coverage(c)
			var see_through: bool = map.transparent(c)
			var solid: bool = not see_through and map.move_cost(c) == 0
			# a closed window: the round goes through the glass and breaks it
			if see_through and map.move_cost(c) == 0 and _glass(map, c):
				Construction.bash_result(world, c, world.rng)
				Sound.play("smash_success", "glass", map.center(c), 70.0, 200)
				world.noise(map.center(c), 10.0, 40.0)
				t2 += d
				continue
			# cover: what blocks the way but not the view stops a
			# round now and then, unless the shooter is right behind it
			var blocks_move: bool = see_through and map.move_cost(c) == 0
			if not near_shooter and blocks_move and randf() < float(Content.balance().get("cover_chance", 0.5)):
				end_t = t2
				best = null
				wall = true
				break
			if solid or (not near_shooter and not blocks_move and cov > 0 and randf() * 100.0 < cov * 0.6):
				end_t = t2
				best = null
				wall = solid
				break
		t2 += d
	var end := start + dir * end_t
	return {"end": end, "hit": best, "cells": cells, "wall": wall,
		"cell": best.cell() if best != null else world.map.cell_at(end - dir * (T * 0.3 if wall else 0.0))}


## Glass a bullet breaks through: a window or glass door (its CBN bash
## makes a "glass breaking" sound).
static func _glass(map, c: Vector2i) -> bool:
	var b = map.bash_info(c)
	if b == null:
		return false
	var snd := str(b.info.bash.get("sound", ""))
	return snd.contains("glass")


static func _hit(world, shooter, best, ai: Dictionary, gi: Dictionary) -> void:
	var effs: Array = ai.effects
	if not effs.has("NO_DAMAGE"):
		var dmg: float = max(1.0, ai.damage + gi.damage_bonus)
		dmg *= randf_range(0.85, 1.15)
		if best.faction == "zombie":
			dmg = max(0.0, dmg - max(0.0, _armor(best.mtype, ai.type) - ai.ap))
		elif best.get("worn") != null:
			dmg = Armor.absorb(best, dmg, "bullet")
		best.take_damage(dmg, shooter)
		if best.faction == "survivor" and best.alive:
			Needs.on_wounded(best, dmg, "bullet")
		if best.faction == "survivor" and best != shooter and shooter.get("faction") == "survivor":
			Game.note("combat", Lang.t("%s was hit by friendly fire!") % best.sname, Color(1, 0.6, 0.3))
	if not best.alive:
		return
	# CBN on-hit effects
	if effs.has("BEANBAG") or effs.has("LARGE_BEANBAG"):
		best.stun_t = max(best.stun_t, 2.5 if effs.has("LARGE_BEANBAG") else 1.5)
	if effs.has("PARALYZEPOISON") or effs.has("TANGLE") or effs.has("NET_TANGLE"):
		best.stun_t = max(best.stun_t, 3.0)
	if effs.has("IGNITE") or (effs.has("INCENDIARY") and randf() < 0.5):
		world.fields.add(best.cell(), "fd_fire", 1)
	if effs.has("BLINDS_EYES") and best.faction == "zombie" and randf() < 0.3:
		best.stun_t = max(best.stun_t, 1.0)


## Where a projectile ends: CBN ammo effects. Explosions (EXPLOSIVE*, FRAG*,
## the AMMO_* warheads, CUSTOM_EXPLOSION with the round's own data), fields
## around the impact (napalm, gas, smoke, acid...), trails along the way
## (dragon's breath, rocket smoke), and incendiary sparks.
static func _impact(world, shooter, r: Dictionary, ai: Dictionary) -> void:
	var effs: Array = ai.effects
	if effs.is_empty():
		return
	var _map = world.map
	var c: Vector2i = r.cell
	for e in effs:
		var ae: Dictionary = Content.ammo_effects.get(str(e), {})
		var ex = ai.explosion if str(e) == "CUSTOM_EXPLOSION" else ae.get("explosion", null)
		if typeof(ex) == TYPE_DICTIONARY and not ex.is_empty():
			_blast(world, c, ex, shooter)
		var aoe = ae.get("aoe", null)
		if typeof(aoe) == TYPE_DICTIONARY and str(aoe.get("field_type", "fd_null")) != "fd_null":
			_aoe(world, c, aoe)
		var trail = ae.get("trail", null)
		if typeof(trail) == TYPE_DICTIONARY:
			var ch: float = Content.num(trail.get("chance", 100)) / 100.0
			for tc in r.cells:
				if randf() < ch:
					_field(world, tc, str(trail.field_type), randi_range(int(trail.get("intensity_min", 1)), int(trail.get("intensity_max", 1))))
	if effs.has("INCENDIARY") and randf() < 0.3:
		_field(world, c, "fd_fire", 1)


static func _field(world, c: Vector2i, id: String, i: int) -> void:
	if not world.map.in_bounds(c) or world.map.move_cost(c) == 0 and not world.map.transparent(c):
		return
	if id == "fd_fire":
		var Fire = load("res://scripts/game/fire.gd")
		if not Fire.ignite(world, c, i):
			# nothing to burn: a short burst of flame
			world.fields.add(c, "fd_fire", i, 5.0)
			var e: Dictionary = world.fields.cells[world.map.idx(c)]["fd_fire"]
			e["fuel"] = 0.0
			e["contained"] = false
	else:
		world.fields.add(c, id, i)


static func _aoe(world, c: Vector2i, aoe: Dictionary) -> void:
	var rad: int = int(Content.num(aoe.get("radius", 1)))
	var size: int = int(Content.num(aoe.get("size", 0)))
	var ch: float = Content.num(aoe.get("chance", 100)) / 100.0
	var lo: int = int(aoe.get("intensity_min", 1))
	var hi: int = int(aoe.get("intensity_max", lo))
	var id: String = str(aoe.field_type)
	var cells: Array = []
	for dy in range(-rad, rad + 1):
		for dx in range(-rad, rad + 1):
			var p: Vector2i = c + Vector2i(dx, dy)
			if world.map.in_bounds(p) and world.map.los(c, p):
				cells.append(p)
	cells.shuffle()
	if size > 0:
		cells = cells.slice(0, size)
	for p in cells:
		if randf() < ch:
			_field(world, p, id, randi_range(lo, hi))


## A CBN explosion: blast damage over its radius (and bashing nearby tiles),
## fragments at everyone in sight within their range, fire if it's incendiary.
static func _blast(world, c: Vector2i, ex: Dictionary, by) -> void:
	var map = world.map
	var dmg: float = Content.num(ex.get("damage", ex.get("power", 0)))
	var rad: int = max(1, int(Content.num(ex.get("radius", 1))))
	if dmg > 0.0:
		var Devices = load("res://scripts/game/devices.gd")
		Devices.explode(world, c, dmg, rad)
	var fr = ex.get("fragment", null)
	if typeof(fr) == TYPE_DICTIONARY:
		var fdmg: float = Content.num(fr.get("impact", {}).get("amount", 0)) if typeof(fr.get("impact", null)) == TYPE_DICTIONARY else 0.0
		var frange: int = int(Content.num(fr.get("range", 0)))
		if fdmg > 0.0 and frange > 0:
			for a in world.all_actors():
				if not a.alive:
					continue
				var d: float = a.cell().distance_to(c)
				if d > frange or not map.los(c, a.cell()):
					continue
				var hits: int = 2 if d <= rad + 0.5 else (1 if randf() < 0.6 * (1.0 - d / (frange + 1.0)) else 0)
				for k in hits:
					if not a.alive:
						break
					var fd: float = fdmg * 0.35 * randf_range(0.6, 1.2)
					a.take_damage(fd, by)
					if a.faction == "survivor" and a.alive:
						Needs.on_wounded(a, fd, "cut")
		if dmg <= 0.0:
			world.noise(map.center(c), 30)
			Sfx.explosion(map.center(c), 0.0)
	if ex.get("fire", false):
		for dy in range(-rad, rad + 1):
			for dx in range(-rad, rad + 1):
				if Vector2(dx, dy).length() <= rad and randf() < 0.5:
					_field(world, c + Vector2i(dx, dy), "fd_fire", 1)


## A survivor hits a monster in melee. Returns true on a hit.
static func melee(world, s, target) -> bool:
	if s.has_method("free_hands"):
		s.free_hands()
	var w: Dictionary = s.melee_weapon()
	var o: Dictionary = Content.item(w.id) if not w.is_empty() else {}
	var bash: float = float(o.get("bashing", 0)) if not o.is_empty() else 2.0 + s.st / 4.0
	var cut := float(o.get("cutting", 0))
	# bare hands (or bionic claws): what mutations add (claws, fangs...)
	if (w.is_empty() or w.has("bionic")) and s.get("mutated") != null:
		var Mut = load("res://scripts/game/mutations.gd")
		cut += Mut.unarmed_cut(s)
		bash += Mut.unarmed_bash(s)
	var to_hit := float(o.get("to_hit", 0))
	# anything held can be swung: things with no melee stats hit by weight
	if not o.is_empty() and not o.has("bashing") and not o.has("cutting"):
		bash = min(8.0, Content.item_weight_g(w.id) / 250.0)
	# a gun with a bayonet stabs with it
	var bay: Dictionary = Gunmods.bayonet(w) if not w.is_empty() and Gunmods.is_gun(w) else {}
	if not bay.is_empty():
		cut += Content.num(bay.get("cutting", 0))
		to_hit += Content.num(bay.get("to_hit", 0))
		o = bay
	var skill_lvl: float = s.skill("melee")
	var chance: float = 0.6 + 0.06 * skill_lvl + 0.02 * (s.dx - 8) + 0.03 * to_hit - s.enc("Torso") * 0.005
	if target.faction == "zombie":
		chance -= 0.06 * float(target.mtype.get("dodge", 0))
	chance = clamp(chance, 0.1, 0.97)
	var tp: Vector2 = world.view_pos(target, world.level_of(s)) if world.map.has_levels() else target.position
	world.effects.swing(s.position, (tp - s.position).angle(), s.melee_reach())
	var variant := Sfx.melee_swing(s, o, bash, cut)
	if randf() > chance:
		world.effects.float_text(target.position + Vector2(0, -world.map.T * 0.6), "miss", Color(0.8, 0.8, 0.8))
		return false
	# strength adds a flat bonus and scales the blow; cutting gains less from it
	var str_bonus: float = (s.st - 8) * 0.5
	var dmg: float = max(0.0, bash + str_bonus) * (1.0 + (s.st - 8) * 0.05) * (1.0 + 0.04 * s.skill("bashing")) * randf_range(0.75, 1.2)
	var dmg_cut: float = cut * randf_range(0.8, 1.2) * (1.0 + 0.05 * s.skill("cutting")) * (1.0 + (s.st - 8) * 0.025)
	if target.faction == "zombie":
		dmg = max(0.0, dmg - float(target.mtype.get("armor_bash", 0)))
		dmg_cut = max(0.0, dmg_cut - float(target.mtype.get("armor_cut", 0)))
	elif target.get("worn") != null:
		# people (bandits, or one of yours hit by one): their clothing absorbs it
		dmg = Armor.absorb(target, dmg, "bash")
		dmg_cut = Armor.absorb(target, dmg_cut, "cut") if dmg_cut > 0.0 else 0.0
	# extra blows: mutations' attacks (horns, a tail...), and the
	# electroshock unit while it's on
	var extra := 0.0
	if s.get("mutated") != null and not s.traits.is_empty():
		for a in load("res://scripts/game/mutations.gd").attack_damage(s):
			extra += float(a[1])
		if s.get("bionics") != null and not s.bionics.is_empty():
			var B = load("res://scripts/game/bionics.gd")
			var shock_j: float = maxf(B.trigger_cost("bio_shock"), 1000.0)
			if B.is_on(s, "bio_shock") and (w.is_empty() or w.has("bionic")) and s.bio_power >= shock_j:
				s.bio_power -= shock_j
				extra += randf_range(4.0, 8.0) * float(B.cfg().get("shock_mult", 1.0))
	target.take_damage(max(1.0, dmg + dmg_cut + extra), s)
	if target.faction == "survivor" and target.alive:
		Needs.on_wounded(target, max(1.0, dmg + dmg_cut), "cut" if dmg_cut > dmg else "bash")
	Sfx.melee_hit(target, o, variant)
	world.noise(target.position, 4, world.noise_vol("melee_hit"))
	s.practice("melee", 5)
	s.practice("cutting" if cut > bash else "bashing", 4)
	return true


## A monster attacks a survivor: CBN melee dice plus a few special attacks.
static func monster_attack(world, m, target) -> void:
	var mt: Dictionary = m.mtype
	var chance: float = 0.55 + 0.06 * float(mt.get("melee_skill", 0)) - 0.07 * target.dodge_level()
	chance = clamp(chance, 0.08, 0.95)
	var special_peek: String = m.peek_special()
	if randf() > chance:
		if special_peek == "bite":
			Sound.play("mon_bite", "bite_miss", m.position)
		world.effects.float_text(target.position + Vector2(0, -world.map.T * 0.6), "dodged", Color(0.7, 0.85, 1.0))
		target.practice("dodge", 3)
		return
	var dmg := 0.0
	for i in int(mt.get("melee_dice", 1)):
		dmg += randi_range(1, max(1, int(mt.get("melee_dice_sides", 3))))
	var cut := float(mt.get("melee_cut", 0)) * randf_range(0.5, 1.0)
	var special: String = m.use_special()
	if special != "" and not special in ["bite", "scratch", "GRAB"]:
		if MonsterSpecials.melee_special(world, m, target, special):
			return
	if special == "bite":
		Sound.play("mon_bite", "bite_hit", m.position)
	else:
		Sound.play("melee_attack", "monster_melee_hit", m.position)
	match special:
		"bite":
			dmg += randi_range(2, 5)
		"scratch":
			dmg += randi_range(1, 3)
		"GRAB":
			target.slow_t = 2.0
			world.effects.float_text(target.position + Vector2(0, -world.map.T), Lang.t("grabbed!"), Color(1, 0.8, 0.3))
	# (the difficulty's monster damage)
	var dmult: float = float(Content.balance().get("difficulty", {}).get("monster_damage_mult", 1.0))
	dmg *= dmult
	cut *= dmult
	# clothing absorbs bash and cut separately (BN materials x thickness)
	dmg = Armor.absorb(target, dmg, "bash") + (Armor.absorb(target, cut, "cut") if cut > 0.0 else 0.0)
	# o6_balance.survivor_armor: flat toughness on top of clothing (0 = pure BN)
	dmg -= float(Content.balance().get("survivor_armor", 0))
	dmg = max(1.0, dmg) * float(m.dmg_mult)   # (horde compression: the hits of the ones it stands for)
	target.take_damage(dmg, m)
	if target.alive:
		var kind := "bite" if special == "bite" else ("cut" if float(mt.get("melee_cut", 0)) > 0.0 or special == "scratch" else "bash")
		Needs.on_wounded(target, dmg, kind)
	# the offensive defence system: whoever hits them gets a shock
	if target.get("bionics") != null and not target.bionics.is_empty() and m.alive:
		var B = load("res://scripts/game/bionics.gd")
		if B.is_on(target, "bio_ods"):
			m.take_damage(randf_range(6.0, 12.0) * float(B.cfg().get("ods_mult", 1.0)), target)
			world.effects.float_text(m.position + Vector2(0, -world.map.T * 0.6), Lang.t("zap!"), Color(0.6, 0.85, 1.0))


## A monster against a monster (a bot of yours and a zombie): to-hit by
## melee skill against dodge, CBN dice and cut, minus the target's armour.
static func monster_vs_monster(_world, m, target) -> void:
	var mt: Dictionary = m.mtype
	var chance: float = clamp(0.55 + 0.06 * float(mt.get("melee_skill", 0)) - 0.06 * float(target.mtype.get("dodge", 0)), 0.08, 0.95)
	if randf() > chance:
		return
	var dmg := 0.0
	for i in int(mt.get("melee_dice", 1)):
		dmg += randi_range(1, max(1, int(mt.get("melee_dice_sides", 3))))
	dmg = max(0.0, dmg - _armor(target.mtype, "bash"))
	var cut: float = float(mt.get("melee_cut", 0)) * randf_range(0.5, 1.0)
	dmg += max(0.0, cut - _armor(target.mtype, "cut"))
	Sound.play("melee_attack", "monster_melee_hit", m.position)
	target.take_damage(max(1.0, dmg) * float(m.dmg_mult), m)


## CBN melee sound variants: small/big + bash/cutting/stabbing.
static func melee_variant(o: Dictionary, bash: float, cut: float) -> String:
	var size := "big" if Content.item_weight_g(str(o.get("id", ""))) > 1000.0 else "small"
	if o.is_empty():
		return "small_bash"
	if cut > bash:
		var stab := false
		for f in Content.as_array(o.get("flags", [])):
			if f == "SPEAR" or f == "STAB":
				stab = true
		return size + ("_stabbing" if stab else "_cutting")
	return size + "_bash"


## CBN gun noise: the ammo's loudness (or twice its damage) plus the gun's,
## plus its mods' loudness modifiers (suppressors are negative).
static func gun_volume(gun: Dictionary) -> float:
	var v := 0.0
	var a := Content.item(str(gun.get("ammo", "")))
	if not a.is_empty():
		if a.has("loudness"):
			v += Content.num(a.loudness)
		else:
			var d = a.get("damage", {})
			v += 2.0 * (Content.num(d.get("amount", 10)) if typeof(d) == TYPE_DICTIONARY else 10.0)
	v += Content.num(Content.item(gun.id).get("loudness", 0))
	if Content.is_gun(str(gun.id)):
		for m in Gunmods.all_mods(gun):
			v += Content.num(Gunmods.mod(str(m)).get("loudness_modifier", 0))
	return max(0.0, v)
