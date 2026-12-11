## Loads every installed tileset and soundpack in turn and says how each
## went (time, sprites, errors): for checking imported ones.
##   godot --headless --path . -- --autostart --test=bench/packs_check
extends Node


class Catch extends Logger:
	var errors: Array = []
	var mutex := Mutex.new()

	func _log_error(_function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool, _error_type: int, _script_backtraces: Array) -> void:
		mutex.lock()
		errors.append("%s:%d %s" % [file.get_file(), line, rationale if rationale != "" else code])
		mutex.unlock()


func run(_main) -> void:
	var catch := Catch.new()
	OS.add_logger(catch)
	for k in Content.available_tilesets().keys():
		catch.errors.clear()
		var t0 := Time.get_ticks_msec()
		Content.load_tileset(k)
		var ts = Content.tileset
		print("TILESET %-28s %5d ms  ok=%s  tiles=%d  errors=%d %s" % [k, Time.get_ticks_msec() - t0, Content.tileset_name,
			ts.tiles.size() if ts != null else -1, catch.errors.size(), str(catch.errors.slice(0, 3))])
	for k in Sound.packs.keys():
		catch.errors.clear()
		var t0 := Time.get_ticks_msec()
		Sound.select(k)
		print("SOUNDPACK %-20s %5d ms  effects=%d  errors=%d %s" % [k, Time.get_ticks_msec() - t0, Sound.effects.size(), catch.errors.size(), str(catch.errors.slice(0, 3))])
	get_tree().quit(0)
