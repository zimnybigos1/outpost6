## Stairs and ladders in the right-click menu: "Go up" / "Go down" (both on
## a ladder that goes both ways), done at once under direct control, as a
## walk to the floor there otherwise, by everyone selected. Also the
## "in N containers" wording for a liquid kept in more than one kind.
extends "res://tests/lib/test_case.gd"
const Supplies = preload("res://scripts/game/supplies.gd")
const Construction = preload("res://scripts/game/construction.gd")


func ticks(w, secs: float, until: Callable = func(): return false) -> void:
	for i in int(secs * 2):
		for k in 15:
			w._tick(1.0 / 30.0)
		if i % 8 == 0:
			await get_tree().process_frame
		if until.call():
			break


func acts(hud) -> Array:
	return hud._ctx_actions.map(func(a): return a[1])


func run(main) -> void:
	var w = main.world
	var map = w.map
	var hud = main.hud
	w.horde.next_time = Game.time + 1e9
	for m in w.monsters.duplicate():
		m.hp = 0.0
		m.die()
	for o in w.survivors:
		o.fatigue = 0.0
		o.sleeping = false
	var s = w.survivors[0]
	# stairs up from an indoor floor to the roof
	var spot := Vector2i(-1, -1)
	for y in range(w.base_rect.position.y, w.base_rect.end.y):
		for x in range(w.base_rect.position.x, w.base_rect.end.x):
			var c := Vector2i(x, y)
			if spot.x < 0 and map.ti(c).roof != "" and map.move_cost(c) > 0 and not map.has_furn(c) and map.move_cost(map.shifted(c, 1)) > 0 \
					and map.region(c) == map.region(s.cell()):
				spot = c
	check("an indoor spot under a roof", spot.x >= 0)
	if spot.x < 0:
		finish()
		return
	var top: Vector2i = map.shifted(spot, 1)
	map.set_ter(spot, "t_wood_stairs_up")
	map.set_ter(top, "t_wood_stairs_down")
	w.on_tile_rebuilt(spot)
	w.on_tile_rebuilt(top)

	hud.open_context(s, spot)
	check("stairs up: Go up, not Go down", "stairs_up" in acts(hud) and not "stairs_down" in acts(hud), acts(hud))
	hud.open_context(s, top)
	check("stairs down: Go down, not Go up", "stairs_down" in acts(hud) and not "stairs_up" in acts(hud), acts(hud))

	# a ladder that goes both ways: both
	var below: Vector2i = map.shifted(spot, -1)
	if below.x >= 0:
		map.set_ter(below, "t_floor")
		map.set_ter(spot, "t_ladder_up_down")
		w.on_tile_rebuilt(spot)
		w.on_tile_rebuilt(below)
		hud.open_context(s, spot)
		check("a ladder up and down: both", "stairs_up" in acts(hud) and "stairs_down" in acts(hud), acts(hud))
		check("…its labels", hud._ctx.get_item_text(hud._ctx.get_item_index(hud._ctx_actions.map(func(a): return a[1]).find("stairs_up"))) == tr("Go up"))
		var dn: Vector2i = map.stair_target(spot, -1)
		check("…down leads to the floor below", dn.x >= 0 and map.level_of(dn) == map.level_of(spot) - 1, dn)
		map.set_ter(spot, "t_wood_stairs_up")
		map.set_ter(below, "t_rock")
		w.on_tile_rebuilt(spot)
		w.on_tile_rebuilt(below)
	else:
		print("  (no floor below the base: the both-ways ladder skipped)")

	# under direct control, next to it: straight up
	var beside: Vector2i = map.nearest_passable(spot + Vector2i(1, 0))
	s.position = map.center(beside)
	s.clear_path()
	Game.set_controlled(s)
	hud._ctx_do([s, "stairs_up", spot, ""])
	check("under control: up at once", map.level_of(s.cell()) == map.level_of(spot) + 1, [s.cell(), map.level_of(s.cell())])
	hud._ctx_do([s, "stairs_down", top, ""])
	check("…and back down", map.level_of(s.cell()) == map.level_of(spot), map.level_of(s.cell()))
	# too far for whoever you're controlling: nothing happens
	var far: Vector2i = map.nearest_passable(spot + Vector2i(6, 0))
	s.position = map.center(far)
	hud._ctx_do([s, "stairs_up", spot, ""])
	check("under control, too far: stays", map.level_of(s.cell()) == map.level_of(spot))
	Game.set_controlled(null)

	# not controlled: an order to walk up there
	hud._ctx_do([s, "stairs_up", spot, ""])
	await ticks(w, 40.0, func(): return map.level_of(s.cell()) == map.level_of(spot) + 1)
	check("an order: walks over and up", map.level_of(s.cell()) == map.level_of(spot) + 1, [s.cell(), map.level_of(s.cell())])

	# several selected: everyone goes
	var group: Array = w.survivors.filter(func(g): return g.alive).slice(0, 3)
	for g in group:
		g.position = map.center(map.nearest_passable(spot + Vector2i(2, 2)))
		g.clear_path()
	hud.open_group_context(group, spot)
	var gi: int = acts(hud).find("stairs_up")
	check("several selected: Go up (everyone)", gi >= 0 and hud._ctx.get_item_text(hud._ctx.get_item_index(gi)).contains(tr("  (everyone)")), acts(hud))
	if gi >= 0:
		hud._on_ctx(gi)
	# (each gets there; once there, they're free to go back to work)
	var got := {}
	await ticks(w, 120.0, func():
		for g in group:
			if map.level_of(g.cell()) == map.level_of(spot) + 1:
				got[g] = true
		return got.size() == group.size())
	check("…and they all go up", got.size() == group.size(), [got.size(), group.map(func(g): return [g.sname, g.job_text, map.level_of(g.cell()), g.cell()])])

	# a liquid in more than one kind of container: just how many
	check("in one kind: named", Supplies.in_text({"bottle_plastic": 3}).contains(Content.item_name("bottle_plastic", 3)))
	check("in more than one kind: 'in 4 containers'", Supplies.in_text({"bottle_plastic": 3, "jar_glass": 1}) == Lang.t("in %d containers") % 4, Supplies.in_text({"bottle_plastic": 3, "jar_glass": 1}))

	# building stairs: a wooden staircase goes up (stairs down on the floor
	# above), mining down needs a pickaxe and leaves stairs up below
	var up_c: Dictionary = Content.constructions.get("constr_wood_stairs_up", {})
	var dn_c: Dictionary = Content.constructions.get("constr_mine_downstair", {})
	check("two stair blueprints: up, and mined down with a pickaxe", not up_c.is_empty() and not dn_c.is_empty()
		and str(dn_c.get("tools", [])).contains("pickaxe") and not Content.constructions.has("constr_wood_stairs_down"))
	var sp: Vector2i = map.nearest_passable(w.base_center + Vector2i(8, 8))
	map.set_furn(sp, "")
	map.set_ter(sp, "t_dirt")
	check("…the staircase can go on the ground", Construction.pre_ok(map, sp, up_c, Construction.state_of(map, sp)))
	Construction.complete(w, sp, up_c, w.rng)
	check("…it builds stairs up here, stairs down above, both usable", map.ter_id(sp) == "t_wood_stairs_up" and map.ter_id(map.shifted(sp, 1)) == "t_wood_stairs_down"
		and map.goes_up(sp) and map.goes_down(map.shifted(sp, 1)), [map.ter_id(sp), map.ter_id(map.shifted(sp, 1))])
	var sp2: Vector2i = map.nearest_passable(w.base_center + Vector2i(-8, 8))
	map.set_furn(sp2, "")
	map.set_ter(sp2, "t_dirt")
	check("…mining down can start on the ground", Construction.pre_ok(map, sp2, dn_c, Construction.state_of(map, sp2)))
	Construction.complete(w, sp2, dn_c, w.rng)
	check("…mining down: stairs down here, stairs up below", map.ter_id(sp2) == "t_stairs_down" and map.ter_id(map.shifted(sp2, -1)) == "t_stairs_up"
		and map.goes_down(sp2) and map.goes_up(map.shifted(sp2, -1)), [map.ter_id(sp2), map.ter_id(map.shifted(sp2, -1))])
	finish()
