class_name GraphicChrome
extends Control

## High-Contrast Graphic-Realism Tactical architectural viewport overlay
## and reusable vector graphic-design primitives (barcodes, modular Swiss rules, index blocks,
## caution hatches, slotted AP rails).

var accent_color: Color = Color("#C8FF2E")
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

	var line_col := Color(1.0, 1.0, 1.0, 0.14)
	var tick_col := accent_color * Color(1, 1, 1, 0.58)
	var font := ThemePalette.font_mono if ThemePalette.font_mono != null else ThemeDB.fallback_font

	# Outer 8px architectural hairline margin crop marks
	var m := 8.0
	var c_len := 18.0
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

	# Precision Registration Crosshairs (+)
	for cp in [Vector2(m + 4, h * 0.5), Vector2(w - m - 4, h * 0.5)]:
		draw_line(cp - Vector2(4, 0), cp + Vector2(4, 0), line_col, 1.0)
		draw_line(cp - Vector2(0, 4), cp + Vector2(0, 4), line_col, 1.0)

	# Micro Swiss Ruler Ticks along left & right vertical seams
	var y := 80.0
	while y < h - 80.0:
		var major := (int(y) % 80 == 0)
		var tlen := 6.0 if major else 3.0
		draw_line(Vector2(m, y), Vector2(m + tlen, y), line_col, 1.0)
		draw_line(Vector2(w - m - tlen, y), Vector2(w - m, y), line_col, 1.0)
		y += 20.0

	if show_bottom_ruler:
		draw_string(font, Vector2(w - 210, h - 12), sector_code, HORIZONTAL_ALIGNMENT_RIGHT, 198, 9, Color(1, 1, 1, 0.32))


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
				# Chamfered top-right corner industrial Acid Volt live action cell!
				var poly := PackedVector2Array([
					Vector2(rx, ry),
					Vector2(rx + cw - 3.5, ry),
					Vector2(rx + cw, ry + 3.5),
					Vector2(rx + cw, ry + ch),
					Vector2(rx, ry + ch),
				])
				ctrl.draw_colored_polygon(poly, ThemePalette.SIGNAL_VOLT)
				ctrl.draw_string(f, Vector2(rx, ry + ch - 3.2), "%02d" % (i + 1), HORIZONTAL_ALIGNMENT_CENTER, int(cw - 1.0), 8, ThemePalette.BG_CARBON)
			elif i < max_ap:
				# Spent slot within current round's AP pool (hollow precision bezel)
				ctrl.draw_rect(rect, Color(0.06, 0.085, 0.105, 0.92), true)
				ctrl.draw_rect(rect, ThemePalette.LINE_BRIGHT, false, 1.0)
				ctrl.draw_line(Vector2(rx + 3.0, ry + ch - 3.0), Vector2(rx + cw - 3.0, ry + 3.0), Color(1, 1, 1, 0.14), 1.0)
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
	# Dual precision VP extraction telemetry gauge (Acid Volt player vs Vermilion opponent)
	var ctrl := Control.new()
	ctrl.custom_minimum_size = Vector2(150.0, 11.0)
	ctrl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ctrl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ctrl.draw.connect(func():
		var w: float = ctrl.size.x
		var h: float = ctrl.size.y
		var tgt: float = maxf(1.0, float(target_vp))
		var my_t: float = clampf(float(my_vp) / tgt, 0.0, 1.0)
		var opp_t: float = clampf(float(opp_vp) / tgt, 0.0, 1.0)
		# Top 5px track: Your VP (Acid Volt) with crisp hardware bezel
		ctrl.draw_rect(Rect2(0.0, 0.0, w, 5.0), Color(0.08, 0.11, 0.14, 0.96), true)
		ctrl.draw_rect(Rect2(0.5, 0.5, w - 1.0, 4.0), ThemePalette.LINE_CRISP, false, 1.0)
		if my_t > 0.0:
			ctrl.draw_rect(Rect2(0.0, 0.0, maxf(4.0, w * my_t), 5.0), ThemePalette.SIGNAL_VOLT, true)
		# Bottom 4px track: Opponent VP (Vermilion)
		ctrl.draw_rect(Rect2(0.0, 7.0, w, 4.0), Color(0.08, 0.11, 0.14, 0.96), true)
		ctrl.draw_rect(Rect2(0.5, 7.5, w - 1.0, 3.0), ThemePalette.LINE_FAINT, false, 1.0)
		if opp_t > 0.0:
			ctrl.draw_rect(Rect2(0.0, 7.0, maxf(4.0, w * opp_t), 4.0), ThemePalette.SIGNAL_RED, true)
		# Quarter-milestone tick marks across both tracks
		for qi in range(1, 4):
			var qx: float = w * (float(qi) * 0.25)
			ctrl.draw_line(Vector2(qx, 0.0), Vector2(qx, h), Color(0.18, 0.24, 0.29, 0.85), 1.0)
	)
	return ctrl


static func make_hatch_divider(accent: Color = Color("#C8FF2E"), height: float = 6.0) -> Control:
	# Industrial diagonal caution hatch + crisp Swiss structural hairline
	var ctrl := Control.new()
	ctrl.custom_minimum_size = Vector2(0, height)
	ctrl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ctrl.draw.connect(func():
		var w := ctrl.size.x
		var h := ctrl.size.y
		ctrl.draw_line(Vector2(0, h * 0.5), Vector2(w, h * 0.5), ThemePalette.LINE_CRISP, 1.0)
		var x := 0.0
		while x < minf(112.0, w):
			ctrl.draw_line(Vector2(x, h), Vector2(x + h, 0), accent * Color(1, 1, 1, 0.82), 1.5)
			x += 7.0
		# Right terminal anchor square (Modular Swiss punctuation!)
		if w > 140.0:
			ctrl.draw_rect(Rect2(w - 5.0, h * 0.5 - 2.0, 5.0, 4.0), accent, true)
	)
	return ctrl


static func make_signal_barcode(seed_str: String, accent: Color = Color("#F3EFE8"), width: float = 78.0, height: float = 18.0) -> Control:
	# Deterministic Tactical deterministic vector micro-barcode
	var ctrl := Control.new()
	ctrl.custom_minimum_size = Vector2(width, height)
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


static func make_index_header(idx_code: String, title_txt: String, sub_txt: String, accent: Color) -> HBoxContainer:
	# Modular Swiss-grid page header: Stark Inverse DIN Index Block + Monumental Condensed Title + Expanded Sub-Tag
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 10)
	hb.alignment = BoxContainer.ALIGNMENT_CENTER

	var block := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = accent
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	sb.content_margin_top = 2
	sb.content_margin_bottom = 2
	block.add_theme_stylebox_override("panel", sb)
	hb.add_child(block)

	var idx_l := Label.new()
	idx_l.text = idx_code
	ThemePalette.style_title_label(idx_l, 22, ThemePalette.BG_CARBON)
	idx_l.remove_theme_color_override("font_shadow_color")
	block.add_child(idx_l)

	var title_l := Label.new()
	title_l.text = title_txt.to_upper()
	ThemePalette.style_title_label(title_l, 26, ThemePalette.BONE_WHITE)
	hb.add_child(title_l)

	if sub_txt != "":
		var slash := Label.new()
		slash.text = "//"
		ThemePalette.style_mono_label(slash, 12, accent, true)
		hb.add_child(slash)

		var sub_l := Label.new()
		sub_l.text = sub_txt.to_upper()
		sub_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ThemePalette.style_expanded_label(sub_l, 10, ThemePalette.TEXT_MUTED)
		hb.add_child(sub_l)

	return hb
