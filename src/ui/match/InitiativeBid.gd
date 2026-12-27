extends Control

const Chrome = preload("res://src/ui/match/MatchChrome.gd")

signal allocation_changed

var _state: Dictionary = {}
var values := {"manpower": 0, "alloy": 0, "juice": 0, "resin": 0}
var _bid_round_pill: Label
var _bid_summary_lbl: Label
var _bid_wm_ctrl: Control
var _bid_dice_meter: Control
var _bid_base_dice: int = 4
var _bid_total_dice: int = 4
var _bid_card_val_lbls: Dictionary = {}
var _bid_card_avail_lbls: Dictionary = {}
var _bid_card_bars: Dictionary = {}
var _bid_card_minus: Dictionary = {}
var _bid_card_plus: Dictionary = {}
var _bid_submit_btn: Button
var _bid_reset_btn: Button


func _ready() -> void:
	Chrome.cover_board(self, 20)
	var dim := ColorRect.new()
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.015, 0.024, 0.034, 0.78)
	add_child(dim)

	var wrap := CenterContainer.new()
	wrap.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(wrap)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(656, 404)
	panel.add_theme_stylebox_override("panel", ThemePalette.make_panel_style(ThemePalette.BG_CARBON, ThemePalette.LINE_BRIGHT, 1, 0, 0))
	wrap.add_child(panel)

	var frame_root := Control.new()
	frame_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	frame_root.clip_contents = true
	panel.add_child(frame_root)

	var top_bar := ColorRect.new()
	top_bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top_bar.offset_bottom = 4
	top_bar.color = ThemePalette.SIGNAL_VOLT
	top_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame_root.add_child(top_bar)

	# Giant Ghosted Watermarked Live Dice Count (Architectural Watermark)
	_bid_wm_ctrl = Control.new()
	_bid_wm_ctrl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_bid_wm_ctrl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bid_wm_ctrl.draw.connect(func():
		var fp: Font = ThemePalette.font_poster if ThemePalette.font_poster != null else ThemeDB.fallback_font
		var txt := "%02d" % _bid_total_dice
		_bid_wm_ctrl.draw_string(fp, Vector2(_bid_wm_ctrl.size.x - 200, 140), txt, HORIZONTAL_ALIGNMENT_RIGHT, 186, 144, Color(ThemePalette.SIGNAL_VOLT.r, ThemePalette.SIGNAL_VOLT.g, ThemePalette.SIGNAL_VOLT.b, 0.065))
	)
	frame_root.add_child(_bid_wm_ctrl)

	var pad := MarginContainer.new()
	pad.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	pad.add_theme_constant_override("margin_left", 22)
	pad.add_theme_constant_override("margin_right", 22)
	pad.add_theme_constant_override("margin_top", 16)
	pad.add_theme_constant_override("margin_bottom", 14)
	frame_root.add_child(pad)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 9)
	pad.add_child(vb)

	var rib := HBoxContainer.new()
	rib.add_theme_constant_override("separation", 8)
	rib.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_child(rib)

	var r_pill := PanelContainer.new()
	var rp_sb := StyleBoxFlat.new()
	rp_sb.bg_color = ThemePalette.SIGNAL_VOLT
	rp_sb.content_margin_left = 7
	rp_sb.content_margin_right = 7
	rp_sb.content_margin_top = 2
	rp_sb.content_margin_bottom = 2
	r_pill.add_theme_stylebox_override("panel", rp_sb)
	rib.add_child(r_pill)

	_bid_round_pill = Label.new()
	_bid_round_pill.text = "R01 // SEALED BID"
	ThemePalette.style_expanded_label(_bid_round_pill, 9, ThemePalette.BG_CARBON, true)
	r_pill.add_child(_bid_round_pill)

	var rib_sp := Control.new()
	rib_sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rib.add_child(rib_sp)

	rib.add_child(GraphicChrome.make_signal_barcode("INITIATIVE_BID_JM", ThemePalette.BONE_WHITE * Color(1, 1, 1, 0.28), 54.0, 16.0))
	rib.add_child(GraphicChrome.make_data_matrix("INIT_BID_SL24", ThemePalette.BONE_WHITE * Color(1, 1, 1, 0.34), 18.0))

	var title_vb := VBoxContainer.new()
	title_vb.add_theme_constant_override("separation", 4)
	vb.add_child(title_vb)

	var title_l := Label.new()
	title_l.text = "SECRET INITIATIVE BIDDING"
	ThemePalette.style_title_label(title_l, 34, ThemePalette.BONE_WHITE)
	title_l.remove_theme_color_override("font_shadow_color")
	title_vb.add_child(title_l)

	title_vb.add_child(GraphicChrome.make_ruler_strip(ThemePalette.SIGNAL_VOLT, 8.0, 0.50, true))

	var chips_hb := HBoxContainer.new()
	chips_hb.add_theme_constant_override("separation", 6)
	vb.add_child(chips_hb)
	chips_hb.add_child(_make_bid_rule_chip("WINNER", "OPENS OPERATIONS", ThemePalette.SIGNAL_VOLT))
	chips_hb.add_child(_make_bid_rule_chip("TURNS", "ONE ORDER EACH", ThemePalette.BONE_WHITE))
	chips_hb.add_child(_make_bid_rule_chip("DIE COST", "1·1·2·2·3 RES (SPENT)", ThemePalette.SIGNAL_VOLT))

	# Live tactile 8-slot initiative dice pool meter
	var meter_panel := PanelContainer.new()
	meter_panel.add_theme_stylebox_override("panel", ThemePalette.make_panel_style(Color(0.04, 0.055, 0.07, 0.96), ThemePalette.LINE_CRISP, 1, 0, 8))
	vb.add_child(meter_panel)

	var meter_hb := HBoxContainer.new()
	meter_hb.add_theme_constant_override("separation", 10)
	meter_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	meter_panel.add_child(meter_hb)

	var meter_left := VBoxContainer.new()
	meter_left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	meter_left.add_theme_constant_override("separation", 4)
	meter_hb.add_child(meter_left)

	_bid_summary_lbl = Label.new()
	_bid_summary_lbl.text = "DICE POOL  //  04 BASE + 00 BONUS"
	ThemePalette.style_mono_label(_bid_summary_lbl, 9, ThemePalette.TEXT_MUTED, true)
	meter_left.add_child(_bid_summary_lbl)

	_bid_dice_meter = Control.new()
	_bid_dice_meter.custom_minimum_size = Vector2(400, 26)
	_bid_dice_meter.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bid_dice_meter.draw.connect(_draw_bid_dice_meter)
	meter_left.add_child(_bid_dice_meter)

	# 4-column modular tactical resource allocator cards
	var grid_hb := HBoxContainer.new()
	grid_hb.size_flags_vertical = Control.SIZE_EXPAND_FILL
	grid_hb.add_theme_constant_override("separation", 8)
	vb.add_child(grid_hb)

	_bid_card_val_lbls.clear()
	_bid_card_avail_lbls.clear()
	_bid_card_bars.clear()
	_bid_card_minus.clear()
	_bid_card_plus.clear()

	for rk in ["manpower", "alloy", "juice", "resin"]:
		var rcol: Color = ThemePalette.RESOURCE_COLORS[rk]
		var rshort := str(ThemePalette.RESOURCE_SHORT[rk])
		var rkey: String = rk

		var card := PanelContainer.new()
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var csb := StyleBoxFlat.new()
		csb.bg_color = Color(0.045, 0.06, 0.075, 0.96)
		csb.border_color = rcol * Color(1, 1, 1, 0.55)
		csb.set_border_width_all(1)
		csb.border_width_top = 3
		csb.set_content_margin_all(8)
		card.add_theme_stylebox_override("panel", csb)
		grid_hb.add_child(card)

		var cvb := VBoxContainer.new()
		cvb.add_theme_constant_override("separation", 4)
		card.add_child(cvb)

		var chdr := HBoxContainer.new()
		cvb.add_child(chdr)
		var code_l := Label.new()
		code_l.text = rshort
		code_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ThemePalette.style_expanded_label(code_l, 11, rcol, true)
		chdr.add_child(code_l)

		var avail_l := Label.new()
		avail_l.text = "STK 00"
		ThemePalette.style_mono_label(avail_l, 9, ThemePalette.TEXT_MUTED)
		_bid_card_avail_lbls[rk] = avail_l
		chdr.add_child(avail_l)

		var name_l := Label.new()
		name_l.text = rk.to_upper()
		ThemePalette.style_mono_label(name_l, 8, ThemePalette.TEXT_FAINT)
		cvb.add_child(name_l)

		var val_l := Label.new()
		val_l.text = "00"
		val_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		ThemePalette.style_title_label(val_l, 36, ThemePalette.TEXT_FAINT)
		_bid_card_val_lbls[rk] = val_l
		cvb.add_child(val_l)

		# Segmented Stock Indicator Bar
		var sbar := Control.new()
		sbar.custom_minimum_size = Vector2(0, 7)
		sbar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sbar.draw.connect(_draw_bid_stock_bar.bind(rkey, sbar, rcol))
		_bid_card_bars[rk] = sbar
		cvb.add_child(sbar)

		# Full-Width Split [ − ] / [ + ] Controls
		var b_hb := HBoxContainer.new()
		b_hb.add_theme_constant_override("separation", 4)
		cvb.add_child(b_hb)

		var minus := Button.new()
		minus.text = "−"
		minus.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		minus.custom_minimum_size = Vector2(0, 26)
		ThemePalette.apply_button_theme(minus, ThemePalette.LINE_BRIGHT)
		minus.add_theme_font_size_override("font_size", 14)
		minus.pressed.connect(func():
			NoirAudio.play_sfx("click")
			values[rkey] = maxi(0, int(values[rkey]) - 1)
			_refresh_bid_modal()
		)
		_bid_card_minus[rk] = minus
		b_hb.add_child(minus)

		var plus := Button.new()
		plus.text = "+"
		plus.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		plus.custom_minimum_size = Vector2(0, 26)
		ThemePalette.apply_button_theme(plus, rcol)
		plus.add_theme_font_size_override("font_size", 14)
		plus.pressed.connect(func():
			NoirAudio.play_sfx("click")
			try_increment(rkey)
		)
		_bid_card_plus[rk] = plus
		b_hb.add_child(plus)

	var bot_hb := HBoxContainer.new()
	bot_hb.add_theme_constant_override("separation", 8)
	vb.add_child(bot_hb)

	_bid_reset_btn = Button.new()
	_bid_reset_btn.text = "RESET"
	_bid_reset_btn.custom_minimum_size = Vector2(92, 38)
	ThemePalette.apply_button_theme(_bid_reset_btn, ThemePalette.TEXT_MUTED)
	_bid_reset_btn.add_theme_font_size_override("font_size", 12)
	_bid_reset_btn.pressed.connect(func():
		NoirAudio.play_sfx("click")
		values = {"manpower": 0, "alloy": 0, "juice": 0, "resin": 0}
		_refresh_bid_modal()
	)
	bot_hb.add_child(_bid_reset_btn)

	_bid_submit_btn = Button.new()
	_bid_submit_btn.text = "LOCK SECRET BID  //  04 DICE"
	_bid_submit_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bid_submit_btn.custom_minimum_size = Vector2(0, 38)
	ThemePalette.apply_solid_cta_button(_bid_submit_btn, ThemePalette.SIGNAL_VOLT)
	_bid_submit_btn.add_theme_font_size_override("font_size", 17)
	_bid_submit_btn.pressed.connect(func():
		NoirAudio.play_sfx("deploy")
		NetworkManager.send_match_action({"type": "BID_INITIATIVE", "bid": values.duplicate(true)})
	)
	bot_hb.add_child(_bid_submit_btn)


func _make_bid_rule_chip(tag: String, val: String, accent: Color) -> PanelContainer:
	var p := PanelContainer.new()
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.04, 0.055, 0.068, 0.92)
	sb.border_color = accent * Color(1, 1, 1, 0.45)
	sb.set_border_width_all(1)
	sb.border_width_left = 3
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	p.add_theme_stylebox_override("panel", sb)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 6)
	p.add_child(hb)
	var tl := Label.new()
	tl.text = tag
	ThemePalette.style_mono_label(tl, 8, accent, true)
	hb.add_child(tl)
	var vl := Label.new()
	vl.text = val
	vl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	ThemePalette.style_mono_label(vl, 9, ThemePalette.BONE_WHITE)
	hb.add_child(vl)
	return p


func _draw_bid_dice_meter() -> void:
	var c := _bid_dice_meter
	var w := c.size.x
	var h := c.size.y
	if w < 80.0:
		return
	var max_d := MatchEngine.MAX_INITIATIVE_DICE
	var readout_w := 84.0
	var slots_w := w - readout_w - 10.0
	var gap := 6.0
	var sw := (slots_w - gap * float(max_d - 1)) / float(max_d)
	var fd: Font = ThemePalette.font_display if ThemePalette.font_display != null else ThemeDB.fallback_font
	var fp: Font = ThemePalette.font_poster if ThemePalette.font_poster != null else ThemeDB.fallback_font

	for i in range(max_d):
		var rx := float(i) * (sw + gap)
		var rect := Rect2(rx, 2.0, sw, h - 4.0)
		if i < _bid_base_dice:
			# Base coalition die: archival Bone White block
			c.draw_rect(rect, ThemePalette.BONE_WHITE, true)
			c.draw_string(fd, Vector2(rx, h - 7.0), "%02d" % (i + 1), HORIZONTAL_ALIGNMENT_CENTER, int(sw), 14, ThemePalette.BG_CARBON)
		elif i < _bid_total_dice:
			c.draw_rect(rect, ThemePalette.SIGNAL_VOLT, true)
			c.draw_string(fd, Vector2(rx, h - 7.0), "+%d" % (i - _bid_base_dice + 1), HORIZONTAL_ALIGNMENT_CENTER, int(sw), 14, ThemePalette.BG_CARBON)
		else:
			var bonus_slot := i - _bid_base_dice
			var slot_cost: int = int(MatchEngine.INITIATIVE_DIE_COSTS[mini(maxi(0, bonus_slot), MatchEngine.INITIATIVE_DIE_COSTS.size() - 1)])
			c.draw_rect(rect, Color(0.03, 0.04, 0.05, 0.9), true)
			c.draw_rect(rect, ThemePalette.LINE_CRISP, false, 1.0)
			c.draw_string(fd, Vector2(rx, h - 7.0), "%dR" % slot_cost, HORIZONTAL_ALIGNMENT_CENTER, int(sw), 11, ThemePalette.TEXT_FAINT)

	var rx_end := w - readout_w
	c.draw_string(fp, Vector2(rx_end, h - 2.0), "%02d/%02d" % [_bid_total_dice, max_d], HORIZONTAL_ALIGNMENT_RIGHT, int(readout_w), 28, ThemePalette.SIGNAL_VOLT if _bid_total_dice > _bid_base_dice else ThemePalette.BONE_WHITE)


func _draw_bid_stock_bar(rk: String, ctrl: Control, col: Color) -> void:
	if _state.is_empty():
		return
	var viewer := int(_state.get("viewer", 0))
	var avail := int(_state["players"][viewer]["resources"].get(rk, 0))
	var bid := int(values.get(rk, 0))
	var w := ctrl.size.x
	var h := ctrl.size.y
	var slots := maxi(1, mini(8, avail))
	var gap := 2.0
	var sw := (w - gap * float(slots - 1)) / float(slots)
	if avail <= 0:
		ctrl.draw_rect(Rect2(0, 1, w, h - 2), ThemePalette.LINE_FAINT, false, 1.0)
		return
	for i in range(slots):
		var rx := float(i) * (sw + gap)
		var rect := Rect2(rx, 1.0, sw, h - 2.0)
		if i < bid:
			ctrl.draw_rect(rect, ThemePalette.SIGNAL_VOLT, true)
		else:
			ctrl.draw_rect(rect, col * Color(1, 1, 1, 0.32), true)


func refresh(state: Dictionary) -> void:
	if int(state["round"]) != int(_state.get("round", 0)):
		values = {"manpower": 0, "alloy": 0, "juice": 0, "resin": 0}
	_state = state
	visible = state["phase"] == "initiative_bid"
	if visible:
		_refresh_bid_modal()


func tutorial_target(kind: String, resource: String) -> Control:
	match kind:
		"bid_plus":
			return _bid_card_plus.get(resource)
		"bid_submit":
			return _bid_submit_btn
		"bid_reset":
			return _bid_reset_btn
	return null


func try_increment(rk: String) -> void:
	var viewer := int(_state["viewer"])
	var me: Dictionary = _state["players"][viewer]
	var base := 4 if me["factions"].size() == 1 else 3
	var sum := int(values["manpower"]) + int(values["alloy"]) + int(values["juice"]) + int(values["resin"])
	if sum >= MatchEngine.initiative_max_spend(base):
		return
	if int(values[rk]) + 1 <= int(me["resources"][rk]):
		values[rk] = int(values[rk]) + 1
	_refresh_bid_modal()


func _refresh_bid_modal() -> void:
	var viewer := int(_state["viewer"])
	var me: Dictionary = _state["players"][viewer]
	var base := 4 if me["factions"].size() == 1 else 3
	var spent := 0
	var submitted := bool(me.get("bid_submitted", false))

	for rk in ["manpower", "alloy", "juice", "resin"]:
		spent += int(values[rk])

	var prog := MatchEngine.initiative_bid_progress(spent, base)
	var extra := int(prog["bonus_dice"])
	var max_spend := int(prog["max_spend"])

	_bid_base_dice = base
	_bid_total_dice = mini(MatchEngine.MAX_INITIATIVE_DICE, base + extra)
	_bid_round_pill.text = "R%02d // SEALED BID" % int(_state.get("round", 1))

	for rk in ["manpower", "alloy", "juice", "resin"]:
		var b := int(values[rk])
		var avail := int(me["resources"].get(rk, 0))
		var rcol: Color = ThemePalette.RESOURCE_COLORS[rk]
		var vl: Label = _bid_card_val_lbls[rk]
		vl.text = "%02d" % b
		vl.add_theme_color_override("font_color", ThemePalette.SIGNAL_VOLT if b > 0 else ThemePalette.TEXT_FAINT)
		var al: Label = _bid_card_avail_lbls[rk]
		al.text = "STK %02d" % avail
		al.add_theme_color_override("font_color", rcol.lightened(0.15) if avail > 0 else ThemePalette.TEXT_FAINT)
		var mb: Button = _bid_card_minus[rk]
		mb.disabled = submitted or b <= 0
		var pb: Button = _bid_card_plus[rk]
		pb.disabled = submitted or b >= avail or spent >= max_spend
		var bar: Control = _bid_card_bars[rk]
		bar.queue_redraw()

	_bid_reset_btn.disabled = submitted or spent == 0
	_bid_submit_btn.disabled = submitted
	allocation_changed.emit()
	if submitted:
		_bid_summary_lbl.text = "SEALED BID TRANSMITTED  //  AWAITING OPPONENT"
		_bid_summary_lbl.add_theme_color_override("font_color", ThemePalette.TEXT_MUTED)
		_bid_submit_btn.text = "BID LOCKED  //  %02d DICE" % _bid_total_dice
	else:
		if bool(prog["at_cap"]):
			_bid_summary_lbl.text = "INITIATIVE POOL  //  %02d BASE + %02d BID (MAX %02d)  ·  SPENT %d RES" % [base, extra, MatchEngine.MAX_INITIATIVE_DICE, spent]
			_bid_summary_lbl.add_theme_color_override("font_color", ThemePalette.SIGNAL_VOLT)
		elif int(prog["partial"]) > 0:
			_bid_summary_lbl.text = "%02d BASE + %02d BID  ·  SPENT %d RES  ·  ADD +%d MORE RES FOR NEXT DIE!" % [base, extra, spent, int(prog["needed_for_next"])]
			_bid_summary_lbl.add_theme_color_override("font_color", ThemePalette.SIGNAL_AMBER)
		else:
			_bid_summary_lbl.text = "%02d BASE + %02d BID (MAX %02d)  ·  SPENT %d RES  ·  NEXT DIE: %d RES" % [base, extra, MatchEngine.MAX_INITIATIVE_DICE, spent, int(prog["next_cost"])]
			_bid_summary_lbl.add_theme_color_override("font_color", ThemePalette.TEXT_MUTED)
		_bid_submit_btn.text = "LOCK SECRET BID  //  %02d DICE (%d RES)" % [_bid_total_dice, spent] if spent > 0 else ("LOCK SECRET BID  //  %02d DICE" % _bid_total_dice)
	_bid_dice_meter.queue_redraw()
	_bid_wm_ctrl.queue_redraw()
