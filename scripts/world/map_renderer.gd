## Draws the map with the active CBN tileset in 16x16 chunks. Terrain is
## drawn first, then (row by row) tall terrain such as trees, furniture and
## the top item on each tile.
extends Node2D

const CHUNK := 16
const Chunk = preload("res://scripts/world/map_chunk.gd")
const Tileset = preload("res://scripts/core/tileset.gd")
const Prof = preload("res://scripts/core/prof.gd")

var map = null
var chunks := {}
var view_z := 0
var dirty := {}
var _tall_cache := {}
var _anim := {}          # chunk -> {tile index: true}: tiles with animated sprites (water, fire...)
var _anim_frame := -1


func setup(m) -> void:
	map = m
	_tc.clear()
	_anim.clear()
	for c in get_children():
		c.queue_free()
	chunks.clear()
	for cy in range(0, (map.h + CHUNK - 1) / CHUNK):
		for cx in range(0, (map.w + CHUNK - 1) / CHUNK):
			var ch := Chunk.new()
			ch.renderer = self
			ch.origin = Vector2i(cx * CHUNK, cy * CHUNK)
			ch.position = Vector2(ch.origin * map.T)
			ch.level = map.level_of(ch.origin) if map.has_levels() else 0
			add_child(ch)
			chunks[Vector2i(cx, cy)] = ch
	map.cell_changed.connect(_on_cell_changed)
	set_view(view_z)


## Shows floor z. Where it's open air, the floors below show through, a
## little darker and bluer with each floor down (as in Cataclysm). Floors
## above, and floors too far down, are hidden.
func set_view(z: int) -> void:
	view_z = z
	var lo: int = z
	if map.has_levels():
		lo = max(z - 3, 0 if z >= 0 else map.zmin)
		lo = max(lo, map.zmin)
	for k in chunks:
		var ch = chunks[k]
		var base := Vector2(ch.origin * map.T)
		if not map.has_levels() or ch.level == z:
			ch.visible = true
			ch.position = base
			ch.modulate = Color.WHITE
			ch.z_index = 0
		elif ch.level != map.NO_Z and ch.level < z and ch.level >= lo:
			var d: int = z - ch.level
			ch.visible = true
			ch.position = base + map.level_shift_px(ch.level, z)
			ch.modulate = Color.WHITE.lerp(Color(0.32, 0.36, 0.5), clamp(0.4 * d, 0.0, 0.85))
			ch.z_index = -650 * d
		else:
			ch.visible = false


## Everything drawn again (the tileset's look changed: a new season).
func redraw_all() -> void:
	_tc.clear()
	_tall_cache.clear()
	_anim.clear()
	for k in chunks:
		chunks[k].queue_redraw()


func _on_cell_changed(c: Vector2i) -> void:
	# neighbours too: wall connections and tall sprites cross chunk edges
	for d in [Vector2i.ZERO, Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		var n: Vector2i = c + d
		var k: Vector2i = n / CHUNK
		if chunks.has(k):
			dirty[k] = true
			# (their kept draws: a wall's look depends on the walls round it)
			var cache = _tc.get(k)
			if cache != null and map.in_bounds(n):
				cache.erase(map.idx(n))
				cache.erase(-1)


func _process(_dt: float) -> void:
	_animate()
	if dirty.is_empty():
		return
	for k in dirty:
		chunks[k].queue_redraw()
	dirty.clear()


## Animated tiles: when the frame changes, the ones on screen are drawn again
## (only those: the rest of their chunk's draws are kept).
func _animate() -> void:
	if _anim.is_empty():
		return
	var f: int = Tileset.anim_frame()
	if f == _anim_frame:
		return
	_anim_frame = f
	var vp := get_viewport()
	var view: Rect2 = vp.get_canvas_transform().affine_inverse() * vp.get_visible_rect()
	var span: Vector2 = Vector2(CHUNK, CHUNK) * map.T
	for k in _anim:
		var ch = chunks.get(k)
		if ch == null or not ch.is_visible_in_tree():
			continue
		if not view.intersects(Rect2(ch.global_position, span)):
			continue
		var cache = _tc.get(k)
		if cache != null:
			for i in _anim[k]:
				cache.erase(i)
			cache.erase(-1)
		ch.queue_redraw()


func _is_tall(id: String) -> bool:
	if _tall_cache.has(id):
		return _tall_cache[id]
	var ts = Content.tileset
	var rid: String = ts.resolve(id)
	var tall := false
	if rid != "":
		var def: Dictionary = ts.tiles[rid]
		for layer in [def.fg]:
			for v in layer:
				var sp = ts._sprite(v.s[0])
				if sp != null and (sp[1].size.y > ts.tile_h or sp[2].y < 0):
					tall = true
	_tall_cache[id] = tall
	return tall


## ASCII mode: one glyph per tile, the top layer only (item, furniture, terrain), like CBN.
func _draw_chunk_ascii(ci: CanvasItem, o: Vector2i, x1: int, y1: int, ts, T: float) -> void:
	var levels: bool = map.has_levels()
	if not levels:
		ci.draw_rect(Rect2(Vector2.ZERO, Vector2((x1 - o.x) * T, (y1 - o.y) * T)), Color(0.02, 0.02, 0.02))
	for y in range(o.y, y1):
		for x in range(o.x, x1):
			var c := Vector2i(x, y)
			var p := Vector2((x - o.x) * T, (y - o.y) * T)
			if levels:
				if map.ter[map.idx(c)] == map.void_t or (map.ti(c).flags.has("NO_FLOOR") and map.items_at(c).is_empty()):
					continue
				ci.draw_rect(Rect2(p, Vector2(T, T)), Color(0.02, 0.02, 0.02))
			var its: Array = [] if hides_items(c) else map.items_at(c)
			var id: String
			if not its.is_empty():
				id = its[its.size() - 1].id
			elif map.has_furn(c):
				id = map.furn_id(c)
			else:
				id = map.ter_id(c)
			var dim := Color(0.8, 0.8, 0.8) if its.is_empty() and not map.has_furn(c) else Color.WHITE
			var sym := ""
			if its.is_empty() and str(Content.symbol_color(id)[0]).begins_with("LINE_"):
				sym = _line_glyph(c)
			ts.draw_ascii(ci, id, p, false, dim, sym)
			if map.bash_hp.has(map.idx(c)):
				ci.draw_rect(Rect2(p, Vector2(T, T)), Color(0.6, 0.1, 0.1, 0.25))


## A closed container's things aren't drawn (a safe, a crate, a wardrobe:
## CBN's CONTAINER furniture); a display case's are.
func hides_items(c: Vector2i) -> bool:
	return map.has_furn(c) and bool(map.fi(c).get("hides_items", false))


## CBN auto-connects LINE_ symbols: pick the box character from which
## neighbours are walls too (N, E, S, W).
func _line_glyph(c: Vector2i) -> String:
	var key := "LINE_"
	for d in [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]:
		var n: Vector2i = c + d
		var con := false
		if map.in_bounds(n):
			var f = map.ti(n).flags
			con = f.has("WALL") or f.has("CONNECT_TO_WALL") or str(Content.symbol_color(map.ter_id(n))[0]).begins_with("LINE_")
		key += "X" if con else "O"
	match key:
		"LINE_OOOO":
			return "o"
		"LINE_XOOO", "LINE_OOXO":
			return "│"
		"LINE_OXOO", "LINE_OOOX":
			return "─"
	return Tileset.LINES.get(key, "#")


## The wall a window at c is set in: the one on both sides of it if there
## is one (east and west, or north and south), or any wall beside it.
func _wall_beside(c: Vector2i, ts) -> String:
	var found := []
	for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		var n: Vector2i = c + d
		var id := ""
		if map.in_bounds(n):
			id = map.ter_id(n)
			if not map.ti(n).flags.has("WALL") or ts.is_on_wall(id):
				id = ""
		found.append(id)
	if found[0] != "" and found[0] == found[1]:
		return found[0]
	if found[2] != "" and found[2] == found[3]:
		return found[2]
	for id in found:
		if id != "":
			return id
	return ""


func _mask(c: Vector2i, group: String, same_id: String, is_furn: bool) -> int:
	var m := 0
	var dirs := [[Vector2i(0, 1), 1], [Vector2i(1, 0), 2], [Vector2i(-1, 0), 4], [Vector2i(0, -1), 8]]
	for d in dirs:
		var n: Vector2i = c + d[0]
		if not map.in_bounds(n):
			continue
		if is_furn:
			if map.has_furn(n) and map.furn_id(n) == same_id:
				m |= d[1]
		else:
			var ni: Dictionary = map.ti(n)
			if (group != "" and ni.group == group) or map.ter_id(n) == same_id:
				m |= d[1]
	return m


func draw_chunk(ci: CanvasItem, o: Vector2i) -> void:
	var ts = Content.tileset
	var T: float = map.T
	var x1: int = min(o.x + CHUNK, map.w)
	var y1: int = min(o.y + CHUNK, map.h)
	if ts.ascii:
		_draw_chunk_ascii(ci, o, x1, y1, ts, T)
		return
	var _pt := Prof.t()
	# the draws are collected, then made layer by layer grouped by
	# sprite sheet: one draw call per sheet and layer instead of one per
	# sprite. Order only matters where sprites overlap: sprites that fit in
	# their tile can't, so only the tall ones (trees, tall furniture) go in
	# row order, on top. Each tile's draws are kept between redraws (a door
	# opening redrew the whole 16x16 block from the tile data: ~10 ms).
	var ck: Vector2i = o / CHUNK
	var cache: Dictionary = _tc.get(ck, {})
	if cache.is_empty():
		_tc[ck] = cache
	var rebuilt := 0
	var ter: PackedInt32Array = map.ter
	var furn: PackedInt32Array = map.furn
	var items: Dictionary = map.items
	var bash: Dictionary = map.bash_hp
	var W: int = map.w
	for y in range(o.y, y1):
		var row: int = y * W
		for x in range(o.x, x1):
			var i: int = row + x
			# what the tile's look depends on, as cheaply as can be checked
			var its = items.get(i)
			var key: int = ter[i] * 131072 + furn[i] * 2 + (1 if bash.has(i) else 0)
			var ik: String = "" if its == null or its.is_empty() else "%s#%d" % [its[its.size() - 1].id, its.size()]
			var e = cache.get(i)
			if e == null or e[0] != key or e[2] != ik:
				var c := Vector2i(x, y)
				e = [key, _tile_entry(c, Vector2((x - o.x) * T, (y - o.y) * T), ts, T, its if its != null else []), ik]
				cache[i] = e
				rebuilt += 1
				if ts.is_animated(map.ter_id(c)) or (map.has_furn(c) and ts.is_animated(map.furn_id(c))):
					if not _anim.has(ck):
						_anim[ck] = {}
					_anim[ck][i] = true
	# the chunk's draws, grouped (kept while none of its tiles changed)
	var layers = cache.get(-1) if rebuilt == 0 else null
	if layers == null:
		layers = [[], [], [], [], [], [], [], [], []]   # ground bg, fg, furniture bg, fg, items bg, fg, tall, misses, marks
		for y in range(o.y, y1):
			for x in range(o.x, x1):
				var ent: Array = cache[y * W + x][1]
				for li in 9:
					var part = ent[li]
					if part != null:
						layers[li].append_array(part)
		for li in 6:
			layers[li] = _grouped(layers[li])
		cache[-1] = layers
	var calls := 0
	calls += _flush(ci, ts, layers[0])
	calls += _flush(ci, ts, layers[1])
	for m in layers[7]:
		if m.size() < 3:
			ci.draw_rect(Rect2(m[1], Vector2(T, T)), Color(0.08, 0.08, 0.08))
			ts.draw_ascii(ci, m[0], m[1])
	for li in [2, 3, 4, 5]:
		calls += _flush(ci, ts, layers[li])
	for m in layers[7]:
		if m.size() >= 3:
			ts.draw_ascii(ci, m[0], m[1])
	for op in layers[6]:
		ts.draw_op(ci, op)
	for m in layers[8]:
		var p: Vector2 = m[1]
		if m[0] == 0:
			ci.draw_rect(Rect2(p + Vector2(T - 3, 0), Vector2(3, 3)), Color(1, 1, 1, 0.7))
		else:
			ci.draw_line(p + Vector2(T * 0.2, T * 0.2), p + Vector2(T * 0.55, T * 0.6), Color(0, 0, 0, 0.7), 1.0)
			ci.draw_line(p + Vector2(T * 0.55, T * 0.6), p + Vector2(T * 0.8, T * 0.35), Color(0, 0, 0, 0.7), 1.0)
	Prof.add("draw: map chunks", _pt)
	Prof.count("draw: map batches", calls + layers[6].size())
	Prof.count("draw: map tiles rebuilt", rebuilt)


## Kept draws per chunk: chunk -> {tile index: [what it depends on, its draws]}
var _tc := {}


## One tile's draws, by layer (null where it has none).
func _tile_entry(c: Vector2i, p: Vector2, ts, _T: float, its: Array) -> Array:
	if not its.is_empty() and hides_items(c):
		its = []
	var ent: Array = [null, null, null, null, null, null, null, null, null]
	var levels: bool = map.has_levels()
	var i: int = map.idx(c)
	var seed := c.x * 7919 + c.y * 104729
	var tid: String = map.ter_id(c)
	var sb: Array = []
	var sf: Array = []
	# ground (open air shows the floor below; the void shows nothing)
	if not (levels and (map.ter[i] == map.void_t or map.ti(c).flags.has("NO_FLOOR"))):
		var gid: String = "t_grass" if _is_tall(tid) else tid
		var mask := _mask(c, map.ti(c).group, gid, false) if ts.is_multitile(gid) else -1
		var wall_id: String = _wall_beside(c, ts) if ts.is_on_wall(gid) else ""
		if wall_id != "":
			# a window: the wall it's set in, joined the way the window is, then the window alone
			ts.ops(wall_id, p, mask if ts.is_multitile(wall_id) else -1, seed, sb, sb)
			var wb: Array = []
			if not ts.ops(gid, p, mask, seed, wb, sf):
				ent[7] = [[gid, p]]
		elif not ts.ops(gid, p, mask, seed, sb, sf):
			ent[7] = [[gid, p]]
		if not sb.is_empty():
			ent[0] = sb.duplicate()
		if not sf.is_empty():
			ent[1] = sf.duplicate()
	var tall: Array = []
	if _is_tall(tid):
		sb.clear()
		sf.clear()
		ts.ops(tid, p, -1, seed, sb, sf)
		tall.append_array(sb)
		tall.append_array(sf)
	if map.has_furn(c):
		var fid: String = map.furn_id(c)
		var fmask := _mask(c, "", fid, true) if ts.is_multitile(fid) else -1
		sb.clear()
		sf.clear()
		if not ts.ops(fid, p, fmask, seed, sb, sf):
			ent[7] = (ent[7] if ent[7] != null else []) + [[fid, p, true]]
		ent[2] = _fitting(sb, tall)
		ent[3] = _fitting(sf, tall)
	if not its.is_empty():
		var iid: String = its[its.size() - 1].id
		sb.clear()
		sf.clear()
		if not ts.ops(iid, p, -1, seed, sb, sf):
			ent[7] = (ent[7] if ent[7] != null else []) + [[iid, p, true]]
		ent[4] = _fitting(sb, tall)
		ent[5] = _fitting(sf, tall)
		if its.size() > 1:
			ent[8] = [[0, p]]
	if map.bash_hp.has(i):
		ent[8] = (ent[8] if ent[8] != null else []) + [[1, p]]
	if not tall.is_empty():
		ent[6] = tall
	return ent


## The ops that fit in their tile (the rest go to `tall`); null if none.
func _fitting(ops: Array, tall: Array):
	var out: Array = []
	for op in ops:
		if op[4]:
			out.append(op)
		else:
			tall.append(op)
	if out.is_empty():
		return null
	return out


## A layer's draws in texture order (each sheet's together).
func _grouped(ops: Array) -> Array:
	if ops.size() < 2:
		return ops
	var by := {}
	var order: Array = []
	for op in ops:
		var tx = op[0]
		if not by.has(tx):
			by[tx] = []
			order.append(tx)
		by[tx].append(op)
	var out: Array = []
	for tx in order:
		out.append_array(by[tx])
	return out


## Draws a grouped layer. Returns how many texture switches.
func _flush(ci: CanvasItem, ts, ops: Array) -> int:
	var n := 0
	var last = null
	for op in ops:
		if op[0] != last:
			last = op[0]
			n += 1
		if float(op[5]) == 0.0:
			ci.draw_texture_rect_region(op[0], op[1], op[2], Color.WHITE, op[3])
		else:
			ts.draw_op(ci, op)
	return n
