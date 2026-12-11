## Horde balance: a fresh four-survivor start (everyone fighting) against one
## horde of a given budget (--budget=N).
extends Node
func run(main) -> void:
	var budget := 16.0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--budget="):
			budget = float(a.substr(9))
	var quiet := "--quiet" in OS.get_cmdline_user_args()
	var day := 0.0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--day="):
			day = float(a.substr(6))
	var night := "--night" in OS.get_cmdline_user_args()
	var w = main.world
	var h: Dictionary = Content.balance().horde
	h["budget_base"] = budget
	h["budget_per_sqrt_attention"] = 0.0
	h["size_random"] = [1.0, 1.0]
	w.horde.peak = 0.0
	for m in w.monsters.duplicate():
		m.hp = 0.0
		m.die()
	if quiet:
		for s in w.survivors:
			for it in s.inventory.duplicate():
				if str(Content.item(it.id).get("type", "")) == "GUN":
					s.inventory.erase(it)
	# daytime, everyone awake and fighting (or 2 am with everyone asleep)
	Game.time += 6.0 * 3600.0 + day * 86400.0
	if night:
		while Game.hour_of_day() < 1.5 or Game.hour_of_day() > 2.5:
			Game.time += 1800.0
		for s in w.survivors:
			s.sleeping = true
	w.horde.launch()
	var n: int = w.horde.count
	var kinds := {}
	for m in w.horde.members:
		kinds[m.mid] = int(kinds.get(m.mid, 0)) + 1
	w.set_emergency(true)
	var t := 0.0
	while t < 1800.0:
		for k in 30:
			w._tick(1.0 / 30.0)
		t += 1.0
		await get_tree().process_frame
		var live: int = w.horde.members.filter(func(m): return is_instance_valid(m) and m.alive).size()
		if live == 0 or w.survivors.filter(func(s): return s.alive).is_empty():
			break
	var alive: Array = w.survivors.filter(func(s): return s.alive)
	var live2: int = w.horde.members.filter(func(m): return is_instance_valid(m) and m.alive).size()
	print("BENCH %s%s day %d budget %d zombies %d kinds %s -> survivors alive %d/4, hp %s, zombies left %d, %.0f s (%.1f game h)" % ["melee" if quiet else "guns", " night" if night else "", int(day), budget, n, str(kinds), alive.size(),
		str(alive.map(func(s): return int(s.hp))), live2, t, t * Game.clock_scale / 3600.0])
	print("KITS ", w.survivors.map(func(s): return s.wielded().get("id", "none") if s.alive else "dead"))
	get_tree().quit(0)
