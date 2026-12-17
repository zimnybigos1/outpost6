## Gates (CBN gates.json), traps (traps.json) and locks (pry / lockpick data
## on CBN terrain and furniture).
extends RefCounted

const Sfx = preload("res://scripts/core/sfx.gd")

const ItemGroups = preload("res://scripts/core/itemgroups.gd")
const Needs = preload("res://scripts/game/needs.gd")
const DIRS := [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]


# --------------------------------------------------------------- gates

## The gate a control tile (winch, pulley, barn door control...) works, or {}.
static func gate_def(map, c: Vector2i) -> Dictionary:
	return Content.gates.get(map.ter_id(c), {})


static func _walls(g: Dictionary) -> Array:
	var w = g.get("walls", [])
	return w if typeof(w) == TYPE_ARRAY else [w]


## Gate tiles worked by the control at `c` (as BN: from each wall next to the
## control, the line of gate tiles running away from it).
static func gate_tiles(map, c: Vector2i) -> Array:
	var g := gate_def(map, c)
	if g.is_empty():
		return []
	var door := str(g.get("door", ""))
	var floor_id := str(g.get("floor", ""))
	var walls := _walls(g)
	var out: Array = []
	for d in DIRS:
		var wall: Vector2i = c + d
		if not map.in_bounds(wall) or not map.ter_id(wall) in walls:
			continue
		for d2 in DIRS:
			var p: Vector2i = wall + d2
			if p == c:
				continue
			var n := 0
			while map.in_bounds(p) and map.ter_id(p) in [door, floor_id] and n < 20:
				if not p in out:
					out.append(p)
				p += d2
				n += 1
	return out


static func gate_is_open(map, c: Vector2i) -> bool:
	var g := gate_def(map, c)
	for p in gate_tiles(map, c):
		if map.ter_id(p) == str(g.get("door", "")):
			return false
	return true


## Opens or closes the gate. Returns a message for the log.
static func operate_gate(world, c: Vector2i, want_open = null) -> String:
	var map = world.map
	var g := gate_def(map, c)
	var tiles := gate_tiles(map, c)
	if tiles.is_empty():
		return Lang.t("The %s is not connected to a gate.") % map.ti(c).name
	var open: bool = not gate_is_open(map, c) if want_open == null else bool(want_open)
	var door := str(g.get("door", ""))
	var floor_id := str(g.get("floor", ""))
	var blocked := 0
	for p in tiles:
		if open and map.ter_id(p) == door:
			map.set_ter(p, floor_id)
			world.on_tile_rebuilt(p)
		elif not open and map.ter_id(p) == floor_id:
			if world.actor_on(p):
				blocked += 1
				continue
			map.set_ter(p, door)
			world.on_tile_rebuilt(p)
	Sound.play("open_door" if open else "close_door", door, map.center(c))
	if blocked > 0:
		return Lang.t("The gate cannot close: something is in the way.")
	return Lang.t("The gate swings open.") if open else Lang.t("The gate closes.")


## Every gate control on the map.
static func gate_controls(map) -> Array:
	var out: Array = []
	var ids := {}
	for id in Content.gates:
		var i: int = Content.tidx(id)
		if i >= 0:
			ids[i] = true
	if ids.is_empty():
		return out
	for k in map.ter.size():
		if ids.has(map.ter[k]):
			out.append(map.cell_of_idx(k))
	return out


static func gate_moves_s(map, c: Vector2i) -> float:
	return float(gate_def(map, c).get("moves", 1000)) / 100.0


# --------------------------------------------------------------- traps

## The trap an item sets (its CBN place_trap use action), or "".
static func trap_for_item(id: String) -> String:
	var ua = Content.item(id).get("use_action", null)
	if typeof(ua) == TYPE_ARRAY and ua.size() > 0:
		ua = ua[0]
	if typeof(ua) == TYPE_DICTIONARY and str(ua.get("type", "")) == "place_trap":
		var t := str(ua.get("trap", ""))
		if t == "tr_engine":
			return ""   # blade engines need several tiles; not supported
		return t if Content.traps.has(t) else ""
	return ""


static func trap_set_time(id: String) -> float:
	var ua = Content.item(id).get("use_action", {})
	if typeof(ua) == TYPE_ARRAY and ua.size() > 0:
		ua = ua[0]
	return float(ua.get("moves", 150)) / 100.0 * 3.0 if typeof(ua) == TYPE_DICTIONARY else 4.5


static func trap_name(tid: String) -> String:
	return Content.tr_name(Content.traps.get(tid, {}).get("name", tid))


static func set_trap(world, c: Vector2i, tid: String, item_id: String) -> void:
	world.traps[world.map.idx(c)] = {"id": tid, "item": item_id}


## Takes a trap apart: its CBN `drops` land on the tile.
static func disarm(world, c: Vector2i) -> void:
	var k: int = world.map.idx(c)
	var t: Dictionary = world.traps.get(k, {})
	if t.is_empty():
		return
	world.traps.erase(k)
	# taken apart on purpose: the trap zone stops setting one here
	for z in world.get("trap_zones") if world.get("trap_zones") != null else []:
		z.cells.erase(k)
	for d in Content.as_array(Content.traps.get(t.id, {}).get("drops", [])):
		if typeof(d) == TYPE_STRING and Content.items.has(d):
			world.map.add_item(c, ItemGroups.make(d, 1))
		elif typeof(d) == TYPE_DICTIONARY and Content.items.has(str(d.get("item", ""))):
			world.map.add_item(c, ItemGroups.make(str(d.item), int(d.get("quantity", 1)), int(d.get("charges", -1))))


## A monster steps on a trap: CBN trap actions.
static func trigger(world, m, c: Vector2i, terrain_trap: String = "") -> void:
	var k: int = world.map.idx(c)
	var t: Dictionary = world.traps.get(k, {})
	if terrain_trap != "":
		if m.flags.has("FLIES") or not Content.traps.has(terrain_trap):
			return
		t = {"id": terrain_trap, "item": ""}
	if t.is_empty():
		return
	var trn: Dictionary = Content.traps.get(t.id, {})
	var act := str(trn.get("action", "none"))
	var _name := trap_name(t.id)
	var vd: Dictionary = trn.get("vehicle_data", {}) if typeof(trn.get("vehicle_data", {})) == TYPE_DICTIONARY else {}
	if vd.has("sound"):
		world.effects.float_text(world.map.center(c) + Vector2(0, -world.map.T), str(vd.sound), Color(1, 0.85, 0.5))
	trap_sound(world, c, t.id, act)
	match act:
		"beartrap":
			m.take_damage(randf_range(10, 20), null)
			m.stun_t = max(m.stun_t, randf_range(6.0, 12.0))
			world.noise(world.map.center(c), 8)
			disarm(world, c)   # sprung: the trap lies there to be reset
		"board", "caltrops", "caltrops_glass", "glass":
			m.take_damage(randf_range(4, 9), null)
			m.slow_t = max(m.slow_t, 1.5)
		"tripwire":
			m.stun_t = max(m.stun_t, 1.5)
		"crossbow":
			if randf() < 0.3:
				m.take_damage(randf_range(15, 25), null)
			world.traps.erase(k)
			disarm_drops_only(world, c, trn)
		"shotgun":
			if randf() < 0.7:
				m.take_damage(randf_range(30, 50), null)
			world.noise(world.map.center(c), 25)
			world.traps.erase(k)
			disarm_drops_only(world, c, trn)
		"landmine":
			world.traps.erase(k)
			explode(world, c, 45.0, 2)
		"pit":
			m.stun_t = max(m.stun_t, 3.0)
			m.take_damage(randf_range(2, 6), null)
		"pit_spikes":
			m.stun_t = max(m.stun_t, 3.0)
			m.take_damage(randf_range(12, 25), null)
		"pit_glass":
			m.stun_t = max(m.stun_t, 3.0)
			m.take_damage(randf_range(10, 20), null)
		"bubble":
			world.noise(world.map.center(c), 6)
			world.traps.erase(k)
		_:
			return
	if m.alive and act in ["beartrap", "pit", "pit_spikes", "pit_glass", "tripwire"]:
		world.effects.float_text(m.position + Vector2(0, -world.map.T * 0.8), Lang.t("caught!"), Color(1, 0.85, 0.4))


## A trap going off, as CBN's trapfunc plays it (trap bear_trap / snare /
## glass_caltrops / glass / bubble_wrap / dissector / teleport, the
## shotgun and crossbow traps as guns).
static func trap_sound(world, c: Vector2i, tid: String, act: String) -> void:
	var pos: Vector2 = world.map.center(c)
	match act:
		"beartrap":
			Sound.play("trap", "bear_trap", pos, 80.0, 200)
		"caltrops_glass":
			Sound.play("trap", "glass_caltrops", pos, 60.0, 200)
		"glass":
			Sound.play("trap", "glass", pos, 60.0, 200)
		"bubble":
			Sound.play("trap", "bubble_wrap", pos, 60.0, 200)
		"snare_light", "snare_heavy", "snare":
			Sound.play("trap", "snare", pos, 60.0, 200)
		"dissector":
			Sound.play("trap", "dissector", pos, 80.0, 200)
		"telepad":
			Sound.play("trap", "teleport", pos, 80.0, 200)
		"crossbow":
			Sound.play("fire_gun", "crossbow", pos, 80.0, 0)
		"shotgun":
			Sound.play("fire_gun", "shotgun_s" if tid.contains("_1") else "shotgun_d", pos, 100.0, 0)


static func disarm_drops_only(world, c: Vector2i, trn: Dictionary) -> void:
	for d in Content.as_array(trn.get("drops", [])):
		if typeof(d) == TYPE_STRING and Content.items.has(d):
			world.map.add_item(c, ItemGroups.make(d, 1))


## An explosion: damage falling off with distance, smashed terrain, smoke, noise.
static func explode(world, c: Vector2i, power: float, radius: int) -> void:
	var map = world.map
	var center: Vector2 = map.center(c)
	for a in world.all_actors():
		if not a.alive:
			continue
		var d: float = a.position.distance_to(center) / map.T
		if d <= radius + 0.5:
			var dmg := power * (1.0 - d / (radius + 1.0)) * randf_range(0.8, 1.2)
			a.take_damage(max(1.0, dmg), null)
			if a.faction == "survivor" and a.alive:
				Needs.on_wounded(a, dmg, "bash")
	for dy in range(-radius, radius + 1):
		for dx in range(-radius, radius + 1):
			var p := c + Vector2i(dx, dy)
			if not map.in_bounds(p):
				continue
			world.fields.add(p, "fd_smoke", 2)
			if Vector2(dx, dy).length() <= 1.0 and map.bash_info(p) != null:
				if world.has_method("bash_tile"):
					world.bash_tile(p, power)
	world.noise(center, 40)
	world.effects.explosion(center, radius)
	world.effects.float_text(center, Lang.t("BOOM!"), Color(1, 0.6, 0.2))
	Sfx.explosion(center, power)


# --------------------------------------------------------------- locks

## CBN `pry` data of the terrain or furniture at `c`, or {}.
static func pry_data(map, c: Vector2i) -> Dictionary:
	if map.has_furn(c):
		var f = Content.furniture.get(map.furn_id(c), {}).get("pry", null)
		if typeof(f) == TYPE_DICTIONARY:
			return f
	var t = Content.terrain.get(map.ter_id(c), {}).get("pry", null)
	return t if typeof(t) == TYPE_DICTIONARY else {}


static func lockpick_result(map, c: Vector2i) -> String:
	if map.has_furn(c):
		var r := str(Content.furniture.get(map.furn_id(c), {}).get("lockpick_result", ""))
		if r != "":
			return r
	return str(Content.terrain.get(map.ter_id(c), {}).get("lockpick_result", ""))


static func is_locked(map, c: Vector2i) -> bool:
	return not pry_data(map, c).is_empty() or lockpick_result(map, c) != ""


## Best level of a tool quality the survivor carries.
static func carried_quality(s, q: String) -> int:
	var best := 0
	for it in s.inventory:
		best = max(best, int(Content.item_qualities(it.id).get(q, 0)))
	return best


## One pry attempt (BN: 4d(difficulty - bonus) against 4d(STR)). Returns
## "ok", "fail", "broke" or "tool" (no good enough tool).
static func pry(world, s, c: Vector2i) -> String:
	var map = world.map
	var pd := pry_data(map, c)
	if pd.is_empty():
		return "fail"
	var lvl := carried_quality(s, "PRY")
	var need := int(pd.get("pry_quality", 1))
	if lvl < need:
		return "tool"
	var diff: int = int(pd.get("difficulty", 10)) - (lvl - need) * int(pd.get("pry_bonus_mult", 1))
	world.noise(map.center(c), float(pd.get("noise", 12)) * 0.6)
	if _dice(4, max(1, diff)) < _dice(4, s.st):
		_apply(world, c, str(pd.get("new_ter_type", "")), str(pd.get("new_furn_type", "")))
		Game.note("other", "%s: %s" % [s.sname, Content.tr_name(pd.get("success_message", "It opens."))], Color(0.7, 0.9, 0.7), c)
		return "ok"
	if pd.get("breakable", false) and randf() < 0.1:
		_apply(world, c, str(pd.get("break_ter_type", "")), str(pd.get("break_furn_type", "")))
		for bi in Content.as_array(pd.get("break_items", [])):
			if typeof(bi) == TYPE_DICTIONARY and Content.items.has(str(bi.get("item", ""))) and randf() * 100.0 < float(bi.get("prob", 100)):
				map.add_item(c, ItemGroups.make(str(bi.item), 1))
		Game.note("other", "%s: %s" % [s.sname, Content.tr_name(pd.get("break_message", "It breaks."))], Color(1, 0.75, 0.5), c)
		return "broke"
	return "fail"


## One lockpicking attempt: mechanics, dexterity and the pick's quality.
static func lockpick(world, s, c: Vector2i) -> String:
	var map = world.map
	var res := lockpick_result(map, c)
	if res == "":
		return "fail"
	var q := carried_quality(s, "LOCKPICK")
	if q <= 0:
		return "tool"
	var chance: float = clamp(0.2 + 0.08 * s.skill("mechanics") + 0.03 * (s.dx - 8) + 0.1 * (q - 1), 0.05, 0.95)
	s.practice("mechanics", 3)
	if randf() < chance:
		if res.begins_with("f_"):
			_apply(world, c, "", res)
		else:
			_apply(world, c, res, "")
		Game.note("other", Lang.t("%s picks the lock.") % s.sname, Color(0.7, 0.9, 0.7), c)
		return "ok"
	return "fail"


## CBN card readers (iexamine::cardreader): the right ID card (used up)
## unlocks (and opens) the locked metal doors within 3 tiles and switches off the
## turrets round it (ID_CARD_DESPAWN); without one, an electrohack can try.
const CARD_READERS := {"t_card_science": "id_science", "t_card_military": "id_military", "t_card_industrial": "id_industrial"}


static func is_card_reader(map, c: Vector2i) -> bool:
	return map.in_bounds(c) and CARD_READERS.has(map.ter_id(c))


## Swipes a card (or hacks): returns what happened, for the log.
static func card_reader(world, s, c: Vector2i) -> String:
	var map = world.map
	var card: String = CARD_READERS.get(map.ter_id(c), "")
	var doors: Array = []
	for dy in range(-3, 4):
		for dx in range(-3, 4):
			var q := c + Vector2i(dx, dy)
			if map.in_bounds(q) and map.ter_id(q) == "t_door_metal_locked":
				doors.append(q)
	if doors.is_empty():
		return Lang.t("The nearby doors are already unlocked.")
	var how := ""
	if card != "" and s.has_item(card):
		s.inventory_take(card, 1)
		how = Lang.t("%s swipes the %s.") % [s.sname, Content.item_name(card)]
	elif s.has_item("electrohack"):
		var chance: float = clamp(0.25 + 0.1 * s.skill("computer") + 0.03 * (s.iq - 8), 0.05, 0.9)
		s.practice("computer", 5)
		world.noise(map.center(c), 4.0)
		if randf() >= chance:
			return Lang.t("%s fails to hack the card reader.") % s.sname
		how = Lang.t("%s hacks the card reader.") % s.sname
	else:
		return Lang.t("It needs a %s (or an electrohack).") % Content.item_name(card if card != "" else "id_science")
	for q in doors:   # (unlocked and slid open: a locked door looks just like a shut one)
		_apply(world, q, "t_door_metal_o" if Content.tidx("t_door_metal_o") >= 0 else "t_door_metal_c", "")
	for m in world.monsters.duplicate():
		if is_instance_valid(m) and m.flags.has("ID_CARD_DESPAWN") and map.level_of(m.cell()) == map.level_of(c) and Vector2(m.cell() - c).length() <= 24.0:
			world.animal_left(m)   # (switched off: gone)
	return how + " " + Lang.t("The nearby doors unlock and slide open.")


static func _apply(world, c: Vector2i, ter: String, furn: String) -> void:
	var map = world.map
	if ter != "" and Content.tidx(ter) >= 0:
		map.set_ter(c, ter)
	if furn != "" and Content.fidx(furn) >= 0:
		map.set_furn(c, furn)
	world.on_tile_rebuilt(c)


static func _dice(n: int, sides: int) -> int:
	var t := 0
	for i in n:
		t += randi_range(1, max(1, sides))
	return t


## Items in a locked safe, closed crate or similar can't be taken until it's opened.
static func sealed(map, c: Vector2i) -> bool:
	return map.sealed_at(c)
