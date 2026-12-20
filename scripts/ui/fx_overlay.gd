class_name FxOverlay
extends CanvasLayer
## Screen-space horror post effect. Quality levels (Cfg.fx_quality):
##   0 = off          (zero cost)
##   1 = light        (vignette + danger pulse drawn with alpha: does NOT read the screen)
##   2 = full         (vignette, grain, scanlines, flicker, chromatic aberration, desaturation)
## `danger` (0..1) pulses the screen edges red; set it from gameplay (low health, close zombies).

const FULL_SHADER := """
shader_type canvas_item;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform float danger = 0.0;
uniform float desat = 0.0;
uniform float grain = 0.045;
uniform float vignette = 0.5;

float hash(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }

void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 c = uv - 0.5;
	float d = dot(c, c);
	vec2 off = c * (0.0006 + danger * 0.0025) * (d * 5.0);
	vec3 col;
	col.r = texture(screen_tex, uv + off).r;
	col.g = texture(screen_tex, uv).g;
	col.b = texture(screen_tex, uv - off).b;
	float l = dot(col, vec3(0.299, 0.587, 0.114));
	col = mix(col, vec3(l) * vec3(1.0, 0.92, 0.88), clamp(desat, 0.0, 1.0));
	col *= 0.965 + 0.035 * sin(uv.y * 820.0 + TIME * 2.0);
	col += (hash(uv * vec2(1280.0, 720.0) + fract(TIME) * 100.0) - 0.5) * grain;
	float v = smoothstep(0.20, 0.80, d * 2.6);
	col *= 1.0 - v * vignette;
	float pulse = 0.6 + 0.4 * sin(TIME * (5.0 + danger * 5.0));
	col += vec3(0.5, 0.0, 0.02) * pow(v, 1.7) * danger * pulse;
	col *= 0.985 + 0.015 * sin(TIME * 53.0) * sin(TIME * 7.3);
	COLOR = vec4(col, 1.0);
}
"""

const LIGHT_SHADER := """
shader_type canvas_item;
uniform float danger = 0.0;
uniform float vignette = 0.5;
void fragment() {
	vec2 c = UV - 0.5;
	float d = dot(c, c);
	float v = smoothstep(0.20, 0.80, d * 2.6);
	float pulse = 0.6 + 0.4 * sin(TIME * (5.0 + danger * 5.0));
	vec3 tint = vec3(0.5, 0.0, 0.02) * danger * pulse;
	COLOR = vec4(tint * pow(v, 1.7), clamp(v * vignette * 0.8 + pow(v, 1.7) * danger * 0.3, 0.0, 0.9));
}
"""

var _rect: ColorRect
var _mat_full: ShaderMaterial
var _mat_light: ShaderMaterial
var danger: float = 0.0
var desat: float = 0.0

func _ready() -> void:
	layer = 100
	_rect = ColorRect.new()
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_rect)
	var sh_full := Shader.new()
	sh_full.code = FULL_SHADER
	_mat_full = ShaderMaterial.new()
	_mat_full.shader = sh_full
	var sh_light := Shader.new()
	sh_light.code = LIGHT_SHADER
	_mat_light = ShaderMaterial.new()
	_mat_light.shader = sh_light
	apply_quality()
	Bus.settings_changed.connect(apply_quality)

func apply_quality() -> void:
	match Cfg.fx_quality:
		0:
			_rect.visible = false
		1:
			_rect.visible = true
			_rect.material = _mat_light
		_:
			_rect.visible = true
			_rect.material = _mat_full

func set_danger(value: float, p_desat: float = 0.0) -> void:
	danger = clampf(value, 0.0, 1.0)
	desat = clampf(p_desat, 0.0, 1.0)
	var m: ShaderMaterial = _rect.material as ShaderMaterial
	if m != null:
		m.set_shader_parameter("danger", danger)
		if Cfg.fx_quality >= 2:
			m.set_shader_parameter("desat", desat)
