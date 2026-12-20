class_name HorrorTheme
extends RefCounted
## The whole look of the UI in one place: colours, fonts, and a Theme built entirely in code
## (no texture assets). Change a colour here and every screen follows.

const BG := Color("0a0707")
const PANEL := Color(0.075, 0.05, 0.05, 0.94)
const PANEL_HI := Color(0.12, 0.075, 0.075, 0.97)
const BLOOD := Color("8a0f12")
const BLOOD_HI := Color("d11a20")
const BONE := Color("d9d0bf")
const DIM := Color("8a8070")
const RUST := Color("7a3b1d")
const SICK := Color("7fae5c")
const AMBER := Color("d6a23a")
const STAFF_RED := Color("ff4d4d")

static var _theme: Theme = null
static var _font: Font = null

static func font() -> Font:
	if _font == null:
		var f := SystemFont.new()
		f.font_names = PackedStringArray(["Consolas", "Cascadia Mono", "Courier New", "DejaVu Sans Mono", "Liberation Mono", "monospace"])
		f.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
		_font = f
	return _font

static func box(bg: Color, border: Color = Color.TRANSPARENT, border_w: int = 1, radius: int = 2,
		pad_h: int = 14, pad_v: int = 8) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = pad_h
	sb.content_margin_right = pad_h
	sb.content_margin_top = pad_v
	sb.content_margin_bottom = pad_v
	return sb

static func _square(c: Color, size: int) -> ImageTexture:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	img.fill(c)
	return ImageTexture.create_from_image(img)

static func get_theme() -> Theme:
	if _theme != null:
		return _theme
	var t := Theme.new()
	t.default_font = font()
	t.default_font_size = 16

	# Labels
	t.set_color("font_color", "Label", BONE)
	t.set_color("font_shadow_color", "Label", Color(0, 0, 0, 0.8))
	t.set_constant("shadow_offset_x", "Label", 1)
	t.set_constant("shadow_offset_y", "Label", 1)

	# Buttons: dark slab, rust edge, blood-red when hovered
	t.set_stylebox("normal", "Button", box(Color(0.09, 0.06, 0.06, 0.92), RUST.darkened(0.3)))
	t.set_stylebox("hover", "Button", box(Color(0.2, 0.05, 0.06, 0.96), BLOOD_HI, 2))
	t.set_stylebox("pressed", "Button", box(BLOOD.darkened(0.35), BLOOD_HI, 2))
	t.set_stylebox("disabled", "Button", box(Color(0.06, 0.05, 0.05, 0.7), Color(0.2, 0.18, 0.16)))
	t.set_stylebox("focus", "Button", box(Color.TRANSPARENT, AMBER, 1))
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		t.set_color(c, "Button", BONE)
	t.set_color("font_hover_color", "Button", Color("fff1dc"))
	t.set_color("font_disabled_color", "Button", Color(0.4, 0.38, 0.34))

	# Text fields
	t.set_stylebox("normal", "LineEdit", box(Color(0.04, 0.03, 0.03, 0.95), RUST.darkened(0.4)))
	t.set_stylebox("focus", "LineEdit", box(Color(0.06, 0.035, 0.035, 0.98), BLOOD_HI, 2))
	t.set_color("font_color", "LineEdit", BONE)
	t.set_color("font_placeholder_color", "LineEdit", Color(0.4, 0.36, 0.32))
	t.set_color("caret_color", "LineEdit", BLOOD_HI)
	t.set_color("selection_color", "LineEdit", Color(BLOOD, 0.6))

	# Panels
	t.set_stylebox("panel", "PanelContainer", box(PANEL, RUST.darkened(0.45), 1, 2, 16, 14))
	t.set_stylebox("panel", "Panel", box(PANEL, RUST.darkened(0.45), 1, 2, 12, 10))

	# Rich text (chat log)
	t.set_color("default_color", "RichTextLabel", BONE)
	t.set_font("normal_font", "RichTextLabel", font())
	t.set_font("bold_font", "RichTextLabel", font())
	t.set_font_size("normal_font_size", "RichTextLabel", 15)

	# Bars
	t.set_stylebox("background", "ProgressBar", box(Color(0.05, 0.03, 0.03, 0.9), Color(0.25, 0.1, 0.1), 1, 1, 0, 0))
	t.set_stylebox("fill", "ProgressBar", box(BLOOD, Color.TRANSPARENT, 0, 1, 0, 0))
	t.set_color("font_color", "ProgressBar", BONE)

	# Sliders
	t.set_stylebox("slider", "HSlider", box(Color(0.12, 0.08, 0.08), Color(0.25, 0.12, 0.1), 1, 1, 0, 3))
	t.set_stylebox("grabber_area", "HSlider", box(BLOOD, Color.TRANSPARENT, 0, 1, 0, 3))
	t.set_stylebox("grabber_area_highlight", "HSlider", box(BLOOD_HI, Color.TRANSPARENT, 0, 1, 0, 3))
	t.set_icon("grabber", "HSlider", _square(BONE, 14))
	t.set_icon("grabber_highlight", "HSlider", _square(Color("ffffff"), 14))
	t.set_icon("grabber_disabled", "HSlider", _square(DIM, 14))

	# Popups / dropdowns
	t.set_stylebox("panel", "PopupMenu", box(PANEL_HI, RUST, 1, 2, 8, 6))
	t.set_stylebox("hover", "PopupMenu", box(Color(0.25, 0.05, 0.06), BLOOD_HI, 0, 0, 6, 4))
	t.set_color("font_color", "PopupMenu", BONE)
	t.set_color("font_hover_color", "PopupMenu", Color.WHITE)
	t.set_stylebox("normal", "OptionButton", t.get_stylebox("normal", "Button"))
	t.set_stylebox("hover", "OptionButton", t.get_stylebox("hover", "Button"))
	t.set_stylebox("pressed", "OptionButton", t.get_stylebox("pressed", "Button"))

	# Check boxes
	t.set_color("font_color", "CheckBox", BONE)
	t.set_color("font_color", "CheckButton", BONE)

	# Scrollbars: thin and unobtrusive
	t.set_stylebox("scroll", "VScrollBar", box(Color(0.05, 0.03, 0.03, 0.6), Color.TRANSPARENT, 0, 0, 3, 0))
	t.set_stylebox("grabber", "VScrollBar", box(RUST.darkened(0.2), Color.TRANSPARENT, 0, 2, 3, 0))
	t.set_stylebox("grabber_highlight", "VScrollBar", box(BLOOD, Color.TRANSPARENT, 0, 2, 3, 0))
	t.set_stylebox("grabber_pressed", "VScrollBar", box(BLOOD_HI, Color.TRANSPARENT, 0, 2, 3, 0))
	_theme = t
	return t
