class_name HexBoardView
extends Control

## High-craft textured tactical hex map canvas for Vespera-IV.
## Features:
## - Deterministic rotated UV-mapped painted terrain textures with subtle inner shading
## - Clean outer-boundary Supply Perimeter frontier (zero noisy double-hex clutter)
## - Zero-collision spatial zones per hex (dedicated zones for portraits, HP bars, resource chips, VP)
## - Crisp enlarged HQ / Enclave / Army portrait medallions with vector hero stars (never "0")
## - Auto-centering on viewport resize with zoom/pan controls

signal hex_clicked(tile_key: String, button_index: int)
signal hex_hovered(tile_key: String)
signal board_event_visualized(ev: Dictionary)

var view: Dictionary = {}
var selected_key: String = ""
var hovered_key: String = ""
var move_highlights: Dictionary = {}
var attack_highlights: Dictionary = {}
var range_highlights: Dictionary = {}
var deploy_highlights: Dictionary = {}
var embark_highlights: Dictionary = {}
var unload_highlights: Dictionary = {}
var covert_highlights: Dictionary = {}
var supplied_hexes: Dictionary = {}

# Tutorial high-contrast beacon & trajectory arrow
var tutorial_active_hex: String = ""
var tutorial_arrow_from: String = ""
var tutorial_arrow_to: String = ""
var tutorial_beacon_text: String = ""

var hex_radius: float = 44.0
var zoom: float = 1.0
var pan_offset: Vector2 = Vector2.ZERO
var _dragging: bool = false
var _last_drag_pos: Vector2 = Vector2.ZERO
var _centered_once: bool = false
var _user_panned: bool = false
var _pulse_time: float = 0.0
var _last_event_seq: int = 0
var _active_fx: Array[Dictionary] = [] # {type, actor, from_key, to_key, card_id, age, duration}
var _rotated_hex_uvs: Array[PackedVector2Array] = []
var _portrait_hex_uvs: PackedVector2Array
var _center_crop_uvs: PackedVector2Array


func _ready() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build_uv_tables()
	resized.connect(_on_resized)


func _build_uv_tables() -> void:
	_rotated_hex_uvs.clear()
	for rot_step in range(6):
		var uvs := PackedVector2Array()
		uvs.resize(6)
		for i in range(6):
			var ang := deg_to_rad(60.0 * float((i + rot_step) % 6) - 30.0)
			uvs[i] = Vector2(0.5 + cos(ang) * 0.48, 0.5 + sin(ang) * 0.48)
		_rotated_hex_uvs.append(uvs)

	# Upper-center portrait crop so characters, mechs, and gunships fill hex medallions clearly
	_portrait_hex_uvs = PackedVector2Array()
	_portrait_hex_uvs.resize(6)
	for i in range(6):
		var ang := deg_to_rad(60.0 * float(i) - 30.0)
		_portrait_hex_uvs[i] = Vector2(0.5 + cos(ang) * 0.36, 0.42 + sin(ang) * 0.36)

	# Balanced center crop for HQs, Facilities, and Enclaves
	_center_crop_uvs = PackedVector2Array()
	_center_crop_uvs.resize(6)
	for i in range(6):
		var ang := deg_to_rad(60.0 * float(i) - 30.0)
		_center_crop_uvs[i] = Vector2(0.5 + cos(ang) * 0.40, 0.48 + sin(ang) * 0.40)


func _on_resized() -> void:
	if not view.is_empty() and not _user_panned and size.x > 50.0 and size.y > 50.0:
		center_board()


func _process(delta: float) -> void:
	_pulse_time += delta
	if not _active_fx.is_empty():
		var kept: Array[Dictionary] = []
		for fx in _active_fx:
			fx["age"] = float(fx["age"]) + delta
			if float(fx["age"]) < float(fx["duration"]):
				kept.append(fx)
		_active_fx = kept
	if not view.is_empty():
		queue_redraw()


func set_view(new_view: Dictionary) -> void:
	view = new_view
	if not _centered_once and not view.is_empty() and size.x > 50.0 and size.y > 50.0:
		center_board()
		_centered_once = true
	# Ingest newly emitted visible board events to animate AI & player moves smoothly!
	var evs: Array = view.get("recent_events", [])
	for ev in evs:
		var sq: int = int(ev.get("seq", 0))
		if sq > _last_event_seq:
			_last_event_seq = sq
			var et: String = str(ev.get("type", ""))
			if et != "fog_activity":
				_active_fx.append({
					"type": et,
					"actor": int(ev.get("actor", 0)),
					"from_key": str(ev.get("from_key", "")),
					"to_key": str(ev.get("to_key", "")),
					"card_id": str(ev.get("card_id", "")),
					"age": 0.0,
					"duration": 1.65 if et in ["move", "stage_assault", "reinforce"] else 1.25,
				})
			board_event_visualized.emit(ev)
	queue_redraw()


func center_board() -> void:
	if view.is_empty() or size.x < 50.0 or size.y < 50.0:
		return
	var w := int(view["map"]["width"])
	var h := int(view["map"]["height"])
	var half_w := HexMath.SQRT3 * 0.5 * hex_radius
	var min_x := -half_w
	var max_x := HexMath.SQRT3 * hex_radius * (float(w - 1) + (0.5 if h > 1 else 0.0)) + half_w
	var min_y := -hex_radius
	var max_y := hex_radius * 1.5 * float(h - 1) + hex_radius

	var board_w := max_x - min_x
	var board_h := max_y - min_y
	var pad := 22.0
	var fit_x := (size.x - pad * 2.0) / maxf(1.0, board_w)
	var fit_y := (size.y - pad * 2.0) / maxf(1.0, board_h)
	zoom = clampf(minf(fit_x, fit_y), 0.55, 1.55)

	var board_center := Vector2((min_x + max_x) * 0.5, (min_y + max_y) * 0.5)
	pan_offset = size * 0.5 - board_center * zoom
	_user_panned = false
	queue_redraw()


func adjust_zoom(factor: float) -> void:
	_zoom_at(size * 0.5, factor)


func clear_highlights() -> void:
	move_highlights.clear()
	attack_highlights.clear()
	range_highlights.clear()
	deploy_highlights.clear()
	embark_highlights.clear()
	unload_highlights.clear()
	covert_highlights.clear()
	queue_redraw()


func set_tutorial_guide(active_hex: String, arrow_from: String, arrow_to: String, beacon_text: String) -> void:
	tutorial_active_hex = active_hex
	tutorial_arrow_from = arrow_from
	tutorial_arrow_to = arrow_to
	tutorial_beacon_text = beacon_text
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if view.is_empty():
		return
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed:
			_zoom_at(event.position, 1.12)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed:
			_zoom_at(event.position, 0.89)
		elif event.button_index == MOUSE_BUTTON_MIDDLE or event.button_index == MOUSE_BUTTON_RIGHT:
			_dragging = event.pressed
			_last_drag_pos = event.position
			if event.button_index == MOUSE_BUTTON_RIGHT and not event.pressed:
				var tk := _pick_hex(event.position)
				if tk != "":
					hex_clicked.emit(tk, MOUSE_BUTTON_RIGHT)
		elif event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
			var tk := _pick_hex(event.position)
			if tk != "":
				selected_key = tk
				hex_clicked.emit(tk, MOUSE_BUTTON_LEFT)
				queue_redraw()
	elif event is InputEventMouseMotion:
		if _dragging:
			pan_offset += event.position - _last_drag_pos
			_last_drag_pos = event.position
			_user_panned = true
			queue_redraw()
		else:
			var tk := _pick_hex(event.position)
			if tk != hovered_key:
				hovered_key = tk
				if tk != "":
					hex_hovered.emit(tk)
				queue_redraw()


func _zoom_at(mouse_pos: Vector2, factor: float) -> void:
	var old_zoom := zoom
	zoom = clampf(zoom * factor, 0.55, 2.0)
	var world_before := (mouse_pos - pan_offset) / old_zoom
	pan_offset = mouse_pos - world_before * zoom
	_user_panned = true
	queue_redraw()


func _pick_hex(local_pos: Vector2) -> String:
	var world := (local_pos - pan_offset) / zoom
	var h := HexMath.pixel_to_hex(world, hex_radius)
	var w := int(view["map"]["width"])
	var ht := int(view["map"]["height"])
	if h.x >= 0 and h.x < w and h.y >= 0 and h.y < ht:
		return HexMath.key(h)
	return ""


func _draw() -> void:
	# Subtle deep-carbon tactical war-table backdrop with precision grid ticks
	draw_rect(Rect2(Vector2.ZERO, size), Color("#05090D"), true)
	var grid_col := Color(0.18, 0.28, 0.34, 0.08)
	var gx := 48.0
	while gx < size.x:
		draw_line(Vector2(gx, 0), Vector2(gx, size.y), grid_col, 1.0)
		gx += 48.0
	var gy := 48.0
	while gy < size.y:
		draw_line(Vector2(0, gy), Vector2(size.x, gy), grid_col, 1.0)
		gy += 48.0

	if view.is_empty():
		return

	var font_hdr: Font = ThemePalette.font_display if ThemePalette.font_display != null else ThemeDB.fallback_font
	var font_mono: Font = ThemePalette.font_mono if ThemePalette.font_mono != null else ThemeDB.fallback_font
	var tiles: Dictionary = view["map"]["tiles"]
	var map_w := int(view["map"]["width"])
	var map_h := int(view["map"]["height"])
	var r := hex_radius * zoom
	var viewer := int(view.get("viewer", 0))

	var armies_by_key: Dictionary = {}
	for aid in view.get("armies", {}).keys():
		var a: Dictionary = view["armies"][aid]
		armies_by_key[HexMath.key(Vector2i(int(a["x"]), int(a["y"])))] = a

	# PASS 1: Painted Terrain Hexes + Refined Tactical Grid Seams
	for k in tiles.keys():
		var t: Dictionary = tiles[k]
		var pos := Vector2i(int(t["x"]), int(t["y"]))
		var c := HexMath.hex_to_pixel(pos, hex_radius) * zoom + pan_offset
		var poly := HexMath.hex_polygon(c, r - 0.5)
		var fog := str(t.get("fog", "visible"))
		var terrain := str(t.get("terrain", "clearing"))
		var rot_idx := (pos.x * 5 + pos.y * 11) % 6
		var uvs: PackedVector2Array = _rotated_hex_uvs[rot_idx]

		if fog == "unexplored":
			var fog_tex := CardDB.get_terrain_art("hex_fog_canopy")
			if fog_tex != null:
				var fmod := Color(0.28, 0.36, 0.43, 1.0)
				draw_polygon(poly, PackedColorArray([fmod, fmod, fmod, fmod, fmod, fmod]), uvs, fog_tex)
			else:
				draw_colored_polygon(poly, Color("#080E14"))
			_draw_closed_hex(poly, Color(0.22, 0.34, 0.42, 0.42), 1.0)
		else:
			var t_tex: Texture2D = CardDB.get_terrain_art(terrain)
			var is_grove := bool(t.get("is_grove", false))
			if is_grove and CardDB.get_terrain_art("hex_grove") != null:
				t_tex = CardDB.get_terrain_art("hex_grove")
				uvs = _rotated_hex_uvs[0]

			# Subtle per-hex tonal variation so adjacent tiles read organically
			var tone := 0.93 + float((pos.x * 17 + pos.y * 29) % 13) * 0.011
			var base_v := tone if fog == "visible" else tone * 0.42
			var mod_col := Color(base_v, base_v * 1.02, base_v * 1.04, 1.0)
			if t_tex != null:
				draw_polygon(poly, PackedColorArray([mod_col, mod_col, mod_col, mod_col, mod_col, mod_col]), uvs, t_tex)
			else:
				var fill: Color = ThemePalette.TERRAIN_COLORS.get(terrain, Color("#152026"))
				draw_colored_polygon(poly, fill if fog == "visible" else fill.darkened(0.5))

			var seam := Color(0.32, 0.46, 0.54, 0.34) if fog == "visible" else Color(0.14, 0.20, 0.25, 0.32)
			_draw_closed_hex(poly, seam, 1.0)

	# PASS 2: Clean Outer Supply Perimeter Frontier (draw ONLY boundary edges touching non-supplied hexes!)
	var supply_col := Color(0.0, 0.90, 0.72, 0.52)
	for k in supplied_hexes.keys():
		if not tiles.has(k):
			continue
		var pos := HexMath.parse_key(k)
		var c := HexMath.hex_to_pixel(pos, hex_radius) * zoom + pan_offset
		var poly := HexMath.hex_polygon(c, r - 2.0)
		var dirs: Array = HexMath.ODD_ROW_DIRS if (pos.y & 1) == 1 else HexMath.EVEN_ROW_DIRS
		# Map each of the 6 hex edges (vertex i -> vertex (i+1)%6) to its matching neighbor direction!
		# Pointy-top vertices start at -30 deg (NE-E), 30 deg (SE-E), 90 deg (S), 150 deg (SW), 210 deg (NW), 270 deg (N)
		# Edge 0 (v0->v1): East (+1,0) | Edge 1 (v1->v2): SE | Edge 2 (v2->v3): SW | Edge 3 (v3->v4): West | Edge 4 (v4->v5): NW | Edge 5 (v5->v0): NE
		var edge_to_dir_idx := [0, 5, 4, 3, 2, 1]
		for ei in range(6):
			var nb: Vector2i = pos + dirs[edge_to_dir_idx[ei]]
			var nk := HexMath.key(nb)
			if nb.x < 0 or nb.x >= map_w or nb.y < 0 or nb.y >= map_h or not supplied_hexes.has(nk):
				draw_line(poly[ei], poly[(ei + 1) % 6], supply_col, 2.0, true)

	# PASS 2B: Clean Outer Weapon-Range Perimeter Contour for Selected Ranged Units / Ballistic Silos (zero interior clutter!)
	if not range_highlights.is_empty():
		var rng_col := Color(0.0, 0.90, 1.0, 0.56)
		var edge_to_dir_r := [0, 5, 4, 3, 2, 1]
		for rk in range_highlights.keys():
			if not tiles.has(rk):
				continue
			var rpos := HexMath.parse_key(rk)
			var rc := HexMath.hex_to_pixel(rpos, hex_radius) * zoom + pan_offset
			var rpoly := HexMath.hex_polygon(rc, r - 2.4)
			var rdirs: Array = HexMath.ODD_ROW_DIRS if (rpos.y & 1) == 1 else HexMath.EVEN_ROW_DIRS
			for ei in range(6):
				var rnb: Vector2i = rpos + rdirs[edge_to_dir_r[ei]]
				var rnk := HexMath.key(rnb)
				if rnb.x < 0 or rnb.x >= map_w or rnb.y < 0 or rnb.y >= map_h or not range_highlights.has(rnk):
					draw_line(rpoly[ei], rpoly[(ei + 1) % 6], rng_col, 2.0, true)

	# PASS 3: Tactical Move / Deploy / Attack / Covert Highlights (sleek subtle washes so terrain & tokens stay crystal-clear!)
	for k in tiles.keys():
		var t: Dictionary = tiles[k]
		var pos := Vector2i(int(t["x"]), int(t["y"]))
		var c := HexMath.hex_to_pixel(pos, hex_radius) * zoom + pan_offset
		var poly := HexMath.hex_polygon(c, r - 1.4)
		if deploy_highlights.has(k):
			draw_colored_polygon(poly, ThemePalette.INDUSTRIAL_WHITE * Color(1, 1, 1, 0.14))
			_draw_closed_hex(poly, ThemePalette.INDUSTRIAL_WHITE * Color(1, 1, 1, 0.78), 1.4)
		if move_highlights.has(k):
			draw_colored_polygon(poly, ThemePalette.SIGNAL_VOLT * Color(1, 1, 1, 0.12))
			_draw_closed_hex(poly, ThemePalette.SIGNAL_VOLT * Color(1, 1, 1, 0.62), 1.2)
			draw_circle(c, 2.6 * zoom, ThemePalette.SIGNAL_VOLT * Color(1, 1, 1, 0.58))
		if attack_highlights.has(k):
			draw_colored_polygon(poly, ThemePalette.SIGNAL_RED * Color(1, 1, 1, 0.22))
			_draw_closed_hex(poly, ThemePalette.SIGNAL_RED * Color(1, 1, 1, 0.92), 2.2)
			var a_info = attack_highlights[k]
			if a_info is Dictionary and int(a_info.get("distance", 1)) >= 2:
				var is_safe := bool(a_info.get("outranged", false))
				var apw := (48.0 if is_safe else 34.0) * zoom
				var aph := 12.0 * zoom
				var ar := Rect2(Vector2(c.x - apw * 0.5, c.y - r * 0.84), Vector2(apw, aph))
				draw_rect(ar, ThemePalette.SIGNAL_CYAN if is_safe else ThemePalette.SIGNAL_RED, true)
				var albl := ("SAFE R%d" % int(a_info["distance"])) if is_safe else ("RNG %d" % int(a_info["distance"]))
				draw_string(font_mono, ar.position + Vector2(0, aph - 2.2 * zoom), albl, HORIZONTAL_ALIGNMENT_CENTER, int(apw), int(maxf(7, 8 * zoom)), ThemePalette.BG_CARBON if is_safe else ThemePalette.BONE_WHITE)
		if embark_highlights.has(k):
			draw_colored_polygon(poly, ThemePalette.SIGNAL_AMBER * Color(1, 1, 1, 0.24))
			_draw_closed_hex(poly, ThemePalette.SIGNAL_AMBER, 2.2)
			var epw := 40.0 * zoom
			var eph := 12.0 * zoom
			var er := Rect2(Vector2(c.x - epw * 0.5, c.y - r * 0.82), Vector2(epw, eph))
			draw_rect(er, ThemePalette.SIGNAL_AMBER, true)
			draw_string(font_mono, er.position + Vector2(0, eph - 2.2 * zoom), "▼ LOAD", HORIZONTAL_ALIGNMENT_CENTER, int(epw), int(maxf(7, 8 * zoom)), ThemePalette.BG_CARBON)
		if unload_highlights.has(k):
			var up := 0.5 + 0.5 * sin(_pulse_time * 5.0)
			draw_colored_polygon(poly, ThemePalette.SIGNAL_CYAN * Color(1, 1, 1, 0.16 + 0.10 * up))
			_draw_closed_hex(poly, ThemePalette.SIGNAL_CYAN, 2.4)
			var upw := 40.0 * zoom
			var uph := 12.0 * zoom
			var ur := Rect2(Vector2(c.x - upw * 0.5, c.y - uph * 0.5), Vector2(upw, uph))
			draw_rect(ur, ThemePalette.SIGNAL_CYAN, true)
			draw_string(font_mono, ur.position + Vector2(0, uph - 2.2 * zoom), "▲ DROP", HORIZONTAL_ALIGNMENT_CENTER, int(upw), int(maxf(7, 8 * zoom)), ThemePalette.BG_CARBON)
		if covert_highlights.has(k):
			draw_colored_polygon(poly, ThemePalette.SIGNAL_AMBER * Color(1, 1, 1, 0.22))
			_draw_closed_hex(poly, ThemePalette.SIGNAL_AMBER * Color(1, 1, 1, 0.88), 2.2)

	# PASS 4: Landmarks, Groves, Enclaves, Facilities, Armies & Non-Overlapping Resource Chips
	for k in tiles.keys():
		var t: Dictionary = tiles[k]
		var pos := Vector2i(int(t["x"]), int(t["y"]))
		var c := HexMath.hex_to_pixel(pos, hex_radius) * zoom + pan_offset
		var fog := str(t.get("fog", "visible"))
		var fac: Dictionary = t.get("facility", {})
		var enc: Dictionary = t.get("enclave", {})
		var has_army := armies_by_key.has(k)
		var is_occupied := (not fac.is_empty()) or (not enc.is_empty()) or has_army
		var is_grove := bool(t.get("is_grove", false))

		# 4a. Contested Amber-Resin Grove Tactical Marker (Sleek corner chevrons — NEVER bare debug circles!)
		if is_grove:
			_draw_grove_beacon(c, r, t, fog, viewer, is_occupied, font_mono)

		# 4b. Neutral Enclave Illustrated Camp Token
		if not enc.is_empty():
			_draw_enclave_token(c, r, font_mono)

		# 4c. Facility / HQ Portrait Medallion
		if not fac.is_empty():
			_draw_facility_token(c, r, fac, viewer, font_hdr, font_mono)

		# 4d. Army / Hero Portrait Medallion
		if has_army:
			_draw_army_token(c, r, armies_by_key[k], viewer, font_hdr)

		# 4e. Resource Node Chip (Strictly inside hex chord, zero overhang or token collision!)
		var res: Dictionary = t.get("resource", {})
		if fog != "unexplored" and not res.is_empty():
			_draw_resource_chip(c, r, res, fac, viewer, is_occupied, font_mono)

		# 4f. Tactical Smoke Screen Cloud (blocks Range 2+ standoff fire into/out of hex for 1 opponent turn)
		if fog != "unexplored" and MatchEngine.is_tile_smoked(t):
			_draw_smoke_screen(c, r, font_mono)

	# PASS 4.5: Persistent Pulsing Contested Battles & Directional Assault Vector Arrows!
	_draw_contested_battles(tiles, r, viewer, font_mono)

	# PASS 4.75: Animated AI / Player Move Glides, Trajectory Arrows & Action FX!
	_draw_active_event_fx(tiles, r, viewer)

	# PASS 5: Hover & Surgical Selection Reticle (drawn cleanly on top, strictly inside hex boundary!)
	if hovered_key != "" and hovered_key != selected_key and tiles.has(hovered_key):
		var hp_pos := HexMath.parse_key(hovered_key)
		var hc := HexMath.hex_to_pixel(hp_pos, hex_radius) * zoom + pan_offset
		_draw_closed_hex(HexMath.hex_polygon(hc, r - 1.5), Color(0.95, 0.98, 1.0, 0.45), 1.4)

	if selected_key != "" and tiles.has(selected_key):
		var sp_pos := HexMath.parse_key(selected_key)
		var sc := HexMath.hex_to_pixel(sp_pos, hex_radius) * zoom + pan_offset
		var spoly := HexMath.hex_polygon(sc, r - 1.8)
		_draw_closed_hex(spoly, ThemePalette.SIGNAL_VOLT * Color(1, 1, 1, 0.85), 2.2)
		# Crisp internal vertex accent chevrons (no lines sticking into neighboring hexes!)
		for i in range(6):
			var v0: Vector2 = spoly[i]
			var v_prev: Vector2 = spoly[(i + 5) % 6]
			var v_next: Vector2 = spoly[(i + 1) % 6]
			draw_line(v0, v0.lerp(v_prev, 0.28), ThemePalette.SIGNAL_VOLT, 3.0)
			draw_line(v0, v0.lerp(v_next, 0.28), ThemePalette.SIGNAL_VOLT, 3.0)

	# PASS 6: High-Contrast Pure SL24 Tutorial Move Beacon & Trajectory Arrow
	_draw_tutorial_guides(tiles, r, font_mono)


func _draw_tutorial_guides(tiles: Dictionary, r: float, font_mono: Font) -> void:
	if tutorial_active_hex == "" and tutorial_arrow_from == "":
		return
	var p := 0.5 + 0.5 * sin(_pulse_time * 5.2)
	var orange := ThemePalette.SIGNAL_ORANGE

	if tutorial_arrow_from != "" and tutorial_arrow_to != "" and tiles.has(tutorial_arrow_from) and tiles.has(tutorial_arrow_to):
		var fc := _hex_center(tutorial_arrow_from)
		var tc := _hex_center(tutorial_arrow_to)
		_draw_vector_arrow(fc, tc, orange, 3.6, true)

	if tutorial_active_hex != "" and tiles.has(tutorial_active_hex):
		var c := _hex_center(tutorial_active_hex)
		var outer_r := r + 2.0 + p * 5.5
		var inner_poly := HexMath.hex_polygon(c, r - 1.2)
		var outer_poly := HexMath.hex_polygon(c, outer_r)
		draw_colored_polygon(inner_poly, Color(orange.r, orange.g, orange.b, 0.16 + 0.14 * p))
		_draw_closed_hex(outer_poly, Color(orange.r, orange.g, orange.b, 0.45 + 0.45 * p), 2.4)
		_draw_closed_hex(inner_poly, orange, 3.0)
		# Crisp Industrial White vertex ticks for unmistakable target lock
		for i in range(6):
			var v0: Vector2 = inner_poly[i]
			var vp: Vector2 = inner_poly[(i + 5) % 6]
			var vn: Vector2 = inner_poly[(i + 1) % 6]
			draw_line(v0, v0.lerp(vp, 0.28), ThemePalette.INDUSTRIAL_WHITE, 2.4, true)
			draw_line(v0, v0.lerp(vn, 0.28), ThemePalette.INDUSTRIAL_WHITE, 2.4, true)
		if tutorial_beacon_text != "":
			var pw := maxf(84.0, float(tutorial_beacon_text.length()) * 6.8 + 18.0)
			var ph := 18.0
			var pill := Rect2(Vector2(c.x - pw * 0.5, c.y - r - 22.0 - p * 3.5), Vector2(pw, ph))
			draw_rect(pill, orange, true)
			draw_rect(pill, ThemePalette.BG_CARBON, false, 1.2)
			draw_string(font_mono, Vector2(pill.position.x, pill.position.y + 13.0), "▼ " + tutorial_beacon_text, HORIZONTAL_ALIGNMENT_CENTER, int(pw), 9, ThemePalette.BG_CARBON)


func _draw_closed_hex(poly: PackedVector2Array, col: Color, width: float) -> void:
	draw_polyline(poly, col, width, true)
	draw_line(poly[5], poly[0], col, width, true)


func _draw_grove_beacon(c: Vector2, r: float, t: Dictionary, fog: String, viewer: int, is_occupied: bool, font_mono: Font) -> void:
	var pulse := 0.55 + 0.45 * sin(_pulse_time * 2.6)
	var g_owner := int(t.get("grove_scoring_owner", t.get("owner", -1)))
	var g_contested := bool(t.get("grove_contested", false))
	var g_col := ThemePalette.SIGNAL_AMBER if g_contested else (ThemePalette.SIGNAL_CYAN if g_owner < 0 else (ThemePalette.SIGNAL_VOLT if g_owner == viewer else ThemePalette.SIGNAL_RED))

	# Segmented tactical corner chevrons along hex perimeter
	var poly := HexMath.hex_polygon(c, r - 3.0)
	var chev_col := g_col * Color(1, 1, 1, 0.55 + 0.40 * pulse)
	for i in range(6):
		var v: Vector2 = poly[i]
		var vp: Vector2 = poly[(i + 5) % 6]
		var vn: Vector2 = poly[(i + 1) % 6]
		draw_line(v, v.lerp(vp, 0.26), chev_col, 2.2, true)
		draw_line(v, v.lerp(vn, 0.26), chev_col, 2.2, true)

	if fog == "unexplored":
		# Orbital scan telemetry tag centered cleanly inside unexplored fog hex
		var pw := 44.0 * zoom
		var ph := 14.0 * zoom
		var pill := Rect2(c - Vector2(pw * 0.5, ph * 0.5), Vector2(pw, ph))
		draw_rect(pill, Color(0.03, 0.06, 0.09, 0.86), true)
		draw_rect(pill, g_col * Color(1, 1, 1, 0.72), false, 1.0)
		draw_string(font_mono, pill.position + Vector2(0, ph - 3.2 * zoom), "GROVE", HORIZONTAL_ALIGNMENT_CENTER, int(pw), int(maxf(8, 9 * zoom)), g_col)
	elif not is_occupied:
		# Explored empty Grove: compact +1VP tag cleanly inside upper interior chord (cyan = unheld!)
		var pw := 30.0 * zoom
		var ph := 12.0 * zoom
		var pill := Rect2(Vector2(c.x - pw * 0.5, c.y - r * 0.56), Vector2(pw, ph))
		draw_rect(pill, Color(0.03, 0.05, 0.07, 0.90), true)
		draw_rect(pill, g_col, false, 1.0)
		draw_string(font_mono, pill.position + Vector2(0, ph - 2.6 * zoom), "+1VP", HORIZONTAL_ALIGNMENT_CENTER, int(pw), int(maxf(8, 8.5 * zoom)), g_col)
	elif g_owner >= 0 or g_contested:
		# Occupied Grove actively scoring VP (or contested): crisp badge tucked at upper chord so active VP control is unmistakable!
		var btxt := "0VP" if g_contested else "+1VP"
		var pw2 := 30.0 * zoom
		var ph2 := 11.5 * zoom
		var pill2 := Rect2(Vector2(c.x - pw2 * 0.5, c.y - r * 0.84), Vector2(pw2, ph2))
		draw_rect(pill2, g_col, true)
		draw_rect(pill2, ThemePalette.BG_CARBON, false, 1.0)
		draw_string(font_mono, pill2.position + Vector2(0, ph2 - 2.4 * zoom), btxt, HORIZONTAL_ALIGNMENT_CENTER, int(pw2), int(maxf(8, 8.2 * zoom)), ThemePalette.BG_CARBON)


func _draw_resource_chip(c: Vector2, r: float, res: Dictionary, fac: Dictionary, viewer: int, is_occupied: bool, font_mono: Font) -> void:
	var rtype := str(res.get("type", ""))
	var ryield := int(res.get("yield", 1))
	var rcol: Color = ThemePalette.RESOURCE_COLORS.get(rtype, ThemePalette.AMBER)
	var short_code := str(ThemePalette.RESOURCE_SHORT.get(rtype, "?"))
	var active_col: bool = (not fac.is_empty()) and str(fac.get("facility_kind", "")) == "collector" and int(fac.get("disabled_rounds", 0)) <= 0
	var harvest_amt: int = ryield + (1 if (active_col and fac.get("abilities", []).has("harvest_bonus")) else 0)

	if is_occupied:
		# Compact corner badge tucked cleanly on top-left shoulder of token (mirrors top-right count badge, strictly inside hex!)
		var br := 8.8 * zoom
		var bp := c + Vector2(-r * 0.38, -r * 0.34)
		var ring_col: Color = (ThemePalette.SIGNAL_VOLT if int(fac.get("owner", -1)) == viewer else ThemePalette.SIGNAL_RED) if active_col else rcol
		draw_circle(bp, br, Color(0.03, 0.045, 0.06, 0.96))
		draw_arc(bp, br, 0.0, TAU, 16, ring_col, 2.0 if active_col else 1.4, true)
		var mini_tag := ("+%d" % harvest_amt) if active_col else ("%s%d" % [short_code.substr(0, 1), ryield])
		draw_string(font_mono, bp + Vector2(-br, br * 0.38), mini_tag, HORIZONTAL_ALIGNMENT_CENTER, int(br * 2.0), int(maxf(8, 8.5 * zoom)), ring_col.lightened(0.15) if active_col else rcol.lightened(0.2))
		return

	var rtag := "%s%d" % [short_code, ryield]
	var pw := 34.0 * zoom
	var ph := 14.0 * zoom
	var py := c.y + r * 0.24
	var rect := Rect2(Vector2(c.x - pw * 0.5, py), Vector2(pw, ph))

	draw_rect(rect, Color(0.03, 0.045, 0.06, 0.92), true)
	draw_rect(Rect2(rect.position.x, rect.position.y, 2.8 * zoom, ph), rcol, true)
	draw_rect(rect, rcol * Color(1, 1, 1, 0.65), false, 1.0)
	var f_din: Font = ThemePalette.font_condensed if ThemePalette.font_condensed != null else font_mono
	draw_string(
		f_din,
		Vector2(rect.position.x + 2.5 * zoom, rect.position.y + ph - 2.6 * zoom),
		rtag,
		HORIZONTAL_ALIGNMENT_CENTER,
		int(pw - 3.0 * zoom),
		int(maxf(8, 10.0 * zoom)),
		rcol.lightened(0.18)
	)


func _draw_enclave_token(c: Vector2, r: float, font_mono: Font) -> void:
	var tc := c + Vector2(0, -r * 0.03)
	var er := r * 0.62
	var epoly := HexMath.hex_polygon(tc, er)
	draw_colored_polygon(HexMath.hex_polygon(tc + Vector2(0, 2.5), er + 1.5), Color(0, 0, 0, 0.72))

	var enc_tex := CardDB.get_terrain_art("hex_enclave")
	if enc_tex != null:
		var bright := Color(1.24, 1.18, 1.10, 1.0)
		draw_polygon(epoly, PackedColorArray([bright, bright, bright, bright, bright, bright]), _center_crop_uvs, enc_tex)
	else:
		draw_colored_polygon(epoly, Color(0.22, 0.14, 0.06, 0.95))
	_draw_closed_hex(epoly, ThemePalette.SIGNAL_AMBER, 2.0)

	var pw := 34.0 * zoom
	var ph := 13.0 * zoom
	var pill := Rect2(Vector2(c.x - pw * 0.5, tc.y + er * 0.36), Vector2(pw, ph))
	draw_rect(pill, Color(0.03, 0.04, 0.05, 0.94), true)
	draw_rect(pill, ThemePalette.SIGNAL_AMBER, false, 1.0)
	draw_string(font_mono, pill.position + Vector2(0, ph - 2.8 * zoom), "ENC", HORIZONTAL_ALIGNMENT_CENTER, int(pw), int(maxf(8, 9 * zoom)), ThemePalette.SIGNAL_AMBER)


func _draw_facility_token(c: Vector2, r: float, fac: Dictionary, viewer: int, font_hdr: Font, font_mono: Font) -> void:
	var fowner := int(fac.get("owner", -1))
	var rim := ThemePalette.SIGNAL_VOLT if fowner == viewer else ThemePalette.SIGNAL_RED
	var is_hq := str(fac.get("card_type", "")) == "hq"
	var tc := c + Vector2(0, -r * 0.04)
	var fr := r * (0.70 if is_hq else 0.58)
	var poly := HexMath.hex_polygon(tc, fr)

	# Solid matte shadow pedestal so token pops crisply off terrain
	draw_colored_polygon(HexMath.hex_polygon(tc + Vector2(0, 2.5), fr + 1.5), Color(0, 0, 0, 0.78))

	var art_tex := CardDB.get_card_art(str(fac.get("id", "")))
	if art_tex != null:
		var lift := Color(1.16, 1.16, 1.16, 1.0)
		draw_polygon(poly, PackedColorArray([lift, lift, lift, lift, lift, lift]), _center_crop_uvs, art_tex)
	else:
		draw_colored_polygon(poly, ThemePalette.faction_color(str(fac.get("faction", "neutral"))).darkened(0.4))

	_draw_closed_hex(poly, rim, 2.6 if is_hq else 2.0)

	# Crisp inverse tag plate along lower chord (explicitly highlights Forward Spawn Hubs!)
	var fk_tag := str(fac.get("facility_kind", "fac"))
	var tag := "HQ" if is_hq else ("FB" if fk_tag == "firebase" else ("FOB" if fk_tag == "outpost" else ("MKT" if fk_tag == "market" else ("SILO" if fk_tag == "silo" else ("AIR" if fk_tag == "airbase" else fk_tag.substr(0, 3).to_upper())))))
	var is_spawn_hub: bool = is_hq or fk_tag == "firebase" or fk_tag == "outpost"
	var pw := (28.0 if is_hq else 32.0) * zoom
	var ph := 14.0 * zoom
	var pill := Rect2(Vector2(c.x - pw * 0.5, tc.y + fr * 0.34), Vector2(pw, ph))
	draw_rect(pill, rim if is_hq else Color(0.03, 0.05, 0.07, 0.94), true)
	draw_rect(pill, ThemePalette.SIGNAL_VOLT if (is_spawn_hub and not is_hq and fowner == viewer) else rim, false, 1.4 if is_spawn_hub else 1.2)
	draw_string(
		font_hdr if is_hq else font_mono,
		pill.position + Vector2(0, ph - 2.6 * zoom),
		tag,
		HORIZONTAL_ALIGNMENT_CENTER,
		int(pw),
		int(maxf(9, (11 if is_hq else 9) * zoom)),
		ThemePalette.BG_CARBON if is_hq else (ThemePalette.SIGNAL_VOLT if (is_spawn_hub and fowner == viewer) else ThemePalette.BONE_WHITE)
	)

	if int(fac.get("disabled_rounds", 0)) > 0:
		var sp := Rect2(Vector2(c.x - 16 * zoom, tc.y - fr * 0.65), Vector2(32 * zoom, 12 * zoom))
		draw_rect(sp, ThemePalette.SIGNAL_RED, true)
		draw_string(font_mono, sp.position + Vector2(0, 9.5 * zoom), "SAB", HORIZONTAL_ALIGNMENT_CENTER, int(sp.size.x), int(maxf(8, 8.5 * zoom)), ThemePalette.BG_CARBON)


func _draw_army_token(c: Vector2, r: float, army: Dictionary, viewer: int, font_hdr: Font) -> void:
	var owner_idx := int(army.get("owner", 0))
	var is_mine := owner_idx == viewer
	var rim := ThemePalette.SIGNAL_VOLT if is_mine else ThemePalette.SIGNAL_RED
	var units: Array = army.get("units", [])
	var hero: Dictionary = army.get("hero", {})
	var has_hero := not hero.is_empty()

	var lead_id := ""
	if has_hero:
		lead_id = str(hero.get("id", hero.get("card_id", "")))
	elif not units.is_empty():
		lead_id = str(units[0].get("id", units[0].get("card_id", "")))

	var tc := c + Vector2(0, -r * 0.06)
	var tr := r * 0.66
	var poly := HexMath.hex_polygon(tc, tr)
	var is_stealth := bool(army.get("stealthed", false))

	# Shadow pedestal for clear figure-ground separation
	draw_colored_polygon(HexMath.hex_polygon(tc + Vector2(0, 2.5), tr + 1.8), Color(0, 0, 0, 0.80))

	if is_stealth:
		_draw_closed_hex(HexMath.hex_polygon(tc, tr + 3.2), ThemePalette.SIGNAL_CYAN * Color(1, 1, 1, 0.85), 1.8)

	var art_tex := CardDB.get_card_art(lead_id)
	var tint := Color(0.88, 1.08, 1.18, 0.90) if is_stealth else Color(1.18, 1.18, 1.18, 1.0)
	if art_tex != null:
		draw_polygon(poly, PackedColorArray([tint, tint, tint, tint, tint, tint]), _portrait_hex_uvs, art_tex)
	else:
		draw_colored_polygon(poly, ThemePalette.faction_color("neutral").darkened(0.35))

	_draw_closed_hex(poly, rim, 2.4)

	# Top-right force count / vector hero star badge (NEVER shows "0"!)
	var total_members := units.size() + (1 if has_hero else 0)
	var br := 9.2 * zoom
	var badge_p := tc + Vector2(tr * 0.52, -tr * 0.44)
	draw_circle(badge_p, br, Color(0.03, 0.045, 0.06, 0.96))
	draw_arc(badge_p, br, 0.0, TAU, 18, ThemePalette.AMBER if has_hero else rim, 1.6, true)
	if has_hero and units.is_empty():
		# Solo Hero: draw crisp vector 5-point gold star!
		_draw_vector_star(badge_p, br * 0.62, br * 0.28, ThemePalette.AMBER_LIGHT)
	else:
		draw_string(
			font_hdr,
			badge_p + Vector2(-br, br * 0.42),
			str(total_members),
			HORIZONTAL_ALIGNMENT_CENTER,
			int(br * 2.0),
			int(maxf(9, 11 * zoom)),
			ThemePalette.AMBER_LIGHT if has_hero else ThemePalette.BONE_WHITE
		)
		if has_hero:
			# Mini star accent right next to count when Hero leads squad
			_draw_vector_star(badge_p + Vector2(-br * 0.88, -br * 0.55), 4.8 * zoom, 2.2 * zoom, ThemePalette.AMBER_LIGHT)

	# Top-center tactical airspace / AA micro-tag (cleanly perched above hex peak, zero collision with resource chips or force count!)
	var is_air_u := MatchEngine.is_flying_army(army)
	var is_aa_u := MatchEngine._army_has_ability_static(army, "anti_air")
	var t_cap := MatchEngine.get_transport_capacity(army)
	var cargo_arr_b: Array = army.get("cargo", [])
	var cargo_cnt: int = cargo_arr_b.size()
	var font_m_tok: Font = ThemePalette.font_mono_bold if ThemePalette.font_mono_bold != null else font_hdr
	if (is_air_u or is_aa_u) and str(army.get("committed_to", "")) == "":
		var mtag := "AA" if is_aa_u else "AIR"
		var mcol := ThemePalette.SIGNAL_RED if is_aa_u else ThemePalette.SIGNAL_CYAN
		var mpw := 24.0 * zoom
		var mph := 10.5 * zoom
		var mpos := Vector2(c.x - mpw * 0.5, tc.y - tr * 0.98)
		draw_rect(Rect2(mpos, Vector2(mpw, mph)), Color(0.03, 0.04, 0.05, 0.96), true)
		draw_rect(Rect2(mpos, Vector2(mpw, mph)), mcol, false, 1.1)
		draw_string(font_m_tok, mpos + Vector2(0, mph - 1.8 * zoom), mtag, HORIZONTAL_ALIGNMENT_CENTER, int(mpw), int(maxf(7, 7.5 * zoom)), mcol)

	# Crisp HP bar tucked neatly along bottom interior chord
	var sum_hp := 0
	var max_hp := 0
	for u in units:
		sum_hp += int(u.get("hp", 1))
		max_hp += int(u.get("max_hp", 1))
	if has_hero:
		sum_hp += int(hero.get("hp", 1))
		max_hp += int(hero.get("max_hp", 1))
	var ratio := clampf(float(sum_hp) / maxf(1.0, float(max_hp)), 0.0, 1.0)
	var bar_w := tr * 1.32
	var bar_h := maxf(4.0, 5.0 * zoom)
	var bar_pos := Vector2(c.x - bar_w * 0.5, tc.y + tr * 0.68)
	draw_rect(Rect2(bar_pos - Vector2(1, 1), Vector2(bar_w + 2, bar_h + 2)), Color(0.02, 0.03, 0.04, 0.96), true)
	draw_rect(Rect2(bar_pos, Vector2(bar_w, bar_h)), Color(0.12, 0.15, 0.18, 0.95), true)
	draw_rect(Rect2(bar_pos, Vector2(bar_w * ratio, bar_h)), rim, true)

	# Transport APC/Chopper Cargo Capacity Pill!
	if t_cap > 0:
		var cpw := 38.0 * zoom
		var cph := 11.5 * zoom
		var cpos_b := Vector2(c.x - cpw * 0.5, bar_pos.y + bar_h + 2.0 * zoom)
		var loaded := cargo_cnt > 0
		draw_rect(Rect2(cpos_b, Vector2(cpw, cph)), ThemePalette.SIGNAL_AMBER if loaded else Color(0.04, 0.05, 0.06, 0.94), true)
		draw_rect(Rect2(cpos_b, Vector2(cpw, cph)), ThemePalette.SIGNAL_AMBER, false, 1.1)
		draw_string(font_m_tok, cpos_b + Vector2(0, cph - 2.0 * zoom), "APC %d/%d" % [cargo_cnt, t_cap], HORIZONTAL_ALIGNMENT_CENTER, int(cpw), int(maxf(7, 7.5 * zoom)), ThemePalette.BG_CARBON if loaded else ThemePalette.SIGNAL_AMBER)


func _draw_vector_star(center: Vector2, outer_r: float, inner_r: float, col: Color) -> void:
	var pts := PackedVector2Array()
	pts.resize(10)
	for i in range(10):
		var ang := deg_to_rad(float(i) * 36.0 - 90.0)
		var rad := outer_r if (i % 2 == 0) else inner_r
		pts[i] = center + Vector2(cos(ang) * rad, sin(ang) * rad)
	draw_colored_polygon(pts, col)


func _hex_center(tk: String) -> Vector2:
	var p := HexMath.parse_key(tk)
	return HexMath.hex_to_pixel(p, hex_radius) * zoom + pan_offset


func _draw_vector_arrow(from_pt: Vector2, to_pt: Vector2, col: Color, width: float, animate_flow: bool = true) -> void:
	var dir := to_pt - from_pt
	var dist := dir.length()
	if dist < 8.0:
		return
	var u := dir / dist
	var perp := Vector2(-u.y, u.x)
	var start := from_pt + u * (14.0 * zoom)
	var tip := to_pt - u * (18.0 * zoom)
	if (tip - start).dot(u) <= 4.0:
		start = from_pt
		tip = to_pt

	# Dark halo underlay so arrow pops crisply over busy jungle art
	draw_line(start, tip, Color(0.02, 0.03, 0.04, 0.85), width + 2.6, true)
	draw_line(start, tip, col, width, true)

	# Animated energy pulse chevrons traveling down the assault/move vector
	if animate_flow:
		var seg_len := (tip - start).length()
		var phase := fmod(_pulse_time * 1.4, 1.0)
		for k in range(2):
			var t := fmod(phase + float(k) * 0.5, 1.0)
			var mp := start.lerp(tip, t)
			var cs := 5.5 * zoom
			draw_line(mp - u * cs + perp * cs * 0.65, mp + u * 2.0, Color.WHITE * Color(1, 1, 1, 0.9), 1.8, true)
			draw_line(mp - u * cs - perp * cs * 0.65, mp + u * 2.0, Color.WHITE * Color(1, 1, 1, 0.9), 1.8, true)

	# Sharp Geometric triangular arrowhead
	var ah := 10.0 * zoom
	var aw := 6.5 * zoom
	var head := PackedVector2Array([
		tip + u * (4.0 * zoom),
		tip - u * ah + perp * aw,
		tip - u * ah - perp * aw,
	])
	draw_colored_polygon(head, col)


func _draw_contested_battles(tiles: Dictionary, r: float, viewer: int, font_mono: Font) -> void:
	var battles: Array = view.get("contested_battles", [])
	if battles.is_empty():
		return
	var pulse := 0.55 + 0.45 * sin(_pulse_time * 5.2)
	for bat in battles:
		var tk := str(bat.get("target_key", ""))
		if not tiles.has(tk):
			continue
		var tc := _hex_center(tk)
		var poly := HexMath.hex_polygon(tc, r - 1.4)
		var red := ThemePalette.SIGNAL_RED
		draw_colored_polygon(poly, Color(red.r, red.g, red.b, 0.16 + 0.10 * pulse))
		_draw_closed_hex(poly, red * Color(1, 1, 1, 0.72 + 0.28 * pulse), 2.6)

		# Directional assault arrows from every committed attacker hex into this contested hex
		var fkeys: Dictionary = bat.get("from_keys", {})
		for raw_aid in bat.get("attacker_army_ids", []):
			var aid := str(raw_aid)
			var fk := str(fkeys.get(aid, ""))
			if fk != "" and tiles.has(fk) and fk != tk:
				var fc := _hex_center(fk)
				var arrow_col := ThemePalette.SIGNAL_AMBER if int(bat.get("attacker_idx", -1)) == viewer else ThemePalette.SIGNAL_RED
				_draw_vector_arrow(fc, tc, arrow_col, 2.8, true)
				# Small ASSAULT lock badge at top of committed attacker hex
				var apw := 52.0 * zoom
				var aph := 11.5 * zoom
				var apill := Rect2(Vector2(fc.x - apw * 0.5, fc.y - r * 0.78), Vector2(apw, aph))
				draw_rect(apill, Color(0.03, 0.04, 0.05, 0.94), true)
				draw_rect(apill, arrow_col, false, 1.0)
				draw_string(font_mono, apill.position + Vector2(0, aph - 2.2 * zoom), "ASSAULT", HORIZONTAL_ALIGNMENT_CENTER, int(apw), int(maxf(7, 7.0 * zoom)), arrow_col)

		# Stark inverse "CONTESTED" beacon pill on target hex
		var pw := 64.0 * zoom
		var ph := 13.0 * zoom
		var pill := Rect2(Vector2(tc.x - pw * 0.5, tc.y - r * 0.80), Vector2(pw, ph))
		draw_rect(pill, red, true)
		draw_string(font_mono, pill.position + Vector2(0, ph - 2.6 * zoom), "CONTESTED", HORIZONTAL_ALIGNMENT_CENTER, int(pw), int(maxf(7, 7.2 * zoom)), ThemePalette.BG_CARBON)


func _draw_active_event_fx(tiles: Dictionary, r: float, viewer: int) -> void:
	for fx in _active_fx:
		var et := str(fx.get("type", ""))
		var fk := str(fx.get("from_key", ""))
		var tk := str(fx.get("to_key", ""))
		if tk == "" or not tiles.has(tk):
			continue
		var age: float = float(fx["age"])
		var dur: float = maxf(0.1, float(fx["duration"]))
		var p: float = clampf(age / dur, 0.0, 1.0)
		var fade: float = clampf(1.0 - maxf(0.0, (p - 0.55) / 0.45), 0.0, 1.0)
		var is_mine: bool = int(fx.get("actor", 0)) == viewer
		var tc := _hex_center(tk)

		if et in ["move", "reinforce"] and fk != "" and tiles.has(fk):
			var fc := _hex_center(fk)
			var col := ThemePalette.SIGNAL_CYAN if et == "reinforce" else (ThemePalette.SIGNAL_VOLT if is_mine else ThemePalette.SIGNAL_AMBER)
			_draw_vector_arrow(fc, tc, col * Color(1, 1, 1, fade * 0.95), 2.4, true)
			# Smooth ease-out glide ghost medallion during first 0.45s so AI moves read visibly across the map!
			if age < 0.48:
				var gt := 1.0 - pow(1.0 - clampf(age / 0.48, 0.0, 1.0), 3.0)
				var gp := fc.lerp(tc, gt)
				var gpoly := HexMath.hex_polygon(gp, r * 0.52)
				draw_colored_polygon(gpoly, col * Color(1, 1, 1, 0.28))
				_draw_closed_hex(gpoly, col * Color(1, 1, 1, 0.92), 2.2)
			# Landing shock ring
			var ring_r := r * (0.45 + 0.55 * clampf(age / 0.65, 0.0, 1.0))
			draw_arc(tc, ring_r, 0.0, TAU, 24, col * Color(1, 1, 1, fade * 0.8), 2.0, true)

		elif et in ["deploy", "construct", "supply_drop", "bribe"]:
			var col := ThemePalette.SIGNAL_CYAN if et == "supply_drop" else (ThemePalette.SIGNAL_VOLT if is_mine else ThemePalette.SIGNAL_AMBER)
			var ring_r := r * (0.30 + 0.85 * p)
			draw_arc(tc, ring_r, 0.0, TAU, 24, col * Color(1, 1, 1, fade * 0.9), 2.4, true)
			_draw_closed_hex(HexMath.hex_polygon(tc, r - 1.5), col * Color(1, 1, 1, fade * 0.7), 2.0)

		elif et in ["covert", "defoliate"] and fk != "" and tiles.has(fk):
			var fc := _hex_center(fk)
			var col := ThemePalette.SIGNAL_CYAN if et == "covert" else ThemePalette.SIGNAL_AMBER
			draw_line(fc, tc, col * Color(1, 1, 1, fade), 2.6, true)
			draw_arc(tc, r * (0.35 + 0.65 * p), 0.0, TAU, 20, col * Color(1, 1, 1, fade), 2.2, true)

		elif et == "smoke":
			var fc_s := _hex_center(fk) if (fk != "" and tiles.has(fk) and fk != tk) else tc
			if fc_s != tc:
				_draw_vector_arrow(fc_s, tc, Color(0.84, 0.88, 0.90, fade * 0.85), 2.0, false)
			var rad_s := r * (0.45 + 0.50 * p)
			draw_circle(tc, rad_s, Color(0.78, 0.83, 0.86, 0.34 * fade))
			draw_arc(tc, rad_s, 0.0, TAU, 24, Color(0.92, 0.95, 0.97, 0.72 * fade), 2.0, true)


func _draw_smoke_screen(c: Vector2, r: float, font_mono: Font) -> void:
	var poly := HexMath.hex_polygon(c, r - 2.0)
	var drift := sin(_pulse_time * 1.9 + c.x * 0.03) * 3.0 * zoom
	draw_colored_polygon(poly, Color(0.68, 0.73, 0.77, 0.24))
	_draw_closed_hex(poly, Color(0.84, 0.89, 0.92, 0.74), 1.6)
	# Layered soft tactical smoke billows (semi-transparent so unit medallions underneath remain clear)
	draw_circle(c + Vector2(-r * 0.28 + drift, -r * 0.10), r * 0.34, Color(0.80, 0.85, 0.88, 0.22))
	draw_circle(c + Vector2(r * 0.24 - drift * 0.8, -r * 0.16), r * 0.30, Color(0.86, 0.90, 0.92, 0.20))
	draw_circle(c + Vector2(drift * 0.5, r * 0.16), r * 0.32, Color(0.74, 0.80, 0.84, 0.22))
	var pw := 44.0 * zoom
	var ph := 11.5 * zoom
	var pr := Rect2(Vector2(c.x - pw * 0.5, c.y + r * 0.52), Vector2(pw, ph))
	draw_rect(pr, Color(0.11, 0.14, 0.17, 0.92), true)
	draw_rect(pr, Color(0.82, 0.87, 0.90, 0.85), false, 1.0)
	draw_string(font_mono, pr.position + Vector2(0, ph - 2.2 * zoom), "SMOKE", HORIZONTAL_ALIGNMENT_CENTER, int(pw), int(maxf(7, 7.2 * zoom)), Color(0.92, 0.96, 0.98))
