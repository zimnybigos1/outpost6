## Base events besides hordes (Horde rolls for every event from attention
## and picks one; these are the others):
##  - A stranger at the gate: someone with a CBN profession asks to join;
##    you let them in or turn them away. A small risk that they're hostile
##    (later steal and run) or sick (flu). Whoever is best at talking (CBN
##    speech) may get a feeling about them first.
##  - Bandits: a few hostile NPCs (NpcAi) come out of the woods after the
##    most valuable things you have, and leave with what they can carry.
##  - Wild animals spotted: a pick from CBN's GROUP_FOREST (what's about at
##    this time of day and year) comes out of the woods at the map edge,
##    wanders a while and goes back.
extends RefCounted

const Sfx = preload("res://scripts/core/sfx.gd")

const NpcAi = preload("res://scripts/game/npc_ai.gd")

const Professions = preload("res://scripts/game/professions.gd")

const Needs = preload("res://scripts/game/needs.gd")

signal joiner_arrived(data: Dictionary)

var world
var pending := {}            # the joiner waiting for an answer
var rng := RandomNumberGenerator.new()
var betrayals: Array = []    # [survivor, game time]
var bandit_time := 1e18      # when bandits seen watching will come
var bandits_active := false


func _init(w) -> void:
	world = w
	rng.randomize()


func cfg() -> Dictionary:
	return Content.balance().get("joiner", {})


func acfg() -> Dictionary:
	return Content.balance().get("wild_animals", {})


func shift(dt: float) -> void:
	if bandit_time < 1e17:
		bandit_time += dt
	for b in betrayals:
		b[1] += dt


func tick() -> void:
	for b in betrayals.duplicate():
		if Game.time >= b[1]:
			betrayals.erase(b)
			if is_instance_valid(b[0]) and b[0].alive and b[0] in world.survivors:
				world.betray(b[0])
	if bandit_time < 1e17 and Game.time >= bandit_time:
		bandit_time = 1e18
		_bandits_arrive()
	if bandits_active:
		var left: Array = world.hostiles.filter(func(h): return is_instance_valid(h) and h.alive and h.npc_kind == "bandit")
		if left.is_empty():
			bandit_gone()


## Something under way (an event at a time).
func busy() -> bool:
	return not pending.is_empty() or animals_about() or bandits_active or bandit_time < 1e17 or world.horde.active or world.horde.next_time < 1e17


func stranger_arrives() -> void:
	pending = make_joiner()
	Sfx.event("stranger")
	joiner_arrived.emit(pending)


func bcfg() -> Dictionary:
	return Content.balance().get("npcs", {})


## Bandits at once, with no warning (debug menu).
func bandits_now(with_vehicles: bool = false) -> void:
	bandit_time = 1e18
	_bandits_arrive(with_vehicles)


func bandits_coming() -> void:
	var w: Array = bcfg().get("bandit_warning_hours", [0.5, 1.0])
	bandit_time = Game.time + rng.randf_range(float(w[0]), float(w[1])) * 3600.0
	Game.note("events", tr("Someone watches the base from the treeline, then disappears."), Color(1.0, 0.75, 0.35))


## How many: more the more attention drew them, and as the weeks go by.
func bandit_count() -> int:
	var c := bcfg()
	var n: float = float(c.get("bandits_base", 2.0)) + float(c.get("bandits_per_sqrt_attention", 0.12)) * sqrt(max(0.0, world.horde.attention)) \
		+ float(c.get("bandits_per_day", 0.08)) * Game.days_since_arrival()
	n *= rng.randf_range(0.8, 1.25)
	return clampi(int(round(n)), 1, int(c.get("bandits_max", 8)))


## The bandits turn up. with_vehicles: at least one vehicle and a gang to fill
## it, however early in the game (debug menu).
func _bandits_arrive(with_vehicles: bool = false) -> void:
	var n := bandit_count()
	if with_vehicles:
		n = maxi(n, int(bcfg().get("bandit_vehicles", {}).get("min_bandits", 5)))
	var got: Array = NpcAi.spawn_bandits(world, n)
	if got.is_empty():
		return
	var vehs: Array = NpcAi.spawn_bandit_vehicles(world, got, with_vehicles)
	Game.dlog("event", "Bandits arrive: %d (%d vehicles)" % [got.size(), vehs.size()])
	bandits_active = true
	world.set_horde_active(true)   # everyone to their posts
	var how: String = (tr("%d of them") % got.size()) if Settings.debug_mode else world.hud_estimate(got.size())
	Game.alert("bandits", tr("Bandits! Armed raiders are approaching (%s).") % how + ("" if vehs.is_empty() else tr(" They are coming up the road in %s.") % (tr("a vehicle") if vehs.size() == 1 else tr("%d vehicles") % vehs.size())), Color(1.0, 0.4, 0.3))
	if Game.speed > 1:
		Game.set_speed(1)


## A bandit died or got away: once none are left, it's over.
func bandit_gone() -> void:
	if not bandits_active:
		return
	for h in world.hostiles:
		if is_instance_valid(h) and h.alive and h.npc_kind == "bandit":
			return
	bandits_active = false
	if not world.horde.active:
		world.set_horde_active(false)
	world.horde.attention *= float(bcfg().get("bandits_attention_after", 0.0))
	Game.note("events", tr("The bandits are gone."), Color(0.6, 1.0, 0.6))


## A first impression: the best talker among your survivors may notice
## something about the stranger (CBN speech, and a little intelligence).
func impression(d: Dictionary) -> String:
	var best = null
	for s in world.survivors:
		if s.alive and (best == null or s.skill("speech") + s.iq * 0.2 > best.skill("speech") + best.iq * 0.2):
			best = s
	if best == null:
		return ""
	var r := RandomNumberGenerator.new()
	r.seed = hash(str(d.get("name", "")) + best.sname)
	var p: float = clamp(0.15 + 0.12 * best.skill("speech") + 0.02 * (best.iq - 8), 0.05, 0.95)
	var notes: PackedStringArray = []
	if d.get("hostile", false) and r.randf() < p:
		notes.append(tr("their story does not add up, and they keep eyeing the supplies"))
	if d.get("sick", false) and r.randf() < p + 0.25:
		notes.append(tr("they are pale and coughing"))
	if notes.is_empty():
		return tr("%s talks with them. Nothing seems wrong.") % best.sname.get_slice(" ", 0)
	return tr("%s talks with them: %s.") % [best.sname.get_slice(" ", 0), tr(" and ").join(notes)]


func _profession_ok(p: Dictionary) -> bool:
	return int(p.get("points", 0)) <= 4 and p.has("items") and Professions.ok(p)


func make_joiner() -> Dictionary:
	var profs: Array = Content.professions.values().filter(_profession_ok)
	var p: Dictionary = profs[rng.randi() % profs.size()] if profs.size() > 0 else {}
	var male := rng.randf() < 0.5
	var given: Array = Content.names.male if male else Content.names.female
	var fam: Array = Content.names.family
	var name := "%s %s" % [given[rng.randi() % given.size()] if given.size() > 0 else "Sam", fam[rng.randi() % fam.size()] if fam.size() > 0 else "Doe"]
	var stats := {"str": rng.randi_range(6, 11), "dex": rng.randi_range(6, 11), "int": rng.randi_range(6, 11), "per": rng.randi_range(6, 11)}
	var d: Dictionary = Professions.build(p, male, rng)
	for i in 3:
		var k: String = ["fabrication", "melee", "gun", "pistol", "dodge", "firstaid", "survival", "bashing"][rng.randi() % 8]
		d.skills[k] = int(d.skills.get(k, 0)) + 1
	if d.kit.size() > 14:
		d.kit.resize(14)
	d.merge({"name": name, "male": male, "archetype": "joiner", "stats": stats,
		"hostile": rng.randf() < float(cfg().get("hostile_chance", 0.12)), "sick": rng.randf() < float(cfg().get("sick_chance", 0.15))})
	d.tasks = Professions.tasks_for(d.skills)
	return d


func answer(accept: bool) -> void:
	var d := pending
	pending = {}
	if d.is_empty():
		return
	if not accept:
		Game.note("events", tr("%s is turned away and disappears into the woods.") % d.name, Color(0.8, 0.8, 0.75))
		return
	var s = world.add_survivor(d)
	Game.dlog("survivor", "%s (%s) joins%s%s" % [d.name, d.profession, " (sick)" if d.sick else "", " (will betray)" if d.hostile else ""])
	Game.note("events", tr("%s, %s, joins the colony.") % [d.name, d.profession.to_lower()], Color(0.6, 1, 0.6))
	Sfx.event("survivor_joins")
	Sfx.speech(s)
	if d.sick:
		var fh: Array = Content.balance().get("needs", {}).get("flu_hours", [36, 72])
		Needs.add_effect(s, "o6_flu", 1, rng.randf_range(float(fh[0]), float(fh[1])))
	if d.hostile:
		var h: Array = cfg().get("betrayal_hours", [10, 36])
		betrayals.append([s, Game.time + rng.randf_range(float(h[0]), float(h[1])) * 3600.0])


## Animals from the event still about (it lasts until they've gone).
func animals_about() -> bool:
	return world.animals.any(func(m): return is_instance_valid(m) and m.alive and m.leave_at < 1e17)


## Wild animals at the edge of the map (the "wild animals spotted" event).
## Returns the animals (none if nothing came of the roll).
func animals_arrive() -> Array:
	var Spawns = load("res://scripts/game/spawns.gd")
	Spawns.now_season = world.env.season() if world.env != null else ""
	Spawns.now_hour = Game.hour_of_day()
	var groups: Array = acfg().get("groups", ["GROUP_FOREST"])
	var pick := {}
	for i in 20:
		var r: Dictionary = Spawns.pick(str(groups[rng.randi() % groups.size()]), rng)
		if str(r.id) != "" and world._animal_type(str(r.id)):
			pick = r
			break
	if pick.is_empty():
		return []
	# somewhere along an edge, away from the base
	var map = world.map
	var c := Vector2i(-1, -1)
	for i in 40:
		var side := rng.randi() % 4
		var e: Vector2i = [Vector2i(rng.randi_range(2, map.w - 3), 2), Vector2i(rng.randi_range(2, map.w - 3), map.h - 3),
			Vector2i(2, rng.randi_range(2, map.h - 3)), Vector2i(map.w - 3, rng.randi_range(2, map.h - 3))][side]
		if map.passable_s(e) and not world.base_rect.grow(12).has_point(e):
			c = e
			break
	if c.x < 0:
		return []
	var stay: Array = acfg().get("stay_hours", [4.0, 10.0])
	var leave: float = Game.time + rng.randf_range(float(stay[0]), float(stay[stay.size() - 1])) * 3600.0
	var out: Array = []
	for k in int(pick.n):
		var m = world.spawn_monster(str(pick.id), map.nearest_passable(c + Vector2i(rng.randi_range(-2, 2), rng.randi_range(-2, 2))), false)
		m.leave_at = leave
		out.append(m)
	var nm: String = Content.tr_name(Content.monsters[str(pick.id)].get("name", pick.id), out.size() > 1)
	var side_name := tr("north") if c.y <= 2 else (tr("south") if c.y >= map.h - 3 else (tr("west") if c.x <= 2 else tr("east")))
	var what: String = ("%d %s" % [out.size(), nm]) if out.size() > 1 else (tr("a %s") % nm)
	var danger: bool = out[0].is_threat() or float(Content.monsters[str(pick.id)].get("aggression", 0)) > 0.0
	Game.alert("animals", tr("Wild animals spotted: %s at the %s edge.%s") % [what, side_name, "" if danger else ""],
		Color(1.0, 0.75, 0.4) if danger else Color(0.75, 0.9, 0.6), c)
	return out
