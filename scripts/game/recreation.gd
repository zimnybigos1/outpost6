## Recreation: furniture survivors use on their breaks - to practise a skill
## (a punching bag, an exercise machine) or for fun (a pool table, a piano,
## a card table).
##
## What a piece of furniture (or terrain: a slot machine) is for comes from
## two places, the second over the first:
##   - Cataclysm's own way: its `crafting_pseudo_item`, an item whose
##     use_action is "train_skill" (training_skill, _min_level, _max_level,
##     _xp and _fatigue each _interval minutes, _xp_chance %) or "PLAY_GAME".
##     A USES_GRID_POWER item with charges_per_use needs the power grid:
##     that many kJ each interval.
##   - Outpost 6's settings, `o6_recreation` (json/own/recreation.json; mods
##     add to it with "extend"): an entry under "furniture" by id, for what
##     Cataclysm has no use for (a piano, a slot machine) or to change what
##     it says. Its fields:
##       skill, min_level, max_level, xp_per_hour, fatigue_per_hour
##                         practising a skill (up to, not including, max_level)
##       fun, morale_type, morale_hours
##                         morale when done
##       outcomes          [{chance, morale, morale_type, morale_hours, note}]:
##                         one rolled when done (won or lost at cards)
##       players           how many can use it at once (round a table)
##       power_kj_per_hour from the power grid while in use
##       music             tiles: others that near hear it (and like it)
##       label, note       the status while using it ("%s" the furniture) and
##                         the log line when done ("%s" the survivor)
##       disabled          true: not used for recreation
extends RefCounted

const Needs = preload("res://scripts/game/needs.gd")
const Power = preload("res://scripts/game/power.gd")

static var _acts := {}        # "f:id" / "t:id" -> activity ({} none)
static var _acts_n := -1
static var _spots := {}       # world instance id -> {ver, t, list: [[cell, act]]}


static func cfg() -> Dictionary:
	return Content.o6.get("o6_recreation", {}).get("default", {})


static func _reset_if_reloaded() -> void:
	var n: int = Content.furn_list.size() * 100003 + Content.ter_list.size()
	if n != _acts_n:
		_acts.clear()
		_spots.clear()
		_acts_n = n


## What the furniture (kind "f") or terrain ("t") with this id is for, if
## anything: {kind: "train"/"fun", ...the fields above, normalized}.
static func of(kind: String, id: String) -> Dictionary:
	_reset_if_reloaded()
	var key := kind + ":" + id
	if _acts.has(key):
		return _acts[key]
	var o: Dictionary = (Content.furniture if kind == "f" else Content.terrain).get(id, {})
	var a := {}
	for p in Content.as_array(o.get("crafting_pseudo_item", [])):
		a = _from_item(str(p))
		if not a.is_empty():
			break
	var over = cfg().get("furniture", {}).get(id, null)
	if typeof(over) == TYPE_DICTIONARY:
		for k in over:
			a[k] = over[k]
	if a.get("disabled", false):
		a = {}
	if not a.is_empty():
		a["kind"] = "train" if str(a.get("skill", "")) != "" else "fun"
		if a.kind == "train" and not Content.skills.has(str(a.skill)):
			a = {}   # (a skill this game doesn't have)
	_acts[key] = a
	return a


## Cataclysm's pseudo item: train_skill or PLAY_GAME.
static func _from_item(item_id: String) -> Dictionary:
	var it: Dictionary = Content.item(item_id)
	if it.is_empty():
		return {}
	var grid: bool = Content.as_array(it.get("flags", [])).has("USES_GRID_POWER")
	var per_use: float = float(it.get("charges_per_use", 0))
	for ua in Content.as_array(it.get("use_action", [])):
		if typeof(ua) == TYPE_DICTIONARY and str(ua.get("type", "")) == "train_skill":
			var every: float = maxf(1.0, float(ua.get("training_skill_interval", 12)))
			var a := {
				"skill": str(ua.get("training_skill", "")),
				"min_level": int(ua.get("training_skill_min_level", 0)),
				"max_level": int(ua.get("training_skill_max_level", 10)),
				"xp_per_hour": float(ua.get("training_skill_xp", 4)) * 60.0 / every * float(ua.get("training_skill_xp_chance", 100)) / 100.0,
				"fatigue_per_hour": float(ua.get("training_skill_fatigue", 0)) * 60.0 / every,
			}
			if grid and per_use > 0.0:
				a["power_kj_per_hour"] = per_use * 60.0 / every
			return a
		if str(ua) == "PLAY_GAME" or (typeof(ua) == TYPE_DICTIONARY and str(ua.get("type", "")) == "PLAY_GAME"):
			var a2 := {}
			if grid and per_use > 0.0:
				a2["power_kj_per_hour"] = per_use * 5.0   # (CBN: a charge a turn of play: a little)
			return a2
	return {}


## Every piece of recreation furniture on the map: [[cell, kind, id, act]].
## Cached; looked at again when furniture changes, or now and then (terrain).
static func spots(world) -> Array:
	_reset_if_reloaded()
	var map = world.map
	var key: int = world.get_instance_id()
	var c: Dictionary = _spots.get(key, {})
	if not c.is_empty() and c.map == map and c.ver == map.furn_ver and Game.time - float(c.t) < 600.0:
		return c.list
	var list: Array = []
	for i in Content.furn_list.size():
		var fid: String = Content.furn_list[i]
		if i == 0 or of("f", fid).is_empty():
			continue
		var at: int = map.furn.find(i)
		while at >= 0:
			list.append([map.cell_of_idx(at), "f", fid, of("f", fid)])
			at = map.furn.find(i, at + 1)
	for i in Content.ter_list.size():
		var tid: String = Content.ter_list[i]
		if of("t", tid).is_empty():
			continue
		var at2: int = map.ter.find(i)
		while at2 >= 0:
			if not map.has_furn(map.cell_of_idx(at2)):
				list.append([map.cell_of_idx(at2), "t", tid, of("t", tid)])
			at2 = map.ter.find(i, at2 + 1)
	_spots[key] = {"map": map, "ver": map.furn_ver, "t": Game.time, "list": list}
	return list


## How many are using (or on their way to) the thing at c.
static func users(world, c: Vector2i, except = null) -> int:
	var n := 0
	for o in world.survivors:
		if o != except and o.alive and o.job != null and o.job.get("rec_target") == c:
			n += 1
	return n


## Why s can't use it now ("" if they can).
static func why_not(world, s, c: Vector2i, a: Dictionary) -> String:
	if a.kind == "train":
		var lvl: int = int(s.skill(str(a.skill)))
		if lvl < int(a.get("min_level", 0)):
			return Lang.t("needs %s %d") % [_skill_name(str(a.skill)), int(a.min_level)]
		if lvl >= int(a.get("max_level", 10)):
			return Lang.t("nothing more to learn from it")
		if Needs.fatigue_level(s) >= int(cfg().get("no_training_at_fatigue_level", 1)):
			return Lang.t("too tired")
	if float(a.get("power_kj_per_hour", 0.0)) > 0.0 and (world.get("grid") == null or world.grid.total() < float(a.power_kj_per_hour) / 12.0):
		return Lang.t("no power")
	if users(world, c, s) >= int(a.get("players", 1)):
		return Lang.t("in use")
	if blocked_by_mood(s, a, thing_name(_kind_at(world, c), _id_at(world, c))):
		return Lang.t("still feels the last time")
	return ""


static func _kind_at(world, c: Vector2i) -> String:
	return "f" if world.map.has_furn(c) else "t"


static func _id_at(world, c: Vector2i) -> String:
	return world.map.furn_id(c) if world.map.has_furn(c) else world.map.ter_id(c)


## The moods it gives: [[morale id, arg]] (arg "": any). Fun is "Enjoyed the
## <thing>", one for each thing; a gamble's outcomes whatever they say.
static func moods(a: Dictionary, name: String) -> Array:
	var out: Array = []
	if (a.has("fun") or a.kind == "fun") and not (a.has("fun") and float(a.fun) <= 0.0):
		var mt := str(a.get("morale_type", "o6_morale_fun"))
		out.append([mt, name if mt == "o6_morale_fun" else ""])
	for oc in Content.as_array(a.get("outcomes", [])):
		if typeof(oc) == TYPE_DICTIONARY and float(oc.get("morale", 0)) != 0.0:
			out.append([str(oc.get("morale_type", "morale_game")), ""])
	return out


## Not again while its mood lasts: no second helping of the same fun, and
## no playing again to win back a loss.
static func blocked_by_mood(s, a: Dictionary, name: String) -> bool:
	for m in moods(a, name):
		if Needs.has_morale(s, str(m[0]), str(m[1])):
			return true
	return false


static func _skill_name(sk: String) -> String:
	return Content.tr_name(Content.skills.get(sk, {}).get("name", sk))


## Something for s to do on a break, if there is: {cell, kind, id, act}.
static func pick(world, s) -> Dictionary:
	var opts := options(world, s)
	return {} if opts.is_empty() else opts[randi() % opts.size()]


## Everything s could use on a break: the best spot of each kind of thing
## (one pool table of three), so a break can go to any of them.
static func options(world, s) -> Array:
	if world.mode != "base" or world.horde_active or world.emergency:
		return []
	var map = world.map
	var range_t: float = float(cfg().get("range_tiles", 30))
	var best := {}   # id -> [weight, pick]
	for sp in spots(world):
		var c: Vector2i = sp[0]
		var a: Dictionary = sp[3]
		if Vector2(c - world.base_center).length() > range_t or map.restricted.has(map.idx(c)):
			continue
		if why_not(world, s, c, a) != "" or not s.can_reach(c):
			continue
		# (fun when they're down, practice when they're fine; nearer first;
		# a table others are playing at draws more)
		var w: float = 1.0
		if a.kind == "fun":
			w *= 1.0 + clampf(-float(s.morale) / 20.0, 0.0, 2.0) + 0.5 * users(world, c, s)
		w /= 1.0 + Vector2(c - s.cell()).length() / 12.0
		w *= randf_range(0.5, 1.5)
		var key: String = sp[1] + ":" + sp[2]
		if not best.has(key) or w > float(best[key][0]):
			best[key] = [w, {"cell": c, "kind": sp[1], "id": sp[2], "act": a}]
	return best.values().map(func(b): return b[1])


## The name of the thing at c.
static func thing_name(kind: String, id: String) -> String:
	var o: Dictionary = (Content.furniture if kind == "f" else Content.terrain).get(id, {})
	return Content.tr_name(o.get("name", id))


## One line on what it's for (the hover info): "On breaks: practise Unarmed
## (to 3)", "On breaks: a game for up to 2"...
static func describe(a: Dictionary) -> String:
	var t := ""
	if a.kind == "train":
		t = Lang.t("On breaks: practise %s (from %d to %d)") % [_skill_name(str(a.skill)), int(a.get("min_level", 0)), int(a.get("max_level", 10))]
	elif int(a.get("music", 0)) > 0:
		t = Lang.t("On breaks: music for everyone nearby")
	elif not Content.as_array(a.get("outcomes", [])).is_empty():
		t = Lang.t("On breaks: a gamble for up to %d") % int(a.get("players", 1)) if int(a.get("players", 1)) > 1 else Lang.t("On breaks: a gamble")
	else:
		t = Lang.t("On breaks: a game for up to %d") % int(a.get("players", 1)) if int(a.get("players", 1)) > 1 else Lang.t("On breaks: a game")
	if float(a.get("power_kj_per_hour", 0.0)) > 0.0:
		t += Lang.t(" (needs power)")
	return t


## What it says while they're at it.
static func label(kind: String, id: String, a: Dictionary) -> String:
	var n := thing_name(kind, id)
	if str(a.get("label", "")) != "":
		return Lang.t(str(a.label)).replace("%s", n) if str(a.label).contains("%s") else Lang.t(str(a.label))
	if a.kind == "train":
		return Lang.t("Practising %s at the %s") % [_skill_name(str(a.skill)), n]
	if int(a.get("music", 0)) > 0:
		return Lang.t("Playing the %s") % n
	return Lang.t("Playing at the %s") % n


## While at it: practice, tiredness, power. Returns false if it has to stop
## (no power, nothing more to learn).
static func tick(world, s, a: Dictionary, gsecs: float) -> bool:
	var h := gsecs / 3600.0
	var pw: float = float(a.get("power_kj_per_hour", 0.0))
	if pw > 0.0 and (world.get("grid") == null or not world.grid.draw(pw * h)):
		return false
	s.fatigue += float(a.get("fatigue_per_hour", 0.0)) * h
	if a.kind == "train":
		var sk := str(a.skill)
		s.practice(sk, float(a.get("xp_per_hour", 20.0)) * h)
		if int(s.skill(sk)) >= int(a.get("max_level", 10)):
			return false
	return true


## Done (after `played` game seconds): morale, a roll of the dice, music for
## those near.
static func done(world, s, kind: String, id: String, c: Vector2i, a: Dictionary, played: float) -> void:
	if played < float(cfg().get("min_minutes_for_morale", 10)) * 60.0:
		return
	var cf := cfg()
	var with := 0
	for o in world.survivors:
		if o != s and o.alive and o.job != null and o.job.get("rec_target") == c:
			with += 1
	var hours: float = float(a.get("morale_hours", cf.get("morale_hours", 3.0)))
	var nm := thing_name(kind, id)
	if (a.has("fun") or a.kind == "fun") and not (a.has("fun") and float(a.fun) <= 0.0):
		var fun: float = float(a.get("fun", cf.get("fun_morale", 6.0))) + float(cf.get("social_morale", 2.0)) * mini(with, 3)
		var mt := str(a.get("morale_type", "o6_morale_fun"))
		var arg: String = nm if mt == "o6_morale_fun" else ""
		Needs.add_morale(s, mt, fun, hours, arg, arg != "")
	var outs: Array = Content.as_array(a.get("outcomes", []))
	if not outs.is_empty():
		var r := randf()
		var acc := 0.0
		for oc in outs:
			acc += float(oc.get("chance", 1.0 / outs.size()))
			if r <= acc or oc == outs[-1]:
				Needs.add_morale(s, str(oc.get("morale_type", "morale_game")), float(oc.get("morale", 0)), float(oc.get("morale_hours", hours)))
				if str(oc.get("note", "")) != "":
					Game.note("other", Lang.t(str(oc.note)) % s.sname, Color(0.85, 0.85, 0.7), s.cell())
				break
	var mus: float = float(a.get("music", 0))
	if mus > 0.0:
		for o in world.survivors:
			if o != s and o.alive and not o.sleeping and o.position.distance_to(s.position) < mus * world.map.T:
				Needs.add_morale(o, "morale_music", float(cf.get("music_listen_morale", 3.0)), 2.0)
		world.noise(s.position, mus, mus)
	if str(a.get("note", "")) != "":
		Game.note("other", Lang.t(str(a.note)) % s.sname, Color(0.85, 0.85, 0.7), s.cell())


# ------------------------------------------------------------ portable games

## A game in a box or a pocket: Cataclysm's PLAY_GAME (cards, chess) or
## PORTABLE_GAME (a handheld console, on its battery).
static func is_game(id: String) -> bool:
	return game_kind(id) != ""


static func game_kind(id: String) -> String:
	for ua in Content.as_array(Content.item(id).get("use_action", [])):
		var t: String = str(ua.get("type", "")) if typeof(ua) == TYPE_DICTIONARY else str(ua)
		if t == "PLAY_GAME" or t == "PORTABLE_GAME":
			return t
	return ""


## How many can play (o6_recreation "games": {id: {players}}; default 4,
## 1 for a handheld).
static func game_players(id: String) -> int:
	var g = cfg().get("games", {}).get(id, {})
	if typeof(g) == TYPE_DICTIONARY and g.has("players"):
		return int(g.players)
	return 1 if game_kind(id) == "PORTABLE_GAME" else int(cfg().get("game_players", 4))


static func _charged(it: Dictionary) -> bool:
	return game_kind(str(it.id)) != "PORTABLE_GAME" or Power.charge(it) >= 5


## The games lying in the base s could take out to play, one of each kind:
## [{cell, id}].
static func game_options(world, s) -> Array:
	if world.mode != "base" or world.horde_active or world.emergency:
		return []
	var map = world.map
	var range_t: float = float(cfg().get("range_tiles", 30))
	var best := {}   # id -> [dist, pick]
	for i in map.items:
		if map.restricted.has(i):
			continue
		var c: Vector2i = map.cell_of_idx(i)
		var d: float = Vector2(c - s.cell()).length()
		if Vector2(c - world.base_center).length() > range_t:
			continue
		for it in map.items[i]:
			var id := str(it.id)
			if not is_game(id) or (best.has(id) and float(best[id][0]) <= d) or map.free_at(c, id) <= 0 or not _charged(it):
				continue
			if Needs.has_morale(s, "o6_morale_fun", Content.item_name(id)) or not s.can_reach(c):
				continue
			best[id] = [d, {"cell": c, "id": id}]
	return best.values().map(func(b): return b[1])


## Games others are playing that s could join: the players (hosts).
static func join_options(world, s) -> Array:
	var out: Array = []
	for o in world.survivors:
		if o == s or not o.alive or o.job == null or o.job.get("game_id") == null or o.job.get("joiners") == null:
			continue
		var gid := str(o.job.game_id)
		if int(o.job.phase) < 2 or o.job.joiners.size() + 1 >= game_players(gid):
			continue
		if Needs.has_morale(s, "o6_morale_fun", Content.item_name(gid)) or not s.can_reach(o.cell()):
			continue
		out.append(o)
	return out


## A game played for `played` game seconds with `with` others.
static func game_done(s, id: String, played: float, with: int) -> void:
	if played < float(cfg().get("min_minutes_for_morale", 10)) * 60.0:
		return
	var cf := cfg()
	var fun: float = float(cf.get("fun_morale", 6.0)) + float(cf.get("social_morale", 2.0)) * mini(with, 3)
	Needs.add_morale(s, "o6_morale_fun", fun, float(cf.get("morale_hours", 3.0)), Content.item_name(id), true)


## What it says while they play: o6_recreation "games": {id: {label}}
## ("Playing cards"), else "Playing a game (<item>)".
static func game_label(id: String) -> String:
	var g = cfg().get("games", {}).get(id, {})
	if typeof(g) == TYPE_DICTIONARY and str(g.get("label", "")) != "":
		return Lang.t(str(g.label))
	return Lang.t("Playing a game (%s)") % Content.item_name(id)
