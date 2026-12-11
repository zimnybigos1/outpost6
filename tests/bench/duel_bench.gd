## Combat balance: each starting survivor alone against three zombies, many
## times.
extends Node


func run(main) -> void:
	var world = main.world
	var all: Array = world.survivors.duplicate()
	for m in world.monsters.duplicate():
		world.monsters.erase(m)
		m.queue_free()
	var c: Vector2i = world.map.nearest_passable(world.base_rect.end + Vector2i(6, 6))
	var _totals := {}
	for s in all:
		var wins := 0
		var kills := 0
		var trials := 12
		var inv0: Array = s.inventory.duplicate(true)
		var wield0: int = s.wield
		for t in trials:
			for o in all:
				if o != s and o in world.survivors:
					world.detach_survivor(o)
			if not s in world.survivors:
				world.attach_survivor(s, c)
			s.inventory = inv0.duplicate(true)
			s.wield = wield0
			s.hp = s.max_hp
			s.effects.clear()
			s.recoil = 0.0
			s.position = world.map.center(c)
			s.clear_path()
			s.target = null
			s.priorities = {"combat": 1, "build": 0, "craft": 0, "haul": 0}
			var zs: Array = []
			for i in 3:
				var m = world.spawn_monster("mon_zombie", world.map.nearest_passable(c + Vector2i(i - 1, -8)), true)
				world.horde.members.append(m)
				zs.append(m)
			world.horde.active = true
			world.set_horde_active(true)
			for f in 60 * 120:
				world._tick(1.0 / 60.0)
				if not s.alive or zs.all(func(z): return not z.alive):
					break
			if s.alive and zs.all(func(z): return not z.alive):
				wins += 1
			for z in zs:
				if not z.alive:
					kills += 1
			for z in zs:
				if is_instance_valid(z) and z.alive:
					z.hp = 0.0
					z.die()
			if not s.alive:
				s.alive = true
				s.hp = s.max_hp
				if not s in world.survivors:
					world.attach_survivor(s, c)
			await get_tree().process_frame
		var w: Dictionary = s.wielded()
		print("BENCH %-22s %-12s wins %2d/%d  kills %2d" % [s.profession, (w.id if not w.is_empty() else "unarmed"), wins, trials, kills])
	get_tree().quit()
