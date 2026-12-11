## Gun magazines as attachments, and the full-auto rate of fire.
extends "res://tests/lib/test_case.gd"
const Gunmods = preload("res://scripts/game/gunmods.gd")




func run(main) -> void:
	var w = main.world
	w.horde.next_time = Game.time + 1e9
	var s = w.survivors[0]
	# fire rate from the fastest mode
	var r1: float = Content.auto_rate_mult("glock_19")
	var r4: float = Content.auto_rate_mult("m4a1")
	var r16: float = Content.auto_rate_mult("m134")
	print("  rate glock %.2f  m4a1 %.2f  m134 %.2f  modes %s / %s" % [r1, r4, r16, str(Content.item("m4a1").get("modes")), str(Content.item("m134").get("modes"))])
	check("semi-auto pistol: no change", is_equal_approx(r1, 1.0), r1)
	check("an assault rifle (auto) is a little faster", r4 > 1.15 and r4 < 1.6, r4)
	check("a minigun is very fast", r16 > 4.0, r16)
	# magazines
	var gid := "m4a1"
	var mags: Array = Gunmods.magazines(gid)
	print("  magazines for %s: %s" % [gid, str(mags)])
	check("the gun lists several magazines", mags.size() > 1, mags)
	var def_cap: int = Content.gun_info(gid).capacity
	var big := ""
	var small := ""
	for m in mags:
		var c := Gunmods.mag_capacity(m)
		if c > def_cap and (big == "" or c > Gunmods.mag_capacity(big)):
			big = m
		if c > 0 and c < def_cap and small == "":
			small = m
	check("a bigger magazine exists (%s)" % big, big != "", [def_cap, mags])
	s.inventory.clear()
	s.worn.clear()
	s.wield = -1
	var gun := {"id": gid, "n": 1, "loaded": 0, "ammo": ""}
	s.inventory.append(gun)
	s.wield = 0
	var ammo: String = Content.ammo_items_for(Content.gun_info(gid).ammo_types)[0]
	s.inventory_add({"id": ammo, "n": 300})
	s.start_reload()
	s.reload_t = 0.0
	s._finish_reload()
	check("default magazine: loads %d" % def_cap, int(gun.loaded) == def_cap, gun.loaded)
	s.inventory_add({"id": big, "n": 1})
	check("a carried magazine knows the gun it fits (its Fit button)", is_same(Gunmods.gun_for_mag(s, big), gun))
	check("…but not a magazine for some other gun", Gunmods.gun_for_mag(s, "glockmag") == null)
	check("fitting a bigger magazine", Gunmods.fit_mag(s, gun, big) == "" and Gunmods.capacity(gun) == Gunmods.mag_capacity(big), Gunmods.capacity(gun))
	check("the magazine leaves the pack", not s.has_item(big))
	s.start_reload()
	s.reload_t = 0.0
	s._finish_reload()
	check("reload fills the bigger magazine", int(gun.loaded) == Gunmods.mag_capacity(big), gun.loaded)
	var carried0: int = s.ammo_carried()
	Gunmods.remove_mag(s, gun)
	check("taking it out: back in the pack", s.has_item(big) and not gun.has("mag"))
	check("rounds that don't fit go back to the pack", int(gun.loaded) == def_cap and s.ammo_carried() == carried0 + Gunmods.mag_capacity(big) - def_cap, [gun.loaded, s.ammo_carried(), carried0])
	if small != "":
		s.inventory_add({"id": small, "n": 1})
		Gunmods.fit_mag(s, gun, small)
		check("a smaller magazine holds fewer", int(gun.loaded) == Gunmods.mag_capacity(small), gun.loaded)
	check("a magazine that doesn't fit is refused", Gunmods.fit_mag(s, gun, "glockmag") != "")
	finish()
