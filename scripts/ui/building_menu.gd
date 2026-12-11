## Building menu: CBN construction groups by category; pick one, then
## click or drag on the map to place blueprints.
extends PanelContainer

const UI = preload("res://scripts/ui/ui.gd")
const Construction = preload("res://scripts/game/construction.gd")
const Req = preload("res://scripts/core/requirements.gd")
const Search = preload("res://scripts/game/search.gd")
const ToolColors = preload("res://scripts/ui/tool_colors.gd")

# tr-begin
const CAT_NAMES := {"CONSTRUCT": "Construct", "FURN": "Furniture", "WINDOWS": "Windows", "REINFORCE": "Reinforce",
	"WORKSHOP": "Workshop", "DECORATE": "Decorate", "REPAIR": "Repair", "FARM_WOOD": "Wood", "DIG": "Dig", "OTHER": "Other", "RECREATION": "Recreation"}
# tr-end
const FEATURED := ["build_wood_wall", "build_door_frame", "build_door", "build_sandbag_wall", "build_road_barricade",
	"build_log_wall", "build_door_frame", "build_wooden_rack", "build_workbench", "place_workbench", "build_bed"]

var world
var hud
var cat := "CONSTRUCT"
var list: ItemList
var search: LineEdit
var detail: RichTextLabel
var entries: Array = []
var shown: Array = []
var cat_btns := {}
var only_have: CheckBox
var _tidx := {}


func _init(w, h) -> void:
	world = w
	hud = h


func _ready() -> void:
	custom_minimum_size = Vector2(760, 420)
	var v := UI.vbox(6)
	add_child(v)
	v.add_child(UI.label(tr("Building"), 16, UI.ACCENT))
	var cats := UI.hbox(3)
	v.add_child(cats)
	entries = Construction.menu_entries()
	var present := {}
	for e in entries:
		present[e.category] = true
	for c in Construction.MENU_CATEGORIES:
		if present.has(c):
			var b := UI.button(CAT_NAMES.get(c, c), func(): _set_cat(c), true)
			cat_btns[c] = b
			cats.add_child(b)
	search = LineEdit.new()
	search.placeholder_text = tr("Search")
	search.tooltip_text = Search.BUILD_HELP
	search.text_changed.connect(func(_text): _fill())
	var sr := UI.hbox(8)
	search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sr.add_child(search)
	only_have = CheckBox.new()
	only_have.text = tr("Only buildable")
	only_have.toggled.connect(func(_b): _fill())
	sr.add_child(only_have)
	v.add_child(sr)
	var h := UI.hbox(8)
	h.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(h)
	list = ItemList.new()
	list.custom_minimum_size = Vector2(300, 300)
	list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.size_flags_stretch_ratio = 0.7
	list.item_selected.connect(func(i):
		_history.clear()
		_on_pick(i))
	h.add_child(list)
	detail = RichTextLabel.new()
	detail.bbcode_enabled = true
	detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail.size_flags_vertical = Control.SIZE_EXPAND_FILL
	detail.meta_clicked.connect(func(meta):
		var m := str(meta)
		if m.begins_with("pre:"):
			_go_to(m.substr(4), true)
		elif m.begins_with("item:"):
			hud.open_crafting_search(Content.item_name(m.substr(5)))
		elif m.begins_with("quality:"):
			hud.open_crafting_search("Q:" + Req.quality_name(m.substr(8))))
	detail.text = ""
	# back to the blueprint a prerequisite link was followed from
	var dv := UI.vbox(4)
	dv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dv.size_flags_vertical = Control.SIZE_EXPAND_FILL
	back_btn = UI.button("←", func():
		if not _history.is_empty():
			_go_to(_history.pop_back(), false))
	back_btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	back_btn.visible = false
	dv.add_child(back_btn)
	dv.add_child(detail)
	h.add_child(dv)
	_set_cat("CONSTRUCT")


func _set_cat(c: String) -> void:
	cat = c
	for k in cat_btns:
		cat_btns[k].set_pressed_no_signal(k == c)
	_fill()


func _fill() -> void:
	list.clear()
	shown.clear()
	_picked = -1
	var q := search.text.strip_edges()
	var featured: Array = []
	var rest: Array = []
	var bg := Construction.by_group()
	_tidx = ToolColors.index(world) if only_have.button_pressed else {}
	for e in entries:
		if q != "":
			if not Search.construction_matches(e.group, bg.get(e.group, []), q, e.name):
				continue
		elif e.category != cat:
			continue
		if only_have.button_pressed and not _can_afford([], e.group):
			continue
		if e.group in FEATURED:
			featured.append(e)
		else:
			rest.append(e)
	for e in featured + rest:
		shown.append(e)
		var idx := list.add_item(("★ " if e.group in FEATURED else "") + e.name)
		list.set_item_tooltip_enabled(idx, false)


var _picked := -1
var _t := 0.0
var _history: Array = []   # groups the "on …" links were followed from
var back_btn: Button


## The blueprint that builds a terrain or furniture id ("" if none is in the menu).
func _group_making(id: String) -> String:
	for e in entries:
		if e.result == id:
			return e.group
	var groups := {}
	for e in entries:
		groups[e.group] = true
	for cid in Content.constructions:
		var c: Dictionary = Content.constructions[cid]
		if (str(c.get("post_terrain", "")) == id or str(c.get("post_furniture", "")) == id) and groups.has(str(c.get("group", cid))):
			return str(c.get("group", cid))
	return ""


## Shows a blueprint (its category, picked in the list).
func _go_to(group: String, remember: bool) -> void:
	var e: Dictionary = {}
	for x in entries:
		if x.group == group:
			e = x
	if e.is_empty():
		return
	if remember and _picked >= 0 and _picked < shown.size():
		_history.append(shown[_picked].group)
	search.text = ""
	_set_cat(e.category)
	var i := shown.find(e)
	if i < 0:
		return
	list.select(i)
	list.ensure_current_is_visible()
	_on_pick(i)


## (the materials in stock change while it's open)
func _process(dt: float) -> void:
	_t -= dt
	if _t > 0.0:
		return
	_t = 2.0
	if _picked >= 0 and _picked < shown.size():
		_show(shown[_picked])


func _on_pick(i: int) -> void:
	var e: Dictionary = shown[i]
	_picked = i
	world.set_tool({"mode": "build", "group": e.group})
	_show(e)


func _show(e: Dictionary) -> void:
	var txt := "[b]%s[/b]\n" % e.name
	var chain: Array = Construction.typical_chain(e.group)
	var m: Dictionary = Construction.merge(chain)
	var first: Dictionary = Content.constructions.get(chain[0], {}) if chain.size() > 0 else {}
	var pre := tr("anywhere empty") if str(first.get("pre_special", "")) == "check_empty" else tr("anywhere suitable")
	back_btn.visible = not _history.is_empty()
	for k in ["pre_terrain", "pre_furniture"]:
		if first.has(k):
			var pid := str(first[k])
			var nm: String = Content.ter_info[max(0, Content.tidx(pid))].name if k == "pre_terrain" else Content.furn_info[max(0, Content.fidx(pid))].name
			var g := _group_making(pid)
			pre = tr("on ") + ("[url=pre:%s][color=#9cf]%s[/color][/url]" % [g, nm] if g != "" else nm)
	txt += "[color=#999]%s · %s[/color]\n" % [pre, _fmt_time(m.time)]
	var skills: PackedStringArray = []
	for rs in m.skills:
		skills.append("%s %d" % [Content.tr_name(Content.skills.get(str(rs[0]), {}).get("name", rs[0])), int(rs[1])])
	if skills.size() > 0:
		txt += tr("Skill: %s\n") % ", ".join(skills)
	txt += tr("\n[color=#d9bf66]Materials[/color]\n")
	for g in m.components:
		var alts: PackedStringArray = []
		for a2 in g:
			var have: int = world.stock_count(a2[0])
			alts.append("[url=item:%s][color=%s]%d %s[/color][/url] (%d)" % [a2[0], "#9f9" if have >= a2[1] else "#f99", a2[1], Content.item_name(a2[0], a2[1]), have])
		txt += "• " + tr(" or ").join(alts) + "\n"
	if m.tools.size() + m.qualities.size() > 0:
		txt += tr("\n[color=#d9bf66]Tools[/color]\n")
		txt += ToolColors.tools_bbcode(world, m.tools, m.qualities)
	detail.text = txt


func set_search(text: String) -> void:
	search.text = text
	_fill()
	if shown.size() > 0:
		list.select(0)
		_on_pick(0)


## The whole (merged) construction's components are all in the base.
func _can_afford(_ids: Array, group: String = "") -> bool:
	for once in 1:
		var req: Dictionary = Construction.merge(Construction.typical_chain(group))
		var ok := true
		for g in req.components:
			var g_ok := false
			for a in g:
				if world.stock_count(a[0]) >= a[1]:
					g_ok = true
					break
			if not g_ok:
				ok = false
				break
		if ok and not _tidx.is_empty() and not ToolColors.tools_ok(_tidx, req.tools, req.qualities):
			ok = false
		if ok:
			return true
	return false


static func _fmt_time(s: float) -> String:
	if s >= 3600.0:
		return "%.1f h" % (s / 3600.0)
	if s >= 60.0:
		return Lang.t("%d min") % int(s / 60.0)
	return "%d s" % int(s)
