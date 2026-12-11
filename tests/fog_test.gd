## Fog of war: line of sight, light, memory, AI awareness, and the loot
## screen.
extends "res://tests/lib/test_case.gd"
const LootPanel = preload("res://scripts/ui/loot_panel.gd")




func run(main) -> void:
	var w = main.world
	var map = w.map
	w.horde.next_time = Game.time + 1e9
	for m in w.monsters.duplicate():
		m.hp = 0.0
		m.die()
	while Game.hour_of_day() < 11.0 or Game.hour_of_day() > 13.0:
		Game.time += 1800.0
	w.lighting._recompute()
	var o: Vector2i = Vector2i(w.base_rect.end.x + 8, w.base_center.y)
	for y in range(-12, 13):
		for x in range(-6, 30):
			var c := o + Vector2i(x, y)
			if map.in_bounds(c):
				map.set_furn(c, "")
				map.set_ter(c, "t_grass")
				map.items.erase(map.idx(c))
	# a wall with the monster behind it
	for y in range(-6, 7):
		map.set_ter(o + Vector2i(5, y), "t_wall")
	for s in w.survivors:
		s.position = map.center(map.nearest_passable(w.base_center))
		s._cancel_job()
	var a = w.survivors[0]
	a.position = map.center(o)
	w.start_fog()
	check("you see where you stand", w.can_see(o))
	check("in the open, you see far", w.can_see(o + Vector2i(0, 10)))
	check("not through a wall", not w.can_see(o + Vector2i(8, 0)))
	var z = w.spawn_monster("mon_zombie", o + Vector2i(8, 0), false)
	w.fog.update_now()
	check("a zombie behind the wall is hidden", not z.visible)
	check("and nobody reacts to it", w.nearest_monster(a.position, 20 * map.T, a.cell()) == null)
	# close enough to hear it through the wall (4 tiles)
	a.position = map.center(o + Vector2i(4, 0))
	w.fog.update_now()
	check("a zombie close behind the wall is heard (shown)", z.visible and not w.can_see(z.cell()))
	a.position = map.center(o)
	w.fog.update_now()
	map.add_item(o + Vector2i(9, 0), {"id": "rag", "n": 3})
	var lp = LootPanel.new(main.hud, [a], "raid")
	check("the loot screen leaves out unexplored tiles", not lp._site_items().has("rag"))
	# walk round the wall: seen, and then remembered
	a.position = map.center(o + Vector2i(8, 8))
	w.fog.update_now()
	check("round the corner: the zombie is seen", z.visible and w.can_see(z.cell()))
	check("loot there now listed", lp._site_items().has("rag"))
	a.position = map.center(o)
	w.fog.update_now()
	check("back behind the wall: remembered, not seen", w.has_seen(o + Vector2i(9, 0)) and not w.can_see(o + Vector2i(9, 0)))
	# night: dark tiles out of reach of light aren't seen
	while Game.hour_of_day() < 0.5 or Game.hour_of_day() > 2.0:
		Game.time += 1800.0
	for s in w.survivors:
		s.inventory = s.inventory.filter(func(it): return load("res://scripts/world/lighting.gd").item_lum_on(it) <= 0.0)
	w.lighting._recompute()
	w.fog.update_now()
	check("at night, far dark ground isn't seen", not w.can_see(o + Vector2i(0, 10)), w.light_at(o + Vector2i(0, 10)))
	check("but right next to you is", w.can_see(o + Vector2i(1, 0)))
	# smooth line of sight: the same rules, the picture from lights at the
	# survivors' exact positions
	while Game.hour_of_day() < 11.0 or Game.hour_of_day() > 13.0:
		Game.time += 1800.0
	w.lighting._recompute()
	Settings.smooth_fog = true
	w.fog.apply_smooth()
	a.position = map.center(o)
	w.fog.update_now()
	w.fog._process(0.016)
	var party_n: int = w.survivors.filter(func(sv): return sv.alive and not sv.hostile).size()
	# (survivors right next to each other share one light)
	var spots: Array = []
	for s in w.survivors:
		if s.alive and not s.hostile and not spots.any(func(p): return p.distance_to(s.position) < w.map.T * 0.6):
			spots.append(s.position)
	check("smooth: a light per survivor (side by side they share one)", w.fog._lights.size() == spots.size() and spots.size() <= party_n, [w.fog._lights.size(), spots.size(), party_n])
	check("smooth: occluders built for the walls", w.fog._occ_root.get_child_count() > 0)
	check("smooth: the lights stand where the survivors are", w.fog._lights[0].position == w.survivors[0].position)
	check("smooth: a zombie behind the wall stays hidden", not z.visible)
	a.position = map.center(o + Vector2i(8, 8))
	w.fog.update_now()
	check("smooth: round the corner it's seen", z.visible)
	# the ray the picture uses: blocked straight through the wall, clear round it
	var zt: Vector2 = z.position / float(map.T)
	check("smooth: no clear line through the wall", not w.fog._clear(Vector2(o) + Vector2(0.5, 0.5), zt))
	check("smooth: a clear line round the end of it", w.fog._clear(Vector2(o + Vector2i(8, 8)) + Vector2(0.5, 0.5), zt))
	Settings.smooth_fog = false
	w.fog.apply_smooth()
	check("smooth off again: tiles", w.fog.material == null)
	# the base has no fog
	w.fog.queue_free()
	w.fog = null
	check("at the base everything is visible", w.can_see(o + Vector2i(8, 0)))
	finish()
