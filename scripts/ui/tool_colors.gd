## Tool and quality lines for the crafting and building menus, coloured by
## where the tool is: green = lying in the base, yellow = only in a
## survivor's inventory, red = nowhere.
extends RefCounted

const Req = preload("res://scripts/core/requirements.gd")

const GREEN := "#9f9"
const YELLOW := "#ff6"
const RED := "#f99"


## {"base": {id: true}, "carried": {id: [names]}}
static func index(world) -> Dictionary:
	var base := {}
	for i in world.map.items:
		for it in world.map.items[i]:
			base[it.id] = true
	var carried := {}
	for s in world.survivors:
		for it in s.inventory + s.worn:
			if not carried.has(it.id):
				carried[it.id] = []
			if not s.sname in carried[it.id]:
				carried[it.id].append(s.sname.get_slice(" ", 0))
	# tools and qualities from furniture and terrain count anywhere on the map
	# (a lit fire, a forge, a boulder as anvil...), as they do for crafting
	var map_tools := {}
	if world.has_method("map_tools"):
		for t in world.map_tools():
			map_tools[str(t)] = true
	var map_q: Dictionary = world.map_qualities() if world.has_method("map_qualities") else {}
	# no fire burning, but a fireplace someone would light first
	var can_light := false
	if not map_tools.has("fire") and world.has_method("hearth_to_light"):
		for sv in world.survivors:
			if sv.alive and not sv.hostile:
				can_light = not world.hearth_to_light(sv).is_empty()
				break
	return {"base": base, "carried": carried, "map": map_tools, "map_q": map_q, "can_light": can_light}


static func _tool_state(idx: Dictionary, id: String) -> Array:
	if idx.base.has(id) or idx.get("map", {}).has(id):
		return [GREEN, ""]
	if id == "fire" and idx.get("can_light", false):
		return [YELLOW, Lang.t("fireplace to light")]
	if idx.carried.has(id):
		return [YELLOW, ", ".join(PackedStringArray(idx.carried[id]))]
	return [RED, ""]


static func _quality_state(idx: Dictionary, q: String, level: int) -> Array:
	var who: PackedStringArray = []
	if int(idx.get("map_q", {}).get(q, -999)) >= level:
		return [GREEN, Lang.t("on the map")]
	for id in idx.base:
		if int(Content.item_qualities(id).get(q, 0)) >= level:
			return [GREEN, Content.item_name(id)]
	for id in idx.carried:
		if int(Content.item_qualities(id).get(q, 0)) >= level:
			for n in idx.carried[id]:
				if not n in who:
					who.append(n)
	if who.size() > 0:
		return [YELLOW, ", ".join(who)]
	return [RED, ""]


## BBCode lines ("• Tool: ..."), one per requirement group.
## Every tool and quality group can be had (on the map, carried or at hand).
static func tools_ok(idx: Dictionary, tools: Array, qualities: Array) -> bool:
	for g in qualities:
		var ok := false
		for qd in g:
			if _quality_state(idx, str(qd.id), int(qd.level))[0] != RED:
				ok = true
				break
		if not ok:
			return false
	for g in tools:
		var ok := false
		for t in g:
			if _tool_state(idx, str(t[0]))[0] != RED:
				ok = true
				break
		if not ok and not g.is_empty():
			return false
	return true


static func tools_bbcode(world, tools: Array, qualities: Array, idx: Dictionary = {}) -> String:
	if idx.is_empty():
		idx = index(world)
	var txt := ""
	for g in qualities:
		var alts: PackedStringArray = []
		for qd in g:
			var st := _quality_state(idx, str(qd.id), int(qd.level))
			var note := ""
			if st[0] == YELLOW:
				note = Lang.t(" [color=#aa9](carried by %s)[/color]") % st[1]
			elif st[0] == GREEN and st[1] != "":
				note = " [color=#888](%s)[/color]" % st[1]
			# click: recipes for tools that have this quality (Q: search)
			alts.append("[url=quality:%s][color=%s]%s %d[/color][/url]%s" % [str(qd.id), st[0], Req.quality_name(str(qd.id)), int(qd.level), note])
		txt += "• " + Lang.t(" or ").join(alts) + "\n"
	for g in tools:
		var alts: PackedStringArray = []
		for t in g:
			var st := _tool_state(idx, str(t[0]))
			if t.size() >= 3 and st[0] == RED:
				continue   # a stand-in tool: only shown when you have one
			var note := ""
			if st[0] == YELLOW:
				note = (" [color=#aa9](%s)[/color]" % st[1]) if st[1] == Lang.t("fireplace to light") else (Lang.t(" [color=#aa9](carried by %s)[/color]") % st[1])
			alts.append("[url=item:%s][color=%s]%s[/color][/url]%s" % [t[0], st[0], Content.item_name(str(t[0])), note])
		txt += Lang.t("• Tool: ") + Lang.t(" or ").join(alts) + "\n"
	return txt
