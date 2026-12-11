## Optional content that isn't part of Outpost 6, downloaded from GitHub at
## the version the game is made for (or copied from the player's own copy):
##  - "cbn": Cataclysm: Bright Nights' content, as the mod user://mods/bn
##    (modinfo.json, cataclysm/LICENSE.txt, cataclysm/data/json and
##    cataclysm/data/names), and its tilesets and soundpacks, each in
##    user://tilesets or user://soundpacks with a note saying where it came
##    from (IMPORT_NOTE: removing Bright Nights removes those too). Used from
##    the next start.
##  - "cc_sounds": the CC-Sounds soundpack, as user://soundpacks/CC-Sounds.
extends Node

## The Bright Nights release Outpost 6 is made for and tested with (a stable
## release, so an update to Bright Nights can't break the game; a player who
## wants newer content can install their own copy).
const PINNED_TAG := "v0.13.0"
const PINNED := "e7b497637d452928ef1a9a77f175c5fd9c3fa75e"   # (the release's commit)
const REPO := "https://github.com/cataclysmbn/Cataclysm-BN"
const RELEASE_URL := "https://github.com/cataclysmbn/Cataclysm-BN/releases/tag/v0.13.0"
const ZIP_URL := "https://codeload.github.com/cataclysmbn/Cataclysm-BN/zip/refs/tags/%s"
## Imported tilesets and soundpacks carry this file (what removing takes away).
const IMPORT_NOTE := "IMPORTED_FROM_BRIGHT_NIGHTS.txt"
## Tilesets the game can't draw (isometric ones).
const SKIP_TILESETS := ["HitButton_iso"]
const TARGET := "user://mods/bn"
const DOWNLOAD := "user://o6_download.zip"
const MIN_FILES := 100   # (Bright Nights has about two thousand JSON files)

## CC-Sounds, from the CDDA-Soundpacks repository (its sound/CC-Sounds folder).
const SOUNDS_PINNED := "02b65460a808624b500013d4b9aa71dccd968817"
const SOUNDS_REPO := "https://github.com/Fris0uman/CDDA-Soundpacks"
const SOUNDS_ZIP_URL := "https://codeload.github.com/Fris0uman/CDDA-Soundpacks/zip/%s"
const SOUNDS_TARGET := "user://soundpacks/CC-Sounds"
## Three of its sounds are left out (their licences were unclear or didn't
## match the rest of the pack); what used them plays a similar sound instead.
const SOUNDS_LEFT_OUT := {"close_door/door_metal/close_door_metal.ogg": "open_door/door_metal/open_door_metal.ogg",
	"close_door/window/close_curtain.ogg": "close_door/window/close_window.ogg",
	"open_door/window/open_curtain.ogg": "open_door/window/open_window.ogg"}

signal progress(text: String, share: float)   # share: 0..1, or -1 when unknown
signal finished(err: String)                  # "" when it worked

var http: HTTPRequest = null
var _thread: Thread = null
var busy := false
var url := ""
var what := "cbn"      # what's being got: "cbn" or "cc_sounds"
var target := ""       # where it goes ("": the usual place)
## After Bright Nights' content: CC-Sounds, the fuller soundpack made for
## Cataclysm, imported with it (unless the copy brought it). "" for GitHub;
## a test sets its own address; "-" for none.
var sounds_from := ""
var _then_sounds := false
var warning := ""      # how the import went besides (CC-Sounds couldn't be had)


## What's installed: {"where": "user"/"game"/"", "commit": "...", "path": ...}
static func status() -> Dictionary:
	for root in Content.data_dirs("mods"):
		var f: String = root.path_join("bn")
		if FileAccess.file_exists(f.path_join("modinfo.json")):
			var c := ""
			var cf: String = f.path_join("cataclysm/CBN_COMMIT.txt")
			if FileAccess.file_exists(cf):
				c = FileAccess.get_file_as_string(cf).strip_edges()
			return {"where": "user" if root.begins_with("user://") else "game", "commit": c, "path": f}
	return {"where": "", "commit": "", "path": ""}


# ------------------------------------------------------------------ download

static func sounds_status() -> Dictionary:
	for root in Content.data_dirs("soundpacks"):
		var f: String = root.path_join("CC-Sounds")
		if FileAccess.file_exists(f.path_join("soundpack.txt")):
			var c := ""
			if FileAccess.file_exists(f.path_join("UPSTREAM_COMMIT.txt")):
				c = FileAccess.get_file_as_string(f.path_join("UPSTREAM_COMMIT.txt")).strip_edges()
			return {"where": "user" if root.begins_with("user://") else "game", "commit": c, "path": f}
	return {"where": "", "commit": "", "path": ""}


func _target() -> String:
	if what == "cc_sounds" and _then_sounds:
		return _sounds_target()
	return target if target != "" else (SOUNDS_TARGET if what == "cc_sounds" else TARGET)


## Where CC-Sounds goes when it comes with an import: beside the imported
## soundpacks (the player's soundpacks folder).
func _sounds_target() -> String:
	return SOUNDS_TARGET if target == "" else _import_root(target, "soundpacks").path_join("CC-Sounds")


## Downloads the pinned version of `what_` from GitHub (or `from`, for
## testing) and installs it; `finished` says how it went.
func download(from: String = "", what_: String = "cbn") -> void:
	if busy:
		return
	busy = true
	what = what_
	if what == "cbn":
		warning = ""
		_then_sounds = from == "" or (sounds_from != "" and sounds_from != "-")
	url = from if from != "" else ((SOUNDS_ZIP_URL % SOUNDS_PINNED) if what == "cc_sounds" else (ZIP_URL % PINNED_TAG))
	if http != null:
		http.queue_free()
	http = HTTPRequest.new()
	http.use_threads = true
	http.download_file = DOWNLOAD
	http.body_size_limit = -1
	http.timeout = 0.0
	add_child(http)
	http.request_completed.connect(_downloaded)
	var err := http.request(url)
	if err != OK:
		_done(Lang.t("Could not start the download (error %d).") % err)
		return
	progress.emit(Lang.t("Connecting to GitHub…") if from == "" else Lang.t("Connecting…"), -1.0)
	set_process(true)


func cancel() -> void:
	if http != null and busy and _thread == null:
		http.cancel_request()
		_done(Lang.t("Download cancelled."))


func _process(_dt: float) -> void:
	if http == null or not busy or _thread != null:
		set_process(false)
		return
	var got := http.get_downloaded_bytes()
	var total := http.get_body_size()
	if got > 0:
		progress.emit(Lang.t("Downloading: %s") % (("%d / %d MB" % [got / 1048576, total / 1048576]) if total > 0 else ("%d MB" % [got / 1048576])),
			float(got) / total if total > 0 else -1.0)


func _downloaded(result: int, code: int, _headers: PackedStringArray, _body: PackedByteArray) -> void:
	set_process(false)
	if result != HTTPRequest.RESULT_SUCCESS or code < 200 or code >= 300:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(DOWNLOAD))
		_done(Lang.t("The download failed (%s). Check your connection, or get the content from GitHub yourself.") % (
			("HTTP %d" % code) if result == HTTPRequest.RESULT_SUCCESS else ("error %d" % result)))
		return
	progress.emit(Lang.t("Unpacking…"), -1.0)
	_thread = Thread.new()
	var to := _target()
	var w := what
	var u := url
	_thread.start(func():
		var e := install_sounds_zip(DOWNLOAD, SOUNDS_PINNED if u == SOUNDS_ZIP_URL % SOUNDS_PINNED else "", to) if w == "cc_sounds" \
			else install_zip(DOWNLOAD, PINNED_TAG if u == ZIP_URL % PINNED_TAG else "", Lang.t("Downloaded from GitHub."), to)
		DirAccess.remove_absolute(ProjectSettings.globalize_path(DOWNLOAD))
		call_deferred("_unpacked", e))


func _unpacked(err: String) -> void:
	if _thread != null:
		_thread.wait_to_finish()
		_thread = null
	_done(err)


func _done(err: String) -> void:
	busy = false
	if what == "cc_sounds" and _then_sounds:
		# (the second half of an import: CC-Sounds goes with Bright Nights)
		_then_sounds = false
		what = "cbn"
		if err == "":
			_mark_imported(_sounds_target())
		else:
			warning = Lang.t("CC-Sounds could not be downloaded (%s). You can import again later to get it.") % err
		finished.emit("")
		return
	if err == "" and what == "cbn" and _then_sounds and not FileAccess.file_exists(_sounds_target().path_join("soundpack.txt")):
		progress.emit(Lang.t("Getting CC-Sounds…"), -1.0)
		download(sounds_from if sounds_from != "-" else "", "cc_sounds")
		return
	_then_sounds = false
	finished.emit(err)


## Marks a folder as imported with Bright Nights (removed with it).
static func _mark_imported(dir: String) -> void:
	var fn := FileAccess.open(dir.path_join(IMPORT_NOTE), FileAccess.WRITE)
	if fn != null:
		fn.store_string("This soundpack (CC-Sounds, %s) was imported by Outpost 6 together with Cataclysm: Bright Nights' content, and is removed with it.\nIt is not part of Outpost 6. Licence: CC BY-SA 4.0 (LICENSE.txt); each sound's author and licence are in its credits files.\n" % SOUNDS_REPO)
		fn.close()


## The player's own copy: a Bright Nights folder (the game's, or its data
## folder) or a zip of one. Done in a thread; `finished` says how it went.
func install_copy(path: String) -> void:
	if busy:
		return
	busy = true
	what = "cbn"
	warning = ""
	_then_sounds = sounds_from != "-" and target == ""
	var to := _target()
	_thread = Thread.new()
	_thread.start(func():
		var e := install_zip(path, "", Lang.t("Copied from your copy of Bright Nights."), to) if path.get_extension().to_lower() == "zip" \
			else install_folder(path, Lang.t("Copied from your copy of Bright Nights."), to)
		call_deferred("_unpacked", e))
	progress.emit(Lang.t("Copying…"), -1.0)


# ------------------------------------------------------------------ installing

## From a zip (GitHub's archive of the repository, or a release): its
## data/json, data/names and LICENSE.txt. Returns "" or what went wrong.
static func install_zip(zip_path: String, commit: String, how: String, to: String = TARGET) -> String:
	var z := ZIPReader.new()
	if z.open(zip_path) != OK:
		return Lang.t("That is not a zip file that can be opened.")
	var files: Array = Array(z.get_files())
	var root := ""
	for f in files:
		var k: int = f.find("data/json/")
		if k >= 0 and f.ends_with(".json"):
			root = f.substr(0, k)
			break
	if files.filter(func(f): return f.begins_with(root + "data/json/") and f.ends_with(".json")).size() < MIN_FILES:
		z.close()
		return Lang.t("This does not look like Bright Nights' content: there is no data/json folder in it.")
	var stage := to + ".new"
	_remove_dir(stage)
	var n := 0
	for f in files:
		if not f.begins_with(root) or f.ends_with("/"):
			continue
		var rel: String = f.substr(root.length())
		var out := ""
		if rel.begins_with("data/json/") or rel.begins_with("data/names/") or rel == "LICENSE.txt":
			out = stage.path_join("cataclysm").path_join(rel)
		elif rel.begins_with("gfx/") and rel.count("/") >= 2 and not rel.get_slice("/", 1) in SKIP_TILESETS:
			out = stage.path_join("import/tilesets").path_join(rel.substr(4))
		elif rel.begins_with("data/sound/") and rel.count("/") >= 3:
			out = stage.path_join("import/soundpacks").path_join(rel.substr(11))
		elif _lang_out(rel) != "":
			out = stage.path_join(_lang_out(rel))
		else:
			continue
		DirAccess.make_dir_recursive_absolute(out.get_base_dir())
		var fa := FileAccess.open(out, FileAccess.WRITE)
		if fa == null:
			z.close()
			return Lang.t("Could not write to your mods folder.")
		fa.store_buffer(z.read_file(f))
		fa.close()
		n += 1
	z.close()
	return _finish(stage, to, commit, how, n)


## From a folder: Bright Nights' own (with data/json in it), or its data folder.
static func install_folder(path: String, how: String, to: String = TARGET) -> String:
	var base := path
	if DirAccess.dir_exists_absolute(path.path_join("data/json")):
		base = path
	elif DirAccess.dir_exists_absolute(path.path_join("json")) and path.get_file() == "data":
		base = path.get_base_dir()
	else:
		return Lang.t("This does not look like Bright Nights: there is no data/json folder in it.")
	var stage := to + ".new"
	_remove_dir(stage)
	var n := _copy_dir(base.path_join("data/json"), stage.path_join("cataclysm/data/json"))
	_copy_dir(base.path_join("data/names"), stage.path_join("cataclysm/data/names"))
	# its tilesets and soundpacks
	for pair in [["gfx", "import/tilesets"], ["data/sound", "import/soundpacks"]]:
		var d := DirAccess.open(base.path_join(pair[0]))
		if d != null:
			for sub in d.get_directories():
				if not sub in SKIP_TILESETS:
					_copy_dir(base.path_join(pair[0]).path_join(sub), stage.path_join(pair[1]).path_join(sub))
	if FileAccess.file_exists(base.path_join("LICENSE.txt")):
		DirAccess.copy_absolute(base.path_join("LICENSE.txt"), stage.path_join("cataclysm/LICENSE.txt"))
	# its translations, all of them
	var rels: Array = []
	# (only when there: a missing folder prints an engine error)
	if DirAccess.dir_exists_absolute(base.path_join("lang/po")):
		rels = Array(DirAccess.get_files_at(base.path_join("lang/po"))).map(func(f): return "lang/po/" + f)
	for code in (DirAccess.get_directories_at(base.path_join("lang/mo")) if DirAccess.dir_exists_absolute(base.path_join("lang/mo")) else PackedStringArray()):
		rels.append_array(Array(DirAccess.get_files_at(base.path_join("lang/mo/%s/LC_MESSAGES" % code))).map(func(f): return "lang/mo/%s/LC_MESSAGES/%s" % [code, f]))
	for rel in rels:
		if FileAccess.file_exists(base.path_join(rel)) and _lang_out(rel) != "":
			DirAccess.make_dir_recursive_absolute(stage.path_join(_lang_out(rel)).get_base_dir())
			DirAccess.copy_absolute(base.path_join(rel), stage.path_join(_lang_out(rel)))
	if n < MIN_FILES:
		_remove_dir(stage)
		return Lang.t("This does not look like Bright Nights' content: its data/json folder is nearly empty.")
	var commit := ""
	if FileAccess.file_exists(base.path_join("CBN_COMMIT.txt")):
		commit = FileAccess.get_file_as_string(base.path_join("CBN_COMMIT.txt")).strip_edges()
	return _finish(stage, to, commit, how, n)


## The languages Outpost 6 itself is translated into (its lang/ folders):
## Bright Nights' translations for these go under the game's own code for the
## language (pl_PL: pl), so they're picked up with it.
static func game_languages() -> Array:
	return Array(DirAccess.get_directories_at("res://lang")).filter(func(c): return c != "en")


## Where a Bright Nights translation file goes in the mod (lang/<code>/,
## which the game reads like any mod's translations), or "" for none.
## Release builds have lang/mo/<code>/LC_MESSAGES/*.mo; sources lang/po/<code>.po.
static func _lang_out(rel: String) -> String:
	var code := ""
	if rel.begins_with("lang/po/") and rel.get_extension() == "po":
		code = rel.get_file().get_basename()
	elif rel.begins_with("lang/mo/") and rel.get_extension() == "mo" and rel.count("/") == 4:
		code = rel.get_slice("/", 2)
	if code == "":
		return ""
	# (all of them are imported; one the game has a translation for goes
	# under the game's code, pl_PL: pl)
	var langs := game_languages()
	if not code in langs and code.get_slice("_", 0) in langs:
		code = code.get_slice("_", 0)
	return "lang/%s/cataclysm.%s" % [code, rel.get_extension()]


static func _finish(stage: String, to: String, commit: String, how: String, n: int) -> String:
	var info := [{"type": "MOD_INFO", "id": "bn", "name": "Cataclysm: Bright Nights", "authors": ["Cataclysm: Bright Nights contributors"],
		"description": Lang.t("Cataclysm: Bright Nights' content: items, monsters, terrain, recipes, vehicles, maps. Not part of Outpost 6: a separate open-source game's, under CC BY-SA 3.0 (cataclysm/LICENSE.txt).") + " " + how,
		"category": "content", "core": true, "path": "cataclysm/data/json", "o6_names": "cataclysm/data/names/en.json", "dependencies": []}]
	var fa := FileAccess.open(stage.path_join("modinfo.json"), FileAccess.WRITE)
	if fa == null:
		return Lang.t("Could not write to your mods folder.")
	fa.store_string(JSON.stringify(info, "  "))
	fa.close()
	if commit != "":
		var fc := FileAccess.open(stage.path_join("cataclysm/CBN_COMMIT.txt"), FileAccess.WRITE)
		fc.store_string(commit + "\n")
		fc.close()
	# its tilesets and soundpacks, each to the player's folder for them (one
	# of the player's own with the same name is left alone; ones an earlier
	# import brought go first, so a version without one doesn't leave it)
	var before := imported(to)
	for kind in before:
		for sub in before[kind]:
			_remove_dir(_import_root(to, kind).path_join(sub))
	var done_imports := []
	for kind in ["tilesets", "soundpacks"]:
		var src := stage.path_join("import").path_join(kind)
		var d := DirAccess.open(src)
		if d == null:
			continue
		var dest_root := _import_root(to, kind)
		DirAccess.make_dir_recursive_absolute(dest_root)
		for sub in d.get_directories():
			var dest := dest_root.path_join(sub)
			var cfg := "tile_config.json" if kind == "tilesets" else "soundpack.txt"
			if not FileAccess.file_exists(src.path_join(sub).path_join(cfg)):
				continue   # (not a tileset or soundpack: a shared image, say)
			if kind == "tilesets" and _is_iso(src.path_join(sub)):
				continue
			if DirAccess.dir_exists_absolute(dest) and not FileAccess.file_exists(dest.path_join(IMPORT_NOTE)):
				continue
			_remove_dir(dest)
			if DirAccess.rename_absolute(src.path_join(sub), dest) != OK:
				continue
			if FileAccess.file_exists(stage.path_join("cataclysm/LICENSE.txt")) and not FileAccess.file_exists(dest.path_join("LICENSE.txt")):
				DirAccess.copy_absolute(stage.path_join("cataclysm/LICENSE.txt"), dest.path_join("LICENSE.txt"))
			var fn := FileAccess.open(dest.path_join(IMPORT_NOTE), FileAccess.WRITE)
			if fn != null:
				fn.store_string("This %s comes from Cataclysm: Bright Nights%s (%s),\nimported by Outpost 6 together with Bright Nights' content, and removed with it.\nIt is not part of Outpost 6. Licence: CC BY-SA 3.0, like the rest of Bright Nights (LICENSE.txt),\nunless a file in this folder says otherwise.\n" % [
					"tileset" if kind == "tilesets" else "soundpack", (" " + commit) if commit != "" else "", REPO])
				fn.close()
			done_imports.append(kind + "/" + sub)
	_remove_dir(stage.path_join("import"))
	_remove_dir(to)
	if DirAccess.rename_absolute(stage, to) != OK:
		return Lang.t("Could not write to your mods folder.")
	print("[cbn] installed %d files in %s, and %s" % [n, to, ", ".join(done_imports) if not done_imports.is_empty() else "no tilesets or soundpacks"])
	return ""


## Where imported tilesets/soundpacks go: the player's folders (or, for a
## test installing somewhere else, folders next to that).
static func _import_root(to: String, kind: String) -> String:
	if to == TARGET:
		return "user://" + kind
	return to.get_base_dir().path_join(to.get_file() + "_" + kind)


static func _is_iso(dir: String) -> bool:
	var cfg = JSON.parse_string(FileAccess.get_file_as_string(dir.path_join("tile_config.json")))
	if typeof(cfg) != TYPE_DICTIONARY:
		return true
	for ti in cfg.get("tile_info", []):
		if typeof(ti) == TYPE_DICTIONARY and bool(ti.get("iso", false)):
			return true
	return false


## The tilesets and soundpacks imported with Bright Nights: {"tilesets":
## [folder names], "soundpacks": [...]}.
static func imported(to: String = TARGET) -> Dictionary:
	var out := {"tilesets": [], "soundpacks": []}
	for kind in out:
		var root := _import_root(to, kind)
		var d := DirAccess.open(root)
		if d == null:
			continue
		for sub in d.get_directories():
			if FileAccess.file_exists(root.path_join(sub).path_join(IMPORT_NOTE)):
				out[kind].append(sub)
	return out


## CC-Sounds from a zip of the CDDA-Soundpacks repository: its
## sound/CC-Sounds folder, less the three sounds left out (what used them
## plays a similar one). Returns "" or what went wrong.
static func install_sounds_zip(zip_path: String, commit: String, to: String = SOUNDS_TARGET) -> String:
	var z := ZIPReader.new()
	if z.open(zip_path) != OK:
		return Lang.t("That is not a zip file that can be opened.")
	var files: Array = Array(z.get_files())
	var root := ""
	for f in files:
		var k: int = f.find("CC-Sounds/soundpack.txt")
		if k >= 0:
			root = f.substr(0, k) + "CC-Sounds/"
			break
	if root == "":
		z.close()
		return Lang.t("This does not look like the CC-Sounds soundpack.")
	var stage := to + ".new"
	_remove_dir(stage)
	var n := 0
	for f in files:
		if not f.begins_with(root) or f.ends_with("/"):
			continue
		var rel: String = f.substr(root.length())
		if SOUNDS_LEFT_OUT.has(rel):
			continue
		var out := stage.path_join(rel)
		DirAccess.make_dir_recursive_absolute(out.get_base_dir())
		var data: PackedByteArray = z.read_file(f)
		if rel.ends_with(".json"):
			var txt := data.get_string_from_utf8()
			for k in SOUNDS_LEFT_OUT:
				txt = txt.replace("\"" + k + "\"", "\"" + SOUNDS_LEFT_OUT[k] + "\"")
			data = txt.to_utf8_buffer()
		var fa := FileAccess.open(out, FileAccess.WRITE)
		if fa == null:
			z.close()
			return Lang.t("Could not write to your soundpacks folder.")
		fa.store_buffer(data)
		fa.close()
		n += 1
	# the repository's licence and readme go with it, and a note of what's changed
	var top := root.substr(0, root.find("sound/")) if root.find("sound/") >= 0 else root.get_base_dir().get_base_dir() + "/"
	for pair in [["LICENSE.txt", "LICENSE.txt"], ["README.md", "README_upstream.md"]]:
		if files.has(top + pair[0]) and not FileAccess.file_exists(stage.path_join(pair[1])):
			var fl := FileAccess.open(stage.path_join(pair[1]), FileAccess.WRITE)
			if fl != null:
				fl.store_buffer(z.read_file(top + pair[0]))
				fl.close()
	z.close()
	var note := "Changes made by Outpost 6 when downloading\n==========================================\n\n" \
		+ "This copy of CC-Sounds differs from the upstream pack in three sounds, left\n" \
		+ "out because their licences were unclear or did not match the rest of the pack.\n" \
		+ "The sound definitions that used them play a similar sound instead:\n\n"
	for k in SOUNDS_LEFT_OUT:
		note += "- %s -> %s\n" % [k, SOUNDS_LEFT_OUT[k]]
	note += "\nEverything else is unmodified. CC-Sounds is licensed CC BY-SA 4.0 (LICENSE.txt);\nthe author of each sound is listed in the credits file in its folder.\n"
	var fn := FileAccess.open(stage.path_join("CHANGES_OUTPOST6.txt"), FileAccess.WRITE)
	if fn != null:
		fn.store_string(note)
		fn.close()
	if commit != "":
		var fc := FileAccess.open(stage.path_join("UPSTREAM_COMMIT.txt"), FileAccess.WRITE)
		fc.store_string(commit + "\n")
		fc.close()
	_remove_dir(to)
	if DirAccess.rename_absolute(stage, to) != OK:
		return Lang.t("Could not write to your soundpacks folder.")
	print("[sounds] installed %d files in %s" % [n, to])
	return ""


## Removes the content from the player's mods folder (Bright Nights': and the
## tilesets and soundpacks imported with it).
static func remove(to: String = TARGET) -> void:
	if to != SOUNDS_TARGET:
		var im := imported(to)
		for kind in im:
			for sub in im[kind]:
				_remove_dir(_import_root(to, kind).path_join(sub))
			# (a test's own folders for them go too, once empty)
			var root := _import_root(to, kind)
			if to != TARGET and DirAccess.dir_exists_absolute(root) and DirAccess.get_files_at(root).is_empty() and DirAccess.get_directories_at(root).is_empty():
				DirAccess.remove_absolute(root)
	_remove_dir(to)


static func _copy_dir(from: String, to: String) -> int:
	var d := DirAccess.open(from)
	if d == null:
		return 0
	DirAccess.make_dir_recursive_absolute(to)
	var n := 0
	for f in d.get_files():
		if DirAccess.copy_absolute(from.path_join(f), to.path_join(f)) == OK and f.ends_with(".json"):
			n += 1
	for sub in d.get_directories():
		n += _copy_dir(from.path_join(sub), to.path_join(sub))
	return n


static func _remove_dir(path: String) -> void:
	var d := DirAccess.open(path)
	if d == null:
		return
	for f in d.get_files():
		d.remove(f)
	for sub in d.get_directories():
		_remove_dir(path.path_join(sub))
	DirAccess.remove_absolute(path)
