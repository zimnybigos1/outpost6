## How things look and sound: tilesets drawn on black get their sprites'
## backgrounds cleared, a gun always makes the same sound, the interface can
## be hidden (F11), and ASCII vehicles turn with the vehicle.
extends "res://tests/lib/test_case.gd"

const Sfx = preload("res://scripts/core/sfx.gd")


func run(main) -> void:
	# ------------------------------------------------------------ looping sounds
	var wav := AudioStreamWAV.load_from_file(ProjectSettings.globalize_path("res://data/soundpacks/OutpostBasic/weather/rain.wav"))
	check("a WAV file says nothing of looping (its loop end is 0)", wav.loop_end == 0)
	Sound._make_loop(wav)
	check("…looped, it loops over all of it (not its first sample, a buzz like static)", wav.loop_mode == AudioStreamWAV.LOOP_FORWARD and wav.loop_begin == 0
		and absi(wav.loop_end - int(wav.get_length() * wav.mix_rate)) <= 1 and wav.loop_end > 22050 * 5, [wav.loop_begin, wav.loop_end])
	check("the game's ambience is stereo", wav.stereo)
	# ------------------------------------------------------------ black backgrounds
	# (RetroDays comes with imported CBN graphics: checked only when it's there)
	var prev_ts: String = Content.tileset_name
	if Content.available_tilesets().has("RetroDaysTileset"):
		Content.load_tileset("RetroDaysTileset")
		var ts = Content.tileset
		check("RetroDays (sprites on black) gets its backgrounds cleared", ts.cleared_sheets == 1, ts.cleared_sheets)
		var img: Image = ts.sheets[0].tex.get_image()
		# sprite 2 is a survivor, 3106 grass (16 to a row, 10 px each)
		check("…a survivor's corner is see-through now", img.get_pixel(20, 0).a == 0.0, img.get_pixel(20, 0))
		check("…the ground keeps its black", img.get_pixel((3106 % 16) * 10, (3106 / 16) * 10).a == 1.0)
	else:
		check("(RetroDays not installed: black backgrounds not checked)", true)
	for n in ["MSX++UnDeadPeopleEdition", "Outpostx16"]:
		if Content.available_tilesets().has(n):
			Content.load_tileset(n)
			check("%s (already transparent) is left as it is" % n, Content.tileset.cleared_sheets == 0)
	Content.load_tileset(prev_ts)

	# ------------------------------------------------------------ gun sounds
	if Sound.effects.has("fire_gun"):
		var files := {}
		for i in 20:
			files[str(Sound.choose("fire_gun", Sfx.gun_variant("m4a1"), "m4a1|556").back())] = true
		check("an M4 always makes the same sound", files.size() == 1, files.keys())
	else:
		check("(no soundpack loaded: gun sounds not checked)", true)

	# ------------------------------------------------------------ hide the interface
	var key := InputEventKey.new()
	key.physical_keycode = KEY_F11
	key.pressed = true
	main._unhandled_key_input(key)
	check("F11 hides the interface", main.ui_hidden and not main.hud.visible)
	main._process(0.016)
	check("…and it stays hidden", not main.hud.visible)
	main._unhandled_key_input(key)
	check("…and brings it back", not main.ui_hidden and main.hud.visible)

	# ------------------------------------------------------------ raids
	var rn: Dictionary = Content.balance().exploration.raid_noise
	check("raid noise counts for less than the base's", float(rn.get("noise_mult", 1.0)) < 1.0, rn.get("noise_mult"))
	finish()
