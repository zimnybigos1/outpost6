## Content as mods: Cataclysm: Bright Nights as the unmodified base mod
## (user://mods/bn, when the player has added it: this machine's copy),
## Outpost 6's own content (data/mods/outpost6) and its rules for Bright
## Nights' (data/mods/o6_bn_rules), tilesets and soundpacks, the player's
## folders coming first, and the mod manager's tabs and folder buttons.
extends "res://tests/lib/test_case.gd"
const ModPanel = preload("res://scripts/ui/mod_panel.gd")
const Downloads = preload("res://scripts/core/downloads.gd")




func _all(n: Node) -> Array:
	var out: Array = [n]
	for c in n.get_children():
		out.append_array(_all(c))
	return out


func run(_main) -> void:
	if not Content.available_mods().any(func(m): return m.id == "bn"):
		print("Bright Nights' content isn't in user://mods/bn on this machine: skipped (it's tested with it)")
		finish()
		return
	# ------------------------------------------------------------ load order
	var order: Array = Content.load_order().map(func(m): return m.id)
	check("Outpost 6's own content loads first (always on)", order.size() >= 2 and order[0] == "outpost6", order)
	check("…then Cataclysm: Bright Nights (bn), replacing what they share", order[1] == "bn", order)
	check("what was loaded", Content.report.mods.slice(0, 2) == ["outpost6", "bn"], Content.report.mods)
	check("…CBN's version of a shared id is the one used (its zombie, not Outpost 6's)", str(Content.monsters.get("mon_zombie", {}).get("description", "")) != ""
		and not FileAccess.get_file_as_string("res://data/mods/outpost6/json/base/monsters.json").contains(str(Content.monsters.mon_zombie.get("description", "-"))))
	var both: Array = ["house_01", "s_grocery", "church"].filter(func(k): return Content.mapgen_index.has(k))
	check("…and CBN's maps of a place, not Outpost 6's as well", not both.is_empty() and both.all(func(k): return Content.mapgen_index[k].all(func(ref): return not str(ref[0]).contains("outpost6/json/base"))),
		both.map(func(k): return [k, Content.mapgen_index[k].size()]))
	var mods: Array = Content.available_mods()
	var bn: Dictionary = mods.filter(func(m): return m.id == "bn")[0]
	check("CBN is a mod: user://mods/bn, its data untouched in cataclysm/", bn.core and str(bn.path).ends_with("bn/cataclysm/data/json") and FileAccess.file_exists("user://mods/bn/cataclysm/CBN_COMMIT.txt"))
	check("…with our modinfo.json beside it, not in it", FileAccess.file_exists("user://mods/bn/modinfo.json") and not FileAccess.file_exists("user://mods/bn/cataclysm/modinfo.json"))
	check("…and none of it comes with the game", not DirAccess.dir_exists_absolute("res://data/mods/bn") and not DirAccess.dir_exists_absolute("res://data/mods/o6_cataclysm"))
	check("the name lists come from it too", Content.names.male.size() > 100 and str(bn.names).ends_with("names/en.json"))
	check("Godot leaves the content alone (no .import files)", FileAccess.file_exists("res://data/.gdignore") and not FileAccess.file_exists("res://data/tilesets/Outpostx16/tiles.png.import"))

	# ------------------------------------------------------------ Outpost 6's changes
	check("Outpost 6 doesn't need Cataclysm (its own mod depends on nothing)", Content.available_mods().any(func(m): return m.id == "outpost6" and m.deps.is_empty()))
	check("…its rules for CBN's content are a mod of their own, loaded with CBN by itself", Content.load_order().map(func(m): return m.id).slice(0, 3) == ["outpost6", "bn", "o6_bn_rules"], Content.load_order().map(func(m): return m.id))
	var ord_was: Array = Settings.mod_order
	Settings.mod_order = ["bn", "outpost6"]
	check("the load order can be changed (Settings.mod_order: CBN first, then Outpost 6)", Content.load_order().map(func(m): return m.id).slice(0, 3) == ["bn", "outpost6", "o6_bn_rules"], Content.load_order().map(func(m): return m.id))
	Settings.mod_order = ["o6_bn_rules", "bn", "outpost6"]
	check("…but a mod still loads after what it needs", Content.load_order().map(func(m): return m.id).slice(0, 3) == ["bn", "outpost6", "o6_bn_rules"], Content.load_order().map(func(m): return m.id))
	Settings.mod_order = ord_was
	check("an old save's o6_base is Outpost 6's mod now", Content.MOD_ALIASES.get("o6_base", "") == "outpost6")
	var off_was: Array = Settings.core_off
	Settings.core_off = ["bn"]
	check("…and not without it", not Content.load_order().any(func(m): return m.id == "o6_bn_rules"))
	Settings.core_off = off_was
	check("Outpost 6's rules for CBN are files of their own", FileAccess.file_exists("res://data/mods/o6_bn_rules/items_mining.json") and FileAccess.file_exists("res://data/mods/o6_bn_rules/terrain_shrubs.json") and FileAccess.file_exists("res://data/mods/o6_bn_rules/effects.json"))
	var notes := true
	for f in ["items_mining.json", "terrain_shrubs.json", "effects.json"]:
		var d = JSON.parse_string(FileAccess.get_file_as_string("res://data/mods/o6_bn_rules/" + f))
		notes = notes and typeof(d) == TYPE_ARRAY and d[0].has("//") and d.all(func(o): return o.get("copy-from", "") == o.get("id", "-"))
	check("…each a copy-from of the CBN object with a note saying why", notes)
	check("a hammer doesn't mine any more (that was code, not data)", not Content.item_qualities("hammer").has("MINE") and not Content.item_qualities("rock").has("MINE"), Content.item_qualities("hammer"))
	check("…the tools that do say so in the mod: pickaxe 3, jackhammer 4, sledgehammer 2", Content.item_qualities("pickaxe").get("MINE", 0) == 3 and Content.item_qualities("jackhammer").get("MINE", 0) == 4 and Content.item_qualities("hammer_sledge").get("MINE", 0) == 2)
	check("…and the mining quality is defined there", Content.qualities.has("MINE"))
	var sh: Dictionary = Content.ter_info[Content.tidx("t_shrub")]
	check("bushes: blocking, rammable (from the mod, not the loader)", sh.move_cost == 0 and sh.flags.has("RAMMABLE"))
	check("the bite: renamed, the rest still CBN's", str(Content.effects.bite.name[0]) == "Deep bite" and Content.effects.bite.has("scaling_mods"))

	# ------------------------------------------------------------ tilesets
	var sets: Dictionary = Content.available_tilesets()
	check("tilesets from data/tilesets, by folder: only Outpost 6's own ship, 16x16 and 8x8 (others are the player's)", sets.has("Outpostx16") and sets.has("Outpostx8") and sets.has("None") and str(sets["Outpostx16"].get("path", sets["Outpostx16"].get("dir", "res://"))).begins_with("res://") \
		and not DirAccess.dir_exists_absolute("res://data/tilesets/RetroDaysTileset") and not DirAccess.dir_exists_absolute("res://data/tilesets/MSX++UnDeadPeopleEdition"), sets.keys())
	if sets.has("MSX++UnDeadPeopleEdition") and sets.has("RetroDaysTileset"):   # (this machine's copies, in user://tilesets)
		check("…named as they name themselves", str(sets["MSX++UnDeadPeopleEdition"].id) == "UNDEAD_PEOPLE_BASE")
		Content.load_tileset("MSX++UnDeadPeopleEdition")
		check("mods' tileset changes (CBN mod_tileset) apply to the tileset they name", Content.tileset.mod_sheets > 0 and Content.tileset.has_tile("t_fortification_wood"), Content.tileset.mod_sheets)
		Content.load_tileset("RetroDaysTileset")
		check("…and not to others", Content.tileset.mod_sheets == 0)
		Content.load_tileset("RetroDays")
		check("an old setting name still finds its tileset", Content.tileset_name == "RetroDaysTileset")
		Content.load_tileset(Settings.tileset)

	# ------------------------------------------------------------ soundpacks
	Sound.scan()
	check("soundpacks: the game's own from data/soundpacks", Sound.packs.has("outpost_basic") and str(Sound.packs["outpost_basic"].path).contains("data/soundpacks"))
	check("…CC-Sounds only from the player's folder, if an import brought it", not DirAccess.dir_exists_absolute("res://data/soundpacks/CC-Sounds") and (not Sound.packs.has("CC-Sounds") or str(Sound.packs["CC-Sounds"].path).begins_with("user://")))
	Sound.select("outpost_basic")
	var n0: int = Sound.effects.get("fire_gun", []).size()
	var added: int = Sound.apply_mods([
		{"type": "sound_effect", "id": "o6_test_sound", "variant": "default", "files": ["a.ogg"], "_root": "res://data/mods/outpost6"},
		{"type": "sound_effect", "id": "fire_gun", "variant": ["default"], "files": ["b.ogg"], "_root": "res://data/mods/outpost6"},
		{"type": "sound_effect", "id": "o6_other_pack", "variant": "default", "files": ["c.ogg"], "soundpacks": ["basic"], "_root": "res://data/mods/outpost6"}])
	check("mods' sound_effect files add sounds to the pack", Sound.effects.has("o6_test_sound") and str(Sound.effects.o6_test_sound[0].files[0]).ends_with("outpost6/a.ogg"))
	check("…replace the pack's for the same id and variant", Sound.effects.fire_gun.filter(func(e): return "default" in e.variants).size() == 1 and str(Sound.effects.fire_gun.filter(func(e): return "default" in e.variants)[0].files[0]).ends_with("b.ogg") and n0 > 0)
	check("…and can be for some packs only", not Sound.effects.has("o6_other_pack") and added == 2)
	Sound.select(Settings.soundpack)

	# ------------------------------------------------------------ the player's folders come first
	check("the player's folders are looked in first", Content.data_dirs("mods")[0] == "user://mods" and Content.data_dirs("tilesets")[0] == "user://tilesets" and Content.data_dirs("soundpacks")[0] == "user://soundpacks")
	var ud := "user://mods/_r31_override"
	DirAccess.make_dir_recursive_absolute(ud)
	var f := FileAccess.open(ud + "/modinfo.json", FileAccess.WRITE)
	f.store_string(JSON.stringify([{"type": "MOD_INFO", "id": "example_mod", "name": "My example mod", "dependencies": []}]))
	f.close()
	var tz: Array = Content.available_mods().filter(func(m): return m.id == "example_mod")
	check("a mod in the player's folder replaces the built-in one with its id (how CBN can be updated)", tz.size() == 1 and tz[0].name == "My example mod" and tz[0].user, tz)
	DirAccess.remove_absolute(ud + "/modinfo.json")
	DirAccess.remove_absolute(ud)
	check("their folders are made on demand, for the file manager", DirAccess.dir_exists_absolute(Content.user_dir("tilesets")) and Content.builtin_dir("tilesets").ends_with("data/tilesets"))

	# ------------------------------------------------------------ the mod manager
	var mp = ModPanel.new()
	add_child(mp)
	await get_tree().process_frame
	var names: Array = []
	for c in mp.tabs.get_children():
		names.append(str(c.name))
	check("mod manager tabs: Mods, Tilesets, Soundpacks and Translations (Cataclysm's content: a button in Mods)", names == ["Mods", "Tilesets", "Soundpacks", "Translations"] and mp.import_btn != null, names)
	var opens := 0
	for c in _all(mp):
		if c is Button and str(c.text) in ["Your folder", "Game's folder"]:
			opens += 1
	check("…each with buttons opening its folders (yours, the game's)", opens == 8, opens)
	var core: Array = _all(mp.list).filter(func(c): return c is CheckBox and str(c.text).contains(tr("  (core)").strip_edges()))
	check("…Outpost 6 and CBN listed as core, ticked, and can be unticked", core.size() == 2 and core.all(func(c): return c.button_pressed and not c.disabled) \
			and core.any(func(c): return c.text.begins_with("Cataclysm")) and core.any(func(c): return c.text.begins_with("Outpost 6")), core.map(func(c): return [c.text, c.disabled]))
	check("…one Outpost 6 mod (no separate base content)", not _all(mp.list).any(func(c): return c is CheckBox and c.text.contains("base content")))
	check("…no 'base content' dropdown any more", _all(mp.tabs.get_child(0)).filter(func(c): return c is OptionButton).is_empty())
	var ups: Array = _all(mp.list).filter(func(c): return c is Button and c.text == "▲")
	var cur: Array = mp.current_order().map(func(m): return m.id)
	check("every loaded mod in load order, numbered, each with up and down", ups.size() == cur.size() and cur.slice(0, 2) == ["outpost6", "bn"] and ups[0].disabled, cur)
	check("…a mod can't go above what it needs (the rules for CBN, under CBN)", ups[cur.find("o6_bn_rules")].disabled)
	ups[1].pressed.emit()   # CBN up
	await get_tree().process_frame
	check("…moving CBN up puts it first, to apply", mp.current_order().map(func(m): return m.id).slice(0, 2) == ["bn", "outpost6"] and not mp.apply_btn.disabled and not mp.reset_btn.disabled)
	mp.reset_btn.pressed.emit()
	await get_tree().process_frame
	check("…Default order puts it back", mp.current_order().map(func(m): return m.id).slice(0, 2) == ["outpost6", "bn"] and mp.apply_btn.disabled)
	core = _all(mp.list).filter(func(c): return c is CheckBox and str(c.text).contains(tr("  (core)").strip_edges()))
	var o6box = core.filter(func(c): return c.text.begins_with("Outpost 6"))[0] if core.size() == 2 else null
	if o6box != null:
		check("with core content on, no warning at the bottom", not mp.core_warn.visible)
		o6box.button_pressed = false
		await get_tree().process_frame
		check("unticking core content: off straight away (no question), to apply", mp.core_off == ["outpost6"] and not mp.apply_btn.disabled and (mp.confirm == null or not mp.confirm.visible), mp.core_off)
		var cbnbox = _all(mp.list).filter(func(c): return c is CheckBox and c.text.begins_with("Cataclysm"))
		if not cbnbox.is_empty():
			check("…still one core mod: no warning", not mp.core_warn.visible)
			cbnbox[0].button_pressed = false
			await get_tree().process_frame
			check("…none: a warning at the bottom", mp.core_warn.visible)
			_all(mp.list).filter(func(c): return c is CheckBox and c.text.begins_with("Cataclysm"))[0].button_pressed = true
			await get_tree().process_frame
		var o6b2 = _all(mp.list).filter(func(c): return c is CheckBox and c.text.begins_with("Outpost 6") and c.text.contains(tr("  (core)").strip_edges()))[0]
		o6b2.button_pressed = true
		await get_tree().process_frame
		check("…ticking it again: on, no question", mp.core_off.is_empty() and mp.apply_btn.disabled)
	var off0: Array = Settings.core_off
	Settings.core_off = ["outpost6"]
	check("core content turned off isn't loaded (Outpost 6's)", not Content.load_order().any(func(m): return m.id == "outpost6") and Content.load_order()[0].id == "bn")
	Settings.core_off = ["bn"]
	check("…nor CBN's: Outpost 6's own content alone", Content.base_mod().get("id", "") == "outpost6" and Content.load_order().map(func(m): return m.id) == ["outpost6"], Content.load_order().map(func(m): return m.id))
	Settings.core_off = ["bn", "outpost6"]
	check("…and without both, no content", Content.base_mod().is_empty())
	Settings.core_off = off0
	var ts_rows: Array = _all(mp.ts_list).filter(func(c): return c is CheckBox)
	check("…the tilesets listed, the current one ticked", ts_rows.size() == Content.available_tilesets().size() and ts_rows.size() >= 3 and ts_rows.filter(func(c): return c.button_pressed).size() == 1, ts_rows.map(func(c): return c.text))
	var snd_rows: Array = _all(mp.snd_list).filter(func(c): return c is CheckBox)
	check("…the soundpacks listed", snd_rows.size() >= 3)
	mp.queue_free()
	finish()
