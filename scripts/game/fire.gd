## Fire, fuel and heat.
##
## A fire is an `fd_fire` field. In a FIRE_CONTAINER (fireplace, wood stove,
## brazier, fire barrel, fire ring...) it stays put and burns fuel items on
## its tile; elsewhere it eats whatever is flammable on its tile and spreads
## to flammable neighbours (FLAMMABLE / FLAMMABLE_ASH / FLAMMABLE_HARD), and
## rain puts it out. Fuel time comes from the item's weight and its material's
## CBN burn data. A lit fire near a workbench counts as the CBN `fire` tool,
## which is what cooking (`surface_heat`) needs, and it warms the area.
extends RefCounted

const ID := "fd_fire"

## Game seconds of burning per gram, by material (CBN materials with burn_data).
const BURN_S_PER_G := {"wood": 2.5, "paper": 0.6, "cardboard": 0.8, "cotton": 0.8, "wool": 0.8, "leather": 1.0,
	"plastic": 1.0, "rubber": 1.2, "coal": 6.0, "charcoal": 5.0, "bone": 0.5, "veggy": 0.3, "dry_plant": 0.5, "nomex": 0.0}


static func cfg() -> Dictionary:
	return Content.balance().get("fire", {})


## Game seconds this item burns for (0 = not fuel).
static func fuel_s(id: String) -> float:
	var o := Content.item(id)
	var k := 0.0
	for m in Content.as_array(o.get("material", [])):
		var mid := str(m.get("type", "")) if typeof(m) == TYPE_DICTIONARY else str(m)
		k = max(k, float(BURN_S_PER_G.get(mid, 0.0)))
	return k * Content.item_weight_g(id)


## Items survivors may burn (o6_balance.fire.fuel_items), best first.
static func fuel_items() -> Array:
	return cfg().get("fuel_items", ["log", "firewood", "2x4", "stick_long", "stick", "splinter", "charcoal", "coal_lump", "paper", "cardboard"])


static func is_hearth(map, c: Vector2i) -> bool:
	if not map.has_furn(c):
		return false
	var f: Dictionary = map.fi(c)
	if not f.flags.has("FIRE_CONTAINER") or f.flags.has("SEALED"):
		return false
	for p in f.pseudo:
		if str(p) in ["fake_oven", "char_kiln", "arcfurnace"]:
			return false   # ovens and kilns work differently
	return true


static func burning(world, c: Vector2i) -> bool:
	return world.fields.has(c, ID)


static func has_firestarter(s) -> bool:
	for it in s.inventory:
		if _starter(it.id):
			return true
	return false


static func _starter(id: String) -> bool:
	var ua = Content.item(id).get("use_action", null)
	for a in (ua if typeof(ua) == TYPE_ARRAY else [ua]):
		if typeof(a) == TYPE_DICTIONARY and str(a.get("type", "")) == "firestarter":
			return true
		if typeof(a) == TYPE_STRING and str(a) == "FIRESTARTER":
			return true
	return false


## A firestarter lying in the base.
static func firestarter_in_base(world) -> Vector2i:
	for i in world.map.items:
		for it in world.map.items[i]:
			if _starter(it.id):
				return world.map.cell_of_idx(i)
	return Vector2i(-1, -1)


## Lights a fire on a tile (needs fuel there, or something flammable).
static func ignite(world, c: Vector2i, intensity: int = 1) -> bool:
	var map = world.map
	if not _fuel_here(map, c) and not flammable(map, c):
		return false
	world.fields.add(c, ID, intensity, 30.0)
	var e: Dictionary = world.fields.cells[map.idx(c)][ID]
	e["fuel"] = 0.0
	e["contained"] = is_hearth(map, c)
	world.lighting.mark_dirty()
	return true


static func extinguish(world, c: Vector2i) -> void:
	world.fields.remove(c, ID)
	world.lighting.mark_dirty()


static func flammable(map, c: Vector2i) -> bool:
	for f in map.ti(c).flags:
		if str(f).begins_with("FLAMMABLE"):
			return true
	if map.has_furn(c):
		for f in map.fi(c).flags:
			if str(f).begins_with("FLAMMABLE"):
				return true
	return false


static func _fuel_here(map, c: Vector2i) -> bool:
	for it in map.items_at(c):
		if fuel_s(it.id) > 0.0:
			return true
	return false


## Called by Fields for each fire every half second (step = seconds of action).
static func tick(world, c: Vector2i, e: Dictionary, step: float) -> void:
	var map = world.map
	var game_s: float = step * Game.clock_scale
	e.t = 30.0   # fire lives on fuel, not on a timer
	if not e.has("fuel"):
		e["fuel"] = 0.0
		e["contained"] = is_hearth(map, c)
	e.fuel = float(e.fuel) - game_s
	if e.fuel <= 0.0:
		# eat the next fuel item on the tile (smallest first, so logs last)
		var best := ""
		var bs := INF
		for it in map.items_at(c):
			var f := fuel_s(it.id)
			if f > 0.0 and f < bs:
				bs = f
				best = it.id
		if best != "":
			map.take(c, best, 1)
			e.fuel = float(e.fuel) + bs
			e.i = clampi(2 if bs > 3000.0 else 1, 1, 2 if e.contained else 3)
		elif not e.contained and flammable(map, c):
			e["burn"] = float(e.get("burn", 0.0)) + step
			e.i = 3
			e.fuel = 60.0
			if e.burn > float(cfg().get("burn_down_s", 40.0)):
				var name: String = map.fi(c).name if map.has_furn(c) else map.ti(c).name
				load("res://scripts/game/construction.gd").bash_result(world, c, world.rng)
				world.on_tile_rebuilt(c)
				e.burn = 0.0
				Game.note("other", Lang.t("The %s burns down.") % name, Color(1, 0.55, 0.3), c)
		else:
			e.t = 0.0   # out of fuel: the field fades
			e.i = 1
			world.lighting.mark_dirty()
			return
	if e.contained:
		return
	# open fires: rain, smoke and spreading
	if world.env.raining() and not load("res://scripts/game/needs.gd").is_indoors(world, c) and randf() < 0.08 * step:
		e.t = 0.0
		return
	if randf() < 0.2 * step:
		world.fields.add(c + Vector2i(randi_range(-1, 1), randi_range(-1, 1)), "fd_smoke", 1)
	if randf() < float(cfg().get("spread_chance", 0.06)) * int(e.i) * step:
		var n: Vector2i = c + [Vector2i(0, 1), Vector2i(1, 0), Vector2i(0, -1), Vector2i(-1, 0)][randi() % 4]
		if map.in_bounds(n) and not world.fields.has(n, ID) and (flammable(map, n) or _fuel_here(map, n)):
			ignite(world, n, 1)
			if world.mode == "base" and Game.time - float(world.get_meta("fire_alert_t", -1e9)) > 600.0:
				world.set_meta("fire_alert_t", Game.time)
				Game.alert("fire", Lang.t("A fire is spreading!"), Color(1, 0.5, 0.2), n)


## Warmth from nearby fires (°C added to "feels like").
static func heat_at(world, c: Vector2i) -> float:
	var h := 0.0
	for k in world.fields.cells:
		var f: Dictionary = world.fields.cells[k]
		if not f.has(ID):
			continue
		var fc: Vector2i = world.map.cell_of_idx(k)
		var d := Vector2(fc - c).length()
		if d <= 6.0:
			h += int(f[ID].i) * 6.0 / (1.0 + d)
	return min(h, float(cfg().get("max_heat", 20.0)))


## Fires near a workbench count as the CBN "fire" tool (cooking etc.).
static func fire_near(world, c: Vector2i, r: int) -> bool:
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			if world.fields.has(c + Vector2i(dx, dy), ID):
				return true
	return false
