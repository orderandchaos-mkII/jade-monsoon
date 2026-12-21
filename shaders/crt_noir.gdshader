shader_type canvas_item;

// Subtle tactical noir CRT scanline & vignette overlay (keeps UI text crisp).
uniform float scanline_strength : hint_range(0.0, 0.25) = 0.055;
uniform float vignette_strength : hint_range(0.0, 0.8) = 0.32;
uniform float grain_strength : hint_range(0.0, 0.08) = 0.018;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453123);
}

void fragment() {
	vec2 uv = SCREEN_UV;
	float scan = sin(uv.y * 960.0 * 3.14159) * 0.5 + 0.5;
	float line_alpha = (1.0 - scan) * scanline_strength;

	vec2 centered = uv - vec2(0.5);
	float dist = length(centered * vec2(1.15, 1.0));
	float vig = smoothstep(0.35, 0.88, dist) * vignette_strength;

	float g = (hash(uv * 400.0 + vec2(floor(TIME * 12.0))) - 0.5) * grain_strength;

	vec3 tint = vec3(0.02, 0.05, 0.06) + vec3(g);
	float alpha = clamp(line_alpha + vig, 0.0, 0.52);
	COLOR = vec4(tint, alpha);
}
