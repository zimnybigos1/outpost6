## Survivors fetch tools for orders at the base, and put back what they
## fetched on their own.
extends "res://tests/lib/test_case.gd"
const Jobs = preload("res://scripts/game/jobs.gd")




func ticks(w, secs: float, until: Callable = func(): return false) -> void:
	for i in int(secs * 2):
		for k in 15:
			w._tick(1.0 / 30.0)
		if i % 8 == 0:
			await get_tree().process_frame
		if until.call():
			break


func strip_tools(w, q: String) -> void:
	for sv in w.survivors:
		for it in sv.inventory.duplicate():
			for qd in Content.item(it.id).get("qualities", []):
				if typeof(qd) == TYPE_ARRAY and str(qd[0]) == q:
					sv.inventory.erase(it)
					break
		sv.wield = -1
	for i in w.map.items.keys():
		for it in w.map.items[i].duplicate():
			for qd in Content.item(it.id).get("qualities", []):
				if typeof(qd) == TYPE_ARRAY and str(qd[0]) == q:
					w.map.items[i].erase(it)
					break


func run(main) -> void:
	var w = main.world
	var map = w.map
	w.horde.next_time = Game.time + 1e9
	var a = w.survivors[0]
	for sv in w.survivors:
		sv.priorities = {"combat": 0, "build": 0, "craft": 0, "haul": 0}
		sv._cancel_job()
	strip_tools(w, "PRY")
	var crate: Vector2i = map.nearest_passable(w.base_center + Vector2i(5, 3))
	map.set_furn(crate, "f_crate_c")
	var store: Vector2i = map.nearest_passable(w.base_center + Vector2i(-4, -2))
	map.add_item(store, {"id": "crowbar", "n": 1})
	a.position = map.center(map.nearest_passable(w.base_center))
	check("no prying tool carried at first", not a.has_item("crowbar"))
	a.give_order(Jobs.OrderJob.new("pry", crate))
	var saw := {"carry": false}
	await ticks(w, 300, func():
		if a.has_item("crowbar"):
			saw.carry = true
		return map.furn_id(crate) != "f_crate_c")
	check("the survivor fetched the crowbar", saw.carry)
	check("and pried the crate open", map.furn_id(crate) != "f_crate_c", map.furn_id(crate))
	var it = null
	for x in a.inventory:
		if x.id == "crowbar":
			it = x
	check("the fetched crowbar is marked to go back", it != null and it.get("auto_tool", false), it)
	await ticks(w, 300, func(): return not a.has_item("crowbar"))
	check("with nothing else to do, it goes back", not a.has_item("crowbar"), a.job_text)
	check("back where it came from", map.count_at(store, "crowbar") == 1, map.count_at(store, "crowbar"))
	# a tool you hand them (picked up by order, then wielded) stays
	a.give_order(Jobs.OrderJob.new("pickup", store, "crowbar"))
	await ticks(w, 200, func(): return a.has_item("crowbar"))
	var k: int = -1
	for i in a.inventory.size():
		if a.inventory[i].id == "crowbar":
			k = i
	check("picked up by order: not marked", k >= 0 and not a.inventory[k].get("auto_tool", false))
	await ticks(w, 120)
	check("and it stays with them", a.has_item("crowbar"))
	# on a raid: no fetching (the order just fails without a tool)
	finish()
