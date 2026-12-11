## Opens every screen of the game, at the base and on a raid: each menu and
## its tabs and lists, the game menu, saves, settings, the guide, the log,
## each survivor's sheet and inventory, item details, the context menu on
## every tile around the base (for one survivor, a group and nobody), a
## vehicle's screens, the credits and mods screens. Checks that none of it
## raises an engine or script error.
extends "res://tests/lib/test_case.gd"

const Locations = preload("res://scripts/game/locations.gd")
const Intro = preload("res://scripts/ui/intro.gd")
const SaveGame = preload("res://scripts/game/save_game.gd")


## Collects the errors raised while the sweep runs.
class Catch extends Logger:
	var errors: Array = []
	var mutex := Mutex.new()

	func _log_error(function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool, error_type: int, _script_backtraces: Array) -> void:
		if error_type == 1:
			return   # (warnings)
		mutex.lock()
		errors.append("%s:%d %s: %s" % [file.get_file(), line, function, rationale if rationale != "" else code])
		mutex.unlock()


var catch := Catch.new()
var where := ""


func frames(n: int = 2) -> void:
	for i in n:
		await get_tree().process_frame


## Each tab of every tab bar in it, and the first entry of every list.
func sweep(root: Node) -> void:
	if root == null or not is_instance_valid(root):
		return
	for tc in root.find_children("*", "TabContainer", true, false):
		for i in tc.get_tab_count():
			if is_instance_valid(tc):
				tc.current_tab = i
				await frames(1)
	if not is_instance_valid(root):
		return
	for il in root.find_children("*", "ItemList", true, false):
		if is_instance_valid(il) and il.item_count > 0:
			il.select(0)
			il.item_selected.emit(0)
			await frames(1)


## Checks the errors since the last call, under a name for the part swept.
func done(part: String) -> void:
	catch.mutex.lock()
	var errs: Array = catch.errors.duplicate()
	catch.errors.clear()
	catch.mutex.unlock()
	check("%s: no errors" % part, errs.is_empty(), errs.slice(0, 6))


func run(main) -> void:
	OS.add_logger(catch)
	var w = main.world
	var hud = main.hud
	w.horde.next_time = Game.time + 1e9
	await frames(5)
	done("starting up")

	# ------------------------------------------------------------ base menus
	for n in hud.menu_btns.keys() + ["Debug"]:
		hud.toggle_menu(n)
		await frames()
		await sweep(hud.menu)
		hud.close_menus()
		await frames()
		done("the %s menu" % n)

	# ------------------------------------------------------------ popups
	for f in ["open_game_menu", "open_help", "open_settings", "open_log", "open_team_orders"]:
		hud.call(f)
		await frames()
		await sweep(hud.popup)
		hud.close_popup()
		await frames()
		done(f)
	for md in ["save", "load"]:
		hud._open_saves(md)
		await frames()
		hud.close_popup()
		done("the %s screen" % md)

	# ------------------------------------------------------------ survivors and items
	for s in w.survivors:
		hud.open_survivor_sheet(s)
		await frames()
		await sweep(hud.popup)
		hud.close_popup()
		hud.open_inventory(s)
		await frames()
		hud.close_popup()
		for it in s.inventory.slice(0, 6) + s.worn.slice(0, 3):
			hud.open_inspect(str(it.id))
			await frames(1)
			hud.close_popup()
	done("survivor sheets, inventories and item details")

	# ------------------------------------------------------------ context menus
	var s0 = w.survivors[0]
	w.select(s0)
	var car = w.spawn_vehicle("car", w.map.nearest_passable(w.base_center + Vector2i(0, 9)), 0.0, 0, 100)
	var cells: Array = []
	for dy in range(-9, 13):
		for dx in range(-12, 13):
			var c: Vector2i = w.base_center + Vector2i(dx, dy)
			if w.map.in_bounds(c):
				cells.append(c)
	for c in cells:
		hud.open_context(s0, c)
		hud.open_context(null, c)
		hud.open_group_context(w.survivors, c)
	await frames()
	if hud._ctx != null:
		hud._ctx.queue_free()
		hud._ctx = null
	done("the context menus on %d tiles (one, nobody, a group)" % cells.size())
	if car != null:
		hud.open_vehicles(car)
		await frames()
		await sweep(hud.menu)
		hud.close_menus()
		done("the Vehicles screen on a car")

	# ------------------------------------------------------------ the title screen's panels
	for path in ["res://scripts/ui/credits_panel.gd", "res://scripts/ui/mod_panel.gd"]:
		var p = load(path).new()
		hud.add_child(p)
		await frames()
		await sweep(p)
		p.queue_free()
		await frames()
		done(path.get_file())

	# ------------------------------------------------------------ on a raid
	var loc := {}
	for l in Locations.candidates():
		if l.kind == "houses":
			loc = l.duplicate(true)
			break
	loc["distance_km"] = 2.0
	var party: Array = [w.survivors[0], w.survivors[1]]
	for sv in party:
		w.detach_survivor(sv)
	main.start_expedition({"loc": loc, "members": party, "kind": "travel"})
	await frames(5)
	var site = main.site_world
	var sh = main.site_hud
	check("a raid started", site != null and sh != null)
	if site != null and sh != null:
		done("starting a raid")
		for n in sh.menu_btns.keys():
			sh.toggle_menu(n)
			await frames()
			await sweep(sh.menu)
			sh.close_menus()
			await frames()
			done("the raid's %s menu" % n)
		for n in sh.site_btns.keys():
			sh._site_action(n)
			await frames()
			await sweep(sh.popup)
			sh.close_popup()
			await frames()
			done("the raid's %s button" % n)
		var r0 = site.survivors[0]
		site.select(r0)
		for dy in range(-8, 9):
			for dx in range(-8, 9):
				var c: Vector2i = r0.cell() + Vector2i(dx, dy)
				if site.map.in_bounds(c):
					sh.open_context(r0, c)
					sh.open_group_context(site.survivors, c)
		await frames()
		done("the raid's context menus")
		for s in site.survivors:
			sh.open_survivor_sheet(s)
			await frames()
			sh.close_popup()
			sh.open_inventory(s)
			await frames()
			sh.close_popup()
		done("survivor screens on a raid")
		for i in 300:
			site._tick(1.0 / 30.0)
		done("a raid running")
		main.end_expedition()
		await frames(5)
		done("coming home")

	# ------------------------------------------------------------ leaving the intro midway
	check("saved for the intro check", main.save_game("sweep intro") == "")
	var path := ""
	for h in SaveGame.list_saves():
		if h.name == "sweep intro":
			path = h.path
	for how in ["loading", "the main menu"]:
		var intro = Intro.new(main.world, main.hud)
		main.root.add_child(intro)
		intro.play.call_deferred()
		await frames(40)
		check("the intro is playing (%s)" % how, main.world.cutscene == intro)
		if how == "loading":
			main.load_game(path)
		else:
			main.show_main_menu()
		await frames(400)
		check("the intro is gone after %s" % how, not is_instance_valid(intro))
		done("%s during the intro" % how)
		if how == "loading":
			check("the loaded game has no cutscene", main.world != null and main.world.cutscene == null)
	if path != "":
		SaveGame.delete(path)
	finish()
