## Outpost 6's own tilesets (data/tilesets/Outpostx16, the default, and
## Outpostx8, 8x8 symbols at 4x with clothes on people): they draw the base game's content (base_content_test checks
## all of it) and Cataclysm: Bright Nights' too, so with Cataclysm added
## nothing shows as ASCII; without it, its sprites just aren't used.
extends "res://tests/lib/test_case.gd"
const Traits = preload("res://scripts/game/traits.gd")


func run(main) -> void:
	check("it's the default tileset", load("res://scripts/core/settings.gd").new().tileset == "Outpostx16")
	check("…and it's shipped", Content.available_tilesets().has("Outpostx16"), Content.available_tilesets().keys())
	var w0: int = Content.report.warnings.size()
	var t0 := Time.get_ticks_msec()
	Content.load_tileset("Outpostx16")
	var ms := Time.get_ticks_msec() - t0
	print("Outpostx16 loads in %d ms" % ms)
	check("…and loads quickly, with all of Cataclysm's sprites in it too", ms < 3000, ms)
	var ts = Content.tileset
	check("16x16 sprites drawn at 2x (32 px tiles), one sheet", ts.tile_w == 16 and ts.tile_h == 16 and ts.pixelscale == 2 and ts.T == 32 and ts.sheets.size() == 1,
		[ts.tile_w, ts.pixelscale, ts.T, ts.sheets.size()])
	check("it draws only some content on purpose", ts.partial)
	# with Cataclysm: what the base game has (same ids) is drawn, the rest isn't
	var shared := ["t_grass", "t_dirt", "t_wall_wood", "t_door_c", "t_window", "t_tree", "t_shrub", "t_water_sh", "f_bed", "f_chair", "f_table",
		"f_locker", "mon_zombie", "mon_zombie_soldier", "mon_deer", "hammer", "2x4", "glock_19", "9mm", "tshirt", "jeans", "can_beans", "bandages"]
	var undrawn: Array = shared.filter(func(i): return ts.resolve(i, false) == "")
	check("Cataclysm's things that the base game has too are drawn (same ids)", undrawn.is_empty(), undrawn)
	var only_cbn: Array = ["mon_triffid", "mon_mi_go", "plut_cell", "t_fungus", "laptop", "bio_power_storage"]
	check("…and so is what only Cataclysm has", only_cbn.all(func(i): return ts.tiles.has(i)), only_cbn.filter(func(i): return not ts.tiles.has(i)))
	# everything Cataclysm adds, in both tilesets (when it's installed: this machine's copy)
	if Content.base_mod().get("id", "") == "bn":
		for tsn in ["Outpostx16", "Outpostx8"]:
			Content.load_tileset(tsn)
			var t2 = Content.tileset
			var miss: Array = []
			var total := 0
			for dd in [Content.terrain, Content.furniture, Content.monsters, Content.items, Content.field_types]:
				for k in dd:
					var fls = dd[k].get("flags", [])
					if k == "f_null" or k == "fd_null" or str(k).begins_with("corpse_") or (fls is Array and fls.has("PSEUDO")) or (fls is String and fls == "PSEUDO"):
						continue
					total += 1
					if t2.resolve(str(k), false) == "":
						miss.append(k)
			for p in Content.vehicle_parts:
				total += 1
				if not t2.has_tile("vp_" + str(p)):
					miss.append("vp_" + str(p))
			check("%s draws all of Cataclysm's content too (nothing left as ASCII)" % tsn, miss.is_empty() and total > 5000, [total, miss.size(), miss.slice(0, 20)])
		Content.load_tileset("Outpostx16")
	for i in Content.items.keys().slice(0, 400):
		ts.resolve(str(i))
	check("…and isn't noted as missing, one note each", Content.report.warnings.keys().filter(func(k): return str(k).begins_with("no Outpostx16 sprite")).is_empty(),
		Content.report.warnings.size() - w0)
	check("corpses look like a body", ts.resolve("corpse_mon_zombie", false) != "")
	check("vehicles: the base game's parts, doors open and shut", ts.has_tile("vp_frame_vertical") and ts.has_tile("vp_wheel") and ts.has_tile("vp_door_front_left")
		and ts.has_tile("vp_door_front_left_open") and ts.has_tile("vp_engine_inline4"))
	# people
	for g in ["male", "female"]:
		check("the %s figure, as a survivor and a stranger" % g, ts.has_tile("player_" + g) and ts.has_tile("npc_" + g))
	var worn_miss: Array = ["tshirt", "jeans", "boots", "hat_ball", "gloves_work", "backpack", "glasses_eye", "jacket_leather"].filter(
		func(i): return not ts.has_tile("overlay_worn_" + i))
	check("clothes show on them", worn_miss.is_empty(), worn_miss)
	check("so does what they hold", ts.has_tile("overlay_wielded_bat") and ts.has_tile("overlay_wielded_glock_19"))
	var looks: Array = []
	for app in [["hair_black", "hair_short", "SKIN_DARK", "FACIAL_HAIR_BEARD"], ["hair_blond", "hair_long", "SKIN_LIGHT"], ["hair_red", "hair_ponytail", "SKIN_MEDIUM"]]:
		for oid in Traits.overlay_ids(app):
			if not ts.has_tile("overlay_" + str(oid)):
				looks.append(oid)
	check("hair, skin and beards", looks.is_empty(), looks)
	var s = main.world.survivors[0]
	check("survivors are drawn from it, dressed", s.overlay_ids().size() >= 2, s.overlay_ids())
	# walls join up: CBN multitile, a form for each way a wall meets its neighbours
	Content.load_tileset("Outpostx16")
	var tsw = Content.tileset
	for wid in ["t_wall", "t_wall_wood", "t_concrete_wall", "t_wall_log", "t_rock", "t_window"]:
		var d: Dictionary = tsw.tiles.get(wid, {})
		check("%s joins its neighbours (every connected form)" % wid, tsw.is_multitile(wid) and ["unconnected", "center", "edge", "corner", "t_connection", "end_piece"].all(func(k): return d.sub.has(k))
			and d.sub.corner.bg[0].s.size() == 4 and d.sub.edge.bg[0].s.size() == 2, d.get("sub", {}).keys())
	check("…so do fences (and counters and tables, with their own kind)", tsw.is_multitile("t_chainfence") and tsw.is_multitile("t_palisade") and tsw.is_multitile("f_counter") and tsw.is_multitile("f_table"))
	check("…doors and gates turn to stand across a north-south wall", tsw.is_multitile("t_door_c") and tsw.tiles["t_door_c"].sub.edge.fg[0].s.size() == 2 and tsw.is_multitile("t_chaingate_c"))
	check("…floors don't", not tsw.is_multitile("t_floor") and not tsw.is_multitile("t_grass"))
	# the seasons: plants change, the rest doesn't
	for season in ["summer", "autumn", "winter"]:
		tsw.set_season(season)
		check("in %s, trees and grass have their own look" % season, tsw.resolve("t_tree", false) == "t_tree_season_" + season and tsw.resolve("t_grass", false) == "t_grass_season_" + season
			and tsw.resolve("t_floor", false) == "t_floor")
	tsw.set_season("spring")
	check("…and in spring the plain one", tsw.resolve("t_tree", false) == "t_tree")
	_rams_and_paint(main)
	_x8(main)
	Content.load_tileset(Settings.tileset)
	finish()


## Rams joined to the body in every shape, and how paint goes on.
func _rams_and_paint(main) -> void:
	var Vehicle = load("res://scripts/vehicles/vehicle.gd")
	Content.load_tileset("Outpostx16")
	var ts = Content.tileset
	var shapes := ["", "_horizontal_front", "_nw", "_ne", "_horizontal_rear", "_sw", "_se", "_vertical_left", "_vertical_right"]
	var rams := ["ram_steel", "ram_spiked", "ram_wood", "ram_alloy", "ram_bone", "ram_mattress"]
	var miss: Array = []
	for r in rams:
		for sh in shapes:
			for v in ["", "_broken"]:
				if not ts.has_tile("vp_" + r + sh + v):
					miss.append(r + sh + v)
	check("Outpostx16 draws rams in every shape (and broken)", miss.is_empty(), miss)
	check("…a shape's sprite makes a small picture for the Shape list", ts.icon("vp_ram_steel_nw", 20) != null and ts.icon("vp_ram_steel_nw", 20).get_width() == 20)
	var w = main.world
	var hv = w.spawn_vehicle("humvee" if not cbn() else "pickup_technical", w.base_center + Vector2i(-24, 34), 0.0, 0, 100)
	if hv != null:
		var front: Array = hv.parts.filter(func(p): return str(p.id).begins_with("ram_")).map(func(p): return str(p.id))
		if not cbn():
			check("the base humvee's ram is a row along the front, its ends bending back", front.has("ram_steel_nw") and front.has("ram_steel_ne") and front.has("ram_steel_horizontal_front"), front)
		# a ram of one shape (as Cataclysm's) is drawn in the shape its place calls for
		var got: Array = []
		for p in hv.parts:
			if str(p.id).begins_with("ram_"):
				p.id = "ram_steel"
		hv.dirty()
		for p in hv.parts:
			if str(p.id) == "ram_steel":
				got.append([p.mount.y, hv._ram_shape(p, p.mount)])
		got.sort()
		var sh: Array = got.map(func(e): return e[1])
		check("…and a plain ram in a row is drawn as one", sh.size() >= 2 and sh[0] == "nw" and sh[-1] == "ne" and sh.slice(1, sh.size() - 1).all(func(x): return x == "horizontal_front"), got)
		w.remove_vehicle(hv)
	# paint: the body's own colour goes, outline, glass and lamps stay
	check("paint covers the panels, not the outline, glass or lamps", ts.paintable(Color8(161, 163, 167)) and not ts.paintable(Color8(20, 20, 24))
		and not ts.paintable(Color8(150, 200, 220)) and not ts.paintable(Color8(230, 40, 30)))
	var pv: Color = Vehicle.paint_vertex(ts, "vp_halfboard_horizontal_front", Color(0.8, 0.1, 0.1), Color.WHITE)
	check("…a painted sprite carries its own brightness for the shader", absf(pv.a - ts.paint_ref("vp_halfboard_horizontal_front")) < 0.01 and pv.a > 0.3, pv)
	Content.load_tileset("Outpostx8")
	var t8 = Content.tileset
	var miss8: Array = ["", "_horizontal_front", "_nw", "_ne", "_horizontal_rear", "_sw", "_se", "_vertical_left", "_vertical_right"].filter(func(sh): return not t8.has_tile("vp_ram_steel" + sh))
	check("Outpostx8 draws the steel ram in every shape", miss8.is_empty(), miss8)


## Outpostx8: 8x8 symbols at 4x on a dark ground, with clothes on people.
func _x8(main) -> void:
	check("it's shipped", Content.available_tilesets().has("Outpostx8") and str(Content.available_tilesets()["Outpostx8"].path).begins_with("res://"))
	Content.load_tileset("Outpostx8")
	var ts = Content.tileset
	check("8x8 sprites drawn at 4x: tiles the same size as the default's (32 px)", ts.tile_w == 8 and ts.tile_h == 8 and ts.pixelscale == 4 and ts.T == 32, [ts.tile_w, ts.pixelscale, ts.T])
	check("it draws only some content on purpose (no note for each Cataclysm sprite it lacks)", ts.partial)
	var shared := ["t_grass", "t_dirt", "t_wall_wood", "t_concrete_wall", "t_door_c", "t_window", "t_tree", "t_water_sh", "f_bed", "f_table",
		"mon_zombie", "mon_deer", "hammer", "glock_19", "9mm", "tshirt", "can_beans", "bandages", "fd_fire", "fd_blood"]
	var undrawn: Array = shared.filter(func(i): return ts.resolve(i, false) == "")
	check("the base game's things are drawn", undrawn.is_empty(), undrawn)
	check("grass and dirt vary from tile to tile", ts.tiles.has("t_grass") and str(ts.tiles["t_grass"]).contains("\"w\""), str(ts.tiles.get("t_grass", {})).left(200))
	check("vehicles: frames by shape, doors open and shut", ts.has_tile("vp_frame_vertical") and ts.has_tile("vp_frame_cover") and ts.has_tile("vp_door_front_left")
		and ts.has_tile("vp_door_front_left_open") and ts.has_tile("vp_wheel"))
	for g in ["male", "female"]:
		check("the %s figure, as a survivor and a stranger" % g, ts.has_tile("player_" + g) and ts.has_tile("npc_" + g))
	check("what they hold shows", ts.has_tile("overlay_wielded_bat") and ts.has_tile("overlay_wielded_glock_19"))
	check("clothes, each for the male and the female figure", ts.has_tile("overlay_male_worn_jeans") and ts.has_tile("overlay_female_worn_jeans") and ts.has_tile("overlay_male_worn_helmet_army")
		and ts.has_tile("overlay_male_worn_tshirt") and ts.has_tile("overlay_male_worn_boots"))
	check("no hair or skin over the figure", not ts.has_tile("overlay_mutation_hair_black_short") and not ts.has_tile("overlay_mutation_SKIN_DARK"))
	var s = main.world.survivors[0]
	var ov: Array = s.overlay_ids()
	check("survivors are drawn dressed: what they wear, then what they hold", ov.any(func(o): return str(o).contains("_worn_")) and ov.all(func(o): return str(o).contains("_worn_") or str(o).begins_with("overlay_wielded_")), ov)
	# switching back and forth keeps the map's tile size
	Content.load_tileset("Outpostx16")
	var t16: int = Content.tileset.T
	Content.load_tileset("Outpostx8")
	check("switching between the two keeps the tile size", Content.tileset.T == t16)

