## Armour columns, melee with anything, bayonets, pausing at the map edge
## and on loot, and screen shake.
## suites: core cbn (the checks marked "if cbn()" are on Cataclysm's own content)
extends "res://tests/lib/test_case.gd"
const ItemStats = preload("res://scripts/ui/item_stats.gd")
const Gunmods = preload("res://scripts/game/gunmods.gd")
const Combat = preload("res://scripts/game/combat.gd")
const Locations = preload("res://scripts/game/locations.gd")




func run(main) -> void:
	var w = main.world
	w.horde.next_time = Game.time + 1e9
	# storage columns
	var cols: Array = ItemStats.BY_CATEGORY.clothing
	check("clothing has separate protection columns", cols.has("abash") and cols.has("acut") and cols.has("fire") and cols.has("acid") and cols.has("env") and not cols.has("armor"), cols)
	var kv := {}
	for k in ["abash", "acut", "bullet", "fire", "acid", "env"]:
		kv[k] = ItemStats.value("kevlar", k)
	print("  kevlar: ", kv)
	check("kevlar: bash, cut and bullet protection", kv.abash > 0.0 and kv.acut > 0.0 and kv.bullet > 0.0, kv)
	var gm := ItemStats.value("mask_gas", "env")
	if cbn():   # (Cataclysm's own content)
		check("a gas mask has environmental protection", gm > 0.0, gm)
	# a gun with a bayonet
	var s = w.survivors[0]
	var gun := {"id": "m1a", "n": 1, "loaded": 0, "ammo": "", "mods": []}
	s.inventory_add(gun)
	s.wield_item(s.inventory.find(gun))
	var plain_reach: float = s.melee_reach()
	gun.mods.append("inter_bayonet")
	if cbn():   # (Cataclysm's own content)
		check("a bayonet with a reach mode reaches 2 tiles", s.melee_reach() == 2.0 and plain_reach < 2.0, [plain_reach, s.melee_reach()])
	gun.mods.clear()
	gun.mods.append("pistol_bayonet")
	check("a short bayonet doesn't add reach", s.melee_reach() < 2.0, s.melee_reach())
	# melee with the gun hits a monster
	var m = null
	for mm in w.monsters:
		if mm.alive:
			m = mm
			break
	if m == null:
		w.horde.next_time = Game.time
	if m != null:
		var hp0: float = m.hp
		var hit := false
		for i in 20:
			if Combat.melee(w, s, m):
				hit = true
				break
		check("a gun swung in melee does damage", hit and m.hp < hp0, [hp0, m.hp])
	# a wielded thing without melee stats hits by weight
	var brick := {"id": "rock", "n": 1}
	s.inventory_add(brick)
	s.wield_item(s.inventory.find(brick))
	check("anything wieldable is a melee weapon", not s.is_ranged() and s.melee_reach() > 1.0)
	# screen shake
	w.shake(100.0)
	var k1: float = w._shake
	w._shake = 0.0
	w.shake(2500.0)
	check("more recoil shakes more", w._shake > k1 and k1 >= 1.0 and w._shake <= 8.0, [k1, w._shake])
	w._shake = 0.0
	# raid: loot pauses, edge prompt pauses
	var loc: Dictionary = {}
	for c in Locations.candidates():
		if str(c.name) == "house":
			loc = c.duplicate(true)
			break
	loc["distance_km"] = 1.0
	var party: Array = [w.survivors[0], w.survivors[1]]
	for p in party:
		w.detach_survivor(p)
	main.start_expedition({"loc": loc, "members": party, "kind": "travel"})
	var sw = main.site_world
	var hud = main.site_hud
	Game.paused = false
	hud.open_loot()
	check("the loot screen pauses", Game.paused)
	hud.close_popup()
	check("closing it unpauses", not Game.paused)
	var a = sw.survivors[0]
	Game.set_controlled(a)
	a.position = Vector2(a.radius * sw.map.T + 1.0, a.position.y)
	a._check_raid_edge(Vector2(-1, 0))
	check("walking into the edge pauses and asks to leave", Game.paused and hud.popup != null)
	hud.close_popup()
	check("staying unpauses", not Game.paused)
	a._check_raid_edge(Vector2(-1, 0))
	check("asked once until they step away", hud.popup == null)
	finish()
