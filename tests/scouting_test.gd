## Scouting: several parties at once (one coming back doesn't bring the
## others), and a trip's length: distance, number of finds, diminishing returns.
extends "res://tests/lib/test_case.gd"
const Locations = preload("res://scripts/game/locations.gd")
var world




func frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


func group_of(s):
	for g in world.expl.groups:
		if s in g.members:
			return g
	return null


func home(s) -> bool:
	return s in world.survivors and not s.departing


func run(main) -> void:
	world = main.world
	var a = world.survivors[0]
	var b = world.survivors[1]
	var c = world.survivors[2]
	Game.set_speed(4)
	# case 1: B leaves while A is still walking out; A comes back on its timer
	world.expl.send_scouts([a])
	await frames(20)
	world.expl.send_scouts([b])
	await frames(20)
	world.expl.send_scouts([c])
	await frames(900)
	check("all three parties walked out", not a in world.survivors and not b in world.survivors and not c in world.survivors, [a.job_text, b.job_text, c.job_text])
	group_of(a).until = Game.time
	await frames(10)
	check("A back", home(a))
	check("B and C still away after A returns", not b in world.survivors and not c in world.survivors and group_of(b) != null and group_of(c) != null)
	# case 2: recall B
	world.expl.recall(group_of(b))
	group_of(b).until = Game.time
	await frames(10)
	check("B back after recall", home(b))
	check("C still away after B's recall", not c in world.survivors and group_of(c) != null, world.expl.groups.size())
	# case 3: A goes out again and comes back while C is away
	world.expl.send_scouts([a])
	await frames(900)
	group_of(a).until = Game.time
	await frames(10)
	check("A back again", home(a))
	check("C still away", not c in world.survivors and group_of(c) != null)
	_trip_length(main)
	finish()


## Scouting trip length: distance, number of finds, diminishing returns.
func _trip_length(main) -> void:
	var w = main.world
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var b6: Array = Locations.trip_band(6.0)
	var b36: Array = Locations.trip_band(36.0)
	print("  bands: 6 h %.1f-%.1f km, 36 h %.1f-%.1f km" % [b6[0], b6[1], b36[0], b36[1]])
	check("short trips stay close", b6[1] < 5.0, b6)
	check("long trips reach further", b36[0] > b6[1] and b36[1] > 15.0, b36)
	check("more scouts search more", Locations.trip_searches(8.0, 3) > Locations.trip_searches(8.0, 1))
	# repeated short trips: the nearby places run out
	var known := {}
	var locs: Array = []
	var per_trip: Array = []
	var in_band := true
	for t in 12:
		var f: Array = Locations.scout_trip(rng, 6.0, 1, known, locs)
		for l in f:
			if l.distance_km < b6[0] - 0.01 or l.distance_km > b6[1] + 0.01:
				in_band = false
		locs.append_array(f)
		per_trip.append(f.size())
	print("  finds per 6 h trip: %s (chance now %d%%)" % [str(per_trip), int(Locations.trip_chance(6.0, locs) * 100.0)])
	check("finds land in the trip's distance band", in_band)
	var early: int = per_trip[0] + per_trip[1] + per_trip[2]
	var late: int = per_trip[9] + per_trip[10] + per_trip[11]
	check("short trips find less and less", late < early, [early, late])
	# a long trip is hardly affected by what's been found close by
	var p36: float = Locations.trip_chance(36.0, locs)
	check("a long trip still finds things (%d%%)" % int(p36 * 100.0), p36 > 0.8, p36)
	var long_finds := 0
	for t in 3:
		var f: Array = Locations.scout_trip(rng, 36.0, 1, known, locs)
		locs.append_array(f)
		long_finds += f.size()
	print("  three 36 h trips found %d" % long_finds)
	check("long trips find several places each", long_finds >= 12, long_finds)
	check("longer trips are riskier", w.expl.scout_injury_chance(36.0) > w.expl.scout_injury_chance(6.0))
	# a real trip
	var s = w.survivors[0]
	w.expl.send_scouts([s], 12.0)
	var g = w.expl.groups[-1]
	check("the trip lasts about as long as picked", abs((g.until - g.left) / 3600.0 - 12.0) <= 1.3, (g.until - g.left) / 3600.0)
