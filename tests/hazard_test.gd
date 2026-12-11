## Dangerous tiles and food choice.
extends "res://tests/lib/test_case.gd"
const Jobs = preload("res://scripts/game/jobs.gd")
const Fire = preload("res://scripts/game/fire.gd")
const Needs = preload("res://scripts/game/needs.gd")




func ticks(w, secs: float, until: Callable = func(): return false) -> void:
	for i in int(secs * 2):
		for k in 15:
			w._tick(1.0 / 30.0)
		if i % 8 == 0:
			await get_tree().process_frame
		if until.call():
			break


func open_area(map, o: Vector2i, size: Vector2i) -> void:
	for y in size.y:
		for x in size.x:
			var c := o + Vector2i(x, y)
			map.set_ter(c, "t_dirt")
			map.set_furn(c, "")
			map.items.erase(map.idx(c))


func run(main) -> void:
	var w = main.world
	var map = w.map
	w.horde.next_time = Game.time + 1e9
	for m in w.monsters.duplicate():
		m.hp = 0.0
		m.die()
	var a = w.survivors[0]
	for sv in w.survivors:
		sv.priorities = {"combat": 0, "build": 0, "craft": 0, "haul": 0}
		sv._cancel_job()
	var o: Vector2i = w.base_center + Vector2i(-6, 6)
	open_area(map, o, Vector2i(12, 7))
	# 1. standing in acid: step out
	var ac: Vector2i = o + Vector2i(3, 3)
	w.fields.add(ac, "fd_acid", 2, 60.0)
	check("acid marks the tile as dangerous", map.is_hazard(ac))
	a.position = map.center(ac)
	var hp0: float = a.hp
	await ticks(w, 3)
	check("a survivor standing in acid gets out", not map.is_hazard(a.cell()), [a.cell(), a.job_text])
	check("and isn't hurt much", a.hp > hp0 - 6.0, [hp0, a.hp])
	# 2. walking: around the acid, not through it
	for y in range(1, 6):
		w.fields.add(o + Vector2i(6, y), "fd_acid", 2, 120.0)
	a.position = map.center(o + Vector2i(2, 3))
	var stepped := {"n": 0}
	a.give_order(Jobs.OrderJob.new("goto", o + Vector2i(10, 3)))
	await ticks(w, 40, func():
		if map.is_hazard(a.cell()):
			stepped.n += 1
		return a.cell() == o + Vector2i(10, 3))
	check("walks around a strip of acid", a.cell() == o + Vector2i(10, 3) and stepped.n == 0, [a.cell(), stepped.n])
	for y in range(0, 7):
		for x in range(0, 12):
			w.fields.remove(o + Vector2i(x, y), "fd_acid")
	check("acid gone: no longer dangerous", not map.is_hazard(o + Vector2i(6, 3)))
	# 3. a lit fireplace burns whatever walks into it
	var fc: Vector2i = o + Vector2i(8, 1)
	map.set_furn(fc, "f_fireplace")
	map.add_item(fc, {"id": "2x4", "n": 6})
	Fire.ignite(w, fc)
	await ticks(w, 1)
	check("a lit fireplace is dangerous to walk into", map.is_hazard(fc))
	var z = w.spawn_monster("mon_zombie", fc, false)
	z.speed = 0.0
	var zh: float = z.hp
	z.position = map.center(fc)
	await ticks(w, 2)
	check("and burns a zombie standing in it", z.hp < zh, [zh, z.hp])
	z.hp = 0.0
	z.die()
	# 4. tasty food first
	var tasty := ""
	var nasty := ""
	for id in Content.items:
		if not Needs.is_food(id) or Content.item(id).has("spoils_in"):
			continue
		var f := Needs.food_value(id)
		if tasty == "" and f.fun >= 4.0 and f.kcal > 100.0:
			tasty = id
		if nasty == "" and f.fun <= -2.0 and f.kcal > 100.0:
			nasty = id
	for sv in w.survivors:
		for it in sv.inventory.duplicate():
			if Needs.is_food(it.id):
				sv.inventory.erase(it)
	for i in map.items.keys():
		for it in map.items[i].duplicate():
			if Needs.is_food(it.id):
				map.items[i].erase(it)
	a.position = map.center(o + Vector2i(5, 3))
	map.add_item(o + Vector2i(4, 3), {"id": nasty, "n": 1})
	map.add_item(o + Vector2i(9, 3), {"id": tasty, "n": 1})
	var pick: Dictionary = w.needs.find_food(a)
	check("picks the tasty food over a closer nasty one (%s vs %s)" % [Content.item_name(tasty), Content.item_name(nasty)], pick.get("id", "") == tasty, pick)
	finish()
