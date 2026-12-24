class_name GraphicChrome
extends Control

## High-Contrast Brutalist Swiss-Industrial Graphic Design System Primitives.
## Inspired by Kseniya Artman's Synthetic Logistics 2024, XCR1/Scorpio telemetry modules,
## and Urban Robotics Initiative poster typography:
##   - Precision viewport registration crop marks, crosshairs (+) & millimeter rulers
##   - Chamfered 45° industrial hardware panels with heavy bottom structural lips
##   - Calibrated millimeter/azimuth ruler strips with Signal Orange pointer carets
##   - Deterministic 2D Data-Matrix stamps, vector barcodes & geometric brand emblems
##   - Mechanical split-flap odometer counters, vertical-slat battery gauges & diagonal-hatch bars
##   - Inverted full-width telemetry ribbons & dot-matrix chevron arrays

var accent_color: Color = Color("#F3EFE8")
var secondary_accent: Color = Color("#C8FF2E")
var sector_code: String = "VESPERA-IV // SEC.04"
var show_bottom_ruler: bool = false


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _draw() -> void:
	var w := size.x
	var h := size.y
	if w < 100.0 or h < 100.0:
		return

	var line_col := Color(1.0, 1.0, 1.0, 0.12)
	var tick_col := Color(0.86, 0.87, 0.85, 0.42)
	var orange_col := secondary_accent * Color(1, 1, 1, 0.72)
	var font := ThemePalette.font_mono if ThemePalette.font_mono != null else ThemeDB.fallback_font

	# Outer 7px architectural margin crop marks (L-brackets)
	var m := 7.0
	var c_len := 16.0
	for corner in [
		[Vector2(m, m), Vector2(1, 0), Vector2(0, 1)],
		[Vector2(w - m, m), Vector2(-1, 0), Vector2(0, 1)],
		[Vector2(m, h - m), Vector2(1, 0), Vector2(0, -1)],
		[Vector2(w - m, h - m), Vector2(-1, 0), Vector2(0, -1)],
	]:
		var p: Vector2 = corner[0]
		var dx: Vector2 = corner[1]
		var dy: Vector2 = corner[2]
		draw_line(p, p + dx * c_len, tick_col, 1.6)
		draw_line(p, p + dy * c_len, tick_col, 1.6)

	# Precision Registration Crosshairs (+) along vertical & horizontal midpoints
	for cp in [Vector2(m + 3.0, h * 0.5), Vector2(w - m - 3.0, h * 0.5)]:
		draw_line(cp - Vector2(4, 0), cp + Vector2(4, 0), orange_col, 1.1)
		draw_line(cp - Vector2(0, 4), cp + Vector2(0, 4), orange_col, 1.1)

	# Micro Swiss Ruler Ticks along left & right vertical seams
	var y := 64.0
	while y < h - 64.0:
		var major := (int(y) % 80 == 0)
		var tlen := 5.5 if major else 2.5
		draw_line(Vector2(m, y), Vector2(m + tlen, y), line_col, 1.0)
		draw_line(Vector2(w - m - tlen, y), Vector2(w - m, y), line_col, 1.0)
		y += 16.0

	# Bottom architectural gutter stamp (placed cleanly inside bottom gutter with flanking orange fiducials!)
	if show_bottom_ruler:
		draw_line(Vector2(m + 22.0, h - m), Vector2(w * 0.5 - 134.0, h - m), line_col, 1.0)
		draw_line(Vector2(w * 0.5 + 134.0, h - m), Vector2(w - m - 22.0, h - m), line_col, 1.0)
		draw_rect(Rect2(w * 0.5 - 130.0, h - m - 2.0, 4.0, 4.0), orange_col, true)
		draw_rect(Rect2(w * 0.5 + 126.0, h - m - 2.0, 4.0, 4.0), orange_col, true)
		draw_string(font, Vector2(w * 0.5 - 120.0, h - 3.5), sector_code, HORIZONTAL_ALIGNMENT_CENTER, 240, 8, Color(1, 1, 1, 0.36))


static func draw_resource_glyph(c: Control, rk: String, center: Vector2, r: float, col: Color) -> void:
	# High-Contrast Tactical crisp geometric vector resource iconography
	match rk:
		"manpower":
			# Dual upward tactical chevron / infantry badge
			var p1 := PackedVector2Array([
				center + Vector2(-r, r * 0.25),
				center + Vector2(0, -r * 0.75),
				center + Vector2(r, r * 0.25),
				center + Vector2(r * 0.58, r * 0.25),
				center + Vector2(0, -r * 0.30),
				center + Vector2(-r * 0.58, r * 0.25),
			])
			c.draw_colored_polygon(p1, col)
			c.draw_rect(Rect2(center.x - r * 0.65, center.y + r * 0.42, r * 1.3, r * 0.36), col, true)
		"alloy":
			# Industrial beveled hex-ingot with precision core cutout
			var pts := PackedVector2Array()
			for i in range(6):
				var ang := deg_to_rad(60.0 * float(i) - 30.0)
				pts.append(center + Vector2(cos(ang), sin(ang)) * r)
			c.draw_colored_polygon(pts, col)
			var inner := PackedVector2Array()
			for i in range(6):
				var ang := deg_to_rad(60.0 * float(i) - 30.0)
				inner.append(center + Vector2(cos(ang), sin(ang)) * (r * 0.42))
			c.draw_colored_polygon(inner, ThemePalette.BG_CARBON)
		"juice":
			# High-voltage bio-fuel bolt
			var bolt := PackedVector2Array([
				center + Vector2(r * 0.15, -r),
				center + Vector2(-r * 0.78, r * 0.08),
				center + Vector2(-r * 0.05, r * 0.08),
				center + Vector2(-r * 0.22, r),
				center + Vector2(r * 0.78, -r * 0.10),
				center + Vector2(r * 0.06, -r * 0.10),
			])
			c.draw_colored_polygon(bolt, col)
		"resin":
			# Amber-Resin prismatic crystal rhomb + inner facet
			var dia := PackedVector2Array([
				center + Vector2(0, -r),
				center + Vector2(r * 0.78, 0),
				center + Vector2(0, r),
				center + Vector2(-r * 0.78, 0),
			])
			c.draw_colored_polygon(dia, col)
			var core := PackedVector2Array([
				center + Vector2(0, -r * 0.42),
				center + Vector2(r * 0.30, 0),
				center + Vector2(0, r * 0.42),
				center + Vector2(-r * 0.30, 0),
			])
			c.draw_colored_polygon(core, ThemePalette.BG_CARBON)
		_:
			c.draw_rect(Rect2(center - Vector2(r * 0.6, r * 0.6), Vector2(r * 1.2, r * 1.2)), col, true)


static func make_ap_pip_bar(cur_ap: int, max_ap: int) -> Control:
	# Tactical Industrial 2x5 Tactile AP Reactor Matrix (chunky notched cells + hollow spent bezels)
	var ctrl := Control.new()
	var cap: int = maxi(10, max_ap)
	var cols: int = 5
	var rows: int = int(ceil(float(cap) / float(cols)))
	var cw: float = 20.0
	var ch: float = 15.0
	var gx: float = 3.0
	var gy: float = 3.0
	var total_w: float = float(cols) * cw + float(cols - 1) * gx + 2.0
	var total_h: float = float(rows) * ch + float(rows - 1) * gy + 2.0
	ctrl.custom_minimum_size = Vector2(total_w, total_h)
	ctrl.draw.connect(func():
		var f: Font = ThemePalette.font_mono_bold if ThemePalette.font_mono_bold != null else ThemeDB.fallback_font
		for i in range(cap):
			var col_i: int = i % cols
			var row_i: int = i / cols
			var rx: float = 1.0 + float(col_i) * (cw + gx)
			var ry: float = 1.0 + float(row_i) * (ch + gy)
			var rect := Rect2(rx, ry, cw, ch)
			if i < cur_ap:
				# Crisp Industrial White active AP cells; last 2 reserve AP flip to Ochre Amber caution with Jet Carbon ink!
				var is_crit := (cur_ap <= 2)
				var fill_c := ThemePalette.SIGNAL_AMBER if is_crit else ThemePalette.INDUSTRIAL_WHITE
				var poly := PackedVector2Array([
					Vector2(rx, ry),
					Vector2(rx + cw - 3.5, ry),
					Vector2(rx + cw, ry + 3.5),
					Vector2(rx + cw, ry + ch),
					Vector2(rx, ry + ch),
				])
				ctrl.draw_colored_polygon(poly, fill_c)
				ctrl.draw_string(f, Vector2(rx, ry + ch - 3.2), "%02d" % (i + 1), HORIZONTAL_ALIGNMENT_CENTER, int(cw - 1.0), 8, ThemePalette.BG_CARBON)
			elif i < max_ap:
				# Spent slot within current round's AP pool (hollow precision bezel)
				ctrl.draw_rect(rect, Color(0.06, 0.085, 0.105, 0.92), true)
				ctrl.draw_rect(rect, ThemePalette.LINE_BRIGHT, false, 1.0)
				ctrl.draw_line(Vector2(rx + 3.0, ry + ch - 3.0), Vector2(rx + cw - 3.0, ry + 3.0), Color(1, 1, 1, 0.16), 1.0)
			else:
				# Unallocated capacity slot (e.g. slots 8-10 when runner-up with 7 AP)
				ctrl.draw_rect(rect, Color(0.03, 0.04, 0.05, 0.72), true)
				ctrl.draw_rect(rect, ThemePalette.LINE_FAINT, false, 1.0)
				ctrl.draw_rect(Rect2(rx + cw * 0.5 - 1.0, ry + ch * 0.5 - 1.0, 2.0, 2.0), ThemePalette.LINE_FAINT, true)
	)
	return ctrl


static func make_resource_icon(rk: String, col: Color, icon_size: float = 14.0) -> Control:
	var ctrl := Control.new()
	ctrl.custom_minimum_size = Vector2(icon_size, icon_size)
	ctrl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ctrl.draw.connect(func():
		GraphicChrome.draw_resource_glyph(ctrl, rk, ctrl.size * 0.5, icon_size * 0.44, col)
	)
	return ctrl


static func make_vp_race_bar(my_vp: int, opp_vp: int, target_vp: int) -> Control:
	# High-contrast dual VP extraction telemetry gauge (Acid Volt player vs Signal Orange opponent)
	var ctrl := Control.new()
	ctrl.custom_minimum_size = Vector2(150.0, 12.0)
	ctrl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ctrl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ctrl.draw.connect(func():
		var w: float = ctrl.size.x
		var h: float = ctrl.size.y
		var tgt: float = maxf(1.0, float(target_vp))
		var my_t: float = clampf(float(my_vp) / tgt, 0.0, 1.0)
		var opp_t: float = clampf(float(opp_vp) / tgt, 0.0, 1.0)
		# Top 5px track: Your VP (Acid Volt) with crisp hardware bezel + diagonal hatch background
		ctrl.draw_rect(Rect2(0.0, 0.0, w, 5.0), Color(0.09, 0.125, 0.155, 0.98), true)
		var hx := 0.0
		while hx < w:
			ctrl.draw_line(Vector2(hx, 5.0), Vector2(hx + 4.0, 0.0), Color(1, 1, 1, 0.08), 1.0)
			hx += 6.0
		ctrl.draw_rect(Rect2(0.5, 0.5, w - 1.0, 4.0), ThemePalette.LINE_BRIGHT * Color(1, 1, 1, 0.65), false, 1.0)
		if my_t > 0.0:
			ctrl.draw_rect(Rect2(0.0, 0.0, maxf(5.0, w * my_t), 5.0), ThemePalette.SIGNAL_VOLT, true)
		# Bottom 4px track: Opponent VP (Swiss Vermilion Red — matches opponent VP numeral!)
		ctrl.draw_rect(Rect2(0.0, 7.0, w, 4.0), Color(0.09, 0.115, 0.135, 0.98), true)
		ctrl.draw_rect(Rect2(0.5, 7.5, w - 1.0, 3.0), ThemePalette.LINE_CRISP, false, 1.0)
		if opp_t > 0.0:
			ctrl.draw_rect(Rect2(0.0, 7.0, maxf(5.0, w * opp_t), 4.0), ThemePalette.SIGNAL_RED, true)
		# Quarter-milestone tick marks across both tracks
		for qi in range(1, 4):
			var qx: float = w * (float(qi) * 0.25)
			ctrl.draw_line(Vector2(qx, 0.0), Vector2(qx, h), Color(0.45, 0.58, 0.66, 0.68), 1.0)
	)
	return ctrl


static func make_hatch_divider(accent: Color = Color("#EAE8E1"), height: float = 6.0) -> Control:
	# Industrial diagonal caution hatch + crisp Swiss structural hairline
	var ctrl := Control.new()
	ctrl.custom_minimum_size = Vector2(0, height)
	ctrl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ctrl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ctrl.draw.connect(func():
		var w := ctrl.size.x
		var h := ctrl.size.y
		ctrl.draw_line(Vector2(0, h * 0.5), Vector2(w, h * 0.5), ThemePalette.LINE_CRISP, 1.0)
		var x := 0.0
		while x < minf(96.0, w):
			ctrl.draw_line(Vector2(x, h), Vector2(x + h, 0), accent * Color(1, 1, 1, 0.65), 1.4)
			x += 7.0
		# Right terminal anchor square (Modular Swiss punctuation!)
		if w > 140.0:
			ctrl.draw_rect(Rect2(w - 5.0, h * 0.5 - 2.0, 5.0, 4.0), accent, true)
	)
	return ctrl


static func make_ruler_strip(accent: Color = Color("#C8FF2E"), height: float = 11.0, pointer_t: float = -1.0, show_center_cross: bool = true) -> Control:
	# Calibrated Swiss millimeter/azimuth ruler strip (Synthetic Logistics 2024 + XCR1 Heading gauge)
	var ctrl := Control.new()
	ctrl.custom_minimum_size = Vector2(0, height)
	ctrl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ctrl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ctrl.draw.connect(func():
		var w := ctrl.size.x
		var h := ctrl.size.y
		if w < 24.0:
			return
		var line_c := Color(1.0, 1.0, 1.0, 0.24)
		var tick_minor := Color(1.0, 1.0, 1.0, 0.16)
		var tick_major := Color(1.0, 1.0, 1.0, 0.42)
		ctrl.draw_line(Vector2(0.0, 0.5), Vector2(w, 0.5), line_c, 1.0)
		var step := 6.0
		var idx := 0
		var x := 0.0
		while x <= w:
			var is_major := (idx % 10 == 0)
			var is_mid := (idx % 5 == 0)
			var tlen := (h - 2.0) if is_major else ((h * 0.58) if is_mid else (h * 0.34))
			var col := accent if (is_major and idx == 0) else (tick_major if is_major else tick_minor)
			ctrl.draw_line(Vector2(x, 1.0), Vector2(x, 1.0 + tlen), col, 1.0)
			x += step
			idx += 1
		if show_center_cross and w > 120.0:
			var cx := w * 0.5
			ctrl.draw_line(Vector2(cx, 0.0), Vector2(cx, h), accent * Color(1, 1, 1, 0.85), 1.2)
		if pointer_t >= 0.0:
			var px := clampf(pointer_t, 0.02, 0.98) * w
			var tri := PackedVector2Array([
				Vector2(px, h * 0.35),
				Vector2(px - 4.0, h),
				Vector2(px + 4.0, h),
			])
			ctrl.draw_colored_polygon(tri, accent)
	)
	return ctrl


static func make_signal_barcode(seed_str: String, accent: Color = Color("#F3EFE8"), width: float = 78.0, height: float = 18.0) -> Control:
	# Deterministic Tactical vector micro-barcode
	var ctrl := Control.new()
	ctrl.custom_minimum_size = Vector2(width, height)
	ctrl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var hval: int = absi(seed_str.hash())
	ctrl.draw.connect(func():
		var x := 0.0
		var bit_i := 0
		while x < width - 2.0:
			var bw := 1.0 + float((hval >> (bit_i % 24)) & 3) * 0.85
			var gap := 1.2 + float((hval >> ((bit_i + 5) % 24)) & 1) * 1.4
			var col := accent if (bit_i % 7 != 0) else (accent * Color(1, 1, 1, 0.5))
			ctrl.draw_rect(Rect2(x, 0.0, minf(bw, width - x), height), col, true)
			x += bw + gap
			bit_i += 1
	)
	return ctrl


static func make_data_matrix(seed_str: String, col: Color = Color("#EBEAE3"), size_px: float = 28.0) -> Control:
	# Authentic deterministic 9x9 Industrial 2D Data-Matrix / QR stamp (Synthetic Logistics 2024)
	var ctrl := Control.new()
	ctrl.custom_minimum_size = Vector2(size_px, size_px)
	ctrl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var h1: int = absi(seed_str.hash())
	var h2: int = absi((seed_str + "_SL24").hash())
	ctrl.draw.connect(func():
		var cells := 9
		var pad := 2.0
		var cw := (size_px - pad * 2.0) / float(cells)
		ctrl.draw_rect(Rect2(0.0, 0.0, size_px, size_px), Color(0.02, 0.03, 0.04, 0.92), true)
		ctrl.draw_rect(Rect2(0.5, 0.5, size_px - 1.0, size_px - 1.0), col * Color(1, 1, 1, 0.35), false, 1.0)
		for row in range(cells):
			for cl in range(cells):
				var on := false
				# DataMatrix solid left & bottom L-finder + alternating top & right clock tracks
				if cl == 0 or row == cells - 1:
					on = true
				elif row == 0:
					on = (cl % 2 == 0)
				elif cl == cells - 1:
					on = (row % 2 == 0)
				else:
					var bit_idx := (row * 7 + cl) % 30
					var src := h1 if ((row + cl) % 2 == 0) else h2
					on = (((src >> bit_idx) & 1) == 1)
				if on:
					ctrl.draw_rect(Rect2(pad + float(cl) * cw, pad + float(row) * cw, cw - 0.3, cw - 0.3), col, true)
	)
	return ctrl


static func make_emblem(kind: String, size_px: float = 22.0, bg_col: Color = Color("#0A0B0D"), fg_col: Color = Color("#EFEFE9")) -> Control:
	# Crisp geometric industrial brand stamps (XCR1 4-point star, Urban Robotics delta/reticle, Routing cube)
	var ctrl := Control.new()
	ctrl.custom_minimum_size = Vector2(size_px, size_px)
	ctrl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ctrl.draw.connect(func():
		var s := size_px
		var c := Vector2(s * 0.5, s * 0.5)
		match kind:
			"star4":
				ctrl.draw_rect(Rect2(0, 0, s, s), bg_col, true)
				ctrl.draw_rect(Rect2(0.5, 0.5, s - 1.0, s - 1.0), fg_col * Color(1, 1, 1, 0.45), false, 1.0)
				var r := s * 0.38
				var m := s * 0.12
				var pts := PackedVector2Array([
					c + Vector2(0, -r), c + Vector2(m, -m),
					c + Vector2(r, 0), c + Vector2(m, m),
					c + Vector2(0, r), c + Vector2(-m, m),
					c + Vector2(-r, 0), c + Vector2(-m, -m),
				])
				ctrl.draw_colored_polygon(pts, fg_col)
			"reticle":
				var b := s * 0.30
				var t := 2.2
				ctrl.draw_line(Vector2(1, 1), Vector2(1 + b, 1), fg_col, t)
				ctrl.draw_line(Vector2(1, 1), Vector2(1, 1 + b), fg_col, t)
				ctrl.draw_line(Vector2(s - 1, 1), Vector2(s - 1 - b, 1), fg_col, t)
				ctrl.draw_line(Vector2(s - 1, 1), Vector2(s - 1, 1 + b), fg_col, t)
				ctrl.draw_line(Vector2(1, s - 1), Vector2(1 + b, s - 1), fg_col, t)
				ctrl.draw_line(Vector2(1, s - 1), Vector2(1, s - 1 - b), fg_col, t)
				ctrl.draw_line(Vector2(s - 1, s - 1), Vector2(s - 1 - b, s - 1), fg_col, t)
				ctrl.draw_line(Vector2(s - 1, s - 1), Vector2(s - 1, s - 1 - b), fg_col, t)
				ctrl.draw_rect(Rect2(c.x - 2.5, c.y - 2.5, 5.0, 5.0), fg_col, true)
			"delta":
				ctrl.draw_circle(c, s * 0.46, bg_col)
				var r2 := s * 0.26
				var tri := PackedVector2Array([
					c + Vector2(0, -r2),
					c + Vector2(r2 * 0.95, r2 * 0.72),
					c + Vector2(-r2 * 0.95, r2 * 0.72),
					c + Vector2(0, -r2),
				])
				ctrl.draw_polyline(tri, fg_col, 2.0)
			"cube":
				var r3 := s * 0.40
				var top_p := PackedVector2Array([
					c + Vector2(0, -r3),
					c + Vector2(r3 * 0.86, -r3 * 0.45),
					c,
					c + Vector2(-r3 * 0.86, -r3 * 0.45),
				])
				ctrl.draw_colored_polygon(top_p, fg_col)
				var left_p := PackedVector2Array([
					c + Vector2(-r3 * 0.86, -r3 * 0.45),
					c,
					c + Vector2(0, r3),
					c + Vector2(-r3 * 0.86, r3 * 0.45),
				])
				ctrl.draw_colored_polygon(left_p, fg_col * Color(0.55, 0.55, 0.55, 1.0))
				var right_p := PackedVector2Array([
					c + Vector2(r3 * 0.86, -r3 * 0.45),
					c + Vector2(r3 * 0.86, r3 * 0.45),
					c + Vector2(0, r3),
					c,
				])
				ctrl.draw_colored_polygon(right_p, bg_col)
				ctrl.draw_polyline(PackedVector2Array([
					c + Vector2(0, -r3), c + Vector2(r3 * 0.86, -r3 * 0.45),
					c + Vector2(r3 * 0.86, r3 * 0.45), c + Vector2(0, r3),
					c + Vector2(-r3 * 0.86, r3 * 0.45), c + Vector2(-r3 * 0.86, -r3 * 0.45),
					c + Vector2(0, -r3)
				]), fg_col, 1.2)
	)
	return ctrl


static func make_dot_chevrons(count: int = 4, col: Color = Color("#0A0B0D"), height: float = 16.0, dir: int = 1) -> Control:
	# Bold 5-dot matrix chevron array (Urban Robotics Initiative poster motif)
	var step := height * 0.72
	var total_w := float(count) * step + height * 0.4
	var ctrl := Control.new()
	ctrl.custom_minimum_size = Vector2(total_w, height)
	ctrl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	ctrl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ctrl.draw.connect(func():
		var r := maxf(1.4, height * 0.105)
		var cy := height * 0.5
		for i in range(count):
			var ox := 4.0 + float(i) * step
			var s := float(dir)
			var dx1 := height * 0.18 * s
			var dx2 := height * 0.36 * s
			var dy1 := height * 0.21
			var dy2 := height * 0.42
			var base_x := ox if dir > 0 else (ox + height * 0.36)
			ctrl.draw_circle(Vector2(base_x, cy - dy2), r, col)
			ctrl.draw_circle(Vector2(base_x + dx1, cy - dy1), r, col)
			ctrl.draw_circle(Vector2(base_x + dx2, cy), r, col)
			ctrl.draw_circle(Vector2(base_x + dx1, cy + dy1), r, col)
			ctrl.draw_circle(Vector2(base_x, cy + dy2), r, col)
	)
	return ctrl


static func make_odometer_counter(value_int: int, digits: int = 4, highlight_last: bool = true, digit_w: float = 20.0, digit_h: float = 28.0, accent_active: Color = Color("#F3EFE8"), accent_last: Color = Color("#C8FF2E")) -> Control:
	# Mechanical split-flap industrial counter (XCR1 Statistics odometer 004805)
	var gap := 2.0
	var total_w := float(digits) * digit_w + float(maxi(0, digits - 1)) * gap
	var ctrl := Control.new()
	ctrl.custom_minimum_size = Vector2(total_w, digit_h)
	ctrl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ctrl.set_meta("odo_val", value_int)
	ctrl.draw.connect(func():
		var val := maxi(0, int(ctrl.get_meta("odo_val", 0)))
		var fmt := "%0" + str(digits) + "d"
		var s := fmt % val
		if s.length() > digits:
			s = s.substr(s.length() - digits, digits)
		var fd: Font = ThemePalette.font_poster if ThemePalette.font_poster != null else ThemeDB.fallback_font
		var started := false
		var fsz := int(digit_h * 0.74)
		for i in range(digits):
			var ch := s.substr(i, 1)
			if ch != "0" or i == digits - 1:
				started = true
			var is_last := (i == digits - 1) and highlight_last
			var rx := float(i) * (digit_w + gap)
			var rect := Rect2(rx, 0.0, digit_w, digit_h)
			if is_last:
				ctrl.draw_rect(rect, accent_last, true)
				ctrl.draw_rect(Rect2(rx, 0.0, digit_w, 2.0), accent_last.lightened(0.25), true)
			else:
				ctrl.draw_rect(rect, Color(0.085, 0.105, 0.120, 0.98), true)
				ctrl.draw_rect(rect, ThemePalette.LINE_CRISP, false, 1.0)
				if started:
					ctrl.draw_rect(Rect2(rx, 0.0, digit_w, 2.0), accent_last, true)
			# Subtle horizontal split-flap center seam
			ctrl.draw_line(Vector2(rx + 1.0, digit_h * 0.5), Vector2(rx + digit_w - 1.0, digit_h * 0.5), Color(0, 0, 0, 0.38), 1.0)
			var ink := ThemePalette.BG_CARBON if is_last else (accent_active if started else Color(0.27, 0.33, 0.38, 0.85))
			ctrl.draw_string(fd, Vector2(rx, digit_h * 0.79), ch, HORIZONTAL_ALIGNMENT_CENTER, int(digit_w), fsz, ink)
	)
	return ctrl


static func make_segmented_slat_bar(filled: int, total: int, warn_slats: int = 4, accent_fill: Color = Color("#C8FF2E"), accent_warn: Color = Color("#FF3B30"), height: float = 12.0) -> Control:
	# XCR1 98% Battery vertical-slat telemetry gauge
	var ctrl := Control.new()
	ctrl.custom_minimum_size = Vector2(80.0, height)
	ctrl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ctrl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ctrl.set_meta("slat_filled", filled)
	ctrl.set_meta("slat_total", maxi(1, total))
	ctrl.draw.connect(func():
		var w := ctrl.size.x
		var h := ctrl.size.y
		var tot := maxi(1, int(ctrl.get_meta("slat_total", 20)))
		var fil := clampi(int(ctrl.get_meta("slat_filled", 0)), 0, tot)
		var gap := 2.0
		var sw := maxf(2.0, (w - gap * float(tot - 1)) / float(tot))
		var drawn := int(floor((w + gap) / (sw + gap)))
		var ratio := float(fil) / float(tot)
		var lit := int(round(ratio * float(drawn)))
		for i in range(drawn):
			var rx := float(i) * (sw + gap)
			if rx + sw > w + 0.5:
				break
			var col := Color(0.14, 0.18, 0.21, 0.62)
			if i < lit:
				col = accent_warn if i < warn_slats else accent_fill
			ctrl.draw_rect(Rect2(rx, 0.0, sw, h), col, true)
	)
	return ctrl


static func make_hatch_progress_bar(ratio: float, accent: Color = Color("#C8FF2E"), height: float = 8.0) -> Control:
	# XCR1 Lifespan diagonal-hatch telemetry progress track
	var ctrl := Control.new()
	ctrl.custom_minimum_size = Vector2(80.0, height)
	ctrl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ctrl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ctrl.set_meta("prog_ratio", clampf(ratio, 0.0, 1.0))
	ctrl.draw.connect(func():
		var w := ctrl.size.x
		var h := ctrl.size.y
		var r := clampf(float(ctrl.get_meta("prog_ratio", 0.0)), 0.0, 1.0)
		var fill_w := w * r
		ctrl.draw_rect(Rect2(0.0, 0.0, w, h), Color(0.05, 0.068, 0.082, 0.96), true)
		var x := fill_w + 2.0
		while x < w:
			ctrl.draw_line(Vector2(x, h), Vector2(x + h * 0.75, 0.0), Color(0.45, 0.54, 0.60, 0.34), 1.0)
			x += 5.0
		if fill_w > 1.0:
			ctrl.draw_rect(Rect2(0.0, 0.0, maxf(3.0, fill_w), h), accent, true)
		ctrl.draw_rect(Rect2(0.5, 0.5, w - 1.0, h - 1.0), ThemePalette.LINE_CRISP, false, 1.0)
	)
	return ctrl


static func make_chamfer_backdrop(bg: Color, border: Color, lip_col: Color, chamfer_px: float = 16.0, top_bar_col: Color = Color(0, 0, 0, 0), show_grid: bool = false) -> Control:
	# XCR1 / Scorpio chamfered 45° bottom-right hardware frame with 3px heavy bottom lip!
	var ctrl := Control.new()
	ctrl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ctrl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ctrl.draw.connect(func():
		var w := ctrl.size.x
		var h := ctrl.size.y
		if w < 30.0 or h < 30.0:
			return
		var ch := minf(chamfer_px, minf(w * 0.25, h * 0.25))
		var poly := PackedVector2Array([
			Vector2(0, 0),
			Vector2(w, 0),
			Vector2(w, h - ch),
			Vector2(w - ch, h),
			Vector2(0, h),
		])
		ctrl.draw_colored_polygon(poly, bg)
		if show_grid:
			var gcol := Color(1, 1, 1, 0.032)
			var step := 28.0
			var gx := step
			while gx < w:
				ctrl.draw_line(Vector2(gx, 2), Vector2(gx, h - 2), gcol, 1.0)
				gx += step
			var gy := step
			while gy < h:
				ctrl.draw_line(Vector2(2, gy), Vector2(w - 2, gy), gcol, 1.0)
				gy += step
		if top_bar_col.a > 0.01:
			ctrl.draw_rect(Rect2(0, 0, w, 3.0), top_bar_col, true)
		# Crisp 1px architectural perimeter
		var outline := PackedVector2Array([
			Vector2(0.5, 0.5),
			Vector2(w - 0.5, 0.5),
			Vector2(w - 0.5, h - ch),
			Vector2(w - ch, h - 0.5),
			Vector2(0.5, h - 0.5),
			Vector2(0.5, 0.5),
		])
		ctrl.draw_polyline(outline, border, 1.2)
		# Signature XCR1 3px heavy structural bottom + chamfer lip
		ctrl.draw_line(Vector2(0.0, h - 1.5), Vector2(w - ch, h - 1.5), lip_col, 3.0)
		ctrl.draw_line(Vector2(w - ch, h - 1.5), Vector2(w - 1.0, h - ch), lip_col, 3.0)
		# Subtle bottom-right inner signal notch triangle
		var tri := PackedVector2Array([
			Vector2(w - ch - 7.0, h - 5.0),
			Vector2(w - ch - 2.0, h - 5.0),
			Vector2(w - ch - 2.0, h - 10.0),
		])
		ctrl.draw_colored_polygon(tri, lip_col * Color(1, 1, 1, 0.72))
	)
	return ctrl


static func make_telemetry_ribbon(left_txt: String, mid_txt: String, right_txt: String, bg_col: Color = Color("#EBEAE3"), ink_col: Color = Color("#07090B"), height: float = 20.0) -> Control:
	# Synthetic Logistics 2024 inverted horizontal segmented telemetry strip with precision vector arrow!
	var ctrl := Control.new()
	ctrl.custom_minimum_size = Vector2(0, height)
	ctrl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ctrl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ctrl.draw.connect(func():
		var w := ctrl.size.x
		var h := ctrl.size.y
		if w < 80.0:
			return
		var fm: Font = ThemePalette.font_mono_bold if ThemePalette.font_mono_bold != null else ThemeDB.fallback_font
		ctrl.draw_rect(Rect2(0, 0, w, h), bg_col, true)
		ctrl.draw_line(Vector2(0, 0.5), Vector2(w, 0.5), ink_col, 1.2)
		ctrl.draw_line(Vector2(0, h - 0.5), Vector2(w, h - 0.5), ink_col, 1.2)
		var x1 := w * 0.36
		var x2 := w * 0.69
		ctrl.draw_line(Vector2(x1, 0), Vector2(x1, h), ink_col * Color(1, 1, 1, 0.45), 1.0)
		ctrl.draw_line(Vector2(x2, 0), Vector2(x2, h), ink_col * Color(1, 1, 1, 0.45), 1.0)
		var by := h * 0.72
		ctrl.draw_string(fm, Vector2(6, by), left_txt, HORIZONTAL_ALIGNMENT_LEFT, int(x1 - 10), 8, ink_col)
		ctrl.draw_string(fm, Vector2(x1 + 6, by), mid_txt, HORIZONTAL_ALIGNMENT_LEFT, int(x2 - x1 - 46), 8, ink_col)
		# Crisp vector telemetry arrow (--->) inside middle segment
		var ay := h * 0.5
		var ax0 := x2 - 38.0
		var ax1 := x2 - 8.0
		if ax1 > ax0 + 8.0:
			ctrl.draw_line(Vector2(ax0, ay), Vector2(ax1, ay), ink_col, 1.2)
			var ah := PackedVector2Array([Vector2(ax1, ay), Vector2(ax1 - 5.0, ay - 3.0), Vector2(ax1 - 5.0, ay + 3.0)])
			ctrl.draw_colored_polygon(ah, ink_col)
		ctrl.draw_string(fm, Vector2(x2 + 6, by), right_txt, HORIZONTAL_ALIGNMENT_RIGHT, int(w - x2 - 12), 8, ink_col)
	)
	return ctrl


static func make_blueprint_bg(accent: Color = Color("#EFEFE9"), show_hatch_band: bool = true) -> Control:
	# Architectural geometric backdrop inspired by XCR1 + Synthetic Logistics 2024 (subtle macro forms & hatch band)
	var ctrl := Control.new()
	ctrl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ctrl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ctrl.draw.connect(func():
		var w := ctrl.size.x
		var h := ctrl.size.y
		if w < 100.0:
			return
		# Subtle macro architectural silhouette slabs
		ctrl.draw_rect(Rect2(w * 0.62, 0.0, w * 0.16, h * 0.34), Color(1, 1, 1, 0.018), true)
		ctrl.draw_rect(Rect2(w * 0.24, h * 0.10, w * 0.14, h * 0.28), Color(1, 1, 1, 0.014), true)
		# Fine 48px blueprint grid
		var gcol := Color(1.0, 1.0, 1.0, 0.025)
		var step := 48.0
		var gx := step
		while gx < w:
			ctrl.draw_line(Vector2(gx, 0), Vector2(gx, h), gcol, 1.0)
			gx += step
		var gy := step
		while gy < h:
			ctrl.draw_line(Vector2(0, gy), Vector2(w, gy), gcol, 1.0)
			gy += step
		# Subtle XCR1 horizontal diagonal-hatch band across upper-mid viewport
		if show_hatch_band:
			var by0 := h * 0.22
			var bh := 96.0
			var hx := -bh
			var hcol := accent * Color(1, 1, 1, 0.028)
			while hx < w + bh:
				ctrl.draw_line(Vector2(hx, by0 + bh), Vector2(hx + bh, by0), hcol, 1.0)
				hx += 10.0
		# Precision alignment dots (+)
		for px in [w * 0.33, w * 0.66]:
			for py in [h * 0.22, h * 0.78]:
				ctrl.draw_line(Vector2(px - 4, py), Vector2(px + 4, py), Color(1, 1, 1, 0.10), 1.0)
				ctrl.draw_line(Vector2(px, py - 4), Vector2(px, py + 4), Color(1, 1, 1, 0.10), 1.0)
	)
	return ctrl


static func make_index_header(idx_code: String, title_txt: String, sub_txt: String, accent: Color, badge_accent: Color = Color(0, 0, 0, 0)) -> HBoxContainer:
	# Modular Swiss-grid page header: Stark Inverse DIN Index Block (ALWAYS Jet Carbon ink!) + Condensed Title
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 10)
	hb.alignment = BoxContainer.ALIGNMENT_CENTER

	var slab_col := badge_accent if badge_accent.a > 0.01 else accent
	var slab_ink := ThemePalette.BG_CARBON

	var block := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = slab_col
	sb.content_margin_left = 9
	sb.content_margin_right = 9
	sb.content_margin_top = 2
	sb.content_margin_bottom = 2
	block.add_theme_stylebox_override("panel", sb)
	hb.add_child(block)

	var idx_l := Label.new()
	idx_l.text = idx_code
	ThemePalette.style_title_label(idx_l, 22, slab_ink)
	idx_l.remove_theme_color_override("font_shadow_color")
	block.add_child(idx_l)

	var title_l := Label.new()
	title_l.text = title_txt.to_upper()
	ThemePalette.style_title_label(title_l, 27, ThemePalette.INDUSTRIAL_WHITE)
	title_l.remove_theme_color_override("font_shadow_color")
	hb.add_child(title_l)

	if sub_txt != "":
		var slash := Label.new()
		slash.text = "//"
		ThemePalette.style_mono_label(slash, 12, accent, true)
		hb.add_child(slash)

		var sub_l := Label.new()
		sub_l.text = sub_txt.to_upper()
		sub_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sub_l.clip_text = true
		sub_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		ThemePalette.style_expanded_label(sub_l, 9, ThemePalette.TEXT_MUTED)
		hb.add_child(sub_l)

	return hb
