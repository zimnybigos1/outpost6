## Vehicle data (CBN vehicle_part / vehicle / vehicle_group) and the rules
## for putting vehicles together, as CBN has them:
##  - A vehicle is a grid of mounts (x forward, y to the right). Each mount
##    holds parts in layers ("location": structure, under, axle, center,
##    engine_block, fuel_source, roof, on_roof...): one part per layer, and
##    any number of parts with no location (controls, batteries...).
##  - A frame (location structure) goes on an empty mount next to another
##    frame; everything else needs a frame. NEEDS_X parts need a part with
##    flag X on the same mount (a wheel needs a wheel mount). A frame comes
##    off last, and only if the vehicle doesn't fall in two.
##  - Installing, removing and repairing take what the part's CBN
##    "requirements" say (skills, time, tools, qualities, components).
extends RefCounted

const Req = preload("res://scripts/core/requirements.gd")
const Units = preload("res://scripts/core/units.gd")

## Which part shows from above, first wins: CBN's z-order by location
## (vpart_info z_order: on_roof 9, on_cargo 8, center 7, under 6 (wheels show
## over the frame), structure 5, then what the frame hides: engine_block 4,
## on_battery_mount and fuel_source 3, everything else 0, roof -1, armor -2).
const DRAW_ORDER := ["on_roof", "on_cargo", "center", "under", "structure", "engine_block", "on_battery_mount", "fuel_source", "", "axle", "on_seat", "roof", "armor"]

const FUEL_KJ := {"gasoline": 34.2, "diesel": 38.6, "battery": 1.0, "lamp_oil": 35.0, "jp8": 37.0, "avgas": 34.0,
	"biodiesel": 33.0, "motor_oil": 36.0, "chem_ethanol": 23.4, "denat_alcohol": 23.0, "chem_methanol": 17.9}   # kJ per charge (mL, or kJ for batteries)
const FUEL_EFF := {"gasoline": 0.25, "diesel": 0.3, "battery": 0.85, "jp8": 0.3, "biodiesel": 0.3, "lamp_oil": 0.28, "motor_oil": 0.28, "avgas": 0.25}


## What an engine can run on: CBN's fuel_options (a diesel takes jp8,
## biodiesel, lamp oil…), else its fuel_type.
static func engine_fuels(pid: String) -> Array:
	var r = _m("fuels", pid)
	if r != null:
		return r
	return _put("fuels", pid, _engine_fuels(pid))


static func _engine_fuels(pid: String) -> Array:
	var inf := info(pid)
	var opts: Array = []
	for f in Content.as_array(inf.get("fuel_options", [])):
		opts.append(str(f))
	var ft := str(inf.get("fuel_type", ""))
	if ft != "" and not ft in opts:
		opts.push_front(ft)
	return opts


## Per-part facts don't change: worked out once (vehicles ask a lot).
static var _flagset := {}
static var _memo := {}


static func _m(key: String, pid: String):
	var d = _memo.get(key)
	if d == null:
		d = {}
		_memo[key] = d
	return d.get(pid)


static func _put(key: String, pid: String, v):
	_memo[key][pid] = v
	return v


static func cfg() -> Dictionary:
	return Content.balance().get("vehicles", {})


static func info(pid: String) -> Dictionary:
	return Content.vehicle_parts.get(pid, {})


static func pname(pid: String) -> String:
	var n = info(pid).get("name", pid)
	return Content.tr_name(n) if typeof(n) != TYPE_STRING else str(n)


static func location(pid: String) -> String:
	var r = _m("loc", pid)
	if r != null:
		return r
	return _put("loc", pid, str(info(pid).get("location", "")))


static func flags(pid: String) -> Array:
	return Content.as_array(info(pid).get("flags", []))


static func has_flag(pid: String, f: String) -> bool:
	var fs = _flagset.get(pid)
	if fs == null:
		fs = {}
		for x in flags(pid):
			fs[str(x)] = true
		_flagset[pid] = fs
	return fs.has(f)


static func durability(pid: String) -> float:
	var r = _m("dur", pid)
	if r != null:
		return r
	return _put("dur", pid, max(1.0, float(info(pid).get("durability", 100))))


static func part_item(pid: String) -> String:
	var r = _m("item", pid)
	if r != null:
		return r
	return _put("item", pid, str(info(pid).get("item", "")))


## Cargo space (L): CBN "size". Tanks (FLUIDTANK) hold size / 250 (CBN's
## old quarter-litre units): a "60 L" tank is written "15000 L".
static func cargo_l(pid: String) -> float:
	if not has_flag(pid, "CARGO"):
		return 0.0
	var r = _m("cargo", pid)
	if r != null:
		return r
	return _put("cargo", pid, Units.volume_ml(info(pid).get("size", "0 ml")) / 1000.0)


static func tank_ml(pid: String) -> float:
	if has_flag(pid, "FLUIDTANK"):
		var r = _m("tank", pid)
		if r != null:
			return r
		return _put("tank", pid, Units.volume_ml(info(pid).get("size", "0 ml")) / 250.0)
	return 0.0


## Battery capacity (kJ): the part's item's charge capacity.
static func battery_kj(pid: String) -> float:
	var r = _m("bat", pid)
	if r != null:
		return r
	return _put("bat", pid, _battery_kj(pid))


static func _battery_kj(pid: String) -> float:
	var it: Dictionary = Content.item(part_item(pid))
	if str(it.get("ammo_type", "")) == "battery" or Content.as_array(it.get("ammo_type", [])).has("battery"):
		return float(it.get("capacity", it.get("max_charges", 0)))
	return 0.0


## Install/removal/repair requirements: {skills, time_s, req (components,
## tools, qualities)}. Installing also takes the part's item.
static func requirements(pid: String, what: String) -> Dictionary:
	var r: Dictionary = info(pid).get("requirements", {}).get(what, {})
	var obj := {}
	for k in ["components", "tools", "qualities"]:
		if r.has(k):
			obj[k] = r[k]
	var using = r.get("using", [])
	if typeof(using) == TYPE_STRING:
		using = [[using, 1]]
	if typeof(using) == TYPE_ARRAY and not using.is_empty():
		obj["using"] = using
	var req := Req.resolve(obj)
	if what == "install" and part_item(pid) != "" and Content.items.has(part_item(pid)):
		req.components = [[[part_item(pid), 1]]] + req.components
	var t: float = Units.time_s(r.get("time", "30 m"))
	if what == "install" and not r.has("time"):
		t = Units.time_s("60 m")
	return {"skills": r.get("skills", []), "time": t, "req": req}


# ---------------------------------------------------------------- electrics and the rest

## Electric power (W): + makes it (alternators, solar panels), - uses it
## (lights, fridges, engines' own electrics). CBN "epower".
static func epower(pid: String) -> float:
	var r = _m("ep", pid)
	if r != null:
		return r
	return _put("ep", pid, float(info(pid).get("epower", 0)))


## Fuel energy an engine burns at full throttle (W): CBN energy_consumption
## (its power at about 40% efficiency if not given).
static func energy_use(pid: String) -> float:
	var inf := info(pid)
	if inf.has("energy_consumption"):
		return float(inf.energy_consumption)
	return absf(float(inf.get("power", 0))) / 0.4


## Energy in a charge of fuel (kJ per mL; batteries: 1 kJ a charge).
static func fuel_kj(ft: String) -> float:
	if ft == "battery":
		return 1.0
	var f = Content.item(ft).get("fuel", {})
	if typeof(f) == TYPE_DICTIONARY and f.has("energy"):
		return max(0.1, float(f.energy))
	return float(FUEL_KJ.get(ft, 34.0))


## The bonus number CBN gives parts: a light's brightness, a muffler's or a
## curtain's or a horn's strength.
static func bonus(pid: String) -> float:
	var r = _m("bonus", pid)
	if r != null:
		return r
	return _put("bonus", pid, float(info(pid).get("bonus", 0)))


## CBN's wheel types: extra move cost off the kind of ground they like.
static func wheel_terrain(pid: String) -> Dictionary:
	match str(info(pid).get("wheel_type", "standard")):
		"rigid":
			return {"FLAT": 6, "ROAD": 3}
		"off-road":
			return {"FLAT": 3, "ROAD": 1}
		"racing":
			return {"FLAT": 5, "ROAD": 2}
		"treads":
			return {"FLAT": 3}
	return {"FLAT": 4, "ROAD": 2}


## Tools a part has built in (a kitchen unit: pot, pan, hotplate).
static func integrated_tools(pid: String) -> Array:
	return Content.as_array(info(pid).get("integrated_tools", []))


## Light (our lighting's units) from a CBN light part's brightness.
static func light_lum(pid: String) -> float:
	var b := bonus(pid)
	return 0.0 if b <= 0.0 else clamp(sqrt(b) * 4.5, 8.0, 420.0)


const LIGHT_FLAGS := ["CONE_LIGHT", "WIDE_CONE_LIGHT", "CIRCLE_LIGHT", "HALF_CIRCLE_LIGHT", "DOME_LIGHT", "AISLE_LIGHT", "ATOMIC_LIGHT"]
## Parts you switch on and off (Vehicles screen → Electrics), by group.
const SWITCH_GROUPS := {
	"headlights": ["CONE_LIGHT", "WIDE_CONE_LIGHT"],
	"floodlights": ["CIRCLE_LIGHT", "HALF_CIRCLE_LIGHT"],
	"interior lights": ["DOME_LIGHT", "AISLE_LIGHT"],
	"stereo": ["STEREO"],
	"chimes": ["CHIMES"],
	"fridge": ["FRIDGE"],
	"freezer": ["FREEZER"],
	"heater": ["SPACE_HEATER"],
	"cameras": ["CAMERA"],
	"alarm": ["SECURITY"],
	"recharger": ["RECHARGE"],
	"plow": ["PLOW"],
	"seed drill": ["PLANTER"],
	"reaper": ["REAPER"],
	"scoop": ["SCOOP"],
	"water purifier": ["WATER_PURIFIER"],
}


## The switch group a part belongs to ("" if it's not switched).
static func switch_group(pid: String) -> String:
	var r = _m("sw", pid)
	if r != null:
		return r
	return _put("sw", pid, _switch_group(pid))


static func _switch_group(pid: String) -> String:
	for g in SWITCH_GROUPS:
		for f in SWITCH_GROUPS[g]:
			if has_flag(pid, f):
				return g
	return ""


# ---------------------------------------------------------------- prototypes

static func proto_parts(vid: String) -> Array:
	var out: Array = []
	var p: Dictionary = Content.vehicle_protos.get(vid, {})
	for e in p.get("parts", []):
		var m := Vector2i(int(e.get("x", 0)), int(e.get("y", 0)))
		if e.has("parts"):
			for q in e.parts:
				if typeof(q) == TYPE_STRING:
					out.append({"id": q, "mount": m})
				elif typeof(q) == TYPE_DICTIONARY:
					out.append({"id": str(q.get("part", "")), "mount": m, "fuel": str(q.get("fuel", ""))})
		if e.has("part"):
			out.append({"id": str(e.part), "mount": m, "fuel": str(e.get("fuel", ""))})
	return out.filter(func(x): return Content.vehicle_parts.has(x.id))


static func proto_name(vid: String) -> String:
	var n = Content.vehicle_protos.get(vid, {}).get("name", vid)
	return Content.tr_name(n) if typeof(n) != TYPE_STRING else str(n)


## A vehicle id from a vehicle group (weighted), or the id itself.
static func pick_from_group(g: String, rng: RandomNumberGenerator) -> String:
	if Content.vehicle_protos.has(g):
		return g
	var grp: Dictionary = Content.vehicle_groups.get(g, {})
	var lst: Array = grp.get("vehicles", [])
	var tot := 0.0
	for e in lst:
		if typeof(e) == TYPE_ARRAY and Content.vehicle_protos.has(str(e[0])):
			tot += float(e[1]) if e.size() > 1 else 1.0
	if tot <= 0.0:
		return ""
	var r := rng.randf() * tot
	for e in lst:
		if typeof(e) == TYPE_ARRAY and Content.vehicle_protos.has(str(e[0])):
			r -= float(e[1]) if e.size() > 1 else 1.0
			if r <= 0.0:
				return str(e[0])
	return ""


## Ground-only vehicles: no boats, aircraft or trains.
static func land_vehicle(vid: String) -> bool:
	for p in proto_parts(vid):
		var f := flags(p.id)
		if "FLOATS" in f or "ROTOR" in f or "WING" in f or "RAIL" in f or "BALLOON" in f:
			return false
	return true
