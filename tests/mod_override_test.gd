## A mod's content loads on top of the base content: the bundled example mod
## (data/mods/example_mod) adds something of every kind, changes one of the
## base game's items, and adds to its groups without replacing them.
extends "res://tests/lib/test_case.gd"

const ItemGroups = preload("res://scripts/core/itemgroups.gd")
const Locations = preload("res://scripts/game/locations.gd")


func run(_main) -> void:
	var base_bash := float(Content.items["2x4"].get("bashing", 0))
	var zombies_before: int = Content.monster_groups["GROUP_ZOMBIE"].monsters.size()
	var misc_before: int = Content.item_groups["house_misc"].get("entries", []).size()
	check("the example mod is available", Content.available_mods().any(func(m): return m.id == "example_mod"))
	Settings.mods = ["example_mod"]
	await Content.load_all()
	check("…and loads cleanly", Content.report.mods.has("example_mod") and Content.report.get("errors", []).is_empty(), Content.report.get("errors", []))
	var kinds := {"GENERIC": "example_widget", "TOOL": "example_multitool", "COMESTIBLE": "example_ration", "ARMOR": "example_jacket",
		"GUN": "example_pistol", "AMMO": "example_9mm_hot", "BOOK": "example_book"}
	var missing: Array = kinds.keys().filter(func(k): return str(Content.items.get(kinds[k], {}).get("type", "")) != k)
	check("an item of every kind", missing.is_empty(), missing)
	check("a monster made from another (copy-from, proportional)", float(Content.monsters["example_zombie"].hp) == float(Content.monsters["mon_zombie"].hp) * 1.5)
	check("a recipe from a book or from skill, one anyone knows, an uncraft", Content.recipes.has("example_multitool") and Content.recipes.has("example_ration")
		and Content.recipes["example_multitool"].get("book_learn", []).size() == 1)
	check("furniture, a floor, a construction", Content.furniture.has("f_example_crate") and Content.terrain.has("t_example_floor")
		and Content.constructions.has("constr_example_crate"))
	check("a vehicle part and a vehicle", Content.vehicle_parts.has("example_plating") and Content.vehicle_protos.has("example_cart"))
	check("a profession and a trait", Content.professions.has("example_tinkerer") and Content.mutations.has("example_trait"))
	check("a place to raid among the towns' buildings", Locations.candidates().any(func(c): return str(c.key) == "example_shack"))
	check("a change to one of the base game's items (copy-from itself, relative)", float(Content.items["2x4"].get("bashing", 0)) == base_bash + 2.0, [base_bash, Content.items["2x4"].get("bashing")])
	var zg: Array = Content.monster_groups["GROUP_ZOMBIE"].monsters
	check("a group of the base game is added to, not replaced", zg.size() == zombies_before + 1 and zg.any(func(e): return e.monster == "example_zombie")
		and zg.any(func(e): return e.monster == "mon_zombie"), zg.size())
	var hm: Array = Content.item_groups["house_misc"].get("entries", [])
	check("…its item groups too (extend)", hm.size() == misc_before + 1 and hm.any(func(e): return str(e.get("item", "")) == "example_widget"), hm.size())
	Lang.setup("pl", Content.load_order().map(func(m): return str(m.folder)))
	check("its own translation is used with the game's", Content.item_name("example_widget") == "przykładowy gadżet", Content.item_name("example_widget"))
	Lang.setup("en", [])
	Settings.mods = []
	await Content.load_all()
	check("…and with it off, all of it is gone again", not Content.items.has("example_widget") and float(Content.items["2x4"].get("bashing", 0)) == base_bash, [Content.report.mods, Content.items.has("example_widget"), Content.items["2x4"].get("bashing")])
	finish()
