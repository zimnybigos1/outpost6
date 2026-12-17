## A vehicle: CBN parts on a grid of mounts (x forward, y right), turned
## smoothly to any heading and moved per pixel.
##  - Physics (metres = tiles, CBN masses and engine powers, time running
##    at the same pace as people walking): engine force P / v, limited by
##    traction; air drag and rolling resistance (worse off the road and on
##    small hard wheels); brakes. It turns about its rear axle, as tightly
##    as its wheelbase (front to rear wheels) and steerable wheels allow.
##  - Fuel: engines burn their fuel type from tanks (gasoline, diesel) or
##    batteries (kJ), by the work they do; muscle engines (pedals) run on
##    the driver.
##  - Crashes (CBN-style): hitting a wall or tree spends the vehicle's
##    energy (0.5 m v²) on the obstacle (bashing it, maybe through) and on
##    the part that hit; running into people and zombies hurts them by
##    speed and mass and knocks them aside; a hard stop hurts passengers
##    without a seatbelt.
##  - On the map it fills the tiles its parts are over: closed doors,
##    windshields and boards (OBSTACLE) block them, zombies bash those
##    parts; the rest you can walk over.
extends Node2D
const _Sup = preload("res://scripts/game/supplies.gd")
const Prof = preload("res://scripts/core/prof.gd")

const V = preload("res://scripts/vehicles/vehicles.gd")
const TilesetS = preload("res://scripts/core/tileset.gd")
const Systems = preload("res://scripts/vehicles/vehicle_systems.gd")
const Units = preload("res://scripts/core/units.gd")

var world
var vname := "Vehicle"
var proto := ""
var uid := 0
## Parts: {id, mount: Vector2i, hp, items: [], fuel: charges/kJ, fuel_id, open}
var parts: Array = []
## Which way the tileset draws it from: 0 east, 1 south, 2 west,
## 3 north. Tilesets with a sprite per direction (Ultimate Cataclysm's 3/4-view parts, if installed)
## get the one for the nearest of the four as it turns (CBN draws vehicles
## at 90° steps), turned the rest of the way.
var _persp := 0
var facing := 0.0:      # radians; forward = (cos, sin); the node turns with it
	set(f):
		facing = f
		rotation = f
		# (a little past the 45° line before it swaps, so it doesn't flicker)
		if absf(angle_difference(f, _persp * PI / 2.0)) > PI / 4.0 + 0.08:
			_persp = posmod(int(round(f / (PI / 2.0))), 4)
			queue_redraw()
var v := 0.0            # m/s along facing (negative: reversing)
var throttle := 0.0     # -1..1
var steer := 0.0        # -1 (left) .. 1 (right)
var brake := false
var driver = null
var riders := {}        # survivor -> part index of their seat
var dragger = null      # someone pulling it (carts)
var tow_by = null       # the vehicle towing this one
var towing = null       # the one this tows
var cells := {}         # map idx -> true: tiles it's over
var ai: Dictionary = {} # an AI driver's plan: {goal: Vector2i, path: [], stuck_t, rev_t, exit: bool}
var tasks: Array = []   # queued Mechanic work (VehicleTask blueprints)
var trip: Dictionary = {}   # setting out on a raid: {members, dest, mode, t}
var home: Dictionary = {}   # back from a raid, going to the parking zone: {spot, t, cart}
var _stats := {}
var stop_why := ""   # what stopped it last (tests, debugging)
var _noise_t := 0.0
var engine_on := false
var run_parked := false       # a generator left running with nobody at the wheel
var engine_start_t := 0.0    # turning over: real seconds left
var engine_fail_msg := ""     # why it wouldn't start (shown at the wheel)
var slide := Vector2.ZERO     # m/s sideways/pushed (being shoved by another vehicle)
var wheel := 0.0              # where the wheels actually point (-1..1): follows `steer`, slower the heavier it is
var yaw_rate := 0.0           # rad/s it's turning: catches up with what the wheels ask, slower the heavier it is
var lost_t := 0.0             # out of control (a skid): real seconds left; the driver's inputs do nothing
var _frozen := false
var skid_cd := 0.0            # after a skid, a moment before the next one can take control away (real s)
var aboard := {}              # people and zombies standing in it (not seated): actor -> where in it (local px)
var autopilot := false        # driving itself (an AUTOPILOT part, powered)
var remote_ap = null          # the autopilot's "driver" while you drive it directly
var _gear := 0
var powered := true           # the electrics have charge (lights, turrets, cameras…)
var power_net := 0.0          # W in (+) or out (-) of the batteries last time
var alarm_t := 0.0            # real seconds the alarm still sounds
var locked := false           # found locked: doors stay shut until pried, controls until hotwired
var hotwired := true          # (found vehicles need hotwiring to drive)
var racked: Array = []        # vehicles carried on bike racks (saved data)
var bandit := false           # came with bandits (theirs while any of them are aboard)
var park_zone := -1            # the parking zone it goes to (Zones), -1 = any
var _tint_layer: Node2D = null   # painted parts, drawn with the paint shader (Paint)
var _tint_cmds: Array = []
var npc_stuck_t := 0.0
var roofed_view := true       # drawn with its roof on (nobody inside)
var sys_t := 0.0             # (vehicle_systems.gd: seconds to the next systems update)
var _cpus: Array = []         # [turret part, its cpu gunner] (automatic turrets)
var _engine_snd: AudioStreamPlayer2D = null
var _engine_kind := ""
var _seed := 0


func T() -> float:
	return float(world.map.T)


## The tile size, or 1 for a vehicle that's only data (no map).
func _tt() -> float:
	return float(world.map.T) if world != null and world.map != null else 1.0


# ---------------------------------------------------------------- parts

func add_part(pid: String, m: Vector2i, hp_frac: float = 1.0) -> Dictionary:
	var p := {"id": pid, "mount": m, "hp": V.durability(pid) * clamp(hp_frac, 0.0, 1.0), "items": [], "fuel": 0.0, "fuel_id": "", "open": false}
	if V.tank_ml(pid) > 0.0:
		p.fuel_id = ""
	if V.battery_kj(pid) > 0.0:
		p.fuel_id = "battery"
	parts.append(p)
	dirty()
	return p


func dirty() -> void:
	_stats = {}
	_mp_n = -1
	_cache = {}
	_tm = {}
	_cells_pose = Vector3.INF
	queue_redraw()


## Parts by mount (rebuilt after any change): vehicles ask "what's on this
## tile" constantly.
var _mp := {}
var _mp_n := -1
var _mlist: Array = []
var _cache := {}   # anything worked out from the parts (cleared by dirty())


func _index() -> void:
	if _mp_n == parts.size():
		return
	_mp = {}
	for p in parts:
		if not _mp.has(p.mount):
			_mp[p.mount] = []
		_mp[p.mount].append(p)
	_mlist = _mp.keys()
	_mp_n = parts.size()


func mounts() -> Array:
	_index()
	return _mlist


func parts_at(m: Vector2i) -> Array:
	_index()
	return _mp.get(m, [])


func broken(p: Dictionary) -> bool:
	return float(p.hp) <= 0.0


## The part seen from above at a mount.
func top_part(m: Vector2i):
	var here := parts_at(m)
	for loc in V.DRAW_ORDER:
		for p in here:
			if V.location(p.id) == loc:
				return p
	return here[0] if not here.is_empty() else null


func structure_at(m: Vector2i):
	for p in parts:
		if p.mount == m and V.location(p.id) == "structure":
			return p
	return null


## "" if `pid` can go on mount m now, else why not (CBN vehicle::can_mount).
func can_install(pid: String, m: Vector2i) -> String:
	var inf := V.info(pid)
	if inf.is_empty():
		return tr("unknown part")
	var loc := V.location(pid)
	var here := parts_at(m)
	if loc == "structure":
		if not here.is_empty():
			return tr("a frame is already here")
		if parts.is_empty():
			return ""
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			if structure_at(m + d) != null:
				return ""
		return tr("frames must connect to another frame")
	if structure_at(m) == null:
		return tr("needs a frame first")
	if loc != "":
		for p in here:
			if V.location(p.id) == loc:
				return tr("the %s slot is occupied (%s)") % [loc.replace("_", " "), V.pname(p.id)]
	for f in V.flags(pid):
		if str(f).begins_with("NEEDS_") and str(f) != "NEEDS_JACKING":
			var want := str(f).substr(6)
			if not here.any(func(p): return want in V.flags(p.id)):
				return tr("needs %s here") % want.to_lower().replace("_", " ")
	if V.has_flag(pid, "WHEEL") and here.any(func(p): return V.has_flag(p.id, "WHEEL")):
		return tr("a wheel is already here")
	return ""


## "" if part index i can come off now, else why not.
func can_remove(i: int) -> String:
	if i < 0 or i >= parts.size():
		return "gone"
	var p: Dictionary = parts[i]
	var here := parts_at(p.mount)
	if V.location(p.id) == "structure":
		if here.size() > 1:
			return tr("remove the other parts first")
		if not _still_whole_without(p.mount):
			return tr("the vehicle would split in two")
		return ""
	for f in V.flags(p.id):
		for o in here:
			if o != p and ("NEEDS_" + str(f)) in V.flags(o.id):
				return tr("%s sits on it") % V.pname(o.id)
	# (what's in it comes out with it, as in CBN, so a full trunk doesn't
	# stop a vehicle being taken apart)
	for s in riders:
		if riders[s] == i:
			return tr("the seat is occupied")
	return ""


func _still_whole_without(m: Vector2i) -> bool:
	var left: Array = mounts().filter(func(x): return x != m and structure_at(x) != null)
	if left.size() <= 1:
		return true
	var seen := {left[0]: true}
	var todo: Array = [left[0]]
	while not todo.is_empty():
		var c: Vector2i = todo.pop_back()
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var n: Vector2i = c + d
			if n != m and not seen.has(n) and structure_at(n) != null:
				seen[n] = true
				todo.append(n)
	return seen.size() == left.size()


## Takes part i off: what comes off (its item, or what it breaks into if
## broken, its cargo and fuel stay with the caller to drop).
func remove_part(i: int, rng: RandomNumberGenerator) -> Array:
	var p: Dictionary = parts[i]
	var out: Array = []
	if broken(p):
		var bi = V.info(p.id).get("breaks_into", [])
		if typeof(bi) == TYPE_STRING:
			out.append_array(load("res://scripts/core/itemgroups.gd").roll(bi, rng))
		else:
			for e in Content.as_array(bi):
				if typeof(e) == TYPE_DICTIONARY and Content.items.has(str(e.get("item", ""))):
					var cnt = e.get("count", 1)
					var n: int = rng.randi_range(int(cnt[0]), int(cnt[1])) if typeof(cnt) == TYPE_ARRAY else int(cnt)
					if n > 0:
						out.append({"id": str(e.item), "n": n})
	else:
		var it := V.part_item(p.id)
		if Content.items.has(it):
			out.append({"id": it, "n": 1})
	out.append_array(p.items)
	parts.remove_at(i)
	# seats shift
	for s in riders.keys():
		if riders[s] > i:
			riders[s] -= 1
	dirty()
	return out


# ---------------------------------------------------------------- stats

func stats() -> Dictionary:
	if not _stats.is_empty():
		return _stats
	var st := {"mass": 0.0, "power": 0.0, "muscle": 0.0, "engines": 0, "wheels": 0, "steerable": 0, "seats": 0,
		"controls": false, "tracked": 0, "cargo_l": 0.0, "fuel_types": {}, "primary_fuels": {}, "wheel_rr": 0.0, "xmin": 9999, "xmax": -9999,
		"wx_min": 9999, "wx_max": -9999, "ymin": 9999, "ymax": -9999, "obstacles": 0, "frames": 0, "wheel_area": 0.0, "wy_min": 9999, "wy_max": -9999}
	for p in parts:
		var it := V.part_item(p.id)
		st.mass += Content.item_weight_g(it) / 1000.0 if Content.items.has(it) else 10.0
		for c in p.items:
			st.mass += _Sup.inst_weight_g(c) / 1000.0
		if str(p.fuel_id) != "" and str(p.fuel_id) != "battery":
			st.mass += float(p.fuel) * 0.0008
		st.xmin = min(st.xmin, p.mount.x)
		st.xmax = max(st.xmax, p.mount.x)
		st.ymin = min(st.ymin, p.mount.y)
		st.ymax = max(st.ymax, p.mount.y)
		if V.location(p.id) == "structure":
			st.frames += 1
		if broken(p):
			continue
		var f := V.flags(p.id)
		if "ENGINE" in f:
			var ft := str(V.info(p.id).get("fuel_type", ""))
			var pw: float = float(V.info(p.id).get("power", 0)) * lerp(0.5, 1.0, float(p.hp) / V.durability(p.id))
			if ft == "muscle":
				st.muscle += pw
			else:
				st.engines += 1
				st.power += pw
				st.primary_fuels[ft] = true
				for f2 in V.engine_fuels(p.id):
					st.fuel_types[f2] = true
		if "WHEEL" in f:
			st.wheels += 1
			st.wheel_rr += float(V.info(p.id).get("rolling_resistance", 1.0))
			st.wheel_area += float(V.info(p.id).get("contact_area", 100))
			st.wy_min = min(st.wy_min, p.mount.y)
			st.wy_max = max(st.wy_max, p.mount.y)
			st.wx_min = min(st.wx_min, p.mount.x)
			st.wx_max = max(st.wx_max, p.mount.x)
			if "STEERABLE" in f or parts_at(p.mount).any(func(o): return V.has_flag(o.id, "STEERABLE")):
				st.steerable += 1
			if "TRACKED" in f:
				st.tracked += 1   # tank treads: steer by driving one side faster
		if "SEAT" in f:
			st.seats += 1
		if "CONTROLS" in f:
			st.controls = true
		if "OBSTACLE" in f:
			st.obstacles += 1
		st.cargo_l += V.cargo_l(p.id)
	for s in riders:
		st.mass += 75.0
	for r in racked:
		for o in r.get("parts", []):
			var ri := V.part_item(str(o.get("id", "")))
			st.mass += Content.item_weight_g(ri) / 1000.0 if Content.items.has(ri) else 5.0
	if dragger == null and towing != null and is_instance_valid(towing):
		st.mass += towing.stats().mass
	st.mass = max(5.0, st.mass)
	st.wheel_rr = st.wheel_rr / max(1, st.wheels)
	st.wheelbase = max(1.0, float(st.wx_max - st.wx_min)) if st.wheels > 0 else 1.0
	st.width = float(st.ymax - st.ymin + 1) if not parts.is_empty() else 1.0
	_stats = st
	return st


## Fuel of a type left (charges, or kJ for batteries).
func fuel_left(ft: String) -> float:
	var t := 0.0
	for p in parts:
		if not broken(p) and str(p.fuel_id) == ft:
			t += float(p.fuel)
	return t


func fuel_capacity(ft: String) -> float:
	var t := 0.0
	for p in parts:
		if broken(p):
			continue
		if ft == "battery":
			t += V.battery_kj(p.id)
		elif V.tank_ml(p.id) > 0.0 and (str(p.fuel_id) == ft or str(p.fuel_id) == ""):
			t += V.tank_ml(p.id)
	return t


## The engine power that can run now (W): engines with fuel, pedals with someone on them.
func usable_power() -> float:
	if _tm.has("upw"):
		return _tm.upw
	var r := _usable_power()
	_tm["upw"] = r
	return r


## Engine parts (cached), and those that have fuel now ([part, fuel],
## once per tick).
func _engines() -> Array:
	if not _cache.has("engines"):
		_cache["engines"] = parts.filter(func(p): return V.has_flag(p.id, "ENGINE"))
	return _cache.engines


func _running() -> Array:
	if _tm.has("running"):
		return _tm.running
	var out: Array = []
	for p in _engines():
		if not broken(p):
			var f := _engine_fuel(p)
			if f != "":
				out.append([p, f])
	_tm["running"] = out
	return out


func _usable_power() -> float:
	var st := stats()
	var pw := 0.0
	for e in _running():
		pw += _engine_power(e[0])
	if st.muscle > 0.0 and driver != null:
		pw += st.muscle * clamp(float(driver.st) / 10.0, 0.4, 1.6) * 0.35
	return pw


func _engine_power(p: Dictionary) -> float:
	return float(V.info(p.id).get("power", 0)) * lerp(0.5, 1.0, float(p.hp) / V.durability(p.id))


## What an engine is burning now: the first of its fuels there's some of
## ("" if none; muscle engines run on their driver).
func _engine_fuel(p: Dictionary) -> String:
	for f in V.engine_fuels(p.id):
		if f == "muscle":
			return ""
		if fuel_left(f) > 0.0:
			return f
	return ""


## The fuel to fill empty tanks with: what the engines take that you have
## most of (have: fuel id -> amount), else the first engine's own.
func primary_fuel(have: Dictionary = {}) -> String:
	var best := ""
	var bn := -1.0
	for p in parts:
		if broken(p) or not V.has_flag(p.id, "ENGINE"):
			continue
		for f in V.engine_fuels(p.id):
			if f in ["muscle", "battery"]:
				continue
			if best == "":
				best = f
				bn = float(have.get(f, 0.0))
			elif float(have.get(f, 0.0)) > bn:
				best = f
				bn = float(have.get(f, 0.0))
	return best


## Can it be driven: why not ("" if it can).
func why_not_drivable() -> String:
	var st := stats()
	if not st.controls:
		return tr("no controls")
	if st.wheels < 1 or (st.wheels < 2 and st.wx_min == st.wx_max and st.width > 1):
		return tr("not enough wheels")
	if not _balanced():
		return "unbalanced"
	if st.engines == 0 and st.muscle <= 0.0:
		return tr("no engine")
	if st.engines > 0 and st.muscle <= 0.0:
		var any := false
		for p in parts:
			if not broken(p) and V.has_flag(p.id, "ENGINE") and _engine_fuel(p) != "":
				any = true
		if not any:
			return tr("out of fuel")
	if st.seats < 1:
		return tr("no seat")
	if not hotwired:
		return tr("locked (needs hotwiring)")
	if st.engines > 0 and st.muscle <= 0.0 and _speed_for_power(usable_power()) < 2.0:
		return tr("engine too weak for its weight")
	return ""


## CBN balanced_wheel_config: the centre of mass inside the wheels.
func _balanced() -> bool:
	var st := stats()
	# bikes and carts (built with fewer than 3 wheels): held up by the rider
	# or the handles. A car that's lost wheels isn't (two flat tyres don't
	# leave a car drivable on the other two)
	var built := 0
	for p in parts:
		if V.has_flag(p.id, "WHEEL"):
			built += 1
	if built < 3:
		return true
	if st.wheels < 3:
		return false
	var tot := 0.0
	var c := Vector2.ZERO
	for p in parts:
		var it := V.part_item(p.id)
		var w: float = Content.item_weight_g(it) / 1000.0 if Content.items.has(it) else 10.0
		c += Vector2(p.mount) * w
		tot += w
	if tot <= 0.0:
		return true
	c /= tot
	return c.x >= st.wx_min - 0.5 and c.x <= st.wx_max + 0.5 and c.y >= st.wy_min - 0.5 and c.y <= st.wy_max + 0.5


func drivable() -> bool:
	return why_not_drivable() == ""


## Light enough on wheels for someone to pull (carts and the like).
func draggable() -> bool:
	var st := stats()
	# anything on wheels light enough to push or pull by hand (a cart, a bike,
	# a motorcycle with its engine off), as long as nobody is driving it
	return st.wheels > 0 and driver == null and st.mass <= float(V.cfg().get("drag_max_kg", 250.0))


## Top speed on a road (m/s), by power, drag and rolling resistance.
func top_speed() -> float:
	var k := "top%d" % int(driver != null)
	if _tm.has(k):
		return _tm[k]
	var r := _top_speed()
	_tm[k] = r
	return r


func _top_speed() -> float:
	var st := stats()
	var pw := usable_power() if driver != null else (_power_all())
	if pw <= 0.0:
		return 0.0
	# (worked out once for this power, not every tick)
	var tk := snappedf(pw, 1.0)
	if _cache.has("top_k") and _cache.top_k == tk:
		return _cache.top_v
	var r := _top_speed_for(pw, st)
	_cache["top_k"] = tk
	_cache["top_v"] = r
	return r


func _top_speed_for(pw: float, st) -> float:
	var cda: float = 0.45 * st.width * 1.6
	var crr: float = 0.01 * st.wheel_rr
	var best := 0.0
	for k in 120:
		var s := float(k) * 0.5
		var need: float = (0.5 * 1.2 * cda * s * s + crr * st.mass * 9.81) * s
		if need <= pw * 0.85:
			best = s
	return best


func _power_all() -> float:
	var st := stats()
	return st.power + st.muscle * 0.35


func condition() -> float:
	var t := 0.0
	var m := 0.0
	for p in parts:
		t += float(p.hp)
		m += V.durability(p.id)
	return t / max(1.0, m)


func cargo_used_l() -> float:
	var t := 0.0
	for p in parts:
		for c in p.items:
			t += Content.item_volume_ml(str(c.id), int(c.n)) / 1000.0
	return t


## Puts items in cargo where they fit; returns what didn't.
func cargo_add(items: Array) -> Array:
	var left: Array = []
	for it in items:
		if _Sup.is_liquid(str(it.id)) and not it.has("liquid"):
			# liquid goes into the containers in the cargo
			var rest: int = int(it.n)
			for p in parts:
				if rest > 0 and not broken(p) and V.cargo_l(p.id) > 0.0:
					rest = _Sup.fill(p.items, str(it.id), rest, float(it.get("age", 0.0)))
			if rest > 0:
				left.append({"id": it.id, "n": rest})
			continue
		var vol: float = Content.item_volume_ml(str(it.id), int(it.n)) / 1000.0
		var done := false
		for p in parts:
			if broken(p) or V.cargo_l(p.id) <= 0.0:
				continue
			var used := 0.0
			for c in p.items:
				used += Content.item_volume_ml(str(c.id), int(c.n)) / 1000.0
			if used + vol <= V.cargo_l(p.id) + 0.001:
				p.items.append(it)
				done = true
				break
		if not done:
			left.append(it)
	dirty()
	return left


## Puts items into one cargo part (as much as fits); returns what didn't.
func cargo_add_to(p: Dictionary, items: Array) -> Array:
	var left: Array = []
	var used := 0.0
	for c in p.items:
		used += Content.item_volume_ml(str(c.id), int(c.n)) / 1000.0
	for it in items:
		if _Sup.is_liquid(str(it.id)) and not it.has("liquid"):
			var rest: int = _Sup.fill(p.items, str(it.id), int(it.n), float(it.get("age", 0.0))) if not broken(p) else int(it.n)
			if rest > 0:
				left.append({"id": it.id, "n": rest})
			continue
		var vol: float = Content.item_volume_ml(str(it.id), int(it.n)) / 1000.0
		if not broken(p) and used + vol <= V.cargo_l(p.id) + 0.001:
			p.items.append(it)
			used += vol
		else:
			left.append(it)
	dirty()
	return left


## Takes up to n of `id` (plain stacks) out of the cargo; returns how many.
func cargo_take(id: String, n: int) -> int:
	if _Sup.is_liquid(id):
		# used up: charges out of the containers (which stay)
		var got0 := 0
		for p in parts:
			if n - got0 > 0:
				got0 += int(_Sup.drain(p.items, id, n - got0).n)
		dirty()
		return got0
	var got := 0
	for it in cargo_remove(id, n):
		got += int(it.n)
	return got


## Takes up to n of `id` out of the cargo; returns the instances.
func cargo_remove(id: String, n: int) -> Array:
	var out: Array = []
	if _Sup.is_liquid(id):
		# taken out to go elsewhere: in the containers holding it
		for p in parts:
			var holders: Array = p.items.filter(func(o): return str(_Sup.contents(o).get("id", "")) == id)
			for o in holders:
				if n <= 0:
					break
				var each: int = int(o.liquid.n)
				var k: int = mini(int(o.n), int(ceil(float(n) / each)))
				if k < int(o.n):
					var part_it: Dictionary = o.duplicate(true)
					part_it.n = k
					o.n = int(o.n) - k
					out.append(part_it)
				else:
					p.items.erase(o)
					out.append(o)
				n -= each * k
		dirty()
		return out
	# (containers: the empty ones first; a full one comes with what's in it)
	var passes: Array = [true, false] if _Sup.container_ml(id) > 0.0 else [null]
	for want_empty in passes:
		for p in parts:
			if n > 0:
				n -= _cargo_take_from(p, id, want_empty, out, n)
	dirty()
	return out


## Takes up to n of `id` from one cargo part into `out`. Returns how many.
func _cargo_take_from(p: Dictionary, id: String, want_empty, out: Array, n: int) -> int:
	var got := 0
	var i := 0
	while i < p.items.size() and n > 0:
		var it: Dictionary = p.items[i]
		if it.id != id or (want_empty != null and _Sup.contents(it).is_empty() != want_empty):
			i += 1
			continue
		if it.has("loaded") or int(it.n) <= n:
			out.append(it)
			var k: int = 1 if it.has("loaded") else int(it.n)
			n -= k
			got += k
			p.items.remove_at(i)
			continue
		var part_it: Dictionary = it.duplicate(true)
		part_it.n = n
		it.n = int(it.n) - n
		out.append(part_it)
		got += n
		n = 0
		i += 1
	return got


## Litres of cargo space left.
func cargo_free_l() -> float:
	return max(0.0, stats().cargo_l - cargo_used_l())


func cargo_items() -> Array:
	var out: Array = []
	for p in parts:
		out.append_array(p.items)
	return out


# ---------------------------------------------------------------- geometry

func mount_point(m: Vector2i, pos: Vector2 = position, face: float = facing) -> Vector2:
	return pos + Vector2(m.x, m.y).rotated(face) * T()


func mount_cell(m: Vector2i) -> Vector2i:
	var p := mount_point(m)
	return Vector2i(floori(p.x / T()), floori(p.y / T()))


## The mount over a map tile (nearest), or null.
func mount_at_cell(c: Vector2i):
	var best = null
	var bd := INF
	var cp: Vector2 = world.map.center(c)
	for m in mounts():
		var d: float = mount_point(m).distance_to(cp)
		if d < bd and d < T() * 0.75:
			bd = d
			best = m
	return best


func center_point() -> Vector2:
	var st := stats()
	if parts.is_empty():
		return position
	return mount_point(Vector2i.ZERO) + Vector2((st.xmin + st.xmax) * 0.5, (st.ymin + st.ymax) * 0.5).rotated(facing) * T()


func seat_part(s) -> int:
	return int(riders.get(s, -1))


## Where someone in seat part i sits.
func seat_pos(i: int) -> Vector2:
	if i < 0 or i >= parts.size():
		return position
	return mount_point(parts[i].mount)


## Is the mount's tile blocked (closed doors, windshields, boards)?
func blocks(m: Vector2i) -> bool:
	return block_kind(m) > 0


## 0 open, 1 a closed door (survivors open it, zombies bash it), 2 solid
## (windshields, boards, walls).
func block_kind(m: Vector2i) -> int:
	var k := 0
	for p in parts_at(m):
		if broken(p) or not V.has_flag(p.id, "OBSTACLE"):
			continue
		if V.has_flag(p.id, "OPENABLE"):
			if not p.open:
				k = max(k, 2 if Systems.door_locked(self, p) else 1)
		else:
			k = 2
	return k


## Paint (CBN's own painting, see paint.gd): a part's colour is
## part["tint"], its sprite drawn with the paint shader (TINT_SHADER).
const Paint = preload("res://scripts/vehicles/paint.gd")
const Actor = preload("res://scripts/actors/actor.gd")
const Sfx = preload("res://scripts/core/sfx.gd")


static var _body_cache := {}


## Is it the outside of the vehicle (what paint goes on)?
static func is_body(pid: String) -> bool:
	if _body_cache.has(pid):
		return _body_cache[pid]
	# (everything outside that isn't glass, a wheel or a seat: a headlight's
	# sprite is mostly the wing it's in)
	var b := true
	for w in ["window", "windshield", "glass", "curtain", "seat", "wheel", "dashboard", "controls", "turret", "solar", "bed", "aisle", "cargo", "basket", "rack"]:
		if pid.contains(w):
			b = false
	if pid.begins_with("ram_"):
		b = false   # (a ram's bare metal, wood or bone: not painted with the body)
	_body_cache[pid] = b
	return b


## You let go of the autopilot: it stops where it is.
func end_remote() -> void:
	if remote_ap != null and is_instance_valid(remote_ap) and Game.controlled == remote_ap:
		Game.set_controlled(null)
	remote_ap = null
	autopilot = false
	ai = {}
	throttle = 0.0
	steer = 0.0
	brake = driver == null


## Ours: at the base, and not the bandits'.
func owned_by_player() -> bool:
	return world != null and world.mode == "base" and not (bandit and riders.keys().any(func(r): return is_instance_valid(r) and r.get("hostile") == true))


## Opens (or closes) the doors on a mount; returns whether any changed.
func set_doors(m: Vector2i, open: bool) -> bool:
	var any := false
	for p in parts_at(m):
		if not broken(p) and V.has_flag(p.id, "OPENABLE") and bool(p.open) != open:
			p.open = open
			any = true
	if any:
		var variant := "door"
		for p in parts_at(m):
			if V.has_flag(p.id, "OPENABLE") and (str(p.id).contains("trunk") or str(p.id).contains("hatch")):
				variant = "trunk"
		Sound.play("vehicle_open" if open else "vehicle_close", variant, mount_point(m), 70.0, 100)
		dirty()
		update_cells()
	return any


## The tiles it covers now, written into the map (paths go round the blocked ones).
var _cells_pose := Vector3.INF


func update_cells() -> void:
	# (nothing moved or changed since last time: same tiles)
	var pose := Vector3(position.x, position.y, facing)
	if pose == _cells_pose:
		return
	_cells_pose = pose
	var map = world.map
	var now := {}
	var blk := {}
	var drs := {}
	var opq := {}
	if not _cache.has("mkinds"):
		var mk := {}
		for m in mounts():
			mk[m] = [block_kind(m), Systems.opaque_at(self, m)]
		_cache["mkinds"] = mk
	var kinds: Dictionary = _cache.mkinds
	for m in kinds:
		var c := mount_cell(m)
		if not map.in_bounds(c):
			continue
		var i: int = map.idx(c)
		now[i] = true
		if kinds[m][1]:
			opq[i] = true
		var bk: int = kinds[m][0]
		if bk > 0:
			blk[i] = true
		if bk == 1:
			drs[i] = true
	var changed: Array = []
	var sight: Array = []
	for i in cells:
		if not now.has(i):
			if map.veh_cells.get(i) == self:
				map.veh_cells.erase(i)
				map.veh_block.erase(i)
				map.veh_door.erase(i)
				if map.veh_opaque.has(i):
					map.veh_opaque.erase(i)
					sight.append(i)
			changed.append(i)
	for i in now:
		var was_blk: bool = map.veh_block.get(i) == self
		var was_dr: bool = map.veh_door.get(i) == self
		if not cells.has(i) or was_blk != blk.has(i) or was_dr != drs.has(i):
			changed.append(i)
		map.veh_cells[i] = self
		if blk.has(i):
			map.veh_block[i] = self
		elif map.veh_block.get(i) == self:
			map.veh_block.erase(i)
		if drs.has(i):
			map.veh_door[i] = self
		elif map.veh_door.get(i) == self:
			map.veh_door.erase(i)
		if opq.has(i) != (map.veh_opaque.get(i) == self):
			if opq.has(i):
				map.veh_opaque[i] = self
			else:
				map.veh_opaque.erase(i)
			sight.append(i)
	cells = now
	if world.fog != null:
		for i in sight:
			world.fog.tile_changed(map.cell_of_idx(i))
	for i in changed:
		map.veh_cell_changed(map.cell_of_idx(i))
	# Mechanic work goes where the parts are now
	for t in tasks:
		t.cell = mount_cell(t.mount) if t.mount in mounts() or t.what == "install" else t.cell


func clear_cells() -> void:
	var map = world.map
	for i in cells:
		if map.veh_cells.get(i) == self:
			map.veh_cells.erase(i)
		if map.veh_block.get(i) == self:
			map.veh_block.erase(i)
		if map.veh_door.get(i) == self:
			map.veh_door.erase(i)
		if map.veh_opaque.get(i) == self:
			map.veh_opaque.erase(i)
			if world.fog != null:
				world.fog.tile_changed(map.cell_of_idx(i))
		map.veh_cell_changed(map.cell_of_idx(i))
	cells = {}
	_cells_pose = Vector3.INF


# ---------------------------------------------------------------- physics

## Real seconds to "physical" seconds: vehicles keep pace with people
## walking (who cover 1.39 m/s at Game.move_scale tiles a second).
static func time_scale() -> float:
	return Game.move_scale / 1.39 * float(V.cfg().get("speed_scale", 1.0))


## Worked out at most once per tick (top speed, power, grip).
var _tm := {}


var _vis_known := false
var _sleep_t := randf() * 4.0   # (spread out, so a parking lot doesn't all wake at once)


## Parked and empty, nothing going on: it only needs looking at now and then
## (a big raid map can have hundreds of these).
func _asleep() -> bool:
	if not riders.is_empty() or driver != null or not ai.is_empty() or not trip.is_empty() or not home.is_empty():
		return false
	if dragger != null or tow_by != null or towing != null or autopilot or run_parked:
		return false
	if absf(v) >= 0.01 or absf(throttle) > 0.0 or slide != Vector2.ZERO or engine_on or engine_start_t > 0.0 or alarm_t > 0.0:
		return false
	return _cpus.is_empty() and Systems.auto_turrets(self).is_empty()


func tick(dt: float) -> void:
	if parts.is_empty():
		return
	if _sleep_t > 0.0 and _asleep():
		_sleep_t -= dt
		return
	_tm = {}
	_tick_dt = dt
	if _asleep():
		_sleep_t -= dt
		if _sleep_t > 0.0:
			return
		dt = 4.0 - _sleep_t   # (what it slept through)
		_sleep_t = 4.0
		_tick_dt = dt
		Systems.tick(self, dt)
		if is_instance_valid(self) and self in world.vehicles and not parts.is_empty():
			_update_visibility()
		return
	_sleep_t = randf() * 0.5
	if not trip.is_empty():
		_trip_tick(dt)
		if not is_instance_valid(self) or world == null or not self in world.vehicles:
			return
	if not home.is_empty():
		_park_tick(dt)
	var _pv := Prof.td()
	Systems.tick(self, dt)
	_pv = Prof.add("v.systems", _pv)
	if parts.is_empty() or not is_instance_valid(self) or not self in world.vehicles:
		return
	_update_visibility()   # (every tick: no popping into view at the edge of sight)
	if dragger != null:
		var was_at := position
		_follow_puller(dragger, dt)
		# (a cart being pulled along: CBN misc scraping, as for anything dragged)
		if position.distance_to(was_at) > 0.2 and stats().wheels == 0:
			Sfx.scraping(position)
		_carry_riders()
		return
	if tow_by != null and is_instance_valid(tow_by):
		_follow_tower(dt)
		_carry_riders()
		return
	if driver != null and (not is_instance_valid(driver) or not driver.alive):
		driver = null
	# driven by remote through its autopilot: you at the controls,
	# nobody in the seat
	if remote_ap != null and (not is_instance_valid(remote_ap) or Game.controlled != remote_ap):
		end_remote()
	if remote_ap != null:
		remote_ap.cpu_tick(dt)
	if autopilot and (((ai.is_empty() or ai.get("arrived", false)) and remote_ap == null) or not powered or not Systems.has_part_flag(self, "AUTOPILOT")):
		if remote_ap != null:
			Game.note("other", tr("The %s's autopilot shuts down (no power).") % vname, Color(1, 0.75, 0.5), mount_cell(Vector2i.ZERO))
			Game.set_controlled(null)
			end_remote()
		if autopilot and not ai.is_empty() and ai.get("arrived", false):
			Game.note("events", tr("The %s's autopilot has arrived.") % vname, Color(0.7, 0.9, 1.0), mount_cell(Vector2i.ZERO))
		autopilot = false
		if driver == null:
			ai = {}
	if driver == null and not autopilot:
		throttle = 0.0
		steer = 0.0
	elif (driver == null or not driver.controlled) and not ai.is_empty() and remote_ap == null:
		_ai_drive(dt)
	_pv = Prof.td()
	_engine_tick(dt)
	_pv = Prof.add("v.engine", _pv)
	_slide_tick(dt)
	_frozen = lost_t > 0.0   # (this whole tick, even if it runs out now)
	if lost_t > 0.0:
		lost_t = maxf(0.0, lost_t - dt * time_scale())
	elif skid_cd > 0.0:
		skid_cd = maxf(0.0, skid_cd - dt * time_scale())
	_pv = Prof.td()
	_find_aboard()
	Prof.add("v.aboard", _pv)
	if absf(v) < 0.3 and absf(throttle) < 0.05 and absf(steer) > 0.05 and _can_pivot():
		_pivot(dt)
		_carry_riders()
		update_cells()
		return
	if absf(v) < 0.01 and absf(throttle) < 0.01:
		v = 0.0
		_carry_riders()
		if slide != Vector2.ZERO:
			update_cells()
		return
	var pdt: float = dt * time_scale()
	var st := stats()
	var grip: Dictionary = _grip()
	var mu: float = grip.mu
	var mg: float = st.mass * 9.81
	var running: bool = engine_on or (st.muscle > 0.0 and driver != null)
	var power: float = max(0.0, usable_power() - Systems.implement_load(self)) if (driver != null or autopilot) and running and hotwired else 0.0
	# out of control (a skid): what the driver does makes no difference
	var thr: float = throttle if not _frozen else 0.0
	var brk: bool = brake and not _frozen
	var f_eng := 0.0
	var dir: float = sign(v) if absf(v) > 0.05 else sign(thr)
	# mass: brakes stop a heavy vehicle slower (each wheel's brake holds
	# about 2.5 t), engines have torque, not just power (the force tops out
	# at low speed: a third of its top speed), rotating tracks and wheels
	# add inertia, and the drivetrain loses some on the way
	var brake_hold: float = brake_factor()
	var m_eff: float = st.mass * (1.3 if st.tracked > 0 else 1.06)
	var v_torque: float = clampf(top_speed() * 0.3, 3.0, 12.0)
	if brk:
		f_eng = -sign(v) * mg * mu * brake_hold
	elif thr != 0.0 and (sign(thr) == sign(v) or absf(v) < 0.3):
		if power > 0.0 and st.wheels > 0:
			f_eng = thr * min(power * 0.8 / max(absf(v), v_torque), mg * mu)
			if thr < 0.0 and not st.primary_fuels.has("battery"):
				f_eng *= 0.4   # reverse gear (electric motors go back as well as forward)
	elif thr != 0.0:
		f_eng = -sign(v) * mg * mu * 0.8 * absf(thr) * brake_hold   # braking
	var crr: float = 0.01 * st.wheel_rr * float(grip.rr) if st.wheels > 0 else 0.6
	var f_res: float = 0.5 * 1.2 * 0.45 * st.width * 1.6 * v * v + crr * mg
	var a: float = (f_eng - sign(v) * f_res) / m_eff
	var nv: float = v + a * pdt
	if sign(nv) != sign(v) and absf(v) > 0.0 and (thr == 0.0 or sign(thr) == sign(v) or brk):
		nv = 0.0   # stopped (resistance doesn't push backwards)
	var rev_max: float = float(V.cfg().get("reverse_max_mps", 4.0)) if not st.primary_fuels.has("battery") else max(4.0, top_speed())
	if nv < -rev_max:
		nv = -rev_max
	v = nv
	# fuel for the work the engine did (CBN: energy use x load, more strained)
	if f_eng != 0.0 and sign(f_eng) == dir and power > 0.0:
		var load: float = clamp(absf(f_eng * v) / max(1.0, power), 0.0, 1.0)
		var j := 0.0
		for e_ in _running():
			var p = e_[0]
			j += V.energy_use(p.id) * load * pdt
		var stn := _strain()
		_burn_j(j * (1.0 + 100.0 * stn * stn))
	# the wheels follow the wheel at a rate (power steering, but a heavy
	# vehicle's still slower), and frozen while it's out of control
	if not _frozen:
		wheel = move_toward(wheel, steer, pdt * steer_rate())
	# turning about the rear axle, unless it skids
	var dang := 0.0
	var want_rate := 0.0
	if st.wheels > 0 and absf(wheel) > 0.01:
		var max_steer: float = _max_steer()
		var sa: float = wheel * max_steer
		# a driver doesn't turn harder than the tyres hold on a dry road (a
		# poor one misjudges it by a little): skids come from wet roads, ice,
		# or a bad driver at speed
		# (a skilled driver reads the road: on wet or ice they judge by
		# what it really holds; a novice drives it like a dry one)
		var judged_mu: float = lerpf(0.8 * float(grip.get("load", 1.0)), mu, clampf(_drive_skill() / 8.0, 0.0, 1.0))
		var dry_hold: float = judged_mu * 9.81 * _driver_grip()
		if absf(v) > 1.0 and (driver != null or autopilot) and not _frozen:
			var lim: float = atan(dry_hold * st.wheelbase / max(0.01, v * v))
			sa = clamp(sa, -lim, lim)
		want_rate = v / st.wheelbase * tan(sa)
	# it turns as fast as its mass lets it (yaw inertia): a car almost at
	# once, a truck in a moment, a tank slowly
	# (a skilled driver catches a heavy vehicle's swing with the wheel: the
	# lag that makes it run on into a turn, and on past it, is mostly gone)
	var tau: float = yaw_tau() * clampf(1.0 - 0.08 * _drive_skill(), 0.25, 1.0)
	yaw_rate = lerpf(yaw_rate, want_rate, clampf(pdt / tau, 0.0, 1.0))
	if absf(v) < 0.05:
		yaw_rate = 0.0
	# sideways grip now: speed x turn rate past it and it loses control:
	# the tyres let go, it turns only as much as they hold, and for a
	# moment nothing the driver does matters (no turning, no braking)
	var lat: float = absf(v * yaw_rate)
	# (a good driver catches a slide early: a little more before it goes)
	var hold: float = mu * 9.81 * (1.0 + 0.03 * _drive_skill())
	if lat > hold and absf(v) > 4.0:
		var keep: float = hold / lat
		yaw_rate *= keep
		# (the tyres sliding sideways scrub off speed: friction, no more)
		v = move_toward(v, 0.0, mu * 9.81 * (1.0 - keep) * pdt)
		# (just after one, the driver has it again for a moment: no chain of
		# skids one after another, however poor the driver)
		if lost_t <= 0.0 and skid_cd <= 0.0:
			lost_t = clampf((0.5 + (1.0 - keep) * 2.5) * (1.0 - 0.06 * _drive_skill()), 0.3, 2.0)
			skid_cd = lost_t + float(V.cfg().get("skid_cooldown_s", 1.5))
			world.effects.float_text(center_point(), tr("loses control!"), Color(1, 0.75, 0.35))
			Sound.play("smash_fail", "metal", center_point(), 35.0, 600)
			var who: String = driver.sname if driver != null and is_instance_valid(driver) else tr("The autopilot")
			Game.note("other", tr("%s loses control of the %s (%s, %.0f km/h).") % [who, vname, _skid_why(grip), absf(v) * 3.6],
				Color(1, 0.75, 0.4), mount_cell(Vector2i.ZERO))
	dang = yaw_rate * pdt
	if driver != null and driver.has_method("practice") and absf(v) > 2.0 and absf(wheel) > 0.01:
		driver.practice("driving", pdt * 0.02)
	var dist: float = v * pdt * T()
	var steps: int = maxi(1, int(ceil(absf(dist) / (T() * 0.4))))
	_pv = Prof.td()
	for k in steps:
		if not _step(dist / steps, dang / steps):
			break
	_pv = Prof.add("v.move+collide", _pv)
	_carry_riders()
	_carry_aboard()
	update_cells()
	Prof.add("v.cells", _pv)
	# engines are loud


## The engine: someone at the wheel (or the autopilot) turns it over; a
## combustion engine takes a moment to start, needs battery charge for the
## starter, and a cold diesel may not catch. Running, it burns fuel by
## CBN's numbers (energy_consumption x load, idling at 1%), much faster
## pushed past its safe speed (and it wears there); it's loud (less with a
## muffler).
func _engine_tick(dt: float) -> void:
	var st := stats()
	var want: bool = (driver != null or (autopilot and (not ai.is_empty() or remote_ap != null)) or run_parked) and st.engines > 0
	if not want and not engine_on and engine_start_t <= 0.0:
		return
	var has_fuel: bool = not _running().is_empty()
	if not want or not has_fuel:
		engine_start_t = 0.0
		if engine_on:
			engine_on = false
			Sound.play("engine_stop", _engine_variant(), center_point(), 90.0, 300)
			if _engine_snd != null:
				_engine_snd.stop()
		if want and not has_fuel:
			engine_fail_msg = tr("out of fuel")
		return
	if not hotwired:
		engine_fail_msg = tr("needs hotwiring")
		return
	if not engine_on:
		if engine_start_t <= 0.0:
			if _start_retry > 0.0:
				_start_retry -= dt
				return
			var t: float = Systems.start_engine(self)   # -1: it won't
			if t < 0.0:
				engine_start_t = 0.0
				_start_retry = 2.5
				return
			engine_start_t = max(0.01, t)
			engine_fail_msg = ""
			if t > 0.05:
				Sound.play("engine_start", _engine_variant(), center_point(), 90.0, 300)
			return
		engine_start_t -= dt
		if engine_start_t > 0.0:
			return
		engine_on = true
		engine_start_t = 0.0
	var pdt: float = dt * time_scale()
	# idling
	var idle_j: float = 0.0
	for e_ in _running():
		var p = e_[0]
		idle_j += V.energy_use(p.id) * 0.01 * pdt
	_burn_j(idle_j)
	# strain: past its safe speed (CBN: m2c% of the power) it drinks and wears
	var strain := _strain()
	if strain > 0.0:
		for p in parts:
			if not broken(p) and V.has_flag(p.id, "ENGINE") and randf() < strain * strain * pdt * 0.5:
				p.hp = max(0.0, float(p.hp) - V.durability(p.id) * 0.02)
				if float(p.hp) <= 0.0:
					_part_broke(p)
				dirty()
		if randf() < pdt * 0.3:
			world.effects.float_text(center_point(), tr("engine strains"), Color(1, 0.6, 0.3))
	# a damaged combustion engine backfires now and then (CBN noise_and_smoke)
	for e_ in _running():
		var ep = e_[0]
		if float(ep.hp) < V.durability(ep.id) * 0.5 and _engine_fuel(ep) not in ["battery", "muscle", ""] and randf() < pdt * 0.04:
			Sound.play("vehicle", "engine_bckfire", center_point(), 90.0, 800)
			Sound.play("vehicle", "engine_backfire", center_point(), 90.0, 800)   # (the doc's spelling)
			world.noise(center_point(), 25.0, 90.0)
	# reversing: the rear beeper (CBN: BEEPER parts, while going backwards)
	if v < -0.3 and throttle < -0.05:
		for bp in parts:
			if V.has_flag(str(bp.id), "BEEPER") and not broken(bp):
				Sound.play("vehicle", "rear_beeper", mount_point(bp.mount), 70.0, 900)
				break
	# the sound
	if DisplayServer.get_name() != "headless":
		var inside: bool = Game.controlled != null and riders.has(Game.controlled)
		# changing gear, heard inside (CBN do_vehicle_engine_sfx)
		var gear: int = clampi(int(absf(v) / 7.0) + (1 if absf(v) > 0.5 else 0), 0, 6)
		if inside and gear != _gear and gear > 0 and _gear > 0:
			Sound.play("vehicle", "gear_shift", center_point(), 60.0, 300)
		_gear = gear
		var kind: String = ("engine_working_internal" if inside else "engine_working_external") + "|" + _engine_variant()
		if _engine_snd == null:
			_engine_snd = AudioStreamPlayer2D.new()
			add_child(_engine_snd)
		if kind != _engine_kind:
			_engine_kind = kind
			Sound.setup_loop(_engine_snd, kind.get_slice("|", 0), kind.get_slice("|", 1), (70.0 if inside else 85.0) * (1.0 - _muffle() * 0.5))
		if not _engine_snd.playing and _engine_snd.stream != null:
			_engine_snd.play()
		var top: float = max(5.0, top_speed())
		_engine_snd.pitch_scale = clamp(0.75 + 0.7 * absf(v) / top + 0.12 * absf(throttle) + strain * 0.3, 0.6, 2.0)
		_engine_snd.global_position = center_point()
	_noise_t -= dt
	if _noise_t <= 0.0:
		_noise_t = 1.0
		var vol: float = (30.0 + st.power / 2000.0 * (0.4 + 0.6 * absf(throttle))) * (1.0 - _muffle()) * (1.0 + strain)
		world.noise(center_point(), clamp(vol / 4.0, 4.0, 40.0), vol)


var _start_retry := 0.0


## How much the mufflers quiet the engine (0..0.8).
func _muffle() -> float:
	var m := 0.0
	for p in parts:
		if not broken(p) and V.has_flag(p.id, "MUFFLER"):
			m = max(m, V.bonus(p.id) / 100.0)
	return clamp(m, 0.0, 0.8)


## Past the safe speed (CBN strain): 0 at or below it, 1 at top speed.
func _strain() -> float:
	var sv: float = safe_speed()
	var mv: float = max(sv + 0.5, top_speed())
	return 0.0 if absf(v) <= sv else clamp((absf(v) - sv) / (mv - sv), 0.0, 1.0)


## The fastest it goes without straining the engine (CBN: the speed m2c%
## of its power gives).
func safe_speed() -> float:
	if _stats.has("safe_v"):
		return float(_stats.safe_v)
	var pw := 0.0
	for p in parts:
		if not broken(p) and V.has_flag(p.id, "ENGINE") and str(V.info(p.id).get("fuel_type", "")) != "muscle":
			pw += _engine_power(p) * float(V.info(p.id).get("m2c", 50)) / 100.0
	var sv: float = top_speed() if pw <= 0.0 else _speed_for_power(pw)
	stats().safe_v = sv
	return sv


func _speed_for_power(pw: float) -> float:
	var st := stats()
	var cda: float = 0.45 * st.width * 1.6
	var crr: float = 0.01 * st.wheel_rr
	var best := 0.0
	for k in 160:
		var sp := float(k) * 0.5
		if (0.5 * 1.2 * cda * sp * sp + crr * st.mass * 9.81) * sp <= pw:
			best = sp
	return best


func _engine_variant() -> String:
	var st := stats()
	if st.primary_fuels.has("battery") and st.primary_fuels.size() == 1:
		return "electric"
	return "v8" if st.power > 120000.0 else "combustion"


## Tracked vehicles (tank treads) turn on the spot: one track forward, the
## other back.
func _can_pivot() -> bool:
	var st := stats()
	return st.tracked > 0 and (driver != null or autopilot) and engine_on and usable_power() > 0.0


func _pivot(dt: float) -> void:
	var st := stats()
	v = 0.0
	# about a third of a turn a second for a light tracked vehicle, slower when heavy and weak
	var rate: float = clamp(usable_power() / st.mass / 30.0, 0.15, 0.9) * float(V.cfg().get("pivot_rate", 1.0))
	var dang: float = steer * rate * dt * time_scale()
	var mid := center_point()
	var nf: float = facing + dang
	var np: Vector2 = mid + (position - mid).rotated(dang)
	if _collide_soft(np, nf):
		stop_why = tr("pivot blocked")
		return
	position = np
	facing = nf
	var j := 0.0
	for e_ in _running():
		var p = e_[0]
		j += V.energy_use(p.id) * 0.3 * dt * time_scale()
	_burn_j(j)


## Grip where it is: mu (friction: less wet or icy, less when its tyres
## are too small for its weight: CBN traction) and rr (how much the ground
## drags its wheels, by CBN wheel type: road tyres hate rough ground,
## off-road tyres and treads mind it less).
func _grip() -> Dictionary:
	if _tm.has("grip"):
		return _tm.grip
	var g := _grip_now()
	_tm["grip"] = g
	return g


func _grip_now() -> Dictionary:
	var map = world.map
	var st := stats()
	# (the same ground and weather as last time: the same grip -
	# going through every part's flags was 80 µs a tick for a car)
	var gk := [Vector2i(position / T()), roundi(facing * 8.0), world.env.snow > 2.0 if world.env != null else false,
		world.env.raining() if world.env != null else false, st.mass, st.wheel_area]
	if _cache.has("grip_k") and _cache.grip_k == gk:
		return _cache.grip_v
	if not _cache.has("wheels"):
		_cache["wheels"] = parts.filter(func(p): return V.has_flag(p.id, "WHEEL"))
	var mods := 0.0
	var n := 0
	for p in _cache.wheels:
		if broken(p):
			continue
		var c := mount_cell(p.mount)
		if not map.in_bounds(c):
			continue
		var fl: Dictionary = map.ti(c).flags
		var wt := V.wheel_terrain(p.id)
		var m := 0.0
		for k in wt:
			if not fl.has(k):
				m += float(wt[k])
		mods += m
		n += 1
	var rr: float = 1.0 + (mods / max(1, n)) / 2.0
	var mu := 0.8
	if world.env != null and world.env.snow > 2.0:
		mu = 0.35
	elif world.env != null and world.env.raining():
		mu = 0.55
	var load: float = clamp(float(st.wheel_area) / max(1.0, st.mass * 0.15), 0.25, 1.0)
	mu *= load
	var gv := {"mu": mu, "rr": rr, "load": load}
	_cache["grip_k"] = gk
	_cache["grip_v"] = gv
	return gv


## How hard a driver turns against what a dry road holds: 1.2 (a novice
## overdoes it and skids) down to 0.88 (driving skill 8 leaves a margin).
func _driver_grip() -> float:
	if driver == null or not driver.has_method("skill"):
		return 0.95
	# how near the tyres' limit they turn at speed: a poor driver misjudges
	# it and goes over (skids), a good one uses nearly all of it
	return 1.25 - 0.027 * _drive_skill()


## The driver's Driving skill (0-10; the autopilot drives like a 5).
func _drive_skill() -> float:
	if driver == null or not driver.has_method("skill"):
		return 5.0 if autopilot else 0.0
	return clamp(float(driver.skill("driving")), 0.0, 10.0)


## How far the wheels turn (CBN: about 35 degrees for steered wheels, more
## for treads): a skilled driver uses all of it and a bit more, a novice
## turns timidly (80% unskilled, 102% at Driving 5, 116% at 8).
func _max_steer() -> float:
	var st := stats()
	var base: float = deg_to_rad(55.0) if st.tracked > 0 else (deg_to_rad(35.0) if st.steerable > 0 else deg_to_rad(9.0))
	# Driving skill: 75% of the wheels' lock untrained, +8% a level (155% at 10)
	return base * clamp(0.75 + 0.08 * _drive_skill(), 0.75, 1.6)


## How much of the tyres' grip its brakes can use: all of it for a car,
## less the heavier it is (brakes fade and the load shifts: a laden truck
## takes half as far again to stop), less still with few wheels for its mass.
func brake_factor() -> float:
	var st := stats()
	var heavy: float = clampf(1.0 - (st.mass - 1500.0) / float(V.cfg().get("brake_fade_kg", 16000.0)), 0.45, 1.0)
	var wheels: float = clampf(maxf(1.0, st.wheels) * float(V.cfg().get("brake_kg_per_wheel", 2500.0)) / maxf(1.0, st.mass), 0.3, 1.0)
	return heavy * wheels


## How fast the wheels turn (full lock per second): power steering for a
## car, slower for a truck, a tank's tracks a little quicker than its mass
## alone would say.
func steer_rate() -> float:
	var st := stats()
	var r: float = 4.0 / (1.0 + st.mass / 3000.0)
	return r * (2.0 if st.tracked > 0 else 1.0)


## How long it takes to swing round to the turn the wheels ask for (s).
func yaw_tau() -> float:
	return 0.05 + stats().mass / 15000.0


## Sliding (shoved by another vehicle): carries on that way
## until friction stops it; it bumps what's in the way.
func _slide_tick(dt: float) -> void:
	if slide.length() < 0.05:
		slide = Vector2.ZERO
		return
	var pdt: float = dt * time_scale()
	var np: Vector2 = position + slide * pdt * T()
	if _collide_soft(np, facing):
		var st := stats()
		var e_kj: float = 0.5 * st.mass * slide.length_squared() / 1000.0
		if e_kj > 2.0:
			var om: Array = _outer().keys()
			damage_mount(om[randi() % om.size()] if not om.is_empty() else Vector2i.ZERO, e_kj * float(V.cfg().get("crash_part_per_kj", 2.0)) * 0.5)
			Sound.play("smash_fail", "metal", center_point(), 60.0, 300)
		slide = Vector2.ZERO
		return
	position = np
	_carry_riders()
	slide = slide.move_toward(Vector2.ZERO, _grip().mu * 9.81 * pdt * (1.0 + 0.1 * _drive_skill()))


## Moves by `dist` px along the heading and turns by `dang`, unless it
## hits something. False when it stopped. A wall met at a glancing angle
## (or swung into by the turn) is scraped along instead: it slides along
## it, losing some speed and paint, rather than stopping dead.
func _step(dist: float, dang: float) -> bool:
	var _st := stats()
	var pivot_l := _pivot_local()
	var pivot_w: Vector2 = position + pivot_l.rotated(facing)
	var nf: float = facing + dang
	var np: Vector2 = pivot_w + (position - pivot_w).rotated(dang)
	np += Vector2(cos(nf), sin(nf)) * dist
	_scrape = {}
	var hit := _collide(np, nf)
	if not hit:
		position = np
		facing = nf
		return true
	if _scrape.is_empty():
		return false
	return _do_scrape(np, nf, dang)


## Where it turns about: the rear axle (front wheels steer), the middle of
## the wheels for treads (they skid round their centre) or when it only
## steers at the back.
func _pivot_local() -> Vector2:
	var st := stats()
	if st.wheels <= 0:
		return Vector2(0.0, (st.ymin + st.ymax) * 0.5) * T()
	var x: float = float(st.wx_min)
	if st.tracked > 0:
		x = (st.wx_min + st.wx_max) * 0.5
	return Vector2(x, (st.ymin + st.ymax) * 0.5) * T()


var _scrape := {}
var _scrape_ms := 0


func _do_scrape(np: Vector2, nf: float, dang: float) -> bool:
	var n: Vector2 = _scrape.n
	var mv: Vector2 = np - position
	var into: float = -mv.dot(n)
	var tang: Vector2 = mv + n * max(0.0, into)
	var out: Vector2 = n * 0.6
	for cand in [[position + tang + out, nf], [position + tang + out, facing], [position + out * 1.5, facing + dang * 0.3], [position + out * 1.5, facing]]:
		if not _collide_soft(cand[0], cand[1]):
			position = cand[0]
			facing = cand[1]
			# the side grinds along: speed and a little damage by how hard
			var hard: float = clamp(float(_scrape.into), 0.0, 1.0)
			v *= 1.0 - 0.04 - 0.25 * hard
			var e_kj: float = 0.5 * stats().mass * pow(absf(v) * hard, 2) / 1000.0
			if e_kj > 1.0:
				damage_mount(_scrape.m, e_kj * float(V.cfg().get("crash_part_per_kj", 2.0)) * 0.5)
			var now := Time.get_ticks_msec()
			if absf(v) > 1.0 and now - _scrape_ms > 400:
				_scrape_ms = now
				Sound.play("smash_fail", "metal", mount_point(_scrape.m), clamp(30.0 + absf(v) * 4.0, 30.0, 80.0), 300)
				if randf() < 0.3:
					world.effects.float_text(mount_point(_scrape.m), "scrapes", Color(1, 0.8, 0.5))
			stop_why = ""
			return true
	# wedged: it's a crash after all (by the speed into the wall)
	var sp: float = absf(v) * clamp(float(_scrape.into), 0.3, 1.0)
	_crash(_scrape.m, sp, _scrape.c, null)
	stop_why = tr("wedged against %s") % world.map.ter_id(_scrape.c)
	return false


## The side of tile c that point q (inside it) came through: the way out,
## towards open ground.
func _wall_normal(q: Vector2, c: Vector2i) -> Vector2:
	var map = world.map
	var d: Vector2 = q - map.center(c)
	var nx := Vector2(sign(d.x) if d.x != 0.0 else 1.0, 0.0)
	var ny := Vector2(0.0, sign(d.y) if d.y != 0.0 else 1.0)
	var open_x: bool = map.in_bounds(c + Vector2i(int(nx.x), 0)) and map.move_cost_raw(c + Vector2i(int(nx.x), 0)) > 0
	var open_y: bool = map.in_bounds(c + Vector2i(0, int(ny.y))) and map.move_cost_raw(c + Vector2i(0, int(ny.y))) > 0
	if open_x and not open_y:
		return nx
	if open_y and not open_x:
		return ny
	return nx if absf(d.x) >= absf(d.y) else ny


## What its wheels can push with now (N): engine force at a crawl, as far
## as the tyres grip.
func _push_force() -> float:
	var st := stats()
	var running: bool = engine_on or (st.muscle > 0.0 and driver != null)
	if not running or (driver == null and not autopilot) or not hotwired:
		return 0.0
	var pw: float = usable_power()
	return min(pw / 1.2, st.mass * 9.81 * float(_grip().mu))


## The actors near it this tick (people and zombies it might hit).
func _near_actors() -> Array:
	if _tm.has("near") and position.distance_squared_to(_tm.near_at) < T() * T():
		return _tm.near
	var st := stats()
	var reach: float = (Vector2(st.xmax - st.xmin, st.ymax - st.ymin).length() * 0.5 + 2.5) * T()
	var mid: Vector2 = center_point()
	var near: Array = []
	for a in world.all_actors():
		if a.alive and a.position.distance_squared_to(mid) < reach * reach and not riders.has(a) and a != dragger and a.get("in_vehicle") == null:
			near.append(a)
	_tm["near"] = near
	_tm["near_at"] = position
	return near


## What the parts at the new pose run into. True if it had to stop.
func _collide(np: Vector2, nf: float) -> bool:
	var map = world.map
	var speed: float = absf(v)
	var near: Array = _near_actors()
	var lvl0: int = map.level_of(mount_cell(Vector2i.ZERO)) if map.has_levels() else 0
	var dirv: Vector2 = Vector2(cos(nf), sin(nf)) * (sign(v) if absf(v) > 0.05 else (sign(throttle) if throttle != 0.0 else 1.0))
	var xf := Transform2D(nf, np)
	var t := T()
	var many: bool = map.veh_cells.size() > cells.size()
	for e in _sample_list():
		var m: Vector2i = e[0]
		var q: Vector2 = xf * e[1]
		var c := Vector2i(floori(q.x / t), floori(q.y / t))
		if not map.in_bounds(c) or (map.has_levels() and map.level_of(c) != lvl0):
			v = 0.0
			stop_why = "edge"
			return true
		var ci: int = map.idx(c)
		# another vehicle
		if many:
			var ov = map.veh_cells.get(ci)
			if ov != null and ov != self and ov != towing and ov != tow_by and is_instance_valid(ov):
				_crash(m, speed, null, ov)
				stop_why = "vehicle"
				return true
		# walls, trees, furniture (not one it's already over: let it back out)
		var vs: int = map.veh_solid(ci)
		if vs != 0 and not _over_now(c):
			if vs == 1:
				var n := _wall_normal(q, c)
				var into: float = -dirv.dot(n)
				# glancing (or only the turn swinging a corner in): scrape
				if into < 0.6 and speed > 0.3:
					_scrape = {"n": n, "into": into, "m": m, "c": c}
					return true
				# at a crawl with the throttle on: lean on it (CBN: a
				# vehicle can push through what it's up against)
				if speed < 1.2 and throttle != 0.0:
					_push_tile(m, c)
					stop_why = tr("pushing against %s") % map.ter_id(c)
					return true
			if _crash(m, speed, c, null):
				stop_why = tr("crash %s %s %s at %.1f m/s") % [world.map.ter_id(c), world.map.fi(c).get("id", "") if world.map.has_furn(c) else "", str(c), speed]
				return true
			speed = absf(v)
	if near.is_empty():
		return false
	for m in mounts():
		var pt: Vector2 = mount_point(m, np, nf)
		# people and zombies under it
		for a in near:
			if aboard.has(a):
				continue   # standing in it: carried, not run over
			if a.alive and a.position.distance_squared_to(pt) < pow(T() * 0.6, 2):
				if speed < 0.6:
					if throttle != 0.0 and _shove(a, dirv):
						continue
					v = 0.0
					stop_why = tr("blocked by ") + str(a.get("sname") if a.get("sname") != null else a.name)
					return true   # too slow to push through
				_run_over(a, speed, pt, nf, m)
	# nobody ends up inside it because it moved onto them (when reversing
	# slowly, the hit's throw is slower than the car)
	var oldx := Transform2D(facing, position).affine_inverse()
	var newx := Transform2D(nf, np)
	for a in near:
		if aboard.has(a) or not a.alive:
			continue
		# (one that walked into its edge is pushed along too; one deep in it
		# is _find_aboard's business)
		var was_in: bool = _mount_under(oldx * a.position) != null
		var lm = _mount_under(newx.affine_inverse() * a.position)
		if lm == null:
			continue
		if not _push_out(a, lm, newx, dirv) and not was_in:
			if speed < 3.0:
				v = 0.0
				stop_why = tr("blocked by ") + str(a.get("sname") if a.get("sname") != null else a.name)
				return true
	return false


## The mount at a point in its own frame (pixels), or null.
func _mount_under(local: Vector2) -> Variant:
	var m := Vector2i(roundi(local.x / T()), roundi(local.y / T()))
	if _mp.has(m):
		return m
	return null


## Someone the new pose overlaps, moved just out of it: ahead of the end
## that's coming at them, or out the nearer side, whichever is the shorter
## step (it's never more than the distance it moved this tick, plus a
## little, so they're pushed along, not thrown). False if there's nowhere.
func _push_out(a, lm: Vector2i, newx: Transform2D, dirv: Vector2) -> bool:
	_index()
	var t := T()
	var local: Vector2 = newx.affine_inverse() * a.position / t
	var cands: Array = []
	var row_min := lm.x
	var row_max := lm.x
	var col_min := lm.y
	var col_max := lm.y
	for m in _mlist:
		if m.y == lm.y:
			row_min = mini(row_min, m.x)
			row_max = maxi(row_max, m.x)
		if m.x == lm.x:
			col_min = mini(col_min, m.y)
			col_max = maxi(col_max, m.y)
	var fwd_local: float = signf((newx.affine_inverse().basis_xform(dirv)).x)
	if fwd_local == 0.0:
		fwd_local = 1.0
	# ahead of the moving end (along its travel), then either side
	cands.append(Vector2((row_max + 0.55) if fwd_local > 0.0 else (row_min - 0.55), local.y))
	cands.append(Vector2(local.x, col_min - 0.55))
	cands.append(Vector2(local.x, col_max + 0.55))
	cands.sort_custom(func(p, q): return p.distance_squared_to(local) < q.distance_squared_to(local))
	var map = world.map
	for c in cands:
		if c.distance_to(local) > 1.25:
			continue
		var to: Vector2 = newx * (c * t)
		var tc: Vector2i = map.cell_at(to)
		# (its own cells don't count: they're where it was, not where it's going)
		if not map.in_bounds(tc) or map.move_cost_raw(tc) <= 0:
			continue
		var ov = map.veh_cells.get(map.idx(tc))
		var ob = map.veh_block.get(map.idx(tc))
		if (ov != null and ov != self) or (ob != null and ob != self):
			continue
		# (smooth: half a tile a tick at most, the rest a quick slide)
		# (with what a throw this tick adds: never more than half a tile)
		var d: Vector2 = to - a.position
		# (a tenth of a tile straight away - a slow vehicle's whole push - and
		# the rest a quick slide: a hit's throw may come on top this tick)
		var used: Array = a.get_meta("veh_push", [-1.0, 0.0])
		if float(used[0]) != world.sim_t:
			used = [world.sim_t, 0.0]
		var room: float = maxf(0.0, t * 0.1 - float(used[1]))   # (per tick, however many steps)
		used[1] = float(used[1]) + minf(d.length(), room)
		a.set_meta("veh_push", used)
		if d.length() <= room:
			a.position = to
		else:
			a.position += d.normalized() * room
			a.knock_back(d.normalized() * t * Actor.KNOCK_MAX)
		if a.has_method("clear_path"):
			a.clear_path()
		return true
	return false


## Leaning on a wall from a crawl: every half second it bashes it with
## what its wheels push (a car breaks a fence or a door, a tank a wall).
func _push_tile(_m: Vector2i, c: Vector2i) -> void:
	v = 0.0
	if _tm.has("pushed"):
		return
	_tm["pushed"] = true
	_push_acc += _tick_dt
	if _push_acc < 0.5:
		return
	_push_acc = 0.0
	var f: float = _push_force()
	if f <= 0.0:
		return
	var power: float = f / 1000.0 * float(V.cfg().get("push_bash_per_kn", 3.0))
	world.bash_tile(c, power, true)
	Sound.play("smash_fail", _material(c), world.map.center(c), 50.0, 300)
	world.noise(world.map.center(c), 10.0, 40.0)
	_burn_j(_push_force() * 0.5 * 2.0)


var _push_acc := 0.0
var _tick_dt := 0.05


## Nudging someone out of the way from a standstill: they're shoved ahead or
## aside (if its wheels push harder than they stand).
func _shove(a, dirv: Vector2) -> bool:
	var f: float = _push_force()
	var am: float = _actor_mass(a)
	if f < am * 9.81 * 1.5:
		return false
	var side: Vector2 = dirv.orthogonal()
	if (a.position - center_point()).dot(side) < 0.0:
		side = -side
	# eased along, ahead and aside (smoothly, not a jump a tick)
	for dv in [dirv * 0.6 + side * 0.5, side, dirv]:
		var to: Vector2 = a.position + dv.normalized() * 0.45 * T()
		var tc := Vector2i(floori(to.x / T()), floori(to.y / T()))
		if world.map.passable_z(tc) and world.map.veh_cells.get(world.map.idx(tc)) != self:
			a.knock_back(dv.normalized() * T() * 3.0)
			if a.has_method("clear_path"):
				a.clear_path()
			if a.get("faction") == "zombie" and randf() < 0.1:
				a.take_damage(1.0, driver)
			return true
	# nowhere to go but under it: pressed ahead
	a.knock_back(dirv * T() * 3.0)
	return true


## A crash at mount m: into tile c, or into another vehicle. True if stopped.
## Bushes and the like (RAMMABLE) go down under it and barely slow it.
func _crash(m: Vector2i, speed: float, c, other) -> bool:
	var st := stats()
	var e_kj: float = 0.5 * st.mass * speed * speed / 1000.0
	var cfgv := V.cfg()
	if c != null and world.map.rammable(c):
		var was: String = world.map.furn_id(c) if world.map.has_furn(c) else world.map.ter_id(c)
		if world.map.furn[world.map.idx(c)] == 0 and world.map.ti(c).flags.has("RAMMABLE"):
			world.map.set_ter(c, world.map.rammed_into(c))
		else:
			world.bash_tile(c, 1.0e6, true)   # (a fence, brush: what CBN's bash leaves)
		world.on_tile_rebuilt(c)
		Sound.play("smash_success", was, world.map.center(c), 55.0, 150)
		damage_mount(m, e_kj * 0.05)
		v *= float(cfgv.get("ram_bush_keep", 0.85))
		return false
	if other != null:
		return _crash_vehicle(m, other)
	if speed < 0.6:
		v = 0.0   # a bump, nothing more
		return true
	Game.dlog("vehicle", "%s crashed at %.1f m/s (%.0f kJ) into %s at %s, mount %s" % [vname, speed, e_kj,
		(world.map.furn_id(c) if world.map.has_furn(c) else world.map.ter_id(c)) if c != null else "?", str(c), str(m)])
	# the part that hits takes it, then the frame
	var hp_dmg: float = e_kj * float(cfgv.get("crash_part_per_kj", 2.0))
	if hp_dmg > 1.0:
		damage_mount(m, hp_dmg)
	var broke_through := false
	if c != null:
		var power: float = e_kj * float(cfgv.get("crash_bash_per_kj", 3.0))
		var b = world.map.bash_info_raw(c)
		if b != null and b.info.get("bash") != null:
			world.bash_tile(c, power, true)
			broke_through = world.map.veh_solid(world.map.idx(c)) == 0   # (furniture too: smashed, or it stops it)
		if speed > 1.0:
			var vol: float = clamp(40.0 + speed * 6.0, 40.0, 100.0)
			Sound.play("smash_success" if broke_through else "smash_fail", _material(c), world.map.center(c), vol, 250)
			Sound.play("smash_success", "hit_vehicle", mount_point(m), vol, 250)
			world.noise(world.map.center(c), 20.0, 80.0)
	elif other != null:
		return _crash_vehicle(m, other)
	var dv: float = speed if not broke_through else speed * 0.4
	_hurt_riders(dv)
	if broke_through:
		v *= 0.6
		return false
	v = 0.0
	return true


## Into another vehicle (CBN vehicle collisions, by mass): the two end up
## moving together (momentum kept), the energy lost goes into both, the
## lighter one taking more of it; a heavy one shoves a light one aside and
## keeps going, a light one bounces off a heavy one.
func _crash_vehicle(m: Vector2i, other) -> bool:
	var m1: float = stats().mass
	var m2: float = other.stats().mass
	var f1 := Vector2(cos(facing), sin(facing))
	var f2 := Vector2(cos(other.facing), sin(other.facing))
	var v1: Vector2 = f1 * v + slide
	var v2: Vector2 = f2 * other.v + other.slide
	var rel: Vector2 = v1 - v2
	var vf: Vector2 = (v1 * m1 + v2 * m2) / (m1 + m2)
	var lost_kj: float = 0.5 * m1 * m2 / (m1 + m2) * rel.length_squared() / 1000.0
	var per: float = float(V.cfg().get("crash_part_per_kj", 2.0))
	var om = other.mount_at_cell(mount_cell(m))
	if lost_kj > 0.5:
		damage_mount(m, lost_kj * per * m2 / (m1 + m2))
		other.damage_mount(om if om != null else Vector2i.ZERO, lost_kj * per * m1 / (m1 + m2))
	var speed: float = rel.length()
	if speed > 1.0:
		Game.dlog("vehicle", "%s and %s collided at %.1f m/s (%.0f kJ lost)" % [vname, other.vname, speed, lost_kj])
		Sound.play("smash_success", "hit_vehicle", mount_point(m), clamp(40.0 + speed * 6.0, 40.0, 100.0), 250)
		Sound.play("smash_fail", "metal", mount_point(m), 70.0, 250)
		world.noise(mount_point(m), 20.0, 80.0)
	_hurt_riders(absf((v1 - vf).length()))
	other._hurt_riders(absf((v2 - vf).length()))
	# both carry on at the shared velocity: along their wheels, the rest a slide
	var push: Vector2 = vf - v2
	other.slide += push * 0.9 + rel.normalized() * 0.3 if rel.length() > 0.1 else push
	other.v = vf.dot(f2) * 0.5
	v = vf.dot(f1) * (0.8 if m1 > m2 else 0.4)
	if absf(v) < 0.5:
		v = 0.0
	stop_why = "vehicle"
	return true


## The soundpack variant for what's at a tile (brick, concrete, metal, glass…).
func _material(c: Vector2i) -> String:
	var id: String = world.map.fi(c).get("id", "") if world.map.has_furn(c) else world.map.ter_id(c)
	for e in [["brick", "brick"], ["concrete", "concrete"], ["glass", "glass"], ["window", "glass"], ["chain", "chain_link"], ["metal", "metal"], ["steel", "metal"],
			["door", "door_wood"], ["wood", "wood_furn"], ["tree", "wood_furn"], ["log", "wood_furn"], ["plastic", "plastic"], ["wall", "t_wall"]]:
		if id.contains(e[0]):
			return e[1]
	return "metal"


## Hitting someone (CBN-style, by the collision's energy): with the reduced
## mass of the two (m1 m2 / (m1 + m2): a zombie against a car is about the
## zombie), half m v² goes into the body and into the part it hits. The part
## takes it with only a quarter of its armour's damage reduction (a soft
## blow, all over it), so an ordinary car's front boards and lights go after
## a few at speed and the frame after them; an armoured one's plating takes
## little each time but wears down. The vehicle loses momentum to every body
## (they're dragged under and thrown, about 3 times their weight's share):
## a car is soon stopped in a horde, a 5-tonne truck keeps going.
var _hit_recent := {}   # actor -> Game.time it was last hit (one hit at a time, not every tick)


func _run_over(a, speed: float, pt: Vector2, nf: float, m = null) -> void:
	var now: float = world.sim_t   # (not Game.time: that runs 86x faster)
	if now - float(_hit_recent.get(a, -99.0)) < 0.6:
		return
	if _hit_recent.size() > 64:
		_hit_recent.clear()
	_hit_recent[a] = now
	var st := stats()
	var cfgv: Dictionary = V.cfg()
	var am0: float = _actor_mass(a)
	var mu: float = st.mass * am0 / (st.mass + am0)
	var e_kj: float = 0.5 * mu * speed * speed / 1000.0
	var dmg: float = e_kj * float(cfgv.get("run_over_dmg_per_kj", 25.0))
	a.take_damage(dmg, driver)
	if m != null:
		var pd: float = e_kj * float(cfgv.get("run_over_part_per_kj", 6.0))
		if pd >= 1.0:
			damage_mount(m, pd, false, float(cfgv.get("run_over_dr_mult", 0.25)))
	if speed > 1.0:
		Sound.play("melee_hit_flesh", "default", pt, clamp(50.0 + speed * 5.0, 50.0, 100.0), 120)
		Sound.play("smash_success", "hit_vehicle", pt, 50.0, 200)
	# knocked aside
	var side: Vector2 = Vector2(cos(nf), sin(nf)).orthogonal()
	if (a.position - pt).dot(side) < 0.0:
		side = -side
	var throw_t: float = clamp(speed * 0.12 * st.mass / (st.mass + am0) * 2.0, 1.0, 3.0)
	# thrown: they slide there over a moment (jumping there made
	# zombies jitter about), out of its way, ahead and aside, at least as
	# fast as it's going (knock_tick's slowing: it carries throw_t tiles)
	var fwd := Vector2(cos(nf), sin(nf)) * signf(v if v != 0.0 else 1.0)
	# far enough aside to clear it (its half-width past where they were hit)
	var inv := Transform2D(nf, position).affine_inverse()
	var lat: float = absf((inv * a.position).y) / T()
	var half: float = maxf(absf(float(st.ymin)), absf(float(st.ymax))) + 0.5
	var clear_t: float = maxf(throw_t, half - lat + 0.9)
	var kv: Vector2 = side * T() * clear_t * Actor.KNOCK_SLOW + fwd * T() * throw_t * 0.3 * Actor.KNOCK_SLOW
	a.knock_back(kv + fwd * absf(v) * T())
	if a.has_method("clear_path"):
		a.clear_path()
	var drag: float = float(cfgv.get("run_over_drag", 3.0))
	v *= st.mass / (st.mass + am0 * drag)
	if speed > 1.5:
		world.effects.bash_hit(pt)


## Someone it hit (or that ended up under it) out from under it: the nearest
## open spot beside it, sideways from its heading, or behind it.
func _eject(a, nf: float) -> void:
	var map = world.map
	var t := T()
	var here := Vector2i(floori(a.position.x / t), floori(a.position.y / t))
	if map.veh_cells.get(map.idx(here)) != self and not _over_pose_has(here):
		return
	var side: Vector2 = Vector2(cos(nf), sin(nf)).orthogonal()
	if (a.position - center_point()).dot(side) < 0.0:
		side = -side
	var back: Vector2 = -Vector2(cos(nf), sin(nf)) * (signf(v) if v != 0.0 else 1.0)
	for d in range(1, 7):
		for dirv in [side, side + back * 0.5, back, -side]:
			var to: Vector2 = a.position + dirv.normalized() * t * float(d) * 0.75
			var tc := Vector2i(floori(to.x / t), floori(to.y / t))
			if map.in_bounds(tc) and map.passable_z(tc) and map.veh_cells.get(map.idx(tc)) != self and not _over_pose_has(tc):
				# (slid out, not snapped)
				var off: Vector2 = map.center(tc) - a.position
				a.knock_back(off * (Actor.KNOCK_SLOW + 0.5) + Vector2(cos(nf), sin(nf)) * v * t)
				return


func _over_pose_has(c: Vector2i) -> bool:
	return _over_now(c)


## Who's standing in it (not in a seat): their spot in it, so it carries them.
func _find_aboard() -> void:
	aboard.clear()
	if absf(v) < 0.01 and absf(throttle) < 0.01 and absf(steer) < 0.01:
		return
	var inv := Transform2D(facing, position).affine_inverse()
	var t := T()
	var now_t: float = world.sim_t
	for a in _near_actors():
		if not a.alive or a.get("climbing") == true or a.knock != Vector2.ZERO:
			continue
		# just hit by it: thrown clear, not carried along inside it
		if now_t - float(_hit_recent.get(a, -99.0)) < 2.0:
			var hc := Vector2i(floori(a.position.x / t), floori(a.position.y / t))
			if world.map.veh_cells.get(world.map.idx(hc)) == self:
				_eject(a, facing)
			continue
		var c := Vector2i(floori(a.position.x / t), floori(a.position.y / t))
		if world.map.veh_cells.get(world.map.idx(c)) != self:
			continue
		# a monster isn't carried along inside a moving vehicle
		# (one that crept in while it was slow is put out)
		if a.get("faction") == "zombie" and _mount_under(inv * a.position) != null:
			_eject(a, facing)
			continue
		var local: Vector2 = inv * a.position
		var m := Vector2i(roundi(local.x / t), roundi(local.y / t))
		if not mounts().has(m) or block_kind(m) != 0:
			_eject(a, facing)   # (in a wall of it: out, not carried inside it)
			continue
		aboard[a] = local


## …and carries them, turning with it.
func _carry_aboard() -> void:
	if aboard.is_empty():
		return
	var xf := Transform2D(facing, position)
	for a in aboard:
		if is_instance_valid(a) and a.alive:
			a.position = xf * aboard[a]
			if a.has_method("clear_path") and a.get("faction") == "zombie":
				pass


## Why it skidded, for the log: ice, snow, rain, gravel, speed.
func _skid_why(grip: Dictionary) -> String:
	var e = world.env
	if e != null and e.get("snow") != null and float(e.snow) > 2.0:
		return tr("on snow")
	if e != null and e.has_method("raining") and e.raining():
		return tr("on a wet road")
	if float(grip.mu) < 0.55:
		return tr("on a loose surface")
	return tr("too fast into the turn")


## Mass (kg) of someone it hits: CBN monster weight, people 80.
func _actor_mass(a) -> float:
	var mt = a.get("mtype")
	if typeof(mt) == TYPE_DICTIONARY and mt.has("weight"):
		return clamp(Units.weight_g(mt.weight) / 1000.0, 1.0, 20000.0)
	return 80.0


func _hurt_riders(dv: float) -> void:
	var lim: float = float(V.cfg().get("hurt_dv_mps", 7.0))
	if dv <= lim:
		return
	# standing in the back or the aisle, nothing to hold them: thrown about
	for a in aboard.keys():
		if not is_instance_valid(a) or not a.alive:
			continue
		var dmg0: float = (dv - lim) * 5.0
		a.take_damage(dmg0, null)
		if a.get("sname") != null and dmg0 >= 1.0:
			Game.note("other", tr("%s is thrown about in the crash.") % a.sname, Color(1, 0.6, 0.5))
	for s in riders.keys():
		if not is_instance_valid(s):
			continue
		var belts: Array = parts_at(parts[riders[s]].mount).filter(func(p): return V.has_flag(p.id, "SEATBELT") and not broken(p))
		if belts.any(func(p): return str(p.id) == "seatbelt_heavyduty" or V.pname(p.id).to_lower().contains("harness")):
			continue   # a 5-point harness holds them still
		var dmg: float = (dv - lim) * (1.0 if not belts.is_empty() else 4.0)
		if dmg >= 1.0:
			s.take_damage(dmg, null)
			Game.note("other", tr("%s is thrown about in the crash.") % s.sname, Color(1, 0.6, 0.5))


## Damage to the outermost part at a mount (armour, then what's in the
## centre, then the frame). Shock absorbers there spare the parts other
## than the frame half of a crash. Once everything there is broken, more
## wrecks the frame for good (past its durability again: gone, leaving
## scrap, maybe splitting the vehicle). A locked vehicle with an alarm
## goes off.
func damage_mount(m: Vector2i, dmg: float, bullet: bool = false, dr_mult: float = 1.0) -> void:
	if dmg <= 0.0:
		return
	if locked and Systems.has_alarm(self):
		Systems.trigger_alarm(self)
	var shock := 0.0
	if not bullet:
		for q in parts_at(m):
			if not broken(q) and V.has_flag(q.id, "SHOCK_ABSORBER"):
				shock = max(shock, clamp(V.bonus(q.id) / 100.0, 0.0, 0.8))
	var order := ["armor", "center", "on_roof", "under", "engine_block", "fuel_source", "", "axle", "roof", "structure"]
	for loc in order:
		for p in parts_at(m):
			if V.location(p.id) == loc and not broken(p):
				var mod: float = float(V.info(p.id).get("damage_modifier", 100)) / 100.0
				var d: float = dmg * mod
				if loc != "structure":
					d *= 1.0 - shock
				# armour (CBN damage_reduction) shrugs off small hits
				var dr = V.info(p.id).get("damage_reduction", {})
				if typeof(dr) == TYPE_DICTIONARY:
					d = max(0.0, d - float(dr.get("bash" if not bullet else "bullet", dr.get("all", 0))) * dr_mult)
				var was := float(p.hp)
				p.hp = max(0.0, float(p.hp) - d)
				if was > 0.0 and float(p.hp) <= 0.0:
					_part_broke(p)
				dirty()
				return
	# all broken here: wreck the frame (or whatever's left) for good
	var here := parts_at(m)
	if here.is_empty():
		return
	var tgt = structure_at(m)
	if tgt == null:
		tgt = here[0]
	tgt["wreck"] = float(tgt.get("wreck", 0.0)) + dmg
	if float(tgt.wreck) >= V.durability(tgt.id):
		Systems.destroy_part(self, tgt)


## How likely a round crossing this mount hits the vehicle instead (armour
## always, boards and doors mostly, windows and windshields sometimes).
func bullet_cover(m) -> float:
	var c := 0.0
	for p in parts_at(m):
		if broken(p):
			continue
		if V.location(p.id) == "armor":
			return 1.0
		if V.has_flag(p.id, "OBSTACLE"):
			c = max(c, 0.35 if V.has_flag(p.id, "WINDOW") or V.has_flag(p.id, "WINDSHIELD") or str(p.id).contains("windshield") else (0.0 if V.has_flag(p.id, "OPENABLE") and bool(p.get("open", false)) else 0.85))
		elif V.location(p.id) in ["engine_block", "fuel_source"]:
			c = max(c, 0.6)
	return c


## Shooting out of the vehicle with a hand-held gun (a turret is up top and
## clears it): the parts round the shooter are in the way. Armour, boards,
## doors, quarter panels and unbroken glass all take the round (the glass
## soon breaks, and then it's a clear shot through the hole); an open door
## or a bare frame doesn't.
func blocks_own_shot(m) -> bool:
	if m == null:
		return false
	for p in parts_at(m):
		if broken(p):
			continue
		if V.location(p.id) == "armor":
			return true
		if V.has_flag(p.id, "WINDOW") or V.has_flag(p.id, "WINDSHIELD") or str(p.id).contains("windshield"):
			return true
		if V.has_flag(p.id, "OBSTACLE") and not (V.has_flag(p.id, "OPENABLE") and bool(p.get("open", false))):
			return true
	return false


func _part_broke(p: Dictionary) -> void:
	if V.has_flag(p.id, "FLUIDTANK") or V.battery_kj(p.id) > 0.0:
		p.fuel = 0.0   # spilt
	world.effects.float_text(mount_point(p.mount), tr("%s breaks") % V.pname(p.id), Color(1, 0.6, 0.4))
	update_cells()


## Burns J of fuel energy (CBN energy_consumption terms), each engine its
## share, from whichever of its fuels it's burning.
func _burn_j(j: float) -> void:
	if j <= 0.0:
		return
	j *= fuel_mult()
	var running: Array = _running()
	var tot := 0.0
	for e in running:
		tot += V.energy_use(e[0].id)
	for e in running:
		var share: float = V.energy_use(e[0].id) / max(1.0, tot)
		var need: float = j * share / 1000.0 / V.fuel_kj(e[1])
		for p in parts:
			if need <= 0.0:
				break
			if broken(p) or str(p.fuel_id) != e[1] or float(p.fuel) <= 0.0:
				continue
			var take: float = min(float(p.fuel), need)
			p.fuel = float(p.fuel) - take
			need -= take


## Fuel per km at a steady speed on a road (charges or kJ), by the fuel each
## engine would burn: CBN's energy use x the share of its power it takes
## (plus idling), x trip_fuel_mult for stopping, starting and detours.
func fuel_per_km(speed: float) -> Dictionary:
	var st := stats()
	var out := {}
	var f: float = 0.5 * 1.2 * 0.45 * st.width * 1.6 * speed * speed + 0.01 * st.wheel_rr * st.mass * 9.81
	var mult: float = float(V.cfg().get("trip_fuel_mult", 1.4))
	var pw_need: float = f * speed
	var tot_pw := 0.0
	var eng: Array = []
	for p in parts:
		if not broken(p) and V.has_flag(p.id, "ENGINE") and str(V.info(p.id).get("fuel_type", "")) != "muscle":
			var ft := _engine_fuel(p)
			if ft == "":
				ft = str(V.engine_fuels(p.id)[0]) if not V.engine_fuels(p.id).is_empty() else ""
			if ft == "":
				continue
			eng.append([p, ft])
			tot_pw += _engine_power(p)
	var secs_per_km: float = 1000.0 / max(0.5, speed)
	for e in eng:
		var load: float = clamp(pw_need / max(1.0, tot_pw), 0.0, 1.0) + 0.01
		var j: float = V.energy_use(e[0].id) * load * secs_per_km * mult
		out[e[1]] = float(out.get(e[1], 0.0)) + j * fuel_mult() / 1000.0 / V.fuel_kj(e[1])
	return out


## CBN's energy use runs through our drag and rolling resistance, which are
## on the high side (a car's frontal area from its width in tiles): this
## brings a car on the road to real figures (6-8 L/100 km at 90 km/h).
static func fuel_mult() -> float:
	return float(V.cfg().get("fuel_mult", 0.45))


func _carry_riders() -> void:
	for s in riders.keys():
		if not is_instance_valid(s) or not s.alive:
			riders.erase(s)
			if s == driver:
				driver = null
			continue
		s.position = seat_pos(riders[s])
		s.moving = false


## A cart behind someone pulling it: keeps a step behind them, turning to follow.
var _grab_by = null
var _grab_off := Vector2.ZERO


## Pulled (or pushed) by hand. Under your control it's held rigidly, the way
## CBN's "grab" works: walk any way and it goes that way, pushed ahead,
## pulled behind or dragged sideways, without turning. On their own, people
## pull it along behind them by its handle.
func _follow_puller(p, dt: float) -> void:
	if p.controlled:
		if _grab_by != p:
			_grab_by = p
			_grab_off = position - p.position
		var np2: Vector2 = p.position + _grab_off
		if np2.distance_squared_to(position) < 0.01:
			return
		if not _collide_soft(np2, facing):
			position = np2
			update_cells()
		elif np2.distance_to(position) > T() * 1.5:
			Game.note("other", tr("The %s is stuck. %s lets go.") % [vname, p.sname])
			p.release_drag()
		return
	_grab_by = null
	var st := stats()
	var front := Vector2(float(st.xmax) + 0.5, (st.ymin + st.ymax) * 0.5) * T()
	var hitch: Vector2 = position + front.rotated(facing)
	if p.position.distance_to(hitch) < T() * 0.8:
		return   # slack
	var want: float = (p.position - center_point()).angle()
	var nf: float = lerp_angle(facing, want, clamp(dt * 4.0, 0.0, 1.0))
	var target: Vector2 = p.position - Vector2(cos(nf), sin(nf)) * T() * 0.7
	var np: Vector2 = target - front.rotated(nf)
	if not _collide_soft(np, nf):
		position = np
		facing = nf
		update_cells()


## Trailing a tow rope behind the vehicle towing it.
func _follow_tower(dt: float) -> void:
	var t = tow_by
	var tst: Dictionary = t.stats()
	var rear: Vector2 = t.position + Vector2(float(tst.xmin) - 1.5, (tst.ymin + tst.ymax) * 0.5).rotated(t.facing) * T()
	var st := stats()
	var front := Vector2(float(st.xmax), (st.ymin + st.ymax) * 0.5) * T()
	var want: float = (rear - center_point()).angle()
	var nf: float = lerp_angle(facing, want, clamp(dt * 2.5, 0.0, 1.0))
	var np: Vector2 = rear - front.rotated(nf)
	if np.distance_to(position) < 0.5:
		return
	if not _collide_soft(np, nf):
		position = np
		facing = nf
		update_cells()


## Pulled along slowly: just doesn't go into walls or other vehicles.
func _collide_soft(np: Vector2, nf: float) -> bool:
	var map = world.map
	var xf := Transform2D(nf, np)
	var t := T()
	var vc: Dictionary = map.veh_cells
	var many: bool = vc.size() > cells.size()
	var W: int = map.w
	var H: int = map.h
	for e in _sample_list():
		var q: Vector2 = xf * e[1]
		var cx: int = floori(q.x / t)
		var cy: int = floori(q.y / t)
		if cx < 0 or cy < 0 or cx >= W or cy >= H:
			return true
		var i: int = cy * W + cx
		if map.veh_solid(i) == 1:
			return true
		if many:
			var ov = vc.get(i)
			if ov != null and ov != self and ov != tow_by and ov != towing:
				return true
	return false


## Is tile c already under it where it stands (parked half into a hedge,
## spawned against a wall)?
func _over_now(c: Vector2i) -> bool:
	var pose := Vector3(position.x, position.y, facing)
	if _over_pose != pose:
		_over_pose = pose
		_over_cells = {}
		var xf := Transform2D(facing, position)
		var t := T()
		for e in _sample_list():
			var q: Vector2 = xf * e[1]
			_over_cells[Vector2i(floori(q.x / t), floori(q.y / t))] = true
		for m in mounts():
			var q2: Vector2 = mount_point(m)
			_over_cells[Vector2i(floori(q2.x / t), floori(q2.y / t))] = true
	return _over_cells.has(c)


var _over_pose := Vector3.INF
var _over_cells := {}


## The points collisions test (local, px): the outward corners of the
## tiles on its edge, [mount, offset] (cached).
func _sample_list() -> Array:
	if _cache.has("samples"):
		return _cache.samples
	_index()
	var out: Array = []
	var k: float = 0.44
	for m in _outer():
		for d in [Vector2(1, 1), Vector2(1, -1), Vector2(-1, 1), Vector2(-1, -1)]:
			var nx := Vector2i(m.x + int(d.x), m.y)
			var ny := Vector2i(m.x, m.y + int(d.y))
			if not _mp.has(nx) or not _mp.has(ny):
				out.append([m, (Vector2(m.x, m.y) + d * k) * T()])
	_cache["samples"] = out
	return out


var _outer_cache := {}
var _outer_n := -1


## Mounts on the vehicle's edge (a side with no mount next to it).
func _outer() -> Dictionary:
	if _outer_n == parts.size() and not _outer_cache.is_empty():
		return _outer_cache
	var ms := {}
	for p in parts:
		ms[p.mount] = true
	_outer_cache = {}
	for m in ms:
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			if not ms.has(m + d):
				_outer_cache[m] = true
				break
	_outer_n = parts.size()
	return _outer_cache


## Where it would be after `dist_px` (negative: backwards) with the wheel
## at `steer_v`, from pose (pos, face): [pos, face].
func _sim_pose(dist_px: float, steer_v: float, pos: Vector2 = position, face: float = facing) -> Array:
	var st := stats()
	var max_steer: float = _max_steer()
	var dang: float = (dist_px / T()) / st.wheelbase * tan(steer_v * max_steer) if st.wheels > 0 else 0.0
	var pivot_l := _pivot_local()
	var pivot_w: Vector2 = pos + pivot_l.rotated(face)
	var nf: float = face + dang
	var np: Vector2 = pivot_w + (pos - pivot_w).rotated(dang) + Vector2(cos(nf), sin(nf)) * dist_px
	return [np, nf]


## Would that move hit a wall, a tree or another vehicle (bushes don't
## count: it drives over them)? Checked in a few steps along the way.
func _move_blocked(dist_px: float, steer_v: float) -> bool:
	var _map = world.map
	var n: int = maxi(1, int(ceil(absf(dist_px) / (T() * 0.5))))
	for k in range(1, n + 1):
		var pose: Array = _sim_pose(dist_px * float(k) / n, steer_v)
		if _collide_soft(pose[0], pose[1]):
			return true
	return false


## The steering nearest the one wanted that doesn't run into anything in
## the next bit of road (dir: 1 forward, -1 back), or NAN if every way's shut.
func _clear_steer(want: float, dir: float) -> float:
	var look: float = max(T() * 1.5, absf(v) * time_scale() * T() * 0.7) * dir
	for st_v in [want, want * 0.5, 0.0, sign(want) if want != 0.0 else 1.0, -want * 0.3]:
		if not _move_blocked(look, st_v):
			return st_v
	return NAN


# ---------------------------------------------------------------- AI driving

## An AI driver heads for a tile, along a path, slowing for turns and
## backing up when stuck.
func _ai_drive(dt: float) -> void:
	var map = world.map
	var goal: Vector2i = ai.get("goal", Vector2i(-1, -1))
	var here := center_point()
	var hc := Vector2i(floori(here.x / T()), floori(here.y / T()))
	if goal.x < 0:
		throttle = 0.0
		brake = true
		return
	if ai.get("path", []).is_empty() or float(ai.get("repath_t", 0.0)) <= 0.0:
		ai["repath_t"] = 3.0
		ai["path"] = _plan_path(hc, goal)
	ai.repath_t = float(ai.repath_t) - dt
	var pth: Array = ai.path
	while pth.size() > 1 and here.distance_to(map.center(pth[0])) < T() * 2.5:
		pth.pop_front()
	var to: Vector2 = map.center(pth[0] if not pth.is_empty() else goal)
	var dleft: float = here.distance_to(map.center(goal))
	if pth.size() <= 1 and dleft > T() * 5.0:
		ai["blocked_t"] = float(ai.get("blocked_t", 0.0)) + dt   # no way through for something this wide
	else:
		ai["blocked_t"] = 0.0
	if dleft < T() * float(ai.get("near", 2.0)):
		throttle = 0.0
		brake = true
		ai["arrived"] = true
		return
	brake = false
	if _friend_ahead():
		# someone of ours in the way: stop and wait for them to move
		throttle = 0.0
		brake = true
		ai["yield_t"] = float(ai.get("yield_t", 0.0)) + dt
		return
	ai["yield_t"] = 0.0
	var want: float = (to - here).angle()
	var diff: float = angle_difference(facing, want)
	var max_v: float = float(ai.get("speed", V.cfg().get("ai_speed_mps", 6.0)))
	if absf(diff) > 0.6:
		max_v = min(max_v, 2.5)
	if dleft < T() * 6.0:
		max_v = min(max_v, 2.0)
	# treads: turn on the spot to face the way on
	if stats().tracked > 0 and absf(diff) > 0.5 and absf(v) < 1.0 and _can_pivot():
		throttle = 0.0
		brake = false
		steer = sign(diff)
		ai["man_t"] = 0.0
		return
	# turning round, or getting unstuck: forward and back with the wheel over
	var mt: float = float(ai.get("man_t", 0.0))
	if mt > 0.0:
		ai.man_t = mt - dt
		var md: float = float(ai.get("man_dir", -1.0))
		throttle = 0.6 * md
		# backing up: straight, mostly (a turned wheel swings the nose into
		# whatever it's stuck on); forward: full lock towards the way on
		if md < 0.0 and ai.get("man_kind", "") == "turn":
			steer = -sign(diff) if diff != 0.0 else 1.0   # backing round to face the way on
		elif md < 0.0:
			steer = -sign(diff) * 0.3 if int(ai.get("man_n", 0)) % 2 == 1 else 0.0
		else:
			steer = sign(diff) if diff != 0.0 else 1.0
		var ms: float = _clear_steer(steer, md)
		if not is_nan(ms):
			steer = ms
		if absf(v) < 0.15 and mt < float(ai.get("man_len", 1.5)) - 0.6:
			ai.man_t = 1.5   # blocked this way: the other way
			ai.man_len = 1.5
			ai.man_dir = -md
			ai["man_kind"] = "unstick"
			ai["man_n"] = int(ai.get("man_n", 0)) + 1
		return
	if absf(diff) > 2.0 and absf(v) < 1.5:
		ai["man_t"] = 1.6   # it's behind: back round
		ai["man_len"] = 1.6
		ai["man_dir"] = -1.0
		ai["man_kind"] = "turn"
		return
	if absf(v) < 0.2 and absf(throttle) > 0.0:
		ai["stuck_t"] = float(ai.get("stuck_t", 0.0)) + dt
		if float(ai.stuck_t) > 1.0:
			ai.stuck_t = 0.0
			ai["man_t"] = 1.4
			ai["man_len"] = 1.4
			ai["man_dir"] = -1.0
			ai["man_kind"] = "unstick"
			ai.repath_t = 0.0
			ai["stuck_n"] = int(ai.get("stuck_n", 0)) + 1
	else:
		ai["stuck_t"] = 0.0
	steer = clamp(diff * 2.0, -1.0, 1.0)
	throttle = 1.0 if v < max_v else (0.0 if v < max_v * 1.15 else -0.4)
	# don't steer into things: the nearest way that's clear, or back off
	var cs: float = _clear_steer(steer, 1.0)
	if is_nan(cs):
		ai["man_t"] = 1.4
		ai["man_len"] = 1.4
		ai["man_dir"] = -1.0
		ai["man_kind"] = "unstick"
		throttle = -0.4 if v > 0.5 else 0.0
		return
	if cs != steer:
		throttle = min(throttle, 0.5)
		if v > 3.0:
			throttle = -0.3
	steer = cs


## Back home, on the way to its parking spot: there (or when it can't get
## there) everyone gets out and the cargo is unloaded.
func _park_tick(dt: float) -> void:
	home.t = float(home.get("t", 0.0)) + dt
	var spot: Vector2i = home.spot
	var there: bool = center_point().distance_to(world.map.center(spot)) < T() * 1.6
	if home.get("cart", false):
		if dragger == null or there or float(home.t) > 90.0:
			var puller = dragger
			if dragger != null and (there or float(home.t) > 90.0):
				dragger.release_drag()
			_parked(puller)
		return
	if driver == null or driver.controlled:
		home = {}   # someone took over
		return
	if (ai.get("arrived", false) or there) and absf(v) < 0.3 or float(home.t) > 75.0 or float(ai.get("blocked_t", 0.0)) > 8.0:
		throttle = 0.0
		brake = true
		v = 0.0
		_parked()


func _parked(puller = null) -> void:
	_settle_in_spot(puller)
	# (whoever pulled it there stood on its spot: a step aside, off it)
	if puller != null and is_instance_valid(puller) and puller.alive and cells.has(world.map.idx(puller.cell())):
		puller.position = world.map.center(world._beside_vehicles(puller.cell()))
		puller.clear_path()
	home = {}
	ai = {}
	brake = false
	for r in riders.keys():
		unboard(r)
	var n: int = world.unload_vehicle(self)
	if n > 0:
		Game.note("other", tr("The %s is parked and unloaded (%d stacks).") % [vname, n], Color(0.7, 0.9, 1.0))


## The last bit of parking: close to its spot, it's lined up with
## it, so the whole vehicle stands in the zone rather than poking out of its
## edge (as long as the spot is still clear).
func _settle_in_spot(puller = null) -> void:
	if not home.has("at"):
		return
	var map = world.map
	var pos: Vector2 = map.center(home.at)
	var face: float = float(home.face)
	var spot_c: Vector2 = map.center(home.spot)
	if center_point().distance_to(spot_c) > T() * 4.0:
		return   # (it didn't get there)
	for m in mounts():
		var pt: Vector2 = mount_point(m, pos, face)
		var mc := Vector2i(floori(pt.x / T()), floori(pt.y / T()))
		var o = world.vehicle_at(mc)
		if not map.in_bounds(mc) or (o != null and o != self) or map.has_furn(mc) or (map.move_cost_raw(mc) <= 0 and not map.rammable(mc)):
			return
		for a in world.all_actors():
			if is_instance_valid(a) and a.alive and a != puller and a.get("in_vehicle") != self and not a in riders and a.cell() == mc:
				return
	position = pos
	facing = face
	v = 0.0
	update_cells()


## Setting out: once everyone who's getting in is in, the driver heads for
## the map edge; there (or if it can't get there) it leaves.
func _trip_tick(dt: float) -> void:
	trip.t = float(trip.get("t", 0.0)) + dt
	if str(trip.get("mode", "")) == "drag":
		return   # the one pulling it walks out (World.detach_survivor)
	var waiting := false
	for s in trip.get("members", []):
		if not is_instance_valid(s) or not s.alive or not s in world.survivors:
			continue
		var j = s.job
		if j != null and j.get("role") in ["drive", "board"] and not riders.has(s) and j.get("use") != null:
			waiting = true
	if waiting and float(trip.t) < 60.0:
		return
	if driver == null:
		if float(trip.t) > 60.0:
			Game.alert("party", tr("No one could drive the %s. The expedition is cancelled.") % vname, Color(1, 0.7, 0.5))
			world.vehicle_trip_failed(self)
		return
	if ai.is_empty() or not ai.has("goal") or ai.goal != trip.dest:
		drive_to(trip.dest, 8.0, 2.5)
		trip["drive_t"] = 0.0
	trip["drive_t"] = float(trip.get("drive_t", 0.0)) + dt
	var near_edge := false
	for m in mounts():
		var c := mount_cell(m)
		if c.y >= world.map.lh - 3 or c.x <= 1 or c.y <= 1 or c.x >= world.map.lw - 2:
			near_edge = true
	if near_edge or ai.get("arrived", false):
		world.vehicle_departed(self)
		return
	if driver.controlled:
		trip.drive_t = 0.0   # you're driving: take it to the edge yourself
		return
	if float(trip.drive_t) > float(V.cfg().get("leave_timeout_s", 60.0)) or float(ai.get("blocked_t", 0.0)) > 8.0:
		Game.alert("party", tr("The %s cannot reach the edge of the map. The expedition is cancelled.") % vname, Color(1, 0.7, 0.5))
		world.vehicle_trip_failed(self)


## Can it drive (on a path wide enough for it) from where it is to tile
## goal (or close to it: within `slack` tiles)?
func can_drive_to(goal: Vector2i, slack: float = 3.0) -> bool:
	var map = world.map
	var st := stats()
	var g: AStarGrid2D = map.vehicle_grid(int(st.width), true)
	var mid := center_point()
	var from := Vector2i(floori(mid.x / T()), floori(mid.y / T()))
	var a := _open_near(g, from, 3)
	var b := _open_near(g, goal, int(slack) + 1)
	if a.x < 0 or b.x < 0:
		return false
	if a == b:
		return true
	return not g.get_id_path(a, b, false).is_empty()


func _open_near(g: AStarGrid2D, c: Vector2i, rad: int) -> Vector2i:
	var best := Vector2i(-1, -1)
	var bd := INF
	for dy in range(-rad, rad + 1):
		for dx in range(-rad, rad + 1):
			var q: Vector2i = c + Vector2i(dx, dy)
			if world.map.in_bounds(q) and not g.is_point_solid(q) and Vector2(dx, dy).length() < bd:
				bd = Vector2(dx, dy).length()
				best = q
	return best


## A path wide enough for it (World.map.vehicle_grid), from its middle (or
## the nearest spot it fits) to the goal (or as near as it gets).
func _plan_path(from: Vector2i, goal: Vector2i) -> Array:
	var map = world.map
	var st := stats()
	# just its width; then with a tile to spare (it swings out turning, and
	# is longer than wide), if that's not much of a detour
	var wd: int = int(st.width)
	var best: Array = []
	for extra in [0, 1]:
		var g: AStarGrid2D = map.vehicle_grid(wd + extra)
		var a := _open_near(g, from, 3 + extra)
		var b := _open_near(g, goal, 4)
		if a.x < 0 or b.x < 0:
			continue
		var pth: Array = Array(g.get_id_path(a, b, extra == 0))
		if pth.is_empty():
			continue
		if a != from:
			pth.push_front(a)
		if extra == 0:
			best = pth
		elif pth[-1].distance_to(b) < 0.5 and (best.is_empty() or pth.size() <= best.size() * 1.4 + 8):
			best = pth
	if best.is_empty():
		return map.path(map.astar_z, from, goal, true)   # boxed in: the narrow way
	return best


## Is a point in the way of this vehicle (where it'll be in a second or
## two)? The way out sideways, or ZERO. ahead_s: real seconds to look ahead.
func danger_to(p: Vector2, ahead_s: float = 1.5, dir_sign: float = 0.0) -> Vector2:
	var sg: float = dir_sign if dir_sign != 0.0 else sign(v)
	if sg == 0.0:
		return Vector2.ZERO
	var st := stats()
	var dir := Vector2(cos(facing), sin(facing)) * sg
	var mid := center_point()
	var rel: Vector2 = p - mid
	var along: float = rel.dot(dir)
	var half_len: float = (float(st.xmax - st.xmin) + 1.0) * 0.5 * T()
	var look: float = absf(v) * time_scale() * T() * ahead_s + T() * 1.5
	if along < -half_len - T() * 0.3 or along > half_len + look:
		return Vector2.ZERO
	var side: Vector2 = dir.orthogonal()
	var lat: float = rel.dot(side)
	if absf(lat) > float(st.width) * 0.5 * T() + T() * 1.0:
		return Vector2.ZERO
	return side * (1.0 if lat >= 0.0 else -1.0)


## Someone of ours (not riding in it) in the way ahead, before it could stop.
func _friend_ahead() -> bool:
	var sg: float = sign(v) if absf(v) > 0.3 else sign(throttle)
	if sg == 0.0:
		return false
	var stop_s: float = absf(v) / (0.6 * 9.81) / time_scale() + 0.6   # real seconds to stop, and a margin
	# (bandits stop for bandits, and run your people down)
	var friends: Array = world.hostiles if driver != null and driver.get("hostile") else world.survivors + world.neutrals
	for a in friends:
		if not a.alive or riders.has(a) or a == dragger or a.get("in_vehicle") != null:
			continue
		if danger_to(a.position, stop_s, sg) != Vector2.ZERO:
			return true
	return false


func drive_to(c: Vector2i, speed: float = -1.0, near: float = 2.0) -> void:
	ai = {"goal": c, "path": [], "repath_t": 0.0, "near": near}
	if speed > 0.0:
		ai["speed"] = speed


# ---------------------------------------------------------------- people

func board(s, part_i: int, as_driver: bool) -> bool:
	_tm = {}
	if part_i < 0 or part_i >= parts.size():
		return false
	for o in riders:
		if riders[o] == part_i and o != s:
			return false
	riders[s] = part_i
	s.in_vehicle = self
	if as_driver:
		driver = s
	s.clear_path()
	s.position = seat_pos(part_i)
	dirty()
	Systems.roof_check(self)   # (the roof comes off the moment you're in)
	return true


func unboard(s) -> void:
	_tm = {}
	if not riders.has(s):
		return
	var m: Vector2i = parts[riders[s]].mount if riders[s] < parts.size() else Vector2i.ZERO
	riders.erase(s)
	if driver == s:
		driver = null
		throttle = 0.0
		steer = 0.0
		ai = {}
	s.in_vehicle = null
	# (from inside a locked door just opens: the locks are off now)
	if locked:
		locked = false
		dirty()
		update_cells()
	# out through the vehicle (doors open for them) to the nearest tile
	# outside it; a long way out (a big vehicle): they stand up and walk
	var map = world.map
	var c := mount_cell(m)
	var out := c
	var walk_to := Vector2i(-1, -1)
	var prev := {c: c}
	var todo: Array = [c]
	var found := Vector2i(-1, -1)
	while not todo.is_empty() and prev.size() < 400:
		var q: Vector2i = todo.pop_front()
		if q != c and not cells.has(map.idx(q)) and map.passable_s(q) and not map.is_veh_door(q):
			found = q
			break
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var n: Vector2i = q + d
			if prev.has(n) or not map.in_bounds(n):
				continue
			if not (map.passable_s(n) or map.is_veh_door(n)):
				continue
			prev[n] = q
			todo.append(n)
	if found.x >= 0:
		var steps := 0
		var k := found
		while k != c and steps < 99:
			k = prev[k]
			steps += 1
		if steps <= 3:
			out = found
		else:
			walk_to = found
	elif not map.passable_s(c):
		out = map.nearest_passable(c)
	s.position = map.center(out)
	if walk_to.x >= 0 and not s.controlled and s.has_method("give_order"):
		s.give_order(load("res://scripts/game/jobs.gd").OrderJob.new("goto", walk_to))
	dirty()


## A free seat (driver: the one with the controls), part index or -1.
func free_seat(for_driver: bool) -> int:
	var taken := {}
	for o in riders:
		taken[riders[o]] = true
	for i in parts.size():
		var p: Dictionary = parts[i]
		if broken(p) or taken.has(i) or not V.has_flag(p.id, "SEAT"):
			continue
		var has_ctrl: bool = parts_at(p.mount).any(func(o): return V.has_flag(o.id, "CONTROLS") and not broken(o))
		if for_driver == has_ctrl:
			return i
	return -1


func passengers() -> Array:
	return riders.keys().filter(func(s): return s != driver)


# ---------------------------------------------------------------- drawing

## Shown when any of it is in sight now (the fog covers what of it isn't, so
## it comes into view tile by tile, not all at once), or, standing still,
## where it was last seen. Moving out of sight it's gone from view (no
## watching it drive about through the dark).
func _update_visibility() -> void:
	if world.fog == null or world.fog.reveal_all:
		visible = true
		return
	var f = world.fog
	var now := false
	var seen := false
	for c in cells:
		var i: int = int(c)   # (cells are tile indices)
		if i < 0 or i >= f.vis.size():
			continue
		if f.vis[i] != 0:
			now = true
			break
		if f.seen[i] != 0:
			seen = true
	if now:
		_vis_known = true
		_seen_at = position
	visible = now or (_vis_known and seen and position.distance_squared_to(_seen_at) < 4.0)


var _seen_at := Vector2.INF


func _draw() -> void:
	var _p0 := Prof.t()
	_prof_draw()
	Prof.add("draw: vehicles", _p0)


func _prof_draw() -> void:
	var t := T()
	var ts = Content.tileset
	_tint_cmds.clear()
	# a sprite per direction: the one for the nearest of the four,
	# turned back by that much here (the node turns by `facing`), so it's
	# upright on screen give or take what's left of the turn
	var rota: int = 3 - _persp          # (CBN: 3 - face.dir4())
	var multi_angle: float = -_persp * PI / 2.0
	# what roofs are matched to: the most common panel on the outside
	_body_ref = ""
	if ts != null and not ts.ascii:
		var cnt := {}
		for p2 in parts:
			if Paint.tint_of(p2) != null and is_body(str(p2.id)) and not V.has_flag(p2.id, "ROOF") and V.location(p2.id) != "roof":
				for cand in _sprite_ids(str(p2.id)):
					if ts.has_tile(cand):
						cnt[cand] = int(cnt.get(cand, 0)) + 1
						break
		var bn := 0
		for k in cnt:
			if cnt[k] > bn and not str(k).contains("frame"):
				bn = cnt[k]
				_body_ref = k
		if _body_ref == "" and not cnt.is_empty():
			_body_ref = cnt.keys()[0]
	for m in mounts():
		var p = top_part(m)
		if roofed_view:
			# from outside: the roof (and what's mounted on it), like CBN
			var rp = _roof_part(m)
			if rp != null:
				p = rp
		if p == null:
			continue
		var tl := Vector2(m.x * t - t * 0.5, m.y * t - t * 0.5)
		var mod := Color.WHITE if not broken(p) else Color(0.7, 0.45, 0.4)
		var tint = Paint.tint_of(p)
		var is_roof: bool = V.has_flag(p.id, "ROOF") or V.location(p.id) == "roof"
		var is_open: bool = bool(p.get("open", false)) and V.has_flag(p.id, "OPENABLE")
		var drawn := false
		var sd: int = _seed + m.x * 7 + m.y * 13
		if ts != null and not ts.ascii:
			# the frame underneath first: some parts' sprites are overlays
			# (armour plating is see-through: alone, a Humvee's or an armoured
			# car's nose would show a hole)
			var ids: Array = _sprite_ids(str(p.id))
			var auto := _ram_shape(p, m)
			if auto != "":
				ids = ram_ids(str(p.id), auto) + ids
			if is_open:
				var opened: Array = ids.map(func(x): return str(x) + "_open")
				for cand in opened:
					if ts.has_tile(cand):
						drawn = _draw_sprite(ts, cand, tl, sd, mod, tint, rota, multi_angle)
						break
				if not drawn:
					mod = Color(mod.r, mod.g, mod.b, 0.35)   # (no open sprite: see-through)
			if not drawn and broken(p):
				# its broken look, if the tileset has one (CBN "broken"): drawn as it is
				for cand in ids:
					if ts.has_tile(str(cand) + "_broken"):
						drawn = _draw_sprite(ts, str(cand) + "_broken", tl, sd, Color.WHITE, tint, rota, multi_angle, false, false, is_roof)
						break
			if not drawn:
				for cand in ids:
					if ts.has_tile(cand):
						drawn = _draw_sprite(ts, cand, tl, sd, mod, tint, rota, multi_angle, false, false, is_roof)
						break
			# armour: its sprite is only a plate along the edge (alone, a Humvee's
			# or an armoured car's nose would look empty): the frame it's
			# bolted to under it, the plate drawn over that (black keyed out)
			if drawn and V.location(p.id) == "armor":
				var fr = structure_at(m)
				if fr != null:
					var fmod := Color.WHITE if not broken(fr) else Color(0.7, 0.45, 0.4)
					for cand in _sprite_ids(str(fr.id)):
						if ts.has_tile(cand):
							_draw_sprite(ts, cand, tl, sd, fmod, Paint.tint_of(fr), rota, multi_angle)
							break
					for cand in ids:
						if ts.has_tile(cand):
							_draw_sprite(ts, cand, tl, sd, mod, tint, rota, multi_angle, true, true)
							break
		if not drawn:
			var inf := V.info(p.id)
			var sym := str(inf.get("symbol" if not broken(p) else "broken_symbol", inf.get("symbol", "#")))
			if is_open:
				sym = "'"
			var col: Color = TilesetS.color_of(str(inf.get("color", "light_gray")))
			if tint != null:
				col = tint   # (painted: the symbol in its paint)
			draw_rect(Rect2(tl, Vector2(t, t)), Color(0.1, 0.1, 0.12, 0.85))
			# the symbol as CBN shows it for a vehicle heading east (its letters
			# made line drawing), turning with the vehicle like the sprites do,
			# so every part keeps the vehicle's own rotation
			var ch: String = ascii_symbol(sym.substr(0, 1), 0, 0)
			var font: Font = ts.ascii_font if ts != null and ts.ascii and ts.ascii_font != null else ThemeDB.fallback_font
			var fs := int(t * 0.9)
			var gw: float = font.get_string_size(ch, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			draw_set_transform(tl + Vector2(t, t) * 0.5, 0.0, Vector2.ONE)
			draw_string(font, Vector2(-gw * 0.5, t * 0.32), ch, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col * mod)
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	if _tint_layer != null:
		_tint_layer.queue_redraw()
	elif not _tint_cmds.is_empty():
		# (not while drawing: the tree mustn't change mid-draw)
		call_deferred("_tint_layer_node")


## One part's sprite: plain on the vehicle, or (painted) on the tint layer.
## roof: a roof (matched to its own shading only: roof sprites are usually
## much darker or lighter than the panels).
func _draw_sprite(ts, id: String, tl: Vector2, sd: int, mod: Color, tint, rota: int, multi_angle: float, no_bg: bool = false, keyed: bool = false, roof: bool = false) -> bool:
	if tint == null or mod.a < 1.0:
		# (unpainted, or see-through: the paint shader has no room for that)
		return ts.draw(self, id, tl, -1, sd, mod, 3, no_bg, keyed, multi_angle, rota)
	_tint_cmds.append([id, tl, sd, paint_vertex(ts, id, tint, mod, "" if roof else _body_ref), rota, no_bg, keyed, multi_angle])
	return true


## What a painted sprite is drawn with: the paint (times `mod`: a broken
## part's is darker) as the colour, and in its alpha how bright the
## sprite's paintable pixels are on average, the brightness the paint
## colour stands for (half way to the vehicle's main panel's, so parts
## keep some of their own light and shade but the body reads as one).
static func paint_vertex(ts, id: String, tint: Color, mod: Color, body_ref: String = "") -> Color:
	var ref: float = ts.paint_ref(id)
	if body_ref != "" and body_ref != id:
		var b: float = ts.paint_ref(body_ref)
		if b > 0.0 and ref > 0.0:
			ref = sqrt(ref * b)
	if ref <= 0.0:
		ref = 0.6
	return Color(tint.r * mod.r, tint.g * mod.g, tint.b * mod.b, clampf(ref, 0.03, 1.0))


const TINT_SHADER := """
shader_type canvas_item;
// Car paint. The colour drawn with is the paint; its alpha how bright
// the sprite's paintable pixels are on average. Each pixel's brightness
// against that picks a shade of the paint: the average is the paint
// itself, shade goes deeper and richer (as paint does, not greyer), light
// goes paler and the brightest get a clear-coat glint. The outline, glass
// and lamps keep their own colours (Tileset.paintable is the same test).
// A soft band of reflected sky runs across the paint, fixed on the
// screen's diagonal, so it slides over a vehicle as it moves.
varying vec4 paint;
varying vec2 world;
void vertex() {
	paint = COLOR;
	world = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
}
void fragment() {
	vec4 base = texture(TEXTURE, UV);
	vec3 c = base.rgb;
	float l = dot(c, vec3(0.2126, 0.7152, 0.0722));
	float mx = max(max(c.r, c.g), c.b);
	float mn = min(min(c.r, c.g), c.b);
	float sat = mx > 0.0 ? (mx - mn) / mx : 0.0;
	float hue = 0.0;
	if (mx > mn) {
		float d = mx - mn;
		hue = mx == c.r ? mod((c.g - c.b) / d, 6.0) : (mx == c.g ? (c.b - c.r) / d + 2.0 : (c.r - c.g) / d + 4.0);
		hue /= 6.0;
	}
	float glass = smoothstep(0.2, 0.28, sat) * step(0.5, hue) * step(hue, 0.62);
	float lamp = smoothstep(0.55, 0.65, sat) * step(0.5, mx);
	float body = smoothstep(0.07, 0.13, l) * (1.0 - max(glass, lamp));
	vec3 p = paint.rgb;
	float k = l / max(paint.a, 0.03);
	vec3 col;
	if (k < 1.0) {
		float t = clamp(k, 0.0, 1.0);
		col = pow(p, vec3(mix(1.7, 1.0, t))) * mix(0.3, 1.0, t);
	} else {
		float t = clamp((k - 1.0) * 2.2, 0.0, 1.0);
		col = mix(p, mix(p, vec3(1.0), 0.5), t);
		col = mix(col, vec3(1.0), smoothstep(1.35, 1.6, k) * 0.6);
	}
	float sheen = pow(max(0.0, sin((world.x - world.y) * 0.02)), 12.0);
	col = mix(col, vec3(0.92, 0.96, 1.0), sheen * 0.14 * smoothstep(0.7, 1.0, k));
	COLOR = vec4(mix(c, col, body), base.a);
}
"""
static var _tint_mat: ShaderMaterial = null
var _body_ref := ""   # the vehicle's main body panel's sprite (Vehicle.paint_vertex)


## The material painted parts are drawn with (shared; the vehicles screen
## uses it too).
static func tint_material() -> ShaderMaterial:
	if _tint_mat == null:
		var sh := Shader.new()
		sh.code = TINT_SHADER
		_tint_mat = ShaderMaterial.new()
		_tint_mat.shader = sh
	return _tint_mat


func _tint_layer_node() -> Node2D:
	if _tint_layer == null:
		_tint_layer = Node2D.new()
		_tint_layer.name = "Paint"
		_tint_layer.material = tint_material()
		_tint_layer.draw.connect(_draw_tinted)
		add_child(_tint_layer)
		_tint_layer.queue_redraw()
	return _tint_layer


func _draw_tinted() -> void:
	var ts = Content.tileset
	if ts == null:
		return
	for c in _tint_cmds:
		ts.draw(_tint_layer, c[0], c[1], -1, c[2], c[3], 3, c[5], c[6], c[7], c[4])


const _DIR_SYM := {
	"j": ["h\\j/h\\j/", 8], "h": ["jhjh", 4], "y": ["unby", 4], "u": ["nbyu", 4], "n": ["byun", 4], "b": ["yunb", 4],
	"^": [">v<^", 4], ">": ["v<^>", 4], "v": ["<^>v", 4], "<": ["^>v<", 4], "c": ["cXcXcXcX", 8], "X": ["XcXcXcXc", 8],
	"L": ["TRBL", 4], "R": ["BLTR", 4], "T": ["RBLT", 4], "B": ["LTRB", 4],
	"[": ["-\\[/-\\[/", 8], "]": ["-\\]/-\\]/", 8], "|": ["-\\|/-\\|/", 8], "-": ["|/-\\|/-\\", 8],
	"=": ["H=H=", 4], "H": ["=H=H", 4], "\\": ["/-\\|/-\\|", 8], "/": ["\\|/-\\|/-", 8],
}
const _SPECIAL := {"j": "│", "h": "─", "c": "┼", "y": "┌", "u": "┐", "n": "┘", "b": "└", "L": "╞", "R": "╡", "T": "╥", "B": "╨"}


## A vehicle part's ASCII symbol as CBN shows it: turned by the heading
## (dir4: 0 east … 3 north; dir8 the same in eighths), then line drawing.
static func ascii_symbol(sym: String, dir4: int, dir8: int) -> String:
	if _DIR_SYM.has(sym):
		var e: Array = _DIR_SYM[sym]
		sym = str(e[0])[(dir8 if int(e[1]) == 8 else dir4) % int(e[1])]
	return _SPECIAL.get(sym, sym)


func _roof_part(m: Vector2i):
	var here := parts_at(m)
	for loc in ["on_roof", "roof"]:
		for p in here:
			if V.location(p.id) == loc:
				return p
	for p in here:
		if V.has_flag(p.id, "ROOF"):
			return p
	return null


static var _sprite_cache := {}


## A ram of no particular shape (Bright Nights' come in one) drawn in the
## shape its place calls for: a row along the front, the back or a side,
## and the row's ends, so it joins up like one bar. "" if it's not a ram,
## already has a shape, or stands alone.
func _ram_shape(p: Dictionary, m: Vector2i) -> String:
	var pid := str(p.id)
	if not pid.begins_with("ram_") or V.info(pid).has("base_part"):
		return ""
	var body := func(d: Vector2i) -> bool: return not parts_at(m + d).is_empty()
	var ram := func(d: Vector2i) -> bool: return parts_at(m + d).any(func(q): return str(q.id).begins_with("ram_"))
	var l: bool = ram.call(Vector2i(0, -1))
	var r: bool = ram.call(Vector2i(0, 1))
	if body.call(Vector2i(-1, 0)) and not body.call(Vector2i(1, 0)):
		return "horizontal_front" if l and r else ("nw" if r else ("ne" if l else ""))
	if body.call(Vector2i(1, 0)) and not body.call(Vector2i(-1, 0)):
		return "horizontal_rear" if (l and r) or not (l or r) else ("sw" if r else "se")
	if body.call(Vector2i(0, 1)) and not body.call(Vector2i(0, -1)):
		return "vertical_left"
	if body.call(Vector2i(0, -1)) and not body.call(Vector2i(0, 1)):
		return "vertical_right"
	return ""


## The sprites to try for a ram in that shape: the shape, then the plain
## row it's the end of (a tileset may only draw the rows).
static func ram_ids(pid: String, shape: String) -> Array:
	var out: Array = ["vp_%s_%s" % [pid, shape]]
	var row := {"nw": "horizontal_front", "ne": "horizontal_front", "sw": "horizontal_rear", "se": "horizontal_rear"}
	if row.has(shape):
		out.append("vp_%s_%s" % [pid, row[shape]])
	return out


func _sprite_ids(pid: String) -> Array:
	if _sprite_cache.has(pid):
		return _sprite_cache[pid]
	var out: Array = ["vp_" + pid]
	var inf := V.info(pid)
	if inf.has("base_part"):
		var bp := str(inf.base_part)
		if bp.begins_with("ram_"):
			out = ram_ids(bp, pid.substr(bp.length() + 1))
		out.append("vp_" + bp)
	var cf := str(inf.get("copy-from", ""))
	if cf != "":
		out.append("vp_" + cf)
	if inf.has("looks_like"):
		out.append("vp_" + str(inf.looks_like))
	var it := V.part_item(pid)
	if it != "":
		out.append(it)
	_sprite_cache[pid] = out
	return out


# ---------------------------------------------------------------- save

func to_data() -> Dictionary:
	var ps: Array = []
	for p in parts:
		var o: Dictionary = p.duplicate(true)
		o.mount = [p.mount.x, p.mount.y]
		ps.append(o)
	var rd: Array = []
	for r in riders:
		if is_instance_valid(r) and world != null and r in world.survivors:
			rd.append([world.survivors.find(r), riders[r], r == driver])
	var ts: Array = []
	for t in tasks:
		ts.append({"what": t.what, "pid": t.pid, "mount": [t.mount.x, t.mount.y], "part": parts.find(t.part_ref),
			"amount": int(t.req.components[0][0][1]) if t.what == "refuel" else 0,
			"choice": t.choice.duplicate(), "delivered": t.delivered.duplicate(), "progress": t.progress})
	return {"name": vname, "proto": proto, "uid": uid, "parts": ps, "pos": [position.x / _tt(), position.y / _tt()], "tiles": _tt() != 1.0, "facing": facing,
		"riders": rd, "tasks": ts, "drag": world.survivors.find(dragger) if dragger != null and world != null else -1,
		"home": [home.spot.x, home.spot.y, 1 if home.get("cart", false) else 0] if not home.is_empty() else [],
		"run_parked": run_parked, "locked": locked, "hotwired": hotwired, "racked": racked.duplicate(true), "powered": powered, "bandit": bandit,
		"park_zone": park_zone,
		"tows": towing.uid if towing != null and is_instance_valid(towing) else 0}


## After loading: who sits where, and the queued work.
func restore_links(d: Dictionary) -> void:
	for r in d.get("riders", []):
		var i := int(r[0])
		if i >= 0 and i < world.survivors.size() and int(r[1]) < parts.size():
			board(world.survivors[i], int(r[1]), bool(r[2]))
	var di := int(d.get("drag", -1))
	if di >= 0 and di < world.survivors.size():
		world.survivors[di].start_drag(self)
	var hm: Array = d.get("home", [])
	if hm.size() >= 3:
		home = {"spot": Vector2i(int(hm[0]), int(hm[1])), "t": 0.0, "cart": int(hm[2]) == 1}
		if not home.cart and driver != null:
			drive_to(home.spot, 4.0, 1.2)
	for o in d.get("tasks", []):
		var pi := int(o.get("part", -1))
		var pref = parts[pi] if pi >= 0 and pi < parts.size() else null
		if str(o.what) in ["remove", "repair"] and pref == null:
			continue
		var t = world.queue_vehicle_task(self, str(o.what), str(o.pid), Vector2i(int(o.mount[0]), int(o.mount[1])), pref, int(o.get("amount", 0)))
		t.choice = o.get("choice", {})
		t.delivered = o.get("delivered", {})
		t.progress = float(o.get("progress", 0.0))


func from_data(d: Dictionary) -> void:
	vname = str(d.get("name", "Vehicle"))
	proto = str(d.get("proto", ""))
	uid = int(d.get("uid", 0))
	parts.clear()
	for o in d.get("parts", []):
		var p: Dictionary = o.duplicate(true)
		p.mount = Vector2i(int(o.mount[0]), int(o.mount[1]))
		if Content.vehicle_parts.has(str(p.id)):
			parts.append(p)
	# (in tiles, switching to a tileset with another tile size used
	# to put every vehicle somewhere else, or off the map in ASCII)
	var pp = d.get("pos", [0, 0])
	var sc: float = 1.0
	if bool(d.get("tiles", false)) and world != null and world.map != null:
		sc = T()
	position = Vector2(float(pp[0]), float(pp[1])) * sc
	facing = float(d.get("facing", 0.0))
	locked = bool(d.get("locked", false))
	hotwired = bool(d.get("hotwired", true))
	run_parked = bool(d.get("run_parked", false))
	racked = d.get("racked", []).duplicate(true)
	powered = bool(d.get("powered", true))
	bandit = bool(d.get("bandit", false))
	park_zone = int(d.get("park_zone", -1))
	# an older save: one colour for the whole body
	var old := str(d.get("paint", ""))
	if old != "":
		dirty()
		var olds := {"red": "a02020", "blue": "2a4fa0", "green": "2f7a35", "yellow": "e0c020", "orange": "d0681c",
			"white": "e8e8e8", "black": "202024", "brown": "6a4426", "olive": "5a6036", "purple": "6a2e8a", "teal": "1f7d7d", "pink": "e07aa8"}
		if olds.has(old):
			for p in Paint.targets(self):
				p["tint"] = Color.html(olds[old])
	dirty()
