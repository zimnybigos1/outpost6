## Zombie special attacks and evolution.
extends "res://tests/lib/test_case.gd"
const MS = preload("res://scripts/game/monster_specials.gd")




func run(main) -> void:
	var world = main.world
	var map = world.map
	var s = world.survivors[0]
	for o in world.survivors:
		if o != s:
			o.position = map.center(world.base_center)
	var open: Vector2i = map.nearest_passable(world.base_rect.end + Vector2i(8, 8))
	s.position = map.center(open)
	s.priorities = {"combat": 0, "build": 0, "craft": 0, "haul": 0}
	s.hp = s.max_hp
	# evolution
	var rng := RandomNumberGenerator.new()
	rng.seed = 1
	var changed := 0
	for i in 200:
		if MS.evolve("mon_zombie", 120.0, rng) != "mon_zombie":
			changed += 1
	var early := 0
	for i in 200:
		if MS.evolve("mon_zombie", 1.0, rng) != "mon_zombie":
			early += 1
	check("zombies evolve with time (CBN upgrades)", changed > 100 and early < 20, [changed, early])
	# boomer bile
	var b = world.spawn_monster("mon_boomer", open + Vector2i(3, 0), true)
	b.target = s
	for k in b.specials:
		b.specials[k].t = 0.0
	b.attack_cd = 0.0
	var used: bool = MS.try_ranged(world, b, s, 3.0)
	check("boomer has BOOMER and uses it at range", b.specials.has("BOOMER") and used, b.specials.keys())
	var bile := false
	for x in range(1, 4):
		if world.fields.has(open + Vector2i(x, 0), "fd_bile"):
			bile = true
	check("bile field on the ground", bile)
	b.hp = 0.0
	b.die()
	check("boomer bursts into bile on death", world.fields.has(open + Vector2i(3, 0), "fd_bile"))
	# acid
	var hp0: float = s.hp
	world.fields.add(s.cell(), "fd_acid", 2)
	for i in 120:
		world.fields.tick(1.0 / 60.0)
	check("acid field burns", s.hp < hp0, [hp0, s.hp])
	world.fields.cells.clear()
	s.hp = s.max_hp
	s.effects.clear()
	# smash knockback + generic monster_attacks
	s.worn.clear()   # profession armour would soak the hit
	var brute = world.spawn_monster("mon_zombie_brute", open + Vector2i(1, 0), true)
	var p0: Vector2 = s.position
	var dealt: float = 0.0
	for i in 10:
		dealt = MS.melee(world, brute, s, "smash" if Content.monster_attacks.has("smash") else "SMASH")   # (0.13.0: built in)
		if dealt > 0.0:
			break
	check("smash (monster_attacks.json, or built in) hits hard and knocks back", dealt >= 5.0 and s.position.distance_to(p0) > 2.0, [dealt, s.position.distance_to(p0)])
	brute.hp = 0.0
	brute.die()
	s.hp = s.max_hp
	s.position = map.center(open)
	# shriek alerts monsters
	var shr = world.spawn_monster("mon_zombie_shrieker", open + Vector2i(4, 4), true)
	var far = world.spawn_monster("mon_zombie", open + Vector2i(15, 4), false)
	far.target = null
	far.alert_cell = Vector2i(-1, -1)
	for k in shr.specials:
		shr.specials[k].t = 0.0
	MS._ranged(world, shr, s, "SHRIEK", 5.0)
	check("shriek alerts zombies far away", far.alert_cell.x >= 0, shr.specials.keys())
	# stun
	MS.stun(s, 1.0)
	var pos0: Vector2 = s.position
	s.controlled = false
	s.tick(0.1)
	check("stunned survivors can't act", s.stun_t > 0.0 and s.position == pos0)
	s.stun_t = 0.0
	# leap
	var hunter = world.spawn_monster("mon_zombie_hunter", open + Vector2i(4, 0), true)
	var hp_pos: Vector2 = hunter.position
	hunter.leap_to(s.position)
	for i in 30:
		hunter.tick(1.0 / 60.0)
	check("leap moves the monster fast", hunter.position.distance_to(hp_pos) > map.T * 2.0)
	for m in world.monsters.duplicate():
		m.hp = 0.0
		m.die()
	world.fields.cells.clear()
	finish()
