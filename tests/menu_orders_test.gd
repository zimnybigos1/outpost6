## Right-click orders that take a while, for the survivor you control (done
## on the spot, as with the interact key: they used to get one step and
## stop) and for the others (walk over and do it): prying a crate, a card
## reader. F with several things to do on a tile: the menu, the wheel, a middle click.
extends "res://tests/lib/test_case.gd"
const Devices = preload("res://scripts/game/devices.gd")


func ticks(w, secs: float, until: Callable = func(): return false) -> void:
	for i in int(secs * 2):
		for k in 15:
			w._tick(1.0 / 30.0)
		if i % 8 == 0:
			await get_tree().process_frame
		if until.call():
			break


func run(main) -> void:
	var w = main.world
	var map = w.map
	var hud = main.hud
	w.horde.next_time = Game.time + 1e9
	for m in w.monsters.duplicate():
		m.hp = 0.0
		m.die()
	var s = w.survivors[0]
	var o = w.survivors[1]
	for sv in [s, o]:
		sv.priorities = {"combat": 0, "build": 0, "craft": 0, "haul": 0}
		sv._cancel_job()
		sv.fatigue = 0.0
		sv.sleeping = false

	# under control, next to a crate, with a crowbar: pried open at once
	var crate: Vector2i = map.nearest_passable(w.base_center + Vector2i(5, 3))
	map.set_furn(crate, "f_crate_c")
	s.position = map.center(map.nearest_passable(crate + Vector2i(1, 0)))
	s.inventory.append({"id": "crowbar", "n": 1})
	Game.set_controlled(s)
	hud.open_context(s, crate)
	var acts: Array = hud._ctx_actions.map(func(a): return a[1])
	check("the crate offers prying", "pry" in acts, acts)
	for k in 6:
		if map.furn_id(crate) == "f_crate_c":
			hud._ctx_do([s, "pry", crate, ""])
	check("under control: pried open from the menu (not left half-done)", map.furn_id(crate) != "f_crate_c", map.furn_id(crate))
	check("…and not left looking busy", not s.working and not s.doing)

	# a card reader: in the menu, and done from it
	var c0: Vector2i = map.nearest_passable(w.base_center + Vector2i(-6, 4))
	var door: Vector2i = c0 + Vector2i(1, 1)
	map.set_ter(c0, "t_card_science")
	map.set_ter(door, "t_door_metal_locked")
	s.position = map.center(map.nearest_passable(c0 + Vector2i(-1, 0)))
	s.inventory.append({"id": "id_science", "n": 1})
	hud.open_context(s, c0)
	acts = hud._ctx_actions.map(func(a): return a[1])
	check("a card reader offers 'Use the card reader'", "cardreader" in acts, acts)
	hud._ctx_do([s, "cardreader", c0, ""])
	check("under control: the card opens the doors at once", map.ter_id(door) == "t_door_metal_o" and not s.has_item("id_science"), map.ter_id(door))
	Game.set_controlled(null)

	# not controlled: walks over and swipes
	map.set_ter(door, "t_door_metal_locked")
	o.position = map.center(map.nearest_passable(w.base_center))
	o.inventory.append({"id": "id_science", "n": 1})
	hud._ctx_do([o, "cardreader", c0, ""])
	await ticks(w, 40.0, func(): return map.ter_id(door) != "t_door_metal_locked")
	check("an order: walks over and uses the card reader", map.ter_id(door) == "t_door_metal_o" and not o.has_item("id_science"), [map.ter_id(door), o.job_text])
	map.set_ter(c0, "t_floor")
	map.set_ter(door, "t_floor")

	# F under control: one thing to do there is just done; several bring the
	# menu up, where the wheel picks and a middle click does it
	Game.set_controlled(s)
	s.position = map.center(map.nearest_passable(w.base_center + Vector2i(8, -6)))
	var spot: Vector2i = s.cell() + Vector2i(1, 0)
	map.set_ter(spot, "t_door_c")
	map.set_furn(spot, "")
	check("F: a door is just opened (no menu)", not hud.interact_menu(s, spot))
	map.set_ter(spot, "t_dirt")
	map.items.erase(map.idx(spot))
	map.add_item(spot, {"id": "rock", "n": 2})
	check("F: one kind of thing is just picked up", not hud.interact_menu(s, spot))
	map.add_item(spot, {"id": "stick", "n": 1})
	check("F: several kinds: the menu", hud.interact_menu(s, spot) and hud._ctx.visible)
	var f0: int = hud._ctx.get_focused_item()
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_DOWN
	wheel.pressed = true
	hud._ctx_wheel(wheel)
	hud._ctx_wheel(wheel)
	var f1: int = hud._ctx.get_focused_item()
	check("…the wheel moves down it", f1 > f0, [f0, f1])
	var mid := InputEventMouseButton.new()
	mid.button_index = MOUSE_BUTTON_MIDDLE
	mid.pressed = true
	var want: String = hud._ctx_actions[hud._ctx.get_item_id(f1)][1]
	hud._ctx_wheel(mid)
	check("…and a middle click does what's picked", want == "pickup_all" and map.items_at(spot).is_empty() and s.has_item("stick"), [want, map.items_at(spot).size()])
	Game.set_controlled(null)
	finish()
