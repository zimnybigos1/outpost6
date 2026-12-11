## Builds every raid location once and lists mapgen problems (the warnings
## shown in the Debug tab).
extends Node
const Locations = preload("res://scripts/game/locations.gd")
const ExpMap = preload("res://scripts/world/expedition_map.gd")
const MapData = preload("res://scripts/world/map_data.gd")
func run(_main) -> void:
	var cands := Locations.candidates()
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var before := {}
	for k in Content.report.warnings:
		before[k] = Content.report.warnings[k]
	var t0 := Time.get_ticks_msec()
	for loc in cands:
		var m := MapData.new()
		var p := ExpMap.plan(loc, rng)
		m.setup(p.size.x, p.size.y, 20, int(p.get("zmin", 0)), int(p.get("zmax", 0)))
		ExpMap.build(m, p, rng)
	var keys: Array = []
	for k in Content.report.warnings:
		if int(Content.report.warnings[k]) > int(before.get(k, 0)) and not str(k).contains("not supported yet"):
			keys.append(k)
	keys.sort()
	for k in keys:
		print("SCAN ", k)
	print("RESULT mapscan locations=%d problems=%d in %d ms" % [cands.size(), keys.size(), Time.get_ticks_msec() - t0])
	get_tree().quit(0)
