## Start of the game: create the survivors (one to five) with BN professions (skills and
## starting kit), randomly generated or customised with points from a shared
## pool. Profession points count against the pool, as in BN. The pool is the
## same however many survivors you take: quality or quantity.
extends Control

const UI = preload("res://scripts/ui/ui.gd")
const Professions = preload("res://scripts/game/professions.gd")
const Traits = preload("res://scripts/game/traits.gd")
const Difficulty = preload("res://scripts/core/difficulty.gd")
const DifficultyPanel = preload("res://scripts/ui/difficulty_panel.gd")

signal started(cfg: Dictionary)
signal back

const STATS := ["str", "dex", "int", "per"]
const STAT_NAMES := {"str": "Strength", "dex": "Dexterity", "int": "Intelligence", "per": "Perception"}   # tr

var sc: Dictionary
var survivors: Array = []
var rng := RandomNumberGenerator.new()
var cards: HBoxContainer
var points_label: Label
var count_spin: SpinBox
var tileset_opt: OptionButton
var sound_opt: OptionButton
var start_btn: Button
var profs: Array = []
## The difficulty this game will have (what was chosen last time).
var difficulty: Dictionary = {}
var diff_btn: Button


func _init() -> void:
	sc = Content.scenario()
	rng.randomize()
	profs = Professions.list()


func build_default(n: int) -> void:
	n = maxi(1, n)
	survivors.clear()
	var defs: Array = sc.get("default_professions", [])
	for i in n:
		var p = Content.professions.get(defs[i], null) if i < defs.size() else null
		survivors.append(_random(p, pool() / n, false))


func config() -> Dictionary:
	var cfg := {"survivors": survivors.duplicate(true), "tileset": tileset_opt.get_item_text(tileset_opt.selected) if tileset_opt else Settings.tileset}
	if sound_opt:
		cfg["soundpack"] = sound_opt.get_item_text(sound_opt.selected)
	cfg["difficulty"] = difficulty.duplicate(true)
	return cfg


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.055, 0.05)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 28)
	add_child(margin)
	var v := UI.vbox(10)
	margin.add_child(v)
	var top := UI.hbox(12)
	top.add_child(UI.button(tr("Back"), func(): back.emit()))
	top.add_child(UI.label(tr("New Game"), 26, UI.ACCENT))
	v.add_child(top)
	var bar := UI.hbox(10)
	v.add_child(bar)
	bar.add_child(UI.label(tr("Survivors:")))
	count_spin = SpinBox.new()
	count_spin.min_value = maxi(1, int(sc.get("survivors_min", 1)))
	count_spin.max_value = int(sc.get("survivors_max", 5))
	count_spin.value = int(sc.get("survivors_default", 3))
	count_spin.value_changed.connect(_on_count)
	bar.add_child(count_spin)
	bar.add_child(UI.button(tr("Randomize all"), _randomize_all))
	points_label = UI.label("", 15, UI.ACCENT)
	bar.add_child(points_label)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(spacer)
	difficulty = Difficulty.new_game_default()
	diff_btn = UI.button("", _open_difficulty)
	bar.add_child(diff_btn)
	_diff_text()
	start_btn = UI.button(tr("  Start  "), _start)
	start_btn.add_theme_font_size_override("font_size", UI.fs(16))
	bar.add_child(start_btn)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(scroll)
	cards = UI.hbox(10)
	scroll.add_child(cards)
	points_label.tooltip_text = tr("Points are shared by all survivors. Negative traits and stats below 8 refund points.")
	points_label.mouse_filter = Control.MOUSE_FILTER_STOP
	# a random group each time (professions, stats, skills and
	# traits, within the points), not always the scenario's default three
	_randomize_all(int(count_spin.value))


func _diff_text() -> void:
	if diff_btn == null:
		return
	var n := Difficulty.name_of(difficulty)
	var extra: PackedStringArray = []
	if Difficulty.value(difficulty, "permadeath"):
		extra.append("permadeath")
	if Difficulty.value(difficulty, "lock"):
		extra.append("locked")
	var op := str(Difficulty.value(difficulty, "outpost"))
	if op == "o6_outpost_alt":
		extra.append(tr("Outpost ALT"))
	elif op != "":
		extra.append(tr("Custom base"))
	diff_btn.text = tr("Difficulty: %s%s…") % [n, (" (" + ", ".join(extra) + ")") if not extra.is_empty() else ""]


func _open_difficulty() -> void:
	var win := DifficultyPanel.new("new", difficulty)
	win.done.connect(func(v):
		if v != null:
			difficulty = v
			Difficulty.set_new_game_default(v)
			_diff_text())
	add_child(win)


func _cost(s: Dictionary) -> int:
	var c := int(s.get("prof_points", 0)) + Traits.cost(s.get("traits", []))   # (the profession's own traits are in its points)
	for k in STATS:
		c += int(s.stats.get(k, 8)) - 8
	for k in s.skills:
		c += int(s.skills[k]) - int(s.base_skills.get(k, 0))
	return c


## One pool for the whole group: more survivors means fewer points each.
func pool() -> int:
	return int(sc.get("points_pool", 32))


func spent() -> int:
	var t := 0
	for s in survivors:
		t += _cost(s)
	return t


func _random_name(male: bool) -> String:
	var given: Array = Content.names.male if male else Content.names.female
	var fam: Array = Content.names.family
	var g: String = given[rng.randi() % given.size()] if given.size() > 0 else ("John" if male else "Jane")
	var f: String = fam[rng.randi() % fam.size()] if fam.size() > 0 else "Doe"
	return "%s %s" % [g, f]


## A survivor with this profession: its skills are free, its points count.
func _from_profession(p: Dictionary, base: Dictionary = {}) -> Dictionary:
	var male: bool = base.get("male", rng.randf() < 0.5)
	var d: Dictionary = Professions.build(p, male, rng)
	d.merge({
		"name": base.get("name", _random_name(male)),
		"male": male,
		"archetype": d.profession_id,
		"prof_points": Professions.points(p),
		"stats": base.get("stats", {"str": 8, "dex": 8, "int": 8, "per": 8}).duplicate(),
		"base_skills": d.skills.duplicate(),
		"traits": base.get("traits", []).duplicate(),
		"appearance": base.get("appearance", Traits.random_appearance(rng, male)).duplicate(),
	})
	return d


## `share` = points this survivor may use (their profession included).
## `roll_traits`: a trait or two at random (Reroll, Randomize all).
func _random(p = null, share: int = -1, roll_traits := true) -> Dictionary:
	if share < 0:
		share = max(0, pool() - spent())
	if p == null:
		var cheap: Array = profs.filter(func(x): return Professions.points(x) <= min(3, share))
		if cheap.is_empty():
			cheap = profs.filter(func(x): return Professions.points(x) <= 0)
		p = cheap[rng.randi() % cheap.size()]
	var s := _from_profession(p)
	if roll_traits:
		s.traits = _random_traits()
	# spend what is left of this survivor's share at random
	var left: int = share - _cost(s)
	var skills: Array = sc.get("creation_skills", [])
	# (a point at a time, mostly on stats, only where there's still room: a stat
	# up to two below the maximum, a skill up to 3)
	var stat_cap: int = int(sc.get("stat_max", 14)) - 2
	while left > 0:
		var stats_open: Array = STATS.filter(func(k): return int(s.stats.get(k, 8)) < stat_cap)
		var skills_open: Array = skills.filter(func(k): return int(s.skills.get(k, 0)) < 3)
		if stats_open.is_empty() and skills_open.is_empty():
			break   # everything is as high as random survivors go
		if not stats_open.is_empty() and (skills_open.is_empty() or rng.randf() < 0.6):
			var k: String = stats_open[rng.randi() % stats_open.size()]
			s.stats[k] = int(s.stats.get(k, 8)) + 1
		else:
			var k: String = skills_open[rng.randi() % skills_open.size()]
			s.skills[k] = int(s.skills.get(k, 0)) + 1
		left -= 1
	s.tasks = Professions.tasks_for(s.skills)
	return s


## Mostly a good trait and a bad one, about even in points.
func _random_traits() -> Array:
	var out: Array = []
	if rng.randf() < 0.2:
		return out
	var all: Array = Traits.all()
	var pos: Array = all.filter(func(t): return Traits.points(t) > 0 and Traits.points(t) <= 3)
	var neg: Array = all.filter(func(t): return Traits.points(t) < 0 and Traits.points(t) >= -4)
	for i in 10:
		var t: String = pos[rng.randi() % pos.size()]
		if Traits.why_not_add(out, t) == "":
			out.append(t)
			break
	for i in 10:
		var t: String = neg[rng.randi() % neg.size()]
		if Traits.why_not_add(out, t) == "" and absi(Traits.cost(out + [t])) <= 2:
			out.append(t)
			break
	return out


func _on_count(v: float) -> void:
	var n := int(v)
	while survivors.size() < n:
		survivors.append(_random())
	while survivors.size() > n:
		survivors.pop_back()
	_refresh()


func _randomize_all(n: int = -1) -> void:
	# random professions too (the default colony uses the scenario's set)
	if n < 0:
		n = survivors.size()
	n = maxi(1, n)
	survivors.clear()
	# split the points evenly; what doesn't divide goes one each to the first
	# few (32 points for three is 11 + 11 + 10, not 10 + 10 + 10)
	var each: int = pool() / n
	var extra: int = pool() % n
	for i in n:
		survivors.append(_random(null, each + (1 if i < extra else 0)))
	_refresh()


func _start() -> void:
	if spent() > pool():
		return
	var cfg := config()
	Settings.tileset = cfg.tileset
	Settings.soundpack = cfg.get("soundpack", Settings.soundpack)
	Settings.save()
	started.emit(cfg)


func _refresh() -> void:
	UI.clear(cards)
	for i in survivors.size():
		cards.add_child(_card(i))
	var left := pool() - spent()
	points_label.text = tr("   Points left: %d / %d") % [left, pool()]
	points_label.add_theme_color_override("font_color", UI.ACCENT if left >= 0 else Color(1, 0.4, 0.3))
	start_btn.disabled = left < 0


func _card(i: int) -> Control:
	var s: Dictionary = survivors[i]
	var p := UI.panel()
	p.custom_minimum_size = Vector2(270, 0)
	var v := UI.vbox(4)
	p.add_child(v)
	var top := UI.hbox(4)
	var name_edit := LineEdit.new()
	name_edit.text = s.name
	name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_edit.text_changed.connect(func(t): s.name = t)
	top.add_child(name_edit)
	top.add_child(UI.button(tr("Reroll"), func():
		survivors[i] = _random()
		_refresh()))
	v.add_child(top)
	# keep a survivor you like, and bring them back in another game
	var io := UI.hbox(4)
	var sv := UI.button(tr("Save"), func():
		var path := save_survivor(survivors[i])
		Game.dlog("game", "Survivor saved: " + path))
	sv.tooltip_text = tr("Saves this survivor (name, profession, stats, skills, traits and look) to load in another game.")
	io.add_child(sv)
	var ld := UI.button(tr("Load…"), func(): _load_menu(i))
	ld.tooltip_text = tr("Replaces this survivor with one you saved.")
	ld.disabled = saved_survivors().is_empty()
	io.add_child(ld)
	v.add_child(io)
	var row := UI.hbox(4)
	var g := OptionButton.new()
	g.add_item(tr("Male"))
	g.add_item(tr("Female"))
	g.selected = 0 if s.male else 1
	g.item_selected.connect(func(idx):
		var pr: Dictionary = Content.professions.get(s.profession_id, {})
		survivors[i] = _from_profession(pr, {"name": s.name, "male": idx == 0, "stats": s.stats, "traits": s.get("traits", [])})
		_refresh())
	row.add_child(g)
	var ao := OptionButton.new()
	ao.fit_to_longest_item = false
	ao.custom_minimum_size.x = 170
	ao.clip_text = true
	ao.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	for k in profs.size():
		ao.add_item("%s (%d)" % [Professions.name_of(profs[k], s.male), Professions.points(profs[k])])
		if profs[k].get("id", "") == s.profession_id:
			ao.selected = k
	ao.tooltip_text = s.description
	ao.item_selected.connect(func(idx):
		survivors[i] = _from_profession(profs[idx], {"name": s.name, "male": s.male, "stats": s.stats, "traits": s.get("traits", []), "appearance": s.get("appearance", [])})
		_refresh())
	row.add_child(ao)
	v.add_child(row)
	var dl := UI.label(s.description, 11, UI.DIM)
	dl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	dl.custom_minimum_size = Vector2(250, 0 if s.description == "" else 4 * 19)   # (four lines: with an ellipsis it asks for none)
	dl.max_lines_visible = 4
	dl.text_overrun_behavior = TextServer.OVERRUN_TRIM_WORD_ELLIPSIS   # (the rest in the tooltip)
	dl.tooltip_text = s.description
	dl.mouse_filter = Control.MOUSE_FILTER_PASS
	v.add_child(dl)
	v.add_child(UI.label(tr("Stats"), 12, UI.ACCENT))
	for k in STATS:
		v.add_child(_stepper(STAT_NAMES[k], s.stats, k, 8, int(sc.get("stat_min", 4)), int(sc.get("stat_max", 14))))
	v.add_child(_traits_box(s))
	v.add_child(UI.label(tr("Skills"), 12, UI.ACCENT))
	var shown: Array = sc.get("creation_skills", []).duplicate()
	for k in s.base_skills:
		if not k in shown:
			shown.append(k)
	for k in shown:
		var sk: Dictionary = Content.skills.get(k, {})
		v.add_child(_stepper(Content.tr_name(sk.get("name", k)), s.skills, k, 0, int(s.base_skills.get(k, 0)), max(int(sc.get("skill_max", 6)), int(s.base_skills.get(k, 0)))))
	var kit: PackedStringArray = []
	for e in s.kit:
		kit.append(Content.item_name(str(e.get("item", ""))))
	var worn: PackedStringArray = []
	for w in s.worn:
		worn.append(Content.item_name(str(w)))
	var wl := UI.label(tr("Wearing: ") + ", ".join(worn), 11, UI.DIM)
	wl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	wl.custom_minimum_size.x = 250
	v.add_child(wl)
	v.add_child(_appearance_box(s))
	var kl := UI.label(tr("Equipment: ") + ", ".join(kit), 12, UI.DIM)
	kl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	kl.custom_minimum_size.x = 250
	v.add_child(kl)
	return p


# ------------------------------------------------------------ saved survivors
# user://survivors/<name>.survivor, one survivor each (Godot's
# text format, so numbers stay numbers).

const SURV_DIR := "user://survivors"


static func save_survivor(s: Dictionary) -> String:
	DirAccess.make_dir_recursive_absolute(SURV_DIR)
	var base := str(s.get("name", "Survivor")).validate_filename().strip_edges()
	if base == "":
		base = "Survivor"
	var path := SURV_DIR.path_join(base + ".survivor")
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return ""
	f.store_string(var_to_str(s))
	f.close()
	return path


## The saved survivors: [{path, name, profession, data}], by name.
static func saved_survivors() -> Array:
	var out: Array = []
	var d := DirAccess.open(SURV_DIR)
	if d == null:
		return out
	for f in d.get_files():
		if not f.ends_with(".survivor"):
			continue
		var path := SURV_DIR.path_join(f)
		var data = str_to_var(FileAccess.get_file_as_string(path))
		if typeof(data) != TYPE_DICTIONARY or not data.has("stats"):
			continue
		out.append({"path": path, "name": str(data.get("name", f.get_basename())), "profession": str(data.get("profession_id", "")), "data": data})
	out.sort_custom(func(a, b): return a.name.naturalnocasecmp_to(b.name) < 0)
	return out


func _load_menu(i: int) -> void:
	var list := saved_survivors()
	var pm := PopupMenu.new()
	for k in list.size():
		var e: Dictionary = list[k]
		var pr: Dictionary = Content.professions.get(e.profession, {})
		pm.add_item("%s — %s" % [e.name, Professions.name_of(pr, bool(e.data.get("male", true))) if not pr.is_empty() else e.profession], k)
	pm.add_separator()
	pm.add_item(tr("Open the folder"), 9999)
	pm.id_pressed.connect(func(id):
		if id == 9999:
			OS.shell_open(ProjectSettings.globalize_path(SURV_DIR))
		elif id >= 0 and id < list.size():
			survivors[i] = loaded_survivor(list[id].data)
			_refresh()
		pm.queue_free())
	pm.popup_hide.connect(func(): pm.queue_free.call_deferred())
	add_child(pm)
	pm.popup(Rect2i(get_viewport().get_mouse_position(), Vector2i.ZERO))


## A saved survivor, ready for this game (missing fields filled in, a
## profession that no longer exists swapped for a default one).
func loaded_survivor(data: Dictionary) -> Dictionary:
	var s: Dictionary = data.duplicate(true)
	if not Content.professions.has(str(s.get("profession_id", ""))):
		var keep := {"name": s.get("name", _random_name(bool(s.get("male", true)))), "male": bool(s.get("male", true)), "stats": s.get("stats", {}), "traits": s.get("traits", []), "appearance": s.get("appearance", [])}
		s = _from_profession(profs[0], keep)
	for k in ["skills", "base_skills", "stats"]:
		if typeof(s.get(k)) != TYPE_DICTIONARY:
			s[k] = {}
	s.traits = Array(s.get("traits", [])).filter(func(t): return Content.mutations.has(str(t)))   # (from a mod no longer loaded)
	s.tasks = Professions.tasks_for(s.skills)
	return s


## Traits: what they have (click one to drop it) and a menu to add more.
func _traits_box(s: Dictionary) -> Control:
	var v := UI.vbox(2)
	var tl: Array = s.get("traits", [])
	var pt: Array = s.get("prof_traits", [])
	var tc: int = Traits.cost(tl)
	var head := UI.label(tr("Traits") + ("" if tl.is_empty() else (tr("  (cost %d") % tc if tc >= 0 else tr("  (give %d") % -tc) + tr(", negatives %d/%d)") % [Traits.negative_points(tl), int(Traits.cfg().get("max_negative_points", 12))]), 12, UI.ACCENT)
	head.tooltip_text = tr("Negative traits refund up to %d points per survivor.") % int(Traits.cfg().get("max_negative_points", 12))
	head.mouse_filter = Control.MOUSE_FILTER_PASS
	v.add_child(head)
	var flow := HFlowContainer.new()
	flow.custom_minimum_size.x = 250
	v.add_child(flow)
	for t in pt:
		var pl := UI.label(Traits.name_of(t) + tr(" (profession)"), 11, Color(0.6, 0.95, 0.6) if Traits.points(t) > 0 else (Color(1, 0.6, 0.5) if Traits.points(t) < 0 else UI.TEXT))
		pl.tooltip_text = tr("%s\n\n%s\n\nGranted by profession.") % [Traits.description(t), Traits.effect_text(t) if Traits.effect_text(t) != "" else load("res://scripts/game/mutations.gd").effect_text(t)]
		pl.mouse_filter = Control.MOUSE_FILTER_PASS
		flow.add_child(pl)
	var Bio = load("res://scripts/game/bionics.gd")
	for b in s.get("cbms", []):
		var bl := UI.label(Bio.name_of(str(b)) + tr(" (bionic)"), 11, Color(0.65, 0.85, 1.0))
		bl.tooltip_text = "%s\n\n%s" % [Bio.description(str(b)), Bio.effect_text(str(b))]
		bl.mouse_filter = Control.MOUSE_FILTER_PASS
		flow.add_child(bl)
	for t in tl:
		var b := UI.button("%s (%+d) ×" % [Traits.name_of(t), Traits.points(t)], func():
			tl.erase(t)
			_refresh())
		b.add_theme_font_size_override("font_size", UI.fs(11))
		b.add_theme_color_override("font_color", Color(0.6, 0.95, 0.6) if Traits.points(t) > 0 else (Color(1, 0.6, 0.5) if Traits.points(t) < 0 else UI.TEXT))
		b.tooltip_text = "%s\n\n%s" % [Traits.description(t), Traits.effect_text(t)]
		flow.add_child(b)
	var add := MenuButton.new()
	add.text = tr("+ Add a trait")
	add.flat = false
	add.add_theme_font_size_override("font_size", UI.fs(11))
	var pm := add.get_popup()
	var ids: Array = []
	var heads := {"pos": false, "neu": false, "neg": false}
	for t in Traits.all():
		var k := "pos" if Traits.points(t) > 0 else ("neg" if Traits.points(t) < 0 else "neu")
		if not heads[k]:
			heads[k] = true
			pm.add_separator({"pos": tr("Positive"), "neu": tr("Neutral"), "neg": tr("Negative")}[k])
			ids.append("")
		var why := Traits.why_not_add(tl + pt, t)
		pm.add_item("%s (%+d)%s" % [Traits.name_of(t), Traits.points(t), ("  — " + why) if why != "" and why != tr("already taken") else ""])
		var i := pm.item_count - 1
		pm.set_item_disabled(i, why != "")
		pm.set_item_tooltip(i, "%s\n\n%s" % [Traits.description(t), Traits.effect_text(t)])
		ids.append(t)
	pm.max_size = Vector2i(460, 520)
	pm.index_pressed.connect(func(i: int):
		var t: String = ids[i] if i < ids.size() else ""
		if t != "" and Traits.why_not_add(tl + pt, t) == "":
			tl.append(t)
			s["traits"] = tl
			_refresh())
	v.add_child(add)
	return v


## Their look (CBN's cosmetic traits): free; drawn where the tileset has it.
func _appearance_box(s: Dictionary) -> Control:
	var v := UI.vbox(2)
	var app: Array = s.get("appearance", [])
	s["appearance"] = app
	var names: PackedStringArray = []
	for id in app:
		if id != "FACIAL_HAIR_NONE":
			names.append(Traits.short_name(id))
	var head := UI.button(("▾ " if _open_app.has(s.name) else "▸ ") + tr("Appearance: ") + ", ".join(names), func():
		if _open_app.has(s.name):
			_open_app.erase(s.name)
		else:
			_open_app[s.name] = true
		_refresh())
	head.flat = true
	head.alignment = HORIZONTAL_ALIGNMENT_LEFT
	head.clip_text = true
	head.custom_minimum_size.x = 250
	head.add_theme_font_size_override("font_size", UI.fs(11))
	v.add_child(head)
	if not _open_app.has(s.name):
		return v
	var opts: Dictionary = Traits.appearance_options()
	for t in opts:
		var h := UI.hbox(4)
		var l := UI.label(Traits.type_name(t), 11, UI.DIM)
		l.custom_minimum_size.x = 80
		h.add_child(l)
		var ob := OptionButton.new()
		ob.custom_minimum_size.x = 160
		ob.clip_text = true
		ob.add_theme_font_size_override("font_size", UI.fs(11))
		var cur := -1
		for k in opts[t].size():
			ob.add_item(Traits.short_name(opts[t][k]))
			if app.has(opts[t][k]):
				cur = k
		ob.selected = cur
		ob.item_selected.connect(func(k: int):
			for x in opts[t]:
				app.erase(x)
			app.append(opts[t][k])
			_refresh())
		h.add_child(ob)
		v.add_child(h)
	return v


var _open_app := {}


func _stepper(title: String, dict: Dictionary, key: String, default_v: int, lo: int, hi: int) -> Control:
	var h := UI.hbox(4)
	var l := UI.label(title, 13)
	l.custom_minimum_size.x = 120
	h.add_child(l)
	var val := UI.label(str(int(dict.get(key, default_v))), 13, UI.ACCENT)
	val.custom_minimum_size.x = 26
	val.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var minus := UI.button("-", func():
		var v: int = int(dict.get(key, default_v))
		if v > lo:
			dict[key] = v - 1
			if default_v == 0 and dict[key] == 0:
				dict.erase(key)
			_refresh())
	var plus := UI.button("+", func():
		var v: int = int(dict.get(key, default_v))
		if v < hi:
			dict[key] = v + 1
			_refresh())
	h.add_child(minus)
	h.add_child(val)
	h.add_child(plus)
	return h
