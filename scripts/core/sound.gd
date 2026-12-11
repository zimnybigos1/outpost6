## CBN soundpacks: a folder with soundpack.txt and JSON files of
## "sound_effect" (id, variant, volume, files, is_indoors, is_night, season)
## and "playlist" entries. Packs are found in data/soundpacks and the
## player's user://soundpacks (left as they are), and mods change them with
## their own "sound_effect" / "playlist" files (see apply_mods). Autoloaded
## as "Sound".
extends Node

const MAX_2D := 24
const HEAR_TILES := 45.0

var packs := {}          # NAME -> {"view": String, "path": String}
var current := ""
var effects := {}        # id -> Array of entries {variants:[], files:[], volume, indoors, night, season}
var playlists: Array = []
var _cache := {}
var _ui: AudioStreamPlayer
var _ambient: AudioStreamPlayer
var _music: AudioStreamPlayer
var _ambient_key := ""
var _pool: Array = []
var _music_queue: Array = []
var _rng := RandomNumberGenerator.new()
var _recent := {}        # throttle: key -> msec
var _lowpass: AudioEffectLowPassFilter
var _muffled := false
var _muffle_db := 0.0
var recording := false   # tests: every play() asked for goes in `heard`
var heard: Array = []


func _ready() -> void:
	_rng.randomize()
	_ui = AudioStreamPlayer.new()
	add_child(_ui)
	_ambient = AudioStreamPlayer.new()
	add_child(_ambient)
	# Ambient bus with a low-pass filter: muffled (not muted) when the camera is indoors.
	AudioServer.add_bus()
	var bi := AudioServer.bus_count - 1
	AudioServer.set_bus_name(bi, "Ambient")
	AudioServer.set_bus_send(bi, "Master")
	_lowpass = AudioEffectLowPassFilter.new()
	_lowpass.cutoff_hz = 20000.0
	AudioServer.add_bus_effect(bi, _lowpass)
	_ambient.bus = "Ambient"
	# Bus for sounds from other floors: heard through the floor, so low-passed.
	AudioServer.add_bus()
	var fi := AudioServer.bus_count - 1
	AudioServer.set_bus_name(fi, "Floors")
	AudioServer.set_bus_send(fi, "Master")
	var lp := AudioEffectLowPassFilter.new()
	lp.cutoff_hz = 650.0
	AudioServer.add_bus_effect(fi, lp)
	_ambient.finished.connect(func(): _ambient.play())
	_music = AudioStreamPlayer.new()
	add_child(_music)
	_music.finished.connect(_next_track)
	scan()


func scan() -> void:
	packs.clear()
	for root in load("res://scripts/core/content.gd").data_dirs("soundpacks"):
		var d := DirAccess.open(root)
		if d == null:
			continue
		for sub in d.get_directories():
			var p: String = root.path_join(sub)
			var txt := p.path_join("soundpack.txt")
			if not FileAccess.file_exists(txt):
				continue
			var name := sub
			var view := sub
			for line in FileAccess.get_file_as_string(txt).split("\n"):
				line = line.strip_edges()
				if line.begins_with("NAME:"):
					name = line.substr(5).strip_edges()
				elif line.begins_with("VIEW:"):
					view = line.substr(5).strip_edges()
			if not packs.has(name):   # (the player's own first)
				packs[name] = {"view": view, "path": p, "user": root.begins_with("user://")}


func pack_names() -> Array:
	var k := packs.keys()
	k.sort()
	return ["none"] + k


func select(name: String) -> void:
	effects.clear()
	playlists.clear()
	_cache.clear()
	_ambient.stop()
	_music.stop()
	_ambient_key = ""
	if name == "outpost6":
		name = "outpost_basic"   # (its old name)
	if not packs.has(name) and name != "none" and packs.has("outpost_basic"):
		name = "outpost_basic"   # (a pack that's gone, CC-Sounds removed say: the game's own)
	current = name
	if not packs.has(name):
		current = "none"
		return
	var base: String = packs[name].path
	var files: Array = []
	Content._collect_files(base, files)
	var n := 0
	for f in files:
		var data = JSON.parse_string(FileAccess.get_file_as_string(f))
		if typeof(data) == TYPE_DICTIONARY:
			data = [data]
		if typeof(data) != TYPE_ARRAY:
			continue
		for o in data:
			if typeof(o) == TYPE_DICTIONARY:
				n += _add(o, base, false)
	var nm := apply_mods(Content.mod_sounds)
	print("[Sound] soundpack %s: %d sound effects, %d playlists%s" % [name, n, playlists.size(), (", %d from mods" % nm) if nm > 0 else ""])


## Mods' changes to the soundpack: their "sound_effect" (and "playlist")
## objects, files from their mod's folder, replace the pack's sounds for the
## same id and variant (or add new ones). An optional "soundpacks": [NAME...]
## limits one to those packs. The pack's own files are never changed.
func apply_mods(objs: Array) -> int:
	var n := 0
	for o in objs:
		var only = o.get("soundpacks", null)
		if only != null and not current in (only if typeof(only) == TYPE_ARRAY else [only]):
			continue
		n += _add(o, str(o.get("_root", "")), true)
	return n


## One sound_effect or playlist; files from `base`. replace: take the place
## of the pack's own entries for the same id and variants.
func _add(o: Dictionary, base: String, replace: bool) -> int:
	if o.get("type", "") == "sound_effect":
		var vars: Array = []
		var v = o.get("variant", "default")
		for x in (v if typeof(v) == TYPE_ARRAY else [v]):
			vars.append(str(x).strip_edges())
		var paths: Array = []
		for fn in o.get("files", []):
			paths.append(base.path_join(str(fn)))
		var e := {"variants": vars, "files": paths, "volume": float(o.get("volume", 100)),
			"indoors": o.get("is_indoors", null), "night": o.get("is_night", null), "season": o.get("season", null)}
		var id := str(o.get("id", ""))
		if not effects.has(id):
			effects[id] = []
		if replace:
			effects[id] = effects[id].filter(func(x): return not x.variants.any(func(vv): return vv in vars))
		effects[id].append(e)
		return 1
	elif o.get("type", "") == "playlist":
		for pl in o.get("playlists", []):
			var tracks: Array = []
			for f2 in pl.get("files", []):
				if typeof(f2) == TYPE_DICTIONARY:
					tracks.append(base.path_join(str(f2.get("file", ""))))
				else:
					tracks.append(base.path_join(str(f2)))
			if replace:
				playlists = playlists.filter(func(x): return x.id != str(pl.get("id", "")))
			playlists.append({"id": str(pl.get("id", "")), "shuffle": pl.get("shuffle", false), "tracks": tracks})
	return 0


func _stream(path: String) -> AudioStream:
	if _cache.has(path):
		return _cache[path]
	var s: AudioStream = null
	if path.begins_with("res://") and ResourceLoader.exists(path):
		s = load(path)
	if s == null:
		var abs := ProjectSettings.globalize_path(path)
		if path.get_extension().to_lower() == "ogg":
			s = AudioStreamOggVorbis.load_from_file(abs)
		elif path.get_extension().to_lower() == "wav":
			s = AudioStreamWAV.load_from_file(abs)
	_cache[path] = s
	return s


func _matches(e: Dictionary, ctx: Dictionary) -> bool:
	for k in ["indoors", "night", "season"]:
		if e[k] != null and ctx.has(k) and e[k] != ctx[k]:
			return false
	return true


## Picks an entry for id/variant, falling back to the "default" variant like CBN.
func _pick(id: String, variant: String, ctx: Dictionary = {}, fixed: int = -1):
	if not effects.has(id):
		return null
	var cands: Array = []
	for e in effects[id]:
		if variant in e.variants and _matches(e, ctx):
			cands.append(e)
	if cands.is_empty() and variant != "default":
		for e in effects[id]:
			if "default" in e.variants and _matches(e, ctx):
				cands.append(e)
	if cands.is_empty():
		return null
	return cands[(fixed if fixed >= 0 else _rng.randi()) % cands.size()]


## That very variant (no falling back to "default"), like CBN's has_variant_sound.
func has_variant(id: String, variant: String) -> bool:
	if not effects.has(id):
		return false
	for e in effects[id]:
		if variant in e.variants:
			return true
	return false


func _db(vol_percent: float, bus_vol: float) -> float:
	var lin: float = clamp(vol_percent / 100.0 * bus_vol * Settings.master_volume, 0.0001, 2.0)
	return linear_to_db(lin)


## Which of the soundpack's files plays for a sound: a random one, or with
## `fixed_key` always the same one for that key. [effect, file], or [] if
## the pack has none.
func choose(id: String, variant: String, fixed_key: String = "") -> Array:
	var fixed: int = absi(fixed_key.hash()) if fixed_key != "" else -1
	var e = _pick(id, variant, {}, fixed)
	if e == null or e.files.is_empty():
		return []
	return [e, e.files[(fixed / 7 if fixed >= 0 else _rng.randi()) % e.files.size()]]


## Plays a sound effect: a random one of the soundpack's files for it, at
## `pos` in the world (panned, fading with distance) or as interface sound
## with no position. `fixed_key` makes the choice the same every time for
## that key (a gun always sounds like itself), with only a slight variation
## in pitch.
func play(id: String, variant: String = "default", pos = null, volume: float = 100.0, throttle_ms: int = 40, pitch: float = 1.0, fixed_key: String = "") -> void:
	if recording:
		heard.append(id + "|" + variant)   # (tests: what asked for a sound)
	if current == "none" or effects.is_empty() or DisplayServer.get_name() == "headless":
		return
	var key := id + "|" + variant
	var now := Time.get_ticks_msec()
	if _recent.get(key, 0) > now - throttle_ms:
		return
	_recent[key] = now
	var pick := choose(id, variant, fixed_key)
	if pick.is_empty():
		return
	var e = pick[0]
	var s := _stream(pick[1])
	if s == null:
		return
	var db := _db(e.volume * volume / 100.0, Settings.sfx_volume)
	if pos == null or Game.world == null:
		_ui.stream = s
		_ui.volume_db = db
		_ui.pitch_scale = pitch
		_ui.play()
		return
	var p := _get_2d()
	if p == null:
		return
	# A sound on another floor is placed under/over the view and muffled per floor.
	var dz := floor_gap(pos)
	if dz != 0:
		pos = Game.world.map.shifted_px(pos, Game.world.view_z)
		db -= 7.0 * abs(dz)
	p.bus = "Floors" if dz != 0 else "Master"
	p.stream = s
	p.volume_db = db
	p.global_position = pos
	p.max_distance = HEAR_TILES * float(Game.world.map.T)
	p.pitch_scale = pitch * (_rng.randf_range(0.98, 1.02) if fixed_key != "" else _rng.randf_range(0.94, 1.06))
	p.play()


## Sets up a looping sound (an engine running) on a player node of the
## caller's; false if the pack has none. volume: percent.
func setup_loop(p: AudioStreamPlayer2D, id: String, variant: String, volume: float = 100.0) -> bool:
	if current == "none" or effects.is_empty() or DisplayServer.get_name() == "headless":
		return false
	var e = _pick(id, variant)
	if e == null or e.files.is_empty():
		return false
	var key: String = e.files[0] + "#loop"
	var st: AudioStream = _cache.get(key)
	if st == null:
		var base := _stream(e.files[0])
		if base == null:
			return false
		st = base.duplicate()
		_make_loop(st)
		_cache[key] = st
	p.stream = st
	p.volume_db = _db(e.volume * volume / 100.0, Settings.sfx_volume)
	p.max_distance = HEAR_TILES * float(Game.world.map.T) if Game.world != null else 2000.0
	p.bus = "Master"
	return true


## Makes a stream loop over its whole length. (A WAV file's loop end is 0
## unless the file says otherwise; looped like that, it repeats its first
## sample over and over: a buzz like static.)
static func _make_loop(st: AudioStream) -> void:
	if st is AudioStreamOggVorbis:
		st.loop = true
	elif st is AudioStreamWAV:
		var frames := int(round(st.get_length() * st.mix_rate))
		if st.loop_end <= st.loop_begin:
			st.loop_begin = 0
			st.loop_end = frames
		st.loop_mode = AudioStreamWAV.LOOP_FORWARD


## Floors between a world position and the floor on screen (0 on single-floor maps).
func floor_gap(pos) -> int:
	if Game.world == null or Game.world.map == null or not Game.world.map.has_levels():
		return 0
	var m = Game.world.map
	var z: int = m.level_of(Vector2i(floori(pos.x / m.T), floori(pos.y / m.T)))
	if z == m.NO_Z:
		return 0
	return z - Game.world.view_z


func _get_2d() -> AudioStreamPlayer2D:
	_pool = _pool.filter(func(p): return is_instance_valid(p))
	for p in _pool:
		if is_instance_valid(p) and not p.playing:
			if p.get_parent() != Game.world:
				p.get_parent().remove_child(p)
				Game.world.add_child(p)
			return p
	if _pool.size() >= MAX_2D:
		return null
	var p := AudioStreamPlayer2D.new()
	p.attenuation = 1.6
	Game.world.add_child(p)
	_pool.append(p)
	return p


func ui(id: String) -> void:
	play(id, "default", null, 100.0, 60)


## Ambient loop from the "environment" sounds, by weather, day/night, season and indoors.
func ambient(weather_variant: String, night: bool, season: String, indoors: bool) -> void:
	if current == "none" or DisplayServer.get_name() == "headless":
		return
	_set_muffled(indoors)
	var key := "%s|%s|%s" % [weather_variant, night, season]
	if key == _ambient_key:
		_ambient.volume_db = _db(_ambient.get_meta("vol", 100.0), Settings.ambient_volume) + _muffle_db
		return
	_ambient_key = key
	# Always the outdoor sound; being indoors only muffles it.
	var ctx := {"night": night, "season": season, "indoors": false}
	var e = _pick("environment", weather_variant, ctx)
	if e == null and night:
		e = _pick("environment", "nighttime", ctx)
	if e == null:
		_ambient.stop()
		return
	var s := _stream(e.files[0])
	if s == null:
		return
	s = s.duplicate()
	_make_loop(s)   # (looped by the stream itself: no gap or click at the end)
	_ambient.stream = s
	_ambient.set_meta("vol", e.volume)
	_ambient.volume_db = _db(e.volume, Settings.ambient_volume) + _muffle_db
	_ambient.play()


func _set_muffled(on: bool) -> void:
	if on == _muffled:
		return
	_muffled = on
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(_lowpass, "cutoff_hz", 700.0 if on else 20000.0, 0.6)
	tw.tween_method(_apply_muffle, _muffle_db, -6.0 if on else 0.0, 0.6)


func _apply_muffle(v: float) -> void:
	_muffle_db = v
	_ambient.volume_db = _db(_ambient.get_meta("vol", 100.0), Settings.ambient_volume) + v


func stop_ambient() -> void:
	_ambient.stop()
	_ambient_key = ""
	for k in _layers.keys():
		layer(k, "", "")


## Extra looping layers, like CBN's ambient channels: being
## indoors or underground, the danger themes when a lot of hostiles are in
## sight. id "" stops it. Fades in and out.
var _layers := {}   # name -> {"p": AudioStreamPlayer, "key": "id|variant"}


func layer(name: String, id: String, variant: String, volume: float = 100.0, music: bool = false) -> void:
	var L: Dictionary = _layers.get(name, {})
	var key := id + "|" + variant
	if recording and id != "":
		heard.append("layer:" + key)
	if not L.is_empty() and L.key == key:
		return
	if not L.is_empty():
		var old: AudioStreamPlayer = L.p
		var tw := create_tween()
		tw.tween_property(old, "volume_db", -40.0, 1.0)
		tw.tween_callback(old.queue_free)
		_layers.erase(name)
	if id == "" or current == "none" or DisplayServer.get_name() == "headless":
		return
	var e = _pick(id, variant)
	if e == null or e.files.is_empty() or (variant != "default" and not has_variant(id, variant)):
		return
	var st := _stream(e.files[_rng.randi() % e.files.size()])
	if st == null:
		return
	st = st.duplicate()
	_make_loop(st)
	var p := AudioStreamPlayer.new()
	p.bus = "Ambient" if not music else "Master"
	p.stream = st
	add_child(p)
	var target := _db(e.volume * volume / 100.0, Settings.music_volume if music else Settings.ambient_volume)
	p.volume_db = -40.0
	p.play()
	create_tween().tween_property(p, "volume_db", target, 1.0)
	_layers[name] = {"p": p, "key": key}


func start_music() -> void:
	if playlists.is_empty() or DisplayServer.get_name() == "headless":
		return
	_music_queue = playlists[0].tracks.duplicate()
	if playlists[0].shuffle:
		_music_queue.shuffle()
	_next_track()


func _next_track() -> void:
	if _music_queue.is_empty():
		if playlists.is_empty():
			return
		_music_queue = playlists[0].tracks.duplicate()
	var s := _stream(_music_queue.pop_front())
	if s == null:
		return
	_music.stream = s
	_music.volume_db = _db(100.0, Settings.music_volume)
	_music.play()


func apply_volumes() -> void:
	_music.volume_db = _db(100.0, Settings.music_volume)
	_ambient.volume_db = _db(_ambient.get_meta("vol", 100.0), Settings.ambient_volume)
