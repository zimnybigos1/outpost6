## The intro, played in the game world when a new game starts.
## The party calls Outpost 6 on the radio from the forest south of it, then
## walks in through the gate to where the game starts and finds nobody there.
## Speech boxes at the bottom: the text types itself out; a click, Space or
## Enter shows it all, the next one goes on. Esc skips the whole intro.
## Difficulty > Rules > Skip the intro turns it off.
extends CanvasLayer

signal finished
signal _advance

const UI = preload("res://scripts/ui/ui.gd")
const CHARS_PER_S := 55.0
const WALK_SPEED := 0.8          # "slowly entering"
const WALK_MAX_S := 40.0

var world
var hud
var party: Array = []            # the survivors, the leader first
var home: Dictionary = {}        # survivor -> the cell the game starts them on
var done := false

var _shade: ColorRect            # black, for fades (and catches the mouse)
var _box: PanelContainer
var _name: Label
var _text: Label
var _more: Label
var _hint: Label
var _typing := false
var _t := 0.0
var _walking := false
var _walk_t := 0.0
var _keep_zoom := 1.0


func _init(w, h) -> void:
	world = w
	hud = h
	layer = 60


static func wanted(args: Dictionary) -> bool:
	if args.has("autostart") or args.has("test"):
		return args.has("intro")   # (tests and automated runs: only when asked)
	return not bool(load("res://scripts/core/difficulty.gd").value(Game.difficulty, "skip_intro"))


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_shade = ColorRect.new()
	_shade.color = Color(0, 0, 0, 1)
	_shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	_shade.mouse_filter = Control.MOUSE_FILTER_STOP
	_shade.gui_input.connect(_on_click)
	add_child(_shade)
	_box = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.06, 0.07, 0.06, 0.93)
	sb.border_color = Color(0.36, 0.45, 0.3)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(8)
	sb.content_margin_left = 22
	sb.content_margin_right = 22
	sb.content_margin_top = 14
	sb.content_margin_bottom = 16
	_box.add_theme_stylebox_override("panel", sb)
	_box.anchor_left = 0.5
	_box.anchor_right = 0.5
	_box.anchor_top = 1.0
	_box.anchor_bottom = 1.0
	_box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_box.offset_left = -UI.fs(380)
	_box.offset_right = UI.fs(380)
	_box.offset_bottom = -36
	_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_box.visible = false
	add_child(_box)
	var v := UI.vbox(6)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_box.add_child(v)
	_name = UI.label("", 17, UI.ACCENT)
	_name.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	v.add_child(_name)
	_text = UI.label("", 17, Color(0.9, 0.93, 0.87))
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_text.custom_minimum_size = Vector2(UI.fs(716), UI.fs(52))
	_text.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_text.visible_characters_behavior = TextServer.VC_CHARS_AFTER_SHAPING
	v.add_child(_text)
	_more = UI.label("▼", 13, UI.DIM)
	_more.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_more.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	v.add_child(_more)
	_hint = UI.label(tr("Esc: skip the intro"), 12, Color(1, 1, 1, 0.45))
	_hint.anchor_left = 1.0
	_hint.anchor_right = 1.0
	_hint.offset_left = -260
	_hint.offset_right = -20
	_hint.offset_top = 14
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_hint)


## Runs the whole intro; `finished` when it's over (or skipped).
func play() -> void:
	party = world.survivors.filter(func(s): return is_instance_valid(s))
	if party.is_empty():
		_finish()
		return
	for s in party:
		home[s] = s.cell()
	world.cutscene = self
	_keep_zoom = world.zoom_f
	Game.set_controlled(null)
	world.select(null)
	if hud != null:
		hud.visible = false
	world.set_zoom(maxf(world.zoom_f, 2.0))
	# 1: in the forest, on the radio
	var spot := forest_spot()
	_place(spot)
	_look_at(spot)
	_show_radio(true)
	await _fade(0.0, 1.4)
	if done:
		return
	var lead: String = party[0].sname
	var solo: bool = party.size() == 1
	var o6 := tr("Outpost 6")
	await _say(lead, tr("Outpost 6, come in."))
	await _say(o6, tr("This is Outpost 6. Identify yourself."))
	if solo:
		await _say(lead, tr("My name is %s. I got your message, and I'm heading your way.") % lead)
	else:
		await _say(lead, tr("My name is %s. We got your message. There are %s of us, and we're heading your way.") % [lead, number_word(party.size())])
	await _say(o6, tr("Copy that, %s. We're ready to receive you. Stay on this frequency and approach on foot.") % lead)
	await _say(lead, tr("Got it."))
	if done:
		return
	_box.visible = false
	await _fade(1.0, 1.0)
	_show_radio(false)
	if done:
		return
	# 2: in through the gate, to where the game starts
	var outside := approach_spot()
	_place(outside)
	_look_at(outside)
	await _fade(0.0, 1.0)
	if done:
		return
	await _walk_home()
	if done:
		return
	var second: String = party[1].sname if not solo else ""
	await _say(lead, tr("There's nobody here..."))
	if not solo:
		await _say(second, tr("Maybe we got the wrong place?"))
		await _say(second, tr("The radio isn't responding..."))
	if solo:
		await _say(lead, tr("Well, I have nowhere else to go. Looks like I'll have to stay here for now."))
	else:
		await _say(lead, tr("Well, we have nowhere else to go. Looks like we'll have to stay here for now."))
	if done:
		return
	_finish()


## "two", "three"... (digits past twelve).
static func number_word(n: int) -> String:
	var words := [Lang.t("zero"), Lang.t("one"), Lang.t("two"), Lang.t("three"), Lang.t("four"), Lang.t("five"), Lang.t("six"),
		Lang.t("seven"), Lang.t("eight"), Lang.t("nine"), Lang.t("ten"), Lang.t("eleven"), Lang.t("twelve")]
	return words[n] if n < words.size() else str(n)


# ------------------------------------------------------------- places

## A walkable spot among the trees south of the outpost, that can reach the
## gate, away from monsters.
func forest_spot() -> Vector2i:
	var map = world.map
	var gate := gate_cell()
	var best := approach_spot()
	var best_score := -1.0
	for dy in range(14, 30):
		for dx in range(-14, 15):
			var c := gate + Vector2i(dx, dy)
			if not map.in_bounds(c) or not map.passable_s(c) or map.has_furn(c):
				continue
			var trees := 0
			for oy in range(-2, 3):
				for ox in range(-2, 3):
					var n := c + Vector2i(ox, oy)
					if map.in_bounds(n) and str(map.ter_id(n)).begins_with("t_tree"):
						trees += 1
			if trees < 3:
				continue
			var score := float(trees) - absf(dx) * 0.15 - (0.0 if _clear_of_monsters(c, 10) else 50.0)
			if score > best_score and not map.path(map.astar_s, c, gate).is_empty():
				best_score = score
				best = c
	return best


## Just outside the gate, on the way in.
func approach_spot() -> Vector2i:
	var map = world.map
	var gate := gate_cell()
	for d in range(9, 3, -1):
		var c: Vector2i = map.nearest_passable(gate + Vector2i(0, d))
		if map.in_bounds(c) and not map.path(map.astar_s, c, home.get(party[0], gate)).is_empty():
			return c
	return map.nearest_passable(gate + Vector2i(0, 4))


## The outpost's gate (the middle of its south side if there's no gate).
func gate_cell() -> Vector2i:
	var map = world.map
	var r: Rect2i = world.base_rect
	var y := r.end.y - 2
	for yy in range(r.end.y - 1, r.end.y - 4, -1):
		for x in range(r.position.x, r.end.x):
			var c := Vector2i(x, yy)
			if map.in_bounds(c) and str(map.ter_id(c)).contains("gate"):
				return c + Vector2i(2, 0)
	return Vector2i(r.position.x + r.size.x / 2, y)


func _clear_of_monsters(c: Vector2i, r: int) -> bool:
	for m in world.monsters:
		if is_instance_valid(m) and Vector2(m.cell() - c).length() < r:
			return false
	return true


## The party stands around `c`, the leader in front.
func _place(c: Vector2i) -> void:
	var map = world.map
	var used := {}
	var offs := [Vector2i(0, 0), Vector2i(-1, 1), Vector2i(1, 1), Vector2i(0, 2), Vector2i(-2, 0), Vector2i(2, 0), Vector2i(-1, 2), Vector2i(1, 2)]
	for i in party.size():
		var s = party[i]
		var want: Vector2i = c + (offs[i] if i < offs.size() else Vector2i(i % 4 - 2, 3 + i / 4))
		var cc: Vector2i = map.nearest_passable(want)
		var tries := 0
		while used.has(cc) and tries < 12:
			cc = map.nearest_passable(want + Vector2i(tries % 3 - 1, tries / 3))
			tries += 1
		used[cc] = true
		s.clear_path()
		s.position = map.center(cc)
		s.moving = false
		s.facing_left = false
		s.queue_redraw()


## The radio in the leader's hand: the tileset's own two-way radio sprite,
## drawn small beside them. Tilesets without one (and ASCII) show nothing.
const RADIO_ITEMS := ["two_way_radio", "radio"]

var _radio: Node2D


func _show_radio(on: bool) -> void:
	if on and _radio == null:
		var ts = Content.tileset
		if ts == null or ts.ascii:
			return
		var id := ""
		for r in RADIO_ITEMS:
			if ts.tiles.has(r):
				id = r
				break
		if id == "":
			return
		_radio = ItemSprite.new()
		_radio.item_id = id
		_radio.scale = Vector2(0.6, 0.6)
		_radio.z_index = 50
		world.add_child(_radio)
		_radio.position = party[0].position + Vector2(world.map.T * 0.4, -world.map.T * 0.45)
	elif not on and _radio != null:
		_radio.queue_free()
		_radio = null


## One item's tileset sprite, centred on the node.
class ItemSprite extends Node2D:
	var item_id := ""

	func _draw() -> void:
		var t: float = float(Content.tileset.T)
		Content.tileset.draw(self, item_id, -Vector2(t, t) * 0.5)


func _look_at(c: Vector2i) -> void:
	world.camera.position = world.map.center(c) + Vector2(0, world.map.T)


func _walk_home() -> void:
	var map = world.map
	for s in party:
		s.set_path(home[s], map.astar_s)
	_walking = true
	_walk_t = 0.0
	while _walking and not done:
		await get_tree().process_frame


func _process(dt: float) -> void:
	if _typing:
		_t += dt
		var n := int(_t * CHARS_PER_S)
		if n >= _text.text.length():
			_show_all()
		else:
			_text.visible_characters = n
	if _walking and not done:
		_walk_t += dt
		var all_there := true
		var sum := Vector2.ZERO
		for s in party:
			if not s.follow_path(dt, WALK_SPEED):
				all_there = false
			sum += s.position
			s.queue_redraw()
		var mid: Vector2 = sum / party.size()
		world.camera.position = world.camera.position.lerp(mid, clampf(dt * 2.5, 0.0, 1.0))
		if all_there or _walk_t > WALK_MAX_S:
			_walking = false
			# (whoever took the last step is still marked as moving, and would
			# keep walking on the spot through the rest of the intro)
			for s in party:
				s.clear_path()
				s.moving = false
				s.queue_redraw()


# ------------------------------------------------------------- speech

func _say(who: String, line: String) -> void:
	if done:
		return
	_box.visible = true
	_name.text = who
	_text.text = line
	_text.visible_characters = 0
	_more.modulate.a = 0.0
	_t = 0.0
	_typing = true
	await _advance


func _show_all() -> void:
	_typing = false
	_text.visible_characters = -1
	_more.modulate.a = 1.0


func _press() -> void:
	if _walking or not _box.visible:
		return
	if _typing:
		_show_all()
	else:
		_advance.emit()


func _on_click(ev: InputEvent) -> void:
	if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
		_press()
		get_viewport().set_input_as_handled()


func _input(ev: InputEvent) -> void:
	if done:
		return
	if ev is InputEventKey and ev.pressed and not ev.echo:
		if ev.is_action_pressed("cancel") or ev.keycode == KEY_ESCAPE:
			skip()
		elif ev.is_action_pressed("pause") or ev.keycode in [KEY_SPACE, KEY_ENTER, KEY_KP_ENTER]:
			_press()
		get_viewport().set_input_as_handled()


# ------------------------------------------------------------- fades, end

func _fade(to_alpha: float, secs: float) -> void:
	_shade.mouse_filter = Control.MOUSE_FILTER_STOP
	var tw := create_tween()
	tw.tween_property(_shade, "color:a", to_alpha, secs)
	await tw.finished


## Drops the intro without touching the world (it's being replaced: load, menu).
func abort() -> void:
	if done:
		return
	done = true
	_walking = false
	_typing = false
	_advance.emit()
	finished.emit()
	queue_free()


## Ends the intro now: everyone where the game starts.
func skip() -> void:
	if done:
		return
	_finish()


func _finish() -> void:
	if done:
		return
	done = true
	_walking = false
	_typing = false
	var map = world.map
	for s in home:
		if is_instance_valid(s):
			s.clear_path()
			s.position = map.center(home[s])
			s.moving = false
			s.queue_redraw()
	_show_radio(false)
	world.cutscene = null
	world.set_zoom(_keep_zoom)
	if not party.is_empty() and is_instance_valid(party[0]):
		world.camera.position = party[0].position
	if hud != null:
		hud.visible = true
	_advance.emit()   # (lets a waiting line go)
	finished.emit()
	queue_free()
