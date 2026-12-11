## BN-style item description (the "inspect" screen) as BBCode, from CBN data.
extends RefCounted

const Supplies = preload("res://scripts/game/supplies.gd")

const Armor = preload("res://scripts/game/armor.gd")
const Medicine = preload("res://scripts/game/medicine.gd")
const Req = preload("res://scripts/core/requirements.gd")
const Disassembly = preload("res://scripts/game/disassembly.gd")
const Gunmods = preload("res://scripts/game/gunmods.gd")
const Units = preload("res://scripts/core/units.gd")

const DIM := "#9a9a90"
const HEAD := "#d9bf66"
const GOOD := "#8fd18f"

static var _used_in := {}


static func _h(t: String) -> String:
	return "\n[color=%s]--- %s ---[/color]\n" % [HEAD, t]


static func _kv(k: String, v) -> String:
	return "[color=%s]%s:[/color] %s\n" % [DIM, k, str(v)]


static func _fmt_time(s: float) -> String:
	if s >= 3600.0:
		return "%.1f h" % (s / 3600.0)
	if s >= 60.0:
		return Lang.t("%d min") % int(round(s / 60.0))
	return "%d s" % int(s)


static func text(id: String, inst: Dictionary = {}) -> String:
	var o := Content.item(id)
	if o.is_empty():
		return Lang.t("Unknown item: ") + id
	var t := "[b][font_size=18]%s[/font_size][/b]\n" % Content.item_name(id)
	var desc := Content.tr_name(o.get("description", ""))
	if desc != "":
		t += "[color=%s]%s[/color]\n" % [DIM, desc]
	t += _h(Lang.t("General"))
	t += _kv(Lang.t("Category"), Content.category_name(Content.item_category(id)))
	var vol := Content.item_volume_ml(id, 1)
	t += _kv(Lang.t("Volume"), "%.2f L" % (vol / 1000.0) if vol >= 100.0 else Lang.t("%d ml") % int(vol))
	t += _kv(Lang.t("Weight"), Lang.t("%.2f kg") % (Content.item_weight_g(id) / 1000.0) if Content.item_weight_g(id) >= 100.0 else "%d g" % int(Content.item_weight_g(id)))
	if o.has("longest_side"):
		t += _kv(Lang.t("Length"), str(o.longest_side))
	var price := Units.price_cent(o.get("price_postapoc", o.get("price", 0)))
	if price > 0.0:
		t += _kv(Lang.t("Value"), "$%.2f" % (price / 100.0))
	var mats: PackedStringArray = []
	for m in Content.as_array(o.get("material", [])):
		var mid := str(m.get("type", "")) if typeof(m) == TYPE_DICTIONARY else str(m)
		mats.append(Content.tr_name(Content.materials.get(mid, {}).get("name", mid)))
	if mats.size() > 0:
		t += _kv(Lang.t("Material"), ", ".join(mats))
	var sp := Supplies.spoils_s(id)
	if sp > 0.0:
		var keeps := Lang.t("%.1f days") % (sp / 86400.0) if sp >= 86400.0 else Lang.t("%d hours") % int(sp / 3600.0)
		t += _kv(Lang.t("Spoils in"), keeps)
		if inst.has("age"):
			var fr := Supplies.freshness({"id": id, "age": inst.age})
			var col := "#f99" if fr <= 0.0 else ("#fd8" if fr < 0.3 else "#9f9")
			t += _kv(Lang.t("Freshness"), "[color=%s]%s[/color]" % [col, "ROTTEN" if fr <= 0.0 else "%d%%" % int(fr * 100.0)])
	elif o.has("spoils_in") and str(o.get("container", "")) != "" and (Content.item(str(o.container)).get("preserves", false) or Content.item(str(o.container)).get("seals", false)):
		t += _kv(Lang.t("Spoils"), Lang.t("not while sealed"))
	if Supplies.is_liquid(id):
		if id == Supplies.DIRTY:
			t += _kv(Lang.t("Untreated"), Lang.t("boil before drinking"))
	elif Supplies.container_ml(id) > 0.0:
		t += _kv(Lang.t("Holds liquid"), "%.2f L" % (Supplies.container_ml(id) / 1000.0))
		var held := Supplies.contents(inst)
		if not held.is_empty():
			var hid := str(held.id)
			t += _kv(Lang.t("Contains"), "%s, %.2f L" % [Content.item_name(hid), Content.item_volume_ml(hid, int(held.n)) / 1000.0])
			if Supplies.spoils_s(hid) > 0.0 and held.has("age"):
				var fr2 := Supplies.freshness({"id": hid, "age": held.age})
				t += _kv(Lang.t("Freshness"), "[color=%s]%s[/color]" % ["#f99" if fr2 <= 0.0 else ("#fd8" if fr2 < 0.3 else "#9f9"), "ROTTEN" if fr2 <= 0.0 else "%d%%" % int(fr2 * 100.0)])
		else:
			t += _kv(Lang.t("Contains"), Lang.t("nothing"))
	if Content.is_charged(id):
		var n := int(inst.get("n", Content.default_charges(id)))
		t += _kv(Lang.t("Charges"), n)
	elif inst.get("n", 1) > 1:
		t += _kv(Lang.t("Count"), inst.n)
	# --- melee
	var bash := Content.num(o.get("bashing", 0))
	var cut := Content.num(o.get("cutting", 0))
	if bash + cut > 0.0 or o.has("to_hit"):
		t += _h(Lang.t("Melee"))
		var stab := Content.as_array(o.get("flags", [])).has("STAB") or Content.as_array(o.get("flags", [])).has("SPEAR")
		t += _kv(Lang.t("Bash"), int(bash))
		if cut > 0.0:
			t += _kv(Lang.t("Pierce") if stab else Lang.t("Cut"), int(cut))
		var th = o.get("to_hit", 0)
		if typeof(th) == TYPE_DICTIONARY:
			th = 0
		t += _kv(Lang.t("To-hit bonus"), "%+d" % int(Content.num(th)))
		var w: float = Content.item_weight_g(id)
		t += _kv(Lang.t("Moves per attack"), int(65 + vol / 62.5 + w / 60.0))
	# --- power
	var Power = load("res://scripts/game/power.gd")
	if Power.powered(id) or Power.is_cell(id) or Power.grid_tool(id):
		t += _h(Lang.t("Power"))
		if Power.grid_tool(id):
			t += _kv(Lang.t("Runs on"), Lang.t("the power grid"))
		elif Power.is_cell(id):
			t += _kv(Lang.t("Capacity"), Lang.t("%d kJ") % int(o.get("capacity", 0)))
			if inst.has("id"):
				t += _kv(Lang.t("Charge"), Lang.t("%d kJ") % Power.charge(inst))
		else:
			var fuel: String = Power.ammo_of(id)
			t += _kv(Lang.t("Runs on"), Lang.t("a battery: ") + ", ".join(PackedStringArray(Power.cells_for(id).map(func(x): return Content.item_name(x)))) if Power.takes_cell(id) else Content.item_name(fuel) if fuel != "battery" else Lang.t("a built-in battery"))
			if inst.has("id"):
				t += _kv(Lang.t("Charge"), Power.status(inst).strip_edges().trim_prefix("(").trim_suffix(")"))
		if Power.per_use(id) > 0:
			t += _kv(Lang.t("Per use"), Power.per_use(id))
	# --- gun
	if Content.is_gun(id):
		var gi: Dictionary = Gunmods.stats(inst) if inst.has("mods") else Content.gun_info(id)
		t += _h(Lang.t("Ranged"))
		t += _kv(Lang.t("Skill"), Content.tr_name(Content.skills.get(gi.skill, {}).get("name", gi.skill)))
		var at: Array = Gunmods.ammo_types(inst) if inst.has("id") else gi.ammo_types
		t += _kv(Lang.t("Ammo"), ", ".join(PackedStringArray(at.map(func(x): return str(x)))) if at.size() > 0 else "none")
		t += _kv(Lang.t("Capacity"), Gunmods.capacity(inst) if inst.has("id") else gi.capacity)
		if str(inst.get("mag", "")) != "":
			t += _kv(Lang.t("Magazine"), Content.item_name(inst.mag))
		var g_arg: Variant = id
		if inst.has("id"):
			g_arg = inst
		var mags: Array = Gunmods.magazines(g_arg)
		if mags.size() > 1:
			var ms: PackedStringArray = []
			for m in mags.slice(0, 8):
				ms.append("%s (%d)" % [Content.item_name(m), Gunmods.mag_capacity(m)])
			t += _kv(Lang.t("Magazines"), ", ".join(ms) + (", …" if mags.size() > 8 else ""))
		var gmodes: Array = Gunmods.modes(inst if inst.has("id") else {"id": id, "loaded": 0})
		t += _kv(Lang.t("Fire modes (%s)") % load("res://scripts/core/keybinds.gd").key("fire_mode"), ", ".join(PackedStringArray(gmodes.map(func(m): return Gunmods.mode_label(m)))))
		if inst.has("loaded"):
			t += _kv(Lang.t("Loaded"), int(inst.loaded))
		t += _kv(Lang.t("Damage bonus"), "%+d" % int(gi.damage_bonus))
		t += _kv(Lang.t("Range bonus"), "%+d" % int(gi.range_bonus))
		t += _kv(Lang.t("Dispersion"), int(gi.dispersion))
		t += _kv(Lang.t("Reload time"), "%.1f s" % gi.reload_s)
		var s_arg: Variant = id
		if inst.has("id"):
			s_arg = inst
		var sl := Gunmods.slots(s_arg)
		if not sl.is_empty():
			var slp: PackedStringArray = []
			for k in sl:
				slp.append("%s %d" % [k, sl[k]])
			t += _kv(Lang.t("Mod slots"), ", ".join(slp))
		var fitted: Array = Gunmods.all_mods(inst) if inst.has("id") else Gunmods.built_in(id)
		if not fitted.is_empty():
			t += _kv(Lang.t("Mods"), ", ".join(PackedStringArray(fitted.map(func(m): return Content.item_name(m)))))
	if Gunmods.is_mod(id) or not Gunmods.mod(id).is_empty():
		o = Gunmods.mod(id)
		t += _h(Lang.t("Gun mod"))
		t += _kv(Lang.t("Slot"), str(o.get("location", "?")))
		var fx := Gunmods.effect_text(id)
		if fx != "":
			t += _kv(Lang.t("Effect"), fx)
		if not Gunmods.is_mod(id):
			t += _kv(Lang.t("Note"), Lang.t("cannot be fitted yet"))
	if str(o.get("type", "")) == "AMMO":
		var ai: Dictionary = Content.ammo_info(id)
		t += _h(Lang.t("Ammunition"))
		t += _kv(Lang.t("Damage"), "%d %s" % [int(ai.damage), ai.type])
		t += _kv(Lang.t("Armor-pierce"), int(ai.ap))
		t += _kv(Lang.t("Range"), int(ai.range))
		t += _kv(Lang.t("Dispersion"), int(ai.dispersion))
		t += _kv(Lang.t("Recoil"), int(ai.recoil))
	# --- armor
	if Armor.is_armor(id):
		t += _h(Lang.t("Protection"))
		for p in Armor.portions(id):
			var parts: PackedStringArray = []
			for pt in p.parts:
				parts.append(str(pt).replace("_l", " L").replace("_r", " R").capitalize())
			t += _kv(", ".join(parts), Lang.t("coverage %d%%, encumbrance %d%s") % [int(p.coverage), int(p.enc), (Lang.t(" (%d full)") % int(p.max_enc)) if p.max_enc > p.enc else ""])
		t += _kv(Lang.t("Resistance"), Lang.t("bash %.1f · cut %.1f · bullet %.1f · acid %.1f · fire %.1f") % [Armor.resist(id, "bash"), Armor.resist(id, "cut"), Armor.resist(id, "bullet"), Armor.resist(id, "acid"), Armor.resist(id, "fire")])
		t += _kv(Lang.t("Warmth"), int(Content.num(o.get("warmth", 0))))
		t += _kv(Lang.t("Layer"), [Lang.t("Skintight"), Lang.t("Normal"), Lang.t("Waist / belted"), Lang.t("Outer")][clampi(Armor.layer(id), 0, 3)])
		if o.has("storage"):
			t += _kv(Lang.t("Storage"), "%.2f L" % (Units.volume_ml(o.storage) / 1000.0))
	# --- comestible
	if str(o.get("type", "")) == "COMESTIBLE":
		t += _h(Lang.t("Consumable"))
		t += _kv(Lang.t("Type"), str(o.get("comestible_type", "")).capitalize())
		if Content.num(o.get("calories", 0)) > 0.0:
			t += _kv(Lang.t("Calories"), int(Content.num(o.calories)))
		if Content.num(o.get("quench", 0)) != 0.0:
			t += _kv(Lang.t("Quench"), int(Content.num(o.quench)))
		if o.has("fun"):
			t += _kv(Lang.t("Enjoyability"), "%+d" % int(Content.num(o.fun)))
		if o.has("stim"):
			t += _kv(Lang.t("Stimulant"), "%+d" % int(Content.num(o.stim)))
		if o.has("healthy"):
			t += _kv(Lang.t("Healthiness"), "%+d" % int(Content.num(o.healthy)))
		var vits: PackedStringArray = []
		for v in Content.as_array(o.get("vitamins", [])):
			if typeof(v) == TYPE_ARRAY and v.size() >= 2 and Content.num(v[1]) > 0.0:
				vits.append("%s %d%%" % [Content.tr_name(Content.vitamins.get(str(v[0]), {}).get("name", v[0])), int(Content.num(v[1]))])
		if vits.size() > 0:
			t += _kv(Lang.t("Vitamins"), ", ".join(vits))
		if o.has("addiction_type"):
			t += _kv(Lang.t("Addictive"), str(o.addiction_type))
	# --- use
	var ul := Medicine.use_label(id)
	if ul != "":
		t += _h(Lang.t("Use: ") + ul)
		var ua = o.get("use_action")
		if typeof(ua) == TYPE_DICTIONARY:
			match str(ua.get("type", "")):
				"heal":
					for k in [["bandages_power", Lang.t("Bandaging")], ["disinfectant_power", Lang.t("Disinfecting")], ["bleed", Lang.t("Stops bleeding")], ["bite", Lang.t("Cleans bites")], ["infect", Lang.t("Fights infection")]]:
						if Content.num(ua.get(k[0], 0)) > 0.0:
							t += _kv(k[1], ("%d%%" % int(Content.num(ua[k[0]]) * 100.0)) if Content.num(ua[k[0]]) <= 1.0 else str(int(Content.num(ua[k[0]]))))
				"consume_drug":
					var effs: PackedStringArray = []
					for e in Content.as_array(ua.get("effects", [])):
						if typeof(e) == TYPE_DICTIONARY:
							effs.append(Content.effect_name(str(e.get("id", "")), 1))
					if effs.size() > 0:
						t += _kv(Lang.t("Effects"), ", ".join(effs))
					if ua.has("tools_needed"):
						var tn: PackedStringArray = []
						for k in ua.tools_needed:
							if str(k) != "apparatus":
								tn.append(Content.item_name(str(k)))
						if tn.size() > 0:
							t += _kv(Lang.t("Needs"), ", ".join(tn))
					if ua.get("charges_needed", {}).has("fire"):
						t += _kv(Lang.t("Needs"), Lang.t("a lighter or matches"))
				"unpack":
					t += _kv(Lang.t("Action"), Lang.t("Unpack"))
		elif typeof(ua) == TYPE_STRING:
			t += _kv(Lang.t("Action"), str(ua).capitalize())
	# --- tool qualities
	var q: Dictionary = Content.item_qualities(id)
	if q.size() > 0:
		t += _h(Lang.t("Tool qualities"))
		for k in q:
			t += Lang.t("Has level [color=%s]%d %s[/color] quality.\n") % [GOOD, q[k], Req.quality_name(k)]
	# --- book
	if str(o.get("type", "")) == "BOOK":
		t += _h(Lang.t("Book"))
		if o.has("skill"):
			t += _kv(Lang.t("Skill"), Lang.t("%s (to level %d, needs %d)") % [Content.tr_name(Content.skills.get(str(o.skill), {}).get("name", o.skill)), int(o.get("max_level", 0)), int(o.get("required_level", 0))])
		if o.has("time"):
			t += _kv(Lang.t("Reading time"), str(o.time))
	# --- crafting
	var used := used_in(id)
	var makes := made_by(id)
	if used.size() > 0 or makes.size() > 0 or Disassembly.can(id):
		t += _h(Lang.t("Crafting"))
		if makes.size() > 0:
			t += _kv(Lang.t("Made by"), Lang.n("%d recipe", "%d recipes", makes.size()) % [makes.size()])
		if used.size() > 0:
			var names: PackedStringArray = []
			for rid in used.slice(0, 12):
				names.append(Content.item_name(str(Content.recipes[rid].get("result", rid))))
			t += _kv(Lang.t("Component of"), ", ".join(names) + (Lang.t(" and %d more") % (used.size() - 12) if used.size() > 12 else ""))
		if Disassembly.can(id):
			if Disassembly.is_salvage(id):
				t += _kv(Lang.t("Cuts up into"), Disassembly.results_text(id) + Lang.t(" (at most)"))
				t += _kv(Lang.t("Cutting up needs"), Disassembly.needs_text(id))
			else:
				t += _kv(Lang.t("Disassembles into"), Disassembly.results_text(id))
				t += _kv(Lang.t("Disassembly needs"), Disassembly.needs_text(id))
	var flags: Array = Content.as_array(o.get("flags", []))
	if Settings.debug_mode:
		if flags.size() > 0:
			t += Lang.t("\n[color=%s]Flags: %s[/color]\n") % [DIM, ", ".join(PackedStringArray(flags.map(func(f): return str(f))))]
		t += Lang.t("\n[color=%s]id: %s[/color]") % [DIM, id]
		var src: String = Content.source_text("item", id)
		if src != "":
			t += Lang.t("\n[color=%s]from: %s[/color]") % [DIM, src]
	return t


## Recipe ids that use this item as a component.
static func used_in(id: String) -> Array:
	if _used_in.is_empty():
		_build_index()
	return _used_in.get(id, [])


static func made_by(id: String) -> Array:
	if _used_in.is_empty():
		_build_index()
	return _used_in.get("=>" + id, [])


static func _build_index() -> void:
	_used_in["__built"] = []
	for rid in Content.recipes:
		var r: Dictionary = Content.recipes[rid]
		if r.get("never_learn", false):
			continue
		var res := "=>" + str(r.get("result", ""))
		if not _used_in.has(res):
			_used_in[res] = []
		_used_in[res].append(rid)
		var req := Req.resolve(r)
		var seen := {}
		for g in req.components:
			for a in g:
				var k := str(a[0])
				if seen.has(k):
					continue
				seen[k] = true
				if not _used_in.has(k):
					_used_in[k] = []
				_used_in[k].append(rid)
