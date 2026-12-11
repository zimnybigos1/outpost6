## Throwing: anything a survivor holds can be thrown (up to a weight their
## strength allows). Grenades (CBN items whose "pull pin" turns them into an
## active explosive), Molotovs and flashbangs go off; anything else hits
## whoever is on the tile it lands on, by weight and its bash/cut damage, and
## stays there, unless it's fragile (CBN SHATTERS: glass), which breaks and
## spills what was in it. Thrown things fly as a short arc.
extends RefCounted

const Sfx = preload("res://scripts/core/sfx.gd")

const Devices = preload("res://scripts/game/devices.gd")
const Fire = preload("res://scripts/game/fire.gd")
const Needs = preload("res://scripts/game/needs.gd")

const FUSE_S := 2.5          # seconds of action from landing to bang
const EXTRA_THROWN := ["rock", "sharp_rock", "throwing_knife", "throwing_axe", "javelin", "spear_wood", "bolas"]

static var _cache := {}


## {kind: grenade|molotov|flash|weapon, power, radius, frag, frag_range} or {}.
static func info(id: String) -> Dictionary:
	if _cache.has(id):
		return _cache[id]
	var out := {}
	var o := Content.item(id)
	var ua = o.get("use_action", null)
	var act := ""
	if typeof(ua) == TYPE_DICTIONARY and str(ua.get("type", "")) == "transform" and ua.has("target"):
		act = str(ua.target)
	if act != "" and Content.items.has(act):
		var aua = Content.item(act).get("use_action", null)
		if typeof(aua) == TYPE_DICTIONARY and str(aua.get("type", "")) == "explosion":
			if aua.get("do_flashbang", false):
				out = {"kind": "flash", "radius": 6}
			elif typeof(aua.get("explosion", null)) == TYPE_DICTIONARY:
				var ex: Dictionary = aua.explosion
				var fr = ex.get("fragment", {})
				var frag := 0.0
				var frange := 0
				if typeof(fr) == TYPE_DICTIONARY:
					frag = Content.num(fr.get("impact", {}).get("amount", 0)) if typeof(fr.get("impact", null)) == TYPE_DICTIONARY else 0.0
					frange = int(Content.num(fr.get("range", 0)))
				out = {"kind": "grenade", "power": Content.num(ex.get("damage", ex.get("power", 40))), "radius": max(1, int(Content.num(ex.get("radius", 2)))),
					"frag": frag, "frag_range": frange}
		elif typeof(aua) == TYPE_STRING and str(aua) == "MOLOTOV_LIT":
			out = {"kind": "molotov", "radius": 1}
	if out.is_empty():
		out = {"kind": "weapon"}
	var mats: Array = Content.as_array(o.get("material", []))
	if Content.as_array(o.get("flags", [])).has("SHATTERS") or mats.has("glass") or mats.has("ceramic"):
		out["shatters"] = true
	_cache[id] = out
	return out


## Anything can be thrown, if it's light enough for this survivor.
static func can_throw(id: String, s = null) -> bool:
	if id == "" or not Content.items.has(id):
		return false
	if s != null and Content.item_weight_g(id) > max_weight_g(s):
		return false
	return true


static func max_weight_g(s) -> float:
	return 1500.0 * max(1.0, float(s.st))


## The survivor's wielded item, if it can be thrown ("" if not).
static func wielded_id(s) -> String:
	var w: Dictionary = s.wielded()
	if w.is_empty() or not can_throw(w.id, s):
		return ""
	return w.id


static func is_grenade(id: String) -> bool:
	return info(id).get("kind", "") in ["grenade", "molotov", "flash"]


## How far a survivor can throw it, in tiles (strength against weight).
static func max_range(s, id: String) -> float:
	var kg: float = Content.item_weight_g(id) / 1000.0
	return clamp(4.0 + s.st * 0.9 - kg * 3.0 + s.skill("throw") * 0.4, 3.0, 16.0)


## Throws one of the wielded item at tile `to`. Returns false if it can't.
static func throw_wielded(world, s, to: Vector2i) -> bool:
	var id := wielded_id(s)
	if id == "":
		return false
	return throw_item(world, s, id, to)


## Throws one `id` from the pack (with any liquid it holds) at tile `to`.
static func throw_item(world, s, id: String, to: Vector2i) -> bool:
	if id == "" or not s.has_item(id):
		return false
	var was_wielded: bool = not s.wielded().is_empty() and s.wielded().id == id
	var gone: Array = []
	var w_inst: Dictionary = s.wielded() if was_wielded else {}
	if was_wielded and s.wield >= 0 and s.wield < s.inventory.size() and s.inventory[s.wield] == w_inst and (w_inst.has("loaded") or int(w_inst.get("n", 1)) == 1):
		# the very thing in hand (a gun keeps its magazine, mods
		# and ammo; another gun of the same kind stays in the pack)
		s._remove_index(s.wield)
		gone.append(w_inst)
	else:
		gone = s.pack_remove(id, 1)
	if gone.is_empty():
		return false
	var thrown: Dictionary = {}
	for it in gone:
		if it.id == id:
			thrown = it
			break
	var cargo: Array = gone.filter(func(it): return not is_same(it, thrown))
	if was_wielded:
		var k := -1
		for i in s.inventory.size():
			if s.inventory[i].id == id:
				k = i
				break
		s.wield = k
		if k < 0 and not s.controlled:
			s._auto_wield()
	var inf := info(id)
	var from: Vector2 = s.position
	var dist: float = from.distance_to(world.map.center(to)) / world.map.T
	var rng: float = max_range(s, id)
	var aim: Vector2 = world.map.center(to)
	if dist > rng:
		aim = from + (aim - from).normalized() * rng * world.map.T
	# scatter: less with skill and dexterity, more the further it goes
	var spread: float = clamp(0.35 - 0.03 * s.skill("throw") - 0.02 * (s.dx - 8), 0.08, 0.5) * min(dist, rng)
	aim += Vector2(randf_range(-1, 1), randf_range(-1, 1)) * spread * world.map.T * 0.6
	var land: Vector2i = world.map.cell_at(aim)
	# walls stop it short
	var path: Array = _line(world.map.cell_at(from), land)
	var last: Vector2i = world.map.cell_at(from)
	for c in path:
		if not world.map.in_bounds(c) or (world.map.move_cost(c) <= 0 and not world.map.transparent(c)):
			break
		last = c
	land = last
	world.throws.append({"id": id, "inf": inf, "from": from, "to": world.map.center(land), "cell": land,
		"t": 0.0, "dur": clamp(dist * 0.06, 0.25, 0.9), "by": s, "fuse": -1.0, "cargo": cargo, "inst": thrown})
	s.attack_cd = 0.9
	s.face_toward(world.map.center(land))
	s.practice("throw", 3.0)
	world.noise(from, 3, world.noise_vol("throw"))
	Game.note("combat", Lang.t("%s throws %s.") % [s.sname, Content.item_name(id)], Color(0.85, 0.85, 0.75), land)
	return true


static func _line(a: Vector2i, b: Vector2i) -> Array:
	var out: Array = []
	var n: int = max(abs(b.x - a.x), abs(b.y - a.y))
	for i in range(1, n + 1):
		out.append(Vector2i(roundi(lerp(float(a.x), float(b.x), float(i) / n)), roundi(lerp(float(a.y), float(b.y), float(i) / n))))
	return out


## Moves thrown things and sets off grenades (called every world tick).
static func tick(world, dt: float) -> void:
	for th in world.throws.duplicate():
		if th.fuse < 0.0:
			th.t += dt
			if th.t < th.dur:
				continue
			_land(world, th)
		else:
			th.fuse -= dt
			if th.fuse <= 0.0:
				world.throws.erase(th)
				_go_off(world, th)


static func _land(world, th: Dictionary) -> void:
	var map = world.map
	var c: Vector2i = th.cell
	if map.has_levels() and map.no_floor(c):
		# thrown off a roof or down a stairwell: it drops to the floor below
		c = map.landing(c)
		th.cell = c
		th.to = map.center(c)
	match str(th.inf.get("kind", "")):
		"grenade", "flash":
			th.fuse = FUSE_S
			world.effects.float_text(th.to, Lang.t("Tick"), Color(1, 0.8, 0.4))
			Sound.play("misc", "bomb_ticking", th.to, 70.0, 200)
		"molotov":
			world.throws.erase(th)
			Sound.play("bullet_hit", "hit_glass", th.to, 75.0, 100)
			Sound.play("smash", "glass", th.to, 75.0, 100)
			Sfx.ignite(th.to)
			for dy in range(-1, 2):
				for dx in range(-1, 2):
					var p: Vector2i = c + Vector2i(dx, dy)
					if map.in_bounds(p) and map.move_cost(p) > 0:
						world.fields.add(p, Fire.ID, 2, 30.0)
			for a in world.all_actors():
				if a.alive and a.cell().distance_to(c) <= 1.5:
					a.take_damage(randf_range(4.0, 9.0), th.by)
			world.lighting.mark_dirty()
		_:
			world.throws.erase(th)
			var hit = null
			for a in world.all_actors():
				if a.alive and a != th.by and a.cell() == c:
					hit = a
					break
			if hit != null:
				var o := Content.item(th.id)
				var dmg: float = Content.num(o.get("bashing", 0)) + Content.num(o.get("cutting", 0)) + Content.item_weight_g(th.id) / 250.0
				dmg *= 0.8 + 0.08 * th.by.skill("throw") + 0.03 * (th.by.st - 8)
				hit.take_damage(max(1.0, dmg), th.by)
				if hit.faction == "survivor" and hit.alive:
					Needs.on_wounded(hit, dmg, "cut" if Content.num(o.get("cutting", 0)) > 0 else "bash")
				th.by.practice("throw", 4.0)
			var at: Vector2i = c if map.move_cost(c) > 0 else map.nearest_passable(c)
			if hit == null and (map.ter_id(c) in Sfx.WATER or map.ti(c).flags.has("SWIMMABLE")):
				Sfx.splash(th.to)
			elif hit == null and map.move_cost(c) == 0:
				Sound.play("bullet_hit", "hit_wall", th.to, 50.0, 100)
			if th.inf.get("shatters", false):
				# (CBN ballistics: a glass thing breaking is "bullet_hit hit_glass";
				# CC-Sounds has it as smash glass)
				Sound.play("bullet_hit", "hit_glass", th.to, 75.0, 100)
				Sound.play("smash", "glass", th.to, 75.0, 100)
				world.effects.float_text(th.to, Lang.t("Crash!"), Color(0.8, 0.9, 1.0))
				if Content.items.has("glass_shard"):
					map.add_item(at, {"id": "glass_shard", "n": 1})
				# what was in it is spilled
			else:
				# the thing itself lands, as it was (a gun keeps its magazine,
				# ammo and mods: without its "loaded" field it is not a gun)
				var inst: Dictionary = th.get("inst", {})
				if inst.is_empty():
					inst = load("res://scripts/core/itemgroups.gd").make(th.id, 1)
				inst.n = 1
				map.add_item(at, inst)
				for it in th.get("cargo", []):
					map.add_item(at, it)


static func _go_off(world, th: Dictionary) -> void:
	var map = world.map
	var c: Vector2i = th.cell
	var inf: Dictionary = th.inf
	if inf.kind == "flash":
		for a in world.all_actors():
			if a.alive and a.cell().distance_to(c) <= float(inf.radius) and map.los(c, a.cell()):
				a.stun_t = max(a.stun_t, 4.0)
		world.noise(map.center(c), 40, world.noise_vol("explosion_default"))
		world.effects.float_text(map.center(c), Lang.t("FLASH!"), Color(1, 1, 0.8))
		var deaf := false
		if Game.controlled != null and is_instance_valid(Game.controlled) and Game.controlled.alive:
			deaf = Game.controlled.cell().distance_to(c) <= float(inf.radius) and map.los(c, Game.controlled.cell())
		Sfx.flashbang(map.center(c), deaf)
		return
	Devices.explode(world, c, float(inf.get("power", 40)), int(inf.get("radius", 2)))
	world.noise(map.center(c), 1, world.noise_vol("explosion_default"))
	# fragments: a chance to hit everyone in sight within range
	var fr: int = int(inf.get("frag_range", 0))
	if fr > 0 and float(inf.get("frag", 0)) > 0.0:
		for a in world.all_actors():
			if not a.alive:
				continue
			var d: float = a.cell().distance_to(c)
			if d > fr or not map.los(c, a.cell()):
				continue
			# close to the blast: several fragments; further out, maybe one
			var hits: int = 2 if d <= float(inf.radius) + 0.5 else (1 if randf() < 0.6 * (1.0 - d / (fr + 1.0)) else 0)
			for k in hits:
				if not a.alive:
					break
				var dmg: float = float(inf.frag) * 0.35 * randf_range(0.6, 1.2)
				a.take_damage(dmg, th.by)
				if a.faction == "survivor" and a.alive:
					Needs.on_wounded(a, dmg, "cut")


## AI (only for survivors allowed to): is it worth throwing a grenade at
## `target` now? Several enemies close together, far enough away, and no
## friends near the blast. Returns the grenade id to wield and throw.
static func ai_wants(world, s, target) -> String:
	if not s.get("auto_grenade"):
		return ""
	var gid := ""
	for it in s.inventory:
		if is_grenade(it.id):
			gid = it.id
			break
	if gid == "":
		return ""
	var tc: Vector2i = target.cell()
	var d: float = s.cell().distance_to(tc)
	var inf := info(gid)
	var r: float = float(inf.get("radius", 2)) + 1.5
	if d < r + 1.5 or d > max_range(s, gid):
		return ""
	var bunch := 0
	for m in world.enemies():
		if m.alive and m.cell().distance_to(tc) <= 2.5:
			bunch += 1
	if bunch < 3:
		return ""
	for o in world.survivors:
		if o.alive and o.cell().distance_to(tc) <= r:
			return ""
	if not world.map.los(s.cell(), tc):
		return ""
	return gid
