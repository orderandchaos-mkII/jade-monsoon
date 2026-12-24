class_name CardWidget
extends Control

## Graphic-Realism Collectible 2:3 Collectible Card.
## Features:
## - Full-bleed gallery-grade artwork with surgical 1px framing & registration crop marks
## - Asymmetric Tactical Graphic-Realism index tab (Deck Pts + Serial Code) & color-coded resource gems
## - 4 distinct collector rarity frames (Field Issue, Spec-Ops, Gilded Brass Rare, Prismatic Apex Epic)
## - Crisp geometric stat blocks (ATK / DEF / HP) + interactive mouse-tilt holographic foil shader

signal card_clicked(card_data: Dictionary, index: int)
signal card_hovered(card_data: Dictionary)
signal card_inspect_requested(card_data: Dictionary, is_foil: bool)

var card_data: Dictionary = {}
var card_index: int = -1
var selected: bool = false
var badge_text: String = ""
var compact_mode: bool = false
var showcase_mode: bool = false
var is_foil: bool = false
var face_down: bool = false
var suppress_inner_holo: bool = false
var hover_lift: bool = false
var in_hand_tray: bool = false
var base_tray_y: float = 0.0
var base_z_idx: int = 0
var play_state: String = "" # "", "ready", "unaffordable", "combat", "combat_counter_ready", "combat_play_ready", "combat_wait_enemy", "combat_locked"
var combat_badge_text: String = ""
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
var _holo_style: int = 0
var _time_seed: float = 0.0


func setup(
	data: Dictionary,
	idx: int = -1,
	is_selected: bool = false,
	extra_badge: String = "",
	compact: bool = false,
	force_foil: Variant = null,
	showcase: bool = false,
	start_face_down: bool = false,
	no_inner_holo: bool = false
) -> void:
	card_data = data
	card_index = idx
	selected = is_selected
	badge_text = extra_badge
	compact_mode = compact
	showcase_mode = showcase
	face_down = start_face_down
	suppress_inner_holo = no_inner_holo
	_accent = ThemePalette.faction_color(str(data.get("faction", "neutral")))
	_rarity = str(data.get("rarity", "common"))
	_time_seed = float(abs(str(data.get("id", "jm")).hash() % 1000)) * 0.037
	if force_foil != null:
		is_foil = bool(force_foil)
	else:
		is_foil = bool(data.get("is_foil", false))
	_holo_style = CardDB.get_default_holo_style(card_data, is_foil)
	_rebuild_ui()


func flip_face_up() -> void:
	if not face_down:
		return
	if DisplayServer.get_name() == "headless":
		face_down = false
		_rebuild_ui()
		return
	pivot_offset = size * 0.5
	var tw := create_tween()
	tw.tween_property(self, "scale:x", 0.04, 0.14).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	tw.tween_callback(func():
		face_down = false
		_rebuild_ui()
		pivot_offset = size * 0.5
		scale.x = 0.04
	)
	tw.tween_property(self, "scale:x", 1.0, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func set_selected(val: bool) -> void:
	selected = val
	if _frame_overlay != null:
		_frame_overlay.queue_redraw()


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
	if _art_bg_rect != null and _art_fg_rect != null:
		var base_p := -_art_overscan
		var p_amt := 7.0 if showcase_mode else 4.8
		_art_bg_rect.position = base_p - _cur_tilt * p_amt
		_art_fg_rect.position = base_p + _cur_tilt * (p_amt * 1.1)
		if _art_fg_shadow_rect != null:
			_art_fg_shadow_rect.position = base_p - _cur_tilt * (p_amt * 0.25) + Vector2(1.5, 2.5)
	if _frame_holo_mat != null:
		_frame_holo_mat.set_shader_parameter("tilt", _cur_tilt)
		_frame_holo_mat.set_shader_parameter("hover_boost", _hover_boost)


func _foil_shader_tier() -> float:
	if face_down:
		return 0.5 if is_foil else 0.0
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
	for ch in get_children():
		ch.queue_free()
	_art_holo_mat = null
	_art_fg_holo_mat = null
	_art_bg_rect = null
	_art_fg_shadow_rect = null
	_art_fg_rect = null
	_frame_holo_mat = null
	_frame_overlay = null

	if showcase_mode:
		custom_minimum_size = Vector2(280, 420)
	elif compact_mode:
		custom_minimum_size = Vector2(142, 184 if in_hand_tray else 190)
	else:
		custom_minimum_size = Vector2(164, 246)

	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true

	if face_down:
		_build_card_back()
		return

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
	var art_tex: Texture2D = CardDB.get_card_art(cid)
	var bg_tex: Texture2D = CardDB.get_card_bg(cid)
	var fg_tex: Texture2D = CardDB.get_card_fg(cid)
	var depth_tex: Texture2D = CardDB.get_card_depth(cid)
	var use_layered_foil := is_foil and not suppress_inner_holo and (bg_tex != null and fg_tex != null)
	if use_layered_foil:
		_art_overscan = Vector2(14.0, 14.0) if showcase_mode else Vector2(9.0, 9.0)
		var win_sz := Vector2(w - 6.0, h * 0.67 - 3.0)
		var ov_sz := win_sz + _art_overscan * 2.0
		var holo_sh: Shader = load("res://shaders/iridescent_foil.gdshader")

		_art_bg_rect = TextureRect.new()
		_art_bg_rect.position = -_art_overscan
		_art_bg_rect.size = ov_sz
		_art_bg_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_art_bg_rect.texture = bg_tex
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
		if is_foil and not suppress_inner_holo:
			_art_holo_mat = ShaderMaterial.new()
			_art_holo_mat.shader = load("res://shaders/iridescent_foil.gdshader")
			_art_holo_mat.set_shader_parameter("render_mode_id", 0)
			_art_holo_mat.set_shader_parameter("holo_style", 2)
			_art_holo_mat.set_shader_parameter("has_depth", 0.0)
			_art_holo_mat.set_shader_parameter("depth_parallax", 0.0)
			_art_holo_mat.set_shader_parameter("foil_intensity", 1.05)
			_art_holo_mat.set_shader_parameter("accent_color", _accent)
			_art_holo_mat.set_shader_parameter("time_offset", _time_seed)
			tr.material = _art_holo_mat
		art_rect.add_child(tr)
	else:
		var fallback := ColorRect.new()
		fallback.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		fallback.color = _accent.darkened(0.75)
		fallback.mouse_filter = Control.MOUSE_FILTER_IGNORE
		art_rect.add_child(fallback)

	var foil_tier := _foil_shader_tier()

	# 3. Architectural Frame, Vignette, Serial Index, Cost Pips & Stat Blocks
	_frame_overlay = Control.new()
	_frame_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_frame_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_frame_overlay.draw.connect(_draw_card_graphics)
	add_child(_frame_overlay)

	# 4. Crisp Editorial Nameplate (Left-Aligned Tactical Graphic-Realism Typography!)
	var name_y := h * (0.56 if showcase_mode else 0.535)
	var name_lbl := Label.new()
	name_lbl.position = Vector2(9, name_y)
	name_lbl.size = Vector2(w - 18, 26 if showcase_mode else (17 if compact_mode else 19))
	name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	name_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var prefix := "✦ " if (is_foil and _rarity == "epic") else ("★ " if is_foil else "")
	name_lbl.text = (prefix + str(card_data.get("name", "UNKNOWN"))).to_upper()
	name_lbl.add_theme_font_override("font", ThemePalette.font_poster if showcase_mode else ThemePalette.font_card_title)
	name_lbl.add_theme_font_size_override("font_size", 22 if showcase_mode else (12 if compact_mode else 15))
	name_lbl.add_theme_color_override("font_color", Color("#FFF6DA") if (is_foil or _rarity == "epic") else ThemePalette.BONE_WHITE)
	name_lbl.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.95))
	name_lbl.add_theme_constant_override("shadow_offset_x", 0)
	name_lbl.add_theme_constant_override("shadow_offset_y", 2)
	add_child(name_lbl)

	# Technical Sub-Header Strip (DINish Expanded wide stance!)
	var sub_lbl := Label.new()
	sub_lbl.position = Vector2(9, name_y + (24 if showcase_mode else (15 if compact_mode else 17)))
	sub_lbl.size = Vector2(w - 18, 12)
	sub_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	sub_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	sub_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tier_num := int(card_data.get("tier", 1))
	var tier_r := "T1" if tier_num == 1 else ("T2" if tier_num == 2 else "T3")
	var gold_facs: Array = card_data.get("coalition_factions", [])
	var fac_tag := str(card_data.get("faction", "neu")).substr(0, 3).to_upper()
	if fac_tag == "NEU":
		fac_tag = "MERC"
	elif gold_facs.size() >= 2:
		fac_tag = "%s·%s" % [str(gold_facs[0]).substr(0, 3).to_upper(), str(gold_facs[1]).substr(0, 3).to_upper()]
	var sub_txt := "%s.%s // %s" % [fac_tag, tier_r, str(card_data.get("subtype", "unit")).to_upper()]
	if gold_facs.size() >= 2:
		sub_txt += " // GOLD"
	if is_foil:
		sub_txt += " // PRISM" if _rarity == "epic" else " // HOLO"
	sub_lbl.text = sub_txt
	sub_lbl.add_theme_font_override("font", ThemePalette.font_expanded)
	sub_lbl.add_theme_font_size_override("font_size", 9 if showcase_mode else (6 if compact_mode else 7))
	sub_lbl.add_theme_color_override("font_color", _accent.lightened(0.15))
	add_child(sub_lbl)

	# Lower Rules & Abilities Plate (strictly bounded above bottom stat blocks — zero overlap!)
	var bh_est := 30.0 if showcase_mode else (22.0 if compact_mode else 25.0)
	var rules_top := name_y + (40 if showcase_mode else (27 if compact_mode else 31))
	var rules_h := (h - bh_est - 10.0) - rules_top
	var rules_vb := VBoxContainer.new()
	rules_vb.position = Vector2(9, rules_top)
	rules_vb.size = Vector2(w - 18, maxf(14.0, rules_h))
	rules_vb.clip_contents = true
	rules_vb.alignment = BoxContainer.ALIGNMENT_CENTER
	rules_vb.add_theme_constant_override("separation", 2)
	rules_vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(rules_vb)

	var ctype := str(card_data.get("card_type", "unit"))
	var body_txt := ""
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
		if int(b.get("transport_capacity", 0)) > 0:
			bp.append("+%d CAP" % int(b["transport_capacity"]))
		for ab in b.get("abilities", []):
			bp.append(str(ab).replace("_", " ").to_upper())
		body_txt = "MOD: " + " · ".join(bp)
	elif ctype == "tactic" or ctype == "event":
		var u_pref := "UNCOUNTERABLE · " if bool(card_data.get("uncounterable", false)) else ""
		body_txt = u_pref + CombatResolver.describe_card_effect(card_data)
	elif ctype == "facility":
		var fk_c := str(card_data.get("facility_kind", ""))
		var fparts: Array[String] = []
		if fk_c == "collector":
			fparts.append("BUILD ON RESOURCE HEX · YIELD +1/R")
		elif fk_c == "firebase" or fk_c == "outpost":
			fparts.append("1 HEX FROM ADV. UNIT · SUP %d" % int(card_data.get("supply_range", 2)))
		elif fk_c == "market":
			fparts.append("EXCHANGE 2->1 (0AP)")
		elif fk_c == "silo":
			fparts.append("BALLISTIC RNG %d-%d · NO AIR (1AP·1JU)" % [MatchEngine.ARTILLERY_MIN_RANGE, MatchEngine.SILO_BOMBARD_RANGE])
		elif fk_c == "airbase":
			fparts.append("DROP-POD RNG 7 · SUP %d" % int(card_data.get("supply_range", 2)))
		elif fk_c == "wormhole":
			fparts.append("+1 RESIN/RND · SUP %d" % int(card_data.get("supply_range", 2)))
		for a in card_data.get("abilities", []):
			if fk_c == "collector" and str(a) == "harvest_bonus":
				continue
			fparts.append(str(a).replace("_", " ").to_upper())
		body_txt = " · ".join(fparts) if not fparts.is_empty() else str(CardDB.get_faction(str(card_data.get("faction", ""))).get("name", "SECTOR")).to_upper()
	else:
		var abs_arr: Array = card_data.get("abilities", [])
		var t_cap_c := int(card_data.get("transport_capacity", 0))
		var pretty: Array[String] = []
		if t_cap_c > 0:
			pretty.append("CARRIER CAP %d" % t_cap_c)
		for a in abs_arr:
			pretty.append(str(a).replace("_", " ").to_upper())
		if not pretty.is_empty():
			body_txt = " · ".join(pretty)
		else:
			body_txt = str(CardDB.get_faction(str(card_data.get("faction", ""))).get("name", "MERCENARY")).to_upper()

	var rules_lbl := Label.new()
	rules_lbl.text = body_txt
	rules_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	rules_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rules_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rules_lbl.add_theme_font_override("font", ThemePalette.font_grotesk_bold)
	rules_lbl.add_theme_font_size_override("font_size", 12 if showcase_mode else (8 if compact_mode else 9))
	rules_lbl.add_theme_constant_override("line_spacing", -2)
	rules_lbl.add_theme_color_override("font_color", ThemePalette.BONE_WHITE)
	rules_vb.add_child(rules_lbl)

	if showcase_mode and str(card_data.get("flavor", "")) != "":
		var flav := Label.new()
		flav.text = "“%s”" % str(card_data.get("flavor", ""))
		flav.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		flav.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		flav.mouse_filter = Control.MOUSE_FILTER_IGNORE
		flav.add_theme_font_override("font", ThemePalette.font_grotesk_reg)
		flav.add_theme_font_size_override("font_size", 11)
		flav.add_theme_color_override("font_color", ThemePalette.TEXT_MUTED)
		rules_vb.add_child(flav)

	# Stark Inverse Status Badge (NEW / HOLO / IN-DECK COUNT)
	if badge_text != "":
		var b_col := ThemePalette.SIGNAL_VOLT if is_foil else ThemePalette.BONE_WHITE
		var b_bg := PanelContainer.new()
		b_bg.position = Vector2(7, 29 if not compact_mode else 24)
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
		b_lbl.add_theme_font_size_override("font_size", 10 if showcase_mode else 8)
		b_lbl.add_theme_color_override("font_color", ThemePalette.BG_CARBON if is_foil else ThemePalette.SIGNAL_VOLT)
		b_bg.add_child(b_lbl)

	# 5. Outer Metallic / Holographic Frame Rim Shader Pass
	if foil_tier > 0.01 and not suppress_inner_holo:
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


func _build_card_back() -> void:
	var back_tex := CardDB.get_ui_art("card_back")
	if back_tex != null:
		var tr := TextureRect.new()
		tr.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tr.texture = back_tex
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		add_child(tr)
	else:
		var bg := ColorRect.new()
		bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		bg.color = ThemePalette.BG_CARBON
		bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(bg)

	var rim := ColorRect.new()
	rim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	rim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rim.color = Color(1, 1, 1, 1)
	_frame_holo_mat = ShaderMaterial.new()
	_frame_holo_mat.shader = load("res://shaders/holo_foil.gdshader")
	_frame_holo_mat.set_shader_parameter("foil_tier", 1.85 if (_rarity == "epic" or is_foil) else (0.95 if _rarity == "rare" else 0.3))
	_frame_holo_mat.set_shader_parameter("accent_color", ThemePalette.rarity_color(_rarity))
	_frame_holo_mat.set_shader_parameter("is_frame_pass", 1.0)
	rim.material = _frame_holo_mat
	add_child(rim)

	var hint_bg := ColorRect.new()
	hint_bg.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	hint_bg.offset_top = -22
	hint_bg.offset_bottom = -4
	hint_bg.offset_left = 14
	hint_bg.offset_right = -14
	hint_bg.color = Color(0.03, 0.04, 0.05, 0.88)
	hint_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(hint_bg)

	var hint := Label.new()
	hint.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hint.text = "DECRYPT // CLICK"
	hint.add_theme_font_override("font", ThemePalette.font_mono)
	hint.add_theme_font_size_override("font_size", 9)
	hint.add_theme_color_override("font_color", ThemePalette.SIGNAL_VOLT if is_foil else ThemePalette.BONE_WHITE)
	hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hint_bg.add_child(hint)


func _rarity_border_color() -> Color:
	if selected:
		return ThemePalette.SIGNAL_VOLT
	if in_hand_tray:
		if play_state == "combat_counter_ready":
			return ThemePalette.SIGNAL_RED
		if play_state == "combat_play_ready":
			return ThemePalette.SIGNAL_VOLT
		if play_state == "unaffordable" or play_state == "combat_locked":
			return ThemePalette.LINE_CRISP
	match _rarity:
		"epic":
			return ThemePalette.RARITY_COLORS["epic"].lerp(_accent, 0.25)
		"rare":
			return ThemePalette.SIGNAL_AMBER.lerp(_accent, 0.25)
		"uncommon":
			return ThemePalette.RARITY_COLORS["uncommon"].lerp(_accent, 0.30)
		_:
			return ThemePalette.LINE_BRIGHT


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
	if (play_state == "unaffordable" or play_state == "combat_wait_enemy" or play_state == "combat_locked") and not selected:
		# Clear dim veil on currently non-playable hand cards so playable cards pop at a 0.2s glance!
		var veil_a := 0.68 if play_state == "combat_locked" else (0.50 if play_state == "unaffordable" else 0.42)
		c.draw_rect(Rect2(3, 3, w - 6, h - 6), Color(0.02, 0.03, 0.04, veil_a), true)
	var fade_top := h * 0.42
	var fade_bot := h * 0.67
	for i in range(12):
		var t0 := float(i) / 12.0
		var t1 := float(i + 1) / 12.0
		var y0 := lerpf(fade_top, fade_bot, t0)
		var y1 := lerpf(fade_top, fade_bot, t1)
		c.draw_rect(Rect2(3, y0, w - 6, y1 - y0 + 1.0), Color(dark_plate.r, dark_plate.g, dark_plate.b, t1 * t1 * 0.97), true)
	c.draw_rect(Rect2(3, fade_bot, w - 6, h - fade_bot - 3), dark_plate, true)

	# 2. Asymmetric Asymmetric Tactical Seam Bar & Rarity Signal Diamond
	var seam_y := h * (0.555 if showcase_mode else 0.53)
	c.draw_line(Vector2(3, seam_y), Vector2(w - 3, seam_y), ThemePalette.LINE_CRISP, 1.0)
	c.draw_rect(Rect2(3, seam_y - 1.5, w * 0.34, 3.0), _accent, true)
	# Rarity signal diamond + 4-bar micro-glyph on right side of seam
	var rx := w - 14.0
	var rsz := 4.8 if showcase_mode else 3.4
	var rdia := PackedVector2Array([Vector2(rx, seam_y - rsz), Vector2(rx + rsz, seam_y), Vector2(rx, seam_y + rsz), Vector2(rx - rsz, seam_y)])
	c.draw_colored_polygon(rdia, ThemePalette.rarity_color(_rarity))
	for bi in range(4):
		var bx := rx - 12.0 - float(bi) * 3.5
		c.draw_rect(Rect2(bx, seam_y - 2.0, 1.8 if (bi % 2 == 0) else 1.0, 4.0), Color(1, 1, 1, 0.35), true)

	# 3. Architectural Outer Frame per Rarity Tier (0px Sharp Graphic Realism — ZERO tab/stat overlap!)
	var is_combat_hot := in_hand_tray and (play_state == "combat_counter_ready" or play_state == "combat_play_ready")
	var sw := 3.0 if is_combat_hot else (2.4 if (selected or _rarity == "epic") else (2.0 if _rarity == "rare" else (1.5 if _rarity == "uncommon" else 1.1)))
	c.draw_rect(Rect2(1.2, 1.2, w - 2.4, h - 2.4), trim, false, sw)
	if selected or is_combat_hot:
		c.draw_rect(Rect2(3.8, 3.8, w - 7.6, h - 7.6), trim * Color(1, 1, 1, 0.65), false, 1.2)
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
		var rail_top := 30.0 if showcase_mode else 24.0
		var rail_bot := seam_y - 5.0
		c.draw_line(Vector2(4.0, rail_top), Vector2(4.0, rail_bot), conduit, 2.2)
		c.draw_line(Vector2(w - 4.0, rail_top), Vector2(w - 4.0, rail_bot), conduit, 2.2)
		c.draw_rect(Rect2(4.0, 4.0, w - 8.0, h - 8.0), gold * Color(1, 1, 1, 0.38), false, 1.0)
		c.draw_rect(Rect2(w * 0.36, seam_y - 1.0, w * 0.44, 2.0), conduit * Color(1, 1, 1, 0.8), true)

	# 4. Top-Left Stark Inverse Deck-Point Index Tab (cleanly inset inside border!)
	var tab_w := 34.0 if showcase_mode else (24.0 if compact_mode else 28.0)
	var tab_h := 24.0 if showcase_mode else (17.0 if compact_mode else 20.0)
	var tab_poly := PackedVector2Array([
		Vector2(4, 4), Vector2(4 + tab_w, 4), Vector2(4 + tab_w - 5, 4 + tab_h), Vector2(4, 4 + tab_h)
	])
	c.draw_colored_polygon(tab_poly, _accent)
	var pts_txt := "HQ" if str(card_data.get("card_type", "")) == "hq" else "%02d" % int(card_data.get("deck_points", 0))
	var pfsz := 16 if showcase_mode else (11 if compact_mode else 13)
	c.draw_string(font_d, Vector2(6, 4 + tab_h - (5 if showcase_mode else 3.5)), pts_txt, HORIZONTAL_ALIGNMENT_LEFT, int(tab_w - 6), pfsz, ThemePalette.BG_CARBON)

	# 5. Top-Right Color-Coded Resource Cost Pips (cleanly inset inside border; missing resources flash Vermilion!)
	var cost: Dictionary = card_data.get("cost", {})
	var pip_s := 18.0 if showcase_mode else (14.0 if compact_mode else 16.0)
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
		c.draw_string(font_m, Vector2(rx2, ry2 + pip_s - 3.2), str(amt), HORIZONTAL_ALIGNMENT_CENTER, int(pip_s), 11 if showcase_mode else 9, Color("#FF9E96") if is_short else Color.WHITE)
		rx2 -= (pip_s + 2.5)

	# 5b. Live Hand Playability Top-Edge Hardware Signifier (STRICTLY in MatchView hand tray — never DeckBuilder!)
	if in_hand_tray:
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
	var bh := 30.0 if showcase_mode else (23.0 if compact_mode else 25.0)
	var by := h - bh - 5.5
	if ctype in ["unit", "hero", "facility", "hq"]:
		if showcase_mode:
			var bw := 42.0
			_draw_stat_block(c, Rect2(7, by, bw, bh), ThemePalette.SIGNAL_RED, "ATK", str(int(card_data.get("attack", 0))), font_d, font_m, 17, 8)
			_draw_stat_block(c, Rect2(w - bw - 7, by, bw, bh), ThemePalette.SIGNAL_VOLT, "HP", str(int(card_data.get("hp", 0))), font_d, font_m, 17, 8)
			_draw_stat_block(c, Rect2(w - bw * 2.0 - 11, by, bw, bh), ThemePalette.SIGNAL_CYAN, "DEF", str(int(card_data.get("defense", 0))), font_d, font_m, 17, 8)
			var mid_x := 7.0 + bw + 4.0
			var mid_w := (w - bw * 2.0 - 11.0) - mid_x - 3.0
			var r_val_l := int(card_data.get("range", 1))
			var rng_str_l := ("R%d-%d" % [MatchEngine.ARTILLERY_MIN_RANGE, r_val_l]) if MatchEngine.is_indirect_artillery_unit(card_data) else ("R%d" % r_val_l)
			var mid_txt := "M%d %s" % [int(card_data.get("move", 0)), rng_str_l]
			if int(card_data.get("stealth", 0)) > 0:
				mid_txt += " S%d" % int(card_data["stealth"])
			c.draw_string(font_m, Vector2(mid_x, by + bh * 0.68), mid_txt, HORIZONTAL_ALIGNMENT_CENTER, int(mid_w), 10, ThemePalette.TEXT_MUTED)
		else:
			# Precision contiguous 4-cell Swiss footer: [ATK] [DEF] [HP] [M/R] — every stat visible even on compact cards!
			var pad_x := 6.0
			var gap := 2.0
			var mr_w := 24.0 if compact_mode else 28.0
			var inner_w := w - pad_x * 2.0 - mr_w - gap * 3.0
			var bw := floorf(inner_w / 3.0)
			var bfsz := 13 if compact_mode else 14
			var lfsz := 6
			var x0 := pad_x
			var x1 := x0 + bw + gap
			var x2 := x1 + bw + gap
			var x3 := x2 + bw + gap
			var actual_mr_w := (w - pad_x) - x3
			_draw_stat_block(c, Rect2(x0, by, bw, bh), ThemePalette.SIGNAL_RED, "ATK", str(int(card_data.get("attack", 0))), font_d, font_m, bfsz, lfsz)
			_draw_stat_block(c, Rect2(x1, by, bw, bh), ThemePalette.SIGNAL_CYAN, "DEF", str(int(card_data.get("defense", 0))), font_d, font_m, bfsz, lfsz)
			_draw_stat_block(c, Rect2(x2, by, bw, bh), ThemePalette.SIGNAL_VOLT, "HP", str(int(card_data.get("hp", 0))), font_d, font_m, bfsz, lfsz)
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
		var raw_sub := str(card_data.get("subtype", ctype)).replace("_", " ").to_upper()
		if raw_sub == "REINFORCEMENT":
			raw_sub = "REINFORCE"
		elif raw_sub == "ASSASSINATION":
			raw_sub = "ASSASSIN"
		var tag_r := raw_sub if ctype == "event" else ctype.to_upper()
		var ap_txt := "INSTANT // %s" % tag_r if ctype == "event" else ("%d AP  //  %s" % [int(card_data.get("ap_cost", 0)), tag_r])
		c.draw_string(font_m, Vector2(bar_r.position.x, bar_r.position.y + bar_r.size.y * 0.72), ap_txt, HORIZONTAL_ALIGNMENT_CENTER, int(bar_r.size.x), 10 if showcase_mode else 8, b_accent.lightened(0.15))


func _draw_stat_block(c: Control, rect: Rect2, accent: Color, tag: String, val: String, font_d: Font, font_m: Font, val_sz: int, tag_sz: int) -> void:
	c.draw_rect(rect, Color(0.04, 0.055, 0.07, 0.95), true)
	c.draw_rect(Rect2(rect.position.x, rect.position.y, rect.size.x, 2.2), accent, true)
	c.draw_rect(rect, accent * Color(1, 1, 1, 0.55), false, 1.0)
	c.draw_string(font_m, Vector2(rect.position.x + 3, rect.position.y + tag_sz + 4.5), tag, HORIZONTAL_ALIGNMENT_LEFT, int(rect.size.x - 6), tag_sz, accent)
	c.draw_string(font_d, Vector2(rect.position.x, rect.position.y + rect.size.y - 3.5), val, HORIZONTAL_ALIGNMENT_RIGHT, int(rect.size.x - 4), val_sz, ThemePalette.BONE_WHITE)


func _pretty_tactic(e: Dictionary) -> String:
	var t := str(e.get("type", ""))
	var v := int(e.get("value", 1))
	match t:
		"add_attack_dice":
			return "COMBAT // +%d ATTACK DICE" % v
		"add_defense_dice":
			return "COMBAT // +%d DEFENSE DICE" % v
		"cancel_hits":
			return "COMBAT // CANCEL %d HITS" % v
		"bonus_fate":
			return "COMBAT // +%d HERO FATE" % v
		"air_strike":
			return "COMBAT // AIR STRIKE +%d DMG" % v
		_:
			return t.replace("_", " ").to_upper()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		if size.x > 1.0 and size.y > 1.0:
			var u := clampf(event.position.x / size.x, 0.0, 1.0)
			var v := clampf(event.position.y / size.y, 0.0, 1.0)
			_target_ptr = Vector2(u, v)
			_target_tilt = Vector2(u * 2.0 - 1.0, v * 2.0 - 1.0)
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT:
			NoirAudio.play_sfx("click")
			card_clicked.emit(card_data, card_index)
		elif event.button_index == MOUSE_BUTTON_RIGHT and not face_down:
			NoirAudio.play_sfx("click")
			card_inspect_requested.emit(card_data, is_foil)


func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_ENTER:
		_hovered = true
		if hover_lift and DisplayServer.get_name() != "headless":
			z_index = 40
			pivot_offset = Vector2(size.x * 0.5, size.y)
			if _hover_tw != null and _hover_tw.is_valid():
				_hover_tw.kill()
			_hover_tw = create_tween()
			_hover_tw.set_parallel(true)
			_hover_tw.tween_property(self, "position:y", base_tray_y - 24.0, 0.13).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			_hover_tw.tween_property(self, "scale", Vector2(1.08, 1.08), 0.13).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		card_hovered.emit(card_data)
	elif what == NOTIFICATION_MOUSE_EXIT:
		_hovered = false
		_target_tilt = Vector2.ZERO
		_target_ptr = Vector2(0.5, 0.5)
		if hover_lift and DisplayServer.get_name() != "headless":
			z_index = base_z_idx
			if _hover_tw != null and _hover_tw.is_valid():
				_hover_tw.kill()
			_hover_tw = create_tween()
			_hover_tw.set_parallel(true)
			_hover_tw.tween_property(self, "position:y", base_tray_y, 0.14).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
			_hover_tw.tween_property(self, "scale", Vector2.ONE, 0.14).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
