## A vehicle's systems beyond moving (CBN vehicle.cpp, vehicle_use.cpp,
## vehicle_part.cpp): electrics and batteries, starting the engine, lights
## and cameras, the roof, fridges and heaters, liquids in tanks (funnels,
## faucets, purifiers, siphoning, gas pumps), leaks, fire and explosions,
## parts wrecked for good (and the vehicle split in two), locks, alarms and
## hotwiring, bike racks, farm implements and the scoop, and automatic
## turrets (a "cpu" gunner per turret, as CBN does it).
extends RefCounted

const V = preload("res://scripts/vehicles/vehicles.gd")
const Farming = preload("res://scripts/game/farming.gd")
const Supplies = preload("res://scripts/game/supplies.gd")
const Devices = preload("res://scripts/game/devices.gd")
const ItemGroups = preload("res://scripts/core/itemgroups.gd")
const Needs = preload("res://scripts/game/needs.gd")


static func cfg() -> Dictionary:
	return V.cfg()


# ---------------------------------------------------------------- the tick

## Every frame, from the vehicle's own tick: electrics (once a second),
## the alarm, implements while it moves, fire and leaks, turrets.
static func tick(vh, dt: float) -> void:
	vh.sys_t -= dt
	if vh.sys_t <= 0.0:
		var real: float = 1.0 - vh.sys_t
		vh.sys_t = 1.0
		electrics(vh, real * Game.clock_scale)
		hazards(vh, real)
	# (every tick, once a second left the roof on a moment after
	# you got in)
	_roof_check(vh)
	if vh.alarm_t > 0.0:
		_alarm_tick(vh, dt)
	if absf(vh.v) > 0.4:
		implements(vh)
	turrets_tick(vh, dt)


# ---------------------------------------------------------------- switches

static func is_on(p: Dictionary) -> bool:
	return bool(p.get("on", false))


## Switchable parts by group (only groups the vehicle has).
static func groups(vh) -> Dictionary:
	if vh._cache.has("groups"):
		return vh._cache.groups
	var out := {}
	for p in vh.parts:
		if vh.broken(p):
			continue
		var g := V.switch_group(str(p.id))
		if g != "":
			if not out.has(g):
				out[g] = []
			out[g].append(p)
	vh._cache["groups"] = out
	return out


static func group_on(vh, g: String) -> bool:
	for p in groups(vh).get(g, []):
		if is_on(p):
			return true
	return false


static func set_group(vh, g: String, on: bool) -> void:
	for p in groups(vh).get(g, []):
		p["on"] = on
	if g in ["headlights", "floodlights", "interior lights"] and vh.world.lighting != null:
		vh.world.lighting.mark_dirty()
	if g == "cameras" and vh.world.fog != null:
		vh.world.fog.dirty = true


## Something switched on that needs power (and the batteries have it).
static func working(vh, p: Dictionary) -> bool:
	return is_on(p) and not vh.broken(p) and (vh.powered or V.epower(str(p.id)) >= 0.0)


# ---------------------------------------------------------------- electrics

static func battery_left(vh) -> float:
	var t := 0.0
	for p in _batteries(vh):
		if not vh.broken(p) and str(p.fuel_id) == "battery":
			t += float(p.fuel)
	return t


static func _batteries(vh) -> Array:
	if not vh._cache.has("batteries"):
		vh._cache["batteries"] = vh.parts.filter(func(p): return str(p.fuel_id) == "battery" or V.battery_kj(str(p.id)) > 0.0)
	return vh._cache.batteries


static func battery_cap(vh) -> float:
	return vh.fuel_capacity("battery")


## Takes kJ from the batteries; returns what it couldn't.
static func drain(vh, kj: float) -> float:
	for p in _batteries(vh):
		if kj <= 0.0:
			break
		if vh.broken(p) or str(p.fuel_id) != "battery":
			continue
		var t: float = min(float(p.fuel), kj)
		p.fuel = float(p.fuel) - t
		kj -= t
	return kj


## Puts kJ into the batteries; returns what didn't fit.
static func charge(vh, kj: float) -> float:
	for p in _batteries(vh):
		if kj <= 0.0:
			break
		if vh.broken(p) or str(p.fuel_id) != "battery":
			continue
		var room: float = V.battery_kj(str(p.id)) - float(p.fuel)
		var t: float = clamp(kj, 0.0, max(0.0, room))
		p.fuel = float(p.fuel) + t
		kj -= t
	return kj


## Power made and used now (W): {make, use, parts: {group: W}}.
static func power_balance(vh) -> Dictionary:
	var world = vh.world
	var make := 0.0
	var use := 0.0
	var sun: float = 0.0
	if world.lighting != null:
		sun = clamp(world.lighting.daylight() / 100.0, 0.0, 1.0)
	if world.env != null and (world.env.raining() or world.env.snowing()):
		sun *= 0.3
	var wind: float = 0.35 + 0.35 * sin(Game.time / 3600.0 * 0.7 + float(vh.uid % 100)) + (0.3 if world.env != null and world.env.raining() else 0.0)
	if not vh._cache.has("elec_parts"):
		vh._cache["elec_parts"] = vh.parts.filter(func(p): return V.epower(str(p.id)) != 0.0 or V.has_flag(str(p.id), "ALTERNATOR") or V.has_flag(str(p.id), "RECHARGE") or V.has_flag(str(p.id), "TURRET_CONTROLS"))
	for p in vh._cache.elec_parts:
		if vh.broken(p):
			continue
		var pid := str(p.id)
		var ep := V.epower(pid)
		if V.has_flag(pid, "ALTERNATOR"):
			if vh.engine_on:
				make += max(ep, 0.0) if ep > 0.0 else 500.0
			continue
		if V.has_flag(pid, "SOLAR_PANEL"):
			if not world.map.indoors(vh.mount_cell(p.mount)):
				make += ep * sun
			continue
		if V.has_flag(pid, "WIND_TURBINE"):
			make += ep * clamp(wind, 0.0, 1.0)
			continue
		if V.has_flag(pid, "WATER_WHEEL"):
			var c: Vector2i = vh.mount_cell(p.mount)
			if world.map.in_bounds(c) and (world.map.ti(c).flags.has("SWIMMABLE") or world.map.ter_id(c).contains("water")):
				make += ep
			continue
		if V.has_flag(pid, "REACTOR"):
			if is_on(p) and float(p.fuel) > 0.0:
				make += ep
			continue
		if V.has_flag(pid, "ENGINE"):
			if vh.engine_on and ep < 0.0:
				use += -ep
			continue
		if V.has_flag(pid, "TURRET_CONTROLS"):
			for t in vh.parts_at(p.mount):
				if V.has_flag(str(t.id), "TURRET") and bool(t.get("auto", true)):
					use += -ep
					break
			continue
		if ep < 0.0 and is_on(p):
			use += -ep
		# (a battery charger's draw is taken by _recharge as it
		# charges; counting it here too drained the batteries for nothing,
		# and ate a solar panel's output with nothing on the charger)
	return {"make": make, "use": use}


## Static power over `gs` game seconds: what's made goes into the
## batteries, what's on comes out; flat batteries switch nothing off but
## nothing works (CBN: the parts just stop).
static func electrics(vh, gs: float) -> void:
	var b := power_balance(vh)
	var net: float = float(b.make) - float(b.use)
	if float(b.make) == 0.0 and float(b.use) == 0.0:
		# nothing on, nothing charging: only whether there's charge (cheap)
		vh.power_net = 0.0
		var was0: bool = vh.powered
		vh.powered = battery_left(vh) > 0.5
		if was0 != vh.powered and vh.world.lighting != null:
			vh.world.lighting.mark_dirty()
		return
	vh.power_net = net
	var kj: float = net * gs / 1000.0
	if kj > 0.0:
		var left: float = charge(vh, kj)
		var g = vh.world.get("grid")
		if left > 0.0 and g != null and g.is_linked(vh) and g.linked_vehicles().has(vh):
			left = g.store(left)   # plugged in: what its batteries can't take goes into the grid's
		if vh.run_parked and vh.engine_on and vh.driver == null:
			# a generator running parked: what it puts in, it burns (CBN:
			# alternator load on the engine, at engine efficiency)
			vh._burn_j((kj - left) * 1000.0 / maxf(0.05, float(Content.balance().get("power", {}).get("generator_efficiency", 0.3))))
	elif kj < 0.0:
		drain(vh, -kj)
	var was: bool = vh.powered
	vh.powered = battery_left(vh) > 0.5 or net >= 0.0
	if was != vh.powered and vh.world.lighting != null:
		vh.world.lighting.mark_dirty()
	# the minireactor burns plutonium (CBN: a charge per 100 kJ or so)
	for p in vh._cache.get("elec_parts", vh.parts):
		if vh.broken(p):
			continue
		var pid := str(p.id)
		if V.has_flag(pid, "REACTOR") and is_on(p) and float(p.fuel) > 0.0:
			p.fuel = max(0.0, float(p.fuel) - V.epower(pid) * gs / 1000.0 / max(1.0, V.fuel_kj(str(p.fuel_id)) * 1000.0))
		if V.has_flag(pid, "RECHARGE") and working(vh, p):
			_recharge(vh, p, gs)
		if V.has_flag(pid, "WATER_PURIFIER") and working(vh, p):
			_purify(vh, gs)
	# stereo and chimes: heard (and liked, or not) around it
	if vh.powered:
		if group_on(vh, "stereo"):
			vh.world.noise(vh.center_point(), 12.0, 40.0)
			for s in vh.riders.keys():
				if is_instance_valid(s) and gs > 0.0:
					Needs.add_morale(s, "morale_music", 3.0, 1.0)
		if group_on(vh, "chimes"):
			vh.world.noise(vh.center_point(), 30.0, 60.0)
			if gs > 0.0 and randi() % 3 == 0:
				Sound.play("vehicle", "chimes", vh.center_point(), 80.0, 4000)


## Battery chargers (RECHARGE): fill battery charges in their cargo (CBN:
## a charge is a kJ) up to what the rechargeable cells there hold.
static func _recharge(vh, p: Dictionary, gs: float) -> void:
	var Power = load("res://scripts/game/power.gd")
	var budget: float = V.bonus(str(p.id)) * gs / 1000.0
	for it in p.items:
		if budget < 1.0:
			break
		if not Power.rechargeable(it):
			continue
		var missing: int = Power.capacity(it) - Power.charge(it)
		if missing <= 0:
			continue
		var want: float = minf(float(missing), budget)
		var got: float = want - drain(vh, want)
		if got < 1.0:
			break
		it["loaded"] = Power.charge(it) + int(got)
		budget -= got


## A water purifier: water in the tanks comes out clean (CBN: a charge of
## power per litre, roughly).
static func _purify(vh, gs: float) -> void:
	var lph: float = 20.0
	for p in vh.parts:
		if vh.broken(p) or str(p.fuel_id) != "water" or float(p.fuel) <= 0.0:
			continue
		var ml: float = min(float(p.fuel), lph * 1000.0 * gs / 3600.0)
		p.fuel = float(p.fuel) - ml
		if float(p.fuel) <= 0.0:
			p.fuel_id = "water_clean"
			p.fuel = ml
		else:
			_put_liquid(vh, "water_clean", ml, p)


# ---------------------------------------------------------------- the engine

## Turning a combustion engine over (CBN vehicle::start_engine): the
## starter draws on the batteries (more when cold or damaged), a cold or
## wrecked engine may not catch (diesels, E_COLD_START, most of all).
## Returns seconds until it runs, or -1 if it won't start (why in
## engine_fail_msg).
static func start_engine(vh) -> float:
	var world = vh.world
	var temp: float = world.env.temperature if world.env != null else 15.0
	var secs := 0.0
	var draw := 0.0
	var fail := 0.0
	var combustion := false
	for p in vh.parts:
		if vh.broken(p) or not V.has_flag(str(p.id), "ENGINE") or vh._engine_fuel(p) == "":
			continue
		var pid := str(p.id)
		var ft: String = vh._engine_fuel(p)
		if ft == "battery" or ft == "muscle" or V.has_flag(pid, "E_STARTS_INSTANTLY"):
			continue
		combustion = true
		var dmg: float = 1.0 - float(p.hp) / V.durability(pid)
		var pw: float = vh._engine_power(p)
		# CBN cold factor: how far below 20 C (diesels hate it)
		var cold: float = clamp((20.0 - temp) / 40.0, 0.0, 1.0)
		if not V.has_flag(pid, "E_COLD_START"):
			cold *= 0.25
		secs = max(secs, (pw / 6000.0 + 100.0 * dmg + 100.0 / tanh(1.0 - min(cold, 0.9))) / 100.0)
		draw += pw / 1000.0 * (1.0 + dmg / 2.0 + cold * 5.0) * 0.1
		fail = max(fail, dmg * 0.5 + cold * 0.6 - 0.15)
	if not combustion:
		return 0.0
	if battery_left(vh) < draw:
		vh.engine_fail_msg = Lang.t("the battery is dead")
		_fail_text(vh, Lang.t("the starter clicks (dead battery)"))
		# CBN: not enough in the battery to turn it over
		Sound.play("vehicle", "engine_multi_click_fail" if battery_left(vh) > 0.0 else "engine_single_click_fail", vh.center_point(), 70.0, 1500)
		return -1.0
	drain(vh, draw)
	if randf() < fail:
		vh.engine_fail_msg = Lang.t("the engine will not start (too cold)") if temp < 5.0 else Lang.t("the engine sputters")
		_fail_text(vh, vh.engine_fail_msg)
		# CBN: a damaged engine clanks, a cold (or starved) one stutters
		Sound.play("vehicle", "engine_stutter_fail" if temp < 5.0 else "engine_clanking_fail", vh.center_point(), 75.0, 1500)
		return -1.0
	vh.engine_fail_msg = ""
	return clamp(secs, 0.2, 4.0)


static func _fail_text(vh, t: String) -> void:
	vh.world.effects.float_text(vh.center_point(), t, Color(1, 0.75, 0.45))


# ---------------------------------------------------------------- lights and cameras

## Light sources now: [[cell, lum, angle (or NAN for all round), half width]].
static func lights(vh) -> Array:
	var out: Array = []
	if not vh.powered:
		return out
	if not vh._cache.has("light_parts"):
		var lp: Array = []
		for p in vh.parts:
			for f in V.LIGHT_FLAGS:
				if V.has_flag(str(p.id), f):
					lp.append(p)
					break
		vh._cache["light_parts"] = lp
	for p in vh._cache.light_parts:
		if vh.broken(p) or not is_on(p):
			continue
		var pid := str(p.id)
		var lum := V.light_lum(pid)
		if lum <= 0.0:
			if V.has_flag(pid, "WIDE_CONE_LIGHT") or V.has_flag(pid, "HALF_CIRCLE_LIGHT"):
				lum = 300.0
			else:
				continue
		var c: Vector2i = vh.mount_cell(p.mount)
		var dir: float = vh.facing + float(p.get("dir", 0.0))
		if V.has_flag(pid, "CONE_LIGHT"):
			out.append([c, lum, dir, deg_to_rad(22.0)])
		elif V.has_flag(pid, "WIDE_CONE_LIGHT"):
			out.append([c, lum, dir, deg_to_rad(45.0)])
		elif V.has_flag(pid, "HALF_CIRCLE_LIGHT"):
			out.append([c, lum, dir, deg_to_rad(90.0)])
		else:
			out.append([c, lum, NAN, PI])
	return out


## Camera mounts working now (more eyes for the fog of war).
static func cameras(vh) -> Array:
	var out: Array = []
	if not vh.powered or not has_part_flag(vh, "CAMERA"):
		return out
	for p in vh.parts:
		if not vh.broken(p) and V.has_flag(str(p.id), "CAMERA") and is_on(p):
			out.append(vh.mount_cell(p.mount))
	return out


## Parts at a mount you can't see through: OPAQUE boards, closed curtains
## and opaque doors.
static func opaque_at(vh, m: Vector2i) -> bool:
	for p in vh.parts_at(m):
		if vh.broken(p) or not V.has_flag(str(p.id), "OPAQUE"):
			continue
		if V.has_flag(str(p.id), "OPENABLE") and bool(p.get("open", false)):
			continue
		return true
	return false


# ---------------------------------------------------------------- the roof

static func roof_at(vh, m: Vector2i) -> bool:
	for p in vh.parts_at(m):
		if not vh.broken(p) and (V.has_flag(str(p.id), "ROOF") or V.location(str(p.id)) == "roof"):
			return true
	return false


## The vehicle covering a tile with its roof, or null.
static func roof_over(world, c: Vector2i):
	if world.map.veh_cells.is_empty() or not world.map.in_bounds(c):
		return null
	var vh = world.map.veh_cells.get(world.map.idx(c))
	if vh == null or not is_instance_valid(vh):
		return null
	var m = vh.mount_at_cell(c)
	if m != null and roof_at(vh, m):
		return vh
	return null


## Warmth (C) a vehicle gives someone on a tile under its roof: a roof
## keeps the wind off; a space heater, running, a lot more.
static func warmth_at(world, c: Vector2i) -> float:
	var vh = roof_over(world, c)
	if vh == null:
		return 0.0
	var w := 0.0
	for p in vh.parts:
		if V.has_flag(str(p.id), "SPACE_HEATER") and working(vh, p):
			w = max(w, V.bonus(str(p.id)) * 1.5)
	return w


## Drawn with its roof on when nobody is in it (CBN shows the roof from
## outside, the inside once you're in).
static func roof_check(vh) -> void:
	_roof_check(vh)


static func _roof_check(vh) -> void:
	var inside: bool = not vh.riders.is_empty()
	if not inside:
		for s in vh.world.survivors:
			if s.alive and vh.world.map.in_bounds(s.cell()) and vh.cells.has(vh.world.map.idx(s.cell())):
				inside = true
				break
	var want: bool = not inside
	if want != vh.roofed_view:
		vh.roofed_view = want
		vh.queue_redraw()


# ---------------------------------------------------------------- liquids

## Tanks holding a liquid (any FLUIDTANK, fuel or water).
static func tanks(vh) -> Array:
	return vh.parts.filter(func(p): return not vh.broken(p) and V.tank_ml(str(p.id)) > 0.0)


## Puts ml of a liquid into tanks that hold it (or are empty); returns what
## didn't fit.
static func _put_liquid(vh, id: String, ml: float, skip = null) -> float:
	for pass_i in 2:
		for p in tanks(vh):
			if ml <= 0.0 or p == skip:
				continue
			var same: bool = str(p.fuel_id) == id and pass_i == 0
			var empty: bool = pass_i == 1 and (str(p.fuel_id) == "" or float(p.fuel) <= 0.0)
			if not same and not empty:
				continue
			p.fuel_id = id
			var room: float = V.tank_ml(str(p.id)) - float(p.fuel)
			var t: float = clamp(ml, 0.0, max(0.0, room))
			p.fuel = float(p.fuel) + t
			ml -= t
	return ml


## Rain caught by funnels runs into a water tank (CBN FUNNEL).
static func collect_rain(vh, hours: float) -> void:
	var n := 0
	for p in vh.parts:
		if not vh.broken(p) and V.has_flag(str(p.id), "FUNNEL"):
			n += 1
	if n == 0 or vh.world.env == null or not vh.world.env.raining():
		return
	var lph: float = float(Content.balance().get("supplies", {}).get("rain_l_per_hour", 4.0))
	_put_liquid(vh, "water_clean", lph * 1000.0 * hours * n)


## Drains a tank into the containers someone carries and those on the
## ground beside it (a faucet, or a hose to siphon with). Returns ml moved.
static func drain_tank(vh, p: Dictionary, s) -> int:
	var id := str(p.fuel_id)
	if id == "" or id == "battery" or float(p.fuel) <= 0.0 or not Content.items.has(id):
		return 0
	var moved := 0
	var per: float = max(1.0, Content.item_volume_ml(id, 1))
	if s != null:
		var k: int = mini(int(float(p.fuel) / per), Supplies.room_charges(s.inventory, id))
		if k > 0:
			s.inventory_add({"id": id, "n": k})
			p.fuel = float(p.fuel) - k * per
			moved += int(k * per)
	var map = vh.world.map
	var at: Vector2i = s.cell() if s != null else vh.mount_cell(p.mount)
	for d in [Vector2i.ZERO, Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		var c: Vector2i = at + d
		if float(p.fuel) < per or not map.in_bounds(c):
			break
		var k2: int = Supplies.fits(map, c, id, int(float(p.fuel) / per))
		if k2 > 0:
			map.add_item(c, {"id": id, "n": k2})
			p.fuel = float(p.fuel) - k2 * per
			moved += int(k2 * per)
	if float(p.fuel) < 1.0:
		p.fuel = 0.0
	vh.dirty()
	return moved


## Pours fuel from one vehicle into another (a hose). Returns ml.
static func siphon(from_vh, to_vh, id: String) -> int:
	var moved := 0.0
	for p in tanks(from_vh):
		if str(p.fuel_id) != id or float(p.fuel) <= 0.0:
			continue
		var left: float = _put_liquid(to_vh, id, float(p.fuel))
		moved += float(p.fuel) - left
		p.fuel = left
	from_vh.dirty()
	to_vh.dirty()
	return int(moved)


## Gas pumps near the vehicle: [[cell, {fuel, ml}]] (CBN gas station pumps
## hold 10-50 L of gasoline or diesel; they still work here).
static func pumps_near(vh, r: int = 4) -> Array:
	var out: Array = []
	var map = vh.world.map
	var seen := {}
	for m in vh.mounts():
		var mc: Vector2i = vh.mount_cell(m)
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var c: Vector2i = mc + Vector2i(dx, dy)
				if not map.in_bounds(c) or seen.has(c):
					continue
				seen[c] = true
				var tid: String = map.ter_id(c)
				if not (tid.begins_with("t_gas_pump") or tid.begins_with("t_diesel_pump")):
					continue
				var pd := pump_at(map, c)
				if float(pd.ml) > 0.0:
					out.append([c, pd])
	return out


static func is_pump(map, c: Vector2i) -> bool:
	if not map.in_bounds(c):
		return false
	var tid: String = map.ter_id(c)
	return tid.begins_with("t_gas_pump") or tid.begins_with("t_diesel_pump")


## What a pump holds: {fuel, ml} (made up the first time, as CBN does).
static func pump_at(map, c: Vector2i) -> Dictionary:
	var i: int = map.idx(c)
	if not map.pump_fuel.has(i):
		var tid: String = map.ter_id(c)
		map.pump_fuel[i] = {"fuel": "diesel" if tid.contains("diesel") else ("gasoline" if randf() < 0.8 else "diesel"), "ml": randf_range(10000.0, 50000.0)}
	return map.pump_fuel[i]


## Fills containers from a pump: the survivor's (cans, jerrycans), then
## empty ones on the ground beside them. Returns ml.
static func pump_into_containers(map, c: Vector2i, s) -> int:
	var pd := pump_at(map, c)
	var id := str(pd.fuel)
	if not Content.items.has(id) or float(pd.ml) <= 0.0:
		return 0
	var per: float = max(1.0, Content.item_volume_ml(id, 1))
	var moved := 0
	var k: int = mini(int(float(pd.ml) / per), Supplies.room_charges(s.inventory, id))
	if k > 0:
		s.inventory_add({"id": id, "n": k})
		pd.ml = float(pd.ml) - k * per
		moved += int(k * per)
	var at: Vector2i = s.cell()
	for d in [Vector2i.ZERO, Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		var q: Vector2i = at + d
		if float(pd.ml) < per or not map.in_bounds(q):
			break
		var k2: int = Supplies.fits(map, q, id, int(float(pd.ml) / per))
		if k2 > 0:
			map.add_item(q, {"id": id, "n": k2})
			pd.ml = float(pd.ml) - k2 * per
			moved += int(k2 * per)
	if float(pd.ml) < 1.0:
		pd.ml = 0.0
	return moved


## Fills the tanks from a pump; returns ml.
static func fill_from_pump(vh, pump: Dictionary) -> int:
	var id := str(pump.fuel)
	if not vh.stats().fuel_types.has(id):
		return 0   # (not what its engines burn)
	var have: float = float(pump.ml)
	var left: float = _put_liquid(vh, id, have)
	pump.ml = left
	vh.dirty()
	return int(have - left)


# ---------------------------------------------------------------- hazards

## Fire on its tiles burns parts; damaged tanks leak; a burning tank with
## fuel in it may go up (CBN vehicle::explode_fuel).
static func hazards(vh, secs: float) -> void:
	var world = vh.world
	var map = world.map
	if not vh._cache.has("hazard_parts"):
		vh._cache["hazard_parts"] = vh.parts.filter(func(p): return V.tank_ml(str(p.id)) > 0.0)
	var fire_near := false
	if world.fields != null and world.fields.fires > 0:
		for m in vh.mounts():
			var c0: Vector2i = vh.mount_cell(m)
			if map.in_bounds(c0) and world.fields.intensity(c0, "fd_fire") > 0:
				fire_near = true
				break
	if not fire_near:
		# no fire on it: only leaking tanks to see to
		for p in vh._cache.hazard_parts:
			if float(p.fuel) > 0.0 and float(p.hp) < V.durability(str(p.id)) * 0.5:
				var lost: float = min(float(p.fuel), (1.0 - float(p.hp) / V.durability(str(p.id))) * 2.0 * secs * Game.clock_scale / 60.0)
				p.fuel = float(p.fuel) - lost
		return
	for p in vh.parts.duplicate():
		if not p in vh.parts:
			continue
		var pid := str(p.id)
		var c: Vector2i = vh.mount_cell(p.mount)
		var fi := 0
		if world.fields != null and map.in_bounds(c):
			fi = world.fields.intensity(c, "fd_fire")
		if fi > 0:
			var was := float(p.hp)
			p.hp = float(p.hp) - fi * 3.0 * secs
			if was > 0.0 and float(p.hp) <= 0.0:
				vh._part_broke(p)
			if float(p.hp) < -V.durability(pid) * 0.5:
				destroy_part(vh, p)
				continue
			if V.has_flag(pid, "FLUIDTANK") and float(p.fuel) > 100.0 and _flammable(str(p.fuel_id)) and randf() < 0.02 * fi * secs:
				explode_tank(vh, p)
				continue
			vh.dirty()
		# a tank at under half its strength drips
		if V.tank_ml(pid) > 0.0 and float(p.fuel) > 0.0 and float(p.hp) < V.durability(pid) * 0.5:
			var lost: float = min(float(p.fuel), (1.0 - float(p.hp) / V.durability(pid)) * 2.0 * secs * Game.clock_scale / 60.0)
			p.fuel = float(p.fuel) - lost
			if randf() < 0.05:
				world.effects.float_text(vh.mount_point(p.mount), "leaking", Color(0.7, 0.8, 1.0))
		# a broken battery or tank fire spreads to the tile
		if fi > 1 and randf() < 0.1 * secs and world.fields != null:
			for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var n: Vector2i = c + d
				if map.in_bounds(n) and vh.cells.has(map.idx(n)):
					world.fields.add(n, "fd_fire", 1)
					break


static func _flammable(id: String) -> bool:
	return id in ["gasoline", "diesel", "jp8", "avgas", "lamp_oil", "biodiesel", "motor_oil", "chem_ethanol", "hydrogen"] or V.FUEL_KJ.has(id) and id != "battery" and id != "water"


## A fuel tank goes up: an explosion by how much is in it, the tank gone.
static func explode_tank(vh, p: Dictionary) -> void:
	var c: Vector2i = vh.mount_cell(p.mount)
	var litres: float = float(p.fuel) / 1000.0
	p.fuel = 0.0
	var power: float = clamp(20.0 + litres * 4.0, 20.0, 200.0)
	var radius: int = clampi(1 + int(litres / 15.0), 1, 4)
	Game.note("combat", Lang.t("The %s's %s explodes!") % [vh.vname, V.pname(str(p.id))], Color(1, 0.5, 0.3), c)
	destroy_part(vh, p)
	Devices.explode(vh.world, c, power, radius)
	if vh.world.fields != null:
		for d in [Vector2i.ZERO, Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			if vh.world.map.in_bounds(c + d):
				vh.world.fields.add(c + d, "fd_fire", 2)
	if is_instance_valid(vh) and vh in vh.world.vehicles:
		for m in vh.mounts():
			if Vector2(vh.mount_cell(m) - c).length() <= radius:
				vh.damage_mount(m, power)


# ---------------------------------------------------------------- wrecked parts

## A part past broken (its hp below minus its durability, or blown up):
## gone, leaving salvage on the ground (CBN breaks_into); a frame gone may
## split the vehicle in two.
static func destroy_part(vh, p: Dictionary) -> void:
	var i: int = vh.parts.find(p)
	if i < 0:
		return
	var world = vh.world
	var c: Vector2i = vh.mount_cell(p.mount)
	var drops := salvage(str(p.id), world.rng)
	for it in p.get("items", []):
		drops.append(it)
	if not drops.is_empty() and world.map.in_bounds(c):
		world.map.add_items(c, drops)
	# whoever sat there gets out
	for s in vh.riders.keys():
		if vh.riders[s] == i:
			vh.unboard(s)
	vh.parts.remove_at(i)
	for s in vh.riders.keys():
		if vh.riders[s] > i:
			vh.riders[s] -= 1
	world.effects.float_text(world.map.center(c), Lang.t("%s wrecked") % V.pname(str(p.id)), Color(1, 0.5, 0.4))
	vh.dirty()
	if V.location(str(p.id)) == "structure":
		# nothing left to hold the rest of that mount
		for q in vh.parts_at(p.mount):
			vh.parts.erase(q)
			world.map.add_items(c, salvage(str(q.id), world.rng))
		split(vh)
	if vh.parts.is_empty():
		world.remove_vehicle(vh)
		return
	vh.update_cells()


## What a wrecked part leaves: its CBN breaks_into, else some of its item's
## scrap.
static func salvage(pid: String, rng: RandomNumberGenerator) -> Array:
	var bi = V.info(pid).get("breaks_into", null)
	var out: Array = []
	if typeof(bi) == TYPE_STRING and str(bi) != "":
		out = ItemGroups.roll(str(bi), rng)
	elif typeof(bi) == TYPE_ARRAY:
		for e in bi:
			if typeof(e) == TYPE_DICTIONARY and Content.items.has(str(e.get("item", ""))):
				var cnt = e.get("count", 1)
				var n: int = rng.randi_range(int(cnt[0]), int(cnt[1])) if typeof(cnt) == TYPE_ARRAY else int(cnt)
				if n > 0:
					out.append(ItemGroups.make(str(e.item), n))
			elif typeof(e) == TYPE_DICTIONARY and e.has("group"):
				out.append_array(ItemGroups.roll(str(e.group), rng))
	elif typeof(bi) == TYPE_DICTIONARY and bi.has("entries"):
		for e in bi.entries:
			if typeof(e) == TYPE_DICTIONARY and Content.items.has(str(e.get("item", ""))):
				var cnt = e.get("count", 1)
				var n: int = rng.randi_range(int(cnt[0]), int(cnt[1])) if typeof(cnt) == TYPE_ARRAY else int(cnt)
				if n > 0:
					out.append(ItemGroups.make(str(e.item), n))
	if out.is_empty() and Content.items.has("scrap") and rng.randf() < 0.6:
		out.append(ItemGroups.make("scrap", rng.randi_range(1, 3)))
	return out


## Mounts no longer joined by frames become their own vehicle (CBN
## vehicle::split_vehicles): the biggest piece stays this one.
static func split(vh) -> Array:
	var ms: Array = vh.mounts()
	if ms.size() <= 1:
		return []
	var left := {}
	for m in ms:
		left[m] = true
	var pieces: Array = []
	while not left.is_empty():
		var start: Vector2i = left.keys()[0]
		var piece := {start: true}
		left.erase(start)
		var q: Array = [start]
		while not q.is_empty():
			var m: Vector2i = q.pop_back()
			for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var n: Vector2i = m + d
				if left.has(n) and vh.structure_at(n) != null and vh.structure_at(m) != null:
					left.erase(n)
					piece[n] = true
					q.append(n)
		pieces.append(piece)
	if pieces.size() <= 1:
		return []
	pieces.sort_custom(func(a, b): return a.size() > b.size())
	var made: Array = []
	var world = vh.world
	for k in range(1, pieces.size()):
		var piece: Dictionary = pieces[k]
		var moved: Array = vh.parts.filter(func(p): return piece.has(p.mount))
		if moved.is_empty():
			continue
		for s in vh.riders.keys():
			if piece.has(vh.parts[vh.riders[s]].mount):
				vh.unboard(s)
		var origin: Vector2i = moved[0].mount
		var d := {"name": vh.vname + Lang.t(" (wreck)"), "proto": "", "uid": world.rng.randi(), "parts": [], "facing": vh.facing,
			"pos": [vh.mount_point(origin).x, vh.mount_point(origin).y]}
		for p in moved:
			var o: Dictionary = p.duplicate(true)
			o.mount = [p.mount.x - origin.x, p.mount.y - origin.y]
			d.parts.append(o)
			vh.parts.erase(p)
		var nv = world.add_vehicle_data(d)
		if nv != null:
			nv.v = vh.v * 0.5
			made.append(nv)
	vh.dirty()
	vh.update_cells()
	Game.note("other", Lang.t("The %s breaks apart!") % vh.vname, Color(1, 0.55, 0.4), vh.mount_cell(Vector2i.ZERO))
	return made


# ---------------------------------------------------------------- locks and alarms

## A found vehicle: doors locked (unless the part can't be: no locks), the
## controls need hotwiring.
static func lock_up(vh) -> void:
	vh.locked = true
	vh.hotwired = not vh.stats().controls
	for p in vh.parts:
		if V.has_flag(str(p.id), "OPENABLE"):
			p.open = false
	if vh.world != null:
		vh.dirty()
		vh.update_cells()


## The door at a mount is locked shut.
static func door_locked(vh, p: Dictionary) -> bool:
	return vh.locked and V.has_flag(str(p.id), "OPENABLE") and V.has_flag(str(p.id), "OBSTACLE") and not V.has_flag(str(p.id), "VEHICLEPART_NO_LOCKS")


## Cargo behind a lock (LOCKABLE_CARGO with a cargo lock, or a locked
## vehicle's closed boot).
static func cargo_locked(vh, p: Dictionary) -> bool:
	if not vh.locked:
		return false
	if V.has_flag(str(p.id), "LOCKABLE_CARGO"):
		return true
	for q in vh.parts_at(p.mount):
		if V.has_flag(str(q.id), "CARGO_LOCKING") and not vh.broken(q):
			return true
	return false


static func has_alarm(vh) -> bool:
	return has_part_flag(vh, "SECURITY")


## The alarm goes off (CBN: tampering with a vehicle that has a security
## system): loud for a minute, every zombie around hears it.
static func trigger_alarm(vh) -> void:
	if not has_alarm(vh) or not vh.powered and battery_left(vh) <= 0.0:
		return
	if vh.alarm_t <= 0.0:
		Game.note("other", Lang.t("The %s's alarm goes off!") % vh.vname, Color(1, 0.55, 0.35), vh.mount_cell(Vector2i.ZERO))
	vh.alarm_t = 60.0


static func _alarm_tick(vh, dt: float) -> void:
	var before: float = vh.alarm_t
	vh.alarm_t -= dt
	if int(before) != int(vh.alarm_t):
		vh.world.noise(vh.center_point(), 40.0, 90.0)
		if int(vh.alarm_t) % 2 == 0:
			Sound.play("vehicle", "car_alarm", vh.center_point(), 80.0, 300)
			vh.world.effects.float_text(vh.center_point(), Lang.t("WEE-OO"), Color(1, 0.4, 0.3))


## Hotwiring at the controls (CBN: mechanics and electronics, a few
## minutes; fail and the alarm goes off). True when done.
static func hotwire(vh, s) -> bool:
	var sk: float = float(s.skill("mechanics")) + float(s.skill("electronics"))
	var chance: float = clamp(0.25 + sk * 0.08, 0.2, 0.95)
	s.practice("mechanics", 10.0)
	s.practice("electronics", 10.0)
	if randf() < chance:
		vh.hotwired = true
		vh.locked = false
		vh.dirty()
		vh.update_cells()
		Game.note("other", Lang.t("%s hotwires the %s.") % [s.sname, vh.vname], Color(0.7, 0.95, 0.7))
		return true
	Game.note("other", Lang.t("%s fumbles the wires.") % s.sname, Color(1, 0.75, 0.5))
	trigger_alarm(vh)
	return false


## Prying a locked door open (a crowbar): unlocks the doors, maybe sets the
## alarm off.
static func pry_door(vh, s) -> bool:
	var q: int = Devices.carried_quality(s, "PRY")
	if q <= 0:
		return false
	var chance: float = clamp(0.35 + q * 0.15 + s.st * 0.02, 0.2, 0.95)
	if randf() < chance:
		vh.locked = false
		vh.dirty()
		vh.update_cells()
		Game.note("other", Lang.t("%s pries the %s open.") % [s.sname, vh.vname], Color(0.7, 0.95, 0.7))
		Sound.play("smash_success", "metal", s.position, 50.0, 150)
		if randf() < 0.6:
			trigger_alarm(vh)
		return true
	trigger_alarm(vh)
	return false


# ---------------------------------------------------------------- horn and doors

static func honk(vh) -> void:
	var best := 0.0
	for p in vh.parts:
		if not vh.broken(p) and V.has_flag(str(p.id), "HORN"):
			best = max(best, V.bonus(str(p.id)))
	if best <= 0.0:
		return
	vh.world.noise(vh.center_point(), clamp(best / 3.0, 10.0, 60.0), best)
	# CBN honk_horn: by how loud the horn is
	Sound.play("vehicle", "horn_loud" if best >= 110.0 else ("horn_medium" if best >= 80.0 else "horn_low"), vh.center_point(), clamp(best * 0.8, 50.0, 100.0), 400)
	vh.world.effects.float_text(vh.center_point(), Lang.t("HONK!"), Color(1, 0.9, 0.5))


static func has_part_flag(vh, f: String) -> bool:
	var k := "has_" + f
	if vh._cache.has(k):
		return vh._cache[k]
	var r := false
	for p in vh.parts:
		if not vh.broken(p) and V.has_flag(str(p.id), f):
			r = true
			break
	vh._cache[k] = r
	return r


## Door motors: every door opens or closes at once.
static func all_doors(vh, open: bool) -> int:
	var n := 0
	for m in vh.mounts():
		if vh.set_doors(m, open):
			n += 1
	return n


# ---------------------------------------------------------------- bike racks

## Small vehicles one could put on this one's bike racks: in reach, two
## mounts or fewer, light.
static func rackable_near(vh) -> Array:
	var out: Array = []
	if not has_part_flag(vh, "BIKE_RACK_VEH"):
		return out
	for o in vh.world.vehicles:
		if o == vh or not o.riders.is_empty() or o.mounts().size() > 3 or o.stats().mass > 200.0:
			continue
		if o.center_point().distance_to(vh.center_point()) < (vh.stats().wheelbase + 6.0) * vh.T():
			out.append(o)
	return out


static func rack(vh, other) -> bool:
	if racked_count(vh) >= rack_slots(vh):
		return false
	vh.racked.append(other.to_data())
	vh.world.remove_vehicle(other)
	vh.dirty()
	return true


static func rack_slots(vh) -> int:
	var n := 0
	for p in vh.parts:
		if not vh.broken(p) and V.has_flag(str(p.id), "BIKE_RACK_VEH"):
			n += 1
	return max(1, n / 2) if n > 0 else 0


static func racked_count(vh) -> int:
	return vh.racked.size()


static func unrack(vh, i: int):
	if i < 0 or i >= vh.racked.size():
		return null
	var d: Dictionary = vh.racked[i]
	# beside it, on the right
	var side: Vector2 = Vector2(cos(vh.facing), sin(vh.facing)).orthogonal()
	var st: Dictionary = vh.stats()
	var at: Vector2 = vh.center_point() + side * (float(st.ymax - st.ymin) * 0.5 + 2.0) * vh.T()
	var c: Vector2i = Vector2i(floori(at.x / vh.T()), floori(at.y / vh.T()))
	if not vh.world.map.in_bounds(c) or vh.world.map.move_cost(c) <= 0:
		at = vh.center_point() - side * (float(st.ymax - st.ymin) * 0.5 + 2.0) * vh.T()
	var nv = vh.world.add_vehicle_data(d, at, vh.facing)
	if nv != null:
		vh.racked.remove_at(i)
		vh.dirty()
	return nv


# ---------------------------------------------------------------- implements

## Plow, seed drill, reaper and scoop work the tile under them as it drives
## (switched on, the plow and reaper low to the ground).
static func implements(vh) -> void:
	if not (has_part_flag(vh, "PLOW") or has_part_flag(vh, "PLANTER") or has_part_flag(vh, "REAPER") or has_part_flag(vh, "SCOOP")):
		return
	var world = vh.world
	var map = world.map
	for p in vh.parts:
		if vh.broken(p) or not is_on(p):
			continue
		var pid := str(p.id)
		var c: Vector2i = vh.mount_cell(p.mount)
		if not map.in_bounds(c):
			continue
		if V.has_flag(pid, "PLOW"):
			if Farming.plot_ok(world, c) and map.ter_id(c) != "t_dirtmound":
				map.set_ter(c, "t_dirtmound")
				world.on_tile_rebuilt(c)
		elif V.has_flag(pid, "PLANTER"):
			if map.ter_id(c) == "t_dirtmound" and not map.has_furn(c) and not world.plants.has(map.idx(c)) and Farming.can_plant_now(world):
				for it in vh.cargo_items():
					if Farming.is_seed(str(it.id)):
						if vh.cargo_take(str(it.id), 1) > 0:
							Farming.plant(world, c, str(it.id))
						break
		elif V.has_flag(pid, "REAPER"):
			if Farming.ripe(world, map.idx(c)):
				Sound.play("vehicle", "reaper", map.center(c), 70.0, 600)
				var got: Array = Farming.reap(world, c, vh.driver)
				var took: Array = []
				for it in got:
					took.append_array(map.take(c, str(it.id), int(it.n)))
				var left: Array = vh.cargo_add(took)
				if not left.is_empty():
					map.add_items(c, left)
		elif V.has_flag(pid, "SCOOP") and vh.powered:
			if map.items.has(map.idx(c)):
				var arr: Array = map.items[map.idx(c)]
				if not arr.is_empty():
					var it: Dictionary = arr[0]
					if Content.item_volume_ml(str(it.id), int(it.n)) <= vh.cargo_free_l() * 1000.0:
						Sound.play("vehicle", "scoop", map.center(c), 60.0, 500)
						var t: Array = map.take(c, str(it.id), int(it.n))
						var back: Array = vh.cargo_add(t)
						if not back.is_empty():
							map.add_items(c, back)


## Mechanical load the implements put on the engine (W, CBN negative
## "power" on plows and reapers) while they're down.
static func implement_load(vh) -> float:
	# (only the parts that draw power are looked at)
	if not vh._cache.has("drains"):
		vh._cache["drains"] = vh.parts.filter(func(p): return not V.has_flag(str(p.id), "ENGINE") and float(V.info(str(p.id)).get("power", 0)) < 0.0)
	var w := 0.0
	for p in vh._cache.drains:
		if not vh.broken(p) and is_on(p):
			w += -float(V.info(str(p.id)).get("power", 0))
	return w


# ---------------------------------------------------------------- tools and beds

## Tools built into its parts (a kitchen unit, a welding rig): for crafting
## at the base, while it has power for electric ones.
static func tools(vh) -> Array:
	var out: Array = []
	for p in vh.parts:
		if vh.broken(p):
			continue
		for t in V.integrated_tools(str(p.id)):
			if not str(t) in out:
				out.append(str(t))
	return out


## Workbench speed of a vehicle part at a tile (CBN "workbench": a table 1.1).
static func bench_mult_at(world, c: Vector2i) -> float:
	if world.map.veh_cells.is_empty() or not world.map.in_bounds(c):
		return 1.0
	var vh = world.map.veh_cells.get(world.map.idx(c))
	if vh == null:
		return 1.0
	var m = vh.mount_at_cell(c)
	if m == null:
		return 1.0
	for p in vh.parts_at(m):
		var wb = V.info(str(p.id)).get("workbench", null)
		if typeof(wb) == TYPE_DICTIONARY and not vh.broken(p):
			return float(wb.get("multiplier", 1.1))
	return 1.0


## Beds in parked vehicles: [cell, warmth (CBN floor_bedding_warmth), comfort].
static func beds(world) -> Array:
	var out: Array = []
	for vh in world.vehicles:
		if absf(vh.v) > 0.1:
			continue
		for p in vh.parts:
			if vh.broken(p) or not V.has_flag(str(p.id), "BED"):
				continue
			var c: Vector2i = vh.mount_cell(p.mount)
			var warm: float = float(V.info(str(p.id)).get("floor_bedding_warmth", 300))
			var comfort: int = int(V.info(str(p.id)).get("comfort", 3))
			out.append([c, warm, comfort])
	return out


static func bed_warmth_at(world, c: Vector2i) -> float:
	for b in beds(world):
		if b[0] == c:
			return float(b[1])
	return -1.0


# ---------------------------------------------------------------- automatic turrets

## Automatic turrets (TURRET_CONTROLS on the turret's mount, switched on and
## powered): a cpu gunner (CBN uses an invisible npc too) shoots at monsters
## in range, unless the team holds fire. You can take it over ("Control").
static func auto_turrets(vh) -> Array:
	if vh._cache.has("auto_turrets"):
		return vh._cache.auto_turrets
	var out: Array = []
	for p in vh.parts:
		if vh.broken(p) or not V.has_flag(str(p.id), "TURRET") or not Content.is_gun(V.part_item(str(p.id))):
			continue
		for q in vh.parts_at(p.mount):
			if not vh.broken(q) and V.has_flag(str(q.id), "TURRET_CONTROLS"):
				out.append(p)
				break
	vh._cache["auto_turrets"] = out
	return out


static func turret_manned(vh, tp: Dictionary) -> bool:
	for s in vh.riders.keys():
		if is_instance_valid(s) and s.manned_turret() == tp:
			return true
	return false


## The cpu gunner for a turret part (made on demand).
static func cpu_for(vh, tp: Dictionary):
	for e in vh._cpus:
		if e[0] == tp and is_instance_valid(e[1]):
			return e[1]
	var S = load("res://scripts/actors/survivor.gd")
	var cpu = S.new()
	if V.has_flag(str(tp.id), "AUTOPILOT"):
		# a programmable autopilot: you drive it from where you
		# are, like the turrets; it drives like a driving 5 (vehicle._drive_skill)
		cpu.setup(vh.world, {"name": Lang.t("%s autopilot") % vh.vname, "stats": {"str": 8, "dex": 8, "int": 8, "per": 8}, "skills": {"driving": 5}}, vh.mount_point(tp.mount))
		cpu.autopilot_cpu = {"veh": vh, "part": tp}
		cpu.in_vehicle = vh
		cpu.visible = false
		vh.add_child(cpu)
		cpu.top_level = true
		vh._cpus.append([tp, cpu])
		return cpu
	var gi: Dictionary = Content.gun_info(V.part_item(str(tp.id)))
	var sk := {"gun": 4}
	if gi.has("skill"):
		sk[str(gi.skill)] = 4
	cpu.setup(vh.world, {"name": Lang.t("%s (auto)") % V.pname(str(tp.id)), "stats": {"str": 8, "dex": 8, "int": 8, "per": 12}, "skills": sk}, vh.mount_point(tp.mount))
	cpu.turret_cpu = {"veh": vh, "part": tp}
	cpu.in_vehicle = vh
	cpu.visible = false
	vh.add_child(cpu)
	cpu.top_level = true
	vh._cpus.append([tp, cpu])
	return cpu


static func turrets_tick(vh, dt: float) -> void:
	if vh._cpus.is_empty() and auto_turrets(vh).is_empty():
		return
	var live: Array = []
	for e in vh._cpus:
		if e[0] in vh.parts and is_instance_valid(e[1]) and not vh.broken(e[0]):
			live.append(e)
		elif is_instance_valid(e[1]):
			if Game.controlled == e[1]:
				Game.set_controlled(null)
			e[1].queue_free()
	vh._cpus = live
	for e in live:
		if e[1].get("autopilot_cpu") != null:
			e[1].position = vh.mount_point(e[0].mount)
	var tps := auto_turrets(vh)
	if tps.is_empty():
		return
	for tp in tps:
		var cpu = null
		for e in vh._cpus:
			if e[0] == tp:
				cpu = e[1]
		var on: bool = vh.powered and _controls_on(vh, tp)
		if cpu == null and not on:
			continue
		if cpu == null:
			cpu = cpu_for(vh, tp)
		cpu.position = vh.mount_point(tp.mount)
		if (on and not turret_manned(vh, tp)) or Game.controlled == cpu:
			cpu.cpu_tick(dt)


static func _controls_on(_vh, tp: Dictionary) -> bool:
	return bool(tp.get("auto", true))


## Every turret on the vehicle (guns on TURRET parts).
static func turrets(vh) -> Array:
	if vh._cache.has("turrets"):
		return vh._cache.turrets
	var out: Array = vh.parts.filter(func(p): return V.has_flag(str(p.id), "TURRET") and Content.is_gun(V.part_item(str(p.id))))
	vh._cache["turrets"] = out
	return out


## Whether an automatic turret (one with a turret control unit) fires on
## its own. Its turret controls draw power only while it's on. A gunner in
## the turret's seat fires it whatever this says, when the team order is
## Fire at will.
static func set_turret_auto(vh, tp: Dictionary, on: bool) -> void:
	if not has_controls(vh, tp):
		return   # (only a turret control unit fires on its own)
	tp["auto"] = on
	for q in vh.parts_at(tp.mount):
		if V.has_flag(str(q.id), "TURRET_CONTROLS"):
			q["on"] = on


## What the turret list shows: {"controls": has a turret control unit (so
## it can fire on its own), "gunner": who sits on it (or null), "loaded",
## "capacity" (0 if not known), "spare": rounds it can reload from (the
## vehicle's cargo and the gunner's pack), "ammo": the loaded ammo's name}.
static func turret_status(vh, tp: Dictionary) -> Dictionary:
	var S = load("res://scripts/actors/survivor.gd")
	var g: Dictionary = S.turret_gun(tp)
	var gunner = null
	for s in vh.riders.keys():
		if is_instance_valid(s) and s.manned_turret() == tp:
			gunner = s
	var ids: Array = Content.ammo_items_for(load("res://scripts/game/gunmods.gd").ammo_types(g))
	var spare := 0
	for o in vh.cargo_items():
		if str(o.id) in ids and not o.has("loaded"):
			spare += int(o.n)
	if gunner != null:
		for o in gunner.inventory:
			if str(o.id) in ids:
				spare += int(o.n)
	var am: String = str(g.get("ammo", ""))
	return {"controls": has_controls(vh, tp), "gunner": gunner, "loaded": int(g.get("loaded", 0)),
		"capacity": load("res://scripts/game/gunmods.gd").capacity(g), "spare": spare,
		"ammo": Content.item_name(am) if am != "" else ""}


static func has_controls(vh, tp: Dictionary) -> bool:
	for q in vh.parts_at(tp.mount):
		if not vh.broken(q) and V.has_flag(str(q.id), "TURRET_CONTROLS"):
			return true
	return false
