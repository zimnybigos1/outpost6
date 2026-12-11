## Dragging panels by their title (needs a display: run with xvfb-run).
extends "res://tests/lib/test_case.gd"
func mouse(pos: Vector2, button := -1, pressed := false) -> void:
	var e: InputEvent
	if button < 0:
		e = InputEventMouseMotion.new()
		e.relative = pos - get_viewport().get_mouse_position()
	else:
		e = InputEventMouseButton.new()
		e.button_index = button
		e.pressed = pressed
	e.position = pos
	e.global_position = pos
	get_viewport().warp_mouse(pos)
	Input.parse_input_event(e)
	await get_tree().process_frame
	await get_tree().process_frame


func drag(ctrl: Control, by: Vector2) -> void:
	var r := ctrl.get_global_rect()
	var p := r.position + Vector2(24, 12)
	await mouse(p)
	await mouse(p, MOUSE_BUTTON_LEFT, true)
	for i in 5:
		await mouse(p + by * (i + 1) / 5.0)
	await mouse(p + by, MOUSE_BUTTON_LEFT, false)


func run(main) -> void:
	var hud = main.hud
	Game.paused = true
	Settings.ui_sizes.erase("pos:menu:Crafting")
	Settings.ui_sizes.erase("pos:survivors")
	hud.toggle_menu("Crafting")
	for i in 4:
		await get_tree().process_frame
	var r0: Rect2 = hud.menu.get_global_rect()
	await drag(hud.menu, Vector2(120, -60))
	var r1: Rect2 = hud.menu.get_global_rect()
	check("crafting menu moved by its title", (r1.position - r0.position).distance_to(Vector2(120, -60)) < 6.0, [r0.position, r1.position])
	hud.toggle_menu("Crafting")
	hud.toggle_menu("Crafting")
	for i in 4:
		await get_tree().process_frame
	check("the position is remembered", hud.menu.get_global_rect().position.distance_to(r1.position) < 6.0, hud.menu.get_global_rect().position)
	var s0: Vector2 = hud.surv_panel.get_global_rect().position
	await drag(hud.surv_panel, Vector2(200, 100))
	check("survivor list moved", hud.surv_panel.get_global_rect().position.distance_to(s0 + Vector2(200, 100)) < 6.0, [s0, hud.surv_panel.get_global_rect().position])
	await drag(hud.surv_panel, Vector2(-3000, -3000))
	var s2: Rect2 = hud.surv_panel.get_global_rect()
	check("can't be dragged off screen", s2.position.y >= 0.0 and s2.end.x >= 30.0, s2)
	Settings.ui_sizes.erase("pos:menu:Crafting")
	Settings.ui_sizes.erase("pos:survivors")
	Settings.save()
	finish()
