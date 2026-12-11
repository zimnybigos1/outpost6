## Vehicles on raids: what a vehicle does for a trip (driving: faster, as
## many people as it has seats, fuel for the distance; pulling a cart: no
## faster, no fuel), and fuel burnt on the way.
extends RefCounted

const V = preload("res://scripts/vehicles/vehicles.gd")
const Vehicle = preload("res://scripts/vehicles/vehicle.gd")


## A vehicle node from saved data, for working things out (not on a map).
static func temp(d: Dictionary):
	var vh = Vehicle.new()
	vh.from_data(d)
	return vh


## What taking it means: {mode: "drive"/"drag"/"", why, seats, kmh, fuel:
## {fuel type: needed one way}, have: {type: in its tanks}, ok}.
## km: one way. party: how many go.
static func info(vh, km: float, party: int) -> Dictionary:
	var out := {"mode": "", "why": "", "seats": 0, "kmh": 0.0, "fuel": {}, "have": {}, "ok": false}
	if vh == null or vh.parts.is_empty():
		out.why = Lang.t("nothing there")
		return out
	var st: Dictionary = vh.stats()
	out.seats = int(st.seats)
	var why: String = vh.why_not_drivable()
	if why == "" or why == Lang.t("out of fuel"):
		var cfgv: Dictionary = V.cfg()
		var top: float = vh.top_speed() * 3.6
		var kmh: float = min(top, float(cfgv.get("travel_kmh", 50.0))) * float(cfgv.get("travel_factor", 0.6))
		var mps: float = kmh / 3.6
		var per_km: Dictionary = vh.fuel_per_km(mps)
		for ft in per_km:
			out.fuel[ft] = ceil(float(per_km[ft]) * km)
			out.have[ft] = vh.fuel_left(ft)
		if st.muscle > 0.0 and st.engines == 0:
			kmh = min(kmh, 15.0)   # pedalling
		out.kmh = kmh
		out.mode = "drive"
		if party > out.seats:
			out.why = Lang.t("%d seats for %d people") % [out.seats, party]
		else:
			for ft in out.fuel:
				if float(out.have[ft]) < float(out.fuel[ft]) * 2.0:
					out.why = Lang.t("not enough %s for there and back (%.1f of %.1f L)") % [Content.item_name(ft), float(out.have[ft]) / 1000.0, float(out.fuel[ft]) * 2.0 / 1000.0] if ft != "battery" \
						else Lang.t("not enough charge for there and back")
		out.ok = out.why == ""
		if out.ok or not vh.draggable():
			return out
		# won't go (or not that far): pushed along by hand instead
		out.why = ""
		out.fuel = {}
		out.kmh = 0.0
	if vh.draggable():
		out.mode = "drag"
		out.ok = true
		return out
	out.why = why
	return out


## Burns a leg's fuel out of saved vehicle data.
static func burn(d: Dictionary, need: Dictionary) -> void:
	for ft in need:
		var left: float = float(need[ft])
		for p in d.get("parts", []):
			if left <= 0.0:
				break
			if str(p.get("fuel_id", "")) == ft and float(p.get("fuel", 0.0)) > 0.0 and float(p.get("hp", 0.0)) > 0.0:
				var take: float = min(float(p.fuel), left)
				p.fuel = float(p.fuel) - take
				left -= take


## The trip for a group's vehicles (data): the fastest that can take them all.
static func trip_for(datas: Array, km: float, party: int) -> Dictionary:
	var best := {"mode": "", "kmh": 0.0, "fuel": {}}
	var seats := 0
	var drivers: Array = []
	for d in datas:
		var vh = temp(d)
		var inf := info(vh, km, 0)
		if inf.mode == "drive":
			var enough := true
			for ft in inf.fuel:
				if float(inf.have[ft]) < float(inf.fuel[ft]):
					enough = false
			if enough:
				seats += int(inf.seats)
				drivers.append([d, inf])
		vh.free()
	if drivers.is_empty() or party > seats:
		return best
	var slowest := INF
	for e in drivers:
		slowest = min(slowest, float(e[1].kmh))
	best.mode = "drive"
	best.kmh = slowest
	best["burn"] = drivers.map(func(e): return e[1].fuel)
	best["ids"] = drivers.map(func(e): return int(e[0].get("uid", 0)))
	return best


## Burns each driven vehicle's fuel for the leg.
static func burn_trip(datas: Array, trip: Dictionary) -> void:
	var ids: Array = trip.get("ids", [])
	var burns: Array = trip.get("burn", [])
	for d in datas:
		var i := ids.find(int(d.get("uid", 0)))
		if i >= 0 and i < burns.size():
			burn(d, burns[i])
