## Item use actions (CBN): switching on and off, power armour on a UPS,
## music, games, instruments, the hand crank, the solar backpack, fire
## weapons, readings; and the debug menu's events and power buttons.
extends "res://tests/lib/test_case.gd"
const IG = preload("res://scripts/core/itemgroups.gd")
const Power = preload("res://scripts/game/power.gd")
const UA = preload("res://scripts/game/use_actions.gd")
const SaveGame = preload("res://scripts/game/save_game.gd")




func item(s, id: String, full := true) -> Dictionary:
	var x := IG.make(id, 1)
	if full:
		Power.init_full(x)
	s.inventory.append(x)
	return x


func act(s, x: Dictionary, label: String, worn := false) -> String:
	for a in UA.actions(s, x, worn):
		if str(a[0]) == label:
			return UA.use(s, x, int(a[1]), worn)
	return "<no %s>" % label


func labels(s, x: Dictionary, worn := false) -> Array:
	return UA.actions(s, x, worn).map(func(a): return str(a[0]))


func run_job(w, s, n := 2000) -> void:
	for i in n:
		w._tick(0.1)
		if s.job == null or s.job.kind != "order":
			return


func button(root: Node, text: String) -> Button:
	for b in root.find_children("*", "Button", true, false):
		if b.text == text:
			return b
	return null


func run(main) -> void:
	var w = main.world
	w.horde.next_time = Game.time + 1e9
	var s = w.survivors[0]

	# ---------------------------------------------------------- debug menu
	main.hud.toggle_menu("Debug")
	await get_tree().process_frame
	var dm = main.hud.menu
	check("debug menu opens", dm != null)
	var heads: Array = []
	for b in dm.find_children("*", "Button", true, false):
		if b.text.begins_with("▾") or b.text.begins_with("▸"):
			heads.append(b.text.substr(2))
	check("events tab is grouped", heads.has("Events") and heads.has("Survivors") and heads.has("Spawning") and heads.has("Time & weather") and heads.has("Power"), heads)
	var evs: Array = w.horde.cfg().get("events", {}).keys()
	var starts := 0
	for b in dm.find_children("*", "Button", true, false):
		if b.text.begins_with("Start now: "):
			starts += 1
	check("one start button per event in the pool", starts == evs.size() and starts >= 5, [starts, evs])
	var hb: Button = null
	for b in dm.find_children("*", "Button", true, false):
		if b.text == "▸ Power":
			hb = b
	var _grid_box: Node = null
	if hb != null:
		var before: bool = hb.get_parent().get_child(hb.get_index() + 1).visible
		hb.pressed.emit()
		check("a group header opens its list", not before and hb.get_parent().get_child(hb.get_index() + 1).visible)
	# fill and empty item batteries with the buttons
	var fl := item(s, "flashlight", false)
	fl["mag"] = "light_battery_cell"
	fl["loaded"] = 3
	var fb := button(dm, "Fill item batteries and fuel (everything)")
	check("power: fill-everything button", fb != null)
	if fb != null:
		fb.pressed.emit()
		check("filling item batteries fills a flashlight", Power.charge(fl) == Power.capacity(fl) and Power.capacity(fl) > 0, Power.status(fl))
		button(dm, "Empty item batteries and fuel (everything)").pressed.emit()
		check("emptying item batteries empties it", Power.charge(fl) == 0)
	# grid batteries: put a battery down and fill it
	var bat_f := ""
	for fid in Content.furniture:
		var g: Array = load("res://scripts/game/grid.gd").active_of(fid)
		if not g.is_empty() and str(g[0]) == "battery":
			bat_f = fid
			break
	var bc: Vector2i = s.cell() + Vector2i(2, 0)
	if bat_f != "":
		w.map.set_furn(bc, bat_f)
		w.grid.tick()
		w.grid.scan()
		var gfill := button(dm, "Fill the grid's batteries")
		if gfill != null:
			gfill.pressed.emit()
		check("fill the grid's batteries", w.grid.stored > 0 and w.grid.stored >= w.grid.capacity() - 1, [w.grid.stored, w.grid.capacity()])
		var gempty := button(dm, "Empty the grid's batteries")
		if gempty != null:
			gempty.pressed.emit()
		check("empty the grid's batteries", w.grid.stored == 0)
	main.hud.toggle_menu("Debug")
	await get_tree().process_frame
	# debug-spawned batteries are full
	var spawned: Array = Power.debug_items("light_battery_cell", 1)
	check("debug-spawned battery cells are full", not spawned.is_empty() and Power.charge(spawned[0]) == Power.capacity(spawned[0]) and Power.capacity(spawned[0]) > 0, spawned)
	var sp_tool: Array = Power.debug_items("flashlight", 1)
	check("debug-spawned tools come charged", not sp_tool.is_empty() and Power.charge(sp_tool[0]) > 0, sp_tool)

	# ---------------------------------------------------------- flashlight
	var f2 := item(s, "flashlight")
	check("flashlight: Turn on", labels(s, f2) == ["Turn on"], labels(s, f2))
	check("flashlight: Use button says Turn on", s.use_label(f2) == "Turn on", s.use_label(f2))
	act(s, f2, "Turn on")
	check("flashlight turns on", f2.id == "flashlight_on")
	var c0 := Power.charge(f2)
	var dd: float = UA.device_drain()   # (electric things draw a fraction of CBN's numbers, per game second)
	check("electric things draw much less than CBN's numbers say: the clock runs fast", dd > 0.0 and dd <= 0.2, dd)
	UA.tick(w, 3600.0 / dd)
	check("a lit flashlight draws its battery (10 W: 36 kJ in what CBN counts as an hour)", c0 - Power.charge(f2) == 36, [c0, Power.charge(f2)])
	check("lit flashlight: Turn off", labels(s, f2) == ["Turn off"], labels(s, f2))
	f2["loaded"] = 5
	UA.tick(w, 3600.0 / dd)
	check("a flashlight that runs flat turns itself off", f2.id == "flashlight" and Power.charge(f2) == 0, [f2.id, Power.charge(f2)])
	var flat := act(s, f2, "Turn on")
	check("a flat flashlight won't turn on", flat != "" and f2.id == "flashlight", [flat, f2])
	var f3 := item(s, "flashlight")
	act(s, f3, "Turn on")
	act(s, f3, "Turn off")
	check("and turns off by hand", f3.id == "flashlight")
	# a stack: one off it switches on
	var pon := IG.make("folding_poncho", 3)
	s.inventory.append(pon)
	act(s, pon, "Unfold")
	check("one off a stack switches, the rest stay", pon.n == 2 and pon.id == "folding_poncho" and s.inventory.any(func(x): return x.id == "folding_poncho_on" and x.n == 1))
	# lit things carried count as light
	act(s, f3, "Turn on")
	check("a lit flashlight carried lights its holder", load("res://scripts/world/lighting.gd").item_lum_on(f3) > 0.0)

	# ---------------------------------------------------------- power armour
	for x in s.worn.duplicate():
		s.take_off(x)
	s.worn.append(IG.make("duffelbag", 1))   # (room for what's taken off)
	for id in ["power_armor_exo_1", "power_armor_plating_1", "power_armor_helmet_basic"]:
		var a := IG.make(id, 1)
		s.inventory.append(a)
		s.wear(a)
	var exo = null
	for x in s.worn:
		if x.id == "power_armor_exo_1":
			exo = x
	check("power armour frame worn", exo != null)
	check("the frame can be turned on when worn", labels(s, exo, true) == ["Turn on"], labels(s, exo, true))
	check("…but not from the pack", labels(s, {"id": "power_armor_exo_1", "n": 1}, false).is_empty())
	for x in s.inventory.duplicate():
		if Content.as_array(Content.item(x.id).get("flags", [])).has("IS_UPS"):
			s.inventory.erase(x)
	var no := act(s, exo, "Turn on", true)
	check("without a UPS it won't engage", exo.id == "power_armor_exo_1" and no.contains("UPS"), no)
	var ups := item(s, "UPS_off")
	check("a UPS takes a heavy cell", Power.capacity(ups) >= 1000, Power.status(ups))
	var c1 := Power.charge(ups)
	act(s, exo, "Turn on", true)
	var ids: Array = s.worn.map(func(x): return x.id)
	check("on: the frame and every worn piece engage", ids.has("power_armor_exo_1_on") and ids.has("power_armor_plating_1_on") and ids.has("power_armor_helmet_basic_on"), ids)
	check("engaging draws set_charges from the UPS", c1 - Power.charge(ups) == 2, [c1, Power.charge(ups)])
	var c2 := Power.charge(ups)
	UA.tick(w, 60.0 / dd)
	check("running it draws the UPS (frame 2250 W + helmet 500 W)", c2 - Power.charge(ups) >= 160 and c2 - Power.charge(ups) <= 170, c2 - Power.charge(ups))
	check("on: the frame can be turned off", labels(s, exo, true) == ["Turn off"], labels(s, exo, true))
	act(s, exo, "Turn off", true)
	ids = s.worn.map(func(x): return x.id)
	check("off: every piece disengages", ids.has("power_armor_exo_1") and ids.has("power_armor_plating_1") and ids.has("power_armor_helmet_basic"), ids)
	act(s, exo, "Turn on", true)
	ups["loaded"] = 100
	UA.tick(w, 600.0 / dd)
	ids = s.worn.map(func(x): return x.id)
	check("a flat UPS: the armour powers down, all of it", ids.has("power_armor_exo_1") and ids.has("power_armor_plating_1") and ids.has("power_armor_helmet_basic") and Power.charge(ups) == 0, [ids, Power.charge(ups)])
	for x in s.worn.duplicate():
		s.take_off(x)
	# (what doesn't fit is dropped: a big bag for what comes next)
	s.worn.append(IG.make("duffelbag", 1))

	# ---------------------------------------------------------- music, games
	var mp := item(s, "mp3")
	act(s, mp, "Listen to music")
	check("mp3 on", mp.id == "mp3_on")
	s.morale_events.clear()
	UA.tick(w, 60.0)
	check("music while it plays (morale)", s.morale_events.any(func(e): return e.id == "morale_music"))
	check("a playing mp3 can be turned off", labels(s, mp).has("Turn off"))
	act(s, mp, "Turn off")
	check("…and it is", mp.id == "mp3")
	var rd := item(s, "radio")
	check("radio: on, and the weather", labels(s, rd) == ["Turn on", "Read the weather"], labels(s, rd))
	act(s, rd, "Turn on")
	check("radio on", rd.id == "radio_on")
	var bj := item(s, "banjo", false)
	s.morale_events.clear()
	s._cancel_job()
	act(s, bj, "Play the banjo")
	check("playing an instrument is a job", s.job != null and s.job.label.begins_with("Using the banjo"))
	run_job(w, s)
	check("playing it lifts morale", s.morale_events.any(func(e): return e.id == "morale_music" and e.value > 0))
	var cards := item(s, "deck_of_cards", false)
	s.morale_events.clear()
	s._cancel_job()
	act(s, cards, "Play a game")
	run_job(w, s, 3000)
	check("cards: a game for morale", s.morale_events.any(func(e): return e.id == "morale_game"))
	var gw := item(s, "game_watch")
	check("a game watch: game and weather", labels(s, gw).has("Play a game") and labels(s, gw).has("Read the weather"), labels(s, gw))

	# ---------------------------------------------------------- crank, solar, fire, readings
	var cr := item(s, "hand_crank_charger", false)
	cr["mag"] = "light_battery_cell"
	cr["loaded"] = Power.capacity(cr) - 10
	var fat0: float = s.fatigue
	s._cancel_job()
	act(s, cr, "Crank to charge")
	run_job(w, s, 3000)
	check("cranking fills its cell", Power.charge(cr) == Power.capacity(cr), Power.status(cr))
	check("cranking is tiring", s.fatigue > fat0)
	var cr2 := item(s, "hand_crank_charger", false)
	cr2.erase("mag")
	cr2.erase("loaded")
	s._cancel_job()
	act(s, cr2, "Crank it to charge its battery")
	run_job(w, s, 50)
	check("no cell, no cranking", Power.charge(cr2) == 0)
	var pack := IG.make("solarpack", 1)
	s.inventory.append(pack)
	s.wear(pack)
	var worn_pack = null
	for x in s.worn:
		if x.id == "solarpack":
			worn_pack = x
	check("solar backpack unfolds when worn", worn_pack != null and labels(s, worn_pack, true) == ["Unfold the solar panels"], labels(s, worn_pack, true) if worn_pack else [])
	act(s, worn_pack, "Unfold the solar panels", true)
	check("…unfolded", worn_pack.id == "solarpack_on")
	ups["loaded"] = 0
	Game.time += (36 - int(Game.time / 3600.0) % 24) * 3600
	w.lighting.mark_dirty()
	var ok_sun: bool = w.lighting.daylight() > 10.0
	UA.tick(w, 3600.0)
	check("in the sun it charges the UPS", not ok_sun or Power.charge(ups) > 0, [Power.charge(ups), w.lighting.daylight()])
	var kb := item(s, "shishkebab_off")
	var lit := false
	for i in 10:
		act(s, kb, "Light")
		if kb.id == "shishkebab_on":
			lit = true
			break
	check("a fire weapon lights (fuel)", lit)
	act(s, kb, "Put out")
	check("…and goes out", kb.id == "shishkebab_off")
	var vm := item(s, "voltmeter")
	check("a voltmeter reads the grid", act(s, vm, "Measure the voltage").contains("grid"))
	var gc := item(s, "geiger_off")
	act(s, gc, "Turn on")
	check("geiger counter on and off", gc.id == "geiger_on" and labels(s, gc).has("Turn off"))
	var pb := item(s, "pipebomb", false)
	check("bombs aren't lit from the pack (throw them)", labels(s, pb).is_empty(), labels(s, pb))
	var ch := item(s, "chainsaw_off")
	act(s, ch, "Turn on")
	check("chainsaw starts", ch.id == "chainsaw_on")
	var c3 := Power.charge(ch)
	UA.tick(w, 400.0)
	check("a running chainsaw burns fuel (a charge per 4 s)", c3 - Power.charge(ch) == 100, c3 - Power.charge(ch))
	var ne := item(s, "noise_emitter")
	act(s, ne, "Turn on")
	check("noise emitter on", ne.id == "noise_emitter_on")
	var coin := item(s, "coin_quarter", false)
	var r := act(s, coin, "Flip")
	check("coin flip", r.contains("heads") or r.contains("tails"), r)

	# ---------------------------------------------------------- the context menu
	main.hud._inv_context(s, f3, false)
	var texts: Array = []
	for pm in main.hud.find_children("*", "PopupMenu", true, false):
		for i in pm.item_count:
			texts.append(pm.get_item_text(i))
	for pm in main.find_children("*", "PopupMenu", true, false):
		for i in pm.item_count:
			texts.append(pm.get_item_text(i))
	check("inventory context menu has Turn off", texts.has("Turn off"), texts)

	# ---------------------------------------------------------- save and load
	var d: Dictionary = SaveGame.world_data(w)
	var txt := JSON.stringify(d)
	check("switched-on things are saved as such", txt.contains("flashlight_on") and txt.contains("solarpack_on"))

	finish()
