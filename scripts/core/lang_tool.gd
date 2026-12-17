## Writes the language file res://lang/en/game.po from the game's code and
## from Outpost 6's own content (its mods' names and descriptions), then
## brings every other language in res://lang up to date with them. Run it
## from the debug menu (Update language files) or with
##   godot --path . -- --update-lang
## It needs the game's scripts as text (it reads them), so it works in the
## project, not in an exported game.
##
## English: what's in the code is the msgid; a msgstr you changed is kept as
## long as the msgid is still used (new strings get msgstr = msgid).
## Other languages: their translations are kept, new strings are added with
## an empty msgstr (shown in English until translated), and translations of
## strings the game no longer uses are kept at the end as obsolete (#~).
extends RefCounted

const SKIP_FILES := ["debug_menu.gd", "profiler_panel.gd", "prof.gd", "lang.gd", "lang_tool.gd"]
const AREAS := {"hud": "HUD", "vehicles_menu": "Vehicles", "storage_menu": "Storage", "exploration_menu": "Exploration",
	"crafting_menu": "Crafting", "building_menu": "Building", "orders_menu": "Orders", "tasks_menu": "Tasks",
	"settings_panel": "Settings", "settings": "Settings", "difficulty_panel": "Difficulty", "difficulty": "Difficulty",
	"new_game": "New game", "main_menu": "Main menu", "save_panel": "Saves", "save_game": "Saves", "mod_panel": "Mods", "downloads": "Mods",
	"guide": "Guide", "inspect": "Item info", "item_stats": "Item stats", "loot_panel": "Loot", "tool_colors": "Tools",
	"main": "Game", "game_state": "Game", "survivor": "Survivor", "npc_ai": "Stranger", "jobs": "Job", "world": "World",
	"vehicle": "Vehicle", "vehicle_systems": "Vehicle", "vehicles": "Vehicle", "vehicle_trips": "Trip", "vehicle_care": "Vehicle",
	"horde": "Horde", "events": "Event", "exploration": "Expedition", "locations": "Location", "needs": "Needs",
	"medicine": "Medicine", "traits": "Traits", "use_actions": "Item use", "tile_actions": "Tile action",
	"holsters": "Holster", "gunmods": "Gun mods", "armor": "Armor", "content": "Loading", "power": "Power", "grid": "Power"}
const KINDS := [["tooltip_text", "tooltip"], ["\"tip\":", "tooltip"], ["Game.note(", "message"], ["Game.msg(", "message"], ["message.emit(", "message"],
	["placeholder_text", "hint"], ["_open_popup(", "title"], ["UI.button(", "button"], ["_big(", "button"],
	["_ctx_add", "menu"], ["add_item(", "menu"], ["add_radio_check_item(", "menu"], ["acts.append(", "menu"],
	["add_separator(", "menu"], ["\"label\":", "option"], ["UI.label(", "label"], ["job_text", "status"],
	["label =", "status"], ["status", "status"], ["return ", "text"]]

const CONTENT_TABLES := [["items", "Item"], ["monsters", "Monster"], ["terrain", "Terrain"], ["furniture", "Furniture"],
	["effects", "Effect"], ["morale_types", "Mood"], ["professions", "Profession"], ["mutations", "Trait"],
	["item_categories", "Item category"], ["skills", "Skill"], ["qualities", "Tool quality"], ["constructions", "Construction"],
	["construction_groups", "Construction"], ["vehicle_parts", "Vehicle part"], ["vehicle_protos", "Vehicle"],
	["overmap_terrain", "Location"], ["map_extras", "Location"], ["traps", "Trap"], ["field_types", "Field"],
	["materials", "Material"], ["ammo_types", "Ammo type"], ["weather_types", "Weather"], ["body_parts", "Body part"],
	["vitamins", "Vitamin"], ["species", "Species"], ["npc_classes", "Stranger class"], ["recipe_categories", "Recipe category"],
	["bionics", "Bionic"], ["mutation_categories", "Mutation line"]]

static var _lit := RegEx.create_from_string("(?<![\\w$&^])\"((?:[^\"\\\\\\n]|\\\\.)*)\"")
static var _call := RegEx.create_from_string("(?<![\\w.])(?:tr|Lang\\.t|Lang\\.c)\\(\\s*\"((?:[^\"\\\\\\n]|\\\\.)*)\"")
## Lang.n("one", "many", count): a plural (msgid and msgid_plural)
static var _ncall := RegEx.create_from_string("(?<![\\w.])Lang\\.n\\(\\s*\"((?:[^\"\\\\\\n]|\\\\.)*)\"\\s*,\\s*\"((?:[^\"\\\\\\n]|\\\\.)*)\"")


## Writes the English files and updates the other languages. Returns a report.
static func update(dir: String = Lang.DIR) -> Dictionary:
	var rep := {"game": 0, "content": 0, "languages": {}}
	var game := game_strings()
	if game.is_empty():
		rep["error"] = "no scripts found to read (this only works in the project, not in an exported game)"
		return rep
	# (one file: the game's own text and its own content's, Outpost 6's
	# mods; imported content brings its own translations)
	var content := content_strings()
	rep.content = content.size()
	var seen := {}
	for e in game:
		seen[str(e.get("ctx", "")) + "\u0004" + str(e.id)] = true
	for e in content:
		var k := str(e.get("ctx", "")) + "\u0004" + str(e.id)
		if not seen.has(k):
			seen[k] = true
			game.append(e)
	DirAccess.make_dir_recursive_absolute(dir.path_join(Lang.DEFAULT))
	rep.game = _merge_english(dir.path_join(Lang.DEFAULT).path_join("game.po"), game)
	var d := DirAccess.open(dir)
	if d != null:
		for sub in d.get_directories():
			if sub == Lang.DEFAULT:
				continue
			var p: String = dir.path_join(sub).path_join("game.po")
			if FileAccess.file_exists(p):
				rep.languages[sub] = {"game.po": _merge_other(p, game)}
	return rep


# ------------------------------------------------------------------ the code

## Every string in the game's code that's shown to the player:
## [{id, comment}] in the order they're first found.
static func game_strings() -> Array:
	var files: Array = []
	_gd_files("res://scripts", files)
	files.sort()
	var seen := {}
	var out: Array = []
	for path in files:
		if path.get_file() in SKIP_FILES:
			continue
		var area: String = AREAS.get(path.get_file().get_basename(), path.get_file().get_basename().capitalize())
		var block := false
		for ln in FileAccess.get_file_as_string(path).split("\n"):
			var st: String = ln.strip_edges()
			if st.begins_with("# tr-begin"):
				block = true
				continue
			if st.begins_with("# tr-end"):
				block = false
				continue
			if st.begins_with("#"):
				continue
			var found: Array = []
			for m in _call.search_all(ln):
				found.append(m.get_string(1))
			for m in _ncall.search_all(ln):
				var one := _unescape(m.get_string(1))
				if not seen.has(one):
					seen[one] = true
					out.append({"ctx": "", "id": one, "id_pl": _unescape(m.get_string(2)), "comment": area + " " + _kind(ln)})
			if block or _marked(ln):
				var code := _code_part(ln)
				for m in _lit.search_all(code):
					# (keys too: a marked table's keys can be what's shown, like Armor.REGIONS)
					if _texty(m.get_string(1)):
						found.append(m.get_string(1))
			for raw in found:
				var s := _unescape(raw)
				if s.strip_edges() == "" or seen.has(s):
					continue
				seen[s] = true
				out.append({"ctx": "", "id": s, "id_pl": "", "comment": area + " " + _kind(ln)})
	return out


static func _gd_files(dir: String, out: Array) -> void:
	var d := DirAccess.open(dir)
	if d == null:
		return
	for f in d.get_files():
		if f.get_extension() == "gd":
			out.append(dir.path_join(f))
	for sub in d.get_directories():
		_gd_files(dir.path_join(sub), out)


static func _marked(ln: String) -> bool:
	var i := ln.rfind("# tr")
	if i < 0:
		return false
	var rest := ln.substr(i + 4)
	return rest == "" or rest.begins_with(" ") or rest.begins_with("\t")


## The line without its trailing comment (outside strings).
static func _code_part(ln: String) -> String:
	var q := false
	var i := 0
	while i < ln.length():
		var ch := ln[i]
		if ch == "\\" and q:
			i += 2
			continue
		if ch == "\"":
			q = not q
		elif ch == "#" and not q:
			return ln.substr(0, i)
		i += 1
	return ln


static func _kind(ln: String) -> String:
	for k in KINDS:
		if ln.contains(k[0]):
			return k[1]
	return "text"


static func _texty(s: String) -> bool:
	var t := RegEx.create_from_string("\\[/?[a-z_]+(=[^\\]]*)?\\]").sub(s, "", true)
	t = RegEx.create_from_string("%[-+ 0#]*\\d*(\\.\\d+)?[sdfxXc%]").sub(t, "", true)
	if RegEx.create_from_string("[A-Za-z]{2}").search(t) == null:
		return false
	if s.begins_with("res://") or s.begins_with("user://") or s.begins_with("#"):
		return false
	if s.contains("_") and not s.contains(" "):
		return false   # an id
	for pat in ["^[a-z0-9_./:\\-|*]+$", "^[A-Z0-9_]+$", "^[a-z_]+(\\.[a-z_*]+)+$"]:
		if RegEx.create_from_string(pat).search(s) != null:
			return false
	return true


static func _unescape(s: String) -> String:
	return s.replace("\\n", "\n").replace("\\t", "\t").replace("\\\"", "\"").replace("\\\\", "\\")


# ------------------------------------------------------------------ the data

## Names and descriptions from the loaded game data: [{ctx, id, id_pl, comment}].
static func content_strings() -> Array:
	var seen := {}
	var out: Array = []
	for tb in CONTENT_TABLES:
		var table = Content.get(tb[0])
		if typeof(table) != TYPE_DICTIONARY:
			continue
		var kind: String = tb[1]
		var plural: bool = tb[0] in ["items", "monsters", "vehicle_parts"]
		for id in table:
			var o = table[id]
			if typeof(o) != TYPE_DICTIONARY:
				continue
			if tb[0] == "professions":
				# (as Cataclysm does: a name and description for each gender,
				# told apart by context, so translations can use the right form)
				for k in ["name", "description"]:
					for g in ["male", "female"]:
						var v = o.get(k)
						if typeof(v) == TYPE_DICTIONARY and v.has(g):
							v = v[g]
						if typeof(v) == TYPE_STRING and v != "":
							_add(out, seen, "profession_" + g, v, "", kind + " " + k)
				continue
			_add_name(out, seen, o.get("name"), kind + " name", plural)
			for k in ["description", "desc", "text", "job_description"]:
				_add_text(out, seen, o.get(k), kind + (" description" if k != "text" else " text"))
			if tb[0] == "field_types":
				for lv in Content.as_array(o.get("intensity_levels", [])):
					if typeof(lv) == TYPE_DICTIONARY:
						_add_name(out, seen, lv.get("name"), "Field name", false)
	# recipe subcategories (shown as tabs in Crafting)
	var CM = load("res://scripts/ui/crafting_menu.gd")
	for c in Content.recipe_categories:
		for sc in Content.recipe_categories[c].get("recipe_subcategories", []):
			if not str(sc).ends_with("_NESTED"):
				_add(out, seen, "", CM.sub_label(str(c), str(sc)), "", "Recipe category")
	# Outpost 6's own data
	for t in Content.o6.get("o6_traits", {}).values():
		for k in t.get("effects", {}):
			_add_text(out, seen, t.effects[k], "Trait effect")
	# (and the ones the game's other mods add, loaded or not: the CBN patch's
	# for Cataclysm's traits)
	for m in DirAccess.get_directories_at("res://data/mods"):
		for f in _json_files("res://data/mods".path_join(m)):
			var data = JSON.parse_string(FileAccess.get_file_as_string(f))
			for o in (data if typeof(data) == TYPE_ARRAY else []):
				if typeof(o) == TYPE_DICTIONARY and o.get("type") == "o6_traits":
					var eff = o.get("effects", o.get("extend", {}).get("effects", {}))
					for k in eff:
						_add_text(out, seen, eff[k], "Trait effect")
				# (moods a mod not loaded now adds: the CBN patch's gambling ones)
				if typeof(o) == TYPE_DICTIONARY and o.get("type") == "morale_type" and m == "o6_bn_rules":
					_add_name(out, seen, o.get("text"), "Morale", false)
				# bionics and mutations: what they do here, what doesn't work (with why)
				if typeof(o) == TYPE_DICTIONARY and o.get("type") in ["o6_bionics", "o6_mutations"]:
					var src: Dictionary = o.get("extend", o)
					for key in ["effects", "not_working"]:
						var tbl = src.get(key, {})
						if typeof(tbl) == TYPE_DICTIONARY:
							for k in tbl:
								if typeof(tbl[k]) == TYPE_STRING and str(tbl[k]) != "":
									_add(out, seen, "", str(tbl[k]), "", ("Bionic" if o.type == "o6_bionics" else "Mutation") + " " + key.replace("_", " ") + ": " + str(k))
					var fx = src.get("faulty", {})
					if typeof(fx) == TYPE_DICTIONARY:
						for k in fx:
							if typeof(fx[k]) == TYPE_DICTIONARY and str(fx[k].get("note", "")) != "":
								_add(out, seen, "", str(fx[k].note), "", "Faulty bionic log line: " + str(k))
				# recreation furniture: what survivors are doing at it, and the
				# log lines when they're done (won at cards...)
				if typeof(o) == TYPE_DICTIONARY and o.get("type") == "o6_recreation":
					var gs = o.get("games", o.get("extend", {}).get("games", {}))
					for k in gs:
						if typeof(gs[k]) == TYPE_DICTIONARY and str(gs[k].get("label", "")) != "":
							_add(out, seen, "", str(gs[k].label), "", "Recreation status: " + str(k))
					var fs = o.get("furniture", o.get("extend", {}).get("furniture", {}))
					for k in fs:
						var e = fs[k]
						if typeof(e) != TYPE_DICTIONARY:
							continue
						for key in ["label", "note"]:
							if str(e.get(key, "")) != "":
								_add(out, seen, "", str(e[key]), "", "Recreation " + ("status" if key == "label" else "log line") + ": " + str(k))
						for oc in Content.as_array(e.get("outcomes", [])):
							if typeof(oc) == TYPE_DICTIONARY and str(oc.get("note", "")) != "":
								_add(out, seen, "", str(oc.note), "", "Recreation log line: " + str(k))
	return out


static func _json_files(dir: String) -> Array:
	var out: Array = []
	for f in DirAccess.get_files_at(dir):
		if f.ends_with(".json"):
			out.append(dir.path_join(f))
	for d in DirAccess.get_directories_at(dir):
		out.append_array(_json_files(dir.path_join(d)))
	return out


static func _add_name(out: Array, seen: Dictionary, v, comment: String, plural: bool) -> void:
	if v == null:
		return
	match typeof(v):
		TYPE_STRING:
			_add(out, seen, "", v, (v + "s") if plural else "", comment)
		TYPE_DICTIONARY:
			var ctx := str(v.get("ctxt", ""))
			if v.has("str_sp"):
				_add(out, seen, ctx, str(v.str_sp), "", comment)
			elif v.has("str"):
				_add(out, seen, ctx, str(v.str), str(v.get("str_pl", str(v.str) + "s")) if plural else "", comment)
			for g in ["male", "female"]:
				if v.has(g):
					_add_name(out, seen, v[g], comment, false)
		TYPE_ARRAY:
			for x in v:
				_add_name(out, seen, x, comment, false)


static func _add_text(out: Array, seen: Dictionary, v, comment: String) -> void:
	_add_name(out, seen, v, comment, false)


static func _add(out: Array, seen: Dictionary, ctx: String, id: String, id_pl: String, comment: String) -> void:
	if id.strip_edges() == "":
		return
	var key := ctx + "\u0004" + id
	if seen.has(key):
		var e: Dictionary = out[seen[key]]
		if e.id_pl == "" and id_pl != "":
			e.id_pl = id_pl
		return
	seen[key] = out.size()
	out.append({"ctx": ctx, "id": id, "id_pl": id_pl, "comment": comment})


# ------------------------------------------------------------------ files

static func _header(lc: String, name: String, old: Dictionary = {}) -> Dictionary:
	var h := {"Project-Id-Version": "Outpost 6", "Language": lc, "X-Language-Name": name,
		"MIME-Version": "1.0", "Content-Type": "text/plain; charset=UTF-8", "Content-Transfer-Encoding": "8bit",
		"Plural-Forms": Lang.EN_PLURAL}
	for k in old:
		h[k] = old[k]
	return h


static func _blank(n: int) -> Array:
	var a: Array = []
	a.resize(n)
	a.fill("")
	return a


static func _key(e: Dictionary) -> String:
	return str(e.get("ctx", "")) + "\u0004" + str(e.id)


## English: msgstr = msgid, except where it was changed in the file.
static func _merge_english(path: String, strings: Array) -> int:
	var old := {}
	var hdr := {}
	if FileAccess.file_exists(path):
		var po := Lang.parse_po(FileAccess.get_file_as_string(path))
		hdr = po.header
		for e in po.entries:
			old[_key(e)] = e
	var entries: Array = []
	for s in strings:
		var e: Dictionary = s.duplicate()
		var o: Dictionary = old.get(_key(s), {})
		var strs: Array = o.get("strs", [])
		if s.id_pl != "":
			# (a plural left as the source had it follows the source when that changes)
			var kept_pl: bool = strs.size() > 1 and str(strs[1]) != "" and str(strs[1]) != str(o.get("id_pl", ""))
			e.strs = [str(strs[0]) if strs.size() > 0 and str(strs[0]) != "" else s.id,
				str(strs[1]) if kept_pl else s.id_pl]
		else:
			e.strs = [str(strs[0]) if strs.size() > 0 and str(strs[0]) != "" else s.id]
		entries.append(e)
	Lang.write_po(path, _header("en", "English", hdr), entries)
	return entries.size()


## Another language: keeps its translations, adds new strings untranslated,
## and keeps translations of strings that are gone as obsolete entries.
static func _merge_other(path: String, strings: Array) -> Dictionary:
	var po := Lang.parse_po(FileAccess.get_file_as_string(path))
	var old := {}
	for e in po.entries:
		old[_key(e)] = e
	# (how many forms a plural takes in this language: its Plural-Forms header)
	var nplurals := 2
	var pm := RegEx.create_from_string("nplurals\\s*=\\s*(\\d+)").search(str(po.header.get("Plural-Forms", "")))
	if pm != null:
		nplurals = maxi(1, int(pm.get_string(1)))
	var entries: Array = []
	var used := {}
	var added := 0
	for s in strings:
		var e: Dictionary = s.duplicate()
		var k := _key(s)
		if old.has(k):
			e.strs = old[k].strs
			used[k] = true
			if s.id_pl != "" and e.strs.size() < nplurals:
				e.strs = e.strs + _blank(nplurals - e.strs.size())   # (now a plural: room for its forms)
		else:
			e.strs = _blank(nplurals) if s.id_pl != "" else [""]
			added += 1
		entries.append(e)
	Lang.write_po(path, _header(str(po.header.get("Language", path.get_base_dir().get_file())),
		str(po.header.get("X-Language-Name", path.get_base_dir().get_file())), po.header), entries)
	# translations no longer used: appended as obsolete (#~) so nothing is lost
	var gone: Array = []
	for k in old:
		if not used.has(k) and not old[k].strs.is_empty() and str(old[k].strs[0]) != "":
			gone.append(old[k])
	if not gone.is_empty():
		var f := FileAccess.open(path, FileAccess.READ_WRITE)
		f.seek_end()
		for e in gone:
			var s := "\n"
			if str(e.ctx) != "":
				s += "#~ msgctxt " + Lang.quote(str(e.ctx)).replace("\n", "\n#~ ") + "\n"
			s += "#~ msgid " + Lang.quote(str(e.id)).replace("\n", "\n#~ ") + "\n"
			s += "#~ msgstr " + Lang.quote(str(e.strs[0])).replace("\n", "\n#~ ") + "\n"
			f.store_string(s)
		f.close()
	return {"strings": entries.size(), "new": added, "obsolete": gone.size()}
