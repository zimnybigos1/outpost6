## Outpost 6's own tilesets (data/tilesets/Outpostx16, the default, and
## Outpostx8): they draw the base game's content (base_content_test checks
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
	Content.load_tileset(Settings.tileset)
	finish()
