## Fog of war on raids: what the party can see right now (shared between all
## survivors on the site), and what it has seen before (drawn dimmed). A tile
## is seen if it's in line of sight within SIGHT tiles and lit enough to make
## out (BN "dim", 3.5), or right next to someone. Enemies out of sight are
## hidden, and the survivors don't react to them either (unless they hear
## them close by). Recursive shadowcasting, 8 octants.
##
## Smooth line of sight (a setting) changes only how it looks: the engine
## still works in whole tiles, but the picture comes from a light per survivor
## at their exact position, with hard shadows from the walls and trees, drawn
## at screen resolution. Edges are sharp and straight (the edge of sight is a
## circle), and move with the survivors pixel by pixel.
extends Node2D
const Prof = preload("res://scripts/core/prof.gd")

const Traits = preload("res://scripts/game/traits.gd")
const SIGHT := 40
const HEAR := 4.0     # tiles: monsters this close are heard (shown and reacted to) even unseen
const DIM := 3.5
const UNSEEN_A := 1.0
const MEMORY_A := 0.55
## The tileset's own look for remembered tiles out of sight (CBN
## lighting_lowlight_dark: a dither, say), drawn tile by tile in view
## instead of the plain dimming; "" if it has none (or smooth sight is on).
var _mem_sprite := ""
var _hid_sprite := ""        # and for tiles never seen (CBN lighting_hidden)
var _mem_view := Rect2i()
const NEAR := 1.6     # tiles: seen even in the dark (smooth line of sight)

var world
var map
var seen := PackedByteArray()
var vis := PackedByteArray()
var reveal_all := false
var _img: Image
var _tex: ImageTexture
var _t := 0.0
var _data := PackedByteArray()       # tile mode: RGBA overlay, only alpha changes
var _marked := PackedInt32Array()    # tiles visible after the last cast
var _key := ""                       # survivor cells of the last cast
var _since := 0.0                    # seconds since the last full cast
var _drawn_reveal := false
var _opq := PackedByteArray()        # 1 = blocks sight (cached, per-tile updates)
var _sopq := PackedByteArray()       # 1 = the map itself blocks sight (no vehicles): smooth sight's fixed occluders
var _stamp := PackedInt32Array()     # cast id that last marked a tile
var _cast_id := 0
var _cur := PackedInt32Array()       # tiles marked by the cast in progress
var _per := {}                       # survivor id -> {cell, tiles}
var _day := 0.0                      # cached for the cast in progress
var _sight := SIGHT                  # this survivor's sight (traits: Scout, Near-Sighted)
var _dim := DIM                      # light they need (Night Vision)
var _nv2 := 0                        # and how near (squared) they see with none
var _src := PackedFloat32Array()
var _indoor := PackedByteArray()
var dirty := false                   # a tile changed (door, smashed wall)

# --- smooth line of sight
var _smooth := false
var _tdata := PackedByteArray()      # per tile: R seen now, G seen before, B blocks sight, A lit
var _timg: Image
var _ttex: ImageTexture
var _light_vp: SubViewport           # screen-sized: white where a survivor's light reaches
var _mem_vp: SubViewport             # the whole map, never cleared: everything ever lit
var _light_root: Node2D              # the light world: map-sized white sheet, lights, occluders
var _sheet: Node2D
var _seed: Node2D                    # memory from a save, as squares (memory view only)
var _seed_cells := PackedInt32Array()
var _occ_root: Node2D
var _lights: Array = []              # PointLight2D per survivor
var _carry: Array = []               # their carried lights (flashlights): seen in the dark
var _carry_tex: Texture2D
var _lit_version := -1
var _light_tex: Texture2D
var _occ_dirty := true
var _mem_t := 0.0
var _mem_res := 4.0                  # memory mask pixels per tile
var _mat: ShaderMaterial

## The light sheet: black, plus each light where it reaches (shadows
## included). Red, sight, only counts on tiles lit enough to see by; green,
## close by, counts in the dark too.
const SHEET_SHADER := """
shader_type canvas_item;
render_mode blend_add;   // adds light only: the memory view (never cleared) adds up
uniform sampler2D tiles : filter_linear;
void fragment() { COLOR = vec4(0.0, 0.0, 0.0, 1.0); }
void light() {
	float lit = smoothstep(0.3, 0.7, texture(tiles, UV).a);
	LIGHT = vec4(LIGHT_COLOR.r * lit, LIGHT_COLOR.g, 0.0, 1.0) * LIGHT_COLOR.a * LIGHT_ENERGY;
}
"""

## The fog: masks from the light world (R sight, G close by), now and ever.
## Walls and trees the engine sees show as whole tiles.
const FOG_SHADER := """
shader_type canvas_item;
// tiles: R seen now (engine), G seen before, B blocks sight
uniform sampler2D screen_mask : filter_linear;    // survivors' lights, screen pixels (half resolution)
uniform sampler2D mem_mask : filter_linear;       // everything ever seen, whole map
uniform float unseen_a = 1.0;
uniform float memory_a = 0.55;
uniform vec3 fog_rgb = vec3(0.024, 0.024, 0.04);
void fragment() {
	vec4 t = texture(TEXTURE, UV);
	// the light mask is half resolution and filtered, so the dark inside an
	// occluder bleeds a pixel or two past its edge: a thin black line along
	// windows and trees next to it. A small dilation of the light covers it.
	vec2 d = SCREEN_PIXEL_SIZE * 2.5;
	vec4 m = texture(screen_mask, SCREEN_UV);
	m = max(m, texture(screen_mask, SCREEN_UV + vec2(d.x, 0.0)));
	m = max(m, texture(screen_mask, SCREEN_UV - vec2(d.x, 0.0)));
	m = max(m, texture(screen_mask, SCREEN_UV + vec2(0.0, d.y)));
	m = max(m, texture(screen_mask, SCREEN_UV - vec2(0.0, d.y)));
	float now = max(m.r, m.g);
	if (t.b > 0.5 && t.r > 0.5) { now = 1.0; }
	vec4 mm = texture(mem_mask, UV);
	// the mask is coarser than the screen: a threshold on the filtered value
	// keeps its edges crisp when zoomed in
	float mem = smoothstep(0.4, 0.6, max(mm.r, mm.g));
	if (t.b > 0.5 && t.g > 0.5) { mem = 1.0; }
	COLOR = vec4(fog_rgb, mix(unseen_a, memory_a, mem) * (1.0 - now));
}
"""


var _levels := false
var _air_t := {}


func setup(w) -> void:
	world = w
	map = w.map
	_levels = map.has_levels()
	_air_t = {Content.tidx("t_open_air"): true, Content.tidx("t_open_air_rooved"): true}
	seen.resize(map.w * map.h)
	seen.fill(0)
	vis.resize(map.w * map.h)
	vis.fill(0)
	# (big maps: a million tiles and more, so done in bulk: one unseen pixel
	# copied out, and opacity looked up once per kind of tile)
	var ts0 = Content.tileset
	_hid_sprite = "lighting_hidden" if ts0 != null and not ts0.ascii and ts0.has_tile("lighting_hidden") else ""
	var px := PackedByteArray([6, 6, 10, _unseen_a()])
	_data = px.duplicate()
	while _data.size() < map.w * map.h * 4:
		_data.append_array(_data.slice(0, min(_data.size(), map.w * map.h * 4 - _data.size())))
	_opq.resize(map.w * map.h)
	_sopq.resize(map.w * map.h)
	_stamp.resize(map.w * map.h)
	_stamp.fill(0)
	_tdata.resize(map.w * map.h * 4)
	_tdata.fill(0)
	var cache := {}
	var ter: PackedInt32Array = map.ter
	var furn: PackedInt32Array = map.furn
	for k in map.w * map.h:
		var key: int = ter[k] * 65536 + furn[k]
		var o = cache.get(key)
		if o == null:
			o = 0 if _static_clear(map.cell_of_idx(k)) else 1
			cache[key] = o
		_sopq[k] = o
		if not map.veh_opaque.is_empty() and map.veh_opaque.has(k):
			o = 1
		_opq[k] = o
		if o == 1:
			_tdata[k * 4 + 2] = 255
	var ts = Content.tileset
	_mem_sprite = "lighting_lowlight_dark" if ts != null and not ts.ascii and ts.has_tile("lighting_lowlight_dark") else ""
	_img = Image.create_from_data(map.w, map.h, false, Image.FORMAT_RGBA8, _data)
	_tex = ImageTexture.create_from_image(_img)
	_timg = Image.create_from_data(map.w, map.h, false, Image.FORMAT_RGBA8, _tdata)
	_ttex = ImageTexture.create_from_image(_timg)
	z_index = 3300
	apply_smooth()
	if not map.cell_changed.is_connected(tile_changed):
		map.cell_changed.connect(tile_changed)
	update_now()


## Restore remembered tiles (from a save) and redraw them dimmed.
func load_seen(arr) -> void:
	if arr == null:
		return
	var n: int = min(seen.size(), arr.size())
	for k in n:
		if int(arr[k]) == 1:
			seen[k] = 1
			_data[k * 4 + 3] = _mem_a()
			_tdata[k * 4 + 1] = 255
			_seed_cells.append(k)
	if _seed != null:
		_seed.queue_redraw()
	update_now()


func sees(c: Vector2i) -> bool:
	if reveal_all or not map.in_bounds(c):
		return true
	return vis[map.idx(c)] == 1


func is_seen(c: Vector2i) -> bool:
	if reveal_all or not map.in_bounds(c):
		return true
	return seen[map.idx(c)] == 1


## Is this monster in sight? Tiles normally; with smooth line of sight, a ray
## from a survivor's exact position (as the picture shows it) to a lit tile.
func sees_monster(m) -> bool:
	if reveal_all:
		return true
	if _levels and _seen_from_above(m):
		return true
	if m.has_method("is_climbing") and m.is_climbing() and sees(m._climb_top):
		return true   # coming up over the edge
	if not _smooth:
		return sees(m.cell())
	var c: Vector2i = m.cell()
	if not map.in_bounds(c):
		return true
	var i: int = map.idx(c)
	var lit: bool = vis[i] == 1 or _tdata[i * 4 + 3] > 0
	var to: Vector2 = m.position / float(map.T)
	for s in world.survivors:
		if s.alive and not s.hostile:
			var fr: Vector2 = s.position / float(map.T)
			var d: float = fr.distance_to(to)
			# too dark there, unless close by or in their own light
			var reach: float = max(NEAR, dark_reach(s))
			if (lit or d <= reach) and d <= Traits.sight(s, SIGHT) and _clear_for(s, fr, to):
				return true
	return false


## How far they see in the dark: their own light, or night vision.
func dark_reach(s) -> float:
	return maxf(world.lighting.carried_reach(s) if world.lighting != null else 0.0, Traits.night_range(s))


## _clear, but a turret gunner sees out over their own vehicle's armour.
func _clear_for(s, fr: Vector2, to: Vector2) -> bool:
	var vh = s.in_vehicle
	if vh == null or not is_instance_valid(vh) or s.manned_turret() == null:
		return _clear(fr, to)
	var lifted: Array = []
	for i in map.veh_opaque:
		if map.veh_opaque[i] == vh and _opq[i] == 1:
			_opq[i] = 0
			lifted.append(i)
	var ok := _clear(fr, to)
	for i in lifted:
		_opq[i] = 1
	return ok


## Seen straight down through open air from a floor the party can see.
func _seen_from_above(m) -> bool:
	var c: Vector2i = m.cell()
	for dz in range(1, 4):
		var up: Vector2i = map.shifted(c, dz)
		if up.x < 0:
			return false
		if not map.no_floor(up):
			return false
		if vis[map.idx(up)] == 1 and _tdata[map.idx(up) * 4 + 3] > 0 or vis[map.idx(up)] == 1 and world.lighting.ambient_at(c) >= DIM:
			return true
	return false


var _cast_lit_ver := -1


func tick(dt: float) -> void:
	_t -= dt
	_since += dt
	if _t > 0.0:
		return
	_t = 0.2
	# Recast only when someone moved, or once a second (light changes, doors,
	# smashed walls); enemy visibility is refreshed every time.
	var key := _party_key()
	if _smooth and world.lighting != null and world.lighting.version != _lit_version:
		_update_lit()
		_timg.set_data(map.w, map.h, false, Image.FORMAT_RGBA8, _tdata)
		_ttex.update(_timg)
	# (a full recast for light only when the light has changed,
	# not every 2 s: on a big raid map that's a 10 ms hitch each time)
	var lv: int = world.lighting.version if world.lighting != null else 0
	if (_since >= 2.0 and lv != _cast_lit_ver) or _since >= 15.0:
		_cast_lit_ver = lv
		update_now(true)
	elif key != _key or dirty:
		update_now(false)
	else:
		_hide_enemies()


## A tile changed (door opened, wall smashed): update its sight blocking and
## recast everyone at the next tick.
func tile_changed(c: Vector2i) -> void:
	if not map.in_bounds(c):
		return
	var i: int = map.idx(c)
	var o: int = 0 if map.transparent(c) else 1
	if _opq[i] != o:
		_opq[i] = o
		_tdata[i * 4 + 2] = 255 * o
		dirty = true
		_per.clear()
	# smooth sight's fixed occluders only change with the map itself (a
	# door, a smashed wall): a vehicle driving past moves its own occluders
	# instead of rebuilding the map's (which would be every frame it moves)
	var so: int = 0 if _static_clear(c) else 1
	if _sopq[i] != so:
		_sopq[i] = so
		if map.has_levels():
			_occ_dirty_levels[map.level_of(c)] = true
		else:
			_occ_dirty = true


## Does the map itself (terrain, furniture; not vehicles) let sight through?
func _static_clear(c: Vector2i) -> bool:
	if not map.ti(c).transparent:
		return false
	return map.furn[map.idx(c)] == 0 or map.fi(c).transparent


func _party_key() -> String:
	var k := ""
	for s in world.survivors:
		if s.alive and not s.hostile:
			var c: Vector2i = s.cell()
			k += "%d,%d;" % [c.x, c.y]
	for c in _camera_cells():
		k += "c%d,%d;" % [c.x, c.y]
	return k


## Vehicle cameras switched on (and powered): they see like a survivor would.
func _camera_cells() -> Array:
	var out: Array = []
	if world.get("vehicles") == null:
		return out
	for vh in world.vehicles:
		out.append_array(load("res://scripts/vehicles/vehicle_systems.gd").cameras(vh))
	return out


## Recompute what the party sees. A survivor who hasn't moved since the
## last cast reuses it, unless `full` (light changes over time).
func update_now(full: bool = true) -> void:
	_key = _party_key()
	if full:
		_since = 0.0
		_per.clear()
	dirty = false
	var prev := _marked
	_marked = PackedInt32Array()
	vis.fill(0)
	var lt = world.lighting
	_day = lt.daylight() if lt != null else 100.0
	_src = lt.src_light if lt != null else PackedFloat32Array()
	_indoor = lt.indoor if lt != null else PackedByteArray()
	var keep := {}
	for s in world.survivors:
		if not s.alive or s.hostile:
			continue
		var c: Vector2i = s.cell()
		var id: int = s.get_instance_id()
		var e = _per.get(id)
		var tsight: int = Traits.sight(s, SIGHT)
		var tdim: float = Traits.dim(s, DIM)
		var tnv: float = Traits.night_range(s)
		if e == null or e.cell != c or e.get("sight", SIGHT) != tsight or e.get("dim", DIM) != tdim or e.get("nv", 0.0) != tnv:
			_sight = tsight
			_dim = tdim
			_nv2 = int(tnv * tnv)
			_cast_id += 1
			_cur = PackedInt32Array()
			# on a turret: looking out over the vehicle's own armour
			var lifted: Array = []
			if s.in_vehicle != null and is_instance_valid(s.in_vehicle) and s.manned_turret() != null:
				for i in map.veh_opaque:
					if map.veh_opaque[i] == s.in_vehicle and _opq[i] == 1:
						_opq[i] = 0
						lifted.append(i)
			_cast_from(c)
			for i in lifted:
				_opq[i] = 1
			e = {"cell": c, "tiles": _cur, "sight": tsight, "dim": tdim, "nv": tnv}
			_sight = SIGHT
			_dim = DIM
			_nv2 = 0
		keep[id] = e
		for i in e.tiles:
			if vis[i] == 0:
				vis[i] = 1
				seen[i] = 1
				_marked.append(i)
				# looking down through open air: the floor below is seen too
				if _levels and _air_t.has(map.ter[i]):
					var b: Vector2i = map.landing(map.cell_of_idx(i))
					var bi: int = map.idx(b)
					if seen[bi] == 0:
						seen[bi] = 1
						_tdata[bi * 4 + 1] = 255
	for c in _camera_cells():
		if not map.in_bounds(c):
			continue
		_cast_id += 1
		_cur = PackedInt32Array()
		_cast_from(c)
		for i in _cur:
			if vis[i] == 0:
				vis[i] = 1
				seen[i] = 1
				_marked.append(i)
	_per = keep
	if _smooth and full:
		_update_lit()
	_hide_enemies()
	_redraw(prev)


func _hide_enemies() -> void:
	var party: Array = []   # [position, how far they hear (Good Hearing, Deaf…)]
	for s in world.survivors:
		if s.alive and not s.hostile:
			party.append([s.position, Traits.hear(s, HEAR) * map.T])
	for m in world.monsters + world.hostiles + world.neutrals:
		if is_instance_valid(m):
			var shown: bool = (not m.alive) or sees_monster(m)
			var heard := false
			if not shown:
				for p in party:
					if m.position.distance_to(p[0]) <= p[1]:
						shown = true
						heard = true
						break
			m.fog_hidden = not shown
			m.heard_only = heard
			m.visible = shown


func _mark(i: int, d2: int) -> void:
	if _stamp[i] == _cast_id:
		return
	if d2 > 2:
		var l: float = _day
		if _indoor.size() > 0 and _indoor[i] == 1:
			l *= 0.35
		elif _indoor.size() > 0 and _indoor[i] == 2:
			l = 0.0   # underground
		if _src.size() > 0:
			l += _src[i]
		if l < _dim and d2 > _nv2:
			return
	_stamp[i] = _cast_id
	_cur.append(i)


func _cast_from(o: Vector2i) -> void:
	if not map.in_bounds(o):
		return
	_mark(map.idx(o), 0)
	for oct in 8:
		_scan(o, 1, 1.0, 0.0, oct)


const _MULT := [[1, 0, 0, -1, -1, 0, 0, 1], [0, 1, -1, 0, 0, -1, 1, 0], [0, 1, 1, 0, 0, -1, -1, 0], [1, 0, 0, 1, -1, 0, 0, -1]]


func _scan(o: Vector2i, row: int, start: float, end: float, oct: int) -> void:
	if start < end:
		return
	var xx: int = _MULT[0][oct]
	var xy: int = _MULT[1][oct]
	var yx: int = _MULT[2][oct]
	var yy: int = _MULT[3][oct]
	var new_start := 0.0
	var W: int = map.w
	var H: int = map.h
	for j in range(row, _sight + 1):
		# skip straight to the first cell inside the window: with u = -dx the
		# right slope is (u - 0.5) / (j + 0.5), skipped while it's > start
		var u_max: int = min(j, int(floor(start * (j + 0.5) + 0.5)))
		var dx := -u_max - 1
		var dy := -j
		var blocked := false
		while dx <= 0:
			dx += 1
			var cx: int = o.x + dx * xx + dy * xy
			var cy: int = o.y + dx * yx + dy * yy
			var l_slope := (dx - 0.5) / (dy + 0.5)
			var r_slope := (dx + 0.5) / (dy - 0.5)
			if start < r_slope:
				continue
			elif end > l_slope:
				break
			# off the map counts as opaque: the map is a rectangle, so a ray
			# that leaves it never comes back in
			var opaque := true
			if cx >= 0 and cy >= 0 and cx < W and cy < H:
				var i: int = cy * W + cx
				var d2: int = dx * dx + dy * dy
				if d2 <= _sight * _sight:
					_mark(i, d2)
				opaque = _opq[i] == 1
			if blocked:
				if opaque:
					new_start = r_slope
					continue
				blocked = false
				start = new_start
			elif opaque and j < _sight:
				blocked = true
				_scan(o, j + 1, start, l_slope, oct)
				new_start = r_slope
		if blocked:
			break


## Only the tiles that were or are visible change.
func _redraw(prev: PackedInt32Array) -> void:
	if reveal_all:
		if not _drawn_reveal:
			_drawn_reveal = true
			queue_redraw()
		return
	if _drawn_reveal:
		# coming back from reveal: full rebuild
		_drawn_reveal = false
		for k in map.w * map.h:
			_data[k * 4 + 3] = 0 if vis[k] == 1 else (_mem_a() if seen[k] == 1 else _unseen_a())
			_tdata[k * 4] = 255 * vis[k]
			_tdata[k * 4 + 1] = 255 * seen[k]
	else:
		var mem := _mem_a()
		for k in prev:
			_data[k * 4 + 3] = mem
			_tdata[k * 4] = 0
		for k in _marked:
			_data[k * 4 + 3] = 0
			_tdata[k * 4] = 255
			_tdata[k * 4 + 1] = 255
	if _smooth:
		_timg.set_data(map.w, map.h, false, Image.FORMAT_RGBA8, _tdata)
		_ttex.update(_timg)
	else:
		_img.set_data(map.w, map.h, false, Image.FORMAT_RGBA8, _data)
		_tex.update(_img)
	queue_redraw()


func _draw() -> void:
	var _p0 := Prof.t()
	_prof_draw()
	Prof.add("draw: fog", _p0)


func _prof_draw() -> void:
	if reveal_all:
		return
	var r := Rect2(Vector2.ZERO, Vector2(map.w, map.h) * map.T)
	if _smooth:
		draw_texture_rect(_ttex, r, false)
	elif _tex != null:
		draw_texture_rect(_tex, r, false)
		if _mem_sprite != "" or _hid_sprite != "":
			_draw_memory()


## How dim a remembered tile is drawn by the fog's own picture (none, when
## the tileset's sprite does it).
func _unseen_a() -> int:
	return 0 if _hid_sprite != "" else int(UNSEEN_A * 255)


func _mem_a() -> int:
	return 0 if _mem_sprite != "" else int(MEMORY_A * 255)


## The tileset's look for remembered tiles, on those in view.
func _draw_memory() -> void:
	var ts = Content.tileset
	var v := _view_cells()
	_mem_view = v
	for y in range(v.position.y, v.end.y):
		for x in range(v.position.x, v.end.x):
			var k: int = y * map.w + x
			if vis[k] == 1:
				continue
			if seen[k] == 1:
				if _mem_sprite != "":
					ts.draw(self, _mem_sprite, Vector2(x, y) * map.T, -1, k)
			elif _hid_sprite != "":
				ts.draw(self, _hid_sprite, Vector2(x, y) * map.T, -1, k)


## The tiles on screen (a tile's margin round them).
func _view_cells() -> Rect2i:
	var vp := get_viewport()
	var view: Rect2 = vp.get_canvas_transform().affine_inverse() * vp.get_visible_rect()
	var a := Vector2i(floori(view.position.x / map.T) - 1, floori(view.position.y / map.T) - 1)
	var b := Vector2i(ceili(view.end.x / map.T) + 1, ceili(view.end.y / map.T) + 1)
	a = a.clamp(Vector2i.ZERO, Vector2i(map.w, map.h))
	b = b.clamp(Vector2i.ZERO, Vector2i(map.w, map.h))
	return Rect2i(a, b - a)


# ------------------------------------------------------- smooth line of sight

## Settings: smooth line of sight on or off (also mid-raid).
func apply_smooth() -> void:
	_smooth = Settings.smooth_fog or "--smooth-fog" in OS.get_cmdline_user_args()
	if _smooth and _light_vp == null:
		_build_light_world()
	if _light_vp != null:
		_light_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS if _smooth else SubViewport.UPDATE_DISABLED
		_light_root.visible = _smooth
	material = _mat if _smooth else null
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	set_process(_smooth or _mem_sprite != "" or _hid_sprite != "")
	if _smooth and world != null:
		for k in seen.size():
			_tdata[k * 4] = 255 * vis[k]
			_tdata[k * 4 + 1] = 255 * seen[k]
		_update_lit()
		# what was seen before smooth sight was turned on: as squares
		for k in seen.size():
			if seen[k] == 1:
				_seed_cells.append(k)
		_seed.queue_redraw()
		_mem_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
		_timg.set_data(map.w, map.h, false, Image.FORMAT_RGBA8, _tdata)
		_ttex.update(_timg)
	queue_redraw()


## The light world lives in its own canvas (two viewports look at it): a white
## sheet over the map that only shows where lit, the survivors' lights, and
## occluders for everything that blocks sight.
func _build_light_world() -> void:
	_light_vp = SubViewport.new()
	_light_vp.transparent_bg = true   # clears to zero
	_light_vp.disable_3d = true
	_light_vp.canvas_cull_mask = 1
	_light_vp.size = Vector2i(16, 16)
	add_child(_light_vp)
	_light_root = Node2D.new()
	_light_vp.add_child(_light_root)
	_sheet = Node2D.new()
	# black, plus each light's own colour where it reaches (red: sight,
	# green: close by), shadows included
	var ssh := Shader.new()
	ssh.code = SHEET_SHADER
	var lm := ShaderMaterial.new()
	lm.shader = ssh
	lm.set_shader_parameter("tiles", _ttex)
	_sheet.material = lm
	_sheet.draw.connect(func(): _sheet.draw_texture_rect(_ttex, Rect2(Vector2.ZERO, Vector2(map.w, map.h) * map.T), false))
	_light_root.add_child(_sheet)
	_occ_root = Node2D.new()
	_light_root.add_child(_occ_root)
	_seed = Node2D.new()
	_seed.visibility_layer = 2   # only the memory view draws it
	_seed.draw.connect(_draw_seed)
	_light_root.add_child(_seed)
	# memory: the whole map at a few pixels per tile, never cleared, so
	# everything ever lit adds up
	_mem_vp = SubViewport.new()
	_mem_vp.world_2d = _light_vp.world_2d
	_mem_vp.transparent_bg = true
	_mem_vp.disable_3d = true
	_mem_vp.canvas_cull_mask = 3
	# (2048 pixels across at most: bigger means millions of pixels drawn with
	# shadows every time it updates)
	_mem_res = clampf(2048.0 / max(map.w, map.h), 2.0, 8.0)
	_mem_vp.size = Vector2i(int(map.w * _mem_res), int(map.h * _mem_res))
	_mem_vp.render_target_clear_mode = SubViewport.CLEAR_MODE_NEVER
	_mem_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(_mem_vp)
	_mem_vp.canvas_transform = Transform2D().scaled(Vector2.ONE * (_mem_res / map.T))
	# one light per survivor: a hard-edged disc out to SIGHT (red: sight) with
	# a small centre out to NEAR (green too: close by, seen in the dark)
	var g := Gradient.new()
	var inner: float = NEAR / float(SIGHT)
	g.set_offset(0, 0.0)
	g.set_color(0, Color(1, 1, 0, 1))
	g.set_offset(1, 1.0)
	g.set_color(1, Color(0, 0, 0, 0))
	g.add_point(inner, Color(1, 1, 0, 1))
	g.add_point(inner + 0.0008, Color(1, 0, 0, 1))
	g.add_point(0.9985, Color(1, 0, 0, 1))
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.5)
	gt.fill_to = Vector2(1.0, 0.5)
	gt.width = 2048
	gt.height = 2048
	_light_tex = gt
	# a carried light: green only (seen even in the dark), hard edge
	var g2 := Gradient.new()
	g2.set_offset(0, 0.0)
	g2.set_color(0, Color(0, 1, 0, 1))
	g2.set_offset(1, 1.0)
	g2.set_color(1, Color(0, 0, 0, 0))
	g2.add_point(0.99, Color(0, 1, 0, 1))
	var gt2 := GradientTexture2D.new()
	gt2.gradient = g2
	gt2.fill = GradientTexture2D.FILL_RADIAL
	gt2.fill_from = Vector2(0.5, 0.5)
	gt2.fill_to = Vector2(1.0, 0.5)
	gt2.width = 512
	gt2.height = 512
	_carry_tex = gt2
	var sh := Shader.new()
	sh.code = FOG_SHADER
	_mat = ShaderMaterial.new()
	_mat.shader = sh
	_mat.set_shader_parameter("screen_mask", _light_vp.get_texture())
	_mat.set_shader_parameter("mem_mask", _mem_vp.get_texture())
	_mat.set_shader_parameter("unseen_a", UNSEEN_A)
	_mat.set_shader_parameter("memory_a", MEMORY_A)
	_mat.set_shader_parameter("fog_rgb", Vector3(6.0 / 255.0, 6.0 / 255.0, 10.0 / 255.0))
	_occ_dirty = true


## Every frame: the screen view follows the camera, the lights follow the
## survivors (exact positions: smooth as they walk).
func _process(dt: float) -> void:
	var _p0 := Prof.t()
	_prof_process(dt)
	Prof.add("fog (frame)", _p0)


func _prof_process(dt: float) -> void:
	if (_mem_sprite != "" or _hid_sprite != "") and not _smooth and not reveal_all and _view_cells() != _mem_view:
		queue_redraw()   # (the camera moved: the remembered tiles now in view)
	if not _smooth or reveal_all or _light_vp == null:
		return
	var vp := get_viewport()
	# (half resolution: a quarter of the pixels to light and shadow; the
	# fog's edge is filtered, so it doesn't show)
	var half: Vector2i = Vector2i(maxi(16, vp.size.x / 2), maxi(16, vp.size.y / 2))
	if _light_vp.size != half:
		_light_vp.size = half
	_light_vp.canvas_transform = Transform2D().scaled(Vector2(float(half.x) / maxf(1.0, vp.size.x), float(half.y) / maxf(1.0, vp.size.y))) * vp.canvas_transform
	_vehicle_occluders()
	if _occ_dirty:
		_build_occluders()
	elif not _occ_dirty_levels.is_empty():
		for z in _occ_dirty_levels:
			if z != map.NO_Z:
				_build_occ_rect(z)
		_occ_dirty_levels.clear()
	var party: Array = world.survivors.filter(func(s): return s.alive and not s.hostile and is_instance_valid(s))
	# (survivors right next to each other who'd cast the same shadows, like
	# a car's passengers, share one light: each light with shadows is a
	# good part of the cost)
	var everyone: Array = party
	var uniq: Array = []
	for s in party:
		var dup := false
		for u in uniq:
			if u.position.distance_to(s.position) < map.T * 0.6 and _mask_for(u) == _mask_for(s) and Traits.sight(u, SIGHT) == Traits.sight(s, SIGHT):
				dup = true
				break
		if not dup:
			uniq.append(s)
	party = uniq
	# one light each (its texture: sight in red, close by in green)
	while _lights.size() < party.size():
		var l := PointLight2D.new()
		l.texture = _light_tex
		l.texture_scale = float(SIGHT) * map.T * 2.0 / 2048.0
		l.shadow_enabled = true
		l.shadow_filter = PointLight2D.SHADOW_FILTER_NONE
		l.shadow_item_cull_mask = ALL_MASK
		l.range_item_cull_mask = 1
		l.energy = 1.0
		_light_root.add_child(l)
		_lights.append(l)
	while _lights.size() > party.size():
		_lights.pop_back().queue_free()
	for k in party.size():
		_lights[k].position = party[k].position
		_lights[k].shadow_item_cull_mask = _mask_for(party[k])
	# flashlights and lanterns: what they light is seen, and it moves with them
	while _carry.size() < everyone.size():
		var cl := PointLight2D.new()
		cl.texture = _carry_tex
		cl.shadow_enabled = true
		cl.shadow_filter = PointLight2D.SHADOW_FILTER_NONE
		cl.shadow_item_cull_mask = ALL_MASK
		cl.range_item_cull_mask = 1
		_light_root.add_child(cl)
		_carry.append(cl)
	while _carry.size() > everyone.size():
		_carry.pop_back().queue_free()
	for k in everyone.size():
		var reach: float = dark_reach(everyone[k])
		_carry[k].enabled = reach > NEAR
		if reach > NEAR:
			_carry[k].texture_scale = reach * map.T * 2.0 / 512.0
			_carry[k].position = everyone[k].position
			_carry[k].shadow_item_cull_mask = _mask_for(everyone[k])
	_vehicle_lights()
	# the memory (the whole map, big): drawn again when someone moved a tile,
	# or every second at most
	_mem_t -= dt
	if _mem_t <= 0.0 or (_key != _mem_key and _mem_t <= 0.6):
		_mem_t = 1.0
		_mem_key = _key
		_mem_vp.render_target_update_mode = SubViewport.UPDATE_ONCE


var _mem_key := ""
var _veh_occ := {}      # vehicle -> {"node", "key", "bit"}
const ALL_MASK := 0xFFFFF


## Which occluders a survivor's light is stopped by: everything, but a
## turret gunner sees out over their own vehicle's armour (as the tile cast
## does, so both kinds of sight agree).
func _mask_for(s) -> int:
	var vh = s.in_vehicle
	if vh != null and is_instance_valid(vh) and s.manned_turret() != null and _veh_occ.has(vh):
		return ALL_MASK & ~(1 << int(_veh_occ[vh].bit))
	return ALL_MASK


## Each vehicle's opaque parts (boards, closed doors, armour) as occluders of
## its own, moved and turned with it every frame (exact, not by tiles), on a
## light-mask bit of its own (so its gunner can see past it).
func _vehicle_occluders() -> void:
	var seen_v := {}
	if world.get("vehicles") != null:
		var Systems = load("res://scripts/vehicles/vehicle_systems.gd")
		var next_bit := 1
		for vh in world.vehicles:
			if not is_instance_valid(vh) or vh.parts.is_empty():
				continue
			# (its parts' kinds are cached by the vehicle until something
			# changes on it: only then is it looked at again)
			var mk = vh._cache.get("mkinds")
			var e = _veh_occ.get(vh)
			var ms: Array = []
			if e != null and mk != null and is_same(e.get("mk"), mk):
				ms = e.ms
			else:
				for m in vh.mounts():
					if (mk[m][1] if mk != null and mk.has(m) else Systems.opaque_at(vh, m)):
						ms.append(m)
				if e != null:
					e["mk"] = mk
					e["ms"] = ms
			if ms.is_empty():
				continue
			seen_v[vh] = true
			if e == null:
				var nd := Node2D.new()
				_occ_root.add_child(nd)
				e = {"node": nd, "key": "", "bit": 1 + (next_bit - 1) % 19, "mk": mk, "ms": ms}
				_veh_occ[vh] = e
			next_bit += 1
			var key := str(ms)
			if key != e.key:
				e.key = key
				for c in e.node.get_children():
					c.queue_free()
				var T: float = map.T
				for m in ms:
					var ctr := Vector2(m.x, m.y) * T
					var op := OccluderPolygon2D.new()
					op.polygon = PackedVector2Array([ctr + Vector2(-T, -T) * 0.5, ctr + Vector2(T, -T) * 0.5, ctr + Vector2(T, T) * 0.5, ctr + Vector2(-T, T) * 0.5])
					var lo := LightOccluder2D.new()
					lo.occluder = op
					lo.occluder_light_mask = 1 << int(e.bit)
					e.node.add_child(lo)
			e.node.position = vh.position
			e.node.rotation = vh.facing
	for vh in _veh_occ.keys():
		if not seen_v.has(vh):
			if is_instance_valid(_veh_occ[vh].node):
				_veh_occ[vh].node.queue_free()
			_veh_occ.erase(vh)


## Vehicle lights in the smooth light world: a cone (or a disc) with real
## shadows, turning with the vehicle, the same way flashlights are drawn.
var _vlights: Array = []
var _cone_tex := {}


func _vehicle_lights() -> void:
	var want: Array = []
	if world.get("vehicles") != null:
		var VS = load("res://scripts/vehicles/vehicle_systems.gd")
		for vh in world.vehicles:
			for l in VS.lights(vh):
				want.append([vh, l])
	while _vlights.size() < want.size():
		var pl := PointLight2D.new()
		pl.shadow_enabled = true
		pl.shadow_filter = PointLight2D.SHADOW_FILTER_NONE
		pl.shadow_item_cull_mask = ALL_MASK
		pl.range_item_cull_mask = 1
		_light_root.add_child(pl)
		_vlights.append(pl)
	for k in _vlights.size():
		var pl: PointLight2D = _vlights[k]
		if k >= want.size():
			pl.enabled = false
			continue
		var vh = want[k][0]
		var l: Array = want[k][1]
		var reach: float = sqrt(float(l[1]) / DIM)
		pl.enabled = reach > NEAR
		var half: float = float(l[3])
		pl.texture = _carry_tex if is_nan(float(l[2])) else _cone(half)
		pl.texture_scale = reach * map.T * 2.0 / float(pl.texture.get_width())
		# from the mount the light is on, pointing the way it faces
		pl.position = map.center(l[0]) if is_nan(float(l[2])) else _light_pos(vh, l[0])
		pl.rotation = 0.0 if is_nan(float(l[2])) else float(l[2])
		pl.shadow_item_cull_mask = ALL_MASK & ~(1 << int(_veh_occ[vh].bit)) if _veh_occ.has(vh) else ALL_MASK   # (its own body doesn't shade its lamps)


## Where on the vehicle the light at that tile is (its exact point).
func _light_pos(vh, c: Vector2i) -> Vector2:
	var m = vh.mount_at_cell(c)
	return vh.mount_point(m) if m != null else map.center(c)


## A cone of light pointing right (+x) from the middle: green (lit, seen in
## the dark), hard edged, as wide as the light.
func _cone(half: float) -> Texture2D:
	var key := int(round(rad_to_deg(half)))
	if _cone_tex.has(key):
		return _cone_tex[key]
	var n := 256
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var c := Vector2(n * 0.5, n * 0.5)
	for y in n:
		for x in n:
			var d := Vector2(x + 0.5, y + 0.5) - c
			var r: float = d.length() / (n * 0.5)
			if r <= 0.995 and (r < 0.03 or absf(atan2(d.y, d.x)) <= half):
				img.set_pixel(x, y, Color(0, 1, 0, 1))
	var tex := ImageTexture.create_from_image(img)
	_cone_tex[key] = tex
	return tex


func _draw_seed() -> void:
	for k in _seed_cells:
		_seed.draw_rect(Rect2(Vector2(k % map.w, k / map.w) * map.T, Vector2.ONE * map.T), Color.WHITE)


## Lit enough to make out (per tile, ignoring line of sight): BN "dim" light.
func _update_lit() -> void:
	var lt = world.lighting
	var day: float = lt.daylight() if lt != null else 100.0
	# carried lights are drawn as lights of their own (they move smoothly)
	var src: PackedFloat32Array = lt.src_fixed if lt != null and lt.src_fixed.size() == map.w * map.h else (lt.src_light if lt != null else PackedFloat32Array())
	var ind: PackedByteArray = lt.indoor if lt != null else PackedByteArray()
	if lt != null:
		_lit_version = lt.version
	var all_lit: bool = day * 0.35 >= DIM
	# only the floors the party is on (and the one in view) change
	for r in _lit_rects():
		for y in range(r.position.y, r.end.y):
			for x in range(r.position.x, r.end.x):
				var k: int = y * map.w + x
				var l: float = day
				var iv: int = ind[k] if ind.size() > 0 else 0
				if iv == 2:
					l = src[k] if src.size() > 0 else 0.0   # underground: no daylight
				elif not all_lit:
					if iv == 1:
						l *= 0.35
					if src.size() > 0:
						l += src[k]
				elif iv == 1:
					l = day * 0.35
				_tdata[k * 4 + 3] = 255 if l >= DIM else 0


## The floors whose light map matters now: where the party is and the one in view.
func _lit_rects() -> Array:
	if not map.has_levels():
		return [Rect2i(0, 0, map.w, map.h)]
	var zs := {world.view_z: true}
	for s in world.survivors:
		if s.alive and not s.hostile:
			zs[world.level_of(s)] = true
	var out: Array = []
	for z in zs:
		if z != map.NO_Z:
			out.append(map.level_rect(z))
	return out


## Occluders for every block of sight-blocking tiles (rows merged into
## rectangles, so a wall is one shape).
var _occ_dirty_levels := {}
var _occ_roots := {}   # floor -> Node2D holding its occluders


## Occluders for every block of sight-blocking tiles (rows merged into
## rectangles, so a wall is one shape), floor by floor.
func _build_occluders() -> void:
	_occ_dirty = false
	_occ_dirty_levels.clear()
	if map.has_levels():
		for z in map.levels():
			_build_occ_rect(z)
	else:
		_build_occ_rect(0)


func _build_occ_rect(z: int) -> void:
	var root: Node2D = _occ_roots.get(z)
	if root == null or not is_instance_valid(root):
		root = Node2D.new()
		_occ_root.add_child(root)
		_occ_roots[z] = root
	for c in root.get_children():
		c.queue_free()
	var area: Rect2i = map.level_rect(z) if map.has_levels() else Rect2i(0, 0, map.w, map.h)
	var open := {}   # "x0,x1" -> Rect2i growing downwards
	var rects: Array = []
	var x_end: int = area.end.x
	for y in range(area.position.y, area.end.y + 1):
		var runs := {}
		if y < area.end.y:
			var x: int = area.position.x
			while x < x_end:
				if _sopq[y * map.w + x] == 1:
					var x0 := x
					while x < x_end and _sopq[y * map.w + x] == 1:
						x += 1
					runs["%d,%d" % [x0, x]] = true
				else:
					x += 1
		for k in open.keys():
			if runs.has(k):
				open[k].size.y += 1
				runs.erase(k)
			else:
				rects.append(open[k])
				open.erase(k)
		for k in runs:
			var p: PackedStringArray = k.split(",")
			open[k] = Rect2i(int(p[0]), y, int(p[1]) - int(p[0]), 1)
	if map.has_levels():
		# a frame round the floor: sight never leaks into the next floor's block
		var o := area.position
		var e := area.end
		rects.append(Rect2i(o.x - 1, o.y - 1, area.size.x + 2, 1))
		rects.append(Rect2i(o.x - 1, e.y, area.size.x + 2, 1))
		rects.append(Rect2i(o.x - 1, o.y, 1, area.size.y))
		rects.append(Rect2i(e.x, o.y, 1, area.size.y))
	var T: float = map.T
	for r in rects:
		var op := OccluderPolygon2D.new()
		op.polygon = PackedVector2Array([Vector2(r.position) * T, Vector2(r.end.x, r.position.y) * T, Vector2(r.end) * T, Vector2(r.position.x, r.end.y) * T])
		var lo := LightOccluder2D.new()
		lo.occluder = op
		lo.occluder_light_mask = 1
		root.add_child(lo)


func _op(x: int, y: int) -> int:
	if x < 0 or y < 0 or x >= map.w or y >= map.h:
		return 1
	return _opq[y * map.w + x]


## Nothing blocks sight between two points (in tiles), the end tile aside.
func _clear(a: Vector2, b: Vector2) -> bool:
	var d := b - a
	var dist := d.length()
	if dist < 0.001:
		return true
	d /= dist
	var x: int = int(floor(a.x))
	var y: int = int(floor(a.y))
	var ex: int = int(floor(b.x))
	var ey: int = int(floor(b.y))
	var sx: int = 1 if d.x > 0.0 else -1
	var sy: int = 1 if d.y > 0.0 else -1
	var tdx: float = abs(1.0 / d.x) if d.x != 0.0 else INF
	var tdy: float = abs(1.0 / d.y) if d.y != 0.0 else INF
	var tmx: float = ((x + 1 - a.x) if d.x > 0.0 else (a.x - x)) * tdx if d.x != 0.0 else INF
	var tmy: float = ((y + 1 - a.y) if d.y > 0.0 else (a.y - y)) * tdy if d.y != 0.0 else INF
	while true:
		if x == ex and y == ey:
			return true
		if tmx < tmy:
			if tmx > dist:
				return true
			x += sx
			tmx += tdx
		else:
			if tmy > dist:
				return true
			y += sy
			tmy += tdy
		if (x != ex or y != ey) and _op(x, y) == 1:
			return false
	return true
