## Snow lying out in the open: a soft white layer over every tile of the
## floor in view that's open to the sky (not under a roof, not open air),
## thicker the deeper the snow (Env.snow). One texel per tile, scaled up
## with smoothing, so the edges blur like drifts.
extends Sprite2D

var world
var _key := ""
var _img: Image


func setup(w) -> void:
	world = w
	centered = false
	scale = Vector2(w.map.T, w.map.T)
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	z_index = 4   # over the ground, under zones, items' outlines and actors
	_img = Image.create(w.map.w, w.map.h, false, Image.FORMAT_LA8)
	texture = ImageTexture.create_from_image(_img)
	visible = false


## How white a depth of snow looks.
static func alpha_for(cm: float) -> float:
	return clamp(cm / 15.0, 0.0, 1.0) * 0.62


func refresh() -> void:
	var map = world.map
	var a: float = alpha_for(world.env.snow if world.env != null else 0.0)
	if a <= 0.01:
		visible = false
		_key = ""
		return
	var lt = world.lighting
	# rebuilt only when the depth, the floor in view or the roofs change
	var key := "%d|%d|%d" % [int(a * 40.0), world.view_z, lt.indoor_ver if lt != null else 0]
	visible = true
	if key == _key:
		return
	_key = key
	_img.fill(Color(1, 1, 1, 0))
	var r: Rect2i = map.level_rect(world.view_z) if map.has_levels() else Rect2i(0, 0, map.w, map.h)
	var ind: PackedByteArray = lt.indoor if lt != null else PackedByteArray()
	var air: int = Content.tidx("t_open_air")
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			var i: int = y * map.w + x
			if ind.size() > i and ind[i] != 0:
				continue
			var t: int = map.ter[i]
			if t == air or t == map.void_t:
				continue
			var ti: Dictionary = Content.ter_info[t]
			if ti.flags.has("LIQUID") or ti.flags.has("NO_FLOOR"):
				continue
			# a little unevenness
			var h: int = (x * 73856093) ^ (y * 19349663)
			var v: float = a * (0.82 + 0.18 * float(h & 255) / 255.0)
			_img.set_pixel(x, y, Color(1, 1, 1, v))
	texture.update(_img)
