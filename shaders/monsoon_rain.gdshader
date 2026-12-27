shader_type canvas_item;

// Atmospheric Vespera-IV monsoon rain streaks + drifting bioluminescent spore motes.
uniform float rain_opacity : hint_range(0.0, 0.4) = 0.14;
uniform float spore_opacity : hint_range(0.0, 0.5) = 0.22;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

void fragment() {
	vec2 uv = UV;

	// Slanted monsoon rain streaks
	vec2 r_uv = uv * vec2(48.0, 10.0);
	r_uv.x += uv.y * 6.5;
	r_uv.y -= TIME * 4.8;
	vec2 cell = floor(r_uv);
	vec2 f = fract(r_uv);
	float rnd = hash21(cell);
	float streak_x = smoothstep(0.45, 0.5, f.x) * (1.0 - smoothstep(0.5, 0.58, f.x));
	float streak_y = smoothstep(0.0, 0.3, f.y) * (1.0 - smoothstep(0.4, 1.0, f.y));
	float streak = step(0.86, rnd) * streak_x * streak_y;

	// Slow floating cyan/amber spores
	vec2 s_uv = uv * vec2(14.0, 9.0);
	s_uv.x += sin(TIME * 0.35 + uv.y * 5.0) * 0.4;
	s_uv.y -= TIME * 0.14;
	vec2 sc = floor(s_uv);
	vec2 sf = fract(s_uv) - vec2(0.5);
	float sr = hash21(sc + vec2(19.3, 7.1));
	float dot_mask = step(0.82, sr) * (1.0 - smoothstep(0.02, 0.16, length(sf))) * (0.5 + 0.5 * sin(TIME * 2.1 + sr * 20.0));

	vec3 rain_col = vec3(0.55, 0.78, 0.82);
	vec3 spore_col = mix(vec3(0.21, 0.84, 0.78), vec3(0.91, 0.65, 0.23), step(0.91, sr));

	vec3 col = rain_col * streak * rain_opacity + spore_col * dot_mask * spore_opacity;
	float a = clamp(streak * rain_opacity + dot_mask * spore_opacity, 0.0, 0.45);
	COLOR = vec4(col, a);
}
