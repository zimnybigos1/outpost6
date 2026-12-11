## The autosave fires (the timer shortened to two seconds by the argument).
## args: --autosave-test=2
extends "res://tests/lib/test_case.gd"

const SaveGame = preload("res://scripts/game/save_game.gd")


func run(_main) -> void:
	Settings.autosave_min = 10
	var p := "user://saves/Autosave_1.sav"
	if FileAccess.file_exists(p):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	Game.paused = false
	await get_tree().create_timer(4.0).timeout
	var ok := SaveGame.list_saves().any(func(e): return str(e.get("name", "")).begins_with("Autosave"))
	check("autosave written", ok, SaveGame.list_saves().map(func(e): return e.get("name", "")))
	finish()
