## CBN static spawns for raid sites.
##  - Monster group picks: MonsterGroupManager::GetResultFromGroup (a roll out
##    of freq_total, 1000 by default; entries active after "starts" hours and
##    before "ends"; packs; each pick costs max(1, cost_multiplier x pack);
##    the group's default monster fills the rest of the roll).
##  - Mapgen place_monsters: one_in(chance), then density x 10..50 worth of
##    picks (map::place_spawns); without a density of its own it uses the
##    place's monster density: the overmap "mondensity" of the 7x7 overmap
##    tiles around it, / 100 (map::generate).
##  - Overmap terrain "spawns": per overmap tile and floor, chance% (with
##    SPAWN_DENSITY above the cap turned into more monsters) of population
##    min..max worth of picks.
extends RefCounted

const Units = preload("res://scripts/core/units.gd")
const MON_RADIUS := 3


static func _x() -> Dictionary:
	return Content.balance().get("exploration", {})


## SPAWN_DENSITY (scenario exploration.spawn_density).
static func spawn_density() -> float:
	return float(_x().get("spawn_density", 1.0))


## Hours since the cataclysm, for monster group entries' "starts" / "ends".
static func hours() -> float:
	return (float(_x().get("cataclysm_days_before_start", 0.0)) + Game.days_since_arrival()) * 24.0


## One pick from a monster group: {"id", "n" (pack size), "cost"}. "id" is
## "" when nothing comes of it.
## The season and hour group "conditions" are checked against (set by the
## world before it rolls; "" = any).
static var now_season := ""
static var now_hour := -1.0


## CBN monster group conditions: any of the listed times of day, and any of
## the listed seasons.
static func conditions_ok(conds) -> bool:
	if typeof(conds) != TYPE_ARRAY or conds.is_empty():
		return true
	var tod := []
	var sea := []
	for c in conds:
		var k := str(c)
		if k in ["DAY", "NIGHT", "DAWN", "DUSK"]:
			tod.append(k)
		elif k in ["SPRING", "SUMMER", "AUTUMN", "WINTER"]:
			sea.append(k)
	if not sea.is_empty() and now_season != "" and not now_season.to_upper() in sea:
		return false
	if not tod.is_empty() and now_hour >= 0.0:
		var h := now_hour
		var now := "NIGHT"
		if h >= 5.0 and h < 7.0:
			now = "DAWN"
		elif h >= 7.0 and h < 18.0:
			now = "DAY"
		elif h >= 18.0 and h < 20.0:
			now = "DUSK"
		if not now in tod:
			return false
	return true


## Whether a monster group entry is about at `at_hours` (default now): after
## its "starts", before its "ends".
static func entry_active(e: Dictionary, at_hours: float = -1.0) -> bool:
	if at_hours < 0.0:
		at_hours = hours()
	var st := _hours_of(e.get("starts", 0))
	var en := _hours_of(e.get("ends", 0))
	return not (st > 0.0 and at_hours <= st) and not (en > 0.0 and at_hours >= en)


static func pick(group: String, rng: RandomNumberGenerator, at_hours: float = -1.0, depth: int = 0) -> Dictionary:
	if at_hours < 0.0:
		at_hours = hours()
	var g: Dictionary = Content.monster_groups.get(group, {})
	if g.is_empty():
		return {"id": group if Content.monsters.has(group) else "", "n": 1, "cost": 1}
	var roll := rng.randi_range(1, max(1, int(g.get("freq_total", 1000))))
	for e in g.get("monsters", []):
		if typeof(e) != TYPE_DICTIONARY:
			continue
		if not entry_active(e, at_hours):
			continue
		if not conditions_ok(e.get("conditions", [])):
			continue
		var f := int(e.get("freq", e.get("weight", 1)))
		if f < roll:
			roll -= f
			continue
		var n := 1
		var ps = e.get("pack_size", null)
		if typeof(ps) == TYPE_ARRAY and ps.size() >= 2 and int(ps[1]) > 1:
			n = rng.randi_range(int(ps[0]), int(ps[1]))
		var cost: int = max(1, int(e.get("cost_multiplier", 1)) * n)
		if e.has("group") and depth < 4:
			var sub := pick(str(e.group), rng, at_hours, depth + 1)
			return {"id": sub.id, "n": sub.n * n, "cost": cost}
		return {"id": str(e.get("monster", "")), "n": n, "cost": cost}
	return {"id": str(g.get("default", "")), "n": 1, "cost": 1}


static func _hours_of(v) -> float:
	if typeof(v) == TYPE_STRING:
		return Units.time_s(v) / 3600.0
	return float(v)


## CBN roll_remainder: the whole part, plus one with the fraction as the odds.
static func roll_remainder(v: float, rng: RandomNumberGenerator) -> int:
	return int(v) + (1 if rng.randf() < v - floor(v) else 0)


## The monster density of a place: mondensity of the 7x7 overmap tiles round
## it / 100. Our places stand alone, so their neighbours are estimated from
## the kind of place: houses and shops on the edge of town, downtown, or
## out in the country. Kept with the location once rolled.
static func density(loc: Dictionary) -> float:
	if loc.has("mon_density"):
		return float(loc.mon_density)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(str(loc.get("key", loc.get("name", ""))) + str(loc.get("distance_km", 0.0)))
	var own := 0.0
	var tiles: Array = loc.get("tiles", [])
	var n := 0
	for t in tiles:
		if t.size() < 3 or int(t[2]) == 0:
			own += mondensity(str(t[1]))
			n += 1
	var kind := str(loc.get("kind", "special"))
	var x: Dictionary = _x().get("neighbourhood", {})
	var fill: Array = x.get(kind, x.get("special", [0.0, 0.1]))
	var f := rng.randf_range(float(fill[0]), float(fill[fill.size() - 1]))
	# the ring of tiles round it: city blocks (mondensity 2) in that share
	var cells: int = (MON_RADIUS * 2 + 1) * (MON_RADIUS * 2 + 1)
	var d: float = (own / max(1, n) + 2.0 * f * float(cells - 1)) / 100.0
	loc["mon_density"] = d
	return d


## Overmap terrain mondensity (copy-from resolved by Content).
static func mondensity(oter: String) -> float:
	return float(Content.overmap_terrain.get(oter, {}).get("mondensity", 0))


static func oter_spawns(oter: String) -> Dictionary:
	var sp = Content.overmap_terrain.get(oter, {}).get("spawns", {})
	return sp if typeof(sp) == TYPE_DICTIONARY else {}


## How much an overmap tile's static spawns are worth (0 if they don't come):
## CBN map::generate.
static func oter_budget(sp: Dictionary, rng: RandomNumberGenerator) -> int:
	if sp.is_empty() or str(sp.get("group", "")) == "":
		return 0
	var chance := float(sp.get("chance", 100))
	var odds := chance * spawn_density()
	var max_odds := 100.0 - (100.0 - chance) / 2.0
	var mult := 1.0
	if odds > max_odds:
		mult = odds / max_odds
		odds = max_odds
	if rng.randf() * 100.0 >= odds:
		return 0
	var pop = sp.get("population", [1, 1])
	var lo := int(pop[0]) if typeof(pop) == TYPE_ARRAY else int(pop)
	var hi := int(pop[pop.size() - 1]) if typeof(pop) == TYPE_ARRAY else int(pop)
	return roll_remainder(mult, rng) * rng.randi_range(lo, hi)


## Map::place_spawns: how much a place_monsters entry is worth once its
## chance came up.
static func place_budget(dens: float, rng: RandomNumberGenerator) -> int:
	return roll_remainder(dens * spawn_density() * rng.randf_range(10.0, 50.0), rng)
