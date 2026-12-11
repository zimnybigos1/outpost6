## Big raid maps: builds each (with a party of two), then times them.
extends Node
const L = preload("res://scripts/game/locations.gd")


func run(main) -> void:
	var want: Array = ["nuclear power plant", "mall", "Central Lab", "mil_base", "Necropolis", "speedway", "aircraft_carrier", "commercial_airport", "lab_mutagen_6_level", "retirement_community"]
	var ticks := 200
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--locs="):
			want = a.substr(7).split(",")
		if a.begins_with("--ticks="):
			ticks = int(a.substr(8))
	var w = main.world
	w.horde.next_time = Game.time + 1e9
	if "--nocap" in OS.get_cmdline_user_args():
		L.no_cap = true
		L._cache = []
	var cands: Array = L.candidates()
	var fails := 0
	for key in want:
		var loc: Dictionary = {}
		for c in cands:
			if str(c.key) == key:
				loc = c.duplicate(true)
		if loc.is_empty():
			print("[big] %s: not a location" % key)
			fails += 1
			continue
		loc["distance_km"] = 3.0
		var party: Array = [w.survivors[0], w.survivors[1]]
		for s in party:
			w.detach_survivor(s)
		var t0 := Time.get_ticks_msec()
		main.start_expedition({"loc": loc, "members": party, "kind": "travel"})
		var sw = main.site_world
		var build_ms := Time.get_ticks_msec() - t0
		var items := 0
		for i in sw.map.items:
			items += sw.map.items[i].size()
		if loc.get("shaft", false):
			# the way down: manhole -> ladders -> the bottom; and the party can walk there
			var mh := -1
			for i in sw.map.stairs:
				if sw.map.ter_id(sw.map.cell_of_idx(i)) == "t_manhole":
					mh = i
			var chain: Array = []
			if mh >= 0:
				var c: Vector2i = sw.map.cell_of_idx(mh)
				chain.append(sw.map.level_of(c))
				for k in 12:
					var n: Vector2i = sw.map.stair_target(c, -1)
					if n.x < 0:
						break
					c = n
					chain.append(sw.map.level_of(c))
					if not sw.map.goes_down(c):
						break
				var reach: bool = sw.map.region(party[0].cell()) == sw.map.region(c)
				print("[big] shaft %s: floors %s, from the party: %s" % [key, str(chain), str(reach)])
			else:
				print("[big] shaft %s: NO MANHOLE" % key)
				fails += 1
		for i in 5:
			await get_tree().process_frame
		if "--chase" in OS.get_cmdline_user_args():
			# a fight: every monster has heard the party
			var pc: Vector2i = party[0].cell()
			for m in sw.monsters:
				m.alert_cell = pc
			for i in 40:
				var _a := Time.get_ticks_msec()
				sw._tick(0.05)
				if "--trace" in OS.get_cmdline_user_args():
					print("[chase] warm tick %d: %d ms" % [i, Time.get_ticks_msec() - _a])
		sw.prof_on = true
		sw.prof = {}
		sw.map.prof_lv = {}
		var worst := 0
		var tot := 0
		for i in ticks:
			var a0 := Time.get_ticks_usec()
			sw._tick(0.05)
			var dt := Time.get_ticks_usec() - a0
			tot += dt
			worst = max(worst, dt)
		# a few rendered frames too
		var f0 := Time.get_ticks_usec()
		for i in 20:
			await get_tree().process_frame
		var frame_us: float = float(Time.get_ticks_usec() - f0) / 20.0
		Game.paused = true
		f0 = Time.get_ticks_usec()
		var proc := 0.0
		for i in 20:
			await get_tree().process_frame
			proc += Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
		var paused_us: float = float(Time.get_ticks_usec() - f0) / 20.0
		Game.paused = false
		var parts: Array = []
		for k in sw.prof:
			if not str(k).ends_with("_max") and not str(k).ends_with("#"):
				parts.append([k, float(sw.prof[k]) / ticks])
		parts.sort_custom(func(x, y): return x[1] > y[1])
		var ps := ""
		for p in parts.slice(0, 12):
			ps += "%s %.1f ms%s, " % [p[0], p[1] / 1000.0, (" (%.1f/tick)" % (float(sw.prof.get(p[0] + "#", 0)) / ticks)) if sw.prof.has(p[0] + "#") else ""]
		print("[big] %-28s %-30s build %5d ms  map %dx%d (%d floors, %d cells)  monsters %d  items %d  tick avg %.1f ms worst %.1f ms  frame %.1f ms (paused %.1f, process %.1f)  | %s" % [
			key, loc.name, build_ms, sw.map.lw, sw.map.lh, sw.map.zmax - sw.map.zmin + 1, sw.map.w * sw.map.h, sw.monsters.size(), items,
			tot / 1000.0 / ticks, worst / 1000.0, frame_us / 1000.0, paused_us / 1000.0, proc / 20.0, ps])
		sw.prof_on = false
		print("    levels: ", sw.map.prof_lv)
		var mx: Array = []
		for k in sw.prof:
			if str(k).ends_with("_max"):
				mx.append([k, float(sw.prof[k]) / 1000.0])
		mx.sort_custom(func(x, y): return x[1] > y[1])
		print("    worst single: ", mx.slice(0, 6))
		if "--per" in OS.get_cmdline_user_args():
			var per := {}
			for i in 40:
				for sv in sw.survivors + sw.hostiles + sw.neutrals:
					var a1 := Time.get_ticks_usec()
					if sv in sw.survivors:
						sv.tick(0.05)
					var k: String = "%s [%s]" % [sv.sname, sv.job_text]
					per[k] = per.get(k, 0) + Time.get_ticks_usec() - a1
				for vh in sw.vehicles:
					var a2 := Time.get_ticks_usec()
					vh.tick(0.05)
					per["veh"] = per.get("veh", 0) + Time.get_ticks_usec() - a2
				for h in sw.hostiles:
					var a3 := Time.get_ticks_usec()
					if h.npc_kind != "bandit":
						h.hostile_tick(0.05)
					per["hostiles"] = per.get("hostiles", 0) + Time.get_ticks_usec() - a3
			var asleep := 0
			var why := {}
			for vh in sw.vehicles:
				if vh._asleep():
					asleep += 1
				else:
					var k: String = "r%d d%s ai%d trip%d home%d v%.2f thr%.2f sl%s eng%s alarm%.1f cpus%d auto%d" % [vh.riders.size(), str(vh.driver != null), vh.ai.size(), vh.trip.size(), vh.home.size(), vh.v, vh.throttle, str(vh.slide != Vector2.ZERO), str(vh.engine_on), vh.alarm_t, vh._cpus.size(), vh.Systems.auto_turrets(vh).size()]
					why[k] = why.get(k, 0) + 1
			print("    vehicles: %d (%d asleep), hostiles %d, neutrals %d  awake: %s" % [sw.vehicles.size(), asleep, sw.hostiles.size(), sw.neutrals.size(), str(why)])
			for k in per:
				print("    per %s: %.2f ms" % [k, per[k] / 40000.0])
		main.end_expedition()
		# straight back: the party's trip home doesn't matter here
		for g in w.expl.groups.duplicate():
			for s in g.get("members", []):
				if not s in w.survivors:
					w.attach_survivor(s, w.base_center)
			w.expl.groups.erase(g)
		for i in 3:
			await get_tree().process_frame
	print("RESULT bigmaps done fails=%d" % fails)
	get_tree().quit()
