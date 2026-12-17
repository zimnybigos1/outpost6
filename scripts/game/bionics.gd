## Bionics, after CBN: Compact Bionics Modules (BIONIC_ITEM items) installed
## on an Autodoc (jobs.gd SurgeryJob), each a "bionic" object. A survivor's
## are in s.bionics ([{id, on}]), their power in s.bio_power (J).
##
## What a bionic does comes from its CBN data wherever that's enough:
##   stat_bonus                 strength etc. (needs.gd)
##   bash/cut/bullet_protec     armour on those body parts (armor.gd)
##   capacity                   bionic power storage (MULTIINSTALL: each counts)
##   bio_enchantments, enchantments   enchant.gd: speed, night vision, light...
##   act_cost, react_cost, time power to switch on, and to keep on
##   fake_item                  BIONIC_TOOLS: its tool qualities while on;
##                              BIONIC_WEAPON: the weapon they fight with while
##                              out (claws, blade); BIONIC_GUN: fired in a fight
##   fuel_options, fuel_*, remote_fuel_draw, passive_fuel_efficiency
##                              power sources (below)
##   included_bionics, canceled_mutations, required_bionics, weight_capacity_bonus
## and what Cataclysm writes in its own code is done here by id (nanobots,
## the alarm, the defence systems...), with the rest listed in o6_bionics
## "not_working" (shown on the survivor sheet, and not installed).
##
## Power sources (BIONIC_POWER_SOURCE, kept on): "battery" and fuel items
## (gasoline, ethanol, plutonium, hydrogen...) put into the bionic burn at
## fuel_efficiency (o6_bionics fuel_kj: the energy in one unit), a furnace
## (o6_bionics burns_items) burns firewood by weight, "metabolism" burns
## calories, "sunlight" makes power outdoors by day, "muscle" while walking,
## and remote_fuel_draw (cable chargers) takes from the base's power grid,
## or from the batteries of a vehicle next to them.
##
## Survivors use them on their own (decide()): lights when it's dark, night
## vision at night, the defence systems and weapons in a fight, nanobots
## when hurt...; the survivor sheet can switch them by hand.
extends RefCounted

const Needs = preload("res://scripts/game/needs.gd")
const Enchant = preload("res://scripts/game/enchant.gd")
const Units = preload("res://scripts/core/units.gd")
const Power = preload("res://scripts/game/power.gd")

const TICK := 1.0   # game seconds between updates (called about once a real second)


static func cfg() -> Dictionary:
	return Content.o6.get("o6_bionics", {}).get("default", {})


static func data(id: String) -> Dictionary:
	return Content.bionics.get(id, {})


static func name_of(id: String) -> String:
	return Content.tr_name(data(id).get("name", id))


static func description(id: String) -> String:
	return Content.tr_name(data(id).get("description", ""))


static func flags(id: String) -> Array:
	return Content.as_array(data(id).get("flags", []))


static func has_flag(id: String, f: String) -> bool:
	return flags(id).has(f)


## The bionic a CBM item installs ("" if it isn't one).
static func of_item(item_id: String) -> String:
	var o: Dictionary = Content.item(item_id)
	if str(o.get("type", "")) != "BIONIC_ITEM":
		return ""
	var b := str(o.get("bionic_id", item_id))
	return b if Content.bionics.has(b) else ""


## How hard a CBM is to install (CBN "difficulty").
static func difficulty(item_id: String) -> int:
	return maxi(1, int(Content.item(item_id).get("difficulty", 5)))


## Why a bionic does nothing in Outpost 6 ("" if it works).
static func not_working(id: String) -> String:
	var nw = cfg().get("not_working", {}).get(id, null)
	return str(nw) if nw != null else ""


static func installed(s, id: String) -> bool:
	for b in s.bionics:
		if str(b.id) == id:
			return true
	return false


static func entry(s, id: String) -> Dictionary:
	for b in s.bionics:
		if str(b.id) == id:
			return b
	return {}


static func is_on(s, id: String) -> bool:
	return bool(entry(s, id).get("on", false))


static func _energy(v) -> float:
	# CBN energy: "10 kJ", "300 J", a number (kJ in old data)
	if v == null:
		return 0.0
	if typeof(v) == TYPE_STRING:
		var t: String = str(v).strip_edges().to_lower()
		var num := float(t.to_float())
		if t.ends_with("mj"):
			return num * 1e6
		if t.ends_with("kj"):
			return num * 1000.0
		if t.ends_with("j"):
			return num
		return num * 1000.0
	return float(v) * 1000.0


static func act_cost(id: String) -> float:
	return _energy(data(id).get("act_cost", 0))


static func react_cost(id: String) -> float:
	return _energy(data(id).get("react_cost", 0))


static func trigger_cost(id: String) -> float:
	return _energy(data(id).get("trigger_cost", 0))


## Seconds between react_cost payments (CBN "time", turns).
static func react_every(id: String) -> float:
	return maxf(1.0, float(data(id).get("time", 1)))


static func max_power(s) -> float:
	var m := 0.0
	for b in s.bionics:
		m += _energy(data(str(b.id)).get("capacity", 0))
	return m


static func toggled(id: String) -> bool:
	return has_flag(id, "BIONIC_TOGGLED")


static func power_source(id: String) -> bool:
	return has_flag(id, "BIONIC_POWER_SOURCE")


## Has something to switch or fire: toggled, or an activated one (act_cost).
static func usable(id: String) -> bool:
	return toggled(id) or data(id).has("act_cost") or has_flag(id, "BIONIC_GUN")


# ----------------------------------------------------------- installing

## Why it can't go in ("" if it can).
static func why_not_install(s, id: String) -> String:
	if not Content.bionics.has(id):
		return Lang.t("not a bionic")
	if not_working(id) != "":
		return Lang.t("it does nothing here yet (%s)") % Lang.t(not_working(id))
	if installed(s, id) and not has_flag(id, "MULTIINSTALL"):
		return Lang.t("already installed")
	for r in Content.as_array(data(id).get("required_bionics", [])):
		if not installed(s, str(r)):
			return Lang.t("needs %s first") % name_of(str(r))
	return ""


static func install(s, id: String) -> void:
	var d := data(id)
	s.bionics.append({"id": id, "on": has_flag(id, "INITIALLY_ACTIVATE") or power_source(id) and not d.has("fuel_options")})
	for inc in Content.as_array(d.get("included_bionics", [])):
		if Content.bionics.has(str(inc)) and not installed(s, str(inc)):
			s.bionics.append({"id": str(inc), "on": false})
	for m in Content.as_array(d.get("canceled_mutations", [])):
		s.traits.erase(str(m))
		s.mutated.erase(str(m))
	refresh(s)


## Why this one can't be taken out ("" if it can): CBN can_uninstall
## (with its no_uninstall_reason), or it comes as part of another one.
static func why_not_remove(s, id: String) -> String:
	if not installed(s, id):
		return Lang.t("not installed")
	var d := data(id)
	if d.get("can_uninstall", true) == false:
		return Lang.t(str(d.get("no_uninstall_reason", "it cannot be removed")))
	for b in s.bionics:
		if str(b.id) != id and Content.as_array(data(str(b.id)).get("included_bionics", [])).has(id):
			return Lang.t("it is part of the %s") % name_of(str(b.id))
	return ""


## Takes one out (one of several, for those installed more than once),
## with the ones that came with it. Returns the CBM to hand back ("" for a
## faulty one, or one with no module).
static func uninstall(s, id: String) -> String:
	for i in s.bionics.size():
		if str(s.bionics[i].id) == id:
			s.bionics.remove_at(i)
			break
	if not installed(s, id):
		for inc in Content.as_array(data(id).get("included_bionics", [])):
			for j in range(s.bionics.size() - 1, -1, -1):
				if str(s.bionics[j].id) == str(inc):
					s.bionics.remove_at(j)
		s.bio_fuel.erase(id)
	refresh(s)
	sync_weapon(s)   # (a weapon that was out goes with it)
	if has_flag(id, "BIONIC_FAULTY") or Content.item(id).get("type", "") != "BIONIC_ITEM":
		return ""
	return id


## Anything about their bionics or mutations changed: stats, HP, the
## enchantment cache.
static func refresh(s) -> void:
	s.ench_ver += 1
	s.bio_power = minf(s.bio_power, max_power(s))
	if s.has_method("recalc_max_hp"):
		s.recalc_max_hp()


# ------------------------------------------------------------- switching

## Switch a toggled bionic on or off. Returns why it couldn't ("" if done).
static func set_on(s, id: String, on: bool, quiet := false) -> String:
	var b := entry(s, id)
	if b.is_empty() or not (toggled(id) or is_weapon(id)):
		return Lang.t("cannot be switched")
	if bool(b.get("on", false)) == on:
		return ""
	if on:
		# (a gun pays per shot, not for being drawn)
		var cost := act_cost(id) if not has_flag(id, "BIONIC_GUN") else 0.0
		if s.bio_power < maxf(cost, act_cost(id) if has_flag(id, "BIONIC_GUN") else 0.0):
			return Lang.t("not enough bionic power")
		s.bio_power -= cost
	b["on"] = on
	if is_weapon(id):
		_weapon(s, id, on)
	refresh(s)
	if not quiet and s.world != null:
		var w: bool = is_weapon(id)
		Game.note("other", ((Lang.t("%s brings out their %s.") if on else Lang.t("%s puts away their %s.")) if w else (Lang.t("%s switches on their %s.") if on else Lang.t("%s switches off their %s."))) % [s.sname, name_of(id)], Color(0.7, 0.85, 1.0), s.cell())
	return ""


## A bionic weapon or gun (blades, a laser): wielded while it's on.
static func is_weapon(id: String) -> bool:
	return (has_flag(id, "BIONIC_WEAPON") or has_flag(id, "BIONIC_GUN")) and Content.items.has(str(data(id).get("fake_item", "")))


## Out: it's what they hold (what they held stays in their pack), and
## another bionic weapon goes away. Away: their hands are free.
static func _weapon(s, id: String, on: bool) -> void:
	if on:
		for o in s.bionics:
			if str(o.id) != id and bool(o.get("on", false)) and is_weapon(str(o.id)):
				o["on"] = false
		var fi := str(data(id).get("fake_item", ""))
		var inst: Dictionary = load("res://scripts/core/itemgroups.gd").make(fi, 1)
		inst["bionic"] = id
		inst["ammo"] = ""
		s.bio_wield = inst
		s.wield = BIO_WIELD
		s.aim_level = 0.0
	elif s.wield == BIO_WIELD and str(s.bio_wield.get("bionic", "")) == id:
		s.wield = -1
		s.bio_wield = {}
		if s.has_method("_auto_wield"):
			s._auto_wield()   # (back to what they'd hold)


const BIO_WIELD := -2   # (survivor.wield while a bionic weapon is out)


## A bionic weapon goes away when something else is wielded (or nothing),
## and what's wielded is no bionic weapon once it's switched off.
static func sync_weapon(s) -> void:
	var out := ""
	if s.wield == BIO_WIELD:
		out = str(s.bio_wield.get("bionic", ""))
		if out == "" or not is_on(s, out):
			s.wield = -1
			s.bio_wield = {}
			out = ""
	for b in s.bionics:
		if bool(b.get("on", false)) and is_weapon(str(b.id)) and str(b.id) != out:
			b["on"] = false
			refresh(s)


## What they hold while a bionic weapon is out: its item (a bionic gun
## "loaded" with as many shots as there's power for).
static func held(s) -> Dictionary:
	var inst: Dictionary = s.bio_wield
	var id := str(inst.get("bionic", ""))
	if has_flag(id, "BIONIC_GUN"):
		var c := act_cost(id)
		inst["loaded"] = 0 if gun_stats(id).is_empty() else (int(s.bio_power / c) if c > 0.0 else 99)
	return inst


## The bionic weapon they have out, as an item ({} if none).
static func weapon(s) -> Dictionary:
	if s.wield == BIO_WIELD and not s.bio_wield.is_empty() and has_flag(str(s.bio_wield.get("bionic", "")), "BIONIC_WEAPON"):
		return s.bio_wield
	return {}


## Tool qualities from bionics that are on (an integrated toolset, a
## fingerpick...): {quality: level}.
static func qualities(s) -> Dictionary:
	var out := {}
	for b in s.bionics:
		var id := str(b.id)
		var fi := str(data(id).get("fake_item", ""))
		if fi == "" or has_flag(id, "BIONIC_WEAPON") or has_flag(id, "BIONIC_GUN"):
			continue
		if toggled(id) and not bool(b.get("on", false)):
			continue
		for q in Content.item_qualities(fi):
			out[q] = maxi(int(out.get(q, -999)), int(Content.item_qualities(fi)[q]))
		# (CBN's toolset does its jobs by use actions: hammer, crowbar, screwdriver...)
		for ua in Content.as_array(Content.item(fi).get("use_action", [])):
			var t: String = str(ua.get("type", "")) if typeof(ua) == TYPE_DICTIONARY else str(ua)
			var q2 = cfg().get("use_action_qualities", {}).get(t, null)
			if typeof(q2) == TYPE_ARRAY and q2.size() >= 2:
				out[str(q2[0])] = maxi(int(out.get(str(q2[0]), -999)), int(q2[1]))
	# (fingertip razors and the like, always out: CBN's own fake items)
	for id2 in cfg().get("always_qualities", {}):
		if installed(s, id2):
			var aq: Dictionary = cfg().always_qualities[id2]
			for q3 in aq:
				out[q3] = maxi(int(out.get(q3, -999)), int(aq[q3]))
	return out


## Armour from bionics on a body part (CBN part ids: torso, head, arm_l...)
## for a damage type ("bash", "cut", "bullet").
static func protection(s, part: String, dtype: String) -> float:
	var a := 0.0
	for b in s.bionics:
		for e in Content.as_array(data(str(b.id)).get(dtype + "_protec", [])):
			if typeof(e) == TYPE_ARRAY and e.size() >= 2 and str(e[0]) == part:
				a += float(e[1])
	return a


## Carrying (CBN weight_capacity_bonus, "20 kg").
static func carry_bonus_g(s) -> float:
	var g := 0.0
	for b in s.bionics:
		var w = data(str(b.id)).get("weight_capacity_bonus", null)
		if w != null:
			g += Units.weight_g(w)
	return g


# ------------------------------------------------------------- each tick

## Called with game seconds since the last call (about a game second).
static func tick(s, gdt: float) -> void:
	if s.bionics.is_empty() or not s.alive:
		return
	sync_weapon(s)
	var cap := max_power(s)
	# keeping things on
	for b in s.bionics:
		if not bool(b.get("on", false)):
			continue
		var id := str(b.id)
		var rc := react_cost(id)
		if rc > 0.0:
			var need := rc * gdt / react_every(id)
			if s.bio_power < need:
				b["on"] = false
				if is_weapon(id):
					_weapon(s, id, false)
				refresh(s)
				Game.note("other", Lang.t("%s's %s shuts down: out of bionic power.") % [s.sname, name_of(id)], Color(1, 0.75, 0.5), s.cell())
				continue
			s.bio_power -= need
	# power sources
	if cap > 0.0:
		for b in s.bionics:
			var id2 := str(b.id)
			if power_source(id2) and (bool(b.get("on", false)) or data(id2).has("passive_fuel_efficiency")):
				_generate(s, id2, b, gdt, cap)
		s.bio_power = clampf(s.bio_power, 0.0, cap)
	_effects(s, gdt)


## What a bionic takes to keep going (W), on or not: its reactive cost, or a
## faulty one's drain. 0 if nothing.
static func drain_w(id: String) -> float:
	var w := react_cost(id) / react_every(id)
	var fx = cfg().get("faulty", {}).get(id, null)
	if typeof(fx) == TYPE_DICTIONARY:
		w += float(fx.get("drain_w", 0.0))
	return w


## Power going in and out now (W): the power sources by how things are
## (sun, food, walking, fuel, the grid), less what's on.
static func net_w(s) -> float:
	var c := cfg()
	var w := 0.0
	for b in s.bionics:
		var id := str(b.id)
		var on: bool = bool(b.get("on", false))
		if on and react_cost(id) > 0.0:
			w -= react_cost(id) / react_every(id)
		var fx = c.get("faulty", {}).get(id, null)
		if typeof(fx) == TYPE_DICTIONARY:
			w -= float(fx.get("drain_w", 0.0))
		if not power_source(id) or not (on or data(id).has("passive_fuel_efficiency")):
			continue
		var d := data(id)
		var burn := burner(id)
		var eff: float = (float(burn.get("efficiency", 0.4)) if not burn.is_empty() else float(d.get("fuel_efficiency", 1.0))) if on else float(d.get("passive_fuel_efficiency", 0.0))
		if eff <= 0.0:
			continue
		if d.has("remote_fuel_draw"):
			var g = s.world.get("grid") if s.world != null else null
			if g != null and s.world.mode == "base" and g.total() > 0.0 or cable_vehicle(s) != null:
				w += _energy(d.remote_fuel_draw) * eff
			continue
		for f in fuel_options(id):
			match str(f):
				"metabolism":
					if s.kcal_deficit < float(Needs.c("very_hungry", 1800)):
						w += float(c.get("metabolism_w", 300.0))
				"sunlight":
					if s.world != null and s.world.lighting != null and not Needs.is_indoors(s.world, s.cell()) and s.world.lighting.daylight() > 50.0:
						w += float(c.get("solar_w", 25.0)) * eff
				"muscle":
					if s.moving:
						w += float(c.get("muscle_w", 40.0)) * eff
				_:
					if float(s.bio_fuel.get(id, {}).get(str(f), 0.0)) > 0.0:
						w += float(c.get("fuel_burn_w", {}).get(str(f), c.get("fuel_burn_w_default", 500.0)))
	return w


## A vehicle with charge in its batteries within reach of a charging cable
## (o6_bionics cable_reach tiles), or null.
static func VSys():
	return load("res://scripts/vehicles/vehicle_systems.gd")


static func cable_vehicle(s):
	if s.world == null or s.world.get("vehicles") == null:
		return null
	if s.in_vehicle != null and is_instance_valid(s.in_vehicle) and VSys().battery_left(s.in_vehicle) > 0.0:
		return s.in_vehicle
	var reach: int = int(cfg().get("cable_reach", 2))
	var map = s.world.map
	var c0: Vector2i = s.cell()
	for dy in range(-reach, reach + 1):
		for dx in range(-reach, reach + 1):
			var q := c0 + Vector2i(dx, dy)
			var vh = map.veh_cells.get(map.idx(q)) if map.in_bounds(q) else null
			if vh != null and is_instance_valid(vh) and VSys().battery_left(vh) > 0.0:
				return vh
	return null


## A power source's output for gdt seconds.
static func _generate(s, id: String, b: Dictionary, gdt: float, cap: float) -> void:
	var room: float = cap - s.bio_power
	if room <= 0.0:
		return
	var d := data(id)
	var on: bool = bool(b.get("on", false))
	var burn := burner(id)
	var eff: float = (float(burn.get("efficiency", 0.4)) if not burn.is_empty() else float(d.get("fuel_efficiency", 1.0))) if on else float(d.get("passive_fuel_efficiency", 0.0))
	if eff <= 0.0:
		return
	var c := cfg()
	# drawing from the grid (cable chargers, while at the base), or else from
	# a vehicle's batteries next to them
	if d.has("remote_fuel_draw"):
		var draw := minf(room, _energy(d.remote_fuel_draw) * gdt)
		var g = s.world.get("grid") if s.world != null else null
		if g != null and s.world.mode == "base" and g.total() * 1000.0 > draw:
			g.mod(-draw / 1000.0)
			s.bio_power += draw * eff
			return
		var vh = cable_vehicle(s)
		if vh != null:
			var want_kj: float = draw / 1000.0
			var got: float = (want_kj - VSys().drain(vh, want_kj)) * 1000.0
			s.bio_power += got * eff
		return
	for f in fuel_options(id):
		var fid := str(f)
		match fid:
			"metabolism":
				# (CBN: burns stored calories; not while starving)
				if s.kcal_deficit < float(Needs.c("very_hungry", 1800)):
					var w: float = minf(room, float(c.get("metabolism_w", 300.0)) * gdt)
					s.kcal_deficit += w / eff / 4184.0
					s.bio_power += w
					room -= w
			"sunlight":
				if s.world != null and s.world.lighting != null and not Needs.is_indoors(s.world, s.cell()) and s.world.lighting.daylight() > 50.0:
					var p: float = minf(room, float(c.get("solar_w", 25.0)) * eff * gdt)
					s.bio_power += p
					room -= p
			"muscle":
				if s.moving:
					var p2: float = minf(room, float(c.get("muscle_w", 40.0)) * eff * gdt)
					s.bio_power += p2
					room -= p2
			_:
				# a fuel inside the bionic
				var have: Dictionary = s.bio_fuel.get(id, {})
				var units: float = float(have.get(fid, 0.0))
				if units <= 0.0:
					continue
				var kj: float = float(c.get("fuel_kj", {}).get(fid, 1.0)) if burn.is_empty() else Content.item_weight_g(fid) * float(burn.get("kj_per_g", 15.0))
				var max_w: float = float(c.get("fuel_burn_w", {}).get(fid, c.get("fuel_burn_w_default", 500.0)))
				var e: float = minf(room, max_w * gdt)
				var use_units: float = e / maxf(0.001, kj * 1000.0 * eff)
				use_units = minf(use_units, units)
				have[fid] = units - use_units
				s.bio_fuel[id] = have
				s.bio_power += use_units * kj * 1000.0 * eff
				room = cap - s.bio_power


## A furnace (o6_bionics burns_items): burns firewood, sticks, paper... from
## the stores, by weight (kj_per_g); its capacity in pieces.
static func burner(id: String) -> Dictionary:
	var b = cfg().get("burns_items", {}).get(id, null)
	return b if typeof(b) == TYPE_DICTIONARY else {}


static func fuel_capacity(id: String) -> float:
	var b := burner(id)
	return float(b.get("capacity", 10)) if not b.is_empty() else float(data(id).get("fuel_capacity", 0))


## What it runs on: CBN fuel_options, or for a furnace the things that burn.
static func fuel_options(id: String) -> Array:
	if not burner(id).is_empty():
		return load("res://scripts/game/fire.gd").fuel_items().filter(func(f): return Content.items.has(str(f)))
	return Content.as_array(data(id).get("fuel_options", []))


## How much fuel a power source takes (CBN fuel_capacity, units) and has.
static func fuel_room(s, id: String) -> float:
	var cap := fuel_capacity(id)
	var have := 0.0
	for k in s.bio_fuel.get(id, {}):
		have += float(s.bio_fuel[id][k])
	return maxf(0.0, cap - have)


## Fuel items that this bionic burns (not metabolism, sunlight, muscle).
static func fuel_items(id: String) -> Array:
	return fuel_options(id).filter(func(f): return not str(f) in ["metabolism", "sunlight", "muscle", "wind"])


## Puts `n` units of a fuel item into a power source (n x fuel_multiplier).
static func add_fuel(s, id: String, fuel: String, n: float) -> void:
	var have: Dictionary = s.bio_fuel.get(id, {})
	have[fuel] = float(have.get(fuel, 0.0)) + n * float(data(id).get("fuel_multiplier", 1))
	s.bio_fuel[id] = have


# ------------------------------------------------------- what they do

static func _effects(s, gdt: float) -> void:
	var c := cfg()
	# repair nanobots: heal, paying power (and a few calories)
	if is_on(s, "bio_nanobots") and s.hp < s.max_hp:
		var t: float = float(s.bio_cd.get("nano", 0.0)) + gdt
		var every: float = float(c.get("nanobots_every_s", 30.0))
		while t >= every and s.hp < s.max_hp and s.bio_power >= trigger_cost("bio_nanobots"):
			t -= every
			s.bio_power -= trigger_cost("bio_nanobots")
			s.kcal_deficit += float(data("bio_nanobots").get("kcal_trigger_cost", 0))
			s.hp = minf(s.max_hp, s.hp + float(c.get("nanobots_hp", 1.0)))
		s.bio_cd["nano"] = t
	# sensory dulling: no pain
	if is_on(s, "bio_painkiller"):
		s.painkiller = maxf(s.painkiller, float(c.get("painkiller_level", 60.0)))
	# the aero-evaporator: water from the air
	if is_on(s, "bio_evap") and s.thirst > 0.0:
		s.thirst = maxf(0.0, s.thirst - float(c.get("evap_quench_per_hour", 40.0)) * gdt / 3600.0)
	# synaptic regeneration: less sleep needed
	if is_on(s, "bio_synaptic_regen"):
		s.fatigue = maxf(0.0, s.fatigue - float(c.get("synaptic_fatigue_per_hour", 6.0)) * gdt / 3600.0)
	# dopamine stimulators
	if is_on(s, "afs_bio_dopamine_stimulators"):
		Needs.add_morale(s, "morale_feeling_good", float(c.get("dopamine_morale", 10.0)), 0.1)
	# faulty bionics (a botched install): their troubles, now and then
	for b in s.bionics:
		var fx = c.get("faulty", {}).get(str(b.id), null)
		if typeof(fx) == TYPE_DICTIONARY:
			_faulty(s, str(b.id), fx, gdt)


static func _faulty(s, id: String, fx: Dictionary, gdt: float) -> void:
	if fx.has("morale"):
		Needs.add_morale(s, "o6_morale_faulty_bionic", float(fx.morale), 0.1, name_of(id), true)
	if fx.has("drain_w"):
		s.bio_power = maxf(0.0, s.bio_power - float(fx.drain_w) * gdt)
	if fx.has("fatigue_per_hour"):
		s.fatigue += float(fx.fatigue_per_hour) * gdt / 3600.0
	# something every so often (chance an hour)
	var ch: float = float(fx.get("chance_per_hour", 0.0)) * gdt / 3600.0
	if ch <= 0.0 or randf() > ch:
		return
	if fx.has("noise"):
		s.world.noise(s.position, float(fx.noise), float(fx.noise))
	if fx.has("damage"):
		s.take_damage(float(fx.damage), null)
	if fx.has("stun"):
		s.stun_t = maxf(s.stun_t, float(fx.stun))
	if fx.has("power_loss"):
		s.bio_power = maxf(0.0, s.bio_power - _energy(fx.power_loss))
	if fx.has("field"):
		s.world.fields.add(s.cell(), str(fx.field), 1)
	if str(fx.get("note", "")) != "":
		Game.note("other", Lang.t(str(fx.note)) % s.sname, Color(1, 0.75, 0.5), s.cell())


## Using an activated (not toggled) bionic: adrenaline, blood filter...
## Returns a message ("" if nothing to say), or why it can't.
static func activate(s, id: String) -> String:
	if not installed(s, id):
		return ""
	var cost := act_cost(id)
	if s.bio_power < cost:
		return Lang.t("%s: not enough bionic power for the %s.") % [s.sname, name_of(id)]
	var c := cfg()
	match id:
		"bio_adrenaline":
			Needs.add_effect(s, "adrenaline", 1, float(c.get("adrenaline_hours", 0.3)))
		"bio_blood_filter":
			for e in Content.as_array(c.get("blood_filter_removes", [])):
				s.effects.erase(str(e))
		"bio_blood_anal":
			var bad: Array = s.effects.keys().map(func(k): return Content.effect_name(k, int(s.effects[k].i)))
			s.bio_power -= cost
			return Lang.t("%s's blood analysis: %s.") % [s.sname, ", ".join(bad) if not bad.is_empty() else Lang.t("nothing wrong")]
		"bio_flashbang", "bio_shockwave", "bio_resonator":
			_burst(s, id)
		_:
			if not has_flag(id, "BIONIC_GUN"):
				return ""
	s.bio_power -= cost
	return ""


## A burst around them: flashbang (stuns), shockwave (knocks back, hurts),
## resonator (hurts, and things nearby).
static func _burst(s, id: String) -> void:
	var c: Dictionary = cfg().get("bursts", {}).get(id, {})
	var r: float = float(c.get("radius", 3)) * s.world.map.T
	for m in s.world.monsters.duplicate():
		if not m.alive or m.position.distance_to(s.position) > r:
			continue
		if c.has("damage"):
			m.take_damage(float(c.damage) * randf_range(0.7, 1.2), s)
		if c.has("stun"):
			m.stun_t = maxf(m.stun_t, float(c.stun))
		if c.has("push") and m.alive:
			# (pushed back tile by tile, and no further than a wall)
			var dir: Vector2 = (m.position - s.position).normalized()
			var map = s.world.map
			for k in int(ceil(float(c.push))):
				var to: Vector2 = m.position + dir * map.T
				if not map.in_bounds(map.cell_at(to)) or not map.passable_s(map.cell_at(to)):
					break
				m.position = to
	if c.has("noise"):
		s.world.noise(s.position, float(c.noise), float(c.noise))
	if id == "bio_flashbang":
		s.world.effects.flash(s.position, 0.0)


# --------------------------------------------------------- bionic guns

## A bionic gun's numbers, as {id, range, damage, type, ap, cost} ({}
## if it isn't one).
static func gun_stats(id: String) -> Dictionary:
	if not has_flag(id, "BIONIC_GUN"):
		return {}
	var fi := str(data(id).get("fake_item", ""))
	var g: Dictionary = Content.item(fi)
	var rd = g.get("ranged_damage", {})
	if typeof(rd) == TYPE_ARRAY and rd.size() > 0:
		rd = rd[0]
	if g.is_empty() or typeof(rd) != TYPE_DICTIONARY:
		return {}
	return {"id": id, "range": float(g.get("range", 10)), "damage": Content.num(rd.get("amount", 10)), "type": str(rd.get("damage_type", "bullet")),
		"ap": Content.num(rd.get("armor_penetration", 0)), "dispersion": float(g.get("dispersion", 30)), "cost": act_cost(id), "fake": fi}


## Seconds between shots of a bionic gun.
static func gun_cooldown(id: String) -> float:
	return float(cfg().get("gun_cooldown_s", {}).get(id, cfg().get("gun_cooldown_default_s", 3.0)))


## Fires the bionic gun they hold along `angle` (combat.gd's fire, for a
## gun that's a bionic): a projectile with its damage, paid in power.
static func fire_angle(s, angle: float, inst: Dictionary) -> bool:
	var g := gun_stats(str(inst.get("bionic", "")))
	if g.is_empty() or s.bio_power < float(g.cost):
		return false
	var Combat = load("res://scripts/game/combat.gd")
	var world = s.world
	var T: float = world.map.T
	var dev := (randf() + randf() - 1.0) * deg_to_rad(maxf(5.0, float(g.dispersion) + s.current_dispersion() * 0.3) / 60.0)
	var start: Vector2 = s.position + Vector2.from_angle(angle) * T * 0.35
	var dir := Vector2.from_angle(angle + dev)
	var r: Dictionary = Combat._projectile(world, s, start, dir, float(g.range) * T)
	world.effects.tracer(start, r.end)
	s.bio_power -= float(g.cost)
	if r.hit != null:
		var ai := {"damage": float(g.damage), "type": "bullet" if str(g.type) in ["bullet", "heat", "electric"] else str(g.type), "ap": float(g.ap), "effects": []}
		Combat._hit(world, s, r.hit, ai, {"damage_bonus": 0.0})
	world.effects.flash(start, angle)
	world.noise(s.position, 8, 8.0)
	s.practice("gun", 3)
	return true


# ------------------------------------------------- their own decisions

## Switches things on and off as the moment needs (called every few
## seconds): lights in the dark, night vision at night, defences and weapons
## in a fight, nanobots when hurt, power sources always.
static func decide(s) -> void:
	if s.bionics.is_empty() or not s.alive or s.controlled and s.get("manual_bionics") == true:
		return
	var cap := max_power(s)
	var frac: float = s.bio_power / cap if cap > 0.0 else 0.0
	var fight: bool = (s.target != null and is_instance_valid(s.target)) or (s.world != null and (s.world.emergency or s.world.horde_active and s.priorities.get("combat", 0) > 0))
	var dark: bool = s.world != null and float(s.world.light_at(s.cell())) < float(cfg().get("dark_light", 3.5))
	for b in s.bionics:
		var id := str(b.id)
		if not (toggled(id) or is_weapon(id)) or not_working(id) != "" or bool(b.get("manual", false)):
			continue
		var want := false
		var fl := flags(id)
		if s.controlled and is_weapon(id):
			continue   # (yours to draw when you control them)
		if power_source(id):
			want = true
		elif has_flag(id, "BIONIC_FAULTY"):
			want = bool(b.get("on", false))
		elif id == "bio_nanobots" or id == "bio_leukocyte":
			want = s.hp < s.max_hp * 0.95 and frac > 0.1
		elif id == "bio_painkiller":
			want = s.hp < s.max_hp * 0.5 and frac > 0.15
		elif id == "bio_alarm":
			want = s.sleeping and frac > 0.1
		elif fl.has("COMBAT_NPC_USE") or id in Content.as_array(cfg().get("combat_use", [])):
			want = fight and frac > 0.2
		elif is_weapon(id):
			want = fight and frac > 0.1 and _weapon_better(s, id)
		elif _gives(id, "LUMINATION"):
			want = dark and not s.sleeping and frac > 0.25
		elif _gives(id, "NIGHT_VISION"):
			want = dark and not s.sleeping and frac > 0.2
		elif _gives(id, "CLIMATE_CONTROL") or id == "bio_heatsink":
			# (on when it's uncomfortably hot or cold: feels_like is worked out without it)
			var fl2: float = float(s.get_meta("feels_raw", s.feels_like))
			want = frac > 0.1 and (fl2 < 12.0 or fl2 > 26.0) if id != "bio_heatsink" else frac > 0.1 and fl2 > 26.0
		elif id in Content.as_array(cfg().get("always_on", [])):
			want = frac > 0.05 or react_cost(id) <= 0.0
		else:
			continue   # (left as they are: the player's to switch)
		if want != bool(b.get("on", false)):
			set_on(s, id, want, true)


static func _gives(id: String, value: String) -> bool:
	for e in Content.as_array(data(id).get("bio_enchantments", [])) + Content.as_array(data(id).get("enchantments", [])):
		var ed: Dictionary = Content.enchantments.get(e, {}) if typeof(e) == TYPE_STRING else (e if typeof(e) == TYPE_DICTIONARY else {})
		for v in Content.as_array(ed.get("values", [])):
			if typeof(v) == TYPE_DICTIONARY and str(v.get("value", "")) == value:
				return true
	return false


## Is the bionic weapon better than what they'd hold otherwise? A bionic
## gun when they have no gun with ammo (and the power for a few shots);
## blades when nothing in their pack hits harder (and no gun to shoot).
static func _weapon_better(s, id: String) -> bool:
	var real_gun := false
	var best := 0.0
	for it in s.inventory + load("res://scripts/game/holsters.gd").contents(s):
		if s.is_real_gun(str(it.id)) and s.gun_has_ammo(it):
			real_gun = true
		var o: Dictionary = Content.item(str(it.id))
		best = maxf(best, Content.num(o.get("bashing", 0)) + Content.num(o.get("cutting", 0)) * 1.2)
	if real_gun:
		return false
	if has_flag(id, "BIONIC_GUN"):
		return s.bio_power >= act_cost(id) * 3.0
	var fi: Dictionary = Content.item(str(data(id).get("fake_item", "")))
	return Content.num(fi.get("bashing", 0)) + Content.num(fi.get("cutting", 0)) * 1.2 > best


# ------------------------------------------------------------- the sheet

## One line on what it does here (the sheet): the numbers it changes.
static func effect_text(id: String) -> String:
	var d := data(id)
	var parts: PackedStringArray = []
	var nw := not_working(id)
	if nw != "":
		return Lang.t("does nothing here yet: %s") % Lang.t(nw)
	var cfg_txt = cfg().get("effects", {}).get(id, null)
	if cfg_txt != null:
		parts.append(Lang.t(str(cfg_txt)))
	for sb in Content.as_array(d.get("stat_bonus", [])):
		if typeof(sb) == TYPE_ARRAY and sb.size() >= 2:
			parts.append("%s %+d" % [{"STR": Lang.t("Strength"), "DEX": Lang.t("Dexterity"), "INT": Lang.t("Intelligence"), "PER": Lang.t("Perception")}.get(str(sb[0]), str(sb[0])), int(sb[1])])
	var prot := 0.0
	for k in ["bash", "cut", "bullet"]:
		for e in Content.as_array(d.get(k + "_protec", [])):
			if typeof(e) == TYPE_ARRAY and e.size() >= 2:
				prot = maxf(prot, float(e[1]))
	if prot > 0.0:
		parts.append(Lang.t("armour %d") % int(prot))
	if d.has("capacity"):
		parts.append(Lang.t("holds %d kJ of power") % int(_energy(d.capacity) / 1000.0))
	for e in Content.as_array(d.get("bio_enchantments", [])) + Content.as_array(d.get("enchantments", [])):
		var ed: Dictionary = Content.enchantments.get(e, {}) if typeof(e) == TYPE_STRING else (e if typeof(e) == TYPE_DICTIONARY else {})
		parts.append_array(Enchant.describe(ed))
	if power_source(id) and not (cfg_txt != null and (d.has("remote_fuel_draw") or not burner(id).is_empty())):
		var fo: Array = Content.as_array(d.get("fuel_options", []))
		parts.append(Lang.t("makes power from %s") % ", ".join(fo.map(func(f): return Lang.t(str(f)) if str(f) in ["metabolism", "sunlight", "muscle"] else Content.item_name(str(f)))) if not fo.is_empty() else Lang.t("charges from the power grid"))
	var fi := str(d.get("fake_item", ""))
	if fi != "" and has_flag(id, "BIONIC_WEAPON"):
		parts.append(Lang.t("a weapon: %s") % Content.item_name(fi))
	elif fi != "" and has_flag(id, "BIONIC_GUN"):
		parts.append(Lang.t("a gun: %s a shot") % energy_text(act_cost(id)))
	elif fi != "" and not Content.item_qualities(fi).is_empty():
		parts.append(Lang.t("tools: %s") % ", ".join(Content.item_qualities(fi).keys().map(func(q): return load("res://scripts/core/requirements.gd").quality_name(q))))
	if react_cost(id) > 0.0:
		parts.append(Lang.t("uses %s W while on") % _w(react_cost(id) / react_every(id)))
	elif act_cost(id) > 0.0 and not has_flag(id, "BIONIC_GUN"):
		parts.append(Lang.t("%s a use") % energy_text(act_cost(id)))
	return "; ".join(parts) if not parts.is_empty() else Lang.t("no effect here yet")


static func _w(w: float) -> String:
	return str(int(round(w))) if w >= 10.0 else "%.1f" % w


## "25 J", "10 kJ".
static func energy_text(j: float) -> String:
	if j < 1000.0:
		return "%d J" % int(round(j))
	return ("%d kJ" % int(round(j / 1000.0))) if j >= 10000.0 else "%.1f kJ" % (j / 1000.0)
