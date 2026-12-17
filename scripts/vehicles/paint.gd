## Painting vehicles, as CBN does it (iuse_paint_stuff).
##
## In CBN a spray can holds paint of one colour, a random one of CBN's
## named colours (named_colors.json: RAL Classic and a few of its own), set
## when the can turns up. Painting a vehicle colours each part you see on a
## tile (and the roof over it, if you paint the roof) for one charge a part;
## a paint chipper strips paint for nothing; the Prototype CMHP-9000 sprays
## any colour off a battery. The renderer then paints the part's sprite
## with a shader (Vehicle.TINT_SHADER): the sprite's own light and shade
## become shades of the paint, its outline, glass and lamps are left as
## they are, so it works with any tileset: no tileset ships coloured
## vehicle sprites, Undead People included. The base game has a few of
## CBN's named colours of its own (base/named_colors.json).
##
## Here a part's paint is part["tint"] (a Color); "Paint…" on the Vehicles
## screen paints the outside of the vehicle (glass, wheels and seats are
## left alone) in one colour.
extends RefCounted


const CAN := "spray_can"
const SUPER_CAN := "super_spray_can"
const CHIPPER := "chipper"
const STRIP := Color(0, 0, 0, 0)    # (a chipper's "colour": CBN's empty RGBColor)

static var _named: Array = []
static var _by_html := {}


## [[name, Color], …] sorted by name.
static func named() -> Array:
	if _named.is_empty():
		for k in Content.named_colors:
			var o: Dictionary = Content.named_colors[k]
			var hx := str(o.get("value", ""))
			if hx.is_valid_html_color():
				_named.append([str(o.get("name", k)), Color.html(hx)])
		_named.sort_custom(func(a, b): return a[0] < b[0])
		for e in _named:
			_by_html[e[1].to_html(false)] = e[0]
	return _named


## CBN's friendly_name: the named colour, or the nearest one "(Off-Brand)".
static func color_name(c) -> String:
	if c == null:
		return "unpainted"
	var col: Color = c
	if col.a == 0.0:
		return "unpainted"
	if named().is_empty():
		return Lang.t("grey")
	var h := col.to_html(false)
	if _by_html.has(h):
		return _by_html[h]
	var best := ""
	var bd := INF
	for e in _named:
		var o: Color = e[1]
		var rm := (col.r + o.r) * 0.5
		var d := (2.0 + rm) * pow(col.r - o.r, 2) + 4.0 * pow(col.g - o.g, 2) + (3.0 - rm) * pow(col.b - o.b, 2)
		if d < bd:
			bd = d
			best = e[0]
	return Lang.t("%s (Off-Brand)") % best


## A named colour from a number (spawned vehicles: from their uid, so it
## doesn't use the world's dice).
static func named_from(n: int) -> Color:
	var nl := named()
	if nl.is_empty():
		return Color(0.6, 0.6, 0.6)
	return nl[absi(hash(n)) % nl.size()][1]


# ------------------------------------------------------------- the tools

static func is_painter(id: String) -> bool:
	return id in [CAN, SUPER_CAN, CHIPPER]


## The paint in a spray can (CBN: picked at random when it first turns up,
## kept on the can); a chipper's is "none" (it strips).
static func can_color(it: Dictionary) -> Color:
	var id := str(it.get("id", ""))
	if id == CHIPPER:
		return STRIP
	var nl := named()
	if not it.has("paint") or (str(it.paint) == "808080" and not nl.is_empty()):
		# (grey: from a game without any named colours loaded)
		it["paint"] = (nl[randi() % nl.size()][1] as Color).to_html(false) if not nl.is_empty() else "808080"
	return Color.html(str(it.paint))


## Charges it has for painting (a chipper costs nothing: lots).
static func charges(it: Dictionary) -> int:
	if str(it.get("id", "")) == CHIPPER:
		return 1 << 20
	return int(it.get("loaded", 0))


## Can it spray this colour? (the CMHP-9000 swaps to any colour)
static func sprays(it: Dictionary, col: Color) -> bool:
	match str(it.get("id", "")):
		CHIPPER:
			return col.a == 0.0
		SUPER_CAN:
			return col.a > 0.0
		CAN:
			return col.a > 0.0 and can_color(it).is_equal_approx(col)
	return false


# ------------------------------------------------------------- the vehicle

## A part's paint, or null.
static func tint_of(p: Dictionary):
	var t = p.get("tint")
	if t == null or typeof(t) != TYPE_COLOR or (t as Color).a == 0.0:
		return null
	return t


## What paint goes on: the part you see on each tile (the outside of the
## vehicle: no glass, wheels or seats) and the roof over it; on a vehicle
## that's only a basket or a rack (a shopping cart), that.
static func targets(vh) -> Array:
	var out: Array = []
	for m in vh.mounts():
		var p = vh.top_part(m)
		if p != null and vh.is_body(str(p.id)):
			out.append(p)
		var rp = vh._roof_part(m)
		if rp != null and rp != p and vh.is_body(str(rp.id)):
			out.append(rp)
	if out.is_empty():
		# nothing but a basket or a rack on wheels (a shopping cart): that's
		# what there is to paint
		for m in vh.mounts():
			var p = vh.top_part(m)
			if p != null and _bare_body(str(p.id)):
				out.append(p)
	return out


static func _bare_body(pid: String) -> bool:
	for w in ["window", "windshield", "glass", "curtain", "seat", "wheel", "controls"]:
		if pid.contains(w):
			return false
	return true


## Charges a paint job in this colour takes (CBN: one a part; nothing for
## what's that colour already).
static func cost(vh, col: Color) -> int:
	var n := 0
	for p in targets(vh):
		if not _same(p, col):
			n += 1
	return n if col.a > 0.0 else 0


static func _same(p: Dictionary, col: Color) -> bool:
	var t = tint_of(p)
	if col.a == 0.0:
		return t == null
	return t != null and (t as Color).is_equal_approx(col)


## Paints up to `budget` parts; returns how many.
static func apply(vh, col: Color, budget: int) -> int:
	var n := 0
	for p in targets(vh):
		if _same(p, col):
			continue
		if col.a > 0.0 and n >= budget:
			break
		if col.a == 0.0:
			p.erase("tint")
		else:
			p["tint"] = col
		n += 1
	vh.queue_redraw()
	return n


## A found vehicle's paint job (they come in all colours): the
## outside in one named colour, one in four as plain as it left the factory.
static func spawn_paint(vh) -> void:
	if absi(hash(vh.uid)) % 4 == 0:
		return
	var col := named_from(vh.uid)
	for p in targets(vh):
		p["tint"] = col


## Its colour, for the screens: the most common paint on it.
static func main_color(vh):
	var cnt := {}
	for p in targets(vh):
		var t = tint_of(p)
		var k: String = (t as Color).to_html(false) if t != null else ""
		cnt[k] = int(cnt.get(k, 0)) + 1
	var best := ""
	var bn := -1
	for k in cnt:
		if cnt[k] > bn:
			bn = cnt[k]
			best = k
	if best == "":
		return null
	return Color.html(best)


# ------------------------------------------------------------- what's around

## Paint on hand: [{"color": Color, "charges": n, "any": bool (CMHP-9000)}]
## from storage and the free survivors' pockets.
static func supplies(world) -> Array:
	var acc := {"by": {}, "any": 0, "strip": false}   # (lambdas capture locals by value)
	var add := func(it):
		var id := str(it.get("id", ""))
		if not is_painter(id):
			return
		if id == CHIPPER:
			acc.strip = true
		elif id == SUPER_CAN:
			acc.any += charges(it)
		elif charges(it) > 0:
			var h := can_color(it).to_html(false)
			acc.by[h] = int(acc.by.get(h, 0)) + charges(it)
	for id in [CAN, SUPER_CAN, CHIPPER]:
		for e in world.map.find_item(id):
			for it in world.map.items.get(world.map.idx(e[0]), []):
				add.call(it)
	for s in world.survivors:
		if s.alive and not s.hostile and not s.get("on_expedition"):
			for it in s.inventory:
				add.call(it)
	var out: Array = []
	for h in acc.by:
		out.append({"color": Color.html(h), "charges": acc.by[h], "any": false})
	out.sort_custom(func(a, b): return color_name(a.color) < color_name(b.color))
	if acc.any > 0:
		out.append({"color": null, "charges": acc.any, "any": true})
	if acc.strip:
		out.append({"color": STRIP, "charges": 1 << 20, "any": false})
	return out


## Paint a survivor carries for this colour (charges).
static func carried(s, col: Color) -> int:
	var n := 0
	for it in s.inventory:
		if sprays(it, col):
			n += charges(it)
	return n


## Use `n` charges of this colour from what they carry.
static func use_carried(s, col: Color, n: int) -> bool:
	if col.a == 0.0:
		return carried(s, col) > 0
	if carried(s, col) < n:
		return false
	for it in s.inventory:
		if n <= 0:
			break
		if sprays(it, col):
			var take := mini(n, int(it.get("loaded", 0)))
			it["loaded"] = int(it.get("loaded", 0)) - take
			n -= take
	return true
