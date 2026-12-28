shader_type canvas_item;

uniform float intensity : hint_range(0.0, 1.0) = 0.0;
uniform float interference : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	float dist = distance(SCREEN_UV, vec2(0.5));
	float ring = smoothstep(0.28, 0.84, dist) * intensity;
	float pulse = (sin(SCREEN_UV.y * 85.0 + TIME * 28.0) * 0.5 + 0.5) * interference * 0.09;
	COLOR = vec4(0.68, 0.05, 0.06, clamp(ring * 0.70 + pulse * ring, 0.0, 0.82));
}
