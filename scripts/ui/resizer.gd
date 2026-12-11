## A drag grip that resizes a panel from one corner. It lives outside the
## panel (so the container doesn't lay it out) and follows the panel's corner.
## Sizes are remembered per key in the settings file.
extends Control

var target: Control
var corner := "top_right"      # top_right, bottom_right, bottom_left
var key := ""
var mult := 1.0                # 2 for centred panels (they grow both ways)
var min_size := Vector2(240, 160)
var _drag := false


static func attach(parent: Control, t: Control, c: String, k: String, centred: bool = false) -> Control:
	var r = load("res://scripts/ui/resizer.gd").new()
	r.target = t
	r.corner = c
	r.key = k
	r.mult = 2.0 if centred else 1.0
	parent.add_child(r)
	r._restore()
	return r


func _ready() -> void:
	custom_minimum_size = Vector2(14, 14)
	size = Vector2(14, 14)
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_BDIAGSIZE if corner != "bottom_right" else Control.CURSOR_FDIAGSIZE


func _restore() -> void:
	min_size = target.custom_minimum_size if target.custom_minimum_size != Vector2.ZERO else min_size
	min_size = Vector2(min(min_size.x, 420), min(min_size.y, 240))
	var saved = Settings.ui_sizes.get(key)
	if saved != null and typeof(saved) == TYPE_VECTOR2:
		target.custom_minimum_size = saved


func _process(_dt: float) -> void:
	if not is_instance_valid(target) or not target.is_inside_tree():
		queue_free()
		return
	visible = target.is_visible_in_tree()
	var r := target.get_global_rect()
	match corner:
		"top_right":
			global_position = Vector2(r.end.x - 14, r.position.y)
		"bottom_right":
			global_position = r.end - Vector2(14, 14)
		"bottom_left":
			global_position = Vector2(r.position.x, r.end.y - 14)
	queue_redraw()


func _draw() -> void:
	var c := Color(0.85, 0.75, 0.4, 0.9 if _drag else 0.6)
	match corner:
		"top_right":
			for i in 3:
				draw_line(Vector2(4 + i * 4, 1), Vector2(13, 10 - i * 4), c, 1.0)
		"bottom_right":
			for i in 3:
				draw_line(Vector2(13, 4 + i * 4), Vector2(4 + i * 4, 13), c, 1.0)
		"bottom_left":
			for i in 3:
				draw_line(Vector2(1, 4 + i * 4), Vector2(10 - i * 4, 13), c, 1.0)


func _gui_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT:
		_drag = ev.pressed
		if not ev.pressed and key != "":
			Settings.ui_sizes[key] = target.custom_minimum_size
			Settings.save()
		accept_event()
	elif ev is InputEventMouseMotion and _drag:
		var d: Vector2 = ev.relative * mult
		var s := target.custom_minimum_size
		if s == Vector2.ZERO:
			s = target.size
		match corner:
			"top_right":
				s += Vector2(d.x, -d.y)
			"bottom_right":
				s += d
			"bottom_left":
				s += Vector2(-d.x, d.y)
		var vp := get_viewport_rect().size
		target.custom_minimum_size = Vector2(clamp(s.x, min_size.x, vp.x - 20), clamp(s.y, min_size.y, vp.y - 120))
		accept_event()
