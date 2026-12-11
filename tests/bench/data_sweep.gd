## Data sweep: runs the game's systems and the UI over all the CBN data,
## part by part (--part=items|recipes|tiles|monsters|traps|ui|actions|maps).
## A script error stops the run: the last "SWEEP <part> at ..." line says
## where.
extends Node

const Inspect = preload("res://scripts/ui/inspect.gd")
const Books = preload("res://scripts/game/books.gd")
const Supplies = preload("res://scripts/game/supplies.gd")
const Fire = preload("res://scripts/game/fire.gd")
const D = preload("res://scripts/game/devices.gd")
const MS = preload("res://scripts/game/monster_specials.gd")
const Lighting = preload("res://scripts/world/lighting.gd")
const IG = preload("res://scripts/core/itemgroups.gd")
const Needs = preload("res://scripts/game/needs.gd")
const Medicine = preload("res://scripts/game/medicine.gd")
const Jobs = preload("res://scripts/game/jobs.gd")
const Locations = preload("res://scripts/game/locations.gd")
const ExpMap = preload("res://scripts/world/expedition_map.gd")
const MapData = preload("res://scripts/world/map_data.gd")
const Search = preload("res://scripts/game/search.gd")

var main
var world
var map
var s
var o: Vector2i
var parts: Array = []


func at(part: String, what) -> void:
	print("SWEEP %s at %s" % [part, str(what)])


func ticks(n: int, dt: float = 1.0 / 60.0) -> void:
	for i in n:
		world._tick(dt)
		if i % 30 == 0:
			await get_tree().process_frame


func clear_area(r: int = 6) -> void:
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			var c := o + Vector2i(dx, dy)
			map.set_ter(c, "t_dirt")
			map.set_furn(c, "")
			map.items.erase(map.idx(c))
			world.traps.erase(map.idx(c))
	world.fields.cells.clear()


func kill_all() -> void:
	for m in world.monsters.duplicate():
		if is_instance_valid(m) and m.alive:
			m.hp = 0.0
			m.die()


func run(m) -> void:
	main = m
	world = main.world
	map = world.map
	s = world.survivors[0]
	world.horde.next_time = Game.time + 1e9
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--part="):
			parts = a.substr(7).split(",")
	if parts.is_empty():
		parts = ["items", "recipes", "tiles", "traps", "monsters", "ui", "actions", "maps"]
	o = map.nearest_passable(world.base_rect.end + Vector2i(12, 12))
	for sv in world.survivors:
		sv.priorities = {"combat": 0, "build": 0, "craft": 0, "haul": 0}
		sv._cancel_job()
	var t0 := Time.get_ticks_msec()
	for p in parts:
		var t1 := Time.get_ticks_msec()
		await call("part_" + p)
		print("SWEEP part %s done in %d ms" % [p, Time.get_ticks_msec() - t1])
	print("SWEEPTEST finished in %d s" % ((Time.get_ticks_msec() - t0) / 1000))
	get_tree().quit(0)


# --------------------------------------------------------------- items

func part_items() -> void:
	var n := 0
	var ids: Array = Content.items.keys()
	ids.sort()
	for id in ids:
		at("items", id)
		var inst := {"id": id, "n": 1, "age": 3.0 * 86400.0}
		Inspect.text(id, inst)
		Inspect.text(id, {})
		main.hud.item_actions(id)
		Supplies.is_liquid(id)
		Supplies.container_ml(id)
		Supplies.spoils_s(id)
		Supplies.freshness(inst)
		Fire.fuel_s(id)
		Fire._starter(id)
		D.trap_for_item(id)
		Lighting.item_lum(id)
		Lighting.item_lum_on(inst)
		Books.is_book(id)
		Books.book_skill(id)
		Books.book_time_s(id)
		Books.book_recipes(id)
		Needs.is_food(id)
		Needs.is_drink(id)
		if Needs.is_food(id) or Needs.is_drink(id):
			Needs.food_value(id)
		IG.make(id, 1)
		Search.item_matches(id, "c:stick q:CUT")
		n += 1
	# consuming / using every comestible and medicine
	var t = world.survivors[1]
	for id in ids:
		var o2 := Content.item(id)
		var ty := str(o2.get("type", ""))
		if ty != "COMESTIBLE" and not o2.has("use_action"):
			continue
		at("items/use", id)
		t.effects.clear()
		t.hp = t.max_hp
		t.inventory.clear()
		t.inventory_add(IG.make(id, 1))
		if ty == "COMESTIBLE":
			Needs.consume_portion(t, id)
			Supplies.on_consume(t, id)
		var i: int = t.inventory.size() - 1
		if i >= 0:
			t.use_item(i)
		for k in 3:
			t.tick(1.0)
	t.effects.clear()
	t.inventory.clear()
	print("SWEEP items: %d items" % n)


# ------------------------------------------------------------- recipes

func part_recipes() -> void:
	var books := Books.books_available(world)
	var n := 0
	for rid in Content.recipes:
		at("recipes", rid)
		Books.unknown_reason(world, rid, books)
		world.jobs.can_craft(s, Content.recipes[rid])
		n += 1
	var hud = main.hud
	hud.toggle_menu("Crafting")
	await get_tree().process_frame
	var menu = hud.menu
	menu.show_unknown.button_pressed = true
	for t in menu.TABS:
		at("crafting tab", t[0])
		menu._set_cat(t[0])
		for sc in menu.sub_btns.keys():
			menu._set_sub(sc)
		menu._set_cat(t[0])
	# every recipe's detail page
	menu.shown = menu._ids.duplicate()
	for i in menu.shown.size():
		at("crafting pick", menu.shown[i])
		menu._on_pick(i)
	for q in ["c:stick", "t:hammer", "q:CUT", "plank", "s:fabrication", "zzz"]:
		at("crafting search", q)
		menu.set_search(q)
		await get_tree().process_frame
		menu._fill()
	menu.only_have.button_pressed = true
	menu._fill()
	hud.toggle_menu("Crafting")
	hud.toggle_menu("Building")
	await get_tree().process_frame
	var bm = hud.menu
	bm.only_have.button_pressed = false
	var cats := {}
	for e in bm.entries:
		cats[e.category] = true
	for c in cats:
		at("building cat", c)
		bm._set_cat(c)
		for i in bm.shown.size():
			at("building pick", bm.shown[i].group)
			bm._on_pick(i)
	bm.only_have.button_pressed = true
	bm._fill()
	hud.close_menus()
	print("SWEEP recipes: %d" % n)


# ---------------------------------------------------------------- tiles

func part_tiles() -> void:
	clear_area()
	var c := o
	s.position = map.center(o + Vector2i(1, 0))
	world.select(s)
	var hud = main.hud
	var n := 0
	for t in Content.ter_info.size():
		var tid: String = Content.ter_info[t].id
		at("ter", tid)
		map.set_ter(c, tid)
		world.on_tile_rebuilt(c)
		_probe(c)
		n += 1
	map.set_ter(c, "t_dirt")
	for f in Content.furn_info.size():
		var fid: String = Content.furn_info[f].id
		if fid == "" or fid == "f_null":
			continue
		at("furn", fid)
		map.set_furn(c, fid)
		map.add_item(c, IG.make("2x4", 2))
		world.on_tile_rebuilt(c)
		_probe(c)
		map.items.erase(map.idx(c))
		n += 1
	map.set_furn(c, "")
	world.on_tile_rebuilt(c)
	hud.close_menus()
	print("SWEEP tiles: %d" % n)


func _probe(c: Vector2i) -> void:
	var hud = main.hud
	D.gate_def(map, c)
	D.gate_tiles(map, c)
	D.gate_is_open(map, c)
	D.pry_data(map, c)
	D.lockpick_result(map, c)
	D.is_locked(map, c)
	D.sealed(map, c)
	Fire.is_hearth(map, c)
	Fire.flammable(map, c)
	Supplies.tank_ml(map, c)
	Supplies.capacity_ml(map, c)
	map.room_ml(c)
	Needs.is_indoors(world, c)
	world.light_at(c)
	world.lighting.tick(1.0)
	hud.open_context(s, c)
	if hud._ctx != null and is_instance_valid(hud._ctx):
		hud._ctx.queue_free()
		hud._ctx = null


# ---------------------------------------------------------------- traps

func part_traps() -> void:
	clear_area()
	var n := 0
	for tid in Content.traps:
		at("trap", tid)
		var c := o + Vector2i(2, 2)
		clear_area()
		D.trap_name(tid)
		D.trap_set_time(tid)
		var items: Array = []
		for id in Content.items:
			if D.trap_for_item(id) == tid:
				items.append(id)
		D.set_trap(world, c, tid, items[0] if items.size() > 0 else "")
		var z = world.spawn_monster("mon_zombie", c, true)
		if z != null:
			D.trigger(world, z, c)
			await ticks(30)
		D.disarm(world, c)
		kill_all()
		n += 1
	# traps through monster movement, and survivors setting them
	clear_area()
	var c2 := o + Vector2i(3, 0)
	for id in ["beartrap", "caltrops", "landmine", "board_trap", "tripwire", "crossbow_trap", "shotgun_trap"]:
		if not Content.items.has(id) or D.trap_for_item(id) == "":
			continue
		at("trap order", id)
		s.inventory.clear()
		s.inventory_add(IG.make(id, 1))
		s.position = map.center(o)
		world.designate_trap(c2, id)
		s.priorities["build"] = 1
		await ticks(600)
		s.priorities["build"] = 0
		var _z = world.spawn_monster("mon_zombie", c2 + Vector2i(4, 0), true)
		await ticks(300)
		kill_all()
		D.disarm(world, c2)
	print("SWEEP traps: %d" % n)


# ------------------------------------------------------------- monsters

func part_monsters() -> void:
	clear_area(10)
	var ids: Array = Content.monsters.keys()
	ids.sort()
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	for id in ids:
		MS.evolve(id, 400.0, rng)
		for sp in Content.as_array(Content.monsters[id].get("special_attacks", [])):
			var nm := str(sp[0]) if typeof(sp) == TYPE_ARRAY and sp.size() > 0 else (str(sp.get("id", sp.get("type", ""))) if typeof(sp) == TYPE_DICTIONARY else str(sp))
			MS.supported(nm)
			MS.range_of(nm)
	var bait = world.survivors[2]
	bait.position = map.center(o)
	var batch := 12
	var i := 0
	while i < ids.size():
		var group := ids.slice(i, i + batch)
		at("monsters", group)
		if not is_instance_valid(bait) or not bait.alive:
			# (something killed it outright: the next one stands in)
			var left: Array = world.survivors.filter(func(x): return is_instance_valid(x) and x.alive)
			if left.is_empty():
				print("SWEEP monsters: everyone died at ", group)
				break
			bait = left[0]
		bait.hp = bait.max_hp
		bait.effects.clear()
		bait.position = map.center(o)
		for k in group.size():
			var ang := TAU * k / group.size()
			var c := o + Vector2i(int(round(cos(ang) * 4)), int(round(sin(ang) * 4)))
			world.spawn_monster(group[k], c, true)
		for j in 90:
			if is_instance_valid(bait):
				bait.hp = bait.max_hp
			world._tick(1.0 / 30.0)
			if j % 30 == 0:
				await get_tree().process_frame
		kill_all()
		await ticks(10)
		world.fields.cells.clear()
		i += batch
	print("SWEEP monsters: %d" % ids.size())


# ------------------------------------------------------------------- ui

func part_ui() -> void:
	var hud = main.hud
	for name in ["Building", "Crafting", "Orders", "Storage", "Tasks", "Exploration", "Debug"]:
		at("menu", name)
		hud.toggle_menu(name)
		for k in 5:
			await get_tree().process_frame
		if name == "Storage":
			var sm = hud.menu
			sm.carried.button_pressed = true
			for ci in sm.cat_opt.item_count:
				sm.cat_opt.select(ci)
				sm._fill()
			for q in ["c:stick", "water", "q:CUT", "zzz", ""]:
				sm.search.text = q
				sm._fill()
		if name == "Orders":
			hud.menu._fill_zones()
		hud.close_menus()
	for sv in world.survivors:
		at("sheet", sv.sname)
		hud.open_survivor_sheet(sv)
		await get_tree().process_frame
		hud.close_popup()
		hud.open_inventory(sv)
		await get_tree().process_frame
		hud.close_popup()
	for f in ["open_log", "open_settings", "open_help", "open_team_orders"]:
		at("popup", f)
		hud.call(f)
		for k in 3:
			await get_tree().process_frame
		hud.close_popup()
	Game.msg("test message with a place", Color.WHITE, o)
	Game.alert("hurt", "test alert", Color.RED, o)
	hud.open_log()
	await get_tree().process_frame
	hud.close_popup()
	var ids: Array = Content.items.keys()
	ids.sort()
	for k in range(0, ids.size(), 23):
		at("inspect popup", ids[k])
		hud.open_inspect(ids[k], {"n": 1, "age": 1e5})
	hud.close_popup()
	hud.set_debug_mode(true)
	hud.set_debug_mode(false)
	# direct control: interact with interesting tiles
	clear_area()
	Game.set_controlled(s)
	s.position = map.center(o)
	var specials := {"f_fireplace": "", "f_bathtub": "", "f_bookcase": "", "f_crate_c": "", "f_gunsafe_ml": "", "f_safe_l": ""}
	for fid in specials:
		if Content.fidx(fid) < 0:
			continue
		at("interact furn", fid)
		map.set_furn(o + Vector2i(1, 0), fid)
		s.interact(o + Vector2i(1, 0))
		await get_tree().process_frame
		map.set_furn(o + Vector2i(1, 0), "")
	for tid in ["t_door_locked", "t_door_c", "t_window_domestic", "t_palisade_pulley", "t_gates_mech_control", "t_door_metal_locked"]:
		if Content.tidx(tid) < 0:
			continue
		at("interact ter", tid)
		map.set_ter(o + Vector2i(1, 0), tid)
		s.interact(o + Vector2i(1, 0))
		await get_tree().process_frame
		map.set_ter(o + Vector2i(1, 0), "t_dirt")
	Game.set_controlled(null)
	print("SWEEP ui done")


# -------------------------------------------------------------- actions

## Every context-menu action on a set of interesting tiles, carried out.
func part_actions() -> void:
	var hud = main.hud
	kill_all()
	clear_area()
	var setups := [
		["f_fireplace", "", ["2x4", "matches", "lighter"]],
		["f_bathtub", "", ["water_clean", "bottle_plastic"]],
		["", "t_door_locked", []],
		["", "t_window_domestic", []],
		["", "t_door_metal_locked", []],
		["f_crate_c", "", ["rock"]],
		["", "", ["beartrap", "caltrops", "landmine"]],
		["", "", ["water", "bottle_plastic", "meat_cooked", "can_beans", "bandages", "flashlight", "matches", "cig"]],
		["", "", []],
	]
	var tools := ["crowbar", "lockpick", "hammer", "screwdriver", "matches", "flashlight"]
	var books_list: Array = []
	for id in Content.items:
		if Books.is_book(id):
			books_list.append(id)
			if books_list.size() >= 3:
				break
	setups.append(["f_bookcase", "", books_list])
	for su in setups:
		clear_area()
		var c := o + Vector2i(2, 0)
		if su[1] != "" and Content.tidx(su[1]) >= 0:
			map.set_ter(c, su[1])
		if su[0] != "" and Content.fidx(su[0]) >= 0:
			map.set_furn(c, su[0])
		for id in su[2]:
			if Content.items.has(id):
				map.add_item(c, IG.make(id, 2))
		world.on_tile_rebuilt(c)
		await get_tree().process_frame
		hud.open_context(s, c)
		var n_act: int = hud._ctx_actions.size() if hud._ctx_actions != null else 0
		for ai in n_act:
			s.hp = s.max_hp
			s.effects.clear()
			s.inventory.clear()
			for tid in tools:
				if Content.items.has(tid):
					s.inventory_add(IG.make(tid, 1))
			s.position = map.center(o)
			hud.open_context(s, c)
			if ai >= hud._ctx_actions.size():
				break
			var act = hud._ctx_actions[ai]
			print("ACT %s/%s: %s" % [su[0], su[1], str(act.slice(1)) if typeof(act) == TYPE_ARRAY else str(act)])
			hud._on_ctx(ai)
			await ticks(240, 1.0 / 30.0)
			print("    -> job '%s' ter %s furn %s burning %s trap %s items %s inv %s" % [s.job_text, map.ter_id(c), map.furn_id(c), Fire.burning(world, c),
				world.traps.get(map.idx(c), {}).get("id", "-"), str(map.items_at(c).map(func(x): return "%s x%d" % [x.id, x.n])),
				str(s.inventory.map(func(x): return x.id)), ])
			s._cancel_job()
		if hud._ctx != null and is_instance_valid(hud._ctx):
			hud._ctx.queue_free()
			hud._ctx = null
	clear_area()
	print("SWEEP actions done")


# ----------------------------------------------------------------- maps

## Builds many CBN locations and checks liquids/food spawn sanely.
func part_maps() -> void:
	var cands := Locations.candidates()
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	var spills := [0]   # (a box: a lambda can't add to a captured int)
	var liquids := 0
	for i in 80:
		var loc: Dictionary = cands[rng.randi() % cands.size()]
		at("map", loc.key)
		var m := MapData.new()
		m.spilled.connect(func(_c, _id, n): spills[0] += n)
		var p := ExpMap.plan(loc, rng)
		m.setup(p.size.x, p.size.y, 20, int(p.get("zmin", 0)), int(p.get("zmax", 0)))
		ExpMap.build(m, p, rng)
		await get_tree().process_frame
		for k in m.items:
			for it in m.items[k]:
				if Supplies.is_liquid(it.id):
					liquids += it.n
	print("SWEEP maps: 80 built, %d liquid charges kept, %d spilled" % [liquids, spills[0]])
