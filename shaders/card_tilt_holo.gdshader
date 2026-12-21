shader_type canvas_item;

// True 3D fake-perspective card tilt + collectible holographic foil refraction shader.
// Applied to a SubViewportContainer or textured card surface for physical TCG tilt feel.

uniform vec2 tilt = vec2(0.0, 0.0); // -1.0 .. 1.0
uniform float tilt_strength : hint_range(0.0, 0.25) = 0.09;
uniform float foil_tier : hint_range(0.0, 2.0) = 0.0; // 0=none, 0.6=Std Foil, 1.25=Rare Holo, 2.0=Epic Prismatic
uniform float hover_boost : hint_range(0.0, 1.0) = 0.0;
uniform vec4 accent_color : source_color = vec4(0.91, 0.65, 0.23, 1.0);

vec3 hsv2rgb(vec3 c) {
	vec4 K = vec4(1.0, 2.0 / 3.0, 1.0 / 3.0, 3.0);
	vec3 p = abs(fract(c.xxx + K.xyz) * 6.0 - K.www);
	return c.z * mix(K.xxx, clamp(p - K.xxx, 0.0, 1.0), c.y);
}

float hash21(vec2 p) {
	p = fract(p * vec2(234.34, 435.345));
	p += dot(p, p + 34.23);
	return fract(p.x * p.y);
}

float holo_lattice(vec2 uv) {
	vec2 p = uv * vec2(28.0, 42.0);
	float d1 = sin(p.x * 1.732 + p.y);
	float d2 = sin(p.x * 1.732 - p.y);
	float d3 = sin(p.y * 2.0);
	return clamp((d1 * d2 * d3) * 0.5 + 0.5, 0.0, 1.0);
}

void fragment() {
	// Subtle perspective UV warp for real physical card tilt
	vec2 centered = UV - vec2(0.5);
	float persp = 1.0 + dot(centered, tilt) * tilt_strength;
	vec2 warped_uv = centered / persp + vec2(0.5);

	if (warped_uv.x < 0.0 || warped_uv.x > 1.0 || warped_uv.y < 0.0 || warped_uv.y > 1.0) {
		COLOR = vec4(0.0);
	} else {
		vec4 base = texture(TEXTURE, warped_uv);
		if (foil_tier <= 0.01) {
			// Still add subtle glossy cardstock sheen on hover
			float sheen = smoothstep(0.35, 0.0, length(warped_uv - (vec2(0.5) + tilt * 0.35))) * hover_boost * 0.08;
			COLOR = vec4(base.rgb + vec3(sheen), base.a);
		} else {
			float idle_t = TIME * (foil_tier >= 1.8 ? 0.65 : 0.42);
			vec2 eff_tilt = tilt + vec2(sin(idle_t) * 0.24, cos(idle_t * 0.81) * 0.18);

			float diag = warped_uv.x * 0.85 + warped_uv.y * 0.65 + dot(eff_tilt, vec2(0.6, 0.45));
			float lattice = holo_lattice(warped_uv + eff_tilt * 0.03);

			float hue_freq = foil_tier >= 1.8 ? 2.2 : 1.15;
			float hue = fract(diag * hue_freq + lattice * 0.14 + idle_t * 0.16);
			vec3 rainbow = hsv2rgb(vec3(hue, foil_tier >= 1.8 ? 0.88 : 0.64, 1.0));
			vec3 foil_col = mix(accent_color.rgb * 1.3, rainbow, foil_tier >= 1.8 ? 0.8 : 0.52);

			// Sweeping glossy specular reflection band
			float bar_pos = fract(idle_t * 0.2 + eff_tilt.x * 0.4 + eff_tilt.y * 0.25);
			float bar_dist = abs(fract(warped_uv.x * 0.72 + warped_uv.y * 0.52) - bar_pos);
			bar_dist = min(bar_dist, 1.0 - bar_dist);
			float glare = smoothstep(0.15, 0.0, bar_dist) * (0.42 + 0.58 * hover_boost);

			// Prismatic micro-sparkles
			vec2 grid = floor(warped_uv * vec2(26.0, 38.0));
			vec2 f = fract(warped_uv * vec2(26.0, 38.0)) - vec2(0.5);
			float rnd = hash21(grid);
			float sp_wave = sin(rnd * 45.0 + TIME * 4.8 + dot(eff_tilt, vec2(10.0, 8.0)));
			float sparkle = step(0.85, rnd) * smoothstep(0.28, 0.02, length(f)) * max(0.0, sp_wave);

			// Preserve text legibility slightly over bottom text box while popping artwork + metallic border
			float border_d = min(min(warped_uv.x, 1.0 - warped_uv.x), min(warped_uv.y, 1.0 - warped_uv.y));
			float rim_boost = smoothstep(0.08, 0.015, border_d) * 0.55;
			float art_zone = smoothstep(0.72, 0.55, warped_uv.y);
			float mask = clamp(0.32 + art_zone * 0.68 + rim_boost, 0.0, 1.35);

			float strength = (foil_tier >= 1.8 ? 0.24 : (foil_tier >= 1.0 ? 0.18 : 0.12)) + hover_boost * 0.10;
			vec3 holo_add = foil_col * (0.48 + 0.48 * lattice) * strength * mask
				+ vec3(1.0, 0.97, 0.90) * (glare * 0.24 + sparkle * (foil_tier >= 1.8 ? 0.45 : 0.28)) * mask;

			COLOR = vec4(clamp(base.rgb + holo_add, 0.0, 1.0), base.a);
		}
	}
}
