## Orders menu: defensive positions, deconstruct and chop marks, restricted
## tiles, and the zones (sorting, traps, farming and parking, one
## tab each, alike: a list of zones, each with what it's for picked from a
## list, painted on the map).
extends PanelContainer

const UI = preload("res://scripts/ui/ui.gd")
const Farming = preload("res://scripts/game/farming.gd")
const Zones = preload("res://scripts/game/zones.gd")

# tr-begin
const TOOLS := [
	["defense", "Defensive position", "Click to place or remove."],
	["demolish", "Deconstruct", "Drag to mark for deconstruction."],
	["mine", "Mine", "Drag over solid rock or boulders to mark them for mining."],
	["chop", "Chop trees", "Drag over trees to mark them for chopping."],
	["gather", "Harvest", "Drag over plants to mark them for harvesting."],
	["restrict", "Restrict", "Drag over an area to restrict it. Survivors will not go there or use the items there."],
	["unrestrict", "Unrestrict", "Drag over items to remove the restriction."],
	["cancel", "Cancel orders", "Drag to remove orders and blueprints."],
]
# tr-end

# tr-begin
const TAB_HELP := {
	"sort": "Haulers bring matching items here.",
	"trap": "Traps are set on every tile and replaced when used.",
	"farm": "Farmers till, plant and harvest here.",
	"parking": "Vehicles back from raids park here.",
}
# tr-end

var world
var hud
var hint: Label
var btns := {}
var zone_box: VBoxContainer   # (the open tab's list)
var tabs: TabContainer
var boxes := {}               # kind -> VBoxContainer
var cat_ids: Array = []
var count_labels: Array = []   # [zone, Label]
var _sizes := {}


func _init(w, h) -> void:
	world = w
	hud = h


func _ready() -> void:
	custom_minimum_size = Vector2(620, 0)
	var v := UI.vbox(6)
	add_child(v)
	v.add_child(UI.label(tr("Orders"), 16, UI.ACCENT))
	var grid := GridContainer.new()
	grid.columns = 3
	v.add_child(grid)
	for t in TOOLS:
		var b := UI.button(t[1], func(): _pick(t[0], t[2]), true)
		b.custom_minimum_size.x = 170
		btns[t[0]] = b
		grid.add_child(b)
	var so := CheckBox.new()
	so.text = tr("Show orders")
	so.button_pressed = world.show_orders
	so.toggled.connect(func(b):
		world.show_orders = b
		world.overlay_redraw())
	v.add_child(so)
	hint = UI.label("", 12, UI.DIM)
	hint.custom_minimum_size = Vector2(600, 18)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(hint)
	v.add_child(HSeparator.new())
	var zh := UI.hbox(8)
	v.add_child(zh)
	zh.add_child(UI.label(tr("Zones"), 15, UI.ACCENT))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	zh.add_child(sp)
	var show := CheckBox.new()
	show.text = tr("Show zones")
	show.button_pressed = world.show_zones
	show.toggled.connect(func(b):
		world.show_zones = b
		world.overlay_redraw())
	zh.add_child(show)
	var nz := UI.button(tr("+ New zone"), _new_zone)
	nz.tooltip_text = tr("Drag on the map to draw the zone.")
	zh.add_child(nz)
	var eb := UI.button(tr("Erase"), func(): _erase(), true)
	eb.tooltip_text = tr("Drag on the map to remove tiles from zones.")
	btns["zone_erase"] = eb
	zh.add_child(eb)
	tabs = TabContainer.new()
	tabs.custom_minimum_size = Vector2(600, 220)
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(tabs)
	for k in Zones.KINDS:
		var sc := ScrollContainer.new()
		sc.name = Zones.title(k)
		sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		var box := UI.vbox(4)
		box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sc.add_child(box)
		tabs.add_child(sc)
		boxes[k] = box
	tabs.tab_changed.connect(func(_i):
		hint.text = TAB_HELP[kind()]
		_fill_zones())
	cat_ids = Content.item_categories.keys()
	cat_ids.sort_custom(func(a, b): return int(Content.num(Content.item_categories[a].get("sort_rank", 0))) < int(Content.num(Content.item_categories[b].get("sort_rank", 0))))
	hint.text = TAB_HELP["sort"]
	_fill_zones()


## The open tab's kind of zone.
func kind() -> String:
	return Zones.KINDS[tabs.current_tab] if tabs != null else "sort"


func open_tab(k: String) -> void:
	tabs.current_tab = Zones.KINDS.find(k)


func _new_zone() -> void:
	var z: Dictionary = Zones.new_zone(world, kind())
	_fill_zones()
	_paint(z)


func _paint(z: Dictionary) -> void:
	for k in btns:
		btns[k].set_pressed_no_signal(false)
	world.set_tool({"mode": "zone_paint", "zone": z, "kind": kind()})
	hint.text = tr("Drag to add tiles to %s.") % z.name


func _erase() -> void:
	_pick("zone_erase", tr("Drag to take tiles out of %s zones.") % Zones.title(kind()).to_lower())
	world.tool["kind"] = kind()


func _fill_zones() -> void:
	var k := kind()
	zone_box = boxes[k]
	UI.clear(zone_box)
	count_labels.clear()
	var zs: Array = Zones.list(world, k)
	_sizes = {}
	for kk in Zones.KINDS:
		_sizes[kk] = Zones.list(world, kk).size()
	if zs.is_empty():
		zone_box.add_child(UI.label(tr("No %s zones yet.") % Zones.title(k).to_lower(), 13, UI.DIM))
		return
	for i in zs.size():
		var z: Dictionary = zs[i]
		var row := UI.hbox(4)
		zone_box.add_child(row)
		var sw := ColorRect.new()
		sw.color = z.color
		sw.custom_minimum_size = Vector2(10, 24)
		row.add_child(sw)
		var nm := LineEdit.new()
		nm.text = z.name
		nm.custom_minimum_size.x = 100
		nm.text_changed.connect(func(t):
			z.name = t
			z["auto_name"] = false
			world.overlay_redraw())
		row.add_child(nm)
		match k:
			"sort":
				_sort_row(row, z, i, nm)
			"trap":
				_trap_row(row, z, nm)
			"farm":
				_farm_row(row, z, nm)
			"parking":
				_parking_row(row, z)
		var cl := UI.label("%d" % z.cells.size(), 12, UI.DIM)
		cl.tooltip_text = tr("Tiles")
		cl.custom_minimum_size.x = 26
		count_labels.append([z, cl])
		row.add_child(cl)
		var pb := UI.button(tr("Paint"), func(): _paint(z))
		pb.tooltip_text = tr("Add tiles")
		row.add_child(pb)
		if k == "sort":
			var up := UI.button("▲", func(): _move(i, -1))
			up.disabled = i == 0
			up.tooltip_text = tr("Higher priority")
			row.add_child(up)
		var dl := UI.button("✕", func(): _delete(z))
		dl.tooltip_text = tr("Delete zone")
		row.add_child(dl)


## A list to pick from, the way sorting zones pick a category.
func _picker(items: Array, current: String, none_text: String, width: int) -> OptionButton:
	var ob := OptionButton.new()
	ob.add_item(none_text)
	ob.set_item_metadata(0, "")
	for e in items:
		ob.add_item(str(e[1]))
		ob.set_item_metadata(ob.item_count - 1, str(e[0]))
		if str(e[0]) == current:
			ob.select(ob.item_count - 1)
	ob.custom_minimum_size.x = width
	ob.clip_text = true
	return ob


func _sort_row(row: HBoxContainer, z: Dictionary, i: int, nm: LineEdit) -> void:
	var items: Array = cat_ids.map(func(c): return [c, Content.category_name(c)])
	var cat := _picker(items, str(z.category), tr("Any category"), 130)
	cat.item_selected.connect(func(k):
		z.category = str(cat.get_item_metadata(k))
		# the category names the zone until you give it a name of your own
		if z.get("auto_name", true):
			z.name = Content.category_name(z.category) if z.category != "" else tr("Zone %d") % (i + 1)
			nm.text = z.name
		world.overlay_redraw())
	row.add_child(cat)
	var flt := LineEdit.new()
	flt.placeholder_text = tr("Name filter")
	flt.text = z.filter
	flt.tooltip_text = tr("Separate words with commas.")
	flt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	flt.custom_minimum_size.x = 110
	flt.text_changed.connect(func(t): z.filter = t.strip_edges())
	row.add_child(flt)


func _trap_row(row: HBoxContainer, z: Dictionary, nm: LineEdit) -> void:
	var items: Array = Zones.trap_choices(world).map(func(e): return [e[0], "%s (%d)" % [e[1], e[2]]])
	var ob := _picker(items, str(z.get("item", "")), tr("Pick a trap…"), 230)
	ob.tooltip_text = tr("Amount in storage shown in brackets.")
	ob.item_selected.connect(func(k):
		var id := str(ob.get_item_metadata(k))
		Zones.set_trap(world, z, id)
		if z.get("auto_name", true) and id != "":
			z.name = Content.item_name(id)
			nm.text = z.name
		world.overlay_redraw())
	ob.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(ob)
	var set_n := 0
	for i in z.cells:
		if world.traps.has(int(i)):
			set_n += 1
	var sl := UI.label(tr("%d set") % set_n, 12, UI.DIM)
	row.add_child(sl)


func _farm_row(row: HBoxContainer, z: Dictionary, nm: LineEdit) -> void:
	var items: Array = Zones.seed_choices(world, str(z.get("seed", ""))).map(func(e): return [e[0], tr("%s (%d) · %.1f days") % [e[1], e[2], Farming.grow_hours(world, e[0]) / 24.0]])
	var ob := _picker(items, str(z.get("seed", "")), tr("Pick a seed…"), 260)
	ob.tooltip_text = tr("Amount in storage and days to grow.")
	ob.item_selected.connect(func(k):
		var id := str(ob.get_item_metadata(k))
		Zones.set_seed(world, z, id)
		if z.get("auto_name", true) and id != "":
			z.name = Farming.plant_name(id)
			nm.text = z.name
		if id != "" and not Farming.can_plant_now(world):
			hint.text = tr("Too cold to plant. The soil will be tilled in the meantime.")
		world.overlay_redraw())
	ob.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(ob)


func _parking_row(row: HBoxContainer, z: Dictionary) -> void:
	var ar := CheckBox.new()
	ar.text = tr("Auto repair")
	ar.tooltip_text = tr("Mechanics repair damaged parts of vehicles parked here.")
	ar.button_pressed = bool(z.get("auto_repair", false))
	ar.toggled.connect(func(b): z["auto_repair"] = b)
	row.add_child(ar)
	var ad := CheckBox.new()
	ad.text = tr("Auto deconstruct")
	ad.tooltip_text = tr("Mechanics dismantle vehicles parked here for parts.")
	ad.button_pressed = bool(z.get("auto_deconstruct", false))
	ad.toggled.connect(func(b): z["auto_deconstruct"] = b)
	row.add_child(ad)
	var vs: Array = world.vehicles.filter(func(vh): return int(vh.park_zone) == int(z.get("id", -2)))
	var vl := UI.label(tr("%d assigned") % vs.size(), 12, UI.DIM)
	vl.tooltip_text = ", ".join(vs.map(func(vh): return vh.vname)) if not vs.is_empty() else tr("Assign vehicles in Vehicles > Park in.")
	vl.mouse_filter = Control.MOUSE_FILTER_PASS
	vl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(vl)


func _move(i: int, d: int) -> void:
	var zs: Array = Zones.list(world, kind())
	var j := i + d
	if j < 0 or j >= zs.size():
		return
	var t = zs[i]
	zs[i] = zs[j]
	zs[j] = t
	_fill_zones()


func _delete(z: Dictionary) -> void:
	if world.tool.get("zone") == z:
		world.set_tool({"mode": "select"})
	Zones.delete(world, kind(), z)
	_fill_zones()


func _pick(mode: String, text: String) -> void:
	for k in btns:
		btns[k].set_pressed_no_signal(k == mode)
	world.set_tool({"mode": mode})
	hint.text = text


func on_tool_cancelled() -> void:
	for k in btns:
		btns[k].set_pressed_no_signal(false)
	if zone_box != null:
		_fill_zones()   # refresh tile counts


func _process(_dt: float) -> void:
	if tabs == null:
		return
	for kk in Zones.KINDS:
		if Zones.list(world, kk).size() != int(_sizes.get(kk, -1)):
			_fill_zones()
			return
	for p in count_labels:
		p[1].text = "%d" % p[0].cells.size()
