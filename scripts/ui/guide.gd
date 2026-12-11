## How to play: the basics, short, one tab each. Opened from the
## main menu and with F1 (the help key) in game. Keys in the text are the
## player's own ({action} placeholders).
extends TabContainer

const UI = preload("res://scripts/ui/ui.gd")
const Keybinds = preload("res://scripts/core/keybinds.gd")

# tr-begin
const PAGES := [
	["Basics", [
		["The goal", "Keep your survivors alive. Build up the outpost, gather supplies and hold off what comes for you."],
		["Camera", "{move} to look around, the mouse wheel to zoom. {floor_up} and {floor_down} change the floor."],
		["Time", "{pause} pauses the game. {speed_1} to {speed_4} set the speed."],
		["Survivors", "Survivors work on their own. Click one to select it, right-click a tile to tell it what to do there."],
		["Taking control", "Press Control next to a survivor in the list to steer them yourself: {move} to move, right mouse button to aim, left to attack. {cancel} lets go."],
	]],
	["The Outpost", [
		["Tasks", "Decide who does what: fighting, building, crafting, farming, hauling."],
		["Building and crafting", "Pick something to build or craft. Survivors fetch the materials and do the work."],
		["Orders", "Mark things to mine, chop or harvest, and draw zones for storage, farming and parking."],
		["Needs", "Survivors need food, clean water, sleep and a bit of comfort. Storage shows how long your supplies will last."],
	]],
	["Outside", [
		["Exploration", "Send scouts to find places, then send a party to raid them for supplies. Farther places are more dangerous and have more loot."],
		["Threats", "Noise draws attention. Zombie hordes and bandits come more often the more attention you draw, and they get tougher over time."],
		["Vehicles", "Bring vehicles back to the outpost and have a mechanic repair and modify them."],
	]],
]
# tr-end


## The text with each {action} replaced by its key (Settings > Controls).
static func with_keys(text: String) -> String:
	var m := {"move": Keybinds.move_keys()}
	for e in Keybinds.ACTIONS:
		m[e[0]] = Keybinds.key(e[0])
	return text.format(m)


func _ready() -> void:
	custom_minimum_size = Vector2(620, 380)
	for p in PAGES:
		var sc := ScrollContainer.new()
		sc.name = p[0]
		sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		add_child(sc)
		var m := MarginContainer.new()
		m.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		for side in ["left", "right", "top", "bottom"]:
			m.add_theme_constant_override("margin_" + side, 10)
		sc.add_child(m)
		var v := UI.vbox(10)
		m.add_child(v)
		for e in p[1]:
			v.add_child(UI.label(tr(e[0]), 14, UI.ACCENT))
			var t := UI.label(with_keys(tr(e[1])), 13)
			t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			t.custom_minimum_size.x = 560
			v.add_child(t)
