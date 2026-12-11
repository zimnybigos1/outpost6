## CBN's classic underground labs: the "lab_basement" under the Lab, the big
## surface lab, the prison's hidden lab and the sunken lab, and the Ice Lab.
## In CBN they are "mutable" overmap specials (laid out by the overmap
## generator, a random sprawl of a dozen or more tiles a floor going down
## to a finale) built by Lua mapgen; the game has neither. This lays out a
## smaller one, new on every first visit: two or three floors of a few
## tiles each, built from CBN's own JSON lab floorplans (the lab_4side
## rooms, lab_1side dead ends), stairs down from each floor to the next,
## and one of CBN's finale rooms (lab_finale_1level) on the bottom floor.
extends RefCounted

const OMT := 24
const FLOORS := Vector2i(2, 3)
const TILES := Vector2i(4, 7)    # a floor (as well as the tiles it starts from)
const DIRS := [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]
const KEYS := {
	"lab": {"room": "lab_4side", "end": "lab_1side", "finale": "lab_finale_1level"},
	"ice": {"room": "lab_4side", "end": "lab_1side_ice", "finale": "lab_finale_1level_ice"}}


## roots: the overmap tiles the top floor starts from, on floor z; `up`:
## stairs up from the root (the way in is the floor above). `taken`: the
## place's own overmap tiles ({Vector3i: oter}), not to build over.
## Returns {"tiles": [[pos, mapgen, z, CBN oter]], "stairs": [[pos, z, "pair"
## (down from z to z-1) | "up" (up from z)]], "finales": [[pos, z]]}.
static func layout(rng: RandomNumberGenerator, roots: Array, z: int, kind: String = "lab", up: bool = true, taken: Dictionary = {}) -> Dictionary:
	var keys: Dictionary = KEYS.get(kind, KEYS.lab)
	var floors := rng.randi_range(FLOORS.x, FLOORS.y)
	var tiles: Array = []
	var stairs: Array = []
	var finales: Array = []
	if up:
		for r in roots:
			stairs.append([r, z, "up"])
	var starts: Array = roots.duplicate()
	for f in floors:
		var fz := z - f
		var cells := _grow(rng, starts, rng.randi_range(TILES.x, TILES.y) + starts.size() - 1, fz, taken)
		var bottom := f == floors - 1
		var far := _farthest(rng, cells, starts)
		var onf := {}
		for c in cells:
			onf[c] = true
		for c in cells:
			var key: String = keys.room
			var oter := "lab"
			if c == far and bottom:
				key = keys.finale
				oter = "lab_finale"
				finales.append([c, fz])
			elif c == far:
				oter = "lab_stairs"
			elif not c in starts and _only_north(c, onf):
				key = keys.end   # a dead end off the tile to its north
			tiles.append([c, key, fz, oter])
		if not bottom:
			stairs.append([far, fz, "pair"])
			starts = [far]
	return {"tiles": tiles, "stairs": stairs, "finales": finales}


## n tiles, grown at random from the starts (each new one next to one
## already in), round the place's own tiles.
static func _grow(rng: RandomNumberGenerator, starts: Array, n: int, z: int, taken: Dictionary) -> Array:
	var cells: Array = starts.duplicate()
	var guard := 0
	while cells.size() < n and guard < 400:
		guard += 1
		var from: Vector2i = cells[rng.randi_range(0, cells.size() - 1)]
		var c: Vector2i = from + DIRS[rng.randi_range(0, 3)]
		if c in cells or taken.has(Vector3i(c.x, c.y, z)):
			continue
		# compact: no further than two tiles from where the floor starts
		var near := false
		for s in starts:
			if absi(c.x - s.x) <= 2 and absi(c.y - s.y) <= 2:
				near = true
		if near:
			cells.append(c)
	return cells


## The tile furthest (in steps through the floor) from the starts; ties at random.
static func _farthest(rng: RandomNumberGenerator, cells: Array, starts: Array) -> Vector2i:
	var dist := {}
	var q: Array = []
	for s in starts:
		dist[s] = 0
		q.append(s)
	var i := 0
	while i < q.size():
		var c: Vector2i = q[i]
		i += 1
		for d in DIRS:
			var nc: Vector2i = c + d
			if nc in cells and not dist.has(nc):
				dist[nc] = int(dist[c]) + 1
				q.append(nc)
	var best: Array = []
	var bd := 0
	for c in cells:
		var dc: int = int(dist.get(c, 0))
		if dc > bd:
			bd = dc
			best = [c]
		elif dc == bd and bd > 0:
			best.append(c)
	if best.is_empty():
		return cells[cells.size() - 1]
	return best[rng.randi_range(0, best.size() - 1)]


## Its only neighbour on the floor is the tile to its north (CBN's
## lab_1side floorplan opens to the north, unrotated).
static func _only_north(c: Vector2i, onf: Dictionary) -> bool:
	return onf.has(c + Vector2i(0, -1)) and not onf.has(c + Vector2i(1, 0)) and not onf.has(c + Vector2i(0, 1)) and not onf.has(c + Vector2i(-1, 0))


# ------------------------------------------------------------- after mapgen

## Where an overmap tile of the plan starts on the map.
static func _o(map, p: Dictionary, pos: Vector2i, z: int, margin: int) -> Vector2i:
	var o: Vector2i = map.origin(z) if map.has_levels() else Vector2i.ZERO
	return o + Vector2i(margin, margin) + (pos - p.min) * OMT


## The stairs between the floors, and walls round the finale (CBN's Lua
## mapgen did both; the finale floorplans are open to the edges). CBN's
## rooms have doors the game can't open (locked metal doors behind card
## readers): the stairs go where the floor's main area reaches, so the way
## down is never shut in a locked room.
static func finish(map, p: Dictionary, rng: RandomNumberGenerator, margin: int) -> void:
	var L: Dictionary = p.get("lab", {})
	if L.is_empty():
		return
	var omap: Dictionary = p.get("omap", {})
	var fin := {}
	for f in L.get("finales", []):
		fin[Vector3i(f[0].x, f[0].y, int(f[1]))] = true
		if int(f[1]) >= map.zmin and int(f[1]) <= map.zmax:
			_wall_in(map, _o(map, p, f[0], f[1], margin), f[0], int(f[1]), omap)
	# each floor's main area: the one with the most floor across its rooms
	var by_z := {}
	for t in L.get("tiles", []):
		var z: int = int(t[2])
		if z < map.zmin or z > map.zmax or fin.has(Vector3i(t[0].x, t[0].y, z)):
			continue
		if not by_z.has(z):
			by_z[z] = []
		by_z[z].append(t[0])
	var main := {}
	for z in by_z:
		var n := {}
		for pos in by_z[z]:
			var o := _o(map, p, pos, z, margin)
			for y in OMT:
				for x in OMT:
					var r: int = map._region_raw(o + Vector2i(x, y))
					if r >= 0:
						n[r] = int(n.get(r, 0)) + 1
		var best := -1
		for r in n:
			if best < 0 or n[r] > n[best]:
				best = r
		main[z] = best
	var put: Array = []   # [cell, terrain]: after all the looking (it changes the areas)
	for s in L.get("stairs", []):
		var z: int = int(s[1])
		if z < map.zmin or z > map.zmax:
			continue
		if s[2] == "pair":
			if z - 1 >= map.zmin:
				var a := _spot(map, p, s[0], z, margin, int(main.get(z, -1)), by_z.get(z, []), rng, Vector2i(-1, -1))
				var b := _spot(map, p, s[0], z - 1, margin, int(main.get(z - 1, -1)), by_z.get(z - 1, []), rng, a - _o(map, p, s[0], z, margin))
				put.append([a, "t_stairs_down"])
				put.append([b, "t_stairs_up"])
		elif z + 1 <= map.zmax:
			# under the way down above, as near as can be
			var oa := _o(map, p, s[0], z + 1, margin)
			var want := Vector2i(12, 12)
			for y in OMT:
				for x in OMT:
					if map.goes_down(oa + Vector2i(x, y)):
						want = Vector2i(x, y)
			put.append([_spot(map, p, s[0], z, margin, int(main.get(z, -1)), by_z.get(z, []), rng, want), "t_stairs_up"])
	for e in put:
		map.set_ter(e[0], e[1])
		map.set_furn(e[0], "")


## Where stairs go on the tile at pos: a free spot in the floor's main area
## (on this tile if it reaches it, else the nearest on the floor), near
## `want` (a spot in the tile; (-1, -1): anywhere).
static func _spot(map, p: Dictionary, pos: Vector2i, z: int, margin: int, main: int, tiles: Array, rng: RandomNumberGenerator, want: Vector2i) -> Vector2i:
	var o := _o(map, p, pos, z, margin)
	var mid: Vector2i = o + (want if want.x >= 0 else Vector2i(12, 12))
	var best := Vector2i(-1, -1)
	var bd := 1 << 30
	for tp in [pos] + tiles:
		var to := _o(map, p, tp, z, margin)
		for y in range(2, OMT - 2):
			for x in range(2, OMT - 2):
				var c: Vector2i = to + Vector2i(x, y)
				if not _free(map, c) or (main >= 0 and map._region_raw(c) != main):
					continue
				var d: int = (c - mid).length_squared() * 8 + rng.randi_range(0, 7 if want.x >= 0 else 400)
				if d < bd:
					bd = d
					best = c
		if best.x >= 0:
			return best   # (this tile first)
	if main >= 0:
		return _spot(map, p, pos, z, margin, -1, [], rng, want)
	return o + Vector2i(12, 12)


static func _wall_in(map, o: Vector2i, pos: Vector2i, z: int, omap: Dictionary) -> void:
	for i in OMT:
		for e in [Vector2i(i, 0), Vector2i(i, OMT - 1), Vector2i(0, i), Vector2i(OMT - 1, i)]:
			var c: Vector2i = o + e
			if map.in_bounds(c):
				map.set_ter(c, "t_concrete_wall")
				map.set_furn(c, "")
	# a pair of doors in the middle of each side with lab beyond it
	for d in DIRS:
		var nb := Vector3i(pos.x + d.x, pos.y + d.y, z)
		if not str(omap.get(nb, "")).contains("lab"):
			continue
		for k in [11, 12]:
			var e := Vector2i(k, 0) if d.y < 0 else (Vector2i(k, OMT - 1) if d.y > 0 else (Vector2i(0, k) if d.x < 0 else Vector2i(OMT - 1, k)))
			var c: Vector2i = o + e
			if map.in_bounds(c):
				map.set_ter(c, "t_door_metal_c")
				# and the way through to it on both sides, if something's in
				# the way (a wall of the room beyond, the finale's machines)
				for sd in [1, -1]:
					for step in range(1, 4):
						var c2: Vector2i = c + Vector2i(d.x, d.y) * step * sd
						if not map.in_bounds(c2) or (map.move_cost_raw(c2) > 0 and not map.ter_id(c2).contains("door")):
							break
						if not map.ter_id(c2).contains("door") or map.move_cost_raw(c2) <= 0:
							map.set_ter(c2, "t_thconc_floor")
						map.set_furn(c2, "")


## A spot to put stairs on: floor, nothing on it, not a doorway.
static func _free(map, c: Vector2i) -> bool:
	if not map.in_bounds(c) or map.move_cost_raw(c) <= 0 or map.has_furn(c):
		return false
	var t: String = map.ter_id(c)
	return not t.contains("door") and not t.contains("stairs") and not t.contains("ladder") and not t.contains("open_air") and not t.contains("glass")
