## Settings: Audio, Display and Game tabs. Used by the main menu and the
## in-game menu. `main` switches tilesets (a running game is rebuilt).
extends TabContainer

const Keybinds = preload("res://scripts/core/keybinds.gd")
const UI = preload("res://scripts/ui/ui.gd")
const PixelFilter = preload("res://scripts/core/pixel_filter.gd")
const Difficulty = preload("res://scripts/core/difficulty.gd")
const DifficultyPanel = preload("res://scripts/ui/difficulty_panel.gd")
const BugReport = preload("res://scripts/ui/bug_report.gd")

var main
var on_debug: Callable


func _init(m, debug_cb: Callable = Callable()) -> void:
	main = m
	on_debug = debug_cb


func _ready() -> void:
	custom_minimum_size = Vector2(520, 380)
	_audio()
	_display()
	_game()
	_controls()
	_fit_tabs.call_deferred()


## As big as its biggest tab, so the window doesn't jump about from tab to tab.
func _fit_tabs() -> void:
	var m := custom_minimum_size
	var bar: float = get_tab_bar().get_combined_minimum_size().y
	for c in get_children():
		if c is Control:
			var cs: Vector2 = c.get_combined_minimum_size()
			m.x = maxf(m.x, cs.x)
			m.y = maxf(m.y, cs.y + bar)
	custom_minimum_size = m


func _tab(name: String) -> VBoxContainer:
	var m := MarginContainer.new()
	m.name = name
	for side in ["left", "right", "top", "bottom"]:
		m.add_theme_constant_override("margin_" + side, 10)
	add_child(m)
	var v := UI.vbox(8)
	m.add_child(v)
	return v


## A labelled row; `tip` goes on the label and on everything added to the row.
func _row(v: Control, label: String, tip := "") -> HBoxContainer:
	var h := UI.hbox(8)
	var l := UI.label(label)
	l.custom_minimum_size.x = 130
	h.add_child(l)
	v.add_child(h)
	if tip != "":
		_tip(l, tip)
		h.child_entered_tree.connect(func(c):
			if c is Control and c.tooltip_text == "":
				_tip(c, tip))
	return h


func _tip(c: Control, tip: String) -> void:
	c.tooltip_text = tip
	if c.mouse_filter == Control.MOUSE_FILTER_IGNORE:
		c.mouse_filter = Control.MOUSE_FILTER_PASS


func _slider(h: HBoxContainer, lo: float, hi: float, step: float, val: float, fmt: Callable, cb: Callable) -> HSlider:
	var sl := HSlider.new()
	sl.min_value = lo
	sl.max_value = hi
	sl.step = step
	sl.value = val
	sl.custom_minimum_size.x = 220
	sl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var pl := UI.label(fmt.call(val), 12, UI.DIM)
	pl.custom_minimum_size.x = 48
	sl.value_changed.connect(func(x):
		pl.text = fmt.call(x)
		cb.call(x)
		Settings.save())
	h.add_child(sl)
	h.add_child(pl)
	return sl


func _audio() -> void:
	var v := _tab(tr("Audio"))
	var opt := OptionButton.new()
	for k in Sound.pack_names():
		# (its name as the pack gives it; the key kept beside it)
		opt.add_item(str(Sound.packs.get(k, {}).get("view", k)) if k != "none" else tr("None"))
		opt.set_item_metadata(opt.item_count - 1, k)
		if k == Sound.current or (Sound.current == "" and k == Settings.soundpack):
			opt.selected = opt.item_count - 1
	opt.item_selected.connect(func(i):
		Settings.soundpack = str(opt.get_item_metadata(i))
		Sound.select(Settings.soundpack)
		Sound.start_music()
		Settings.save())
	_row(v, tr("Soundpack"), tr("The set of sounds used in the game. More soundpacks can be installed from Mods in the main menu.")).add_child(opt)
	var pct := func(x): return "%d%%" % int(x * 100.0)
	for e in [[tr("Master"), "master_volume", tr("Overall volume.")], [tr("Effects"), "sfx_volume", tr("Volume of sound effects.")],
			[tr("Ambience"), "ambient_volume", tr("Volume of ambient sounds such as wind and rain.")], [tr("Music"), "music_volume", tr("Volume of the music.")]]:
		_slider(_row(v, e[0], e[2]), 0.0, 1.0, 0.05, Settings.get(e[1]), pct, func(x):
			Settings.set(e[1], x)
			Sound.apply_volumes())


func _display() -> void:
	var v := _tab(tr("Display"))
	var opt := OptionButton.new()
	var sets: Dictionary = Content.available_tilesets()
	var names: Array = sets.keys()
	for k in names:
		opt.add_item(str(sets[k].view))
		if k == Settings.tileset or k == Content.tileset_name:
			opt.selected = opt.item_count - 1
	opt.item_selected.connect(func(i):
		if main != null:
			main.switch_tileset(names[i])
		else:
			Settings.tileset = names[i]
			Settings.save())
	_row(v, tr("Tileset"), tr("The graphics used for the map.")).add_child(opt)
	_slider(_row(v, tr("Night brightness"), tr("How bright the map is at night.")), 0.0, 1.0, 0.05, Settings.night_brightness, func(x): return "%d%%" % int(x * 100.0), func(x):
		Settings.night_brightness = x
		if Game.world != null:
			Game.world._update_daylight()
			Game.world.lighting.mark_dirty())
	_slider(_row(v, tr("Interface size"), tr("Scales all menus and text.")), 0.75, 1.5, 0.05, Settings.ui_scale, func(x): return "%d%%" % int(round(x * 100.0)), func(x):
		Settings.ui_scale = x
		get_tree().root.content_scale_factor = x)
	_slider(_row(v, tr("Text size"), tr("Scales the text only, on top of the interface size.")), 0.75, 1.5, 0.05, Settings.font_scale, func(x): return "%d%%" % int(round(x * 100.0)), func(x):
		var old: float = Settings.font_scale
		if absf(old - x) < 0.001:
			return
		Settings.font_scale = x
		UI.rescale_fonts(get_tree().root, old))
	var hov := CheckBox.new()
	hov.text = tr("Tile info on hover")
	hov.tooltip_text = tr("Shows information about the tile under the mouse cursor.")
	hov.button_pressed = Settings.ui_sizes.get("hover_info", true)
	hov.toggled.connect(func(b):
		Settings.ui_sizes["hover_info"] = b
		Settings.save())
	v.add_child(hov)
	_slider(_row(v, tr("   Hover delay"), tr("How long the cursor must rest on a tile before its information appears.")), 0.1, 2.0, 0.1, float(Settings.ui_sizes.get("hover_delay", 0.6)), func(x): return "%.1f s" % x, func(x):
		Settings.ui_sizes["hover_delay"] = x)
	# how pixel-art tiles are scaled (RetroDays shimmered at most zooms)
	var pf := OptionButton.new()
	var pk: Array = PixelFilter.MODES.keys()
	for k in pk:
		pf.add_item(PixelFilter.MODES[k])
		if k == Settings.pixel_filter:
			pf.selected = pf.item_count - 1
	pf.tooltip_text = tr("How tile graphics are scaled. Smooth modes reduce shimmering when zooming and panning.")
	pf.item_selected.connect(func(i):
		var was: String = Settings.pixel_filter
		Settings.pixel_filter = pk[i]
		Settings.save()
		# (the filtered modes draw from padded sprite sheets: the tileset reloads)
		if main != null and (was == "sharp") != (pk[i] == "sharp"):
			main.switch_tileset(Settings.tileset)
		elif Game.world != null:
			PixelFilter.apply(Game.world))
	_row(v, tr("Pixel scaling")).add_child(pf)
	var pz := CheckBox.new()
	pz.text = tr("Pixel-perfect zoom")
	pz.tooltip_text = tr("Limits zoom to whole multiples of the tile size, keeping pixels sharp.")
	pz.button_pressed = Settings.pixel_zoom
	pz.toggled.connect(func(b):
		Settings.pixel_zoom = b
		Settings.save()
		if Game.world != null:
			Game.world.set_zoom(Game.world.zoom_f))
	v.add_child(pz)
	var ps := CheckBox.new()
	ps.text = tr("Snap view to pixels")
	ps.tooltip_text = tr("Aligns the camera to whole pixels. Reduces lines and shimmering while panning.")
	ps.button_pressed = Settings.pixel_snap
	ps.toggled.connect(func(b):
		Settings.pixel_snap = b
		Settings.save()
		if Game.world != null:
			PixelFilter.apply(Game.world))
	v.add_child(ps)
	var sf := CheckBox.new()
	sf.text = tr("Smooth line of sight")
	sf.tooltip_text = tr("Draws smooth shadows instead of tile-based ones during raids. Visual only.")
	sf.button_pressed = Settings.smooth_fog
	sf.toggled.connect(func(b):
		Settings.smooth_fog = b
		Settings.save()
		if Game.world != null and Game.world.fog != null:
			Game.world.fog.apply_smooth())
	v.add_child(sf)
	var sk := CheckBox.new()
	sk.text = tr("Screen shake when shooting")
	sk.tooltip_text = tr("Shakes the screen slightly when survivors fire guns.")
	sk.button_pressed = Settings.screen_shake
	sk.toggled.connect(func(b):
		Settings.screen_shake = b
		Settings.save())
	v.add_child(sk)
	var ss := CheckBox.new()
	ss.text = tr("Show scenarios in the survivor list")
	ss.tooltip_text = tr("Shows each survivor's starting scenario when hovering over their name.")
	ss.button_pressed = Settings.show_scenarios
	ss.toggled.connect(func(b):
		Settings.show_scenarios = b
		Settings.save()
		Game.survivors_changed.emit())
	v.add_child(ss)
	var sp := CheckBox.new()
	sp.text = tr("Show portraits in the survivor list")
	sp.tooltip_text = tr("Shows each survivor as they look on the map, with their clothing, next to their name.")
	sp.button_pressed = Settings.show_portraits
	sp.toggled.connect(func(b):
		Settings.show_portraits = b
		Settings.save()
		Game.survivors_changed.emit())
	v.add_child(sp)


## The language (any folder in res://lang or an enabled mod's lang/).
func _language_row(v: VBoxContainer) -> void:
	var lr := _row(v, tr("Language"), tr("The language of the game's text. Mods can add more languages."))
	var lo := OptionButton.new()
	var langs := Lang.languages(Content.load_order().map(func(m): return str(m.folder)))
	var codes: Array = langs.keys()
	codes.sort_custom(func(a, b): return a == Lang.DEFAULT or (b != Lang.DEFAULT and str(langs[a].name) < str(langs[b].name)))
	for c in codes:
		lo.add_item(str(langs[c].name))
		lo.set_item_auto_translate_mode(lo.item_count - 1, Node.AUTO_TRANSLATE_MODE_DISABLED)
		if c == Settings.language:
			lo.select(lo.item_count - 1)
	lr.add_child(lo)
	var note := UI.label("", 12, UI.DIM)
	v.add_child(note)
	note.visible = false
	var restart := UI.button(tr("Restart now"), func():
		OS.set_restart_on_exit(true, OS.get_cmdline_args())
		get_tree().quit())
	restart.visible = false
	lr.add_child(restart)
	lo.item_selected.connect(func(i: int):
		Settings.language = codes[i]
		Settings.save()
		var changed: bool = codes[i] != Lang.code
		note.text = tr("The language changes after a restart.")
		note.visible = changed
		restart.visible = changed and Game.world == null)


func _game() -> void:
	var v := _tab(tr("Game"))
	_language_row(v)
	_bug_row(v)
	# difficulty (this game's, or what new games start with)
	var dr := _row(v, tr("Difficulty"), tr("Difficulty settings for the current game.") if Game.world != null else tr("Difficulty settings for new games."))
	var ingame: bool = Game.world != null
	var cur: Dictionary = Game.difficulty if ingame else Difficulty.new_game_default()
	var db := UI.button("", func(): pass)
	var set_text := func(d: Dictionary):
		db.text = "%s%s…" % [tr(Difficulty.name_of(d)), tr(" (locked)") if ingame and Difficulty.value(d, "lock") else ""]
	set_text.call(cur)
	db.pressed.connect(func():
		var win := DifficultyPanel.new("game" if ingame else "default", Game.difficulty if ingame else Difficulty.new_game_default())
		win.done.connect(func(d):
			if d == null:
				return
			if ingame:
				Game.set_difficulty(d, "Changed in game")
			else:
				Difficulty.set_new_game_default(d)
			if is_instance_valid(db):
				set_text.call(d))
		var host: Node = main.root if main != null else get_tree().root
		host.add_child(win))
	dr.add_child(db)
	v.add_child(UI.label(tr("Pause when"), 13, UI.ACCENT))
	var apg := GridContainer.new()
	apg.columns = 2
	for k in Settings.AUTO_PAUSE_NAMES:
		var cb := CheckBox.new()
		cb.text = Settings.AUTO_PAUSE_NAMES[k]
		cb.tooltip_text = Settings.AUTO_PAUSE_TIPS.get(k, "")
		cb.button_pressed = Settings.auto_pause.get(k, false)
		cb.toggled.connect(func(b):
			Settings.auto_pause[k] = b
			Settings.save())
		apg.add_child(cb)
	v.add_child(apg)
	var asr := _row(v, tr("Autosave"), tr("How often the game saves automatically, in real-time minutes."))
	var aso := OptionButton.new()
	for m in Settings.AUTOSAVE_CHOICES:
		aso.add_item(tr("Off") if m == 0 else tr("Every %d min") % m)
	aso.select(max(0, Settings.AUTOSAVE_CHOICES.find(Settings.autosave_min)))
	aso.item_selected.connect(func(i: int):
		Settings.autosave_min = Settings.AUTOSAVE_CHOICES[i]
		Settings.save())
	asr.add_child(aso)
	for sl in [[tr("Autosave slots"), "autosave_slots", tr("Number of autosaves kept. The oldest one is replaced first.")],
			[tr("Quicksave slots"), "quicksave_slots", tr("Number of quicksaves kept. %s to quicksave, %s to load the latest quicksave.") % [Keybinds.key("quicksave"), Keybinds.key("quickload")]]]:
		var r := _row(v, sl[0], sl[2])
		var sb := SpinBox.new()
		sb.min_value = 1
		sb.max_value = 10
		sb.value = int(Settings.get(sl[1]))
		var key: String = sl[1]
		sb.value_changed.connect(func(x):
			Settings.set(key, int(x))
			Settings.save())
		r.add_child(sb)
	var hc_row := _row(v, tr("Horde compression"), tr("Merges monsters into fewer, tougher ones, each with the health and damage of the ones it replaces. Improves performance during large attacks."))
	var _hcs := _slider(hc_row, 1.0, 5.0, 0.5, Settings.horde_compression, func(x): return tr("off") if x <= 1.0 else "%.1fx" % x, func(x):
		Settings.horde_compression = x)
	var dbg := CheckBox.new()
	dbg.text = tr("Debug mode (%s)") % Keybinds.key("debug_mode")
	dbg.tooltip_text = tr("Enables debugging tools.")
	dbg.button_pressed = Settings.debug_mode
	dbg.toggled.connect(func(b):
		if on_debug.is_valid():
			on_debug.call(b)
		else:
			Settings.debug_mode = b
			Settings.save())
	v.add_child(dbg)


# ------------------------------------------------------------ controls
# every key, rebindable (scripts/core/keybinds.gd).

var _capture := ""        # the action waiting for a key
var _capture_slot := 0
var _key_btns := {}       # action -> [Button, Button]
var _kb_note: Label


func _controls() -> void:
	var v := _tab(tr("Controls"))
	_kb_note = UI.label(tr("Click a key to change it, then press the new key. Esc cancels, Delete clears it."), 12, UI.DIM)
	_kb_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_kb_note.custom_minimum_size.x = 480
	v.add_child(_kb_note)
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.custom_minimum_size.y = 260
	v.add_child(sc)
	var box := UI.vbox(3)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(box)
	for g in Keybinds.GROUPS:
		box.add_child(UI.label(tr(g), 14, UI.ACCENT))
		for e in Keybinds.ACTIONS:
			if e[4] != g:
				continue
			var a: String = e[0]
			var h := _row(box, tr(e[1]), tr(e[2]))
			var bs: Array = []
			for slot in Keybinds.SLOTS:
				var b := UI.button("", func(): _start_capture(a, slot))
				b.custom_minimum_size.x = 120
				h.add_child(b)
				bs.append(b)
			var rs := UI.button("↺", func():
				_capture = ""
				Keybinds.set_keys(a, Keybinds.defaults(a))
				Settings.save()
				_refresh_keys())
			rs.tooltip_text = tr("Reset to the default key")
			h.add_child(rs)
			_key_btns[a] = bs
	var bottom := UI.hbox(8)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom.add_child(sp)
	var ra := UI.button(tr("Reset all keys"), func():
		_capture = ""
		Keybinds.reset_all()
		Settings.save()
		_refresh_keys())
	ra.tooltip_text = tr("Sets every key back to its default.")
	bottom.add_child(ra)
	v.add_child(bottom)
	_refresh_keys()


func _refresh_keys() -> void:
	for a in _key_btns:
		var ks: Array = Keybinds.bound(a)
		for slot in Keybinds.SLOTS:
			var b: Button = _key_btns[a][slot]
			var k: int = int(ks[slot]) if slot < ks.size() else 0
			if _capture == a and _capture_slot == slot:
				b.text = tr("Press a key…")
			else:
				b.text = Keybinds.key_name(k) if k != 0 else "—"


func _start_capture(a: String, slot: int) -> void:
	_capture = a
	_capture_slot = slot
	_kb_note.text = tr("Press the new key for %s. Esc cancels, Delete clears it.") % tr(Keybinds.entry(a)[1])
	_refresh_keys()


func _input(ev: InputEvent) -> void:
	if _capture == "" or not (ev is InputEventKey) or not ev.pressed or ev.echo:
		return
	var k: int = ev.physical_keycode if ev.physical_keycode != KEY_NONE else ev.keycode
	if k in [KEY_SHIFT, KEY_CTRL, KEY_ALT, KEY_META]:
		return   # (wait for the key itself)
	get_viewport().set_input_as_handled()
	var a := _capture
	_capture = ""
	var ks: Array = Keybinds.bound(a)
	while ks.size() < Keybinds.SLOTS:
		ks.append(0)
	if k == KEY_ESCAPE:
		_kb_note.text = tr("Click a key to change it, then press the new key. Esc cancels, Delete clears it.")
		_refresh_keys()
		return
	var msg := ""
	if k in [KEY_DELETE, KEY_BACKSPACE]:
		ks[_capture_slot] = 0
	else:
		# a key does one thing: it comes off whatever had it
		var other := Keybinds.used_by(k, a)
		if other != "":
			var oks: Array = Keybinds.bound(other).map(func(x): return 0 if int(x) == k else int(x))
			Keybinds.set_keys(other, oks)
			msg = tr("%s was used for %s; that is now unbound.") % [Keybinds.key_name(k), tr(Keybinds.entry(other)[1])]
		for i in ks.size():
			if int(ks[i]) == k:
				ks[i] = 0
		ks[_capture_slot] = k
	Keybinds.set_keys(a, ks)
	Settings.save()
	_kb_note.text = msg if msg != "" else tr("Click a key to change it, then press the new key. Esc cancels, Delete clears it.")
	_refresh_keys()


## A bug report to paste, and the folder with the full logs.
func _bug_row(v: VBoxContainer) -> void:
	var r := _row(v, tr("Bug report"), tr("Copies a bug report with your system, settings and the latest log lines, ready to paste. The full logs are in the logs folder."))
	var note := UI.label("", 12, UI.DIM)
	var cb := UI.button(tr("Copy report"), func():
		DisplayServer.clipboard_set(BugReport.text())
		note.text = tr("Copied. Add what happened, and attach the newest log file if you can."))
	r.add_child(cb)
	r.add_child(UI.button(tr("Open logs folder"), func():
		DirAccess.make_dir_recursive_absolute(Game.LOG_DIR)
		OS.shell_open(ProjectSettings.globalize_path(Game.LOG_DIR))))
	v.add_child(note)

