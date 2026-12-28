class_name CardWidget
extends Control

## Compact face-up card for the deck builder and the match hand.
## Pack openings and full-size inspection use ParallaxCardStage.

signal card_clicked(card_data: Dictionary, index: int)
signal card_inspect_requested(card_data: Dictionary, is_foil: bool)

const TOUCH_HOLD_MS := 450
const TOUCH_SLOP := 14.0

var card_data: Dictionary = {}
var card_index: int = -1
var selected: bool = false
var badge_text: String = ""
var is_foil: bool = false
var in_hand_tray: bool = false
var compact_hand := false:
	set(value):
		if compact_hand != value:
			compact_hand = value
			if is_node_ready():
				_rebuild_ui()
var base_tray_y: float = 0.0
var tray_rest_scale := Vector2.ONE
var base_z_idx: int = 0
var play_state: String = "" # "", "ready", "combat", "combat_counter_ready", "combat_play_ready", "combat_wait_enemy", "combat_locked"
var combat_badge_text: String = ""
var play_hint := ""
var missing_res: Dictionary = {}

var _accent: Color = Color("#F2B84B")
var _rarity: String = "common"
var _art_holo_mat: ShaderMaterial = null
var _art_fg_holo_mat: ShaderMaterial = null
var _art_bg_rect: TextureRect = null
var _art_fg_shadow_rect: TextureRect = null
var _art_fg_rect: TextureRect = null
var _art_overscan: Vector2 = Vector2(10.0, 10.0)
var _frame_holo_mat: ShaderMaterial = null
var _target_tilt: Vector2 = Vector2.ZERO
var _cur_tilt: Vector2 = Vector2.ZERO
var _vel_tilt: Vector2 = Vector2.ZERO
var _target_ptr: Vector2 = Vector2(0.5, 0.5)
var _cur_ptr: Vector2 = Vector2(0.5, 0.5)
var _hovered: bool = false
var _hover_boost: float = 0.0
var _hover_tw: Tween = null
var _frame_overlay: Control = null
var _shade: ColorRect
var _time_seed: float = 0.0
var _touch_started := -1
var _touch_origin := Vector2.ZERO


func setup(data: Dictionary, idx: int, is_selected: bool, extra_badge: String, foil: bool) -> void:
	card_data = data
	card_index = idx
	selected = is_selected
	badge_text = extra_badge
	_accent = ThemePalette.faction_color(str(data.get("faction", "neutral")))
	_rarity = str(data.get("rarity", "common"))
	_time_seed = float(abs(str(data.get("id", "jm")).hash() % 1000)) * 0.037
	is_foil = foil
	_rebuild_ui()


func _ready() -> void:
	# Godot automatically enables _process as the widget enters the tree.
	set_process(_art_holo_mat != null or _frame_holo_mat != null)


func _process(delta: float) -> void:
	if _art_holo_mat == null and _frame_holo_mat == null:
		return
	var dt := minf(delta, 0.033)
	# Damped spring tilt physics matching 3D showcase inertia on compact Deck Builder & Hand cards
	var acc := (_target_tilt - _cur_tilt) * 150.0 - _vel_tilt * 15.0
	_vel_tilt += acc * dt
	_cur_tilt += _vel_tilt * dt
	_cur_ptr = _cur_ptr.lerp(_target_ptr, minf(1.0, dt * 12.0))
	var target_hb := 1.0 if _hovered else 0.0
	_hover_boost = lerpf(_hover_boost, target_hb, minf(1.0, dt * 9.0))
	if _art_holo_mat != null:
		_art_holo_mat.set_shader_parameter("tilt", _cur_tilt)
		_art_holo_mat.set_shader_parameter("pointer", _cur_ptr)
		_art_holo_mat.set_shader_parameter("hover_boost", _hover_boost)
	if _art_fg_holo_mat != null:
		_art_fg_holo_mat.set_shader_parameter("tilt", _cur_tilt)
		_art_fg_holo_mat.set_shader_parameter("pointer", _cur_ptr)
		_art_fg_holo_mat.set_shader_parameter("hover_boost", _hover_boost)
	if _art_bg_rect != null:
		var base_p := -_art_overscan
		var p_amt := 4.8
		_art_bg_rect.position = base_p - _cur_tilt * p_amt
		if _art_fg_rect != null:
			_art_fg_rect.position = base_p + _cur_tilt * (p_amt * 1.1)
		if _art_fg_shadow_rect != null:
			_art_fg_shadow_rect.position = base_p - _cur_tilt * (p_amt * 0.25) + Vector2(1.5, 2.5)
	if _frame_holo_mat != null:
		_frame_holo_mat.set_shader_parameter("tilt", _cur_tilt)
		_frame_holo_mat.set_shader_parameter("hover_boost", _hover_boost)


func is_combat_ready() -> bool:
	return in_hand_tray and play_state in ["combat_counter_ready", "combat_play_ready"]


func is_combat_dimmed() -> bool:
	return in_hand_tray and play_state in ["combat_locked", "combat_wait_enemy"]


## Keep the same hit area and art when initiative changes. Rebuild a foil's
## layers only when crossing the boundary between animated and static art.
func update_hand_state(is_selected: bool, state: String, badge: String, missing: Dictionary, hint := "") -> bool:
	if play_hint != hint:
		play_hint = hint
		tooltip_text = hint
	if selected == is_selected and play_state == state and combat_badge_text == badge and missing_res == missing:
		return false
	var was_dimmed := is_combat_dimmed()
	selected = is_selected
	play_state = state
	combat_badge_text = badge
	missing_res = missing
	_touch_started = -1
	if _hover_tw != null and _hover_tw.is_valid():
		_hover_tw.kill()
	_hovered = false
	_target_tilt = Vector2.ZERO
	_target_ptr = Vector2(0.5, 0.5)
	if was_dimmed != is_combat_dimmed() and _foil_shader_tier() > 0.01:
		_rebuild_ui()
		set_process(_art_holo_mat != null or _frame_holo_mat != null)
	else:
		_sync_hand_state()
		_frame_overlay.queue_redraw()
	return true


func _sync_hand_state() -> void:
	_shade.visible = is_combat_dimmed()
	if _frame_holo_mat != null:
		_frame_holo_mat.set_shader_parameter("accent_color", _rarity_border_color())
	focus_mode = Control.FOCUS_ALL if is_combat_ready() else Control.FOCUS_NONE
	accessibility_name = ("Play " if is_combat_ready() else "") + str(card_data.get("name", "card"))
	tooltip_text = play_hint


func _foil_shader_tier() -> float:
	if is_foil:
		if _rarity == "epic":
			return 2.0
		if _rarity == "rare":
			return 1.3
		return 0.8
	if _rarity == "epic":
		return 0.48
	if _rarity == "rare":
		return 0.25
	return 0.0


func _rebuild_ui() -> void:
	# queue_free runs at the end of the frame. Detach old drawing layers
	# before a second priority update can assign a new overlay.
	for ch in get_children():
		remove_child(ch)
		ch.queue_free()
	_art_holo_mat = null
	_art_fg_holo_mat = null
	_art_bg_rect = null
	_art_fg_shadow_rect = null
	_art_fg_rect = null
	_frame_holo_mat = null
	_frame_overlay = null

	custom_minimum_size = Vector2(142, 184 if in_hand_tray else 190)
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true

	var w := custom_minimum_size.x
	var h := custom_minimum_size.y

	# 1. Matte Carbon Base
	var base_bg := ColorRect.new()
	base_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	base_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	base_bg.color = Color("#08070E") if _rarity == "epic" else (Color("#0E0C08") if _rarity == "rare" else ThemePalette.BG_CARBON)
	add_child(base_bg)

	# 2. Full-Bleed painted sci-fi Artwork Canvas (Top 67% of Card!)
	var art_rect := Control.new()
	art_rect.set_anchors_preset(Control.PRESET_TOP_WIDE)
	art_rect.offset_left = 3
	art_rect.offset_right = -3
	art_rect.offset_top = 3
	art_rect.offset_bottom = h * 0.67
	art_rect.clip_contents = true
	art_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(art_rect)

	var cid := str(card_data.get("id", ""))
	# Reserve animated layers for live cards. Inspection still uses the
	# original finish, even when the card is unavailable in this window.
	var dimmed := is_combat_dimmed()
	var show_foil := is_foil and not dimmed
	var images := CardDB.get_foil_images(cid) if show_foil else {}
	var art_tex: Texture2D = images.get("base") if show_foil else CardDB.get_card_art(cid)
	if show_foil and art_tex != null:
		var depth_tex: Texture2D = images.depth
		var fg_tex: Texture2D = images.cutout
		_art_overscan = Vector2(9.0, 9.0)
		var win_sz := Vector2(w - 6.0, h * 0.67 - 3.0)
		var ov_sz := win_sz + _art_overscan * 2.0
		var holo_sh: Shader = load("res://shaders/iridescent_foil.gdshader")

		_art_bg_rect = TextureRect.new()
		_art_bg_rect.position = -_art_overscan
		_art_bg_rect.size = ov_sz
		_art_bg_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_art_bg_rect.texture = art_tex
		_art_bg_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_art_bg_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		_art_holo_mat = ShaderMaterial.new()
		_art_holo_mat.shader = holo_sh
		_art_holo_mat.set_shader_parameter("render_mode_id", 1)
		_art_holo_mat.set_shader_parameter("holo_style", 2)
		if depth_tex != null:
			_art_holo_mat.set_shader_parameter("depth_tex", depth_tex)
		_art_holo_mat.set_shader_parameter("has_depth", 1.0 if depth_tex != null else 0.0)
		_art_holo_mat.set_shader_parameter("foil_intensity", 1.05)
		_art_holo_mat.set_shader_parameter("accent_color", _accent)
		_art_holo_mat.set_shader_parameter("time_offset", _time_seed)
		_art_bg_rect.material = _art_holo_mat
		art_rect.add_child(_art_bg_rect)

		if fg_tex != null:
			_art_fg_shadow_rect = TextureRect.new()
			_art_fg_shadow_rect.position = -_art_overscan + Vector2(1.5, 2.5)
			_art_fg_shadow_rect.size = ov_sz
			_art_fg_shadow_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_art_fg_shadow_rect.texture = fg_tex
			_art_fg_shadow_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			_art_fg_shadow_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
			_art_fg_shadow_rect.modulate = Color(0.01, 0.02, 0.04, 0.28)
			art_rect.add_child(_art_fg_shadow_rect)

			_art_fg_rect = TextureRect.new()
			_art_fg_rect.position = -_art_overscan
			_art_fg_rect.size = ov_sz
			_art_fg_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_art_fg_rect.texture = fg_tex
			_art_fg_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			_art_fg_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
			_art_fg_holo_mat = ShaderMaterial.new()
			_art_fg_holo_mat.shader = holo_sh
			_art_fg_holo_mat.set_shader_parameter("render_mode_id", 2)
			_art_fg_holo_mat.set_shader_parameter("holo_style", 2)
			if depth_tex != null:
				_art_fg_holo_mat.set_shader_parameter("depth_tex", depth_tex)
			_art_fg_holo_mat.set_shader_parameter("has_depth", 1.0 if depth_tex != null else 0.0)
			_art_fg_holo_mat.set_shader_parameter("foil_intensity", 1.02)
			_art_fg_holo_mat.set_shader_parameter("accent_color", _accent)
			_art_fg_holo_mat.set_shader_parameter("time_offset", _time_seed)
			_art_fg_rect.material = _art_fg_holo_mat
			art_rect.add_child(_art_fg_rect)
	elif art_tex != null:
		var tr := TextureRect.new()
		tr.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tr.texture = art_tex
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		art_rect.add_child(tr)
	else:
		var fallback := ColorRect.new()
		fallback.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		fallback.color = _accent.darkened(0.75)
		fallback.mouse_filter = Control.MOUSE_FILTER_IGNORE
		art_rect.add_child(fallback)

	var foil_tier := 0.0 if dimmed else _foil_shader_tier()

	# 3. Architectural Frame, Vignette, Serial Index, Cost Pips & Stat Blocks
	_frame_overlay = Control.new()
	_frame_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_frame_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_frame_overlay.draw.connect(_draw_card_graphics)
	add_child(_frame_overlay)

	# 4. Crisp Editorial Nameplate (Left-Aligned Tactical Graphic-Realism Typography!)
	var name_y := h * (0.475 if compact_hand else 0.535)
	var name_lbl := Label.new()
	name_lbl.position = Vector2(9, name_y)
	name_lbl.size = Vector2(w - 18, 17)
	name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	name_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	name_lbl.text = CardText.title(card_data, is_foil)
	if compact_hand:
		# Name, costs and stats stay readable in the small tray. Hold to
		# inspect the complete rules, which would be only a few pixels tall.
		name_lbl.size.y = 44
		name_lbl.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
		CardText.fit_hand_title(name_lbl, ThemePalette.font_card_title)
	else:
		CardText.fit_line(name_lbl, ThemePalette.font_card_title, 12, 10)
	name_lbl.add_theme_color_override("font_color", Color("#FFF6DA") if (is_foil or _rarity == "epic") else ThemePalette.BONE_WHITE)
	name_lbl.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.95))
	name_lbl.add_theme_constant_override("shadow_offset_x", 0)
	name_lbl.add_theme_constant_override("shadow_offset_y", 2)
	add_child(name_lbl)

	# Technical Sub-Header Strip (DINish Expanded wide stance!)
	var sub_lbl := Label.new()
	sub_lbl.position = Vector2(9, name_y + (45 if compact_hand else 15))
	sub_lbl.size = Vector2(w - 18, 12)
	sub_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	sub_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	sub_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sub_lbl.text = CardText.subheader(card_data)
	CardText.fit_line(sub_lbl, ThemePalette.font_expanded, 11 if compact_hand else 7, 6)
	sub_lbl.add_theme_color_override("font_color", _accent.lightened(0.15))
	add_child(sub_lbl)

	# Lower Rules & Abilities Plate (strictly bounded above bottom stat blocks — zero overlap!)
	var bh_est := 22.0
	var rules_top := name_y + 27
	var rules_h := (h - bh_est - 10.0) - rules_top
	var rules_vb := VBoxContainer.new()
	rules_vb.visible = not compact_hand
	rules_vb.position = Vector2(9, rules_top)
	rules_vb.size = Vector2(w - 18, maxf(14.0, rules_h))
	rules_vb.clip_contents = true
	rules_vb.alignment = BoxContainer.ALIGNMENT_CENTER
	rules_vb.add_theme_constant_override("separation", 2)
	rules_vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(rules_vb)

	var rules_lbl := Label.new()
	rules_lbl.text = CardText.body(card_data)
	rules_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	rules_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rules_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rules_lbl.add_theme_font_override("font", ThemePalette.font_grotesk_bold)
	rules_lbl.add_theme_font_size_override("font_size", 9 if rules_lbl.text.length() < 43 else 8)
	rules_lbl.add_theme_constant_override("line_spacing", -2)
	rules_lbl.add_theme_color_override("font_color", ThemePalette.BONE_WHITE)
	rules_vb.add_child(rules_lbl)

	# Stark Inverse Status Badge (NEW / HOLO / IN-DECK COUNT)
	if badge_text != "":
		var b_col := ThemePalette.SIGNAL_VOLT if is_foil else ThemePalette.BONE_WHITE
		var b_bg := PanelContainer.new()
		b_bg.position = Vector2(7, 24)
		b_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var b_sb := StyleBoxFlat.new()
		b_sb.bg_color = b_col if is_foil else Color(0.03, 0.04, 0.05, 0.90)
		b_sb.border_color = b_col
		b_sb.set_border_width_all(1)
		b_sb.content_margin_left = 4
		b_sb.content_margin_right = 4
		b_sb.content_margin_top = 1
		b_sb.content_margin_bottom = 1
		b_bg.add_theme_stylebox_override("panel", b_sb)
		add_child(b_bg)

		var b_lbl := Label.new()
		b_lbl.text = badge_text
		b_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b_lbl.add_theme_font_override("font", ThemePalette.font_mono)
		b_lbl.add_theme_font_size_override("font_size", 8)
		b_lbl.add_theme_color_override("font_color", ThemePalette.BG_CARBON if is_foil else ThemePalette.SIGNAL_VOLT)
		b_bg.add_child(b_lbl)

	# 5. Outer Metallic / Holographic Frame Rim Shader Pass
	if foil_tier > 0.01:
		var frame_holo := ColorRect.new()
		frame_holo.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		frame_holo.mouse_filter = Control.MOUSE_FILTER_IGNORE
		frame_holo.color = Color(1, 1, 1, 1)
		_frame_holo_mat = ShaderMaterial.new()
		_frame_holo_mat.shader = load("res://shaders/holo_foil.gdshader")
		_frame_holo_mat.set_shader_parameter("foil_tier", foil_tier)
		_frame_holo_mat.set_shader_parameter("accent_color", _rarity_border_color())
		_frame_holo_mat.set_shader_parameter("is_frame_pass", 1.0)
		frame_holo.material = _frame_holo_mat
		add_child(frame_holo)

	# Cover text and trim as well as art, leaving inspection available.
	if in_hand_tray:
		_shade = ColorRect.new()
		_shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_shade.color = Color(0.01, 0.02, 0.03, 0.60)
		add_child(_shade)
		_sync_hand_state()


func _rarity_border_color() -> Color:
	if selected:
		return ThemePalette.SIGNAL_VOLT
	if in_hand_tray:
		if play_state == "combat_counter_ready":
			return ThemePalette.SIGNAL_RED
		if play_state == "combat_play_ready":
			return ThemePalette.SIGNAL_VOLT
		if play_state == "combat_locked":
			return ThemePalette.LINE_CRISP
	return ThemePalette.card_border(_rarity, _accent)


func _draw_card_graphics() -> void:
	var c := _frame_overlay
	var w := c.size.x
	var h := c.size.y
	if w < 20.0 or h < 20.0:
		return

	var trim := _rarity_border_color()
	var dark_plate := Color("#07060C") if _rarity == "epic" else (Color("#0B0A07") if _rarity == "rare" else Color("#070A0D"))
	var font_d: Font = ThemePalette.font_poster if ThemePalette.font_poster != null else ThemeDB.fallback_font
	var font_m: Font = ThemePalette.font_mono_bold if ThemePalette.font_mono_bold != null else ThemeDB.fallback_font

	# 1. Clean Smoked Carbon Gradient Fade blending Full-Bleed Art into Lower Plate
	var fade_top := h * (0.34 if compact_hand else 0.42)
	var fade_bot := h * (0.57 if compact_hand else 0.67)
	for i in range(12):
		var t0 := float(i) / 12.0
		var t1 := float(i + 1) / 12.0
		var y0 := lerpf(fade_top, fade_bot, t0)
		var y1 := lerpf(fade_top, fade_bot, t1)
		c.draw_rect(Rect2(3, y0, w - 6, y1 - y0 + 1.0), Color(dark_plate.r, dark_plate.g, dark_plate.b, t1 * t1 * 0.97), true)
	c.draw_rect(Rect2(3, fade_bot, w - 6, h - fade_bot - 3), dark_plate, true)

	# 2. Asymmetric Asymmetric Tactical Seam Bar & Rarity Signal Diamond
	var seam_y := h * (0.46 if compact_hand else 0.53)
	c.draw_line(Vector2(3, seam_y), Vector2(w - 3, seam_y), ThemePalette.LINE_CRISP, 1.0)
	c.draw_rect(Rect2(3, seam_y - 1.5, w * 0.34, 3.0), _accent, true)
	# Rarity signal diamond + 4-bar micro-glyph on right side of seam
	var rx := w - 14.0
	var rsz := 3.4
	var rdia := PackedVector2Array([Vector2(rx, seam_y - rsz), Vector2(rx + rsz, seam_y), Vector2(rx, seam_y + rsz), Vector2(rx - rsz, seam_y)])
	c.draw_colored_polygon(rdia, ThemePalette.rarity_color(_rarity))
	for bi in range(4):
		var bx := rx - 12.0 - float(bi) * 3.5
		c.draw_rect(Rect2(bx, seam_y - 2.0, 1.8 if (bi % 2 == 0) else 1.0, 4.0), Color(1, 1, 1, 0.35), true)

	# 3. Architectural Outer Frame per Rarity Tier (0px Sharp Graphic Realism — ZERO tab/stat overlap!)
	var is_combat_hot := is_combat_ready()
	var sw := 3.0 if is_combat_hot else (2.4 if (selected or _rarity == "epic") else (2.0 if _rarity == "rare" else (1.5 if _rarity == "uncommon" else 1.1)))
	c.draw_rect(Rect2(1.2, 1.2, w - 2.4, h - 2.4), trim, false, sw)
	if selected or is_combat_hot:
		var inner := Color.WHITE if has_focus() else trim * Color(1, 1, 1, 0.65)
		c.draw_rect(Rect2(3.8, 3.8, w - 7.6, h - 7.6), inner, false, 1.2)
	if _rarity == "uncommon":
		# Spec-Ops vertical signal rail strictly spanning art window height
		c.draw_line(Vector2(4.0, 26.0), Vector2(4.0, seam_y - 4.0), _accent * Color(1, 1, 1, 0.72), 1.8)
	elif _rarity == "rare":
		# Gilded Brass Industrial Masterwork: recessed hairline + gold seam bar (never cuts corners!)
		c.draw_rect(Rect2(4.0, 4.0, w - 8.0, h - 8.0), Color("#FFE299", 0.36), false, 1.0)
		c.draw_rect(Rect2(w * 0.36, seam_y - 1.0, w * 0.42, 2.0), Color("#FFE299", 0.65), true)
	elif _rarity == "epic":
		# Apex Prismatic Collectors Frame: side energy conduits strictly within art window + inner gold hairline
		var gold := Color("#E8D9B5")
		var conduit := ThemePalette.SIGNAL_CYAN if is_foil else ThemePalette.RARITY_COLORS["epic"]
		var rail_top := 24.0
		var rail_bot := seam_y - 5.0
		c.draw_line(Vector2(4.0, rail_top), Vector2(4.0, rail_bot), conduit, 2.2)
		c.draw_line(Vector2(w - 4.0, rail_top), Vector2(w - 4.0, rail_bot), conduit, 2.2)
		c.draw_rect(Rect2(4.0, 4.0, w - 8.0, h - 8.0), gold * Color(1, 1, 1, 0.38), false, 1.0)
		c.draw_rect(Rect2(w * 0.36, seam_y - 1.0, w * 0.44, 2.0), conduit * Color(1, 1, 1, 0.8), true)

	# 4. Top-Left Stark Inverse Deck-Point Index Tab (cleanly inset inside border!)
	var tab_w := 24.0
	var tab_h := 17.0
	var tab_poly := PackedVector2Array([
		Vector2(4, 4), Vector2(4 + tab_w, 4), Vector2(4 + tab_w - 5, 4 + tab_h), Vector2(4, 4 + tab_h)
	])
	c.draw_colored_polygon(tab_poly, _accent)
	var pts_txt := "HQ" if str(card_data.get("card_type", "")) == "hq" else "%02d" % int(card_data.get("deck_points", 0))
	var pfsz := 11
	c.draw_string(font_d, Vector2(6, 4 + tab_h - (3.5)), pts_txt, HORIZONTAL_ALIGNMENT_LEFT, int(tab_w - 6), pfsz, ThemePalette.BG_CARBON)

	# 5. Top-Right Color-Coded Resource Cost Pips (cleanly inset inside border; missing resources flash Vermilion!)
	var cost: Dictionary = card_data.get("cost", {})
	var pip_s := 21.0 if compact_hand else 15.0
	var rx2 := w - 6.0 - pip_s
	var ry2 := 6.0
	for rk in ["resin", "juice", "alloy", "manpower"]:
		var amt := int(cost.get(rk, 0))
		if amt <= 0:
			continue
		var is_short: bool = bool(missing_res.get(rk, false))
		var rcol: Color = ThemePalette.SIGNAL_RED if is_short else ThemePalette.RESOURCE_COLORS[rk]
		var prect := Rect2(rx2, ry2, pip_s, pip_s)
		c.draw_rect(prect, Color(0.16, 0.03, 0.04, 0.96) if is_short else Color(0.03, 0.04, 0.05, 0.92), true)
		c.draw_rect(prect, rcol, false, 1.6 if is_short else 1.4)
		c.draw_rect(Rect2(rx2, ry2, pip_s, 2.5), rcol, true)
		c.draw_string(font_m, Vector2(rx2, ry2 + pip_s - 3.2), str(amt), HORIZONTAL_ALIGNMENT_CENTER, int(pip_s), 15 if compact_hand else 10, Color("#FF9E96") if is_short else Color.WHITE)
		rx2 -= (pip_s + 2.5)

	# 5b. Live Hand Playability Top-Edge Hardware Signifier (STRICTLY in MatchView hand tray — never DeckBuilder!)
	if compact_hand:
		# Give the badge its own row below the costs, including four-cost cards.
		var message := "ARMED" if selected else combat_badge_text
		if not message.is_empty():
			var ink := ThemePalette.SIGNAL_VOLT if selected or is_combat_ready() else ThemePalette.TEXT_MUTED
			if play_state == "combat_counter_ready":
				ink = ThemePalette.SIGNAL_RED
			c.draw_rect(Rect2(5, 31, 88, 21), Color("#080B0F"), true)
			c.draw_string(font_m, Vector2(5, 47), message, HORIZONTAL_ALIGNMENT_CENTER, 88, 13, ink)
		elif play_state == "ready":
			c.draw_rect(Rect2(30, 2, 12, 4), ThemePalette.SIGNAL_VOLT, true)
	elif in_hand_tray:
		if selected:
			c.draw_rect(Rect2(30.0, 2.0, 38.0, 11.0), ThemePalette.SIGNAL_VOLT, true)
			c.draw_string(font_m, Vector2(30.0, 10.2), "ARMED", HORIZONTAL_ALIGNMENT_CENTER, 38, 7, ThemePalette.BG_CARBON)
		elif play_state == "combat_counter_ready":
			var btxt := combat_badge_text if combat_badge_text != "" else "⚡ COUNTER"
			c.draw_rect(Rect2(28.0, 3.0, 56.0, 12.0), ThemePalette.SIGNAL_RED, true)
			c.draw_string(font_m, Vector2(28.0, 11.8), btxt, HORIZONTAL_ALIGNMENT_CENTER, 56, 7, Color.WHITE)
		elif play_state == "combat_play_ready":
			var btxt2 := combat_badge_text if combat_badge_text != "" else "▶ PLAY"
			c.draw_rect(Rect2(28.0, 3.0, 46.0, 12.0), ThemePalette.SIGNAL_VOLT, true)
			c.draw_string(font_m, Vector2(28.0, 11.8), btxt2, HORIZONTAL_ALIGNMENT_CENTER, 46, 7, ThemePalette.BG_CARBON)
		elif play_state == "combat_wait_enemy":
			var btxt3 := combat_badge_text if combat_badge_text != "" else "STANDBY"
			c.draw_rect(Rect2(28.0, 3.0, 48.0, 11.0), Color(0.06, 0.05, 0.025, 0.94), true)
			c.draw_rect(Rect2(28.0, 3.0, 48.0, 11.0), ThemePalette.SIGNAL_AMBER * Color(1, 1, 1, 0.72), false, 1.0)
			c.draw_string(font_m, Vector2(28.0, 11.2), btxt3, HORIZONTAL_ALIGNMENT_CENTER, 48, 7, ThemePalette.SIGNAL_AMBER)
		elif play_state == "combat_locked":
			if combat_badge_text != "":
				c.draw_rect(Rect2(28.0, 3.0, 48.0, 11.0), Color(0.04, 0.05, 0.06, 0.92), true)
				c.draw_rect(Rect2(28.0, 3.0, 48.0, 11.0), ThemePalette.LINE_CRISP, false, 1.0)
				c.draw_string(font_m, Vector2(28.0, 11.2), combat_badge_text, HORIZONTAL_ALIGNMENT_CENTER, 48, 7, ThemePalette.TEXT_MUTED)
		elif play_state == "combat":
			var ctag := "COUNTER" if str(card_data.get("timing", "")) == "counter" else ("EVENT" if str(card_data.get("card_type", "")) == "event" else "COMBAT")
			var ccol := ThemePalette.SIGNAL_RED if ctag == "COUNTER" else (ThemePalette.SIGNAL_CYAN if ctag == "EVENT" else ThemePalette.SIGNAL_AMBER)
			c.draw_rect(Rect2(30.0, 2.0, 44.0, 11.0), ccol, true)
			c.draw_string(font_m, Vector2(30.0, 10.2), ctag, HORIZONTAL_ALIGNMENT_CENTER, 44, 7, ThemePalette.BG_CARBON)
		elif play_state == "ready":
			c.draw_rect(Rect2(30.0, 2.0, 32.0, 3.0), ThemePalette.SIGNAL_VOLT, true)

	# 6. Bottom Tactical Graphic-Realism Geometric 4-Cell Tabular Stat Matrix (ATK | DEF | HP | M/R)
	var ctype := str(card_data.get("card_type", "unit"))
	var bh := 23.0
	var by := h - bh - 5.5
	if ctype in ["unit", "hero", "facility", "hq"]:
		# Precision contiguous 4-cell Swiss footer: [ATK] [DEF] [HP] [M/R] — every stat visible even on compact cards!
		var pad_x := 6.0
		var gap := 2.0
		var mr_w := 24.0
		var inner_w := w - pad_x * 2.0 - mr_w - gap * 3.0
		var bw := floorf(inner_w / 3.0)
		var bfsz := 18 if compact_hand else 13
		var lfsz := 8 if compact_hand else 6
		var x0 := pad_x
		var x1 := x0 + bw + gap
		var x2 := x1 + bw + gap
		var x3 := x2 + bw + gap
		var actual_mr_w := (w - pad_x) - x3
		ThemePalette.draw_card_stat(c, Rect2(x0, by, bw, bh), ThemePalette.SIGNAL_RED, "ATK", str(int(card_data.get("attack", 0))), font_d, font_m, bfsz, lfsz)
		ThemePalette.draw_card_stat(c, Rect2(x1, by, bw, bh), ThemePalette.SIGNAL_CYAN, "DEF", str(int(card_data.get("defense", 0))), font_d, font_m, bfsz, lfsz)
		ThemePalette.draw_card_stat(c, Rect2(x2, by, bw, bh), ThemePalette.SIGNAL_VOLT, "HP", str(int(card_data.get("hp", 0))), font_d, font_m, bfsz, lfsz)
		# Stacked M / R micro-telemetry cell
		var mrect := Rect2(x3, by, actual_mr_w, bh)
		c.draw_rect(mrect, Color(0.035, 0.048, 0.062, 0.96), true)
		c.draw_rect(mrect, ThemePalette.LINE_CRISP, false, 1.0)
		c.draw_line(Vector2(x3 + 2.0, by + bh * 0.5), Vector2(x3 + actual_mr_w - 2.0, by + bh * 0.5), ThemePalette.LINE_FAINT, 1.0)
		var r_val := int(card_data.get("range", 1))
		var rng_str := ("%d-%d" % [MatchEngine.ARTILLERY_MIN_RANGE, r_val]) if MatchEngine.is_indirect_artillery_unit(card_data) else ("R%d" % r_val)
		c.draw_string(font_m, Vector2(x3, by + bh * 0.44), "M%d" % int(card_data.get("move", 0)), HORIZONTAL_ALIGNMENT_CENTER, int(actual_mr_w), 7, ThemePalette.BONE_WHITE)
		c.draw_string(font_m, Vector2(x3, by + bh - 2.5), rng_str, HORIZONTAL_ALIGNMENT_CENTER, int(actual_mr_w), 7, ThemePalette.SIGNAL_CYAN if r_val >= 3 else (ThemePalette.SIGNAL_AMBER if r_val == 2 else ThemePalette.TEXT_MUTED))
	else:
		# Tech / Tactic / Event Bottom Inverse Bar (vertically centered cleanly!)
		var bar_r := Rect2(6, by + 1, w - 12, bh - 1)
		var b_accent := ThemePalette.SIGNAL_CYAN if ctype == "event" else (ThemePalette.SIGNAL_AMBER if ctype == "tactic" else trim)
		if str(card_data.get("timing", "")) == "counter":
			b_accent = ThemePalette.SIGNAL_RED
		c.draw_rect(bar_r, Color(0.05, 0.07, 0.09, 0.95), true)
		c.draw_rect(Rect2(bar_r.position.x, bar_r.position.y, bar_r.size.x, 2.2), b_accent, true)
		c.draw_rect(bar_r, b_accent * Color(1, 1, 1, 0.65), false, 1.0)
		var timing_text := CardText.action_label(card_data)
		c.draw_string(font_m, Vector2(bar_r.position.x, bar_r.position.y + bar_r.size.y * 0.72), timing_text, HORIZONTAL_ALIGNMENT_CENTER, int(bar_r.size.x), 12 if compact_hand else 8, b_accent.lightened(0.15))


func _has_point(point: Vector2) -> bool:
	# The lifted card still owns the strip under its original bottom edge.
	# Otherwise hovering near the cost row repeatedly starts and cancels lift.
	var height := size.y
	if in_hand_tray and position.y < base_tray_y and scale.y > 0.0:
		height += (base_tray_y - position.y) / scale.y
	return Rect2(0, 0, size.x, height).has_point(point)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventKey and is_combat_ready() and event.is_action_pressed("ui_accept"):
		accept_event()
		card_clicked.emit(card_data, card_index)
	elif event is InputEventMouseMotion:
		if _touch_started >= 0 and event.global_position.distance_to(_touch_origin) > TOUCH_SLOP:
			_touch_started = -1
		if size.x > 1.0 and size.y > 1.0:
			var u := clampf(event.position.x / size.x, 0.0, 1.0)
			var v := clampf(event.position.y / size.y, 0.0, 1.0)
			_target_ptr = Vector2(u, v)
			_target_tilt = Vector2(u * 2.0 - 1.0, v * 2.0 - 1.0)
	elif event is InputEventMouseButton:
		var inspect: bool = event.button_index == MOUSE_BUTTON_RIGHT
		# A response can replace the card under the pointer before the second
		# press. Ignore it before touch emulation starts tracking a new tap.
		if event.button_index == MOUSE_BUTTON_LEFT and event.double_click and is_combat_ready():
			_touch_started = -1
			return
		if event.button_index == MOUSE_BUTTON_LEFT and event.device == InputEvent.DEVICE_ID_EMULATION:
			# Touch generates a mouse press before we know if this is a tap,
			# a long press for the dossier, or a drag to scroll the catalog.
			if event.pressed:
				_touch_started = Time.get_ticks_msec()
				_touch_origin = event.global_position
				return
			var started := _touch_started
			_touch_started = -1
			if started < 0 or event.canceled or event.global_position.distance_to(_touch_origin) > TOUCH_SLOP:
				return
			var duration := Time.get_ticks_msec() - started
			if OS.has_feature("web"):
				# The shell records hardware event times before a slow frame can
				# delay processing a release. Native builds use the engine clock.
				var elapsed = JavaScriptBridge.get_interface("window").jadeTouchDuration
				if elapsed != null and elapsed >= 0:
					duration = int(elapsed)
			inspect = duration >= TOUCH_HOLD_MS
		elif not event.pressed or (not inspect and event.button_index != MOUSE_BUTTON_LEFT):
			return
		NoirAudio.play_sfx("click")
		if inspect:
			card_inspect_requested.emit(card_data, is_foil)
		else:
			card_clicked.emit(card_data, card_index)


func _notification(what: int) -> void:
	if what == NOTIFICATION_FOCUS_ENTER or what == NOTIFICATION_FOCUS_EXIT:
		if _frame_overlay != null:
			_frame_overlay.queue_redraw()
	if is_combat_dimmed():
		return
	if what == NOTIFICATION_MOUSE_ENTER:
		_hovered = true
		if in_hand_tray and DisplayServer.get_name() != "headless":
			z_index = 40
			pivot_offset = Vector2(size.x * 0.5, size.y)
			if _hover_tw != null and _hover_tw.is_valid():
				_hover_tw.kill()
			_hover_tw = create_tween()
			_hover_tw.set_parallel(true)
			_hover_tw.tween_property(self, "position:y", base_tray_y - 24.0, 0.13).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			_hover_tw.tween_property(self, "scale", Vector2(1.08, 1.08), 0.13).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	elif what == NOTIFICATION_MOUSE_EXIT:
		_hovered = false
		_target_tilt = Vector2.ZERO
		_target_ptr = Vector2(0.5, 0.5)
		if in_hand_tray and DisplayServer.get_name() != "headless":
			z_index = base_z_idx
			if _hover_tw != null and _hover_tw.is_valid():
				_hover_tw.kill()
			_hover_tw = create_tween()
			_hover_tw.set_parallel(true)
			_hover_tw.tween_property(self, "position:y", base_tray_y, 0.14).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
			_hover_tw.tween_property(self, "scale", tray_rest_scale, 0.14).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
