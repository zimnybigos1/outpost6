## Colony jobs. Survivors ask the Manager for work in the order of their
## task priorities; a job is a small state machine stepped every tick.
extends RefCounted
const Prof = preload("res://scripts/core/prof.gd")

const Sfx = preload("res://scripts/core/sfx.gd")

const Paint = preload("res://scripts/vehicles/paint.gd")
const Grid = preload("res://scripts/game/grid.gd")
const Req = preload("res://scripts/core/requirements.gd")
const Devices = preload("res://scripts/game/devices.gd")
const Books = preload("res://scripts/game/books.gd")
const Fire = preload("res://scripts/game/fire.gd")
const Supplies = preload("res://scripts/game/supplies.gd")
const Construction = preload("res://scripts/game/construction.gd")
const ItemGroups = preload("res://scripts/core/itemgroups.gd")
const Units = preload("res://scripts/core/units.gd")
const Disassembly = preload("res://scripts/game/disassembly.gd")
const Gunmods = preload("res://scripts/game/gunmods.gd")
const TileActions = preload("res://scripts/game/tile_actions.gd")
const NpcAi = preload("res://scripts/game/npc_ai.gd")
const Farming = preload("res://scripts/game/farming.gd")
const VParts = preload("res://scripts/vehicles/vehicles.gd")
const VSys = preload("res://scripts/vehicles/vehicle_systems.gd")
const Butchery = preload("res://scripts/game/butchery.gd")
const Recreation = preload("res://scripts/game/recreation.gd")
const Surgery = preload("res://scripts/game/surgery.gd")
const Bionics = preload("res://scripts/game/bionics.gd")
const Power = preload("res://scripts/game/power.gd")

const RUNNING := 0
const DONE := 1
const FAILED := 2
const MOVING := 0
const ARRIVED := 1


# ------------------------------------------------------------- blueprint

class Blueprint extends RefCounted:
	var cell := Vector2i.ZERO
	var group := ""
	var chain: Array = []
	var step := 0
	var req := {}
	var choice := {}       # component group index -> alternative index
	var delivered := {}    # item id -> count
	var incoming := {}     # item id -> count being hauled
	var charge := 0.0      # kJ in the battery cells delivered: a battery built from them keeps it
	var progress := 0.0
	var builder = null
	var cooldown := 0.0
	var merged := {}

	func con() -> Dictionary:
		if step < 0 or step >= chain.size():
			return {}
		return Content.constructions.get(chain[step], {})

	## All remaining steps are built as one job (see Construction.merge).
	func setup_step() -> void:
		merged = Construction.merge(chain.slice(step))
		req = {"components": merged.components, "tools": merged.tools, "qualities": merged.qualities}
		choice = {}
		progress = 0.0

	func total_time() -> float:
		return float(merged.get("time", Construction.time_s(con())))

	func skills() -> Array:
		return merged.get("skills", con().get("required_skills", []))

	func label() -> String:
		return Construction.group_name(group)

	## Missing materials as [[group_index, item_id, count]], choosing
	## alternatives that the base actually has.
	func needs(map) -> Array:
		var out: Array = []
		for gi in req.components.size():
			var alts: Array = req.components[gi]
			var ai := -1
			if choice.has(gi):
				ai = choice[gi]
			else:
				var best_free := -1
				for k in alts.size():
					var a: Array = alts[k]
					if delivered.get(a[0], 0) > 0:
						ai = k
						break
					var f: int = map.total_free(a[0])
					if f >= a[1]:
						ai = k
						break
					if f > best_free:
						best_free = f
						ai = k
			var alt: Array = alts[ai]
			var missing: int = alt[1] - delivered.get(alt[0], 0) - incoming.get(alt[0], 0)
			if missing > 0:
				out.append([gi, ai, alt[0], missing])
		return out

	func materials_complete() -> bool:
		for gi in req.components.size():
			if not choice.has(gi):
				return false
			var alt: Array = req.components[gi][choice[gi]]
			if delivered.get(alt[0], 0) < alt[1]:
				return false
		return true

	func consume() -> void:
		for gi in req.components.size():
			var alt: Array = req.components[gi][choice[gi]]
			delivered[alt[0]] = delivered.get(alt[0], 0) - alt[1]
			if delivered[alt[0]] <= 0:
				delivered.erase(alt[0])

	## What the job doing it is called ("Building a wall").
	func work_label() -> String:
		return tr("Building %s") % label()

	func final_result() -> String:
		var s := {"ter": "", "furn": ""}
		for id in chain:
			s = Construction.post_state(Content.constructions[id], s)
		return s.furn if s.furn != "" else s.ter


# ------------------------------------------------------------ craft batch


## Mechanic work queued on a vehicle (the Vehicles screen): install, remove
## or repair a part, or fill its tanks. It's a blueprint at the tile the
## part is over, so haulers bring what it needs (the part's item, welding
## supplies, fuel) and a Mechanic with the skills and tools does it.
class VehicleTask extends Blueprint:
	var veh
	var what := "install"
	var pid := ""
	var mount := Vector2i.ZERO
	var part_ref = null
	var info := {}
	var fuel_id := ""

	func setup_task(v, kind: String, part_id: String, m: Vector2i, pref = null, amount: int = 0) -> void:
		veh = v
		what = kind
		pid = part_id
		mount = m
		part_ref = pref
		if kind == "refuel":
			fuel_id = part_id
			info = {"skills": [], "time": 300.0, "req": {"components": [[[part_id, amount]]], "tools": [], "qualities": []}}
		else:
			info = VParts.requirements(pid, {"install": "install", "remove": "removal", "repair": "repair"}.get(kind, kind))
			if kind != "remove" and "NEEDS_JACKING" in VParts.flags(pid):
				var lvl: int = max(1, int(ceil(v.stats().mass / 1000.0)))
				info.req.qualities = info.req.qualities + [[{"id": "JACK", "level": lvl}]]
			if kind == "remove" and info.req.components.size() > 0:
				info.req.components = []   # (nothing goes into taking it off)
		req = {"components": info.req.components, "tools": info.req.tools, "qualities": info.req.qualities}
		merged = {"time": float(info.time), "skills": info.skills}
		choice = {}
		progress = 0.0
		cell = v.mount_cell(m)

	func label() -> String:
		var vn: String = veh.vname if veh != null and is_instance_valid(veh) else "vehicle"
		match what:
			"install":
				return tr("%s on the %s") % [VParts.pname(pid), vn]
			"remove":
				return tr("%s off the %s") % [VParts.pname(pid), vn]
			"repair":
				return tr("%s on the %s") % [VParts.pname(pid), vn]
			_:
				return tr("fuel for the %s") % vn

	func work_label() -> String:
		return {"install": tr("Installing "), "remove": tr("Taking "), "repair": tr("Repairing "), "refuel": tr("Filling up with ")}.get(what, "") + label()

	func total_time() -> float:
		return float(info.get("time", 1800.0))

	func skills() -> Array:
		return info.get("skills", [])

	func final_result() -> String:
		return ""

	## Where to stand for it: a tile they can get to next to the part, or
	## (inside a closed-up vehicle) one tile further out.
	func work_spot(s) -> Vector2i:
		var map = s.world.map
		var best := Vector2i(-1, -1)
		var bd := INF
		# (the part's tile follows the vehicle if it has moved since
		# the job was queued, and a part deep inside a big vehicle is worked
		# on from further away, or from its own tile, rather than never)
		if veh != null and is_instance_valid(veh) and veh.mount_cell(mount) != cell:
			cell = veh.mount_cell(mount)
		for r in [1, 2, 3, 4, 0]:
			for dy in range(-r, r + 1):
				for dx in range(-r, r + 1):
					if maxi(absi(dx), absi(dy)) != r:
						continue
					var c: Vector2i = cell + Vector2i(dx, dy)
					if not map.in_bounds(c) or not map.passable_s(c) or map.veh_block.has(map.idx(c)):
						continue
					var d: float = Vector2(dx, dy).length() * 3.0 + Vector2(c - s.cell()).length() * 0.1
					if d >= bd:
						continue
					if c != s.cell() and map.path(map.astar_s, s.cell(), c).is_empty():
						continue
					bd = d
					best = c
			if best.x >= 0:
				return best
		return best

	## Out on a raid there are no haulers: the mechanic uses what they carry.
	func supply_from(s) -> void:
		for gi in req.components.size():
			if choice.has(gi):
				continue
			for k in req.components[gi].size():
				var a: Array = req.components[gi][k]
				var have := 0
				for it in s.inventory:
					have += Supplies.units(it, a[0])
				if have >= int(a[1]):
					s.remove_items(a[0], int(a[1]))
					choice[gi] = k
					delivered[a[0]] = delivered.get(a[0], 0) + int(a[1])
					break

	## "" if it can be done now, else why not.
	func why_not() -> String:
		if veh == null or not is_instance_valid(veh):
			return tr("the vehicle is gone")
		if absf(veh.v) > 0.1 or veh.driver != null or veh.dragger != null:
			return tr("it is moving")
		match what:
			"install":
				return veh.can_install(pid, mount)
			"remove":
				var i: int = veh.parts.find(part_ref)
				return tr("already off") if i < 0 else veh.can_remove(i)
			"repair":
				if veh.parts.find(part_ref) < 0:
					return tr("already off")
				if float(part_ref.hp) >= VParts.durability(part_ref.id):
					return tr("not damaged")
		return ""

	func status(_map) -> String:
		var w := why_not()
		if w != "":
			return tr("waiting: ") + w
		if builder != null:
			return tr("%s at work (%d%%)") % [builder.sname, int(100.0 * progress / max(1.0, total_time()))]
		if not materials_complete():
			return tr("waiting for materials")
		# (why nobody's doing it, not just "waiting")
		var wd = veh.world if veh != null and is_instance_valid(veh) else null
		if wd != null and wd.jobs != null:
			var al: Array = wd.survivors.filter(func(x): return x.alive and not x.get("on_expedition"))
			if not al.is_empty():
				var rs: Array = skills()
				if not al.any(func(x): return wd.jobs.skills_ok(x, rs)):
					return tr("needs %s") % ", ".join(rs.map(func(r): return "%s %d" % [Content.tr_name(Content.skills.get(str(r[0]), {}).get("name", str(r[0]))), int(r[1])]))
				if not al.any(func(x): return wd.jobs.tools_obtainable(x, req.qualities, req.tools, wd.map_qualities(), wd.map_tools())):
					var need: Array = []
					for g in req.qualities:
						if not g.is_empty():
							need.append("%s %d" % [Req.quality_name(str(g[0].get("id", ""))), int(g[0].get("level", 1))])
					for g in req.tools:
						if not g.is_empty():
							need.append(Content.item_name(str(g[0][0]) if typeof(g[0]) == TYPE_ARRAY else str(g[0])))
					return tr("needs tools: ") + ", ".join(need)
				if not al.any(func(x): return wd.work_light_ok(x, cell)):
					return tr("too dark to work on it")
				if not al.any(func(x): return int(x.priorities.get("mechanic", 0)) > 0):
					return tr("no survivor has the Mechanic task")
		return tr("waiting for a mechanic")

class Batch extends RefCounted:
	var recipe_id := ""
	var dis_id := ""       # set: take this item apart instead of crafting
	var mode := "count"    # "count" (craft X), "max" (as many as possible), "until" (until X in base)
	var target := 1
	var done := 0
	var allowed: Array = []   # survivor names; empty = anyone
	var worker = null
	var status := "Waiting"
	var finished := false

	func recipe() -> Dictionary:
		if dis_id != "":
			return Disassembly.recipe_for(dis_id)
		return Content.recipes.get(recipe_id, {})

	func result_id() -> String:
		if dis_id != "":
			return dis_id
		return str(recipe().get("result", ""))

	func allows(s) -> bool:
		return allowed.is_empty() or s.sname in allowed

	func satisfied(world) -> bool:
		match mode:
			"count":
				return done >= target
			"until":
				return world.count_in_base(result_id()) >= target
		return finished

	func describe() -> String:
		var n := Content.item_name(result_id(), 2)
		if dis_id != "":
			return "%s %s  %d / %d" % [tr("Cut up") if Disassembly.is_salvage(dis_id) else tr("Take apart"), n, done, target]
		match mode:
			"count":
				return "%s  %d / %d" % [n, done, target]
			"until":
				return tr("%s  until %d in stock") % [n, target]
		return tr("%s  as many as possible (%d)") % [n, done]


# ----------------------------------------------------------------- jobs

class Job extends RefCounted:
	var label := "Working"
	var kind := ""
	var phase := 0
	var reservations: Array = []   # [cell, id, n]

	func step(_s, _dt: float) -> int:
		return FAILED

	func finish(s, _result: int) -> void:
		release(s)

	func reserve(map, c: Vector2i, id: String, n: int) -> void:
		map.reserve(c, id, n)
		reservations.append([c, id, n])

	func unreserve_one(map, c: Vector2i, id: String) -> void:
		for i in reservations.size():
			var r: Array = reservations[i]
			if r[0] == c and r[1] == id:
				map.reserve(c, id, -r[2])
				reservations.remove_at(i)
				return

	func release(s) -> void:
		for r in reservations:
			s.world.map.reserve(r[0], r[1], -r[2])
		reservations.clear()


## Fetches tools for a list of quality groups and tool groups into the
## survivor's inventory. Qualities already provided by a workbench count.
class ToolFetch extends RefCounted:
	var quals: Array
	var tools: Array
	var bench_q: Dictionary
	var bench_tools: Array
	var source := {}
	var stand := Vector2i(-1, -1)

	func _init(q: Array, t: Array, bq: Dictionary = {}, bt: Array = []) -> void:
		quals = q
		tools = t
		bench_q = bq
		bench_tools = bt

	func missing(s) -> Array:
		for g in quals:
			var ok := false
			for q in g:
				if s.quality_level(q.id) >= q.level or int(bench_q.get(q.id, -999)) >= q.level:
					ok = true
					break
			if not ok:
				return ["q", g]
		for g in tools:
			var ok := false
			for t in g:
				if Power.alt_ready(s.world, s, str(t[0]), int(t[1]) if t.size() > 1 else -1, bench_tools):
					ok = true
					break
			if not ok:
				return ["t", g]
		return []

	## RUNNING while walking to a tool, DONE when everything is in hand.
	func step(job, s, dt: float) -> int:
		var m := missing(s)
		if m.is_empty():
			return DONE
		var map = s.world.map
		if source.is_empty():
			source = s.world.jobs.find_tool_source(s, m[0], m[1])
			if source.is_empty():
				return FAILED
			if not source.get("have", false):
				job.reserve(map, source.cell, source.id, 1)
			stand = source.cell if map.passable_s(source.cell) and not map.is_hazard(source.cell) else map.adjacent_standable(source.cell, s.cell())
		if source.get("have", false) or source.get("got", false):
			# the tool's in hand but flat: a charged cell (or fuel) for it
			return _power_step(job, s, dt)
		var r: int = s.go_to(stand, dt)
		if r == FAILED:
			job.unreserve_one(map, source.cell, source.id)
			source = {}
			return FAILED
		if r == ARRIVED:
			job.unreserve_one(map, source.cell, source.id)
			var got: Array = _take_best(map, source.cell, source.id)
			for it in got:
				# fetched by the survivor on their own: put back when no longer needed
				if not s.has_item(it.id):
					it["auto_tool"] = true
					it["from"] = [source.cell.x, source.cell.y]
					it["using"] = true   # (for the job: doesn't take pack room)
				s.inventory_add(it)
			if not got.is_empty():
				Game.note("other", tr("%s picks up a %s.") % [s.sname, Content.item_name(source.id)], Color(0.7, 0.7, 0.65))
			if source.has("power") and not got.is_empty():
				source["got"] = true
				stand = Vector2i(-1, -1)
				return RUNNING
			source = {}
		return RUNNING

	## The instance of `id` on the tile with the most charge (or any).
	func _take_best(map, c: Vector2i, id: String) -> Array:
		if not Power.powered(id) and not Power.is_cell(id):
			return map.take(c, id, 1)
		var best = null
		for it in map.items_at(c):
			if it.id == id and (best == null or Power.charge(it) > Power.charge(best)):
				best = it
		if best != null and map.take_inst(c, best):
			return [best]
		return map.take(c, id, 1)

	## Go and get the charge for a flat tool: a charged cell put in it (the
	## flat one left where the charged one was, a charger as like as not), or
	## fuel poured into it.
	func _power_step(_job, s, dt: float) -> int:
		var map = s.world.map
		var pw: Dictionary = source.power
		if stand.x < 0:
			stand = pw.cell if map.passable_s(pw.cell) and not map.is_hazard(pw.cell) else map.adjacent_standable(pw.cell, s.cell())
			if stand.x < 0:
				source = {}
				return FAILED
		var r: int = s.go_to(stand, dt)
		if r == FAILED:
			source = {}
			return FAILED
		if r != ARRIVED:
			return RUNNING
		var tool = null
		for it in s.inventory:
			if it.id == source.id and (tool == null or Power.charge(it) < Power.charge(tool)):
				tool = it
		if tool == null:
			source = {}
			return FAILED
		if pw.kind == "cell":
			var cell = null
			for it in map.items_at(pw.cell):
				if it.id == pw.id and Power.charge(it) >= int(pw.n) and (cell == null or Power.charge(it) > Power.charge(cell)):
					cell = it
			if cell == null or not map.take_inst(pw.cell, cell):
				source = {}
				return FAILED
			var old: Dictionary = Power.put_cell(tool, cell)
			if not old.is_empty():
				map.add_item(pw.cell, old)
			Game.note("other", tr("%s puts a charged %s in the %s.") % [s.sname, Content.item_name(pw.id), Content.item_name(source.id)], Color(0.7, 0.7, 0.65))
		else:
			var room: int = Power.capacity(tool) - Power.charge(tool)
			var got: Array = map.take(pw.cell, pw.id, mini(room, int(pw.n)), false)
			var n := 0
			for g in got:
				n += int(g.n)
			tool["loaded"] = Power.charge(tool) + n
			Game.note("other", tr("%s fills the %s with %s.") % [s.sname, Content.item_name(source.id), Content.item_name(pw.id)], Color(0.7, 0.7, 0.65))
		source = {}
		return RUNNING


class HaulJob extends Job:
	var bp
	var item_id := ""
	var count := 0
	var src := Vector2i.ZERO
	var src_stand := Vector2i.ZERO
	var dst_stand := Vector2i.ZERO

	func _init(b, id: String, n: int, c: Vector2i) -> void:
		bp = b
		item_id = id
		count = n
		src = c
		kind = "haul"
		label = tr("Hauling %s") % Content.item_name(id, n)

	func step(s, dt: float) -> int:
		var map = s.world.map
		if not s.world.blueprints.has(bp):
			return FAILED
		match phase:
			0:
				src_stand = src if map.passable_s(src) and not map.is_hazard(src) else map.adjacent_standable(src, s.cell())
				phase = 1
			1:
				var r: int = s.go_to(src_stand, dt)
				if r == FAILED:
					return FAILED
				if r == ARRIVED:
					unreserve_one(map, src, item_id)
					var got: Array = map.take(src, item_id, count)   # (a liquid: in its containers)
					var n := 0
					for it in got:
						n += Supplies.units(it, item_id)
						s.carrying.append(it)
					bp.incoming[item_id] = bp.incoming.get(item_id, 0) - (count - n)
					count = n
					if n == 0:
						return FAILED
					dst_stand = bp.work_spot(s) if bp is VehicleTask else map.adjacent_standable(bp.cell, s.cell())
					if map.passable_s(bp.cell) and map.move_cost(bp.cell) > 0 and not (bp is VehicleTask):
						dst_stand = bp.cell
					if dst_stand.x < 0:
						return FAILED
					phase = 2
			2:
				var r: int = s.go_to(dst_stand, dt)
				if r == FAILED:
					return FAILED
				if r == ARRIVED:
					var n := 0
					if Supplies.is_liquid(item_id):
						# poured in; the containers are put down here (haulers take them back)
						var want: int = count
						var empties: Array = []
						for it in s.carrying.duplicate():
							if Supplies.units(it, item_id) <= 0:
								continue
							s.carrying.erase(it)
							var tmp: Array = [it]
							n += int(Supplies.drain(tmp, item_id, max(0, want - n)).n)
							empties.append_array(tmp)
						map.add_items(map.nearest_passable(dst_stand), empties)
					else:
						for it in s.carrying:
							if it.id == item_id:
								n += it.n
								if Power.is_cell(str(it.id)):
									bp.charge += float(Power.charge(it))
						s.carrying = s.carrying.filter(func(it): return it.id != item_id)
					bp.delivered[item_id] = bp.delivered.get(item_id, 0) + n
					bp.incoming[item_id] = bp.incoming.get(item_id, 0) - count
					count = 0
					return DONE
		return RUNNING

	func finish(s, result: int) -> void:
		release(s)
		if count > 0 and bp != null:
			bp.incoming[item_id] = max(0, bp.incoming.get(item_id, 0) - count)
		if result != DONE:
			s.drop_carrying()


class BuildJob extends Job:
	var bp
	var fetch
	var stand := Vector2i(-1, -1)
	var _snd_t := 0.0

	## What it sounds like (CBN tool sounds): a torch for welding, a saw, a
	## shovel for digging, else a hammer.
	func _build_sound(_s) -> String:
		var qs: Array = []
		for g in bp.req.qualities:
			for q in g:
				qs.append(str(q.get("id", "")))
		if "WELD" in qs or "GLARE" in qs:
			return "oxytorch"
		if "DIG" in qs:
			return "shovel"
		if "SAW_M" in qs or "SAW_M_FINE" in qs:
			return "hacksaw"
		if "PRY" in qs:
			return "crowbar"
		return "hammer"

	func _init(b) -> void:
		bp = b
		kind = "mechanic" if b is VehicleTask else "build"
		label = b.work_label()
		fetch = null

	func step(s, dt: float) -> int:
		var world = s.world
		if not world.blueprints.has(bp):
			return FAILED
		if fetch == null:
			# tools from furniture and terrain count anywhere on the map, as for crafting
			fetch = ToolFetch.new(bp.req.qualities, bp.req.tools, world.map_qualities(), world.map_tools())
		match phase:
			0:
				var r: int = fetch.step(self, s, dt)
				if r == FAILED:
					return FAILED
				if r == DONE:
					stand = bp.work_spot(s) if bp is VehicleTask else world.map.adjacent_standable(bp.cell, s.cell())
					if stand.x < 0:
						return FAILED
					phase = 1
			1:
				var r: int = s.go_to(stand, dt)
				if r == FAILED:
					return FAILED
				if r == ARRIVED:
					phase = 2
			2:
				s.face_toward(world.map.center(bp.cell))
				var rsk: Array = bp.skills()
				var need: float = bp.total_time() * s.work_time_factor(rsk)
				bp.progress += dt * Game.clock_scale
				s.doing = true
				# learning by doing: a little practice for every minute of work
				var mins: float = dt * Game.clock_scale / 60.0
				if rsk.is_empty():
					# (work on a vehicle teaches Mechanics, as in CBN, even work
					# that needs none: otherwise a colony with no mechanic would
					# never learn it and could never take a car apart)
					s.practice("mechanics" if bp is VehicleTask else "fabrication", mins * 0.4)
				for rs in rsk:
					s.practice(str(rs[0]), mins * (0.4 + 0.1 * int(rs[1])))
				label = "%s (%d%%)" % [bp.work_label(), int(100.0 * bp.progress / max(1.0, need))]
				s.working = true
				_snd_t -= dt
				if _snd_t <= 0.0:
					_snd_t = randf_range(1.4, 2.4)
					Sfx.tool(world.map.center(bp.cell), _build_sound(s), 60.0, 300)
				if bp.progress >= need:
					for rs in rsk:
						s.practice(str(rs[0]), 10 + 4 * int(rs[1]))
					if rsk.is_empty() and bp is VehicleTask:
						s.practice("mechanics", 10)
					Power.use_tools(world, s, bp.req.tools)
					world.finish_blueprint_step(bp)
					return DONE
		return RUNNING

	func finish(s, result: int) -> void:
		release(s)
		s.working = false
		if bp != null and bp.builder == s:
			bp.builder = null
			if result == FAILED:
				bp.cooldown = 8.0


## Demolish (deconstruct or smash) and chop tree orders.
## Using an item that takes a while: playing an instrument or a
## handheld game, cranking a hand-crank charger.
class UseItemJob extends Job:
	var item: Dictionary
	var idx := 0
	var _snd_t := 0.0
	var work := 0.0
	var need := 60.0

	func _init(it: Dictionary, i: int) -> void:
		item = it
		idx = i
		kind = "order"
		label = tr("Using the %s") % Content.item_name(it.id)

	func step(s, dt: float) -> int:
		var UA = load("res://scripts/game/use_actions.gd")
		if not (s.inventory.any(func(x): return is_same(x, item)) or s.worn.any(func(x): return is_same(x, item)) or s.carrying.any(func(x): return is_same(x, item))):
			return FAILED
		if phase == 0:
			var why: String = UA.activity_why_not(s, item, idx)
			if why != "":
				Game.note("other", tr("%s cannot: %s.") % [s.sname, why], Color(1, 0.75, 0.5))
				return FAILED
			need = UA.activity_secs(item, idx)
			phase = 1
		s.moving = false
		s.working = true
		work += dt * Game.clock_scale
		s.doing = true
		label = tr("Using the %s (%d%%)") % [Content.item_name(item.id), int(100.0 * work / maxf(1.0, need))]
		# an instrument being played (CBN: musical_instrument <item>, or
		# musical_instrument_bad when it doesn't go well)
		_snd_t -= dt
		if _snd_t <= 0.0:
			_snd_t = randf_range(2.5, 4.0)
			var uas: Array = load("res://scripts/game/use_actions.gd")._uas(item.id)
			if idx < uas.size() and str(uas[idx].get("type", "")) == "musical_instrument":
				var bad: bool = randf() < clampf(0.45 - 0.04 * float(s.pe) - 0.03 * float(s.skill("speech")), 0.05, 0.5)
				Sound.play("musical_instrument_bad" if bad else "musical_instrument", str(item.id), s.position, 80.0, 2000)
		if work >= need:
			var msg: String = UA.activity_done(s, item, idx, work)
			if msg != "":
				Game.note("other", msg, Color(0.75, 0.9, 0.7), s.cell())
			return DONE
		return RUNNING

	func finish(s, result: int) -> void:
		s.working = false
		# cranked or played part of the way: that part counts
		if result != DONE and phase == 1 and work >= 60.0 and (s.inventory.any(func(x): return is_same(x, item)) or s.worn.any(func(x): return is_same(x, item)) or s.carrying.any(func(x): return is_same(x, item))):
			var msg: String = load("res://scripts/game/use_actions.gd").activity_done(s, item, idx, work)
			if msg != "":
				Game.note("other", msg, Color(0.75, 0.9, 0.7), s.cell())


## Playing an instrument that's lying somewhere (the context menu's "Play"):
## pick it up, then play it as from the inventory (UseItemJob).
class PlayFromJob extends Job:
	var src := Vector2i.ZERO
	var item_id := ""
	var inner = null

	func _init(c: Vector2i, id: String) -> void:
		src = c
		item_id = id
		kind = "order"
		label = tr("Fetching the %s") % Content.item_name(id)

	static func instrument_idx(id: String) -> int:
		var uas: Array = load("res://scripts/game/use_actions.gd")._uas(id)
		for i in uas.size():
			if str(uas[i].get("type", "")) == "musical_instrument":
				return i
		return -1

	func step(s, dt: float) -> int:
		if inner != null:
			var r2: int = inner.step(s, dt)
			label = inner.label
			return r2
		var map = s.world.map
		var stand: Vector2i = src if map.passable_s(src) and map.move_cost(src) > 0 else map.adjacent_standable(src, s.cell())
		var r: int = s.go_to(stand, dt)
		if r == FAILED:
			return FAILED
		if r == ARRIVED:
			var got: Array = map.take(src, item_id, 1)
			if got.is_empty():
				return FAILED
			for it in got:
				it["using"] = true   # (in their hands, not packed: put down after)
			s.carrying.append_array(got)
			inner = UseItemJob.new(got[0], instrument_idx(item_id))
			inner.kind = "order"
		return RUNNING

	func finish(s, result: int) -> void:
		if inner != null:
			inner.finish(s, result)
		s.drop_carrying()


## Butchering one corpse: get a butchering tool (and a rope for a tree),
## go to the corpse, carry it to the rack if that's the plan, then cut it up.
class ButcherJob extends Job:
	var src: Vector2i
	var cid: String
	var mode: String
	var spot: Vector2i
	var at := Vector2i(-1, -1)   # where it's being cut up
	var fetch
	var work := 0.0
	var need := 60.0
	var carried = null

	func _init(c: Vector2i, id: String, m: String, sp: Vector2i, quals: Array, rope: bool) -> void:
		src = c
		cid = id
		mode = m
		spot = sp
		kind = "butcher"
		fetch = ToolFetch.new(quals, [Butchery.ROPES.map(func(r): return [r, 1])] if rope else [])
		label = tr("Butchering a %s") % Content.item_name(cid)

	func step(s, dt: float) -> int:
		var world = s.world
		var map = world.map
		match phase:
			0:
				var r: int = fetch.step(self, s, dt)
				if r == FAILED:
					return FAILED
				if r == DONE:
					phase = 1
			1:
				if map.count_at(src, cid) <= 0:
					return FAILED
				var stand: Vector2i = src if map.passable_s(src) and not map.is_hazard(src) else map.adjacent_standable(src, s.cell())
				var r: int = s.go_to(stand, dt)
				if r == FAILED:
					return FAILED
				if r == ARRIVED:
					if spot != src:
						# carry it over to the rack (or the tree)
						unreserve_one(map, src, cid)
						var got: Array = map.take(src, cid, 1)
						if got.is_empty():
							return FAILED
						carried = got[0]
						s.carrying.append(carried)
						label = tr("Carrying a %s to butcher") % Content.item_name(cid)
						phase = 2
					else:
						at = src
						_start(s)
						phase = 3
			2:
				var r: int = s.go_to(spot, dt)
				if r == FAILED:
					return FAILED
				if r == ARRIVED:
					s.carrying.erase(carried)
					map.add_item(spot, carried)
					carried = null
					at = _where_it_went(map, spot)
					if at.x < 0:
						return FAILED
					world.mark_butcher(at, cid, true)
					reserve(map, at, cid, 1)
					_start(s)
					phase = 3
			3:
				if map.count_at(at, cid) <= 0:
					return FAILED
				s.face_toward(map.center(at))
				s.working = true
				work += dt * Game.clock_scale
				s.doing = true
				label = "%s a %s (%d%%)" % [tr("Butchering") if mode == "full" else tr("Quickly butchering"), Content.item_name(cid), int(100.0 * work / need)]
				if work >= need:
					_done(s)
					return DONE
		return RUNNING

	func _start(s) -> void:
		need = Butchery.time_s(cid, mode == "full", s.quality_level("BUTCHER"))

	func _where_it_went(map, c: Vector2i) -> Vector2i:
		for r in range(0, 3):
			for dy in range(-r, r + 1):
				for dx in range(-r, r + 1):
					var n: Vector2i = c + Vector2i(dx, dy)
					if map.in_bounds(n) and map.count_at(n, cid) > 0:
						return n
		return Vector2i(-1, -1)

	func _done(s) -> void:
		var world = s.world
		var map = world.map
		unreserve_one(map, at, cid)
		if map.take(at, cid, 1).is_empty():
			return
		var full: bool = mode == "full"
		var got: Array = Butchery.drops(cid, full, s.skill("survival"), float(s.dx), s.quality_level("BUTCHER"), world.rng)
		var names: PackedStringArray = []
		for d in got:
			# (CBN: a drop counted by charges comes as that many charges)
			map.add_item(at, {"id": str(d[0]), "n": int(d[1])} if Content.is_charged(str(d[0])) else ItemGroups.make(str(d[0]), int(d[1])))
			names.append("%d %s" % [int(d[1]), Content.item_name(str(d[0]), int(d[1]))])
		if map.count_at(at, cid) <= 0:
			world.mark_butcher(at, cid, false)
		s.practice("survival", Butchery.practice_xp(cid, full))
		Game.note("other", "%s %s a %s: %s." % [s.sname, "butchers" if full else tr("quickly butchers"), Content.item_name(cid), ", ".join(names) if not names.is_empty() else tr("nothing worth keeping")],
			Color(0.8, 0.75, 0.65), at)

	func finish(s, _result: int) -> void:
		release(s)
		s.working = false
		if carried != null and carried in s.carrying:
			# put down where they are: still to be butchered
			s.carrying.erase(carried)
			s.world.map.add_item(s.cell(), carried)
			var w2 = _where_it_went(s.world.map, s.cell())
			if w2.x >= 0:
				s.world.mark_butcher(w2, cid, true)
		carried = null


class DesignationJob extends Job:
	var d: Dictionary
	var _noise_t := 0.0
	var _snd_t := 0.0
	var fetch
	var stand := Vector2i(-1, -1)
	var work := 0.0
	var need := 60.0

	func _init(des: Dictionary, quals: Array, need_s: float) -> void:
		d = des
		kind = "designation"
		need = need_s
		label = _verb()
		fetch = ToolFetch.new(quals, [])

	func _verb() -> String:
		if TileActions.VERB.has(d.kind):
			return tr(TileActions.VERB[d.kind])
		return {"chop": tr("Chopping a tree"), "mine": tr("Mining")}.get(d.kind, "Deconstructing")

	func step(s, dt: float) -> int:
		var world = s.world
		if not world.designations.has(d.idx):
			return FAILED
		match phase:
			0:
				var r: int = fetch.step(self, s, dt)
				if r == FAILED:
					return FAILED
				if r == DONE:
					stand = world.map.adjacent_standable(d.cell, s.cell())
					if stand.x < 0:
						return FAILED
					phase = 1
			1:
				var r: int = s.go_to(stand, dt)
				if r == FAILED:
					# (no way there after all: left to others for a while
					# rather than tried again and again)
					s.mark_unreach(d.cell, 900.0)
					return FAILED
				if r == ARRIVED:
					phase = 2
			2:
				s.face_toward(world.map.center(d.cell))
				s.working = true
				var rate: float = 1.0 + 0.1 * s.skill("fabrication")
				if d.kind in ["harvest", "forage", "crack", "takedown"]:
					rate = 1.0
				if d.kind == "mine":
					# pickaxe 1x, hammers 1/2, a rock 1/4, jackhammer 1.5x
					rate = [0.0, 0.25, 0.5, 1.0, 1.5][clampi(s.quality_level("MINE"), 0, 4)] * (0.6 + 0.05 * s.st)
					if s.quality_level("MINE") <= 0:
						return FAILED
				work += dt * Game.clock_scale * rate
				s.doing = true
				label = "%s (%d%%)" % [_verb(), int(100.0 * work / need)]
				# the tool's sound (CBN activity sounds: pickaxe, jackhammer,
				# axe, hacksaw, boltcutters, oxytorch, hammer)
				_snd_t -= dt
				if _snd_t <= 0.0:
					_snd_t = randf_range(1.1, 1.8)
					var tv: String = {"mine": "jackhammer" if s.quality_level("MINE") >= 4 else "pickaxe", "chop": "axe",
						"hacksaw": "hacksaw", "boltcut": "boltcutters", "oxytorch": "oxytorch", "crack": "", "harvest": "", "forage": "",
						"clear": "shovel", "takedown": "hammer"}.get(d.kind, "hammer")
					if tv != "":
						Sfx.tool(world.map.center(d.cell), tv, 70.0, 300)
					elif d.kind in ["harvest", "forage"]:
						Sfx.activity(world.map.center(d.cell), "harvest")
				# CBN-style work noise: a swing or a blow now and then
				_noise_t += dt * Game.clock_scale
				var every: float = float(Content.balance().get("horde", {}).get("noise", {}).get("work_every_min", 5.0)) * 60.0
				if d.kind in ["mine", "chop"] and _noise_t >= every:
					_noise_t = 0.0
					var vol: float = world.noise_vol("chop")
					if d.kind == "mine":
						vol = world.noise_vol("mine_jackhammer" if s.quality_level("MINE") >= 4 else "mine_pickaxe")
					world.noise(world.map.center(d.cell), 8.0, vol)
				if work >= need:
					_use_powered(s)
					world.finish_designation(d)
					if not d.kind in TileActions.KINDS:
						s.practice("fabrication", 6)
					return DONE
		return RUNNING

	## The powered tool that did it (a jackhammer) uses a charge's worth (CBN
	## use actions: charges_per_use).
	func _use_powered(s) -> void:
		for g in fetch.quals:
			for q in g:
				var best = null
				for it in s.inventory:
					var lv := int(Content.item_qualities(it.id).get(q.id, -999))
					if lv >= q.level and (best == null or lv > int(Content.item_qualities(best.id).get(q.id, -999))):
						best = it
				if best != null and Power.powered(best.id) and Power.per_use(best.id) > 0:
					best["loaded"] = maxi(0, Power.charge(best) - Power.per_use(best.id))
					return

	func finish(s, _result: int) -> void:
		release(s)
		s.working = false
		if d.get("worker") == s:
			d.worker = null


class CraftJob extends Job:
	var batch
	var recipe: Dictionary
	var req: Dictionary
	var fetch = null
	var bench := Vector2i(-1, -1)
	var bench_mult := 1.0
	var stand := Vector2i(-1, -1)
	var plan: Array = []          # [[id, n]] per component group
	var staged := {}              # id -> n at the bench
	var src := {}                 # current pickup {cell, id, n}
	var src_stand := Vector2i.ZERO
	var work := 0.0
	var units := 0

	func _init(b) -> void:
		batch = b
		recipe = b.recipe()
		req = Req.resolve(recipe)
		kind = "craft"
		label = ((tr("Cutting up %s") if Disassembly.is_salvage(b.dis_id) else tr("Taking apart %s")) if b.dis_id != "" else tr("Crafting %s")) % Content.item_name(b.result_id())

	var _fuel_added := false
	var light_job = null

	func _choose_plan(s) -> bool:
		plan = []
		var map = s.world.map
		if not _fuel_added:
			_fuel_added = true
			var fc: Array = s.world.jobs.fuel_components(s, req, Vector2i(0, 0))
			if not fc.is_empty():
				req = req.duplicate(true)
				req.components.append_array(fc)
		for g in req.components:
			var picked := []
			for a in g:
				if _have(s, a[0]) + map.total_free(a[0]) + s.world.jobs.raid_pack(s, a[0]) >= a[1]:
					picked = a
					break
			if picked.is_empty():
				return false
			plan.append(picked)
		return true

	## Staged at the spot, or in hand on the way there.
	func _have(s, id: String) -> int:
		var n: int = staged.get(id, 0)
		for it in s.carrying:
			n += Supplies.units(it, id)
		return n

	func _remaining(s = null) -> Array:
		for p in plan:
			var have: int = staged.get(p[0], 0) if s == null else _have(s, p[0])
			if have < p[1]:
				return [p[0], p[1] - have]
		return []

	func step(s, dt: float) -> int:
		var world = s.world
		var map = world.map
		match phase:
			0:  # where, and what to bring
				var sp: Dictionary = world.craft_spot(s, req)
				if sp.is_empty():
					return FAILED
				bench = sp.cell
				bench_mult = sp.mult
				stand = sp.stand
				if not _choose_plan(s):
					return FAILED
				fetch = ToolFetch.new(req.qualities, req.tools, world.map_qualities(), world.map_tools())
				if sp.light.x >= 0:
					light_job = FireJob.new(sp.light)
					label = tr("Lighting a fire to cook")
					s.job_text = label
				phase = 1
			1:  # a fire to light first, then the tools to carry
				if light_job != null:
					var lr: int = light_job.step(s, dt)
					if lr == RUNNING or lr == MOVING:
						return RUNNING
					light_job.finish(s, lr)
					light_job = null
					if lr == FAILED:
						return FAILED
					fetch = ToolFetch.new(req.qualities, req.tools, world.map_qualities(), world.map_tools())
				var r: int = fetch.step(self, s, dt)
				if r == FAILED:
					return FAILED
				if r == DONE:
					phase = 2
			2:  # the next material to pick up (as much as fits in one go)
				var rem := _remaining(s)
				if rem.is_empty():
					phase = 4
					return RUNNING
				var mine: int = world.jobs.raid_pack(s, rem[0])
				if mine > 0:
					# out on a raid: from their own pack first
					s.carrying.append_array(s.remove_items(rem[0], min(mine, rem[1])))
					return RUNNING
				var best = null
				var bd := INF
				for e in map.find_item(rem[0]):
					if map.restricted.has(map.idx(e[0])) or not s.can_reach(e[0]):
						continue
					var dd := Vector2(e[0] - s.cell()).length()
					if dd < bd:
						bd = dd
						best = e
				if best == null:
					return FAILED
				var w: float = max(1.0, Content.item_weight_g(rem[0]))
				var can := int(s.capacity_left_g() / w)
				if can <= 0 and not s.carrying.is_empty():
					phase = 4   # hands full: drop this load at the spot first
					return RUNNING
				var n: int = min(rem[1], min(best[1], max(1, can)))
				reserve(map, best[0], rem[0], n)
				src = {"cell": best[0], "id": rem[0], "n": n}
				src_stand = best[0] if map.passable_s(best[0]) and not map.is_hazard(best[0]) else map.adjacent_standable(best[0], s.cell())
				phase = 3
			3:  # walk to it and pick it up
				var r: int = s.go_to(src_stand, dt)
				if r == FAILED:
					s.mark_unreach(src.cell, 120.0)
					unreserve_one(map, src.cell, src.id)
					phase = 2
					return RUNNING
				if r == ARRIVED:
					unreserve_one(map, src.cell, src.id)
					for it in map.take(src.cell, src.id, src.n):
						s.carrying.append(it)
					phase = 2
			4:  # take it all to the crafting spot
				var r: int = s.go_to(stand, dt)
				if r == FAILED:
					return FAILED
				if r == ARRIVED:
					# (a bottle of water counts as the bottle and the water in it)
					for it in Supplies.flat(s.carrying):
						staged[it.id] = staged.get(it.id, 0) + int(it.n)
					s.carrying.clear()
					if not _remaining().is_empty():
						phase = 2
						return RUNNING
					phase = 5
			5:  # work
				var r: int = s.go_to(stand, dt)
				if r == FAILED:
					return FAILED
				if r != ARRIVED:
					return RUNNING
				if "fire" in _needs_fire_tools() and not Fire.burning(world, bench) and bench != stand and world.fire_cells().is_empty():
					return FAILED   # the fire went out
				s.face_toward(map.center(bench))
				s.working = true
				var need: float = s.world.jobs.craft_time(s, recipe, units) / bench_mult
				work += dt * Game.clock_scale
				s.doing = true
				label = "%s %s (%d%%)" % [(tr("Cutting up") if Disassembly.is_salvage(batch.dis_id) else tr("Taking apart")) if batch.dis_id != "" else tr("Crafting"), Content.item_name(batch.result_id()), int(100.0 * work / max(1.0, need))]
				batch.status = "%s: %d%%" % [s.sname, int(100.0 * work / max(1.0, need))]
				if work >= need:
					_finish_unit(s)
					work = 0.0
					units += 1
					if batch.satisfied(world):
						return DONE
					if not _choose_plan(s):
						if batch.mode == "max":
							batch.finished = true
						return DONE
					phase = 2
		return RUNNING

	func _needs_fire_tools() -> Array:
		var out: Array = []
		for g in req.tools:
			for t in g:
				if str(t[0]) == "fire":
					out.append("fire")
		return out

	func _finish_unit(s) -> void:
		var world = s.world
		Power.use_tools(world, s, req.tools)   # (a welder's charges, a grid hotplate's power)
		for p in plan:
			staged[p[0]] = staged.get(p[0], 0) - p[1]
			if staged[p[0]] <= 0:
				staged.erase(p[0])
		var rid: String = batch.result_id()
		var mult := int(recipe.get("result_mult", 1))
		var out: Array = []
		if recipe.has("_lumber"):
			# a log cut into planks: how many depends on the hand doing it
			for p in Disassembly.lumber_roll(recipe._lumber, s.skill("fabrication")):
				for i in int(p[1]):
					out.append(ItemGroups.make(str(p[0]), 1))
		elif recipe.has("_results"):
			# taken apart: its parts
			for p in recipe._results:
				if not Content.items.has(str(p[0])):
					continue
				if recipe.get("_salvage", false) and not Content.is_charged(str(p[0])):
					# cutting things up wastes some (less with fabrication and dexterity)
					var lose := 0
					if randi_range(1, 10) <= max(5, 10 - int(s.skill("fabrication"))):
						lose += 1
					if randi_range(1, 4) + randi_range(1, 4) + randi_range(1, 4) > s.dx:
						lose += randi_range(0, 2)
					var keep: int = max(0, int(p[1]) - lose)
					for i in keep:
						out.append(ItemGroups.make(str(p[0]), 1))
					continue
				if Content.is_charged(str(p[0])):
					out.append(ItemGroups.make(str(p[0]), 1, int(p[1])))
				else:
					for i in int(p[1]):
						out.append(ItemGroups.make(str(p[0]), 1))
		elif Content.is_charged(rid):
			out.append(ItemGroups.make(rid, 1, int(recipe.get("charges", Content.default_charges(rid))) * mult))
		else:
			for i in mult:
				out.append(ItemGroups.make(rid, 1))
		for bp in recipe.get("byproducts", []):
			if typeof(bp) == TYPE_ARRAY and bp.size() >= 1 and Content.items.has(str(bp[0])):
				var n := int(bp[1]) if bp.size() > 1 else 1
				if Content.is_charged(str(bp[0])):
					out.append(ItemGroups.make(str(bp[0]), 1, n))
				else:
					for i in n:
						out.append(ItemGroups.make(str(bp[0]), 1))
		var drop := drop_cell(world)
		if recipe.has("_results"):
			drop = s.cell()   # taken apart: the parts go down at the survivor's feet
		# containers that came with liquid ingredients go down first, so a
		# liquid result has something to go in
		var comp_ids := {}
		for g in req.components:
			for a in g:
				comp_ids[str(a[0])] = true
		for id in staged.keys():
			if not comp_ids.has(id) and Supplies.container_ml(id) > 0.0:
				world.map.add_item(drop, {"id": id, "n": staged[id]})
				staged.erase(id)
		world.map.add_items(drop, ItemGroups._merge(out))
		batch.done += 1
		s.practice(str(recipe.get("skill_used", "fabrication")), 8 + 3 * int(recipe.get("difficulty", 0)))
		if recipe.has("_results"):
			Game.note("other", "%s %s %s." % [s.sname, tr("cut up") if recipe.get("_salvage", false) else tr("took apart"), Content.item_name(rid)], Color(0.75, 0.9, 0.7))
		else:
			Game.note("other", tr("%s crafted %s.") % [s.sname, Content.item_name(rid, mult)], Color(0.75, 0.9, 0.7))
			Sfx.event("crafted")

	## Where what's made (and what's left) goes down: on the bench, or next
	## to it when it can't hold things or it's a fire (a fire burns what's put
	## in it: a pot of boiled water would go up with the firewood), where
	## the crafter stands or the nearest free tile round it.
	func drop_cell(world) -> Vector2i:
		var map = world.map
		var bad := func(c: Vector2i) -> bool:
			return not map.in_bounds(c) or map.ti(c).noitem or map.fi(c).noitem or Fire.burning(world, c) or Fire.is_hearth(map, c)
		if bench.x >= 0 and not bad.call(bench):
			return bench
		if stand.x >= 0 and not bad.call(stand):
			return stand
		var at: Vector2i = bench if bench.x >= 0 else stand
		for r in [1, 2]:
			for dy in range(-r, r + 1):
				for dx in range(-r, r + 1):
					var c: Vector2i = at + Vector2i(dx, dy)
					if maxi(absi(dx), absi(dy)) == r and map.passable_s(c) and not bad.call(c):
						return c
		return stand if stand.x >= 0 else at

	func finish(s, result: int) -> void:
		release(s)
		s.working = false
		s.drop_carrying()
		# what's left goes down at the bench: things first, then the liquid
		# (into the containers it came in)
		var keys: Array = staged.keys()
		keys.sort_custom(func(a, b): return int(Supplies.is_liquid(a)) < int(Supplies.is_liquid(b)))
		var dc: Vector2i = drop_cell(s.world) if bench.x >= 0 else s.cell()
		for id in keys:
			if staged[id] > 0:
				s.world.map.add_item(dc, ItemGroups.make(id, 1, staged[id]) if Content.is_charged(id) and not Supplies.is_liquid(id) else {"id": id, "n": staged[id]})
		staged.clear()
		if batch.worker == s:
			batch.worker = null
		batch.status = tr("Waiting") if result != DONE or not batch.satisfied(s.world) else tr("Done")


class ResupplyJob extends Job:
	var c := Vector2i.ZERO
	var id := ""
	var n := 0
	var stand := Vector2i.ZERO

	func _init(cell: Vector2i, item_id: String, count: int) -> void:
		c = cell
		id = item_id
		n = count
		kind = "resupply"
		label = tr("Fetching ammo")

	func step(s, dt: float) -> int:
		var map = s.world.map
		if phase == 0:
			stand = c if map.passable_s(c) and not map.is_hazard(c) else map.adjacent_standable(c, s.cell())
			phase = 1
		var r: int = s.go_to(stand, dt)
		if r == FAILED:
			return FAILED
		if r == ARRIVED:
			unreserve_one(map, c, id)
			for it in map.take(c, id, n):
				it["auto_tool"] = true   # goes back once they no longer carry a gun it fits
				it["from"] = [c.x, c.y]
				s.inventory_add(it)
			return DONE
		return RUNNING


class IdleJob extends Job:
	var target := Vector2i.ZERO
	var wait := 3.0

	func _init(t: Vector2i) -> void:
		target = t
		kind = "idle"
		label = tr("Idle")

	func step(s, dt: float) -> int:
		if phase == 0:
			var r: int = s.go_to(target, dt)
			if r != MOVING:
				phase = 1
			return RUNNING
		wait -= dt
		return DONE if wait <= 0.0 else RUNNING


## Carries a tool the survivor fetched on their own back to storage.
class ReturnToolJob extends Job:
	var inst: Dictionary
	var dst: Vector2i
	var stand := Vector2i(-1, -1)

	func _init(it: Dictionary, c: Vector2i) -> void:
		inst = it
		dst = c
		kind = "haul"
		label = tr("Putting back %s") % Content.item_name(it.id)

	func step(s, dt: float) -> int:
		var map = s.world.map
		if not inst in s.inventory:
			return DONE
		if stand.x < 0:
			stand = dst if map.passable_s(dst) and not map.is_hazard(dst) else map.adjacent_standable(dst, s.cell())
			if stand.x < 0:
				_put_down_here(s)
				return FAILED
		var r: int = s.go_to(stand, dt)
		if r == FAILED:
			_put_down_here(s)   # can't get there: down it goes (a hauler takes it on)
			return FAILED
		if r != ARRIVED:
			return RUNNING
		var k: int = s.inventory.find(inst)
		if k < 0:
			return DONE
		if s.wield == k:
			s.wield = -1
		elif s.wield > k:
			s.wield -= 1
		s.inventory.remove_at(k)
		inst.erase("auto_tool")
		inst.erase("from")
		map.add_item(dst, inst)
		if s.wield == -1:
			s._auto_wield()
		return DONE

	func _put_down_here(s) -> void:
		if inst in s.inventory:
			inst.erase("auto_tool")
			inst.erase("from")
			s.drop_item(inst)


# ---------------------------------------------------------------- manager

class Manager extends RefCounted:
	var world

	func _init(w) -> void:
		world = w

	func find_job(s):
		var j = forced_job(s)
		if j != null:
			return j
		j = _resupply(s)
		if j != null:
			return j
		var stale: bool = Game.time - s.tool_used_t > float(Content.balance().get("jobs", {}).get("return_tools_after_s", 3600.0))
		for task in s.task_order():
			var _pj := Prof.td()
			match task:
				"build":
					j = _build(s)
					if j == null:
						j = _designation(s, false)
					if j == null:
						j = _haul(s)
				"haul":
					j = _haul(s)
					if j == null:
						j = _fuel(s)
					if j == null:
						j = _purify(s)
					if j == null:
						j = _sort(s)
				"farm":
					j = _farm(s)
				"mechanic":
					j = _build(s, true)
				"craft":
					j = _butcher(s)
					if j == null:
						j = _craft(s)
			if Prof.on:
				Prof.add("jobs: " + str(task), _pj)
			if j != null:
				# a tool fetched and not worked with for a while goes back
				# before more hauling (someone who never runs out of it would
				# otherwise keep it for good), not before work that uses tools
				if stale and not j.kind in ["build", "craft", "designation", "farm", "mechanic"]:
					var rj = _return_tools(s)
					if rj != null:
						j.finish(s, FAILED)
						return rj
				return j
		# nothing else to do: put back tools fetched for earlier work
		j = _return_tools(s)
		if j != null:
			return j
		return null

	## Farming: harvest what's ripe, plant tilled plots, till new ones, then
	## the Harvest order (trees and bushes).
	func _farm(s):
		if world.mode != "base" or s.on_expedition:
			return null
		var my: Vector2i = s.cell()
		# ripe crops (on a plot or not)
		var ripe: Array = []
		for i in world.plants:
			if Farming.ripe(world, i):
				ripe.append(world.plants[i].cell)
		for c in _by_distance(ripe, my, func(x): return x):
			var p = world.plots.get(world.map.idx(c))
			if p != null and p.worker != null:
				continue
			if not s.can_reach(c):
				continue
			if p != null:
				p.worker = s
			return FarmJob.new("reap", c, p)
		var plant_ok: bool = Farming.can_plant_now(world)
		var digs := tools_obtainable(s, [[{"id": "DIG", "level": 1}]], [])
		for p in _by_distance(world.plots.values(), my, func(x): return x.cell):
			if p.worker != null or float(p.cooldown) > 0.0:
				continue
			var need: String = Farming.plot_need(world, p)
			if need == "" or not s.can_reach(p.cell):
				continue
			if need == "sow":
				if not plant_ok:
					continue
				var src: Vector2i = world.nearest_free_item(str(p.seed), my)
				if src.x < 0:
					continue
				p.worker = s
				var j := FarmJob.new("sow", p.cell, p, str(p.seed), src)
				j.reserve(world.map, src, str(p.seed), 1)
				return j
			if need == "till" and digs:
				p.worker = s
				return FarmJob.new("till", p.cell, p)
		return _designation(s, true)

	## Ammo (and magazines) for a gun they carry stays with them.
	func _still_needed(s, it: Dictionary) -> bool:
		for g in s.inventory:
			if g == it or not Gunmods.is_gun(g):
				continue
			if it.id in Content.ammo_items_for(Gunmods.ammo_types(g)) or it.id in Gunmods.magazines(g):
				return true
		return false

	## Anything a survivor took on their own (tools for a job, ammo, food
	## they didn't finish, purifying tablets left over) goes back to storage
	## once they no longer need it: a zone that takes it, else where it came
	## from. What you gave them, or told them to pick up, stays.
	func _return_tools(s):
		if world.mode != "base" or s.on_expedition:
			return null
		for k in s.inventory.size():
			var it: Dictionary = s.inventory[k]
			if not it.get("auto_tool", false) or _still_needed(s, it):
				continue
			var dst := Vector2i(-1, -1)
			if world.zone_rank_for(it.id) >= 0:
				dst = world.sort_dst(it.id, world.zones.size(), s.cell())
			if dst.x < 0 and it.has("from"):
				dst = Vector2i(int(it.from[0]), int(it.from[1]))
			if dst.x < 0 or not world.map.in_bounds(dst) or not s.can_reach(dst):
				dst = world.map.nearest_passable(world.base_center)
			return ReturnToolJob.new(it, dst)
		return null

	## Dirty water in storage and something to purify it with: treat it.
	var _purify_t := -1e9

	func _purify(s, force_cell: Vector2i = Vector2i(-1, -1)):
		if world.mode != "base" and force_cell.x < 0:
			return null
		if force_cell.x < 0 and Game.time - _purify_t < 600.0:
			return null   # checked recently
		_purify_t = Game.time
		var map = world.map
		var target := force_cell
		if target.x < 0:
			var best := 0
			for i in map.items:
				if map.restricted.has(i):
					continue
				var c: Vector2i = map.cell_of_idx(i)
				var n: int = map.count_at(c, Supplies.DIRTY) - map.reserved_at(c, Supplies.DIRTY)
				if n > best and s.can_reach(c):
					best = n
					target = c
		if target.x < 0:
			return null
		for it in s.inventory:
			var k := Supplies.purifier_kind(it.id) if it.id in Supplies.purifiers() else ""
			if k == "a_tool" or k == "b_tablet":
				return PurifyJob.new(target)
		for id in Supplies.purifiers():
			if Supplies.purifier_kind(id) == "c_straw":
				continue
			var src: Vector2i = world.nearest_free_item(id, s.cell())
			if src.x >= 0:
				var j := PurifyJob.new(target, src, id)
				j.reserve(map, src, id, 1)
				return j
		return null

	func _by_distance(arr: Array, from: Vector2i, key: Callable) -> Array:
		var a := arr.duplicate()
		a.sort_custom(func(x, y): return Vector2(key.call(x) - from).length_squared() < Vector2(key.call(y) - from).length_squared())
		return a

	func skills_ok(s, req_skills: Array) -> bool:
		for rs in req_skills:
			if typeof(rs) == TYPE_ARRAY and rs.size() >= 2 and s.skill(str(rs[0])) < int(rs[1]):
				return false
		return true

	## A blueprint's state in words, for the hover: who builds it, the
	## materials still to come, or what no one here has (skill, tools).
	func bp_status(bp) -> String:
		if bp.builder != null and is_instance_valid(bp.builder):
			return tr("being built by %s") % bp.builder.sname
		var miss: Array = bp.needs(world.map)
		if not miss.is_empty():
			var by := {}   # (the same thing for two steps: one count)
			for m in miss:
				by[str(m[2])] = int(by.get(str(m[2]), 0)) + int(m[3])
			var parts: PackedStringArray = []
			for id in by.keys().slice(0, 4):
				parts.append("%s ×%d" % [Content.item_name(id), by[id]])
			return tr("waiting for materials: %s") % (", ".join(parts) + (", …" if by.size() > 4 else ""))
		var home: Array = world.survivors.filter(func(x): return x.alive and not x.departing)
		if home.is_empty():
			return ""
		if not home.any(func(x): return skills_ok(x, bp.skills())):
			return tr("no one has the skill: %s") % _skills_text(bp.skills())
		var tm: String = _tools_missing(home[0], bp.req.qualities, bp.req.tools, world.map_qualities(), world.map_tools())
		if tm != "":
			return tr("missing tools: %s") % tm
		if not home.any(func(x): return x.can_reach(bp.cell)):
			return tr("no one can reach it")
		return tr("waiting for a builder")

	func _build(s, mechanic: bool = false):
		for bp in _by_distance(world.blueprints, s.cell(), func(b): return b.cell):
			if (bp is VehicleTask) != mechanic:
				continue
			if mechanic and bp.why_not() != "":
				continue
			if mechanic and world.mode == "expedition" and not bp.materials_complete() and bp.builder == null:
				bp.supply_from(s)   # out on a raid: what the mechanic carries
			elif mechanic and not bp.materials_complete() and bp.builder == null and bp.cooldown <= 0.0 and s.can_reach(bp.cell):
				# nobody bringing it yet: the mechanic fetches it themselves
				var hj = _haul_for(s, bp)
				if hj != null:
					hj.kind = "mechanic"
					return hj
			if bp.builder != null or bp.cooldown > 0.0 or not bp.materials_complete() or not s.can_reach(bp.cell):
				continue
			if not skills_ok(s, bp.skills()):
				continue
			if not tools_obtainable(s, bp.req.qualities, bp.req.tools, world.map_qualities(), world.map_tools()):
				continue
			if (bp.work_spot(s) if mechanic else world.map.adjacent_standable(bp.cell, s.cell())).x < 0:
				continue
			if not world.work_light_ok(s, bp.cell):
				continue   # too dark to build there
			bp.builder = s
			return BuildJob.new(bp)
		return null

	## Room left in a survivor's hands and pack: [grams, millilitres].
	func _budget(s) -> Array:
		return [s.capacity_left_g(), max(0.0, s.volume_capacity_ml() - s.carried_volume_ml())]

	## How many of `id` fit in the budget (and takes them out of it).
	func _fit(budget: Array, id: String, n: int) -> int:
		var w: float = max(0.001, Content.item_weight_g(id))
		var v: float = max(0.0, Content.item_volume_ml(id, 1))
		var k: int = min(n, int(budget[0] / w))
		if v > 0.0:
			k = min(k, int(budget[1] / v))
		k = max(0, k)
		budget[0] -= w * k
		budget[1] -= v * k
		return k

	## Materials for the nearest blueprint that needs some: as many of its
	## missing materials as the survivor can carry, from several stacks.
	func _haul(s):
		for bp in _by_distance(world.blueprints, s.cell(), func(b): return b.cell):
			if bp.cooldown > 0.0 or not s.can_reach(bp.cell):
				continue
			var j = _haul_for(s, bp)
			if j != null:
				return j
		return _charge_haul(s)

	## A flat battery cell (or a tool with a built-in battery) lying about
	## goes onto a charger, when the grid has one.
	func _charge_haul(s):
		var g = world.grid
		if g == null or g.chargers.is_empty() or world.mode != "base":
			return null
		var map = world.map
		var on_ch := {}
		for e in g.chargers:
			on_ch[map.idx(e[0])] = true
		var best: Array = []
		var bd := INF
		for i in map.items:
			if on_ch.has(i) or map.restricted.has(i):
				continue
			var c: Vector2i = map.cell_of_idx(i)
			for it in map.items[i]:
				if Power.rechargeable(it) and Power.capacity(it) > 0 and Power.charge(it) < Power.capacity(it) and map.free_at(c, it.id) > 0:
					var d := Vector2(c - s.cell()).length()
					if d < bd and s.can_reach(c):
						bd = d
						best = [c, it.id]
		if best.is_empty():
			return null
		var dst := Vector2i(-1, -1)
		var dd := INF
		for e in g.chargers:
			var d2 := Vector2(e[0] - best[0]).length()
			if d2 < dd:
				dd = d2
				dst = e[0]
		var job := TripJob.new(tr("Taking a battery to the charger"))
		job.add(map, best[0], best[1], 1, dst)
		return job

	## One trip bringing materials to a blueprint, or null.
	func _haul_for(s, bp):
		var map = world.map
		if true:
			var needs: Array = bp.needs(map)
			if needs.is_empty():
				return null
			var budget := _budget(s)
			var job := TripJob.new(tr("Hauling materials"))
			for need in needs:
				var id: String = need[2]
				var left: int = need[3]
				var mine: int = min(left, raid_pack(s, id)) if not (bp is VehicleTask) else 0
				if mine > 0:
					# out on a raid: what they carry goes in first
					bp.choice[need[0]] = need[1]
					for it in s.remove_items(id, mine):
						s.carrying.append(it)
						job.loads.append([it, bp, id, Supplies.units(it, id)])
						bp.incoming[it.id] = bp.incoming.get(it.id, 0) + (1 if it.has("loaded") else int(it.n))
					left -= mine
				var srcs: Array = map.find_item(id).filter(func(e): return e[0] != bp.cell and not map.restricted.has(map.idx(e[0])) and s.can_reach(e[0]))
				srcs.sort_custom(func(a, b): return Vector2(a[0] - s.cell()).length() < Vector2(b[0] - s.cell()).length())
				for e in srcs.slice(0, 6):
					if left <= 0:
						break
					var first: bool = job.pickups.is_empty()
					var n: int = _fit(budget, id, min(left, int(e[1])))
					if n <= 0 and first:
						n = 1   # something too big for the pack still gets carried, one at a time
					if n <= 0:
						break
					bp.choice[need[0]] = need[1]
					job.add(map, e[0], id, n, bp)
					left -= n
				if budget[0] <= 0.0 or budget[1] <= 0.0 or job.pickups.size() >= 8:
					break
			if not job.pickups.is_empty():
				job.label = tr("Hauling %s") % ("materials" if job.pickups.size() > 1 else Content.item_name(job.pickups[0].id, job.pickups[0].n))
				return job
			if not job.loads.is_empty():
				job.label = tr("Bringing materials")
				return job
		return null

	## Keeps marked hearths burning: brings fuel and lights them.
	func _fuel(s):
		var map = world.map
		for k in world.hearths:
			var c: Vector2i = map.cell_of_idx(k)
			if not Fire.is_hearth(map, c):
				continue
			var who = world.reserved_hearth.get(k, null)
			if who != null and is_instance_valid(who) and who.job != null and who.job.get("hearth") == k:
				continue
			var stock := 0.0
			for it in map.items_at(c):
				stock += Fire.fuel_s(it.id) * it.n
			var burning: bool = Fire.burning(world, c)
			if burning and stock >= float(Fire.cfg().get("keep_fuel_s", 7200.0)):
				continue
			var keep: float = float(Fire.cfg().get("keep_fuel_s", 7200.0))
			# stock up first (a whole trip's worth), then light it
			var fj = FireJob.fuel_trip(s, c, keep) if stock < keep * 0.5 or burning else null
			if fj != null:
				world.reserved_hearth[k] = s
				fj.kind = "haul"
				fj.set("hearth", k)
				return fj
			if stock > 0.0 and not burning:
				if Fire.has_firestarter(s) or Fire.firestarter_in_base(world).x >= 0:
					world.reserved_hearth[k] = s
					var lj := OrderJob.new("light", c)
					lj.kind = "haul"
					lj.hearth = k
					return lj
				continue
		return null

	## Sorting zones: the nearest stack that belongs in a zone, plus other
	## stacks close to it, as much as the survivor can carry; each goes to
	## its own zone.
	func _sort(s):
		if world.zones.is_empty():
			return null
		var map = world.map
		var bp_cells := {}
		for bp in world.blueprints:
			bp_cells[map.idx(bp.cell)] = true
		var nz: int = world.zones.size()
		var cands: Array = []   # [cell, id, rank it's at now, free]
		for i in map.items:
			if map.restricted.has(i) or bp_cells.has(i) or map.hazard.has(i):
				continue   # (nothing out of a fire or acid)
			var c: Vector2i = map.cell_of_idx(i)
			var hearth: bool = Fire.is_hearth(map, c)
			var reach := -1
			for it0 in map.items[i]:
				var it: Dictionary = it0
				# a filled container is the liquid in it: it goes where that goes
				var held := Supplies.contents(it0)
				if not held.is_empty():
					it = {"id": str(held.id), "n": int(held.n) * int(it0.n)}
				var free: int = map.free_at(c, it.id)
				if it0.has("liquid") and it.id != it0.id:
					free = mini(free, int(it.n))   # (what's in the containers, not a tank under them)
				if free <= 0:
					continue
				if Supplies.is_liquid(it.id) and not it0.has("liquid") and Supplies.tank_ml(map, c) > 0.0:
					continue   # stored in a tank or fermenting in a vat: leave it
				if hearth and Fire.fuel_s(it.id) > 0.0:
					continue   # firewood stocked in a fire pit or stove stays there
				var top: int = world.zone_rank_for(it.id)
				if top < 0:
					continue   # no zone takes it
				var here: int = world.zone_rank(i, it.id)
				if here >= 0 and here <= top:
					continue   # already in the best zone for it
				if reach < 0:
					reach = 1 if s.can_reach(c) else 0
				if reach == 0:
					break   # can't get there: leave it
				cands.append([c, it.id, here if here >= 0 else nz, free])
		if cands.is_empty():
			return null
		cands.sort_custom(func(a, b): return Vector2(a[0] - s.cell()).length_squared() < Vector2(b[0] - s.cell()).length_squared())
		var budget := _budget(s)
		var job := TripJob.new("Sorting")
		var dsts := {}
		var first = null
		var tries := 0
		for e in cands:
			if first != null and Vector2(e[0] - first[0]).length() > 12.0:
				continue   # one trip: stacks near the first one
			tries += 1
			if tries > 60:
				break
			var key: String = "%s|%d" % [e[1], e[2]]
			if not dsts.has(key):
				dsts[key] = world.sort_dst(e[1], e[2], e[0])
			var dst: Vector2i = dsts[key]
			if dst.x < 0 or not s.can_reach(dst):
				continue
			var n: int = _fit(budget, e[1], e[3])
			if n <= 0 and job.pickups.is_empty():
				n = 1
			if n <= 0:
				continue
			job.add(map, e[0], e[1], n, dst)
			if first == null:
				first = e
			if job.pickups.size() >= 10 or budget[0] <= 0.0 or budget[1] <= 0.0:
				break
		if job.pickups.is_empty():
			return null
		job.label = tr("Sorting %s") % ("items" if job.pickups.size() > 1 else Content.item_name(job.pickups[0].id, job.pickups[0].n))
		return job

	## Marked tiles; farming: the Harvest order's (picking trees, bushes and
	## underbrush), else everything else (building).
	func _designation(s, farming: bool = false):
		var arr: Array = world.designations.values()
		for d in _by_distance(arr, s.cell(), func(x): return x.cell):
			if d.get("worker") != null or d.get("cooldown", 0.0) > 0.0:
				continue
			if (d.kind in ["harvest", "forage"]) != farming:
				continue
			var j = designation_job(s, d)
			if not (j is String):
				return j
		return null

	## The job for one marked tile, or why it can't be done (a String).
	func designation_job(s, d: Dictionary):
		if not s.can_reach(d.cell):
			return tr("cannot reach it")
		if d.kind == "trap":
			var src: Vector2i = world.nearest_free_item(str(d.item), s.cell())
			if src.x < 0:
				return tr("no %s in storage") % Content.item_name(str(d.item))
			d.worker = s
			var tj := SetTrapJob.new(d, src)
			tj.reserve(world.map, src, str(d.item), 1)
			return tj
		var quals: Array = []
		var need := 60.0
		if d.kind in TileActions.KINDS:
			if not TileActions.can(world, d.cell, d.kind):
				return tr("nothing to %s there") % tr(TileActions.ORDER_NAME[d.kind])
			var tn: Dictionary = TileActions.needs(d.kind)
			if not tools_obtainable(s, tn.quals, tn.tools):
				return tr("needs ") + TileActions.needs_text(d.kind)
			if world.map.adjacent_standable(d.cell, s.cell()).x < 0:
				return tr("nowhere to stand")
			d.worker = s
			var tj := DesignationJob.new(d, tn.quals, TileActions.time_s(world, s, d.cell, d.kind))
			tj.fetch = ToolFetch.new(tn.quals, tn.tools)
			return tj
		if d.kind == "chop":
			var ct: Dictionary = world.chop_cfg(d.cell)
			quals = [[{"id": str(ct.get("quality", "AXE")), "level": int(ct.get("level", 1))}]]
			need = Units.time_s(ct.get("time", "45 m"))
		elif d.kind == "mine":
			if not world.mineable(d.cell):
				return tr("nothing to mine there")
			quals = [[{"id": "MINE", "level": 1}]]
			need = world.mine_time(d.cell)
		else:
			var plan: Dictionary = Construction.demolish_plan(world.map, d.cell)
			if plan.is_empty():
				return tr("nothing to take apart there")
			if plan.mode == "deconstruct":
				var r := Req.resolve(plan.con)
				quals = r.qualities
				if not skills_ok(s, plan.con.get("required_skills", [])):
					return tr("needs ") + _skills_text(plan.con.get("required_skills", []))
			need = plan.time
		if not tools_obtainable(s, quals, []):
			return tr("needs ") + _quals_text(quals)
		if world.map.adjacent_standable(d.cell, s.cell()).x < 0:
			return tr("nowhere to stand")
		d.worker = s
		return DesignationJob.new(d, quals, need)

	static func _quals_text(quals: Array) -> String:
		var out: PackedStringArray = []
		for g in quals:
			var alts: PackedStringArray = []
			for q in g:
				alts.append("%s %d" % [Content.tr_name(Content.qualities.get(q.id, {}).get("name", q.id)), q.level])
			out.append(Lang.t(" or ").join(alts))
		return Lang.t("a tool with ") + ", ".join(out)

	static func _skills_text(req: Array) -> String:
		var out: PackedStringArray = []
		for rs in req:
			if typeof(rs) == TYPE_ARRAY and rs.size() >= 2:
				out.append("%s %d" % [Content.tr_name(Content.skills.get(str(rs[0]), {}).get("name", str(rs[0]))), int(rs[1])])
		return ", ".join(out)

	## A player's "do this now": the forced order's next step, or null.
	func forced_job(s):
		var t = s.forced
		if t == null:
			return null
		var why := ""
		var what := ""
		if t is Dictionary:
			what = tr("do that")
			if not world.designations.values().has(t):
				s.forced = null
				return null
			if t.get("worker") != null and t.worker != s:
				why = tr("%s is already on it") % t.worker.sname
			else:
				var j = designation_job(s, t)
				if j is String:
					why = j
				else:
					return j
		else:
			var nm: String = t.label().to_lower()
			what = tr("build the ") + (nm.substr(6) if nm.begins_with("build ") else nm)
			if t is VehicleTask:
				what = t.work_label().to_lower()
			if not world.blueprints.has(t):
				s.forced = null
				return null
			if t.builder != null and t.builder != s:
				why = tr("%s is already on it") % t.builder.sname
			elif not s.can_reach(t.work_spot(s) if t is VehicleTask else t.cell):
				why = tr("cannot reach it")
			elif t.materials_complete():
				if not skills_ok(s, t.skills()):
					why = tr("needs ") + _skills_text(t.skills())
				elif not tools_obtainable(s, t.req.qualities, t.req.tools, world.map_qualities(), world.map_tools()):
					why = tr("needs ") + _quals_text(t.req.qualities) if not t.req.qualities.is_empty() else tr("missing tools")
				elif (t.work_spot(s) if t is VehicleTask else world.map.adjacent_standable(t.cell, s.cell())).x < 0:
					why = tr("nowhere to stand")
				elif not world.work_light_ok(s, t.cell):
					why = tr("too dark to work there")
				else:
					t.builder = s
					return BuildJob.new(t)
			else:
				var hj = _haul_for(s, t)
				if hj != null:
					return hj
				var miss: PackedStringArray = []
				for need in t.needs(world.map):
					miss.append(Content.item_name(need[2], need[3]))
				why = tr("missing ") + ", ".join(miss) if not miss.is_empty() else tr("materials are on the way")
				if miss.is_empty():
					return null   # someone else is bringing them: wait
		s.forced = null
		Game.alert("order", tr("%s cannot %s: %s.") % [s.sname, what, why], Color(1, 0.75, 0.5), s.cell())
		return null

	## A corpse marked for butchering (Crafting work): the nearest one this
	## survivor can get a butchering tool for. Full butchery where it can be
	## done (a small corpse anywhere; a big one at a rack or a tree with a
	## rope, carried there if they can), quick on the spot otherwise.
	func _butcher(s):
		if world.butcher_marks.is_empty():
			return null
		var quals := [[{"id": "BUTCHER", "level": int(Butchery.cfg().get("min_quality", 1))}]]
		if not tools_obtainable(s, quals, []):
			return null
		var map = world.map
		var best: Array = []
		var bd := INF
		for k in world.butcher_marks.keys():
			var c: Vector2i = map.cell_of_idx(int(k))
			for id in world.butcher_marks[k].keys():
				if map.count_at(c, id) - map.reserved_at(c, id) <= 0:
					if map.count_at(c, id) <= 0:
						world.mark_butcher(c, id, false)
					continue
				if not s.can_reach(c) and map.adjacent_standable(c, s.cell()).x < 0:
					continue
				var d: float = Vector2(c - s.cell()).length()
				if d < bd:
					bd = d
					best = [c, id]
		if best.is_empty():
			return null
		return _butcher_plan(s, best[0], best[1], quals)

	## Butcher this corpse now (a direct order): the job, or why not.
	func butcher_job_for(s, c: Vector2i, id: String):
		if not Butchery.can(id):
			return tr("that cannot be butchered")
		var quals := [[{"id": "BUTCHER", "level": int(Butchery.cfg().get("min_quality", 1))}]]
		if not tools_obtainable(s, quals, []):
			return tr("no butchering tool")
		if world.map.count_at(c, id) - world.map.reserved_at(c, id) <= 0:
			return tr("already being butchered")
		return _butcher_plan(s, c, id, quals)

	func _butcher_plan(s, c0: Vector2i, cid: String, quals: Array):
		var map = world.map
		var mode := "quick"
		var spot := c0
		var rope := false
		if not Butchery.needs_rack(cid) or Butchery.rack_spot(map, c0):
			mode = "full"
		else:
			var heavy: bool = Content.item_weight_g(cid) > s.carry_capacity_g() * float(Butchery.cfg().get("carry_mult", 2.0)) - s.carried_weight_g()
			if not heavy:
				var sp: Vector2i = world.nearest_butchery_spot(c0, s)
				if sp.x >= 0:
					mode = "full"
					spot = sp
				elif tools_obtainable(s, quals, [Butchery.ROPES.map(func(r): return [r, 1])]):
					# a tree to hang it from, near the corpse
					var tsp: Vector2i = world.nearest_tree_spot(c0, s)
					if tsp.x >= 0:
						mode = "full"
						spot = tsp
						rope = true
		var j := ButcherJob.new(c0, cid, mode, spot, quals, rope)
		j.reserve(map, c0, cid, 1)
		return j

	func _craft(s):
		for b in world.batches:
			if b.worker != null or not b.allows(s) or b.finished or b.satisfied(world):
				continue
			var r: Dictionary = b.recipe()
			if r.is_empty():
				continue
			var why := craft_missing(s, r)
			if why != "":
				if b.dis_id != "" and world.map.total_free(b.dis_id) <= 0:
					why = tr("none left to take apart")
				b.status = tr("Waiting: ") + why
				continue
			b.worker = s
			b.status = tr("%s is on it") % s.sname
			return CraftJob.new(b)
		return null

	## Fuel a recipe burns when the only tool for it is a fuelled furniture
	## tool (charcoal in a forge or smoker): extra component groups.
	func fuel_components(s, req: Dictionary, _bench_cell: Vector2i) -> Array:
		var fu: Dictionary = Req.fuelled()
		var out: Array = []
		var bt: Array = world.map_tools()
		for g in req.tools:
			var fuel_alt = null
			var other := false
			for t in g:
				var tid := str(t[0])
				if fu.has(tid) and fu[tid] != "":
					if tid in bt and int(t[1]) > 0 and fuel_alt == null:
						fuel_alt = [fu[tid], int(t[1])]
				elif s.has_item(tid) or tid in bt or not find_tool_source(s, "t", [t], true).is_empty():
					other = true
			if fuel_alt != null and not other:
				out.append([fuel_alt])
		return out

	## Out on a raid, what the crafter carries counts as materials (at home
	## their pack is theirs: only what's lying around is used).
	func raid_pack(s, id: String) -> int:
		return s.pack_count(id) if world.mode == "expedition" else 0

	func can_craft(s, r: Dictionary) -> bool:
		return craft_missing(s, r) == ""

	## What stops this survivor from crafting the recipe, in words ("" = nothing).
	func craft_missing(s, r: Dictionary) -> String:
		var rid := str(r.get("_rid", ""))
		if rid != "" and not Books.known(world, rid, _books_cache()):
			return tr("no survivor knows this recipe")
		var sk := str(r.get("skill_used", ""))
		if sk != "" and s.skill(sk) < int(r.get("difficulty", 0)):
			# (named for the colony's best at it, so the reason doesn't flicker
			# between whoever looked last)
			var best = s
			for o in world.survivors:
				if o.alive and not o.hostile and o.skill(sk) > best.skill(sk) and o.skill(sk) < int(r.get("difficulty", 0)):
					best = o
			return tr("needs %s %d (%s has %d)") % [_skill_name(sk), int(r.get("difficulty", 0)), best.sname, int(best.skill(sk))]
		var sr = r.get("skills_required", [])
		if typeof(sr) == TYPE_ARRAY and sr.size() > 0:
			if typeof(sr[0]) == TYPE_STRING:
				sr = [sr]
			if not skills_ok(s, sr):
				return tr("needs ") + _skills_text(sr)
		var req := Req.resolve(r)
		var miss: PackedStringArray = []
		for g in req.components:
			var ok := false
			for a in g:
				if world.map.total_free(a[0]) + raid_pack(s, a[0]) >= a[1]:
					ok = true
					break
			if not ok:
				var alts: PackedStringArray = []
				for a in g.slice(0, 3):
					alts.append(tr("%d %s (have %d)") % [int(a[1]), Content.item_name(a[0], int(a[1])), world.map.total_free(a[0]) + raid_pack(s, a[0])])
				miss.append(tr(" or ").join(alts) + (tr(" or …") if g.size() > 3 else ""))
		if not miss.is_empty():
			return tr("missing ") + "; ".join(miss)
		# a liquid result needs something to go in (room there is now, or that
		# the liquid it's made from will leave)
		var rid2 := str(r.get("result", ""))
		if not r.has("_results") and Supplies.is_liquid(rid2):
			var made: int = int(r.get("charges", Content.default_charges(rid2))) * int(r.get("result_mult", 1))
			var need_ml: float = Content.item_volume_ml(rid2, made)
			var freed := 0.0
			for g in req.components:
				if not g.is_empty() and Supplies.is_liquid(str(g[0][0])):
					freed += Content.item_volume_ml(str(g[0][0]), int(g[0][1]))
			if freed + 0.5 < need_ml and Supplies.base_room_ml(world.map, rid2) + freed + 0.5 < need_ml:
				return tr("no empty container for the %s") % Content.item_name(rid2)
		var sp: Dictionary = world.craft_spot(s, req)
		if sp.is_empty():
			var tm := _tools_missing(s, req.qualities, req.tools, world.map_qualities(), world.map_tools())
			return tr("missing ") + (tm if tm != "" else tr("a tool"))
		if not r.get("dark_craftable", false) and not world.work_light_ok(s, sp.stand):
			return tr("too dark to work there")
		if sp.light.x < 0:
			var tm := _tools_missing(s, req.qualities, req.tools, world.map_qualities(), world.map_tools())
			if tm != "":
				return tr("missing ") + tm
		for g in fuel_components(s, req, Vector2i(0, 0)):
			if world.map.total_free(g[0][0]) < g[0][1]:
				return tr("needs %d %s as fuel (have %d)") % [int(g[0][1]), Content.item_name(g[0][0], int(g[0][1])), world.map.total_free(g[0][0])]
		return ""

	static func _skill_name(id: String) -> String:
		return Content.tr_name(Content.skills.get(id, {}).get("name", id))

	## The tool and quality groups nobody can get, in words ("" = all there).
	func _tools_missing(s, quals: Array, tools: Array, bq: Dictionary = {}, bt: Array = []) -> String:
		var out: PackedStringArray = []
		for g in quals:
			var ok := false
			for q in g:
				if s.quality_level(q.id) >= q.level or int(bq.get(q.id, -999)) >= q.level or not find_tool_source(s, "q", [q], true).is_empty():
					ok = true
					break
			if not ok:
				var alts: PackedStringArray = []
				for q in g:
					alts.append("%s %d" % [Req.quality_name(str(q.id)), int(q.level)])
				out.append(tr(" or ").join(alts))
		for g in tools:
			var ok := false
			for t in g:
				if Power.alt_ready(world, s, str(t[0]), int(t[1]) if t.size() > 1 else -1, bt) or not find_tool_source(s, "t", [t], true).is_empty():
					ok = true
					break
			if not ok:
				var alts: PackedStringArray = []
				for t in g:
					if t.size() < 3:   # stand-ins aren't worth naming
						alts.append(Content.item_name(str(t[0])) + ((tr(" (%d charges)") % int(t[1])) if t.size() > 1 and int(t[1]) > 0 and (Power.powered(str(t[0])) or Power.grid_tool(str(t[0]))) else ""))
				if alts.is_empty() and g.size() > 0:
					alts.append(Content.item_name(str(g[0][0])))
				out.append(tr(" or ").join(alts.slice(0, 3)) + (tr(" or …") if alts.size() > 3 else ""))
		return ", ".join(out)

	var _books := {}
	var _books_t := -1e9

	func _books_cache() -> Dictionary:
		if Game.time - _books_t > 600.0:
			_books = Books.books_available(world)
			_books_t = Game.time
			if _books.is_empty():
				_books = {"__none": true}
		return _books

	func craft_time(s, r: Dictionary, unit_index: int) -> float:
		var t := Units.time_s(r.get("time", 0), 0.01)
		var diff := int(r.get("difficulty", 0))
		var lvl: float = s.skill(str(r.get("skill_used", "fabrication")))
		t *= clamp(1.0 / (1.0 + 0.1 * (lvl - diff)), 0.5, 1.5)
		var btf = r.get("batch_time_factors", [])
		if typeof(btf) == TYPE_ARRAY and btf.size() >= 2 and unit_index > 0:
			t *= 1.0 - float(btf[0]) / 200.0
		return max(10.0, t)

	## Can the survivor get every quality and tool group somehow?
	func tools_obtainable(s, quals: Array, tools: Array, bq: Dictionary = {}, bt: Array = []) -> bool:
		for g in quals:
			var ok := false
			for q in g:
				if s.quality_level(q.id) >= q.level or int(bq.get(q.id, -999)) >= q.level or not find_tool_source(s, "q", [q], true).is_empty():
					ok = true
					break
			if not ok:
				return false
		for g in tools:
			var ok := false
			for t in g:
				if Power.alt_ready(world, s, str(t[0]), int(t[1]) if t.size() > 1 else -1, bt) or not find_tool_source(s, "t", [t], true).is_empty():
					ok = true
					break
			if not ok:
				return false
		return true

	## Where to get a tool: a free item on the map, or a survivor who is not
	## using it (they drop it where they stand). Returns {cell, id} or {}.
	func find_tool_source(s, kind: String, group: Array, dry: bool = false) -> Dictionary:
		var map = world.map
		var best := {}
		var bd := INF
		for i in map.items:
			if map.restricted.has(i):
				continue
			var c: Vector2i = map.cell_of_idx(i)
			for it in map.items[i]:
				if map.free_at(c, it.id) <= 0:
					continue
				if _matches(it.id, kind, group) and _charged(it, kind, group):
					var dd := Vector2(c - s.cell()).length()
					if dd < bd:
						bd = dd
						best = {"cell": c, "id": it.id}
		if not best.is_empty():
			return best
		for o in world.survivors:
			if o == s or not o.alive or o.controlled:
				continue
			for it in o.inventory:
				if _matches(it.id, kind, group) and _charged(it, kind, group) and not o.needs_item_now(it.id):
					if dry:
						return {"cell": o.cell(), "id": it.id}
					o.drop_item(it)
					Game.note("other", tr("%s hands over a %s.") % [o.sname, Content.item_name(it.id)], Color(0.7, 0.7, 0.65))
					return {"cell": o.cell(), "id": it.id}
		return _power_source(s, kind, group)

	## Enough charge in it for what's asked (a recipe's charges, or one use
	## of a powered tool doing a job by its quality)?
	func _charged(it: Dictionary, kind: String, group: Array) -> bool:
		if not Power.powered(it.id):
			return true
		var need := 0
		if kind == "q":
			need = Power.per_use(it.id)
		else:
			for t in group:
				if t[0] == it.id:
					need = maxi(need, int(t[1]) if t.size() > 1 else 0)
		return need <= 0 or Power.charge(it) >= need

	## No charged one anywhere: a flat one (carried, or on the map) and a
	## charged cell that fits it (or the fuel it runs on). {} if not.
	func _power_source(s, kind: String, group: Array) -> Dictionary:
		var map = world.map
		var cands: Array = []   # [tool id, need, carried?, cell]
		for it in s.inventory:
			if Power.powered(it.id) and _matches(it.id, kind, group):
				cands.append([it.id, _need_of(it.id, kind, group), true, s.cell()])
		if cands.is_empty():
			for i in map.items:
				if map.restricted.has(i):
					continue
				var c: Vector2i = map.cell_of_idx(i)
				for it in map.items[i]:
					if Power.powered(it.id) and map.free_at(c, it.id) > 0 and _matches(it.id, kind, group):
						cands.append([it.id, _need_of(it.id, kind, group), false, c])
		for cd in cands:
			var tid: String = cd[0]
			var need: int = maxi(1, int(cd[1]))
			var pw := {}
			if Power.takes_cell(tid):
				var bd := INF
				for i in map.items:
					if map.restricted.has(i):
						continue
					var c: Vector2i = map.cell_of_idx(i)
					for it in map.items[i]:
						if Power.fits(tid, it.id) and Power.charge(it) >= need and map.free_at(c, it.id) > 0:
							var d := Vector2(c - s.cell()).length()
							if d < bd:
								bd = d
								pw = {"kind": "cell", "cell": c, "id": it.id, "n": need}
			else:
				var fuel: String = Power.ammo_of(tid)
				if fuel != "battery" and Content.items.has(fuel) and map.total_free(fuel) >= need:
					var fl: Array = map.find_item(fuel)
					if not fl.is_empty():
						pw = {"kind": "fuel", "cell": fl[0][0], "id": fuel, "n": maxi(need, int(Content.item(tid).get("max_charges", need)))}
			if not pw.is_empty():
				return {"cell": cd[3], "id": tid, "have": cd[2], "power": pw}
		return {}

	func _need_of(id: String, kind: String, group: Array) -> int:
		if kind == "q":
			return Power.per_use(id)
		for t in group:
			if t[0] == id:
				return int(t[1]) if t.size() > 1 else 0
		return 0

	func _matches(id: String, kind: String, group: Array) -> bool:
		if kind == "q":
			var qs := Content.item_qualities(id)
			for q in group:
				if int(qs.get(q.id, -999)) >= q.level:
					return true
			return false
		for t in group:
			if t[0] == id:
				return true
		return false

	func _resupply(s):
		if not s.is_ranged():
			return null
		var gun: Dictionary = s.wielded()
		var _gi: Dictionary = Content.gun_info(gun.id)
		if s.ammo_carried() + int(gun.get("loaded", 0)) >= Gunmods.capacity(gun):
			return null
		var best = null
		var bd := INF
		for aid in s.compatible_ammo():
			for e in world.map.find_item(aid):
				var dd := Vector2(e[0] - s.cell()).length()
				if dd < bd:
					bd = dd
					best = [e[0], aid, e[1]]
		if best == null or bd > 60.0:
			return null
		var n: int = min(best[2], Gunmods.capacity(gun) * 3)
		var j := ResupplyJob.new(best[0], best[1], n)
		j.reserve(world.map, best[0], best[1], n)
		return j


# ================================================================ needs jobs

const Needs = preload("res://scripts/game/needs.gd")


## Goes to an item (inventory or map), then eats / drinks / applies it.
class ConsumeJob extends Job:
	var mode := "eat"          # eat, drink, treat
	var src := {}              # {"inv": true, "id"} or {"cell", "id"} or {"water": cell}
	var stand := Vector2i(-1, -1)
	var work := 0.0
	var portions := 0

	func _init(m: String, source: Dictionary) -> void:
		mode = m
		src = source
		kind = "need"
		label = {"eat": tr("Eating"), "drink": tr("Drinking"), "treat": tr("Treating wounds")}[m]

	func step(s, dt: float) -> int:
		var map = s.world.map
		if phase == 0:
			if src.has("inv"):
				phase = 2
			else:
				var c: Vector2i = src.get("cell", src.get("water", src.get("graze", Vector2i.ZERO)))
				stand = c if map.passable_s(c) and not map.is_hazard(c) and not src.has("water") else map.adjacent_standable(c, s.cell())
				if map.passable_s(c) and map.move_cost(c) > 0 and not map.is_hazard(c):
					stand = c
				if stand.x < 0:
					return FAILED
				phase = 1
		if phase == 1:
			var r: int = s.go_to(stand, dt)
			if r == FAILED:
				return FAILED
			if r != ARRIVED:
				return RUNNING
			if src.has("cell"):
				unreserve_one(map, src.cell, src.id)
				var id: String = src.id
				if Needs.is_food_package(id):
					var got: Array = map.take(src.cell, id, 1)
					if got.is_empty():
						return FAILED
					var contents := Needs.unpack(id, s.world.rng)
					Game.note("other", tr("%s opens a %s.") % [s.sname, Content.item_name(id)], Color(0.7, 0.7, 0.65))
					var best := ""
					for it in contents:
						if (mode == "eat" and Needs.is_food(it.id)) or (mode == "drink" and Needs.is_drink(it.id)):
							if best == "":
								best = it.id
					# the food (or drink) they came for in hand; the rest on the floor
					var rest: Array = []
					var took := false
					for it in contents:
						if not took and best != "" and it.id == best:
							took = true
							it["auto_tool"] = true   # what isn't eaten goes back
							it["from"] = [stand.x, stand.y]
							it["using"] = true
							s.inventory_add(it)
						else:
							rest.append(it)
					if not rest.is_empty():
						map.add_items(stand if map.passable_s(stand) else map.nearest_passable(stand), rest)
					if best == "":
						return DONE
					src = {"inv": true, "id": best}
				elif Supplies.is_liquid(id):
					# drink on the spot, from the bottle (or tank) where it stands
					if map.count_at(src.cell, id) <= 0:
						return FAILED
					src = {"tile": src.cell, "id": id}
				else:
					var got: Array = map.take(src.cell, id, 1, false)
					if got.is_empty():
						return FAILED
					for it in got:
						it["auto_tool"] = true
						it["from"] = [src.cell.x, src.cell.y]
						it["using"] = true   # (eaten here: doesn't take pack room)
						s.inventory_add(it)
					src = {"inv": true, "id": id}
			phase = 2
		if phase == 2:
			s.working = false
			work += dt * Game.clock_scale
			s.doing = true
			if work < 120.0:
				return RUNNING
			work = 0.0
			if mode != "treat":
				Sfx.activity(s.position, "drink" if mode == "drink" or src.has("water") else "eat")
			if src.has("graze"):
				# (a Ruminant or Grazer eats the plants where they grow; they grow back)
				var gk: float = float(Content.balance().get("needs", {}).get("graze_kcal", 250.0))
				s.kcal_deficit = maxf(-200.0, s.kcal_deficit - gk)
				portions += 1
				return DONE if s.kcal_deficit < 150.0 or portions >= 4 else RUNNING
			if src.has("water"):
				s.thirst = max(-50.0, s.thirst - 150.0)
				if portions == 0:
					Supplies.on_drink(s, Supplies.DIRTY)
				return DONE if s.thirst < 20.0 or portions >= 3 else _again()
			if src.has("tile"):
				if mode == "treat":
					# (disinfectant from its bottle where it stands)
					if map.count_at(src.tile, src.id) <= 0:
						return FAILED
					if Needs.apply_medicine(s, src.id):
						map.take(src.tile, src.id, 1, false)
						Game.note("other", tr("%s uses %s.") % [s.sname, Content.item_name(src.id)], Color(0.6, 1, 0.6))
					return DONE
				var sip: Array = map.take(src.tile, src.id, 1, false)
				if sip.is_empty():
					return DONE if portions > 0 else FAILED
				Needs.consume_portion(s, src.id)
				if portions == 0 and (src.id == Supplies.DIRTY or Supplies.is_rotten(sip[0])):
					if src.id == Supplies.DIRTY:
						Supplies.on_drink(s, Supplies.DIRTY)
					else:
						Supplies.on_consume(s, src.id)
				portions += 1
				if (mode == "drink" and s.thirst > 20.0 or mode == "eat" and s.kcal_deficit > 150.0) and portions < 4 and map.count_at(src.tile, src.id) > 0:
					return RUNNING
				return DONE
			if not s.has_item(src.id):
				return DONE if portions > 0 else FAILED
			if mode == "treat":
				if Needs.apply_medicine(s, src.id):
					s.inventory_take(src.id, 1)
					Game.note("other", tr("%s uses %s.") % [s.sname, Content.item_name(src.id)], Color(0.6, 1, 0.6))
				return DONE
			Needs.consume_portion(s, src.id)
			if portions == 0:
				Supplies.on_consume(s, src.id)
			s.inventory_take(src.id, 1)
			portions += 1
			if mode == "eat" and s.kcal_deficit > 150.0 and portions < 4 and s.has_item(src.id):
				return RUNNING
			if mode == "drink" and s.thirst > 20.0 and portions < 4 and s.has_item(src.id):
				return RUNNING
			return DONE
		return RUNNING

	func _again() -> int:
		portions += 1
		return RUNNING


## Farm work on one tile: "till" (a digging tool, then dig the plot into a
## mound), "sow" (fetch a seed from storage, plant it) or "reap" (harvest
## a ripe plant onto the tile).
class FarmJob extends Job:
	var what := ""
	var c := Vector2i.ZERO
	var plot = null
	var seed := ""
	var src := Vector2i(-1, -1)
	var fetch
	var work := 0.0
	var need := 60.0

	func _init(kind_: String, cell: Vector2i, p, seed_id: String = "", from: Vector2i = Vector2i(-1, -1)) -> void:
		what = kind_
		c = cell
		plot = p
		seed = seed_id
		src = from
		kind = "farm"
		var fc: Dictionary = Farming.cfg()
		match what:
			"till":
				label = tr("Tilling a plot")
				need = Units.time_s(fc.get("till_time", "20 m"))
				fetch = ToolFetch.new([[{"id": "DIG", "level": 1}]], [])
			"sow":
				label = tr("Planting %s") % Farming.plant_name(seed_id)
				need = Units.time_s(fc.get("plant_time", "5 m"))
			_:
				label = tr("Harvesting crops")
				need = Units.time_s(fc.get("reap_time", "5 m"))

	func step(s, dt: float) -> int:
		var world = s.world
		var map = world.map
		match phase:
			0:
				if fetch != null:
					var r: int = fetch.step(self, s, dt)
					if r == FAILED:
						return FAILED
					if r != DONE:
						return RUNNING
				phase = 1
			1:
				# a seed from storage
				if what == "sow":
					var stand: Vector2i = src if map.passable_s(src) and not map.is_hazard(src) else map.adjacent_standable(src, s.cell())
					var r: int = s.go_to(stand, dt)
					if r == FAILED:
						return FAILED
					if r != ARRIVED:
						return RUNNING
					unreserve_one(map, src, seed)
					var got: Array = map.take(src, seed, 1)
					if got.is_empty():
						return FAILED
					s.carrying.append_array(got)
				phase = 2
			2:
				var stand2: Vector2i = c if map.passable_s(c) and not map.is_hazard(c) else map.adjacent_standable(c, s.cell())
				var r: int = s.go_to(stand2, dt)
				if r == FAILED:
					return FAILED
				if r == ARRIVED:
					phase = 3
			3:
				s.face_toward(map.center(c))
				s.working = true
				var rate := 1.0
				if what == "till":
					if s.quality_level("DIG") <= 0:
						return FAILED
					rate = 0.6 + 0.05 * s.st
					Sfx.tool(map.center(c), "shovel", 60.0, 1400)
				work += dt * Game.clock_scale * rate
				s.doing = true
				label = "%s (%d%%)" % [label.get_slice(" (", 0), int(100.0 * work / need)]
				if work < need:
					return RUNNING
				match what:
					"till":
						if not Farming.plot_ok(world, c) or map.has_furn(c):
							return FAILED
						map.set_ter(c, "t_dirtmound")
						s.practice("survival", 2)
					"sow":
						if map.has_furn(c) or world.plants.has(map.idx(c)) or map.ter_id(c) != "t_dirtmound":
							return FAILED
						s.carrying.clear()
						Farming.plant(world, c, seed)
						Sfx.activity(map.center(c), "plant")
						s.practice("survival", 2)
					_:
						var got: Array = Farming.reap(world, c, s)
						if not got.is_empty():
							Sfx.activity(map.center(c), "harvest")
							var parts: PackedStringArray = []
							for it in got:
								parts.append("%d %s" % [it.n, Content.item_name(it.id, it.n)])
							Game.note("other", tr("%s harvested: %s.") % [s.sname, ", ".join(parts)], Color(0.75, 0.95, 0.65), c)
				return DONE
		return RUNNING

	func finish(s, result: int) -> void:
		if plot != null:
			plot.worker = null
			if result != DONE:
				plot.cooldown = 30.0
		if result != DONE:
			s.drop_carrying()


## Walk over to a stranger (on a raid) and try to talk them into joining.
## Walks up to a vehicle and gets in (at the wheel, or as a passenger), or
## takes hold of a cart to pull it.
## Walks into a vehicle (its doors open for them) and sits down: at the
## wheel, in a free seat, or in the seat asked for; or takes hold of a cart.
class VehicleUseJob extends Job:
	var veh
	var how := "board"   # "drive", "board", "drag", "seat"
	var seat := -1
	var walk_fail := false

	func _init(v, h: String, seat_i: int = -1) -> void:
		veh = v
		how = h
		seat = seat_i
		kind = "order"
		label = {"drive": tr("Going to drive the "), "board": tr("Getting into the "), "drag": tr("Going to pull the "), "seat": tr("Taking a seat in the ")}.get(h, "") + v.vname

	## The seat to go for (keeps the one asked for).
	func _want_seat(s) -> int:
		if seat >= 0 and seat < veh.parts.size() and not veh.broken(veh.parts[seat]):
			for o in veh.riders:
				if veh.riders[o] == seat and o != s:
					return -1
			return seat
		if how == "drive":
			return veh.free_seat(true) if veh.driver == null else -1
		var f: int = veh.free_seat(false)
		return f if f >= 0 else (veh.free_seat(true) if veh.driver == null else -1)

	func step(s, dt: float) -> int:
		if not is_instance_valid(veh) or veh.parts.is_empty():
			return FAILED
		var map = s.world.map
		if how == "drag":
			return _drag(s, dt)
		var si := _want_seat(s)
		if si < 0:
			if how == "drive":
				Game.note("other", tr("No one can drive the %s: %s.") % [veh.vname, tr("someone is already driving") if veh.driver != null else tr("no seat at the controls")])
			else:
				Game.note("other", tr("No free seat in the %s.") % veh.vname)
			return FAILED
		var V = load("res://scripts/vehicles/vehicles.gd")
		var sc: Vector2i = veh.mount_cell(veh.parts[si].mount)
		var close: float = s.position.distance_to(map.center(sc))
		# at the seat (or as near as they can get to it, if the way in is shut)
		if close <= s.T() * (0.6 if not walk_fail else 1.5) or (walk_fail and _near_vehicle(s) <= s.T() * 1.5):
			s.moving = false
			var Sys = load("res://scripts/vehicles/vehicle_systems.gd")
			if close > s.T() * 0.6 and veh.locked and veh.parts.any(func(p): return Sys.door_locked(veh, p) and not veh.broken(p)):
				Game.note("other", tr("The %s is locked.") % veh.vname)
				return FAILED
			var at_wheel: bool = veh.parts_at(veh.parts[si].mount).any(func(o): return V.has_flag(o.id, "CONTROLS") and not veh.broken(o))
			var drive: bool = (how == "drive" or (how == "seat" and at_wheel)) and veh.driver == null and at_wheel
			veh.board(s, si, drive)
			return DONE
		if absf(veh.v) > 0.5:
			return RUNNING   # wait for it to stop
		if not walk_fail:
			if s.path_goal != sc or s.at_path_end():
				if not s.set_path(sc, map.astar_s, false) or s.path.is_empty():
					walk_fail = true
			if not walk_fail:
				if s.follow_path(dt):
					s.step_to(map.center(sc), dt)
				return RUNNING
		# no way in on foot (windows all round): up to the side, and in
		var near_c = _nearest_cell(s)
		if s.at_path_end() or s.path_goal.distance_to(near_c) > 1.5:
			var st: Vector2i = map.adjacent_standable(near_c, s.cell())
			if st.x < 0 or not s.set_path(st, map.astar_s, true):
				return FAILED
		s.follow_path(dt)
		return RUNNING

	func _nearest_cell(s) -> Vector2i:
		var best := Vector2i.ZERO
		var bd := INF
		for m in veh.mounts():
			var d: float = veh.mount_point(m).distance_to(s.position)
			if d < bd:
				bd = d
				best = veh.mount_cell(m)
		return best

	func _near_vehicle(s) -> float:
		var bd := INF
		for m in veh.mounts():
			bd = min(bd, veh.mount_point(m).distance_to(s.position))
		return bd

	func _drag(s, dt: float) -> int:
		var map = s.world.map
		if _near_vehicle(s) <= s.T() * 1.5:
			s.moving = false
			if not veh.draggable() or (veh.dragger != null and veh.dragger != s):
				return FAILED
			s.start_drag(veh)
			return DONE
		var near_c := _nearest_cell(s)
		if s.at_path_end() or s.path_goal.distance_to(near_c) > 1.5:
			var st: Vector2i = map.adjacent_standable(near_c, s.cell())
			if st.x < 0 or not s.set_path(st, map.astar_s, true):
				return FAILED
		s.follow_path(dt)
		return RUNNING


## Walks to a vehicle's cargo space and packs things from their pack into
## it: one kind of item (all of it), or everything but what's in hand.
## Walks up to a vehicle part and does something there for a while (round
## 25): "pry" a locked door open, "drain" a tank into containers, "pump"
## fuel from a gas pump nearby, "rack" a bike onto it.
## Switching a bot on at a tile, or off again: walks up to it,
## works a moment, then the robot or turret is up (friendly, if the roll
## goes their way), or back in their pack.
class BotJob extends Job:
	var cell := Vector2i.ZERO
	var item := ""
	var bot = null      # switching off: the friendly monster
	var work := 0.0
	var arrived := false

	func _init(c: Vector2i, id: String, m = null) -> void:
		cell = c
		item = id
		bot = m
		kind = "order"
		var Bots = load("res://scripts/game/bots.gd")
		label = (tr("Switching off the %s") % Content.tr_name(m.mtype.get("name", "bot"))) if m != null else (tr("Switching on the %s") % Bots.bot_name(id))

	func step(s, dt: float) -> int:
		var map = s.world.map
		var at: Vector2i = bot.cell() if bot != null and is_instance_valid(bot) else cell
		if bot != null and (not is_instance_valid(bot) or not bot.alive):
			return FAILED
		if Vector2(s.cell() - at).length() <= 1.5:
			s.moving = false
			work += dt
			s.doing = true
			if work >= 2.0:
				if bot != null:
					s.world.deactivate_ally(bot, s)
					return DONE
				return DONE if load("res://scripts/game/bots.gd").activate(s.world, s, item, cell) != null else FAILED
			return RUNNING
		if s.at_path_end() or s.path_goal.distance_to(at) > 1.5:
			if arrived:
				return FAILED
			var st: Vector2i = at if map.passable_s(at) and bot == null else map.adjacent_standable(at, s.cell())
			if st.x < 0 or not s.set_path(st, map.astar_s, true):
				return FAILED
		if s.follow_path(dt):
			arrived = true
		return RUNNING


class VehicleActJob extends Job:
	var veh
	var part
	var act := ""
	var secs := 3.0
	var other = null
	var arrived := false
	var work := 0.0

	func _init(v, p, a: String, o = null) -> void:
		veh = v
		part = p
		act = a
		other = o
		kind = "order"
		secs = {"pry": 4.0, "drain": 3.0, "pump": 4.0, "siphon": 4.0, "rack": 3.0, "genstart": 1.5, "genstop": 1.0, "plug": 3.0, "unplug": 2.0}.get(a, 3.0)
		if a == "paint":
			secs = 4.0 + 1.5 * maxi(1, Paint.targets(v).size())   # (CBN: half a minute a part)
		label = {"pry": tr("Prying the %s open"), "drain": tr("Draining the %s's tank"), "pump": tr("Filling the %s up at the pump"),
			"siphon": tr("Siphoning fuel from the %s"), "rack": tr("Racking a bike on the %s"), "genstart": tr("Starting the %s"), "genstop": tr("Stopping the %s"),
			"plug": tr("Plugging the %s into the grid"), "unplug": tr("Unplugging the %s"), "paint": tr("Painting the %s")}.get(a, "At the %s") % v.vname

	var _fetch := Vector2i(-1, -1)
	var _fetched := false

	func step(s, dt: float) -> int:
		if not is_instance_valid(veh) or veh.parts.find(part) < 0:
			return FAILED
		var map = s.world.map
		# cabling up with a cable from storage: fetch it first
		if act == "plug" and not _fetched:
			var r: int = _fetch_cable(s, dt)
			if r != RUNNING + 100:
				return r
		# a paint job: spray cans from storage until they've got enough
		if act == "paint" and not _fetched:
			var r2: int = _fetch_paint(s, dt)
			if r2 != RUNNING + 100:
				return r2
		var c: Vector2i = veh.mount_cell(part.mount)
		var near: bool = s.in_vehicle == veh or s.position.distance_to(veh.mount_point(part.mount)) <= s.T() * (1.6 if not arrived else 2.6)
		if near:
			s.moving = false
			work += dt
			s.doing = true
			label = label.split(" (")[0] + " (%d%%)" % int(work / secs * 100.0)
			# CBN: a crowbar at the doors, the gas pump running
			if act == "pry":
				Sfx.tool(veh.mount_point(part.mount), "crowbar", 70.0, 1300)
			elif act == "pump":
				Sfx.tool(veh.mount_point(part.mount), "gaspump", 60.0, 2500)
			if work >= secs:
				return DONE if VehicleActJob.do_act(s, veh, part, act, other) else FAILED
			return RUNNING
		if absf(veh.v) > 0.5:
			return RUNNING
		if s.at_path_end() or s.path_goal.distance_to(c) > 2.5:
			if arrived:
				return FAILED
			var st: Vector2i = c if map.passable_s(c) and not map.is_hazard(c) else map.adjacent_standable(c, s.cell())
			if st.x < 0 or not s.set_path(st, map.astar_s, true):
				return FAILED
		if s.follow_path(dt):
			arrived = true
		return RUNNING

	## The cable, from storage if it's there (and not in their pack or the
	## vehicles'). RUNNING+100 = got it (or didn't need to): carry on.
	func _fetch_cable(s, dt: float) -> int:
		var g = s.world.grid
		var tg = other
		if tg == null:
			_fetched = true
			return RUNNING + 100
		var d: float = Grid.dist_to_cell(veh, tg.conn) if tg.kind == "grid" else Grid.dist_between(veh, tg.veh)
		var src: Dictionary = g.find_cable(s, [veh, tg.veh], d)
		if src.is_empty() or src.from != "storage":
			_fetched = true
			return RUNNING + 100
		if _fetch.x < 0:
			var at: Array = s.world.map.find_item(str(src.id))
			if at.is_empty():
				_fetched = true
				return RUNNING + 100
			_fetch = at[0][0]
			var st: Vector2i = _fetch if s.world.map.passable_s(_fetch) and not s.world.map.is_hazard(_fetch) else s.world.map.adjacent_standable(_fetch, s.cell())
			if st.x < 0 or not s.set_path(st, s.world.map.astar_s, true):
				return FAILED
			label = tr("Fetching a %s for the %s") % [Content.item_name(str(src.id)), veh.vname]
		if s.follow_path(dt) or s.cell().distance_to(_fetch) <= 1.5:
			var got: Array = s.world.map.take(_fetch, str(src.id), 1)
			for it in got:
				s.inventory_add(it)
			_fetched = true
			label = tr("Plugging the %s in") % veh.vname
			return RUNNING + 100 if not got.is_empty() else FAILED
		return RUNNING


	## A paint job's paint: cans of that colour (or a chipper to strip it)
	## from storage, until they've got enough for the job.
	func _need_paint() -> int:
		var col: Color = other
		return Paint.cost(veh, col) if col.a > 0.0 else 1

	func _fetch_paint(s, dt: float) -> int:
		var col: Color = other
		var need: int = _need_paint()
		if Paint.carried(s, col) >= need or s.world.mode != "base":
			_fetched = true
			return RUNNING + 100
		var map = s.world.map
		var useful := func(it): return Paint.sprays(it, col) and Paint.charges(it) > 0
		if _fetch.x < 0:
			for id in [Paint.CAN, Paint.SUPER_CAN, Paint.CHIPPER]:
				for e in map.find_item(id):
					if _fetch.x < 0 and map.items.get(map.idx(e[0]), []).any(useful):
						_fetch = e[0]
			if _fetch.x < 0:
				Game.note("other", tr("%s cannot paint the %s: not enough %s (%d charges).") % [s.sname, veh.vname,
					tr("%s spray paint") % Paint.color_name(col) if col.a > 0.0 else tr("paint chippers"), need], Color(1, 0.75, 0.5))
				return FAILED
			var st: Vector2i = _fetch if map.passable_s(_fetch) and not map.is_hazard(_fetch) else map.adjacent_standable(_fetch, s.cell())
			if st.x < 0 or not s.set_path(st, map.astar_s, true):
				return FAILED
			label = tr("Fetching %s for the %s") % [tr("spray paint") if col.a > 0.0 else tr("a paint chipper"), veh.vname]
		if s.follow_path(dt) or s.cell().distance_to(_fetch) <= 1.5:
			for it in map.items.get(map.idx(_fetch), []).duplicate():
				if useful.call(it) and Paint.carried(s, col) < need:
					if map.take_inst(_fetch, it):
						s.inventory_add(it)
			_fetch = Vector2i(-1, -1)
			label = tr("Painting the %s") % veh.vname
			if Paint.carried(s, col) >= need:
				_fetched = true
				return RUNNING + 100
		return RUNNING

	static func do_act(s, veh_, part_, act_: String, other_) -> bool:
		var VS = load("res://scripts/vehicles/vehicle_systems.gd")
		match act_:
			"paint":
				# CBN: a charge a part, as far as the paint goes
				var col: Color = other_
				var have: int = Paint.carried(s, col)
				var need: int = Paint.cost(veh_, col)
				if have <= 0:
					Game.note("other", Lang.t("%s has no %s.") % [s.sname, Lang.t("%s spray paint") % Paint.color_name(col) if col.a > 0.0 else Lang.t("paint chipper")], Color(1, 0.75, 0.5))
					return false
				var n: int = Paint.apply(veh_, col, have)
				if col.a > 0.0:
					Paint.use_carried(s, col, n)
				if col.a == 0.0:
					Game.note("other", Lang.t("%s strips the paint from the %s.") % [s.sname, veh_.vname], Color(0.75, 0.9, 1.0))
				elif n < need:
					Game.note("other", Lang.t("%s paints the %s %s, but the paint runs out (%d of %d parts).") % [s.sname, veh_.vname, Paint.color_name(col), n, need], Color(1, 0.8, 0.55))
				else:
					Game.note("other", Lang.t("%s paints the %s %s.") % [s.sname, veh_.vname, Paint.color_name(col)], Color(0.75, 0.9, 1.0))
				return true
			"genstart":
				veh_.run_parked = true
				Game.note("other", Lang.t("%s starts the %s's engine.") % [s.sname, veh_.vname], Color(0.75, 0.9, 1.0))
				return true
			"genstop":
				veh_.run_parked = false
				Game.note("other", Lang.t("%s switches the %s off.") % [s.sname, veh_.vname], Color(0.75, 0.9, 1.0))
				return true
			"plug":
				# CBN: a cable from the vehicle to a cable connector or to
				# another vehicle (other: a target from Grid.targets, or null:
				# the nearest connector)
				var g = s.world.grid
				var tg = other_
				if tg == null:
					var ts: Array = g.targets(veh_).filter(func(t): return t.kind == "grid")
					tg = ts[0] if not ts.is_empty() else null
				if tg == null:
					Game.note("other", Lang.t("No cable connector to plug the %s into.") % veh_.vname, Color(1, 0.75, 0.5))
					return false
				var d: float = Grid.dist_to_cell(veh_, tg.conn) if tg.kind == "grid" else Grid.dist_between(veh_, tg.veh)
				var src: Dictionary = g.find_cable(s, [veh_, tg.veh], d)
				if src.is_empty():
					Game.note("other", Lang.t("%s needs a cable that reaches %.0f tiles.") % [s.sname, d], Color(1, 0.75, 0.5))
					return false
				if not g.take_cable(s, src):
					return false
				g.link(veh_, tg, str(src.id))
				Game.note("other", Lang.t("%s connects the %s to %s with a %s.") % [s.sname, veh_.vname, Lang.t("the grid") if tg.kind == "grid" else Lang.t("the ") + tg.veh.vname, Content.item_name(str(src.id))], Color(0.75, 0.9, 1.0))
				return true
			"unplug":
				var what: String = s.world.grid.link_text(veh_)
				s.world.grid.unlink(veh_, s)
				Game.note("other", Lang.t("%s disconnects the %s from %s.") % [s.sname, veh_.vname, what if what != "" else Lang.t("the grid")], Color(0.75, 0.9, 1.0))
				return true
			"pry":
				return VS.pry_door(veh_, s)
			"drain":
				var ml: int = VS.drain_tank(veh_, part_, s)
				Game.note("other", Lang.t("%s drains %.1f L of %s.") % [s.sname, ml / 1000.0, Content.item_name(str(part_.fuel_id)) if str(part_.fuel_id) != "" else "it"] if ml > 0 else Lang.t("%s has nothing to put it in.") % s.sname, Color(0.75, 0.9, 1.0))
				return ml > 0
			"pump":
				var pumps: Array = VS.pumps_near(veh_)
				var got := 0
				for e in pumps:
					got += VS.fill_from_pump(veh_, e[1])
				Game.note("other", Lang.t("The %s takes %.1f L at the pump.") % [veh_.vname, got / 1000.0] if got > 0 else Lang.t("The pump is empty or the tanks are full."), Color(0.75, 0.9, 1.0))
				return got > 0
			"siphon":
				if other_ == null or not is_instance_valid(other_):
					return false
				var id: String = ""
				for p in VS.tanks(other_):
					if float(p.fuel) > 0.0 and str(p.fuel_id) != "" and veh_.stats().fuel_types.has(str(p.fuel_id)):
						id = str(p.fuel_id)
				if id == "":
					Game.note("other", Lang.t("The %s has no fuel the %s can use.") % [other_.vname, veh_.vname])
					return false
				var n: int = VS.siphon(other_, veh_, id)
				Game.note("other", Lang.t("%s siphons %.1f L of %s from the %s.") % [s.sname, n / 1000.0, Content.item_name(id), other_.vname], Color(0.75, 0.9, 1.0))
				return n > 0
			"rack":
				if other_ == null or not is_instance_valid(other_):
					return false
				var nm: String = other_.vname
				if VS.rack(veh_, other_):
					Game.note("other", Lang.t("%s racks the %s on the %s.") % [s.sname, nm, veh_.vname], Color(0.75, 0.9, 1.0))
					return true
				return false
		return false


## Walks to a vehicle's cargo space and takes things out of it into their
## pack (all of one kind, or everything), as much as they can carry.
class VehicleUnstowJob extends Job:
	var veh
	var part
	var what := "*"
	var arrived := false

	func _init(v, p, w: String) -> void:
		veh = v
		part = p
		what = w
		kind = "order"
		label = tr("Taking things out of the %s") % v.vname

	func step(s, dt: float) -> int:
		if not is_instance_valid(veh) or veh.parts.find(part) < 0:
			return FAILED
		var map = s.world.map
		var c: Vector2i = veh.mount_cell(part.mount)
		if s.in_vehicle == veh or s.position.distance_to(veh.mount_point(part.mount)) <= s.T() * 1.6 \
				or (arrived and s.position.distance_to(veh.mount_point(part.mount)) <= s.T() * 2.6):
			s.moving = false
			unstow(s, veh, part, what)
			return DONE
		if absf(veh.v) > 0.5:
			return RUNNING
		if s.at_path_end() or s.path_goal.distance_to(c) > 2.5:
			if arrived:
				return FAILED
			var st: Vector2i = c if map.passable_s(c) and not map.is_hazard(c) else map.adjacent_standable(c, s.cell())
			if st.x < 0 or not s.set_path(st, map.astar_s, true):
				return FAILED
		if s.follow_path(dt):
			arrived = true
		return RUNNING

	## Takes them now (what fits in their pack, by weight and volume);
	## returns how many items came out.
	static func unstow(s, veh_, part_, what_: String) -> int:
		var VSysL = load("res://scripts/vehicles/vehicle_systems.gd")
		if VSysL.cargo_locked(veh_, part_):
			Game.note("other", Lang.t("The %s's %s is locked.") % [veh_.vname, VSysL.V.pname(part_.id)], Color(1, 0.75, 0.5))
			return 0
		var got := 0
		var full := false
		var i := 0
		while i < part_.items.size():
			var it: Dictionary = part_.items[i]
			if what_ != "*" and not Supplies.is_as(it, what_):
				i += 1
				continue
			var wg: float = max(0.001, Supplies.inst_weight_g(it) / max(1, int(it.n)))
			var vml: float = max(0.0, Content.item_volume_ml(it.id, 1))
			var room_v: float = s.volume_capacity_ml() - s.carried_volume_ml()
			var can: int = int(s.capacity_left_g() / wg)
			if vml > 0.0:
				can = min(can, int(room_v / vml))
			if it.has("loaded"):
				can = min(can, 1)
			if can <= 0:
				full = true
				i += 1
				continue
			if can >= int(it.n):
				part_.items.remove_at(i)
				s.inventory_add(it)
				got += int(it.n)
				continue
			var bit: Dictionary = it.duplicate(true)
			bit.n = can
			it.n = int(it.n) - can
			s.inventory_add(bit)
			got += can
			full = true
			i += 1
		veh_.dirty()
		if got > 0:
			Game.note("other", Lang.n("%s takes %d thing out of the %s%s.", "%s takes %d things out of the %s%s.", got) % [s.sname, got, veh_.vname, Lang.t(" (carrying capacity reached)") if full else ""], Color(0.75, 0.9, 1.0))
		elif full:
			Game.note("other", Lang.t("%s cannot carry any more.") % s.sname, Color(1, 0.75, 0.5))
		return got


class VehicleStowJob extends Job:
	var veh
	var part
	var what := "*"

	func _init(v, p, w: String) -> void:
		veh = v
		part = p
		what = w
		kind = "order"
		label = tr("Packing into the %s") % v.vname

	func step(s, dt: float) -> int:
		if not is_instance_valid(veh) or veh.parts.find(part) < 0:
			return FAILED
		var map = s.world.map
		var c: Vector2i = veh.mount_cell(part.mount)
		if s.in_vehicle == veh or s.position.distance_to(veh.mount_point(part.mount)) <= s.T() * 1.6:
			s.moving = false
			stow(s, veh, part, what)
			return DONE
		if absf(veh.v) > 0.5:
			return RUNNING
		if arrived and s.position.distance_to(veh.mount_point(part.mount)) <= s.T() * 2.6:
			s.moving = false
			stow(s, veh, part, what)   # as near as they get (reaching in)
			return DONE
		if s.at_path_end() or s.path_goal.distance_to(c) > 2.5:
			if arrived:
				return FAILED
			var st: Vector2i = c if map.passable_s(c) and not map.is_hazard(c) else map.adjacent_standable(c, s.cell())
			if st.x < 0 or not s.set_path(st, map.astar_s, true):
				return FAILED
		if s.follow_path(dt):
			arrived = true
		return RUNNING

	var arrived := false

	## Moves it now; returns how many stacks went in.
	static func stow(s, veh_, part_, what_: String) -> int:
		var ids: Array = []
		var held = s.inventory[s.wield] if s.wield >= 0 and s.wield < s.inventory.size() else null
		for e in Supplies.view(s.inventory.filter(func(x): return not is_same(x, held))):
			if e.id in ids:
				continue
			if what_ == "*" or e.id == what_:
				ids.append(e.id)
		var n := 0
		var full := false
		for id in ids:
			var cnt := 0
			for e in Supplies.view(s.inventory.filter(func(x): return not is_same(x, held))):
				if e.id == id:
					cnt += 1 if e.has("loaded") else int(e.n)
			var insts: Array = s.pack_remove(id, cnt)
			var back: Array = veh_.cargo_add_to(part_, insts)
			for it in back:
				s.inventory_add(it)
				full = true
			n += insts.size() - back.size()
		if full:
			Game.note("other", Lang.t("Not everything fits in the %s's %s.") % [veh_.vname, load("res://scripts/vehicles/vehicles.gd").pname(part_.id)], Color(1, 0.75, 0.5))
		elif n > 0:
			Game.note("other", Lang.t("%s packs %s into the %s.") % [s.sname, "everything" if what_ == "*" else Content.item_name(what_, 2), veh_.vname], Color(0.7, 0.9, 1.0))
		return n


class TalkJob extends Job:
	var who

	func _init(npc) -> void:
		who = npc
		label = tr("Going to talk to ") + npc.sname
		kind = "order"

	func step(s, dt: float) -> int:
		if not is_instance_valid(who) or not who.alive or who.npc_kind != "neutral":
			return FAILED
		var map = s.world.map
		if map.same_level(s.cell(), who.cell()) and s.position.distance_to(who.position) <= s.T() * 1.6:
			s.moving = false
			var r: String = NpcAi.talk(s.world, who, s)
			Sfx.speech(s)
			Sfx.speech(who)
			if r != "":
				Game.note("other", r, Color(0.7, 0.9, 1.0))
			return DONE
		if s.at_path_end() or s.path_goal.distance_to(who.cell()) > 1.5:
			if not s.set_path(who.cell(), map.astar_s, true):
				return FAILED
		s.follow_path(dt)
		return RUNNING


class SleepJob extends Job:
	var bed := Vector2i(-1, -1)
	var asleep_since := 0.0
	var rest_only := false

	func _init(b: Vector2i, rest: bool = false) -> void:
		bed = b
		rest_only = rest
		kind = "sleep"
		label = tr("Going to bed") if b.x >= 0 else tr("Going to sleep")

	func step(s, dt: float) -> int:
		var world = s.world
		if phase == 0:
			if bed.x >= 0:
				var r: int = s.go_to(bed, dt)
				if r == FAILED:
					world.release_bed(s)
					bed = Vector2i(-1, -1)
				elif r != ARRIVED:
					return RUNNING
			s.sleeping = true
			s.bed = bed
			asleep_since = Game.time
			phase = 1
			return RUNNING
		if not s.sleeping:
			return DONE   # (woken up: by a car coming at them, by fleeing)
		label = (tr("Resting in bed") if rest_only else tr("Sleeping")) if bed.x >= 0 else tr("Sleeping on the floor")
		if world.needs.should_wake(s, rest_only):
			return DONE
		return RUNNING

	func finish(s, _result: int) -> void:
		release(s)
		if s.sleeping:
			var hours := (Game.time - asleep_since) / 3600.0
			if hours > 3.0:
				if s.bed.x >= 0:
					Needs.add_morale(s, "o6_morale_slept_bed", 5.0, 10.0)
				else:
					Needs.add_morale(s, "o6_morale_slept_floor", -5.0, 10.0)
		s.sleeping = false
		s.bed = Vector2i(-1, -1)
		s.world.release_bed(s)


class RelaxJob extends Job:
	var target := Vector2i.ZERO
	var wait := 0.0
	var idle_read := false   # a break taken for want of work: dropped as soon as there's work

	func _init(t: Vector2i) -> void:
		target = t
		kind = "relax"
		label = tr("On a break")

	func step(s, dt: float) -> int:
		if phase == 0:
			var r: int = s.go_to(target, dt)
			if r != MOVING:
				phase = 1
				wait = randf_range(8.0, 16.0)
			return RUNNING
		wait -= dt
		return DONE if wait <= 0.0 else RUNNING


## On a break at recreation furniture: practising a skill (a punching bag)
## or having fun (a pool table). See recreation.gd.
class RecreationJob extends Job:
	var rec_target := Vector2i.ZERO   # the furniture (others count who's at it)
	var rec_kind := "f"
	var rec_id := ""
	var act := {}
	var stand := Vector2i(-1, -1)
	var played := 0.0
	var session := 3600.0
	var idle_read := false   # a break taken for want of work: dropped as soon as there's work

	func _init(pick: Dictionary) -> void:
		rec_target = pick.cell
		rec_kind = pick.kind
		rec_id = pick.id
		act = pick.act
		kind = "relax"
		var hrs: Array = Content.as_array(Recreation.cfg().get("session_hours", [0.75, 1.5]))
		session = randf_range(float(hrs[0]), float(hrs[-1])) * 3600.0
		label = Recreation.label(rec_kind, rec_id, act)

	func step(s, dt: float) -> int:
		var world = s.world
		var map = world.map
		match phase:
			0:
				# (on it if it's something to stand on - a treadmill - else
				# beside it, at a side no one else playing has taken)
				if map.passable_s(rec_target) and map.move_cost(rec_target) > 0 and int(act.get("players", 1)) <= 1:
					stand = rec_target
				else:
					var taken := {}
					for o in world.survivors:
						if o != s and o.job is RecreationJob and o.job.rec_target == rec_target:
							taken[o.job.stand] = true
					var bd := INF
					for d in [Vector2i(0, 1), Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, -1), Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1)]:
						var n: Vector2i = rec_target + d
						if not map.in_bounds(n) or taken.has(n) or not map.passable_s(n) or map.hazard.has(map.idx(n)) or not map.reachable(s.cell(), n):
							continue
						var dd: float = Vector2(n - s.cell()).length()
						if dd < bd:
							bd = dd
							stand = n
				if stand.x < 0:
					return FAILED
				phase = 1
			1:
				var r: int = s.go_to(stand, dt)
				if r == FAILED:
					s.mark_unreach(rec_target, 900.0)
					return FAILED
				if r == ARRIVED:
					if Recreation.why_not(world, s, rec_target, act) != "":
						return FAILED   # (someone else got there first, the power's gone...)
					phase = 2
			2:
				if stand != rec_target:
					s.face_toward(map.center(rec_target))
				var g: float = dt * Game.clock_scale
				played += g
				s.doing = true
				label = Recreation.label(rec_kind, rec_id, act)
				if not Recreation.tick(world, s, act, g):
					return DONE
				if played >= session:
					return DONE
		return RUNNING

	func finish(s, _result: int) -> void:
		Recreation.done(s.world, s, rec_kind, rec_id, rec_target, act, played)
		played = 0.0


## On a break with a game from the stores (cards, chess, a handheld): take
## it out, sit down somewhere and play; others on a break can join in
## (JoinGameJob). See recreation.gd.
class GameJob extends Job:
	var src := Vector2i.ZERO
	var game_id := ""
	var seat := Vector2i(-1, -1)
	var played := 0.0
	var session := 3600.0
	var joiners: Array = []
	var idle_read := false   # a break taken for want of work: dropped as soon as there's work

	func _init(pick: Dictionary) -> void:
		src = pick.cell
		game_id = pick.id
		kind = "relax"
		var hrs: Array = Content.as_array(Recreation.cfg().get("session_hours", [0.75, 1.5]))
		session = randf_range(float(hrs[0]), float(hrs[-1])) * 3600.0
		label = tr("Fetching the %s") % Content.item_name(game_id)

	func _game(s) -> Dictionary:
		for it in s.carrying:
			if str(it.id) == game_id:
				return it
		return {}

	func step(s, dt: float) -> int:
		var world = s.world
		var map = world.map
		match phase:
			0:
				var stand: Vector2i = src if map.passable_s(src) and map.move_cost(src) > 0 else map.adjacent_standable(src, s.cell())
				var r: int = s.go_to(stand, dt)
				if r == FAILED:
					s.mark_unreach(src, 900.0)
					return FAILED
				if r == ARRIVED:
					unreserve_one(map, src, game_id)
					var got: Array = map.take(src, game_id, 1)
					if got.is_empty():
						return FAILED
					for it in got:
						it["using"] = true
					s.carrying.append_array(got)
					seat = world.needs.break_spot(s)
					if seat.x < 0:
						seat = s.cell()
					phase = 1
			1:
				var r: int = s.go_to(seat, dt)
				if r == FAILED or r == ARRIVED:
					phase = 2
			2:
				var it: Dictionary = _game(s)
				if it.is_empty():
					return FAILED
				var g: float = dt * Game.clock_scale
				played += g
				s.doing = true
				if Recreation.game_kind(game_id) == "PORTABLE_GAME":
					it["_drain"] = float(it.get("_drain", 0.0)) + g / 360.0   # (a charge every 6 minutes)
					if float(it._drain) >= 1.0:
						it["loaded"] = maxi(0, Power.charge(it) - int(it._drain))
						it["_drain"] = fmod(float(it._drain), 1.0)
					if Power.charge(it) <= 0:
						Game.note("other", tr("%s's %s has run out of power.") % [s.sname, Content.item_name(game_id)], Color(1, 0.8, 0.5), s.cell())
						return DONE
				joiners = joiners.filter(func(o): return is_instance_valid(o) and o.alive and o.job is JoinGameJob and o.job.host == s)
				var at_table: Array = _at_table(s)   # (the ones still on their way aren't playing yet)
				label = (tr("%s with %s") % [Recreation.game_label(game_id), ", ".join(at_table.map(func(o): return o.sname.get_slice(" ", 0)))]) if not at_table.is_empty() else Recreation.game_label(game_id)
				if played >= session:
					return DONE
		return RUNNING

	func _at_table(s) -> Array:
		return joiners.filter(func(o): return o != null and is_instance_valid(o) and o.job is JoinGameJob and o.job.host == s and o.job.played > 0.0)

	func finish(s, _result: int) -> void:
		release(s)
		Recreation.game_done(s, game_id, played, _at_table(s).size())
		played = 0.0
		s.drop_carrying()


## Joining someone's game on a break: sit by them and play until they stop.
class JoinGameJob extends Job:
	var host
	var game_id := ""
	var stand := Vector2i(-1, -1)
	var played := 0.0
	var idle_read := false

	func _init(h) -> void:
		host = h
		game_id = str(h.job.game_id)
		kind = "relax"
		label = tr("Joining %s's game") % h.sname.get_slice(" ", 0)
		h.job.joiners.append(null)   # (a place kept at the table until they sit down)

	func _hosting() -> bool:
		return is_instance_valid(host) and host.alive and host.job is GameJob and host.job.game_id == game_id

	func step(s, dt: float) -> int:
		var map = s.world.map
		if not _hosting():
			return DONE if played > 0.0 else FAILED
		match phase:
			0:
				var taken := {}
				for o in host.job.joiners:
					if o != null and is_instance_valid(o) and o != s and o.job is JoinGameJob:
						taken[o.job.stand] = true
				var bd := INF
				for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1)]:
					var n: Vector2i = host.job.seat + d
					if map.in_bounds(n) and not taken.has(n) and map.passable_s(n) and map.reachable(s.cell(), n) and Vector2(n - s.cell()).length() < bd:
						bd = Vector2(n - s.cell()).length()
						stand = n
				if stand.x < 0:
					return FAILED
				var i: int = host.job.joiners.find(null)
				if i >= 0:
					host.job.joiners[i] = s
				else:
					host.job.joiners.append(s)
				phase = 1
			1:
				var r: int = s.go_to(stand, dt)
				if r == FAILED:
					return FAILED
				if r == ARRIVED:
					phase = 2
			2:
				if host.job.phase < 2:
					return RUNNING   # (waiting for them to sit down)
				s.face_toward(host.position)
				played += dt * Game.clock_scale
				s.doing = true
				label = tr("%s with %s") % [Recreation.game_label(game_id), host.sname.get_slice(" ", 0)]
		return RUNNING

	func finish(s, _result: int) -> void:
		if is_instance_valid(host) and host.job is GameJob:
			host.job.joiners.erase(s)
			host.job.joiners.erase(null)
		Recreation.game_done(s, game_id, played, 1)
		played = 0.0


## Having a bionic installed (the patient's job, an order): fetch the CBM,
## take the anesthetic from a kit, lie on the Autodoc couch, wait for the
## operator, and go under for the operation (surgery.gd).
class SurgeryJob extends Job:
	var src := Vector2i.ZERO
	var item_id := ""
	var chance_pct := 0
	var operator = null
	var doc := Vector2i.ZERO
	var couch := Vector2i.ZERO
	var under := 0.0
	var need_s := 0.0
	var done_ok := false
	var remove := ""   # (taking a bionic out: its id; no CBM to fetch)

	func _init(from: Vector2i, id: String, plan: Dictionary, ad: Dictionary, removing := "") -> void:
		src = from
		item_id = id
		remove = removing
		chance_pct = int(plan.chance)
		operator = plan.operator
		doc = ad.doc
		couch = ad.couch
		need_s = (Surgery.removal_minutes(removing) if removing != "" else Surgery.minutes(id)) * 60.0
		kind = "order"
		label = tr("Fetching the %s") % Content.item_name(id) if removing == "" else tr("Going to the Autodoc")
		if removing != "":
			phase = 1

	func _has_cbm(s) -> bool:
		return s.carrying.any(func(it): return str(it.id) == item_id)

	func step(s, dt: float) -> int:
		var map = s.world.map
		match phase:
			0:
				var stand: Vector2i = src if map.passable_s(src) and map.move_cost(src) > 0 else map.adjacent_standable(src, s.cell())
				var r: int = s.go_to(stand, dt)
				if r == FAILED:
					return FAILED
				if r == ARRIVED:
					var got: Array = map.take(src, item_id, 1)
					if got.is_empty():
						return FAILED
					for it in got:
						it["using"] = true
					s.carrying.append_array(got)
					phase = 1
			1:
				# the anesthetic
				if bool(Surgery.cfg().get("no_anesthetic_needed", false)):
					phase = 2
					return RUNNING
				var need: int = Surgery.anesthetic_for(Surgery.removal_minutes(remove)) if remove != "" else Surgery.anesthetic_needed(item_id)
				var kit: Dictionary = Surgery.find_anesthetic(s.world, need)
				if kit.is_empty():
					Game.note("other", tr("%s: no anesthesia kit with enough left for the operation.") % s.sname, Color(1, 0.75, 0.5))
					return FAILED
				label = tr("Fetching anesthetic")
				var stand2: Vector2i = kit.cell if map.passable_s(kit.cell) and map.move_cost(kit.cell) > 0 else map.adjacent_standable(kit.cell, s.cell())
				var r2: int = s.go_to(stand2, dt)
				if r2 == FAILED:
					return FAILED
				if r2 == ARRIVED:
					kit.it["loaded"] = int(kit.it.get("loaded", 0)) - need
					phase = 2
			2:
				label = tr("Going to the Autodoc")
				var lie: Vector2i = couch if map.passable_s(couch) else map.adjacent_standable(couch, s.cell())
				var r3: int = s.go_to(lie, dt)
				if r3 == FAILED:
					return FAILED
				if r3 == ARRIVED:
					phase = 3
					if operator != null and is_instance_valid(operator) and operator != s and operator.alive:
						operator.give_order(AutodocJob.new(s, doc))
			3:
				# waiting for whoever runs it
				label = tr("Waiting for the operator")
				if operator == null or not is_instance_valid(operator) or operator == s or not operator.alive:
					operator = s
					phase = 4
				elif operator.job is AutodocJob and operator.job.patient == s and operator.job.phase == 1:
					phase = 4
				elif not (operator.job is AutodocJob):
					operator.give_order(AutodocJob.new(s, doc))
			4:
				label = tr("Under the Autodoc (%d%%)") % int(100.0 * under / maxf(1.0, need_s))
				s.sleeping = true   # (under anesthetic)
				s.moving = false
				under += dt * Game.clock_scale
				if operator != s and (operator == null or not is_instance_valid(operator) or not (operator.job is AutodocJob)):
					s.sleeping = false
					Game.note("other", tr("The operation on %s stops: no one is running the Autodoc.") % s.sname, Color(1, 0.75, 0.5))
					return FAILED
				if under >= need_s:
					s.sleeping = false
					for i in s.carrying.size():
						if str(s.carrying[i].id) == item_id:
							s.carrying.remove_at(i)
							break
					done_ok = true
					if remove != "":
						Game.alert("other", Surgery.finish_removal(s.world, s, remove, chance_pct, operator), Color(0.8, 0.9, 1.0), s.cell())
					else:
						Game.alert("other", Surgery.finish(s.world, s, item_id, chance_pct, operator), Color(0.8, 0.9, 1.0), s.cell())
					return DONE
		return RUNNING

	func finish(s, _result: int) -> void:
		if s.sleeping and not done_ok:
			s.sleeping = false
		s.drop_carrying()


## Fuelling a bionic power source (a fuel cell, a reactor, batteries) from
## the stores: fetch the fuel and put it in.
class BionicFuelJob extends Job:
	var bid := ""
	var fuel := ""
	var src := Vector2i.ZERO
	var cell_item = null   # (batteries: the battery cell whose charge goes in)
	var limit := 0         # (at most this many: a furnace takes what it needs)

	func _init(b: String, f: String, c: Vector2i) -> void:
		bid = b
		fuel = f
		src = c
		kind = "need"
		label = tr("Fuelling the %s") % Bionics.name_of(b)

	func step(s, dt: float) -> int:
		var map = s.world.map
		var carried: bool = cell_item != null and s.inventory.has(cell_item)
		if not carried:
			var stand: Vector2i = src if map.passable_s(src) and map.move_cost(src) > 0 else map.adjacent_standable(src, s.cell())
			var r: int = s.go_to(stand, dt)
			if r == FAILED:
				s.mark_unreach(src, 900.0)
				return FAILED
			if r != ARRIVED:
				return RUNNING
		var room: float = Bionics.fuel_room(s, bid) / maxf(1.0, float(Bionics.data(bid).get("fuel_multiplier", 1)))
		if cell_item != null:
			# a battery cell: its charge goes in, the cell stays where it was
			if not carried and not (map.items.get(map.idx(src), []) as Array).has(cell_item):
				return FAILED
			var k: int = mini(int(room), int(cell_item.get("loaded", 0)))
			if k <= 0:
				return FAILED
			cell_item["loaded"] = int(cell_item.get("loaded", 0)) - k
			Bionics.add_fuel(s, bid, "battery", k)
			Game.note("other", tr("%s charges their %s from a %s (%d charges).") % [s.sname, Bionics.name_of(bid), Content.item_name(str(cell_item.id)), k], Color(0.7, 0.85, 1.0), s.cell())
			return DONE
		var got: Array = map.take(src, fuel, maxi(1, mini(int(room), limit) if limit > 0 else int(room)), false)
		var n := 0
		for it in got:
			n += int(it.get("n", 1))
		if n <= 0:
			return FAILED
		Bionics.add_fuel(s, bid, fuel, n)
		Game.note("other", tr("%s puts %d %s into their %s.") % [s.sname, n, Content.item_name(fuel), Bionics.name_of(bid)], Color(0.7, 0.85, 1.0), s.cell())
		return DONE


## Running the Autodoc for someone's operation: stand at it until it's done.
class AutodocJob extends Job:
	var patient
	var doc := Vector2i.ZERO

	func _init(p, d: Vector2i) -> void:
		patient = p
		doc = d
		kind = "order"
		label = tr("Running the Autodoc for %s") % p.sname.get_slice(" ", 0)

	func step(s, dt: float) -> int:
		if not is_instance_valid(patient) or not patient.alive or not (patient.job is SurgeryJob):
			return DONE
		if phase == 0:
			var r: int = s.go_to(s.world.map.adjacent_standable(doc, s.cell()), dt)
			if r == FAILED:
				return FAILED
			if r == ARRIVED:
				phase = 1
			return RUNNING
		s.face_toward(s.world.map.center(doc))
		s.doing = true
		s.working = true
		return RUNNING

	func finish(s, _result: int) -> void:
		s.working = false


## Picks need-driven jobs: urgent needs first, then the survivor's schedule.
class NeedsManager extends RefCounted:
	var world

	func _init(w) -> void:
		world = w

	func slot(s) -> String:
		return s.schedule[int(Game.hour_of_day()) % 24]

	func threat_near(s, tiles: float) -> bool:
		for m in world.monsters:
			if m.alive and m.is_threat() and m.position.distance_to(s.position) < tiles * world.map.T:
				return true
		return false

	func should_wake(s, rest_only: bool) -> bool:
		if threat_near(s, 7.0 if not Bionics.is_on(s, "bio_alarm") else 14.0):
			return true
		if world.horde_active and s.priorities.get("combat", 0) > 0:
			return true
		if Needs.thirst_level(s) >= 2 or Needs.hunger_level(s) >= 2:
			return true
		if Needs.wanted_medicine(s).size() > 0 and find_item_source(s, Needs.wanted_medicine(s)).size() > 0:
			return true
		if rest_only:
			return s.hp >= s.max_hp * 0.8 or (not s.effects.has("infected") and s.hp >= s.max_hp * 0.6 and slot(s) == "W")
		if s.fatigue <= 0.0 and slot(s) != "S":
			return true
		if s.fatigue <= 0.0 and Game.hour_of_day() > 7.0 and Game.hour_of_day() < 21.0:
			return true
		return false

	## Is something urgent enough to interrupt work?
	func urgent(s) -> bool:
		if Needs.thirst_level(s) >= 2 or Needs.hunger_level(s) >= 2 or Needs.fatigue_level(s) >= 3:
			return true
		if s.effects.has("bleed") and find_item_source(s, Needs.wanted_medicine(s)).size() > 0:
			return true
		return false

	func find_job(s):
		if s.on_expedition:
			return null
		var sl := slot(s)
		var med := Needs.wanted_medicine(s)
		if med.size() > 0:
			var src := find_item_source(s, med)
			if not src.is_empty():
				return _consume("treat", src, s)
		if Needs.thirst_level(s) >= 1:
			var src := find_drink(s)
			if not src.is_empty():
				return _consume("drink", src, s)
		if Needs.hunger_level(s) >= 2 or (Needs.hunger_level(s) >= 1 and sl != "W"):
			var src := find_food(s)
			if not src.is_empty():
				return _consume("eat", src, s)
		if not s.bionics.is_empty() and world.mode == "base":
			var fj = bionic_fuel_job(s)
			if fj != null:
				return fj
		if Needs.fatigue_level(s) >= 3 or (sl == "S" and s.fatigue > 20.0):
			return SleepJob.new(world.claim_bed(s), false)
		if s.hp < s.max_hp * 0.4 and not world.horde_active:
			return SleepJob.new(world.claim_bed(s), true)
		if sl == "B":
			return break_job(s)
		return null

	## Free time: read something, else sit down somewhere (a free seat
	## near the middle of the base) or stand about near the middle.
	func break_job(s, read := true):
		# everything there is to do, picked at random so that over a few
		# breaks all of it gets used: a book, each kind of recreation
		# furniture, each game in the stores, someone's game to join, or
		# just sitting down (what they've just enjoyed is out until the
		# mood wears off: recreation.gd)
		var opts: Array = []   # [weight, kind, what]
		if read and world.mode == "base" and not world.horde_active and not world.emergency:
			var bp: Dictionary = Books.pick(world, s)
			if not bp.is_empty():
				opts.append([1.0, "read", bp])
		for r in Recreation.options(world, s):
			opts.append([1.0, "furn", r])
		for g in Recreation.game_options(world, s):
			opts.append([1.0, "game", g])
		for h in Recreation.join_options(world, s):
			opts.append([1.5, "join", h])
		opts.append([float(Recreation.cfg().get("sit_weight", 0.6)), "sit", null])
		var tot := 0.0
		for o in opts:
			tot += float(o[0])
		var r := randf() * tot
		var pick: Array = opts[-1]
		for o in opts:
			r -= float(o[0])
			if r <= 0.0:
				pick = o
				break
		match str(pick[1]):
			"read":
				var j := ReadJob.new(pick[2].cell, pick[2].id)
				j.reserve(world.map, pick[2].cell, pick[2].id, 1)
				return j
			"furn":
				return RecreationJob.new(pick[2])
			"game":
				var g := GameJob.new(pick[2])
				g.reserve(world.map, pick[2].cell, pick[2].id, 1)
				return g
			"join":
				return JoinGameJob.new(pick[2])
		var c := break_spot(s)
		if c.x >= 0:
			return RelaxJob.new(c)
		return null

	func break_spot(s) -> Vector2i:
		var map = world.map
		var taken := {}   # (seats others are on or heading for)
		for o in world.survivors:
			if o != s and o.alive:
				taken[o.cell()] = true
				if o.job is RelaxJob:
					taken[o.job.target] = true
		var seats: Array = []
		for dy in range(-9, 10):
			for dx in range(-9, 10):
				var c: Vector2i = world.base_center + Vector2i(dx, dy)
				if not map.in_bounds(c) or not map.has_furn(c) or not map.passable_s(c) or map.restricted.has(map.idx(c)):
					continue
				var f: Dictionary = map.fi(c)
				if not f.flags.has("CAN_SIT") and f.comfort <= 0:
					continue
				if taken.has(c):
					continue
				seats.append(c)
		if randf() < 0.5:
			seats.erase(s.cell())   # (now and then up and about: not glued to one chair)
		if not seats.is_empty() and randf() < 0.75:
			return seats[randi() % seats.size()]
		for _i in 6:
			var c: Vector2i = world.base_center + Vector2i(randi_range(-4, 4), randi_range(-3, 3))
			if map.passable_s(c):
				return c
		return Vector2i(-1, -1)

	## A book worth reading, if there is one and enough light to read by.
	func reading_job(s):
		if world.mode != "base" or world.horde_active or world.emergency:
			return null
		var pick: Dictionary = Books.pick(world, s)
		if pick.is_empty():
			return null
		var j := ReadJob.new(pick.cell, pick.id)
		j.reserve(world.map, pick.cell, pick.id, 1)
		return j

	## Their power running low and a fuel-burning bionic with room: fuel from
	## the stores, if there's any.
	## Fuelling a bionic power source when the power runs low (or now, when
	## `now`: ordered from the Bionics window): its fuel from the stores, or
	## for batteries the charge of a battery cell.
	func bionic_fuel_job(s, now := false, only := ""):
		var cap: float = Bionics.max_power(s)
		if cap <= 0.0 or (not now and s.bio_power > cap * 0.6):
			return null
		if not now and Game.time < float(s.bio_cd.get("fuel_look", -1.0)):
			return null   # (nothing to put in it a little while ago: not looked for every moment)
		for b in s.bionics:
			var bid := str(b.id)
			if only != "" and bid != only:
				continue
			var fi: Array = Bionics.fuel_items(bid)
			var room: float = Bionics.fuel_room(s, bid)
			var burner: bool = not Bionics.burner(bid).is_empty()
			if fi.is_empty() or room < 1.0 or (not now and not burner and room < Bionics.fuel_capacity(bid) * 0.3):
				continue
			var limit := 0
			if burner:
				# (a furnace: the small stuff first, and only what fills the power up)
				if Bionics.fuel_room(s, bid) < Bionics.fuel_capacity(bid) and not now:
					continue   # (still something in it)
				fi = fi.duplicate()
				fi.sort_custom(func(a, b): return Content.item_weight_g(str(a)) < Content.item_weight_g(str(b)))
			for f in fi:
				if burner:
					var unit_j: float = Content.item_weight_g(str(f)) * float(Bionics.burner(bid).get("kj_per_g", 15.0)) * 1000.0 * float(Bionics.burner(bid).get("efficiency", 0.4))
					limit = clampi(int(ceil((cap - s.bio_power) / maxf(1.0, unit_j))), 1, int(room))
				if str(f) == "battery":
					var cell := battery_cell_source(s)
					if not cell.is_empty():
						var j := BionicFuelJob.new(bid, "battery", cell.get("cell", s.cell()))
						j.cell_item = cell.it
						if now:
							j.kind = "order"
						return j
					continue
				var src := _nearest(s, func(x): return x == str(f))
				if not src.is_empty() and src.has("cell"):
					var j2 := BionicFuelJob.new(bid, str(f), src.cell)
					j2.limit = limit
					if now:
						j2.kind = "order"
					return j2
		s.bio_cd["fuel_look"] = Game.time + 600.0
		return null

	## A charged battery cell: carried ({inv, it}) or in the stores ({cell, it}).
	func battery_cell_source(s) -> Dictionary:
		for it in s.inventory:
			if Power.is_cell(str(it.id)) and int(it.get("loaded", 0)) > 0:
				return {"inv": true, "it": it}
		var best := {}
		var bd := INF
		var map = world.map
		for i in map.items:
			if map.restricted.has(i):
				continue
			var c: Vector2i = map.cell_of_idx(i)
			for it in map.items[i]:
				if Power.is_cell(str(it.id)) and int(it.get("loaded", 0)) > 0 and not it.get("using", false):
					var d := Vector2(c - s.cell()).length()
					if d < bd and s.can_reach(c):
						bd = d
						best = {"cell": c, "it": it}
		return best

	func _consume(mode: String, src: Dictionary, _s) -> Job:
		var j := ConsumeJob.new(mode, src)
		if src.has("cell"):
			j.reserve(world.map, src.cell, src.id, 1)
		return j

	func _nearest(s, pred: Callable) -> Dictionary:
		for it in Supplies.flat(s.inventory):   # (a drink in a bottle they carry)
			if pred.call(it.id) and not Supplies.is_rotten(it):
				return {"inv": true, "id": it.id}
		var best := {}
		var bd := INF
		var map = world.map
		for i in map.items:
			if map.restricted.has(i):
				continue
			var c: Vector2i = map.cell_of_idx(i)
			for it in Supplies.flat(map.items[i]):
				if map.free_at(c, it.id) <= 0 or not pred.call(it.id) or Supplies.is_rotten(it):
					continue
				if not s.can_reach(c):
					break
				var d := Vector2(c - s.cell()).length()
				# untreated water only when there's nothing better
				if it.id == Supplies.DIRTY:
					d += 40.0
				if d < bd:
					bd = d
					best = {"cell": c, "id": it.id}
		return best

	const FUN_TILES := 4.0   # each point of CBN "fun" is worth this many tiles of walking
	const SPOIL_TILES := 80.0   # food about to spoil is worth this much walking…
	const SPOIL_SOON_S := 3.0 * 86400.0   # …scaled down to nothing for food with this long left

	## How much sooner to eat this (in tiles of walking): food close to
	## spoiling goes first, things that keep wait.
	static func spoil_bonus(it: Dictionary) -> float:
		var sp := Supplies.spoils_s(it.id)
		if sp <= 0.0:
			return 0.0
		var left := maxf(0.0, sp - float(it.get("age", 0.0)))
		return SPOIL_TILES * clampf(1.0 - left / SPOIL_SOON_S, 0.0, 1.0)

	## The food most worth eating: tasty beats bland, bland beats nasty,
	## unless the nicer food is much further away. Carried food is at hand.
	func find_food(s) -> Dictionary:
		var best := {}
		var bs := INF
		var Tr = load("res://scripts/game/traits.gd")
		for it in Supplies.flat(s.inventory):
			if Needs.is_food(it.id) and not Needs.is_drug(it.id) and Tr.diet_ok(s, it.id, Supplies.is_rotten(it)):
				var sc: float = -FUN_TILES * float(Needs.food_value(it.id).fun) - spoil_bonus(it)
				if sc < bs:
					bs = sc
					best = {"inv": true, "id": it.id}
		var map = world.map
		for i in map.items:
			if map.restricted.has(i):
				continue
			var c: Vector2i = map.cell_of_idx(i)
			var d := -1.0
			for it in Supplies.flat(map.items[i]):   # (soup in a jar counts)
				if not Needs.is_food(it.id) or Needs.is_drug(it.id) or map.free_at(c, it.id) <= 0 or not Tr.diet_ok(s, it.id, Supplies.is_rotten(it)):
					continue
				if d < 0.0:
					if not s.can_reach(c):
						break
					d = Vector2(c - s.cell()).length()
				var sc: float = d - FUN_TILES * float(Needs.food_value(it.id).fun) - spoil_bonus(it)
				if sc < bs:
					bs = sc
					best = {"cell": c, "id": it.id}
		if best.is_empty():
			best = _nearest(s, func(id): return Needs.is_food_package(id))
		# (Ruminant, Grazer: the shrubs and grass round about, if there's nothing else)
		if best.is_empty() and (Tr.has(s, "RUMINANT") or Tr.has(s, "GRAZER")):
			var gc := _graze_spot(s)
			if gc.x >= 0:
				best = {"graze": gc}
		return best

	func _graze_spot(s) -> Vector2i:
		var map = world.map
		var o: Vector2i = s.cell()
		var bd := INF
		var best := Vector2i(-1, -1)
		var Tr = load("res://scripts/game/traits.gd")
		for dy in range(-12, 13):
			for dx in range(-12, 13):
				var c := o + Vector2i(dx, dy)
				if not map.in_bounds(c) or not map.same_level(c, o) or map.restricted.has(map.idx(c)):
					continue
				var what: String = map.furn_id(c) if map.has_furn(c) else map.ter_id(c)
				if not Tr.can_graze_on(s, what):
					continue
				var d := Vector2(dx, dy).length()
				if d < bd and s.can_reach(c):
					bd = d
					best = c
		return best

	func find_drink(s) -> Dictionary:
		var w: Vector2i = world.nearest_water(s.cell())
		var item := _nearest(s, func(id): return Needs.is_drink(id) and not Needs.is_drug(id))
		# clean stock beats an untreated pump unless it's much further away
		if not item.is_empty() and item.id != Supplies.DIRTY and (item.has("inv") or w.x < 0 or Vector2(item.cell - s.cell()).length() < Vector2(w - s.cell()).length() + 40.0):
			return item
		if w.x >= 0 and (item.is_empty() or not item.has("inv")):
			if item.is_empty() or Vector2(w - s.cell()).length() < Vector2(item.cell - s.cell()).length() + 10.0:
				return {"water": w}
		return item

	func find_item_source(s, ids: Array) -> Dictionary:
		for id in ids:
			if s.has_item(id):
				return {"inv": true, "id": id}
		for id in ids:
			var src := _nearest(s, func(x): return x == id)
			if not src.is_empty():
				return src
		return {}


# ============================================================ player orders



## A one-off order given from the right-click menu. The survivor's current
## task is paused while this runs and resumed afterwards.
class OrderJob extends Job:
	var action := ""          # pickup, use, wear, wield, open, close, smash, goto, gate, gate_open, gate_close, pry, lockpick, settrap, disarm, read
	var cell := Vector2i.ZERO
	var item_id := ""
	var stand := Vector2i(-1, -1)
	var work := 0.0
	var tries := 0
	var hearth := -1
	var fetch = null          # a prying tool or lockpick fetched first (at the base)
	var fetched := false

	func _init(a: String, c: Vector2i, id: String = "") -> void:
		action = a
		cell = c
		item_id = id
		kind = "order"
		var n := Content.item_name(id) if id != "" else ""
		if a == "light":
			label = tr("Lighting a fire")
		elif a == "extinguish":
			label = tr("Putting out a fire")
		else:
			label = {"pickup": tr("Picking up ") + n, "pickup_all": tr("Picking everything up"), "use": tr("Using ") + n, "wear": tr("Putting on ") + n, "wield": tr("Getting ") + n,
			"open": tr("Opening a door"), "close": tr("Closing a door"), "smash": tr("Smashing"), "goto": tr("Walking"),
			"switch": tr("Working a switch"), "read_note": tr("Reading"), "pump_fill": tr("Filling containers at the pump"), "gate": tr("Working the gate"), "gate_open": tr("Opening the gate"), "gate_close": tr("Closing the gate"),
			"pry": tr("Prying it open"), "lockpick": tr("Picking the lock"), "cardreader": tr("Using the card reader"), "settrap": tr("Setting a trap"), "disarm": tr("Taking a trap apart"), "empty": tr("Emptying ") + n, "fitmod": tr("Fitting ") + n, "deploy": tr("Setting up ") + n}.get(a, "Following orders")

	func step(s, dt: float) -> int:
		var map = s.world.map
		if phase == 0 and fetch == null and not fetched and action in ["pry", "lockpick"] and s.world.mode == "base":
			# at the base a survivor goes and gets the tool (not on raids)
			var q := "PRY" if action == "pry" else "LOCKPICK"
			var need: int = int(Devices.pry_data(map, cell).get("pry_quality", 1)) if action == "pry" else 1
			if Devices.carried_quality(s, q) < need:
				fetch = ToolFetch.new([[{"id": q, "level": need}]], [])
		if phase == 0 and fetch != null:
			var fr: int = fetch.step(self, s, dt)
			if fr == FAILED:
				Game.note("other", tr("%s has no tool to %s.") % [s.sname, tr("pry it") if action == "pry" else tr("pick the lock")], Color(1, 0.7, 0.5))
				return FAILED
			if fr != DONE:
				label = tr("Getting a tool to %s") % (tr("pry it open") if action == "pry" else tr("pick the lock"))
				return RUNNING
			label = tr("Prying it open") if action == "pry" else tr("Picking the lock")
			fetch = null
			fetched = true
		if phase == 0:
			if action in ["open", "close", "smash", "gate", "gate_open", "gate_close", "pry", "lockpick", "cardreader", "light", "extinguish", "switch", "reload_turret", "read_note", "pump_fill"] or not map.passable_s(cell) or map.move_cost(cell) <= 0 or map.is_hazard(cell):
				stand = map.adjacent_standable(cell, s.cell())
			else:
				stand = cell
			if stand.x < 0:
				return FAILED
			phase = 1
		if phase == 1:
			var r: int = s.go_to(stand, dt)
			if r == FAILED:
				Game.note("other", tr("%s cannot reach it.") % s.sname, Color(1, 0.7, 0.5))
				return FAILED
			if r != ARRIVED:
				return RUNNING
			phase = 2
		match action:
			"goto":
				return DONE
			"reload_turret":
				# a vehicle turret loaded from their pack, without manning it
				s.face_toward(map.center(cell))
				var vh = s.world.vehicle_at(cell)
				var tp = null
				if vh != null:
					var m = vh.mount_at_cell(cell)
					if m != null:
						for p in vh.parts_at(m):
							if p in VSys.turrets(vh):
								tp = p
				if tp == null:
					return FAILED
				if work < 3.0:
					work += dt * Game.clock_scale
					s.doing = true
					label = tr("Reloading")
					return RUNNING
				var n: int = s.reload_turret(vh, tp)
				Game.note("other", tr("%s loads %d rounds into the %s.") % [s.sname, n, VParts.pname(str(tp.id))] if n > 0 else tr("%s has no ammo for the %s.") % [s.sname, VParts.pname(str(tp.id))], Color(0.75, 0.85, 1.0), cell)
				return DONE if n > 0 else FAILED
			"pump_fill":
				s.face_toward(map.center(cell))
				if work < 4.0:
					work += dt * Game.clock_scale
					s.doing = true
					return RUNNING
				var pd: Dictionary = VSys.pump_at(map, cell)
				var ml: int = VSys.pump_into_containers(map, cell, s)
				Game.note("other", tr("%s fills up %.1f L of %s at the pump.") % [s.sname, ml / 1000.0, Content.item_name(str(pd.fuel))] if ml > 0 else tr("%s has nothing to put it in: a gas can or a jerrycan.") % s.sname, Color(0.75, 0.9, 1.0), cell)
				return DONE if ml > 0 else FAILED
			"read_note":
				s.face_toward(map.center(cell))
				if map.notes.has(map.idx(cell)):
					s.read_note(cell)
				return DONE
			"switch":
				# an appliance switched by hand (CBN examine "transform")
				s.face_toward(map.center(cell))
				var nm: String = map.fi(cell).name
				var msg: String = s.world.grid.switch(cell) if s.world.grid != null else ""
				Game.note("other", msg if msg != "" else tr("%s works the %s.") % [s.sname, nm], Color(0.75, 0.85, 1.0), cell)
				return DONE
			"gate", "gate_open", "gate_close":
				s.face_toward(map.center(cell))
				s.working = true
				work += dt
				s.doing = true
				label = tr("Working the %s (%d%%)") % [map.ti(cell).name, int(100.0 * work / max(0.1, Devices.gate_moves_s(map, cell)))]
				if work < Devices.gate_moves_s(map, cell):
					return RUNNING
				var want = null
				if action != "gate":
					want = action == "gate_open"
				Sound.play("misc", "stones_grinding" if map.ter_id(cell).contains("stone") else "scraping", map.center(cell), 70.0, 500)
				Game.note("other", Devices.operate_gate(s.world, cell, want), Color(0.75, 0.85, 1.0), cell)
				return DONE
			"cardreader":
				s.face_toward(map.center(cell))
				s.working = true
				work += dt
				s.doing = true
				if work < 1.5:
					return RUNNING
				Game.note("other", Devices.card_reader(s.world, s, cell), Color(0.75, 0.85, 1.0), cell)
				return DONE
			"pry", "lockpick":
				s.face_toward(map.center(cell))
				s.working = true
				work += dt
				s.doing = true
				if action == "pry":
					Sfx.tool(map.center(cell), "crowbar", 70.0, 1300)
				if work < (3.0 if action == "pry" else 5.0):
					return RUNNING
				work = 0.0
				tries += 1
				var r: String = Devices.pry(s.world, s, cell) if action == "pry" else Devices.lockpick(s.world, s, cell)
				if r == "tool":
					Game.note("other", tr("%s has nothing to %s with.") % [s.sname, tr("pry it") if action == "pry" else tr("pick the lock")], Color(1, 0.7, 0.5))
					return FAILED
				if r == "ok" or r == "broke":
					return DONE
				if tries >= (6 if action == "pry" else 8):
					Game.note("other", tr("%s gives up on it.") % s.sname, Color(1, 0.7, 0.5), cell)
					return FAILED
				return RUNNING
			"light":
				s.face_toward(map.center(cell))
				if not Fire.has_firestarter(s) and Fire.firestarter_in_base(s.world).x < 0:
					Game.note("other", tr("%s has nothing to light a fire with.") % s.sname, Color(1, 0.7, 0.5))
					return FAILED
				if not Fire._fuel_here(map, cell):
					for it in s.inventory.duplicate():
						if Fire.fuel_s(it.id) > 0.0 and it.id in Fire.fuel_items():
							s.inventory_take(it.id, 1)
							map.add_item(cell, ItemGroups.make(it.id, 1))
							break
				work += dt
				s.doing = true
				s.working = true
				if work < 4.0:
					return RUNNING
				if not Fire.ignite(s.world, cell, 1):
					Game.note("other", tr("Nothing to burn there."), Color(1, 0.7, 0.5))
					return FAILED
				Sfx.ignite(map.center(cell))
				Game.note("other", tr("%s lights a fire in the %s.") % [s.sname, map.fi(cell).name if map.has_furn(cell) else "open"], Color(1, 0.8, 0.5), cell)
				return DONE
			"extinguish":
				work += dt
				s.doing = true
				if work < 3.0:
					return RUNNING
				Fire.extinguish(s.world, cell)
				return DONE
			"disarm":
				work += dt
				s.doing = true
				s.working = true
				if work < 4.0:
					return RUNNING
				Devices.disarm(s.world, cell)
				Game.note("other", tr("%s takes the trap apart.") % s.sname, Color(0.75, 0.85, 1.0), cell)
				return DONE
			"settrap":
				var idx := -1
				for i in s.inventory.size():
					if s.inventory[i].id == item_id:
						idx = i
				if idx < 0:
					var got := _take(s, map)
					if got.is_empty():
						return FAILED
				work += dt
				s.doing = true
				s.working = true
				if work < Devices.trap_set_time(item_id):
					return RUNNING
				if s.inventory_take(item_id, 1) <= 0:
					return FAILED
				Devices.set_trap(s.world, cell, Devices.trap_for_item(item_id), item_id)
				s.practice("traps", 4)
				Game.note("other", tr("%s sets a %s.") % [s.sname, Devices.trap_name(Devices.trap_for_item(item_id))], Color(0.75, 0.85, 1.0), cell)
				return DONE
			"deploy":
				var has_it := false
				for it in s.inventory:
					if it.id == item_id:
						has_it = true
				if not has_it and _take(s, map).is_empty():
					return FAILED
				var furn: String = TileActions.deploys(item_id)
				if furn == "" or map.has_furn(cell) or not map.passable_s(cell):
					Game.note("other", tr("The %s cannot be set up there.") % Content.item_name(item_id), Color(1, 0.7, 0.5))
					return FAILED
				work += dt
				s.doing = true
				s.working = true
				if work < 3.0:
					return RUNNING
				if s.inventory_take(item_id, 1) <= 0:
					return FAILED
				map.set_furn(cell, furn)
				s.world.on_tile_rebuilt(cell)
				Game.note("other", tr("%s sets up the %s.") % [s.sname, map.fi(cell).name], Color(0.75, 0.85, 1.0), cell)
				return DONE
			"open":
				s.world.open_door(cell, false)
				return DONE
			"close":
				if map.is_open_door(cell) and not s.world.actor_on(cell):
					map.set_ter(cell, map.ti(cell).close)
					Sound.play("close_door", map.ter_id(cell), map.center(cell))
				return DONE
			"smash":
				s.face_toward(map.center(cell))
				if map.bash_info(cell) == null:
					return DONE
				if s.attack_cd <= 0.0:
					var power: float = s.bash_power()
					var need := float(map.bash_info(cell).info.bash.get("str_min", 10))
					if power <= need:
						s.smash(cell, true)
						return FAILED
					if s.smash(cell, true):
						return DONE
				return RUNNING
		if action == "empty":
			Supplies.empty_containers(map.items_at(cell), item_id)
			map._free_cache.clear()
			map.cell_changed.emit(cell)
			Game.note("other", tr("%s empties the %s.") % [s.sname, Content.item_name(item_id)], Color(0.6, 0.8, 1.0), cell)
			return DONE
		if action == "pickup_all":
			# everything on the tile, as much as they can carry
			var ids: Array = []
			for it in Supplies.view(map.items_at(cell)):   # (a filled container as its liquid)
				if not it.id in ids:
					ids.append(it.id)
			var any := false
			for id in ids:
				item_id = id
				if not _take(s, map).is_empty():
					any = true
			item_id = ""
			return DONE if any else FAILED
		# item actions: take the item first
		var have := _take(s, map)
		if have.is_empty():
			if not Devices.sealed(map, cell):
				Game.note("other", tr("The %s is gone.") % Content.item_name(item_id), Color(1, 0.7, 0.5))
			return FAILED
		match action:
			"use":
				s.use_item(s.inventory.find(have))
			"wear":
				s.wear(have)
			"wield":
				s.wield = s.inventory.find(have)
				have.erase("auto_tool")
				Game.note("other", tr("%s wields the %s.") % [s.sname, Content.item_name(item_id)])
			"fitmod":
				var gun = Gunmods.gun_for(s, item_id)
				if gun == null:
					Game.note("other", tr("%s has no gun this %s fits.") % [s.sname, Content.item_name(item_id)], Color(1, 0.7, 0.5))
					return FAILED
				Gunmods.attach(s, gun, item_id)
		return DONE

	func _take(s, map) -> Dictionary:
		if Devices.sealed(map, cell):
			Game.note("other", tr("The %s is locked.") % map.fi(cell).name, Color(1, 0.7, 0.5))
			return {}
		var n: int = map.count_at(cell, item_id)
		if n <= 0:
			return {}
		var pick: bool = action == "pickup" or action == "pickup_all"
		var want: int = n if pick else 1
		var k: int = s.can_take(item_id, want)
		if action == "pickup_all" and k <= 0:
			return {}   # (the rest stays: they've said what they can't carry)
		if not pick:
			k = max(k, 1)   # one item to use or wear right away is always fine
		if k <= 0:
			Game.note("other", tr("%s cannot carry the %s.") % [s.sname, Content.item_name(item_id)], Color(1, 0.7, 0.5))
			return {}
		var got: Array = map.take(cell, item_id, k)
		var last := {}
		for it in got:
			s.inventory_add(it)
		for it in s.inventory:
			if Supplies.is_as(it, item_id):   # (a liquid: the container it's in)
				last = it
		if pick and not got.is_empty():
			Game.note("other", tr("%s picks up %s%s.") % [s.sname, Content.item_name(item_id, k), " ×%d" % k if k > 1 else ""])
		return last


# ============================================================ sorting zones

## Carries items into the sorting zone whose filter they match.
## A hauling trip: picks up several stacks (as much as the survivor can
## carry), then drops each where it belongs: a sorting-zone tile or a
## blueprint. Pickups and drops are visited nearest first.
## Moves liquid between the survivor's carried containers and a tile (the
## containers there, a tank) or a water source, leaving the containers where
## they are. src / dst: a tile, or null for the survivor's own pack.
## any_src: fill from the nearest tile holding the liquid (several trips).
class PourJob extends Job:
	var src = null
	var dst = null
	var id := ""
	var left := -1      # charges still to move (-1: as much as fits)
	var any_src := false
	var cur := Vector2i(-1, -1)
	var stand := Vector2i(-1, -1)
	var moved := 0
	var work := 0.0

	func _init(from, to, liquid: String, n: int = -1, nearest: bool = false) -> void:
		src = from
		dst = to
		id = liquid
		left = n
		any_src = nearest
		kind = "order"
		var nm := Content.item_name(liquid)
		if to == null:
			label = tr("Filling containers with ") + nm
		elif from == null and not nearest:
			label = tr("Pouring ") + nm
		else:
			label = tr("Moving ") + nm

	static func stand_for(map, c: Vector2i, from: Vector2i) -> Vector2i:
		if map.passable_s(c) and map.move_cost(c) > 0 and not map.is_hazard(c) and Supplies.source_liquid(map, c) == "" and Supplies.tank_ml(map, c) <= 0.0:
			return c
		return map.adjacent_standable(c, from)

	## Fills the survivor's containers from tile c; returns charges moved.
	static func fill_now(s, c: Vector2i, liquid: String, most: int = -1) -> int:
		var map = s.world.map
		var k: int = Supplies.room_charges(s.inventory, liquid)
		if most >= 0:
			k = min(k, most)
		var srcl := Supplies.source_liquid(map, c)
		var got: Array = []
		if srcl == liquid:
			if k > 0:
				got.append(ItemGroups.make(liquid, 1, k))
		else:
			k = min(k, map.count_at(c, liquid))
			if k > 0:
				got = map.take(c, liquid, k, false)
		k = 0
		for it in got:
			s.inventory_add(it)
			k += int(it.n)
		if k > 0:
			Game.note("other", Lang.t("%s fills up with %.1f L of %s.") % [s.sname, Content.item_volume_ml(liquid, k) / 1000.0, Content.item_name(liquid)], Color(0.6, 0.8, 1.0), c)
		return k

	## Pours carried liquid into tile c; returns charges moved.
	static func pour_now(s, c: Vector2i, liquid: String, most: int = -1) -> int:
		var map = s.world.map
		var k: int = min(Supplies.liquid_count(s.inventory, liquid), Supplies.fits(map, c, liquid, 1 << 30))
		if most >= 0:
			k = min(k, most)
		if k <= 0:
			return 0
		for it in s.remove_items(liquid, k):
			map.add_item(c, it)
		Game.note("other", Lang.t("%s pours %.1f L of %s into the %s.") % [s.sname, Content.item_volume_ml(liquid, k) / 1000.0, Content.item_name(liquid), Supplies.tile_label(map, c)], Color(0.6, 0.8, 1.0), c)
		return k

	func _next_src(s) -> Vector2i:
		if not any_src:
			return src
		var map = s.world.map
		var best := Vector2i(-1, -1)
		var bd := INF
		for i in map.items:
			var c: Vector2i = map.cell_of_idx(i)
			if dst is Vector2i and c == dst:
				continue
			if map.count_at(c, id) <= 0 or Devices.sealed(map, c):
				continue
			var d: float = Vector2(c - s.cell()).length()
			if d < bd:
				bd = d
				best = c
		return best

	func step(s, dt: float) -> int:
		var map = s.world.map
		match phase:
			0:  # where to fill up
				if src == null and not any_src:
					phase = 2
					return RUNNING
				if Supplies.room_charges(s.inventory, id) <= 0:
					if moved == 0:
						Game.note("other", tr("%s has no empty container to carry %s in.") % [s.sname, Content.item_name(id)], Color(1, 0.7, 0.5))
					return DONE if moved > 0 else FAILED
				cur = _next_src(s)
				if cur.x < 0:
					return DONE if moved > 0 else FAILED
				stand = stand_for(map, cur, s.cell())
				if stand.x < 0:
					return FAILED
				phase = 1
			1:
				var r: int = s.go_to(stand, dt)
				if r == FAILED:
					return FAILED
				if r != ARRIVED:
					return RUNNING
				s.face_toward(map.center(cur))
				work += dt
				s.doing = true
				if work < 1.5:
					return RUNNING
				work = 0.0
				var k := fill_now(s, cur, id, left)
				if k <= 0:
					return DONE if moved > 0 else FAILED
				if dst == null:
					moved += k
					return DONE
				phase = 2
			2:
				stand = stand_for(map, dst, s.cell())
				if stand.x < 0:
					return FAILED
				phase = 3
			3:
				var r: int = s.go_to(stand, dt)
				if r == FAILED:
					return FAILED
				if r != ARRIVED:
					return RUNNING
				s.face_toward(map.center(dst))
				work += dt
				s.doing = true
				if work < 1.5:
					return RUNNING
				work = 0.0
				var k := pour_now(s, dst, id, left)
				if k <= 0:
					if moved == 0:
						Game.note("other", tr("No room there."), Color(1, 0.7, 0.5))
					return DONE if moved > 0 else FAILED
				moved += k
				if left > 0:
					left -= k
				if (src != null or any_src) and left != 0 and Supplies.fits(map, dst, id, 1) > 0:
					phase = 0
					return RUNNING
				return DONE
		return RUNNING


## Throw the wielded item at a tile: walk until it's in range and in sight.
class ThrowJob extends Job:
	var cell := Vector2i.ZERO

	func _init(c: Vector2i) -> void:
		cell = c
		kind = "order"
		label = tr("Going to throw")

	func step(s, dt: float) -> int:
		var Thr = load("res://scripts/game/throwing.gd")
		var id: String = Thr.wielded_id(s)
		if id == "":
			Game.note("other", tr("%s has nothing in hand to throw.") % s.sname, Color(1, 0.7, 0.5))
			return FAILED
		var map = s.world.map
		var d: float = Vector2(cell - s.cell()).length()
		if d <= Thr.max_range(s, id) - 0.5 and map.los(s.cell(), cell):
			if s.attack_cd > 0.0:
				return RUNNING
			return DONE if Thr.throw_wielded(s.world, s, cell) else FAILED
		var r: int = s.go_to(cell, dt)
		if r == FAILED:
			return FAILED
		return RUNNING


## Purifying stored water: fetch a purifier if not carrying one, then treat
## the dirty water on tile `cell` (tablets are used up, 1 per 2 L).
class PurifyJob extends Job:
	var cell := Vector2i.ZERO
	var src := Vector2i(-1, -1)
	var pid := ""
	var stand := Vector2i(-1, -1)
	var work := 0.0

	func _init(c: Vector2i, from: Vector2i = Vector2i(-1, -1), id: String = "") -> void:
		cell = c
		src = from
		pid = id
		kind = "haul"
		label = tr("Purifying water")

	func step(s, dt: float) -> int:
		var map = s.world.map
		match phase:
			0:
				if src.x < 0:
					phase = 2
					return RUNNING
				stand = PourJob.stand_for(map, src, s.cell())
				if stand.x < 0:
					return FAILED
				phase = 1
			1:
				var r: int = s.go_to(stand, dt)
				if r == FAILED:
					return FAILED
				if r != ARRIVED:
					return RUNNING
				unreserve_one(map, src, pid)
				var n: int = 1
				if Supplies.purifier_kind(pid) == "b_tablet":
					var dirty: int = map.count_at(cell, Supplies.DIRTY)
					n = min(map.count_at(src, pid), int(ceil(float(dirty) / Supplies.WATER_PER_TABLET)))
				for it in map.take(src, pid, max(1, n)):
					it["auto_tool"] = true   # what's left goes back
					it["from"] = [src.x, src.y]
					it["using"] = true
					s.inventory_add(it)
				phase = 2
			2:
				stand = PourJob.stand_for(map, cell, s.cell())
				if stand.x < 0:
					return FAILED
				phase = 3
			3:
				var r: int = s.go_to(stand, dt)
				if r == FAILED:
					return FAILED
				if r != ARRIVED:
					return RUNNING
				work += dt
				s.doing = true
				if work < 2.0:
					return RUNNING
				var arr: Array = map.items.get(map.idx(cell), [])
				var k: int = Supplies.purify(arr, s)
				map._free_cache.clear()
				if k <= 0:
					Game.note("other", tr("%s has nothing to purify the water with.") % s.sname, Color(1, 0.7, 0.5))
					return FAILED
				Game.note("other", tr("%s purifies %.1f L of water.") % [s.sname, Content.item_volume_ml(Supplies.CLEAN, k) / 1000.0], Color(0.6, 0.8, 1.0), cell)
				return DONE
		return RUNNING


## Lighting a hearth: first brings enough fuel to keep it going for a while
## (light_fuel_s), then lights it.
class FireJob extends Job:
	var cell := Vector2i.ZERO
	var sub = null
	var stage := 0
	var hearth := -1

	func _init(c: Vector2i) -> void:
		cell = c
		kind = "order"
		label = tr("Lighting a fire")

	## A trip bringing fuel to `c` until it holds `want_s` seconds of burning.
	static func fuel_trip(s, c: Vector2i, want_s: float):
		var map = s.world.map
		var have := 0.0
		for it in map.items_at(c):
			have += Fire.fuel_s(it.id) * it.n
		var missing: float = want_s - have
		if missing <= 0.0:
			return null
		var budget: Array = [s.capacity_left_g(), max(0.0, s.volume_capacity_ml() - s.carried_volume_ml())]
		var job := TripJob.new(Lang.t("Bringing firewood"))
		for id in Fire.fuel_items():
			if missing <= 0.0 or job.pickups.size() >= 6:
				break
			if not Content.items.has(id):
				continue
			var per: float = Fire.fuel_s(id)
			if per <= 0.0:
				continue
			var srcs: Array = map.find_item(id).filter(func(e): return e[0] != c and not map.restricted.has(map.idx(e[0])) and s.can_reach(e[0]))
			srcs.sort_custom(func(a, b): return Vector2(a[0] - s.cell()).length() < Vector2(b[0] - s.cell()).length())
			for e in srcs.slice(0, 4):
				if missing <= 0.0:
					break
				var want: int = min(int(e[1]), int(ceil(missing / per)))
				var w_g: float = Content.item_weight_g(id)
				var v_ml: float = Content.item_volume_ml(id, 1)
				var fit: int = want
				if w_g > 0.0:
					fit = min(fit, int(budget[0] / w_g))
				if v_ml > 0.0:
					fit = min(fit, int(budget[1] / v_ml))
				if fit <= 0 and job.pickups.is_empty():
					fit = 1
				if fit <= 0:
					break
				job.add(map, e[0], id, fit, c)
				budget[0] -= w_g * fit
				budget[1] -= v_ml * fit
				missing -= per * fit
		return null if job.pickups.is_empty() else job

	func step(s, dt: float) -> int:
		if stage == 0:
			stage = 1
			sub = fuel_trip(s, cell, float(Fire.cfg().get("light_fuel_s", 3600.0)))
			if sub != null:
				label = tr("Bringing firewood")
				s.job_text = label
		if stage == 1:
			if sub != null:
				var r: int = sub.step(s, dt)
				if r == RUNNING or r == MOVING:
					return RUNNING
				sub.finish(s, r)
			stage = 2
			sub = OrderJob.new("light", cell)
			label = tr("Lighting a fire")
			s.job_text = label
		var r2: int = sub.step(s, dt)
		if r2 == DONE or r2 == FAILED:
			sub.finish(s, r2)
			sub = null
		return r2

	func finish(s, result: int) -> void:
		if sub != null:
			sub.finish(s, FAILED)
			sub = null
		super.finish(s, result)


class TripJob extends Job:
	var hearth := -1
	var pickups: Array = []   # {cell, id, n, to: Vector2i or blueprint}
	var loads: Array = []     # [instance, to]
	var stand := Vector2i(-2, -2)
	var cur = null

	func _init(lbl: String) -> void:
		kind = "haul"
		label = lbl

	func add(map, c: Vector2i, id: String, n: int, to) -> void:
		pickups.append({"cell": c, "id": id, "n": n, "to": to})
		reserve(map, c, id, n)
		if not (to is Vector2i):
			to.incoming[id] = to.incoming.get(id, 0) + n

	func _stand_for(map, c: Vector2i, from: Vector2i) -> Vector2i:
		return c if map.passable_s(c) and map.move_cost(c) > 0 and not map.is_hazard(c) else map.adjacent_standable(c, from)

	func step(s, dt: float) -> int:
		var map = s.world.map
		match phase:
			0:   # next pickup
				if pickups.is_empty():
					phase = 2
					cur = null
					return RUNNING
				pickups.sort_custom(func(a, b): return Vector2(a.cell - s.cell()).length() < Vector2(b.cell - s.cell()).length())
				cur = pickups[0]
				stand = _stand_for(map, cur.cell, s.cell())
				if stand.x < 0:
					_drop_pickup(s, cur, 0)
					return RUNNING
				phase = 1
			1:
				var r: int = s.go_to(stand, dt)
				if r == FAILED:
					s.mark_unreach(cur.cell, 120.0)
					_drop_pickup(s, cur, 0)
					phase = 0
					return RUNNING
				if r == ARRIVED:
					unreserve_one(map, cur.cell, cur.id)
					var got := 0
					# (a liquid comes in its containers; for a blueprint just what it
					# needs is poured in there, and the containers are put down)
					for it in map.take(cur.cell, cur.id, cur.n):
						s.carrying.append(it)
						var u: int = Supplies.units(it, cur.id)
						loads.append([it, cur.to, cur.id, mini(u, cur.n - got)])
						got += u
					_drop_pickup(s, cur, mini(got, cur.n))
					phase = 0
			2:   # next drop-off
				if loads.is_empty():
					return DONE
				var best = null
				var bd := INF
				for l in loads:
					var c: Vector2i = l[1] if l[1] is Vector2i else l[1].cell
					var d := Vector2(c - s.cell()).length()
					if d < bd:
						bd = d
						best = l[1]
				cur = best
				var tc: Vector2i = cur if cur is Vector2i else cur.cell
				if not (cur is Vector2i) and not s.world.blueprints.has(cur):
					_drop_here(s, cur)   # blueprint cancelled: put its share down
					return RUNNING
				stand = cur.work_spot(s) if cur is VehicleTask else _stand_for(map, tc, s.cell())
				if stand.x < 0:
					_drop_here(s, cur)
					return RUNNING
				phase = 3
			3:
				var r: int = s.go_to(stand, dt)
				if r == FAILED:
					s.mark_unreach(tc_of(cur), 120.0)
					_drop_here(s, cur)
					phase = 2
					return RUNNING
				if r == ARRIVED:
					for l in loads.duplicate():
						if l[1] != cur:
							continue
						if cur is Vector2i:
							map.add_item(cur, l[0])
						elif Supplies.is_liquid(str(l[2])):
							var tmp: Array = [l[0]]
							var k: int = int(Supplies.drain(tmp, str(l[2]), int(l[3])).n)
							cur.delivered[l[2]] = cur.delivered.get(l[2], 0) + k
							cur.incoming[l[2]] = max(0, cur.incoming.get(l[2], 0) - int(l[3]))
							map.add_items(map.nearest_passable(stand), tmp)
						else:
							cur.delivered[l[0].id] = cur.delivered.get(l[0].id, 0) + int(l[0].n)
							if Power.is_cell(str(l[0].id)):
								cur.charge += float(Power.charge(l[0]))
							cur.incoming[l[0].id] = max(0, cur.incoming.get(l[0].id, 0) - int(l[0].n))
						s.carrying.erase(l[0])
						loads.erase(l)
					phase = 2
		return RUNNING

	static func tc_of(t) -> Vector2i:
		return t if t is Vector2i else t.cell

	## A pickup is done (or failed): fix the blueprint's incoming count.
	func _drop_pickup(s, p: Dictionary, got: int) -> void:
		pickups.erase(p)
		if not (p.to is Vector2i):
			p.to.incoming[p.id] = max(0, p.to.incoming.get(p.id, 0) - (p.n - got))
		if got <= 0:
			unreserve_one(s.world.map, p.cell, p.id)

	## Something being hauled was put down on the way (to fight):
	## it's no longer coming.
	func lost(_s, inst: Dictionary) -> void:
		for l in loads.duplicate():
			if is_same(l[0], inst):
				if not (l[1] is Vector2i):
					l[1].incoming[l[2]] = max(0, l[1].incoming.get(l[2], 0) - int(l[3]))
				loads.erase(l)

	## Can't reach a drop-off: leave that share on the ground here.
	func _drop_here(s, to) -> void:
		for l in loads.duplicate():
			if l[1] != to:
				continue
			if not (to is Vector2i):
				to.incoming[l[2]] = max(0, to.incoming.get(l[2], 0) - int(l[3]))
			s.world.map.add_item(s.cell(), l[0])
			s.carrying.erase(l[0])
			loads.erase(l)

	func finish(s, result: int) -> void:
		release(s)
		for p in pickups:
			if not (p.to is Vector2i):
				p.to.incoming[p.id] = max(0, p.to.incoming.get(p.id, 0) - p.n)
		pickups.clear()
		for l in loads:
			if not (l[1] is Vector2i):
				l[1].incoming[l[2]] = max(0, l[1].incoming.get(l[2], 0) - int(l[3]))
		loads.clear()
		if result != DONE:
			s.drop_carrying()


class SortJob extends Job:
	var hearth := -1
	var src := Vector2i.ZERO
	var dst := Vector2i.ZERO
	var item_id := ""
	var count := 0
	var src_stand := Vector2i.ZERO
	var dst_stand := Vector2i(-2, -2)

	func _init(s_cell: Vector2i, d_cell: Vector2i, id: String, n: int) -> void:
		src = s_cell
		dst = d_cell
		item_id = id
		count = n
		kind = "haul"
		label = tr("Sorting %s") % Content.item_name(id, n)

	func step(s, dt: float) -> int:
		var map = s.world.map
		match phase:
			0:
				src_stand = src if map.passable_s(src) and map.move_cost(src) > 0 else map.adjacent_standable(src, s.cell())
				phase = 1
			1:
				var r: int = s.go_to(src_stand, dt)
				if r == FAILED:
					return FAILED
				if r == ARRIVED:
					unreserve_one(map, src, item_id)
					for it in map.take(src, item_id, count):
						s.carrying.append(it)
					if s.carrying.is_empty():
						return FAILED
					phase = 2
			2:
				# shelves, lockers and stoves are used from the next tile
				if dst_stand == Vector2i(-2, -2):
					dst_stand = dst if map.passable_s(dst) and map.move_cost(dst) > 0 else map.adjacent_standable(dst, s.cell())
					if dst_stand.x < 0:
						return FAILED
				var r: int = s.go_to(dst_stand, dt)
				if r == FAILED:
					return FAILED
				if r == ARRIVED:
					for it in s.carrying:
						map.add_item(dst, it)
					s.carrying.clear()
					return DONE
		return RUNNING

	func finish(s, result: int) -> void:
		release(s)
		if result != DONE:
			s.drop_carrying()


# ============================================================ departures

## Walks a survivor who is setting out (scouting / expedition) to the map
## edge, then takes them out of the base.
class LeaveJob extends Job:
	var dest := Vector2i.ZERO
	var t := 0.0
	var out := false   # got to the edge (or gave up trying): not just cancelled

	func _init(d: Vector2i) -> void:
		dest = d
		kind = "leave"
		label = tr("Setting out")

	func step(s, dt: float) -> int:
		t += dt
		var r: int = s.go_to(dest, dt)
		if r == ARRIVED or r == FAILED or t > 120.0:
			out = true
			return DONE
		return RUNNING

	func finish(s, _result: int) -> void:
		# detach_survivor clears `departing` before cancelling this job, so a
		# survivor taken out (or brought back) by other means isn't removed twice.
		# Cancelled on the way (taken over, given an order): still leaving, they
		# walk on afterwards (Survivor._ai_tick), never just vanish.
		if s.departing and out:
			s.departing = false
			s.world.call_deferred("detach_survivor", s, true)



## Setting out with a vehicle: get in (or take hold of the cart, or, if
## there's no room, walk out). The vehicle takes them off the map.
class VehicleLeaveJob extends LeaveJob:
	var veh
	var role := "board"
	var use
	var boarded := false

	func _init(v, r: String, d: Vector2i) -> void:
		super(d)
		veh = v
		role = r
		label = tr("Setting out in the %s") % v.vname if r != "walk" else tr("Setting out")
		use = VehicleUseJob.new(v, r) if r != "walk" else null

	func step(s, dt: float) -> int:
		if use != null and not boarded:
			if not is_instance_valid(veh):
				use = null
				return RUNNING
			var r: int = use.step(s, dt)
			if r == DONE:
				boarded = true
				if role != "drag":
					return RUNNING   # sits tight: the vehicle takes them out
			elif r == FAILED:
				use = null   # no room: walk
				role = "walk"
			return RUNNING
		if boarded and role != "drag":
			return RUNNING
		return super(s, dt)

	func finish(s, result: int) -> void:
		if boarded and role != "drag" and is_instance_valid(veh) and s.in_vehicle == veh:
			out = false   # (sitting in it: the vehicle takes them out)
		super(s, result)



# ============================================================ trap orders

## Fetches a trap item from storage and sets it on a marked tile.
class SetTrapJob extends Job:
	var des: Dictionary
	var src := Vector2i(-1, -1)
	var t := 0.0

	func _init(d: Dictionary, from: Vector2i) -> void:
		des = d
		src = from
		kind = "build"
		label = tr("Setting a %s") % Devices.trap_name(Devices.trap_for_item(str(d.item)))

	func step(s, dt: float) -> int:
		var map = s.world.map
		match phase:
			0:
				var stand: Vector2i = src if map.passable_s(src) and not map.is_hazard(src) else map.adjacent_standable(src, s.cell())
				var r: int = s.go_to(stand, dt)
				if r == FAILED:
					return FAILED
				if r == ARRIVED:
					unreserve_one(map, src, str(des.item))
					var got: Array = map.take(src, str(des.item), 1)
					if got.is_empty():
						return FAILED
					s.carrying.append_array(got)
					phase = 1
			1:
				var r: int = s.go_to(des.cell, dt)
				if r == FAILED:
					return FAILED
				if r == ARRIVED:
					phase = 2
			2:
				t += dt
				s.working = true
				if t < Devices.trap_set_time(str(des.item)):
					return RUNNING
				s.carrying.clear()
				Devices.set_trap(s.world, des.cell, Devices.trap_for_item(str(des.item)), str(des.item))
				s.world.designations.erase(s.world.map.idx(des.cell))
				s.practice("traps", 4)
				return DONE
		return RUNNING

	func finish(s, result: int) -> void:
		des.worker = null
		if result != DONE:
			s.drop_carrying()


# ============================================================ reading

## Fetches a book, finds a seat and reads for a while (free time).
class ReadJob extends Job:
	var src := Vector2i(-1, -1)
	var book := ""
	var seat := Vector2i(-1, -1)
	var read_s := 0.0
	var session_s := 5400.0
	var idle_read := false   # free-time reading: dropped as soon as there's work

	func _init(from: Vector2i, id: String) -> void:
		src = from
		book = id
		kind = "relax"
		label = tr("Reading %s") % Content.item_name(id)

	func step(s, dt: float) -> int:
		var world = s.world
		var map = world.map
		match phase:
			0:
				if src.x < 0:
					phase = 2
					return RUNNING
				var stand: Vector2i = src if map.passable_s(src) and map.move_cost(src) > 0 else map.adjacent_standable(src, s.cell())
				var r: int = s.go_to(stand, dt)
				if r == FAILED:
					return FAILED
				if r == ARRIVED:
					unreserve_one(map, src, book)
					var got: Array = map.take(src, book, 1)
					if got.is_empty():
						return FAILED
					for it in got:
						it["using"] = true   # (read here: doesn't take pack room)
					s.carrying.append_array(got)
					seat = world.reading_spot(s.cell())
					phase = 1
			1:
				var r: int = s.go_to(seat, dt)
				if r == FAILED or r == ARRIVED:
					phase = 2
			2:
				if not world.can_read_at(s.cell()):
					label = tr("Too dark to read")
					return FAILED
				var g: float = dt * Game.clock_scale
				read_s += g
				s.doing = true
				Books.read_tick(world, s, book, g)
				label = tr("Reading %s") % Content.item_name(book)
				if read_s >= session_s:
					return DONE
		return RUNNING

	func finish(s, _result: int) -> void:
		release(s)   # (a book it was on its way to: free for others again)
		if read_s > 600.0:
			Books.finish_session(s.world, s, book, read_s)
		s.drop_carrying()
