## Things a survivor can do to terrain and furniture, driven by the Cataclysm
## data on the tile: harvest plants and trees (harvest_by_season), forage in
## underbrush, cut through bars, fences and metal doors (hacksaw / boltcut /
## oxytorch), clear rubble, crack a safe, take down deployed furniture.
## Each is a marked order (a "designation") like chopping or mining.
extends RefCounted

const ItemGroups = preload("res://scripts/core/itemgroups.gd")
const Supplies = preload("res://scripts/game/supplies.gd")
const Units = preload("res://scripts/core/units.gd")

const KINDS := ["harvest", "forage", "hacksaw", "boltcut", "oxytorch", "clear", "crack", "takedown"]
# tr-begin
const VERB := {"harvest": "Harvesting", "forage": "Foraging", "hacksaw": "Sawing through metal", "boltcut": "Cutting",
	"oxytorch": "Cutting with a torch", "clear": "Clearing rubble", "crack": "Cracking a safe", "takedown": "Taking it down"}
# tr-end
# tr-begin
const ORDER_NAME := {"harvest": "harvest", "forage": "forage", "hacksaw": "saw through", "boltcut": "cut", "oxytorch": "cut with a torch",
	"clear": "clear rubble", "crack": "crack the safe", "takedown": "take down"}
# tr-end


static func _furn(map, c: Vector2i) -> Dictionary:
	return Content.furniture.get(map.furn_id(c), {}) if map.has_furn(c) else {}


static func _ter(map, c: Vector2i) -> Dictionary:
	return Content.terrain.get(map.ter_id(c), {})


## [object, is_furniture] holding `key` on this tile, furniture first.
static func _with(map, c: Vector2i, key: String) -> Array:
	var f := _furn(map, c)
	if f.has(key):
		return [f, true]
	var t := _ter(map, c)
	if t.has(key):
		return [t, false]
	return [{}, false]


## What can be picked here this season: [entries, is_furniture, object].
static func harvest_entries(map, c: Vector2i, season: String) -> Array:
	var w := _with(map, c, "harvest_by_season")
	var o: Dictionary = w[0]
	if o.is_empty() or str(o.get("examine_action", "")) in ["harvested_plant", "tree_maple_tapped", "aggie_plant"]:
		return [[], false, {}]
	for hs in Content.as_array(o.get("harvest_by_season", [])):
		if typeof(hs) == TYPE_DICTIONARY and season in Content.as_array(hs.get("seasons", [])):
			var es: Array = Content.as_array(hs.get("entries", [])).filter(func(e): return typeof(e) == TYPE_DICTIONARY and (Content.items.has(str(e.get("drop", ""))) or Content.item_groups.has(str(e.get("drop", "")))))
			return [es, w[1], o]
	return [[], false, {}]


static func can(world, c: Vector2i, kind: String) -> bool:
	var map = world.map
	if not map.in_bounds(c):
		return false
	match kind:
		"harvest":
			return not harvest_entries(map, c, world.env.season())[0].is_empty()
		"forage":
			return str(_ter(map, c).get("examine_action", "")) == "shrub_wildveggies" and not map.has_furn(c)
		"hacksaw", "boltcut", "oxytorch":
			return not _with(map, c, kind)[0].is_empty()
		"clear":
			return str(_furn(map, c).get("examine_action", "")) == "rubble"
		"crack":
			return str(_furn(map, c).get("examine_action", "")) == "safe"
		"takedown":
			return Content.items.has(str(_furn(map, c).get("deployed_item", "")))
	return false


## The order kinds that apply to a tile.
static func kinds_at(world, c: Vector2i) -> Array:
	return KINDS.filter(func(k): return can(world, c, k))


static var _by_action := {}


static func _items_with_action(name: String) -> Array:
	if not _by_action.has(name):
		var out: Array = []
		for id in Content.items:
			var o: Dictionary = Content.items[id]
			if name.begins_with("flag:"):
				if Content.as_array(o.get("flags", [])).has(name.substr(5)):
					out.append(id)
			elif JSON.stringify(o.get("use_action", "")).contains("\"%s\"" % name):
				out.append(id)
		_by_action[name] = out
	return _by_action[name]


## {quals, tools} in the requirement format the job code uses.
static func needs(kind: String) -> Dictionary:
	match kind:
		"hacksaw":
			return {"quals": [[{"id": "SAW_M", "level": 2}]], "tools": []}
		"boltcut":
			return {"quals": [], "tools": [_items_with_action("BOLTCUTTERS").map(func(i): return [i, -1])]}
		"oxytorch":
			return {"quals": [], "tools": [_items_with_action("OXYTORCH").map(func(i): return [i, -1])]}
		"clear":
			return {"quals": [[{"id": "DIG", "level": 2}]], "tools": []}
		"crack":
			return {"quals": [], "tools": [_items_with_action("flag:SAFECRACK").map(func(i): return [i, -1])]}
	return {"quals": [], "tools": []}


## "a hacksaw", "bolt cutters", "digging 2"... for menus and messages.
static func needs_text(kind: String) -> String:
	var n := needs(kind)
	var parts: PackedStringArray = []
	for g in n.quals:
		parts.append("%s %d" % [Content.tr_name(Content.qualities.get(g[0].id, {}).get("name", g[0].id)), g[0].level])
	for g in n.tools:
		if not g.is_empty():
			parts.append(Content.item_name(g[0][0]))
	return ", ".join(parts)


## Game seconds of work.
static func time_s(world, s, c: Vector2i, kind: String) -> float:
	match kind:
		"harvest":
			return 180.0
		"forage":
			return 600.0
		"hacksaw", "boltcut", "oxytorch":
			return clamp(Units.time_s(_with(world.map, c, kind)[0].get(kind, {}).get("duration", "1 m")), 20.0, 3600.0)
		"clear":
			return 300.0
		"crack":
			# BN: 150 min, less with mechanics, perception and intelligence; never under 30
			var mech: float = s.skill("mechanics") if s != null else 0.0
			var per: int = s.pe if s != null else 8
			var iq: int = s.iq if s != null else 8
			return max(30.0, 150.0 - 20.0 * (mech - 3.0) - 10.0 * (per - 8) - 10.0 * (iq - 8)) * 60.0
		"takedown":
			return 60.0
	return 60.0


static func target_name(world, c: Vector2i) -> String:
	return world.map.fi(c).name if world.map.has_furn(c) else world.map.ti(c).name


## Does the order; `s` is who did it (may be null).
static func finish(world, c: Vector2i, kind: String, s) -> void:
	var map = world.map
	if not can(world, c, kind):
		return
	var who: String = s.sname if s != null else Lang.t("Someone")
	var name := target_name(world, c)
	match kind:
		"harvest":
			var h := harvest_entries(map, c, world.env.season())
			var skill: float = s.skill("survival") if s != null else 0.0
			var got: Array = []
			for e in h[0]:
				var bn: Array = Content.as_array(e.get("base_num", [1, 1]))
				var sn: Array = Content.as_array(e.get("scale_num", [0, 0]))
				var n: int = world.rng.randi_range(int(bn[0]), int(bn[bn.size() - 1]))
				if sn.size() >= 2:
					n += int(round(skill * world.rng.randf_range(float(sn[0]), float(sn[1]))))
				var drop := str(e.drop)
				for i in max(0, n):
					if Content.items.has(drop):
						got.append(ItemGroups.make(drop, 1))
					else:
						got.append_array(ItemGroups.roll(drop, world.rng))
			got = ItemGroups._merge(got)
			var o: Dictionary = h[2]
			var into := str(o.get("transforms_into", ""))
			if h[1]:
				map.set_furn(c, into if Content.fidx(into) > 0 else "")
			elif Content.tidx(into) >= 0:
				map.set_ter(c, into)
			world.regrow[map.idx(c)] = Game.time   # grows back in time (Farming)
			_put(world, c, got)
			if got.is_empty():
				Game.note("other", Lang.t("%s found nothing on the %s.") % [who, name], Color(0.8, 0.8, 0.75), c)
			else:
				Game.note("other", Lang.t("%s harvested the %s: %s.") % [who, name, _list(got)], Color(0.75, 0.9, 0.7), c)
			if s != null:
				s.practice("survival", 3.0)
		"forage":
			var season: String = world.env.season()
			var skill: float = s.skill("survival") if s != null else 0.0
			var per: int = s.pe if s != null else 8
			var got: Array = []
			# BN: plants one time in 100 below 3×survival + perception − 2; forest junk one in ten
			if world.rng.randi_range(1, 100) < skill * 3.0 + per - 2 and Content.item_groups.has("forage_" + season):
				got.append_array(ItemGroups.roll("forage_" + season, world.rng))
			if world.rng.randi_range(1, 10) == 1 and Content.item_groups.has("trash_forest"):
				got.append_array(ItemGroups.roll("trash_forest", world.rng))
			var into := "t_underbrush_harvested_" + season
			if Content.tidx(into) >= 0:
				map.set_ter(c, into)
				world.regrow[map.idx(c)] = Game.time   # grows back in time (Farming)
			_put(world, c, got)
			if got.is_empty():
				Game.note("other", Lang.t("%s searched the underbrush and found nothing.") % who, Color(0.8, 0.8, 0.75), c)
			else:
				Game.note("other", Lang.t("%s foraged: %s.") % [who, _list(got)], Color(0.75, 0.9, 0.7), c)
			if s != null:
				s.practice("survival", 6.0)
		"hacksaw", "boltcut", "oxytorch":
			var w := _with(map, c, kind)
			var d: Dictionary = w[0][kind]
			var res := str(d.get("result", ""))
			if w[1]:
				map.set_furn(c, res if Content.fidx(res) > 0 else "")
			elif Content.tidx(res) >= 0:
				map.set_ter(c, res)
			_put(world, c, ItemGroups.roll(d.get("byproducts", []), world.rng))
			world.noise(map.center(c), 10.0 if kind != "boltcut" else 5.0, world.noise_vol("pry") if kind != "boltcut" else 0.0)
			Game.note("other", Lang.t("%s cut through the %s.") % [who, name], Color(0.75, 0.9, 0.7), c)
			if s != null:
				s.practice("fabrication", 4.0)
		"clear":
			map.set_furn(c, "")
			Game.note("other", Lang.t("%s cleared the %s.") % [who, name], Color(0.75, 0.9, 0.7), c)
		"crack":
			map.set_furn(c, "f_safe_o" if Content.fidx("f_safe_o") > 0 else "")
			Game.note("other", Lang.t("%s cracked the safe.") % who, Color(0.75, 0.9, 0.7), c)
			if s != null:
				s.practice("mechanics", 10.0)
		"takedown":
			var item := str(_furn(map, c).get("deployed_item", ""))
			map.set_furn(c, "")
			_put(world, c, [ItemGroups.make(item, 1)])
			Game.note("other", Lang.t("%s took down the %s.") % [who, name], Color(0.75, 0.9, 0.7), c)
	world.on_tile_rebuilt(c)


static func _put(world, c: Vector2i, items: Array) -> void:
	if items.is_empty():
		return
	var map = world.map
	var to := c
	if map.move_cost(c) <= 0 or map.ti(c).noitem:
		to = map.adjacent_standable(c, c)
		if to.x < 0:
			to = c
	map.add_items(to, items)


static func _list(items: Array) -> String:
	var parts: PackedStringArray = []
	for it in items:
		parts.append("%d %s" % [it.n, Supplies.label(it)])
	return ", ".join(parts)


## New season: picked trees, bushes and underbrush grow back (BN restocks
## HARVESTED terrain when the season changes).
static func regrow(world) -> int:
	var map = world.map
	var n := 0
	for i in map.ter.size():
		var t: Dictionary = Content.ter_info[map.ter[i]]
		if t.flags.has("HARVESTED"):
			var into := str(Content.terrain.get(t.id, {}).get("transforms_into", ""))
			if Content.tidx(into) >= 0:
				map.set_ter(map.cell_of_idx(i), into)
				n += 1
		if map.furn[i] != 0:
			var fid: String = Content.furn_list[map.furn[i]]
			if fid.ends_with("_harvested"):
				var into := str(Content.furniture.get(fid, {}).get("transforms_into", ""))
				if Content.fidx(into) > 0:
					map.set_furn(map.cell_of_idx(i), into)
					n += 1
	return n


# ---------------------------------------------------------- deploying

## The furniture an item sets up as (CBN deploy_furn), or "".
static func deploys(id: String) -> String:
	var ua = Content.item(id).get("use_action", null)
	for a in (ua if typeof(ua) == TYPE_ARRAY else [ua]):
		if typeof(a) == TYPE_DICTIONARY and str(a.get("type", "")) == "deploy_furn":
			var f := str(a.get("furn_type", ""))
			return f if Content.fidx(f) > 0 else ""
	return ""


static func can_deploy_at(world, c: Vector2i) -> bool:
	var map = world.map
	return map.in_bounds(c) and map.passable_s(c) and map.move_cost(c) > 0 and not map.has_furn(c) and map.ti(c).trap == "" and world.blueprint_at(c) == null
