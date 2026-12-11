## Carts that stay light enough to pull, gutter downspouts, and panel layout
## (sizes, columns, tooltips).
## suites: core cbn (the checks marked "if cbn()" are on Cataclysm's own content)
extends "res://tests/lib/test_case.gd"
const Drive = preload("res://tests/cbn/vehicle_driving_test.gd")
const LootPanel = preload("res://scripts/ui/loot_panel.gd")
const V = preload("res://scripts/vehicles/vehicles.gd")




func run(main) -> void:
	var w = main.world
	var map = w.map
	var hud = main.hud
	w.horde.next_time = Game.time + 1e9
	var t26 = Drive.new()

	# ------------------------------------------------------------ zperf parses again
	var zp = load("res://tests/bench/floors_bench.gd")
	check("tests/zperf.gd loads (it had a stray 'sload')", zp != null and zp.can_instantiate())

	# ------------------------------------------------------------ carts stay pullable
	var area: Vector2i = t26.clear_area(w, w.base_center + Vector2i(0, 28), 40, 12)
	var cart = w.spawn_vehicle("shopping_cart", area, 0.0, 0, 0)
	var car = w.spawn_vehicle("car", area + Vector2i(12, 0), 0.0, 0, 50)
	var lp = LootPanel.new(hud)
	check("a cart is something that's only pulled; a car isn't", lp._is_cart(cart) and not lp._is_cart(car))
	var pile: Vector2i = map.nearest_passable(area + Vector2i(0, 3))
	for i in 6:
		map.add_item(pile, {"id": "rock", "n": 100})
	var limit: float = float(V.cfg().get("drag_max_kg", 250.0))
	var got: int = lp._take_to_vehicle("rock", 600, cart, true)
	check("loading a cart stops while it can still be pulled", got > 0 and cart.stats().mass <= limit + 0.01 and cart.draggable(), [got, cart.stats().mass])
	var more: int = lp._take_to_vehicle("rock", 600 - got, cart, true, true)
	if cbn():   # (Cataclysm's own content)
		check("…and only goes over if you say so", more > 0 and cart.stats().mass > limit, [more, cart.stats().mass])
	var got_car: int = lp._take_to_vehicle("rock", 10, car, true)
	check("a car isn't held back by the pulling limit", got_car > 0 or car.stats().cargo_l <= 0.0)
	var src: String = FileAccess.get_file_as_string("res://scripts/ui/loot_panel.gd")
	check("what's left goes in packs, then you're asked about the cart", src.contains("_confirm_heavy(vh, id, rest)") and src.contains("take(id, n - vgot, null, true)"))
	lp.free()
	for vh in [cart, car]:
		w.remove_vehicle(vh)
	map.take(pile, "rock", 9999)

	# ------------------------------------------------------------ gutter downspouts
	var MapData = load("res://scripts/world/map_data.gd")
	var md = MapData.new()
	md.setup(20, 20, map.T, 0, 1)
	md.begin_batch()
	for y in 20:
		for x in 20:
			md.set_ter(md.at(Vector2i(x, y), 0), "t_dirt")
			md.set_ter(md.at(Vector2i(x, y), 1), "t_open_air")
	for y in range(5, 12):
		for x in range(5, 12):
			var edge: bool = x == 5 or x == 11 or y == 5 or y == 11
			md.set_ter(md.at(Vector2i(x, y), 0), "t_wall" if edge else "t_floor")
			md.set_ter(md.at(Vector2i(x, y), 1), "t_flat_roof")
	md.set_ter(md.at(Vector2i(11, 8), 1), "t_gutter_downspout")
	md.end_batch()
	var sc: Vector2i = md.at(Vector2i(11, 8), 1)
	var ground: Vector2i = md.stair_target(sc, -1)
	if cbn():   # (Cataclysm's own content)
		check("a downspout on a roof leads down to the ground beside the wall", ground.x >= 0 and md.level_of(ground) == 0 and md.move_cost(ground) > 0 and md.open_sky(ground), ground)
	if cbn():   # (Cataclysm's own content)
		check("…and back up (both ways)", md.goes_up(ground) and md.goes_down(sc) and md.stair_target(ground, 1) == sc)
	var p: Array = md.path(md.astar_s, md.at(Vector2i(15, 15), 0), md.at(Vector2i(8, 8), 1))
	if cbn():   # (Cataclysm's own content)
		check("people find their way onto the roof by it", p.size() > 0 and md.level_of(p[-1]) == 1, p.size())
	var pm: Array = md.path(md.astar_z, md.at(Vector2i(15, 15), 0), md.at(Vector2i(8, 8), 1))
	check("monsters can't climb it", pm.is_empty() or md.level_of(pm[-1]) == 0, pm.size())
	check("climbing it takes a few seconds", FileAccess.get_file_as_string("res://scripts/actors/actor.gd").contains("SPOUT_CLIMB_S"))
	md.set_ter(sc, "t_flat_roof")
	check("…and it's gone when the spout is", not md.goes_up(ground))

	# ------------------------------------------------------------ the UI sweep
	var tips := 0
	for f in DirAccess.get_files_at("res://scripts/ui"):
		if f.ends_with(".gd"):
			tips += FileAccess.get_file_as_string("res://scripts/ui/" + f).count("tooltip_text =")
	check("fewer tooltips (only where they tell you something)", tips < 140, tips)
	var all_ui := ""
	for f in DirAccess.get_files_at("res://scripts/ui"):
		if f.ends_with(".gd"):
			all_ui += FileAccess.get_file_as_string("res://scripts/ui/" + f)
	var gone := ["\"Hide / show\"", "\"Close (deselect)\"", "\"Click to inspect\"", "\"Drag to resize\"", "\"Sort the list\"", "carried.tooltip_text = \"Include carried\"", "(hover a stat to see what changes it)",
		"(click to edit)", "\"Copy the debug log to the clipboard\"", "The survivor's profession or scenario title."]
	var still: Array = gone.filter(func(g): return all_ui.contains(g))
	check("tooltips and hints that just repeat the obvious are gone", still.is_empty(), still)
	var gs: String = FileAccess.get_file_as_string("res://scripts/ui/guide.gd")
	# (rewritten for the current game, with more pages)
	check("the quick guide is short", gs.length() < 7000, gs.length())
	var D = load("res://scripts/core/difficulty.gd")
	var blank: int = D.OPTIONS.filter(func(o): return str(o.get("tip", "")) == "").size()
	check("(r44) every difficulty option has a tooltip", blank == 0, blank)
	# layouts: lists and columns take the space of a bigger window
	hud.toggle_menu("Crafting")
	await get_tree().process_frame
	var hb: Array = hud.menu.find_children("*", "VBoxContainer", true, false).filter(func(c): return c.custom_minimum_size.x >= 270 and c.size_flags_horizontal & Control.SIZE_EXPAND)
	check("crafting: its columns share a bigger window", hb.size() >= 3, hb.size())
	hud.toggle_menu("Crafting")
	hud.toggle_menu("Building")
	await get_tree().process_frame
	check("building: the list widens too, and what's picked stays up to date", hud.menu.list.size_flags_horizontal & Control.SIZE_EXPAND and hud.menu.has_method("_show"))
	hud.toggle_menu("Building")
	check("storage: the item column takes the spare width, and the list follows the stock", FileAccess.get_file_as_string("res://scripts/ui/storage_menu.gd").contains("_sig_of(gather(carried.button_pressed)) != _stock_sig"))
	check("the loot screen follows what happens while it's open", src.contains("func _process(dt: float)") and src.contains("_rows_sig"))
	hud.toggle_menu("Tasks")
	await get_tree().process_frame
	var rows0: int = hud.menu.grid.get_child_count()
	var newbie = w.add_survivor({"name": "Test Newcomer", "male": true, "stats": {"str": 8, "dex": 8, "int": 8, "per": 8}, "traits": [], "appearance": []})
	Game.survivors_changed.emit()
	await get_tree().process_frame
	await get_tree().process_frame
	check("tasks: a newcomer shows up without reopening it", hud.menu.grid.get_child_count() > rows0, [rows0, hud.menu.grid.get_child_count()])
	hud.toggle_menu("Tasks")
	# an open inventory follows changes
	var s0 = w.survivors[0]
	hud.open_inventory(s0)
	hud._refresh_popup()
	s0.inventory_add({"id": "rock", "n": 3})
	hud._refresh_popup()
	await get_tree().process_frame
	var txt := ""
	for b in hud.popup.find_children("*", "Button", true, false):
		txt += b.text + "|"
	check("an open inventory shows what was just picked up", txt.contains("rock"), txt.substr(0, 200))
	hud.close_popup()
	# the info panel fits what's in it
	w.select(s0)
	hud._refresh_info(true)
	await get_tree().process_frame
	await get_tree().process_frame
	check("the survivor panel grows to fit (nothing cut off)", hud.info.size.y + 2.0 >= minf(hud.info_box.get_combined_minimum_size().y + 18.0, hud.get_viewport_rect().size.y * 0.7), [hud.info.size.y, hud.info_box.get_combined_minimum_size().y])
	# storage medicine forecast
	var Medicine = load("res://scripts/game/medicine.gd")
	var neg := 0
	for id in ["antiseptic", "bandages", "disinfectant", "adhesive_bandages", "alcohol_wipe"]:
		if Content.items.has(id) and Medicine.heal_value(id, 5.0).hp < 0.0:
			neg += 1
	check("the medicine forecast can't go negative (it showed −478 HP)", neg == 0)
	check("a cart's vehicle screen doesn't talk about power it hasn't got", FileAccess.get_file_as_string("res://scripts/ui/vehicles_menu.gd").contains("if bal.make > 0.0 or bal.use > 0.0"))
	if newbie != null and is_instance_valid(newbie):
		newbie.hp = 0.0

	# ------------------------------------------------------------ right-clicking a cart where it's drawn
	var a3: Vector2i = t26.clear_area(w, w.base_center + Vector2i(-20, 28), 8, 8)
	cart = w.spawn_vehicle("shopping_cart", a3, 0.0, 0, 0)
	cart.position += Vector2(map.T * 0.45, map.T * 0.3)
	cart.update_cells()
	var drawn_c: Vector2i = w.vehicle_cell_under(cart.position + Vector2(map.T * 0.3, -map.T * 0.3))
	check("a click on a cart's sprite finds the cart, wherever its tile is", drawn_c.x >= 0 and w.vehicle_at(drawn_c) == cart, [drawn_c, cart.position])
	check("…and a click beside it doesn't", w.vehicle_cell_under(cart.position + Vector2(map.T * 0.9, 0)) == Vector2i(-1, -1) or w.vehicle_at(w.vehicle_cell_under(cart.position + Vector2(map.T * 0.9, 0))) != cart)

	# ------------------------------------------------------------ Attack: everyone selected goes after that one
	var a1 = w.survivors[0]
	var a2 = w.survivors[1]
	var zc: Vector2i = map.nearest_passable(a1.cell() + Vector2i(6, 0))
	var z = w.spawn_monster("mon_zombie", zc, false)
	var z2 = w.spawn_monster("mon_zombie", map.nearest_passable(a1.cell() + Vector2i(2, 0)), false)
	hud.open_group_context([a1, a2], z.cell())
	var ai: int = hud._ctx_actions.map(func(x): return x[1]).find("grp_attack")
	check("right-clicking an enemy with survivors selected: Attack", ai >= 0, hud._ctx_actions.map(func(x): return x[1]))
	if ai >= 0:
		hud._on_ctx(ai)
	check("…both go after that one (not the nearer one)", a1.focus == z and a2.focus == z and a1._pick_target() == z)
	z.hp = 0.0
	z.die()
	check("…and once it's down, they're free again", a1._pick_target() != z and a1.focus == null)
	z2.hp = 0.0
	z2.die()

	finish()
