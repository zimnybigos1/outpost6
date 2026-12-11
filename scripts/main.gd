## Boot: load CBN content, show character creation, then start the base.
## Command-line options (after "--"): see docs/ARCHITECTURE.md.
extends Node

const Intro = preload("res://scripts/ui/intro.gd")
const Keybinds = preload("res://scripts/core/keybinds.gd")
const UI = preload("res://scripts/ui/ui.gd")
const World = preload("res://scripts/world/world.gd")
const HUD = preload("res://scripts/ui/hud.gd")
const LangTool = preload("res://scripts/core/lang_tool.gd")
const NewGame = preload("res://scripts/ui/new_game.gd")
const SaveGame = preload("res://scripts/game/save_game.gd")
const MainMenu = preload("res://scripts/ui/main_menu.gd")
const Exploration = preload("res://scripts/game/exploration.gd")
const VehicleTrips = preload("res://scripts/vehicles/vehicle_trips.gd")
const Difficulty = preload("res://scripts/core/difficulty.gd")
const Prof = preload("res://scripts/core/prof.gd")

var layer: CanvasLayer
var root: Control
var loading: Control
var bar: ProgressBar
var status: Label
var world = null
var hud = null
var site_world = null
var site_hud = null
var site_group := {}
var new_game = null
var main_menu = null
var args := {}
var frame := 0
## The interface is hidden (the hide_ui key): the game goes on, only the
## map shows. Kept across switching between the base and a raid.
var ui_hidden := false


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	layer = CanvasLayer.new()
	layer.layer = 10
	add_child(layer)
	root = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = UI.make_theme()
	layer.add_child(root)
	get_tree().root.content_scale_factor = Settings.ui_scale
	if args.has("no-cbn"):   # (for testing: Outpost 6's own base content, as without Cataclysm installed; not saved)
		Settings.core_off = Settings.core_off + ["bn"]
	if args.has("mods"):   # (for testing: --mods=a,b turns these mods on as well; not saved)
		Settings.mods = Settings.mods + Array(str(args.mods).split(",", false))
	if args.has("update-lang"):
		# (the language files are for what comes with the game: the mods,
		# Cataclysm's content included, in the player's own folder are left out)
		Content.builtin_only = true
	if args.has("tileset"):   # (for testing: draw with this tileset; not saved)
		Settings.tileset = str(args.tileset)
	# the language (and the enabled mods' translations)
	Lang.setup(str(args.get("lang", Settings.language)), Content.load_order().map(func(m): return str(m.folder)))
	_show_loading()
	Content.progress.connect(_on_progress)
	await get_tree().process_frame
	Game.log_renderer()
	var t_load := Time.get_ticks_msec()
	await Content.load_all()
	Game.dlog("system", "Content loaded in %.1f s: mods %s, tileset %s, soundpack %s, ui scale %.2f" % [(Time.get_ticks_msec() - t_load) / 1000.0,
		str(Settings.mods), Settings.tileset, Settings.soundpack, Settings.ui_scale])
	loading.queue_free()
	if Content.items.is_empty() or Content.terrain.is_empty():
		_show_missing_data()
		return
	if args.has("update-lang"):   # write the English language files, update the others
		var rep: Dictionary = LangTool.update()
		print("[lang] ", JSON.stringify(rep))
		get_tree().quit()
		return
	if args.has("autostart"):
		var ng = NewGame.new()
		if args.has("seed"):
			ng.rng.seed = int(args.seed)
		ng.build_default(int(args.get("survivors", 4)))
		var cfg: Dictionary = ng.config()
		ng.free()
		cfg.tileset = args.get("tileset", Settings.tileset)
		if args.has("difficulty"):   # (--difficulty=Easy|Hard|a profile)
			cfg["difficulty"] = Difficulty.load_profile(str(args.difficulty))
		if args.has("outpost"):   # (--outpost=o6_outpost_alt, or a building's overmap terrain)
			var d: Dictionary = cfg.get("difficulty", {}).duplicate()
			d["outpost"] = str(args.outpost)
			cfg["difficulty"] = d
		if args.has("seed"):
			cfg.seed = int(args.seed)
		start_game(cfg)
	elif args.has("new-game"):
		show_new_game()
	else:
		show_main_menu()
		if Settings.load_on_start != "":
			# back after switching to a save's mods: load it
			var p := Settings.load_on_start
			Settings.load_on_start = ""
			Settings.save()
			var err := load_game(p)
			if err != "" and err != MODS_DIFFER:
				Game.note("other", err, Color(1, 0.6, 0.5))
	if args.has("menu-test"):   # runs res://tests/NAME.gd from the title screen
		_run_test("res://tests/%s.gd" % args["menu-test"])


## The game's data didn't load (an exported game whose data/ folder wasn't
## put next to it): says where it should be, rather than starting empty.
func _show_missing_data() -> void:
	var where: String = OS.get_executable_path().get_base_dir().path_join("data")
	printerr("No game data found. The data folder should be at %s" % where)
	Game.dlog("error", "No game data found (looked in %s)" % str(Content.data_dirs("mods")))
	var cc := CenterContainer.new()
	cc.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(cc)
	var pc := PanelContainer.new()
	cc.add_child(pc)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 12)
	pc.add_child(vb)
	var l := Label.new()
	l.text = tr("The game's data is missing.") + "\n\n" + tr("Put the data folder that came with the game next to the game's program, here:") + "\n" + where
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = 560
	vb.add_child(l)
	var b := Button.new()
	b.text = tr("Quit")
	b.pressed.connect(func(): get_tree().quit())
	vb.add_child(b)


func _show_loading() -> void:
	loading = CenterContainer.new()
	loading.set_anchors_preset(Control.PRESET_FULL_RECT)
	var v := UI.vbox(12)
	var title := UI.label("OUTPOST 6", 40, UI.ACCENT)   # (the game's name: not translated)
	title.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	v.add_child(title)
	status = UI.label(tr("Loading…"), 14, UI.DIM)
	v.add_child(status)
	bar = ProgressBar.new()
	bar.custom_minimum_size = Vector2(420, 14)
	bar.show_percentage = false
	bar.max_value = 1.0
	v.add_child(bar)
	loading.add_child(v)
	root.add_child(loading)


func _on_progress(text: String, f: float) -> void:
	if is_instance_valid(status):
		status.text = text
		bar.value = f


func show_main_menu() -> void:
	if not Game.game_over:
		perma_save(tr("main menu"))
	_teardown()
	Sound.stop_ambient()
	if new_game != null:
		new_game.queue_free()
		new_game = null
	if main_menu != null:
		main_menu.queue_free()
	main_menu = MainMenu.new(self)
	root.add_child(main_menu)


func show_new_game() -> void:
	if main_menu != null:
		main_menu.queue_free()
		main_menu = null
	new_game = NewGame.new()
	new_game.back.connect(show_main_menu)
	new_game.started.connect(start_game)
	root.add_child(new_game)


func start_game(cfg: Dictionary) -> void:
	if new_game != null:
		new_game.queue_free()
		new_game = null
	Content.load_tileset(str(cfg.get("tileset", Settings.tileset)))
	if cfg.has("soundpack"):
		Settings.soundpack = cfg.soundpack
	if Sound.current != Settings.soundpack:
		Sound.select(Settings.soundpack)
	Sound.start_music()
	Game.set_difficulty(cfg.get("difficulty", {}), "New game")
	Game.dlog("game", "New game: seed %s, %d survivors, scenario %s, tileset %s" % [str(cfg.get("seed", "-")), cfg.get("survivors", []).size(), str(cfg.get("scenario", "-")), Content.tileset_name])
	var t0 := Time.get_ticks_msec()
	world = World.new()
	add_child(world)
	world.build(cfg)
	Game.dlog("game", "Base map built in %.1f s (%dx%d tiles, %d vehicles, %d monsters)" % [(Time.get_ticks_msec() - t0) / 1000.0, world.map.w, world.map.h, world.vehicles.size(), world.monsters.size()])
	Game.base_world = world
	Game.start_config = cfg
	if Difficulty.permadeath():
		perma_save(tr("new game"))
	_attach_base_hud()
	# the intro (Difficulty > Rules > Skip the intro)
	if Intro.wanted(args):
		var intro = Intro.new(world, hud)
		root.add_child(intro)
		intro.play.call_deferred()
	if args.has("speed"):
		Game.set_speed(int(args.speed))
	if args.has("debug-combat"):
		Game.debug_combat = true
	if args.has("stress"):
		for i in int(args.stress):
			var c: Vector2i = world.map.nearest_passable(Vector2i(world.map.lw / 2 + (i % 20) - 10, 2 + i / 20))
			world.horde.members.append(world.spawn_monster("mon_zombie", c, true))
		world.horde.active = true
	if args.has("test"):   # --test=path runs res://tests/<path>.gd: run(main) (see tests/README.md)
		_run_test("res://tests/%s.gd" % args.test)


## Starts a test script (an exported game leaves tests/ out: then it just says so).
func _run_test(path: String) -> void:
	if not ResourceLoader.exists(path):
		printerr("No test at %s (an exported game doesn't include tests/)." % path)
		get_tree().quit(1)
		return
	var scr = load(path)
	if scr == null or not scr.can_instantiate():
		printerr("The test %s doesn't load (a script error?)." % path)
		get_tree().quit(1)
		return
	var tt = scr.new()
	add_child(tt)
	tt.run.call_deferred(self)


func _attach_base_hud() -> void:
	hud = HUD.new()
	root.add_child(hud)
	hud.setup(world, self)
	world.hud = hud
	world.expl.arrived.connect(start_expedition)
	world.events.joiner_arrived.connect(hud.show_joiner)


## Saves the running game under `name`. Returns "" or an error message.
var _autosave_t := 0.0
const AUTOSAVE_NAME := "Autosave"


## Saves to the Autosave slot every few minutes of play (Settings → Game).
func _autosave_tick(dt: float) -> void:
	if world != null and world.cutscene != null:
		return   # (not during the intro)
	if Difficulty.permadeath() and not Game.game_over and not (args.has("autostart") and not args.has("autosave-test")):
		# permadeath: its one save, every few minutes whatever the setting
		_autosave_t += 0.0 if Game.paused else dt
		var pe: float = float(args.get("autosave-test", "0")) if args.has("autosave-test") else minf(PERMA_EVERY_MIN, float(Settings.autosave_min) if Settings.autosave_min > 0 else PERMA_EVERY_MIN) * 60.0
		if _autosave_t >= pe:
			_autosave_t = 0.0
			perma_save("autosave")
		return
	if Settings.autosave_min <= 0 or Game.game_over or args.has("autostart") and not args.has("autosave-test"):
		return
	if Game.paused and _autosave_t < Settings.autosave_min * 60.0:
		return   # paused time doesn't count
	_autosave_t += dt
	var every: float = Settings.autosave_min * 60.0
	if args.has("autosave-test"):
		every = float(args.get("autosave-test", "3"))
	if _autosave_t >= every:
		_autosave_t = 0.0
		var slot: String = SaveGame.next_slot(AUTOSAVE_NAME, Settings.autosave_slots)
		var err: String = SaveGame.save(self, slot)
		if err == "":
			Game.note("other", tr("Autosaved (%s).") % slot, Color(0.6, 0.75, 0.6))
		else:
			Game.note("other", tr("Autosave failed: %s") % err, Color(1, 0.6, 0.5))


const QUICKSAVE_NAME := "Quicksave"
const PERMA_EVERY_MIN := 5.0


## Permadeath: the game's one save, written every few minutes,
## when leaving to the menu or quitting, and when the colony falls (then
## it's kept, marked fallen, and can't be loaded to carry on).
func perma_save(why: String) -> void:
	if world == null or not Difficulty.permadeath():
		return
	var nm: String = perma_name()
	var err: String = SaveGame.save(self, nm)
	Game.dlog("save", "Permadeath save (%s) \"%s\"%s" % [why, nm, "" if err == "" else ": FAILED " + err])
	if err == "" and why == "autosave":
		Game.note("other", tr("Saved."), Color(0.6, 0.75, 0.6))


func perma_name() -> String:
	if not Game.start_config.has("perma_save"):
		Game.start_config["perma_save"] = tr("Permadeath %s") % Time.get_datetime_string_from_system(false, true).substr(0, 16).replace(":", "-")
	return str(Game.start_config.perma_save)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		perma_save("quit")


## Quicksave (F5), quickload (F9: in a game run from the Godot editor
## F9 is the editor's Pause, so rebind it there) and hiding the interface (F11) by default:
## Settings > Controls (not while typing: text fields take the keys first).
func _unhandled_key_input(ev: InputEvent) -> void:
	if not (ev is InputEventKey and ev.pressed and not ev.echo):
		return
	if ev.is_action_pressed("hide_ui") and world != null and world.cutscene == null:
		get_viewport().set_input_as_handled()
		ui_hidden = not ui_hidden
		_active_hud().visible = not ui_hidden
		return
	var qs: bool = ev.is_action_pressed("quicksave")
	var ql: bool = ev.is_action_pressed("quickload")
	if (qs or ql) and world != null and Difficulty.permadeath():
		get_viewport().set_input_as_handled()
		Game.note("other", tr("Permadeath: the game saves automatically."), Color(1, 0.8, 0.5))
		return
	if qs and world != null:
		get_viewport().set_input_as_handled()
		if world.cutscene != null:
			return   # (the intro isn't a place to save from)
		if Game.game_over:
			Game.note("combat", tr("Cannot save: the colony has fallen."), Color(1, 0.6, 0.5))
			return
		var err := save_game(SaveGame.next_slot(QUICKSAVE_NAME, Settings.quicksave_slots))
		if err != "":
			Game.note("other", tr("Quicksave failed: %s") % err, Color(1, 0.6, 0.5))
	elif ql:
		get_viewport().set_input_as_handled()
		# the most recent save of any kind: a quicksave, an autosave or one
		# saved by name
		var saves: Array = SaveGame.list_saves()
		var path: String = str(saves[0].path) if not saves.is_empty() else ""
		if path == "":
			Game.note("other", tr("No save found. Press %s to quicksave.") % Keybinds.key("quicksave"), Color(1, 0.8, 0.5))
			return
		var err := load_game(path)
		if err != "" and err != MODS_DIFFER:
			Game.note("other", tr("Quickload failed: %s") % err, Color(1, 0.6, 0.5))


func save_game(name: String) -> String:
	var t0 := Time.get_ticks_msec()
	var err: String = SaveGame.save(self, name)
	if err == "":
		Game.note("other", tr("Game saved: %s.") % name, Color(0.7, 0.9, 0.7))
		Game.dlog("save", "Saved \"%s\" in %d ms" % [name, Time.get_ticks_msec() - t0])
	else:
		Game.dlog("error", "Saving \"%s\" failed: %s" % [name, err])
	return err


## Loads a save file, replacing whatever is running. Returns "" or an error.
## Returned by load_game when the save's mods differ from the loaded ones:
## nothing is loaded yet, a window asks what to do (callers leave it be).
const MODS_DIFFER := "(mods differ)"
var mods_dialog: ConfirmationDialog = null


func load_game(path: String, check_mods: bool = true) -> String:
	var d: Dictionary = SaveGame.load_file(path)
	if d.is_empty() or not d.has("base"):
		Game.dlog("error", "Can't read save %s" % path)
		return tr("The save file cannot be read.")
	if d.get("header", {}).get("permadeath", false) and d.get("header", {}).get("fallen", false):
		return tr("This colony has fallen and cannot be continued.")
	var diff: Dictionary = SaveGame.mod_difference(d.get("header", {}))
	if check_mods and not diff.is_empty():
		Game.dlog("save", "%s was saved with other mods: missing %s, extra %s" % [path, str(diff.missing), str(diff.extra)])
		_ask_about_mods(path, d.header, diff)
		return MODS_DIFFER
	Game.dlog("save", "Loading %s (saved by version %s)" % [path, str(d.get("header", {}).get("version", "?"))])
	var t0 := Time.get_ticks_msec()
	_load_data(d)
	Game.dlog("save", "Loaded in %.1f s: day %d, %d survivors, %d vehicles" % [(Time.get_ticks_msec() - t0) / 1000.0, Game.day(), world.survivors.size(), world.vehicles.size()])
	Game.note("other", tr("Loaded %s.") % str(d.header.get("name", "save")), Color(0.7, 0.9, 0.7))
	return ""


## A save made with other mods: says which, and offers to restart with the
## save's mods (when they're all installed) and load it, to load it anyway,
## or not to.
func _ask_about_mods(path: String, header: Dictionary, diff: Dictionary) -> void:
	if mods_dialog != null:
		mods_dialog.hide()   # (first: a window still open can't have another beside it)
		mods_dialog.queue_free()
	var names := {}
	for m in Content.available_mods():
		names[m.id] = m.name
	var nm := func(ids: Array) -> String: return ", ".join(ids.map(func(id): return str(names.get(id, id))))
	var t := tr("This save was made with a different set of mods from the one you are using now.") + "\n"
	if not diff.missing.is_empty():
		t += "\n" + tr("Used by the save, but not loaded now: %s") % nm.call(diff.missing)
	if not diff.extra.is_empty():
		t += "\n" + tr("Loaded now, but not used by the save: %s") % nm.call(diff.extra)
	t += "\n\n"
	if diff.installable:
		t += tr("You can restart the game with the save's mods, and it will load straight away. If you load it with your current mods, things that came from missing mods are removed.")
	else:
		var have: Array = Content.available_mods().map(func(m): return str(m.id))
		t += tr("Some of the save's mods are not installed: %s. If you load it anyway, things that came from them are removed.") % nm.call(diff.missing.filter(func(id): return not id in have))
	mods_dialog = ConfirmationDialog.new()
	mods_dialog.title = tr("Different mods")
	mods_dialog.dialog_text = t
	mods_dialog.dialog_autowrap = true
	mods_dialog.min_size = Vector2i(520, 0)
	mods_dialog.ok_button_text = tr("Load anyway")
	mods_dialog.cancel_button_text = tr("Cancel")
	mods_dialog.confirmed.connect(func():
		var err := load_game(path, false)
		if err != "":
			Game.note("other", err, Color(1, 0.6, 0.5)))
	if diff.installable:
		var sw := mods_dialog.add_button(tr("Switch mods and load"), true, "switch")
		sw.tooltip_text = tr("Restarts the game with the mods this save uses, then loads it")
		mods_dialog.custom_action.connect(func(a):
			if a == "switch":
				switch_mods_and_load(path, header))
	root.add_child(mods_dialog)
	mods_dialog.popup_centered()


## Restarts with a save's mods and loads it once the game is back.
func switch_mods_and_load(path: String, header: Dictionary) -> void:
	SaveGame.use_mods_of(header)
	Settings.load_on_start = path
	Settings.save()
	Game.dlog("save", "Restarting with mods %s (core off: %s) to load %s" % [str(Settings.mods), str(Settings.core_off), path])
	OS.set_restart_on_exit(true, OS.get_cmdline_args())
	get_tree().quit()


## Switches tileset; a running game is snapshotted and rebuilt with the new tiles.
func switch_tileset(name: String) -> void:
	Game.dlog("settings", "Tileset: %s (pixel scaling %s)" % [name, Settings.pixel_filter])
	Settings.tileset = name
	Settings.save()
	if world == null:
		Content.load_tileset(name)
		return
	var paused := Game.paused
	var spd := Game.speed
	var d: Dictionary = SaveGame.snapshot(self)
	d["header"] = {}
	_load_data(d)
	Game.paused = paused
	Game.speed = spd
	Game.speed_changed.emit()


func _load_data(d: Dictionary) -> void:
	_teardown()
	if new_game != null:
		new_game.queue_free()
		new_game = null
	if main_menu != null:
		main_menu.queue_free()
		main_menu = null
	Content.load_tileset(Settings.tileset)
	if Sound.current != Settings.soundpack:
		Sound.select(Settings.soundpack)
	Sound.start_music()
	SaveGame.restore_game(d)
	world = World.new()
	add_child(world)
	Game.world = world
	Game.base_world = world
	SaveGame.restore_world(world, d.base)
	world.map.prewarm_paths()   # (while loading, not mid-game)
	_attach_base_hud()
	if d.has("site"):
		world.process_mode = Node.PROCESS_MODE_DISABLED
		world.visible = false
		hud.visible = false
		site_world = World.new()
		add_child(site_world)
		Game.world = site_world
		SaveGame.restore_world(site_world, d.site)
		site_world.map.prewarm_paths()
		site_world.known_recipes = world.known_recipes   # (one memory: what the base knows)
		site_world.camera.make_current()
		site_group = d.get("site_group", {})
		site_group["members"] = site_world.survivors.duplicate()
		var sc: Array = site_group.get("start_counts", [])
		site_group.erase("start_counts")
		site_group["start_inv"] = {}
		for i in site_group.members.size():
			site_group.start_inv[site_group.members[i]] = sc[i] if i < sc.size() else {}
		site_hud = HUD.new()
		root.add_child(site_hud)
		site_hud.setup(site_world, self)
		site_world.hud = site_hud
	else:
		world.camera.make_current()
	if d.has("controlled"):
		var cw = site_world if d.controlled[0] == "site" and site_world != null else world
		var ci := int(d.controlled[1])
		if ci >= 0 and ci < cw.survivors.size():
			Game.set_controlled(cw.survivors[ci])
	if not world.events.pending.is_empty():
		hud.show_joiner.call_deferred(world.events.pending)
	Game.paused = true
	Game.speed_changed.emit()
	Game.survivors_changed.emit()


## Frees the running game (base, raid and their HUDs).
func _teardown() -> void:
	Game.controlled = null
	if world != null and world.cutscene != null and is_instance_valid(world.cutscene):
		world.cutscene.abort()
	ui_hidden = false
	if site_hud != null:
		site_hud.queue_free()
		site_hud = null
	if site_world != null:
		site_world.queue_free()
		site_world = null
	site_group = {}
	if hud != null:
		hud.queue_free()
		hud = null
	if world != null:
		world.queue_free()
		world = null
	Game.world = null
	Game.base_world = null


## A party reached its destination: pause the base and switch to exploration mode.
func start_expedition(group: Dictionary) -> void:
	if group.get("loc", {}).is_empty():
		Game.dlog("error", "A party set out for nowhere (no location): it stays home")
		for m in group.get("members", []):
			if typeof(m) == TYPE_OBJECT and is_instance_valid(m) and not m in world.survivors:
				world.attach_survivor(m, world.map.nearest_passable(world.base_center))
		return
	if site_world != null:
		# another party is already on site: let this one wait a little
		group.until = Game.time + 600.0
		world.expl.groups.append(group)
		return
	Game.dlog("raid", "Raid on %s (%s, %.1f km): %s%s" % [str(group.get("loc", {}).get("name", "?")), str(group.get("loc", {}).get("omt", group.get("loc", {}).get("kind", "?"))), float(group.get("loc", {}).get("distance_km", 0.0)),
		", ".join(group.get("members", []).map(func(m): return str(m.get("sname")) if typeof(m) == TYPE_OBJECT and is_instance_valid(m) else str(m))), (tr(" with %d vehicles") % group.get("veh_data", []).size()) if not group.get("veh_data", []).is_empty() else ""])
	Game.set_controlled(null)
	hud.close_menus()
	world.process_mode = Node.PROCESS_MODE_DISABLED
	world.visible = false
	hud.visible = false
	site_group = group
	site_world = World.new()
	add_child(site_world)
	Game.world = site_world
	site_world.known_recipes = world.known_recipes   # (one memory: learned out there, known at home)
	site_world.hold_fire = world.hold_fire   # (the party goes out under the same order)
	var t0 := Time.get_ticks_msec()
	site_world.build_expedition(group.loc, group.members, group.get("veh_data", []))
	Game.dlog("raid", "Site built in %.1f s: %dx%d tiles, %d monsters, %d vehicles, overmap tiles %s" % [(Time.get_ticks_msec() - t0) / 1000.0, site_world.map.w, site_world.map.h,
		site_world.monsters.size(), site_world.vehicles.size(), str(site_world.site.get("omts", []).slice(0, 12))])
	group.erase("veh_data")   # (on the map now)
	site_world.camera.make_current()
	site_hud = HUD.new()
	root.add_child(site_hud)
	site_hud.setup(site_world, self)
	site_world.hud = site_hud
	if Game.speed > 1:
		Game.set_speed(1)


## The party left the location (or died): back to the base, which resumes.
func end_expedition() -> void:
	if site_world == null:
		return
	var elapsed: float = Game.time - float(site_world.site.get("start", Game.time))
	Game.dlog("raid", "Leaving %s after %.1f h: %d alive, %d monsters left, taking %d vehicles%s" % [str(site_world.site.loc.get("name", "?")), elapsed / 3600.0,
		site_world.survivors.filter(func(s): return s.alive).size(), site_world.monsters.filter(func(m): return is_instance_valid(m) and m.alive).size(),
		site_world.vehicles_to_take().size(), (tr(", leaving behind ") + ", ".join(site_world.party_vehicles_left().map(func(v): return v.vname))) if not site_world.party_vehicles_left().is_empty() else ""])
	Game.set_controlled(null)
	# the vehicles they take home (with what's in them)
	var vdatas: Array = []
	for vh in site_world.vehicles_to_take():
		var vd: Dictionary = vh.to_data()
		vd.riders = []
		vd.erase("drag")
		vd.tasks = []
		vdatas.append(vd)
	site_world.pack_allies(vdatas)
	var party: Array = site_world.survivors.duplicate()
	for s in party:
		site_world.detach_survivor(s)
	for vh in site_world.vehicles_to_take_list(vdatas):
		site_world.remove_vehicle(vh)
	site_group["veh_data"] = vdatas
	# (after loading a save the group holds a copy of the place: what's found
	# there goes on the one in the list)
	site_group.loc = world.expl.resolve(site_group.loc)
	site_group.loc.visited = int(site_group.loc.get("visited", 0)) + 1
	site_group.loc["last_visit"] = Game.time
	# remember the place as the party left it (looted, broken, explored);
	# monsters respawn on the next visit. Forgetting the location drops it.
	site_group.loc["memory"] = SaveGame.site_memory(site_world)
	if site_world.site.get("cleared", false):
		site_group.loc["cleared"] = true
	site_hud.queue_free()
	site_world.queue_free()
	site_hud = null
	site_world = null
	Game.world = world
	Game.base_world = world
	world.process_mode = Node.PROCESS_MODE_INHERIT
	world.visible = true
	world.camera.make_current()
	hud.visible = true
	world.expl.shift(elapsed)
	world.events.shift(elapsed)
	world.horde.next_time += elapsed
	if party.is_empty():
		Game.note("events", tr("No one came back from the %s.") % site_group.loc.name, Color(1, 0.35, 0.3))
	elif not site_group.get("chain", []).is_empty():
		_chain_choice(site_group, party)
	else:
		world.expl.start_return(site_group, party)
		Game.note("events", tr("The party heads home from the %s.") % site_group.loc.name, Color(0.7, 0.85, 1.0))
	Game.survivors_changed.emit()


## A raid chain: the party left one place with more on its list. On to one
## of them (a short hop: a quarter of its distance) or home (the whole way
## from here). The game waits for the answer.
func _chain_choice(g: Dictionary, party: Array) -> void:
	var expl = world.expl
	var chain: Array = g.get("chain", []).map(func(l): return expl.resolve(l))
	var was_paused: bool = Game.paused
	Game.paused = true
	Game.speed_changed.emit()
	var done := [false]
	var v: VBoxContainer = hud._open_popup(tr("Where next?"), "chain")
	v.add_child(UI.label(tr("%s left the %s. Remaining locations:") % [", ".join(party.map(func(s): return s.sname.get_slice(" ", 0))), g.loc.name], 13))
	var finish := func(nxt) -> void:
		if done[0]:
			return
		done[0] = true
		Game.paused = was_paused
		Game.speed_changed.emit()
		if nxt == null:
			expl.start_return(g, party)
			Game.note("events", tr("The party heads home from the %s.") % g.loc.name, Color(0.7, 0.85, 1.0))
		else:
			expl.chain_on(g, party, nxt)
		hud.close_popup()
		Game.survivors_changed.emit()
	for l in Exploration.chain_order(chain):
		var trip: Dictionary = VehicleTrips.trip_for(g.get("veh_data", []), float(l.distance_km) * Exploration.CHAIN_MULT, party.size())
		var hrs: float = expl.travel_hours(l, trip, Exploration.CHAIN_MULT, party)
		var b := UI.button(tr("On to the %s: %.1f km from here, %.1f h%s") % [l.name, float(l.distance_km) * Exploration.CHAIN_MULT, hrs, tr(" (driving)") if str(trip.get("mode", "")) == "drive" else ""], finish.bind(l))
		b.tooltip_text = tr("%.1f km away") % float(l.distance_km)
		v.add_child(b)
	var home_trip: Dictionary = VehicleTrips.trip_for(g.get("veh_data", []), float(g.loc.get("distance_km", 0.0)), party.size())
	v.add_child(UI.button(tr("Head home: %.1f km, %.1f h") % [float(g.loc.get("distance_km", 0.0)), expl.travel_hours(g.loc, home_trip, 1.0, party)], finish.bind(null)))
	# closed some other way: home
	v.tree_exiting.connect(func(): finish.call(null))


## The HUD in use: the raid's while a party is out on one, else the base's.
func _active_hud():
	return site_hud if site_hud != null else hud


func restart() -> void:
	_teardown()
	show_new_game()


var _frame_us := 0
var _tick_us0 := 0


func _process(_dt: float) -> void:
	# the profiler's frame boundary (debug mode)
	var now_us := Time.get_ticks_usec()
	if Prof.on and Game.world != null:
		Prof.end_frame(now_us - _frame_us, int(Game.world.tick_usec) - _tick_us0)
	_frame_us = now_us
	if Game.world != null:
		_tick_us0 = int(Game.world.tick_usec)
	if world == null:
		if args.has("shot") and not args.has("autostart") and new_game != null:
			frame += 1
			if frame == int(args.get("shot-frames", "120")):
				get_viewport().get_texture().get_image().save_png(args.shot)
				get_tree().quit()
		return
	frame += 1
	_autosave_tick(_dt)
	if ui_hidden and _active_hud() != null and _active_hud().visible and world.cutscene == null:
		_active_hud().visible = false   # (a new HUD, after a raid starts or ends, or a load)
	if args.has("stress") and frame % 300 == 0:
		print("[perf] frame %d  fps %.0f  zombies %d  process %.2f ms  physics %.2f ms" % [frame, Engine.get_frames_per_second(), world.monsters.size(), Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0])
	if args.has("raid-at") and frame == int(args["raid-at"]) and site_world == null:
		var rng := RandomNumberGenerator.new()
		rng.seed = int(args.get("seed", "1"))
		var found: Array = load("res://scripts/game/locations.gd").scout(rng, 4, world.expl.known_keys)
		world.expl.known.append_array(found)
		var pick: Dictionary = found[0]
		for l in found:
			if l.tiles.size() > pick.tiles.size():
				pick = l
		if args.has("wild"):
			pick = load("res://scripts/world/wild_map.gd").make_location(args.wild, rng)
		world.expl.send_expedition(pick, [world.survivors[0], world.survivors[1], world.survivors[2]])
		world.expl.groups[0].until = Game.time
	if args.has("horde-at") and frame == int(args["horde-at"]):
		world.horde.launch()
	if args.has("shot") and frame == int(args.get("shot-frames", "120")):
		var img := get_viewport().get_texture().get_image()
		img.save_png(args.shot)
		print("[shot] saved ", args.shot)
		get_tree().quit()

