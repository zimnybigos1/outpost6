## Short-lived visual effects: bullet tracers, muzzle flashes, melee swings,
## bash dust, explosions and floating text. Where the tileset has sprites
## for them (CBN's animation_bullet_normal, animation_hit, explosion), the
## bullet flies as its sprite, a hit shows its sprite and a blast is drawn
## tile by tile from it.
extends Node2D
const Prof = preload("res://scripts/core/prof.gd")

var fx: Array = []   # {kind, t, life, ...}


func _add(e: Dictionary) -> void:
	e["t"] = 0.0
	fx.append(e)


## Where a point on some floor shows on screen: floors below the one in view
## are drawn shifted under it; floors above it (or too far below) aren't shown.
func _vp(p: Vector2):
	var w = get_parent()
	if w == null or w.get("map") == null or not w.map.has_levels():
		return p
	var m = w.map
	var z: int = m.level_of(Vector2i(floori(p.x / m.T), floori(p.y / m.T)))
	if z == m.NO_Z or z == w.view_z:
		return p
	if z > w.view_z or z < w.lowest_shown():
		return null
	return p + m.level_shift_px(z, w.view_z)


func tracer(a: Vector2, b: Vector2) -> void:
	var va = _vp(a)
	var vb = _vp(b)
	if va == null or vb == null:
		return
	_add({"kind": "tracer", "a": va, "b": vb, "life": 0.07})
	# the bullet itself, if the tileset draws one: quick, but there to see
	if Content.tileset != null and not Content.tileset.ascii and Content.tileset.has_tile("animation_bullet_normal"):
		var T: float = Game.world.map.T if Game.world != null else 32.0
		_add({"kind": "bullet", "a": va, "b": vb, "life": clampf(va.distance_to(vb) / (T * 90.0), 0.05, 0.22)})


func flash(p: Vector2, angle: float) -> void:
	var v = _vp(p)
	if v != null:
		_add({"kind": "flash", "p": v, "angle": angle, "life": 0.05})


## A melee swipe; `reach` in tiles (1.1 normal, 2 for REACH weapons, 3 for REACH3).
func swing(p: Vector2, angle: float, reach: float = 1.1) -> void:
	var v = _vp(p)
	if v != null:
		_add({"kind": "swing", "p": v, "angle": angle, "life": 0.15 + 0.03 * reach, "reach": reach})


func bash_hit(p: Vector2) -> void:
	var v = _vp(p)
	if v != null:
		_add({"kind": "dust", "p": v, "life": 0.25})
		if Content.tileset != null and not Content.tileset.ascii and Content.tileset.has_tile("animation_hit"):
			_add({"kind": "hit", "p": v, "life": 0.18})


## A blast `radius` tiles round `p`: the tileset's explosion sprite on every
## tile it reaches (its connected forms: middle, edges, corners), or a ball
## of fire.
func explosion(p: Vector2, radius: int) -> void:
	var v = _vp(p)
	if v != null:
		_add({"kind": "explosion", "p": v, "r": maxi(0, radius), "life": 0.45})


func float_text(p: Vector2, text: String, color: Color) -> void:
	var v = _vp(p)
	if v != null:
		_add({"kind": "text", "p": v, "text": text, "color": color, "life": 0.9})


func _process(dt: float) -> void:
	var _p0 := Prof.t()
	_prof_process(dt)
	Prof.add("effects (frame)", _p0)


func _prof_process(dt: float) -> void:
	var keep: Array = []
	for e in fx:
		e.t += dt
		if e.t < e.life:
			keep.append(e)
	fx = keep
	queue_redraw()


## Things in the air (a little arc) and grenades ticking on the ground.
func _draw_throws(T: float) -> void:
	var w = get_parent()
	if w == null or w.get("throws") == null:
		return
	for th in w.throws:
		var col := Color(0.9, 0.75, 0.4) if th.inf.get("kind", "") != "weapon" else Color(0.85, 0.85, 0.85)
		if th.fuse < 0.0:
			var k: float = clamp(th.t / th.dur, 0.0, 1.0)
			var p: Vector2 = th.from.lerp(th.to, k) + Vector2(0, -sin(k * PI) * T * 0.8)
			draw_circle(p, T * 0.14, col)
		else:
			var blink: bool = int(th.fuse * 6.0) % 2 == 0
			draw_circle(th.to, T * 0.16, col)
			if blink:
				draw_circle(th.to, T * 0.07, Color(1, 0.3, 0.2))


func _draw() -> void:
	var _p0 := Prof.t()
	_prof_draw()
	Prof.add("draw: effects", _p0)


func _prof_draw() -> void:
	var font := ThemeDB.fallback_font
	var T: float = Game.world.map.T if Game.world != null else 20.0
	_draw_throws(T)
	for e in fx:
		var k: float = 1.0 - e.t / e.life
		match e.kind:
			"bullet":
				var at: Vector2 = e.a.lerp(e.b, 1.0 - k)
				Content.tileset.draw_actor(self, "animation_bullet_normal", at, (e.b - e.a).angle(), false)
			"hit":
				Content.tileset.draw_actor(self, "animation_hit", e.p, 0.0, false, Color(1, 1, 1, k))
			"explosion":
				_draw_explosion(e, k, T)
			"tracer":
				draw_line(e.a, e.b, Color(1, 0.95, 0.6, 0.9 * k), 1.0)
			"flash":
				draw_circle(e.p, T * 0.18, Color(1, 0.85, 0.4, k))
			"swing":
				var reach: float = e.get("reach", 1.1)
				if reach <= 1.5:
					draw_arc(e.p, T * 0.8, e.angle - 0.8, e.angle + 0.8, 8, Color(1, 1, 1, 0.6 * k), 1.5)
				else:
					# a thrust out to the weapon's reach, with a narrow arc at its tip
					var tip: Vector2 = e.p + Vector2.from_angle(e.angle) * T * (reach - 0.2) * (0.4 + 0.6 * (1.0 - k))
					draw_line(e.p + Vector2.from_angle(e.angle) * T * 0.4, tip, Color(1, 1, 1, 0.55 * k), 1.5)
					draw_arc(e.p, T * (reach - 0.2), e.angle - 0.3, e.angle + 0.3, 6, Color(1, 1, 1, 0.6 * k), 1.5)
			"dust":
				for i in 4:
					var a: float = float(i) * 1.7 + e.t * 6.0
					draw_circle(e.p + Vector2.from_angle(a) * T * 0.4 * (1.0 - k), 1.5, Color(0.7, 0.65, 0.55, k))
			"text":
				var p: Vector2 = e.p + Vector2(0, -T * 0.6 * (1.0 - k))
				draw_string_outline(font, p - Vector2(12, 0), e.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, 3, Color(0, 0, 0, k))
				draw_string(font, p - Vector2(12, 0), e.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color(e.color, k))


func _draw_explosion(e: Dictionary, k: float, T: float) -> void:
	var ts = Content.tileset
	var r: int = e.r
	var c0 := Vector2i(floori(e.p.x / T), floori(e.p.y / T))
	if ts != null and not ts.ascii and ts.has_tile("explosion"):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var d := Vector2i(dx, dy)
				if Vector2(d).length() > r + 0.5:
					continue
				var mask := 0
				for nb in [[Vector2i(0, 1), 1], [Vector2i(1, 0), 2], [Vector2i(-1, 0), 4], [Vector2i(0, -1), 8]]:
					if Vector2(d + nb[0]).length() <= r + 0.5:
						mask |= nb[1]
				ts.draw(self, "explosion", Vector2(c0 + d) * T, mask, 0, Color(1, 1, 1, clampf(k * 1.6, 0.0, 1.0)))
		return
	var grow: float = 1.0 - k
	draw_circle(e.p, T * (0.5 + r) * (0.4 + 0.6 * grow), Color(1.0, 0.55, 0.15, 0.55 * k))
	draw_circle(e.p, T * (0.3 + r * 0.6) * (0.4 + 0.6 * grow), Color(1.0, 0.9, 0.5, 0.7 * k))
