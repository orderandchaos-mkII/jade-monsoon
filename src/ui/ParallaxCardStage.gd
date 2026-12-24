class_name ParallaxCardStage
extends Control

## Interactive 3D Layered Parallax Card Stage x Sunpillar Iridescent Holographic Foil Renderer.
## On Holographic Foil cards, applies 3D depth-split parallax STRICTLY inside the artwork image
## window (Inpainted BG + Sunpillar Holo -> FG Cast Shadow -> FG Cutout + Depth Relief) while
## keeping the card frame, typography, cost pips, and stat plates locked cleanly to the cardstock.
## Standard non-foil cards render flat painted artwork with physical cardstock 3D spring tilt.

signal card_clicked(card_data: Dictionary, index: int)
signal card_hovered(card_data: Dictionary)
signal card_inspect_requested(card_data: Dictionary, is_foil: bool)
signal reveal_apex(stage: ParallaxCardStage, card_data: Dictionary, is_foil: bool, rarity: String, did_upgrade: bool)
signal reveal_finished(stage: ParallaxCardStage)

enum ViewMode {
	PARALLAX_3D = 0,
	DEPTH_FIELD = 1,
	EXPLODED_3D = 2,
}

const HOLO_STYLE_NAMES := {
	0: "MATTE",
	1: "COSMOS REVERSE",
	2: "SUNPILLAR RARE",
	3: "RADIANT ETCH",
	4: "PRISMATIC SECRET",
}

var card_data: Dictionary = {}
var card_index: int = -1
var badge_text: String = ""
var is_foil: bool = false
var face_down: bool = false
var showcase_mode: bool = true
var pack_reveal_mode: bool = false
var dramatic_upgrade: bool = false
var holo_style: int = 0
var view_mode: int = ViewMode.PARALLAX_3D
var parallax_multiplier: float = 1.0

var card_size: Vector2 = Vector2(280, 420)
var stage_padding: Vector2 = Vector2(36, 36)

# Damped Harmonic Spring Physics (physical cardstock inertia)
var _spring_stiffness: float = 165.0
var _spring_damping: float = 15.5
var _target_tilt: Vector2 = Vector2.ZERO
var _cur_tilt: Vector2 = Vector2.ZERO
var _vel_tilt: Vector2 = Vector2.ZERO
var _target_ptr: Vector2 = Vector2(0.5, 0.5)
var _cur_ptr: Vector2 = Vector2(0.5, 0.5)
var _vel_ptr: Vector2 = Vector2.ZERO
var _target_lift: float = 0.0
var _cur_lift: float = 0.0
var _vel_lift: float = 0.0
var _hovered: bool = false
var _forced_pose: bool = false
var _flipping: bool = false
var _flip_angle_y: float = 0.0
var _time_seed: float = 0.0
var _time_elapsed: float = 0.0
var _hover_tell_played: bool = false
var _glitch_flash: float = 0.0

var _accent: Color = Color("#F2B84B")
var _rarity: String = "common"

var _sv: SubViewport = null
var _display_rect: TextureRect = null
var _outer_mat: ShaderMaterial = null
var _back_aura: Control = null
var _bg_rect: TextureRect = null
var _bg_mat: ShaderMaterial = null
var _fg_shadow_rect: TextureRect = null
var _fg_rect: TextureRect = null
var _fg_mat: ShaderMaterial = null
var _depth_debug_rect: ColorRect = null
var _depth_debug_mat: ShaderMaterial = null
var _floating_hud: Control = null
var _static_frame: Control = null
var _sub_lbl: Label = null
var _name_lbl: Label = null
var _art_window_size: Vector2 = Vector2(274, 282)
var _art_overscan_px: Vector2 = Vector2(22, 22)


func setup(
	data: Dictionary,
	idx: int = -1,
	extra_badge: String = "",
	force_foil: Variant = null,
	showcase: bool = true,
	start_face_down: bool = false,
	custom_card_size: Vector2 = Vector2.ZERO,
	custom_padding: Vector2 = Vector2.ZERO,
	forced_holo_style: int = -1
) -> void:
	card_data = data
	card_index = idx
	badge_text = extra_badge
	showcase_mode = showcase
	face_down = start_face_down
	_accent = ThemePalette.faction_color(str(data.get("faction", "neutral")))
	_rarity = str(data.get("rarity", "common"))
	_time_seed = float(abs(str(data.get("id", "jm")).hash() % 1000)) * 0.037

	if force_foil != null:
		is_foil = bool(force_foil)
	else:
		is_foil = bool(data.get("is_foil", false))

	if forced_holo_style >= 0:
		holo_style = forced_holo_style
	else:
		holo_style = CardDB.get_default_holo_style(card_data, is_foil)

	if custom_card_size != Vector2.ZERO:
		card_size = custom_card_size
	else:
		card_size = Vector2(280, 420) if showcase_mode else Vector2(150, 225)

	if custom_padding != Vector2.ZERO:
		stage_padding = custom_padding
	else:
		stage_padding = Vector2(36, 36) if showcase_mode else Vector2(11, 14)

	_rebuild()


func set_holo_style(style_id: int) -> void:
	holo_style = clampi(style_id, 0, 4)
	is_foil = holo_style > 0
	if _bg_mat != null:
		_bg_mat.set_shader_parameter("holo_style", holo_style)
	if _fg_mat != null:
		_fg_mat.set_shader_parameter("holo_style", holo_style)
	if _outer_mat != null:
		_outer_mat.set_shader_parameter("holo_style", holo_style)
		_outer_mat.set_shader_parameter("foil_intensity", 1.15 if holo_style == 4 else 1.0)
	if _sub_lbl != null:
		_sub_lbl.text = _format_subheader()
	if _name_lbl != null:
		var prefix := "✦ " if (is_foil and _rarity == "epic") else ("★ " if is_foil else "")
		_name_lbl.text = (prefix + str(card_data.get("name", "UNKNOWN"))).to_upper()
		_name_lbl.add_theme_color_override("font_color", Color("#FFF6DA") if (is_foil or _rarity == "epic") else ThemePalette.BONE_WHITE)
	if _static_frame != null:
		_static_frame.queue_redraw()


func set_view_mode(mode_id: int) -> void:
	view_mode = clampi(mode_id, 0, 2)
	if _depth_debug_rect != null:
		_depth_debug_rect.visible = (view_mode == ViewMode.DEPTH_FIELD)
	parallax_multiplier = 2.1 if view_mode == ViewMode.EXPLODED_3D else 1.0
	if view_mode == ViewMode.EXPLODED_3D and not _hovered and not _forced_pose:
		# Give an immediate inviting 3D angle so layer separation is unmistakable right away
		_target_tilt = Vector2(0.68, -0.28)
		_target_ptr = Vector2(0.76, 0.36)
		_target_lift = 1.0
	elif view_mode != ViewMode.EXPLODED_3D and not _hovered and not _forced_pose:
		_target_tilt = Vector2.ZERO
		_target_ptr = Vector2(0.5, 0.5)
		_target_lift = 0.0
	_apply_layer_transforms()


func set_forced_tilt(tilt_vec: Vector2, lift_val: float = 1.0) -> void:
	_forced_pose = true
	_target_tilt = Vector2(clampf(tilt_vec.x, -1.0, 1.0), clampf(tilt_vec.y, -1.0, 1.0))
	_cur_tilt = _target_tilt
	_vel_tilt = Vector2.ZERO
	_target_ptr = Vector2(0.5 + _target_tilt.x * 0.42, 0.5 + _target_tilt.y * 0.42)
	_cur_ptr = _target_ptr
	_vel_ptr = Vector2.ZERO
	_target_lift = clampf(lift_val, 0.0, 1.0)
	_cur_lift = _target_lift
	_vel_lift = 0.0
	_apply_layer_transforms()


func clear_forced_tilt() -> void:
	_forced_pose = false
	if not _hovered:
		_target_tilt = Vector2.ZERO
		_target_ptr = Vector2(0.5, 0.5)
		_target_lift = 0.0


func get_reveal_tier() -> int:
	if is_foil or _rarity == "epic":
		return 3
	if _rarity == "rare":
		return 2
	if _rarity == "uncommon":
		return 1
	return 0


func get_masked_tell_tier() -> int:
	# Dramatic Foil Overload hides behind a calm Rare tell until mid-flip!
	if dramatic_upgrade:
		return 2
	return get_reveal_tier()


func is_flipping() -> bool:
	return _flipping


func flip_face_up() -> void:
	flip_face_up_tiered(0)


func flip_face_up_tiered(combo_idx: int = 0) -> void:
	if not face_down or _flipping:
		return
	_flipping = true
	var tier := get_reveal_tier()
	if DisplayServer.get_name() == "headless":
		face_down = false
		_flipping = false
		_rebuild()
		reveal_apex.emit(self, card_data, is_foil, _rarity, dramatic_upgrade)
		reveal_finished.emit(self)
		return

	pivot_offset = (card_size + stage_padding * 2.0) * 0.5
	var base_z := z_index
	if tier >= 2:
		z_index = base_z + (16 if tier >= 3 else 8)

	var tw := create_tween()
	if tier <= 1:
		# Stiff, dry mechanical dossier turnover — dead-stop slap onto steel (zero rubbery bounce!)
		var pitch := randf_range(0.93, 1.04)
		tw.tween_method(func(a: float): _flip_angle_y = a; _apply_layer_transforms(), 0.0, PI * 0.48, 0.10).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tw.tween_callback(func():
			face_down = false
			_rebuild()
			_flip_angle_y = -PI * 0.48
			_apply_layer_transforms()
			NoirAudio.play_sfx("flip_uncommon" if tier == 1 else "flip_common", pitch)
			reveal_apex.emit(self, card_data, is_foil, _rarity, false)
		)
		tw.tween_method(func(a: float): _flip_angle_y = a; _apply_layer_transforms(), -PI * 0.48, 0.0, 0.15).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
		tw.tween_callback(func():
			_flipping = false
			reveal_finished.emit(self)
		)
	elif tier == 2:
		# Heavy weighted Rare lock — hydraulic breech-bolt slam with dark D-minor low brass
		tw.set_parallel(true)
		tw.tween_method(func(a: float): _flip_angle_y = a; _apply_layer_transforms(), 0.0, PI * 0.48, 0.15).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tw.tween_property(self, "scale", Vector2(1.05, 1.05), 0.15).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.chain().tween_callback(func():
			face_down = false
			_rebuild()
			_flip_angle_y = -PI * 0.48
			_apply_layer_transforms()
			NoirAudio.play_sfx("flip_rare", randf_range(0.96, 1.02), 1.0)
			reveal_apex.emit(self, card_data, is_foil, _rarity, false)
		)
		tw.set_parallel(true)
		tw.tween_method(func(a: float): _flip_angle_y = a; _apply_layer_transforms(), -PI * 0.48, 0.0, 0.22).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
		tw.tween_property(self, "scale", Vector2.ONE, 0.22).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
		tw.chain().tween_callback(func():
			z_index = base_z
			_flipping = false
			reveal_finished.emit(self)
		)
	else:
		# MONSOON STRIKE HERO MOMENT (Epic / Sunpillar Foil) + Optional Breaker-Arc Foil Overload!
		tw.set_parallel(true)
		tw.tween_method(func(a: float): _flip_angle_y = a; _apply_layer_transforms(), 0.0, PI * 0.46, 0.16).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tw.tween_property(self, "scale", Vector2(1.10, 1.10), 0.16).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		if dramatic_upgrade:
			# Snag hard near 90 deg, sputter with crimson/amber tungsten arc, then slam open!
			tw.chain().tween_callback(func():
				_glitch_flash = 1.0
				NoirAudio.play_sfx("foil_crack", randf_range(0.96, 1.02), 2.0)
			)
			tw.tween_method(func(t_u: float):
				_glitch_flash = 1.0 - t_u * 0.25
				if _display_rect != null:
					var jag := 1.0 if sin(t_u * 92.0) > 0.0 else -1.0
					_display_rect.position = Vector2(jag * (3.5 + t_u * 3.0), cos(t_u * 78.0) * 2.4)
				if _back_aura != null:
					_back_aura.queue_redraw()
			, 0.0, 1.0, 0.26)
		tw.chain().tween_callback(func():
			_glitch_flash = 0.0
			face_down = false
			_rebuild()
			_flip_angle_y = -PI * 0.48
			_apply_layer_transforms()
			NoirAudio.play_sfx("flip_epic", randf_range(0.97, 1.01), 2.0)
			reveal_apex.emit(self, card_data, is_foil, _rarity, dramatic_upgrade)
		)
		tw.tween_interval(0.07) # Heavy industrial hit-stop right at apex!
		tw.set_parallel(true)
		tw.tween_method(func(a: float): _flip_angle_y = a; _apply_layer_transforms(), -PI * 0.48, 0.0, 0.28).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
		tw.tween_property(self, "scale", Vector2(1.03, 1.03), 0.28).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
		tw.chain().tween_property(self, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tw.tween_callback(func():
			z_index = base_z
			_flipping = false
			if is_foil:
				_run_auto_parallax_sweep()
			reveal_finished.emit(self)
		)


func _run_auto_parallax_sweep() -> void:
	if _hovered or DisplayServer.get_name() == "headless":
		return
	var sw := create_tween()
	sw.tween_method(func(u: float):
		if _hovered:
			clear_forced_tilt()
			return
		var env := sin(PI * u)
		var tx := sin(TAU * u) * 0.72 * env
		var ty := -sin(PI * u * 1.4) * 0.30 * env
		set_forced_tilt(Vector2(tx, ty), env * 0.88)
	, 0.0, 1.0, 1.05).set_trans(Tween.TRANS_SINE)
	sw.tween_callback(func():
		if not _hovered:
			clear_forced_tilt()
	)


func _process(delta: float) -> void:
	var dt := minf(delta, 0.033)
	_time_elapsed += dt
	if not _forced_pose:
		# Damped Harmonic Spring integration for physical cardboard weight & smooth overshoot!
		var acc_t := (_target_tilt - _cur_tilt) * _spring_stiffness - _vel_tilt * _spring_damping
		_vel_tilt += acc_t * dt
		_cur_tilt += _vel_tilt * dt

		var acc_p := (_target_ptr - _cur_ptr) * _spring_stiffness - _vel_ptr * _spring_damping
		_vel_ptr += acc_p * dt
		_cur_ptr += _vel_ptr * dt

		var acc_l := (_target_lift - _cur_lift) * (_spring_stiffness * 0.85) - _vel_lift * (_spring_damping * 0.95)
		_vel_lift += acc_l * dt
		_cur_lift += _vel_lift * dt

	if face_down and pack_reveal_mode:
		if _back_aura != null and (_cur_lift > 0.02 or _glitch_flash > 0.01):
			_back_aura.queue_redraw()
		if _display_rect != null and not _flipping:
			var tell_t := get_masked_tell_tier()
			if tell_t >= 3 and _cur_lift > 0.10:
				var amp := (_cur_lift - 0.10) * 2.3
				_display_rect.position = Vector2(sin(_time_elapsed * 68.0) * amp, cos(_time_elapsed * 59.0) * amp * 0.65)
			elif tell_t == 2 and _cur_lift > 0.22:
				var amp2 := (_cur_lift - 0.22) * 0.95
				_display_rect.position = Vector2(sin(_time_elapsed * 46.0) * amp2, 0.0)
			else:
				_display_rect.position = Vector2.ZERO
	elif _display_rect != null and not _flipping and _display_rect.position != Vector2.ZERO:
		_display_rect.position = Vector2.ZERO

	_apply_layer_transforms()


func _apply_layer_transforms() -> void:
	var max_rot_x := deg_to_rad(15.5 if showcase_mode else 13.5)
	var max_rot_y := deg_to_rad(17.5 if showcase_mode else 15.0)
	var rot_x := -_cur_tilt.y * max_rot_x
	var rot_y := _cur_tilt.x * max_rot_y + _flip_angle_y

	if _outer_mat != null:
		_outer_mat.set_shader_parameter("rot_rad", Vector2(rot_x, rot_y))
		_outer_mat.set_shader_parameter("pointer", _cur_ptr)
		_outer_mat.set_shader_parameter("hover_lift", clampf(_cur_lift, 0.0, 1.0))
		if face_down and pack_reveal_mode:
			# Strictly dark matte at rest; subdued oxidized metallic edge sheen on hover (never rainbow on backs!)
			var l_val := clampf(_cur_lift, 0.0, 1.0)
			var tell := get_masked_tell_tier()
			var active_holo := 0
			if l_val > 0.06 and tell >= 2:
				active_holo = 1
			_outer_mat.set_shader_parameter("holo_style", active_holo)
			_outer_mat.set_shader_parameter("foil_intensity", smoothstep(0.06, 0.85, l_val) * (0.34 if tell >= 3 else 0.20))

	var p_scale := (1.0 if showcase_mode else 0.58) * parallax_multiplier
	var base_pos := -_art_overscan_px

	# Image-only 3D depth parallax (active ONLY on Foil cards; card frame & HUD stay rock-solid locked!)
	if is_foil:
		if _bg_rect != null:
			var bg_shift := -_cur_tilt * (6.8 * p_scale)
			bg_shift.x = clampf(bg_shift.x, -_art_overscan_px.x + 1.0, _art_overscan_px.x - 1.0)
			bg_shift.y = clampf(bg_shift.y, -_art_overscan_px.y + 1.0, _art_overscan_px.y - 1.0)
			_bg_rect.position = base_pos + bg_shift

		if _fg_shadow_rect != null:
			var sh_shift := -_cur_tilt * (1.4 * p_scale) + Vector2(2.0, 3.5) * p_scale
			sh_shift.x = clampf(sh_shift.x, -_art_overscan_px.x + 1.0, _art_overscan_px.x - 1.0)
			sh_shift.y = clampf(sh_shift.y, -_art_overscan_px.y + 1.0, _art_overscan_px.y - 1.0)
			_fg_shadow_rect.position = base_pos + sh_shift
			var tilt_mag := clampf(_cur_tilt.length(), 0.0, 1.0)
			_fg_shadow_rect.modulate = Color(0.01, 0.02, 0.04, 0.14 + tilt_mag * 0.34)

		if _fg_rect != null:
			var fg_shift := _cur_tilt * (7.5 * p_scale)
			fg_shift.x = clampf(fg_shift.x, -_art_overscan_px.x + 1.0, _art_overscan_px.x - 1.0)
			fg_shift.y = clampf(fg_shift.y, -_art_overscan_px.y + 1.0, _art_overscan_px.y - 1.0)
			_fg_rect.position = base_pos + fg_shift
	else:
		if _bg_rect != null:
			_bg_rect.position = base_pos

	# Card frame, nameplate, cost pips, rules, and stat blocks stay strictly locked to cardstock (image-only parallax!)
	if _floating_hud != null:
		_floating_hud.position = Vector2.ZERO

	# Update Iridescent foil shaders on BG & FG
	if _bg_mat != null:
		_bg_mat.set_shader_parameter("tilt", _cur_tilt)
		_bg_mat.set_shader_parameter("pointer", _cur_ptr)
		_bg_mat.set_shader_parameter("hover_boost", clampf(_cur_lift, 0.0, 1.0))
	if _fg_mat != null:
		_fg_mat.set_shader_parameter("tilt", _cur_tilt)
		_fg_mat.set_shader_parameter("pointer", _cur_ptr)
		_fg_mat.set_shader_parameter("hover_boost", clampf(_cur_lift, 0.0, 1.0))


func _rebuild() -> void:
	for ch in get_children():
		ch.queue_free()

	_sv = null
	_display_rect = null
	_outer_mat = null
	_back_aura = null
	_bg_rect = null
	_bg_mat = null
	_fg_shadow_rect = null
	_fg_rect = null
	_fg_mat = null
	_depth_debug_rect = null
	_depth_debug_mat = null
	_floating_hud = null
	_static_frame = null
	_sub_lbl = null
	_name_lbl = null

	var total_size := card_size + stage_padding * 2.0
	custom_minimum_size = total_size
	size = total_size
	pivot_offset = total_size * 0.5
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = false

	# Dedicated SubViewport rendered at exact card dimensions
	_sv = SubViewport.new()
	_sv.size = Vector2i(int(card_size.x), int(card_size.y))
	_sv.transparent_bg = true
	_sv.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_sv)

	if face_down:
		_build_face_down_stage(_sv)
	else:
		_build_face_up_stage(_sv)

	# Outer 3D Perspective Card Display Rect (padded so tilted corners & shadow never clip!)
	_display_rect = TextureRect.new()
	_display_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_display_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_display_rect.texture = _sv.get_texture()
	_display_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_display_rect.stretch_mode = TextureRect.STRETCH_SCALE

	_outer_mat = ShaderMaterial.new()
	_outer_mat.shader = load("res://shaders/card_3d_stage.gdshader")
	_outer_mat.set_shader_parameter("card_scale", Vector2(card_size.x / total_size.x, card_size.y / total_size.y))
	_outer_mat.set_shader_parameter("card_aspect", card_size.x / maxf(1.0, card_size.y))
	var fd_tell := get_masked_tell_tier()
	var fd_holo := 0 if pack_reveal_mode else (1 if fd_tell >= 2 else 0)
	var fd_col := Color("#D9383A") if fd_tell >= 3 else (Color("#D98E2B") if fd_tell == 2 else (Color("#5CA6B0") if fd_tell == 1 else Color("#4C5858")))
	_outer_mat.set_shader_parameter("holo_style", holo_style if not face_down else fd_holo)
	_outer_mat.set_shader_parameter("foil_intensity", (1.15 if holo_style == 4 else 1.0) if not face_down else (0.0 if pack_reveal_mode else (0.38 if fd_tell >= 3 else 0.24)))
	_outer_mat.set_shader_parameter("accent_color", _rarity_border_color() if not face_down else fd_col)
	_outer_mat.set_shader_parameter("shadow_strength", 0.78 if showcase_mode else 0.62)
	_display_rect.material = _outer_mat
	add_child(_display_rect)

	_apply_layer_transforms()


func _build_face_down_stage(sv: SubViewport) -> void:
	var root_c := Control.new()
	root_c.size = card_size
	root_c.clip_contents = true
	sv.add_child(root_c)

	var back_tex := CardDB.get_ui_art("card_back")
	if back_tex != null:
		var tr := TextureRect.new()
		tr.position = Vector2.ZERO
		tr.size = card_size
		tr.texture = back_tex
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		root_c.add_child(tr)
	else:
		var bg := ColorRect.new()
		bg.size = card_size
		bg.color = ThemePalette.BG_CARBON
		root_c.add_child(bg)

	# Crisp Pure SL24 outer hairline (strictly neutral at rest in pack_reveal_mode!)
	var border := Control.new()
	border.size = card_size
	var rest_col := ThemePalette.LINE_CRISP if pack_reveal_mode else (ThemePalette.SIGNAL_ORANGE if (is_foil or _rarity in ["rare", "epic"]) else ThemePalette.LINE_CRISP)
	border.draw.connect(func(): border.draw_rect(Rect2(1.0, 1.0, card_size.x - 2.0, card_size.y - 2.0), rest_col, false, 1.4))
	root_c.add_child(border)

	# Dynamic Pre-Flip Military Recon Hover Tell & Mid-Flip Breaker-Arc Crack Overlay
	_back_aura = Control.new()
	_back_aura.size = card_size
	_back_aura.draw.connect(_draw_face_down_tell)
	root_c.add_child(_back_aura)

	var hint_bg := ColorRect.new()
	hint_bg.position = Vector2(14, card_size.y - 24)
	hint_bg.size = Vector2(card_size.x - 28, 17)
	hint_bg.color = Color(0.035, 0.038, 0.042, 0.94)
	root_c.add_child(hint_bg)

	var hint := Label.new()
	hint.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hint.text = "SEALED // CLICK" if pack_reveal_mode else "DECRYPT // CLICK"
	hint.add_theme_font_override("font", ThemePalette.font_mono_bold)
	hint.add_theme_font_size_override("font_size", 10 if showcase_mode else 8)
	hint.add_theme_color_override("font_color", ThemePalette.TEXT_MUTED if pack_reveal_mode else (ThemePalette.SIGNAL_ORANGE if is_foil else ThemePalette.INDUSTRIAL_WHITE))
	hint_bg.add_child(hint)


func _draw_face_down_tell() -> void:
	if _back_aura == null:
		return
	var c := _back_aura
	var w := card_size.x
	var h := card_size.y
	var lift := clampf(_cur_lift, 0.0, 1.0)

	# Mid-flip Foil Overload: harsh crimson/tungsten-amber industrial circuit-breaker arc!
	if _glitch_flash > 0.01:
		var gcol := Color("#D9383A") if fmod(_time_elapsed * 30.0, 2.0) < 1.0 else Color("#E89B2D")
		c.draw_rect(Rect2(0, 0, w, h), Color(0.06, 0.02, 0.02, 0.55 * _glitch_flash), true)
		c.draw_rect(Rect2(2, 2, w - 4, h - 4), gcol * Color(1, 1, 1, 0.95 * _glitch_flash), false, 3.0)
		# Horizontal CRT static interference rips
		for si in range(4):
			var sy := fmod(_time_elapsed * 420.0 + float(si) * 53.0, h - 12.0) + 6.0
			c.draw_rect(Rect2(4, sy, w - 8, 2.5), gcol * Color(1, 1, 1, 0.65 * _glitch_flash), true)
		# Jagged molten tungsten arc across the dossier seal
		var pts := PackedVector2Array([
			Vector2(w * 0.14, h * 0.14), Vector2(w * 0.44, h * 0.36),
			Vector2(w * 0.35, h * 0.52), Vector2(w * 0.68, h * 0.68), Vector2(w * 0.86, h * 0.88)
		])
		c.draw_polyline(pts, Color("#FFF0C8") * Color(1, 1, 1, 0.95 * _glitch_flash), 2.4)
		c.draw_polyline(pts, gcol * Color(1, 1, 1, 0.72 * _glitch_flash), 5.0)
		return

	if not pack_reveal_mode or lift < 0.04:
		return

	var tell := get_masked_tell_tier()
	var pulse := 0.50 + 0.50 * sin(_time_elapsed * (11.0 if tell >= 3 else 5.0))
	var col := Color("#7D8A82") # Common: olive-slate field steel
	var tag_txt := "STD // FIELD"
	if tell == 1:
		col = Color("#5CA6B0") # Uncommon: cold tactical steel-slate
		tag_txt = "TAC // CONFIRMED"
	elif tell == 2:
		col = Color("#D98E2B") # Rare: oxidized molten brass-amber
		tag_txt = "PRIORITY // RARE"
	elif tell >= 3:
		# Epic / Foil: grimdark flare-crimson & molten tungsten strobe (zero neon rainbow on backs!)
		col = Color("#D9383A").lerp(Color("#E59A2E"), 0.5 + 0.5 * sin(_time_elapsed * 9.5))
		tag_txt = "⚠ APEX // FOIL LOCK"

	# Subtle dark recon-overlay wash + crisp tactical rim
	if tell >= 2:
		c.draw_rect(Rect2(2, 2, w - 4, h - 4), col * Color(1, 1, 1, lift * (0.09 if tell == 2 else 0.14)), true)
	c.draw_rect(Rect2(1.5, 1.5, w - 3.0, h - 3.0), col * Color(1, 1, 1, lift * (0.42 + 0.50 * pulse)), false, 1.6 + float(tell) * 0.7)

	# Heavy stenciled corner target brackets
	var bl := 10.0 + float(tell) * 3.5
	var bc := col * Color(1, 1, 1, lift * (0.65 if tell == 0 else 0.96))
	var bw := 1.6 if tell <= 1 else 2.4
	c.draw_line(Vector2(5, 5), Vector2(5 + bl, 5), bc, bw)
	c.draw_line(Vector2(5, 5), Vector2(5, 5 + bl), bc, bw)
	c.draw_line(Vector2(w - 5, 5), Vector2(w - 5 - bl, 5), bc, bw)
	c.draw_line(Vector2(w - 5, 5), Vector2(w - 5, 5 + bl), bc, bw)
	c.draw_line(Vector2(5, h - 5), Vector2(5 + bl, h - 5), bc, bw)
	c.draw_line(Vector2(5, h - 5), Vector2(5, h - 5 - bl), bc, bw)
	c.draw_line(Vector2(w - 5, h - 5), Vector2(w - 5 - bl, h - 5), bc, bw)
	c.draw_line(Vector2(w - 5, h - 5), Vector2(w - 5, h - 5 - bl), bc, bw)

	# Sweeping recon scanline (tier 1+) & top stenciled recon readout tag
	if tell >= 1:
		var scan_y := fmod(_time_elapsed * (115.0 if tell >= 3 else (72.0 if tell == 2 else 44.0)), h - 22.0) + 11.0
		c.draw_line(Vector2(4, scan_y), Vector2(w - 4, scan_y), col * Color(1, 1, 1, lift * (0.28 + 0.14 * float(tell))), 2.2 if tell >= 3 else 1.3)

	var tag_r := Rect2(12, 11, w - 24, 18)
	c.draw_rect(tag_r, Color(0.02, 0.025, 0.028, 0.88 * lift), true)
	c.draw_rect(tag_r, col * Color(1, 1, 1, lift * 0.88), false, 1.2)
	c.draw_string(ThemePalette.font_mono, Vector2(tag_r.position.x, tag_r.position.y + 13), tag_txt, HORIZONTAL_ALIGNMENT_CENTER, int(tag_r.size.x), 8, col * Color(1, 1, 1, lift))

	if tell >= 3:
		# Center tactical lock-on reticle + gritty CRT static scan glitches for Apex / Foil Lock!
		var cx := w * 0.5
		var cy := h * 0.5
		var rr := 22.0 + (1.0 - lift) * 14.0
		c.draw_arc(Vector2(cx, cy), rr, 0.0, TAU, 36, col * Color(1, 1, 1, lift * 0.72), 1.4)
		c.draw_line(Vector2(cx - rr - 7, cy), Vector2(cx - rr + 5, cy), col * Color(1, 1, 1, lift * 0.88), 1.6)
		c.draw_line(Vector2(cx + rr - 5, cy), Vector2(cx + rr + 7, cy), col * Color(1, 1, 1, lift * 0.88), 1.6)
		c.draw_line(Vector2(cx, cy - rr - 7), Vector2(cx, cy - rr + 5), col * Color(1, 1, 1, lift * 0.88), 1.6)
		c.draw_line(Vector2(cx, cy + rr - 5), Vector2(cx, cy + rr + 7), col * Color(1, 1, 1, lift * 0.88), 1.6)
		# Brief horizontal static glitch flicker
		var gy := fmod(_time_elapsed * 290.0, h - 30.0) + 15.0
		c.draw_rect(Rect2(6, gy, w - 12, 1.5), Color("#E59A2E", lift * 0.35 * pulse), true)


func _build_face_up_stage(sv: SubViewport) -> void:
	var w := card_size.x
	var h := card_size.y

	var root_c := Control.new()
	root_c.position = Vector2.ZERO
	root_c.size = card_size
	root_c.clip_contents = true
	sv.add_child(root_c)

	# 1. Matte Carbon / Obsidian Base
	var base_bg := ColorRect.new()
	base_bg.size = card_size
	base_bg.color = Color("#08070E") if _rarity == "epic" else (Color("#0E0C08") if _rarity == "rare" else ThemePalette.BG_CARBON)
	root_c.add_child(base_bg)

	# 2. Clipped Art Parallax Window (Top 67% of Card)
	var art_h := h * 0.67
	_art_window_size = Vector2(w - 6.0, art_h - 3.0)
	_art_overscan_px = Vector2(24.0 if showcase_mode else 14.0, 24.0 if showcase_mode else 14.0)
	var overscan_size := _art_window_size + _art_overscan_px * 2.0

	var art_win := Control.new()
	art_win.position = Vector2(3, 3)
	art_win.size = _art_window_size
	art_win.clip_contents = true
	root_c.add_child(art_win)

	var cid := str(card_data.get("id", card_data.get("card_id", "")))
	var bg_tex: Texture2D = CardDB.get_card_bg(cid)
	var fg_tex: Texture2D = CardDB.get_card_fg(cid)
	var depth_tex: Texture2D = CardDB.get_card_depth(cid)
	var art_tex: Texture2D = CardDB.get_card_art(cid)
	var use_foil_parallax := is_foil and (bg_tex != null and fg_tex != null)
	var has_d := (depth_tex != null)

	var holo_shader: Shader = load("res://shaders/iridescent_foil.gdshader")

	# Artwork Base Layer (Inpainted BG + Sunpillar Foil for Foils; crisp flat art for Standard Matte)
	_bg_rect = TextureRect.new()
	_bg_rect.position = -_art_overscan_px
	_bg_rect.size = overscan_size
	_bg_rect.texture = bg_tex if use_foil_parallax else art_tex
	_bg_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_bg_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED

	if is_foil:
		_bg_mat = ShaderMaterial.new()
		_bg_mat.shader = holo_shader
		_bg_mat.set_shader_parameter("render_mode_id", 1 if use_foil_parallax else 0)
		_bg_mat.set_shader_parameter("holo_style", holo_style)
		if has_d:
			_bg_mat.set_shader_parameter("depth_tex", depth_tex)
		_bg_mat.set_shader_parameter("has_depth", 1.0 if has_d else 0.0)
		_bg_mat.set_shader_parameter("accent_color", _accent)
		_bg_mat.set_shader_parameter("foil_intensity", 1.08)
		_bg_mat.set_shader_parameter("time_offset", _time_seed)
		_bg_rect.material = _bg_mat
	art_win.add_child(_bg_rect)

	if use_foil_parallax:
		# Soft Parallax Cast Shadow of Foreground onto Background behind it
		_fg_shadow_rect = TextureRect.new()
		_fg_shadow_rect.position = -_art_overscan_px
		_fg_shadow_rect.size = overscan_size
		_fg_shadow_rect.texture = fg_tex
		_fg_shadow_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_fg_shadow_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		_fg_shadow_rect.modulate = Color(0.01, 0.02, 0.04, 0.20)
		art_win.add_child(_fg_shadow_rect)

		# Foreground Subject Cutout + Intra-Subject Depth Relief + Sunpillar Highlights
		_fg_rect = TextureRect.new()
		_fg_rect.position = -_art_overscan_px
		_fg_rect.size = overscan_size
		_fg_rect.texture = fg_tex
		_fg_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_fg_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED

		_fg_mat = ShaderMaterial.new()
		_fg_mat.shader = holo_shader
		_fg_mat.set_shader_parameter("render_mode_id", 2)
		_fg_mat.set_shader_parameter("holo_style", holo_style)
		if has_d:
			_fg_mat.set_shader_parameter("depth_tex", depth_tex)
		_fg_mat.set_shader_parameter("has_depth", 1.0 if has_d else 0.0)
		_fg_mat.set_shader_parameter("depth_parallax", 0.022 if showcase_mode else 0.015)
		_fg_mat.set_shader_parameter("accent_color", _accent)
		_fg_mat.set_shader_parameter("foil_intensity", 1.05)
		_fg_mat.set_shader_parameter("time_offset", _time_seed)
		_fg_rect.material = _fg_mat
		art_win.add_child(_fg_rect)

	# Neural Depth Field Debug Visualizer Layer (Toggled via DEPTH MAP mode in Inspector)
	_depth_debug_rect = ColorRect.new()
	_depth_debug_rect.position = Vector2.ZERO
	_depth_debug_rect.size = _art_window_size
	_depth_debug_rect.visible = (view_mode == ViewMode.DEPTH_FIELD)
	_depth_debug_mat = ShaderMaterial.new()
	_depth_debug_mat.shader = holo_shader
	_depth_debug_mat.set_shader_parameter("render_mode_id", 4)
	if has_d:
		_depth_debug_mat.set_shader_parameter("depth_tex", depth_tex)
	_depth_debug_mat.set_shader_parameter("has_depth", 1.0 if has_d else 0.0)
	_depth_debug_rect.material = _depth_debug_mat
	art_win.add_child(_depth_debug_rect)

	# 3. Locked Cardstock Frame & Lower Fade Plate (offset = 0 so edges never clip!)
	_static_frame = Control.new()
	_static_frame.size = card_size
	_static_frame.draw.connect(_draw_static_frame)
	root_c.add_child(_static_frame)

	# 4. Floating HUD Layer (offset = +8 -> Nameplate, Index Tab, Cost Pips, Rules, Stat Blocks!)
	_floating_hud = Control.new()
	_floating_hud.size = card_size
	_floating_hud.draw.connect(_draw_floating_plates)
	root_c.add_child(_floating_hud)

	_populate_floating_labels(_floating_hud)


func _populate_floating_labels(hud: Control) -> void:
	var w := card_size.x
	var h := card_size.y
	var name_y := h * 0.565

	_name_lbl = Label.new()
	_name_lbl.position = Vector2(11, name_y)
	_name_lbl.size = Vector2(w - 22, 26 if showcase_mode else 19)
	_name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_name_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var prefix := "✦ " if (is_foil and _rarity == "epic") else ("★ " if is_foil else "")
	_name_lbl.text = (prefix + str(card_data.get("name", "UNKNOWN"))).to_upper()
	_name_lbl.add_theme_font_override("font", ThemePalette.font_poster if showcase_mode else ThemePalette.font_card_title)
	_name_lbl.add_theme_font_size_override("font_size", 23 if showcase_mode else 13)
	_name_lbl.add_theme_color_override("font_color", Color("#FFF6DA") if (is_foil or _rarity == "epic") else ThemePalette.BONE_WHITE)
	_name_lbl.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.96))
	_name_lbl.add_theme_constant_override("shadow_offset_x", 0)
	_name_lbl.add_theme_constant_override("shadow_offset_y", 2)
	hud.add_child(_name_lbl)

	_sub_lbl = Label.new()
	_sub_lbl.position = Vector2(11, name_y + (24 if showcase_mode else 17))
	_sub_lbl.size = Vector2(w - 22, 14)
	_sub_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_sub_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_sub_lbl.text = _format_subheader()
	_sub_lbl.add_theme_font_override("font", ThemePalette.font_expanded)
	_sub_lbl.add_theme_font_size_override("font_size", 8 if showcase_mode else 6)
	_sub_lbl.add_theme_color_override("font_color", _accent.lightened(0.15))
	hud.add_child(_sub_lbl)

	var bh_est := 30.0 if showcase_mode else 23.0
	var rules_top := name_y + (40 if showcase_mode else 30)
	var rules_h := (h - bh_est - 12.0) - rules_top
	var rules_vb := VBoxContainer.new()
	rules_vb.position = Vector2(11, rules_top)
	rules_vb.size = Vector2(w - 22, maxf(16.0, rules_h))
	rules_vb.clip_contents = true
	rules_vb.alignment = BoxContainer.ALIGNMENT_CENTER
	rules_vb.add_theme_constant_override("separation", 4)
	hud.add_child(rules_vb)

	var rules_lbl := Label.new()
	rules_lbl.text = _format_card_body()
	rules_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	rules_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rules_lbl.add_theme_font_override("font", ThemePalette.font_grotesk_bold)
	rules_lbl.add_theme_font_size_override("font_size", 12 if showcase_mode else 8)
	rules_lbl.add_theme_constant_override("line_spacing", -2)
	rules_lbl.add_theme_color_override("font_color", ThemePalette.BONE_WHITE)
	rules_vb.add_child(rules_lbl)

	if showcase_mode and str(card_data.get("flavor", "")) != "":
		var flav := Label.new()
		flav.text = "“%s”" % str(card_data.get("flavor", ""))
		flav.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		flav.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		flav.add_theme_font_override("font", ThemePalette.font_grotesk_reg)
		flav.add_theme_font_size_override("font_size", 11)
		flav.add_theme_color_override("font_color", ThemePalette.TEXT_MUTED)
		rules_vb.add_child(flav)

	if badge_text != "":
		var b_col := ThemePalette.SIGNAL_VOLT if is_foil else ThemePalette.BONE_WHITE
		var b_bg := PanelContainer.new()
		b_bg.position = Vector2(8, 30 if showcase_mode else 24)
		var b_sb := StyleBoxFlat.new()
		b_sb.bg_color = b_col if is_foil else Color(0.03, 0.04, 0.05, 0.90)
		b_sb.border_color = b_col
		b_sb.set_border_width_all(1)
		b_sb.content_margin_left = 4
		b_sb.content_margin_right = 4
		b_sb.content_margin_top = 1
		b_sb.content_margin_bottom = 1
		b_bg.add_theme_stylebox_override("panel", b_sb)
		hud.add_child(b_bg)

		var b_lbl := Label.new()
		b_lbl.text = badge_text
		b_lbl.add_theme_font_override("font", ThemePalette.font_mono)
		b_lbl.add_theme_font_size_override("font_size", 10 if showcase_mode else 8)
		b_lbl.add_theme_color_override("font_color", ThemePalette.BG_CARBON if is_foil else ThemePalette.SIGNAL_VOLT)
		b_bg.add_child(b_lbl)


func _format_subheader() -> String:
	var tier_num := int(card_data.get("tier", 1))
	var fac_tag := str(card_data.get("faction", "neu")).substr(0, 3).to_upper()
	var sub_txt := "%s.T%d // %s" % [fac_tag, tier_num, str(card_data.get("subtype", "unit")).to_upper()]
	if is_foil:
		sub_txt += " // HOLO"
	return sub_txt


func _format_card_body() -> String:
	var ctype := str(card_data.get("card_type", "unit"))
	if ctype == "tech":
		var b: Dictionary = card_data.get("bonuses", {})
		var bp: Array[String] = []
		if int(b.get("attack", 0)) > 0:
			bp.append("+%d ATK" % int(b["attack"]))
		if int(b.get("defense", 0)) > 0:
			bp.append("+%d DEF" % int(b["defense"]))
		if int(b.get("hp", 0)) > 0:
			bp.append("+%d HP" % int(b["hp"]))
		if int(b.get("stealth", 0)) > 0:
			bp.append("+%d STL" % int(b["stealth"]))
		for ab in b.get("abilities", []):
			bp.append(str(ab).replace("_", " ").to_upper())
		return "MOD: " + " · ".join(bp)
	if ctype == "tactic" or ctype == "event":
		return CombatResolver.describe_card_effect(card_data)
	var abs_arr: Array = card_data.get("abilities", [])
	if not abs_arr.is_empty():
		var pretty: Array[String] = []
		for a in abs_arr:
			pretty.append(str(a).replace("_", " ").to_upper())
		return " · ".join(pretty)
	return str(CardDB.get_faction(str(card_data.get("faction", ""))).get("name", "")).to_upper()


func _rarity_border_color() -> Color:
	match _rarity:
		"epic":
			return ThemePalette.RARITY_COLORS["epic"].lerp(_accent, 0.25)
		"rare":
			return ThemePalette.SIGNAL_AMBER.lerp(_accent, 0.25)
		"uncommon":
			return ThemePalette.RARITY_COLORS["uncommon"].lerp(_accent, 0.30)
		_:
			return ThemePalette.LINE_BRIGHT


func _draw_static_frame() -> void:
	var c := _static_frame
	var w := card_size.x
	var h := card_size.y
	var trim := _rarity_border_color()
	var dark_plate := Color("#07060C") if _rarity == "epic" else (Color("#0B0A07") if _rarity == "rare" else Color("#070A0D"))

	# Smoked Carbon Lower Fade blending Full-Bleed Art into Lower Plate
	var fade_top := h * 0.43
	var fade_bot := h * 0.67
	for i in range(12):
		var t0 := float(i) / 12.0
		var t1 := float(i + 1) / 12.0
		var y0 := lerpf(fade_top, fade_bot, t0)
		var y1 := lerpf(fade_top, fade_bot, t1)
		c.draw_rect(Rect2(3, y0, w - 6, y1 - y0 + 1.0), Color(dark_plate.r, dark_plate.g, dark_plate.b, t1 * t1 * 0.96), true)
	c.draw_rect(Rect2(3, fade_bot, w - 6, h - fade_bot - 3), dark_plate, true)

	# Seam Bar & Rarity Signal Diamond + 4-bar code glyph
	var seam_y := h * 0.56
	c.draw_line(Vector2(3, seam_y), Vector2(w - 3, seam_y), ThemePalette.LINE_CRISP, 1.0)
	c.draw_rect(Rect2(3, seam_y - 1.5, w * 0.34, 3.0), _accent, true)
	var rx := w - 15.0
	var rsz := 5.0 if showcase_mode else 3.8
	c.draw_colored_polygon(PackedVector2Array([
		Vector2(rx, seam_y - rsz), Vector2(rx + rsz, seam_y), Vector2(rx, seam_y + rsz), Vector2(rx - rsz, seam_y)
	]), ThemePalette.rarity_color(_rarity))
	for bi in range(4):
		var bx := rx - 13.0 - float(bi) * 4.0
		c.draw_rect(Rect2(bx, seam_y - 2.2, 2.0 if (bi % 2 == 0) else 1.0, 4.4), Color(1, 1, 1, 0.36), true)

	# Architectural Outer Frame per Rarity Tier (0px Sharp Graphic Realism — ZERO tab/stat overlap!)
	var sw := 2.4 if _rarity == "epic" else (2.0 if _rarity == "rare" else (1.5 if _rarity == "uncommon" else 1.2))
	c.draw_rect(Rect2(1.2, 1.2, w - 2.4, h - 2.4), trim, false, sw)
	if _rarity == "uncommon":
		c.draw_line(Vector2(4.0, 28.0 if showcase_mode else 24.0), Vector2(4.0, seam_y - 4.0), _accent * Color(1, 1, 1, 0.72), 1.8)
	elif _rarity == "rare":
		c.draw_rect(Rect2(4.0, 4.0, w - 8.0, h - 8.0), Color("#FFE299", 0.38), false, 1.0)
		c.draw_rect(Rect2(w * 0.36, seam_y - 1.0, w * 0.42, 2.0), Color("#FFE299", 0.68), true)
	elif _rarity == "epic":
		var gold := Color("#E8D9B5")
		var conduit := ThemePalette.SIGNAL_CYAN if is_foil else ThemePalette.RARITY_COLORS["epic"]
		var rail_top := 32.0 if showcase_mode else 24.0
		var rail_bot := seam_y - 5.0
		c.draw_line(Vector2(4.0, rail_top), Vector2(4.0, rail_bot), conduit, 2.2)
		c.draw_line(Vector2(w - 4.0, rail_top), Vector2(w - 4.0, rail_bot), conduit, 2.2)
		c.draw_rect(Rect2(4.0, 4.0, w - 8.0, h - 8.0), gold * Color(1, 1, 1, 0.38), false, 1.0)
		c.draw_rect(Rect2(w * 0.36, seam_y - 1.0, w * 0.44, 2.0), conduit * Color(1, 1, 1, 0.8), true)


func _draw_floating_plates() -> void:
	var c := _floating_hud
	var w := card_size.x
	var h := card_size.y
	var trim := _rarity_border_color()
	var font_d: Font = ThemePalette.font_poster if ThemePalette.font_poster != null else ThemeDB.fallback_font
	var font_m: Font = ThemePalette.font_mono_bold if ThemePalette.font_mono_bold != null else ThemeDB.fallback_font

	# Floating Top-Left Stark Inverse Deck-Point Index Tab (with subtle drop shadow for depth!)
	var tab_w := 34.0 if showcase_mode else 26.0
	var tab_h := 24.0 if showcase_mode else 19.0
	var tab_sh := PackedVector2Array([
		Vector2(8, 9), Vector2(8 + tab_w, 9), Vector2(8 + tab_w - 6, 9 + tab_h), Vector2(8, 9 + tab_h)
	])
	c.draw_colored_polygon(tab_sh, Color(0, 0, 0, 0.52))
	var tab_poly := PackedVector2Array([
		Vector2(6, 6), Vector2(6 + tab_w, 6), Vector2(6 + tab_w - 6, 6 + tab_h), Vector2(6, 6 + tab_h)
	])
	c.draw_colored_polygon(tab_poly, _accent)
	var pts_txt := "HQ" if str(card_data.get("card_type", "")) == "hq" else "%02d" % int(card_data.get("deck_points", 0))
	c.draw_string(font_d, Vector2(8, 6 + tab_h - (5 if showcase_mode else 4)), pts_txt, HORIZONTAL_ALIGNMENT_LEFT, int(tab_w - 6), 16 if showcase_mode else 12, ThemePalette.BG_CARBON)

	# Floating Top-Right Color-Coded Resource Cost Pips
	var cost: Dictionary = card_data.get("cost", {})
	var pip_s := 18.0 if showcase_mode else 15.0
	var rx2 := w - 8.0 - pip_s
	var ry2 := 7.0
	for rk in ["resin", "juice", "alloy", "manpower"]:
		var amt := int(cost.get(rk, 0))
		if amt <= 0:
			continue
		var rcol: Color = ThemePalette.RESOURCE_COLORS[rk]
		c.draw_rect(Rect2(rx2 + 2, ry2 + 3, pip_s, pip_s), Color(0, 0, 0, 0.55), true)
		var prect := Rect2(rx2, ry2, pip_s, pip_s)
		c.draw_rect(prect, Color(0.03, 0.04, 0.05, 0.92), true)
		c.draw_rect(prect, rcol, false, 1.5)
		c.draw_rect(Rect2(rx2, ry2, pip_s, 2.5), rcol, true)
		c.draw_string(font_m, Vector2(rx2, ry2 + pip_s - 3.5), str(amt), HORIZONTAL_ALIGNMENT_CENTER, int(pip_s), 11 if showcase_mode else 9, Color.WHITE)
		rx2 -= (pip_s + 3.0)

	# Floating Bottom Geometric Stat Blocks (ATK / DEF / HP)
	var ctype := str(card_data.get("card_type", "unit"))
	var bh := 30.0 if showcase_mode else 23.0
	var by := h - bh - 9.0
	if ctype in ["unit", "hero", "facility", "hq"]:
		var bw := 42.0 if showcase_mode else 31.0
		var bfsz := 17 if showcase_mode else 13
		var lfsz := 8 if showcase_mode else 6
		_draw_stat_block(c, Rect2(11, by, bw, bh), ThemePalette.SIGNAL_RED, "ATK", str(int(card_data.get("attack", 0))), font_d, font_m, bfsz, lfsz)
		_draw_stat_block(c, Rect2(w - bw - 11, by, bw, bh), ThemePalette.SIGNAL_VOLT, "HP", str(int(card_data.get("hp", 0))), font_d, font_m, bfsz, lfsz)
		_draw_stat_block(c, Rect2(w - bw * 2.0 - 15, by, bw, bh), ThemePalette.SIGNAL_CYAN, "DEF", str(int(card_data.get("defense", 0))), font_d, font_m, bfsz, lfsz)

		var mid_x := 11.0 + bw + 4.0
		var mid_w := (w - bw * 2.0 - 15.0) - mid_x - 3.0
		var mid_txt := "M%d R%d" % [int(card_data.get("move", 0)), int(card_data.get("range", 1))]
		if showcase_mode and int(card_data.get("stealth", 0)) > 0:
			mid_txt += " S%d" % int(card_data["stealth"])
		if mid_w >= 26.0:
			c.draw_string(font_m, Vector2(mid_x, by + bh * 0.65), mid_txt, HORIZONTAL_ALIGNMENT_CENTER, int(mid_w), 10 if showcase_mode else 8, ThemePalette.TEXT_MUTED)
	else:
		var bar_r := Rect2(10, by + 2, w - 20, bh - 2)
		c.draw_rect(bar_r, Color(0.05, 0.07, 0.09, 0.95), true)
		c.draw_rect(bar_r, trim, false, 1.0)
		var ap_txt := "%d AP  //  %s" % [int(card_data.get("ap_cost", 0)), ctype.to_upper()]
		c.draw_string(font_m, Vector2(bar_r.position.x, bar_r.position.y + bar_r.size.y * 0.72), ap_txt, HORIZONTAL_ALIGNMENT_CENTER, int(bar_r.size.x), 11 if showcase_mode else 9, trim)


func _draw_stat_block(c: Control, rect: Rect2, accent: Color, tag: String, val: String, font_d: Font, font_m: Font, val_sz: int, tag_sz: int) -> void:
	c.draw_rect(Rect2(rect.position.x + 2, rect.position.y + 3, rect.size.x, rect.size.y), Color(0, 0, 0, 0.55), true)
	c.draw_rect(rect, Color(0.04, 0.055, 0.07, 0.95), true)
	c.draw_rect(Rect2(rect.position.x, rect.position.y, rect.size.x, 2.2), accent, true)
	c.draw_rect(rect, accent * Color(1, 1, 1, 0.58), false, 1.0)
	c.draw_string(font_m, Vector2(rect.position.x + 3, rect.position.y + tag_sz + 4.5), tag, HORIZONTAL_ALIGNMENT_LEFT, int(rect.size.x - 6), tag_sz, accent)
	c.draw_string(font_d, Vector2(rect.position.x, rect.position.y + rect.size.y - 3.5), val, HORIZONTAL_ALIGNMENT_RIGHT, int(rect.size.x - 4), val_sz, ThemePalette.BONE_WHITE)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		_forced_pose = false
		var local_p: Vector2 = event.position - stage_padding
		var u := clampf(local_p.x / maxf(1.0, card_size.x), 0.0, 1.0)
		var v := clampf(local_p.y / maxf(1.0, card_size.y), 0.0, 1.0)
		_target_ptr = Vector2(u, v)
		_target_tilt = Vector2(u * 2.0 - 1.0, v * 2.0 - 1.0)
		_target_lift = 1.0
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT:
			if not (face_down and pack_reveal_mode):
				NoirAudio.play_sfx("click")
			card_clicked.emit(card_data, card_index)
		elif event.button_index == MOUSE_BUTTON_RIGHT and not face_down:
			NoirAudio.play_sfx("click")
			card_inspect_requested.emit(card_data, is_foil)


func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_ENTER:
		_hovered = true
		_forced_pose = false
		_target_lift = 1.0
		if face_down and pack_reveal_mode and not _flipping:
			if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
				card_clicked.emit(card_data, card_index)
			elif not _hover_tell_played:
				_hover_tell_played = true
				var tell := get_masked_tell_tier()
				if tell >= 3:
					NoirAudio.play_sfx("hover_epic", randf_range(0.96, 1.05), -1.0)
				elif tell == 2:
					NoirAudio.play_sfx("hover_rare", randf_range(0.96, 1.05), -2.0)
				elif tell == 1:
					NoirAudio.play_sfx("hover_uncommon", randf_range(0.96, 1.05), -4.0)
		card_hovered.emit(card_data)
	elif what == NOTIFICATION_MOUSE_EXIT:
		_hovered = false
		_hover_tell_played = false
		if not _forced_pose:
			if view_mode == ViewMode.EXPLODED_3D:
				_target_tilt = Vector2(0.68, -0.28)
				_target_ptr = Vector2(0.76, 0.36)
				_target_lift = 1.0
			else:
				_target_tilt = Vector2.ZERO
				_target_ptr = Vector2(0.5, 0.5)
				_target_lift = 0.0
