## Every terrain and furniture on the start map and all raid maps: what CBN
## lets you take apart that the game can't, what can't be removed at all.
extends Node
const Locations = preload("res://scripts/game/locations.gd")
const ExpMap = preload("res://scripts/world/expedition_map.gd")
const MapData = preload("res://scripts/world/map_data.gd")
const Construction = preload("res://scripts/game/construction.gd")
const TileActions = preload("res://scripts/game/tile_actions.gd")

const HANDLED_EXAMINE := ["", "none", "harvest_furn", "harvest_furn_nectar", "harvest_ter", "harvest_ter_nectar",
	"shrub_wildveggies", "rubble", "safe", "water_source", "clean_water_source", "toilet", "keg", "fireplace",
	"locked_object", "locked_object_pickable", "door_peephole", "harvested_plant", "aggie_plant", "tree_maple_tapped",
	"vending", "pay_gas", "gunsafe_el", "controls_gate", "dirtmound", "tree_hickory", "tree_maple", "shrub_marloss"]

var ter_n := {}
var furn_n := {}
var where := {}


func _count(map, loc: String) -> void:
	for i in map.ter.size():
		var t: String = Content.ter_list[map.ter[i]]
		ter_n[t] = int(ter_n.get(t, 0)) + 1
		if not where.has(t):
			where[t] = loc
		if map.furn[i] != 0:
			var f: String = Content.furn_list[map.furn[i]]
			furn_n[f] = int(furn_n.get(f, 0)) + 1
			if not where.has(f):
				where[f] = loc


func run(main) -> void:
	_count(main.world.map, "START")
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for loc in Locations.candidates():
		var m := MapData.new()
		var p := ExpMap.plan(loc, rng)
		m.setup(p.size.x, p.size.y, 20, int(p.get("zmin", 0)), int(p.get("zmax", 0)))
		ExpMap.build(m, p, rng)
		_count(m, str(loc.get("name", "?")))
	var probe := MapData.new()
	probe.setup(3, 3, 20)
	var c := Vector2i(1, 1)
	var examine := {}
	for kind in ["ter", "furn"]:
		var counts: Dictionary = ter_n if kind == "ter" else furn_n
		var keys: Array = counts.keys()
		keys.sort_custom(func(a, b): return counts[a] > counts[b])
		for id in keys:
			probe.set_furn(c, "")
			probe.set_ter(c, "t_dirt")
			if kind == "ter":
				probe.set_ter(c, id)
			else:
				probe.set_furn(c, id)
			var info: Dictionary = probe.ti(c) if kind == "ter" else probe.fi(c)
			var plan: Dictionary = Construction.demolish_plan(probe, c)
			var raw: Dictionary = Content.terrain.get(id, {}) if kind == "ter" else Content.furniture.get(id, {})
			var solid: bool = kind == "furn" or probe.move_cost(c) <= 0
			if info.deconstruct != null and plan.get("mode", "") != "deconstruct":
				print("AUDIT_DECON %s %s x%d (%s) plan=%s" % [kind, id, counts[id], where[id], plan.get("mode", "none")])
			elif solid and plan.is_empty() and not id in ["t_soil", "t_open_air"]:
				print("AUDIT_STUCK %s %s x%d (%s) bash=%s" % [kind, id, counts[id], where[id], info.bash != null])
			var ex := str(raw.get("examine_action", ""))
			if typeof(raw.get("examine_action")) == TYPE_DICTIONARY:
				ex = "{" + str(raw.examine_action.get("type", "?")) + "}"
			if not ex in HANDLED_EXAMINE:
				if not examine.has(ex):
					examine[ex] = [0, []]
				examine[ex][0] += counts[id]
				if examine[ex][1].size() < 4:
					examine[ex][1].append(id)
			if raw.has("crafting_pseudo_item") or raw.has("provides_liquids") or raw.has("plant_data") or raw.has("workbench") or raw.has("transforms_into"):
				print("AUDIT_FEATURE %s %s x%d keys=%s" % [kind, id, counts[id], str([raw.has("crafting_pseudo_item"), raw.has("provides_liquids"), raw.has("plant_data"), raw.has("workbench"), raw.has("transforms_into")])])
	var ek: Array = examine.keys()
	ek.sort_custom(func(a, b): return examine[a][0] > examine[b][0])
	for e in ek:
		print("AUDIT_EXAMINE %s x%d %s" % [e, examine[e][0], str(examine[e][1])])
	# construction specials on things in the build menu
	var specials := {}
	for id in Content.constructions:
		var con: Dictionary = Content.constructions[id]
		for k in ["pre_special", "post_special"]:
			var sp := str(con.get(k, ""))
			if sp != "" and not sp in Construction.SUPPORTED_SPECIALS and not sp in ["done_deconstruct", "done_trunk_plank"]:
				specials[k + ":" + sp] = int(specials.get(k + ":" + sp, 0)) + 1
	for k in specials:
		print("AUDIT_SPECIAL %s x%d" % [k, specials[k]])
	print("RESULT audit_tiles ter=%d furn=%d" % [ter_n.size(), furn_n.size()])
	get_tree().quit(0)
