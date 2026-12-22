class_name PackTearStage
extends Control

## Tactile Interactive Foil Booster Pack Stage.
## Features a heavyweight 3D-tilting booster pouch split cleanly across a perforated top foil seal:
##   - Drag cursor across the tear line to physically slice & peel the crimped top strip off 1:1
##     with live metallic sparks, speed-matched foil-rip SFX, and rare/foil anomaly seam bleed!
##   - Click the pack body (or press SPACE) for an instant crisp auto-slice.

signal tear_completed()
signal tear_progress_changed(progress: float, cut_global_pos: Vector2)

const PACK_W := 214.0
const PACK_H := 366.0
const TEAR_RATIO := 0.142  # Slices cleanly right below the metallic crimped foil top seal!

var accent_color: Color = ThemePalette.SIGNAL_AMBER
var anomaly_color: Color = ThemePalette.SIGNAL_VOLT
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

# Detached top foil strip physics after rip
var _strip_vel: Vector2 = Vector2.ZERO
var _strip_pos: Vector2 = Vector2.ZERO
var _strip_rot: float = 0.0
var _strip_rot_vel: float = 0.0
var _strip_alpha: float = 1.0

# Body exit tween offset
var _body_offset_y: float = 0.0
var _body_alpha: float = 1.0

var _sparks: Array[Dictionary] = []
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
	anomaly_color = Color("#FF79F2") if is_prismatic_anomaly else (ThemePalette.SIGNAL_AMBER if pack_rarity_tier >= 2 else ThemePalette.SIGNAL_VOLT)
	reset_state(true)


func _crop_to_foil_pouch(tex: Texture2D) -> Texture2D:
	if tex == null:
		return null
	var sz := tex.get_size()
	if sz.x < 64.0 or sz.y < 64.0:
		return tex
	# Tightly frame the metallic crimped foil pouch inside pack_supply / pack_dossier (zero stone backdrop margin!)
	var at := AtlasTexture.new()
	at.atlas = tex
	at.region = Rect2(sz.x * 0.206, sz.y * 0.163, sz.x * 0.588, sz.y * 0.673)
	return at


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
		_drop_offset_y = -110.0
		modulate.a = 0.0
		scale = Vector2(1.08, 1.08)
		pivot_offset = custom_minimum_size * 0.5
		var tw := create_tween()
		tw.set_parallel(true)
		tw.tween_property(self, "_drop_offset_y", 0.0, 0.30).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.tween_property(self, "modulate:a", 1.0, 0.16)
		tw.tween_property(self, "scale", Vector2.ONE, 0.28).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.chain().tween_callback(func(): NoirAudio.play_sfx("pack_thud", randf_range(0.96, 1.04)))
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
	var tw := create_tween()
	tw.tween_method(_set_auto_slice_progress, _tear_progress, 1.0, 0.36).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	tw.tween_callback(_complete_tear)


func _set_auto_slice_progress(p: float) -> void:
	_tear_progress = clampf(p, 0.0, 1.0)
	_emit_slice_feedback()
	_sync_visuals()


func _build_layers() -> void:
	var holo_shader: Shader = load("res://shaders/iridescent_foil.gdshader")
	var pad := Vector2(48.0, 45.0)
	var tear_px := roundf(PACK_H * TEAR_RATIO)

	# 1. Bottom Pouch Body (y = tear_px .. PACK_H)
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
	_body_mat.set_shader_parameter("holo_style", 2)
	_body_mat.set_shader_parameter("foil_intensity", 0.85)
	_body_mat.set_shader_parameter("accent_color", accent_color)
	_body_tex_rect.material = _body_mat
	_body_clip.add_child(_body_tex_rect)

	# 2. Removable Top Foil Seal Strip (y = 0 .. tear_px)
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
	_strip_mat.set_shader_parameter("foil_intensity", 0.92)
	_strip_mat.set_shader_parameter("accent_color", accent_color)
	_strip_tex_rect.material = _strip_mat
	_strip_clip.add_child(_strip_tex_rect)

	# 3. Dynamic Rim Frame, Shadow, Perforated Tear Line, Seam Glow & Sparks Overlay
	_overlay = Control.new()
	_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.draw.connect(_draw_overlay)
	add_child(_overlay)


func _process(delta: float) -> void:
	var dt := minf(delta, 0.033)
	_time += dt

	# Gentle spring tilt toward pointer (or subtle idle showcase hover)
	var target_tilt := Vector2(sin(_time * 1.35) * 0.28, cos(_time * 0.95) * 0.16)
	if _hovering:
		target_tilt = Vector2(_pointer_norm.x * 2.0 - 1.0, _pointer_norm.y * 2.0 - 1.0)
	_cur_tilt = _cur_tilt.lerp(target_tilt, minf(1.0, dt * 11.0))

	if not _tearing and not _torn and _tear_progress > 0.0:
		# Elastic snap-back if player released slice early (< 72%)
		_tear_progress = maxf(0.0, _tear_progress - dt * 2.8)

	if _torn:
		_strip_vel.y += 980.0 * dt
		_strip_pos += _strip_vel * dt
		_strip_rot += _strip_rot_vel * dt
		_strip_alpha = maxf(0.0, _strip_alpha - dt * 2.4)

	# Update metallic sparks along tear seam
	var alive: Array[Dictionary] = []
	for sp in _sparks:
		sp["life"] = float(sp["life"]) - dt
		if float(sp["life"]) > 0.0:
			var vel: Vector2 = sp["vel"]
			vel.y += 420.0 * dt
			sp["vel"] = vel
			sp["pos"] = Vector2(sp["pos"]) + vel * dt
			alive.append(sp)
	_sparks = alive

	_sync_visuals()


func _sync_visuals() -> void:
	var pad := Vector2(48.0, 45.0)
	var tear_px := roundf(PACK_H * TEAR_RATIO)
	var float_y := sin(_time * 2.1) * (2.5 if not _torn else 0.0)
	var jitter := Vector2.ZERO
	if _tearing and _tear_progress > 0.04 and not _torn:
		var amp := 1.4 + _tear_progress * 3.0
		jitter = Vector2(sin(_time * 62.0) * amp, cos(_time * 54.0) * amp * 0.6)

	var base_origin := pad + Vector2(0.0, _drop_offset_y + float_y + _body_offset_y) + jitter

	if _body_clip != null:
		_body_clip.position = base_origin + Vector2(0.0, tear_px)
		_body_clip.modulate.a = _body_alpha
	if _strip_pivot != null:
		if _torn:
			_strip_pivot.position = pad + _strip_pos
			_strip_pivot.rotation = _strip_rot
			_strip_pivot.modulate.a = _strip_alpha
		else:
			# Peel back realistically from the cut side!
			var peel_angle := -_tear_progress * 0.34 * _drag_dir
			var peel_lift := Vector2(_tear_progress * 10.0 * _drag_dir, -_tear_progress * 18.0)
			_strip_pivot.pivot_offset = Vector2(PACK_W if _drag_dir > 0.0 else 0.0, tear_px)
			_strip_pivot.position = base_origin + peel_lift
			_strip_pivot.rotation = peel_angle
			_strip_pivot.modulate.a = _body_alpha

	var ptr := Vector2(0.5 + _cur_tilt.x * 0.42, 0.5 + _cur_tilt.y * 0.42)
	var boost := 1.0 if (_hovering or _tearing) else 0.42
	if _body_mat != null:
		_body_mat.set_shader_parameter("tilt", _cur_tilt)
		_body_mat.set_shader_parameter("pointer", ptr)
		_body_mat.set_shader_parameter("hover_boost", boost)
	if _strip_mat != null:
		_strip_mat.set_shader_parameter("tilt", _cur_tilt + Vector2(_tear_progress * 0.5, -_tear_progress * 0.4))
		_strip_mat.set_shader_parameter("pointer", ptr)
		_strip_mat.set_shader_parameter("hover_boost", boost + _tear_progress * 0.5)

	if _overlay != null:
		_overlay.queue_redraw()


func _draw_overlay() -> void:
	var c := _overlay
	var pad := Vector2(48.0, 45.0)
	var tear_px := roundf(PACK_H * TEAR_RATIO)
	var float_y := sin(_time * 2.1) * (2.5 if not _torn else 0.0)
	var origin := pad + Vector2(0.0, _drop_offset_y + float_y + _body_offset_y)
	var full_rect := Rect2(origin, Vector2(PACK_W, PACK_H))
	var body_rect := Rect2(origin + Vector2(0.0, tear_px), Vector2(PACK_W, PACK_H - tear_px))

	# 1. Grounded Heavy Contact Shadow + Subtle Feathered Rim Aura Tightly Hugging the Foil Pouch
	if _body_alpha > 0.02:
		var sh_r := Rect2(full_rect.position + Vector2(-_cur_tilt.x * 7.0 + 7.0, 14.0), full_rect.size)
		c.draw_rect(sh_r, Color(0.0, 0.01, 0.02, 0.56 * _body_alpha), true)
		var pulse := 0.5 + 0.5 * sin(_time * (5.5 if is_prismatic_anomaly else 3.0))
		var aura_col := anomaly_color if (has_high_anomaly and (_hovering or _tear_progress > 0.05)) else accent_color
		if is_prismatic_anomaly and (_hovering or _tear_progress > 0.05):
			aura_col = Color.from_hsv(fmod(_time * 0.45, 1.0), 0.82, 1.0)
		var glow_a := (0.12 + 0.18 * pulse + _tear_progress * 0.40) * _body_alpha
		for pad_i in [6.0, 3.0]:
			var gr := Rect2(body_rect.position - Vector2(pad_i, pad_i), body_rect.size + Vector2(pad_i * 2.0, pad_i * 2.0))
			c.draw_rect(gr, aura_col * Color(1, 1, 1, glow_a * (0.35 if pad_i > 4.0 else 0.75)), false, 1.8)

		# Sleek hairline metallic edge highlight
		c.draw_rect(body_rect, accent_color * Color(1, 1, 1, 0.72 * _body_alpha), false, 1.5)

	# 2. Perforated Hazard Tear Line & Radiant Seam Light Bleed
	if not _torn and _body_alpha > 0.05:
		var sy := origin.y + tear_px
		var x0 := origin.x
		var x1 := origin.x + PACK_W
		var cut_x := lerpf(x0, x1, _tear_progress) if _drag_dir > 0.0 else lerpf(x1, x0, _tear_progress)

		# Dark perforated seam guide
		c.draw_line(Vector2(x0 - 6.0, sy), Vector2(x1 + 6.0, sy), Color(0.02, 0.03, 0.04, 0.85), 5.0)

		# Uncut dashed chevron track
		var dash_col := ThemePalette.SIGNAL_VOLT if _hover_seam else ThemePalette.BONE_WHITE * Color(1, 1, 1, 0.72)
		var x_cur := x0 + 4.0
		while x_cur < x1 - 6.0:
			c.draw_line(Vector2(x_cur, sy), Vector2(minf(x_cur + 9.0, x1 - 4.0), sy), dash_col, 1.6)
			x_cur += 16.0

		# Live Glowing Slit along already-sliced portion!
		if _tear_progress > 0.01:
			var slit_a := minf(cut_x, x0 if _drag_dir > 0.0 else x1)
			var slit_b := maxf(cut_x, x0 if _drag_dir > 0.0 else x1)
			var slit_col := Color.from_hsv(fmod(_time * 0.8, 1.0), 0.75, 1.0) if is_prismatic_anomaly else anomaly_color
			c.draw_line(Vector2(slit_a, sy), Vector2(slit_b, sy), slit_col * Color(1, 1, 1, 0.55), 14.0 + _tear_progress * 10.0)
			c.draw_line(Vector2(slit_a, sy), Vector2(slit_b, sy), Color(1.0, 0.99, 0.92, 0.96), 4.0 + _tear_progress * 3.0)
			# Blinding hot spark point at exact cursor blade position
			c.draw_circle(Vector2(cut_x, sy), 6.5 + _tear_progress * 4.5, Color(1.0, 1.0, 0.95, 0.95))

		# Animated Drag Handle Pill on Left Notch ("▶ SLICE SEAL >>>")
		var pulse_x := sin(_time * 4.8) * 4.0
		var pill_r := Rect2(x0 + 18.0 + pulse_x, sy - 11.0, PACK_W - 36.0, 22.0)
		if _tear_progress < 0.12:
			c.draw_rect(pill_r, Color(0.03, 0.04, 0.05, 0.92), true)
			c.draw_rect(pill_r, ThemePalette.SIGNAL_VOLT if _hover_seam else accent_color, false, 1.6)
			var lbl_txt := "▶ DRAG TO SLICE SEAL ▶" if _hover_seam else ">>> SLICE FOIL SEAL >>>"
			c.draw_string(ThemePalette.font_mono, Vector2(pill_r.position.x, pill_r.position.y + 15.0), lbl_txt, HORIZONTAL_ALIGNMENT_CENTER, int(pill_r.size.x), 10, ThemePalette.SIGNAL_VOLT if _hover_seam else ThemePalette.BONE_WHITE)

	# 3. Live Metallic Sparks
	for sp in _sparks:
		var life_ratio: float = clampf(float(sp["life"]) / float(sp["max_life"]), 0.0, 1.0)
		var pos: Vector2 = sp["pos"]
		var vel: Vector2 = sp["vel"]
		var col: Color = sp["col"]
		var tail := pos - vel.normalized() * (6.0 + life_ratio * 10.0)
		c.draw_line(tail, pos, col * Color(1, 1, 1, life_ratio), 1.8)
		c.draw_circle(pos, 1.6 + life_ratio * 1.4, Color(1.0, 1.0, 0.95, life_ratio))


func _spawn_cut_sparks(local_pos: Vector2, count: int) -> void:
	for _i in range(count):
		var ang := _rng.randf_range(-PI * 0.92, -PI * 0.08)
		var spd := _rng.randf_range(90.0, 310.0)
		var col := Color.from_hsv(_rng.randf(), 0.78, 1.0) if is_prismatic_anomaly else (anomaly_color if _rng.randf() < 0.65 else Color("#FFF4D4"))
		_sparks.append({
			"pos": local_pos + Vector2(_rng.randf_range(-4, 4), _rng.randf_range(-3, 3)),
			"vel": Vector2(cos(ang) * spd + _drag_dir * 60.0, sin(ang) * spd - 40.0),
			"life": _rng.randf_range(0.18, 0.44),
			"max_life": 0.44,
			"col": col,
		})


func _emit_slice_feedback() -> void:
	var pad := Vector2(48.0, 45.0)
	var sy := pad.y + roundf(PACK_H * TEAR_RATIO)
	var cut_x := lerpf(pad.x, pad.x + PACK_W, _tear_progress) if _drag_dir > 0.0 else lerpf(pad.x + PACK_W, pad.x, _tear_progress)
	var local_cut := Vector2(cut_x, sy)
	_spawn_cut_sparks(local_cut, 4 if is_prismatic_anomaly else 2)
	var step := int(_tear_progress * 11.0)
	if step != _last_sfx_step:
		_last_sfx_step = step
		NoirAudio.play_sfx("pack_slice_tick", 0.88 + _tear_progress * 0.52, -2.0)
	tear_progress_changed.emit(_tear_progress, global_position + local_cut)


func _complete_tear() -> void:
	if _torn:
		return
	_torn = true
	_tearing = false
	interactive = false
	_tear_progress = 1.0
	NoirAudio.play_sfx("pack_rip_burst", 1.04 if is_prismatic_anomaly else 1.0, 1.5)

	# Launch detached foil top strip up & away with realistic spin
	_strip_vel = Vector2(210.0 * _drag_dir, -390.0)
	_strip_rot_vel = 4.6 * _drag_dir
	var pad := Vector2(48.0, 45.0)
	var sy := pad.y + roundf(PACK_H * TEAR_RATIO)
	for sx in range(0, 7):
		_spawn_cut_sparks(Vector2(pad.x + PACK_W * (float(sx) / 6.0), sy), 4)

	if DisplayServer.get_name() != "headless":
		var tw := create_tween()
		tw.tween_interval(0.12)
		tw.set_parallel(true)
		tw.tween_property(self, "_body_offset_y", 120.0, 0.30).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tw.tween_property(self, "_body_alpha", 0.0, 0.26)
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
					# Crisp click on pack -> run fast cinematic auto-slice!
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
