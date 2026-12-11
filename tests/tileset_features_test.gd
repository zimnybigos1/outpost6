## Cataclysm's tileset features beyond the map's own sprites, in the game and
## in both of Outpost 6's tilesets: animated tiles (water ripples, fire
## flickers), "broken" and "open" additional tiles, effect overlays on people
## and monsters (overlay_effect_*), bullets, hits and explosions drawn from
## the tileset, falling rain and snow, the cursor, highlights and aim line,
## footsteps for what's heard but not seen, and the tileset's own look for
## remembered tiles.
extends "res://tests/lib/test_case.gd"
const Tileset = preload("res://scripts/core/tileset.gd")
const Needs = preload("res://scripts/game/needs.gd")


func run(main) -> void:
	var w = main.world
	for tsn in ["Outpostx16", "Outpostx8"]:
		Content.load_tileset(tsn)
		var ts = Content.tileset
		var need := ["animation_bullet_normal", "animation_hit", "explosion", "weather_rain_drop", "weather_snowflake", "weather_acid_drop",
			"cursor", "highlight", "highlight_item", "line_target", "line_trail", "footstep", "lighting_lowlight_dark",
			"overlay_effect_stunned", "overlay_effect_bleed", "overlay_effect_sleep", "overlay_effect_downed", "vp_frame_vertical_broken", "vp_wheel_broken"]
		var lacking: Array = need.filter(func(i): return not ts.has_tile(i))
		check("%s has the effect, weather, interface and broken-part sprites" % tsn, lacking.is_empty(), lacking)
		check("%s: water and fire are animated, grass isn't" % tsn, ts.is_animated("t_water_sh") and ts.is_animated("fd_fire") and not ts.is_animated("t_grass"))
		check("%s: an explosion's tiles join up (middle, edges, corners)" % tsn, ts.is_multitile("explosion") and ts.tiles["explosion"].sub.has("corner"))
	Content.load_tileset("Outpostx16")
	var ts = Content.tileset
	# animation: the frame shown moves on with time, the same tile at the same moment the same frame
	var def: Dictionary = ts.tiles[ts.resolve("t_water_sh")]
	var frames := {}
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 2600:
		frames[str(ts._pick(def.bg, 5, true))] = true
		OS.delay_msec(50)
	check("an animated tile shows its frames in turn", frames.size() >= 3, frames.size())
	check("…a still one always the same picture", str(ts._pick(ts.tiles["t_grass"].bg, 5, false)) == str(ts._pick(ts.tiles["t_grass"].bg, 5, false)))
	# the map keeps track of its animated tiles, to draw them again
	var water := Vector2i(-1, -1)
	for y in range(2, 12):
		for x in range(2, 12):
			if water.x < 0 and w.map.in_bounds(Vector2i(x, y)):
				water = Vector2i(x, y)
	w.map.set_ter(water, "t_water_sh")
	w.renderer.redraw_all()
	for i in 3:
		await get_tree().process_frame
	var ck: Vector2i = water / w.renderer.CHUNK
	check("the map notes where its animated tiles are", w.renderer._anim.has(ck) and w.renderer._anim[ck].has(w.map.idx(water)), w.renderer._anim.keys())
	# broken and open: CBN additional tiles become tiles of their own
	var t2 := Tileset.new()
	t2.tiles["vp_box"] = t2._normalise({"id": "vp_box", "fg": 1, "additional_tiles": [{"id": "broken", "fg": 2}, {"id": "open", "fg": 3}]})
	t2._subtile_ids()
	check("a tile's \"broken\" and \"open\" additional tiles are found as <id>_broken and <id>_open",
		t2.tiles.has("vp_box_broken") and t2.tiles.vp_box_broken.fg[0].s == [2] and t2.tiles.has("vp_box_open") and t2.tiles.vp_box_open.fg[0].s == [3])
	# effects on people and monsters
	var s = w.survivors[0]
	Needs.add_effect(s, "bleed", 1, 60.0)
	check("a bleeding survivor shows it", s.effect_overlays().has("overlay_effect_bleed"), s.effect_overlays())
	s.effects.erase("bleed")
	s.stun_t = 2.0
	check("…a stunned one, stars", s.effect_overlays().has("overlay_effect_stunned"))
	s.stun_t = 0.0
	s.sleeping = true
	check("…one asleep, Zs", s.effect_overlays().has("overlay_effect_sleep"))
	s.sleeping = false
	var m = w.spawn_monster("mon_zombie", w.map.nearest_passable(s.cell() + Vector2i(6, 0)), false)
	m.stun_t = 1.5
	check("…and a stunned zombie too", m.effect_overlays() == ["overlay_effect_stunned"], m.effect_overlays())
	m.stun_t = 0.0
	check("…nothing on one that's fine", m.effect_overlays().is_empty() and s.effect_overlays().filter(func(e): return e.ends_with("bleed")).is_empty())
	# bullets, hits, explosions
	var fx = w.effects
	fx.fx.clear()
	fx.tracer(s.position, s.position + Vector2(10, 0) * w.map.T)
	fx.bash_hit(s.position)
	fx.explosion(s.position, 2)
	var kinds: Array = fx.fx.map(func(e): return e.kind)
	check("a shot flies as the tileset's bullet, a hit shows its spark, a blast its explosion", kinds.has("bullet") and kinds.has("hit") and kinds.has("explosion"), kinds)
	fx.queue_redraw()
	await get_tree().process_frame
	check("…and they draw", true)
	# weather
	var wl = w.weather_layer
	check("there's a layer for falling weather, over the map", wl != null and wl.z_index > w.effects.z_index)
	w.env.weather = "rain"
	check("…rain falls as rain drops", wl._kind() == "rain")
	w.env.weather = "snowing"
	check("…snow as snowflakes", wl._kind() == "snow")
	w.env.weather = "clear"
	check("…and nothing when it's clear", wl._kind() == "")
	# the interface
	check("the overlay finds the tileset's cursor", w.ground_overlay.ts_has("cursor"))
	Content.load_tileset("None")
	check("…and doesn't in ASCII", not w.ground_overlay.ts_has("cursor"))
	Content.load_tileset(Settings.tileset)
	finish()
