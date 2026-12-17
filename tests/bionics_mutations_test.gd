## Bionics and mutations: bionic modules installed and removed on an
## Autodoc (odds, anesthetic, failure), bionic power and its sources (a
## battery socket charged from battery cells), what bionics do (stats,
## armour, light, night vision, blades, a laser, nanites, tools), survivors
## switching them on their own; mutagen's good and bad changes (CBN's 1 in 3
## bad, Stable Genes), mutations replacing each other, prerequisites and
## upgrades, purifier, active mutations, visual-only ones; professions with
## bionics and mutations, Sly Marbo; the Bionics and Mutations windows, and
## saving.
extends "res://tests/lib/test_case.gd"
const Bionics = preload("res://scripts/game/bionics.gd")
const Mutations = preload("res://scripts/game/mutations.gd")
const Surgery = preload("res://scripts/game/surgery.gd")
const Needs = preload("res://scripts/game/needs.gd")
const Traits = preload("res://scripts/game/traits.gd")
const Armor = preload("res://scripts/game/armor.gd")
const Jobs = preload("res://scripts/game/jobs.gd")
const Lighting = preload("res://scripts/world/lighting.gd")
const SaveGame = preload("res://scripts/game/save_game.gd")


func _run_for(w, hours: float) -> void:
	var t_end: float = Game.time + hours * 3600.0
	var i := 0
	while Game.time < t_end:
		w._tick(0.1)
		i += 1
		if i % 40 == 0:
			await get_tree().process_frame


func adjusted_or(plan: Dictionary) -> float:
	return Surgery.adjusted_skill(plan.operator) if plan.operator != null else 0.0


func _clear(w, c: Vector2i) -> void:
	var map = w.map
	if map.has_furn(c):
		map.set_furn(c, "f_null")
	if not map.passable_s(c):
		map.set_ter(c, "t_floor")


func run(main) -> void:
	var w = main.world
	var map = w.map
	w.horde.next_time = Game.time + 1e9
	Game.paused = false
	var s = w.survivors[0]
	var t = w.survivors[1]

	# ---------------------------------------------------------------- data
	check("bionics are loaded, with their modules (BIONIC_ITEM)", Content.bionics.has("bio_power_storage") and Bionics.of_item("bio_power_storage") == "bio_power_storage" and Bionics.difficulty("bio_nanobots") >= 5)
	check("the base mutations are generic: no animal lines, only the one mutagen", Content.items.has("mutagen") and (cbn() or (not Content.items.has("mutagen_feline") and not Content.mutations.has("FELINE_EARS"))))
	var goods := 0
	var bads := 0
	for id in Content.mutations:
		if Mutations.mutation_ok(s, str(id), false, false):
			if Traits.points(str(id)) > 0:
				goods += 1
			elif Traits.points(str(id)) < 0:
				bads += 1
	check("mutagen has good and bad changes to give", goods >= 8 and bads >= 6, [goods, bads])
	if not cbn():
		var no_fx: Array = Content.mutations.keys().filter(func(k): return Mutations.mutation_ok(s, str(k), false, false) and Mutations.effect_text(str(k)) == Lang.t("no effect in Outpost 6 yet"))
		check("every base mutation does something or is a look", no_fx.is_empty(), no_fx)
	check("the Autodoc odds: CBN's formula (unskilled: poor; a trained medic: good)", Surgery.chance(3.2, 5) < 15 and Surgery.chance(27.0, 5) > 50, [Surgery.chance(3.2, 5), Surgery.chance(27.0, 5)])

	# --------------------------------------------------------------- power
	Bionics.install(s, "bio_power_storage")
	check("power storage: 100 kJ of bionic power", is_equal_approx(Bionics.max_power(s), 100000.0))
	Bionics.install(s, "bio_metabolics")
	s.bio_power = 0.0
	var k0: float = s.kcal_deficit
	await _run_for(w, 0.05)
	check("a metabolic interchange makes power from calories", s.bio_power > 1000.0 and s.kcal_deficit > k0, [s.bio_power, s.kcal_deficit - k0])
	Bionics.install(t, "bio_power_storage")
	Bionics.install(t, "bio_batteries")
	t.bio_power = 0.0
	Bionics.add_fuel(t, "bio_batteries", "battery", 50)
	Bionics.set_on(t, "bio_batteries", true, true)
	await _run_for(w, 0.05)
	check("a battery system burns battery charges it was given into power", t.bio_power > 10000.0, t.bio_power)
	# they charge it from a battery cell in the stores when low
	t.bio_fuel = {}
	t.bio_power = 0.0
	var bc: Vector2i = map.nearest_passable(w.base_center + Vector2i(2, 0))
	map.add_item(bc, {"id": "medium_battery_cell", "n": 1, "loaded": 600})
	check("a charged cell lying about: 'Charge …' in its right-click menu", main.hud.item_actions("medium_battery_cell", bc, t).any(func(a): return str(a[1]).begins_with("bio_charge:")))
	t.bio_cd.erase("fuel_look")   # (they looked a moment ago, before there was a cell)
	var fuel_job = w.needs.bionic_fuel_job(t)
	check("low on power, they go and charge it from a battery cell", fuel_job is Jobs.BionicFuelJob and fuel_job.cell_item != null)
	if fuel_job != null:
		t.give_order(fuel_job)
		var tf: float = Game.time + 3600.0
		while Game.time < tf and t.job == fuel_job:
			w._tick(0.1)
			await get_tree().process_frame
	var left := -1
	for it in map.items_at(bc):
		if it.id == "medium_battery_cell":
			left = int(it.get("loaded", 0))
	t.position = map.center(map.nearest_passable(s.cell() + Vector2i(0, 4)))   # (out of the laser's way, further on)
	check("…the cell's charge goes into the socket (the cell stays, flat)", float(t.bio_fuel.get("bio_batteries", {}).get("battery", 0.0)) >= 500.0 and left == 0, [t.bio_fuel, left])

	# ---------------------------------------------------------- what they do
	var st0: int = s.st
	Bionics.install(s, "bio_str_enhancer")
	Needs._update_stats(s)
	check("muscle fibres: +2 Strength", s.st == st0 + 2, [st0, s.st])
	Bionics.install(s, "bio_carbon")
	if not cbn():
		check("subdermal plating: armour all over the body", Bionics.protection(s, "torso", "bash") >= 4.0 and Bionics.protection(s, "leg_l", "cut") >= 4.0 and Bionics.protection(s, "head", "bullet") >= 3.0)
		check("every base bionic has 'Bionic' in its name", Content.bionics.keys().all(func(k): return Bionics.name_of(str(k)).contains("Bionic")), Content.bionics.keys().filter(func(k): return not Bionics.name_of(str(k)).contains("Bionic")))
	Bionics.install(s, "bio_flashlight")
	s.bio_power = 50000.0
	Bionics.set_on(s, "bio_flashlight", true, true)
	check("a cranial flashlight lights the way while on", Lighting.carried_lum(s) >= 300.0, Lighting.carried_lum(s))
	Bionics.install(s, "bio_night_vision")
	var dim0: float = Traits.dim(s, 3.5)
	Bionics.set_on(s, "bio_night_vision", true, true)
	check("night vision: they see with less light while on", Traits.dim(s, 3.5) < dim0, [dim0, Traits.dim(s, 3.5)])
	Bionics.install(s, "bio_tools")
	check("a bionic toolkit is a hammer (and more)", s.quality_level("HAMMER") >= 3 and s.quality_level("SCREW") >= 1)
	Bionics.install(s, "bio_claws")
	var held0: Dictionary = s.wielded()
	var n_inv: int = s.inventory.size()
	Bionics.set_on(s, "bio_claws", true, true)
	check("bionic blades out: wielded (what they held goes back in the pack)", s.wielded().get("id", "") == "bio_claws_weapon" and s.melee_weapon().get("id", "") == "bio_claws_weapon"
		and s.inventory.size() == n_inv and (held0.is_empty() or s.inventory.has(held0)), s.wielded())
	check("…not in the pack, so never dropped or stored", not s.inventory.any(func(x): return x.has("bionic")))
	Bionics.set_on(s, "bio_claws", false, true)
	check("…and away again: hands free", s.wielded().get("id", "") != "bio_claws_weapon")
	Bionics.set_on(s, "bio_claws", true, true)
	if not s.inventory.is_empty():
		s.wield_item(0)
		Bionics.sync_weapon(s)
		check("wielding something else puts the blades away (switched off)", not Bionics.is_on(s, "bio_claws") and not s.wielded().has("bionic"))
	Bionics.install(s, "bio_nanobots")
	s.hp = s.max_hp * 0.5
	s.bio_power = 100000.0
	var hp0: float = s.hp
	Bionics.set_on(s, "bio_nanobots", true, true)
	await _run_for(w, 0.2)
	check("repair nanites mend wounds, paying power", s.hp > hp0 + 5.0 and s.bio_power < 100000.0, [hp0, s.hp, s.bio_power])
	check("switched on, a bionic stays on only while there's power for it", Bionics.react_cost("bio_flashlight") > 0.0)
	# the laser, at a zombie in front
	Bionics.install(s, "bio_laser")
	s.bio_power = 100000.0
	var oi := 0
	for o in w.survivors:
		if o != s:
			oi += 1
			o._cancel_job()
			o.position = map.center(map.nearest_passable(s.cell() + Vector2i(-2 - oi, 5)))   # (well out of the laser's way)
	var zc: Vector2i = map.nearest_passable(s.cell() + Vector2i(4, 0))
	for x in range(1, 4):
		_clear(w, s.cell() + Vector2i(x, 0))
	var z = w.spawn_monster("mon_zombie", zc, false)
	var zhp: float = z.hp
	Bionics.set_on(s, "bio_laser", true, true)
	check("the bionic laser out: wielded, a gun with as many shots as there's power for", s.wielded().get("id", "") == "bio_laser_gun" and s.can_shoot() and int(s.wielded().loaded) == 10, s.wielded())
	check("…its range and its rate of fire its own", s.engage_range() >= 10.0 and s.fire_delay() >= 0.9 and s.fire_delay() <= 1.5, [s.engage_range(), s.fire_delay()])
	var hits := 0
	for k in 6:
		s.bio_power = 100000.0
		var Combat = load("res://scripts/game/combat.gd")
		Combat.fire(w, s, (z.position - s.position).angle())
		if z.hp < zhp or not z.alive:
			hits += 1
	check("…fired like a gun: it burns a zombie, paid in power", (not z.alive or z.hp < zhp) and s.bio_power < 100000.0, [zhp, z.hp, hits, s.bio_power])
	s.bio_power = 0.0
	check("…and with no power, no shots", not s.can_shoot())
	s.bio_power = 100000.0
	Bionics.set_on(s, "bio_claws", true, true)
	check("bringing out the blades puts the laser away", not Bionics.is_on(s, "bio_laser") and s.wielded().get("id", "") == "bio_claws_weapon")
	Bionics.set_on(s, "bio_claws", false, true)
	if z.alive:
		z.take_damage(9999, null)
	# their own decisions
	var u = w.survivors[2] if w.survivors.size() > 2 else t
	Bionics.install(u, "bio_power_storage")
	Bionics.install(u, "bio_flashlight")
	u.bio_power = 80000.0
	Bionics.decide(u)
	var dark: bool = float(w.light_at(u.cell())) < 3.5
	check("they switch a light on themselves when it's dark (off by day)", Bionics.is_on(u, "bio_flashlight") == dark, [dark, Bionics.is_on(u, "bio_flashlight")])
	check("the sheet says what each one does", Bionics.effect_text("bio_str_enhancer").contains("+2") and Bionics.effect_text("bio_carbon") != "")

	# --------------------------------------------------------------- surgery
	var ad: Dictionary = Surgery.find(w)
	if ad.is_empty():
		var dc: Vector2i = w.base_center + Vector2i(-3, 3)
		for x in range(-1, 3):
			for y in range(-1, 2):
				_clear(w, dc + Vector2i(x, y))
		map.set_furn(dc, "f_autodoc")
		map.set_furn(dc + Vector2i(1, 0), "f_autodoc_couch")
		ad = Surgery.find(w)
	check("an Autodoc with its couch is found", not ad.is_empty())
	var p = w.survivors[1]
	var cbm_c: Vector2i = map.nearest_passable(w.base_center + Vector2i(1, 1))
	map.add_item(cbm_c, {"id": "bio_str_enhancer", "n": 1})
	var plan0: Dictionary = Surgery.plan(w, p, "bio_str_enhancer")
	check("no anesthesia kit: it can't start", str(plan0.why) != "", plan0)
	var kc: Vector2i = map.nearest_passable(w.base_center + Vector2i(-1, 1))
	map.add_item(kc, {"id": "anesthetic_kit", "n": 1, "loaded": 3000})
	var plan: Dictionary = Surgery.plan(w, p, "bio_str_enhancer")
	check("with a kit: the odds and who'd run it", str(plan.why) == "" and plan.operator != null and int(plan.chance) >= 0, plan)
	Bionics.cfg().surgery["always_succeeds"] = true
	plan = Surgery.plan(w, p, "bio_str_enhancer")
	p.give_order(Jobs.SurgeryJob.new(cbm_c, "bio_str_enhancer", plan, ad))
	var under := false
	var t_end: float = Game.time + 6.0 * 3600.0
	var i := 0
	while Game.time < t_end and not Bionics.installed(p, "bio_str_enhancer"):
		w._tick(0.1)
		i += 1
		if i % 40 == 0:
			await get_tree().process_frame
		if p.job is Jobs.SurgeryJob and p.job.phase == 4:
			under = true
	Bionics.cfg().surgery["always_succeeds"] = false
	check("the patient goes under on the Autodoc couch", under)
	check("…and comes out with the bionic installed", Bionics.installed(p, "bio_str_enhancer"))
	var kit_left := 3000
	for it in map.items_at(kc):
		if it.id == "anesthetic_kit":
			kit_left = int(it.get("loaded", 3000))
	check("…having used anesthetic from the kit (CBN: 3 x kg x minutes / 100)", kit_left == 3000 - Surgery.anesthetic_needed("bio_str_enhancer"), kit_left)
	# taking it out again
	Bionics.cfg().surgery["always_succeeds"] = true
	var rplan: Dictionary = Surgery.plan_removal(w, p, "bio_str_enhancer")
	check("a bionic can be taken out on the Autodoc (harder: difficulty + 2)", str(rplan.why) == "" and Surgery.chance(adjusted_or(rplan), 6 + 2) <= 100, rplan)
	p.give_order(Jobs.SurgeryJob.new(p.cell(), "", rplan, ad, "bio_str_enhancer"))
	t_end = Game.time + 6.0 * 3600.0
	while Game.time < t_end and Bionics.installed(p, "bio_str_enhancer"):
		w._tick(0.1)
		i += 1
		if i % 40 == 0:
			await get_tree().process_frame
	Bionics.cfg().surgery["always_succeeds"] = false
	var back := false
	for dx in range(-2, 3):
		for dy in range(-2, 3):
			for it in map.items_at(p.cell() + Vector2i(dx, dy)):
				if it.id == "bio_str_enhancer":
					back = true
	check("…out, and the module comes back", not Bionics.installed(p, "bio_str_enhancer") and back)
	Bionics.install(p, "bio_power_storage")
	Bionics.install(p, "bio_power_storage")
	Bionics.uninstall(p, "bio_power_storage")
	check("one of several power cells comes out, the other stays", Bionics.installed(p, "bio_power_storage"))
	var q = w.survivors[2] if w.survivors.size() > 2 else t
	var n0: int = q.bionics.size()
	var msg: String = Surgery.finish(w, q, "bio_nanobots", 0, null)
	check("a failed install doesn't install it (and says so)", not Bionics.installed(q, "bio_nanobots") and msg != "" and q.bionics.size() <= n0 + 1, msg)
	check("a bionic that does nothing here isn't installed", Content.bionics.has("bio_teleport") == false or Bionics.why_not_install(q, "bio_teleport") != "")

	# ------------------------------------------------------------- mutations
	var m = w.survivors[0]
	var traits0: Array = m.traits.duplicate()
	var msg2: String = Mutations.use(m, "mutagen")
	check("mutagen: a mutation (or one it needs first), and says which", m.mutated.size() >= 1 or msg2.contains("nothing changes"), [m.mutated, msg2])
	check("…and no line name in the log", not msg2.contains("Towards"), msg2)
	var Med = load("res://scripts/game/medicine.gd")
	check("…and it makes them ill: stats down, a bad mood", m.effects.has("o6_mutagen_sick") and Med.effect_mods(m).str < 0.0
		and m.morale_events.any(func(e): return e.id == "o6_morale_mutagen" and float(e.value) < -10.0), [m.effects.keys(), Med.effect_mods(m)])
	# CBN's balance: a bad change one time in three
	var good := 0
	var bad := 0
	var d = w.survivors[3] if w.survivors.size() > 3 else t
	var keep_traits: Array = d.traits.duplicate()
	for k in 240:
		d.traits = keep_traits.duplicate()
		d.mutated = []
		var got: String = Mutations.mutate_category(d, "ANY")
		if got != "" and not got.begins_with("-"):
			if Traits.points(got) > 0:
				good += 1
			elif Traits.points(got) <= 0:
				bad += 1
	check("mutagen's changes: about a third bad, the rest good", bad > 50 and bad < 110 and good > 130, [good, bad])
	var bad_r := 0
	for k in 120:
		d.traits = keep_traits.duplicate() + ["ROBUST"]
		d.mutated = ["ROBUST"]
		var got2: String = Mutations.mutate_category(d, "ANY")
		if got2 != "" and not got2.begins_with("-") and Traits.points(got2) < 0:
			bad_r += 1
	check("Stable Genes: no bad ones (CBN: only one a good one needs first)", bad_r == 0 or cbn() and bad_r <= 8, bad_r)
	d.traits = keep_traits.duplicate()
	d.mutated = []
	if not cbn():
		# prerequisites, upgrades, what cancels what
		m.traits.erase("NIGHTVISION")
		check("Glowing Eyes need Night Owl first (prereqs)", Mutations.mutate_towards(m, "NIGHTVISION2") == "NIGHTVISION" and m.traits.has("NIGHTVISION"))
		Mutations.mutate_towards(m, "NIGHTVISION2")
		check("…and then grow from it (the one it grew from goes)", m.traits.has("NIGHTVISION2") and not m.traits.has("NIGHTVISION"), m.traits)
		Mutations._gain(m, "GOODHEARING")
		Mutations._gain(m, "BADHEARING")
		check("Dull Ears cancel Sharp Ears", m.traits.has("BADHEARING") and not m.traits.has("GOODHEARING"))
		Mutations.lose(m, "LARGE")
		Needs._update_stats(m)
		var hm0: float = Traits.hp_mult(m)
		var km0: float = Traits.kcal_mult(m)
		Mutations._gain(m, "LARGE")
		Needs._update_stats(m)
		check("Big: stronger (passive_mods), tougher (hp_modifier) and hungrier", m.stat_why.get("str", []).any(func(e): return e[0] == Traits.name_of("LARGE") and int(e[1]) == 2) and Traits.hp_mult(m) > hm0 and Traits.kcal_mult(m) > km0, [m.stat_why.get("str"), Traits.hp_mult(m), Traits.kcal_mult(m), m.traits])
		Mutations._gain(m, "THICKSKIN")
		check("Tough Hide: armour", Traits.armor(m) >= 2.0)
		check("Head Bumps, Blotchy Skin: visual only", Mutations.is_visual_only("HEADBUMPS") and Mutations.effect_text("SPOTS") == Lang.t("visual only"))
		check("…and the ones that do something say what", Mutations.effect_text("QUICK").contains("1.10") and not Mutations.is_visual_only("LIGHTSTEP"))
		# active ones
		Mutations._gain(m, "BIOLUM1")
		Mutations.set_active(m, "BIOLUM1", true)
		check("Glowing Skin switched on: light", Lighting.carried_lum(m) >= 50.0, Lighting.carried_lum(m))
		Mutations.set_active(m, "BIOLUM1", false)
		Mutations._gain(m, "EATHEALTH")
		Mutations.set_active(m, "EATHEALTH", true)
		m.hp = m.max_hp * 0.5
		m.kcal_deficit = 0.0
		var mhp: float = m.hp
		await _run_for(w, 0.3)
		check("Metabolic Healing switched on: heals, paid for in food", m.hp > mhp and m.kcal_deficit > 0.0, [mhp, m.hp, m.kcal_deficit])
		Mutations.set_active(m, "EATHEALTH", false)
		# extra blows: say what they are
		check("the starting traits do what they say without Cataclysm (Tough as Nails: health)", Traits.hp_mult({"traits": ["TOUGH"]}) > 1.1)
	else:
		check("CBN: an extra attack says what it does", Mutations.effect_text("FANGS").contains("1 in"), Mutations.effect_text("FANGS"))
		check("CBN: what does nothing here is never given (Web Spinner)", not Mutations.mutation_ok(m, "WEB_SPINNER", false, false))
		check("CBN: a look only is visual only (Spots)", Mutations.effect_text("SPOTS") == Lang.t("visual only"))
	# purifier
	for k in 4:
		Mutations.use(m, "mutagen")
	var before: int = m.mutated.size()
	for k in 10:
		Mutations.use(m, "purifier")
	check("purifier takes mutations away", m.mutated.size() < before or before == 0, [before, m.mutated.size()])
	check("…never the traits they started with", traits0.filter(func(x): return x != "NIGHTVISION").all(func(x): return m.traits.has(x) or Content.as_array(Content.mutations.get(x, {}).get("types", [])).size() > 0))
	check("mutagen isn't taken on their own, for thirst (a drug)", Needs.is_drug("mutagen") and not Needs.is_drink("mutagen"))

	# --------------------------------------------------- professions, Marbo
	var Prof = load("res://scripts/game/professions.gd")
	var rng := RandomNumberGenerator.new()
	var bp: Dictionary = Content.professions.get("bio_soldier", {})
	check("a bionic profession can be picked", not bp.is_empty() and Prof.ok(bp))
	var pd: Dictionary = Prof.build(bp, true, rng)
	check("…and comes with its bionics", pd.cbms.has("bio_night_vision") or pd.cbms.size() >= 3, pd.cbms)
	pd.merge({"name": "Bio Test", "male": true, "stats": {"str": 8, "dex": 8, "int": 8, "per": 8}})
	var bs = w.add_survivor(pd)
	check("…installed, power cells full", Bionics.installed(bs, "bio_night_vision") and Bionics.max_power(bs) > 0.0 and is_equal_approx(bs.bio_power, Bionics.max_power(bs)), [bs.bionics, bs.bio_power])
	if not cbn():
		var mp: Dictionary = Content.professions.get("migo_experiment", {})
		var md: Dictionary = Prof.build(mp, false, rng)
		md.merge({"name": "Mut Test", "male": false, "stats": {"str": 8, "dex": 8, "int": 8, "per": 8}})
		var ms = w.add_survivor(md)
		check("a mutant profession: its mutations, in the Mutations window (not in traits)", Mutations.shown(ms).has("NIGHTVISION2") and Mutations.shown(ms).has("THICKSKIN") and not Mutations.shown(ms).has("NIGHTVISION"), [ms.traits, Mutations.shown(ms)])
	var dm = load("res://scripts/ui/debug_menu.gd").new(w, main.hud)
	dm._add_marbo()
	var mb = w.survivors.filter(func(x): return x.sname == "Sly Marbo")
	if not mb.is_empty():
		var mg: Dictionary = mb[0].wielded()
		check("…a machine gun, loaded, with thousands of rounds", Content.items.has("m249") == false or (mg.get("id", "") == "m249" and int(mg.get("loaded", 0)) > 0 and mb[0].ammo_carried() >= 2000), [mg.get("id", ""), mg.get("loaded", 0), mb[0].ammo_carried()])
	check("Sly Marbo: Tough as Nails, nothing else", not mb.is_empty() and mb[0].traits == ["TOUGH"], mb[0].traits if not mb.is_empty() else [])
	check("…and a body full of bionics", not mb.is_empty() and mb[0].bionics.size() >= 8 and mb[0].bio_power > 100000.0, mb[0].bionics.size() if not mb.is_empty() else 0)
	dm.free()

	# ----------------------------------------------------------- sprites
	var sp = w.survivors[0]
	sp._ov_key = []
	var ov: Array = sp.overlay_ids()
	if Content.tileset_name == "Outpostx16" or Content.tileset.has_tile("overlay_mutation_active_bio_night_vision"):
		Bionics.set_on(sp, "bio_night_vision", true, true)
		sp._ov_key = []
		ov = sp.overlay_ids()
		check("bionics and mutations show as overlays (night eyes on)", ov.has("overlay_mutation_active_bio_night_vision"), ov)
		var first_worn := -1
		var mod_at := ov.find("overlay_mutation_active_bio_night_vision")
		for k in ov.size():
			if str(ov[k]).begins_with("overlay_worn_") or str(ov[k]).contains("_worn_"):
				first_worn = k
				break
		check("…over their look, under their clothes", first_worn < 0 or mod_at < first_worn, ov)
		check("CBN's mutations have sprites too (ears, tails, horns, wings)", ["overlay_mutation_FELINE_EARS", "overlay_mutation_TAIL_LONG", "overlay_mutation_HORNS_CURLED", "overlay_mutation_WINGS_BAT", "overlay_wielded_bio_laser_gun"].all(func(x): return Content.tileset.has_tile(x)))

	# ------------------------------------------------------- progression
	check("mutagen and purifier can be made (from what's found: tainted meat, a chemistry set)", Content.recipes.values().any(func(r): return str(r.get("result", "")) == "mutagen") and Content.recipes.values().any(func(r): return str(r.get("result", "")) == "purifier") and Content.items.has("meat_tainted") and Content.items.has("chemistry_set"))
	check("the Autodoc and its couch can be built", ["autodoc", "autodoc_couch"].all(func(id): return Content.recipes.values().any(func(r): return str(r.get("result", "")) == id)))
	if not cbn():
		var zh: Array = Content.as_array(Content.harvests.get("zombie", {}).get("entries", [])) if Content.get("harvests") != null else []
		check("zombies give tainted meat when butchered", zh.is_empty() or zh.any(func(e): return str(e.get("drop", "")) == "meat_tainted"))
		var lab: Array = Content.as_array(Content.item_groups.get("lab_finale_loot", {}).get("entries", []))
		check("the lab has bionics, mutagen, anesthesia, an Autodoc and its couch", ["autodoc", "autodoc_couch", "anesthetic_kit", "chemistry_set"].all(func(id): return lab.any(func(e): return str(e.get("item", "")) == id)) and lab.any(func(e): return str(e.get("group", "")) == "o6_cbms"))

	# ------------------------------------------------------- sheet and saving
	main.hud.open_survivor_sheet(s)
	await get_tree().process_frame
	w.select(s)
	await get_tree().process_frame
	var btns: Array = main.hud.info_box.find_children("*", "Button", true, false).map(func(x): return x.text)
	check("the survivor panel has a Bionics button for those with bionics", btns.has(tr("Bionics")), btns)
	main.hud.open_bionics(s)
	await get_tree().process_frame
	var lbls: Array = main.hud.popup.find_children("*", "Label", true, false)
	check("the Bionics window: names, effects in tooltips", lbls.any(func(l): return l.text.begins_with(Bionics.name_of("bio_carbon")) and l.tooltip_text.length() > 20))
	main.hud.open_mutations(m)
	await get_tree().process_frame
	check("the Mutations window opens", main.hud.popup != null and not main.hud.popup.find_children("*", "Label", true, false).any(func(l): return l.text.contains("mostly")))
	main.hud.close_popup()
	var plain = w.survivors.filter(func(x): return x.bionics.is_empty() and Mutations.shown(x).is_empty())
	if not plain.is_empty():
		w.select(plain[0])
		await get_tree().process_frame
		var btns2: Array = main.hud.info_box.find_children("*", "Button", true, false).map(func(x): return x.text)
		check("…and none for those without", not btns2.has(tr("Bionics")) and not btns2.has(tr("Mutations")), btns2)
	var nb: int = s.bionics.size()
	var mm: Array = m.mutated.duplicate()
	s.bio_power = 12345.0
	main.save_game("bio test")
	main.load_game(SaveGame.file_for("bio test"))
	await get_tree().process_frame
	w = main.world
	var s2 = w.survivors[0]
	check("saved and loaded: bionics, power and mutations", s2.bionics.size() == nb and is_equal_approx(s2.bio_power, 12345.0) and s2.mutated == mm, [s2.bionics.size(), nb, s2.bio_power, s2.mutated, mm])

	# more power sources: a furnace burns sticks, a cable charges from a car's batteries
	var ps = w.survivors[3] if w.survivors.size() > 3 else w.survivors[1]
	Bionics.install(ps, "bio_power_storage")
	Bionics.install(ps, "bio_furnace")
	Bionics.install(ps, "bio_cable")
	ps.bio_power = 0.0
	Bionics.add_fuel(ps, "bio_furnace", "stick", 2)
	Bionics.set_on(ps, "bio_furnace", true, true)
	check("power balance: what's coming in shows (W)", Bionics.net_w(ps) > 0.0, Bionics.net_w(ps))
	for k in 30:
		Bionics.tick(ps, 1.0)
	check("the Bionic Furnace burns a stick for power", ps.bio_power > 1000.0 and float(ps.bio_fuel.bio_furnace.stick) < 2.0, [ps.bio_power, ps.bio_fuel])
	Bionics.set_on(ps, "bio_furnace", false, true)
	var pcar = w.spawn_vehicle("car", w.map.nearest_passable(ps.cell() + Vector2i(0, 12)), 0.0, 0, 100)
	ps.position = w.map.center(w.map.nearest_passable(pcar.mount_cell(Vector2i.ZERO) + Vector2i(0, 2)))
	Bionics.set_on(ps, "bio_cable", true, true)
	var pw0: float = ps.bio_power
	for k in 10:
		Bionics.tick(ps, 1.0)
	check("…and the charging cable draws on a car's batteries next to them", Bionics.cable_vehicle(ps) == pcar and ps.bio_power > pw0, [ps.bio_power, pw0])
	check("…and its drain is shown by name (night eyes: 10 W)", is_equal_approx(Bionics.drain_w("bio_night_vision"), 10.0), Bionics.drain_w("bio_night_vision"))
	w.remove_vehicle(pcar)

	# the outpost's own active mutations: Adrenal Surge on makes them faster
	var am = w.survivors[1]
	var Nd = load("res://scripts/game/needs.gd")
	if Content.mutations.has("o6_SURGE"):
		am.traits.append("o6_SURGE")
		Mutations._changed(am)
		Nd._update_stats(am)
		var sp0: float = am.speed
		Mutations.set_active(am, "o6_SURGE", true)
		Nd._update_stats(am)
		check("Adrenal Surge switched on: faster and stronger", am.speed > sp0 + 5.0, [sp0, am.speed])
		Mutations.set_active(am, "o6_SURGE", false)
		am.traits.erase("o6_SURGE")
		Mutations._changed(am)
	# roots: standing still on bare earth, barefoot, they're fed a little
	am.traits.append("ROOTS2")
	var keep_worn: Array = am.worn.duplicate()
	am.worn = []
	var soil: Vector2i = w.map.nearest_passable(w.base_center + Vector2i(0, 26))
	w.map.set_ter(soil, "t_dirt")
	w.map.set_furn(soil, "")
	am.position = w.map.center(soil)
	am.moving = false
	am.kcal_deficit = 1000.0
	am.thirst = 200.0
	Mutations.tick(am, 3600.0)
	check("Rooting Feet: food and water from the soil, standing still", am.kcal_deficit < 1000.0 and am.thirst < 200.0, [am.kcal_deficit, am.thirst])
	am.worn = keep_worn
	am.traits.erase("ROOTS2")

	if cbn():
		check("CBN: its bionics load (over a hundred)", Content.bionics.size() > 100, Content.bionics.size())
		check("CBN: its enchantments too (carbon filament)", Content.enchantments.has("ENCH_BIO_CARBON"))
		check("CBN: what does nothing here can't be installed (teleporter)", Bionics.why_not_install(s2, "bio_teleport") != "")
		check("CBN: mutagen can be made again", Content.recipes.values().any(func(r): return str(r.get("result", "")) == "mutagen"))
		check("CBN: the bionic professions can be picked (Bionic Police Officer)", Content.professions.has("bionic_cop") and load("res://scripts/game/professions.gd").ok(Content.professions.bionic_cop))
		check("CBN: its mutation lines (25)", Content.mutation_categories.size() >= 20, Content.mutation_categories.size())
		var mt = w.survivors[1]
		var got := ""
		for k in 5:
			got = Mutations.mutate_category(mt, "LUPINE")
			if got != "":
				break
		check("CBN: lupine mutagen gives a mutation (lupine, or one a lupine one needs first)", got != "", got)
		# diets: a carnivore eats no plants, a herbivore no meat; their kcal in the food tooltip
		var Tr = load("res://scripts/game/traits.gd")
		var dg = w.survivors[2]
		var keep: Array = dg.traits.duplicate()
		dg.traits.append("CARNIVORE")
		check("CBN: a Carnivore won't eat an apple but eats meat", not Tr.diet_ok(dg, "apple") and Tr.diet_ok(dg, "meat_cooked"))
		var tip: String = load("res://scripts/ui/storage_menu.gd").supply_tips(w).food
		check("CBN: …and the food tooltip counts what a Carnivore can eat", tip.contains(Tr.name_of("CARNIVORE")), tip)
		dg.traits = keep.duplicate()
		tip = load("res://scripts/ui/storage_menu.gd").supply_tips(w).food
		check("…but not without one in the outpost", not tip.contains(Tr.name_of("CARNIVORE")))
		dg.traits.append("HERBIVORE")
		check("CBN: a Herbivore won't eat meat", not Tr.diet_ok(dg, "meat_cooked") and Tr.diet_ok(dg, "apple"))
		dg.traits = keep.duplicate()
		dg.traits.append("SAPROVORE")
		check("CBN: a Saprovore eats rotten food (and isn't poisoned)", Tr.diet_ok(dg, "apple", true) and Tr.filter_effect(dg, "foodpoison", 6.0) == 0.0)
		dg.traits = keep.duplicate()
		# the sun: Troglobite out in the sun is weaker
		dg.traits.append("TROGLO3")
		Game.time += (13.0 - Game.hour_of_day()) * 3600.0 if Game.hour_of_day() < 13.0 else (37.0 - Game.hour_of_day()) * 3600.0
		dg.position = w.map.center(w.map.nearest_passable(w.base_center + Vector2i(0, 30)))
		var outdoors: bool = not load("res://scripts/game/needs.gd").is_indoors(w, dg.cell())
		check("CBN: a Troglobite outdoors by day: all stats down", not outdoors or Tr.sun_penalty(dg) >= 3, [outdoors, Tr.sun_level(dg)])
		dg.traits = keep.duplicate()
	# the windows' order: active ones first, then as the player arranged them (kept in saves)
	var Hud = load("res://scripts/ui/hud.gd")
	var lo = w.survivors[0]
	lo.ui_order = {}
	var ids := ["a", "b", "c", "d"]
	check("bionics and mutations windows: the active ones listed first", Hud.list_order(lo, "bionics", ids, func(x): return x in ["c", "d"]) == ["c", "d", "a", "b"])
	lo.ui_order["bionics"] = ["b", "d"]
	check("…then the order they were dragged into, the rest after", Hud.list_order(lo, "bionics", ids, func(x): return x in ["c", "d"]) == ["b", "d", "c", "a"])
	check("…which is saved", SaveGame.SURVIVOR_PROPS.has("ui_order"))
	finish()
