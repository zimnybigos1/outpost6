## CBN's classic underground labs (lab_gen.gd): the Lab, the Ice Lab and the
## labs under the big surface lab, the prison and the lake. Each is a
## location; its lab is two or three floors of a few tiles, laid out anew,
## with stairs down from floor to floor and a finale room at the bottom
## that can be walked to from where the party comes in. Also CBN nested
## mapgen "neighbors" (walls only where the next tile isn't lab).
extends "res://tests/lib/test_case.gd"
const L = preload("res://scripts/game/locations.gd")
const ExpMap = preload("res://scripts/world/expedition_map.gd")
const LabGen = preload("res://scripts/world/lab_gen.gd")
const MapData = preload("res://scripts/world/map_data.gd")
const Mapgen = preload("res://scripts/world/mapgen.gd")
const Devices = preload("res://scripts/game/devices.gd")

const KEYS := ["Lab", "Ice Lab", "lab_surface_big", "Prison Hidden Lab", "sunken_lab"]


func run(main) -> void:
	var cands: Array = L.candidates()
	var by_key := {}
	for c in cands:
		by_key[str(c.key)] = c
	for k in KEYS:
		check("%s is a raid location with a classic lab" % k, by_key.has(k) and not by_key[k].get("labs", []).is_empty(), str(by_key.get(k, {}).get("labs", "-")))
	check("the Lab has its bunker on the surface", by_key.has("Lab") and str(by_key.Lab.tiles[0][1]) == "o6_lab_surface")
	check("the Lab with Anthill stays out (anthills: CBN C++ mapgen)", not by_key.has("Lab with Anthill"))

	# the layout itself
	var rng := RandomNumberGenerator.new()
	var sizes := []
	var ok_layout := true
	var why := ""
	for seed in 40:
		rng.seed = 1000 + seed
		var lay: Dictionary = LabGen.layout(rng, [Vector2i.ZERO], -1, "lab", true, {})
		var floors := {}
		for t in lay.tiles:
			floors[int(t[2])] = int(floors.get(int(t[2]), 0)) + 1
		sizes.append(lay.tiles.size())
		var zs: Array = floors.keys()
		zs.sort()
		if zs.size() < 2 or zs.size() > 3 or lay.finales.size() != 1 or int(lay.finales[0][1]) != zs[0]:
			ok_layout = false
			why = "floors %s finales %s" % [str(floors), str(lay.finales)]
		for z in zs:
			if floors[z] < LabGen.TILES.x or floors[z] > LabGen.TILES.y:
				ok_layout = false
				why = "floor %d has %d tiles" % [z, floors[z]]
		# the stairs: up from the top floor, then down from each floor but the bottom
		var pairs: Array = lay.stairs.filter(func(s): return s[2] == "pair")
		if pairs.size() != zs.size() - 1 or lay.stairs.size() != zs.size():
			ok_layout = false
			why = "stairs %s" % str(lay.stairs)
		# every tile next to another on its floor; the next floor starts under the stairs
		for t in lay.tiles:
			var nb := false
			for u in lay.tiles:
				if int(u[2]) == int(t[2]) and (u[0] - t[0]).abs() in [Vector2i(1, 0), Vector2i(0, 1)]:
					nb = true
			if not nb:
				ok_layout = false
				why = "a tile on its own: %s" % str(t)
		for s in pairs:
			if lay.tiles.filter(func(t): return t[0] == s[0] and int(t[2]) == int(s[1]) - 1).is_empty():
				ok_layout = false
				why = "nothing under the stairs %s" % str(s)
	check("lab layouts: 2-3 floors of 4-7 tiles, stairs between, one finale at the bottom", ok_layout, why)
	var mn: int = sizes.min()
	var mx: int = sizes.max()
	check("lab layouts vary in size (%d-%d tiles)" % [mn, mx], mx > mn)

	# built: the finale can be walked to from the way in
	for k in KEYS:
		if not by_key.has(k):
			continue
		for seed in 2:
			rng.seed = 77 + seed
			var loc: Dictionary = by_key[k].duplicate(true)
			var p := ExpMap.plan(loc, rng)
			var map = MapData.new()
			map.setup(p.size.x, p.size.y, Content.tileset.T, int(p.zmin), int(p.zmax))
			var info := ExpMap.build(map, p, rng)
			var fin: Array = p.lab.get("finales", [])
			check("%s (%d): one finale room" % [k, seed], fin.size() == 1, str(fin))
			if fin.is_empty():
				continue
			var o: Vector2i = LabGen._o(map, p, fin[0][0], int(fin[0][1]), ExpMap.MARGIN)
			var from: Vector2i = info.entry
			# (locked doors as open: survivors pry or pick them, or swipe a card)
			var locked := 0   # (and CBN's locked metal doors by a card reader: an ID card opens them)
			for i in map.w * map.h:
				var lc: Vector2i = map.cell_of_idx(i)
				if map.ter_id(lc).contains("door") and (Devices.is_locked(map, lc) or (map.ter_id(lc) == "t_door_metal_locked" and _reader_near(map, lc))):
					map.set_ter(lc, "t_door_metal_o")
					locked += 1
			# (any of it: a finale's vault is behind its own doors)
			var inside := Vector2i(-1, -1)
			for y in range(1, 23):
				for x in range(1, 23):
					var fc: Vector2i = o + Vector2i(x, y)
					if map.region(fc) >= 0 and (inside.x < 0 or map.region(fc) == map.region(from)):
						inside = fc
			var reach: bool = inside.x >= 0 and map.region(from) == map.region(inside)
			check("%s (%d): the finale can be walked to from the way in" % [k, seed], reach, "entry %s finale %s (z %d), %d locked doors" % [str(from), str(inside), int(fin[0][1]), locked])
			# stairs: down and up between each pair of lab floors
			var ups := 0
			var downs := 0
			for i in map.stairs:
				var c: Vector2i = map.cell_of_idx(i)
				if map.level_of(c) < 0 and map.ter_id(c) == "t_stairs_up":
					ups += 1
				if map.level_of(c) < 0 and map.ter_id(c) == "t_stairs_down":
					downs += 1
			check("%s (%d): stairs between the lab floors" % [k, seed], ups >= p.lab.stairs.size() and downs >= p.lab.stairs.size() - 1, "up %d down %d for %s" % [ups, downs, str(p.lab.stairs)])
			if not reach:
				# which stairs lead where (floor areas before stairs join them)
				for i in map.stairs:
					var sc: Vector2i = map.cell_of_idx(i)
					if map.level_of(sc) <= 0:
						print("   stairs %s z%d %s area %d -> %s" % [str(sc - map.origin(map.level_of(sc))), map.level_of(sc), map.ter_id(sc), map._region_raw(sc), str(map.stair_target(sc))])
				print("   finale area %d, entry area %d" % [map._region_raw(inside), map._region_raw(from)])
			if (not reach or seed == 0) and OS.get_cmdline_user_args().has("--png"):
				_png(map, p, "%s_%d" % [k, seed])

	# CBN nested "neighbors": chunks or else_chunks by the tiles round it
	var omap := {Vector3i(0, 0, -1): "lab_4side", Vector3i(0, -1, -1): "lab_4side", Vector3i(1, 0, -1): "lab_finale_1level"}
	var ctx := {"omap": omap, "om_o": Vector2i(100, 100), "om_z": -1}
	check("neighbors: a lab to the north", Mapgen._neighbors_ok({"north": ["lab"]}, Vector2i(105, 110), ctx))
	check("neighbors: rock to the south", not Mapgen._neighbors_ok({"south": ["lab"]}, Vector2i(105, 110), ctx))
	check("neighbors: the finale counts as lab", Mapgen._neighbors_ok({"east": "lab"}, Vector2i(123, 123), ctx))
	check("neighbors: the tile a cell is in (x 124 is the next tile)", not Mapgen._neighbors_ok({"east": "lab"}, Vector2i(124, 110), ctx))
	check("neighbors: open air above the ground floor, beyond the place", Mapgen._neighbors_ok({"above": "open_air"}, Vector2i(105, 110), {"omap": {}, "om_o": Vector2i(100, 100), "om_z": 0}))
	check("neighbors: rock round an underground tile, beyond the place", Mapgen._neighbors_ok({"west": "empty_rock"}, Vector2i(105, 110), ctx))
	check("neighbors: every direction listed must match", not Mapgen._neighbors_ok({"north": "lab", "west": "lab"}, Vector2i(105, 110), ctx))
	_card_reader(main)
	_mapgen_features()
	finish()


## CBN mapgen features the lab rooms (and others) use: a palette's
## "mapping" (symbol -> terrain, furniture, items), place_toilets /
## place_signs / place_rubble, and an item chosen by a parameter's switch.
func _mapgen_features() -> void:
	var map = MapData.new()
	map.setup(30, 30, Content.tileset.T)
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var obj := {"rows": ["cc.", "...", "..."], "terrain": {".": "t_floor"},
		"mapping": {"c": {"terrain": "t_floor", "furniture": "f_counter", "items": [{"item": "office", "chance": 100}]}},
		"place_toilets": [{"x": 2, "y": 2}], "place_signs": [{"x": 0, "y": 2, "signage": "KEEP OUT"}], "place_rubble": [{"x": [1, 1], "y": [1, 1]}],
		"parameters": {"side": {"type": "string", "default": {"distribution": [["north", 1]]}}},
		"place_item": [{"item": {"switch": {"param": "side", "fallback": "north"}, "cases": {"north": "id_science", "south": "null"}}, "x": 2, "y": 0}]}
	var ctx := {}
	Mapgen.apply(map, {"method": "json", "object": obj}, Vector2i(5, 5), rng, 0, ctx)
	check("mapgen 'mapping': furniture by symbol", map.furn_id(Vector2i(5, 5)) == "f_counter" and map.furn_id(Vector2i(6, 5)) == "f_counter", map.furn_id(Vector2i(5, 5)))
	check("…and items by symbol (the lab rooms' loot)", not map.items_at(Vector2i(5, 5)).is_empty() or not map.items_at(Vector2i(6, 5)).is_empty())
	check("place_toilets: a toilet (with some water)", map.furn_id(Vector2i(7, 7)) == "f_toilet")
	check("place_signs: a sign that says something", map.furn_id(Vector2i(5, 7)) == "f_sign" and str(map.notes.get(map.idx(Vector2i(5, 7)), "")) == "KEEP OUT")
	check("place_rubble: rubble", map.furn_id(Vector2i(6, 6)).contains("rubble"), map.furn_id(Vector2i(6, 6)))
	check("an item picked by a parameter's switch (the lab's ID card)", map.items_at(Vector2i(7, 5)).any(func(it): return it.id == "id_science"), map.items_at(Vector2i(7, 5)))


static func _reader_near(map, c: Vector2i) -> bool:
	for dy in range(-3, 4):
		for dx in range(-3, 4):
			if Devices.is_card_reader(map, c + Vector2i(dx, dy)):
				return true
	return false


## CBN card readers: a science ID card (used up) unlocks the locked metal
## doors round the reader; without one it says what it needs.
func _card_reader(main) -> void:
	var w = main.world
	var map = w.map
	var s = w.survivors[0]
	var c0: Vector2i = s.cell() + Vector2i(1, 0)
	var doors := [c0 + Vector2i(1, -1), c0 + Vector2i(-1, 3)]
	var far := c0 + Vector2i(6, 0)
	map.set_ter(c0, "t_card_science")
	for d in doors + [far]:
		map.set_ter(d, "t_door_metal_locked")
	var msg: String = Devices.card_reader(w, s, c0)
	check("card reader: no card, no electrohack: it says what it needs", msg.contains(Content.item_name("id_science")) and map.ter_id(doors[0]) == "t_door_metal_locked", msg)
	s.inventory.append({"id": "id_science", "n": 1})
	msg = Devices.card_reader(w, s, c0)
	check("card reader: the science ID card unlocks (and opens) the doors round it", map.ter_id(doors[0]) == "t_door_metal_o" and map.ter_id(doors[1]) == "t_door_metal_o", msg)
	check("card reader: not the one further off", map.ter_id(far) == "t_door_metal_locked")
	check("card reader: the card is used up", not s.has_item("id_science"))
	msg = Devices.card_reader(w, s, c0)
	check("card reader: nothing more to unlock", msg == Lang.t("The nearby doors are already unlocked."), msg)
	for d in doors + [far, c0]:
		map.set_ter(d, "t_floor")


## (--png: the lab floors as pictures, in user://, for a look)
func _png(map, p: Dictionary, k: String) -> void:
	var zs := {}
	for t in p.lab.finales + p.lab.stairs:
		zs[int(t[1])] = true
	for z in range(int(p.zmin), 1):
		var r: Rect2i = map.level_rect(z)
		var img := Image.create(r.size.x * 3, r.size.y * 3, false, Image.FORMAT_RGB8)
		for y in r.size.y:
			for x in r.size.x:
				var c: Vector2i = r.position + Vector2i(x, y)
				var col := Color(0.12, 0.12, 0.12)
				var t: String = map.ter_id(c)
				if t.contains("stairs_down"):
					col = Color(1, 0.2, 0.2)
				elif t.contains("stairs_up"):
					col = Color(0.2, 1, 0.2)
				elif t.contains("door"):
					col = Color(0.9, 0.7, 0.2)
				elif map.move_cost_raw(c) > 0:
					var rr: int = map._region_raw(c)
					col = Color.from_hsv(fmod(float(rr % 97) * 0.137, 1.0), 0.35, 0.85) if rr >= 0 else Color(0.5, 0.5, 0.5)
					if map.has_furn(c):
						col = col.darkened(0.3)
				elif t.contains("glass") or t.contains("window"):
					col = Color(0.4, 0.8, 0.9)
				elif t.contains("wall"):
					col = Color(0.45, 0.4, 0.35)
				img.fill_rect(Rect2i(x * 3, y * 3, 3, 3), col)
		img.save_png("user://lab_%s_z%d.png" % [k.replace(" ", "_"), z])
