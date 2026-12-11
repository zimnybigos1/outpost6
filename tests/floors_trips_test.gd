## Sound and melee across floors, group climbing, trip timers, the debug
## see-everything, CBN spawn levels, raid noise waves, unpacking, scouting
## rations, and trip estimates.
## suites: core cbn (the checks marked "if cbn()" are on Cataclysm's own content)
extends "res://tests/lib/test_case.gd"
const Combat = preload("res://scripts/game/combat.gd")
const Locations = preload("res://scripts/game/locations.gd")
const Needs = preload("res://scripts/game/needs.gd")
const Medicine = preload("res://scripts/game/medicine.gd")
const TravelFood = preload("res://scripts/game/travel_food.gd")
const Jobs = preload("res://scripts/game/jobs.gd")




func kill_all(w) -> void:
	for m in w.monsters.duplicate():
		m.hp = 0.0
		m.die()
	for c in w.corpses.duplicate():
		w.remove_corpse(c)
	clear_corpse_items(w)


## A solid 3x3 block of wall out in the open, roofed on top: a roof edge,
## the ground outside it, and the middle of the roof (out of reach from below).
func roof_edge(w) -> Dictionary:
	var map = w.map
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
		var top: Vector2i = map.shifted(c + Vector2i(1, 0), 1)
		if map.move_cost(top) <= 0:
			continue
		return {"wall": c + Vector2i(1, 0), "edge": top, "stand": c + Vector2i(2, 0), "back": map.shifted(c, 1), "d": Vector2i(1, 0)}
	return {}


func run(main) -> void:
	var w = main.world
	for vh in w.vehicles.duplicate():
		w.remove_vehicle(vh)   # (the starting cart: out of the way of the test layouts)
	var map = w.map
	Settings.debug_mode = false
	# --- no zombies waiting at the start, no patrols
	check("no static zombies at the start of the game", w.monsters.size() == 0, w.monsters.size())
	var js: Script = load("res://scripts/game/jobs.gd")
	check("patrolling is gone", not js.get_script_constant_map().has("PatrolJob") and js.get_script_constant_map().has("IdleJob"))
	w.horde.next_time = Game.time + 1e9
	kill_all(w)
	# --- estimates
	check("estimates, not counts", w.hud_estimate(2) == "one or two" and w.hud_estimate(37) == "dozens" and w.hud_estimate(250) == "hundreds", [w.hud_estimate(2), w.hud_estimate(37), w.hud_estimate(250)])
	# --- sounds from another floor are placed under the view and muffled
	var re := roof_edge(w)
	check("found a roof edge", not re.is_empty())
	if not re.is_empty():
		w.set_view_z(0)
		check("a sound upstairs is a floor off the view", Sound.floor_gap(map.center(re.edge)) == 1, Sound.floor_gap(map.center(re.edge)))
		check("a sound here is on the view's floor", Sound.floor_gap(map.center(re.stand)) == 0)
		var sp: Vector2 = map.shifted_px(map.center(re.edge), 0)
		check("muffled sounds play where they show from this floor", sp.distance_to(map.center(re.wall)) < 1.0, [sp, map.center(re.wall)])
	# --- melee one floor apart, at half reach
	if not re.is_empty():
		for sv in w.survivors:
			sv.position = map.center(w.entry_cell())
			sv.job = null
		var up = w.survivors[1]
		up.position = map.center(re.edge)
		up.inventory.clear()
		up.wield = -1
		var z = w.spawn_monster("mon_zombie", re.stand, false)
		z.hp = 500.0
		var need: float = w.melee_need(up, z)
		check("a zombie by the wall is in reach from the roof edge", need <= 1.0, need)
		var ang: float = (w.view_pos(z, 1) - up.position).angle()
		check("a swing down over the edge finds it", w.melee_target(up, ang, up.melee_reach(), 0.9) == z)
		var hp0: float = z.hp
		for i in 12:
			Combat.melee(w, up, z)
		check("blows land on it below", z.hp < hp0, [hp0, z.hp])
		# and it claws back at the one on the edge
		up.hp = up.max_hp
		var uhp: float = up.hp
		z.target = up
		z.attack_cd = 0.0
		var swings := 0
		for i in 200:
			var cd0: float = z.attack_cd
			z.tick(0.05)
			if z.attack_cd > cd0 + 0.01:
				swings += 1
			if up.hp < uhp:
				break
		print("  zombie swung %d times, need %.2f, same=%s" % [swings, w.melee_need(z, up), map.same_level(z.cell(), up.cell())])
		check("the zombie below goes for the one in reach on the edge", z.target == up, z.target.sname if z.target != null else "none")
		check("and hits them", up.hp < uhp, [uhp, up.hp])
		# one step back from the edge: out of reach
		up.position = map.center(re.back)
		check("a step back from the edge is out of reach", w.melee_need(up, z) > 1.0, w.melee_need(up, z))
		up.hp = up.max_hp
		z.hp = 0.0
		z.die()
		kill_all(w)
	# --- climbing: the ones past the pile all go up together, smoothly
	if not re.is_empty():
		var up = w.survivors[1]
		up.position = map.center(re.back)
		for sv in w.survivors:
			if sv != up:
				sv.alive = false
		var spots: Array = []
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				var c: Vector2i = re.stand + Vector2i(dx, dy)
				if map.passable_z(c) and map.same_level(c, re.stand):
					spots.append(c)
		var zs: Array = []
		for i in 10:
			var zc: Vector2i = spots[i % spots.size()]
			zs.append(w.spawn_monster("mon_zombie", zc, false))
		for zz in zs:
			zz._think()
		var most_at_once := 0
		var jump := 0.0
		var last := {}
		var t := 0.0
		while t < 40.0:
			for zz in zs:
				zz.tick(0.05)
			w._separate_monsters(0.05)
			var now := 0
			for zz in zs:
				if zz.is_climbing():
					now += 1
				var vp: Vector2 = w.view_pos(zz, 1)
				if last.has(zz) and (zz.is_climbing() or map.level_of(zz.cell()) == 1) and last[zz][1]:
					jump = max(jump, vp.distance_to(last[zz][0]))
				last[zz] = [vp, zz.is_climbing()]
			most_at_once = max(most_at_once, now)
			t += 0.05
		var on_top := zs.filter(func(q): return map.level_of(q.cell()) == 1).size()
		print("  climbed %d of 10, %d at once, biggest step %.1f px" % [on_top, most_at_once, jump])
		check("all but the pile climb (10 zombies: 5 go up)", on_top >= 4 and on_top <= 5, on_top)
		check("they climb together, not one at a time", most_at_once >= 3, most_at_once)
		check("smoothly: no jumps on the way up", jump < map.T * 0.6, jump)
		for sv in w.survivors:
			sv.alive = true
		kill_all(w)
	# --- the trip clock starts when the last of them is off the map
	var loc := {}
	for l in Locations.candidates():
		if l.kind == "houses":
			loc = l.duplicate(true)
			break
	loc["distance_km"] = 4.0
	var s0 = w.survivors[0]
	w.expl.send_expedition(loc, [s0], {})
	var g: Dictionary = w.expl.groups[w.expl.groups.size() - 1]
	var dur: float = g.until - g.left
	Game.time += 3000.0
	w.expl.tick()
	check("the clock waits while they walk out", g.walking_out and s0 in w.survivors)
	w.detach_survivor(s0)
	w.expl.tick()
	check("then runs from when the last one left", not g.walking_out and absf(g.left - Game.time) < 1.0 and absf(g.until - g.left - dur) < 1.0, [g.left, Game.time, g.until - g.left, dur])
	w.expl.groups.erase(g)
	w.attach_survivor(s0, w.arrival_cell())
	# --- setting out is noticed at the base
	var att0: float = w.horde.attention
	w.horde.party_left(2)
	check("a party setting out draws a little attention", w.horde.attention > att0, w.horde.attention - att0)
	# --- scouting: half rations from the pack
	var full: Dictionary = TravelFood.need_each(4.0, 1.0)
	var half: Dictionary = TravelFood.need_each(4.0, TravelFood.scout_mult())
	check("scouts need half the food and water", absf(half.kcal - full.kcal * 0.5) < 1.0 and absf(half.quench - full.quench * 0.5) < 1.0, [half, full])
	var sc = w.survivors[2]
	sc.inventory.clear()
	sc.wield = -1
	sc.kcal_deficit = 0.0
	sc.thirst = 0.0
	for i in 12:
		sc.inventory_add({"id": "water_clean", "n": 1})
	sc.inventory_add({"id": "pemmican", "n": 10})
	var k0: Dictionary = TravelFood.carried_by(sc)
	w.expl.send_scouts([sc], 8.0, {sc: {}})
	var gs: Dictionary = w.expl.groups[w.expl.groups.size() - 1]
	gs.walking_out = false
	w.detach_survivor(sc)
	gs.left = Game.time
	Game.time += 8.0 * 3600.0
	gs.until = Game.time
	var hours: float = (gs.until - gs.left) / 3600.0
	w.expl.tick()
	await get_tree().process_frame
	var left_k := 0.0
	if is_instance_valid(sc):
		for it in sc.inventory + sc.carrying:
			left_k += TravelFood.value(it).x * int(it.n)
	var ate: float = k0.kcal - left_k
	var r: float = float(Content.balance().get("needs", {}).get("kcal_per_day", 2500)) / 24.0
	print("  scouts out %.1f h ate %.0f kcal (full rate would be %.0f)" % [hours, ate, r * hours])
	if cbn():   # (Cataclysm's own content)
		check("scouts eat from their packs at about half rate", ate > r * hours * 0.35 and ate < r * hours * 0.5 + 500.0, [ate, r * hours])
	check("and put what's left away when back", sc.job != null and sc.job.label == "Putting supplies away" if is_instance_valid(sc) and sc in w.survivors else false, sc.job_text if is_instance_valid(sc) else "gone")
	if is_instance_valid(sc):
		sc._cancel_job()
	# --- unpacking: the contents go on the floor
	var pkg := ""
	var kit := ""
	for id in Content.items:
		if pkg == "" and Needs.is_food_package(id) and not Needs.unpack(id, w.rng).is_empty():
			pkg = id
		if kit == "" and Medicine.use_label(id) == "Unpack":
			kit = id
	var u = w.survivors[w.survivors.size() - 1]
	u.position = map.center(map.nearest_passable(w.base_center + Vector2i(3, 3)))
	if pkg != "":
		u.inventory.clear()
		u.wield = -1
		u.inventory_add({"id": pkg, "n": 1})
		var before: int = map.items.get(map.idx(u._drop_cell()), []).size()
		u.use_item(0)
		var after: int = map.items.get(map.idx(u._drop_cell()), []).size()
		check("opening a %s puts what's in it on the floor" % pkg, u.inventory.is_empty() and after > before, [u.inventory.map(func(x): return x.id), before, after])
	if kit != "":
		u.inventory.clear()
		u.wield = -1
		u.inventory_add({"id": kit, "n": 1})
		var before2: int = map.items.get(map.idx(u._drop_cell()), []).size()
		u.use_item(0)
		check("unpacking a %s puts its contents on the floor" % kit, u.inventory.is_empty() and map.items.get(map.idx(u._drop_cell()), []).size() > before2, u.inventory.map(func(x): return x.id))
	# --- no hoarding: what they took on their own goes back when they're done
	u.inventory.clear()
	u.wield = -1
	u.priorities = {"combat": 0, "build": 0, "craft": 0, "haul": 0}
	u.kcal_deficit = 0.0
	u.thirst = 0.0
	u.fatigue = 0.0
	u.job = null
	var home: Vector2i = map.nearest_passable(w.base_center + Vector2i(-4, 2))
	u.inventory_add({"id": "pemmican", "n": 3, "auto_tool": true, "from": [home.x, home.y]})
	u.inventory_add({"id": "rock", "n": 1})   # one you gave them: stays
	var t2 := 0.0
	while t2 < 60.0 and u.inventory.any(func(x): return x.id == "pemmican"):
		w._tick(0.1)
		t2 += 0.1
	check("food they didn't finish goes back", not u.inventory.any(func(x): return x.id == "pemmican"), [u.inventory.map(func(x): return x.id), u.job_text])
	check("what you gave them stays", u.inventory.any(func(x): return x.id == "rock"))
	# ammo for a gun they carry stays with them
	u.inventory.clear()
	u.inventory_add({"id": "glock_19", "n": 1, "loaded": 0, "ammo": "9mm", "mods": []})
	u.inventory_add({"id": "9mm", "n": 30, "auto_tool": true, "from": [home.x, home.y]})
	u.job = null
	for i in 200:
		w._tick(0.1)
	check("ammo for their gun stays", u.inventory.any(func(x): return x.id == "9mm"), u.inventory.map(func(x): return x.id))
	# --- debug: see everything
	Settings.debug_mode = true
	w.set_see_all(true)
	check("see everything: no darkness", not w.lighting.visible)
	w.set_see_all(false)
	check("and back", w.lighting.visible)
	Settings.debug_mode = false
	# --- raids: only noise brings more of them, and it stays on the raid
	var party: Array = [w.survivors[0], w.survivors[1]]
	for sv in party:
		w.detach_survivor(sv)
	main.start_expedition({"loc": loc, "members": party, "kind": "travel"})
	var site = main.site_world
	kill_all(site)
	site.site.attention = 0.0
	var base_att: float = w.horde.attention
	var waves0: int = site.site.waves
	for i in 400:
		site._site_tick(1.0)   # a few game hours of silence
	check("a silent party draws no waves", site.site.waves == waves0 and site.monsters.is_empty(), site.site.waves)
	for i in 12:
		site.noise(party[0].position, 40.0, 110.0)   # gunshots
	check("raid noise builds the site's attention", float(site.site.attention) > 5.0, site.site.attention)
	check("but not the base's", absf(w.horde.attention - base_att) < 0.001, [base_att, w.horde.attention])
	var tt := 0
	while site.site.waves == waves0 and tt < 3000:
		site._site_tick(1.0)
		tt += 1
		if tt % 25 == 0:   # (a wave is a matter of chance: they keep shooting till one comes)
			site.noise(party[0].position, 40.0, 110.0)
	check("noise brings a wave", site.site.waves > waves0 and site.monsters.size() > 0, [site.site.waves, site.monsters.size()])
	# fog: see everything on a raid
	Settings.debug_mode = true
	site.set_see_all(true)
	check("see everything lifts the raid's fog", site.fog.reveal_all)
	site.set_see_all(false)
	check("and puts it back", not site.fog.reveal_all)
	Settings.debug_mode = false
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
