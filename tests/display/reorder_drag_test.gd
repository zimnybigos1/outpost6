## Rearranging lists by drag and drop with the mouse (needs a display: run
## with xvfb-run): while a row is dragged it stays in the list, darker, where
## it would land, and the others make room; dropped, the order is kept; let
## go outside the list and it goes back. The survivor list, the crafting
## queue, and a survivor's bionics and mutations (the active ones first).
extends "res://tests/lib/test_case.gd"
const Reorder = preload("res://scripts/ui/reorder.gd")
const Jobs = preload("res://scripts/game/jobs.gd")


func mouse(pos: Vector2, button := -1, pressed := false) -> void:
	var e: InputEvent
	if button < 0:
		e = InputEventMouseMotion.new()
		e.relative = pos - get_viewport().get_mouse_position()
		if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
			e.button_mask = MOUSE_BUTTON_MASK_LEFT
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


func rows(box: Control) -> Array:
	return box.get_children().filter(func(c): return c is Control and c.has_meta(Reorder.KEY))


## Presses on `from`, moves to `to` in steps; `mid` is called (awaited)
## while still held; then lets go there.
func drag(from: Vector2, to: Vector2, mid: Callable = Callable()) -> void:
	await mouse(from)
	await mouse(from, MOUSE_BUTTON_LEFT, true)
	for i in 8:
		await mouse(from.lerp(to, (i + 1) / 8.0))
	if mid.is_valid():
		await mid.call()
	await mouse(to, MOUSE_BUTTON_LEFT, false)


func run(main) -> void:
	var w = main.world
	var hud = main.hud
	Game.paused = true
	for i in 4:
		await get_tree().process_frame
	# the survivor list: the first dragged below the second
	var order0: Array = w.survivors.duplicate()
	var r0: Array = rows(hud.surv_box)
	var p0: Vector2 = r0[0].get_global_rect().position + Vector2(30, 12)
	var p1: Vector2 = r0[1].get_global_rect().get_center() + Vector2(0, 8)
	var seen := {}
	await drag(p0, p1, func():
		var now: Array = rows(hud.surv_box)
		seen["ghost"] = r0[0].modulate.is_equal_approx(Reorder.GHOST)
		seen["moved"] = now.find(r0[0]) == 1
		seen["dragging"] = get_viewport().gui_is_dragging())
	check("dragging a survivor: the row shows where it will go (darker), the next one moves up", seen.get("ghost", false) and seen.get("moved", false) and seen.get("dragging", false), seen)
	check("…dropped: the list takes the new order", w.survivors[0] == order0[1] and w.survivors[1] == order0[0], w.survivors.map(func(x): return x.sname))
	# let go outside the list: back where it was
	r0 = rows(hud.surv_box)
	var before: Array = w.survivors.duplicate()
	seen.clear()
	await drag(r0[0].get_global_rect().position + Vector2(30, 12), Vector2(900, 500), func():
		seen["out"] = rows(hud.surv_box).find(r0[0]))
	check("…let go away from the list: nothing moves", w.survivors == before and rows(hud.surv_box)[0].modulate.is_equal_approx(Color.WHITE), [seen, w.survivors.map(func(x): return x.sname)])

	# the crafting queue
	w.batches.clear()
	for rid in ["wood_beam_from logs", "2x4_from wooden beams", "wood_panel_from wooden beams"]:
		var b = Jobs.Batch.new()
		b.recipe_id = rid
		b.mode = "count"
		b.target = 3
		w.batches.append(b)
	var bs: Array = w.batches.duplicate()
	hud.toggle_menu("Crafting")
	for i in 4:
		await get_tree().process_frame
	var cm = hud.menu
	cm._refresh_queue()
	await get_tree().process_frame
	await get_tree().process_frame
	var q: Array = rows(cm.queue_box)
	check("(the queue has its three batches)", q.size() == 3, q.size())
	if q.size() == 3:
		await drag(q[2].get_global_rect().position + Vector2(40, 8), q[0].get_global_rect().position + Vector2(40, 2))
		check("crafting queue: the last batch dragged to the top", w.batches == [bs[2], bs[0], bs[1]], w.batches.map(func(b): return b.recipe_id))
	hud.toggle_menu("Crafting")
	w.batches.clear()

	# bionics and mutations: the active ones first; dragged, the order is kept
	var s = w.survivors[0]
	var bio := load("res://scripts/game/bionics.gd")
	var picks: Array = []
	for want in [false, true]:
		for id in Content.bionics:
			var act: bool = bio.toggled(id) or bio.is_weapon(id)
			if act == want and bio.not_working(id) == "" and not bio.has_flag(id, "BIONIC_FAULTY") and picks.size() < (2 if not want else 3):
				picks.append(id)
	for id in picks:
		bio.install(s, id)
	hud.open_bionics(s)
	for i in 3:
		await get_tree().process_frame
	var bbox: Control = hud.popup.find_children("Reorder", "", true, false)[0].box
	var shown: Array = rows(bbox).map(func(r): return r.get_meta(Reorder.KEY))
	var first_passive: int = shown.find(picks[0])
	var last_active: int = shown.find(picks[picks.size() - 1])
	check("bionics: the active ones are listed first", last_active >= 0 and first_passive > last_active, [shown, picks])
	var br: Array = rows(bbox)
	await drag(br[br.size() - 1].get_global_rect().position + Vector2(20, 6), br[0].get_global_rect().position + Vector2(20, 2))
	check("…and dragged into another order, which stays", s.ui_order.get("bionics", []).size() == shown.size() and s.ui_order.bionics[0] == shown[shown.size() - 1], s.ui_order)
	hud.open_bionics(s)
	for i in 2:
		await get_tree().process_frame
	bbox = hud.popup.find_children("Reorder", "", true, false)[0].box
	check("…when the window is opened again", rows(bbox)[0].get_meta(Reorder.KEY) == shown[shown.size() - 1])
	hud.close_popup()
	finish()
