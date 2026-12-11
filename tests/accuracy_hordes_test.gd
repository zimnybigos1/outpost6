## Gun accuracy (the gun, its sights, the ammo and the shooter's skill), gun
## sounds by calibre, horde sizes over time, survivor portraits, the debug
## month skip, crop growth and season length, the difficulty search,
## keybinds and the guide, and translations (the Translations tab, .mo files,
## message contexts).
## suites: core cbn (the checks marked "if cbn()" are on Cataclysm's own content)
extends "res://tests/lib/test_case.gd"
const Sfx = preload("res://scripts/core/sfx.gd")
const KB = preload("res://scripts/core/keybinds.gd")
const Guide = preload("res://scripts/ui/guide.gd")
const Farming = preload("res://scripts/game/farming.gd")
const Difficulty = preload("res://scripts/core/difficulty.gd")
const DebugMenu = preload("res://scripts/ui/debug_menu.gd")




## The cone (arcminutes) with this gun, fully aimed, at this skill.
func cone(s, gid: String, ammo: String, lvl: float, aimed := 1.0) -> float:
	var o: Dictionary = Content.item(gid)
	var sk := str(o.get("skill", "rifle"))
	s.skills = {"gun": lvl, sk: lvl}
	s.inventory.append({"id": gid, "n": 1, "loaded": 1, "ammo": ammo})
	s.wield = s.inventory.size() - 1
	s.aim_level = aimed
	s.recoil = 0.0
	var d: float = s.current_dispersion()
	s.inventory.pop_back()
	s.wield = -1
	return d


func rate(s, gid: String, lvl: float) -> float:
	var sk := str(Content.item(gid).get("skill", "rifle"))
	s.skills = {"gun": lvl, sk: lvl}
	s.inventory.append({"id": gid, "n": 1, "loaded": 1, "ammo": ""})
	s.wield = s.inventory.size() - 1
	var r: float = s.aim_rate()
	s.inventory.pop_back()
	s.wield = -1
	return r


func run(main) -> void:
	var w = main.world
	var hud = main.hud
	w.horde.next_time = Game.time + 1e9
	var s = w.survivors[0]
	var old_skills: Dictionary = s.skills.duplicate()

	# ------------------------------------------------------------ accuracy
	var barrett := cone(s, "m107a1", "50bmg", 10)
	var m4 := cone(s, "m4a1", "556", 10)
	var glock := cone(s, "glock_19", "9mm", 10)
	if cbn():   # (Cataclysm's own content)
		check("aimed at skill 10: a Barrett is tighter than an M4, an M4 than a Glock", barrett < m4 and m4 < glock, [barrett, m4, glock])
	check("a skilled marksman's aimed Barrett cone is narrow (< 2 degrees)", barrett < 120.0, barrett)
	var novice := cone(s, "m107a1", "50bmg", 0)
	check("skill matters: an unskilled shooter's cone is much wider", novice > barrett * 1.8, [novice, barrett])
	var hip := cone(s, "m107a1", "50bmg", 10, 0.0)
	check("unaimed (from the hip) a heavy rifle is far worse than aimed", hip > barrett * 3.0, [hip, barrett])
	if cbn():   # (Cataclysm's own content)
		check("machine guns are slow to aim, carbines quick", rate(s, "m60", 10) < rate(s, "m4a1", 10) * 0.6, [rate(s, "m60", 10), rate(s, "m4a1", 10)])
	var parts: Dictionary = s.dispersion_parts(load("res://scripts/game/gunmods.gd").stats({"id": "m4a1", "n": 1, "ammo": ""}), Content.ammo_info("556"))
	check("the cone is built from the gun, ammo, skill, stats, encumbrance and aim", parts.has_all(["gun", "ammo", "skill", "stats", "encumbrance", "aim"]), parts.keys())
	s.skills = old_skills

	# ------------------------------------------------------------ gun sounds
	var gun_variants: bool = Sound.effects.get("fire_gun", []).any(func(e): return e.variants.any(func(v): return v != "default"))
	check("a gun without its own sound borrows one of its caliber or kind (in a pack with guns' own sounds)", Sfx.gun_variant("m4a1") != "default" or not gun_variants, [Sound.current, Sfx.gun_variant("m4a1")])
	if cbn():   # (Cataclysm's own content)
		check("bigger calibers sound deeper", Sfx.caliber_pitch("50bmg") < Sfx.caliber_pitch("9mm"), [Sfx.caliber_pitch("50bmg"), Sfx.caliber_pitch("9mm")])

	# ------------------------------------------------------------ hordes
	var h = w.horde
	var t0: float = Game.time
	var old_peak: float = h.peak
	h.peak = 100.0
	var sizes := {}
	for day in [3, 60, 120]:
		Game.time = day * 86400.0
		var n := 0
		for i in 5:
			n += h.pick_members().size()
		sizes[day] = n / 5.0
	Game.time = t0
	h.peak = old_peak
	check("hordes grow in number with the days (day 120 is several times day 3)", sizes[120] > sizes[3] * 3.0 and sizes[60] > sizes[3] * 1.8, sizes)
	check("a late horde looks like a horde (40+ monsters, medium size)", sizes[120] >= 40.0, sizes)

	# ------------------------------------------------------------ portraits
	Settings.show_portraits = true
	hud._rebuild_survivors()
	var r: Dictionary = hud.surv_rows.get(s, {})
	check("the survivor list has a portrait next to each name", r.get("portrait") != null and r.portrait.who == s)
	var ov: Array = s.overlay_ids()
	check("the portrait draws the same clothes as the map", ov.size() == s._ov_ids.size(), ov)
	Settings.show_portraits = false
	hud._rebuild_survivors()
	check("Display > portraits off hides them", hud.surv_rows.get(s, {}).get("portrait") == null)
	Settings.show_portraits = true
	hud._rebuild_survivors()

	# ------------------------------------------------------------ 30 days
	var before: float = Game.time
	DebugMenu.skip_days(w, 30.0)
	check("debug: skip 30 days moves the clock a month", is_equal_approx(Game.time - before, 30.0 * 86400.0))
	Game.time = before
	w.env._last_t = Game.time

	# ------------------------------------------------------------ crops, seasons
	var seed_id := ""
	for id in Content.items:
		if Farming.is_seed(id):
			seed_id = id
			break
	var gh0: float = Farming.grow_hours(w, seed_id)
	Content.balance().farming["growth_speed"] = 2.0
	var gh1: float = Farming.grow_hours(w, seed_id)
	Content.balance().farming["growth_speed"] = 1.0
	check("Crop growth speed 2 halves the growing time", absf(gh1 - gh0 / 2.0) < 1.0, [gh0, gh1])
	var keys: Array = Difficulty.OPTIONS.map(func(o): return o.key)
	check("difficulty has Season length and Crop growth speed", "season_days" in keys and "crop_growth" in keys)

	# ------------------------------------------------------------ difficulty search
	var dp = load("res://scripts/ui/difficulty_panel.gd").new("new", {})
	hud.add_child(dp)
	await get_tree().process_frame
	dp._search.text = "crop"
	dp._filter()
	var shown: Array = []
	for k in dp._row_nodes:
		if dp._row_nodes[k].visible:
			shown.append(k)
	check("the difficulty search shows only matching options", "crop_growth" in shown and shown.size() < 4, shown)
	dp._search.text = ""
	dp._filter()
	var all_shown: bool = dp._row_nodes.values().all(func(n): return n.visible)
	check("clearing the search shows everything again", all_shown)
	dp.queue_free()

	# ------------------------------------------------------------ keybinds
	var saved: Dictionary = Settings.keybinds.duplicate()
	Settings.keybinds = {}
	KB.set_keys("throw", [KEY_T])
	var ev := InputEventKey.new()
	ev.physical_keycode = KEY_T
	ev.pressed = true
	check("a rebound key fires its action", ev.is_action_pressed("throw"))
	var evg := InputEventKey.new()
	evg.physical_keycode = KEY_G
	evg.pressed = true
	check("…and the old key no longer does", not evg.is_action_pressed("throw"))
	check("the guide names the player's keys", Guide.with_keys("{throw}") == KB.key_name(KEY_T) and Guide.with_keys("{move}") == "WASD", Guide.with_keys("{throw} {move}"))
	check("used_by finds what a key is bound to", KB.used_by(KEY_SPACE) == "pause")
	var sp = load("res://scripts/ui/settings_panel.gd").new(main)
	hud.add_child(sp)
	await get_tree().process_frame
	var names: Array = []
	for c in sp.get_children():
		names.append(str(c.name))
	check("Settings has a Controls tab with every action", sp._key_btns.size() == KB.ACTIONS.size(), names)
	sp._start_capture("reload", 0)
	var ek := InputEventKey.new()
	ek.physical_keycode = KEY_SPACE
	ek.pressed = true
	sp._input(ek)
	check("binding a used key takes it off the other action", KB.bound("reload")[0] == KEY_SPACE and not KEY_SPACE in KB.bound("pause"), [KB.bound("reload"), KB.bound("pause")])
	sp.queue_free()
	KB.reset_all()
	check("Reset all keys restores the defaults", KB.bound("pause") == [KEY_SPACE] and KB.bound("throw") == [KEY_G])
	Settings.keybinds = saved
	KB.apply()
	Settings.save()
	var bad: Array = []
	for f in ["res://scripts/main.gd", "res://scripts/ui/hud.gd", "res://scripts/world/world.gd"]:
		var src := FileAccess.get_file_as_string(f)
		for k in ["KEY_F5", "KEY_F9", "KEY_F12", "KEY_F3", "KEY_G"]:
			if src.contains("keycode == " + k):
				bad.append([f, k])
	check("no hard-coded game keys left", bad.is_empty(), bad)

	# ------------------------------------------------------------ translations
	var mp = load("res://scripts/ui/mod_panel.gd").new()
	hud.add_child(mp)
	await get_tree().process_frame
	var tabs: Array = []
	for c in mp.tabs.get_children():
		tabs.append(str(c.name))
	check("the mod manager has a Translations tab", tabs.has("Translations") and mp.tl_list.get_child_count() >= 2, tabs)
	mp.queue_free()
	var mo := _make_mo([["", "", "Language: xx\nX-Language-Name: Testish\nPlural-Forms: nplurals=2; plural=(n != 1);\n"],
		["", "Pause", "Pauza"], ["tool quality name", "hammering", "młotkowanie"], ["", "%d day|%d days", "%d dzień|%d dni"]])
	var po: Dictionary = Lang.parse_mo(mo)
	check("a .mo file reads like a .po (header, context, plurals, UTF-8)", po.header.get("X-Language-Name") == "Testish" and po.entries.size() == 3 and po.entries.any(func(e): return e.ctx == "tool quality name" and e.strs == ["młotkowanie"]) and po.entries.any(func(e): return e.id_pl == "%d days" and e.strs.size() == 2), po)
	DirAccess.make_dir_recursive_absolute("user://lang/xx")
	var f := FileAccess.open("user://lang/xx/content.mo", FileAccess.WRITE)
	f.store_buffer(mo)
	f.close()
	# (a language is offered when the game itself is translated into it: a game.po)
	f = FileAccess.open("user://lang/xx/game.po", FileAccess.WRITE)
	f.store_string("msgid \"\"\nmsgstr \"\"\n\"Language: xx\\n\"\n\"X-Language-Name: Testish\\n\"\n")
	f.close()
	check("languages in your own folder are found", Lang.languages([]).has("xx"))
	var prev: String = Lang.code
	Lang.setup("xx", [])
	check("a translation from a .mo works, contexts kept apart", Lang.t("Pause") == "Pauza" and Lang.c("hammering", "tool quality name") == "młotkowanie" and Lang.t("hammering") == "hammering" and Lang.n("%d day", "%d days", 5) == "%d dni", [Lang.t("Pause"), Lang.c("hammering", "tool quality name"), Lang.t("hammering")])
	Lang.setup(prev, [])
	DirAccess.remove_absolute("user://lang/xx/content.mo")
	DirAccess.remove_absolute("user://lang/xx/game.po")
	DirAccess.remove_absolute("user://lang/xx")
	var readme := FileAccess.get_file_as_string("res://lang/README.txt")
	check("the translation readme explains using Cataclysm's file", readme.contains("LC_MESSAGES") and readme.contains("msgunfmt"))

	await get_tree().process_frame
	await get_tree().process_frame
	finish()


## A little .mo file: [context, original ("|" between plural forms), translation].
func _make_mo(entries: Array) -> PackedByteArray:
	var origs: Array = []
	var trans: Array = []
	for e in entries:
		var o: String = (str(e[0]) + "\u0004" if str(e[0]) != "" else "") + str(e[1])
		origs.append(_nul(o))
		trans.append(_nul(str(e[2])))
	var n := entries.size()
	var head := 28
	var o_tab := head
	var t_tab := o_tab + n * 8
	var data_at := t_tab + n * 8
	var out := PackedByteArray()
	out.resize(data_at)
	out.encode_u32(0, 0x950412de)
	out.encode_u32(4, 0)
	out.encode_u32(8, n)
	out.encode_u32(12, o_tab)
	out.encode_u32(16, t_tab)
	var at := data_at
	for i in n:
		out.encode_u32(o_tab + i * 8, origs[i].size())
		out.encode_u32(o_tab + i * 8 + 4, at)
		out.append_array(origs[i])
		out.append(0)
		at += origs[i].size() + 1
	for i in n:
		out.encode_u32(t_tab + i * 8, trans[i].size())
		out.encode_u32(t_tab + i * 8 + 4, at)
		out.append_array(trans[i])
		out.append(0)
		at += trans[i].size() + 1
	return out


## UTF-8 bytes, with "|" in the text turned into NUL bytes (plural forms).
func _nul(s: String) -> PackedByteArray:
	var out := PackedByteArray()
	var parts := s.split("|")
	for i in parts.size():
		if i > 0:
			out.append(0)
		out.append_array(parts[i].to_utf8_buffer())
	return out
