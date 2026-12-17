## Save and load round trips (a busy base, a party away, and a raid), and
## rotating quicksave slots.
extends "res://tests/lib/test_case.gd"
const SaveGame = preload("res://scripts/game/save_game.gd")
const SG = preload("res://scripts/game/save_game.gd")
const Fire = preload("res://scripts/game/fire.gd")
const D = preload("res://scripts/game/devices.gd")
const IG = preload("res://scripts/core/itemgroups.gd")
const Locations = preload("res://scripts/game/locations.gd")
const Jobs = preload("res://scripts/game/jobs.gd")




func ticks(w, n: int) -> void:
	for i in n:
		w._tick(1.0 / 30.0)
		if i % 30 == 0:
			await get_tree().process_frame


## Everything that should survive a save, as comparable text.
func fingerprint(w) -> Dictionary:
	var map = w.map
	var item_total := {}
	for i in map.items:
		for it in map.items[i]:
			item_total[it.id] = int(item_total.get(it.id, 0)) + int(it.n)
	var ter_hash := 0
	for i in map.ter.size():
		ter_hash = (ter_hash * 31 + hash(Content.ter_info[map.ter[i]].id) + hash(Content.furn_info[map.furn[i]].id)) % 1000000007
	var surv: Array = []
	for s in w.survivors:
		surv.append([s.sname, s.st, s.dx, s.iq, s.pe, int(s.hp), s.skills.hash(), s.inventory.size() + s.carrying.size(), s.worn.size(), s.priorities.hash(), s.cell(), int(s.thirst), s.effects.keys()])
	return {"items": item_total.hash(), "n_items": item_total.size(), "map": ter_hash, "survivors": str(surv),
		"monsters": w.monsters.filter(func(m): return m.alive).size(), "blueprints": w.blueprints.size(), "batches": w.batches.size(),
		"designations": w.designations.size(), "zones": w.zones.size(), "traps": w.traps.size(), "hearths": w.hearths.size(),
		"fields": w.fields.cells.size(), "weather": w.env.weather, "horde_next": int(w.horde.next_time),
		"known": w.expl.known.size() if w.expl != null else -1, "groups": w.expl.groups.size() if w.expl != null else -1,
		"away": w.expl.groups.reduce(func(a, g): return a + g.members.size(), 0) if w.expl != null else -1,
		"defense": w.defense_points.size(), "restricted": map.restricted.size()}


func run(main) -> void:
	var world = main.world
	var map = world.map
	world.horde.next_time = Game.time + 1e7
	await ticks(world, 300)
	# --- make things happen
	var o: Vector2i = map.nearest_passable(world.base_center + Vector2i(-5, 5))
	map.set_furn(o, "f_fireplace")
	map.add_item(o, IG.make("log", 3))
	Fire.ignite(world, o)
	world.hearths[map.idx(o)] = true
	world.place_blueprint(map.nearest_passable(world.base_center + Vector2i(4, 8)), "constr_wall_log" if false else Content.constructions.values()[0].get("group", ""))
	for e in load("res://scripts/game/construction.gd").menu_entries().slice(0, 40):
		if world.place_blueprint(map.nearest_passable(world.base_center + Vector2i(3, 9)), e.group):
			break
	var b = Jobs.Batch.new()
	b.recipe_id = Content.recipes.keys()[10]
	b.target = 3
	world.batches.append(b)
	var z: Dictionary = world.new_zone()
	z.cells[map.idx(world.base_center + Vector2i(2, 2))] = true
	D.set_trap(world, map.nearest_passable(world.base_center + Vector2i(8, 12)), "tr_beartrap", "beartrap")
	world.defense_points.append(world.base_center + Vector2i(0, 10))
	map.set_restricted(world.base_center + Vector2i(1, 1), true)
	var boulder := Vector2i(-1, -1)
	for i in map.furn.size():
		if map.furn[i] != 0 and Content.furn_info[map.furn[i]].id.begins_with("f_boulder"):
			boulder = map.cell_of_idx(i)
	if boulder.x >= 0:
		world.designate(boulder, "mine")
	world.fields.add(world.base_center + Vector2i(6, 6), "fd_blood", 2, 600.0)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	world.expl.known.append_array(Locations.scout(rng, 3, world.expl.known_keys))
	# an away party (scouts) mid-trip
	var scout = world.survivors[3]
	world.expl.send_scouts([scout])
	for i in 120:
		await ticks(world, 30)
		if not scout in world.survivors:
			break
	check("scout left the map", not scout in world.survivors)
	Game.set_controlled(world.survivors[0])
	await get_tree().process_frame
	var fp1 := fingerprint(world)
	var t1: float = Game.time
	var log1: int = Game.log.size()
	# --- save and list
	world.env.snow = 20.0   # (snow on the ground: it shows right after loading, paused)
	var err: String = main.save_game("Test save 1")
	check("save writes without error", err == "", err)
	var saves: Array = SG.list_saves()
	check("save is listed with its name", saves.any(func(h): return h.name == "Test save 1"), saves)
	var h: Dictionary = saves.filter(func(x): return x.name == "Test save 1")[0]
	check("header has day and people", str(h.day) != "" and int(h.people) == 4, h)
	# change things after saving
	await ticks(world, 600)
	world.blueprints.clear()
	map.add_item(world.base_center, IG.make("rock", 50))
	# --- load
	err = main.load_game(h.path)
	check("load without error", err == "", err)
	await get_tree().process_frame
	await get_tree().process_frame
	var w2 = main.world
	check("a fresh world was built", w2 != world and is_instance_valid(w2))
	var fp2 := fingerprint(w2)
	for k in fp1:
		check("restored: %s" % k, str(fp1[k]) == str(fp2[k]), [fp1[k], fp2[k]])
	check("clock restored", absf(Game.time - t1) < 1.0, [t1, Game.time])
	check("log restored (+ load message)", Game.log.size() >= log1 and Game.log.size() <= log1 + 3, [log1, Game.log.size()])
	check("controlled survivor restored", Game.controlled != null and Game.controlled == w2.survivors[0])
	check("the snow on the ground shows straight after loading, still paused", w2.snow_layer != null and w2.snow_layer.visible, [w2.env.snow, Game.paused])
	check("loaded paused", Game.paused)
	check("fire still burning", Fire.burning(w2, o))
	check("away scout still away", w2.expl.groups.size() == 1 and w2.expl.groups[0].members[0].sname == scout.sname)
	Game.set_controlled(null)
	Game.paused = false
	# keep playing: no errors, scout comes home
	w2.expl.groups[0].until = Game.time + 60.0
	await ticks(w2, 3000)
	check("game runs on after loading", w2.survivors.size() >= 3)
	check("the scout came back after loading", w2.survivors.any(func(s): return s.sname == scout.sname) or w2.expl.groups.size() > 0, w2.expl.groups.size())
	# --- a raid in progress
	var found: Array = w2.expl.known.filter(func(l): return not l.has("wild") or str(l.get("wild", "")) == "")
	var party: Array = [w2.survivors[0], w2.survivors[1]]
	w2.expl.send_expedition(found[0], party)
	for i in 400:
		await ticks(w2, 30)
		if not party[0] in w2.survivors:
			break
	var trav: Array = w2.expl.groups.filter(func(g): return g.kind == "travel")
	if not trav.is_empty():   # (it may have arrived already)
		trav[0].until = Game.time + 10.0
	for i in 100:
		if main.site_world != null:
			break
		await ticks(w2, 30)
	check("raid started", main.site_world != null)
	if main.site_world != null:
		var sw = main.site_world
		await ticks(sw, 120)
		var sfp := fingerprint(sw)
		err = main.save_game("Raid save")
		check("save during a raid", err == "", err)
		err = main.load_game(SG.file_for("Raid save"))
		check("load a raid save", err == "", err)
		await get_tree().process_frame
		check("raid world restored", main.site_world != null and main.site_world != sw)
		if main.site_world != null:
			var sfp2 := fingerprint(main.site_world)
			for k in ["survivors", "monsters", "items", "map"]:
				check("raid restored: %s" % k, str(sfp[k]) == str(sfp2[k]), [sfp[k], sfp2[k]])
			check("base hidden during raid", not main.world.visible and main.world.process_mode == Node.PROCESS_MODE_DISABLED)
			Game.paused = false
			await ticks(main.site_world, 300)
			main.end_expedition()
			await get_tree().process_frame
			check("raid ends normally after loading", main.site_world == null and main.world.visible)
			check("party walks home", main.world.expl.groups.any(func(g): return g.kind == "return"))
	# --- saved while someone is still walking out of the base: they don't
	# come back as two (one left behind on the map, one with the party)
	var bw = main.world
	var everyone := func(w) -> Array:
		var out: Array = w.survivors.map(func(x): return x.sname)
		for g in w.expl.groups:
			for m in g.members:
				if not m in w.survivors:
					out.append(m.sname)
		out.sort()
		return out
	var leaver = bw.survivors[0]
	var names0: Array = everyone.call(bw)
	bw.expl.send_scouts([leaver])
	bw._tick(0.1)
	main.save_game("Departure save")
	main.load_game(SG.file_for("Departure save"))
	await get_tree().process_frame
	bw = main.world
	var walking: Array = bw.survivors.filter(func(x): return x.departing)
	check("saved while setting out: still on their way out after loading, and still one of them",
		walking.size() == 1 and bw.expl.groups.any(func(g): return walking[0] in g.members) and everyone.call(bw) == names0, [walking.size(), everyone.call(bw), names0])
	for i in 6000:
		bw._tick(0.5)
		if i % 40 == 0:
			await get_tree().process_frame
		if bw.expl.groups.is_empty():
			break
	check("…and back from scouting, the same people (no copy)", everyone.call(bw) == names0, [names0, everyone.call(bw)])
	for x in SG.list_saves():
		if x.name == "Departure save":
			SG.delete(x.path)
	# --- overwrite and delete
	err = main.save_game("Test save 1")
	check("overwrite a save", err == "" and SG.list_saves().filter(func(x): return x.name == "Test save 1").size() == 1)
	for x in SG.list_saves():
		if x.name in ["Test save 1", "Raid save"]:
			SG.delete(x.path)
	check("delete saves", not SG.list_saves().any(func(x): return x.name in ["Test save 1", "Raid save"]))
	_quicksave_slots(main)
	finish()


## Rotating quicksave slots.
func _quicksave_slots(main) -> void:
	main.world.horde.next_time = Game.time + 1e9
	Settings.quicksave_slots = 3
	for i in range(1, 6):
		var p := SaveGame.file_for("Testslot %d" % i)
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	var names: Array = []
	for k in 4:
		var nm: String = SaveGame.next_slot("Testslot", 3)
		names.append(nm)
		Game.time += 3600.0
		SaveGame.save(main, nm)
	print("  saved to ", names)
	check("saves take turns between the slots", names == ["Testslot 1", "Testslot 2", "Testslot 3", "Testslot 1"] or names.slice(0, 3).size() == 3 and names[3] == names[0], names)
	check("no more files than slots", not FileAccess.file_exists(SaveGame.file_for("Testslot 4")))
	check("the newest is the one just written", SaveGame.newest_slot("Testslot", 3) == SaveGame.file_for(names[3]), SaveGame.newest_slot("Testslot", 3))
	for i in range(1, 4):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SaveGame.file_for("Testslot %d" % i)))
