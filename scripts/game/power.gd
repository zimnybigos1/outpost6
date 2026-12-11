## Charges, after CBN: battery tools run on a battery cell put in them (a
## MAGAZINE of ammo_type "battery"; 1 charge = 1 kJ), fuel tools on the fuel
## in their own tank ("ammo": gasoline, max_charges), a few tools on a battery
## built in (max_charges + RECHARGE). Grid tools (USES_GRID_POWER: the pseudo
## items of grid furniture, the grid welder's "fake_gridwelder") draw on the
## map's power grid instead.
##
## An instance keeps its charge in "loaded" (as guns keep rounds) and the
## battery cell in it in "mag" (as guns keep magazines). A loose battery cell
## keeps its own charge in "loaded".
##
## What uses charges, as in CBN: a recipe's or construction's tool with
## charges ([id, charges]) uses them once per craft. Qualities don't (CBN),
## except that a powered tool doing a job by its quality (a jackhammer
## mining) uses its charges_per_use, as CBN's use actions do.
extends RefCounted


static func cfg() -> Dictionary:
	return Content.balance().get("power", {})


static func _ammo_list(id: String) -> Array:
	var a = Content.item(id).get("ammo", null)
	if a == null:
		return []
	return a if typeof(a) == TYPE_ARRAY else [a]


## A battery cell (CBN MAGAZINE of ammo_type battery).
static func is_cell(id: String) -> bool:
	var o := Content.item(id)
	if str(o.get("type", "")) != "MAGAZINE":
		return false
	var at = o.get("ammo_type", "")
	return (at if typeof(at) == TYPE_ARRAY else [at]).has("battery")


## A tool that runs on charges (battery or fuel); not guns.
static func powered(id: String) -> bool:
	var o := Content.item(id)
	return str(o.get("type", "")) in ["TOOL", "TOOL_ARMOR", "GENERIC"] and not _ammo_list(id).is_empty() and not grid_tool(id)


## "battery", "gasoline", ... ("" if it doesn't run on anything).
static func ammo_of(id: String) -> String:
	var a := _ammo_list(id)
	return str(a[0]) if not a.is_empty() else ""


static func runs_on_battery(id: String) -> bool:
	return _ammo_list(id).has("battery")


## The battery cells that fit (CBN "magazines": [["battery", [ids]]]).
static func cells_for(id: String) -> Array:
	var out: Array = []
	var ms = Content.item(id).get("magazines", [])
	if typeof(ms) != TYPE_ARRAY:
		return out
	for m in ms:
		if typeof(m) == TYPE_ARRAY and m.size() >= 2 and typeof(m[1]) == TYPE_ARRAY:
			for x in m[1]:
				if Content.items.has(str(x)):
					out.append(str(x))
	return out


## Uses a battery cell (rather than charges of its own).
static func takes_cell(id: String) -> bool:
	return not cells_for(id).is_empty()


static func grid_tool(id: String) -> bool:
	return Content.as_array(Content.item(id).get("flags", [])).has("USES_GRID_POWER")


static func per_use(id: String) -> int:
	return int(Content.item(id).get("charges_per_use", 0))


## How much it can hold now (a cell's capacity; a tool's with its cell in it;
## a fuel or built-in battery tool's max_charges).
static func capacity(inst: Dictionary) -> int:
	var id := str(inst.id)
	if is_cell(id):
		return int(Content.item(id).get("capacity", 0))
	if takes_cell(id):
		var m := str(inst.get("mag", ""))
		return int(Content.item(m).get("capacity", 0)) if m != "" else 0
	return int(Content.item(id).get("max_charges", 0))


static func charge(inst: Dictionary) -> int:
	return int(inst.get("loaded", 0))


## Charged on a charger: battery cells (RECHARGE), tools with a rechargeable
## cell in them or a built-in battery (RECHARGE).
static func rechargeable(inst: Dictionary) -> bool:
	var id := str(inst.id)
	if Content.as_array(Content.item(id).get("flags", [])).has("RECHARGE"):
		return is_cell(id) or (runs_on_battery(id) and not takes_cell(id))
	var m := str(inst.get("mag", ""))
	return m != "" and Content.as_array(Content.item(m).get("flags", [])).has("RECHARGE")


## A fresh instance: a tool with nothing in it, a flat cell.
static func init_instance(inst: Dictionary) -> void:
	var id := str(inst.id)
	if is_cell(id):
		inst["loaded"] = 0   # (CBN: a cell is made empty)
		inst["ammo"] = "battery"
	elif powered(id):
		inst["loaded"] = 0
		inst["ammo"] = ammo_of(id)


## As found: now and then with a cell in it and some charge (or fuel).
static func init_found(inst: Dictionary, rng: RandomNumberGenerator) -> void:
	var id := str(inst.id)
	if is_cell(id):
		inst["loaded"] = int(capacity(inst) * rng.randf_range(float(cfg().get("found_cell_min", 0.1)), 1.0))
	elif powered(id) and rng.randf() < float(cfg().get("found_tool_charged_chance", 0.5)):
		if takes_cell(id):
			inst["mag"] = cells_for(id)[0]
		inst["loaded"] = int(capacity(inst) * rng.randf_range(0.1, 1.0))


## Starting kit: a tool comes with a charged cell (or a full tank).
static func init_full(inst: Dictionary) -> void:
	var id := str(inst.id)
	if powered(id):
		if takes_cell(id) and str(inst.get("mag", "")) == "":
			inst["mag"] = cells_for(id)[0]
		inst["loaded"] = capacity(inst)
		inst["ammo"] = ammo_of(id)
	elif is_cell(id):
		inst["loaded"] = capacity(inst)


## Debug spawns: battery cells full, tools with a full cell (or tank), one
## instance each (they don't stack).
static func debug_items(id: String, n: int) -> Array:
	var IG = load("res://scripts/core/itemgroups.gd")
	var S = load("res://scripts/game/supplies.gd")
	if S.is_liquid(id):
		# n full containers of it (its usual container)
		var one: Array = S.in_default_container(id, 1 << 20)
		var per: int = int(one[0].liquid.n) if not one.is_empty() else 0
		return S.in_default_container(id, per * maxi(1, n)) if per > 0 else [IG.make(id, n)]
	if not (powered(id) or is_cell(id)):
		if int(Content.item(id).get("initial_charges", 0)) > 0 and not Content.is_charged(id):
			# (a tool with charges of its own, the spray can: one each, full)
			var each: Array = []
			for i in maxi(1, n):
				each.append(IG.make(id, 1))
			return each
		return [IG.make(id, n)]
	var out: Array = []
	for i in maxi(1, n):
		var inst: Dictionary = IG.make(id, 1)
		init_full(inst)
		out.append(inst)
	return out


## Every battery-powered or fuelled thing, and every cell, the survivors have
## and the map holds (debug).
static func all_charged_things(world) -> Array:
	var out: Array = []
	for i in world.map.items:
		for it in world.map.items[i]:
			if powered(it.id) or is_cell(it.id):
				out.append(it)
	for s in world.survivors:
		for it in s.inventory + s.worn:
			if powered(it.id) or is_cell(it.id):
				out.append(it)
	for vh in world.vehicles:
		for p in vh.parts:
			for it in p.get("items", []):
				if powered(it.id) or is_cell(it.id):
					out.append(it)
	return out


## Take the cell out: it becomes a loose cell with the charge it held.
static func take_cell(inst: Dictionary) -> Dictionary:
	var m := str(inst.get("mag", ""))
	if m == "":
		return {}
	var cell := {"id": m, "n": 1, "loaded": charge(inst), "ammo": "battery"}
	inst.erase("mag")
	inst["loaded"] = 0
	return cell


## Put a loose cell in (the old one, if any, comes back out).
static func put_cell(inst: Dictionary, cell: Dictionary) -> Dictionary:
	var old := take_cell(inst)
	inst["mag"] = str(cell.id)
	inst["loaded"] = charge(cell)
	inst["ammo"] = "battery"
	return old


static func fits(tool_id: String, cell_id: String) -> bool:
	return cell_id in cells_for(tool_id)


## Text for a list: " (80/100 kJ)", " (no battery)", " (2.0/5.0 L)".
static func status(inst: Dictionary) -> String:
	var id := str(inst.id)
	if is_cell(id):
		return " (%d/%d)" % [charge(inst), capacity(inst)]
	if not powered(id):
		return ""
	if takes_cell(id) and str(inst.get("mag", "")) == "":
		return Lang.t(" (no battery)")
	var a := ammo_of(id)
	if a != "battery" and Content.items.has(a) and Content.is_charged(a) and str(Content.item(a).get("phase", "")) == "liquid":
		return " (%s %d/%d)" % [Content.item_name(a), charge(inst), capacity(inst)]
	return " (%d/%d)" % [charge(inst), capacity(inst)]


# ------------------------------------------------------- carried and used

## The most charge a survivor has in an item of this id (-1: none carried).
static func carried_charge(s, id: String) -> int:
	var best := -1
	for it in s.inventory:
		if it.id == id:
			best = maxi(best, charge(it) if powered(id) else 1000000)
	return best


## Does the survivor carry `id` with at least `n` charges (n <= 0: any)?
static func has_charged(s, id: String, n: int) -> bool:
	if n <= 0 or not powered(id):
		return s.has_item(id)
	return carried_charge(s, id) >= n


## Use n charges of a carried `id` (the fullest one). False if not enough.
static func use_carried(s, id: String, n: int) -> bool:
	if n <= 0 or not powered(id):
		return s.has_item(id)
	var best = null
	for it in s.inventory:
		if it.id == id and charge(it) >= n and (best == null or charge(it) > charge(best)):
			best = it
	if best == null:
		return false
	best["loaded"] = charge(best) - n
	return true


## Use the charges a requirement's tool groups ask for (one alternative per
## group: carried with charge, or a grid tool on the map with the grid's
## power). Called when a craft or a construction is done.
static func use_tools(world, s, tool_groups: Array, mult: int = 1) -> void:
	var bt: Array = world.map_tools() if world.has_method("map_tools") else []
	for g in tool_groups:
		var need_any := false
		for t in g:
			if int(t[1]) > 0:
				need_any = true
		if not need_any:
			continue
		for t in g:
			var n: int = int(t[1]) * mult
			if n <= 0:
				if s.has_item(str(t[0])) or str(t[0]) in bt:
					break
				continue
			if powered(str(t[0])) and use_carried(s, str(t[0]), n):
				break
			if str(t[0]) in bt and grid_tool(str(t[0])) and world.grid != null and world.grid.draw(n):
				break
			if str(t[0]) in bt and not grid_tool(str(t[0])):
				break


## Can this tool alternative be used for n charges right now (carried or on the map)?
static func alt_ready(world, s, id: String, n: int, bench_tools: Array) -> bool:
	if id in bench_tools:
		if grid_tool(id) and n > 0:
			return world.grid != null and world.grid.stored >= n
		return true
	return has_charged(s, id, n)
