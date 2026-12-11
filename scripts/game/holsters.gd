## Slings, holsters, sheathes, scabbards and bandoliers, after CBN:
##   - a gun with a shoulder strap (a gunmod with IS_ARMOR) can be worn. It
##     covers nothing; it encumbers the torso by its volume / 750 ml, as a
##     worn gun does in CBN.
##   - a worn item whose use_action is "holster" holds `multi` (1) items
##     between min_volume and max_volume (and under max_weight). An item fits
##     if it has one of the holster's flags (SHEATH_KNIFE, HOLSTER_PISTOL…),
##     or, failing that, if it's a gun whose skill is one of the holster's
##     skills. With neither flags nor skills, anything that fits fits.
##   - a "bandolier" holds `capacity` rounds of the ammo types it lists.
## What's in a holster or a bandolier weighs, but takes no pack space, and
## the tools in it count (a knife in its sheath still cuts). Drawing takes
## draw_cost moves.
extends RefCounted

const Units = preload("res://scripts/core/units.gd")


static func _ua(id: String) -> Dictionary:
	var ua = Content.item(id).get("use_action", null)
	var arr: Array = ua if typeof(ua) == TYPE_ARRAY else [ua]
	for a in arr:
		if typeof(a) == TYPE_DICTIONARY and str(a.get("type", "")) in ["holster", "bandolier"]:
			return a
	return {}


static func is_holster(id: String) -> bool:
	return str(_ua(id).get("type", "")) == "holster"


static func is_bandolier(id: String) -> bool:
	return str(_ua(id).get("type", "")) == "bandolier"


static func holds(it: Dictionary) -> Array:
	if not it.has("holstered"):
		it["holstered"] = []
	return it.holstered


# ---------------------------------------------------------------- slings

## A gun that can be worn: it has a shoulder strap (a mod with IS_ARMOR), or is
## made wearable itself.
static func slung(it: Dictionary) -> bool:
	if not Content.is_gun(str(it.id)):
		return false
	if Content.as_array(Content.item(it.id).get("flags", [])).has("IS_ARMOR"):
		return true
	for m in load("res://scripts/game/gunmods.gd").all_mods(it):
		if Content.as_array(Content.item(str(m)).get("flags", [])).has("IS_ARMOR"):
			return true
	return false


## CBN: a worn gun encumbers by its volume.
static func sling_enc(it: Dictionary) -> float:
	return floor(Content.item_volume_ml(it.id) / 750.0)


# ---------------------------------------------------------------- holsters

## The reason this item can't go in this holster ("" if it can).
static func why_not(holster: Dictionary, it: Dictionary) -> String:
	var a := _ua(holster.id)
	if a.is_empty():
		return Lang.t("not a holster")
	if is_same(holster, it):
		return Lang.t("cannot hold itself")
	var nm := Content.item_name(it.id)
	if str(a.type) == "bandolier":
		if not Content.as_array(a.get("ammo", [])).has(str(Content.item(it.id).get("ammo_type", ""))):
			return Lang.t("only holds %s") % _ammo_names(a)
		if room(holster) <= 0:
			return "full"
		return ""
	if holds(holster).size() >= int(a.get("multi", 1)):
		return "full"
	if it.has("holstered") and not it.holstered.is_empty():
		return Lang.t("the %s has things in it") % nm
	var vol: float = Content.item_volume_ml(it.id)
	if a.has("max_volume") and vol > Units.volume_ml(a.max_volume):
		return Lang.t("the %s is too big") % nm
	if a.has("min_volume") and vol < Units.volume_ml(a.min_volume):
		return Lang.t("the %s is too small") % nm
	if a.has("max_weight") and Content.item_weight_g(it.id) > Units.weight_g(a.max_weight):
		return Lang.t("the %s is too heavy") % nm
	var flags: Array = Content.as_array(a.get("flags", []))
	var skills: Array = Content.as_array(a.get("skills", []))
	if flags.is_empty() and skills.is_empty():
		return ""
	var ifl: Array = Content.as_array(Content.item(it.id).get("flags", []))
	for f in flags:
		if ifl.has(f):
			return ""
	if Content.is_gun(it.id) and skills.has(str(Content.item(it.id).get("skill", ""))):
		return ""
	return Lang.t("the %s does not fit in a %s") % [nm, Content.item_name(holster.id)]


static func _ammo_names(a: Dictionary) -> String:
	var out: PackedStringArray = []
	for t in Content.as_array(a.get("ammo", [])):
		out.append(Content.tr_name(Content.ammo_types.get(str(t), {}).get("name", str(t))))
	return ", ".join(out)


## A bandolier: rounds still to fit.
static func room(holster: Dictionary) -> int:
	var a := _ua(holster.id)
	var n := 0
	for x in holds(holster):
		n += int(x.n)
	return int(a.get("capacity", 0)) - n


## The holster prompt CBN gives it ("Sheath knife", "Holster").
static func prompt(holster: Dictionary) -> String:
	var a := _ua(holster.id)
	if str(a.get("type", "")) == "bandolier":
		return Lang.t("Put in the %s") % Content.item_name(holster.id)
	return str(a.get("holster_prompt", "Holster"))


## Worn holsters this item fits in.
static func fits_in(s, it: Dictionary) -> Array:
	var out: Array = []
	for w in s.worn:
		if not _ua(w.id).is_empty() and why_not(w, it) == "":
			out.append(w)
	return out


## Puts it (from their pack, or what they wield) in the holster. Returns a message.
static func put(s, holster: Dictionary, it: Dictionary) -> String:
	var why := why_not(holster, it)
	if why != "":
		return Lang.t("%s cannot: %s.") % [s.sname, why]
	var a := _ua(holster.id)
	var i: int = s.inventory.find(it)
	if i < 0:
		return ""
	var one: Dictionary = it
	if str(a.type) == "bandolier":
		var n: int = mini(int(it.n), room(holster))
		for x in holds(holster):
			if x.id == it.id:
				x.n = int(x.n) + n
				n = -n
				break
		if n > 0:
			one = it.duplicate(true)
			one.n = n
			holds(holster).append(one)
		else:
			n = -n
		if n >= int(it.n):
			s._remove_index(i)
		else:
			it.n = int(it.n) - n
		s._enc_cache = {}
		return Lang.t("%s puts %d %s in the %s.") % [s.sname, n, Content.item_name(it.id, n), Content.item_name(holster.id)]
	if int(it.n) > 1:
		one = it.duplicate(true)
		one.n = 1
		it.n = int(it.n) - 1
	else:
		s._remove_index(i)
	holds(holster).append(one)
	s._enc_cache = {}
	var msg := str(a.get("holster_msg", "You put your %s away"))
	return (msg.replace("You ", "%s " % s.sname).replace(" your ", " their ").replace(" sheath ", " sheathes ").replace(" stow ", " stows ").replace(" holster ", " holsters ")
		% Content.item_name(one.id)) + "."


## Takes it out of the holster into their hands (or pack, for rounds).
static func draw(s, holster: Dictionary, it: Dictionary, wield := true) -> String:
	var k: int = holds(holster).find(it)
	if k < 0:
		return ""
	holds(holster).remove_at(k)
	s.inventory.append(it)
	s._enc_cache = {}
	var a := _ua(holster.id)
	s.attack_cd = maxf(s.attack_cd, float(a.get("draw_cost", 100)) / 100.0)
	if wield and str(a.get("type", "")) == "holster":
		s.wield_item(s.inventory.size() - 1)
		return ""
	return Lang.t("%s takes the %s from the %s.") % [s.sname, Content.item_name(it.id, int(it.n)), Content.item_name(holster.id)]


## Everything in their holsters and bandoliers.
static func contents(s) -> Array:
	var out: Array = []
	for w in s.worn:
		if w.has("holstered"):
			out.append_array(w.holstered)
	return out


## [holster, item] for every holstered or slung thing ready to be drawn.
static func ready_weapons(s) -> Array:
	var out: Array = []
	for w in s.worn:
		if slung(w):
			out.append([null, w])
		elif is_holster(w.id):
			for x in holds(w):
				out.append([w, x])
	return out


## In a fight: draw a better weapon from a sling or holster when what's in
## hand (if anything) is worse. True if they drew.
static func draw_better(s) -> bool:
	var cur: Dictionary = s.wielded()
	var cur_score: float = _score(s, cur) if not cur.is_empty() else 0.0
	var best = null
	var best_score := cur_score
	for e in ready_weapons(s):
		var sc := _score(s, e[1])
		if sc > best_score + 0.5:
			best_score = sc
			best = e
	if best == null:
		return false
	if best[0] == null:
		# a slung gun: off the shoulder, into the hands
		s.unsling(best[1])
		s.attack_cd = maxf(s.attack_cd, 1.0)
	else:
		draw(s, best[0], best[1], true)
	return true


static func _score(s, it: Dictionary) -> float:
	if it.is_empty() or load("res://scripts/game/traits.gd").refuses_weapon(s, it.id) != "":
		return 0.0
	var o := Content.item(it.id)
	var sc := Content.num(o.get("bashing", 0)) + Content.num(o.get("cutting", 0)) * 1.1
	if s.is_real_gun(it.id) and s.gun_has_ammo(it):
		sc = 1000.0
	return sc if sc > 4.0 else 0.0
