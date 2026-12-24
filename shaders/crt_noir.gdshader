shader_type canvas_item;

// Subtle forged-steel archival print film grain (ZERO muddy corner vignette or dark scanline mud!).
uniform float scanline_strength : hint_range(0.0, 0.25) = 0.0;
uniform float vignette_strength : hint_range(0.0, 0.8) = 0.0;
uniform float grain_strength : hint_range(0.0, 0.08) = 0.014;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453123);
}

void fragment() {
	vec2 uv = SCREEN_UV;
	float g = (hash(uv * 520.0 + vec2(floor(TIME * 8.0))) - 0.5) * grain_strength;
	float alpha = abs(g) * 1.15;
	vec3 tint = g > 0.0 ? vec3(0.95, 0.94, 0.92) : vec3(0.04, 0.04, 0.05);
	COLOR = vec4(tint, clamp(alpha, 0.0, 0.04));
}
