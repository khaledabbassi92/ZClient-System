shader_type canvas_item;

uniform float scanline_strength : hint_range(0.0, 0.2) = 0.055;
uniform float grain_strength : hint_range(0.0, 0.1) = 0.025;
uniform float vignette_strength : hint_range(0.0, 1.0) = 0.42;

float rand2(vec2 co) {
	return fract(sin(dot(co.xy, vec2(12.9898, 78.233))) * 43758.5453);
}

void fragment() {
	vec2 uv = SCREEN_UV;
	float scan = sin(uv.y * 540.0) * scanline_strength;
	float grain = (rand2(uv + fract(TIME * 0.37)) - 0.5) * grain_strength;
	float dist = distance(uv, vec2(0.5));
	float vig = smoothstep(0.32, 0.85, dist) * vignette_strength;
	COLOR = vec4(vec3(0.02, 0.025, 0.03) + grain - scan, clamp(vig + abs(grain) * 0.6, 0.0, 1.0));
}
