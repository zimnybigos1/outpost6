## A bug report, ready to paste (Settings > Game > Bug report):
## the game and system, the settings that matter, the game in progress and
## the last lines of the debug log. The whole log is in user://logs.
extends RefCounted

const LOG_LINES := 40


static func text() -> String:
	var vi: Dictionary = Engine.get_version_info()
	var ver := str(ProjectSettings.get_setting("application/config/version", ""))
	var l: PackedStringArray = []
	l.append("### What happened")
	l.append("(What you did, what you expected, what happened instead.)")
	l.append("")
	l.append("### Steps to reproduce")
	l.append("1. ")
	l.append("")
	l.append("### Game and system")
	l.append("- Outpost 6 %s (Godot %s)" % [ver if ver != "" else "(development build)", str(vi.get("string", ""))])
	l.append("- %s %s, %s" % [OS.get_name(), OS.get_version(), OS.get_processor_name()])
	l.append("- %s, %s" % [RenderingServer.get_video_adapter_name(), str(ProjectSettings.get_setting("rendering/renderer/rendering_method", ""))])
	l.append("- Screen %s, interface %.2f, text %.2f" % [str(DisplayServer.screen_get_size()), Settings.ui_scale, Settings.font_scale])
	l.append("- Language %s, tileset %s, soundpack %s" % [Settings.language, Settings.tileset, Settings.soundpack])
	l.append("- Mods: %s" % (", ".join(PackedStringArray(Settings.mods)) if not Settings.mods.is_empty() else "none"))
	if not Settings.core_off.is_empty():
		l.append("- Core content turned off: %s" % ", ".join(PackedStringArray(Settings.core_off)))
	if Game.world != null and is_instance_valid(Game.world):
		var w = Game.world
		l.append("- In game: day %d, %d survivors, %s, difficulty %s" % [int(Game.days_since_arrival()) + 1, w.survivors.size(), str(w.mode), load("res://scripts/core/difficulty.gd").name_of(Game.difficulty)])
	l.append("")
	l.append("### Last log lines")
	l.append("```")
	var n: int = Game.debug_log.size()
	for i in range(maxi(0, n - LOG_LINES), n):
		var e: Dictionary = Game.debug_log[i]
		l.append("%s [%s] %s %s" % [e.get("time", ""), e.get("kind", ""), e.get("text", ""), e.get("where", "")])
	l.append("```")
	l.append("(Full log: %s)" % log_file())
	return "\n".join(l)


## The debug log of this run, as a path the player can find.
static func log_file() -> String:
	return ProjectSettings.globalize_path(Game.log_path) if Game.log_path != "" else ProjectSettings.globalize_path(Game.LOG_DIR)
