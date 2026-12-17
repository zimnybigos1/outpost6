## Exploration: scouts unlock locations, expeditions travel
## to them (the base keeps running while they walk), raid them in
## exploration mode (the base is paused) and walk back with their loot.
extends RefCounted

const VehicleTrips = preload("res://scripts/vehicles/vehicle_trips.gd")

const MapExtras = preload("res://scripts/game/map_extras.gd")
const WildMap = preload("res://scripts/world/wild_map.gd")

const TravelFood = preload("res://scripts/game/travel_food.gd")
const Locations = preload("res://scripts/game/locations.gd")
const Jobs = preload("res://scripts/game/jobs.gd")
const Supplies = preload("res://scripts/game/supplies.gd")

signal arrived(group: Dictionary)

var world                     # the base world
var known: Array = []         # location dictionaries
var known_keys := {}
var groups: Array = []        # {kind: scout|travel|return, members, until, loc, start_inv}
var rng := RandomNumberGenerator.new()


func _init(w) -> void:
	world = w
	rng.randomize()


func cfg() -> Dictionary:
	return Content.balance().get("exploration", {})


## Trip: VehicleTrips (driving: its speed instead of walking).
## mult: a share of the distance (the next place of a chain is a quarter as far).
## members: who goes (driving, the drivers' skill makes it quicker).
func travel_hours(loc: Dictionary, trip: Dictionary = {}, mult: float = 1.0, members: Array = []) -> float:
	var km: float = float(loc.distance_km) * mult
	if str(trip.get("mode", "")) == "drive" and float(trip.get("kmh", 0.0)) > 0.0:
		return km / (float(trip.kmh) * drive_mult(members, trip))
	return km / float(cfg().get("walk_kmh", 4.0))


## Who drives on a trip: the party's best drivers, one for each vehicle
## driven ([] on foot or with a cart).
static func trip_drivers(members: Array, trip: Dictionary) -> Array:
	if str(trip.get("mode", "")) != "drive" or members.is_empty():
		return []
	var n: int = max(1, trip.get("ids", []).size())
	var live: Array = members.filter(func(s): return is_instance_valid(s))
	live.sort_custom(func(a, b): return float(a.skill("driving")) > float(b.skill("driving")))
	return live.slice(0, n)


## Driving there: a good driver gets there sooner, driver_speed_per_level
## (1%) a level of Driving - the least skilled of the drivers, when there
## are several vehicles (they go at the pace of the slowest).
static func drive_mult(members: Array, trip: Dictionary) -> float:
	var d := trip_drivers(members, trip)
	if d.is_empty():
		return 1.0
	var lo := 99.0
	for s in d:
		lo = min(lo, float(s.skill("driving")))
	return 1.0 + float(Content.balance().get("exploration", {}).get("driver_speed_per_level", 0.01)) * lo


## The drivers learn on the road: trip_driving_xp_per_hour of Driving
## practice for every hour at the wheel.
func drive_practice(members: Array, trip: Dictionary, hours: float) -> void:
	var per: float = float(cfg().get("trip_driving_xp_per_hour", 40.0))
	for s in trip_drivers(members, trip):
		s.practice("driving", per * max(0.0, hours))


## Raid chains: several places in one trip, closest first. From one to the
## next is CHAIN_MULT of the next one's distance (they're already out in the
## field: a short hop, not a trip from home), for time, food and fuel; how
## dangerous and rich a place is still goes by its real distance.
const CHAIN_MULT := 0.25


## Places for one trip, closest first.
static func chain_order(locs: Array) -> Array:
	var out: Array = locs.duplicate()
	out.sort_custom(func(a, b): return float(a.distance_km) < float(b.distance_km))
	return out


## Kilometres a chain covers: out to the first, the hops between, home from
## the last.
static func chain_km(locs: Array) -> float:
	if locs.is_empty():
		return 0.0
	var o := chain_order(locs)
	var km: float = float(o[0].distance_km) + float(o[o.size() - 1].distance_km)
	for i in range(1, o.size()):
		km += float(o[i].distance_km) * CHAIN_MULT
	return km


## The known entry for a saved copy of a location (so what's found there is
## remembered on the right one), or the copy itself.
func resolve(loc: Dictionary) -> Dictionary:
	if loc in known:
		return loc
	for l in known:
		if str(l.get("key", "")) == str(loc.get("key", "")) and absf(float(l.get("distance_km", 0.0)) - float(loc.get("distance_km", 0.0))) < 0.01 and str(l.get("name", "")) == str(loc.get("name", "")):
			return l
	return loc


## On from where the party just was to the next place of its chain (they
## left the last map: `party` and the vehicles' data are in g).
func chain_on(g: Dictionary, party: Array, nxt: Dictionary) -> void:
	nxt = resolve(nxt)
	var chain: Array = g.get("chain", [])
	for i in range(chain.size() - 1, -1, -1):
		if resolve(chain[i]) == nxt:
			chain.remove_at(i)
	g["chain"] = chain
	g.kind = "travel"
	g.members = party
	g.loc = nxt
	g.walking_out = false
	g["chain_leg"] = true
	if not g.has("start_inv"):
		g["start_inv"] = {}
	for s in party:
		if not g.start_inv.has(s):
			g.start_inv[s] = pack_counts(s)
	g["trip"] = VehicleTrips.trip_for(g.get("veh_data", []), float(nxt.get("distance_km", 0.0)) * CHAIN_MULT, party.size())
	g.left = Game.time
	g.until = Game.time + travel_hours(nxt, g.trip, CHAIN_MULT, party) * 3600.0
	groups.append(g)
	Game.note("events", Lang.n("%s heads on to the %s (%.1f h).", "%s head on to the %s (%.1f h).", party.size()) % [_names(party), nxt.name, (g.until - g.left) / 3600.0], Color(0.7, 0.85, 1.0))


func away_names() -> Array:
	var out: Array = []
	for g in groups:
		for s in g.members:
			out.append(s)
	return out


## Hours: how long the scouts stay out (the slider): longer trips reach
## further and search more, short ones stay close.
## Longer trips are riskier.
func scout_injury_chance(hours: float) -> float:
	var sc: Dictionary = cfg().get("scout_trip", {})
	return min(float(sc.get("injury_max", 0.6)), float(sc.get("injury_base", 0.2)) + float(sc.get("injury_per_hour", 0.018)) * hours)


## The scouting range (the far edge of the ground searched, km) as hours of
## scouting on foot, and back.
static func scout_hours_for_km(km: float) -> float:
	var sc: Dictionary = Content.balance().get("exploration", {}).get("scout_trip", {})
	return maxf(1.0, (km - float(sc.get("far_base_km", 1.0))) / maxf(0.01, float(sc.get("km_per_hour_far", 0.45))))


static func scout_km_for_hours(hours: float) -> float:
	return float(Locations.trip_band(hours)[1])


## How much quicker scouting in this vehicle is than on foot: by its speed
## (up to scout_drive_speedup_max: they still stop and look round), and the
## driver.
func scout_speedup(members: Array, trip: Dictionary) -> float:
	if trip.is_empty():
		return 1.0
	var by_speed: float = clampf(float(trip.get("kmh", 0.0)) / maxf(0.1, float(cfg().get("walk_kmh", 4.0))), 1.0, float(cfg().get("scout_drive_speedup_max", 4.0)))
	return by_speed * drive_mult(members, trip)


## Scouts eat and drink from their packs too, at half rate (TravelFood.scout_mult):
## the rest they scavenge on the way. start: as for send_expedition.
## hours: the ground to cover, as hours on foot (scout_hours_for_km).
## vh: a vehicle to scout in (drivable, fuel for the driving): the same
## ground in less time (scout_speedup). A cart doesn't help scouting.
func send_scouts(members: Array, hours: float = 8.0, start: Dictionary = {}, vh = null) -> void:
	if members.is_empty():
		return
	var trip := scout_trip_info(vh, hours, members.size())
	if not trip.is_empty() and not vh.can_drive_to(world.arrival_cell()):
		Game.note("events", tr("The %s cannot leave the base. The scouts go on foot.") % vh.vname, Color(1, 0.6, 0.5))
		trip = {}
	var out_h: float = hours / scout_speedup(members, trip)
	var g := {"kind": "scout", "members": members, "hours": out_h, "search_hours": hours, "until": Game.time + out_h * rng.randf_range(0.9, 1.1) * 3600.0, "left": Game.time, "walking_out": true,
		"start_inv": {}, "food_mult": TravelFood.scout_mult()}
	for s in members:
		g.start_inv[s] = start.get(s, pack_counts(s))
	if not trip.is_empty():
		g["trip"] = trip
		g["veh"] = vh
		world.depart_with_vehicle(members, vh, "drive")
	else:
		for s in members:
			world.depart_survivor(s)
	groups.append(g)
	if world.horde != null:
		world.horde.party_left(members.size())
	Game.note("events", Lang.n("%s sets out to scout the area.", "%s set out to scout the area.", members.size()) % [_names(members)], Color(0.7, 0.85, 1.0))


## Start: what each member carried before packing supplies ({s: counts});
## anything beyond that is put away when they come home.
## vh: a vehicle they take (driven, or a cart pulled along).
func send_expedition(loc: Dictionary, members: Array, start: Dictionary = {}, vh = null, chain: Array = []) -> void:
	if members.is_empty():
		return
	var trip := {}
	if vh != null and is_instance_valid(vh) and not vh.can_drive_to(world.arrival_cell()):
		Game.note("events", tr("The %s cannot leave the base. The expedition is cancelled.") % vh.vname, Color(1, 0.6, 0.5))
		return
	if vh != null and is_instance_valid(vh):
		var inf: Dictionary = VehicleTrips.info(vh, float(loc.distance_km), members.size())
		if inf.mode == "drive" and inf.ok:
			trip = {"mode": "drive", "kmh": inf.kmh, "burn": [inf.fuel], "ids": [vh.uid]}
		elif inf.mode == "drag":
			trip = {"mode": "drag"}
		else:
			vh = null
	var g := {"kind": "travel", "members": members, "loc": loc, "until": Game.time + travel_hours(loc, trip, 1.0, members) * 3600.0, "left": Game.time, "start_inv": {}, "walking_out": true, "trip": trip}
	if not chain.is_empty():
		g["chain"] = chain.duplicate()   # the places after this one, closest first
	for s in members:
		g.start_inv[s] = start.get(s, pack_counts(s))
	if vh != null:
		g["veh"] = vh
		world.depart_with_vehicle(members, vh, str(trip.mode))
	else:
		for s in members:
			world.depart_survivor(s)
	groups.append(g)
	if world.horde != null:
		world.horde.party_left(members.size())
	Game.note("events", Lang.n("%s heads out to the %s%s.", "%s head out to the %s%s.", members.size()) % [_names(members), loc.name,
		(Lang.n(", then %d more place", ", then %d more places", chain.size()) % chain.size()) if not chain.is_empty() else ""], Color(0.7, 0.85, 1.0))


func start_return(g: Dictionary, party: Array) -> void:
	g.kind = "return"
	g.members = party
	g.erase("chain")
	g.erase("chain_leg")
	# anyone who joined out there keeps what they came with
	if not g.has("start_inv"):
		g["start_inv"] = {}
	for s in party:
		if not g.start_inv.has(s):
			g.start_inv[s] = pack_counts(s)
	g.left = Game.time
	g["trip"] = VehicleTrips.trip_for(g.get("veh_data", []), float(g.loc.get("distance_km", 0.0)), party.size())
	g.until = Game.time + travel_hours(g.loc, g.trip, 1.0, party) * 3600.0
	if not party.is_empty():
		groups.append(g)


## Calls a group back early. Travellers need as long to come back as they
## have walked so far; scouts wander rather than walk straight, so a tenth.
func recall(g: Dictionary) -> void:
	if not g in groups or g.kind == "return":
		return
	if g.get("walking_out", false):
		# not off the map yet: they just stay (those already gone step back in)
		groups.erase(g)
		if g.has("veh") and is_instance_valid(g.veh):
			g.veh.trip = {}
			g.veh.ai = {"goal": Vector2i(-1, -1)}
			for r in g.veh.riders.keys():
				g.veh.unboard(r)
		for d in g.get("veh_data", []):
			world.park_vehicle_near(d, world.arrival_cell())
		for s in g.members:
			if s in world.survivors:
				s.departing = false
				s.release_drag()
				s._cancel_job()
			else:
				world.attach_survivor(s, world.arrival_cell())
		Game.note("events", Lang.n("%s stays home.", "%s stay home.", g.members.size()) % [_names(g.members)], Color(0.7, 0.85, 1.0))
		return
	if g.get("chain_leg", false) and g.kind == "travel":
		# between two places of a chain: home from out there, not back to the last one
		TravelFood.eat_leg(g.members, (Game.time - float(g.left)) / 3600.0, 1.0, g.get("veh_data", []))
		drive_practice(g.members, g.get("trip", {}), (Game.time - float(g.left)) / 3600.0)
		g.erase("chain")
		g.erase("chain_leg")
		g.kind = "return"
		g["trip"] = VehicleTrips.trip_for(g.get("veh_data", []), float(g.loc.get("distance_km", 0.0)), g.members.size())
		g.left = Game.time
		g.until = Game.time + travel_hours(g.loc, g.trip, 1.0, g.members) * 3600.0
		Game.note("events", Lang.n("%s heads home instead (%.1f h).", "%s head home instead (%.1f h).", g.members.size()) % [_names(g.members), (g.until - g.left) / 3600.0], Color(0.7, 0.85, 1.0))
		return
	var walked: float = Game.time - float(g.left)
	if g.kind == "scout":
		walked *= 0.1
		g["recalled"] = true
	if g.kind == "travel":
		TravelFood.eat_leg(g.members, walked / 3600.0, 1.0, g.get("veh_data", []))   # the way out so far
		drive_practice(g.members, g.get("trip", {}), walked / 3600.0)
	elif g.kind == "scout":
		TravelFood.eat_leg(g.members, (Game.time - float(g.left)) / 3600.0, float(g.get("food_mult", 1.0)), g.get("veh_data", []))
	g.kind = "return" if g.kind == "travel" else "scout_return"
	g.left = Game.time
	g.until = Game.time + walked
	if not g.has("loc"):
		g["loc"] = {"name": "scouting", "distance_km": 0.0}
	Game.note("events", Lang.n("%s turns back (%.1f h).", "%s turn back (%.1f h).", g.members.size()) % [_names(g.members), walked / 3600.0], Color(0.7, 0.85, 1.0))


## Scouting in this vehicle: the trip ({mode "drive", kmh, burn, ids}), or
## {} if it can't (not drivable, too few seats, not enough fuel: why()).
func scout_trip_info(vh, hours: float, party: int) -> Dictionary:
	if vh == null or not is_instance_valid(vh):
		return {}
	# (out to the far edge, round it and back: scout_drive_km_per_range km of road a km of range)
	var km: float = scout_km_for_hours(hours) * float(cfg().get("scout_drive_km_per_range", 3.0))
	var inf: Dictionary = VehicleTrips.info(vh, km * 0.5, party)   # (it checks for "there and back")
	if inf.mode != "drive" or not inf.ok:
		return {}
	var all: Dictionary = VehicleTrips.info(vh, km, party)
	return {"mode": "drive", "kmh": inf.kmh, "burn": [all.fuel], "ids": [vh.uid]}


## Generic places (forest, field, river, swamp): scouts always report each
## kind that isn't on the known list already.
func wild_finds() -> Array:
	var out: Array = []
	for kind in WildMap.KINDS:
		var have := false
		for l in known:
			if l.get("wild", "") == kind and not l.has("extra"):
				have = true
		if not have:
			out.append(WildMap.make_location(kind, rng))
	return out


## Map extras that have had their time: gone from the list (not while a
## party is on its way there or on the spot).
func _expire() -> void:
	for l in known.duplicate():
		if not l.has("expires") or Game.time < float(l.expires):
			continue
		var busy := false
		for g in groups:
			if g.get("loc") == l or (g.get("chain", []) as Array).has(l):
				busy = true
		var sw = Game.world
		if sw != null and sw != world and sw.get("site") != null and sw.site.get("loc") == l:
			busy = true
		if busy:
			continue
		forget(l)
		Game.note("events", tr("The %s (%.1f km) is gone: %s.") % [l.name, float(l.distance_km), _gone_why(str(l.get("extra", "")))], Color(0.85, 0.8, 0.65))


static func _gone_why(id: String) -> String:
	return {"mx_supplydrop": Lang.t("someone else took the supplies"), "mx_drugdeal": Lang.t("the survivors moved on"),
		"mx_surrounded_vehicle": Lang.t("the dead overran it"), "mx_bandits_block": Lang.t("the bandits moved on"),
		"mx_collegekids": Lang.t("nothing is left of the camp")}.get(id, "it has been abandoned")


## Spotted: a map extra, added to the known places. Returns it ({} if none).
func spot_extra(why: String = "") -> Dictionary:
	var l: Dictionary = MapExtras.make_location(rng)
	if l.is_empty():
		return l
	known.append(l)
	if why != "":
		Game.alert("party", tr("%s: %s, %.1f km away. Available for about %d h.") % [why, l.name, l.distance_km, int(MapExtras.hours_left(l))], Color(0.6, 1, 0.75), world.arrival_cell())
	return l


func forget(loc: Dictionary) -> void:
	loc.erase("memory")   # what it looked like goes with it
	known.erase(loc)


## The base was paused while a party was on site: push every timer back.
func shift(dt: float) -> void:
	for g in groups:
		g.until += dt
		g.left += dt


func tick() -> void:
	_expire()
	for g in groups.duplicate():
		# the clock starts when the last of them has walked off the map
		if g.get("walking_out", false):
			g.members = g.members.filter(func(s): return is_instance_valid(s) and s.alive)
			if g.members.is_empty():
				groups.erase(g)
				continue
			var still := false
			for s in g.members:
				if s in world.survivors:
					still = true
			if g.has("veh") and is_instance_valid(g.veh) and g.veh in world.vehicles:
				if not still and g.veh.riders.is_empty() and (g.veh.dragger == null or not g.veh.dragger in world.survivors):
					world.vehicle_departed(g.veh)   # everyone's gone: it goes with them, never left waiting
				else:
					still = true
			if still:
				continue
			var dur: float = float(g.until) - float(g.left)
			g.left = Game.time
			g.until = Game.time + dur
			g.walking_out = false
			continue
		if Game.time < g.until:
			continue
		groups.erase(g)
		for s in g.members:
			if s in world.survivors:
				world.detach_survivor(s)   # still walking out: they are gone now
		match g.kind:
			"scout":
				_scouts_back(g)
			"travel":
				# the walk there: eaten and drunk from the packs
				TravelFood.eat_leg(g.members, (g.until - g.left) / 3600.0, 1.0, g.get("veh_data", []))
				VehicleTrips.burn_trip(g.get("veh_data", []), g.get("trip", {}))
				drive_practice(g.members, g.get("trip", {}), (g.until - g.left) / 3600.0)
				arrived.emit(g)
			"return":
				_party_back(g)
			"scout_return":
				TravelFood.eat_leg(g.members, (g.until - g.left) / 3600.0, float(g.get("food_mult", 1.0)), g.get("veh_data", []))
				_scout_vehicles_back(g, (g.until - g.left) / 3600.0)
				for s in g.members:
					_road_fatigue(s, (g.until - g.left) / 3600.0)
					world.attach_survivor(s, world.arrival_cell())
					_put_away(s, g)
				Game.alert("party", tr("The scouts returned early with nothing new to report."), Color(0.7, 0.85, 1.0), world.arrival_cell())


## What's left of the supplies (and anything picked up) goes back into storage.
func _put_away(s, g: Dictionary) -> int:
	var start: Dictionary = g.get("start_inv", {}).get(s, {})
	if typeof(start) != TYPE_DICTIONARY:
		start = {}
	var trip = Jobs.TripJob.new(tr("Putting supplies away") if g.kind in ["scout", "scout_return"] else tr("Putting the loot away"))
	trip.kind = "order"
	var dest := {}
	var n := unpack_extras(s, start, func(inst, main_id):
		# a filled container is the liquid in it: it goes where that goes
		var key: String = main_id
		var held := Supplies.contents(inst)
		if not held.is_empty():
			key = str(held.id)
		if not dest.has(key):
			var to: Vector2i = world.sort_dst(key, world.zones.size(), s.cell())
			dest[key] = to if to.x >= 0 else world.drop_cell()   # no zone: the middle of the base
		s.carrying.append(inst)
		trip.loads.append([inst, dest[key], str(inst.id), int(inst.n)]))
	if not trip.loads.is_empty():
		s.job = trip
		s.job_text = trip.label
	return n


## Walking tires (food and water on the road: TravelFood).
func _road_fatigue(s, hours: float) -> void:
	var n: Dictionary = Content.balance().get("needs", {})
	s.fatigue += float(n.get("fatigue_per_hour", 12)) * hours * 0.6


func _scouts_back(g: Dictionary) -> void:
	var back: Array = []
	var hours: float = (g.until - g.left) / 3600.0
	# what they ate and drank on the way: from their packs, at the scouting rate
	TravelFood.eat_leg(g.members, hours, float(g.get("food_mult", TravelFood.scout_mult())), g.get("veh_data", []))
	for s in g.members:
		_road_fatigue(s, hours)
		if rng.randf() < scout_injury_chance(float(g.get("hours", 8.0))):
			var weak: bool = s.hp < s.max_hp * 0.4
			var dmg := rng.randf_range(10.0, 35.0)
			if weak and rng.randf() < 0.5:
				Game.note("events", tr("%s never came back from scouting.") % s.sname, Color(1, 0.35, 0.3))
				s.queue_free()
				for o in world.survivors:
					o.morale_events.append({"id": "o6_morale_friend_died", "arg": "", "value": -15.0, "t": 72.0 * 3600.0})
				continue
			s.hp = max(1.0, s.hp - dmg)
			if rng.randf() < 0.4:
				s.effects["bleed"] = {"i": 1, "t": -1.0, "age": 0.0}
			Game.note("events", tr("%s was injured while scouting.") % s.sname, Color(1, 0.65, 0.45))
		back.append(s)
	if back.is_empty():
		return
	# (the ground they covered: in a vehicle, in fewer hours)
	var trip_h: float = float(g.get("search_hours", g.get("hours", 8.0)))
	var found := Locations.scout_trip(rng, trip_h, back.size(), known_keys, known)
	var band := Locations.trip_band(trip_h)
	_scout_vehicles_back(g, hours)
	# and now and then one of CBN's map extras: a supply drop, a crash site…
	if rng.randf() < float(MapExtras.cfg().get("scout_chance", 0.5)):
		var mx: Dictionary = MapExtras.make_location(rng)
		if not mx.is_empty():
			found.append(mx)
	var real := found.size()
	found.append_array(wild_finds())
	known.append_array(found)
	for s in back:
		s.practice("survival", 6.0 * hours)
		world.attach_survivor(s, world.arrival_cell())
		_put_away(s, g)
	var names: PackedStringArray = []
	for l in found:
		names.append(tr("%s (%.1f km)") % [l.name, l.distance_km])
	if real == 0:
		names.append(tr("nothing new within %.0f-%.0f km. Try a longer trip") % [band[0], band[1]])
	Game.alert("party", tr("Scouts are back. New locations: %s.") % ", ".join(names), Color(0.6, 1, 0.6), world.arrival_cell())


## Scouts back in their vehicle: its fuel (for the share of the trip they
## were out), the driver's practice, the vehicle parked at home.
func _scout_vehicles_back(g: Dictionary, hours: float) -> void:
	var datas: Array = g.get("veh_data", [])
	if datas.is_empty():
		return
	var trip: Dictionary = g.get("trip", {})
	var share: float = clampf(hours / max(0.1, float(g.get("hours", 8.0))), 0.0, 1.0)
	var burns: Array = []
	for b in trip.get("burn", []):
		var part := {}
		for ft in b:
			part[ft] = ceil(float(b[ft]) * share)
		burns.append(part)
	VehicleTrips.burn_trip(datas, {"ids": trip.get("ids", []), "burn": burns})
	drive_practice(g.members, trip, hours)
	for d in datas:
		world.park_vehicle_near(d, world.arrival_cell())
	g.erase("veh_data")


func _party_back(g: Dictionary) -> void:
	var n_items := 0
	var road_h: float = (g.until - g.left) / 3600.0
	TravelFood.eat_leg(g.members, road_h, 1.0, g.get("veh_data", []))   # the walk home
	VehicleTrips.burn_trip(g.get("veh_data", []), g.get("trip", {}))
	drive_practice(g.members, g.get("trip", {}), road_h)
	var back: Array = []
	# coming in facing the parking zone, if there is one
	var face := -PI / 2.0
	if not world.parking.is_empty():
		var ac: Vector2 = world.map.center(world.arrival_cell())
		var near := INF
		var to := Vector2.ZERO
		for k in world.parking:
			var pc: Vector2 = world.map.center(world.map.cell_of_idx(int(k)))
			if pc.distance_squared_to(ac) < near:
				near = pc.distance_squared_to(ac)
				to = pc - ac
		face = snappedf(to.angle(), PI / 2.0)
	for d in g.get("veh_data", []):
		var vh = world.park_vehicle_near(d, world.arrival_cell(), face)
		if vh != null:
			back.append(vh)
	g.erase("veh_data")
	for s in g.members:
		_road_fatigue(s, road_h)
		world.attach_survivor(s, world.arrival_cell())
		n_items += _put_away(s, g)
	# what they bring in the vehicles' cargo spaces counts too (unloaded
	# once they're parked)
	for vh in back:
		for p in vh.parts:
			n_items += p.items.size()
	# into the parking zone, if there's room: then out, and the cargo unloaded
	var crew: Array = g.members.filter(func(s): return s in world.survivors and s.alive)
	for vh in back:
		crew = world.park_home(vh, crew)
	var back_msg: String = tr("The expedition is back from the %s empty-handed.") % g.loc.name if n_items == 0 \
		else tr("The expedition is back from the %s with 1 stack of loot.") % g.loc.name if n_items == 1 \
		else tr("The expedition is back from the %s with %d stacks of loot.") % [g.loc.name, n_items]
	Game.alert("party", back_msg, Color(0.6, 1, 0.6), world.arrival_cell())


## Reading a found map marks a couple of places on yours. Returns their names.
func read_map(s) -> Array:
	var found := Locations.scout(rng, rng.randi_range(1, 2), known_keys)
	known.append_array(found)
	var names: Array = []
	for l in found:
		names.append(tr("%s (%.1f km)") % [l.name, l.distance_km])
	s.practice("survival", 2.0)
	return names


## {id: n} of a survivor's pack.
static func pack_counts(s) -> Dictionary:
	var out := {}
	for it in Supplies.flat(s.inventory):   # (containers, and the liquid in them)
		out[it.id] = int(out.get(it.id, 0)) + (1 if it.has("loaded") else int(it.n))
	return out


## Takes out of the pack whatever goes beyond `start` ({id: n}) and hands
## each stack to `put(inst, id)` (id: what it came out with). The wielded weapon stays. Returns the stacks moved.
static func unpack_extras(s, start: Dictionary, put: Callable) -> int:
	var w: Dictionary = s.wielded() if s.wield >= 0 else {}   # (a bionic weapon isn't in the pack)
	var wn := 0
	if not w.is_empty():
		wn = 1 if w.has("loaded") else int(w.n)
		s._remove_index(s.inventory.find(w))   # keep it out of the count
	# things first, then containers, then liquids (which bring what they need)
	var ids: Array = pack_counts(s).keys()
	ids.sort_custom(func(a, b): return _unpack_rank(a) < _unpack_rank(b))
	var moved := 0
	for id in ids:
		var keep := int(start.get(id, 0))
		if not w.is_empty() and w.id == id:
			keep = max(0, keep - wn)
		var extra: int = int(pack_counts(s).get(id, 0)) - keep
		if extra <= 0:
			continue
		# (a liquid left over once the extra containers are out: poured
		# from their own containers into others where it's put away)
		for inst in (s.remove_items(id, extra) if Supplies.is_liquid(id) else s.pack_remove(id, extra)):
			put.call(inst, id)
			moved += 1
	if not w.is_empty():
		s.inventory.append(w)
		s.wield = s.inventory.size() - 1
	elif s.wield == -1:
		s._auto_wield()
	return moved


static func _unpack_rank(id: String) -> int:
	if Supplies.is_liquid(id):
		return 2
	if Supplies.container_ml(id) > 0.0:
		return 1
	return 0


static func _names(members: Array) -> String:
	var n: PackedStringArray = []
	for s in members:
		n.append(s.sname)
	return ", ".join(n)
