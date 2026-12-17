## Storage: every item in the outpost, with filters, BN-style search and a
## forecast of how long food and water will last.
extends PanelContainer

const Butchery = preload("res://scripts/game/butchery.gd")

const Supplies = preload("res://scripts/game/supplies.gd")

const UI = preload("res://scripts/ui/ui.gd")
const ItemStats = preload("res://scripts/ui/item_stats.gd")
const Search = preload("res://scripts/game/search.gd")
const Traits = preload("res://scripts/game/traits.gd")
const Needs = preload("res://scripts/game/needs.gd")
const Req = preload("res://scripts/core/requirements.gd")
const Jobs = preload("res://scripts/game/jobs.gd")
const Medicine = preload("res://scripts/game/medicine.gd")
const Disassembly = preload("res://scripts/game/disassembly.gd")


var world
var hud
var forecast: RichTextLabel
var search: LineEdit
var cat_opt: OptionButton
var carried: CheckBox
var list: VBoxContainer
var total_label: Label
var cats: Array = []
var all_stats: CheckBox
var sort_key := "name"    # a column clicked in the header: name, n, w, v or a stat
var sort_desc := false
var _cols: Array = []
var _t := 0.0


func _init(w, h) -> void:
	world = w
	hud = h


func _ready() -> void:
	custom_minimum_size = Vector2(760, 460)
	var v := UI.vbox(6)
	add_child(v)
	v.add_child(UI.label(tr("Storage"), 16, UI.ACCENT))
	forecast = RichTextLabel.new()
	forecast.bbcode_enabled = true
	forecast.fit_content = true
	forecast.scroll_active = false
	forecast.custom_minimum_size.x = 700
	v.add_child(forecast)
	var row := UI.hbox(6)
	v.add_child(row)
	search = LineEdit.new()
	search.placeholder_text = tr("Search")
	search.tooltip_text = Search.ITEM_HELP
	search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	search.text_changed.connect(func(_text): _fill())
	row.add_child(search)
	cat_opt = OptionButton.new()
	cat_opt.add_item(tr("All categories"))
	cats = Content.item_categories.keys()
	cats.sort_custom(func(a, b): return int(Content.num(Content.item_categories[a].get("sort_rank", 0))) < int(Content.num(Content.item_categories[b].get("sort_rank", 0))))
	for c in cats:
		cat_opt.add_item(Content.category_name(c))
	cat_opt.item_selected.connect(func(_i): _fill())
	row.add_child(cat_opt)
	# stat columns fit the category picked (clothing: armor, warmth...), or all
	all_stats = CheckBox.new()
	all_stats.text = tr("All stats")
	all_stats.tooltip_text = tr("Show all columns.")
	all_stats.toggled.connect(func(_b): _fill())
	row.add_child(all_stats)
	carried = CheckBox.new()
	carried.text = tr("Include carried")
	carried.toggled.connect(func(_b): _fill())
	row.add_child(carried)
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	v.add_child(sc)
	_scroll = sc
	list = UI.vbox(1)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(list)
	total_label = UI.label("", 12, UI.DIM)
	v.add_child(total_label)
	_fill()


func gather(include_carried: bool) -> Dictionary:
	return gather_items(world, include_carried)


## {id: {n, cells: [Vector2i], carried: n, rotten: n, g: weight, in: {container: n}}}
## A filled container counts as the liquid in it (empty ones as containers).
static func gather_items(world_, include_carried: bool) -> Dictionary:
	var out := {}
	var add := func(it: Dictionary, c, carried_: bool):
		if not out.has(it.id):
			out[it.id] = {"n": 0, "cells": [], "carried": 0, "rotten": 0, "g": 0.0, "in": {}}
		var o: Dictionary = out[it.id]
		o.n += int(it.n)
		o.g += Supplies.view_weight_g(it)
		if carried_:
			o.carried += int(it.n)
		if Supplies.is_rotten(it):
			o.rotten += int(it.n)
		if it.has("in"):
			for cid in it["in"]:
				o["in"][cid] = int(o["in"].get(cid, 0)) + int(it["in"][cid])
		if c != null and o.cells.size() < 50 and not c in o.cells:
			o.cells.append(c)
	for i in world_.map.items:
		var c: Vector2i = world_.map.cell_of_idx(i)
		for it in Supplies.view(world_.map.items[i]):
			add.call(it, c, false)
	if include_carried:
		for s in world_.survivors:
			for it in Supplies.view(s.inventory + s.carrying):
				add.call(it, null, true)
	return out


# ------------------------------------------------------------- forecast

## Calories in one of an item (food packages count their contents).
static func kcal_of(id: String) -> float:
	if Needs.is_food(id) or Needs.is_drink(id):
		return Needs.food_value(id).kcal
	if Needs.is_food_package(id):
		var k := 0.0
		for g in Req.resolve(Content.uncrafts.get(id, {})).components:
			if g.size() > 0:
				k += kcal_of(g[0][0]) * int(g[0][1])
		return k
	return 0.0


static func quench_of(id: String) -> float:
	if Needs.is_drink(id):
		return max(0.0, Needs.food_value(id).quench)
	if Needs.is_food_package(id):
		var q := 0.0
		for g in Req.resolve(Content.uncrafts.get(id, {})).components:
			if g.size() > 0:
				q += quench_of(g[0][0]) * int(g[0][1])
		return q
	return 0.0


func forecast_days() -> Dictionary:
	return supply_forecast(world)


static func supply_forecast(world_) -> Dictionary:
	var items := gather_items(world_, true)
	var kcal := 0.0
	var quench := 0.0
	var rotten := 0
	var dirty := 0.0
	for id in items:
		var n: int = items[id].n - items[id].rotten
		rotten += items[id].rotten
		kcal += kcal_of(id) * n
		if id == Supplies.DIRTY:
			# (untreated water isn't a safe drink, so quench_of is 0 for it)
			dirty += maxf(0.0, Needs.food_value(id).quench) * n
		else:
			quench += quench_of(id) * n
	# medicine: hit points it can heal (with the best first aider), cleanings, antibiotics
	var fa := 0.0
	var max_hp := 0.0
	for sv in world_.survivors:
		fa = max(fa, float(sv.skill("firstaid")))
		max_hp += sv.max_hp
	var med := {"hp": 0.0, "clean": 0.0, "infect": 0.0}
	for id in items:
		var n: int = items[id].n
		if n <= 0:
			continue
		var hv: Dictionary = Medicine.heal_value(id, fa)
		for k in med:
			med[k] += hv[k] * n
	var nc: Dictionary = Content.balance().get("needs", {})
	var people: int = max(1, world_.survivors.size())
	var kd := float(nc.get("kcal_per_day", 2500)) * people
	var qd := float(nc.get("quench_per_day", 500)) * people
	return {"kcal": kcal, "quench": quench, "food_days": kcal / kd, "water_days": quench / qd,
		"pump": world_.water_cells.size() > 0, "people": people,
		"rotten": rotten, "dirty_days": dirty / qd,
		"med_hp": med.hp, "med_clean": int(med.clean), "med_infect": int(med.infect), "max_hp": max_hp}


## Details for the food and water tooltips: calories (all, non-perishable),
## spoilage of what can spoil (average, the soonest to go off at the rate it
## ages where it is), litres of clean water, untreated water, other drinks.
static func supply_details(world_) -> Dictionary:
	# (a lambda can't change the function's numbers, only what's in a dictionary)
	var a := {"kcal": 0.0, "keeps": 0.0, "spoil": 0.0, "spoil_n": 0, "soonest": INF}
	var ml := {"clean": 0.0, "water": 0.0, "other": 0.0}
	# what someone with a special diet in the outpost can eat (kcal by mutation)
	var diet := {}
	for sv in world_.survivors:
		for mid in ["CARNIVORE", "HERBIVORE", "SAPROVORE", "SAPROPHAGE"]:
			if Traits.has(sv, mid):
				diet[mid] = 0.0
	var temp: float = world_.env.temperature if world_.env != null else 16.0
	var add := func(it: Dictionary, rate: float):
		var id := str(it.id)
		var n := int(it.n)
		if n <= 0:
			return
		var rot: bool = Supplies.is_rotten(it)
		if not diet.is_empty() and not Needs.is_drug(id):
			var dk := kcal_of(id) * n
			var fk: Dictionary = Traits.food_kind(id)
			for mid in diet:
				var ok: bool = (rot if mid in ["SAPROVORE", "SAPROPHAGE"] else not rot) and \
					(mid != "CARNIVORE" or not fk.plant or fk.carnivore_ok) and (mid != "HERBIVORE" or not fk.meat)
				if ok:
					diet[mid] += dk
		if rot:
			return
		if id == Supplies.CLEAN or id == Supplies.DIRTY:
			ml["clean" if id == Supplies.CLEAN else "water"] += Content.item_volume_ml(id, n)
		elif Supplies.is_liquid(id) and quench_of(id) > 0.0:
			ml.other += Content.item_volume_ml(id, n)
		var kc := kcal_of(id) * n
		if kc <= 0.0:
			return
		a.kcal += kc
		var sp := Supplies.spoils_s(id)
		if sp <= 0.0:
			a.keeps += kc
			return
		var age := float(it.get("age", 0.0))
		a.spoil += clampf(age / sp, 0.0, 1.0) * n
		a.spoil_n += n
		if rate > 0.0:
			a.soonest = minf(a.soonest, maxf(0.0, sp - age) / rate)
	for i in world_.map.items:
		var c: Vector2i = world_.map.cell_of_idx(i)
		var rate := Supplies.rot_rate(temp + 4.0 if Needs.is_indoors(world_, c) else temp)
		var ff: Dictionary = world_.map.fi(c).flags
		if ff.has("FREEZER"):
			rate = 0.0
		elif ff.has("FRIDGE"):
			rate = minf(rate, Supplies.rot_rate(2.8))
		for it in Supplies.view(world_.map.items[i]):
			add.call(it, rate)
	for sv in world_.survivors:
		for it in Supplies.view(sv.inventory + sv.carrying):
			add.call(it, Supplies.rot_rate(temp))
	return {"kcal": a.kcal, "keeps": a.keeps, "spoil": a.spoil / a.spoil_n if a.spoil_n > 0 else -1.0, "diet": diet,
		"soonest": a.soonest, "clean_l": ml.clean / 1000.0, "water_l": ml.water / 1000.0, "other_l": ml.other / 1000.0}


static func _span(sec: float) -> String:
	if sec >= 86400.0 * 2.0:
		return Lang.t("%.1f d") % (sec / 86400.0)
	if sec >= 3600.0:
		return Lang.t("%d h") % int(round(sec / 3600.0))
	return Lang.t("%d min") % maxi(1, int(round(sec / 60.0)))


## The food and water tooltips: labels and numbers only.
static func supply_tips(world_) -> Dictionary:
	var d := supply_details(world_)
	var food := PackedStringArray()
	food.append("%s: %s kcal" % [Lang.t("calories total"), str(int(round(d.kcal)))])
	food.append("%s: %s kcal" % [Lang.t("non-perishables"), str(int(round(d.keeps)))])
	food.append("%s: %s" % [Lang.t("average spoilage"), "—" if d.spoil < 0.0 else "%d%%" % int(round(d.spoil * 100.0))])
	food.append("%s: %s" % [Lang.t("starts spoiling in"), "—" if d.soonest == INF else _span(d.soonest)])
	for mid in d.diet:
		food.append("%s: %s kcal" % [Traits.name_of(mid), str(int(round(d.diet[mid])))])
	var water := PackedStringArray()
	water.append("%s: %.1f L" % [Lang.t("clean water"), d.clean_l])
	water.append("%s: %.1f L" % [Lang.t("water"), d.water_l])
	water.append("%s: %.1f L" % [Lang.t("other beverages"), d.other_l])
	return {"food": "\n".join(food), "water": "\n".join(water)}


## Wraps text in a RichTextLabel tooltip (no brackets can go in a hint).
static func _hint(text: String, tip: String) -> String:
	return "[hint=\"%s\"]%s[/hint]" % [tip.replace("[", "(").replace("]", ")").replace("\"", "'"), text]


func _fill_forecast() -> void:
	var f := forecast_days()
	var tips := supply_tips(world)
	var fd: float = f.food_days
	var fcol := "#f99" if fd < 2.0 else ("#fd8" if fd < 5.0 else "#9f9")
	var ft := tr("[b]Food[/b]  [color=%s]%.1f days[/color]") % [fcol, fd]
	if f.get("rotten", 0) > 0:
		ft += tr("  [color=#f99](%d rotten)[/color]") % f.rotten
	var t := _hint(ft, tips.food)
	var wt := tr("[b]Water[/b]  ")
	var wcol := "#f99" if f.water_days < 2.0 else ("#fd8" if f.water_days < 5.0 else "#9f9")
	wt += tr("[color=%s]%.1f days[/color]") % [wcol, f.water_days]
	if f.pump:
		wt += tr("  · water source")
	t += "      " + _hint(wt, tips.water)
	var mcol := "#f99" if f.med_hp < f.max_hp * 0.25 else ("#fd8" if f.med_hp < f.max_hp else "#9f9")
	t += tr("      [b]Medicine[/b]  [color=%s]heals ~%d HP[/color]") % [mcol, int(f.med_hp)]
	var extra: PackedStringArray = []
	if f.med_clean > 0:
		extra.append(tr("%d disinfectants") % f.med_clean)
	if f.med_infect > 0:
		extra.append(tr("%d antibiotics") % f.med_infect)
	if not extra.is_empty():
		t += "  [color=#aaa](%s)[/color]" % ", ".join(extra)
	forecast.text = t


# ---------------------------------------------------------------- list

## What's in stock, as a number that changes when anything does.
static func _sig_of(items: Dictionary) -> int:
	var h := items.size()
	for id in items:
		h = (h * 31 + hash(id) * int(items[id].n)) % 2147483647
	return h


var _stock_sig := 0
var _scroll: ScrollContainer = null


func _fill() -> void:
	_fill_forecast()
	var keep_scroll: int = _scroll.scroll_vertical if _scroll != null else 0
	UI.clear(list)
	var items := gather(carried.button_pressed)
	_stock_sig = _sig_of(items)
	if _scroll != null:
		(func(): if is_instance_valid(_scroll): _scroll.scroll_vertical = keep_scroll).call_deferred()
	var q := search.text.strip_edges()
	var cat := "" if cat_opt.selected <= 0 else str(cats[cat_opt.selected - 1])
	_cols = ItemStats.columns_for(cat, all_stats.button_pressed)
	if sort_key not in ["name", "n", "w", "v"] and not sort_key in _cols:
		sort_key = "name"
		sort_desc = false
	var rows: Array = []
	for id in items:
		if cat != "" and Content.item_category(id) != cat:
			continue
		if q != "" and not Search.item_matches(id, q):
			continue
		var n: int = items[id].n
		var r := {"id": id, "n": n, "name": Supplies.view_name({"id": id, "n": n, "in": items[id]["in"]}), "w": float(items[id].g),
			"v": Content.item_value(id, n), "cells": items[id].cells, "carried": items[id].carried}
		r["sk"] = r[sort_key] if sort_key in ["name", "n", "w", "v"] else ItemStats.value(id, sort_key)
		rows.append(r)
	rows.sort_custom(func(a, b):
		if sort_key == "name":
			return a.name.naturalnocasecmp_to(b.name) > 0 if sort_desc else a.name.naturalnocasecmp_to(b.name) < 0
		var na: bool = float(a.sk) <= ItemStats.NA * 0.5
		var nb: bool = float(b.sk) <= ItemStats.NA * 0.5
		if na != nb:
			return nb
		if a.sk == b.sk:
			return a.name.naturalnocasecmp_to(b.name) < 0
		return a.sk > b.sk if sort_desc else a.sk < b.sk)
	var name_w := 300 if _cols.is_empty() else 230
	# as wide as the columns need, up to the screen (then it scrolls sideways)
	var want := 760.0
	if not _cols.is_empty():
		want = name_w + 60 + 70 + 70 + 120 + 110 + 60.0
		for k in _cols:
			want += ItemStats.COLUMNS[k][1] + 6
	var vw: float = get_viewport_rect().size.x - 40.0 if is_inside_tree() else 1200.0
	custom_minimum_size.x = clamp(want, 760.0, max(760.0, vw))
	# one grid, header first: every column lines up, buttons included
	var g := GridContainer.new()
	g.columns = 4 + _cols.size() + 2   # item, amount, weight, value, stats, where, action
	g.add_theme_constant_override("h_separation", 6)
	g.add_theme_constant_override("v_separation", 1)
	g.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_child(g)
	var heads: Array = [["name", tr("Item"), name_w, ""], ["n", tr("Amount"), 60, ""], ["w", tr("Weight"), 70, ""], ["v", tr("Value"), 70, ""]]
	for k in _cols:
		heads.append([k, ItemStats.COLUMNS[k][0], ItemStats.COLUMNS[k][1], ItemStats.COLUMNS[k][2]])
	for hd in heads:
		var k: String = hd[0]
		var cb := Button.new()
		cb.flat = true
		cb.text = hd[1] + ((" ▼" if sort_desc else " ▲") if sort_key == k else "")
		cb.tooltip_text = hd[3]
		cb.custom_minimum_size.x = hd[2]
		if k == "name":
			cb.size_flags_horizontal = Control.SIZE_EXPAND_FILL   # (the name column takes the spare width)
		cb.add_theme_font_size_override("font_size", UI.fs(12))
		cb.add_theme_color_override("font_color", UI.ACCENT)
		cb.alignment = HORIZONTAL_ALIGNMENT_LEFT
		cb.pressed.connect(func():
			if sort_key == k:
				sort_desc = not sort_desc
			else:
				sort_key = k
				# names A-Z; numbers biggest first (lower is better for moves and encumbrance)
				sort_desc = k != "name" and k != "speed" and k != "enc"
			_fill())
		g.add_child(cb)
	var wl := UI.label(tr("Where"), 12, UI.ACCENT)
	wl.custom_minimum_size.x = 110
	g.add_child(wl)
	g.add_child(Control.new())
	_rows_out(g, rows, name_w)


func _rows_out(g: GridContainer, rows: Array, name_w: int) -> void:
	var tw := 0.0
	var tv := 0.0
	for r in rows:
		tw += r.w
		tv += r.v
	for r in rows.slice(0, 400):
		var nb := Button.new()
		nb.text = r.name
		nb.flat = true
		nb.alignment = HORIZONTAL_ALIGNMENT_LEFT
		nb.clip_text = true
		nb.custom_minimum_size.x = name_w
		nb.tooltip_text = r.name + "\n" + tr("Right-click for more")
		nb.pressed.connect(func(): hud.open_inspect(r.id, {"n": r.n}))
		var cells: Array = r.cells
		var iid: String = r.id
		nb.gui_input.connect(func(ev):
			if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_RIGHT:
				nb.accept_event()
				if cells.is_empty():
					Game.note("other", tr("All carried."))
				else:
					hud.open_item_context(iid, cells))
		g.add_child(nb)
		var amt: String = ("%.1f L" % (Content.item_volume_ml(r.id, r.n) / 1000.0)) if Supplies.is_liquid(r.id) else str(r.n)
		for x in [amt, tr("%.1f kg") % (r.w / 1000.0), "$%.0f" % (r.v / 100.0)]:
			g.add_child(UI.label(x, 12))
		for k in _cols:
			var sl := UI.label(ItemStats.text(r.id, k), 12, UI.TEXT)
			sl.custom_minimum_size.x = ItemStats.COLUMNS[k][1]
			sl.clip_text = true
			sl.tooltip_text = ItemStats.COLUMNS[k][2]
			sl.mouse_filter = Control.MOUSE_FILTER_PASS
			g.add_child(sl)
		var where := Lang.n("%d tile", "%d tiles", r.cells.size()) % [r.cells.size()]
		if r.carried > 0:
			where += tr(", %d carried") % r.carried
		if r.cells.size() > 0:
			var wb := UI.button(where, func(): pass)
			wb.pressed.connect(func(): _cycle(r.id, r.cells, wb, where))
			wb.tooltip_text = tr("Show on map")
			wb.add_theme_font_size_override("font_size", UI.fs(11))
			g.add_child(wb)
		else:
			g.add_child(UI.label(where, 11, UI.DIM))
		var act := UI.hbox(4)
		if Supplies.is_liquid(r.id) and r.cells.size() > 0:
			act.add_child(_transfer_menu(r.id, r.cells))
			if r.id == Supplies.DIRTY:
				var pb := UI.button(tr("Purify"), func(): _purify(r.cells))
				pb.add_theme_font_size_override("font_size", UI.fs(11))
				pb.tooltip_text = tr("Requires purification tablets or a water purifier.")
				act.add_child(pb)
		elif r.cells.size() > 0 and Butchery.can(r.id):
			var allm: bool = r.cells.all(func(cc): return world.butcher_marked(cc, r.id) or world.map.count_at(cc, r.id) <= 0)
			var bb := UI.button(tr("Cancel butchering") if allm else tr("Butcher"), func(): pass)
			var rid: String = r.id
			var rc: Array = r.cells
			bb.pressed.connect(func():
				for cc in rc:
					if world.map.count_at(cc, rid) > 0:
						world.mark_butcher(cc, rid, not allm)
				Game.note("other", (tr("Marked for butchering.") if not allm else tr("Unmarked for butchering.")), Color(0.7, 0.9, 0.7))
				_fill())
			bb.add_theme_font_size_override("font_size", UI.fs(11))
			bb.tooltip_text = tr("Butcher all %s. Requires a knife.") % Content.item_name(r.id)
			bb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			act.add_child(bb)
		elif r.cells.size() > 0 and Disassembly.can(r.id):
			var db := UI.button(tr("Cut up") if Disassembly.is_salvage(r.id) else tr("Take apart"), func(): _disassemble_popup(r.id))
			db.add_theme_font_size_override("font_size", UI.fs(11))
			db.tooltip_text = tr("Into: ") + Disassembly.results_text(r.id)
			db.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			act.add_child(db)
		g.add_child(act)
	if rows.is_empty():
		list.add_child(UI.label(tr("Nothing matches."), 12, UI.DIM))
	total_label.text = tr("%d kinds of item%s · %.0f kg · $%.0f") % [rows.size(), tr(" (first 400 shown)") if rows.size() > 400 else "", tw / 1000.0, tv / 100.0]


## "Transfer…" for a stored liquid: into someone's carried containers, or
## carried over to a tank or other containers with room.
func _transfer_menu(id: String, cells: Array) -> MenuButton:
	var mb := MenuButton.new()
	mb.text = tr("Pour")
	mb.flat = false
	mb.add_theme_font_size_override("font_size", UI.fs(11))
	var pm := mb.get_popup()
	var acts: Array = []
	var per: float = max(1.0, Content.item_volume_ml(id, 1))
	var carrier = null
	for s in world.survivors:
		if not s.alive or s.controlled or s.world != world:
			continue
		var room: float = Supplies.pack_room_ml(s, id)
		if room >= per:
			pm.add_item(tr("Fill %s's containers (%.1f L free)") % [s.sname.get_slice(" ", 0), room / 1000.0])
			acts.append([s, null])
			if carrier == null or room > Supplies.pack_room_ml(carrier, id):
				carrier = s
	pm.add_separator()
	for t in Supplies.room_tiles(world.map, cells[0], 6, cells, id):
		pm.add_item(tr("Into the %s (%.1f L free)") % [Supplies.tile_label(world.map, t[0]), t[1] / 1000.0])
		if carrier == null:
			pm.set_item_disabled(pm.item_count - 1, true)
			pm.set_item_tooltip(pm.item_count - 1, tr("Requires an empty container."))
		acts.append([carrier, t[0]])
	if acts.is_empty():
		pm.add_item(tr("No empty containers"))
		pm.set_item_disabled(pm.item_count - 1, true)
	pm.id_pressed.connect(func(_i): pass)
	pm.index_pressed.connect(func(i: int):
		var k := i
		for j in i + 1:
			if pm.is_item_separator(j):
				k -= 1
		if k < 0 or k >= acts.size() or acts[k][0] == null:
			return
		acts[k][0].give_order(Jobs.PourJob.new(null, acts[k][1], id, -1, true))
		_fill())
	return mb


func _purify(cells: Array) -> void:
	var best = null
	var job = null
	for sv in world.survivors:
		if not sv.alive or sv.controlled or sv.world != world:
			continue
		var j = world.jobs._purify(sv, cells[0])
		if j != null and (best == null or Vector2(sv.cell() - cells[0]).length() < Vector2(best.cell() - cells[0]).length()):
			if job != null:
				job.finish(best, Jobs.FAILED)
			best = sv
			job = j
		elif j != null:
			j.finish(sv, Jobs.FAILED)
	if best == null:
		Game.note("other", tr("No purification tablets or water purifier available."), Color(1, 0.75, 0.5))
		return
	best.give_order(job)


## How many to take apart; queued in Crafting like any other job.
func _disassemble_popup(id: String) -> void:
	var have: int = world.map.total_free(id)
	if have <= 0:
		Game.note("other", tr("None available to take apart."), Color(1, 0.75, 0.5))
		return
	var pp := PopupPanel.new()
	add_child(pp)
	var v := UI.vbox(6)
	pp.add_child(v)
	v.add_child(UI.label("%s %s" % [tr("Cut up") if Disassembly.is_salvage(id) else tr("Take apart"), Content.item_name(id, 2)], 14, UI.ACCENT))
	var into := UI.label(tr("Into: ") + Disassembly.results_text(id), 12, UI.DIM)
	into.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	into.custom_minimum_size.x = 320
	v.add_child(into)
	var needs := UI.label(tr("Needs: ") + Disassembly.needs_text(id), 12, UI.DIM)
	needs.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	needs.custom_minimum_size.x = 320
	v.add_child(needs)
	var h := UI.hbox(6)
	var sb := SpinBox.new()
	sb.min_value = 1
	sb.max_value = have
	sb.value = 1
	h.add_child(sb)
	h.add_child(UI.label(tr("of %d") % have, 12, UI.DIM))
	h.add_child(UI.button(tr("All"), func(): sb.value = have))
	v.add_child(h)
	v.add_child(UI.button(tr("Queue"), func():
		queue_disassembly(world, id, int(sb.value))
		pp.queue_free()))
	pp.popup_hide.connect(func(): pp.queue_free())
	pp.popup_centered()


static func queue_disassembly(w, id: String, n: int) -> void:
	var b := Jobs.Batch.new()
	b.dis_id = id
	b.mode = "count"
	b.target = n
	w.batches.append(b)
	Game.note("other", Lang.t("Queued: %s") % b.describe(), Color(0.75, 0.9, 0.7))


var _cycle_i := {}


## Jumps the camera to the item's next tile each click.
func _cycle(id: String, cells: Array, b: Button, where: String) -> void:
	var i: int = (int(_cycle_i.get(id, -1)) + 1) % cells.size()
	_cycle_i[id] = i
	world.camera.position = world.map.center(cells[i])
	world.effects.float_text(world.map.center(cells[i]) + Vector2(0, -world.map.T * 0.5), tr("▼ here"), Color(1, 0.9, 0.4))
	if cells.size() > 1:
		b.text = "%d / %d ▸" % [i + 1, cells.size()]
		b.tooltip_text = where


func _process(dt: float) -> void:
	_t -= dt
	if _t > 0.0:
		return
	_t = 2.0
	_fill_forecast()
	# (the list follows what's hauled in, used up or carried off)
	if not get_viewport().gui_is_dragging() and _sig_of(gather(carried.button_pressed)) != _stock_sig:
		_fill()
