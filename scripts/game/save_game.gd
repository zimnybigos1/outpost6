## Saving and loading. A save is a compressed file in user://saves holding a
## small header (name, date, day, people) followed by the whole game: the
## base world, a raid in progress if there is one, and the clock and log.
## Jobs in progress are not saved; survivors pick their work up again.
extends RefCounted

const VERSION := 1
const DIR := "user://saves"
const EXT := ".sav"

const Jobs = preload("res://scripts/game/jobs.gd")
const Survivor = preload("res://scripts/actors/survivor.gd")
const Difficulty = preload("res://scripts/core/difficulty.gd")

const SURVIVOR_PROPS := ["sname", "male", "archetype", "profession", "description", "st", "dx", "iq", "pe",
	"skills", "xp", "inventory", "worn", "wield", "priorities", "order", "stay_cell", "defense_cell",
	"base_stats", "stat_mods", "kcal_deficit", "thirst", "fatigue", "vit", "effects", "morale_events", "morale",
	"schedule", "bed", "death_cause", "on_expedition", "hostile", "painkiller", "hp", "max_hp", "speed",
	"faction", "alive", "feels_like", "radius", "stance", "auto_grenade", "npc_kind", "npc", "list_order",
	"traits", "appearance", "trait_t", "bionics", "bio_wield", "bio_power", "bio_fuel", "mutated", "mut_levels", "mut_active", "ui_order"]
const MONSTER_PROPS := ["anger", "morale", "leave_at", "hp", "max_hp", "speed", "horde", "alert_cell", "wander_goal", "specials", "stun_t", "slow_t", "dmg_mult"]


# ------------------------------------------------------------ files

static func ensure_dir() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)


static func file_for(name: String) -> String:
	var clean := ""
	for ch in name.strip_edges():
		clean += ch if (ch.is_valid_identifier() or ch.is_valid_int() or ch in " -_") else "_"
	clean = clean.strip_edges().replace(" ", "_")
	if clean == "":
		clean = "save"
	return DIR.path_join(clean + EXT)


## Rotating slots ("Quicksave 1".."Quicksave n"): the next save goes to an
## empty slot or overwrites the oldest one.
static func next_slot(prefix: String, n: int) -> String:
	n = max(1, n)
	var cf := ConfigFile.new()
	cf.load(DIR.path_join("slots.cfg"))
	var last: int = int(cf.get_value("slots", prefix, 0))
	var nxt: int = last % n + 1
	ensure_dir()
	cf.set_value("slots", prefix, nxt)
	cf.set_value("slots", prefix + "_newest", "%s %d" % [prefix, nxt])
	cf.save(DIR.path_join("slots.cfg"))
	return "%s %d" % [prefix, nxt]


## The newest of those slots ("" = none yet). Old single-slot saves
## ("Quicksave") count too.
static func newest_slot(prefix: String, n: int) -> String:
	var cf := ConfigFile.new()
	if cf.load(DIR.path_join("slots.cfg")) == OK:
		var nm := str(cf.get_value("slots", prefix + "_newest", ""))
		if nm != "" and FileAccess.file_exists(file_for(nm)):
			return file_for(nm)
	var best := ""
	var best_t := -1.0
	var names: Array = [prefix]
	for i in range(1, max(1, n) + 1):
		names.append("%s %d" % [prefix, i])
	for name in names:
		var p := file_for(name)
		if FileAccess.file_exists(p) and float(FileAccess.get_modified_time(p)) > best_t:
			best_t = float(FileAccess.get_modified_time(p))
			best = p
	return best


## Every save, newest first: {path, name, saved, day, people, version}.
static func list_saves() -> Array:
	ensure_dir()
	var out: Array = []
	var d := DirAccess.open(DIR)
	if d == null:
		return out
	for f in d.get_files():
		if not f.ends_with(EXT):
			continue
		var h := read_header(DIR.path_join(f))
		if h.is_empty():
			continue
		h["path"] = DIR.path_join(f)
		out.append(h)
	out.sort_custom(func(a, b): return int(a.get("saved", 0)) > int(b.get("saved", 0)))
	return out


static func read_header(path: String) -> Dictionary:
	var f := FileAccess.open_compressed(path, FileAccess.READ, FileAccess.COMPRESSION_ZSTD)
	if f == null:
		return {}
	var h = f.get_var()
	f.close()
	return h if typeof(h) == TYPE_DICTIONARY else {}


static func exists(name: String) -> bool:
	return FileAccess.file_exists(file_for(name))


static func delete(path: String) -> void:
	DirAccess.remove_absolute(path)


## Writes the running game. Returns "" or an error message.
static func save(main, name: String) -> String:
	if main.world == null:
		return Lang.t("No game running.")
	ensure_dir()
	var data := snapshot(main)
	var base = main.world
	var header := {"name": name.strip_edges() if name.strip_edges() != "" else "Save", "saved": int(Time.get_unix_time_from_system()),
		"day": Game.clock_text(), "people": base.survivors.size() + _away_count(base) + (main.site_world.survivors.size() if main.site_world != null else 0),
		"raid": main.site_world != null, "version": VERSION, "mods": Settings.mods.duplicate() if "mods" in Settings else [],
		# the mods it was played with: all that were loaded, in order (a load
		# with different ones warns, and can switch to these)
		"mod_list": Content.report.mods.duplicate(), "core_off": Settings.core_off.duplicate(), "mod_order": Settings.mod_order.duplicate(),
		# the difficulty, and permadeath (a fallen colony's save can't be continued)
		"difficulty": Difficulty.name_of(Game.difficulty), "permadeath": Difficulty.permadeath(), "fallen": Game.game_over}
	var path := file_for(header.name)
	var f := FileAccess.open_compressed(path, FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
	if f == null:
		return Lang.t("Cannot write %s (%s).") % [path, error_string(FileAccess.get_open_error())]
	f.store_var(header)
	f.store_var(data)
	f.close()
	return ""


## How a save's mods differ from what's loaded now: {} when they don't (or
## the save is too old to say), else {"missing": ids the save used that
## aren't loaded, "extra": ids loaded that it didn't use, "installable": all
## of the save's mods are installed (so the game can switch to them)}.
static func mod_difference(header: Dictionary) -> Dictionary:
	if not header.has("mod_list"):
		return {}
	var saved: Array = []
	for id in header.mod_list:   # (old ids as they are now: o6_base is part of outpost6)
		var a: String = Content.MOD_ALIASES.get(id, id)
		if not a in saved:
			saved.append(a)
	var now: Array = Content.report.mods
	var missing: Array = saved.filter(func(id): return not id in now)
	var extra: Array = now.filter(func(id): return not id in saved)
	if missing.is_empty() and extra.is_empty():
		return {}
	var have: Array = Content.available_mods().map(func(m): return str(m.id))
	return {"missing": missing, "extra": extra, "installable": saved.all(func(id): return id in have)}


## Sets the mods up as a save had them (used from the next start): the
## optional ones on in its order, core content it didn't use turned off.
static func use_mods_of(header: Dictionary) -> void:
	var saved: Array = header.get("mod_list", []).map(func(id): return Content.MOD_ALIASES.get(id, id))
	var avail: Array = Content.available_mods()
	var is_core := func(m): return m.core or m.required or m.get("auto", false)
	Settings.mods = saved.filter(func(id): return avail.any(func(m): return m.id == id and not is_core.call(m)))
	Settings.core_off = avail.filter(func(m): return is_core.call(m) and not m.id in saved).map(func(m): return str(m.id))
	Settings.mod_order = saved.duplicate()   # (and in its order)


static func load_file(path: String) -> Dictionary:
	var f := FileAccess.open_compressed(path, FileAccess.READ, FileAccess.COMPRESSION_ZSTD)
	if f == null:
		return {}
	var h = f.get_var()
	var d = f.get_var()
	f.close()
	if typeof(d) != TYPE_DICTIONARY:
		return {}
	d["header"] = h
	return d


static func _away_count(world) -> int:
	var n := 0
	if world.expl != null:
		for g in world.expl.groups:
			n += g.members.size()
	return n


# ------------------------------------------------------------ snapshot

static func snapshot(main) -> Dictionary:
	var d := {
		"version": VERSION,
		"game": {"time": Game.time, "speed": Game.speed, "start_config": Game.start_config, "log": Game.log.duplicate(true),
			"game_over": Game.game_over, "start_day": Game.start_day, "start_hour": Game.start_hour},
		"tileset": Content.tileset_name,
		"base": world_data(main.world),
		"difficulty": Game.difficulty.duplicate(true),
	}
	if main.site_world != null:
		d["site"] = world_data(main.site_world)
		var g: Dictionary = main.site_group.duplicate()
		g.erase("members")
		var si: Dictionary = g.get("start_inv", {})
		g.erase("start_inv")
		g["start_counts"] = main.site_world.survivors.map(func(s): return si.get(s, {}).duplicate() if typeof(si.get(s, {})) == TYPE_DICTIONARY else {})
		d["site_group"] = g
	if Game.controlled != null and is_instance_valid(Game.controlled):
		var cw = Game.controlled.world
		d["controlled"] = ["site" if main.site_world != null and cw == main.site_world else "base", cw.survivors.find(Game.controlled)]
	return d


## Positions are kept in tiles, so a save works with any tileset.
static func survivor_data(s) -> Dictionary:
	var o := {"pos": s.position / float(s.world.map.T) if s.world != null and s.world.map != null else Vector2.ZERO}
	for k in SURVIVOR_PROPS:
		var v = s.get(k)
		o[k] = v.duplicate(true) if typeof(v) in [TYPE_DICTIONARY, TYPE_ARRAY] else v
	if o.has("npc") and typeof(o.npc) == TYPE_DICTIONARY:
		o.npc.erase("hit_by")   # (a live reference)
	# whatever a job had in hand goes back in the pack
	for it in s.carrying:
		o.inventory.append(it.duplicate(true))
	return o


static func world_data(w) -> Dictionary:
	var map = w.map
	# terrain and furniture by id, so a change in mods or data doesn't scramble the map
	var tpal := {}
	var fpal := {}
	var ter := PackedInt32Array()
	var furn := PackedInt32Array()
	ter.resize(map.ter.size())
	furn.resize(map.furn.size())
	var tnames: Array = []
	var fnames: Array = []
	for i in map.ter.size():
		var t: int = map.ter[i]
		if not tpal.has(t):
			tpal[t] = tnames.size()
			tnames.append(Content.ter_info[t].id)
		ter[i] = tpal[t]
		var fu: int = map.furn[i]
		if not fpal.has(fu):
			fpal[fu] = fnames.size()
			fnames.append(Content.furn_info[fu].id if fu != 0 else "")
		furn[i] = fpal[fu]
	var survivors: Array = []
	for s in w.survivors:
		survivors.append(survivor_data(s))
	var hostiles: Array = []
	for s in w.hostiles:
		if is_instance_valid(s) and s.alive:
			hostiles.append(survivor_data(s))
	var neutrals: Array = []
	for s in w.neutrals:
		if is_instance_valid(s) and s.alive:
			neutrals.append(survivor_data(s))
	var monsters: Array = []
	var live: Array = []
	for m in w.monsters:
		if not is_instance_valid(m) or not m.alive:
			continue
		var o := {"id": m.mid, "pos": m.position / float(map.T)}
		for k in MONSTER_PROPS:
			var v = m.get(k)
			o[k] = v.duplicate(true) if typeof(v) in [TYPE_DICTIONARY, TYPE_ARRAY] else v
		monsters.append(o)
		live.append(m)
	var allies: Array = []
	for m in w.allies:
		if not is_instance_valid(m) or not m.alive:
			continue
		var oa := {"id": m.mid, "pos": m.position / float(map.T), "from_item": m.from_item, "ammo": m.ammo.duplicate()}
		for k in MONSTER_PROPS:
			var v = m.get(k)
			oa[k] = v.duplicate(true) if typeof(v) in [TYPE_DICTIONARY, TYPE_ARRAY] else v
		allies.append(oa)
	var bps: Array = []
	for bp in w.blueprints:
		if bp is Jobs.VehicleTask:
			continue   # (saved with their vehicle)
		bps.append({"cell": bp.cell, "group": bp.group, "chain": bp.chain.duplicate(), "step": bp.step,
			"choice": bp.choice.duplicate(), "delivered": bp.delivered.duplicate(), "progress": bp.progress})
	var batches: Array = []
	for b in w.batches:
		batches.append({"recipe_id": b.recipe_id, "dis_id": b.dis_id, "mode": b.mode, "target": b.target, "done": b.done,
			"allowed": b.allowed.duplicate(), "finished": b.finished})
	var des := {}
	for k in w.designations:
		var o: Dictionary = w.designations[k].duplicate()
		o.erase("worker")
		o.erase("cooldown")
		des[k] = o
	var plots := {}
	for k in w.plots:
		var o: Dictionary = w.plots[k].duplicate()
		o.erase("worker")
		plots[k] = o
	var d := {
		"fog_seen": w.fog.seen if w.fog != null else null,
		"mode": w.mode, "w": map.w, "h": map.h, "lw": map.lw, "lh": map.lh, "zmin": map.zmin, "zmax": map.zmax, "view_z": w.view_z, "ter_names": tnames, "furn_names": fnames, "ter": ter, "furn": furn,
		"items": map.items.duplicate(true), "bash_hp": map.bash_hp.duplicate(), "restricted": map.restricted.duplicate(), "notes": map.notes.duplicate(),
		"base_rect": w.base_rect, "base_center": w.base_center, "rng": w.rng.state, "seed": w.rng.seed,
		"survivors": survivors, "hostiles": hostiles, "neutrals": neutrals, "monsters": monsters, "allies": allies,
		"blueprints": bps, "vehicles": w.vehicles.map(func(vh): return vh.to_data()), "batches": batches, "designations": des, "defense_points": w.defense_points.duplicate(),
		"parking": w.parking.keys(), "hold_fire": w.hold_fire, "butcher_marks": w.butcher_marks.duplicate(true),
		"farm": {"plots": plots, "plants": w.plants.duplicate(true), "regrow": w.regrow.duplicate(), "regrow_scanned": w.regrow_scanned},
		"zones": w.zones.duplicate(true), "traps": w.traps.duplicate(true),
		"trap_zones": w.trap_zones.duplicate(true), "farm_zones": w.farm_zones.duplicate(true), "parking_zones": w.parking_zones.duplicate(true), "zone_uid": w.zone_uid, "known_recipes": w.known_recipes.duplicate(),
		"hearths": w.hearths.duplicate(), "close_gates_in_horde": w.close_gates_in_horde, "emergency": w.emergency,
		"horde_active": w.horde_active, "show_zones": w.show_zones, "show_orders": w.show_orders, "team_follow": w.team_follow, "site": w.site.duplicate(true),
		"zoom": w.zoom_f, "camera": w.camera.position / float(map.T), "supply_t": w._supply_t, "age_t": w._age_t,
		"fields": w.fields.cells.duplicate(true), "grid": w.grid.to_data() if w.grid != null else {},
		"env": {"weather": w.env.weather, "temperature": w.env.temperature, "next_change": w.env.next_change,
			"day_offset": w.env.day_offset, "day": w.env._day, "rng": w.env.rng.state, "snow": w.env.snow, "last_t": w.env._last_t, "cal_offset": w.env.cal_offset},
		"horde": {"next_time": w.horde.next_time, "warned": w.horde.warned, "active": w.horde.active, "count": w.horde.count,
			"attention": w.horde.attention, "peak": w.horde.peak, "tier": w.horde.tier, "hour_t": w.horde._hour_t, "last_beaten": w.horde.last_beaten, "started": w.horde.started,
			"members": w.horde.members.map(func(m): return live.find(m)).filter(func(i): return i >= 0)},
	}
	if w.expl != null:
		var groups: Array = []
		for g in w.expl.groups:
			var go := {}
			for k in g:
				if k != "members" and k != "start_inv" and k != "veh":
					go[k] = g[k].duplicate(true) if typeof(g[k]) in [TYPE_DICTIONARY, TYPE_ARRAY] else g[k]
			go["members"] = g.members.map(func(s): return survivor_data(s))
			# still walking (or driving) out of the base: they're on the map
			# too, so loading picks those up instead of making a second copy
			if g.get("walking_out", false):
				go["on_map"] = g.members.map(func(s): return w.survivors.find(s))
				go["veh_on_map"] = w.vehicles.find(g.veh) if g.has("veh") and is_instance_valid(g.veh) else -1
			# what each member set out with, in member order (keys are survivors)
			var si: Dictionary = g.get("start_inv", {})
			go["start_counts"] = g.members.map(func(s): return si.get(s, {}).duplicate() if typeof(si.get(s, {})) == TYPE_DICTIONARY else {})
			groups.append(go)
		d["expl"] = {"known": w.expl.known.duplicate(true), "known_keys": w.expl.known_keys.duplicate(), "groups": groups, "rng": w.expl.rng.state}
	if w.events != null:
		d["events"] = {"pending": w.events.pending.duplicate(true), "rng": w.events.rng.state,
			"bandit_time": w.events.bandit_time, "bandits_active": w.events.bandits_active,
			"betrayals": w.events.betrayals.filter(func(b): return is_instance_valid(b[0]) and b[0] in w.survivors).map(func(b): return [w.survivors.find(b[0]), b[1]])}
	return d


# ------------------------------------------------------------ restore

static func make_survivor(w, o: Dictionary):
	var s := Survivor.new()
	var pos: Vector2 = o.get("pos", Vector2.ZERO) * float(w.map.T)
	s.setup(w, {"name": o.get("sname", "Survivor"), "male": o.get("male", true), "stats": {},
		"traits": o.get("traits", []), "appearance": o.get("appearance", [])}, pos)
	for k in SURVIVOR_PROPS:
		if o.has(k):
			var v = o[k]
			s.set(k, v.duplicate(true) if typeof(v) in [TYPE_DICTIONARY, TYPE_ARRAY] else v)
	s.position = pos
	if s.wield != -2 or s.bio_wield.is_empty():   # (-2: a bionic weapon out)
		s.wield = clampi(s.wield, -1, s.inventory.size() - 1)
	for tk in ["farm", "mechanic"]:
		if not s.priorities.has(tk):
			s.priorities[tk] = 3   # (saves from before these tasks)
	return s


## Fills a fresh World (added to the tree, not yet built) from saved data.
## Builds the map (terrain, furniture, items, damage) from saved data.
static func map_from(w, d: Dictionary):
	var map = w.MapData.new()
	if d.has("lw"):
		map.setup(int(d.lw), int(d.lh), Content.tileset.T, int(d.get("zmin", 0)), int(d.get("zmax", 0)))
	else:
		map.setup(int(d.w), int(d.h), Content.tileset.T)   # from before z-levels: one floor
	if map.w * map.h != (d.ter as PackedInt32Array).size():
		Content.warn("save: map size mismatch")
	var tids: Array = []
	for n in d.ter_names:
		var t: int = Content.tidx(str(n))
		if t < 0:
			Content.warn("save: unknown terrain %s, using dirt" % n)
			t = Content.tidx("t_dirt")
		tids.append(t)
	var fids: Array = []
	for n in d.furn_names:
		var f: int = Content.fidx(str(n)) if str(n) != "" else 0
		if f < 0:
			Content.warn("save: unknown furniture %s, removed" % n)
			f = 0
		fids.append(f)
	var ter: PackedInt32Array = d.ter
	var furn: PackedInt32Array = d.furn
	map.begin_batch()
	for i in ter.size():
		map.ter[i] = tids[ter[i]]
		map.furn[i] = fids[furn[i]]
	map.end_batch()
	var items: Dictionary = d.get("items", {})
	for k in items:
		var arr: Array = []
		for it in items[k]:
			if Content.items.has(str(it.id)):
				arr.append(it)
			else:
				Content.warn("save: unknown item %s dropped" % it.id)
		if not arr.is_empty():
			map.items[int(k)] = arr
	map.bash_hp = d.get("bash_hp", {})
	map.restricted = d.get("restricted", {})
	map.notes = d.get("notes", {})
	for i in map.restricted:
		map._update_paths(map.cell_of_idx(int(i)))
	return map


## What a raid location looks like when the party leaves: terrain, furniture,
## items, damage, fields, traps and what was seen. No monsters: they come back
## fresh on every visit.
static func site_memory(w) -> Dictionary:
	var d := world_data(w)
	var keep := {}
	for k in ["w", "h", "lw", "lh", "zmin", "zmax", "ter_names", "furn_names", "ter", "furn", "items", "bash_hp", "restricted", "notes", "base_rect", "base_center", "fields", "traps", "fog_seen", "vehicles", "grid"]:
		if d.has(k):
			keep[k] = d[k]
	keep["spawns"] = w.site.get("spawns", [])
	keep["omts"] = w.site.get("omts", [])
	keep["road"] = w.site.get("road", Rect2i())
	keep["saved"] = Game.time
	return keep


static func restore_world(w, d: Dictionary) -> void:
	w.mode = str(d.get("mode", "base"))
	w.rng.seed = int(d.get("seed", 0))
	w.rng.state = int(d.get("rng", 0))
	var map = map_from(w, d)
	map._region_dirty = true
	w.map = map
	w.base_rect = d.base_rect
	w.base_center = d.base_center
	w.zoom_f = float(d.get("zoom", w.zoom_levels[clampi(int(d.get("zoom_i", 2)), 0, w.zoom_levels.size() - 1)]))
	w._setup_nodes()
	w.horde = w.Horde.new(w)
	w.grid = w.Grid.new(w)
	if w.mode == "base":
		w.expl = w.Exploration.new(w)
		w.events = w.Events.new(w)
	# people
	for o in d.get("survivors", []):
		var s = make_survivor(w, o)
		w.actors_node.add_child(s)
		w.survivors.append(s)
		if float(s.list_order) < 0.0:
			s.list_order = float(w.survivors.size() - 1)   # (an older save: as listed)
		if s.bed.x >= 0:
			w.bed_owner[map.idx(s.bed)] = s
	for o in d.get("hostiles", []):
		var s = make_survivor(w, o)
		s.hostile = true
		s.faction = "hostile"
		s.npc.erase("hit_by")
		s.npc.erase("goal")
		w.actors_node.add_child(s)
		w.hostiles.append(s)
	for o in d.get("neutrals", []):
		var s = make_survivor(w, o)
		s.npc_kind = "neutral"
		s.faction = "neutral"
		w.actors_node.add_child(s)
		w.neutrals.append(s)
	var mons: Array = []
	for o in d.get("monsters", []):
		if not Content.monsters.has(str(o.id)):
			continue
		var mp: Vector2 = o.pos * float(map.T)
		var m = w.spawn_monster(str(o.id), map.cell_at(mp), bool(o.get("horde", false)))
		m.position = mp
		for k in MONSTER_PROPS:
			if o.has(k):
				m.set(k, o[k])
		mons.append(m)
	for o in d.get("allies", []):
		if not Content.monsters.has(str(o.id)):
			continue
		var ap: Vector2 = o.pos * float(map.T)
		var am = w.spawn_ally(str(o.id), map.cell_at(ap), str(o.get("from_item", "")))
		am.position = ap
		for k in MONSTER_PROPS:
			if o.has(k):
				am.set(k, o[k])
		am.ammo = o.get("ammo", {}).duplicate()
		if not am.gun.is_empty():
			am.gun.loaded = int(am.ammo.get(str(am.gun.ammo), 0))
	# work
	for o in d.get("blueprints", []):
		var bp = Jobs.Blueprint.new()
		bp.cell = o.cell
		bp.group = o.group
		bp.chain = o.chain
		bp.step = int(o.step)
		if bp.step >= bp.chain.size():
			continue
		if not bp.chain.all(func(cid): return Content.constructions.has(str(cid))):
			Content.warn("save: blueprint %s needs a construction no mod defines, dropped" % str(o.group))
			continue
		bp.setup_step()
		bp.choice = o.choice
		bp.delivered = o.delivered
		bp.progress = float(o.progress)
		w.blueprints.append(bp)
	var tows: Array = []
	for o in d.get("vehicles", []):
		var vh = w.add_vehicle_data(o)
		if vh != null:
			vh.restore_links(o)
			if int(o.get("tows", 0)) != 0:
				tows.append([vh, int(o.tows)])
	# what each one was towing (it came loose on every load)
	for e in tows:
		for o2 in w.vehicles:
			if o2 != e[0] and int(o2.uid) == e[1] and o2.tow_by == null:
				e[0].towing = o2
				o2.tow_by = e[0]
				break
	for o in d.get("batches", []):
		var dis := str(o.get("dis_id", ""))
		if dis == "" and not Content.recipes.has(str(o.recipe_id)):
			continue
		if dis != "" and not Content.items.has(dis):
			continue
		var b = Jobs.Batch.new()
		b.recipe_id = o.recipe_id
		b.dis_id = dis
		b.mode = o.mode
		b.target = int(o.target)
		b.done = int(o.done)
		b.allowed = o.allowed
		b.finished = bool(o.finished)
		w.batches.append(b)
	for k in d.get("designations", {}):
		var o: Dictionary = d.designations[k]
		o["worker"] = null
		w.designations[int(k)] = o
	var fm: Dictionary = d.get("farm", {})
	w.parking.clear()
	var bm = d.get("butcher_marks", {})
	w.butcher_marks = {}
	for k in bm:
		w.butcher_marks[int(k)] = bm[k]
	for k in d.get("parking", []):
		w.parking[int(k)] = true
	w.hold_fire = bool(d.get("hold_fire", false))
	for k in fm.get("plots", {}):
		var o: Dictionary = fm.plots[k]
		o["worker"] = null
		o["cooldown"] = 0.0
		w.plots[int(k)] = o
	for k in fm.get("plants", {}):
		w.plants[int(k)] = fm.plants[k]
	for k in fm.get("regrow", {}):
		w.regrow[int(k)] = float(fm.regrow[k])
	w.regrow_scanned = bool(fm.get("regrow_scanned", false))
	w.defense_points = d.get("defense_points", [])
	w.zones = d.get("zones", [])
	w.trap_zones = d.get("trap_zones", [])
	w.farm_zones = d.get("farm_zones", [])
	w.parking_zones = d.get("parking_zones", [])
	w.zone_uid = int(d.get("zone_uid", 0))
	w.traps = d.get("traps", {})
	load("res://scripts/game/zones.gd").migrate(w)   # (older saves: parking and plots become zones)
	if w.grid != null and d.has("grid"):
		w.grid.from_data(d.grid)
	w.known_recipes = d.get("known_recipes", {})
	w.hearths = d.get("hearths", {})
	w.close_gates_in_horde = false
	w.emergency = bool(d.get("emergency", false))
	w.horde_active = bool(d.get("horde_active", false))
	w.show_zones = bool(d.get("show_zones", true))
	w.show_orders = bool(d.get("show_orders", true))
	w.team_follow = bool(d.get("team_follow", false))
	w.site = d.get("site", {})
	w._supply_t = float(d.get("supply_t", 600.0))
	w._age_t = float(d.get("age_t", 3600.0))
	w.fields.cells = d.get("fields", {})
	for k in w.fields.cells.keys():
		w.fields._sync_hazard(int(k))
	var e: Dictionary = d.get("env", {})
	w.env.weather = str(e.get("weather", w.env.weather))
	w.env.temperature = float(e.get("temperature", w.env.temperature))
	w.env.next_change = float(e.get("next_change", w.env.next_change))
	w.env.day_offset = float(e.get("day_offset", w.env.day_offset))
	w.env._day = int(e.get("day", -1))
	w.env.rng.state = int(e.get("rng", w.env.rng.state))
	w.env.snow = float(e.get("snow", 0.0))
	w.env._last_t = float(e.get("last_t", -1.0))
	w.env.cal_offset = float(e.get("cal_offset", 0.0))
	var h: Dictionary = d.get("horde", {})
	w.horde.next_time = float(h.get("next_time", w.horde.next_time))
	w.horde.warned = bool(h.get("warned", false))
	w.horde.active = bool(h.get("active", false))
	w.horde.count = int(h.get("count", 0))
	w.horde.attention = float(h.get("attention", 0.0))
	w.horde.peak = float(h.get("peak", 0.0))
	w.horde.tier = str(h.get("tier", "medium"))
	w.horde._hour_t = float(h.get("hour_t", 0.0))
	w.horde.last_beaten = float(h.get("last_beaten", -1.0))
	w.horde.started = float(h.get("started", Game.time))
	for i in h.get("members", []):
		if int(i) < mons.size():
			w.horde.members.append(mons[int(i)])
	if d.has("expl") and w.expl != null:
		w.expl.known = d.expl.known
		w.expl.known_keys = d.expl.known_keys
		w.expl.rng.state = int(d.expl.get("rng", 0))
		for go in d.expl.groups:
			var g: Dictionary = go.duplicate()
			var members: Array = []
			var on_map: Array = go.get("on_map", [])
			var walking: Array = []
			for k in go.members.size():
				var mi: int = int(on_map[k]) if k < on_map.size() else -1
				if mi >= 0 and mi < w.survivors.size():
					members.append(w.survivors[mi])   # still on their way out
					walking.append(w.survivors[mi])
				else:
					members.append(make_survivor(w, go.members[k]))   # away: not on the map
			g["members"] = members
			g.erase("on_map")
			var vi: int = int(g.get("veh_on_map", -1))
			g.erase("veh_on_map")
			if vi >= 0 and vi < w.vehicles.size():
				g["veh"] = w.vehicles[vi]
				w.depart_with_vehicle(walking, w.vehicles[vi], str(g.get("trip", {}).get("mode", "drive")))
			else:
				for s in walking:
					w.depart_survivor(s)
			var sc: Array = go.get("start_counts", [])
			g.erase("start_counts")
			g["start_inv"] = {}
			for i in members.size():
				g.start_inv[members[i]] = sc[i] if i < sc.size() else {}
			w.expl.groups.append(g)
	if d.has("events") and w.events != null:
		w.events.pending = d.events.get("pending", {})
		w.events.rng.state = int(d.events.get("rng", 0))
		w.events.bandit_time = float(d.events.get("bandit_time", 1e18))
		w.events.bandits_active = bool(d.events.get("bandits_active", false))
		for b in d.events.get("betrayals", []):
			if int(b[0]) >= 0 and int(b[0]) < w.survivors.size():
				w.events.betrayals.append([w.survivors[int(b[0])], float(b[1])])
	_liquids_in_containers(w)
	w._rebuild_benches()
	if w.mode == "expedition":
		w.start_fog(d.get("fog_seen", null))
	w.lighting.rescan()
	# draw the night right away: the game is usually paused after loading
	w.lighting.update_now()
	if w.fog != null:
		w.fog.update_now()
	if w.snow_layer != null:
		w.snow_layer.refresh()   # (the snow on the ground, likewise)
	w.camera.position = d.camera * float(map.T) if d.has("camera") else map.center(w.base_center)
	if map.has_levels():
		w.view_z = int(d.get("view_z", 0))
		w.renderer.set_view(w.view_z)
		w._set_camera_limits()
	w._update_daylight()


## Liquid is always in a container (or a tank) now: saves from before
## that kept loose liquid next to the containers on a tile or in a pack. It
## goes into them (any extra into the nearest containers with room), and
## liquid of a kind no mod defines any more is poured away.
static func _liquids_in_containers(w) -> void:
	var S = load("res://scripts/game/supplies.gd")
	var map = w.map
	var unknown := func(arr: Array):
		for it in arr:
			var l: Dictionary = S.contents(it)
			if it.has("liquid") and (l.is_empty() or not Content.items.has(str(l.id))):
				it.erase("liquid")
	for i in map.items.keys():
		var c: Vector2i = map.cell_of_idx(i)
		var arr: Array = map.items[i]
		unknown.call(arr)
		if S.tank_ml(map, c) > 0.0:
			continue   # (a tank holds it as it is)
		var left: Array = S.absorb(arr)
		if arr.is_empty():
			map.items.erase(i)
		for x in left:
			map.add_item(c, x)
	var packs: Array = []
	for a in w.all_actors():
		if a.get("inventory") != null:
			packs.append(a)
	if w.expl != null:
		for g in w.expl.groups:
			for m in g.get("members", []):
				if m != null and m.get("inventory") != null and not m in packs:
					packs.append(m)
	for a in packs:
		unknown.call(a.inventory)
		var left: Array = a._pack_liquid(func(): return S.absorb(a.inventory)) if a.has_method("_pack_liquid") else S.absorb(a.inventory)
		if a.get("carrying") != null:
			left.append_array(S.absorb(a.carrying))
		if a.is_inside_tree() and a.world == w:
			for x in left:
				map.add_item(a.cell(), x)
	var cargos: Array = []
	for vh in w.vehicles:
		for p in vh.parts:
			cargos.append([p.get("items", []), vh])
	if w.expl != null:
		for g in w.expl.groups:
			for vd in g.get("veh_data", []):
				for p in vd.get("parts", []):
					cargos.append([p.get("items", []), null])
	for e in cargos:
		unknown.call(e[0])
		for x in S.absorb(e[0]):
			if e[1] != null:
				map.add_item(map.nearest_passable(e[1].mount_cell(Vector2i.ZERO)), x)


static func restore_game(d: Dictionary) -> void:
	var g: Dictionary = d.get("game", {})
	Game.set_difficulty(d.get("difficulty", {}), "Loaded")   # (before reset: it reads the scenario)
	Game.reset()
	Game.time = float(g.get("time", 0.0))
	Game.start_config = g.get("start_config", {})
	Game.log = g.get("log", [])
	Game.game_over = bool(g.get("game_over", false))
	Game.start_day = int(g.get("start_day", Game.start_day))
	Game.start_hour = float(g.get("start_hour", Game.start_hour))
