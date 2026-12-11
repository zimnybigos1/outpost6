## How many items raid places get, at several distances (--key=KEY for one
## kind of place).
extends Node
const Locations = preload("res://scripts/game/locations.gd")
const ItemGroups = preload("res://scripts/core/itemgroups.gd")


func run(main) -> void:
	var w = main.world
	w.horde.next_time = Game.time + 1e9
	var want: Array = ["mansion", "house", "s_gas"]
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--key="):
			want = [a.substr(6)]
	var picks := {}
	for l in Locations.candidates():
		for k in want:
			if not picks.has(k) and str(l.get("key", "")).contains(k):
				picks[k] = l
	for k in want:
		if not picks.has(k):
			for l in Locations.candidates():
				if str(l.name).to_lower().contains(k):
					picks[k] = l
					break
	var party: Array = [w.survivors[0]]
	w.detach_survivor(party[0])
	for k in picks:
		for km in [1.0, 10.0, 30.0]:
			var loc: Dictionary = picks[k].duplicate(true)
			loc["distance_km"] = km
			main.start_expedition({"loc": loc, "members": party, "kind": "travel"})
			var sw = main.site_world
			var map = sw.map
			var tiles := 0
			var with_items := 0
			var stacks := 0
			var value := 0.0
			var ids := {}
			for i in map.ter.size():
				var c: Vector2i = map.cell_of_idx(i)
				if not map.passable_s(c) and not map.has_furn(c):
					continue
				if not map.indoors(c):
					continue
				tiles += 1
				if map.items.has(i) and not map.items[i].is_empty():
					with_items += 1
					stacks += map.items[i].size()
					for it in map.items[i]:
						value += Content.item_value(str(it.id), int(it.n))
						ids[str(it.id)] = ids.get(str(it.id), 0) + 1
			print("ITEMS %s @%.0f km: %d indoor tiles, %d with items (%.0f%%), %d stacks, $%.0f" % [loc.name, km, tiles, with_items, 100.0 * with_items / max(1, tiles), stacks, value / 100.0])
			var top: Array = ids.keys()
			top.sort_custom(func(a, b): return ids[a] > ids[b])
			print("   top: ", top.slice(0, 12).map(func(x): return "%s×%d" % [x, ids[x]]))
			main.end_expedition()
			w.expl.groups.clear()
			await get_tree().process_frame
			await get_tree().process_frame
	print("RESULT itemcensus done")
	get_tree().quit()
