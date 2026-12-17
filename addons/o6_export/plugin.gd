@tool
extends EditorPlugin
## Exporting puts data/ next to the game. The folder has a .gdignore - Godot
## doesn't import it, show it in the FileSystem dock or pack it - because the
## game reads it as plain files, the way it reads mods, and players can change
## or update it without a rebuild. So after every export (Project > Export, or
## --export-release on the command line) this copies it into the folder the
## game was exported to, replacing what an earlier export left there.

var _exporter: DataExporter


func _enter_tree() -> void:
	_exporter = DataExporter.new()
	add_export_plugin(_exporter)


func _exit_tree() -> void:
	remove_export_plugin(_exporter)
	_exporter = null


class DataExporter extends EditorExportPlugin:
	var _to := ""

	func _get_name() -> String:
		return "O6DataFolder"

	func _export_begin(_features: PackedStringArray, _is_debug: bool, path: String, _flags: int) -> void:
		_to = path.get_base_dir().path_join("data")

	func _export_end() -> void:
		if _to == "":
			return
		var from := ProjectSettings.globalize_path("res://data")
		var to := _to
		if not to.is_absolute_path():
			to = ProjectSettings.globalize_path("res://").path_join(to)
		to = to.simplify_path()
		_to = ""
		if to == from.simplify_path():
			return   # (exported into the project's own folder)
		if DirAccess.dir_exists_absolute(to.path_join("mods/outpost6")):
			_remove(to)   # (only ever an earlier copy of this folder)
		var n := _copy(from, to)
		print("Outpost 6: copied data/ (%d files) to %s" % [n, to])

	func _copy(from: String, to: String) -> int:
		DirAccess.make_dir_recursive_absolute(to)
		var n := 0
		for f in DirAccess.get_files_at(from):
			if DirAccess.copy_absolute(from.path_join(f), to.path_join(f)) == OK:
				n += 1
			else:
				push_error("Outpost 6 export: couldn't copy " + from.path_join(f))
		for d in DirAccess.get_directories_at(from):
			n += _copy(from.path_join(d), to.path_join(d))
		return n

	# (an earlier export's copy, so files removed from the project go too)
	func _remove(dir: String) -> void:
		if not DirAccess.dir_exists_absolute(dir):
			return
		for f in DirAccess.get_files_at(dir):
			DirAccess.remove_absolute(dir.path_join(f))
		for d in DirAccess.get_directories_at(dir):
			_remove(dir.path_join(d))
		DirAccess.remove_absolute(dir)
