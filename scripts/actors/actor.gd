## Shared behaviour for survivors and monsters: free per-pixel movement,
## path following, HP, and procedural animation (bob while moving, fall
## over by rotating 90 degrees on death).
extends Node2D
const Prof = preload("res://scripts/core/prof.gd")

var world = null
var sprite_id := ""
var faction := ""
var hp := 100.0
var max_hp := 100.0
var last_overkill := 0.0
var speed := 100.0              # CBN speed (100 = normal)
var alive := true
var radius := 0.32              # in tiles
var facing_left := false
var moving := false
var bob_t := 0.0
var hurt_t := 0.0
var slow_t := 0.0               # grabbed / slowed
var stun_t := 0.0               # stunned / downed / caught: can't act
var death_angle := 0.0
var corpse_t := 0.0
var path: Array[Vector2i] = []
var path_i := 0
var path_goal := Vector2i(-9999, -9999)
var stuck_t := 0.0
var fog_hidden := false         # out of the party's sight (raids)
var heard_only := false         # shown only because someone hears it (out of sight): a footstep marks it


func T() -> float:
	return float(world.map.T)


func cell() -> Vector2i:
	return world.map.cell_at(position)


## Tiles per second right now, from CBN speed and the move cost of the tile.
func tiles_per_sec() -> float:
	var mc: float = world.map.move_cost(cell())
	if mc <= 0:
		mc = 12 if world.map.climbable(cell()) else 2   # climbing over takes a while
	if mc > 2.0 and get("traits") != null:
		mc = maxf(2.0, mc * load("res://scripts/game/traits.gd").obstacle_mult(self))   # Parkour, Bad Knees
	var v := speed / 100.0 * Game.move_scale * 2.0 / mc
	if slow_t > 0.0:
		v *= 0.45
	# pulling a cart: the heavier, the slower
	var dr = get("dragging")
	if dr != null and is_instance_valid(dr):
		var kg: float = dr.stats().mass
		v *= clamp(1.0 - kg / max(1.0, float(get("st") if get("st") != null else 8) * 40.0), 0.3, 1.0)
	# wading through deep snow out in the open
	var env = world.env
	if env != null and env.snow > 0.0:
		var wc: Dictionary = env.cfg()
		var from: float = float(wc.get("snow_slows_from_cm", 10.0))
		if env.snow > from and world.lighting != null and world.lighting.indoor.size() > world.map.idx(cell()) \
				and world.lighting.indoor[world.map.idx(cell())] == 0:
			v *= 1.0 - min(float(wc.get("snow_slow_max", 0.35)), (env.snow - from) / 100.0)
	return v


func set_path(target: Vector2i, grid: AStarGrid2D, partial: bool = false) -> bool:
	var _pt := Prof.td()
	var p: Array[Vector2i] = world.map.path(grid, cell(), target, partial)
	if Prof.on:
		Prof.add("path(%s%s)" % ["mon" if get("mid") != null else "surv", ",lv" if world.map.has_levels() and not world.map.same_level(cell(), target) else ""], _pt)
	path_goal = target
	if p.is_empty():
		path = []
		path_i = 0
		return cell() == target
	path = p
	path_i = 1 if p.size() > 1 else 0
	return true


func clear_path() -> void:
	path = []
	path_i = 0
	path_goal = Vector2i(-9999, -9999)


func at_path_end() -> bool:
	return path.is_empty() or path_i >= path.size()


## Moves toward a world point. Returns true when reached.
func step_to(target: Vector2, dt: float, speed_mult: float = 1.0) -> bool:
	var d := target - position
	var dist := d.length()
	var stepv := tiles_per_sec() * T() * dt * speed_mult
	if dist <= stepv or dist < 0.5:
		position = target
		moving = dist > 0.01
		return true
	var dir := d / dist
	position += dir * stepv
	moving = true
	if abs(dir.x) > 0.2:
		facing_left = dir.x < 0
	return false


var climb_t := 0.0
const SPOUT_CLIMB_S := 4.0


## Follows the current path. Returns true when the end is reached.
func follow_path(dt: float, speed_mult: float = 1.0) -> bool:
	if at_path_end():
		moving = false
		return true
	var c: Vector2i = path[path_i]
	# the next cell is on another floor: up or down the stairs
	if world.map.has_levels() and not world.map.same_level(c, cell()):
		# (climbing a downspout takes a few seconds)
		if world.map.spout_climb(cell(), c):
			moving = false
			climb_t += dt * speed_mult
			if climb_t < SPOUT_CLIMB_S:
				return false
			climb_t = 0.0
			Sound.play("climb", "", position, 60.0, 500)
		position = world.map.center(c)
		path_i += 1
		stuck_t = 0.0
		_on_floor_changed()
		return at_path_end()
	_on_enter_cell(c)
	if step_to(world.map.center(c), dt, speed_mult):
		path_i += 1
	return at_path_end()


func _on_floor_changed() -> void:
	pass


## Called before stepping into a cell (survivors open doors here).
func _on_enter_cell(_c: Vector2i) -> void:
	pass


## Knocked about (by a vehicle), in px/s: slides to a stop over
## half a second or so instead of jumping there, stopped by walls and the
## solid parts of vehicles.
var knock := Vector2.ZERO


func knock_back(vel: Vector2) -> void:
	if vel.length_squared() > knock.length_squared():
		knock = vel
	else:
		knock = (knock + vel) * 0.5
	knock = knock.limit_length(T() * KNOCK_MAX)


const KNOCK_MAX := 8.0      # tiles a second, at most (a quick slide, never a jump)
const KNOCK_SLOW := 4.0     # how fast it dies away (/s): it carries speed / 4


## One step of it; true while it lasts (they can't act meanwhile).
func knock_tick(dt: float) -> bool:
	if knock.length_squared() < pow(T() * 0.25, 2):
		knock = Vector2.ZERO
		return false
	var map = world.map
	var here_blocked: bool = map.veh_block.has(map.idx(cell()))
	var here_veh = map.veh_cells.get(map.idx(cell()))
	var moved := false
	for d in [knock * dt, Vector2(knock.x * dt, 0.0), Vector2(0.0, knock.y * dt)]:
		var np: Vector2 = position + d
		var c: Vector2i = map.cell_at(np)
		var cv = map.veh_cells.get(map.idx(c)) if map.in_bounds(c) else null
		# (not thrown into a vehicle: only out of the one they're in)
		if map.in_bounds(c) and map.passable_z(c) and (here_blocked or not map.veh_block.has(map.idx(c))) and (cv == null or cv == here_veh):
			position = np
			moved = true
			break
	if not moved:
		knock *= 0.3   # (into a wall: it stops them)
	knock *= exp(-dt * KNOCK_SLOW)
	moving = false
	return true


## Keeps actors of the same faction from stacking on top of each other.
func separate(others: Array, dt: float) -> void:
	var push := Vector2.ZERO
	var min_d := T() * radius * 2.0
	for o in others:
		if o == self or not o.alive:
			continue
		var d: Vector2 = position - o.position
		var l := d.length()
		if l < min_d and l > 0.001:
			push += d / l * (min_d - l)
		elif l <= 0.001:
			push += Vector2(randf() - 0.5, randf() - 0.5)
	if push != Vector2.ZERO:
		var np: Vector2 = position + push * clamp(dt * 6.0, 0.0, 0.5)
		if world.map.passable_z(world.map.cell_at(np)) or world.map.passable_s(world.map.cell_at(np)):
			position = np


func take_damage(amount: float, _source = null) -> void:
	if not alive:
		return
	hp -= amount
	hurt_t = 0.2
	if faction == "survivor":
		Sound.play("deal_damage", "hurt_m" if get("male") else "hurt_f", position, 90.0, 300)
	if Game.debug_combat:
		print("[dmg] %s -> %s: %.1f (hp %.0f)" % [_src_name(_source), _name(), amount, hp])
	world.effects.float_text(position + Vector2(0, -T() * 0.6), str(int(round(amount))), Color(1, 0.4, 0.3))
	if hp <= 0.0:
		last_overkill = -hp   # (how much more it took than it had: gibbed)
		hp = 0.0
		die()


func _name() -> String:
	return str(get("sname")) if get("sname") != null else str(get("mid"))


func _src_name(s) -> String:
	if s == null or not is_instance_valid(s):
		return "?"
	return s._name()


func die() -> void:
	alive = false
	moving = false
	corpse_t = float(Content.balance().get("corpse_seconds", 40))
	var tw := create_tween()
	tw.tween_property(self, "death_angle", PI / 2.0 * (-1.0 if facing_left else 1.0), 0.35).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)


func anim_tick(dt: float) -> void:
	if moving:
		bob_t += dt * 12.0
	elif busy_anim():
		bob_t += dt * 5.0   # (working: the same bob, slower)
	else:
		bob_t = lerp(bob_t, round(bob_t / PI) * PI, clamp(dt * 10.0, 0.0, 1.0))
	if hurt_t > 0.0:
		hurt_t -= dt
	if slow_t > 0.0:
		slow_t -= dt
	z_index = int(position.y / T()) + 10 if alive else int(position.y / T())
	# only actors on the floor in view are drawn (those below show as ghosts),
	# and on raids only those the party can see
	visible = not fog_hidden   # (floors: each floor's node shows or hides its actors)
	if not fog_hidden:
		# (out of sight: nothing to draw - hundreds on a big map).
		# only when how it looks changed - moving it is just its transform,
		# and a crowd redrawing every frame was most of the drawing time
		var k = _vis_key()
		if k == null or k != _vis_last:
			_vis_last = k
			queue_redraw()


var _vis_last = null


## Whether it's busy at something on the spot (a survivor at work): see anim_tick.
func busy_anim() -> bool:
	return false


## What its drawing depends on (null: redraw every frame).
func _vis_key():
	var bob_px := 0
	if alive:
		bob_px = roundi(abs(sin(bob_t)) * T() * 0.08)
	var fade := 20
	if not alive and not has_meta("corpse_item"):
		fade = int(clamp(corpse_t / 5.0, 0.0, 1.0) * 20.0)
	return [display_id(), facing_left, bob_px, hurt_t > 0.0, alive, snappedf(death_angle, 0.02), int(hp), fade, T()]


func display_id() -> String:
	return sprite_id


func _draw() -> void:
	var _p0 := Prof.t()
	_prof_draw()
	Prof.add("draw: actors", _p0)


func _prof_draw() -> void:
	if world == null:
		return
	var ts = Content.tileset
	var bob := 0.0
	if alive:
		bob = -abs(sin(bob_t)) * T() * 0.08
	var mod := Color.WHITE
	if hurt_t > 0.0:
		mod = Color(1, 0.5, 0.5)
	if not alive:
		mod = Color(0.75, 0.7, 0.7, 1.0 if has_meta("corpse_item") else clamp(corpse_t / 5.0, 0.0, 1.0))
	var center := Vector2(0, bob)
	var ang := display_angle()
	if ts.ascii:
		var sym_id := display_id() if alive else "%corpse"
		if alive:
			ts.draw_ascii(self, sym_id, -Vector2(T(), T()) * 0.5, true, mod)
		else:
			draw_string(ts.ascii_font, Vector2(-T() * 0.3, T() * 0.3), "%", HORIZONTAL_ALIGNMENT_LEFT, -1, int(T() * 0.95), Color(0.75, 0.25, 0.25, mod.a))
	elif not ts.draw_actor(self, display_id(), center, ang, facing_left, mod, body_size()):
		draw_set_transform(center, ang, Vector2.ONE)
		ts.draw_ascii(self, display_id(), -Vector2(T(), T()) * 0.5)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	_draw_overlays(center, mod)
	# what's the matter with them (CBN overlay_effect_<effect>: stunned, bleeding, asleep...), upright over the sprite
	if alive and not ts.ascii:
		for eid in effect_overlays():
			ts.draw_actor(self, eid, center, 0.0, false, mod)
	if heard_only and not ts.ascii and ts.has_tile("footstep"):
		ts.draw_actor(self, "footstep", Vector2(0, T() * 0.25), 0.0, false, Color(1, 1, 1, 0.9))
	_draw_extra()


## How big they're drawn (1 a tile; a Large mutant bigger).
func body_size() -> float:
	return 1.0


func _draw_overlays(_center: Vector2, _mod: Color) -> void:
	pass


## The tileset's effect overlays that show on them now.
func effect_overlays() -> Array:
	var out: Array = []
	if stun_t > 0.0:
		_effect_overlay(out, "stunned")
	return out


func _effect_overlay(out: Array, eid: String) -> void:
	var id := "overlay_effect_" + eid
	if Content.tileset.has_tile(id):
		out.append(id)


func display_angle() -> float:
	return death_angle


func _draw_extra() -> void:
	if alive and hp < max_hp:
		var w := T() * 0.8
		var y := -T() * 0.62
		draw_rect(Rect2(-w / 2, y, w, 2), Color(0.1, 0.1, 0.1, 0.8))
		draw_rect(Rect2(-w / 2, y, w * hp / max_hp, 2), Color(0.85, 0.2, 0.2) if faction != "survivor" else Color(0.3, 0.85, 0.35))
	if alive and faction == "hostile":
		draw_arc(Vector2(0, T() * 0.15), T() * 0.45, 0, TAU, 16, Color(1, 0.25, 0.2, 0.9), 1.5)
