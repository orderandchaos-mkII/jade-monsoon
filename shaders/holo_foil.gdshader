shader_type canvas_item;

// Collectible TCG Holographic / Foil shader with mouse-reactive tilt refraction,
// micro-etched hex/diagonal diffraction lattice, specular glare bar, and prismatic sparkle.

uniform float foil_tier : hint_range(0.0, 2.0) = 1.0; // 0.5=Std Foil, 1.0=Rare Foil, 2.0=Epic Prismatic Holo
uniform vec2 tilt = vec2(0.0, 0.0);                   // -1.0 .. 1.0 mouse tilt vector
uniform float hover_boost : hint_range(0.0, 1.0) = 0.0;
uniform vec4 accent_color : source_color = vec4(0.91, 0.65, 0.23, 1.0);
uniform float is_frame_pass : hint_range(0.0, 1.0) = 0.0;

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

// Micro-etched hexagonal / guilloche foil embossing pattern
float holo_lattice(vec2 uv) {
	vec2 p = uv * vec2(32.0, 44.0);
	float d1 = sin(p.x * 1.732 + p.y);
	float d2 = sin(p.x * 1.732 - p.y);
	float d3 = sin(p.y * 2.0);
	return clamp((d1 * d2 * d3) * 0.5 + 0.5, 0.0, 1.0);
}

void fragment() {
	if (foil_tier <= 0.01) {
		COLOR = vec4(0.0);
	} else {
		vec2 uv = UV;
		float idle_t = TIME * (foil_tier >= 1.8 ? 0.65 : 0.42);
		vec2 eff_tilt = tilt + vec2(sin(idle_t) * 0.28, cos(idle_t * 0.77) * 0.22);

		// Diagonal coordinate shifted by viewing tilt
		float diag = uv.x * 0.85 + uv.y * 0.65 + dot(eff_tilt, vec2(0.55, 0.42));
		float lattice = holo_lattice(uv + eff_tilt * 0.04);

		// Spectral hue refraction
		float hue_freq = foil_tier >= 1.8 ? 2.1 : 1.15;
		float hue = fract(diag * hue_freq + lattice * 0.16 + idle_t * 0.18);
		vec3 rainbow = hsv2rgb(vec3(hue, foil_tier >= 1.8 ? 0.85 : 0.62, 1.0));

		// Blend faction gilded tint with full prismatic spectrum
		vec3 foil_col = mix(accent_color.rgb * 1.25, rainbow, foil_tier >= 1.8 ? 0.78 : (foil_tier >= 0.9 ? 0.52 : 0.35));

		// Crisp sweeping specular light bar
		float bar_pos = fract(idle_t * 0.22 + eff_tilt.x * 0.35 + eff_tilt.y * 0.2);
		float bar_dist = abs(fract(uv.x * 0.7 + uv.y * 0.55) - bar_pos);
		bar_dist = min(bar_dist, 1.0 - bar_dist);
		float glare = (1.0 - smoothstep(0.0, 0.16, bar_dist)) * (0.45 + 0.55 * hover_boost);

		// Secondary counter-sweeping laser wave for Epic Prismatic Holo
		float wave2 = 0.0;
		if (foil_tier >= 1.8) {
			float b2 = abs(fract(uv.x * 0.5 - uv.y * 0.75 + idle_t * 0.3) - 0.5);
			wave2 = (1.0 - smoothstep(0.0, 0.12, b2)) * 0.5;
		}

		// Micro-stardust glints reacting to tilt angle
		vec2 grid = floor(uv * vec2(26.0, 34.0));
		vec2 f = fract(uv * vec2(26.0, 34.0)) - vec2(0.5);
		float rnd = hash21(grid);
		float sparkle_phase = sin(rnd * 42.0 + TIME * 4.5 + dot(eff_tilt, vec2(9.0, 7.0)));
		float sparkle = step(0.84, rnd) * (1.0 - smoothstep(0.02, 0.28, length(f))) * max(0.0, sparkle_phase);
		sparkle *= (foil_tier >= 1.8 ? 1.35 : 0.85);

		// Edge rim mask if rendering over frame border
		float edge_mask = 1.0;
		if (is_frame_pass > 0.5) {
			float border_d = min(min(uv.x, 1.0 - uv.x), min(uv.y, 1.0 - uv.y));
			edge_mask = 1.0 - smoothstep(0.015, 0.09, border_d);
		}

		float base_intensity = (foil_tier >= 1.8 ? 0.34 : (foil_tier >= 0.9 ? 0.24 : 0.16));
		base_intensity += hover_boost * 0.16;

		vec3 final_rgb = foil_col * (0.65 + 0.55 * lattice) + vec3(1.0, 0.97, 0.90) * (glare * 0.9 + wave2 * 0.5 + sparkle * 1.4);
		float alpha = clamp((base_intensity + glare * 0.32 + wave2 * 0.22 + sparkle * 0.55) * edge_mask, 0.0, 0.78);
		COLOR = vec4(final_rgb, alpha);
	}
}
