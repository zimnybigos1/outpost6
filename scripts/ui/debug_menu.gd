## Debug menu (Settings → Debug mode, or F12): spawn items and monsters,
## add survivors, force events, reveal locations, hurry travelling parties.
extends PanelContainer
const Professions = preload("res://scripts/game/professions.gd")
const ItemGroups = preload("res://scripts/core/itemgroups.gd")

const UI = preload("res://scripts/ui/ui.gd")
const Search = preload("res://scripts/game/search.gd")
const Locations = preload("res://scripts/game/locations.gd")
const WildMap = preload("res://scripts/world/wild_map.gd")

var world
var hud
var tabs: TabContainer
var item_search: LineEdit
var item_list: ItemList
var item_count: SpinBox
var item_ids: Array = []
var mon_search: LineEdit
var mon_list: ItemList
var mon_ids: Array = []
var loc_search: LineEdit
var loc_list: ItemList
var loc_cands: Array = []
var party_box: VBoxContainer
var hint: Label


func _init(w, h) -> void:
	world = w
	hud = h


func _ready() -> void:
	custom_minimum_size = Vector2(620, 420)
	var v := UI.vbox(6)
	add_child(v)
	v.add_child(UI.label("Debug", 16, Color(1, 0.55, 0.4)))
	var see := CheckBox.new()
	see.text = "See everything"
	see.button_pressed = Settings.debug_reveal
	see.toggled.connect(func(on: bool): world.set_see_all(on))
	var row := UI.hbox(8)
	row.add_child(see)
	var pb := UI.button("Profiler (F3)", func(): hud.toggle_profiler())
	row.add_child(pb)
	# rewrite res://lang/en from the code and the data, update the others
	row.add_child(UI.button("Update language files", func():
		var r: Dictionary = load("res://scripts/core/lang_tool.gd").update()
		hint.text = str(r.get("error", "Language files: %d game strings, %d content strings%s." % [r.game, r.content,
			"" if r.languages.is_empty() else ", updated " + ", ".join(r.languages.keys())]))
		Game.dlog("lang", "Language files updated: %s" % JSON.stringify(r))))
	v.add_child(row)
	hint = UI.label("", 12, UI.DIM)
	v.add_child(hint)
	tabs = TabContainer.new()
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(tabs)
	_items_tab()
	_monsters_tab()
	_tiles_tab()
	_vehicles_tab()
	_events_tab()
	_locations_tab()


# ---------------------------------------------------------------- items

func _items_tab() -> void:
	var v := UI.vbox(4)
	v.name = "Items"
	tabs.add_child(v)
	var row := UI.hbox(4)
	v.add_child(row)
	item_search = LineEdit.new()
	item_search.placeholder_text = "Search items"
	item_search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	item_search.text_changed.connect(func(_text): _fill_items())
	row.add_child(item_search)
	row.add_child(UI.label("Count", 12, UI.DIM))
	item_count = SpinBox.new()
	item_count.min_value = 1
	item_count.max_value = 1000
	item_count.value = 1
	row.add_child(item_count)
	item_count.value_changed.connect(func(_v): _rearm("debug_item", _place_item))
	item_list = ItemList.new()
	item_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	item_list.item_activated.connect(func(_i): _place_item())
	item_list.item_selected.connect(func(_i): _place_item())   # picking one is as good as pressing Place
	v.add_child(item_list)
	var b := UI.hbox(4)
	v.add_child(b)
	b.add_child(UI.button("Place on map", _place_item))
	b.add_child(UI.button("Give to selected survivor", _give_item))
	b.add_child(UI.button("Inspect", func():
		_disarm()
		var id := _picked(item_list, item_ids)
		if id != "":
			hud.open_inspect(id)))
	_fill_items()


func _fill_items() -> void:
	item_list.clear()
	item_ids.clear()
	var q := item_search.text.strip_edges()
	var ids: Array = Content.items.keys()
	ids.sort_custom(func(a, b): return Content.item_name(a) < Content.item_name(b))
	for id in ids:
		if item_ids.size() >= 500:
			break
		if q != "" and not Search.item_matches(id, q):
			continue
		item_ids.append(id)
		item_list.add_item("%s  [%s]" % [Content.item_name(id), id])


## An option changed while that kind of thing is being placed: place it
## with the new option.
func _rearm(mode: String, place: Callable) -> void:
	if str(world.tool.get("mode", "")) == mode:
		place.call()


## Another button pressed after picking something: stop placing it.
func _disarm() -> void:
	if world.debug_tool_on():
		world.set_tool({"mode": "select"})
		if hud != null and hud.has_method("on_tool_cancelled"):
			hud.on_tool_cancelled()


func _picked(list: ItemList, ids: Array) -> String:
	var sel := list.get_selected_items()
	if sel.is_empty() or sel[0] >= ids.size():
		return ""
	return str(ids[sel[0]])


func _place_item() -> void:
	var id := _picked(item_list, item_ids)
	if id == "":
		return
	world.set_tool({"mode": "debug_item", "id": id, "n": int(item_count.value)})
	hint.text = "Click or drag to drop %d × %s." % [int(item_count.value), Content.item_name(id)]


func _give_item() -> void:
	_disarm()
	var id := _picked(item_list, item_ids)
	var s = world.selected
	if id == "" or s == null or not is_instance_valid(s):
		hint.text = "Select a survivor and an item first."
		return
	for inst in load("res://scripts/game/power.gd").debug_items(id, int(item_count.value)):   # (batteries full)
		s.inventory_add(inst)
	Game.note("other", "[debug] %s gets %d × %s." % [s.sname, int(item_count.value), Content.item_name(id)], Color(1, 0.6, 0.4))


# ------------------------------------------------------------- vehicles

var veh_search: LineEdit
var veh_list: ItemList
var veh_ids: Array = []
var veh_status: OptionButton
var veh_fuel: SpinBox
var veh_face: OptionButton


func _vehicles_tab() -> void:
	var v := UI.vbox(4)
	v.name = "Vehicles"
	tabs.add_child(v)
	veh_search = LineEdit.new()
	veh_search.placeholder_text = "Search vehicles…"
	veh_search.text_changed.connect(func(_text): _fill_vehicles())
	v.add_child(veh_search)
	veh_list = ItemList.new()
	veh_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	veh_list.item_activated.connect(func(_i): _place_vehicle())
	veh_list.item_selected.connect(func(_i): _place_vehicle())   # picking one is as good as pressing Place
	v.add_child(veh_list)
	var row := UI.hbox(6)
	v.add_child(row)
	veh_status = OptionButton.new()
	for t in ["As new", "Knocked about", "Wrecked"]:
		veh_status.add_item(t)
	row.add_child(veh_status)
	row.add_child(UI.label("Fuel %", 12, UI.DIM))
	veh_fuel = SpinBox.new()
	veh_fuel.min_value = 0
	veh_fuel.max_value = 100
	veh_fuel.value = 100
	row.add_child(veh_fuel)
	veh_face = OptionButton.new()
	for t in ["Facing north", "Facing east", "Facing south", "Facing west", "Any way"]:
		veh_face.add_item(t)
	row.add_child(veh_face)
	row.add_child(UI.button("Place (click)", _place_vehicle))
	for ob in [veh_status, veh_face]:
		ob.item_selected.connect(func(_i): _rearm("debug_vehicle", _place_vehicle))
	veh_fuel.value_changed.connect(func(_v): _rearm("debug_vehicle", _place_vehicle))
	_fill_vehicles()


func _fill_vehicles() -> void:
	veh_list.clear()
	veh_ids.clear()
	var q := veh_search.text.strip_edges().to_lower()
	var V = world.VParts
	var ids: Array = Content.vehicle_protos.keys().filter(func(k): return V.land_vehicle(k) and V.proto_parts(k).size() > 0)
	ids.sort_custom(func(a, b): return V.proto_name(a) < V.proto_name(b))
	for id in ids:
		var nm: String = V.proto_name(id)
		if q != "" and not nm.to_lower().contains(q) and not str(id).contains(q):
			continue
		veh_ids.append(id)
		veh_list.add_item("%s  [%s]  %d parts" % [nm, id, V.proto_parts(id).size()])


func _place_vehicle() -> void:
	var id := _picked(veh_list, veh_ids)
	if id == "":
		hint.text = "Pick a vehicle first."
		return
	var faces := [-PI / 2.0, 0.0, PI / 2.0, PI, -1.0]
	world.set_tool({"mode": "debug_vehicle", "id": id, "status": [0, -1, 1][veh_status.selected], "fuel": int(veh_fuel.value), "face": faces[veh_face.selected]})
	hint.text = "Click to place a %s." % world.VParts.proto_name(id)


# ------------------------------------------------------------- monsters

var mon_friendly: CheckBox


func _monsters_tab() -> void:
	var v := UI.vbox(4)
	v.name = "Monsters"
	tabs.add_child(v)
	mon_search = LineEdit.new()
	mon_search.placeholder_text = "Search monsters…"
	mon_search.text_changed.connect(func(_text): _fill_monsters())
	v.add_child(mon_search)
	mon_list = ItemList.new()
	mon_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	mon_list.item_activated.connect(func(_i): _place_monster())
	mon_list.item_selected.connect(func(_i): _place_monster())   # picking one is as good as pressing Place
	v.add_child(mon_list)
	var b := UI.hbox(4)
	v.add_child(b)
	b.add_child(UI.button("Place on map", _place_monster))
	mon_friendly = CheckBox.new()
	mon_friendly.text = "On our side"
	mon_friendly.tooltip_text = "Fights for you"
	b.add_child(mon_friendly)
	mon_friendly.toggled.connect(func(_on): _rearm("debug_monster", _place_monster))
	b.add_child(UI.button("Kill all monsters", func():
		_disarm()
		for m in world.monsters.duplicate():
			if m.alive:
				m.hp = 0.0
				m.die()
		Game.note("other", "[debug] All monsters killed.", Color(1, 0.6, 0.4))))
	_fill_monsters()


func _fill_monsters() -> void:
	mon_list.clear()
	mon_ids.clear()
	var q := mon_search.text.strip_edges().to_lower()
	var ids: Array = Content.monsters.keys()
	ids.sort()
	for id in ids:
		var m: Dictionary = Content.monsters[id]
		var n := Content.tr_name(m.get("name", id))
		if q != "" and not (n.to_lower().contains(q) or str(id).contains(q)):
			continue
		mon_ids.append(id)
		mon_list.add_item("%s  [%s]  diff %.1f" % [n, id, Content.monster_difficulty(id)])


func _place_monster() -> void:
	var id := _picked(mon_list, mon_ids)
	if id == "":
		return
	var fr: bool = mon_friendly != null and mon_friendly.button_pressed
	world.set_tool({"mode": "debug_monster", "id": id, "friendly": fr})
	hint.text = ("Click to place %s (on our side)." if fr else "Click to place %s (it joins the attackers).") % Content.tr_name(Content.monsters[id].get("name", id))


# ---------------------------------------------------------------- tiles

var tile_kind: OptionButton
var tile_search: LineEdit
var tile_list: ItemList
var tile_ids: Array = []
const TILE_KINDS := [["ter", "Terrain"], ["furn", "Furniture"], ["trap", "Traps"]]


func _tiles_tab() -> void:
	var v := UI.vbox(4)
	v.name = "Tiles"
	tabs.add_child(v)
	var top := UI.hbox(4)
	v.add_child(top)
	tile_kind = OptionButton.new()
	for k in TILE_KINDS:
		tile_kind.add_item(k[1])
	tile_kind.item_selected.connect(func(_i): _fill_tiles())
	top.add_child(tile_kind)
	tile_search = LineEdit.new()
	tile_search.placeholder_text = "Search…"
	tile_search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tile_search.text_changed.connect(func(_text): _fill_tiles())
	top.add_child(tile_search)
	tile_list = ItemList.new()
	tile_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tile_list.item_activated.connect(func(_i): _place_tile())
	tile_list.item_selected.connect(func(_i): _place_tile())   # picking one is as good as pressing Place
	v.add_child(tile_list)
	var b := UI.hbox(4)
	v.add_child(b)
	b.add_child(UI.button("Place (click or drag)", _place_tile))
	b.add_child(UI.button("Erase furniture and traps", func():
		world.set_tool({"mode": "debug_tile", "kind": "erase", "id": ""})
		hint.text = "Click or drag to remove furniture and traps."))
	_fill_tiles()


func _fill_tiles() -> void:
	tile_list.clear()
	tile_ids.clear()
	var kind: String = TILE_KINDS[tile_kind.selected][0]
	var src: Dictionary = Content.terrain if kind == "ter" else (Content.furniture if kind == "furn" else Content.traps)
	var q := tile_search.text.strip_edges().to_lower()
	var ids: Array = src.keys()
	ids.sort()
	for id in ids:
		var n := Content.tr_name(src[id].get("name", id))
		if q != "" and not (n.to_lower().contains(q) or str(id).contains(q)):
			continue
		tile_ids.append(id)
		tile_list.add_item("%s  [%s]" % [n, id])
		if tile_ids.size() >= 1500:
			break


func _place_tile() -> void:
	var id := _picked(tile_list, tile_ids)
	if id == "":
		return
	var kind: String = TILE_KINDS[tile_kind.selected][0]
	world.set_tool({"mode": "debug_tile", "kind": kind, "id": id})
	hint.text = "Click or drag to place %s." % id


# --------------------------------------------------------------- events

func _events_tab() -> void:
	var sc := ScrollContainer.new()
	sc.name = "Survivors & events"
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	tabs.add_child(sc)
	var v := UI.vbox(4)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(v)
	var base: bool = world.mode == "base"
	var dmsg := func(t: String): Game.note("other", "[debug] " + t, Color(1, 0.6, 0.4))

	# --- events: every event in the pool (horde.events), read from the data
	var g := _group(v, "Events", true)
	var pool: Dictionary = world.horde.cfg().get("events", {}) if world.horde != null else {}
	var keys: Array = pool.keys()
	keys.sort()
	for k in keys:
		var ev: String = str(k)
		_btn(g, "Start now: %s" % _event_name(ev), func():
			_start_event(ev), base)
	_btn(g, "Bandit raid with a vehicle", func():
		if world.events.bandits_active:
			hint.text = "Bandits are already here."
		else:
			world.events.bandits_now(true), base)
	_btn(g, "Roll a random event now", func():
		if world.events.busy():
			hint.text = "An event is already under way."
		else:
			var ev2: String = world.horde.pick_event()
			dmsg.call("Event: %s." % _event_name(ev2))
			_start_event(ev2), base)
	_btn(g, "Stranger at the gate (sick)", func(): _joiner("sick"), base)
	_btn(g, "Stranger at the gate (hostile)", func(): _joiner("hostile"), base)
	_btn(g, "Attention +100", func():
		world.horde.attention += 100.0
		dmsg.call("Attention %.0f." % world.horde.attention), base)
	_btn(g, "Attention to 0", func():
		world.horde.attention = 0.0
		dmsg.call("Attention 0."), base)

	# --- survivors
	g = _group(v, "Survivors", false)
	_btn(g, "Add a random survivor", _add_survivor, base)
	_btn(g, "Add an overpowered survivor (testing)", _add_marbo)
	_btn(g, "Heal everyone", func():
		for s in world.survivors:
			s.hp = s.max_hp
			for e in ["bleed", "bite", "infected", "o6_flu"]:
				s.effects.erase(e)
			s.kcal_deficit = 0.0
			s.thirst = 0.0
			s.fatigue = 0.0
		dmsg.call("Everyone is healed, fed and rested."))
	_btn(g, "Teleport the selected survivors (click)", func():
		var who: Array = world.teleport_group()
		if who.is_empty():
			hint.text = "Select a survivor first."
			return
		world.set_tool({"mode": "debug_teleport"})
		hint.text = "Click where %s go%s (click again to move them again; right-click to stop)." % [who[0].sname if who.size() == 1 else "the %d of them" % who.size(), "es" if who.size() == 1 else ""])
	_btn(g, "Turn a survivor hostile (selected)", func():
		if world.selected != null and is_instance_valid(world.selected) and world.selected in world.survivors:
			world.betray(world.selected), base)

	# --- spawning
	g = _group(v, "Spawning", false)
	_btn(g, "Spawn a neutral NPC (middle of the screen)", func():
		var cls: Array = Content.balance().get("npcs", {}).get("stranger_classes", ["NC_SCAVENGER"])
		var at: Vector2i = world.map.nearest_passable(Vector2i(floori(world.camera.position.x / world.map.T), floori(world.camera.position.y / world.map.T)))
		var npc = world.add_npc(world.NpcAi.make(str(cls[world.rng.randi() % cls.size()]), world.rng), at, "neutral")
		dmsg.call("%s, %s, is here." % [npc.sname, npc.profession]))
	_btn(g, "Spawn a random vehicle (click)", func():
		var ids: Array = Content.vehicle_protos.keys().filter(func(k): return world.VParts.land_vehicle(k) and world.VParts.proto_parts(k).size() > 0)
		var vid: String = str(ids[world.rng.randi() % ids.size()])
		world.set_tool({"mode": "debug_vehicle", "id": vid})
		hint.text = "Click to place a %s." % world.VParts.proto_name(vid))
	_btn(g, "Spawn a car (click)", func():
		world.set_tool({"mode": "debug_vehicle", "id": "car"})
		hint.text = "Click to place a car.")
	_btn(g, "Spawn a portable generator (click)", func():
		world.set_tool({"mode": "debug_vehicle", "id": "portable_generator"})
		hint.text = "Click to place a portable generator.")
	_btn(g, "Wild animals now (at the edge)", func():
		var got: Array = world.events.animals_arrive() if world.events != null else []
		if got.is_empty():
			hint.text = "Nothing came (try again)."
		else:
			dmsg.call("%d %s." % [got.size(), got[0].mid]), base)

	# --- time and weather
	g = _group(v, "Time & weather", false)
	for sn in ["spring", "summer", "autumn", "winter"]:
		_btn(g, "Skip to %s" % sn, func():
			world.env.skip_to_season(sn)
			if sn == "summer":
				world.env.snow = 0.0
			if world.snow_layer != null:
				world.snow_layer.refresh()
			dmsg.call("It's the first day of %s." % sn))
	_btn(g, "Skip 1 hour", func():
		Game.time += 3600.0
		dmsg.call("+1 hour."))
	# for testing the late game (horde size, monster evolution);
	# only the clock moves: food, crops and needs don't age with it
	_btn(g, "Skip 30 days", func():
		skip_days(world, 30.0)
		dmsg.call("+30 days: day %d, %s. Hordes now: %d monsters (medium, before evolution)." % [int(Game.days_since_arrival()) + 1, world.env.season_name().to_lower(), world.horde.pick_members().size()]))
	_btn(g, "Next weather", func():
		world.env.next_change = 0.0
		world.env.update()
		dmsg.call("Weather: %s." % world.env.weather_name()))

	# --- power
	g = _group(v, "Power", false)
	var gl := UI.label("", 12, UI.DIM)
	g.add_child(gl)
	g.add_child(Control.new())
	var show_grid := func():
		var gr = world.grid
		gl.text = "No grid" if gr == null else "Grid: %d / %d kJ (own %d / %d), +%d W −%d W" % [int(gr.total()), int(gr.total_capacity()), int(gr.stored), int(gr.capacity()), int(gr.made_w), int(gr.used_w)]
	show_grid.call()
	var each_battery := func(full: bool) -> int:
		var n := 0
		for vh in world.vehicles:
			for p in vh.parts:
				if world.VParts.battery_kj(p.id) > 0.0:
					p.fuel_id = "battery"
					p.fuel = world.VParts.battery_kj(p.id) if full else 0.0
					n += 1
			vh.dirty()
		return n
	var each_tank := func(full: bool) -> int:
		var n := 0
		for vh in world.vehicles:
			for p in vh.parts:
				if world.VParts.tank_ml(p.id) > 0.0:
					if str(p.fuel_id) == "":
						p.fuel_id = vh.primary_fuel() if vh.primary_fuel() != "" else "gasoline"
					p.fuel = world.VParts.tank_ml(p.id) if full else 0.0
					n += 1
			vh.dirty()
		return n
	_btn(g, "Fill the grid's batteries", func():
		world.grid.scan()
		world.grid.stored = world.grid.capacity()
		show_grid.call()
		dmsg.call("Grid batteries full (%d kJ)." % int(world.grid.stored)))
	_btn(g, "Empty the grid's batteries", func():
		world.grid.stored = 0.0
		show_grid.call()
		dmsg.call("Grid batteries empty."))
	_btn(g, "Fill every vehicle's batteries", func():
		dmsg.call("%d vehicle batteries full." % each_battery.call(true))
		show_grid.call())
	_btn(g, "Empty every vehicle's batteries", func():
		dmsg.call("%d vehicle batteries empty." % each_battery.call(false))
		show_grid.call())
	_btn(g, "Fill every vehicle's tanks (generators too)", func():
		dmsg.call("%d tanks full." % each_tank.call(true)))
	_btn(g, "Empty every vehicle's tanks", func():
		dmsg.call("%d tanks empty." % each_tank.call(false)))
	_btn(g, "Start every generator (engines running parked)", func():
		var n := 0
		for vh in world.vehicles:
			if vh.stats().engines > 0 and vh.parts.any(func(p): return world.VParts.has_flag(str(p.id), "ALTERNATOR")):
				vh.run_parked = true
				vh.hotwired = true
				n += 1
		dmsg.call("%d generators started." % n))
	_btn(g, "Stop every generator", func():
		for vh in world.vehicles:
			vh.run_parked = false
		dmsg.call("Generators stopped."))
	_btn(g, "Fill item batteries and fuel (everything)", func():
		var P = load("res://scripts/game/power.gd")
		var n := 0
		for it in P.all_charged_things(world):
			if P.takes_cell(it.id) and str(it.get("mag", "")) == "":
				it["mag"] = P.cells_for(it.id)[0]
			it["loaded"] = P.capacity(it)
			n += 1
		dmsg.call("%d items charged or filled." % n))
	_btn(g, "Empty item batteries and fuel (everything)", func():
		var P = load("res://scripts/game/power.gd")
		var n := 0
		for it in P.all_charged_things(world):
			it["loaded"] = 0
			n += 1
		dmsg.call("%d items flat or empty." % n))
	_btn(g, "Plug every vehicle near a connector into the grid", func():
		var n := 0
		for vh in world.vehicles:
			if not world.grid.links.has(vh.uid):
				var cc: Vector2i = world.grid.connector_for(vh, "jumper_cable_heavy")
				if cc.x >= 0:
					world.grid.link(vh, cc, "jumper_cable_heavy", null)
					n += 1
		show_grid.call()
		dmsg.call("%d vehicles plugged in (debug cables)." % n))


## A header that opens and closes the list of buttons under it.
func _group(parent: Control, title: String, open: bool) -> GridContainer:
	var hdr := Button.new()
	hdr.flat = true
	hdr.alignment = HORIZONTAL_ALIGNMENT_LEFT
	hdr.add_theme_font_size_override("font_size", UI.fs(14))
	hdr.focus_mode = Control.FOCUS_NONE
	parent.add_child(hdr)
	var g := GridContainer.new()
	g.columns = 2
	g.visible = open
	parent.add_child(g)
	var set_txt := func(): hdr.text = ("▾ " if g.visible else "▸ ") + title
	set_txt.call()
	hdr.pressed.connect(func():
		g.visible = not g.visible
		set_txt.call())
	return g


func _btn(g: Control, text: String, cb: Callable, enabled: bool = true) -> Button:
	# (another button after picking something to place: stop placing it;
	# the buttons that pick a place arm their own tool after this)
	var b := UI.button(text, func():
		_disarm()
		cb.call())
	b.custom_minimum_size.x = 280
	b.disabled = not enabled
	g.add_child(b)
	return b


## "horde_small" -> "Horde (small)", "animals" -> "Animals".
static func _event_name(ev: String) -> String:
	if ev.begins_with("horde_"):
		return "Horde attack (%s)" % ev.substr(6)
	return {"animals": "Wild animals spotted", "bandits": "Bandit raid", "stranger": "Stranger at the gate", "location_spotted": "Location spotted (a map extra)"}.get(ev, ev.replace("_", " ").capitalize())


## Starts an event at once (a horde comes now, without its warning).
func _start_event(ev: String) -> void:
	if ev.begins_with("horde_"):
		if world.horde.active:
			hint.text = "A horde is already here."
			return
		world.horde.peak = world.horde.attention
		world.horde.tier = ev.substr(6)
		world.horde.launch()
		return
	if ev == "bandits":
		if not world.events.bandits_active:
			world.events.bandit_time = Game.time
		return
	world.horde.start_event(ev)


func _add_survivor() -> void:
	var d: Dictionary = world.events.make_joiner()
	d.hostile = false
	d.sick = false
	var s = world.add_survivor(d)
	Game.note("other", "[debug] %s (%s) joins." % [s.sname, s.profession], Color(1, 0.6, 0.4))


## A one-man army for testing: power armour, a sword, an M249 and a
## thousand rounds, every skill maxed, a body full of bionics, and Tough as
## Nails. He's called what he's called.
func _add_marbo() -> void:
	var ev = world.events if world.events != null else Game.base_world.events   # (a raid site has none of its own)
	var d: Dictionary = ev.make_joiner()
	d.name = "Sly Marbo"
	d.male = true
	d.hostile = false
	d.sick = false
	d.profession = "One-man army"
	d.stats = {"str": 20, "dex": 18, "int": 12, "per": 18}
	d.skills = {}
	for sk in Content.skills:   # (every skill maxed)
		d.skills[sk] = 10
	d.kit = []
	d.tasks = Professions.tasks_for(d.skills)
	d.traits = ["TOUGH"]   # (always the same: not a roll)
	d.prof_traits = []
	# bionics to test with (those this content has)
	d.cbms = ["bio_power_storage", "bio_power_storage", "bio_power_storage", "bio_metabolics", "bio_carbon", "bio_str_enhancer", "bio_weight",
		"bio_night_vision", "bio_flashlight", "bio_claws", "bio_laser", "bio_nanobots", "bio_tools"].filter(func(b): return Content.bionics.has(b))
	var s
	if world.mode == "base":
		s = world.add_survivor(d)
	else:
		# on a raid he turns up beside the party
		var near: Vector2i = world.entry_cell()
		if Game.controlled != null and Game.controlled in world.survivors:
			near = Game.controlled.cell()
		elif not world.survivors.is_empty():
			near = world.survivors[0].cell()
		s = load("res://scripts/actors/survivor.gd").new()
		s.setup(world, d, world.map.center(world.map.nearest_passable(near)))
		world.attach_survivor(s, near)
	s.inventory.clear()
	# power armour: Cataclysm's exoskeleton, plating and helmet, or the base
	# game's suit and helmet (the same plating and helmet ids, no exoskeleton)
	for id in ["power_armor_exo_2", "power_armor_plating_2", "power_armor_helmet_basic"]:
		if Content.items.has(id):
			var a := ItemGroups.make(id, 1)
			s.inventory_add(a)
			s.wear(a)
	# a UPS with a full cell, to run the power armour (CBN USE_UPS)
	if Content.items.has("UPS_off"):
		var ups: Dictionary = ItemGroups.make("UPS_off", 1)
		load("res://scripts/game/power.gd").init_full(ups)
		s.inventory_add(ups)
	var sword := "katana" if Content.items.has("katana") else "longsword"
	if Content.items.has(sword):
		s.inventory_add(ItemGroups.make(sword, 1))
	if Content.items.has("m249"):
		var g := ItemGroups.make("m249", 1)
		ItemGroups._load_gun(g)
		# its ammo (5.56 where there is some, else what it takes): loaded, and
		# thousands more
		var ammo: Array = Content.ammo_items_for(load("res://scripts/game/gunmods.gd").ammo_types(g))
		var aid: String = "556" if ammo.has("556") else (str(ammo[0]) if not ammo.is_empty() else "")
		if aid != "":
			g["ammo"] = aid
			g["loaded"] = maxi(load("res://scripts/game/gunmods.gd").capacity(g), 200)
			s.inventory_add(ItemGroups.make(aid, 3000))
		s.inventory_add(g)
		s.wield_item(s.inventory.find(g))
	s.hp = s.max_hp
	Game.note("other", "[debug] Sly Marbo has arrived. Nobody saw him come in.", Color(1, 0.6, 0.4))


func _joiner(kind: String) -> void:
	if not world.events.pending.is_empty():
		hint.text = "A stranger is already waiting for an answer."
		return
	var d: Dictionary = world.events.make_joiner()
	d.hostile = kind == "hostile"
	d.sick = kind == "sick"
	world.events.pending = d
	world.events.joiner_arrived.emit(d)


# ------------------------------------------------------ locations / parties

func _locations_tab() -> void:
	var v := UI.vbox(4)
	v.name = "Locations & parties"
	tabs.add_child(v)
	if world.mode != "base":
		v.add_child(UI.label("Available at the base.", 13, UI.DIM))
		return
	loc_search = LineEdit.new()
	loc_search.placeholder_text = "Search locations"
	loc_search.text_changed.connect(func(_text): _fill_locations())
	v.add_child(loc_search)
	loc_list = ItemList.new()
	loc_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	loc_list.item_activated.connect(func(_i): _scout())
	v.add_child(loc_list)
	v.add_child(UI.button("Scout this location (add to known)", _scout))
	v.add_child(UI.label("Parties away", 13, UI.ACCENT))
	party_box = UI.vbox(3)
	v.add_child(party_box)
	_fill_locations()
	_fill_parties()


func _fill_locations() -> void:
	loc_list.clear()
	loc_cands.clear()
	var q := loc_search.text.strip_edges().to_lower()
	var all: Array = []
	for k in WildMap.KINDS:
		all.append({"wild": k, "name": str(WildMap.kind_cfg(k).get("name", k.capitalize())), "key": "wild_" + k, "kind": "wild"})
	# map extras: a supply drop, a crash site…
	var MX = load("res://scripts/game/map_extras.gd")
	for id in MX.enabled():
		all.append({"extra": id, "name": MX.name_of(id), "key": id, "kind": "map extra"})
	all.append_array(Locations.candidates())
	for c in all:
		if loc_cands.size() >= 400:
			break
		if q != "" and not (str(c.name).to_lower().contains(q) or str(c.key).contains(q)):
			continue
		loc_cands.append(c)
		loc_list.add_item("%s  [%s, %s]" % [c.name, c.key, c.kind])


func _scout() -> void:
	var sel := loc_list.get_selected_items()
	if sel.is_empty():
		return
	var c: Dictionary = loc_cands[sel[0]]
	var loc: Dictionary
	if c.has("extra"):
		loc = load("res://scripts/game/map_extras.gd").make_location(world.rng, str(c.extra))
	elif c.has("wild"):
		loc = WildMap.make_location(c.wild, world.rng)
	else:
		loc = c.duplicate(true)
		loc["distance_km"] = snappedf(world.rng.randf_range(1.0, 6.0), 0.1)
		loc["visited"] = 0
		world.expl.known_keys[c.key] = true
	world.expl.known.append(loc)
	Game.note("other", "[debug] Scouted: %s (%.1f km)." % [loc.name, loc.distance_km], Color(1, 0.6, 0.4))


func _fill_parties() -> void:
	if party_box == null:
		return
	UI.clear(party_box)
	if world.expl.groups.is_empty():
		party_box.add_child(UI.label("Nobody is away.", 12, UI.DIM))
	for g in world.expl.groups:
		var names: PackedStringArray = []
		for s in g.members:
			names.append(s.sname)
		var h := UI.hbox(6)
		h.add_child(UI.label("%s: %s (%s)" % [g.kind, ", ".join(names), "setting out" if g.get("walking_out", false) else "%.1f h left" % (max(0.0, g.until - Game.time) / 3600.0)], 12))
		h.add_child(UI.button("Arrive now", func():
			g.until = Game.time
			_fill_parties.call_deferred()))
		party_box.add_child(h)


var _t := 0.0


func _process(dt: float) -> void:
	_t -= dt
	if _t <= 0.0:
		_t = 1.0
		_fill_parties()


## Moves the clock on. Hordes and monsters see the later date
## (bigger hordes, evolved monsters); the weather and snow don't try to
## catch up on the skipped weeks.
static func skip_days(world_, days: float) -> void:
	Game.time += days * 86400.0
	if world_.env != null:
		world_.env._last_t = Game.time
		world_.env.next_change = 0.0
		world_.env.update()
	if world_.snow_layer != null:
		world_.snow_layer.refresh()
