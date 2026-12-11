## The difficulty window: every option of difficulty.gd in tabs,
## Easy / Normal / Hard and the player's own profiles, saved and loaded.
##
## Modes: "new" (the new game screen: everything can be set), "default"
## (Settings from the main menu: what new games start with) and "game" (a
## running game: the rules that make the map and the save can't change, and
## nothing can if the game's difficulty is locked).
extends Control

const Mapgen = preload("res://scripts/world/mapgen.gd")
const UI = preload("res://scripts/ui/ui.gd")
const Difficulty = preload("res://scripts/core/difficulty.gd")

signal done(vals)   # the values, or null if cancelled

var mode := "new"
var vals: Dictionary = {}
var _rows := {}          # key -> {slider, value_label, check, reset}
var _profile_opt: OptionButton
var _name_edit: LineEdit
var _status: Label
var _title_note: Label
var _outpost_label: Label
var _outpost_list: ItemList
var _outpost_search: LineEdit
var _outpost_ids: Array = []
var _read_only := false
var _filling := false
var _tabs: TabContainer
var _search: LineEdit
var _row_nodes := {}     # key -> the row (search hides rows)


func _init(md: String, start: Dictionary) -> void:
	mode = md
	vals = Difficulty.clean(start)
	_read_only = md == "game" and bool(Difficulty.value(vals, "lock"))


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.55)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = UI.BG
	sb.border_color = UI.BORDER
	sb.set_border_width_all(1)
	sb.set_content_margin_all(14)
	panel.add_theme_stylebox_override("panel", sb)
	center.add_child(panel)
	var v := UI.vbox(8)
	v.custom_minimum_size = Vector2(760, 560)
	panel.add_child(v)
	var top := UI.hbox(10)
	top.add_child(UI.label(tr("Difficulty"), 22, UI.ACCENT))
	_title_note = UI.label("", 13, UI.DIM)
	_title_note.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(_title_note)
	# search every tab by name and description
	_search = LineEdit.new()
	_search.placeholder_text = tr("Search options")
	_search.tooltip_text = tr("Shows only the options whose name or description contains this text, in every tab.")
	_search.clear_button_enabled = true
	_search.custom_minimum_size.x = 220
	_search.text_changed.connect(func(_t): _filter())
	top.add_child(_search)
	v.add_child(top)
	# presets and profiles
	var pr := UI.hbox(8)
	pr.add_child(UI.label(tr("Profile:")))
	_profile_opt = OptionButton.new()
	_profile_opt.custom_minimum_size.x = 170
	_profile_opt.item_selected.connect(_on_profile)
	pr.add_child(_profile_opt)
	_name_edit = LineEdit.new()
	_name_edit.placeholder_text = tr("Profile name")
	_name_edit.custom_minimum_size.x = 170
	pr.add_child(_name_edit)
	var sv := UI.button(tr("Save profile"), _save_profile)
	pr.add_child(sv)
	var dl := UI.button(tr("Delete profile"), _delete_profile)
	pr.add_child(dl)
	v.add_child(pr)
	if _read_only:
		sv.disabled = false   # (saving what this game uses is still fine)
		_profile_opt.disabled = true
		dl.disabled = true
	var tabs := TabContainer.new()
	_tabs = tabs
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(tabs)
	for t in Difficulty.TABS:
		var sc := ScrollContainer.new()
		sc.name = t
		sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		tabs.add_child(sc)
		var box := UI.vbox(4)
		box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sc.add_child(box)
		for o in Difficulty.OPTIONS:
			if o.tab == t:
				var row := _row(o)
				_row_nodes[o.key] = row
				box.add_child(row)
		var none := UI.label(tr("No options match the search."), 13, UI.DIM)
		none.name = "NoMatch"
		none.visible = false
		box.add_child(none)
	var bottom := UI.hbox(8)
	_status = UI.label("", 12, UI.DIM)
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	bottom.add_child(_status)
	var normal := UI.button(tr("Reset all"), func():
		vals = {}
		_sync())
	normal.disabled = _read_only
	bottom.add_child(normal)
	bottom.add_child(UI.button(tr("Cancel"), func():
		done.emit(null)
		queue_free()))
	var ok := UI.button(tr("  OK  "), func():
		done.emit(Difficulty.clean(vals))
		queue_free())
	ok.disabled = _read_only
	bottom.add_child(ok)
	v.add_child(bottom)
	_fill_profiles()
	_fill_outposts()
	_sync()
	if _read_only:
		_status.text = tr("Difficulty is locked for this game.")
	elif mode == "game":
		_status.text = tr("Rules can only be changed when starting a new game.")
	elif mode == "default":
		_status.text = tr("Applies to new games.")


## Hides the options that don't match the search; tabs show how
## many match, and the first tab with a match comes up.
func _filter() -> void:
	var q := _search.text.strip_edges().to_lower()
	var counts := {}
	for o in Difficulty.OPTIONS:
		var hay := (tr(str(o.label)) + " " + tr(str(o.get("tip", ""))) + " " + str(o.label) + " " + str(o.key)).to_lower()
		var ok := q == "" or hay.contains(q)
		if _row_nodes.has(o.key):
			_row_nodes[o.key].visible = ok
		if ok:
			counts[o.tab] = int(counts.get(o.tab, 0)) + 1
	for i in Difficulty.TABS.size():
		var t: String = Difficulty.TABS[i]
		var n: int = int(counts.get(t, 0))
		_tabs.set_tab_title(i, tr(t) if q == "" else "%s (%d)" % [tr(t), n])
		var sc: Node = _tabs.get_tab_control(i)
		var nm = sc.get_child(0).get_node_or_null("NoMatch")
		if nm != null:
			nm.visible = q != "" and n == 0
	if q != "" and int(counts.get(Difficulty.TABS[_tabs.current_tab], 0)) == 0:
		for i in Difficulty.TABS.size():
			if int(counts.get(Difficulty.TABS[i], 0)) > 0:
				_tabs.current_tab = i
				break


func _locked(o: Dictionary) -> bool:
	return _read_only or (mode == "game" and o.key in Difficulty.START_ONLY)


func _row(o: Dictionary) -> Control:
	var r := {}
	var h := UI.hbox(8)
	h.tooltip_text = tr(str(o.get("tip", "")))
	h.mouse_filter = Control.MOUSE_FILTER_PASS
	var lb := UI.label(tr(str(o.label)), 13)
	lb.custom_minimum_size.x = 290
	lb.tooltip_text = tr(str(o.get("tip", "")))
	lb.mouse_filter = Control.MOUSE_FILTER_STOP
	h.add_child(lb)
	match str(o.kind):
		"bool":
			var cb := CheckBox.new()
			cb.tooltip_text = tr(str(o.get("tip", "")))
			cb.disabled = _locked(o)
			cb.toggled.connect(func(b):
				if _filling:
					return
				vals[o.key] = b
				_changed())
			h.add_child(cb)
			r["check"] = cb
		"outpost":
			var vb := UI.vbox(4)
			vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			var cur := UI.hbox(6)
			_outpost_label = UI.label("", 13, UI.ACCENT)
			_outpost_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			_outpost_label.clip_text = true
			cur.add_child(_outpost_label)
			var def := UI.button(tr("Outpost 6"), func():
				vals.erase("outpost")
				_changed())
			def.disabled = _locked(o)
			cur.add_child(def)
			if Content.mapgen.has(Mapgen.ALT_OUTPOST):
				var alt := UI.button(tr("Outpost ALT"), func():
					vals["outpost"] = Mapgen.ALT_OUTPOST
					_changed())
				alt.tooltip_text = tr("Outpost 6 in ruins: every building and fence has come down.")
				alt.disabled = _locked(o)
				cur.add_child(alt)
			vb.add_child(cur)
			if not _locked(o):
				_outpost_search = LineEdit.new()
				_outpost_search.placeholder_text = tr("Search buildings")
				_outpost_search.text_changed.connect(func(_t): _fill_outposts())
				vb.add_child(_outpost_search)
				_outpost_list = ItemList.new()
				_outpost_list.custom_minimum_size = Vector2(400, 150)
				_outpost_list.item_selected.connect(func(i):
					if i >= 0 and i < _outpost_ids.size():
						vals["outpost"] = _outpost_ids[i]
						_changed())
				vb.add_child(_outpost_list)
			h.add_child(vb)
		_:
			var sl := HSlider.new()
			sl.min_value = float(o.get("min", 0.0))
			sl.max_value = float(o.get("max", 1.0))
			sl.step = float(o.get("step", 0.05))
			sl.custom_minimum_size.x = 260
			sl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			sl.tooltip_text = tr(str(o.get("tip", "")))
			sl.editable = not _locked(o)
			var vl := UI.label("", 13, UI.TEXT)
			vl.custom_minimum_size.x = 70
			sl.value_changed.connect(func(x):
				if _filling:
					return
				vals[o.key] = x
				vl.text = _fmt(o, x)
				_changed(false))
			h.add_child(sl)
			h.add_child(vl)
			r["slider"] = sl
			r["value"] = vl
	var rs := UI.button("↺", func():
		vals.erase(o.key)
		_changed())
	rs.tooltip_text = tr("Reset to Normal")
	rs.disabled = _locked(o)
	if o.kind != "outpost":
		h.add_child(rs)
	r["reset"] = rs
	r["label"] = lb
	_rows[o.key] = r
	return h


func _fmt(o: Dictionary, x: float) -> String:
	if o.kind == "mult":
		return "×%s" % str(snappedf(x, 0.01))
	var st: float = float(o.get("step", 1.0))
	if st >= 1.0:
		return str(int(round(x)))
	return str(snappedf(x, st))


## Shows the values.
func _sync() -> void:
	_filling = true
	for o in Difficulty.OPTIONS:
		var r: Dictionary = _rows.get(o.key, {})
		var x = Difficulty.value(vals, o.key)
		var changed: bool = vals.has(o.key)
		if r.has("slider"):
			r.slider.value = float(x)
			r.value.text = _fmt(o, float(x))
			r.value.add_theme_color_override("font_color", UI.ACCENT if changed else UI.TEXT)
		if r.has("check"):
			r.check.button_pressed = bool(x)
		if r.has("label"):
			r.label.add_theme_color_override("font_color", UI.ACCENT if changed else UI.TEXT)
	if _outpost_label != null:
		var op: String = str(Difficulty.value(vals, "outpost"))
		_outpost_label.text = tr("Outpost 6") if op == "" else (tr("Outpost ALT") if op == Mapgen.ALT_OUTPOST else "%s  (%s)" % [_oter_name(op), op])
	_filling = false
	var n := Difficulty.name_of(vals)
	_title_note.text = n + (tr("  ·  Locked") if _read_only else "")
	_select_profile(n)


func _oter_name(id: String) -> String:
	if id == Mapgen.ALT_OUTPOST:
		return tr("Outpost ALT")
	for c in Difficulty.outpost_choices():
		if c.id == id:
			return c.name
	return id


func _changed(resync := true) -> void:
	vals = Difficulty.clean(vals)
	if resync:
		_sync()
	else:
		var n := Difficulty.name_of(vals)
		_title_note.text = n
		_select_profile(n)
		for o in Difficulty.OPTIONS:
			var r: Dictionary = _rows.get(o.key, {})
			if r.has("label"):
				r.label.add_theme_color_override("font_color", UI.ACCENT if vals.has(o.key) else UI.TEXT)


func _fill_outposts() -> void:
	if _outpost_list == null:
		return
	_outpost_list.clear()
	_outpost_ids.clear()
	var q := _outpost_search.text.strip_edges().to_lower()
	var n := 0
	var all: Array = Difficulty.outpost_choices()
	for c in all:
		if q != "" and not (c.name.to_lower().contains(q) or c.id.to_lower().contains(q)):
			continue
		_outpost_list.add_item("%s  (%s)" % [c.name, c.id])
		_outpost_ids.append(c.id)
		n += 1
		if n >= 500:
			_outpost_list.add_item(tr("Type to search (%d buildings)") % all.size())
			_outpost_list.set_item_disabled(_outpost_list.item_count - 1, true)
			break


# ------------------------------------------------------------- profiles

func _fill_profiles() -> void:
	_profile_opt.clear()
	for p in Difficulty.PRESETS:
		_profile_opt.add_item(p)
	_profile_opt.add_item("Custom")   # (auto-translated: compared by text)
	var own: Array = Difficulty.profiles()
	if not own.is_empty():
		_profile_opt.add_separator()
		for p in own:
			_profile_opt.add_item(p)


func _select_profile(n: String) -> void:
	for i in _profile_opt.item_count:
		if _profile_opt.get_item_text(i) == n and not _profile_opt.is_item_separator(i):
			_profile_opt.select(i)
			return
	# one of the player's own, if it matches
	for p in Difficulty.profiles():
		var pv := Difficulty.load_profile(p)
		if pv.size() == vals.size() and pv.keys().all(func(k): return vals.has(k) and str(vals[k]) == str(pv[k])):
			for i in _profile_opt.item_count:
				if _profile_opt.get_item_text(i) == p:
					_profile_opt.select(i)
					return


func _on_profile(i: int) -> void:
	var p := _profile_opt.get_item_text(i)
	if p == "Custom":
		return
	var keep := {}
	if mode == "game":
		for k in Difficulty.START_ONLY:   # (the game's own rules stay)
			if vals.has(k):
				keep[k] = vals[k]
	vals = Difficulty.load_profile(p)
	if mode == "game":
		for k in Difficulty.START_ONLY:
			vals.erase(k)
		vals.merge(keep, true)
	if not p in Difficulty.PRESETS:
		_name_edit.text = p
	_status.text = tr("Loaded %s.") % p
	_sync()


func _save_profile() -> void:
	var nm := _name_edit.text.strip_edges()
	var err := Difficulty.save_profile(nm, vals)
	if err != "":
		_status.text = err
		return
	_fill_profiles()
	_sync()
	_status.text = tr("Saved \"%s\".") % nm


func _delete_profile() -> void:
	var p := _profile_opt.get_item_text(_profile_opt.selected) if _profile_opt.selected >= 0 else ""
	if p == "" or p in Difficulty.PRESETS or p == "Custom":
		_status.text = tr("Select a custom profile.")
		return
	Difficulty.delete_profile(p)
	_fill_profiles()
	_sync()
	_status.text = tr("Deleted \"%s\".") % p
