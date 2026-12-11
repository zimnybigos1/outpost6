## Global game state: clock, speed, pause, the controlled survivor and the
## message log. Autoloaded as "Game".
extends Node

signal message(text: String, color: Color)
signal speed_changed
signal control_changed
@warning_ignore("unused_signal")
signal survivors_changed
@warning_ignore("unused_signal")
signal view_changed            # the floor on screen changed

var world = null
var base_world = null   # the base, also while a raid is on
var time := 0.0                 # game seconds since arrival
var start_day := 31
var start_hour := 8.0
var speed := 1
var paused := false
var controlled = null           # Survivor under direct control, or null
var start_config: Dictionary = {}
var game_over := false
var debug_combat := false

var clock_scale := 86.4
var move_scale := 4.0
var speeds: Array = [1, 2, 4, 8]


## Engine errors and warnings (Godot's Logger) and data warnings, for the
## log's Debug tab. Filled from any thread, drained on the main thread.
class DebugLogger extends Logger:
	var mutex := Mutex.new()
	var queue: Array = []
	const KINDS := ["error", "warning", "script", "shader"]

	func _log_error(function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool, error_type: int, script_backtraces: Array) -> void:
		var text := rationale if rationale != "" else code
		if rationale != "" and code != "" and not rationale.contains(code):
			text = "%s (%s)" % [rationale, code]
		var where := "%s:%d %s" % [file.get_file(), line, function]
		# the script call stack too, where there is one
		for bt in script_backtraces:
			if bt != null and bt.has_method("format") and not bt.is_empty():
				where += "\n" + str(bt.format(2, 4)).strip_edges(false, true)
				break
		mutex.lock()
		queue.append({"kind": KINDS[clampi(error_type, 0, 3)], "text": text, "where": where})
		mutex.unlock()

	## Everything printed (it goes in the debug log and its file).
	func _log_message(message: String, error: bool) -> void:
		var t := message.strip_edges(false, true)
		if t == "":
			return
		mutex.lock()
		queue.append({"kind": "stderr" if error else "print", "text": t, "where": ""})
		mutex.unlock()


## The running game's difficulty settings (difficulty.gd: only
## what differs from Normal). Saved with the game.
var difficulty: Dictionary = {}


func set_difficulty(vals: Dictionary, why: String = "") -> void:
	var D = load("res://scripts/core/difficulty.gd")
	difficulty = D.clean(vals)
	Content.difficulty_changed()
	dlog("difficulty", "%s%s" % [(why + ": ") if why != "" else "", D.describe(difficulty)])


var debug_log: Array = []      # {time, kind, text, where}
const DEBUG_MAX := 5000
var _logger: DebugLogger
var _debug_seen := {}
## The whole log also goes to a text file, one per run, in
## user://logs (the newest LOG_FILES kept): for bug reports.
const LOG_DIR := "user://logs"
const LOG_FILES := 10
var log_path := ""
var _log_file: FileAccess = null
var _log_dirty := false
var _log_flush_t := 0.0


func _ready() -> void:
	_setup_input()
	_logger = DebugLogger.new()
	OS.add_logger(_logger)
	_open_log_file()


func _open_log_file() -> void:
	DirAccess.make_dir_recursive_absolute(LOG_DIR)
	var old: Array = []
	var da := DirAccess.open(LOG_DIR)
	if da != null:
		for f in da.get_files():
			if f.begins_with("debug_") and f.ends_with(".txt"):
				old.append(f)
	old.sort()
	while old.size() >= LOG_FILES:
		DirAccess.remove_absolute(LOG_DIR.path_join(old.pop_front()))
	var stamp := Time.get_datetime_string_from_system(false, true).replace(":", "-").replace(" ", "_")
	log_path = LOG_DIR.path_join("debug_%s.txt" % stamp)
	_log_file = FileAccess.open(log_path, FileAccess.WRITE)
	if _log_file == null:
		return
	var vi: Dictionary = Engine.get_version_info()
	var lines: PackedStringArray = [
		"Outpost 6 debug log - %s" % Time.get_datetime_string_from_system(false, true),
		"Game: %s %s" % [ProjectSettings.get_setting("application/config/name", "Outpost 6"), ProjectSettings.get_setting("application/config/version", "")],
		"Godot %s (%s)" % [vi.get("string", ""), OS.get_name()],
		"OS: %s %s, %s, %d CPUs, locale %s" % [OS.get_name(), OS.get_version(), OS.get_processor_name(), OS.get_processor_count(), OS.get_locale()],
		"Display: %s, screen %s, window %s" % [DisplayServer.get_name(), str(DisplayServer.screen_get_size()), str(DisplayServer.window_get_size())],
		"Command line: %s" % " ".join(OS.get_cmdline_args() + OS.get_cmdline_user_args()),
		"User data: %s" % OS.get_user_data_dir(),
		"----"]
	_log_file.store_string("\n".join(lines) + "\n")
	_log_file.flush()


## The renderer and video card, once there is one (not known in _ready).
func log_renderer() -> void:
	dlog("system", "Renderer: %s %s; video card: %s (%s)" % [RenderingServer.get_current_rendering_driver_name(), RenderingServer.get_current_rendering_method(),
		RenderingServer.get_video_adapter_name(), RenderingServer.get_video_adapter_vendor()])


func _process(dt: float) -> void:
	_log_flush_t += dt
	if _log_dirty and _log_flush_t > 1.0 and _log_file != null:
		_log_file.flush()
		_log_dirty = false
		_log_flush_t = 0.0
	if _logger.queue.is_empty():
		return
	_logger.mutex.lock()
	var q := _logger.queue
	_logger.queue = []
	_logger.mutex.unlock()
	for e in q:
		_debug_add(e.kind, e.text, e.where)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_PREDELETE or what == NOTIFICATION_CRASH:
		if _log_file != null:
			_log_file.flush()


## What the game is doing, for the debug log and its file (kinds:
## game, save, raid, event, horde, survivor, vehicle, job, settings,
## difficulty, system…). Shown in the log's Debug tab with debug mode on;
## always written to the file.
func dlog(kind: String, text: String, where: String = "") -> void:
	_debug_add(kind, text, where)


func _write_line(line: String) -> void:
	if _log_file == null:
		return
	_log_file.store_line(line)
	_log_dirty = true


## A data or game warning for the Debug tab (each distinct text once).
func debug_note(text: String, kind: String = "data") -> void:
	if _debug_seen.has(text):
		return
	_debug_seen[text] = true
	_debug_add(kind, text, "")


func _debug_add(kind: String, text: String, where: String) -> void:
	var tm: String = clock_text() if world != null else "--"
	debug_log.append({"time": tm, "kind": kind, "text": text, "where": where})
	_write_line("%s %s [%s] %s%s" % [Time.get_time_string_from_system(), tm, kind, text, ("  (%s)" % where) if where != "" else ""])
	if debug_log.size() > DEBUG_MAX:
		debug_log = debug_log.slice(debug_log.size() - DEBUG_MAX)


func reset() -> void:
	time = 0.0
	log.clear()
	speed = 1
	paused = false
	controlled = null
	game_over = false
	var b: Dictionary = Content.balance()
	clock_scale = float(b.get("clock_scale", 86.4))
	move_scale = float(b.get("move_scale", 4.0))
	speeds = b.get("speeds", [1, 2, 4, 8])
	var sc: Dictionary = Content.scenario()
	start_day = int(sc.get("start_day", 31))
	start_hour = float(sc.get("start_hour", 8))


## Every message, oldest first: {time, text, color, cat, cell}.
var log: Array = []
const LOG_MAX := 1500


## A message for one of the log's tabs, set where it's written:
## "combat", "events", "skills" or "other" (alerts go through alert()).
func note(cat: String, text: String, color: Color = Color(0.85, 0.85, 0.8), cell: Vector2i = Vector2i(-1, -1)) -> void:
	msg(text, color, cell, cat)


func msg(text: String, color: Color = Color(0.85, 0.85, 0.8), cell: Vector2i = Vector2i(-1, -1), cat: String = "") -> void:
	if DisplayServer.get_name() == "headless":
		print("[msg %s] %s" % [clock_text(), text])   # (and so into the log file)
	else:
		_write_line("%s %s [msg] %s" % [Time.get_time_string_from_system(), clock_text(), text])
	log.append({"time": clock_text(), "text": text, "color": color, "cat": cat if cat != "" else "other", "cell": cell})
	if log.size() > LOG_MAX:
		log = log.slice(log.size() - LOG_MAX)
	message.emit(text, color)


## A message that may pause the game (Settings → auto-pause), with a place to jump to.
func alert(kind: String, text: String, color: Color = Color(1, 0.6, 0.4), cell: Vector2i = Vector2i(-1, -1)) -> void:
	msg(text, color, cell, "alert")
	# (a sound for each kind, for packs that have one: outpost6 alert_<kind>)
	Sound.play("outpost6", "alert_" + kind, null, 100.0, 800)
	if Settings.auto_pause.get(kind, false) and not paused and not game_over and DisplayServer.get_name() != "headless":
		paused = true
		speed_changed.emit()
		message.emit(tr("Paused (%s). Press %s to continue.") % [tr(Settings.AUTO_PAUSE_NAMES.get(kind, kind)), load("res://scripts/core/keybinds.gd").key("pause")], Color(1, 0.85, 0.4))


## Absolute hours since the Cataclysm began, used for the date display.
func total_hours() -> float:
	return start_day * 24.0 + start_hour + time / 3600.0


func day() -> int:
	return int(total_hours() / 24.0)


func hour_of_day() -> float:
	return fmod(total_hours(), 24.0)


func days_since_arrival() -> float:
	return time / 86400.0


## Day shown to the player: the outpost's first day is Day 1. (day() keeps
## counting from the Cataclysm, for seasons, zombie evolution and old food.)
func display_day() -> int:
	return day() - start_day + 1


func clock_text() -> String:
	var hod := hour_of_day()
	return tr("Day %d  %02d:%02d") % [display_day(), int(hod), int(fmod(hod * 60.0, 60.0))]


## The effective multiplier: direct control locks the game to 1x.
func effective_speed() -> int:
	if paused or game_over:
		return 0
	if controlled != null:
		return 1
	return speed


func set_speed(s: int) -> void:
	speed = clampi(s, 1, 8)
	paused = false
	speed_changed.emit()


func toggle_pause() -> void:
	paused = not paused
	speed_changed.emit()


func set_controlled(s) -> void:
	if controlled == s:
		return
	var old = controlled
	if controlled != null and is_instance_valid(controlled):
		controlled.release_control()
	controlled = s
	# on a raid a "Follow me" order stands while you switch between survivors:
	# the one you leave falls in behind whoever you take next
	var raid_follow: bool = old != null and is_instance_valid(old) and old.world != null and old.world.mode == "expedition" and old.world.get("team_follow")
	if raid_follow and old.alive and old != s:
		old.order = "follow"
	# nobody left to follow: followers go back to their tasks
	if s == null and old != null and is_instance_valid(old) and old.world != null and not raid_follow:
		var n := 0
		for o in old.world.survivors:
			if o.order == "follow":
				o.order = ""
				o.target = null
				n += 1
		if n > 0:
			note("other", tr("Followers return to their tasks."), Color(0.75, 0.85, 1.0))
	if s != null:
		s.take_control()
		msg(tr("You take direct control of %s.") % s.sname, Color(0.6, 0.85, 1.0))
	control_changed.emit()
	speed_changed.emit()


func _add_mouse(action: String, button: int) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	var ev := InputEventMouseButton.new()
	ev.button_index = button as MouseButton
	InputMap.action_add_event(action, ev)


func _setup_input() -> void:
	# Space only pauses: a button or box clicked last mustn't take it as a press
	for a in ["ui_accept", "ui_select"]:
		if InputMap.has_action(a):
			for e in InputMap.action_get_events(a):
				if e is InputEventKey and (e.keycode == KEY_SPACE or e.physical_keycode == KEY_SPACE):
					InputMap.action_erase_event(a, e)
	# number fields take what's typed straight away, not on Enter
	get_tree().node_added.connect(func(n):
		if n is SpinBox:
			n.update_on_text_changed = true)
	# the keys come from Settings > Controls (keybinds.gd)
	load("res://scripts/core/keybinds.gd").apply()
	_add_mouse("shoot", MOUSE_BUTTON_LEFT)
	_add_mouse("aim", MOUSE_BUTTON_RIGHT)
