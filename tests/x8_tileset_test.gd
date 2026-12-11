## Outpostx8 (data/tilesets/Outpostx8): the game's second own
## tileset, 8x8 symbols shown at 4x on a dark ground, with clothes on people. Like the default one it
## draws the base game's content (base_content_test checks all of it) and,
## through the shared ids, the same things in Cataclysm; the rest is skipped.
extends "res://tests/lib/test_case.gd"


func run(main) -> void:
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
	Content.load_tileset(Settings.tileset)
	finish()
