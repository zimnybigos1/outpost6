## Expedition locations from CBN overmap data: city buildings (houses,
## shops, parks from the regional settings, including multi-tile
## city_building entries) and overmap specials, with every floor they have
## (basements, upper floors, roofs, labs below ground). A tile is
## [position, overmap terrain, z]; floors whose mapgen is missing are left out.
extends RefCounted

## Places that are not raid targets (yet): the NPC factions' homes (the
## refugee center, Isherwood Farms, the Tacoma ranch, Hub 01, the occupied
## lumbermill / chem lab / scrapyard, the bikers' dump), and the test world.
const SKIP_IDS := ["evac_center", "Isherwood Farms", "ranch_camp", "hub_01", "Occupied Lumbermill", "Occupied Chem Lab", "Occupied Scrap Yard", "ws_biker_dump", "world"]
## Left out for their sheer size (and they aren't much of a raid): the
## nuclear plant (some 1.3 million tiles over ten floors) and the mall.
const TOO_BIG := ["nuclear power plant", "mall", "Central Lab"]
const SKIP := ["exodii", "isherwood", "refugee", "robofac"]
## The labs that are raid sites: CBN's microlabs and the big surface lab.
const LABS := ["4x4_microlab_surface", "4x4_microlab_vent_shaft", "lab_surface_big"]

## CBN's classic labs (lab_gen.gd): the surface stairs of the Lab and the
## Ice Lab are Lua mapgen in CBN; ours is a small fenced bunker.
const LAB_SURFACE := {"lab_stairs": "o6_lab_surface", "ice_lab_stairs": "o6_lab_surface"}
## "Mutable" specials built anyway: the Ice Lab (a classic lab, colder).
## The anthills (and the Lab with Anthill), the slime pit and the mine
## tunnels are CBN's C++ / Lua mapgen and stay out.
const MUTABLE_LABS := {"Ice Lab": "ice"}

static var _cache: Array = []


static func base_oter(id: String) -> String:
	for suf in ["_north", "_east", "_south", "_west"]:
		if id.ends_with(suf):
			return id.substr(0, id.length() - suf.length())
	return id


static func has_mapgen(base: String) -> bool:
	return Content.mapgen.has(base) or Content.mapgen_index.has(base)


static func oter_name(base: String) -> String:
	var o: Dictionary = Content.overmap_terrain.get(base, {})
	var n := Content.tr_name(o.get("name", ""))
	return n if n != "" else base.replace("_", " ")


static func _tiles_from(overmaps) -> Array:
	var out: Array = []
	if typeof(overmaps) != TYPE_ARRAY:
		return out  # "mutable" specials describe their layout differently; not supported yet
	for e in overmaps:
		if typeof(e) != TYPE_DICTIONARY:
			continue
		var p: Array = e.get("point", [0, 0, 0])
		var z: int = int(p[2]) if p.size() >= 3 else 0
		var oter := str(e.get("overmap", ""))
		if oter == "" or oter.begins_with("road"):
			continue
		var base := base_oter(oter)
		if z == 0 and LAB_SURFACE.has(base):
			base = LAB_SURFACE[base]
		if not has_mapgen(base):
			if z == 0:
				return []
			continue   # a floor we can't build: left as open air / rock
		out.append([Vector2i(int(p[0]), int(p[1])), base, z])
	return out


## Ground-floor tiles only (the size of the place on the surface).
## Places left out for size: TOO_BIG (by hand). Everything else is a raid
## target, however big (the Lab, the military base, the aircraft carrier ...).
static var no_cap := false       # (tests: build those too)
static var too_big: Array = []   # keys left out for size (the Debug tab and tests)


static func _too_big(id: String) -> bool:
	return id in TOO_BIG and not no_cap


static func ground(tiles: Array) -> Array:
	return tiles.filter(func(t): return t.size() < 3 or int(t[2]) == 0)


## Overmap terrain names that don't say what a place is (the roads and
## fields round a big special).
const GENERIC := ["road", "field", "forest", "lake", "parking lot", "dirt road", "car corner", "sidewalk", "open air", "rock", "solid earth",
	"river", "swamp", "grass", "empty lot", "dirt lot", "thick forest", "lake shore", "hiway", "highway", "bridge", "trail", "orchard", "lot", "minefield", "farm field", "fence", "runway", "taxiway", "perimeter wall"]


## A name: the commonest telling name among its ground-floor tiles (else
## the special's own id, tidied up).
# tr-begin
const NAMES := {"mil_base": "military base", "farm_horse": "horse farm", "farm_lot_forest": "farm", "farm_lot_2x4": "farm", "Farm_2side": "farm",
	"Industrial_Center": "industrial center", "farm_abandoned": "abandoned farm", "commercial_airport": "commercial airport", "lab_mutagen_6_level": "Laboratory (mutagen)",
	"sunken_lab": "sunken lab", "4x4_microlab": "microlab", "double_microlab": "microlab (two floors)", "physics_microlab": "physics microlab",
	"4x4_microlab_vent_shaft": "microlab (vent shaft)", "Lab": "laboratory", "Ice Lab": "ice lab"}
# tr-end


static func _name(tiles: Array, id: String = "") -> String:
	var g := ground(tiles)
	if NAMES.has(id):
		return Lang.t(NAMES[id])
	# a big special with a proper name of its own (Necropolis, Alcatraz
	# Prison, Central Lab…) goes by it
	if id != "" and (g.size() >= 4 or id.contains(" ")) and not id.contains("_") and id.substr(0, 1) == id.substr(0, 1).to_upper() and not id.substr(0, 1).is_valid_int():
		return id
	var counts := {}
	for t in g:
		var n := oter_name(t[1])
		if not n.to_lower() in GENERIC and not n.to_lower().contains("parking") and not n.to_lower().ends_with("runway"):
			counts[n] = int(counts.get(n, 0)) + 1
	var best := ""
	var bn := 0
	for n in counts:
		if counts[n] > bn:
			bn = counts[n]
			best = n
	if best != "":
		return best
	if id != "":
		return id.replace("_", " ").replace("ws ", "").strip_edges().capitalize()
	return oter_name((g[0] if not g.is_empty() else tiles[0])[1])


static func candidates() -> Array:
	if not _cache.is_empty():
		return _cache
	too_big.clear()
	var out: Array = []
	var seen := {}
	var city: Dictionary = Content.region().get("city", {})
	for cat in ["houses", "urban_houses", "shops", "urban_shops", "parks", "finales"]:
		var table = city.get(cat, {})
		if typeof(table) != TYPE_DICTIONARY:
			continue
		for id in table:
			if seen.has(id):
				continue
			var tiles: Array = []
			if Content.city_buildings.has(id):
				tiles = _tiles_from(Content.city_buildings[id].get("overmaps", []))
			elif has_mapgen(base_oter(id)):
				tiles = [[Vector2i.ZERO, base_oter(id)]]
			if tiles.is_empty() or ground(tiles).is_empty():
				continue
			if _too_big(str(id)):
				too_big.append(str(id))
				continue
			seen[id] = true
			out.append({"key": id, "kind": cat, "name": _name(tiles), "tiles": tiles,
				"weight": float(table[id]) * (2.0 if cat.contains("house") else 1.0), "spawns": _spawns(tiles)})
	# city buildings the region's lists leave out (offices, apartments, the
	# improvement superstore…): found now and then
	for id in Content.city_buildings:
		if seen.has(id) or _skip(str(id), []):
			continue
		var tiles2 := _tiles_from(Content.city_buildings[id].get("overmaps", []))
		if tiles2.is_empty() or ground(tiles2).is_empty():
			continue
		if _too_big(str(id)):
			too_big.append(str(id))
			continue
		seen[id] = true
		out.append({"key": id, "kind": "shops", "name": _name(tiles2), "tiles": tiles2, "weight": 3.0, "spawns": _spawns(tiles2)})
	for id in Content.overmap_specials:
		var sp: Dictionary = Content.overmap_specials[id]
		var locs: Array = Content.as_array(sp.get("locations", ["land"]))
		var land := false
		for l in locs:
			if not str(l) in ["water", "lake", "lake_shore", "river", "ocean"]:
				land = true
		if not land or seen.has(id):
			continue
		var tiles := _tiles_from(sp.get("overmaps", []))
		var labs := _labs(sp)
		if MUTABLE_LABS.has(id) and has_mapgen("o6_lab_surface"):
			tiles = [[Vector2i.ZERO, "o6_lab_surface", 0]]
			labs = [{"roots": [Vector2i.ZERO], "z": -1, "kind": MUTABLE_LABS[id], "up": true}]
		var lab: bool = id in LABS or str(id).to_lower().contains("lab")
		if tiles.is_empty() or _skip(id, tiles):
			continue
		if _too_big(str(id)):
			too_big.append(str(id))
			continue
		# underground only (the microlabs off the subway, the lab under a
		# lake): reached by a shaft dug down from the surface
		var shaft := false
		if ground(tiles).is_empty():
			for t in tiles:
				if has_mapgen(String(t[1])):
					shaft = true
					break
			if not shaft:
				continue
		seen[id] = true
		var sp_sp = sp.get("spawns", {})
		var nm: String = _name(tiles, id)
		var e := {"key": id, "kind": "special", "name": nm if not lab or nm.to_lower().contains("lab") else Lang.t("Laboratory (%s)") % nm, "tiles": tiles, "weight": 8.0 if lab else 25.0, "lab": lab,
			"spawns": sp_sp if typeof(sp_sp) == TYPE_DICTIONARY and not sp_sp.is_empty() else _spawns(tiles), "shaft": shaft}
		if not labs.is_empty():
			e["labs"] = labs
		out.append(e)
	_cache = out
	print("[Locations] %d expedition locations from CBN overmap data" % out.size())
	return out


## The classic labs a special has below it (CBN place_nested "lab_basement"):
## [{"roots": [overmap tiles], "z", "kind", "up": stairs up from the root}].
## Those on one floor are one lab (the sunken lab's four round its airlock,
## reached through the airlock, not from above).
static func _labs(sp: Dictionary) -> Array:
	var by_z := {}
	for e in Content.as_array(sp.get("place_nested", [])):
		if typeof(e) != TYPE_DICTIONARY or str(e.get("special", "")) != "lab_basement":
			continue
		var pt: Array = e.get("point", [0, 0, 0])
		var z: int = int(pt[2]) if pt.size() > 2 else 0
		if not by_z.has(z):
			by_z[z] = []
		by_z[z].append(Vector2i(int(pt[0]), int(pt[1])))
	var out: Array = []
	for z in by_z:
		out.append({"roots": by_z[z], "z": z, "kind": "lab", "up": by_z[z].size() == 1})
	return out


static func _skip(id: String, tiles: Array) -> bool:
	if id in SKIP_IDS:
		return true
	var low := id.to_lower()
	for t in tiles:
		low += " " + String(t[1]).to_lower()
	for k in SKIP:
		if low.contains(k):
			return true
	return false


static func _spawns(tiles: Array) -> Dictionary:
	for t in tiles:
		var o: Dictionary = Content.overmap_terrain.get(t[1], {})
		if o.has("spawns"):
			return o.spawns
	return {}


## Rolls a few new locations for a scouting trip.
## The distance band a scouting trip of `hours` searches, in km: [lo, hi].
static func trip_band(hours: float) -> Array:
	var sc: Dictionary = Content.balance().get("exploration", {}).get("scout_trip", {})
	var lo: float = float(sc.get("km_per_hour_near", 0.15)) * hours
	var hi: float = min(float(sc.get("km_per_hour_far", 0.45)) * hours + float(sc.get("far_base_km", 1.0)), float(sc.get("cap_km", 40.0)))
	return [lo, max(hi, lo + 1.0)]


## Chance one search on such a trip turns something up: the ring it covers
## holds about density x area places, and every place already known there
## makes a new one less likely. A short trip's small ring is picked over fast;
## a long trip's wide one hardly notices.
static func trip_chance(hours: float, known_locs: Array) -> float:
	var sc: Dictionary = Content.balance().get("exploration", {}).get("scout_trip", {})
	var band := trip_band(hours)
	var have := 0
	for l in known_locs:
		var d := float(l.get("distance_km", 0.0))
		if l.get("wild", "") == "" and d >= band[0] and d <= band[1]:
			have += 1
	var cap: float = max(1.0, float(sc.get("places_per_km2", 0.3)) * PI * (band[1] * band[1] - band[0] * band[0]))
	return clamp(1.0 - have / cap, float(sc.get("min_chance", 0.05)), 1.0)


## How many searches a trip makes: one per few hours, one more per extra scout.
static func trip_searches(hours: float, scouts: int) -> int:
	var sc: Dictionary = Content.balance().get("exploration", {}).get("scout_trip", {})
	return max(1, int(round(hours / float(sc.get("hours_per_search", 4.0))))) + max(0, scouts - 1)


## A scouting trip: finds within its distance band, fewer as the band fills up.
static func scout_trip(rng: RandomNumberGenerator, hours: float, scouts: int, known: Dictionary, known_locs: Array) -> Array:
	var band := trip_band(hours)
	var out: Array = []
	var cands := candidates()
	for i in trip_searches(hours, scouts):
		if rng.randf() >= trip_chance(hours, known_locs + out):
			continue
		var pick := _pick(rng, cands, known)
		if pick.is_empty():
			break
		known[pick.key] = true
		var loc: Dictionary = pick.duplicate(true)
		var lo: float = band[0]
		if pick.kind == "special" or pick.kind == "finales":
			lo = lerp(band[0], band[1], 0.5)   # the odd places are further out
		loc["distance_km"] = snappedf(max(0.3, rng.randf_range(lo, band[1])), 0.1)
		loc["visited"] = 0
		out.append(loc)
	return out


## Any kind of place can be found again, as another one of its kind (another
## house, another gas station); kinds not found yet are a little likelier
## (KNOWN_WEIGHT), so the variety still comes first.
const KNOWN_WEIGHT := 0.5


static func _pick(rng: RandomNumberGenerator, cands: Array, known: Dictionary) -> Dictionary:
	if cands.is_empty():
		return {}
	var total := 0.0
	for c in cands:
		total += c.weight * (KNOWN_WEIGHT if known.has(c.key) else 1.0)
	var r := rng.randf() * total
	for c in cands:
		r -= c.weight * (KNOWN_WEIGHT if known.has(c.key) else 1.0)
		if r <= 0.0:
			return c
	return cands[-1]


static func scout(rng: RandomNumberGenerator, n: int, known: Dictionary) -> Array:
	var cands := candidates()
	var out: Array = []
	# the more you've found, the further out the new finds are (nearby places
	# are found first); now and then something close turns up anyway
	var tier: float = known.size() / 3.0
	var sc: Dictionary = Content.balance().get("exploration", {}).get("scout_distance", {})
	var near_chance: float = float(sc.get("near_chance", 0.15))
	for i in n * 4:
		if out.size() >= n or cands.is_empty():
			break
		var c := _pick(rng, cands, known)
		known[c.key] = true
		var far: bool = c.kind == "special" or c.kind == "finales"
		var loc: Dictionary = c.duplicate(true)
		var lo: float = float(sc.get("min_km", 1.0)) + float(sc.get("min_per_tier", 0.8)) * tier
		var hi: float = float(sc.get("max_km", 6.0)) + float(sc.get("max_per_tier", 2.0)) * tier
		hi = min(hi, float(sc.get("cap_km", 40.0)))
		lo = min(lo, hi - 2.0)
		if far:
			lo += 3.0
			hi += 4.0
		if rng.randf() < near_chance:
			lo = 1.0
			hi = 3.5
		loc["distance_km"] = snappedf(rng.randf_range(lo, hi), 0.1)
		loc["visited"] = 0
		out.append(loc)
	return out
