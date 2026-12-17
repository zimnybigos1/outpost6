## Vehicles screen, after CBN's vehicle interaction screen: the vehicle
## drawn tile by tile (front up), the parts on the picked tile in their
## layers, and what can go on it. Install, remove, repair and refuel go in
## a queue for whoever has the Mechanic task (and the skill, tools and
## materials).
extends PanelContainer

const Keybinds = preload("res://scripts/core/keybinds.gd")
const UI = preload("res://scripts/ui/ui.gd")
const V = preload("res://scripts/vehicles/vehicles.gd")
const ToolColors = preload("res://scripts/ui/tool_colors.gd")
const VSys = preload("res://scripts/vehicles/vehicle_systems.gd")
const VehicleCare = preload("res://scripts/game/vehicle_care.gd")
const Zones = preload("res://scripts/game/zones.gd")
const Jobs = preload("res://scripts/game/jobs.gd")
const Vehicle = preload("res://scripts/vehicles/vehicle.gd")
const Paint = preload("res://scripts/vehicles/paint.gd")

var world
var hud
var veh = null
var sel := Vector2i.ZERO
var veh_opt: OptionButton
var grid: Control
var parts_box: VBoxContainer
var mount_lbl: Label
var stats: RichTextLabel
var queue_box: VBoxContainer
var search: LineEdit
var cand_list: ItemList
var cand_detail: RichTextLabel
var install_btn: Button
var cands: Array = []
var picked_pid := ""
var _listed: Array = []
var _refresh_t := 0.0
var frame_opt: OptionButton
var have_cb: CheckBox
var name_edit: LineEdit
var _cycle := {}   # stat -> last mount shown
var sys_box: VBoxContainer
var sys_scroll: ScrollContainer   # (as tall as what it holds, up to a limit: the queue gets the rest)
var _sys_sig := ""
var _show_turrets := false
var repair_btn: Button
var decon_btn: Button
var paint_btn: MenuButton
var park_opt: OptionButton
static var only_have := true
var _frames: Array = []



## The names of the vehicle switches (Vehicles.SWITCH_GROUPS, capitalized), for translation
# tr-begin
const _SWITCH_NAMES := ["Headlights", "Floodlights", "Interior Lights", "Stereo", "Chimes", "Fridge", "Freezer",
	"Heater", "Cameras", "Alarm", "Recharger", "Plow", "Seed Drill", "Reaper", "Scoop", "Water Purifier"]
# tr-end

func _init(w, h) -> void:
	world = w
	hud = h


func _ready() -> void:
	custom_minimum_size = Vector2(1020, 600)
	var v := UI.vbox(6)
	add_child(v)
	var top := UI.hbox(6)
	top.add_child(UI.label(tr("Vehicles"), 16, UI.ACCENT))
	veh_opt = OptionButton.new()
	veh_opt.focus_mode = Control.FOCUS_NONE
	veh_opt.custom_minimum_size.x = 260
	veh_opt.item_selected.connect(func(i): if i < _listed.size(): pick(_listed[i]))
	top.add_child(veh_opt)
	top.add_child(UI.button(tr("Show"), func(): _focus()))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(sp)
	top.add_child(UI.label(tr("New vehicle from"), 13, UI.DIM))
	frame_opt = OptionButton.new()
	frame_opt.focus_mode = Control.FOCUS_NONE
	frame_opt.custom_minimum_size.x = 200
	top.add_child(frame_opt)
	top.add_child(UI.button(tr("Place…"), func(): _place_new()))
	v.add_child(top)
	var row := UI.hbox(10)
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(row)
	# the vehicle, tile by tile
	var gsc := ScrollContainer.new()
	gsc.custom_minimum_size = Vector2(250, 440)
	# (every column and list takes its share of a bigger window)
	gsc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gsc.size_flags_stretch_ratio = 0.7
	grid = MountGrid.new()
	grid.menu = self
	gsc.add_child(grid)
	row.add_child(gsc)
	# the tile's parts and what can go on it
	var mid := UI.vbox(4)
	mid.custom_minimum_size.x = 380
	mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mount_lbl = UI.label("", 13, UI.ACCENT)
	mid.add_child(mount_lbl)
	var psc := ScrollContainer.new()
	psc.custom_minimum_size = Vector2(380, 150)
	psc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parts_box = UI.vbox(2)
	parts_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	psc.add_child(parts_box)
	mid.add_child(psc)
	mid.add_child(UI.label(tr("Install here"), 13, UI.ACCENT))
	var sr := UI.hbox(4)
	search = LineEdit.new()
	search.placeholder_text = tr("Search parts…")
	search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	search.text_changed.connect(func(_t): _fill_cands())
	sr.add_child(search)
	have_cb = CheckBox.new()
	have_cb.text = tr("Owned")
	have_cb.focus_mode = Control.FOCUS_NONE
	have_cb.button_pressed = only_have
	have_cb.toggled.connect(func(b):
		only_have = b
		_fill_cands())
	sr.add_child(have_cb)
	mid.add_child(sr)
	cand_list = ItemList.new()
	cand_list.custom_minimum_size = Vector2(380, 120)
	cand_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cand_list.size_flags_stretch_ratio = 1.4
	cand_list.focus_mode = Control.FOCUS_NONE
	cand_list.item_selected.connect(_on_cand)
	mid.add_child(cand_list)
	cand_detail = RichTextLabel.new()
	cand_detail.bbcode_enabled = true
	cand_detail.fit_content = true
	cand_detail.custom_minimum_size = Vector2(380, 60)
	mid.add_child(cand_detail)
	install_btn = UI.button(tr("Queue install"), func(): _queue_install())
	install_btn.disabled = true
	mid.add_child(install_btn)
	row.add_child(mid)
	# stats and the queue
	var right := UI.vbox(4)
	right.custom_minimum_size.x = 330
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_edit = LineEdit.new()
	name_edit.visible = false
	name_edit.placeholder_text = tr("Vehicle name")
	name_edit.text_submitted.connect(func(_t): _rename_done())
	name_edit.focus_exited.connect(_rename_done)
	right.add_child(name_edit)
	stats = RichTextLabel.new()
	stats.bbcode_enabled = true
	stats.fit_content = true
	stats.custom_minimum_size = Vector2(330, 150)
	stats.meta_clicked.connect(_on_stat)
	stats.tooltip_text = ""
	right.add_child(stats)
	var acts := UI.hbox(4)
	acts.add_child(UI.button(tr("Refuel"), func(): _refuel()))
	acts.add_child(UI.button(tr("Cargo list"), func(): open_cargo_list()))
	acts.add_child(UI.button(tr("Unload cargo"), func(): _unload()))
	acts.add_child(UI.button(tr("Tow"), func(): _tow()))
	cable_btn = MenuButton.new()
	cable_btn.text = tr("Cables…")
	cable_btn.flat = false
	cable_btn.tooltip_text = tr("Connect to the power grid or another vehicle.")
	cable_btn.about_to_popup.connect(_fill_cables)
	cable_btn.get_popup().id_pressed.connect(_on_cable)
	acts.add_child(cable_btn)
	right.add_child(acts)
	# the whole vehicle at once, where it parks, its colour
	var acts2 := UI.hbox(4)
	repair_btn = UI.button(tr("Repair all"), func(): _repair_all())
	acts2.add_child(repair_btn)
	decon_btn = UI.button(tr("Deconstruct"), func(): _deconstruct())
	decon_btn.tooltip_text = tr("Dismantle the vehicle for parts.")
	acts2.add_child(decon_btn)
	paint_btn = MenuButton.new()
	paint_btn.text = tr("Paint…")
	paint_btn.flat = false
	paint_btn.about_to_popup.connect(_fill_paint)
	paint_btn.get_popup().id_pressed.connect(_on_paint)
	acts2.add_child(paint_btn)
	acts2.add_child(UI.label(tr("Park in"), 12, UI.DIM))
	park_opt = OptionButton.new()
	park_opt.custom_minimum_size.x = 140
	park_opt.clip_text = true
	park_opt.tooltip_text = tr("A survivor will drive the vehicle there.")
	park_opt.item_selected.connect(_on_park)
	acts2.add_child(park_opt)
	right.add_child(acts2)
	# electrics, lights, the engine, locks, liquids
	var ssc := ScrollContainer.new()
	ssc.custom_minimum_size = Vector2(330, 40)
	sys_scroll = ssc
	sys_box = UI.vbox(2)
	sys_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ssc.add_child(sys_box)
	right.add_child(ssc)
	right.add_child(UI.label(tr("Queue"), 13, UI.ACCENT))
	var qsc := ScrollContainer.new()
	qsc.custom_minimum_size = Vector2(330, 150)
	qsc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	queue_box = UI.vbox(3)
	queue_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	qsc.add_child(queue_box)
	right.add_child(qsc)
	row.add_child(right)
	_fill_frames()
	_fill_vehicles()
	if veh == null and not _listed.is_empty():
		var near = _listed[0]
		var s = Game.controlled if Game.controlled != null else world.selected
		if s != null and is_instance_valid(s):
			var bd := INF
			for vh in _listed:
				var d: float = vh.center_point().distance_to(s.position)
				if d < bd:
					bd = d
					near = vh
		pick(near)
	_refresh()


func _fill_frames() -> void:
	frame_opt.clear()
	_frames.clear()
	var lst: Array = []
	for pid in Content.vehicle_parts:
		var inf: Dictionary = Content.vehicle_parts[pid]
		if V.location(pid) != "structure" or inf.has("shapes") or inf.get("abstract") != null or not Content.items.has(V.part_item(pid)):
			continue
		# CBN starts a vehicle with an INITIAL_PART (a frame)
		if not V.has_flag(pid, "INITIAL_PART") and not str(pid).ends_with("_cross"):
			continue
		lst.append(pid)
	# one of each (CBN lists every shape of a frame, for its look in ASCII):
	# the cross shape, or the plainest
	var by_key := {}
	for pid in lst:
		var inf2: Dictionary = Content.vehicle_parts[pid]
		var key: String = str(inf2.get("base_part", "")) if inf2.has("base_part") else V.pname(pid)
		var cur = by_key.get(key)
		if cur == null or (str(pid).ends_with("_cross") and not str(cur).ends_with("_cross")) or (not str(cur).ends_with("_cross") and str(pid).length() < str(cur).length()):
			by_key[key] = pid
	var names := {}
	lst = []
	for k in by_key:
		var nm := V.pname(by_key[k])
		if names.has(nm):
			continue
		names[nm] = true
		lst.append(by_key[k])
	var rank := func(pid): return (0 if world.map.total_free(V.part_item(pid)) > 0 else 2) + (0 if V.part_item(pid) == "frame" else 1)
	lst.sort_custom(func(a, b): return rank.call(a) < rank.call(b) or (rank.call(a) == rank.call(b) and V.pname(a) < V.pname(b)))
	for pid in lst:
		var n: int = world.map.total_free(V.part_item(pid))
		frame_opt.add_item("%s (%d)" % [V.pname(pid), n])
		_frames.append(pid)


func _fill_vehicles() -> void:
	veh_opt.clear()
	_listed = world.vehicles.filter(func(x): return is_instance_valid(x) and (world.fog == null or x.visible))
	for vh in _listed:
		veh_opt.add_item("%s (%d%%)" % [vh.vname, int(round(vh.condition() * 100.0))] if not vh.parts.is_empty() else tr("%s (new)") % vh.vname)
	if _listed.is_empty():
		veh_opt.add_item(tr("(no vehicles)"))
	var i := _listed.find(veh)
	if i >= 0:
		veh_opt.select(i)


func pick(vh) -> void:
	veh = vh
	_fill_vehicles()
	if veh != null and not veh.parts.is_empty():
		var c := Vector2i.ZERO
		for m in veh.mounts():
			if V.has_flag(veh.top_part(m).id, "CONTROLS") or veh.parts_at(m).any(func(p): return V.has_flag(p.id, "CONTROLS")):
				c = m
		sel = c if c in veh.mounts() else veh.mounts()[0]
	else:
		sel = Vector2i.ZERO
	_refresh()


func select_mount(m: Vector2i) -> void:
	sel = m
	picked_pid = ""
	_refresh()


func _focus() -> void:
	if veh != null and world.camera != null:
		world.camera.position = veh.center_point()


func _refresh() -> void:
	grid.queue_redraw()
	grid.update_size()
	_fill_parts()
	_fill_cands()
	_fill_stats()
	_fill_queue()
	_fill_acts()


func _fill_parts() -> void:
	UI.clear(parts_box)
	if veh == null or not is_instance_valid(veh):
		mount_lbl.text = tr("No vehicle selected.")
		return
	mount_lbl.text = tr("Tile %d, %d") % [sel.x, sel.y] + ("" if veh.parts.is_empty() else "")
	var here: Array = []
	for i in veh.parts.size():
		if veh.parts[i].mount == sel:
			here.append(i)
	if here.is_empty():
		parts_box.add_child(UI.label(tr("Empty. Install a frame first."), 12, UI.DIM))
	for i in here:
		var p: Dictionary = veh.parts[i]
		var h := UI.hbox(4)
		var hpf: float = float(p.hp) / V.durability(p.id)
		var txt := "%s  %d%%" % [V.pname(p.id), int(round(hpf * 100.0))]
		var loc := V.location(p.id)
		if loc != "":
			txt += "  [%s]" % loc_name(loc)
		if V.tank_ml(p.id) > 0.0:
			txt += "  %s %.1f/%.0f L" % [Content.item_name(str(p.fuel_id)) if str(p.fuel_id) != "" else tr("empty"), float(p.fuel) / 1000.0, V.tank_ml(p.id) / 1000.0]
		elif V.battery_kj(p.id) > 0.0:
			txt += tr("  %d/%d kJ") % [int(p.fuel), int(V.battery_kj(p.id))]
		if V.cargo_l(p.id) > 0.0:
			var used := 0.0
			for c in p.items:
				used += Content.item_volume_ml(str(c.id), int(c.n)) / 1000.0
			txt += tr("  cargo %.1f/%.0f L") % [used, V.cargo_l(p.id)]
		# (the name and state on one line, its buttons under it)
		var l := UI.label(txt, 12, Color(1, 0.6, 0.5) if veh.broken(p) else (Color(1, 0.85, 0.5) if hpf < 0.6 else UI.TEXT))
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size.x = 210
		l.mouse_filter = Control.MOUSE_FILTER_PASS
		l.tooltip_text = _req_text(p.id, "removal", false)
		var row := UI.vbox(1)
		row.add_child(l)
		row.add_child(h)
		h.alignment = BoxContainer.ALIGNMENT_END
		if V.has_flag(p.id, "OPENABLE") and not veh.broken(p):
			h.add_child(UI.button(tr("Close") if p.open else tr("Open"), func(): _toggle_open(p)))
		var shapes := _shapes_of(str(p.id))
		if shapes.size() > 1:
			var sb := MenuButton.new()
			sb.text = tr("Shape")
			sb.flat = false
			sb.tooltip_text = _shape_name(str(p.id))
			var spm := sb.get_popup()
			for vid in shapes:
				var ic = _shape_icon(vid)
				if ic != null:
					spm.add_icon_radio_check_item(ic, _shape_name(vid))
					spm.set_item_icon_max_width(spm.item_count - 1, 20)
				else:
					spm.add_radio_check_item(_shape_name(vid))
				spm.set_item_checked(spm.item_count - 1, vid == str(p.id))
			sb.get_popup().index_pressed.connect(func(k): _set_shape(p, shapes[k]))
			h.add_child(sb)
		var pb := UI.button(tr("Repair"), func(): _queue_repair(p))
		var whole: bool = hpf >= 1.0 and not veh.broken(p)
		var rq: bool = _queued(p, "repair") or (veh.broken(p) and _queued(p, "remove"))
		pb.disabled = whole or rq
		pb.tooltip_text = tr("not damaged") if whole else ("queued" if rq else _req_text(p.id, "repair", true) if not veh.broken(p) else tr("Broken: it will be replaced with a new one from storage."))
		h.add_child(pb)
		var rb := UI.button(tr("Remove"), func(): _queue_remove(p))
		var why: String = veh.can_remove(i)
		rb.disabled = why != "" or _queued(p, "remove")
		rb.tooltip_text = why if why != "" else ("queued" if _queued(p, "remove") else _req_text(p.id, "removal", true))
		h.add_child(rb)
		parts_box.add_child(row)
		parts_box.add_child(HSeparator.new())


## The shapes a part comes in (CBN's "shapes": a door left, right, front...),
## as variant ids, the default first; [] for a part with one look.
func _shapes_of(pid: String) -> Array:
	var base := str(V.info(pid).get("base_part", pid))
	var out: Array = Content.vehicle_part_shapes.get(base, []).duplicate()
	if not out.is_empty() and Content.vehicle_parts.has(base):
		out.push_front(base)   # (the part as it is, unshaped: a ram on its own)
	return out


## "left", "vertical 2"... (the part of a shape variant's id after its base).
func _shape_name(pid: String) -> String:
	var base := str(V.info(pid).get("base_part", ""))
	return pid.substr(base.length() + 1).replace("_", " ") if base != "" else tr("plain")


## A shape's sprite, small, for the Shape list (null in ASCII or if the
## tileset doesn't draw it).
func _shape_icon(vid: String) -> Texture2D:
	var ts = Content.tileset
	if ts == null or ts.ascii:
		return null
	for cand in veh._sprite_ids(vid):
		if ts.has_tile(cand):
			return ts.icon(cand, 20)
	return null


## Turns an installed part to another of its shapes (same part, same
## condition and contents: only how it's drawn changes).
func _set_shape(p: Dictionary, vid: String) -> void:
	if not vehicle_ok() or str(p.id) == vid:
		return
	p.id = vid
	veh.dirty()
	veh.update_cells()
	veh.queue_redraw()
	Sound.ui("menu_move")
	_refresh()


func vehicle_ok() -> bool:
	return veh != null and is_instance_valid(veh)


func _queued(p, what: String) -> bool:
	return veh.tasks.any(func(t): return t.part_ref == p and t.what == what)


func _fill_cands() -> void:
	cand_list.clear()
	cands.clear()
	if veh == null or not is_instance_valid(veh):
		return
	var q := search.text.strip_edges().to_lower()
	var lst: Array = []
	var queued := {}
	for t in veh.tasks:
		if t.what == "install" and t.mount == sel:
			queued[V.location(t.pid) if V.location(t.pid) != "" else t.pid] = true
	var shown := {}   # (a part with shapes is listed once: its default shape that fits here)
	for id in Content.vehicle_parts:
		var inf: Dictionary = Content.vehicle_parts[id]
		if inf.has("shapes") or inf.get("abstract") != null or not Content.items.has(V.part_item(id)):
			continue
		var base := str(inf.get("base_part", ""))
		if base != "" and shown.has(base):
			continue
		if q != "" and not V.pname(id).to_lower().contains(q) and not str(id).contains(q):
			continue
		var pid := str(id)
		if base != "":
			shown[base] = true
			pid = ""
			for vid in Content.vehicle_part_shapes.get(base, []):
				if veh.can_install(vid, sel) == "":
					pid = vid
					break
			if pid == "":
				continue
		elif veh.can_install(pid, sel) != "":
			continue
		var loc := V.location(pid)
		if loc != "" and queued.has(loc):
			continue
		lst.append(pid)
	var have := {}
	for pid in lst:
		have[pid] = world.map.total_free(V.part_item(pid))
	if only_have:
		lst = lst.filter(func(pid): return have[pid] > 0)
	lst.sort_custom(func(a, b): return (have[a] > 0 and have[b] <= 0) or ((have[a] > 0) == (have[b] > 0) and _cand_name(a) < _cand_name(b)))
	for pid in lst.slice(0, 400):
		cands.append(pid)
		cand_list.add_item("%s  (%d)" % [_cand_name(pid), have[pid]])
		if have[pid] <= 0:
			cand_list.set_item_custom_fg_color(cand_list.item_count - 1, Color(0.6, 0.6, 0.6))
	install_btn.disabled = picked_pid == "" or not picked_pid in cands
	if not picked_pid in cands:
		picked_pid = ""
		cand_detail.text = "[color=#999]%s[/color]" % (tr("Select a part.") if not cands.is_empty() or not only_have else tr("No parts fit here."))


## A part's name in the list to install (its shape is picked afterwards,
## with Shape on the installed part).
func _cand_name(pid: String) -> String:
	return V.pname(pid)


func _on_cand(i: int) -> void:
	if i < 0 or i >= cands.size():
		return
	picked_pid = cands[i]
	var inf := V.info(picked_pid)
	var txt := "[b]%s[/b]" % _cand_name(picked_pid)
	var d := Content.tr_name(inf.get("description", Content.item(V.part_item(picked_pid)).get("description", "")))
	if d != "":
		txt += "\n[color=#999]%s[/color]" % d.substr(0, 200)
	txt += "\n" + _req_text(picked_pid, "install", true)
	cand_detail.text = txt
	install_btn.disabled = false


## Requirements as BBCode (or plain for tooltips).
func _req_text(pid: String, what: String, bb: bool) -> String:
	var r: Dictionary = V.requirements(pid, what)
	var lines: PackedStringArray = []
	var sks: PackedStringArray = []
	for e in r.skills:
		if typeof(e) == TYPE_ARRAY and e.size() >= 2:
			var nm := Content.tr_name(Content.skills.get(str(e[0]), {}).get("name", str(e[0])))
			var ok: bool = world.survivors.any(func(s): return s.alive and not s.hostile and s.skill(str(e[0])) >= int(e[1]))
			sks.append(("[color=%s]%s %d[/color]" % ["#9f9" if ok else "#f99", nm, int(e[1])]) if bb else "%s %d" % [nm, int(e[1])])
	lines.append(tr("Skills: %s   Time: %s") % [", ".join(sks) if not sks.is_empty() else "none", _fmt_t(float(r.time))])
	for g in r.req.components:
		var alts: PackedStringArray = []
		for a in g:
			var n: int = world.map.total_free(a[0])
			alts.append(("[color=%s]%d %s[/color] (%d)" % ["#9f9" if n >= int(a[1]) else "#f99", int(a[1]), Content.item_name(a[0], int(a[1])), n]) if bb else "%d %s" % [int(a[1]), Content.item_name(a[0], int(a[1]))])
		lines.append("• " + tr(" or ").join(alts))
	if r.req.tools.size() + r.req.qualities.size() > 0:
		if bb:
			lines.append(ToolColors.tools_bbcode(world, r.req.tools, r.req.qualities).strip_edges())
		else:
			var qs: PackedStringArray = []
			for g in r.req.qualities:
				for qq in g:
					qs.append("%s %d" % [str(qq.get("id", "")).to_lower(), int(qq.get("level", 1))])
			lines.append(tr("Tools: ") + ", ".join(qs))
	return "\n".join(lines)


static func _fmt_t(s: float) -> String:
	if s >= 3600.0:
		return "%.1f h" % (s / 3600.0)
	return Lang.t("%d min") % int(round(s / 60.0))


func _fill_stats() -> void:
	if veh == null or not is_instance_valid(veh):
		stats.text = tr("[color=#999]No vehicle. Select a frame to start building.[/color]")
		return
	if veh.parts.is_empty():
		stats.text = tr("[url=name][b]%s[/b][/url]\n[color=#999]Frame queued.[/color]") % veh.vname
		return
	var st: Dictionary = veh.stats()
	var t := tr("[url=name][b]%s[/b][/url]   Condition %d%%\n") % [veh.vname, int(round(veh.condition() * 100.0))]
	t += tr("Mass %d kg   [url=seats]Seats %d[/url]   [url=wheels]Wheels %d[/url]\n") % [int(st.mass), st.seats, st.wheels]
	if st.engines > 0 or st.muscle > 0.0:
		t += tr("[url=engines]Engine %.1f kW[/url]   Top speed ~%d km/h\n") % [(st.power + st.muscle) / 1000.0, int(veh.top_speed() * 3.6)]
	if st.cargo_l > 0.0:
		t += tr("[url=cargo]Cargo %.0f/%.0f L[/url]\n") % [veh.cargo_used_l(), st.cargo_l]
	var tur: Array = VSys.turrets(veh)
	if not tur.is_empty():
		# on their own: only with a turret control unit (switched on); manned:
		# a survivor in the seat under it
		var auto_n: int = tur.filter(func(p): return not veh.broken(p) and VSys.has_controls(veh, p) and bool(p.get("auto", true))).size()
		var man_n: int = tur.filter(func(p): return VSys.turret_manned(veh, p)).size()
		var bits: Array = []
		if auto_n > 0:
			bits.append(tr("%d automatic") % auto_n)
		if man_n > 0:
			bits.append(tr("%d manned") % man_n)
		t += tr("[url=turrets]Turrets %d[/url]%s\n") % [tur.size(), ("  [color=#999](%s)[/color]" % ", ".join(bits)) if not bits.is_empty() else ""]
	# tanks by what's in them, and the empty ones (and what they'll take)
	var by := {}
	var empty_l := 0.0
	for p in veh.parts:
		if veh.broken(p) or V.tank_ml(p.id) <= 0.0:
			continue
		if str(p.fuel_id) != "" and float(p.fuel) > 0.0:
			if not by.has(p.fuel_id):
				by[p.fuel_id] = [0.0, 0.0]
			by[p.fuel_id][0] += float(p.fuel)
			by[p.fuel_id][1] += V.tank_ml(p.id)
		else:
			empty_l += V.tank_ml(p.id)
	for ft in by:
		t += "[url=fuel:%s]%s %.1f/%.0f L[/url]\n" % [ft, Content.item_name(ft), float(by[ft][0]) / 1000.0, float(by[ft][1]) / 1000.0]
	if empty_l > 0.0:
		var takes: PackedStringArray = []
		for ft in st.fuel_types:
			if ft != "battery" and ft != "muscle":
				takes.append(Content.item_name(ft))
		t += tr("[url=fuel:]Empty tanks %.0f L[/url]%s\n") % [empty_l / 1000.0, (tr("  [color=#999](takes %s)[/color]") % ", ".join(takes)) if not takes.is_empty() else ""]
	if veh.fuel_capacity("battery") > 0.0:
		t += tr("[url=battery]Battery %d/%d kJ[/url]\n") % [int(veh.fuel_left("battery")), int(veh.fuel_capacity("battery"))]
	var why: String = veh.why_not_drivable()
	if why == "":
		t += "[color=#9f9]" + tr("Drivable") + "[/color]" + (tr(" [color=#9df](can be pulled, %d kg)[/color]") % int(st.mass) if veh.draggable() else "")
	elif veh.draggable():
		t += tr("[color=#9df]Can be pulled (%d kg)[/color]") % int(st.mass)
	else:
		t += tr("[color=#f99]Cannot drive: %s[/color]") % why
	if veh.towing != null and is_instance_valid(veh.towing):
		t += tr("\nTowing the %s") % veh.towing.vname
	if veh.tow_by != null and is_instance_valid(veh.tow_by):
		t += tr("\nTowed by the %s") % veh.tow_by.vname
	stats.text = t


## A stat clicked: the name (rename it), or the next tile with one of those.
func _on_stat(meta) -> void:
	var k := str(meta)
	if veh == null or not is_instance_valid(veh):
		return
	if k == "name":
		name_edit.text = veh.vname
		name_edit.visible = true
		name_edit.grab_focus()
		name_edit.select_all()
		return
	var test: Callable
	match k.get_slice(":", 0):
		"seats":
			test = func(p): return V.has_flag(p.id, "SEAT")
		"wheels":
			test = func(p): return V.has_flag(p.id, "WHEEL")
		"engines":
			test = func(p): return V.has_flag(p.id, "ENGINE")
		"turrets":
			test = func(p): return V.has_flag(p.id, "TURRET") and Content.is_gun(V.part_item(p.id))
		"cargo":
			test = func(p): return V.cargo_l(p.id) > 0.0
		"battery":
			test = func(p): return V.battery_kj(p.id) > 0.0
		"fuel":
			var ft := k.get_slice(":", 1)
			test = func(p): return V.tank_ml(p.id) > 0.0 and ((ft == "" and (str(p.fuel_id) == "" or float(p.fuel) <= 0.0)) or (ft != "" and str(p.fuel_id) == ft and float(p.fuel) > 0.0))
		_:
			return
	var ms: Array = []
	for p in veh.parts:
		if not p.mount in ms and test.call(p):
			ms.append(p.mount)
	if ms.is_empty():
		return
	# front to back, left to right (as drawn), then the next after the last shown
	ms.sort_custom(func(a, b): return a.x > b.x or (a.x == b.x and a.y < b.y))
	var last = _cycle.get(k)
	var i: int = (ms.find(last) + 1) % ms.size() if last != null and last in ms and sel == last else 0
	_cycle[k] = ms[i]
	select_mount(ms[i])


func _rename_done() -> void:
	if not name_edit.visible:
		return
	name_edit.visible = false
	var nm := name_edit.text.strip_edges()
	if veh != null and is_instance_valid(veh) and nm != "":
		veh.vname = nm.substr(0, 40)
		_fill_vehicles()
	_fill_stats()


func _fill_acts() -> void:
	var ok: bool = veh != null and is_instance_valid(veh) and not veh.parts.is_empty()
	for b in [repair_btn, decon_btn, paint_btn, park_opt]:
		b.disabled = not ok
	if not ok:
		park_opt.clear()
		return
	var d: Dictionary = VehicleCare.damage(veh)
	repair_btn.disabled = d.damaged.is_empty() and d.broken.is_empty()
	repair_btn.tooltip_text = VehicleCare.repair_summary(world, veh)
	var mc = Paint.main_color(veh)
	paint_btn.tooltip_text = tr("Current colour: %s. Painting uses one charge per part (%d parts).") % [Paint.color_name(mc), Paint.targets(veh).size()]
	park_opt.clear()
	park_opt.add_item(tr("Any zone"))
	park_opt.set_item_metadata(0, -1)
	for z in world.parking_zones:
		park_opt.add_item(str(z.name))
		park_opt.set_item_metadata(park_opt.item_count - 1, int(z.id))
		if int(z.id) == int(veh.park_zone):
			park_opt.select(park_opt.item_count - 1)
	park_opt.disabled = world.parking_zones.is_empty() or world.mode != "base"


func _repair_all() -> void:
	if veh == null:
		return
	var n: int = VehicleCare.queue_repair_all(world, veh)
	if n > 0:
		Sound.ui("menu_move")
		Game.note("other", tr("%d jobs queued for the %s.") % [n, veh.vname], Color(0.75, 0.9, 1.0))
	_fill_vehicles()
	_refresh()


func _deconstruct() -> void:
	if veh == null:
		return
	var n: int = VehicleCare.queue_deconstruct(world, veh)
	if n > 0:
		Sound.ui("menu_move")
		Game.note("other", tr("The %s will be dismantled (%d parts).") % [veh.vname, n], Color(0.75, 0.9, 1.0))
	_refresh()


func _fill_paint() -> void:
	var pm := paint_btn.get_popup()
	pm.clear()
	for c in pm.get_children():
		if c is PopupMenu:
			c.queue_free()
	if veh == null or veh.parts.is_empty():
		return
	var sup: Array = Paint.supplies(world)
	_paint_cols.clear()
	for e in sup:
		if e.any:
			# the Prototype CMHP-9000: any of CBN's named colours
			var sub := PopupMenu.new()
			sub.max_size = Vector2i(320, 420)
			for nc in Paint.named():
				var k: int = _paint_cols.size()
				_paint_cols.append(nc[1])
				sub.add_icon_item(_swatch(nc[1]), "%s (%d)" % [nc[0], Paint.cost(veh, nc[1])], k)
			sub.id_pressed.connect(func(id): paint_vehicle(_paint_cols[id]))
			pm.add_child(sub)
			pm.add_submenu_node_item(tr("Any colour (%d charges)…") % e.charges, sub)
			continue
		var col: Color = e.color
		var k: int = _paint_cols.size()
		_paint_cols.append(col)
		if col.a == 0.0:
			pm.add_item(tr("Remove paint"), k)
			pm.set_item_disabled(pm.item_count - 1, Paint.main_color(veh) == null)
		else:
			var need: int = Paint.cost(veh, col)
			pm.add_icon_item(_swatch(col), tr("%s (%d charges; it takes %d)") % [Paint.color_name(col), e.charges, need], k)
			pm.set_item_disabled(pm.item_count - 1, need == 0)
	if sup.is_empty():
		pm.add_item(tr("No spray paint"), 0)
		pm.set_item_disabled(0, true)


var _paint_cols: Array = []


func _swatch(col: Color) -> ImageTexture:
	var img := Image.create(14, 14, false, Image.FORMAT_RGBA8)
	img.fill(col)
	return ImageTexture.create_from_image(img)


func _on_paint(i: int) -> void:
	if veh == null or veh.parts.is_empty() or i < 0 or i >= _paint_cols.size():
		return
	paint_vehicle(_paint_cols[i])


## Someone (who has the paint on them, or the nearest free) paints it.
func paint_vehicle(col: Color):
	var s = null
	var need: int = Paint.cost(veh, col) if col.a > 0.0 else 1
	for x in world.survivors:
		if x.alive and not x.hostile and not x.on_expedition and Paint.carried(x, col) >= need:
			s = x
	if s == null:
		s = world.nearest_free_survivor(veh.mount_cell(veh.parts[0].mount))
	if s == null:
		Game.note("other", tr("No one is available to paint the %s.") % veh.vname, Color(1, 0.75, 0.5))
		return null
	s.give_order(Jobs.VehicleActJob.new(veh, veh.parts[0], "paint", col))
	Game.note("other", tr("%s: %s the %s%s.") % [s.sname, tr("painting") if col.a > 0.0 else tr("removing the paint from"), veh.vname, " " + Paint.color_name(col) if col.a > 0.0 else ""], Color(0.75, 0.9, 1.0))
	return s


func _on_park(i: int) -> void:
	if veh == null:
		return
	set_park_zone(int(park_opt.get_item_metadata(i)))


## Its parking zone; someone drives it over if it isn't there.
func set_park_zone(zid: int) -> void:
	veh.park_zone = zid
	if zid < 0:
		return
	var z = Zones.by_id(world, "parking", zid)
	if z == null or Zones.zone_under(world, veh) == z:
		return
	var s = world.nearest_free_survivor(veh.mount_cell(veh.parts[0].mount))
	if s == null or not veh.drivable():
		Game.note("other", tr("The %s will park in %s when a driver is available.") % [veh.vname, z.name], Color(0.75, 0.9, 1.0))
		return
	var left: Array = world.park_home(veh, [s])
	if not left.is_empty():
		Game.note("other", tr("No free spot for the %s in %s.") % [veh.vname, z.name], Color(1, 0.75, 0.5))


func _fill_queue() -> void:
	UI.clear(queue_box)
	if veh == null or not is_instance_valid(veh):
		return
	var mech: Array = world.survivors.filter(func(x): return x.alive and not x.hostile and not x.on_expedition and int(x.priorities.get("mechanic", 0)) > 0)
	for t in veh.tasks:
		var p := UI.panel()
		var v := UI.vbox(2)
		p.add_child(v)
		v.add_child(UI.label(t.work_label(), 12))
		var stt: String = t.status(world.map)
		if mech.is_empty() and t.builder == null:
			stt = tr("waiting for a mechanic")
		var sl := UI.label(stt, 11, UI.DIM if not stt.begins_with("waiting") else Color(1.0, 0.75, 0.5))
		sl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		sl.custom_minimum_size.x = 280
		v.add_child(sl)
		v.add_child(UI.button(tr("Cancel"), func(): _cancel(t)))
		queue_box.add_child(p)
	if veh.tasks.is_empty():
		queue_box.add_child(UI.label(tr("Nothing queued."), 12, UI.DIM))


# ---------------------------------------------------------------- actions

func _queue_install() -> void:
	if veh == null or picked_pid == "":
		return
	world.queue_vehicle_task(veh, "install", picked_pid, sel)
	Sound.ui("menu_move")
	picked_pid = ""
	_refresh()


func _queue_remove(p) -> void:
	world.queue_vehicle_task(veh, "remove", p.id, p.mount, p)
	Sound.ui("menu_move")
	_refresh()


func _queue_repair(p) -> void:
	if VehicleCare.queue_repair(world, veh, p) > 0:
		Sound.ui("menu_move")
	_refresh()


func _toggle_open(p) -> void:
	p.open = not p.open
	veh.dirty()
	veh.update_cells()
	_refresh()


func _cancel(t) -> void:
	if t.builder != null and is_instance_valid(t.builder) and t.builder.job != null and t.builder.job.get("bp") == t:
		t.builder._cancel_job()
	world.cancel_blueprint(t)
	_fill_vehicles()
	_refresh()


var cable_btn: MenuButton
var _cable_opts: Array = []


## Cables: who'll do it is whoever is nearest and free.
func _fill_cables() -> void:
	var pm := cable_btn.get_popup()
	pm.clear()
	_cable_opts = []
	if veh == null or veh.parts.is_empty():
		return
	if VSys.battery_cap(veh) <= 0.0:
		pm.add_item(tr("No batteries to connect"))
		pm.set_item_disabled(0, true)
		return
	var s = world.nearest_free_survivor(veh.mount_cell(veh.parts[0].mount))
	_cable_opts = hud.cable_options(s, veh) if s != null else []
	for i in _cable_opts.size():
		pm.add_item(_cable_opts[i].text, i)
		pm.set_item_disabled(pm.item_count - 1, not _cable_opts[i].ok)
	if _cable_opts.is_empty():
		pm.add_item(tr("Nothing to connect to nearby") if s != null else tr("No one is available"))
		pm.set_item_disabled(0, true)


func _on_cable(i: int) -> void:
	if i < 0 or i >= _cable_opts.size() or veh == null:
		return
	var e: Dictionary = _cable_opts[i]
	var s = world.nearest_free_survivor(veh.mount_cell(veh.parts[0].mount))
	if s == null:
		return
	var job = load("res://scripts/game/jobs.gd").VehicleActJob.new(veh, veh.parts[0], "unplug" if e.idx == -1 else "plug", e.target)
	s.give_order(job)
	Game.note("other", "%s: %s." % [s.sname, e.text.split(" with ")[0].replace("Connect the", "connecting the").replace("Disconnect the", "disconnecting the")], Color(0.75, 0.9, 1.0))


func _refuel() -> void:
	if veh == null or veh.parts.is_empty():
		return
	world.queue_refuel(veh)
	_refresh()


func _unload() -> void:
	if veh == null:
		return
	var n := 0
	var c: Vector2i = world.map.nearest_passable(veh.mount_cell(sel))
	var shut := 0
	for p in veh.parts:
		if p.items.is_empty():
			continue
		if VSys.cargo_locked(veh, p):
			shut += 1
			continue
		var at: Vector2i = world.map.nearest_passable(veh.mount_cell(p.mount))
		world.map.add_items(at if world.map.in_bounds(at) else c, p.items)
		n += p.items.size()
		p.items = []
	veh.dirty()
	if shut > 0:
		Game.note("other", Lang.n("%d locked compartment. Pry the %s open first.", "%d locked compartments. Pry the %s open first.", shut) % [shut, veh.vname], Color(1, 0.8, 0.5))
	Game.note("other", tr("Unloaded %d stacks next to the %s.") % [n, veh.vname] if n > 0 else tr("The cargo is empty."))
	_refresh()


## Ties the nearest vehicle behind this one on (it has to be close behind),
## or lets go of it.
func _tow() -> void:
	if veh == null:
		return
	if veh.towing != null and is_instance_valid(veh.towing):
		veh.towing.tow_by = null
		Game.note("other", tr("The %s is cut loose.") % veh.towing.vname)
		veh.towing = null
		veh.dirty()
		_refresh()
		return
	var st: Dictionary = veh.stats()
	var rear: Vector2 = veh.position + Vector2(float(st.xmin) - 1.5, (st.ymin + st.ymax) * 0.5).rotated(veh.facing) * world.map.T
	var best = null
	var bd: float = world.map.T * 5.0
	for o in world.vehicles:
		if o == veh or o.parts.is_empty() or o.tow_by != null or o.towing == veh:
			continue
		var d: float = o.center_point().distance_to(rear)
		if d < bd:
			bd = d
			best = o
	if best == null:
		Game.note("other", tr("Nothing to tow behind the %s.") % veh.vname)
		return
	if veh.why_not_drivable() != "":
		Game.note("other", tr("The %s cannot tow: %s.") % [veh.vname, veh.why_not_drivable()])
		return
	if not world.has_tow_cable(veh, best):
		Game.note("other", tr("A tow cable is required."), Color(1, 0.75, 0.5))
		Sound.ui("menu_error")
		return
	veh.towing = best
	best.tow_by = veh
	veh.dirty()
	Game.note("other", tr("The %s is now towed by the %s.") % [best.vname, veh.vname], Color(0.7, 0.9, 1.0))
	_refresh()


## Everything in the vehicle's cargo spaces, space by space (front to back).
func open_cargo_list() -> void:
	if veh == null or not is_instance_valid(veh) or hud == null:
		return
	var v: VBoxContainer = hud._open_popup(tr("Cargo: %s") % veh.vname, "veh_cargo")
	v.custom_minimum_size = Vector2(460, 420)
	var rt := RichTextLabel.new()
	rt.bbcode_enabled = true
	rt.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rt.custom_minimum_size = Vector2(440, 380)
	rt.selection_enabled = true
	rt.text = cargo_text(veh)
	v.add_child(rt)
	v.add_child(UI.label(tr("Right-click the cargo on the map to take items out."), 12, UI.DIM))


static func cargo_text(vh) -> String:
	var VSysL = load("res://scripts/vehicles/vehicle_systems.gd")
	var cps: Array = vh.parts.filter(func(p): return V.cargo_l(p.id) > 0.0)
	cps.sort_custom(func(a, b): return a.mount.x > b.mount.x or (a.mount.x == b.mount.x and a.mount.y < b.mount.y))
	var t := Lang.t("%.0f of %.0f L used\n") % [vh.cargo_used_l(), vh.stats().cargo_l]
	var kg_all := 0.0
	# the ones with something in them; the empty ones on a line at the end
	var empty := {}
	for p in cps:
		if p.items.is_empty() and not vh.broken(p):
			empty[V.pname(p.id)] = int(empty.get(V.pname(p.id), 0)) + 1
	cps = cps.filter(func(p): return not p.items.is_empty() or vh.broken(p))
	for p in cps:
		var used := 0.0
		var kg := 0.0
		var counts := {}
		var holders := {}
		var Sup = load("res://scripts/game/supplies.gd")
		for it in p.items:
			used += Content.item_volume_ml(str(it.id), int(it.n)) / 1000.0
			kg += Sup.inst_weight_g(it) / 1000.0
		# (a filled container is listed as what's in it)
		for e in Sup.view(p.items):
			counts[e.id] = int(counts.get(e.id, 0)) + (1 if e.has("loaded") else int(e.n))
			if e.has("in"):
				if not holders.has(e.id):
					holders[e.id] = {}
				for cid in e["in"]:
					holders[e.id][cid] = int(holders[e.id].get(cid, 0)) + int(e["in"][cid])
		kg_all += kg
		var tag := ""
		if vh.broken(p):
			tag = Lang.t("  [color=#e88](broken)[/color]")
		elif VSysL.cargo_locked(vh, p):
			tag = Lang.t("  [color=#eb8](locked)[/color]")
		t += Lang.t("\n[b]%s[/b] (tile %d, %d)  %.1f/%.0f L, %.1f kg%s\n") % [V.pname(p.id), p.mount.x, p.mount.y, used, V.cargo_l(p.id), kg, tag]
		if counts.is_empty():
			t += Lang.t("   [color=#888]empty[/color]\n")
		var ids: Array = counts.keys()
		ids.sort_custom(func(x, y): return Content.item_name(x).naturalnocasecmp_to(Content.item_name(y)) < 0)
		for id in ids:
			if holders.has(id):
				t += "   %s, %.1f L\n" % [Sup.view_name({"id": id, "n": counts[id], "in": holders[id]}), Content.item_volume_ml(id, counts[id]) / 1000.0]
			else:
				t += "   %s%s\n" % [Content.item_name(id, counts[id]), " ×%d" % counts[id] if counts[id] > 1 else ""]
	if not empty.is_empty():
		var bits: Array = []
		for k in empty:
			bits.append("%s%s" % [k, " ×%d" % empty[k] if empty[k] > 1 else ""])
		t += Lang.t("\n[color=#888]Empty: %s[/color]\n") % ", ".join(bits)
	if cps.is_empty() and empty.is_empty():
		t += Lang.t("\nNo cargo spaces.")
	elif kg_all > 0.0:
		t += Lang.t("\nTotal: %.1f kg") % kg_all
	return t


func _turret_seat(tp: Dictionary) -> bool:
	for q in veh.parts_at(tp.mount):
		if V.has_flag(str(q.id), "SEAT") and not veh.broken(q):
			return true
	return false


## A tile as the grid shows it: front/back, left/right of the middle.
func _mount_name(m: Vector2i) -> String:
	return tr("tile %d, %d") % [m.x, m.y]


## The vehicle's systems: power (made, used, the batteries), the engine,
## switches by group, the horn, door motors, the autopilot, locks.
func _fill_systems() -> void:
	if sys_box == null:
		return
	if veh == null or not is_instance_valid(veh) or veh.parts.is_empty():
		for c in sys_box.get_children():
			c.queue_free()
		_sys_sig = ""
		return
	var gr: Dictionary = VSys.groups(veh)
	var bal: Dictionary = VSys.power_balance(veh)
	var sig := "%d|%s|%s|%s|%s|%d|%d" % [veh.uid, str(gr.keys()), str(veh.locked), str(veh.hotwired), str(veh.autopilot), veh.racked.size(), veh.parts.size()]
	for g in gr:
		sig += "%s%s" % [g, str(VSys.group_on(veh, g))]
	sig += str(_show_turrets)
	if _show_turrets:
		# (ammo and gunners change: the list follows)
		for tp in VSys.turrets(veh):
			var st: Dictionary = VSys.turret_status(veh, tp)
			sig += "|%d,%d,%s,%s" % [st.loaded, st.spare, str(st.gunner.get_instance_id()) if st.gunner != null else "-", str(veh.broken(tp))]
	for tp in VSys.turrets(veh):
		sig += "t" + str(tp.get("auto", true))
	# (nothing about power for a vehicle that has none, like a cart)
	var info := ""
	if bal.make > 0.0 or bal.use > 0.0 or VSys.battery_cap(veh) > 0.0:
		info = tr("Power +%d W / -%d W") % [int(bal.make), int(bal.use)]
		if VSys.battery_cap(veh) > 0.0:
			info += tr(" · battery %d%%") % int(100.0 * VSys.battery_left(veh) / max(1.0, VSys.battery_cap(veh)))
		if not veh.powered:
			info += tr(" · no power")
	var eng := ""
	var stt: Dictionary = veh.stats()
	if stt.engines > 0:
		if veh.engine_on:
			eng = tr("Engine running%s") % (tr(" (overloaded)") if veh._strain() > 0.0 else "") + tr(", safe speed %d km/h") % int(veh.safe_speed() * 3.6)
		elif veh.engine_start_t > 0.0:
			eng = tr("Engine starting…")
		elif veh.engine_fail_msg != "":
			eng = tr("Engine: %s") % veh.engine_fail_msg
		else:
			eng = tr("Engine off")
	if sig == _sys_sig and sys_box.get_child_count() > 0:
		sys_box.get_child(0).text = info
		if sys_box.get_child_count() > 1:
			sys_box.get_child(1).text = eng
		return
	_sys_sig = sig
	for c in sys_box.get_children():
		sys_box.remove_child(c)
		c.queue_free()
	sys_box.add_child(UI.label(info, 12, UI.DIM))
	sys_box.add_child(UI.label(eng, 12, UI.DIM))
	if veh.locked or not veh.hotwired:
		sys_box.add_child(UI.label(tr("Locked%s") % ("" if veh.hotwired else tr(" (can be hotwired)")) + (tr(" (alarm fitted)") if VSys.has_alarm(veh) else ""), 12, Color(1, 0.8, 0.5)))
	var keys: Array = gr.keys()
	keys.sort()
	var flow := HFlowContainer.new()
	for g in keys:
		var cb := CheckBox.new()
		cb.text = tr(str(g).capitalize())   # (SWITCH_GROUPS: translated as "Headlights", "Interior Lights"…)
		cb.focus_mode = Control.FOCUS_NONE
		cb.button_pressed = VSys.group_on(veh, g)
		var gg: String = g
		cb.toggled.connect(func(b):
			VSys.set_group(veh, gg, b)
			_sys_sig = "")
		var w := 0.0
		for p in gr[g]:
			w += -V.epower(p.id) if V.epower(p.id) < 0.0 else 0.0
		cb.tooltip_text = Lang.n("%d part%s", "%d parts%s", gr[g].size()) % [gr[g].size(), (", %d W" % int(w)) if w > 0.0 else ""]
		flow.add_child(cb)
	var tur: Array = VSys.turrets(veh)
	if not tur.is_empty():
		var tb := UI.button(("▾ " if _show_turrets else "▸ ") + tr("Turrets (%d)") % tur.size(), func():
			_show_turrets = not _show_turrets
			_sys_sig = "")
		tb.tooltip_text = tr("Turrets fire when the team order is Fire at will. A turret control unit lets them fire without a gunner.")
		flow.add_child(tb)
	if flow.get_child_count() > 0:
		sys_box.add_child(flow)
	if _show_turrets and not tur.is_empty():
		var tl := UI.vbox(1)
		for tp in tur:
			var st: Dictionary = VSys.turret_status(veh, tp)
			var ammo_s: String = (tr("ammo %d/%d") % [st.loaded, st.capacity]) if st.capacity > 0 else (tr("%d loaded") % st.loaded)
			ammo_s += tr(", %d spare") % st.spare
			var who: String = (tr("manned by %s") % st.gunner.sname.get_slice(" ", 0)) if st.gunner != null else ("automatic" if st.controls else tr("no gunner"))
			var txt := "%s (%s): %s\n      %s" % [V.pname(tp.id).replace("mounted ", ""), _mount_name(tp.mount), who, ammo_s]
			if veh.broken(tp):
				txt = tr("%s (%s): broken") % [V.pname(tp.id), _mount_name(tp.mount)]
			if st.controls:
				var cb2 := CheckBox.new()
				cb2.text = txt
				cb2.tooltip_text = tr("Automatic")
				cb2.focus_mode = Control.FOCUS_NONE
				cb2.button_pressed = bool(tp.get("auto", true))
				var tpp: Dictionary = tp
				cb2.toggled.connect(func(b):
					VSys.set_turret_auto(veh, tpp, b)
					_sys_sig = "")
				tl.add_child(cb2)
			else:
				var lb := UI.label("      " + txt, 12, UI.DIM if st.gunner == null else Color(0.85, 0.9, 1.0))
				if st.ammo != "":
					lb.tooltip_text = st.ammo + "\n"
				lb.tooltip_text += tr("Requires a gunner. Fit a turret control unit to make it automatic.") if _turret_seat(tp) else \
						tr("Cannot be fired. Fit a turret control unit or a seat.")
				lb.mouse_filter = Control.MOUSE_FILTER_PASS
				tl.add_child(lb)
		sys_box.add_child(tl)
	var row := HFlowContainer.new()
	if VSys.has_part_flag(veh, "HORN"):
		row.add_child(UI.button(tr("Honk"), func(): VSys.honk(veh)))
	if VSys.has_part_flag(veh, "DOOR_MOTOR"):
		row.add_child(UI.button(tr("Open doors"), func(): VSys.all_doors(veh, true)))
		row.add_child(UI.button(tr("Close doors"), func(): VSys.all_doors(veh, false)))
	if VSys.has_part_flag(veh, "AUTOPILOT"):
		if veh.autopilot:
			row.add_child(UI.button(tr("Stop autopilot"), func():
				veh.autopilot = false
				veh.ai = {"goal": Vector2i(-1, -1)}
				_sys_sig = ""))
		else:
			row.add_child(UI.button(tr("Autopilot to…"), func():
				if veh.why_not_drivable() != "":
					Game.note("other", tr("The %s cannot move: %s.") % [veh.vname, veh.why_not_drivable()])
					return
				world.set_tool({"mode": "veh_autopilot", "veh": veh})
				Game.note("other", tr("Select a destination for the %s.") % veh.vname)))
		# drive it yourself through the autopilot, nobody at the wheel
		var drb := UI.button(tr("Remote control"), func():
			for ap in veh.parts:
				if V.has_flag(ap.id, "AUTOPILOT") and not veh.broken(ap):
					Game.set_controlled(VSys.cpu_for(veh, ap))
					if hud != null and hud.has_method("close_menus"):
						hud.close_menus()
					return)
		drb.tooltip_text = tr("Remote control (%s; %s brakes, then reverses)") % [Keybinds.move_keys(), Keybinds.key("move_down")]
		drb.disabled = not veh.powered or veh.driver != null or veh.why_not_drivable() != ""
		row.add_child(drb)
	if VSys.has_alarm(veh) and veh.alarm_t > 0.0:
		row.add_child(UI.button(tr("Silence the alarm"), func(): veh.alarm_t = 0.0))
	if row.get_child_count() > 0:
		sys_box.add_child(row)
	if not veh.racked.is_empty():
		var rk := HFlowContainer.new()
		for i in veh.racked.size():
			var ii: int = i
			rk.add_child(UI.button(tr("Unrack %s") % str(veh.racked[i].get("name", "bike")), func():
				VSys.unrack(veh, ii)
				_sys_sig = ""))
		sys_box.add_child(rk)


func _place_new() -> void:
	var i := frame_opt.selected
	if i < 0 or i >= _frames.size():
		return
	world.set_tool({"mode": "veh_new", "pid": _frames[i]})
	Game.note("other", tr("Select a spot for the new vehicle."))


func _process(dt: float) -> void:
	_refresh_t -= dt
	if _refresh_t <= 0.0:
		_refresh_t = 1.0
		if veh != null and not is_instance_valid(veh):
			veh = null
		_fill_vehicles()
		_fill_stats()
		_fill_systems()
		_fill_queue()
		grid.queue_redraw()
	if sys_scroll != null:
		sys_scroll.custom_minimum_size.y = clampf(sys_box.get_combined_minimum_size().y, 40.0, 240.0)


## The vehicle tile by tile, front up (CBN's view): click a tile to pick it.
class MountGrid extends Control:
	const VP = preload("res://scripts/vehicles/vehicles.gd")
	var CS := 26.0
	var menu
	var _r := Rect2i(0, 0, 1, 1)   # x: y-range, y: x-range (mount coords)

	func _bounds() -> Rect2i:
		var vh = menu.veh
		if vh == null or not is_instance_valid(vh) or vh.parts.is_empty():
			return Rect2i(-1, -1, 3, 3)
		var st: Dictionary = vh.stats()
		return Rect2i(st.ymin - 1, st.xmin - 1, st.ymax - st.ymin + 3, st.xmax - st.xmin + 3)

	func update_size() -> void:
		var ts = Content.tileset
		CS = float(ts.T) + 2.0 if ts != null and not ts.ascii else 22.0
		_r = _bounds()
		custom_minimum_size = Vector2(_r.size.x * CS + 8, _r.size.y * CS + 8)

	## Mount -> screen rect (front up: x+ is up, y+ is right).
	func rect_of(m: Vector2i) -> Rect2:
		var col: int = m.y - _r.position.x
		var row: int = (_r.position.y + _r.size.y - 1) - m.x
		return Rect2(Vector2(4 + col * CS, 4 + row * CS), Vector2(CS - 1, CS - 1))

	func mount_at(p: Vector2):
		var col := int(floor((p.x - 4) / CS))
		var row := int(floor((p.y - 4) / CS))
		if col < 0 or row < 0 or col >= _r.size.x or row >= _r.size.y:
			return null
		return Vector2i((_r.position.y + _r.size.y - 1) - row, col + _r.position.x)

	func _gui_input(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
			var m = mount_at(ev.position)
			if m != null:
				menu.select_mount(m)
				accept_event()

	var _tcmds: Array = []
	var _tl: Control = null

	## Painted parts drawn with the vehicles' paint shader (made outside _draw).
	func _make_tint_layer() -> void:
		if _tl != null:
			return
		_tl = Control.new()
		_tl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_tl.set_anchors_preset(Control.PRESET_FULL_RECT)
		_tl.material = Vehicle.tint_material()
		_tl.draw.connect(func():
			var tts = Content.tileset
			if tts != null:
				for c in _tcmds:
					tts.draw(_tl, c[0], c[1], -1, c[2], c[3], 0))
		add_child(_tl)
		_tl.queue_redraw()

	func _draw() -> void:
		_r = _bounds()
		_tcmds.clear()
		var vh = menu.veh
		if _tl != null:
			_tl.queue_redraw()
		if vh == null or not is_instance_valid(vh):
			return
		if _tl == null:
			call_deferred("_make_tint_layer")
		var ms: Array = vh.mounts()
		var font := ThemeDB.fallback_font
		var ts = Content.tileset
		for y in range(_r.position.y, _r.position.y + _r.size.y):
			for x in range(_r.position.x, _r.position.x + _r.size.x):
				var m := Vector2i(y, x)
				var r := rect_of(m)
				draw_rect(r, Color(0.12, 0.12, 0.14) if m in ms else Color(0.08, 0.08, 0.09))
		for m in ms:
			var p = vh.top_part(m)
			var r := rect_of(m)
			var mod := Color.WHITE if not vh.broken(p) else Color(0.8, 0.45, 0.4)
			var drawn := false
			var tint = Paint.tint_of(p)
			if ts != null and not ts.ascii:
				var cands: Array = vh._sprite_ids(str(p.id))
				var auto: String = vh._ram_shape(p, m)
				if auto != "":
					cands = vh.ram_ids(str(p.id), auto) + cands
				for cand in cands:
					if ts.has_tile(cand):
						if tint != null:
							# painted: on the tint layer, as on the map
							_tcmds.append([cand, r.position, m.x * 7 + m.y * 13, Vehicle.paint_vertex(ts, cand, tint, mod)])
							drawn = true
						else:
							drawn = ts.draw(self, cand, r.position, -1, m.x * 7 + m.y * 13, mod, 0)
						break
			if not drawn:
				var inf: Dictionary = VP.info(p.id)
				var sym := str(inf.get("symbol", "#")).substr(0, 1)
				var col: Color = load("res://scripts/core/tileset.gd").color_of(str(inf.get("color", "light_gray"))) * mod
				draw_string(font, r.position + Vector2(CS * 0.25, CS * 0.78), sym, HORIZONTAL_ALIGNMENT_LEFT, -1, int(CS * 0.8), col)
			var hpf: float = 0.0
			var n := 0
			for q in vh.parts_at(m):
				hpf += float(q.hp) / VP.durability(q.id)
				n += 1
			hpf /= max(1, n)
			if hpf < 0.99:
				draw_rect(Rect2(r.position + Vector2(1, CS - 4), Vector2((CS - 3) * hpf, 2)), Color(1, 0.3, 0.2).lerp(Color(0.3, 1, 0.3), hpf))
		for t in vh.tasks:
			var r := rect_of(t.mount)
			draw_circle(r.position + Vector2(CS - 6, 5), 3.5, Color(0.4, 0.75, 1.0) if t.what != "remove" else Color(1, 0.6, 0.4))
		var sr := rect_of(menu.sel)
		draw_rect(sr, Color(1, 0.9, 0.3), false, 2.0)
		# which way is forward
		draw_string(font, Vector2(4, -2 + 12), tr("▲ front"), HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.6, 0.6, 0.6))


## Where on a tile a part sits, in words ("on_roof": on the roof).
static func loc_name(loc: String) -> String:
	match loc:
		"structure": return Lang.t("frame")
		"center": return Lang.t("inside")
		"on_roof": return Lang.t("on the roof")
		"roof": return Lang.t("roof")
		"armor": return Lang.t("armour")
		"under": return Lang.t("underneath")
		"on_seat": return Lang.t("on a seat")
		"fuel_source": return Lang.t("power or fuel")
		"engine_block": return Lang.t("engine")
		"on_battery_mount": return Lang.t("on a battery mount")
		"front": return Lang.t("front")
		"rear": return Lang.t("rear")
	return loc.replace("_", " ")
