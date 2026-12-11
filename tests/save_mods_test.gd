## Saves keep the list of mods they were played with. Loading one made with
## other mods warns (a window saying which differ) and, when all of the
## save's mods are installed, offers to restart with them and load it; it
## can also be loaded anyway, or not at all.
extends "res://tests/lib/test_case.gd"

const SaveGame = preload("res://scripts/game/save_game.gd")


func _write(path: String, header: Dictionary, data: Dictionary) -> void:
	var f := FileAccess.open_compressed(path, FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
	f.store_var(header)
	f.store_var(data)
	f.close()


func run(main) -> void:
	var keep_mods: Array = Settings.mods.duplicate()
	var keep_off: Array = Settings.core_off.duplicate()
	check("the game says it's the save's mods", main.MODS_DIFFER != "")
	var err: String = main.save_game("Mods test")
	var path: String = SaveGame.file_for("Mods test")
	var h: Dictionary = SaveGame.read_header(path)
	check("a save keeps the mods it was played with, in load order", err == "" and h.get("mod_list", []) == Content.report.mods and not Content.report.mods.is_empty(), [h.get("mod_list"), Content.report.mods])
	check("…and what core content was turned off", h.get("core_off", null) == Settings.core_off)
	check("the same mods: it just loads", main.load_game(path) == "" and main.mods_dialog == null)
	var d: Dictionary = SaveGame.load_file(path)
	var data: Dictionary = d.duplicate()
	data.erase("header")
	# a save with a mod that isn't installed
	var h2: Dictionary = h.duplicate(true)
	h2.mod_list = h.mod_list + ["a_mod_nobody_has"]
	var p2: String = SaveGame.file_for("Mods test 2")
	_write(p2, h2, data)
	var diff: Dictionary = SaveGame.mod_difference(h2)
	check("a missing mod is noticed, and that it can't be switched to", diff.get("missing", []) == ["a_mod_nobody_has"] and diff.extra.is_empty() and not diff.installable, diff)
	var day0: float = Game.time
	check("loading it asks first (nothing loaded yet)", main.load_game(p2) == main.MODS_DIFFER and main.mods_dialog != null and main.mods_dialog.visible)
	var dlg: ConfirmationDialog = main.mods_dialog
	check("…saying which mod", dlg.dialog_text.contains("a_mod_nobody_has") and dlg.dialog_text.contains("not installed"), dlg.dialog_text)
	check("…with no switch button (it's not installed)", not _buttons(dlg).has("Switch mods and load"), _buttons(dlg))
	dlg.confirmed.emit()   # Load anyway
	await get_tree().process_frame
	check("…Load anyway loads it", main.world != null and Game.time >= 0.0 and day0 >= 0.0)
	# a save made without one of the loaded mods: all its mods are installed
	var h3: Dictionary = h.duplicate(true)
	var dropped: String = h.mod_list[h.mod_list.size() - 1]
	h3.mod_list = h.mod_list.slice(0, h.mod_list.size() - 1)
	var p3: String = SaveGame.file_for("Mods test 3")
	_write(p3, h3, data)
	diff = SaveGame.mod_difference(h3)
	check("a mod loaded now that the save didn't use is noticed too", diff.get("extra", []) == [dropped] and diff.missing.is_empty() and diff.installable, diff)
	check("loading it asks", main.load_game(p3) == main.MODS_DIFFER and main.mods_dialog.visible)
	check("…and offers to switch to the save's mods and load it", _buttons(main.mods_dialog).has("Switch mods and load"), _buttons(main.mods_dialog))
	check("…or to load anyway, or cancel", main.mods_dialog.get_ok_button().text == "Load anyway" and main.mods_dialog.get_cancel_button().text == "Cancel")
	main.mods_dialog.canceled.emit()
	main.mods_dialog.hide()
	SaveGame.use_mods_of(h3)
	var m_dropped: Array = Content.available_mods().filter(func(m): return m.id == dropped)
	var core: bool = not m_dropped.is_empty() and (m_dropped[0].core or m_dropped[0].required or m_dropped[0].get("auto", false))
	check("switching sets the mods as the save had them (what it didn't use: off)", (dropped in Settings.core_off) if core else (not dropped in Settings.mods), [dropped, Settings.mods, Settings.core_off])
	check("an old save (no list of mods) loads as before", SaveGame.mod_difference({"mods": []}).is_empty())
	Settings.mods = keep_mods
	Settings.core_off = keep_off
	Settings.load_on_start = ""
	for p in [path, p2, p3]:
		SaveGame.delete(p)
	finish()


func _buttons(dlg: AcceptDialog) -> Array:
	var out: Array = []
	var stack: Array = [dlg]
	while not stack.is_empty():
		var n = stack.pop_back()
		if n is Button:
			out.append(str(n.text))
		stack.append_array(n.get_children(true))
	return out
