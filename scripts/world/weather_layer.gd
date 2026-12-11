## Falling rain and snow over the part of the map in view, out in the open
## (not under a roof), as Cataclysm draws them: the tileset's
## weather_rain_drop, weather_acid_drop and weather_snowflake sprites, or,
## for a tileset without them, short streaks and flakes. More of them the
## harder it comes down. Over the actors, under the night's darkness and the
## fog of war.
extends Node2D
const Prof = preload("res://scripts/core/prof.gd")

const DENSITY := {"light_drizzle": 0.03, "drizzle": 0.06, "rain": 0.12, "heavy_rain": 0.2, "thunder": 0.2, "lightning": 0.22,
	"acid_drizzle": 0.06, "acid_rain": 0.14,
	"light_flurries": 0.03, "flurries": 0.06, "snowing": 0.1, "snowstorm": 0.2}

var world


func setup(w) -> void:
	world = w
	z_index = 3100


func _kind() -> String:
	var env = world.env if world != null else null
	if env == null:
		return ""
	var wn: String = str(env.weather)
	if not DENSITY.has(wn):
		return ""
	if wn.begins_with("acid"):
		return "acid"
	return "snow" if env.snowing() else "rain"


func _process(_dt: float) -> void:
	var k := _kind()
	if k != "" or visible:
		visible = k != ""
		queue_redraw()


func _draw() -> void:
	var _p0 := Prof.t()
	_prof_draw()
	Prof.add("draw: weather", _p0)


func _prof_draw() -> void:
	var k := _kind()
	if k == "":
		return
	var map = world.map
	var T: float = map.T
	var ts = Content.tileset
	var sid: String = {"rain": "weather_rain_drop", "acid": "weather_acid_drop", "snow": "weather_snowflake"}[k]
	var has_sprite: bool = ts != null and not ts.ascii and ts.has_tile(sid)
	var vp := get_viewport()
	var view: Rect2 = vp.get_canvas_transform().affine_inverse() * vp.get_visible_rect()
	var tiles: float = (view.size.x / T) * (view.size.y / T)
	var n: int = mini(900, int(tiles * float(DENSITY[str(world.env.weather)])))
	var now: float = Time.get_ticks_msec() / 1000.0
	var lt = world.lighting
	var ind: PackedByteArray = lt.indoor if lt != null else PackedByteArray()
	# each drop falls through a column of the view, starting at its own time
	var fall: float = T * (14.0 if k != "snow" else 2.2)    # pixels a second
	var drift: float = T * (2.0 if k != "snow" else 0.6)
	var col := Color(0.75, 0.82, 1.0, 0.55) if k == "rain" else (Color(0.6, 1.0, 0.4, 0.6) if k == "acid" else Color(1, 1, 1, 0.85))
	for i in n:
		var h: int = hash(i * 7919)
		var fx: float = float(h & 0xFFFF) / 65535.0
		var fy: float = float((h >> 16) & 0xFFFF) / 65535.0
		var span: float = view.size.y + T * 2.0
		var y: float = fposmod(fy * span + now * fall, span)
		var x: float = fposmod(fx * view.size.x + now * drift + (sin(now * 1.3 + fx * 20.0) * T * 0.3 if k == "snow" else 0.0), view.size.x)
		var p := view.position + Vector2(x, y - T)
		var c: Vector2i = map.cell_at(p)
		if not map.in_bounds(c):
			continue
		var idx: int = map.idx(c)
		if ind.size() > idx and ind[idx] != 0:
			continue   # under a roof
		if has_sprite:
			ts.draw_actor(self, sid, p, 0.0, false)
		elif k == "snow":
			draw_circle(p, maxf(1.0, T * 0.05), col)
		else:
			draw_line(p, p + Vector2(drift, fall).normalized() * T * 0.35, col, 1.0)
