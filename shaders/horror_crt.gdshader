shader_type canvas_item;

uniform float scanline_strength : hint_range(0.0, 0.2) = 0.032;
uniform float grain_strength : hint_range(0.0, 0.1) = 0.015;
uniform float vignette_strength : hint_range(0.0, 1.0) = 0.34;
uniform float interference : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	vec2 uv = SCREEN_UV;
	float scan = sin(uv.y * 540.0) * scanline_strength;
	float band = max(0.0, sin(uv.y * 72.0 + TIME * 24.0)) * interference * 0.06;
	float dist = distance(uv, vec2(0.5));
	float vig = smoothstep(0.36, 0.90, dist) * vignette_strength;
	float alpha = clamp(vig + abs(scan) * 0.6 + band, 0.0, 0.75);
	COLOR = vec4(0.03 + band * 1.4, 0.01, 0.015, alpha);
}
