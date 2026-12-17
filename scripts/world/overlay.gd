## Map overlays. "ground" layer: blueprints, orders, zones, defensive
## positions. "top" layer: placement preview, aim cone, cursor.
extends Node2D
const Prof = preload("res://scripts/core/prof.gd")

const Farming = preload("res://scripts/game/farming.gd")

const Construction = preload("res://scripts/game/construction.gd")

var world = null
var layer := "ground"


func _process(_dt: float) -> void:
	queue_redraw()


func _draw() -> void:
	var _p0 := Prof.t()
	_prof_draw()
	Prof.add("draw: overlays", _p0)


func _prof_draw() -> void:
	if world == null or world.map == null:
		return
	if layer == "ground":
		_draw_ground()
	else:
		_draw_top()


func _cell_rect(c: Vector2i) -> Rect2:
	var T: float = world.map.T
	return Rect2(Vector2(c) * T, Vector2(T, T))


func _draw_ground() -> void:
	var map = world.map
	var T: float = map.T
	var ts = Content.tileset
	if world.mode == "expedition" and world.view_z == 0:
		# the strip where the party can leave (ground floor)
		var b: float = (world.EXIT_BAND + 1) * T
		var col := Color(0.55, 0.8, 1.0, 0.07)
		var W: float = map.lw * T
		var H: float = map.lh * T
		draw_rect(Rect2(0, 0, W, b), col)
		draw_rect(Rect2(0, H - b, W, b), col)
		draw_rect(Rect2(0, b, b, H - 2 * b), col)
		draw_rect(Rect2(W - b, b, b, H - 2 * b), col)
	for i in (map.restricted if world.show_orders else {}):   # (with the orders)
		draw_rect(_cell_rect(map.cell_of_idx(i)), Color(0.9, 0.15, 0.15, 0.18))
	for i in world.traps:
		var tc: Vector2i = map.cell_of_idx(i)
		var tid: String = world.traps[i].id
		if ts.ascii:
			ts.draw_ascii(self, tid, Vector2(tc) * T)
		elif not ts.draw(self, tid, Vector2(tc) * T):
			draw_rect(_cell_rect(tc).grow(-3), Color(1, 0.75, 0.3, 0.8), false, 1.0)
			draw_line(_cell_rect(tc).position + Vector2(3, 3), _cell_rect(tc).end - Vector2(3, 3), Color(1, 0.75, 0.3, 0.8), 1.0)
	var font := ThemeDB.fallback_font
	if world.sel_drag and world.sel_rect().size.length() * world.camera.zoom.x > 8.0:
		draw_rect(world.sel_rect(), Color(0.5, 0.8, 1.0, 0.12))
		draw_rect(world.sel_rect(), Color(0.5, 0.8, 1.0, 0.8), false, 1.0 / world.camera.zoom.x)
	# every kind of zone: sorting, traps, farming, parking
	var all_zones: Array = (world.zones + world.trap_zones + world.farm_zones + world.parking_zones) if world.show_zones else []
	for z in all_zones:
		var col: Color = z.color
		var first := Vector2i(999999, 999999)
		for i in z.cells:
			var c: Vector2i = map.cell_of_idx(i)
			draw_rect(_cell_rect(c), Color(col, 0.13))
			for d in [[Vector2i(0, -1), 0], [Vector2i(0, 1), 1], [Vector2i(-1, 0), 2], [Vector2i(1, 0), 3]]:
				if not z.cells.has(map.idx(c + d[0])) or not map.in_bounds(c + d[0]):
					var r := _cell_rect(c)
					match d[1]:
						0: draw_line(r.position, Vector2(r.end.x, r.position.y), Color(col, 0.7), 1.0)
						1: draw_line(Vector2(r.position.x, r.end.y), r.end, Color(col, 0.7), 1.0)
						2: draw_line(r.position, Vector2(r.position.x, r.end.y), Color(col, 0.7), 1.0)
						3: draw_line(Vector2(r.end.x, r.position.y), r.end, Color(col, 0.7), 1.0)
			if c.y < first.y or (c.y == first.y and c.x < first.x):
				first = c
		if not z.cells.is_empty():
			var label: String = z.name
			# constant on-screen size whatever the zoom
			var zf: float = world.camera.zoom.x if world.camera != null else 1.0
			draw_set_transform(Vector2(first) * T + Vector2(2, 2), 0.0, Vector2.ONE / zf)
			draw_string_outline(font, Vector2(0, 12), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, 4, Color(0, 0, 0, 0.85))
			draw_string(font, Vector2(0, 12), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, col)
			draw_set_transform(Vector2.ZERO)
	for bp in world.blueprints:
		var r := _cell_rect(bp.cell)
		var res: String = bp.final_result()
		if not ts.draw(self, res, r.position, -1, 0, Color(0.55, 0.8, 1.0, 0.45)):
			draw_rect(r, Color(0.4, 0.7, 1.0, 0.35))
		draw_rect(r, Color(0.5, 0.8, 1.0, 0.8), false, 1.0)
		var need: float = bp.total_time()
		var mat_ok: bool = bp.materials_complete()
		if bp.progress > 0.0:
			draw_rect(Rect2(r.position + Vector2(1, T - 3), Vector2((T - 2) * clamp(bp.progress / max(1.0, need), 0.0, 1.0), 2)), Color(0.4, 1, 0.5))
		elif not mat_ok:
			draw_rect(Rect2(r.position + Vector2(T - 4, 1), Vector2(3, 3)), Color(1, 0.75, 0.2))
	# vehicle parking: a blue-grey wash with a P
	for k in (world.parking if world.show_zones else {}):
		var pc: Vector2i = map.cell_of_idx(int(k))
		if map.has_levels() and map.level_of(pc) != world.view_z:
			continue
		var pr := _cell_rect(pc)
		draw_rect(pr, Color(0.45, 0.6, 0.85, 0.08))
		if (pc.x + pc.y) % 3 == 0:
			draw_string(ThemeDB.fallback_font, pr.position + Vector2(T * 0.3, T * 0.75), "P", HORIZONTAL_ALIGNMENT_LEFT, -1, int(T * 0.6), Color(0.6, 0.75, 1.0, 0.55))
	# farm plots: a green frame, the crop's initial in the corner
	for k in (world.plots if world.show_zones else {}):   # (hidden with the zones)
		var p: Dictionary = world.plots[k]
		var pr := _cell_rect(p.cell)
		draw_rect(pr.grow(-1), Color(0.45, 0.85, 0.35, 0.75), false, 1.0)
		var pn: String = Farming.plant_name(str(p.seed))
		draw_string(ThemeDB.fallback_font, pr.position + Vector2(2, T * 0.42), pn.substr(0, 1).to_upper(), HORIZONTAL_ALIGNMENT_LEFT, -1, int(T * 0.4), Color(0.6, 1.0, 0.5, 0.9))
	for k in (world.designations if world.show_orders else {}):
		var d: Dictionary = world.designations[k]
		var r := _cell_rect(d.cell)
		if d.kind == "trap":
			draw_rect(r.grow(-1), Color(1.0, 0.8, 0.3, 0.9), false, 1.0)
			draw_string(ThemeDB.fallback_font, r.position + Vector2(2, T - 2), "T", HORIZONTAL_ALIGNMENT_LEFT, -1, int(T * 0.7), Color(1, 0.8, 0.3))
		elif d.kind == "mine":
			draw_rect(r.grow(-1), Color(0.75, 0.75, 0.85, 0.9), false, 1.0)
			draw_line(r.position + Vector2(T * 0.25, T * 0.3), r.position + Vector2(T * 0.75, T * 0.3), Color(0.8, 0.8, 0.9), 1.5)
			draw_line(r.position + Vector2(T * 0.5, T * 0.3), r.position + Vector2(T * 0.5, T * 0.8), Color(0.8, 0.8, 0.9), 1.5)
		elif d.kind in ["harvest", "forage", "takedown"]:
			draw_rect(r.grow(-1), Color(0.6, 0.95, 0.5, 0.9), false, 1.0)
			draw_arc(r.get_center(), T * 0.22, 0.0, TAU, 12, Color(0.6, 0.95, 0.5), 1.5)
		elif d.kind in ["hacksaw", "boltcut", "oxytorch", "clear", "crack"]:
			draw_rect(r.grow(-1), Color(1.0, 0.7, 0.3, 0.9), false, 1.0)
			draw_line(r.position + Vector2(3, T * 0.5), r.end - Vector2(3, T * 0.5), Color(1.0, 0.7, 0.3), 1.5)
		elif d.kind == "chop":
			draw_rect(r.grow(-1), Color(0.4, 1.0, 0.4, 0.9), false, 1.0)
			draw_line(r.position + Vector2(T * 0.3, T * 0.75), r.position + Vector2(T * 0.7, T * 0.25), Color(0.4, 1.0, 0.4), 1.5)
		else:
			draw_rect(r.grow(-1), Color(1.0, 0.35, 0.3, 0.9), false, 1.0)
			draw_line(r.position + Vector2(3, 3), r.end - Vector2(3, 3), Color(1, 0.35, 0.3), 1.0)
			draw_line(Vector2(r.position.x + 3, r.end.y - 3), Vector2(r.end.x - 3, r.position.y + 3), Color(1, 0.35, 0.3), 1.0)
	# corpses to butcher: a red-brown frame and a little blade
	for k in (world.butcher_marks if world.show_orders else {}):
		var bc: Vector2i = map.cell_of_idx(int(k))
		if map.has_levels() and map.level_of(bc) != world.view_z:
			continue
		var br := _cell_rect(bc)
		var bcol := Color(0.95, 0.45, 0.35, 0.9)
		draw_rect(br.grow(-1), bcol, false, 1.0)
		draw_line(br.position + Vector2(T * 0.25, T * 0.75), br.position + Vector2(T * 0.75, T * 0.25), bcol, 2.0)
		draw_line(br.position + Vector2(T * 0.2, T * 0.62), br.position + Vector2(T * 0.38, T * 0.8), bcol, 1.5)
	for c in (world.defense_points if world.show_orders else []):   # (an order, shown with the orders)
		var p: Vector2 = map.center(c)
		var col := Color(1.0, 0.85, 0.3, 0.95)
		draw_circle(p, T * 0.42, Color(1.0, 0.85, 0.3, 0.12))
		draw_arc(p, T * 0.42, 0, TAU, 16, col, 1.0)
		draw_line(p + Vector2(-T * 0.15, T * 0.25), p + Vector2(-T * 0.15, -T * 0.3), col, 1.5)
		draw_colored_polygon(PackedVector2Array([p + Vector2(-T * 0.15, -T * 0.3), p + Vector2(T * 0.25, -T * 0.18), p + Vector2(-T * 0.15, -T * 0.06)]), col)


func _draw_top() -> void:
	var map = world.map
	var T: float = map.T
	var mouse := get_global_mouse_position()
	var mc: Vector2i = map.cell_at(mouse)
	var tool: Dictionary = world.tool
	# placement preview
	if tool.mode != "select" and Game.controlled == null and world.mouse_on_map():
		var cells: Array = world.tool_cells(mc)
		for c in cells:
			if not map.in_bounds(c):
				continue
			var ok: bool = world.tool_valid(c)
			var r := _cell_rect(c)
			if tool.mode == "build" and ok:
				var plan: Array = Construction.plan(map, c, tool.group)
				if not plan.is_empty():
					var s := {"ter": "", "furn": ""}
					for id in plan:
						s = Construction.post_state(Content.constructions[id], s)
					var res: String = s.furn if s.furn != "" else s.ter
					Content.tileset.draw(self, res, r.position, -1, 0, Color(0.6, 1.0, 0.6, 0.55))
			draw_rect(r, Color(0.3, 1.0, 0.4, 0.8) if ok else Color(1.0, 0.3, 0.3, 0.8), false, 1.0)
	elif Game.controlled == null and map.in_bounds(mc) and world.mouse_on_map() and world.cutscene == null:
		# the tile under the mouse: the tileset's cursor (or, over a pile
		# of things, its item highlight), else a faint frame
		var cid := "highlight_item" if map.items.has(map.idx(mc)) and ts_has("highlight_item") else "cursor"
		if not _ts_mark(cid, mc):
			draw_rect(_cell_rect(mc), Color(1, 1, 1, 0.25), false, 1.0)
	# aim cone for the controlled survivor
	var s = Game.controlled
	if s != null and is_instance_valid(s) and s.alive:
		var mc2: Vector2i = map.cell_at(mouse)
		if Vector2(mc2 - s.cell()).length() <= 1.6:
			if not _ts_mark("highlight", mc2):
				draw_rect(_cell_rect(mc2), Color(1, 1, 0.6, 0.35), false, 1.0)
		if s.is_ranged():
			var half := deg_to_rad(s.current_dispersion() / 60.0)
			var rng_px: float = s.engage_range() * T
			var a: float = s.aim_angle
			# two faint lines for the spread, fading in and out: starting clear
			# of the survivor, stopping short of the range (it's rougher out
			# there than the lines say)
			var alpha: float = 0.16 + 0.3 * s.aim_level
			var r0: float = T * 0.9
			var r1: float = maxf(r0 + T, rng_px * 0.85)
			var cols := PackedColorArray()
			for f in [0.0, 0.25, 0.7, 1.0]:
				cols.append(Color(1.0, 0.9, 0.5, alpha if f > 0.0 and f < 1.0 else 0.0))
			for side in [-1.0, 1.0]:
				var dir := Vector2.from_angle(a + side * half)
				var pts := PackedVector2Array()
				for f in [0.0, 0.25, 0.7, 1.0]:
					pts.append(s.position + dir * lerpf(r0, r1, f))
				draw_polyline_colors(pts, cols, 1.0, true)
		else:
			draw_arc(s.position, T * 1.4, s.aim_angle - 0.9, s.aim_angle + 0.9, 10, Color(1, 1, 1, 0.3), 1.0)
		# (no target marker at the mouse: the mouse pointer shows where they aim)


func ts_has(id: String) -> bool:
	return Content.tileset != null and not Content.tileset.ascii and Content.tileset.has_tile(id)


## The tileset's marker `id` on tile `c` (cursor, highlight, aim line); false if it has none.
func _ts_mark(id: String, c: Vector2i, mod: Color = Color.WHITE) -> bool:
	if not ts_has(id):
		return false
	return Content.tileset.draw(self, id, _cell_rect(c).position, -1, 0, mod)
