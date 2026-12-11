## Fields on map tiles (CBN field_type): acid, bile, blood, smoke, fire...
## Each tile holds at most one field of each type: {id: {"i": intensity 1-3, "t": seconds left, "age": s}}.
## CBN half-lives are in turns; one turn is one second of action here.
extends Node2D
const Prof = preload("res://scripts/core/prof.gd")

const Units = preload("res://scripts/core/units.gd")
const Fire = preload("res://scripts/game/fire.gd")
const T_ACID := "fd_acid"
const T_FIRE := "fd_fire"

var world
var map
var cells := {}        # idx -> {field_id: {i, t, age}}
var _acc := 0.0
var fires := 0          # tiles burning (counted each half second, and when one's lit)


func setup(w) -> void:
	world = w
	map = w.map
	z_index = 2


static func half_life_s(id: String) -> float:
	var ft: Dictionary = Content.field_types.get(id, {})
	var hl = ft.get("half_life", "")
	if typeof(hl) == TYPE_STRING and hl != "":
		return Units.time_s(hl)
	if typeof(hl) in [TYPE_INT, TYPE_FLOAT]:
		return float(hl)
	return 60.0


func has(c: Vector2i, id: String) -> bool:
	return cells.has(map.idx(c)) and cells[map.idx(c)].has(id)


func intensity(c: Vector2i, id: String) -> int:
	var f: Dictionary = cells.get(map.idx(c), {})
	return int(f[id].i) if f.has(id) else 0


## Adds (or strengthens) a field. `secs` < 0 = the CBN half-life x2.
func add(c: Vector2i, id: String, i: int = 1, secs: float = -1.0) -> void:
	if not map.in_bounds(c):
		return
	var k: int = map.idx(c)
	if not cells.has(k):
		cells[k] = {}
	var dur: float = secs if secs > 0.0 else half_life_s(id) * 2.0
	if cells[k].has(id):
		var e: Dictionary = cells[k][id]
		e.i = clampi(max(int(e.i), i), 1, 3)
		e.t = max(float(e.t), dur)
	else:
		cells[k][id] = {"i": clampi(i, 1, 3), "t": dur, "age": 0.0}
		if id == T_FIRE:
			fires += 1
	_sync_hazard(k)
	queue_redraw()


const HAZARDS := [T_ACID, T_FIRE, "fd_toxic_gas", "fd_nuke_gas", "fd_electricity", "fd_plasma"]
## Damage per second per intensity of the other harmful fields.
const GAS_DMG := {"fd_toxic_gas": 1.0, "fd_nuke_gas": 2.0, "fd_electricity": 4.0, "fd_plasma": 5.0,
	"fd_insecticidal_gas": 0.2, "fd_fungicidal_gas": 0.2}


## Does this tile hurt to stand on?
func hurts(c: Vector2i) -> bool:
	return map.is_hazard(c)


func _sync_hazard(k: int) -> void:
	var on := false
	for id in cells.get(k, {}):
		if id in HAZARDS:
			on = true
	map.set_hazard(map.cell_of_idx(k), on)


func remove(c: Vector2i, id: String) -> void:
	var k: int = map.idx(c)
	if cells.has(k):
		cells[k].erase(id)
		if cells[k].is_empty():
			cells.erase(k)
		_sync_hazard(k)
		queue_redraw()


func tick(dt: float) -> void:
	_acc += dt
	if _acc < 0.5:
		return
	var step := _acc
	_acc = 0.0
	var gone: Array = []
	var changed: Array = []
	var nf := 0
	for k in cells.keys():
		var fs: Dictionary = cells[k]
		for id in fs.keys():
			var e: Dictionary = fs[id]
			e.t -= step
			e.age += step
			if id == T_FIRE:
				nf += 1
				Fire.tick(world, map.cell_of_idx(k), e, step)
			if e.t <= 0.0:
				# fades one intensity level at a time
				if int(e.i) > 1:
					e.i = int(e.i) - 1
					e.t = half_life_s(id)
				else:
					fs.erase(id)
					if id in HAZARDS:
						changed.append(k)
		if fs.is_empty():
			gone.append(k)
	fires = nf
	for k in gone:
		cells.erase(k)
	for k in changed:
		_sync_hazard(k)
	_hurt(step)
	queue_redraw()


## Acid burns whoever stands in it; fire burns too.
func _hurt(step: float) -> void:
	for a in world.all_actors():
		if not a.alive:
			continue
		var f: Dictionary = cells.get(map.idx(a.cell()), {})
		if f.is_empty():
			continue
		if f.has(T_ACID):
			var immune: bool = a.get("flags") != null and (a.flags.has("ACIDPROOF") or a.flags.has("ACID_BLOOD"))
			if not immune:
				a.take_damage(1.5 * int(f[T_ACID].i) * step, null)
		# any fire burns whoever walks into it, a fire in a fireplace too
		if f.has(T_FIRE):
			var fireproof: bool = a.get("flags") != null and a.flags.has("FIREPROOF")
			if not fireproof:
				a.take_damage(3.0 * int(f[T_FIRE].i) * step, null)
				if a.faction == "survivor" and randf() < 0.3 * step:
					Game.alert("fire", tr("%s is burning!") % a.sname, Color(1, 0.5, 0.2), a.cell())
		# gases and energy fields from CBN ammo
		for gid in GAS_DMG:
			if f.has(gid):
				var breathes: bool = gid in ["fd_electricity", "fd_plasma"] or (a.get("flags") == null or not a.flags.has("NO_BREATHE")) and not _gas_proof(a)
				if breathes:
					a.take_damage(float(GAS_DMG[gid]) * int(f[gid].i) * step, null)
		if f.has("fd_tear_gas") and a.faction == "survivor" and not _gas_proof(a):
			a.stun_t = max(a.stun_t, 0.5)
		if f.has("fd_bile") and a.faction == "survivor" and not a.effects.has("boomered"):
			load("res://scripts/game/needs.gd").add_effect(a, "boomered", 1, 0.0)
			a.effects["boomered"].t = 20.0 * Game.clock_scale


## Wearing a gas mask (CBN GAS_PROOF): poison and tear gas don't get in.
static func _gas_proof(a) -> bool:
	var worn = a.get("worn")
	if worn == null:
		return false
	for it in worn:
		if Content.as_array(Content.item(str(it.id)).get("flags", [])).has("GAS_PROOF"):
			return true
	return false


func _draw() -> void:
	var _p0 := Prof.t()
	_prof_draw()
	Prof.add("draw: fields", _p0)


func _prof_draw() -> void:
	var ts = Content.tileset
	var T: float = map.T
	for k in cells:
		var c: Vector2i = map.cell_of_idx(k)
		var p := Vector2(c) * T
		for id in cells[k]:
			var e: Dictionary = cells[k][id]
			var a: float = 0.55 + 0.15 * int(e.i)
			if ts.ascii:
				ts.draw_ascii(self, id, p, false, Color(1, 1, 1, a))
			elif not ts.draw(self, id, p, -1, k, Color(1, 1, 1, a)):
				var col: Color = {"fd_acid": Color(0.4, 1.0, 0.3), "fd_fire": Color(1.0, 0.5, 0.1), "fd_smoke": Color(0.6, 0.6, 0.6),
					"fd_bile": Color(0.9, 0.5, 0.8), "fd_blood": Color(0.6, 0.05, 0.05)}.get(id, Color(0.8, 0.8, 0.8))
				draw_rect(Rect2(p, Vector2(T, T)), Color(col, 0.18 + 0.1 * int(e.i)))
