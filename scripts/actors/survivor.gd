## A survivor. AI controlled (tasks by priority, fights back, defends posts
## during attacks) unless the player takes direct twin-stick control.
extends "res://scripts/actors/actor.gd"

const Bionics = preload("res://scripts/game/bionics.gd")
const Mutations = preload("res://scripts/game/mutations.gd")
const Enchant = preload("res://scripts/game/enchant.gd")
const Keybinds = preload("res://scripts/core/keybinds.gd")
const Sfx = preload("res://scripts/core/sfx.gd")

const Power = preload("res://scripts/game/power.gd")
const UseActions = preload("res://scripts/game/use_actions.gd")
const Holsters = preload("res://scripts/game/holsters.gd")
const Traits = preload("res://scripts/game/traits.gd")
const VP = preload("res://scripts/vehicles/vehicles.gd")

const Combat = preload("res://scripts/game/combat.gd")
const Jobs = preload("res://scripts/game/jobs.gd")
const ItemGroups = preload("res://scripts/core/itemgroups.gd")
const Needs = preload("res://scripts/game/needs.gd")
const Medicine = preload("res://scripts/game/medicine.gd")
const Devices = preload("res://scripts/game/devices.gd")
const Units = preload("res://scripts/core/units.gd")
const Construction = preload("res://scripts/game/construction.gd")
const Armor = preload("res://scripts/game/armor.gd")
const Supplies = preload("res://scripts/game/supplies.gd")
const Gunmods = preload("res://scripts/game/gunmods.gd")
const Throwing = preload("res://scripts/game/throwing.gd")
const TileActions = preload("res://scripts/game/tile_actions.gd")

## Combat: man posts and fight hordes.
const TASKS := ["combat", "build", "mechanic", "farm", "craft", "haul"]
const TASK_NAMES := {"combat": "Combat", "build": "Building", "mechanic": "Mechanic", "farm": "Farming", "craft": "Crafting", "haul": "Hauling"}   # tr

var sname := "Survivor"
var male := true
var archetype := ""
var profession := "Survivor"
var departing := false         # walking to the map edge to leave the base
var _kit_settled := false      # (what didn't fit of their starting kit has been put down)
var painkiller := 0.0          # dulls the "hurt" morale penalty
var description := ""
var traits: Array = []         # CBN starting traits (traits.gd), and mutations since
var bionics: Array = []        # installed CBN bionics: [{id, on}] (bionics.gd)
var bio_wield: Dictionary = {}  # the bionic weapon they hold while it's out (wield is then Bionics.BIO_WIELD)
var bio_power := 0.0           # bionic power, J
var bio_fuel := {}             # power-source bionic id -> {fuel id: units in it}
var mutated: Array = []        # mutations gained in the game (also in traits; mutations.gd)
var mut_levels := {}           # mutation line -> how far along it (mutagen taken)
var mut_active: Array = []     # active mutations switched on
var ui_order := {}             # list (bionics, mutations) -> ids in the order the player arranged them
var ench_ver := 0              # goes up when bionics or mutations change (enchant.gd's cache)
var bio_cd := {}               # bionic / mutation ability -> game time it's ready again
var appearance: Array = []     # hair, eyes, skin, facial hair (CBN cosmetic traits)
var trait_t := {}
var stat_why := {}             # what changes each stat right now (Needs._update_stats), for the tooltips
var st := 8
var dx := 8
var iq := 8
var pe := 8
var skills := {}
var list_order := -1.0   # where they go in the survivor list (kept while they're away: they come back to it)
var xp := {}
var inventory: Array = []
var worn: Array = []            # clothing (drawn as overlays; armour comes later)
var carrying: Array = []
var wield := -1
var priorities := {"combat": 0, "build": 0, "mechanic": 0, "farm": 0, "craft": 0, "haul": 0}
var job = null
var job_text := "Idle"
var job_think := 0.0
var idle_t := 0.0
var working := false
var doing := false   # busy with their hands this tick (eating, crafting, building...): the work animation
var controlled := false
var order := ""                # "", "follow", "stay"
var stay_cell := Vector2i.ZERO
var defense_cell := Vector2i(-1, -1)
var attack_cd := 0.0
var reload_t := 0.0
var aim_angle := 0.0
var aim_level := 0.0
var recoil := 0.0
var _trigger_held := false   # the shoot button was down last frame
var _click_pending := false
var _burst_left := 0         # rounds still to come in this burst
var _burst_t := 0.0
var think_t := 0.0
var target = null
var focus = null          # an enemy they were told to attack (right-click: Attack): theirs until it's down
var post_repath := 0.0
var last_progress_pos := Vector2.ZERO
var no_progress_t := 0.0
var step_sound_t := 0.0
# --- needs and health
var base_stats := {"str": 8, "dex": 8, "int": 8, "per": 8}
var stat_mods := {"str": 0, "dex": 0, "int": 0, "per": 0}
var kcal_deficit := 0.0
var thirst := 0.0
var fatigue := 0.0
var vit := {}
var effects := {}
var morale_events: Array = []
var morale := 0
var morale_parts: Array = []
var feels_like := 18.0
var schedule: Array = []
var _idle_chk := 2.0
var sleeping := false
var bed := Vector2i(-1, -1)
var death_cause := ""
var on_expedition := false
var _needs_acc := randf() * 60.0   # (spread out: not everyone's needs, the same tick)
var hostile := false
var in_vehicle = null   # riding in (Vehicle), driving if they're its driver
var dragging = null     # pulling a cart (Vehicle)
var npc_kind := ""     # "" (one of yours), "bandit", "neutral" (a stranger on a raid), "turncoat"
var npc := {}          # an NPC's own state (NpcAi)
var paused_job = null        # task waiting while a player order runs


## Nothing on the left foot (CBN: walk_barefoot).
func barefoot() -> bool:
	for w in worn:
		for po in Armor.portions(str(w.id)):
			if "foot_l" in po.parts:
				return false
	return true


func setup(w, data: Dictionary, pos: Vector2) -> void:
	world = w
	faction = "survivor"
	position = pos
	sname = data.get("name", "Survivor")
	male = data.get("male", true)
	archetype = data.get("archetype", "")
	profession = str(data.get("profession", data.get("archetype_name", "Survivor")))
	description = str(data.get("description", ""))
	var s: Dictionary = data.get("stats", {})
	st = int(s.get("str", 8))
	dx = int(s.get("dex", 8))
	iq = int(s.get("int", 8))
	pe = int(s.get("per", 8))
	base_stats = {"str": st, "dex": dx, "int": iq, "per": pe}
	Needs.init(self)
	skills = data.get("skills", {}).duplicate()
	for k in data.get("tasks", {}):
		priorities[k] = int(data.tasks[k])
	# traits: given (new game) or a few at random (people met out there)
	var trng := RandomNumberGenerator.new()
	trng.seed = hash("%s|%d|%d" % [sname, int(Game.time), Time.get_ticks_usec()])   # (not the world's rng: that stream stays as it was)
	traits = (data.traits as Array).duplicate() if data.has("traits") else Traits.random_traits(trng)
	for t in data.get("prof_traits", []):   # their profession's (CBN), always
		if not traits.has(t):
			var c: String = Traits.conflict_with(traits, t)
			if c != "":
				traits.erase(c)
			traits.append(t)
	traits = traits.filter(func(t): return Content.mutations.has(str(t)) and Traits.blacklist_reason(str(t)) == "")
	# a profession's bionics (CBN CBMs), with their power cells full
	for b in data.get("cbms", []):
		if Content.bionics.has(str(b)) and (not Bionics.installed(self, str(b)) or Bionics.has_flag(str(b), "MULTIINSTALL")):
			Bionics.install(self, str(b))
	if not bionics.is_empty():
		bio_power = Bionics.max_power(self)
	appearance = (data.appearance as Array).duplicate() if data.has("appearance") else Traits.random_appearance(trng, male)
	trait_t = {"last_raid": Game.time, "saw_fire": Game.time}
	var b: Dictionary = Content.balance()
	max_hp = (float(b.get("survivor_base_hp", 80)) + float(b.get("hp_per_str", 6)) * (st - 8)) * Traits.hp_mult(self)
	hp = max_hp
	speed = 100.0 + (dx - 8) * 2.0
	for k in data.get("kit", []):
		_add_kit(k)
	for wid in data.get("worn", []):
		if Content.items.has(str(wid)):
			worn.append(ItemGroups.make(str(wid), 1))
	# what CBN gives with a trait (glasses for the near-sighted, an inhaler…)
	for id in Traits.starting_items(traits):
		if worn.any(func(x): return x.id == id) or inventory.any(func(x): return x.id == id):
			continue
		var gi: Dictionary = ItemGroups.make(id, 1)
		if Armor.is_armor(id):
			worn.append(gi)
		else:
			inventory.append(gi)
	Armor.sort_worn(worn)
	_auto_wield()
	radius = 0.3


func _add_kit(k: Dictionary) -> void:
	var id := str(k.get("item", ""))
	if not Content.items.has(id):
		Content.warn("kit item missing: " + id)
		return
	if Supplies.is_liquid(id) and not k.has("_in"):
		# a drink in a kit comes in its own container (CBN's default one), full
		var one: Array = Supplies.in_default_container(id, 1 << 20)
		var per: int = int(one[0].liquid.n) if not one.is_empty() else 0
		if per > 0:
			var n: int = int(k.charges) if k.has("charges") else per * int(k.get("count", 1))
			# (into a container from the kit that's still empty first)
			var into: int = mini(n, Supplies.room_charges(inventory, id))
			if into > 0:
				inventory_add({"id": id, "n": into})
			for inst in Supplies.in_default_container(id, n - into):
				inventory_add(inst)
		return
	if k.has("charges"):
		inventory_add(ItemGroups.make(id, 1, int(k.charges)))
		return
	for i in int(k.get("count", 1)):
		var inst := ItemGroups.make(id, 1)
		if Content.is_gun(id) and inst.has("loaded") and k.get("loaded", false):
			ItemGroups._load_gun(inst)
		load("res://scripts/game/power.gd").init_full(inst)   # (their tools come charged, their batteries full)
		inventory_add(inst)


## Wield the best weapon carried: a gun if there is one, else the
## hardest-hitting melee item.
## Real guns (8+ damage per shot) beat any melee weapon; tool guns like the
## nailgun count as the club they are.
static func is_real_gun(id: String) -> bool:
	if not Content.is_gun(id):
		return false
	var gi: Dictionary = Content.gun_info(id)
	for t in gi.ammo_types:
		var def := str(Content.ammo_types.get(t, {}).get("default", ""))
		if def != "" and Content.ammo_info(def).damage + gi.damage_bonus >= 8.0:
			return true
	return false


func _auto_wield() -> void:
	var best := -1
	var best_score := -1.0
	for i in inventory.size():
		var o := Content.item(inventory[i].id)
		var score := Content.num(o.get("bashing", 0)) + Content.num(o.get("cutting", 0)) * 1.1
		if Traits.refuses_weapon(self, inventory[i].id) != "":
			continue   # Gun Shy, Brawler, Gun Nut
		if is_real_gun(inventory[i].id) and gun_has_ammo(inventory[i]):
			score = 1000.0   # an empty gun is just a club
		if score > best_score and score > 4.0:
			best_score = score
			best = i
	wield = best


## (people carry, aim, get selected…: redrawn every frame)
func _vis_key():
	return null


func display_id() -> String:
	if hostile or npc_kind != "":
		return "npc_male" if male else "npc_female"
	if controlled:
		return "player_male" if male else "player_female"
	return "npc_male" if male else "npc_female"


# ------------------------------------------------------------ stats/skills

func skill(id: String) -> float:
	return float(skills.get(id, 0))


## Experience needed to go from `lvl` to `lvl + 1`.
static func xp_needed(lvl: int) -> float:
	return 100.0 * pow(lvl + 1, 1.6)


## Progress towards the next level of a skill, 0..1.
func xp_progress(id: String) -> float:
	var lvl := int(skills.get(id, 0))
	if lvl >= 10:
		return 1.0
	return clamp(float(xp.get(id, 0.0)) / xp_needed(lvl), 0.0, 1.0)


## Learning speed from morale (as in BN, a good mood helps you focus):
## +25 morale learns 1.5x as fast, -25 half as fast, -40 or worse barely at all.
func learning_mult() -> float:
	var m := float(morale)
	var k: float = Content.balance().get("skills", {}).get("morale_per_double", 50.0)
	return clamp(1.0 + m / k, 0.15, 2.0)


func practice(id: String, amount: float) -> void:
	if id == "" or not Content.skills.has(id):
		return
	var lvl := int(skills.get(id, 0))
	if lvl >= 10:
		return
	var rate: float = Content.balance().get("skills", {}).get("practice_rate", 1.0)
	xp[id] = xp.get(id, 0.0) + amount * rate * (1.0 + (iq - 8) * 0.06) * learning_mult() * Traits.learn_mult(self, id)
	var need := xp_needed(lvl)
	if xp[id] >= need:
		xp[id] -= need
		skills[id] = lvl + 1
		var sk: Dictionary = Content.skills.get(id, {})
		Game.note("skills", tr("%s's %s skill rose to %d.") % [sname, Content.tr_name(sk.get("name", id)), lvl + 1], Color(0.6, 0.9, 1.0))


func dodge_level() -> float:
	return skill("dodge") + (dx - 8) / 4.0 - enc("Torso") / 10.0 + Traits.dodge_bonus(self)


func task_order() -> Array:
	var arr: Array = []
	for t in TASKS:
		if priorities.get(t, 0) > 0:
			arr.append(t)
	arr.sort_custom(func(a, b): return priorities[a] < priorities[b] or (priorities[a] == priorities[b] and TASKS.find(a) < TASKS.find(b)))
	return arr


## Construction / craft speed: each level above the requirement is 10% faster.
func work_time_factor(req_skills: Array) -> float:
	var f := Traits.craft_time_mult(self)   # far-sighted without reading glasses
	for rs in req_skills:
		if typeof(rs) == TYPE_ARRAY and rs.size() >= 2:
			f *= clamp(1.0 / (1.0 + 0.1 * (skill(str(rs[0])) - float(rs[1]))), 0.5, 1.2)
	return f


# ---------------------------------------------------------------- items

func carry_capacity_g() -> float:
	var b: Dictionary = Content.balance()
	return (float(b.get("carry_base_kg", 6)) + float(b.get("carry_per_str_kg", 4)) * st) * 1000.0 * Traits.carry_mult(self) + (Bionics.carry_bonus_g(self) if not bionics.is_empty() else 0.0)


static func _w(arr: Array) -> float:
	var g := 0.0
	for it in arr:
		g += Supplies.inst_weight_g(it)
		if it.has("holstered"):
			g += _w(it.holstered)   # what's in a holster or bandolier weighs
	return g


func carried_weight_g() -> float:
	return _w(inventory) + _w(carrying)


func capacity_left_g() -> float:
	return max(0.0, carry_capacity_g() - carried_weight_g())


## Carry volume: CBN "storage" of worn items plus a little in hands and pockets.
func volume_capacity_ml() -> float:
	var v := float(Content.balance().get("exploration", {}).get("base_volume_l", 3.0)) * 1000.0
	for it in worn:
		v += Units.volume_ml(Content.item(it.id).get("storage", 0))
	return v * Traits.volume_mult(self) + Enchant.add(self, "CARRY_STORAGE")   # Packmule, Disorganized; Internal Storage


func carried_volume_ml() -> float:
	var v := 0.0
	var w := wielded()
	var h := hands_item()
	for it in inventory + carrying:
		if is_same(it, w) or is_same(it, h):
			continue  # the wielded item is in hand (or slung, under a load in the hands), not in a pocket
		if it.get("using", false):
			continue  # picked up to use right here (a meal, a book, tools for the job): not packed away
		v += Content.item_volume_ml(it.id, it.n)
		for x in it.get("holstered", []):   # a holster packed away, with what's in it
			v += Content.item_volume_ml(x.id, int(x.n))
	return v


func carried_weight_total_g() -> float:
	return carried_weight_g() + _w(worn)


# ------------------------------------------------------------- clothing

var _enc_cache := {}
var _enc_t := -1.0


func encumbrance() -> Dictionary:
	if _enc_t != Game.time or _enc_cache.is_empty():
		_enc_cache = Armor.encumbrance(self)
		_enc_t = Game.time
	return _enc_cache


func enc(region: String) -> float:
	return Armor.region_enc(encumbrance(), region)


## Puts on a piece of clothing from the inventory.
func wear(inst: Dictionary) -> bool:
	if not Armor.is_armor(inst.id) and not Holsters.slung(inst):
		return false
	var no := Traits.refuses_wear(self, inst.id)
	if no != "":
		Game.note("other", no + ".", Color(1, 0.75, 0.5))
		return false
	var i := -1
	for k in inventory.size():
		if is_same(inventory[k], inst):
			i = k
	if i < 0:
		i = inventory.find(inst)
	if i < 0:
		return false
	var one := inst
	if inst.n > 1:
		one = inst.duplicate()
		one.n = 1
		inst.n -= 1
	else:
		_remove_index(i)
	worn.append(one)
	Armor.sort_worn(worn)
	_enc_cache.clear()
	Game.note("other", tr("%s puts on the %s.") % [sname, Content.item_name(one.id)])
	return true


func take_off(inst: Dictionary) -> void:
	var i := worn.find(inst)
	if i < 0:
		return
	worn.remove_at(i)
	inventory_add(inst)
	_enc_cache.clear()
	Game.note("other", tr("%s takes off the %s.") % [sname, Content.item_name(inst.id)])
	drop_excess()


## A gun off its sling, into their hands.
func unsling(inst: Dictionary) -> void:
	var i := worn.find(inst)
	if i < 0:
		return
	worn.remove_at(i)
	inventory.append(inst)
	_enc_cache.clear()
	wield_item(inventory.size() - 1)


## How many of an item fit by weight and volume.
func can_take(id: String, n: int) -> int:
	var w: float = max(0.001, Content.item_weight_g(id))
	var by_w := int(capacity_left_g() / w)
	var per_v: float = Content.item_volume_ml(id, 1)
	var by_v := n if per_v <= 0.0 else int((volume_capacity_ml() - carried_volume_ml()) / per_v)
	return clampi(min(by_w, by_v), 0, n)


func inventory_add(inst: Dictionary) -> void:
	if Supplies.is_liquid(str(inst.get("id", ""))) and not inst.has("liquid"):
		# liquid goes into the containers they carry; what doesn't fit goes
		# into the containers where they stand (or the nearest with room)
		var rest: int = _pack_liquid(func(): return Supplies.fill(inventory, str(inst.id), int(inst.n), float(inst.get("age", 0.0))))
		if rest > 0 and world != null:
			world.map.add_item(_drop_cell(), {"id": inst.id, "n": rest})
		return
	if not inst.has("loaded") and Content.is_gun(str(inst.get("id", ""))):
		# a gun without its gun fields (see map_data.add_item)
		var k := int(inst.n)
		inst["loaded"] = 0
		inst["ammo"] = ""
		inst.n = 1
		for i in k - 1:
			inventory_add({"id": inst.id, "n": 1, "loaded": 0, "ammo": ""})
	if not inst.has("loaded") and inst.get("holstered", []).is_empty():
		for o in inventory:
			if o.id == inst.id and not o.has("loaded") and o.get("auto_tool", false) == inst.get("auto_tool", false) and o.get("using", false) == inst.get("using", false) and o.get("holstered", []).is_empty() and str(o.get("liquid", {})) == str(inst.get("liquid", {})):
				if o.has("age") or inst.has("age"):
					o["age"] = (float(o.get("age", 0.0)) * o.n + float(inst.get("age", 0.0)) * inst.n) / max(1, o.n + inst.n)
				o.n += inst.n
				return
	inventory.append(inst)
	if wield == -1:
		_auto_wield()


## Runs a fill or drain on the pack, keeping the wielded item wielded
## (containers get split and merged).
func _pack_liquid(f: Callable):
	if wield == Bionics.BIO_WIELD:
		return f.call()   # (a bionic weapon out: not in the pack)
	var w := wielded()
	var r = f.call()
	if not w.is_empty():
		wield = -1
		for i in inventory.size():
			if is_same(inventory[i], w):
				wield = i
				break
	return r


func inventory_take(id: String, n: int) -> int:
	if Supplies.is_liquid(id):
		return int(_pack_liquid(func(): return Supplies.drain(inventory, id, n)).n)
	var got := 0
	var i := 0
	while i < inventory.size() and n > 0:
		var o: Dictionary = inventory[i]
		if o.id == id and not o.has("loaded"):
			var k: int = min(o.n, n)
			o.n -= k
			n -= k
			got += k
			if o.n <= 0:
				_remove_index(i)
				continue
		i += 1
	return got


func _remove_index(i: int) -> void:
	inventory.remove_at(i)
	if wield == i:
		wield = -1
	elif wield > i:
		wield -= 1


## Using a vehicle at tile c: take the controls, sit down, or take hold of
## a cart. Returns a message.
func vehicle_use(vh, c: Vector2i) -> String:
	var m = vh.mount_at_cell(c)
	if m == null:
		return ""
	var here: Array = vh.parts_at(m)
	var V = load("res://scripts/vehicles/vehicles.gd")
	# a cart is taken hold of; a bike or motorcycle too, unless it's the
	# seat or the handlebars you picked
	if vh.draggable() and not here.any(func(p): return V.has_flag(p.id, "CONTROLS") or V.has_flag(p.id, "SEAT")):
		if vh.dragger != null and vh.dragger != self:
			return tr("%s is already pulling it.") % vh.dragger.sname
		start_drag(vh)
		return tr("%s grabs the %s. Press %s to let go.") % [sname, vh.vname, Keybinds.key("interact")]
	# (locked doors: pry them open first; a car without locks lets anyone in)
	var Sys = load("res://scripts/vehicles/vehicle_systems.gd")
	if vh.locked and vh.parts.any(func(p): return Sys.door_locked(vh, p) and not vh.broken(p)):
		return tr("The %s is locked.") % vh.vname
	var seat := -1
	var drive := false
	for i in vh.parts.size():
		var p: Dictionary = vh.parts[i]
		if p.mount == m and V.has_flag(p.id, "SEAT") and not vh.broken(p):
			seat = i
			drive = here.any(func(o): return V.has_flag(o.id, "CONTROLS") and not vh.broken(o))
	if seat < 0:
		var fs: int = vh.free_seat(true) if vh.driver == null else -1
		if fs < 0:
			fs = vh.free_seat(false)
		if fs < 0:
			return tr("No free seat in the %s.") % vh.vname
		seat = fs
		drive = vh.driver == null and vh.parts_at(vh.parts[fs].mount).any(func(o): return V.has_flag(o.id, "CONTROLS"))
	if drive and vh.driver != null:
		drive = false
	if not vh.board(self, seat, drive):
		return tr("That seat is taken.")
	if drive:
		var why: String = vh.why_not_drivable()
		return (tr("%s takes the wheel of the %s. %s to drive (%s brakes, then reverses), %s to get out.") % [sname, vh.vname, Keybinds.move_keys(), Keybinds.key("move_down"), Keybinds.key("interact")]) if why == "" else (tr("%s takes the wheel, but the vehicle cannot move: %s.") % [sname, why])
	return tr("%s gets into the %s.") % [sname, vh.vname]


func start_drag(vh) -> void:
	if dragging != null:
		release_drag()
	dragging = vh
	vh.dragger = self


func release_drag() -> void:
	if dragging != null and is_instance_valid(dragging):
		dragging.dragger = null
	dragging = null


## Drops what no longer fits once a backpack or a coat comes off
## (volume: weight over the limit only slows them down): the bulkiest things
## first, never what's in hand. Returns what was dropped.
func drop_excess(quiet := false) -> Array:
	var dropped: Array = []
	for guard in 64:
		var over_w := 0.0
		var over_v := carried_volume_ml() - volume_capacity_ml()
		if over_w <= 0.5 and over_v <= 0.5:
			break
		var w := wielded()
		var best = null
		var best_score := 0.0
		for it in inventory:
			if is_same(it, w):
				continue
			var sc := 0.0
			if over_w > 0.5:
				sc += Content.item_weight_g(it.id) * it.n / maxf(1.0, over_w)
			if over_v > 0.5:
				sc += Content.item_volume_ml(it.id, it.n) / maxf(1.0, over_v)
			if sc > best_score:
				best_score = sc
				best = it
		if best == null:
			break
		var inst: Dictionary = best
		# only as many of a stack as it takes
		if int(inst.n) > 1:
			var per_w: float = Content.item_weight_g(inst.id)
			var per_v: float = Content.item_volume_ml(inst.id, int(inst.n)) / float(inst.n)
			var need := 1
			if over_w > 0.5 and per_w > 0.0:
				need = max(need, int(ceil(over_w / per_w)))
			if over_v > 0.5 and per_v > 0.0:
				need = max(need, int(ceil(over_v / per_v)))
			if need < int(inst.n):
				var part: Dictionary = inst.duplicate(true)
				part.n = need
				inst.n -= need
				world.map.add_items(_drop_cell(), [part])
				dropped.append(part)
				continue
		drop_item(inst)
		dropped.append(inst)
	if not dropped.is_empty() and not quiet:
		var counts := {}
		for d in dropped:
			counts[d.id] = int(counts.get(d.id, 0)) + (1 if d.has("loaded") else int(d.n))
		var names: PackedStringArray = []
		for id in counts:
			names.append(Content.item_name(id) if counts[id] <= 1 else "%d %s" % [counts[id], Content.tr_name(Content.item(id).get("name", id), true, counts[id])])
		Game.note("other", tr("%s cannot carry everything and drops: %s.") % [sname, ", ".join(names)], Color(1, 0.8, 0.5), cell())
	return dropped


## Where things put down end up: here, or the nearest floor if this tile takes no items.
func _drop_cell() -> Vector2i:
	var c := cell()
	return c if world.map.passable_s(c) else world.map.nearest_passable(c)


func drop_item(inst: Dictionary) -> void:
	var i := -1
	for k in inventory.size():
		if is_same(inventory[k], inst):
			i = k
			break
	if i < 0:
		return
	_remove_index(i)
	world.map.add_items(cell(), [inst])   # (a container with what's in it)
	if wield == -1:
		_auto_wield()


## Combat behaviour: "aggressive" goes after any enemy in sight, "defensive"
## stays put and fights what comes in range, "flee" always runs.
var stance := "defensive"
var saved_stance := ""   # (their own stance while a team Attack / Defend order holds)
const STANCES := {"defensive": "Defensive", "aggressive": "Aggressive", "flee": "Flee"}   # tr
const SIGHT_TILES := 12.0
var auto_grenade := false   # may switch to a grenade and throw it into a crowd
var throw_cd := 0.0
var forced = null   # a blueprint or designation the player said to do now
var unreach := {}   # cell index -> game time until which it's not tried again


## Can this survivor walk to `c` (or next to it)? Tiles they recently failed
## to reach are skipped for a while.
func can_reach(c: Vector2i) -> bool:
	var i: int = world.map.idx(c)
	if unreach.has(i):
		if float(unreach[i]) > Game.time:
			return false
		unreach.erase(i)
	return world.map.reachable(cell(), c)


func mark_unreach(c: Vector2i, secs: float = 600.0) -> void:
	unreach[world.map.idx(c)] = Game.time + secs


## Takes n of `id` out of the pack, with whatever has to go along (the
## containers a liquid is in, the liquid in a container). Returns the instances.
func pack_remove(id: String, n: int) -> Array:
	if Supplies.is_liquid(id):
		return _liquid_out(id, n, true)
	return remove_items(id, n)


## Liquid out of the pack: the containers holding it (to carry somewhere
## else, with all that's in them), or just the charges (to use them up).
func _liquid_out(id: String, n: int, with_containers: bool) -> Array:
	if not with_containers:
		var got: Dictionary = _pack_liquid(func(): return Supplies.drain(inventory, id, n))
		return [{"id": id, "n": int(got.n)}] if int(got.n) > 0 else []
	var out: Array = []
	var holders: Array = inventory.filter(func(o): return str(Supplies.contents(o).get("id", "")) == id)
	holders.sort_custom(func(a, b): return int(a.liquid.n) > int(b.liquid.n))
	for o in holders:
		if n <= 0:
			break
		var each: int = int(o.liquid.n)
		var k: int = mini(int(o.n), int(ceil(float(n) / each)))
		if k < int(o.n):
			var part: Dictionary = o.duplicate(true)
			part.n = k
			o.n = int(o.n) - k
			out.append(part)
		else:
			for j in inventory.size():
				if is_same(inventory[j], o):
					_remove_index(j)
					break
			out.append(o)
		n -= each * k
	return out


## Takes n of `id` out of the pack as they are (a liquid: just the charges,
## to be used; the containers stay). Returns the instances.
func remove_items(id: String, n: int) -> Array:
	if Supplies.is_liquid(id):
		return _liquid_out(id, n, false)
	var out: Array = []
	# (containers: the empty ones first; a full one comes with what's in it)
	var passes: Array = [true, false] if Supplies.container_ml(id) > 0.0 else [null]
	for want_empty in passes:
		var i: int = inventory.size() - 1
		while i >= 0 and n > 0:
			var it: Dictionary = inventory[i]
			if it.id == id and (want_empty == null or Supplies.contents(it).is_empty() == want_empty):
				if it.has("loaded") or int(it.n) <= n:
					_remove_index(i)
					out.append(it)
					n -= 1 if it.has("loaded") else int(it.n)
				else:
					var part: Dictionary = it.duplicate(true)
					part.n = n
					it.n -= n
					out.append(part)
					n = 0
			i -= 1
	return out


func drop_carrying() -> void:
	for it in carrying:
		world.map.add_item(cell(), it)
	carrying.clear()
	_hands = {}


# ------------------------------------------------------------- hands
# a hauled thing too bulky for the pack is carried in the hands,
# with the weapon slung meanwhile (it takes no pack room). It shows in their
# hands; once it's delivered or put down, the weapon is back in hand. They
# put it down to fight.

var _hands: Dictionary = {}
var _carry_n := 0


## What they carry in their hands (a hauled thing), or {}.
func hands_item() -> Dictionary:
	if _hands.is_empty():
		return _hands
	for it in carrying:
		if is_same(it, _hands):
			return _hands
	_hands = {}
	return _hands


## The bulkiest thing being hauled goes in the hands (no pack room needed).
func settle_hands() -> void:
	if carrying.is_empty() or not hands_item().is_empty() or in_vehicle != null:
		return
	var best = null
	var bv := 0.0
	for it in carrying:
		if Supplies.is_liquid(str(it.id)):
			continue
		var v: float = Content.item_volume_ml(it.id, int(it.n))
		if best == null or v > bv:
			bv = v
			best = it
	if best != null:
		_hands = best
		_ov_key = []   # (redraw what's in hand)


## Puts down what's in the hands (to fight): the job hauling it lets it go.
func free_hands() -> void:
	var h := hands_item()
	if h.is_empty():
		return
	for j in [job, paused_job]:
		if j != null and j.has_method("lost"):
			j.lost(self, h)
	var i := -1
	for k in carrying.size():
		if is_same(carrying[k], h):
			i = k
			break
	if i >= 0:
		carrying.remove_at(i)
	world.map.add_item(_drop_cell(), h)
	_hands = {}
	_ov_key = []
	Game.note("other", tr("%s puts down the %s to fight.") % [sname, Content.item_name(h.id, int(h.n))], Color(0.85, 0.85, 0.75), cell())


## How many of `id` are in the pack (not the wielded item).
func pack_count(id: String) -> int:
	if Supplies.is_liquid(id):
		return Supplies.liquid_count(inventory, id)
	var n := 0
	for k in inventory.size():
		var o: Dictionary = inventory[k]
		if o.id == id and k != wield:
			n += 1 if o.has("loaded") else int(o.get("n", 1))
	return n


func has_item(id: String) -> bool:
	if Supplies.is_liquid(id):
		return Supplies.liquid_count(inventory, id) > 0
	for o in inventory + Holsters.contents(self):
		if o.id == id:
			return true
	return false


func quality_level(q: String) -> int:
	var best := -999
	# bionic tools (an integrated toolset, a fingerpick...) and claws
	if not bionics.is_empty():
		best = int(Bionics.qualities(self).get(q, -999))
	if q == "BUTCHER" and not mutated.is_empty():
		for t in traits:
			best = maxi(best, int(Traits.data(str(t)).get("butchering_quality", -999)))
	for o in inventory + Holsters.contents(self):   # (a knife in its sheath still cuts)
		var qs := Content.item_qualities(o.id)
		if qs.has(q):
			# a powered tool does its job only with the charge for a use
			var pu: int = Power.per_use(o.id)
			if pu > 0 and Power.powered(o.id) and Power.charge(o) < pu:
				continue
			best = max(best, int(qs[q]))
	return best


## Is this tool needed by what the survivor is doing right now?
## Not to be handed over: what they hold, tools while they're on a job
## (going to it included), and tools they've just worked with and will
## want for the next one (so two farmers don't pass one shovel back and
## forth).
func needs_item_now(id: String) -> bool:
	if wield >= 0 and wield < inventory.size() and inventory[wield].id == id:
		return true
	if job != null and job.kind in ["build", "craft", "designation", "farm", "mechanic"]:
		return true
	if Game.time - tool_used_t < float(Content.balance().get("jobs", {}).get("keep_tools_seconds", 300.0)) and not sleeping:
		return true
	return false


var tool_used_t := -1e18   # Game.time a work job using tools last ended


func wielded() -> Dictionary:
	if in_vehicle != null:
		var tp = manned_turret()
		if tp != null:
			return turret_gun(tp)
	if wield == Bionics.BIO_WIELD:
		return Bionics.held(self)   # (a bionic weapon out: blades, a laser)
	if wield >= 0 and wield < inventory.size():
		return inventory[wield]
	return {}


## The turret on the seat they're in (a vehicle part), or null.
func manned_turret():
	if turret_cpu != null:
		return turret_cpu.part if turret_cpu.part in turret_cpu.veh.parts else null
	if in_vehicle == null or not is_instance_valid(in_vehicle):
		return null
	var i: int = in_vehicle.seat_part(self)
	if i < 0 or i >= in_vehicle.parts.size():
		return null
	var m: Vector2i = in_vehicle.parts[i].mount
	for p in in_vehicle.parts:
		if p.mount == m and not in_vehicle.broken(p) and VP.has_flag(p.id, "TURRET") and Content.is_gun(VP.part_item(p.id)):
			return p
	return null


## The turret's gun (kept on the part, loaded or not).
static func turret_gun(tp: Dictionary) -> Dictionary:
	if not tp.has("gun") or typeof(tp.gun) != TYPE_DICTIONARY or tp.gun.is_empty():
		tp["gun"] = load("res://scripts/core/itemgroups.gd").make(VP.part_item(tp.id), 1)
		if not tp.gun.has("loaded"):
			tp.gun["loaded"] = 0
			tp.gun["ammo"] = ""
	return tp.gun


func melee_weapon() -> Dictionary:
	return wielded()   # (a bionic weapon out - blades - is wielded too)


## Max HP from strength (as they started), traits, mutations and bionics;
## the share of it they have is kept.
func recalc_max_hp() -> void:
	var b: Dictionary = Content.balance()
	var was: float = hp / maxf(1.0, max_hp)
	max_hp = maxf(10.0, (float(b.get("survivor_base_hp", 80)) + float(b.get("hp_per_str", 6)) * (int(base_stats.get("str", st)) - 8)) * Traits.hp_mult(self) + Enchant.add(self, "MAX_HP"))
	hp = clampf(was * max_hp, minf(hp, max_hp), max_hp)


## Holding a gun (in any fire mode, melee ones too).
func has_gun() -> bool:
	var w := wielded()
	return not w.is_empty() and Gunmods.is_gun(w)


## The wielded gun's fire mode ({} without a gun).
func gun_mode() -> Dictionary:
	return Gunmods.mode(wielded()) if has_gun() else {}


## What fires now: the gun, or the underbarrel weapon its mode selects.
func active_gun() -> Dictionary:
	if not has_gun():
		return {}
	var w := wielded()
	var m := Gunmods.mode(w)
	return Gunmods.ub_inst(w, m.ub) if m.ub != "" else w


## Holding a gun set to a firing mode (not bash / bayonet).
func is_ranged() -> bool:
	return has_gun() and not gun_mode().melee


## V: the next fire mode.
func cycle_fire_mode() -> void:
	if not has_gun():
		Game.note("other", tr("Only guns have fire modes."))
		return
	var w := wielded()
	if Gunmods.modes(w).size() < 2:
		return
	var m := Gunmods.cycle_mode(w)
	_burst_left = 0
	aim_level = min(aim_level, 0.5)
	world.effects.float_text(position + Vector2(0, -T()), Gunmods.mode_label(m), Color(0.9, 0.9, 0.6))


func compatible_ammo() -> Array:
	var w := active_gun()
	if w.is_empty():
		return []
	if not w.has("_ammo_ids"):
		w["_ammo_ids"] = Content.ammo_items_for(Gunmods.ammo_types(w))
	return w._ammo_ids


## Is this gun loaded, or is there ammo for it in the pack?
func gun_has_ammo(inst: Dictionary) -> bool:
	if int(inst.get("loaded", 0)) > 0:
		return true
	var ids: Array = Content.ammo_items_for(Gunmods.ammo_types(inst))
	for o in inventory + Holsters.contents(self):
		if o.id in ids and int(o.n) > 0:
			return true
	return false


func ammo_carried() -> int:
	var n := 0
	var ids := compatible_ammo()
	for o in inventory + Holsters.contents(self):   # bandoliers too
		if o.id in ids and not o.has("loaded"):
			n += o.n
	if manned_turret() != null:
		for o in in_vehicle.cargo_items():
			if o.id in ids and not o.has("loaded"):
				n += int(o.n)
	return n


func can_shoot() -> bool:
	return is_ranged() and (int(active_gun().loaded) > 0 or ammo_carried() > 0)


## On their own: can shoot, and the team isn't told to hold fire (then
## they fight hand to hand, guns as clubs). The order is the world's, one for
## everyone there: whoever joins or comes back from a raid follows it too.
func may_shoot() -> bool:
	return not world.hold_fire and can_shoot()


var _reload_gun = null   # what the reload in progress fills


func start_reload() -> bool:
	if not has_gun() or reload_t > 0.0:
		return false
	var w := active_gun()
	var gi: Dictionary = Content.gun_info(w.id)
	if int(w.loaded) >= Gunmods.capacity(w) or ammo_carried() <= 0:
		return false
	reload_t = gi.reload_s / (1.0 + 0.05 * (dx - 8) + 0.05 * skill(gi.skill)) * (1.0 + enc("Hands") / 40.0)
	practice(gi.skill, 1.5)
	Sound.play("reload", w.id, position)
	_reload_gun = w
	return true


func _finish_reload() -> void:
	var w = _reload_gun
	_reload_gun = null
	if w == null or not _holds_gun(w):
		return
	var _gi: Dictionary = Content.gun_info(w.id)
	var space: int = Gunmods.capacity(w) - int(w.loaded)
	for aid in compatible_ammo():
		if space <= 0:
			break
		if str(w.get("ammo", "")) != "" and w.ammo != aid and int(w.loaded) > 0:
			continue
		var got := inventory_take(aid, space)
		if got < space:
			got += _bandolier_take(aid, space - got)
		if got < space and manned_turret() != null:
			got += in_vehicle.cargo_take(aid, space - got)   # the turret's ammo can come from the vehicle
		if got > 0:
			w.ammo = aid
			w.loaded = int(w.loaded) + got
			space -= got


## Loads a vehicle turret from their pack (and the vehicle's cargo)
## without sitting at it. Returns the rounds loaded.
func reload_turret(vh, tp: Dictionary) -> int:
	var g: Dictionary = turret_gun(tp)
	var space: int = Gunmods.capacity(g) - int(g.get("loaded", 0))
	var loaded := 0
	for aid in Content.ammo_items_for(Gunmods.ammo_types(g)):
		if space <= 0:
			break
		if str(g.get("ammo", "")) != "" and g.ammo != aid and int(g.get("loaded", 0)) > 0:
			continue
		var got := inventory_take(aid, space)
		if got < space:
			got += _bandolier_take(aid, space - got)
		if got < space and is_instance_valid(vh):
			got += vh.cargo_take(aid, space - got)
		if got > 0:
			g["ammo"] = aid
			g["loaded"] = int(g.get("loaded", 0)) + got
			space -= got
			loaded += got
	return loaded


## Has ammo in their pack for this turret (and it isn't full).
func can_reload_turret(tp: Dictionary) -> bool:
	var g: Dictionary = turret_gun(tp)
	if int(g.get("loaded", 0)) >= Gunmods.capacity(g):
		return false
	for aid in Content.ammo_items_for(Gunmods.ammo_types(g)):
		if str(g.get("ammo", "")) != "" and g.ammo != aid and int(g.get("loaded", 0)) > 0:
			continue
		if has_item(aid):
			return true
	return false


## Rounds from a worn bandolier (CBN: reloading draws from it).
func _bandolier_take(aid: String, n: int) -> int:
	var got := 0
	for w in worn:
		if got >= n or not Holsters.is_bandolier(w.id):
			continue
		for x in Holsters.holds(w).duplicate():
			if x.id == aid and got < n:
				var t: int = mini(int(x.n), n - got)
				x.n = int(x.n) - t
				got += t
				if int(x.n) <= 0:
					w.holstered.erase(x)
	return got


## The reload target is still this survivor's (the gun, or one fitted to it).
func _holds_gun(g: Dictionary) -> bool:
	var w := wielded()
	if w.is_empty():
		return false
	if g == w:
		return true
	for k in w.get("ub", {}):
		if w.ub[k] == g:
			return true
	return false


## Fires the active gun in its mode: one round, the first of a burst, or
## one round of automatic fire.
func _pull_trigger() -> void:
	var m := gun_mode()
	Combat.fire(world, self, aim_angle)
	if m.get("auto", false):
		attack_cd = auto_delay()
	elif int(m.get("shots", 1)) > 1 and int(active_gun().get("loaded", 0)) > 0:
		_burst_left = int(m.shots) - 1
		_burst_t = auto_delay()
		attack_cd = 99.0   # set when the burst ends
	else:
		attack_cd = fire_delay()


## On their own, after a shot: a moment to settle before the next. On full
## auto they hold the trigger for a few rounds, then pause.
const AI_AUTO_RUN := 5
var _auto_run := 0


func _after_ai_shot() -> void:
	if _burst_left > 0:
		return
	if gun_mode().get("auto", false):
		_auto_run += 1
		if _auto_run >= AI_AUTO_RUN:
			_auto_run = 0
			attack_cd += 0.4
	else:
		attack_cd += 0.12


func _burst_tick(dt: float) -> void:
	_burst_t -= dt
	if _burst_t > 0.0:
		return
	var g := active_gun()
	if g.is_empty() or int(g.get("loaded", 0)) <= 0 or not is_ranged():
		_burst_left = 0
	else:
		Combat.fire(world, self, aim_angle)
		_burst_left -= 1
		_burst_t = auto_delay()
	if _burst_left <= 0:
		_burst_left = 0
		attack_cd = fire_delay()


## Seconds between trigger pulls (single shots, or between bursts).
func fire_delay() -> float:
	var w := active_gun()
	if w.has("bionic"):
		return Bionics.gun_cooldown(str(w.bionic))
	var gi: Dictionary = Content.gun_info(w.id)
	var d := 0.32 if gi.skill == "pistol" else 0.42
	if gi.skill == "shotgun":
		d = 0.8
	elif gi.skill == "launcher":
		d = 1.0
	return d / (1.0 + 0.03 * (dx - 8))


## Seconds between rounds in automatic fire or a burst. Full auto runs at
## about three times the single-shot rate, more for guns whose CBN mode fires
## more rounds (AUTO 4, most assault rifles: ~440 rounds a minute; AUTO 6, a
## machine pistol: ~670; a minigun's 18: ~1000). Bursts are always quick.
func auto_delay() -> float:
	var m := gun_mode()
	var n: int = int(m.get("shots", 1))
	var r := 3.0
	if m.get("auto", false):
		r = 2.6 + 0.12 * pow(max(0, n - 1), 1.3)
	return fire_delay() / r


## Seconds between melee attacks: BN attack cost (65 moves + volume/62.5 ml
## + weight/60 g; 100 moves = 1 s), faster with dexterity and melee skill,
## slower with arm encumbrance.
func melee_delay() -> float:
	var w := wielded()
	var moves := 80.0   # unarmed
	if not w.is_empty():
		moves = 65.0 + Content.item_volume_ml(w.id, 1) / 62.5 + Content.item_weight_g(w.id) / 60.0
	var mult := 1.0 - 0.04 * (dx - 8) - 0.02 * skill("melee")
	mult *= 1.0 + enc("Arms") / 100.0
	mult *= Traits.melee_speed_mult(self)   # Deft
	return clamp(moves / 100.0 * clamp(mult, 0.5, 1.6), 0.4, 3.0)


## How far a melee attack reaches, in tiles (BN REACH_ATTACK / REACH: 2, REACH3: 3).
func melee_reach() -> float:
	var w := wielded()
	if not w.is_empty():
		if Gunmods.is_gun(w) and Gunmods.bayonet_reach(w) >= 2.0:
			return Gunmods.bayonet_reach(w)
		var f: Array = Content.as_array(Content.item(w.id).get("flags", []))
		if f.has("REACH3"):
			return 3.0
		if f.has("REACH_ATTACK") or f.has("REACH"):
			return 2.0
	return 1.1


## How quickly aim steadies (per second): marksmanship and weapon skill,
## perception, and the gun's weight (a heavy gun - a machine gun,
## a .50 rifle - is slow to bring on target and to settle after a shot,
## more so for someone without the strength for it).
func aim_rate() -> float:
	var w := wielded()
	if w.is_empty() or not Gunmods.is_gun(w):
		return 1.3
	var gi: Dictionary = Gunmods.stats(w)
	var lvl := (skill(gi.skill) + skill("gun")) / 2.0
	var kg := Content.item_weight_g(w.id) / 1000.0
	var r: float = 1.0 + 0.1 * lvl + 0.05 * (pe - 8)
	r /= 1.0 + maxf(0.0, kg - 3.0) * 0.2 * (8.0 / maxf(4.0, float(st)))
	return clamp(r, 0.2, 2.6)


## Current spread of the aiming cone, in arcminutes.
const MAX_DISPERSION := 3000.0   # arcminutes: the widest the cone gets


func current_dispersion() -> float:
	return min(_dispersion_base() + recoil, MAX_DISPERSION)


## The cone without recoil. Built from CBN's dispersion sources, all
## added up: the gun's own dispersion with its mods, the ammo's, the shooter's
## skill (the average of marksmanship and the gun's skill), dexterity,
## perception and arm encumbrance, and the aim: from pointing the gun
## (wider the heavier it is) down to its sights (a scope's are the
## narrowest; aimed through, it also takes up to 40% off the gun's and
## ammo's spread). The ammo counts half. DISPERSION_SCALE turns CBN's turn-based numbers into a cone
## for real-time fire.
const DISPERSION_SCALE := 0.6
const SCOPE_BONUS := 0.75       # how much a scope (sight dispersion 10 or less), fully aimed, takes off
const SKILL_DISPERSION := 20.0   # arcminutes per level of (average) skill below 10


func _dispersion_base() -> float:
	var w := active_gun()
	if w.is_empty():
		return 0.0
	var steady: bool = in_vehicle != null and manned_turret() != null   # a turret is always braced and aimed
	var gi: Dictionary = Gunmods.stats(w)
	var ai: Dictionary = Content.ammo_info(str(w.ammo)) if str(w.get("ammo", "")) != "" else {"dispersion": 0}
	var d: float = dispersion_parts(gi, ai).values().reduce(func(a, b): return a + b, 0.0)
	if steady:
		d -= dispersion_parts(gi, ai).aim - float(gi.sight)
	if effects.has("boomered"):
		d += 600.0   # bile in the eyes
	return maxf(d * DISPERSION_SCALE, 10.0)


## A stat's share of the cone: 10 a point below 8, `above` off a point over it.
static func _stat_disp(v: float, above: float) -> float:
	v = clampf(v, 0.0, 20.0)
	return (8.0 - v) * (10.0 if v < 8.0 else above)


## The parts of the cone (arcminutes, before DISPERSION_SCALE), for the
## cone and for the item info.
func dispersion_parts(gi: Dictionary, ai: Dictionary) -> Dictionary:
	var w := active_gun()
	var lvl: float = minf(10.0, (skill(gi.skill) + skill("gun")) / 2.0)
	var kg: float = Content.item_weight_g(w.id) / 1000.0 if not w.is_empty() else 1.0
	var hip: float = 250.0 + 30.0 * kg
	# a magnifying sight (a scope) aimed through places each shot more
	# precisely: up to SCOPE_BONUS off the gun's and the ammo's spread, and
	# off the unsteadiness of encumbered arms (so a scoped sniper rifle is
	# several times as precise as a carbine)
	var optic: float = 1.0 - SCOPE_BONUS * clampf((60.0 - float(gi.sight)) / 50.0, 0.0, 1.0) * aim_level
	return {
		"gun": float(gi.dispersion) * optic,
		"ammo": float(ai.get("dispersion", 0)) * 0.5 * optic,   # (heavy rounds' CBN dispersion would bury a sniper rifle's precision)
		"skill": (10.0 - lvl) * SKILL_DISPERSION,
		# below 8 they hurt (10 a point); above it they help a little, up to 20
		"stats": _stat_disp(dx, 3.0) + _stat_disp(pe, 5.0),
		"encumbrance": enc("Arms") * 4.0 * optic,
		"aim": lerpf(hip, float(gi.sight), aim_level),
	}


## How fast the cone closes again after a shot (arcminutes a second): as
## quick as aiming is (a machine gun's burst climbs away).
func recoil_recovery() -> float:
	return 700.0 * aim_rate()


## Recoil from a shot: the ammo's recoil, damped by a heavier gun and good
## handling, and by strength; a gun above your strength kicks much harder.
func add_recoil(r: float) -> void:
	if in_vehicle != null and manned_turret() != null:
		# CBN: a turret is fixed to the vehicle: no recoil adds up, only
		# the vehicle's own motion throws the aim (and it's held steady)
		recoil = absf(in_vehicle.v) * 12.0
		return
	var w := wielded()
	var k := 1.0
	if not w.is_empty():
		var o := Content.item(w.id)
		# a heavier gun soaks up more of the kick (CBN: weight
		# against handling), but only as much of it as the shooter can hold
		var kg: float = max(0.3, minf(Content.item_weight_g(w.id) / 1000.0, st * 0.6))
		k *= clamp(sqrt(4.0 / kg), 0.45, 1.6)
		var handling := Content.num(o.get("handling", 10), 10.0)
		k *= clamp(10.0 / max(3.0, handling), 0.6, 1.6)
		var min_st := Content.num(o.get("min_strength", 0))
		if st < min_st:
			k *= 1.0 + 0.25 * (min_st - st)
		if w.has("mods"):
			k *= Gunmods.stats(w).recoil_mult
	recoil += r * 0.6 * k / max(0.4, 1.0 + 0.06 * (st - 8))
	# no recoil "debt" past the widest cone: aim recovers as soon as firing stops
	recoil = min(recoil, max(0.0, MAX_DISPERSION - _dispersion_base()))


func engage_range() -> float:
	if can_shoot():
		var w := active_gun()
		var gi: Dictionary = Gunmods.stats(w)
		if w.has("bionic"):
			return minf(float(Bionics.gun_stats(str(w.bionic)).get("range", 10.0)), 30.0)   # (a bionic gun: its own range)
		var aid: String = str(w.get("ammo", "")) if str(w.get("ammo", "")) != "" else (compatible_ammo()[0] if compatible_ammo().size() > 0 else "")
		var ar: float = Content.ammo_info(aid).range if aid != "" else 10.0
		return min(ar + gi.range_bonus, 30.0)
	return max(1.6, melee_reach() + 0.4)


func face_toward(p: Vector2) -> void:
	if abs(p.x - position.x) > 1.0:
		facing_left = p.x < position.x


# ---------------------------------------------------------------- control

func take_control() -> void:
	controlled = true
	if autopilot_cpu != null and is_instance_valid(autopilot_cpu.veh):
		var veh = autopilot_cpu.veh
		veh.remote_ap = self
		veh.autopilot = true
		veh.ai = {}
		veh.brake = false
		return
	if departing:
		clear_path()   # (setting out: they carry on when let go)
		return
	_cancel_job()
	order = ""
	clear_path()


func release_control() -> void:
	controlled = false
	aim_level = 0.0
	if autopilot_cpu != null and is_instance_valid(autopilot_cpu.veh):
		var veh = autopilot_cpu.veh
		if veh.remote_ap == self:
			veh.remote_ap = null   # (first: end_remote won't come back here)
			veh.end_remote()
		return
	clear_path()


static var _fail_logged := {}


## A player order from the right-click menu: pause the current task, do this, then resume.
func give_order(order_) -> void:
	if controlled or not alive:
		return
	if sleeping and job != null:
		job.finish(self, Jobs.FAILED)
		job = null
	if job != null and job.kind == "order":
		job.finish(self, Jobs.FAILED)
	elif job != null and job.kind in ["need", "relax", "idle"]:
		job.finish(self, Jobs.FAILED)
	elif job != null:
		paused_job = job
	job = order_
	order_mode_clear()
	clear_path()
	job_text = order_.label
	Game.note("other", "%s: %s." % [sname, order_.label.to_lower()], Color(0.6, 0.85, 1.0))


func order_mode_clear() -> void:
	if world.mode == "base":
		order = ""


func _cancel_job() -> void:
	if paused_job != null:
		paused_job.finish(self, Jobs.FAILED)
		paused_job = null
	if job != null:
		job.finish(self, Jobs.FAILED)
		job = null
	working = false
	drop_carrying()
	end_use()


## The job is over: what they picked up to use for it counts as packed now
## (until it's put back), and a part-used stack joins the rest.
func end_use() -> void:
	for k in range(inventory.size() - 1, -1, -1):
		var it: Dictionary = inventory[k]
		if not it.has("using"):
			continue
		it.erase("using")
		if it.has("loaded") or not it.get("holstered", []).is_empty() or k == wield:
			continue
		for o in inventory:
			if not is_same(o, it) and o.id == it.id and not o.has("loaded") and not o.has("using") and o.get("auto_tool", false) == it.get("auto_tool", false) and o.get("holstered", []).is_empty() and str(o.get("liquid", {})) == str(it.get("liquid", {})):
				if o.has("age") or it.has("age"):
					o["age"] = (float(o.get("age", 0.0)) * o.n + float(it.get("age", 0.0)) * it.n) / max(1, o.n + it.n)
				o.n += it.n
				inventory.remove_at(k)
				if wield > k:
					wield -= 1
				break


## Bobs gently while they eat, craft, build... (the walk, slower).
func busy_anim() -> bool:
	return alive and doing and job != null and not moving and not sleeping and in_vehicle == null


## An automatic turret's gunner (CBN's "cpu" npc): {veh, part}. Not one of
## the survivors; it only aims and shoots (or you do, under "Control").
var turret_cpu = null
## A programmable autopilot under your direct control: {veh, part}.
## Drives with WASD like a driver would, from wherever you are.
var autopilot_cpu = null
var _hotwire_t := 0.0
var _cabin_t := 0.0


## Driving from the keys. Up and down are throttle. Pressed against the way
## the vehicle is going, they brake it to a stop, and it stays stopped until
## the key is let go: only a press while it stands still drives the other
## way. (Space is the pause key, not a brake.)
var _brake_latch := 0.0


func drive_input(veh, dt: float) -> void:
	var mv := Input.get_vector("move_left", "move_right", "move_up", "move_down")
	var want: float = -mv.y
	if want == 0.0 or (_brake_latch != 0.0 and signf(want) != _brake_latch):
		_brake_latch = 0.0
	if want != 0.0 and _brake_latch == 0.0 and absf(veh.v) > 0.3 and signf(want) != signf(veh.v):
		_brake_latch = signf(want)
	if _brake_latch != 0.0:
		veh.throttle = 0.0
		veh.brake = true
	else:
		veh.throttle = want
		veh.brake = false
	# the wheel turns over a moment, not instantly (and reversing, right is
	# right: the back of the car goes that way)
	veh.steer = move_toward(veh.steer, mv.x, dt * 3.5)
	veh.ai = {}


func cpu_tick(dt: float) -> void:
	if autopilot_cpu != null:
		var veh = autopilot_cpu.veh
		if controlled and is_instance_valid(veh):
			drive_input(veh, dt)
			job_text = tr("Driving the %s by autopilot (%d km/h)") % [veh.vname, int(round(absf(veh.v) * 3.6))]
		return
	attack_cd -= dt
	recoil = max(0.0, recoil - recoil_recovery() * dt)
	if reload_t > 0.0:
		reload_t -= dt
		if reload_t <= 0.0:
			_finish_reload()
	if controlled:
		aim_angle = (world.mouse_for(self) - position).angle()
		var aiming: bool = Input.is_action_pressed("aim") and world.mouse_for_control()
		aim_level = move_toward(aim_level, 1.0 if aiming else 0.0, dt * (aim_rate() if aiming else 3.0))
		facing_left = cos(aim_angle) < 0.0
		_manual_trigger(dt)
		job_text = tr("Controlling the turret")
	else:
		_turret_ai(dt)


var _bio_think := 0.0


## A bionic burst or shot in a fight, if one's ready and worth it. True if
## they used one (this tick's action).
func _bionic_fight(_d: float) -> bool:
	var near := 0
	for m in world.monsters:
		if m.alive and m.is_threat() and m.position.distance_to(position) < T() * 2.5:
			near += 1
	if near >= int(Bionics.cfg().get("burst_when_crowded", 3)):
		for bid in ["bio_shockwave", "bio_flashbang", "bio_resonator"]:
			if Bionics.installed(self, bid) and bio_power >= Bionics.act_cost(bid) and Game.time >= float(bio_cd.get(bid, 0.0)):
				Bionics.activate(self, bid)
				bio_cd[bid] = Game.time + float(Bionics.cfg().get("burst_cooldown_s", 30.0))
				attack_cd = 1.0
				job_text = Bionics.name_of(bid)
				return true
	return false


func tick(dt: float) -> void:
	if not alive:
		return
	if turret_cpu != null:
		cpu_tick(dt)
		return
	_needs_acc += dt * Game.clock_scale
	if _needs_acc >= Game.clock_scale:
		var g := _needs_acc
		_needs_acc = 0.0
		var _pn := Prof.td()
		Needs.tick(self, g)
		Prof.add("s.needs", _pn)
		if not alive:
			return
		if not bionics.is_empty():
			Bionics.tick(self, g)
		if not traits.is_empty() or not mut_active.is_empty():
			Mutations.tick(self, g)   # (a profession's mutations are in traits only)
		_bio_think -= g / Game.clock_scale
		if _bio_think <= 0.0 and not bionics.is_empty():
			_bio_think = 2.0
			Bionics.decide(self)
		if not on_expedition and in_vehicle == null:
			settle_hands()
			# (a strength or trait change can leave them overloaded; the first
			# time it's a starting kit too big for their pockets: left at the
			# outpost without a word)
			drop_excess(not _kit_settled)
			_kit_settled = true
	if carrying.size() != _carry_n:
		_carry_n = carrying.size()
		settle_hands()
	attack_cd -= dt
	recoil = max(0.0, recoil - recoil_recovery() * dt)
	if stun_t > 0.0:
		stun_t -= dt
		moving = false
		if controlled:
			job_text = tr("Stunned")
		return
	if reload_t > 0.0:
		reload_t -= dt
		if reload_t <= 0.0:
			_finish_reload()
	if in_vehicle == null and knock != Vector2.ZERO and knock_tick(dt):
		return
	var _pr := Prof.td()
	if in_vehicle != null:
		_ride_tick(dt)
		Prof.add("s.ride", _pr)
		return
	if controlled:
		_control_tick(dt)
		Prof.add("s.control", _pr)
	else:
		_ai_tick(dt)


## In a vehicle: the driver under your control steers with WASD (W/S
## throttle and brake/reverse, A/D steer); an AI driver drives where they
## were told; everyone else sits tight.
func _ride_tick(dt: float) -> void:
	if not is_instance_valid(in_vehicle):
		in_vehicle = null
		return
	moving = false
	var veh = in_vehicle
	# following someone who got out: out after them (once it's slow enough)
	if order == "follow" and not controlled and turret_cpu == null and Game.controlled != null and is_instance_valid(Game.controlled) \
			and Game.controlled.in_vehicle != veh and Game.controlled.get("turret_cpu") == null and Game.controlled.get("autopilot_cpu") == null and Game.controlled in world.survivors and absf(veh.v) < 1.5 \
			and (job == null or job.kind != "order"):
		if veh.driver == self:
			veh.ai = {}
			veh.throttle = 0.0
		veh.unboard(self)
		return
	if veh.driver == self and not veh.hotwired:
		# a found car: hotwire it first (CBN: mechanics and electronics; a
		# fumble sets off the alarm)
		_hotwire_t += dt
		var need: float = max(3.0, (900.0 - 60.0 * (skill("mechanics") + skill("electronics"))) / Game.clock_scale)
		job_text = tr("Hotwiring the %s (%d%%)") % [veh.vname, int(_hotwire_t / need * 100.0)]
		veh.throttle = 0.0
		if _hotwire_t >= need:
			_hotwire_t = 0.0
			load("res://scripts/vehicles/vehicle_systems.gd").hotwire(veh, self)
		return
	if veh.driver == self:
		if controlled:
			drive_input(veh, dt)
			job_text = tr("Driving (%d km/h)") % int(round(absf(veh.v) * 3.6))
		elif veh.ai.is_empty():
			job_text = tr("At the wheel")
		else:
			job_text = tr("Driving the %s") % veh.vname if not veh.ai.get("arrived", false) else tr("At the wheel")
	else:
		job_text = tr("Riding in the %s") % veh.vname
	if controlled:
		aim_angle = (world.mouse_for(self) - position).angle()
	if manned_turret() != null:
		if controlled:
			var aiming: bool = Input.is_action_pressed("aim") and world.mouse_for_control()
			aim_level = move_toward(aim_level, 1.0 if aiming else 0.0, dt * (aim_rate() if aiming else 3.0))
			facing_left = cos(aim_angle) < 0.0
			_manual_trigger(dt)
			if veh.driver != self:
				job_text = tr("On the turret")
		else:
			_turret_ai(dt)
	elif controlled:
		# your own swings (and shots) from the seat
		var aiming2: bool = Input.is_action_pressed("aim") and world.mouse_for_control()
		aim_level = move_toward(aim_level, 1.0 if aiming2 else 0.0, dt * (aim_rate() if aiming2 else 3.0))
		facing_left = cos(aim_angle) < 0.0
		if not is_ranged():
			_manual_trigger(dt)
	else:
		_cabin_fight(dt)


## At the wheel of a moving vehicle: both hands busy.
func _driving_fast() -> bool:
	return in_vehicle != null and is_instance_valid(in_vehicle) and in_vehicle.driver == self and absf(in_vehicle.v) > 1.0


## From a seat: can they hit it? Nothing solid of the vehicle (a wall, a
## closed door, glass) between them.
func cabin_reach(tgt) -> bool:
	var veh = in_vehicle
	if veh == null or not is_instance_valid(veh):
		return true
	var map = world.map
	var mine: Vector2i = cell()
	var theirs: Vector2i = tgt.cell()
	var d: Vector2 = tgt.position - position
	var n: int = maxi(2, int(d.length() / (T() * 0.25)))
	for k in range(1, n):
		var c: Vector2i = map.cell_at(position + d * (float(k) / n))
		if c == mine or c == theirs:
			continue
		if map.veh_block.has(map.idx(c)) or map.veh_door.has(map.idx(c)):
			return false   # (a wall, glass, a closed door)
	return true


## Told to attack this enemy (right-click: Attack): they drop what they're
## doing and go after it until it's down.
func attack_order(enemy) -> void:
	if enemy == null or not is_instance_valid(enemy) or not enemy.alive:
		return
	if job != null and job.kind == "order":
		_cancel_job()
	focus = enemy
	target = enemy
	think_t = 0.0
	sleeping = false


## In a vehicle, a zombie in reach (one that got in, or at an open side):
## passengers fight it off. The
## driver too, once it's stopped.
func _cabin_fight(dt: float) -> bool:
	if _driving_fast() or is_ranged() and int(active_gun().get("loaded", 0)) > 0 and manned_turret() != null:
		return false
	_cabin_t -= dt
	if _cabin_t <= 0.0:
		_cabin_t = 0.3
		target = null
		var reach: float = melee_reach()
		var best = null
		var bd := INF
		for m in world.enemies():
			if not m.alive or m.get("mid") == null and not m.get("hostile"):
				continue
			var dd: float = m.position.distance_to(position)
			if dd <= (reach + 0.45) * T() and dd < bd and cabin_reach(m):
				bd = dd
				best = m
		target = best
	if target == null or not is_instance_valid(target) or not target.alive:
		target = null
		return false
	aim_angle = (target.position - position).angle()
	facing_left = cos(aim_angle) < 0.0
	job_text = tr("Fighting from the %s") % in_vehicle.vname
	if attack_cd <= 0.0:
		attack_cd = melee_delay()
		Combat.melee(world, self, target)
	return true


## On a turret, on their own: the nearest monster in range, unless told to
## hold fire. Reloads from what they carry or the vehicle's cargo.
func _turret_ai(dt: float) -> void:
	think_t -= dt
	if think_t <= 0.0:
		think_t = 0.25
		# the cpu of an automatic turret (switched off: it doesn't); a
		# survivor on a turret fires it when the team order is Fire at will
		var tp = manned_turret()
		var allowed: bool = tp == null or turret_cpu == null or bool(tp.get("auto", true))
		target = null if world.hold_fire or not allowed else world.nearest_monster(position, engage_range() * T(), cell())
	if target != null and (not is_instance_valid(target) or not target.alive):
		target = null
	var w := active_gun()
	if target == null:
		aim_level = move_toward(aim_level, 0.0, dt)
		if not w.is_empty() and int(w.loaded) <= 0 and reload_t <= 0.0 and ammo_carried() > 0:
			start_reload()
		return
	if _burst_left > 0:
		aim_angle = (target.position - position).angle()
		_burst_tick(dt)
		return
	if int(w.loaded) <= 0:
		if reload_t <= 0.0 and not start_reload():
			job_text = tr("Turret out of ammo")
		else:
			job_text = tr("Reloading the turret")
		return
	if reload_t > 0.0:
		return
	aim_angle = (target.position - position).angle()
	facing_left = cos(aim_angle) < 0.0
	aim_level = move_toward(aim_level, 0.8, dt * aim_rate() * 1.08)
	job_text = tr("Firing the turret")
	if attack_cd <= 0.0 and aim_level > 0.4 and world.line_of_fire_clear(self, target):
		_pull_trigger()
		_after_ai_shot()


func _control_tick(dt: float) -> void:
	job_text = tr("Controlled")
	var mv := Input.get_vector("move_left", "move_right", "move_up", "move_down")
	var aiming: bool = Input.is_action_pressed("aim") and world.mouse_for_control()
	aim_level = move_toward(aim_level, 1.0 if aiming else 0.0, dt * (aim_rate() if aiming else 3.0))
	var spd := tiles_per_sec() * T() * (0.5 if aiming else 1.0)
	# a ledge: pushing on for half a second steps off it
	if world.map.has_levels() and mv.length() > 0.1 and world.map.no_floor(world.map.cell_at(position + mv.normalized() * T() * 0.6)):
		if _ledge_t == 0.0:
			world.effects.float_text(position + Vector2(0, -T()), "edge", Color(1, 0.8, 0.5))
		_ledge_t += dt
	else:
		_ledge_t = 0.0
	move_with_collision(mv * spd * dt)
	fall_check()
	_check_raid_edge(mv)
	if mv.length() > 0.1:
		step_sound_t -= dt
		if step_sound_t <= 0.0:
			step_sound_t = 0.42 if not aiming else 0.6
			Sfx.footstep(self)
	aim_angle = (world.mouse_for(self) - position).angle()
	facing_left = cos(aim_angle) < 0.0
	_manual_trigger(dt)


## The trigger under direct control (a gun, a turret, or a melee weapon).
func _manual_trigger(dt: float) -> void:
	if not Input.is_action_pressed("shoot"):
		world.ctrl_lmb = false
	var pull: bool = Input.is_action_pressed("shoot") and world.ctrl_lmb and world.mouse_for_control()
	# single shots and bursts fire once per click (a click during the cooldown
	# fires when it's over); automatic fire and melee go on while held
	if pull and not _trigger_held:
		_click_pending = true
	_trigger_held = pull
	if not pull and attack_cd > 0.5:
		_click_pending = false
	var want: bool = (_click_pending or (pull and gun_mode().auto)) if is_ranged() else pull
	if _burst_left > 0:
		_burst_tick(dt)
	elif want and attack_cd <= 0.0:
		_click_pending = false
		if is_ranged():
			if reload_t > 0.0:
				pass
			elif int(active_gun().loaded) > 0:
				_pull_trigger()
			else:
				attack_cd = 0.4
				if not start_reload():
					Sound.play("fire_gun", "empty", position)
					world.effects.float_text(position + Vector2(0, -T()), "*click*", Color(0.8, 0.8, 0.8))
		elif in_vehicle == null or not _driving_fast():
			# (in a vehicle too, at what's inside with you or in
			# reach through an open side; not at the vehicle itself)
			attack_cd = melee_delay()
			var reach := melee_reach()
			var tgt = world.melee_target(self, aim_angle, reach, 0.9 if reach < 1.5 else 0.5)
			if tgt != null and in_vehicle != null and not cabin_reach(tgt):
				tgt = null
			if tgt != null:
				Combat.melee(world, self, tgt)
			elif in_vehicle != null or not _melee_bash():
				world.effects.swing(position, aim_angle, melee_reach())


## PageUp / PageDown under direct control: stairs (or a ladder) here or next
## to you, going that way.
func use_stairs(up: bool) -> void:
	var map = world.map
	var best := Vector2i(-1, -1)
	for d in [Vector2i.ZERO, Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(-1, -1), Vector2i(1, -1), Vector2i(-1, 1)]:
		var c: Vector2i = cell() + d
		if (up and map.goes_up(c)) or (not up and map.goes_down(c)) or (d == Vector2i.ZERO and map.is_lift(c) and map.stair_target(c, 1 if up else -1).x >= 0):
			best = c
			break
	if best.x < 0:
		Game.note("other", tr("No way up here.") if up else tr("No way down here."))
		return
	take_stairs_at(best, 1 if up else -1)


## A lift control: everyone standing on the lift goes to the next floor it
## serves (down first, then back up).
func _ride_lift(ctl: Vector2i) -> void:
	var map = world.map
	var lift := Vector2i(-1, -1)
	for r in range(1, 4):
		for oy in range(-r, r + 1):
			for ox in range(-r, r + 1):
				if lift.x < 0 and map.is_lift(ctl + Vector2i(ox, oy)):
					lift = ctl + Vector2i(ox, oy)
	if lift.x < 0 or map.lift_floors(lift).is_empty():
		Game.note("other", tr("The lift does not respond."))
		return
	var dz := -1 if map.stair_target(lift, -1).x >= 0 else 1
	var moved := 0
	for sv in world.survivors:
		if sv.alive and map.is_lift(sv.cell()) and sv.cell().distance_to(lift) < 6.0:
			var t: Vector2i = map.stair_target(sv.cell(), dz)
			if t.x >= 0:
				sv.position = map.center(t)
				sv.clear_path()
				moved += 1
	if moved == 0:
		Game.note("other", tr("Stand on the lift first."))
	else:
		Game.note("other", tr("The lift hums and moves."), Color(0.8, 0.85, 1.0))
		Sound.play("humming", "machinery", position, 70.0, 1000)
		Sfx.stairs(position)


func take_stairs_at(c: Vector2i, dz: int = 0) -> void:
	var t: Vector2i = world.map.stair_target(c, dz)
	if t.x < 0:
		Game.note("other", tr("The way is blocked."))
		return
	if world.map.spout_climb(c, t):
		Game.note("other", tr("%s climbs the downspout.") % sname)
	position = world.map.center(t)
	clear_path()
	attack_cd = max(attack_cd, 0.4)
	Sfx.stairs(position)


## Stepped off a ledge into open air: down to the first floor, hurt by the fall
## (BN: about 10 bash per floor, less for the agile).
func fall_check() -> void:
	var map = world.map
	if not map.has_levels():
		return
	var c: Vector2i = cell()
	if not map.no_floor(c):
		return
	var land: Vector2i = map.landing(c)
	var floors: int = max(1, (map.level_of(c) - map.level_of(land)))
	if land == c:
		return
	position = map.center(map.nearest_passable(land))
	clear_path()
	var dmg: float = randf_range(6.0, 14.0) * floors * clamp(1.0 - 0.04 * (dx - 8) - 0.03 * skill("dodge"), 0.5, 1.3) * Traits.fall_mult(self)
	Game.note("other", Lang.n("%s falls %d floor!", "%s falls %d floors!", floors) % [sname, floors], Color(1, 0.7, 0.4))
	take_damage(dmg)
	stun_t = max(stun_t, 1.0)


var _edge_asked := false


## On a raid, walking straight into the map's edge pauses and asks to leave
## (once, until they step back from it).
func _check_raid_edge(mv: Vector2) -> void:
	if world.site.is_empty() or world.hud == null:
		return
	var r := radius * T() + 1.0
	if world.map.has_levels() and world.level_of(self) != 0:
		return   # the way out is on the ground floor
	var m: Vector2 = Vector2(world.map.lw, world.map.lh) * T()
	var push := (mv.x < -0.5 and position.x <= r + 2.0) or (mv.x > 0.5 and position.x >= m.x - r - 2.0) \
		or (mv.y < -0.5 and position.y <= r + 2.0) or (mv.y > 0.5 and position.y >= m.y - r - 2.0)
	if push and not _edge_asked:
		_edge_asked = true
		world.hud.ask_leave(true)
	elif not world.at_edge(self):
		_edge_asked = false


func move_with_collision(d: Vector2) -> void:
	if d.length() < 0.001:
		moving = false
		return
	var r := radius * T()
	var np := position + Vector2(d.x, 0)
	if not _blocked(np, r):
		position = np
	np = position + Vector2(0, d.y)
	if not _blocked(np, r):
		position = np
	moving = true


var _ledge_t := 0.0   # how long you've pushed against a ledge (keep going to jump)


func _blocked(p: Vector2, r: float) -> bool:
	for off in [Vector2(-r, -r), Vector2(r, -r), Vector2(-r, r), Vector2(r, r)]:
		var c: Vector2i = world.map.cell_at(p + off)
		if not world.map.passable_s(c):
			if _ledge_t > 0.5 and world.map.no_floor(c):
				continue   # over the edge
			return true
		if world.map.is_veh_door(c) or world.map.is_door(c) and not _locked_out(c):
			world.open_door(c)
	return false


var _repathed_for := Vector2i(-99, -99)


func _on_enter_cell(c: Vector2i) -> void:
	if _locked_out(c):
		_break_in(c)
		return
	if world.map.is_door(c) or world.map.is_veh_door(c):
		world.open_door(c)
	# fire or acid appeared on the way since the path was made: find another
	# way once (if there is none, walk through)
	if not controlled and world.map.is_hazard(c) and c != path_goal and _repathed_for != path_goal:
		_repathed_for = path_goal
		clear_path()


## Interact with the tile under the cursor (F): doors and items.
func interact(c: Vector2i) -> void:
	if in_vehicle != null:
		var vh = in_vehicle
		if absf(vh.v) > 1.5 and vh.driver == self:
			Game.note("other", tr("Stop the vehicle first (%s to brake).") % Keybinds.key("move_down"))
			return
		vh.unboard(self)
		Game.note("other", tr("%s gets out of the %s.") % [sname, vh.vname])
		return
	if dragging != null:
		release_drag()
		return
	if Vector2(c - cell()).length() > 1.6:
		Game.note("other", tr("That is too far away."))
		return
	var map = world.map
	var vh2 = map.veh_cells.get(map.idx(c))
	if vh2 != null and is_instance_valid(vh2):
		var r: String = vehicle_use(vh2, c)
		if r != "":
			Game.note("other", r)
		return
	var stranger = world.neutral_at(c)
	if stranger != null:
		var r: String = load("res://scripts/game/npc_ai.gd").talk(world, stranger, self)
		if r != "":
			Game.note("other", r, Color(0.7, 0.9, 1.0))
		attack_cd = 1.0
		return
	if map.has_levels() and (map.goes_up(c) or map.goes_down(c)) and map.items_at(c).is_empty():
		take_stairs_at(c)
		return
	if map.has_levels() and map.ter_id(c) == "t_elevator_control":
		_ride_lift(c)
		return
	if not Devices.gate_def(map, c).is_empty():
		Game.note("other", Devices.operate_gate(world, c), Color(0.75, 0.85, 1.0))
		attack_cd = 2.0
		return
	if Devices.is_card_reader(map, c):
		Game.note("other", Devices.card_reader(world, self, c), Color(0.75, 0.85, 1.0))
		attack_cd = 1.5
		return
	if map.ter_id(c) == "t_door_metal_locked":
		Game.note("other", tr("Locked. A card reader nearby opens it."))
		return
	if Devices.is_locked(map, c):
		var how := ""
		if not Devices.pry_data(map, c).is_empty() and Devices.carried_quality(self, "PRY") >= int(Devices.pry_data(map, c).get("pry_quality", 1)):
			how = "pry"
		elif Devices.lockpick_result(map, c) != "" and Devices.carried_quality(self, "LOCKPICK") > 0:
			how = "lockpick"
		if how != "":
			var r: String = Devices.pry(world, self, c) if how == "pry" else Devices.lockpick(world, self, c)
			attack_cd = 1.5
			if r == "fail":
				Game.note("other", tr("%s fails to open it. Press %s to try again.") % [sname, Keybinds.key("interact")])
			return
		Game.note("other", tr("Locked. %s needs a prying tool or a lockpick.") % sname)
		return
	if map.is_open_door(c):
		if world.actor_on(c):
			Game.note("other", tr("Something is in the way."))
		else:
			map.set_ter(c, map.ti(c).close)
			world.door_timers.erase(map.idx(c))
		return
	if map.is_door(c):
		world.open_door(c, false)
		return
	if map.notes.has(map.idx(c)) and map.items_at(c).is_empty():
		read_note(c)
		return
	var its: Array = map.items_at(c)
	if not its.is_empty() and Devices.sealed(map, c):
		Game.note("other", tr("The %s must be opened first.") % map.fi(c).name)
		return
	if its.is_empty():
		Game.note("other", tr("Nothing to interact with there."))
		return
	var kinds := {}
	for it in its:
		kinds[it.id] = true
	if kinds.size() > 1 and world.hud != null:
		world.hud.open_context(self, c)   # several kinds of item: pick from a menu
		return
	var taken: PackedStringArray = []
	for it in its.duplicate():
		var k := can_take(it.id, it.n)
		if k > 0:
			for got in map.take(c, it.id, k):
				inventory_add(got)
			taken.append(Content.item_name(it.id, k) + (" x%d" % k if k > 1 else ""))
	if taken.is_empty():
		Game.note("other", tr("%s cannot carry any more.") % sname)
	else:
		Game.note("other", tr("%s picks up %s.") % [sname, ", ".join(taken)])


## Reads a sign or a working console into the log.
func read_note(c: Vector2i) -> void:
	var map = world.map
	var what: String = map.fi(c).name if map.has_furn(c) else map.ti(c).name
	Game.note("other", "%s: %s" % [what.capitalize() if what.length() > 0 else what, tr(str(map.notes[map.idx(c)]))], Color(0.85, 0.95, 0.75), c)


# The words on the outpost's sign and console (data/mods/outpost6/json/own/mapgen_outpost6.json).
const _OUTPOST_SIGN := "Outpost 6"   # tr


## Bash power for smashing obstacles: weapon bash damage plus strength.
func bash_power() -> float:
	var w := wielded()
	var bash := float(Content.item(w.id).get("bashing", 0)) if not w.is_empty() else 0.0
	return bash + st


## A melee swing with no monster in reach hits the obstacle being aimed at:
## the tile under the cursor if it is next to you, else the one in front.
func _melee_bash() -> bool:
	if world.mode != "expedition":
		return false
	var map = world.map
	var mc: Vector2i = map.cell_at(world.mouse_for(self))
	var c := mc
	if Vector2(mc - cell()).length() > 1.5:
		c = map.cell_at(position + Vector2.from_angle(aim_angle) * T())
	if c == cell() or map.bash_info(c) == null or map.is_open_door(c):
		return false
	attack_cd = 0.0
	smash(c)
	return true


## Bandits at the outpost don't get its doors open (your people lock them
## behind them): they smash their way in.
func _locked_out(c: Vector2i) -> bool:
	return npc_kind == "bandit" and world.mode == "base" and world.map.is_door(c)


## Whether this bandit's blows can break the closed door at c (the same
## rule as for anyone: more bashing than its str_min, or it holds).
func can_break(c: Vector2i) -> bool:
	var b = world.map.bash_info(c)
	return b != null and not b.has("veh") and bash_power() > float(b.info.bash.get("str_min", 10))


## At a closed door of the outpost: smash it. One they can't break, they
## give up on (and look for something else to take).
func _break_in(c: Vector2i) -> void:
	if attack_cd > 0.0 or position.distance_to(world.map.center(c)) > T() * 1.6:
		return
	if can_break(c):
		smash(c, true)
		return
	npc["shut"] = npc.get("shut", {})
	npc.shut[world.map.idx(c)] = true
	npc.erase("goal")
	clear_path()


## One smash at an obstacle. At the base only when ordered from the right-click
## menu, so walking into things can't wreck it by accident.
## Returns true when the obstacle breaks.
func smash(c: Vector2i, ordered := false) -> bool:
	if world.mode != "expedition" and not ordered:
		return false
	var map = world.map
	var b = map.bash_info(c)
	if b == null or attack_cd > 0.0:
		return false
	if b.has("veh"):
		# a vehicle: not the one you're sitting in (no denting your
		# own car by mistake); another one takes the blow on that part
		if b.veh == in_vehicle or not is_instance_valid(b.veh):
			return false
		var vm = b.veh.mount_at_cell(c)
		if vm == null:
			return false
		attack_cd = melee_delay()
		face_toward(map.center(c))
		world.effects.swing(position, (map.center(c) - position).angle(), melee_reach())
		b.veh.damage_mount(vm, bash_power() * randf_range(0.7, 1.0))
		Sound.play("smash_success", "hit_vehicle", map.center(c), 70.0, 150)
		world.noise(position, 12, world.noise_vol("smash"))
		practice("bashing", 2)
		return false
	attack_cd = melee_delay()
	var bash: Dictionary = b.info.bash
	var str_min := float(bash.get("str_min", 10))
	var tgt: Vector2 = map.center(c)
	face_toward(tgt)
	world.effects.swing(position, (tgt - position).angle(), melee_reach())
	var bid: String = map.furn_id(c) if b.furn else map.ter_id(c)
	var power := bash_power()
	if power <= str_min:
		Sound.play("smash_fail", bid, tgt, 70.0, 200)
		Game.note("other", tr("%s cannot break the %s.") % [sname, b.info.name], Color(0.85, 0.8, 0.7))
		return false
	var i: int = map.idx(c)
	if not map.bash_hp.has(i):
		map.bash_hp[i] = float(randi_range(int(str_min), max(int(str_min), int(bash.get("str_max", 50)))))
	map.bash_hp[i] -= power * randf_range(0.7, 1.0)
	map.cell_changed.emit(c)
	world.noise(position, 12, Content.num(bash.get("sound_vol", world.noise_vol("smash"))) if not hostile else 0.0)
	practice("bashing", 2)
	if map.bash_hp[i] > 0.0:
		Sound.play("smash_fail", bid, tgt, 70.0, 150)
		world.effects.bash_hit(tgt)
		return false
	Sound.play("smash_success", bid, tgt)
	var name: String = b.info.name
	Construction.bash_result(world, c, world.rng)
	Game.note("other", tr("%s smashes the %s.") % [sname, name], Color(0.85, 0.85, 0.7))
	return true


## Use an inventory item (E menu): wield weapons, apply bandages / first aid.
func use_item(i: int) -> void:
	if i >= 0 and i < inventory.size():
		inventory[i].erase("auto_tool")   # you chose it: it stays with them
		inventory[i].erase("using")
	if i < 0 or i >= inventory.size():
		return
	var it: Dictionary = inventory[i]
	var _o := Content.item(it.id)
	var held := Supplies.contents(it)
	if not held.is_empty() and (Needs.is_food(str(held.id)) or Needs.is_drink(str(held.id))):
		# a drink (or soup) from the container it's in
		var lid := str(held.id)
		Needs.consume_portion(self, lid)
		inventory_take(lid, 1)
		Game.note("other", tr("%s has some %s.") % [sname, Content.item_name(lid)])
		return
	if not held.is_empty() and Medicine.use_label(str(held.id)) != "":
		# disinfectant (or the like) from its bottle
		var mid := str(held.id)
		var why0 := Medicine.use(self, mid, [])
		if why0 != "":
			Game.note("other", tr("%s cannot use the %s: %s.") % [sname, Content.item_name(mid), why0])
			return
		inventory_take(mid, 1)
		Game.note("other", tr("%s uses the %s.") % [sname, Content.item_name(mid)], Color(0.6, 1, 0.6))
		return
	if Needs.is_food(it.id) or Needs.is_drink(it.id):
		if Needs.is_food(it.id) and not Traits.diet_ok(self, it.id):
			Game.note("other", tr("%s cannot stomach the %s.") % [sname, Content.item_name(it.id)])
			return
		Needs.consume_portion(self, it.id)
		inventory_take(it.id, 1)
		Game.note("other", tr("%s has some %s.") % [sname, Content.item_name(it.id)])
		return
	if Needs.is_food_package(it.id):
		var id: String = it.id
		inventory_take(id, 1)
		# what was in it goes on the floor (pick up what you want)
		world.map.add_items(_drop_cell(), Needs.unpack(id, world.rng))
		Game.note("other", tr("%s opens the %s.") % [sname, Content.item_name(id)])
		return
	if Medicine.use_label(it.id) != "":
		var id: String = it.id
		var got: Array = []
		var why := Medicine.use(self, id, got)
		if why != "":
			Game.note("other", tr("%s cannot use the %s: %s.") % [sname, Content.item_name(id), why])
			return
		inventory_take(id, 1)
		if got.size() > 0:
			world.map.add_items(_drop_cell(), got)   # a kit's contents go on the floor
			Game.note("other", tr("%s unpacks the %s.") % [sname, Content.item_name(id)])
		else:
			Game.note("other", tr("%s uses the %s.") % [sname, Content.item_name(id)], Color(0.6, 1, 0.6))
		return
	var ps: Dictionary = Supplies.process_start(it.id)
	if not ps.is_empty():
		if ps.need_fire and not load("res://scripts/game/fire.gd").has_firestarter(self):
			Game.note("other", tr("%s needs something to light the %s with.") % [sname, Content.item_name(it.id)], Color(1, 0.75, 0.5))
			return
		var id: String = it.id
		inventory_take(id, 1)
		inventory_add({"id": ps.target, "n": 1, "tage": 0.0})
		var hrs: float = float(Supplies.delayed(ps.target).age) / 3600.0
		Game.note("other", tr("%s: %s. It will be ready in about %s.") % [sname, Content.item_name(ps.target), tr("%d hours") % int(round(hrs)) if hrs >= 1.5 else tr("an hour")], Color(0.75, 0.9, 0.7))
		return
	if is_map_item(it.id):
		if world.mode != "base" or world.expl == null:
			Game.note("other", tr("%s will study the %s at the base.") % [sname, Content.item_name(it.id)])
			return
		var found: Array = world.expl.read_map(self)
		var id: String = it.id
		inventory_take(id, 1)
		if found.is_empty():
			Game.note("skills", tr("%s studies the %s but learns nothing new.") % [sname, Content.item_name(id)])
		else:
			Game.alert("party", tr("%s studies the %s and marks: %s.") % [sname, Content.item_name(id), ", ".join(PackedStringArray(found))], Color(0.6, 1, 0.6), cell())
		return
	if TileActions.deploys(it.id) != "":
		Game.note("other", tr("Right-click an empty tile to set up the %s.") % Content.item_name(it.id))
		return
	var ua: Array = UseActions.actions(self, it, false)
	if not ua.is_empty():
		var m: String = UseActions.use(self, it, int(ua[0][1]), false)
		if m != "":
			Game.note("other", m, Color(0.75, 0.85, 1.0), cell())
		return
	Game.note("other", tr("%s cannot use the %s.") % [sname, Content.item_name(it.id)])


## Hold anything in hand: a weapon, a tool, a brick to throw.
func wield_item(i: int) -> void:
	if i < 0 or i >= inventory.size():
		return
	var no := Traits.refuses_weapon(self, inventory[i].id)
	if no != "":
		Game.note("other", no + ".", Color(1, 0.75, 0.5))
		return
	inventory[i].erase("auto_tool")   # you chose it: it stays with them
	inventory[i].erase("using")
	wield = i
	aim_level = 0.0
	Game.note("other", tr("%s wields the %s.") % [sname, Content.item_name(inventory[i].id)])


func unwield() -> void:
	if wield == Bionics.BIO_WIELD:
		Bionics.set_on(self, str(bio_wield.get("bionic", "")), false)
		return
	if wield >= 0 and wield < inventory.size():
		Game.note("other", tr("%s puts away the %s.") % [sname, Content.item_name(inventory[wield].id)])
	wield = -1


## What "Use" does with this item, as a button label ("" = nothing but wielding).
static func use_label(it: Dictionary) -> String:
	var id: String = it.id
	var held := Supplies.contents(it)
	if not held.is_empty() and (Needs.is_food(str(held.id)) or Needs.is_drink(str(held.id)) or Medicine.use_label(str(held.id)) != ""):
		id = str(held.id)
	if Needs.is_food(id) or Needs.is_drink(id):
		return Lang.t("Drink") if Needs.is_drink(id) and not Needs.is_food(id) else Lang.t("Eat")
	if Needs.is_food_package(id):
		return Lang.t("Open")
	var ml: String = Medicine.use_label(id)
	if ml != "":
		return ml
	if is_map_item(id):
		return Lang.t("Study")
	var ps: Dictionary = Supplies.process_start(id)
	if not ps.is_empty():
		return str(ps.label)
	if not Supplies.delayed(id).is_empty():
		return Lang.t("%d%% done") % int(100.0 * float(it.get("tage", 0.0)) / max(1.0, float(Supplies.delayed(id).age)))
	if TileActions.deploys(id) != "":
		return Lang.t("Set up")
	var ua: Array = UseActions.actions(null, it, false)
	if not ua.is_empty():
		return str(ua[0][0])
	return ""


## Road maps, tourist maps and the like (CBN reveal_map).
static func is_map_item(id: String) -> bool:
	var ua = Content.item(id).get("use_action", null)
	for a in (ua if typeof(ua) == TYPE_ARRAY else [ua]):
		if typeof(a) == TYPE_DICTIONARY and str(a.get("type", "")) == "reveal_map":
			return true
	return false


# --------------------------------------------------------------------- AI

## A turncoat runs for the nearest map edge (and fights back if cornered).
func hostile_tick(dt: float) -> void:
	if not alive:
		return
	tick_timers(dt)
	var map = world.map
	var c := cell()
	if map.level_of(c) == 0 and (c.x <= 1 or c.y <= 1 or c.x >= map.lw - 2 or c.y >= map.lh - 2):
		world.hostile_escaped(self)
		return
	for o in world.survivors:
		if o.alive and o.position.distance_to(position) < T() * 1.1 and attack_cd <= 0.0:
			attack_cd = melee_delay()
			var dmg := 4.0 + st * 0.5
			o.take_damage(dmg, self)
			Needs.on_wounded(o, dmg, "bash")
	if at_path_end() or path_goal.x < 0:
		var lc: Vector2i = map.local(c)
		var goals := [Vector2i(1, lc.y), Vector2i(map.lw - 2, lc.y), Vector2i(lc.x, 1), Vector2i(lc.x, map.lh - 2)]
		goals.sort_custom(func(a, b): return Vector2(a - lc).length() < Vector2(b - lc).length())
		set_path(map.nearest_passable(goals[0]), map.astar_s, true)
	follow_path(dt)
	job_text = tr("Fleeing with loot")


func tick_timers(dt: float) -> void:
	attack_cd -= dt


## An NPC's timers (attack, recoil, reloading). False while stunned.
func npc_timers(dt: float) -> bool:
	attack_cd -= dt
	recoil = max(0.0, recoil - recoil_recovery() * dt)
	if stun_t > 0.0:
		stun_t -= dt
		moving = false
		return false
	if reload_t > 0.0:
		reload_t -= dt
		if reload_t <= 0.0:
			_finish_reload()
	return true


var hit_by = null      # who last hurt them (one of the outpost's), and when:
var hit_t := -1e9      # they fight back, whatever their stance (a gunman out of reach of a knife included)


func take_damage(amount: float, source = null) -> void:
	if npc_kind == "" and source != null and is_instance_valid(source) and source != self and source.get("faction") != "survivor" \
			and source.get("alive") != null and source.has_method("cell") and not source in world.allies:
		hit_by = source
		hit_t = Game.time
	if npc_kind != "" and source != null and is_instance_valid(source) and source != self:
		npc["hit_by"] = source
		npc["hit_t"] = Game.time
		if npc_kind == "neutral" and alive and source.get("faction") == "survivor":
			world.npc_turns_hostile(self)   # attacked by one of yours: they fight back
	super.take_damage(amount, source)
	if alive and amount > 0.0:
		Traits.on_hurt(self)   # High Adrenaline


var _flee_to := Vector2i(-1, -1)


## Standing in acid or fire: step out to the nearest safe tile first.
var _dodge_t := 0.0
var _dodge_dir := Vector2.ZERO
var _dodge_check := 0.0


## A vehicle coming at them: out of the way, sideways.
func _dodge_vehicles(dt: float) -> bool:
	if _dodge_t > 0.0:
		_dodge_t -= dt
		job_text = tr("Getting out of the way")
		var before := position
		move_with_collision(_dodge_dir * tiles_per_sec() * T() * 1.2 * dt)
		moving = true
		if position.distance_to(before) < 0.01:
			_dodge_dir = -_dodge_dir   # a wall that side: the other way
		return true
	_dodge_check -= dt
	if _dodge_check > 0.0:
		return false
	_dodge_check = 0.2
	for vh in world.vehicles:
		if absf(vh.v) < 1.0 or vh.riders.has(self) or vh == dragging:
			continue
		var away: Vector2 = vh.danger_to(position, 1.5)
		if away != Vector2.ZERO:
			_dodge_dir = away
			_dodge_t = 0.8
			if sleeping:
				sleeping = false
				world.release_bed(self)
			clear_path()
			return true
	return false


var _flee_path := false


func _flee_hazard(dt: float) -> bool:
	var map = world.map
	var c := cell()
	if not map.is_hazard(c):
		_flee_to = Vector2i(-1, -1)
		if _flee_path:
			_flee_path = false
			clear_path()
		return false
	if _flee_to.x < 0 or map.is_hazard(_flee_to) or not map.passable_s(_flee_to):
		_flee_to = Vector2i(-1, -1)
		var bd := INF
		for r in range(1, 6):
			for oy in range(-r, r + 1):
				for ox in range(-r, r + 1):
					if max(abs(ox), abs(oy)) != r:
						continue
					var n := c + Vector2i(ox, oy)
					if map.in_bounds(n) and map.passable_s(n) and not map.is_hazard(n) and map.move_cost(n) > 0:
						var d := Vector2(ox, oy).length()
						if d < bd and map.los(c, n):
							bd = d
							_flee_to = n
			if _flee_to.x >= 0:
				break
		if _flee_to.x < 0:
			return false
	if sleeping:
		sleeping = false
		world.release_bed(self)
	var what := "fire" if world.fields.has(c, "fd_fire") else "acid"
	job_text = tr("Getting out of the %s") % what
	# straight out; caught on a corner (a survivor stood in the
	# acid until they died), round it by a path
	if _flee_path:
		if follow_path(dt) or at_path_end():
			_flee_path = false
		moving = true
		return true
	var to: Vector2 = map.center(_flee_to) - position
	var before := position
	move_with_collision(to.normalized() * min(to.length(), tiles_per_sec() * T() * dt))
	if position.distance_to(before) < 0.01:
		_flee_path = set_path(_flee_to, map.astar_s, true)
		if not _flee_path:
			_flee_to = Vector2i(-1, -1)   # (somewhere else next time)
	moving = true
	return true


func _ai_tick(dt: float) -> void:
	if _flee_hazard(dt):
		return
	if _dodge_vehicles(dt):
		return
	if departing:
		if job == null and in_vehicle == null:
			# (their way out was interrupted: on they go, on foot)
			job = Jobs.LeaveJob.new(world.arrival_cell())
			job_text = job.label
		_job_tick(dt)
		return
	if sleeping and world.emergency:
		_cancel_job()
		sleeping = false
		world.release_bed(self)
	if sleeping:
		moving = false
		_job_tick(dt)
		return
	# a direct order (from the right-click menu) comes first: no stopping
	# to fight on the way
	if job != null and job.kind == "order":
		target = null
		aim_level = move_toward(aim_level, 0.0, dt)
		_job_tick(dt)
		return
	think_t -= dt
	if think_t <= 0.0:
		think_t = 0.25
		var _pt := Prof.td()
		target = _pick_target()
		Prof.add("s.target", _pt)
	if target != null and (not is_instance_valid(target) or not target.alive):
		target = null
	var combat_mode: bool = (world.horde_active and priorities.get("combat", 0) > 0) or order != "" or world.emergency or focus != null
	var _pf := Prof.td()
	if target != null and _fight(dt, combat_mode):
		Prof.add("s.fight", _pf)
		if job == null and job_think < 0.2:
			# (back to work after the fight a moment apart: the last zombie
			# falling had everyone look for work the same tick, a lag spike)
			job_think = randf_range(0.2, 1.5)
		return
	Prof.add("s.fight", _pf)
	aim_level = move_toward(aim_level, 0.0, dt)
	if job != null and job.kind == "order":
		_job_tick(dt)
		return
	if combat_mode:
		# bleeding, and no one to fight close by: patch up first (a bandage
		# takes seconds; bleeding at a post through a long fight kills)
		if effects.has("bleed") and in_vehicle == null and not _enemy_within(6.0) and Game.time - hit_t > 30.0:
			if job == null or job.kind != "need":
				if job != null:
					_cancel_job()
				var med: Array = Needs.wanted_medicine(self)
				var src: Dictionary = world.needs.find_item_source(self, med) if not med.is_empty() else {}
				if not src.is_empty():
					job = world.needs._consume("treat", src, self)
					if job != null:
						job_text = job.label
			if job != null:
				_job_tick(dt)
				return
		if job != null:
			_cancel_job()
		var _ph := Prof.td()
		_hold_post(dt)
		Prof.add("s.post", _ph)
		return
	_job_tick(dt)


var _arms_chk := randf() * 0.5    # (spread out, as _needs_acc)


## A monster that's a threat, or a hostile (a bandit), this close.
func _enemy_within(tiles: float) -> bool:
	var r := tiles * T()
	for m in world.monsters:
		if m.alive and m.is_threat() and m.position.distance_to(position) < r:
			return true
	for h in world.hostiles:
		if is_instance_valid(h) and h.alive and h.position.distance_to(position) < r:
			return true
	return false


## The stance in effect: "hold position" keeps even the aggressive in place.
func cur_stance() -> String:
	if stance == "aggressive" and order == "stay":
		return "defensive"
	return stance


## Whoever hurt one of the outpost lately (two minutes), nearest first,
## if they can see them; null if none or they'd rather run.
func _attacker_in_sight():
	if cur_stance() == "flee" or (not may_shoot() and hp < max_hp * 0.4):
		return null   # (badly hurt with only a blade: they back off, see _fight)
	var best = null
	var bd := SIGHT_TILES * T()
	for o in world.survivors:
		var a = o.hit_by
		if a == null or not is_instance_valid(a) or not a.alive or Game.time - float(o.hit_t) > 120.0:
			continue
		if o != self and not (world.horde_active or world.emergency):
			continue   # (a friend's fight, at work: not theirs unless the base is under attack)
		var d: float = a.position.distance_to(position)
		if d < bd and world.map.los(cell(), a.cell()):
			bd = d
			best = a
	return best


func _pick_target():
	if focus != null:
		if is_instance_valid(focus) and focus.alive:
			return focus
		focus = null
	# hurting them or a friend, in sight: them first (but the fleeing run;
	# one by one, a gunman shoots a knife-armed outpost down)
	var att = _attacker_in_sight()
	if att != null:
		return att
	var r := engage_range()
	match cur_stance():
		"aggressive":
			r = max(r, SIGHT_TILES)    # anything in sight
		"flee":
			r = 8.0
		_:
			if not may_shoot():
				r = max(1.6, melee_reach() + 0.4)
				if world.horde_active or world.emergency:
					r = max(r, 4.0)   # (in a fight at the base: a friend fighting a few steps away gets help)
	if cur_stance() != "flee" and auto_grenade and _has_grenade():
		r = max(r, 10.0)   # in grenade range
	# the aggressive also go for animals in range (hunting); the others only
	# for those attacking
	return world.nearest_monster(position, r * T(), cell(), cur_stance() == "aggressive")


## A path to the target they're after, found again when it has moved off
## the end of it, but not more than a few times a second (it moves every
## step: with a dozen chasing, finding every path again every tick was the
## lag spikes in big fights).
var _chase_t := 0.0
func _chase_path(dt: float) -> void:
	_chase_t -= dt
	var tc: Vector2i = target.cell()
	if at_path_end() or (path_goal != tc and _chase_t <= 0.0 and (path_goal.x < 0 or Vector2(path_goal - tc).length() > 1.5 or Vector2(tc - cell()).length() < 4.0)):
		_chase_t = 0.35 + randf() * 0.15
		var _pp := Prof.td()
		set_path(tc, world.map.astar_s, true)
		Prof.add("f.path", _pp)


func _has_grenade() -> bool:
	for it in inventory:
		if Throwing.is_grenade(it.id):
			return true
	return false


func _fight(dt: float, combat_mode: bool) -> bool:
	# a target on a floor below is seen (and shot) where it shows from up here
	var below: bool = world.map.has_levels() and world.level_of(target) != world.level_of(self)
	var tpos: Vector2 = world.view_pos(target, world.level_of(self)) if below else target.position
	if below and not world.seen_from_above(target, world.level_of(self)):
		return false
	var d: float = position.distance_to(tpos) / T()
	if has_gun() and not controlled:
		# on their own they fire the gun itself (not its melee or underbarrel mode)
		var gm := gun_mode()
		if gm.melee or gm.ub != "":
			Gunmods.set_mode_where(wielded(), func(x): return not x.melee and x.ub == "")
	var _fw := Prof.td()
	# (what's best to hold is looked at twice a second, not every
	# tick: going through the pack and the holsters was a fifth of a fight)
	_arms_chk -= dt
	var arms_now: bool = _arms_chk <= 0.0
	if arms_now:
		_arms_chk = 0.5
	if arms_now and is_ranged() and not can_shoot() and not controlled:
		_auto_wield()   # out of ammo: switch to the best melee weapon (or more ammo, if picked up)
	_fw = Prof.add("f.wield", _fw)
	if arms_now and not controlled and attack_cd <= 0.0 and Holsters.draw_better(self):
		Prof.add("f.holster", _fw)
		return true     # from a sling, holster or sheath (it takes a moment)
	Prof.add("f.holster", _fw)
	var st_ := cur_stance()
	if st_ == "flee":
		if d < 8.0:
			_flee(target, dt)
			return true
		return false
	var hurt: bool = hp < max_hp * (0.35 if combat_mode else 0.6)
	if hurt and not may_shoot() and d < 5.0 and not below:
		_flee(target, dt)
		return true
	# a grenade into a crowd
	throw_cd -= dt
	if throw_cd <= 0.0 and attack_cd <= 0.0 and not below:
		throw_cd = 1.0
		var _pt := Prof.td()
		var gid: String = Throwing.ai_wants(world, self, target)
		Prof.add("f.grenade", _pt)
		if gid != "":
			# switch to the grenade, throw it, switch back (each switch takes a moment)
			var prev: Dictionary = wielded()
			for i in inventory.size():
				if inventory[i].id == gid:
					wield = i
					break
			if Throwing.throw_wielded(world, self, target.cell()):
				throw_cd = 8.0
				attack_cd += 1.2
				job_text = tr("Throwing ") + Content.item_name(gid)
				var k: int = inventory.find(prev) if not prev.is_empty() else -1
				if prev.has("bionic"):
					wield = Bionics.BIO_WIELD   # (back to the bionic weapon)
				elif k >= 0:
					wield = k
				else:
					_auto_wield()
				return true
			var k2: int = inventory.find(prev) if not prev.is_empty() else -1
			wield = Bionics.BIO_WIELD if prev.has("bionic") else k2
	# bionics in a fight: a burst when crowded (flashbang, shockwave,
	# resonator), and a bionic gun (finger laser...) when there's no gun
	if not bionics.is_empty() and (not controlled or not has_gun()) and attack_cd <= 0.0 and not below:   # (yours too, when you attack with no gun in hand)
		if _bionic_fight(d):
			return true
	if may_shoot() and st_ == "aggressive" and d > engage_range() and not below:
		# out of range: close in until it is
		job_text = tr("Closing in")
		_chase_path(dt)
		follow_path(dt)
		return true
	if may_shoot() and d > engage_range():
		return false
	if may_shoot():
		var w := active_gun()
		if _burst_left > 0:
			aim_angle = (tpos - position).angle()
			_burst_tick(dt)
			return true
		if int(w.loaded) <= 0:
			if reload_t <= 0.0:
				start_reload()
			job_text = tr("Reloading")
			moving = false
			return true
		if reload_t > 0.0:
			return true
		aim_angle = (tpos - position).angle()
		facing_left = cos(aim_angle) < 0.0
		aim_level = move_toward(aim_level, 0.8, dt * aim_rate() * 1.08)
		job_text = tr("Shooting")
		moving = false
		var _pl := Prof.td()
		if attack_cd <= 0.0 and aim_level > 0.4 and world.line_of_fire_clear(self, target):
			_pl = Prof.add("f.lineoffire", _pl)
			_pull_trigger()
			Prof.add("f.shoot", _pl)
			_after_ai_shot()
		else:
			Prof.add("f.lineoffire", _pl)
		return true
	if below:
		# one floor apart: a blow at half reach (over a roof edge, say)
		if world.melee_need(self, target) > melee_reach():
			return false
		job_text = tr("Fighting")
		moving = false
		face_toward(tpos)
		if attack_cd <= 0.0:
			attack_cd = melee_delay()
			Combat.melee(world, self, target)
		return true
	if d <= melee_reach():
		job_text = tr("Fighting")
		moving = false
		face_toward(target.position)
		if attack_cd <= 0.0:
			attack_cd = melee_delay()
			var _pm := Prof.td()
			Combat.melee(world, self, target)
			Prof.add("f.melee", _pm)
		return true
	# the defensive close in too on one a few steps off in a fight at the
	# base, and on whoever is hurting them
	if st_ == "aggressive" or (st_ != "flee" and ((combat_mode and d <= 4.5) or target == _attacker_in_sight())):
		job_text = tr("Charging")
		_chase_path(dt)
		if not follow_path(dt):
			return true
		step_to(target.position, dt)
		return true
	return false


## Badly hurt and unarmed: back off toward the middle of the base.
func _flee(from, dt: float) -> void:
	job_text = tr("Fleeing")
	if job != null:
		_cancel_job()
	var away: Vector2 = (position - from.position).normalized()
	var home: Vector2 = (world.map.center(world.base_center) - position).normalized()
	var dir := (away * 0.7 + home * 0.3).normalized()
	var goal: Vector2i = world.map.nearest_passable(cell() + Vector2i(roundi(dir.x * 6.0), roundi(dir.y * 6.0)))
	if at_path_end() or path_goal.distance_to(goal) > 3:
		set_path(goal, world.map.astar_s, true)
	follow_path(dt)


func _hold_post(dt: float) -> void:
	var post := cell()
	working = false
	if order == "follow" and Game.controlled != null and is_instance_valid(Game.controlled):
		job_text = tr("Following %s") % Game.controlled.sname
		# the leader got into a vehicle: in after them, if there's a seat
		var lv = Game.controlled.in_vehicle
		if lv != null and is_instance_valid(lv) and lv.get("turret_cpu") == null and Game.controlled.get("turret_cpu") == null and Game.controlled.get("autopilot_cpu") == null and lv.free_seat(false) >= 0 and absf(lv.v) < 1.5 \
				and position.distance_to(lv.center_point()) < T() * 25.0:
			give_order(Jobs.VehicleUseJob.new(lv, "board"))
			order = "follow"   # (still following, once aboard)
			return
		var dist: float = position.distance_to(Game.controlled.position) / T()
		if dist < 2.5:
			moving = false
			return
		post = Game.controlled.cell()
	elif order == "stay":
		job_text = tr("Holding position")
		post = stay_cell
	elif defense_cell.x >= 0:
		job_text = tr("Defending")
		post = defense_cell
	else:
		job_text = tr("On guard")
		moving = false
		return
	post_repath -= dt
	if cell() == post:
		step_to(world.map.center(post), dt)
		moving = false
		return
	if path_goal != post or post_repath <= 0.0:
		post_repath = 1.0
		set_path(post, world.map.astar_s, true)
	follow_path(dt)


func _job_tick(dt: float) -> void:
	# reading to pass the time stops as soon as there's work to do
	if job != null and job.get("idle_read") == true:
		_idle_chk -= dt
		if _idle_chk <= 0.0:
			_idle_chk = 2.0
			var w = world.needs.find_job(self)
			if w != null and w.kind == "relax":
				w.finish(self, Jobs.FAILED)   # another book or a stroll: keep this one
				w = null
			if w == null and world.needs.slot(self) != "B":
				w = world.jobs.find_job(self)
			if w != null:
				_cancel_job()
				job = w
				job_think = 0.6
	if job != null and not job.kind in ["need", "sleep", "relax", "order", "leave"] and job_think <= 0.0:
		job_think = 1.0
		if world.needs.urgent(self):
			_cancel_job()
	elif job != null:
		job_think -= dt
	if job == null:
		working = false
		job_think -= dt
		if job_think > 0.0:
			if not at_path_end():
				follow_path(dt)
			else:
				moving = false
			return
		job_think = 0.6
		# something you told them to do comes before breaks and bedtime
		# (not before real hunger, thirst or exhaustion)
		var _pj := Prof.td()
		if forced != null and not world.needs.urgent(self):
			job = world.jobs.forced_job(self)
		if job == null:
			job = world.needs.find_job(self)
		Prof.add("s.needjob", _pj)
		_pj = Prof.td()
		if job == null:
			job = world.jobs.find_job(self)
		Prof.add("s.findjob", _pj)
		# nothing to do: take a break (read something useful, sit down,
		# stand about) and check for work again every few seconds
		if job == null and idle_t <= 0.0 and world.mode == "base":
			job = world.needs.break_job(self, randf() < 0.5)
			if job != null:
				job.idle_read = true
			else:
				idle_t = randf_range(2.0, 5.0)   # (nowhere to go: try again in a bit)
		if job == null:
			idle_t -= 0.6
			if idle_t <= 0.0 and world.mode != "base":
				idle_t = randf_range(4.0, 9.0)
				var c: Vector2i = world.base_center + Vector2i(randi_range(-7, 7), randi_range(-5, 5))
				if world.map.passable_s(c):
					job = Jobs.IdleJob.new(c)
			if job == null:
				job_text = tr("Idle")
				return
	var _ps := Prof.td()
	doing = false
	var r: int = job.step(self, dt)
	if Prof.on:
		Prof.add("s.job." + str(job.kind), _ps)
	job_text = job.label
	if r != Jobs.RUNNING:
		# (what failed and why, for the log; orders always, other
		# jobs once a minute each so it isn't flooded)
		if r == Jobs.FAILED:
			var jk := "%s|%s" % [sname, job.label]
			if job.kind == "order" or Game.time - float(_fail_logged.get(jk, -1e9)) > 3600.0:
				_fail_logged[jk] = Game.time
				var tgt := ""
				var jd = job.get("d")
				if typeof(jd) == TYPE_DICTIONARY and jd.has("cell"):
					tgt = " on %s" % str(jd.cell)
				Game.dlog("job", "%s: \"%s\" (%s) failed at %s%s, step %d" % [sname, job.label, job.kind, str(cell()), tgt, job.phase])
		var was_order: bool = job.kind == "order"
		var used_tools: bool = job.get("fetch") != null and r == Jobs.DONE
		job.finish(self, r)
		job = null
		end_use()
		job_think = 0.1 if r == Jobs.DONE else 0.8
		if used_tools:
			tool_used_t = Game.time
		if was_order and paused_job != null:
			job = paused_job      # back to what they were doing
			paused_job = null
			clear_path()
			job_text = job.label
		elif not carrying.is_empty() and paused_job == null:
			drop_carrying()   # nothing left that needs it: put it down (haulers take it on)


## Walks toward a cell. MOVING / ARRIVED / FAILED (Jobs constants).
func go_to(c: Vector2i, dt: float) -> int:
	if cell() == c:
		if step_to(world.map.center(c), dt):
			moving = false
			return Jobs.ARRIVED
		return Jobs.MOVING
	if path_goal != c or at_path_end():
		if not set_path(c, world.map.astar_s) or path.is_empty():
			return Jobs.FAILED
		no_progress_t = 0.0
		last_progress_pos = position
	follow_path(dt)
	# stuck detection
	no_progress_t += dt
	if no_progress_t > 1.5:
		if position.distance_to(last_progress_pos) < T() * 0.3:
			clear_path()
			return Jobs.FAILED
		no_progress_t = 0.0
		last_progress_pos = position
	return Jobs.MOVING


func display_angle() -> float:
	if sleeping and alive:
		return PI / 2.0
	return death_angle


func die() -> void:
	Game.dlog("survivor", "%s died: %s, at %s%s" % [sname, death_cause if death_cause != "" else "killed", str(cell()), (" (in %s)" % world.site.get("loc", {}).get("name", "")) if world != null and not world.site.is_empty() else ""])
	if death_cause != "" :
		Game.note("combat", tr("%s died of %s.") % [sname, death_cause], Color(1.0, 0.3, 0.3))
	sleeping = false
	super.die()
	Sound.play("clean_up_at_end", "death_m" if male else "death_f", position)
	_cancel_job()
	for it in inventory + worn + Holsters.contents(self):
		var x: Dictionary = it.duplicate() if it.has("holstered") else it
		x.erase("holstered")
		world.map.add_item(cell(), x)
	inventory.clear()
	worn.clear()
	wield = -1
	world.on_survivor_died(self)


## What's the matter with them, as the tileset's effect overlays show it:
## their effects (bleeding, asleep, soaked...), stunned or downed.
func effect_overlays() -> Array:
	var out: Array = []
	for eid in effects:
		_effect_overlay(out, str(eid))
	if sleeping and not effects.has("sleep"):
		_effect_overlay(out, "sleep")
	if stun_t > 0.0 and not effects.has("stunned") and not effects.has("downed"):
		_effect_overlay(out, "stunned")
	return out


## Clothing and wielded-item overlays, as CBN tilesets layer them.
var _look_ids: Array = []


func _draw_overlays(center: Vector2, mod: Color) -> void:
	var ts = Content.tileset
	var ang := display_angle()
	for sid in overlay_ids():
		ts.draw_actor(self, sid, center, ang, facing_left, mod, body_size())


## CBN body_size mutations (Large, Huge, Small, Tiny): drawn bigger or smaller.
const BODY_SIZES := {"TINY": 0.75, "SMALL": 0.875, "LARGE": 1.125, "HUGE": 1.25}   # (whole pixels at 16 px a tile)
var _size_key := -1
var _size := 1.0


func body_size() -> float:
	var h: int = traits.hash()
	if h != _size_key:
		_size_key = h
		_size = 1.0
		for t in traits:
			var bs := str(Traits.data(str(t)).get("body_size", ""))
			if BODY_SIZES.has(bs):
				_size = BODY_SIZES[bs]
	return _size


## The overlay sprites drawn over them (look, clothes, what they hold), in
## order; also used for their portrait in the survivor list.
func overlay_ids() -> Array:
	var ts = Content.tileset
	var g := "male" if male else "female"
	# their look first (skin, hair, beard: CBN mutation overlays), clothes over it
	if _look_ids.is_empty() and not appearance.is_empty():
		_look_ids = Traits.overlay_ids(appearance + (["ALBINO"] if traits.has("ALBINO") else []))
	# which overlay sprites they have is worked out when what
	# they wear or hold changes, not every frame (two lookups an item)
	var w := hands_item()
	if w.is_empty():
		w = wielded()
	var key: Array = [g, _look_ids.size(), worn.size(), w.get("id", "") if not sleeping else "", Content.tileset_name, traits.hash(), mut_active.hash(), bionics.size()]
	for it in worn:
		key.append(it.id)
	for b in bionics:
		key.append(b.get("on", false))
	if key != _ov_key:
		_ov_key = key
		_ov_ids = []
		for oid in _look_ids:
			_ov_add(ts, ["overlay_%s_%s" % [g, oid], "overlay_" + oid])
		# mutations and bionics over their look, under their clothes (CBN
		# overlay_mutation_<id>, _active_<id> while on; in CBN's overlay_order)
		for oid in _mod_overlay_ids():
			var plain: String = oid.replace("mutation_active_", "mutation_")
			_ov_add(ts, ["overlay_%s_%s" % [g, oid], "overlay_" + oid, "overlay_%s_%s" % [g, plain], "overlay_" + plain])
		for it in worn:
			_ov_add(ts, _ov_choices(g, "worn", it.id))
		if not w.is_empty() and not sleeping:
			_ov_add(ts, _ov_choices(g, "wielded", w.id))
	return _ov_ids


## Their mutations' and bionics' overlay ids ("mutation_<id>",
## "mutation_active_<id>" while on), in drawing order.
func _mod_overlay_ids() -> Array:
	var ids: Array = []
	for t in traits:
		if not Traits.is_appearance(str(t)):
			ids.append([str(t), mut_active.has(t)])
	for b in bionics:
		ids.append([str(b.id), bool(b.get("on", false))])
	ids.sort_custom(func(a, b2): return int(Content.overlay_order.get(a[0], 9999)) < int(Content.overlay_order.get(b2[0], 9999)))
	return ids.map(func(e): return "mutation_" + ("active_" if e[1] else "") + e[0])


## The sprites to try for an item worn or held: its own, then what it
## looks like (CBN looks_like: a power armour helmet switched on is drawn
## as the one switched off).
static func _ov_choices(g: String, how: String, id: String) -> Array:
	var out: Array = []
	var cur := id
	for i in 6:
		if cur == "" or out.has("overlay_%s_%s" % [how, cur]):
			break
		out.append("overlay_%s_%s_%s" % [g, how, cur])
		out.append("overlay_%s_%s" % [how, cur])
		cur = Content.looks_like(cur)
	return out


var _ov_key: Array = []
var _ov_ids: Array = []


func _ov_add(ts, choices: Array) -> void:
	for c in choices:
		if ts.has_tile(c):
			_ov_ids.append(c)
			return


func _draw_extra() -> void:
	super._draw_extra()
	if not alive:
		return
	if reload_t > 0.0:
		draw_string(ThemeDB.fallback_font, Vector2(-T() * 0.6, -T() * 0.75), "reloading", HORIZONTAL_ALIGNMENT_LEFT, -1, 8, Color(1, 1, 0.6))
	if npc_kind != "" or hostile:
		# not one of yours: a ring under them, red for hostile, yellow for a stranger
		var col := Color(1.0, 0.3, 0.25, 0.85) if hostile else Color(1.0, 0.85, 0.3, 0.85)
		draw_arc(Vector2(0, T() * 0.15), T() * 0.42, 0, TAU, 16, col, 1.2)
		if npc_kind == "neutral":
			draw_string(ThemeDB.fallback_font, Vector2(-T() * 0.12, -T() * 0.7), "?", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, col)
	if sleeping:
		var zt := fmod(Time.get_ticks_msec() / 900.0, 1.0)
		draw_string(ThemeDB.fallback_font, Vector2(T() * 0.25, -T() * (0.4 + 0.3 * zt)), "z", HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color(0.8, 0.9, 1, 1.0 - zt))
	if world.selected == self or controlled or self in world.group_sel:
		draw_arc(Vector2(0, T() * 0.15), T() * 0.45, 0, TAU, 20, Color(0.5, 0.85, 1.0, 0.9) if controlled else Color(1, 1, 1, 0.8), 1.0)
