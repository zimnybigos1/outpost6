## How many monsters each kind of place gets (CBN static spawns), over a few
## builds each.
extends Node
const Locations = preload("res://scripts/game/locations.gd")
const Spawns = preload("res://scripts/game/spawns.gd")


func run(main) -> void:
	Settings.debug_mode = true
	for a in OS.get_cmdline_user_args():
		if a == "--nocap":
			Content.balance()["exploration"]["max_monsters_cap"] = 2000
			Content.balance()["exploration"]["max_monsters_per_floor"] = 1000
	var w = main.world
	w.horde.next_time = Game.time + 1e9
	var cands: Array = Locations.candidates()
	var picks := {}
	for l in cands:
		if l.key in ["4x4_microlab_surface", "4x4_microlab_vent_shaft", "lab_surface_big"]:
			picks[l.key] = l
	for l in cands:
		if l.kind == "houses" and not picks.has("house"):
			picks["house"] = l
		if l.kind == "urban_houses" and not picks.has("urban_house"):
			picks["urban_house"] = l
		if l.kind == "shops" and not picks.has("shop"):
			picks["shop"] = l
		if l.kind == "special" and not l.get("lab", false) and str(l.key).contains("gas") and not picks.has("gas"):
			picks["gas"] = l
	var party: Array = [w.survivors[0], w.survivors[1]]
	for s in party:
		w.detach_survivor(s)
	var res := {}
	for key in picks:
		var counts: Array = []
		var kinds := {}
		for rep in 3:
			var loc: Dictionary = picks[key].duplicate(true)
			loc["distance_km"] = 2.0
			loc.erase("mon_density")
			main.start_expedition({"loc": loc, "members": party, "kind": "travel"})
			var sw = main.site_world
			counts.append(sw.monsters.size())
			for m in sw.monsters:
				kinds[m.mid] = kinds.get(m.mid, 0) + 1
			var dens := Spawns.density(loc)
			print("CENSUS %s #%d: %d monsters, density %.2f, floors %d..%d" % [key, rep, sw.monsters.size(), dens, sw.map.zmin, sw.map.zmax])
			main.end_expedition()
			w.expl.groups.clear()
			await get_tree().process_frame
			await get_tree().process_frame
		var top: Array = kinds.keys()
		top.sort_custom(func(a, b): return kinds[a] > kinds[b])
		res[key] = counts
		print("CENSUS %s: %s  top: %s" % [key, str(counts), str(top.slice(0, 6).map(func(k): return "%s×%d" % [k, kinds[k]]))])
	print("RESULT census done ", res)
	get_tree().quit()
