## Content: loads the mods (the base content - CBN, unmodified - then Outpost
## 6's own content and changes, then the player's mods; see load_order) into
## registries, resolving copy-from / abstract / extend / delete / relative /
## proportional. Also owns the active tileset and small lookup helpers.
## Autoloaded as "Content".
extends Node

const Units = preload("res://scripts/core/units.gd")
const Tileset = preload("res://scripts/core/tileset.gd")

## Where content lives (see data_dirs): data/mods (the base content, CBN,
## as an unmodified mod; Outpost 6's own content and its changes to CBN as
## another; optional mods), data/tilesets and data/soundpacks (unmodified
## CBN tilesets and soundpacks). The player's own folders (user://mods,
## user://tilesets, user://soundpacks) come first: a mod there with the
## same id as a built-in one is used instead of it.
const BASE_MOD := "bn"           # the base content (another "core" mod if this one is off or missing)
## Old tileset setting names -> their folders.
const TILESET_ALIASES := {"RetroDays": "RetroDaysTileset", "UndeadPeople": "MSX++UnDeadPeopleEdition",
	"Outpost6": "Outpostx16", "Outpost6x8": "Outpostx8", "Outpost6Symbols": "Outpostx8"}   # (old names)

## Tier 1 item types, and other item types we load as plain items.
const TIER1_ITEM_TYPES := ["GENERIC", "TOOL", "COMESTIBLE", "ARMOR", "GUN", "AMMO", "MAGAZINE"]
const OTHER_ITEM_TYPES := ["BOOK", "TOOL_ARMOR", "CONTAINER", "GUNMOD", "BIONIC_ITEM", "ENGINE",
	"WHEEL", "PET_ARMOR", "TOOLMOD", "BATTERY"]

## Type -> namespace. Everything in a namespace shares ids and copy-from.
const TYPE_NS := {
	"terrain": "terrain", "furniture": "furniture", "MONSTER": "monster",
	"recipe": "recipe", "construction": "construction", "construction_group": "construction_group",
	"requirement": "requirement", "tool_quality": "tool_quality", "item_group": "item_group",
	"monstergroup": "monstergroup", "skill": "skill", "palette": "palette", "mapgen": "mapgen",
	"SPECIES": "species", "region_settings": "region_settings", "ammunition_type": "ammunition_type",
	"effect_type": "effect", "vitamin": "vitamin", "morale_type": "morale_type", "weather_type": "weather_type",
	"profession": "profession", "overmap_terrain": "overmap_terrain", "overmap_special": "overmap_special",
	"city_building": "city_building", "uncraft": "uncraft", "material": "material", "body_part": "body_part",
	"ITEM_CATEGORY": "item_category", "item_category": "item_category", "recipe_category": "recipe_category",
	"field_type": "field_type", "trap": "trap", "monster_attack": "monster_attack", "gate": "gate",
	"ammo_effect": "ammo_effect", "npc_class": "npc_class",
	"vehicle_part": "vehicle_part", "vehicle": "vehicle", "vehicle_group": "vehicle_group",
	"harvest": "harvest", "mutation": "mutation", "map_extra": "map_extra",
	"named_color": "named_color", "bionic": "bionic", "mutation_category": "mutation_category",
	"enchantment": "enchantment",
}
## Known CBN types that are planned for later tiers. Counted, not stored.
const DEFERRED_TYPES := ["npc", "trait_group", "scenario", "start_location",
	"overmap_location", "overmap_connection", "MIGRATION",
	"json_flag", "emit", "MONSTER_FACTION",
	"weapon_category", "anatomy"]
const NOT_PLANNED_TYPES := ["martial_art", "technique", "SPELL", "artifact", "item_action",
	"talk_topic", "speech", "mission_definition", "dream", "achievement", "event_statistic",
	"event_transformation", "score", "snippet", "ascii_art", "named_color", "OPTION",
	"EXTERNAL_OPTION", "LOOT_ZONE", "activity_type", "enchantment_value",
	"enchantment_flag", "mutation_flag", "clothing_mod",
	"overmap_land_use_code", "rotatable_symbol", "skill_display_type",
	"scent_type", "construction_category", "recipe_group", "disease_type",
	"hit_range", "game_balance", "obsolete_terrain", "BIONIC", "perk", "palette_color", "SCENARIO_BLACKLIST"]

## Fields Outpost 6 reads, per namespace. Others are reported as ignored.
const USED_FIELDS := {
	"item": ["id", "type", "abstract", "copy-from", "name", "description", "weight", "volume", "price",
		"price_postapoc", "material", "qualities", "calories", "vitamins", "damage", "range", "dispersion",
		"symbol", "color", "looks_like", "bashing", "cutting", "to_hit", "skill", "ammo", "ammo_type",
		"magazines", "clip_size", "capacity", "ranged_damage", "count", "stack_size", "charges",
		"flags", "reload", "recoil", "category", "extend", "delete", "relative", "proportional"],
	"terrain": ["id", "type", "name", "description", "symbol", "color", "move_cost", "coverage", "flags",
		"bash", "deconstruct", "looks_like", "connects_to", "open", "close", "alias", "roof",
		"copy-from", "extend", "delete", "crafting_pseudo_item", "workbench"],
	"furniture": ["id", "type", "name", "description", "symbol", "color", "bgcolor", "move_cost_mod",
		"coverage", "flags", "bash", "deconstruct", "looks_like", "crafting_pseudo_item", "workbench",
		"copy-from", "extend", "delete", "connects_to", "open", "close", "alias", "required_str"],
	"monster": ["id", "type", "name", "description", "hp", "speed", "melee_skill", "melee_dice",
		"melee_dice_sides", "melee_cut", "armor_bash", "armor_cut", "armor_bullet", "armor_stab",
		"dodge", "vision_day", "vision_night", "diff", "death_drops", "special_attacks", "flags",
		"species", "symbol", "color", "looks_like", "copy-from", "abstract", "morale", "aggression",
		"attack_cost", "default_faction", "extend", "delete", "relative", "proportional", "volume", "weight"],
	"recipe": ["result", "type", "id_suffix", "category", "subcategory", "skill_used", "difficulty",
		"time", "components", "tools", "qualities", "using", "batch_time_factors", "skills_required",
		"autolearn", "never_learn", "byproducts", "obsolete", "copy-from", "abstract", "charges",
		"result_mult", "extend", "delete", "relative", "proportional"],
	"construction": ["id", "type", "group", "category", "required_skills", "time", "components",
		"qualities", "tools", "using", "pre_terrain", "post_terrain", "pre_furniture", "post_furniture",
		"pre_special", "post_special", "pre_flags", "deny_flags", "byproducts", "copy-from", "pre_note",
		"post_flags", "dark_craftable"],
}

## Flags with an Outpost 6 meaning so far. Every other flag is reported.
const IMPLEMENTED_FLAGS := ["TRANSPARENT", "WALL", "CONNECT_TO_WALL", "DOOR", "NOITEM", "FLAT",
	"FLAT_SURF", "EASY_DECONSTRUCT", "ADV_DECONSTRUCT", "TREE", "BASHES", "GROUP_BASH", "STUMBLES",
	"SEES", "HEARS", "PLACE_ITEM", "AUTO_WALL_SYMBOL", "THIN_OBSTACLE", "PERMEABLE"]

signal progress(text: String, fraction: float)

var raw := {}            # ns -> {id: object}  (includes abstracts)
var _resolved := {}      # ns -> {id: object}
var _abstract := {}      # ns -> {id: true}
var _prev_counter := 0

var items := {}
var terrain := {}
var furniture := {}
var monsters := {}
var recipes := {}
var constructions := {}
var construction_groups := {}
var requirements := {}
var qualities := {}
var skills := {}
var item_groups := {}
var npc_classes := {}
var named_colors := {}      # CBN named_color: name -> {name, value "#rrggbb"} (paint colours)
var vehicle_parts := {}     # vpart id -> resolved object (shape variants included: frame_vertical_2...)
var vehicle_part_shapes := {}   # base vpart id -> its shape variants' ids, in CBN's order (the first is the default)
var vehicle_protos := {}    # CBN vehicle prototypes
var vehicle_groups := {}
var monster_groups := {}
var palettes := {}
var mapgen := {}         # om_terrain id -> [mapgen objects]  (Outpost 6 / mods only for now)
var species := {}
var regional := {}
var ammo_types := {}
var effects := {}
var vitamins := {}
var morale_types := {}
var weather_types := {}
var professions := {}
var overmap_terrain := {}
var overmap_specials := {}
var city_buildings := {}
var uncrafts := {}
var map_extras := {}   # CBN map extras (names; Outpost 6 builds them as places: map_extras.gd)
var mutations := {}    # CBN traits and mutations (Outpost 6 uses the starting traits: traits.gd)
var harvests := {}     # CBN harvest lists (what butchering a corpse gives)
var bionics := {}      # CBN bionics (bionics.gd): installed from their BIONIC_ITEM on an Autodoc
var mutation_categories := {}   # CBN mutation lines (FELINE, URSINE...: mutations.gd)
var enchantments := {} # CBN enchantments by id (enchant.gd)
var materials := {}
var field_types := {}
var traps := {}
var monster_attacks := {}
var gates := {}
var body_parts := {}
var item_categories := {}
var recipe_categories := {}
var mapgen_index := {}   # CBN om_terrain / nested id -> [[file, position], ...] (loaded on demand)
var _mapgen_file_cache := {}
var o6 := {}             # Outpost 6 own types ("o6_*") -> {id: object}
var names := {"male": [], "female": [], "family": []}

## Terrain / furniture integer tables for the map.
var ter_list: Array = []
var ter_idx := {}
var ter_info: Array = []
var furn_list: Array = []
var furn_idx := {}
var furn_info: Array = []

var tileset = null
var tileset_name := "Outpostx16"
var loaded := false

var report := {
	"files": 0, "objects": 0, "parse_errors": [],
	"types_loaded": {}, "types_deferred": {}, "types_not_planned": {}, "types_unknown": {},
	"ignored_fields": {}, "unimplemented_flags": {}, "warnings": {},
	"items_as_generic": {}, "mapgen_cbn_count": 0, "mods": [],
}


func warn(key: String) -> void:
	report.warnings[key] = report.warnings.get(key, 0) + 1
	if report.warnings[key] == 1 and loaded:
		Game.debug_note(key)


# ------------------------------------------------------------------ loading

func load_all() -> void:
	var t0 := Time.get_ticks_msec()
	_q_cache.clear()
	_fallback.clear()
	for ns in TYPE_NS.values():
		raw[ns] = {}
	raw["item"] = {}
	mod_tilesets.clear()
	mod_sounds.clear()
	overlay_order.clear()
	origin.clear()
	mon_black = {"monsters": {}, "categories": {}}
	mon_white = {"monsters": {}, "categories": {}, "exclusive": false}
	report.mods = []
	# the base content (CBN), then Outpost 6's own content and changes, then
	# the mods the player turned on
	var all: Array = []
	for m in load_order():
		report.mods.append(m.id)
		var files: Array = []
		_collect_files(m.path, files)
		var src: String = "cbn" if m.get("core", false) else ("o6" if m.get("required", false) else "mod")
		var bc: String = str(m.get("base_content", ""))
		# (CBN reads a mod's modinfo.json as content too: the blacklists of
		# "No Fungal Monsters" and the like are kept in it)
		var mi: String = str(m.folder).path_join("modinfo.json")
		if FileAccess.file_exists(mi) and not mi in files:
			files.push_front(mi)
		for f in files:
			var fb: bool = bc != "" and str(f).begins_with(bc)
			# (base content is read like CBN's, and replaced by later mods)
			all.append([f, "cbn" if fb else src, m.path, fb, str(m.name)])
	var n := all.size()
	for i in n:
		_cur_root = all[i][2]
		_cur_fallback = all[i][3]
		_cur_mod = all[i][4]
		_load_file(all[i][0], all[i][1])
		if i % 40 == 0:
			progress.emit(tr("Loading… %d%%") % int(float(i) / n * 80.0), float(i) / n * 0.8)
			await get_tree().process_frame
	_cur_root = ""
	_cur_fallback = false
	report.files = n
	progress.emit(tr("Loading… 82%"), 0.82)
	await get_tree().process_frame
	_finalize()
	progress.emit(tr("Loading… 90%"), 0.9)
	await get_tree().process_frame
	_build_tables()
	_load_names()
	_scan_flags()
	report["load_ms"] = Time.get_ticks_msec() - t0
	_write_report()
	loaded = true
	progress.emit(tr("Done"), 1.0)


var mod_tilesets: Array = []   # CBN "mod_tileset" objects from the loaded mods (+ "_root": their mod's folder)
var mod_sounds: Array = []     # "sound_effect" / "playlist" objects from the loaded mods (+ "_root")
var overlay_order := {}        # CBN overlay_order: mutation / bionic id -> where its sprite goes in the stack (low: under)
var _cur_root := ""            # (loading) the folder of the mod a file belongs to
var _cur_mod := ""             # (loading) the name of the mod a file belongs to
var origin := {}               # "ns:id" -> [the mod that made it, the mods that changed it after…] (debug info)
var mon_black := {"monsters": {}, "categories": {}}                     # CBN MONSTER_BLACKLIST
var mon_white := {"monsters": {}, "categories": {}, "exclusive": false}  # CBN MONSTER_WHITELIST
var _cur_fallback := false     # (loading) the file is base content, replaced by later mods
var _fallback := {}            # "ns:id" (and "mapgen:key") from base content, not yet replaced


## o6_* "extend": dictionaries are merged into (key by key, all the way
## down), lists added to, anything else set.
static func _o6_extend(into: Dictionary, add) -> void:
	if typeof(add) != TYPE_DICTIONARY:
		return
	for k in add:
		var v = add[k]
		if typeof(v) == TYPE_DICTIONARY and typeof(into.get(k)) == TYPE_DICTIONARY:
			_o6_extend(into[k], v)
		elif typeof(v) == TYPE_ARRAY and typeof(into.get(k)) == TYPE_ARRAY:
			for x in v:
				if not x in into[k]:
					into[k].append(x)
		else:
			into[k] = v


## o6_* "delete": a key's value of true removes it; a dictionary goes down
## into it; a list removes those entries (from a list) or keys (from a
## dictionary).
static func _o6_delete(from: Dictionary, del) -> void:
	if typeof(del) != TYPE_DICTIONARY:
		return
	for k in del:
		var v = del[k]
		if not from.has(k):
			continue
		if typeof(v) == TYPE_BOOL and v:
			from.erase(k)
		elif typeof(v) == TYPE_DICTIONARY and typeof(from[k]) == TYPE_DICTIONARY:
			_o6_delete(from[k], v)
		elif typeof(v) == TYPE_ARRAY:
			for x in v:
				if typeof(from[k]) == TYPE_ARRAY:
					from[k].erase(x)
				elif typeof(from[k]) == TYPE_DICTIONARY:
					from[k].erase(x)


## The folders a kind of content ("mods", "tilesets", "soundpacks") is found
## in, the player's own first: user://<kind>, then the game's data folder -
## next to the game when it's exported (so it can be changed or updated
## without rebuilding), in the project otherwise.
## Only what comes with the game (writing its language files).
static var builtin_only := false


static func data_dirs(kind: String) -> Array:
	if builtin_only:
		return ["res://data/" + kind]
	var out: Array = ["user://" + kind]
	# (looked for whatever the build: the project's own folder is skipped, so
	# a Godot binary kept in the project doesn't load everything twice)
	var ext: String = OS.get_executable_path().get_base_dir().path_join("data").path_join(kind)
	if DirAccess.dir_exists_absolute(ext) and ext.simplify_path() != ProjectSettings.globalize_path("res://data/" + kind).simplify_path():
		out.append(ext)
	out.append("res://data/" + kind)
	return out


## The player's own folder for a kind of content (made if missing), as a
## path the file manager can open.
static func user_dir(kind: String) -> String:
	DirAccess.make_dir_recursive_absolute("user://" + kind)
	return ProjectSettings.globalize_path("user://" + kind)


## The game's own (built-in) folder for a kind of content.
static func builtin_dir(kind: String) -> String:
	var b: String = data_dirs(kind)[1]
	return ProjectSettings.globalize_path(b) if b.begins_with("res://") else b


func load_tileset(name: String) -> void:
	var sets: Dictionary = available_tilesets()
	if TILESET_ALIASES.has(name):
		name = TILESET_ALIASES[name]
	if not sets.has(name):
		name = "Outpostx16" if sets.has("Outpostx16") else "RetroDaysTileset" if sets.has("RetroDaysTileset") else ("None" if sets.size() <= 1 else sets.keys()[1])
	tileset_name = name
	tileset = Tileset.new()
	if name == "None":
		tileset.setup_ascii()
	else:
		tileset.load_dir(sets[name].path)
		tileset.apply_mods(mod_tilesets)


## Every tileset found (a folder with tile_config.json, CBN format), by
## folder name: {name: {"view": shown name, "id": its NAME (what mod
## tilesets name), "path", "user": in the player's folder}}. "None" is
## ASCII (CBN symbols and colours).
func available_tilesets() -> Dictionary:
	var out := {"None": {"view": "ASCII", "id": "", "path": "", "user": false}}
	for root in data_dirs("tilesets"):
		var d := DirAccess.open(root)
		if d == null:
			continue
		var subs: Array = d.get_directories()
		subs.sort()
		for sub in subs:
			var p: String = root.path_join(sub)
			if out.has(sub) or not FileAccess.file_exists(p.path_join("tile_config.json")):
				continue
			var info := {"view": sub, "id": sub, "path": p, "user": root.begins_with("user://")}
			var txt := p.path_join("tileset.txt")
			if FileAccess.file_exists(txt):
				for line in FileAccess.get_file_as_string(txt).split("\n"):
					line = line.strip_edges()
					if line.begins_with("NAME:"):
						info.id = line.substr(5).strip_edges()
					elif line.begins_with("VIEW:"):
						info.view = line.substr(5).strip_edges()
			out[sub] = info
	return out


func _collect_files(dir_path: String, out: Array) -> void:
	var d := DirAccess.open(dir_path)
	if d == null:
		return
	d.list_dir_begin()
	var entries: Array = []
	var name := d.get_next()
	while name != "":
		if not name.begins_with("."):
			entries.append([name, d.current_is_dir()])
		name = d.get_next()
	d.list_dir_end()
	entries.sort_custom(func(a, b): return a[0] < b[0])
	for e in entries:
		var p: String = dir_path.path_join(e[0])
		if e[1]:
			_collect_files(p, out)
		elif String(e[0]).ends_with(".json") and e[0] != "modinfo.json":
			out.append(p)


## Every mod found (a folder with a modinfo.json, CBN format), the player's
## own first (so theirs replaces a built-in one with the same id):
## {id, name, description, authors, deps, path (its data), folder, core
## (base content: CBN), required (always loaded: Outpost 6), user (in the
## player's folder), names (core: the name lists)}.
func available_mods() -> Array:
	var out: Array = []
	var seen := {}
	for root in data_dirs("mods"):
		var d := DirAccess.open(root)
		if d == null:
			continue
		var subs: Array = d.get_directories()
		subs.sort()
		for sub in subs:
			var info_path: String = root.path_join(sub).path_join("modinfo.json")
			if not FileAccess.file_exists(info_path):
				continue
			var data = JSON.parse_string(FileAccess.get_file_as_string(info_path))
			if typeof(data) == TYPE_DICTIONARY:
				data = [data]
			if typeof(data) != TYPE_ARRAY:
				continue
			for o in data:
				if typeof(o) != TYPE_DICTIONARY or o.get("type", "") != "MOD_INFO":
					continue
				var id := str(o.get("id", sub))
				if seen.has(id):
					continue
				seen[id] = true
				var folder: String = root.path_join(sub)
				var path: String = folder
				if o.has("path"):
					path = folder.path_join(str(o.path))
				var deps: Array = []
				for dep in o.get("dependencies", []):
					deps.append(str(dep))
				out.append({"id": id, "name": _raw_name(o.get("name", id)),   # (a mod's name isn't translated)
					"description": _raw_name(str(o.get("description", ""))),
					"authors": o.get("authors", []), "deps": deps, "path": path, "folder": folder,
					"core": bool(o.get("core", false)), "required": bool(o.get("o6_required", false)),
					"auto": bool(o.get("o6_auto", false)),
					"user": root.begins_with("user://"),
					"names": folder.path_join(str(o.o6_names)) if o.has("o6_names") else "",
					# (content a later mod replaces: its ids, and maps for the same places)
					"base_content": folder.path_join(str(o.o6_base_content)) if o.has("o6_base_content") else ""})
	return out


## Old mod ids and what they are now ("o6_base", Outpost 6's base content,
## is part of the "outpost6" mod).
const MOD_ALIASES := {"o6_base": "outpost6"}


## Cataclysm's content, when it's loaded (the "core" mod: CBN), else
## Outpost 6's own mod; {} if neither is.
func base_mod() -> Dictionary:
	var order := load_order()
	for m in order:
		if m.core:
			return m
	return order[0] if not order.is_empty() else {}


## The mods to load, in order: Settings' load order (the mod manager's), by
## default Outpost 6's own mod, Cataclysm's content (CBN: it replaces
## Outpost 6's base content where they share ids), the mods the player
## turned on, then the ones loaded by themselves (o6_auto); each after its
## dependencies.
func load_order() -> Array:
	return order_for(available_mods(), Settings.mods, Settings.core_off, Settings.mod_order, true)


## The load order for a choice of mods: `enabled` the optional ones turned
## on (in the order they were), `off` the always-loaded ones turned off,
## `order` the player's order (ids; [] for the default). Used by the mod
## manager to show the order before it's applied.
func order_for(avail: Array, enabled: Array, off: Array, order: Array, warn_missing: bool = false) -> Array:
	var mods := {}
	for m in avail:
		mods[m.id] = m
	var on: Array = []   # ids, in the default order
	off = off.map(func(id): return MOD_ALIASES.get(id, id))
	for m in avail:
		if m.required and not m.id in off:
			on.append(m.id)
	for m in avail:
		if m.core and not m.required and not m.id in off:
			on.append(m.id)
	var add := func(id, self_ref):
		id = MOD_ALIASES.get(id, id)
		if id in on:
			return
		if not mods.has(id):
			if warn_missing and not id in ["dda", "bn"]:
				warn("mod not found: %s" % id)
			return
		var m: Dictionary = mods[id]
		if m.core or m.required or m.auto:
			return   # (always loaded unless turned off: not turned on by another mod)
		for dep in m.deps:
			self_ref.call(dep, self_ref)
			if warn_missing and not MOD_ALIASES.get(dep, dep) in on and not dep in ["dda"]:
				warn("%s needs %s, which is not loaded" % [id, dep])
		on.append(id)
	for id in enabled:
		add.call(id, add)
	for m in avail:
		if m.auto and not m.id in off and m.deps.all(func(d): return MOD_ALIASES.get(d, d) in on):
			on.append(m.id)
	if on.is_empty() and warn_missing:
		warn("no content found (data/mods/outpost6)" if off.is_empty() else "all content turned off in the mod manager")
	# the player's order: the ids they placed, in their order; others where
	# the default puts them, after those
	var pos := {}
	var ord: Array = order.map(func(id): return MOD_ALIASES.get(id, id))
	for i in on.size():
		var k: int = ord.find(on[i])
		pos[on[i]] = k if k >= 0 else ord.size() + i
	var out: Array = on.duplicate()
	out.sort_custom(func(x, y): return pos[x] < pos[y])
	# each after its dependencies
	for _pass in out.size():
		var moved := false
		for i in out.size():
			var id: String = out[i]
			var last := -1
			for dep in mods[id].deps:
				last = maxi(last, out.find(MOD_ALIASES.get(dep, dep)))
			if last > i:
				out.remove_at(i)
				out.insert(last, id)
				moved = true
				break
		if not moved:
			break
	return out.map(func(id): return mods[id])


func _load_file(path: String, source: String) -> void:
	var text := FileAccess.get_file_as_string(path)
	if text == "":
		return
	var json := JSON.new()
	if json.parse(text) != OK:
		report.parse_errors.append("%s:%d %s" % [path, json.get_error_line(), json.get_error_message()])
		return
	var data = json.data
	if typeof(data) == TYPE_DICTIONARY:
		data = [data]
	if typeof(data) != TYPE_ARRAY:
		return
	for k in data.size():
		var o = data[k]
		if typeof(o) == TYPE_DICTIONARY:
			_register(o, source, path, k)


func _count(dict: Dictionary, key) -> void:
	dict[key] = dict.get(key, 0) + 1


func _register(o: Dictionary, source: String, path: String = "", pos: int = -1) -> void:
	var type: String = str(o.get("type", ""))
	if type == "MOD_INFO":
		return   # (read by available_mods)
	report.objects += 1
	var ns := ""
	if type in TIER1_ITEM_TYPES:
		ns = "item"
	elif type in OTHER_ITEM_TYPES:
		ns = "item"
		_count(report.items_as_generic, type)
	elif TYPE_NS.has(type):
		ns = TYPE_NS[type]
	elif type == "mod_tileset":
		var mt: Dictionary = o.duplicate()
		mt["_root"] = _cur_root
		mod_tilesets.append(mt)
		_count(report.types_loaded, type)
		return
	elif type == "sound_effect" or type == "playlist":
		var ms: Dictionary = o.duplicate()
		ms["_root"] = _cur_root
		mod_sounds.append(ms)
		_count(report.types_loaded, type)
		return
	elif type.begins_with("o6_"):
		if not o6.has(type):
			o6[type] = {}
		var oid := str(o.get("id", "default"))
		if (o.has("extend") or o.has("delete")) and o6[type].has(oid):
			# (a later mod adding to it - Cataclysm's rules adding its traits,
			# its map extras - rather than replacing it)
			var merged: Dictionary = o6[type][oid].duplicate(true)
			_o6_delete(merged, o.get("delete", {}))
			_o6_extend(merged, o.get("extend", {}))
			o6[type][oid] = merged
		else:
			o6[type][oid] = o
		_bal_cache = {}
		_scen_cache = {}
		_count(report.types_loaded, type)
		return
	elif type == "overlay_order":
		# (the order mutation and bionic sprites are drawn in; a later mod's wins)
		for e in _as_array(o.get("overlay_ordering", [])):
			if typeof(e) == TYPE_DICTIONARY:
				for oid in _as_array(e.get("id", [])):
					overlay_order[str(oid)] = int(e.get("order", 9999))
		_count(report.types_loaded, type)
		return
	elif type == "MONSTER_BLACKLIST" or type == "MONSTER_WHITELIST":
		# (a mod taking monsters out: "No Fungal Monsters"; or keeping only some: "No Monsters")
		var lst: Dictionary = mon_white if type == "MONSTER_WHITELIST" else mon_black
		for k in ["monsters", "categories"]:
			for v in _as_array(o.get(k, [])):
				lst[k][str(v)] = true
		if type == "MONSTER_WHITELIST" and str(o.get("mode", "")) == "EXCLUSIVE":
			mon_white.exclusive = true
		_count(report.types_loaded, type)
		return
	elif type in DEFERRED_TYPES:
		_count(report.types_deferred, type)
		return
	elif type in NOT_PLANNED_TYPES:
		_count(report.types_not_planned, type)
		return
	else:
		_count(report.types_unknown, type if type != "" else tr("(no type)"))
		return
	_count(report.types_loaded, type)

	if ns == "mapgen":
		var om = o.get("om_terrain", o.get("nested_mapgen_id", o.get("update_mapgen_id", "")))
		if source == "cbn":
			# CBN mapgen: only indexed here and parsed again when an expedition needs it.
			report.mapgen_cbn_count += 1
			if str(o.get("method", "json")) != "json":
				return
			var mkeys: Array = [str(o.update_mapgen_id)] if o.has("update_mapgen_id") else _mapgen_keys(om)
			for k in mkeys:
				# base content's maps of a place give way to a later mod's (CBN's
				# houses replace Outpost 6's, not join them)
				var fk: String = "mapgen:" + str(k)
				if _cur_fallback:
					if mapgen_index.has(k) and not _fallback.has(fk):
						continue
					_fallback[fk] = true
				elif _fallback.has(fk):
					_fallback.erase(fk)
					mapgen_index.erase(k)
				if not mapgen_index.has(k):
					mapgen_index[k] = []
				mapgen_index[k].append([path, pos])
			return
		var keys: Array = []
		if typeof(om) == TYPE_ARRAY:
			for row in om:
				if typeof(row) == TYPE_ARRAY:
					keys.append_array(row)
				else:
					keys.append(row)
		else:
			keys.append(om)
		for k in keys:
			if not mapgen.has(k):
				mapgen[k] = []
			mapgen[k].append(o)
		return

	if ns == "recipe" and o.get("obsolete", false):
		var rid := _recipe_id(o)
		raw.recipe.erase(rid)
		return

	var ids: Array = []
	if ns == "recipe" or ns == "uncraft":
		ids = [_recipe_id(o)]
	elif ns == "monstergroup" or ns == "named_color":
		ids = [o.get("name", o.get("id", ""))]
	elif o.has("abstract"):
		ids = [o.abstract]
	else:
		var idv = o.get("id", "")
		ids = idv if typeof(idv) == TYPE_ARRAY else [idv]

	for id in ids:
		id = str(id)
		if id == "":
			continue
		var fkey: String = ns + ":" + id
		# (an ordinary mod's "extend" of something that's there already adds
		# to it: as if it copied from itself)
		if source == "mod" and o.has("extend") and not o.has("copy-from") and raw[ns].has(id) and ns != "monstergroup":
			o = o.duplicate()
			o["copy-from"] = id
		if _cur_fallback:
			if raw[ns].has(id) and not _fallback.has(fkey):
				continue   # (base content: a later mod's already here)
			_fallback[fkey] = true
		elif _fallback.has(fkey):
			_fallback.erase(fkey)
			if str(o.get("copy-from", "")) != id and not (source == "mod" and ns == "monstergroup" and not o.get("override", false)):
				raw[ns].erase(id)   # (replacing the base content's, not added to it)
			# (one that copies from itself changes the base content's: kept below as its
			# parent; an ordinary mod's monster group adds to the base content's)
		if ns == "monstergroup" and raw[ns].has(id) and not o.get("override", false):
			var prev: Dictionary = raw[ns][id].duplicate(true)
			prev.monsters = prev.get("monsters", []) + o.get("monsters", [])
			if o.has("default"):
				prev["default"] = o["default"]
			raw[ns][id] = prev
			continue
		var obj := o
		if str(o.get("copy-from", "")) == id and raw[ns].has(id):
			# Overriding an earlier definition of the same id.
			_prev_counter += 1
			var prev_key := "%s#prev%d" % [id, _prev_counter]
			raw[ns][prev_key] = raw[ns][id]
			_abstract[prev_key] = true
			obj = o.duplicate()
			obj["copy-from"] = prev_key
		if raw[ns].has(id) and str(o.get("copy-from", "")) == id and origin.has(fkey):
			if not _cur_mod in origin[fkey]:
				origin[fkey].append(_cur_mod)   # (changed by this mod)
		else:
			origin[fkey] = [_cur_mod]
		raw[ns][id] = obj
		if o.has("abstract"):
			_abstract[ns + ":" + id] = true
		_used_field_check(ns, o)


static func _mapgen_keys(om) -> Array:
	var keys: Array = []
	if typeof(om) == TYPE_ARRAY:
		for row in om:
			if typeof(row) == TYPE_ARRAY:
				keys.append_array(row)
			else:
				keys.append(row)
	elif om != null and str(om) != "":
		keys.append(om)
	return keys


## Mapgen objects for an overmap terrain or nested chunk id: Outpost 6 /
## mods first, then CBN's own (parsed from disk on demand).
func mapgen_for(key: String) -> Array:
	if mapgen.has(key):
		return mapgen[key]
	var out: Array = []
	for ref in mapgen_index.get(key, []):
		var arr = _mapgen_file_cache.get(ref[0])
		if arr == null:
			if _mapgen_file_cache.size() > 40:
				_mapgen_file_cache.clear()
			arr = JSON.parse_string(FileAccess.get_file_as_string(ref[0]))
			if typeof(arr) == TYPE_DICTIONARY:
				arr = [arr]
			_mapgen_file_cache[ref[0]] = arr
		if typeof(arr) == TYPE_ARRAY and ref[1] < arr.size():
			out.append(arr[ref[1]])
	return out


func effect_name(id: String, intensity: int = 1) -> String:
	var e: Dictionary = effects.get(id, {})
	var n = e.get("name", id)
	if typeof(n) == TYPE_ARRAY:
		if n.is_empty():
			return id
		return tr_name(n[clampi(intensity - 1, 0, n.size() - 1)])
	var t := tr_name(n)
	return t if t != "" else id


func morale_text(id: String, arg: String = "") -> String:
	var m: Dictionary = morale_types.get(id, {})
	var t := tr_name(m.get("text", id))
	return t.replace("%s", arg) if t != "" else id


func _recipe_id(o: Dictionary) -> String:
	if o.has("id"):
		return str(o.id)
	if o.has("abstract"):
		return str(o.abstract)
	var r := str(o.get("result", ""))
	if o.has("id_suffix"):
		r += "_" + str(o.id_suffix)
	return r


func _used_field_check(ns: String, o: Dictionary) -> void:
	if not USED_FIELDS.has(ns):
		return
	var used: Array = USED_FIELDS[ns]
	for k in o:
		if k.begins_with("//") or k == "__f":
			continue
		if not k in used:
			_count(report.ignored_fields, ns + "." + k)


# ------------------------------------------------------------ inheritance

func _resolve(ns: String, id: String, depth: int = 0) -> Dictionary:
	if _resolved[ns].has(id):
		return _resolved[ns][id]
	var obj = raw[ns].get(id)
	if obj == null:
		return {}
	var out: Dictionary
	var parent_id = obj.get("copy-from")
	if parent_id != null and depth < 32:
		var parent := _resolve(ns, str(parent_id), depth + 1)
		if parent.is_empty():
			warn("copy-from target missing: %s -> %s" % [id, parent_id])
		out = _inherit(parent, obj)
	else:
		out = _inherit({}, obj)
	_resolved[ns][id] = out
	return out


const _META_KEYS := ["copy-from", "extend", "delete", "relative", "proportional", "abstract"]

func _inherit(parent: Dictionary, child: Dictionary) -> Dictionary:
	var out: Dictionary = parent.duplicate(true)
	out.erase("abstract")
	for k in child:
		if not k in _META_KEYS:
			out[k] = child[k]
	if child.has("relative") and typeof(child.relative) == TYPE_DICTIONARY:
		for k in child.relative:
			out[k] = _apply_rel(out.get(k), child.relative[k], false)
	if child.has("proportional") and typeof(child.proportional) == TYPE_DICTIONARY:
		for k in child.proportional:
			out[k] = _apply_rel(out.get(k), child.proportional[k], true)
	if child.has("extend") and typeof(child.extend) == TYPE_DICTIONARY:
		for k in child.extend:
			var base = out.get(k, [])
			if typeof(base) != TYPE_ARRAY:
				base = [base]
			var add = child.extend[k]
			if typeof(add) != TYPE_ARRAY:
				add = [add]
			out[k] = base + add
	if child.has("delete") and typeof(child.delete) == TYPE_DICTIONARY:
		for k in child.delete:
			var base = out.get(k)
			if typeof(base) != TYPE_ARRAY:
				continue
			var rem = child.delete[k]
			if typeof(rem) != TYPE_ARRAY:
				rem = [rem]
			var kept: Array = []
			for v in base:
				if not v in rem:
					kept.append(v)
			out[k] = kept
	return out


func _apply_rel(base, delta, prop: bool):
	var tb := typeof(base)
	var td := typeof(delta)
	if tb == TYPE_DICTIONARY and td == TYPE_DICTIONARY:
		var out: Dictionary = base.duplicate(true)
		for k in delta:
			out[k] = _apply_rel(out.get(k), delta[k], prop)
		return out
	if tb == TYPE_ARRAY and td == TYPE_DICTIONARY:
		# e.g. damage given as a list of damage units
		var arr: Array = base.duplicate(true)
		for i in arr.size():
			if typeof(arr[i]) == TYPE_DICTIONARY:
				arr[i] = _apply_rel(arr[i], delta, prop)
		return arr
	if base == null:
		return null if prop else delta
	if (tb == TYPE_INT or tb == TYPE_FLOAT) and (td == TYPE_INT or td == TYPE_FLOAT):
		var v: float = base * delta if prop else base + delta
		if tb == TYPE_INT and (td == TYPE_INT or prop) and is_equal_approx(v, round(v)):
			return int(v)
		return v
	if tb == TYPE_STRING and Units.is_unit_string(base):
		return Units.combine_unit(base, delta, prop)
	if (tb == TYPE_INT or tb == TYPE_FLOAT) and td == TYPE_STRING and not prop:
		return Units.combine_unit(delta, base, false) if Units.is_unit_string(delta) else base
	return base


func _finalize() -> void:
	for ns in raw:
		_resolved[ns] = {}
	var targets := {
		"item": items, "terrain": terrain, "furniture": furniture, "monster": monsters,
		"recipe": recipes, "construction": constructions, "construction_group": construction_groups,
		"requirement": requirements, "tool_quality": qualities, "item_group": item_groups,
		"monstergroup": monster_groups, "skill": skills, "palette": palettes, "species": species,
		"region_settings": regional, "ammunition_type": ammo_types,
		"effect": effects, "vitamin": vitamins, "morale_type": morale_types, "weather_type": weather_types,
		"profession": professions, "overmap_terrain": overmap_terrain, "overmap_special": overmap_specials,
		"city_building": city_buildings, "uncraft": uncrafts, "material": materials, "body_part": body_parts,
		"item_category": item_categories, "recipe_category": recipe_categories,
		"field_type": field_types, "trap": traps, "monster_attack": monster_attacks, "gate": gates,
		"ammo_effect": ammo_effects, "npc_class": npc_classes,
		"vehicle_part": vehicle_parts, "vehicle": vehicle_protos, "vehicle_group": vehicle_groups,
		"harvest": harvests, "mutation": mutations, "map_extra": map_extras,
		"named_color": named_colors, "bionic": bionics, "mutation_category": mutation_categories,
		"enchantment": enchantments,
	}
	# (loading again, with other mods: nothing left over from the last time)
	for ns in targets:
		targets[ns].clear()
	for ns in raw:
		if not targets.has(ns):
			continue
		var reg: Dictionary = targets[ns]
		for id in raw[ns]:
			if _abstract.has(ns + ":" + id) or _abstract.has(id):
				continue
			var obj := _resolve(ns, id)
			if obj.has("abstract"):
				continue
			reg[id] = obj
	# Vehicle part shapes (CBN): a part with "shapes" stands for one part per
	# direction, id <part>_<direction> ("frame" -> "frame_vertical_2"), with
	# that shape's symbol. Abstract ones too (their copies inherit shapes).
	if raw.has("vehicle_part"):
		for id in raw["vehicle_part"]:
			if str(id).contains("#"):
				continue   # (a mod's earlier version of a part it overrides)
			var o := _resolve("vehicle_part", id)
			var shapes = o.get("shapes", [])
			if typeof(shapes) != TYPE_ARRAY or shapes.is_empty():
				continue
			for sh in shapes:
				if typeof(sh) != TYPE_DICTIONARY:
					continue
				var vid := "%s_%s" % [id, str(sh.get("direction", ""))]
				if not vehicle_part_shapes.has(str(id)):
					vehicle_part_shapes[str(id)] = []
				if not vid in vehicle_part_shapes[str(id)]:
					vehicle_part_shapes[str(id)].append(vid)
				if vehicle_parts.has(vid):
					continue
				var v: Dictionary = o.duplicate(true)
				v.erase("abstract")
				v.erase("shapes")
				v["id"] = vid
				v["base_part"] = str(id)
				if sh.has("symbol"):
					v["symbol"] = sh.symbol
				vehicle_parts[vid] = v
	_make_corpses()
	# Recipes whose result item does not exist are dropped (with a count).
	for rid in recipes.keys():
		if not items.has(str(recipes[rid].get("result", ""))):
			recipes.erase(rid)
			warn("recipe result item missing (dropped)")
	raw.clear()
	_resolved.clear()
	_apply_monster_lists()


## Is this monster kept out by a mod's MONSTER_BLACKLIST / WHITELIST?
## (CBN: a whitelisted id or category always stays; with an EXCLUSIVE
## whitelist, everything else goes)
func monster_blocked(mid: String) -> bool:
	if mon_black.monsters.is_empty() and mon_black.categories.is_empty() and not mon_white.exclusive:
		return false
	var cats: Array = _as_array(monsters.get(mid, {}).get("categories", []))
	if mon_white.monsters.has(mid) or cats.any(func(c): return mon_white.categories.has(str(c))):
		return false
	if mon_white.exclusive:
		return true
	return mon_black.monsters.has(mid) or cats.any(func(c): return mon_black.categories.has(str(c)))


## Takes blocked monsters out of the monster groups (and a group's default:
## the first one left, or none).
func _apply_monster_lists() -> void:
	if mon_black.monsters.is_empty() and mon_black.categories.is_empty() and not mon_white.exclusive:
		return
	var n := 0
	for gid in monster_groups:
		var g: Dictionary = monster_groups[gid]
		# (a blacklisted category naming the group itself: all of it)
		var all_out: bool = mon_black.categories.has(str(gid)) and not mon_white.categories.has(str(gid))
		var keep: Array = []
		for e in _as_array(g.get("monsters", [])):
			if typeof(e) == TYPE_DICTIONARY and e.has("monster") and (all_out or monster_blocked(str(e.monster))):
				n += 1
				continue
			keep.append(e)
		g["monsters"] = keep
		var d := str(g.get("default", ""))
		if d != "" and (all_out or monster_blocked(d)):
			g["default"] = ""
			for e in keep:
				if typeof(e) == TYPE_DICTIONARY and e.has("monster"):
					g["default"] = str(e.monster)
					break
	report["monsters_blocked"] = n


# ---------------------------------------------------------------- corpses

## CBN makes a corpse item at runtime from the monster type (its weight,
## volume, material, "<monster> corpse"). Here each monster that leaves one
## gets its own item, `corpse_<monster id>`: the id CBN tilesets draw it with
## (falling back to the plain corpse sprite), and one any item code can count,
## haul and store. People leave `corpse_generic_human`.
func _make_corpses() -> void:
	var base: Dictionary = items.get("corpse", {})
	if base.is_empty():
		return
	for mid in monsters:
		var m: Dictionary = monsters[mid]
		if not leaves_corpse(mid):
			continue
		var o: Dictionary = base.duplicate(true)
		o.erase("conditional_names")
		o["id"] = "corpse_" + mid
		o["name"] = {"str": tr("%s corpse") % tr_name(m.get("name", mid))}
		o["weight"] = m.get("weight", "40 kg")
		o["volume"] = m.get("volume", "40 L")
		o["material"] = m.get("material", ["flesh"])
		o["corpse"] = mid
		o["looks_like"] = "corpse"
		o["category"] = "corpses"
		o["description"] = tr("A dead %s.") % tr_name(m.get("name", mid))
		items[o.id] = o
	var hu: Dictionary = items.get("corpse_generic_human", {})
	if not hu.is_empty():
		hu["corpse"] = "human"
		hu["category"] = "corpses"
		hu.erase("conditional_names")
		if Units.weight_g(hu.get("weight", 0)) <= 0.0:
			hu["weight"] = "70 kg"
		if Units.volume_ml(hu.get("volume", 0)) <= 0.0:
			hu["volume"] = "62500 ml"
	if not item_categories.has("corpses"):
		item_categories["corpses"] = {"id": "corpses", "name": "CORPSES", "sort_rank": 26}


## CBN mdeath "NORMAL" leaves a body; robots break, blobs split, some melt.
func leaves_corpse(mid: String) -> bool:
	var m: Dictionary = monsters.get(mid, {})
	if m.is_empty() or mid == "mon_null":
		return false
	var sp := as_array(m.get("species", []))
	if "ROBOT" in sp or "ROBOT_FLYING" in sp or "HALLUCINATION" in sp:
		return false
	return as_array(m.get("death_function", ["NORMAL"])).has("NORMAL")


## The corpse item a monster leaves ("" for none).
func corpse_item(mid: String) -> String:
	return "corpse_" + mid if items.has("corpse_" + mid) else ""


## A corpse item's monster type ("human" for people, "" if not a corpse).
func corpse_of(id: String) -> String:
	return str(items.get(id, {}).get("corpse", ""))


## CBN creature size from volume (as BN works it out when "size" is not given):
## 0 tiny, 1 small, 2 medium, 3 large, 4 huge.
func monster_size(mid: String) -> int:
	if mid == "human":
		return 2
	var m: Dictionary = monsters.get(mid, {})
	var sz = m.get("size", null)
	if sz != null:
		return maxi(0, ["TINY", "SMALL", "MEDIUM", "LARGE", "HUGE"].find(str(sz)))
	var v := Units.volume_ml(m.get("volume", "62500 ml"))
	if v <= 7500.0:
		return 0
	if v <= 46250.0:
		return 1
	if v <= 77500.0:
		return 2
	if v <= 483750.0:
		return 3
	return 4


# ---------------------------------------------------------------- tables

func _build_tables() -> void:
	ter_list = ["t_null"]
	ter_idx = {"t_null": 0}
	ter_info = [_mk_info({"id": "t_null", "name": "nothing", "move_cost": 2, "flags": ["TRANSPARENT", "FLAT"]}, false)]
	var ids := terrain.keys()
	ids.sort()
	for id in ids:
		ter_idx[id] = ter_list.size()
		ter_list.append(id)
		ter_info.append(_mk_info(terrain[id], false))
	for id in ids:
		for a in _as_array(terrain[id].get("alias", [])):
			if not ter_idx.has(a):
				ter_idx[a] = ter_idx[id]
	# the space between floors on a map with z-levels: solid, dark, never drawn
	ter_idx["t_o6_void"] = ter_list.size()
	ter_list.append("t_o6_void")
	ter_info.append(_mk_info({"id": "t_o6_void", "name": "nothing", "move_cost": 0, "flags": ["O6_VOID", "NOITEM"]}, false))
	furn_list = ["f_null"]
	furn_idx = {"f_null": 0}
	furn_info = [_mk_info({"id": "f_null", "name": "", "move_cost_mod": 0, "flags": []}, true)]
	ids = furniture.keys()
	ids.sort()
	for id in ids:
		furn_idx[id] = furn_list.size()
		furn_list.append(id)
		furn_info.append(_mk_info(furniture[id], true))
	for id in ids:
		for a in _as_array(furniture[id].get("alias", [])):
			if not furn_idx.has(a):
				furn_idx[a] = furn_idx[id]


func _mk_info(o: Dictionary, is_furn: bool) -> Dictionary:
	var flags := {}
	for f in _as_array(o.get("flags", [])):
		flags[f] = true
	var group := ""
	var ct = o.get("connects_to", "")
	if typeof(ct) == TYPE_ARRAY:
		ct = ct[0] if ct.size() > 0 else ""
	group = str(ct)
	if group == "" and (flags.has("WALL") or flags.has("CONNECT_TO_WALL")):
		group = "WALL"
	var info := {
		"id": o.get("id", ""),
		"name": tr_name(o.get("name", "")),
		"flags": flags,
		"coverage": int(o.get("coverage", 0)),
		"transparent": flags.has("TRANSPARENT"),
		"group": group,
		"bash": o.get("bash", null),
		"deconstruct": o.get("deconstruct", null),
		"open": str(o.get("open", "")),
		"close": str(o.get("close", "")),
		"workbench": o.get("workbench", null),
		"pseudo": _as_array(o.get("crafting_pseudo_item", [])),
		"symbol": str(o.get("symbol", "?")),
		"roof": str(o.get("roof", "")),
		"comfort": int(o.get("comfort", 0)),
		"bed_warmth": float(o.get("floor_bedding_warmth", 0)),
		"examine": str(o.get("examine_action", "")),
		"trap": str(o.get("trap", "")),
		"color": o.get("color", o.get("bgcolor", "light_gray")),
		"noitem": flags.has("NOITEM"),
		# BN: a tile holds 1000 L unless the terrain or furniture says otherwise
		"max_volume_ml": Units.volume_ml(o.get("max_volume", "1000 L")) if o.has("max_volume") else 1000000.0,
		"storage": flags.has("PLACE_ITEM") or flags.has("CONTAINER"),
		# CBN: shut away inside it, not seen till looted (an open safe or crate shows them)
		"hides_items": flags.has("CONTAINER") and not str(o.get("id", "")).ends_with("_o") and not o.has("close"),
		"table": flags.has("FLAT_SURF"),
	}
	if is_furn:
		info["move_mod"] = int(o.get("move_cost_mod", 0))
	else:
		info["move_cost"] = int(o.get("move_cost", 2))
	return info


func _load_names() -> void:
	var nf := ""
	for m in load_order():   # (the last loaded mod with names: Cataclysm's, else Outpost 6's)
		if str(m.get("names", "")) != "":
			nf = str(m.names)
	if nf == "" or not FileAccess.file_exists(nf):
		return
	var data = JSON.parse_string(FileAccess.get_file_as_string(nf))
	if typeof(data) != TYPE_ARRAY:
		return
	for e in data:
		if typeof(e) != TYPE_DICTIONARY:
			continue
		match e.get("usage", ""):
			"given":
				if e.get("gender", "") == "male":
					names.male.append(e.name)
				else:
					names.female.append(e.name)
			"family":
				names.family.append(e.name)


func _scan_flags() -> void:
	for reg in [items, terrain, furniture, monsters]:
		for id in reg:
			for f in _as_array(reg[id].get("flags", [])):
				if typeof(f) == TYPE_STRING and not f in IMPLEMENTED_FLAGS:
					_count(report.unimplemented_flags, f)


func _write_report() -> void:
	var lines: PackedStringArray = []
	lines.append("Outpost 6 — CBN content load report")
	lines.append("Files: %d   Objects: %d   Time: %d ms   Mods: %s" % [report.files, report.objects, report.get("load_ms", 0), ", ".join(report.mods)])
	lines.append("Items %d | terrain %d | furniture %d | monsters %d | recipes %d | constructions %d | item groups %d" % [
		items.size(), terrain.size(), furniture.size(), monsters.size(), recipes.size(), constructions.size(), item_groups.size()])
	lines.append("CBN mapgen entries counted (tier 2, not kept yet): %d" % report.mapgen_cbn_count)
	for section in ["parse_errors", "types_loaded", "items_as_generic", "types_deferred", "types_not_planned", "types_unknown", "warnings", "ignored_fields", "unimplemented_flags"]:
		lines.append("")
		lines.append("== %s ==" % section)
		var v = report[section]
		if typeof(v) == TYPE_ARRAY:
			for e in v:
				lines.append("  " + str(e))
		else:
			var keys: Array = v.keys()
			keys.sort_custom(func(a, b): return v[a] > v[b])
			for k in keys:
				lines.append("  %6d  %s" % [v[k], k])
	var f := FileAccess.open("user://load_report.txt", FileAccess.WRITE)
	if f:
		f.store_string("\n".join(lines))
	for rid in recipes:
		recipes[rid]["_rid"] = rid   # recipes know their own id (recipe knowledge, queues)
	print("[Content] loaded %d objects from %d files in %d ms. items=%d terrain=%d furniture=%d monsters=%d recipes=%d constructions=%d. Unknown types: %d, unimplemented flags: %d. Report: %s" % [
		report.objects, report.files, report.get("load_ms", 0), items.size(), terrain.size(), furniture.size(),
		monsters.size(), recipes.size(), constructions.size(), report.types_unknown.size(),
		report.unimplemented_flags.size(), ProjectSettings.globalize_path("user://load_report.txt")])
	if report.parse_errors.size() > 0:
		push_warning("[Content] %d JSON parse errors, see report" % report.parse_errors.size())


# ---------------------------------------------------------------- helpers

static func _as_array(v) -> Array:
	if v == null:
		return []
	if typeof(v) == TYPE_ARRAY:
		return v
	return [v]


## A number from JSON that might be a string, null or a list.
static func num(v, default_v: float = 0.0) -> float:
	match typeof(v):
		TYPE_INT, TYPE_FLOAT:
			return float(v)
		TYPE_STRING:
			return v.to_float() if v.is_valid_float() else default_v
		TYPE_BOOL:
			return 1.0 if v else 0.0
	return default_v


static func as_array(v) -> Array:
	return _as_array(v)


## Reads names given as {"str": ..., "str_pl": ...} or plain strings, in the
## language in use (lang.gd; `count` picks the plural form).
## Debug: which mod something came from ("Bright Nights", "Bright Nights,
## changed by Outpost 6"); "" if not known. ns: "item", "terrain",
## "furniture", "monster"…
func source_text(ns: String, id: String) -> String:
	var o: Array = origin.get(ns + ":" + id, [])
	if o.is_empty():
		return ""
	if o.size() == 1:
		return str(o[0])
	return Lang.t("%s, changed by %s") % [str(o[0]), ", ".join(PackedStringArray(o.slice(1).map(func(x): return str(x))))]


static func _raw_name(v) -> String:
	var t: String = str(v.get("str_sp", v.get("str", ""))) if typeof(v) == TYPE_DICTIONARY else str(v)
	# (CBN's color tags: "<color_cyan>Arcana</color>")
	var re := RegEx.create_from_string("</?color[^>]*>")
	return re.sub(t, "", true).strip_edges()


static func tr_name(v, plural: bool = false, count: int = -1) -> String:
	if typeof(v) == TYPE_STRING:
		if plural:
			return Lang.n(v, v + "s", count if count >= 0 else 2)
		return Lang.c(v)
	if typeof(v) == TYPE_DICTIONARY:
		var ctx := str(v.get("ctxt", ""))
		if v.has("str_sp"):
			return Lang.c(str(v.str_sp), ctx)
		if v.has("str"):
			if plural:
				return Lang.n(str(v.str), str(v.get("str_pl", str(v.str) + "s")), count if count >= 0 else 2, ctx)
			return Lang.c(str(v.str), ctx)
		if v.has("male"):
			return tr_name(v.male, plural, count)
	return ""


## A description (or any text) from the data, in the language in use.
static func tr_text(v) -> String:
	if typeof(v) == TYPE_ARRAY:
		return tr_text(v[0]) if not v.is_empty() else ""
	return tr_name(v)


func item_name(id: String, n: int = 1) -> String:
	var o: Dictionary = items.get(id, {})
	if o.is_empty():
		return id
	return tr_name(o.get("name", id), n != 1 and not is_charged(id), n)


func ter_id(i: int) -> String:
	return ter_list[i]


func furn_id(i: int) -> String:
	return furn_list[i]


func tidx(id: String) -> int:
	return ter_idx.get(id, -1)


func fidx(id: String) -> int:
	return furn_idx.get(id, -1)


func looks_like(id: String) -> String:
	for reg in [terrain, furniture, items, monsters]:
		if reg.has(id):
			return str(reg[id].get("looks_like", ""))
	return ""


func symbol_color(id: String) -> Array:
	if id.begins_with("player_") or id.begins_with("npc_"):
		return ["@", "white" if id.begins_with("player_") else ("light_red" if id.begins_with("npc_hostile") else "light_green")]
	for reg in [terrain, furniture, items, monsters]:
		if reg.has(id):
			var c = reg[id].get("color", reg[id].get("bgcolor", "light_gray"))
			if typeof(c) == TYPE_ARRAY:
				c = c[0] if c.size() > 0 else "light_gray"
			return [str(reg[id].get("symbol", "?")), str(c)]
	if traps.has(id):
		return [str(traps[id].get("symbol", "^")), str(traps[id].get("color", "light_gray"))]
	if field_types.has(id):
		var lv: Array = field_types[id].get("intensity_levels", [])
		if lv.size() > 0:
			return [str(lv[0].get("sym", "~")), str(lv[0].get("color", "light_gray"))]
	return ["?", "light_gray"]


# Items -------------------------------------------------------------------

func item(id: String) -> Dictionary:
	return items.get(id, {})


## Count-by-charges items (ammo, nails, multi-portion food): n counts charges.
func is_charged(id: String) -> bool:
	var o := item(id)
	var t: String = o.get("type", "")
	if t == "AMMO":
		return true
	if t == "COMESTIBLE" and int(o.get("charges", 1)) > 1:
		return true
	if str(o.get("phase", "")) == "liquid":
		return true   # liquids are counted in charges (250 ml of water each)
	return false


func default_charges(id: String) -> int:
	var o := item(id)
	if o.get("type", "") == "AMMO":
		return int(o.get("count", o.get("stack_size", 1)))
	return max(1, int(o.get("charges", 1)))


func stack_size(id: String) -> int:
	var o := item(id)
	return max(1, int(o.get("stack_size", o.get("count", o.get("charges", 1)))))


## Volume of n units, like CBN: charged items are measured per stack_size.
func item_volume_ml(id: String, n: int = 1) -> float:
	var v := Units.volume_ml(item(id).get("volume", 0))
	if is_charged(id):
		return v * n / float(stack_size(id))
	return v * n


## BN item category id: the item's own "category", or BN's default for its type.
func item_category(id: String) -> String:
	var o := item(id)
	var c := str(o.get("category", ""))
	if c != "" and item_categories.has(c):
		return c
	match str(o.get("type", "")):
		"GUN":
			return "guns"
		"MAGAZINE":
			return "magazines"
		"AMMO":
			return "ammo"
		"ARMOR", "TOOL_ARMOR", "PET_ARMOR":
			return "clothing"
		"COMESTIBLE":
			return "drugs" if str(o.get("comestible_type", "")) == "MED" else "food"
		"TOOL":
			return "tools"
		"BOOK":
			return "books"
		"GUNMOD", "TOOLMOD":
			return "mods"
		"CONTAINER":
			return "container"
		"BIONIC_ITEM":
			return "bionics"
	if num(o.get("bashing", 0)) + num(o.get("cutting", 0)) >= 8.0:
		return "weapons"
	return "other"


func category_name(cat: String) -> String:
	var c: Dictionary = item_categories.get(cat, {})
	var n := tr_name(c.get("name", cat))
	return n.capitalize() if n != "" else cat


func item_weight_g(id: String) -> float:
	return Units.weight_g(item(id).get("weight", 0))


## Value in cents of n units of an item, using price_postapoc as CBN does.
var _val_cache := {}
func item_value(id: String, n: int) -> float:
	var per = _val_cache.get(id)
	if per == null:
		var o := item(id)
		per = float(Units.price_cent(o.get("price_postapoc", o.get("price", 0))))
		if is_charged(id):
			per /= float(stack_size(id))
		_val_cache[id] = per
	return float(per) * n


## Item tool qualities as {QUALITY: level}. (MINE, breaking rock, is
## Outpost 6's: its base content gives it to the tools for it.)
var _q_cache := {}
func item_qualities(id: String) -> Dictionary:
	if _q_cache.has(id):
		return _q_cache[id]
	var out := {}
	var o := item(id)
	for q in _as_array(o.get("qualities", [])):
		if typeof(q) == TYPE_ARRAY and q.size() >= 2:
			out[str(q[0])] = max(int(out.get(str(q[0]), -999)), int(q[1]))
	_q_cache[id] = out
	return out


func is_gun(id: String) -> bool:
	return item(id).get("type", "") == "GUN"


## Real-time gun model built from CBN fields.
var _gun_cache := {}

func gun_info(id: String) -> Dictionary:
	if _gun_cache.has(id):
		return _gun_cache[id]
	var o := item(id)
	if typeof(o.get("gun_data")) == TYPE_DICTIONARY:
		o = o.duplicate()
		o.merge(o.gun_data, true)   # an underbarrel weapon
	var ammo_t = o.get("ammo", [])
	ammo_t = _as_array(ammo_t)
	var cap := int(num(o.get("clip_size", 0)))
	if cap <= 0:
		for m in _as_array(o.get("magazines", [])):
			if typeof(m) == TYPE_ARRAY and m.size() >= 2 and typeof(m[1]) == TYPE_ARRAY and m[1].size() > 0:
				var mag := item(str(m[1][0]))
				cap = int(num(mag.get("capacity", 0)))
				if cap > 0:
					break
	if cap <= 0:
		cap = 10
	var rd = o.get("ranged_damage", {})
	var bonus := 0.0
	if typeof(rd) == TYPE_DICTIONARY:
		bonus = num(rd.get("amount", 0))
	elif typeof(rd) == TYPE_ARRAY and rd.size() > 0 and typeof(rd[0]) == TYPE_DICTIONARY:
		bonus = num(rd[0].get("amount", 0))
	else:
		bonus = num(rd)
	var info := {
		"skill": str(o.get("skill", "gun")),
		"ammo_types": ammo_t,
		"capacity": cap,
		"dispersion": num(o.get("dispersion", 0)),
		"range_bonus": num(o.get("range", 0)),
		"damage_bonus": bonus,
		"reload_s": num(o.get("reload", 100), 100.0) / 100.0 * 1.6,
	}
	_gun_cache[id] = info
	return info


## Fire-rate multiplier from the gun's fastest CBN mode (AUTO / BURST N):
## 1 + 0.05 x (N - 1)^1.6, so 4 is ~1.3x, 8 ~2.1x, 16 (a minigun) ~4.8x.
## (The highest mode for now; picking a fire mode may come later.)
var _rate_cache := {}

func auto_rate_mult(id: String) -> float:
	if _rate_cache.has(id):
		return _rate_cache[id]
	var n := 1
	for m in _as_array(item(id).get("modes", [])):
		if typeof(m) == TYPE_ARRAY and m.size() >= 3 and str(m[0]) in ["AUTO", "BURST"]:
			n = max(n, int(num(m[2])))
	var r := 1.0 + 0.05 * pow(max(0, n - 1), 1.6)
	_rate_cache[id] = r
	return r


## The ammo item ids a gun accepts.
func ammo_items_for(types: Array) -> Array:
	var out: Array = []
	for id in items:
		var o: Dictionary = items[id]
		if o.get("type", "") != "AMMO":
			continue
		var at = o.get("ammo_type", "")
		for t in _as_array(at):
			if t in types:
				out.append(id)
				break
	return out


var ammo_effects := {}
var _ammo_cache := {}


## CBN ammo stats: damage, range, dispersion, recoil; pellets ("shot": count,
## half_angle in degrees); effects (CBN ammo_effect ids, own "explosion" too).
func ammo_info(id: String) -> Dictionary:
	if _ammo_cache.has(id):
		return _ammo_cache[id]
	var o := item(id)
	var dmg = o.get("damage", {})
	var amount := 0.0
	var ap := 0.0
	var dtype := "bullet"
	if typeof(dmg) == TYPE_DICTIONARY:
		amount = num(dmg.get("amount", 0))
		ap = num(dmg.get("armor_penetration", 0))
		dtype = str(dmg.get("damage_type", "bullet"))
	elif typeof(dmg) == TYPE_ARRAY:
		for d in dmg:
			if typeof(d) == TYPE_DICTIONARY:
				amount += num(d.get("amount", 0))
				ap = max(ap, num(d.get("armor_penetration", 0)))
	var shot = o.get("shot", {})
	var effs: Array = as_array(o.get("effects", []))
	var out := {"damage": amount, "ap": ap, "type": dtype, "range": num(o.get("range", 10)),
		"dispersion": num(o.get("dispersion", 0)), "recoil": num(o.get("recoil", 0)),
		"pellets": max(1, int(num(shot.get("count", 1)))) if typeof(shot) == TYPE_DICTIONARY else 1,
		"half_angle": num(shot.get("half_angle", 0)) if typeof(shot) == TYPE_DICTIONARY else 0.0,
		"effects": effs, "explosion": o.get("explosion", {}) if typeof(o.get("explosion", {})) == TYPE_DICTIONARY else {}}
	if out.range <= 0.0:
		out.range = 6.0   # dragon's breath and the like: a short jet
	_ammo_cache[id] = out
	return out


## Monster difficulty, CBN's formula with "diff" as the base value.
func monster_difficulty(id: String) -> float:
	var m: Dictionary = monsters.get(id, {})
	if m.is_empty():
		return 1.0
	var specials := _as_array(m.get("special_attacks", [])).size()
	var d := (float(m.get("melee_skill", 0)) + 1.0) * float(m.get("melee_dice", 0)) * (float(m.get("melee_cut", 0)) + float(m.get("melee_dice_sides", 0))) * 0.04
	d += (float(m.get("dodge", 0)) + 1.0) * (3.0 + float(m.get("armor_bash", 0)) + float(m.get("armor_cut", 0))) * 0.04
	d += float(m.get("diff", 0)) + specials
	d *= (float(m.get("hp", 1)) + float(m.get("speed", 100)) - float(m.get("attack_cost", 100)) + (float(m.get("morale", 0)) + float(m.get("aggression", 0))) * 0.1) * 0.01 + (float(m.get("vision_day", 40)) + 2.0 * float(m.get("vision_night", 1))) * 0.01
	return max(0.5, d)


## The balance numbers, with the game's difficulty settings applied (round
## 41: difficulty.gd; Normal is the data as it is).
func balance() -> Dictionary:
	if _bal_cache.is_empty():
		_bal_cache = Difficulty.applied(o6.get("o6_balance", {}).get("default", {}), Game.difficulty, false)
	return _bal_cache


func scenario() -> Dictionary:
	if _scen_cache.is_empty():
		_scen_cache = Difficulty.applied(o6.get("o6_scenario", {}).get("default", {}), Game.difficulty, true)
	return _scen_cache


var _bal_cache := {}
var _scen_cache := {}
const Difficulty = preload("res://scripts/core/difficulty.gd")


## After the difficulty (or the data) changed.
func difficulty_changed() -> void:
	_bal_cache = {}
	_scen_cache = {}


## Default regional settings (for t_region_* terrain).
func region() -> Dictionary:
	return regional.get("default", {})


## Resolves "t_region_groundcover"-style ids to a concrete id.
func resolve_region_id(id: String, rng: RandomNumberGenerator) -> String:
	if not (id.begins_with("t_region") or id.begins_with("f_region")):
		return id
	var tf: Dictionary = region().get("region_terrain_and_furniture", {})
	var table: Dictionary = tf.get("terrain" if id.begins_with("t_") else "furniture", {}).get(id, {})
	if table.is_empty():
		return id
	return weighted_pick(table, rng)


static func weighted_pick(table: Dictionary, rng: RandomNumberGenerator) -> String:
	if table.is_empty():
		return ""
	var total := 0.0
	for k in table:
		total += float(table[k])
	var r := rng.randf() * total
	for k in table:
		r -= float(table[k])
		if r <= 0.0:
			return k
	return table.keys()[0]
