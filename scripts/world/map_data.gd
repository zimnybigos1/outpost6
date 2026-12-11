## The base map: terrain and furniture on a grid, items per tile, and the
## pathfinding grids used by survivors and zombies.
##
## Z-levels: every floor of a map is a lw x lh block of the same big grid,
## laid out side by side with solid "void" between them. A cell (Vector2i)
## so names a floor too, and everything that works on cells (items, jobs,
## paths, saves) works on every floor. Stairs link a cell on one floor to one
## on the next; paths between floors go through them. Ground level (z 0) is
## always the block at (0, 0), so a single-floor map is just that block.
extends RefCounted

const Supplies = preload("res://scripts/game/supplies.gd")
const Prof = preload("res://scripts/core/prof.gd")

signal cell_changed(c: Vector2i)

var w := 0
var h := 0
var T := 20
# z-levels
const NO_Z := -99
var lw := 0              # one floor's size
var lh := 0
var zmin := 0
var zmax := 0
var stride := Vector2i.ZERO   # a floor's block, void included
var cols := 1
var _slot_of := {}       # z -> block number
var _z_of_slot: Array = []
var void_t := 0          # terrain index of the void
var stairs := {}         # cell index -> true: tiles with GOES_UP / GOES_DOWN, and lift floors
var _links := {}         # stair cell index -> Array of cell indices it leads to
## Gutter downspouts (CBN t_gutter_downspout, CLIMBABLE on a roof):
## people can climb between the spout and the ground under it, both ways
## (monsters can't). cell index -> the cell index at the other end.
var _spouts := {}
var spouts_at := {}      # downspout tiles
var _graph_ver := 0      # goes up when the stair links or the walkable areas change
var prof_lv := {}        # (tests) where _path_levels' time goes
var _lvg := {}           # _path_levels' graph of stair links, kept while _graph_ver holds
var _links_dirty := true
var _dirty_levels := {}  # z -> true: regions to rebuild
var ter := PackedInt32Array()
var furn := PackedInt32Array()
var items := {}          # cell index -> Array of item instances
var reserved := {}       # "idx|item_id" -> count reserved by jobs
var bash_hp := {}        # cell index -> remaining hp of the obstacle being bashed
var restricted := {}     # cell index -> true (Orders: restricted zone)
var notes := {}          # cell index -> text: what a sign says, a working console's message
var astar_s: AStarGrid2D # survivors: doors are passable
var astar_z: AStarGrid2D # zombies: only open ground
var astar_zb: AStarGrid2D # zombies: bashable obstacles are expensive but passable
var _batch := false
var trace_on := false   # debug: remember which mapgen symbol made each tile
var trace := {}         # cell index -> "mapgen 'symbol' → terrain"
var _region := PackedInt32Array()   # survivor-walkable areas (restricted tiles excluded)
var _region_dirty := true
var furn_ver := 0        # goes up whenever furniture changes (the power grid rescans)
var furn_dirty := {}     # map index -> true: furniture changed since the grid last looked
var _free_cache := {}    # item id -> total free count (cleared when items or reservations change)


func setup(width: int, height: int, tile_px: int, z_lo: int = 0, z_hi: int = 0) -> void:
	lw = width
	lh = height
	zmin = min(z_lo, 0)
	zmax = max(z_hi, 0)
	T = tile_px
	var n := zmax - zmin + 1
	# block order: ground first, then up and down alternately
	_slot_of = {}
	_z_of_slot = []
	var order: Array = [0]
	for k in range(1, 40):
		if k <= zmax:
			order.append(k)
		if -k >= zmin:
			order.append(-k)
	for z in order:
		_slot_of[z] = _z_of_slot.size()
		_z_of_slot.append(z)
	if n == 1:
		stride = Vector2i(lw, lh)
		cols = 1
		w = lw
		h = lh
	else:
		stride = Vector2i(_up16(lw + 8), _up16(lh + 8))
		cols = int(ceil(sqrt(float(n))))
		w = stride.x * cols
		h = stride.y * int(ceil(float(n) / cols))
	ter.resize(w * h)
	furn.resize(w * h)
	void_t = Content.tidx("t_o6_void")
	ter.fill(Content.tidx("t_dirt"))
	furn.fill(0)
	if n > 1:
		ter.fill(void_t)
		var by_z := {}
		for z in levels():
			by_z[z] = Content.tidx("t_dirt" if z == 0 else ("t_rock" if z < 0 else "t_open_air"))
		for z in levels():
			var o := origin(z)
			var t: int = by_z[z]
			for y in lh:
				var row := (o.y + y) * w + o.x
				for x in lw:
					ter[row + x] = t
	stairs.clear()
	_links.clear()
	_links_dirty = true
	astar_s = _new_grid(AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES)
	astar_z = _new_grid(AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES)
	astar_zb = _new_grid(AStarGrid2D.DIAGONAL_MODE_NEVER)


static func _up16(v: int) -> int:
	return (v + 15) / 16 * 16


# ------------------------------------------------------------------ levels

func has_levels() -> bool:
	return zmax > zmin


## Every floor, lowest first.
func levels() -> Array:
	return range(zmin, zmax + 1)


## Top-left cell of floor z.
func origin(z: int) -> Vector2i:
	var k: int = _slot_of.get(z, 0)
	return Vector2i((k % cols) * stride.x, (k / cols) * stride.y)


## The floor a cell is on (NO_Z in the void between floors).
func level_of(c: Vector2i) -> int:
	if stride.x <= 0 or c.x < 0 or c.y < 0:
		return NO_Z
	var bx := c.x / stride.x
	var by := c.y / stride.y
	if bx >= cols:
		return NO_Z
	var k := by * cols + bx
	if k >= _z_of_slot.size():
		return NO_Z
	if c.x - bx * stride.x >= lw or c.y - by * stride.y >= lh:
		return NO_Z
	return _z_of_slot[k]


## Position within its floor.
func local(c: Vector2i) -> Vector2i:
	if stride.x <= 0:
		return c
	return Vector2i(c.x % stride.x, c.y % stride.y)


## The cell at this position on floor z.
func at(lc: Vector2i, z: int) -> Vector2i:
	return origin(z) + lc


func level_rect(z: int) -> Rect2i:
	return Rect2i(origin(z), Vector2i(lw, lh))


## The same spot dz floors up (+) or down (-); (-1, -1) if there's no such floor.
func shifted(c: Vector2i, dz: int) -> Vector2i:
	var z := level_of(c)
	if z == NO_Z or z + dz < zmin or z + dz > zmax:
		return Vector2i(-1, -1)
	return c - origin(z) + origin(z + dz)


func same_level(a: Vector2i, b: Vector2i) -> bool:
	return level_of(a) == level_of(b)


## Pixel offset that moves something on floor `from_z` onto floor `to_z`'s block.
func level_shift_px(from_z: int, to_z: int) -> Vector2:
	return Vector2(origin(to_z) - origin(from_z)) * T


## A world pixel position moved onto floor to_z's block (same spot on that floor).
func shifted_px(pos: Vector2, to_z: int) -> Vector2:
	var z := level_of(Vector2i(floori(pos.x / T), floori(pos.y / T)))
	if z == NO_Z:
		return pos
	return pos + level_shift_px(z, to_z)


func no_floor(c: Vector2i) -> bool:
	return in_bounds(c) and ti(c).flags.has("NO_FLOOR")


## Where something dropped into open air ends up: the first floor below.
func landing(c: Vector2i) -> Vector2i:
	var n := 0
	while no_floor(c) and n < 20:
		var b := shifted(c, -1)
		if b.x < 0:
			break
		c = b
		n += 1
	return c


## Does this tile have sky above it (no floor or roof over it)?
func open_sky(c: Vector2i) -> bool:
	var z := level_of(c)
	if not has_levels():
		return ti(c).roof == ""
	if z < 0:
		return false
	var a := shifted(c, 1)
	while a.x >= 0:
		if not no_floor(a):
			return false
		a = shifted(a, 1)
	return true


## Under a roof or a floor (or underground): out of the rain and the sun.
func indoors(c: Vector2i) -> bool:
	if not in_bounds(c):
		return false
	if not has_levels():
		return ti(c).roof != ""
	return not open_sky(c)


# ------------------------------------------------------------------ stairs

## (Deep water's GOES_UP / GOES_DOWN are CBN's swimming up and down, which
## isn't in the game: they're not stairs. An oil platform's sea counted as
## 28,000 stairs, and linking them hung the game.)
func goes_up(c: Vector2i) -> bool:
	if not in_bounds(c):
		return false
	var f: Dictionary = ti(c).flags
	return (f.has("GOES_UP") and not f.has("DEEP_WATER")) or _spout_dir(c) > 0


func goes_down(c: Vector2i) -> bool:
	if not in_bounds(c):
		return false
	var f: Dictionary = ti(c).flags
	return (f.has("GOES_DOWN") and not f.has("DEEP_WATER")) or _spout_dir(c) < 0


## A downspout up (1) or down (-1) from here, else 0.
func _spout_dir(c: Vector2i) -> int:
	if _links_dirty:
		_rebuild_links()
	var j = _spouts.get(idx(c))
	if j == null:
		return 0
	return 1 if level_of(cell_of_idx(j)) > level_of(c) else -1


## Climbing a downspout between these two cells (it takes a while)?
func spout_climb(a: Vector2i, b: Vector2i) -> bool:
	return in_bounds(a) and in_bounds(b) and int(_spouts.get(idx(a), -1)) == idx(b)


func is_spout(c: Vector2i) -> bool:
	return in_bounds(c) and str(ter_id(c)).contains("downspout")


## A lift floor (CBN t_elevator): it takes you to the lift on another floor.
func is_lift(c: Vector2i) -> bool:
	return in_bounds(c) and ter_id(c) == "t_elevator"


## Where taking the stairs here leads ((-1, -1) if nowhere): the nearest
## stairs going the other way on the next floor, as in CBN, or the spot right
## above/below if there's floor to stand on. A lift: the floor `dz` away
## that has one (0 = the nearest).
func stair_target(c: Vector2i, dz: int = 0) -> Vector2i:
	if _links_dirty:
		_rebuild_links()
	var i := idx(c)
	if _spouts.has(i) and (dz == 0 or sign(level_of(cell_of_idx(_spouts[i])) - level_of(c)) == sign(dz)):
		return cell_of_idx(_spouts[i])
	if not _links.has(i):
		return Vector2i(-1, -1)
	var best := Vector2i(-1, -1)
	var bd := 999
	for j in _links[i]:
		var t := cell_of_idx(j)
		var d: int = level_of(t) - level_of(c)
		if dz != 0 and sign(d) != sign(dz):
			continue
		if abs(d) < bd:
			bd = abs(d)
			best = t
	return best


## Floors a lift here goes to.
func lift_floors(c: Vector2i) -> Array:
	if _links_dirty:
		_rebuild_links()
	var out: Array = []
	for j in _links.get(idx(c), []):
		out.append(level_of(cell_of_idx(j)))
	out.sort()
	return out


func _note_stairs(c: Vector2i) -> void:
	var i := idx(c)
	var sp: bool = is_spout(c)
	if _spouts.has(i):
		_links_dirty = true   # (the ground under a spout changed)
	if sp != spouts_at.has(i):
		if sp:
			spouts_at[i] = true
		else:
			spouts_at.erase(i)
		_links_dirty = true
	var f: Dictionary = ti(c).flags
	var on: bool = ((f.has("GOES_UP") or f.has("GOES_DOWN")) and not f.has("DEEP_WATER")) or is_lift(c)
	if on != stairs.has(i):
		if on:
			stairs[i] = true
		else:
			stairs.erase(i)
		_links_dirty = true
	elif on:
		_links_dirty = true


func _rebuild_links() -> void:
	_graph_ver += 1
	_links_dirty = false
	_links.clear()
	_spouts.clear()
	if not has_levels():
		return
	for si in spouts_at:
		var sc := cell_of_idx(si)
		var below := shifted(sc, -1)
		if below.x < 0:
			continue
		# (it runs down the wall: the ground beside the wall, if the spot
		# right under it is the wall itself)
		var to := Vector2i(-1, -1)
		for d in [Vector2i.ZERO, Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 0), Vector2i(-1, 0), Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1)]:
			var n: Vector2i = below + d
			if in_bounds(n) and same_level(n, below) and move_cost(n) > 0 and not _spouts.has(idx(n)) and open_sky(n):
				to = n
				break
		if to.x >= 0:
			_spouts[si] = idx(to)
			_spouts[idx(to)] = si
	var lift_ok := {}   # floor -> a working lift control on it
	for z in levels():
		lift_ok[z] = false
	var ctl := Content.tidx("t_elevator_control")
	if ctl >= 0:
		for i in stairs:
			var c0 := cell_of_idx(i)
			if is_lift(c0):
				for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(2, 0), Vector2i(-2, 0), Vector2i(0, 2), Vector2i(0, -2)]:
					var n: Vector2i = c0 + d
					if in_bounds(n) and ter[idx(n)] == ctl:
						lift_ok[level_of(c0)] = true
	# stairs by floor and 16-tile square, to find the nearest without going
	# through every stair on the map for each
	var buckets := {}
	for j in stairs:
		var oc := cell_of_idx(j)
		var ol := local(oc)
		var bk := Vector3i(level_of(oc), ol.x >> 4, ol.y >> 4)
		if not buckets.has(bk):
			buckets[bk] = []
		buckets[bk].append(j)
	for i in stairs:
		var c := cell_of_idx(i)
		if is_lift(c):
			# the lift at the same spot on every other floor that has one working
			if not lift_ok.get(level_of(c), false):
				continue
			for z in levels():
				if z == level_of(c) or not lift_ok.get(z, false):
					continue
				var o := at(local(c), z)
				if is_lift(o):
					if not _links.has(i):
						_links[i] = []
					_links[i].append(idx(o))
			continue
		# (a ladder that goes both ways, t_ladder_up_down, links up and down)
		for up in ([true] if goes_up(c) else []) + ([false] if goes_down(c) else []):
			var dz := 1 if up else -1
			var spot := shifted(c, dz)
			if spot.x < 0:
				continue
			# the nearest stairs back on the next floor (within 12 tiles)
			var best := -1
			var bd := 145
			var lc := local(c)
			var sz: int = level_of(spot)
			for by in range((lc.y >> 4) - 1, (lc.y >> 4) + 2):
				for bx in range((lc.x >> 4) - 1, (lc.x >> 4) + 2):
					for j in buckets.get(Vector3i(sz, bx, by), []):
						var o := cell_of_idx(j)
						if (up and not goes_down(o)) or (not up and not goes_up(o)):
							continue
						var d := local(o) - lc
						var d2 := d.x * d.x + d.y * d.y
						if d2 < bd:
							bd = d2
							best = j
			var to := best if best >= 0 else (idx(spot) if move_cost(spot) > 0 else -1)
			if to >= 0:
				if not _links.has(i):
					_links[i] = []
				_links[i].append(to)


## Every stair link: [[from cell, to cell]]; lifts too unless lifts = false.
func stair_links(lifts: bool = true) -> Array:
	if _links_dirty:
		_rebuild_links()
	var out: Array = []
	var lt := Content.tidx("t_elevator")
	for i in _links:
		if not lifts and ter[i] == lt:
			continue
		for j in _links[i]:
			out.append([cell_of_idx(i), cell_of_idx(j)])
	if lifts:   # (people's graph: they can climb downspouts too)
		for i in _spouts:
			out.append([cell_of_idx(i), cell_of_idx(_spouts[i])])
	return out


func _new_grid(mode: int) -> AStarGrid2D:
	var g := AStarGrid2D.new()
	g.region = Rect2i(0, 0, w, h)
	g.cell_size = Vector2(1, 1)
	g.diagonal_mode = mode as AStarGrid2D.DiagonalMode
	g.default_compute_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	g.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	g.update()
	return g


func begin_batch() -> void:
	_batch = true


func end_batch() -> void:
	_batch = false
	_vg_open = PackedByteArray()
	_vs = PackedByteArray()
	_region_dirty = true
	_dirty_levels.clear()
	stairs.clear()
	spouts_at.clear()
	var spout_t := Content.tidx("t_gutter_downspout")
	var all := Rect2i(0, 0, w, h)
	for g in [astar_s, astar_z, astar_zb]:
		g.fill_solid_region(all, true)
		g.fill_weight_scale_region(all, 1.0)
	_batch_fast = true
	var rects: Array = [all] if not has_levels() else levels().map(func(z): return level_rect(z))
	var lift_t := Content.tidx("t_elevator")
	for r in rects:
		for y in range(r.position.y, r.end.y):
			for x in range(r.position.x, r.end.x):
				var c := Vector2i(x, y)
				_update_paths(c)
				var f: Dictionary = Content.ter_info[ter[y * w + x]].flags
				if ((f.has("GOES_UP") or f.has("GOES_DOWN")) and not f.has("DEEP_WATER")) or ter[y * w + x] == lift_t:
					stairs[y * w + x] = true
				if ter[y * w + x] == spout_t and spout_t >= 0:
					spouts_at[y * w + x] = true
	_batch_fast = false
	_links_dirty = true


func in_bounds(c: Vector2i) -> bool:
	return c.x >= 0 and c.y >= 0 and c.x < w and c.y < h


func idx(c: Vector2i) -> int:
	return c.y * w + c.x


func cell_of_idx(i: int) -> Vector2i:
	return Vector2i(i % w, i / w)


func cell_at(px: Vector2) -> Vector2i:
	return Vector2i(floori(px.x / T), floori(px.y / T))


func center(c: Vector2i) -> Vector2:
	return Vector2((c.x + 0.5) * T, (c.y + 0.5) * T)


# ------------------------------------------------------- terrain / furniture

func ti(c: Vector2i) -> Dictionary:
	return Content.ter_info[ter[idx(c)]]


func fi(c: Vector2i) -> Dictionary:
	return Content.furn_info[furn[idx(c)]]


func ter_id(c: Vector2i) -> String:
	return Content.ter_list[ter[idx(c)]]


func furn_id(c: Vector2i) -> String:
	return Content.furn_list[furn[idx(c)]]


func has_furn(c: Vector2i) -> bool:
	return furn[idx(c)] != 0


func set_ter(c: Vector2i, id: String) -> void:
	if not in_bounds(c):
		return
	if id == "t_null" or id == "":
		id = "t_dirt"
	var i := Content.tidx(id)
	if i < 0:
		Content.warn("terrain missing: " + id)
		return
	ter[idx(c)] = i
	_changed(c)
	# CBN: a floor puts its roof on the open air above it
	if has_levels() and not _batch:
		var roof: String = Content.ter_info[i].roof
		if roof != "" and roof != "t_null" and not Content.ter_info[max(0, Content.tidx(roof))].flags.has("Z_TRANSPARENT"):
			var a := shifted(c, 1)
			if a.x >= 0 and no_floor(a) and Content.tidx(roof) >= 0:
				set_ter(a, roof)


func set_furn(c: Vector2i, id: String) -> void:
	if not in_bounds(c):
		return
	var i := 0
	if id != "" and id != "f_null":
		i = Content.fidx(id)
		if i < 0:
			Content.warn("furniture missing: " + id)
			return
	var had_tank: bool = furn[idx(c)] != 0 and Supplies.tank_ml(self, c) > 0.0
	furn[idx(c)] = i
	furn_ver += 1
	if furn_dirty.size() < 4096:
		furn_dirty[idx(c)] = true
	_free_cache.clear()   # a crate opened or sealed changes what's free
	_changed(c)
	if had_tank and Supplies.tank_ml(self, c) <= 0.0 and items.has(idx(c)):
		# the tank is gone: what was in it goes into containers nearby (or is lost)
		var arr: Array = items[idx(c)]
		for it in arr.duplicate():
			if Supplies.is_liquid(it.id) and not it.has("liquid"):
				arr.erase(it)
				var left: int = Supplies.fill(arr, it.id, int(it.n), float(it.get("age", 0.0)))
				if left > 0:
					var pk := Vector3i(c.x, c.y, 0)
					if not _pending_spill.has(pk):
						_pending_spill[pk] = {}
					_pending_spill[pk][it.id] = int(_pending_spill[pk].get(it.id, 0)) + left
					if not _settle_queued:
						_settle_queued = true
						call_deferred("_settle_spills")
		if arr.is_empty():
			items.erase(idx(c))


func _changed(c: Vector2i) -> void:
	veh_grid_ver += 1
	bash_hp.erase(idx(c))
	if _vs.size() == w * h and in_bounds(c):
		_vs[idx(c)] = _vs_at(idx(c))
	if _vg_open.size() == w * h and in_bounds(c):
		var o: int = _vg_open_at(idx(c))
		if o != _vg_open[idx(c)]:
			_vg_open[idx(c)] = o
			_vg_log.append(c)
			if _vg_log.size() > 4000:
				_vg_open = PackedByteArray()   # (lots changed: start over)
	if _batch:
		return
	# the walkable areas are only relabelled when walkability changed (a
	# door opening or closing doesn't: people go through doors) - on a big
	# map relabelling a floor takes a while
	var ci: int = idx(c)
	if _region.size() == w * h and not _region_dirty and _region[ci] != -2:
		var now_pass: bool = _pass_info(c)[0] and not restricted.has(ci)
		if now_pass != (_region[ci] >= 0):
			# a wall broken through: join the areas round it rather than
			# relabel the floor (that took ~100 ms on a big lab floor, every
			# wall the zombies broke); a wall put up may split one: relabel
			if now_pass:
				if not _open_cell(c):
					_mark_region(c)
			elif not _close_cell(c):
				_mark_region(c)
	else:
		_mark_region(c)
	_update_paths(c)
	_note_stairs(c)
	if has_levels():
		# a stair's landing may have opened up or closed
		var up: Vector2i = shifted(c, 1)
		var dn: Vector2i = shifted(c, -1)
		if stairs.has(ci) or (up.x >= 0 and stairs.has(idx(up))) or (dn.x >= 0 and stairs.has(idx(dn))):
			_links_dirty = true
	cell_changed.emit(c)


## Floor-plan merges: area label -> the label it was joined to (a wall
## broken through), until the floor is next labelled from scratch.
var _merge := {}


func _mroot(r: int) -> int:
	var a := r
	while _merge.has(a):
		a = _merge[a]
	if a != r:
		_merge[r] = a   # (shortcut)
	return a


## A tile that just stopped being walkable (rubble, a barricade, furniture
## knocked over): if the tiles round it still meet close by, nothing is
## split and the floor needn't be labelled again. False if they might not.
func _close_cell(c: Vector2i) -> bool:
	prof_lv["close"] = int(prof_lv.get("close", 0)) + 1
	var lc := level_of(c) if has_levels() else 0
	var ns: Array = []
	for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		var nb: Vector2i = c + d
		if in_bounds(nb) and (not has_levels() or level_of(nb) == lc) and _region[idx(nb)] >= 0:
			ns.append(nb)
	var ci := idx(c)
	if ns.size() <= 1:
		_region[ci] = -1
		return true
	# a short search from one neighbour for the others
	var want := {}
	for k in range(1, ns.size()):
		want[idx(ns[k])] = true
	var seen := {idx(ns[0]): true, ci: true}
	var q: Array = [ns[0]]
	var qi := 0
	while qi < q.size() and qi < 600 and not want.is_empty():
		var p: Vector2i = q[qi]
		qi += 1
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var nb: Vector2i = p + d
			if not in_bounds(nb) or (has_levels() and level_of(nb) != lc):
				continue
			var ni := idx(nb)
			if seen.has(ni) or _region[ni] < 0:
				continue
			seen[ni] = true
			want.erase(ni)
			q.append(nb)
	if not want.is_empty():
		prof_lv["close_split"] = int(prof_lv.get("close_split", 0)) + 1
		return false
	_region[ci] = -1
	return true


## A tile that just became walkable: it joins the areas next to it.
## False if it has none (labelled the slow way then).
func _open_cell(c: Vector2i) -> bool:
	var labels: Array = []
	var lc := level_of(c) if has_levels() else 0
	for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		var nb: Vector2i = c + d
		if not in_bounds(nb) or (has_levels() and level_of(nb) != lc):
			continue
		var r: int = _region[idx(nb)]
		if r >= 0:
			r = _mroot(r)
			if not r in labels:
				labels.append(r)
	if labels.is_empty():
		return false
	var keep: int = labels.min()
	_region[idx(c)] = keep
	var joined := false
	for r in labels:
		if r != keep:
			_merge[r] = keep
			joined = true
	if joined:
		_graph_ver += 1   # (the stair graph keeps each stair's area)
		if has_levels():
			_join_regions()
		else:
			_alias.clear()
	return true


func _mark_region(c: Vector2i) -> void:
	if has_levels():
		_dirty_levels[level_of(c)] = true
	else:
		_region_dirty = true


## Vehicles on the map (Vehicle.update_cells): tile index -> vehicle over
## it, and those where it blocks the way (doors, windshields, boards).
var veh_cells := {}
var veh_block := {}
var veh_door := {}   # (blocked tiles that are closed doors: survivors open them)
var veh_opaque := {} # tiles a vehicle's boards, curtains or opaque doors hide
var pump_fuel := {}  # idx -> {fuel, ml}: gas pumps that still hold fuel
var sight_from_veh = null   # (looking out from this vehicle: its own boards don't block)


func move_cost(c: Vector2i) -> int:
	if not veh_cells.is_empty():
		var vi := idx(c)
		if veh_block.has(vi):
			return 0
		if veh_cells.has(vi):
			var mc0 := move_cost_raw(c)
			return mc0 + 2 if mc0 > 0 else 0
	return move_cost_raw(c)


## Paths for vehicles: a tile is open if a vehicle `width` tiles wide
## centred on it (lo tiles one side, hi the other) has open ground (no
## walls, trees or furniture; bushes are fine, it flattens them). Built when
## asked for, again after the map changes (at most every few seconds unless
## `fresh`).
var veh_grid_ver := 0
var _vgrids := {}   # width -> [grid, version, built at (ms)]


func vehicle_grid(width: int, _fresh: bool = false) -> AStarGrid2D:
	width = clampi(width, 1, 6)
	if _vg_open.size() != w * h:
		_vg_build_open()
	var e = _vgrids.get(width)
	if e == null:
		e = _vg_full(width)
		_vgrids[width] = e
	elif int(e[1]) < _vg_log.size():
		# what changed since: only the cells around it
		for k in range(int(e[1]), _vg_log.size()):
			_vg_patch(e, width, _vg_log[k])
		e[1] = _vg_log.size()
	return e[0]


## Open ground for vehicles (no furniture, a floor, or something they ram
## flat), kept up to date tile by tile.
var _vg_open := PackedByteArray()
var _vg_log: Array = []   # cells changed since the grids were built


func _vg_open_at(i: int) -> int:
	if furn[i] != 0:
		return 0
	var t: Dictionary = Content.ter_info[ter[i]]
	if t.flags.has("RAMMABLE"):
		return 1
	return 1 if t.move_cost > 0 and not t.flags.has("NO_FLOOR") else 0


func _vg_build_open() -> void:
	_vg_open.resize(w * h)
	var cache := {}
	for i in w * h:
		if furn[i] != 0:
			_vg_open[i] = 0
			continue
		var tv = cache.get(ter[i])
		if tv == null:
			tv = _vg_open_at(i)
			cache[ter[i]] = tv
		_vg_open[i] = tv
	_vgrids.clear()
	_vg_log.clear()


## A width's grid from scratch: erosion by sliding counts (O(cells)).
func _vg_full(width: int) -> Array:
	var lo: int = (width - 1) / 2
	var hi: int = width - 1 - lo
	var g: AStarGrid2D = _new_grid(AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES)
	var rows := PackedByteArray()
	rows.resize(w * h)
	# rows: open if the run of open cells covers [x - lo, x + hi]
	for y in h:
		var run := 0
		var base := y * w
		var runs := PackedInt32Array()
		runs.resize(w)
		for x in w:
			run = run + 1 if _vg_open[base + x] == 1 else 0
			runs[x] = run
		for x in w:
			var r: int = x + hi
			rows[base + x] = 1 if r < w and x - lo >= 0 and runs[r] >= width else 0
	g.fill_solid_region(Rect2i(0, 0, w, h), false)
	for x in w:
		var run := 0
		var runs := PackedInt32Array()
		runs.resize(h)
		for y in h:
			run = run + 1 if rows[y * w + x] == 1 else 0
			runs[y] = run
		for y in h:
			var r: int = y + hi
			if not (r < h and y - lo >= 0 and runs[r] >= width):
				g.set_point_solid(Vector2i(x, y), true)
	return [g, _vg_log.size(), rows]


## One changed cell: its row windows, then the columns through them.
func _vg_patch(e: Array, width: int, c: Vector2i) -> void:
	var lo: int = (width - 1) / 2
	var hi: int = width - 1 - lo
	var rows: PackedByteArray = e[2]
	for x in range(c.x - hi, c.x + lo + 1):
		if x < 0 or x >= w:
			continue
		var ok := 1
		for dx in range(-lo, hi + 1):
			var xx: int = x + dx
			if xx < 0 or xx >= w or _vg_open[c.y * w + xx] == 0:
				ok = 0
				break
		rows[c.y * w + x] = ok
	for x in range(c.x - hi, c.x + lo + 1):
		if x < 0 or x >= w:
			continue
		for y in range(c.y - hi, c.y + lo + 1):
			if y < 0 or y >= h:
				continue
			var ok2 := 1
			for dy in range(-lo, hi + 1):
				var yy: int = y + dy
				if yy < 0 or yy >= h or rows[yy * w + x] == 0:
					ok2 = 0
					break
			e[0].set_point_solid(Vector2i(x, y), ok2 == 0)
	e[2] = rows


## A vehicle came onto or off a tile: paths there change (regions don't:
## vehicles come and go).
func veh_cell_changed(c: Vector2i) -> void:
	if in_bounds(c):
		_update_paths_full(c)


## Terrain and furniture only (vehicles aside).
func move_cost_raw(c: Vector2i) -> int:
	var t: Dictionary = ti(c)
	var tc: int = t.move_cost
	if tc <= 0 or t.flags.has("NO_FLOOR"):
		return 0   # open air: you'd fall
	var fm: int = fi(c).get("move_mod", 0)
	if fm < 0:
		return 0
	return tc + fm


## Closed door a survivor can open by walking into it.
func is_door(c: Vector2i) -> bool:
	return ti(c).open != ""


var _door_cache: Array = []
var _door_cache_at := -1.0


## Cell indices of the map's closed doors (a scan, kept for a few seconds).
func door_cells() -> Array:
	var now := Time.get_ticks_msec() / 1000.0
	if _door_cache_at >= 0.0 and now - _door_cache_at < 3.0:
		return _door_cache
	var doorish := {}
	for k in Content.ter_info.size():
		if str(Content.ter_info[k].open) != "":
			doorish[k] = true
	_door_cache = []
	for i in ter.size():
		if doorish.has(ter[i]):
			_door_cache.append(i)
	_door_cache_at = now
	return _door_cache


func is_open_door(c: Vector2i) -> bool:
	return ti(c).close != ""


## Survivors walk through closed doors (they open them) and climb over
## fences and low barricades (slowly), as in CBN; zombies can't.
func passable_s(c: Vector2i) -> bool:
	if not in_bounds(c):
		return false
	if move_cost(c) > 0:
		return true
	if not veh_door.is_empty() and veh_door.has(idx(c)):
		return move_cost_raw(c) > 0
	if not veh_block.is_empty() and veh_block.has(idx(c)):
		return false
	return (is_door(c) and fi(c).get("move_mod", 0) >= 0) or climbable(c)


## Bushes: solid on foot, but a vehicle drives them flat (Content marks
## them RAMMABLE).
## What a tile is to a moving vehicle: 0 open, 1 solid (walls, trees,
## furniture in the way), 2 solid but it drives it flat (bushes). Kept up
## to date tile by tile: vehicles check it constantly.
var _vs := PackedByteArray()


func veh_solid(i: int) -> int:
	if _vs.size() != w * h:
		_vs_build()
	return _vs[i]


func _vs_at(i: int) -> int:
	var c := cell_of_idx(i)
	var mc := move_cost_raw(c)
	if mc <= 0:
		return 2 if rammable(c) else 1
	# CBN's vehicle::part_collision: a vehicle hits anything bashable on a
	# tile that isn't flat floor (move cost 2): fences, railings, guard rails,
	# young trees, underbrush, machinery, furniture. Not what CBN lets you
	# drive over: NOCOLLIDE, TINY, FLAT (and VEH_TREAT_AS_BASH_BELOW: sand,
	# mud, long grass are "bashed" downwards, by digging).
	if mc == 2:
		return 0
	if furn[i] != 0:
		var f := fi(c)
		if _veh_hits(f):
			return 2 if rammable(c) else 1
		if f.bash == null and int(f.get("move_mod", 0)) > 0 and not _veh_passes(f.flags):
			return 1   # (in the way and nothing to bash: it stops it)
	if _veh_hits(ti(c)):
		return 2 if rammable(c) else 1
	return 0


static func _veh_passes(fl) -> bool:
	return fl.has("NOCOLLIDE") or fl.has("TINY") or fl.has("FLAT") or fl.has("VEH_TREAT_AS_BASH_BELOW")


static func _veh_hits(info: Dictionary) -> bool:
	var b = info.get("bash")
	if b == null or typeof(b) != TYPE_DICTIONARY or bool(b.get("bash_below", false)):
		return false
	return not _veh_passes(info.flags)


## The weakest of those (str_max up to vehicles.ram_max_str: fences, brush,
## gutters) a vehicle smashes through and drives on, slowed a little, like a
## RAMMABLE shrub.
static func _light(info: Dictionary) -> bool:
	var b = info.get("bash")
	if b == null or typeof(b) != TYPE_DICTIONARY:
		return false
	var mx := float(b.get("str_max", 9999))
	return mx > 0.0 and mx <= float(Content.balance().get("vehicles", {}).get("ram_max_str", 30))


func _vs_build() -> void:
	_vs.resize(w * h)
	var cache := {}
	for i in w * h:
		var key: int = ter[i] * 65536 + furn[i]
		var v = cache.get(key)
		if v == null:
			v = _vs_at(i)
			cache[key] = v
		_vs[i] = v


func rammable(c: Vector2i) -> bool:
	if not in_bounds(c):
		return false
	if furn[idx(c)] != 0:
		return move_cost_raw(c) > 0 and _veh_hits(fi(c)) and _light(fi(c))
	var t := ti(c)
	return t.flags.has("RAMMABLE") or (move_cost_raw(c) > 0 and _veh_hits(t) and _light(t))


## What a bush becomes when a vehicle drives over it.
func rammed_into(c: Vector2i) -> String:
	var b = ti(c).get("bash", {})
	var to := str(b.get("ter_set", "")) if typeof(b) == TYPE_DICTIONARY else ""
	return to if to != "" and Content.tidx(to) >= 0 else ("t_dirt" if Content.tidx("t_dirt") >= 0 else ter_id(c))


## A closed vehicle door here (survivors open it walking in).
func is_veh_door(c: Vector2i) -> bool:
	return not veh_door.is_empty() and in_bounds(c) and veh_door.has(idx(c))


## A fence (chain-link, privacy, rail) or a low barricade you can climb over.
func climbable(c: Vector2i) -> bool:
	if not in_bounds(c):
		return false
	var t := ti(c)
	if furn[idx(c)] != 0:
		var f := fi(c)
		return t.move_cost > 0 and f.flags.has("CLIMBABLE") and not f.flags.has("WALL")
	return t.move_cost <= 0 and t.flags.has("CLIMBABLE") and (t.flags.has("THIN_OBSTACLE") or t.examine == "chainfence")


## Zombies and bullets: only tiles with a move cost.
func passable_z(c: Vector2i) -> bool:
	return in_bounds(c) and move_cost(c) > 0


## The obstacle on a tile that can be bashed (furniture first, like CBN).
func bash_info(c: Vector2i):
	if not veh_block.is_empty() and veh_block.has(idx(c)):
		return {"veh": veh_block[idx(c)], "info": {"bash": {"str_min": 0, "str_max": 9999}}, "furn": false}
	return bash_info_raw(c)


## The same, terrain and furniture only.
func bash_info_raw(c: Vector2i):
	var f := fi(c)
	if furn[idx(c)] != 0 and f.bash != null:
		return {"info": f, "furn": true}
	var t := ti(c)
	if t.bash != null and move_cost(c) == 0:
		return {"info": t, "furn": false}
	if f.bash != null and furn[idx(c)] != 0:
		return {"info": f, "furn": true}
	return null


func coverage(c: Vector2i) -> int:
	return max(int(ti(c).coverage), int(fi(c).coverage) if furn[idx(c)] != 0 else 0)


func transparent(c: Vector2i) -> bool:
	if not in_bounds(c):
		return false
	if not ti(c).transparent:
		return false
	if not veh_opaque.is_empty() and veh_opaque.has(idx(c)) and veh_opaque[idx(c)] != sight_from_veh:
		return false
	return furn[idx(c)] == 0 or fi(c).transparent


var hazard := {}   # idx -> true: acid or fire on the tile (survivors path around it)


## Fields mark tiles that hurt; survivors' paths go around them if they can.
func set_hazard(c: Vector2i, on: bool) -> void:
	if not in_bounds(c):
		return
	var k := idx(c)
	if on == hazard.has(k):
		return
	if on:
		hazard[k] = true
	else:
		hazard.erase(k)
	_update_paths(c)


func is_hazard(c: Vector2i) -> bool:
	return in_bounds(c) and hazard.has(idx(c))


## Path grid values for a tile: [survivor ok, weight, zombie ok, weight,
## bashing-zombie ok, weight]. Cached per terrain for tiles with no furniture.
static var _tcache := {}


func _pass_info(c: Vector2i) -> Array:
	var i := idx(c)
	var t: int = ter[i]
	var on_veh: bool = not veh_cells.is_empty() and veh_cells.has(i)
	if furn[i] == 0 and not on_veh and _tcache.has(t):
		return _tcache[t]
	var mc := move_cost(c)
	var out := [false, 1.0, false, 1.0, false, 1.0]
	if passable_s(c):
		out[0] = true
		out[1] = (8.0 if climbable(c) else 1.5) if mc == 0 else max(1.0, mc / 2.0)
	if mc > 0:
		out[2] = true
		out[3] = max(1.0, mc / 2.0)
		out[4] = true
		out[5] = max(1.0, mc / 2.0)
	else:
		var b = bash_info(c)
		if b != null:
			out[4] = true
			out[5] = 6.0 + float(b.info.bash.get("str_min", 20)) / 4.0
	if furn[i] == 0 and not on_veh:
		_tcache[t] = out
	return out


func _update_paths(c: Vector2i) -> void:
	if not _batch_fast:
		_update_paths_full(c)
		return
	# during end_batch every grid starts solid: only open what's walkable
	var p := _pass_info(c)
	var i := idx(c)
	if p[0] and not restricted.has(i):
		astar_s.set_point_solid(c, false)
		astar_s.set_point_weight_scale(c, float(p[1]) * (40.0 if hazard.has(i) else 1.0))
	if p[2]:
		astar_z.set_point_solid(c, false)
		astar_z.set_point_weight_scale(c, p[3])
	if p[4]:
		astar_zb.set_point_solid(c, false)
		astar_zb.set_point_weight_scale(c, p[5])


var _batch_fast := false


func _update_paths_full(c: Vector2i) -> void:
	var mc := move_cost(c)
	# survivors (restricted areas are off limits: no work there, no short cuts)
	if passable_s(c) and not restricted.has(idx(c)):
		astar_s.set_point_solid(c, false)
		astar_s.set_point_weight_scale(c, ((8.0 if climbable(c) else 1.5) if mc == 0 else max(1.0, mc / 2.0)) * (40.0 if hazard.has(idx(c)) else 1.0))
	else:
		astar_s.set_point_solid(c, true)
	# zombies, open ground
	if mc > 0:
		astar_z.set_point_solid(c, false)
		astar_z.set_point_weight_scale(c, max(1.0, mc / 2.0))
		astar_zb.set_point_solid(c, false)
		astar_zb.set_point_weight_scale(c, max(1.0, mc / 2.0))
	else:
		astar_z.set_point_solid(c, true)
		var b = bash_info(c)
		if b != null:
			var bash: Dictionary = b.info.bash
			astar_zb.set_point_solid(c, false)
			astar_zb.set_point_weight_scale(c, 6.0 + float(bash.get("str_min", 20)) / 4.0)
		else:
			astar_zb.set_point_solid(c, true)


func path(grid: AStarGrid2D, from: Vector2i, to: Vector2i, partial: bool = false) -> Array[Vector2i]:
	if not in_bounds(from) or not in_bounds(to):
		return []
	if has_levels() and level_of(from) != level_of(to):
		return _path_levels(grid, from, to, partial)
	return _path_flat(grid, from, to, partial)


func _path_flat(grid: AStarGrid2D, from: Vector2i, to: Vector2i, partial: bool = false) -> Array[Vector2i]:
	# walking out of a restricted area, or sent into one on purpose
	var open: Array = []
	if grid == astar_s and not restricted.is_empty() and (restricted.has(idx(from)) or restricted.has(idx(to))):
		for i in restricted:
			var c := cell_of_idx(i)
			if passable_s(c) and grid.is_point_solid(c):
				grid.set_point_solid(c, false)
				open.append(c)
	var was_solid := grid.is_point_solid(from)
	if was_solid:
		grid.set_point_solid(from, false)
	var p := grid.get_id_path(from, to, partial)
	if was_solid:
		grid.set_point_solid(from, true)
	for c in open:
		grid.set_point_solid(c, true)
	return p


## A path to another floor: the cheapest chain of stairs (Dijkstra over the
## stair links, distances on each floor estimated), then each floor's leg.
## Consecutive cells on different floors mean "take the stairs".
func _path_levels(grid: AStarGrid2D, from: Vector2i, to: Vector2i, partial: bool) -> Array[Vector2i]:
	# monsters (their own grids) can't work a lift; people can
	var walk_s: bool = grid == astar_s
	var _t0 := Time.get_ticks_usec()
	var g: Dictionary = _level_graph(walk_s)
	prof_lv["graph"] = int(prof_lv.get("graph", 0)) + Time.get_ticks_usec() - _t0
	_t0 = Time.get_ticks_usec()
	var nodes: Array = g.nodes
	var lvl: PackedInt32Array = g.lvl
	var reg: PackedInt32Array = g.reg
	var px: PackedInt32Array = g.px
	var py: PackedInt32Array = g.py
	var by_lvl: Dictionary = g.by_lvl
	var n: int = nodes.size()
	# node 0 is where it starts
	nodes[0] = from
	lvl[0] = level_of(from)
	reg[0] = _region_raw(from) if walk_s else -1
	var lf := local(from)
	px[0] = lf.x
	py[0] = lf.y
	var rto := _region_raw(to) if walk_s else -1
	var zto: int = level_of(to)
	var lt := local(to)
	# the same way down/up for everyone starting in the same area after the
	# same target (a crowd chasing someone across floors): worked out once,
	# kept a second and a half
	var ckey := "%s|%d|%d|%d|%d|%d|%d" % ["s" if walk_s else "m", reg[0] if reg[0] >= 0 else idx(from), rto, zto, lt.x / 8, lt.y / 8, _graph_ver]
	var now := Time.get_ticks_msec()
	var hit: Array = _lv_chains.get(ckey, [])
	if not hit.is_empty() and now - int(hit[0]) < 1500:
		prof_lv["shared"] = int(prof_lv.get("shared", 0)) + 1
		return _level_legs(grid, from, to, partial, nodes, hit[1])
	var dist := PackedFloat32Array()
	dist.resize(n)
	dist.fill(INF)
	var prev := PackedInt32Array()
	prev.resize(n)
	prev.fill(-1)
	var done := PackedByteArray()
	done.resize(n)
	dist[0] = 0.0
	var best_goal := INF
	var goal_from := -1
	var near_ok := {}   # area -> next to the goal (for a goal that is a wall)
	# a binary heap of [distance, node] (stale entries skipped)
	var hd := PackedFloat32Array([0.0])
	var hn := PackedInt32Array([0])
	while not hd.is_empty():
		# pop the smallest
		var ud: float = hd[0]
		var u: int = hn[0]
		var last := hd.size() - 1
		hd[0] = hd[last]
		hn[0] = hn[last]
		hd.resize(last)
		hn.resize(last)
		var p := 0
		while true:
			var l := p * 2 + 1
			if l >= last:
				break
			var r := l + 1
			var m := l if r >= last or hd[l] <= hd[r] else r
			if hd[m] >= hd[p]:
				break
			var td: float = hd[p]
			hd[p] = hd[m]
			hd[m] = td
			var tn: int = hn[p]
			hn[p] = hn[m]
			hn[m] = tn
			p = m
		if done[u] == 1 or ud > dist[u]:
			continue
		if ud >= best_goal:
			break
		done[u] = 1
		var ru: int = reg[u]
		var ux: int = px[u]
		var uy: int = py[u]
		# to the goal, if it's on this floor
		if lvl[u] == zto:
			var ok: bool = ru < 0 or rto < 0 or ru == rto
			if not ok:
				if not near_ok.has(ru):
					near_ok[ru] = _near_region(to, ru)
				ok = near_ok[ru]
			if ok:
				var dx: int = abs(ux - lt.x)
				var dy: int = abs(uy - lt.y)
				var gd: float = ud + max(dx, dy) + 0.41 * min(dx, dy)
				if gd < best_goal:
					best_goal = gd
					goal_from = u
		var pushes: Array = []
		# take these stairs
		if u % 2 == 1:
			var v := u + 1
			if ud + 1.0 < dist[v]:
				dist[v] = ud + 1.0
				prev[v] = u
				pushes.append(v)
		# walk to other stairs on this floor (in the same area)
		for k in by_lvl.get(lvl[u], PackedInt32Array()):
			if done[k] == 1:
				continue
			if walk_s:
				var rk: int = reg[k]
				if ru >= 0 and rk >= 0 and ru != rk:
					continue
			var dx2: int = abs(ux - px[k])
			var dy2: int = abs(uy - py[k])
			var nd: float = ud + max(dx2, dy2) + 0.41 * min(dx2, dy2)
			if nd < dist[k]:
				dist[k] = nd
				prev[k] = u
				pushes.append(k)
		for v2 in pushes:
			# push
			var q := hd.size()
			hd.append(dist[v2])
			hn.append(v2)
			while q > 0:
				var pp := (q - 1) / 2
				if hd[pp] <= hd[q]:
					break
				var t1: float = hd[pp]
				hd[pp] = hd[q]
				hd[q] = t1
				var t2: int = hn[pp]
				hn[pp] = hn[q]
				hn[q] = t2
				q = pp
	prof_lv["dijkstra"] = int(prof_lv.get("dijkstra", 0)) + Time.get_ticks_usec() - _t0
	prof_lv["n"] = g.nodes.size()
	_t0 = Time.get_ticks_usec()
	if goal_from < 0:
		return [] as Array[Vector2i]
	var chain: Array = []
	var k := goal_from
	while k >= 0:
		chain.push_front(k)
		k = prev[k]
	if _lv_chains.size() > 300:
		_lv_chains.clear()
	_lv_chains[ckey] = [now, chain]
	return _level_legs(grid, from, to, partial, nodes, chain)


var _lv_chains := {}   # _path_levels: area + target -> [when, chain of graph nodes]


## A chain of stairs (graph nodes: 0 = the start, then stairs, arrival,
## stairs, arrival…) walked out floor by floor.
func _level_legs(grid: AStarGrid2D, from: Vector2i, to: Vector2i, partial: bool, nodes: Array, chain: Array) -> Array[Vector2i]:
	var _t0 := Time.get_ticks_usec()
	# chain: 0, stairs, arrival, stairs, arrival, ... -> legs between them
	var out: Array[Vector2i] = []
	var cur: Vector2i = from
	var i := 1
	while i + 1 < chain.size():
		var st: Vector2i = nodes[chain[i]]
		var leg := _path_flat(grid, cur, st, false)
		if leg.is_empty() and cur != st:
			return out if partial else ([] as Array[Vector2i])
		if leg.is_empty():
			leg = [st] as Array[Vector2i]
		if not out.is_empty() and leg[0] == out[out.size() - 1]:
			leg.remove_at(0)
		out.append_array(leg)
		cur = nodes[chain[i + 1]]
		out.append(cur)   # up or down the stairs
		i += 2
	var last := _path_flat(grid, cur, to, partial)
	if last.is_empty() and cur != to:
		return out if partial else ([] as Array[Vector2i])
	if not out.is_empty() and not last.is_empty() and last[0] == out[out.size() - 1]:
		last.remove_at(0)
	out.append_array(last)
	prof_lv["legs"] = int(prof_lv.get("legs", 0)) + Time.get_ticks_usec() - _t0
	return out


## Labels the walkable areas and builds the stair graphs ahead of time.
func prewarm_paths() -> void:
	if not in_bounds(Vector2i.ZERO):
		return
	_region_raw(Vector2i.ZERO)
	if has_levels():
		_level_graph(true)
		_level_graph(false)


## The stair links as a graph for _path_levels: node 0 is left for the start,
## then each link's two ends (odd = the stairs, even = where they lead), with
## their floor, area and spot on the floor plan, and the stairs on each
## floor. Kept until the stairs or the areas change (rebuilding it every
## path took ~50 ms on a 13-floor lab).
func _level_graph(walk_s: bool) -> Dictionary:
	prof_lv["calls"] = int(prof_lv.get("calls", 0)) + 1
	if _links_dirty:
		prof_lv["links"] = int(prof_lv.get("links", 0)) + 1
		_rebuild_links()
	if _region.size() != w * h or _region_dirty or not _dirty_levels.is_empty():
		_region_raw(Vector2i.ZERO)   # (relabel first: that changes _graph_ver)
	var key := "s" if walk_s else "m"
	var g: Dictionary = _lvg.get(key, {})
	if not g.is_empty() and int(g.ver) == _graph_ver:
		return g
	prof_lv["rebuilds"] = int(prof_lv.get("rebuilds", 0)) + 1
	var links := stair_links(walk_s)
	var nodes: Array = [Vector2i.ZERO]
	for l in links:
		nodes.append(l[0])
		nodes.append(l[1])
	var n := nodes.size()
	var lvl := PackedInt32Array()
	var reg := PackedInt32Array()
	var px := PackedInt32Array()
	var py := PackedInt32Array()
	lvl.resize(n)
	reg.resize(n)
	px.resize(n)
	py.resize(n)
	var by_lvl := {}
	for k in range(1, n):
		var c: Vector2i = nodes[k]
		lvl[k] = level_of(c)
		reg[k] = _region_raw(c) if walk_s else -1
		var lc := local(c)
		px[k] = lc.x
		py[k] = lc.y
		if k % 2 == 1:
			if not by_lvl.has(lvl[k]):
				by_lvl[lvl[k]] = PackedInt32Array()
			by_lvl[lvl[k]].append(k)
	g = {"ver": _graph_ver, "nodes": nodes, "lvl": lvl, "reg": reg, "px": px, "py": py, "by_lvl": by_lvl}
	_lvg[key] = g
	return g


## The goal is a wall or the like: next to the area?
func _near_region(c: Vector2i, r: int) -> bool:
	for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(-1, -1), Vector2i(1, -1), Vector2i(-1, 1)]:
		if _region_raw(c + d) == r:
			return true
	return false


## Area label of a walkable tile (-1: not walkable or restricted). Areas
## joined by stairs share a label; lifts = false: lifts don't join them
## (monsters can't use them).
func region(c: Vector2i, lifts: bool = true) -> int:
	var r := _region_raw(c)
	var al: Dictionary = _alias if lifts else _alias_stairs
	if r < 0 or al.is_empty():
		return r
	return al.get(r, r)


var _alias := {}          # raw area label -> label of everything stairs and lifts join it to
var _alias_stairs := {}   # the same, stairs only


## The area on its own floor, before stairs join areas.
func _region_raw(c: Vector2i) -> int:
	if not in_bounds(c):
		return -1
	if _region.size() != w * h:
		_region_dirty = true
	if _region_dirty:
		var _pr := Prof.t()
		_build_regions()
		Prof.add("map.areas (all)", _pr)
	elif not _dirty_levels.is_empty():
		var _pr2 := Prof.t()
		for z in _dirty_levels.keys():
			if z != NO_Z:
				_build_region_level(z)
		_dirty_levels.clear()
		_join_regions()
		Prof.add("map.areas (floor)", _pr2)
	elif _links_dirty and has_levels():
		# stairs built or taken away: the floors' areas are the same, but
		# which of them the stairs join has changed
		_rebuild_links()
		_join_regions()
	var r0: int = _region[idx(c)]
	if r0 >= 0 and not _merge.is_empty():
		return _mroot(r0)
	return r0


func _build_regions() -> void:
	_graph_ver += 1
	_region_dirty = false
	_dirty_levels.clear()
	_merge.clear()
	_region.resize(w * h)
	_region.fill(-1)
	if not has_levels():
		_region.fill(-2)
		_flood(Rect2i(0, 0, w, h), 0)
		_alias.clear()
		return
	for z in levels():
		_build_region_level(z)
	_join_regions()


## Labels on floor z start at its block number x 1,000,000 so they never clash.
func _build_region_level(z: int) -> void:
	_graph_ver += 1
	var r := level_rect(z)
	for y in range(r.position.y, r.end.y):
		var row := y * w
		for x in range(r.position.x, r.end.x):
			_region[row + x] = -2
	# this floor's merges go: its labels start over
	var base := int(_slot_of.get(z, 0)) * 1000000
	if not _merge.is_empty():
		for k in _merge.keys():
			if k >= base and k < base + 1000000:
				_merge.erase(k)
	_flood(r, base)


## Labels the walkable areas inside r (cells there must be -2 = unvisited).
func _flood(r: Rect2i, label: int) -> void:
	var stack := PackedInt32Array()
	var x0 := r.position.x
	var y0 := r.position.y
	var x1 := r.end.x - 1
	var y1 := r.end.y - 1
	for yy in range(y0, y1 + 1):
		for xx in range(x0, x1 + 1):
			var start := yy * w + xx
			if _region[start] != -2:
				continue
			if not _pass_info(Vector2i(xx, yy))[0] or restricted.has(start):
				_region[start] = -1
				continue
			_region[start] = label
			stack.append(start)
			while not stack.is_empty():
				var i: int = stack[stack.size() - 1]
				stack.resize(stack.size() - 1)
				var x := i % w
				var y := i / w
				for nb in [i - 1 if x > x0 else -1, i + 1 if x < x1 else -1, i - w if y > y0 else -1, i + w if y < y1 else -1]:
					if nb < 0 or _region[nb] != -2:
						continue
					if _pass_info(cell_of_idx(nb))[0] and not restricted.has(nb):
						_region[nb] = label
						stack.append(nb)
					else:
						_region[nb] = -1
			label += 1


## Stairs join the areas at their two ends.
func _join_regions() -> void:
	_alias.clear()
	_alias_stairs.clear()
	if not has_levels():
		return
	for pass_i in 2:
		var al: Dictionary = _alias if pass_i == 0 else _alias_stairs
		var parent := {}
		for l in stair_links(pass_i == 0):
			var ra: int = _region[idx(l[0])]
			var rb: int = _region[idx(l[1])]
			if not _merge.is_empty():
				ra = _mroot(ra) if ra >= 0 else ra
				rb = _mroot(rb) if rb >= 0 else rb
			if ra < 0 or rb < 0:
				continue
			var fa := _root(parent, ra)
			var fb := _root(parent, rb)
			if fa != fb:
				parent[max(fa, fb)] = min(fa, fb)
		for k in parent:
			var root := _root(parent, k)
			if root != k:
				al[k] = root


static func _root(parent: Dictionary, a: int) -> int:
	while parent.has(a) and parent[a] != a:
		a = parent[a]
	return a


## Can someone at `from` walk to `to`, or to a tile next to it?
func reachable(from: Vector2i, to: Vector2i, lifts: bool = true) -> bool:
	if not in_bounds(from) or not in_bounds(to):
		return false
	var mine := {}
	var rf := region(from, lifts)
	if rf >= 0:
		mine[rf] = true
	else:
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(-1, -1), Vector2i(1, -1), Vector2i(-1, 1)]:
			var r := region(from + d, lifts)
			if r >= 0:
				mine[r] = true
		if mine.is_empty():
			return true   # standing somewhere odd (restricted, mid-door): let the path decide
	var rt := region(to, lifts)
	if mine.has(rt):
		return true
	# (a cell you can stand on is got to only within its own area; only
	# a blocked one - a tree, a wall - is reached from beside it, even
	# diagonally)
	if rt >= 0:
		return false
	for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(-1, -1), Vector2i(1, -1), Vector2i(-1, 1)]:
		if mine.has(region(to + d, lifts)):
			return true
	return false


## Nearest cell next to `c` that a survivor can stand on (for building walls).
func adjacent_standable(c: Vector2i, from: Vector2i) -> Vector2i:
	var best := Vector2i(-1, -1)
	var bd := INF
	for d in [Vector2i(0, 1), Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, -1), Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1)]:
		var n: Vector2i = c + d
		if in_bounds(n) and move_cost(n) > 0:
			# (beside a fire or acid only when there's nowhere else)
			# (and a side that can be got to: a tree by a river is picked from
			# the bank you're on)
			var dd := Vector2(n - from).length() + (1000.0 if hazard.has(idx(n)) else 0.0) + (500.0 if not reachable(from, n) else 0.0)
			if dd < bd:
				bd = dd
				best = n
	return best


func nearest_passable(c: Vector2i) -> Vector2i:
	if in_bounds(c) and move_cost(c) > 0:
		return c
	for r in range(1, 6):
		for y in range(-r, r + 1):
			for x in range(-r, r + 1):
				var n := c + Vector2i(x, y)
				if in_bounds(n) and move_cost(n) > 0:
					return n
	return c


## Bresenham line of sight between tile centres.
func los(a: Vector2i, b: Vector2i) -> bool:
	var x0 := a.x
	var y0 := a.y
	var dx: int = abs(b.x - a.x)
	var dy: int = -abs(b.y - a.y)
	var sx := 1 if a.x < b.x else -1
	var sy := 1 if a.y < b.y else -1
	var err := dx + dy
	while true:
		if x0 == b.x and y0 == b.y:
			return true
		if not (x0 == a.x and y0 == a.y) and not transparent(Vector2i(x0, y0)):
			return false
		var e2 := 2 * err
		if e2 >= dy:
			err += dy
			x0 += sx
		if e2 <= dx:
			err += dx
			y0 += sy
	return true


# ------------------------------------------------------------------ items

func set_restricted(c: Vector2i, on: bool) -> void:
	if on:
		restricted[idx(c)] = true
	else:
		restricted.erase(idx(c))
	_free_cache.clear()
	_mark_region(c)
	_update_paths(c)


func items_at(c: Vector2i) -> Array:
	return items.get(idx(c), [])


## How much a tile holds (BN max_volume: 1000 L, less for lockers, stoves...).
func capacity_ml(c: Vector2i) -> float:
	var cap: float = ti(c).max_volume_ml
	if has_furn(c):
		cap = min(cap, float(fi(c).max_volume_ml)) if fi(c).has("max_volume_ml") else cap
	return cap


func volume_ml(c: Vector2i) -> float:
	var v := 0.0
	for it in items.get(idx(c), []):
		v += Content.item_volume_ml(it.id, it.n)
	return v


func room_ml(c: Vector2i) -> float:
	if ti(c).noitem or fi(c).noitem:
		return 0.0
	return capacity_ml(c) - volume_ml(c)


signal spilled(c: Vector2i, id: String, n: int)

var _pending_spill := {}
var _settle_queued := false


## Liquid that found no container here: this tile again (its containers
## may have been put down since), then nearby ones, then the nearest
## containers or tank with room anywhere. Only with none at all is it lost.
func _settle_spills() -> void:
	_settle_queued = false
	var pend := _pending_spill
	_pending_spill = {}
	for pk in pend:
		var c := Vector2i(pk.x, pk.y)
		for id in pend[pk]:
			var left: int = pend[pk][id]
			for r in range(0, 4):
				for dy in range(-r, r + 1):
					for dx in range(-r, r + 1):
						if left <= 0 or (max(abs(dx), abs(dy)) != r):
							continue
						var tc := c + Vector2i(dx, dy)
						if not in_bounds(tc):
							continue
						left = _pour_into(tc, id, left)
			if left > 0:
				for t in Supplies.room_tiles(self, c, 40):
					if left <= 0:
						break
					left = _pour_into(t[0], id, left)
			if left > 0:
				spilled.emit(c, id, left)


## Puts n charges of liquid into the tank and containers on tile c. Returns what didn't fit.
func _pour_into(c: Vector2i, id: String, n: int, age: float = 0.0) -> int:
	if n <= 0 or not in_bounds(c):
		return n
	var i := idx(c)
	var arr: Array = items.get(i, [])
	var tm: float = Supplies.tank_ml(self, c)
	if tm > 0.0:
		var t: int = mini(n, Supplies.fits(self, c, id, 1 << 30) - Supplies.room_charges(arr, id))   # (the tank's own room)
		if t > 0:
			var put := false
			for o in arr:
				if o.id == id and not o.has("liquid"):
					o.n = int(o.n) + t
					put = true
					break
			if not put:
				var inst := {"id": id, "n": t}
				if age > 0.0:
					inst["age"] = age
				arr.append(inst)
			n -= t
	if n > 0:
		n = Supplies.fill(arr, id, n, age)
	if not arr.is_empty():
		items[i] = arr
	_free_cache.clear()
	cell_changed.emit(c)
	return n


func add_item(c: Vector2i, inst: Dictionary) -> void:
	if not in_bounds(c) or inst.n <= 0:
		return
	if has_levels() and no_floor(c):
		c = landing(c)   # it falls to the floor below
	if not inst.has("loaded") and Content.is_gun(inst.id):
		# a gun saved without its gun fields (older saves) is a gun again,
		# one per instance
		var k := int(inst.n)
		inst["loaded"] = 0
		inst["ammo"] = ""
		inst.n = 1
		for i in k - 1:
			add_item(c, {"id": inst.id, "n": 1, "loaded": 0, "ammo": ""})
	# liquid goes into the tank or the containers on the tile; what doesn't
	# fit finds the nearest container with room (never just the ground)
	if Supplies.is_liquid(inst.id) and not inst.has("liquid"):
		var left: int = _pour_into(c, inst.id, int(inst.n), float(inst.get("age", 0.0)))
		if left > 0:
			# wait a frame: the containers may be put down right after
			var pk := Vector3i(c.x, c.y, 0)
			if not _pending_spill.has(pk):
				_pending_spill[pk] = {}
			_pending_spill[pk][inst.id] = int(_pending_spill[pk].get(inst.id, 0)) + left
			if not _settle_queued:
				_settle_queued = true
				call_deferred("_settle_spills")
		return
	# Tiles that cannot hold items (walls) or are full push them to a
	# neighbour; a stack too big for one tile is split over several.
	var need: float = Content.item_volume_ml(inst.id, inst.n)
	if not (ti(c).noitem or fi(c).noitem) and room_ml(c) >= need:
		_put(c, inst)
		return
	var left: Dictionary = inst.duplicate()
	var per: float = max(0.001, Content.item_volume_ml(inst.id, 1))
	var splittable: bool = not inst.has("loaded") and inst.n > 1
	for r in range(0, 5):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if max(abs(dx), abs(dy)) != r or left.n <= 0:
					continue
				var n: Vector2i = c + Vector2i(dx, dy)
				if not in_bounds(n) or ti(n).noitem or fi(n).noitem or (r > 0 and move_cost(n) <= 0):
					continue
				var room := room_ml(n)
				if room >= Content.item_volume_ml(left.id, left.n):
					_put(n, left)
					return
				if splittable:
					var fit := int(floor(max(0.0, room) / per))
					if fit > 0:
						var part: Dictionary = left.duplicate()
						part.n = fit
						_put(n, part)
						left.n -= fit
	if left.n > 0:
		# nowhere has room: it all goes on the first tile that can hold items
		var dest := c
		if ti(c).noitem or fi(c).noitem:
			for r in range(1, 5):
				for dy in range(-r, r + 1):
					for dx in range(-r, r + 1):
						var n: Vector2i = c + Vector2i(dx, dy)
						if dest == c and in_bounds(n) and move_cost(n) > 0 and not ti(n).noitem and not fi(n).noitem:
							dest = n
		_put(dest, left)


func _put(c: Vector2i, inst: Dictionary) -> void:
	var i := idx(c)
	if not items.has(i):
		items[i] = []
	var arr: Array = items[i]
	if not inst.has("loaded"):
		for o in arr:
			if o.id == inst.id and not o.has("loaded") and str(o.get("liquid", {})) == str(inst.get("liquid", {})):
				if o.has("tage") or inst.has("tage"):
					o["tage"] = (float(o.get("tage", 0.0)) * o.n + float(inst.get("tage", 0.0)) * inst.n) / max(1, o.n + inst.n)
				if o.has("age") or inst.has("age"):
					o["age"] = (float(o.get("age", 0.0)) * o.n + float(inst.get("age", 0.0)) * inst.n) / max(1, o.n + inst.n)
				o.n += inst.n
				_free_cache.clear()
				cell_changed.emit(c)
				return
	arr.append(inst.duplicate())
	_free_cache.clear()
	cell_changed.emit(c)


func add_items(c: Vector2i, arr: Array) -> void:
	# containers before the liquid that goes in them
	for it in arr:
		if not Supplies.is_liquid(it.id) or it.has("liquid"):
			add_item(c, it)
	for it in arr:
		if Supplies.is_liquid(it.id) and not it.has("liquid"):
			add_item(c, it)


## Takes up to n of item `id` from a tile. Returns the instances taken.
## A liquid: `with_containers` takes the containers holding it (as many as
## hold n, with all that's in them) to carry it somewhere; without, just n
## charges come out to be used up right away (drunk, poured, put in a
## blueprint), and the containers stay. Containers: the empty ones first.
func take(c: Vector2i, id: String, n: int, with_containers: bool = true) -> Array:
	var out: Array = []
	var i := idx(c)
	if not items.has(i) or n <= 0:
		return out
	var arr: Array = items[i]
	if Supplies.is_liquid(id):
		if with_containers:
			# the containers it's in (a tank's liquid can't be carried off as it is)
			var holders: Array = arr.filter(func(o): return str(Supplies.contents(o).get("id", "")) == id)
			holders.sort_custom(func(a, b): return int(a.liquid.n) > int(b.liquid.n))
			for o in holders:
				if n <= 0:
					break
				var each: int = int(o.liquid.n)
				var k2: int = mini(int(o.n), int(ceil(float(n) / each)))
				var part: Dictionary = o
				if k2 < int(o.n):
					part = o.duplicate(true)
					part.n = k2
					o.n = int(o.n) - k2
				else:
					arr.erase(o)
				out.append(part)
				n -= each * k2
			if n > 0 and Supplies.tank_ml(self, c) > 0.0:
				# from a tank there's no container to take: it's drawn off as it is
				var got0: Dictionary = Supplies.drain(arr, id, n)
				if int(got0.n) > 0:
					out.append({"id": id, "n": int(got0.n)})
		else:
			var got: Dictionary = Supplies.drain(arr, id, n)
			if int(got.n) > 0:
				var inst := {"id": id, "n": int(got.n)}
				if float(got.age) > 0.0:
					inst["age"] = float(got.age)
				out.append(inst)
		if arr.is_empty():
			items.erase(i)
		_free_cache.clear()
		cell_changed.emit(c)
		return out
	# (containers: the empty ones first; one with something in it brings that along)
	var passes: Array = [true, false] if Supplies.container_ml(id) > 0.0 else [null]
	for want_empty in passes:
		var k := 0
		while k < arr.size() and n > 0:
			var o: Dictionary = arr[k]
			if o.id == id and (want_empty == null or Supplies.contents(o).is_empty() == want_empty):
				if o.n <= n:
					out.append(o)
					n -= o.n
					arr.remove_at(k)
					continue
				var part := o.duplicate(true)
				part.n = n
				o.n -= n
				out.append(part)
				n = 0
			k += 1
	if arr.is_empty():
		items.erase(i)
	_free_cache.clear()
	cell_changed.emit(c)
	return out


## Takes this very instance off the tile (a tool with the most charge, say).
func take_inst(c: Vector2i, inst: Dictionary) -> bool:
	var i := idx(c)
	var arr: Array = items.get(i, [])
	for k in arr.size():
		if is_same(arr[k], inst):
			arr.remove_at(k)
			if arr.is_empty():
				items.erase(i)
			_free_cache.clear()
			cell_changed.emit(c)
			return true
	return false


func count_at(c: Vector2i, id: String) -> int:
	if Supplies.is_liquid(id):
		return Supplies.liquid_count(items_at(c), id)
	var n := 0
	for o in items_at(c):
		if o.id == id:
			n += o.n
	return n


func reserve(c: Vector2i, id: String, n: int) -> void:
	var key := "%d|%s" % [idx(c), id]
	reserved[key] = reserved.get(key, 0) + n
	if reserved[key] <= 0:
		reserved.erase(key)
	_free_cache.clear()


func reserved_at(c: Vector2i, id: String) -> int:
	return reserved.get("%d|%s" % [idx(c), id], 0)


## Is what lies here shut in? Crates, safes and display cases you pry or
## pick, vending machines and gas consoles (smash them), rubble (clear it),
## jammed and closed gun safes.
func sealed_at(c: Vector2i) -> bool:
	if not has_furn(c):
		return false
	var o: Dictionary = Content.furniture.get(furn_id(c), {})
	var flags: Array = Content.as_array(o.get("flags", []))
	if not (flags.has("SEALED") or flags.has("LOCKED")):
		return false
	return typeof(o.get("pry", null)) == TYPE_DICTIONARY or str(o.get("examine_action", "")) in ["vending", "pay_gas", "rubble", "safe", "gunsafe_el"] \
		or furn_id(c) in ["f_gunsafe_mj", "f_gunsafe_c"]


## Unreserved `id` here (a liquid: the charges in its containers or tank;
## a container: the empty ones, as a full one counts as what's in it).
func free_at(c: Vector2i, id: String) -> int:
	var f := count_at(c, id) - reserved_at(c, id)
	if f > 0 and Supplies.container_ml(id) > 0.0 and not Supplies.is_liquid(id):
		f = mini(f, Supplies.free_containers(items.get(idx(c), []), id) - reserved_at(c, id))
	if f > 0 and has_furn(c) and sealed_at(c):
		return 0   # shut in: open it first
	return max(0, f)


## All tiles holding unreserved `id`, outside restricted zones: [[cell, free], ...].
func find_item(id: String, include_restricted: bool = false) -> Array:
	var out: Array = []
	for i in items:
		if not include_restricted and (restricted.has(i) or hazard.has(i)):
			continue   # (nor out of a fire or acid)
		var c := cell_of_idx(i)
		var f := free_at(c, id)
		if f > 0:
			out.append([c, f])
	return out


func total_free(id: String) -> int:
	if _free_cache.has(id):
		return _free_cache[id]
	var n := 0
	for e in find_item(id):
		n += e[1]
	_free_cache[id] = n
	return n


func total_count(id: String) -> int:
	var n := 0
	var liq: bool = Supplies.is_liquid(id)
	for i in items:
		for o in items[i]:
			n += Supplies.units(o, id) if liq else (int(o.n) if o.id == id else 0)
	return n
