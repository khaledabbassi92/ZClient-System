class_name Screen
extends Control
## Base class for every full-screen view. Gives consistent theme, layout, a shared fog
## backdrop, and enter/exit hooks the router calls. New screens only override `_build()`.

const FOG_SHADER := """
shader_type canvas_item;
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
void fragment() {
	vec2 uv = UV * vec2(3.2, 1.8);
	float n = noise(uv + vec2(TIME * 0.03, 0.0)) * 0.55 + noise(uv * 2.1 - vec2(TIME * 0.05, TIME * 0.01)) * 0.3
		+ noise(uv * 4.3 + vec2(0.0, TIME * 0.04)) * 0.15;
	float vig = smoothstep(1.05, 0.2, length(UV - 0.5) * 1.5);
	vec3 base = mix(vec3(0.014, 0.009, 0.009), vec3(0.15, 0.03, 0.035), n * vig);
	float flick = 0.96 + 0.04 * sin(TIME * 37.0) * sin(TIME * 5.1);
	COLOR = vec4(base * flick, 1.0);
}
"""

var args: Dictionary = {}

func _ready() -> void:
	theme = HorrorTheme.get_theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_add_backdrop()
	_build()

func _add_backdrop() -> void:
	if not use_backdrop():
		return
	var bg := ColorRect.new()
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := Shader.new()
	sh.code = FOG_SHADER
	var m := ShaderMaterial.new()
	m.shader = sh
	bg.material = m
	add_child(bg)

func use_backdrop() -> bool:
	return true

func _build() -> void:
	pass

func on_exit() -> void:
	pass

func goto(screen_id: String, p_args: Dictionary = {}) -> void:
	Bus.goto_screen.emit(screen_id, p_args)

## A centred column inside a themed panel: the shape most menus share.
func centered_panel(width: float = 460.0) -> VBoxContainer:
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(width, 0)
	center.add_child(panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	panel.add_child(col)
	return col
