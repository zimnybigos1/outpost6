## Recreation furniture: what each piece is for (from Cataclysm's training
## and game pseudo items, and Outpost 6's o6_recreation settings), survivors
## using it on their breaks (practising a skill up to its limit, playing at
## a table together for morale), what stops them (no power, too tired,
## nothing more to learn), and the Blackjack and hookers mod's table.
## args: --mods=blackjack_and_hookers
extends "res://tests/lib/test_case.gd"
const Rec = preload("res://scripts/game/recreation.gd")
const Jobs = preload("res://scripts/game/jobs.gd")
const Needs = preload("res://scripts/game/needs.gd")


func _run_for(w, hours: float) -> void:
	var t_end: float = Game.time + hours * 3600.0
	var i := 0
	while Game.time < t_end:
		w._tick(0.1)
		i += 1
		if i % 40 == 0:
			await get_tree().process_frame


## A clear spot near the middle of the base for a piece of furniture, with
## room round it.
func _place(w, fid: String, off: Vector2i) -> Vector2i:
	var map = w.map
	for r in 12:
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var c: Vector2i = w.base_center + off + Vector2i(dx, dy)
				var ok := true
				for ny in range(-1, 2):
					for nx in range(-1, 2):
						var n: Vector2i = c + Vector2i(nx, ny)
						if not map.in_bounds(n) or not map.passable_s(n) or map.has_furn(n) or not map.reachable(w.base_center, n):
							ok = false
				if ok:
					map.set_furn(c, fid)
					return c
	return Vector2i(-1, -1)


var _over := false


var _pair_cells: Array = []


func check_two(at: Array, pair: Array) -> void:
	if at.size() > 2:
		_over = true
	if at.size() == 2 and pair.is_empty():
		pair.append_array(at)
		_pair_cells = [at[0].cell(), at[1].cell()]   # (where they stood while playing)


func _on_break(s) -> void:
	s.schedule = []
	for h in 24:
		s.schedule.append("B")
	s.fatigue = 0.0
	s.thirst = 0.0
	s.kcal_deficit = 0.0


func run(main) -> void:
	var w = main.world
	var map = w.map
	w.horde.next_time = Game.time + 1e9
	Game.paused = false

	# ------------------------------------------------------------ what it's for
	var bag: Dictionary = Rec.of("f", "f_punching_bag")
	check("a punching bag trains Unarmed 0-3 (its pseudo item's train_skill)", bag.get("kind") == "train" and bag.skill == "unarmed" and bag.min_level == 0 and bag.max_level == 3, bag)
	check("…about 20 xp an hour, as Cataclysm's tier 1 (4 xp each 12 minutes, 90%)", is_equal_approx(float(bag.xp_per_hour), 18.0), bag.get("xp_per_hour"))
	check("…and tires (1 fatigue each 12 minutes)", is_equal_approx(float(bag.fatigue_per_hour), 5.0))
	check("…with its own words (o6_recreation)", Rec.label("f", "f_punching_bag", bag) == "Hitting the punching bag")
	check("a training dummy trains Melee, a dartboard Throwing", Rec.of("f", "f_training_dummy").get("skill") == "melee" and Rec.of("f", "f_dartboard").get("skill") == "throw")
	var pool: Dictionary = Rec.of("f", "f_pool_table")
	check("a pool table is a game (PLAY_GAME) for two", pool.get("kind") == "fun" and int(pool.get("players", 1)) == 2, pool)
	check("a chair isn't recreation (sitting down is a break of its own)", Rec.of("f", "f_chair").is_empty() and Rec.of("t", "t_floor").is_empty())
	check("every piece of base furniture that's recreation can be built", ["f_punching_bag", "f_training_dummy", "f_dartboard", "f_pool_table"].all(func(f): return Content.constructions.values().any(func(c): return str(c.get("post_furniture", "")) == f)))

	if cbn():
		var ex: Dictionary = Rec.of("f", "f_exercise")
		check("CBN: the exercise machine trains Athletics 2-5 (its own data)", ex.get("skill") == "swimming" and ex.min_level == 2 and ex.max_level == 5, ex)
		check("…the treadmill needs the power grid", float(Rec.of("f", "f_treadmill").get("power_kj_per_hour", 0.0)) > 0.0)
		check("…the server stack trains Computers 4-7", Rec.of("f", "f_server").get("skill") == "computer" and int(Rec.of("f", "f_server").get("min_level", 0)) == 4)
		check("…a piano is played for all to hear (o6_bn_rules)", int(Rec.of("f", "f_piano").get("music", 0)) > 0 and Rec.of("f", "f_piano").kind == "fun")
		check("…four to a roulette table, won or lost", int(Rec.of("f", "f_roulette_table").get("players", 1)) == 4 and Rec.of("f", "f_roulette_table").get("outcomes", []).size() == 2)
		check("…and the slot machine is terrain", not Rec.of("t", "t_slot_machine").is_empty())
		check("…its words: 'Working out on the exercise machine'", Rec.label("f", "f_exercise", ex) == "Working out on the exercise machine")
		check("…and one without its own: 'Practising Dodging at the dancing pole'", Rec.label("f", "f_dancing_pole", Rec.of("f", "f_dancing_pole")) == "Practising Dodging at the dancing pole", Rec.label("f", "f_dancing_pole", Rec.of("f", "f_dancing_pole")))

	# ---------------------------------------------------- practising on a break
	var others: Array = w.survivors.slice(1)
	for o in others:   # (the rest out of the way: working, and done with punching bags)
		o.schedule = []
		for h in 24:
			o.schedule.append("W")
		o.skills["unarmed"] = 3
	var s = w.survivors[0]
	_on_break(s)
	s.skills["unarmed"] = 0
	s.xp["unarmed"] = 0.0
	s.morale_events = []
	var bc := _place(w, "f_punching_bag", Vector2i(3, 0))
	check("(a punching bag put down in the base)", bc.x >= 0)
	var saw_job := false
	var t_end: float = Game.time + 3.0 * 3600.0
	var i := 0
	while Game.time < t_end:
		w._tick(0.1)
		i += 1
		if i % 40 == 0:
			await get_tree().process_frame
		if s.job is Jobs.RecreationJob and s.job.phase == 2:
			saw_job = true
	check("on a break, a survivor goes to the punching bag and hits it", saw_job)
	check("…and gets better at Unarmed", int(s.skills.get("unarmed", 0)) > 0 or float(s.xp.get("unarmed", 0.0)) > 10.0, [s.skills.get("unarmed"), s.xp.get("unarmed")])
	check("…saying so while at it", Rec.label("f", "f_punching_bag", bag) in ["Hitting the punching bag"])

	s.skills["unarmed"] = 3
	check("past its limit there's nothing more to learn from it", Rec.why_not(w, s, bc, bag) != "" and Rec.pick(w, s).get("id", "") != "f_punching_bag")
	s.skills["unarmed"] = 0
	s.fatigue = 200.0
	check("…and too tired, no practice", Rec.why_not(w, s, bc, bag) != "")
	s.fatigue = 0.0
	check("…rested again, it's free to use", Rec.why_not(w, s, bc, bag) == "", Rec.why_not(w, s, bc, bag))
	var powered := bag.duplicate()
	powered["power_kj_per_hour"] = 100.0
	w.grid.stored = 0.0
	check("something that needs the power grid can't be used without power", Rec.why_not(w, s, bc, powered) != "")
	map.set_furn(bc, "f_null")

	# ---------------------------------------------- a game for two, with company
	var pc := _place(w, "f_pool_table", Vector2i(-4, 2))
	var t = w.survivors[1]
	# (the games in the stores put away for now: pool only)
	var put_away: Array = []
	for idx in map.items.keys():
		for it in (map.items[idx] as Array).duplicate():
			if Rec.is_game(str(it.id)):
				put_away.append([map.cell_of_idx(idx), map.take(map.cell_of_idx(idx), str(it.id), int(it.get("n", 1)))])
	for x in [s, t]:
		_on_break(x)
		x.morale_events = []
	var both := false
	var played_with: Array = []
	t_end = Game.time + 3.0 * 3600.0
	i = 0
	while Game.time < t_end:
		w._tick(0.1)
		i += 1
		if i % 40 == 0:
			await get_tree().process_frame
		var at: Array = w.survivors.filter(func(x): return x.job is Jobs.RecreationJob and x.job.rec_target == pc and x.job.phase == 2)
		check_two(at, played_with)
		if at.size() == 2:
			both = true
	check("two survivors on a break play pool together", both)
	check("…each at their own side of the table", played_with.size() == 2 and _pair_cells.size() == 2 and _pair_cells[0] != _pair_cells[1], _pair_cells)
	check("…and enjoy it, more for the company (Played a game)", played_with.any(func(x): return x.morale_events.any(func(e): return e.id == "o6_morale_fun" and e.arg == "pool table" and float(e.value) > 6.0)), played_with.map(func(x): return x.morale_events))
	for pa in put_away:
		for it in pa[1]:
			map.add_item(pa[0], it)
	check("never more than two at a table for two", not _over)
	if not played_with.is_empty():
		var pw = played_with[0]
		check("…and having enjoyed it, not again until the mood wears off", Rec.why_not(w, pw, pc, pool) != "" and Needs.has_morale(pw, "o6_morale_fun", Rec.thing_name("f", "f_pool_table")), Rec.why_not(w, pw, pc, pool))
		check("…though another kind of thing is still fine", Rec.why_not(w, pw, bc, bag) in ["", "nothing more to learn from it"] or pw.skill("unarmed") >= 3)
	map.set_furn(pc, "f_null")

	# ---------------------------------------- a game from the stores, joined in
	for x in w.survivors:
		x.job = null
		x.morale_events = []
		_on_break(x)
	var dc: Vector2i = map.nearest_passable(w.base_center + Vector2i(2, 2))
	map.add_item(dc, {"id": "deck_of_cards", "n": 1})
	check("a deck of cards is a game for up to 4 (PLAY_GAME), chess for 2", Rec.is_game("deck_of_cards") and Rec.game_players("deck_of_cards") == 4 and Rec.game_players("chess") == 2)
	var hosted := false
	var joined := false
	t_end = Game.time + 4.0 * 3600.0
	i = 0
	while Game.time < t_end and not joined:
		w._tick(0.1)
		i += 1
		if i % 40 == 0:
			await get_tree().process_frame
		for x in w.survivors:
			if x.job is Jobs.GameJob and x.job.phase == 2:
				hosted = true
			if x.job is Jobs.JoinGameJob and x.job.phase == 2:
				joined = true
	check("on a break someone takes the cards out and plays", hosted)
	check("…and others on a break join in", joined)
	await _run_for(w, 2.0)
	check("…and they enjoy it (Enjoyed the deck of cards)", w.survivors.any(func(x): return Needs.has_morale(x, "o6_morale_fun", Content.item_name("deck_of_cards"))))
	check("the cards are free again afterwards (no job still holding them)", map.reserved.values().all(func(v): return int(v) == 0) or w.survivors.any(func(x): return x.job is Jobs.GameJob), map.reserved)

	# ------------------------------------- variety: breaks go to everything
	var v = w.survivors[0]
	for x in w.survivors.slice(1):
		x.schedule = []
		for h in 24:
			x.schedule.append("W")
	var used := {}
	var bk: Vector2i = map.nearest_passable(w.base_center + Vector2i(-2, 2))
	map.add_item(bk, {"id": Content.items.keys().filter(func(k): return str(Content.item(k).get("type", "")) == "BOOK" and Content.num(Content.item(k).get("fun", 0)) > 0)[0], "n": 1})
	_place(w, "f_dartboard", Vector2i(-6, -3))
	v.skills["throw"] = 0
	for k in 300:   # (what a break picks, many times over)
		v.morale_events = []
		var j = w.needs.break_job(v)
		if j != null:
			used[("rec" if j is Jobs.RecreationJob else ("game" if j is Jobs.GameJob else ("read" if j is Jobs.ReadJob else "sit")))] = true
			j.finish(v, Jobs.FAILED)
	check("breaks go to everything there is: books, furniture, games, a seat", used.has("read") and used.has("game") and used.has("sit") and used.has("rec"), used.keys())
	check("…and picking (and dropping) them leaves nothing reserved", map.reserved.values().all(func(x): return int(x) == 0), map.reserved)
	# --------------------------- an instrument: only when told to, heard by all
	for x in w.survivors:
		x.job = null
		x.morale_events = []
		_on_break(x)
	var gc: Vector2i = map.nearest_passable(w.base_center + Vector2i(1, -1))
	map.add_item(gc, {"id": "acoustic_guitar", "n": 1})
	var nobody := true
	for k in 200:
		for x in w.survivors:
			var bj2 = w.needs.break_job(x)
			if bj2 != null:
				if bj2 is Jobs.PlayFromJob or bj2 is Jobs.UseItemJob:
					nobody = false
				bj2.finish(x, Jobs.FAILED)
	check("nobody plays an instrument on their own on a break", nobody)
	var player = w.survivors[0]
	player.give_order(Jobs.PlayFromJob.new(gc, "acoustic_guitar"))
	var heard := false
	var held := false
	for q in 60:
		await _run_for(w, 0.01)
		if player.carrying.any(func(it): return it.id == "acoustic_guitar"):
			held = true
		if Needs.has_morale(player, "morale_music"):
			heard = true
			break
	check("told to (context menu: Play), they pick up the guitar and play", held and heard)
	check("…and everyone in earshot cheers up", w.survivors.filter(func(x): return x != player and x.position.distance_to(player.position) < 20 * map.T).all(func(x): return Needs.has_morale(x, "morale_music")))

	# ------------------------------------------------- the blackjack table (mod)
	if Content.furniture.has("f_blackjack_table"):
		var bj: Dictionary = Rec.of("f", "f_blackjack_table")
		check("the blackjack table: four to a table, won or lost, 50/50", int(bj.get("players", 1)) == 4 and bj.get("outcomes", []).size() == 2 and is_equal_approx(float(bj.outcomes[0].chance), 0.5), bj)
		var won := 0
		var lost := 0
		for k in 200:
			s.morale_events = []
			Rec.done(w, s, "f", "f_blackjack_table", Vector2i(-5, -5), bj, 3600.0)
			if s.morale_events.any(func(e): return e.id == "o6_morale_won_blackjack" and float(e.value) > 0.0):
				won += 1
			if s.morale_events.any(func(e): return e.id == "o6_morale_lost_blackjack" and float(e.value) < 0.0):
				lost += 1
		check("…won about half the time, lost the rest", won + lost == 200 and won > 70 and lost > 70, [won, lost])
		var bjc: Vector2i = _place(w, "f_blackjack_table", Vector2i(0, -4))
		s.morale_events = []
		Needs.add_morale(s, "o6_morale_lost_blackjack", -10.0, 6.0)
		check("…lost: no playing again to win it back until it wears off", Rec.why_not(w, s, bjc, bj) != "" and not Rec.options(w, s).any(func(o): return o.id == "f_blackjack_table"))
		s.morale_events = []
		Needs.add_morale(s, "o6_morale_won_blackjack", 10.0, 6.0)
		check("…won: not again either, while it lasts", Rec.why_not(w, s, bjc, bj) != "")
		s.morale_events = []
		check("…once it's worn off, back to the table", Rec.why_not(w, s, bjc, bj) == "", Rec.why_not(w, s, bjc, bj))
		check("…'Won at blackjack', 'Lost at blackjack'", Content.morale_text("o6_morale_won_blackjack") == "Won at blackjack" and Content.morale_text("o6_morale_lost_blackjack") == "Lost at blackjack")
		check("…and built like other furniture", Content.constructions.values().any(func(c): return str(c.get("post_furniture", "")) == "f_blackjack_table"))
		check("the zombie hooker shambles about with the other zombies", Content.monsters.has("mon_zombie_hooker") and Content.monster_groups.get("GROUP_ZOMBIE", {}).get("monsters", []).any(func(m): return str(m.get("monster", "")) == "mon_zombie_hooker"))
	finish()
