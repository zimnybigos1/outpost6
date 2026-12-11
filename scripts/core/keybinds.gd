## The keys, rebindable in Settings > Controls and saved with the
## settings (Settings.keybinds: action -> physical keycodes). Every key the
## game listens to is an InputMap action listed here; text that names a key
## asks for it here (key(), keys(), move_keys()), so it follows the player's
## bindings. The mouse buttons (shoot, aim) are not rebindable.
extends RefCounted

const SLOTS := 2   # keys per action

# [action, label, description, default keys, group]
# tr-begin
const ACTIONS := [
	["move_up", "Up", "Pans the view up, or moves the survivor you control.", [KEY_W, KEY_UP], "Movement"],
	["move_down", "Down", "Pans the view down, or moves the survivor you control.", [KEY_S, KEY_DOWN], "Movement"],
	["move_left", "Left", "Pans the view left, or moves the survivor you control.", [KEY_A, KEY_LEFT], "Movement"],
	["move_right", "Right", "Pans the view right, or moves the survivor you control.", [KEY_D, KEY_RIGHT], "Movement"],
	["pause", "Pause", "Pauses and resumes the game.", [KEY_SPACE], "Time"],
	["speed_1", "Normal speed", "Runs the game at normal speed.", [KEY_1], "Time"],
	["speed_2", "Double speed", "Runs the game at double speed.", [KEY_2], "Time"],
	["speed_3", "Fast", "Runs the game four times as fast.", [KEY_3], "Time"],
	["speed_4", "Fastest", "Runs the game eight times as fast.", [KEY_4], "Time"],
	["interact", "Interact", "Opens, closes, picks up, enters or leaves a vehicle, and more, at the tile under the cursor.", [KEY_F], "Direct control"],
	["use_item", "Inventory", "Opens the inventory of the survivor you control.", [KEY_E], "Direct control"],
	["reload", "Reload", "Reloads the wielded weapon.", [KEY_R], "Direct control"],
	["fire_mode", "Fire mode", "Switches the wielded gun's fire mode.", [KEY_V], "Direct control"],
	["throw", "Throw", "Throws the selected throwing item at the cursor.", [KEY_G], "Direct control"],
	["team_orders", "Team orders", "Gives orders to the survivors following you.", [KEY_Q], "Direct control"],
	["cycle_control", "Next survivor", "Takes control of the next survivor.", [KEY_TAB], "Direct control"],
	["cancel", "Close / release", "Closes the open window, cancels the current tool, or releases control.", [KEY_ESCAPE], "Interface"],
	["floor_up", "Floor up", "Shows the floor above.", [KEY_PAGEUP], "Interface"],
	["floor_down", "Floor down", "Shows the floor below.", [KEY_PAGEDOWN], "Interface"],
	["message_log", "Message log", "Opens the message log.", [KEY_L], "Interface"],
	["help", "How to play", "Opens the guide.", [KEY_F1], "Interface"],
	["quicksave", "Quicksave", "Saves the game to a quicksave slot.", [KEY_F5], "Interface"],
	["quickload", "Quickload", "Loads the most recent save.", [KEY_F9], "Interface"],
	["hide_ui", "Hide interface", "Hides the interface (for screenshots and videos). Press again to bring it back.", [KEY_F11], "Interface"],
	["debug_mode", "Debug mode", "Turns debug mode on or off.", [KEY_F12], "Debug"],
	["profiler", "Profiler", "Shows the profiler (debug mode only).", [KEY_F3], "Debug"],
]
const GROUPS := ["Movement", "Time", "Direct control", "Interface", "Debug"]
# tr-end


static func entry(action: String) -> Array:
	for e in ACTIONS:
		if e[0] == action:
			return e
	return []


static func defaults(action: String) -> Array:
	var e := entry(action)
	return (e[3] as Array).duplicate() if not e.is_empty() else []


## The keys bound to an action (physical keycodes; 0 = empty slot).
static func bound(action: String) -> Array:
	var s = _settings()
	if s != null and s.keybinds.has(action):
		return (s.keybinds[action] as Array).duplicate()
	return defaults(action)


## Puts the bindings into the InputMap (keyboard events only; the mouse
## buttons stay as they are).
static func apply() -> void:
	for e in ACTIONS:
		var a: String = e[0]
		if not InputMap.has_action(a):
			InputMap.add_action(a)
		for ev in InputMap.action_get_events(a):
			if ev is InputEventKey:
				InputMap.action_erase_event(a, ev)
		for k in bound(a):
			if int(k) == 0:
				continue
			var ev := InputEventKey.new()
			ev.physical_keycode = int(k) as Key
			InputMap.action_add_event(a, ev)


static func set_keys(action: String, keys_: Array) -> void:
	var s = _settings()
	if s == null:
		return
	keys_ = keys_.map(func(x): return int(x))
	while not keys_.is_empty() and keys_[-1] == 0:
		keys_.pop_back()
	if keys_ == defaults(action):
		s.keybinds.erase(action)
	else:
		s.keybinds[action] = keys_
	apply()


## Every key back to its default.
static func reset_all() -> void:
	var s = _settings()
	if s != null:
		s.keybinds = {}
	apply()


## The action (other than `except`) that already uses physical key k, or "".
static func used_by(k: int, except: String = "") -> String:
	for e in ACTIONS:
		if e[0] != except and int(k) in bound(e[0]).map(func(x): return int(x)):
			return e[0]
	return ""


## The key's name on this keyboard ("W", "Space", "F5").
static func key_name(k: int) -> String:
	if k == 0:
		return ""
	var kc := k
	if DisplayServer.get_name() != "headless":
		var mapped := DisplayServer.keyboard_get_keycode_from_physical(k)
		if mapped != KEY_NONE:
			kc = mapped
	var n := OS.get_keycode_string(kc)
	match n:
		"Escape":
			return "Esc"
		"PageUp":
			return "Page Up"
		"PageDown":
			return "Page Down"
	return n


## The first key bound to an action, by name; "(unbound)" if none.
static func key(action: String) -> String:
	for k in bound(action):
		if int(k) != 0:
			return key_name(int(k))
	return Lang.t("(unbound)")


## All the keys of an action: "W / Up".
static func keys(action: String) -> String:
	var out: PackedStringArray = []
	for k in bound(action):
		if int(k) != 0:
			out.append(key_name(int(k)))
	return " / ".join(out) if not out.is_empty() else Lang.t("(unbound)")


## The four movement keys together: "WASD" when they're single letters,
## otherwise "W, A, S, D".
static func move_keys() -> String:
	var ks: Array = ["move_up", "move_left", "move_down", "move_right"].map(func(a): return key(a))
	if ks.all(func(x): return str(x).length() == 1):
		return "".join(PackedStringArray(ks))
	return ", ".join(PackedStringArray(ks))


static func _settings():
	var ml = Engine.get_main_loop()
	return ml.root.get_node_or_null("Settings") if ml != null and ml is SceneTree else null
