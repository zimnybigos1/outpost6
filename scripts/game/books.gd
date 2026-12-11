## Books and recipe knowledge (CBN BOOK items and recipe autolearn / book_learn).
##
## A recipe is known to the colony when:
##   - it was memorized from a book someone read, or
##   - it autolearns (`autolearn`: true or a list of skill levels) and a
##     survivor has the skills (recipes with neither key count as autolearn), or
##   - a book that teaches it (`book_learn`) is in the base and a survivor has
##     the skill level the book asks for (as in BN, crafting from the open book).
## Reading (free time, breaks, or an order) trains the book's skill up to its
## `max_level`, gives `fun` as morale and memorizes its recipes.
extends RefCounted

const Units = preload("res://scripts/core/units.gd")

static var _book_recipes := {}   # book id -> [[recipe id, level]]


static func is_book(id: String) -> bool:
	return str(Content.item(id).get("type", "")) == "BOOK"


static func book_skill(id: String) -> String:
	var s := str(Content.item(id).get("skill", ""))
	return s if Content.skills.has(s) else ""


static func book_time_s(id: String) -> float:
	return Units.time_s(Content.item(id).get("time", "20 m"))


static func book_recipes(id: String) -> Array:
	if _book_recipes.is_empty():
		_book_recipes["__built"] = []
		for rid in Content.recipes:
			var bl = Content.recipes[rid].get("book_learn", null)
			var entries: Array = []
			if typeof(bl) == TYPE_ARRAY:
				entries = bl
			elif typeof(bl) == TYPE_DICTIONARY:
				for k in bl:
					entries.append([k, bl[k].get("skill_level", 0) if typeof(bl[k]) == TYPE_DICTIONARY else 0])
			for e in entries:
				if typeof(e) == TYPE_ARRAY and e.size() >= 1:
					var b := str(e[0])
					if not _book_recipes.has(b):
						_book_recipes[b] = []
					_book_recipes[b].append([rid, int(e[1]) if e.size() > 1 else 0])
	return _book_recipes.get(id, [])


## Books in the base (on the ground, not locked away) and carried, {id: true}.
static func books_available(world) -> Dictionary:
	var out := {}
	for i in world.map.items:
		for it in world.map.items[i]:
			if is_book(it.id):
				out[it.id] = true
	for s in world.survivors:
		for it in s.inventory:
			if is_book(it.id):
				out[it.id] = true
	return out


static var _bs := {}
static var _bs_frame := -1


## Best level of a skill in the colony (cached for the current frame).
static func _best_skill(world, sk: String) -> int:
	var f := Engine.get_process_frames()
	if f != _bs_frame:
		_bs_frame = f
		_bs.clear()
	if _bs.has(sk):
		return _bs[sk]
	var b := 0
	for s in world.survivors:
		b = max(b, int(s.skill(sk)))
	_bs[sk] = b
	return b


## Why a recipe is unknown ("" if known). `books` = books_available(world).
static func unknown_reason(world, rid: String, books: Dictionary) -> String:
	if world.known_recipes.has(rid):
		return ""
	var r: Dictionary = Content.recipes.get(rid, {})
	var al = r.get("autolearn", null)
	var bl = r.get("book_learn", null)
	var sk := str(r.get("skill_used", ""))
	var diff := int(r.get("difficulty", 0))
	# autolearn (or no learning info at all): enough skill in the group
	if (typeof(al) == TYPE_BOOL and al) or (al == null and bl == null):
		if sk == "" or _best_skill(world, sk) >= diff:
			return ""
	elif typeof(al) == TYPE_ARRAY:
		var ok := true
		for a in al:
			if typeof(a) == TYPE_ARRAY and a.size() >= 2 and _best_skill(world, str(a[0])) < int(a[1]):
				ok = false
		if ok:
			return ""
	# from a book in the base
	var teach: PackedStringArray = []
	var entries: Array = []
	if typeof(bl) == TYPE_ARRAY:
		entries = bl
	elif typeof(bl) == TYPE_DICTIONARY:
		for k in bl:
			entries.append([k, 0])
	for e in entries:
		if typeof(e) != TYPE_ARRAY or e.is_empty():
			continue
		var b := str(e[0])
		var lvl := int(e[1]) if e.size() > 1 else 0
		if books.has(b) and (sk == "" or _best_skill(world, sk) >= lvl):
			return ""
		teach.append(Content.item_name(b))
	var why: PackedStringArray = []
	if not (typeof(al) == TYPE_BOOL and not al) and sk != "":
		why.append("%s %d" % [Content.tr_name(Content.skills.get(sk, {}).get("name", sk)), diff])
	if teach.size() > 0:
		why.append(Lang.t("a book: ") + ", ".join(teach.slice(0, 3)) + (" ..." if teach.size() > 3 else ""))
	return Lang.t("Unknown. Learn it from ") + (Lang.t(" or ").join(why) if why.size() > 0 else Lang.t("a teacher")) + "."


static func known(world, rid: String, books = null) -> bool:
	if world.known_recipes.has(rid):
		return true
	if books == null:
		books = books_available(world)
	# the same rules as unknown_reason, without building the explanation
	var r: Dictionary = Content.recipes.get(rid, {})
	var al = r.get("autolearn", null)
	var bl = r.get("book_learn", null)
	var sk := str(r.get("skill_used", ""))
	if (typeof(al) == TYPE_BOOL and al) or (al == null and bl == null):
		if sk == "" or _best_skill(world, sk) >= int(r.get("difficulty", 0)):
			return true
	elif typeof(al) == TYPE_ARRAY:
		var ok := true
		for a in al:
			if typeof(a) == TYPE_ARRAY and a.size() >= 2 and _best_skill(world, str(a[0])) < int(a[1]):
				ok = false
		if ok:
			return true
	if books.is_empty():
		return false
	if typeof(bl) == TYPE_ARRAY:
		for e in bl:
			if typeof(e) == TYPE_ARRAY and not e.is_empty() and books.has(str(e[0])) and (sk == "" or _best_skill(world, sk) >= (int(e[1]) if e.size() > 1 else 0)):
				return true
	elif typeof(bl) == TYPE_DICTIONARY:
		for k in bl:
			if books.has(str(k)):
				return true
	return false


## A book worth reading for this survivor (skill gain, else fun), with where it is.
static func pick(world, s) -> Dictionary:
	var best := {}
	if not load("res://scripts/game/traits.gd").can_read(s):
		return best   # Illiterate
	var best_score := 0.0
	for i in world.map.items:
		if world.map.restricted.has(i):
			continue
		var c: Vector2i = world.map.cell_of_idx(i)
		for it in world.map.items[i]:
			if not is_book(it.id) or world.map.free_at(c, it.id) <= 0:
				continue
			var o := Content.item(it.id)
			var sk := book_skill(it.id)
			var score := 0.0
			if sk != "":
				var lvl: int = int(s.skill(sk))
				if lvl >= int(o.get("required_level", 0)) and lvl < int(o.get("max_level", 0)):
					score = 10.0 + float(int(o.max_level) - lvl) * 3.0
			if Content.num(o.get("fun", 0)) > 0.0:
				score += Content.num(o.get("fun", 0)) * 1.5
			if s.iq < int(o.get("intelligence", 0)) - 2:
				score *= 0.3
			score -= Vector2(c - s.cell()).length() * 0.05
			if score > best_score:
				best_score = score
				best = {"cell": c, "id": it.id}
	return best


## Progress from reading `secs` of game time.
static func read_tick(_world, s, id: String, secs: float) -> void:
	var o := Content.item(id)
	var sk := book_skill(id)
	var speed: float = clamp(1.0 + 0.1 * (s.iq - int(o.get("intelligence", 8))), 0.4, 1.6)
	speed /= load("res://scripts/game/traits.gd").read_time_mult(s)   # Fast / Slow Reader, Far-Sighted without glasses
	if sk != "" and int(s.skill(sk)) < int(o.get("max_level", 0)) and int(s.skill(sk)) >= int(o.get("required_level", 0)):
		# one CBN reading session ("time") is worth a good chunk of practice
		s.practice(sk, secs / max(60.0, book_time_s(id)) * 30.0 * speed)


## After a session: memorize the book's recipes the reader is skilled enough for.
static func finish_session(world, s, id: String, _secs: float) -> void:
	var o := Content.item(id)
	var fun: float = load("res://scripts/game/traits.gd").book_fun(s, Content.num(o.get("fun", 0)))   # Bookworm
	if fun > 0.0:
		Needs().add_morale(s, "morale_book", fun * 2.0, 4.0)
	var learned: PackedStringArray = []
	for e in book_recipes(id):
		var rid: String = e[0]
		var sk := str(Content.recipes[rid].get("skill_used", ""))
		if world.known_recipes.has(rid) or (sk != "" and s.skill(sk) < int(e[1])):
			continue
		world.known_recipes[rid] = true
		learned.append(Content.item_name(str(Content.recipes[rid].get("result", rid))))
	if learned.size() > 0:
		Game.note("skills", Lang.t("%s learned from the %s: %s.") % [s.sname, Content.item_name(id), ", ".join(learned.slice(0, 5)) + (Lang.t(" and %d more") % (learned.size() - 5) if learned.size() > 5 else "")], Color(0.6, 0.9, 1.0))


static func Needs():
	return load("res://scripts/game/needs.gd")
