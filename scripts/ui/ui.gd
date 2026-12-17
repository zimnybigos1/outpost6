## UI helpers: theme and small widget constructors.
extends RefCounted

const BG := Color(0.09, 0.1, 0.09, 0.94)
const BG2 := Color(0.14, 0.15, 0.13, 0.96)
const BORDER := Color(0.42, 0.4, 0.3)
const ACCENT := Color(0.85, 0.75, 0.4)
const TEXT := Color(0.88, 0.86, 0.8)
const DIM := Color(0.6, 0.6, 0.55)


## A font size at the player's text size (Settings.font_scale).
static func fs(size: int) -> int:
	return maxi(6, int(round(size * Settings.font_scale)))


## The text size changed: every font size already on screen follows (each
## control remembers the size it was made with).
static func rescale_fonts(n: Node, old_scale: float) -> void:
	if n is Control:
		var c: Control = n
		if c.has_theme_font_size_override("font_size"):
			var base: float = float(c.get_meta("fs_base", c.get_theme_font_size("font_size") / maxf(0.1, old_scale)))
			c.set_meta("fs_base", base)
			c.add_theme_font_size_override("font_size", fs(int(round(base))))
		if c.theme != null:
			c.theme.default_font_size = fs(14)
	for ch in n.get_children():
		rescale_fonts(ch, old_scale)


static func make_theme() -> Theme:
	var t := Theme.new()
	t.default_font_size = fs(14)
	var panel_ := StyleBoxFlat.new()
	panel_.bg_color = BG
	panel_.border_color = BORDER
	panel_.set_border_width_all(1)
	panel_.set_content_margin_all(8)
	t.set_stylebox("panel", "PanelContainer", panel_)
	t.set_stylebox("panel", "Panel", panel_)
	var btn := StyleBoxFlat.new()
	btn.bg_color = Color(0.18, 0.19, 0.16)
	btn.border_color = Color(0.32, 0.31, 0.25)
	btn.set_border_width_all(1)
	btn.set_content_margin_all(5)
	btn.content_margin_left = 9
	btn.content_margin_right = 9
	var hover := btn.duplicate()
	hover.bg_color = Color(0.25, 0.26, 0.2)
	hover.border_color = ACCENT
	var pressed := btn.duplicate()
	pressed.bg_color = Color(0.36, 0.32, 0.18)
	pressed.border_color = ACCENT
	var disabled := btn.duplicate()
	disabled.bg_color = Color(0.12, 0.12, 0.11)
	t.set_stylebox("normal", "Button", btn)
	t.set_stylebox("hover", "Button", hover)
	t.set_stylebox("pressed", "Button", pressed)
	t.set_stylebox("hover_pressed", "Button", pressed)
	t.set_stylebox("disabled", "Button", disabled)
	t.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	t.set_color("font_color", "Button", TEXT)
	t.set_color("font_pressed_color", "Button", Color(1, 0.95, 0.75))
	t.set_color("font_hover_color", "Button", Color(1, 1, 0.9))
	t.set_color("font_color", "Label", TEXT)
	var field := StyleBoxFlat.new()
	field.bg_color = Color(0.06, 0.07, 0.06)
	field.border_color = Color(0.3, 0.3, 0.25)
	field.set_border_width_all(1)
	field.set_content_margin_all(4)
	t.set_stylebox("normal", "LineEdit", field)
	t.set_stylebox("focus", "LineEdit", field)
	t.set_stylebox("panel", "ItemList", field)
	t.set_stylebox("focus", "ItemList", StyleBoxEmpty.new())
	t.set_color("font_color", "ItemList", TEXT)
	var sel := StyleBoxFlat.new()
	sel.bg_color = Color(0.36, 0.32, 0.18)
	t.set_stylebox("selected", "ItemList", sel)
	t.set_stylebox("selected_focus", "ItemList", sel)
	var bar_bg := StyleBoxFlat.new()
	bar_bg.bg_color = Color(0.05, 0.05, 0.05)
	var bar_fg := StyleBoxFlat.new()
	bar_fg.bg_color = Color(0.3, 0.75, 0.35)
	t.set_stylebox("background", "ProgressBar", bar_bg)
	t.set_stylebox("fill", "ProgressBar", bar_fg)
	t.set_stylebox("normal", "OptionButton", btn)
	t.set_stylebox("hover", "OptionButton", hover)
	t.set_stylebox("pressed", "OptionButton", pressed)
	t.set_stylebox("focus", "OptionButton", StyleBoxEmpty.new())
	t.set_stylebox("panel", "PopupMenu", panel_)
	t.set_stylebox("panel", "TooltipPanel", panel_)
	return t


static func label(text: String, size: int = 14, color: Color = TEXT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", fs(size))
	l.set_meta("fs_base", float(size))
	l.add_theme_color_override("font_color", color)
	return l


static func button(text: String, cb: Callable, toggle: bool = false) -> Button:
	var b := Button.new()
	b.text = text
	b.toggle_mode = toggle
	b.focus_mode = Control.FOCUS_NONE
	if toggle:
		b.toggled.connect(func(_on):
			Sound.ui("menu_move")
			cb.call())
	else:
		b.pressed.connect(func():
			Sound.ui("menu_move")
			cb.call())
	return b


static func hbox(sep: int = 6) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", sep)
	return h


static func vbox(sep: int = 4) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", sep)
	return v


static func panel() -> PanelContainer:
	var p := PanelContainer.new()
	p.mouse_filter = Control.MOUSE_FILTER_STOP
	return p


static func clear(n: Node) -> void:
	for c in n.get_children():
		if c.has_meta("o6_keep"):
			continue   # (a list's helper, as Reorder: kept while it's rebuilt)
		n.remove_child(c)
		c.queue_free()
