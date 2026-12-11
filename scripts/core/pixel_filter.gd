## How the tiles are scaled on screen (Settings → Display).
##
## Tilesets are pixel art drawn at 1 texel = 1 pixel; zoomed to anything
## but a whole multiple, plain nearest-neighbour sampling makes some texels
## a pixel wider than others, and they swap as the view moves (shimmer,
## crawling lines; worst with RetroDays' 20 px tiles). Three choices:
## - sharp: nearest neighbour (as before);
## - smooth: anti-aliased pixel art: each texel a crisp block, only the
##   edges between texels blended across the one screen pixel they share
##   (the "smooth pixel art" filter: linear sampling, UV pulled to texel
##   centres except within a pixel of the edge). Crisp at any zoom, no
##   shimmer;
## - soft: plain linear filtering (blurry when zoomed in).
## Filtered modes draw from padded copies of the sprite sheets
## (tileset._padded) so tiles don't bleed into their neighbours.
## Also: snapping the view to whole pixels, and zoom in whole steps.
extends RefCounted

const MODES := {"sharp": "Sharp (pixels)", "smooth": "Smooth pixels (anti-aliased)", "soft": "Soft (filtered)"}   # tr

const SHADER := """
shader_type canvas_item;
varying vec4 vcol;
void vertex() {
	vcol = COLOR;
}
void fragment() {
	vec2 size = 1.0 / TEXTURE_PIXEL_SIZE;
	vec2 px = UV * size;
	vec2 seam = floor(px + 0.5);
	vec2 w = max(fwidth(px), vec2(1e-4));
	px = seam + clamp((px - seam) / w, -0.5, 0.5);
	COLOR = texture(TEXTURE, px / size) * vcol;
}
"""

static var _mat: ShaderMaterial = null


static func material() -> ShaderMaterial:
	if _mat == null:
		var sh := Shader.new()
		sh.code = SHADER
		_mat = ShaderMaterial.new()
		_mat.shader = sh
	return _mat


## What gets the smooth filter: the map, actors, vehicles (not the
## overlays with text: the filter would make letters blocky).
const TARGETS := ["map_chunk.gd", "actor.gd", "monster.gd", "survivor.gd", "vehicle.gd", "snow_layer.gd", "fields.gd"]


static func wants(n: Node) -> bool:
	if not (n is CanvasItem) or n is Control:
		return false
	var sc = n.get_script()
	if sc == null:
		return false
	var p: String = str(sc.resource_path).get_file()
	return p in TARGETS


## Applies the setting to the world's node (filters are inherited) and
## to what's in it.
static func apply(world) -> void:
	if world == null or not is_instance_valid(world):
		return
	var mode: String = Settings.pixel_filter
	world.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST if mode == "sharp" else CanvasItem.TEXTURE_FILTER_LINEAR
	_walk(world, mode)
	var vp: Viewport = world.get_viewport()
	if vp != null:
		vp.snap_2d_transforms_to_pixel = Settings.pixel_snap
		vp.snap_2d_vertices_to_pixel = false


static func _walk(n: Node, mode: String) -> void:
	set_on(n, mode)
	for c in n.get_children():
		_walk(c, mode)


static func set_on(n: Node, mode: String) -> void:
	if not wants(n):
		return
	var ci: CanvasItem = n
	if mode == "smooth":
		if ci.material == null:
			ci.material = material()
	elif ci.material == _mat:
		ci.material = null


## Zoom in whole steps (pixel-perfect): each texel the same number of
## screen pixels.
static func snap_zoom(z: float) -> float:
	if not Settings.pixel_zoom:
		return z
	if z >= 1.0:
		return maxf(1.0, round(z))
	return 1.0 / maxf(1.0, round(1.0 / z))
