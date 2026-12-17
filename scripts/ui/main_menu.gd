## Title screen: Continue, New Game, Load, Mods, How to Play, Settings,
## Credits, Quit.
## Sub-screens open in a panel to the right of the buttons.
extends Control

const UI = preload("res://scripts/ui/ui.gd")
const SaveGame = preload("res://scripts/game/save_game.gd")
const SavePanel = preload("res://scripts/ui/save_panel.gd")
const ModPanel = preload("res://scripts/ui/mod_panel.gd")
const Guide = preload("res://scripts/ui/guide.gd")
const SettingsPanel = preload("res://scripts/ui/settings_panel.gd")
const CreditsPanel = preload("res://scripts/ui/credits_panel.gd")
const MenuRadio = preload("res://scripts/ui/menu_radio.gd")
const LOGO_ITCH = preload("res://art/logo_itchio.png")
const LOGO_GITHUB = preload("res://art/logo_github.png")
const LOGO_X = preload("res://art/logo_x.png")

var main
var side: PanelContainer
var side_box: VBoxContainer
var side_name := ""
var radio: Control   # the radio and its message, when no panel is open


func _init(m) -> void:
	main = m


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.055, 0.05)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for s in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + s, 48)
	add_child(margin)
	var h := UI.hbox(40)
	margin.add_child(h)
	var col := UI.vbox(10)
	col.custom_minimum_size.x = 260
	h.add_child(col)
	# (the game's name: not translated; "Outpost 6" in the game itself, the
	# place, the sign, the radio, is)
	var title := UI.label("OUTPOST 6", 46, UI.ACCENT)
	title.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	col.add_child(title)
	var gap := Control.new()
	gap.custom_minimum_size.y = 24
	col.add_child(gap)
	var saves: Array = SaveGame.list_saves()
	if not saves.is_empty():
		var latest: Dictionary = saves[0]
		var cb := _big(tr("Continue"), func(): main.load_game(latest.path))
		cb.tooltip_text = "%s - %s" % [latest.get("name", ""), latest.get("day", "")]
		col.add_child(cb)
	col.add_child(_big(tr("New Game"), func(): main.show_new_game()))
	col.add_child(_big(tr("Load Game"), func(): _open(tr("Load Game"), SavePanel.new(main, "load"))))
	col.add_child(_big(tr("Mods"), func(): _open(tr("Mods"), ModPanel.new())))
	col.add_child(_big(tr("How to Play"), func(): _open(tr("How to Play"), Guide.new())))
	col.add_child(_big(tr("Settings"), func(): _open(tr("Settings"), SettingsPanel.new(null))))
	col.add_child(_big(tr("Credits"), func(): _open(tr("Credits"), CreditsPanel.new())))
	col.add_child(_big(tr("Quit"), func(): get_tree().quit()))
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(spacer)
	var mods: Array = Content.load_order().map(func(m): return str(m.name))
	var ml := UI.label(tr("Mods: %s") % (", ".join(mods) if not mods.is_empty() else tr("none")), 11, UI.DIM)
	ml.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ml.custom_minimum_size.x = 260
	col.add_child(ml)
	side = UI.panel()
	side.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	side.visible = false
	h.add_child(side)
	radio = MenuRadio.new()
	radio.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	radio.size_flags_vertical = Control.SIZE_EXPAND_FILL
	h.add_child(radio)
	side.visibility_changed.connect(func(): radio.visible = not side.visible)
	side_box = UI.vbox(8)
	side.add_child(side_box)
	_add_links()


## Small logo buttons in the lower right corner: the game's pages and the
## author's news.
func _add_links() -> void:
	var box := UI.hbox(10)
	box.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT, Control.PRESET_MODE_MINSIZE, 16)
	box.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	add_child(box)
	for l in [[LOGO_ITCH, CreditsPanel.ITCH_URL, tr("Outpost 6 on itch.io")], [LOGO_GITHUB, CreditsPanel.GITHUB_URL, tr("Outpost 6 on GitHub")], [LOGO_X, CreditsPanel.X_URL, tr("News on X")]]:
		var b := TextureButton.new()
		b.texture_normal = l[0]
		b.ignore_texture_size = true
		b.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
		b.custom_minimum_size = Vector2(28, 28) * UI.fs(16) / 16.0
		b.tooltip_text = "%s\n%s" % [l[2], l[1]]
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		b.self_modulate = UI.DIM
		b.mouse_entered.connect(func(): b.self_modulate = UI.ACCENT)
		b.mouse_exited.connect(func(): b.self_modulate = UI.DIM)
		var url: String = l[1]
		b.pressed.connect(func(): OS.shell_open(url))
		box.add_child(b)


func _big(text: String, cb: Callable) -> Button:
	var b := UI.button(text, cb)
	b.add_theme_font_size_override("font_size", UI.fs(20))
	b.custom_minimum_size = Vector2(240, 44)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	return b


func _open(title: String, content: Control) -> void:
	UI.clear(side_box)
	if side.visible and side_name == title:
		side.visible = false
		side_name = ""
		content.queue_free()
		return
	side_name = title
	var h := UI.hbox(8)
	var t := UI.label(title, 18, UI.ACCENT)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(t)
	h.add_child(UI.button(tr("Close"), func():
		side.visible = false
		side_name = ""))
	side_box.add_child(h)
	side_box.add_child(content)
	side.visible = true


func _unhandled_key_input(ev: InputEvent) -> void:
	if ev is InputEventKey and ev.pressed and ev.keycode == KEY_ESCAPE and side.visible:
		side.visible = false
		side_name = ""
		get_viewport().set_input_as_handled()
