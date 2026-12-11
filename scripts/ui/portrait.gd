## A survivor as they look on the map (body, look, clothes, what they hold),
## for the survivor list. Settings.show_portraits hides it.
extends Control

var who = null
var _pen: Pen


class Pen extends Node2D:
	var p

	func _draw() -> void:
		var s = p.who
		if s == null or not is_instance_valid(s) or Content.tileset == null:
			return
		var ts = Content.tileset
		var T: float = float(ts.T)
		if ts.ascii:
			ts.draw_ascii(self, s.display_id(), -Vector2(T, T) * 0.5, true)
			return
		if not ts.draw_actor(self, s.display_id(), Vector2.ZERO, 0.0, false):
			ts.draw_ascii(self, s.display_id(), -Vector2(T, T) * 0.5)
		for sid in s.overlay_ids():
			ts.draw_actor(self, sid, Vector2.ZERO, 0.0, false)


static func make(s, side: float = 28.0) -> Control:
	var p = load("res://scripts/ui/portrait.gd").new()
	p.who = s
	p.custom_minimum_size = Vector2(side, side)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.clip_contents = true
	p._pen = Pen.new()
	p._pen.p = p
	p.add_child(p._pen)
	p.resized.connect(p._place)
	return p


## Scales and centres the drawing on where the body sprite actually has
## pixels: a one-tile sprite fills the box, a tall one (Ultimate Cataclysm's people, if installed, are
## two tiles high) fits in it whole instead of losing its head. (The body
## alone, with a little room for hair and hats, so a survivor doesn't change
## size with what they wear.)
func _place() -> void:
	var ts = Content.tileset
	var T: float = maxf(1.0, float(ts.T) if ts != null else 32.0)
	var box := Rect2(-Vector2(T, T) * 0.5, Vector2(T, T))
	if ts != null and not ts.ascii and who != null and is_instance_valid(who):
		var b: Rect2 = ts.actor_bounds(who.display_id())
		if b.size != Vector2.ZERO:
			var side: float = maxf(b.size.x, b.size.y) * 1.1
			box = Rect2(b.get_center() - Vector2(side, side) * 0.5, Vector2(side, side))
	var k: float = minf(size.x, size.y) / box.size.x
	_pen.scale = Vector2(k, k)
	_pen.position = size * 0.5 - box.get_center() * k
	_pen.queue_redraw()


func refresh() -> void:
	if _pen != null:
		_place()
