## Fire, fuel, heat, light and reading.
extends "res://tests/lib/test_case.gd"
const Fire = preload("res://scripts/game/fire.gd")
const Books = preload("res://scripts/game/books.gd")
const Lighting = preload("res://scripts/world/lighting.gd")
const Jobs = preload("res://scripts/game/jobs.gd")
const IG = preload("res://scripts/core/itemgroups.gd")




func ticks(world, n: int) -> void:
	for i in n:
		world._tick(1.0 / 60.0)
		if i % 60 == 0:
			await get_tree().process_frame


var _w = null


func set_hour(h: float) -> void:
	if _w != null:
		_w.horde.next_time = Game.time + 1e8   # no hordes during the test
	var now := Game.hour_of_day()
	var add := h - now
	if add < 0.0:
		add += 24.0
	Game.time += add * 3600.0


func run(main) -> void:
	var world = main.world
	_w = world
	world.horde.next_time = Game.time + 1e8
	var map = world.map
	var s = world.survivors[0]
	# no stray zombies near the test area (they'd make hurt survivors flee)
	for m in world.monsters.duplicate():
		m.hp = 0.0
		m.die()
	for o in world.survivors:
		o.priorities = {"combat": 0, "build": 0, "craft": 0, "haul": 0}
		o._cancel_job()
	var o: Vector2i = map.nearest_passable(world.base_rect.end + Vector2i(10, 10))
	for dy in range(-4, 8):
		for dx in range(-4, 10):
			map.set_ter(o + Vector2i(dx, dy), "t_dirt")
			map.set_furn(o + Vector2i(dx, dy), "")
			map.items.erase(map.idx(o + Vector2i(dx, dy)))
	world.lighting.rescan()
	# --- light
	set_hour(1.0)
	world.lighting.tick(1.0)
	check("night: open ground is dark", world.light_at(o) < Lighting.DIM, world.light_at(o))
	set_hour(13.0)
	world.lighting.tick(1.0)
	check("day: open ground is lit", world.light_at(o) >= Lighting.LIT, world.light_at(o))
	set_hour(1.0)
	s.position = map.center(o + Vector2i(6, 5))
	s.inventory.clear()
	var fl: Dictionary = IG.make("flashlight", 1)
	load("res://scripts/game/power.gd").init_full(fl)   # (with a charged battery in it)
	s.inventory_add(fl)
	world.lighting.tick(1.0)
	check("a carried flashlight that's off gives no light", world.light_at(s.cell()) < Lighting.DIM, world.light_at(s.cell()))
	s.inventory[0].id = "flashlight_on"   # (switched on)
	world.lighting.tick(1.0)
	check("switched on, it lights the survivor at night", world.light_at(s.cell()) >= Lighting.LIT, world.light_at(s.cell()))
	s.inventory.clear()
	world.lighting.tick(1.0)
	# --- hearth fire
	var hc: Vector2i = o
	map.set_furn(hc, "f_fireplace")
	check("fireplace is a hearth", Fire.is_hearth(map, hc))
	check("no fuel: won't light", not Fire.ignite(world, hc))
	map.add_item(hc, IG.make("2x4", 2))
	check("lights with fuel", Fire.ignite(world, hc) and Fire.burning(world, hc))
	world.lighting.tick(1.0)
	check("fire lights up the night", world.light_at(hc + Vector2i(1, 0)) >= Lighting.LIT, world.light_at(hc + Vector2i(1, 0)))
	check("fire warms nearby", Fire.heat_at(world, hc + Vector2i(2, 0)) >= 1.5, Fire.heat_at(world, hc + Vector2i(2, 0)))
	check("fire near a bench = CBN fire tool", "fire" in world._pseudo_near(hc + Vector2i(1, 1)))
	await ticks(world, 60 * 3)
	check("the fire eats its fuel", map.count_at(hc, "2x4") < 2, map.count_at(hc, "2x4"))
	await ticks(world, 60 * 240)
	check("out of fuel: the fire dies", not Fire.burning(world, hc))
	# contained fire doesn't spread
	map.set_furn(hc + Vector2i(1, 0), "f_table")
	map.add_item(hc, IG.make("log", 1))
	Fire.ignite(world, hc)
	await ticks(world, 60 * 20)
	check("a fireplace fire stays in the fireplace", not world.fields.has(hc + Vector2i(1, 0), "fd_fire"))
	Fire.extinguish(world, hc)
	map.items.erase(map.idx(hc))
	# open fire spreads along flammable furniture
	var row: Vector2i = o + Vector2i(0, 3)
	for dx in 6:
		map.set_furn(row + Vector2i(dx, 0), "f_table")
	if world.env.get("rain_override") != null:
		world.env.set("rain_override", false)
	Fire.ignite(world, row)
	await ticks(world, 60 * 60)
	var burned := 0
	for dx in 6:
		if world.fields.has(row + Vector2i(dx, 0), "fd_fire") or map.furn_id(row + Vector2i(dx, 0)) != "f_table":
			burned += 1
	check("an open fire spreads along tables", burned >= 2, burned)
	for k in world.fields.cells.keys():
		world.fields.cells.erase(k)
	# keep a hearth burning: haulers bring firewood and light it
	s.hp = s.max_hp
	s.effects.clear()
	for m in world.monsters.duplicate():
		m.hp = 0.0
		m.die()
	map.set_furn(hc, "f_fireplace")
	map.add_item(world.base_center, IG.make("2x4", 6))
	map.add_item(world.base_center + Vector2i(1, 0), IG.make("matches", 1, 20))
	world.hearths[map.idx(hc)] = true
	set_hour(13.0)
	world.lighting.tick(1.0)
	s.priorities["haul"] = 1
	s._cancel_job()
	var lit := false
	for i in 60 * 120:
		world._tick(1.0 / 60.0)
		if i % 60 == 0:
			await get_tree().process_frame
		if Fire.burning(world, hc):
			lit = true
			break
	check("haulers stock the hearth and light it", lit and map.count_at(hc, "2x4") >= 0, [s.job_text, map.count_at(hc, "2x4"), s.alive, s.death_cause, s.hp, world.monsters.size(), s.target.mtype.get("id", "") if s.target and "mtype" in s.target else str(s.target), world.mode])
	world.hearths.clear()
	s.priorities["haul"] = 0
	s._cancel_job()
	# --- books and recipes
	var book := ""
	for id in Content.items:
		var ob := Content.item(id)
		if str(ob.get("type", "")) == "BOOK" and str(ob.get("skill", "")) == "mechanics" and int(ob.get("required_level", 0)) == 0 and int(ob.get("max_level", 0)) >= 3:
			book = id
			break
	check("found a mechanics book", book != "")
	s.skills["mechanics"] = 0
	s.xp["mechanics"] = 0.0
	map.add_item(o + Vector2i(3, 1), IG.make(book, 1))
	var rj = Jobs.ReadJob.new(o + Vector2i(3, 1), book)
	rj.kind = "order"
	s.position = map.center(o + Vector2i(4, 1))
	s.give_order(rj)
	await ticks(world, 60 * 40)
	check("reading trains the book's skill", s.xp_progress("mechanics") > 0.0 or int(s.skills.get("mechanics", 0)) > 0, [s.job_text, s.xp.get("mechanics", 0)])
	s._cancel_job()
	set_hour(1.0)
	world.lighting.tick(1.0)
	check("too dark to read at night without light", not world.can_read_at(o + Vector2i(8, 6)))
	# recipe knowledge
	var bl := ""
	for rid in Content.recipes:
		var r: Dictionary = Content.recipes[rid]
		if r.get("autolearn", null) == null and typeof(r.get("book_learn", null)) == TYPE_ARRAY and r.book_learn.size() == 1 and not r.get("never_learn", false):
			bl = rid
			break
	var bk: String = str(Content.recipes[bl].book_learn[0][0])
	for k in map.items.keys():
		var arr: Array = map.items[k]
		for it in arr.duplicate():
			if it.id == bk:
				arr.erase(it)
	for o2 in world.survivors:
		o2.inventory = o2.inventory.filter(func(x): return x.id != bk)
	world.known_recipes.erase(bl)
	check("a book-only recipe is unknown without its book", not Books.known(world, bl), [bl, bk])
	map.add_item(world.base_center, IG.make(bk, 1))
	var sk := str(Content.recipes[bl].get("skill_used", ""))
	for o2 in world.survivors:
		o2.skills[sk] = 10
	check("…and known with the book in the base", Books.known(world, bl), [bl, bk, Books.unknown_reason(world, bl, Books.books_available(world)), map.find_item(bk)])
	finish()
