## Which sound everything makes, by CBN's soundpack ids.
##
## Everything in Outpost 6 that makes a noise asks for a CBN sound_effect
## id and variant here (the ids CBN's own code plays; see
## docs/en/mod/json/reference/soundpacks.md in CBN), so any CBN soundpack
## works: what the pack has plays, what it doesn't stays silent. The game's
## own events with nothing like them in CBN use the id "outpost6" (variants
## listed in the README), for packs that want to add them.
##
## The choices follow CBN's sounds.cpp: melee swing and hit variants by the
## weapon's skill and volume, guns by weapon id (fire_gun_distant when far
## off, weapon_fire_suppressed with a suppressor), bullet hits by what's hit,
## footsteps by vehicle part, water, bare feet and terrain group.
extends RefCounted

const FAR_TILES := 18.0   # (CBN: heard under 100 dB: fire_gun_distant)

const GRASS := ["t_golf_hole", "t_grass", "t_grass_dead", "t_grass_golf", "t_grass_long", "t_grass_tall", "t_grass_white",
	"t_moss", "t_moss_underground", "t_shrub", "t_shrub_blackberry", "t_shrub_blackberry_harvested", "t_shrub_blueberry",
	"t_shrub_blueberry_harvested", "t_shrub_grape", "t_shrub_grape_harvested", "t_shrub_huckleberry", "t_shrub_huckleberry_harvested",
	"t_shrub_hydrangea", "t_shrub_hydrangea_harvested", "t_shrub_lilac", "t_shrub_lilac_harvested", "t_shrub_peanut",
	"t_shrub_peanut_harvested", "t_shrub_raspberry", "t_shrub_raspberry_harvested", "t_shrub_rose", "t_shrub_rose_harvested",
	"t_shrub_strawberry", "t_shrub_strawberry_harvested", "t_stump", "t_trunk", "t_underbrush", "t_underbrush_harvested_autumn",
	"t_underbrush_harvested_spring", "t_underbrush_harvested_summer", "t_underbrush_harvested_winter"]
const DIRT := ["t_clay", "t_claymound", "t_dirt", "t_dirtfloor", "t_dirtmound", "t_dirtmoundfloor", "t_palisade_gate_o",
	"t_railroad_rubble", "t_railroad_tie", "t_railroad_tie_d", "t_railroad_tie_d1", "t_railroad_tie_d2", "t_railroad_tie_h",
	"t_railroad_tie_v", "t_railroad_track", "t_railroad_track_d", "t_railroad_track_d1", "t_railroad_track_d2",
	"t_railroad_track_d_on_tie", "t_railroad_track_h", "t_railroad_track_h_on_tie", "t_railroad_track_on_tie",
	"t_railroad_track_v", "t_railroad_track_v_on_tie", "t_rootcellar", "t_sand", "t_sandbox", "t_sandmound"]
const METAL := ["t_bridge", "t_conveyor", "t_elevator", "t_grate", "t_guardrail_bg_dp", "t_machinery_electronic",
	"t_machinery_heavy", "t_machinery_light", "t_machinery_old", "t_metal_floor", "t_ov_smreb_cage", "t_slide"]
const WATER := ["t_sewage", "t_swater_dp", "t_swater_sh", "t_water_dp", "t_water_moving_dp", "t_water_moving_sh",
	"t_water_pool", "t_water_sh"]
const METALS := ["steel", "iron", "hardsteel", "aluminum", "copper", "budget_steel", "qt_steel", "superalloy", "lead"]


## Where the player is listening from: the survivor you control, or the
## middle of the screen.
static func listener() -> Vector2:
	var w = Game.world
	if Game.controlled != null and is_instance_valid(Game.controlled) and Game.controlled.get("world") == w:
		return Game.controlled.position
	if w != null and w.get("camera") != null:
		return w.camera.get_screen_center_position()
	return Vector2.ZERO


static func far(pos: Vector2) -> bool:
	var w = Game.world
	if w == null or w.map == null:
		return false
	return pos.distance_to(listener()) > FAR_TILES * float(w.map.T)


# ------------------------------------------------------------- combat

## CBN generate_melee_sound: the swing by the weapon's skill and size
## (returns the variant for the hit), the hit on flesh or (a robot, a
## steel-plated zombie) metal. A pack with sounds for that very weapon (a
## chainsaw's "chainsaw_on") gets those.
static func melee_swing(s, o: Dictionary, bash: float, cut: float) -> String:
	var wid := str(o.get("id", ""))
	var variant := melee_variant(o, bash, cut)
	Sound.play("melee_swing", wid if wid != "" and Sound.has_variant("melee_swing", wid) else variant, s.position)
	return variant


static func melee_hit(target, o: Dictionary, variant: String) -> void:
	var wid := str(o.get("id", ""))
	var id := "melee_hit_metal" if _metal_target(target) else "melee_hit_flesh"
	Sound.play(id, wid if wid != "" and Sound.has_variant(id, wid) else variant, target.position)


## small_bash / big_bash / small_cutting / big_cutting / default, as CBN:
## bashing up to 2 L is small; cutting and stabbing up to 1.5 L.
static func melee_variant(o: Dictionary, bash: float, cut: float) -> String:
	if o.is_empty():
		return "small_bash"   # (fists: CBN's null item bashes)
	var vol_ml: float = Content.item_volume_ml(str(o.get("id", "")))
	var legacy: float = vol_ml / 250.0
	if cut > bash:
		return "small_cutting" if legacy <= 6.0 else "big_cutting"
	if bash > 0.0:
		return "small_bash" if legacy <= 8.0 else "big_bash"
	return "default"


static func _metal_target(t) -> bool:
	if t.get("mtype") == null:
		return false
	for m in Content.as_array(t.mtype.get("material", [])):
		if str(m) in METALS:
			return true
	return false


## A shot (CBN generate_gun_sound): the weapon's own sound up close,
## fire_gun_distant far off; weapon_fire_suppressed for your own shots
## with a suppressor on; then the brass flying out.
static func gun(shooter, g: Dictionary) -> void:
	var gid := gun_variant(str(g.get("id", "")))
	var pos: Vector2 = shooter.position
	var pitch := caliber_pitch(str(g.get("ammo", "")))
	if shooter == Game.controlled and _suppressed(g):
		gid = "weapon_fire_suppressed"
	# (always the same file for a gun and its round: a soundpack can have several
	# for one variant, and a gun changing its voice shot to shot sounds wrong)
	var key := str(g.get("id", "")) + "|" + str(g.get("ammo", ""))
	if far(pos) and shooter != Game.controlled:
		Sound.play("fire_gun_distant", gid, pos, 100.0, 0, pitch, key)
	else:
		Sound.play("fire_gun", gid, pos, 100.0, 0, pitch, key)
	var ammo := str(g.get("ammo", ""))
	if ammo != "" and str(Content.item(ammo).get("casing", "")) != "":
		Sound.play("fire_gun", "brass_eject", pos, 45.0, 60)


## The soundpack's variant for a gun. A soundpack names the guns
## it has a sound for (as CBN does); one it doesn't name borrows the sound of
## a gun that fires the same ammo, else one of the same kind (pistol, rifle,
## shotgun, launcher...), rather than everything unknown sounding the same.
static var _variants := {}
static var _variants_pack := ""


static func gun_variant(gid: String) -> String:
	if _variants_pack != Sound.current:
		_variants.clear()
		_variants_pack = Sound.current
	if _variants.has(gid):
		return _variants[gid]
	var v := gid
	if not Sound.has_variant("fire_gun", gid):
		v = "default"
		var o := Content.item(gid)
		var ammo: Array = Content.as_array(o.get("ammo", []))
		var skill := str(o.get("skill", ""))
		var same_kind := ""
		for other in Content.items:
			var oo: Dictionary = Content.items[other]
			if str(oo.get("type", "")) != "GUN" or not Sound.has_variant("fire_gun", str(other)):
				continue
			var oa: Array = Content.as_array(oo.get("ammo", []))
			if not ammo.is_empty() and oa.any(func(a): return a in ammo) and str(oo.get("skill", "")) == skill:
				v = str(other)
				break
			if same_kind == "" and skill != "" and str(oo.get("skill", "")) == skill:
				same_kind = str(other)
		if v == "default" and same_kind != "":
			v = same_kind
	_variants[gid] = v
	return v


## A deeper report for a heavier round, a sharper one for a small one: the
## same sound pitched by the round's energy (its damage).
static func caliber_pitch(ammo_id: String) -> float:
	if ammo_id == "":
		return 1.0
	var dmg: float = float(Content.ammo_info(ammo_id).get("damage", 25.0))
	return clampf(1.0 + (30.0 - dmg) / 150.0, 0.78, 1.2)


static func _suppressed(g: Dictionary) -> bool:
	for m in g.get("mods", []):
		var mid := str(m.get("id", "")) if typeof(m) == TYPE_DICTIONARY else str(m)
		if Content.num(Content.item(mid).get("loudness_modifier", 0)) < -20.0:
			return true
	return false


## Where a bullet ends up (CBN do_projectile_hit; walls, glass, water).
static func bullet_hit(world, pos: Vector2, target, c) -> void:
	if target != null:
		var v := "hit_flesh"
		if target.get("mtype") != null:
			var mats: Array = Content.as_array(target.mtype.get("material", []))
			if mats.any(func(m): return str(m) in ["flesh", "hflesh", "iflesh", "veggy", "bone"]):
				v = "hit_flesh"
			elif mats.has("stone"):
				v = "hit_wall"
			elif mats.any(func(m): return str(m) in METALS):
				v = "hit_metal"
		Sound.play("bullet_hit", v, pos, 80.0, 30)
		return
	if c == null or world == null:
		return
	var map = world.map
	var tid: String = map.ter_id(c)
	if tid in WATER or map.ti(c).flags.has("LIQUID"):
		Sound.play("bullet_hit", "hit_water", pos, 80.0, 30)
	elif map.has_furn(c) and _glassy(map.fi(c)) or _glassy(map.ti(c)):
		Sound.play("bullet_hit", "hit_glass", pos, 80.0, 30)
	elif map.veh_block.has(map.idx(c)):
		Sound.play("bullet_hit", "hit_metal", pos, 80.0, 30)
	else:
		Sound.play("bullet_hit", "hit_wall", pos, 90.0, 30)


static func _glassy(info: Dictionary) -> bool:
	var id := str(info.get("id", ""))
	return id.contains("window") or id.contains("glass")


## Explosion small / default / huge, by the blast's power.
static func explosion(pos: Vector2, power: float) -> void:
	Sound.play("explosion", "small" if power < 15.0 else ("huge" if power > 80.0 else "default"), pos, 100.0, 60)


## A flashbang: the bang, and the ringing in the ears of one caught in it.
static func flashbang(pos: Vector2, deafened: bool) -> void:
	Sound.play("misc", "flashbang", pos, 100.0, 60)
	if deafened:
		Sound.play("environment", "deafness_shock", null, 100.0, 300)
		Sound.play("environment", "deafness_tone_start", null, 90.0, 300)


# ------------------------------------------------------------- moving about

## CBN do_footstep for the survivor you control: a vehicle part's own
## sound, water, bare feet, the terrain's own sound, then grass, dirt,
## metal or tarmac.
static func footstep(a, vol: float = 45.0) -> void:
	var world = a.world
	var map = world.map
	var c: Vector2i = a.cell()
	var tid: String = map.ter_id(c)
	var v := ""
	var vh = world.vehicle_at(c) if world.has_method("vehicle_at") else null
	if vh != null:
		var m = vh.mount_at_cell(c)
		var p = vh.top_part(m) if m != null else null
		if p != null:
			var pid := str(p.id)
			if Sound.has_variant("plmove", pid):
				v = pid
			elif Content.vehicle_parts.has(pid) and Content.as_array(Content.vehicle_parts[pid].get("flags", [])).has("AISLE"):
				v = "walk_tarmac"
			else:
				v = "clear_obstacle"
	if v == "" and (tid in WATER or map.ti(c).flags.has("SWIMMABLE")):
		v = "walk_water"
	if v == "" and a.has_method("barefoot") and a.barefoot():
		v = "walk_barefoot"
	if v == "":
		if Sound.has_variant("plmove", tid):
			v = tid
		elif tid in GRASS or tid.contains("grass"):
			v = "walk_grass"
		elif tid in DIRT:
			v = "walk_dirt"
		elif tid in METAL:
			v = "walk_metal"
		elif tid == "t_chainfence":
			v = "clear_obstacle"
		else:
			v = "walk_tarmac"
	Sound.play("plmove", v, a.position, vol, 0)


## Over an obstacle (CBN do_obstacle): its own sound, water, or a generic one.
static func obstacle(pos: Vector2, what: String) -> void:
	if Sound.has_variant("plmove", what):
		Sound.play("plmove", what, pos, 60.0, 200)
	elif what in WATER:
		Sound.play("plmove", "walk_water", pos, 60.0, 200)
	else:
		Sound.play("plmove", "clear_obstacle", pos, 60.0, 200)


# ------------------------------------------------------------- monsters

## A monster's special attack (CBN mattack: shriek, wail, howl, roar,
## rattling, spitting, the taser's hum, fungal puffs, robots' servos).
static func monster_special(m, k: String) -> void:
	var pos: Vector2 = m.position
	match k:
		"SHRIEK", "SHRIEK_STUN":
			Sound.play("shout", "shriek", pos, 100.0, 600)
		"SHRIEK_ALERT":
			Sound.play("shout", "wail", pos, 100.0, 600)
		"HOWL", "LONGHOWL":
			Sound.play("shout", "howl", pos, 100.0, 600)
		"FLESH_GOLEM", "LUNGE":
			Sound.play("shout", "roar", pos, 90.0, 600)
		"RATTLE":
			Sound.play("misc", "rattling", pos, 70.0, 600)
		"ACID", "ACID_ACCURATE", "ACID_BARF", "BOOMER", "BOOMER_GLOW":
			Sound.play("misc", "spitting", pos, 70.0, 300)
		"TAZER":
			Sound.play("humming", "electric", pos, 70.0, 300)
		"FUNGUS", "FUNGUS_BIG_BLOSSOM", "FUNGUS_HAZE", "FUNGUS_SPROUT":
			Sound.play("misc", "puff", pos, 60.0, 300)
		"TRIFFID_HEARTBEAT":
			Sound.play("misc", "heartbeat", pos, 70.0, 1000)
		"SHOCKSTORM":
			Sound.play("environment", "thunder_near", pos, 80.0, 600)
		"COPBOT":
			Sound.play("environment", "police_siren", pos, 80.0, 3000)
		"PARROT":
			Sound.play("speech", str(m.mtype.get("id", "")), pos, 70.0, 1500)
	# a robot's turret swinging round
	if k in ["SMG", "LASER", "RIFLE_TUR", "FRAG_TUR", "BMG_TUR", "SEARCHLIGHT", "gun"] and m.flags.has("ELECTRONIC"):
		Sound.play("misc", "servomotor", pos, 50.0, 800)


## Bigger monsters' death: zombie_gibbed when hacked apart (CBN: killed by
## a lot more than it had left), else zombie_death.
static func monster_death(m, overkill: float) -> void:
	var gib: bool = overkill > maxf(10.0, float(m.get("max_hp") if m.get("max_hp") != null else 40.0) * 0.5)
	if gib:
		Sound.play("mon_death", "zombie_gibbed", m.position)
		Sound.play("mon_gibbed", "zombie_gibbed", m.position)   # (CC-Sounds' id for it)
	else:
		Sound.play("mon_death", "zombie_death", m.position)


# ------------------------------------------------------------- people

## Someone talking: CBN's NPC speech (NPC_m / NPC_f, the _loud ones for
## shouting); a robot's voice for machines.
static func speech(a, loud: bool = false) -> void:
	var v := ("NPC_m" if a.get("male") else "NPC_f") + ("_loud" if loud else "")
	Sound.play("speech", v, a.position, 80.0 if loud else 60.0, 1500)


## A scream (someone in agony: CBN's scream_tortured).
static func scream(pos: Vector2) -> void:
	Sound.play("shout", "scream_tortured", pos, 100.0, 1500)


# ------------------------------------------------------------- work and things

## CBN's tool and activity sounds (tool axe / pickaxe / jackhammer /
## shovel / hammer / hacksaw / oxytorch / crowbar / boltcutters / gaspump /
## repair_kit / camera_shutter / alarm_clock / noise_emitter …).
static func tool(pos: Vector2, variant: String, vol: float = 70.0, throttle_ms: int = 900) -> void:
	Sound.play("tool", variant, pos, vol, throttle_ms)


## Everyday work with nothing like it in CBN's sounds, at a place: id
## "outpost6", variants eat, drink, plant, harvest (see the README).
static func activity(pos: Vector2, variant: String, vol: float = 60.0, throttle_ms: int = 700) -> void:
	Sound.play("outpost6", variant, pos, vol, throttle_ms)


## Lighting a fire (CBN: fire ignition).
static func ignite(pos: Vector2) -> void:
	Sound.play("fire", "ignition", pos, 70.0, 300)


## Stairs, ladders, lifts (CBN misc stairs_movement).
static func stairs(pos: Vector2) -> void:
	Sound.play("misc", "stairs_movement", pos, 60.0, 400)


## Something falling in the water (CBN environment splash).
static func splash(pos: Vector2) -> void:
	Sound.play("environment", "splash", pos, 60.0, 200)


## A tree coming down (CBN misc timber).
static func timber(pos: Vector2) -> void:
	Sound.play("misc", "timber", pos, 100.0, 500)


## Dragging something heavy along (CBN misc scraping: a grabbed vehicle
## or furniture).
static func scraping(pos: Vector2) -> void:
	Sound.play("misc", "scraping", pos, 50.0, 700)


## The game's own events, with nothing like them in CBN: id "outpost6".
## (horde_warning, horde_arrives, horde_over, event, survivor_joins,
## survivor_dies, built, crafted, research … see the README)
static func event(variant: String) -> void:
	# (an item made can come every few seconds on a long batch: kept quiet)
	Sound.play("outpost6", variant, null, 35.0 if variant == "crafted" else 100.0, 500)


# ------------------------------------------------------------- around you

## The layers CBN keeps playing under everything (sfx::do_ambient,
## do_danger_music), every 0.4 s from the world on screen:
## indoors / indoors_rain / underground, thunder in a thunderstorm, the
## danger themes by how many hostiles are about (CBN: 5, 10, 15, 20), the
## hum of the base's powered things close by.
static func soundscape(world, indoors: bool) -> void:
	if Game.world != world or world.map == null:
		return
	var st: Dictionary = world.get_meta("sfx_state") if world.has_meta("sfx_state") else {}
	world.set_meta("sfx_state", st)
	var map = world.map
	var lp := listener()
	var lc: Vector2i = map.cell_at(lp)
	var wv: String = world.env.sound_variant() if world.env != null else ""
	var raining: bool = wv in ["WEATHER_DRIZZLE", "WEATHER_RAINY", "WEATHER_THUNDER", "WEATHER_RAINSTORM", "WEATHER_LIGHTNING"]
	var under: bool = map.has_levels() and map.in_bounds(lc) and map.level_of(lc) != map.NO_Z and map.level_of(lc) < 0
	if under:
		Sound.layer("place", "environment", "underground")
	elif indoors:
		Sound.layer("place", "environment", "indoors_rain" if raining else "indoors")
	else:
		Sound.layer("place", "", "")
	# thunder now and then
	if wv in ["WEATHER_THUNDER", "WEATHER_LIGHTNING"] and not under:
		st["thunder"] = float(st.get("thunder", randf_range(4.0, 15.0))) - 0.4
		if st.thunder <= 0.0:
			st.thunder = randf_range(8.0, 30.0)
			Sound.play("environment", "thunder_near" if randf() < 0.3 else "thunder_far", null, 100.0, 2000)
	# danger
	var n := 0
	var r2: float = pow(15.0 * map.T, 2)
	for m in world.monsters:
		if m.alive and m.is_threat() and not m.friendly and m.position.distance_squared_to(lp) < r2:
			n += 1
	for h in world.get("hostiles") if world.get("hostiles") != null else []:
		if is_instance_valid(h) and h.alive and h.position.distance_squared_to(lp) < r2:
			n += 1
	var theme := ""
	if n >= 20:
		theme = "danger_extreme"
	elif n >= 15:
		theme = "danger_high"
	elif n >= 10:
		theme = "danger_medium"
	elif n >= 5:
		theme = "danger_low"
	Sound.layer("danger", theme, "default" if theme != "" else "", 100.0, true)
	# the hum of what's running on the grid nearby
	var g = world.get("grid")
	st["hum"] = float(st.get("hum", 0.0)) - 0.4
	if g != null and st.hum <= 0.0 and g.has_grid() and g.total() > 0.0:
		st.hum = 6.0
		for e in g.steadies + g.chargers:
			var p: Vector2 = map.center(e[0])
			if p.distance_to(lp) < 6.0 * map.T:
				Sound.play("humming", "electric", p, 35.0, 5000)
				break
