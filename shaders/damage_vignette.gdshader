shader_type canvas_item;

uniform float intensity : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	float dist = distance(SCREEN_UV, vec2(0.5));
	float ring = smoothstep(0.26, 0.78, dist) * intensity;
	COLOR = vec4(0.68, 0.05, 0.05, ring * 0.72);
}
