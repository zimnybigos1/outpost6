## NPCs who aren't yours: bandits (hostile) and strangers met on raids
## (neutral, can be talked into joining).
##  - Made from CBN npc classes: clothing from the class's worn groups
##    (<class>_pants_<male/female>, _shirt_..., _gloves, _coat, _vest,
##    _shoes_..., _masks, _hat), a weapon from the group for their best
##    combat skill (<class>_pistol, _rifle, _shotgun, _smg, _bashing,
##    _cutting, _stabbing), loaded, with spare rounds, and odds and ends.
##  - Bandits go for the most valuable things on the map, not for people:
##    each heads for the priciest stack that's free, takes what fits, and
##    once they can't carry more (or there's nothing left worth it) they head
##    for the edge of the map and are gone with it. They fight anyone who
##    comes close or shoots at them, and run when badly hurt. They use
##    stairs and lifts. Killed, they drop everything.
extends RefCounted

const Sfx = preload("res://scripts/core/sfx.gd")

const ItemGroups = preload("res://scripts/core/itemgroups.gd")
const Devices = preload("res://scripts/game/devices.gd")
const Combat = preload("res://scripts/game/combat.gd")

const WEAPON_SKILLS := ["pistol", "rifle", "shotgun", "smg", "bashing", "cutting", "stabbing"]


static func cfg() -> Dictionary:
	return Content.balance().get("npcs", {})


static func _rng_range(v, rng: RandomNumberGenerator) -> int:
	if typeof(v) == TYPE_DICTIONARY:
		if v.has("rng"):
			return rng.randi_range(int(v.rng[0]), int(v.rng[1]))
		if v.has("constant"):
			return int(v.constant)
		if v.has("dice"):
			var t := 0
			for i in int(v.dice[0]):
				t += rng.randi_range(1, int(v.dice[1]))
			return t
		if v.has("sum"):
			var t2 := 0
			for e in v.sum:
				t2 += _rng_range(e, rng)
			return t2
	return int(v) if typeof(v) in [TYPE_INT, TYPE_FLOAT] else 0


## An NPC's data (as Survivor.setup takes it) from a CBN npc class.
static func make(cls: String, rng: RandomNumberGenerator) -> Dictionary:
	var c: Dictionary = Content.npc_classes.get(cls, {})
	var male := rng.randf() < 0.5
	var given: Array = Content.names.male if male else Content.names.female
	var fam: Array = Content.names.family
	var nm := "%s %s" % [given[rng.randi() % given.size()] if given.size() > 0 else Lang.t("Sam"), fam[rng.randi() % fam.size()] if fam.size() > 0 else Lang.t("Doe")]
	var stats := {"str": rng.randi_range(7, 11), "dex": rng.randi_range(7, 11), "int": rng.randi_range(6, 10), "per": rng.randi_range(7, 11)}
	for k in ["str", "dex", "int", "per"]:
		if c.has("bonus_" + k):
			stats[k] += _rng_range(c["bonus_" + k], rng)
	# skills: CBN "ALL" level for everything, then the class's bonuses
	var skills := {}
	var all_lv = 0
	for e in c.get("skills", []):
		if typeof(e) == TYPE_DICTIONARY and str(e.get("skill", "")) == "ALL":
			all_lv = e.get("level", 0)
	for k in Content.skills:
		var lv: int = max(0, _rng_range(all_lv, rng))
		if lv > 0:
			skills[k] = lv
	for e in c.get("skills", []):
		if typeof(e) != TYPE_DICTIONARY or str(e.get("skill", "")) == "ALL":
			continue
		var k := str(e.skill)
		if e.has("bonus"):
			skills[k] = max(0, int(skills.get(k, 0)) + _rng_range(e.bonus, rng))
		elif e.has("level"):
			skills[k] = max(0, _rng_range(e.level, rng))
	var g := "male" if male else "female"
	var worn: Array = []
	for slot in ["pants_" + g, "shirt_" + g, "gloves", "coat", "vest", "shoes_" + g, "masks", "hat"]:
		var grp := "%s_%s" % [cls, slot]
		if not Content.item_groups.has(grp):
			continue
		for inst in ItemGroups.roll(grp, rng):
			if Content.items.has(str(inst.id)) and Content.item(str(inst.id)).get("type", "") in ["ARMOR", "TOOL_ARMOR"]:
				worn.append(str(inst.id))
	# a weapon for their best fighting skill (that the class has a group for)
	var kit: Array = []
	var order: Array = WEAPON_SKILLS.filter(func(k): return Content.item_groups.has("%s_%s" % [cls, k]))
	order.sort_custom(func(a, b): return int(skills.get(a, 0)) > int(skills.get(b, 0)))
	for k in order:
		var got: Array = ItemGroups.roll("%s_%s" % [cls, k], rng).filter(func(i): return Content.items.has(str(i.id)))
		if got.is_empty():
			continue
		for inst in got:
			var id := str(inst.id)
			if Content.is_gun(id):
				kit.append({"item": id, "loaded": true})
				var gi: Dictionary = Content.gun_info(id)
				for t in gi.ammo_types:
					var def := str(Content.ammo_types.get(t, {}).get("default", ""))
					if def != "" and Content.items.has(def):
						var n: int = max(6, int(gi.capacity) * rng.randi_range(1, 3))
						kit.append({"item": def, "charges": n} if Content.is_charged(def) else {"item": def, "count": n})
						break
			else:
				kit.append({"item": id, "count": int(inst.get("n", 1))} if not Content.is_charged(id) else {"item": id, "charges": int(inst.get("n", 1))})
		break
	for extra in ["extra", "misc"]:
		var grp2 := "%s_%s" % [cls, extra]
		if Content.item_groups.has(grp2):
			for inst in ItemGroups.roll(grp2, rng).slice(0, 4):
				if Content.items.has(str(inst.id)) and not Content.item(str(inst.id)).get("type", "") in ["ARMOR", "TOOL_ARMOR"]:
					kit.append({"item": str(inst.id), "charges": int(inst.get("n", 1))} if Content.is_charged(str(inst.id)) else {"item": str(inst.id)})
	var cname := Content.tr_name(c.get("name", "Survivor")) if not c.is_empty() else "Survivor"
	return {"name": nm, "male": male, "stats": stats, "skills": skills, "kit": kit, "worn": worn,
		"profession": cname, "description": str(c.get("job_description", "")), "archetype": "npc", "npc_class": cls}


# ------------------------------------------------------------------ bandits

## Puts n bandits at one edge of the base map (ground floor).
static func spawn_bandits(world, n: int) -> Array:
	var map = world.map
	var rng: RandomNumberGenerator = world.rng
	var side := rng.randi_range(0, 3)
	var classes: Array = cfg().get("bandit_classes", ["NC_BANDIT", "NC_THUG"])
	var out: Array = []
	for i in n:
		var c := Vector2i.ZERO
		# (somewhere on that side with a way in to the base)
		for attempt in 24:
			var spread := rng.randi_range(-8, 8) if attempt < 8 else rng.randi_range(-mini(map.lw, map.lh) / 2 + 3, mini(map.lw, map.lh) / 2 - 3)
			match side:
				0: c = Vector2i(map.lw / 2 + spread, rng.randi_range(1, 3))
				1: c = Vector2i(map.lw - 2 - rng.randi_range(0, 2), map.lh / 2 + spread)
				2: c = Vector2i(map.lw / 2 + spread, map.lh - 2 - rng.randi_range(0, 2))
				3: c = Vector2i(rng.randi_range(1, 3), map.lh / 2 + spread)
			c = map.nearest_passable(c)
			if map.reachable(c, world.base_center):
				break
		var d := make(str(classes[rng.randi() % classes.size()]), rng)
		var s = world.add_npc(d, c, "bandit")
		out.append(s)
	return out


## A big raid late on comes with vehicles (CBN technicals, survivor cars,
## the bandit bulldozer): they drive in by the road, a bandit at the wheel,
## others aboard (gunners on the turrets first), and pile out near the camp.
## force: at least one, however few bandits and however early (debug menu).
## Returns the vehicles.
static func spawn_bandit_vehicles(world, bandits: Array, force: bool = false) -> Array:
	var vc: Dictionary = cfg().get("bandit_vehicles", {})
	var out: Array = []
	if not force and (bandits.size() < int(vc.get("min_bandits", 5)) or Game.days_since_arrival() < float(vc.get("min_day", 21))):
		return out
	var n: int = clampi(1 + (bandits.size() - int(vc.get("min_bandits", 5))) / max(1, int(vc.get("per_bandits", 4))), 1, int(vc.get("max", 3)))
	var protos: Array = Content.as_array(vc.get("protos", ["pickup_technical", "pickup_technical_m1919", "surv_car", "4x4_car", "pickup"])).filter(func(p): return Content.vehicle_protos.has(str(p)))
	# the bigger the gang, the bigger the vehicles: ones with room for a few
	var roomy: Array = protos.filter(func(p): return _proto_seats(str(p)) >= 3)
	if not roomy.is_empty() and bandits.size() >= 8:
		protos = roomy
	if protos.is_empty():
		return out
	var rng: RandomNumberGenerator = world.rng
	var left: Array = bandits.duplicate()
	for k in n:
		if left.is_empty():
			break
		var vid: String = str(protos[rng.randi() % protos.size()])
		var tmp = world.spawn_vehicle(vid, world.arrival_cell(), -PI / 2.0, 0, rng.randf_range(40.0, 80.0))
		if tmp == null:
			continue
		var d: Dictionary = tmp.to_data()
		world.remove_vehicle(tmp)
		# one behind the other up the road, clear of the map edge
		var at: Vector2i = world.arrival_cell() + Vector2i(rng.randi_range(-2, 2), -10 - 12 * k)
		var vh = world.park_vehicle_near(d, world.map.nearest_passable(at), -PI / 2.0)
		if vh == null:
			continue
		vh.bandit = true
		vh.locked = false
		vh.hotwired = true
		for p in vh.parts:
			if load("res://scripts/vehicles/vehicles.gd").battery_kj(p.id) > 0.0:
				p.fuel = load("res://scripts/vehicles/vehicles.gd").battery_kj(p.id)
			var g = p.get("gun")
			if typeof(g) == TYPE_DICTIONARY and not g.is_empty():
				g["loaded"] = max(int(g.get("loaded", 0)), int(Content.gun_info(str(g.id)).get("capacity", 30)))
		# the driver, then the turrets, then whatever seats are left
		var drv = left.pop_front()
		vh.board(drv, vh.free_seat(true), true)
		for p in vh.parts:
			if left.is_empty():
				break
			var _i: int = vh.parts.find(p)
			if load("res://scripts/vehicles/vehicles.gd").has_flag(p.id, "TURRET") and vh.parts_at(p.mount).any(func(q): return load("res://scripts/vehicles/vehicles.gd").has_flag(q.id, "SEAT")):
				var seat = vh.parts_at(p.mount).filter(func(q): return load("res://scripts/vehicles/vehicles.gd").has_flag(q.id, "SEAT"))[0]
				if not vh.riders.values().has(vh.parts.find(seat)):
					vh.board(left.pop_front(), vh.parts.find(seat), false)
		while not left.is_empty() and vh.free_seat(false) >= 0:
			vh.board(left.pop_front(), vh.free_seat(false), false)
		var goal: Vector2i = bandit_drop_point(world, (-6 if k % 2 == 0 else 6) * (1 + k / 2))
		vh.drive_to(goal, -1.0, 4.0)
		drv.npc["veh_goal"] = goal
		out.append(vh)
	return out


static func _proto_seats(vid: String) -> int:
	var n := 0
	var pr: Dictionary = Content.vehicle_protos.get(vid, {})
	for e in pr.get("parts", []):
		var ids: Array = []
		if typeof(e) == TYPE_DICTIONARY:
			if e.has("part"):
				ids.append(str(e.part))
			for x in Content.as_array(e.get("parts", [])):
				ids.append(str(x) if typeof(x) != TYPE_DICTIONARY else str(x.get("part", "")))
		for pid in ids:
			if load("res://scripts/vehicles/vehicles.gd").has_flag(pid.get_slice("#", 0), "SEAT"):
				n += 1
	return n


## Where bandits in a vehicle stop and get out: on the road side of the
## camp, a few tiles short of its walls.
static func bandit_drop_point(world, dx: int = 0) -> Vector2i:
	var br: Rect2i = world.base_rect
	var c := Vector2i(br.position.x + br.size.x / 2 + dx + world.rng.randi_range(-1, 1), br.end.y + 7)
	return world.map.nearest_passable(c)


## A bandit riding in (or gunning from) a vehicle. The driver drives to the
## drop point; when it stops there (or gets stuck, or your people are
## close, or the driver's gone) they pile out; a gunner on a turret stays
## and shoots while it has rounds. True while they're still aboard.
static func _bandit_ride(s, dt: float) -> bool:
	var vh = s.in_vehicle
	if vh == null or not is_instance_valid(vh) or not vh in s.world.vehicles:
		s.in_vehicle = null
		return false
	var map = s.world.map
	var threat = _threat(s)
	var close: bool = threat != null and threat.position.distance_to(s.position) < map.T * 6.0
	var stopped: bool = absf(vh.v) < 1.0
	if vh.driver == s:
		vh.npc_stuck_t = vh.npc_stuck_t + dt if absf(vh.v) < 2.0 else max(0.0, vh.npc_stuck_t - dt)
		s.npc["ride_t"] = float(s.npc.get("ride_t", 0.0)) + dt
		s.job_text = Lang.t("Driving in")
	var arrived: bool = vh.ai.is_empty() or vh.ai.get("arrived", false)
	var driver_gone: bool = vh.driver == null or not vh.driver.alive
	var stuck: bool = vh.npc_stuck_t > 6.0 or (vh.driver != null and float(vh.driver.npc.get("ride_t", 0.0)) > 45.0)
	var gunner: bool = s.manned_turret() != null and vh.driver != s
	if gunner:
		var gun: Dictionary = s.wielded()
		var has_rounds: bool = not gun.is_empty() and (int(gun.get("loaded", 0)) > 0 or s.ammo_carried() > 0)
		if has_rounds and not s.npc.get("leaving", false):
			s.job_text = Lang.t("On the turret")
			s.target = _threat(s) if threat == null else threat
			if s.target != null:
				var tp: Vector2 = s.target.position
				s.aim_angle = (tp - s.position).angle()
				s.aim_level = 1.0
				if int(gun.get("loaded", 0)) <= 0:
					if s.reload_t <= 0.0:
						s.start_reload()
				elif s.attack_cd <= 0.0 and s.world.clear_sight(s.position, tp):
					s.attack_cd = s.fire_delay()
					Combat.fire(s.world, s, s.aim_angle)
			return true
	if stuck and vh.driver == s:
		vh.ai = {}
		vh.brake = true
	if stopped and (arrived or driver_gone or stuck or close or s.npc.get("leaving", false)):
		if vh.driver == s:
			vh.ai = {}
			vh.throttle = 0.0
		vh.unboard(s)
		s.npc.erase("goal")
		return false
	if vh.driver == s and vh.ai.is_empty() and not arrived:
		vh.drive_to(s.npc.get("veh_goal", bandit_drop_point(s.world)), -1.0, 4.0)
	if close and vh.driver == s:
		vh.ai = {}
		vh.brake = true   # your people right there: stop and get out
	s.moving = false
	return true


## Pricey stacks a bandit can reach and carry, best first: [value, cell, id].
static func _loot_targets(s) -> Array:
	var world = s.world
	var map = world.map
	var taken := {}
	for o in world.hostiles:
		if o != s and o.alive and o.npc.has("goal"):
			taken[o.npc.goal] = true
	var out: Array = []
	var my: Vector2i = s.cell()
	for i in map.items:
		var c: Vector2i = map.cell_of_idx(i)
		if taken.has(c) or Devices.sealed(map, c):
			continue
		for it in map.items[i]:
			var k: int = s.can_take(str(it.id), int(it.n))
			if k <= 0:
				continue
			var unit: float = Content.item_value(str(it.id), 1)
			if unit <= 0.0:
				continue
			out.append([unit * k, c, str(it.id)])
	out.sort_custom(func(a, b): return a[0] > b[0])
	# only what they can get to: at the outpost, past doors they can break
	var res: Array = []
	var shut := _shut_doors(s)
	_close(map, shut, true)
	var tried := 0
	for e in out:
		if not map.reachable(my, e[1]):
			continue
		if not shut.is_empty():
			tried += 1
			if tried > 12:
				break
			var stand: Vector2i = e[1] if map.passable_s(e[1]) else map.adjacent_standable(e[1], my)
			if stand.x < 0 or (stand != my and map.path(map.astar_s, my, stand).is_empty()):
				continue
		res.append(e)
		if res.size() >= 3:
			break
	_close(map, shut, false)
	return res


## The outpost's closed doors this bandit can't break (and ones they gave
## up on): walls, as far as they're concerned.
static func _shut_doors(s) -> Array:
	var world = s.world
	var map = world.map
	if world.mode != "base":
		return []
	var out: Array = []
	var gave_up: Dictionary = s.npc.get("shut", {})
	for i in map.door_cells():
		var c: Vector2i = map.cell_of_idx(i)
		if map.is_door(c) and (gave_up.has(i) or not s.can_break(c)):
			out.append(c)
	return out


## Shuts (solid = true) the doors for this bandit's pathfinding, then opens
## them again: only those that weren't shut to everyone already (a locked
## door stays a wall for the survivors after a bandit has passed).
static var _was_solid := {}
static func _close(map, cells: Array, solid: bool) -> void:
	for c in cells:
		if solid:
			_was_solid[c] = map.astar_s.is_point_solid(c)
			map.astar_s.set_point_solid(c, true)
		else:
			map.astar_s.set_point_solid(c, bool(_was_solid.get(c, false)))
	if not solid:
		_was_solid.clear()


## The nearest way off the map: a ground-floor edge tile (stairs on the way).
static func _exit_cell(s) -> Vector2i:
	var map = s.world.map
	var lc: Vector2i = map.local(s.cell()) if map.has_levels() else s.cell()
	var goals := [Vector2i(1, lc.y), Vector2i(map.lw - 2, lc.y), Vector2i(lc.x, 1), Vector2i(lc.x, map.lh - 2)]
	goals.sort_custom(func(a, b): return Vector2(a - lc).length() < Vector2(b - lc).length())
	# (the map's edge is on the ground floor, in that floor's cells)
	for g in goals:
		var gc: Vector2i = map.at(g, 0) if map.has_levels() else g
		var p: Vector2i = map.nearest_passable(gc)
		if p.x >= 0 and s.can_reach(p):
			return p
	var g0: Vector2i = map.at(goals[0], 0) if map.has_levels() else goals[0]
	return map.nearest_passable(g0)


static func _threat(s):
	var world = s.world
	var cf: Dictionary = cfg()
	var sight: float = float(cf.get("bandit_sight_tiles", 8.0)) * world.map.T
	var best = null
	var bd := INF
	for o in world.survivors + world.allies:
		if not o.alive or not world.map.same_level(o.cell(), s.cell()):
			continue
		var d: float = o.position.distance_to(s.position)
		var hit_me: bool = s.npc.get("hit_by") == o and Game.time - float(s.npc.get("hit_t", -1e9)) < 120.0
		if (d < sight and world.map.los(s.cell(), o.cell())) or (hit_me and d < sight * 3.0):
			if d < bd:
				bd = d
				best = o
	return best


static func bandit_tick(s, dt: float) -> void:
	if not s.alive or not s.npc_timers(dt):
		return
	if s.in_vehicle != null and _bandit_ride(s, dt):
		return
	var world = s.world
	var map = world.map
	var c: Vector2i = s.cell()
	s.npc["t"] = float(s.npc.get("t", 0.0)) + dt * Game.clock_scale
	if s.npc.get("leaving", false) and map.level_of(c) == 0:
		var lc: Vector2i = map.local(c) if map.has_levels() else c
		if lc.x <= 1 or lc.y <= 1 or lc.x >= map.lw - 2 or lc.y >= map.lh - 2:
			world.npc_escaped(s)
			return
	# badly hurt: off they go with whatever they have
	if not s.npc.get("leaving", false) and s.hp < s.max_hp * float(cfg().get("bandit_flee_hp", 0.35)):
		_leave(s, "running")
	# a fight first: anyone close by, or whoever shot at them
	s.npc["think"] = float(s.npc.get("think", 0.0)) - dt
	if s.npc.think <= 0.0:
		s.npc.think = 0.4
		var had = s.target
		s.target = _threat(s)
		# a bandit picking a fight shouts (CBN: NPC speech, the loud ones)
		if s.target != null and had == null:
			Sfx.speech(s, true)
	# (one who's running away doesn't stop to fight, they make for the edge)
	if s.target != null and is_instance_valid(s.target) and s.target.alive and not s.npc.get("fleeing", false):
		if s._fight(dt, true):
			return
		if not s.npc.get("leaving", false):
			# can't shoot from here: close in
			if s.at_path_end() or s.path_goal.distance_to(s.target.cell()) > 2:
				s.set_path(s.target.cell(), map.astar_s, true)
			s.follow_path(dt)
			s.job_text = Lang.t("Attacking")
			return
	if s.npc.get("leaving", false):
		if s.at_path_end() or s.path_goal.x < 0:
			s.set_path(_exit_cell(s), map.astar_s, true)
		s.follow_path(dt)
		if s.npc.get("fleeing", false):
			s.job_text = Lang.t("Running away")
		return
	# after the loot; with nothing they can get at, they wait around for a
	# chance (a door left open) until bandit_max_hours, then go
	var max_t: float = float(cfg().get("bandit_max_hours", 12.0)) * 3600.0
	if float(s.npc.t) > max_t:
		_leave(s, Lang.t("out of time"))
		return
	if not s.npc.has("goal"):
		s.npc["look"] = float(s.npc.get("look", 0.0)) - dt * Game.clock_scale
		if s.npc.has("lurk") and float(s.npc.look) > 0.0:
			_lurk(s, dt)
			return
		var tg: Array = _loot_targets(s)
		if tg.is_empty():
			# (once any of them has something, the rest go with them)
			if s.world.hostiles.any(func(o): return o.get("npc_kind") == "bandit" and int(o.npc.get("stolen", 0)) > 0):
				_leave(s, Lang.t("nothing left"))
				return
			s.npc["lurk"] = true
			s.npc["look"] = float(cfg().get("bandit_look_again_seconds", 60.0))
			_lurk(s, dt)
			return
		s.npc.erase("lurk")
		s.npc["goal"] = tg[0][1]
		s.npc["want"] = tg[0][2]
		var stand: Vector2i = tg[0][1] if map.passable_s(tg[0][1]) else map.adjacent_standable(tg[0][1], c)
		var shut := _shut_doors(s)
		_close(map, shut, true)
		var ok: bool = stand.x >= 0 and s.set_path(stand, map.astar_s, true)
		_close(map, shut, false)
		if not ok:
			s.npc.erase("goal")
			return
		s.job_text = Lang.t("Going for the ") + Content.item_name(str(s.npc.want))
	var goal: Vector2i = s.npc.goal
	if (s.cell() - goal).length() > 1.5:
		if s.at_path_end():
			s.npc.erase("goal")   # stuck: pick again
			return
		s.follow_path(dt)
		return
	# there: take the best of what's here that fits
	s.moving = false
	var stack: Array = map.items.get(map.idx(goal), []).duplicate()
	stack.sort_custom(func(a, b): return Content.item_value(str(a.id), 1) > Content.item_value(str(b.id), 1))
	var took: PackedStringArray = []
	for it in stack:
		var k: int = s.can_take(str(it.id), int(it.n))
		if k <= 0 or Content.item_value(str(it.id), 1) <= 0.0:
			continue
		for inst in map.take(goal, str(it.id), k):
			s.inventory_add(inst)
		took.append(Content.item_name(str(it.id), k))
		s.npc["stolen"] = int(s.npc.get("stolen", 0)) + 1
	s.npc.erase("goal")
	if took.size() > 0:
		world.effects.float_text(s.position + Vector2(0, -map.T), "steals", Color(1, 0.5, 0.4))
		if not s.npc.get("seen_msg", false) and world.fog == null:
			s.npc["seen_msg"] = true
			Game.note("combat", Lang.t("%s, a bandit, grabs %s.") % [s.sname, ", ".join(took)], Color(1, 0.55, 0.4))
	# full up?
	var tg2: Array = _loot_targets(s)
	if tg2.is_empty():
		_leave(s, "full")


## Nothing to get at (yet): hanging about near where they came in.
static func _lurk(s, dt: float) -> void:
	var map = s.world.map
	s.job_text = Lang.t("Lurking")
	if s.at_path_end():
		s.npc["wait"] = float(s.npc.get("wait", 0.0)) - dt * Game.clock_scale
		if float(s.npc.wait) > 0.0:
			s.moving = false
			return
		s.npc["wait"] = s.world.rng.randf_range(20.0, 60.0)
		var here: Vector2i = s.cell()
		var to: Vector2i = map.nearest_passable(here + Vector2i(s.world.rng.randi_range(-6, 6), s.world.rng.randi_range(-6, 6)))
		var shut := _shut_doors(s)
		_close(map, shut, true)
		s.set_path(to, map.astar_s, true)
		_close(map, shut, false)
		return
	s.follow_path(dt)


static func _leave(s, why: String) -> void:
	if why == "running" and not s.npc.get("leaving", false):
		Sfx.speech(s, true)   # (yelling as they run)
	s.npc["leaving"] = true
	if why == "running":
		s.npc["fleeing"] = true
	s.npc.erase("goal")
	s.clear_path()
	s.job_text = Lang.t("Making off") if why != "running" else Lang.t("Running away")


# ------------------------------------------------------------------ strangers

## Rolls for a stranger on a raid site (first visit only): hiding indoors.
static func maybe_stranger(world, loc: Dictionary):
	var cf := cfg()
	var ch: float = float(cf.get("stranger_chance", 0.12))
	if loc.get("kind", "") == "special" and loc.get("lab", false):
		ch *= 0.5
	if world.rng.randf() >= ch:
		return null
	var classes: Array = cf.get("stranger_classes", ["NC_SCAVENGER", "NC_HUNTER", "NC_DOCTOR", "NC_FARMER"])
	var cls := str(classes[world.rng.randi() % classes.size()])
	var c: Vector2i = world._random_inside_cell(false)
	if not world.map.passable_s(c):
		c = world.map.nearest_passable(c)
	var d := make(cls, world.rng)
	return world.add_npc(d, c, "neutral")


## Odds that `by` talks the stranger into joining: their speech (CBN
## skill) and how they come across (intelligence, perception).
static func recruit_chance(by) -> float:
	var cf := cfg()
	var p: float = float(cf.get("recruit_base", 0.25)) + float(cf.get("recruit_per_speech", 0.1)) * by.skill("speech") \
		+ float(cf.get("recruit_per_stat", 0.02)) * ((by.iq - 8) + (by.pe - 8)) \
		+ load("res://scripts/game/traits.gd").recruit_bonus(by)   # Skilled Liar, Pretty, Ugly
	return clamp(p, float(cf.get("recruit_min", 0.05)), float(cf.get("recruit_max", 0.95)))


## A survivor talks to a stranger. Returns what happened, for the message.
static func talk(world, npc, by) -> String:
	if npc.npc.get("refused", []).has(by.sname):
		return Lang.t("%s has already refused %s.") % [npc.sname, by.sname]
	if npc.npc.get("hostile_now", false):
		return ""
	var p := recruit_chance(by)
	by.practice("speech", 30)
	if world.rng.randf() < p:
		world.recruit_npc(npc)
		return Lang.t("%s convinces %s, %s, to join. (%d%% chance)") % [by.sname, npc.sname, npc.profession.to_lower(), int(round(p * 100.0))]
	var r: Array = npc.npc.get("refused", [])
	r.append(by.sname)
	npc.npc["refused"] = r
	return Lang.t("%s refuses to join %s. (%d%% chance)") % [npc.sname, by.sname, int(round(p * 100.0))]


## A stranger acts like one of yours on a defensive stance: stays put out of
## sight, fights whatever comes for them (or hits them), and runs when hurt.
static func neutral_tick(s, dt: float) -> void:
	if not s.alive or not s.npc_timers(dt):
		return
	var world = s.world
	var map = world.map
	s.npc["think"] = float(s.npc.get("think", 0.0)) - dt
	if s.npc.think <= 0.0:
		s.npc.think = 0.5
		s.target = null
		var bd := INF
		var hb = s.npc.get("hit_by")
		if hb != null and is_instance_valid(hb) and hb.alive and Game.time - float(s.npc.get("hit_t", -1e9)) < 60.0 \
				and map.same_level(hb.cell(), s.cell()):
			s.target = hb
			bd = hb.position.distance_to(s.position)
		for m in world.monsters:
			if not m.alive or not m.is_threat() or not map.same_level(m.cell(), s.cell()):
				continue
			var d: float = m.position.distance_to(s.position)
			# coming for them, or right on top of them
			if (m.target == s and d < s.T() * 10.0) or d < s.T() * 3.0:
				if d < bd:
					bd = d
					s.target = m
	var t = s.target
	if t == null or not is_instance_valid(t) or not t.alive:
		s.moving = false
		s.job_text = Lang.t("Keeping out of sight")
		return
	# badly hurt: away from it
	if s.hp < s.max_hp * float(cfg().get("stranger_flee_hp", 0.4)):
		if s.job_text != Lang.t("Fleeing"):
			Sfx.speech(s, true)
		s.job_text = Lang.t("Fleeing")
		if s.at_path_end() or float(s.npc.get("flee_t", 0.0)) <= 0.0:
			s.npc["flee_t"] = 2.0
			var away: Vector2 = (s.position - t.position).normalized()
			var goal: Vector2i = map.nearest_passable(s.cell() + Vector2i(roundi(away.x * 7.0), roundi(away.y * 7.0)))
			s.set_path(goal, map.astar_s, true)
		s.npc.flee_t = float(s.npc.get("flee_t", 0.0)) - dt
		s.follow_path(dt)
		return
	s.job_text = Lang.t("Fighting")
	if not s._fight(dt, true):
		s.moving = false   # defensive: let it come to them
