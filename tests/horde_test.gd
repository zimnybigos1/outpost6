## Hordes from noise: attention, muffling, decay, reset, chance, grace
## period and size.
## suites: core cbn (the checks marked "if cbn()" are on Cataclysm's own content)
extends "res://tests/lib/test_case.gd"
const Combat = preload("res://scripts/game/combat.gd")




func run(main) -> void:
	var w = main.world
	var h = w.horde
	var map = w.map
	h.attention = 0.0
	# CBN gun volumes
	var g9 := {"id": "glock_19", "ammo": "9mm", "loaded": 15}
	var v9: float = Combat.gun_volume(g9)
	var gs := {"id": "glock_19", "ammo": "9mm", "loaded": 15, "mods": ["suppressor"]}
	var vs: float = Combat.gun_volume(gs)
	print("  9mm %.0f, suppressed %.0f" % [v9, vs])
	check("a 9mm shot is loud (CBN ammo loudness)", v9 >= 100.0, v9)
	if cbn():   # (Cataclysm's own content)
		check("a suppressor makes it quieter", vs < v9, [v9, vs])
	# outdoors vs indoors
	var out: Vector2i = Vector2i(2, 2)
	var inn := Vector2i(-1, -1)
	for i in map.ter.size():
		var c: Vector2i = map.cell_of_idx(i)
		if map.passable_s(c) and load("res://scripts/game/needs.gd").is_indoors(w, c):
			inn = c
			break
	w.noise(map.center(out), 20, v9)
	var a_out: float = h.attention
	h.attention = 0.0
	w.noise(map.center(inn), 20, v9)
	var a_in: float = h.attention
	check("a shot adds attention", a_out > 1.0, a_out)
	check("indoors counts 25%", abs(a_in - a_out * 0.25) < 0.01, [a_out, a_in])
	h.attention = 0.0
	w.noise(map.center(out), 20, w.noise_vol("melee_hit"))
	var a_m: float = h.attention
	check("a melee hit is a tiny fraction of a shot", a_m < a_out * 0.05, [a_m, a_out])
	h.attention = 0.0
	w.noise(map.center(out), 20)
	check("monster noise (no volume) adds nothing", h.attention == 0.0)
	# decay: half in 3 days
	h.attention = 100.0
	h.next_time = 1e18
	var _sd: int = Game.start_day
	for i in 72:
		h._hour_t = 3600.0
		h.tick(0.0)
		if h.next_time < 1e17:
			h.next_time = 1e18
	check("attention halves in about 3 days", abs(h.attention - 50.0) < 1.0, h.attention)
	# no build-up during a horde; reset when it's beaten
	h.active = true
	h.attention = 10.0
	h.add_noise(v9, false)
	check("noise during a horde doesn't count", h.attention == 10.0, h.attention)
	h.members = []
	h.tick(0.0)
	check("beating a horde resets attention", h.attention == 0.0 and not h.active)
	check("beating a horde starts the lull", abs(h.last_beaten - Game.time) < 1.0, h.last_beaten)
	h.last_beaten = -1.0
	# grace period, base chance, growth
	var arr: float = Game.days_since_arrival()
	print("  day since arrival ", arr)
	h.attention = 0.0
	var p0: float = h.chance_per_day()
	h.attention = 300.0
	var p1: float = h.chance_per_day()
	check("grace period: no hordes in the first days", p0 == 0.0 and p1 == 0.0, [p0, p1])
	Game.time += 3.0 * 86400.0
	h.attention = 0.0
	p0 = h.chance_per_day()
	var l0: String = h.level_name()
	h.attention = 300.0
	p1 = h.chance_per_day()
	check("quiet camp after the grace period: the base chance of an event (any kind)", p0 > 0.0 and p0 <= float(Content.balance().horde.base_chance_per_day) + 0.001 and l0 == "Low", [p0, l0])
	check("loud camp: much more likely", p1 > 0.4 and h.level_name() in ["High", "Very high"], [p1, h.level_name()])
	h.attention = 20.0
	var pq: float = h.chance_per_day()
	h.attention = 250.0
	var pl: float = h.chance_per_day()
	check("attention matters: a quiet camp gets an event every few days at most, a loud one most days", pq < 0.2 and pl > 0.7, [pq, pl])
	h.attention = 2000.0
	h.next_time = 1e18
	# (only hordes in the event pool here: the roll could pick a stranger,
	# bandits or animals, which this test isn't about)
	var keep_events = Content.balance().horde.get("events")
	Content.balance().horde["events"] = {"horde_medium": 1}
	for i in 48:
		h._hour_t = 3600.0
		h.tick(0.0)
		if h.next_time < 1e17:
			break
	if keep_events == null:
		Content.balance().horde.erase("events")
	else:
		Content.balance().horde["events"] = keep_events
	check("a very loud camp gets a horde within hours", h.next_time < 1e17, h.chance_per_day())
	check("size follows the attention that drew it", h.peak > 1000.0, h.peak)
	# the lull after a beaten horde: no random visits for a few days, but noise still counts
	h.next_time = 1e18
	h.last_beaten = Game.time
	h.attention = 0.0
	var pl0: float = h.chance_per_day()
	h.attention = 300.0
	var pl1: float = h.chance_per_day()
	check("lull: a quiet camp gets no horde right after one", pl0 == 0.0, pl0)
	check("lull: noise still draws one", pl1 > 0.4, pl1)
	Game.time += 3.5 * 86400.0
	h.attention = 0.0
	check("after the lull the odd visit is back", h.chance_per_day() > 0.0, h.chance_per_day())
	# a horde that can't reach anyone gives up after a while
	var m = w.spawn_monster("mon_zombie", Vector2i(2, 2), true)
	h.members = [m]
	h.active = true
	h.started = Game.time
	h.tick(0.0)
	check("a horde stays while it's fresh", h.active)
	Game.time += 13.0 * 3600.0
	h.tick(0.0)
	check("a stuck horde gives up after 12 hours", not h.active and not m.horde and m.alive, [h.active, m.horde])
	check("giving up counts as the end of the horde", h.attention == 0.0 and abs(h.last_beaten - Game.time) < 1.0)
	# horde compression: fewer monsters, each standing in for several of the
	# horde as it arrives (evolved): the same make-up and HP, about the damage
	var Horde = load("res://scripts/game/horde.gd")
	var picks: Array = []
	for k in 20:
		picks.append(["mon_zombie", "mon_zombie_brute", "mon_zombie_fat", "mon_zombie_tough"][k % 4])
	var hp0 := 0.0
	var dps0 := 0.0
	for id in picks:
		hp0 += Horde._hp(id)
		dps0 += Horde._dps(id)
	for cf in [2.0, 2.5, 4.0, 5.0]:
		var outp: Array = Horde.compress(picks, cf, w.rng)
		var hp1 := 0.0
		var dps1 := 0.0
		for e in outp:
			hp1 += Horde._hp(e[0]) * e[1]
			dps1 += Horde._dps(e[0]) * e[2]
		print("  compression %.1fx: %d monsters %s" % [cf, outp.size(), str(outp.slice(0, 3))])
		check("compression %.1fx: %d monsters become %d" % [cf, picks.size(), outp.size()], outp.size() == int(ceil(picks.size() / cf)), outp.size())
		var ex: float = float(Content.balance().horde.get("compression_damage_exp", 0.4))
		check("compression %.1fx keeps the total HP" % cf, absf(hp1 - hp0) < 1.0, [hp1, hp0])
		check("compression %.1fx: their damage together, a little less (fewer crowd round at once)" % cf, dps1 <= dps0 + 0.01 and dps1 >= dps0 * pow(ceil(cf), -ex) * 0.99, [dps1, dps0])
		check("compression %.1fx keeps the horde's kinds (each one of the few it stands in for)" % cf, outp.all(func(e): return e[0] in picks))
	check("compression off changes nothing", Horde.compress(picks, 1.0).map(func(e): return e[0]) == picks and Horde.compress(picks, 1.0).all(func(e): return e[1] == 1.0 and e[2] == 1.0))
	# a stand-in: its HP, its hits and its bashing for the lot
	var sm = w.spawn_monster("mon_zombie", w.base_center + Vector2i(20, 20), true)
	var hp_one: float = sm.max_hp
	var bash_one: float = sm.bash_power()
	sm.compress_by(4.0, 4.0)
	check("a stand-in for 4: 4x the HP, 4x the bashing", absf(sm.max_hp - hp_one * 4.0) < 1.0 and sm.hp == sm.max_hp and absf(sm.bash_power() - bash_one * 4.0) < 0.01, [sm.max_hp, hp_one])
	var sv = w.survivors[0]
	var hp_before: float = sv.hp
	sm.dmg_mult = 1.0
	var hits1 := 0.0
	var hits4 := 0.0
	seed(3)
	for k in 200:
		sv.hp = 1000.0
		Combat.monster_attack(w, sm, sv)
		hits1 += 1000.0 - sv.hp
	sm.dmg_mult = 4.0
	seed(3)
	for k in 200:
		sv.hp = 1000.0
		Combat.monster_attack(w, sm, sv)
		hits4 += 1000.0 - sv.hp
	sv.hp = hp_before
	check("…and hits as hard as the 4 (after armour)", hits1 > 0.0 and absf(hits4 - hits1 * 4.0) < hits1 * 0.05, [hits1, hits4])
	sm.hp = 0.0
	sm.die()
	# bigger hordes as the weeks go by
	h.peak = 0.0
	h.world.rng.seed = 77   # (the same random size factor both times)
	var b_now: float = h.budget()
	Game.time += 20.0 * 86400.0
	h.world.rng.seed = 77
	var b_later: float = h.budget()
	check("hordes grow over time (budget %.0f -> %.0f in 20 days)" % [b_now, b_later], b_later > b_now + 5.0, [b_now, b_later])   # (monsters, not difficulty points)
	finish()
