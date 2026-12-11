## Gun mods (CBN GUNMOD items, and items with "gunmod_data" such as the
## makeshift bayonet and combat knives): sights, grips, stocks, muzzle
## devices, rails, mechanisms, bayonets, ammo conversions, magazine adaptors
## and underbarrel weapons. A gun instance keeps its mods in inst.mods (item
## ids); CBN built-in mods count as fitted and can't be taken off.
## A mod fits any slot the gun has, CBN's or a mod's own (a custom gun's
## "receiver"); what it does with a UPS is ignored. Not supported: bionic
## weapon mods.
extends RefCounted

static var _mod_cache := {}


## The mod's data: the GUNMOD item itself, or the item with its gunmod_data
## laid over it. {} if it isn't a gun mod.
static func mod(id: String) -> Dictionary:
	if _mod_cache.has(id):
		return _mod_cache[id]
	var o := Content.item(id)
	var out := {}
	if str(o.get("type", "")) == "GUNMOD":
		out = o
	elif typeof(o.get("gunmod_data")) == TYPE_DICTIONARY:
		out = o.duplicate()
		out.merge(o.gunmod_data, true)
	_mod_cache[id] = out
	return out


## A mod's damage_modifier: {"amount": n}, [{…}] or a plain number.
static func _dmg_mod(o: Dictionary) -> float:
	var dm = o.get("damage_modifier", 0)
	if typeof(dm) == TYPE_ARRAY and not dm.is_empty():
		dm = dm[0]
	if typeof(dm) == TYPE_DICTIONARY:
		return Content.num(dm.get("amount", 0))
	return Content.num(dm)


static func is_mod(id: String) -> bool:
	var o := mod(id)
	if o.is_empty():
		return false
	if str(o.get("location", "")) == "":
		return false
	# (bionic weapon "mods" aren't fitted by hand; a mod's UPS use is ignored)
	if id.begins_with("bio_") or id.begins_with("unbio_"):
		return false
	return true


static func is_gun(inst: Dictionary) -> bool:
	# (battery and fuel tools keep a charge in "loaded" too, but aren't guns)
	# (nor is a tool with charges of its own, made full: matches, a flare, an
	# extinguisher carry "loaded" but no "ammo")
	if not inst.has("loaded"):
		return false
	var id := str(inst.get("id", ""))
	if not inst.has("ammo") and not Content.is_gun(id):
		return false
	if _isgun.has(id):
		return _isgun[id]
	var Power = load("res://scripts/game/power.gd")
	var r: bool = Content.is_gun(id) or not (Power.powered(id) or Power.is_cell(id))
	_isgun[id] = r
	return r


# a gun's modes and stats only change with what's fitted to it,
# so they're kept by its id and mods (they were worked out from the item
# data a dozen times a tick for everyone holding a gun)
static var _isgun := {}
static var _modes_c := {}
static var _stats_c := {}


static func _key(gun: Dictionary) -> String:
	if not gun.has("mods"):
		own_mods(gun)
	return "%s|%s" % [str(gun.get("id", "")), str(gun.get("mods", []))]


## Mods CBN builds into this gun (fitted for good).
static func built_in(gun_id: String) -> Array:
	var out: Array = []
	for m in Content.as_array(Content.item(gun_id).get("built_in_mods", [])):
		if not mod(str(m)).is_empty():
			out.append(str(m))
	return out


## The mods the player fitted (a new gun starts with CBN's default mods).
static func own_mods(gun: Dictionary) -> Array:
	if not gun.has("mods"):
		var d: Array = []
		for m in Content.as_array(Content.item(str(gun.id)).get("default_mods", [])):
			if is_mod(str(m)):
				d.append(str(m))
		gun["mods"] = d
	return gun.mods


## Everything fitted: built in, then the player's.
static func all_mods(gun: Dictionary) -> Array:
	return built_in(str(gun.id)) + own_mods(gun)


## The bayonet fitted to a gun (any mod with cutting damage: bayonets,
## a combat knife, a makeshift spike), or {}.
static func bayonet(gun: Dictionary) -> Dictionary:
	for m in all_mods(gun):
		var o := mod(str(m))
		if Content.num(o.get("cutting", 0)) > 0.0:
			return o
	return {}


## Tiles a bayonet reaches: 2 for those with a CBN REACH mode, else 0.
static func bayonet_reach(gun: Dictionary) -> float:
	var b := bayonet(gun)
	for mm in Content.as_array(b.get("mode_modifier", [])):
		if typeof(mm) == TYPE_ARRAY and mm.size() > 2 and str(mm[0]) == "REACH":
			return float(mm[2])
	return 0.0


## Slots on a gun: {location: count}. Pass a gun instance to count the slots
## its mods add (CBN add_mod).
static func slots(gun) -> Dictionary:
	var gun_id: String = str(gun.id) if typeof(gun) == TYPE_DICTIONARY else str(gun)
	var out := {}
	for p in Content.as_array(Content.item(gun_id).get("valid_mod_locations", [])):
		if typeof(p) == TYPE_ARRAY and p.size() >= 2:
			out[str(p[0])] = int(p[1])
	if typeof(gun) == TYPE_DICTIONARY:
		for m in all_mods(gun):
			for p in Content.as_array(mod(str(m)).get("add_mod", [])):
				if typeof(p) == TYPE_ARRAY and p.size() >= 2:
					out[str(p[0])] = int(out.get(str(p[0]), 0)) + int(p[1])
	return out


## "" if the mod fits this gun now, otherwise why not.
static func why_not(gun: Dictionary, mod_id: String) -> String:
	if not is_mod(mod_id):
		return "incompatible"
	var o := mod(mod_id)
	var loc := str(o.get("location", ""))
	var sl := slots(gun)
	if not sl.has(loc):
		return Lang.t("no %s slot") % loc
	var used := 0
	for m in all_mods(gun):
		if str(mod(str(m)).get("location", "")) == loc:
			used += 1
		if str(m) == mod_id:
			return Lang.t("already fitted")
	if used >= int(sl[loc]):
		return Lang.t("%s slot taken") % loc
	# ammo conversions need the gun to take one of these now
	var acc: Array = Content.as_array(o.get("acceptable_ammo", []))
	if not acc.is_empty() and not ammo_types(gun).any(func(t): return str(t) in acc):
		return Lang.t("wrong calibre")
	if o.has("ammo_modifier") or o.has("magazine_adaptor"):
		for m in all_mods(gun):
			var om := mod(str(m))
			if om.has("ammo_modifier") or om.has("magazine_adaptor"):
				return Lang.t("already converted")
	var g := Content.item(gun.id)
	var targets: Array = Content.as_array(o.get("mod_targets", []))
	var cats: Array = Content.as_array(o.get("mod_target_category", []))
	if targets.is_empty() and cats.is_empty():
		return ""
	if not targets.is_empty():
		if gun.id in targets or str(g.get("skill", "")) in targets:
			return ""
	if not cats.is_empty():
		var wc: Array = Content.as_array(g.get("weapon_category", []))
		for set in cats:
			var need: Array = Content.as_array(set)
			if need.all(func(c): return str(c) in wc):
				return ""
	return Lang.t("does not fit this gun")


## Ammo types the gun takes, with any conversion fitted.
static func ammo_types(gun: Dictionary) -> Array:
	for m in all_mods(gun):
		var o := mod(str(m))
		if o.has("ammo_modifier"):
			return Content.as_array(o.ammo_modifier).map(func(t): return str(t))
	return Content.gun_info(str(gun.id)).ammo_types


# ------------------------------------------------------------ fire modes
# CBN modes: [kind, name, shots, flags]. Single shots fire once per click,
# BURST / DOUBLE / MULTI fire their rounds in one quick burst, AUTO fires
# while the trigger is held. Mods add modes (auto conversions, a bayonet's
# REACH mode); underbarrel weapons add a mode that fires them instead. Every
# gun can also be swung (or stabbed with its bayonet) as a melee mode.

## Every mode of this gun: [{name, kind, shots, auto, melee, ub}].
static func modes(gun: Dictionary) -> Array:
	var k := _key(gun)
	var c = _modes_c.get(k)
	if c != null:
		return c
	if _modes_c.size() > 2000:
		_modes_c.clear()
	var r := _modes(gun)
	_modes_c[k] = r
	return r


static func _modes(gun: Dictionary) -> Array:
	var base: Array = []
	var melee_only := false   # (CBN: a gun whose only mode is MELEE can't fire until a mod adds one)
	for m in Content.as_array(Content.item(str(gun.id)).get("modes", [])):
		if typeof(m) == TYPE_ARRAY and m.size() >= 2:
			if m.size() > 3 and "MELEE" in Content.as_array(m[3]):
				melee_only = true
				continue
			base.append(_mode(m, ""))
	var melee := {}
	for mid in all_mods(gun):
		var o := mod(str(mid))
		for m in Content.as_array(o.get("mode_modifier", [])):
			if typeof(m) != TYPE_ARRAY or m.size() < 2:
				continue
			if str(m[0]) == "REACH" or "MELEE" in Content.as_array(m[3] if m.size() > 3 else []):
				melee = {"name": "bayonet", "kind": "REACH", "shots": 0, "auto": false, "melee": true, "ub": ""}
				continue
			var nm := _mode(m, "")
			# a mod's DEFAULT replaces the gun's
			if nm.kind == "DEFAULT":
				base = base.filter(func(x): return x.kind != "DEFAULT")
				base.push_front(nm)
			elif not base.any(func(x): return x.name == nm.name and x.shots == nm.shots):
				base.append(nm)
	if base.is_empty() and not melee_only:
		var semi: bool = "AUTOLOADING" in Content.as_array(Content.item(str(gun.id)).get("weapon_category", []))
		base.append({"name": "semi" if semi else "single", "kind": "DEFAULT", "shots": 1, "auto": false, "melee": false, "ub": ""})
	# underbarrel (and rail) weapons
	for mid in all_mods(gun):
		var o := mod(str(mid))
		if typeof(o.get("gun_data")) == TYPE_DICTIONARY:
			base.append({"name": Content.item_name(str(mid)), "kind": "DEFAULT", "shots": 1, "auto": false, "melee": false, "ub": str(mid)})
	if melee.is_empty() and not bayonet(gun).is_empty():
		melee = {"name": "bayonet", "kind": "REACH", "shots": 0, "auto": false, "melee": true, "ub": ""}
	if melee.is_empty():
		melee = {"name": "bash", "kind": "MELEE", "shots": 0, "auto": false, "melee": true, "ub": ""}
	base.append(melee)
	return base


static func _mode(m: Array, ub: String) -> Dictionary:
	var kind := str(m[0]).to_upper()
	var name := str(m[1])
	var shots: int = max(1, int(Content.num(m[2]))) if m.size() > 2 else 1
	var auto: bool = kind == "AUTO" or (kind == "DEFAULT" and "auto" in name.to_lower() and shots > 1)
	return {"name": name, "kind": kind, "shots": shots, "auto": auto, "melee": false, "ub": ub}


## The mode the gun is set to.
static func mode(gun: Dictionary) -> Dictionary:
	var ms := modes(gun)
	return ms[clampi(int(gun.get("mode", 0)), 0, ms.size() - 1)]


static func cycle_mode(gun: Dictionary) -> Dictionary:
	var ms := modes(gun)
	gun["mode"] = (clampi(int(gun.get("mode", 0)), 0, ms.size() - 1) + 1) % ms.size()
	return ms[gun.mode]


## Sets the gun to its first mode matching f (returns false if none does).
static func set_mode_where(gun: Dictionary, f: Callable) -> bool:
	var ms := modes(gun)
	for i in ms.size():
		if f.call(ms[i]):
			gun["mode"] = i
			return true
	return false


## A short label for the mode: "auto (4)", "burst (3)", "M203", "bayonet".
static func mode_label(m: Dictionary) -> String:
	if m.melee or m.ub != "" or int(m.shots) <= 1:
		return str(m.name)
	return "%s (%d)" % [m.name, int(m.shots)]


## The loaded state of an underbarrel weapon: its own gun instance, kept on
## the gun it's fitted to.
static func ub_inst(gun: Dictionary, mod_id: String) -> Dictionary:
	if not gun.has("ub"):
		gun["ub"] = {}
	if not gun.ub.has(mod_id):
		gun.ub[mod_id] = {"id": mod_id, "n": 1, "loaded": 0, "ammo": "", "mods": []}
	return gun.ub[mod_id]


## Gun stats with its mods: gun_info plus sight, recoil multiplier, loudness.
static func stats(gun: Dictionary) -> Dictionary:
	var k := _key(gun)
	var c = _stats_c.get(k)
	if c != null:
		return c
	if _stats_c.size() > 2000:
		_stats_c.clear()
	var r := _stats(gun)
	_stats_c[k] = r
	return r


static func _stats(gun: Dictionary) -> Dictionary:
	var base: Dictionary = Content.gun_info(gun.id)
	var mods: Array = all_mods(gun) if gun.has("id") and Content.item(str(gun.id)).get("type", "") == "GUN" else []
	var sight: float = Content.num(Content.item(gun.id).get("sight_dispersion", 60), 60.0)
	if mods.is_empty():
		var plain := base.duplicate()
		plain["sight"] = sight
		plain["recoil_mult"] = 1.0
		plain["loudness"] = 0.0
		return plain
	var st := base.duplicate()
	var handling := 0.0
	var loud := 0.0
	for m in mods:
		var o := mod(str(m))
		st.dispersion += Content.num(o.get("dispersion_modifier", 0))
		st.range_bonus += Content.num(o.get("range_modifier", 0))
		st.damage_bonus += _dmg_mod(o)
		if o.has("sight_dispersion"):
			sight = min(sight, Content.num(o.sight_dispersion, sight))
		handling += Content.num(o.get("handling_modifier", 0))
		loud += Content.num(o.get("loudness_modifier", 0))
	st.dispersion = max(0.0, st.dispersion)
	st["sight"] = sight
	st["recoil_mult"] = clamp(1.0 - 0.06 * handling, 0.5, 1.5)
	st["loudness"] = loud
	return st


## A short line for a mod: what it does.
static func effect_text(mod_id: String) -> String:
	var o := mod(mod_id)
	var parts: PackedStringArray = []
	var d := Content.num(o.get("dispersion_modifier", 0))
	if d != 0.0:
		parts.append(Lang.t("dispersion %+d") % int(d))
	if o.has("sight_dispersion"):
		parts.append(Lang.t("sight %d") % int(Content.num(o.sight_dispersion)))
	var h := Content.num(o.get("handling_modifier", 0))
	if h != 0.0:
		parts.append(Lang.t("handling %+d") % int(h))
	var r := Content.num(o.get("range_modifier", 0))
	if r != 0.0:
		parts.append(Lang.t("range %+d") % int(r))
	if _dmg_mod(o) != 0.0:
		parts.append(Lang.t("damage %+d") % int(_dmg_mod(o)))
	var l := Content.num(o.get("loudness_modifier", 0))
	if l != 0.0:
		parts.append(Lang.t("noise %+d") % int(l))
	if o.has("ammo_modifier"):
		parts.append(Lang.t("fires ") + ", ".join(PackedStringArray(Content.as_array(o.ammo_modifier).map(func(t): return str(t)))))
	elif o.has("magazine_adaptor"):
		parts.append(Lang.t("takes other magazines"))
	if typeof(o.get("gun_data")) == TYPE_DICTIONARY:
		parts.append(Lang.t("adds a %s (fire mode)") % str(o.gun_data.get("ammo", "gun")))
	if Content.num(o.get("cutting", 0)) > 0.0:
		parts.append(Lang.t("bayonet: cut %d%s") % [int(Content.num(o.cutting)), Lang.t(", reach 2") if Content.as_array(o.get("mode_modifier", [])).any(func(m): return typeof(m) == TYPE_ARRAY and str(m[0]) == "REACH") else ""])
	else:
		for m in Content.as_array(o.get("mode_modifier", [])):
			if typeof(m) == TYPE_ARRAY and m.size() > 2:
				parts.append(Lang.t("adds %s (%d) mode") % [str(m[1]), int(Content.num(m[2]))])
	return ", ".join(parts)


## Moves a mod from the survivor's pack onto a gun they carry.
static func attach(s, gun: Dictionary, mod_id: String) -> String:
	var why := why_not(gun, mod_id)
	if why != "":
		return why
	if s.inventory_take(mod_id, 1) <= 0:
		return Lang.t("no %s in the pack") % Content.item_name(mod_id)
	var conv := _converts(mod_id)
	if conv:
		_unload(s, gun)
	own_mods(gun).append(mod_id)
	_changed(gun)
	Game.note("other", Lang.t("%s fits the %s to the %s.") % [s.sname, Content.item_name(mod_id), Content.item_name(gun.id)], Color(0.75, 0.9, 0.7))
	return ""


static func detach(s, gun: Dictionary, mod_id: String) -> void:
	if not mod_id in own_mods(gun):
		return
	if _converts(mod_id):
		_unload(s, gun)
	# an underbarrel weapon's rounds go back in the pack
	if gun.has("ub") and gun.ub.has(mod_id):
		var u: Dictionary = gun.ub[mod_id]
		if int(u.get("loaded", 0)) > 0 and str(u.get("ammo", "")) != "":
			s.inventory_add({"id": str(u.ammo), "n": int(u.loaded)})
		gun.ub.erase(mod_id)
	gun.mods.erase(mod_id)
	_changed(gun)
	s.inventory_add({"id": mod_id, "n": 1})
	Game.note("other", Lang.t("%s takes the %s off the %s.") % [s.sname, Content.item_name(mod_id), Content.item_name(gun.id)], Color(0.75, 0.9, 0.7))


static func can_detach(gun: Dictionary, mod_id: String) -> bool:
	return mod_id in own_mods(gun) and not "IRREMOVABLE" in Content.as_array(mod(mod_id).get("flags", []))


static func _converts(mod_id: String) -> bool:
	var o := mod(mod_id)
	return o.has("ammo_modifier") or o.has("magazine_adaptor")


## Empties the gun (and its magazine) into the pack: for calibre changes.
static func _unload(s, gun: Dictionary) -> void:
	if int(gun.get("loaded", 0)) > 0 and str(gun.get("ammo", "")) != "":
		s.inventory_add({"id": str(gun.ammo), "n": int(gun.loaded)})
	gun.loaded = 0
	gun.ammo = ""
	if str(gun.get("mag", "")) != "":
		s.inventory_add({"id": str(gun.mag), "n": 1})
		gun.erase("mag")


static func _changed(gun: Dictionary) -> void:
	gun.erase("_ammo_ids")
	var n := modes(gun).size()
	if int(gun.get("mode", 0)) >= n:
		gun["mode"] = 0


## The carried gun a mod fits best: the wielded one first. null if none.
static func gun_for(s, mod_id: String):
	var w: Dictionary = s.wielded()
	if not w.is_empty() and is_gun(w) and why_not(w, mod_id) == "":
		return w
	for it in s.inventory:
		if is_gun(it) and why_not(it, mod_id) == "":
			return it
	return null


## A gun the survivor carries that this magazine fits (and isn't in already),
## the one in hand first; null if none.
static func gun_for_mag(s, mag_id: String):
	var guns: Array = []
	var w: Dictionary = s.wielded()
	if not w.is_empty() and is_gun(w):
		guns.append(w)
	for it in s.inventory:
		if is_gun(it) and not it in guns:
			guns.append(it)
	for g in guns:
		if mag_id in magazines(g) and str(g.get("mag", "")) != mag_id:
			return g
	return null


# ------------------------------------------------------------ magazines
# A gun keeps its default magazine (built in, as before). Any other magazine
# CBN lists for it can be fitted like an attachment, changing how many rounds
# it holds; taking it out returns the gun to its default size.

## Every magazine CBN lists for the gun, default first (a magazine adaptor
## or conversion's list instead, when one is fitted). Takes a gun id or a gun.
static func magazines(gun) -> Array:
	var src: Array = []
	if typeof(gun) == TYPE_DICTIONARY:
		for m in all_mods(gun):
			var o := mod(str(m))
			if o.has("magazine_adaptor"):
				src = Content.as_array(o.magazine_adaptor)
		if src.is_empty():
			src = Content.as_array(Content.item(str(gun.id)).get("magazines", []))
	else:
		src = Content.as_array(Content.item(str(gun)).get("magazines", []))
	var out: Array = []
	for m in src:
		if typeof(m) == TYPE_ARRAY and m.size() >= 2:
			for id in Content.as_array(m[1]):
				if Content.items.has(str(id)) and not str(id) in out:
					out.append(str(id))
	return out


static func mag_capacity(mag_id: String) -> int:
	return int(Content.num(Content.item(mag_id).get("capacity", 0)))


## Rounds the gun holds with its current magazine.
static func capacity(gun: Dictionary) -> int:
	var m := str(gun.get("mag", ""))
	if m != "" and mag_capacity(m) > 0:
		return mag_capacity(m)
	# with a magazine adaptor: its first magazine is the default
	for mid in all_mods(gun) if Content.item(str(gun.id)).get("type", "") == "GUN" else []:
		var o := mod(str(mid))
		if o.has("magazine_adaptor"):
			var ms := magazines(gun)
			if not ms.is_empty() and mag_capacity(ms[0]) > 0:
				return mag_capacity(ms[0])
	return int(Content.gun_info(str(gun.id)).capacity)


## Rounds that no longer fit go back into the pack.
static func _spill_rounds(s, gun: Dictionary) -> void:
	var cap := capacity(gun)
	var over: int = int(gun.get("loaded", 0)) - cap
	if over > 0 and str(gun.get("ammo", "")) != "":
		gun.loaded = cap
		s.inventory_add({"id": str(gun.ammo), "n": over})


static func fit_mag(s, gun: Dictionary, mag_id: String) -> String:
	if not mag_id in magazines(gun):
		return Lang.t("does not fit")
	if s.inventory_take(mag_id, 1) <= 0:
		return Lang.t("no %s in the pack") % Content.item_name(mag_id)
	if str(gun.get("mag", "")) != "":
		s.inventory_add({"id": str(gun.mag), "n": 1})
	gun["mag"] = mag_id
	_spill_rounds(s, gun)
	Game.note("other", Lang.t("%s puts a %s in the %s (%d rounds).") % [s.sname, Content.item_name(mag_id), Content.item_name(gun.id), capacity(gun)], Color(0.75, 0.9, 0.7))
	return ""


static func remove_mag(s, gun: Dictionary) -> void:
	var m := str(gun.get("mag", ""))
	if m == "":
		return
	gun.erase("mag")
	s.inventory_add({"id": m, "n": 1})
	_spill_rounds(s, gun)
	Game.note("other", Lang.t("%s takes the %s out of the %s.") % [s.sname, Content.item_name(m), Content.item_name(gun.id)], Color(0.75, 0.9, 0.7))
