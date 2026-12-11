## Screenshots of every screen, for looking over by eye: each menu and its
## tabs, the popups (game menu, guide, settings, log, team orders, saves),
## a survivor's sheet and inventory, an item's details, a vehicle's screens.
## --load=NAME tours a saved game instead (a colony some days in, say one
## bench/play_soak --save=NAME left).
##   xvfb-run -a -s "-screen 0 1600x900x24" godot --path . -- --autostart --test=bench/ui_tour --out=DIR [--pl] [--load=NAME]
extends Node

const SaveGame = preload("res://scripts/game/save_game.gd")

var out := "/tmp/ui_tour"
var n := 0


func shot(name: String) -> void:
	for i in 6:
		await get_tree().process_frame
	n += 1
	var p := out.path_join("%02d_%s.png" % [n, name.to_lower().replace(" ", "_").replace("/", "_")])
	get_viewport().get_texture().get_image().save_png(p)


func tabs(root: Node, name: String) -> void:
	await shot(name)
	if root == null or not is_instance_valid(root):
		return
	for tc in root.find_children("*", "TabContainer", true, false):
		for i in range(1, tc.get_tab_count()):
			if is_instance_valid(tc):
				tc.current_tab = i
				await shot("%s_%s" % [name, tc.get_tab_title(i)])


func run(main) -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.get_slice("=", 1)
	DirAccess.make_dir_recursive_absolute(out)
	if OS.get_cmdline_user_args().has("--pl"):
		Lang.setup("pl", [])
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--load="):
			var err: String = main.load_game(SaveGame.file_for(a.get_slice("=", 1)))
			if err != "":
				push_error("ui_tour: " + err)
			for _f in 5:
				await get_tree().process_frame
	var w = main.world
	var hud = main.hud
	w.horde.next_time = Game.time + 1e9
	Game.paused = true
	await shot("game")
	for m in hud.menu_btns.keys():
		hud.toggle_menu(m)
		await tabs(hud.menu, "menu_" + m)
		hud.close_menus()
	for f in ["open_game_menu", "open_help", "open_settings", "open_log", "open_team_orders"]:
		hud.call(f)
		await tabs(hud.popup, f)
		hud.close_popup()
	hud._open_saves("load")
	await shot("saves")
	hud.close_popup()
	var s0 = w.survivors[0]
	hud.open_survivor_sheet(s0)
	await tabs(hud.popup, "sheet")
	hud.close_popup()
	hud.open_inventory(s0)
	await shot("inventory")
	hud.close_popup()
	if not s0.inventory.is_empty():
		hud.open_inspect(str(s0.inventory[0].id))
		await shot("inspect")
		hud.close_popup()
	var car = w.spawn_vehicle("car", w.map.nearest_passable(w.base_center + Vector2i(0, 9)), 0.0, 0, 100)
	if car != null:
		hud.open_vehicles(car)
		await tabs(hud.menu, "vehicles_car")
		hud.close_menus()
	print("UI TOUR ", out, " ", n)
	get_tree().quit(0)
