## The title-screen radio, the intro, the outpost's sign and console, random
## starting groups and saved survivors, the code licence, braking with the
## down key, and the sound credits.
extends "res://tests/lib/test_case.gd"
const MenuRadio = preload("res://scripts/ui/menu_radio.gd")
const Intro = preload("res://scripts/ui/intro.gd")
const NewGame = preload("res://scripts/ui/new_game.gd")
const Credits = preload("res://scripts/ui/credits_panel.gd")
const Difficulty = preload("res://scripts/core/difficulty.gd")
const SaveGame = preload("res://scripts/game/save_game.gd")




func run(main) -> void:
	var w = main.world
	var map = w.map
	w.horde.next_time = Game.time + 1e9

	# ------------------------------------------------------------ title radio
	var mr = MenuRadio.new()
	add_child(mr)
	await get_tree().process_frame
	check("the title screen radio has its picture", mr.radio.texture != null and mr.radio.texture.get_width() == 24)
	check("…and the transmission in a bubble", mr._full.begins_with("This is an automated Old Guard transmission from Outpost 6.") and mr._full.ends_with("repeat in sixty seconds."))
	mr._t = 0.5
	mr._process(0.0)
	check("…after a moment's quiet", mr.text.visible_characters == 0, mr.text.visible_characters)
	mr._t = mr.DELAY_S + 0.2
	mr._process(0.0)
	check("…typed out letter by letter", mr.text.visible_characters > 0 and mr.text.visible_characters < mr._full.length(), mr.text.visible_characters)
	mr.queue_free()
	var mm_src := FileAccess.get_file_as_string("res://scripts/ui/main_menu.gd")
	check("the main menu shows it when no panel is open", mm_src.contains("MenuRadio.new()") and mm_src.contains("radio.visible = not side.visible"))

	# ------------------------------------------------------------ the intro
	check("tests and automated runs skip the intro unless asked", not Intro.wanted({"autostart": true}) and Intro.wanted({"autostart": true, "intro": true}))
	check("Difficulty > Rules > Skip the intro", Difficulty.option("skip_intro").get("tab", "") == "Rules" and Difficulty.option("skip_intro").kind == "bool")
	var keep_d: Dictionary = Game.difficulty.duplicate(true)
	Game.difficulty["skip_intro"] = true
	check("…which turns it off", not Intro.wanted({}))
	Game.difficulty = keep_d
	check("party sizes in words", Intro.number_word(3) == "three" and Intro.number_word(14) == "14")
	var homes: Array = w.survivors.map(func(s): return s.cell())
	var intro = Intro.new(w, main.hud)
	main.root.add_child(intro)
	var done_flag := [false]
	intro.finished.connect(func(): done_flag[0] = true)
	intro.play.call_deferred()
	await get_tree().create_timer(0.3).timeout
	check("while it plays the world holds still and the HUD is hidden", w.cutscene == intro and not main.hud.visible)
	var spot: Vector2i = intro.forest_spot()
	var trees := 0
	for oy in range(-2, 3):
		for ox in range(-2, 3):
			if str(map.ter_id(spot + Vector2i(ox, oy))).begins_with("t_tree"):
				trees += 1
	check("it opens in the forest south of the outpost", trees >= 3 and spot.y > w.base_rect.end.y, [spot, trees])
	check("…the leader on the radio", intro._radio != null and is_instance_valid(intro._radio))
	await get_tree().create_timer(1.6).timeout
	var lines: Array = []
	var n := 0
	while is_instance_valid(intro) and not intro._walking and n < 40:
		if intro._box.visible and (lines.is_empty() or lines[-1] != intro._text.text):
			lines.append(intro._text.text)
		intro._press()
		intro._press()
		n += 1
		await get_tree().create_timer(0.05).timeout
	check("the radio call, with the leader's name and the party size", lines.size() >= 5 and lines[0] == "Outpost 6, come in." and lines.any(func(l): return l.contains(w.survivors[0].sname) and l.contains("There are four of us")), lines)
	var t0 := Time.get_ticks_msec()
	while is_instance_valid(intro) and intro._walking and Time.get_ticks_msec() - t0 < 45000:
		await get_tree().process_frame
	var at_home := 0
	for i in w.survivors.size():
		if w.survivors[i].cell() == homes[i]:
			at_home += 1
	check("they walk in through the gate to where the game starts", at_home == w.survivors.size(), [homes, w.survivors.map(func(s): return s.cell())])
	check("…and stand still once there (no one left walking on the spot)", not w.survivors.any(func(s): return s.moving))
	while is_instance_valid(intro) and n < 80:
		if intro._box.visible and (lines.is_empty() or lines[-1] != intro._text.text):
			lines.append(intro._text.text)
		intro._press()
		intro._press()
		n += 1
		await get_tree().create_timer(0.05).timeout
	check("…and find nobody there", lines.has("There's nobody here...") and lines.has("Maybe we got the wrong place?") and lines.any(func(l): return l == "Well, we have nowhere else to go. Looks like we'll have to stay here for now."), lines.slice(5))
	check("then the game starts", done_flag[0] and w.cutscene == null and main.hud.visible)
	# skipping
	var intro2 = Intro.new(w, main.hud)
	main.root.add_child(intro2)
	intro2.play.call_deferred()
	await get_tree().create_timer(0.5).timeout
	intro2.skip()
	await get_tree().process_frame
	var all_home := true
	for i in w.survivors.size():
		all_home = all_home and w.survivors[i].cell() == homes[i]
	check("Esc skips it, everyone where the game starts", not is_instance_valid(intro2) and w.cutscene == null and all_home)

	# ------------------------------------------------------------ sign and console
	var sign_c := Vector2i(-1, -1)
	var cons_c := Vector2i(-1, -1)
	for k in map.notes:
		var c := Vector2i(int(k) % map.w, int(k) / map.w)
		if map.has_furn(c) and map.furn_id(c) == "f_sign":
			sign_c = c
		elif map.ter_id(c) == "t_console":
			cons_c = c
	check("a sign by the outpost's fence", sign_c.x >= 0 and map.notes[map.idx(sign_c)] == "Outpost 6" and absi(sign_c.y - (w.base_rect.end.y - 1)) <= 2, sign_c)
	check("one console in the outpost still works", cons_c.x >= 0 and w.base_rect.has_point(cons_c), cons_c)
	var s = w.survivors[0]
	var keep_pos: Vector2 = s.position
	s.position = map.center(map.nearest_passable(sign_c + Vector2i(1, 0)))
	s.interact(sign_c)
	check("interacting with the sign says \"Outpost 6\"", str(Game.log[-1].text).contains("Outpost 6"), Game.log[-1].text)
	s.position = map.center(map.adjacent_standable(cons_c, cons_c + Vector2i(0, 1)))
	s.interact(cons_c)
	check("the console plays the radio message", str(Game.log[-1].text).contains("This is an automated Old Guard transmission"), Game.log[-1].text)
	s.position = keep_pos
	check("…both offered in the right-click menu (read)", FileAccess.get_file_as_string("res://scripts/ui/hud.gd").contains("s, \"read_note\", c, \"\")"))
	var wd: Dictionary = SaveGame.world_data(w)
	check("what they say is kept in saves", wd.get("notes", {}).size() == 2)

	# ------------------------------------------------------------ new game: random group, saved survivors
	var ng = NewGame.new()
	add_child(ng)
	await get_tree().process_frame
	var profs: Array = ng.survivors.map(func(x): return x.profession_id)
	var defaults: Array = Content.scenario().get("default_professions", [])
	check("New Game starts with a random group within the points", ng.survivors.size() == int(ng.count_spin.value) and ng.spent() <= ng.pool() and ng.spent() >= ng.pool() - 6, [profs, ng.spent()])
	var any_traits := false
	var differ := false
	for k in 4:
		ng._randomize_all()
		any_traits = any_traits or ng.survivors.any(func(x): return not x.traits.is_empty())
		differ = differ or ng.survivors.map(func(x): return x.profession_id) != defaults.slice(0, ng.survivors.size())
	check("…with traits, not always the default professions", any_traits and differ)
	var points_left := []
	for size in range(1, 6):
		ng.count_spin.value = size
		ng._randomize_all()
		points_left.append(ng.pool() - ng.spent())
	check("…spending every point, whatever the group's size", points_left.all(func(x): return x == 0), points_left)
	var path: String = NewGame.save_survivor(ng.survivors[0])
	var list: Array = NewGame.saved_survivors()
	check("a survivor can be saved", path != "" and FileAccess.file_exists(path) and list.any(func(e): return e.path == path))
	var back: Dictionary = ng.loaded_survivor(list.filter(func(e): return e.path == path)[0].data)
	check("…and loaded again, the same", back.name == ng.survivors[0].name and back.stats == ng.survivors[0].stats and back.traits == ng.survivors[0].traits and back.profession_id == ng.survivors[0].profession_id)
	DirAccess.remove_absolute(path)
	ng.queue_free()

	# ------------------------------------------------------------ licence and credits
	var lic := FileAccess.get_file_as_string("res://LICENSE")
	check("the game is under the MIT licence (LICENSE), all of it, its content mods, tileset and sounds included", lic.begins_with("MIT License") and lic.contains("Somewhat Decent Software") and lic.contains("data/mods/outpost6/") and not lic.contains("o6_base")
		and lic.contains("data/tilesets/Outpostx16/") and lic.contains("data/soundpacks/OutpostBasic/") and lic.contains("Nothing from Cataclysm comes with the game"))
	var mt: String = Credits.main_text()
	check("the credits say so, with the text under Licences", mt.contains("MIT licence") and Credits.licences_text().contains("Permission is hereby granted, free of charge"))
	check("the credits open with just \"A game by ZimnyBigos1\"", not mt.contains("An unofficial Cataclysm fan game") and mt.contains("A game by"))
	var st: String = Credits.sounds_text()
	check("no empty rows in the sound credits", not st.contains(" —  (") and not st.contains("— ()"), st.find(" —  ("))

	# ------------------------------------------------------------ braking
	var vh = null
	for v in w.vehicles:
		vh = v
		break
	if vh != null:
		var d = w.survivors[1]
		vh.v = 6.0
		Input.action_press("move_down")
		d.drive_input(vh, 0.016)
		var braking: bool = vh.brake and vh.throttle == 0.0
		vh.v = 0.0
		d.drive_input(vh, 0.016)
		var held: bool = vh.brake and vh.throttle == 0.0
		Input.action_release("move_down")
		d.drive_input(vh, 0.016)
		Input.action_press("move_down")
		d.drive_input(vh, 0.016)
		var reverse: bool = not vh.brake and vh.throttle < 0.0
		Input.action_release("move_down")
		check("the down key brakes while moving forward", braking)
		check("…and stays stopped while held", held)
		check("…pressed again at a standstill, it reverses", reverse)
		vh.throttle = 0.0
		vh.brake = true
	else:
		check("(a vehicle to test braking)", false)
	check("Space doesn't brake (it pauses)", not FileAccess.get_file_as_string("res://scripts/actors/survivor.gd").contains("is_key_pressed(KEY_SPACE)"))

	await get_tree().process_frame
	await get_tree().process_frame
	finish()
