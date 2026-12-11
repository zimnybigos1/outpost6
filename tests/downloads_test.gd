## Getting what isn't part of the game, on request: Cataclysm: Bright Nights'
## content (from a zip like GitHub's archive of the repository, from a copy
## of the game's folder, or downloaded; a download that fails says so),
## installed as the "bn" mod in the player's mods folder, and the CC-Sounds
## soundpack, into their soundpacks folder. The mod manager offers both.
extends "res://tests/lib/test_case.gd"
const Downloads = preload("res://scripts/core/downloads.gd")
const ModPanel = preload("res://scripts/ui/mod_panel.gd")
const T := "user://test_cbn"


func _all(n: Node) -> Array:
	var out: Array = [n]
	for c in n.get_children():
		out.append_array(_all(c))
	return out


func _count(dir: String) -> int:
	var d := DirAccess.open(dir)
	if d == null:
		return 0
	var n := 0
	for f in d.get_files():
		n += int(f.ends_with(".json"))
	for s in d.get_directories():
		n += _count(dir.path_join(s))
	return n


func _pack(zp: ZIPPacker, dir: String, as_: String) -> int:
	var d := DirAccess.open(dir)
	var n := 0
	for f in d.get_files():
		zp.start_file(as_.path_join(f))
		zp.write_file(FileAccess.get_file_as_bytes(dir.path_join(f)))
		zp.close_file()
		n += 1
	for s in d.get_directories():
		n += _pack(zp, dir.path_join(s), as_.path_join(s))
	return n


func run(_main) -> void:
	Downloads._remove_dir(T)
	DirAccess.make_dir_recursive_absolute(T)
	var st: Dictionary = Downloads.status()
	check("the version it's made for is pinned: a stable release, 0.13.0", Downloads.PINNED_TAG == "v0.13.0" and Downloads.PINNED.length() == 40
		and Downloads.ZIP_URL % Downloads.PINNED_TAG == "https://codeload.github.com/cataclysmbn/Cataclysm-BN/zip/refs/tags/v0.13.0")
	check("none of it comes with the game", st.where != "game" and not DirAccess.dir_exists_absolute("res://data/mods/bn"), st)
	# (a copy of Bright Nights to test with: the one in this machine's mods folder)
	var src := "user://mods/bn/cataclysm"
	if not DirAccess.dir_exists_absolute(src.path_join("data/json")):
		print("no copy of Bright Nights in user://mods/bn to test installing with: skipped")
		finish()
		return
	var want: int = _count(src.path_join("data/json"))
	# a zip laid out like GitHub's archive: everything under one folder, the code and graphics too
	var zpath := T.path_join("archive.zip")
	var zp := ZIPPacker.new()
	zp.open(zpath)
	var top := "Cataclysm-BN-0.13.0/"
	_pack(zp, src.path_join("data/json"), top + "data/json")
	_pack(zp, src.path_join("data/names"), top + "data/names")
	for junk in ["src/game.cpp", "gfx/tiles.png", "README.md"]:
		zp.start_file(top + junk)
		zp.write_file("x".to_utf8_buffer())
		zp.close_file()
	# its tilesets (one isometric, which the game can't draw), a soundpack
	for f in [["gfx/TestTiles/tile_config.json", "{\"tile_info\":[{\"width\":16,\"height\":16}],\"tiles-new\":[]}"], ["gfx/TestTiles/tileset.txt", "NAME: test\nVIEW: Test\n"],
			["gfx/IsoTiles/tile_config.json", "{\"tile_info\":[{\"width\":32,\"height\":16,\"iso\":true}],\"tiles-new\":[]}"], ["gfx/HitButton_iso/tile_config.json", "{}"],
			["gfx/MineAlready/tile_config.json", "{\"tile_info\":[{}],\"tiles-new\":[]}"],
			["data/sound/Basic/soundpack.txt", "NAME: basic\nVIEW: Basic\n"], ["data/sound/Basic/soundset.json", "[]"],
			# translations: a release's compiled ones, for a language the game has and one it hasn't
			["lang/mo/pl/LC_MESSAGES/cataclysm-bn.mo", "mo"], ["lang/mo/de/LC_MESSAGES/cataclysm-bn.mo", "mo"]]:
		zp.start_file(top + f[0])
		zp.write_file(str(f[1]).to_utf8_buffer())
		zp.close_file()
	zp.start_file(top + "LICENSE.txt")
	zp.write_file(FileAccess.get_file_as_bytes(src.path_join("LICENSE.txt")))
	zp.close_file()
	zp.close()
	var to := T.path_join("bn")
	DirAccess.make_dir_recursive_absolute(T.path_join("bn_tilesets/MineAlready"))   # (a player's own tileset of the same name)
	FileAccess.open(T.path_join("bn_tilesets/MineAlready/mine.txt"), FileAccess.WRITE).store_string("mine")
	var err: String = Downloads.install_zip(zpath, Downloads.PINNED_TAG, "test", to)
	check("from a zip: installed", err == "", err)
	check("…all of its JSON, its names and its licence", _count(to.path_join("cataclysm/data/json")) == want and FileAccess.file_exists(to.path_join("cataclysm/data/names/en.json"))
		and FileAccess.file_exists(to.path_join("cataclysm/LICENSE.txt")), [_count(to.path_join("cataclysm/data/json")), want])
	check("…and nothing else (no code, no graphics)", not DirAccess.dir_exists_absolute(to.path_join("cataclysm/src")) and not DirAccess.dir_exists_absolute(to.path_join("cataclysm/gfx")))
	var info = JSON.parse_string(FileAccess.get_file_as_string(to.path_join("modinfo.json")))
	check("…as the bn mod, laid out like the game's own copy", typeof(info) == TYPE_ARRAY and info[0].id == "bn" and info[0].core and info[0].path == "cataclysm/data/json"
		and info[0].o6_names == "cataclysm/data/names/en.json", info)
	check("…its version noted", FileAccess.get_file_as_string(to.path_join("cataclysm/CBN_COMMIT.txt")).strip_edges() == Downloads.PINNED_TAG)
	var ts := T.path_join("bn_tilesets")
	check("…its tilesets imported too, each noted as Bright Nights' with its licence", FileAccess.file_exists(ts.path_join("TestTiles/tile_config.json"))
		and FileAccess.get_file_as_string(ts.path_join("TestTiles/" + Downloads.IMPORT_NOTE)).contains("Bright Nights") and FileAccess.file_exists(ts.path_join("TestTiles/LICENSE.txt")))
	check("…not the isometric ones", not DirAccess.dir_exists_absolute(ts.path_join("IsoTiles")) and not DirAccess.dir_exists_absolute(ts.path_join("HitButton_iso")))
	check("…nor over a player's own tileset of the same name", FileAccess.file_exists(ts.path_join("MineAlready/mine.txt")) and not FileAccess.file_exists(ts.path_join("MineAlready/" + Downloads.IMPORT_NOTE)))
	check("…and its soundpacks", FileAccess.file_exists(T.path_join("bn_soundpacks/Basic/soundpack.txt")) and FileAccess.file_exists(T.path_join("bn_soundpacks/Basic/" + Downloads.IMPORT_NOTE)))
	check("…all its translations, where the game reads a mod's (German too, though only languages the game has are offered)", FileAccess.file_exists(to.path_join("lang/pl/cataclysm.mo"))
		and FileAccess.file_exists(to.path_join("lang/de/cataclysm.mo")) and Downloads.game_languages() == ["pl"])
	check("…listed as imported", Downloads.imported(to) == {"tilesets": ["TestTiles"], "soundpacks": ["Basic"]}, Downloads.imported(to))
	check("…the staging folder cleared away", not DirAccess.dir_exists_absolute(to + ".new"))
	# installing again replaces it
	err = Downloads.install_zip(zpath, Downloads.PINNED_TAG, "test", to)
	check("installing again replaces it, cleanly", err == "" and _count(to.path_join("cataclysm/data/json")) == want and Downloads.imported(to).tilesets == ["TestTiles"], err)
	Downloads.remove(to)
	check("removing it takes the imported tilesets and soundpacks too, not the player's own", not DirAccess.dir_exists_absolute(to) and not DirAccess.dir_exists_absolute(ts.path_join("TestTiles"))
		and not DirAccess.dir_exists_absolute(T.path_join("bn_soundpacks/Basic")) and FileAccess.file_exists(ts.path_join("MineAlready/mine.txt")))
	# not Bright Nights
	var bad := T.path_join("bad.zip")
	zp = ZIPPacker.new()
	zp.open(bad)
	zp.start_file("something/readme.txt")
	zp.write_file("hello".to_utf8_buffer())
	zp.close_file()
	zp.close()
	err = Downloads.install_zip(bad, "", "test", T.path_join("bad"))
	check("a zip that isn't Bright Nights: said so, nothing installed", err != "" and not DirAccess.dir_exists_absolute(T.path_join("bad")), err)
	check("…nor a file that isn't a zip", Downloads.install_zip(src.path_join("LICENSE.txt"), "", "test", T.path_join("bad")) != "")
	# a copy of the game's folder
	var to2 := T.path_join("bn2")
	err = Downloads.install_folder(ProjectSettings.globalize_path(src), "test", to2)
	check("from the game's folder: installed, all of it", err == "" and _count(to2.path_join("cataclysm/data/json")) == want, err)
	var to3 := T.path_join("bn3")
	err = Downloads.install_folder(ProjectSettings.globalize_path(src.path_join("data")), "test", to3)
	check("…or its data folder", err == "" and _count(to3.path_join("cataclysm/data/json")) == want, err)
	err = Downloads.install_folder(ProjectSettings.globalize_path("res://art"), "test", T.path_join("bad"))
	check("…a folder that isn't Bright Nights: said so", err != "" and not DirAccess.dir_exists_absolute(T.path_join("bad")), err)
	# a download that can't connect fails gracefully
	var inst = Downloads.new()
	inst.target = T.path_join("bn4")
	add_child(inst)
	var res := ["pending"]
	inst.finished.connect(func(e): res[0] = e)
	inst.download("http://127.0.0.1:9/nothing.zip")
	var t0 := Time.get_ticks_msec()
	while res[0] == "pending" and Time.get_ticks_msec() - t0 < 20000:
		await get_tree().process_frame
	check("a download that fails says so, and installs nothing", res[0] != "pending" and res[0] != "" and not DirAccess.dir_exists_absolute(T.path_join("bn4")) and not inst.busy, res[0])
	inst.queue_free()
	# CC-Sounds from a zip laid out like the CDDA-Soundpacks repository
	var spath := T.path_join("sounds.zip")
	zp = ZIPPacker.new()
	zp.open(spath)
	var stop := "CDDA-Soundpacks-" + Downloads.SOUNDS_PINNED + "/"
	var sfiles := {"sound/CC-Sounds/soundpack.txt": "NAME: CC-Sounds\nVIEW: CC-Sounds\n", "sound/CC-Sounds/LICENSE.txt": "CC BY-SA 4.0",
		"sound/CC-Sounds/open_door/window/open_window.json": '[{"type": "sound_effect", "id": "open_door", "variant": "curtain", "files": [ "open_door/window/open_curtain.ogg" ]}]',
		"sound/CC-Sounds/open_door/window/open_window.ogg": "ogg", "sound/CC-Sounds/open_door/window/open_curtain.ogg": "ogg",
		"sound/CC-Sounds/close_door/door_metal/close_door_metal.ogg": "ogg", "documentation/readme.md": "docs", "LICENSE.txt": "CC BY-SA 4.0 text", "README.md": "readme", "sound/Other-Pack/soundpack.txt": "NAME: other"}
	for f in sfiles:
		zp.start_file(stop + f)
		zp.write_file(str(sfiles[f]).to_utf8_buffer())
		zp.close_file()
	zp.close()
	var sto := T.path_join("CC-Sounds")
	err = Downloads.install_sounds_zip(spath, Downloads.SOUNDS_PINNED, sto)
	check("CC-Sounds from a zip: installed, its folder only", err == "" and FileAccess.file_exists(sto.path_join("soundpack.txt")) and FileAccess.file_exists(sto.path_join("open_door/window/open_window.ogg"))
		and not FileAccess.file_exists(sto.path_join("documentation/readme.md")) and not DirAccess.dir_exists_absolute(sto.path_join("Other-Pack")), err)
	check("…less the three sounds with unclear licences", not FileAccess.file_exists(sto.path_join("open_door/window/open_curtain.ogg"))
		and not FileAccess.file_exists(sto.path_join("close_door/door_metal/close_door_metal.ogg")))
	var js := FileAccess.get_file_as_string(sto.path_join("open_door/window/open_window.json"))
	check("…what used them plays a similar sound instead", js.contains("open_door/window/open_window.ogg") and not js.contains("open_curtain"), js)
	check("…with the pack's licence, and a note of what was left out", FileAccess.get_file_as_string(sto.path_join("LICENSE.txt")) != ""
		and FileAccess.get_file_as_string(sto.path_join("CHANGES_OUTPOST6.txt")).contains("close_curtain"))
	check("…its version noted", FileAccess.get_file_as_string(sto.path_join("UPSTREAM_COMMIT.txt")).strip_edges() == Downloads.SOUNDS_PINNED)
	check("…a zip without it: said so", Downloads.install_sounds_zip(zpath, "", T.path_join("nosound")) != "" and not DirAccess.dir_exists_absolute(T.path_join("nosound")))
	# the mod manager's tab
	var mp = ModPanel.new()
	add_child(mp)
	await get_tree().process_frame
	check("no Cataclysm tab: an Import CBN content button in the Mods tab instead", not mp.tabs.get_children().any(func(c): return str(c.name) == "Cataclysm")
		and mp.import_btn != null and mp.import_btn.text == "Import CBN content" and _all(mp.tabs.get_child(0)).has(mp.import_btn))
	mp.open_cataclysm()
	await get_tree().process_frame
	var tab: Node = mp.cbn_window
	var texts: Array = _all(tab).filter(func(c): return c is Button).map(func(c): return str(c.text))
	check("…it opens a window: download the tested release, import your own copy, GitHub", texts.has("Download Bright Nights 0.13.0 from GitHub") and texts.has("Import my own copy…")
		and texts.has("Bright Nights on GitHub") and mp.cbn_window.visible, texts)
	check("…it says it does not come with the game, the version it is tested with, and its licence", _all(tab).any(func(c): return c is Label and str(c.text).contains("does not come with Outpost 6") and str(c.text).contains("0.13.0") and str(c.text).contains("CC BY-SA 3.0")))
	check("…and what's installed", mp.cbn_status.text.contains("Imported into your mods folder") == (st.where == "user") and mp.cbn_status.text != "", mp.cbn_status.text)
	check("…which can be removed again", mp.cbn_remove.visible == (st.where == "user"))
	var snd: Node = mp.tabs.get_children().filter(func(c): return str(c.name) == "Soundpacks")[0]
	check("the Soundpacks tab: no CC-Sounds button of its own (it comes with the import), and no note at the bottom", not _all(snd).any(func(c): return c is Button and not c is CheckBox and str(c.text).contains("CC-Sounds"))
		and not _all(snd).any(func(c): return c is Label and str(c.text).contains("CC-Sounds")))
	mp.queue_free()
	Downloads._remove_dir(T)
	check("(test files cleared away)", not DirAccess.dir_exists_absolute(T))
	finish()
