## Builds every raid location's map once and prints what's in it: size,
## item stacks and kinds, furniture, monsters it would get. For checking
## content (base or Cataclysm) without going on raids.
##   godot --headless --path . -- --autostart [--no-cbn] --test=bench/site_dump [--only=house]
extends Node
const Locations = preload("res://scripts/game/locations.gd")
const ExpMap = preload("res://scripts/world/expedition_map.gd")
const MapData = preload("res://scripts/world/map_data.gd")


func run(_main) -> void:
	var only := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			only = a.substr(7)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for loc0 in Locations.candidates():
		if only != "" and not str(loc0.name).contains(only) and not str(loc0.key).contains(only):
			continue
		var loc: Dictionary = loc0.duplicate(true)
		loc["distance_km"] = 10.0
		var p := ExpMap.plan(loc, rng)
		var map = MapData.new()
		map.setup(p.size.x, p.size.y, Content.tileset.T, int(p.zmin), int(p.zmax))
		var info := ExpMap.build(map, p, rng)
		var kinds := {}
		var n := 0
		for i in map.items:
			for it in map.items[i]:
				kinds[it.id] = int(kinds.get(it.id, 0)) + int(it.n)
				n += 1
		var furn := 0
		for i in map.furn.size():
			furn += int(map.furn[i] != 0)
		print("%-24s %-14s %3dx%-3d z%d..%d  items %3d stacks, %2d kinds  furniture %3d  spawns %d  %s" % [str(loc.name), str(loc.key), map.w, map.h,
			int(p.zmin), int(p.zmax), n, kinds.size(), furn, info.get("spawns", []).size(), str(kinds.keys().slice(0, 8))])
	print("SITE DUMP done")
	get_tree().quit(0)
