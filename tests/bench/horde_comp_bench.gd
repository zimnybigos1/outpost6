## Horde compression balance: a late-game horde against a squad of the debug
## menu's overpowered survivors, the same horde size at several compression
## settings (--comp=1,2,4,5). --day=N (days since arrival, for evolution),
## --n=monsters (before compression), --squad=12, --seed, --time=seconds.
extends Node

const DebugMenu = preload("res://scripts/ui/debug_menu.gd")
const Prof = preload("res://scripts/core/prof.gd")


func run(main) -> void:
	var day := 90.0
	var n := 190
	var squad := 12
	var comp := 1.0
	var tmax := 1500.0
	var prof := "--prof" in OS.get_cmdline_user_args()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--day="):
			day = float(a.substr(6))
		elif a.begins_with("--n="):
			n = int(a.substr(4))
		elif a.begins_with("--squad="):
			squad = int(a.substr(8))
		elif a.begins_with("--comp="):
			comp = float(a.substr(7))
		elif a.begins_with("--time="):
			tmax = float(a.substr(7))
	var w = main.world
	for m in w.monsters.duplicate():
		m.hp = 0.0
		m.die()
	for s in w.survivors.duplicate():
		s.hp = 0.0
		s.die()
	Game.time += day * 86400.0
	Game.time += fposmod(12.0 - Game.hour_of_day(), 24.0) * 3600.0
	w._update_daylight()
	var dm = DebugMenu.new(w, null)
	dm.hint = Label.new()
	for i in squad:
		dm._add_marbo()
	for s in w.survivors:
		s.kcal_deficit = 0.0
		s.thirst = 0.0
		s.fatigue = 0.0
		s.priorities["fight"] = 1 if s.priorities.has("fight") else 0
	# a horde of n monsters (zombie-sized slots) at that day's evolution
	var h: Dictionary = Content.balance().horde
	h["size_random"] = [1.0, 1.0]
	h["budget_base"] = float(n)
	h["budget_per_sqrt_attention"] = 0.0
	h["budget_per_day"] = 0.0
	h["max_zombies"] = 0
	w.horde.peak = 0.0
	w.horde.tier = "medium"
	Settings.horde_compression = comp
	var t0 := Time.get_ticks_usec()
	w.horde.launch()
	var spawn_ms := (Time.get_ticks_usec() - t0) / 1000.0
	var count: int = w.horde.count
	var kinds := {}
	var hp_total := 0.0
	for m in w.horde.members:
		kinds[m.mid] = int(kinds.get(m.mid, 0)) + 1
		hp_total += m.max_hp
	w.set_emergency(true)
	var sq_hp := 0.0
	var team: Array = w.survivors.duplicate()
	for s in team:
		sq_hp += s.max_hp
	if prof:
		Prof.on = true
		Prof.detail = true
	var t := 0.0
	var worst := 0.0
	var ticks := 0
	var tsum := 0.0
	var spikes := 0
	while t < tmax:
		for k in 30:
			var a := Time.get_ticks_usec()
			w._tick(1.0 / 30.0)
			var dtm := (Time.get_ticks_usec() - a) / 1000.0
			if prof:
				Prof.end_frame(0, int(dtm * 1000.0))
				if dtm > 50.0:
					var parts: Dictionary = Prof.frames[-1].parts
					var ks: Array = parts.keys().filter(func(k): return not str(k).ends_with("#"))
					ks.sort_custom(func(x, y): return parts[x] > parts[y])
					print("SPIKE %.0f ms at %.1f s: %s" % [dtm, t, ", ".join(ks.slice(0, 16).map(func(k): return "%s %.1f (%d)" % [k, parts[k] / 1000.0, int(parts.get(k + "#", 0))]))])
			worst = maxf(worst, dtm)
			tsum += dtm
			ticks += 1
			if dtm > 33.0:
				spikes += 1
		t += 1.0
		await get_tree().process_frame
		var live: int = w.horde.members.filter(func(m): return is_instance_valid(m) and m.alive).size()
		if live == 0 or w.survivors.filter(func(s): return s.alive).is_empty():
			break
	var alive: Array = w.survivors.filter(func(s): return s.alive)
	var left: Array = w.horde.members.filter(func(m): return is_instance_valid(m) and m.alive)
	var hp_left := 0.0
	for m in left:
		hp_left += m.hp
	var lost := sq_hp
	for s in team:
		if is_instance_valid(s) and s.alive:
			lost -= s.hp
	if prof:
		var tb := Prof.table()
		var ks2: Array = tb.keys().filter(func(k): return str(k).ends_with("_max"))
		ks2.sort_custom(func(x, y): return tb[x] > tb[y])
		print("WORST PARTS ", ", ".join(ks2.slice(0, 10).map(func(k): return "%s %.1f" % [str(k).trim_suffix("_max"), tb[k] / 1000.0])))
	var top := kinds.keys()
	top.sort_custom(func(a, b): return kinds[a] > kinds[b])
	var top_s := ", ".join(top.slice(0, 6).map(func(k): return "%s %d" % [k, kinds[k]]))
	print("COMP x%.1f day %d: %d monsters (hp %.0f) [%s] -> survivors %d/%d (hp %s, %.0f%% of the squad's HP lost), monsters left %d (hp %.0f), %.0f s; tick avg %.1f ms worst %.0f ms, >33ms %d, spawn %.0f ms" % [
		comp, int(day), count, hp_total, top_s, alive.size(), squad, str(alive.map(func(s): return int(s.hp))), 100.0 * lost / maxf(1.0, sq_hp), left.size(), hp_left, t,
		tsum / max(1, ticks), worst, spikes, spawn_ms])
	get_tree().quit(0)
