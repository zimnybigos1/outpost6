## Shotgun pellets and ammo effects, climbing zombies, drawing several
## floors, and monster spawns on every floor.
extends "res://tests/lib/test_case.gd"
const Combat = preload("res://scripts/game/combat.gd")
const Locations = preload("res://scripts/game/locations.gd")




func kill_all(w) -> void:
	for m in w.monsters.duplicate():
		m.hp = 0.0
		m.die()


func run(main) -> void:
	var w = main.world
	var map = w.map
	w.horde.next_time = Game.time + 1e9
	kill_all(w)
	# --- ammo
	var a00: Dictionary = Content.ammo_info("shot_00")
	var slug: Dictionary = Content.ammo_info("shot_slug")
	check("00 buckshot fires 5 pellets, a slug one", a00.pellets == 5 and slug.pellets == 1, [a00.pellets, slug.pellets])
	check("buckshot spreads 3 degrees", a00.half_angle == 3.0, a00.half_angle)
	var hedp: Dictionary = Content.ammo_info("40x46mm_m433")
	check("40 mm HEDP carries its warhead effect", hedp.effects.has("AMMO_M433_HEDP") and Content.ammo_effects.has("AMMO_M433_HEDP"), hedp.effects)
	var s = w.survivors[0]
	var c0: Vector2i = map.nearest_passable(w.base_center + Vector2i(0, 8))
	s.position = map.center(c0)
	s.inventory.clear()
	# a shotgun at point blank: several pellets land
	var sg := {"id": "remington_870", "n": 1, "loaded": 1, "ammo": "shot_00", "mods": []}
	s.inventory.append(sg)
	s.wield = 0
	s.aim_level = 1.0
	s.recoil = 0.0
	var m = w.spawn_monster("mon_zombie_tough", c0 + Vector2i(2, 0), false)
	m.hp = 1000.0
	m.target = null
	var hp0: float = m.hp
	Combat.fire(w, s, 0.0)
	var dealt: float = hp0 - m.hp
	print("  buckshot at 2 tiles took ", dealt)
	check("buckshot at close range lands several pellets", dealt > Content.ammo_info("shot_00").damage * 1.5, dealt)
	m.hp = 0.0
	m.die()
	# 40 mm grenade: blast hurts the one beside the target too
	var gl := {"id": "m79", "n": 1, "loaded": 1, "ammo": "40x46mm_m433", "mods": []}
	s.inventory.append(gl)
	s.wield = s.inventory.size() - 1
	var m1 = w.spawn_monster("mon_zombie", c0 + Vector2i(6, 0), false)
	var m2 = w.spawn_monster("mon_zombie", c0 + Vector2i(6, 1), false)
	m1.hp = 500.0
	m2.hp = 500.0
	# (a shot can still miss and land too far off: up to six tries)
	for i in 6:
		gl.loaded = 1
		s.recoil = 0.0
		Combat.fire(w, s, 0.0)
		if m2.hp < 500.0:
			break
	check("a 40 mm grenade blast hurts the one beside the target", m2.hp < 500.0, m2.hp)
	m1.hp = 0.0
	m1.die()
	m2.hp = 0.0
	m2.die()
	# dragon's breath sets fire
	var sg2 := {"id": "remington_870", "n": 1, "loaded": 1, "ammo": "shot_dragon", "mods": []}
	s.inventory.append(sg2)
	s.wield = s.inventory.size() - 1
	s.recoil = 0.0
	Combat.fire(w, s, 0.0)
	var fire := false
	for k in w.fields.cells:
		if w.fields.cells[k].has("fd_fire"):
			fire = true
	check("dragon's breath leaves fire behind it", fire)
	# --- UI
	var hud = main.hud
	check("Debug sits in the bottom bar", hud.debug_btn != null and hud.debug_btn.get_parent() == hud.menu_btns["Building"].get_parent())
	check("floor arrows in the top bar, next to Emergency", hud.floor_btns.size() == 2 and hud.floor_btns[0].get_parent() == hud.emergency_btn.get_parent())
	var ev := InputEventAction.new()
	ev.action = "floor_up"
	ev.pressed = true
	Game.set_controlled(null)
	w._unhandled_input(ev)
	check("PageUp shows the floor above", w.view_z == 1, w.view_z)
	w.set_view_z(0)
	# all skills listed
	var box := VBoxContainer.new()
	hud.add_child(box)
	if hud.has_method("_fill_more"):
		hud._fill_more(box, s)
	# --- floors drawn like Cataclysm: actors keep their floor's node
	w._sort_floors()
	check("actors sit in their floor's node", s.get_parent() == w.floor_nodes.get(0))
	w.set_view_z(1)
	var fn: Node2D = w.floor_nodes[0]
	check("from upstairs the ground floor shows, tinted, below", fn.visible and fn.z_index < 0 and fn.modulate.r < 0.95, [fn.visible, fn.z_index, fn.modulate])
	w.set_view_z(0)
	# --- climbing a pile of bodies to someone on a roof
	# (a solid roofed block out in the open, the survivor in the
	# middle of its roof, out of reach from below)
	var edge := Vector2i(-1, -1)
	var stand := Vector2i(-1, -1)
	var wall_t := "t_brick_wall" if Content.ter_idx.has("t_brick_wall") else "t_wall"
	for tries in 400:
		var c: Vector2i = w.base_center + Vector2i(w.rng.randi_range(-30, 30), w.rng.randi_range(-30, 30))
		var ok := true
		for dy in range(-3, 4):
			for dx in range(-3, 4):
				var q: Vector2i = c + Vector2i(dx, dy)
				if not map.passable_z(q) or map.indoors(q) or map.has_furn(q) or not map.no_floor(map.shifted(q, 1)):
					ok = false
		if not ok:
			continue
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				map.set_ter(c + Vector2i(dx, dy), wall_t)
		if map.move_cost(map.shifted(c, 1)) > 0:
			edge = map.shifted(c, 1)
			stand = c + Vector2i(2, 0)
			break
	check("found a wall with a roof on top", edge.x >= 0)
	if edge.x >= 0:
		# nobody else around; the one survivor on the roof, the others far away
		for sv in w.survivors:
			sv.position = map.center(w.entry_cell())
			sv.job = null
		var up = w.survivors[1]
		up.position = map.center(edge)
		var zs: Array = []
		for i in 6:
			var z = w.spawn_monster("mon_zombie", stand, false)
			z.position = map.center(stand) + Vector2(randf_range(-6, 6), randf_range(-6, 6))
			zs.append(z)
		# the others are reachable on the ground: a horde goes for them first
		zs[0].horde = true
		zs[0]._think()
		zs[0].horde = false
		check("a reachable survivor comes first", zs[0].target != up and zs[0].target != null, zs[0].target.sname if zs[0].target != null else "none")
		# now only the one on the roof is left
		for sv in w.survivors:
			if sv != up:
				sv.alive = false
		for z in zs:
			z._think()
		check("then the one up on the roof: they climb", zs[0].target == up and zs[0].climbing, [zs[0].target, zs[0].climbing])
		var t := 0.0
		var climbed := false
		while t < 20.0 and not climbed:
			for z in zs:
				z.tick(0.05)
				if map.level_of(z.cell()) == 1:
					climbed = true
			t += 0.05
		check("a pile of 6 gets one up onto the roof", climbed, t)
		# fewer than 5 can't
		for z in zs:
			z.hp = 0.0
			z.die()
		for c in w.corpses.duplicate():
			w.remove_corpse(c)
		clear_corpse_items(w)
		var few: Array = []
		for i in 3:
			few.append(w.spawn_monster("mon_zombie", stand, false))
		for z in few:
			z._think()
		t = 0.0
		climbed = false
		while t < 15.0 and not climbed:
			for z in few:
				z.tick(0.05)
				if map.level_of(z.cell()) == 1:
					climbed = true
			t += 0.05
		check("three alone can't climb", not climbed)
		for sv in w.survivors:
			sv.alive = true
	# --- static spawns on every floor of a lab
	var lab := {}
	for l in Locations.candidates():
		if l.key == "4x4_microlab_surface":
			lab = l.duplicate(true)
	lab["distance_km"] = 3.0
	var party: Array = [w.survivors[0]]
	w.detach_survivor(w.survivors[0])
	var t0 := Time.get_ticks_msec()
	main.start_expedition({"loc": lab, "members": party, "kind": "travel"})
	var sw = main.site_world
	print("  lab built in ", Time.get_ticks_msec() - t0, " ms")
	var below := 0
	var sci := 0
	for mm in sw.monsters:
		if sw.level_of(mm) < 0:
			below += 1
			if str(mm.mtype.get("id", "")).contains("scien") or str(mm.mtype.get("id", "")).contains("lab"):
				sci += 1
	print("  lab monsters: ", sw.monsters.size(), " below ground ", below, " scientists/security ", sci)
	check("the lab has monsters below ground", below >= 5, below)
	check("lab staff among them", sci >= 1, sci)
	finish()


## (Bodies are corpse items now: clear those too, so the next pile starts from nothing.)
func clear_corpse_items(w) -> void:
	for i in w.map.items.keys():
		var arr: Array = w.map.items[i]
		for it in arr.duplicate():
			if str(it.id).begins_with("corpse_"):
				arr.erase(it)
		if arr.is_empty():
			w.map.items.erase(i)
	w.map._free_cache.clear()
