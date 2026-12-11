## Which terrain and furniture used on raid maps have no sprite, per tileset.
extends Node
const Locations = preload("res://scripts/game/locations.gd")
const ExpMap = preload("res://scripts/world/expedition_map.gd")
const MapData = preload("res://scripts/world/map_data.gd")
func _usable(ts, id: String) -> String:
	var rid: String = ts.resolve(id)
	if rid == "":
		return "no tile"
	var def: Dictionary = ts.tiles[rid]
	var sets: Array = [def.fg, def.bg]
	for k in def.get("sub", {}):
		sets.append(def.sub[k].fg)
	var any := false
	for vs in sets:
		for v in vs:
			for idx in v.s:
				if typeof(idx) == TYPE_INT and idx >= 0:
					if ts._sprite(idx) == null:
						return "bad sprite index %d (%s)" % [idx, rid]
					any = true
	return "" if any else "empty (%s)" % rid
func run(main) -> void:
	var used := {}
	var cands := Locations.candidates()
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	for i in 120:
		var loc: Dictionary = cands[rng.randi() % cands.size()]
		var m := MapData.new()
		var p := ExpMap.plan(loc, rng)
		m.setup(p.size.x, p.size.y, 20, int(p.get("zmin", 0)), int(p.get("zmax", 0)))
		ExpMap.build(m, p, rng)
		for k in m.ter.size():
			var t: Dictionary = Content.ter_info[m.ter[k]]
			used["t:" + t.id] = int(used.get("t:" + t.id, 0)) + 1
			if m.furn[k] != 0:
				var f: String = Content.furn_info[m.furn[k]].id
				used["f:" + f] = int(used.get("f:" + f, 0)) + 1
	var renderer = main.world.renderer
	for tsname in ["RetroDaysTileset", "MSX++UnDeadPeopleEdition"]:
		Content.load_tileset(tsname)
		var ts = Content.tileset
		var bad: Array = []
		for k in used:
			var id: String = k.substr(2)
			var why := _usable(ts, id)
			if why != "":
				var tall: bool = k.begins_with("t:") and renderer._is_tall(id)
				bad.append([used[k], k, why, "TALL" if tall else "", Content.ter_info[Content.tidx(id)].flags.has("WALL") if k.begins_with("t:") else false])
		bad.sort_custom(func(a, b): return a[0] > b[0])
		print("== ", tsname, ": ", bad.size(), " ids without a usable sprite")
		for b in bad.slice(0, 40):
			print("  %6d %s  %s %s wall=%s" % b)
	get_tree().quit(0)
