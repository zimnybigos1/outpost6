## Zombie hordes, driven by three things (weakest last):
## 1. Noise. Everything loud the survivors do adds "attention": a gunshot far
##    more than a hammer blow (CBN volumes, weighted (volume/50)^1.5 so loud
##    sounds, heard much further, count for more). Noise indoors
##    counts 25%. Attention decays slowly, doesn't build while a horde is on,
##    and resets when one is beaten. Each hour there's a chance of a horde
##    that grows with attention, and its size grows with attention.
##    Noise on raids stays there (it brings waves to the raid, not hordes
##    to the base), but every party that sets out adds a little.
## 2. Evolution. As time passes the monsters evolve (CBN upgrades) and
##    tougher kinds join, so later hordes are nastier, not bigger.
## 3. Chance. Size varies a little, and a quiet camp still gets the odd visit.
## Attention drives every base event, not just hordes: each hour there's a
## chance of *an* event (it grows with attention), and which one is picked
## by weight (horde.events: a small, medium or big horde, bandits, a
## stranger at the gate; equal for now). One event at a time.
## Monsters are picked from a CBN monstergroup; a horde's size is a number of
## monsters (see budget()), and they evolve into tougher kinds over time.
extends RefCounted

const Sfx = preload("res://scripts/core/sfx.gd")

const MonsterSpecials = preload("res://scripts/game/monster_specials.gd")

var world
var next_time := 1e18      # set when a horde is on its way
var warned := false
var active := false
var members: Array = []
var count := 0
var attention := 0.0       # accumulated weighted noise
var peak := 0.0            # attention when the last horde was rolled (for its size)
var last_size := 0
var last_beaten := -1.0    # Game.time when the last horde was beaten (-1: none yet)
var started := 0.0         # Game.time the current horde arrived
var tier := "medium"       # small / medium / big
var _hour_t := 0.0
var noise_log = null       # tests: {volume: [count, attention added]}


func _init(w) -> void:
	world = w


func cfg() -> Dictionary:
	return Content.balance().get("horde", {})


func hours_until() -> float:
	return (next_time - Game.time) / 3600.0 if next_time < 1e17 else INF


## A noise the survivors made: CBN volume at a tile. `muffled` = made indoors
## (25%).
func add_noise(volume: float, muffled: bool) -> void:
	if active or volume <= 0.0:
		return
	var h := cfg()
	var w: float = pow(volume / float(h.get("noise_ref", 50.0)), float(h.get("noise_exponent", 1.5)))
	if muffled:
		w *= float(h.get("muffled_mult", 0.25))
	attention += w
	if noise_log != null:
		var k := "%d%s" % [int(volume), "m" if muffled else ""]
		var e: Array = noise_log.get(k, [0, 0.0])
		e[0] += 1
		e[1] += w
		noise_log[k] = e


## A party setting out (scouting or a raid) is seen and heard leaving:
## a little attention each time (raid noise itself stays on the raid).
func party_left(members_: int) -> void:
	var h := cfg()
	attention += float(h.get("trip_attention", 10.0)) + float(h.get("trip_attention_per_member", 3.0)) * members_


## Chance of a horde per day at the current attention (0 in the first days,
## unless `ignore_grace`: the HUD shows how noticed the camp is regardless).
func chance_per_day(ignore_grace: bool = false) -> float:
	var h := cfg()
	if not ignore_grace and Game.days_since_arrival() < float(h.get("grace_days", 2.5)):
		return 0.0
	var base: float = float(h.get("base_chance_per_day", 0.10))
	# after a horde is beaten the area is clear for a while: no random visits,
	# only noise brings the next one
	if last_beaten >= 0.0 and (Game.time - last_beaten) / 86400.0 < float(h.get("lull_days", 3.0)):
		base = 0.0
	return clamp(base + attention * float(h.get("chance_per_attention", 0.0016)), 0.0, float(h.get("max_chance_per_day", 0.9)))


## For the HUD: "Low", "Noticed", "High", "Very high".
func level_name() -> String:
	var p := chance_per_day(true)
	var lv: Array = cfg().get("levels", [0.18, 0.3, 0.55])
	if p < float(lv[0]):
		return "Low"   # tr
	if p < float(lv[1]):
		return "Noticed"   # tr
	if p < float(lv[2]):
		return "High"   # tr
	return "Very high"   # tr (an id: translated where shown)


func tick(dt: float) -> void:
	var h := cfg()
	if active:
		members = members.filter(func(m): return is_instance_valid(m) and m.alive)
		var gave_up := false
		# a horde that can't get at anyone (survivors behind walls it can't break)
		# loses interest after a while: the rest become ordinary wanderers
		if not members.is_empty() and Game.time - started > float(h.get("give_up_hours", 12.0)) * 3600.0:
			for m in members:
				m.horde = false
				m.target = null
			members.clear()
			gave_up = true
		if members.is_empty():
			active = false
			if world.horde_active:
				world.set_horde_active(false)
			if gave_up:
				Game.note("combat", tr("The horde loses interest and disperses."), Color(0.6, 1.0, 0.6))
				Sfx.event("horde_over")
			else:
				Game.note("combat", tr("The horde has been defeated."), Color(0.6, 1.0, 0.6))
				Sfx.event("horde_over")
			if world.emergency:
				world.set_emergency(false)
			attention = 0.0
			last_beaten = Game.time
			next_time = 1e18
			warned = false
		return
	# hourly: decay, and the roll for a horde
	_hour_t += dt * Game.clock_scale
	while _hour_t >= 3600.0:
		_hour_t -= 3600.0
		var hl: float = float(h.get("decay_half_life_days", 3.0)) * 24.0
		if hl > 0.0:
			attention *= pow(0.5, 1.0 / hl)
		if next_time > 1e17 and not world.events.busy() and world.rng.randf() < 1.0 - pow(1.0 - chance_per_day(), 1.0 / 24.0):
			start_event(pick_event())
	if next_time > 1e17:
		return
	if not warned and Game.time >= next_time - float(h.get("warning_hours", 1.0)) * 3600.0:
		warned = true
		var wtxt := {"small": tr("Movement in the woods. A few monsters are heading this way."),
			"medium": tr("Movement in the woods. A horde is approaching."),
			"big": tr("The woods are swarming. A huge horde is approaching.")}
		Game.note("combat", wtxt.get(tier, wtxt.medium), Color(1.0, 0.75, 0.35))
		Sfx.event("horde_warning")
	if Game.time >= next_time:
		launch()


## Which event: by weight (horde.events), equal for now.
func pick_event() -> String:
	var w: Dictionary = cfg().get("events", {"horde_small": 1, "horde_medium": 1, "horde_big": 1, "bandits": 1, "stranger": 1, "animals": 1, "location_spotted": 1})
	# (not every event from day one: armed bandits on day 3 could
	# wipe out a colony that had barely unpacked; horde.event_min_days)
	var md: Dictionary = cfg().get("event_min_days", {})
	var days: float = Game.days_since_arrival()
	var ok := func(k): return days >= float(md.get(k, 0.0))
	var tot := 0.0
	for k in w:
		if ok.call(k):
			tot += max(0.0, float(w[k]))
	var r: float = world.rng.randf() * tot
	for k in w:
		if not ok.call(k):
			continue
		r -= max(0.0, float(w[k]))
		if r <= 0.0:
			return str(k)
	return "horde_small"


func start_event(ev: String) -> void:
	var h := cfg()
	Game.dlog("event", "Event: %s (day %d, attention %.0f, chance/day %.2f)" % [ev, Game.days_since_arrival(), attention, chance_per_day()])
	match ev:
		"horde_small", "horde_medium", "horde_big":
			tier = ev.substr(6)
			if pick_members().is_empty():
				return   # (nothing to send: a mod took the zombies out)
			peak = attention
			next_time = Game.time + float(h.get("warning_hours", 1.0)) * 3600.0 + world.rng.randf_range(0.0, 0.5) * 3600.0
		"bandits":
			world.events.bandits_coming()
		"stranger":
			world.events.stranger_arrives()
		"animals":
			world.events.animals_arrive()
		"location_spotted":
			world.expl.spot_extra(tr("Location spotted"))


## How many monsters (in zombie-sized slots) a horde brings: grows
## with the days and with the attention that drew it, with a little chance
## either way, times the horde's size (horde.sizes: small, medium, big).
## Evolution makes them tougher on top of that; a tough kind takes a few
## slots (the square root of how many zombies it's worth), so late hordes
## are both big and hard rather than a handful of brutes.
func budget() -> float:
	var h := cfg()
	var b: float = float(h.get("budget_base", 14)) + float(h.get("budget_per_sqrt_attention", 0.8)) * sqrt(max(0.0, peak))
	# bigger as the weeks go by (evolution also makes them tougher)
	b += float(h.get("budget_per_day", 0.0)) * max(0.0, Game.days_since_arrival() - float(h.get("grace_days", 2.5)))
	var rv: Array = h.get("size_random", [0.8, 1.25])
	b *= world.rng.randf_range(float(rv[0]), float(rv[1]))
	var mult: float = float(h.get("sizes", {}).get(tier, 1.0))
	var cap: float = float(h.get("budget_max", 0))   # (0: none)
	return b * mult if cap <= 0.0 else min(b * mult, cap * max(1.0, mult))


## Horde compression (settings, for performance): every `c` monsters (as
## they arrive, evolved) become one of them, picked at random (so the
## horde's mix of kinds and speeds stays the same on average), standing in for
## the rest: their HP together and their damage together (Monster.
## compress_by), less a little damage for being fewer to crowd round the
## survivors. The horde keeps its make-up and about its strength, with `c`
## times fewer monsters to move. (It used to swap them for a
## kind about as hard by CBN's difficulty number, before evolution: late
## hordes came out with a third of the HP, mostly ferals.)
## Returns [[id, hp factor, damage factor]].
static func compress(ids: Array, c: float, rng: RandomNumberGenerator = null) -> Array:
	var out: Array = []
	if c <= 1.01 or ids.size() < 2:
		for id in ids:
			out.append([id, 1.0, 1.0])
		return out
	var chunk: Array = []
	var acc := 0.0
	for k in ids.size():
		chunk.append(ids[k])
		acc += 1.0
		if acc + 0.001 >= c or k == ids.size() - 1:
			out.append(_merge(chunk, rng))
			chunk = []
			acc -= c if acc + 0.001 >= c else acc
			acc = maxf(0.0, acc)
	return out


static func _merge(chunk: Array, rng: RandomNumberGenerator) -> Array:
	var rep: String = chunk[rng.randi_range(0, chunk.size() - 1) if rng != null else 0]
	var hp := 0.0
	var dps := 0.0
	for id in chunk:
		hp += _hp(id)
		dps += _dps(id)
	# (their damage together is too much: a crowd of 160 can't all get at the
	# survivors at once, 40 that hit four times as hard can. Measured against
	# the same horde uncompressed (tests/bench/horde_comp_bench.gd), damage
	# times k^-horde.compression_damage_exp comes out about even.)
	var ex: float = float(Content.balance().get("horde", {}).get("compression_damage_exp", 0.4))
	var k := float(chunk.size())
	return [rep, hp / maxf(1.0, _hp(rep)), maxf(1.0, dps / maxf(0.05, _dps(rep)) * pow(k, -ex))]


static func _hp(id: String) -> float:
	return maxf(1.0, float(Content.monsters.get(id, {}).get("hp", 50)))


## Melee damage a second, roughly (CBN dice and cut over its attack time).
static func _dps(id: String) -> float:
	var mt: Dictionary = Content.monsters.get(id, {})
	var hit: float = float(mt.get("melee_dice", 1)) * (float(mt.get("melee_dice_sides", 3)) + 1.0) * 0.5 + float(mt.get("melee_cut", 0)) * 0.75
	var t: float = float(mt.get("attack_cost", 100)) / 100.0 / maxf(0.2, float(mt.get("speed", 100)) / 100.0)
	return maxf(0.05, hit / maxf(0.2, t))


var last_budget := 0.0



## The monsters (ids, before evolution) a horde of this size would bring.
func pick_members() -> Array:
	var h := cfg()
	var b := budget()
	last_budget = b
	var group: Dictionary = Content.monster_groups.get(str(h.get("group", "GROUP_ZOMBIE")), {})
	var pool := {}
	var cost := {}
	var max_single: float = maxf(1.0, b * float(h.get("max_single_fraction", 0.45)))
	var zd: float = maxf(0.1, Content.monster_difficulty("mon_zombie"))
	# evolution: tougher kinds join as time goes on
	var cap: float = float(h.get("max_difficulty_base", 6.5)) + float(h.get("max_difficulty_per_day", 2.5)) * Game.days_since_arrival()
	for e in group.get("monsters", []):
		var id := str(e.get("monster", ""))
		if not Content.monsters.has(id) or e.has("pack_size") or Content.monster_blocked(id):
			continue
		if not MonsterSpecials.Spawns.entry_active(e):
			continue   # (not yet: the group's "starts" / "ends")
		if float(Content.monsters[id].get("hp", 1)) < float(h.get("min_hp", 10)):
			continue  # monsters that rely on death functions (e.g. riot cop drops its shield)
		var d := Content.monster_difficulty(id)
		var slots: float = clampf(sqrt(d / zd), 1.0, 4.0)
		if slots > max_single or d > cap:
			continue
		pool[id] = pool.get(id, 0) + int(e.get("freq", 1))
		cost[id] = slots
	if pool.is_empty():
		if Content.monster_blocked("mon_zombie") or not Content.monsters.has("mon_zombie"):
			return []   # (a mod took the zombies out: no hordes)
		pool = {"mon_zombie": 1}
		cost = {"mon_zombie": 1.0}
	var picks: Array = []
	var left := b
	var max_n := int(float(h.get("max_zombies", 0)) * max(1.0, float(h.get("sizes", {}).get(tier, 1.0))))   # (0: no cap)
	while left > 0.5 and (max_n <= 0 or picks.size() < max_n):
		var id := Content.weighted_pick(pool, world.rng)
		if cost[id] > left + 0.5:
			# too big for what's left: fill up with the cheapest kind
			var cheap := ""
			for k in cost:
				if cheap == "" or cost[k] < cost[cheap]:
					cheap = k
			if cost[cheap] > left + 0.5:
				break
			id = cheap
		picks.append(id)
		left -= cost[id]
	return picks


func launch() -> void:
	var h := cfg()
	var picks: Array = pick_members()
	var b := last_budget
	var cap: float = float(h.get("max_difficulty_base", 6.5)) + float(h.get("max_difficulty_per_day", 2.5)) * Game.days_since_arrival()
	var side: int = world.rng.randi_range(0, 3)
	var names := ["north", "east", "south", "west"]   # tr
	var map = world.map
	members.clear()
	# evolution first (each may have evolved since the Cataclysm), then compression
	var evolved: Array = []
	for id in picks:
		evolved.append(MonsterSpecials.evolve(id, MonsterSpecials.days_since_start(), world.rng))
	for e in compress(evolved, Settings.horde_compression, world.rng):
		var c := Vector2i.ZERO
		# (somewhere on that side with a way to the base: not a patch of
		# ground boxed in by a river or trees, where it'd wait out the night)
		for attempt in 24:
			var spread: int = world.rng.randi_range(-14, 14) if attempt < 8 else world.rng.randi_range(-mini(map.lw, map.lh) / 2 + 3, mini(map.lw, map.lh) / 2 - 3)
			match side:
				0: c = Vector2i(map.lw / 2 + spread, world.rng.randi_range(0, 2))
				1: c = Vector2i(map.lw - 1 - world.rng.randi_range(0, 2), map.lh / 2 + spread)
				2: c = Vector2i(map.lw / 2 + spread, map.lh - 1 - world.rng.randi_range(0, 2))
				3: c = Vector2i(world.rng.randi_range(0, 2), map.lh / 2 + spread)
			c = map.nearest_passable(c)
			if map.reachable(c, world.base_center):
				break
		var m = world.spawn_monster(e[0], c, true)
		if e[1] > 1.0 or e[2] > 1.0:
			m.compress_by(e[1], e[2])
		members.append(m)
	count = members.size()
	last_size = count
	active = true
	started = Game.time
	var kinds := {}
	for m in members:
		kinds[m.mid] = int(kinds.get(m.mid, 0)) + 1
	Game.dlog("horde", "Horde (%s) from the %s: %d monsters, budget %.0f, evolution cap %.1f: %s" % [tier, names[side], count, b, cap, str(kinds)])
	var how: String = (tr("%d zombies") % count) if Settings.debug_mode else world.hud_estimate(count)
	var what: String = {"small": tr("A small group of zombies attacks"), "big": tr("A huge zombie horde attacks")}.get(tier, tr("A zombie horde attacks"))
	Game.alert("horde", tr("%s from the %s! (%s)") % [what, tr(names[side]), how], Color(1.0, 0.35, 0.3))
	if Game.speed > 1:
		Game.set_speed(1)
