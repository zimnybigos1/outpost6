## Gates, traps, prying and lockpicking.
extends "res://tests/lib/test_case.gd"
const D = preload("res://scripts/game/devices.gd")
const Jobs = preload("res://scripts/game/jobs.gd")
const IG = preload("res://scripts/core/itemgroups.gd")




func ticks(world, n: int) -> void:
	for i in n:
		world._tick(1.0 / 60.0)
		if i % 60 == 0:
			await get_tree().process_frame


func run(main) -> void:
	var world = main.world
	var map = world.map
	var s = world.survivors[0]
	# no stray wanderers near the test area
	for m in world.monsters.duplicate():
		m.hp = 0.0
		m.die()
	for o in world.survivors:
		o.priorities = {"combat": 0, "build": 0, "craft": 0, "haul": 0}
		o._cancel_job()
		if o != s:
			o.position = map.center(world.base_center)
	var o: Vector2i = map.nearest_passable(world.base_rect.end + Vector2i(10, 10))
	for dy in range(-3, 6):
		for dx in range(-3, 8):
			map.set_ter(o + Vector2i(dx, dy), "t_dirt")
			map.set_furn(o + Vector2i(dx, dy), "")
			map.items.erase(map.idx(o + Vector2i(dx, dy)))
	# --- gate: pulley above a palisade post, two gate tiles to its right
	map.set_ter(o, "t_palisade")
	map.set_ter(o + Vector2i(1, 0), "t_palisade_gate")
	map.set_ter(o + Vector2i(2, 0), "t_palisade_gate")
	map.set_ter(o + Vector2i(3, 0), "t_palisade")
	map.set_ter(o + Vector2i(0, -1), "t_palisade_pulley")
	var pc: Vector2i = o + Vector2i(0, -1)
	check("gate control finds its gate tiles", D.gate_tiles(map, pc).size() == 2, D.gate_tiles(map, pc))
	check("closed gate blocks", not map.passable_s(o + Vector2i(1, 0)))
	s.position = map.center(o + Vector2i(-1, -2))
	s.give_order(Jobs.OrderJob.new("gate", pc))
	await ticks(world, 60 * 30)
	check("a survivor works the pulley and the gate opens", D.gate_is_open(map, pc) and map.passable_s(o + Vector2i(1, 0)), [map.ter_id(o + Vector2i(1, 0)), s.job_text])
	check("ordering the gates closed sends someone", world.order_gates(false) == 1)
	await ticks(world, 60 * 60)
	check("gate closed again", not D.gate_is_open(map, pc), map.ter_id(o + Vector2i(1, 0)))
	# --- traps
	var tc: Vector2i = o + Vector2i(2, 3)
	map.add_item(world.base_center, IG.make("beartrap", 1))
	s.priorities["build"] = 1
	check("trap order placed", world.designate_trap(tc, "beartrap"))
	await ticks(world, 60 * 90)
	check("a builder fetches the bear trap and sets it", world.traps.has(map.idx(tc)) and not world.designations.has(map.idx(tc)), [s.job_text, world.designations.size()])
	s.priorities["build"] = 0
	s._cancel_job()
	var z = world.spawn_monster("mon_zombie", tc + Vector2i(0, 1), false)
	var hp0: float = z.hp
	z.position = map.center(tc)
	z.tick(1.0 / 60.0)
	check("zombie steps in the bear trap: hurt and caught", z.hp < hp0 and z.stun_t > 3.0, [hp0, z.hp, z.stun_t])
	check("sprung bear trap drops to be reset", not world.traps.has(map.idx(tc)) and map.count_at(tc, "beartrap") == 1)
	z.hp = 0.0
	z.die()
	map.items.erase(map.idx(tc))
	D.set_trap(world, tc, "tr_landmine", "landmine")
	var z2 = world.spawn_monster("mon_zombie", tc, false)
	z2._last_cell = Vector2i(-5, -5)
	z2.tick(1.0 / 60.0)
	check("landmine explodes", not z2.alive or z2.hp < z2.max_hp * 0.65, [z2.hp, z2.max_hp])
	# --- locks
	var dc: Vector2i = o + Vector2i(5, 2)
	map.set_ter(dc, "t_door_locked")
	s.position = map.center(dc + Vector2i(0, 1))
	s.inventory.clear()
	check("no tool: can't pry", D.pry(world, s, dc) == "tool")
	s.inventory_add(IG.make("crowbar", 1))
	var opened := false
	for i in 30:
		var r := D.pry(world, s, dc)
		if r == "ok" or r == "broke":
			opened = true
			break
	check("crowbar pries the locked door open (CBN pry data)", opened and map.ter_id(dc) != "t_door_locked", map.ter_id(dc))
	map.set_ter(dc, "t_door_locked")
	s.inventory.clear()
	var picks: Array = []
	for id in Content.items:
		if int(Content.item_qualities(id).get("LOCKPICK", 0)) > 0:
			picks.append(id)
	s.inventory_add(IG.make(picks[0], 1))
	var picked := false
	for i in 60:
		if D.lockpick(world, s, dc) == "ok":
			picked = true
			break
	check("lockpick opens it (lockpick_result)", picked and map.ter_id(dc) == "t_door_c", [picks[0], map.ter_id(dc)])
	# sealed safe
	var sc: Vector2i = o + Vector2i(6, 4)
	map.set_furn(sc, "f_safe_l")
	map.add_item(sc, IG.make("gold_ear", 1) if Content.items.has("gold_ear") else IG.make("money_bundle", 1))
	check("items in a locked safe are sealed", D.sealed(map, sc))
	s.inventory.clear()
	finish()
