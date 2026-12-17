## Exploration tab: send scouts, see known locations, send expeditions.
extends PanelContainer

const UI = preload("res://scripts/ui/ui.gd")
const LootPanel = preload("res://scripts/ui/loot_panel.gd")
const Exploration = preload("res://scripts/game/exploration.gd")

var world
var hud
var loc_list: ItemList
var who_box: VBoxContainer
var detail: Label
var checks := {}
var picked := -1
var away_box: VBoxContainer
var scout_km := 4.6        # the scouting range (km)
var scout_h: float:          # the same as hours on foot
	get:
		return Exploration.scout_hours_for_km(scout_km)
var scout_time: Label
var manual_cb: CheckBox
static var manual_supplies := false   # remembered while the game runs
var scout_info: Label
var veh_opt: OptionButton
var veh_info: Label
var _vehs: Array = []        # option index - 1 -> vehicle
const VehicleTrips = preload("res://scripts/vehicles/vehicle_trips.gd")
var shown: Array = []          # list row -> index in world.expl.known
var search: LineEdit
var sort_by: OptionButton
static var sort_key := 0      # 0 discovery, 1 name, 2 distance, 3 last visit (remembered while the game runs)
static var sort_rev := false
static var search_text := ""
const Locations = preload("res://scripts/game/locations.gd")
const TravelFood = preload("res://scripts/game/travel_food.gd")


func _init(w, h) -> void:
	world = w
	hud = h


func _ready() -> void:
	custom_minimum_size = Vector2(820, 380)
	var root := UI.hbox(10)
	add_child(root)
	var left := UI.vbox(5)
	left.custom_minimum_size.x = 380
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.add_child(left)
	left.add_child(UI.label(tr("Locations"), 16, UI.ACCENT))
	# search and sort
	var fh := UI.hbox(4)
	search = LineEdit.new()
	search.placeholder_text = tr("Search…")
	search.clear_button_enabled = true
	search.text = search_text
	search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	search.text_changed.connect(func(t):
		search_text = t
		_fill_list())
	fh.add_child(search)
	sort_by = OptionButton.new()
	for t in ["Discovered", "Name", "Distance", "Last visit"]:   # tr
		sort_by.add_item(t)
	sort_by.selected = sort_key
	sort_by.focus_mode = Control.FOCUS_NONE
	sort_by.item_selected.connect(func(i):
		sort_key = i
		_fill_list())
	fh.add_child(sort_by)
	var rv := UI.button("⇅", func():
		sort_rev = not sort_rev
		_fill_list())
	rv.tooltip_text = tr("Reverse")
	fh.add_child(rv)
	left.add_child(fh)
	loc_list = ItemList.new()
	loc_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	# a tick box on each: several places ticked make one expedition, visited
	# closest first, the hops between them a quarter of the way
	loc_list.select_mode = ItemList.SELECT_SINGLE
	loc_list.tooltip_text = tr("Select several locations to visit them in one trip.")
	loc_list.item_selected.connect(func(row: int): _on_pick(row))
	loc_list.item_clicked.connect(func(row: int, at: Vector2, button: int):
		if button == MOUSE_BUTTON_LEFT and at.x < 26.0:
			toggle_tick(row))
	left.add_child(loc_list)
	left.add_child(UI.button(tr("Forget"), _remove))
	detail = UI.label("", 12, UI.DIM)
	detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	detail.custom_minimum_size.x = 370
	left.add_child(detail)
	var right := UI.vbox(5)
	right.custom_minimum_size.x = 400
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.add_child(right)
	right.add_child(UI.label(tr("Who goes"), 14, UI.ACCENT))
	who_box = UI.vbox(2)
	right.add_child(who_box)
	# scouting range: further finds more, and takes longer (less in a vehicle)
	var st: Dictionary = Content.balance().get("exploration", {}).get("scout_trip", {})
	var sh := UI.hbox(6)
	sh.add_child(UI.label(tr("Scouting range"), 12))
	var sl := HSlider.new()
	sl.min_value = snappedf(Exploration.scout_km_for_hours(float(st.get("min_hours", 4))), 0.5)
	sl.max_value = snappedf(Exploration.scout_km_for_hours(float(st.get("max_hours", 48))), 0.5)
	sl.step = 0.5
	sl.value = scout_km
	sl.custom_minimum_size.x = 170
	sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sl.tooltip_text = tr("Further trips find more places, and take longer.")
	sh.add_child(sl)
	# (the slider's range, or any range typed in here)
	var hl := SpinBox.new()
	hl.min_value = sl.min_value
	hl.max_value = float(st.get("cap_km", 40.0))
	hl.step = 0.5
	hl.suffix = "km"
	hl.value = scout_km
	hl.tooltip_text = tr("Scouting range in km. Type a value for a longer trip.")
	sh.add_child(hl)
	scout_time = UI.label("", 12, UI.DIM)
	scout_time.custom_minimum_size.x = 44
	sh.add_child(scout_time)
	right.add_child(sh)
	scout_info = UI.label("", 11, UI.DIM)
	scout_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	scout_info.custom_minimum_size.x = 390
	right.add_child(scout_info)
	sl.value_changed.connect(func(x):
		if absf(x - scout_km) < 0.01 or (x >= sl.max_value and scout_km > sl.max_value):
			return
		scout_km = x
		hl.set_value_no_signal(x)
		_scout_info())
	hl.value_changed.connect(func(x):
		scout_km = x
		sl.set_value_no_signal(minf(x, sl.max_value))
		_scout_info())
	var vh_row := UI.hbox(6)
	vh_row.add_child(UI.label(tr("Vehicle"), 13))
	veh_opt = OptionButton.new()
	veh_opt.focus_mode = Control.FOCUS_NONE
	veh_opt.custom_minimum_size.x = 260
	veh_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	veh_opt.tooltip_text = tr("Pick a vehicle for the trip")
	veh_opt.item_selected.connect(func(_i):
		_veh_info()
		_scout_info())
	vh_row.add_child(veh_opt)
	right.add_child(vh_row)
	veh_info = UI.label("", 11, UI.DIM)
	veh_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	veh_info.custom_minimum_size.x = 390
	right.add_child(veh_info)
	var h := UI.hbox(6)
	h.add_child(UI.button(tr("Send scouts"), _scout))
	h.add_child(UI.button(tr("Send raid"), _expedition))
	manual_cb = CheckBox.new()
	manual_cb.text = tr("Manual supplies")
	manual_cb.tooltip_text = tr("Manually pick supplies for the trip")
	manual_cb.button_pressed = manual_supplies
	manual_cb.toggled.connect(func(b): manual_supplies = b)
	h.add_child(manual_cb)
	right.add_child(h)
	right.add_child(UI.label(tr("Away"), 14, UI.ACCENT))
	away_box = UI.vbox(2)
	right.add_child(away_box)
	_fill()
	_scout_info()


## The places for the expedition, closest first: the ticked ones (several
## for a chain), or else the one picked.
func _selected() -> Array:
	var out: Array = ticked.filter(func(l): return l in world.expl.known)
	if out.is_empty() and picked >= 0 and picked < world.expl.known.size():
		out = [world.expl.known[picked]]
	return Exploration.chain_order(out)


var ticked: Array = []   # the places ticked in the list


## Ticks or unticks the place on this row of the list.
func toggle_tick(row: int) -> void:
	if row < 0 or row >= shown.size():
		return
	var l: Dictionary = world.expl.known[shown[row]]
	if l in ticked:
		ticked.erase(l)
	else:
		ticked.append(l)
	_tick_icon(row)
	_veh_info()
	_show_detail()


func _tick_icon(row: int) -> void:
	if row < 0 or row >= shown.size():
		return
	var on: bool = world.expl.known[shown[row]] in ticked
	loc_list.set_item_icon(row, loc_list.get_theme_icon("checked" if on else "unchecked", "CheckBox"))


## The location list, filtered by the search and sorted.


func _fill_list() -> void:
	var keep: Dictionary = world.expl.known[picked] if picked >= 0 and picked < world.expl.known.size() else {}
	ticked = ticked.filter(func(l): return l in world.expl.known)
	loc_list.clear()
	shown.clear()
	var q := search_text.strip_edges().to_lower() if search_text != null else ""
	var known: Array = world.expl.known
	for i in known.size():
		if q == "" or str(known[i].name).to_lower().contains(q):
			shown.append(i)
	match sort_key:
		1: shown.sort_custom(func(a, b): return str(known[a].name).naturalnocasecmp_to(str(known[b].name)) < 0)
		2: shown.sort_custom(func(a, b): return float(known[a].distance_km) < float(known[b].distance_km))
		3: shown.sort_custom(func(a, b): return float(known[a].get("last_visit", -1e18)) > float(known[b].get("last_visit", -1e18)))
	if sort_rev:
		shown.reverse()
	picked = -1
	for i in shown:
		var l: Dictionary = known[i]
		var tag := ""
		if int(l.get("visited", 0)) > 0 or l.get("cleared", false):
			tag = tr("  [visited %s]") % _ago(float(l.get("last_visit", -1.0))) if l.has("last_visit") else "  [visited]"
		if l.has("expires"):
			var hl: float = load("res://scripts/game/map_extras.gd").hours_left(l)
			tag += tr("  [gone in %s]") % ("%d h" % int(ceil(hl)) if hl < 48.0 else tr("%d days") % int(hl / 24.0))
		loc_list.add_item(tr("%s — %.1f km, %.1f h%s") % [l.name, l.distance_km, world.expl.travel_hours(l), tag])
		_tick_icon(loc_list.item_count - 1)
		if l == keep:
			picked = i
			loc_list.select(loc_list.item_count - 1)
	if known.is_empty():
		loc_list.add_item(tr("No locations."))
	elif shown.is_empty():
		loc_list.add_item(tr("Nothing matches."))


func _ago(t: float) -> String:
	var d: float = (Game.time - t) / 86400.0
	if d < 1.0:
		return "today"
	return Lang.n("%d day ago", "%d days ago", int(d)) % [int(d)]


## What the screen shows depends on (places known, who's here, who's away,
## vehicles): when it changes, it's filled again.
func _signature() -> String:
	var parts: PackedStringArray = [str(world.expl.known.size())]
	for l in world.expl.known:
		parts.append("%s%d%d" % [l.name, int(l.get("visited", 0)), int(l.get("expires", 0))])
	for s in world.survivors:
		parts.append("%s%d%d%d" % [s.sname, int(s.departing), int(s.alive), int(s.on_expedition)])
	for g in world.expl.groups:
		parts.append("%s%d%d" % [g.kind, g.members.size(), int(g.get("walking_out", false))])
	parts.append(str(world.vehicles.size()))
	return "|".join(parts)


var _sig := ""
var _sig_t := 0.0


func _process(delta: float) -> void:
	_sig_t += delta
	if _sig_t < 0.5 or who_box == null:
		return
	_sig_t = 0.0
	var sg := _signature()
	if _sig != "" and sg != _sig:
		_fill()
	_sig = sg


func _fill() -> void:
	_sig = _signature()
	_fill_list()
	# who was ticked stays ticked
	var was := {}
	for o in checks:
		if is_instance_valid(o) and checks[o].button_pressed:
			was[o] = true
	UI.clear(who_box)
	checks.clear()
	for s in world.survivors:
		if s.departing:
			continue
		var cb := CheckBox.new()
		var w: Dictionary = s.wielded()
		cb.text = tr("%s  HP %d/%d  %s") % [s.sname, int(s.hp), int(s.max_hp), Content.item_name(w.id) if not w.is_empty() else "unarmed"]
		cb.focus_mode = Control.FOCUS_NONE
		cb.toggled.connect(func(_b):
			_scout_info()
			_veh_info())
		checks[s] = cb
		if was.has(s):
			cb.set_pressed_no_signal(true)
		who_box.add_child(cb)
	_fill_away()
	_fill_vehicles()


func _fill_vehicles() -> void:
	if veh_opt == null:
		return
	var keep = _picked_vehicle()
	veh_opt.clear()
	_vehs.clear()
	veh_opt.add_item(tr("None (on foot)"))
	for vh in world.vehicles:
		if vh.parts.is_empty() or vh.trip.size() > 0:
			continue
		var inf: Dictionary = VehicleTrips.info(vh, 1.0, 0)
		if inf.mode == "":
			continue
		_vehs.append(vh)
		veh_opt.add_item("%s (%s)" % [vh.vname, tr("%d seats") % inf.seats if inf.mode == "drive" else tr("pulled by hand")])
	var i := _vehs.find(keep)
	veh_opt.select(i + 1 if i >= 0 else 0)
	_veh_info()


func _picked_vehicle():
	if veh_opt == null or veh_opt.selected <= 0 or veh_opt.selected - 1 >= _vehs.size():
		return null
	var vh = _vehs[veh_opt.selected - 1]
	return vh if is_instance_valid(vh) else null


## The picked vehicle for the picked place and party: "" if it can go, else why not.
func _veh_info() -> String:
	if veh_info == null:
		return ""
	var vh = _picked_vehicle()
	if vh == null:
		veh_info.text = ""
		return ""
	var km: float = _each_way_km()
	var inf: Dictionary = VehicleTrips.info(vh, km, _chosen().size())
	if inf.mode == "drive" and not vh.can_drive_to(world.arrival_cell()):
		veh_info.text = tr("[the %s cannot leave the base]") % vh.vname
		return tr("no exit wide enough")
	if inf.mode == "drag":
		veh_info.text = tr("The %s carries loot but is not faster.") % vh.vname
		return ""
	var t := tr("~%d km/h: %.1f h each way.") % [int(inf.kmh), km / max(1.0, float(inf.kmh))] if km > 0.0 else tr("~%d km/h.") % int(inf.kmh)
	for ft in inf.fuel:
		t += tr(" %s: %.1f L each way, %.1f L in the tank.") % [Content.item_name(ft), float(inf.fuel[ft]) / 1000.0, float(inf.have[ft]) / 1000.0] if ft != "battery" else tr(" Charge: %d of %d kJ each way.") % [int(inf.fuel[ft]), int(inf.have[ft])]
	if inf.why != "":
		t += "  [%s]" % inf.why
	veh_info.text = t
	return inf.why


func _fill_away() -> void:
	UI.clear(away_box)
	for g in world.expl.groups:
		var h := UI.hbox(6)
		var names := ", ".join(g.members.map(func(x): return x.sname.get_slice(" ", 0)))
		var what: String = {"scout": tr("scouting"), "travel": tr("going to ") + str(g.get("loc", {}).get("name", "")), "return": tr("coming home"), "scout_return": tr("coming home")}.get(g.kind, tr("away"))
		if not g.get("chain", []).is_empty():
			what += Lang.n(", then %d more place", ", then %d more places", g.chain.size()) % g.chain.size()
		var hl: String = tr("%.1f h of travel after leaving the map") % ((g.until - g.left) / 3600.0) if g.get("walking_out", false) else tr("%.1f h left") % (max(0.0, g.until - Game.time) / 3600.0)
		var l := UI.label("%s — %s, %s" % [names, what, hl], 12)
		l.custom_minimum_size.x = 300
		h.add_child(l)
		if g.kind in ["scout", "travel"]:
			h.add_child(UI.button(tr("Recall"), func():
				world.expl.recall(g)
				_fill_away()))
		away_box.add_child(h)
	if world.expl.groups.is_empty():
		away_box.add_child(UI.label(tr("No one is away."), 12, UI.DIM))


func _remove() -> void:
	if picked < 0 or picked >= world.expl.known.size():
		return
	world.expl.forget(world.expl.known[picked])
	picked = -1
	_fill()


func _on_pick(row: int) -> void:
	if row < 0 or row >= shown.size():
		picked = -1
		_veh_info()
		_show_detail()
		return
	var i: int = shown[row]
	picked = i
	_veh_info()
	_show_detail()


func _show_detail() -> void:
	var sel := _selected()
	if sel.size() > 1:
		var t := tr("Party will visit multiple locations in order from closest to furthest.") + "\n"
		var km: float = Exploration.chain_km(sel)
		t += tr("%.1f km in all on foot: %.1f h (home from the last one)") % [km, km / float(world.expl.cfg().get("walk_kmh", 4.0))]
		detail.text = t
		return
	if sel.is_empty():
		detail.text = ""
		return
	var l: Dictionary = sel[0]
	var sp: Dictionary = l.get("spawns", {})
	detail.text = tr("%s · %.1f km · %.1f h each way%s") % [l.name.capitalize(), float(l.get("distance_km", 0.0)), world.expl.travel_hours(l),
		(tr("\nThreat: ") + str(sp.get("group", "")).replace("GROUP_", "").replace("_", " ").to_lower()) if not sp.is_empty() else ""]


## The kilometres "each way" the supplies and fuel are worked out for: half
## of all a chain covers (one place: its distance).
func _each_way_km() -> float:
	var sel := _selected()
	if sel.size() <= 1:
		return float(sel[0].get("distance_km", 0.0)) if not sel.is_empty() else 0.0
	return Exploration.chain_km(sel) * 0.5


func _chosen() -> Array:
	var out: Array = []
	for s in checks:
		if checks[s].button_pressed and is_instance_valid(s):
			out.append(s)
	return out


func _scout() -> void:
	var who := _chosen()
	if who.is_empty():
		Game.note("events", tr("Select scouts."), Color(1, 0.7, 0.5))
		return
	# a vehicle: driving round, they cover more ground (a cart doesn't help)
	var vh = _picked_vehicle()
	if vh != null:
		if world.expl.scout_trip_info(vh, scout_h, who.size()).is_empty():
			var inf: Dictionary = VehicleTrips.info(vh, scout_km * float(world.expl.cfg().get("scout_drive_km_per_range", 3.0)) * 0.5, who.size())
			Game.note("events", tr("Cannot scout with the %s: %s.") % [vh.vname, tr("carts cannot be used for scouting") if inf.mode == "drag" else (inf.why if inf.why != "" else tr("it cannot be driven"))], Color(1, 0.6, 0.5))
			Sound.ui("menu_error")
			return
	# food and water for half rate (the rest is scavenged on the way)
	var mult: float = TravelFood.scout_mult()
	var hrs: float = _scout_trip_h(who, vh) * 0.5   # "one way": need_each counts there and back
	if manual_supplies:
		open_supplies(tr("Supplies for scouting"), who, hrs, mult, func(start): world.expl.send_scouts(who, scout_h, start, vh), vh)
		return
	var start := {}
	for sv in who:
		start[sv] = Exploration.pack_counts(sv)
	var cargo0: Array = vh.cargo_items() if vh != null else []
	var miss: String = TravelFood.auto_pack(world, who, hrs, mult, vh)
	if miss != "":
		for sv in who:
			Exploration.unpack_extras(sv, start[sv], func(inst, _id): sv.world.map.add_item(sv.cell(), inst))
		_unload_new(vh, cargo0)
		Game.note("events", tr("Not enough supplies for %.0f h of scouting. Missing: %s.") % [hrs * 2.0, miss], Color(1, 0.6, 0.5))
		Sound.ui("menu_error")
		return
	world.expl.send_scouts(who, scout_h, start, vh)
	_fill()


## How long the scouts will be out: the range's hours on foot, less in a vehicle.
func _scout_trip_h(who: Array, vh) -> float:
	var trip: Dictionary = world.expl.scout_trip_info(vh, scout_h, max(1, who.size())) if vh != null else {}
	return scout_h / world.expl.scout_speedup(who, trip)


func _scout_info() -> void:
	if scout_time != null:
		scout_time.text = tr("~%.0f h") % _scout_trip_h(_chosen(), _picked_vehicle())
	if scout_info == null:
		return
	scout_info.visible = Settings.debug_mode   # the odds are for debugging only
	var band := Locations.trip_band(scout_h)
	var n: int = Locations.trip_searches(scout_h, max(1, _chosen().size()))
	var p: float = Locations.trip_chance(scout_h, world.expl.known)
	scout_info.text = Lang.n("Range %.1f-%.1f km · %d search · ~%d%% chance to find something per search · %d%% injury risk", "Range %.1f-%.1f km · %d searches · ~%d%% chance to find something per search · %d%% injury risk", n) % [
		band[0], band[1], n, int(round(p * 100.0)), int(round(world.expl.scout_injury_chance(scout_h) * 100.0))]


func _expedition() -> void:
	var who := _chosen()
	var locs := _selected()
	if locs.is_empty() and picked >= 0 and picked < world.expl.known.size():
		locs = [world.expl.known[picked]]
	if who.is_empty() or locs.is_empty():
		Game.note("events", tr("Select a location and a party."), Color(1, 0.7, 0.5))
		return
	# a chain: the closest first, the rest after it
	var loc: Dictionary = locs[0]
	var chain: Array = locs.slice(1)
	var each: Dictionary = {"distance_km": _each_way_km() if not chain.is_empty() else float(loc.distance_km)}
	var vh = _picked_vehicle()
	var trip := {}
	if vh != null:
		var why := _veh_info()
		if why != "":
			Game.note("events", tr("Cannot take the %s: %s.") % [vh.vname, why], Color(1, 0.6, 0.5))
			Sound.ui("menu_error")
			return
		var inf: Dictionary = VehicleTrips.info(vh, float(each.distance_km), who.size())
		if inf.mode == "drive":
			trip = {"mode": "drive", "kmh": inf.kmh}
	var title := tr("Supplies for the %s") % loc.name if chain.is_empty() else tr("Supplies for %d places") % locs.size()
	if manual_supplies:
		var h1: float = world.expl.travel_hours(each, trip, 1.0, who)
		open_supplies(title, who, h1, 1.0, func(start): world.expl.send_expedition(loc, who, start, vh, chain), vh)
		return
	# they take what they need for both ways from storage and go
	var start := {}
	for sv in who:
		start[sv] = Exploration.pack_counts(sv)
	var hrs: float = world.expl.travel_hours(each, trip, 1.0, who)
	var cargo0: Array = vh.cargo_items() if vh != null else []
	var miss: String = TravelFood.auto_pack(world, who, hrs, 1.0, vh)
	if miss != "":
		for sv in who:
			Exploration.unpack_extras(sv, start[sv], func(inst, _id): sv.world.map.add_item(sv.cell(), inst))
		_unload_new(vh, cargo0)
		Game.note("events", tr("Not enough supplies for %.1f h there and %.1f h back. Missing: %s.") % [hrs, hrs, miss], Color(1, 0.6, 0.5))
		Sound.ui("menu_error")
		return
	world.expl.send_expedition(loc, who, start, vh, chain)
	_fill()


## Not going after all: what was loaded into the vehicle for the trip (not
## in `before`) is put down beside it.
func _unload_new(vh, before: Array) -> void:
	if vh == null or not is_instance_valid(vh):
		return
	var out: Array = []
	for p in vh.parts:
		for it in p.get("items", []).duplicate():
			if not before.any(func(o): return is_same(o, it)):
				p.items.erase(it)
				out.append(it)
	if not out.is_empty():
		vh.dirty()
		world.map.add_items(world._beside_vehicles(vh.mount_cell(Vector2i.ZERO)), out)


## Packing screen: pick extra supplies from storage for the party to carry.
## What they still carry when they come home is put away like loot.
## hrs: hours each way; mult: share of a day's food and water they need (scouts forage).
## vh: the vehicle they take (supplies can go in its cargo too).
func open_supplies(title: String, who: Array, hrs: float, mult: float, send: Callable, vh = null) -> void:
	var start := {}
	for s in who:
		start[s] = Exploration.pack_counts(s)
	if vh != null and (not is_instance_valid(vh) or vh.stats().cargo_l <= 0.0):
		vh = null
	var cargo0: Array = vh.cargo_items() if vh != null else []
	var v: VBoxContainer = hud._open_popup(title, "send")
	var was_paused: bool = Game.paused
	Game.paused = true
	Game.speed_changed.emit()
	var panel := LootPanel.new(hud, who, "send", vh)
	v.add_child(panel)
	var h := UI.hbox(8)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(sp)
	var sent := [false]
	var cancel := UI.button(tr("Cancel"), func(): hud.close_popup())
	h.add_child(cancel)
	var go := UI.button(tr("Set out"), func():
		if TravelFood.short(who, hrs, mult, vh) != "":
			return
		sent[0] = true
		hud.close_popup()
		send.call(start)
		_fill())
	go.custom_minimum_size.x = 120
	h.add_child(go)
	# food and water for the road: enough for there and back before they can go
	var need_l := UI.label("", 12, UI.DIM)
	need_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	need_l.custom_minimum_size.x = 600
	v.add_child(need_l)
	v.add_child(h)
	var upd := func():
		if not is_instance_valid(need_l):
			return
		var nd := TravelFood.need(who, hrs, mult)
		var hv := TravelFood.carried(who, vh)
		var sh := TravelFood.short(who, hrs, mult, vh)
		need_l.text = (tr("Scouting %.0f h, half rations") % (hrs * 2.0) if mult < 1.0 else tr("For %.1f h there and %.1f h back") % [hrs, hrs]) + tr(": food %d / %d kcal, water %.1f / %.1f L%s") % [
			int(hv.kcal), int(ceil(nd.kcal)), TravelFood.litres(hv.quench), TravelFood.litres(nd.quench),
			(tr("  ·  Missing: ") + sh) if sh != "" else tr("  ·  Enough")]
		need_l.add_theme_color_override("font_color", Color(1.0, 0.7, 0.5) if sh != "" else Color(0.6, 1.0, 0.6))
		go.disabled = sh != ""
		go.tooltip_text = (tr("Pack %s first.") % sh) if sh != "" else ""
	upd.call()
	var tm := Timer.new()
	tm.wait_time = 0.25
	tm.autostart = true
	tm.timeout.connect(upd)
	v.add_child(tm)
	v.tree_exiting.connect(func():
		Game.paused = was_paused
		Game.speed_changed.emit()
		if not sent[0]:
			# not going after all: put the supplies back down
			for s in who:
				if is_instance_valid(s) and s.alive:
					Exploration.unpack_extras(s, start[s], func(inst, _id): s.world.map.add_item(s.cell(), inst))
			_unload_new(vh, cargo0))
