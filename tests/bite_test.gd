## Deep bites: BN's chance of one, infection only when not cleaned, and the
## AI cleaning them.
extends "res://tests/lib/test_case.gd"
const Needs = preload("res://scripts/game/needs.gd")
const IG = preload("res://scripts/core/itemgroups.gd")




func run(main) -> void:
	var w = main.world
	var map = w.map
	w.horde.next_time = Game.time + 1e9
	for m in w.monsters.duplicate():
		m.hp = 0.0
		m.die()
	var s = w.survivors[0]
	check("bite is called a deep bite", Content.effect_name("bite") == "Deep bite", Content.effect_name("bite"))
	# chance: one in (14 - damage)
	for dmg in [2.0, 10.0]:
		var n := 0
		for i in 4000:
			s.effects.erase("bite")
			Needs.on_wounded(s, dmg, "bite")
			if s.effects.has("bite"):
				n += 1
		var want: float = 1.0 / (14.0 - dmg)
		check("deep bite chance at %d damage ≈ 1 in %d (%.3f)" % [dmg, 14 - dmg, n / 4000.0], abs(n / 4000.0 - want) < want * 0.3, n)
	var cuts := 0
	for i in 2000:
		s.effects.erase("bite")
		Needs.on_wounded(s, 10.0, "cut")
		if s.effects.has("bite"):
			cuts += 1
	check("cuts never give a deep bite", cuts == 0, cuts)
	s.effects.clear()
	# untreated: infected after the grace period, not before
	Needs.add_effect(s, "bite", 1)
	var hrs := float(Needs.c("bite_to_infection_hours", 6))
	s.effects.bite.age = (hrs - 1.0) * 3600.0
	Needs.tick(s, 1.0)
	check("still just a bite before %d h" % int(hrs), s.effects.has("bite") and not s.effects.has("infected"))
	s.effects.bite.age = (hrs + 0.1) * 3600.0
	Needs.tick(s, 1.0)
	check("untreated bite turns into an infection", s.effects.has("infected") and not s.effects.has("bite"))
	s.effects.clear()
	# no bite, no infection however long
	Needs.tick(s, 3600.0 * 24)
	check("no infection without a bite", not s.effects.has("infected"))
	# the AI cleans its own bite with antiseptic from storage
	s.effects.clear()
	s.hp = s.max_hp
	for o in w.survivors:
		o._cancel_job()
	for it in s.inventory.duplicate():
		if it.id in Needs.disinfectants():
			s.inventory.erase(it)
	check("antiseptic counts as a disinfectant", "disinfectant" in Needs.disinfectants(), Needs.disinfectants().slice(0, 6))
	var stock: Vector2i = map.nearest_passable(s.cell() + Vector2i(3, 0))
	map.add_item(stock, IG.make("disinfectant", 1))
	Needs.add_effect(s, "bite", 1)
	s.effects.bite.age = 0.0
	for i in 120:
		for k in 30:
			w._tick(1.0 / 30.0)
		if i % 4 == 0:
			await get_tree().process_frame
		if not s.effects.has("bite"):
			break
	check("the bitten survivor cleans the bite", not s.effects.has("bite") and not s.effects.has("infected"), [s.effects.keys(), s.job_text])
	finish()
