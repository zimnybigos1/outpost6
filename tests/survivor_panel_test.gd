## The survivor list: clicks, follow, multi-select, reorder; sheets following
## the selection; task tooltips.
extends "res://tests/lib/test_case.gd"
const TasksMenu = preload("res://scripts/ui/tasks_menu.gd")




func click(hud, s, pressed: bool, ctrl := false, shift := false) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = pressed
	e.ctrl_pressed = ctrl
	e.shift_pressed = shift
	hud._surv_click(s, e)


func tap(hud, s, ctrl := false, shift := false) -> void:
	click(hud, s, true, ctrl, shift)
	click(hud, s, false, ctrl, shift)


func run(main) -> void:
	var w = main.world
	var hud = main.hud
	w.horde.next_time = Game.time + 1e9
	Game.paused = true
	var a = w.survivors[0]
	var b = w.survivors[1]
	var c = w.survivors[2]
	w.camera.position = w.map.center(Vector2i(7, 7))
	var cam0: Vector2 = w.camera.position
	hud._click_n = 0
	tap(hud, b)
	await get_tree().process_frame
	check("one click selects", w.selected == b and w.group_sel == [b])
	check("one click leaves the camera alone", w.camera.position == cam0, w.camera.position)
	tap(hud, b)
	await get_tree().process_frame
	check("two clicks centre the camera", w.camera.position.distance_to(b.position) < 1.0, [w.camera.position, b.position])
	tap(hud, b)
	await get_tree().process_frame
	check("three clicks follow", w.follow == b and Game.controlled == null)
	await get_tree().create_timer(0.6).timeout
	# ctrl and shift
	tap(hud, a)
	await get_tree().create_timer(0.6).timeout
	tap(hud, c, true)
	check("ctrl-click adds to the selection", a in w.group_sel and c in w.group_sel and w.group_sel.size() == 2, w.group_sel.map(func(x): return x.sname))
	tap(hud, a, true)
	check("ctrl-click again removes", not a in w.group_sel and c in w.group_sel, w.group_sel.map(func(x): return x.sname))
	await get_tree().create_timer(0.6).timeout
	tap(hud, a)
	await get_tree().create_timer(0.6).timeout
	tap(hud, c, false, true)
	check("shift-click selects a range", w.group_sel.size() == 3 and b in w.group_sel, w.group_sel.map(func(x): return x.sname))
	# hold to control
	await get_tree().create_timer(0.6).timeout
	click(hud, c, true)
	await get_tree().create_timer(0.7).timeout
	click(hud, c, false)
	check("holding a name takes control", Game.controlled == c)
	Game.set_controlled(null)
	await get_tree().create_timer(0.6).timeout
	tap(hud, c)
	tap(hud, c)
	tap(hud, c)
	check("three clicks follow, without control", w.follow == c and Game.controlled == null)
	Game.paused = false
	for i in 5:
		w._tick(0.1)
		if w.has_method("_camera_tick"):
			w._camera_tick(0.1)
		await get_tree().process_frame
	check("the camera follows", w.camera.position.distance_to(c.position) < w.map.T * 2.0, [w.camera.position, c.position])
	Game.paused = true
	await get_tree().create_timer(0.6).timeout
	tap(hud, a)
	check("a click stops following", w.follow == null)
	# reorder
	var order0: Array = w.survivors.duplicate()
	hud._move_survivor(order0[0], 1)
	check("move down swaps the order", w.survivors[1] == order0[0] and w.survivors[0] == order0[1])
	hud._move_survivor(order0[0], -1)
	check("move up puts it back", w.survivors[0] == order0[0])
	# sheets follow the selection
	w.select(a)
	hud.open_inventory(a)
	await get_tree().process_frame
	w.select(b)
	await get_tree().process_frame
	await get_tree().process_frame
	check("inventory switches to the new survivor", hud._popup_who == b and hud._popup_key == "inventory", [hud._popup_who.sname if hud._popup_who != null else null, hud._popup_key])
	if hud.has_method("open_sheet"):
		hud.open_sheet(b)
		await get_tree().process_frame
		w.select(c)
		await get_tree().process_frame
		await get_tree().process_frame
		check("sheet switches to the new survivor", hud._popup_who == c, hud._popup_who.sname if hud._popup_who != null else null)
	hud.close_popup()
	# task tooltips
	var tip: String = TasksMenu._skills_tip(a, "build")
	check("task tooltip lists skills and levels", tip.length() > 5 and tip.contains(":") or tip.contains("level") or tip.to_lower().contains("construction") or tip.to_lower().contains("fabrication"), tip)
	print("  build tooltip: ", tip.replace("\n", " | "))
	finish()
