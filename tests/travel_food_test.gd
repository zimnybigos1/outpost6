## Food and water on the road.
extends "res://tests/lib/test_case.gd"
const TravelFood = preload("res://scripts/game/travel_food.gd")
const Needs = preload("res://scripts/game/needs.gd")




func strip_food(s) -> void:
	for it in s.inventory.duplicate():
		if Needs.is_food(it.id) or Needs.is_drink(it.id):
			s.inventory.erase(it)


func run(main) -> void:
	var w = main.world
	w.horde.next_time = Game.time + 1e9
	var a = w.survivors[0]
	var b = w.survivors[1]
	strip_food(a)
	strip_food(b)
	# well fed: a short walk needs nothing packed (what's in them will do)
	for sv in [a, b]:
		sv.kcal_deficit = 0.0
		sv.thirst = 0.0
	check("well fed: a 1 h trip needs no packed food or water", TravelFood.short([a, b], 1.0) == "", TravelFood.need([a, b], 1.0))
	check("full bars cover a 5 h walk each way", TravelFood.short([a, b], 5.0) == "", TravelFood.need([a, b], 5.0))
	b.kcal_deficit = 1750.0
	check("the hungriest sets it: one hungry survivor means packing again", TravelFood.need([a, b], 1.0).kcal > 0.0, TravelFood.need([a, b], 1.0))
	# from here on: no reserve left (at the "very hungry" line)
	for sv in [a, b]:
		sv.kcal_deficit = 1800.0
		sv.thirst = 300.0
	var hrs := 3.0
	var nd := TravelFood.need([a, b], hrs)
	print("  need for 2 people, 3 h each way: %d kcal, %.1f L" % [int(nd.kcal), TravelFood.litres(nd.quench)])
	check("a 3 h trip needs food for there and back", nd.kcal > 1000.0 and nd.quench > 200.0, nd)
	check("empty packs: short of food and water", TravelFood.short([a, b], hrs) != "", TravelFood.short([a, b], hrs))
	var miss: String = TravelFood.auto_pack(w, [a, b], hrs)
	var hv := TravelFood.carried([a, b])
	print("  packed: %d kcal, %.1f L (short: '%s')" % [int(hv.kcal), TravelFood.litres(hv.quench), miss])
	check("auto-packing takes enough from storage", miss == "" and TravelFood.short([a, b], hrs) == "", [miss, hv])
	for sv in [a, b]:
		print("  before ", sv.sname, ": ", sv.inventory.filter(func(x): return TravelFood.value(x) != Vector2.ZERO).map(func(x): return "%s x%d %s" % [x.id, x.n, str(TravelFood.value(x))]))
	var k0: float = a.kcal_deficit
	var t0: float = a.thirst
	TravelFood.eat_leg([a, b], hrs)
	check("the walk there: eaten from the packs, no hunger", a.kcal_deficit <= k0 + 1.0 and a.thirst <= t0 + 1.0, [k0, a.kcal_deficit, t0, a.thirst])
	for sv in [a, b]:
		print("  after ", sv.sname, ": ", sv.inventory.filter(func(x): return TravelFood.value(x) != Vector2.ZERO).map(func(x): return "%s x%d" % [x.id, x.n]))
	var left := TravelFood.carried([a, b])
	check("about half the supplies are left for the way back", left.kcal >= nd.kcal * 0.4 and left.kcal < hv.kcal, [left, hv])
	TravelFood.eat_leg([a, b], hrs)
	check("the walk back: enough too", a.kcal_deficit <= k0 + 1.0, [k0, a.kcal_deficit])
	strip_food(a)
	strip_food(b)
	var k1: float = a.kcal_deficit
	TravelFood.eat_leg([a, b], hrs)
	check("nothing packed: hungry and thirsty", a.kcal_deficit > k1 + 100.0, [k1, a.kcal_deficit])
	finish()
