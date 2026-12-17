## Reads a CBN tileset (tile_config.json + PNG sheets) and draws sprites,
## including multitile connections (walls, fences, beds) and rotations.
extends RefCounted

var tile_w := 10
var tile_h := 10
var pixelscale := 1
var sheets: Array = []      # {tex, sw, sh, ox, oy, start, count, cols}
var tiles := {}             # id -> normalised definition
var _resolve_cache := {}
var season := "spring"       # which of a tile's seasonal looks (<id>_season_<season>) to draw
var _sprite_cache := {}
var dir := ""

var ascii := false
var ascii_font: Font = null

## Size of one map tile in world pixels.
var T: int:
	get:
		return tile_w * pixelscale


## No tileset: every tile is drawn as its CBN symbol in its CBN colour.
func setup_ascii() -> void:
	ascii = true
	tile_w = 14
	tile_h = 14
	pixelscale = 1
	var f := SystemFont.new()
	f.font_names = PackedStringArray([tr("DejaVu Sans Mono"), tr("Liberation Mono"), "Consolas", "Menlo", tr("Courier New"), "monospace"])
	f.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
	ascii_font = f


var id := ""   # the tileset's NAME (tileset.txt): what mod tilesets name in "compatibility"
var _next_start := 0
## A tileset that draws only some content on purpose (Outpost 6's own: the
## base game's, which Cataclysm shares ids with; Cataclysm's other content is
## drawn as ASCII): what it hasn't drawn isn't noted as missing.
var partial := false


func load_dir(path: String) -> void:
	dir = path
	id = path.get_file()
	var txt := path.path_join("tileset.txt")
	if FileAccess.file_exists(txt):
		for line in FileAccess.get_file_as_string(txt).split("\n"):
			if line.strip_edges().begins_with("NAME:"):
				id = line.strip_edges().substr(5).strip_edges()
	var cfg = JSON.parse_string(FileAccess.get_file_as_string(path.path_join("tile_config.json")))
	if typeof(cfg) != TYPE_DICTIONARY:
		push_error("Tileset config missing: " + path)
		return
	var info: Dictionary = cfg.get("tile_info", [{}])[0]
	tile_w = int(info.get("width", 10))
	tile_h = int(info.get("height", 10))
	pixelscale = int(info.get("pixelscale", 1))
	partial = bool(info.get("o6_partial", false))
	var start := 0
	for f in cfg.get("tiles-new", []):
		var tex := _load_texture(path.path_join(f.file))
		if tex == null:
			continue
		var sw := int(f.get("sprite_width", tile_w))
		var sh := int(f.get("sprite_height", tile_h))
		var cols: int = max(1, tex.get_width() / sw)
		var count: int = cols * max(1, tex.get_height() / sh)
		sheets.append({"tex": tex, "sw": sw, "sh": sh, "ox": int(f.get("sprite_offset_x", 0)),
			"oy": int(f.get("sprite_offset_y", 0)), "start": start, "count": count, "cols": cols})
		for t in f.get("tiles", []):
			var def := _normalise(t)
			for tid in (t.id if typeof(t.id) == TYPE_ARRAY else [t.id]):
				if not tiles.has(tid):
					tiles[tid] = def
		start += count
	_next_start = start
	_subtile_ids()
	_clear_black_backgrounds()


# ------------------------------------------------------------- black backgrounds

## Some tilesets (RetroDays, and older ones a player may install) draw their
## sprites on solid black instead of transparency, so a survivor, a chair or a
## car shows a black square over the floor. For a sheet that looks like that,
## the black around each sprite (black pixels reaching the sprite's edge) is
## made transparent. Terrain and background sprites keep theirs: black is
## their ground. Black inside a sprite (eyes, outlines enclosed by colour) stays.
const BLACK_EDGE_SHARE := 0.5     # this much of the sprites' edges is black...
const CLEAR_EDGE_SHARE := 0.2     # ...and this little of it transparent
var cleared_sheets := 0           # (how many sheets had their backgrounds cleared)


func _clear_black_backgrounds() -> void:
	var keep := {}   # sprite numbers that keep their black
	for tid in tiles:
		var def: Dictionary = tiles[tid]
		var ground: bool = str(tid).begins_with("t_") or str(tid).begins_with("lighting_")
		for d in [def] + def.sub.values():
			for v in d.bg:
				for n in v.s:
					keep[int(n)] = true
			if ground:
				for v in d.fg:
					for n in v.s:
						keep[int(n)] = true
	for sh in sheets:
		var img: Image = sh.tex.get_image()
		if img == null:
			continue
		if img.is_compressed():
			continue
		img.convert(Image.FORMAT_RGBA8)
		if not _black_backed(img, sh):
			continue
		var data := img.get_data()
		var w := img.get_width()
		for i in sh.count:
			if keep.has(sh.start + i):
				continue
			_clear_sprite(data, w, (i % sh.cols) * sh.sw, (i / sh.cols) * sh.sh, sh.sw, sh.sh)
		sh.tex = ImageTexture.create_from_image(Image.create_from_data(w, img.get_height(), false, Image.FORMAT_RGBA8, data))
		cleared_sheets += 1


static func _is_black(data: PackedByteArray, o: int) -> bool:
	return data[o + 3] > 0 and data[o] + data[o + 1] + data[o + 2] <= 12


## Whether a sheet's sprites sit on black: most pixels along the sprites'
## top and bottom edges are opaque black, few are transparent.
func _black_backed(img: Image, sh: Dictionary) -> bool:
	var data := img.get_data()
	var w := img.get_width()
	var edge := 0
	var black := 0
	var clear := 0
	for i in mini(sh.count, 4000):
		var x0: int = (i % sh.cols) * sh.sw
		var y0: int = (i / sh.cols) * sh.sh
		for x in sh.sw:
			for y in [y0, y0 + sh.sh - 1]:
				var o: int = (y * w + x0 + x) * 4
				edge += 1
				if data[o + 3] == 0:
					clear += 1
				elif _is_black(data, o):
					black += 1
	return edge > 0 and black >= edge * BLACK_EDGE_SHARE and clear <= edge * CLEAR_EDGE_SHARE


## Makes the black reaching a sprite's edge transparent (a flood fill from
## its border through black pixels).
static func _clear_sprite(data: PackedByteArray, w: int, x0: int, y0: int, sw: int, sh: int) -> void:
	var todo: Array[Vector2i] = []
	for x in sw:
		todo.append(Vector2i(x, 0))
		todo.append(Vector2i(x, sh - 1))
	for y in range(1, sh - 1):
		todo.append(Vector2i(0, y))
		todo.append(Vector2i(sw - 1, y))
	while not todo.is_empty():
		var p: Vector2i = todo.pop_back()
		if p.x < 0 or p.y < 0 or p.x >= sw or p.y >= sh:
			continue
		var o := ((y0 + p.y) * w + x0 + p.x) * 4
		if not _is_black(data, o):
			continue
		data[o + 3] = 0
		todo.append(Vector2i(p.x + 1, p.y))
		todo.append(Vector2i(p.x - 1, p.y))
		todo.append(Vector2i(p.x, p.y + 1))
		todo.append(Vector2i(p.x, p.y - 1))


## Mods' changes to tilesets: CBN "mod_tileset" objects (their own sprite
## sheets, paths from their mod's folder) for this tileset ("compatibility"
## lists tileset NAMEs). Their sprites replace the tileset's for the same
## ids - the tileset's own files are never changed. (CBN's data has some for
## Undead People, and any tileset a player installs; Outpost 6's changes would go here too.)
var mod_sheets := 0


func apply_mods(mods: Array) -> void:
	for mt in mods:
		var compat: Array = mt.get("compatibility", [])
		if typeof(compat) != TYPE_ARRAY:
			compat = [compat]
		var ok := false
		for c in compat:
			if str(c).to_lower() == id.to_lower() or str(c).to_lower() == dir.get_file().to_lower():
				ok = true
		if not ok:
			continue
		var root: String = str(mt.get("_root", ""))
		var base := _next_start   # (its sprite numbers run across all its sheets, from 0)
		for f in mt.get("tiles-new", []):
			var tex := _load_texture(root.path_join(str(f.get("file", ""))))
			if tex == null:
				continue
			var sw := int(f.get("sprite_width", tile_w))
			var sh := int(f.get("sprite_height", tile_h))
			var cols: int = max(1, tex.get_width() / sw)
			var count: int = cols * max(1, tex.get_height() / sh)
			sheets.append({"tex": tex, "sw": sw, "sh": sh, "ox": int(f.get("sprite_offset_x", 0)),
				"oy": int(f.get("sprite_offset_y", 0)), "start": _next_start, "count": count, "cols": cols})
			for t in f.get("tiles", []):
				var def := _normalise(_shift(t, base))
				for tid in (t.id if typeof(t.id) == TYPE_ARRAY else [t.id]):
					tiles[tid] = def
			_next_start += count
			mod_sheets += 1
	_subtile_ids()
	_resolve_cache.clear()
	_warned.clear()


## A tile definition with every sprite number moved up by `by`.
func _shift(t, by: int):
	if typeof(t) == TYPE_DICTIONARY:
		var o := {}
		for k in t:
			o[k] = _shift(t[k], by) if k in ["fg", "bg", "sprite", "additional_tiles"] else t[k]
		return o
	if typeof(t) == TYPE_ARRAY:
		return t.map(func(x): return _shift(x, by))
	if typeof(t) == TYPE_INT or typeof(t) == TYPE_FLOAT:
		return int(t) + by
	return t


func _load_texture(p: String) -> Texture2D:
	if ResourceLoader.exists(p):
		var r = load(p)
		if r is Texture2D:
			return r
	var img := Image.load_from_file(ProjectSettings.globalize_path(p))
	if img == null:
		return null
	return ImageTexture.create_from_image(img)


## Fg/bg forms: int | [int...] (rotations) | [{weight, sprite}] (random variants)
func _variants(v) -> Array:
	if v == null:
		return []
	if typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT:
		return [{"w": 1.0, "s": [int(v)]}]
	if typeof(v) == TYPE_ARRAY:
		if v.is_empty():
			return []
		if typeof(v[0]) == TYPE_DICTIONARY:
			var out: Array = []
			for e in v:
				var s = e.get("sprite", 0)
				var arr: Array = []
				for x in (s if typeof(s) == TYPE_ARRAY else [s]):
					arr.append(int(x))
				out.append({"w": float(e.get("weight", 1)), "s": arr})
			return out
		var rots: Array = []
		for x in v:
			rots.append(int(x))
		return [{"w": 1.0, "s": rots}]
	return []


func _normalise(t: Dictionary) -> Dictionary:
	var def := {"fg": _variants(t.get("fg")), "bg": _variants(t.get("bg")),
		"rotates": bool(t.get("rotates", false)), "multitile": bool(t.get("multitile", false)), "sub": {},
		"animated": bool(t.get("animated", false)), "on_wall": bool(t.get("o6_on_wall", false))}
	for a in t.get("additional_tiles", []):
		var sd := {"fg": _variants(a.get("fg")), "bg": _variants(a.get("bg")), "rotates": bool(a.get("rotates", def.rotates))}
		def.sub[a.id] = sd
	return def


## CBN's "broken" and "open" additional tiles (a vehicle part's or a door's
## other look, on a tile that isn't multitile) as tiles of their own,
## <id>_broken and <id>_open, so they're looked up like any other.
func _subtile_ids() -> void:
	for tid in tiles.keys():
		var def: Dictionary = tiles[tid]
		for st in ["broken", "open"]:
			var nid: String = str(tid) + "_" + st
			if def.sub.has(st) and not tiles.has(nid):
				var sd: Dictionary = def.sub[st]
				tiles[nid] = {"fg": sd.fg, "bg": sd.bg if not sd.bg.is_empty() else def.bg, "rotates": sd.rotates,
					"multitile": false, "sub": {}, "animated": def.animated}


## Animated tiles (CBN "animated": true): their variants are frames, shown
## in turn, each for its weight in tenths of a second.
const ANIM_STEP := 0.1


func is_animated(id_: String) -> bool:
	var r := resolve(id_, false)
	return r != "" and tiles[r].animated


## The animation frame now (tenths of a second): the map redraws its
## animated tiles when it changes.
static func anim_frame() -> int:
	return int(Time.get_ticks_msec() / (ANIM_STEP * 1000.0))


## Whether there's a sprite for it (a look, not a miss: clothes, hair and
## vehicle part variants a tileset hasn't drawn are just not drawn, so no
## "drawn as ASCII" warning for them).
func has_tile(id_: String) -> bool:
	return resolve(id_, false) != ""


## The season to draw (CBN's <id>_season_spring/summer/autumn/winter
## variants). True if it changed: the map is then drawn again.
func set_season(s: String) -> bool:
	if s == season:
		return false
	season = s
	_resolve_cache.clear()
	return true


## Id lookup with season variant and looks_like fallback, as CBN does: the
## current season's look if the tileset has one, else the plain sprite (or,
## for a tileset that only has seasonal ones, its spring look).
## `warn`: note it in the log if there's none (it's drawn as ASCII).
func resolve(id_: String, warn: bool = true) -> String:
	if _resolve_cache.has(id_):
		var f: String = _resolve_cache[id_]
		if f == "" and warn:
			_warn_missing(id_)
		return f
	var cur := id_
	var found := ""
	for i in 12:
		if cur == "":
			break
		if tiles.has(cur + "_season_" + season):
			found = cur + "_season_" + season
			break
		if tiles.has(cur):
			found = cur
			break
		if tiles.has(cur + "_season_spring"):
			found = cur + "_season_spring"
			break
		cur = Content.looks_like(cur)
	if found == "" and warn:
		_warn_missing(id_)
	_resolve_cache[id_] = found
	return found


var _warned := {}
func _warn_missing(id_: String) -> void:
	if ascii or partial or id_ == "" or id_ == "f_null" or id_ == "t_o6_void" or _warned.has(id_):   # (the gaps between floors: meant to be blank)
		return
	_warned[id_] = true
	Content.warn("no %s sprite for %s, drawn as ASCII" % [Content.tileset_name, id_])




## A window drawn over the wall it's set in ("o6_on_wall": its fg is the
## window alone, its bg a plain wall for when there's none beside it).
func is_on_wall(id_: String) -> bool:
	var r := resolve(id_, false)
	return r != "" and bool(tiles[r].get("on_wall", false))


func is_multitile(id_: String) -> bool:
	var r := resolve(id_)
	return r != "" and tiles[r].multitile


func _sprite(idx: int) -> Variant:
	if _sprite_cache.has(idx):
		return _sprite_cache[idx]
	for s in sheets:
		if idx >= s.start and idx < s.start + s.count:
			var local: int = idx - s.start
			var rect := Rect2((local % s.cols) * s.sw, (local / s.cols) * s.sh, s.sw, s.sh)
			var tex: Texture2D = s.tex
			if Settings.pixel_filter != "sharp":
				# filtered: from a copy of the sheet with every sprite's edge
				# pixels repeated around it, so blending at the edge doesn't
				# pick up the next sprite (lines between tiles)
				if not s.has("ptex"):
					s["ptex"] = _padded(s)
				if s.ptex != null:
					tex = s.ptex
					rect = Rect2((local % s.cols) * (s.sw + 2) + 1, (local / s.cols) * (s.sh + 2) + 1, s.sw, s.sh)
			var out := [tex, rect, Vector2(s.ox, s.oy)]
			_sprite_cache[idx] = out
			return out
	_sprite_cache[idx] = null
	return null


## A sheet with a pixel of padding round each sprite, its edge repeated
## (for the smooth and soft display filters).
func _padded(s: Dictionary) -> Texture2D:
	var img: Image = (s.tex as Texture2D).get_image()
	if img == null:
		return null
	if img.is_compressed():
		img.decompress()
	img.convert(Image.FORMAT_RGBA8)
	var sw: int = s.sw
	var sh: int = s.sh
	var cols: int = s.cols
	var rows: int = int(ceil(float(s.count) / cols))
	var out := Image.create(cols * (sw + 2), rows * (sh + 2), false, Image.FORMAT_RGBA8)
	for k in s.count:
		var sx: int = (k % cols) * sw
		var sy: int = (k / cols) * sh
		var dx: int = (k % cols) * (sw + 2) + 1
		var dy: int = (k / cols) * (sh + 2) + 1
		out.blit_rect(img, Rect2i(sx, sy, sw, sh), Vector2i(dx, dy))
		out.blit_rect(img, Rect2i(sx, sy, sw, 1), Vector2i(dx, dy - 1))
		out.blit_rect(img, Rect2i(sx, sy + sh - 1, sw, 1), Vector2i(dx, dy + sh))
		out.blit_rect(out, Rect2i(dx, dy - 1, 1, sh + 2), Vector2i(dx - 1, dy - 1))
		out.blit_rect(out, Rect2i(dx + sw - 1, dy - 1, 1, sh + 2), Vector2i(dx + sw, dy - 1))
	# see-through pixels take their neighbours' colour, so blending at a
	# sprite's outline doesn't darken it (they're usually black)
	out.fix_alpha_edges()
	return ImageTexture.create_from_image(out)


var _keyed_cache := {}
var _mean_cache := {}


## How bright the paintable part of a tile's sprite is on average (its
## opaque pixels, less the dark outline, the glass and the lamps): what a
## painted vehicle part's paint colour stands for. 0 if there's none.
func paint_ref(id_: String) -> float:
	if _mean_cache.has(id_):
		return _mean_cache[id_]
	var out := 0.0
	var rid := resolve(id_)
	if rid != "":
		var def: Dictionary = tiles[rid]
		var lst: Array = def.fg if not def.fg.is_empty() else def.bg
		var rots: Array = _pick(lst, 0) if not lst.is_empty() else []
		var sp = _sprite(rots[0]) if not rots.is_empty() else null
		if sp != null:
			var tex: Texture2D = sp[0]
			var img: Image = _img_cache.get(tex.get_rid())
			if img == null:
				img = tex.get_image()
				if img != null and img.is_compressed():
					img.decompress()
				_img_cache[tex.get_rid()] = img
			if img != null:
				var r: Rect2 = sp[1]
				var acc := 0.0
				var n := 0
				var all := 0.0
				var na := 0
				for y in range(int(r.position.y), int(r.end.y)):
					for x in range(int(r.position.x), int(r.end.x)):
						var c: Color = img.get_pixel(x, y)
						if c.a <= 0.5:
							continue
						var l := c.get_luminance()
						all += l
						na += 1
						if paintable(c):
							acc += l
							n += 1
				if n > 0:
					out = acc / n
				elif na > 0:
					out = all / na
	_mean_cache[id_] = out
	return out


## A tile's sprite as a small picture for a menu (its background under
## it), `size` pixels square; null if the tileset doesn't draw it.
func icon(id_: String, size: int = 16) -> Texture2D:
	var key := "%s@%d" % [id_, size]
	if _icon_cache.has(key):
		return _icon_cache[key]
	var out: Texture2D = null
	var rid := resolve(id_, false)
	if rid != "" and not ascii:
		var def: Dictionary = tiles[rid]
		var img: Image = null
		for lst in [def.bg, def.fg]:
			var rots: Array = _pick(lst, 0) if not lst.is_empty() else []
			var sp = _sprite(rots[0]) if not rots.is_empty() else null
			if sp == null:
				continue
			var tex: Texture2D = sp[0]
			var sheet: Image = _img_cache.get(tex.get_rid())
			if sheet == null:
				sheet = tex.get_image()
				if sheet != null and sheet.is_compressed():
					sheet.decompress()
				_img_cache[tex.get_rid()] = sheet
			if sheet == null:
				continue
			var part := sheet.get_region(Rect2i(sp[1]))
			part.convert(Image.FORMAT_RGBA8)
			if img == null:
				img = part
			elif part.get_size() == img.get_size():
				img.blend_rect(part, Rect2i(Vector2i.ZERO, part.get_size()), Vector2i.ZERO)
		if img != null:
			img.resize(size, size, Image.INTERPOLATE_NEAREST if img.get_width() <= size * 2 else Image.INTERPOLATE_BILINEAR)
			out = ImageTexture.create_from_image(img)
	_icon_cache[key] = out
	return out


var _icon_cache := {}


## Whether paint covers this pixel of a vehicle sprite (the shader's test):
## not the dark outline, the blue of glass or a lamp's bright colour.
static func paintable(c: Color) -> bool:
	var l := c.get_luminance()
	if l < 0.1:
		return false
	var glass: bool = c.s > 0.24 and c.h > 0.5 and c.h < 0.62
	var lamp: bool = c.s > 0.6 and c.v > 0.5
	return not glass and not lamp


var _img_cache := {}


## The sprite with its black pixels made transparent (its own small texture).
func _sprite_keyed(idx: int) -> Variant:
	if _keyed_cache.has(idx):
		return _keyed_cache[idx]
	var sp = _sprite(idx)
	if sp == null:
		_keyed_cache[idx] = null
		return null
	var img: Image = (sp[0] as Texture2D).get_image()
	if img == null:
		_keyed_cache[idx] = sp
		return sp
	if img.is_compressed():
		img.decompress()
	var r: Rect2 = sp[1]
	var sub: Image = img.get_region(Rect2i(r))
	sub.convert(Image.FORMAT_RGBA8)
	for y in sub.get_height():
		for x in sub.get_width():
			var c: Color = sub.get_pixel(x, y)
			if c.r + c.g + c.b < 0.06:
				sub.set_pixel(x, y, Color(0, 0, 0, 0))
	var out := [ImageTexture.create_from_image(sub), Rect2(Vector2.ZERO, r.size), sp[2]]
	_keyed_cache[idx] = out
	return out


## CBN's get_rotation_and_subtile. mask bits: south=1, east=2, west=4, north=8.
static func subtile_for(mask: int) -> Array:
	match mask:
		0: return ["unconnected", 0]
		15: return ["center", 0]
		8: return ["end_piece", 2]
		4: return ["end_piece", 3]
		2: return ["end_piece", 1]
		1: return ["end_piece", 0]
		9: return ["edge", 0]
		6: return ["edge", 1]
		12: return ["corner", 2]
		10: return ["corner", 1]
		3: return ["corner", 0]
		5: return ["corner", 3]
		14: return ["t_connection", 2]
		11: return ["t_connection", 1]
		7: return ["t_connection", 0]
		13: return ["t_connection", 3]
	return ["unconnected", 0]


func _pick(variants: Array, seed: int, animated: bool = false) -> Array:
	if variants.is_empty():
		return []
	if variants.size() == 1:
		return variants[0].s
	var total := 0.0
	for v in variants:
		total += v.w
	var h := float(abs(hash(seed)) % 10007) / 10007.0 * total
	if animated:
		# the frame for now; tiles start at different points of it, so
		# a lake doesn't ripple all at once
		h = fposmod(float(anim_frame()) + h, total) + 0.001
	for v in variants:
		h -= v.w
		if h <= 0.0:
			return v.s
	return variants[0].s


## Draws tile `id` with its top-left at `pos` (world pixels).
## Returns false if the tileset has nothing for this id.
## (keyed: black made see-through, for a sprite drawn over another one in a
## tileset whose sprites are filled with black)
func draw(ci: CanvasItem, id_: String, pos: Vector2, mask: int = -1, seed: int = 0,
		modulate: Color = Color.WHITE, rot_override: int = -1, no_bg: bool = false, keyed: bool = false, multi_angle: float = 0.0, multi_rot: int = -1) -> bool:
	var rid := resolve(id_)
	if rid == "":
		return false
	var def: Dictionary = tiles[rid]
	var fg: Array = def.fg
	var bg: Array = def.bg
	var rot := 0
	var rotates: bool = def.rotates
	if def.multitile and mask >= 0:
		var st := subtile_for(mask)
		if def.sub.has(st[0]):
			var sd: Dictionary = def.sub[st[0]]
			fg = sd.fg
			if not sd.bg.is_empty():
				bg = sd.bg
			rotates = sd.rotates or def.rotates
		rot = st[1]
	if rot_override >= 0:
		rot = rot_override
		rotates = true
	if not bg.is_empty() and (not no_bg or fg.is_empty()):
		_draw_sprite(ci, _pick(bg, seed, def.animated), pos, rot, rotates, modulate, keyed, multi_angle, multi_rot)
	if not fg.is_empty():
		_draw_sprite(ci, _pick(fg, seed + 17, def.animated), pos, rot, rotates, modulate, keyed, multi_angle, multi_rot)
	return true


## A map tile's draws as data, so the map can draw them grouped
## by texture (each switch of sheet is a draw call: Undead People has 50
## sheets, and drawing tile by tile made thousands a frame). Appends
## [texture, rect, source rect, transpose, fits, angle] for the background
## and foreground layers; fits: inside the tile (can be drawn in any order
## with others that do). Quarter turns become a transpose and a flip rather
## than a transform (which breaks batching). False if nothing to draw.
func ops(id_: String, pos: Vector2, mask: int, seed: int, out_bg: Array, out_fg: Array) -> bool:
	var rid := resolve(id_)
	if rid == "":
		return false
	var def: Dictionary = tiles[rid]
	var fg: Array = def.fg
	var bg: Array = def.bg
	var rot := 0
	var rotates: bool = def.rotates
	if def.multitile and mask >= 0:
		var st := subtile_for(mask)
		if def.sub.has(st[0]):
			var sd: Dictionary = def.sub[st[0]]
			fg = sd.fg
			if not sd.bg.is_empty():
				bg = sd.bg
			rotates = sd.rotates or def.rotates
		rot = st[1]
	if not bg.is_empty():
		_op(_pick(bg, seed, def.animated), pos, rot, rotates, out_bg)
	if not fg.is_empty():
		_op(_pick(fg, seed + 17, def.animated), pos, rot, rotates, out_fg)
	return true


func _op(rots: Array, pos: Vector2, rot: int, rotates: bool, out: Array) -> void:
	if rots.is_empty():
		return
	var idx: int
	var q := 0
	if rots.size() > 1:
		idx = rots[rot % rots.size()]
	else:
		idx = rots[0]
		if rotates and rot != 0:
			q = rot % 4
	var sp = _sprite(idx)
	if sp == null:
		return
	var rect: Rect2 = sp[1]
	var off: Vector2 = sp[2] * pixelscale
	var size := rect.size * pixelscale
	var dst := Rect2(pos + off, size)
	var fits: bool = off.x >= -0.01 and off.y >= -0.01 and off.x + size.x <= T + 0.01 and off.y + size.y <= T + 0.01
	if q == 0:
		out.append([sp[0], dst, rect, false, fits, 0.0, pos])
		return
	if absf(size.x - size.y) < 0.01 and fits:
		# a square sprite turned a quarter, half or three quarters round
		# (a negative size flips it in place; checked against the transform
		# pixel for pixel in r42test)
		match q:
			2:   # half a turn: flipped both ways
				out.append([sp[0], Rect2(dst.position, -dst.size), rect, false, true, 0.0, pos])
			3:   # +90° (clockwise): transposed, flipped across
				out.append([sp[0], Rect2(dst.position, Vector2(-dst.size.x, dst.size.y)), rect, true, true, 0.0, pos])
			_:   # -90°: transposed, flipped down
				out.append([sp[0], Rect2(dst.position, Vector2(dst.size.x, -dst.size.y)), rect, true, true, 0.0, pos])
		return
	out.append([sp[0], dst, rect, false, false, [0.0, -PI / 2.0, PI, PI / 2.0][q], pos])


## Draws an op from ops() (the turned ones with a transform).
func draw_op(ci: CanvasItem, op: Array) -> void:
	if float(op[5]) == 0.0:
		ci.draw_texture_rect_region(op[0], op[1], op[2], Color.WHITE, op[3])
		return
	var r: Rect2 = op[1]
	# (around the tile's centre, as _draw_sprite does)
	var center: Vector2 = op[6] + Vector2(T, T) * 0.5
	ci.draw_set_transform(center, float(op[5]), Vector2.ONE)
	ci.draw_texture_rect_region(op[0], Rect2(r.position - center, r.size), op[2])
	ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## (multi_angle: a sprite picked from a per-direction list is turned by
## this much; vehicles, whose node turns with them, use it to keep it upright)
func _draw_sprite(ci: CanvasItem, rots: Array, pos: Vector2, rot: int, rotates: bool, modulate: Color, keyed: bool = false, multi_angle: float = 0.0, multi_rot: int = -1) -> void:
	if rots.is_empty():
		return
	var idx: int
	var angle := 0.0
	if rots.size() > 1:
		# a sprite per direction: the one for multi_rot (a vehicle's
		# heading) if given, turned by multi_angle
		idx = rots[(multi_rot if multi_rot >= 0 else rot) % rots.size()]
		angle = multi_angle
	else:
		idx = rots[0]
		if rotates and rot != 0:
			angle = [0.0, -PI / 2.0, PI, PI / 2.0][rot % 4]
	var sp = _sprite_keyed(idx) if keyed else _sprite(idx)
	if sp == null:
		return
	var rect: Rect2 = sp[1]
	var off: Vector2 = sp[2] * pixelscale
	var size := rect.size * pixelscale
	if angle == 0.0:
		ci.draw_texture_rect_region(sp[0], Rect2(pos + off, size), rect, modulate)
	else:
		var center := pos + Vector2(T, T) * 0.5
		ci.draw_set_transform(center, angle, Vector2.ONE)
		ci.draw_texture_rect_region(sp[0], Rect2(-Vector2(T, T) * 0.5 + off, size), rect, modulate)
		ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## Draws a sprite centred on `center` with a transform (used for actors:
## bobbing, mirroring, and the 90° fall when a zombie dies; and the
## effects: an animated one shows its frame for now).
## size: bigger or smaller than a tile (a Large or Tiny mutant), feet where they were.
func draw_actor(ci: CanvasItem, id_: String, center: Vector2, angle: float, flip: bool, modulate: Color = Color.WHITE, size: float = 1.0) -> bool:
	var rid := resolve(id_)
	if rid == "":
		return false
	var def: Dictionary = tiles[rid]
	var sc := Vector2((-1 if flip else 1) * size, size)
	if size != 1.0:
		center.y -= (size - 1.0) * T * 0.5
	ci.draw_set_transform(center, angle, sc)
	for layer in [def.bg, def.fg]:
		var rots := _pick(layer, 0, def.animated)
		if rots.is_empty():
			continue
		var sp = _sprite(rots[0])
		if sp == null:
			continue
		var rect: Rect2 = sp[1]
		var off: Vector2 = sp[2] * pixelscale
		ci.draw_texture_rect_region(sp[0], Rect2(-Vector2(T, T) * 0.5 + off, rect.size * pixelscale), rect, modulate)
	ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	return true


## Where an actor's sprite actually has pixels, relative to the centre it's
## drawn at (draw_actor): a tall sprite (Ultimate Cataclysm's people, if a player installs it, are two tiles high)
## reaches well above its tile. Empty Rect2 if there's no sprite.
func actor_bounds(id_: String) -> Rect2:
	var rid := resolve(id_)
	if rid == "":
		return Rect2()
	var out := Rect2()
	var def: Dictionary = tiles[rid]
	for layer in [def.bg, def.fg]:
		var rots := _pick(layer, 0)
		if rots.is_empty():
			continue
		var r := _sprite_used(int(rots[0]))
		if r.size == Vector2.ZERO:
			continue
		out = r if out.size == Vector2.ZERO else out.merge(r)
	return out


var _used_cache := {}   # sprite number -> its opaque pixels' rect, placed as draw_actor draws it
var _sheet_images := {}


func _sprite_used(idx: int) -> Rect2:
	if _used_cache.has(idx):
		return _used_cache[idx]
	var r := Rect2()
	var sp = _sprite(idx)
	if sp != null:
		var rect: Rect2 = sp[1]
		var off: Vector2 = sp[2] * pixelscale
		var used := Rect2i(Vector2i.ZERO, Vector2i(rect.size))
		var tex: Texture2D = sp[0]
		if not _sheet_images.has(tex):
			_sheet_images[tex] = tex.get_image()
		var img: Image = _sheet_images[tex]
		if img != null:
			if img.is_compressed():
				img = img.duplicate()
				img.decompress()
				_sheet_images[tex] = img
			used = img.get_region(Rect2i(rect)).get_used_rect()
		r = Rect2(-Vector2(T, T) * 0.5 + off + Vector2(used.position) * pixelscale, Vector2(used.size) * pixelscale)
	_used_cache[idx] = r
	return r


# ASCII fallback (CBN draws the symbol when a tileset has no sprite).
const COLORS := {
	"black": Color(0.1, 0.1, 0.1), "white": Color(1, 1, 1), "light_gray": Color(0.75, 0.75, 0.75),
	"dark_gray": Color(0.45, 0.45, 0.45), "red": Color(0.8, 0.15, 0.15), "light_red": Color(1, 0.45, 0.45),
	"green": Color(0.15, 0.65, 0.15), "light_green": Color(0.45, 1, 0.45), "blue": Color(0.2, 0.3, 0.85),
	"light_blue": Color(0.45, 0.6, 1), "cyan": Color(0.1, 0.7, 0.75), "light_cyan": Color(0.5, 1, 1),
	"magenta": Color(0.7, 0.2, 0.7), "pink": Color(1, 0.5, 0.9), "brown": Color(0.6, 0.4, 0.15),
	"yellow": Color(1, 0.95, 0.3),
}

static func color_of(name: String) -> Color:
	var n := name.replace("c_", "").replace("i_", "").replace("h_", "")
	for k in COLORS:
		if n == k:
			return COLORS[k]
	for k in COLORS:
		if n.ends_with(k):
			return COLORS[k]
	return COLORS.light_gray


const LINES := {"LINE_XOXO": "│", "LINE_OXOX": "─", "LINE_XXOO": "└", "LINE_OXXO": "┌", "LINE_OOXX": "┐", "LINE_XOOX": "┘",
	"LINE_XXXO": "├", "LINE_XXOX": "┴", "LINE_XOXX": "┤", "LINE_OXXX": "┬", "LINE_XXXX": "┼"}


func draw_ascii(ci: CanvasItem, id_: String, pos: Vector2, bg: bool = false, modulate: Color = Color.WHITE, sym_override: String = "") -> void:
	var sc := Content.symbol_color(id_)
	var sym: String = sc[0] if sym_override == "" else sym_override
	if sym.begins_with("LINE_"):
		sym = LINES.get(sym, "#")
	var font: Font = ascii_font if ascii_font != null else ThemeDB.fallback_font
	var fs := int(T * 0.95)
	if bg:
		ci.draw_rect(Rect2(pos, Vector2(T, T)), Color(0.02, 0.02, 0.02))
	var col := color_of(sc[1]) * modulate
	var w := font.get_string_size(sym.substr(0, 1), HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	ci.draw_string(font, pos + Vector2((T - w) * 0.5, T * 0.8), sym.substr(0, 1), HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)
