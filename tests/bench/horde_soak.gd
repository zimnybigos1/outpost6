## Horde balance soak: a whole colony running unattended for N days with a
## play style, logging noise, attention, hordes and losses.
extends Node

var style := "normal"
var shots_per_day := 12.0
var sustain := false   # food and water topped up (the AI alone can't keep a colony fed for weeks)
var dry := false   # hordes are rolled and logged but don't come (counted as beaten)


func _gun_ids() -> Array:
	var out: Array = []
	for id in Content.items:
		var it: Dictionary = Content.items[id]
		if str(it.get("type", "")) == "GUN" and it.has("ammo") and not str(it.get("skill", "")).begins_with("launcher"):
			out.append(id)
	return out


func run(main) -> void:
	var world = main.world
	var days := 21.0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--days="):
			days = float(a.substr(7))
		if a.begins_with("--style="):
			style = a.substr(8)
		if a == "--dry":
			dry = true
		if a == "--sustain":
			sustain = true
		if a.begins_with("--shots="):
			shots_per_day = float(a.substr(8))
	var hd = world.horde
	hd.noise_log = {}
	var Combat = load("res://scripts/game/combat.gd")
	# play style
	var guns_found := 0
	if style == "quiet":
		for s in world.survivors:
			for it in s.inventory.duplicate():
				if str(Content.item(it.id).get("type", "")) == "GUN":
					s.inventory.erase(it)
					guns_found += 1
		for k in world.map.items.keys():
			var arr: Array = world.map.items[k]
			for it in arr.duplicate():
				if str(Content.item(it.id).get("type", "")) == "GUN":
					arr.erase(it)
					guns_found += 1
	var gun_vol := 0.0
	for s in world.survivors:
		var wi: Dictionary = s.wielded()
		if wi.has("loaded") or str(Content.item(wi.get("id", "")).get("type", "")) == "GUN":
			gun_vol = max(gun_vol, Combat.gun_volume(wi))
	if gun_vol <= 0.0:
		gun_vol = 159.0
	print("HSOAK style=%s days=%.0f guns removed=%d gun volume=%.0f" % [style, days, guns_found, gun_vol])
	var t_end: float = Game.time + days * 86400.0
	var dt := 1.0 / 20.0
	var i := 0
	var last_h := -1
	var was_active := false
	var h_start := 0.0
	var h_size := 0
	var alive0: int = world.survivors.filter(func(s): return s.alive).size()
	var hordes: Array = []
	var shot_acc := 0.0
	var _day_noise := 0.0
	var _att_prev := 0.0
	var t0 := Time.get_ticks_msec()
	var watch: Array = []   # --watch=FROM,TO (days): survivors every 15 min
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--watch="):
			watch = Array(a.substr(8).split(",")).map(func(x): return float(x))
	while Game.time < t_end and world.survivors.any(func(s): return s.alive):
		if dry and hd.next_time < 1e17:
			hordes.append({"day": Game.days_since_arrival(), "peak": hd.peak, "n": int(round(hd.budget())), "alive": 0, "mins": 0, "lost": 0})
			hd.next_time = 1e18
			hd.warned = false
			hd.attention = 0.0
		world._tick(dt)
		if not world.events.pending.is_empty():
			world.events.answer(false)   # (a stranger at the gate waits for an answer: no more events till then)
		if watch.size() == 2 and int(Game.time) / 900 != int(Game.time - dt * Game.clock_scale) / 900 and Game.days_since_arrival() > watch[0] and Game.days_since_arrival() < watch[1]:
			for sv in world.survivors:
				print("WATCH %.2f %s hp %d/%d eff %s job '%s' thirst %d kcal %d" % [Game.days_since_arrival(), sv.sname, int(sv.hp), int(sv.max_hp), str(sv.effects.keys()), sv.job_text, int(sv.thirst), int(sv.kcal_deficit)])
		if sustain and i % 200 == 0:
			for s in world.survivors:
				if s.alive:
					s.thirst = min(s.thirst, 100.0)
					s.kcal_deficit = min(s.kcal_deficit, 500.0)
		if not was_active and hd.active:
			was_active = true
			h_start = Game.time
			h_size = hd.members.size()
			hordes.append({"day": Game.days_since_arrival(), "peak": hd.peak, "n": h_size, "alive": world.survivors.filter(func(s): return s.alive).size()})
			if not world.emergency:
				world.set_emergency(true)
		elif was_active and not hd.active:
			was_active = false
			var e: Dictionary = hordes[-1]
			e["mins"] = (Game.time - h_start) / 60.0
			e["lost"] = int(e.alive) - world.survivors.filter(func(s): return s.alive).size()
		if style == "loud":
			shot_acc += dt * Game.clock_scale * shots_per_day / 86400.0
			while shot_acc >= 1.0:
				shot_acc -= 1.0
				var al: Array = world.survivors.filter(func(s): return s.alive)
				if not al.is_empty():
					var s = al[world.rng.randi() % al.size()]
					world.noise(s.position, 30, gun_vol)
		i += 1
		if i % 40 == 0:
			await get_tree().process_frame
		var h := int(Game.time / 3600.0)
		if h != last_h:
			last_h = h
			if h % 24 == 0:
				var al: Array = world.survivors.filter(func(s): return s.alive)
				print("HDAY %5.1f  alive %d  attention %6.1f  chance %4.0f%%/d  level %-9s  horde %s" % [
					Game.days_since_arrival(), al.size(), hd.attention, hd.chance_per_day() * 100.0, hd.level_name(),
					"ACTIVE" if hd.active else ("in %.1f h" % hd.hours_until() if hd.next_time < 1e17 else "-")])
	var alive: int = world.survivors.filter(func(s): return s.alive).size()
	for s in world.survivors:
		if not s.alive:
			print("HSOAK dead: %s of %s" % [s.sname, str(s.get("death_cause"))])
	print("HSOAK noise by volume (count, attention):")
	var keys: Array = hd.noise_log.keys()
	keys.sort_custom(func(a, b): return hd.noise_log[a][1] > hd.noise_log[b][1])
	for k in keys:
		print("   vol %-6s x%-6d  %.1f" % [k, hd.noise_log[k][0], hd.noise_log[k][1]])
	for e in hordes:
		print("HORDE day %.1f  peak %.0f  %s %d  mins %s  lost %s" % [e.day, e.peak, "budget" if dry else "size", e.n, str(int(e.get("mins", -1))), str(e.get("lost", "-"))])
	print("HSOAK_RESULT style=%s days=%.1f hordes=%d alive=%d/%d real_s=%.0f" % [style, Game.days_since_arrival(), hordes.size(), alive, alive0, (Time.get_ticks_msec() - t0) / 1000.0])
	get_tree().quit(0)
