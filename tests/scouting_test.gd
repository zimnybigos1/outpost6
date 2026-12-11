## Several scouting parties at once: one coming back doesn't bring the others.
extends "res://tests/lib/test_case.gd"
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
	finish()
