## One 16x16 block of the map, redrawn only when something in it changes.
extends Node2D

var renderer = null
var origin := Vector2i.ZERO
var level := 0


func _draw() -> void:
	if renderer != null:
		renderer.draw_chunk(self, origin)
