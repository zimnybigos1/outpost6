## Fire modes, bayonets, underbarrel weapons, ammo conversions and the recoil
## cap.
extends "res://tests/lib/test_case.gd"
const Gunmods = preload("res://scripts/game/gunmods.gd")




func gun(id: String) -> Dictionary:
	return {"id": id, "n": 1, "loaded": 0, "ammo": ""}


func labels(g: Dictionary) -> Array:
	return Gunmods.modes(g).map(func(m): return Gunmods.mode_label(m))


func run(main) -> void:
	var w = main.world
	w.horde.next_time = Game.time + 1e9
	for m in w.monsters.duplicate():
		m.hp = 0.0
		m.die()
	var s = w.survivors[0]
	s.inventory.clear()
	s.wield = -1
	# bayonets of every kind fit
	for b in ["makeshift_bayonet", "inter_bayonet", "knife_combat", "sword_bayonet"]:
		check("%s is a gun mod that fits an AR-15" % b, Gunmods.is_mod(b) and Gunmods.why_not(gun("ar15"), b) == "", Gunmods.why_not(gun("ar15"), b))
	var ar := gun("ar15")
	s.inventory_add(ar)
	s.wield_item(s.inventory.find(ar))
	s.inventory_add({"id": "makeshift_bayonet", "n": 1})
	check("fitting a makeshift bayonet from the pack", Gunmods.attach(s, ar, "makeshift_bayonet") == "" and "makeshift_bayonet" in ar.mods, ar.get("mods"))
	print("  ar15 modes: ", labels(ar))
	check("a bayonet adds a bayonet mode", labels(ar).has("bayonet") and not labels(ar).has("bash"), labels(ar))
	check("the makeshift bayonet reaches 2", s.melee_reach() == 2.0, s.melee_reach())
	# V cycles to the bayonet: no longer ranged
	Gunmods.set_mode_where(ar, func(m): return m.melee)
	check("in bayonet mode the gun is a melee weapon", not s.is_ranged() and s.has_gun())
	ar["mode"] = 0
	check("back in a firing mode it shoots", s.is_ranged())
	Gunmods.detach(s, ar, "makeshift_bayonet")
	check("without a bayonet every gun can still bash", labels(ar).has("bash"), labels(ar))
	# built-in bayonet
	var sks := gun("sks")
	check("SKS: built-in bayonet counts", not Gunmods.bayonet(sks).is_empty() and labels(sks).has("bayonet") and "inter_bayonet" in Gunmods.all_mods(sks), labels(sks))
	check("SKS: no second bayonet", Gunmods.why_not(sks, "makeshift_bayonet") != "", Gunmods.why_not(sks, "makeshift_bayonet"))
	# CBN modes
	var m4 := gun("m4a1")
	print("  m4a1 modes: ", labels(m4))
	check("M4: semi, auto and bash", labels(m4).size() == 3 and Gunmods.modes(m4)[1].auto, labels(m4))
	# full auto at a real machine gun's pace: an M4 around 400+ rounds a minute
	s.inventory.append(m4)
	s.wield = s.inventory.size() - 1
	Gunmods.set_mode_where(m4, func(x): return x.auto)
	var rpm: float = 60.0 / s.auto_delay()
	Gunmods.set_mode_where(m4, func(x): return not x.auto and not x.melee)
	var single_rpm: float = 60.0 / s.fire_delay()
	check("M4 on full auto fires 400+ rounds a minute, about three times as fast as single shots", rpm >= 400.0 and rpm > single_rpm * 2.5, [rpm, single_rpm])
	var burst_id := ""
	for id in Content.items:
		if Content.is_gun(id):
			for mm in Content.as_array(Content.item(id).get("modes", [])):
				if typeof(mm) == TYPE_ARRAY and str(mm[0]) == "BURST" and int(mm[2]) == 3 and Content.gun_info(id).ammo_types.size() > 0:
					burst_id = id
		if burst_id != "":
			break
	check("found a gun with a 3-round burst", burst_id != "", burst_id)
	# a burst fires 3 rounds from one pull
	if burst_id != "":
		var bg := gun(burst_id)
		var ammo: Array = Content.ammo_items_for(Gunmods.ammo_types(bg))
		bg.loaded = 10
		bg.ammo = ammo[0]
		s.inventory_add(bg)
		s.wield_item(s.inventory.find(bg))
		Gunmods.set_mode_where(bg, func(m): return m.kind == "BURST")
		s.aim_angle = 0.0
		s._pull_trigger()
		for i in 60:
			if s._burst_left <= 0:
				break
			s._burst_tick(0.05)
		check("a burst fires all its rounds from one pull", int(bg.loaded) == 7, bg.loaded)
		check("then the gun waits for the next pull", s.attack_cd > 0.0 and s.attack_cd < 5.0, s.attack_cd)
	# mechanism mods add modes
	var gl := gun("glock_19")
	var why := Gunmods.why_not(gl, "glockswitch")
	check("a Glock switch fits a Glock", why == "", why)
	gl["mods"] = ["glockswitch"]
	check("and gives it an auto mode", Gunmods.modes(gl).any(func(m): return m.auto), labels(gl))
	# ammo conversions
	var conv_ok := ""
	for id in Content.items:
		if Content.is_gun(id) and Gunmods.why_not(gun(id), "retool_9mm") == "":
			conv_ok = id
			break
	check("a 9 mm conversion fits some gun", conv_ok != "", conv_ok)
	if conv_ok != "":
		var cg := gun(conv_ok)
		var before: Array = Gunmods.ammo_types(cg)
		s.inventory_add(cg)
		s.inventory_add({"id": "retool_9mm", "n": 1})
		Gunmods.attach(s, cg, "retool_9mm")
		check("and it fires 9 mm then", "9mm" in Gunmods.ammo_types(cg) and before != Gunmods.ammo_types(cg), [conv_ok, before, Gunmods.ammo_types(cg)])
	# underbarrel grenade launcher
	var ar2 := gun("ar15")
	s.inventory_add(ar2)
	s.wield_item(s.inventory.find(ar2))
	s.inventory_add({"id": "m203", "n": 1})
	why = Gunmods.attach(s, ar2, "m203")
	check("an M203 fits an AR-15", why == "", why)
	print("  ar15+m203 modes: ", labels(ar2))
	check("and adds its own fire mode", Gunmods.set_mode_where(ar2, func(m): return m.ub == "m203"), labels(ar2))
	check("in that mode the M203 is what fires", s.active_gun().id == "m203" and s.is_ranged())
	var g40: Array = Content.ammo_items_for(Gunmods.ammo_types(s.active_gun()))
	check("it takes 40 mm grenades", g40.size() > 0 and Gunmods.capacity(s.active_gun()) == 1, [g40.slice(0, 3), Gunmods.capacity(s.active_gun())])
	if g40.size() > 0:
		s.inventory_add({"id": g40[0], "n": 2})
		s.reload_t = 0.0
		check("reloading loads the launcher", s.start_reload())
		s.reload_t = 0.001
		s._finish_reload()
		check("one grenade in the launcher, the rifle untouched", int(s.active_gun().loaded) == 1 and int(ar2.loaded) == 0, [s.active_gun().loaded, ar2.loaded])
		s.attack_cd = 0.0
		s._pull_trigger()
		check("firing uses the launcher's round", int(s.active_gun().loaded) == 0)
	# recoil: no debt past the widest cone
	ar2["mode"] = 0
	ar2.loaded = 30
	ar2.ammo = Content.ammo_items_for(Gunmods.ammo_types(ar2))[0]
	s.recoil = 0.0
	for i in 200:
		s.add_recoil(3000.0)
	check("recoil stops at the widest cone", s.current_dispersion() <= s.MAX_DISPERSION + 0.1 and s.recoil <= s.MAX_DISPERSION, [s.recoil, s.current_dispersion()])
	var d0: float = s.current_dispersion()
	s.recoil = max(0.0, s.recoil - 1100.0 * 0.1)
	check("and the cone narrows right after", s.current_dispersion() < d0 - 50.0, [d0, s.current_dispersion()])
	# what still can't be fitted anywhere
	var guns: Array = []
	for id in Content.items:
		if Content.is_gun(id):
			guns.append(id)
	var none: Array = []
	for id in Content.items:
		if Gunmods.mod(id).is_empty():
			continue
		var fits := false
		for g in guns:
			if Gunmods.why_not(gun(g), id) == "":
				fits = true
				break
		if not fits:
			none.append(id)
	print("  mods that fit no gun: ", none)
	# a mod's own gun with its own slots (a custom gun mod): parts for a
	# "receiver" and a "trigger" fit it, the trigger gives it a fire mode
	Content.items["o6t_custom_gun"] = {"id": "o6t_custom_gun", "type": "GUN", "name": {"str": "test gun"}, "ammo": "9mm", "clip_size": 0, "skill": "smg",
		"valid_mod_locations": [["receiver", 1], ["trigger", 1], ["handguard", 1]], "modes": [["DEFAULT", "none", 1, ["MELEE"]]]}
	Content.items["o6t_trigger"] = {"id": "o6t_trigger", "type": "GUNMOD", "name": {"str": "test trigger"}, "location": "trigger", "mod_targets": ["o6t_custom_gun"], "mode_modifier": [["DEFAULT", "semi", 1]]}
	Content.items["o6t_handguard"] = {"id": "o6t_handguard", "type": "GUNMOD", "name": {"str": "test handguard"}, "location": "handguard", "mod_targets": ["o6t_custom_gun"], "add_mod": [["rail", 1]], "damage_modifier": 2}
	var cg: Dictionary = gun("o6t_custom_gun")
	check("a gun with only a MELEE mode can't fire yet", Gunmods.modes(cg).all(func(x): return x.melee), Gunmods.modes(cg))
	check("a mod for a slot of the mod's own naming fits", Gunmods.is_mod("o6t_trigger") and Gunmods.why_not(cg, "o6t_trigger") == "", Gunmods.why_not(cg, "o6t_trigger"))
	Gunmods.own_mods(cg).append("o6t_trigger")
	Gunmods.own_mods(cg).append("o6t_handguard")
	Gunmods._changed(cg)
	check("…and the trigger gives it a fire mode", Gunmods.modes(cg).any(func(x): return not x.melee and x.name == "semi"), Gunmods.modes(cg))
	check("a handguard adds a rail slot; a plain-number damage bonus counts", Gunmods.slots(cg).has("rail") and Gunmods.stats(cg).damage_bonus >= 2.0, [Gunmods.slots(cg), Gunmods.stats(cg).damage_bonus])
	for k in ["o6t_custom_gun", "o6t_trigger", "o6t_handguard"]:
		Content.items.erase(k)
	finish()
