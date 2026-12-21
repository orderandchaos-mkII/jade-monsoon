class_name CardInspectModal
extends Control

## High-Contrast Graphic-Realism Tactical Collector Dossier Modal.
## Pairs the live 3D parallax card stage (with image-only 3D depth parallax + Sunpillar foil on
## holographic cards) with a clean Swiss editorial specification sheet, Forge Foil CTA, and Close action.

signal foil_crafted(card_id: String)

var _card_slot: CenterContainer
var _dossier_host: VBoxContainer
var _watermark_ctrl: Control
var _top_bar_strip: ColorRect
var _foil_btn: Button
var _card_data: Dictionary = {}
var _is_foil: bool = false
var _allow_craft: bool = true

var _card_stage: ParallaxCardStage = null
var _wm_num: String = "00"
var _wm_accent: Color = ThemePalette.SIGNAL_VOLT


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	z_index = 150
	visible = false
	_build_ui()


func _build_ui() -> void:
	var dim := ColorRect.new()
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.015, 0.025, 0.036, 0.90)
	dim.gui_input.connect(func(ev):
		if ev is InputEventMouseButton and ev.pressed:
			close()
	)
	add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(884, 520)
	panel.add_theme_stylebox_override("panel", ThemePalette.make_panel_style(ThemePalette.BG_CARBON, ThemePalette.LINE_BRIGHT, 1, 0, 0))
	center.add_child(panel)

	var frame_root := Control.new()
	frame_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	frame_root.clip_contents = true
	panel.add_child(frame_root)

	# 4px Top Signal Structural Bar
	_top_bar_strip = ColorRect.new()
	_top_bar_strip.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_top_bar_strip.offset_bottom = 4
	_top_bar_strip.color = ThemePalette.SIGNAL_VOLT
	_top_bar_strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame_root.add_child(_top_bar_strip)

	# Giant Watermarked DINish Condensed Black Index Numeral + Swiss Column Divider
	_watermark_ctrl = Control.new()
	_watermark_ctrl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_watermark_ctrl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_watermark_ctrl.draw.connect(_draw_modal_backdrop)
	frame_root.add_child(_watermark_ctrl)

	var pad := MarginContainer.new()
	pad.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	pad.add_theme_constant_override("margin_left", 18)
	pad.add_theme_constant_override("margin_right", 24)
	pad.add_theme_constant_override("margin_top", 20)
	pad.add_theme_constant_override("margin_bottom", 20)
	frame_root.add_child(pad)

	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 22)
	pad.add_child(hb)

	# LEFT: Full 3D Parallax Card Stage
	_card_slot = CenterContainer.new()
	_card_slot.custom_minimum_size = Vector2(344, 480)
	hb.add_child(_card_slot)

	# RIGHT: Editorial Dossier + Forge Foil / Close Actions
	var rvb := VBoxContainer.new()
	rvb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rvb.add_theme_constant_override("separation", 12)
	hb.add_child(rvb)

	_dossier_host = VBoxContainer.new()
	_dossier_host.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_dossier_host.add_theme_constant_override("separation", 12)
	rvb.add_child(_dossier_host)

	rvb.add_child(GraphicChrome.make_hatch_divider(ThemePalette.SIGNAL_VOLT, 5.0))

	var act_hb := HBoxContainer.new()
	act_hb.add_theme_constant_override("separation", 8)
	rvb.add_child(act_hb)

	_foil_btn = Button.new()
	_foil_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_foil_btn.custom_minimum_size = Vector2(0, 40)
	_foil_btn.text = "★ FORGE HOLO FOIL"
	ThemePalette.apply_solid_cta_button(_foil_btn, ThemePalette.SIGNAL_VOLT)
	_foil_btn.add_theme_font_size_override("font_size", 14)
	_foil_btn.pressed.connect(_on_craft_foil)
	act_hb.add_child(_foil_btn)

	var close_b := Button.new()
	close_b.text = "CLOSE"
	close_b.custom_minimum_size = Vector2(96, 40)
	ThemePalette.apply_button_theme(close_b, ThemePalette.BONE_WHITE)
	close_b.add_theme_font_size_override("font_size", 13)
	close_b.pressed.connect(close)
	act_hb.add_child(close_b)


func _draw_modal_backdrop() -> void:
	var c := _watermark_ctrl
	var w := c.size.x
	var h := c.size.y
	if w < 100.0:
		return
	c.draw_line(Vector2(374, 14), Vector2(374, h - 14), ThemePalette.LINE_FAINT, 1.0)
	c.draw_line(Vector2(369, 36), Vector2(379, 36), _wm_accent * Color(1, 1, 1, 0.55), 1.0)
	c.draw_line(Vector2(374, 31), Vector2(374, 41), _wm_accent * Color(1, 1, 1, 0.55), 1.0)
	var font_p: Font = ThemePalette.font_poster if ThemePalette.font_poster != null else ThemeDB.fallback_font
	c.draw_string(font_p, Vector2(w - 250, 186), _wm_num, HORIZONTAL_ALIGNMENT_RIGHT, 236, 186, Color(_wm_accent.r, _wm_accent.g, _wm_accent.b, 0.065))


func show_card(card: Dictionary, is_foil: bool, allow_craft: bool = true) -> void:
	_card_data = card.duplicate(true)
	_is_foil = is_foil
	_allow_craft = allow_craft
	visible = true
	_refresh_showcase()


func get_card_stage() -> ParallaxCardStage:
	return _card_stage


func close() -> void:
	visible = false


func _refresh_showcase() -> void:
	for ch in _card_slot.get_children():
		ch.queue_free()
	for ch in _dossier_host.get_children():
		ch.queue_free()
	_card_stage = null

	var cid := str(_card_data.get("id", ""))
	var fid := str(_card_data.get("faction", "neutral"))
	var rarity := str(_card_data.get("rarity", "common"))
	var ctype := str(_card_data.get("card_type", "unit"))
	var accent := ThemePalette.faction_color(fid)
	var pts := int(_card_data.get("deck_points", 0))

	_wm_num = "HQ" if ctype == "hq" else "%02d" % pts
	_wm_accent = accent
	_top_bar_strip.color = accent
	_watermark_ctrl.queue_redraw()

	_card_stage = ParallaxCardStage.new()
	_card_stage.setup(
		_card_data,
		-1,
		"",
		_is_foil,
		true,
		false,
		Vector2(276, 414),
		Vector2(34, 33)
	)
	_card_slot.add_child(_card_stage)

	var owned := ProfileStore.get_owned_count(cid)
	var foils := ProfileStore.get_foil_count(cid)
	var max_c := 1 if bool(_card_data.get("unique", false)) else 3
	var fcost := int(ProfileStore.FOIL_CRAFT_COST.get(rarity, 100))

	# 1. TOP TELEMETRY RIBBON + VECTOR BARCODE
	var top_strip := HBoxContainer.new()
	top_strip.add_theme_constant_override("separation", 8)
	top_strip.alignment = BoxContainer.ALIGNMENT_CENTER
	_dossier_host.add_child(top_strip)

	var fac_pill := PanelContainer.new()
	var fp_sb := StyleBoxFlat.new()
	fp_sb.bg_color = accent
	fp_sb.content_margin_left = 7
	fp_sb.content_margin_right = 7
	fp_sb.content_margin_top = 2
	fp_sb.content_margin_bottom = 2
	fac_pill.add_theme_stylebox_override("panel", fp_sb)
	top_strip.add_child(fac_pill)
	var fac_l := Label.new()
	fac_l.text = "%s // T%d" % [fid.substr(0, 3).to_upper(), int(_card_data.get("tier", 1))]
	ThemePalette.style_expanded_label(fac_l, 9, ThemePalette.BG_CARBON, true)
	fac_pill.add_child(fac_l)

	var rar_txt := "%s · %s" % [rarity.to_upper(), str(_card_data.get("subtype", ctype)).to_upper()]
	if _is_foil:
		rar_txt += " · ★ HOLO FOIL"
	var rar_l := Label.new()
	rar_l.text = rar_txt
	rar_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ThemePalette.style_mono_label(rar_l, 10, ThemePalette.SIGNAL_VOLT if _is_foil else ThemePalette.rarity_color(rarity), true)
	top_strip.add_child(rar_l)

	top_strip.add_child(GraphicChrome.make_signal_barcode(cid, ThemePalette.BONE_WHITE * Color(1, 1, 1, 0.72), 68.0, 16.0))

	# 2. MONUMENTAL UPPERCASE CARD TITLE
	var title_box := VBoxContainer.new()
	title_box.add_theme_constant_override("separation", 5)
	_dossier_host.add_child(title_box)

	var title_l := Label.new()
	title_l.text = str(_card_data.get("name", "UNKNOWN")).to_upper()
	title_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ThemePalette.style_title_label(title_l, 42, ThemePalette.BONE_WHITE)
	title_box.add_child(title_l)

	var heavy_rule := ColorRect.new()
	heavy_rule.custom_minimum_size = Vector2(0, 2)
	heavy_rule.color = ThemePalette.BONE_WHITE
	title_box.add_child(heavy_rule)

	# 3. SPIN MODULAR 4-CELL SPECIFICATION GRID
	var spec_grid := HBoxContainer.new()
	spec_grid.add_theme_constant_override("separation", 6)
	_dossier_host.add_child(spec_grid)
	spec_grid.add_child(_make_spec_cell("WARDECK", "HQ" if ctype == "hq" else "%02d PTS" % pts, accent, 0.9))
	spec_grid.add_child(_make_spec_cell("DEPLOY", CardDB.format_cost(_card_data.get("cost", {})), ThemePalette.BONE_WHITE, 1.55))
	spec_grid.add_child(_make_spec_cell("ACTION", "%d AP" % int(_card_data.get("ap_cost", 0)), ThemePalette.SIGNAL_CYAN, 0.8))
	spec_grid.add_child(_make_spec_cell("ARCHIVE", "%d/%d · ★%d" % [owned, max_c, foils], ThemePalette.AMBER_LIGHT, 1.0))

	# 4. BRUTALIST COMBAT MATRIX OR STARK TACTIC/TECH DIRECTIVE BLOCK
	if ctype in ["unit", "hero", "facility", "hq"]:
		var stat_hb := HBoxContainer.new()
		stat_hb.add_theme_constant_override("separation", 6)
		_dossier_host.add_child(stat_hb)
		stat_hb.add_child(_make_big_stat_cell("ATK", "%02d" % int(_card_data.get("attack", 0)), ThemePalette.SIGNAL_RED))
		stat_hb.add_child(_make_big_stat_cell("DEF", "%02d" % int(_card_data.get("defense", 0)), ThemePalette.SIGNAL_CYAN))
		stat_hb.add_child(_make_big_stat_cell("HP", "%02d" % int(_card_data.get("hp", 0)), ThemePalette.SIGNAL_VOLT))
		stat_hb.add_child(_make_big_stat_cell("RNG", "%02d" % int(_card_data.get("range", 1)), ThemePalette.TEXT_MUTED))
		stat_hb.add_child(_make_big_stat_cell("MOV", "%02d" % int(_card_data.get("move", 0)), ThemePalette.TEXT_MUTED))
	else:
		var dir_panel := PanelContainer.new()
		var d_sb := StyleBoxFlat.new()
		d_sb.bg_color = Color(0.055, 0.072, 0.088, 0.96)
		d_sb.border_color = accent
		d_sb.set_border_width_all(1)
		d_sb.border_width_left = 4
		d_sb.set_content_margin_all(12)
		dir_panel.add_theme_stylebox_override("panel", d_sb)
		_dossier_host.add_child(dir_panel)

		var d_vb := VBoxContainer.new()
		d_vb.add_theme_constant_override("separation", 4)
		dir_panel.add_child(d_vb)

		var d_tag := Label.new()
		d_tag.text = "FIELD MODIFICATION" if ctype == "tech" else "COMBAT PRIORITY DIRECTIVE"
		ThemePalette.style_expanded_label(d_tag, 9, accent)
		d_vb.add_child(d_tag)

		var d_val := Label.new()
		d_val.text = _format_directive_text()
		d_val.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		ThemePalette.style_grotesk_label(d_val, 16, ThemePalette.BONE_WHITE, true)
		d_vb.add_child(d_val)

	# 5. CAPABILITIES / ABILITIES BADGE ROW
	var abs_arr: Array = _card_data.get("abilities", [])
	if not abs_arr.is_empty():
		var ab_flow := HFlowContainer.new()
		ab_flow.add_theme_constant_override("h_separation", 6)
		ab_flow.add_theme_constant_override("v_separation", 5)
		_dossier_host.add_child(ab_flow)
		for ab in abs_arr:
			var ap := PanelContainer.new()
			ap.add_theme_stylebox_override("panel", ThemePalette.make_panel_style(Color(0.05, 0.075, 0.09, 0.95), ThemePalette.SIGNAL_CYAN * Color(1, 1, 1, 0.65), 1, 0, 6))
			var al := Label.new()
			al.text = str(ab).replace("_", " ").to_upper()
			ThemePalette.style_mono_label(al, 10, ThemePalette.SIGNAL_CYAN, true)
			ap.add_child(al)
			ab_flow.add_child(ap)

	# 6. EDITORIAL PULL-QUOTE
	var flav_txt := str(_card_data.get("flavor", ""))
	if flav_txt != "":
		var q_panel := PanelContainer.new()
		var q_sb := StyleBoxFlat.new()
		q_sb.bg_color = Color(0.04, 0.052, 0.064, 0.72)
		q_sb.border_color = accent * Color(1, 1, 1, 0.85)
		q_sb.border_width_left = 3
		q_sb.content_margin_left = 14
		q_sb.content_margin_right = 12
		q_sb.content_margin_top = 10
		q_sb.content_margin_bottom = 10
		q_panel.add_theme_stylebox_override("panel", q_sb)
		_dossier_host.add_child(q_panel)

		var ql := Label.new()
		ql.text = "“%s”" % flav_txt
		ql.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		ThemePalette.style_grotesk_label(ql, 15, Color("#E5E0D6"), false)
		q_panel.add_child(ql)

	var flex_sp := Control.new()
	flex_sp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_dossier_host.add_child(flex_sp)

	var serial_l := Label.new()
	serial_l.text = "JM-%s-%s // VESPERA-IV ARCHIVE // %s" % [
		fid.substr(0, 3).to_upper(), _wm_num,
		"SUNPILLAR FOIL" if _is_foil else "FIELD ISSUE"
	]
	serial_l.clip_text = true
	serial_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	ThemePalette.style_mono_label(serial_l, 9, ThemePalette.TEXT_FAINT)
	_dossier_host.add_child(serial_l)

	# Update Forge CTA
	_foil_btn.visible = _allow_craft
	if _allow_craft:
		if foils >= max_c:
			_foil_btn.disabled = true
			_foil_btn.text = "MAX FOIL PLAYSET (%d/%d)" % [foils, max_c]
		else:
			_foil_btn.disabled = int(ProfileStore.data.get("scrap", 0)) < fcost
			_foil_btn.text = "★ FORGE HOLO FOIL (%d SCRAP · %d AVAIL)" % [fcost, int(ProfileStore.data.get("scrap", 0))]


func _make_spec_cell(tag: String, val: String, val_col: Color, stretch: float = 1.0) -> PanelContainer:
	var p := PanelContainer.new()
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p.size_flags_stretch_ratio = stretch
	p.add_theme_stylebox_override("panel", ThemePalette.make_panel_style(Color(0.045, 0.06, 0.075, 0.92), ThemePalette.LINE_CRISP, 1, 0, 8))
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 3)
	p.add_child(vb)
	var tl := Label.new()
	tl.text = tag
	ThemePalette.style_mono_label(tl, 8, ThemePalette.TEXT_MUTED)
	vb.add_child(tl)
	var vl := Label.new()
	vl.text = val
	vl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	ThemePalette.style_header_label(vl, 14 if val.length() > 10 else 18, val_col)
	vb.add_child(vl)
	return p


func _make_big_stat_cell(tag: String, val: String, accent: Color) -> PanelContainer:
	var p := PanelContainer.new()
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.04, 0.055, 0.07, 0.96)
	sb.border_color = accent * Color(1, 1, 1, 0.55)
	sb.set_border_width_all(1)
	sb.border_width_top = 3
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	sb.content_margin_top = 5
	sb.content_margin_bottom = 5
	p.add_theme_stylebox_override("panel", sb)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 0)
	p.add_child(vb)
	var tl := Label.new()
	tl.text = tag
	ThemePalette.style_mono_label(tl, 9, accent, true)
	vb.add_child(tl)
	var vl := Label.new()
	vl.text = val
	vl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	ThemePalette.style_title_label(vl, 32, ThemePalette.BONE_WHITE)
	vb.add_child(vl)
	return p


func _format_directive_text() -> String:
	var ctype := str(_card_data.get("card_type", ""))
	if ctype == "tech":
		var b: Dictionary = _card_data.get("bonuses", {})
		var bp: Array[String] = []
		if int(b.get("attack", 0)) > 0:
			bp.append("+%d ATK" % int(b["attack"]))
		if int(b.get("defense", 0)) > 0:
			bp.append("+%d DEF" % int(b["defense"]))
		if int(b.get("hp", 0)) > 0:
			bp.append("+%d HP" % int(b["hp"]))
		if int(b.get("stealth", 0)) > 0:
			bp.append("+%d STEALTH" % int(b["stealth"]))
		for ab in b.get("abilities", []):
			bp.append(str(ab).replace("_", " ").to_upper())
		return "ATTACH TO ARMY: " + "  ·  ".join(bp)
	var timing_str := str(_card_data.get("timing", "post_roll" if ctype == "tactic" else "any_stack"))
	var win_prefix := "COMBAT STACK"
	match timing_str:
		"counter":
			win_prefix = "STACK INTERRUPT (COUNTER)"
		"pre_combat":
			win_prefix = "PRE-COMBAT STACK (BEFORE DICE)"
		"action_or_pre":
			win_prefix = "ACTION PHASE OR PRE-COMBAT STACK"
		"post_roll":
			win_prefix = "COMBAT DAMAGE STACK"
		"any_stack":
			win_prefix = "ANY COMBAT STACK WINDOW"
	return "%s  //  %s" % [win_prefix, CombatResolver.describe_card_effect(_card_data)]


func _on_craft_foil() -> void:
	var cid := str(_card_data.get("id", ""))
	var res := ProfileStore.craft_foil_card(cid)
	if res["ok"]:
		NoirAudio.play_sfx("pack")
		_is_foil = true
		_refresh_showcase()
		foil_crafted.emit(cid)
	else:
		NoirAudio.play_sfx("error")
