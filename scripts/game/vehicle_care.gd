## Repairing and taking apart whole vehicles: the Vehicles
## screen's "Repair all" and "Deconstruct", and parking zones that do it by
## themselves. Each part is a mechanic task on the vehicle's queue with
## CBN's own requirements (a part's "requirements": repair / removal).
## CBN can't repair a broken part: it's replaced (taken off, a new one put
## on, if there's one in storage).
extends RefCounted

const V = preload("res://scripts/vehicles/vehicles.gd")


static func _queued(vh, p, what: String) -> bool:
	return vh.tasks.any(func(t): return t.part_ref == p and t.what == what)


static func _queued_install(vh, pid: String, m: Vector2i) -> bool:
	return vh.tasks.any(func(t): return t.what == "install" and t.pid == pid and t.mount == m)


## Damaged parts: [part], broken ones: [part].
static func damage(vh) -> Dictionary:
	var dmg: Array = []
	var brk: Array = []
	for p in vh.parts:
		if vh.broken(p):
			brk.append(p)
		elif float(p.hp) < V.durability(p.id):
			dmg.append(p)
	return {"damaged": dmg, "broken": brk}


## Queues a repair for every damaged part, and a replacement for every broken
## one. Returns how many tasks were added.
static func queue_repair_all(world, vh) -> int:
	var n := 0
	var d := damage(vh)
	for p in d.damaged + d.broken:
		n += queue_repair(world, vh, p)
	return n


## Queues one part's repair: a damaged part is mended, a broken one replaced.
## Returns how many tasks were added (none if it's intact or already queued).
static func queue_repair(world, vh, p) -> int:
	var n := 0
	if vh.broken(p):
		if not _queued(vh, p, "remove"):
			world.queue_vehicle_task(vh, "remove", p.id, p.mount, p)
			n += 1
		if not _queued_install(vh, str(p.id), p.mount):
			world.queue_vehicle_task(vh, "install", str(p.id), p.mount)
			n += 1
	elif float(p.hp) < V.durability(p.id) and not _queued(vh, p, "repair") and not _queued(vh, p, "remove"):
		world.queue_vehicle_task(vh, "repair", p.id, p.mount, p)
		n += 1
	return n


## Queues every part's removal (the mechanics take off what they can, the
## frame last): the vehicle ends up as parts and scrap.
static func queue_deconstruct(world, vh) -> int:
	var n := 0
	for t in vh.tasks.duplicate():
		if t.what in ["repair", "install"] and t.builder == null:
			world.cancel_blueprint(t)
			vh.tasks.erase(t)
	for p in vh.parts:
		if not _queued(vh, p, "remove"):
			world.queue_vehicle_task(vh, "remove", p.id, p.mount, p)
			n += 1
	return n


## What fixing it all takes, by CBN's numbers: "12 parts: 3 h 20 m; welder,
## 8 steel chunks…" (for a tooltip).
static func repair_summary(_world, vh) -> String:
	var d := damage(vh)
	if d.damaged.is_empty() and d.broken.is_empty():
		return Lang.t("Nothing to repair.")
	var secs := 0.0
	var comps := {}
	var quals := {}
	var Req = load("res://scripts/core/requirements.gd")
	for e in [["repair", d.damaged], ["removal", d.broken], ["install", d.broken]]:
		for p in e[1]:
			var r: Dictionary = V.requirements(str(p.id), e[0])
			secs += float(r.get("time", 0.0))
			for alts in r.req.get("components", []):
				if not alts.is_empty():
					var a: Array = alts[0]
					comps[str(a[0])] = int(comps.get(str(a[0]), 0)) + int(a[1])
			for alts in r.req.get("qualities", []):
				for q in alts:
					quals[str(q.id)] = maxi(int(quals.get(str(q.id), 0)), int(q.level))
	var bits: PackedStringArray = []
	for q in quals:
		bits.append("%s %d" % [Req.quality_name(q), quals[q]])
	for c in comps:
		bits.append("%d %s" % [comps[c], Content.item_name(c, comps[c])])
	return Lang.t("%d damaged, %d broken (replaced): about %s of work.\nNeeds: %s") % [d.damaged.size(), d.broken.size(), _hm(secs), ", ".join(bits) if not bits.is_empty() else "nothing"]


static func _hm(s: float) -> String:
	var m := int(s / 60.0)
	return "%d h %d m" % [m / 60, m % 60] if m >= 60 else "%d m" % maxi(1, m)
