## Saves a screenshot of the base a moment after the game starts, or of a
## raid site (needs a display: xvfb-run). For looking at tilesets and content.
##   xvfb-run -a godot --path . -- --autostart --test=bench/screenshot --out=/tmp/base.png [--zoom=2] [--no-cbn] [--site=house_01 [--monsters]] [--mod-manager[=TAB]] [--season=winter] [--weather=rain] [--demo-effects] [--demo-vehicles [--vehicles=a,b,c]] [--credits[=TAB]] [--look=X,Y (a tile of the outpost)]
extends Node
const Locations = preload("res://scripts/game/locations.gd")


func run(main) -> void:
	var out := "/tmp/base.png"
	var zoom := 0.0
	var site := ""
	var keep := OS.get_cmdline_user_args().has("--monsters")
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.substr(6)
		elif a.begins_with("--zoom="):
			zoom = float(a.substr(7))
		elif a.begins_with("--site="):
			site = a.substr(7)
	var w = main.world
	w.horde.next_time = Game.time + 1e9
	if site != "":
		var loc := {}
		for c in Locations.candidates():
			if str(c.key) == site:
				loc = c.duplicate(true)
		if loc.is_empty():
			print("SCREENSHOT no such site: ", site)
			get_tree().quit(1)
			return
		loc["distance_km"] = 10.0
		var party: Array = [w.survivors[0]]
		w.detach_survivor(party[0])
		main.start_expedition({"loc": loc, "members": party, "kind": "travel"})
		var sw = main.site_world
		# (the camera follows the party: stand them in the middle of the place)
		party[0].position = sw.map.center(sw.map.nearest_passable(Vector2i(sw.map.w / 2, sw.map.h / 2 - 4)))
		for m in sw.monsters.duplicate():
			if keep:
				m.position = party[0].position + Vector2(randf_range(-6, 6), randf_range(-4, 4)) * sw.map.T
			else:
				m.hp = 0.0
				m.die()
		if sw.fog != null:
			sw.fog.reveal_all = true
	var mm := Array(OS.get_cmdline_user_args()).filter(func(a): return a.begins_with("--mod-manager"))
	if not mm.is_empty():
		# the mod manager (its Import CBN content window, or tab N with --mod-manager=N), over the game
		var pc := PanelContainer.new()
		pc.position = Vector2(400, 120)
		main.root.add_child(pc)
		var mp = load("res://scripts/ui/mod_panel.gd").new()
		pc.add_child(mp)
		await get_tree().process_frame
		if mm[0].contains("="):
			mp.tabs.current_tab = int(mm[0].get_slice("=", 1))
		else:
			mp.open_cataclysm()   # (the Import CBN content window)
	var cr := Array(OS.get_cmdline_user_args()).filter(func(a): return a.begins_with("--credits"))
	if not cr.is_empty():
		# the credits (--credits=N: tab N), over the game
		var pc2 := PanelContainer.new()
		pc2.position = Vector2(360, 80)
		main.root.add_child(pc2)
		var cp = load("res://scripts/ui/credits_panel.gd").new()
		pc2.add_child(cp)
		await get_tree().process_frame
		if cr[0].contains("="):
			cp.current_tab = int(cr[0].get_slice("=", 1))
	Game.paused = true
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--season="):   # (the tileset's look for a season)
			var vw = main.site_world if main.site_world != null else w
			vw._season_seen = a.substr(9)
			Content.tileset.set_season(a.substr(9))
			vw.renderer.redraw_all()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--weather="):
			var vw2 = main.site_world if main.site_world != null else w
			vw2.env.weather = a.substr(10)
	if OS.get_cmdline_user_args().has("--demo-effects"):
		# the tileset's effects, held still to be seen: a blast, a bullet, a
		# hit, fire, and survivors stunned, bleeding and asleep
		var vw3 = main.site_world if main.site_world != null else w
		var ss: Array = vw3.survivors
		var p0: Vector2 = ss[0].position
		var T3: float = vw3.map.T
		vw3.effects.fx.append({"kind": "explosion", "p": p0 + Vector2(-5, 3) * T3, "r": 2, "t": 0.2, "life": 1e6})
		vw3.effects.fx.append({"kind": "bullet", "a": p0, "b": p0 + Vector2(8, -2) * T3, "t": 5e5, "life": 1e6})
		vw3.effects.fx.append({"kind": "hit", "p": p0 + Vector2(8, -2) * T3, "t": 0.0, "life": 1e6})
		for d in [Vector2i(4, 2), Vector2i(5, 2), Vector2i(4, 3)]:
			vw3.fields.add(vw3.map.cell_at(p0) + d, "fd_fire", 2)
		if ss.size() > 1:
			ss[1].stun_t = 100.0
		if ss.size() > 2:
			load("res://scripts/game/needs.gd").add_effect(ss[2], "bleed", 1, 60.0)
		if ss.size() > 3:
			ss[3].sleeping = true
	if OS.get_cmdline_user_args().has("--demo-vehicles"):
		# vehicles and placed appliances by the first survivor (the camera's
		# middle), to look at their sprites: a car, a pickup, a bicycle; solar
		# panels, batteries, a welding rig, a fridge, a forge...
		var vw4 = main.site_world if main.site_world != null else w
		var c0: Vector2i = vw4.map.cell_at(vw4.survivors[0].position)
		var at := 0
		var vlist := ["humvee", "car", "bicycle", "pickup", "suv"]
		for a in OS.get_cmdline_user_args():
			if a.begins_with("--vehicles="):
				vlist = Array(a.substr(11).split(","))   # (which: up to three)
		for vid in vlist:
			if Content.vehicle_protos.has(vid) and at < 3:
				var vh = vw4.spawn_vehicle(vid, c0 + [Vector2i(5, -3), Vector2i(-6, -3), Vector2i(-3, 1)][at], 0.0)
				if vh != null and at == 0:
					vh.set("roofed_view", false)   # (the first from inside: its seats and floor)
					vh.queue_redraw()
				at += 1
		if Content.vehicle_protos.has("shopping_cart"):
			vw4.spawn_vehicle("shopping_cart", c0 + Vector2i(3, 1), 0.0)
			vw4.spawn_vehicle("shopping_cart", c0 + Vector2i(4, 2), 90.0)
		var fx := 0
		for fid in ["f_solar_unit", "f_solar_unit_v2", "f_battery", "f_battery_large", "f_welderrig", "f_gridforge", "f_fridge", "f_glass_fridge",
				"f_washer", "f_floor_lamp_on", "f_server", "f_chemlab", "f_craftrig", "f_3d_printer", "f_space_heater_on", "f_recharge_station"]:
			if Content.furniture.has(fid):
				vw4.map.set_furn(c0 + Vector2i(-8 + fx % 8 * 2, 4 + fx / 8 * 2), fid)
				fx += 1
		vw4.renderer.redraw_all()
	var cam = main.get_viewport().get_camera_2d()
	if cam != null and zoom > 0.0:
		cam.zoom = Vector2(zoom, zoom)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--look=") and cam != null:   # (the camera on tile x,y of the outpost: from its top-left corner)
			var xy: PackedStringArray = a.substr(7).split(",")
			var vw5 = main.site_world if main.site_world != null else main.world
			var t: Vector2i = vw5.base_rect.position + Vector2i(int(xy[0]), int(xy[1]))
			vw5.camera.position = (Vector2(t) + Vector2(0.5, 0.5)) * vw5.map.T
			await get_tree().process_frame
	for i in 30:
		await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png(out)
	print("SCREENSHOT ", out)
	get_tree().quit(0)
