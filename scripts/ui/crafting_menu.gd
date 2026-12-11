## Crafting menu: queue CBN recipes, singly or in batches (craft X, as many
## as possible, until X are in the base), optionally limited to survivors.
extends PanelContainer

const UI = preload("res://scripts/ui/ui.gd")
const Req = preload("res://scripts/core/requirements.gd")
const Jobs = preload("res://scripts/game/jobs.gd")
const Units = preload("res://scripts/core/units.gd")
const Search = preload("res://scripts/game/search.gd")
const ToolColors = preload("res://scripts/ui/tool_colors.gd")
const Books = preload("res://scripts/game/books.gd")

const FEATURED := ["wood_beam_from logs", "2x4_from wooden beams", "wood_panel_from wooden beams", "wood_panel_from nailed planks"]
## BN's crafting tabs, in BN's order.
# tr-begin
const TABS := [["CC_WEAPON", "Weapons"], ["CC_AMMO", "Ammo"], ["CC_FOOD", "Food"], ["CC_CHEM", "Chemicals"],
	["CC_ELECTRONIC", "Electronics"], ["CC_ARMOR", "Armor"], ["CC_OTHER", "Other"], ["CC_ANIMALS", "Animals"]]
# tr-end

var world


## A recipe subcategory's name ("CSC_ARMOR_HEAD" -> "Head"), as content.po has it.
static func sub_label(c: String, sc: String) -> String:
	if sc == "CSC_ALL":
		return "All"
	return sc.trim_prefix("CSC_").trim_prefix(c.trim_prefix("CC_") + "_").replace("_", " ").capitalize()
var hud
var search: LineEdit
var only_have: CheckBox
var show_unknown: CheckBox
var _books := {}
var list: ItemList
var detail: RichTextLabel
var mode_opt: OptionButton
var amount: SpinBox
var who_opt: OptionButton
var queue_box: VBoxContainer
var shown: Array = []
var picked := ""
## Where the material/tool links came from, for the back button.
var _history: Array = []
var back_btn: Button
var _ids: Array = []
var _req_cache := {}
var _refresh_t := 0.0
var cat := "CC_OTHER"
var subcat := "CSC_ALL"
var cat_btns := {}
var sub_row: HBoxContainer
var sub_btns := {}


func _init(w, h) -> void:
	world = w
	hud = h


func _ready() -> void:
	custom_minimum_size = Vector2(960, 470)
	var outer := UI.vbox(5)
	add_child(outer)
	var tabs := UI.hbox(3)
	outer.add_child(tabs)
	tabs.add_child(UI.label(tr("Crafting"), 16, UI.ACCENT))
	for t in TABS:
		var b := UI.button(t[1], func(): _set_cat(t[0]), true)
		cat_btns[t[0]] = b
		tabs.add_child(b)
	sub_row = UI.hbox(3)
	outer.add_child(sub_row)
	var root := UI.hbox(10)
	root.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outer.add_child(root)
	# (all three columns share any extra width when it's resized)
	var left := UI.vbox(5)
	left.custom_minimum_size.x = 300
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 1.0
	root.add_child(left)
	search = LineEdit.new()
	search.placeholder_text = tr("Search")
	search.tooltip_text = Search.RECIPE_HELP
	search.text_changed.connect(func(_t): _fill())
	left.add_child(search)
	only_have = CheckBox.new()
	only_have.text = tr("Only craftable")
	only_have.toggled.connect(func(_b): _fill())
	left.add_child(only_have)
	show_unknown = CheckBox.new()
	show_unknown.text = tr("Show unknown recipes")
	show_unknown.toggled.connect(func(_b): _fill())
	left.add_child(show_unknown)
	list = ItemList.new()
	list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list.item_selected.connect(func(i):
		_history.clear()
		_on_pick(i))
	left.add_child(list)
	var mid := UI.vbox(6)
	mid.custom_minimum_size.x = 290
	mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mid.size_flags_stretch_ratio = 1.2
	root.add_child(mid)
	back_btn = UI.button("←", _back)
	back_btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	back_btn.visible = false
	mid.add_child(back_btn)
	detail = RichTextLabel.new()
	detail.bbcode_enabled = true
	detail.size_flags_vertical = Control.SIZE_EXPAND_FILL
	detail.text = tr("Select a recipe.")
	detail.meta_clicked.connect(_on_meta)
	mid.add_child(detail)
	var row := UI.hbox(4)
	mode_opt = OptionButton.new()
	mode_opt.add_item(tr("Craft X"))
	mode_opt.add_item(tr("As many as possible"))
	mode_opt.add_item(tr("Until X in stock"))
	row.add_child(mode_opt)
	amount = SpinBox.new()
	amount.min_value = 1
	amount.max_value = 999
	amount.value = 1
	row.add_child(amount)
	mid.add_child(row)
	var row2 := UI.hbox(4)
	who_opt = OptionButton.new()
	row2.add_child(UI.label(tr("Who:")))
	row2.add_child(who_opt)
	row2.add_child(UI.button(tr("Add to queue"), _add))
	mid.add_child(row2)
	var right := UI.vbox(4)
	right.custom_minimum_size.x = 270
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.size_flags_stretch_ratio = 0.8
	root.add_child(right)
	right.add_child(UI.label(tr("Queue"), 14, UI.ACCENT))
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_child(sc)
	queue_box = UI.vbox(4)
	queue_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(queue_box)
	_ids = _sorted_ids()
	_refresh_who()
	_set_cat("CC_OTHER")
	_refresh_queue()


func _set_cat(c: String) -> void:
	cat = c
	subcat = "CSC_ALL"
	for k in cat_btns:
		cat_btns[k].set_pressed_no_signal(k == c)
	UI.clear(sub_row)
	sub_btns.clear()
	var rc: Dictionary = Content.recipe_categories.get(c, {})
	for sc in rc.get("recipe_subcategories", ["CSC_ALL"]):
		sc = str(sc)
		if sc.ends_with("_NESTED"):
			continue
		var b := UI.button(Lang.c(sub_label(c, sc)), func(): _set_sub(sc), true)
		b.add_theme_font_size_override("font_size", UI.fs(12))
		b.set_pressed_no_signal(sc == subcat)
		sub_btns[sc] = b
		sub_row.add_child(b)
	_fill()


func _set_sub(sc: String) -> void:
	subcat = sc
	for k in sub_btns:
		sub_btns[k].set_pressed_no_signal(k == sc)
	_fill()


# Built once per session (recipes don't change while the game runs): sorted
# ids with featured ones first, names, and ids per category.
static var _s_ids: Array = []
static var _s_names := {}
static var _s_by_cat := {}
static var _s_count := -1


static func _sorted_ids() -> Array:
	if _s_count == Content.recipes.size() and not _s_ids.is_empty():
		return _s_ids
	_s_names.clear()
	_s_by_cat.clear()
	var ids: Array = []
	for k in Content.recipes:
		if not Content.recipes[k].get("never_learn", false):
			ids.append(k)
			_s_names[k] = _name(k)
	ids.sort_custom(func(a, b): return str(_s_names[a]).naturalnocasecmp_to(str(_s_names[b])) < 0)
	var out: Array = FEATURED.filter(func(k): return Content.recipes.has(k))
	var seen := {}
	for k in out:
		seen[k] = true
	for k in ids:
		if not seen.has(k):
			out.append(k)
	for k in out:
		var c := str(Content.recipes[k].get("category", "CC_OTHER"))
		if not _s_by_cat.has(c):
			_s_by_cat[c] = []
		_s_by_cat[c].append(k)
	_s_ids = out
	_s_count = Content.recipes.size()
	return _s_ids


static func _name(rid: String) -> String:
	if _s_names.has(rid):
		return _s_names[rid]
	var r: Dictionary = Content.recipes[rid]
	var n := Content.item_name(str(r.get("result", rid)))
	if r.has("id_suffix"):
		n += " (%s)" % str(r.id_suffix).replace("_", " ")   # (an id: "from_cans")
	return n


func _req(rid: String) -> Dictionary:
	if not _req_cache.has(rid):
		_req_cache[rid] = Req.resolve(Content.recipes[rid])
	return _req_cache[rid]


func _refresh_who() -> void:
	who_opt.clear()
	who_opt.add_item(tr("Anyone"))
	for s in world.survivors:
		who_opt.add_item(s.sname)


func _fill() -> void:
	list.clear()
	shown.clear()
	var q := search.text.strip_edges()
	var have := {}
	if only_have.button_pressed:
		for i in world.map.items:
			if world.map.restricted.has(i):
				continue
			for it in world.map.items[i]:
				have[it.id] = have.get(it.id, 0) + it.n
		if world.mode == "expedition":
			for sv in world.survivors:
				for it in sv.inventory:
					have[it.id] = have.get(it.id, 0) + (1 if it.has("loaded") else int(it.get("n", 1)))
	_books = Books.books_available(world)
	var tidx: Dictionary = ToolColors.index(world) if only_have.button_pressed else {}
	var ids: Array = _ids if q != "" else _s_by_cat.get(cat, [])
	var featured := {}
	for k in FEATURED:
		featured[k] = true
	for rid in ids:
		if shown.size() >= 600:
			break
		var r: Dictionary = Content.recipes[rid]
		if q != "":
			if not Search.recipe_matches(rid, q, _name(rid)):
				continue
		else:
			if str(r.get("category", "CC_OTHER")) != cat:
				continue
			if subcat != "CSC_ALL" and str(r.get("subcategory", "")) != subcat:
				continue
		if only_have.button_pressed:
			var ok := true
			for g in _req(rid).components:
				var g_ok := false
				for a in g:
					if have.get(a[0], 0) >= a[1]:
						g_ok = true
						break
				if not g_ok:
					ok = false
					break
			if not ok:
				continue
			if not ToolColors.tools_ok(tidx, _req(rid).tools, _req(rid).qualities):
				continue
		var known := Books.known(world, rid, _books)
		if not known and not show_unknown.button_pressed:
			continue
		shown.append(rid)
		list.add_item(("★ " if featured.has(rid) else "") + _name(rid) + ("" if known else tr("  (unknown)")))
		if not known:
			list.set_item_custom_fg_color(list.item_count - 1, Color(0.6, 0.6, 0.6))


## A skill requirement coloured: green if someone with crafting on has it,
## yellow if someone has it but isn't assigned to crafting, red if nobody.
func _skill_bb(id: String, level: int) -> String:
	var nm: String = Content.tr_name(Content.skills.get(id, {}).get("name", id if id != "" else "none"))
	if id == "" or level <= 0:
		return "%s %d" % [nm, level]
	var col := "#f99"
	var who := ""
	for sv in world.survivors:
		if not sv.alive or sv.hostile or sv.skill(id) < level:
			continue
		if int(sv.priorities.get("craft", 0)) > 0 and not sv.on_expedition:
			col = "#9f9"
			who = ""
			break
		col = "#fd8"
		who = sv.sname.get_slice(" ", 0)
	var note := tr(" [color=#aa9](%s, no Crafting task)[/color]") % who if col == "#fd8" else ""
	return "[color=%s]%s %d[/color]%s" % [col, nm, level, note]


func _on_pick(i: int) -> void:
	_show(shown[i])


func _show(rid: String) -> void:
	picked = rid
	back_btn.visible = not _history.is_empty()
	var r: Dictionary = Content.recipes[picked]
	var req := _req(picked)
	var _sk: Dictionary = Content.skills.get(str(r.get("skill_used", "")), {})
	var txt := "[b][url=inspect:%s]%s[/url][/b]  [color=#999]%s[/color]\n" % [str(r.result), _name(picked), tr("(%d owned)") % world.owned_count(str(r.result))]
	var why := Books.unknown_reason(world, picked, Books.books_available(world))
	if why != "":
		txt += "[color=#f99]%s[/color]\n" % why
	var desc := Content.tr_name(Content.item(str(r.result)).get("description", ""))
	if desc != "":
		txt += "[color=#999]%s[/color]\n" % desc
	var sks: PackedStringArray = [_skill_bb(str(r.get("skill_used", "")), int(r.get("difficulty", 0)))]
	var sr = r.get("skills_required", [])
	if typeof(sr) == TYPE_ARRAY and sr.size() > 0:
		if typeof(sr[0]) == TYPE_STRING:
			sr = [sr]
		for e in sr:
			if typeof(e) == TYPE_ARRAY and e.size() >= 2:
				sks.append(_skill_bb(str(e[0]), int(e[1])))
	txt += tr("\nSkill: %s   Time: %s\n") % [", ".join(sks), _fmt(Units.time_s(r.get("time", 0), 0.01))]
	for g in req.components:
		var alts: PackedStringArray = []
		for a in g:
			var n: int = world.stock_count(a[0])
			alts.append("[url=item:%s][color=%s]%d %s[/color][/url] (%d)" % [a[0], "#9f9" if n >= a[1] else "#f99", a[1], Content.item_name(a[0], a[1]), n])
		txt += "• " + tr(" or ").join(alts) + "\n"
	if req.qualities.size() + req.tools.size() > 0:
		txt += tr("[color=#d9bf66]Tools[/color]\n")
		txt += ToolColors.tools_bbcode(world, req.tools, req.qualities)
		var fu: Dictionary = Req.fuelled()
		for g in req.tools:
			for t in g:
				if fu.has(str(t[0])) and fu[str(t[0])] != "" and int(t[1]) > 0:
					txt += tr("[color=#aaa]  %s burns %d %s[/color]\n") % [Content.item_name(str(t[0])), int(t[1]), Content.item_name(fu[str(t[0])], int(t[1]))]
					break
	var bp: Array = r.get("byproducts", [])
	if bp.size() > 0:
		var parts: PackedStringArray = []
		for b in bp:
			if typeof(b) == TYPE_ARRAY:
				parts.append("%d %s" % [int(b[1]) if b.size() > 1 else 1, Content.item_name(str(b[0]), 2)])
		txt += tr("Also makes: ") + ", ".join(parts) + "\n"
	detail.text = txt


## Back to the recipe the last link was followed from.
func _back() -> void:
	if _history.is_empty():
		return
	var h: Dictionary = _history.pop_back()
	if h.cat != cat:
		_set_cat(h.cat)
	if h.subcat != subcat:
		_set_sub(h.subcat)
	search.text = h.search
	_fill()
	var i := shown.find(h.picked)
	if i >= 0:
		list.select(i)
		list.ensure_current_is_visible()
	else:
		list.deselect_all()
	_show(h.picked)


## Shows recipes for an item: its name goes into the search bar.
func set_search(text: String) -> void:
	search.text = text
	_fill()
	if shown.size() > 0:
		list.select(0)
		_on_pick(0)


func _on_meta(meta) -> void:
	var m := str(meta)
	var was := picked
	var hist := (m.begins_with("item:") or m.begins_with("quality:")) and picked != ""
	if hist:
		_history.append({"picked": picked, "search": search.text, "cat": cat, "subcat": subcat})
	if m.begins_with("item:"):
		set_search(Content.item_name(m.substr(5)))
	elif m.begins_with("inspect:"):
		hud.open_inspect(m.substr(8))
	elif m.begins_with("quality:"):
		set_search("Q:" + Req.quality_name(m.substr(8)))
	if hist and picked == was:
		_history.pop_back()   # (nothing makes it: nothing to go back from)
		back_btn.visible = not _history.is_empty()


static func _fmt(s: float) -> String:
	if s >= 3600.0:
		return "%.1f h" % (s / 3600.0)
	if s >= 60.0:
		return Lang.t("%d min") % int(s / 60.0)
	return "%d s" % int(s)


func _add() -> void:
	if picked == "":
		return
	var b := Jobs.Batch.new()
	b.recipe_id = picked
	b.mode = ["count", "max", "until"][mode_opt.selected]
	b.target = int(amount.value)
	if who_opt.selected > 0:
		b.allowed = [who_opt.get_item_text(who_opt.selected)]
	world.batches.append(b)
	Game.note("other", tr("Queued: %s") % b.describe(), Color(0.75, 0.9, 0.7))
	_refresh_queue()


func _refresh_queue() -> void:
	UI.clear(queue_box)
	world.batches = world.batches.filter(func(b): return not (b.finished or (b.mode == "count" and b.satisfied(world))) or b.worker != null)
	for i in world.batches.size():
		var b = world.batches[i]
		var p := UI.panel()
		var v := UI.vbox(2)
		p.add_child(v)
		v.add_child(UI.label(b.describe(), 13))
		var who := "" if b.allowed.is_empty() else tr("  (%s only)") % ", ".join(b.allowed)
		var stt: String = b.status
		var warn := stt.begins_with(tr("Waiting: "))
		if b.worker == null and (stt == "Waiting" or stt == tr("Waiting") or warn):
			var crafters: Array = world.survivors.filter(func(x): return x.alive and not x.hostile and not x.on_expedition and int(x.priorities.get("craft", 0)) > 0 and b.allows(x))
			if crafters.is_empty():
				stt = tr("Waiting: no survivor has the Crafting task") if b.allowed.is_empty() else tr("Waiting: %s does not have the Crafting task") % ", ".join(b.allowed)
				warn = true
			elif not warn and not b.recipe().is_empty():
				# (no one has looked at it yet - just loaded, or paused: why
				# it can't be made, if no one can)
				var why := ""
				for x in crafters:
					why = world.jobs.craft_missing(x, b.recipe())
					if why == "":
						break
				if why != "":
					stt = tr("Waiting: ") + why
					warn = true
		var sl := UI.label(tr(stt) + who, 11, UI.DIM if not warn else Color(1.0, 0.75, 0.5))
		sl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		sl.custom_minimum_size.x = 220
		v.add_child(sl)
		var h := UI.hbox(3)
		if b.mode != "max":
			var mb := UI.button("−", func(): _amount(b, -1))
			mb.tooltip_text = tr("Decrease (Shift: 10)")
			h.add_child(mb)
			var pb := UI.button("+", func(): _amount(b, 1))
			pb.tooltip_text = tr("Increase (Shift: 10)")
			h.add_child(pb)
		h.add_child(UI.button(tr("Remove"), func(): _remove(i)))
		v.add_child(h)
		# drag a batch up or down the queue
		p.tooltip_text = tr("Drag to reorder")
		p.mouse_default_cursor_shape = Control.CURSOR_MOVE
		p.set_drag_forwarding(func(_at): return _batch_drag(b, p), func(_at, d): return typeof(d) == TYPE_DICTIONARY and d.has("o6_batch"),
			func(_at, d): _batch_drop(d.o6_batch, b))
		queue_box.add_child(p)
	if world.batches.is_empty():
		queue_box.add_child(UI.label(tr("Nothing queued."), 12, UI.DIM))


## The amount to make (or keep in stock): one more or fewer, ten with Shift.
func _amount(b, d: int) -> void:
	var step: int = d * (10 if Input.is_key_pressed(KEY_SHIFT) else 1)
	b.target = max(1, int(b.target) + step)
	_refresh_queue()


func _batch_drag(b, _p: Control):
	var prev := UI.label(b.describe(), 13)
	prev.modulate.a = 0.8
	set_drag_preview(prev)
	return {"o6_batch": b}


## Dropped on another batch: it goes in that one's place.
func _batch_drop(b, onto) -> void:
	if b == onto or not b in world.batches or not onto in world.batches:
		return
	var to: int = world.batches.find(onto)
	world.batches.erase(b)
	world.batches.insert(to, b)
	_refresh_queue()


func _remove(i: int) -> void:
	var b = world.batches[i]
	if b.worker != null and b.worker.job != null and b.worker.job.kind == "craft":
		b.worker._cancel_job()
	world.batches.remove_at(i)
	_refresh_queue()


func _process(dt: float) -> void:
	_refresh_t -= dt
	if _refresh_t <= 0.0 and not get_viewport().gui_is_dragging():
		_refresh_t = 1.0
		_refresh_queue()
