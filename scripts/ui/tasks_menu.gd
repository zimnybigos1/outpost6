## Tasks menu: per-survivor task priorities (1 = highest, blank = off).
extends PanelContainer

const UI = preload("res://scripts/ui/ui.gd")
const Survivor = preload("res://scripts/actors/survivor.gd")

var world
var hud
var grid: GridContainer
var sched: GridContainer
var brush := "B"
var brush_btns := {}
var painting := false
const SLOT_COLORS := {"W": Color(0.25, 0.32, 0.22), "B": Color(0.55, 0.45, 0.15), "S": Color(0.18, 0.22, 0.42)}


func _init(w, h) -> void:
	world = w
	hud = h


func _ready() -> void:
	custom_minimum_size = Vector2(640, 0)
	var v := UI.vbox(6)
	add_child(v)
	v.add_child(UI.label(tr("Tasks"), 16, UI.ACCENT))
	grid = GridContainer.new()
	grid.columns = Survivor.TASKS.size() + 2
	grid.add_theme_constant_override("h_separation", 6)
	v.add_child(grid)
	v.add_child(UI.label(tr("Schedule"), 14, UI.ACCENT))
	var brushes := UI.hbox(4)
	for b in [["W", "Work"], ["B", "Break"], ["S", "Sleep"]]:   # tr
		var bt := UI.button(b[1], func(): _set_brush(b[0]), true)
		bt.set_pressed_no_signal(b[0] == brush)
		brush_btns[b[0]] = bt
		brushes.add_child(bt)
	v.add_child(brushes)
	sched = GridContainer.new()
	sched.columns = 25
	sched.add_theme_constant_override("h_separation", 1)
	sched.add_theme_constant_override("v_separation", 2)
	v.add_child(sched)
	rebuild()
	# (someone joins, dies or comes back from a trip)
	Game.survivors_changed.connect(func():
		if is_inside_tree():
			rebuild.call_deferred())


func rebuild() -> void:
	UI.clear(grid)
	grid.add_child(UI.label(tr("Survivor"), 13, UI.ACCENT))
	for t in Survivor.TASKS:
		var l := UI.label(Survivor.TASK_NAMES[t], 13, UI.ACCENT)
		l.custom_minimum_size.x = 84
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.mouse_filter = Control.MOUSE_FILTER_PASS
		l.tooltip_text = {"combat": tr("Fight during attacks"),
			"build": tr("Build, mine, chop and deconstruct"), "craft": tr("Craft queued items"),
			"haul": tr("Move items to storage"),
			"farm": tr("Tend fields, trees and bushes"),
			"mechanic": tr("Repair, build and refuel vehicles")}.get(t, "")
		var lines: PackedStringArray = []
		for sv in world.survivors:
			var tl: PackedStringArray = _skills_tip(sv, t).split("\n")
			lines.append("%s: %s" % [tl[0], ", ".join(tl.slice(1))])
		l.tooltip_text += "\n\n" + "\n".join(lines)
		grid.add_child(l)
	var sh := UI.label(tr("In combat"), 13, UI.ACCENT)
	sh.mouse_filter = Control.MOUSE_FILTER_PASS
	sh.tooltip_text = tr("Aggressive: chases enemies\nDefensive: holds position\nFlee: runs from danger")
	grid.add_child(sh)
	for s in world.survivors:
		var n := UI.label(s.sname, 13)
		n.custom_minimum_size.x = 150
		grid.add_child(n)
		for t in Survivor.TASKS:
			var b := Button.new()
			b.focus_mode = Control.FOCUS_NONE
			b.custom_minimum_size = Vector2(84, 28)
			_label(b, s.priorities.get(t, 0))
			b.tooltip_text = _skills_tip(s, t) + tr("\n\n1 is the highest priority. Blank disables the task. Right-click to lower.")
			b.gui_input.connect(func(ev): _click(ev, s, t, b))
			grid.add_child(b)
		grid.add_child(stance_picker(s))
	_rebuild_schedule()


## Aggressive / Defensive / Flee for one survivor.
static func stance_picker(s) -> OptionButton:
	var ob := OptionButton.new()
	ob.focus_mode = Control.FOCUS_NONE
	ob.custom_minimum_size.x = 110
	var keys: Array = Survivor.STANCES.keys()
	for k in keys:
		ob.add_item(Survivor.STANCES[k])
	ob.select(max(0, keys.find(s.stance)))
	ob.item_selected.connect(func(i: int): s.stance = keys[i])
	return ob


const TASK_SKILLS := {"combat": ["melee", "marksmanship", "dodge", "gun", "pistol", "rifle", "shotgun", "smg", "bashing", "cutting", "stabbing", "unarmed"],
	"build": ["fabrication"], "craft": ["fabrication", "cooking", "tailor", "electronics", "mechanics", "firstaid", "survival"], "haul": [], "farm": ["survival"], "mechanic": ["mechanics"]}


## The survivor's levels in the skills that matter for a task.
static func _skills_tip(s, t: String) -> String:
	var parts: PackedStringArray = []
	var ids: Array = TASK_SKILLS.get(t, [])
	for id in ids:
		if not Content.skills.has(id):
			continue
		var lvl := int(s.skills.get(id, 0))
		if lvl > 0 or id in ["melee", "marksmanship", "fabrication", "cooking"]:
			parts.append("%s %d" % [Content.tr_name(Content.skills[id].get("name", id)), lvl])
	if t == "haul":
		parts.append(Lang.t("Strength %d · carries %.0f kg") % [s.st, s.carry_capacity_g() / 1000.0])
	if t == "build" or t == "craft":
		parts.append(Lang.t("Intelligence %d") % s.iq)
	return "%s\n%s" % [s.sname, "\n".join(parts)]


func _set_brush(b: String) -> void:
	brush = b
	for k in brush_btns:
		brush_btns[k].set_pressed_no_signal(k == b)


func _rebuild_schedule() -> void:
	if sched == null:
		return
	UI.clear(sched)
	sched.add_child(UI.label("", 11))
	for hgt in 24:
		var l := UI.label(str(hgt), 10, UI.DIM)
		l.custom_minimum_size.x = 18
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		sched.add_child(l)
	for s in world.survivors:
		var n := UI.label(s.sname.get_slice(" ", 0), 12)
		n.custom_minimum_size.x = 90
		sched.add_child(n)
		for hgt in 24:
			var r := ColorRect.new()
			r.custom_minimum_size = Vector2(18, 18)
			r.color = SLOT_COLORS.get(s.schedule[hgt], Color.GRAY)
			r.mouse_filter = Control.MOUSE_FILTER_STOP
			r.tooltip_text = "%02d:00 %s" % [hgt, {"W": "work", "B": "break", "S": "sleep"}.get(s.schedule[hgt], "")]
			r.gui_input.connect(func(ev): _paint(ev, s, hgt, r))
			r.mouse_entered.connect(func():
				if painting and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
					_apply_slot(s, hgt, r))
			sched.add_child(r)


func _paint(ev: InputEvent, s, hgt: int, r: ColorRect) -> void:
	if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT:
		painting = ev.pressed
		if ev.pressed:
			_apply_slot(s, hgt, r)


func _apply_slot(s, hgt: int, r: ColorRect) -> void:
	s.schedule[hgt] = brush
	r.color = SLOT_COLORS[brush]


func _label(b: Button, p: int) -> void:
	b.text = str(p) if p > 0 else ""
	var cols := [Color(0.5, 0.5, 0.5), Color(1, 0.85, 0.4), Color(0.9, 0.9, 0.75), Color(0.75, 0.75, 0.7), Color(0.6, 0.6, 0.6)]
	b.add_theme_color_override("font_color", cols[clampi(p, 0, 4)])


func _click(ev: InputEvent, s, t: String, b: Button) -> void:
	if not (ev is InputEventMouseButton and ev.pressed):
		return
	var p: int = s.priorities.get(t, 0)
	if ev.button_index == MOUSE_BUTTON_LEFT:
		p = (p + 1) % 5
	elif ev.button_index == MOUSE_BUTTON_RIGHT:
		p = (p + 4) % 5
	else:
		return
	s.priorities[t] = p
	_label(b, p)
	if t == "combat" and world.horde_active:
		world._assign_defense_posts()
