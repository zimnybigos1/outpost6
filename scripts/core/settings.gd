## Player settings saved to user://settings.cfg. Autoloaded as "Settings".
extends Node

const PATH := "user://settings.cfg"

var tileset := "Outpostx16"   # a folder in data/tilesets (or user://tilesets); "None": ASCII
var soundpack := "outpost_basic"
var master_volume := 0.8
var sfx_volume := 0.8
var ambient_volume := 0.5
var music_volume := 0.4
var ui_sizes := {}           # panel key -> Vector2 (resized menus)
var debug_mode := false
var night_brightness := 0.0  # 0 = as dark as the light map says, 1 = barely darker than day (looks only)
var ui_scale := 1.0
var font_scale := 1.0        # text size, on top of the interface size
var mods: Array = []         # enabled mod ids, in load order
var core_off: Array = []     # base content / always-loaded mods the player turned off (mod manager, with a warning)
var mod_order: Array = []    # the load order set in the mod manager (mod ids; [] for the default)
var debug_reveal := false   # debug: no fog of war on raids
var autosave_min := 10       # real minutes between autosaves; 0 = off
var quicksave_slots := 3     # F5 rotates through this many quicksaves
var load_on_start := ""      # a save to load once the game has restarted (after switching to its mods)
var autosave_slots := 3      # autosaves rotate through this many
var smooth_fog := false      # raids: soft, smooth edges for line of sight instead of tile steps
var pixel_filter := "sharp"   # sharp / smooth / soft: how tiles are scaled (pixel_filter.gd)
var pixel_snap := true        # the view on whole pixels (no shimmer while it moves)
var pixel_zoom := false       # zoom in whole steps only (1x, 2x, 3x … and 1/2, 1/3 …)
var screen_shake := true     # a small kick of the view when the controlled survivor fires
var show_scenarios := true   # survivor list: the survivor's scenario under the name
var show_portraits := true   # survivor list: how they look, next to the name
var keybinds := {}           # action -> physical keycodes, where not the default (scripts/core/keybinds.gd)
var horde_compression := 1.0 # 1 = off; 2-5 = hordes with fewer, harder monsters (performance)
var language := "en"         # a folder in res://lang or a mod's lang/ (scripts/core/lang.gd)
const AUTOSAVE_CHOICES := [0, 5, 10, 20, 30, 60]
## Auto-pause on these alerts.
# tr-begin
const AUTO_PAUSE_NAMES := {"horde": "Horde attack", "bandits": "Bandit raid", "death": "Death", "hurt": "Injury",
	"supplies": "Low supplies", "party": "Party returns", "fire": "Fire", "animals": "Wild animals"}
# tr-end
# tr-begin
const AUTO_PAUSE_TIPS := {"horde": "Pauses the game when a horde attacks.", "bandits": "Pauses the game when bandits attack.",
	"death": "Pauses the game when a survivor dies.", "hurt": "Pauses the game when a survivor is injured.",
	"supplies": "Pauses the game when food or water runs low.", "party": "Pauses the game when a party returns.",
	"fire": "Pauses the game when a fire starts.", "animals": "Pauses the game when wild animals appear."}
# tr-end
var auto_pause := {"horde": true, "bandits": true, "death": true, "hurt": false, "supplies": true, "party": false, "fire": true, "animals": false}


## Automated runs (tests, --autostart) start from the default settings and
## never write the player's settings file, so they don't change it and
## don't affect one another.
var transient := false


func _ready() -> void:
	var a := OS.get_cmdline_user_args()
	for x in a:
		if x == "--autostart" or x.begins_with("--test=") or x.begins_with("--menu-test="):
			transient = true
	if not transient:
		_load()
	_log_changes(_config())   # (the starting point for what changes)


func _load() -> void:
	var cf := ConfigFile.new()
	if cf.load(PATH) != OK:
		return
	tileset = cf.get_value("graphics", "tileset", tileset)
	soundpack = cf.get_value("sound", "soundpack", soundpack)
	master_volume = cf.get_value("sound", "master", master_volume)
	sfx_volume = cf.get_value("sound", "sfx", sfx_volume)
	ambient_volume = cf.get_value("sound", "ambient", ambient_volume)
	music_volume = cf.get_value("sound", "music", music_volume)
	ui_sizes = cf.get_value("ui", "sizes", {})
	debug_mode = cf.get_value("game", "debug", false)
	night_brightness = cf.get_value("graphics", "night_brightness", night_brightness)
	ui_scale = cf.get_value("graphics", "ui_scale", ui_scale)
	font_scale = float(cf.get_value("graphics", "font_scale", font_scale))
	mods = cf.get_value("mods", "enabled", [])
	core_off = cf.get_value("mods", "core_off", [])
	mod_order = cf.get_value("mods", "order", [])
	if tileset == "RetroDays":
		tileset = "RetroDaysTileset"   # (the setting's old name)
	elif tileset == "UndeadPeople":
		tileset = "MSX++UnDeadPeopleEdition"
	elif tileset == "Outpost6":
		tileset = "Outpostx16"   # (renamed)
	elif tileset in ["Outpost6x8", "Outpost6Symbols"]:
		tileset = "Outpostx8"
	if soundpack == "outpost6":
		soundpack = "outpost_basic"   # (renamed)
	autosave_min = int(cf.get_value("game", "autosave_min", autosave_min))
	smooth_fog = bool(cf.get_value("graphics", "smooth_fog", smooth_fog))
	pixel_filter = str(cf.get_value("graphics", "pixel_filter", pixel_filter))
	pixel_snap = bool(cf.get_value("graphics", "pixel_snap", pixel_snap))
	pixel_zoom = bool(cf.get_value("graphics", "pixel_zoom", pixel_zoom))
	quicksave_slots = int(cf.get_value("game", "quicksave_slots", quicksave_slots))
	load_on_start = str(cf.get_value("game", "load_on_start", ""))
	autosave_slots = int(cf.get_value("game", "autosave_slots", autosave_slots))
	show_scenarios = bool(cf.get_value("ui", "show_scenarios", show_scenarios))
	show_portraits = bool(cf.get_value("ui", "show_portraits", show_portraits))
	keybinds = cf.get_value("input", "keybinds", {})
	if typeof(keybinds) != TYPE_DICTIONARY:
		keybinds = {}
	language = str(cf.get_value("ui", "language", language))
	screen_shake = bool(cf.get_value("graphics", "screen_shake", screen_shake))
	horde_compression = float(cf.get_value("game", "horde_compression", horde_compression))
	var ap: Dictionary = cf.get_value("game", "auto_pause", {})
	for k in ap:
		auto_pause[k] = ap[k]


func save() -> void:
	var cf := _config()
	if not transient:
		cf.save(PATH)
	_log_changes(cf)


func _config() -> ConfigFile:
	var cf := ConfigFile.new()
	cf.set_value("graphics", "tileset", tileset)
	cf.set_value("graphics", "night_brightness", night_brightness)
	cf.set_value("graphics", "ui_scale", ui_scale)
	cf.set_value("graphics", "font_scale", font_scale)
	cf.set_value("mods", "enabled", mods)
	cf.set_value("mods", "core_off", core_off)
	cf.set_value("mods", "order", mod_order)
	cf.set_value("sound", "soundpack", soundpack)
	cf.set_value("sound", "master", master_volume)
	cf.set_value("sound", "sfx", sfx_volume)
	cf.set_value("sound", "ambient", ambient_volume)
	cf.set_value("sound", "music", music_volume)
	cf.set_value("ui", "sizes", ui_sizes)
	cf.set_value("game", "debug", debug_mode)
	cf.set_value("game", "auto_pause", auto_pause)
	cf.set_value("game", "autosave_min", autosave_min)
	cf.set_value("graphics", "smooth_fog", smooth_fog)
	cf.set_value("graphics", "pixel_filter", pixel_filter)
	cf.set_value("graphics", "pixel_snap", pixel_snap)
	cf.set_value("graphics", "pixel_zoom", pixel_zoom)
	cf.set_value("game", "quicksave_slots", quicksave_slots)
	cf.set_value("game", "load_on_start", load_on_start)
	cf.set_value("game", "autosave_slots", autosave_slots)
	cf.set_value("ui", "show_scenarios", show_scenarios)
	cf.set_value("ui", "show_portraits", show_portraits)
	cf.set_value("input", "keybinds", keybinds)
	cf.set_value("ui", "language", language)
	cf.set_value("graphics", "screen_shake", screen_shake)
	cf.set_value("game", "horde_compression", horde_compression)
	return cf


## What changed, for the debug log.
func _log_changes(cf: ConfigFile) -> void:
	var now := {}
	for sec in cf.get_sections():
		for k in cf.get_section_keys(sec):
			if sec != "ui":
				now["%s/%s" % [sec, k]] = cf.get_value(sec, k)
	var diff: PackedStringArray = []
	for k in now:
		if _logged.has(k) and str(_logged[k]) != str(now[k]):
			diff.append("%s %s -> %s" % [k, str(_logged[k]), str(now[k])])
	_logged = now
	var g = Engine.get_main_loop().root.get_node_or_null("Game") if Engine.get_main_loop() != null else null
	if not diff.is_empty() and g != null:
		g.dlog("settings", ", ".join(diff))


var _logged := {}
