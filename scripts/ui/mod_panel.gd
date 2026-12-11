## Mod manager, in four tabs:
##  Mods: every mod in load order (Outpost 6's own, Cataclysm: Bright Nights
##    as an unmodified mod, the player's),
##    each movable up or down (not above what it needs), then the ones not
##    loaded. Tick them on or off (the always-loaded ones ask first: the game
##    needs them); applied after a restart. "Import CBN
##    content" opens a window for getting Bright Nights' content (download
##    the tested release, or the player's own copy) or removing it.
##  Translations: the languages found (the game's, the player's
##    own folder and enabled mods'), what files each has, and which is used.
##  Tilesets / Soundpacks: pick one (straight away), see where each comes
##    from. Every tab opens its folders in the file manager: the player's own
##    (user://mods, user://tilesets, user://soundpacks: things there are used
##    instead of built-in ones with the same id or name) and the game's.
extends VBoxContainer

const UI = preload("res://scripts/ui/ui.gd")

var mods: Array = []
var enabled: Array = []
var core_off: Array = []   # core mods turned off here (Settings.core_off once applied)
var order: Array = []      # the load order set here (Settings.mod_order once applied)
var list: VBoxContainer
var desc: Label
var apply_btn: Button
var tabs: TabContainer
var ts_list: VBoxContainer
var snd_list: VBoxContainer


func _ready() -> void:
	add_theme_constant_override("separation", 8)
	custom_minimum_size = Vector2(900, 580)
	tabs = TabContainer.new()
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tabs.custom_minimum_size = Vector2(880, 560)
	add_child(tabs)
	_mods_tab()
	_tilesets_tab()
	_sounds_tab()
	_translations_tab()
	# what's in the player's folders, looked at every second or two: a mod,
	# tileset or soundpack put there (or taken out) shows up by itself
	_folders_sig = _folders_signature()
	var t := Timer.new()
	t.wait_time = 1.5
	t.timeout.connect(_check_folders)
	add_child(t)
	t.start()


var _folders_sig := ""


## What's in the player's mods, tilesets, soundpacks and translations
## folders (names, and when each mod's info changed).
static func _folders_signature() -> String:
	var parts: Array = []
	for kind in ["mods", "tilesets", "soundpacks"]:
		var root: String = Content.user_dir(kind)
		if not DirAccess.dir_exists_absolute(root):
			continue
		for sub in DirAccess.get_directories_at(root):
			var f := root.path_join(sub)
			var stamp := 0
			for mf in ["modinfo.json", "tileset.txt", "soundpack.txt", "tile_config.json"]:
				if FileAccess.file_exists(f.path_join(mf)):
					stamp += FileAccess.get_modified_time(f.path_join(mf))
			parts.append("%s/%s:%d" % [kind, sub, stamp])
	# (no translations folder until the player makes one: Translations > Open)
	for sub in (DirAccess.get_directories_at(Lang.USER_DIR) if DirAccess.dir_exists_absolute(Lang.USER_DIR) else PackedStringArray()):
		parts.append("lang/" + sub + ":" + str(DirAccess.get_files_at(Lang.USER_DIR.path_join(sub)).size()))
	return "|".join(parts)


func _check_folders() -> void:
	if cbn != null and cbn.busy:
		return   # (an import is writing to them)
	var sig := _folders_signature()
	if sig == _folders_sig:
		return
	_folders_sig = sig
	refresh()


## Reads the mods, tilesets, soundpacks and translations again and shows them.
func refresh() -> void:
	mods = Content.available_mods()
	var ids: Array = mods.map(func(m): return m.id)
	enabled = enabled.filter(func(id): return id in ids)
	core_off = core_off.filter(func(id): return id in ids)
	_fill()
	_fill_tilesets()
	_fill_sounds()
	_fill_translations()
	if cbn_status != null:
		_cbn_refresh()


## Buttons opening the player's folder for `kind` and the game's.
func _folder_buttons(box: Control, kind: String) -> void:
	var b1 := UI.button(tr("Your folder"), func(): OS.shell_open(Content.user_dir(kind)))
	b1.tooltip_text = tr("Open your own folder for these: what you put there is used too") + "\n" + ProjectSettings.globalize_path(Content.user_dir(kind))
	box.add_child(b1)
	var b2 := UI.button(tr("Game's folder"), func(): OS.shell_open(Content.builtin_dir(kind)))
	b2.tooltip_text = tr("Open the game's own folder for these") + "\n" + ProjectSettings.globalize_path(Content.builtin_dir(kind))
	box.add_child(b2)


static func _where(user: bool) -> String:
	return Lang.t("  [user folder]") if user else ""


# ------------------------------------------------------------------ mods

func _mods_tab() -> void:
	var v := UI.vbox(8)
	v.name = tr("Mods")
	tabs.add_child(v)
	mods = Content.available_mods()
	enabled = Settings.mods.filter(func(id): return mods.any(func(m): return m.id == id and not _is_core(m)))
	core_off = Settings.core_off.filter(func(id): return mods.any(func(m): return m.id == id and _is_core(m)))
	order = Settings.mod_order.duplicate()
	var note := UI.label(tr("Mods load from the top down. When two mods define the same thing, the one loaded later is used."), 12, UI.DIM)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(note)
	# the list on the left, the mod under the mouse on the right
	var split := UI.hbox(10)
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(split)
	var sc := ScrollContainer.new()
	sc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.size_flags_stretch_ratio = 1.6
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	split.add_child(sc)
	list = UI.vbox(3)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(list)
	var info := UI.panel()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	split.add_child(info)
	var iv := UI.vbox(6)
	info.add_child(iv)
	desc_title = UI.label(tr("Mods"), 15, UI.ACCENT)
	desc_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	iv.add_child(desc_title)
	desc = UI.label(tr("Point at a mod to see what it is."), 12, UI.DIM)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	iv.add_child(desc)
	# below: a warning when nothing to play with is on, then the buttons
	core_warn = UI.label(tr("No core content loaded, pick at least one core mod."), 12, Color(1, 0.6, 0.45))
	core_warn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	core_warn.visible = false
	v.add_child(core_warn)
	var hb := UI.hbox(8)
	import_btn = UI.button(tr("Import CBN content"), open_cataclysm)
	import_btn.tooltip_text = tr("Add the content, tilesets and soundpacks of Cataclysm: Bright Nights")
	hb.add_child(import_btn)
	reset_btn = UI.button(tr("Default order"), func():
		order = []
		_fill())
	reset_btn.tooltip_text = tr("Put the mods back in their usual load order")
	hb.add_child(reset_btn)
	_folder_buttons(hb, "mods")
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(sp)
	apply_btn = UI.button(tr("Apply and restart"), _apply)
	hb.add_child(apply_btn)
	v.add_child(hb)
	_fill()
	var first: Array = current_order()
	if not first.is_empty():
		_describe(first[0])


var reset_btn: Button
var core_warn: Label
var desc_title: Label


## The load order as set here (what Apply saves), as mod dictionaries.
func current_order() -> Array:
	return Content.order_for(mods, enabled, core_off, order)


func _fill() -> void:
	UI.clear(list)
	var cur: Array = current_order()
	var ids: Array = cur.map(func(m): return m.id)
	list.add_child(UI.label(tr("Load order"), 13, UI.ACCENT))
	for i in cur.size():
		var m: Dictionary = cur[i]
		var row := UI.hbox(4)
		var num := UI.label("%d." % (i + 1), 13, UI.DIM)
		num.custom_minimum_size.x = 24
		row.add_child(num)
		row.add_child(_mod_box(m, true))
		var up := UI.button("▲", func(): _move(ids, i, -1))
		up.disabled = i == 0 or ids[i - 1] in m.deps
		up.tooltip_text = tr("Load earlier") if not up.disabled or i == 0 else tr("It needs %s, so it loads after it") % cur[i - 1].name
		row.add_child(up)
		var dn := UI.button("▼", func(): _move(ids, i, 1))
		dn.disabled = i == cur.size() - 1 or m.id in cur[i + 1].deps
		dn.tooltip_text = tr("Load later") if not dn.disabled or i == cur.size() - 1 else tr("%s needs it, so it loads before it") % cur[i + 1].name
		row.add_child(dn)
		list.add_child(row)
	var rest: Array = mods.filter(func(m): return not m.id in ids)
	rest.sort_custom(func(a, b): return str(a.name).naturalnocasecmp_to(str(b.name)) < 0)
	if not rest.is_empty():
		var gap := Control.new()
		gap.custom_minimum_size.y = 6
		list.add_child(gap)
		list.add_child(UI.label(tr("Not loaded"), 13, UI.ACCENT))
	for m in rest:
		var row2 := UI.hbox(4)
		var pad := Control.new()
		pad.custom_minimum_size.x = 24
		row2.add_child(pad)
		row2.add_child(_mod_box(m, false))
		list.add_child(row2)
	var loaded: Array = Content.load_order().map(func(m): return m.id)
	apply_btn.disabled = enabled == Settings.mods and core_off == Settings.core_off and ids == loaded
	reset_btn.disabled = order.is_empty()
	core_warn.visible = not cur.any(func(m): return m.core or m.required)


## A mod's tick box: on or off.
func _mod_box(m: Dictionary, on: bool) -> CheckBox:
	var cb := CheckBox.new()
	var tag := ""
	if _is_core(m) and not m.auto:
		tag = tr("  (core)")
	cb.text = m.name + tag + _where(m.user)
	cb.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED   # (the name as the mod gives it; the tag is translated above)
	cb.button_pressed = on
	cb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cb.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	cb.clip_text = true
	if m.auto and not on and not m.id in core_off:
		# (it loads by itself once what it's for is loaded: nothing to tick)
		cb.disabled = true
	cb.mouse_entered.connect(func(): _describe(m))
	cb.focus_entered.connect(func(): _describe(m))
	cb.toggled.connect(func(b):
		if _is_core(m):
			if b:
				core_off.erase(m.id)
			elif not m.id in core_off:
				core_off.append(m.id)
			_fill()
			return
		if b and not m.id in enabled:
			enabled.append(m.id)
			for dep in m.deps:
				if not dep in enabled and mods.any(func(x): return x.id == dep and not _is_core(x)):
					enabled.insert(enabled.find(m.id), dep)
		elif not b:
			# (and what needs it: it would only come back with them)
			var off := [m.id]
			var grew := true
			while grew:
				grew = false
				for x in mods:
					if x.id in enabled and not x.id in off and x.deps.any(func(d): return d in off):
						off.append(x.id)
						grew = true
			for id in off:
				enabled.erase(id)
		_fill())
	return cb


func _name_of(id: String) -> String:
	for m in mods:
		if m.id == id:
			return m.name
	return id


## Moves the mod at i in the shown order by d (-1 up, 1 down).
func _move(ids: Array, i: int, d: int) -> void:
	order = ids.duplicate()
	var id = order[i]
	order.remove_at(i)
	order.insert(i + d, id)
	_fill()


## Core content: the base, Outpost 6's own, and what loads with the base
## by itself (the CBN compatibility patch).
static func _is_core(m: Dictionary) -> bool:
	return m.core or m.required or m.get("auto", false)


var confirm: ConfirmationDialog = null


func _describe(m: Dictionary) -> void:
	desc_title.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	desc_title.text = str(m.name)
	var t: String = m.description
	var deps: Array = m.deps.filter(func(d): return not d in ["dda"])
	if not deps.is_empty():
		t += "\n\n" + tr("Needs: %s") % ", ".join(deps.map(func(d): return _name_of(d)))
	if not m.authors.is_empty():
		t += "\n" + tr("By %s") % ", ".join(m.authors)
	var langs: Dictionary = Lang.languages([m.folder], false)
	if not langs.is_empty():
		t += "\n" + tr("Languages: %s") % ", ".join(langs.values().map(func(l): return str(l.name)))
	t += "\n\n" + (ProjectSettings.globalize_path(m.folder) if str(m.folder).begins_with("res://") or str(m.folder).begins_with("user://") else str(m.folder))
	desc.text = t


func _apply() -> void:
	Settings.mods = enabled.duplicate()
	Settings.core_off = core_off.duplicate()
	Settings.mod_order = [] if order.is_empty() else current_order().map(func(m): return m.id)
	Settings.save()
	OS.set_restart_on_exit(true, OS.get_cmdline_args())
	get_tree().quit()


# ------------------------------------------------------------------ Cataclysm's content

const Downloads = preload("res://scripts/core/downloads.gd")
var cbn: Node = null
var cbn_status: Label
var cbn_progress: ProgressBar
var cbn_msg: Label
var cbn_buttons: Array = []
var cbn_restart: Button
var cbn_remove: Button
var cbn_cancel: Button
var cbn_dialog: FileDialog = null
var cbn_window: AcceptDialog = null
var import_btn: Button


## The "Import CBN content" window (made the first time it's opened).
func open_cataclysm() -> void:
	if cbn_window == null:
		cbn_window = AcceptDialog.new()
		cbn_window.title = tr("Import CBN content")
		cbn_window.ok_button_text = tr("Close")
		cbn_window.min_size = Vector2i(600, 0)
		var v := UI.vbox(8)
		cbn_window.add_child(v)
		add_child(cbn_window)
		_cataclysm_content(v)
	_cbn_refresh()
	cbn_window.popup_centered()


func _cataclysm_content(v: VBoxContainer) -> void:
	cbn = Downloads.new()
	add_child(cbn)
	cbn.progress.connect(_cbn_progress)
	cbn.finished.connect(_cbn_finished)
	var intro := UI.label(tr("Outpost 6 has its own content, but it can also use the content of Cataclysm: Bright Nights, the free, open-source game it builds on. Importing it adds thousands of items, monsters, buildings, recipes and professions, along with Bright Nights' tilesets and soundpacks, and CC-Sounds, a fuller soundpack made for Cataclysm.") + "\n\n"
		+ tr("Bright Nights is a separate project and does not come with Outpost 6. You can download version %s, the release Outpost 6 is tested with, or import your own copy if you want a newer version; a copy of the game itself also brings its translations. Its content is licensed under CC BY-SA 3.0.") % Downloads.PINNED_TAG.trim_prefix("v"), 13)
	intro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	intro.custom_minimum_size.x = 540
	v.add_child(intro)
	cbn_status = UI.label("", 13, UI.ACCENT)
	cbn_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	cbn_status.custom_minimum_size.x = 540
	v.add_child(cbn_status)
	var dl := UI.button(tr("Download Bright Nights %s from GitHub") % Downloads.PINNED_TAG.trim_prefix("v"), func(): cbn.download())
	dl.tooltip_text = Downloads.ZIP_URL % Downloads.PINNED_TAG
	v.add_child(dl)
	var own := UI.button(tr("Import my own copy…"), _cbn_pick)
	own.tooltip_text = tr("Choose your Bright Nights folder (the one with data/json inside) or a zip of it")
	v.add_child(own)
	var h := UI.hbox(8)
	var gh := UI.button(tr("Bright Nights on GitHub"), func(): OS.shell_open(Downloads.REPO))
	h.add_child(gh)
	cbn_remove = UI.button(tr("Remove imported content"), _cbn_remove_ask)
	h.add_child(cbn_remove)
	v.add_child(h)
	cbn_buttons = [dl, own, cbn_remove]
	cbn_progress = ProgressBar.new()
	cbn_progress.custom_minimum_size = Vector2(540, 14)
	cbn_progress.show_percentage = false
	cbn_progress.visible = false
	v.add_child(cbn_progress)
	cbn_msg = UI.label("", 12, UI.DIM)
	cbn_msg.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	cbn_msg.custom_minimum_size.x = 540
	v.add_child(cbn_msg)
	var h2 := UI.hbox(8)
	cbn_cancel = UI.button(tr("Cancel"), func(): cbn.cancel())
	cbn_cancel.visible = false
	h2.add_child(cbn_cancel)
	cbn_restart = UI.button(tr("Restart now"), func():
		OS.set_restart_on_exit(true, OS.get_cmdline_args())
		get_tree().quit())
	cbn_restart.visible = false
	h2.add_child(cbn_restart)
	v.add_child(h2)
	var dda := UI.label(tr("Content from Cataclysm: Dark Days Ahead is not supported yet."), 12, UI.DIM)
	v.add_child(dda)
	_cbn_refresh()


func _cbn_refresh() -> void:
	var st: Dictionary = Downloads.status()
	if cbn_status == null:
		return
	var c := str(st.commit)
	var ver: String = (" (%s)" % (c if c.begins_with("v") else c.substr(0, 7))) if c != "" else ""
	if st.where == "":
		cbn_status.text = tr("Not imported. The game is using its own content.")
	elif st.where == "user":
		cbn_status.text = tr("Imported into your mods folder%s.") % ver
	else:
		cbn_status.text = tr("Included with the game%s.") % ver
	if st.where != "" and c != "" and c != Downloads.PINNED_TAG and c != Downloads.PINNED:
		cbn_status.text += " " + tr("This is not the version Outpost 6 is tested with, so some things may not work as expected.")
	cbn_remove.visible = st.where == "user"
	for b in cbn_buttons:
		if b != cbn_remove:
			b.disabled = cbn.busy
	cbn_remove.disabled = cbn.busy


func _cbn_progress(text: String, share: float) -> void:
	cbn_msg.text = text
	cbn_progress.visible = true
	cbn_progress.value = share * 100.0 if share >= 0.0 else 0.0
	cbn_cancel.visible = cbn.busy and cbn.http != null and cbn._thread == null   # (a download can be cancelled; unpacking can't)
	_cbn_refresh()


func _cbn_finished(err: String) -> void:
	cbn_progress.visible = false
	cbn_cancel.visible = false
	cbn_msg.text = err if err != "" else tr("Done! Restart the game to start using Bright Nights' content.") + (("\n" + cbn.warning) if cbn.warning != "" else "")
	cbn_restart.visible = err == ""
	_cbn_refresh()


func _cbn_pick() -> void:
	if cbn_dialog != null:
		cbn_dialog.hide()
		cbn_dialog.queue_free()
	cbn_dialog = FileDialog.new()
	cbn_dialog.access = FileDialog.ACCESS_FILESYSTEM
	cbn_dialog.file_mode = FileDialog.FILE_MODE_OPEN_ANY
	cbn_dialog.filters = PackedStringArray(["*.zip"])
	cbn_dialog.title = tr("Choose your copy of Bright Nights (a folder or a zip)")
	cbn_dialog.min_size = Vector2i(640, 440)
	cbn_dialog.dir_selected.connect(func(p): cbn.install_copy(p))
	cbn_dialog.file_selected.connect(func(p): cbn.install_copy(p))
	var host: Node = self
	if cbn_window != null:
		host = cbn_window
	host.add_child(cbn_dialog)   # (over the import window)
	cbn_dialog.popup_centered()


func _cbn_remove_ask() -> void:
	if confirm != null:
		confirm.hide()
		confirm.queue_free()
	confirm = ConfirmationDialog.new()
	confirm.title = tr("Remove Bright Nights' content?")
	confirm.dialog_text = tr("This deletes Bright Nights' content, tilesets and soundpacks from your user folder. After a restart the game uses its own content again. You can import it again at any time.")
	confirm.dialog_autowrap = true
	confirm.min_size = Vector2i(460, 0)
	confirm.ok_button_text = tr("Remove")
	confirm.confirmed.connect(func():
		Downloads.remove()
		cbn_msg.text = tr("Removed. Restart the game to play without it.")
		cbn_restart.visible = true
		_cbn_refresh())
	var host: Node = self
	if cbn_window != null:
		host = cbn_window
	host.add_child(confirm)
	confirm.popup_centered()


# ------------------------------------------------------------------ tilesets

## A tab with a scrolling list of choices and the folder buttons.
func _list_tab(name: String, kind: String) -> VBoxContainer:
	var v := UI.vbox(8)
	v.name = name
	tabs.add_child(v)
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(sc)
	var lst := UI.vbox(4)
	lst.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(lst)
	var hb := UI.hbox(8)
	_folder_buttons(hb, kind)
	v.add_child(hb)
	return lst


func _tilesets_tab() -> void:
	ts_list = _list_tab(tr("Tilesets"), "tilesets")
	_fill_tilesets()


func _fill_tilesets() -> void:
	UI.clear(ts_list)
	var sets: Dictionary = Content.available_tilesets()
	var group := ButtonGroup.new()
	var cur: String = Content.tileset_name if Content.tileset != null else Settings.tileset
	for k in sets:
		var cb := CheckBox.new()
		cb.button_group = group
		cb.text = (tr("ASCII") if k == "None" else str(sets[k].view)) + _where(sets[k].user)
		cb.button_pressed = k == cur or Content.TILESET_ALIASES.get(cur, "") == k
		cb.tooltip_text = tr("Plain letters and symbols") if k == "None" else ProjectSettings.globalize_path(sets[k].path) if str(sets[k].path).begins_with("res://") or str(sets[k].path).begins_with("user://") else str(sets[k].path)
		var key: String = k
		cb.pressed.connect(func():
			var main = get_tree().root.get_node_or_null("Main")
			if main != null and main.has_method("switch_tileset"):
				main.switch_tileset(key)
			else:
				Settings.tileset = key
				Settings.save())
		ts_list.add_child(cb)


# ------------------------------------------------------------------ soundpacks

func _sounds_tab() -> void:
	snd_list = _list_tab(tr("Soundpacks"), "soundpacks")
	_fill_sounds()


func _fill_sounds() -> void:
	UI.clear(snd_list)
	Sound.scan()
	var group := ButtonGroup.new()
	for name in Sound.pack_names():
		var cb := CheckBox.new()
		cb.button_group = group
		var p: Dictionary = Sound.packs.get(name, {})
		cb.text = tr("No sound") if name == "none" else str(p.get("view", name)) + _where(bool(p.get("user", false)))
		cb.button_pressed = name == Sound.current or (Sound.current == "" and name == Settings.soundpack)
		if p.has("path"):
			cb.tooltip_text = ProjectSettings.globalize_path(p.path) if str(p.path).begins_with("res://") or str(p.path).begins_with("user://") else str(p.path)
		var key: String = name
		cb.pressed.connect(func():
			Settings.soundpack = key
			Settings.save()
			Sound.select(key)
			Sound.ui("menu_move"))
		snd_list.add_child(cb)


# ------------------------------------------------------------------ translations

var tl_list: VBoxContainer
var tl_note: Label


func _translations_tab() -> void:
	var v := UI.vbox(8)
	v.name = tr("Translations")
	tabs.add_child(v)
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(sc)
	tl_list = UI.vbox(6)
	tl_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(tl_list)
	tl_note = UI.label("", 12, UI.DIM)
	tl_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(tl_note)
	var h := UI.hbox(8)
	var b1 := UI.button(tr("Your folder"), func():
		DirAccess.make_dir_recursive_absolute(Lang.USER_DIR)
		OS.shell_open(ProjectSettings.globalize_path(Lang.USER_DIR)))
	b1.tooltip_text = tr("Translations you put here are used without changing the game's own files.")
	h.add_child(b1)
	var b2 := UI.button(tr("Game's folder"), func(): OS.shell_open(_game_lang_dir()))
	b2.tooltip_text = _game_lang_dir()
	h.add_child(b2)
	var b3 := UI.button(tr("How to translate"), func(): OS.shell_open(_game_lang_dir().path_join("README.txt")))
	b3.tooltip_text = tr("Opens the guide to adding and updating translations")
	h.add_child(b3)
	v.add_child(h)
	_fill_translations()


static func _game_lang_dir() -> String:
	if OS.has_feature("editor") or DirAccess.dir_exists_absolute(Lang.DIR):
		var g := ProjectSettings.globalize_path(Lang.DIR)
		if DirAccess.dir_exists_absolute(g) or OS.has_feature("editor"):
			return g
	return OS.get_executable_path().get_base_dir().path_join("lang")


## Where a language folder comes from: the game, the player's folder or a mod.
func _lang_source(dir: String) -> String:
	if dir.begins_with("user://"):
		return tr("your folder")
	for m in Content.load_order():
		if dir.begins_with(str(m.folder)):
			return str(m.get("name", m.get("id", "")))
	return tr("the game")


func _fill_translations() -> void:
	UI.clear(tl_list)
	var langs := Lang.game_languages(Content.load_order().map(func(m): return str(m.folder)))
	var codes: Array = langs.keys()
	codes.sort_custom(func(a, b): return a == Lang.DEFAULT or (b != Lang.DEFAULT and str(langs[a].name) < str(langs[b].name)))
	var group := ButtonGroup.new()
	for c in codes:
		var l: Dictionary = langs[c]
		var cb := CheckBox.new()
		cb.button_group = group
		cb.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		cb.text = "%s  (%s)" % [l.name, c]
		cb.button_pressed = c == Settings.language
		var code: String = c
		cb.pressed.connect(func():
			Settings.language = code
			Settings.save()
			_lang_note())
		tl_list.add_child(cb)
		var srcs: PackedStringArray = []
		for d in l.dirs:
			if not FileAccess.file_exists(str(d).path_join("game.po")):
				continue
			var s := _lang_source(d)
			if not s in srcs:
				srcs.append(s)
		var sub := UI.label("      " + (tr("From %s") % ", ".join(srcs) if not srcs.is_empty() else tr("Built in")), 11, UI.DIM)
		sub.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		tl_list.add_child(sub)
	_lang_note()


func _lang_note() -> void:
	var lines: PackedStringArray = []
	if Settings.language != Lang.code:
		lines.append(tr("The new language is used after a restart."))
	if Settings.language != Lang.DEFAULT:
		var ct := Lang.content_translation(Settings.language, Content.load_order().map(func(m): return str(m.folder)))
		var names: PackedStringArray = []
		for m in Content.load_order():
			if str(m.folder) in ct.missing:
				names.append(str(m.get("name", m.id)))
		if not names.is_empty():
			lines.append(tr("No translation of %s for this language: its text will be in English.") % ", ".join(names))
	tl_note.text = "\n".join(lines)
	tl_note.add_theme_color_override("font_color", Color(1, 0.6, 0.45) if lines.size() > (1 if Settings.language != Lang.code else 0) else UI.DIM)

