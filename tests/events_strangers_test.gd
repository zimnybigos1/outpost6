## Climbing only into open air, no lifts for monsters, events from attention,
## the stranger at the gate, bandits, and strangers met on raids.
## suites: core cbn (the checks marked "if cbn()" are on Cataclysm's own content)
extends "res://tests/lib/test_case.gd"
const NpcAi = preload("res://scripts/game/npc_ai.gd")
const Locations = preload("res://scripts/game/locations.gd")




func kill_all(w) -> void:
	for m in w.monsters.duplicate():
		m.hp = 0.0
		m.die()
	for c in w.corpses.duplicate():
		w.remove_corpse(c)


func open_spot(w, r: int) -> Vector2i:
	var map = w.map
	for tries in 600:
		var c: Vector2i = w.base_center + Vector2i(w.rng.randi_range(-32, 32), w.rng.randi_range(-32, 32))
		var ok := true
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var q: Vector2i = c + Vector2i(dx, dy)
				if not map.passable_z(q) or map.indoors(q) or map.has_furn(q) or not map.no_floor(map.shifted(q, 1)) or not map.no_floor(map.shifted(q, 2)):
					ok = false
		if ok:
			return c
	return Vector2i(-1, -1)


func find_button(n: Node, text: String):
	if n is Button and n.text == text:
		return n
	for ch in n.get_children():
		var b = find_button(ch, text)
		if b != null:
			return b
	return null


func run(main) -> void:
	var w = main.world
	for vh in w.vehicles.duplicate():
		w.remove_vehicle(vh)   # (the starting cart: out of the way of the test layouts)
	var map = w.map
	w.horde.next_time = Game.time + 1e9
	kill_all(w)
	# --- climbing only out under the sky: not up through a ceiling
	var c: Vector2i = open_spot(w, 4)
	check("found open ground", c.x >= 0)
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			map.set_ter(c + Vector2i(dx, dy), "t_brick_wall")
	var up = w.survivors[1]
	up.position = map.center(map.shifted(c, 1))
	for sv in w.survivors:
		if sv != up:
			sv.alive = false
	# a ceiling over where the zombies stand (a porch roof)
	for dy in range(-2, 3):
		for dx in range(2, 4):
			map.set_ter(map.shifted(c + Vector2i(dx, dy), 1), "t_flat_roof")
	var zs: Array = []
	for i in 8:
		zs.append(w.spawn_monster("mon_zombie", map.nearest_passable(c + Vector2i(2, (i % 3) - 1)), false))
	for z in zs:
		z._think()
	for k in 400:
		for z in zs:
			z.tick(0.05)
		w._separate_monsters(0.05)
	var up_n: int = zs.filter(func(z): return map.level_of(z.cell()) == 1).size()
	check("no climbing up through a ceiling", up_n == 0, up_n)
	check("(and nobody climbing)", not zs.any(func(z): return z.is_climbing()))
	kill_all(w)
	for sv in w.survivors:
		sv.alive = true
	# --- lifts: people ride them, monsters can't
	var lc: Vector2i = open_spot(w, 4)
	var top: Vector2i = map.shifted(lc, 1)
	for dy in range(-2, 3):
		for dx in range(-2, 3):
			map.set_ter(top + Vector2i(dx, dy), "t_floor")
	map.set_ter(lc, "t_elevator")
	map.set_ter(top, "t_elevator")
	map.set_ter(lc + Vector2i(1, 0), "t_elevator_control")
	map.set_ter(top + Vector2i(1, 0), "t_elevator_control")
	var goal: Vector2i = top + Vector2i(-2, -2)
	var from: Vector2i = lc + Vector2i(-2, 2)
	var ps: Array = map.path(map.astar_s, from, goal)
	var pz: Array = map.path(map.astar_z, from, goal)
	if cbn():   # (Cataclysm's own content)
		check("people can take the lift up", ps.size() > 0 and ps[ps.size() - 1] == goal, ps.size())
	check("monsters can't", pz.is_empty() or pz[pz.size() - 1] != goal, pz.size())
	if cbn():   # (Cataclysm's own content)
		check("for monsters the lift doesn't join the floors", map.region(from, false) != map.region(goal, false) and map.region(from) == map.region(goal))
	# --- horde sizes
	w.horde.attention = 100.0
	var sizes := {}
	for t in ["small", "medium", "big"]:
		w.horde.tier = t
		var tot := 0.0
		for i in 40:
			tot += w.horde.budget()
		sizes[t] = tot / 40.0
	print("  horde budgets: ", sizes)
	check("three horde sizes", sizes.small < sizes.medium * 0.6 and sizes.big > sizes.medium * 1.5, sizes)
	# --- events: equal odds, more often with attention
	var counts := {}
	for i in 5000:
		var ev: String = w.horde.pick_event()
		counts[ev] = counts.get(ev, 0) + 1
	print("  events picked: ", counts)
	# (seven: location spotted)
	# (bandits from day 7 and big hordes from day 5 only: on day 0
	# it's the other five, equally)
	check("seven events (wild animals, location spotted since 37), about equally likely; bandits and big hordes not in the first days", counts.size() == 5 and not counts.has("bandits") and not counts.has("horde_big") and counts.values().all(func(n): return n > 850 and n < 1150), counts)
	Game.time = 10.0 * 86400.0
	w.horde.last_beaten = -1.0
	w.horde.attention = 0.0
	var p0: float = w.horde.chance_per_day()
	w.horde.attention = 300.0
	var p1: float = w.horde.chance_per_day()
	check("more attention, more events", p1 > p0 + 0.2 and p0 > 0.0, [p0, p1])
	# a stranger event pops the gate question; a horde event schedules a horde
	w.horde.start_event("stranger")
	check("a stranger event: someone at the gate", not w.events.pending.is_empty())
	check("and nothing else starts meanwhile", w.events.busy())
	# --- the gate: letting them in works (it didn't: closing the popup turned them away first)
	var n0: int = w.survivors.size()
	await get_tree().process_frame
	var b = find_button(main.hud, "Accept")
	check("the gate popup is up", b != null)
	if b != null:
		w.events.pending.hostile = false
		w.events.pending.sick = false
		b.pressed.emit()
	check("letting them in adds them", w.survivors.size() == n0 + 1, [n0, w.survivors.size()])
	w.horde.start_event("stranger")
	await get_tree().process_frame
	var b2 = find_button(main.hud, "Refuse")
	if b2 != null:
		b2.pressed.emit()
	check("turning them away doesn't", w.survivors.size() == n0 + 1 and w.events.pending.is_empty())
	w.horde.start_event("horde_big")
	check("a horde event: a big horde on its way", w.horde.next_time < 1e17 and w.horde.tier == "big")
	w.horde.next_time = 1e18
	# --- bandits: geared from CBN classes, go for the valuables, leave with them
	var d: Dictionary = NpcAi.make("NC_BANDIT", w.rng)
	print("  a bandit: worn %s, kit %s" % [str(d.worn), str(d.kit.map(func(k): return k.item))])
	check("bandits wear CBN bandit clothes", d.worn.size() >= 2, d.worn)
	check("and carry a weapon", d.kit.any(func(k): return Content.is_gun(str(k.item)) or Content.num(Content.item(str(k.item)).get("bashing", 0)) + Content.num(Content.item(str(k.item)).get("cutting", 0)) >= 5), d.kit)
	# survivors out of the way (asleep far off) so it's about the loot
	for sv in w.survivors:
		sv.alive = false
		sv.visible = false
	var loot_c: Vector2i = map.nearest_passable(w.base_center + Vector2i(4, 4))
	map.add_item(loot_c, {"id": "gold_ring", "n": 3} if Content.items.has("gold_ring") else {"id": "diamond", "n": 2})
	var richest := ""
	var rv := 0.0
	for i in map.items:
		for it in map.items[i]:
			var v: float = Content.item_value(str(it.id), 1)
			if v > rv:
				rv = v
				richest = str(it.id)
	var count_of := func(id: String) -> int:
		var t := 0
		for i in map.items:
			for it in map.items[i]:
				if it.id == id:
					t += int(it.n)
		return t
	var before: int = count_of.call(richest)
	w.events.bandit_time = Game.time
	w.events.tick()
	var bandits: Array = w.hostiles.filter(func(h): return h.npc_kind == "bandit")
	check("a bandit raid spawns armed bandits", bandits.size() >= 1 and w.events.bandits_active and w.horde_active, bandits.size())
	var first_goal := ""
	var firsts := {}
	var t := 0.0
	var stole := false
	while t < 300.0 and not w.hostiles.filter(func(h): return h.npc_kind == "bandit").is_empty():
		w._tick(0.1)
		for h in w.hostiles.duplicate():
			if h.npc_kind == "bandit":
				if not firsts.has(h) and h.npc.has("want"):
					firsts[h] = str(h.npc.want)
					if first_goal == "":
						first_goal = str(h.npc.want)
				if int(h.npc.get("stolen", 0)) > 0:
					stole = true
		t += 0.1
	print("  first went for: %s (richest: %s), %.0f s" % [str(firsts.values()), richest, t])
	if cbn():   # (Cataclysm's own content)
		check("they go for the most valuable things (one of them for the priciest)", richest in firsts.values(), [firsts.values(), richest])
	check("they steal", stole)
	if cbn():   # (Cataclysm's own content)
		check("and get away with it", count_of.call(richest) < before and w.hostiles.filter(func(h): return h.npc_kind == "bandit").is_empty(), [before, count_of.call(richest)])
	check("then the raid is over", not w.events.bandits_active and not w.horde_active)
	for sv in w.survivors:
		sv.alive = true
		sv.visible = true
	# the outpost's closed doors: bandits don't open them; they smash the
	# ones they can break (like anyone), and a door they can't keeps them out
	var dc := Vector2i(-1, -1)
	for i in map.door_cells():
		var q: Vector2i = map.cell_of_idx(i)
		if map.is_door(q) and map.adjacent_standable(q, q).x >= 0:
			dc = q
			break
	if dc.x >= 0:
		var bb = w.add_npc(NpcAi.make("NC_BANDIT", w.rng), map.adjacent_standable(dc, dc), "bandit")
		check("a bandit at the outpost doesn't open its doors", bb._locked_out(dc))
		var ter0: String = map.ter_id(dc)
		var strong: bool = not bb.can_break(dc)
		for i in 400:
			bb.npc_timers(0.25)
			bb._on_enter_cell(dc)
			if map.ter_id(dc) != ter0:
				break
		if strong:
			check("…one they can't break keeps them out (they give up on it)", map.ter_id(dc) == ter0 and bb.npc.get("shut", {}).has(map.idx(dc)), [ter0, map.ter_id(dc)])
		else:
			check("…one they can break, they smash", map.ter_id(dc) != ter0, [ter0, map.ter_id(dc)])
		# with a wooden door and a strong bandit, or a steel one and any:
		# both ways, by the same rule as anyone's smashing
		bb.st = 1
		var steel := Vector2i(-1, -1)
		for i in map.door_cells():
			var q2: Vector2i = map.cell_of_idx(i)
			if map.is_door(q2) and not bb.can_break(q2):
				steel = q2
				break
		check("…a weak bandit can't break a door at all", steel.x >= 0, steel)
		bb.alive = false
		w.hostiles.erase(bb)
		bb.queue_free()
	# they fight back
	var bd = w.add_npc(NpcAi.make("NC_BANDIT", w.rng), map.nearest_passable(w.base_center + Vector2i(3, 0)), "bandit")
	var guard = w.survivors[0]
	guard.position = map.center(map.nearest_passable(w.base_center + Vector2i(5, 0)))
	var ghp: float = guard.hp
	for i in 300:
		NpcAi.bandit_tick(bd, 0.05)
		if guard.hp < ghp:
			break
	check("a bandit attacks someone close by", bd.target == guard and guard.hp < ghp, [bd.target, ghp, guard.hp, bd.job_text])
	check("and your people see them as enemies", bd in w.enemies())
	bd.hp = 0.0
	bd.die()
	guard.hp = guard.max_hp
	w.events.bandits_active = false
	w.set_horde_active(false)
	# --- the debug menu's raid with a vehicle: on day one too
	var v0: int = w.vehicles.size()
	w.events.bandits_now(true)
	var bveh: Array = w.vehicles.filter(func(vh): return vh.bandit)
	check("a bandit raid with a vehicle can be called up at once (debug)", w.events.bandits_active and bveh.size() >= 1 and w.vehicles.size() > v0 and bveh[0].driver != null, [bveh.size(), w.vehicles.size() - v0])
	for h in w.hostiles.duplicate():
		if is_instance_valid(h) and h.npc_kind == "bandit":
			h.hp = 0.0
			h.die()
	for vh in bveh:
		w.remove_vehicle(vh)
	w.events.bandits_active = false
	w.set_horde_active(false)
	# --- strangers on raids: talked into joining, gone on a return visit
	Content.balance()["npcs"]["stranger_chance"] = 1.0
	var loc := {}
	for l in Locations.candidates():
		if l.kind == "houses":
			loc = l.duplicate(true)
			break
	loc["distance_km"] = 3.0
	var party: Array = [w.survivors[0], w.survivors[1]]
	for sv in party:
		w.detach_survivor(sv)
	var g := {"loc": loc, "members": party, "kind": "travel"}
	main.start_expedition(g)
	var site = main.site_world
	check("a stranger on the raid", site.neutrals.size() == 1)
	if site.neutrals.size() == 1:
		var npc = site.neutrals[0]
		check("they aren't a target for your people", not npc in site.enemies())
		var talker = party[0]
		talker.skills["speech"] = 10
		var pc: float = NpcAi.recruit_chance(talker)
		check("speech makes it likely", pc >= 0.9, pc)
		Content.balance()["npcs"]["recruit_base"] = 5.0
		Content.balance()["npcs"]["recruit_max"] = 1.0   # (else 95% at best: one run in twenty refused)
		talker.position = npc.position + Vector2(map.T, 0)
		var r: String = NpcAi.talk(site, npc, talker)
		print("  ", r)
		check("talked into joining", npc in site.survivors and npc.faction == "survivor")
		Content.balance()["npcs"]["recruit_base"] = 0.25
		Content.balance()["npcs"].erase("recruit_max")
		# bandits guarding a place (a roadblock): killing one there is fine
		var guards: Array = NpcAi.spawn_bandits(site, 1)
		if not guards.is_empty():
			guards[0].hp = 0.0
			guards[0].die()
			check("a bandit killed on a raid dies like any other (no base events there)", not guards[0] in site.hostiles and guards[0] in site.corpses)
		else:
			check("a bandit to fight on the raid", false)
		main.end_expedition()
		await get_tree().process_frame
		var back: Dictionary = {}
		for gg in w.expl.groups:
			if gg.kind == "return":
				back = gg
		check("and comes home with the party", not back.is_empty() and npc in back.members, back.get("members", []).map(func(x): return x.sname))
		# a return visit: they're gone (and nobody new)
		w.expl.groups.erase(back)
		var p2: Array = [party[0]]
		main.start_expedition({"loc": loc, "members": p2, "kind": "travel"})
		check("on a return visit there's nobody", main.site_world.neutrals.is_empty())
		# a stranger attacked turns hostile
		var n2 = main.site_world.add_npc(NpcAi.make("NC_SCAVENGER", w.rng), main.site_world.entry_cell(), "neutral")
		n2.take_damage(2.0, party[0])
		check("attack a stranger and they fight back", n2.hostile and n2 in main.site_world.hostiles)
		main.end_expedition()
	Content.balance()["npcs"]["stranger_chance"] = 0.12
	finish()
