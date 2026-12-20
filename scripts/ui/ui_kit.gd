class_name UiKit
extends RefCounted
## Small factory functions so every screen builds consistent, sound-enabled controls.

static func button(text: String, on_press: Callable = Callable(), min_size: Vector2 = Vector2(260, 44)) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = min_size
	b.focus_mode = Control.FOCUS_ALL
	b.mouse_entered.connect(func(): HorrorAudio.play_ui("ui_hover", -10.0))
	b.pressed.connect(func(): HorrorAudio.play_ui("ui_click", -4.0))
	if on_press.is_valid():
		b.pressed.connect(on_press)
	return b

static func label(text: String, size: int = 16, color: Color = HorrorTheme.BONE) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l

static func line_edit(placeholder: String, secret: bool = false, text: String = "") -> LineEdit:
	var e := LineEdit.new()
	e.placeholder_text = placeholder
	e.secret = secret
	e.text = text
	e.custom_minimum_size = Vector2(300, 40)
	return e

static func spacer(h: float) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, h)
	return c

static func bbcode_escape(s: String) -> String:
	## Player-controlled text must never be able to inject BBCode into the chat log.
	return s.replace("[", "[lb]")
