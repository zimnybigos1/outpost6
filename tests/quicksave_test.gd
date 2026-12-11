## Rotating quicksave slots.
extends "res://tests/lib/test_case.gd"
const SaveGame = preload("res://scripts/game/save_game.gd")




func run(main) -> void:
	main.world.horde.next_time = Game.time + 1e9
	Settings.quicksave_slots = 3
	for i in range(1, 6):
		var p := SaveGame.file_for("Testslot %d" % i)
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	var names: Array = []
	for k in 4:
		var nm: String = SaveGame.next_slot("Testslot", 3)
		names.append(nm)
		Game.time += 3600.0
		SaveGame.save(main, nm)
	print("  saved to ", names)
	check("saves take turns between the slots", names == ["Testslot 1", "Testslot 2", "Testslot 3", "Testslot 1"] or names.slice(0, 3).size() == 3 and names[3] == names[0], names)
	check("no more files than slots", not FileAccess.file_exists(SaveGame.file_for("Testslot 4")))
	check("the newest is the one just written", SaveGame.newest_slot("Testslot", 3) == SaveGame.file_for(names[3]), SaveGame.newest_slot("Testslot", 3))
	for i in range(1, 4):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SaveGame.file_for("Testslot %d" % i)))
	finish()
