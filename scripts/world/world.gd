## The base: owns the map, actors, jobs, orders and events, runs the
## simulation (real time, pause, speeds) and handles map input.
extends Node2D

const Sfx = preload("res://scripts/core/sfx.gd")

const Zones = preload("res://scripts/game/zones.gd")
const VehiclePaint = preload("res://scripts/vehicles/paint.gd")
const PixelFilter = preload("res://scripts/core/pixel_filter.gd")
const Difficulty = preload("res://scripts/core/difficulty.gd")
const Prof = preload("res://scripts/core/prof.gd")
const MapExtras = preload("res://scripts/game/map_extras.gd")
const MapData = preload("res://scripts/world/map_data.gd")
const Mapgen = preload("res://scripts/world/mapgen.gd")
const MapRenderer = preload("res://scripts/world/map_renderer.gd")
const Overlay = preload("res://scripts/world/overlay.gd")
const Effects = preload("res://scripts/world/effects.gd")
const Survivor = preload("res://scripts/actors/survivor.gd")
const Monster = preload("res://scripts/actors/monster.gd")
const Jobs = preload("res://scripts/game/jobs.gd")
const Construction = preload("res://scripts/game/construction.gd")
const Horde = preload("res://scripts/game/horde.gd")
const ItemGroups = preload("res://scripts/core/itemgroups.gd")
const Units = preload("res://scripts/core/units.gd")
const Env = preload("res://scripts/world/env.gd")
const VSys = preload("res://scripts/vehicles/vehicle_systems.gd")
const Exploration = preload("res://scripts/game/exploration.gd")
const WildMap = preload("res://scripts/world/wild_map.gd")
const Butchery = preload("res://scripts/game/butchery.gd")
const Grid = preload("res://scripts/game/grid.gd")
const Power = preload("res://scripts/game/power.gd")
const UseActions = preload("res://scripts/game/use_actions.gd")
var _use_t := 0.0
const Fields = preload("res://scripts/world/fields.gd")
const Lighting = preload("res://scripts/world/lighting.gd")
const Fire = preload("res://scripts/game/fire.gd")
const Supplies = preload("res://scripts/game/supplies.gd")
const MonsterSpecials = preload("res://scripts/game/monster_specials.gd")
const Devices = preload("res://scripts/game/devices.gd")
const ExpMap = preload("res://scripts/world/expedition_map.gd")
const Events = preload("res://scripts/game/events.gd")
const Needs = preload("res://scripts/game/needs.gd")
const Throwing = preload("res://scripts/game/throwing.gd")
const Fog = preload("res://scripts/world/fog.gd")
const TileActions = preload("res://scripts/game/tile_actions.gd")
const Locations = preload("res://scripts/game/locations.gd")
const Spawns = preload("res://scripts/game/spawns.gd")
const NpcAi = preload("res://scripts/game/npc_ai.gd")
const SnowLayer = preload("res://scripts/world/snow_layer.gd")
const WeatherLayer = preload("res://scripts/world/weather_layer.gd")
const Farming = preload("res://scripts/game/farming.gd")
const Vehicle = preload("res://scripts/vehicles/vehicle.gd")
const VParts = preload("res://scripts/vehicles/vehicles.gd")
var snow_layer
var weather_layer

signal selection_changed

var map
var rng := RandomNumberGenerator.new()
var renderer
var ground_overlay
var top_overlay
var effects
var _season_seen := ""
var fog = null           # raids only: line of sight and map memory
var throws: Array = []   # things in the air, and grenades about to go off
var actors_node: Node2D
var camera: Camera2D
var daylight: CanvasModulate
var survivors: Array = []
var monsters: Array = []
var corpses: Array = []
var animals: Array = []      # the monsters that are animals (also in `monsters`)
var jobs
var needs
var env
var bed_owner := {}       # cell idx -> survivor
var water_cells: Array = []
var _env_t := 0.0
var _amb_t := 0.0
var horde
var blueprints: Array = []
var designations := {}      # cell idx -> {idx, cell, kind, worker}
var batches: Array = []
var defense_points: Array = []
var door_timers := {}
var veh_door_timers := {}   # tile -> [vehicle, mount, seconds]: vehicle doors opened walking in close again
var benches: Array = []
var base_rect := Rect2i()
var base_center := Vector2i.ZERO
var horde_active := false      # combat-task survivors man their posts
var emergency := false         # everyone (even sleepers) to combat until switched off
var show_zones := true
var show_orders := true   # (order marks on the map: designations, defence posts, restricted tiles)
var _threat_t := 0.0
var selected = null
var tool := {"mode": "select"}
var drag_start := Vector2i(-1, -1)
var dragging := false
var hud = null
var _daylight_t := 0.0
var _plan_cache := {}
var _last_click_t := 0
var _pan_drag := false
var mode := "base"           # "base" or "expedition"
var expl                      # Exploration state (base world only)
var events                    # joiner events (base world only)
var fields = null              # Fields: acid, bile, blood, smoke, fire
var lighting = null            # Lighting: light map and darkness
var grid = null                # Grid: the map's power grid (CBN electric grid)
var traps := {}                # idx -> {id: CBN trap id, item: item that sets it}
var known_recipes := {}        # recipes memorized from books
var hearths := {}              # idx -> true: keep this fire burning (haulers fuel it)
var reserved_hearth := {}      # idx -> survivor tending it now
var close_gates_in_horde := false   # order removed (kept for old saves)
var hostiles: Array = []      # people against you: turncoats, bandits
var allies: Array = []        # monsters on your side: deployed manhacks and turrets
var neutrals: Array = []      # strangers met on raids (NpcAi)
var vehicles: Array = []      # Vehicle nodes on this map (ground floor)
var hold_fire := false        # team order: guns (and turrets) stay quiet
var parking := {}             # vehicle parking zone: tile index -> true
var plots := {}               # farm plots: idx -> {idx, cell, seed, worker, cooldown} (Farming)
var plants := {}              # growing crops: idx -> {seed, grown (h), need (h), cell, planted}
var regrow := {}              # picked wild plants: idx -> Game.time picked
var regrow_scanned := false
var plants_ripe_note := 0
var plants_ripe_t := -1e9
var zones: Array = []         # sorting zones: {name, cells: {idx: true}, category, filter, color}
var trap_zones: Array = []    # trap zones (Zones): {id, name, cells, color, item}
var farm_zones: Array = []    # farm zones: {id, name, cells, color, seed}
var parking_zones: Array = [] # parking zones: {id, name, cells, color, auto_repair, auto_deconstruct}
var zone_uid := 0
var _zones_t := 0.0
var site := {}                # expedition: {loc, start, attention (raid noise), waves, cleared}
var zoom_levels := [0.75, 1.0, 1.5, 2.0, 3.0, 4.0]
var view_z := 0               # the floor on screen
var _lead = null              # whose floor the view went to last
var _lead_z := 0
var zoom_i := 2   # (old saves: an index into zoom_levels)
var zoom_f := 1.5  # the camera's zoom: 4 at most, out as far as the whole floor fits the screen
const ZOOM_MAX := 4.0


## The next zoom in (+1) or out (-1): 25% at a time, or whole steps
## (1/3, 1/2, 1, 2, 3, 4) with pixel-perfect zoom on.
func _zoom_step(d: int) -> float:
	if not Settings.pixel_zoom:
		return zoom_f * (1.25 if d > 0 else 1.0 / 1.25)
	var steps := [1.0 / 4.0, 1.0 / 3.0, 0.5, 1.0, 2.0, 3.0, 4.0]
	if d > 0:
		for z in steps:
			if z > zoom_f + 0.01:
				return z
		return steps[-1]
	for i in range(steps.size() - 1, -1, -1):
		if steps[i] < zoom_f - 0.01:
			return maxf(steps[i], min_zoom())
	return steps[0]


## Zoom, kept between ZOOM_MAX and min_zoom().
func set_zoom(z: float) -> void:
	zoom_f = clampf(PixelFilter.snap_zoom(z), min_zoom(), ZOOM_MAX)
	if camera != null:
		camera.zoom = Vector2.ONE * zoom_f


## As far out as the view goes: the whole floor on screen (or 0.75, the old
## limit, on a map smaller than the screen).
func min_zoom() -> float:
	if map == null:
		return 0.75
	var vp: Vector2 = get_viewport_rect().size
	var wpx: float = float(map.lw if map.has_levels() else map.w) * map.T
	var hpx: float = float(map.lh if map.has_levels() else map.h) * map.T
	if wpx <= 0.0 or hpx <= 0.0:
		return 0.75
	return minf(0.75, minf(vp.x / wpx, vp.y / hpx))


func build(cfg: Dictionary) -> void:
	Game.world = self
	Game.reset()
	rng.seed = int(cfg.get("seed", Time.get_ticks_usec()))
	map = MapData.new()
	# (a custom base and its size, from the difficulty settings)
	var bp: Dictionary = Mapgen.base_plan(rng)
	var size: Vector2i = bp.size
	map.setup(size.x, size.y, Content.tileset.T, int(bp.zmin), int(bp.zmax))
	var info := Mapgen.generate_base(map, rng, bp)
	if bp.has("plan"):
		Game.dlog("game", "Custom base: %s (%s), map %dx%d, floors %d..%d" % [str(bp.get("name", "")), str(Difficulty.rule("outpost")), size.x, size.y, int(bp.zmin), int(bp.zmax)])
	base_rect = info.rect
	base_center = info.spawn
	_setup_nodes()
	horde = Horde.new(self)
	expl = Exploration.new(self)
	events = Events.new(self)
	grid = Grid.new(self)
	# survivors
	var spawn: Vector2i = base_center
	var k := 0
	for sd in cfg.get("survivors", []):
		var c: Vector2i = map.nearest_passable(spawn + Vector2i(k % 3 - 1, k / 3))
		var s := Survivor.new()
		s.setup(self, sd, map.center(c))
		actors_node.add_child(s)
		list_survivor(s)
		k += 1
	_place_boulders()
	if not info.get("vehicles", []).is_empty():
		_place_site_vehicles(info)   # (a custom base's own: its garage, its lot)
	# something to start with on wheels (a shopping cart, by default)
	var sv := str(VParts.cfg().get("start_vehicle", ""))
	if sv != "" and Content.vehicle_protos.has(sv):
		var d := {"name": VParts.proto_name(sv), "proto": sv, "uid": rng.randi(), "parts": [], "pos": [0, 0], "facing": 0.0}
		for e in VParts.proto_parts(sv):
			d.parts.append({"id": e.id, "mount": e.mount, "hp": VParts.durability(e.id), "items": [], "fuel": 0.0, "fuel_id": "", "open": false})
		park_vehicle_near(d, spawn + Vector2i(3, 2), 0.0)
	_update_daylight()
	if lighting != null:
		lighting.update_now()
	# (the walkable areas and the stairs' graph now, while it's
	# loading, not when the first zombie looks for a way in: 75 ms)
	map.prewarm_paths()
	Game.survivors_changed.emit()


## A few boulders in the woods just outside the fence, to mine for rock.
func _place_boulders() -> void:
	var kinds: Array = Content.scenario().get("boulders", ["f_boulder_large", "f_boulder_medium", "f_boulder_small", "f_boulder_small"])
	var inner := base_rect.grow(2)
	var outer := base_rect.grow(12)
	for fid in kinds:
		if Content.fidx(str(fid)) < 0:
			continue
		for attempt in 200:
			var c := Vector2i(rng.randi_range(outer.position.x, outer.end.x - 1), rng.randi_range(outer.position.y, outer.end.y - 1))
			if inner.has_point(c) or not map.in_bounds(c) or not map.passable_z(c) or map.has_furn(c) or map.ti(c).flags.has("TREE"):
				continue
			map.set_furn(c, str(fid))
			break


func _setup_nodes() -> void:
	renderer = MapRenderer.new()
	add_child(renderer)
	renderer.setup(map)
	snow_layer = SnowLayer.new()
	snow_layer.setup(self)
	add_child(snow_layer)
	weather_layer = WeatherLayer.new()
	weather_layer.setup(self)
	add_child(weather_layer)
	ground_overlay = Overlay.new()
	ground_overlay.world = self
	ground_overlay.z_index = 5
	add_child(ground_overlay)
	fields = Fields.new()
	fields.setup(self)
	add_child(fields)
	actors_node = Node2D.new()
	add_child(actors_node)
	effects = Effects.new()
	effects.z_index = 3000
	add_child(effects)
	lighting = Lighting.new()
	lighting.setup(self)
	add_child(lighting)
	lighting.visible = not see_all()
	top_overlay = Overlay.new()
	top_overlay.world = self
	top_overlay.layer = "top"
	top_overlay.z_index = 3500
	add_child(top_overlay)
	daylight = CanvasModulate.new()
	add_child(daylight)
	camera = Camera2D.new()
	add_child(camera)
	# how tiles are scaled (Settings → Display), and what's added later
	PixelFilter.apply(self)
	get_tree().node_added.connect(func(n):
		if Settings.pixel_filter == "smooth" and is_ancestor_of(n):
			PixelFilter.set_on(n, "smooth"))
	camera.position = map.center(base_center)
	camera.zoom = Vector2.ONE * zoom_f
	_set_camera_limits()
	jobs = Jobs.Manager.new(self)
	needs = Jobs.NeedsManager.new(self)
	env = Env.new()
	env.update()
	map.cell_changed.connect(func(_c): _plan_cache.clear())
	map.spilled.connect(func(c, id, n):
		if mode == "base" and base_rect.has_point(c):
			Game.note("other", tr("%s spilled: no container to hold it.") % Content.item_name(id, n), Color(0.8, 0.75, 0.5), c))
	_rebuild_benches()


## Monsters don't stack: each is pushed off those in its own and the
## neighbouring cells (a grid by cell, so big crowds stay cheap).
var _sep_acc := 0.0


func _separate_monsters(dt: float) -> void:
	# (only when something's walking, and by tile number: a raid
	# map's hundreds of sleepers were put in a grid 20 times a second)
	var movers: Array = []
	for m in monsters:
		if m.moving and m.alive and not m.is_climbing():
			movers.append(m)
	if movers.is_empty():
		return
	var W: int = map.w
	var grid_ := {}
	for m in monsters:
		if not m.alive:
			continue
		var c: Vector2i = m.cell()
		var k: int = c.y * W + c.x
		var g = grid_.get(k)
		if g != null:
			g.append(m)
		else:
			grid_[k] = [m]
	var near: Array = []
	for m in movers:
		var c: Vector2i = m.cell()
		near.clear()
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				var g = grid_.get((c.y + dy) * W + c.x + dx)
				if g != null:
					near.append_array(g)
		if near.size() > 1:
			m.separate(near, dt)


## A monster on your side (a deployed manhack, a turret): it fights
## monsters and bandits, they fight it.
func spawn_ally(id: String, c: Vector2i, from_item: String = ""):
	var m := Monster.new()
	m.setup(self, id, map.center(c))
	m.friendly = true
	m.from_item = from_item
	actors_node.add_child(m)
	allies.append(m)
	return m


func spawn_monster(id: String, c: Vector2i, in_horde: bool):
	var m := Monster.new()
	m.setup(self, id, map.center(c))
	m.horde = in_horde
	actors_node.add_child(m)
	monsters.append(m)
	if m.animal:
		animals.append(m)
	return m


# ---------------------------------------------------------- simulation

func _physics_process(delta: float) -> void:
	if map == null:
		return
	var spd := Game.effective_speed()
	_sort_floors()
	if cutscene != null:
		spd = 0
	else:
		_camera_tick(delta)
	_amb_t -= delta
	if _amb_t <= 0.0:
		_amb_t = 0.4
		_ambient_sound()
	var anim_dt := delta if spd > 0 or cutscene != null else 0.0
	for a in survivors:
		a.anim_tick(anim_dt)
	for a in monsters:
		a.anim_tick(anim_dt)
	for a in hostiles:
		a.anim_tick(anim_dt)
	for a in neutrals:
		a.anim_tick(anim_dt)
	for a in corpses:
		if is_instance_valid(a):
			a.anim_tick(anim_dt)
	if spd == 0:
		return
	# at most 4 sub-steps per frame; at 8x each step covers twice the time
	var steps: int = min(spd, 4)
	var sdt := delta * spd / steps
	var _t0 := Time.get_ticks_usec()
	for i in steps:
		_tick(sdt)
	tick_count += steps
	tick_usec += Time.get_ticks_usec() - _t0


var sim_t := 0.0         # simulated seconds (real-time pace; Game.time runs clock_scale faster)
var tick_count := 0      # world ticks so far, and the time they took (debug FPS/TPS)
var tick_usec := 0
## Usec spent per part of the tick (the profiler's store, shared
## with the in-game profiler, prof.gd)
var prof: Dictionary:
	get:
		return Prof.table()
var prof_on: bool:
	get:
		return Prof.on
	set(v):
		Prof.on = v


func _p(k: String, t0: int) -> int:
	return Prof.add(k, t0)


func _tick(dt: float) -> void:
	Game.time += dt * Game.clock_scale
	sim_t += dt
	var t0 := Time.get_ticks_usec() if prof_on else 0
	fields.tick(dt)
	if prof_on: t0 = _p("fields", t0)
	lighting.tick(dt)
	if prof_on: t0 = _p("lighting", t0)
	if fog != null:
		fog.tick(dt)
	if prof_on: t0 = _p("fog", t0)
	for s in survivors.duplicate():
		s.tick(dt)
	if prof_on: t0 = _p("survivors", t0)
	for h in hostiles.duplicate():
		if h.npc_kind == "bandit":
			NpcAi.bandit_tick(h, dt)
		else:
			h.hostile_tick(dt)
	for n in neutrals.duplicate():
		NpcAi.neutral_tick(n, dt)
	if prof_on: t0 = _p("npcs", t0)
	for vh in vehicles.duplicate():
		vh.tick(dt)
	# the roof off the moment anyone's in a vehicle, back on once they've left
	# (parked vehicles only tick every few seconds)
	for s in survivors:
		if s.alive:
			var rv = map.veh_cells.get(map.idx(s.cell())) if map.in_bounds(s.cell()) else null
			if rv != null and rv.roofed_view:
				VSys.roof_check(rv)
	for vh in vehicles:
		if not vh.roofed_view:
			VSys.roof_check(vh)
	if prof_on: t0 = _p("vehicles", t0)
	for m in monsters.duplicate():
		m.tick(dt)
	for m in allies.duplicate():
		m.tick(dt)
	if prof_on: t0 = _p("monsters", t0)
	# 20 times a second is plenty for crowding
	_sep_acc += dt
	if _sep_acc >= 0.05:
		_separate_monsters(_sep_acc)
		_sep_acc = 0.0
	if prof_on: t0 = _p("separate", t0)
	for s in survivors:
		# people walking somewhere slip past each other (doorways, windows,
		# one-tile gaps); only those standing still make room
		if not s.controlled and not s.moving:
			s.separate(survivors, dt)
	for c in corpses.duplicate():
		c.corpse_t -= dt
		if c.corpse_t <= 0.0:
			remove_corpse(c)
	if prof_on: t0 = _p("corpses", t0)
	_doors_tick(dt)
	if prof_on: t0 = _p("doors", t0)
	if env != null and env.season() != _season_seen:
		if _season_seen != "" and mode == "base":
			var what: String = {"spring": tr("Spring has arrived. The snow is melting and plants begin to grow."), "summer": tr("Summer has arrived."),
				"autumn": tr("Autumn has arrived. The nights grow colder and the trees bear fruit."), "winter": tr("Winter has arrived. Plants no longer grow.")}.get(env.season(), "A new season.")
			Game.note("other", what, Color(0.7, 0.9, 0.7))
		_season_seen = env.season()
		# (the tileset's look for the season: autumn leaves, bare winter trees)
		if Content.tileset.set_season(_season_seen) and renderer != null:
			renderer.redraw_all()
	_env_t -= dt
	if _env_t <= 0.0:
		_env_t = 2.0
		env.update()
		if snow_layer != null:
			snow_layer.refresh()
	if prof_on: t0 = _p("weather", t0)
	if not throws.is_empty():
		Throwing.tick(self, dt)
	for bp in blueprints:
		if bp.cooldown > 0.0:
			bp.cooldown -= dt
	for p in plots.values():
		if p.cooldown > 0.0:
			p.cooldown -= dt
	_age_t -= dt * Game.clock_scale
	if _age_t <= 0.0:
		_age_t += 3600.0
		Supplies.age_all(self, 1.0)
		if prof_on: t0 = _p("h.rot", t0)
		Supplies.brew_tick(self, 1.0)
		if prof_on: t0 = _p("h.brew", t0)
		Supplies.collect_rain(self, 1.0)
		if prof_on: t0 = _p("h.rain", t0)
		Farming.hourly(self, 1.0)
		if prof_on: t0 = _p("h.crops", t0)
	if prof_on: t0 = _p(tr("hourly (rot, rain, crops)"), t0)
	if grid != null:
		grid.tick()
	if prof_on: t0 = _p(tr("power grid"), t0)
	# zones' upkeep: used-up traps set again, plots, auto repair and teardown
	if mode == "base":
		_zones_t += dt * Game.clock_scale
		if _zones_t >= 30.0:
			_zones_t = 0.0
			Zones.tick(self)
	if prof_on: t0 = _p("zones", t0)
	# things switched on (flashlights, power armour, music players) draw their power
	_use_t += dt * Game.clock_scale
	if _use_t >= 60.0:
		UseActions.tick(self, _use_t)
		_use_t = 0.0
	if prof_on: t0 = _p("devices", t0)
	if mode == "expedition":
		_site_tick(dt)
		if prof_on: t0 = _p(tr("raid site"), t0)
		return
	horde.tick(dt)
	expl.tick()
	events.tick()
	if prof_on: t0 = _p(tr("horde, trips, events"), t0)
	_supply_t -= dt * Game.clock_scale
	if _supply_t <= 0.0 and mode == "base":
		_supply_t = 3.0 * 3600.0
		_check_supplies()
	if prof_on: t0 = _p(tr("supplies check"), t0)
	_threat_t -= dt
	if _threat_t <= 0.0 and horde.active:
		_threat_t = 1.0
		var near := false
		var r: float = (max(base_rect.size.x, base_rect.size.y) * 0.5 + 18.0) * map.T
		for m in horde.members:
			if is_instance_valid(m) and m.alive and m.position.distance_to(map.center(base_center)) < r:
				near = true
				break
		if near != horde_active:
			set_horde_active(near)
	_daylight_t -= dt
	if _daylight_t <= 0.0:
		_daylight_t = 3.0
		_update_daylight()
	if prof_on: t0 = _p(tr("daylight"), t0)


func set_horde_active(v: bool) -> void:
	horde_active = v
	if v:
		_assign_defense_posts()
	else:
		for s in survivors:
			s.defense_cell = Vector2i(-1, -1)


var _supply_t := 600.0
var _age_t := 3600.0
var _supply_warned := -1e9


## Warns (and may pause) when food or water will run out within a day.
func _check_supplies() -> void:
	if Game.time - _supply_warned < 24.0 * 3600.0 or survivors.is_empty():
		return
	var f: Dictionary = load("res://scripts/ui/storage_menu.gd").supply_forecast(self)
	var low: PackedStringArray = []
	if f.food_days < 1.0:
		low.append(tr("food (%.1f days)") % f.food_days)
	if not f.pump and f.water_days < 1.0:
		low.append(tr("water (%.1f days)") % f.water_days)
	if low.size() > 0:
		_supply_warned = Game.time
		Game.alert("supplies", tr("Supplies are running low: %s.") % ", ".join(low), Color(1, 0.75, 0.35))


## Emergency: wake everyone and send all survivors to fight.
func set_emergency(v: bool) -> void:
	if emergency == v:
		return
	emergency = v
	if v:
		for s in survivors:
			if s.controlled:
				continue
			if s.sleeping or (s.job != null and s.job.kind != "order"):
				s._cancel_job()
				s.sleeping = false
		_assign_defense_posts()
		Game.note("combat", tr("Emergency! All survivors take up arms."), Color(1, 0.45, 0.35))
		if Game.speed > 1:
			Game.set_speed(1)
	else:
		if horde_active:
			_assign_defense_posts()
		else:
			for s in survivors:
				s.defense_cell = Vector2i(-1, -1)
		# (not all looking for work the same tick: with a dozen, that would be a lag spike)
		for s in survivors:
			if s.job == null:
				s.job_think = randf_range(0.2, 2.0)
		Game.note("combat", tr("Emergency over. Survivors return to work."), Color(0.6, 1.0, 0.6))
	Game.speed_changed.emit()


func _assign_defense_posts() -> void:
	var free: Array = defense_points.duplicate()
	for s in survivors:
		s.defense_cell = Vector2i(-1, -1)
		if (s.priorities.get("combat", 0) <= 0 and not emergency) or free.is_empty():
			continue
		var best := 0
		var bd := INF
		for i in free.size():
			var d := Vector2(free[i] - s.cell()).length()
			if d < bd:
				bd = d
				best = i
		s.defense_cell = free[best]
		free.remove_at(best)


func _update_daylight() -> void:
	# darkness itself comes from the light map (lighting.gd); this is only a tint
	var h := Game.hour_of_day()
	var light := 1.0
	if h < 5.0 or h >= 21.0:
		light = 0.8
	elif h < 7.0:
		light = lerp(0.8, 1.0, (h - 5.0) / 2.0)
	elif h >= 19.0:
		light = lerp(1.0, 0.8, (h - 19.0) / 2.0)
	light = lerp(light, 1.0, Settings.night_brightness)
	daylight.color = Color(light * 0.97, light * 0.97, min(1.0, light * 1.08), 1.0)


func _doors_tick(dt: float) -> void:
	for i in veh_door_timers.keys():
		var e: Array = veh_door_timers[i]
		e[2] = float(e[2]) - dt
		if float(e[2]) > 0.0:
			continue
		var vh = e[0]
		if not is_instance_valid(vh) or not vh in vehicles:
			veh_door_timers.erase(i)
			continue
		var mc: Vector2i = vh.mount_cell(e[1])
		if actor_on(mc):
			e[2] = 0.5
			continue
		veh_door_timers.erase(i)
		vh.set_doors(e[1], false)
	for i in door_timers.keys():
		door_timers[i] -= dt
		if door_timers[i] <= 0.0:
			var c: Vector2i = map.cell_of_idx(i)
			if actor_on(c):
				door_timers[i] = 0.5
				continue
			door_timers.erase(i)
			if map.is_open_door(c):
				Sound.play("close_door", map.ter_id(c), map.center(c), 80.0, 100)
				map.set_ter(c, map.ti(c).close)


## Survivors open doors by walking into them; auto-opened doors close again.
func open_door(c: Vector2i, auto: bool = true) -> void:
	if map.is_veh_door(c) or (auto and veh_door_timers.has(map.idx(c))):
		var vh = map.veh_cells.get(map.idx(c))
		var m = vh.mount_at_cell(c) if vh != null else null
		if m != null and absf(vh.v) < 1.0:
			vh.set_doors(m, true)
			if auto:
				veh_door_timers[map.idx(c)] = [vh, m, float(Content.balance().get("door_close_delay", 1.2)) + 0.8]
		return
	if not map.is_door(c):
		if auto and door_timers.has(map.idx(c)):
			door_timers[map.idx(c)] = float(Content.balance().get("door_close_delay", 1.2))
		return
	Sound.play("open_door", map.ter_id(c), map.center(c), 80.0, 100)
	map.set_ter(c, map.ti(c).open)
	if auto:
		door_timers[map.idx(c)] = float(Content.balance().get("door_close_delay", 1.2))


func actor_on(c: Vector2i) -> bool:
	for a in survivors:
		if a.alive and a.cell() == c:
			return true
	for a in monsters:
		if a.alive and a.cell() == c:
			return true
	return false


func all_actors() -> Array:
	return survivors + monsters + hostiles + neutrals + allies if not allies.is_empty() else survivors + monsters + hostiles + neutrals


## Things survivors fight: monsters and turncoats.
## Who the survivors fight: the dead and the rest, bandits, and animals that
## are attacking (a grazing deer or a hare isn't a threat). Worked out once
## a tick.
var _enemies: Array = []
var _enemies_t := -1.0


var _enemies_n := -1


func enemies() -> Array:
	var n: int = monsters.size() * 1000 + hostiles.size()
	if _enemies_t != sim_t or _enemies_n != n:
		_enemies_t = sim_t
		_enemies_n = n
		_enemies = monsters if animals.is_empty() else monsters.filter(func(m): return m.is_threat())
		if hostiles.size() > 0:
			_enemies = _enemies + hostiles
	return _enemies


## Everything that can be hunted or fought (aggressive survivors).
func enemies_and_game() -> Array:
	return monsters + hostiles if hostiles.size() > 0 else monsters


## The nearest spot on the map edge (wild animals leave that way).
func map_edge_cell(c: Vector2i) -> Vector2i:
	var lc: Vector2i = map.local(c) if map.has_levels() else c
	var W: int = map.lw if map.has_levels() else map.w
	var H: int = map.lh if map.has_levels() else map.h
	var opts := [Vector2i(0, lc.y), Vector2i(W - 1, lc.y), Vector2i(lc.x, 0), Vector2i(lc.x, H - 1)]
	opts.sort_custom(func(a, b): return Vector2(a - lc).length() < Vector2(b - lc).length())
	var e: Vector2i = opts[0]
	var g: Vector2i = map.at(e, 0) if map.has_levels() else e
	return map.nearest_passable(g)


## A wild animal walked off the map: gone.
func animal_left(m) -> void:
	monsters.erase(m)
	animals.erase(m)
	m.queue_free()


func nearest_monster(pos: Vector2, range_px: float, from_cell: Vector2i, game := false):
	# (a turret on a vehicle sees over its own armour)
	map.sight_from_veh = map.veh_cells.get(map.idx(from_cell)) if not map.veh_cells.is_empty() and map.in_bounds(from_cell) else null
	var r = _nearest_monster(pos, range_px, from_cell, game)
	map.sight_from_veh = null
	return r


func _nearest_monster(pos: Vector2, range_px: float, from_cell: Vector2i, game := false):
	var best = null
	var bd := range_px
	for m in (enemies_and_game() if game else enemies()):
		if m.get("friendly") == true:
			continue
		if not m.alive:
			continue
		var d := pos.distance_to(m.position)
		if d >= bd:
			continue   # (the cheap test first - most are far off)
		# in the dark, a monster further than 4 tiles is only seen if it stands in some light
		if d > map.T * 4.0 and light_at(m.cell()) < Lighting.DIM:
			continue
		# on a raid, only what the party can see, or hear close by (4 tiles, like
		# the zombies' own close sense)
		if fog != null and d > map.T * Fog.HEAR and not fog.sees(m.cell()):
			continue
		if d < bd and (d < map.T * 1.5 or map.los(from_cell, m.cell())):
			bd = d
			best = m
	if best == null and map.has_levels():
		best = monster_below(pos, range_px, from_cell)
	return best


## The nearest enemy on a floor below that can be seen (and shot) straight
## down through open air from here.
func monster_below(pos: Vector2, range_px: float, from_cell: Vector2i):
	var z: int = map.level_of(from_cell)
	var best = null
	var bd := range_px
	var my_l: Vector2i = map.local(from_cell)
	var rt: float = range_px / map.T + 1.0
	for m in enemies():
		if not m.alive:
			continue
		var mc: Vector2i = m.cell()
		if map.level_of(mc) >= z:
			continue
		# (out of range on the floor plan: no need to look)
		var lv: Vector2i = map.local(mc) - my_l
		if absf(lv.x) > rt or absf(lv.y) > rt:
			continue
		if not seen_from_above(m, z):
			continue
		var vp := view_pos(m, z)
		var d := pos.distance_to(vp)
		if d > map.T * 4.0 and light_at(m.cell()) < Lighting.DIM:
			continue
		if fog != null and not fog.sees(map.cell_at(vp)):
			continue
		if d < bd and map.los(from_cell, map.cell_at(vp)):
			bd = d
			best = m
	return best


func monster_in_arc(pos: Vector2, angle: float, range_px: float, half: float):
	var best = null
	var bd := range_px
	for m in enemies():
		if not m.alive:
			continue
		var v: Vector2 = m.position - pos
		var d := v.length()
		if d < bd and abs(angle_difference(angle, v.angle())) < half:
			bd = d
			best = m
	return best


## The melee reach (tiles) a blow from a to b needs. On one floor it's the
## distance; one floor apart (the lower one out in the open, so seen from
## above: a roof edge, a balcony) reach counts half, measured from the edge
## of the attacker's tile. INF when it can't be done at all.
func melee_need(a, b) -> float:
	if not map.has_levels():
		return a.position.distance_to(b.position) / map.T
	var az: int = level_of(a)
	var bz: int = level_of(b)
	if az == bz:
		return a.position.distance_to(b.position) / map.T
	if abs(az - bz) != 1:
		return INF
	var low = a if az < bz else b
	if not seen_from_above(low, max(az, bz)):
		return INF
	var d: float = a.position.distance_to(view_pos(b, az)) / map.T
	return max(0.0, (d - 0.55) * 2.0)


## The enemy a survivor's swing at `angle` would hit: on their floor, or one
## floor up or down within half reach.
func melee_target(s, angle: float, reach: float, half: float):
	var best = monster_in_arc(s.position, angle, (reach + 0.3) * map.T, half)
	if best != null or not map.has_levels():
		return best
	var z: int = level_of(s)
	var bd := INF
	for m in enemies():
		if not m.alive or abs(level_of(m) - z) != 1:
			continue
		var need: float = melee_need(s, m)
		if need > reach + 0.3 or need >= bd:
			continue
		var v: Vector2 = view_pos(m, z) - s.position
		if v.length() < map.T * 0.3 or abs(angle_difference(angle, v.angle())) < half:
			bd = need
			best = m
	return best


## Damage to an obstacle from an explosion or the like (bash data).
func bash_tile(c: Vector2i, power: float, raw: bool = false) -> void:
	var b = map.bash_info_raw(c) if raw else map.bash_info(c)
	if b == null:
		return
	if b.has("veh"):
		var vh = b.veh
		var m = vh.mount_at_cell(c)
		if m != null:
			vh.damage_mount(m, power)
		return
	var bash: Dictionary = b.info.bash
	if power <= float(bash.get("str_min", 10)):
		return
	var i: int = map.idx(c)
	if not map.bash_hp.has(i):
		map.bash_hp[i] = float(bash.get("str_max", 50))
	map.bash_hp[i] -= power
	if map.bash_hp[i] <= 0.0:
		Construction.bash_result(self, c, rng)
	map.cell_changed.emit(c)


## The nearest tile holding a free (unreserved, unrestricted) stack of `id`.
## Fog of war (raids only).
## Debug: see everything (no fog of war, nothing out of sight, no darkness).
static func see_all() -> bool:
	return Settings.debug_mode and Settings.debug_reveal


func set_see_all(on: bool) -> void:
	Settings.debug_reveal = on
	if fog != null:
		fog.reveal_all = see_all() or "--nofog" in OS.get_cmdline_user_args()
		fog.update_now()
	lighting.visible = not see_all()


func start_fog(seen = null) -> void:
	if fog != null:
		fog.queue_free()
	fog = Fog.new()
	add_child(fog)
	if see_all() or "--nofog" in OS.get_cmdline_user_args():
		fog.reveal_all = true
	fog.setup(self)
	if seen != null and (seen is PackedByteArray or seen is Array) and seen.size() == fog.seen.size():
		fog.load_seen(seen)


## Can the party see this tile (always true at the base)?
func can_see(c: Vector2i) -> bool:
	return fog == null or fog.sees(c)


## Has the party seen this tile (always true at the base)?
func has_seen(c: Vector2i) -> bool:
	return fog == null or fog.is_seen(c)


## Cancels the blueprint or marked order on a tile.
func cancel_order_at(c: Vector2i) -> void:
	var bp = blueprint_at(c)
	if bp != null:
		cancel_blueprint(bp)
		Game.note("other", tr("Blueprint cancelled."), Color(0.8, 0.8, 0.75))
	if designations.has(map.idx(c)):
		var d: Dictionary = designations[map.idx(c)]
		if d.get("worker") != null and is_instance_valid(d.worker) and d.worker.job != null and d.worker.job.get("d") == d:
			d.worker._cancel_job()
		designations.erase(map.idx(c))
		Game.note("other", tr("Order cancelled."), Color(0.8, 0.8, 0.75))


func nearest_free_item(id: String, from: Vector2i) -> Vector2i:
	var best := Vector2i(-1, -1)
	var bd := INF
	for i in map.items:
		if map.restricted.has(i):
			continue
		var c: Vector2i = map.cell_of_idx(i)
		if map.free_at(c, id) <= 0 or Devices.sealed(map, c) or not map.reachable(from, c):
			continue
		var d := Vector2(c - from).length()
		if d < bd:
			bd = d
			best = c
	return best


## Marks a tile for a trap; builders fetch `item` from storage and set it.
func designate_trap(c: Vector2i, item: String) -> bool:
	if not map.in_bounds(c) or not map.passable_s(c) or traps.has(map.idx(c)) or Devices.trap_for_item(item) == "":
		return false
	designations[map.idx(c)] = {"idx": map.idx(c), "cell": c, "kind": "trap", "item": item, "worker": null}
	return true


## Where to sit and read: a chair or bed near `from`, else where you stand.
func reading_spot(from: Vector2i) -> Vector2i:
	var best := from
	var bd := INF
	for dy in range(-8, 9):
		for dx in range(-8, 9):
			var c := from + Vector2i(dx, dy)
			if not map.in_bounds(c) or not map.has_furn(c) or not map.passable_s(c) or actor_on(c):
				continue
			var f: Dictionary = map.fi(c)
			if f.comfort <= 0 and not f.flags.has("CAN_SIT"):
				continue
			var d := Vector2(dx, dy).length() - (2.0 if can_read_at(c) else -50.0)
			if d < bd:
				bd = d
				best = c
	return best


## Light level at a tile, in BN units (10+ lit, 3.5+ dim).
func light_at(c: Vector2i) -> float:
	return lighting.light_at(c) if lighting != null else 100.0


## Enough light to work here (BN: crafting and construction need light):
## the tile is dim or brighter, or the survivor carries a light.
func work_light_ok(s, c: Vector2i) -> bool:
	return light_at(c) >= Lighting.DIM or Lighting.carried_lum(s) >= 20.0


## Enough light to read by.
func can_read_at(c: Vector2i) -> bool:
	return light_at(c) >= Lighting.LIT * 0.8


## A monster entered a tile: traps go off.
func monster_entered(m, c: Vector2i) -> void:
	if traps.has(map.idx(c)):
		Devices.trigger(self, m, c)
	elif map.ti(c).trap != "" and not map.has_furn(c):
		# pits and the like: the trap is part of the terrain
		Devices.trigger(self, m, c, map.ti(c).trap)


## Sends the nearest free survivor to each open gate to close it (or open it).
func order_gates(want_open: bool) -> int:
	var n := 0
	for gc in Devices.gate_controls(map):
		if Devices.gate_tiles(map, gc).is_empty() or Devices.gate_is_open(map, gc) == want_open:
			continue
		var best = null
		var bd := INF
		for s in survivors:
			if s.controlled or s.departing or s.sleeping or (s.job != null and s.job.kind == "order"):
				continue
			var d: float = Vector2(s.cell() - gc).length()
			if d < bd:
				bd = d
				best = s
		if best != null:
			best.give_order(Jobs.OrderJob.new("gate_open" if want_open else "gate_close", gc))
			n += 1
	return n


## True if nothing opaque stands between two points (walls, closed doors).
func clear_sight(a: Vector2, b: Vector2) -> bool:
	var ca: Vector2i = map.cell_at(a)
	var cb: Vector2i = map.cell_at(b)
	var n: int = max(abs(cb.x - ca.x), abs(cb.y - ca.y))
	for i in range(1, n):
		var c := Vector2i(Vector2(ca).lerp(Vector2(cb), float(i) / n).round())
		if not map.transparent(c):
			return false
	return true


func line_of_fire_clear(shooter, target) -> bool:
	var a: Vector2 = shooter.position
	var dir: Vector2 = (view_pos(target, level_of(shooter)) - a)
	var l := dir.length()
	if l < 0.01:
		return true
	dir /= l
	var spread: float = tan(min(0.6, deg_to_rad(shooter.current_dispersion() / 60.0)))
	var own = shooter.get("in_vehicle")
	for s in (hostiles if shooter.get("hostile") else survivors):
		if s == shooter or not s.alive:
			continue
		if own != null and s.get("in_vehicle") == own:
			continue   # (a turret fires over its own crew)
		var v: Vector2 = s.position - a
		var t := v.dot(dir)
		if t > 0.0 and t < l + map.T and (v - dir * t).length() < map.T * 0.6 + t * spread:
			return false
	return true


## A sound: monsters within `tiles` come to look. `volume` (CBN units) > 0
## means the survivors made it: at the base it adds to the horde attention,
## on a raid to the site's own (waves); 25% when made indoors.
func noise(pos: Vector2, tiles: float, volume: float = 0.0) -> void:
	if map.has_levels():
		_noise_levels(pos, tiles)
	var c: Vector2i = map.cell_at(pos)
	var lv: bool = map.has_levels()
	for m in monsters:
		if m.alive and m.animal:
			# animals don't come to look: a loud noise scares them (CBN SOUND)
			var dd: float = pos.distance_to(m.position) / map.T
			if dd < tiles * 1.5:
				m.hear(volume if volume > 0.0 else tiles, dd)
			continue
		if m.alive and m.target == null and pos.distance_to(m.position) < tiles * map.T:
			if lv and not map.same_level(c, m.cell()):
				continue
			# (a burst of fire from about the same spot: no new path each shot)
			if m.alert_cell.x < 0 or not map.same_level(m.alert_cell, c) or Vector2(m.alert_cell - c).length() > 3.0:
				m.alert_cell = c
	if volume > 0.0:
		if mode == "expedition":
			# heard round the raid site (more of them come), not back at the base
			site_noise(volume, Needs.is_indoors(self, c))
		elif horde != null:
			horde.add_noise(volume, Needs.is_indoors(self, c))


## Sound carries up and down a floor at half range (monsters on the next
## floor come to look, by way of the stairs).
func _noise_levels(pos: Vector2, tiles: float) -> void:
	var c: Vector2i = map.cell_at(pos)
	var z: int = map.level_of(c)
	for m in monsters:
		if not m.alive or m.target != null or m.animal:
			continue
		var mc: Vector2i = m.cell()
		var mz: int = map.level_of(mc)
		if mz == z or abs(mz - z) > 1:
			continue
		if Vector2(map.local(mc) - map.local(c)).length() < tiles * 0.5:
			if m.alert_cell.x < 0 or not map.same_level(m.alert_cell, c) or Vector2(m.alert_cell - c).length() > 3.0:
				m.alert_cell = c


## Can a survivor on floor z see this actor below, straight down through open
## air (stairwells, roof edges, holes)? Every floor between must be open there.
func seen_from_above(a, z: int) -> bool:
	if not map.has_levels():
		return false
	var c: Vector2i = a.cell()
	var az: int = map.level_of(c)
	if az >= z or z - az > 2:
		return false
	for k in range(1, z - az + 1):
		if not map.no_floor(map.shifted(c, k)):
			return false
	return true


## CBN volume from scenario horde.noise (for sounds CBN makes in code).
static func noise_vol(key: String) -> float:
	return float(Content.balance().get("horde", {}).get("noise", {}).get(key, 0.0))


func on_monster_died(m) -> void:
	# who killed it (Killer Drive, Pacifist)
	var kb = m.get("_last_hit_by")
	if kb != null and is_instance_valid(kb) and kb in survivors:
		load("res://scripts/game/traits.gd").on_kill(kb, m)
	monsters.erase(m)
	animals.erase(m)
	allies.erase(m)
	corpses.append(m)
	# it falls, then lies there as a corpse item (CBN's corpse)
	m.corpse_t = 0.5
	m.set_meta("corpse_item", Content.corpse_item(m.mid))


## A friendly bot switched off and picked up: back to its item (with the
## rounds it has left).
func deactivate_ally(m, s) -> void:
	if not allies.has(m):
		return
	allies.erase(m)
	var items: Array = []
	if m.from_item != "" and Content.items.has(m.from_item):
		items.append(ItemGroups.make(m.from_item, 1))
	for a in m.ammo:
		if int(m.ammo[a]) > 0 and Content.items.has(str(a)):
			items.append(ItemGroups.make(str(a), int(m.ammo[a])))
	for it in items:
		if s != null and is_instance_valid(s) and s.can_take(str(it.id), int(it.n)) >= int(it.n):
			s.inventory_add(it)
		else:
			map.add_item(m.cell(), it)
	Game.note("other", tr("%s switches off the %s.") % [s.sname if s != null else tr("Someone"), Content.tr_name(m.mtype.get("name", "bot"))], Color(0.7, 0.9, 1.0))
	m.queue_free()


## Leaving a raid: the party takes its bots with them (switched off, into
## their packs, else into a vehicle they take); any that won't fit stay.
func pack_allies(vdatas: Array = []) -> void:
	for m in allies.duplicate():
		if not m.alive:
			continue
		var items: Array = []
		if m.from_item != "" and Content.items.has(m.from_item):
			items.append(ItemGroups.make(m.from_item, 1))
		for a in m.ammo:
			if int(m.ammo[a]) > 0 and Content.items.has(str(a)):
				items.append(ItemGroups.make(str(a), int(m.ammo[a])))
		var left: Array = []
		for it in items:
			var put := false
			for s in survivors:
				if s.alive and s.can_take(str(it.id), int(it.n)) >= int(it.n):
					s.inventory_add(it)
					put = true
					break
			if not put:
				left.append(it)
		for vd in vdatas:
			if left.is_empty():
				break
			for p in vd.get("parts", []):
				if left.is_empty():
					break
				if VParts.cargo_l(str(p.get("id", ""))) > 0.0:
					p["items"] = p.get("items", []) + left
					left = []
		allies.erase(m)
		m.queue_free()
		if not left.is_empty():
			Game.note("other", tr("A %s had to be left behind.") % Content.tr_name(m.mtype.get("name", "bot")), Color(1, 0.75, 0.5))


func ally_at(c: Vector2i):
	for m in allies:
		if m.alive and m.cell() == c:
			return m
	return null


func remove_corpse(c) -> void:
	corpses.erase(c)
	if is_instance_valid(c):
		var ci: String = str(c.get_meta("corpse_item", ""))
		if ci != "":
			var at: Vector2i = c.cell()
			map.add_item(at if map.passable_z(at) else map.nearest_passable(at), {"id": ci, "n": 1})
		c.queue_free()


## People leave a body too (that can't be butchered). Their things are
## dropped where they fall (as before).
func _body_for(s) -> void:
	s.corpse_t = 0.5
	s.set_meta("corpse_item", "corpse_generic_human" if Content.items.has("corpse_generic_human") else "")


# ------------------------------------------------------------ refuelling

## Queue filling a vehicle's tanks from storage (each tank with what's in
## it, or with what its engines burn that there's most of). True if queued.
## Who'd do a quick job here: the nearest survivor on the map who isn't
## controlled, asleep, on a trip or in a vehicle.
func nearest_free_survivor(c: Vector2i):
	var best = null
	var bd := INF
	for s in survivors:
		if not s.alive or s.hostile or s.controlled or s.sleeping or s.on_expedition or s.in_vehicle != null:
			continue
		var d: float = Vector2(s.cell() - c).length() + (30.0 if s.job != null and s.job.kind == "order" else 0.0)
		if d < bd:
			bd = d
			best = s
	return best


func queue_refuel(veh) -> bool:
	if veh == null or veh.parts.is_empty():
		return false
	var st: Dictionary = veh.stats()
	var have := {}
	for ft in st.fuel_types:
		if ft != "battery" and ft != "muscle":
			have[ft] = map.total_free(ft)
	# each tank: topped up with what's in it, or (empty) with whatever the
	# engines take that there's most of
	var room := {}
	for p in veh.parts:
		if veh.broken(p) or VParts.tank_ml(p.id) <= 0.0:
			continue
		var r: float = VParts.tank_ml(p.id) - float(p.fuel)
		if r <= 0.5:
			continue
		var ft: String = str(p.fuel_id) if str(p.fuel_id) != "" and float(p.fuel) > 0.0 else veh.primary_fuel(have)
		if ft != "":
			room[ft] = float(room.get(ft, 0.0)) + r
	var any := false
	for ft in room:
		var need := int(room[ft])
		for t in veh.tasks:
			if t.what == "refuel" and t.fuel_id == ft:
				need = 0
		var n: int = mini(need, int(have.get(ft, map.total_free(ft))))
		if n > 0:
			queue_vehicle_task(veh, "refuel", ft, veh.mounts()[0], null, n)
			Game.note("other", tr("Queued: %.1f L of %s for the %s.") % [n / 1000.0, Content.item_name(ft), veh.vname])
			any = true
		elif need > 0:
			Game.note("other", tr("No %s in storage.") % Content.item_name(ft), Color(1, 0.75, 0.5))
	if room.is_empty():
		Game.note("other", tr("The %s has no room for fuel.") % veh.vname)
	return any


# ------------------------------------------------------------ butchering

## Corpses to butcher: cell index -> {corpse item id: true} (every corpse of
## that kind on that tile).
var butcher_marks := {}
var _bspots: Array = []
var _bspots_t := -1e9


func mark_butcher(c: Vector2i, id: String, on: bool) -> void:
	var k: int = map.idx(c)
	if on:
		if not butcher_marks.has(k):
			butcher_marks[k] = {}
		butcher_marks[k][id] = true
	elif butcher_marks.has(k):
		butcher_marks[k].erase(id)
		if butcher_marks[k].is_empty():
			butcher_marks.erase(k)
	if ground_overlay != null:
		ground_overlay.queue_redraw()


func butcher_marked(c: Vector2i, id: String) -> bool:
	return butcher_marks.has(map.idx(c)) and butcher_marks[map.idx(c)].has(id)


## The nearest butchering rack spot (rack and flat surface in reach) that
## this survivor can walk to from the corpse.
func nearest_butchery_spot(from: Vector2i, s) -> Vector2i:
	if sim_t - _bspots_t > 20.0:
		_bspots_t = sim_t
		_bspots = Butchery.rack_spots(map)
	var best := Vector2i(-1, -1)
	var bd := INF
	for c in _bspots:
		var d: float = Vector2(c - from).length()
		if d < bd and s.can_reach(c):
			bd = d
			best = c
	return best


## A spot by a tree (and a flat surface) near the corpse, for hanging it with a rope.
func nearest_tree_spot(from: Vector2i, s) -> Vector2i:
	for r in range(0, 13):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if max(abs(dx), abs(dy)) != r:
					continue
				var c: Vector2i = from + Vector2i(dx, dy)
				if map.in_bounds(c) and map.passable_s(c) and Butchery.tree_spot(map, c) and s.can_reach(c):
					return c
	return Vector2i(-1, -1)


## Bodies piled within `r` tiles of `c` (corpse items, and those falling).
func corpses_near(c: Vector2i, r: int = 1) -> int:
	var n := 0
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			var cc: Vector2i = c + Vector2i(dx, dy)
			if not map.in_bounds(cc) or (map.has_levels() and not map.same_level(cc, c)):
				continue
			for it in map.items_at(cc):
				if it.id.begins_with("corpse_"):
					n += int(it.n)
	for a in corpses:
		if is_instance_valid(a) and map.same_level(a.cell(), c) and max(abs(a.cell().x - c.x), abs(a.cell().y - c.y)) <= r:
			n += 1
	return n


func on_survivor_died(s) -> void:
	if s.npc_kind == "neutral":
		neutrals.erase(s)
		corpses.append(s)
		_body_for(s)
		Game.note("combat", tr("%s is dead.") % s.sname, Color(0.8, 0.8, 0.75))
		return
	if s.hostile:
		hostiles.erase(s)
		corpses.append(s)
		_body_for(s)
		if s.npc_kind == "bandit":
			Game.note("combat", tr("%s, a bandit, is dead. Their belongings have been dropped.") % s.sname, Color(0.8, 0.9, 0.7))
			if events != null:   # (raid sites have no events: bandits there just guard the place)
				events.bandit_gone()
		else:
			Game.note("combat", tr("%s, the thief, is dead. The stolen items have been dropped.") % s.sname, Color(0.8, 0.9, 0.7))
		return
	survivors.erase(s)
	corpses.append(s)
	release_bed(s)
	_body_for(s)
	if s.death_cause == "":
		Game.alert("death", tr("%s has died.") % s.sname, Color(1.0, 0.3, 0.3), s.cell())
	for o in survivors:
		var gm: float = load("res://scripts/game/traits.gd").grief_mult(o)   # Psychopath, Spiritual
		if gm > 0.0:
			Needs.add_morale(o, "o6_morale_friend_died", -15.0 * gm, 72.0)
	if Game.controlled == s:
		Game.set_controlled(null)
	if selected == s:
		select(null)
	for bp in blueprints:
		if bp.builder == s:
			bp.builder = null
	for b in batches:
		if b.worker == s:
			b.worker = null
	Game.survivors_changed.emit()
	if survivors.is_empty() and mode == "expedition":
		Game.note("combat", tr("The whole party is dead."), Color(1.0, 0.25, 0.25))
		if hud != null:
			hud.main.end_expedition.call_deferred()
		return
	if survivors.is_empty() and expl != null and not expl.away_names().is_empty():
		Game.note("other", tr("No one is left at the base. All remaining survivors are away."), Color(1.0, 0.6, 0.4))
		return
	if survivors.is_empty():
		Game.dlog("game", "Game over: the colony fell on day %d" % Game.days_since_arrival())
		Game.game_over = true
		Game.note("combat", tr("Outpost 6 has fallen. Everyone is dead."), Color(1.0, 0.25, 0.25))
		if hud != null and hud.main != null:
			hud.main.perma_save("fallen")   # (kept, but it can't be continued)
		Sound.play("clean_up_at_end", "game_over", null, 100.0, 0)
		if hud != null:
			hud.show_game_over()


func select(s) -> void:
	selected = s
	group_sel = [s] if s != null else []
	selection_changed.emit()


## Drag-selected survivors (selected = the first, for the info panel).
var group_sel: Array = []
var follow = null       # survivor the camera follows (hold a name in the list)
var cutscene = null     # the intro while it plays (the world holds still; it moves the party and the camera)
var sel_drag := false
var sel_from := Vector2.ZERO
var sel_to := Vector2.ZERO


func select_group(arr: Array) -> void:
	group_sel = arr.duplicate()
	selected = arr[0] if arr.size() > 0 else null
	selection_changed.emit()


func sel_rect() -> Rect2:
	return Rect2(sel_from, Vector2.ZERO).expand(sel_to)


## Sends the selected group to a tile, each to their own spot around it.
func group_goto(c: Vector2i) -> void:
	var taken := {}
	var spots: Array = []
	var reg: int = map.region(c)
	if reg < 0:
		reg = map.region(map.nearest_passable(c))   # (a wall, a tree: round it)
	for r in range(0, 4):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if max(abs(dx), abs(dy)) != r:
					continue
				var p := c + Vector2i(dx, dy)
				# (only spots that connect to it: not over a wall, or off a roof's edge)
				if map.in_bounds(p) and map.passable_s(p) and map.move_cost(p) > 0 and not taken.has(p) and map.region(p) == reg \
						and (p == c or not (map.goes_up(p) or map.goes_down(p))):
					taken[p] = true
					spots.append(p)
	var i := 0
	for s in group_sel:
		if not is_instance_valid(s) or not s in survivors or s.controlled or i >= spots.size():
			continue
		s.give_order(Jobs.OrderJob.new("goto", spots[i]))
		i += 1
	if i > 0:
		Game.note("events", tr("%d survivors on their way.") % i, Color(0.75, 0.85, 1.0))


## Several survivors selected, right-click a vehicle: they take its free
## seats, the wheel first, then the turrets, then the rest (nearest
## survivor to each seat in that order).
## Of these survivors, the one with the most Driving (the nearest first
## among equals: the list's order).
static func best_driver(who: Array):
	var best = null
	for s in who:
		if best == null or float(s.skill("driving")) > float(best.skill("driving")):
			best = s
	return best


## These survivors, best drivers first.
static func by_driving(who: Array) -> Array:
	var out: Array = who.duplicate()
	out.sort_custom(func(a, b): return float(a.skill("driving")) > float(b.skill("driving")))
	return out


func group_board(vh) -> void:
	var who: Array = group_sel.filter(func(s): return is_instance_valid(s) and s in survivors and not s.controlled and s.in_vehicle != vh)
	var taken := {}
	for o in vh.riders:
		taken[vh.riders[o]] = true
	var seats: Array = []
	for i in vh.parts.size():
		var p: Dictionary = vh.parts[i]
		if vh.broken(p) or not VParts.has_flag(p.id, "SEAT") or taken.has(i):
			continue
		var here: Array = vh.parts_at(p.mount)
		var rank := 2
		if here.any(func(o): return VParts.has_flag(o.id, "CONTROLS") and not vh.broken(o)):
			rank = 0 if vh.driver == null else 3
		elif here.any(func(o): return VParts.has_flag(o.id, "TURRET") and not vh.broken(o)):
			rank = 1
		if rank < 3:
			seats.append([rank, i])
	seats.sort_custom(func(a, b): return a[0] < b[0])
	var n := 0
	for e in seats:
		if who.is_empty():
			break
		var sp: Vector2 = vh.seat_pos(int(e[1]))
		var best = who[0]
		if int(e[0]) == 0:
			# the wheel: the best driver of them
			best = best_driver(who)
		else:
			for s in who:
				if s.position.distance_to(sp) < best.position.distance_to(sp):
					best = s
		who.erase(best)
		best.give_order(Jobs.VehicleUseJob.new(vh, "seat", int(e[1])))
		n += 1
	if n > 0:
		Game.note("events", tr("%d getting into the %s%s.") % [n, vh.vname, "" if who.is_empty() else tr(" (%d do not fit)") % who.size()], Color(0.75, 0.85, 1.0))
	else:
		Game.note("other", tr("No free seats in the %s.") % vh.vname, Color(1, 0.75, 0.5))


# --------------------------------------------------------------- base data


func count_in_base(id: String) -> int:
	var n: int = map.total_count(id)
	for s in survivors:
		for it in s.inventory:
			n += Supplies.units(it, id)   # (a liquid: what's in their containers)
	return n


## Beds: furniture with CBN comfort or floor_bedding_warmth.
## Warmth of the bed at a tile (furniture, or a bed in a vehicle).
func bed_warmth(c: Vector2i) -> float:
	if map.has_furn(c):
		return float(map.fi(c).bed_warmth)
	return max(0.0, VSys.bed_warmth_at(self, c))


func claim_bed(s) -> Vector2i:
	release_bed(s)
	var best := Vector2i(-1, -1)
	var bd := INF
	# beds in parked vehicles (CBN BED parts: a bunk, a reclined seat)
	for b in VSys.beds(self):
		var bc: Vector2i = b[0]
		var bi: int = map.idx(bc)
		if bed_owner.has(bi) and is_instance_valid(bed_owner[bi]) and bed_owner[bi] != s and bed_owner[bi].alive:
			continue
		var dd: float = Vector2(bc - s.cell()).length() - float(b[2]) * 2.0
		if dd < bd:
			bd = dd
			best = bc
	for i in map.furn.size():
		if map.furn[i] == 0:
			continue
		var f: Dictionary = Content.furn_info[map.furn[i]]
		if f.comfort < 2 and f.bed_warmth < 100.0:
			continue
		if bed_owner.has(i) and is_instance_valid(bed_owner[i]) and bed_owner[i] != s and bed_owner[i].alive:
			continue
		var c: Vector2i = map.cell_of_idx(i)
		var d: float = Vector2(c - s.cell()).length() - f.comfort * 2.0
		if d < bd:
			bd = d
			best = c
	if best.x >= 0:
		bed_owner[map.idx(best)] = s
	return best


func release_bed(s) -> void:
	for k in bed_owner.keys():
		if bed_owner[k] == s:
			bed_owner.erase(k)


func nearest_water(from: Vector2i) -> Vector2i:
	var best := Vector2i(-1, -1)
	var bd := INF
	for c in water_cells:
		var d := Vector2(c - from).length()
		if d < bd:
			bd = d
			best = c
	return best


func _ambient_sound() -> void:
	# muffled indoors only when you're close in: a controlled survivor, or
	# zoomed right in on a room (zoomed out you hear the whole area)
	var indoors := false
	if Game.controlled != null and is_instance_valid(Game.controlled) and Game.controlled.world == self:
		indoors = Needs.is_indoors(self, Game.controlled.cell())
	elif camera.zoom.x >= 2.0:
		indoors = Needs.is_indoors(self, map.cell_at(camera.get_screen_center_position()))
	Sound.ambient(env.sound_variant(), env.night(), env.season(), indoors)
	Sfx.soundscape(self, indoors)


func _rebuild_benches() -> void:
	_map_tools_dirty = true
	water_cells.clear()
	for i in map.ter.size():
		var t: Dictionary = Content.ter_info[map.ter[i]]
		if t.examine == "water_source" or t.id == "t_water_pump":
			water_cells.append(map.cell_of_idx(i))
	benches.clear()
	_bench_idx.clear()
	for i in map.furn.size():
		if map.furn[i] == 0:
			continue
		var f: Dictionary = Content.furn_info[map.furn[i]]
		if f.workbench != null:
			_bench_idx[i] = true
			benches.append({"cell": map.cell_of_idx(i), "mult": float(f.workbench.get("multiplier", 1.0))})
		elif f.flags.has("FLAT_SURF"):
			_bench_idx[i] = true
			benches.append({"cell": map.cell_of_idx(i), "mult": 1.0})


## The same for one tile that changed (a scan of the whole map takes tens of
## milliseconds on a small map and seconds on the biggest ones, too slow for
## every time a zombie breaks through a wall).
var _bench_idx := {}   # map index -> true for every bench tile (so a change elsewhere skips the list)


func _bench_cell(c: Vector2i) -> void:
	_map_tools_dirty = true
	water_cells.erase(c)
	if not map.in_bounds(c):
		return
	var i: int = map.idx(c)
	if _bench_idx.has(i):
		_bench_idx.erase(i)
		for k in range(benches.size() - 1, -1, -1):
			if benches[k].cell == c:
				benches.remove_at(k)
	var t: Dictionary = Content.ter_info[map.ter[i]]
	if t.examine == "water_source" or t.id == "t_water_pump":
		water_cells.append(c)
	if map.furn[i] != 0:
		var f: Dictionary = Content.furn_info[map.furn[i]]
		if f.workbench != null:
			_bench_idx[i] = true
			benches.append({"cell": c, "mult": float(f.workbench.get("multiplier", 1.0))})
		elif f.flags.has("FLAT_SURF"):
			_bench_idx[i] = true
			benches.append({"cell": c, "mult": 1.0})


# ------------------------------------------------------------ crafting spots
# No workshop is needed. Tools and qualities that furniture or terrain provide
# (a forge, a fire, a vise) count from anywhere on the map; tools that are
# items must be carried. Where to craft: recipes that need a fire happen at a
# fire; otherwise at the best workbench (faster); otherwise at the nearest
# furniture providing something the recipe needs; otherwise on the spot.

var _map_tools: Array = []
var _map_tools_dirty := true


## Pseudo tools from furniture and terrain anywhere on the map, plus "fire"
## while something burns (a fireplace's own tools only while it's lit).
func map_tools() -> Array:
	if _map_tools_dirty:
		_map_tools_dirty = false
		var seen := {}
		for i in map.furn.size():
			if map.furn[i] != 0:
				var f: Dictionary = Content.furn_info[map.furn[i]]
				if f.flags.has("FIRE_CONTAINER"):
					continue
				for p in f.pseudo:
					seen[str(p)] = true
		for i in map.ter.size():
			for p in Content.ter_info[map.ter[i]].pseudo:
				seen[str(p)] = true
		_map_tools = seen.keys()
	var out: Array = _map_tools.duplicate()
	# tools built into vehicles parked here (a kitchen unit, a welding rig)
	for vh in vehicles:
		for t in VSys.tools(vh):
			if not t in out:
				out.append(t)
	for c in fire_cells():
		if not "fire" in out:
			out.append("fire")
		if map.has_furn(c):
			for p in map.fi(c).pseudo:
				if not str(p) in out:
					out.append(str(p))
	return out


func map_qualities() -> Dictionary:
	var q := {}
	for p in map_tools():
		var iq := Content.item_qualities(p)
		for k in iq:
			q[k] = max(int(q.get(k, -999)), int(iq[k]))
	return q


## Tiles with a fire burning.
func fire_cells() -> Array:
	var out: Array = []
	for k in fields.cells:
		if fields.cells[k].has(Fire.ID):
			out.append(map.cell_of_idx(k))
	return out


## Crafting speed at a tile: a workbench's CBN multiplier (a table 1.1, a
## workbench 1.2...), 1.0 anywhere else.
func bench_mult(c: Vector2i) -> float:
	if map.in_bounds(c) and not map.has_furn(c) and not map.veh_cells.is_empty():
		return VSys.bench_mult_at(self, c)
	if not map.in_bounds(c) or not map.has_furn(c):
		return 1.0
	var wb = map.fi(c).workbench
	if wb == null:
		return 1.0
	return max(1.0, float(wb.get("multiplier", 1.0)))


## Which groups of a recipe only furniture/terrain/fire can satisfy for this
## survivor: {"fire": bool, "other": [pseudo ids], "missing": bool}.
func _tile_needs(s, req) -> Dictionary:
	var out := {"fire": false, "other": [], "missing": false}
	var mt := map_tools()
	for g in req.tools:
		var by_item := false
		var tile_ids: Array = []
		for t in g:
			var tid := str(t[0])
			if s != null and (s.has_item(tid) or not jobs.find_tool_source(s, "t", [t], true).is_empty()):
				by_item = true
				break
			if tid in mt or tid == "fire" and _can_light_fire(s):
				tile_ids.append(tid)
		if by_item:
			continue
		if tile_ids.is_empty():
			out.missing = true
		elif tile_ids.has("fire") or tile_ids.all(func(x): return _fire_pseudo(x)):
			out.fire = true
		else:
			out.other.append_array(tile_ids)
	var mq := map_qualities()
	for g in req.qualities:
		var ok := false
		var tq := false
		for q in g:
			if s != null and s.quality_level(q.id) >= q.level:
				ok = true
				break
			if s != null and not jobs.find_tool_source(s, "q", [q], true).is_empty():
				ok = true
				break
			if int(mq.get(q.id, -999)) >= q.level:
				tq = true
				for p in map_tools():
					if int(Content.item_qualities(p).get(q.id, -999)) >= q.level:
						out.other.append(p)
						break
		if not ok and not tq:
			out.missing = true
	return out


## A pseudo tool that only a fire gives (a fireplace's).
func _fire_pseudo(id: String) -> bool:
	if id == "fire":
		return true
	for i in map.furn.size():
		if map.furn[i] != 0:
			var f: Dictionary = Content.furn_info[map.furn[i]]
			if f.flags.has("FIRE_CONTAINER") and id in f.pseudo:
				return true
	return false


## Is there an unlit hearth that could be lit (fuel and a firestarter around)?
func _can_light_fire(s) -> bool:
	return not hearth_to_light(s).is_empty()


## {cell} of the nearest unlit hearth with fuel in it or in storage, if
## someone has or can get a firestarter.
func hearth_to_light(s) -> Dictionary:
	if s == null:
		return {}
	if not Fire.has_firestarter(s) and Fire.firestarter_in_base(self).x < 0:
		return {}
	var best := {}
	var bd := INF
	for i in map.furn.size():
		if map.furn[i] == 0:
			continue
		var c: Vector2i = map.cell_of_idx(i)
		if not Fire.is_hearth(map, c) or Fire.burning(self, c):
			continue
		var d := Vector2(c - s.cell()).length()
		if d < bd:
			bd = d
			best = {"cell": c}
	return best


## Where to craft: {cell (where the work is), stand, mult, light (a hearth
## to light first, or (-1,-1))}. Empty if the recipe's tools can't be had.
func craft_spot(s, req) -> Dictionary:
	var from: Vector2i = s.cell() if s != null else base_center
	var need := _tile_needs(s, req) if req != null else {"fire": false, "other": [], "missing": false}
	if need.missing:
		return {}
	if need.fire:
		var best := Vector2i(-1, -1)
		var bd := INF
		for c in fire_cells():
			var d := Vector2(c - from).length()
			if d < bd and (map.has_furn(c) or map.passable_s(c)):
				bd = d
				best = c
		var light := Vector2i(-1, -1)
		if best.x < 0:
			var h := hearth_to_light(s)
			if h.is_empty():
				return {}
			best = h.cell
			light = best
		return {"cell": best, "stand": _stand_by(best, from), "mult": 1.0, "light": light}
	var bb := Vector2i(-1, -1)
	var bs := -INF
	for b in benches:
		var m: float = bench_mult(b.cell)
		if m <= 1.0:
			continue
		var sc: float = m * 100.0 - Vector2(b.cell - from).length()
		if sc > bs:
			bs = sc
			bb = b.cell
	if bb.x >= 0:
		return {"cell": bb, "stand": _stand_by(bb, from), "mult": bench_mult(bb), "light": Vector2i(-1, -1)}
	if not need.other.is_empty():
		var best := Vector2i(-1, -1)
		var bd := INF
		for i in map.furn.size():
			if map.furn[i] == 0:
				continue
			var f: Dictionary = Content.furn_info[map.furn[i]]
			if not f.pseudo.any(func(p): return str(p) in need.other):
				continue
			var c: Vector2i = map.cell_of_idx(i)
			var d := Vector2(c - from).length()
			if d < bd:
				bd = d
				best = c
		if best.x >= 0:
			return {"cell": best, "stand": _stand_by(best, from), "mult": 1.0, "light": Vector2i(-1, -1)}
	return {"cell": from, "stand": from, "mult": 1.0, "light": Vector2i(-1, -1)}


func _stand_by(c: Vector2i, from: Vector2i) -> Vector2i:
	if map.passable_s(c) and map.move_cost(c) > 0 and not map.has_furn(c) and not map.is_hazard(c):
		return c
	var a: Vector2i = map.adjacent_standable(c, from)
	return a if a.x >= 0 else c


## Old name, kept for tests and callers: {cell, mult}.
func find_bench(from: Vector2i, req = null, s = null) -> Dictionary:
	var sp := craft_spot(s, req) if s != null else {}
	if sp.is_empty():
		return {"cell": from, "mult": 1.0}
	return {"cell": sp.cell, "mult": sp.mult}


func _pseudo_near(c: Vector2i) -> Array:
	var out: Array = []
	var r := int(Content.balance().get("workbench_radius", 3))
	for y in range(-r, r + 1):
		for x in range(-r, r + 1):
			var n := c + Vector2i(x, y)
			if map.in_bounds(n) and map.has_furn(n):
				# a fireplace or stove only helps while a fire burns in it
				if map.fi(n).flags.has("FIRE_CONTAINER") and not fields.has(n, Fire.ID):
					continue
				for p in map.fi(n).pseudo:
					out.append(str(p))
			if map.in_bounds(n):
				for p in map.ti(n).pseudo:
					out.append(str(p))
	if Fire.fire_near(self, c, r):
		out.append("fire")   # CBN: a fire nearby is the "fire" tool (cooking, surface_heat)
	return out


func bench_pseudo_tools(_c: Vector2i) -> Array:
	return map_tools()


## After a construction, deconstruction or bash changes a tile.
func on_tile_rebuilt(c: Vector2i) -> void:
	_bench_cell(c)

	if lighting != null:
		lighting.rescan_cell(c)
	if not map.passable_s(c):
		var pc: Vector2 = map.center(c)
		var r: float = map.T * 0.75
		for lst in [survivors, monsters, hostiles, neutrals, allies]:
			for a in lst:
				# (a quick distance test first: a big lab has hundreds of monsters)
				if absf(a.position.x - pc.x) < r and absf(a.position.y - pc.y) < r and a.alive and a.cell() == c:
					a.position = map.center(map.nearest_passable(c + Vector2i(0, 1)))
	var i: int = map.idx(c)
	if designations.has(i):
		var d: Dictionary = designations[i]
		if d.kind in TileActions.KINDS:
			if not TileActions.can(self, c, d.kind):
				designations.erase(i)
		elif d.kind == "chop" and not choppable(c):
			designations.erase(i)
		elif d.kind == "demolish" and Construction.demolish_plan(map, c).is_empty():
			designations.erase(i)
		elif d.kind == "mine" and not mineable(c):
			designations.erase(i)
	door_timers.erase(i)


# -------------------------------------------------------- blueprints/orders

func plan_cached(c: Vector2i, group: String) -> Array:
	var key := "%d,%d,%s" % [c.x, c.y, group]
	if not _plan_cache.has(key):
		_plan_cache[key] = Construction.plan(map, c, group)
	return _plan_cache[key]


func blueprint_at(c: Vector2i):
	for bp in blueprints:
		if bp.cell == c and not (bp is Jobs.VehicleTask):
			return bp
	return null


func place_blueprint(c: Vector2i, group: String) -> bool:
	if blueprint_at(c) != null:
		return false
	var chain := plan_cached(c, group)
	if chain.is_empty():
		return false
	var bp := Jobs.Blueprint.new()
	bp.cell = c
	bp.group = group
	bp.chain = chain
	bp.setup_step()
	blueprints.append(bp)
	return true


# ---------------------------------------------------------------- vehicles

## A CBN vehicle prototype at tile c, heading `facing` (radians, 0 = east).
## status (CBN): 0 as new, -1 knocked about, 1 wrecked; fuel_pct 0..100 or
## -1 (CBN's random 7-35%).
func spawn_vehicle(vid: String, c: Vector2i, face: float = 0.0, status: int = 0, fuel_pct: int = -1):
	if not Content.vehicle_protos.has(vid):
		return null
	var vh = Vehicle.new()
	vh.world = self
	vh.proto = vid
	vh.vname = VParts.proto_name(vid)
	vh.uid = rng.randi()
	vh._seed = rng.randi() % 997
	for e in VParts.proto_parts(vid):
		var p: Dictionary = vh.add_part(e.id, e.mount)
		if e.get("fuel", "") != "":
			p.fuel_id = str(e.fuel)
	vh.position = map.center(c)
	vh.facing = face
	# fuel: tanks hold what the engines burn
	var engine_fuel: String = vh.primary_fuel()
	# (found ones: CBN leaves 1-7% in the tank; a little more here)
	var pct: float = (rng.randf_range(2.0, 20.0) if fuel_pct < 0 else float(fuel_pct)) / 100.0
	for p in vh.parts:
		if VParts.tank_ml(p.id) > 0.0:
			if str(p.fuel_id) == "" and engine_fuel != "":
				p.fuel_id = engine_fuel
			if str(p.fuel_id) != "" and str(p.fuel_id) != "battery" and (VParts.FUEL_KJ.has(str(p.fuel_id)) or Content.items.has(str(p.fuel_id))):
				p.fuel = floor(VParts.tank_ml(p.id) * pct)
		elif VParts.battery_kj(p.id) > 0.0:
			p.fuel_id = "battery"
			p.fuel = floor(VParts.battery_kj(p.id) * clamp(pct + rng.randf_range(0.0, 0.5), 0.0, 1.0))
	# its paint job (found vehicles come in all colours;
	# CBN's named colours, CBN's tint)
	vh.dirty()
	VehiclePaint.spawn_paint(vh)
	# knocked about / wrecked (CBN vehicle::init_state)
	_spawn_damage(vh, status)
	# what's in it
	for e in Content.vehicle_protos[vid].get("items", []):
		if typeof(e) != TYPE_DICTIONARY or rng.randf() * 100.0 >= float(e.get("chance", 100)):
			continue
		var got: Array = []
		for g in Content.as_array(e.get("item_groups", [])):
			got.append_array(ItemGroups.roll(str(g), rng))
		for it in Content.as_array(e.get("items", [])):
			if Content.items.has(str(it)):
				got.append({"id": str(it), "n": 1})
		var m := Vector2i(int(e.get("x", 0)), int(e.get("y", 0)))
		for p in vh.parts_at(m):
			if VParts.cargo_l(p.id) > 0.0:
				p.items.append_array(got)
				got = []
				break
	_add_vehicle(vh)
	return vh


## What years of standing about did to a vehicle found in the world, as
## CBN does it. Status -1 ("light damage", what mapgen parks): 1 in 20 is
## untouched; otherwise most parts are dinged, a few broken, and one roll
## decides what's wrong with it - seats ruined (5%), the controls (10%),
## the tanks (8%), the engine (6%) or the tyres (37%), or nothing big (34%).
## Batteries are often flat and the tanks nearly dry (an explicit fuel
## figure from mapgen or debug still holds). Status 1 ("disabled"): heavy
## damage all over, the engine or the wheels wrecked, the tanks empty.
## Status 0: as new.
func _spawn_damage(vh, status: int) -> void:
	if status == -1 and rng.randf() < 0.05:
		return
	if status == 0:
		return
	var heavy: bool = status >= 1
	for p in vh.parts:
		var structure: bool = VParts.location(p.id) == "structure"
		if rng.randf() < (0.85 if heavy else 0.6):
			p.hp = float(p.hp) * (rng.randf_range(0.05, 0.7) if heavy else rng.randf_range(0.2, 0.95))
		if not structure and rng.randf() < (0.15 if heavy else 0.04):
			p.hp = 0.0
	var kill := func(test: Callable, how_many: int = 999) -> void:
		var hits: Array = vh.parts.filter(test)
		hits.shuffle()
		for i in min(how_many, hits.size()):
			hits[i].hp = 0.0
			if VParts.tank_ml(hits[i].id) > 0.0 or VParts.battery_kj(hits[i].id) > 0.0:
				hits[i].fuel = 0.0
	var r: int = rng.randi_range(1, 100)
	if heavy:
		r = rng.randi_range(24, 66)   # (always the engine or the tyres)
	if r <= 5:
		kill.call(func(p): return VParts.has_flag(p.id, "SEAT"))
	elif r <= 15:
		kill.call(func(p): return VParts.has_flag(p.id, "CONTROLS"))
	elif r <= 23:
		kill.call(func(p): return VParts.tank_ml(p.id) > 0.0 and not VParts.has_flag(p.id, "FLUIDTANK"))
	elif r <= 29:
		kill.call(func(p): return VParts.has_flag(p.id, "ENGINE"))
	elif r <= 66:
		# flat and shredded: half the wheels (at least two)
		var nw: int = vh.parts.filter(func(p): return VParts.has_flag(p.id, "WHEEL")).size()
		kill.call(func(p): return VParts.has_flag(p.id, "WHEEL"), max(2, (nw + 1) / 2))
	# flat batteries; nearly dry tanks
	for p in vh.parts:
		if VParts.battery_kj(p.id) > 0.0 and rng.randf() < (0.6 if heavy else 0.35):
			p.fuel = floor(float(p.fuel) * rng.randf_range(0.0, 0.08))
		if heavy and VParts.tank_ml(p.id) > 0.0:
			p.fuel = 0.0


func _add_vehicle(vh) -> void:
	vh.world = self
	vh.z_index = 6
	_floor_node(map.level_of(Vector2i(floori(vh.position.x / map.T), floori(vh.position.y / map.T))) if map.has_levels() else 0).add_child(vh)
	vehicles.append(vh)
	vh.dirty()
	vh.update_cells()
	# (the vehicle maps are built once, here rather than mid-drive; on a raid
	# only when something drives)
	if mode == "base":
		map.veh_solid(0)
	if mode == "base" and not vh.parts.is_empty() and (vh.stats().engines > 0 or vh.stats().muscle > 0.0):
		map.vehicle_grid(int(vh.stats().width))


## A vehicle from saved data (the base, a raid, one coming home).
func add_vehicle_data(d: Dictionary, at = null, face = null):
	var vh = Vehicle.new()
	vh.world = self
	vh.from_data(d)
	if at != null:
		vh.position = at
	if face != null:
		vh.facing = face
	if vh.parts.is_empty() and d.get("tasks", []).is_empty():
		return null   # (no parts and nothing queued; a new vehicle waiting for its frame stays)
	_add_vehicle(vh)
	return vh


func remove_vehicle(vh) -> void:
	for s in vh.riders.keys():
		vh.unboard(s)
	if vh.dragger != null:
		vh.dragger.dragging = null
	if vh.towing != null and is_instance_valid(vh.towing):
		vh.towing.tow_by = null
	if vh.tow_by != null and is_instance_valid(vh.tow_by):
		vh.tow_by.towing = null
	for t in vh.tasks.duplicate():
		cancel_blueprint(t)
	vh.clear_cells()
	vehicles.erase(vh)
	if vh.get_parent() != null:
		vh.get_parent().remove_child(vh)
	vh.queue_free()


## A new vehicle at tile c: just a queued frame for a Mechanic to put down.
func new_vehicle_frame(c: Vector2i, frame_pid: String):
	var vh = Vehicle.new()
	vh.world = self
	vh.vname = tr("Vehicle %d") % (vehicles.size() + 1)
	vh.uid = rng.randi()
	vh.position = map.center(c)
	vh.facing = 0.0
	_add_vehicle(vh)
	queue_vehicle_task(vh, "install", frame_pid, Vector2i.ZERO)
	return vh


## Towing needs a tow cable: in either vehicle's cargo, on someone here, or
## (at the base) in storage.
static func is_tow_cable(id: String) -> bool:
	return id.contains("tow_cable")


func has_tow_cable(a, b = null) -> bool:
	for vh in [a, b]:
		if vh != null and is_instance_valid(vh):
			for it in vh.cargo_items():
				if is_tow_cable(str(it.id)):
					return true
	for s in survivors:
		if s.alive and not s.hostile:
			for it in s.inventory:
				if is_tow_cable(str(it.id)):
					return true
	if mode == "base":
		for id in Content.items:
			if is_tow_cable(str(id)) and map.total_free(str(id)) > 0:
				return true
	return false


## The nearest tile you can stand on that no vehicle is over.
func _beside_vehicles(c: Vector2i) -> Vector2i:
	for r in range(1, 8):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var q: Vector2i = c + Vector2i(dx, dy)
				if map.in_bounds(q) and map.passable_s(q) and not map.veh_cells.has(map.idx(q)):
					return q
	return map.nearest_passable(c)


## The tile of the vehicle part drawn under a point (each part's square,
## turned with the vehicle), or (-1, -1).
func vehicle_cell_under(p: Vector2) -> Vector2i:
	var best := Vector2i(-1, -1)
	var bd := INF
	var half: float = map.T * 0.5
	for vh in vehicles:
		if not is_instance_valid(vh) or not vh.visible:
			continue
		if map.has_levels() and level_of(vh) != view_z:
			continue
		for m in vh.mounts():
			var mp: Vector2 = vh.mount_point(m)
			var local: Vector2 = (p - mp).rotated(-vh.facing)
			if absf(local.x) <= half and absf(local.y) <= half:
				var d: float = local.length()
				if d < bd:
					var c: Vector2i = map.cell_at(mp)
					if vehicle_at(c) == vh:
						bd = d
						best = c
	return best


func vehicle_at(c: Vector2i):
	return map.veh_cells.get(map.idx(c)) if map.in_bounds(c) else null


## Queues Mechanic work on a vehicle (see Jobs.VehicleTask).
func queue_vehicle_task(vh, what: String, pid: String, m: Vector2i, pref = null, amount: int = 0):
	var t := Jobs.VehicleTask.new()
	t.setup_task(vh, what, pid, m, pref, amount)
	vh.tasks.append(t)
	blueprints.append(t)
	return t


func finish_vehicle_task(t) -> void:
	t.consume()
	var vh = t.veh
	# what comes off, and anything left over, goes where the mechanic stands
	var drop_at: Vector2i = t.work_spot(t.builder) if t.builder != null else map.nearest_passable(t.cell)
	if drop_at.x < 0:
		drop_at = map.nearest_passable(t.cell)
	if is_instance_valid(vh) and t.why_not() == "":
		match t.what:
			"install":
				vh.add_part(t.pid, t.mount)
				Game.note("other", tr("Installed: %s.") % t.label(), Color(0.7, 0.9, 1.0))
			"remove":
				var i: int = vh.parts.find(t.part_ref)
				var got: Array = vh.remove_part(i, rng)
				# fuel in a tank goes with it (spilt, unless it was empty)
				map.add_items(drop_at, got)
				Game.note("other", tr("Removed: %s.") % t.label(), Color(0.7, 0.9, 1.0))
			"repair":
				t.part_ref.hp = VParts.durability(t.part_ref.id)
				vh.dirty()
				Game.note("other", tr("Repaired: %s.") % t.label(), Color(0.7, 0.9, 1.0))
			"refuel":
				var amt: float = float(t.req.components[0][0][1])
				for p in vh.parts:
					if amt <= 0.0:
						break
					if vh.broken(p) or VParts.tank_ml(p.id) <= 0.0 or not (str(p.fuel_id) in ["", t.fuel_id] or float(p.fuel) <= 0.0):
						continue
					var room: float = VParts.tank_ml(p.id) - float(p.fuel)
					var put: float = min(room, amt)
					p.fuel_id = t.fuel_id
					p.fuel = float(p.fuel) + put
					amt -= put
				vh.dirty()
				Game.note("other", tr("Filled the %s up.") % vh.vname, Color(0.7, 0.9, 1.0))
		if vh.parts.is_empty():
			remove_vehicle(vh)
		else:
			vh.update_cells()
	t.builder = null
	if is_instance_valid(vh):
		vh.tasks.erase(t)
	t.cell = drop_at
	cancel_blueprint(t)   # leftovers on the ground


func cancel_blueprint(bp) -> void:
	if bp is Jobs.VehicleTask and bp.veh != null and is_instance_valid(bp.veh):
		bp.veh.tasks.erase(bp)
		if bp.veh.parts.is_empty() and bp.veh.tasks.is_empty():
			blueprints.erase(bp)
			remove_vehicle(bp.veh)   # a new vehicle that never got its frame
	if bp is Jobs.VehicleTask and map.veh_cells.has(map.idx(bp.cell)):
		bp.cell = _beside_vehicles(bp.cell)
	for id in bp.delivered:
		if bp.delivered[id] > 0:
			map.add_item(bp.cell, ItemGroups.make(id, 1, bp.delivered[id]) if Content.is_charged(id) else {"id": id, "n": bp.delivered[id]})
	blueprints.erase(bp)


## A blueprint is built in one go: every remaining step of its chain is
## applied in order, so the tile ends up fully built.
func finish_blueprint_step(bp) -> void:
	if bp is Jobs.VehicleTask:
		finish_vehicle_task(bp)
		return
	bp.consume()
	while bp.step < bp.chain.size():
		Construction.complete(self, bp.cell, bp.con(), rng)
		bp.step += 1
	bp.builder = null
	keep_battery_charge(bp)
	if bp.step >= bp.chain.size():
		cancel_blueprint(bp)  # drops any leftovers
		Game.note("other", tr("Built: %s.") % bp.label(), Color(0.7, 0.9, 1.0))
		Sfx.event("built")
	else:
		# re-check the next step against the tile as it is now
		var nxt: Dictionary = bp.con()
		if not Construction.pre_ok(map, bp.cell, nxt, Construction.state_of(map, bp.cell)):
			var chain := Construction.plan(map, bp.cell, bp.group)
			if chain.is_empty():
				cancel_blueprint(bp)
				return
			bp.chain = chain
			bp.step = 0
		bp.setup_step()


## A grid battery built from charged cells keeps their charge.
func keep_battery_charge(bp) -> void:
	if bp.charge <= 0.0 or grid == null or not map.has_furn(bp.cell):
		return
	var act: Array = Grid.active_of(map.furn_id(bp.cell))
	if act.is_empty() or str(act[0]) != "battery":
		return
	grid.scan()
	grid.stored = minf(grid.capacity(), grid.stored + bp.charge)
	bp.charge = 0.0


func designate(c: Vector2i, kind: String) -> bool:
	var i: int = map.idx(c)
	if kind == "gather":
		# the Harvest order: whatever can be picked or foraged here
		for k in ["harvest", "forage"]:
			if TileActions.can(self, c, k):
				kind = k
		if kind == "gather":
			return false
	if kind in TileActions.KINDS:
		if not TileActions.can(self, c, kind):
			return false
	elif kind == "chop":
		if not choppable(c):
			return false
	elif kind == "mine":
		if not mineable(c):
			return false
	elif Construction.demolish_plan(map, c).is_empty():
		return false
	designations[i] = {"idx": i, "cell": c, "kind": kind, "worker": null}
	return true


## Trees to chop down: full-grown (CBN TREE) and young ones (YOUNG).
func choppable(c: Vector2i) -> bool:
	if not map.in_bounds(c):
		return false
	var f: Dictionary = map.ti(c).flags
	return f.has("TREE") or f.has("YOUNG")


## How a tree here is chopped: balance chop_tree, or chop_young_tree for a
## young one (quicker, sticks rather than logs).
func chop_cfg(c: Vector2i) -> Dictionary:
	var b: Dictionary = Content.balance()
	if map.in_bounds(c) and not map.ti(c).flags.has("TREE") and b.has("chop_young_tree"):
		return b.chop_young_tree
	return b.get("chop_tree", {})


## Boulders and rock that the mine order can break.
## Boulders and rock: furniture, or terrain you can't walk on (floors and
## roads are MINEABLE in the data too, for digging down, which we don't have).
func mineable(c: Vector2i) -> bool:
	if map.has_furn(c) and map.fi(c).flags.has("MINEABLE"):
		return true
	return map.ti(c).flags.has("MINEABLE") and int(map.ti(c).get("move_cost", 2)) <= 0


## Game seconds to mine a tile with a MINE level 3 tool (a pickaxe).
func mine_time(c: Vector2i) -> float:
	var mt: Dictionary = Content.balance().get("mine", {})
	var id: String = map.furn_id(c) if map.has_furn(c) and map.fi(c).flags.has("MINEABLE") else map.ter_id(c)
	var t = mt.get("time", {}).get(id, null)
	if t == null:
		t = mt.get("default_time", "90 m")
	return Units.time_s(t)


func finish_designation(d: Dictionary) -> void:
	designations.erase(d.idx)
	var c: Vector2i = d.cell
	if d.kind in TileActions.KINDS:
		TileActions.finish(self, c, d.kind, d.get("worker"))
		return
	if d.kind == "mine":
		var nm: String = map.fi(c).name if map.has_furn(c) and map.fi(c).flags.has("MINEABLE") else map.ti(c).name
		Construction.bash_result(self, c, rng)
		noise(map.center(c), 12.0)
		Game.note("other", tr("Mined: %s.") % nm, Color(0.75, 0.9, 0.7))
		on_tile_rebuilt(c)
		return
	if d.kind == "chop":
		var ct: Dictionary = chop_cfg(c)
		var name: String = map.ti(c).name
		map.set_ter(c, str(ct.get("result_ter", "t_stump")))
		map.add_items(c, ItemGroups.roll(ct.get("items", [{"item": "log", "count": 3}]), rng))
		Sfx.timber(map.center(c))
		Game.note("other", tr("Felled: %s.") % name, Color(0.75, 0.9, 0.7))
		on_tile_rebuilt(c)
		return
	var plan: Dictionary = Construction.demolish_plan(map, c)
	if plan.is_empty():
		return
	var name: String = map.fi(c).name if map.has_furn(c) else map.ti(c).name
	if plan.mode == "deconstruct":
		Construction.complete(self, c, plan.con, rng)
		if str(plan.con.get("post_special", "")) != "done_deconstruct":
			Construction.deconstruct(self, c, rng)
	else:
		Construction.bash_result(self, c, rng)
	Game.note("other", tr("Demolished the %s.") % name, Color(0.75, 0.9, 0.7))


# ------------------------------------------------------------ sorting zones

const ZONE_COLORS := [Color(0.3, 0.7, 1.0), Color(0.4, 1.0, 0.5), Color(1.0, 0.8, 0.3), Color(0.9, 0.5, 1.0), Color(1.0, 0.5, 0.4), Color(0.5, 1.0, 1.0)]


func overlay_redraw() -> void:
	if ground_overlay != null:
		ground_overlay.queue_redraw()
	if top_overlay != null:
		top_overlay.queue_redraw()


func new_zone() -> Dictionary:
	var z := {"name": tr("Zone %d") % (zones.size() + 1), "auto_name": true, "cells": {}, "category": "", "filter": "", "color": ZONE_COLORS[zones.size() % ZONE_COLORS.size()]}
	zones.append(z)
	return z


func zone_matches(z: Dictionary, id: String) -> bool:
	if z.cells.is_empty():
		return false
	if z.category != "" and Content.item_category(id) != z.category:
		return false
	if z.category == "" and z.filter == "" and id.begins_with("corpse_"):
		return false   # bodies go to a zone made for them (the Corpses category), not any store
	if z.filter != "":
		var name := Content.item_name(id).to_lower()
		var ok := false
		for part in str(z.filter).to_lower().split(","):
			part = part.strip_edges()
			if part != "" and (name.contains(part) or id.contains(part)):
				ok = true
		if not ok:
			return false
	return true


## The first zone (top of the list) whose filter takes this item.
func zone_for_item(id: String):
	for z in zones:
		if zone_matches(z, id):
			return z
	return null


## Priority (list position) of the best zone that takes `id`; -1 if none.
func zone_rank_for(id: String) -> int:
	for k in zones.size():
		if zone_matches(zones[k], id):
			return k
	return -1


## Priority of the best zone holding this tile that takes `id`; -1 if none.
func zone_rank(cell_idx: int, id: String) -> int:
	for k in zones.size():
		if zones[k].cells.has(cell_idx) and zone_matches(zones[k], id):
			return k
	return -1


## Where to take `id` that now sits at priority `below` (zones.size() when it
## isn't in a zone): the best zone above that with room.
func sort_dst(id: String, below: int, from: Vector2i) -> Vector2i:
	for k in min(below, zones.size()):
		if zone_matches(zones[k], id):
			var c := zone_drop_cell(zones[k], id, from)
			if c.x >= 0:
				return c
	return Vector2i(-1, -1)


## A tile in the zone to drop an item on: one with the same item first, then an empty one.
func zone_drop_cell(z: Dictionary, id: String, from: Vector2i) -> Vector2i:
	var best := Vector2i(-1, -1)
	var bs := INF
	for i in z.cells:
		var c: Vector2i = map.cell_of_idx(i)
		if map.ti(c).noitem or map.fi(c).noitem:
			continue
		var store: bool = map.has_furn(c) and map.fi(c).storage
		if not store and (not map.passable_s(c) or map.move_cost(c) <= 0):
			continue
		if store and not (map.passable_s(c) and map.move_cost(c) > 0) and map.adjacent_standable(c, from).x < 0:
			continue   # a shelf nobody can reach
		var its: Array = map.items_at(c)
		if map.room_ml(c) < Content.item_volume_ml(id, 1):
			continue   # full
		var score := Vector2(c - from).length()
		if store:
			score -= 30.0   # shelves, lockers, dressers first
		if map.count_at(c, id) > 0:
			score -= 50.0
		elif its.is_empty():
			score -= 20.0
		else:
			score += its.size() * 5.0
		if score < bs:
			bs = score
			best = c
	return best


func toggle_defense_point(c: Vector2i) -> void:
	if c in defense_points:
		defense_points.erase(c)
	elif map.passable_s(c):
		defense_points.append(c)
	if horde_active:
		_assign_defense_posts()


# ------------------------------------------------------------------ input

func mouse_on_map() -> bool:
	return get_viewport().gui_get_hovered_control() == null


## The mouse is for shooting and aiming in direct control: over the map,
## and no debug placing tool in hand (then the clicks place things).
## Who the debug teleport moves: the selected survivors, and whoever you
## control.
func teleport_group() -> Array:
	var out: Array = []
	if Game.controlled != null and is_instance_valid(Game.controlled) and Game.controlled in survivors:
		out.append(Game.controlled)
	for s in group_sel:
		if is_instance_valid(s) and s in survivors and not s in out:
			out.append(s)
	if selected != null and is_instance_valid(selected) and selected in survivors and not selected in out:
		out.append(selected)
	return out


## Under direct control, the trigger is held only by a press that started
## on the map: picking a context-menu entry or a button never swings.
var ctrl_lmb := false


func mouse_for_control() -> bool:
	return mouse_on_map() and not debug_tool_on()


func debug_tool_on() -> bool:
	return str(tool.get("mode", "")).begins_with("debug_")


func set_tool(t: Dictionary) -> void:
	tool = t
	dragging = false
	_plan_cache.clear()


func tool_cells(mc: Vector2i) -> Array:
	if not dragging:
		return [mc]
	var a := drag_start
	var r := Rect2i(Vector2i(min(a.x, mc.x), min(a.y, mc.y)), Vector2i(abs(a.x - mc.x) + 1, abs(a.y - mc.y) + 1))
	var out: Array = []
	var outline: bool = Input.is_key_pressed(KEY_SHIFT) and tool.mode == "build"
	if tool.mode == "defense":
		return [mc]
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			if outline and x != r.position.x and x != r.end.x - 1 and y != r.position.y and y != r.end.y - 1:
				continue
			out.append(Vector2i(x, y))
	return out


func tool_valid(c: Vector2i) -> bool:
	if not map.in_bounds(c):
		return false
	match tool.mode:
		"build":
			return blueprint_at(c) == null and not plan_cached(c, tool.group).is_empty()
		"demolish":
			return not Construction.demolish_plan(map, c).is_empty()
		"chop":
			return choppable(c)
		"mine":
			return mineable(c) and not designations.has(map.idx(c))
		"gather":
			return not designations.has(map.idx(c)) and (TileActions.can(self, c, "harvest") or TileActions.can(self, c, "forage"))
		"farm":
			return Farming.plot_ok(self, c) and (not plots.has(map.idx(c)) or plots[map.idx(c)].seed != tool.seed)
		"cancel":
			return blueprint_at(c) != null or designations.has(map.idx(c))   # (zones: their own Erase)
		"parking":
			return not parking.has(map.idx(c)) and Zones.valid(self, "parking", c)
		"restrict", "unrestrict", "zone_paint", "zone_erase", "debug_item", "debug_tile":
			return true
		"trap":
			return map.passable_s(c) and not traps.has(map.idx(c))
		"debug_monster":
			return map.passable_z(c)
		"debug_vehicle":
			return map.passable_s(c)
		"debug_teleport":
			return map.passable_s(c)
		"veh_new":
			return map.passable_s(c) and vehicle_at(c) == null
		"veh_autopilot":
			return map.passable_s(c) or vehicle_at(c) != null
		"defense":
			return map.passable_s(c)
	return false


func _apply_tool(cells: Array) -> void:
	var n := 0
	for c in cells:
		if not tool_valid(c):
			continue
		match tool.mode:
			"build":
				if place_blueprint(c, tool.group):
					n += 1
			"demolish", "chop", "mine", "gather":
				if designate(c, tool.mode):
					n += 1
			"cancel":
				var bp = blueprint_at(c)
				if bp != null:
					cancel_blueprint(bp)
				designations.erase(map.idx(c))
				n += 1
			"farm":
				if Farming.add_plot(self, c, str(tool.seed)):
					n += 1
			"parking":
				parking[map.idx(c)] = true
				n += 1
			"restrict":
				map.set_restricted(c, true)
			"unrestrict":
				map.set_restricted(c, false)
			"zone_paint":
				if Zones.paint(self, str(tool.get("kind", "sort")), tool.zone, c):
					n += 1
			"zone_erase":
				Zones.erase(self, str(tool.get("kind", "sort")), c)
			"debug_item":
				for inst in Power.debug_items(str(tool.id), int(tool.n)):   # (batteries full)
					map.add_item(c, inst)
			"debug_tile":
				match str(tool.kind):
					"ter":
						map.set_ter(c, tool.id)
					"furn":
						map.set_furn(c, tool.id)
					"trap":
						Devices.set_trap(self, c, tool.id, "")
					"erase":
						map.set_furn(c, "")
						traps.erase(map.idx(c))
				n += 1
			"trap":
				designate_trap(c, str(tool.item))
			"debug_monster":
				if n < 1 and tool.get("friendly", false):
					spawn_ally(str(tool.id), c, "")
					n += 1
				elif n < 1:
					var m = spawn_monster(tool.id, c, true)
					if m != null:
						horde.members.append(m)
						horde.active = true
					n += 1
			"defense":
				toggle_defense_point(c)
			"debug_teleport":
				if n < 1:
					# everyone selected (and whoever you control), side by side
					var group: Array = teleport_group()
					var spots: Array = [c]
					for r in range(1, 6):
						if spots.size() >= group.size():
							break
						for dy in range(-r, r + 1):
							for dx in range(-r, r + 1):
								var q: Vector2i = c + Vector2i(dx, dy)
								if max(abs(dx), abs(dy)) == r and map.passable_s(q) and not q in spots and (not map.has_levels() or map.same_level(q, c)):
									spots.append(q)
					for k in group.size():
						var who = group[k]
						if who.in_vehicle != null:
							who.in_vehicle.unboard(who)
						who.release_drag()
						who._cancel_job()
						who.clear_path()
						who.position = map.center(spots[min(k, spots.size() - 1)])
						who._on_floor_changed()
					n += 1
			"debug_vehicle":
				if n < 1:
					var fc: float = float(tool.get("face", -1.0))
					spawn_vehicle(str(tool.id), c, rng.randf() * TAU if fc == -1.0 else fc, int(tool.get("status", 0)), int(tool.get("fuel", 100)))
					n += 1
			"veh_new":
				if n < 1:
					new_vehicle_frame(c, str(tool.pid))
					n += 1
					set_tool({"mode": "select"})
					if hud != null and hud.has_method("open_vehicles") and not vehicles.is_empty():
						hud.open_vehicles(vehicles[-1])
			"veh_autopilot":
				if n < 1:
					var avh = tool.get("veh")
					n += 1
					set_tool({"mode": "select"})
					if avh != null and is_instance_valid(avh) and avh in vehicles:
						if avh.can_drive_to(c, 3.0):
							avh.autopilot = true
							avh.drive_to(c)
							Game.note("other", tr("The %s's autopilot takes over.") % avh.vname, Color(0.7, 0.9, 1.0))
						else:
							Game.note("other", tr("The %s cannot find a route.") % avh.vname, Color(1, 0.75, 0.5))
	if n > 0 and tool.mode == "build":
		Game.note("other", Lang.n("Placed %d blueprint: %s.", "Placed %d blueprints: %s.", n) % [n, Construction.group_name(tool.group)], Color(0.7, 0.85, 1.0))
	if n > 0 and tool.mode == "debug_tile":
		on_tile_rebuilt(cells[0])
		for c in cells:
			if not map.passable_s(c):
				for a in all_actors():
					if a.alive and a.cell() == c:
						a.position = map.center(map.nearest_passable(c))


## A stranger (neutral NPC) on or next to a tile.
func neutral_at(c: Vector2i):
	for n in neutrals:
		if is_instance_valid(n) and n.alive and max(abs(n.cell().x - c.x), abs(n.cell().y - c.y)) <= 0:
			return n
	return null


func survivor_at(p: Vector2):
	var best = null
	var bd: float = map.T * 0.7
	for s in survivors:
		var d := p.distance_to(s.position)
		if d < bd:
			bd = d
			best = s
	return best


func _unhandled_input(ev: InputEvent) -> void:
	if cutscene != null:
		return
	if map == null:
		return
	if Game.game_over:
		# (Esc still closes the game-over window and opens the menu)
		if ev.is_action_pressed("cancel") and hud != null:
			if not hud.close_menus():
				hud.open_game_menu()
		return
	var mouse := get_global_mouse_position()
	var mc: Vector2i = map.cell_at(mouse)
	if ev is InputEventMouseButton:
		var mb := ev as InputEventMouseButton
		if hud != null and hud._ctx != null and is_instance_valid(hud._ctx) and hud._ctx.visible \
				and mb.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN, MOUSE_BUTTON_MIDDLE]:
			hud._ctx_wheel(mb)   # (a menu's open: the wheel picks in it, not zooms)
			return
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			set_zoom(_zoom_step(1))
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			set_zoom(_zoom_step(-1))
		elif mb.button_index == MOUSE_BUTTON_MIDDLE:
			_pan_drag = mb.pressed
		elif Game.controlled != null and not debug_tool_on():
			if mb.button_index == MOUSE_BUTTON_LEFT:
				ctrl_lmb = mb.pressed and not (hud != null and hud.menu_just_closed())   # (a click that began on the map, not on a menu)
			return  # LMB/RMB are shoot/aim in direct control (but debug tools place)
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			if tool.mode == "select":
				if mb.pressed:
					sel_drag = true
					sel_from = mouse
					sel_to = mouse
				elif sel_drag:
					sel_drag = false
					sel_to = mouse
					var rect := sel_rect()
					if rect.size.length() * camera.zoom.x > 8.0:
						# drag-select every survivor in the box
						var picked: Array = []
						for s2 in survivors:
							if rect.grow(map.T * 0.3).has_point(s2.position):
								picked.append(s2)
						select_group(picked)
					else:
						var s = survivor_at(mouse)
						var now := Time.get_ticks_msec()
						if s != null and s == selected and now - _last_click_t < 350:
							Game.set_controlled(s)
						select(s)
						_last_click_t = now
			else:
				if mb.pressed:
					drag_start = mc
					dragging = true
				elif dragging:
					_apply_tool(tool_cells(mc))
					dragging = false
			get_viewport().set_input_as_handled()
		elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			# a vehicle is clicked where it's drawn, not by the tile it's
			# nearest to (a shopping cart between two tiles)
			var vc := vehicle_cell_under(mouse)
			if vc.x >= 0 and tool.mode == "select":
				mc = vc
			if tool.mode != "select":
				set_tool({"mode": "select"})
				if hud != null:
					hud.on_tool_cancelled()
			elif map.in_bounds(mc) and (blueprint_at(mc) != null or designations.has(map.idx(mc))):
				var sel_ok: bool = selected != null and is_instance_valid(selected)
				if not sel_ok and hud != null and hud.menu_name in ["Building", "Orders"]:
					cancel_order_at(mc)   # quick cancel while placing orders
				elif hud != null:
					hud.open_context(selected if sel_ok else null, mc)
			elif group_sel.size() > 1 and map.in_bounds(mc) and hud != null:
				hud.open_group_context(group_sel, mc)
			elif selected != null and is_instance_valid(selected) and map.in_bounds(mc) and hud != null:
				hud.open_context(selected, mc)
			elif map.in_bounds(mc) and hud != null and hud.has_free_actions(mc):
				hud.open_context(null, mc)
			else:
				select(null)
	elif ev is InputEventMouseMotion and _pan_drag:
		camera.position -= (ev as InputEventMouseMotion).relative / camera.zoom
	elif ev is InputEventMouseMotion and sel_drag:
		sel_to = mouse
	elif ev.is_action_pressed("cancel"):
		if tool.mode != "select":
			set_tool({"mode": "select"})
			if hud != null:
				hud.on_tool_cancelled()
		elif Game.controlled != null:
			Game.set_controlled(null)
		elif hud != null and hud.close_menus():
			pass
		elif selected != null or not group_sel.is_empty():
			select(null)
		elif hud != null:
			hud.open_game_menu()
	elif ev.is_action_pressed("pause"):
		Game.toggle_pause()
	elif ev.is_action_pressed("speed_1"):
		Game.set_speed(Game.speeds[0])
	elif ev.is_action_pressed("speed_2"):
		Game.set_speed(Game.speeds[1])
	elif ev.is_action_pressed("speed_3"):
		Game.set_speed(Game.speeds[2])
	elif ev.is_action_pressed("speed_4"):
		Game.set_speed(Game.speeds[3])
	elif ev.is_action_pressed("message_log"):
		if hud != null:
			hud.open_log()
	elif ev.is_action_pressed("help"):
		if hud != null:
			hud.open_help()
	elif map.has_levels() and (ev.is_action_pressed("floor_up") or ev.is_action_pressed("floor_down")):
		set_view_z(view_z + (1 if ev.is_action_pressed("floor_up") else -1))
	elif map.has_levels() and ev is InputEventKey and ev.pressed and not ev.echo and (ev.unicode == 60 or ev.unicode == 62) \
			and Game.controlled != null and is_instance_valid(Game.controlled) and not Game.paused:
		# < and >: up or down the stairs, as in Cataclysm
		Game.controlled.use_stairs(ev.unicode == 60)
	elif ev.is_action_pressed("cycle_control"):
		if survivors.size() > 0:
			var i := survivors.find(Game.controlled)
			Game.set_controlled(survivors[(i + 1) % survivors.size()])
	elif Game.controlled != null and is_instance_valid(Game.controlled):
		var s = Game.controlled
		if ev.is_action_pressed("reload"):
			if not s.start_reload():
				Game.note("other", tr("Cannot reload.") if s.has_gun() else tr("Nothing to reload."))
		elif ev.is_action_pressed("fire_mode"):
			s.cycle_fire_mode()
		elif ev.is_action_pressed("interact"):
			# (several things to do there: the menu; one: just done)
			if not Game.paused and not (s.in_vehicle == null and s.dragging == null and Vector2(mc - s.cell()).length() <= 1.6 \
					and hud != null and hud.interact_menu(s, mc)):
				s.interact(mc)
		elif ev.is_action_pressed("use_item"):
			if hud != null:
				hud.open_inventory(s)
		elif ev is InputEventKey and ev.pressed and not ev.echo and ev.is_action_pressed("throw"):
			if Game.paused:
				Game.note("other", tr("Cannot throw while paused."))
			elif s.attack_cd > 0.0:
				pass
			else:
				if Throwing.wielded_id(s) == "":
					Game.note("other", tr("Wield an item to throw it.") if s.wielded().is_empty() else tr("Too heavy to throw."))
				else:
					Throwing.throw_wielded(self, s, mc)
		elif ev.is_action_pressed("team_orders"):
			if hud != null:
				hud.open_team_orders()


var team_follow := false   # raids: "Follow me" stands until another order, whoever you control


var team_stance := ""   # "aggressive" / "defensive" while an Attack / Defend order holds


func team_order(kind: String) -> void:
	var leader = Game.controlled
	if kind in ["hold_fire", "fire_at_will"]:
		hold_fire = kind == "hold_fire"
		Game.note("combat", "%s: \"%s\"" % [leader.sname if leader else tr("You"), tr("Hold your fire!") if hold_fire else tr("Fire at will!")], Color(0.6, 0.85, 1.0))
		return
	# Attack / Defend: everyone's stance for now (until Back to work)
	if kind in ["attack", "defend"]:
		team_stance = "aggressive" if kind == "attack" else "defensive"
		var m := 0
		for s in survivors:
			if s == leader or not s.alive or (s.priorities.get("combat", 0) <= 0 and mode == "base"):
				continue
			if s.saved_stance == "":
				s.saved_stance = s.stance
			s.stance = team_stance
			m += 1
		Game.note("combat", tr("%s: \"%s\" (%d)") % [leader.sname if leader else tr("You"), tr("Attack!") if kind == "attack" else tr("Hold the line!"), m], Color(0.6, 0.85, 1.0))
		return
	if kind in ["resume", "work"]:
		team_stance = ""
		for s in survivors:
			if s.saved_stance != "":
				s.stance = s.saved_stance
				s.saved_stance = ""
	team_follow = kind == "follow" or (kind == "resume" and mode == "expedition")
	var n := 0
	for s in survivors:
		if s == leader or (s.priorities.get("combat", 0) <= 0 and mode == "base"):
			continue
		match kind:
			"follow":
				s.order = "follow"
			"stay":
				s.order = "stay"
				s.stay_cell = s.cell()
			"resume":
				s.order = "follow" if mode == "expedition" else ""
			"work":
				s.order = ""
				s.target = null
		n += 1
	var txt := {"follow": tr("Follow me!"), "stay": tr("Hold here!"), "resume": tr("Back to your posts."), "work": tr("Get to work, but keep your eyes open.")}
	Game.note("combat", Lang.n("%s: \"%s\" (%d combat survivor)", "%s: \"%s\" (%d combat survivors)", n) % [leader.sname if leader else tr("You"), txt.get(kind, kind), n], Color(0.6, 0.85, 1.0))


var _shake := 0.0   # px the view still kicks by


## A small kick of the view for a shot with this much (CBN) recoil: about
## 1 px for a 9 mm pistol, 5 for a rifle, up to 8 for heavy guns.
func shake(recoil: float) -> void:
	_shake = max(_shake, clamp(sqrt(max(recoil, 0.0)) / 8.0, 1.0, 8.0))


var floor_nodes := {}   # floor -> Node2D holding the actors on it
const SHOW_BELOW := 3    # floors seen through open air
const Z_BAND := 650      # draw order room per floor down


func _floor_node(z: int) -> Node2D:
	var n: Node2D = floor_nodes.get(z)
	if n == null:
		n = Node2D.new()
		n.name = "Floor%d" % z
		actors_node.add_child(n)
		floor_nodes[z] = n
		_apply_floor(z)
	return n


## Actors sit in their floor's node, so a floor below can be drawn shifted
## under the one on screen (and floors above hidden).
func _sort_floors() -> void:
	if not map.has_levels():
		return
	for a in all_actors():
		if not is_instance_valid(a):
			continue
		var z := level_of(a)
		if z == map.NO_Z:
			continue
		var fn := _floor_node(z)
		if a.get_parent() != fn and a.get_parent() != null:
			a.reparent(fn, false)
		elif a.get_parent() == null:
			continue


## Lowest floor drawn under the one on screen.
func lowest_shown() -> int:
	var lo: int = view_z - SHOW_BELOW
	if view_z >= 0:
		lo = max(lo, 0)   # below ground is solid from up here
	return max(lo, map.zmin)


## Tint of a floor `d` floors below the one on screen (CDDA-like: a bit
## darker and bluer with each floor down).
static func below_tint(d: int) -> Color:
	if d <= 0:
		return Color.WHITE
	return Color.WHITE.lerp(Color(0.32, 0.36, 0.5), clamp(0.4 * d, 0.0, 0.85))


func _apply_floor(z: int) -> void:
	var n: Node2D = floor_nodes.get(z)
	if n == null:
		return
	var d: int = view_z - z
	if d < 0 or z < lowest_shown():
		n.visible = false
		return
	n.visible = true
	n.position = map.level_shift_px(z, view_z)
	n.z_index = 0 if d == 0 else -Z_BAND * d + 100
	n.modulate = below_tint(d)


## The floor on screen. The camera keeps its place on the floor plan.
func set_view_z(z: int) -> void:
	if map == null or not map.has_levels():
		return
	z = clampi(z, map.zmin, map.zmax)
	if z == view_z:
		return
	var sh: Vector2 = map.level_shift_px(view_z, z)
	view_z = z
	camera.position += sh
	camera.reset_smoothing()
	renderer.set_view(z)
	if snow_layer != null:
		snow_layer.refresh()
	for fz in floor_nodes:
		_apply_floor(fz)
	_set_camera_limits()
	if lighting != null:
		lighting._draw_level()
	overlay_redraw()
	Game.view_changed.emit()


func _set_camera_limits() -> void:
	var r: Rect2i = map.level_rect(view_z) if map.has_levels() else Rect2i(0, 0, map.w, map.h)
	camera.limit_left = r.position.x * map.T
	camera.limit_top = r.position.y * map.T
	camera.limit_right = r.end.x * map.T
	camera.limit_bottom = r.end.y * map.T


## Floor an actor is on (0 on a single-floor map).
func level_of(a) -> int:
	return map.level_of(map.cell_at(a.position)) if map.has_levels() else 0


## The mouse, on this actor's floor (the same spot when another floor is on screen).
func mouse_for(a) -> Vector2:
	var m := get_global_mouse_position()
	if not map.has_levels():
		return m
	return m + map.level_shift_px(view_z, level_of(a))


## Where an actor on another floor shows on floor z's block.
func view_pos(a, z: int) -> Vector2:
	if not map.has_levels():
		return a.position
	return a.position + map.level_shift_px(level_of(a), z)


func _camera_tick(delta: float) -> void:
	# the view follows whoever you control or follow to their floor
	var lead = Game.controlled if Game.controlled != null and is_instance_valid(Game.controlled) else (follow if follow != null and is_instance_valid(follow) else null)
	if lead != null and map.has_levels():
		# when they change floors (or you start following them), the view goes along;
		# PageUp / PageDown still peek at other floors
		var lz := level_of(lead)
		if (lead != _lead or lz != _lead_z) and lz != map.NO_Z:
			set_view_z(lz)
		_lead = lead
		_lead_z = lz
	elif map.has_levels():
		_lead = null
		# the camera was put on another floor (centred on someone there)
		var cz: int = map.level_of(map.cell_at(camera.position))
		if cz != view_z and cz != map.NO_Z:
			var keep := camera.position
			set_view_z(cz)
			camera.position = keep
	if _shake > 0.0 or camera.offset != Vector2.ZERO:
		_shake = move_toward(_shake, 0.0, delta * max(_shake * 14.0, 12.0))
		camera.offset = Vector2.from_angle(randf() * TAU) * _shake / camera.zoom.x if _shake > 0.05 else Vector2.ZERO
	var s = Game.controlled
	if s != null and is_instance_valid(s):
		var look: Vector2 = (mouse_for(s) - s.position).limit_length(map.T * 4.0) * 0.25
		camera.position = camera.position.lerp(view_pos(s, view_z) + look, clamp(delta * 8.0, 0.0, 1.0))
		return
	var v := Input.get_vector("move_left", "move_right", "move_up", "move_down")
	if get_viewport().gui_get_focus_owner() is LineEdit:
		v = Vector2.ZERO
	if follow != null:
		if not is_instance_valid(follow) or not follow.alive or not follow in survivors or v != Vector2.ZERO:
			follow = null   # panning stops following
		else:
			camera.position = camera.position.lerp(view_pos(follow, view_z), clamp(delta * 6.0, 0.0, 1.0))
			return
	var fast: float = 3.0 if Input.is_key_pressed(KEY_SHIFT) else 1.0
	camera.position += v * 600.0 * fast * delta / camera.zoom.x
	if map.has_levels():
		# panning stays on this floor
		var r: Rect2i = map.level_rect(view_z)
		camera.position = camera.position.clamp(Vector2(r.position * map.T), Vector2(r.end * map.T))


# ---------------------------------------------------- survivors in and out

func entry_cell() -> Vector2i:
	if mode == "expedition":
		return base_center
	return map.nearest_passable(base_rect.position + Vector2i(base_rect.size.x / 2, base_rect.size.y - 3))


## Where people coming home appear: the map edge where the road leaves.
func arrival_cell() -> Vector2i:
	var x: int = base_rect.position.x + base_rect.size.x / 2 + rng.randi_range(-3, 3)
	return map.nearest_passable(Vector2i(x, map.lh - 2))


func drop_cell() -> Vector2i:
	return map.nearest_passable(base_center)


## Sends a survivor walking to the map edge; they leave when they get there.
func depart_survivor(s) -> void:
	if not s in survivors:
		return
	s._cancel_job()
	s.sleeping = false
	release_bed(s)
	if Game.controlled == s:
		Game.set_controlled(null)
	s.departing = true
	s.order = ""
	s.job = Jobs.LeaveJob.new(arrival_cell())
	s.job_text = tr("Setting out")


## Setting out with a vehicle: everyone gets in (one at the wheel), or one
## of them pulls the cart; whoever doesn't fit walks. The driver takes it to
## the map edge (Vehicle.trip), and it goes with them.
func depart_with_vehicle(members: Array, vh, mode_: String) -> void:
	var dest := arrival_cell()
	var k := 0
	# driving off: the best driver at the wheel (unless one of them already is)
	var order: Array = members
	if mode_ == "drive" and not (vh.driver != null and vh.driver in members):
		order = by_driving(members)
	for s in order:
		if not s in survivors:
			continue
		s._cancel_job()
		s.sleeping = false
		release_bed(s)
		if Game.controlled == s:
			Game.set_controlled(null)
		if s.in_vehicle != null and s.in_vehicle != vh:
			s.in_vehicle.unboard(s)
		s.departing = true
		s.order = ""
		var role := "walk"
		if mode_ == "drive":
			role = "drive" if k == 0 else "board"
		elif mode_ == "drag" and k == 0:
			role = "drag"
		if s.in_vehicle == vh:
			# already in it: the one at the wheel drives
			role = "drive" if vh.driver == s else "board"
		s.job = Jobs.VehicleLeaveJob.new(vh, role, dest)
		if s.in_vehicle == vh:
			s.job.boarded = true
		s.job_text = s.job.label
		k += 1
	vh.trip = {"members": members.duplicate(), "dest": dest, "mode": mode_, "t": 0.0}


## Setting out failed (no way out for the vehicle): the group is called back.
func vehicle_trip_failed(vh) -> void:
	vh.trip = {}
	vh.ai = {"goal": Vector2i(-1, -1)}
	if expl == null:
		return
	for g in expl.groups.duplicate():
		if g.get("veh") == vh:
			expl.recall(g)


## A vehicle setting out reached the map edge: it and whoever is in it (or
## pulling it) leave with their group.
func vehicle_departed(vh, skip = null) -> void:
	if not vh in vehicles:
		return
	var who: Array = vh.riders.keys()
	for r in who:
		vh.unboard(r)
	var puller = vh.dragger
	if puller != null:
		puller.dragging = null
		vh.dragger = null
	if vh.towing != null and is_instance_valid(vh.towing):
		var tw = vh.towing
		vh.towing = null
		tw.tow_by = null   # (setting out, whatever it towed is untied and stays home)
	vh.trip = {}
	vh.ai = {}
	var d: Dictionary = vh.to_data()
	d.riders = []
	d.erase("drag")
	if expl != null:
		for g in expl.groups:
			if g.get("veh") == vh:
				g.erase("veh")
				g["veh_data"] = [d]
	remove_vehicle(vh)
	for r in who:
		if r.departing:
			detach_survivor(r)
	if puller != null and puller.departing and puller != skip:
		detach_survivor(puller)


## Puts a vehicle (data) down near a tile, on open ground: home from a raid,
## or arriving at one.
func park_vehicle_near(d: Dictionary, c: Vector2i, face: float = -PI / 2.0):
	var tmp = Vehicle.new()
	tmp.from_data(d)
	var ms: Array = []
	for p in tmp.parts:
		if not p.mount in ms:
			ms.append(p.mount)
	tmp.free()
	for r in range(0, 30):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var q: Vector2i = c + Vector2i(dx, dy)
				if not map.in_bounds(q):
					continue
				var ok := true
				for m in ms:
					var pt: Vector2 = map.center(q) + Vector2(m.x, m.y).rotated(face) * map.T
					var mc := Vector2i(floori(pt.x / map.T), floori(pt.y / map.T))
					if not map.in_bounds(mc) or map.move_cost_raw(mc) <= 0 or vehicle_at(mc) != null or map.has_furn(mc) or (map.has_levels() and map.level_of(mc) != 0):
						ok = false
						break
				if ok:
					return add_vehicle_data(d, map.center(q), face)
	return add_vehicle_data(d, map.center(c), face)   # (nowhere clear: as close as it gets)


## Somewhere in the parking zone this vehicle fits (every tile of it in the
## zone, clear, nothing else parked there) and can drive to: [spot tile
## (its middle), facing] or [].
func find_parking(vh) -> Array:
	var own: Dictionary = Zones.parking_cells_for(self, vh)   # (its own zone, if it has one)
	var r := _find_parking_in(vh, own)
	# (too big for its zone: any zone it fits in, else none)
	if r.is_empty() and own != parking:
		r = _find_parking_in(vh, parking)
	return r


## [spot tile (its middle), facing, the tile its origin goes on] in these
## zone tiles, or [].
func _find_parking_in(vh, zone: Dictionary) -> Array:
	var parking_: Dictionary = zone
	if parking_.is_empty() or vh.parts.is_empty():
		return []
	var st: Dictionary = vh.stats()
	var ms: Array = vh.mounts()
	var midl := Vector2((st.xmin + st.xmax) * 0.5, (st.ymin + st.ymax) * 0.5)
	var from: Vector2 = vh.center_point()
	var cands: Array = parking_.keys()
	cands.sort_custom(func(a, b): return map.center(map.cell_of_idx(a)).distance_squared_to(from) < map.center(map.cell_of_idx(b)).distance_squared_to(from))
	var tried := 0
	for i in cands:
		var q: Vector2i = map.cell_of_idx(int(i))
		for face in [-PI / 2.0, PI / 2.0, 0.0, PI]:
			var ok := true
			for m in ms:
				var pt: Vector2 = map.center(q) + Vector2(m.x, m.y).rotated(face) * map.T
				var mc := Vector2i(floori(pt.x / map.T), floori(pt.y / map.T))
				if not map.in_bounds(mc) or not parking_.has(map.idx(mc)):
					ok = false
					break
				var o = vehicle_at(mc)
				if (o != null and o != vh) or (map.move_cost_raw(mc) <= 0 and not map.rammable(mc)) or map.has_furn(mc):
					ok = false
					break
			if not ok:
				continue
			var c: Vector2 = map.center(q) + midl.rotated(face) * map.T
			var spot := Vector2i(floori(c.x / map.T), floori(c.y / map.T))
			tried += 1
			if vh.can_drive_to(spot, 1.0):
				return [spot, face, q]
			if tried > 12:
				return []
	return []


## Home from a raid: the vehicle goes to the parking zone, driven by one of
## the crew (the rest ride along), or pulled there if it's a cart. Once it's
## there they get out and unload it. Returns the crew still free.
func park_home(vh, crew: Array) -> Array:
	var spot: Array = find_parking(vh)
	if spot.is_empty() or crew.is_empty():
		return crew
	if vh.drivable():
		var left: Array = crew.duplicate()
		var drv = left.pop_front()
		var si: int = vh.free_seat(true)
		if si < 0:
			return crew
		vh.board(drv, si, true)
		while not left.is_empty():
			var ps: int = vh.free_seat(false)
			if ps < 0:
				break
			vh.board(left.pop_front(), ps, false)
		vh.home = {"spot": spot[0], "t": 0.0, "at": spot[2], "face": spot[1]}
		vh.drive_to(spot[0], 4.0, 1.2)
		Game.note("other", tr("%s drives the %s to the parking zone.") % [drv.sname, vh.vname], Color(0.7, 0.85, 1.0))
		return left
	if vh.draggable():
		var pl = crew[0]
		pl.start_drag(vh)
		pl.give_order(Jobs.OrderJob.new("goto", spot[0]))
		vh.home = {"spot": spot[0], "t": 0.0, "cart": true, "at": spot[2], "face": spot[1]}
		return crew.slice(1)
	return crew


## A vehicle's cargo out onto the ground beside it (haulers take it to storage).
func unload_vehicle(vh) -> int:
	var n := 0
	for p in vh.parts:
		if p.items.is_empty():
			continue
		var at: Vector2i = _beside_vehicles(vh.mount_cell(p.mount))
		map.add_items(at, p.items)
		n += p.items.size()
		p.items = []
	vh.dirty()
	return n


## Leaving a raid: the vehicles that go home with the party. Those they
## came in (if they still go, or can be pulled), any they're sitting in or
## pulling, and what those tow.
func vehicles_to_take() -> Array:
	var out: Array = []
	# (ints: after loading a save they came back as floats, and the car
	# you came in was left behind)
	var mine: Array = party_vehicle_uids()
	var clear: bool = site_clear()
	for vh in vehicles:
		var take := false
		# what they came in goes home with them by itself once the
		# place is clear of monsters (else someone has to drive or pull it)
		if int(vh.uid) in mine and clear and (vh.drivable() or vh.draggable()):
			take = true
		for r in vh.riders:
			if r in survivors:
				take = take or vh.drivable()
		if vh.dragger != null and vh.dragger in survivors:
			take = true
		if take and not vh in out:
			out.append(vh)
			if vh.towing != null and is_instance_valid(vh.towing) and not vh.towing in out:
				out.append(vh.towing)
	return out


## The uids of the vehicles the party came in.
func party_vehicle_uids() -> Array:
	return site.get("party_vehicles", []).map(func(u): return int(u))


## No monster threat left on a raid map.
func site_clear() -> bool:
	return monsters.filter(func(m): return is_instance_valid(m) and m.alive and m.is_threat()).is_empty()


## What they came in that stays behind (monsters about, nobody at the wheel).
func party_vehicles_left() -> Array:
	var take: Array = vehicles_to_take()
	var mine: Array = party_vehicle_uids()
	return vehicles.filter(func(vh): return int(vh.uid) in mine and not vh in take)


## The vehicles with these uids (from vehicles_to_take's data).
func vehicles_to_take_list(datas: Array) -> Array:
	var ids: Array = datas.map(func(d): return int(d.get("uid", 0)))
	return vehicles.filter(func(vh): return int(vh.uid) in ids)


## Takes a survivor out of this world (scouting, travelling, switching worlds).
## How many of `id` there are to build or craft with: lying around, and
## out on a raid also in the party's packs.
## Everything of an item the colony has: on the ground and in storage,
## carried and worn, and in the vehicles' cargo (on a raid: the party's).
func owned_count(id: String) -> int:
	var n: int = map.total_count(id)
	for s in survivors:
		if s.alive and not s.hostile:
			for it in s.inventory + s.worn:
				n += Supplies.units(it, id)
	for vh in vehicles:
		if is_instance_valid(vh) and not vh.get("bandit"):
			for it in vh.cargo_items():
				n += Supplies.units(it, id)
	return n


func stock_count(id: String) -> int:
	var n: int = map.total_free(id)
	if mode == "expedition":
		for s in survivors:
			n += s.pack_count(id)
	return n


## `leaving`: they walked off the map setting out (the leave job has
## already cleared `departing` by the time this deferred call runs).
func detach_survivor(s, leaving := false) -> void:
	if not s in survivors:
		return
	if s.in_vehicle != null and is_instance_valid(s.in_vehicle):
		s.in_vehicle.unboard(s)
	s.in_vehicle = null
	if s.dragging != null and is_instance_valid(s.dragging):
		var cart = s.dragging
		if (s.departing or leaving) and not cart.trip.is_empty() and s in cart.trip.get("members", []):
			s.dragging = null
			cart.dragger = s
			vehicle_departed(cart, s)
		else:
			s.release_drag()
	s.dragging = null
	s.departing = false
	s._cancel_job()
	s.sleeping = false
	s.clear_path()
	release_bed(s)
	if Game.controlled == s:
		Game.set_controlled(null)
	if selected == s:
		select(null)
	for bp in blueprints:
		if bp.builder == s:
			bp.builder = null
	for b in batches:
		if b.worker == s:
			b.worker = null
	for k in designations:
		if designations[k].get("worker") == s:
			designations[k].worker = null
	survivors.erase(s)
	if s.get_parent() != null:
		s.get_parent().remove_child(s)
	Game.survivors_changed.emit()


func attach_survivor(s, c: Vector2i) -> void:
	s.world = self
	s.position = map.center(map.nearest_passable(c))
	s.clear_path()
	s.job = null
	s.job_text = ""
	s.target = null
	s.defense_cell = Vector2i(-1, -1)
	s.on_expedition = mode == "expedition"
	s.order = "follow" if mode == "expedition" else ""
	actors_node.add_child(s)
	list_survivor(s)
	Game.survivors_changed.emit()


func add_survivor(data: Dictionary):
	var s := Survivor.new()
	s.setup(self, data, map.center(entry_cell()))
	actors_node.add_child(s)
	list_survivor(s)
	Game.survivors_changed.emit()
	return s


## Into the survivor list where they were (list_order: back from a trip,
## the party goes back to its places), or at the end if they're new.
func list_survivor(s) -> void:
	if s in survivors:
		return
	if float(s.list_order) < 0.0:
		var top := -1.0
		for o in survivors:
			top = maxf(top, float(o.list_order))
		s.list_order = top + 1.0
	var at: int = survivors.size()
	for i in survivors.size():
		if float(survivors[i].list_order) > float(s.list_order):
			at = i
			break
	survivors.insert(at, s)


## After the list was reordered by hand: everyone's place is where they are
## now (the ones away keep theirs, so they come back in between).
func renumber_survivors() -> void:
	# keep the new order, fitting the gaps the away ones leave
	var away: Array = []
	if expl != null:
		for g in expl.groups:
			for s in g.members:
				if is_instance_valid(s) and not s in survivors:
					away.append(float(s.list_order))
	away.sort()
	var used := {}
	for f in away:
		used[f] = true
	var k := 0.0
	for s in survivors:
		while used.has(k):
			k += 1.0
		s.list_order = k
		k += 1.0


## A hostile joiner shows their true colours: grabs valuables and runs for the edge.
func betray(s) -> void:
	detach_survivor(s)
	s.hostile = true
	s.faction = "hostile"
	actors_node.add_child(s)
	hostiles.append(s)
	var stolen: PackedStringArray = []
	var cands: Array = []
	for i in map.items:
		for it in map.items[i]:
			cands.append([Content.item_value(it.id, it.n), map.cell_of_idx(i), it.id, it.n])
	cands.sort_custom(func(a, b): return a[0] > b[0])
	for c in cands:
		if stolen.size() >= int(Content.balance().get("joiner", {}).get("steal_items", 3)):
			break
		var k: int = s.can_take(c[2], c[3])
		if k <= 0:
			continue
		for it in map.take(c[1], c[2], k):
			s.inventory_add(it)
		stolen.append(Content.item_name(c[2], k))
	Game.note("combat", tr("%s betrays the colony, grabs %s and flees!") % [s.sname, ", ".join(stolen) if stolen.size() > 0 else tr("what they can")], Color(1, 0.4, 0.3))
	if Game.speed > 1:
		Game.set_speed(1)


## An NPC (not one of yours) at `c`: "bandit" (hostile) or "neutral".
func add_npc(data: Dictionary, c: Vector2i, kind: String):
	var s := Survivor.new()
	s.setup(self, data, map.center(c))
	s.npc_kind = kind
	s.hostile = kind == "bandit"
	s.faction = "hostile" if s.hostile else "neutral"
	s.stance = "aggressive"
	actors_node.add_child(s)
	if s.hostile:
		hostiles.append(s)
	else:
		neutrals.append(s)
	return s


## A bandit made it off the map: they and what they carried are gone.
func npc_escaped(s) -> void:
	hostiles.erase(s)
	if s.get_parent() != null:
		s.get_parent().remove_child(s)
	s.queue_free()
	if int(s.npc.get("stolen", 0)) > 0:
		Game.note("combat", tr("%s got away with what they stole.") % s.sname, Color(1, 0.55, 0.4))
	else:
		Game.note("events", tr("%s has gone.") % s.sname, Color(0.85, 0.8, 0.7))
	if mode == "base":
		events.bandit_gone()


## A stranger attacked by one of yours turns on you.
func npc_turns_hostile(s) -> void:
	if s.npc_kind != "neutral":
		return
	neutrals.erase(s)
	s.npc_kind = "bandit"
	s.hostile = true
	s.faction = "hostile"
	s.npc["leaving"] = true   # fights back, then gets away
	hostiles.append(s)
	Game.note("combat", tr("%s fights back!") % s.sname, Color(1, 0.5, 0.4))


## A stranger agrees to join: one of yours from now on (and comes home with the party).
func recruit_npc(s) -> void:
	Sfx.event("survivor_joins")
	Sfx.speech(s)
	neutrals.erase(s)
	s.npc_kind = ""
	s.npc = {}
	s.hostile = false
	s.faction = "survivor"
	s.target = null
	var tf: Dictionary = load("res://scripts/game/professions.gd").tasks_for(s.skills)
	for k in tf:
		s.priorities[k] = int(tf[k])
	s.stance = "defensive"
	survivors.append(s)
	if mode == "expedition":
		s.on_expedition = true
	Game.survivors_changed.emit()


func hostile_escaped(s) -> void:
	hostiles.erase(s)
	if s.get_parent() != null:
		s.get_parent().remove_child(s)
	s.queue_free()
	Game.note("combat", tr("%s got away with the loot.") % s.sname, Color(1, 0.55, 0.4))


# ------------------------------------------------------------ expeditions

var _bt := 0
var _btimes := {}


func _btime(what: String) -> void:
	var now := Time.get_ticks_msec()
	_btimes[what] = now - _bt
	_bt = now


func build_expedition(loc: Dictionary, party: Array, vdatas: Array = []) -> void:
	mode = "expedition"
	rng.randomize()
	var wild := str(loc.get("wild", ""))
	var info: Dictionary
	var mem: Dictionary = loc.get("memory", {})
	if not mem.is_empty():
		# been here before: as the party left it (monsters come back fresh)
		map = load("res://scripts/game/save_game.gd").map_from(self, mem)
		map._region_dirty = true
		info = {"rect": mem.base_rect, "entry": mem.base_center, "spawns": mem.get("spawns", []), "omts": mem.get("omts", []), "road": mem.get("road", Rect2i())}
	else:
		map = MapData.new()
		if wild != "":
			var sz: Vector2i = WildMap.size()
			map.setup(sz.x, sz.y, Content.tileset.T)
			info = WildMap.build(map, wild, rng)
			if str(loc.get("extra", "")) != "":
				MapExtras.build(map, loc, info, rng)   # a crashed helicopter, a roadblock…
		else:
			var p := ExpMap.plan(loc, rng)
			map.setup(p.size.x, p.size.y, Content.tileset.T, int(p.get("zmin", 0)), int(p.get("zmax", 0)))
			_bt = Time.get_ticks_msec()
			info = ExpMap.build(map, p, rng)
			_btime("mapgen")
	base_rect = info.rect
	base_center = info.entry
	if mem.is_empty():
		_clear_exit_ring()
	_btime(tr("exit ring"))
	_setup_nodes()
	_btime("nodes")
	if not mem.is_empty():
		fields.cells = mem.get("fields", {}).duplicate(true)
		for fk in fields.cells.keys():
			fields._sync_hazard(int(fk))
		traps = mem.get("traps", {}).duplicate(true)
	horde = Horde.new(self)
	grid = Grid.new(self)
	if not mem.is_empty() and mem.has("grid"):
		grid.from_data(mem.grid)
	var k := 0
	for s in party:
		attach_survivor(s, base_center + Vector2i(k - party.size() / 2, 0))
		k += 1
	for vd in mem.get("vehicles", []):
		add_vehicle_data(vd)   # left here last time
	# what they came in: parked on the road by where they arrive
	var mine: Array = []
	var road: Rect2i = info.get("road", Rect2i())
	var vi := 0
	for vd in vdatas:
		var at: Vector2i = Vector2i(base_center.x - 8 - vi * 9, road.position.y + 2 if road.size.x > 0 else base_center.y)
		var vh = park_vehicle_near(vd, at, 0.0)
		if vh != null:
			mine.append(vh.uid)
		vi += 1
	var _x: Dictionary = Content.balance().get("exploration", {})
	var km: float = float(loc.get("distance_km", 3.0))
	site = {"loc": loc, "start": Game.time, "waves": 0, "cleared": false, "wild": wild != "", "party_vehicles": mine, "road": info.get("road", Rect2i()),
		"attention": 0.0, "spawns": info.spawns.duplicate(true), "omts": info.get("omts", []).duplicate(true)}
	_btime("party")
	_populate_site(loc, info, wild, km, mem.is_empty())
	_btime("populate")
	if mem.is_empty():
		_place_site_vehicles(info)
		_place_extra_bits(info)
	_btime("vehicles")
	# the same sky as at home
	var bw = Game.base_world
	if bw != null and is_instance_valid(bw) and bw != self and bw.env != null:
		for ek in ["weather", "temperature", "next_change", "day_offset", "_day", "snow", "_last_t", "cal_offset"]:
			env.set(ek, bw.env.get(ek))
	if mem.is_empty():
		NpcAi.maybe_stranger(self, loc)   # first visit only: they're gone if you come back
	_update_daylight()
	if lighting != null:
		lighting.rescan()
		lighting.update_now()
	_btime("lighting")
	start_fog(mem.get("fog_seen", null) if not mem.is_empty() else null)
	_btime("fog")
	# the walkable areas and the stair graph, now (while it loads) rather
	# than when the first monster sets off up the stairs after the party
	map.prewarm_paths()
	_btime("paths")
	if OS.get_cmdline_user_args().has("--buildtimes"):
		print("[site build] ", _btimes)
	camera.position = map.center(base_center)
	Game.survivors_changed.emit()
	var again := "" if mem.is_empty() else tr(" again. The dead have wandered back in")
	if wild != "":
		Game.note("events", tr("The party reaches the %s%s.") % [loc.name.to_lower(), again], Color(0.9, 0.85, 0.65))
	else:
		Game.note("events", tr("The party reaches the %s%s.") % [loc.name, again], Color(0.9, 0.85, 0.65))
	if party.size() > 0:
		Game.set_controlled(party[0])


## CBN static spawns (Spawns): what the mapgen places, each overmap tile's
## own spawns (labs: lots), the overmap special's group, and the streets
## round a town building. Then distance: more of them (and more evolved, in
## _site_spawn) the further out it is.
func _populate_site(loc: Dictionary, info: Dictionary, wild: String, km: float, first := true) -> void:
	Spawns.now_season = env.season() if env != null else ""
	Spawns.now_hour = Game.hour_of_day()
	var x: Dictionary = Content.balance().get("exploration", {})
	_max_mon = int(x.get("max_monsters", 50))
	if map.has_levels():
		_max_mon = mini(_max_mon + int(x.get("max_monsters_per_floor", 25)) * (map.zmax - map.zmin), int(x.get("max_monsters_cap", 140)))
	var far: float = 1.0 + km * float(x.get("danger_per_km", 0.06))
	var jobs_: Array = []   # [group, budget, Callable -> cell]
	# what the mapgen places (every floor)
	for req in info.spawns:
		var who := str(req[1])
		if req.size() > 4 and req[4]:
			var area: Rect2i = req[3]
			jobs_.append([who, int(req[2]), func(): return _cell_in(area)])
		else:
			var c0: Vector2i = req[0]
			for i in int(req[2]):
				jobs_.append([who, 1, func(): return c0])
	# each overmap tile's own static spawns
	for om in info.get("omts", []):
		var sp := Spawns.oter_spawns(str(om[1]))
		var bud := Spawns.oter_budget(sp, rng)
		if bud > 0:
			var r: Rect2i = om[0]
			jobs_.append([str(sp.group), bud, func(): return _cell_in(r)])
	# the overmap special's group, inside it
	var sp2 = Content.overmap_specials.get(str(loc.get("key", "")), {}).get("spawns", {})
	if typeof(sp2) == TYPE_DICTIONARY and loc.get("kind", "") == "special" and not sp2.is_empty() and rng.randf() * 100.0 < float(sp2.get("chance", 100)) * Spawns.spawn_density():
		var pop = sp2.get("population", [2, 6])
		var budget: int = rng.randi_range(int(pop[0]), int(pop[pop.size() - 1])) if typeof(pop) == TYPE_ARRAY else int(pop)
		var lab: bool = loc.get("lab", false)
		jobs_.append([str(sp2.get("group", "GROUP_ZOMBIE")), budget, func(): return _random_inside_cell(lab)])
	if wild != "":
		# the wild's own overmap spawns, tile by tile (CBN forest, field,
		# swamp: GROUP_FOREST / GROUP_SWAMP animals)
		var oter: String = {"forest": "forest_thick" if rng.randf() < 0.3 else "forest", "field": "field", "swamp": "forest_water"}.get(wild, "")
		var nomt := int(WildMap.cfg().get("size_omt", 3))
		if oter != "":
			for ox in nomt:
				for oy in nomt:
					var spw := Spawns.oter_spawns(oter)
					var bw := Spawns.oter_budget(spw, rng)
					if bw > 0:
						var rr := Rect2i(Vector2i(WildMap.MARGIN, WildMap.MARGIN) + Vector2i(ox, oy) * WildMap.OMT, Vector2i(WildMap.OMT, WildMap.OMT)).intersection(Rect2i(0, 0, map.w, map.h))
						jobs_.append([str(spw.group), bw, func(): return _cell_in(rr)])
		var wz: Array = x.get("wild", {}).get("zombies", [0, 3])
		jobs_.append(["GROUP_ZOMBIE", rng.randi_range(int(wz[0]), int(wz[1])), func(): return _random_site_cell()])
	elif loc.get("kind", "special") != "special":
		# the streets round a town building (CBN roads: one_in(2) at the
		# place's density), and the dead indoors
		var dens := Spawns.density(loc)
		for t in Locations.ground(loc.tiles):
			if rng.randi_range(1, int(x.get("street_chance", 2))) == 1:
				jobs_.append(["GROUP_ZOMBIE", Spawns.place_budget(dens, rng), func(): return _random_site_cell()])
	var n := 0
	var tally := {}
	jobs_.shuffle()   # if the place holds more than the cap, every part still gets some
	for j in jobs_:
		var budget := Spawns.roll_remainder(float(j[1]) * far, rng)
		while budget > 0:
			var r := Spawns.pick(str(j[0]), rng)
			budget -= int(r.cost)
			if str(r.id) == "" or not _spawnable_type(str(r.id)):
				continue
			if _animal_type(str(r.id)) and not first:
				continue   # the wildlife was here the first time; the dead come back
			var c: Vector2i = j[2].call()
			for k in int(r.n):
				if _site_spawn(str(r.id), c, false, km):
					n += 1
					tally[str(j[0])] = tally.get(str(j[0]), 0) + 1
	site["static_spawns"] = n
	if Settings.debug_mode:
		print("[site] %s: %d monsters (cap %d) %s, density %.2f" % [loc.get("name", "?"), n, _max_mon, str(tally), Spawns.density(loc) if wild == "" else 0.0])


## A map extra's fields (blood, webs, smoke) and people (bandits holding a
## roadblock), once the map is set up.
func _place_extra_bits(info: Dictionary) -> void:
	for f in info.get("fields", []):
		if map.in_bounds(f[0]) and fields != null:
			fields.add(f[0], str(f[1]), int(f[2]))
	for e in info.get("npcs", []):
		var d: Dictionary = NpcAi.make(str(e[1]), rng)
		add_npc(d, map.nearest_passable(e[0]), str(e[2]))


## The vehicles a raid map starts with: what CBN's mapgen parks there
## (parking lots, garages, driveways), and now and then one on the road.
func _place_site_vehicles(info: Dictionary) -> void:
	var cfgv: Dictionary = VParts.cfg()
	var n := 0
	for e in info.get("vehicles", []):
		var vid: String = VParts.pick_from_group(str(e[1]), rng)
		# (a map extra's wreck: a crashed helicopter or plane lies there too)
		if vid == "" or (not VParts.land_vehicle(vid) and not (e.size() > 5 and e[5] == "wreck")):
			continue
		if _try_vehicle(vid, e[0], deg_to_rad(float(e[2])), int(e[4]), int(e[3])) != null:
			n += 1
	var road: Rect2i = info.get("road", Rect2i())
	if road.size.x > 0 and rng.randf() < float(cfgv.get("road_vehicle_chance", 0.5)):
		for tries in 6:
			var grp: String = ["city_vehicles", "highway", "parkinglot"][rng.randi() % 3]
			var vid: String = VParts.pick_from_group(grp, rng)
			if vid == "" or not VParts.land_vehicle(vid):
				continue
			# (not on top of the party, nor where their own vehicles go: to
			# the west of where they arrive)
			var x: int = rng.randi_range(base_center.x + 7, road.end.x - 4)
			if x <= base_center.x + 6:
				x = rng.randi_range(road.position.x + 4, maxi(road.position.x + 4, base_center.x - 30))
			var east: bool = rng.randf() < 0.5
			var y: int = road.position.y + (3 if east else 1)
			if _try_vehicle(vid, Vector2i(x, y), 0.0 if east else PI, 1 if rng.randf() < 0.5 else -1, -1) != null:
				n += 1
				break
	if Settings.debug_mode and n > 0:
		print("[site] %d vehicles" % n)


## A vehicle if it fits (not into walls or other vehicles), else null.
func _try_vehicle(vid: String, c: Vector2i, face: float, status: int, fuel: int):
	var bad := 0
	var tot := 0
	for p in VParts.proto_parts(vid):
		tot += 1
		var pt: Vector2 = map.center(c) + Vector2(p.mount.x, p.mount.y).rotated(face) * map.T
		var q := Vector2i(floori(pt.x / map.T), floori(pt.y / map.T))
		if not map.in_bounds(q) or (map.has_levels() and map.level_of(q) != map.level_of(c)) or vehicle_at(q) != null:
			return null
		if map.move_cost_raw(q) <= 0:
			bad += 1
	if tot == 0 or bad > tot / 10:
		return null
	var vh = spawn_vehicle(vid, c, face, status, fuel)
	# CBN: most cars you find are locked (a security system on some)
	if vh != null and rng.randf() < float(VParts.cfg().get("locked_chance", 0.55)):
		VSys.lock_up(vh)
	return vh


## A walkable spot on the floor of a rectangle (an overmap tile, a mapgen area).
func _cell_in(r: Rect2i) -> Vector2i:
	for i in 30:
		var c := Vector2i(rng.randi_range(r.position.x, r.end.x - 1), rng.randi_range(r.position.y, r.end.y - 1))
		if map.passable_s(c) and not map.no_floor(c):
			return c
	return r.get_center()


func _random_site_cell() -> Vector2i:
	for i in 40:
		var c := Vector2i(rng.randi_range(base_rect.position.x, base_rect.end.x - 1), rng.randi_range(base_rect.position.y, base_rect.end.y - 1))
		if map.passable_z(c) and Vector2(c - base_center).length() > 14.0:
			return c
	return map.nearest_passable(base_rect.get_center())


## Spawns a monster or a pick from a monster group, if it is a hostile
## zombie-type monster within today's difficulty (animals come with hunting later).
var _max_mon := 50


## A walkable spot inside the place: under a roof or off the ground floor
## (underground only, for labs). Falls back to anywhere on the site.
func _random_inside_cell(underground: bool) -> Vector2i:
	var zs: Array = map.levels() if map.has_levels() else [0]
	if underground:
		zs = zs.filter(func(z): return z < 0)
		if zs.is_empty():
			zs = [0]
	# a floor at random (each as likely), then a spot on it
	zs = zs.duplicate()
	zs.shuffle()
	for z in zs:
		for i in 60:
			var lc := Vector2i(rng.randi_range(base_rect.position.x, base_rect.end.x - 1), rng.randi_range(base_rect.position.y, base_rect.end.y - 1))
			var c: Vector2i = map.at(lc, z) if map.has_levels() else lc
			if map.passable_s(c) and (z != 0 or map.indoors(c)) and not map.no_floor(c):
				return c
	return _random_site_cell()


func _site_spawn(who: String, c: Vector2i, hunt: bool, km: float) -> bool:
	var x: Dictionary = Content.balance().get("exploration", {})
	if monsters.size() >= max(_max_mon, int(x.get("max_monsters", 50))):
		return false
	var id := who
	var h: Dictionary = Content.balance().get("horde", {})
	var cap: float = float(h.get("max_difficulty_base", 6.5)) + float(h.get("max_difficulty_per_day", 2.5)) * Game.days_since_arrival() + km * float(x.get("difficulty_per_km", 0.6))
	if not Content.monsters.has(id):
		var g: Dictionary = Content.monster_groups.get(who, Content.monster_groups.get("GROUP_ZOMBIE", {}))
		var pool := {}
		for e in g.get("monsters", []):
			var mid := str(e.get("monster", ""))
			if Content.monsters.has(mid) and _hostile_type(mid) and Content.monster_difficulty(mid) <= cap and float(Content.monsters[mid].get("hp", 1)) >= 10.0:
				pool[mid] = pool.get(mid, 0) + max(1, int(e.get("freq", 1)))
		if pool.is_empty():
			var d := str(g.get("default", "mon_zombie"))
			if not Content.monsters.has(d) or not _hostile_type(d):
				return false
			id = d
		else:
			id = Content.weighted_pick(pool, rng)
	if not _spawnable_type(id) or Content.monster_blocked(id):
		return false
	if Vector2(c - base_center).length() < 10.0 and not hunt:
		c = _random_site_cell()
	id = MonsterSpecials.evolve(id, MonsterSpecials.days_since_start() + km * 0.5, rng)
	var at: Vector2i = map.nearest_passable(c)
	if map.has_levels() and not map.same_level(at, c):
		return false   # buried in rock: no room on that floor
	spawn_monster(id, at, hunt)
	return true


## Raids have the dead, ferals and what guards labs (robots, blobs, mutants);
## animals come with hunting later.
## Animals (CBN ANIMAL flag) that walk: not fish or anything that lives in water.
func _animal_type(id: String) -> bool:
	var m: Dictionary = Content.monsters.get(id, {})
	var fl := Content.as_array(m.get("flags", []))
	return "ANIMAL" in fl and not "AQUATIC" in fl and not "FISH" in Content.as_array(m.get("species", []))


func _spawnable_type(id: String) -> bool:
	return _hostile_type(id) or _animal_type(id)


func _hostile_type(id: String) -> bool:
	var m: Dictionary = Content.monsters.get(id, {})
	var sp := Content.as_array(m.get("species", []))
	var fac := str(m.get("default_faction", ""))
	if "ZOMBIE" in sp or fac.contains("zombie") or fac == "feral":
		return true
	return fac in ["science", "defense_bot", "blob", "nether", "mutant"] or ("MUTANT" in sp and fac == "factionless")


func _raid_cfg() -> Dictionary:
	return Content.balance().get("exploration", {}).get("raid_noise", {})


## Noise on a raid (weighted like the base's: (volume/50)^1.5, 25% indoors,
## times raid_noise.noise_mult). Only noise brings more of them: a silent
## party draws nobody.
func site_noise(volume: float, muffled: bool) -> void:
	if site.is_empty() or volume <= 0.0:
		return
	var h: Dictionary = Content.balance().get("horde", {})
	var w: float = pow(volume / float(h.get("noise_ref", 50.0)), float(h.get("noise_exponent", 1.5))) * float(_raid_cfg().get("noise_mult", 1.0))
	if muffled:
		w *= float(h.get("muffled_mult", 0.25))
	site.attention = float(site.get("attention", 0.0)) + w


## Chance per game hour of a wave at the site's current attention.
func wave_chance_per_hour() -> float:
	var r := _raid_cfg()
	var a: float = float(site.get("attention", 0.0))
	if a < float(r.get("min_attention", 0.3)):
		return 0.0
	return 1.0 - exp(-a * float(r.get("chance_per_attention_hour", 0.08)))


## For the HUD: how much noise the party has made here.
func site_noise_name() -> String:
	var a: float = float(site.get("attention", 0.0))
	var lv: Array = _raid_cfg().get("levels", [0.3, 4.0, 12.0])
	if a < float(lv[0]):
		return tr("Quiet")
	if a < float(lv[1]):
		return tr("Noticed")
	if a < float(lv[2]):
		return tr("Loud")
	return tr("Very loud")


func _site_tick(dt: float) -> void:
	if site.is_empty():
		return
	var x: Dictionary = Content.balance().get("exploration", {})
	var r := _raid_cfg()
	if not site.cleared and monsters.all(func(m): return m.animal and not m.is_threat()):
		site.cleared = true
		Game.note("events", tr("The area is clear. Loot freely."), Color(0.6, 1, 0.6))
	var gs: float = dt * Game.clock_scale   # game seconds
	var a: float = float(site.get("attention", 0.0))
	var hl: float = float(r.get("half_life_minutes", 60.0)) * 60.0
	if hl > 0.0:
		a *= pow(0.5, gs / hl)
	site.attention = a
	if rng.randf() >= 1.0 - pow(1.0 - wave_chance_per_hour(), gs / 3600.0):
		return
	# a wave: bigger the louder it's been (and the further out)
	site.waves += 1
	var km := float(site.loc.get("distance_km", 3.0))
	var size: float = (float(r.get("size_base", 2.0)) + float(r.get("size_per_sqrt_attention", 0.9)) * sqrt(a)) * (1.0 + km * float(x.get("danger_per_km", 0.06)))
	if site.get("wild", false):
		size *= 0.5
	var n: int = clampi(Spawns.roll_remainder(size, rng), 1, int(r.get("max_wave", 24)))
	site.attention = a * float(r.get("after_wave", 0.4))   # they came: the noise has been answered
	var side := rng.randi_range(0, 3)
	var came := 0
	for i in n:
		var c := Vector2i.ZERO
		match side:
			0: c = Vector2i(rng.randi_range(2, map.lw - 3), 1)
			1: c = Vector2i(map.lw - 2, rng.randi_range(2, map.lh - 3))
			2: c = Vector2i(rng.randi_range(2, map.lw - 3), map.lh - 2)
			3: c = Vector2i(1, rng.randi_range(2, map.lh - 3))
		if _site_spawn("GROUP_ZOMBIE", c, true, km):
			came += 1
	if came == 0:
		return
	site.cleared = false
	var how: String = ("(%d)" % came) if Settings.debug_mode else "(" + hud_estimate(came) + ")"
	Game.note("combat", tr("More monsters are coming %s, drawn by the noise.") % how, Color(1, 0.6, 0.4))


## A rough count for the player (exact numbers are for debug mode).
static func hud_estimate(n: int) -> String:
	if n <= 0:
		return "none"
	if n <= 2:
		return Lang.t("one or two")
	if n <= 5:
		return Lang.t("a few")
	if n <= 12:
		return Lang.t("about ten") if n >= 9 else "several"
	if n <= 30:
		return Lang.t("a couple dozen") if n >= 19 else Lang.t("a dozen or more")
	if n <= 70:
		return "dozens"
	if n <= 150:
		return Lang.t("about a hundred")
	return "hundreds"


const EXIT_BAND := 2   # tiles from the edge where a party can leave


func at_edge(s) -> bool:
	var c: Vector2i = s.cell()
	if map.has_levels() and map.level_of(c) != 0:
		return false   # only from the ground floor
	return c.x <= EXIT_BAND or c.y <= EXIT_BAND or c.x >= map.lw - 1 - EXIT_BAND or c.y >= map.lh - 1 - EXIT_BAND


## Can the party leave a raid now? Anyone near the edge will do.
func can_leave_site() -> bool:
	if monsters.filter(func(m): return is_instance_valid(m) and m.alive and m.is_threat()).is_empty():
		return true
	return survivors.any(func(s): return s.alive and at_edge(s))


## A walkable 1-tile ring round a raid map, so the party can always reach
## the edge to leave.
func _clear_exit_ring() -> void:
	# (tile by tile: a whole-map rebuild for the edge is a second or more on
	# a big map)
	for x in map.lw:
		for y in [0, map.lh - 1]:
			_ring_cell(Vector2i(x, y))
	for y in map.lh:
		for x in [0, map.lw - 1]:
			_ring_cell(Vector2i(x, y))


func _ring_cell(c: Vector2i) -> void:
	if not map.passable_s(c) or map.ti(c).flags.has("TREE") or map.has_furn(c):
		if map.has_furn(c):
			map.set_furn(c, "")
		map.set_ter(c, "t_dirt")
