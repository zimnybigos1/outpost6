## Use buttons on worn items, slings, holsters, sheathes and bandoliers (CBN
## rules), stat tooltips, and CBN starting traits (the blacklist, creation,
## effects, NPC traits, appearance).
extends "res://tests/lib/test_case.gd"
const IG = preload("res://scripts/core/itemgroups.gd")
const H = preload("res://scripts/game/holsters.gd")
const T = preload("res://scripts/game/traits.gd")
const Needs = preload("res://scripts/game/needs.gd")
const Armor = preload("res://scripts/game/armor.gd")
const Books = preload("res://scripts/game/books.gd")
const NpcAi = preload("res://scripts/game/npc_ai.gd")
const SaveGame = preload("res://scripts/game/save_game.gd")




func give(s, id: String) -> Dictionary:
	var x := IG.make(id, 1)
	s.inventory.append(x)
	return x


func worn_of(s, id: String):
	for x in s.worn:
		if x.id == id:
			return x
	return null


func person(w, traits: Array, extra := {}) -> Object:
	var d := {"name": "Test %d" % randi(), "male": true, "stats": {"str": 8, "dex": 8, "int": 8, "per": 8}, "traits": traits, "appearance": []}
	d.merge(extra, true)
	return w.add_survivor(d)


func texts(root: Node) -> Array:
	var out: Array = []
	for b in root.find_children("*", "Button", true, false):
		out.append(b.text)
	return out


func run(main) -> void:
	var w = main.world
	w.horde.next_time = Game.time + 1e9
	var s = w.survivors[0]

	# ------------------------------------------------------------ worn use buttons
	for x in s.worn.duplicate():
		s.take_off(x)
	var exo := give(s, "power_armor_exo_1")
	s.wear(exo)
	main.hud.open_inventory(s)
	await get_tree().process_frame
	check("a worn item's use action is a button in the inventory (power armour: Turn on)", texts(main.hud).has("Turn on"), texts(main.hud).filter(func(t): return t.length() < 20))
	s.take_off(worn_of(s, "power_armor_exo_1"))

	# ------------------------------------------------------------ slings
	var ar := give(s, "ar15")
	check("a rifle without a strap can't be worn", not H.slung(ar) and not s.wear(ar))
	ar["mods"] = ["shoulder_strap"]
	check("with a shoulder strap it can (CBN IS_ARMOR gunmod)", H.slung(ar))
	var vol0: float = s.carried_volume_ml()
	check("…worn on its sling", s.wear(ar) and worn_of(s, "ar15") != null)
	check("a slung gun takes no pack space", s.carried_volume_ml() < vol0)
	check("a slung gun encumbers the torso by its volume (CBN)", s.encumbrance().get("torso", 0.0) >= H.sling_enc(ar) and H.sling_enc(ar) >= 1.0, [s.encumbrance().get("torso"), H.sling_enc(ar)])
	main.hud.open_inventory(s)
	await get_tree().process_frame
	check("the inventory offers to wield a slung gun", texts(main.hud).has("Wield"))
	s.unsling(worn_of(s, "ar15"))
	check("wielding it takes it off the sling into their hands", worn_of(s, "ar15") == null and s.wielded().get("id", "") == "ar15")
	s.unwield()
	s.wear(ar)

	# ------------------------------------------------------------ holsters
	var hol := give(s, "holster")
	s.wear(hol)
	var sh := give(s, "sheath")
	s.wear(sh)
	hol = worn_of(s, "holster")
	sh = worn_of(s, "sheath")
	var glock := give(s, "glock_19")
	var knife := give(s, "knife_combat")
	var rifle := give(s, "m1a")
	check("a pistol fits a holster (HOLSTER_PISTOL / pistol skill)", H.why_not(hol, glock) == "")
	check("…not a sheath", H.why_not(sh, glock) != "")
	check("a knife fits a sheath (SHEATH_KNIFE)", H.why_not(sh, knife) == "")
	check("…not a holster", H.why_not(hol, knife) != "")
	check("a rifle is too big for a holster (max_volume)", H.why_not(hol, rifle).contains("too big"), H.why_not(hol, rifle))
	var wt0: float = s.carried_weight_total_g()
	var v1: float = s.carried_volume_ml()
	H.put(s, hol, glock)
	check("holstered: out of the pack, into the holster", not s.inventory.has(glock) and H.holds(hol).has(glock))
	check("what's holstered still weighs", absf(s.carried_weight_total_g() - wt0) < 1.0, [wt0, s.carried_weight_total_g()])
	check("…but takes no pack space", s.carried_volume_ml() < v1)
	check("a holster holds one (multi 1)", H.why_not(hol, give(s, "glock_19")).contains("full"))
	H.put(s, sh, knife)
	check("a knife in its sheath still counts as a cutting tool", s.quality_level("CUT") >= 1)
	main.hud.open_inventory(s)
	await get_tree().process_frame
	check("the inventory shows a Draw button for what's holstered", texts(main.hud).any(func(t): return t.begins_with("Draw the")))
	H.draw(s, hol, glock, true)
	check("drawing it puts it in their hands", s.wielded().get("id", "") == "glock_19" and H.holds(hol).is_empty())
	H.put(s, hol, s.wielded())
	s.unwield()
	# bandolier: rounds for reloading
	var band := give(s, "bandolier_shotgun")
	s.wear(band)
	band = worn_of(s, "bandolier_shotgun")
	var shells := IG.make("shot_00", 1)
	shells["n"] = 30
	s.inventory.append(shells)
	H.put(s, band, shells)
	check("a bandolier holds its capacity of rounds (25)", H.holds(band).size() == 1 and int(H.holds(band)[0].n) == 25 and int(shells.n) == 5, [H.holds(band), shells.n])
	s.inventory.erase(shells)
	var sg := give(s, "remington_870")
	sg["loaded"] = 0
	sg["ammo"] = ""
	s.wield_item(s.inventory.find(sg))
	check("rounds in a bandolier count as ammo carried", s.ammo_carried() >= 25, s.ammo_carried())
	s._reload_gun = s.active_gun()
	s._finish_reload()
	check("reloading draws from the bandolier", int(sg.loaded) > 0 and int(H.holds(band)[0].n) < 25 if not H.holds(band).is_empty() else int(sg.loaded) > 0, [sg.loaded, H.holds(band)])
	# in a fight: draw the better weapon
	s.unwield()
	s.attack_cd = 0.0
	glock["loaded"] = 15
	glock["ammo"] = "9mm"
	check("in a fight they draw a better weapon from a holster or sling", H.draw_better(s) and not s.wielded().is_empty())

	# ------------------------------------------------------------ stat tooltips
	s.effects["o6_flu"] = {"i": 1, "t": 3600.0, "age": 0.0}
	Needs._update_stats(s)
	var tip: String = main.hud._stat_tip(s, "str")
	check("the strength tooltip lists what changes it (flu -1)", tip.contains("flu") and tip.contains("-1"), tip)
	s.effects.erase("o6_flu")
	check("the speed tooltip lists multipliers (encumbrance…)", main.hud._speed_tip(s).begins_with("Speed"))
	check("carry, volume, dodge and HP have tooltips", main.hud._carry_tip(s).contains("strength") and main.hud._volume_tip(s).contains("L") and main.hud._dodge_tip(s).contains("Dodge") and main.hud._hp_tip(s).contains("base"))

	# ------------------------------------------------------------ the trait list
	var all: Array = T.all()
	check("CBN starting traits load (dozens pickable)", all.size() >= 80, all.size())
	var bl: Dictionary = T.cfg().get("blacklist", {})
	check("the Outpost 6 blacklist leaves those out", bl.keys().all(func(k): return not all.has(k)) and bl.size() >= 30)
	check("every pickable trait says what it does here", all.all(func(k): return T.effect_text(k) != ""), all.filter(func(k): return T.effect_text(k) == ""))
	check("no starting trait is left unhandled (blacklisted or implemented)", T.left_out().values().all(func(r): return r != "not in Outpost 6 yet"), T.left_out())
	check("appearance options: hair, eyes, skin, facial hair", T.appearance_options().size() == 5 and T.appearance_options().values().all(func(a): return a.size() >= 5))
	check("conflicting traits can't be taken together (Strong Back / Bad Back)", T.why_not_add(["STRONGBACK"], "BADBACK").contains("conflicts"))
	check("negative traits give at most 12 points", T.why_not_add(["FLIMSY2"], "SLOWHEALER2") != "" and T.why_not_add(["FLIMSY"], "BADBACK") == "")
	var ng = load("res://scripts/ui/new_game.gd").new()
	var card: Dictionary = ng._from_profession(Content.professions.values()[0])
	var c0: int = ng._cost(card)
	card.traits = ["QUICK", "BADBACK"]
	check("traits count against the shared pool (+4 Quick, -3 Bad Back)", ng._cost(card) == c0 + 1, [c0, ng._cost(card)])
	check("a new-game survivor gets a random look", card.has("appearance") and card.appearance.size() >= 4)
	ng.free()
	var la: Array = T.overlay_ids(["hair_light_brown", "hair_long", "SKIN_TAN", "FACIAL_HAIR_BEARD"])
	check("the look draws as CBN overlays (hair colour and style together)", la == ["mutation_SKIN_TAN", "mutation_hair_brown_long", "mutation_FACIAL_HAIR_BEARD"], la)

	# ------------------------------------------------------------ effects
	var plain = person(w, [])
	var tough = person(w, ["TOUGH"])
	var flimsy = person(w, ["FLIMSY2"])
	check("Tough: +20% HP", absf(tough.max_hp - plain.max_hp * 1.2) < 0.5, [plain.max_hp, tough.max_hp])
	check("Frail: -50% HP", absf(flimsy.max_hp - plain.max_hp * 0.5) < 0.5)
	var quick = person(w, ["QUICK"])
	Needs._update_stats(plain)
	Needs._update_stats(quick)
	check("Quick: +10% speed", absf(quick.speed / plain.speed - 1.1) < 0.02, [plain.speed, quick.speed])
	var back = person(w, ["STRONGBACK"])
	check("Strong Back: +35% carrying weight", absf(back.carry_capacity_g() / plain.carry_capacity_g() - 1.35) < 0.01)
	var mule = person(w, ["PACKMULE"])
	check("Packmule: +40% volume", absf(mule.volume_capacity_ml() / plain.volume_capacity_ml() - 1.4) < 0.01)
	var fast = person(w, ["FASTLEARNER"])
	plain.practice("fabrication", 10.0)
	fast.practice("fabrication", 10.0)
	check("Fast Learner: learns 50% faster", absf(float(fast.xp.fabrication) / float(plain.xp.fabrication) - 1.5) < 0.05)
	var light = person(w, ["LIGHTEATER"])
	plain.kcal_deficit = 0.0
	light.kcal_deficit = 0.0
	Needs.tick(plain, 3600.0)
	Needs.tick(light, 3600.0)
	check("Light Eater: needs a third less food", light.kcal_deficit < plain.kcal_deficit * 0.75, [plain.kcal_deficit, light.kcal_deficit])
	var imm = person(w, ["INFRESIST", "POISRESIST"])
	Needs.add_effect(imm, "infected", 1)
	Needs.add_effect(imm, "foodpoison", 1, 6.0)
	check("Infection Immune, Poison Resistant: spared", not imm.effects.has("infected") and not imm.effects.has("foodpoison"))
	var thick = person(w, ["THICKSKIN"])
	for x in thick.worn.duplicate():
		thick.take_off(x)
	check("Thick-Skinned: 2 less damage per hit", absf(Armor.absorb(thick, 10.0, "bash") - 8.0) < 0.01)
	var shy = person(w, ["GUNSHY"])
	var sg2 := give(shy, "glock_19")
	shy.wield_item(shy.inventory.find(sg2))
	check("Gun Shy: won't wield a gun", shy.wielded().get("id", "") != "glock_19")
	var wool = person(w, ["WOOLALLERGY"])
	var sweater := give(wool, "sweater")
	check("Wool Allergy: won't wear wool", not wool.wear(sweater) and worn_of(wool, "sweater") == null)
	var myo = person(w, ["MYOPIC"])
	check("Near-Sighted: starts with glasses on", worn_of(myo, "glasses_eye") != null)
	check("…with them, normal sight", T.sight(myo, 40) == 40)
	myo.take_off(worn_of(myo, "glasses_eye"))
	check("…without, 12 tiles", T.sight(myo, 40) == 12)
	check("Deaf: hears nothing", T.hear(person(w, ["DEAF"]), 4.0) == 0.0)
	check("Light Step: zombies notice them from 2 tiles", T.noticed_within(person(w, ["LIGHTSTEP"]), 4.0) == 2.0)
	var veg = person(w, ["VEGETARIAN"])
	veg.morale_events.clear()
	Needs.consume_portion(veg, "meat_cooked")
	check("Meat Intolerance: meat upsets them", veg.morale_events.any(func(e): return e.id == "morale_vegetarian" and e.value < 0))
	var opt = person(w, ["OPTIMISTIC"])
	check("Optimist: +6 morale", T.morale_parts(opt).any(func(p): return p[1] == 6.0))
	var cl = person(w, ["CLAUSTROPHOBIA"])
	var inside := Vector2i(-1, -1)
	for i in w.map.w * w.map.h:
		var c: Vector2i = w.map.cell_of_idx(i)
		if w.map.indoors(c) and w.map.passable_z(c):
			inside = c
			break
	if inside.x >= 0:
		cl.position = w.map.center(inside)
		check("Claustrophobia: unhappy indoors", T.morale_parts(cl).any(func(p): return p[1] < 0))
	var kil = person(w, ["KILLER"])
	kil.morale_events.clear()
	T.on_kill(kil, null)
	check("Killer Drive: a kill gives morale", kil.morale_events.any(func(e): return e.value > 0))
	check("Psychopath: no grief", T.grief_mult(person(w, ["PSYCHOPATH"])) == 0.0)
	var ill = person(w, ["ILLITERATE"])
	check("Illiterate: picks no book to read", Books.pick(w, ill).is_empty())
	var liar = person(w, ["LIAR"])
	check("Skilled Liar: better at recruiting", NpcAi.recruit_chance(liar) > NpcAi.recruit_chance(plain))
	var hur = person(w, ["MASOCHIST"])
	check("Masochist: being hurt gives morale", T.hurt_morale(hur, -10.0) > 0.0)
	var fh = person(w, ["FASTHEALER"])
	check("Fast Healer: heals faster asleep", T.heal_mult(fh, true) > 1.4)
	var hy = person(w, ["HYPEROPIC"])
	check("Far-Sighted: starts with reading glasses", worn_of(hy, "glasses_reading") != null)

	# profession traits (CBN): free, always theirs
	var pwith = null
	for p in Content.professions.values():
		if Content.as_array(p.get("traits", [])).any(func(t): return all.has(str(t))):
			pwith = p
			break
	if pwith != null:
		var pd: Dictionary = load("res://scripts/game/professions.gd").build(pwith, true, RandomNumberGenerator.new())
		check("a profession's traits come with it", not pd.prof_traits.is_empty(), [pwith.get("id"), pwith.get("traits")])
		var ps = person(w, [], {"prof_traits": pd.prof_traits})
		check("…and the survivor has them", ps.traits.has(pd.prof_traits[0]))
		var ng2 = load("res://scripts/ui/new_game.gd").new()
		var card2: Dictionary = ng2._from_profession(pwith)
		check("…free: they don't add to the card's cost", card2.traits.is_empty() and not card2.prof_traits.is_empty() and ng2._cost(card2) == int(card2.prof_points), [card2.traits, card2.prof_traits, ng2._cost(card2), card2.prof_points])
		ng2.free()

	# ------------------------------------------------------------ people met out there
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var some := 0
	for i in 40:
		var rt: Array = T.random_traits(rng)
		if not rt.is_empty():
			some += 1
		for t in rt:
			if not all.has(t):
				some = -999
	check("strangers get a few random traits (allowed ones)", some >= 20, some)
	var _npc = person(w, [], {})
	var nd := {"name": "Stranger", "male": false, "stats": {}}
	var str_s = w.add_survivor(nd)
	check("someone made without traits gets a random look", str_s.appearance.size() >= 4)

	# ------------------------------------------------------------ saved
	var d: Dictionary = SaveGame.world_data(w)
	var txt := JSON.stringify(d)
	check("traits and looks are saved", txt.contains("\"traits\"") and txt.contains("FASTLEARNER") and txt.contains("\"appearance\""))
	check("holstered items are saved inside their holster", txt.contains("\"holstered\""))

	# worn sprites: an item with no sprite of its own is drawn as what it
	# looks like (CBN looks_like: a power armour helmet switched on)
	var ts = Content.tileset
	var pw = w.survivors[1] if w.survivors.size() > 1 else s
	var worn0: Array = pw.worn.duplicate()
	pw.worn = [{"id": "power_armor_helmet_basic_on", "n": 1}]
	var ids: Array = pw.overlay_ids()
	var off_has: bool = ts.resolve("overlay_worn_power_armor_helmet_basic") != "" or ts.resolve("overlay_%s_worn_power_armor_helmet_basic" % ("male" if pw.male else "female")) != ""
	check("a power armour helmet switched on keeps its sprite (looks like the one off)", not off_has or ids.any(func(x): return str(x).contains("power_armor_helmet_basic")), ids)
	pw.worn = worn0
	pw.overlay_ids()
	finish()
