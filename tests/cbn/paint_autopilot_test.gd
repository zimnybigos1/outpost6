## Vehicle painting (spray cans, CBN's named colours, the tint), sprites per
## direction, the programmable autopilot, CBN's collision rule (guard rails,
## fences), melee from vehicle seats, and sounds for everything.
extends "res://tests/lib/test_case.gd"
const IG = preload("res://scripts/core/itemgroups.gd")
const V = preload("res://scripts/vehicles/vehicles.gd")
const VSys = preload("res://scripts/vehicles/vehicle_systems.gd")
const Jobs = preload("res://scripts/game/jobs.gd")
const Paint = preload("res://scripts/vehicles/paint.gd")
const Vehicle = preload("res://scripts/vehicles/vehicle.gd")
const Sfx = preload("res://scripts/core/sfx.gd")
const Devices = preload("res://scripts/game/devices.gd")
const Drive = preload("res://tests/cbn/vehicle_driving_test.gd")




func sim(w, secs: float) -> void:
	for i in int(secs / 0.05):
		w._tick(0.05)


func heard(prefix: String) -> bool:
	return Sound.heard.any(func(h): return str(h).begins_with(prefix))


func run(main) -> void:
	var w = main.world
	var map = w.map
	w.horde.next_time = Game.time + 1e9
	var t26 = Drive.new()
	t26.kill_all(w)
	var area: Vector2i = t26.clear_area(w, w.base_center + Vector2i(0, 26), 60, 16)
	var s = w.survivors[0]
	for o in w.survivors:
		o._cancel_job()
	t26.park_all_others(w, [s])
	s.position = map.center(area + Vector2i(-20, 6))
	Sound.recording = true

	# ------------------------------------------------------------ paint (CBN)
	check("CBN's named colours are loaded (named_colors.json)", Content.named_colors.size() >= 200, Content.named_colors.size())
	var red: Color = Color.html(str(Content.named_colors.get("Traffic red", {}).get("value", "#BB1E10")))
	check("…a colour's name, or the nearest one 'Off-Brand'", Paint.color_name(red) == "Traffic red" and Paint.color_name(Color(red.r + 0.01, red.g, red.b)).ends_with("(Off-Brand)"), Paint.color_name(red))
	var tinted := 0
	var plain := 0
	for i in 16:
		var vh = w.spawn_vehicle("car", area + Vector2i(-24 + (i % 8) * 6, -6 + (i / 8) * 4), 0.0, 0, 50)
		if Paint.main_color(vh) != null:
			tinted += 1
		else:
			plain += 1
		w.remove_vehicle(vh)
	check("found vehicles come painted in CBN's named colours (some as they left the factory)", tinted >= 8 and plain >= 1, [tinted, plain])
	var car = t26.ready_car(w, "car", area + Vector2i(-10, 0), 0.0, null)
	for p in car.parts:
		p.erase("tint")
	var targets: Array = Paint.targets(car)
	check("paint goes on the part you see on each tile, outside (no glass, wheels or seats)", targets.size() >= 8 and not targets.any(func(p): return str(p.id).contains("windshield") or str(p.id).contains("seat") or str(p.id).contains("wheel")), targets.size())
	var can := IG.make("spray_can", 1)
	can["loaded"] = 20
	can["paint"] = red.to_html(false)
	var can2 := IG.make("spray_can", 1)
	can2["loaded"] = 20
	can2["paint"] = red.to_html(false)
	var store: Vector2i = area + Vector2i(-24, 6)
	map.add_item(store, can)
	map.add_item(store, can2)
	var found := IG.make("spray_can", 1)
	check("a spray can turns up with a colour of its own (CBN: random named colour)", Paint.can_color(found).a > 0.0 and found.has("paint"))
	var sup: Array = Paint.supplies(w)
	check("…the Paint menu lists the colours on hand", sup.any(func(e): return e.color != null and (e.color as Color).is_equal_approx(red) and e.charges == 40), sup.map(func(e): return [Paint.color_name(e.color), e.charges]))
	var need: int = Paint.cost(car, red)
	check("a paint job takes a charge a part (CBN charge_cost 1)", need == targets.size(), [need, targets.size()])
	s.give_order(Jobs.VehicleActJob.new(car, car.parts[0], "paint", red))
	sim(w, 120.0)
	var left := 0
	for it in s.inventory:
		if it.id == "spray_can":
			left += int(it.get("loaded", 0))
	check("a survivor fetches cans of that colour and paints it", Paint.main_color(car) != null and (Paint.main_color(car) as Color).is_equal_approx(red), Paint.color_name(Paint.main_color(car)))
	check("…using the paint (%d charges)" % need, left == 40 - need, left)
	var d: Dictionary = car.to_data()
	var car2 = w.add_vehicle_data(d)
	check("…the paint is saved part by part", car2 != null and Paint.main_color(car2) != null and (Paint.main_color(car2) as Color).is_equal_approx(red))
	if car2 != null:
		w.remove_vehicle(car2)
	# not enough: as far as it goes
	var blue: Color = Color.html(str(Content.named_colors.get("Ultramarine blue", {}).get("value", "#20214F")))
	var first := true
	for it in s.inventory:
		if it.id == "spray_can":
			it["paint"] = blue.to_html(false)
			it["loaded"] = 3 if first else 0
			first = false
	Jobs.VehicleActJob.do_act(s, car, car.parts[0], "paint", blue)
	var nblue: int = Paint.targets(car).filter(func(p): return Paint.tint_of(p) != null and (Paint.tint_of(p) as Color).is_equal_approx(blue)).size()
	check("short of paint: it goes as far as the can does (3 parts)", nblue == 3, nblue)
	# a chipper strips it
	s.inventory.append(IG.make("chipper", 1))
	Jobs.VehicleActJob.do_act(s, car, car.parts[0], "paint", Paint.STRIP)
	check("a paint chipper strips the paint", Paint.main_color(car) == null)
	# an older save: one colour for the whole body
	var old: Dictionary = car.to_data()
	old["paint"] = "red"
	var car3 = w.add_vehicle_data(old)
	check("an older save's colour is kept, as paint on the parts", car3 != null and Paint.main_color(car3) != null)
	if car3 != null:
		w.remove_vehicle(car3)
	check("painted parts are drawn on a layer with the paint shader", car._tint_layer_node().material is ShaderMaterial and (car._tint_layer_node().material as ShaderMaterial).shader.code == Vehicle.TINT_SHADER)

	# ------------------------------------------------------------ perspective
	car.facing = 0.0
	var p0: int = car._persp
	car.facing = deg_to_rad(40.0)
	var p40: int = car._persp
	car.facing = deg_to_rad(52.0)
	var p52: int = car._persp
	car.facing = deg_to_rad(181.0)
	var p180: int = car._persp
	car.facing = deg_to_rad(-90.0)
	var pn: int = car._persp
	check("the sprites to draw follow the vehicle round (E, S, W, N), with a little give at 45°", p0 == 0 and p40 == 0 and p52 == 1 and p180 == 2 and pn == 3, [p0, p40, p52, p180, pn])
	car.facing = 0.0

	# ------------------------------------------------------------ collisions
	var gc: Vector2i = area + Vector2i(10, -6)
	map.set_ter(gc, "t_guardrail")
	check("a guard rail stops vehicles (CBN: bashable, not flat)", map.veh_solid(map.idx(gc)) == 1)
	map.set_ter(gc + Vector2i(1, 0), "t_fence")
	check("a fence: smashed through (weak, like a shrub)", map.veh_solid(map.idx(gc + Vector2i(1, 0))) == 2)
	map.set_ter(gc + Vector2i(2, 0), "t_sand")
	map.set_ter(gc + Vector2i(3, 0), "t_grass_long")
	check("sand and long grass: driven over (VEH_TREAT_AS_BASH_BELOW)", map.veh_solid(map.idx(gc + Vector2i(2, 0))) == 0 and map.veh_solid(map.idx(gc + Vector2i(3, 0))) == 0)
	map.set_ter(gc + Vector2i(4, 0), "t_underbrush")
	check("underbrush: smashed through", map.veh_solid(map.idx(gc + Vector2i(4, 0))) == 2)
	for k in 5:
		map.set_ter(gc + Vector2i(k, 0), "t_pavement")
	# drive into a guard rail
	w.remove_vehicle(car)
	area = t26.clear_area(w, w.base_center + Vector2i(0, 26), 70, 16)
	var drv = w.survivors[1]
	drv._cancel_job()
	var rail_x := 6
	for y in range(-3, 4):
		map.set_ter(area + Vector2i(rail_x, y), "t_guardrail")
	var c2 = t26.ready_car(w, "car", area + Vector2i(-6, 0), 0.0, drv)
	for i in 120:
		c2.throttle = 1.0
		c2.steer = 0.0
		c2.tick(0.05)
	var front_x: float = (c2.position.x + float(c2.stats().xmax) * map.T) / map.T
	check("…a car driven at one doesn't go through", front_x < float(area.x + rail_x) + 1.2 and map.ter_id(area + Vector2i(rail_x, 0)) == "t_guardrail" or map.ter_id(area + Vector2i(rail_x, 0)) != "t_guardrail" and absf(c2.v) < 6.0, [front_x, area.x + rail_x, c2.v, map.ter_id(area + Vector2i(rail_x, 0))])
	c2.unboard(drv)
	w.remove_vehicle(c2)

	# ------------------------------------------------------------ autopilot
	area = t26.clear_area(w, w.base_center + Vector2i(0, 26), 70, 16)
	var ap_car = t26.ready_car(w, "car", area + Vector2i(-10, 0), 0.0, null)
	var ap: Dictionary = ap_car.add_part("programmable_autopilot", Vector2i(0, 0))
	ap_car.dirty()
	ap_car.hotwired = true
	var cpu = VSys.cpu_for(ap_car, ap)
	check("a programmable autopilot gives a driver you can take control of", cpu != null and cpu.autopilot_cpu != null)
	Game.set_controlled(cpu)
	check("…taking it: the car's on autopilot, driven by you, nobody in the seat", ap_car.remote_ap == cpu and ap_car.autopilot and ap_car.driver == null)
	var x0: float = ap_car.position.x
	Input.action_press("move_up")
	for i in 120:
		w._tick(0.05)
	Input.action_release("move_up")
	check("…W drives it", ap_car.position.x - x0 > map.T * 2.0 or ap_car.engine_on, [ap_car.position.x - x0, ap_car.engine_on, ap_car.engine_fail_msg])
	Game.set_controlled(null)
	check("…letting go: it stops being driven", ap_car.remote_ap == null and not ap_car.autopilot and ap_car.throttle == 0.0)
	w.remove_vehicle(ap_car)

	# ------------------------------------------------------------ melee from a seat
	area = t26.clear_area(w, w.base_center + Vector2i(0, 26), 70, 16)
	var bus_id := "flatbed_truck" if Content.vehicle_protos.has("flatbed_truck") else "pickup"
	var truck = t26.ready_car(w, bus_id, area + Vector2i(-10, 0), 0.0, null)
	var pas = w.survivors[2]
	pas._cancel_job()
	var seat: int = truck.free_seat(false)
	truck.board(pas, seat, false)
	var sm: Vector2i = truck.parts[seat].mount
	# a zombie climbed in, a tile away on an open part of the bed
	var open_m = null
	for m in truck.mounts():
		if truck.block_kind(m) == 0 and m != sm and Vector2(m - sm).length() <= 1.5 and not truck.parts_at(m).any(func(p): return V.has_flag(p.id, "SEAT")):
			open_m = m
	if open_m == null:
		for m in truck.mounts():
			if truck.block_kind(m) == 0 and m != sm and Vector2(m - sm).length() <= 2.0:
				open_m = m
	var z = w.spawn_monster("mon_zombie", truck.mount_cell(open_m), true)
	z.position = truck.mount_point(open_m)
	var zhp: float = z.hp
	for i in 200:
		w._tick(0.05)
		if z.alive:
			z.position = truck.mount_point(open_m)
	check("a passenger fights off a zombie that got into the vehicle", not z.alive or z.hp < zhp, [zhp, z.hp, pas.job_text])
	check("…from their seat", pas.in_vehicle == truck)
	t26.kill_all(w)
	# through the side of a closed car: no
	var sedan = t26.ready_car(w, "car", area + Vector2i(12, 0), 0.0, null)
	var pas2 = w.survivors[3]
	pas2._cancel_job()
	sedan.board(pas2, sedan.free_seat(false), false)
	var _outside: Vector2i = sedan.mount_cell(sedan.parts[sedan.free_seat(false) if sedan.free_seat(false) >= 0 else 0].mount)
	var z2 = w.spawn_monster("mon_zombie", map.cell_at(pas2.position) + Vector2i(0, -3), true)
	check("…but not through a closed car's side", not pas2.cabin_reach(z2), [pas2.cell(), z2.cell()])
	t26.kill_all(w)
	# your own car can't be bashed from inside it
	var hp_before := 0.0
	for p in sedan.parts:
		hp_before += float(p.hp)
	pas2.attack_cd = 0.0
	var own_c: Vector2i = sedan.mount_cell(sedan.mounts()[0])
	var r_own: bool = pas2.smash(own_c)
	var hp_after := 0.0
	for p in sedan.parts:
		hp_after += float(p.hp)
	check("you can't bash the vehicle you're sitting in", not r_own and is_equal_approx(hp_before, hp_after), [hp_before, hp_after])
	sedan.unboard(pas2)
	truck.unboard(pas)

	# ------------------------------------------------------------ sounds
	Sound.heard.clear()
	check("melee sounds by CBN's rule (skill and volume): a knife cuts small, a shovel (3.5 L) bashes big, a sledgehammer (1.25 L) small, fists small",
		Sfx.melee_variant(Content.item("knife_combat"), 2.0, 10.0) == "small_cutting" and Sfx.melee_variant(Content.item("shovel"), 10.0, 0.0) == "big_bash" \
		and Sfx.melee_variant(Content.item("hammer_sledge"), 30.0, 0.0) == "small_bash" and Sfx.melee_variant({}, 0.0, 0.0) == "small_bash",
		[Sfx.melee_variant(Content.item("knife_combat"), 2.0, 10.0), Sfx.melee_variant(Content.item("shovel"), 10.0, 0.0)])
	# a shot, and where it lands
	var gun := IG.make("glock_19", 1)
	gun["ammo"] = "9mm"
	gun["loaded"] = 5
	s.inventory.append(gun)
	s.wield = s.inventory.size() - 1
	var Combat = load("res://scripts/game/combat.gd")
	Combat.fire(w, s, 0.0)
	check("a shot: fire_gun <the weapon's sound: its own, a similar gun's, or the pack's default> (and the brass)", heard("fire_gun|" + Sfx.gun_variant("glock_19")) and heard("fire_gun|brass_eject"), Sound.heard)
	Sound.heard.clear()
	Sfx.bullet_hit(w, Vector2.ZERO, null, area)
	map.set_ter(area + Vector2i(0, 1), "t_water_sh")
	Sfx.bullet_hit(w, Vector2.ZERO, null, area + Vector2i(0, 1))
	check("bullets hit walls and water (bullet_hit hit_wall / hit_water)", heard("bullet_hit|hit_wall") and heard("bullet_hit|hit_water"), Sound.heard)
	map.set_ter(area + Vector2i(0, 1), "t_pavement")
	Sound.heard.clear()
	map.set_ter(s.cell(), "t_pavement")
	Sfx.footstep(s)
	check("footsteps: plmove by terrain (walk_tarmac on pavement)", heard("plmove|walk_tarmac") or heard("plmove|t_pavement"), Sound.heard)
	Sound.heard.clear()
	# a tree felled
	var tc: Vector2i = area + Vector2i(-20, -5)
	map.set_ter(tc, "t_tree")
	w.finish_designation({"idx": map.idx(tc), "cell": tc, "kind": "chop"})
	check("a tree coming down: misc timber", heard("misc|timber"), Sound.heard)
	Sound.heard.clear()
	# a trap
	var tm = w.spawn_monster("mon_zombie", area + Vector2i(-15, 5), true)
	w.traps[map.idx(area + Vector2i(-15, 5))] = {"id": "tr_beartrap", "item": "beartrap"}
	Devices.trigger(w, tm, area + Vector2i(-15, 5))
	check("a bear trap snapping: trap bear_trap", heard("trap|bear_trap"), Sound.heard)
	t26.kill_all(w)
	Sound.heard.clear()
	# a horn by how loud it is
	var hc = t26.ready_car(w, "car", area + Vector2i(0, 0), 0.0, null)
	VSys.honk(hc)
	check("a car horn: vehicle horn_loud / horn_medium / horn_low by the horn", heard("vehicle|horn_"), Sound.heard)
	# a flat battery
	Sound.heard.clear()
	for p in hc.parts:
		if V.battery_kj(p.id) > 0.0:
			p.fuel = 0.0
	VSys.start_engine(hc)
	check("a flat battery: the starter clicks (vehicle engine_*_click_fail)", heard("vehicle|engine_single_click_fail") or heard("vehicle|engine_multi_click_fail"), Sound.heard)
	w.remove_vehicle(hc)
	# lighting a fire
	Sound.heard.clear()
	Sfx.ignite(Vector2.ZERO)
	check("lighting a fire: fire ignition", heard("fire|ignition"))
	# a monster's shriek
	Sound.heard.clear()
	var shr = w.spawn_monster("mon_zombie", area + Vector2i(5, 5), true)
	Sfx.monster_special(shr, "SHRIEK")
	check("a shrieker: shout shriek", heard("shout|shriek"))
	t26.kill_all(w)
	# the soundscape: danger themes with a crowd about
	Sound.heard.clear()
	for i in 12:
		w.spawn_monster("mon_zombie", map.cell_at(Sfx.listener()) + Vector2i(i % 4 - 2, i / 4 + 2), true)
	Sfx.soundscape(w, false)
	check("ten or more hostiles about: the danger_medium theme (CBN do_danger_music)", heard("layer:danger_medium"), Sound.heard)
	t26.kill_all(w)
	Sfx.soundscape(w, true)
	check("indoors: environment indoors", heard("layer:environment|indoors"), Sound.heard)
	Sound.heard.clear()
	Game.alert("horde", "test")
	check("the game's own events: outpost6 alert_<kind>", heard("outpost6|alert_horde"))
	Sound.recording = false

	finish()
