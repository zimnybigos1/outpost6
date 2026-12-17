## Credits, hauling with a load in the hands, thrown guns staying guns,
## scopes, the removed send-horde key, and the GDScript warning settings.
## suites: core cbn (the checks marked "if cbn()" are on Cataclysm's own content)
extends "res://tests/lib/test_case.gd"
const Throwing = preload("res://scripts/game/throwing.gd")
const Gunmods = preload("res://scripts/game/gunmods.gd")
const KB = preload("res://scripts/core/keybinds.gd")
const Credits = preload("res://scripts/ui/credits_panel.gd")
const Downloads = preload("res://scripts/core/downloads.gd")
const Jobs = preload("res://scripts/game/jobs.gd")




func cone(s, gid: String, ammo: String) -> float:
	var sk := str(Content.item(gid).get("skill", "rifle"))
	s.skills = {"gun": 10, sk: 10}
	s.inventory.append({"id": gid, "n": 1, "loaded": 1, "ammo": ammo})
	s.wield = s.inventory.size() - 1
	s.aim_level = 1.0
	s.recoil = 0.0
	var d: float = s.current_dispersion()
	s.inventory.pop_back()
	s.wield = -1
	return d


func run(main) -> void:
	var w = main.world
	var map = w.map
	w.horde.next_time = Game.time + 1e9
	var s = w.survivors[0]
	var keep_skills: Dictionary = s.skills.duplicate()
	var keep_inv: Array = s.inventory.duplicate()
	var keep_wield: int = s.wield

	# ------------------------------------------------------------ scopes
	var barrett := cone(s, "m107a1", "50bmg")
	var m4 := cone(s, "m4a1", "556")
	if cbn():   # (Cataclysm's own content)
		check("a scoped Barrett is several times as precise as an M4", barrett * 4.0 < m4, [barrett, m4])
	check("a master's aimed Barrett cone is under a degree", barrett < 60.0, barrett)
	s.skills = keep_skills

	# ------------------------------------------------------------ thrown guns
	s.inventory = []
	var gun := {"id": "m4a1", "n": 1, "loaded": 12, "ammo": "556", "mods": []}
	s.inventory.append(gun)
	s.wield = 0
	var c0: Vector2i = s.cell()
	var to: Vector2i = map.nearest_passable(c0 + Vector2i(3, 0))
	var ok: bool = Throwing.throw_wielded(w, s, to)
	for i in 60:
		Throwing.tick(w, 0.05)
	var landed = null
	for cc in [to] + [to + Vector2i(1, 0), to + Vector2i(-1, 0), to + Vector2i(0, 1), to + Vector2i(0, -1), to + Vector2i(1, 1), to + Vector2i(-1, -1), to + Vector2i(2, 0), to + Vector2i(-2, 0), c0]:
		for it in map.items_at(cc):
			if it.id == "m4a1":
				landed = it
	if cbn():   # (Cataclysm's own content)
		check("a thrown gun lands as the same gun (magazine and ammo kept)", ok and landed != null and Gunmods.is_gun(landed) and int(landed.get("loaded", 0)) == 12 and str(landed.get("ammo", "")) == "556", landed)
	var spot: Vector2i = map.nearest_passable(c0 + Vector2i(0, 2))
	map.add_item(spot, {"id": "m4a1", "n": 2})
	var fixed: Array = map.items_at(spot).filter(func(it): return it.id == "m4a1")
	if cbn():   # (Cataclysm's own content)
		check("a gun that lost its gun fields (old saves) is a gun again, one by one", fixed.size() == 2 and fixed.all(func(it): return Gunmods.is_gun(it) and int(it.n) == 1), fixed)
	s.inventory = []
	s.inventory_add({"id": "m4a1", "n": 1})
	if cbn():   # (Cataclysm's own content)
		check("…also when picked up", s.inventory.size() == 1 and Gunmods.is_gun(s.inventory[0]), s.inventory)

	# ------------------------------------------------------------ no send-horde key
	check("the send-horde key is gone", not InputMap.has_action("debug_horde") and KB.entry("debug_horde").is_empty())

	# ------------------------------------------------------------ hauling with the hands
	# (UnDeadPeople has "wielded" sprites for both the 2x4 and the rifle; the default
	# tileset has neither)
	var old_tileset: String = Content.tileset_name
	Content.load_tileset("MSX++UnDeadPeopleEdition")
	s.inventory = []
	var rifle := {"id": "m4a1", "n": 1, "loaded": 0, "ammo": ""}
	s.inventory.append(rifle)
	s.wield = 0
	s.carrying = [{"id": "2x4", "n": 4}, {"id": "nail", "n": 20}]
	s.settle_hands()
	var h: Dictionary = s.hands_item()
	check("the bulkiest hauled thing is carried in the hands", not h.is_empty() and h.id == "2x4", h)
	check("…the weapon stays theirs (slung)", is_same(s.wielded(), rifle))
	var vol_with: float = s.carried_volume_ml()
	check("…and the load in the hands takes no pack room", vol_with < Content.item_volume_ml("2x4", 4), [vol_with, Content.item_volume_ml("2x4", 4)])
	var ov: Array = s.overlay_ids()
	check("…it shows in their hands, not the rifle", ov.any(func(x): return str(x).contains("2x4")) and not ov.any(func(x): return str(x).contains("wielded_m4a1")), ov)
	# put down to fight: a trip hauling it lets it go
	var bp_cell: Vector2i = map.nearest_passable(c0 + Vector2i(4, 4))
	var trip = Jobs.TripJob.new("test")
	trip.loads.append([h, bp_cell])
	s.job = trip
	var before: int = map.items_at(s._drop_cell()).filter(func(it): return it.id == "2x4").size()
	s.free_hands()
	var after: int = map.items_at(s._drop_cell()).filter(func(it): return it.id == "2x4").size()
	check("to fight, they put the load down at their feet", s.hands_item().is_empty() and after > before and not s.carrying.any(func(it): return it.id == "2x4"), [after, before, s.carrying])
	check("…and the haul no longer counts it as coming", trip.loads.is_empty())
	check("…their weapon is back in hand", is_same(s.wielded(), rifle) and s.overlay_ids().any(func(x): return str(x).contains("m4a1")), s.overlay_ids())
	Content.load_tileset(old_tileset)
	s.job = null
	s.carrying = []
	s.inventory = keep_inv
	s.wield = keep_wield

	# ------------------------------------------------------------ credits
	var mt: String = Credits.main_text()
	check("credits name the author", mt.contains("[url=%s]ZimnyBigos1[/url]" % Credits.AUTHOR_URL))
	check("…with the game's own pages at the top", mt.find(Credits.ITCH_URL) < mt.find("About the game") and mt.find(Credits.GITHUB_URL) < mt.find("About the game") and mt.find(Credits.ITCH_URL) > 0)
	check("credits say it's an unofficial Cataclysm fan game", mt.contains("fan game") and mt.contains("not made or endorsed"))
	check("Claude is in the credits", mt.contains("Claude") and mt.contains("Anthropic"))
	var br: String = load("res://scripts/ui/bug_report.gd").text()
	check("the bug report has the system, settings and log lines", br.contains("### Game and system") and br.contains(OS.get_name()) and br.contains("Tileset".to_lower()) and br.contains("```"), br.substr(0, 300))
	check("a GitHub bug report form ships with the project", FileAccess.file_exists("res://.github/ISSUE_TEMPLATE/bug_report.yml"))
	var has_bn: bool = Downloads.status().where != ""
	var has_cc: bool = Downloads.sounds_status().where != ""
	check("credits cover the licence, AI use and the engine", mt.contains("MIT licence") and mt.contains("AI use") and mt.contains("Godot"))
	check("…always thanking Cataclysm, Dark Days Ahead and Bright Nights, with their GitHub pages and licence", mt.contains("Thank you, Cataclysm") and mt.contains(Credits.CATACLYSM_URL) and mt.contains(Credits.CDDA_URL)
		and mt.contains(Credits.CBN_URL) and mt.contains("CC BY-SA 3.0") and mt.contains("everyone who has worked on these games"))
	check("…pointing to Imported content when something was imported", mt.contains("are under Imported content") == (has_bn or has_cc), [has_bn, has_cc])
	check("an Imported content tab only when something was imported, with the licences in full", Credits.has_imported() == (has_bn or has_cc)
		and (not has_bn or (Credits.imported_text().contains("Attribution-ShareAlike 3.0") and Credits.imported_text().contains("does not modify these files")))
		and (not has_cc or Credits.imported_text().contains("Attribution-ShareAlike 4.0")))
	check("…the Cataclysm tilesets no longer shipped (nor credited)", not mt.contains("RetroDays") and not DirAccess.dir_exists_absolute("res://data/tilesets/RetroDaysTileset"))
	check("…UltiCa no longer shipped (nor credited)", not mt.contains("Ultimate Cataclysm") and not DirAccess.dir_exists_absolute("res://data/tilesets/UltimateCataclysm"))
	var st: String = Credits.sounds_text(true)
	var cc_imported: bool = Downloads.imported().get("soundpacks", []).has("CC-Sounds")
	check("every imported sound's author is listed (from the packs' credits files)", not cc_imported or (st.count("\n") > 200 and st.contains("freesound.org") and Credits.imported_text().contains("Imported sounds")), st.count("\n"))
	var lt: String = Credits.licences_text()
	check("Godot's licence and third-party notices are included", lt.contains("Permission is hereby granted") and lt.contains("FreeType"))
	check("…and no \"What you added\" section (that's under Imported content)", not lt.contains("What you added") and not lt.contains("Attribution-ShareAlike 3.0"))
	var cp = Credits.new()
	add_child(cp)
	await get_tree().process_frame
	check("the credits window has its tabs, no Sounds tab (Imported content when there is some)", cp.get_child_count() == (3 if Credits.has_imported() else 2)
		and str(cp.get_child(cp.get_child_count() - 1).name) == "Licences")
	cp.queue_free()

	check("…and the news on X", mt.contains(Credits.X_URL) and Credits.X_URL == "https://x.com/decentupdates")
	check("made for Godot 4.8 (the version it's tested on)", ProjectSettings.get_setting("application/config/features").has("4.8")
		and Engine.get_version_info().major == 4 and Engine.get_version_info().minor >= 8, [ProjectSettings.get_setting("application/config/features"), Engine.get_version_info().string])

	# ------------------------------------------------------------ warnings
	check("style warnings that don't point at problems are off", int(ProjectSettings.get_setting("debug/gdscript/warnings/static_called_on_instance", 1)) == 0 and int(ProjectSettings.get_setting("debug/gdscript/warnings/integer_division", 1)) == 0)

	await get_tree().process_frame
	await get_tree().process_frame
	finish()
