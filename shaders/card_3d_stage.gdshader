shader_type canvas_item;

// 3D Perspective Ray-Plane Rotation Matrix + Dynamic Shifting Drop Shadow +
// Physical Iridescent Laminated Cardstock Edge Bevel + Chromatic Surface Glare &
// Brushed Metallic Collector Foil Sheen across the full card (artwork + embossed lower plate + rim!).

uniform vec2 rot_rad = vec2(0.0, 0.0);         // (rot_x, rot_y) in radians (spring-physics driven)
uniform vec2 pointer = vec2(0.5, 0.5);         // 0..1 normalized pointer on card surface
uniform float hover_lift : hint_range(0.0, 1.0) = 0.0;
uniform vec2 card_scale = vec2(0.78, 0.84);    // ratio of unrotated card size to padded stage size
uniform float card_aspect = 0.6667;            // card_w / card_h (2:3 = 0.6667)
uniform float cam_dist = 3.15;                 // perspective camera distance (~CSS perspective: 600px)

// 0 = Matte, 1 = Cosmos Reverse, 2 = Sunpillar Rare, 3 = Radiant Etch, 4 = Prismatic Secret
uniform int holo_style = 0;
uniform float foil_intensity : hint_range(0.0, 1.5) = 1.0;
uniform vec4 accent_color : source_color = vec4(0.95, 0.72, 0.29, 1.0);
uniform float shadow_strength : hint_range(0.0, 1.0) = 0.72;
uniform float show_foil_rim : hint_range(0.0, 1.0) = 1.0;

vec3 blend_overlay(vec3 base, vec3 blend) {
	vec3 lt = 2.0 * base * blend;
	vec3 gt = 1.0 - 2.0 * (1.0 - base) * (1.0 - blend);
	return mix(lt, gt, step(vec3(0.5), base));
}

vec3 blend_color_dodge(vec3 base, vec3 blend) {
	return min(vec3(1.0), base / max(vec3(0.02), vec3(1.0) - clamp(blend, 0.0, 0.98)));
}

vec3 blend_screen(vec3 base, vec3 blend) {
	return 1.0 - (1.0 - base) * (1.0 - blend);
}

// Physical thin-film liquid rainbow iridescence (matches iridescent_foil.gdshader!)
vec3 thin_film_spectrum(float phase) {
	vec3 w = 0.5 + 0.5 * cos(6.2831853 * (phase + vec3(0.00, 0.31, 0.64)));
	float l = dot(w, vec3(0.299, 0.587, 0.114));
	return clamp((mix(vec3(l), w, 1.45) - vec3(0.5)) * 1.22 + vec3(0.5), 0.0, 1.0);
}

float sd_round_box(vec2 p, vec2 b, float r) {
	vec2 q = abs(p) - b + vec2(r);
	return length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - r;
}

void fragment() {
	vec2 stage_norm = (UV - vec2(0.5)) * 2.0;
	vec2 card_plane_pos = stage_norm / max(card_scale, vec2(0.1));
	vec2 screen_xy = vec2(card_plane_pos.x * card_aspect, card_plane_pos.y);

	// ---- 1. Dynamic Shifting Drop Shadow + Iridescent Collector Ambient Under-Glow ----
	vec2 sh_shift = vec2(-rot_rad.y * 0.42, rot_rad.x * 0.42 + 0.045 + hover_lift * 0.04);
	vec2 sh_p = screen_xy - sh_shift;
	float sh_scale = 1.0 - hover_lift * 0.04;
	float sh_d = sd_round_box(sh_p, vec2(card_aspect * sh_scale, 1.0 * sh_scale), 0.02);
	float sh_blur = mix(0.055, 0.16, hover_lift);
	float sh_alpha = (1.0 - smoothstep(-0.02, sh_blur, sh_d)) * shadow_strength * mix(0.85, 0.68, hover_lift);
	float glow_alpha = 0.0;
	vec3 glow_col = accent_color.rgb;
	if (holo_style > 0 && hover_lift > 0.01) {
		glow_alpha = (1.0 - smoothstep(0.0, 0.25, sh_d)) * hover_lift * 0.28 * clamp(foil_intensity, 0.0, 1.0);
		if (holo_style == 4 || holo_style == 2) {
			glow_col = thin_film_spectrum(UV.x * 0.9 + UV.y * 0.6 + rot_rad.y * 1.8);
		} else if (holo_style == 1) {
			glow_col = mix(accent_color.rgb, thin_film_spectrum(UV.x * 0.7 - UV.y * 0.7 + rot_rad.y * 2.0), 0.65);
		}
	}
	vec4 bg_shadow = vec4(mix(vec3(0.0, 0.01, 0.02), glow_col, glow_alpha / max(0.001, sh_alpha + glow_alpha)), clamp(sh_alpha + glow_alpha, 0.0, 0.92));

	// ---- 2. True 3D Perspective Ray-Plane Intersection (3D Perspective Matrix) ----
	float rx = rot_rad.x;
	float ry = rot_rad.y;
	float cx = cos(rx), sx = sin(rx);
	float cy = cos(ry), sy = sin(ry);

	vec3 right_axis = vec3(cy, 0.0, -sy);
	vec3 up_axis    = vec3(sy * sx, cx, cy * sx);
	vec3 normal     = vec3(sy * cx, -sx, cy * cx);

	vec3 ro = vec3(0.0, 0.0, cam_dist);
	vec3 rd = normalize(vec3(screen_xy, -cam_dist));
	float lift_z = hover_lift * 0.14;
	vec3 p0 = vec3(0.0, 0.0, lift_z);

	float denom = dot(rd, normal);
	vec4 out_col = bg_shadow;

	if (abs(denom) > 0.0001) {
		float t_front = dot(p0 - ro, normal) / denom;
		vec3 hit = ro + rd * t_front;
		vec3 rel = hit - p0;
		vec2 local_xy = vec2(dot(rel, right_axis) / card_aspect, dot(rel, up_axis));
		vec2 card_uv = local_xy * 0.5 + vec2(0.5);

		float edge_d = max(abs(local_xy.x), abs(local_xy.y));
		float aa = max(0.0035, fwidth(edge_d) * 1.15);
		float card_mask = 1.0 - smoothstep(1.0 - aa, 1.0 + aa, edge_d);

		// ---- 3. Physical Laminated Iridescent Cardstock Edge Bevel ----
		float thickness = 0.036;
		vec3 p_back = p0 - normal * thickness;
		float t_back = dot(p_back - ro, normal) / denom;
		vec3 hit_b = ro + rd * t_back;
		vec3 rel_b = hit_b - p_back;
		vec2 local_b = vec2(dot(rel_b, right_axis) / card_aspect, dot(rel_b, up_axis));
		float back_d = max(abs(local_b.x), abs(local_b.y));
		float back_mask = 1.0 - smoothstep(1.0 - aa, 1.0 + aa, back_d);
		float bevel_mask = clamp(back_mask - card_mask, 0.0, 1.0);

		if (bevel_mask > 0.01) {
			vec3 bevel_rgb = holo_style > 0
				? mix(accent_color.rgb * 1.15, thin_film_spectrum(local_b.x * 0.8 + local_b.y * 0.9 + rot_rad.y * 3.0), holo_style == 4 ? 0.88 : 0.62)
				: vec3(0.18, 0.22, 0.26);
			out_col = mix(out_col, vec4(bevel_rgb, 1.0), bevel_mask);
		}

		// ---- 4. Composite Card Face + Chromatic Laminated Glare & Brushed Foil Lower Plate ----
		if (card_mask > 0.005) {
			vec4 face = texture(TEXTURE, clamp(card_uv, vec2(0.001), vec2(0.999)));
			vec3 rgb = face.rgb;

			// Physical viewing-angle Fresnel phase shift (grazing angles refract strongly into spectrum!)
			float ndotv = clamp(dot(-rd, normal), 0.55, 1.0);
			float fresnel_angle = clamp((1.0 - ndotv) * 3.8, 0.0, 1.0);
			float ptr_from_center = clamp(length(pointer - vec2(0.5)) * 1.6, 0.0, 1.0);

			// Pointer-tracking Radial Studio Glare (.card__glare via overlay)
			float gdist = length((card_uv - pointer) * vec2(1.0, 1.42));
			float spot = smoothstep(0.95, 0.04, gdist);
			vec3 glare_layer = mix(vec3(0.24, 0.27, 0.32), vec3(0.96, 0.98, 1.0), spot);
			float glare_amt = holo_style > 0
				? (0.16 + 0.32 * hover_lift + 0.14 * ptr_from_center)
				: (0.06 + 0.16 * hover_lift);
			rgb = mix(rgb, blend_overlay(rgb, glare_layer), glare_amt) * mix(0.90, 1.03, (ndotv - 0.55) / 0.45);

			if (holo_style > 0 && foil_intensity > 0.01) {
				// Chromatic-split sweeping holographic laminate reflection band!
				float diag_coord = card_uv.x * 0.68 + card_uv.y * 0.46;
				float diag_pos = 0.56 + rot_rad.y * 1.15 - rot_rad.x * 0.85;
				// RGB dispersion across the sweeping glare edge (real coated foil diffraction!)
				float sweep_r = smoothstep(0.21, 0.0, abs(diag_coord - (diag_pos - 0.022)));
				float sweep_g = smoothstep(0.21, 0.0, abs(diag_coord - diag_pos));
				float sweep_b = smoothstep(0.21, 0.0, abs(diag_coord - (diag_pos + 0.022)));
				vec3 chroma_sweep = vec3(sweep_r, sweep_g, sweep_b) * (0.34 + 0.66 * hover_lift);

				float foil_phase = card_uv.x * 1.55 + card_uv.y * 1.05 + rot_rad.y * 3.6 - rot_rad.x * 2.4 + fresnel_angle * 0.8;
				vec3 prism = thin_film_spectrum(foil_phase);

				// Apply silky chromatic reflection sweep across card surface (soft highlight shoulder prevents white blowout!)
				float face_luma = dot(rgb, vec3(0.299, 0.587, 0.114));
				float sweep_guard = 1.0 - 0.58 * smoothstep(0.42, 0.88, face_luma);
				vec3 sweep_col = mix(chroma_sweep, prism * sweep_g, holo_style == 4 ? 0.78 : 0.62);
				rgb = blend_screen(rgb, sweep_col * 0.15 * sweep_guard * foil_intensity);
				rgb = mix(rgb, blend_color_dodge(max(rgb, vec3(0.05)), sweep_col * 0.28 * sweep_guard * foil_intensity), 0.45);

				// Silky Anodized Brushed Metallic Foil Sheen on Lower Collector Plate (y > 0.56)
				// Ultra-fine satin metallic grain (no chunky diagonal stripes!) while keeping bone-white text crisp!
				float lower_zone = smoothstep(0.52, 0.64, card_uv.y);
				float luma = dot(face.rgb, vec3(0.299, 0.587, 0.114));
				float dark_plate_mask = (1.0 - smoothstep(0.10, 0.30, luma)) * lower_zone;
				if (dark_plate_mask > 0.01) {
					float satin = 0.88 + 0.12 * sin((card_uv.x * 460.0 - card_uv.y * 230.0) + rot_rad.y * 16.0);
					float plate_light = clamp(spot * 0.65 + sweep_g * 0.75 + fresnel_angle * 0.50, 0.0, 1.1);
					vec3 plate_prism = thin_film_spectrum(foil_phase * 0.88 + 0.18);
					float plate_str = (holo_style == 4 ? 0.22 : (holo_style == 3 ? 0.19 : 0.14)) * foil_intensity;
					rgb = blend_screen(rgb, plate_prism * satin * plate_light * dark_plate_mask * plate_str);
				}

				// Blazing Prismatic Foil Catchlight along the Architectural Border Frame
				if (show_foil_rim > 0.5) {
					float bdist = min(min(card_uv.x, 1.0 - card_uv.x), min(card_uv.y, 1.0 - card_uv.y));
					float rim = smoothstep(0.052, 0.006, bdist);
					float rim_flash = 0.45 + 0.55 * sin(card_uv.x * 8.5 - card_uv.y * 6.5 + rot_rad.y * 10.0 + rot_rad.x * 7.0);
					vec3 rim_col = mix(accent_color.rgb * 1.15, prism, holo_style == 4 ? 0.88 : (holo_style == 2 ? 0.72 : 0.58));
					rgb = blend_screen(rgb, rim_col * rim * (0.28 + 0.44 * rim_flash) * foil_intensity);
				}
			} else {
				float diag_pos = 0.56 + rot_rad.y * 1.15 - rot_rad.x * 0.85;
				float sweep = smoothstep(0.18, 0.0, abs((card_uv.x * 0.65 + card_uv.y * 0.45) - diag_pos)) * (0.28 + 0.72 * hover_lift);
				rgb = clamp(rgb + vec3(0.92, 0.96, 1.0) * sweep * 0.065, 0.0, 1.0);
			}

			vec4 final_face = vec4(clamp(rgb, 0.0, 1.0), face.a);
			out_col = mix(out_col, final_face, card_mask * final_face.a);
		}
	}

	COLOR = out_col;
}
