## Item features: rot, pit soil, the medicine estimate, disassembly, gun mods,
## throwing, and lighting a fireplace with fuel.
extends "res://tests/lib/test_case.gd"
const IG = preload("res://scripts/core/itemgroups.gd")
const Supplies = preload("res://scripts/game/supplies.gd")
const Jobs = preload("res://scripts/game/jobs.gd")
const Disassembly = preload("res://scripts/game/disassembly.gd")
const Gunmods = preload("res://scripts/game/gunmods.gd")
const Throwing = preload("res://scripts/game/throwing.gd")
const Construction = preload("res://scripts/game/construction.gd")
const StorageMenu = preload("res://scripts/ui/storage_menu.gd")
const Fire = preload("res://scripts/game/fire.gd")




func ticks(w, secs: float, until: Callable = func(): return false) -> void:
	for i in int(secs * 2):
		for k in 15:
			w._tick(1.0 / 30.0)
		if i % 8 == 0:
			await get_tree().process_frame
		if until.call():
			break


func clear_tile(map, c: Vector2i) -> void:
	map.items.erase(map.idx(c))


func run(main) -> void:
	var w = main.world
	var map = w.map
	w.horde.next_time = Game.time + 1e9
	for m in w.monsters.duplicate():
		m.hp = 0.0
		m.die()
	for s in w.survivors:
		s.priorities = {"combat": 0, "build": 0, "craft": 0, "haul": 0}
		s._cancel_job()
		s.thirst = 0.0
	var a = w.survivors[0]
	# --- rot: rotten food is gone
	var fc: Vector2i = map.nearest_passable(w.base_center + Vector2i(6, -6))
	clear_tile(map, fc)
	var food := ""
	for id in ["apple", "bread", "meat_cooked", "milk"]:
		if Content.items.has(id) and Supplies.spoils_s(id) > 0.0:
			food = id
			break
	map.add_item(fc, {"id": food, "n": 3, "age": Supplies.spoils_s(food) * 0.999})
	a.inventory_add({"id": food, "n": 1, "age": Supplies.spoils_s(food) * 0.999})
	w.env.temperature = 20.0   # (below freezing nothing rots, and the start season can be cold)
	Supplies.age_all(w, 6.0)
	check("rotten food on the ground is gone", map.count_at(fc, food) == 0, map.count_at(fc, food))
	check("rotten food in a pack is gone", not a.has_item(food))
	var fresh: Array = IG.roll("SUS_fridge", w.rng) if Content.item_groups.has("SUS_fridge") else []
	check("found loot has no rotten food", not fresh.any(func(it): return Supplies.is_rotten(it)))
	# --- digging a pit leaves soil
	var pc: Vector2i = map.nearest_passable(w.base_center + Vector2i(-8, -8))
	map.set_ter(pc, "t_dirt")
	map.set_furn(pc, "")
	var con: Dictionary = Content.constructions.get("constr_pit_shallow", {})
	Construction.complete(w, pc, con, w.rng)
	var soil := 0
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			soil += map.count_at(pc + Vector2i(dx, dy), "material_soil")
	check("digging a shallow pit leaves soil", soil >= 4, soil)
	# --- medicine estimate
	var f0: Dictionary = StorageMenu.supply_forecast(w)
	map.add_item(fc, {"id": "bandages", "n": 5})
	var f1: Dictionary = StorageMenu.supply_forecast(w)
	check("medicine estimate counts bandages", f1.med_hp > f0.med_hp, [f0.med_hp, f1.med_hp])
	check("antiseptic counts as wound cleaning", f1.med_clean >= 1, f1.med_clean)
	# --- disassembly
	var did := ""
	for id in ["mre_beef_box", "2x4", "plastic_chunk", "rag", "pipe", "chair"]:
		if Content.items.has(id) and Disassembly.can(id):
			did = id
			break
	if did == "":
		for id in Content.items:
			if Disassembly.can(id) and Disassembly.recipe_for(id).get("qualities", []).is_empty() and Disassembly.recipe_for(id).get("tools", []).is_empty():
				did = id
				break
	print("  disassembling: ", did, " -> ", Disassembly.results_text(did), " needs ", Disassembly.needs_text(did))
	check("something can be taken apart", did != "")
	var res: Array = Disassembly.recipe_for(did)._results
	var dc: Vector2i = map.nearest_passable(w.base_center + Vector2i(2, -8))
	map.set_furn(dc, "")
	clear_tile(map, dc)
	map.add_item(dc, {"id": did, "n": 2})
	var before: int = map.total_free(str(res[0][0]))
	var had: int = map.total_free(did)
	StorageMenu.queue_disassembly(w, did, 2)
	a.priorities["craft"] = 1
	a.skills["fabrication"] = 6
	for q in ["hammer", "screwdriver", "saw", "knife_combat", "wrench"]:
		if Content.items.has(q):
			a.inventory_add({"id": q, "n": 1})
	var b = w.batches[w.batches.size() - 1]
	await ticks(w, 300, func(): return b.done >= 2)
	check("taking apart runs from the crafting queue", b.done >= 2, [b.status, a.job_text])
	check("its parts appear", map.total_free(str(res[0][0])) > before, [before, map.total_free(str(res[0][0]))])
	check("the items are used up", map.total_free(did) == had - 2, [had, map.total_free(did)])
	a.priorities["craft"] = 0
	var Insp = load("res://scripts/ui/inspect.gd")
	check("inspect shows disassembly", Insp.text(did, {}).contains("Disassembles into") and Insp.text(did, {}).contains("Disassembly needs"))
	# --- gun mods
	var gun: Dictionary = {}
	for it in a.inventory:
		if Gunmods.is_gun(it):
			gun = it
			break
	if gun.is_empty():
		a.inventory_add(IG.make("m4a1", 1))
		gun = a.inventory[a.inventory.size() - 1]
	print("  gun: ", gun.id, " slots ", Gunmods.slots(gun.id))
	var d0: float = Gunmods.stats(gun).dispersion
	var s0: float = Gunmods.stats(gun).sight
	a.inventory_add({"id": "adjustable_stock", "n": 1})
	a.inventory_add({"id": "holo_sight", "n": 1})
	check("stock fits", Gunmods.why_not(gun, "adjustable_stock") == "", Gunmods.why_not(gun, "adjustable_stock"))
	check("attach stock", Gunmods.attach(a, gun, "adjustable_stock") == "" and not a.has_item("adjustable_stock"))
	Gunmods.attach(a, gun, "holo_sight")
	check("mods change the gun's stats", Gunmods.stats(gun).dispersion < d0 and Gunmods.stats(gun).sight <= s0, [d0, Gunmods.stats(gun).dispersion, s0, Gunmods.stats(gun).sight])
	a.inventory_add({"id": "red_dot_sight", "n": 1})
	check("a taken slot is refused", Gunmods.why_not(gun, "red_dot_sight") != "", Gunmods.why_not(gun, "red_dot_sight"))
	Gunmods.detach(a, gun, "holo_sight")
	check("detach puts the mod back in the pack", a.has_item("holo_sight") and not "holo_sight" in gun.mods)
	# fit from the ground via the context-menu order
	var mc: Vector2i = map.nearest_passable(a.cell() + Vector2i(2, 0))
	clear_tile(map, mc)
	a.inventory_take("red_dot_sight", 1)
	map.add_item(mc, {"id": "red_dot_sight", "n": 1})
	a.give_order(Jobs.OrderJob.new("fitmod", mc, "red_dot_sight"))
	await ticks(w, 20, func(): return "red_dot_sight" in gun.get("mods", []))
	check("fit a mod from the ground", "red_dot_sight" in gun.get("mods", []), gun.get("mods", []))
	# --- throwing: a grenade into a group
	var zid := "mon_zombie"
	var o: Vector2i = map.nearest_passable(w.base_center + Vector2i(0, 14))
	var grp: Array = []
	for i in 4:
		var m = w.spawn_monster(zid, o + Vector2i(i % 2, i / 2), false)
		m.speed = 0.0
		grp.append(m)
	a._cancel_job()
	a.position = map.center(map.nearest_passable(o + Vector2i(0, -7)))
	a.inventory_add({"id": "grenade", "n": 1})
	var g0: int = Supplies.pool_count(a.inventory, "grenade")
	a.stance = "flee"   # so its own AI doesn't join in
	check("grenade is throwable", Throwing.is_grenade("grenade"))
	var hp0: float = 0.0
	for m in grp:
		hp0 += m.hp
	check("throw it", Throwing.throw_item(w, a, "grenade", o))
	await ticks(w, 6)
	var hp1: float = 0.0
	for m in grp:
		hp1 += max(0.0, m.hp) if is_instance_valid(m) and m.alive else 0.0   # (the dead are freed)
	check("the grenade hurts the group", hp1 < hp0 * 0.6, [hp0, hp1])
	check("and it's used up", Supplies.pool_count(a.inventory, "grenade") == g0 - 1)
	for m in w.monsters.duplicate():
		m.hp = 0.0
		m.die()
	# a rock at one zombie
	var m2 = w.spawn_monster(zid, o, false)
	m2.speed = 0.0
	var h0: float = m2.hp
	a.inventory_add({"id": "rock", "n": 1})
	a._cancel_job()
	a.position = map.center(map.nearest_passable(o + Vector2i(0, -4)))
	check("throw a rock", Throwing.throw_item(w, a, "rock", o))
	await ticks(w, 2)
	var landed := 0
	for dy in range(-2, 3):
		for dx in range(-2, 3):
			landed += map.count_at(o + Vector2i(dx, dy), "rock")
	check("a thrown rock lands to be picked up again", landed >= 1, landed)
	print("  rock: zombie hp ", h0, " -> ", m2.hp)
	# AI throws a grenade at a crowd
	for m in w.monsters.duplicate():
		m.hp = 0.0
		m.die()
	for i in 4:
		var m = w.spawn_monster(zid, o + Vector2i(i % 2, i / 2), false)
		m.speed = 0.0
	var bsv = w.survivors[1]
	bsv._cancel_job()
	bsv.stance = "defensive"
	bsv.position = map.center(map.nearest_passable(o + Vector2i(0, -7)))
	bsv.inventory_add({"id": "grenade", "n": 2})
	check("survivors don't throw grenades on their own by default", not bsv.auto_grenade)
	bsv.auto_grenade = true
	for k in a.inventory:
		pass
	a.position = map.center(map.nearest_passable(w.base_center))
	for o2 in w.survivors:
		if o2 != bsv:
			o2.stance = "flee"
	var tm = w.monsters.filter(func(x): return x.alive)[0]
	var bunch := 0
	for m in w.enemies():
		if m.alive and m.cell().distance_to(tm.cell()) <= 2.5:
			bunch += 1
	print("  bunch ", bunch, " range ", Throwing.max_range(bsv, "grenade"), " los ", map.los(bsv.cell(), tm.cell()), " near ", w.survivors.filter(func(x): return x.cell().distance_to(tm.cell()) <= 3.5).size(), " grenades ", bsv.inventory.filter(func(it): return Throwing.is_grenade(it.id)).size())
	print("  ai_wants: '", Throwing.ai_wants(w, bsv, tm), "' d=", bsv.cell().distance_to(tm.cell()))
	await ticks(w, 6)
	print("  bsv: ", bsv.job_text, " target ", bsv.target != null)
	check("a survivor throws a grenade into a crowd", Supplies.pool_count(bsv.inventory, "grenade") < 2, Supplies.pool_count(bsv.inventory, "grenade"))
	for m in w.monsters.duplicate():
		m.hp = 0.0
		m.die()
	# --- lighting a fireplace brings fuel
	var hc := Vector2i(-1, -1)
	for i in map.furn.size():
		if map.furn[i] != 0 and Fire.is_hearth(map, map.cell_of_idx(i)):
			hc = map.cell_of_idx(i)
			break
	if hc.x < 0:
		hc = map.nearest_passable(w.base_center + Vector2i(-3, 4))
		map.set_furn(hc, "f_fireplace")
	clear_tile(map, hc)
	map.add_item(hc, {"id": "splinter", "n": 1})
	var wc: Vector2i = map.nearest_passable(hc + Vector2i(4, 0))
	clear_tile(map, wc)
	map.add_item(wc, {"id": "2x4", "n": 10})
	a._cancel_job()
	if not Fire.has_firestarter(a):
		a.inventory_add({"id": "lighter", "n": 1, "charges": 50} if Content.items.has("lighter") else {"id": "matches", "n": 20})
	a.position = map.center(map.nearest_passable(hc + Vector2i(0, 2)))
	a.give_order(Jobs.FireJob.new(hc))
	await ticks(w, 60, func(): return a.job == null or a.job.kind == "relax")   # (done: then a break)
	var stock := 0.0
	for it in map.items_at(hc):
		stock += Fire.fuel_s(it.id) * it.n
	check("lighting a fireplace: fuel brought first", stock >= 1800.0, stock)
	check("and it's burning", Fire.burning(w, hc))
	# anything can be thrown, from the hand
	for m in w.monsters.duplicate():
		m.hp = 0.0
		m.die()
	a._cancel_job()
	a.position = map.center(map.nearest_passable(o + Vector2i(0, -4)))
	a.inventory = a.inventory.filter(func(it): return it.id != "hammer")
	a.inventory_add({"id": "hammer", "n": 1})
	a.wield = -1
	check("nothing wielded: nothing to throw", Throwing.wielded_id(a) == "")
	for i in a.inventory.size():
		if a.inventory[i].id == "hammer":
			a.wield = i
	var zh = w.spawn_monster(zid, o, false)
	zh.speed = 0.0
	var _hh: float = zh.hp
	check("throw the wielded hammer", Throwing.throw_wielded(w, a, o))
	await ticks(w, 2)
	var hl := 0
	for dy in range(-2, 3):
		for dx in range(-2, 3):
			hl += map.count_at(o + Vector2i(dx, dy), "hammer")
	check("the hammer lands there", hl >= 1, hl)
	check("and it's no longer in hand", a.wielded().is_empty() or a.wielded().id != "hammer")
	zh.hp = 0.0
	zh.die()
	# a glass bottle of water shatters and spills
	var bott := "bottle_glass"
	a.inventory_add({"id": bott, "n": 1})
	a.inventory_add({"id": Supplies.CLEAN, "n": 2})
	for i in a.inventory.size():
		if a.inventory[i].id == bott:
			a.wield = i
	var t2: Vector2i = map.nearest_passable(a.cell() + Vector2i(3, 0))
	map.items.erase(map.idx(t2))
	check("glass is fragile", Throwing.info(bott).get("shatters", false))
	Throwing.throw_wielded(w, a, t2)
	await ticks(w, 2)
	var left := 0
	for dy in range(-2, 3):
		for dx in range(-2, 3):
			left += map.count_at(t2 + Vector2i(dx, dy), bott) + map.count_at(t2 + Vector2i(dx, dy), Supplies.CLEAN)
	check("a thrown glass bottle breaks, and the water's gone", left == 0, left)
	# too heavy
	check("a survivor can't throw a fridge-heavy thing", not Throwing.can_throw("fridge", a) if Content.items.has("fridge") else not Throwing.can_throw("anvil", a))
	# order: walk closer, then throw
	a.inventory_add({"id": "rock", "n": 3})
	for i in a.inventory.size():
		if a.inventory[i].id == "rock":
			a.wield = i
	var far: Vector2i = map.nearest_passable(a.cell() + Vector2i(0, 25))
	a.give_order(Jobs.ThrowJob.new(far))
	await ticks(w, 30, func(): return a.job == null or a.job.kind == "relax")
	await ticks(w, 2)
	var near_far := 0
	for dy in range(-6, 7):
		for dx in range(-6, 7):
			near_far += map.count_at(far + Vector2i(dx, dy), "rock")
	var spots: Array = []
	for dy in range(-30, 31):
		for dx in range(-30, 31):
			if map.count_at(far + Vector2i(dx, dy), "rock") > 0:
				spots.append(Vector2i(dx, dy))
	print("  far ", far, " survivor ", a.cell(), " rocks at ", spots.slice(0, 8), " range ", Throwing.max_range(a, "rock"))
	check("Throw here: walks into range and throws", near_far >= 1 and Supplies.pool_count(a.inventory, "rock") == 2, [near_far, Supplies.pool_count(a.inventory, "rock")])
	check("still holding the rest", not a.wielded().is_empty() and a.wielded().id == "rock")
	finish()
