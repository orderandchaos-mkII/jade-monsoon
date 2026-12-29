class_name CardInspectModal
extends Control

## Brutalist Swiss-Industrial Collector Dossier Modal (Synthetic Logistics 2024 + XCR1).
## Pairs the live 3D parallax card stage (framed with optical registration brackets)
## with a contiguous Swiss specimen specification grid, normalized stat bars,
## 2D Data-Matrix serial stamps, Forge Foil CTA, and balanced Close action.


const ConfirmAction = preload("res://src/ui/ConfirmAction.gd")

var _card_slot: CenterContainer
var _stock_label := Label.new()
var _stock_actions := HBoxContainer.new()
var _craft_btn := Button.new()
var _burn_btn := Button.new()
var _burn_dialog := ConfirmAction.new("BURN A DUPLICATE?", "", "KEEP COPY", "BURN ONE COPY")
var _burn_quote := {}
var _draft_count := 0
var _craft_to := 0
var _dossier_host: VBoxContainer
var _watermark_ctrl: Control
var _top_bar_strip: ColorRect
var _foil_btn: Button
var _footer_serial_lbl: Label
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
	add_child(_burn_dialog)
	_burn_dialog.confirmed.connect(_on_confirm_burn)


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		close()
		get_viewport().set_input_as_handled()


func _build_ui() -> void:
	var dim := ColorRect.new()
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.012, 0.018, 0.026, 0.92)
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
	# Leave room for long event rules and the pack odds above the buttons.
	panel.custom_minimum_size = Vector2(912, 584)
	var psb := ThemePalette.make_panel_style(ThemePalette.BG_CARBON, ThemePalette.LINE_BRIGHT, 1, 0, 0)
	psb.border_width_bottom = 3
	panel.add_theme_stylebox_override("panel", psb)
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

	# Architectural Backdrop: Optical Framing Brackets for 3D Stage + Swiss Spine + Watermark Numeral
	_watermark_ctrl = Control.new()
	_watermark_ctrl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_watermark_ctrl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_watermark_ctrl.draw.connect(_draw_modal_backdrop)
	frame_root.add_child(_watermark_ctrl)

	var pad := MarginContainer.new()
	pad.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	pad.add_theme_constant_override("margin_left", 20)
	pad.add_theme_constant_override("margin_right", 24)
	pad.add_theme_constant_override("margin_top", 20)
	pad.add_theme_constant_override("margin_bottom", 18)
	frame_root.add_child(pad)

	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 24)
	pad.add_child(hb)

	# LEFT: Full 3D Parallax Card Stage + Micro Stage Legend
	var left_vb := VBoxContainer.new()
	left_vb.custom_minimum_size = Vector2(346, 0)
	left_vb.add_theme_constant_override("separation", 4)
	hb.add_child(left_vb)

	_card_slot = CenterContainer.new()
	_card_slot.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_card_slot.custom_minimum_size = Vector2(344, 468)
	left_vb.add_child(_card_slot)

	var stage_foot := HBoxContainer.new()
	stage_foot.alignment = BoxContainer.ALIGNMENT_CENTER
	stage_foot.add_theme_constant_override("separation", 6)
	left_vb.add_child(stage_foot)
	var sf_dot := ColorRect.new()
	sf_dot.custom_minimum_size = Vector2(5, 5)
	sf_dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sf_dot.color = ThemePalette.SIGNAL_VOLT
	stage_foot.add_child(sf_dot)
	ThemePalette.style_mono_label(_stock_label, 10, ThemePalette.TEXT_MUTED, true)
	stage_foot.add_child(_stock_label)
	_stock_actions.add_theme_constant_override("separation", 8)
	left_vb.add_child(_stock_actions)
	for button in [_craft_btn, _burn_btn]:
		button.custom_minimum_size.y = 38
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_stock_actions.add_child(button)
	ThemePalette.apply_button_theme(_burn_btn, ThemePalette.SIGNAL_AMBER)
	_burn_btn.add_theme_font_size_override("font_size", 13)
	_craft_btn.pressed.connect(_on_craft)
	_burn_btn.pressed.connect(_on_request_burn)

	# RIGHT: Brutalist Editorial Dossier + Forge Foil / Close Actions
	var rvb := VBoxContainer.new()
	rvb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rvb.add_theme_constant_override("separation", 10)
	hb.add_child(rvb)

	_dossier_host = VBoxContainer.new()
	_dossier_host.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_dossier_host.add_theme_constant_override("separation", 11)
	rvb.add_child(_dossier_host)

	rvb.add_child(GraphicChrome.make_hatch_divider(ThemePalette.SIGNAL_VOLT, 5.0))

	var act_hb := HBoxContainer.new()
	act_hb.add_theme_constant_override("separation", 8)
	act_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	rvb.add_child(act_hb)

	_footer_serial_lbl = Label.new()
	_footer_serial_lbl.text = "VESPERA-IV ARCHIVE // VERIFIED"
	_footer_serial_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_footer_serial_lbl.visible = false
	ThemePalette.style_mono_label(_footer_serial_lbl, 9, ThemePalette.TEXT_MUTED, true)
	act_hb.add_child(_footer_serial_lbl)

	_foil_btn = Button.new()
	_foil_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_foil_btn.custom_minimum_size = Vector2(0, 42)
	_foil_btn.text = "★ FORGE HOLO FOIL"
	ThemePalette.apply_solid_cta_button(_foil_btn, ThemePalette.SIGNAL_VOLT)
	_foil_btn.add_theme_font_size_override("font_size", 15)
	_foil_btn.pressed.connect(_on_craft_foil)
	act_hb.add_child(_foil_btn)

	var close_b := Button.new()
	close_b.text = "CLOSE [ESC]"
	close_b.custom_minimum_size = Vector2(124, 42)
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
	# Subtle blueprint grid strictly inside the left 3D chamber bay
	var bay_w := 378.0
	c.draw_rect(Rect2(0, 4, bay_w, h - 4), Color(0.018, 0.025, 0.032, 0.85), true)
	var step := 28.0
	var gx := step
	while gx < bay_w:
		c.draw_line(Vector2(gx, 4), Vector2(gx, h - 4), Color(1, 1, 1, 0.026), 1.0)
		gx += step
	var gy := step
	while gy < h:
		c.draw_line(Vector2(0, gy), Vector2(bay_w, gy), Color(1, 1, 1, 0.026), 1.0)
		gy += step

	# Optical Registration Corner Brackets framing the 3D Card Stage (SL24 / Urban Robotics motif!)
	var bx0 := 28.0
	var by0 := 26.0
	var bx1 := 354.0
	var by1 := h - (86.0 if _stock_actions.visible else 42.0)
	var leg := 16.0
	var bcol := _wm_accent * Color(1, 1, 1, 0.58)
	c.draw_line(Vector2(bx0, by0), Vector2(bx0 + leg, by0), bcol, 1.8)
	c.draw_line(Vector2(bx0, by0), Vector2(bx0, by0 + leg), bcol, 1.8)
	c.draw_line(Vector2(bx1, by0), Vector2(bx1 - leg, by0), bcol, 1.8)
	c.draw_line(Vector2(bx1, by0), Vector2(bx1, by0 + leg), bcol, 1.8)
	c.draw_line(Vector2(bx0, by1), Vector2(bx0 + leg, by1), bcol, 1.8)
	c.draw_line(Vector2(bx0, by1), Vector2(bx0, by1 - leg), bcol, 1.8)
	c.draw_line(Vector2(bx1, by1), Vector2(bx1 - leg, by1), bcol, 1.8)
	c.draw_line(Vector2(bx1, by1), Vector2(bx1, by1 - leg), bcol, 1.8)

	# Vertical Swiss Structural Divider + Crosshair Fiducial
	c.draw_line(Vector2(bay_w, 10), Vector2(bay_w, h - 10), ThemePalette.LINE_CRISP, 1.0)
	c.draw_line(Vector2(bay_w - 5, 34), Vector2(bay_w + 5, 34), _wm_accent * Color(1, 1, 1, 0.78), 1.2)
	c.draw_line(Vector2(bay_w, 29), Vector2(bay_w, 39), _wm_accent * Color(1, 1, 1, 0.78), 1.2)

	# Giant Ghosted DINish Condensed Black Watermark Index Numeral
	var font_p: Font = ThemePalette.font_poster if ThemePalette.font_poster != null else ThemeDB.fallback_font
	c.draw_string(font_p, Vector2(w - 252, 186), _wm_num, HORIZONTAL_ALIGNMENT_RIGHT, 236, 188, Color(_wm_accent.r, _wm_accent.g, _wm_accent.b, 0.068))


func show_card(card: Dictionary, is_foil: bool, allow_craft: bool = true, draft_count: int = 0, craft_to: int = 0) -> void:
	_burn_dialog.hide()
	_burn_quote.clear()
	_draft_count = draft_count
	_craft_to = craft_to
	_card_data = card.duplicate(true)
	_is_foil = is_foil
	_allow_craft = allow_craft
	visible = true
	_refresh_showcase()


func get_card_stage() -> ParallaxCardStage:
	return _card_stage


func close() -> void:
	_burn_dialog.hide()
	_burn_quote.clear()
	visible = false
	_clear_showcase()


func _clear_showcase() -> void:
	# The 3D stage owns a continuously updating viewport, even while hidden.
	for ch in _card_slot.get_children():
		ch.queue_free()
	for ch in _dossier_host.get_children():
		ch.queue_free()
	_card_stage = null


func _refresh_showcase() -> void:
	_clear_showcase()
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
		Vector2(34, 24)
	)
	_card_slot.add_child(_card_stage)

	var owned := ProfileStore.get_owned_count(cid)
	var foils := ProfileStore.get_foil_count(cid)
	var max_c := 1 if bool(_card_data.get("unique", false)) else 3
	var fcost := int(ProfileStore.FOIL_CRAFT_COST.get(rarity, 0))

	# 1. TOP TELEMETRY RIBBON + BARCODE + 2D DATA-MATRIX STAMP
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
	fac_l.text = "%s // T%d" % [CardText.faction_tag(_card_data), int(_card_data.get("tier", 1))]
	ThemePalette.style_expanded_label(fac_l, 9, ThemePalette.BG_CARBON, true)
	fac_pill.add_child(fac_l)

	var rar_txt := "%s · %s" % [rarity.to_upper(), CardText.label(str(_card_data.get("subtype", ctype)))]
	if _is_foil:
		rar_txt += " · ★ SUNPILLAR FOIL"
	var rar_l := Label.new()
	rar_l.text = rar_txt
	rar_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rar_l.clip_text = true
	rar_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	ThemePalette.style_mono_label(rar_l, 9, ThemePalette.SIGNAL_VOLT if _is_foil else ThemePalette.rarity_color(rarity), true)
	top_strip.add_child(rar_l)

	top_strip.add_child(GraphicChrome.make_signal_barcode(cid, ThemePalette.BONE_WHITE * Color(1, 1, 1, 0.72), 62.0, 22.0))
	top_strip.add_child(GraphicChrome.make_data_matrix(cid, ThemePalette.BONE_WHITE * Color(1, 1, 1, 0.88), 24.0))

	# 2. MONUMENTAL UPPERCASE CARD TITLE + CALIBRATED MICRO-RULER DIVIDER
	var title_box := VBoxContainer.new()
	title_box.add_theme_constant_override("separation", 4)
	_dossier_host.add_child(title_box)

	var title_l := Label.new()
	title_l.text = str(_card_data.get("name", "UNKNOWN")).to_upper()
	title_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var title_size := 44
	while title_size > 30 and ThemePalette.font_poster.get_string_size(title_l.text, HORIZONTAL_ALIGNMENT_LEFT, -1, title_size).x > 495.0:
		title_size -= 1
	ThemePalette.style_title_label(title_l, title_size, ThemePalette.BONE_WHITE)
	title_l.remove_theme_color_override("font_shadow_color")
	title_box.add_child(title_l)

	title_box.add_child(GraphicChrome.make_ruler_strip(accent, 10.0, 0.18, true))

	# 3. CONTIGUOUS 4-CELL SWISS SPECIMEN SPECIFICATION GRID (Zero floaty gaps!)
	var spec_frame := PanelContainer.new()
	spec_frame.add_theme_stylebox_override("panel", ThemePalette.make_panel_style(Color(0.036, 0.048, 0.060, 0.96), ThemePalette.LINE_CRISP, 1, 0, 0))
	_dossier_host.add_child(spec_frame)

	var spec_grid := HBoxContainer.new()
	spec_grid.add_theme_constant_override("separation", 0)
	spec_frame.add_child(spec_grid)
	spec_grid.add_child(_make_spec_cell("01", "WARDECK", "HQ" if ctype == "hq" else "%02d PTS" % pts, accent, 0.95, accent))
	spec_grid.add_child(_make_vrule())
	spec_grid.add_child(_make_spec_cell("02", "DEPLOY COST", CardDB.format_cost(_card_data.get("cost", {})), ThemePalette.BONE_WHITE, 1.25, accent))
	spec_grid.add_child(_make_vrule())
	spec_grid.add_child(_make_spec_cell("03", "TIMING", CardText.action_label(_card_data), ThemePalette.BONE_WHITE, 1.15, accent))
	spec_grid.add_child(_make_vrule())
	spec_grid.add_child(_make_spec_cell("04", "ARCHIVE", "%d/%d · ★%d" % [owned, max_c, foils], ThemePalette.TEXT_MUTED, 1.0, accent))

	# 4. CONTIGUOUS 5-CELL BRUTALIST COMBAT MATRIX OR INDUSTRIAL DIRECTIVE PLATE
	if ctype in ["unit", "hero", "facility", "hq"]:
		var stat_frame := PanelContainer.new()
		stat_frame.add_theme_stylebox_override("panel", ThemePalette.make_panel_style(Color(0.030, 0.040, 0.050, 0.98), ThemePalette.LINE_CRISP, 1, 0, 0))
		_dossier_host.add_child(stat_frame)
		var stat_hb := HBoxContainer.new()
		stat_hb.add_theme_constant_override("separation", 0)
		stat_frame.add_child(stat_hb)
		var hp_label := "HP / %d" % int(_card_data.max_hp) if _card_data.has("max_hp") else "HP"
		var specs := [
			["A1", "ATK DICE", int(_card_data.get("attack", 0)), 5.0, ThemePalette.SIGNAL_RED],
			["A2", "DEF DICE", int(_card_data.get("defense", 0)), 5.0, ThemePalette.SIGNAL_CYAN],
			["A3", hp_label, int(_card_data.get("hp", 0)), 8.0, ThemePalette.SIGNAL_VOLT],
			["A4", "RNG", int(_card_data.get("range", 1)), 6.0, ThemePalette.SIGNAL_AMBER],
			["A5", "MOV", int(_card_data.get("move", 0)), 4.0, ThemePalette.BONE_WHITE],
		]
		for si in range(specs.size()):
			var s: Array = specs[si]
			stat_hb.add_child(_make_big_stat_cell(str(s[0]), str(s[1]), int(s[2]), float(s[3]), s[4]))
			if si < specs.size() - 1:
				stat_hb.add_child(_make_vrule())
	else:
		var dir_panel := PanelContainer.new()
		var d_sb := StyleBoxFlat.new()
		d_sb.bg_color = Color(0.042, 0.046, 0.052, 0.98)
		d_sb.border_color = ThemePalette.LINE_CRISP
		d_sb.set_border_width_all(1)
		d_sb.set_content_margin_all(0)
		dir_panel.add_theme_stylebox_override("panel", d_sb)
		_dossier_host.add_child(dir_panel)

		var d_vb := VBoxContainer.new()
		d_vb.add_theme_constant_override("separation", 0)
		dir_panel.add_child(d_vb)

		# Solid inverted top header slab inside Directive Plate (Pure SL24 Industrial White + Jet Carbon ink!)
		var dh_p := PanelContainer.new()
		var dhsb := StyleBoxFlat.new()
		dhsb.bg_color = ThemePalette.BONE_WHITE
		dhsb.content_margin_left = 12
		dhsb.content_margin_right = 12
		dhsb.content_margin_top = 4
		dhsb.content_margin_bottom = 4
		dh_p.add_theme_stylebox_override("panel", dhsb)
		d_vb.add_child(dh_p)

		var d_tag := Label.new()
		d_tag.text = "FIELD MODIFICATION" if ctype == "tech" else "WHEN TO PLAY"
		ThemePalette.style_mono_label(d_tag, 9, ThemePalette.BG_CARBON, true)
		dh_p.add_child(d_tag)

		var body_pad := MarginContainer.new()
		body_pad.add_theme_constant_override("margin_left", 14)
		body_pad.add_theme_constant_override("margin_right", 14)
		body_pad.add_theme_constant_override("margin_top", 12)
		body_pad.add_theme_constant_override("margin_bottom", 12)
		d_vb.add_child(body_pad)

		var d_val := Label.new()
		d_val.text = CardText.body(_card_data, true)
		d_val.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		ThemePalette.style_grotesk_label(d_val, 16, ThemePalette.BONE_WHITE, true)
		body_pad.add_child(d_val)

		var d_foot := ColorRect.new()
		d_foot.custom_minimum_size = Vector2(0, 3)
		d_foot.color = accent
		d_vb.add_child(d_foot)

	_add_rules(accent)

	var flex_sp := Control.new()
	flex_sp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_dossier_host.add_child(flex_sp)

	var serial_str := "JM-%s-%s // VESPERA-IV ARCHIVE // %s" % [
		fid.substr(0, 3).to_upper(), _wm_num,
		"SUNPILLAR FOIL" if _is_foil else "FIELD ISSUE"
	]
	if _allow_craft:
		var source := Label.new()
		source.text = _source_hint(cid, ctype)
		source.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		ThemePalette.style_mono_label(source, 10, ThemePalette.TEXT_MUTED)
		_dossier_host.add_child(source)

	_stock_actions.visible = _allow_craft and ctype != "hq"
	_stock_label.text = "MOVE CURSOR TO TILT  //  3D PARALLAX STAGE"
	_stock_label.remove_theme_color_override("font_color")
	if _stock_actions.visible:
		var balance := ProfileStore.get_shard_count(rarity)
		var cost := ProfileStore.SHARDS_PER_CARD
		_stock_label.text = "%s SHARDS  %d  ·  %d PER COPY" % [rarity.to_upper(), balance, cost]
		_stock_label.add_theme_color_override("font_color", ThemePalette.rarity_color(rarity))
		ThemePalette.apply_button_theme(_craft_btn, ThemePalette.rarity_color(rarity))
		_craft_btn.add_theme_font_size_override("font_size", 13)
		_craft_btn.text = "FULL PLAYSET" if owned >= max_c else "CRAFT · %d SHARDS" % cost
		_craft_btn.disabled = owned >= max_c or balance < cost
		_craft_btn.tooltip_text = "Burn spare %s copies for %s shards. Extra pulls beyond the playset limit burn automatically." % [
			rarity.capitalize(), rarity.capitalize()]
		# A filtered list can disappear while this card is open. Keep its
		# original goal until the player leaves the inspector.
		if _craft_to > 0:
			_stock_label.text = "%s SHARDS  %d  ·  COPIES  %d/%d" % [rarity.to_upper(), balance, owned, _craft_to]
			if owned >= _craft_to:
				_craft_btn.text = "ENOUGH COPIES"
				_craft_btn.disabled = true
				_craft_btn.tooltip_text = "Close this card and use the regular catalog to craft extra copies."
		_burn_btn.disabled = owned < 2
		_burn_btn.text = "BURN SPARE · +1 SHARD" if owned >= 2 else "NO SPARE COPY"
		_burn_btn.tooltip_text = "Review the return before burning. You always keep your last copy."

	_foil_btn.visible = _allow_craft
	_footer_serial_lbl.visible = not _allow_craft
	_footer_serial_lbl.text = "SERIAL // " + serial_str
	if _allow_craft:
		if foils >= owned:
			_foil_btn.disabled = true
			_foil_btn.text = "OWN A CARD TO UPGRADE" if owned == 0 else "ALL OWNED COPIES ARE FOIL"
		else:
			_foil_btn.disabled = int(ProfileStore.data.scrap) < fcost
			_foil_btn.text = "★ MAKE FOIL · %d SCRAP (%d AVAIL)" % [fcost, int(ProfileStore.data.scrap)]
		_foil_btn.tooltip_text = "Cosmetic upgrade of one owned copy. Your playable count stays the same."


func _source_hint(card_id: String, kind: String) -> String:
	if kind == "hq":
		return "HQ  //  Included with every starting collection"
	var mixed := 0.0
	var best := 0.0
	var best_name := ""
	for pack: Dictionary in ProfileStore.PACK_CATALOG:
		var chance := ProfileStore.card_pack_chance(card_id, pack)
		if pack.faction == "":
			mixed = chance
		elif chance > best:
			best = chance
			best_name = pack.name
	var source := "PER PACK  ·  Includes regular and foil copies\nMixed %.2f%%" % (mixed * 100.0)
	if best > mixed:
		source += "  ·  %s %.2f%%" % [best_name, best * 100.0]
	return source


func _make_vrule() -> ColorRect:
	var s := ColorRect.new()
	s.custom_minimum_size = Vector2(1, 0)
	s.size_flags_vertical = Control.SIZE_EXPAND_FILL
	s.color = ThemePalette.LINE_CRISP
	return s


func _make_spec_cell(idx: String, tag: String, val: String, val_col: Color, stretch: float = 1.0, idx_col: Color = ThemePalette.SIGNAL_VOLT) -> Control:
	var m := MarginContainer.new()
	m.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	m.size_flags_stretch_ratio = stretch
	m.add_theme_constant_override("margin_left", 9)
	m.add_theme_constant_override("margin_right", 9)
	m.add_theme_constant_override("margin_top", 6)
	m.add_theme_constant_override("margin_bottom", 6)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 2)
	m.add_child(vb)

	var top_hb := HBoxContainer.new()
	top_hb.add_theme_constant_override("separation", 4)
	vb.add_child(top_hb)
	var il := Label.new()
	il.text = idx
	ThemePalette.style_mono_label(il, 7, idx_col, true)
	top_hb.add_child(il)
	var tl := Label.new()
	tl.text = tag
	ThemePalette.style_mono_label(tl, 7, ThemePalette.TEXT_MUTED, true)
	top_hb.add_child(tl)

	var vl := Label.new()
	vl.text = val
	vl.clip_text = true
	vl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	ThemePalette.style_header_label(vl, 14 if val.length() > 10 else 18, val_col)
	vb.add_child(vl)
	return m


func _make_big_stat_cell(idx: String, tag: String, val: int, max_ref: float, accent: Color) -> Control:
	var vb_root := VBoxContainer.new()
	vb_root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb_root.add_theme_constant_override("separation", 0)

	var cap := ColorRect.new()
	cap.custom_minimum_size = Vector2(0, 3)
	cap.color = accent
	vb_root.add_child(cap)

	var m := MarginContainer.new()
	m.size_flags_vertical = Control.SIZE_EXPAND_FILL
	m.add_theme_constant_override("margin_left", 8)
	m.add_theme_constant_override("margin_right", 8)
	m.add_theme_constant_override("margin_top", 5)
	m.add_theme_constant_override("margin_bottom", 6)
	vb_root.add_child(m)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 2)
	m.add_child(vb)

	var hdr := HBoxContainer.new()
	vb.add_child(hdr)
	var tl := Label.new()
	tl.text = tag
	tl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ThemePalette.style_mono_label(tl, 9, accent, true)
	hdr.add_child(tl)
	var il := Label.new()
	il.text = idx
	ThemePalette.style_mono_label(il, 7, ThemePalette.TEXT_FAINT)
	hdr.add_child(il)

	var vl := Label.new()
	vl.text = "%02d" % val
	vl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	ThemePalette.style_title_label(vl, 34, ThemePalette.BONE_WHITE)
	vl.remove_theme_color_override("font_shadow_color")
	vb.add_child(vl)

	# Normalized Mini Horizontal Bar (XCR1 data telemetry cue!)
	var ratio := clampf(float(val) / maxf(1.0, max_ref), 0.0, 1.0)
	var bar := Control.new()
	bar.custom_minimum_size = Vector2(0, 4)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.draw.connect(func():
		var w := bar.size.x
		bar.draw_rect(Rect2(0, 0, w, 4), Color(0.08, 0.11, 0.13, 0.95), true)
		if ratio > 0.0:
			bar.draw_rect(Rect2(0, 0, maxf(3.0, w * ratio), 4), accent, true)
	)
	vb.add_child(bar)
	return vb_root


func _add_rules(accent: Color) -> void:
	var rules := {}
	var gear := CardText.equipment(_card_data)
	if not gear.is_empty():
		rules["EQUIPPED"] = gear
	for shield in CombatResolver.SINGLE_USE_SHIELDS:
		if _card_data.get(shield + "_spent", false):
			rules[CardText.label(shield) + " SPENT"] = "This shield has broken. Equipment stats still apply."
	if MatchEngine.is_indirect_artillery_unit(_card_data):
		rules["INDIRECT FIRE"] = "Fire over cover at spotted ground targets %d–%d hexes away. Cannot hit aircraft or adjacent units. Firing smoke uses this round’s attack." % [MatchEngine.ARTILLERY_MIN_RANGE, int(_card_data.range)]
	var capacity := int(_card_data.get("transport_capacity", 0))
	if capacity > 0:
		rules["CARRIER · %d" % capacity] = "Carry up to %d troop%s. Move adjacent troops aboard or deploy them directly into a supplied carrier." % [capacity, "" if capacity == 1 else "s"]
	if _card_data.get("card_type") == "facility":
		var kind := str(_card_data.get("facility_kind", ""))
		rules[CardText.label(kind)] = CardText.facility_rule(_card_data, true) + " Supply range %d." % int(_card_data.get("supply_range", 0))
	var abilities: Array = _card_data.get("abilities", [])
	if _card_data.has("effect"):
		abilities = _card_data.effect.get("token", {}).get("abilities", [])
		var rule := CardText.effect_rule(_card_data)
		if not rule.is_empty():
			rules["RESOLUTION"] = rule
	if _card_data.get("card_type") in ["unit", "hero", "hq"] and _card_data.get("supply_range", 0) > 0:
		var supply := int(_card_data.supply_range)
		rules["SUPPLY"] = "Provides supply within %d %s." % [supply, "hex" if supply == 1 else "hexes"]
		if _card_data.card_type != "hq":
			rules["SUPPLY"] += " Cargo capacity is %d." % capacity
	if _card_data.get("card_type") == "tech":
		abilities = _card_data.get("bonuses", {}).get("abilities", [])
		rules["ATTACHMENT"] = "Select a friendly army to equip its unit immediately. A lone hero can equip it too. A Lab or Scientist allows extra Tech orders."
	for keyword in abilities:
		if keyword == "tactic_supply" and _card_data.get("facility_kind") == "college":
			continue
		rules[CardText.label(keyword)] = CardText.ABILITIES[keyword]

	var detail := Label.new()
	detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ThemePalette.style_grotesk_label(detail, 15, ThemePalette.BONE_WHITE)
	if not rules.is_empty():
		var row := HFlowContainer.new()
		row.add_theme_constant_override("h_separation", 5)
		row.add_theme_constant_override("v_separation", 4)
		_dossier_host.add_child(row)
		var group := ButtonGroup.new()
		for key in rules:
			var chip := Button.new()
			chip.text = key
			chip.toggle_mode = true
			chip.button_group = group
			ThemePalette.apply_button_theme(chip, accent)
			chip.add_theme_font_size_override("font_size", 12)
			chip.add_theme_font_override("font", ThemePalette.font_card_title)
			chip.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
			var show_rule := _show_rule.bind(chip, detail, str(rules[key]))
			chip.mouse_entered.connect(show_rule)
			chip.focus_entered.connect(show_rule)
			chip.pressed.connect(show_rule)
			row.add_child(chip)
			if row.get_child_count() == 1:
				show_rule.call()
	else:
		var flavor := str(_card_data.get("flavor", ""))
		if flavor.is_empty():
			detail.free()
			return
		detail.text = "“%s”" % flavor
	var panel := PanelContainer.new()
	var box := ThemePalette.make_panel_style(ThemePalette.GRAPHITE_CELL, accent, 0, 0, 10)
	box.border_width_left = 3
	panel.add_theme_stylebox_override("panel", box)
	panel.add_child(detail)
	_dossier_host.add_child(panel)


func _show_rule(chip: Button, detail: Label, explanation: String) -> void:
	chip.button_pressed = true
	detail.text = explanation


func _on_craft() -> void:
	if _stock_actions.is_visible_in_tree() and not _craft_btn.disabled:
		_finish_change(ProfileStore.craft_card(_card_data.id))


func review_duplicate(card: Dictionary, is_foil: bool, draft_count: int) -> void:
	show_card(card, is_foil, true, draft_count)
	_on_request_burn()


func _on_request_burn() -> void:
	if not _stock_actions.is_visible_in_tree() or _burn_dialog.visible:
		return
	_burn_quote = ProfileStore.burn_quote(_card_data.id)
	if _burn_quote.is_empty():
		return
	var quote := _burn_quote
	var lines: Array[String] = [
		"%s  ·  %s copy  ·  %d → %d owned" % [
			_card_data.name, "Foil" if quote.foil else "Regular", quote.owned, int(quote.owned) - 1],
		"Receive 1 %s shard and %d Scrap. This cannot be undone." % [str(quote.rarity).capitalize(), quote.scrap],
	]
	if int(quote.affected) > 0:
		lines.append("%d saved %s will be short of this card." % [quote.affected, "deck" if quote.affected == 1 else "decks"])
	if _draft_count >= int(quote.owned):
		lines.append("The open deck needs %d copies. Replace this copy or edit the deck before playing." % _draft_count)
	_burn_dialog.warning.text = "\n\n".join(lines)
	_burn_dialog.open()


func _on_confirm_burn() -> void:
	if _stock_actions.is_visible_in_tree() and _burn_quote.get("id") == _card_data.id:
		var result := ProfileStore.burn_duplicate(_burn_quote)
		_burn_quote.clear()
		_finish_change(result)


func _on_craft_foil() -> void:
	if _foil_btn.is_visible_in_tree() and not _foil_btn.disabled:
		_finish_change(ProfileStore.craft_foil_card(_card_data.id))


func _finish_change(result: Dictionary) -> void:
	if result.ok:
		NoirAudio.play_sfx("pack")
		_is_foil = ProfileStore.get_foil_count(_card_data.id) > 0
		_refresh_showcase()
	else:
		NoirAudio.play_sfx("error")
		_stock_label.text = str(result.error)
		_stock_label.add_theme_color_override("font_color", ThemePalette.SIGNAL_RED)
