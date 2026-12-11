## Long unattended run, looking for script errors and stuck states
## (--days=N).
extends Node

const Supplies = preload("res://scripts/game/supplies.gd")


var _auto_emergency := false
var _nohorde := false


func run(main) -> void:
	var world = main.world
	var days := 3.0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--days="):
			days = float(a.substr(7))
		if a == "--nohorde":
			_nohorde = true
		if a == "--emergency":
			_auto_emergency = true
	var spills := [0]   # (a box: a lambda can't add to a captured int)
	world.map.spilled.connect(func(_c, _id, n): spills[0] += n)
	var t_end: float = Game.time + days * 86400.0
	var dt := 1.0 / 20.0
	var i := 0
	var stuck := {}
	var last_h := -1
	while Game.time < t_end and world.survivors.any(func(s): return s.alive):
		if _nohorde:
			world.horde.next_time = 1e12   # (scheduled: never)
		world._tick(dt)
		if not world.events.pending.is_empty():
			world.events.answer(false)   # (a stranger at the gate waits for an answer: no more events till then)
		if _auto_emergency and world.horde.active and not world.emergency:
			world.set_emergency(true)   # what a player would do when the alert pauses the game
			for s in world.survivors:
				var wi: Dictionary = s.wielded()
				print("  AT HORDE %s: wield %s loaded %s hp %d/%d job '%s' sleeping %s fatigue %d effects %s inv %s" % [s.sname, wi.get("id", "none"), str(wi.get("loaded", "-")), int(s.hp), int(s.max_hp), s.job_text, str(s.sleeping), int(s.fatigue), str(s.effects.keys()), str(s.inventory.map(func(x): return x.id))])
		i += 1
		if i % 40 == 0:
			await get_tree().process_frame
		var h := int(Game.time / 3600.0)
		if h != last_h:
			last_h = h
			for s in world.survivors:
				if not s.alive:
					continue
				var k: String = s.sname
				var key := "%s|%s" % [s.job_text, s.cell()]
				if stuck.get(k, ["", 0])[0] == key:
					stuck[k][1] += 1
					if stuck[k][1] == 4 and not s.sleeping:
						print("STUCK? %s: '%s' at %s for 4 h" % [k, s.job_text, s.cell()])
				else:
					stuck[k] = [key, 0]
			if h % 24 == 8:
				var f = load("res://scripts/ui/storage_menu.gd").supply_forecast(world)
				var al: Array = world.survivors.filter(func(x): return x.alive)
				print("DAY %d  alive %d  food %.1f d  water %.1f d (+%.1f untreated)  thirst %s  kcal short %s  monsters %d  next horde in %.1f h" % [
					Game.day(), al.size(), f.food_days, f.water_days, f.get("dirty_days", 0.0),
					str(al.map(func(x): return int(x.thirst))), str(al.map(func(x): return int(x.kcal_deficit))),
					world.monsters.size(), (world.horde.next_time - Game.time) / 3600.0])
			if h % 12 == 0 and false:
				var rotten := 0
				var per := 0
				var fr := 0.0
				for idx in world.map.items:
					for it in world.map.items[idx]:
						if Supplies.is_rotten(it):
							rotten += it.n
						if Supplies.spoils_s(it.id) > 0.0:
							per += 1
							fr += Supplies.freshness(it)
				print("  perishable stacks %d, mean freshness %.2f, temp %.1f" % [per, fr / max(1, per), world.env.temperature])
				print("SOAK day %.1f  alive %d/%d  hp %s  rotten %d  spilled %d  light %.1f" % [
					Game.total_hours() / 24.0, world.survivors.filter(func(s): return s.alive).size(), world.survivors.size(),
					str(world.survivors.map(func(s): return int(s.hp))), rotten, spills[0], world.light_at(world.base_center)])
	print("SOAKTEST done: %d ticks, day %.1f" % [i, Game.total_hours() / 24.0])
	get_tree().quit(0)
