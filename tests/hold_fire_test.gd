## Hold fire: with the team order on, survivors with loaded guns fight hand to
## hand instead of shooting, even with zombies right next to them. Fire at
## will lets them shoot again.
extends "res://tests/lib/test_case.gd"


func _arm(w) -> void:
	for s in w.survivors:
		s.inventory = []
		s.inventory.append({"id": "m4a1", "n": 1, "loaded": 30, "ammo": "556", "mods": []})
		s.wield = 0


## Runs the game for a while and counts the rounds fired.
func _shots(w, ticks: int) -> int:
	var n := 0
	for i in ticks:
		w._tick(1.0 / 30.0)
		for s in w.survivors:
			var g: Dictionary = s.wielded()
			if int(g.get("loaded", 30)) < 30:
				n += 30 - int(g.loaded)
				g.loaded = 30
	return n


func run(main) -> void:
	var w = main.world
	w.horde.next_time = Game.time + 1e9
	_arm(w)
	w.team_order("defend")
	w.team_order("hold_fire")
	var s0 = w.survivors[0]
	for k in [6, 3, 1]:
		var m = w.spawn_monster("mon_zombie", w.map.nearest_passable(s0.cell() + Vector2i(k, 0)), false)
		m.hp = 5000.0
	check("on Hold fire nobody shoots, even with zombies close", _shots(w, 450) == 0)
	w.team_order("fire_at_will")
	check("on Fire at will they shoot again", _shots(w, 450) > 0)
	finish()
