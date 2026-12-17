## Rearranging a list by drag and drop, the way modern interfaces do it:
## while a row is dragged, a copy follows the mouse and the row itself stays
## in the list, darker, where it would land, the other rows moving out of
## its way as the mouse passes them. Dropped, the list's owner is told the
## new order; let go anywhere else and the row goes back where it was.
##
##   var ro := Reorder.attach(box, func(item, order): ...)   # (box: a VBoxContainer)
##   ro.add_row(row, item)          # each row, after it's built (handle: where a drag can start)
extends Node

const KEY := "o6_reorder"
const GHOST := Color(0.42, 0.42, 0.46, 0.85)   # the row where it would land

var box: Container
var moved: Callable           # (item, order: Array of the rows' items, top to bottom)
var began: Callable           # (item): a drag starts (optional)
var _drag: Control = null
var _from := -1
var _mod := Color.WHITE


## The helper for this list (one per list, kept while it's rebuilt).
static func attach(list: Container, on_moved: Callable, on_began: Callable = Callable()) -> Node:
	var r = list.get_node_or_null("Reorder")
	if r == null:
		r = load("res://scripts/ui/reorder.gd").new()
		r.name = "Reorder"
		r.set_meta("o6_keep", true)
		list.add_child(r)
		list.set_drag_forwarding(func(_at): return null, func(_at, d): return r._ours(d), func(_at, d): r._dropped(d))
	r.box = list
	r.moved = on_moved
	r.began = on_began
	return r


## A row of the list, standing for `item`. A drag starts on the handle
## (the whole row if none); the rest of the row still makes room and takes
## drops, its buttons still click.
func add_row(row: Control, item, handle: Control = null) -> void:
	row.set_meta(KEY, item)
	_forward(row, row, handle)
	# (and what goes in the row after this call)
	(func(): if is_instance_valid(row): _forward(row, row, handle)).call_deferred()


func _forward(row: Control, c: Control, handle: Control) -> void:
	var starts: bool = handle == null or c == handle
	c.set_drag_forwarding(func(_at): return _begin(row) if starts else null, func(at, d): return _over(row, c, at, d), func(_at, d): _dropped(d))
	for k in c.get_children():
		if k is Control and not k is ScrollContainer:
			_forward(row, k, handle)


func _rows() -> Array:
	return box.get_children().filter(func(c): return c is Control and c.has_meta(KEY) and c.visible)


func _ours(d) -> bool:
	return typeof(d) == TYPE_DICTIONARY and d.get(KEY, 0) == get_instance_id() and _drag != null and is_instance_valid(_drag)


func _begin(row: Control):
	if not is_instance_valid(row) or row.get_parent() != box:
		return null
	_drag = row
	_from = _rows().find(row)
	_mod = row.modulate
	# what follows the mouse: a copy, on a panel, held where it was grabbed
	var pv := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.13, 0.13, 0.15, 1.0)
	sb.border_color = Color(0.95, 0.78, 0.35, 0.8)
	sb.set_border_width_all(1)
	sb.set_content_margin_all(0)
	pv.add_theme_stylebox_override("panel", sb)
	var copy: Control = row.duplicate(0)
	copy.custom_minimum_size = row.size
	copy.modulate = Color.WHITE
	pv.add_child(copy)
	pv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pv.modulate = Color(1, 1, 1, 0.96)
	var holder := Control.new()   # (the preview's position is its offset from the mouse)
	holder.add_child(pv)
	pv.position = -row.get_local_mouse_position()
	row.set_drag_preview(holder)
	row.modulate = GHOST
	if began.is_valid():
		began.call(row.get_meta(KEY))
	return {KEY: get_instance_id()}


## Over a row: the dragged one takes its place once the mouse is past the
## row's middle (so it doesn't flicker between two places).
func _over(row: Control, c: Control, at: Vector2, d) -> bool:
	if not _ours(d):
		return false
	if row != _drag and row.get_parent() == box:
		var rows := _rows()
		var i: int = rows.find(row)
		var j: int = rows.find(_drag)
		var y: float = (c.get_global_transform() * at).y
		var mid: float = row.get_global_rect().get_center().y
		if i >= 0 and j >= 0 and ((i > j and y > mid) or (i < j and y < mid)):
			box.move_child(_drag, row.get_index())
	return true


func _dropped(d) -> void:
	if not _ours(d):
		return
	var row := _drag
	var to: int = _rows().find(row)
	_drag = null
	row.modulate = _mod
	if to != _from and moved.is_valid():
		moved.call(row.get_meta(KEY), _rows().map(func(r): return r.get_meta(KEY)))


func _notification(what: int) -> void:
	if what == NOTIFICATION_DRAG_END and _drag != null:
		# let go outside the list: back where it was
		if is_instance_valid(_drag) and _drag.get_parent() == box:
			_drag.modulate = _mod
			var rows := _rows()
			if _from >= 0 and _from < rows.size() and rows[_from] != _drag:
				box.move_child(_drag, rows[_from].get_index())
		_drag = null
