## The radio on the title screen, with the transmission that brought the
## survivors here in a speech bubble under it. The message types itself out
## and, as it says, repeats every sixty seconds.
extends CenterContainer

const UI = preload("res://scripts/ui/ui.gd")
const ART := "res://art/radio.png"
const SCALE := 8
const REPEAT_S := 60.0
const CHARS_PER_S := 45.0
const DELAY_S := 1.0   # quiet before the message starts

const MESSAGE := "This is an automated Old Guard transmission from Outpost 6. If you can hear this, proceed to the attached coordinates. We can offer you food and shelter. This message will repeat in sixty seconds."   # tr

var radio: TextureRect
var text: Label
var _t := 0.0          # seconds since this repeat began
var _full := ""


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var v := UI.vbox(0)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(v)
	radio = TextureRect.new()
	radio.texture = texture()
	radio.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	radio.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	radio.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	radio.custom_minimum_size = Vector2(24, 24) * SCALE
	radio.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	radio.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(radio)
	# the bubble's tail points up at the radio
	var tail := Tail.new()
	tail.custom_minimum_size = Vector2(28, 16)
	tail.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	tail.z_index = 1   # (over the bubble's border, where they join)
	v.add_child(tail)
	var bubble := PanelContainer.new()
	bubble.add_theme_stylebox_override("panel", bubble_style())
	bubble.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	bubble.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(bubble)
	text = UI.label("", 16, Color(0.86, 0.9, 0.82))
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.custom_minimum_size = Vector2(UI.fs(440), 0)
	text.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	text.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	# The whole message is laid out from the start and only revealed letter
	# by letter, so the bubble (and the radio above it) never moves.
	text.visible_characters_behavior = TextServer.VC_CHARS_AFTER_SHAPING
	bubble.add_child(text)
	_full = tr(MESSAGE)
	text.text = _full
	text.visible_characters = 0


static func texture() -> Texture2D:
	if ResourceLoader.exists(ART):
		return load(ART)
	var img := Image.load_from_file(ProjectSettings.globalize_path(ART))
	return ImageTexture.create_from_image(img) if img != null else null


static func bubble_style() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.11, 0.13, 0.1)
	sb.border_color = Color(0.36, 0.45, 0.3)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(10)
	sb.content_margin_left = 18
	sb.content_margin_right = 18
	sb.content_margin_top = 14
	sb.content_margin_bottom = 14
	return sb


func _process(dt: float) -> void:
	if not is_visible_in_tree():
		return
	_t += dt
	if _t >= REPEAT_S:
		_t = 0.0
	var n := int(maxf(0.0, _t - DELAY_S) * CHARS_PER_S)
	text.visible_characters = -1 if n >= _full.length() else n


class Tail extends Control:
	func _draw() -> void:
		var w := size.x
		var h := size.y
		var pts := PackedVector2Array([Vector2(w * 0.5, 0), Vector2(w, h + 3), Vector2(0, h + 3)])
		draw_colored_polygon(pts, Color(0.11, 0.13, 0.1))
		draw_polyline(PackedVector2Array([Vector2(0, h + 1), Vector2(w * 0.5, 1), Vector2(w, h + 1)]), Color(0.36, 0.45, 0.3), 2.0)
