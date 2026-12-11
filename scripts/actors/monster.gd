## A CBN monster (zombies, wildlife, robots). Chases the nearest survivor;
## when no open path exists it paths through bashable walls and doors and
## bashes them.
extends "res://scripts/actors/actor.gd"

const Sfx = preload("res://scripts/core/sfx.gd")

const Traits = preload("res://scripts/game/traits.gd")
const Combat = preload("res://scripts/game/combat.gd")
const Construction = preload("res://scripts/game/construction.gd")
const ItemGroups = preload("res://scripts/core/itemgroups.gd")
const MonsterSpecials = preload("res://scripts/game/monster_specials.gd")

var mid := ""
var mtype: Dictionary = {}
var flags := {}
var target = null
var think_t := 0.0
var attack_cd := 0.0
var horde := false
var bashing := Vector2i(-1, -1)
var wander_goal := Vector2i(-1, -1)
var alert_cell := Vector2i(-1, -1)
var _lost_t := 0.0   # seconds chasing someone onto another floor
var climbing := false   # after someone on a floor above it can't reach: climbing a pile of bodies
var _climb_t := 0.0
var _climb_p := -1.0          # 0..1 while climbing up a wall (-1 when not)
var _climb_from := Vector2.ZERO
var _climb_wall := Vector2.ZERO
var _climb_top := Vector2i(-1, -1)
var specials := {}   # name -> {"cd": cooldown, "t": remaining}
var wobble := 0.0
var using_bash_grid := false
var _leap_from := Vector2.ZERO
var _leap_to := Vector2.ZERO
var _leap_t := -1.0
var _last_cell := Vector2i(-99, -99)
var _doze := 0.0
var _reach_ok := true         # its target can be walked to (from the last look round)
var friendly := false        # on your side (a deployed bot): fights monsters and bandits
var from_item := ""          # the item it was set up from (switching it off gives it back)
var gun := {}                # a "gun" special: the gun it fires, {id, ammo, loaded}
var gun_sp := {}             # that special's CBN data (ranges, fake skills)
var ammo := {}               # CBN monster ammo: id -> rounds
var dmg_mult := 1.0          # horde compression: one standing in for several (their damage; HP in max_hp)
# Animals (CBN ANIMAL flag) go by CBN's monster attitude: anger (from
# "aggression") and morale, raised and lowered by its anger, fear and
# placate triggers; from those it attacks, follows, ignores or flees.
var animal := false
var anger := 0.0
var morale := 0.0
var attitude := "ignore"      # "attack", "follow", "ignore", "flee"
var foe = null               # who last hurt it (or its kin): who it fights back
var run_t := 0.0             # HIT_AND_RUN: running off after a bite
var leave_at := 1e18         # (wild animals at the base wander off again)
var _triggers := {}          # trigger -> "anger" / "fear" / "placate"


func setup(w, id: String, pos: Vector2) -> void:
	world = w
	mid = id
	mtype = Content.monsters.get(id, {})
	sprite_id = id
	faction = "zombie"
	position = pos
	# (the difficulty's monster health and speed)
	var dif: Dictionary = Content.balance().get("difficulty", {})
	max_hp = maxf(1.0, round(float(mtype.get("hp", 50)) * float(dif.get("monster_hp_mult", 1.0))))
	hp = max_hp
	speed = float(mtype.get("speed", 100)) * float(dif.get("monster_speed_mult", 1.0))
	for f in Content.as_array(mtype.get("flags", [])):
		flags[f] = true
	for sa in Content.as_array(mtype.get("special_attacks", [])):
		var name := ""
		var cd := 5.0
		if typeof(sa) == TYPE_ARRAY and sa.size() >= 1:
			name = str(sa[0])
			cd = float(sa[1]) if sa.size() > 1 else 5.0
		elif typeof(sa) == TYPE_DICTIONARY:
			name = str(sa.get("type", sa.get("id", "")))
			cd = float(sa.get("cooldown", 5))
			if name == "gun":
				gun_sp = sa
				cd = max(0.4, cd * 0.5)
		if MonsterSpecials.supported(name):
			if typeof(sa) == TYPE_ARRAY and sa.size() < 2 and Content.monster_attacks.has(name):
				cd = float(Content.monster_attacks[name].get("cooldown", 10))
			specials[name] = {"cd": cd, "t": randf() * cd}
	think_t = randf()
	radius = 0.3
	if flags.has("ANIMAL"):
		animal = true
		faction = str(mtype.get("default_faction", "animal"))
		anger = float(mtype.get("aggression", 0))
		morale = float(mtype.get("morale", 0))
		for t in Content.as_array(mtype.get("anger_triggers", [])):
			_triggers[str(t)] = "anger"
		for t in Content.as_array(mtype.get("fear_triggers", [])):
			_triggers[str(t)] = "fear"
		for t in Content.as_array(mtype.get("placate_triggers", [])):
			_triggers[str(t)] = "placate"
		attitude = _attitude()
	# its ammunition (CBN starting_ammo) and the gun it shoots
	var sa0 = mtype.get("starting_ammo", {})
	if typeof(sa0) == TYPE_DICTIONARY:
		for a in sa0:
			ammo[str(a)] = int(sa0[a])
	if not gun_sp.is_empty():
		var aid: String = str(gun_sp.get("ammo_type", ""))
		if aid == "" or not Content.items.has(aid):
			aid = str(ammo.keys()[0]) if not ammo.is_empty() else ""
		gun = {"id": str(gun_sp.get("gun_type", "")), "ammo": aid, "loaded": int(ammo.get(aid, 0)), "n": 1}


func attack_interval() -> float:
	return float(mtype.get("attack_cost", 100)) / 100.0 / max(0.2, speed / 100.0)


## The melee special attack that would be used next, without using it.
func peek_special() -> String:
	for k in specials:
		if specials[k].t <= 0.0 and float(MonsterSpecials.range_of(k)[0]) <= 0.0:
			return k
	return ""


## Returns a ready melee special attack (and starts its cooldown), or "".
func use_special() -> String:
	for k in specials:
		if specials[k].t <= 0.0 and float(MonsterSpecials.range_of(k)[0]) <= 0.0:
			specials[k].t = specials[k].cd
			return k
	return ""


## A quick jump (leap / lunge specials).
func leap_to(p: Vector2) -> void:
	_leap_from = position
	_leap_to = p
	_leap_t = 0.0
	clear_path()


## How far it sees a target standing in this much light (CBN vision_day / vision_night).
func vision_tiles(light: float = 100.0) -> float:
	var night: float = float(mtype.get("vision_night", 3)) * 2.0 + 4.0
	var day: float = float(mtype.get("vision_day", 40)) * 0.5
	return lerp(night, day, clamp(light / 20.0, 0.0, 1.0))


func tick(dt: float) -> void:
	if not alive:
		corpse_t -= dt
		if corpse_t <= 0.0:
			world.remove_corpse(self)
		return
	if knock != Vector2.ZERO and knock_tick(dt):
		attack_cd -= dt
		return
	# nothing to do (no one to chase, nowhere to go): it only looks round now
	# and then (big maps hold hundreds of these)
	if target == null and path.is_empty() and bashing.x < 0 and alert_cell.x < 0 and not climbing and _climb_p < 0.0 \
			and _leap_t < 0.0 and stun_t <= 0.0 and not friendly and cell() == _last_cell and attitude != "flee" and run_t <= 0.0:
		_doze += dt
		if _doze < 0.35:
			moving = false
			return
		dt = _doze
	_doze = 0.0
	attack_cd -= dt
	think_t -= dt
	if run_t > 0.0:
		run_t -= dt
	for k in specials:
		specials[k].t -= dt
	# (the time it dozed counts for its timers, not as one long step, or it
	# would jump most of a tile when it wakes up and sets off)
	dt = minf(dt, 0.1)
	if _leap_t >= 0.0:
		_leap_t += dt / 0.25
		position = _leap_from.lerp(_leap_to, min(1.0, _leap_t))
		if _leap_t >= 1.0:
			_leap_t = -1.0
		return
	if _climb_p >= 0.0:
		_climb_step(dt)
		return
	if stun_t > 0.0:
		stun_t -= dt
		moving = false
		return
	var cc: Vector2i = cell()
	if cc != _last_cell:
		_last_cell = cc
		if not friendly:
			world.monster_entered(self, cc)
		if not alive:
			return
	if think_t <= 0.0:
		think_t = randf_range(0.6, 1.1)
		var _pt := Prof.td()
		_think()
		Prof.add("m.think", _pt)
		if target != null and randf() < 0.04 and not friendly:
			Sound.play("speech", mid, position, 70.0, 1500)
	if target != null and (not is_instance_valid(target) or not target.alive):
		target = null
		clear_path()
	# attack an adjacent survivor
	var _pa := Prof.td()
	var same: bool = target == null or not world.map.has_levels() or world.map.same_level(cell(), target.cell())
	if target != null and same:
		var d: float = position.distance_to(target.position) / T()
		if d < 0.85 and not (not gun.is_empty() and float(mtype.get("melee_dice", 0)) <= 0.0):
			moving = false
			facing_left = target.position.x < position.x
			if attack_cd <= 0.0:
				attack_cd = attack_interval()
				if target.get("mid") != null:
					Combat.monster_vs_monster(world, self, target)
				else:
					Combat.monster_attack(world, self, target)
				if animal and flags.has("HIT_AND_RUN"):
					run_t = 3.0   # bite and back off
					attitude = "flee"
			return
		# ranged specials: bile, acid, shrieks, leaps, pulls...
		if attack_cd <= 0.0 and not specials.is_empty() and MonsterSpecials.try_ranged(world, self, target, d):
			attack_cd = attack_interval()
			moving = false
			return
		if flags.has("IMMOBILE"):
			moving = false
			facing_left = target.position.x < position.x
			return
	elif target != null and world.melee_need(self, target) <= 1.0:
		# one floor apart, in reach over the edge (half reach)
		moving = false
		facing_left = world.view_pos(target, world.level_of(self)).x < position.x
		if attack_cd <= 0.0:
			attack_cd = attack_interval()
			Combat.monster_attack(world, self, target)
		return
	Prof.add("m.near", _pa)
	if flags.has("IMMOBILE"):
		moving = false
		return
	if bashing.x >= 0:
		var _pb := Prof.td()
		_bash_tick(dt)
		Prof.add("m.bash", _pb)
		return
	# under someone up on a roof: pile up and climb
	var _pc := Prof.td()
	if climbing and target != null and at_path_end() and _climb_tick(dt):
		Prof.add("m.climb", _pc)
		return
	# movement
	var _pm := Prof.td()
	_move(dt, same)
	Prof.add("m.move", _pm)


func _move(dt: float, same: bool) -> void:
	if not at_path_end():
		var nxt: Vector2i = path[path_i]
		if not world.map.passable_z(nxt):
			if world.map.bash_info(nxt) != null and (not animal or (attitude == "attack" and flags.has("BASHES"))):
				bashing = nxt
				moving = false
				return
			clear_path()
			return
		var mult := 1.0
		if flags.has("STUMBLES"):
			wobble += dt * 3.0
			position += Vector2(sin(wobble * 1.7), cos(wobble * 1.3)) * T() * 0.15 * dt
			mult = 0.9
		follow_path(dt, mult)
		if target != null and at_path_end() and same:
			# close the last bit directly
			step_to(target.position, dt)
	elif target != null and same:
		step_to(target.position, dt)
	else:
		moving = false


func _think() -> void:
	if animal and not friendly:
		_think_animal()
		return
	# pick a target: first someone it can walk to (on its floor or by the
	# stairs), then someone out in the open on another floor (a roof, a
	# balcony: it climbs a pile of bodies to get there), then anyone (bashing
	# its way through)
	var lv: bool = world.map.has_levels()
	var my: Vector2i = cell()
	var mz: int = world.map.level_of(my) if lv else 0
	var picks := [null, null, null]
	var dists := [INF, INF, INF]
	# people: yours, strangers met out there, bandits (and your bots); a bot
	# of yours goes for monsters and bandits instead
	var cands: Array = world.enemies() if friendly else (world.survivors + world.neutrals + world.hostiles + world.allies)
	for s in cands:
		if not s.alive:
			continue
		var sc: Vector2i = s.cell()
		var sz: int = world.map.level_of(sc) if lv else 0
		var d: float
		var sees: bool
		if sz == mz:
			d = position.distance_to(s.position) / T()
			var vis := vision_tiles(world.light_at(sc))
			# close by it notices them anyway, by their footsteps (Light Step, Clumsy)
			sees = d < Traits.noticed_within(s, 4.0) or (d < vis and world.map.los(my, sc))
		else:
			# another floor: by the floor plan, seen only out in the open
			d = Vector2(world.map.local(sc) - world.map.local(my)).length() + 4.0 * abs(sz - mz)
			sees = abs(sz - mz) <= 2 and d < vision_tiles(world.light_at(sc)) and world.map.open_sky(sc)
		if not ((horde and not friendly) or sees):
			continue
		var kind := 2
		if sz != mz and world.melee_need(self, s) <= 1.0:
			kind = 0   # in reach over an edge right now
			d = 0.5
		elif sz == mz and world.map.region(my, false) >= 0 and world.map.region(my, false) == world.map.region(sc, false):
			kind = 0
		elif lv and sz != mz and world.map.reachable(my, sc, false):
			kind = 0
		elif lv and sz > mz and world.map.open_sky(sc):
			kind = 1
		elif sz == mz:
			kind = 0 if world.map.reachable(my, sc, false) else 2
		if d < dists[kind]:
			dists[kind] = d
			picks[kind] = s
	var _pp := Prof.td()
	var best = picks[0] if picks[0] != null else (picks[1] if picks[1] != null else picks[2])
	if best == null and not friendly and not world.animals.is_empty() and str(mtype.get("default_faction", "")).contains("zombie"):
		# CBN: the dead go for animals they see (by mood: always, for them)
		best = _nearest_animal(my, vision_tiles(world.light_at(my)))
		if best != null:
			picks[0] = best
	_reach_ok = best != null and best == picks[0]
	var climb: bool = picks[0] == null and picks[1] != null and best == picks[1]
	# one it was chasing went up or down the stairs: it follows for a while
	if best == null and target != null and is_instance_valid(target) and target.alive and lv \
			and not world.map.same_level(my, target.cell()):
		_lost_t += think_t + 0.8
		if _lost_t < 30.0:
			best = target
	else:
		_lost_t = 0.0
	if best != target or climb != climbing:
		target = best
		climbing = climb
		_climb_t = 0.0
		clear_path()
	if target != null and climbing:
		# to the spot under them on this floor (or as close as it gets)
		var below: Vector2i = world.map.shifted(target.cell(), mz - world.map.level_of(target.cell()))
		if below.x >= 0 and (path_goal != below or at_path_end()):
			using_bash_grid = false
			set_path(below, world.map.astar_z, true)
	elif target != null:
		var tc: Vector2i = target.cell()
		if _need_repath(tc):
			_path_to(tc)
		Prof.add("m.repath", _pp)
	elif alert_cell.x >= 0:
		if path_goal != alert_cell and (at_path_end() or _far_apart(path_goal, alert_cell, 3.0)):
			_path_to(alert_cell)
		if cell() == alert_cell or at_path_end():
			alert_cell = Vector2i(-1, -1)
	else:
		# far from everyone (CBN's reality bubble): it stands about, and
		# looks round less often
		if not horde and _far_from_all(my):
			think_t = randf_range(2.5, 4.0)
			return
		if friendly:
			_ally_idle()
			return
		if at_path_end() and randf() < 0.3:
			var c := cell() + Vector2i(randi_range(-6, 6), randi_range(-6, 6))
			if world.map.passable_z(c):
				set_path(c, world.map.astar_z)


## Climbing: next to a wall with floor or roof on top of it, and enough
## bodies piled round (zombies and corpses within a tile, itself counted).
## Those needed for the pile stay at the bottom; everyone else on it climbs,
## all together, slowly working their way up.
func _climb_tick(dt: float) -> bool:
	var map = world.map
	var h: Dictionary = Content.balance().get("horde", {})
	var my: Vector2i = cell()
	# only out under the open sky: there must be room above it to climb into
	# (not up through a ceiling)
	if not open_above(my):
		_climb_t = 0.0
		return false
	# where to climb: the wall beside it whose top is nearest the target
	var best := Vector2i(-1, -1)
	var wall := Vector2i(-1, -1)
	var bd := INF
	for dd in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(-1, -1), Vector2i(1, -1), Vector2i(-1, 1)]:
		var wc: Vector2i = my + dd
		if map.passable_z(wc) or map.no_floor(wc):
			continue
		var top: Vector2i = map.shifted(wc, 1)
		if top.x < 0 or map.move_cost(top) <= 0:
			continue
		var dist: float = Vector2(map.local(top) - map.local(target.cell())).length()
		if dist < bd:
			bd = dist
			best = top
			wall = wc
	if best.x < 0:
		_climb_t = 0.0
		return false
	var need := int(h.get("climb_pile", 5))
	var pile := pile_size()
	if pile < need:
		_climb_t = 0.0
		return false
	moving = false
	# a moment for the pile to settle, then everyone on it above the bottom
	# `need` goes up at once (corpses count towards the bottom)
	_climb_t += dt
	if _climb_t < float(h.get("climb_gather_seconds", 1.0)):
		return true
	_climb_t = 0.0
	var crowd: Array = []
	var dead := 0
	for m in world.monsters:
		if is_instance_valid(m) and m.alive and m._climb_p < 0.0 and map.same_level(m.cell(), my) \
				and max(abs(m.cell().x - my.x), abs(m.cell().y - my.y)) <= 4 and (m == self or (m.climbing and m.target == target)):
			crowd.append(m)   # the crowd round the wall, after the same one
	dead = world.corpses_near(my, 1)
	var others := 0   # on the pile but not after anyone up there: they stay at the bottom too
	for m in world.monsters:
		if is_instance_valid(m) and m.alive and not m in crowd and m._climb_p < 0.0 and map.same_level(m.cell(), my) \
				and max(abs(m.cell().x - my.x), abs(m.cell().y - my.y)) <= 1:
			others += 1
	var stay: int = max(0, need - dead - others)
	if crowd.size() <= stay:
		return true   # holding up the pile
	var wc: Vector2 = map.center(wall)
	crowd.sort_custom(func(a, b): return a.position.distance_squared_to(wc) < b.position.distance_squared_to(wc))
	var n := crowd.size() - stay
	for m in crowd:
		if n <= 0:
			break
		if m.open_above(m.cell()):
			m._start_climb(wall, best)
			n -= 1
	return true


## Open air over this tile (no ceiling)?
func open_above(c: Vector2i) -> bool:
	var a: Vector2i = world.map.shifted(c, 1)
	return a.x >= 0 and world.map.no_floor(a)


## Up the wall from wherever it stands on the pile: its own wall if it's next
## to one with a floor on top, else the one the pile is against.
func _start_climb(wall: Vector2i, top: Vector2i) -> void:
	var map = world.map
	var my: Vector2i = cell()
	for dd in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		var wc: Vector2i = my + dd
		if not map.passable_z(wc) and not map.no_floor(wc):
			var t2: Vector2i = map.shifted(wc, 1)
			if t2.x >= 0 and map.move_cost(t2) > 0:
				wall = wc
				top = t2
				break
	_climb_t = 0.0
	_climb_p = 0.0
	_climb_from = position
	_climb_wall = map.center(wall)
	_climb_top = top
	clear_path()


## Bodies piled within a tile: zombies (not ones already climbing) and corpses.
func pile_size() -> int:
	var map = world.map
	var my: Vector2i = cell()
	var n := 0
	for m in world.monsters:
		if is_instance_valid(m) and m.alive and m._climb_p < 0.0 and map.same_level(m.cell(), my) \
				and max(abs(m.cell().x - my.x), abs(m.cell().y - my.y)) <= 1:
			n += 1
	return n + world.corpses_near(my, 1)


## Up the wall at a fraction of walking speed; at the top it steps onto the
## floor above (seen from there, it moves smoothly up over the edge).
func _climb_step(dt: float) -> void:
	var h: Dictionary = Content.balance().get("horde", {})
	var rate: float = speed / 100.0 * Game.move_scale * float(h.get("climb_speed", 0.25))
	var dist: float = max(0.3, _climb_from.distance_to(_climb_wall) / T())
	_climb_p += dt * rate / dist
	moving = true
	facing_left = _climb_wall.x < _climb_from.x
	if _climb_p < 1.0:
		position = _climb_from.lerp(_climb_wall, _climb_p)
		return
	_climb_p = -1.0
	var map = world.map
	if map.move_cost(_climb_top) > 0:
		position = map.center(_climb_top)
		_on_floor_changed()
		if randf() < 0.5:
			world.effects.float_text(position + Vector2(0, -T() * 0.6), tr("climbs up"), Color(1, 0.6, 0.5))
	else:
		position = _climb_from   # the top's gone: back down
	clear_path()
	think_t = 0.0


func is_climbing() -> bool:
	return _climb_p >= 0.0


func anim_tick(dt: float) -> void:
	super.anim_tick(dt)
	if _climb_p >= 0.0:
		z_index += 660   # drawn over the edge of the floor above while it climbs


## A bot of yours with nothing to fight: a mobile one keeps near your
## people (the one you control, or the nearest), turrets stay put.
func _ally_idle() -> void:
	if flags.has("IMMOBILE"):
		return
	var lead = Game.controlled if Game.controlled != null and is_instance_valid(Game.controlled) and Game.controlled in world.survivors else null
	if lead == null:
		var bd := INF
		for s in world.survivors:
			if s.alive and s.position.distance_to(position) < bd:
				bd = s.position.distance_to(position)
				lead = s
	if lead == null:
		return
	if position.distance_to(lead.position) > T() * 4.0 and (at_path_end() or path_goal.distance_to(lead.cell()) > 3.0):
		var c: Vector2i = world.map.nearest_passable(lead.cell() + Vector2i(randi_range(-2, 2), randi_range(-2, 2)))
		set_path(c, world.map.astar_z)


# ---- a monster with a gun (turrets, armed bots): what Combat.fire asks of a shooter

func wielded() -> Dictionary:
	return gun


func active_gun() -> Dictionary:
	if not gun.is_empty():
		gun.loaded = int(ammo.get(str(gun.ammo), 0))
	return gun


## CBN fake skills and dex in its gun special: a turret (gun 8) is steady, a
## secubot (gun 2) sprays.
func current_dispersion() -> float:
	if gun.is_empty():
		return 0.0
	var lvl := 4.0
	for fs in Content.as_array(gun_sp.get("fake_skills", [])):
		if typeof(fs) == TYPE_ARRAY and fs.size() >= 2 and str(fs[0]) == "gun":
			lvl = float(fs[1])
	var gi: Dictionary = Content.gun_info(str(gun.id)) if Content.items.has(str(gun.id)) else {}
	var ai: Dictionary = Content.ammo_info(str(gun.ammo)) if str(gun.ammo) != "" else {"dispersion": 0}
	var dex: float = float(gun_sp.get("fake_dex", 8))
	return max(30.0, float(gi.get("dispersion", 150)) + float(ai.get("dispersion", 0)) + (10.0 - min(10.0, lvl)) * 40.0 + max(0.0, 10.0 - dex) * 8.0) * 0.6


func add_recoil(_r: float) -> void:
	pass


func practice(_id: String, _n: float) -> void:
	pass


## Its farthest gun range (CBN "ranges": the last band's end), tiles.
func gun_range() -> float:
	var r := 0.0
	for band in Content.as_array(gun_sp.get("ranges", [])):
		if typeof(band) == TYPE_ARRAY and band.size() >= 2:
			r = max(r, float(band[1]))
	return r if r > 0.0 else 20.0


## Fires its gun at the target (a burst at AUTO range). True if it did.
func fire_gun(tgt, d: float) -> bool:
	if gun.is_empty() or int(ammo.get(str(gun.ammo), 0)) <= 0 or not Content.items.has(str(gun.ammo)):
		return false
	if friendly and world.hold_fire:
		return false   # (a deployed turret follows the team's Hold fire)
	if d > gun_range() or not world.clear_sight(position, tgt.position):
		return false
	if friendly and not world.line_of_fire_clear(self, tgt):
		return false
	var shots := 1
	for band in Content.as_array(gun_sp.get("ranges", [])):
		if typeof(band) == TYPE_ARRAY and band.size() >= 3 and d >= float(band[0]) and d <= float(band[1]) and str(band[2]) in ["AUTO", "BURST"]:
			shots = 3
	var ang: float = (tgt.position - position).angle()
	facing_left = cos(ang) < 0.0
	for k in shots:
		active_gun()
		if int(gun.loaded) <= 0:
			break
		if Combat.fire(world, self, ang):
			ammo[str(gun.ammo)] = int(gun.loaded)
	return true


## Paths are the dear part of chasing (hundreds chase at once on a big
## map): a new one when the old one ran out or the target has moved a good
## way compared with how far off it is, and now and then anyway.
func _need_repath(tc: Vector2i) -> bool:
	if at_path_end():
		return true
	var map = world.map
	var lv: bool = map.has_levels()
	if path_goal != tc and lv and not map.same_level(path_goal, tc):
		return true
	var d: float = Vector2((map.local(tc) if lv else tc) - (map.local(cell()) if lv else cell())).length()
	if path_goal != tc and _far_apart(path_goal, tc, max(1.5, d * 0.25)):
		return true
	return randf() < (0.3 if d < 12.0 else 0.08)


func _far_apart(a: Vector2i, b: Vector2i, tiles: float) -> bool:
	var map = world.map
	if map.has_levels():
		if not map.same_level(a, b):
			return true
		return Vector2(map.local(a) - map.local(b)).length() > tiles
	return Vector2(a - b).length() > tiles


## Speed only changes with the tile it's on (and being slowed): kept per tile
## for a second (every step asked, for hundreds of monsters).
var _tps_c := Vector2i(-99, -99)
var _tps_t := -99.0
var _tps_v := 1.0


func tiles_per_sec() -> float:
	var c: Vector2i = cell()
	if slow_t > 0.0:
		return super()
	if c == _tps_c and world.sim_t - _tps_t < 1.0:
		return _tps_v
	_tps_v = super()
	_tps_c = c
	_tps_t = world.sim_t
	return _tps_v


func _far_from_all(my: Vector2i) -> bool:
	var lv: bool = world.map.has_levels()
	var ml: Vector2i = world.map.local(my) if lv else my
	var mz: int = world.map.level_of(my) if lv else 0
	for s in world.survivors:
		if not s.alive:
			continue
		var sc: Vector2i = s.cell()
		var d: float = Vector2(ml - (world.map.local(sc) if lv else sc)).length()
		if lv:
			d += 12.0 * abs(world.map.level_of(sc) - mz)
		if d < 40.0:
			return false
	return true


func _path_to(c: Vector2i) -> void:
	using_bash_grid = false
	# (no use looking for a way round to someone it already knows it can't
	# walk to: on a big map a failed search goes over the whole floor)
	if (_reach_ok or target == null) and set_path(c, world.map.astar_z) and not path.is_empty():
		return
	using_bash_grid = true
	# no way round: join one already breaking through for the same prey
	# (GROUP_BASH strength adds up) rather than start on a wall of its own
	if target != null:
		var my: Vector2i = cell()
		for m in world.monsters:
			if m != self and m.alive and m.target == target and m.bashing.x >= 0 and world.map.same_level(m.bashing, my) \
					and Vector2(m.bashing - my).length() < 10.0:
				if set_path(m.bashing, world.map.astar_zb, true) and not path.is_empty():
					return
	set_path(c, world.map.astar_zb, true)


func _bash_tick(dt: float) -> void:
	var map = world.map
	var b = map.bash_info(bashing)
	if b == null or map.passable_z(bashing):
		bashing = Vector2i(-1, -1)
		clear_path()
		return
	var tgt: Vector2 = map.center(bashing)
	if b.has("veh"):
		# a vehicle in the way: claws and fists on its doors and windows
		if position.distance_to(tgt) > T() * 1.25:
			step_to(tgt, dt)
			return
		moving = false
		facing_left = tgt.x < position.x
		if attack_cd > 0.0:
			return
		attack_cd = attack_interval()
		var vm = b.veh.mount_at_cell(bashing)
		if vm != null:
			b.veh.damage_mount(vm, bash_power() + group_bash_power(tgt) * 0.5)
			Sound.play("smash_fail", "vehicle", tgt, 50.0, 600)
			world.effects.bash_hit(tgt)
		return
	if position.distance_to(tgt) > T() * 1.25:
		step_to(tgt, dt)
		return
	moving = false
	facing_left = tgt.x < position.x
	if attack_cd > 0.0:
		return
	attack_cd = attack_interval()
	_bash_hit(b, tgt)


func _bash_hit(b, tgt: Vector2) -> void:
	var map = world.map
	var i: int = map.idx(bashing)
	var bash: Dictionary = b.info.bash
	var str_min := float(bash.get("str_min", 10))
	# Only damage it if the bash power beats str_min; GROUP_BASH zombies
	# within 2 tiles of the obstacle add their power together.
	var power := bash_power()
	var group := group_bash_power(tgt)
	if group <= str_min:
		Sound.play("smash_fail", map.furn_id(bashing) if b.furn else map.ter_id(bashing), tgt, 50.0, 600)
		if randf() < 0.15:
			world.effects.float_text(tgt + Vector2(0, -T() * 0.5), "thud", Color(0.7, 0.7, 0.6))
		return
	if not map.bash_hp.has(i):
		map.bash_hp[i] = float(randi_range(int(str_min), max(int(str_min), int(bash.get("str_max", 50)))))
	map.bash_hp[i] -= power
	# (no cell_changed for a hit: nothing shows the damage, and it redrew
	# the map chunk and the fog every blow)
	var bid: String = map.furn_id(bashing) if b.furn else map.ter_id(bashing)
	world.effects.bash_hit(tgt)
	if randf() < 0.25:
		world.effects.float_text(tgt + Vector2(0, -T() * 0.5), str(bash.get("sound_fail", "whump!")), Color(0.9, 0.8, 0.6))
	if map.bash_hp[i] > 0.0:
		Sound.play("smash_fail", bid, tgt, 70.0, 250)
	if map.bash_hp[i] <= 0.0:
		Sound.play("smash_success", bid, tgt)
		var name: String = b.info.name
		Construction.bash_result(world, bashing, world.rng)
		world.effects.float_text(tgt + Vector2(0, -T() * 0.5), str(bash.get("sound", "crash!")), Color(1, 0.7, 0.4))
		if b.furn or not b.info.flags.has("TREE"):
			Game.note("combat", tr("Zombies smashed through the %s!") % name, Color(1, 0.55, 0.4))
		bashing = Vector2i(-1, -1)
		clear_path()


## Bash power: CBN's maximum melee roll plus bash_strength where a monster has it.
func bash_power() -> float:
	return (float(int(mtype.get("melee_dice", 1)) * int(mtype.get("melee_dice_sides", 3))) + float(mtype.get("bash_strength", 0))) * dmg_mult


## Horde compression: this one stands in for several. Their HP together
## (k_hp times its own) and their damage together (k_dmg times its hits and
## bashing, its special attacks that much more often).
func compress_by(k_hp: float, k_dmg: float) -> void:
	max_hp = maxf(1.0, round(max_hp * k_hp))
	hp = max_hp
	dmg_mult = maxf(1.0, k_dmg)
	for k in specials:
		specials[k].cd = maxf(0.5, float(specials[k].cd) / dmg_mult)
		specials[k].t = minf(float(specials[k].t), float(specials[k].cd))


func group_bash_power(at: Vector2) -> float:
	var total := bash_power()
	if not flags.has("GROUP_BASH"):
		return total
	for m in world.monsters:
		if m != self and m.alive and m.flags.has("GROUP_BASH") and m.position.distance_to(at) <= T() * 2.5:
			total += m.bash_power()
	return total


func die() -> void:
	super.die()
	Sfx.monster_death(self, last_overkill)
	var drops = mtype.get("death_drops", null)
	if drops != null:
		world.map.add_items(cell() if world.map.passable_z(cell()) else world.map.nearest_passable(cell()), ItemGroups.roll(drops, world.rng))
	MonsterSpecials.on_death(world, self)
	if animal:
		_tell_kin("FRIEND_DIED", 15.0, _last_hit_by)
	world.on_monster_died(self)


## One of ours: a green ring under it, so it isn't mistaken for a threat.
func _draw_overlays(center: Vector2, _mod: Color) -> void:
	if friendly and alive:
		draw_arc(center + Vector2(0, T() * 0.32), T() * 0.36, 0.0, TAU, 20, Color(0.35, 0.95, 0.45, 0.85), 1.5)


# ---------------------------------------------------------------- animals

var _last_hit_by = null


func take_damage(amount: float, source = null) -> void:
	if alive and amount > 0.0 and source != null and is_instance_valid(source) and source != self:
		_last_hit_by = source   # (who killed it, for traits)
	if alive and animal and amount > 0.0:
		if source != null and is_instance_valid(source) and source != self:
			foe = source
			_last_hit_by = source
		# CBN HURT: 1 + damage/3, to anger or fear
		_trigger("HURT", 1.0 + amount / 3.0)
		if alive and hp - amount > 0.0:
			_tell_kin("FRIEND_ATTACKED", 15.0, source)
		attitude = _attitude()
	super.take_damage(amount, source)


## The others of its kind round it hear about it (FRIEND_ATTACKED / _DIED).
func _tell_kin(trig: String, amount: float, source) -> void:
	for m in world.animals:
		if m != self and is_instance_valid(m) and m.alive and m.faction == faction and m.position.distance_to(position) < T() * 8.0:
			if m._triggers.get(trig, "") == "anger" and source != null and is_instance_valid(source):
				m.foe = source
			m._trigger(trig, amount)
			m.attitude = m._attitude()


func _trigger(t: String, amount: float) -> void:
	match _triggers.get(t, ""):
		"anger":
			anger += amount
		"fear":
			morale -= amount
		"placate":
			anger -= amount


## A sound it hears (CBN SOUND trigger: how loud it still is here).
func hear(volume: float, dist_tiles: float) -> void:
	var v: float = (2.0 * volume if flags.has("GOODHEARING") else volume) - dist_tiles
	if v > 0.0:
		_trigger("SOUND", v)
		attitude = _attitude()


## CBN monster::attitude: fleeing, following (stalking), ignoring, attacking.
func _attitude() -> String:
	if run_t > 0.0:
		return "flee"
	if morale < 0.0:
		if morale + anger > 0.0 and hp > max_hp / 3.0:
			return "follow"
		return "flee"
	if anger <= 0.0:
		return "flee" if hp <= 0.6 * max_hp else "ignore"
	if anger < 10.0:
		return "follow"
	return "attack"


## Dangerous to people right now (what the survivors defend against).
func is_threat() -> bool:
	return not animal or friendly or attitude == "attack"


func _people_in_sight(my: Vector2i, vis: float) -> Array:
	var out: Array = []
	for s in world.survivors + world.neutrals + world.hostiles:
		if not s.alive or (world.map.has_levels() and not world.map.same_level(s.cell(), my)):
			continue
		if Traits.animals_ignore(s) and s != foe:
			continue   # Animal Empathy: left alone (unless they attacked it)
		var d: float = position.distance_to(s.position) / T()
		if d < 4.0 or (d < vis and world.map.los(my, s.cell())):
			out.append([s, d])
			if Traits.terrifying(s) and d < 8.0:
				morale -= 2.0   # Terrifying: more likely to run
	return out


func _nearest_animal(my: Vector2i, vis: float):
	var best = null
	var bd := INF
	for a in world.animals:
		if not is_instance_valid(a) or not a.alive or (world.map.has_levels() and not world.map.same_level(a.cell(), my)):
			continue
		var d: float = position.distance_to(a.position) / T()
		if d < bd and (d < 4.0 or (d < vis and world.map.los(my, a.cell()))):
			bd = d
			best = a
	return best


func _think_animal() -> void:
	var my: Vector2i = cell()
	var vis: float = vision_tiles(world.light_at(my))
	var people: Array = _people_in_sight(my, vis)
	# triggers, once a "turn" (CBN monster::process_triggers)
	var nearest = null
	var nd := INF
	for e in people:
		if e[1] < nd:
			nd = e[1]
			nearest = e[0]
	if _triggers.has("PLAYER_CLOSE"):
		var close := 0.0
		for e in people:
			if e[1] <= 5.0:
				close += 5.0 - e[1]
		if close > 0.0:
			_trigger("PLAYER_CLOSE", close)
	if _triggers.has("PLAYER_WEAK") and nearest != null and nearest.hp < nearest.max_hp * 0.7:
		_trigger("PLAYER_WEAK", maxf(0.0, 10.0 - 100.0 * nearest.hp / maxf(1.0, nearest.max_hp) / 15.0))
	if _triggers.has("STALK") and anger > 0.0 and randi() % 5 == 0:
		_trigger("STALK", 1.0)
	if _triggers.has("MATING_SEASON") and world.env != null and world.env.season() == "spring" and randi() % 4 == 0:
		_trigger("MATING_SEASON", 1.0)
	# back towards its nature
	var base_anger := float(mtype.get("aggression", 0))
	var base_morale := float(mtype.get("morale", 0))
	if randi() % 4 == 0:
		anger = move_toward(anger, base_anger, 1.0)
	if randi() % 4 == 0:
		morale = move_toward(morale, base_morale, 1.0)
	attitude = _attitude()
	if foe != null and (not is_instance_valid(foe) or not foe.alive):
		foe = null
	# the dead close by are a danger too
	var zed = null
	var zd := INF
	for m in world.monsters:
		if m == self or not m.alive or m.animal or m.friendly:
			continue
		var d: float = position.distance_to(m.position) / T()
		if d < zd and d < minf(vis, 10.0):
			zd = d
			zed = m
	# time to go (wild animals that came near the base)
	if Game.time >= leave_at:
		target = null
		var edge: Vector2i = world.map_edge_cell(my)
		if my.distance_to(edge) <= 1.5 or Game.time >= leave_at + 7200.0:   # (or no way out: gone anyway)
			world.animal_left(self)
			return
		if path_goal != edge or at_path_end():
			set_path(edge, world.map.astar_z)
		return
	match attitude:
		"attack":
			var t = foe if foe != null and position.distance_to(foe.position) < T() * maxf(vis, 8.0) else null
			if t == null:
				t = nearest
				if zed != null and zd < nd:
					t = zed
			if t != target:
				target = t
				clear_path()
			if target != null and _need_repath(target.cell()):
				_path_to(target.cell())
			if target == null:
				_wander()
		"follow":
			target = null
			var w = nearest if nearest != null else zed
			if w != null and position.distance_to(w.position) > T() * 3.5:
				var tc: Vector2i = w.cell()
				if at_path_end() or _far_apart(path_goal, tc, 2.0):
					_path_to(tc)
			elif w != null:
				clear_path()
				moving = false
			else:
				_wander()
		"flee":
			target = null
			var from = foe if foe != null else nearest
			if from == null or (zed != null and zd < nd):
				from = zed if zed != null else from
			if from != null and position.distance_to(from.position) < T() * maxf(vis, 12.0):
				_run_from(from.position)
			else:
				_wander()
		_:
			target = null
			# grazing about; the dead coming at it: away (if it isn't the fighting kind)
			if zed != null and zd < 5.0 and anger < 10.0:
				_run_from(zed.position)
			else:
				_wander()


func _wander() -> void:
	if at_path_end() and randf() < 0.25:
		var c := cell() + Vector2i(randi_range(-6, 6), randi_range(-6, 6))
		if world.map.in_bounds(c) and world.map.passable_z(c):
			set_path(c, world.map.astar_z)


## Off and away from `p`: a spot ten tiles the other way (or to the side if
## that's blocked).
func _run_from(p: Vector2) -> void:
	var my: Vector2i = cell()
	var away: Vector2 = (position - p)
	if away.length() < 0.01:
		away = Vector2(randf() - 0.5, randf() - 0.5)
	away = away.normalized()
	if not at_path_end() and Vector2(path_goal - my).normalized().dot(away) > 0.5 and Vector2(path_goal - my).length() > 3.0:
		return   # already running the right way
	for ang in [0.0, 0.6, -0.6, 1.2, -1.2, 1.8, -1.8]:
		var dvec: Vector2 = away.rotated(ang) * 10.0
		var c: Vector2i = my + Vector2i(roundi(dvec.x), roundi(dvec.y))
		if not world.map.in_bounds(c):
			c = Vector2i(clampi(c.x, 1, world.map.w - 2), clampi(c.y, 1, world.map.h - 2)) if not world.map.has_levels() else c
		if world.map.in_bounds(c) and world.map.passable_z(c) and c != my:
			set_path(c, world.map.astar_z)
			return
