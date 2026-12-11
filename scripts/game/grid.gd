## The power grid, after CBN's electric grid ("active" furniture). In CBN a
## grid is the furniture of the overmap tiles wired together; here every map
## (the base, each raid site) is one grid over the whole map.
##
##   battery          stores up to max_stored kJ (1 battery charge = 1 kJ)
##   solar            makes `power` W in full sun (outdoors)
##   steady_consumer  uses `power` kJ every `consume_every` (negative: makes
##                    it: turbines, water wheels, the plutonium generator);
##                    when the grid can't pay, it turns into its `transform`
##                    (the fridge shuts down)
##   charge_watcher   turns into its `transform` (switches on) once the grid
##                    holds at least min_power kJ
##   charger          charges rechargeable cells and tools on its tile at
##                    `power` W
##   vehicle_connector a vehicle linked to it with a jumper cable joins the
##                    grid: its batteries are part of the grid's storage (a
##                    generator vehicle feeds it)
##
## Grid tools (USES_GRID_POWER) and the grid's appliances draw on `stored`.
extends RefCounted

const VSys = preload("res://scripts/vehicles/vehicle_systems.gd")

var world
var stored := 0.0             # kJ in the grid's own batteries
var last_t := -1.0
var made_w := 0.0             # last update: what was made and used (W)
var used_w := 0.0
var links := {}               # vehicle uid -> {"conn": Vector2i, "cable": item id}
var batteries: Array = []     # [cell, max_stored]
var solars: Array = []        # [cell, W]
var steadies: Array = []      # [cell, kJ, every s, transform, msg]
var watchers: Array = []      # [cell, min kJ, transform, msg]
var chargers: Array = []      # [cell, W]
var connectors: Array = []    # cells
var heaters: Array = []       # [cell, intensity]: space heaters (+), air conditioners (-)
var _ver := -1
var _scan_t := -1e9

static var _active := {}      # furniture index -> its "active" data
static var _active_n := -1


func _init(w) -> void:
	world = w


static func cfg() -> Dictionary:
	return Content.balance().get("power", {})


static func _tables() -> void:
	if _active_n == Content.furn_list.size():
		return
	_active.clear()
	_heat.clear()
	_active_n = Content.furn_list.size()
	for i in Content.furn_list.size():
		var a = Content.furniture.get(Content.furn_list[i], {}).get("active", null)
		if typeof(a) == TYPE_ARRAY and a.size() >= 1 and a[0] != null:
			_active[i] = a
		var hv: float = _emit_heat(Content.furn_list[i])
		if hv != 0.0:
			_heat[i] = hv


static var _heat := {}   # furniture index -> heat it gives off


## The "active" data of the furniture with this id ([] if none).
static func active_of(fid: String) -> Array:
	_tables()
	var i: int = Content.fidx(fid)
	return _active.get(i, [])


func capacity() -> float:
	var c := 0.0
	for b in batteries:
		c += float(b[1])
	return c


## Everything the grid can draw on: its batteries and linked vehicles'.
func total() -> float:
	var t := stored
	for vh in linked_vehicles():
		t += VSys.battery_left(vh)
	return t


func total_capacity() -> float:
	var t := capacity()
	for vh in linked_vehicles():
		t += VSys.battery_cap(vh)
	return t


## Vehicles on the grid: cabled to a connector, or to a vehicle that is (a chain).
func linked_vehicles() -> Array:
	var out: Array = []
	for g in _groups():
		if g.grid:
			for uid in g.uids:
				var v = _veh(int(uid))
				if v != null:
					out.append(v)
	return out


func has_grid() -> bool:
	return not (batteries.is_empty() and solars.is_empty() and steadies.is_empty() and watchers.is_empty() and chargers.is_empty() and connectors.is_empty())


## Add (or take, negative) kJ: the grid's batteries first, then linked
## vehicles'. Returns what couldn't be put in or taken out.
func mod(kj: float) -> float:
	if kj > 0.0:
		var room: float = capacity() - stored
		var put: float = minf(room, kj)
		stored += put
		kj -= put
		for vh in linked_vehicles():
			if kj <= 0.0:
				break
			kj = VSys.charge(vh, kj)
		return kj
	var want: float = -kj
	var take: float = minf(stored, want)
	stored -= take
	want -= take
	for vh in linked_vehicles():
		if want <= 0.0:
			break
		want = VSys.drain(vh, want)
	return -want


## Into the grid's own batteries only (a plugged-in vehicle's surplus).
## Returns what didn't fit.
func store(kj: float) -> float:
	var put: float = minf(maxf(0.0, capacity() - stored), kj)
	stored += put
	return kj - put


## Use n kJ if the grid has them (a grid tool's charges).
func draw(n: float) -> bool:
	if total() < n:
		return false
	mod(-n)
	return true


# ---------------------------------------------------------------- scanning

func scan() -> void:
	_tables()
	batteries.clear()
	solars.clear()
	steadies.clear()
	watchers.clear()
	chargers.clear()
	connectors.clear()
	heaters.clear()
	var map = world.map
	var f: PackedInt32Array = map.furn
	# (the engine's own search for each kind that matters: a big raid map has
	# a million tiles, and this runs again whenever furniture changes)
	for k in _active:
		var i: int = f.find(k)
		while i >= 0:
			_add(map.cell_of_idx(i), _active[k])
			i = f.find(k, i + 1)
	for k in _heat:
		var i2: int = f.find(k)
		while i2 >= 0:
			heaters.append([map.cell_of_idx(i2), float(_heat[k])])
			i2 = f.find(k, i2 + 1)
	stored = minf(stored, capacity())
	_ver = map.furn_ver
	map.furn_dirty.clear()


func _add(c: Vector2i, a: Array) -> void:
	var d: Dictionary = a[1] if a.size() > 1 and typeof(a[1]) == TYPE_DICTIONARY else {}
	var trn: Dictionary = d.get("transform", {}) if typeof(d.get("transform", {})) == TYPE_DICTIONARY else {}
	match str(a[0]):
		"battery":
			batteries.append([c, float(d.get("max_stored", 0))])
		"solar":
			solars.append([c, float(d.get("power", 0))])
		"steady_consumer":
			steadies.append([c, float(d.get("power", 0)), maxf(1.0, _secs(d.get("consume_every", "1 s"))), str(trn.get("id", "")), str(trn.get("msg", ""))])
		"charge_watcher":
			watchers.append([c, float(d.get("min_power", 0)), str(trn.get("id", "")), str(trn.get("msg", ""))])
		"charger":
			chargers.append([c, float(d.get("power", 0))])
		"vehicle_connector":
			connectors.append(c)


## CBN emissions: hot air (heaters) warms, cold air (an AC) cools; the
## number in the emit id is its strength ("emit_hot_air2_stream": 2).
static func _emit_heat(fid: String) -> float:
	var h := 0.0
	for e in Content.as_array(Content.furniture.get(fid, {}).get("emissions", [])):
		var es := str(e)
		var sign := 1.0 if es.contains("hot_air") else (-1.0 if es.contains("cold_air") else 0.0)
		if sign == 0.0:
			continue
		var n := 1.0
		for ch in es:
			if ch.is_valid_int():
				n = float(ch)
				break
		h += sign * n * (1.5 if es.contains("blast") else 1.0)
	return h


## Warmth (°C, + or -) from running heaters and air conditioners near c
## (inside the same building: 8 tiles, less further off).
func heat_at(c: Vector2i) -> float:
	var h := 0.0
	for e in heaters:
		var d: float = Vector2(e[0] - c).length()
		if d <= 8.0 and (not world.map.has_levels() or world.map.same_level(e[0], c)):
			h += float(e[1]) * float(cfg().get("heater_c_per_level", 5.0)) / (1.0 + d * 0.5)
	return clampf(h, -15.0, float(cfg().get("max_heater_c", 18.0)))


static func _secs(v) -> float:
	if typeof(v) == TYPE_STRING:
		return load("res://scripts/core/units.gd").time_s(v)
	return float(v)


# ---------------------------------------------------------------- running

## Called every world tick; works in steps of game time (and catches up).
func tick() -> void:
	var map = world.map
	if map == null:
		return
	if _ver != map.furn_ver and world.sim_t - _scan_t > 1.0:
		_scan_t = world.sim_t
		# just the tiles that changed (a smashed table, a door), unless it's
		# the first look or too much changed at once
		if _ver >= 0 and map.furn_dirty.size() < 4096:
			_tables()
			_rescan_cells({})
		else:
			scan()
	if last_t < 0.0:
		# the first update straight away (a raid map's lights and machines
		# switch on while it loads, not as a hitch a minute in)
		last_t = Game.time
		if has_grid():
			update(float(cfg().get("update_s", 60.0)))
		return
	var step: float = float(cfg().get("update_s", 60.0))
	var dt: float = Game.time - last_t
	if dt < step:
		return
	last_t = Game.time
	_check_links()
	_share_between_vehicles()
	if has_grid():
		update(minf(dt, 86400.0))
		_charge_linked(minf(dt, 86400.0))


## Vehicles plugged into the grid are charged from its batteries
## (at up to power.vehicle_charge_w each), not only from what it makes.
func _charge_linked(dt: float) -> void:
	if stored <= 0.0:
		return
	var rate: float = float(cfg().get("vehicle_charge_w", 2000.0)) * dt / 1000.0
	for vh in linked_vehicles():
		if stored <= 0.0:
			break
		var room: float = VSys.battery_cap(vh) - VSys.battery_left(vh)
		var give: float = minf(minf(room, rate), stored)
		if give <= 0.0:
			continue
		var left: float = VSys.charge(vh, give)
		stored -= give - left
		used_w += (give - left) * 1000.0 / maxf(1.0, dt)


var _msgs: Array = []   # this update's switch-overs: [cell, msg]


## Switch-overs in one update at most (a big lab's hundreds of lights go on
## or off over a few updates, not in one long hitch).
const MAX_SWITCHES := 150
var _switched := 0
var _switched_cells := {}   # map index -> true: what changed this update


## Just these tiles looked at again (after switch-overs), not the whole map.
func _rescan_cells(cells0: Dictionary) -> void:
	var map = world.map
	# (with whatever else changed since the last look)
	var cells: Dictionary = cells0.duplicate()
	cells.merge(map.furn_dirty)
	map.furn_dirty.clear()
	_ver = map.furn_ver
	if cells.is_empty():
		return
	var keep := func(e): return not cells.has(map.idx(e if e is Vector2i else e[0]))
	batteries = batteries.filter(keep)
	solars = solars.filter(keep)
	steadies = steadies.filter(keep)
	watchers = watchers.filter(keep)
	chargers = chargers.filter(keep)
	connectors = connectors.filter(keep)
	heaters = heaters.filter(keep)
	for i in cells:
		var k: int = map.furn[i]
		if k == 0:
			continue
		var c: Vector2i = map.cell_of_idx(i)
		if _active.has(k):
			_add(c, _active[k])
		if _heat.has(k):
			heaters.append([c, float(_heat[k])])
	stored = minf(stored, capacity())
	_ver = map.furn_ver


func update(dt: float) -> void:
	_msgs.clear()
	_switched = 0
	_switched_cells.clear()
	var made := 0.0
	var used := 0.0
	# made: the sun on the panels, turbines and generators
	var sun: float = 0.0
	if world.lighting != null:
		sun = clampf(world.lighting.daylight() / 100.0, 0.0, 1.0)
	if world.env != null and (world.env.raining() or world.env.snowing()):
		sun *= 0.3
	for e in solars:
		if not world.map.indoors(e[0]):
			made += float(e[1]) * sun * dt / 1000.0
	for e in steadies:
		if float(e[1]) < 0.0:
			made += -float(e[1]) * dt / float(e[2])
	mod(made)
	# used: what's switched on; what the grid can't pay for shuts down
	var changed := false
	for e in steadies:
		if float(e[1]) <= 0.0:
			continue
		var need: float = float(e[1]) * dt / float(e[2])
		if total() >= need:
			mod(-need)
			used += need
		elif str(e[3]) != "" and _switched < MAX_SWITCHES:
			_transform(e[0], str(e[3]), str(e[4]))
			changed = true
	# chargers: cells and tools on them
	for e in chargers:
		var budget: float = float(e[1]) * dt / 1000.0
		for it in world.map.items_at(e[0]):
			if budget <= 0.0 or total() < 1.0:
				break
			if not Power.rechargeable(it):
				continue
			var missing: int = Power.capacity(it) - Power.charge(it)
			if missing <= 0:
				continue
			var put: int = mini(missing, int(minf(budget, total())))
			if put <= 0:
				continue
			mod(-float(put))
			it["loaded"] = Power.charge(it) + put
			budget -= put
			used += put
	# what's waiting for power switches on (CBN charge_watcher)
	for e in watchers:
		if total() >= float(e[1]) and str(e[2]) != "" and _switched < MAX_SWITCHES:
			_transform(e[0], str(e[2]), str(e[3]))
			changed = true
	made_w = made * 1000.0 / dt
	used_w = used * 1000.0 / dt
	if changed:
		_rescan_cells(_switched_cells)
	# what switched on or off: a line each for a few, one line for many
	if not _msgs.is_empty() and world.mode == "base" and bool(cfg().get("messages", true)):
		if _msgs.size() <= 3:
			for m in _msgs:
				Game.note("other", str(m[1]), Color(0.7, 0.8, 0.9), m[0])
		else:
			Game.note("other", tr("Power: %d things switched on or off.") % _msgs.size(), Color(0.7, 0.8, 0.9), _msgs[0][0])


const Power = preload("res://scripts/game/power.gd")


## A switch-over (on, off): the furniture changes into another.
func _transform(c: Vector2i, fid: String, msg: String) -> void:
	if not Content.furniture.has(fid):
		return
	world.map.set_furn(c, fid)
	world.on_tile_rebuilt(c)
	_switched += 1
	_switched_cells[world.map.idx(c)] = true
	if msg != "":
		_msgs.append([c, msg])


## Switch an appliance by hand (CBN examine "transform": transforms_into).
func switch(c: Vector2i) -> String:
	var fid: String = world.map.furn_id(c)
	var to := str(Content.furniture.get(fid, {}).get("transforms_into", ""))
	if to == "" or not Content.furniture.has(to):
		return ""
	var msg := str(Content.furniture[fid].get("message", ""))
	world.map.set_furn(c, to)
	world.on_tile_rebuilt(c)
	scan()
	return msg


# ---------------------------------------------------------------- vehicles

## Cable reach (tiles): the cable's max_charges, as in CBN (a jumper cable 3).
static func cable_length(cable_id: String) -> int:
	return maxi(1, int(Content.item(cable_id).get("max_charges", cfg().get("jumper_cable_tiles", 3))))


## CBN's cables (CABLE_ATTACH: the jumper cable, 3 tiles; the heavy-duty
## cable, 20; the debug one), shortest first.
static var _cables: Array = []

static func cables() -> Array:
	if _cables.is_empty():
		for id in Content.items:
			var ua = Content.item(id).get("use_action", null)
			if (typeof(ua) == TYPE_STRING and ua == "CABLE_ATTACH") or (typeof(ua) == TYPE_DICTIONARY and str(ua.get("type", "")) == "CABLE_ATTACH"):
				if not str(id).contains("debug"):
					_cables.append(str(id))
		_cables.sort_custom(func(a, b): return cable_length(a) < cable_length(b))
	return _cables


## How far apart (tiles) the nearest parts of a vehicle and a cell are.
static func dist_to_cell(vh, c: Vector2i) -> float:
	var bd := INF
	for p in vh.parts:
		bd = minf(bd, Vector2(vh.mount_cell(p.mount) - c).length())
	return bd


## …and of two vehicles.
static func dist_between(a, b) -> float:
	var bd := INF
	for p in a.parts:
		var ca: Vector2i = a.mount_cell(p.mount)
		for q in b.parts:
			bd = minf(bd, Vector2(ca - b.mount_cell(q.mount)).length())
	return bd


## The nearest cable connector within reach of the vehicle (or -1,-1).
func connector_for(vh, cable_id: String) -> Vector2i:
	var r: int = cable_length(cable_id)
	var best := Vector2i(-1, -1)
	var bd := INF
	for c in connectors:
		var d := dist_to_cell(vh, c)
		if d <= r + 0.5 and d < bd:
			bd = d
			best = c
	return best


## What this vehicle could be hooked up to (CBN: a cable from it to a cable
## connector, or to another vehicle), nearest first:
## [{"kind": "grid"|"vehicle", "conn": cell, "veh": vehicle, "dist": tiles}]
func targets(vh, max_tiles: float = 30.0) -> Array:
	var out: Array = []
	for c in connectors:
		var d := dist_to_cell(vh, c)
		if d <= max_tiles:
			out.append({"kind": "grid", "conn": c, "veh": null, "dist": d})
	for o in world.vehicles:
		if o == vh or VSys.battery_cap(o) <= 0.0 or linked_to(vh, o):
			continue
		var d := dist_between(vh, o)
		if d <= max_tiles:
			out.append({"kind": "vehicle", "conn": Vector2i(-1, -1), "veh": o, "dist": d})
	out.sort_custom(func(a, b): return a.dist < b.dist)
	return out


func linked_to(a, b) -> bool:
	var la: Dictionary = links.get(a.uid, {})
	var lb: Dictionary = links.get(b.uid, {})
	return int(la.get("veh", -1)) == b.uid or int(lb.get("veh", -1)) == a.uid


## The shortest cable that reaches `dist` tiles: from the survivor's pack, a
## vehicle's cargo, or (at the base) storage. {} if none.
## {"id", "from": "pack"|"vehicle"|"storage", "veh"}
func find_cable(s, vehs: Array, dist: float) -> Dictionary:
	for id in cables():
		if cable_length(id) + 0.5 < dist:
			continue
		if s != null and s.inventory.any(func(x): return x.id == id):
			return {"id": id, "from": "pack", "veh": null}
		for v in vehs:
			if v != null and is_instance_valid(v) and v.cargo_items().any(func(x): return str(x.id) == id):
				return {"id": id, "from": "vehicle", "veh": v}
		if world.mode == "base" and world.map.total_free(id) > 0 and (s == null or not s.controlled):
			return {"id": id, "from": "storage", "veh": null}   # (fetched first; one you control picks it up themselves)
	return {}


## The longest cable anywhere to hand (for "needs a longer cable").
func best_cable_len(s, vehs: Array) -> int:
	var best := 0
	for id in cables():
		if not find_cable_exact(s, vehs, id).is_empty():
			best = maxi(best, cable_length(id))
	return best


func find_cable_exact(s, vehs: Array, id: String) -> Dictionary:
	if s != null and s.inventory.any(func(x): return x.id == id):
		return {"id": id, "from": "pack"}
	for v in vehs:
		if v != null and is_instance_valid(v) and v.cargo_items().any(func(x): return str(x.id) == id):
			return {"id": id, "from": "vehicle", "veh": v}
	if world.mode == "base" and world.map.total_free(id) > 0:
		return {"id": id, "from": "storage"}
	return {}


func take_cable(s, src: Dictionary) -> bool:
	var id := str(src.get("id", ""))
	match str(src.get("from", "")):
		"pack":
			return not s.remove_items(id, 1).is_empty()
		"vehicle":
			return src.veh.cargo_take(id, 1) > 0
		"storage":
			for e in world.map.find_item(id):
				if not world.map.take(e[0], id, 1).is_empty():
					return true
	return false


## Hooks it up: to the grid at a connector, or to another vehicle.
func link(vh, conn, cable_id: String, other = null) -> void:
	if typeof(conn) == TYPE_DICTIONARY:   # a target from targets()
		other = conn.veh
		conn = conn.conn
	links[vh.uid] = {"conn": conn if conn != null else Vector2i(-1, -1), "veh": other.uid if other != null else -1, "cable": cable_id}


## Unplugged: the cable comes back (to whoever unplugs it, or onto the ground).
func unlink(vh, s = null) -> void:
	var l: Dictionary = links.get(vh.uid, {})
	links.erase(vh.uid)
	if l.is_empty():
		# (or the cable's on the other vehicle's side)
		for uid in links.keys():
			if int(links[uid].get("veh", -1)) == vh.uid:
				l = links[uid]
				links.erase(uid)
				break
	if l.is_empty():
		return
	var it := {"id": str(l.cable), "n": 1}
	if s != null:
		s.inventory_add(it)
	else:
		world.map.add_item(l.conn if l.conn.x >= 0 else vh.mount_cell(vh.parts[0].mount), it)


func is_linked(vh) -> bool:
	if links.has(vh.uid):
		return true
	for uid in links:
		if int(links[uid].get("veh", -1)) == vh.uid:
			return true
	return false


## What it's hooked up to, for menus ("the grid", "the Pickup").
func link_text(vh) -> String:
	var parts: PackedStringArray = []
	var l: Dictionary = links.get(vh.uid, {})
	if not l.is_empty():
		var o = _veh(int(l.get("veh", -1)))
		parts.append((tr("the ") + o.vname) if o != null else tr("the grid"))
	for uid in links:
		if int(links[uid].get("veh", -1)) == vh.uid:
			var o = _veh(int(uid))
			if o != null:
				parts.append(tr("the ") + o.vname)
	return ", ".join(parts)


func _veh(uid: int):
	if uid < 0:
		return null
	for v in world.vehicles:
		if v.uid == uid:
			return v
	return null


## Vehicles cabled together, each group: [vehicles]; and whether it reaches
## the grid (a connector somewhere in the chain).
func _groups() -> Array:
	var adj := {}
	var on_grid := {}
	for uid in links:
		var l: Dictionary = links[uid]
		var o := int(l.get("veh", -1))
		adj[uid] = adj.get(uid, [])
		if o >= 0:
			adj[uid].append(o)
			adj[o] = adj.get(o, [])
			adj[o].append(uid)
		elif l.conn.x >= 0:
			on_grid[uid] = true
	var seen := {}
	var out: Array = []
	for uid in adj:
		if seen.has(uid):
			continue
		var grp: Array = []
		var grid := false
		var q: Array = [uid]
		seen[uid] = true
		while not q.is_empty():
			var u = q.pop_back()
			grp.append(u)
			grid = grid or on_grid.has(u)
			for n in adj.get(u, []):
				if not seen.has(n):
					seen[n] = true
					q.append(n)
		out.append({"uids": grp, "grid": grid})
	return out


## Links whose vehicle has driven off (the cable drops) or whose connector is gone.
func _check_links() -> void:
	for uid in links.keys():
		var l: Dictionary = links[uid]
		var vh = _veh(int(uid))
		var o = _veh(int(l.get("veh", -1)))
		var ok: bool = vh != null
		if ok:
			if int(l.get("veh", -1)) >= 0:
				ok = o != null and dist_between(vh, o) <= cable_length(str(l.cable)) + 1.5
			else:
				ok = l.conn in connectors and dist_to_cell(vh, l.conn) <= cable_length(str(l.cable)) + 1.5
		if not ok:
			links.erase(uid)
			var at: Vector2i = l.conn if l.conn.x >= 0 and world.map.in_bounds(l.conn) else (vh.mount_cell(vh.parts[0].mount) if vh != null else world.base_center)
			world.map.add_item(at, {"id": str(l.cable), "n": 1})
			if world.mode == "base":
				Game.note("other", tr("A vehicle's cable came loose."), Color(1, 0.8, 0.5), at)


## Vehicles cabled to each other but not to the grid share their charge
## (CBN: power flows along the cable), evened out by how full they are.
func _share_between_vehicles() -> void:
	for g in _groups():
		if g.grid or g.uids.size() < 2:
			continue
		var vs: Array = []
		var left := 0.0
		var cap := 0.0
		for uid in g.uids:
			var v = _veh(int(uid))
			if v != null and VSys.battery_cap(v) > 0.0:
				vs.append(v)
				left += VSys.battery_left(v)
				cap += VSys.battery_cap(v)
		if vs.size() < 2 or cap <= 0.0:
			continue
		var frac: float = left / cap
		for v in vs:
			var want: float = VSys.battery_cap(v) * frac - VSys.battery_left(v)
			if want > 0.0:
				VSys.charge(v, want)
			elif want < 0.0:
				VSys.drain(v, -want)


# ---------------------------------------------------------------- saving

func to_data() -> Dictionary:
	var l := {}
	for uid in links:
		l[str(uid)] = {"conn": [links[uid].conn.x, links[uid].conn.y], "veh": int(links[uid].get("veh", -1)), "cable": links[uid].cable}
	return {"stored": stored, "last_t": last_t, "links": l}


func from_data(d: Dictionary) -> void:
	stored = float(d.get("stored", 0.0))
	last_t = float(d.get("last_t", -1.0))
	links.clear()
	var l: Dictionary = d.get("links", {})
	for k in l:
		var cc = l[k].get("conn", [0, 0])
		links[int(k)] = {"conn": Vector2i(int(cc[0]), int(cc[1])), "veh": int(l[k].get("veh", -1)), "cable": str(l[k].get("cable", "jumper_cable"))}
	scan()
