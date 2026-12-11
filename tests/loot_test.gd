## The raid loot screen: taking, giving, dropping, search, sort and filters.
## With a display (xvfb) it also saves a screenshot.
## args: --outdir=/tmp
extends "res://tests/lib/test_case.gd"
const Locations = preload("res://scripts/game/locations.gd")
func run(main) -> void:
	var dir := "/tmp/shots"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--outdir="):
			dir = a.substr(9)
	var w = main.world
	w.horde.next_time = Game.time + 1e9
	var loc: Dictionary = {}
	for c in Locations.candidates():
		if str(c.name) == "house":
			loc = c.duplicate(true)
			break
	loc["distance_km"] = 10.0   # (close to home is picked over: out where a house still has plenty in it)
	var party: Array = [w.survivors[0], w.survivors[1]]
	for s in party:
		w.detach_survivor(s)
	main.start_expedition({"loc": loc, "members": party, "kind": "travel"})
	var sw = main.site_world
	for m in sw.monsters.duplicate():
		m.hp = 0.0
		m.die()
	sw.site.cleared = true
	if sw.fog != null:
		sw.fog.reveal_all = true   # (the loot list only has what the party has seen)
	Game.paused = true
	var hud = main.site_hud
	hud.open_loot()
	await get_tree().process_frame
	var lp = hud.popup.find_children("*", "VBoxContainer", true, false).filter(func(x): return x.has_method("take"))[0]
	var site: Dictionary = lp._site_items()
	check("site has loot", site.size() > 5, site.size())
	# pick a light, small item
	var pick := ""
	for id in site:
		if Content.item_weight_g(id) < 500 and Content.item_volume_ml(id, 1) < 300 and not Content.is_gun(id) and not load("res://scripts/game/supplies.gd").is_liquid(id):
			pick = id
			break
	var a = sw.survivors[0]
	var b = sw.survivors[1]
	check("a light, small item to move about", pick != "")
	var before: int = int(site.get(pick, {}).get("n", 0))
	var got: int = lp.take(pick, 1, b)
	check("take 1 to a chosen survivor", got == 1 and b.inventory.any(func(x): return x.id == pick), [pick, got])
	check("site count drops", int(lp._site_items().get(pick, {}).get("n", 0)) == before - 1)
	lp.give(b, a, pick, 1)
	check("give between survivors", a.inventory.any(func(x): return x.id == pick) and not b.inventory.any(func(x): return x.id == pick))
	lp.drop(a, pick, 1)
	await get_tree().process_frame
	check("drop puts it back on site", int(lp._site_items().get(pick, {}).get("n", 0)) == before and not a.inventory.any(func(x): return x.id == pick))
	lp.search.text = Content.item_name(pick, 1).substr(0, 5)
	var r: Array = lp._rows()
	check("search filters rows", r.size() >= 1 and r.size() < site.size(), r.size())
	lp.search.text = ""
	lp.hide_carried.button_pressed = true
	check("hide carried hides party items", lp._rows().all(func(x): return x.who == null))
	lp.hide_carried.button_pressed = false
	check("carried items listed", lp._rows().any(func(x): return x.who != null))
	lp.sort_key = "kg"
	lp.sort_desc = true
	var rr: Array = lp._rows()
	check("sort by weight", rr.size() < 2 or rr[0].kg >= rr[rr.size() - 1].kg)
	lp.sort_key = "value"
	lp.show_detail = true
	lp._refresh()
	for i in 10:
		await get_tree().process_frame
	if DisplayServer.get_name() != "headless":
		get_viewport().get_texture().get_image().save_png("%s/loot.png" % dir)
		print("[shot] loot")
	finish()
