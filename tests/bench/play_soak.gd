## A colony played by a simple "player" for N days (--days=N): every day it
## designates trees, rocks and plants, places a few blueprints, queues some
## crafting, sends scouts and raids to what they found, answers events,
## calls the emergency when a horde comes, and saves and reloads now and
## then. It reports script errors, survivors stuck for hours, the most
## common job failures and what the colony got done.
## --hourly prints what everyone is doing each hour; --save=NAME saves the
## colony at the end (for bench/ui_tour --load=NAME).
##   godot --headless --path . -- --autostart --seed=N [--no-cbn] --test=bench/play_soak --days=8 [--hourly]
extends Node

const Jobs = preload("res://scripts/game/jobs.gd")
const SaveGame = preload("res://scripts/game/save_game.gd")

var main
var world
var rng := RandomNumberGenerator.new()
var stats := {"blueprints": 0, "built": 0, "scouts": 0, "raids": 0, "saves": 0, "designated": 0}


func run(m) -> void:
	main = m
	world = main.world
	var days := 6.0
	var hourly := false
	for a in OS.get_cmdline_user_args():
		if a == "--hourly":
			hourly = true
		if a.begins_with("--days="):
			days = float(a.substr(7))
	rng.seed = 1234
	var before: int = Game.debug_log.size()
	var t_end: float = Game.time + days * 86400.0
	var dt := 1.0 / 20.0
	var i := 0
	var stuck := {}
	var last_h := -1
	var last_day := -1
	while Game.time < t_end and world.survivors.any(func(s): return s.alive):
		if main.site_world != null:
			await _raid()
			continue
		world._tick(dt)
		if not world.events.pending.is_empty():
			world.events.answer(rng.randf() < 0.5)
		if world.horde.active and not world.emergency:
			world.set_emergency(true)
		elif not world.horde.active and world.emergency and not world.monsters.any(func(m): return m.alive and m.is_threat()):
			world.set_emergency(false)
		i += 1
		if i % 40 == 0:
			await get_tree().process_frame
		var h := int(Game.time / 3600.0)
		if h == last_h:
			continue
		last_h = h
		if hourly:
			print("H %02d  %s" % [h % 24, str(world.survivors.filter(func(x): return x.alive).map(func(x): return "%s: %s%s" % [x.sname.get_slice(" ", 0), x.job_text, "" if x.job == null else " [%s]" % x.job.kind]))])
		for s in world.survivors:
			if not s.alive:
				continue
			var key := "%s|%s" % [s.job_text, s.cell()]
			if stuck.get(s.sname, ["", 0])[0] == key:
				stuck[s.sname][1] += 1
				if stuck[s.sname][1] == 4 and not s.sleeping:
					print("STUCK? %s: '%s' at %s for 4 h  (job %s step %s, hp %d/%d, effects %s, in vehicle %s)" % [s.sname, s.job_text, s.cell(),
						s.job.kind if s.job != null else "none", s.job.phase if s.job != null else "-", s.hp, s.max_hp, str(s.effects.keys()), s.in_vehicle != null])
			else:
				stuck[s.sname] = [key, 0]
		if h % 24 == 9 and Game.day() != last_day:
			last_day = Game.day()
			_play_day()
			print("DAY %d  alive %d/%d  monsters %d  blueprints %d  batches %d  away %d  %s" % [Game.day(),
				world.survivors.filter(func(s): return s.alive).size(), world.survivors.size(), world.monsters.size(),
				world.blueprints.size(), world.batches.size(), world.expl.groups.size(),
				str(world.survivors.map(func(s): return s.job_text))])
			var nm: Array = world.survivors.map(func(x): return x.sname)
			for g in world.expl.groups:
				for gm in g.members:
					if not gm in world.survivors:
						nm.append(gm.sname)
			var seen_n := {}
			for x in nm:
				if seen_n.has(x):
					print("PLAYSOAK DUPLICATE survivor: ", x)
				seen_n[x] = true
			for bp in world.blueprints:
				print("   bp %s at %s: %s" % [bp.group, bp.cell, world.jobs.bp_status(bp)])
			for b in world.batches:
				print("   batch %s: %s" % [b.recipe_id, b.status])
			if Game.day() % 2 == 0:
				await _save_load()
				world = main.world
	stats.built = stats.blueprints - world.blueprints.size()   # (done or given up)
	print("PLAYSOAK stats ", stats)
	var seen := {}
	for e in Game.debug_log.slice(before):
		if e.kind in ["error", "script", "warning"] and not seen.has(e.text):
			seen[e.text] = true
			print("PLAYSOAK %s: %s @ %s" % [e.kind, str(e.text).left(300), str(e.get("where", "")).replace("\n", " | ").left(400)])
	var fails := {}
	for e in Game.debug_log.slice(before):
		if e.kind == "job":
			var k: String = str(e.text).left(80)
			fails[k] = int(fails.get(k, 0)) + 1
	var top: Array = fails.keys()
	top.sort_custom(func(a, b): return fails[a] > fails[b])
	var re := RegEx.create_from_string("on \\((\\d+), (\\d+)\\)")
	for k in top.slice(0, 15):
		var where := ""
		var mt := re.search(k)
		if mt != null:
			var c := Vector2i(int(mt.get_string(1)), int(mt.get_string(2)))
			where = "  [%s%s, designated %s]" % [world.map.ter_id(c), (" / " + world.map.furn_id(c)) if world.map.has_furn(c) else "", str(world.designations.get(world.map.idx(c), {}).get("kind", "no"))]
		print("PLAYSOAK job x%d: %s%s" % [fails[k], k, where])
	print("PLAYSOAK done: day %.1f" % (Game.total_hours() / 24.0))
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--save="):
			print("PLAYSOAK saved: ", main.save_game(a.get_slice("=", 1)))
	get_tree().quit(0)


func _play_day() -> void:
	var map = world.map
	var c0: Vector2i = world.base_center
	# trees, rocks, plants
	var kinds := ["chop", "mine", "gather"]
	for k in kinds:
		world.set_tool({"mode": k})
		var n := 0
		for _t in 400:
			var c := c0 + Vector2i(rng.randi_range(-25, 25), rng.randi_range(-25, 25))
			if world.tool_valid(c) and world.designate(c, k):
				n += 1
				if n >= 3:
					break
		stats.designated += n
	# blueprints: a few kinds that can go somewhere near the middle
	var groups := {}
	for cid in Content.constructions:
		groups[str(Content.constructions[cid].get("group", ""))] = true
	var gl: Array = groups.keys().filter(func(g): return g != "")
	var placed := 0
	for _t in 200:
		var g: String = gl[rng.randi() % gl.size()]
		var c := c0 + Vector2i(rng.randi_range(-12, 12), rng.randi_range(-12, 12))
		world.set_tool({"mode": "build", "group": g})
		if world.tool_valid(c) and world.place_blueprint(c, g):
			placed += 1
			if placed >= 3:
				break
	stats.blueprints += placed
	world.set_tool({"mode": "select"})
	# crafting: a few recipes, made if they can be
	var rids: Array = Content.recipes.keys()
	for _t in 3:
		var b := Jobs.Batch.new()
		b.recipe_id = rids[rng.randi() % rids.size()]
		b.mode = "count"
		b.target = 1
		world.batches.append(b)
	# a sorting zone on the first day
	if world.zones.is_empty():
		var z: Dictionary = world.new_zone()
		for dx in 3:
			for dy in 2:
				var c: Vector2i = map.nearest_passable(c0 + Vector2i(4 + dx, 4 + dy))
				z.cells[map.idx(c)] = true
	# trips: scouts if nothing's known, a raid to somewhere known
	var home: Array = world.survivors.filter(func(s): return s.alive and not s.departing and s.hp > s.max_hp * 0.6)
	if home.size() >= 3:
		if world.expl.known.is_empty() or rng.randf() < 0.3:
			world.expl.send_scouts([home[0]])
			stats.scouts += 1
		else:
			var loc: Dictionary = world.expl.known[rng.randi() % world.expl.known.size()]
			world.expl.send_expedition(loc, home.slice(0, 2))
			stats.raids += 1


## On a raid: the party fights and loots on its own for an hour, then
## leaves (as a player pressing Leave).
func _raid() -> void:
	var site = main.site_world
	if Game.controlled != null and is_instance_valid(Game.controlled):
		Game.controlled.release_control()
	var t0: float = Game.time
	var i := 0
	while main.site_world == site and Game.time < t0 + 3600.0 and site.survivors.any(func(s): return s.alive):
		site._tick(1.0 / 20.0)
		i += 1
		if i % 40 == 0:
			await get_tree().process_frame
	stats["raid_hours"] = float(stats.get("raid_hours", 0.0)) + (Game.time - t0) / 3600.0
	print("   raid at %s: %d alive, %d hostiles left, carrying %s kg" % [site.site.loc.name, site.survivors.filter(func(s): return s.alive).size(),
		site.monsters.filter(func(m): return m.alive and not m.animal).size(), str(site.survivors.map(func(s): return int(s.carried_weight_g() / 1000.0)))])
	if main.site_world == site:
		main.end_expedition()
	await get_tree().process_frame


func _save_load() -> void:
	var err: String = main.save_game("playsoak")
	var e2: String = main.load_game(SaveGame.file_for("playsoak"))
	stats.saves += 1
	if err != "" or e2 != "":
		print("PLAYSOAK save/load: '%s' '%s'" % [err, e2])
	for _i in 10:
		await get_tree().process_frame
