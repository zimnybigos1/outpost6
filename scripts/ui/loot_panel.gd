## Raid loot screen: everything lying around (outside locked containers) and
## everything the party carries, in one sortable, searchable table. In
## "send" mode it packs supplies for an expedition from the base's stock.
extends VBoxContainer

const UI = preload("res://scripts/ui/ui.gd")
const Devices = preload("res://scripts/game/devices.gd")
const V = preload("res://scripts/vehicles/vehicles.gd")
const Search = preload("res://scripts/game/search.gd")
const Supplies = preload("res://scripts/game/supplies.gd")

const ALL_COLS := [["name", "Item", 250], ["n", "Qty", 46], ["kg", "Weight", 64], ["l", "Volume", 64], ["value", "Value", 70], ["owned", "Owned", 56], ["where", "Where", 90]]   # tr

var COLS: Array = []
var hud
var world
var party: Array = []
var mode := "raid"
var base = null           # the base world, for the Owned column
var _owned := {}
var totals_label: Label
var detail_box: VBoxContainer
var show_detail := false
var search: LineEdit
var hide_carried: CheckBox
var header: HBoxContainer
var scroll: ScrollContainer
var rows: VBoxContainer
var sort_key := "value"
var sort_desc := true


var send_vh = null   # packing for a trip: the vehicle they take


func _init(h, who = null, m: String = "raid", vh = null) -> void:
	send_vh = vh
	hud = h
	world = h.world
	mode = m
	party = who if who != null else world.survivors
	base = h.main.world if h.main != null and h.main.get("world") != null else world
	for c in ALL_COLS:
		if c[0] == "owned" and mode == "send":
			continue
		COLS.append(c)


func _ready() -> void:
	add_theme_constant_override("separation", 6)
	var top := UI.hbox(8)
	totals_label = UI.label("", 13)
	totals_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(totals_label)
	var db := UI.button(tr("Per survivor"), func():
		show_detail = not show_detail
		_refresh(), true)
	top.add_child(db)
	add_child(top)
	detail_box = UI.vbox(2)
	add_child(detail_box)
	var bar := UI.hbox(8)
	search = LineEdit.new()
	search.placeholder_text = tr("Search")
	search.custom_minimum_size.x = 220
	search.tooltip_text = Search.ITEM_HELP
	search.text_changed.connect(func(_t): _refresh())
	bar.add_child(search)
	hide_carried = CheckBox.new()
	hide_carried.text = tr("Hide carried")
	hide_carried.toggled.connect(func(_b): _refresh())
	bar.add_child(hide_carried)
	add_child(bar)
	header = UI.hbox(4)
	add_child(header)
	scroll = ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(840, 320)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	rows = UI.vbox(1)
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(rows)
	_refresh()


# ------------------------------------------------------------------ data

## The vehicle the party came in (on a raid), or is taking (packing for a
## trip): its cargo is listed like a survivor's pack.
func _veh():
	if mode == "send":
		return send_vh if send_vh != null and is_instance_valid(send_vh) and send_vh.stats().cargo_l > 0.0 else null
	if world.get("site") == null or world.site.is_empty():
		return null
	var mine: Array = world.party_vehicle_uids()
	for vh in world.vehicles:
		if int(vh.uid) in mine and vh.stats().cargo_l > 0.0:
			return vh
	return null


static func _is_veh(who) -> bool:
	return who != null and who.has_method("cargo_add")


func _site_items() -> Dictionary:
	var totals := {}
	for i in world.map.items:
		var c: Vector2i = world.map.cell_of_idx(i)
		if Devices.sealed(world.map, c):
			continue   # locked safes and crates: open them first
		if not world.has_seen(c):
			continue   # not explored yet
		_tally(totals, world.map.items[i])
	return totals


## Adds a list to {id: {n, in, g}}: a filled container counts as the liquid
## in it (and says what it's in), an empty one as a container.
static func _tally(totals: Dictionary, arr: Array) -> void:
	for it in Supplies.view(arr):
		if not totals.has(it.id):
			totals[it.id] = {"n": 0, "in": {}, "g": 0.0}
		var t: Dictionary = totals[it.id]
		t.n += 1 if it.has("loaded") else int(it.n)
		t.g += Supplies.view_weight_g(it)
		if it.has("in"):
			for cid in it["in"]:
				t["in"][cid] = int(t["in"].get(cid, 0)) + int(it["in"][cid])


## Everything the base has: lying in it and carried by whoever is home.
static func base_totals(w) -> Dictionary:
	var out := {}
	if w == null:
		return out
	for i in w.map.items:
		for it in Supplies.view(w.map.items[i]):
			out[it.id] = int(out.get(it.id, 0)) + (1 if it.has("loaded") else int(it.n))
	for s in w.survivors:
		for it in Supplies.view(s.inventory):
			out[it.id] = int(out.get(it.id, 0)) + (1 if it.has("loaded") else int(it.n))
	return out


func _rows() -> Array:
	var out: Array = []
	var q := search.text.strip_edges()
	var site := _site_items()
	for id in site:
		if q == "" or Search.item_matches(id, q):
			out.append(_row(id, site[id], null))
	if not hide_carried.button_pressed:
		var vh = _veh()
		if vh != null:
			var held := {}
			_tally(held, vh.cargo_items())
			for id in held:
				if q == "" or Search.item_matches(id, q):
					out.append(_row(id, held[id], vh))
		for s in party:
			var mine := {}
			_tally(mine, s.inventory)
			for id in mine:
				if q == "" or Search.item_matches(id, q):
					out.append(_row(id, mine[id], s))
	var k := sort_key
	out.sort_custom(func(a, b):
		var va = a[k]
		var vb = b[k]
		if va == vb:
			return a.name.naturalnocasecmp_to(b.name) < 0
		if va is String:
			va = va.to_lower()
			vb = str(vb).to_lower()
		return (va > vb) if sort_desc else (va < vb))
	return out


## How many of `id` lie on a tile as the list counts them (containers: the
## empty ones; a full one is listed as what's in it).
func _here(c: Vector2i, id: String) -> int:
	if Supplies.container_ml(id) > 0.0 and not Supplies.is_liquid(id):
		return Supplies.free_containers(world.map.items_at(c), id)
	return world.map.count_at(c, id)


func _row(id: String, t: Dictionary, who) -> Dictionary:
	var n: int = int(t.n)
	var vol: float = Content.item_volume_ml(id, n)
	if not t["in"].is_empty():
		vol = 0.0   # (a liquid takes the room of its containers)
		for cid in t["in"]:
			vol += Content.item_volume_ml(cid, int(t["in"][cid]))
	return {"id": id, "n": n, "who": who, "name": Supplies.view_name({"id": id, "n": n, "in": t["in"]}),
		"kg": float(t.g) / 1000.0,
		"l": vol / 1000.0, "value": Content.item_value(id, n) / 100.0,
		"owned": int(_owned.get(id, 0)),
		"where": (tr("Storage") if mode == "send" else tr("On site")) if who == null else (str(who.vname) if _is_veh(who) else str(who.sname.get_slice(" ", 0)))}


# ------------------------------------------------------------------ view

var _rows_sig := ""
var _auto_t := 0.0


## The list follows what happens while it's open (someone picks
## something up, a zombie drops its gear), not only your own clicks.
func _process(dt: float) -> void:
	_auto_t -= dt
	if _auto_t > 0.0:
		return
	_auto_t = 2.0
	if get_viewport().gui_is_dragging():
		return
	if str(_rows().map(func(r): return [r.id, r.n, str(r.who)])) != _rows_sig:
		_refresh()


func _refresh() -> void:
	var keep: int = scroll.scroll_vertical
	if mode != "send":
		_owned = base_totals(base)
	var kg := 0.0
	var kg_cap := 0.0
	var l := 0.0
	var l_cap := 0.0
	for s in party:
		kg += s.carried_weight_g() / 1000.0
		kg_cap += s.carry_capacity_g() / 1000.0
		l += s.carried_volume_ml() / 1000.0
		l_cap += s.volume_capacity_ml() / 1000.0
	totals_label.text = tr("Party: %.1f / %.0f kg  ·  %.1f / %.0f L") % [kg, kg_cap, l, l_cap]
	var tvh = _veh()
	if tvh != null:
		totals_label.text += "    %s: %.0f / %.0f L" % [tvh.vname, tvh.cargo_used_l(), tvh.stats().cargo_l]
	totals_label.add_theme_color_override("font_color", Color(1, 0.6, 0.5) if kg > kg_cap * 0.95 or l > l_cap * 0.95 else UI.TEXT)
	UI.clear(detail_box)
	if show_detail:
		for s in party:
			var h := UI.hbox(8)
			var nl := UI.label(s.sname, 12)
			nl.custom_minimum_size.x = 160
			h.add_child(nl)
			h.add_child(_bar(s.carried_weight_g() / 1000.0, s.carry_capacity_g() / 1000.0, "kg"))
			h.add_child(_bar(s.carried_volume_ml() / 1000.0, s.volume_capacity_ml() / 1000.0, "L"))
			detail_box.add_child(h)
		var dv = _veh()
		if dv != null:
			var vhh := UI.hbox(8)
			var vl := UI.label(dv.vname, 12, Color(0.85, 0.8, 0.55))
			vl.custom_minimum_size.x = 160
			vhh.add_child(vl)
			var spacer := Control.new()
			spacer.custom_minimum_size.x = 160
			vhh.add_child(spacer)
			vhh.add_child(_bar(dv.cargo_used_l(), dv.stats().cargo_l, "L"))
			detail_box.add_child(vhh)
	UI.clear(header)
	for c in COLS:
		var b := UI.button(c[1] + (("  ▼" if sort_desc else "  ▲") if sort_key == c[0] else ""), func():
			if sort_key == c[0]:
				sort_desc = not sort_desc
			else:
				sort_key = c[0]
				sort_desc = c[0] != "name" and c[0] != "where"
			_refresh())
		b.flat = true
		b.custom_minimum_size.x = c[2]
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		header.add_child(b)
	UI.clear(rows)
	var list := _rows()
	_rows_sig = str(list.map(func(r): return [r.id, r.n, str(r.who)]))
	for r in list:
		rows.add_child(_row_ui(r))
	if list.is_empty():
		rows.add_child(UI.label(tr("Nothing here.") if search.text == "" else tr("No matches."), 13, UI.DIM))
	await get_tree().process_frame
	if is_instance_valid(scroll):
		scroll.scroll_vertical = keep


func _bar(v: float, cap: float, unit: String) -> Control:
	var h := UI.hbox(4)
	var pb := ProgressBar.new()
	pb.max_value = max(0.01, cap)
	pb.value = min(v, cap)
	pb.show_percentage = false
	pb.custom_minimum_size = Vector2(120, 10)
	pb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(pb)
	h.add_child(UI.label("%.1f / %.0f %s" % [v, cap, unit], 11, UI.DIM))
	return h


func _cell(text: String, w: int, col: Color = UI.TEXT) -> Label:
	var l := UI.label(text, 12, col)
	l.custom_minimum_size.x = w
	l.clip_text = true
	return l


func _row_ui(r: Dictionary) -> Control:
	var h := UI.hbox(4)
	var nb := UI.button(r.name, func(): hud.open_inspect(r.id, {"n": r.n}))
	nb.flat = true
	nb.alignment = HORIZONTAL_ALIGNMENT_LEFT
	nb.custom_minimum_size.x = COLS[0][2]
	nb.clip_text = true
	h.add_child(nb)
	h.add_child(_cell(str(r.n), COLS[1][2]))
	h.add_child(_cell("%.2f" % r.kg, COLS[2][2], UI.DIM))
	h.add_child(_cell("%.2f" % r.l, COLS[3][2], UI.DIM))
	h.add_child(_cell("$%.0f" % r.value if r.value >= 1.0 else ("$%.2f" % r.value), COLS[4][2], UI.DIM))
	if mode != "send":
		h.add_child(_cell(str(r.owned) if r.owned > 0 else "-", COLS[5][2], UI.DIM))
	h.add_child(_cell(r.where, COLS[COLS.size() - 1][2], UI.DIM if r.who == null else (Color(0.85, 0.8, 0.55) if _is_veh(r.who) else Color(0.7, 0.85, 1.0))))
	if r.who == null:
		h.add_child(UI.button(tr("Take"), func():
			take(r.id, 1, null)))
		h.add_child(UI.button(tr("All"), func():
			take(r.id, r.n, null)))
		h.add_child(_give_menu(tr("To…"), func(s): take(r.id, r.n, s), null))
	else:
		h.add_child(UI.button(tr("Drop"), func():
			drop(r.who, r.id, 1)))
		h.add_child(UI.button(tr("All"), func():
			drop(r.who, r.id, r.n)))
		h.add_child(_give_menu(tr("To…"), func(s): give(r.who, s, r.id, r.n), r.who))
	# same widths on every row, so Take/Drop, All and To… line up
	var widths := [56, 44, 60]
	var k := h.get_child_count() - 3
	for i in 3:
		(h.get_child(k + i) as Control).custom_minimum_size.x = widths[i]
	return h


func _give_menu(text: String, cb: Callable, except) -> MenuButton:
	var mb := MenuButton.new()
	mb.text = text
	mb.flat = false
	mb.tooltip_text = ""
	var pm := mb.get_popup()
	var who: Array = party.filter(func(s): return s != except)
	var vh = _veh()
	if vh != null and vh != except:
		who.append(vh)
	for s in who:
		if _is_veh(s):
			pm.add_item("%s  (%.0f/%.0f L)" % [s.vname, s.cargo_used_l(), s.stats().cargo_l])
		else:
			pm.add_item(tr("%s  (%.0f/%.0f kg)") % [s.sname, s.carried_weight_g() / 1000.0, s.carry_capacity_g() / 1000.0])
	pm.id_pressed.connect(func(i): cb.call(who[i]))
	mb.disabled = who.is_empty()
	return mb


# --------------------------------------------------------------- actions

## Takes up to n of `id` from the site; into `to`, or whoever has room.
## Takes n of `id` from the site: into `to` (a survivor, or the vehicle),
## or with no one named into the vehicle you came in first (no one has to
## lug it), then the packs.
func take(id: String, n: int, to, packs_only: bool = false) -> int:
	if _is_veh(to):
		var got0: int = _take_to_vehicle(id, n, to, true)
		if got0 < n and _is_cart(to) and _fits_by_volume(to, id, n - got0):
			_confirm_heavy(to, id, n - got0)
		elif got0 == 0:
			Game.note("other", tr("No room in the %s.") % to.vname, Color(1, 0.6, 0.5))
			Sound.ui("menu_error")
		_refresh()
		return got0
	if to == null and not packs_only and _veh() != null:
		# a cart takes only what keeps it light enough to pull;
		# the rest goes in packs, and only then (when the player confirms) on the cart
		var vh = _veh()
		var vgot: int = _take_to_vehicle(id, n, vh, true)
		if vgot >= n:
			_refresh()
			return vgot
		var pgot: int = take(id, n - vgot, null, true)
		var rest: int = n - vgot - pgot
		if rest > 0 and _is_cart(vh) and _fits_by_volume(vh, id, rest):
			_confirm_heavy(vh, id, rest)
		elif vgot + pgot == 0:
			Game.note("other", tr("No one can carry that."), Color(1, 0.6, 0.5))
			Sound.ui("menu_error")
		return vgot + pgot
	var left := n
	for i in world.map.items.keys():
		if left <= 0:
			break
		var c: Vector2i = world.map.cell_of_idx(i)
		if Devices.sealed(world.map, c):
			continue
		var here: int = _here(c, id)
		if here <= 0 or not world.has_seen(c):
			continue
		for s in ([to] if to != null else party):
			var k: int = min(s.can_take(id, min(here, left)), here)
			if Content.is_gun(id):
				k = min(k, 1)
			if k <= 0:
				continue
			for it in world.map.take(c, id, k):
				s.inventory_add(it)
			left -= k
			here -= k
			if left <= 0 or here <= 0:
				break
	if left == n and not packs_only and to != null:
		Game.note("other", tr("%s cannot carry that.") % to.sname, Color(1, 0.6, 0.5))
		Sound.ui("menu_error")
	_refresh()
	return n - left


## From the site into the vehicle's cargo (what doesn't fit stays put).
func _take_to_vehicle(id: String, n: int, vh, quiet: bool = false, heavy_ok: bool = false) -> int:
	var left := n
	var unit_kg: float = Content.item_weight_g(id) / 1000.0 if Content.items.has(id) else 0.0
	for i in world.map.items.keys():
		if left <= 0:
			break
		var c: Vector2i = world.map.cell_of_idx(i)
		if Devices.sealed(world.map, c) or not world.has_seen(c):
			continue
		var here: int = _here(c, id)
		if here <= 0:
			continue
		var k: int = min(here, left)
		if not heavy_ok and _is_cart(vh) and unit_kg > 0.0:
			k = mini(k, int(floor(_cart_room_kg(vh) / unit_kg)))
			if k <= 0:
				break
		# (no more than fits: a vehicle takes a stack whole or not at all)
		var unit_l: float = Content.item_volume_ml(id, 1) / 1000.0 if Content.items.has(id) and not Supplies.is_liquid(id) else 0.0
		if unit_l > 0.0:
			k = mini(k, int(floor((vh.cargo_free_l() + 0.001) / unit_l)))
			if k <= 0:
				break
		var got: Array = world.map.take(c, id, k)   # (a liquid: in its containers)
		var back: Array = vh.cargo_add(got)
		var put := 0
		for it in got:
			if not it in back:
				put += Supplies.units(it, id)
		if not back.is_empty():
			world.map.add_items(c, back)
			left -= put
			break
		left -= put
	if left == n and not quiet:
		Game.note("other", tr("No room in the %s.") % vh.vname, Color(1, 0.6, 0.5))
		Sound.ui("menu_error")
	if not quiet:
		_refresh()
	return n - left


## A vehicle that's only ever pulled (no way to drive it: a cart, a
## trailer): what's put in it must leave it light enough to pull.
func _is_cart(vh) -> bool:
	return vh != null and not vh.drivable() and vh.stats().wheels > 0


## How much more it can take and still be pulled.
func _cart_room_kg(vh) -> float:
	return float(V.cfg().get("drag_max_kg", 250.0)) - vh.stats().mass


func _fits_by_volume(vh, id: String, n: int) -> bool:
	return vh.cargo_used_l() + Content.item_volume_ml(id, n) / 1000.0 <= vh.stats().cargo_l + 0.001


## Nobody can carry the rest: put it on the cart anyway? (It won't move.)
func _confirm_heavy(vh, id: String, n: int) -> void:
	var dlg := ConfirmationDialog.new()
	dlg.title = tr("Too heavy")
	dlg.dialog_text = tr("No one can carry the %s. Put it in the %s anyway? It will be too heavy to pull.") % [Content.item_name(id, n), vh.vname]
	dlg.ok_button_text = tr("Put in")
	dlg.cancel_button_text = tr("Leave")
	dlg.confirmed.connect(func():
		_take_to_vehicle(id, n, vh, true, true)
		_refresh())
	dlg.visibility_changed.connect(func():
		if not dlg.visible:
			dlg.queue_free())
	add_child(dlg)
	dlg.popup_centered()


## Puts n of `id` from survivor s (or the vehicle) on the ground there.
func drop(s, id: String, n: int) -> void:
	if _is_veh(s):
		world.map.add_items(world._beside_vehicles(s.mount_cell(Vector2i.ZERO)), s.cargo_remove(id, n))
		_refresh()
		return
	world.map.add_items(s.cell(), _remove(s, id, n))
	_refresh()


## Hands n of `id` from one survivor to another (as much as they can carry);
## either can be the vehicle.
func give(from, to, id: String, n: int) -> void:
	if _is_veh(to) and _is_cart(to) and not _is_veh(from) and Content.items.has(id) and Content.item_weight_g(id) * n / 1000.0 > _cart_room_kg(to):
		# (handing it to a cart that would then be too heavy to pull: the player confirms)
		var dlg := ConfirmationDialog.new()
		dlg.title = tr("Too heavy")
		dlg.dialog_text = tr("The %s will be too heavy to pull.") % to.vname
		dlg.ok_button_text = tr("Put in")
		dlg.confirmed.connect(func(): _give_now(from, to, id, n))
		dlg.visibility_changed.connect(func():
			if not dlg.visible:
				dlg.queue_free())
		add_child(dlg)
		dlg.popup_centered()
		return
	_give_now(from, to, id, n)


func _give_now(from, to, id: String, n: int) -> void:
	if _is_veh(to):
		var insts: Array = from.cargo_remove(id, n) if _is_veh(from) else _remove(from, id, n)
		var back: Array = to.cargo_add(insts)
		if not back.is_empty():
			for it in back:
				from.inventory_add(it)
			Game.note("other", tr("Not all of it fits in the %s.") % to.vname, Color(1, 0.75, 0.5))
		_refresh()
		return
	if _is_veh(from):
		var k0: int = to.can_take(id, n)
		if k0 <= 0:
			Game.note("other", tr("%s cannot carry that.") % to.sname, Color(1, 0.6, 0.5))
			Sound.ui("menu_error")
			return
		for inst in from.cargo_remove(id, k0):
			to.inventory_add(inst)
		_refresh()
		return
	var k: int = to.can_take(id, n)
	if k <= 0:
		Game.note("other", tr("%s cannot carry that.") % to.sname, Color(1, 0.6, 0.5))
		Sound.ui("menu_error")
		return
	for inst in _remove(from, id, k):
		to.inventory_add(inst)
	_refresh()


## Removes n of `id` from a survivor's pack; returns the instances.
static func _remove(s, id: String, n: int) -> Array:
	var out: Array = s.pack_remove(id, n)
	if s.wield == -1:
		s._auto_wield()
	return out
