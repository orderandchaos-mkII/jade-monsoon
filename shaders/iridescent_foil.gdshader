shader_type canvas_item;

// High-Craft GPU Thin-Film Iridescent Holographic Foil Shader.
// Physical optical pipeline:
//  - Dual counter-drifting thin-film spectral gratings combined via exclusion + high-contrast saturation
//  - Pointer-focused studio reflection cone (blazing liquid chrome inside light cone, rich contrast outside)
//  - Angularly-keyed winking Cosmos bokeh orbs & chromatic 4-point diffraction starbursts
//  - Neural Depth-Field topographic contour embossing (Full-Art fingerprint foil ridges!)
//  - Genuine CSS color-dodge, overlay, soft-light, hard-light & exclusion blend math

// 0 = Compact CardWidget Art (Depth POM + Depth-Masked Iridescent Holo)
// 1 = Layered Inpainted BG + Sandwiched BG Iridescent Foil (behind FG cutout)
// 2 = Layered FG Cutout + Intra-Subject Depth Relief + Contoured Etch & Rim Iridescence
// 4 = Neural Depth Field Topographic Visualizer
uniform int render_mode_id = 0;

// 0 = Matte, 1 = Cosmos Reverse, 2 = Sunpillar Rare, 3 = Radiant Etch, 4 = Prismatic Secret
uniform int holo_style = 0;

uniform sampler2D depth_tex : hint_default_black;
uniform float has_depth : hint_range(0.0, 1.0) = 0.0;

uniform vec2 tilt = vec2(0.0, 0.0);              // -1.0 .. 1.0 spring-smoothed tilt
uniform vec2 pointer = vec2(0.5, 0.5);           // 0.0 .. 1.0 normalized cursor position
uniform float hover_boost : hint_range(0.0, 1.0) = 0.0;
uniform float depth_parallax : hint_range(0.0, 0.08) = 0.022;
uniform float foil_intensity : hint_range(0.0, 1.5) = 1.0;
uniform vec4 accent_color : source_color = vec4(0.95, 0.72, 0.29, 1.0);
uniform float time_offset = 0.0;

// ---- Optical Composite Blend Modes ----
vec3 blend_color_dodge(vec3 base, vec3 blend) {
	return min(vec3(1.0), base / max(vec3(0.025), vec3(1.0) - clamp(blend, 0.0, 0.975)));
}

vec3 blend_overlay(vec3 base, vec3 blend) {
	vec3 lt = 2.0 * base * blend;
	vec3 gt = 1.0 - 2.0 * (1.0 - base) * (1.0 - blend);
	return mix(lt, gt, step(vec3(0.5), base));
}

vec3 blend_hard_light(vec3 base, vec3 blend) {
	return blend_overlay(blend, base);
}

vec3 blend_soft_light(vec3 base, vec3 blend) {
	vec3 a = 2.0 * base * blend + base * base * (1.0 - 2.0 * blend);
	vec3 b = sqrt(max(base, vec3(0.0))) * (2.0 * blend - 1.0) + 2.0 * base * (1.0 - blend);
	return mix(a, b, step(vec3(0.5), blend));
}

vec3 blend_screen(vec3 base, vec3 blend) {
	return 1.0 - (1.0 - base) * (1.0 - blend);
}

vec3 blend_exclusion(vec3 base, vec3 blend) {
	return base + blend - 2.0 * base * blend;
}

vec3 boost_sat_contrast(vec3 c, float sat, float con) {
	float luma = dot(c, vec3(0.299, 0.587, 0.114));
	vec3 s = mix(vec3(luma), c, sat);
	return clamp((s - vec3(0.5)) * con + vec3(0.5), 0.0, 1.0);
}

// ---- Physical Thin-Film Optical Interference Spectrum (Liquid Oil-Slick Iridescence!) ----
// True phase-shifted R/G/B constructive interference + vivid sunpillar thin-film saturation
vec3 thin_film_spectrum(float phase) {
	vec3 wave = 0.5 + 0.5 * cos(6.2831853 * (phase + vec3(0.00, 0.31, 0.64)));
	// Push chroma cleanly toward electric magenta / molten gold / acid emerald / laser cyan / violet
	return boost_sat_contrast(wave, 1.48, 1.24);
}

float hash21(vec2 p) {
	p = fract(p * vec2(234.34, 435.345));
	p += dot(p, p + 34.23);
	return fract(p.x * p.y);
}

vec2 hash22(vec2 p) {
	float n = sin(dot(p, vec2(41.0, 289.0)));
	return fract(vec2(262144.0, 32768.0) * n);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(hash21(i), hash21(i + vec2(1.0, 0.0)), u.x),
		mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), u.x),
		u.y
	);
}

float fbm2(vec2 p) {
	float v = 0.0;
	v += 0.55 * vnoise(p);
	v += 0.30 * vnoise(p * 2.07 + vec2(5.2, 1.3));
	v += 0.15 * vnoise(p * 4.19 + vec2(1.7, 9.2));
	return v;
}

// Compute smooth 3D surface normal from neural depth field gradient
vec3 depth_surface_normal(vec2 uv) {
	if (has_depth < 0.5) {
		return vec3(0.0, 0.0, 1.0);
	}
	vec2 e = vec2(0.0055, 0.0055);
	float dL = texture(depth_tex, clamp(uv - vec2(e.x, 0.0), 0.0, 1.0)).r;
	float dR = texture(depth_tex, clamp(uv + vec2(e.x, 0.0), 0.0, 1.0)).r;
	float dU = texture(depth_tex, clamp(uv - vec2(0.0, e.y), 0.0, 1.0)).r;
	float dD = texture(depth_tex, clamp(uv + vec2(0.0, e.y), 0.0, 1.0)).r;
	return normalize(vec3((dL - dR) * 4.2, (dU - dD) * 4.2, 0.38));
}

// Directional Studio Reflection Envelope (simulates tilting foil under a bright overhead key light!)
float studio_light_cone(vec2 uv, vec2 eff_ptr, vec2 eff_tilt) {
	// Primary oblique reflection ribbon sweeping across card as tilt changes
	vec2 dir = normalize(vec2(0.76, 0.65));
	float sweep_center = dot(eff_ptr - vec2(0.5), dir) * 1.15 + dot(eff_tilt, vec2(0.32, 0.22));
	float ribbon_d = abs(dot(uv - vec2(0.5), dir) - sweep_center);
	float ribbon = smoothstep(0.68, 0.04, ribbon_d);
	// Radial spotlight centered on pointer
	float spot_d = length((uv - eff_ptr) * vec2(1.0, 1.28));
	float spot = smoothstep(1.05, 0.08, spot_d);
	return clamp(0.28 + ribbon * 0.55 + spot * 0.45, 0.0, 1.25);
}

// ---- LAYER 1: COSMOS GALAXY FOIL (3 Counter-Parallax Layers + Winking Bokeh & Starbursts) ----
vec3 cosmos_iridescence(vec2 uv, vec2 eff_tilt, vec2 eff_ptr, float t, out float star_energy) {
	vec2 bg1 = eff_tilt * 0.30;
	vec2 bg2 = -eff_tilt * 0.42;
	float light_env = studio_light_cone(uv, eff_ptr, eff_tilt);

	// 1. Swirling liquid oil-slick galaxy nebula (dual exclusion-blended spectral fields!)
	float swirl = fbm2(uv * 3.8 + bg1 * 1.6 + vec2(sin(t * 0.22) * 0.15, cos(t * 0.19) * 0.15));
	float swirl2 = fbm2(uv * 7.2 + bg2 * 1.8 + vec2(swirl * 1.4, -swirl * 1.1));
	vec3 spec_a = thin_film_spectrum(uv.x * 1.25 + uv.y * 0.75 + bg1.x * 2.2 + swirl * 0.65);
	vec3 spec_b = thin_film_spectrum(uv.x * 0.85 - uv.y * 1.35 + bg2.y * 2.4 + swirl2 * 0.55);
	vec3 oil_slick = blend_exclusion(spec_a * 0.85, spec_b * 0.85);
	oil_slick = boost_sat_contrast(oil_slick, 1.55, 1.35);
	vec3 accum = oil_slick * (0.34 + 0.52 * smoothstep(0.22, 0.82, swirl * 0.6 + swirl2 * 0.4)) * light_env;

	// 2. Layered Cosmos Holo large circular bokeh orbs (angularly winking on tilt!)
	vec2 g1 = uv * vec2(6.5, 8.5) + bg1 * 2.4;
	vec2 id1 = floor(g1);
	vec2 f1 = fract(g1) - 0.5;
	vec2 r1 = hash22(id1);
	vec2 d1 = f1 - (r1 - 0.5) * 0.52;
	float dist1 = length(d1);
	// Physical facet winking: bright peak when tilt aligns with this foil facet's angle!
	float facet1 = cos(r1.x * 6.2831 + dot(eff_tilt, vec2(4.8, 3.6)) + t * 1.2);
	float wink1 = pow(clamp(facet1 * 0.5 + 0.5, 0.0, 1.0), 2.2);
	float orb_ring = smoothstep(0.30, 0.04, dist1) * (0.65 + 0.35 * smoothstep(0.14, 0.26, dist1));
	orb_ring *= step(0.30, r1.y);
	vec3 col1 = thin_film_spectrum(r1.x * 1.4 + eff_tilt.x * 1.1 + uv.y * 0.5);
	accum += col1 * orb_ring * (0.38 + 1.15 * wink1);

	// 3. Counter-parallax sparkling mid-size foil diamonds & chromatic 4-point diffraction starbursts!
	vec2 g2 = uv * vec2(12.0, 16.0) + bg2 * 3.0;
	vec2 id2 = floor(g2);
	vec2 f2 = fract(g2) - 0.5;
	vec2 r2 = hash22(id2 + vec2(19.7, 7.3));
	vec2 d2 = f2 - (r2 - 0.5) * 0.54;
	float facet2 = cos(r2.y * 6.2831 + dot(eff_tilt, vec2(-6.2, 5.1)) + t * 1.9);
	float wink2 = pow(clamp(facet2 * 0.5 + 0.5, 0.0, 1.0), 3.4);
	float core2 = smoothstep(0.19, 0.015, length(d2)) * step(0.42, r2.x);
	// Chromatic-split 4-point star spikes!
	float spike_x = smoothstep(0.032, 0.0, abs(d2.y)) * smoothstep(0.38, 0.0, abs(d2.x));
	float spike_y = smoothstep(0.032, 0.0, abs(d2.x)) * smoothstep(0.38, 0.0, abs(d2.y));
	float star2 = max(spike_x, spike_y) * step(0.62, r2.x);
	vec3 col2 = thin_film_spectrum(r2.y + eff_tilt.y * 1.3 + uv.x * 0.8);
	vec3 star_rgb = mix(col2, vec3(1.0, 0.98, 1.0), 0.38) * (core2 * 0.85 + star2 * 1.45) * (0.28 + 1.35 * wink2);
	accum += star_rgb;

	// 4. Ultra-fine holographic glitter dust (rapid tilt scintillation!)
	vec2 g3 = uv * vec2(32.0, 44.0) + bg1 * 5.2;
	vec2 id3 = floor(g3);
	vec2 f3 = fract(g3) - 0.5;
	vec2 r3 = hash22(id3 + vec2(41.1, 23.8));
	float wink3 = pow(max(0.0, cos(r3.x * 6.2831 + dot(eff_tilt, vec2(13.0, -11.0)) + t * 2.8)), 5.0);
	float dust = smoothstep(0.24, 0.02, length(f3 - (r3 - 0.5) * 0.45)) * step(0.55, r3.y) * wink3;
	vec3 dust_col = thin_film_spectrum(r3.y + eff_tilt.x * 1.6);
	accum += dust_col * dust * 1.55;

	star_energy = clamp((orb_ring * wink1 * 0.55) + (star2 * wink2 * 1.25) + (dust * 1.35), 0.0, 1.4);
	return clamp(accum, 0.0, 1.6);
}

// ---- LAYER 2: SUNPILLAR RARE FOIL (Liquid Prismatic Beams + Silky Micro-Grating) ----
vec3 sunpillar_iridescence(vec2 uv, vec2 eff_tilt, vec2 eff_ptr) {
	float light_env = studio_light_cone(uv, eff_ptr, eff_tilt);

	// Primary wide silky diagonal Sunpillar beams (115 deg angle, 3.2 vivid spectrum sweeps)
	float angle_a = uv.x * 2.65 + uv.y * 0.78 + eff_tilt.x * 2.1 + eff_tilt.y * 0.65;
	vec3 pillar_a = thin_film_spectrum(angle_a);

	// Counter-drifting secondary interference rainbow (gives true oil-slick chromatic richness!)
	float angle_b = -uv.x * 1.35 + uv.y * 1.95 - eff_tilt.x * 1.5 + eff_tilt.y * 1.85;
	vec3 pillar_b = thin_film_spectrum(angle_b);

	// Exclusion + Screen harmonic fusion (metallic rainbow interference contrast)
	vec3 excl = blend_exclusion(pillar_a * 0.90, pillar_b * 0.78);
	vec3 rainbow = mix(pillar_a, boost_sat_contrast(excl, 1.5, 1.32), 0.52);

	// Silky micro-fine diffraction foil ridges (high frequency, subtle 18% modulation — ZERO chunky jail bars!)
	float micro_fine = 0.86 + 0.14 * sin((uv.x * 360.0 + uv.y * 65.0) + eff_tilt.x * 22.0);
	// Broad smooth specular light waves rolling across the angled beams
	float broad_wave = 0.5 + 0.5 * sin((uv.x * 7.5 + uv.y * 2.4) + eff_tilt.x * 8.5 - eff_tilt.y * 3.5);
	broad_wave = pow(broad_wave, 1.35);

	// Metallic highlight peak right along the specular band
	vec3 sheen = rainbow * micro_fine * (0.48 + 0.85 * broad_wave) * light_env;
	// Subtle specular silver-prism crest on peak angles
	float crest = pow(broad_wave, 4.0) * smoothstep(0.55, 1.15, light_env);
	sheen += mix(rainbow, vec3(1.0), 0.35) * crest * 0.42;
	return clamp(sheen, 0.0, 1.5);
}

// ---- LAYER 3: RADIANT FULL-ART FOIL (Depth-Contoured Fingerprint Etch + Crosshatch) ----
vec3 radiant_etch_iridescence(vec2 uv, float depth_val, vec3 surf_normal, vec2 eff_tilt, vec2 eff_ptr) {
	float light_env = studio_light_cone(uv, eff_ptr, eff_tilt);

	// 1. Real Full-Art Topographic Fingerprint Embossing wrapping around the neural Depth Field!!
	float contour_phase = has_depth > 0.5
		? (depth_val * 74.0 + vnoise(uv * 16.0) * 1.6)
		: ((uv.x * 0.7 + uv.y * 0.7) * 84.0);
	float ridge = sin(contour_phase);
	float ridge_hi = smoothstep(-0.2, 0.85, ridge);
	float ridge_lo = smoothstep(0.2, -0.85, ridge);

	// 2. Ultra-fine 45 / -45 deg diamond crosshatch micro-engraving
	vec2 p = uv * vec2(118.0, 172.0);
	float d1 = sin((p.x + p.y) * 0.7071);
	float d2 = sin((p.x - p.y) * 0.7071);
	float etch_grid = smoothstep(-0.35, 0.85, d1 * d2);

	// 3. Dual-Normal Chromatic Splitting! Alternating etched facets reflect opposite hues!
	vec3 light_dir = normalize(vec3(-eff_tilt.x * 2.8, -eff_tilt.y * 2.8, 1.0));
	vec3 half_vec = normalize(light_dir + vec3(0.0, 0.0, 1.0));
	float ndoth = clamp(dot(surf_normal, half_vec), 0.0, 1.0);
	float fresnel = pow(1.0 - clamp(surf_normal.z, 0.0, 1.0), 1.45);

	float base_phase = (uv.x * 1.6 - uv.y * 1.2) + eff_tilt.x * 1.9 - eff_tilt.y * 1.4 + ndoth * 0.65;
	vec3 hue_a = thin_film_spectrum(base_phase);
	vec3 hue_b = thin_film_spectrum(base_phase + 0.36); // complementary groove sheen!

	vec3 dual_chrome = mix(hue_a, hue_b, ridge_lo * 0.72);
	float spec_peak = pow(ndoth, 3.0) * 0.85 + fresnel * 0.75;
	vec3 etched = dual_chrome * (0.45 + 0.55 * etch_grid) * (0.55 + 0.65 * ridge_hi + 0.45 * ridge_lo) * (0.45 + spec_peak) * light_env;

	// Crisp silver-iridescent micro-glints catching the sculpted depth silhouettes
	float rim_spark = pow(fresnel, 2.2) * (0.5 + 0.5 * ridge_hi) * light_env;
	etched += mix(hue_a, vec3(1.0, 0.99, 0.96), 0.40) * rim_spark * 0.85;
	return clamp(etched, 0.0, 1.6);
}

// ---- Composite Iridescent Foil onto Dark-to-Bright Painted Art Without Washed-Out Greys! ----
// Combines metallic color-dodge (brightens midtones/highlights with pure light) +
// dark-ink-preserving metallic screen-overlay (so even moody obsidian shadows catch real liquid rainbow foil!)
vec3 composite_iridescent_foil(vec3 base, vec3 foil_rgb, float strength, float metallic_lift, float sparkle_boost) {
	// 1. Preserve ink readability while giving dark surfaces a real metallic foil bounce
	float luma = dot(base, vec3(0.299, 0.587, 0.114));
	// Highlight protection: prevent already-bright artwork areas (clouds/water/muzzle flash) from blowing out to white!
	float hi_guard = 1.0 - 0.52 * smoothstep(0.45, 0.92, luma);
	// Foil substrate lift: dark inked pixels reflect vivid metallic chromatic light rather than dead black
	vec3 substrate = max(base, vec3(0.10) * (0.45 + 0.55 * metallic_lift));
	vec3 dodged = blend_color_dodge(substrate, clamp(foil_rgb * (0.58 * hi_guard), 0.0, 0.72));

	// 2. Hard-light / Overlay metallic sheen keeps deep contrast & jewel-tone saturation crisp
	vec3 over = blend_overlay(base, clamp(foil_rgb * 0.72 + vec3(0.16), 0.0, 1.0));

	// 3. Screen-blend vivid saturated iridescent reflections in darker zones (tapered on bright highlights!)
	vec3 screened = blend_screen(base * 0.92, foil_rgb * (0.24 + 0.16 * metallic_lift) * hi_guard);

	// Weight: dark artwork gets rich metallic screen + overlay; mid/bright artwork gets jewel-toned color-dodge + overlay
	vec3 foil_composite = mix(mix(screened, over, 0.42), mix(over, dodged, 0.65), smoothstep(0.14, 0.58, luma));
	vec3 out_rgb = mix(base, foil_composite, clamp(strength, 0.0, 0.92));

	// Direct sparkling starburst / rim micro-glints punch cleanly through at peak angles
	out_rgb += foil_rgb * sparkle_boost * (0.45 + 0.55 * hi_guard);
	return clamp(out_rgb, 0.0, 1.0);
}

vec3 apply_iridescent_foil(vec3 base, vec2 uv, float depth_val, vec3 surf_normal, float mask_weight, vec2 eff_tilt, vec2 eff_ptr, float t) {
	if (holo_style <= 0 || foil_intensity <= 0.01) {
		return base;
	}
	float from_center = clamp(length(eff_ptr - vec2(0.5)) * 1.55, 0.0, 1.0);
	float active = foil_intensity * (0.72 + 0.28 * hover_boost + 0.22 * from_center) * mask_weight;

	vec3 res = base;

	if (holo_style == 1) {
		// COSMOS REVERSE HOLO: Rich swirling oil-slick galaxy + winking bokeh orbs + starbursts!
		float star_e = 0.0;
		vec3 cosmos = cosmos_iridescence(uv, eff_tilt, eff_ptr, t, star_e);
		res = composite_iridescent_foil(res, cosmos, active * 0.92, 0.88, star_e * 0.36 * active);
	} else if (holo_style == 2) {
		// SUNPILLAR RARE HOLO: Silky saturated 6-hue diagonal interference beams!
		vec3 beams = sunpillar_iridescence(uv, eff_tilt, eff_ptr);
		res = composite_iridescent_foil(res, beams, active * 0.88, 0.78, 0.0);
	} else if (holo_style == 3) {
		// RADIANT MICRO-ETCH FOIL: Depth-contoured fingerprint embossing + dual-tone diamond etch!
		vec3 etch = radiant_etch_iridescence(uv, depth_val, surf_normal, eff_tilt, eff_ptr);
		res = composite_iridescent_foil(res, etch, active * 0.90, 0.84, 0.06 * active);
	} else {
		// SECRET PRISMATIC COLLECTOR: Liquid Oil-Slick Cosmos + Sunpillar + Contoured Gold/Prism Etch!
		float star_e = 0.0;
		vec3 cosmos = cosmos_iridescence(uv, eff_tilt, eff_ptr, t, star_e);
		vec3 beams = sunpillar_iridescence(uv, eff_tilt, eff_ptr);
		vec3 etch = radiant_etch_iridescence(uv, depth_val, surf_normal, eff_tilt, eff_ptr);
		vec3 prism_oil = boost_sat_contrast(blend_exclusion(beams * 0.85, etch * 0.78), 1.48, 1.24);
		vec3 combined = cosmos * 0.52 + prism_oil * 0.56 + mix(accent_color.rgb, vec3(1.0, 0.92, 0.58), 0.45) * etch * 0.24;
		res = composite_iridescent_foil(res, clamp(combined, 0.0, 1.35), active * 0.90, 0.88, star_e * 0.34 * active);
	}

	// Compact card radial studio glare
	if (render_mode_id == 0) {
		float gdist = length((uv - eff_ptr) * vec2(1.0, 1.35));
		float glare_spot = smoothstep(0.88, 0.05, gdist);
		vec3 g_tint = mix(vec3(0.20, 0.23, 0.28), mix(vec3(0.95, 0.97, 1.0), thin_film_spectrum(uv.x + uv.y + eff_tilt.x), 0.25), glare_spot);
		res = mix(res, blend_overlay(res, g_tint), (0.20 + 0.34 * hover_boost) * clamp(foil_intensity, 0.4, 1.0));
	}

	return clamp(res, 0.0, 1.0);
}

void fragment() {
	vec2 uv = UV;
	float t = TIME + time_offset;
	// Gentle ambient iridescent tilt sway at rest, full responsive spring tilt on hover
	vec2 idle_sway = vec2(sin(t * 0.62) * 0.18, cos(t * 0.47) * 0.13) * (1.0 - hover_boost * 0.82);
	vec2 eff_tilt = clamp(tilt + idle_sway, vec2(-1.25), vec2(1.25));
	vec2 eff_ptr = clamp(pointer + idle_sway * 0.18, vec2(0.05), vec2(0.95));

	// MODE 4: Neural Depth Field Topographic Visualizer
	if (render_mode_id == 4) {
		float d = has_depth > 0.5 ? texture(depth_tex, uv).r : 0.5;
		vec3 col = mix(vec3(0.04, 0.06, 0.09), vec3(0.0, 0.45, 0.52), smoothstep(0.0, 0.35, d));
		col = mix(col, vec3(0.0, 0.90, 0.78), smoothstep(0.35, 0.62, d));
		col = mix(col, vec3(0.84, 1.0, 0.0), smoothstep(0.62, 0.86, d));
		col = mix(col, vec3(0.97, 0.97, 0.94), smoothstep(0.86, 1.0, d));
		float contour = smoothstep(0.92, 0.98, abs(sin(d * 3.14159 * 12.0)));
		float split_line = smoothstep(0.022, 0.0, abs(d - 0.55));
		col = mix(col, vec3(0.03, 0.04, 0.06), contour * 0.38);
		col = mix(col, vec3(1.0, 0.28, 0.34), split_line * 0.85);
		COLOR = vec4(col, 1.0);
	}
	// MODE 1: Layered Inpainted Background + Sandwiched BG Iridescence (behind FG cutout!)
	else if (render_mode_id == 1) {
		vec4 tex = texture(TEXTURE, uv);
		float d = has_depth > 0.5 ? texture(depth_tex, uv).r : 0.25;
		vec3 norm = vec3(0.0, 0.0, 1.0);
		vec3 out_rgb = apply_iridescent_foil(tex.rgb, uv, d, norm, 1.08, eff_tilt, eff_ptr, t);
		COLOR = vec4(out_rgb, tex.a);
	}
	// MODE 2: Layered Foreground Cutout (Razor-sharp unwarped semantic silhouette + depth-normal 3D lighting & iridescence!)
	else if (render_mode_id == 2) {
		vec2 sample_uv = uv;
		float d = has_depth > 0.5 ? texture(depth_tex, sample_uv).r : 0.78;
		vec4 fg = texture(TEXTURE, sample_uv);
		if (fg.a < 0.01) {
			COLOR = vec4(0.0);
		} else {
			vec3 norm = depth_surface_normal(sample_uv);
			vec3 out_rgb = fg.rgb;
			if (holo_style == 1) {
				// COSMOS REVERSE: Keep foreground subject crisp & bold, wrapping its sculpted silhouette in vivid prismatic Fresnel rim light!
				vec3 light_dir = normalize(vec3(-eff_tilt.x * 2.4, -eff_tilt.y * 2.4, 1.0));
				float fresnel = pow(1.0 - clamp(norm.z, 0.0, 1.0), 1.35);
				float directional = clamp(dot(norm, light_dir) * 0.65 + 0.45, 0.0, 1.0);
				vec3 rim_col = thin_film_spectrum(sample_uv.x * 1.4 - sample_uv.y * 0.9 + eff_tilt.x * 1.6);
				out_rgb = blend_screen(out_rgb, rim_col * fresnel * directional * 0.72 * foil_intensity);
				// Subtle iridescent micro-glint across brightest armor/visor speculars
				float hi = smoothstep(0.55, 0.95, dot(fg.rgb, vec3(0.3, 0.59, 0.11)));
				out_rgb = mix(out_rgb, blend_color_dodge(out_rgb, rim_col * 0.55), hi * 0.42 * foil_intensity);
			} else if (holo_style == 2) {
				// SUNPILLAR: Silky angled diffraction beams shimmer across foreground highlights
				out_rgb = apply_iridescent_foil(out_rgb, sample_uv, d, norm, 0.54, eff_tilt, eff_ptr, t);
			} else if (holo_style == 3) {
				// RADIANT ETCH: Full-Art depth-contoured fingerprint embossing wraps right across the subject!
				out_rgb = apply_iridescent_foil(out_rgb, sample_uv, d, norm, 0.82, eff_tilt, eff_ptr, t);
			} else if (holo_style == 4) {
				// SECRET PRISMATIC: Contoured oil-slick iridescence + depth-normal rim fire across the hero/mech!
				out_rgb = apply_iridescent_foil(out_rgb, sample_uv, d, norm, 0.60, eff_tilt, eff_ptr, t);
			}
			// Subtle glossy key-light specular on sculpted depth contours
			if (has_depth > 0.5) {
				vec3 ld = normalize(vec3(-eff_tilt.x * 2.4, -eff_tilt.y * 2.4, 1.2));
				float spec = pow(max(0.0, dot(norm, ld)), 6.0) * (0.06 + 0.14 * hover_boost);
				out_rgb = clamp(out_rgb + vec3(spec), 0.0, 1.0);
			}
			COLOR = vec4(out_rgb, fg.a);
		}
	}
	// MODE 0: Compact Single-Pass Depth-POM + Depth-Masked Iridescence (Deck Builder & Match Hand!)
	else {
		vec2 sample_uv = uv;
		float d = 0.5;
		if (has_depth > 0.5 && depth_parallax > 0.0005) {
			vec2 cur_uv = uv;
			for (int i = 0; i < 3; i++) {
				d = texture(depth_tex, clamp(cur_uv, vec2(0.005), vec2(0.995))).r;
				cur_uv = uv - eff_tilt * (d - 0.45) * depth_parallax;
			}
			sample_uv = clamp(cur_uv, vec2(0.002), vec2(0.998));
			d = texture(depth_tex, sample_uv).r;
		}
		vec4 tex = texture(TEXTURE, sample_uv);
		vec3 norm = depth_surface_normal(sample_uv);
		float mask_w = 1.0;
		if (has_depth > 0.5) {
			if (holo_style == 1) {
				// Strong vivid Cosmos in BG behind FG subject!
				mask_w = mix(1.08, 0.24, smoothstep(0.46, 0.68, d));
			} else if (holo_style == 2) {
				mask_w = mix(1.0, 0.58, smoothstep(0.50, 0.78, d));
			} else if (holo_style == 4) {
				mask_w = mix(1.08, 0.74, smoothstep(0.54, 0.82, d));
			}
		}
		vec3 out_rgb = apply_iridescent_foil(tex.rgb, sample_uv, d, norm, mask_w, eff_tilt, eff_ptr, t);
		COLOR = vec4(out_rgb, tex.a);
	}
}
