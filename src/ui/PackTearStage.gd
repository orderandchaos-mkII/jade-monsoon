class_name PackTearStage
extends Control

## Grimdark Field-Requisition Foil Booster Pack Stage.
## Heavy waterproof military-foil pouch slammed onto a wet steel drop deck:
##   - Zero floaty bobbing; dead-weight ballistic drop slam with mud/rain impact feedback!
##   - Drag across the stenciled military ordnance tear strip to physically shear the crimped
##     top foil off 1:1 with gritty mechanical jitter, hot tungsten welding sparks & dark steam!
##   - Click pack or press SPACE for a sharp hydraulic auto-slice.

signal tear_completed()
signal pack_slammed()
signal tear_progress_changed(progress: float, cut_global_pos: Vector2)

const PACK_W := 214.0
const PACK_H := 366.0
const TEAR_RATIO := 0.142  # Slices cleanly right below the metallic crimped foil top seal!

var accent_color: Color = Color("#C98C28")
var anomaly_color: Color = Color("#D9383A")
var has_high_anomaly: bool = false
var is_prismatic_anomaly: bool = false
var interactive: bool = true

var _pack_tex: Texture2D = null
var _tear_progress: float = 0.0
var _tearing: bool = false
var _torn: bool = false
var _drag_start_x: float = 0.0
var _drag_dir: float = 1.0
var _last_sfx_step: int = -1
var _hovering: bool = false
var _hover_seam: bool = false
var _time: float = 0.0
var _pointer_norm: Vector2 = Vector2(0.5, 0.5)
var _cur_tilt: Vector2 = Vector2.ZERO
var _drop_offset_y: float = 0.0

# Detached top crimped strip ballistic kick after shear
var _strip_vel: Vector2 = Vector2.ZERO
var _strip_pos: Vector2 = Vector2.ZERO
var _strip_rot: float = 0.0
var _strip_rot_vel: float = 0.0
var _strip_alpha: float = 1.0

# Body drop-away exit
var _body_offset_y: float = 0.0
var _body_alpha: float = 1.0

var _sparks: Array[Dictionary] = []
var _smoke: Array[Dictionary] = []
var _shadow_layer: Control = null
var _body_clip: Control = null
var _body_tex_rect: TextureRect = null
var _body_mat: ShaderMaterial = null
var _strip_pivot: Control = null
var _strip_clip: Control = null
var _strip_tex_rect: TextureRect = null
var _strip_mat: ShaderMaterial = null
var _overlay: Control = null
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	custom_minimum_size = Vector2(PACK_W + 96.0, PACK_H + 90.0)
	size = custom_minimum_size
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = false
	_build_layers()


func setup_pack(tex: Texture2D, accent: Color, pack_rarity_tier: int, is_prismatic: bool) -> void:
	_pack_tex = _crop_to_foil_pouch(tex)
	accent_color = accent
	has_high_anomaly = pack_rarity_tier >= 2
	is_prismatic_anomaly = is_prismatic or pack_rarity_tier >= 3
	anomaly_color = ThemePalette.SIGNAL_ORANGE if (is_prismatic_anomaly or pack_rarity_tier >= 2) else ThemePalette.INDUSTRIAL_WHITE
	reset_state(true)


func _crop_to_foil_pouch(tex: Texture2D) -> Texture2D:
	# New SL24 pack textures are full-bleed edge-to-edge upright Mylar foil pouches (no background crop needed!)
	return tex


func reset_state(play_drop_in: bool = true) -> void:
	_tear_progress = 0.0
	_tearing = false
	_torn = false
	_last_sfx_step = -1
	_strip_pos = Vector2.ZERO
	_strip_vel = Vector2.ZERO
	_strip_rot = 0.0
	_strip_rot_vel = 0.0
	_strip_alpha = 1.0
	_body_offset_y = 0.0
	_body_alpha = 1.0
	_sparks.clear()
	_smoke.clear()
	interactive = true
	visible = true

	if _body_tex_rect != null and _pack_tex != null:
		_body_tex_rect.texture = _pack_tex
	if _strip_tex_rect != null and _pack_tex != null:
		_strip_tex_rect.texture = _pack_tex
	if _body_mat != null:
		_body_mat.set_shader_parameter("accent_color", accent_color)
	if _strip_mat != null:
		_strip_mat.set_shader_parameter("accent_color", accent_color)

	if play_drop_in and DisplayServer.get_name() != "headless":
		# Dead-weight ballistic gravity drop onto wet steel deck (zero floaty bounce!)
		_drop_offset_y = -185.0
		modulate.a = 0.0
		scale = Vector2(1.12, 1.12)
		pivot_offset = custom_minimum_size * 0.5
		var tw := create_tween()
		tw.set_parallel(true)
		tw.tween_property(self, "_drop_offset_y", 0.0, 0.20).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_IN)
		tw.tween_property(self, "modulate:a", 1.0, 0.10)
		tw.tween_property(self, "scale", Vector2.ONE, 0.20).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_IN)
		tw.chain().tween_callback(func():
			NoirAudio.play_sfx("pack_thud", randf_range(0.94, 1.03), 1.0)
			pack_slammed.emit()
		)
	else:
		_drop_offset_y = 0.0
		modulate.a = 1.0
		scale = Vector2.ONE
	_sync_visuals()


func trigger_auto_slice() -> void:
	if _torn or not interactive:
		return
	interactive = false
	_tearing = true
	_drag_dir = 1.0
	if DisplayServer.get_name() == "headless":
		_tear_progress = 1.0
		_complete_tear()
		return
	# Gritty mechanical tear with slight mid-cut resistance snag before snapping through
	var tw := create_tween()
	tw.tween_method(_set_auto_slice_progress, _tear_progress, 0.62, 0.19).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_method(_set_auto_slice_progress, 0.62, 1.0, 0.15).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_IN)
	tw.tween_callback(_complete_tear)


func _set_auto_slice_progress(p: float) -> void:
	_tear_progress = clampf(p, 0.0, 1.0)
	_emit_slice_feedback()
	_sync_visuals()


func _build_layers() -> void:
	var holo_shader: Shader = load("res://shaders/iridescent_foil.gdshader")
	var pad := Vector2(48.0, 45.0)
	var tear_px := roundf(PACK_H * TEAR_RATIO)

	# 0. Grounded Wet-Deck Contact Shadow (strictly BEHIND the foil pouch!)
	_shadow_layer = Control.new()
	_shadow_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_shadow_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_shadow_layer.draw.connect(_draw_shadow)
	add_child(_shadow_layer)

	# 1. Bottom Waterproof Foil Pouch Body
	_body_clip = Control.new()
	_body_clip.position = pad + Vector2(0.0, tear_px)
	_body_clip.size = Vector2(PACK_W, PACK_H - tear_px)
	_body_clip.clip_contents = true
	_body_clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_body_clip)

	_body_tex_rect = TextureRect.new()
	_body_tex_rect.position = Vector2(0.0, -tear_px)
	_body_tex_rect.size = Vector2(PACK_W, PACK_H)
	_body_tex_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_body_tex_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_body_tex_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_body_mat = ShaderMaterial.new()
	_body_mat.shader = holo_shader
	_body_mat.set_shader_parameter("render_mode_id", 0)
	_body_mat.set_shader_parameter("holo_style", 2) # Clean linear specular gleam on hover only (zero dark cosmos muddying!)
	_body_mat.set_shader_parameter("foil_intensity", 0.0)
	_body_mat.set_shader_parameter("accent_color", accent_color)
	_body_tex_rect.material = _body_mat
	_body_clip.add_child(_body_tex_rect)

	# 2. Removable Top Crimped Foil Strip
	_strip_pivot = Control.new()
	_strip_pivot.position = pad
	_strip_pivot.size = Vector2(PACK_W, tear_px)
	_strip_pivot.pivot_offset = Vector2(PACK_W, tear_px)
	_strip_pivot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_strip_pivot)

	_strip_clip = Control.new()
	_strip_clip.position = Vector2.ZERO
	_strip_clip.size = Vector2(PACK_W, tear_px)
	_strip_clip.clip_contents = true
	_strip_clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_strip_pivot.add_child(_strip_clip)

	_strip_tex_rect = TextureRect.new()
	_strip_tex_rect.position = Vector2.ZERO
	_strip_tex_rect.size = Vector2(PACK_W, PACK_H)
	_strip_tex_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_strip_tex_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_strip_tex_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_strip_mat = ShaderMaterial.new()
	_strip_mat.shader = holo_shader
	_strip_mat.set_shader_parameter("render_mode_id", 0)
	_strip_mat.set_shader_parameter("holo_style", 2)
	_strip_mat.set_shader_parameter("foil_intensity", 0.0)
	_strip_mat.set_shader_parameter("accent_color", accent_color)
	_strip_tex_rect.material = _strip_mat
	_strip_clip.add_child(_strip_tex_rect)

	# 3. Stenciled Ordnance Seal, Hot Welding Sparks & Vented Steam Overlay
	_overlay = Control.new()
	_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.draw.connect(_draw_overlay)
	add_child(_overlay)


func _process(delta: float) -> void:
	var dt := minf(delta, 0.033)
	_time += dt

	# Heavy grounded metallic tilt (stays dead-still when unhovered; tilts deliberately under pointer)
	var target_tilt := Vector2.ZERO
	if _hovering:
		target_tilt = Vector2(_pointer_norm.x * 2.0 - 1.0, _pointer_norm.y * 2.0 - 1.0) * 0.72
	_cur_tilt = _cur_tilt.lerp(target_tilt, minf(1.0, dt * 9.0))

	if not _tearing and not _torn and _tear_progress > 0.0:
		_tear_progress = maxf(0.0, _tear_progress - dt * 3.4)

	if _torn:
		_strip_vel.y += 1240.0 * dt
		_strip_pos += _strip_vel * dt
		_strip_rot += _strip_rot_vel * dt
		_strip_alpha = maxf(0.0, _strip_alpha - dt * 2.8)

	# Update hot tungsten welding sparks (fast ballistic fall)
	var alive_sp: Array[Dictionary] = []
	for sp in _sparks:
		sp["life"] = float(sp["life"]) - dt
		if float(sp["life"]) > 0.0:
			var vel: Vector2 = sp["vel"]
			vel.y += 640.0 * dt
			vel.x *= (1.0 - dt * 1.4)
			sp["vel"] = vel
			sp["pos"] = Vector2(sp["pos"]) + vel * dt
			alive_sp.append(sp)
	_sparks = alive_sp

	# Update dark vented steam / smoke puffs drifting sideways in monsoon wind
	var alive_sm: Array[Dictionary] = []
	for sm in _smoke:
		sm["life"] = float(sm["life"]) - dt
		if float(sm["life"]) > 0.0:
			var vel2: Vector2 = sm["vel"]
			vel2.x += 38.0 * dt
			vel2.y *= (1.0 - dt * 2.1)
			sm["vel"] = vel2
			sm["pos"] = Vector2(sm["pos"]) + vel2 * dt
			sm["radius"] = float(sm["radius"]) + dt * 32.0
			alive_sm.append(sm)
	_smoke = alive_sm

	_sync_visuals()


func _sync_visuals() -> void:
	var pad := Vector2(48.0, 45.0)
	var tear_px := roundf(PACK_H * TEAR_RATIO)
	var jitter := Vector2.ZERO
	if _tearing and _tear_progress > 0.02 and not _torn:
		# Gritty serrated resistance tremor as the foil tears!
		var amp := 1.6 + _tear_progress * 3.6
		jitter = Vector2(sin(_time * 88.0) * amp, cos(_time * 74.0) * amp * 0.75)

	var base_origin := pad + Vector2(0.0, _drop_offset_y + _body_offset_y) + jitter

	if _body_clip != null:
		_body_clip.position = base_origin + Vector2(0.0, tear_px)
		_body_clip.modulate.a = _body_alpha
	if _strip_pivot != null:
		if _torn:
			_strip_pivot.position = pad + _strip_pos
			_strip_pivot.rotation = _strip_rot
			_strip_pivot.modulate.a = _strip_alpha
		else:
			var peel_angle := -_tear_progress * 0.28 * _drag_dir
			var peel_lift := Vector2(_tear_progress * 8.0 * _drag_dir, -_tear_progress * 15.0)
			_strip_pivot.pivot_offset = Vector2(PACK_W if _drag_dir > 0.0 else 0.0, tear_px)
			_strip_pivot.position = base_origin + peel_lift
			_strip_pivot.rotation = peel_angle
			_strip_pivot.modulate.a = _body_alpha

	var ptr := Vector2(0.5 + _cur_tilt.x * 0.42, 0.5 + _cur_tilt.y * 0.42)
	var boost := 0.72 if (_hovering or _tearing) else 0.0
	var sheen_i := 0.22 if (_hovering or _tearing) else 0.0
	if _body_mat != null:
		_body_mat.set_shader_parameter("tilt", _cur_tilt)
		_body_mat.set_shader_parameter("pointer", ptr)
		_body_mat.set_shader_parameter("hover_boost", boost)
		_body_mat.set_shader_parameter("foil_intensity", sheen_i)
	if _strip_mat != null:
		_strip_mat.set_shader_parameter("tilt", _cur_tilt + Vector2(_tear_progress * 0.4, -_tear_progress * 0.35))
		_strip_mat.set_shader_parameter("pointer", ptr)
		_strip_mat.set_shader_parameter("hover_boost", boost + _tear_progress * 0.35)
		_strip_mat.set_shader_parameter("foil_intensity", sheen_i + _tear_progress * 0.28)

	if _shadow_layer != null:
		_shadow_layer.queue_redraw()
	if _overlay != null:
		_overlay.queue_redraw()


func _draw_shadow() -> void:
	if _shadow_layer == null or _body_alpha <= 0.02:
		return
	var pad := Vector2(48.0, 45.0)
	var origin := pad + Vector2(0.0, _drop_offset_y + _body_offset_y)
	# Layered soft-stepped grounded drop shadow strictly behind pouch
	_shadow_layer.draw_rect(Rect2(origin + Vector2(10.0, 16.0), Vector2(PACK_W, PACK_H)), Color(0.0, 0.0, 0.0, 0.36 * _body_alpha), true)
	_shadow_layer.draw_rect(Rect2(origin + Vector2(5.0, 9.0), Vector2(PACK_W, PACK_H)), Color(0.0, 0.0, 0.0, 0.52 * _body_alpha), true)


func _draw_overlay() -> void:
	var c := _overlay
	var pad := Vector2(48.0, 45.0)
	var tear_px := roundf(PACK_H * TEAR_RATIO)
	var origin := pad + Vector2(0.0, _drop_offset_y + _body_offset_y)
	var body_rect := Rect2(origin + Vector2(0.0, tear_px), Vector2(PACK_W, PACK_H - tear_px))

	# 1. Subtle Gunmetal Edge Seam around foil pouch body
	if _body_alpha > 0.02:
		c.draw_rect(body_rect, ThemePalette.LINE_CRISP * Color(1, 1, 1, 0.48 * _body_alpha), false, 1.0)

	# 2. Stenciled Military Ordnance Tear Strip & Hot Tungsten Cut Seam
	if not _torn and _body_alpha > 0.05:
		var sy := origin.y + tear_px
		var x0 := origin.x
		var x1 := origin.x + PACK_W
		var cut_x := lerpf(x0, x1, _tear_progress) if _drag_dir > 0.0 else lerpf(x1, x0, _tear_progress)

		# Dark recessed mechanical tear channel + side tear-notches
		c.draw_line(Vector2(x0 - 4.0, sy), Vector2(x1 + 4.0, sy), Color(0.015, 0.02, 0.024, 0.94), 6.0)
		# Crisp side V-notches on foil edge
		c.draw_colored_polygon(PackedVector2Array([Vector2(x0 - 3, sy - 5), Vector2(x0 + 5, sy), Vector2(x0 - 3, sy + 5)]), Color(0.015, 0.02, 0.024, 0.96))
		c.draw_colored_polygon(PackedVector2Array([Vector2(x1 + 3, sy - 5), Vector2(x1 - 5, sy), Vector2(x1 + 3, sy + 5)]), Color(0.015, 0.02, 0.024, 0.96))

		# Stenciled Pure SL24 perforation ticks along uncut foil
		var tick_col := ThemePalette.SIGNAL_ORANGE if _hover_seam else ThemePalette.INDUSTRIAL_WHITE
		var x_cur := x0 + 6.0
		while x_cur < x1 - 8.0:
			c.draw_line(Vector2(x_cur, sy), Vector2(minf(x_cur + 7.0, x1 - 6.0), sy), tick_col * Color(1, 1, 1, 0.85), 1.5)
			x_cur += 13.0

		# Dark opened foil cavity + hot signal-orange tungsten filament bleed along sliced seam!
		if _tear_progress > 0.01:
			var slit_a := minf(cut_x, x0 if _drag_dir > 0.0 else x1)
			var slit_b := maxf(cut_x, x0 if _drag_dir > 0.0 else x1)
			# Dark interior gap opening up
			c.draw_line(Vector2(slit_a, sy), Vector2(slit_b, sy), Color(0.01, 0.012, 0.016, 0.96), 8.0 + _tear_progress * 5.0)
			# Hot signal-orange filament bleed
			var heat_col := ThemePalette.SIGNAL_ORANGE
			c.draw_line(Vector2(slit_a, sy), Vector2(slit_b, sy), heat_col * Color(1, 1, 1, 0.55), 9.0 + _tear_progress * 4.0)
			c.draw_line(Vector2(slit_a, sy), Vector2(slit_b, sy), Color("#FFE2A8") * Color(1, 1, 1, 0.85), 2.2)
			# White-hot shear spark point at active cut edge
			c.draw_circle(Vector2(cut_x, sy), 4.8 + _tear_progress * 2.5, Color("#FFF0CC"))

		# Pure SL24 Stencil Pull-Tab Label (fades cleanly once slicing starts)
		if _tear_progress < 0.10:
			var pill_r := Rect2(x0 + 14.0, sy - 11.0, PACK_W - 28.0, 22.0)
			c.draw_rect(pill_r, ThemePalette.SIGNAL_ORANGE if _hover_seam else ThemePalette.BG_CARBON * Color(1, 1, 1, 0.96), true)
			var border_c := ThemePalette.SIGNAL_ORANGE
			c.draw_rect(pill_r, border_c, false, 1.5)
			# Industrial Signal Orange end-caps
			c.draw_rect(Rect2(pill_r.position.x, pill_r.position.y, 4.0, pill_r.size.y), border_c, true)
			c.draw_rect(Rect2(pill_r.position.x + pill_r.size.x - 4.0, pill_r.position.y, 4.0, pill_r.size.y), border_c, true)
			var lbl_txt := "▶ BREAK SEAL // DRAG ▶" if _hover_seam else "BREAK SEAL  //  SLICE >>>"
			c.draw_string(ThemePalette.font_mono_bold, Vector2(pill_r.position.x, pill_r.position.y + 15.0), lbl_txt, HORIZONTAL_ALIGNMENT_CENTER, int(pill_r.size.x), 9, ThemePalette.BG_CARBON if _hover_seam else ThemePalette.INDUSTRIAL_WHITE)

	# 3. Dark Vented Vapor / Smoke Puffs
	for sm in _smoke:
		var lr: float = clampf(float(sm["life"]) / float(sm["max_life"]), 0.0, 1.0)
		var col: Color = sm["col"]
		c.draw_circle(Vector2(sm["pos"]), float(sm["radius"]), col * Color(1, 1, 1, lr * 0.24))

	# 4. Hot Tungsten / Molten-Brass Welding Sparks
	for sp in _sparks:
		var lr: float = clampf(float(sp["life"]) / float(sp["max_life"]), 0.0, 1.0)
		var pos: Vector2 = sp["pos"]
		var vel: Vector2 = sp["vel"]
		var col: Color = sp["col"]
		var tail := pos - vel.normalized() * (5.0 + lr * 13.0)
		c.draw_line(tail, pos, col * Color(1, 1, 1, lr * 0.95), 1.6)
		c.draw_circle(pos, 1.3 + lr * 0.9, Color("#FFF2CC") * Color(1, 1, 1, lr))


func _spawn_cut_debris(local_pos: Vector2, spark_count: int, smoke_count: int) -> void:
	for _i in range(spark_count):
		var ang := _rng.randf_range(-PI * 0.88, -PI * 0.12)
		var spd := _rng.randf_range(110.0, 340.0)
		var col := Color("#FF9A3C") if _rng.randf() < 0.65 else (Color("#E04538") if is_prismatic_anomaly else Color("#FFD27D"))
		_sparks.append({
			"pos": local_pos + Vector2(_rng.randf_range(-3, 3), _rng.randf_range(-2, 2)),
			"vel": Vector2(cos(ang) * spd + _drag_dir * 75.0, sin(ang) * spd - 35.0),
			"life": _rng.randf_range(0.16, 0.42),
			"max_life": 0.42,
			"col": col,
		})
	for _j in range(smoke_count):
		_smoke.append({
			"pos": local_pos + Vector2(_rng.randf_range(-6, 6), _rng.randf_range(-3, 3)),
			"vel": Vector2(_rng.randf_range(-18, 36), _rng.randf_range(-68, -28)),
			"radius": _rng.randf_range(7.0, 13.0),
			"life": _rng.randf_range(0.38, 0.72),
			"max_life": 0.72,
			"col": Color(0.16, 0.19, 0.21) if _rng.randf() < 0.7 else Color(0.28, 0.22, 0.16),
		})


func _emit_slice_feedback() -> void:
	var pad := Vector2(48.0, 45.0)
	var sy := pad.y + roundf(PACK_H * TEAR_RATIO)
	var cut_x := lerpf(pad.x, pad.x + PACK_W, _tear_progress) if _drag_dir > 0.0 else lerpf(pad.x + PACK_W, pad.x, _tear_progress)
	var local_cut := Vector2(cut_x, sy)
	_spawn_cut_debris(local_cut, 4, 2)
	var step := int(_tear_progress * 10.0)
	if step != _last_sfx_step:
		_last_sfx_step = step
		NoirAudio.play_sfx("pack_slice_tick", 0.85 + _tear_progress * 0.26, -1.5)
	tear_progress_changed.emit(_tear_progress, global_position + local_cut)


func _complete_tear() -> void:
	if _torn:
		return
	_torn = true
	_tearing = false
	interactive = false
	_tear_progress = 1.0
	NoirAudio.play_sfx("pack_rip_burst", 0.96 if is_prismatic_anomaly else 1.0, 1.5)

	# Heavy metallic snap-kick of the crimped foil top off the pouch
	_strip_vel = Vector2(245.0 * _drag_dir, -340.0)
	_strip_rot_vel = 5.4 * _drag_dir
	var pad := Vector2(48.0, 45.0)
	var sy := pad.y + roundf(PACK_H * TEAR_RATIO)
	for sx in range(0, 7):
		_spawn_cut_debris(Vector2(pad.x + PACK_W * (float(sx) / 6.0), sy), 4, 2)

	if DisplayServer.get_name() != "headless":
		var tw := create_tween()
		tw.tween_interval(0.11)
		tw.set_parallel(true)
		tw.tween_property(self, "_body_offset_y", 130.0, 0.26).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_IN)
		tw.tween_property(self, "_body_alpha", 0.0, 0.22)
		tw.chain().tween_callback(func(): visible = false)
	else:
		_body_alpha = 0.0
		visible = false

	tear_completed.emit()


func _gui_input(event: InputEvent) -> void:
	if not interactive or _torn:
		return
	var pad := Vector2(48.0, 45.0)
	var tear_y := pad.y + roundf(PACK_H * TEAR_RATIO)

	if event is InputEventMouseMotion:
		_pointer_norm = Vector2(
			clampf((event.position.x - pad.x) / PACK_W, 0.0, 1.0),
			clampf((event.position.y - pad.y) / PACK_H, 0.0, 1.0)
		)
		_hover_seam = absf(event.position.y - tear_y) <= 44.0 and event.position.x >= pad.x - 24.0 and event.position.x <= pad.x + PACK_W + 24.0
		if _tearing:
			var dx: float = event.position.x - _drag_start_x
			if absf(dx) > 6.0 and _tear_progress < 0.05:
				_drag_dir = 1.0 if dx >= 0.0 else -1.0
			var prog := clampf(absf(dx) / (PACK_W * 0.78), 0.0, 1.0)
			if prog > _tear_progress:
				_tear_progress = prog
				_emit_slice_feedback()
				if _tear_progress >= 0.84:
					_complete_tear()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			var in_pack := Rect2(pad - Vector2(20, 16), Vector2(PACK_W + 40, PACK_H + 32)).has_point(event.position)
			if in_pack:
				_tearing = true
				_drag_start_x = event.position.x
				_drag_dir = 1.0 if event.position.x <= pad.x + PACK_W * 0.5 else -1.0
		else:
			if _tearing:
				var moved := absf(event.position.x - _drag_start_x)
				_tearing = false
				if _tear_progress >= 0.72:
					_complete_tear()
				elif moved < 14.0:
					trigger_auto_slice()


func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_ENTER:
		_hovering = true
	elif what == NOTIFICATION_MOUSE_EXIT:
		_hovering = false
		_hover_seam = false
		if _tearing and _tear_progress >= 0.72:
			_complete_tear()
		else:
			_tearing = false
