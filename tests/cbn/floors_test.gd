## Floors: stairs, paths between floors, building up, digging down, falling,
## shooting down, multi-storey raids and labs.
extends "res://tests/lib/test_case.gd"
const Construction = preload("res://scripts/game/construction.gd")
const Combat = preload("res://scripts/game/combat.gd")
const Locations = preload("res://scripts/game/locations.gd")
const ExpMap = preload("res://scripts/world/expedition_map.gd")
const MapData = preload("res://scripts/world/map_data.gd")




func run_ticks(w, secs: float) -> void:
	var t := 0.0
	while t < secs:
		w._tick(0.05)
		t += 0.05


func run(main) -> void:
	var w = main.world
	w.horde.next_time = Game.time + 1e9
	for m in w.monsters.duplicate():
		m.hp = 0.0
		m.die()
	var map = w.map
	print("  base map %dx%d, floors %d..%d, block %s" % [map.w, map.h, map.zmin, map.zmax, map.stride])
	check("the base has floors -3 to +3", map.zmin == -3 and map.zmax == 3, [map.zmin, map.zmax])
	check("ground floor is the block at (0, 0)", map.origin(0) == Vector2i.ZERO and map.level_of(Vector2i(5, 5)) == 0)
	var c0: Vector2i = w.base_center
	check("underground is rock", map.ter_id(map.shifted(c0, -1)) == "t_rock", map.ter_id(map.shifted(c0, -1)))
	# a roof over an indoor floor
	var roofed := Vector2i(-1, -1)
	for y in range(w.base_rect.position.y, w.base_rect.end.y):
		for x in range(w.base_rect.position.x, w.base_rect.end.x):
			var c := Vector2i(x, y)
			if map.ti(c).roof != "" and map.move_cost(c) > 0:
				roofed = c
				break
		if roofed.x >= 0:
			break
	check("indoor floors have a roof on the floor above", roofed.x >= 0 and not map.no_floor(map.shifted(roofed, 1)), [roofed, map.ter_id(map.shifted(roofed, 1)) if roofed.x >= 0 else ""])
	check("so they're indoors, the yard isn't", roofed.x >= 0 and map.indoors(roofed) and not map.indoors(Vector2i(3, 3)))
	check("open air above the yard", map.no_floor(map.shifted(Vector2i(3, 3), 1)))
	# --- digging down: stairs, a path and mining
	var dig := Vector2i(-1, -1)
	for r in range(3, 20):
		var c: Vector2i = c0 + Vector2i(r, 2)
		if map.move_cost(c) > 0 and not map.has_furn(c) and map.ti(c).roof == "":
			dig = c
			break
	var con: Dictionary = Content.constructions.get("constr_dig_downstair", {})
	check("digging down is allowed on the ground", dig.x >= 0 and Construction.pre_ok(map, dig, con, Construction.state_of(map, dig)), dig)
	Construction.complete(w, dig, con, w.rng)
	var below: Vector2i = map.shifted(dig, -1)
	check("stairs down here, stairs up below", map.goes_down(dig) and map.goes_up(below), [map.ter_id(dig), map.ter_id(below)])
	check("the stairs link both ways", map.stair_target(dig) == below and map.stair_target(below) == dig, [map.stair_target(dig), map.stair_target(below)])
	var s = w.survivors[0]
	s.job = null
	var p: Array = map.path(map.astar_s, s.cell(), below)
	check("a path goes down the stairs", not p.is_empty() and p[p.size() - 1] == below and p.has(dig), p.size())
	check("and the two floors are one area", map.reachable(s.cell(), below))
	# walk there
	s.set_path(below, map.astar_s)
	var t := 0.0
	while t < 60.0 and s.cell() != below:
		s.follow_path(0.05)
		t += 0.05
	check("a survivor walks down the stairs", s.cell() == below, [s.cell(), below])
	# mine the rock beside the stairs, from below
	var rock: Vector2i = below + Vector2i(1, 0)
	check("rock to mine down there", w.mineable(rock))
	# --- building up: wooden stairs and a floor on the roof
	if roofed.x >= 0:
		var up_con: Dictionary = Content.constructions.get("constr_wood_stairs_up_half", {})
		var spot := Vector2i(-1, -1)
		for d in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(2, 0), Vector2i(0, 2)]:
			var c: Vector2i = roofed + d
			if map.ti(c).roof != "" and not map.has_furn(c) and Construction.pre_ok(map, c, up_con, Construction.state_of(map, c)):
				spot = c
				break
		check("wooden stairs can start indoors", spot.x >= 0, spot)
		if spot.x >= 0:
			map.set_ter(spot, "t_wood_stairs_up_half")
			Construction.complete(w, spot, Content.constructions["constr_wood_stairs_up"], w.rng)
			check("finished stairs reach the roof", map.goes_up(spot) and map.goes_down(map.shifted(spot, 1)), [map.ter_id(spot), map.ter_id(map.shifted(spot, 1))])
			check("and lead up there", map.stair_target(spot) == map.shifted(spot, 1))
	# a floor over open air beside a wall on the roof
	var air: Vector2i = map.shifted(Vector2i(3, 3), 1)
	map.set_ter(air + Vector2i(1, 0), "t_wall_wood")
	var fl: Dictionary = Content.constructions.get("constr_floor", {})
	check("a floor over open air needs a wall beside it", Construction.pre_ok(map, air, fl, Construction.state_of(map, air)) and not Construction.pre_ok(map, air + Vector2i(0, 5), fl, Construction.state_of(map, air + Vector2i(0, 5))))
	# --- items fall
	map.add_item(air + Vector2i(0, 3), {"id": "rock", "n": 1})
	check("a rock dropped into open air lands below", map.count_at(Vector2i(3, 6), "rock") >= 1 or map.count_at(map.landing(air + Vector2i(0, 3)), "rock") >= 1)
	# --- shooting down from a roof edge
	if roofed.x >= 0:
		var edge := Vector2i(-1, -1)
		var under := Vector2i(-1, -1)
		var out_dir := Vector2i.ZERO
		for y in range(w.base_rect.position.y, w.base_rect.end.y):
			for x in range(w.base_rect.position.x, w.base_rect.end.x):
				var c: Vector2i = map.shifted(Vector2i(x, y), 1)
				if not map.no_floor(c) and map.move_cost(c) > 0:
					for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
						var n: Vector2i = c + d * 2
						var g: Vector2i = map.shifted(n, -1)
						if map.no_floor(c + d) and map.no_floor(n) and map.move_cost(g) > 0:
							edge = c
							under = g
							out_dir = d
							break
				if edge.x >= 0:
					break
			if edge.x >= 0:
				break
		check("found a roof edge", edge.x >= 0)
		if edge.x >= 0:
			var sh = w.survivors[1]
			sh.position = map.center(edge)
			var m = w.spawn_monster("mon_zombie", under, false)
			m.target = null
			check("a zombie below is seen from the roof", w.seen_from_above(m, map.level_of(edge)))
			var gun := {"id": "m4a1", "n": 1, "loaded": 30, "ammo": Content.ammo_items_for(Content.gun_info("m4a1").ammo_types)[0]}
			sh.inventory.append(gun)
			sh.wield = sh.inventory.size() - 1
			sh.aim_level = 1.0
			var hp0: float = m.hp
			for i in 12:
				var ang: float = (w.view_pos(m, map.level_of(edge)) - sh.position).angle()
				Combat.fire(w, sh, ang)
			check("and can be shot from up there", m.hp < hp0 or not m.alive, [hp0, m.hp])
			check("AI sees it to shoot at", w.monster_below(sh.position, 20 * map.T, sh.cell()) == m or not m.alive)
			# rounds out over the edge fly on through the open air (it's no cover)
			m.position = map.center(map.nearest_passable(under + Vector2i(out_dir.y, out_dir.x) * 8))
			var short := 0
			for i in 20:
				var r: Dictionary = Combat._projectile(w, sh, sh.position, Vector2(out_dir), 12.0 * map.T)
				if r.hit == null and r.end.distance_to(sh.position) < 4.0 * map.T:
					short += 1
			check("shots from a roof aren't stopped by the open air past its edge", short == 0, short)
	# --- falling
	var faller = w.survivors[2] if w.survivors.size() > 2 else w.survivors[1]
	faller.position = map.center(air + Vector2i(0, 4))
	var hp1: float = faller.hp
	faller.fall_check()
	check("stepping into open air drops you a floor and hurts", map.level_of(faller.cell()) == 0 and faller.hp < hp1, [map.level_of(faller.cell()), hp1, faller.hp])
	# --- view
	w.set_view_z(1)
	check("the view goes up a floor", w.view_z == 1 and w.renderer.view_z == 1)
	w.set_view_z(0)
	# --- raids with floors
	var house := {}
	var lab := {}
	for l in Locations.candidates():
		var zs := {}
		for tt in l.tiles:
			zs[int(tt[2]) if tt.size() > 2 else 0] = true
		if house.is_empty() and zs.has(-1) and zs.has(1) and not l.get("lab", false):
			house = l
		if lab.is_empty() and l.get("lab", false):
			lab = l
	check("there are places with a basement and upstairs", not house.is_empty(), house.get("key", ""))
	check("labs are raid sites", not lab.is_empty(), lab.get("key", ""))
	for loc in [house, lab]:
		if loc.is_empty():
			continue
		var rng := RandomNumberGenerator.new()
		rng.seed = 7
		var pl: Dictionary = ExpMap.plan(loc, rng)
		var mp = MapData.new()
		mp.setup(pl.size.x, pl.size.y, Content.tileset.T, int(pl.zmin), int(pl.zmax))
		var t0 := Time.get_ticks_msec()
		var info: Dictionary = ExpMap.build(mp, pl, rng)
		var ms := Time.get_ticks_msec() - t0
		# locked doors are pried or smashed in play: open them for the check
		for i in mp.ter.size():
			if Content.ter_list[mp.ter[i]].contains("door") and Content.ter_list[mp.ter[i]].contains("locked"):
				mp.ter[i] = Content.tidx("t_door_metal_c")
		mp.end_batch()
		var links: Array = mp.stair_links()
		var deep := 0
		var reach_deep := false
		for l in links:
			deep = min(deep, mp.level_of(l[1]))
		for l in links:
			if mp.level_of(l[1]) == mp.zmin and mp.reachable(info.entry, l[1]):
				reach_deep = true
		print("  %s: floors %d..%d, %dx%d tiles per floor, %d stair links, %d ms, spawns %d" % [loc.key, mp.zmin, mp.zmax, mp.lw, mp.lh, links.size(), ms, info.spawns.size()])
		check("%s: built with all its floors" % loc.key, mp.zmin <= -1 and mp.zmax >= (1 if loc == house else 0), [mp.zmin, mp.zmax])
		check("%s: stairs join the floors" % loc.key, links.size() >= 2, links.size())
		check("%s: the lowest floor can be reached from the entry" % loc.key, reach_deep, deep)
	# --- a raid in the house: build it for real
	if not house.is_empty():
		var party: Array = [w.survivors[0], w.survivors[1]]
		for sv in party:
			w.detach_survivor(sv)
		var loc2: Dictionary = house.duplicate(true)
		loc2["distance_km"] = 1.0
		main.start_expedition({"loc": loc2, "members": party, "kind": "travel"})
		var sw = main.site_world
		check("the raid map has floors", sw.map.has_levels() and sw.view_z == 0)
		var any_below := false
		for m in sw.monsters:
			if sw.level_of(m) != 0:
				any_below = true
		print("  raid monsters: ", sw.monsters.size(), " some off the ground floor: ", any_below)
		run_ticks(sw, 3.0)
		check("the raid runs", sw.survivors.size() == 2)
	finish()
