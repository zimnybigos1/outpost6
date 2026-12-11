## Robots and turrets you set up from items (CBN place_monster: a manhack,
## a light turret, a secubot…). Switched on, the bot comes up friendly or,
## if the roll fails, hostile: CBN's rng(0, INT) + the skills (electronics +
## computer) against rng(0, 2 x difficulty). A friendly bot fights monsters
## and bandits; switched off again it's the item (and its rounds) once more.
extends RefCounted


## The item's place_monster use: {monster_id, difficulty, skills}, or {}.
static func place_info(id: String) -> Dictionary:
	var ua = Content.item(id).get("use_action", null)
	for u in (ua if typeof(ua) == TYPE_ARRAY else [ua]):
		if typeof(u) == TYPE_DICTIONARY and str(u.get("type", "")) == "place_monster" and Content.monsters.has(str(u.get("monster_id", ""))):
			return u
	return {}


static func is_bot(id: String) -> bool:
	return not place_info(id).is_empty()


## The bot's name (the monster it becomes).
static func bot_name(id: String) -> String:
	var u := place_info(id)
	return Content.tr_name(Content.monsters.get(str(u.get("monster_id", "")), {}).get("name", Content.item_name(id)))


## Chance (0..1) that it comes up friendly for this survivor.
static func friendly_chance(s, id: String) -> float:
	var u := place_info(id)
	var diff: int = int(u.get("difficulty", 0)) * 2
	if diff <= 0:
		return 1.0
	var sk := 0
	for k in Content.as_array(u.get("skills", ["electronics", "computer"])):
		sk += int(s.skill(str(k)))
	# P(rng(0, INT) + sk >= rng(0, diff)), counted out
	var ok := 0
	var tot := 0
	for a in range(0, int(s.iq) + 1):
		for b in range(0, diff + 1):
			tot += 1
			if a + sk >= b:
				ok += 1
	return float(ok) / max(1, tot)


## Switches it on at tile c: the item comes out of their pack (or off the
## ground there). Returns the monster (friendly or not), or null.
static func activate(world, s, id: String, c: Vector2i):
	var u := place_info(id)
	if u.is_empty():
		return null
	var took := false
	for i in s.inventory.size():
		if str(s.inventory[i].id) == id:
			s.inventory[i].n -= 1
			if int(s.inventory[i].n) <= 0:
				s._remove_index(i)
			took = true
			break
	if not took:
		if world.map.take(c, id, 1).is_empty():
			return null
	var at: Vector2i = c if world.map.passable_s(c) and world.actor_on(c) == false else world.map.nearest_passable(c)
	var mid: String = str(u.monster_id)
	s.practice("electronics", 15.0)
	var m
	if randf() < friendly_chance(s, id):
		m = world.spawn_ally(mid, at, id)
		Game.note("other", Lang.t("%s activates the %s. It is friendly.") % [s.sname, bot_name(id)], Color(0.6, 0.95, 0.7), at)
	else:
		m = world.spawn_monster(mid, at, false)
		Game.note("combat", Lang.t("%s activates the %s, but it turns hostile!") % [s.sname, bot_name(id)], Color(1, 0.45, 0.35), at)
	Sound.play("speech", mid, world.map.center(at), 60.0, 300)
	return m
