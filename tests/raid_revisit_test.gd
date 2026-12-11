## Raid locations remember their state between visits (not the monsters).
## suites: core cbn (the checks marked "if cbn()" are on Cataclysm's own content)
extends "res://tests/lib/test_case.gd"
const Locations = preload("res://scripts/game/locations.gd")




func run(main) -> void:
	var w = main.world
	w.horde.next_time = Game.time + 1e9
	var loc: Dictionary = Locations.candidates()[0].duplicate(true)
	loc["distance_km"] = 1.0
	w.expl.known.append(loc)
	var p1: Array = [w.survivors[0]]
	w.detach_survivor(p1[0])
	main.start_expedition({"loc": loc, "members": p1, "kind": "travel"})
	var sw = main.site_world
	var map = sw.map
	var n0: int = sw.monsters.size()
	if cbn():   # (Cataclysm's own content)
		check("first visit has monsters", n0 > 0, n0)
	# change the place: smash a tile, take the items from a pile, see a spot
	var pile := Vector2i(-1, -1)
	for i in map.items:
		pile = map.cell_of_idx(i)
		break
	var pile_n: int = map.items.get(map.idx(pile), []).size()
	map.items.erase(map.idx(pile))
	var wc := Vector2i(-1, -1)
	for y in map.h:
		for x in map.w:
			if wc.x < 0 and not map.passable_s(Vector2i(x, y)) and not map.has_furn(Vector2i(x, y)):
				wc = Vector2i(x, y)
	map.set_ter(wc, "t_rubble" if Content.tidx("t_rubble") >= 0 else "t_dirt")
	var seen_cell: Vector2i = sw.base_center
	check("the entry is seen", sw.fog.is_seen(seen_cell))
	var far := Vector2i(map.w - 2, 1)
	check("a far corner is not seen yet", not sw.fog.is_seen(far))
	for m in sw.monsters.duplicate():
		m.hp = 0.0
		m.die()
	main.end_expedition()
	check("leaving saves the place", loc.has("memory") and not loc.memory.is_empty())
	check("monsters aren't kept", not loc.memory.has("monsters"))
	# second visit with someone else
	var p2: Array = [w.survivors[1], w.survivors[2]]
	for sv in p2:
		w.detach_survivor(sv)
	main.start_expedition({"loc": loc, "members": p2, "kind": "travel"})
	sw = main.site_world
	map = sw.map
	check("the pile is still gone", map.items.get(map.idx(pile), []).size() == 0, [pile, pile_n])
	check("the smashed tile is still smashed", map.ter_id(wc) in ["t_rubble", "t_dirt"], map.ter_id(wc))
	check("what was seen is remembered", sw.fog.is_seen(seen_cell))
	check("and the rest is still unexplored", not sw.fog.is_seen(far))
	# (how many come back is rolled each visit, and a small place can roll none: go again)
	var back: int = sw.monsters.size()
	var tries := 1
	while back == 0 and tries < 4:
		main.end_expedition()
		for sv in p2:
			w.detach_survivor(sv)
		main.start_expedition({"loc": loc, "members": p2, "kind": "travel"})
		sw = main.site_world
		back = sw.monsters.size()
		tries += 1
	check("the dead have come back", back > 0, [back, tries])
	# "Follow me" stands while you switch who you control
	Game.set_controlled(p2[0])
	sw.team_order("follow")
	check("the other one follows", p2[1].order == "follow")
	Game.set_controlled(p2[1])
	check("switching control: the old leader follows the new one", p2[0].order == "follow")
	Game.set_controlled(null)
	check("letting go of control doesn't cancel it on a raid", p2[0].order == "follow" and p2[1].order == "follow")
	sw.team_order("stay")
	check("another order replaces it", p2[0].order == "stay" and not sw.team_follow)
	main.end_expedition()
	w.expl.forget(loc)
	check("forgetting the place drops it", not loc in w.expl.known and not loc.has("memory"))
	finish()
