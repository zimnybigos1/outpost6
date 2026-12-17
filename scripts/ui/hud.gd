## In-game HUD: clock and speed, survivor list, survivor details, the five
## menus, message log, direct-control readout and popups.
extends Control
const Bionics = preload("res://scripts/game/bionics.gd")
const Surgery = preload("res://scripts/game/surgery.gd")
const Mutations = preload("res://scripts/game/mutations.gd")
const Recreation = preload("res://scripts/game/recreation.gd")
const Prof = preload("res://scripts/core/prof.gd")

const Holsters = preload("res://scripts/game/holsters.gd")
const Traits = preload("res://scripts/game/traits.gd")
const Units = preload("res://scripts/core/units.gd")
const Req = preload("res://scripts/core/requirements.gd")
const Butchery = preload("res://scripts/game/butchery.gd")
const Power = preload("res://scripts/game/power.gd")

const Portrait = preload("res://scripts/ui/portrait.gd")
const Reorder = preload("res://scripts/ui/reorder.gd")
const Keybinds = preload("res://scripts/core/keybinds.gd")
const UI = preload("res://scripts/ui/ui.gd")
const SettingsPanel = preload("res://scripts/ui/settings_panel.gd")
const Difficulty = preload("res://scripts/core/difficulty.gd")
const SavePanel = preload("res://scripts/ui/save_panel.gd")
const Guide = preload("res://scripts/ui/guide.gd")
const LootPanel = preload("res://scripts/ui/loot_panel.gd")
const BuildingMenu = preload("res://scripts/ui/building_menu.gd")
const CraftingMenu = preload("res://scripts/ui/crafting_menu.gd")
const VehiclesMenu = preload("res://scripts/ui/vehicles_menu.gd")
const VehicleTrips = preload("res://scripts/vehicles/vehicle_trips.gd")
const VParts = preload("res://scripts/vehicles/vehicles.gd")
const VSys = preload("res://scripts/vehicles/vehicle_systems.gd")
const Bots = preload("res://scripts/game/bots.gd")
const Construction = preload("res://scripts/game/construction.gd")
const OrdersMenu = preload("res://scripts/ui/orders_menu.gd")
const TasksMenu = preload("res://scripts/ui/tasks_menu.gd")
const Survivor = preload("res://scripts/actors/survivor.gd")
const Needs = preload("res://scripts/game/needs.gd")
const ExplorationMenu = preload("res://scripts/ui/exploration_menu.gd")
const StorageMenu = preload("res://scripts/ui/storage_menu.gd")
const DebugMenu = preload("res://scripts/ui/debug_menu.gd")
const ProfilerPanel = preload("res://scripts/ui/profiler_panel.gd")
const Jobs = preload("res://scripts/game/jobs.gd")
const NpcAi = preload("res://scripts/game/npc_ai.gd")
const Armor = preload("res://scripts/game/armor.gd")
const Resizer = preload("res://scripts/ui/resizer.gd")
const Medicine = preload("res://scripts/game/medicine.gd")
const Inspect = preload("res://scripts/ui/inspect.gd")
const Devices = preload("res://scripts/game/devices.gd")
const Fire = preload("res://scripts/game/fire.gd")
const Supplies = preload("res://scripts/game/supplies.gd")
const Gunmods = preload("res://scripts/game/gunmods.gd")
const Throwing = preload("res://scripts/game/throwing.gd")
const TileActions = preload("res://scripts/game/tile_actions.gd")

var world
var main
var clock_label: Label
var attention_label: Label
var weather_label: Label
var status_label: Label
var speed_btns: Array = []
var emergency_btn: Button
var debug_btn: Button
var surv_box: VBoxContainer
var surv_panel: PanelContainer
var surv_scroll: ScrollContainer
var surv_toggle: Button
var surv_resizer: Control
var away_label: Label
var site_btns := {}
var surv_rows := {}
var info: PanelContainer
var info_box: VBoxContainer
var menu_holder: Control
var menu = null
var menu_name := ""
var menu_btns := {}
var log_box: VBoxContainer
var ctrl_panel: PanelContainer
var ctrl_label: Label
var paused_label: Label
var popup: PanelContainer = null
var _popup_key := ""
var _popup_who = null      # the survivor a sheet or inventory popup shows
var _t := 0.0
var _info_t := 0.0


func setup(w, m) -> void:
	world = w
	main = m
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_top()
	_build_left()
	_build_info()
	if world.mode == "expedition":
		_build_bottom_site()
	else:
		_build_bottom()
	_build_log()
	_build_ctrl()
	Game.message.connect(_on_message)
	Game.survivors_changed.connect(_rebuild_survivors)
	Game.control_changed.connect(_on_control_changed)
	Game.speed_changed.connect(_refresh_speed)
	world.selection_changed.connect(func():
		_refresh_info(true)
		_refresh_survivors()
		# an open sheet or inventory follows the selection
		var s = world.selected
		if s != null and is_instance_valid(s) and popup != null and _popup_key in ["sheet", "inventory", "bionics", "mutations"] and _popup_who != s:
			if _popup_key == "sheet":
				open_survivor_sheet(s)
			elif _popup_key == "bionics":
				if s.bionics.is_empty():
					close_popup()
				else:
					open_bionics(s)
			elif _popup_key == "mutations":
				if Mutations.shown(s).is_empty():
					close_popup()
				else:
					open_mutations(s)
			else:
				open_inventory(s))
	_rebuild_survivors()
	_refresh_speed()
	_refresh_info(true)


# ------------------------------------------------------------------ build

func _build_top() -> void:
	var p := UI.panel()
	p.set_anchors_preset(Control.PRESET_TOP_WIDE)
	add_child(p)
	var h := UI.hbox(10)
	p.add_child(h)
	clock_label = UI.label("", 16, UI.ACCENT)
	clock_label.custom_minimum_size.x = 150
	h.add_child(clock_label)
	var b := UI.button(tr("Pause"), func(): Game.toggle_pause())
	speed_btns.append(b)
	h.add_child(b)
	for s in Game.speeds:
		var sb := UI.button("%d×" % s, func(): Game.set_speed(s))
		speed_btns.append(sb)
		h.add_child(sb)
	weather_label = UI.label("", 14)
	weather_label.mouse_filter = Control.MOUSE_FILTER_PASS
	weather_label.custom_minimum_size.x = 320
	weather_label.clip_text = true
	h.add_child(weather_label)
	attention_label = UI.label("", 14)
	attention_label.custom_minimum_size.x = 150
	attention_label.clip_text = true
	attention_label.tooltip_text = tr("Noise attracts more attention to the outpost. Higher attention makes events, both positive and negative, more likely to happen.")
	attention_label.mouse_filter = Control.MOUSE_FILTER_PASS
	h.add_child(attention_label)
	status_label = UI.label("", 14, UI.DIM)
	status_label.mouse_filter = Control.MOUSE_FILTER_PASS
	status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status_label.clip_text = true
	h.add_child(status_label)
	if world.map != null and world.map.has_levels():
		# floors: what's on screen (PageUp / PageDown)
		var up := UI.button("▲", func(): world.set_view_z(world.view_z + 1))
		up.tooltip_text = tr("Floor up (%s)") % Keybinds.key("floor_up")
		h.add_child(up)
		var dn := UI.button("▼", func(): world.set_view_z(world.view_z - 1))
		dn.tooltip_text = tr("Floor down (%s)") % Keybinds.key("floor_down")
		h.add_child(dn)
		floor_btns = [up, dn]
		Game.view_changed.connect(_refresh_floor)
		_refresh_floor()
	emergency_btn = UI.button(tr("Emergency"), func(): world.set_emergency(not world.emergency), true)
	emergency_btn.tooltip_text = tr("All survivors join the fight regardless of their tasks. Ends when the horde is defeated.")
	emergency_btn.visible = world.mode == "base"
	h.add_child(emergency_btn)
	h.add_child(UI.button(tr("Log"), open_log))
	h.add_child(UI.button(tr("Menu"), open_game_menu))
	paused_label = UI.label(tr("Paused").to_upper(), 22, Color(1, 0.85, 0.4))
	paused_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	paused_label.position.y = 56
	paused_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	paused_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	paused_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	paused_label.add_theme_constant_override("outline_size", 6)
	# (its own layer, over every menu and window the HUD opens)
	var top := CanvasLayer.new()
	top.layer = 120
	add_child(top)
	var full := Control.new()
	full.set_anchors_preset(Control.PRESET_FULL_RECT)
	full.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(full)
	full.add_child(paused_label)
	visibility_changed.connect(_refresh_speed)
	# debug mode: frames and world ticks a second, top right under the bar
	perf_label = UI.label("", 12, Color(1, 0.75, 0.55))
	perf_label.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	perf_label.position = Vector2(-250, 44)
	perf_label.size = Vector2(240, 20)
	perf_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	perf_label.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	perf_label.mouse_filter = Control.MOUSE_FILTER_STOP
	perf_label.tooltip_text = tr("Profiler (%s)") % Keybinds.key("profiler")
	perf_label.gui_input.connect(func(e):
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			toggle_profiler())
	perf_label.visible = Settings.debug_mode
	add_child(perf_label)


var floor_btns: Array = []
var perf_label: Label
var _perf_t := 0.0
var _perf_ticks := 0
var _perf_frames := 0
var _perf_us := 0
var _perf_sim := 0.0


func _add_debug_btn(h: Control) -> void:
	debug_btn = UI.button(tr("Debug"), func(): toggle_menu("Debug"), true)
	debug_btn.add_theme_color_override("font_color", Color(1, 0.6, 0.45))
	debug_btn.custom_minimum_size.x = 80
	debug_btn.visible = Settings.debug_mode
	menu_btns["Debug"] = debug_btn
	h.add_child(debug_btn)


static func floor_name(z: int) -> String:
	if z == 0:
		return Lang.t("Ground floor")
	return (Lang.t("Floor %d") % z) if z > 0 else (Lang.t("Basement %d") % -z)


func _refresh_floor() -> void:
	if floor_btns.size() < 2 or not is_instance_valid(floor_btns[0]):
		return
	floor_btns[0].disabled = world.view_z >= world.map.zmax
	floor_btns[1].disabled = world.view_z <= world.map.zmin
	var nm := floor_name(world.view_z)
	floor_btns[0].tooltip_text = (tr("Floor up (%s)") % Keybinds.key("floor_up")) + "\n" + tr("Now: ") + nm
	floor_btns[1].tooltip_text = (tr("Floor down (%s)") % Keybinds.key("floor_down")) + "\n" + tr("Now: ") + nm


func _build_left() -> void:
	surv_panel = UI.panel()
	surv_panel.position = Vector2(8, 56)
	surv_panel.custom_minimum_size = Vector2(244, 120)
	add_child(surv_panel)
	var v := UI.vbox(4)
	surv_panel.add_child(v)
	var head := UI.hbox(4)
	v.add_child(head)
	head.add_child(UI.label(tr("Survivors"), 14, UI.ACCENT))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(sp)
	surv_toggle = UI.button("–", _toggle_survivors)
	head.add_child(surv_toggle)
	surv_scroll = ScrollContainer.new()
	surv_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	surv_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(surv_scroll)
	var inner := UI.vbox(4)
	inner.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	surv_scroll.add_child(inner)
	surv_box = UI.vbox(4)
	surv_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inner.add_child(surv_box)
	away_label = UI.label("", 12, UI.DIM)
	away_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	away_label.custom_minimum_size.x = 200
	inner.add_child(away_label)
	surv_resizer = Resizer.attach(self, surv_panel, "bottom_right", "survivors")
	_movable(surv_panel, surv_panel, "survivors")
	surv_resizer.min_size = Vector2(200, 80)
	if Settings.ui_sizes.get("survivors_hidden", false):
		_toggle_survivors()


func _toggle_survivors() -> void:
	surv_scroll.visible = not surv_scroll.visible
	surv_toggle.text = "–" if surv_scroll.visible else "+"
	if surv_scroll.visible:
		surv_panel.custom_minimum_size = Settings.ui_sizes.get("survivors", Vector2(244, min(64 * world.survivors.size() + 56, 640)))
	else:
		surv_panel.custom_minimum_size = Vector2(surv_panel.custom_minimum_size.x, 0)
	surv_panel.size = Vector2.ZERO
	surv_resizer.set_process(surv_scroll.visible)
	surv_resizer.visible = surv_scroll.visible
	Settings.ui_sizes["survivors_hidden"] = not surv_scroll.visible
	Settings.save()


func _build_info() -> void:
	info = UI.panel()
	info.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	info.offset_left = -330
	info.offset_right = -8
	info.offset_top = 56
	info.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	add_child(info)
	var sc := ScrollContainer.new()
	sc.custom_minimum_size = Vector2(310, 200)
	info.custom_minimum_size = Vector2(326, 300)
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	info.add_child(sc)
	Resizer.attach(self, info, "bottom_left", "info")
	_movable(info, info, "info")
	info_box = UI.vbox(3)
	info_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(info_box)


func _build_bottom() -> void:
	var p := UI.panel()
	p.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	p.offset_left = 8
	p.offset_top = -50
	p.offset_bottom = -6
	p.grow_vertical = Control.GROW_DIRECTION_BEGIN
	add_child(p)
	var h := UI.hbox(6)
	p.add_child(h)
	for n in ["Building", "Crafting", "Orders", "Tasks", "Storage", "Vehicles", "Exploration"]:   # tr
		var b := UI.button(n, func(): toggle_menu(n), true)
		b.custom_minimum_size.x = 110
		menu_btns[n] = b
		h.add_child(b)
	_add_debug_btn(h)
	menu_holder = VBoxContainer.new()
	menu_holder.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	menu_holder.offset_left = 8
	menu_holder.offset_top = -56
	menu_holder.offset_bottom = -56
	menu_holder.grow_vertical = Control.GROW_DIRECTION_BEGIN
	menu_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(menu_holder)


func _build_log() -> void:
	log_box = UI.vbox(2)
	log_box.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	log_box.offset_right = -12
	log_box.offset_bottom = -12
	log_box.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	log_box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	log_box.custom_minimum_size.x = 470
	log_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	log_box.alignment = BoxContainer.ALIGNMENT_END
	add_child(log_box)


func _build_ctrl() -> void:
	ctrl_panel = UI.panel()
	ctrl_panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	ctrl_panel.offset_bottom = -58
	ctrl_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	ctrl_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	ctrl_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(ctrl_panel)
	ctrl_label = UI.label("", 14)
	ctrl_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ctrl_panel.add_child(ctrl_label)
	ctrl_panel.visible = false


# ---------------------------------------------------------------- menus

func toggle_menu(n: String) -> void:
	var was := menu_name
	close_menus()
	if was == n:
		return
	match n:
		"Building":
			menu = BuildingMenu.new(world, self)
		"Crafting":
			menu = CraftingMenu.new(world, self)
		"Orders":
			menu = OrdersMenu.new(world, self)
		"Storage":
			menu = StorageMenu.new(world, self)
		"Debug":
			menu = DebugMenu.new(world, self)
		"Tasks":
			menu = TasksMenu.new(world, self)
		"Exploration":
			menu = ExplorationMenu.new(world, self)
		"Vehicles":
			menu = VehiclesMenu.new(world, self)
	menu_name = n
	menu_holder.add_child(menu)
	Resizer.attach(self, menu, "top_right", "menu:" + n)
	_movable(menu, menu_holder, "menu:" + n)
	for k in menu_btns:
		menu_btns[k].set_pressed_no_signal(k == n)


## Opens the Vehicles screen on this vehicle.
func open_vehicles(vh) -> void:
	if menu_name != "Vehicles":
		toggle_menu("Vehicles")
	if menu != null and menu.has_method("pick"):
		menu.pick.call_deferred(vh)


## Opens the crafting menu with this text in its search bar.
func open_crafting_search(text: String) -> void:
	if menu_name != "Crafting":
		toggle_menu("Crafting")
	if menu != null and menu.has_method("set_search"):
		menu.set_search.call_deferred(text)


## Returns true if something was closed.
func close_menus() -> bool:
	var had := menu != null or popup != null or (inspect_panel != null and is_instance_valid(inspect_panel))
	if inspect_panel != null and is_instance_valid(inspect_panel):
		inspect_panel.queue_free()
		inspect_panel = null
	if menu != null:
		menu.queue_free()
		menu = null
	menu_name = ""
	for k in menu_btns:
		menu_btns[k].set_pressed_no_signal(false)
	if world.tool.mode != "select":
		world.set_tool({"mode": "select"})
	close_popup()
	return had


func on_tool_cancelled() -> void:
	if menu != null and menu.has_method("on_tool_cancelled"):
		menu.on_tool_cancelled()


# ------------------------------------------------------------- survivors

func _rebuild_survivors() -> void:
	UI.clear(surv_box)
	surv_rows.clear()
	var ro = Reorder.attach(surv_box, func(_s, order: Array): _survivors_reordered(order), func(_s):
		_press_t = -1.0   # (a drag, not a hold: no taking control)
		_press_id += 1)
	for idx in world.survivors.size():
		var s = world.survivors[idx]
		var p := PanelContainer.new()
		var sb := StyleBoxFlat.new()
		sb.bg_color = UI.BG2
		sb.set_content_margin_all(4)
		sb.set_border_width_all(0)
		sb.border_color = Color(0.6, 0.85, 1.0)
		p.add_theme_stylebox_override("panel", sb)
		var v := UI.vbox(1)
		p.add_child(v)
		var h := UI.hbox(4)
		# the name button: the name, and the profession under it in small
		# type (if shown); drag it to move them in the list
		var nb := Button.new()
		nb.text = ""
		nb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		nb.clip_contents = true
		nb.tooltip_text = tr("Double-click: Go to\nTriple-click: Follow\nHold: Take control\nCtrl/Shift: Add to selection\nDrag: Reorder") + (("\n" + s.description) if Settings.show_scenarios and s.description != "" else "")
		nb.gui_input.connect(func(ev): _surv_click(s, ev))
		var nh := UI.hbox(6)
		nh.mouse_filter = Control.MOUSE_FILTER_IGNORE
		nh.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		nh.offset_left = 4 if Settings.show_portraits else 8
		nh.offset_right = -4
		var por: Control = null
		if Settings.show_portraits:
			por = Portrait.make(s, 32.0)
			por.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			nh.add_child(por)
		var nv := UI.vbox(0)
		nv.mouse_filter = Control.MOUSE_FILTER_IGNORE
		nv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		nv.alignment = BoxContainer.ALIGNMENT_CENTER
		nh.add_child(nv)
		var nl := UI.label(s.sname, 14)
		nl.clip_text = true
		nl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		nv.add_child(nl)
		var two: bool = Settings.show_scenarios and s.profession != ""
		if two:
			var pl := UI.label(s.profession, 10, UI.DIM)
			pl.clip_text = true
			pl.mouse_filter = Control.MOUSE_FILTER_IGNORE
			nv.add_child(pl)
		nb.add_child(nh)
		nb.custom_minimum_size.y = 40 if two or por != null else 28
		h.add_child(nb)
		h.add_child(UI.button(tr("Control"), func(): Game.set_controlled(null if Game.controlled == s else s)))
		v.add_child(h)
		var hp := ProgressBar.new()
		hp.custom_minimum_size = Vector2(150, 6)
		hp.show_percentage = false
		hp.max_value = s.max_hp
		v.add_child(hp)
		var job := UI.label("", 11, UI.DIM)
		job.clip_text = true
		job.custom_minimum_size.x = 150
		v.add_child(job)
		surv_box.add_child(p)
		ro.add_row(p, s, nb)
		surv_rows[s] = {"hp": hp, "job": job, "name": nl, "style": sb, "portrait": por}
	# until the player resizes it, the list is as tall as its contents
	if not Settings.ui_sizes.has("survivors") and surv_scroll != null and surv_scroll.visible:
		surv_panel.custom_minimum_size = Vector2(244 + (36 if Settings.show_portraits else 0), min((78 if Settings.show_scenarios or Settings.show_portraits else 64) * world.survivors.size() + 56, 640))
	if menu_name == "Tasks" and menu != null:
		menu.rebuild()


func _refresh_survivors() -> void:
	for s in surv_rows:
		if not is_instance_valid(s):
			continue
		var r: Dictionary = surv_rows[s]
		r.hp.value = s.hp
		r.job.text = s.job_text
		if r.get("portrait") != null:
			r.portrait.refresh()
		if world.map != null and world.map.has_levels() and s.world == world:
			var z: int = world.level_of(s)
			if z != 0 and z != world.map.NO_Z:
				r.job.text = "[%s] %s" % [("F%d" % z) if z > 0 else ("B%d" % -z), s.job_text]
		r.name.add_theme_color_override("font_color", Color(0.6, 0.85, 1.0) if s.controlled else UI.TEXT)
		var sel: bool = s in world.group_sel
		r.style.set_border_width_all(2 if sel else 0)
		r.style.bg_color = Color(0.16, 0.22, 0.27) if sel else (Color(0.2, 0.19, 0.12) if world.follow == s else UI.BG2)


# --- survivor list clicks: 1 select, 2 show, 3 control, hold to follow;
# Ctrl adds/removes, Shift selects a range.
var _click_s = null
var _click_n := 0
var _click_t := 0.0
var _press_t := -1.0
var _press_s = null
var _anchor_s = null


var _press_id := 0


func _surv_click(s, ev: InputEvent) -> void:
	if not (ev is InputEventMouseButton) or ev.button_index != MOUSE_BUTTON_LEFT:
		return
	var now := Time.get_ticks_msec() / 1000.0
	if ev.pressed:
		_press_t = now
		_press_s = s
		_press_id += 1
		var pid := _press_id
		get_tree().create_timer(0.5, true, false, true).timeout.connect(func():
			if _press_s == s and _press_t >= 0.0 and _press_id == pid:
				_press_t = -1.0
				_click_n = 0
				world.follow = null
				Game.set_controlled(s))
		return
	if _press_t < 0.0:
		return   # the hold already took control
	_press_t = -1.0
	if ev.ctrl_pressed or ev.meta_pressed:
		var g: Array = world.group_sel.duplicate()
		if s in g:
			g.erase(s)
		else:
			g.append(s)
		world.select_group(g)
		_anchor_s = s
		_click_n = 0
		return
	if ev.shift_pressed and _anchor_s != null and _anchor_s in world.survivors:
		var a: int = world.survivors.find(_anchor_s)
		var b: int = world.survivors.find(s)
		world.select_group(world.survivors.slice(min(a, b), max(a, b) + 1))
		_click_n = 0
		return
	_click_n = _click_n + 1 if _click_s == s and now - _click_t < 0.45 else 1
	_click_s = s
	_click_t = now
	match _click_n:
		1:
			world.select(s)
			_anchor_s = s
			world.follow = null
		2:
			world.camera.position = s.position
		_:
			world.select(s)
			world.follow = s
			Game.note("other", tr("Following %s.") % s.sname, Color(0.7, 0.8, 0.9))
			_click_n = 0


## A survivor dragged (by their name) to another place in the list.
func _survivors_reordered(order: Array) -> void:
	var now: Array = order.filter(func(x): return x in world.survivors)
	for x in world.survivors:
		if not x in now:
			now.append(x)
	world.survivors.assign(now)
	world.renumber_survivors()
	_rebuild_survivors()
	Game.survivors_changed.emit()


func _move_survivor(s, d: int) -> void:
	var i: int = world.survivors.find(s)
	var j := clampi(i + d, 0, world.survivors.size() - 1)
	if i < 0 or i == j:
		return
	world.survivors.remove_at(i)
	world.survivors.insert(j, s)
	world.renumber_survivors()
	_rebuild_survivors()
	Game.survivors_changed.emit()


func _refresh_info(force: bool = false) -> void:
	var s = world.selected
	info.visible = s != null and is_instance_valid(s)
	if not info.visible:
		return
	if not force and popup != null:
		return
	UI.clear(info_box)
	var arch: String = s.profession
	if world.group_sel.size() > 1:
		var gl := UI.label(tr("%d selected") % world.group_sel.size(), 12, Color(0.6, 0.85, 1.0))
		gl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		gl.custom_minimum_size.x = 300
		info_box.add_child(gl)
	var top := UI.hbox(4)
	var nm := UI.label(s.sname, 17, UI.ACCENT)
	nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(nm)
	var xb := UI.button("×", func(): world.select(null))
	xb.flat = true
	xb.add_theme_font_size_override("font_size", UI.fs(20))
	xb.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	top.add_child(xb)
	info_box.add_child(top)
	info_box.add_child(UI.label(tr("%s   HP %d / %d") % [arch, int(s.hp), int(s.max_hp)], 13, UI.DIM))
	info_box.add_child(UI.label(s.job_text, 13))
	var h := UI.hbox(4)
	if s.controlled:
		h.add_child(UI.button(tr("Release control"), func(): Game.set_controlled(null)))
	else:
		h.add_child(UI.button(tr("Take control"), func(): Game.set_controlled(s)))
	h.add_child(UI.button(tr("Items"), func(): open_inventory(s)))
	h.add_child(UI.button(tr("Details"), func(): open_survivor_sheet(s)))
	info_box.add_child(h)
	# bionics, mutations: a window each, for those who have any
	var mshown: Array = Mutations.shown(s)
	if not s.bionics.is_empty() or not mshown.is_empty():
		var h2 := UI.hbox(4)
		if not s.bionics.is_empty():
			h2.add_child(UI.button(tr("Bionics"), func(): open_bionics(s)))
		if not mshown.is_empty():
			h2.add_child(UI.button(tr("Mutations"), func(): open_mutations(s)))
		info_box.add_child(h2)
	var stl := UI.label(tr("STR %d   DEX %d   INT %d   PER %d") % [s.st, s.dx, s.iq, s.pe], 13, UI.TEXT if s.stat_mods.values().min() >= 0 else Color(1, 0.6, 0.5))
	stl.tooltip_text = "\n\n".join([_stat_tip(s, "str"), _stat_tip(s, "dex"), _stat_tip(s, "int"), _stat_tip(s, "per")])
	stl.mouse_filter = Control.MOUSE_FILTER_PASS
	info_box.add_child(stl)
	if not s.traits.is_empty():
		info_box.add_child(_traits_flow(s, 300))
	info_box.add_child(UI.label(tr("Needs"), 13, UI.ACCENT))
	var cfgn: Dictionary = Content.balance().get("needs", {})
	info_box.add_child(_need_bar(tr("Food"), Needs.level_text("food", Needs.hunger_level(s)), 1.0 - s.kcal_deficit / float(cfgn.get("starving", 4000))))
	info_box.add_child(_need_bar(tr("Water"), Needs.level_text("water", Needs.thirst_level(s)), 1.0 - s.thirst / float(cfgn.get("dehydrated", 500))))
	info_box.add_child(_need_bar(tr("Rest"), (tr("Asleep · ") if s.sleeping else "") + Needs.level_text("rest", Needs.fatigue_level(s)), 1.0 - s.fatigue / float(cfgn.get("exhausted", 350))))
	info_box.add_child(_need_bar(tr("Warmth"), tr("Feels like %d°C") % int(round(s.feels_like)), clamp((s.feels_like + 5.0) / 25.0, 0.0, 1.0)))
	var eff: PackedStringArray = []
	for id in s.effects:
		eff.append(Content.effect_name(id, int(s.effects[id].i)))
	var el := UI.label(tr("Health: ") + (", ".join(eff) if eff.size() > 0 else tr("Healthy")), 12, UI.TEXT if eff.is_empty() else Color(1, 0.7, 0.5))
	el.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	el.custom_minimum_size.x = 290
	info_box.add_child(el)
	info_box.add_child(UI.label(tr("Morale %+d") % s.morale, 12, Color(0.6, 1, 0.6) if s.morale >= 0 else Color(1, 0.6, 0.5)))
	var w: Dictionary = s.wielded()
	var wtxt := tr("Unarmed")
	if not w.is_empty():
		wtxt = Content.item_name(w.id)
		if w.has("bionic"):
			wtxt += (tr("  (%d shots)") % int(w.get("loaded", 0))) if Gunmods.is_gun(w) else ""
		elif Gunmods.is_gun(w):
			wtxt += tr("  (%d loaded, %d spare; %s)") % [int(w.loaded), s.ammo_carried(), Gunmods.mode_label(s.gun_mode())]
	info_box.add_child(UI.label(tr("Wielding: ") + wtxt, 12))
	_fit_info.call_deferred()


## The panel grows to show everything in it (up to most of the
## screen's height) instead of cutting off the last lines.
func _fit_info() -> void:
	if info == null or not is_instance_valid(info_box):
		return
	var need: float = info_box.get_combined_minimum_size().y + 18.0
	var cap: float = get_viewport_rect().size.y * 0.7
	var want: float = minf(need, cap)
	if info.size.y < want - 1.0:
		info.custom_minimum_size.y = want


## Their traits as small coloured names, each with what it does as a tooltip.
func _traits_flow(s, width: int) -> Control:
	var flow := HFlowContainer.new()
	flow.custom_minimum_size.x = width
	flow.add_theme_constant_override("h_separation", 8)
	var muts: Array = Mutations.shown(s)
	for t in s.traits:
		if muts.has(t):
			continue   # (in their Mutations window)
		var p: int = Traits.points(t)
		var l := UI.label(Traits.name_of(t), 12, Color(0.6, 0.95, 0.6) if p > 0 else (Color(1, 0.62, 0.5) if p < 0 else UI.TEXT))
		l.tooltip_text = "%s (%+d)\n%s\n\n%s" % [Traits.name_of(t), p, Traits.description(t), Traits.effect_text(t)]
		l.mouse_filter = Control.MOUSE_FILTER_PASS
		flow.add_child(l)
	return flow


const STAT_LONG := {"str": "Strength", "dex": "Dexterity", "int": "Intelligence", "per": "Perception"}   # tr
# tr-begin
const STAT_USE := {
	"str": "Affects melee damage, carrying capacity, health and bashing.",
	"dex": "Affects speed, dodging, attack speed, aiming and reloading.",
	"int": "Affects learning speed, crafting, reading and first aid.",
	"per": "Affects aiming and spotting.",
}
# tr-end


## What makes up a stat right now: base, then every change and its reason.
func _stat_tip(s, k: String) -> String:
	var base: int = int(s.base_stats.get(k, 8))
	var lines: PackedStringArray = [tr("%s %d  (base %d)") % [tr(STAT_LONG[k]), int({"str": s.st, "dex": s.dx, "int": s.iq, "per": s.pe}[k]), base]]
	for e in s.stat_why.get(k, []):
		lines.append("  %+d  %s" % [int(e[1]), e[0]])
	if s.stat_why.get(k, []).is_empty():
		lines.append(tr("  No modifiers"))
	lines.append(tr(STAT_USE[k]))
	return "\n".join(lines)


func _speed_tip(s) -> String:
	var lines: PackedStringArray = [tr("Speed %d  (base 100)") % int(s.speed)]
	for e in s.stat_why.get("speed", []):
		lines.append("  %s  %s" % [str(e[1]), e[0]])
	if s.stat_why.get("speed", []).is_empty():
		lines.append(tr("  No modifiers"))
	return "\n".join(lines)


func _dodge_tip(s) -> String:
	var lines: PackedStringArray = [tr("Dodge %.1f") % s.dodge_level()]
	lines.append(tr("  %+.1f  dodge skill") % s.skill("dodge"))
	if s.dx != 8:
		lines.append(tr("  %+.1f  dexterity %d") % [(s.dx - 8) / 4.0, s.dx])
	if s.enc("Torso") > 0.0:
		lines.append(tr("  %+.1f  torso encumbrance %d") % [-s.enc("Torso") / 10.0, int(s.enc("Torso"))])
	if Traits.dodge_bonus(s) != 0.0:
		lines.append(tr("  %+.1f  traits") % Traits.dodge_bonus(s))
	return "\n".join(lines)


func _carry_tip(s) -> String:
	var b: Dictionary = Content.balance()
	var lines: PackedStringArray = [tr("Carrying %.1f of %.0f kg") % [s.carried_weight_total_g() / 1000.0, s.carry_capacity_g() / 1000.0]]
	lines.append(tr("  %.0f kg  base") % float(b.get("carry_base_kg", 6)))
	lines.append(tr("  %+.0f kg  strength %d") % [float(b.get("carry_per_str_kg", 4)) * s.st, s.st])
	if Traits.carry_mult(s) != 1.0:
		lines.append(tr("  ×%.2f  traits") % Traits.carry_mult(s))
	lines.append(tr("Carrying more than the limit slows survivors down."))
	return "\n".join(lines)


func _volume_tip(s) -> String:
	var lines: PackedStringArray = [tr("Volume %.1f of %.1f L") % [s.carried_volume_ml() / 1000.0, s.volume_capacity_ml() / 1000.0]]
	lines.append(tr("  %.1f L  hands and pockets") % float(Content.balance().get("exploration", {}).get("base_volume_l", 3.0)))
	for it in s.worn:
		var v: float = Units.volume_ml(Content.item(it.id).get("storage", 0))
		if v > 0.0:
			lines.append("  %+.1f L  %s" % [v / 1000.0, Content.item_name(it.id)])
	if Traits.volume_mult(s) != 1.0:
		lines.append(tr("  ×%.2f  traits") % Traits.volume_mult(s))
	lines.append(tr("Items in holsters and sheaths do not count."))
	return "\n".join(lines)


func _hp_tip(s) -> String:
	var b: Dictionary = Content.balance()
	var lines: PackedStringArray = [tr("HP %d of %d") % [int(s.hp), int(s.max_hp)]]
	lines.append(tr("  %.0f  base") % float(b.get("survivor_base_hp", 80)))
	var bs: int = int(s.base_stats.get("str", 8))
	if bs != 8:
		lines.append(tr("  %+.0f  strength %d") % [float(b.get("hp_per_str", 6)) * (bs - 8), bs])
	if Traits.hp_mult(s) != 1.0:
		lines.append(tr("  ×%.2f  traits") % Traits.hp_mult(s))
	lines.append(tr("Healing from traits: ×%.2f asleep, ×%.2f awake. Beds, bandages and first aid skill improve healing.") % [Traits.heal_mult(s, true), Traits.heal_mult(s, false)])
	return "\n".join(lines)


## A survivor's bionics: power, and each one by name (what it does in its
## tooltip), with the power it holds or the fuel in it for power ones, a
## switch for those that switch (left to the survivor unless switched by
## hand), a button for those used once, and taking it out on the Autodoc.
func open_bionics(s) -> void:
	var v := _open_popup(tr("%s — Bionics") % s.sname, "bionics")
	_popup_who = s
	var sc := ScrollContainer.new()
	sc.custom_minimum_size = Vector2(580, 420)
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(sc)
	var b := UI.vbox(4)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(b)
	var cap: float = Bionics.max_power(s)
	if cap > 0.0:
		b.add_child(_need_bar(tr("Power"), tr("%d / %d kJ") % [int(s.bio_power / 1000.0), int(cap / 1000.0)] + "   %+d W" % int(round(Bionics.net_w(s))), s.bio_power / cap))
	var ids: Array = []
	for e in s.bionics:
		if not str(e.id) in ids:
			ids.append(str(e.id))   # (several of one, as power cells: one line, ×n)
	var ro = Reorder.attach(b, func(_id, order: Array):
		s.ui_order["bionics"] = order
		open_bionics(s))
	for bid in list_order(s, "bionics", ids, func(x): return Bionics.toggled(x) or Bionics.is_weapon(x) or (Bionics.data(x).has("act_cost") and not Bionics.has_flag(x, "BIONIC_GUN"))):
		var e: Dictionary = s.bionics.filter(func(x): return str(x.id) == bid)[0]
		var many: int = s.bionics.filter(func(x): return str(x.id) == bid).size()
		var row := UI.hbox(6)
		row.custom_minimum_size.y = UI.fs(30)   # (every line as tall as one with a button)
		b.add_child(row)
		ro.add_row(row, bid)
		var faulty: bool = Bionics.has_flag(bid, "BIONIC_FAULTY")
		var nw: String = Bionics.not_working(bid)
		var l := UI.label(Bionics.name_of(bid) + (" ×%d" % many if many > 1 else ""), 13, Color(1, 0.62, 0.5) if faulty else (UI.DIM if nw != "" else UI.TEXT))
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		l.tooltip_text = "%s\n\n%s" % [Bionics.description(bid), Bionics.effect_text(bid)]
		l.mouse_filter = Control.MOUSE_FILTER_STOP
		row.add_child(l)
		# power: what it holds, or the fuel in it
		var ptxt := ""
		var pcap: float = Bionics._energy(Bionics.data(bid).get("capacity", 0)) * many
		if pcap > 0.0:
			ptxt = tr("%d kJ") % int(pcap / 1000.0)
		var fuel: Array = Bionics.fuel_items(bid)
		if not fuel.is_empty():
			var have := 0.0
			for f in s.bio_fuel.get(bid, {}):
				have += float(s.bio_fuel[bid][f])
			var fcap := Bionics.fuel_capacity(bid)
			ptxt = tr("%d / %d %s") % [int(have), int(fcap), tr("charges") if str(fuel[0]) == "battery" else (tr("pieces of fuel") if not Bionics.burner(bid).is_empty() else Content.item_name(str(fuel[0])))]
		var dw: float = Bionics.drain_w(bid) * many
		if dw > 0.0:
			ptxt = (ptxt + "  " if ptxt != "" else "") + "-%s W" % (str(int(round(dw))) if dw >= 1.0 else "%.1f" % dw)
		if ptxt != "":
			row.add_child(UI.label(ptxt, 12, UI.DIM if not bool(e.get("on", false)) else UI.TEXT))
		if nw != "" or faulty:
			_bio_remove_btn(s, bid, row)
			continue
		if not fuel.is_empty():
			var bat: bool = fuel.has("battery")
			var rb := UI.button(tr("Recharge") if bat else tr("Refuel"), func():
				var j = world.needs.bionic_fuel_job(s, true, bid)
				if j == null:
					Game.note("other", (tr("%s: no charged battery cells in reach for the %s.") if bat else tr("%s: nothing in the stores to put in the %s.")) % [s.sname, Bionics.name_of(bid)], Color(1, 0.75, 0.5))
				else:
					s.give_order(j)
				open_bionics(s))
			row.add_child(rb)
		if Bionics.toggled(bid) or Bionics.is_weapon(bid):
			var on: bool = bool(e.get("on", false))
			var weap: bool = Bionics.is_weapon(bid)
			var btn := UI.button((tr("Put away") if on else tr("Wield")) if weap else (tr("Switch off") if on else tr("Switch on")), func():
				var why: String = Bionics.set_on(s, bid, not on)
				if why != "":
					Game.note("other", "%s: %s." % [s.sname, why], Color(1, 0.75, 0.5))
				else:
					e["manual"] = true   # (their choice now: left alone)
				open_bionics(s))
			row.add_child(btn)
		elif Bionics.data(bid).has("act_cost") and not Bionics.has_flag(bid, "BIONIC_GUN"):
			row.add_child(UI.button(tr("Use"), func():
				var m: String = Bionics.activate(s, bid)
				if m != "":
					Game.note("other", m, Color(0.75, 0.9, 1.0))
				open_bionics(s)))
		_bio_remove_btn(s, bid, row)


## A list's ids in the order shown: as the player arranged them (dragged,
## kept in s.ui_order[key]), those they haven't after; by default the active
## ones (switched or used: they have a button) at the top.
static func list_order(s, key: String, ids: Array, active: Callable) -> Array:
	var saved: Array = s.ui_order.get(key, [])
	var rank := {}
	for i in ids.size():
		var k: int = saved.find(ids[i])
		rank[ids[i]] = k if k >= 0 else saved.size() + (0 if active.call(ids[i]) else ids.size()) + i
	var out: Array = ids.duplicate()
	out.sort_custom(func(a, b): return rank[a] < rank[b])
	return out


## The Remove button of a bionic's row: taken out on the Autodoc.
func _bio_remove_btn(s, bid: String, row: Control) -> void:
	var plan: Dictionary = Surgery.plan_removal(world, s, bid)
	var rm := UI.button(tr("Remove"), func():
		var p2: Dictionary = Surgery.plan_removal(world, s, bid)
		if str(p2.why) != "":
			Game.note("other", tr("%s cannot have the %s removed: %s.") % [s.sname, Bionics.name_of(bid), p2.why], Color(1, 0.75, 0.5))
			return
		s.give_order(Jobs.SurgeryJob.new(s.cell(), "", p2, Surgery.find(world), bid))
		close_popup())
	rm.disabled = str(plan.why) != ""
	rm.tooltip_text = (tr("Cannot be removed: %s.") % plan.why) if rm.disabled else tr("Taken out on the Autodoc: %d%% chance, %s operating. The module comes back.") % [int(plan.chance), plan.operator.sname if plan.operator != null else s.sname]
	row.add_child(rm)


## A survivor's mutations: each by name (green for good, red for bad, white
## for those that only change how they look; what it does in its tooltip),
## and a switch for active ones.
func open_mutations(s) -> void:
	var v := _open_popup(tr("%s — Mutations") % s.sname, "mutations")
	_popup_who = s
	var sc := ScrollContainer.new()
	sc.custom_minimum_size = Vector2(480, 320)
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(sc)
	var b := UI.vbox(4)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(b)
	var ro = Reorder.attach(b, func(_m, order: Array):
		s.ui_order["mutations"] = order
		open_mutations(s))
	for t in list_order(s, "mutations", Mutations.shown(s).map(func(x): return str(x)), func(x): return Mutations.is_active_kind(x)):
		var row := UI.hbox(6)
		row.custom_minimum_size.y = UI.fs(30)   # (every line as tall as one with a button)
		b.add_child(row)
		ro.add_row(row, t)
		var p: int = Traits.points(str(t))
		var vis: bool = Mutations.is_visual_only(str(t))
		var l := UI.label(Traits.name_of(str(t)), 13, Color.WHITE if vis else (Color(0.6, 0.95, 0.6) if p > 0 else (Color(1, 0.62, 0.5) if p < 0 else UI.TEXT)))
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		l.tooltip_text = "%s\n\n%s" % [Traits.description(str(t)), Mutations.effect_text(str(t))]
		l.mouse_filter = Control.MOUSE_FILTER_STOP
		row.add_child(l)
		if not s.mutated.has(t):
			row.add_child(UI.label(tr("profession"), 11, UI.DIM))
		if Mutations.is_active_kind(str(t)) and Mutations.not_working(str(t)) == "":
			var on: bool = s.mut_active.has(t)
			var spawns: bool = Mutations.data(str(t)).has("spawn_item")
			row.add_child(UI.button(tr("Use") if spawns else (tr("Switch off") if on else tr("Switch on")), func():
				var m: String = Mutations.set_active(s, str(t), true if spawns else not on)
				if m != "":
					Game.note("other", m, Color(0.85, 0.7, 1.0))
				open_mutations(s)))


## Everything about a survivor, in a popup.
func open_survivor_sheet(s) -> void:
	var v := _open_popup("%s — %s" % [s.sname, s.profession], "sheet")
	_popup_who = s
	var sc := ScrollContainer.new()
	sc.custom_minimum_size = Vector2(640, 460)
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(sc)
	var b := UI.vbox(3)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(b)
	var wrap := func(text: String, size: int = 12, col: Color = UI.TEXT) -> Label:
		var l := UI.label(text, size, col)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size.x = 600
		b.add_child(l)
		return l
	# name, profession and story can be rewritten
	var idg := GridContainer.new()
	idg.columns = 2
	idg.add_theme_constant_override("h_separation", 8)
	b.add_child(idg)
	idg.add_child(UI.label(tr("Name"), 12, UI.DIM))
	var nm := LineEdit.new()
	nm.text = s.sname
	nm.max_length = 40
	nm.custom_minimum_size.x = 300
	nm.text_changed.connect(func(t):
		if t.strip_edges() != "":
			s.sname = t.strip_edges()
			s.queue_redraw()
			Game.survivors_changed.emit())
	idg.add_child(nm)
	idg.add_child(UI.label(tr("Scenario"), 12, UI.DIM))
	var pf := LineEdit.new()
	pf.text = s.profession
	pf.max_length = 60
	pf.custom_minimum_size.x = 300
	pf.text_changed.connect(func(t):
		s.profession = t.strip_edges()
		Game.survivors_changed.emit())
	idg.add_child(pf)
	b.add_child(UI.label(tr("Background"), 11, UI.DIM))
	var dsc := TextEdit.new()
	dsc.text = s.description
	dsc.placeholder_text = tr("Write a background…")
	dsc.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	dsc.custom_minimum_size = Vector2(600, 72)
	dsc.add_theme_font_size_override("font_size", UI.fs(12))
	dsc.text_changed.connect(func(): s.description = dsc.text)
	b.add_child(dsc)
	b.add_child(UI.label(tr("Body"), 14, UI.ACCENT))
	var srow := UI.hbox(14)
	b.add_child(srow)
	for k in [["STR", "str", s.st], ["DEX", "dex", s.dx], ["INT", "int", s.iq], ["PER", "per", s.pe]]:
		var base: int = int(s.base_stats.get(k[1], k[2]))
		var sl := UI.label("%s %d%s" % [k[0], k[2], (tr(" (base %d)") % base) if base != k[2] else ""], 12, UI.TEXT if k[2] >= base else Color(1, 0.62, 0.5))
		sl.tooltip_text = _stat_tip(s, k[1])
		sl.mouse_filter = Control.MOUSE_FILTER_STOP
		srow.add_child(sl)
	var hpl := UI.label(tr("HP %d / %d") % [int(s.hp), int(s.max_hp)], 12)
	hpl.tooltip_text = _hp_tip(s)
	hpl.mouse_filter = Control.MOUSE_FILTER_STOP
	srow.add_child(hpl)
	srow.add_child(UI.label(tr("Male") if s.male else tr("Female"), 12, UI.DIM))
	var sth := UI.hbox(8)
	sth.add_child(UI.label(tr("In combat:"), 12))
	sth.add_child(TasksMenu.stance_picker(s))
	var gcb := CheckBox.new()
	gcb.text = tr("Use grenades")
	gcb.button_pressed = s.auto_grenade
	gcb.tooltip_text = tr("Throws grenades at groups of enemies, avoiding allies.")
	gcb.toggled.connect(func(on: bool): s.auto_grenade = on)
	sth.add_child(gcb)
	b.add_child(sth)
	var drow := UI.hbox(14)
	b.add_child(drow)
	for e in [[tr("Speed %d") % int(s.speed), _speed_tip(s)], [tr("Dodge %.1f") % s.dodge_level(), _dodge_tip(s)],
			[tr("Carrying %.1f / %.0f kg") % [s.carried_weight_total_g() / 1000.0, s.carry_capacity_g() / 1000.0], _carry_tip(s)],
			[tr("Volume %.1f / %.1f L") % [s.carried_volume_ml() / 1000.0, s.volume_capacity_ml() / 1000.0], _volume_tip(s)]]:
		var dl := UI.label(e[0], 12, UI.DIM)
		dl.tooltip_text = e[1]
		dl.mouse_filter = Control.MOUSE_FILTER_STOP
		drow.add_child(dl)
	# traits, and their look
	b.add_child(UI.label(tr("Traits"), 14, UI.ACCENT))
	var own_traits: Array = s.traits.filter(func(t): return not Mutations.shown(s).has(t))
	if own_traits.is_empty():
		wrap.call(tr("None."), 12, UI.DIM)
	for t in own_traits:
		var p: int = Traits.points(t)
		var tl: Label = wrap.call("• %s (%+d): %s" % [Traits.name_of(t), p, Traits.effect_text(t)], 12, Color(0.6, 0.95, 0.6) if p > 0 else (Color(1, 0.62, 0.5) if p < 0 else UI.TEXT))
		tl.tooltip_text = Traits.description(t)
		tl.mouse_filter = Control.MOUSE_FILTER_STOP
	var look: PackedStringArray = []
	for id in s.appearance:
		if id != "FACIAL_HAIR_NONE":
			look.append(Traits.name_of(id))
	if not look.is_empty():
		wrap.call(tr("Looks: ") + ", ".join(look), 11, UI.DIM)
	b.add_child(UI.label(tr("Needs"), 14, UI.ACCENT))
	wrap.call("%s · %s · %s%s" % [Needs.level_text("food", Needs.hunger_level(s)), Needs.level_text("water", Needs.thirst_level(s)),
		Needs.level_text("rest", Needs.fatigue_level(s)), tr(" · asleep") if s.sleeping else ""])
	wrap.call(tr("Feels like %d°C") % int(round(s.feels_like)), 12, UI.DIM)
	b.add_child(UI.label(tr("Health and effects"), 14, UI.ACCENT))
	if s.effects.is_empty():
		wrap.call(tr("No effects."), 12, UI.DIM)
	for id in s.effects:
		var e: Dictionary = s.effects[id]
		var et: Dictionary = Content.effects.get(id, {})
		var desc = et.get("desc", "")
		if typeof(desc) == TYPE_ARRAY:
			desc = desc[clampi(int(e.i) - 1, 0, desc.size() - 1)] if desc.size() > 0 else ""
		desc = Content.tr_name(desc).replace("%s", tr("body"))
		var left := ""
		if e.has("t") and float(e.t) > 0.0:
			left = tr("  (%.1f h left)") % (max(0.0, float(e.t)) / 3600.0)
		wrap.call("• %s%s  %s" % [Content.effect_name(id, int(e.i)), left, Content.tr_name(desc)], 12)
	b.add_child(UI.label(tr("Morale %+d") % s.morale, 14, UI.ACCENT))
	for p in s.morale_parts:
		wrap.call("• %s %+d" % [p[0], int(p[1])], 12)
	var lm: float = s.learning_mult()
	b.add_child(UI.label(tr("Skills") + (tr(" · learning ×%.2f") % lm if absf(lm - 1.0) > 0.005 else ""), 14, UI.ACCENT))
	# (not CBN's placeholder skills, like "weapon": "seeing this is a bug")
	var keys: Array = Content.skills.keys().filter(func(k): return not "contextual_skill" in Content.as_array(Content.skills[k].get("tags", [])) and str(Content.skills[k].get("display_category", "")) != "none")
	keys.sort_custom(func(x, y): return Content.tr_name(Content.skills[x].get("name", x)) < Content.tr_name(Content.skills[y].get("name", y)))
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 18)
	b.add_child(grid)
	for k in keys:
		var lvl := int(s.skills.get(k, 0))
		var pr: float = s.xp_progress(k)
		var cell := UI.hbox(4)
		if Settings.debug_mode:
			# debug: set the level
			var dl := UI.label(Content.tr_name(Content.skills[k].get("name", k)), 12, Color(1, 0.7, 0.55))
			dl.custom_minimum_size.x = 92
			cell.add_child(dl)
			var sb := SpinBox.new()
			sb.min_value = 0
			sb.max_value = 10
			sb.value = lvl
			sb.custom_minimum_size.x = 64
			sb.value_changed.connect(func(nv: float): s.skills[k] = int(nv))
			cell.add_child(sb)
			grid.add_child(cell)
			continue
		var nl := UI.label("%s %d" % [Content.tr_name(Content.skills[k].get("name", k)), lvl], 12)
		nl.custom_minimum_size.x = 120
		cell.add_child(nl)
		var bar := ProgressBar.new()
		bar.show_percentage = false
		bar.custom_minimum_size = Vector2(50, 8)
		bar.value = pr * 100.0
		bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		cell.add_child(bar)
		cell.add_child(UI.label("%d%%" % int(pr * 100.0), 11, UI.DIM))
		cell.tooltip_text = Content.tr_name(Content.skills[k].get("description", ""))
		grid.add_child(cell)
	b.add_child(UI.label(tr("Tasks"), 14, UI.ACCENT))
	var tt: PackedStringArray = []
	for t in s.task_order():
		tt.append("%d. %s" % [s.priorities[t], tr(Survivor.TASK_NAMES[t])])
	wrap.call(", ".join(tt) if tt.size() > 0 else tr("None"))
	b.add_child(UI.label(tr("Worn"), 14, UI.ACCENT))
	var wn: PackedStringArray = []
	for it in s.worn:
		wn.append(Content.item_name(it.id))
	wrap.call(", ".join(wn) if wn.size() > 0 else tr("Nothing"))
	var prot: Dictionary = Armor.protection_summary(s)
	var enc: PackedStringArray = []
	for r in Armor.REGIONS:
		var e: float = s.enc(r)
		if e > 0.0:
			enc.append("%s %d" % [tr(r), int(round(e))])
	wrap.call(tr("Protection: bash %.1f, cut %.1f, bullet %.1f · Encumbrance: %s") % [prot.get("bash", 0.0), prot.get("cut", 0.0), prot.get("bullet", 0.0), ", ".join(enc) if enc.size() > 0 else tr("none")], 12, UI.DIM)
	b.add_child(UI.label(tr("Inventory"), 14, UI.ACCENT))
	if s.inventory.is_empty() and s.carrying.is_empty():
		wrap.call(tr("Nothing"), 12, UI.DIM)
	for it in s.inventory:
		var row := UI.hbox(6)
		var nb := UI.button(Supplies.label(it) + (" ×%d" % it.n if it.n > 1 else ""), func(): open_inspect(it.id, it))
		nb.flat = true
		nb.tooltip_text = tr("Inspect")
		row.add_child(nb)
		b.add_child(row)
	for it in s.carrying:
		wrap.call(tr("• (hauling) %s ×%d") % [Supplies.label(it), it.n], 12, UI.DIM)
	var h := UI.hbox(6)
	h.add_child(UI.button(tr("Equipment"), func(): open_inventory(s)))
	v.add_child(h)


func _need_bar(title: String, text: String, frac: float) -> Control:
	var h := UI.hbox(6)
	var l := UI.label(title, 12)
	l.custom_minimum_size.x = 52
	h.add_child(l)
	var b := ProgressBar.new()
	b.custom_minimum_size = Vector2(90, 8)
	b.show_percentage = false
	b.max_value = 1.0
	b.value = clamp(frac, 0.0, 1.0)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color(0.3, 0.75, 0.35) if frac > 0.6 else (Color(0.85, 0.7, 0.25) if frac > 0.3 else Color(0.85, 0.3, 0.25))
	b.add_theme_stylebox_override("fill", fill)
	h.add_child(b)
	h.add_child(UI.label(text, 12, UI.DIM))
	return h


# ---------------------------------------------------------------- popups

var joiner_popup = null

func close_popup() -> void:
	if popup != null and popup == joiner_popup:
		joiner_popup = null
		if world.events != null and not world.events.pending.is_empty():
			if Game.game_over:
				world.events.pending = {}   # nobody left to answer
			else:
				world.events.answer(false)
		Game.paused = false
		Game.speed_changed.emit()
	if popup != null:
		popup.queue_free()
		popup = null
	if _popup_paused:
		_popup_paused = false
		if Game.paused:
			Game.paused = false
			Game.speed_changed.emit()


## An open survivor sheet or inventory is redrawn when what it shows
## changes, keeping its scroll position.
var _popup_sig = null


## Whether the mouse is over this panel (or a tooltip of it is open).
func _hovered(c) -> bool:
	if c == null or not is_instance_valid(c) or not c.is_visible_in_tree():
		return false
	return c.get_global_rect().has_point(c.get_global_mouse_position())


func _refresh_popup() -> void:
	if popup == null or not is_instance_valid(popup) or not _popup_key in ["sheet", "inventory", "bionics", "mutations"]:
		_popup_sig = null
		return
	var s = _popup_who
	if s == null or not is_instance_valid(s):
		return
	var sig := [int(s.hp), s.inventory.size(), s.worn.size(), s.wield, s.wielded().get("id", ""), int(s.morale), s.effects.size(),
		int(s.kcal_deficit / 100.0), int(s.thirst / 10.0), int(s.fatigue / 10.0), int(s.carried_weight_g() / 100.0),
		int(s.bio_power / 2000.0), s.bionics.size(), s.bionics.map(func(x): return x.get("on", false)), s.traits.size(), s.mut_active.size(), JSON.stringify(s.bio_fuel).hash()]
	if _popup_sig == null:
		_popup_sig = sig
		return
	if sig == _popup_sig:
		return
	_popup_sig = sig
	var scrolls: Array = popup.find_children("*", "ScrollContainer", true, false).map(func(sc): return sc.scroll_vertical)
	if _popup_key == "sheet":
		open_survivor_sheet(s)
	elif _popup_key == "bionics":
		open_bionics(s)
	elif _popup_key == "mutations":
		open_mutations(s)
	else:
		open_inventory(s)
	_popup_sig = sig
	var after: Array = popup.find_children("*", "ScrollContainer", true, false)
	for i in mini(scrolls.size(), after.size()):
		var sc2: ScrollContainer = after[i]
		var val: int = scrolls[i]
		(func(): if is_instance_valid(sc2): sc2.scroll_vertical = val).call_deferred()


func _open_popup(title: String, key: String = "") -> VBoxContainer:
	close_popup()
	_popup_key = key
	_popup_who = null
	popup = UI.panel()
	popup.set_anchors_preset(Control.PRESET_CENTER)
	popup.grow_horizontal = Control.GROW_DIRECTION_BOTH
	popup.grow_vertical = Control.GROW_DIRECTION_BOTH
	add_child(popup)
	var v := UI.vbox(6)
	popup.add_child(v)
	if key != "":
		Resizer.attach(self, popup, "bottom_right", "popup:" + key, true)
	_movable(popup, popup, "popup:" + (key if key != "" else "misc"))
	var h := UI.hbox(8)
	var t := UI.label(title, 16, UI.ACCENT)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(t)
	h.add_child(UI.button(tr("Close"), close_popup))
	v.add_child(h)
	return v


var inspect_panel: PanelContainer = null


## BN-style item description. Opens on top of other popups.
func open_inspect(id: String, inst: Dictionary = {}) -> void:
	if inspect_panel != null and is_instance_valid(inspect_panel):
		inspect_panel.queue_free()
	inspect_panel = UI.panel()
	inspect_panel.set_anchors_preset(Control.PRESET_CENTER)
	inspect_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	inspect_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	inspect_panel.custom_minimum_size = Vector2(520, 520)
	add_child(inspect_panel)
	var v := UI.vbox(6)
	inspect_panel.add_child(v)
	var h := UI.hbox(8)
	var t := UI.label(tr("Inspect"), 16, UI.ACCENT)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(t)
	h.add_child(UI.button(tr("Recipes"), func(): open_crafting_search(Content.item_name(id))))
	h.add_child(UI.button(tr("Close"), func(): inspect_panel.queue_free()))
	v.add_child(h)
	var rt := RichTextLabel.new()
	rt.bbcode_enabled = true
	rt.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rt.selection_enabled = true
	rt.text = Inspect.text(id, inst)
	v.add_child(rt)
	Resizer.attach(self, inspect_panel, "bottom_right", "inspect", true)
	_movable(inspect_panel, inspect_panel, "inspect")


var _inv_scroll: ScrollContainer = null
var _inv_for = null


func open_inventory(s) -> void:
	# reopening after Drop / Wear / ... keeps the list where it was
	var keep := 0
	if _inv_scroll != null and is_instance_valid(_inv_scroll) and _inv_for == s:
		keep = _inv_scroll.scroll_vertical
	var v := _open_popup(s.sname, "inventory")
	_popup_who = s
	var prot := Armor.protection_summary(s)
	v.add_child(UI.label(tr("Carrying %.1f / %.0f kg · volume %.1f / %.1f L · protection bash %.1f, cut %.1f, bullet %.1f") % [
		s.carried_weight_total_g() / 1000.0, s.carry_capacity_g() / 1000.0, s.carried_volume_ml() / 1000.0, s.volume_capacity_ml() / 1000.0,
		prot.bash, prot.cut, prot.bullet], 12, UI.DIM))
	var enc_parts: PackedStringArray = []
	for r in Armor.REGIONS:
		var e: float = s.enc(r)
		if e > 0.0:
			enc_parts.append("%s %d" % [tr(r), int(round(e))])
	var el := UI.label(tr("Encumbrance: ") + (", ".join(enc_parts) if enc_parts.size() > 0 else tr("none")), 12, UI.DIM)
	el.tooltip_text = tr("Torso: dodging and melee\nArms: aiming\nHands: reloading\nLegs and feet: movement")
	el.mouse_filter = Control.MOUSE_FILTER_PASS
	el.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	el.custom_minimum_size.x = 640
	v.add_child(el)
	var sc := ScrollContainer.new()
	sc.custom_minimum_size = Vector2(780, 380)
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(sc)
	_inv_scroll = sc
	_inv_for = s
	if keep > 0:
		get_tree().process_frame.connect(func():
			if is_instance_valid(sc):
				sc.scroll_vertical = keep, CONNECT_ONE_SHOT)
	var list := UI.vbox(3)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(list)
	list.add_child(UI.label(tr("Worn"), 14, UI.ACCENT))
	if s.worn.is_empty():
		list.add_child(UI.label(tr("Nothing."), 12, UI.DIM))
	# grids, so buttons in a column line up (Drop under Drop, ...)
	var wg := GridContainer.new()
	wg.columns = 3   # name · what it does (turn on, draw…) · Take off
	wg.add_theme_constant_override("h_separation", 8)
	wg.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_child(wg)
	var UA = load("res://scripts/game/use_actions.gd")
	for it in s.worn:
		var o := Content.item(it.id)
		var cov: PackedStringArray = []
		for p in Armor.portions(it.id):
			cov.append("%s %d%%" % ["/".join(_short_parts(p.parts).map(func(r): return tr(r))), int(p.coverage)])
		var txt := ""
		if Holsters.slung(it):
			txt = tr("%s  (slung) enc %d") % [Content.item_name(it.id), int(Holsters.sling_enc(it))]
			if it.has("loaded"):
				txt += "  [%d/%d]" % [int(it.loaded), Gunmods.capacity(it)]
		else:
			var enc := int(Content.num(o.get("encumbrance", 0)))
			txt = "%s%s%s%s" % [Content.item_name(it.id), ("  [%s]" % ", ".join(cov)) if not cov.is_empty() else "", (tr("  enc %d") % enc) if enc > 0 else "",
				(tr("  storage %s") % str(o.storage)) if o.has("storage") else ""]
		if Power.powered(it.id):
			txt += Power.status(it)
		if Holsters.is_holster(it.id) or Holsters.is_bandolier(it.id):
			var held: PackedStringArray = []
			for x in Holsters.holds(it):
				held.append(Content.item_name(x.id, int(x.n)) + (" ×%d" % int(x.n) if int(x.n) > 1 else ""))
			txt += tr("  holding: ") + (", ".join(held) if not held.is_empty() else "empty")
		var l := _item_link(txt, it, 470, 12)
		l.tooltip_text = tr("bash %.1f · cut %.1f · bullet %.1f") % [Armor.resist(it.id, "bash"), Armor.resist(it.id, "cut"), Armor.resist(it.id, "bullet")]
		_on_right_click(l, func(): _inv_context(s, it, true))
		wg.add_child(l)
		# what it does: its use actions (power armour's Turn on…), draw from it, wield a slung gun
		var wx := UI.hbox(4)
		for ua in UA.actions(s, it, true):
			var uidx: int = int(ua[1])
			wx.add_child(UI.button(str(ua[0]), func():
				var m: String = UA.use(s, it, uidx, true)
				if m != "":
					Game.note("other", m, Color(0.75, 0.85, 1.0), s.cell())
				open_inventory(s)))
		if Holsters.slung(it):
			wx.add_child(UI.button(tr("Wield"), func():
				s.unsling(it)
				open_inventory(s)))
		for x in Holsters.holds(it) if (Holsters.is_holster(it.id) or Holsters.is_bandolier(it.id)) else []:
			wx.add_child(UI.button((tr("Draw the %s") if Holsters.is_holster(it.id) else tr("Take out the %s")) % Content.item_name(x.id), func():
				var m: String = Holsters.draw(s, it, x, true)
				if m != "":
					Game.note("other", m, Color(0.75, 0.85, 1.0))
				open_inventory(s)))
		wg.add_child(wx)
		wg.add_child(UI.button(tr("Take off"), func():
			s.take_off(it)
			open_inventory(s)))
	list.add_child(UI.label(tr("Carried"), 14, UI.ACCENT))
	if s.inventory.is_empty():
		list.add_child(UI.label(tr("Nothing."), 12, UI.DIM))
	var g := GridContainer.new()
	g.columns = 7   # name · weight · Wear · Wield · Use · extra · Drop
	g.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	g.add_theme_constant_override("h_separation", 6)
	g.add_theme_constant_override("v_separation", 3)
	list.add_child(g)
	for i in s.inventory.size():
		var it: Dictionary = s.inventory[i]
		var txt := Supplies.label(it) + (" ×%d" % it.n if it.n > 1 else "")
		if Power.powered(it.id) or Power.is_cell(it.id):
			txt += Power.status(it) + ((" " + Content.item_name(it.mag)) if str(it.get("mag", "")) != "" else "")
		elif it.has("loaded"):
			txt += "  [%d/%d]" % [int(it.loaded), Gunmods.capacity(it)] if Gunmods.is_gun(it) else "  [%d]" % int(it.loaded)
			if str(it.get("mag", "")) != "":
				txt += " " + Content.item_name(it.mag)
		if i == s.wield:
			txt += tr("  (wielded)")
		if it.get("auto_tool", false):
			txt += tr("  (ammo)") if world.jobs._still_needed(s, it) else tr("  (to be stored)")
		var nl := _item_link(txt, it, 300, 13)
		nl.tooltip_text = tr("Right-click for options")
		_on_right_click(nl, func(): _inv_context(s, it, false))
		g.add_child(nl)
		g.add_child(UI.label(tr("%.1f kg %.2f L") % [Supplies.inst_weight_g(it) / 1000.0, Content.item_volume_ml(it.id, it.n) / 1000.0], 11, UI.DIM))
		# Wear (clothing, and guns with a sling)
		if Armor.is_armor(it.id) or Holsters.slung(it):
			g.add_child(UI.button(tr("Wear"), func():
				s.wear(it)
				open_inventory(s)))
		else:
			g.add_child(Control.new())
		# Wield (anything can be held)
		if i == s.wield:
			g.add_child(UI.button(tr("Put away"), func():
				s.unwield()
				open_inventory(s)))
		else:
			g.add_child(UI.button(tr("Wield"), func():
				s.wield_item(s.inventory.find(it))
				open_inventory(s)))
		# Use (only when it does something besides wielding)
		var ul: String = s.use_label(it)
		if ul != "":
			g.add_child(UI.button(ul, func():
				s.use_item(s.inventory.find(it))
				open_inventory(s)))
		else:
			g.add_child(Control.new())
		# the rest: mods, fit, purify, pour, empty
		var ex := UI.hbox(4)
		if Gunmods.is_gun(it) and (not Gunmods.slots(it.id).is_empty() or not it.get("mods", []).is_empty() or Gunmods.magazines(it).size() > 1 or it.has("mag") or Gunmods.modes(it).size() > 1):
			ex.add_child(_mods_menu(s, it))
		elif Power.powered(it.id):
			ex.add_child(_power_menu(s, it))
		elif Gunmods.is_mod(it.id) and Gunmods.gun_for(s, it.id) != null:
			ex.add_child(UI.button(tr("Fit"), func():
				Gunmods.attach(s, Gunmods.gun_for(s, it.id), it.id)
				open_inventory(s)))
		elif Gunmods.gun_for_mag(s, it.id) != null:
			var mg = Gunmods.gun_for_mag(s, it.id)
			var fb := UI.button(tr("Fit"), func():
				Gunmods.fit_mag(s, Gunmods.gun_for_mag(s, it.id), it.id)
				open_inventory(s))
			fb.tooltip_text = tr("Fit to the %s") % Content.item_name(mg.id)
			ex.add_child(fb)
		for hw in Holsters.fits_in(s, it):
			ex.add_child(UI.button(Holsters.prompt(hw), func():
				Game.note("other", Holsters.put(s, hw, it), Color(0.75, 0.85, 1.0))
				open_inventory(s)))
			break
		if it.id in Supplies.purifiers() and Supplies.purifier_kind(it.id) != "c_straw" and Supplies.pool_count(s.inventory, Supplies.DIRTY) > 0:
			ex.add_child(UI.button(tr("Purify water"), func():
				_inv_purify(s)))
		if not Supplies.contents(it).is_empty():
			ex.add_child(_pour_menu(s, str(Supplies.contents(it).id)))
		for b in ex.get_children():
			(b as Control).size_flags_horizontal = Control.SIZE_EXPAND_FILL
		g.add_child(ex)
		g.add_child(UI.button(tr("Drop"), func():
			s.drop_item(it)
			open_inventory(s)))


func _inv_purify(s) -> void:
	var k: int = Supplies.purify(s, s)
	Game.note("other", tr("%s purifies %.1f L of water.") % [s.sname, Content.item_volume_ml(Supplies.CLEAN, k) / 1000.0], Color(0.6, 0.8, 1.0))
	open_inventory(s)


func _inv_empty(s, it: Dictionary) -> void:
	s._pack_liquid(func(): return Supplies.empty_containers([it], it.id))
	Game.note("other", tr("%s empties the %s.") % [s.sname, Content.item_name(it.id, it.n)], Color(0.6, 0.8, 1.0))
	open_inventory(s)


## Calls f when the control is right-clicked.
func _on_right_click(c: Control, f: Callable) -> void:
	c.gui_input.connect(func(ev):
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_RIGHT:
			c.accept_event()
			f.call())


## Right-click on an item in the inventory: everything that can be done with it.
func _inv_context(s, it: Dictionary, worn: bool) -> void:
	var pm := PopupMenu.new()
	var acts: Array = []   # [label, Callable]
	# what it can be used for (CBN use actions: switch on and off, play, crank…)
	var UA = load("res://scripts/game/use_actions.gd")
	for ua in UA.actions(s, it, worn):
		var uidx: int = int(ua[1])
		acts.append([str(ua[0]), func():
			var m: String = UA.use(s, it, uidx, worn)
			if m != "":
				Game.note("other", m, Color(0.75, 0.85, 1.0), s.cell())])
	if worn:
		if Holsters.slung(it):
			acts.append([tr("Wield"), func():
				s.unsling(it)])
		if Holsters.is_holster(it.id) or Holsters.is_bandolier(it.id):
			for x in Holsters.holds(it):
				acts.append([(tr("Draw the %s") if Holsters.is_holster(it.id) else tr("Take out the %s")) % Content.item_name(x.id), func():
					var m: String = Holsters.draw(s, it, x, true)
					if m != "":
						Game.note("other", m, Color(0.75, 0.85, 1.0))])
		acts.append([tr("Take off"), func(): s.take_off(it)])
	else:
		var k: int = s.inventory.find(it)
		if k < 0:
			return
		if Armor.is_armor(it.id) or Holsters.slung(it):
			acts.append([tr("Wear") if Armor.is_armor(it.id) else tr("Sling"), func(): s.wear(it)])
		for hw in Holsters.fits_in(s, it):
			acts.append(["%s (%s)" % [Holsters.prompt(hw), Content.item_name(hw.id)], func():
				Game.note("other", Holsters.put(s, hw, it), Color(0.75, 0.85, 1.0))])
		if k == s.wield:
			acts.append([tr("Put away"), func(): s.unwield()])
		else:
			acts.append([tr("Wield"), func(): s.wield_item(s.inventory.find(it))])
		var ul: String = s.use_label(it)
		if ul != "" and not UA.actions(s, it, false).any(func(x): return str(x[0]) == ul):
			acts.append([ul, func(): s.use_item(s.inventory.find(it))])
		if Gunmods.is_mod(it.id) and Gunmods.gun_for(s, it.id) != null:
			acts.append([tr("Fit to the %s") % Content.item_name(Gunmods.gun_for(s, it.id).id), func(): Gunmods.attach(s, Gunmods.gun_for(s, it.id), it.id)])
		if Bots.is_bot(it.id):
			acts.append([tr("Activate (%d%% friendly)") % int(round(Bots.friendly_chance(s, it.id) * 100.0)), func():
				var spot: Vector2i = s.world.map.adjacent_standable(s.cell(), s.cell())
				Bots.activate(s.world, s, it.id, spot if spot.x >= 0 else s.cell())])
		if it.id in Supplies.purifiers() and Supplies.purifier_kind(it.id) != "c_straw" and Supplies.pool_count(s.inventory, Supplies.DIRTY) > 0:
			acts.append([tr("Purify water"), func():
				var n: int = Supplies.purify(s, s)
				Game.note("other", tr("%s purifies %.1f L of water.") % [s.sname, Content.item_volume_ml(Supplies.CLEAN, n) / 1000.0], Color(0.6, 0.8, 1.0))])
		if not Supplies.contents(it).is_empty():
			acts.append([tr("Empty (pour it out)"), func(): _inv_empty(s, it)])
		if Content.uncrafts.has(it.id) and s.world.mode == "base" and not Needs.is_food_package(it.id):
			acts.append([tr("Disassemble"), func():
				s.drop_item(it)
				_disassemble(s, it.id)])
		acts.append([tr("Drop"), func(): s.drop_item(it)])
	acts.append([tr("Inspect"), func(): open_inspect(it.id, it)])
	for a in acts:
		pm.add_item(a[0])
	add_child(pm)
	pm.index_pressed.connect(func(i: int):
		var f: Callable = acts[i][1]
		f.call()
		if acts[i][0] != tr("Inspect"):
			open_inventory(s))
	pm.popup_hide.connect(func(): pm.queue_free.call_deferred())
	pm.position = Vector2i(get_viewport().get_mouse_position())
	pm.popup()


## "Mods" on a carried gun: take mods off, or fit ones from the pack.
func _mods_menu(s, gun: Dictionary) -> MenuButton:
	var mb := MenuButton.new()
	mb.text = tr("Mods")
	mb.flat = false
	var pm := mb.get_popup()
	var acts: Array = []
	# fire modes (V cycles them too)
	var ms: Array = Gunmods.modes(gun)
	if ms.size() > 1:
		var cur: int = clampi(int(gun.get("mode", 0)), 0, ms.size() - 1)
		for i in ms.size():
			pm.add_radio_check_item(tr("Fire mode: %s") % Gunmods.mode_label(ms[i]))
			pm.set_item_checked(pm.item_count - 1, i == cur)
			acts.append(["mode", i])
		pm.add_separator()
		acts.append(["", null])
	for m in Gunmods.built_in(gun.id):
		pm.add_item(tr("%s (built in)") % Content.item_name(m))
		pm.set_item_disabled(pm.item_count - 1, true)
		acts.append(["", null])
	for m in Gunmods.own_mods(gun):
		if Gunmods.can_detach(gun, m):
			pm.add_item(tr("Remove %s") % Content.item_name(m))
		else:
			pm.add_item(tr("%s (permanent)") % Content.item_name(m))
			pm.set_item_disabled(pm.item_count - 1, true)
		acts.append(["off", m])
	var seen := {}
	for it in s.inventory:
		if seen.has(it.id) or not Gunmods.is_mod(it.id):
			continue
		seen[it.id] = true
		var why := Gunmods.why_not(gun, it.id)
		pm.add_item(tr("Fit %s%s") % [Content.item_name(it.id), "" if why == "" else " (%s)" % why])
		pm.set_item_disabled(pm.item_count - 1, why != "")
		pm.set_item_tooltip(pm.item_count - 1, Gunmods.effect_text(it.id))
		acts.append(["on", it.id])
	# magazines: the default one is built in; others fit like attachments
	var mags: Array = Gunmods.magazines(gun)
	if mags.size() > 0:
		if str(gun.get("mag", "")) != "":
			pm.add_item(tr("Take out the %s") % Content.item_name(gun.mag))
			acts.append(["mag_off", gun.mag])
		var seen_m := {}
		for it in s.inventory:
			if it.id in mags and not seen_m.has(it.id) and it.id != str(gun.get("mag", "")):
				seen_m[it.id] = true
				pm.add_item(tr("Put in the %s (%d rounds)") % [Content.item_name(it.id), Gunmods.mag_capacity(it.id)])
				acts.append(["mag_on", it.id])
	if acts.is_empty():
		pm.add_item(tr("No mods or magazines"))
		pm.set_item_disabled(0, true)
	pm.index_pressed.connect(func(i: int):
		if i >= acts.size():
			return
		match acts[i][0]:
			"mode":
				gun["mode"] = int(acts[i][1])
			"off":
				Gunmods.detach(s, gun, acts[i][1])
			"on":
				Gunmods.attach(s, gun, acts[i][1])
			"mag_off":
				Gunmods.remove_mag(s, gun)
			"mag_on":
				Gunmods.fit_mag(s, gun, acts[i][1])
		open_inventory(s))
	return mb


## "Battery…" / "Fuel…" for a powered tool: take the cell out, put in a
## carried one (with its charge), or fill it from the fuel they carry.
func _power_menu(s, tool: Dictionary) -> MenuButton:
	var mb := MenuButton.new()
	var cellish: bool = Power.takes_cell(tool.id)
	mb.text = tr("Battery") if cellish else tr("Fuel")
	mb.flat = false
	var pm := mb.get_popup()
	var acts: Array = []
	if cellish:
		if str(tool.get("mag", "")) != "":
			pm.add_item(tr("Take out the %s (%d/%d)") % [Content.item_name(tool.mag), Power.charge(tool), Power.capacity(tool)])
			acts.append(["out", null])
		for it in s.inventory:
			if it != tool and Power.fits(tool.id, it.id):
				pm.add_item(tr("Put in a %s (%d/%d)") % [Content.item_name(it.id), Power.charge(it), Power.capacity(it)])
				acts.append(["in", it])
	else:
		var fuel: String = Power.ammo_of(tool.id)
		var have: int = Supplies.pool_count(s.inventory, fuel) if Content.items.has(fuel) else 0
		if have > 0 and Power.charge(tool) < Power.capacity(tool):
			pm.add_item(tr("Fill with %s (%d carried)") % [Content.item_name(fuel), have])
			acts.append(["fill", fuel])
	if acts.is_empty():
		pm.add_item(tr("Nothing to put in") if cellish else tr("No %s available") % Content.item_name(Power.ammo_of(tool.id)))
		pm.set_item_disabled(0, true)
	pm.index_pressed.connect(func(i: int):
		if i >= acts.size():
			return
		match acts[i][0]:
			"out":
				s.inventory_add(Power.take_cell(tool))
			"in":
				var c: Dictionary = acts[i][1]
				var k: int = s.inventory.find(c)
				if k >= 0:
					s._remove_index(k)
					var old: Dictionary = Power.put_cell(tool, c)
					if not old.is_empty():
						s.inventory_add(old)
			"fill":
				var room: int = Power.capacity(tool) - Power.charge(tool)
				var got: Array = s.remove_items(acts[i][1], room)
				var n := 0
				for g2 in got:
					n += int(g2.n)
				tool["loaded"] = Power.charge(tool) + n
		open_inventory(s))
	return mb


## "Pour…" for a carried liquid: into a tank or containers nearby, or out.
func _pour_menu(s, id: String) -> MenuButton:
	var mb := MenuButton.new()
	mb.text = tr("Pour")
	mb.flat = false
	var pm := mb.get_popup()
	var targets: Array = []
	if s.world == world:
		targets = Supplies.room_tiles(world.map, s.cell(), 6, [], id)
	for t in targets:
		var d := int(Vector2(t[0] - s.cell()).length())
		pm.add_item(tr("Into the %s (%.1f L free, %d m)") % [Supplies.tile_label(world.map, t[0]), t[1] / 1000.0, d])
	if targets.is_empty():
		pm.add_item(tr("No containers nearby"))
		pm.set_item_disabled(0, true)
	pm.add_separator()
	pm.add_item(tr("Pour it out (lost)"))
	var out_i := pm.item_count - 1
	pm.index_pressed.connect(func(i: int):
		if i == out_i:
			var ml: float = Supplies.pool_liquid(s.inventory, id)
			Supplies.pour_out_pack(s, ml, id)
			Game.note("other", tr("%s pours out the %s.") % [s.sname, Content.item_name(id)], Color(0.6, 0.8, 1.0))
		elif i < targets.size():
			s.give_order(Jobs.PourJob.new(null, targets[i][0], id))
		open_inventory(s))
	return mb


## An item name that opens the inspect panel when clicked.
func _item_link(text: String, it: Dictionary, width: int, size: int) -> Button:
	var b := Button.new()
	b.text = text
	b.flat = true
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.clip_text = true
	b.custom_minimum_size.x = width
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL   # (names take the spare width; buttons stay at the right)
	b.add_theme_font_size_override("font_size", UI.fs(size))
	b.pressed.connect(func(): open_inspect(it.id, it))
	return b


static func _short_parts(parts: Array) -> Array:
	var out: Array = []
	for r in Armor.REGIONS:
		for p in Armor.REGIONS[r]:
			if p in parts and not r in out:
				out.append(r)
	return out

func _build_bottom_site() -> void:
	var p := UI.panel()
	p.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	p.offset_left = 8
	p.offset_top = -50
	p.offset_bottom = -6
	p.grow_vertical = Control.GROW_DIRECTION_BEGIN
	add_child(p)
	var h := UI.hbox(6)
	p.add_child(h)
	for n in ["Loot", "Leave", "Team orders"]:   # tr
		var b := UI.button(n, func(): _site_action(n))
		b.custom_minimum_size.x = 110
		site_btns[n] = b
		h.add_child(b)
	for n in ["Building", "Crafting", "Orders", "Tasks", "Vehicles"]:
		var b := UI.button(n, func(): toggle_menu(n), true)
		b.custom_minimum_size.x = 100
		menu_btns[n] = b
		h.add_child(b)
	_add_debug_btn(h)
	menu_holder = VBoxContainer.new()
	menu_holder.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	menu_holder.offset_left = 8
	menu_holder.offset_top = -56
	menu_holder.offset_bottom = -56
	menu_holder.grow_vertical = Control.GROW_DIRECTION_BEGIN
	menu_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(menu_holder)


func _site_action(n: String) -> void:
	match n:
		"Loot":
			open_loot()
		"Leave":
			ask_leave(false)
		"Team orders":
			open_team_orders()


## "Leave the site?" From the button, or (pause = true) on walking into the
## map's edge, which pauses the game while it's asked.
func ask_leave(pause: bool) -> void:
	if world.site.is_empty() or Game.game_over:
		return
	if pause and popup != null:
		return   # something else is open: don't take it over
	var v := _open_popup(tr("Leave the %s?") % world.site.loc.name)
	if pause:
		_pause_for_popup()
	var take: Array = world.vehicles_to_take()
	var trip: Dictionary = VehicleTrips.trip_for(take.map(func(vh): return vh.to_data()), float(world.site.loc.get("distance_km", 0.0)), world.survivors.size())
	if trip.get("mode", "") == "drive":
		v.add_child(UI.label(tr("Drive home (%.1f h)?") % main.world.expl.travel_hours(world.site.loc, trip, 1.0, world.survivors), 13))
	else:
		v.add_child(UI.label(tr("Walk home (%.1f h)?") % main.world.expl.travel_hours(world.site.loc), 13))
	if not take.is_empty():
		var names: PackedStringArray = []
		for vh in take:
			names.append(vh.vname + (tr(" (towed)") if vh.tow_by != null else (tr(" (pulled)") if vh.draggable() and not vh.drivable() else "")))
		var tl := UI.label(tr("Taking ") + ", ".join(names), 12, UI.DIM)
		tl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		tl.custom_minimum_size.x = 360
		v.add_child(tl)
	var left: Array = world.party_vehicles_left()
	if not left.is_empty():
		var ll := UI.label(tr("Left behind: %s") % ", ".join(left.map(func(vh): return vh.vname)), 12, Color(0.9, 0.7, 0.4))
		ll.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		ll.custom_minimum_size.x = 360
		v.add_child(ll)
	elif take.is_empty() and not world.vehicles.is_empty():
		v.add_child(UI.label(tr("Vehicles need a driver or someone pulling them to return."), 11, UI.DIM))
	if not world.can_leave_site():
		v.add_child(UI.label(tr("Monsters are nearby. A survivor must reach the edge of the map first."), 12, UI.DIM))
	var b := UI.button(tr("Leave now"), func():
		close_popup()
		main.end_expedition())
	b.disabled = not world.can_leave_site()
	v.add_child(b)
	v.add_child(UI.button(tr("Stay"), close_popup))


## Loot window: every item left on the map, taken into party packs (weight and
## volume). The game pauses while it's open.
func open_loot() -> void:
	var v := _open_popup(tr("Loot - %s") % world.site.loc.name, "loot")
	_pause_for_popup()
	v.add_child(LootPanel.new(self))


var _popup_paused := false   # this popup paused the game: unpause on close


func _pause_for_popup() -> void:
	if not Game.paused:
		Game.paused = true
		Game.speed_changed.emit()
		_popup_paused = true


# ---------------------------------------------------------- context menu

var _ctx: PopupMenu = null
var _ctx_actions: Array = []
var _ctx_group: Array = []   # several selected: who the menu is for (the nearest does one-person jobs)
## With several selected, these are done by all of them (each that can).
const GROUP_ALL := ["smash", "throw", "fill", "stairs_up", "stairs_down"]


## Actions a survivor can take on an item lying on the map.
static func a_is_map(id: String) -> bool:
	return load("res://scripts/actors/survivor.gd").is_map_item(id)


func item_actions(id: String, at := Vector2i(-1, -1), who = null) -> Array:
	var acts: Array = [[tr("Pick up"), "pickup"]]
	if Butchery.can(id):
		acts.append([tr("Butcher"), "butcher"])
		var marked: bool = at.x >= 0 and world.butcher_marked(at, id)
		acts.append([tr("Unmark for butchering") if marked else tr("Mark for butchering"), "butcher_mark"])
	if Devices.trap_for_item(id) != "":
		acts.append([tr("Set trap"), "settrap"])
	if Armor.is_armor(id):
		acts.append([tr("Wear"), "wear"])
	acts.append([tr("Wield"), "wield"])   # anything can be held
	if Needs.is_food(id):
		acts.append([tr("Eat"), "use"])
	elif Needs.is_drink(id):
		acts.append([tr("Drink"), "use"])
	elif Needs.is_food_package(id):
		acts.append([tr("Open"), "use"])
	elif Medicine.use_label(id) != "":
		acts.append([Medicine.use_label(id), "use"])
	if not Supplies.process_start(id).is_empty():
		acts.append([str(Supplies.process_start(id).label), "use"])
	if a_is_map(id):
		acts.append([tr("Study"), "use"])
	elif str(Content.item(id).get("type", "")) == "BOOK":
		acts.append([tr("Read"), "read"])
	if Jobs.PlayFromJob.instrument_idx(id) >= 0 or Recreation.is_game(id):
		acts.append([tr("Play"), "play"])
	if Bionics.of_item(id) != "":
		# (the odds, with who'd run the Autodoc, or what's missing)
		var pl: Dictionary = Surgery.plan(world, who, id) if who != null else {}
		var lbl: String = tr("Install on the Autodoc")
		if not pl.is_empty():
			lbl += (tr(" (%d%% chance, %s operating)") % [int(pl.chance), pl.operator.sname.get_slice(" ", 0)]) if str(pl.why) == "" else " (%s)" % str(pl.why)
		acts.append([lbl, "install_cbm"])
	if who != null and Power.is_cell(id) and at.x >= 0:
		# a bionic battery socket: this cell's charge into it
		for b in who.bionics:
			if Bionics.fuel_items(str(b.id)).has("battery") and Bionics.fuel_room(who, str(b.id)) >= 1.0:
				acts.append([tr("Charge %s's %s") % [who.sname.get_slice(" ", 0), Bionics.name_of(str(b.id))], "bio_charge:" + str(b.id)])
				break
	if Gunmods.is_mod(id):
		acts.append([tr("Fit to a gun:"), "fitmod"])
	if TileActions.deploys(id) != "":
		acts.append([tr("Deploy:"), "deploy"])
	if Bots.is_bot(id):
		acts.append([tr("Switch on"), "bot_on"])
	if Content.uncrafts.has(id) and world.mode == "base" and not Needs.is_food_package(id):
		acts.append([tr("Disassemble"), "disassemble"])
	acts.append([tr("Inspect"), "inspect"])
	return acts


## Right-click on an item in the storage list: the same menu as right-clicking
## it on the ground, for the selected survivor (or the nearest one) and the
## pile of it closest to them.
func open_item_context(id: String, cells: Array) -> void:
	var s = world.selected if world.selected != null and is_instance_valid(world.selected) and world.selected.alive else null
	if s == null:
		var best := INF
		for sv in world.survivors:
			if sv.alive and not sv.hostile and not sv.on_expedition and not cells.is_empty():
				var d := Vector2(sv.cell() - cells[0]).length()
				if d < best:
					best = d
					s = sv
	if s == null or cells.is_empty():
		Game.note("other", tr("No one is available."))
		return
	var c: Vector2i = cells[0]
	var bd := INF
	for cc in cells:
		var d := Vector2(cc - s.cell()).length()
		if d < bd:
			bd = d
			c = cc
	if _ctx != null:
		_ctx.queue_free()
	_ctx = PopupMenu.new()
	_ctx.window_input.connect(_ctx_wheel)
	_ctx.popup_hide.connect(func(): _ctx_shut = Engine.get_process_frames())
	_ctx_actions.clear()
	add_child(_ctx)
	var n: int = world.map.count_at(c, id)
	_ctx.add_separator("%s → %s%s" % [s.sname.get_slice(" ", 0), Content.item_name(id, n), " ×%d" % n if n > 1 else ""])
	for a in item_actions(id, c, s):
		if a[1] in ["settrap", "deploy", "fitmod"]:
			continue   # those need a place picked on the map
		_ctx_add_any(_ctx, a[0], s, a[1], c, id)
	_ctx.id_pressed.connect(_on_ctx)
	_ctx.position = Vector2i(get_viewport().get_mouse_position())
	_ctx.popup()


## What's on a tile as the player sees it: {id: {n, in: {container: n}}}, a
## filled container counting as the liquid in it. Keeps the order found.
static func _tile_view(its: Array) -> Dictionary:
	var out := {}
	for e in Supplies.view(its):
		if not out.has(e.id):
			out[e.id] = {"n": 0, "in": {}}
		out[e.id].n += 1 if e.has("loaded") else int(e.n)
		if e.has("in"):
			for cid in e["in"]:
				out[e.id]["in"][cid] = int(out[e.id]["in"].get(cid, 0)) + int(e["in"][cid])
	return out


## "clean water (in 2 plastic bottles), 1.0 L" / "rock ×3".
static func _tally_name(id: String, t: Dictionary, count := true) -> String:
	if not t["in"].is_empty():
		return "%s, %.1f L" % [Supplies.view_name({"id": id, "n": t.n, "in": t["in"]}), Content.item_volume_ml(id, int(t.n)) / 1000.0]
	return "%s%s" % [Content.item_name(id, int(t.n)), " ×%d" % int(t.n) if count and int(t.n) > 1 else ""]


## Right-click with a survivor selected: orders for this tile and the items on it.
## The enemy under the mouse (or on the tile clicked): a monster that's a
## threat, a hostile animal, a bandit. Ones you can't see don't count.
func _enemy_at(c: Vector2i):
	var mp: Vector2 = world.get_global_mouse_position()
	var best = null
	var bd: float = world.map.T * 0.75
	for e in world.enemies():
		if not is_instance_valid(e) or not e.alive or not e.visible:
			continue
		if world.map.has_levels() and world.level_of(e) != world.map.level_of(c):
			continue
		var d: float = e.position.distance_to(mp)
		if e.cell() == c:
			d = min(d, world.map.T * 0.5)
		if d < bd:
			bd = d
			best = e
	return best


func _enemy_name(e) -> String:
	return e.sname if e.get("sname") != null else Content.tr_name(e.mtype.get("name", "monster"))


## F under direct control: when the tile offers more than one thing to do,
## the menu comes up (the mouse wheel picks, a middle or left click does it);
## false when there's one thing or none (F just does it).
const _NOT_A_USE := ["throw", "smash", "goto", "inspect", "cancel_order", "force", "force_veh", "attack_enemy"]


func interact_menu(s, c: Vector2i) -> bool:
	open_context(s, c)
	var uses: Array = []
	var pickup := false
	for i in _ctx.item_count:
		if _ctx.is_item_separator(i) or _ctx.is_item_disabled(i):
			continue
		if _ctx.get_item_submenu_node(i) != null:
			uses.append([i, "submenu"])   # (one kind of thing of several here)
			continue
		var id: int = _ctx.get_item_id(i)
		if id < 0 or id >= _ctx_actions.size():
			continue
		var act: String = str(_ctx_actions[id][1])
		if act in _NOT_A_USE or act.begins_with("mark:"):
			continue
		pickup = pickup or act.begins_with("pickup")
		uses.append([i, act])
	if pickup:
		uses = uses.filter(func(u): return u[1] != "wield")   # (picking it up is the one meant)
	if uses.size() < 2:
		_ctx.hide()
		_ctx.queue_free()
		_ctx = null
		return false
	_ctx.set_focused_item(uses[0][0])
	return true


## The open menu: the wheel moves the highlight, a middle click does it.
func _ctx_wheel(ev: InputEvent) -> void:
	if _ctx == null or not (ev is InputEventMouseButton) or not ev.pressed:
		return
	var step := 0
	match ev.button_index:
		MOUSE_BUTTON_WHEEL_DOWN:
			step = 1
		MOUSE_BUTTON_WHEEL_UP:
			step = -1
		MOUSE_BUTTON_MIDDLE:
			var f: int = _ctx.get_focused_item()
			if f >= 0 and not _ctx.is_item_separator(f) and not _ctx.is_item_disabled(f):
				var id: int = _ctx.get_item_id(f)
				_ctx.hide()
				_on_ctx(id)
			_handled()
			return
	if step == 0:
		return
	var n: int = _ctx.item_count
	var f2: int = _ctx.get_focused_item()
	for k in n:
		f2 = (f2 + step + n) % n
		if not _ctx.is_item_separator(f2) and not _ctx.is_item_disabled(f2):
			_ctx.set_focused_item(f2)
			break
	_handled()


var _ctx_shut := -10


## A click that just closed a menu (outside it): not a swing or a shot too.
func menu_just_closed() -> bool:
	return Engine.get_process_frames() - _ctx_shut <= 1 or (_ctx != null and is_instance_valid(_ctx) and _ctx.visible)


func _handled() -> void:
	if _ctx != null and is_instance_valid(_ctx) and _ctx.visible:
		_ctx.set_input_as_handled()
	get_viewport().set_input_as_handled()


func open_context(s, c: Vector2i) -> void:
	_ctx_group = []
	if _ctx != null:
		_ctx.queue_free()
	_ctx = PopupMenu.new()
	_ctx.window_input.connect(_ctx_wheel)
	_ctx.popup_hide.connect(func(): _ctx_shut = Engine.get_process_frames())
	_ctx_actions.clear()
	add_child(_ctx)
	var map = world.map
	var title: String = map.fi(c).name if map.has_furn(c) else map.ti(c).name
	_ctx.add_separator("%s → %s" % [s.sname.get_slice(" ", 0), title] if s != null else title)
	var foe = _enemy_at(c)
	if foe != null and s != null and not s.controlled:
		_ctx_add_any(_ctx, tr("Attack the %s") % _enemy_name(foe), s, "attack_enemy", c, str(foe.get_instance_id()))
	# a blueprint or marked order here: cancel it, or have this survivor do it now
	var bp = world.blueprint_at(c)
	var dz = world.designations.get(map.idx(c))
	if bp != null or dz != null:
		var what: String = bp.label() if bp != null else _order_name(dz)
		_ctx_add_any(_ctx, tr("Cancel: %s") % what, s, "cancel_order", c, "")
		if s != null:
			_ctx_add(_ctx, tr("Do this first"), s, "force", c, "")
		_ctx.add_separator()
	# mechanic work queued on a vehicle here
	var vt = _veh_task_at(c)
	if vt != null and s != null:
		_ctx_add(_ctx, tr("Do this first: %s") % vt.label(), s, "force_veh", c, "")
		_ctx.add_separator()
	if s == null:
		_free_ctx(c)
		_ctx.id_pressed.connect(_on_ctx)
		_ctx.position = Vector2i(get_viewport().get_mouse_position())
		_ctx.popup()
		return
	if _vehicle_ctx(s, c):
		_ctx.id_pressed.connect(_on_ctx)
		_ctx.position = Vector2i(get_viewport().get_mouse_position())
		_ctx.popup()
		return
	_tile_entries(s, c, dz)
	if map.passable_s(c) and map.move_cost(c) > 0:
		_ctx_add(_ctx, tr("Walk here"), s, "goto", c, "")
	_ctx.id_pressed.connect(_on_ctx)
	_ctx.position = Vector2i(get_viewport().get_mouse_position())
	_ctx.popup()


## What survivor s can do at tile c (people, items, liquids, fire, gates,
## locks, tile jobs, smashing, setting up, mining, traps, doors).
func _tile_entries(s, c: Vector2i, dz) -> void:
	var map = world.map
	var title: String = map.fi(c).name if map.has_furn(c) else map.ti(c).name
	var stranger = world.neutral_at(c)
	if stranger != null:
		var stt: PackedStringArray = []
		for t in stranger.traits:
			stt.append(Traits.name_of(t))
		_ctx_add(_ctx, tr("Ask %s (%s%s) to join: %d%%") % [stranger.sname, stranger.profession.to_lower(), (", " + ", ".join(stt)) if not stt.is_empty() else "", int(round(NpcAi.recruit_chance(s) * 100.0))], s, "talk", c, "")
		_ctx.add_separator()
	var its: Array = map.items_at(c)
	var locked_in := Devices.sealed(map, c)
	if locked_in and its.size() > 0:
		_ctx.add_item(tr("(locked in the %s)") % map.fi(c).name, 100000)
		_ctx.set_item_disabled(_ctx.item_count - 1, true)
	# (a filled container is the liquid in it)
	var tally := _tile_view(its)
	var distinct: Array = tally.keys()
	if distinct.size() == 1:
		var id: String = distinct[0]
		for a in item_actions(id, c, s):
			if locked_in and a[1] != "inspect":
				continue
			_ctx_add(_ctx, "%s %s" % [a[0], _tally_name(id, tally[id])], s, a[1], c, id)
	elif distinct.size() > 1:
		for id in distinct:
			var sub := PopupMenu.new()
			for a in item_actions(id, c, s):
				if locked_in and a[1] != "inspect":
					continue
				_ctx_add(sub, a[0], s, a[1], c, id)
			sub.id_pressed.connect(_on_ctx)
			_ctx.add_submenu_node_item(_tally_name(id, tally[id]), sub)
		if not locked_in:
			_ctx_add(_ctx, tr("Pick everything up"), s, "pickup_all", c, "")
	if distinct.size() > 0:
		_ctx.add_separator()
	if not locked_in:
		_liquid_ctx(s, c)
	if c == s.cell():
		# (their own instruments: a song for everyone in earshot)
		var played := {}
		for it in s.inventory + s.worn:
			var iid := str(it.id)
			if not played.has(iid) and Jobs.PlayFromJob.instrument_idx(iid) >= 0:
				played[iid] = true
				_ctx_add(_ctx, tr("Play the %s") % Content.item_name(iid), s, "play_carried", c, iid)
	var tw: String = Throwing.wielded_id(s)
	if tw != "" and c != s.cell():
		var _rng: float = Throwing.max_range(s, tw)
		_ctx_add(_ctx, tr("Throw the %s") % Content.item_name(tw), s, "throw", c, tw)
	_power_tile_ctx(s, c)
	if Fire.is_hearth(map, c):
		var k: int = map.idx(c)
		if Fire.burning(world, c):
			_ctx_add(_ctx, tr("Put out the fire"), s, "extinguish", c, "")
		else:
			_ctx_add(_ctx, tr("Light a fire in the %s") % map.fi(c).name, s, "light", c, "")
		_ctx_add(_ctx, (tr("Let the fire die out") if world.hearths.has(k) else tr("Keep the fire burning")), s, "keep_fire", c, "")
	if map.notes.has(map.idx(c)):
		_ctx_add(_ctx, (tr("Use the %s") if not map.has_furn(c) else tr("Read the %s")) % (map.fi(c).name if map.has_furn(c) else map.ti(c).name), s, "read_note", c, "")
	if VSys.is_pump(map, c):
		# a gas pump: into containers, or into a vehicle standing by it
		var pd: Dictionary = VSys.pump_at(map, c)
		if float(pd.ml) >= 100.0:
			_ctx_add(_ctx, tr("Fill containers at the pump (%s, %.1f L)") % [Content.item_name(str(pd.fuel)), float(pd.ml) / 1000.0], s, "pump_fill", c, "")
			for vi in world.vehicles.size():
				var pv = world.vehicles[vi]
				if not VSys.tanks(pv).is_empty() and pv.stats().fuel_types.has(str(pd.fuel)) and VSys.pumps_near(pv).any(func(e): return e[0] == c):
					_ctx_add(_ctx, tr("Refuel the %s at the pump") % pv.vname, s, "pump_veh:%d" % vi, c, "")
		else:
			_ctx_add(_ctx, tr("The pump is empty"), s, "inspect", c, "")
			_ctx.set_item_disabled(_ctx.item_count - 1, true)
	if not Devices.gate_def(map, c).is_empty():
		_ctx_add(_ctx, tr("%s the gate (%s)") % [tr("Close") if Devices.gate_is_open(map, c) else tr("Open"), map.ti(c).name], s, "gate", c, "")
	if Devices.is_card_reader(map, c):
		_ctx_add(_ctx, tr("Use the card reader"), s, "cardreader", c, "")
	if Devices.is_locked(map, c):
		var what: String = map.fi(c).name if map.has_furn(c) and not Devices.pry_data(map, c).is_empty() else map.ti(c).name
		if not Devices.pry_data(map, c).is_empty():
			var pq := int(Devices.pry_data(map, c).get("pry_quality", 1))
			_ctx_add(_ctx, tr("Pry open the %s%s") % [what, "" if Devices.carried_quality(s, "PRY") >= pq else ("" if world.mode == "base" else tr(" (no tool)"))], s, "pry", c, "")
		if Devices.lockpick_result(map, c) != "":
			_ctx_add(_ctx, tr("Pick the lock%s") % ("" if Devices.carried_quality(s, "LOCKPICK") > 0 else ("" if world.mode == "base" else tr(" (no lockpick)"))), s, "lockpick", c, "")
	# stairs, ladders, ramps (a ladder that goes both ways: both)
	if map.has_levels() and not map.is_lift(c):
		if map.goes_up(c) and map.stair_target(c, 1).x >= 0:
			_ctx_add(_ctx, tr("Go up"), s, "stairs_up", c, "")
		if map.goes_down(c) and map.stair_target(c, -1).x >= 0:
			_ctx_add(_ctx, tr("Go down"), s, "stairs_down", c, "")
	# what the tile itself offers: harvest, forage, cut through, clear, crack, take down
	var cur_kind: String = str(dz.get("kind", "")) if dz != null else ""
	for kind in TileActions.kinds_at(world, c):
		if kind == cur_kind:
			continue
		var needs: String = TileActions.needs_text(kind)
		var verb: String = {"harvest": tr("Harvest the %s"), "forage": tr("Forage in the %s"), "hacksaw": tr("Saw through the %s"), "boltcut": tr("Cut the %s"),
			"oxytorch": tr("Cut the %s with a torch"), "clear": tr("Clear the %s"), "crack": tr("Crack the %s"), "takedown": tr("Take down the %s")}[kind] % TileActions.target_name(world, c)
		_ctx_add(_ctx, verb + (" (%s)" % needs if needs != "" else ""), s, "tile:" + kind, c, "")
	if map.bash_info(c) != null and (map.has_furn(c) or map.move_cost(c) <= 0 or map.is_door(c) or world.choppable(c)):
		var need_b := int(map.bash_info(c).info.bash.get("str_min", 10))
		var have_b := int(s.bash_power())
		_ctx_add(_ctx, tr("Smash the %s%s") % [title, "" if have_b > need_b else tr(" (too tough)")], s, "smash", c, "")
	# robots and turrets: switch one on here, or switch off one of ours
	var ally = world.ally_at(c)
	if ally != null:
		_ctx_add(_ctx, tr("Switch off the %s") % Content.tr_name(ally.mtype.get("name", "bot")), s, "bot_off", c, "")
	elif map.passable_s(c) and world.vehicle_at(c) == null:
		var seen_b := {}
		for it in s.inventory:
			if not seen_b.has(it.id) and Bots.is_bot(it.id):
				seen_b[it.id] = true
				_ctx_add(_ctx, tr("Switch on the %s here (%d%% friendly)") % [Bots.bot_name(it.id), int(round(Bots.friendly_chance(s, it.id) * 100.0))], s, "bot_on", c, it.id)
	if TileActions.can_deploy_at(world, c):
		var seen_d := {}
		for it in s.inventory:
			if not seen_d.has(it.id) and TileActions.deploys(it.id) != "":
				seen_d[it.id] = true
				_ctx_add(_ctx, tr("Set up the %s here") % Content.item_name(it.id), s, "deploy", c, it.id)
	if world.mineable(c):
		_ctx_add(_ctx, tr("Cancel mining") if world.designations.has(world.map.idx(c)) else tr("Mine"), s, "mine", c, "")
	if world.traps.has(map.idx(c)):
		_ctx_add(_ctx, tr("Take the %s apart") % Devices.trap_name(world.traps[map.idx(c)].id), s, "disarm", c, "")
	elif map.passable_s(c):
		for it in s.inventory:
			if Devices.trap_for_item(it.id) != "":
				_ctx_add(_ctx, tr("Set a %s here") % Content.item_name(it.id), s, "settrap", c, it.id)
	if map.is_door(c):
		var what := tr("Open the curtains") if map.ter_id(c).contains("curtain") else tr("Open the %s") % map.ti(c).name.to_lower()
		_ctx_add(_ctx, what, s, "open", c, "")
	if map.is_open_door(c):
		var shut: String = map.ti(c).close
		var what := tr("Draw the curtains") if shut.contains("curtain") else tr("Close the %s") % map.ti(c).name.to_lower()
		_ctx_add(_ctx, what, s, "close", c, "")


## Things anyone can do from here, with nobody selected: a vehicle's
## screen, taking over one of its automatic turrets.
## A programmable autopilot: drive the vehicle yourself from where you are
##, like an automatic turret's "Control".
func _autopilot_ctx(hv, c: Vector2i, s) -> void:
	if hv.world == null or hv.world.mode != "base" and hv.bandit:
		return
	for i in hv.parts.size():
		var ap: Dictionary = hv.parts[i]
		if VParts.has_flag(ap.id, "AUTOPILOT") and not hv.broken(ap):
			var why := "" if hv.powered else tr(" (no power)")
			if hv.driver != null:
				why = tr(" (%s is driving)") % hv.driver.sname
			_ctx_add_any(_ctx, tr("Use the %s autopilot%s") % [hv.vname, why], s, "veh_control:%d" % i, c, "")
			if why != "":
				_ctx.set_item_disabled(_ctx.item_count - 1, true)
			return


func _free_ctx(c: Vector2i) -> bool:
	var any := _free_tile_ctx(c)
	var hv = world.vehicle_at(c)
	if hv == null or not is_instance_valid(hv):
		return any
	_ctx_add_any(_ctx, tr("Vehicle info: %s") % hv.vname, null, "veh_screen", c, "")
	_autopilot_ctx(hv, c, null)
	var hm = hv.mount_at_cell(c)
	if hm != null:
		for i in hv.parts.size():
			var tp: Dictionary = hv.parts[i]
			if tp.mount == hm and VSys.auto_turrets(hv).has(tp):
				_ctx_add_any(_ctx, tr("Control the %s%s") % [VParts.pname(tp.id), "" if hv.powered else tr(" (no power)")], null, "veh_control:%d" % i, c, "")
				if not hv.powered:
					_ctx.set_item_disabled(_ctx.item_count - 1, true)
	return true


## Orders for anyone, on the tile itself: mark jobs (harvest, chop, take
## apart, mine) for whoever's free, keep a fire burning, look at what's
## lying here. True if it added anything.
func _free_tile_ctx(c: Vector2i, dry: bool = false, inspect: bool = true) -> bool:
	var map = world.map
	var n0: int = _ctx.item_count if _ctx != null and not dry else 0
	var out: Array = []
	var dz = world.designations.get(map.idx(c))
	var cur_kind: String = str(dz.get("kind", "")) if dz != null else ""
	if world.mode == "base":
		for kind in TileActions.kinds_at(world, c):
			if kind == cur_kind:
				continue
			var verb: String = {"harvest": tr("Harvest the %s"), "forage": tr("Forage in the %s"), "hacksaw": tr("Saw through the %s"), "boltcut": tr("Cut the %s"),
				"oxytorch": tr("Cut the %s with a torch"), "clear": tr("Clear the %s"), "crack": tr("Crack the %s"), "takedown": tr("Take down the %s")}[kind] % TileActions.target_name(world, c)
			out.append([tr("Mark to ") + verb.substr(0, 1).to_lower() + verb.substr(1), "mark:" + kind])
		if world.choppable(c) and cur_kind != "chop":
			out.append([tr("Mark to chop down the %s") % map.ti(c).name.to_lower(), "mark:chop"])
		if world.mineable(c):
			out.append([tr("Cancel mining") if cur_kind == "mine" else tr("Mark to mine"), "mine"])
		var dplan: Dictionary = Construction.demolish_plan(map, c) if dz == null and world.blueprint_at(c) == null and not world.mineable(c) else {}
		if not dplan.is_empty():
			var tname: String = (map.fi(c).name if map.has_furn(c) else map.ti(c).name).to_lower()
			if dplan.mode == "deconstruct":
				# the tools Cataclysm's deconstruct recipe asks for
				var dq: Array = []
				for g in Req.resolve(dplan.con).qualities:
					var alts: PackedStringArray = []
					for q in g:
						alts.append("%s %d" % [Req.quality_name(str(q.id)), int(q.level)])
					dq.append(tr(" or ").join(alts))
				out.append([tr("Mark to dismantle the %s%s") % [tname, (" (" + ", ".join(dq) + ")") if not dq.is_empty() else ""], "mark:demolish"])
			else:
				out.append([tr("Mark to smash the %s") % tname, "mark:demolish"])
	if Fire.is_hearth(map, c):
		out.append([(tr("Let the fire die out") if world.hearths.has(map.idx(c)) else tr("Keep the fire burning")), "keep_fire"])
	if dry:
		return not out.is_empty() or not map.items_at(c).is_empty()
	for e in out:
		_ctx_add_any(_ctx, e[0], null, e[1], c, "")
	# a look at what's lying here
	if inspect:
		var tally := _tile_view(map.items_at(c))
		for id in tally:
			_ctx_add_any(_ctx, tr("Inspect %s") % _tally_name(id, tally[id], false), null, "inspect", c, id)
	return _ctx.item_count > n0


## Is there anything to offer at c with nobody selected?
func has_free_actions(c: Vector2i) -> bool:
	return world.vehicle_at(c) != null or world.blueprint_at(c) != null or world.designations.has(world.map.idx(c)) or _free_tile_ctx(c, true)


## The one of them nearest to c (on foot first).
func _nearest_of(group: Array, c: Vector2i):
	var best = null
	var bd := INF
	for g in group:
		var d: float = Vector2(g.cell() - c).length() + (6.0 if g.in_vehicle != null else 0.0) + (3.0 if g.controlled else 0.0)
		if d < bd:
			bd = d
			best = g
	return best


## Right-click with several survivors selected: what they can all do.
func open_group_context(group: Array, c: Vector2i) -> void:
	group = group.filter(func(g): return is_instance_valid(g) and g.alive and g in world.survivors)
	if group.is_empty():
		return
	if _ctx != null:
		_ctx.queue_free()
	_ctx = PopupMenu.new()
	_ctx.window_input.connect(_ctx_wheel)
	_ctx.popup_hide.connect(func(): _ctx_shut = Engine.get_process_frames())
	_ctx_actions.clear()
	add_child(_ctx)
	var map = world.map
	var title: String = map.fi(c).name if map.has_furn(c) else map.ti(c).name
	var hv = world.vehicle_at(c)
	if hv != null:
		title = hv.vname
	_ctx.add_separator(tr("%d survivors → %s") % [group.size(), title])
	var foe = _enemy_at(c)
	if foe != null:
		_ctx_add_any(_ctx, tr("Attack the %s  (everyone)") % _enemy_name(foe), group, "grp_attack", c, str(foe.get_instance_id()))
	var bp = world.blueprint_at(c)
	var dz = world.designations.get(map.idx(c))
	if bp != null or dz != null:
		_ctx_add_any(_ctx, tr("Cancel: %s") % (bp.label() if bp != null else _order_name(dz)), null, "cancel_order", c, "")
	var riding: Array = group.filter(func(g): return g.in_vehicle != null and is_instance_valid(g.in_vehicle))
	if hv != null:
		var outside: Array = group.filter(func(g): return g.in_vehicle != hv)
		if not outside.is_empty() and hv.free_seat(false) >= 0:
			_ctx_add_any(_ctx, tr("Get into the %s") % hv.vname, group, "grp_board", c, "")
		if riding.any(func(g): return g.in_vehicle == hv):
			_ctx_add_any(_ctx, tr("Leave the %s") % hv.vname, group, "grp_leave", c, "")
		_free_ctx(c)
	else:
		if map.passable_s(c) and map.move_cost(c) > 0:
			_ctx_add_any(_ctx, tr("Walk here"), group, "grp_walk", c, "")
		var drives := {}
		for g in riding:
			if g.in_vehicle.driver == g and g.in_vehicle.why_not_drivable() == "":
				drives[g.in_vehicle] = g
		for vh in drives:
			_ctx_add_any(_ctx, tr("Drive here (%s)") % vh.vname if drives.size() > 1 else tr("Drive here"), group, "grp_drive", c, str(world.vehicles.find(vh)))
	# everything one of them could do here: the nearest does it (smashing,
	# throwing and filling containers: all of them)
	var lead = _nearest_of(group, c)
	_ctx_group = group
	if lead != null:
		var _n0: int = _ctx.item_count
		_ctx.add_separator(tr("Nearest: %s") % lead.sname.get_slice(" ", 0))
		var n1: int = _ctx.item_count
		if hv != null:
			_systems_ctx(lead, hv, c)
			_stow_ctx(lead, hv, c)
		else:
			_tile_entries(lead, c, dz)
		if _ctx.item_count == n1:
			_ctx.remove_item(n1 - 1)
	if hv == null:
		_free_tile_ctx(c, false, lead == null)
	_ctx.id_pressed.connect(_on_ctx)
	_ctx.position = Vector2i(get_viewport().get_mouse_position())
	_ctx.popup()


func _group_action(a: Array) -> void:
	var group: Array = a[0].filter(func(g): return is_instance_valid(g) and g.alive)
	var c: Vector2i = a[2]
	match str(a[1]):
		"grp_board":
			var hv = world.vehicle_at(c)
			if hv != null:
				world.group_sel = group
				world.group_board(hv)
		"grp_leave":
			var hv2 = world.vehicle_at(c)
			var n := 0
			for g in group:
				if g.in_vehicle == hv2 and hv2 != null:
					if absf(hv2.v) > 1.5:
						continue
					if hv2.driver == g:
						hv2.ai = {"goal": Vector2i(-1, -1)}
					hv2.unboard(g)
					n += 1
			if n == 0 and hv2 != null:
				Game.note("other", tr("The vehicle is moving too fast."))
		"grp_walk":
			var walkers: Array = []
			for g in group:
				if g.in_vehicle != null and is_instance_valid(g.in_vehicle):
					var vh = g.in_vehicle
					if absf(vh.v) > 1.5:
						continue
					if vh.driver == g:
						vh.ai = {"goal": Vector2i(-1, -1)}
					vh.unboard(g)
				walkers.append(g)
			world.group_sel = walkers
			world.group_goto(c)
			world.group_sel = group
		"grp_drive":
			var vi := int(a[3])
			if vi >= 0 and vi < world.vehicles.size():
				var vh3 = world.vehicles[vi]
				if vh3.driver != null and vh3.driver.controlled:
					Game.set_controlled(null)
				vh3.drive_to(c)
				Game.note("other", tr("The %s is on its way.") % vh3.vname, Color(0.6, 0.85, 1.0))


## Filling, pouring and emptying: water sources, tanks, containers.
func _liquid_ctx(s, c: Vector2i) -> void:
	var map = world.map
	var added := false
	var src := Supplies.source_liquid(map, c)
	var liquids: Array = []
	if src != "":
		liquids.append(src)
	for it in Supplies.flat(map.items_at(c)):
		if Supplies.is_liquid(it.id) and (it.has("in") or not it.has("liquid")) and not it.id in liquids:
			liquids.append(it.id)
	for id in liquids:
		var have: String = "" if id == src else " (%.1f L)" % (Content.item_volume_ml(id, map.count_at(c, id)) / 1000.0)
		if Supplies.room_charges(s.inventory, id) > 0:
			_ctx_add(_ctx, tr("Fill containers with %s%s") % [Content.item_name(id), have], s, "fill", c, id)
		else:
			_ctx.add_item(tr("Fill containers with %s (no empty containers)") % Content.item_name(id), 100000)
			_ctx.set_item_disabled(_ctx.item_count - 1, true)
		added = true
	var seen := {}
	for it in Supplies.flat(s.inventory):
		if it.has("in") and not seen.has(it.id) and Supplies.fits(map, c, it.id, 1) > 0:
			seen[it.id] = true
			_ctx_add(_ctx, tr("Pour %s into the %s") % [Content.item_name(it.id), Supplies.tile_label(map, c)], s, "pour", c, it.id)
			added = true
	var seen_c := {}
	for it in map.items_at(c):
		if seen_c.has(it.id) or Supplies.contents(it).is_empty():
			continue
		seen_c[it.id] = true
		var ml: float = Supplies.held_by(map.items_at(c), it.id)
		if ml > 0.5:
			_ctx_add(_ctx, tr("Empty the %s (pour out %.1f L)") % [Content.item_name(it.id, map.count_at(c, it.id)), ml / 1000.0], s, "empty", c, it.id)
			added = true
	if added:
		_ctx.add_separator()


## Vehicle entries; true when that's all the menu should have (someone
## sitting in a vehicle can only drive it or get out).
func _vehicle_ctx(s, c: Vector2i) -> bool:
	var vh = s.in_vehicle
	if vh != null and is_instance_valid(vh):
		if vh.driver == s:
			var why: String = vh.why_not_drivable()
			if why == "":
				_ctx_add_any(_ctx, tr("Drive here"), s, "veh_drive", c, "")
			else:
				_ctx.add_item(tr("(cannot drive: %s)") % why, 100000)
				_ctx.set_item_disabled(_ctx.item_count - 1, true)
			if absf(vh.v) > 0.1 or not vh.ai.is_empty():
				_ctx_add_any(_ctx, tr("Stop"), s, "veh_stop", c, "")
		if world.vehicle_at(c) == vh:
			_stow_ctx(s, vh, c)
			_systems_ctx(s, vh, c)
		if world.vehicle_at(c) != vh and world.map.passable_s(c) and world.map.move_cost(c) > 0:
			_ctx_add_any(_ctx, tr("Get out and walk here"), s, "veh_walk", c, "")
		if vh.driver == s and VSys.has_part_flag(vh, "HORN"):
			_ctx_add_any(_ctx, tr("Honk the horn"), s, "veh_honk", c, "")
		_ctx_add_any(_ctx, tr("Get out of the %s") % vh.vname, s, "veh_out", c, "")
		_ctx_add_any(_ctx, tr("Vehicle info: %s") % vh.vname, s, "veh_screen", c, "")
		return true
	var hv = world.vehicle_at(c)
	if s.dragging != null and is_instance_valid(s.dragging) and s.dragging != hv:
		_ctx_add_any(_ctx, tr("Let go of the %s") % s.dragging.vname, s, "veh_release", c, "")
	if hv != null and is_instance_valid(hv) and hv.riders.keys().any(func(r): return is_instance_valid(r) and r.alive and r.get("hostile")):
		_ctx.add_item(tr("(bandits in the %s)") % hv.vname, 100001)
		_ctx.set_item_disabled(_ctx.item_count - 1, true)
		_ctx_add_any(_ctx, tr("Vehicle info: %s") % hv.vname, s, "veh_screen", c, "")
		return true
	if hv != null and is_instance_valid(hv):
		_stow_ctx(s, hv, c)
		# the seat on this very tile
		var hm = hv.mount_at_cell(c)
		# load a turret here from their pack, without manning it
		if hm != null and s.in_vehicle != hv:
			for tp in VSys.turrets(hv):
				if tp.mount == hm and not hv.broken(tp):
					var g: Dictionary = s.turret_gun(tp)
					if s.can_reload_turret(tp):
						_ctx_add(_ctx, tr("Reload the %s (%d/%d)") % [VParts.pname(tp.id), int(g.get("loaded", 0)), Gunmods.capacity(g)], s, "reload_turret", c, "")
		if hm != null:
			for i in hv.parts.size():
				var hp: Dictionary = hv.parts[i]
				if hp.mount == hm and VParts.has_flag(hp.id, "SEAT") and not hv.broken(hp) and not hv.riders.values().has(i):
					var wheel: bool = hv.parts_at(hm).any(func(o): return VParts.has_flag(o.id, "CONTROLS"))
					var gun: bool = hv.parts_at(hm).any(func(o): return VParts.has_flag(o.id, "TURRET") and not hv.broken(o))
					_ctx_add(_ctx, tr("Sit here (%s%s)") % [VParts.pname(hp.id), tr(", at the wheel") if wheel and hv.driver == null else (tr(", on the turret") if gun else "")], s, "veh_seat:%d" % i, c, "")
					break
		if hv.free_seat(true) >= 0 and hv.driver == null:
			var why2: String = hv.why_not_drivable()
			_ctx_add(_ctx, tr("Take the wheel of the %s%s") % [hv.vname, "" if why2 == "" else " (%s)" % why2], s, "veh_drive_seat", c, "")
		if hv.free_seat(false) >= 0:
			_ctx_add(_ctx, tr("Get into the %s") % hv.vname, s, "veh_board", c, "")
		# "Grab" (CBN's word): take hold of it, and it's pushed or
		# pulled along as they walk
		if hv.draggable() and hv.dragger == null:
			_ctx_add(_ctx, tr("Grab the %s") % hv.vname, s, "veh_drag", c, "")
		elif hv.dragger == s:
			_ctx_add_any(_ctx, tr("Let go of the %s") % hv.vname, s, "veh_release", c, "")
		_systems_ctx(s, hv, c)
		_ctx_add_any(_ctx, tr("Vehicle info: %s") % hv.vname, s, "veh_screen", c, "")
		_ctx.add_separator()
	return false


## Grid furniture: what the map's grid holds and does, and the
## switch on an appliance (CBN examine "transform": its prompt).
func _power_tile_ctx(s, c: Vector2i) -> void:
	var map = world.map
	if not map.has_furn(c):
		return
	var fid: String = map.furn_id(c)
	var fo: Dictionary = Content.furniture.get(fid, {})
	var act: Array = world.Grid.active_of(fid)
	var sw: bool = str(fo.get("examine_action", "")) == "transform" and Content.furniture.has(str(fo.get("transforms_into", "")))
	var grid_thing: bool = not act.is_empty() or Power.grid_tool(str(fo.get("crafting_pseudo_item", ""))) or fid.contains("grid") or (sw and not Grid_off_targets(fid).is_empty())
	if not grid_thing and not sw:
		return
	var g = world.grid
	if g != null and (not act.is_empty() or grid_thing):
		_ctx.add_item(tr("Power grid: %d / %d kJ · %d W produced · %d W used") % [int(g.total()), int(g.total_capacity()), int(g.made_w), int(g.used_w)], 100001)
		_ctx.set_item_disabled(_ctx.item_count - 1, true)
		if not act.is_empty() and str(act[0]) == "charger":
			var n := 0
			for it in map.items_at(c):
				if Power.rechargeable(it):
					n += 1
			_ctx.add_item(Lang.n("Charging %d battery item here", "Charging %d battery items here", n) % [n], 100002)
			_ctx.set_item_disabled(_ctx.item_count - 1, true)
	if sw:
		var pr: String = str(fo.get("prompt", "")).trim_suffix(".")
		if pr == "":
			pr = (tr("Switch off the %s") if fid.ends_with("_on") or not fid.ends_with("_off") else tr("Switch on the %s")) % [map.fi(c).name]
		_ctx_add(_ctx, pr, s, "switch", c, "")


## Furniture an appliance turns into when it's switched (CBN transforms).
func Grid_off_targets(fid: String) -> Array:
	var fo: Dictionary = Content.furniture.get(fid, {})
	var out: Array = []
	var t := str(fo.get("transforms_into", ""))
	if t != "" and not world.Grid.active_of(t).is_empty():
		out.append(t)
	return out


## Power: run the engine as a generator, plug into the map's
## grid with a jumper cable at a cable connector, refuel from storage.
func _power_veh_ctx(s, hv, c: Vector2i, pi: int) -> void:
	var st: Dictionary = hv.stats()
	var alt: bool = hv.parts.any(func(p): return VParts.has_flag(str(p.id), "ALTERNATOR") and not hv.broken(p))
	if st.engines > 0 and alt and hv.driver == null:
		var gen: bool = hv.parts.any(func(p): return str(p.id).contains("generator"))
		var what: String = "generator" if gen else "engine"
		if hv.run_parked:
			_ctx_add(_ctx, tr("Switch off the %s's %s") % [hv.vname, "generator" if gen else "engine"], s, "veh_act:genstop:%d" % pi, c, "")
		else:
			_ctx_add(_ctx, tr("Start the %s's %s%s") % [hv.vname, what, "" if not hv.stats().fuel_types.is_empty() else ""], s, "veh_act:genstart:%d" % pi, c, "")
	var g = world.grid
	if g != null and VSys.battery_cap(hv) > 0.0:
		for e in cable_options(s, hv):
			_ctx_add(_ctx, e.text, s, "veh_cable:%d:%d" % [pi, e.idx] if e.idx >= 0 else "veh_act:unplug:%d" % pi, c, "")
			if not e.ok:
				_ctx.set_item_disabled(_ctx.item_count - 1, true)
	if not VSys.tanks(hv).is_empty() and world.mode == "base":
		_ctx_add_any(_ctx, tr("Refuel the %s from storage") % hv.vname, null, "veh_refuel", c, "")


## Cabling (CBN jumper cable, heavy-duty cable): to the grid at a cable
## connector, or to another vehicle; and disconnecting. For menus:
## [{"text", "ok", "idx" (into Grid.targets, -1 = disconnect), "target"}]
func cable_options(s, hv) -> Array:
	var g = world.grid
	var out: Array = []
	if g == null:
		return out
	if g.is_linked(hv):
		out.append({"text": tr("Disconnect the %s from %s") % [hv.vname, g.link_text(hv)], "ok": true, "idx": -1, "target": null})
	var ts: Array = g.targets(hv)
	var shown := 0
	for i in ts.size():
		var t: Dictionary = ts[i]
		if (t.kind == "grid" and g.links.has(hv.uid)) or shown >= 4:
			continue
		var src: Dictionary = g.find_cable(s, [hv, t.veh], t.dist)
		var what: String = tr("the grid (cable connector, %.0f tiles)") % t.dist if t.kind == "grid" else tr("the %s (%.0f tiles)") % [t.veh.vname, t.dist]
		var why := ""
		if src.is_empty():
			var best: int = g.best_cable_len(s, [hv, t.veh])
			why = tr(" (needs a cable)") if best == 0 else tr(" (needs a cable longer than %d tiles)") % best
		else:
			why = tr(" with a %s%s") % [Content.item_name(str(src.id)), {"pack": "", "vehicle": tr(" from its cargo"), "storage": tr(" from storage")}.get(src.from, "")]
		out.append({"text": tr("Connect the %s to %s%s") % [hv.vname, what, why], "ok": not src.is_empty(), "idx": i, "target": t})
		shown += 1
	if g.connectors.is_empty() and not g.links.has(hv.uid):
		out.append({"text": tr("Connect the %s to the grid (needs a cable connector)") % hv.vname, "ok": false, "idx": -2, "target": null})
	return out


## Locks, tanks, pumps, siphoning, bike racks, turrets.
func _systems_ctx(s, hv, c: Vector2i) -> void:
	var hm = hv.mount_at_cell(c)
	var pi := -1
	if hm != null:
		for i in hv.parts.size():
			if hv.parts[i].mount == hm:
				pi = i
				break
	if pi < 0:
		pi = 0
	if hv.locked and s.in_vehicle != hv:
		var crow: bool = Devices.carried_quality(s, "PRY") > 0
		_ctx_add(_ctx, tr("Pry the %s's doors open%s") % [hv.vname, "" if crow else tr(" (needs a prying tool)")], s, "veh_act:pry:%d" % pi, c, "")
		if not crow:
			_ctx.set_item_disabled(_ctx.item_count - 1, true)
	_autopilot_ctx(hv, c, s)
	if hm != null:
		var hose: bool = s.has_item("hose") if s.has_method("has_item") else false
		for i in hv.parts.size():
			var tp: Dictionary = hv.parts[i]
			if tp.mount != hm or hv.broken(tp):
				continue
			if VParts.tank_ml(tp.id) > 0.0 and float(tp.fuel) > 0.0 and str(tp.fuel_id) != "":
				var ok: bool = VSys.has_part_flag(hv, "FAUCET") or hose or Content.items.has(str(tp.fuel_id)) and Supplies.is_liquid(str(tp.fuel_id))
				if ok:
					_ctx_add(_ctx, tr("Fill containers from the %s (%s, %.1f L)") % [VParts.pname(tp.id), Content.item_name(str(tp.fuel_id)), float(tp.fuel) / 1000.0], s, "veh_act:drain:%d" % i, c, "")
			if VParts.has_flag(tp.id, "TURRET") and Content.is_gun(VParts.part_item(tp.id)) and VSys.auto_turrets(hv).has(tp):
				_ctx_add_any(_ctx, tr("Control the %s%s") % [VParts.pname(tp.id), "" if hv.powered else tr(" (no power)")], s, "veh_control:%d" % i, c, "")
				if not hv.powered:
					_ctx.set_item_disabled(_ctx.item_count - 1, true)
	_power_veh_ctx(s, hv, c, pi)
	# a gas pump in reach
	if not VSys.tanks(hv).is_empty() and not VSys.pumps_near(hv).is_empty():
		_ctx_add(_ctx, tr("Refuel the %s at the pump") % hv.vname, s, "veh_act:pump:%d" % pi, c, "")
	# siphon its fuel into another vehicle nearby (CBN: with a hose)
	var has_fuel: bool = VSys.tanks(hv).any(func(p): return float(p.fuel) > 0.0 and str(p.fuel_id) != "water" and str(p.fuel_id) != "water_clean")
	if has_fuel:
		for o in world.vehicles:
			if o == hv or o.parts.is_empty() or o.center_point().distance_to(hv.center_point()) > world.map.T * 10.0 or VSys.tanks(o).is_empty():
				continue
			var hose2: bool = s.has_item("hose") if s.has_method("has_item") else false
			_ctx_add(_ctx, tr("Siphon fuel into the %s%s") % [o.vname, "" if hose2 else tr(" (needs a hose)")], s, "veh_siphon:%d:%d" % [world.vehicles.find(o), pi], c, "")
			if not hose2:
				_ctx.set_item_disabled(_ctx.item_count - 1, true)
	# bike racks
	for b in VSys.rackable_near(hv):
		_ctx_add(_ctx, tr("Put the %s on the %s's bike rack") % [b.vname, hv.vname], s, "veh_rack:%d:%d" % [world.vehicles.find(b), pi], c, "")
	for i in hv.racked.size():
		_ctx_add(_ctx, tr("Take the %s off the bike rack") % str(hv.racked[i].get("name", "bike")), s, "veh_unrack:%d" % i, c, "")


## A cargo space on this tile with things in it: take them out (into their
## pack, as much as they can carry).
func _unstow_ctx(s, hv, c: Vector2i) -> void:
	var hm = hv.mount_at_cell(c)
	if hm == null:
		return
	for i in hv.parts.size():
		var cp: Dictionary = hv.parts[i]
		if cp.mount != hm or VParts.cargo_l(cp.id) <= 0.0 or cp.items.is_empty():
			continue
		if VSys.cargo_locked(hv, cp):
			_ctx.add_item(tr("(the %s's %s is locked)") % [hv.vname, VParts.pname(cp.id)], 100002)
			_ctx.set_item_disabled(_ctx.item_count - 1, true)
			continue
		var counts := {}
		var used := 0.0
		for it in cp.items:
			used += Content.item_volume_ml(str(it.id), int(it.n)) / 1000.0
		for e in Supplies.view(cp.items):   # (a filled container as what's in it)
			counts[e.id] = int(counts.get(e.id, 0)) + (1 if e.has("loaded") else int(e.n))
		var sub := PopupMenu.new()
		_ctx_add_any(sub, tr("Take everything"), s, "veh_unstow:%d:*" % i, c, "")
		sub.add_separator()
		var ids: Array = counts.keys()
		ids.sort_custom(func(x, y): return Content.item_name(x).naturalnocasecmp_to(Content.item_name(y)) < 0)
		for id in ids:
			_ctx_add_any(sub, "%s%s" % [Content.item_name(id, counts[id]), " ×%d" % counts[id] if counts[id] > 1 else ""], s, "veh_unstow:%d:%s" % [i, id], c, "")
		sub.id_pressed.connect(_on_ctx)
		_ctx.add_submenu_node_item(tr("Take out of the %s (%s, %.0f/%.0f L)") % [hv.vname, VParts.pname(cp.id), used, VParts.cargo_l(cp.id)], sub)


## A cargo space on this tile: pack things from their pack into it.
func _stow_ctx(s, hv, c: Vector2i) -> void:
	_unstow_ctx(s, hv, c)
	var hm = hv.mount_at_cell(c)
	if hm == null:
		return
	var held = s.inventory[s.wield] if s.wield >= 0 and s.wield < s.inventory.size() else null
	for i in hv.parts.size():
		var cp: Dictionary = hv.parts[i]
		if cp.mount != hm or hv.broken(cp) or VParts.cargo_l(cp.id) <= 0.0 or VSys.cargo_locked(hv, cp):
			continue
		var counts := {}
		for e in Supplies.view(s.inventory.filter(func(x): return not is_same(x, held))):
			counts[e.id] = int(counts.get(e.id, 0)) + (1 if e.has("loaded") else int(e.n))
		if counts.is_empty():
			return
		var used := 0.0
		for it in cp.items:
			used += Content.item_volume_ml(str(it.id), int(it.n)) / 1000.0
		var sub := PopupMenu.new()
		_ctx_add_any(sub, tr("Pack everything"), s, "veh_stow:%d:*" % i, c, "")
		sub.add_separator()
		var ids: Array = counts.keys()
		ids.sort_custom(func(x, y): return Content.item_name(x).naturalnocasecmp_to(Content.item_name(y)) < 0)
		for id in ids:
			_ctx_add_any(sub, "%s%s" % [Content.item_name(id, counts[id]), " ×%d" % counts[id] if counts[id] > 1 else ""], s, "veh_stow:%d:%s" % [i, id], c, "")
		sub.id_pressed.connect(_on_ctx)
		_ctx.add_submenu_node_item(tr("Pack into the %s (%s, %.0f/%.0f L)") % [hv.vname, VParts.pname(cp.id), used, VParts.cargo_l(cp.id)], sub)
		return


func _vehicle_action(a: Array) -> bool:
	var s = a[0]
	var c: Vector2i = a[2]
	match str(a[1]):
		"veh_drive":
			if s.in_vehicle != null:
				if s.controlled:
					Game.set_controlled(null)
				s.in_vehicle.drive_to(c)
				Game.note("other", tr("%s drives the %s over there.") % [s.sname, s.in_vehicle.vname], Color(0.6, 0.85, 1.0))
		"veh_stop":
			if s.in_vehicle != null:
				s.in_vehicle.ai = {"goal": Vector2i(-1, -1)}
		"veh_out":
			if s.in_vehicle != null:
				var vh = s.in_vehicle
				vh.ai = {"goal": Vector2i(-1, -1)} if vh.driver == s else vh.ai
				if absf(vh.v) > 1.5:
					Game.note("other", tr("The vehicle is moving too fast."))
				else:
					vh.unboard(s)
		"veh_screen":
			var vh2 = s.in_vehicle if s.in_vehicle != null else world.vehicle_at(c)
			if vh2 != null:
				open_vehicles(vh2)
		"veh_release":
			s.release_drag()
		"veh_walk":
			if s.in_vehicle != null:
				var vw = s.in_vehicle
				if absf(vw.v) > 1.5:
					Game.note("other", tr("The vehicle is moving too fast."))
					return true
				if vw.driver == s:
					vw.ai = {"goal": Vector2i(-1, -1)}
				if s.controlled:
					Game.set_controlled(null)
				vw.unboard(s)
				s.give_order(Jobs.OrderJob.new("goto", c))
		"veh_honk":
			if s.in_vehicle != null:
				VSys.honk(s.in_vehicle)
		"veh_drive_seat", "veh_board", "veh_drag":
			var hv = world.vehicle_at(c)
			if hv == null:
				return true
			var how: String = {"veh_drive_seat": "drive", "veh_board": "board", "veh_drag": "drag"}[a[1]]
			if s.controlled:
				if Vector2(c - s.cell()).length() > 1.6 and how == "drag" and hv.mounts().any(func(m): return Vector2(hv.mount_cell(m) - s.cell()).length() <= 1.6):
					pass   # (any part of it within reach will do to grab it)
				elif Vector2(c - s.cell()).length() > 1.6:
					Game.note("other", tr("That is too far away."))
					return true
				var j = Jobs.VehicleUseJob.new(hv, how)
				j.walk_fail = true
				j.step(s, 0.0)
			else:
				s.give_order(Jobs.VehicleUseJob.new(hv, how))
		_:
			if str(a[1]).begins_with("veh_unstow:"):
				var hv4 = world.vehicle_at(c)
				if hv4 == null and s.in_vehicle != null:
					hv4 = s.in_vehicle
				var pi4 := int(str(a[1]).get_slice(":", 1))
				if hv4 == null or pi4 < 0 or pi4 >= hv4.parts.size():
					return true
				var what4 := str(a[1]).get_slice(":", 2)
				if s.controlled:
					if s.in_vehicle != hv4 and s.position.distance_to(hv4.mount_point(hv4.parts[pi4].mount)) > s.T() * 1.6:
						Game.note("other", tr("That is too far away."))
						return true
					Jobs.VehicleUnstowJob.unstow(s, hv4, hv4.parts[pi4], what4)
				else:
					s.give_order(Jobs.VehicleUnstowJob.new(hv4, hv4.parts[pi4], what4))
				return true
			if str(a[1]).begins_with("veh_stow:"):
				var hv3 = world.vehicle_at(c)
				var pi := int(str(a[1]).get_slice(":", 1))
				if hv3 == null or pi < 0 or pi >= hv3.parts.size():
					return true
				var what := str(a[1]).get_slice(":", 2)
				var sj = Jobs.VehicleStowJob.new(hv3, hv3.parts[pi], what)
				if s.controlled:
					if s.in_vehicle != hv3 and s.position.distance_to(hv3.mount_point(hv3.parts[pi].mount)) > s.T() * 1.6:
						Game.note("other", tr("That is too far away."))
						return true
					Jobs.VehicleStowJob.stow(s, hv3, hv3.parts[pi], what)
				else:
					s.give_order(sj)
				return true
			var act_s := str(a[1])
			if act_s.begins_with("pump_veh:"):
				var vi := int(act_s.get_slice(":", 1))
				if vi >= 0 and vi < world.vehicles.size():
					var pv = world.vehicles[vi]
					var pj = Jobs.VehicleActJob.new(pv, pv.parts[0], "pump")
					if s.controlled:
						Jobs.VehicleActJob.do_act(s, pv, pv.parts[0], "pump", null)
					else:
						s.give_order(pj)
				return true
			if act_s.begins_with("veh_act:") or act_s.begins_with("veh_siphon:") or act_s.begins_with("veh_rack:") or act_s.begins_with("veh_control:") or act_s.begins_with("veh_unrack:") or act_s.begins_with("veh_cable:"):
				var hvx = world.vehicle_at(c) if s.in_vehicle == null or world.vehicle_at(c) != null else s.in_vehicle
				if hvx == null:
					return true
				var bits := act_s.split(":")
				var job = null
				match bits[0]:
					"veh_act":
						var pidx := int(bits[2])
						if pidx < 0 or pidx >= hvx.parts.size():
							return true
						job = Jobs.VehicleActJob.new(hvx, hvx.parts[pidx], bits[1])
					"veh_siphon", "veh_rack":
						var oi := int(bits[1])
						var pidx2 := int(bits[2])
						if oi < 0 or oi >= world.vehicles.size() or pidx2 >= hvx.parts.size():
							return true
						var ov = world.vehicles[oi]
						# siphoning: the fuel goes from this one into the other
						job = Jobs.VehicleActJob.new(ov, ov.parts[0], "siphon", hvx) if bits[0] == "veh_siphon" else Jobs.VehicleActJob.new(hvx, hvx.parts[pidx2], "rack", ov)
					"veh_cable":
						var ts: Array = world.grid.targets(hvx)
						var ti2 := int(bits[2])
						if ti2 < 0 or ti2 >= ts.size():
							return true
						job = Jobs.VehicleActJob.new(hvx, hvx.parts[clampi(int(bits[1]), 0, hvx.parts.size() - 1)], "plug", ts[ti2])
					"veh_unrack":
						var nv = VSys.unrack(hvx, int(bits[1]))
						if nv != null:
							Game.note("other", tr("%s takes the %s off the rack.") % [s.sname, nv.vname], Color(0.75, 0.9, 1.0))
						return true
					"veh_control":
						var ti := int(bits[1])
						if ti >= 0 and ti < hvx.parts.size():
							var cpu = VSys.cpu_for(hvx, hvx.parts[ti])
							Game.set_controlled(cpu)
						return true
				if job != null:
					if s.controlled:
						if s.in_vehicle == null and Vector2(c - s.cell()).length() > 1.6:
							Game.note("other", tr("That is too far away."))
							return true
						Jobs.VehicleActJob.do_act(s, job.veh, job.part, job.act, job.other)
					else:
						s.give_order(job)
				return true
			if str(a[1]).begins_with("veh_seat:"):
				var hv2 = world.vehicle_at(c)
				if hv2 == null:
					return true
				var si := int(str(a[1]).get_slice(":", 1))
				if s.controlled:
					if Vector2(c - s.cell()).length() > 1.6:
						Game.note("other", tr("That is too far away."))
						return true
					var j2 = Jobs.VehicleUseJob.new(hv2, "seat", si)
					j2.walk_fail = true
					j2.step(s, 0.0)
				else:
					s.give_order(Jobs.VehicleUseJob.new(hv2, "seat", si))
				return true
			return false
	return true


func _ctx_add(menu_: PopupMenu, text: String, s, action: String, c: Vector2i, id: String) -> void:
	var idx := _ctx_actions.size()
	_ctx_actions.append([s, action, c, id])
	if _ctx_group.size() > 1 and action in GROUP_ALL:
		text += tr("  (everyone)")
	menu_.add_item(text, idx)
	if s.controlled and action != "inspect" and Vector2(c - s.cell()).length() > 1.6:
		menu_.set_item_disabled(menu_.item_count - 1, true)   # under direct control: only what's in reach


## A tile action from the context menu: marked as an order and done by this
## survivor now (straight away under direct control, if they have the tool).
## Where the stairs come out, a step off them (standing on the stairs
## themselves isn't where anyone means to go).
func _off_stairs(t: Vector2i) -> Vector2i:
	var map = world.map
	for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1)]:
		var p: Vector2i = t + d
		if map.in_bounds(p) and map.same_level(p, t) and map.move_cost(p) > 0 and map.passable_s(p) and not map.goes_up(p) and not map.goes_down(p) \
				and map.region(p) == map.region(t):
			return p
	return t


func _tile_order(s, c: Vector2i, kind: String) -> void:
	if not TileActions.can(world, c, kind):
		return
	var tn: Dictionary = TileActions.needs(kind)
	if s.controlled:
		if Vector2(c - s.cell()).length() > 1.6:
			Game.note("other", tr("That is too far away."))
			return
		if not Jobs.ToolFetch.new(tn.quals, tn.tools).missing(s).is_empty():
			Game.note("other", tr("%s needs %s for that.") % [s.sname, TileActions.needs_text(kind)], Color(1, 0.75, 0.5))
			return
		s.attack_cd = 1.5
		TileActions.finish(world, c, kind, s)
		return
	if not world.designate(c, kind):
		return
	var d: Dictionary = world.designations[world.map.idx(c)]
	s.forced = d
	s._cancel_job()
	var j = world.jobs.forced_job(s)
	if j != null:
		s.job = j
		s.job_text = j.label
	Sound.ui("menu_move")


## The mechanic work queued on the vehicle at a tile: the job on that part if
## there is one, else the vehicle's first.
func _veh_task_at(c: Vector2i):
	var vh = world.vehicle_at(c)
	if vh == null:
		return null
	var first = null
	for bp in world.blueprints:
		if bp is Jobs.VehicleTask and bp.veh == vh:
			if bp.cell == c:
				return bp
			if first == null:
				first = bp
	return first


func _order_name(d: Dictionary) -> String:
	if TileActions.ORDER_NAME.has(str(d.get("kind", ""))):
		return tr(TileActions.ORDER_NAME[str(d.kind)])
	match str(d.get("kind", "")):
		"chop":
			return tr("chop tree")
		"mine":
			return "mine"
		"trap":
			return tr("set trap")
	return tr("take apart")


## Like _ctx_add, but works with nobody selected (for Cancel).
func _ctx_add_any(menu_: PopupMenu, text: String, s, action: String, c: Vector2i, id: String) -> void:
	_ctx_actions.append([s, action, c, id])
	menu_.add_item(text, _ctx_actions.size() - 1)


func _on_ctx(idx: int) -> void:
	if idx < 0 or idx >= _ctx_actions.size():
		return
	var a: Array = _ctx_actions[idx]
	if a[1] == "cancel_order":
		world.cancel_order_at(a[2])
		return
	if a[1] == "veh_refuel":
		var rv = world.vehicle_at(a[2])
		if rv != null:
			world.queue_refuel(rv)
		return
	if a[1] in ["attack_enemy", "grp_attack"]:
		var foe = instance_from_id(int(a[3])) if is_instance_id_valid(int(a[3])) else null
		if foe != null and foe.alive:
			var who: Array = a[0] if a[0] is Array else [a[0]]
			for g in who:
				if is_instance_valid(g) and g.alive and not g.controlled:
					g.attack_order(foe)
		return
	if str(a[1]).begins_with("grp_"):
		_group_action(a)
		return
	if a[0] == null and (a[1] == "veh_screen" or str(a[1]).begins_with("veh_control:")):
		var hv = world.vehicle_at(a[2])
		if hv == null:
			return
		if a[1] == "veh_screen":
			open_vehicles(hv)
		else:
			var ti := int(str(a[1]).get_slice(":", 1))
			if ti >= 0 and ti < hv.parts.size():
				Game.set_controlled(VSys.cpu_for(hv, hv.parts[ti]))
		return
	if a[1] == "inspect":
		open_inspect(a[3])
		return
	if a[1] == "butcher_mark":
		var on: bool = not world.butcher_marked(a[2], a[3])
		world.mark_butcher(a[2], a[3], on)
		Game.note("other", (tr("Marked for butchering.") if on else tr("Unmarked for butchering.")), Color(0.7, 0.9, 0.7))
		Sound.ui("menu_move")
		return
	if str(a[1]).begins_with("mark:"):
		var kind: String = str(a[1]).substr(5)
		if world.designate(a[2], kind):
			Game.note("other", tr("Marked."), Color(0.7, 0.9, 0.7))
			Sound.ui("menu_move")
		return
	if a[1] == "mine" or a[1] == "keep_fire":
		_ctx_do(a)
		return
	if a[0] == null or not is_instance_valid(a[0]) or not a[0].alive:
		return
	if _ctx_group.size() > 1 and str(a[1]).begins_with("stairs_"):
		# everyone: up or down together (the one you control, if next to it)
		var t: Vector2i = world.map.stair_target(a[2], 1 if a[1] == "stairs_up" else -1)
		var walkers: Array = []
		for g in _ctx_group:
			if not is_instance_valid(g) or not g.alive or g.in_vehicle != null:
				continue
			if g.controlled:
				_ctx_do([g, a[1], a[2], ""])
			else:
				walkers.append(g)
		if t.x >= 0 and not walkers.is_empty():
			var was: Array = world.group_sel
			world.group_sel = walkers
			world.group_goto(_off_stairs(t))
			world.group_sel = was
		return
	if _ctx_group.size() > 1 and a[1] in GROUP_ALL:
		for g in _ctx_group:
			if not is_instance_valid(g) or not g.alive or g.in_vehicle != null:
				continue
			var id: String = a[3]
			if a[1] == "throw":
				id = Throwing.wielded_id(g)
				if id == "":
					continue
			if a[1] == "smash" and g.bash_power() <= 0:
				continue
			_ctx_do([g, a[1], a[2], id])
		return
	_ctx_do(a)


func _ctx_do(a: Array) -> void:
	if str(a[1]).begins_with("veh_") and _vehicle_action(a):
		return
	if a[1] == "bot_on" or a[1] == "bot_off":
		var bot = world.ally_at(a[2]) if a[1] == "bot_off" else null
		if a[1] == "bot_off" and bot == null:
			return
		if a[0].controlled:
			if Vector2(a[2] - a[0].cell()).length() > 1.6:
				Game.note("other", tr("That is too far away."))
				return
			if bot != null:
				world.deactivate_ally(bot, a[0])
			else:
				Bots.activate(world, a[0], a[3], a[2])
			return
		a[0].give_order(Jobs.BotJob.new(a[2], a[3], bot))
		return
	if a[1] == "force_veh":
		var vt = _veh_task_at(a[2])
		if vt == null:
			return
		var who = a[0]
		if who.controlled:
			Game.set_controlled(null)
		who.forced = vt
		who._cancel_job()
		who.job_think = 0.0
		var vj = world.jobs.forced_job(who)
		if vj != null:
			who.job = vj
			who.job_text = vj.label
			Game.note("other", tr("%s is on it.") % who.sname, Color(0.6, 0.85, 1.0))
		Sound.ui("menu_move")
		return
	if a[1] == "force":
		var t = world.blueprint_at(a[2])
		if t == null:
			t = world.designations.get(world.map.idx(a[2]))
		if t == null:
			return
		var who = a[0]
		if who.controlled:
			Game.set_controlled(null)
		who.forced = t
		who._cancel_job()
		who.job_think = 0.0
		var j = world.jobs.forced_job(who)
		if j != null:
			who.job = j
			who.job_text = j.label
			Game.note("other", tr("%s is on it.") % who.sname, Color(0.6, 0.85, 1.0))
		Sound.ui("menu_move")
		return
	if a[1] == "inspect":
		open_inspect(a[3])
		return
	if a[1] == "disassemble":
		_disassemble(a[0], a[3])
		return
	if a[1] == "butcher":
		var who = a[0]
		var bj = world.jobs.butcher_job_for(who, a[2], a[3])
		if bj is String:
			Game.note("other", tr("%s cannot do that: %s.") % [who.sname, bj], Color(1, 0.75, 0.5))
			return
		if who.controlled:
			Game.set_controlled(null)
		who._cancel_job()
		who.job = bj
		who.job_text = bj.label
		Game.note("other", "%s: %s." % [who.sname, tr("full butchery") if bj.mode == "full" else tr("quick butchery")], Color(0.6, 0.85, 1.0))
		Sound.ui("menu_move")
		return
	if str(a[1]).begins_with("tile:"):
		_tile_order(a[0], a[2], str(a[1]).substr(5))
		return
	if a[1] == "mine":
		var mi: int = world.map.idx(a[2])
		if world.designations.has(mi):
			world.designations.erase(mi)
		else:
			world.designate(a[2], "mine")
		return
	if a[1] == "keep_fire":
		var k: int = world.map.idx(a[2])
		if world.hearths.has(k):
			world.hearths.erase(k)
			Game.note("other", tr("The %s will be left to burn out.") % world.map.fi(a[2]).name)
		else:
			world.hearths[k] = true
			Game.note("other", tr("The %s will be kept burning.") % world.map.fi(a[2]).name, Color(1, 0.8, 0.5))
		return
	if a[1] == "stairs_up" or a[1] == "stairs_down":
		var dz := 1 if a[1] == "stairs_up" else -1
		if a[0].controlled:
			if Vector2(a[2] - a[0].cell()).length() > 1.6:
				Game.note("other", tr("That is too far away."))
				return
			a[0].take_stairs_at(a[2], dz)
			return
		var t: Vector2i = world.map.stair_target(a[2], dz)
		if t.x < 0:
			Game.note("other", tr("The way is blocked."))
			return
		a[0].give_order(Jobs.OrderJob.new("goto", _off_stairs(t)))
		return
	if a[1] == "talk":
		var npc = world.neutral_at(a[2])
		if npc == null:
			return
		if a[0].controlled:
			if Vector2(a[2] - a[0].cell()).length() > 1.6:
				Game.note("other", tr("That is too far away."))
				return
			var r: String = NpcAi.talk(world, npc, a[0])
			if r != "":
				Game.note("other", r, Color(0.7, 0.9, 1.0))
		else:
			a[0].give_order(Jobs.TalkJob.new(npc))
		return
	if a[0].controlled:
		# under direct control: do it right away if it's within reach
		if a[1] == "goto":
			return
		if Vector2(a[2] - a[0].cell()).length() > 1.6:
			Game.note("other", tr("That is too far away."))
			return
		if a[1] == "fill":
			Jobs.PourJob.fill_now(a[0], a[2], a[3])
			return
		if a[1] == "throw":
			if Vector2(a[2] - a[0].cell()).length() > Throwing.max_range(a[0], a[3]):
				Game.note("other", tr("That is too far to throw."))
			else:
				Throwing.throw_wielded(world, a[0], a[2])
			return
		if a[1] == "pour":
			Jobs.PourJob.pour_now(a[0], a[2], a[3])
			return
		# (done on the spot, as with the interact key: a job that takes a
		# while (prying, a gate, setting a trap) used to get one step and stop)
		var j = Jobs.OrderJob.new(a[1], a[2], a[3])
		j.phase = 2
		var r: int = j.step(a[0], 0.0)
		var guard := 0
		while r == Jobs.RUNNING and guard < 1200 and a[1] in ["reload_turret", "gate", "gate_open", "gate_close", "cardreader", "pry", "lockpick", "light", "extinguish", "disarm", "settrap", "deploy", "fitmod"]:
			r = j.step(a[0], 0.1)
			guard += 1
		a[0].working = false
		a[0].doing = false
		return
	if a[1] == "read":
		var rj = Jobs.ReadJob.new(a[2], a[3])
		rj.kind = "order"
		a[0].give_order(rj)
		return
	if a[1] == "play":
		# an instrument: played for everyone in earshot; a game: taken out
		# and played, and others on a break can join in
		if Jobs.PlayFromJob.instrument_idx(a[3]) >= 0:
			a[0].give_order(Jobs.PlayFromJob.new(a[2], a[3]))
		else:
			var gj = Jobs.GameJob.new({"cell": a[2], "id": a[3]})
			gj.kind = "order"
			a[0].give_order(gj)
		return
	if str(a[1]).begins_with("bio_charge:"):
		var cell_it = null
		for it in world.map.items.get(world.map.idx(a[2]), []):
			if str(it.id) == a[3] and int(it.get("loaded", 0)) > 0:
				cell_it = it
				break
		if cell_it == null:
			Game.note("other", tr("That battery cell is flat."), Color(1, 0.75, 0.5))
			return
		var fj = Jobs.BionicFuelJob.new(str(a[1]).substr(11), "battery", a[2])
		fj.cell_item = cell_it
		fj.kind = "order"
		a[0].give_order(fj)
		return
	if a[1] == "install_cbm":
		var pl: Dictionary = Surgery.plan(world, a[0], a[3])
		if str(pl.why) != "":
			Game.note("other", tr("%s cannot have the %s installed: %s.") % [a[0].sname, Content.item_name(a[3]), str(pl.why)], Color(1, 0.75, 0.5))
			return
		a[0].give_order(Jobs.SurgeryJob.new(a[2], a[3], pl, Surgery.find(world)))
		return
	if a[1] == "play_carried":
		for it in a[0].inventory + a[0].worn:
			if str(it.id) == a[3]:
				load("res://scripts/game/use_actions.gd").use(a[0], it, Jobs.PlayFromJob.instrument_idx(a[3]), a[0].worn.has(it))
				return
		return
	if a[1] == "throw":
		a[0].give_order(Jobs.ThrowJob.new(a[2]))
	elif a[1] == "fill":
		a[0].give_order(Jobs.PourJob.new(a[2], null, a[3]))
	elif a[1] == "pour":
		a[0].give_order(Jobs.PourJob.new(null, a[2], a[3]))
	elif a[1] == "light" and Fire.is_hearth(world.map, a[2]):
		a[0].give_order(Jobs.FireJob.new(a[2]))
	else:
		a[0].give_order(Jobs.OrderJob.new(a[1], a[2], a[3]))
	Sound.ui("menu_move")


func open_team_orders() -> void:
	var v := _open_popup(tr("Team orders"))
	var opts := [["follow", tr("Follow me")], ["stay", tr("Stay here")], ["resume", tr("Back to work")]]
	if world.mode == "expedition":
		opts = [["follow", tr("Follow me")], ["stay", tr("Stay here")], ["work", tr("Work")]]
	opts.append(["fire_at_will", tr("Fire at will")] if world.hold_fire else ["hold_fire", tr("Hold fire")])
	opts.append(["defend", tr("Defend")] if world.team_stance == "aggressive" else ["attack", tr("Attack")])
	for o in opts:
		var ob := UI.button(o[1], func():
			world.team_order(o[0])
			close_popup())
		if o[0] == "hold_fire":
			ob.tooltip_text = tr("Only controlled survivors will shoot.")
		elif o[0] == "attack":
			ob.tooltip_text = tr("Followers go after any enemy in sight, until Back to work.")
		elif o[0] == "defend":
			ob.tooltip_text = tr("Followers hold their ground and fight what comes in range.")
		v.add_child(ob)


## Esc menu: resume, save, load, settings, guide, main menu, quit.
func open_game_menu() -> void:
	var v := _open_popup(tr("Menu"))
	Game.paused = true
	Game.speed_changed.emit()
	var perma: bool = Difficulty.permadeath()
	for e in [[tr("Resume"), func(): close_popup()],
			[tr("Save"), func():
				if perma:
					main.perma_save("menu")
					Game.note("other", tr("Game saved."), Color(0.6, 0.75, 0.6))
					close_popup()
				else:
					_open_saves("save")],
			[tr("Load"), func(): _open_saves("load")],
			[tr("Settings"), open_settings],
			[tr("How to Play"), open_help],
			[tr("Main Menu"), func(): main.show_main_menu()],
			[tr("Quit"), func():
				if not Game.game_over:
					main.perma_save("quit")
				get_tree().quit()]]:
		var b := UI.button(e[0], e[1])
		b.custom_minimum_size = Vector2(220, 36)
		b.add_theme_font_size_override("font_size", UI.fs(16))
		v.add_child(b)
	if Game.game_over:
		v.get_child(2).disabled = true   # nothing to save
	if perma:
		v.get_child(3).disabled = true   # (no going back to an older save)
		v.get_child(3).tooltip_text = tr("Loading is disabled in permadeath.")
		var pl := UI.label(tr("Permadeath"), 12, Color(1, 0.55, 0.45))
		pl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		v.add_child(pl)


func _open_saves(md: String) -> void:
	var v := _open_popup(tr("Save Game") if md == "save" else tr("Load Game"))
	v.add_child(SavePanel.new(main, md, func():
		if is_instance_valid(self):
			close_popup()))


func open_help() -> void:
	var v := _open_popup(tr("How to Play"))
	v.add_child(Guide.new())


## FPS: frames drawn a second. TPS: world ticks (simulation steps) a second;
## at higher game speeds there are up to 4 a frame (8x makes each one longer).
## Then how fast game time really runs, and the average tick.
func _perf_tick(dt: float) -> void:
	if perf_label == null or not Settings.debug_mode or world == null or not is_instance_valid(world):
		return
	_perf_t += dt
	_perf_frames += 1
	if _perf_t < 0.5:
		return
	var ticks: int = world.tick_count - _perf_ticks
	var us: int = world.tick_usec - _perf_us
	if ticks < 0 or us < 0:   # (another world: off to a raid or back)
		ticks = 0
		us = 0
	var sim: float = world.sim_t - _perf_sim
	if ticks == 0 or sim < 0.0:
		sim = 0.0
	perf_label.text = "FPS %d · TPS %d · x%.1f · tick %.1f ms" % [roundi(_perf_frames / _perf_t), roundi(ticks / _perf_t), sim / _perf_t, (us / 1000.0 / ticks) if ticks > 0 else 0.0]
	_perf_sim = world.sim_t
	_perf_ticks = world.tick_count
	_perf_us = world.tick_usec
	_perf_frames = 0
	_perf_t = 0.0


func set_debug_mode(on: bool) -> void:
	Settings.debug_mode = on
	Settings.save()
	if not on and profiler != null and is_instance_valid(profiler):
		toggle_profiler()
	if perf_label != null:
		perf_label.visible = on
	if debug_btn != null:
		debug_btn.visible = on
	if not on and menu_name == "Debug":
		close_menus()
	if world != null and is_instance_valid(world):
		world.set_see_all(Settings.debug_reveal)   # only while in debug mode


func _unhandled_key_input(ev: InputEvent) -> void:
	if ev is InputEventKey and ev.pressed and not ev.echo and ev.is_action_pressed("debug_mode"):
		set_debug_mode(not Settings.debug_mode)
		Game.note("other", tr("Debug mode %s.") % ("on" if Settings.debug_mode else "off"), Color(1, 0.6, 0.4))
		get_viewport().set_input_as_handled()
	elif ev is InputEventKey and ev.pressed and not ev.echo and ev.is_action_pressed("profiler") and Settings.debug_mode:
		toggle_profiler()
		get_viewport().set_input_as_handled()


## The in-game profiler (debug mode: F3, a click on the FPS line,
## or Debug → Profiler).
var profiler: Control = null


func toggle_profiler() -> void:
	if profiler != null and is_instance_valid(profiler):
		profiler.queue_free()
		profiler = null
		load("res://scripts/core/prof.gd").on = false
		return
	if not Settings.debug_mode:
		return
	profiler = ProfilerPanel.new(self)
	add_child(profiler)
	profiler.anchor_left = 1.0
	profiler.anchor_right = 1.0
	profiler.offset_left = -556.0
	profiler.offset_right = -8.0
	profiler.offset_top = 66.0
	profiler.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	Game.dlog("profile", "Profiler opened")


func jump_to(c: Vector2i) -> void:
	if world.map != null and world.map.in_bounds(c):
		world.camera.position = world.map.center(c)


const LOG_CATS := [["all", "All"], ["alert", "Alerts"], ["combat", "Combat"], ["events", "Events"], ["skills", "Skills"], ["other", "Other"]]   # tr
var _log_cat := "all"


## Message history (L), newest first, with category filters and search.
func open_log() -> void:
	var v := _open_popup(tr("Log"), "log")
	if _log_cat == "debug" and not Settings.debug_mode:
		_log_cat = "all"
	var bar := UI.hbox(4)
	v.add_child(bar)
	var sc := ScrollContainer.new()
	sc.custom_minimum_size = Vector2(640, 420)
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var list := UI.vbox(1)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(list)
	var q := LineEdit.new()
	q.placeholder_text = tr("Search…")
	q.custom_minimum_size.x = 160
	q.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var fill := func():
		UI.clear(list)
		var n := 0
		var qq := q.text.strip_edges().to_lower()
		if _log_cat == "debug":
			var cols := {"error": Color(1, 0.45, 0.4), "script": Color(1, 0.55, 0.35), "warning": Color(1, 0.85, 0.45), "shader": Color(0.9, 0.6, 1), "data": Color(0.7, 0.8, 0.9),
				"stderr": Color(1, 0.6, 0.5), "print": UI.DIM, "system": Color(0.6, 0.85, 1), "save": Color(0.6, 0.9, 0.7), "raid": Color(0.85, 0.8, 0.6), "event": Color(0.95, 0.75, 0.55),
				"horde": Color(0.95, 0.6, 0.5), "survivor": Color(0.75, 0.9, 0.75), "vehicle": Color(0.7, 0.8, 1), "settings": Color(0.8, 0.8, 0.9), "difficulty": Color(0.9, 0.8, 1)}
			for i in range(Game.debug_log.size() - 1, -1, -1):
				var e: Dictionary = Game.debug_log[i]
				if _debug_problems and not e.kind in PROBLEM_KINDS:
					continue
				var full := "%s [%s] %s%s" % [e.time, e.kind, e.text, ("  (%s)" % e.where) if str(e.where) != "" else ""]
				if qq != "" and not full.to_lower().contains(qq):
					continue
				var dl := UI.label(full, 11, cols.get(e.kind, UI.TEXT))
				dl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
				dl.custom_minimum_size.x = 600
				list.add_child(dl)
				n += 1
				if n >= 600:
					break
			if n == 0:
				list.add_child(UI.label(tr("No errors or warnings."), 12, UI.DIM))
			return
		for i in range(Game.log.size() - 1, -1, -1):
			var e: Dictionary = Game.log[i]
			if _log_cat != "all" and e.cat != _log_cat:
				continue
			if qq != "" and not str(e.text).to_lower().contains(qq):
				continue
			var h := UI.hbox(6)
			var tl := UI.label(str(e.time), 11, UI.DIM)
			tl.custom_minimum_size.x = 92
			h.add_child(tl)
			var ml := UI.label(str(e.text), 12, e.color)
			ml.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			ml.custom_minimum_size.x = 470
			ml.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			h.add_child(ml)
			if e.cell.x >= 0:
				var cell: Vector2i = e.cell
				h.add_child(UI.button(tr("Show"), func(): jump_to(cell)))
			list.add_child(h)
			n += 1
			if n >= 400:
				break
		if n == 0:
			list.add_child(UI.label(tr("No messages."), 12, UI.DIM))
	var cats: Array = LOG_CATS.duplicate()
	if Settings.debug_mode:
		cats.append(["debug", tr("Debug")])
	for c in cats:
		var b := UI.button(c[1], func():
			_log_cat = c[0]
			fill.call(), true)
		b.button_pressed = _log_cat == c[0]
		b.toggled.connect(func(on):
			if on:
				for o in bar.get_children():
					if o is Button and o != b:
						o.set_pressed_no_signal(false))
		bar.add_child(b)
	q.text_changed.connect(func(_text): fill.call())
	bar.add_child(q)
	if Settings.debug_mode:
		var cp := UI.button(tr("Copy"), func():
			var lines: PackedStringArray = []
			for e in Game.debug_log:
				lines.append("%s [%s] %s %s" % [e.time, e.kind, e.text, e.where])
			DisplayServer.clipboard_set("\n".join(lines)))
		bar.add_child(cp)
		# only problems, or everything the game logged
		var pb := UI.button(tr("Problems only"), func(): pass, true)
		pb.button_pressed = _debug_problems
		pb.tooltip_text = tr("Only errors and warnings")
		pb.toggled.connect(func(on):
			_debug_problems = on
			fill.call())
		bar.add_child(pb)
		var of := UI.button(tr("Log file"), func():
			OS.shell_open(ProjectSettings.globalize_path(Game.LOG_DIR)))
		of.tooltip_text = ProjectSettings.globalize_path(Game.log_path)
		bar.add_child(of)
	v.add_child(sc)
	fill.call()


var _debug_problems := false
const PROBLEM_KINDS := ["error", "warning", "script", "shader", "data", "stderr"]


func open_settings() -> void:
	var v := _open_popup(tr("Settings"))
	v.add_child(SettingsPanel.new(main, set_debug_mode))


func show_joiner(d: Dictionary) -> void:
	Game.paused = true
	Game.speed_changed.emit()
	var v := _open_popup(tr("A stranger at the gate"))
	joiner_popup = popup
	v.add_child(UI.label(tr("%s, %s, asks to join.") % [d.name, d.profession.to_lower()], 14))
	var desc := UI.label(d.description, 12, UI.DIM)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.custom_minimum_size.x = 560
	v.add_child(desc)
	v.add_child(UI.label(tr("STR %d  DEX %d  INT %d  PER %d") % [d.stats.str, d.stats.dex, d.stats.int, d.stats.per], 13))
	var sk: PackedStringArray = []
	for k in d.skills:
		if int(d.skills[k]) > 0:
			sk.append("%s %d" % [Content.tr_name(Content.skills.get(k, {}).get("name", k)), int(d.skills[k])])
	v.add_child(UI.label(tr("Skills: ") + ", ".join(sk), 12))
	var kit: PackedStringArray = []
	for e in d.kit:
		kit.append(Content.item_name(str(e.item)))
	var kl := UI.label(tr("Carrying: ") + (", ".join(kit) if kit.size() > 0 else tr("very little")), 12, UI.DIM)
	kl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	kl.custom_minimum_size.x = 560
	v.add_child(kl)
	var imp: String = world.events.impression(d)
	if imp != "":
		var il := UI.label(imp, 12, Color(0.85, 0.8, 0.6))
		il.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		il.custom_minimum_size.x = 560
		v.add_child(il)
	var h := UI.hbox(8)
	# answer first: closing the popup on its own counts as turning them away
	h.add_child(UI.button(tr("Accept"), func():
		world.events.answer(true)
		close_popup()
		Game.paused = false
		Game.speed_changed.emit()))
	h.add_child(UI.button(tr("Refuse"), func():
		world.events.answer(false)
		close_popup()
		Game.paused = false
		Game.speed_changed.emit()))
	v.add_child(h)


func show_game_over() -> void:
	var v := _open_popup(tr("Outpost 6 has fallen"))
	v.add_child(UI.label(tr("Survived %.1f days.") % Game.days_since_arrival(), 14))
	v.add_child(UI.button(tr("Start again"), func(): main.restart()))


# ------------------------------------------------------------- updating

func _on_message(text: String, color: Color) -> void:
	var l := UI.label(text, 13, color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = 470
	l.add_theme_constant_override("outline_size", 4)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	l.set_meta("t", 14.0)
	# messages about a place (a death, a bite, a party coming back) jump there on click
	var last: Dictionary = Game.log[Game.log.size() - 1] if Game.log.size() > 0 else {}
	if not last.is_empty() and last.text == text and last.cell.x >= 0:
		var cell: Vector2i = last.cell
		l.text = text + "  ▸"
		l.mouse_filter = Control.MOUSE_FILTER_STOP
		l.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		l.gui_input.connect(func(ev):
			if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
				jump_to(cell))
	log_box.add_child(l)
	while log_box.get_child_count() > 7:
		var c := log_box.get_child(0)
		log_box.remove_child(c)
		c.queue_free()


func _on_control_changed() -> void:
	ctrl_panel.visible = Game.controlled != null
	_refresh_info(true)
	_refresh_survivors()


func _refresh_speed() -> void:
	var eff := Game.effective_speed()
	speed_btns[0].text = tr("Resume") if Game.paused else tr("Pause")
	for i in range(1, speed_btns.size()):
		var s: int = Game.speeds[i - 1]
		speed_btns[i].disabled = Game.controlled != null and s != 1
		speed_btns[i].modulate = Color(1, 0.9, 0.5) if (not Game.paused and (eff == s)) else Color.WHITE
	paused_label.visible = Game.paused and is_visible_in_tree()   # (its layer ignores the HUD being hidden)
	if emergency_btn != null:
		emergency_btn.set_pressed_no_signal(world.emergency)
		emergency_btn.modulate = Color(1, 0.45, 0.4) if world.emergency else Color.WHITE


var hover_panel: PanelContainer = null
var hover_label: Label = null
var _hover_cell := Vector2i(-99, -99)
var _hover_t := 0.0


## Tile name, actors and items under the mouse.
var _hover_refresh := 0.0


func _update_hover(dt: float) -> void:
	if hover_panel == null:
		hover_panel = UI.panel()
		hover_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hover_panel.z_index = 50
		hover_label = UI.label("", 12)
		hover_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hover_panel.add_child(hover_label)
		add_child(hover_panel)
	var vp := get_viewport()
	var over_ui := vp.gui_get_hovered_control() != null
	var mpos := vp.get_mouse_position()
	for p in [menu, popup, info, surv_panel, inspect_panel, menu_holder]:
		if p != null and is_instance_valid(p) and p is Control and p.is_visible_in_tree() and p.get_global_rect().has_point(mpos):
			over_ui = true
	var map = world.map
	if map == null or over_ui or world.sel_drag or (_ctx != null and is_instance_valid(_ctx) and _ctx.visible) or not Settings.ui_sizes.get("hover_info", true):
		hover_panel.visible = false
		_hover_cell = Vector2i(-99, -99)
		return
	var c: Vector2i = map.cell_at(world.get_global_mouse_position())
	if not map.in_bounds(c) or not world.has_seen(c):
		hover_panel.visible = false   # nothing to say about unexplored ground
		return
	if c != _hover_cell:
		_hover_cell = c
		_hover_t = 0.0
		hover_panel.visible = false
		return
	_hover_t += dt
	if _hover_t < float(Settings.ui_sizes.get("hover_delay", 0.6)):
		return
	_hover_refresh -= dt
	if not hover_panel.visible or _hover_refresh <= 0.0:
		_hover_refresh = 0.5   # (twice a second, not every frame of each second's first quarter)
		var lines: PackedStringArray = []
		var head: String = map.ti(c).name
		if map.has_furn(c):
			head = tr("%s on %s") % [map.fi(c).name, map.ti(c).name]
		lines.append(head)
		var rec: Dictionary = Recreation.of("f", map.furn_id(c)) if map.has_furn(c) else Recreation.of("t", map.ter_id(c))
		if not rec.is_empty():
			lines.append(Recreation.describe(rec))
		for a in world.all_actors():
			if a.alive and a.cell() == c:
				var an: String = a.sname if a.get("sname") != null else Content.tr_name(a.mtype.get("name", "monster"))
				if a.get("dmg_mult") != null and float(a.dmg_mult) > 1.01:
					an += tr(" (a compressed horde: hits like several)")
				lines.append("● " + an)
		var hbp = world.blueprint_at(c)
		if hbp != null:
			var bst: String = world.jobs.bp_status(hbp)
			lines.append(tr("Planned: %s") % hbp.label() + ((" — " + bst) if bst != "" else ""))
		# (a filled container as what's in it; what's shut in a safe or crate on a
		# raid isn't known till someone looks)
		var tally := {} if not world.site.is_empty() and world.renderer.hides_items(c) else _tile_view(map.items_at(c))
		var order: Array = tally.keys()
		for id in order.slice(0, 14):
			lines.append("  " + _tally_name(id, tally[id]))
		if order.size() > 14:
			lines.append(tr("  … and %d more") % (order.size() - 14))
		if Settings.debug_mode:
			lines.append("[%d,%d] %s%s" % [c.x, c.y, map.ter_id(c), (" / " + map.furn_id(c)) if map.has_furn(c) else ""])
			# (which mod each came from)
			var srcs: PackedStringArray = []
			var tsrc: String = Content.source_text("terrain", map.ter_id(c))
			if tsrc != "":
				srcs.append("%s: %s" % [map.ti(c).name, tsrc])
			if map.has_furn(c):
				var fsrc: String = Content.source_text("furniture", map.furn_id(c))
				if fsrc != "":
					srcs.append("%s: %s" % [map.fi(c).name, fsrc])
			for a in world.all_actors():
				if a.alive and a.cell() == c and a.get("mid") != null:
					var msrc: String = Content.source_text("monster", str(a.mid))
					if msrc != "":
						srcs.append("%s (%s): %s" % [Content.tr_name(a.mtype.get("name", a.mid)), a.mid, msrc])
			for s in srcs:
				lines.append(tr("from ") + s)
			if map.trace.has(map.idx(c)):
				lines.append(tr("from ") + str(map.trace[map.idx(c)]))
		hover_label.text = "\n".join(lines)
		hover_panel.size = Vector2.ZERO
	hover_panel.visible = true
	var mp := vp.get_mouse_position() + Vector2(18, 18)
	var vs := vp.get_visible_rect().size
	mp.x = min(mp.x, vs.x - hover_panel.size.x - 4)
	mp.y = min(mp.y, vs.y - hover_panel.size.y - 4)
	hover_panel.position = mp


# ------------------------------------------------- moving panels by their title

var _movables := {}     # key -> [panel (what you grab), control that moves]
var _move_drag: Array = []
var _holder_home := Vector4.ZERO


## Lets a panel be dragged by its title strip; the offset is remembered.
func _movable(grab: Control, mover: Control, key: String) -> void:
	_movables[key] = [grab, mover]
	if mover == menu_holder:
		if _holder_home == Vector4.ZERO:
			_holder_home = Vector4(menu_holder.offset_left, menu_holder.offset_top, menu_holder.offset_right, menu_holder.offset_bottom)
		menu_holder.offset_left = _holder_home.x
		menu_holder.offset_top = _holder_home.y
		menu_holder.offset_right = _holder_home.z
		menu_holder.offset_bottom = _holder_home.w
	var d = Settings.ui_sizes.get("pos:" + key)
	if typeof(d) == TYPE_VECTOR2:
		_shift(mover, d)
		(func(): _keep_on_screen(grab, mover)).call_deferred()


func _shift(c: Control, d: Vector2) -> void:
	c.offset_left += d.x
	c.offset_right += d.x
	c.offset_top += d.y
	c.offset_bottom += d.y


func _keep_on_screen(grab: Control, mover: Control) -> void:
	if not is_instance_valid(grab) or not is_instance_valid(mover):
		return
	var vp := get_viewport_rect().size
	var r := grab.get_global_rect()
	var fix := Vector2.ZERO
	fix.x = clamp(r.position.x, 40.0 - r.size.x, vp.x - 40.0) - r.position.x
	fix.y = clamp(r.position.y, 0.0, vp.y - 30.0) - r.position.y
	if fix != Vector2.ZERO:
		_shift(mover, fix)


static func _grabbable(c: Control) -> bool:
	return not (c is BaseButton or c is LineEdit or c is TextEdit or c is Range or c is ItemList or c is Tree or c is RichTextLabel or c is TabBar)


func _input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT:
		if not ev.pressed:
			if not _move_drag.is_empty():
				var k: String = _move_drag[2]
				if is_instance_valid(_move_drag[0]):
					var moved: Vector2 = _move_drag[0].get_global_rect().position - _move_drag[5]
					Settings.ui_sizes["pos:" + k] = Vector2(Settings.ui_sizes.get("pos:" + k, Vector2.ZERO)) + moved
				Settings.save()
				_move_drag = []
				get_viewport().set_input_as_handled()
			return
		# forget panels that were freed (assigning one to a typed variable errors)
		for k in _movables.keys():
			if not is_instance_valid(_movables[k][0]) or not is_instance_valid(_movables[k][1]):
				_movables.erase(k)
		var hov: Control = get_viewport().gui_get_hovered_control()
		if hov == null or not _grabbable(hov):
			return
		for k in _movables.keys():
			# untyped first: assigning a freed panel to a typed variable errors
			var gv = _movables[k][0]
			var mv = _movables[k][1]
			if not is_instance_valid(gv) or not is_instance_valid(mv):
				_movables.erase(k)
				continue
			var g: Control = gv
			if not g.is_visible_in_tree():
				continue
			var r := g.get_global_rect()
			if r.has_point(ev.position) and ev.position.y < r.position.y + 30.0 and (hov == g or g.is_ancestor_of(hov)):
				var m: Control = mv
				_move_drag = [g, m, k, ev.position, Vector4(m.offset_left, m.offset_top, m.offset_right, m.offset_bottom), r.position]
				get_viewport().set_input_as_handled()
				return
	elif ev is InputEventMouseMotion and not _move_drag.is_empty():
		if not is_instance_valid(_move_drag[1]) or not is_instance_valid(_move_drag[0]):
			_move_drag = []
			return
		var m: Control = _move_drag[1]
		var o: Vector4 = _move_drag[4]
		var d: Vector2 = ev.position - _move_drag[3]
		m.offset_left = o.x + d.x
		m.offset_top = o.y + d.y
		m.offset_right = o.z + d.x
		m.offset_bottom = o.w + d.y
		_keep_on_screen(_move_drag[0], m)
		get_viewport().set_input_as_handled()


func _process(dt: float) -> void:
	var _p0 := Prof.t()
	_prof_process(dt)
	Prof.add("ui: hud (frame)", _p0)


func _prof_process(dt: float) -> void:
	_update_hover(dt)
	_perf_tick(dt)
	_t -= dt
	for c in log_box.get_children():
		var t: float = c.get_meta("t", 10.0) - dt
		c.set_meta("t", t)
		c.modulate.a = clamp(t / 3.0, 0.0, 1.0)
	if _t > 0.0:
		return
	_t = 0.2
	clock_label.text = Game.clock_text()
	if world.mode == "expedition":
		var kg := 0.0
		var cap := 0.0
		for s in world.survivors:
			kg += s.carried_weight_g() / 1000.0
			cap += s.carry_capacity_g() / 1000.0
		attention_label.text = tr("%.0f/%.0f kg") % [kg, cap]
		attention_label.remove_theme_color_override("font_color")
	else:
		var hd = world.horde
		if Settings.debug_mode:
			attention_label.text = tr("Attn %.1f · %d%%/d%s") % [hd.attention, int(round(hd.chance_per_day(true) * 100.0)), tr(" (grace)") if hd.chance_per_day() == 0.0 and hd.chance_per_day(true) > 0.0 else ""]
		else:
			attention_label.text = tr("Attention: ") + tr(hd.level_name())
		var lc := {"Low": Color(0.7, 0.85, 0.7), "Noticed": Color(0.95, 0.85, 0.5), "High": Color(1.0, 0.6, 0.35), "Very high": Color(1.0, 0.4, 0.35)}
		attention_label.add_theme_color_override("font_color", lc.get(hd.level_name(), Color.WHITE))
	var snow_txt: String = (tr(" · snow %dcm") % int(round(world.env.snow))) if world.env.snow >= 1.0 else ""
	weather_label.text = "%s · %d°C · %s%s" % [world.env.season_name(), int(round(world.env.temperature)), world.env.weather_name(), snow_txt]
	weather_label.tooltip_text = tr("%s, day %d of %d. Each season lasts %d days.") % [world.env.season().capitalize(), world.env.season_day(), int(world.env.season_length()), int(world.env.season_length())]
	var st := ""
	status_label.tooltip_text = ""
	if world.mode == "expedition":
		var left: int = world.monsters.filter(func(m): return not m.animal).size()
		# exact numbers only in debug mode: otherwise a rough idea
		var hs: String = tr("Cleared") if world.site.cleared else ((tr("%d hostiles") % left) if Settings.debug_mode else tr("Hostiles: ") + world.hud_estimate(left))
		var ns: String = (tr("attention %.1f · wave %d%%/h") % [float(world.site.get("attention", 0.0)), int(round(world.wave_chance_per_hour() * 100.0))]) if Settings.debug_mode else tr("attention: ") + world.site_noise_name().to_lower()
		st = "%s · %s · %s" % [world.site.loc.name, hs, ns]
		status_label.tooltip_text = tr("Noise can bring in more enemies.")
		status_label.add_theme_color_override("font_color", Color(0.9, 0.85, 0.6))
		var _c = Game.controlled
		if site_btns.has("Leave"):
			var hostiles: int = world.monsters.filter(func(m): return is_instance_valid(m) and m.alive and m.is_threat()).size()
			# with nothing left to fight you can just go; otherwise walk to the edge first
			site_btns.Leave.disabled = not world.can_leave_site()
			site_btns.Leave.tooltip_text = "" if hostiles == 0 else tr("A survivor must reach the edge of the map to leave.")
			site_btns.Loot.disabled = not world.site.cleared
	elif world.horde_active and world.events.bandits_active and not world.horde.active:
		var bl: int = world.hostiles.filter(func(h): return is_instance_valid(h) and h.alive and h.npc_kind == "bandit").size()
		st = (tr("BANDITS - %d left") % bl) if Settings.debug_mode else tr("BANDITS - ") + world.hud_estimate(bl) + tr(" left")
		status_label.add_theme_color_override("font_color", Color(1, 0.4, 0.35))
	elif world.horde_active:
		var hl: int = world.horde.members.filter(func(m): return is_instance_valid(m) and m.alive).size()
		st = (tr("HORDE - %d left") % hl) if Settings.debug_mode else tr("HORDE - ") + world.hud_estimate(hl) + tr(" left")
		status_label.add_theme_color_override("font_color", Color(1, 0.4, 0.35))
	else:
		st = ""
	if world.map != null and world.map.has_levels() and world.view_z != 0:
		st = floor_name(world.view_z) + ("  ·  " + st if st != "" else "")
	status_label.text = st
	_refresh_survivors()
	_refresh_speed()
	if world.mode == "base" and world.expl != null:
		var lines: PackedStringArray = []
		for g in world.expl.groups:
			var what: String = {"scout": tr("scouting"), "travel": tr("travelling to ") + str(g.get("loc", {}).get("name", "")), "return": tr("coming home"), "scout_return": tr("coming home")}.get(g.kind, tr("away"))
			var who: String = ", ".join(g.members.map(func(x): return x.sname.get_slice(" ", 0)))
			if g.get("walking_out", false):
				lines.append("%s: %s" % [who, tr("setting out")])   # (the clock starts once they're off the map)
			else:
				lines.append("%s: %s, %.1f h" % [who, what, max(0.0, g.until - Game.time) / 3600.0])
		away_label.text = (tr("Away\n") + "\n".join(lines)) if lines.size() > 0 else ""
	_info_t -= 0.2
	if _info_t <= 0.0:
		_info_t = 1.0
		# Rebuilding a panel under the mouse would close its tooltip the
		# moment it opens, so a hovered panel waits until the mouse leaves.
		if not _hovered(info):
			_refresh_info()
		if not _hovered(popup):
			_refresh_popup()
	var s = Game.controlled
	if s != null and is_instance_valid(s):
		var w: Dictionary = s.wielded()
		var wt := tr("Unarmed")
		if not w.is_empty():
			wt = Content.item_name(w.id)
			if w.has("bionic"):
				# a bionic weapon out: its power (shots, for a gun)
				wt += ("   %d / %d kJ" % [int(s.bio_power / 1000.0), int(Bionics.max_power(s) / 1000.0)]) + ((tr("  (%d shots)") % int(w.get("loaded", 0))) if Gunmods.is_gun(w) else "")
			elif Gunmods.is_gun(w):
				var gm: Dictionary = s.gun_mode()
				var ag: Dictionary = s.active_gun()
				if gm.melee:
					wt += "   [%s]   %d / %d" % [Gunmods.mode_label(gm), int(w.loaded), Gunmods.capacity(w)]
				else:
					wt += "   [%s]   %d / %d  (+%d)" % [Gunmods.mode_label(gm), int(ag.loaded), Gunmods.capacity(ag), s.ammo_carried()]
				if Gunmods.modes(w).size() > 1:
					wt += tr("  [V] Fire mode")
				if s.reload_t > 0.0:
					wt += tr("   RELOADING")
		ctrl_label.text = tr("%s — %s   HP %d/%d") % [s.sname, wt, int(s.hp), int(s.max_hp)]


## Take an item apart: this survivor does it now if they can, else it goes
## to the front of the crafting queue.
func _disassemble(who, id: String) -> void:
	var b := Jobs.Batch.new()
	b.dis_id = id
	b.mode = "count"
	b.target = 1
	world.batches.push_front(b)
	var r: Dictionary = b.recipe()
	var why: String = world.jobs.craft_missing(who, r) if who != null and not r.is_empty() else ""
	if who != null and not who.controlled and why == "":
		# this survivor does it now (their task resumes after)
		b.worker = who
		b.status = tr("%s is on it") % who.sname
		who.give_order(Jobs.CraftJob.new(b))
	else:
		Game.note("other", tr("Prioritized: %s%s.") % [b.describe(), (tr(" (%s cannot start yet: %s)") % [who.sname, why]) if why != "" and who != null else ""], Color(0.75, 0.9, 0.7))
