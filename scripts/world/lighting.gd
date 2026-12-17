## Light and darkness, in BN light units: daylight (about 100 at noon,
## less indoors), plus sources that fall off with distance squared and are
## stopped by walls: terrain/furniture `light_emitted`, fire fields (20 / 60 /
## 160 by intensity) and lights survivors carry at night (an item whose "on"
## form has a LIGHT_N flag: flashlight 300, torch 300, oil lamp 20...).
## BN thresholds: 10+ is lit (reading, fine work), 3.5+ is dim (you can see).
## Darkness is drawn as one smoothed texture over the map.
extends Node2D
const Prof = preload("res://scripts/core/prof.gd")

const LIT := 10.0
const DIM := 3.5
const MAX_R := 12

const VSys = preload("res://scripts/vehicles/vehicle_systems.gd")
const Traits = preload("res://scripts/game/traits.gd")

var world
var map
var src_light := PackedFloat32Array()   # light from sources, per tile
var src_fixed := PackedFloat32Array()   # the same without lights survivors carry
var version := 0                        # goes up on every recompute
var indoor_ver := 0                     # goes up when what's roofed may have changed
var _carry_key := ""                    # cells of survivors carrying a light
var static_sources: Array = []          # [cell, lum] from terrain / furniture
var indoor := PackedByteArray()          # 1 = roofed tile
var _tex: ImageTexture
var _img: Image
var _t := 0.0
var _dirty := true


func setup(w) -> void:
	world = w
	map = w.map
	z_index = 3200
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	src_light.resize(map.w * map.h)
	_img = Image.create(map.lw, map.lh, false, Image.FORMAT_RGBA8)
	_tex = ImageTexture.create_from_image(_img)
	rescan()


## Terrain and furniture that give light (on setup and when tiles change).
var _static_light := PackedFloat32Array()   # static sources only, per floor as cast
var _floor_dirty := {}    # floor -> true: its static light needs casting again
var _by_floor := {}       # floor -> [[cell, lum]]
static var _ter_lum := PackedFloat32Array()
static var _furn_lum := PackedFloat32Array()
static var _ter_noflr := PackedByteArray()


static func _tables() -> void:
	if _ter_lum.size() == Content.ter_list.size() and _furn_lum.size() == Content.furn_list.size():
		return
	_ter_lum.resize(Content.ter_list.size())
	_ter_noflr.resize(Content.ter_list.size())
	for i in Content.ter_list.size():
		_ter_lum[i] = float(Content.terrain.get(Content.ter_list[i], {}).get("light_emitted", 0))
		_ter_noflr[i] = 1 if Content.ter_info[i].flags.has("NO_FLOOR") else 0
	_furn_lum.resize(Content.furn_list.size())
	for i in Content.furn_list.size():
		_furn_lum[i] = float(Content.furniture.get(Content.furn_list[i], {}).get("light_emitted", 0))


## Which tiles are roofed and which tiles give light (whole map). Roofs are
## worked out from the top floor down: open sky is open air all the way up.
func rescan() -> void:
	indoor_ver += 1
	_tables()
	static_sources.clear()
	_by_floor.clear()
	indoor.resize(map.w * map.h)
	indoor.fill(0)
	_static_light.resize(map.w * map.h)
	_static_light.fill(0.0)
	_floor_dirty.clear()
	var W: int = map.w
	var ter: PackedInt32Array = map.ter
	var furn: PackedInt32Array = map.furn
	if not map.has_levels():
		for k in ter.size():
			indoor[k] = 1 if Content.ter_info[ter[k]].roof != "" else 0
	else:
		var zs: Array = map.levels()
		zs.reverse()
		var top: int = map.zmax
		for z in zs:
			var r: Rect2i = map.level_rect(z)
			var off := 0
			if z < top:
				var up: Vector2i = map.origin(z + 1) - map.origin(z)
				off = up.y * W + up.x
			for y in range(r.position.y, r.end.y):
				var row: int = y * W
				for x in range(r.position.x, r.end.x):
					var k: int = row + x
					if z < 0:
						indoor[k] = 2
					elif z == top:
						indoor[k] = 0
					else:
						var ka: int = k + off
						# sky here: open air above, with sky above that
						indoor[k] = 0 if (_ter_noflr[ter[ka]] == 1 and indoor[ka] == 0) else 1
	for k in ter.size():
		var lum: float = _ter_lum[ter[k]]
		if furn[k] != 0:
			lum = max(lum, _furn_lum[furn[k]])
		if lum > 0.0:
			var c: Vector2i = map.cell_of_idx(k)
			static_sources.append([c, lum])
			var z: int = map.level_of(c) if map.has_levels() else 0
			if not _by_floor.has(z):
				_by_floor[z] = []
			_by_floor[z].append([c, lum])
	_dirty = true


## Floors whose light is worked out: where the party is and the one in view.
func _active_floors() -> Array:
	if not map.has_levels():
		return [0]
	var zs := {}
	if "view_z" in world:
		zs[world.view_z] = true
	for s in world.survivors:
		if s.alive:
			zs[map.level_of(s.cell())] = true
	zs.erase(map.NO_Z)
	return zs.keys()


## Casts the static lights of floor z into _static_light (cleared first).
func _cast_floor(z: int) -> void:
	var keep := src_light
	src_light = _static_light
	var r: Rect2i = map.level_rect(z) if map.has_levels() else Rect2i(0, 0, map.w, map.h)
	for y in range(r.position.y, r.end.y):
		var row: int = y * map.w
		for x in range(r.position.x, r.end.x):
			src_light[row + x] = 0.0
	for sc in _by_floor.get(z, []):
		_cast(sc[0], float(sc[1]))
	_static_light = src_light
	src_light = keep
	_floor_dirty[z] = false


## 0 open sky, 1 under a roof, 2 underground (no daylight at all).
func _indoor_val(c: Vector2i) -> int:
	if map.has_levels() and map.level_of(c) < 0:
		return 2
	return 1 if map.indoors(c) else 0


func _lum_at(c: Vector2i) -> float:
	var lum := float(Content.terrain.get(map.ter_id(c), {}).get("light_emitted", 0))
	if map.has_furn(c):
		lum = max(lum, float(Content.furniture.get(map.furn_id(c), {}).get("light_emitted", 0)))
	return lum


## One tile changed (built, dug, bashed): its light, and the roof over the floors below it.
func rescan_cell(c: Vector2i) -> void:
	indoor_ver += 1
	if indoor.size() != map.w * map.h:
		rescan()
		return
	var b := c
	while b.x >= 0:
		indoor[map.idx(b)] = _indoor_val(b)
		b = map.shifted(b, -1) if map.has_levels() else Vector2i(-1, -1)
	for i in range(static_sources.size() - 1, -1, -1):
		if static_sources[i][0] == c:
			static_sources.remove_at(i)
	var z: int = map.level_of(c) if map.has_levels() else 0
	var fl: Array = _by_floor.get(z, [])
	var had := fl.size()
	for i in range(fl.size() - 1, -1, -1):
		if fl[i][0] == c:
			fl.remove_at(i)
	var lum := _lum_at(c)
	if lum > 0.0:
		static_sources.append([c, lum])
		fl.append([c, lum])
		_by_floor[z] = fl
	# a wall or door changed: the lamps on this floor that reach it shine
	# differently (only then is the floor's lamplight cast again: a crowd
	# smashing its way through a shop did that many times a second)
	var reach := lum > 0.0 or fl.size() != had   # (a lamp here put up or knocked out)
	if not reach:
		for sc in fl:
			var r: int = min(MAX_R, int(ceil(sqrt(float(sc[1])))))
			var d: Vector2i = (sc[0] - c).abs()
			if d.x <= r and d.y <= r:
				reach = true
				break
	if reach:
		_floor_dirty[z] = true
	_dirty = true


func mark_dirty() -> void:
	_dirty = true


## Sun and sky: ~100 at noon, a little moonlight at night.
func daylight() -> float:
	var h := Game.hour_of_day()
	var d := 1.5
	if h >= 7.0 and h < 19.0:
		d = 100.0
	elif h >= 5.0 and h < 7.0:
		d = lerp(1.5, 100.0, (h - 5.0) / 2.0)
	elif h >= 19.0 and h < 21.0:
		d = lerp(100.0, 1.5, (h - 19.0) / 2.0)
	if world.env != null and world.env.has_method("raining") and world.env.raining():
		d *= 0.7
	return d


func ambient_at(c: Vector2i) -> float:
	var d := daylight()
	if indoor.size() > 0 and indoor[map.idx(c)] == 2:
		return 0.0   # underground: no daylight
	if indoor.size() > 0 and indoor[map.idx(c)] == 1:
		d *= 0.35   # no windows modelled: indoors is darker
	return d


func light_at(c: Vector2i) -> float:
	if not map.in_bounds(c):
		return 0.0
	return ambient_at(c) + src_light[map.idx(c)]


## How far (tiles) a survivor's carried light makes things out ("dim"), 0 if
## none or it isn't on (only in the dark).
func carried_reach(s) -> float:
	if not s.alive or not (daylight() < 50.0 or ambient_at(s.cell()) < LIT):
		return 0.0
	var l := carried_lum(s) * 0.5
	if l <= 0.0:
		return 0.0
	return min(float(MAX_R), sqrt(l / DIM), ceil(sqrt(l)))


## Light a survivor carries: the brightest of their lights that is switched
## on (a lit lamp, a flashlight turned on; an item in its "on" form).
static func carried_lum(s) -> float:
	var best := 0.0
	for it in s.inventory + s.worn:
		best = max(best, item_lum(str(it.id)))
	# a cranial flashlight, a glowing mutation (enchantment LUMINATION)
	if s.get("ench_ver") != null and (not s.bionics.is_empty() or not s.mut_active.is_empty()):
		best = maxf(best, load("res://scripts/game/enchant.gd").add(s, "LUMINATION"))
		for m in s.mut_active:
			best = maxf(best, float(load("res://scripts/game/mutations.gd").cfg().get("glow", {}).get(str(m), 0.0)))
	return best


static func item_lum(id: String) -> float:
	for f in Content.as_array(Content.item(id).get("flags", [])):
		var fs := str(f)
		if fs.begins_with("LIGHT_") and fs.substr(6).is_valid_int():
			return float(fs.substr(6))
	return 0.0


## How bright an item would be once switched on (its own light if it's on
## already; 0 with flat batteries or an empty lamp).
static func item_lum_on(it: Dictionary) -> float:
	var l := item_lum(it.id)
	if l > 0.0:
		return l
	var ua = Content.item(it.id).get("use_action", null)
	if typeof(ua) == TYPE_ARRAY and ua.size() > 0:
		ua = ua[0]
	if typeof(ua) == TYPE_DICTIONARY and str(ua.get("type", "")) == "transform":
		var tgt := str(ua.get("target", ""))
		var need_charges: bool = ua.has("need_charges")
		if need_charges and (int(it.get("loaded", 0)) if it.has("loaded") else int(it.get("n", 0))) <= 0:
			return 0.0   # (flat batteries, an empty lamp)
		return item_lum(tgt)
	return 0.0


## Recompute and redraw right away (after loading, while still paused).
func update_now() -> void:
	_dirty = false
	_t = 0.5
	_recompute()
	queue_redraw()


var _key_t := 0.0
var _state_key := ""
var _since := 1.0   # seconds since the light was last worked out


func tick(dt: float) -> void:
	_t -= dt
	_key_t -= dt
	_since += dt
	# (a crowd smashing doors and windows: light worked out again at most
	# about 7 times a second, not every tick)
	if _dirty and _since < 0.15:
		return
	if _key_t > 0.0 and _t > 0.0 and not _dirty:
		return
	_key_t = 0.1
	# someone carrying a light stepped onto another tile: light follows now
	var dark := daylight() < 50.0
	var key := ""
	for sv in world.survivors:
		if sv.alive and (dark or ambient_at(sv.cell()) < LIT) and carried_lum(sv) > 0.0:
			var c: Vector2i = sv.cell()
			key += "%d,%d;" % [c.x, c.y]
	if world.get("vehicles") != null:
		for vh in world.vehicles:
			if vh.powered:
				for l in VSys.lights(vh):
					key += "v%d,%d,%d;" % [l[0].x, l[0].y, int(round(vh.facing * 6.0))]
	if key != _carry_key:
		_carry_key = key
		_dirty = true
	if _t > 0.0 and not _dirty:
		return
	# the regular look round: only redone if something it depends on changed
	# (the daylight, fires, the floor in view): on a big map it isn't cheap
	if not _dirty:
		var nfire := 0
		if world.fields != null:
			for k in world.fields.cells:
				if world.fields.cells[k].has("fd_fire"):
					nfire += k
		var sk := "%d|%d|%d|%.2f|%s" % [int(daylight() / 1.5), nfire, int(world.view_z) if "view_z" in world else 0, Settings.night_brightness, night_vision()]
		if sk == _state_key:
			_t = 0.5
			return
		_state_key = sk
	_t = 0.5
	_dirty = false
	_since = 0.0
	_recompute()
	queue_redraw()


func _recompute() -> void:
	if _static_light.size() != map.w * map.h:
		rescan()
	for z in _active_floors():
		if _floor_dirty.get(z, true):
			_cast_floor(z)
	src_light = _static_light.duplicate()
	var srcs: Array = []
	if world.fields != null:
		for k in world.fields.cells:
			var f: Dictionary = world.fields.cells[k]
			if f.has("fd_fire"):
				srcs.append([map.cell_of_idx(k), [20.0, 60.0, 160.0][clampi(int(f.fd_fire.i) - 1, 0, 2)]])
	for sc in srcs:
		_cast(sc[0], float(sc[1]))
	src_fixed = src_light.duplicate()
	# vehicle lights: headlights cast a cone ahead, the rest all round (like
	# carried lights, they move: with smooth line of sight they're drawn as
	# lights of their own)
	if world.get("vehicles") != null:
		for vh in world.vehicles:
			for l in VSys.lights(vh):
				if map.in_bounds(l[0]):
					if is_nan(float(l[2])):
						_cast(l[0], float(l[1]) * 0.5)
					else:
						_cast(l[0], float(l[1]), float(l[2]), float(l[3]))
	srcs = []
	var dark := daylight() < 50.0
	for s in world.survivors:
		var on: bool = dark or ambient_at(s.cell()) < LIT
		if on and s.alive:
			var l := carried_lum(s)
			if l > 0.0:
				srcs.append([s.cell(), l * 0.5])   # pointed ahead in BN; spread around here
	for sc in srcs:
		_cast(sc[0], float(sc[1]))
	version += 1
	_draw_level()


## The survivor under control sees with night vision in the dark here: the
## dark is lifted a lot and the view goes green.
var _nv := false


func night_vision() -> bool:
	var s = Game.controlled
	if s == null or not is_instance_valid(s) or not world.survivors.has(s) or Traits.night_range(s) <= 0.0:
		return false
	return src_light.size() == map.w * map.h and light_at(s.cell()) < LIT


## Darkness over the floor in view: alpha by how far below "dim" each tile is.
## Underground, with no sky, only lamps and fires light anything.
func _draw_level() -> void:
	var data := PackedByteArray()
	data.resize(map.lw * map.lh * 4)
	var day := daylight()
	var z: int = world.view_z if "view_z" in world else 0
	var o0: Vector2i = map.origin(z)
	var deep: bool = z < 0
	var cap: float = 0.88 if not deep else 0.8
	var bright: float = (1.0 - 0.8 * Settings.night_brightness) * 255.0
	_nv = night_vision()
	if _nv:
		bright *= 0.3
	var amb_out: float = 0.0 if deep else day
	var amb_in: float = 0.0 if deep else day * 0.35
	var trn: int = int(0.02 * 255)
	var tg: int = int(0.03 * 255)
	var tb: int = int(0.08 * 255)
	# (the tint is the same everywhere: set it once, then only alpha per tile)
	for k2 in range(0, data.size(), 4):
		data[k2] = trn
		data[k2 + 1] = tg
		data[k2 + 2] = tb
	var lw: int = map.lw
	var mw: int = map.w
	var k2 := 3
	for y in map.lh:
		var row: int = (o0.y + y) * mw + o0.x
		for k in range(row, row + lw):
			var l: float = (amb_in if indoor[k] == 1 else amb_out) + src_light[k]
			data[k2] = int(clamp(1.0 - l / 14.0, 0.0, cap) * bright)
			k2 += 4
	_img.set_data(map.lw, map.lh, false, Image.FORMAT_RGBA8, data)
	_tex.update(_img)
	_drawn_z = z
	queue_redraw()


var _drawn_z := 0


static var _rays := {}    # radius -> [[dx, dy, d2, PackedVector2Array of steps between]]
static var _opq_t := PackedByteArray()
static var _opq_f := PackedByteArray()


static func _ray_table(r: int) -> Array:
	if _rays.has(r):
		return _rays[r]
	var out: Array = []
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			var d2: int = dx * dx + dy * dy
			if d2 > r * r:
				continue
			var steps := PackedInt32Array()
			var n: int = max(abs(dx), abs(dy))
			if d2 > 1:
				for i in range(1, n):
					var q := Vector2i(Vector2.ZERO.lerp(Vector2(dx, dy), float(i) / n).round())
					steps.append(q.x)
					steps.append(q.y)
			out.append([dx, dy, d2, steps])
	_rays[r] = out
	return out


static func _opacity_tables() -> void:
	if _opq_t.size() == Content.ter_list.size() and _opq_f.size() == Content.furn_list.size():
		return
	_opq_t.resize(Content.ter_list.size())
	for i in Content.ter_list.size():
		_opq_t[i] = 0 if Content.ter_info[i].transparent else 1
	_opq_f.resize(Content.furn_list.size())
	for i in Content.furn_list.size():
		_opq_f[i] = 0 if (i == 0 or Content.furn_info[i].transparent) else 1


## Light from a source: lum / distance², blocked by anything opaque between
## (precomputed rays; tables instead of per-tile lookups).
func _cast(c: Vector2i, lum: float, ang: float = NAN, half: float = PI) -> void:
	_opacity_tables()
	var r: int = min(MAX_R, int(ceil(sqrt(lum / 1.0))))
	var W: int = map.w
	var H: int = map.h
	var ter: PackedInt32Array = map.ter
	var furn: PackedInt32Array = map.furn
	for e in _ray_table(r):
		var px: int = c.x + e[0]
		var py: int = c.y + e[1]
		if px < 0 or py < 0 or px >= W or py >= H:
			continue
		if not is_nan(ang) and (e[0] != 0 or e[1] != 0) and absf(angle_difference(ang, atan2(float(e[1]), float(e[0])))) > half:
			continue
		var steps: PackedInt32Array = e[3]
		var ok := true
		var j := 0
		while j < steps.size():
			var k: int = (c.y + steps[j + 1]) * W + c.x + steps[j]
			if _opq_t[ter[k]] == 1 or (furn[k] != 0 and _opq_f[furn[k]] == 1):
				ok = false
				break
			j += 2
		if ok:
			src_light[py * W + px] += lum / max(1.0, float(e[2]))


func _clear(a: Vector2i, b: Vector2i) -> bool:
	var n: int = max(abs(b.x - a.x), abs(b.y - a.y))
	for i in range(1, n):
		var p := Vector2i(Vector2(a).lerp(Vector2(b), float(i) / n).round())
		if not map.transparent(p):
			return false
	return true


func _draw() -> void:
	var _p0 := Prof.t()
	_prof_draw()
	Prof.add("draw: lighting", _p0)


func _prof_draw() -> void:
	if _tex != null:
		draw_texture_rect(_tex, Rect2(Vector2(map.origin(_drawn_z) * map.T), Vector2(map.lw, map.lh) * map.T), false)
		if _nv:
			draw_rect(Rect2(Vector2(map.origin(_drawn_z) * map.T), Vector2(map.lw, map.lh) * map.T), Color(0.1, 0.85, 0.2, 0.16))
