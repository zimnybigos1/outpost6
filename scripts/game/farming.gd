## Farming, and the wild plants growing back.
##  - Plots (the Farm order): tiles of dirt or grass marked for one kind of
##    seed. Survivors on the Farming task till them into a mound of dirt
##    (CBN t_dirtmound) with a digging tool (DIG 1), plant a seed from
##    storage (CBN's planting needs it warm: plant_min_c), and harvest what
##    grows. A plot stays a plot: it's planted again after each harvest.
##  - Growing (CBN seed_data): seed, seedling, mature, ready to harvest,
##    a third of the seed's "grow" time each, scaled to the season length
##    (x season_length_days / 91, as CBN does). Plants grow while it's
##    above grow_min_c and die in a hard frost (below frost_kill_c) before
##    they're ripe.
##  - Harvest (CBN iexamine::harvest_plant): rng(survival / 2, survival)
##    of the fruit (1 to 12), a quarter to half as many seeds back (at least
##    one), and the seed's byproducts.
##  - Wild plants: a picked tree, bush or patch of underbrush grows back
##    after regrow_days (by kind), but only in a season it bears in; nothing
##    grows back in winter.
extends RefCounted

const ItemGroups = preload("res://scripts/core/itemgroups.gd")
const Units = preload("res://scripts/core/units.gd")

const STAGES := ["f_plant_seed", "f_plant_seedling", "f_plant_mature", "f_plant_harvest"]


static func cfg() -> Dictionary:
	return Content.balance().get("farming", {})


# ---------------------------------------------------------------- seeds

static func is_seed(id: String) -> bool:
	return Content.item(id).has("seed_data")


static func seed_data(id: String) -> Dictionary:
	var sd = Content.item(id).get("seed_data", {})
	return sd if typeof(sd) == TYPE_DICTIONARY else {}


## Hours from planting to harvest: CBN "grow", scaled to our season length.
static func grow_hours(world, id: String) -> float:
	var g: float = Units.time_s(seed_data(id).get("grow", "91 days")) / 3600.0
	var ratio: float = world.env.season_length() / 91.0 if world.env != null else 1.0
	return max(1.0, g * ratio / maxf(0.05, float(cfg().get("growth_speed", 1.0))))


static func plant_name(id: String) -> String:
	var pn := str(seed_data(id).get("plant_name", ""))
	return pn if pn != "" else Content.item_name(id)


## Seeds lying in storage (anywhere on the base map): {id: count}.
static func seeds_in_storage(world) -> Dictionary:
	var out := {}
	for i in world.map.items:
		for it in world.map.items[i]:
			var id := str(it.id)
			if is_seed(id):
				out[id] = int(out.get(id, 0)) + int(it.n)
	return out


# ---------------------------------------------------------------- plots

## Can this tile be a plot? Dirt or grass (or already tilled), no furniture
## other than a plant, not underground.
static func plot_ok(world, c: Vector2i) -> bool:
	var map = world.map
	if not map.in_bounds(c) or (map.has_levels() and map.level_of(c) < 0):
		return false
	var tid: String = map.ter_id(c)
	if tid == "t_dirtmound":
		return not map.has_furn(c) or map.fi(c).flags.has("PLANT")
	if not Content.ter_info[map.ter[map.idx(c)]].flags.has("PLOWABLE"):
		return false
	if not (tid.begins_with("t_dirt") or tid.begins_with("t_grass")):
		return false
	return not map.has_furn(c) and world.blueprint_at(c) == null


static func add_plot(world, c: Vector2i, seed: String) -> bool:
	if not plot_ok(world, c):
		return false
	var i: int = world.map.idx(c)
	world.plots[i] = {"idx": i, "cell": c, "seed": seed, "worker": null, "cooldown": 0.0}
	return true


## Warm enough to plant? (CBN: 10 C, and not in winter.)
static func can_plant_now(world) -> bool:
	return world.env.season() != "winter" and world.env.temperature >= float(cfg().get("plant_min_c", 10.0))


## What a plot needs next: "till", "sow", "" (growing or waiting).
static func plot_need(world, p: Dictionary) -> String:
	var map = world.map
	var c: Vector2i = p.cell
	if world.plants.has(p.idx) or map.has_furn(c):
		return ""
	if map.ter_id(c) != "t_dirtmound":
		return "till" if plot_ok(world, c) else ""
	return "sow"


# ---------------------------------------------------------------- growing

static func stage_of(pl: Dictionary) -> int:
	return clampi(int(floor(float(pl.grown) / max(0.001, float(pl.need)) * 3.0)), 0, 3)


static func plant(world, c: Vector2i, seed: String) -> void:
	var map = world.map
	var i: int = map.idx(c)
	world.plants[i] = {"seed": seed, "grown": 0.0, "need": grow_hours(world, seed), "cell": c, "planted": Game.time}
	map.set_furn(c, STAGES[0])


static func ripe(world, i: int) -> bool:
	return world.plants.has(i) and stage_of(world.plants[i]) >= 3


## The harvest of a ripe plant (CBN iexamine::harvest_plant), on its tile.
static func reap(world, c: Vector2i, s) -> Array:
	var map = world.map
	var i: int = map.idx(c)
	if not ripe(world, i):
		return []
	var pl: Dictionary = world.plants[i]
	var seed := str(pl.seed)
	var sd := seed_data(seed)
	var skill: float = s.skill("survival") if s != null else 0.0
	var n: int = clampi(world.rng.randi_range(int(skill / 2.0), int(skill)), 1, 12)
	var n_seeds: int = max(1, world.rng.randi_range(n / 4, n / 2))
	var got: Array = []
	var fruit := str(sd.get("fruit", ""))
	if Content.items.has(fruit):
		for k in n:
			got.append(ItemGroups.make(fruit, 1))
	if Content.items.has(seed) and fruit != seed:
		got.append(ItemGroups.make(seed, n_seeds))
	for b in Content.as_array(sd.get("byproducts", [])):
		if Content.items.has(str(b)):
			got.append(ItemGroups.make(str(b), 1))
	got = ItemGroups._merge(got)
	world.plants.erase(i)
	map.set_furn(c, "")
	if not got.is_empty():
		map.add_items(c, got)
	if s != null:
		s.practice("survival", 8)
	return got


# ---------------------------------------------------------------- hourly

## Every game hour on the base: plants grow (or freeze), picked wild plants
## grow back.
static func hourly(world, hours: float) -> void:
	if world.mode != "base" or world.env == null:
		return
	var c := cfg()
	var temp: float = world.env.temperature
	var map = world.map
	var frozen := 0
	for i in world.plants.keys():
		var pl: Dictionary = world.plants[i]
		var cell: Vector2i = pl.cell
		if not map.has_furn(cell) or not map.fi(cell).flags.has("PLANT"):
			world.plants.erase(i)   # trampled, dug up, built over
			continue
		var st := stage_of(pl)
		if st < 3 and temp < float(c.get("frost_kill_c", -2.0)) and not map.indoors(cell):
			world.plants.erase(i)
			map.set_furn(cell, "")
			frozen += 1
			continue
		if temp >= float(c.get("grow_min_c", 2.0)) and st < 3:
			pl.grown = float(pl.grown) + hours
			var ns := stage_of(pl)
			if ns != st:
				map.set_furn(cell, STAGES[ns])
				if ns == 3:
					world.plants_ripe_note += 1
	if frozen > 0:
		Game.note("combat", Lang.n("Frost killed %d plant in the fields.", "Frost killed %d plants in the fields.", frozen) % [frozen], Color(0.7, 0.85, 1.0))
	if world.plants_ripe_note > 0 and Game.time - world.plants_ripe_t > 6 * 3600.0:
		world.plants_ripe_t = Game.time
		Game.note("other", Lang.t("Crops are ready to harvest (%d).") % world.plants_ripe_note, Color(0.7, 1.0, 0.6))
		world.plants_ripe_note = 0
	_regrow(world)


## A wild plant was picked at c.
static func picked(world, c: Vector2i) -> void:
	world.regrow[world.map.idx(c)] = Game.time


static func _regrow_days(id: String) -> float:
	var r: Dictionary = cfg().get("regrow_days", {"tree": 6.0, "bush": 4.0, "underbrush": 3.0, "default": 5.0})
	if id.contains("underbrush"):
		return float(r.get("underbrush", 3.0))
	if id.begins_with("t_tree") or id.contains("tree"):
		return float(r.get("tree", 6.0))
	if id.contains("shrub") or id.contains("bush"):
		return float(r.get("bush", 4.0))
	return float(r.get("default", 5.0))


## Does `id` (terrain or furniture) bear anything this season?
static func bears(id: String, season: String) -> bool:
	if id.contains("underbrush"):
		return season != "winter"
	var o: Dictionary = Content.terrain.get(id, Content.furniture.get(id, {}))
	for hs in Content.as_array(o.get("harvest_by_season", [])):
		if typeof(hs) == TYPE_DICTIONARY and season in Content.as_array(hs.get("seasons", [])):
			return true
	return false


static func _regrow(world) -> void:
	var map = world.map
	if not world.regrow_scanned:
		# picked when we got here: put down at a random point of their regrowth
		world.regrow_scanned = true
		# (only where a harvested kind is, found with the engine's own search:
		# going through every tile takes over 100 ms, a visible hitch)
		var found: Array = []
		for ti in _harvested_kinds(true):
			var j: int = map.ter.find(ti)
			while j >= 0:
				found.append(j)
				j = map.ter.find(ti, j + 1)
		for fi in _harvested_kinds(false):
			var j2: int = map.furn.find(fi)
			while j2 >= 0:
				found.append(j2)
				j2 = map.furn.find(fi, j2 + 1)
		found.sort()
		for i in found:
			var hv := _harvested_at(map, i)
			if hv != "" and not world.regrow.has(i):
				world.regrow[i] = Game.time - world.rng.randf() * _regrow_days(hv) * 86400.0
	var season: String = world.env.season()
	if season == "winter" and not bool(cfg().get("regrow_in_winter", false)):
		return   # nothing grows back in winter
	for i in world.regrow.keys():
		var hv := _harvested_at(map, i)
		if hv == "":
			world.regrow.erase(i)   # gone (chopped, built over)
			continue
		var into := _into(hv)
		if into == "" or Game.time - float(world.regrow[i]) < _regrow_days(into) * 86400.0 or not bears(into, season):
			continue
		var cc: Vector2i = map.cell_of_idx(i)
		if Content.terrain.has(hv):
			map.set_ter(cc, into)
		else:
			map.set_furn(cc, into)
		world.regrow.erase(i)


static var _hk := {}


## The terrain (or furniture) indices that are a harvested kind.
static func _harvested_kinds(ter: bool) -> Array:
	if _hk.has(ter):
		return _hk[ter]
	var out: Array = []
	if ter:
		for k in Content.ter_info.size():
			var t: Dictionary = Content.ter_info[k]
			if t.flags.has("HARVESTED") or str(t.id).ends_with("_harvested") or str(t.id).begins_with("t_underbrush_harvested"):
				out.append(k)
	else:
		for k in range(1, Content.furn_list.size()):
			if str(Content.furn_list[k]).ends_with("_harvested"):
				out.append(k)
	_hk[ter] = out
	return out


## The harvested terrain or furniture at index i ("" if none).
static func _harvested_at(map, i: int) -> String:
	var t: Dictionary = Content.ter_info[map.ter[i]]
	if t.flags.has("HARVESTED") or str(t.id).ends_with("_harvested") or str(t.id).begins_with("t_underbrush_harvested"):
		return str(t.id)
	if map.furn[i] != 0:
		var fid: String = Content.furn_list[map.furn[i]]
		if fid.ends_with("_harvested"):
			return fid
	return ""


static func _into(id: String) -> String:
	var o: Dictionary = Content.terrain.get(id, Content.furniture.get(id, {}))
	var into := str(o.get("transforms_into", ""))
	if into == "" and id.ends_with("_harvested"):
		into = id.trim_suffix("_harvested")   # (some CBN harvested trees don't say)
	if Content.terrain.has(id):
		return into if Content.tidx(into) >= 0 else ""
	return into if Content.fidx(into) > 0 else ""
