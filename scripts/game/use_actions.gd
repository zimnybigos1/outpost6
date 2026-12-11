## What an item does when used from the inventory, after CBN's use actions
## (beyond eating, medicine, maps, brewing and setting things up, which have
## their own code):
##   transform          switch it (a flashlight on, a lantern lit, a chainsaw
##                      started, a poncho folded): the item becomes its
##                      "target", if it has the charge (need_charges), a light
##                      (need_fire), or is worn (need_worn); the switch costs
##                      transform_charges
##   set_transform      power armour: the exoskeleton engages (worn, with a
##                      UPS that has set_charges) and every worn piece with the
##                      same flag goes with it (their set_transformed), and
##                      disengages again
##   MP3_ON, RADIO_ON   while it's on: music for whoever carries it (morale)
##   musical_instrument play it: morale for the player and those who hear it
##   PORTABLE_GAME      play a while: morale, a little charge
##   HAND_CRANK         crank its battery cell full, tiring work
##   WEATHER_TOOL       read the weather
##   RADIO_OFF/ON       a radio on (music, a little) and off
##   GEIGER, VOLTMETER, RADGLOVE   readings (the voltmeter reads the grid)
##   SOLARPACK(_OFF)    unfold a worn solar backpack; in the sun it charges
##                      the UPS and battery cells its wearer carries
##   fireweapon_off/on  light a fire weapon's blade (it burns fuel), put it out
##   UNPACK_ITEM/PACK_ITEM  unfold a poncho or blanket and fold it again
##   NOISE_EMITTER_OFF/ON   a noise emitter on (it draws the dead) and off
##   passivenoise       running tools (chainsaws) are loud while on
##   PLAY_GAME, MEDITATE    cards and board games, meditation: morale
##   manualnoise, BELL, DOG_WHISTLE   make a noise
##   COIN_FLIP, MAGIC_8_BALL, RPGDIE  for fun
## Anything switched on draws its power while it's on: the on form's
## power_draw (mW) or a charge every turns_per_charge seconds, from its own
## battery or fuel, or (USE_UPS) from a UPS the survivor carries; when it runs
## out it switches back (revert_to).
extends RefCounted

const Power = preload("res://scripts/game/power.gd")
const Needs = preload("res://scripts/game/needs.gd")


static func _uas(id: String) -> Array:
	var ua = Content.item(id).get("use_action", null)
	if ua == null:
		return []
	var arr: Array = ua if typeof(ua) == TYPE_ARRAY else [ua]
	var out: Array = []
	for a in arr:
		if typeof(a) == TYPE_STRING:
			out.append({"type": a})
		elif typeof(a) == TYPE_DICTIONARY:
			out.append(a)
	return out


static func _fmt(msg: String, id: String) -> String:
	return msg % _nice(id) if msg.contains("%s") else msg


## Its name without "(off)", "(on)", "(folded)" and the like.
static func _nice(id: String) -> String:
	var n := Content.item_name(id)
	for tail in [Lang.t(" (off)"), Lang.t(" (on)"), Lang.t(" (folded)"), Lang.t(" (unfolded)"), Lang.t(" (active)"), Lang.t(" (inactive)"), Lang.t(" (lit)"), Lang.t(" (unlit)")]:
		if n.ends_with(tail):
			return n.trim_suffix(tail)
	return n


## [label, index of the use action] for each thing this item can be used for.
static func actions(_s, it: Dictionary, worn: bool) -> Array:
	var out: Array = []
	var uas := _uas(it.id)
	for i in uas.size():
		var a: Dictionary = uas[i]
		var t := str(a.get("type", ""))
		var mt := str(a.get("menu_text", ""))
		match t:
			"transform":
				var tgt := str(a.get("target", ""))
				if not Content.items.has(tgt) or _lit_explosive(tgt):
					continue
				if a.get("need_worn", false) and not worn:
					continue
				out.append([mt if mt != "" else _switch_label(it.id, tgt), i])
			"set_transform":
				if not worn:
					continue
				out.append([mt if mt != "" else (Lang.t("Turn on") if not bool(a.get("turn_off", false)) else Lang.t("Turn off")), i])
			"musical_instrument":
				out.append([Lang.t("Play the %s") % Content.item_name(it.id), i])
			"PORTABLE_GAME":
				out.append([Lang.t("Play a game"), i])
			"HAND_CRANK":
				out.append([Lang.t("Crank to charge"), i])
			"WEATHER_TOOL":
				out.append([Lang.t("Read the weather"), i])
			"RADIO_OFF", "NOISE_EMITTER_OFF":
				if Content.items.has(_on_form(it.id)):
					out.append([Lang.t("Turn on"), i])
			"GEIGER":
				if not Content.item(it.id).has("revert_to") and Content.items.has(_on_form(it.id)):
					out.append([Lang.t("Turn on"), -2])
				out.append([Lang.t("Take a reading"), i])
			"VOLTMETER":
				out.append([Lang.t("Measure the voltage"), i])
			"RADGLOVE":
				out.append([Lang.t("Check radiation"), i])
			"SOLARPACK":
				if worn:
					out.append([Lang.t("Unfold the solar panels"), i])
			"fireweapon_off":
				out.append([Lang.t("Light"), i])
			"fireweapon_on":
				out.append([Lang.t("Put out"), i])
			"UNPACK_ITEM":
				out.append([Lang.t("Unfold"), i])
			"PACK_ITEM", "SOLARPACK_OFF":
				out.append([Lang.t("Fold"), i])
			"PLAY_GAME":
				out.append([Lang.t("Play a game"), i])
			"MEDITATE":
				out.append([Lang.t("Meditate"), i])
			"manualnoise", "BELL", "DOG_WHISTLE":
				out.append([Lang.t("Blow") if "whistle" in it.id else Lang.t("Ring") if t == "BELL" else Lang.t("Use"), i])
			"COIN_FLIP":
				out.append([Lang.t("Flip"), i])
			"MAGIC_8_BALL":
				out.append([Lang.t("Ask it a question"), i])
			"RPGDIE":
				out.append([Lang.t("Roll"), i])
	# anything running with no way back in its own actions: turn it off
	if is_running(it.id) or (Content.item(it.id).has("revert_to") and _uas(it.id).any(func(a): return str(a.get("type", "")) in ["MP3_ON", "RADIO_ON", "NOISE_EMITTER_ON", "GEIGER"])):
		if not out.any(func(x): return str(x[0]) in [Lang.t("Turn off"), Lang.t("Put out"), Lang.t("Fold")]) and not _uas(it.id).any(func(a): return str(a.get("type", "")) in ["set_transform", "set_transformed"]):
			out.append([Lang.t("Turn off"), -1])
	return out


## The "on" form of an off item: what it transforms into, or the item whose
## revert_to is this one.
static func _on_form(id: String) -> String:
	if _on_of.is_empty():
		for k in Content.items:
			var b := str(Content.items[k].get("revert_to", ""))
			if b != "" and not _on_of.has(b):
				_on_of[b] = k
	return str(_on_of.get(id, id + "_on"))

static var _on_of := {}


## "Turn on" / "Turn off" / "Light" / "Put out", or what it turns into.
static func _switch_label(id: String, tgt: String) -> String:
	if tgt.ends_with("_on") or tgt == id + "_on":
		return Lang.t("Turn on")
	if id.ends_with("_on") or id == tgt + "_on":
		return Lang.t("Turn off")
	if tgt.ends_with("_lit"):
		return Lang.t("Light")
	if id.ends_with("_lit"):
		return Lang.t("Put out")
	return Lang.t("Make it a %s") % Content.item_name(tgt)


## Use it (action index). Returns a message for the player ("" if done quietly).
static func use(s, it: Dictionary, idx: int, worn: bool) -> String:
	var uas := _uas(it.id)
	if idx == -1:
		return _switch_off(s, _single(s, it, worn))
	if idx == -2:
		return _switch_on(s, _single(s, it, worn), 1)
	if idx < 0 or idx >= uas.size():
		return ""
	var a: Dictionary = uas[idx]
	it = _single(s, it, worn)
	var nm := _nice(it.id)
	use_sound(s, it.id, a)
	match str(a.get("type", "")):
		"RADIO_OFF", "NOISE_EMITTER_OFF":
			return _switch_on(s, it, 1)
		"GEIGER":
			return Lang.t("%s's %s clicks quietly: background radiation only.") % [s.sname, nm]
		"VOLTMETER":
			var g = s.world.grid
			if g == null or not g.has_grid():
				return Lang.t("%s's %s reads nothing: no power grid here.") % [s.sname, nm]
			return Lang.t("%s's %s: the grid holds %d of %d kJ, making %d W and using %d W.") % [s.sname, nm, int(g.total()), int(g.total_capacity()), int(g.made_w), int(g.used_w)]
		"RADGLOVE":
			return Lang.t("%s's %s shows no radiation.") % [s.sname, nm]
		"SOLARPACK", "UNPACK_ITEM":
			return _switch_on(s, it, 0)
		"SOLARPACK_OFF", "PACK_ITEM", "fireweapon_on":
			return _switch_off(s, it, str(a.get("voluntary_extinguish_message", "")))
		"fireweapon_off":
			var tgt := str(a.get("target_id", ""))
			if not Content.items.has(tgt):
				return ""
			if Power.charge(it) <= 0:
				return str(a.get("lacks_fuel_message", "Out of fuel."))
			if randi() % 10 >= int(a.get("success_chance", 10)) * 2:
				return str(a.get("failure_message", "Nothing catches."))
			it["id"] = tgt
			it.erase("_drain")
			_lighting_dirty(s)
			return str(a.get("success_message", "The %s lights." % nm))
		"manualnoise", "BELL", "DOG_WHISTLE":
			var vol: float = float(a.get("noise", 40 if str(a.type) != "DOG_WHISTLE" else 8))
			s.world.noise(s.position, vol / 3.0, vol)
			return "%s: %s" % [s.sname, str(a.get("noise_message", "Clang!" if str(a.type) == "BELL" else "FWEEEET!"))]
		"COIN_FLIP":
			return Lang.t("%s flips the coin: %s.") % [s.sname, "heads" if randi() % 2 == 0 else "tails"]
		"MAGIC_8_BALL":
			var ans := [Lang.t("It is certain."), Lang.t("Ask again later."), Lang.t("Don't count on it."), Lang.t("Outlook good."), Lang.t("Very doubtful."), Lang.t("Signs point to yes."), Lang.t("My sources say no."), Lang.t("Cannot predict now.")]
			return Lang.t("%s shakes the magic 8 ball: \"%s\"") % [s.sname, ans[randi() % ans.size()]]
		"RPGDIE":
			return Lang.t("%s rolls a d20: %d.") % [s.sname, randi_range(1, 20)]
		"PLAY_GAME", "MEDITATE":
			var j = load("res://scripts/game/jobs.gd").UseItemJob.new(it, idx)
			s.give_order(j)
			return ""
		"transform":
			return _transform(s, it, a)
		"set_transform":
			return _set_transform(s, it, a)
		"musical_instrument", "PORTABLE_GAME", "HAND_CRANK":
			var j = load("res://scripts/game/jobs.gd").UseItemJob.new(it, idx)
			s.give_order(j)
			return ""
		"WEATHER_TOOL":
			var e = s.world.env
			return Lang.t("%s reads the %s: %d °C, %s%s.") % [s.sname, Content.item_name(it.id), int(round(e.temperature)), e.weather_name().to_lower(),
				(Lang.t(", snow %d cm") % int(e.snow)) if e.snow >= 1.0 else ""]
	return ""


## What using it sounds like, by CBN: a use_action's own
## noise_id / noise_variant, a radio's static, a noise emitter, a geiger
## counter's clicks, a bell, a whistle, a camera; lighting a fuse.
static func use_sound(s, id: String, a: Dictionary) -> void:
	var pos: Vector2 = s.position
	match str(a.get("type", "")):
		"manualnoise":
			Sound.play(str(a.get("noise_id", "misc")), str(a.get("noise_variant", "default")), pos, 90.0, 300)
		"RADIO_OFF":
			Sound.play("radio", "static", pos, 60.0, 500)
		"NOISE_EMITTER_OFF":
			Sound.play("tool", "noise_emitter", pos, 80.0, 500)
		"GEIGER":
			Sound.play("tool", "geiger_low", pos, 60.0, 500)
		"BELL":
			Sound.play("misc", "cow_bell" if id.contains("cow") else "bell", pos, 90.0, 300)
		"DOG_WHISTLE":
			Sound.play("misc", "whistle", pos, 60.0, 300)
		"CAMERA":
			Sound.play("tool", "camera_shutter", pos, 60.0, 300)
		"HANDCUFFS":
			Sound.play("tool", "handcuffs", pos, 60.0, 300)
		"ALARMCLOCK":
			Sound.play("tool", "alarm_clock", pos, 70.0, 300)
		"transform":
			var tgt := str(a.get("target", ""))
			if _lit_explosive(tgt):
				# a fuse (dynamite, a Molotov, a pipe bomb) or a grenade's pin
				var fuse := tgt.contains("molotov") or tgt.contains("dynamite") or tgt.contains("pipebomb") or tgt.contains("firecracker") or tgt.contains("lit")
				Sound.play("misc", "lit_fuse" if fuse else "bomb_ticking", pos, 70.0, 300)
		"fireweapon_off":
			Sound.play(str(a.get("noise_id", "misc")), str(a.get("noise_variant", "fireweapon_lit")), pos, 70.0, 300)
		"musical_instrument":
			pass   # (played while it's played: UseItemJob)
	if a.has("sound_id") and a.has("sound_variant"):
		Sound.play(str(a.sound_id), str(a.sound_variant), pos, 80.0, 300)


## One off a stack, to switch on its own (the rest stay as they are).
static func _single(s, it: Dictionary, worn: bool) -> Dictionary:
	if worn or int(it.get("n", 1)) <= 1:
		return it
	it["n"] = int(it.n) - 1
	var one: Dictionary = it.duplicate(true)
	one["n"] = 1
	s.inventory.append(one)
	return one


static func _transform(s, it: Dictionary, a: Dictionary) -> String:
	var tgt := str(a.get("target", ""))
	if not Content.items.has(tgt):
		return ""
	var need: int = int(a.get("need_charges", 0))
	if need > 0 and Power.charge(it) < need:
		return _fmt(str(a.get("need_charges_msg", "The %s needs more charge.")), it.id)
	# (switching on something that runs on its charge, with none: nothing)
	if is_running(tgt) and not is_running(it.id) and Power.powered(it.id) and Power.charge(it) <= 0 \
			and not Content.as_array(Content.item(tgt).get("flags", [])).has("USE_UPS"):
		return Lang.t("The %s has no charge.") % _nice(it.id)
	if a.get("need_fire", false) and not load("res://scripts/game/fire.gd").has_firestarter(s):
		return _fmt(str(a.get("need_fire_msg", "%s needs something to light it with." % s.sname)), it.id)
	var cost: int = int(a.get("transform_charges", 0))
	var from: String = it.id
	it["id"] = tgt
	if it.has("loaded"):
		it["loaded"] = maxi(0, Power.charge(it) - cost)
	elif Power.powered(tgt) or Power.is_cell(tgt):
		it["loaded"] = 0
		it["ammo"] = Power.ammo_of(tgt)
	it.erase("_drain")
	_lighting_dirty(s)
	return _fmt(str(a.get("msg", "")), from) if str(a.get("msg", "")) != "" else Lang.t("%s switches the %s.") % [s.sname, _nice(from)]


## Power armour: the frame engages (it needs a UPS with set_charges) and the
## worn pieces with the same flag go with it; off, they all go back.
static func _set_transform(s, it: Dictionary, a: Dictionary) -> String:
	var off: bool = bool(a.get("turn_off", false))
	var flag := str(a.get("flag", ""))
	var need: int = int(a.get("set_charges", 0))
	if not off and need > 0 and ups_charge(s) < need:
		return _fmt(str(a.get("set_charges_msg", "It needs a UPS with charge.")), it.id)
	if not off and need > 0:
		ups_draw(s, need)
	var tgt := str(a.get("target", ""))
	var from: String = it.id
	if Content.items.has(tgt):
		it["id"] = tgt
		it.erase("_drain")
	# every worn piece with the flag (or that depends on this frame) follows,
	# towards on or off as the frame goes
	var frame_flags: Array = Content.as_array(Content.item(it.id).get("flags", []))
	for w in s.worn:
		if is_same(w, it):
			continue
		var wf: Array = Content.as_array(Content.item(w.id).get("flags", []))
		for b in _uas(w.id):
			if str(b.get("type", "")) != "set_transformed" or not Content.items.has(str(b.get("target", ""))):
				continue
			if not (wf.has(flag) or frame_flags.has(str(b.get("dependencies", "")))):
				continue
			var now_on: bool = Content.item(w.id).has("revert_to")
			if now_on == off:   # (on pieces go off when it's turned off; off ones on)
				w["id"] = str(b.target)
				w.erase("_drain")
			break
	s._enc_cache = {}
	_lighting_dirty(s)
	return _fmt(str(a.get("msg", "The %s " + ("disengages." if off else "engages."))), from)


## Its on form: a radio, a noise emitter, a geiger counter, a solar
## backpack, a folded poncho. need: charge it needs.
static func _switch_on(s, it: Dictionary, need: int) -> String:
	var tgt := _on_form(it.id)
	if not Content.items.has(tgt):
		return ""
	var nm := _nice(it.id)
	if need > 0 and Power.powered(it.id) and Power.charge(it) < need:
		return Lang.t("The %s's batteries are dead.") % nm
	it["id"] = tgt
	it.erase("_drain")
	_lighting_dirty(s)
	return Lang.t("%s turns on the %s.") % [s.sname, nm] if need > 0 else Lang.t("%s unfolds the %s.") % [s.sname, nm]


## Back to its off form (revert_to).
static func _switch_off(s, it: Dictionary, msg: String = "") -> String:
	var back := str(Content.item(it.id).get("revert_to", ""))
	if back == "":
		for k in _on_of:
			if _on_of[k] == it.id:
				back = k
	if not Content.items.has(back):
		return ""
	var _nm := Content.item_name(it.id)
	it["id"] = back
	it.erase("_drain")
	_lighting_dirty(s)
	if msg != "":
		return msg
	return Lang.t("%s switches off the %s.") % [s.sname, _nice(back)]


## A transform that lights a bomb: that's what throwing does.
static func _lit_explosive(tgt: String) -> bool:
	for a in _uas(tgt):
		if str(a.get("type", "")) in ["explosion", "FIRECRACKER_ACT", "FIRECRACKER_PACK_ACT", "MOLOTOV_LIT", "GRENADE_INC_ACT", "ACIDBOMB_ACT", "countdown", "THROWABLE_EXTINGUISHER_ACT"]:
			return true
	return Content.item(tgt).has("countdown_action")


static func _lighting_dirty(s) -> void:
	if s.world != null and s.world.lighting != null:
		s.world.lighting.mark_dirty()


# ---------------------------------------------------------------- UPS

## A UPS (IS_UPS) carried: what it holds.
static func ups_charge(s) -> int:
	var n := 0
	for it in s.inventory + s.worn:
		if Content.as_array(Content.item(it.id).get("flags", [])).has("IS_UPS"):
			n += Power.charge(it)
	return n


static func ups_draw(s, n: int) -> bool:
	if ups_charge(s) < n:
		return false
	for it in s.inventory + s.worn:
		if n <= 0:
			break
		if Content.as_array(Content.item(it.id).get("flags", [])).has("IS_UPS"):
			var t: int = mini(n, Power.charge(it))
			it["loaded"] = Power.charge(it) - t
			n -= t
	return true


# ---------------------------------------------------------------- running

## Is this the "on" form of something (it has a revert_to and draws power)?
static func is_running(id: String) -> bool:
	var o := Content.item(id)
	return o.has("revert_to") and (o.has("power_draw") or o.has("turns_per_charge"))


## Every survivor's switched-on things draw their power over `secs` game
## seconds; music while it plays; what runs out switches back off.
static func tick(world, secs: float) -> void:
	for s in world.survivors:
		if not s.alive:
			continue
		for it in s.inventory + s.worn:
			if is_running(it.id):
				_draw(s, it, secs)
			for a in _uas(it.id):
				var t := str(a.get("type", ""))
				if t == "MP3_ON" or t == "RADIO_ON":
					Needs.add_morale(s, "morale_music", 5.0 if t == "MP3_ON" else 3.0, 1.0)
				elif t == "NOISE_EMITTER_ON":
					s.world.noise(s.position, 20.0, 60.0)
					Sound.play("tool", "noise_emitter", s.position, 70.0, 3000)
				elif t == "RADIO_ON" and randi() % 4 == 0:
					Sound.play("radio", "static" if randi() % 2 == 0 else "inaudible_chatter", s.position, 40.0, 4000)
				elif t == "fireweapon_on" and randi() % maxi(1, int(a.get("noise_chance", 10))) == 0:
					# a running chainsaw, a lit torch (CBN fireweapon_on: noise_id/noise_variant)
					Sound.play(str(a.get("noise_id", "misc")), str(a.get("noise_variant", "default")), s.position, 70.0, 1500)
				elif t == "passivenoise" and randi() % 100 < int(a.get("noise_chance", 10)) * 3:
					var v: float = float(a.get("noise", 60))
					s.world.noise(s.position, v / 4.0, v)
					Sound.play(str(a.get("noise_id", "misc")), str(a.get("noise_variant", "default")), s.position, 70.0, 1500)
		# a worn solar backpack, unfolded, charges what they carry in the sun
		for it in s.worn:
			var eff: float = float(Content.item(it.id).get("solar_efficiency", 0.0))
			if eff > 0.0 and Content.as_array(Content.item(it.id).get("flags", [])).has("SOLARPACK_ON"):
				_solar_charge(s, eff * 1000.0, secs)


static func _solar_charge(s, w: float, secs: float) -> void:
	var world = s.world
	if world.lighting == null or world.map.indoors(s.cell()):
		return
	var sun: float = clampf(world.lighting.daylight() / 100.0, 0.0, 1.0)
	if world.env != null and (world.env.raining() or world.env.snowing()):
		sun *= 0.3
	var kj: float = w * sun * secs / 1000.0 + float(s.get_meta("_solar", 0.0))
	var whole := int(kj)
	s.set_meta("_solar", kj - whole)
	# a UPS first, then the battery cells in their kit
	var order: Array = []
	for it in s.inventory + s.worn:
		if Content.as_array(Content.item(it.id).get("flags", [])).has("IS_UPS"):
			order.push_front(it)
		elif Power.is_cell(it.id) or Power.rechargeable(it):
			order.append(it)
	for it in order:
		if whole <= 0:
			break
		var room: int = Power.capacity(it) - Power.charge(it)
		var put: int = mini(room, whole)
		if put > 0:
			it["loaded"] = Power.charge(it) + put
			whole -= put


## How much less power electric things draw than CBN's numbers say (the
## balance's power.device_drain).
static func device_drain() -> float:
	return float(Content.balance().get("power", {}).get("device_drain", 0.05))


static func _draw(s, it: Dictionary, secs: float) -> void:
	var o := Content.item(it.id)
	var use_ := 0.0
	if o.has("power_draw"):
		use_ = float(o.power_draw) / 1000000.0 * secs
	elif o.has("turns_per_charge"):
		use_ = secs / maxf(1.0, float(o.turns_per_charge))
	# (electric things: CBN's numbers are for its one-second turns, and the
	# clock runs much faster here, so a torch on a fresh cell lasts a night,
	# not minutes. What burns fuel burns it as in CBN.)
	if Content.as_array(o.get("flags", [])).has("USE_UPS") or Power.ammo_of(it.id) in ["battery", ""]:
		use_ *= device_drain()
	var acc: float = float(it.get("_drain", 0.0)) + use_
	var whole := int(acc)
	it["_drain"] = acc - whole
	if whole <= 0:
		return
	var ok := false
	if Content.as_array(o.get("flags", [])).has("USE_UPS"):
		ok = ups_draw(s, whole)
		if not ok:
			ups_draw(s, ups_charge(s))   # (what's left goes first)
	elif Power.charge(it) >= whole:
		it["loaded"] = Power.charge(it) - whole
		ok = true
	else:
		it["loaded"] = 0
	if ok:
		return
	# out: it switches back off (CBN revert_to)
	var back := str(o.get("revert_to", ""))
	var name := _nice(it.id)
	if Content.items.has(back):
		var was: String = it.id
		it["id"] = back
		it.erase("_drain")
		# power armour: the pieces that went with the frame go back too
		for a in _uas(was):
			if str(a.get("type", "")) == "set_transform":
				_set_transform(s, it, {"turn_off": true, "flag": a.get("flag", ""), "target": back, "msg": "x"})
		_lighting_dirty(s)
	Game.note("other", Lang.t("%s's %s has run out of %s.") % [s.sname, name, "fuel" if not (Power.ammo_of(it.id) in ["battery", ""]) else "power"], Color(1, 0.8, 0.5), s.cell())


# ---------------------------------------------------------------- activities

## How long the activity of a use action takes (game seconds).
static func activity_secs(it: Dictionary, idx: int) -> float:
	var a: Dictionary = _uas(it.id)[idx] if idx < _uas(it.id).size() else {}
	match str(a.get("type", "")):
		"musical_instrument", "MEDITATE":
			return 900.0
		"PORTABLE_GAME", "PLAY_GAME":
			return 1800.0
		"HAND_CRANK":
			var Units = load("res://scripts/core/units.gd")
			var iv: float = Units.time_s(str(a.get("charge_interval", "144 s")))
			var room: int = Power.capacity(it) - Power.charge(it)
			return clampf(iv * ceil(float(room) / maxf(1.0, float(a.get("charge_amount", 2)))), iv, 3600.0)
	return 60.0


## Before it starts: a reason it can't ("" if it can).
static func activity_why_not(_s, it: Dictionary, idx: int) -> String:
	var a: Dictionary = _uas(it.id)[idx]
	match str(a.get("type", "")):
		"PORTABLE_GAME":
			if Power.charge(it) < 5:
				return Lang.t("its batteries are dead")
		"HAND_CRANK":
			if str(it.get("mag", "")) == "":
				return _fmt(str(a.get("need_battery_message", "it needs a rechargeable battery cell")), it.id).trim_suffix(".").to_lower()
			if Power.charge(it) >= Power.capacity(it):
				return Lang.t("its battery is already full")
	return ""


## When it's done: the effect.
static func activity_done(s, it: Dictionary, idx: int, secs: float) -> String:
	var a: Dictionary = _uas(it.id)[idx]
	match str(a.get("type", "")):
		"musical_instrument":
			var fun: float = float(a.get("fun_bonus", 2)) * 3.0 + float(a.get("fun", 0))
			Needs.add_morale(s, "morale_music", maxf(2.0, fun + 6.0), 2.0)
			var heard := 0
			for o in s.world.survivors:
				if o != s and o.alive and o.position.distance_to(s.position) < s.T() * float(a.get("volume", 12)):
					Needs.add_morale(o, "morale_music", maxf(1.0, fun), 2.0)
					heard += 1
			s.world.noise(s.position, float(a.get("volume", 12)), float(a.get("volume", 12)))
			var descs: Array = a.get("player_descriptions", [])
			var line: String = str(descs[randi() % descs.size()]).replace("You play", "%s plays" % s.sname).replace("your", "their") if not descs.is_empty() else Lang.t("%s plays the %s.") % [s.sname, Content.item_name(it.id)]
			return line + (Lang.n(" %d listens.", " %d listen.", heard) % [heard] if heard > 0 else "")
		"PLAY_GAME":
			var with := 0
			for o in s.world.survivors:
				if o != s and o.alive and not o.sleeping and o.position.distance_to(s.position) < s.T() * 3.0:
					Needs.add_morale(o, "morale_game", 6.0, 2.0)
					with += 1
			Needs.add_morale(s, "morale_game", 6.0 + 2.0 * mini(with, 3), 2.0)
			return Lang.t("%s plays %s%s.") % [s.sname, Content.item_name(it.id), (Lang.n(" with %d other", " with %d others", with) % [with]) if with > 0 else Lang.t(" alone")]
		"MEDITATE":
			Needs.add_morale(s, "morale_game", 8.0 if load("res://scripts/game/traits.gd").has(s, "SPIRITUAL") else 4.0, 3.0)
			return Lang.t("%s meditates for a while and feels calmer.") % s.sname
		"PORTABLE_GAME":
			it["loaded"] = maxi(0, Power.charge(it) - int(secs / 60.0 / 6.0))
			Needs.add_morale(s, "morale_game", 8.0, 2.0)
			return Lang.t("%s plays a game on the %s for a while.") % [s.sname, Content.item_name(it.id)]
		"HAND_CRANK":
			var Units = load("res://scripts/core/units.gd")
			var iv: float = Units.time_s(str(a.get("charge_interval", "144 s")))
			var n: int = int(secs / iv)
			var put: int = mini(n * int(a.get("charge_amount", 2)), Power.capacity(it) - Power.charge(it))
			it["loaded"] = Power.charge(it) + put
			s.fatigue += float(a.get("fatigue_per_interval", 1)) * n
			return Lang.t("%s cranks the %s: +%d kJ (%d/%d).") % [s.sname, Content.item_name(it.id), put, Power.charge(it), Power.capacity(it)]
	return ""
