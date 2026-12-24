class_name MatchView
extends Control

## Full playable tactical match screen: Hex Board, Hand Tray, Inspector, Tactical Combat Log,
## Secret Initiative Bidding Modal, Front/Back Row Combat Priority Modal, and Victory Rewards.

signal exit_to_menu()
signal exit_to_packs()

var view: Dictionary = {}
var _selected_hand_idx: int = -1
var _selected_army_id: String = ""
var _selected_cargo_idx: int = 0
var _pending_mode: String = "" # "", "deploy", "tech", "move", "unload", "spy", "sabotage", "assassinate", "defoliate"
var _combat_dismissed_id: String = ""

# HUD widgets
var _board: HexBoardView
var _round_num_lbl: Label
var _round_max_lbl: Label
var _vp_me_lbl: Label
var _vp_opp_lbl: Label
var _vp_goal_lbl: Label
var _vp_rate_lbl: Label
var _vp_pad: MarginContainer
var _vp_bar_host: Control
var _clock_lbl: Label
var _phase_pill_panel: PanelContainer
var _phase_pill_lbl: Label
var _phase_sub_lbl: Label
var _banner_lbl: Label
var _res_chip_lbls: Dictionary = {}
var _res_inc_lbls: Dictionary = {}
var _res_cell_panels: Dictionary = {}
var _ap_rail_host: Control
var _ap_lbl: Label
var _ap_max_lbl: Label
var _draw_btn: Button
var _tactic_dev_btn: Button
var _tactic_dev_title: Label
var _tactic_dev_sub: Label
var _end_turn_btn: Button
var _tray_bg: Control
var _tray_count_lbl: Label
var _tray_status_lbl: Label
var _tray_hint_lbl: Label
var _hand_stage: Control
var _hand_cards: Array[CardWidget] = []
var _hand_card_centers: Array[float] = []
var _hand_count_lbl: Label
var _hand_cap_meter: Control
var _hand_cur_count: int = 0
var _hand_max_count: int = 8
var _deck_stack_count_lbl: Label
var _discard_stat_lbl: Label
var _forces_stat_lbl: Label
var _deck_stack_btn: Button
var _deck_top_frame: Control
var _coalition_pips_box: HBoxContainer
var _inspect_title: Label
var _inspect_sector_tag: Label
var _inspect_terrain_lbl: Label
var _inspect_desc_lbl: Label
var _inspect_ter_tex: TextureRect
var _ter_def_lbl: Label
var _ter_stl_lbl: Label
var _ter_mov_lbl: Label
var _feature_box: VBoxContainer
var _force_scroll: ScrollContainer
var _force_box: VBoxContainer
var _context_actions: VBoxContainer
var _inspected_hex_key: String = ""
var _bribe_enclave_btn: Button = null
var _log_count_lbl: Label
var _log_rtl: RichTextLabel
var _log_frame: PanelContainer
var _log_toggle_btn: Button
var _top_bar_dim_nodes: Array[Control] = []
var _combat_log_panel: PanelContainer
var _combat_log_toggle_btn: Button
var _combat_log_expanded: bool = false
var _toast_panel: PanelContainer
var _toast_lbl: Label
var _toast_timer: float = 0.0
var _ai_banner_panel: PanelContainer
var _ai_banner_lbl: Label
var _ai_banner_timer: float = 0.0
var _ai_speed_btn: Button

# Modals
var _bid_modal: Control
var _bid_vals := {"manpower": 0, "alloy": 0, "juice": 0, "resin": 0}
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

var _battle_order_modal: Control
var _battle_order_list: VBoxContainer
var _battle_order_sub: Label

var _combat_modal: Control
var _combat_top_bar: ColorRect
var _combat_role_pill: PanelContainer
var _combat_role_pill_lbl: Label
var _combat_title: Label
var _combat_hex_lbl: Label
var _combat_stepper_host: HBoxContainer
var _combat_directive_panel: PanelContainer
var _combat_directive_pill: PanelContainer
var _combat_directive_pill_lbl: Label
var _combat_directive_lbl: Label
var _combat_att_panel: PanelContainer
var _combat_att_panel_box: VBoxContainer
var _combat_dice_box: VBoxContainer
var _combat_stack_panel: PanelContainer
var _combat_stack_hdr_lbl: Label
var _combat_stack_count_lbl: Label
var _combat_stack_box: VBoxContainer
var _combat_log_count_lbl: Label
var _combat_log_box: VBoxContainer
var _combat_def_panel: PanelContainer
var _combat_def_panel_box: VBoxContainer
var _combat_btns_box: HBoxContainer
var _combat_cta_host: HBoxContainer
var _combat_fate_btn: Button = null
var _combat_counter_btn: Button = null
var _combat_cta_btn: Button = null
var _combat_last_roll_sig: String = ""

var _gameover_modal: Control
var _gameover_top_bar: ColorRect
var _gameover_badge: Label
var _gameover_title: Label
var _gameover_stat_rnd: Label
var _gameover_stat_vp: Label
var _gameover_stat_scrip: Label
var _gameover_body: RichTextLabel
var _inspect_modal: CardInspectModal
var _tutorial_overlay: TutorialOverlay


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build_ui()
	NetworkManager.view_updated.connect(apply_view)
	NetworkManager.action_rejected.connect(_show_toast)
	NetworkManager.peer_disconnected_notice.connect(_on_peer_disconnected)
	if not NetworkManager.current_view.is_empty():
		apply_view(NetworkManager.current_view)


func _process(delta: float) -> void:
	if _toast_timer > 0.0:
		_toast_timer -= delta
		if _toast_timer <= 0.0 and _toast_panel != null:
			_toast_panel.visible = false
	if _ai_banner_timer > 0.0:
		_ai_banner_timer -= delta
		if _ai_banner_timer <= 0.0 and _ai_banner_panel != null:
			_ai_banner_panel.visible = false
	if not view.is_empty() and view.has("players"):
		_update_clock_display()


func _build_ui() -> void:
	const RIGHT_COL_W := 312
	const TOP_BAR_H := 58
	const BOT_DOCK_H := 222

	var bg := ColorRect.new()
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.color = ThemePalette.BG_VOID
	add_child(bg)

	var main_vb := VBoxContainer.new()
	main_vb.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	main_vb.add_theme_constant_override("separation", 0)
	add_child(main_vb)

	# ==========================================================================
	# 1. MONUMENTAL SWISS TELEMETRY HEADER BAR (58px, unbroken 312px right spine!)
	# ==========================================================================
	var top_bar := PanelContainer.new()
	top_bar.custom_minimum_size = Vector2(0, TOP_BAR_H)
	var tb_sb := StyleBoxFlat.new()
	tb_sb.bg_color = ThemePalette.BG_CARBON
	tb_sb.border_color = ThemePalette.LINE_BRIGHT
	tb_sb.border_width_bottom = 2
	tb_sb.set_content_margin_all(0)
	top_bar.add_theme_stylebox_override("panel", tb_sb)
	main_vb.add_child(top_bar)

	var top_root := HBoxContainer.new()
	top_root.add_theme_constant_override("separation", 0)
	top_bar.add_child(top_root)

	# 1A. LEFT HEADER INSTRUMENT CLUSTER (aligned strictly over Hex Board + Hand Tray!)
	var top_left := HBoxContainer.new()
	top_left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_left.add_theme_constant_override("separation", 0)
	top_root.add_child(top_left)

	# Module 1: Stark Inverse Round Index Block (78px solid Acid Volt slab!)
	var rnd_slab := PanelContainer.new()
	rnd_slab.custom_minimum_size = Vector2(78, 0)
	var rnd_sb := StyleBoxFlat.new()
	rnd_sb.bg_color = ThemePalette.SIGNAL_VOLT
	rnd_sb.content_margin_left = 8
	rnd_sb.content_margin_right = 8
	rnd_sb.content_margin_top = 4
	rnd_sb.content_margin_bottom = 3
	rnd_slab.add_theme_stylebox_override("panel", rnd_sb)
	top_left.add_child(rnd_slab)
	_top_bar_dim_nodes.clear()
	_top_bar_dim_nodes.append(rnd_slab)

	var rnd_vb := VBoxContainer.new()
	rnd_vb.alignment = BoxContainer.ALIGNMENT_CENTER
	rnd_vb.add_theme_constant_override("separation", 0)
	rnd_slab.add_child(rnd_vb)

	var rnd_tag := Label.new()
	rnd_tag.text = "ROUND"
	rnd_tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ThemePalette.style_mono_label(rnd_tag, 8, ThemePalette.BG_CARBON, true)
	rnd_vb.add_child(rnd_tag)

	var rnd_num_hb := HBoxContainer.new()
	rnd_num_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	rnd_num_hb.add_theme_constant_override("separation", 2)
	rnd_vb.add_child(rnd_num_hb)

	_round_num_lbl = Label.new()
	_round_num_lbl.text = "01"
	ThemePalette.style_title_label(_round_num_lbl, 31, ThemePalette.BG_CARBON)
	_round_num_lbl.remove_theme_color_override("font_shadow_color")
	rnd_num_hb.add_child(_round_num_lbl)

	_round_max_lbl = Label.new()
	_round_max_lbl.text = "/22"
	_round_max_lbl.size_flags_vertical = Control.SIZE_SHRINK_END
	ThemePalette.style_mono_label(_round_max_lbl, 9, Color(0.08, 0.12, 0.04, 0.85), true)
	rnd_num_hb.add_child(_round_max_lbl)

	top_left.add_child(_make_full_vsep(ThemePalette.LINE_CRISP))

	# Module 2: VP Extraction Race Gauge + Precision Chess Clock (182px)
	var vp_pad := MarginContainer.new()
	vp_pad.custom_minimum_size = Vector2(182, 0)
	vp_pad.mouse_filter = Control.MOUSE_FILTER_STOP
	vp_pad.add_theme_constant_override("margin_left", 10)
	vp_pad.add_theme_constant_override("margin_right", 10)
	vp_pad.add_theme_constant_override("margin_top", 4)
	vp_pad.add_theme_constant_override("margin_bottom", 4)
	top_left.add_child(vp_pad)
	_vp_pad = vp_pad
	_top_bar_dim_nodes.append(vp_pad)

	var vp_vb := VBoxContainer.new()
	vp_vb.alignment = BoxContainer.ALIGNMENT_CENTER
	vp_vb.add_theme_constant_override("separation", 3)
	vp_pad.add_child(vp_vb)

	var vp_top := HBoxContainer.new()
	vp_top.alignment = BoxContainer.ALIGNMENT_CENTER
	vp_top.add_theme_constant_override("separation", 3)
	vp_vb.add_child(vp_top)

	var vp_tag := Label.new()
	vp_tag.text = "VP"
	ThemePalette.style_mono_label(vp_tag, 8, ThemePalette.INDUSTRIAL_WHITE, true)
	vp_top.add_child(vp_tag)

	_vp_rate_lbl = Label.new()
	_vp_rate_lbl.text = "0/R"
	_vp_rate_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ThemePalette.style_mono_label(_vp_rate_lbl, 8, ThemePalette.TEXT_MUTED, true)
	vp_top.add_child(_vp_rate_lbl)

	_vp_me_lbl = Label.new()
	_vp_me_lbl.text = "00"
	ThemePalette.style_title_label(_vp_me_lbl, 18, ThemePalette.SIGNAL_VOLT)
	_vp_me_lbl.remove_theme_color_override("font_shadow_color")
	vp_top.add_child(_vp_me_lbl)

	var vp_dash := Label.new()
	vp_dash.text = "–"
	ThemePalette.style_mono_label(vp_dash, 10, ThemePalette.TEXT_FAINT)
	vp_top.add_child(vp_dash)

	_vp_opp_lbl = Label.new()
	_vp_opp_lbl.text = "00"
	ThemePalette.style_title_label(_vp_opp_lbl, 18, ThemePalette.SIGNAL_RED)
	_vp_opp_lbl.remove_theme_color_override("font_shadow_color")
	vp_top.add_child(_vp_opp_lbl)

	_vp_goal_lbl = Label.new()
	_vp_goal_lbl.text = "/18"
	ThemePalette.style_mono_label(_vp_goal_lbl, 9, ThemePalette.TEXT_MUTED, true)
	vp_top.add_child(_vp_goal_lbl)

	_vp_bar_host = Control.new()
	_vp_bar_host.custom_minimum_size = Vector2(0, 10)
	_vp_bar_host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vp_vb.add_child(_vp_bar_host)

	var clk_hb := HBoxContainer.new()
	clk_hb.add_theme_constant_override("separation", 5)
	clk_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	vp_vb.add_child(clk_hb)

	var clk_dot := ColorRect.new()
	clk_dot.custom_minimum_size = Vector2(4, 4)
	clk_dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	clk_dot.color = ThemePalette.SIGNAL_CYAN
	clk_hb.add_child(clk_dot)

	var clk_tag := Label.new()
	clk_tag.text = "CLK"
	ThemePalette.style_mono_label(clk_tag, 8, ThemePalette.TEXT_FAINT)
	clk_hb.add_child(clk_tag)

	_clock_lbl = Label.new()
	_clock_lbl.text = "40:00 // 40:00"
	_clock_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_clock_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	ThemePalette.style_mono_label(_clock_lbl, 9, ThemePalette.BONE_WHITE, true)
	clk_hb.add_child(_clock_lbl)

	top_left.add_child(_make_full_vsep(ThemePalette.LINE_CRISP))

	# Module 3: Active Phase Signal Banner (expanding flex center-left — ZERO redundant deck/hand text!)
	var ph_pad := MarginContainer.new()
	ph_pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ph_pad.custom_minimum_size = Vector2(180, 0)
	ph_pad.add_theme_constant_override("margin_left", 12)
	ph_pad.add_theme_constant_override("margin_right", 10)
	ph_pad.add_theme_constant_override("margin_top", 5)
	ph_pad.add_theme_constant_override("margin_bottom", 4)
	top_left.add_child(ph_pad)
	_top_bar_dim_nodes.append(ph_pad)

	var ph_vb := VBoxContainer.new()
	ph_vb.alignment = BoxContainer.ALIGNMENT_CENTER
	ph_vb.add_theme_constant_override("separation", 2)
	ph_pad.add_child(ph_vb)

	var ph_meta := HBoxContainer.new()
	ph_meta.add_theme_constant_override("separation", 6)
	ph_meta.alignment = BoxContainer.ALIGNMENT_CENTER
	ph_vb.add_child(ph_meta)

	_phase_pill_panel = PanelContainer.new()
	var pp_sb := StyleBoxFlat.new()
	pp_sb.bg_color = ThemePalette.SIGNAL_VOLT
	pp_sb.content_margin_left = 5
	pp_sb.content_margin_right = 5
	pp_sb.content_margin_top = 1
	pp_sb.content_margin_bottom = 1
	_phase_pill_panel.add_theme_stylebox_override("panel", pp_sb)
	ph_meta.add_child(_phase_pill_panel)

	_phase_pill_lbl = Label.new()
	_phase_pill_lbl.text = "ACTIVE"
	ThemePalette.style_mono_label(_phase_pill_lbl, 8, ThemePalette.BG_CARBON, true)
	_phase_pill_panel.add_child(_phase_pill_lbl)

	_phase_sub_lbl = Label.new()
	_phase_sub_lbl.text = "VESPERA-IV // MONSOON"
	_phase_sub_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_phase_sub_lbl.clip_text = true
	_phase_sub_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	ThemePalette.style_mono_label(_phase_sub_lbl, 8, ThemePalette.TEXT_MUTED)
	ph_meta.add_child(_phase_sub_lbl)

	_banner_lbl = Label.new()
	_banner_lbl.text = "MONSOON SECTOR"
	_banner_lbl.clip_text = true
	_banner_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	ThemePalette.style_title_label(_banner_lbl, 22, ThemePalette.BONE_WHITE)
	_banner_lbl.remove_theme_color_override("font_shadow_color")
	ph_vb.add_child(_banner_lbl)

	top_left.add_child(_make_full_vsep(ThemePalette.LINE_CRISP))

	# Module 4: Industrial 4-Resource Telemetry Array (vector icons + monumental DIN numerals!)
	var res_pad := MarginContainer.new()
	res_pad.add_theme_constant_override("margin_left", 7)
	res_pad.add_theme_constant_override("margin_right", 7)
	res_pad.add_theme_constant_override("margin_top", 5)
	res_pad.add_theme_constant_override("margin_bottom", 5)
	top_left.add_child(res_pad)

	var res_hb := HBoxContainer.new()
	res_hb.add_theme_constant_override("separation", 4)
	res_pad.add_child(res_hb)
	_res_chip_lbls.clear()
	_res_inc_lbls.clear()
	_res_cell_panels.clear()
	for rk in ["manpower", "alloy", "juice", "resin"]:
		var rcol: Color = ThemePalette.RESOURCE_COLORS[rk]
		var rcell := PanelContainer.new()
		rcell.custom_minimum_size = Vector2(67, 46)
		rcell.mouse_filter = Control.MOUSE_FILTER_STOP
		var rsb := StyleBoxFlat.new()
		rsb.bg_color = Color(0.042, 0.058, 0.072, 0.96)
		rsb.border_color = rcol * Color(1, 1, 1, 0.42)
		rsb.set_border_width_all(1)
		rsb.border_width_top = 3
		rsb.content_margin_left = 5
		rsb.content_margin_right = 5
		rsb.content_margin_top = 3
		rsb.content_margin_bottom = 2
		rcell.add_theme_stylebox_override("panel", rsb)
		res_hb.add_child(rcell)
		_res_cell_panels[rk] = rcell

		var rvb := VBoxContainer.new()
		rvb.alignment = BoxContainer.ALIGNMENT_CENTER
		rvb.add_theme_constant_override("separation", 0)
		rvb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		rcell.add_child(rvb)

		var rhdr := HBoxContainer.new()
		rhdr.add_theme_constant_override("separation", 3)
		rhdr.alignment = BoxContainer.ALIGNMENT_CENTER
		rhdr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		rvb.add_child(rhdr)
		rhdr.add_child(GraphicChrome.make_resource_icon(rk, rcol, 9.0))
		var rcode := Label.new()
		rcode.text = str(ThemePalette.RESOURCE_SHORT[rk])
		rcode.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		rcode.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ThemePalette.style_mono_label(rcode, 8, rcol.lightened(0.14), true)
		rhdr.add_child(rcode)

		var rinc := Label.new()
		rinc.text = "+0"
		rinc.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ThemePalette.style_mono_label(rinc, 8, ThemePalette.SIGNAL_VOLT, true)
		_res_inc_lbls[rk] = rinc
		rhdr.add_child(rinc)

		var rval := Label.new()
		rval.text = "00"
		rval.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		rval.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ThemePalette.style_title_label(rval, 22, ThemePalette.BONE_WHITE)
		rval.remove_theme_color_override("font_shadow_color")
		_res_chip_lbls[rk] = rval
		rvb.add_child(rval)

	top_left.add_child(_make_full_vsep(ThemePalette.LINE_CRISP))

	# Module 5: Tactical Industrial AP Reactor Gauge (2x5 chunky notched cells + giant DIN readout!)
	var ap_pad := MarginContainer.new()
	ap_pad.add_theme_constant_override("margin_left", 10)
	ap_pad.add_theme_constant_override("margin_right", 10)
	ap_pad.add_theme_constant_override("margin_top", 4)
	ap_pad.add_theme_constant_override("margin_bottom", 4)
	top_left.add_child(ap_pad)
	_top_bar_dim_nodes.append(ap_pad)

	var ap_hb := HBoxContainer.new()
	ap_hb.add_theme_constant_override("separation", 9)
	ap_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	ap_pad.add_child(ap_hb)

	var ap_read_vb := VBoxContainer.new()
	ap_read_vb.custom_minimum_size = Vector2(44, 0)
	ap_read_vb.alignment = BoxContainer.ALIGNMENT_CENTER
	ap_read_vb.add_theme_constant_override("separation", -2)
	ap_hb.add_child(ap_read_vb)

	_ap_lbl = Label.new()
	_ap_lbl.text = "00"
	_ap_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ThemePalette.style_title_label(_ap_lbl, 31, ThemePalette.SIGNAL_VOLT)
	_ap_lbl.remove_theme_color_override("font_shadow_color")
	ap_read_vb.add_child(_ap_lbl)

	_ap_max_lbl = Label.new()
	_ap_max_lbl.text = "/10 AP"
	_ap_max_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ThemePalette.style_mono_label(_ap_max_lbl, 8, ThemePalette.TEXT_MUTED, true)
	ap_read_vb.add_child(_ap_max_lbl)

	_ap_rail_host = CenterContainer.new()
	ap_hb.add_child(_ap_rail_host)

	# UNBROKEN 1px VERTICAL ARCHITECTURAL SPINE (Top Bar -> Right Sidebar -> Wardeck Dock!)
	top_root.add_child(_make_full_vsep(ThemePalette.LINE_BRIGHT))

	# 1B. TOP-RIGHT COMMAND EXECUTION BLOCK (312px exact — aligned over Right Sidebar!)
	var top_right := MarginContainer.new()
	top_right.custom_minimum_size = Vector2(RIGHT_COL_W, 0)
	top_right.add_theme_constant_override("margin_left", 10)
	top_right.add_theme_constant_override("margin_right", 10)
	top_right.add_theme_constant_override("margin_top", 6)
	top_right.add_theme_constant_override("margin_bottom", 6)
	top_root.add_child(top_right)
	_top_bar_dim_nodes.append(top_right)

	var tr_hb := HBoxContainer.new()
	tr_hb.add_theme_constant_override("separation", 6)
	top_right.add_child(tr_hb)

	_end_turn_btn = Button.new()
	_end_turn_btn.text = "END PHASE  ▶"
	_end_turn_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_end_turn_btn.custom_minimum_size = Vector2(0, 42)
	ThemePalette.apply_solid_cta_button(_end_turn_btn, ThemePalette.SIGNAL_ORANGE)
	_end_turn_btn.add_theme_font_size_override("font_size", 19)
	_end_turn_btn.pressed.connect(func():
		NoirAudio.play_sfx("click")
		_clear_selection()
		NetworkManager.send_match_action({"type": "END_ACTION_PHASE"})
	)
	tr_hb.add_child(_end_turn_btn)

	var quit_btn := Button.new()
	quit_btn.text = "✕"
	quit_btn.tooltip_text = "Forfeit / Exit Match"
	quit_btn.custom_minimum_size = Vector2(46, 42)
	var q_norm := StyleBoxFlat.new()
	q_norm.bg_color = Color(0.055, 0.032, 0.038, 0.94)
	q_norm.border_color = ThemePalette.SIGNAL_RED * Color(1, 1, 1, 0.52)
	q_norm.set_border_width_all(1)
	q_norm.border_width_top = 3
	var q_hov := q_norm.duplicate()
	q_hov.bg_color = ThemePalette.SIGNAL_RED
	q_hov.border_color = ThemePalette.SIGNAL_RED
	quit_btn.add_theme_stylebox_override("normal", q_norm)
	quit_btn.add_theme_stylebox_override("hover", q_hov)
	quit_btn.add_theme_stylebox_override("pressed", q_hov)
	quit_btn.add_theme_font_override("font", ThemePalette.font_condensed)
	quit_btn.add_theme_font_size_override("font_size", 15)
	quit_btn.add_theme_color_override("font_color", ThemePalette.SIGNAL_RED.lightened(0.15))
	quit_btn.add_theme_color_override("font_hover_color", ThemePalette.BG_CARBON)
	quit_btn.add_theme_color_override("font_pressed_color", ThemePalette.BG_CARBON)
	quit_btn.pressed.connect(func():
		if view.get("phase", "") == "game_over":
			NetworkManager.disconnect_session()
			exit_to_menu.emit()
		else:
			NetworkManager.send_match_action({"type": "FORFEIT"})
	)
	tr_hb.add_child(quit_btn)

	# ==========================================================================
	# 2. MIDDLE SPLIT: HEX TACTICAL BOARD + 312px RECONNAISSANCE & TELEMETRY COLUMN
	# ==========================================================================
	var mid_hb := HBoxContainer.new()
	mid_hb.size_flags_vertical = Control.SIZE_EXPAND_FILL
	mid_hb.add_theme_constant_override("separation", 0)
	main_vb.add_child(mid_hb)

	var board_wrap := Control.new()
	board_wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	board_wrap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	mid_hb.add_child(board_wrap)

	_board = HexBoardView.new()
	_board.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_board.hex_clicked.connect(_on_hex_clicked)
	_board.board_event_visualized.connect(_on_board_event_visualized)
	board_wrap.add_child(_board)

	# Monsoon rain ambient overlay over board (non-blocking)
	var rain := ColorRect.new()
	rain.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	rain.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rain.color = Color(0, 0, 0, 0)
	var rmat := ShaderMaterial.new()
	rmat.shader = load("res://shaders/monsoon_rain.gdshader")
	rain.material = rmat
	board_wrap.add_child(rain)

	# Framed Tactical Alert Toast Floating Top-Left of Board (renders above Combat & Bid modals!)
	_toast_panel = PanelContainer.new()
	_toast_panel.position = Vector2(14, 12)
	_toast_panel.z_index = 90
	_toast_panel.visible = false
	_toast_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var t_sb := StyleBoxFlat.new()
	t_sb.bg_color = Color(0.03, 0.045, 0.058, 0.94)
	t_sb.border_color = ThemePalette.SIGNAL_VOLT
	t_sb.set_border_width_all(1)
	t_sb.border_width_left = 4
	t_sb.content_margin_left = 10
	t_sb.content_margin_right = 12
	t_sb.content_margin_top = 5
	t_sb.content_margin_bottom = 5
	_toast_panel.add_theme_stylebox_override("panel", t_sb)
	board_wrap.add_child(_toast_panel)

	_toast_lbl = Label.new()
	ThemePalette.style_mono_label(_toast_lbl, 10, ThemePalette.SIGNAL_VOLT, true)
	_toast_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_panel.add_child(_toast_lbl)

	# Live Visible AI / Opponent Action Callout Banner (top-right of board!)
	_ai_banner_panel = PanelContainer.new()
	_ai_banner_panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_ai_banner_panel.offset_left = -424
	_ai_banner_panel.offset_right = -14
	_ai_banner_panel.offset_top = 12
	_ai_banner_panel.offset_bottom = 38
	_ai_banner_panel.visible = false
	_ai_banner_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ab_sb := StyleBoxFlat.new()
	ab_sb.bg_color = Color(0.055, 0.025, 0.032, 0.94)
	ab_sb.border_color = ThemePalette.SIGNAL_AMBER
	ab_sb.set_border_width_all(1)
	ab_sb.border_width_right = 4
	ab_sb.content_margin_left = 10
	ab_sb.content_margin_right = 10
	ab_sb.content_margin_top = 4
	ab_sb.content_margin_bottom = 4
	_ai_banner_panel.add_theme_stylebox_override("panel", ab_sb)
	board_wrap.add_child(_ai_banner_panel)

	_ai_banner_lbl = Label.new()
	_ai_banner_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_ai_banner_lbl.clip_text = true
	_ai_banner_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_ai_banner_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ThemePalette.style_mono_label(_ai_banner_lbl, 9, ThemePalette.AMBER_LIGHT, true)
	_ai_banner_panel.add_child(_ai_banner_lbl)

	# Sleek Docked Bottom-Left Map Camera & AI Speed Instrument (FIT / + / − / AI 1X)
	var cam_panel := PanelContainer.new()
	cam_panel.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	cam_panel.offset_left = 12
	cam_panel.offset_top = -40
	cam_panel.offset_right = 236
	cam_panel.offset_bottom = -10
	var cam_sb := StyleBoxFlat.new()
	cam_sb.bg_color = Color(0.03, 0.045, 0.06, 0.92)
	cam_sb.border_color = ThemePalette.LINE_BRIGHT
	cam_sb.set_border_width_all(1)
	cam_sb.border_width_left = 3
	cam_sb.set_content_margin_all(3)
	cam_panel.add_theme_stylebox_override("panel", cam_sb)
	board_wrap.add_child(cam_panel)

	var cam_hb := HBoxContainer.new()
	cam_hb.add_theme_constant_override("separation", 3)
	cam_panel.add_child(cam_hb)

	var recenter := Button.new()
	recenter.text = "FIT VIEW"
	recenter.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ThemePalette.apply_button_theme(recenter, ThemePalette.INDUSTRIAL_WHITE)
	recenter.add_theme_font_size_override("font_size", 10)
	recenter.pressed.connect(func(): _board.center_board())
	cam_hb.add_child(recenter)

	var z_in := Button.new()
	z_in.text = "+"
	z_in.custom_minimum_size = Vector2(24, 0)
	ThemePalette.apply_button_theme(z_in, ThemePalette.TEXT_MUTED)
	z_in.add_theme_font_size_override("font_size", 11)
	z_in.pressed.connect(func(): _board.adjust_zoom(1.18))
	cam_hb.add_child(z_in)

	var z_out := Button.new()
	z_out.text = "−"
	z_out.custom_minimum_size = Vector2(24, 0)
	ThemePalette.apply_button_theme(z_out, ThemePalette.TEXT_MUTED)
	z_out.add_theme_font_size_override("font_size", 11)
	z_out.pressed.connect(func(): _board.adjust_zoom(0.84))
	cam_hb.add_child(z_out)

	_ai_speed_btn = Button.new()
	_ai_speed_btn.text = "AI 1X"
	_ai_speed_btn.tooltip_text = "Toggle AI move playback speed (1x Cinematic / 2x Fast)"
	_ai_speed_btn.custom_minimum_size = Vector2(54, 0)
	ThemePalette.apply_button_theme(_ai_speed_btn, ThemePalette.LINE_BRIGHT)
	_ai_speed_btn.add_theme_font_size_override("font_size", 10)
	_ai_speed_btn.pressed.connect(func():
		NoirAudio.play_sfx("click")
		NetworkManager.ai_speed_mult = 2.0 if NetworkManager.ai_speed_mult < 1.5 else 1.0
		_ai_speed_btn.text = "AI 2X" if NetworkManager.ai_speed_mult >= 1.5 else "AI 1X"
	)
	cam_hb.add_child(_ai_speed_btn)

	# UNBROKEN 1px VERTICAL ARCHITECTURAL SPINE
	mid_hb.add_child(_make_full_vsep(ThemePalette.LINE_BRIGHT))

	# 2B. RIGHT RECONNAISSANCE, GARRISON DOSSIER & STRUCTURED TELEMETRY COLUMN (312px exact!)
	var side_panel := PanelContainer.new()
	side_panel.custom_minimum_size = Vector2(RIGHT_COL_W, 0)
	side_panel.clip_contents = true
	var sp_sb := StyleBoxFlat.new()
	sp_sb.bg_color = ThemePalette.BG_PANEL
	sp_sb.set_content_margin_all(10)
	side_panel.add_theme_stylebox_override("panel", sp_sb)
	mid_hb.add_child(side_panel)

	var side_vb := VBoxContainer.new()
	side_vb.add_theme_constant_override("separation", 6)
	side_panel.add_child(side_vb)

	# --- MODULE A: HEX RECONNAISSANCE CARD ---
	var recon_panel := PanelContainer.new()
	var rc_sb := StyleBoxFlat.new()
	rc_sb.bg_color = Color(0.036, 0.048, 0.062, 0.98)
	rc_sb.border_color = ThemePalette.LINE_CRISP
	rc_sb.set_border_width_all(1)
	rc_sb.border_width_top = 2
	rc_sb.set_content_margin_all(7)
	recon_panel.add_theme_stylebox_override("panel", rc_sb)
	side_vb.add_child(recon_panel)

	var recon_vb := VBoxContainer.new()
	recon_vb.add_theme_constant_override("separation", 5)
	recon_panel.add_child(recon_vb)

	var recon_top := HBoxContainer.new()
	recon_top.add_theme_constant_override("separation", 8)
	recon_vb.add_child(recon_top)

	var recon_info_vb := VBoxContainer.new()
	recon_info_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	recon_info_vb.add_theme_constant_override("separation", 2)
	recon_top.add_child(recon_info_vb)

	var coord_row := HBoxContainer.new()
	coord_row.add_theme_constant_override("separation", 6)
	coord_row.alignment = BoxContainer.ALIGNMENT_CENTER
	recon_info_vb.add_child(coord_row)

	var coord_pill := PanelContainer.new()
	var cp_sb := StyleBoxFlat.new()
	cp_sb.bg_color = ThemePalette.INDUSTRIAL_WHITE
	cp_sb.content_margin_left = 5
	cp_sb.content_margin_right = 5
	cp_sb.content_margin_top = 1
	cp_sb.content_margin_bottom = 1
	coord_pill.add_theme_stylebox_override("panel", cp_sb)
	coord_row.add_child(coord_pill)

	_inspect_title = Label.new()
	_inspect_title.text = "HEX [--]"
	ThemePalette.style_mono_label(_inspect_title, 9, ThemePalette.BG_CARBON, true)
	coord_pill.add_child(_inspect_title)

	_inspect_sector_tag = Label.new()
	_inspect_sector_tag.text = "RECON // STANDBY"
	_inspect_sector_tag.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_inspect_sector_tag.clip_text = true
	ThemePalette.style_mono_label(_inspect_sector_tag, 8, ThemePalette.TEXT_MUTED)
	coord_row.add_child(_inspect_sector_tag)

	_inspect_terrain_lbl = Label.new()
	_inspect_terrain_lbl.text = "SELECT SECTOR HEX"
	_inspect_terrain_lbl.clip_text = true
	_inspect_terrain_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	ThemePalette.style_title_label(_inspect_terrain_lbl, 21, ThemePalette.BONE_WHITE)
	_inspect_terrain_lbl.remove_theme_color_override("font_shadow_color")
	recon_info_vb.add_child(_inspect_terrain_lbl)

	_inspect_desc_lbl = Label.new()
	_inspect_desc_lbl.text = "Click any surveyed hex to inspect terrain, nodes, or forces."
	_inspect_desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ThemePalette.style_grotesk_label(_inspect_desc_lbl, 10, ThemePalette.TEXT_MUTED)
	recon_info_vb.add_child(_inspect_desc_lbl)

	# 44x44 Framed Painted Terrain Swatch Thumbnail
	var ter_frame := PanelContainer.new()
	ter_frame.custom_minimum_size = Vector2(44, 44)
	ter_frame.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	var tf_sb := StyleBoxFlat.new()
	tf_sb.bg_color = ThemePalette.BG_VOID
	tf_sb.border_color = ThemePalette.LINE_BRIGHT
	tf_sb.set_border_width_all(1)
	tf_sb.set_content_margin_all(2)
	ter_frame.add_theme_stylebox_override("panel", tf_sb)
	recon_top.add_child(ter_frame)

	_inspect_ter_tex = TextureRect.new()
	_inspect_ter_tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_inspect_ter_tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_inspect_ter_tex.custom_minimum_size = Vector2(38, 38)
	ter_frame.add_child(_inspect_ter_tex)

	# 3-Cell Terrain Modifier Matrix (DEFENSE | STEALTH | MOVE)
	var ter_stats := HBoxContainer.new()
	ter_stats.add_theme_constant_override("separation", 4)
	recon_vb.add_child(ter_stats)

	_ter_def_lbl = _add_recon_stat_cell(ter_stats, "DEFENSE", "--", ThemePalette.SIGNAL_CYAN)
	_ter_stl_lbl = _add_recon_stat_cell(ter_stats, "STEALTH", "--", ThemePalette.SIGNAL_VOLT)
	_ter_mov_lbl = _add_recon_stat_cell(ter_stats, "MOVE COST", "--", ThemePalette.BONE_WHITE)

	# Dynamic Hex Features (Grove / Resource Node / Facility / Enclave / Spy Wiretap)
	_feature_box = VBoxContainer.new()
	_feature_box.add_theme_constant_override("separation", 4)
	recon_vb.add_child(_feature_box)

	# --- MODULE B: GARRISON / FORCE DOSSIER (height-capped scroll so Telemetry Feed & Wardeck NEVER get pushed!) ---
	_force_scroll = ScrollContainer.new()
	_force_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_force_scroll.custom_minimum_size = Vector2(0, 26)
	var fs_bar := _force_scroll.get_v_scroll_bar()
	if fs_bar != null:
		fs_bar.custom_minimum_size = Vector2(4, 0)
	side_vb.add_child(_force_scroll)

	_force_box = VBoxContainer.new()
	_force_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_force_box.add_theme_constant_override("separation", 4)
	_force_scroll.add_child(_force_box)

	_context_actions = VBoxContainer.new()
	_context_actions.add_theme_constant_override("separation", 4)
	side_vb.add_child(_context_actions)

	# --- MODULE C: COMPACT COLLAPSIBLE MATCH LOG (zero barcode clutter!) ---
	var log_rule := ColorRect.new()
	log_rule.custom_minimum_size = Vector2(0, 1)
	log_rule.color = ThemePalette.LINE_CRISP
	side_vb.add_child(log_rule)

	var log_hdr_hb := HBoxContainer.new()
	log_hdr_hb.add_theme_constant_override("separation", 6)
	log_hdr_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	side_vb.add_child(log_hdr_hb)

	var log_hdr := Label.new()
	log_hdr.text = "MATCH LOG"
	ThemePalette.style_expanded_label(log_hdr, 8, ThemePalette.TEXT_MUTED)
	log_hdr_hb.add_child(log_hdr)

	_log_count_lbl = Label.new()
	_log_count_lbl.text = "00"
	_log_count_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_log_count_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	ThemePalette.style_mono_label(_log_count_lbl, 8, ThemePalette.TEXT_FAINT)
	log_hdr_hb.add_child(_log_count_lbl)

	_log_toggle_btn = Button.new()
	_log_toggle_btn.text = "HIDE"
	_log_toggle_btn.custom_minimum_size = Vector2(46, 18)
	ThemePalette.apply_button_theme(_log_toggle_btn, ThemePalette.LINE_BRIGHT)
	_log_toggle_btn.add_theme_font_size_override("font_size", 9)
	_log_toggle_btn.pressed.connect(func():
		NoirAudio.play_sfx("click")
		if _log_frame != null:
			_log_frame.visible = not _log_frame.visible
			_log_toggle_btn.text = "HIDE" if _log_frame.visible else "SHOW"
	)
	log_hdr_hb.add_child(_log_toggle_btn)

	_log_frame = PanelContainer.new()
	_log_frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_log_frame.add_theme_stylebox_override("panel", ThemePalette.make_panel_style(ThemePalette.BG_VOID, ThemePalette.LINE_FAINT, 1, 0, 7))
	side_vb.add_child(_log_frame)
	var log_frame := _log_frame

	_log_rtl = RichTextLabel.new()
	_log_rtl.bbcode_enabled = true
	_log_rtl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_log_rtl.scroll_following = true
	_log_rtl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_log_rtl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_log_rtl.add_theme_font_size_override("normal_font_size", 10)
	_log_rtl.add_theme_font_size_override("bold_font_size", 10)
	_log_rtl.add_theme_font_size_override("mono_font_size", 9)
	_log_rtl.add_theme_constant_override("line_separation", 2)
	var vbar := _log_rtl.get_v_scroll_bar()
	if vbar != null:
		vbar.custom_minimum_size = Vector2(5, 0)
		var track_sb := StyleBoxFlat.new()
		track_sb.bg_color = Color(0.03, 0.045, 0.058, 0.9)
		var grab_sb := StyleBoxFlat.new()
		grab_sb.bg_color = ThemePalette.LINE_BRIGHT
		vbar.add_theme_stylebox_override("scroll", track_sb)
		vbar.add_theme_stylebox_override("grabber", grab_sb)
		vbar.add_theme_stylebox_override("grabber_highlight", grab_sb)
		vbar.add_theme_stylebox_override("grabber_pressed", grab_sb)
	log_frame.add_child(_log_rtl)

	# ==========================================================================
	# 3. BOTTOM ARCHITECTURAL COMMAND DOCK (222px, aligned pixel-for-pixel!)
	# ==========================================================================
	var bot_hb := HBoxContainer.new()
	bot_hb.custom_minimum_size = Vector2(0, BOT_DOCK_H)
	bot_hb.add_theme_constant_override("separation", 0)
	main_vb.add_child(bot_hb)

	# 3A. LEFT: Tabletop Active Hand Command Tray (aligned strictly under Hex Board!)
	var hand_panel := PanelContainer.new()
	hand_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var hp_sb := StyleBoxFlat.new()
	hp_sb.bg_color = Color(0.028, 0.038, 0.048, 0.99)
	hp_sb.border_color = ThemePalette.LINE_BRIGHT
	hp_sb.border_width_top = 2
	hp_sb.set_content_margin_all(0)
	hand_panel.add_theme_stylebox_override("panel", hp_sb)
	bot_hb.add_child(hand_panel)

	var hand_root := Control.new()
	hand_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hand_root.clip_contents = false
	hand_panel.add_child(hand_root)

	# Recessed Tabletop Rail, Studio Shelf Vignette, Card Footprints & Swiss Slot Indices (01..08)
	_tray_bg = Control.new()
	_tray_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_tray_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tray_bg.draw.connect(_draw_hand_tray_bg)
	hand_root.add_child(_tray_bg)

	# Crisp 22px Tray Header Strip (clean single-line status, zero redundant count badges or keybind spam!)
	var tray_hdr := HBoxContainer.new()
	tray_hdr.set_anchors_preset(Control.PRESET_TOP_WIDE)
	tray_hdr.offset_left = 12
	tray_hdr.offset_right = -12
	tray_hdr.offset_top = 2
	tray_hdr.offset_bottom = 21
	tray_hdr.add_theme_constant_override("separation", 8)
	tray_hdr.alignment = BoxContainer.ALIGNMENT_CENTER
	tray_hdr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hand_root.add_child(tray_hdr)

	var tray_tag := Label.new()
	tray_tag.text = "HAND"
	tray_tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ThemePalette.style_expanded_label(tray_tag, 8, ThemePalette.TEXT_MUTED)
	tray_hdr.add_child(tray_tag)

	_tray_status_lbl = Label.new()
	_tray_status_lbl.text = "READY"
	_tray_status_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tray_status_lbl.clip_text = true
	_tray_status_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ThemePalette.style_mono_label(_tray_status_lbl, 8, ThemePalette.SIGNAL_VOLT, true)
	tray_hdr.add_child(_tray_status_lbl)

	_tray_count_lbl = Label.new()
	_tray_count_lbl.visible = false
	tray_hdr.add_child(_tray_count_lbl)

	_tray_hint_lbl = Label.new()
	_tray_hint_lbl.visible = false
	tray_hdr.add_child(_tray_hint_lbl)

	# Dynamic Centered Card Stage (clip_contents = false so hovered cards rise & pop smoothly above the rail!)
	_hand_stage = Control.new()
	_hand_stage.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_hand_stage.offset_top = 23
	_hand_stage.offset_bottom = -14
	_hand_stage.offset_left = 10
	_hand_stage.offset_right = -10
	_hand_stage.clip_contents = false
	_hand_stage.resized.connect(_layout_hand_cards)
	hand_root.add_child(_hand_stage)

	# UNBROKEN 1px VERTICAL ARCHITECTURAL SPINE
	bot_hb.add_child(_make_full_vsep(ThemePalette.LINE_BRIGHT))

	# 3B. RIGHT: 312px WARDECK COMMAND MODULE (neutral forged steel frame!)
	var dock_panel := PanelContainer.new()
	dock_panel.custom_minimum_size = Vector2(RIGHT_COL_W, 0)
	var dp_sb := StyleBoxFlat.new()
	dp_sb.bg_color = ThemePalette.BG_PANEL
	dp_sb.border_color = ThemePalette.LINE_BRIGHT
	dp_sb.border_width_top = 2
	dp_sb.set_content_margin_all(10)
	dock_panel.add_theme_stylebox_override("panel", dp_sb)
	bot_hb.add_child(dock_panel)

	var dock_vb := VBoxContainer.new()
	dock_vb.add_theme_constant_override("separation", 8)
	dock_panel.add_child(dock_vb)

	# Top Wardeck Telemetry Ribbon + Active Coalition Faction Pips + Barcode
	var d_hdr := HBoxContainer.new()
	d_hdr.add_theme_constant_override("separation", 6)
	d_hdr.alignment = BoxContainer.ALIGNMENT_CENTER
	dock_vb.add_child(d_hdr)

	var dh_l := Label.new()
	dh_l.text = "WARDECK"
	ThemePalette.style_expanded_label(dh_l, 8, ThemePalette.TEXT_MUTED)
	d_hdr.add_child(dh_l)

	_coalition_pips_box = HBoxContainer.new()
	_coalition_pips_box.add_theme_constant_override("separation", 3)
	_coalition_pips_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	d_hdr.add_child(_coalition_pips_box)

	# Main Wardeck Split: Left Physical Draw Stack + Right Hand Slots, Secondary Stats & Tactic Synthesizer
	var dock_hb := HBoxContainer.new()
	dock_hb.size_flags_vertical = Control.SIZE_EXPAND_FILL
	dock_hb.add_theme_constant_override("separation", 12)
	dock_vb.add_child(dock_hb)

	# LEFT: Physical Card Stack + Fused DRAW · 1AP Trigger (Single Authoritative Deck Counter!)
	var stack_col := VBoxContainer.new()
	stack_col.custom_minimum_size = Vector2(96, 0)
	stack_col.add_theme_constant_override("separation", 5)
	dock_hb.add_child(stack_col)

	var stack_wrap := Control.new()
	stack_wrap.custom_minimum_size = Vector2(96, 140)
	stack_wrap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stack_col.add_child(stack_wrap)

	var stack_layers := Control.new()
	stack_layers.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	stack_layers.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack_layers.draw.connect(func():
		# 3-layer offset cardstock stack thickness
		stack_layers.draw_rect(Rect2(6, 6, 88, 128), Color(0.02, 0.03, 0.04, 0.96), true)
		stack_layers.draw_rect(Rect2(6, 6, 88, 128), ThemePalette.LINE_CRISP, false, 1.0)
		stack_layers.draw_rect(Rect2(3, 3, 88, 128), Color(0.05, 0.07, 0.09, 0.98), true)
		stack_layers.draw_rect(Rect2(3, 3, 88, 128), ThemePalette.AMBER_DIM, false, 1.0)
	)
	stack_wrap.add_child(stack_layers)

	var top_card_clip := Control.new()
	top_card_clip.position = Vector2(0, 0)
	top_card_clip.size = Vector2(88, 128)
	top_card_clip.clip_contents = true
	top_card_clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack_wrap.add_child(top_card_clip)

	var deck_back_tex := CardDB.get_ui_art("card_back")
	if deck_back_tex != null:
		var dtr := TextureRect.new()
		dtr.position = Vector2(-5, -6)
		dtr.size = Vector2(98, 140)
		dtr.texture = deck_back_tex
		dtr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		dtr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		dtr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		top_card_clip.add_child(dtr)

	_deck_top_frame = Control.new()
	_deck_top_frame.position = Vector2.ZERO
	_deck_top_frame.size = Vector2(88, 128)
	_deck_top_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_deck_top_frame.draw.connect(func():
		var col: Color = ThemePalette.SIGNAL_CYAN if (_draw_btn != null and not _draw_btn.disabled) else ThemePalette.LINE_BRIGHT
		_deck_top_frame.draw_rect(Rect2(0.5, 0.5, 87, 127), col, false, 1.5)
		# Crisp inverse architectural counter plate along lower cardstock
		_deck_top_frame.draw_rect(Rect2(2, 92, 84, 34), Color(0.02, 0.03, 0.04, 0.94), true)
		_deck_top_frame.draw_line(Vector2(2, 92), Vector2(86, 92), ThemePalette.SIGNAL_AMBER, 1.5)
		var fm: Font = ThemePalette.font_mono_bold if ThemePalette.font_mono_bold != null else ThemeDB.fallback_font
		_deck_top_frame.draw_string(fm, Vector2(6, 113), "CARDS", HORIZONTAL_ALIGNMENT_RIGHT, 76, 7, ThemePalette.TEXT_MUTED)
	)
	stack_wrap.add_child(_deck_top_frame)

	_deck_stack_count_lbl = Label.new()
	_deck_stack_count_lbl.position = Vector2(7, 94)
	_deck_stack_count_lbl.size = Vector2(44, 30)
	_deck_stack_count_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_deck_stack_count_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_deck_stack_count_lbl.text = "24"
	ThemePalette.style_title_label(_deck_stack_count_lbl, 26, ThemePalette.BONE_WHITE)
	_deck_stack_count_lbl.remove_theme_color_override("font_shadow_color")
	_deck_stack_count_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack_wrap.add_child(_deck_stack_count_lbl)

	# Clickable overlay over card stack -> Draw Card (1 AP)
	_deck_stack_btn = Button.new()
	_deck_stack_btn.position = Vector2.ZERO
	_deck_stack_btn.size = Vector2(92, 134)
	_deck_stack_btn.flat = true
	_deck_stack_btn.tooltip_text = "DRAW 1 EXTRA CARD (1 AP — MAX %d/TURN)\nPulls the top card of your Wardeck into your hand.\n(You also draw %d free cards automatically at the end of every round.)" % [MatchEngine.MAX_AP_DRAWS_PER_TURN, MatchEngine.ROUND_DRAW_COUNT]
	_deck_stack_btn.pressed.connect(func():
		NoirAudio.play_sfx("click")
		NetworkManager.send_match_action({"type": "DRAW_CARD"})
	)
	stack_wrap.add_child(_deck_stack_btn)

	# Fused DRAW · 1AP Tactile Button directly below the physical deck pile
	_draw_btn = Button.new()
	_draw_btn.text = "DRAW  ·  1AP"
	_draw_btn.tooltip_text = "DRAW 1 EXTRA CARD (1 AP — MAX %d/TURN)\nPulls the top card of your Wardeck into your hand.\n(You also draw %d free cards automatically at the end of every round.)" % [MatchEngine.MAX_AP_DRAWS_PER_TURN, MatchEngine.ROUND_DRAW_COUNT]
	_draw_btn.custom_minimum_size = Vector2(0, 28)
	ThemePalette.apply_button_theme(_draw_btn, ThemePalette.INDUSTRIAL_WHITE)
	_draw_btn.add_theme_font_size_override("font_size", 11)
	_draw_btn.pressed.connect(func():
		NoirAudio.play_sfx("click")
		NetworkManager.send_match_action({"type": "DRAW_CARD"})
	)
	stack_col.add_child(_draw_btn)

	# RIGHT COLUMN INSIDE WARDECK DOCK: Hand Slots + Discard/Forces + Develop Tactic Trigger
	var dock_rvb := VBoxContainer.new()
	dock_rvb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dock_rvb.add_theme_constant_override("separation", 8)
	dock_hb.add_child(dock_rvb)

	# 1. Single Canonical Hand Counter + Discard/Forces (replaces 4x duplicated hand count & 8-pip bar!)
	var hand_cell_hb := HBoxContainer.new()
	hand_cell_hb.add_theme_constant_override("separation", 6)
	dock_rvb.add_child(hand_cell_hb)
	_hand_count_lbl = _add_dock_stat_cell(hand_cell_hb, "HAND", "0/8", ThemePalette.SIGNAL_VOLT)
	_forces_stat_lbl = _add_dock_stat_cell(hand_cell_hb, "FORCES", "00", ThemePalette.INDUSTRIAL_WHITE)

	var stats_hb := HBoxContainer.new()
	stats_hb.add_theme_constant_override("separation", 6)
	dock_rvb.add_child(stats_hb)
	_discard_stat_lbl = _add_dock_stat_cell(stats_hb, "DISCARD", "00", ThemePalette.TEXT_MUTED)

	_hand_cap_meter = Control.new()
	_hand_cap_meter.visible = false
	dock_rvb.add_child(_hand_cap_meter)

	var dock_sp := Control.new()
	dock_sp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	dock_rvb.add_child(dock_sp)

	# 3. Sculpted Tactic Synthesis Trigger (+ DEVELOP TACTIC // 1AP · 1RS)
	_tactic_dev_btn = Button.new()
	_tactic_dev_btn.custom_minimum_size = Vector2(0, 44)
	_tactic_dev_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tactic_dev_btn.tooltip_text = "DEVELOP TACTIC (1 AP · 1 Resin)\nSearches your Wardeck for the next Tactic or Event card and puts it straight into your hand.\nRequires a Tactician Hero, War College facility, or Solari Bastion HQ."
	ThemePalette.apply_button_theme(_tactic_dev_btn, ThemePalette.SIGNAL_AMBER)
	_tactic_dev_btn.pressed.connect(func():
		NoirAudio.play_sfx("click")
		NetworkManager.send_match_action({"type": "DEVELOP_TACTIC"})
	)
	_tactic_dev_btn.mouse_entered.connect(func():
		if not _tactic_dev_btn.disabled:
			_tactic_dev_title.add_theme_color_override("font_color", ThemePalette.BG_CARBON)
			_tactic_dev_sub.add_theme_color_override("font_color", ThemePalette.BG_CARBON)
	)
	_tactic_dev_btn.mouse_exited.connect(func():
		_refresh_tactic_btn_ink()
	)
	dock_rvb.add_child(_tactic_dev_btn)

	var td_pad := MarginContainer.new()
	td_pad.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	td_pad.add_theme_constant_override("margin_left", 10)
	td_pad.add_theme_constant_override("margin_right", 8)
	td_pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tactic_dev_btn.add_child(td_pad)

	var td_vb := VBoxContainer.new()
	td_vb.alignment = BoxContainer.ALIGNMENT_CENTER
	td_vb.add_theme_constant_override("separation", 1)
	td_vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	td_pad.add_child(td_vb)

	_tactic_dev_title = Label.new()
	_tactic_dev_title.text = "+ DEVELOP TACTIC"
	_tactic_dev_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ThemePalette.style_header_label(_tactic_dev_title, 13, ThemePalette.BONE_WHITE)
	td_vb.add_child(_tactic_dev_title)

	_tactic_dev_sub = Label.new()
	_tactic_dev_sub.text = "1 AP · 1 RS  //  SYNTHESIZE"
	_tactic_dev_sub.clip_text = true
	_tactic_dev_sub.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ThemePalette.style_mono_label(_tactic_dev_sub, 8, ThemePalette.SIGNAL_AMBER)
	td_vb.add_child(_tactic_dev_sub)

	# Build Modals on top (no overlapping margin chrome on MatchView's full-bleed HUD!)
	_build_bid_modal()
	_build_battle_order_modal()
	_build_combat_modal()
	_build_gameover_modal()
	_inspect_modal = CardInspectModal.new()
	add_child(_inspect_modal)
	_tutorial_overlay = TutorialOverlay.new()
	_tutorial_overlay.restart_requested.connect(func():
		var sp := NetworkManager.tutorial.script_path if NetworkManager.tutorial != null else TutorialController.DEFAULT_SCRIPT_PATH
		NetworkManager.start_tutorial(sp)
	)
	_tutorial_overlay.exit_requested.connect(func():
		NetworkManager.disconnect_session()
		exit_to_menu.emit()
	)
	add_child(_tutorial_overlay)


func _build_bid_modal() -> void:
	# Strictly anchored to the middle board zone (below top telemetry bar, ABOVE bottom hand tray!)
	# so the player's entire starting hand stays 100% visible, bright, hoverable & right-click inspectable while bidding!
	_bid_modal = Control.new()
	_bid_modal.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_bid_modal.z_index = 20
	_bid_modal.offset_top = 58
	_bid_modal.offset_bottom = -222
	_bid_modal.visible = false
	add_child(_bid_modal)

	var dim := ColorRect.new()
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.015, 0.024, 0.034, 0.78)
	_bid_modal.add_child(dim)

	var wrap := CenterContainer.new()
	wrap.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_bid_modal.add_child(wrap)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(656, 404)
	panel.add_theme_stylebox_override("panel", ThemePalette.make_panel_style(ThemePalette.BG_CARBON, ThemePalette.LINE_BRIGHT, 1, 0, 0))
	wrap.add_child(panel)

	var frame_root := Control.new()
	frame_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	frame_root.clip_contents = true
	panel.add_child(frame_root)

	# 4px Top Signal Orange Structural Bar
	var top_bar := ColorRect.new()
	top_bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top_bar.offset_bottom = 4
	top_bar.color = ThemePalette.SIGNAL_ORANGE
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

	# 1. Clean Swiss Header Ribbon (whisper-contrast barcode & data-matrix anchor!)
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

	rib.add_child(GraphicChrome.make_signal_barcode("INITIATIVE_BID_JM", ThemePalette.INDUSTRIAL_WHITE * Color(1, 1, 1, 0.28), 54.0, 16.0))
	rib.add_child(GraphicChrome.make_data_matrix("INIT_BID_SL24", ThemePalette.INDUSTRIAL_WHITE * Color(1, 1, 1, 0.34), 18.0))

	# 2. Monumental Title + Whisper Calibrated Swiss Ruler
	var title_vb := VBoxContainer.new()
	title_vb.add_theme_constant_override("separation", 4)
	vb.add_child(title_vb)

	var title_l := Label.new()
	title_l.text = "SECRET INITIATIVE BIDDING"
	ThemePalette.style_title_label(title_l, 34, ThemePalette.INDUSTRIAL_WHITE)
	title_l.remove_theme_color_override("font_shadow_color")
	title_vb.add_child(title_l)

	title_vb.add_child(GraphicChrome.make_ruler_strip(ThemePalette.SIGNAL_VOLT, 8.0, 0.50, true))

	# 3. Crisp 3-Chip Scannable Rules Strip (Zero Prose Wall!)
	var chips_hb := HBoxContainer.new()
	chips_hb.add_theme_constant_override("separation", 6)
	vb.add_child(chips_hb)
	chips_hb.add_child(_make_bid_rule_chip("WINNER", "FIRST · 10 AP", ThemePalette.SIGNAL_VOLT))
	chips_hb.add_child(_make_bid_rule_chip("RUNNER-UP", "SECOND · 7 AP", ThemePalette.INDUSTRIAL_WHITE))
	chips_hb.add_child(_make_bid_rule_chip("DIE COST", "1·1·2·2·3 RES (SPENT)", ThemePalette.SIGNAL_ORANGE))

	# 4. Live Tactile 8-Slot Initiative Dice Pool Meter (Segmented Telemetry Meter)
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

	# 5. 4-Column Modular Tactical Resource Allocator Cards (MP / AL / JU / RS)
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

		# Monumental DINish Condensed Black Bid Numeral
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
			_bid_vals[rkey] = maxi(0, int(_bid_vals[rkey]) - 1)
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
			_try_increment_bid(rkey)
		)
		_bid_card_plus[rk] = plus
		b_hb.add_child(plus)

	# 6. Bottom Action Row: Reset + Monumental Solid Volt CTA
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
		_bid_vals = {"manpower": 0, "alloy": 0, "juice": 0, "resin": 0}
		_refresh_bid_modal()
	)
	bot_hb.add_child(_bid_reset_btn)

	_bid_submit_btn = Button.new()
	_bid_submit_btn.text = "LOCK SECRET BID  //  04 DICE"
	_bid_submit_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bid_submit_btn.custom_minimum_size = Vector2(0, 38)
	ThemePalette.apply_solid_cta_button(_bid_submit_btn, ThemePalette.SIGNAL_ORANGE)
	_bid_submit_btn.add_theme_font_size_override("font_size", 17)
	_bid_submit_btn.pressed.connect(func():
		NoirAudio.play_sfx("deploy")
		NetworkManager.send_match_action({"type": "BID_INITIATIVE", "bid": _bid_vals.duplicate(true)})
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
			# Bonus purchased die: Pure Signal Orange slab with crisp Jet Carbon ink!
			c.draw_rect(rect, ThemePalette.SIGNAL_ORANGE, true)
			c.draw_string(fd, Vector2(rx, h - 7.0), "+%d" % (i - _bid_base_dice + 1), HORIZONTAL_ALIGNMENT_CENTER, int(sw), 14, ThemePalette.BG_CARBON)
		else:
			# Unallocated capacity slot showing exact escalating resource cost for that die!
			var bonus_slot := i - _bid_base_dice
			var slot_cost: int = int(MatchEngine.INITIATIVE_DIE_COSTS[mini(maxi(0, bonus_slot), MatchEngine.INITIATIVE_DIE_COSTS.size() - 1)])
			c.draw_rect(rect, Color(0.03, 0.04, 0.05, 0.9), true)
			c.draw_rect(rect, ThemePalette.LINE_CRISP, false, 1.0)
			c.draw_string(fd, Vector2(rx, h - 7.0), "%dR" % slot_cost, HORIZONTAL_ALIGNMENT_CENTER, int(sw), 11, ThemePalette.TEXT_FAINT)

	# Monumental right-aligned tabular ratio readout (04/08)
	var rx_end := w - readout_w
	c.draw_string(fp, Vector2(rx_end, h - 2.0), "%02d/%02d" % [_bid_total_dice, max_d], HORIZONTAL_ALIGNMENT_RIGHT, int(readout_w), 28, ThemePalette.SIGNAL_ORANGE if _bid_total_dice > _bid_base_dice else ThemePalette.INDUSTRIAL_WHITE)


func _draw_bid_stock_bar(rk: String, ctrl: Control, col: Color) -> void:
	if view.is_empty():
		return
	var viewer := int(view.get("viewer", 0))
	var avail := int(view["players"][viewer]["resources"].get(rk, 0))
	var bid := int(_bid_vals.get(rk, 0))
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
			ctrl.draw_rect(rect, ThemePalette.SIGNAL_ORANGE, true)
		else:
			ctrl.draw_rect(rect, col * Color(1, 1, 1, 0.32), true)


func _build_battle_order_modal() -> void:
	_battle_order_modal = Control.new()
	_battle_order_modal.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_battle_order_modal.z_index = 22
	_battle_order_modal.offset_top = 58
	_battle_order_modal.offset_bottom = -222
	_battle_order_modal.visible = false
	add_child(_battle_order_modal)

	var dim := ColorRect.new()
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.015, 0.022, 0.032, 0.78)
	_battle_order_modal.add_child(dim)

	var wrap := CenterContainer.new()
	wrap.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_battle_order_modal.add_child(wrap)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(720, 356)
	panel.add_theme_stylebox_override("panel", ThemePalette.make_panel_style(ThemePalette.BG_CARBON, ThemePalette.LINE_BRIGHT, 1, 0, 0))
	wrap.add_child(panel)

	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.clip_contents = true
	panel.add_child(root)

	var bar := ColorRect.new()
	bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	bar.offset_bottom = 4
	bar.color = ThemePalette.SIGNAL_RED
	root.add_child(bar)

	var pad := MarginContainer.new()
	pad.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	pad.add_theme_constant_override("margin_left", 22)
	pad.add_theme_constant_override("margin_right", 22)
	pad.add_theme_constant_override("margin_top", 18)
	pad.add_theme_constant_override("margin_bottom", 18)
	root.add_child(pad)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	pad.add_child(vb)

	var tag := Label.new()
	tag.text = "COMBAT PHASE  //  INITIATIVE ORDER"
	ThemePalette.style_expanded_label(tag, 9, ThemePalette.SIGNAL_RED, true)
	vb.add_child(tag)

	var title := Label.new()
	title.text = "SELECT NEXT ENGAGEMENT"
	ThemePalette.style_title_label(title, 32, ThemePalette.BONE_WHITE)
	vb.add_child(title)

	_battle_order_sub = Label.new()
	_battle_order_sub.text = "Choose which contested sector resolves on the Combat Stack first."
	_battle_order_sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_battle_order_sub.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ThemePalette.style_grotesk_label(_battle_order_sub, 11, ThemePalette.TEXT_MUTED)
	vb.add_child(_battle_order_sub)

	var rule := ColorRect.new()
	rule.custom_minimum_size = Vector2(0, 2)
	rule.color = ThemePalette.BONE_WHITE
	vb.add_child(rule)

	var sc := ScrollContainer.new()
	sc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var sc_vbar := sc.get_v_scroll_bar()
	if sc_vbar != null:
		sc_vbar.custom_minimum_size = Vector2(5, 0)
	vb.add_child(sc)

	_battle_order_list = VBoxContainer.new()
	_battle_order_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_battle_order_list.add_theme_constant_override("separation", 6)
	sc.add_child(_battle_order_list)


func _build_combat_modal() -> void:
	# Strictly anchored to the middle board zone (below top 58px telemetry bar, ABOVE bottom 222px Active Hand Dock!)
	# so resources (MP/AL/JU/RS) and actual playable/counter Hand Cards stay 100% visible, hoverable & clickable!
	_combat_modal = Control.new()
	_combat_modal.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_combat_modal.z_index = 25
	_combat_modal.offset_top = 58
	_combat_modal.offset_bottom = -222
	_combat_modal.visible = false
	add_child(_combat_modal)

	var dim := ColorRect.new()
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.012, 0.018, 0.028, 0.80)
	_combat_modal.add_child(dim)

	var wrap := CenterContainer.new()
	wrap.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_combat_modal.add_child(wrap)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(1204, 430)
	panel.add_theme_stylebox_override("panel", ThemePalette.make_panel_style(ThemePalette.BG_CARBON, ThemePalette.LINE_BRIGHT, 1, 0, 0))
	wrap.add_child(panel)

	var frame_root := Control.new()
	frame_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	frame_root.clip_contents = true
	panel.add_child(frame_root)

	_combat_top_bar = ColorRect.new()
	_combat_top_bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_combat_top_bar.offset_bottom = 4
	_combat_top_bar.color = ThemePalette.SIGNAL_ORANGE
	_combat_top_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame_root.add_child(_combat_top_bar)

	var pad := MarginContainer.new()
	pad.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	pad.add_theme_constant_override("margin_left", 14)
	pad.add_theme_constant_override("margin_right", 14)
	pad.add_theme_constant_override("margin_top", 10)
	pad.add_theme_constant_override("margin_bottom", 8)
	frame_root.add_child(pad)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	pad.add_child(vb)

	# 1. TOP ENGAGEMENT HEADER + ROLE BADGE + 4-STEP COMBAT PHASE TIMELINE
	var hdr_hb := HBoxContainer.new()
	hdr_hb.add_theme_constant_override("separation", 8)
	hdr_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_child(hdr_hb)

	_combat_role_pill = PanelContainer.new()
	var rp_sb := StyleBoxFlat.new()
	rp_sb.bg_color = ThemePalette.INDUSTRIAL_WHITE
	rp_sb.content_margin_left = 7
	rp_sb.content_margin_right = 7
	rp_sb.content_margin_top = 3
	rp_sb.content_margin_bottom = 3
	_combat_role_pill.add_theme_stylebox_override("panel", rp_sb)
	hdr_hb.add_child(_combat_role_pill)

	_combat_role_pill_lbl = Label.new()
	_combat_role_pill_lbl.text = "YOU: ATTACKER"
	ThemePalette.style_mono_label(_combat_role_pill_lbl, 8, ThemePalette.BG_CARBON, true)
	_combat_role_pill.add_child(_combat_role_pill_lbl)

	_combat_title = Label.new()
	_combat_title.text = "TACTICAL ENGAGEMENT"
	ThemePalette.style_title_label(_combat_title, 22, ThemePalette.INDUSTRIAL_WHITE)
	_combat_title.remove_theme_color_override("font_shadow_color")
	hdr_hb.add_child(_combat_title)

	var hex_pill := PanelContainer.new()
	var hp_sb := StyleBoxFlat.new()
	hp_sb.bg_color = ThemePalette.GRAPHITE_SURFACE
	hp_sb.border_color = ThemePalette.LINE_CRISP
	hp_sb.set_border_width_all(1)
	hp_sb.border_width_left = 3
	hp_sb.content_margin_left = 7
	hp_sb.content_margin_right = 7
	hp_sb.content_margin_top = 2
	hp_sb.content_margin_bottom = 2
	hex_pill.add_theme_stylebox_override("panel", hp_sb)
	hdr_hb.add_child(hex_pill)

	_combat_hex_lbl = Label.new()
	_combat_hex_lbl.text = "HEX [--]  ·  SECTOR"
	ThemePalette.style_mono_label(_combat_hex_lbl, 8, ThemePalette.INDUSTRIAL_WHITE, true)
	hex_pill.add_child(_combat_hex_lbl)

	var hdr_sp := Control.new()
	hdr_sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr_hb.add_child(hdr_sp)

	_combat_stepper_host = HBoxContainer.new()
	_combat_stepper_host.add_theme_constant_override("separation", 4)
	_combat_stepper_host.alignment = BoxContainer.ALIGNMENT_END
	hdr_hb.add_child(_combat_stepper_host)

	_combat_log_toggle_btn = Button.new()
	_combat_log_toggle_btn.text = "LOG (0)"
	_combat_log_toggle_btn.custom_minimum_size = Vector2(68, 22)
	_combat_log_toggle_btn.tooltip_text = "Toggle step-by-step battle play-by-play log"
	ThemePalette.apply_button_theme(_combat_log_toggle_btn, ThemePalette.LINE_BRIGHT)
	_combat_log_toggle_btn.add_theme_font_size_override("font_size", 9)
	_combat_log_toggle_btn.pressed.connect(func():
		NoirAudio.play_sfx("click")
		_combat_log_expanded = not _combat_log_expanded
		if _combat_log_panel != null:
			_combat_log_panel.visible = _combat_log_expanded
	)
	hdr_hb.add_child(_combat_log_toggle_btn)

	# 2. DYNAMIC PLAIN-ENGLISH PRIORITY & OPPONENT-ACTION BANNER
	_combat_directive_panel = PanelContainer.new()
	var dir_sb := StyleBoxFlat.new()
	dir_sb.bg_color = ThemePalette.GRAPHITE_SURFACE
	dir_sb.border_color = ThemePalette.SIGNAL_ORANGE
	dir_sb.set_border_width_all(1)
	dir_sb.border_width_left = 4
	dir_sb.content_margin_left = 8
	dir_sb.content_margin_right = 10
	dir_sb.content_margin_top = 4
	dir_sb.content_margin_bottom = 4
	_combat_directive_panel.add_theme_stylebox_override("panel", dir_sb)
	vb.add_child(_combat_directive_panel)

	var dir_hb := HBoxContainer.new()
	dir_hb.add_theme_constant_override("separation", 9)
	dir_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	_combat_directive_panel.add_child(dir_hb)

	_combat_directive_pill = PanelContainer.new()
	var dp_sb := StyleBoxFlat.new()
	dp_sb.bg_color = ThemePalette.SIGNAL_ORANGE
	dp_sb.content_margin_left = 7
	dp_sb.content_margin_right = 7
	dp_sb.content_margin_top = 2
	dp_sb.content_margin_bottom = 2
	_combat_directive_pill.add_theme_stylebox_override("panel", dp_sb)
	dir_hb.add_child(_combat_directive_pill)

	_combat_directive_pill_lbl = Label.new()
	_combat_directive_pill_lbl.text = "▶ YOUR TURN"
	ThemePalette.style_mono_label(_combat_directive_pill_lbl, 8, ThemePalette.BG_CARBON, true)
	_combat_directive_pill.add_child(_combat_directive_pill_lbl)

	_combat_directive_lbl = Label.new()
	_combat_directive_lbl.text = "REVIEW FORCES & CLICK ROLL DICE."
	_combat_directive_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_combat_directive_lbl.clip_text = true
	_combat_directive_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	ThemePalette.style_mono_label(_combat_directive_lbl, 9, ThemePalette.INDUSTRIAL_WHITE, true)
	dir_hb.add_child(_combat_directive_lbl)

	# 3. 3-COLUMN TACTICAL BATTLE ARENA: ATTACKER (344px) | DICE + STACK + BATTLE LOG (472px) | DEFENDER (344px)
	var sides := HBoxContainer.new()
	sides.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sides.add_theme_constant_override("separation", 8)
	vb.add_child(sides)

	# 3A. Left Column: ATTACKER FORCE CARDS
	_combat_att_panel = PanelContainer.new()
	_combat_att_panel.custom_minimum_size = Vector2(344, 0)
	var att_sb := ThemePalette.make_panel_style(ThemePalette.BG_PANEL, ThemePalette.LINE_CRISP, 1, 0, 7)
	att_sb.border_width_top = 3
	_combat_att_panel.add_theme_stylebox_override("panel", att_sb)
	sides.add_child(_combat_att_panel)

	_combat_att_panel_box = VBoxContainer.new()
	_combat_att_panel_box.add_theme_constant_override("separation", 5)
	_combat_att_panel.add_child(_combat_att_panel_box)

	# 3B. Center Column: DICE TRAY + CLASH CALCULATOR + ACTIVE STACK + FULL BATTLE LOG
	var center_vb := VBoxContainer.new()
	center_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center_vb.size_flags_vertical = Control.SIZE_EXPAND_FILL
	center_vb.add_theme_constant_override("separation", 6)
	sides.add_child(center_vb)

	# 3B-1. LIVE DICE TRAY & CLASH CALCULATOR (Always prominent!)
	var dice_panel := PanelContainer.new()
	var dice_sb := ThemePalette.make_panel_style(Color(0.045, 0.048, 0.052, 0.99), ThemePalette.LINE_BRIGHT, 1, 0, 7)
	dice_sb.border_width_top = 3
	dice_sb.border_color = ThemePalette.SIGNAL_ORANGE
	dice_panel.add_theme_stylebox_override("panel", dice_sb)
	center_vb.add_child(dice_panel)

	_combat_dice_box = VBoxContainer.new()
	_combat_dice_box.add_theme_constant_override("separation", 5)
	dice_panel.add_child(_combat_dice_box)

	# 3B-2. ACTIVE COMBAT STACK & PLAYED CARDS (Visible whenever cards are on stack or played!)
	_combat_stack_panel = PanelContainer.new()
	var st_sb := ThemePalette.make_panel_style(ThemePalette.BG_PANEL, ThemePalette.SIGNAL_ORANGE * Color(1, 1, 1, 0.72), 1, 0, 6)
	st_sb.border_width_left = 3
	_combat_stack_panel.add_theme_stylebox_override("panel", st_sb)
	center_vb.add_child(_combat_stack_panel)

	var st_vb := VBoxContainer.new()
	st_vb.add_theme_constant_override("separation", 4)
	_combat_stack_panel.add_child(st_vb)

	var st_hdr_hb := HBoxContainer.new()
	st_hdr_hb.add_theme_constant_override("separation", 6)
	st_hdr_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	st_vb.add_child(st_hdr_hb)

	_combat_stack_hdr_lbl = Label.new()
	_combat_stack_hdr_lbl.text = "CARDS ON STACK"
	ThemePalette.style_expanded_label(_combat_stack_hdr_lbl, 8, ThemePalette.SIGNAL_ORANGE, true)
	st_hdr_hb.add_child(_combat_stack_hdr_lbl)

	var cnt_pill := PanelContainer.new()
	var cnt_sb := StyleBoxFlat.new()
	cnt_sb.bg_color = ThemePalette.SIGNAL_ORANGE
	cnt_sb.content_margin_left = 5
	cnt_sb.content_margin_right = 5
	cnt_sb.content_margin_top = 1
	cnt_sb.content_margin_bottom = 1
	cnt_pill.add_theme_stylebox_override("panel", cnt_sb)
	st_hdr_hb.add_child(cnt_pill)

	_combat_stack_count_lbl = Label.new()
	_combat_stack_count_lbl.text = "00"
	ThemePalette.style_mono_label(_combat_stack_count_lbl, 8, ThemePalette.BG_CARBON, true)
	cnt_pill.add_child(_combat_stack_count_lbl)

	var lifo_hint := Label.new()
	lifo_hint.name = "CombatStackHint"
	lifo_hint.text = "LIFO"
	lifo_hint.tooltip_text = "Last card played resolves first. Click any card to inspect in 3D."
	lifo_hint.mouse_filter = Control.MOUSE_FILTER_STOP
	lifo_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lifo_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	ThemePalette.style_mono_label(lifo_hint, 7, ThemePalette.TEXT_FAINT, true)
	st_hdr_hb.add_child(lifo_hint)

	var st_scroll := ScrollContainer.new()
	st_scroll.name = "CombatStackScroll"
	st_scroll.custom_minimum_size = Vector2(0, 52)
	st_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	st_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var st_vbar := st_scroll.get_v_scroll_bar()
	if st_vbar != null:
		st_vbar.custom_minimum_size = Vector2(4, 0)
	st_vb.add_child(st_scroll)

	_combat_stack_box = VBoxContainer.new()
	_combat_stack_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_combat_stack_box.add_theme_constant_override("separation", 4)
	st_scroll.add_child(_combat_stack_box)

	# 3B-3. COLLAPSIBLE BATTLE LOG (Hidden by default so Dice + Stack breathe cleanly; click [LOG] in header!)
	_combat_log_panel = PanelContainer.new()
	_combat_log_panel.visible = false
	_combat_log_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_combat_log_panel.add_theme_stylebox_override("panel", ThemePalette.make_panel_style(ThemePalette.BG_VOID, ThemePalette.LINE_CRISP, 1, 0, 6))
	center_vb.add_child(_combat_log_panel)
	var log_panel := _combat_log_panel

	var log_vb := VBoxContainer.new()
	log_vb.add_theme_constant_override("separation", 4)
	log_panel.add_child(log_vb)

	var log_hdr := HBoxContainer.new()
	log_hdr.add_theme_constant_override("separation", 6)
	log_vb.add_child(log_hdr)

	var lh_t := Label.new()
	lh_t.text = "BATTLE TIMELINE  //  PLAY-BY-PLAY"
	lh_t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ThemePalette.style_mono_label(lh_t, 8, ThemePalette.TEXT_MUTED, true)
	log_hdr.add_child(lh_t)

	_combat_log_count_lbl = Label.new()
	_combat_log_count_lbl.text = "00 EVT"
	ThemePalette.style_mono_label(_combat_log_count_lbl, 8, ThemePalette.TEXT_FAINT, true)
	log_hdr.add_child(_combat_log_count_lbl)

	var log_scroll := ScrollContainer.new()
	log_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	log_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var lg_vbar := log_scroll.get_v_scroll_bar()
	if lg_vbar != null:
		lg_vbar.custom_minimum_size = Vector2(4, 0)
	log_vb.add_child(log_scroll)

	_combat_log_box = VBoxContainer.new()
	_combat_log_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_combat_log_box.add_theme_constant_override("separation", 3)
	log_scroll.add_child(_combat_log_box)

	# 3C. Right Column: DEFENDER FORCE CARDS
	_combat_def_panel = PanelContainer.new()
	_combat_def_panel.custom_minimum_size = Vector2(344, 0)
	var def_sb := ThemePalette.make_panel_style(ThemePalette.BG_PANEL, ThemePalette.LINE_CRISP, 1, 0, 7)
	def_sb.border_width_top = 3
	_combat_def_panel.add_theme_stylebox_override("panel", def_sb)
	sides.add_child(_combat_def_panel)

	_combat_def_panel_box = VBoxContainer.new()
	_combat_def_panel_box.add_theme_constant_override("separation", 5)
	_combat_def_panel.add_child(_combat_def_panel_box)

	# 4. BOTTOM QUICK-CAST RESPONSE BAR (Playable Counters / Fate / Events + Right Explicit CTA!)
	var bot_row := HBoxContainer.new()
	bot_row.custom_minimum_size = Vector2(0, 48)
	bot_row.add_theme_constant_override("separation", 10)
	bot_row.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_child(bot_row)

	var btns_scroll := ScrollContainer.new()
	btns_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btns_scroll.custom_minimum_size = Vector2(0, 48)
	btns_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var b_hbar := btns_scroll.get_h_scroll_bar()
	if b_hbar != null:
		b_hbar.custom_minimum_size = Vector2(0, 4)
	bot_row.add_child(btns_scroll)

	_combat_btns_box = HBoxContainer.new()
	_combat_btns_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_combat_btns_box.alignment = BoxContainer.ALIGNMENT_BEGIN
	_combat_btns_box.add_theme_constant_override("separation", 8)
	btns_scroll.add_child(_combat_btns_box)

	_combat_cta_host = HBoxContainer.new()
	_combat_cta_host.alignment = BoxContainer.ALIGNMENT_END
	bot_row.add_child(_combat_cta_host)


func _build_gameover_modal() -> void:
	_gameover_modal = Control.new()
	_gameover_modal.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_gameover_modal.z_index = 120
	_gameover_modal.visible = false
	add_child(_gameover_modal)

	var dim := ColorRect.new()
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.015, 0.024, 0.034, 0.88)
	_gameover_modal.add_child(dim)

	var wrap := CenterContainer.new()
	wrap.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_gameover_modal.add_child(wrap)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(616, 434)
	var go_psb := ThemePalette.make_panel_style(ThemePalette.BG_CARBON, ThemePalette.LINE_BRIGHT, 1, 0, 0)
	go_psb.border_width_bottom = 3
	panel.add_theme_stylebox_override("panel", go_psb)
	wrap.add_child(panel)

	var frame_root := Control.new()
	frame_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	frame_root.clip_contents = true
	panel.add_child(frame_root)

	_gameover_top_bar = ColorRect.new()
	_gameover_top_bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_gameover_top_bar.offset_bottom = 4
	_gameover_top_bar.color = ThemePalette.SIGNAL_VOLT
	frame_root.add_child(_gameover_top_bar)

	var pad := MarginContainer.new()
	pad.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	pad.add_theme_constant_override("margin_left", 24)
	pad.add_theme_constant_override("margin_right", 24)
	pad.add_theme_constant_override("margin_top", 20)
	pad.add_theme_constant_override("margin_bottom", 20)
	frame_root.add_child(pad)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 12)
	pad.add_child(vb)

	var rib := HBoxContainer.new()
	rib.add_theme_constant_override("separation", 8)
	vb.add_child(rib)

	_gameover_badge = Label.new()
	_gameover_badge.text = "AFTER-ACTION DEBRIEF // VESPERA-IV"
	_gameover_badge.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ThemePalette.style_expanded_label(_gameover_badge, 9, ThemePalette.SIGNAL_CYAN)
	rib.add_child(_gameover_badge)
	rib.add_child(GraphicChrome.make_signal_barcode("DEBRIEF_JM", ThemePalette.INDUSTRIAL_WHITE * Color(1, 1, 1, 0.28), 54.0, 16.0))
	rib.add_child(GraphicChrome.make_data_matrix("JM_DEBRIEF", ThemePalette.INDUSTRIAL_WHITE * Color(1, 1, 1, 0.34), 20.0))

	_gameover_title = Label.new()
	_gameover_title.text = "VICTORY ON VP"
	ThemePalette.style_title_label(_gameover_title, 44, ThemePalette.SIGNAL_VOLT)
	_gameover_title.remove_theme_color_override("font_shadow_color")
	vb.add_child(_gameover_title)

	vb.add_child(GraphicChrome.make_ruler_strip(ThemePalette.SIGNAL_VOLT, 8.0, 0.50, true))

	# 3-Column XCR1 Monumental Metric Strip (ROUNDS | FINAL VP | SCRIP PAYOUT)
	var go_stats := HBoxContainer.new()
	go_stats.add_theme_constant_override("separation", 6)
	vb.add_child(go_stats)
	_gameover_stat_rnd = _add_recon_stat_cell(go_stats, "01 // ROUNDS", "00", ThemePalette.INDUSTRIAL_WHITE)
	_gameover_stat_vp = _add_recon_stat_cell(go_stats, "02 // FINAL VP", "00–00", ThemePalette.SIGNAL_VOLT)
	_gameover_stat_scrip = _add_recon_stat_cell(go_stats, "03 // SCRIP PAYOUT", "+000", ThemePalette.SIGNAL_ORANGE)

	var body_panel := PanelContainer.new()
	body_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body_panel.add_theme_stylebox_override("panel", ThemePalette.make_panel_style(Color(0.025, 0.034, 0.044, 0.96), ThemePalette.LINE_CRISP, 1, 0, 10))
	vb.add_child(body_panel)

	_gameover_body = RichTextLabel.new()
	_gameover_body.bbcode_enabled = true
	_gameover_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_gameover_body.add_theme_font_size_override("normal_font_size", 12)
	body_panel.add_child(_gameover_body)

	var btn_hb := HBoxContainer.new()
	btn_hb.add_theme_constant_override("separation", 10)
	vb.add_child(btn_hb)

	var packs_b := Button.new()
	packs_b.text = "SUPPLY REQUISITION"
	packs_b.custom_minimum_size = Vector2(0, 42)
	packs_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ThemePalette.apply_solid_cta_button(packs_b, ThemePalette.SIGNAL_ORANGE)
	packs_b.add_theme_font_size_override("font_size", 16)
	packs_b.pressed.connect(func():
		NetworkManager.disconnect_session()
		exit_to_packs.emit()
	)
	btn_hb.add_child(packs_b)

	var menu_b := Button.new()
	menu_b.text = "COMMAND HUB"
	menu_b.custom_minimum_size = Vector2(0, 42)
	menu_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ThemePalette.apply_button_theme(menu_b, ThemePalette.BONE_WHITE)
	menu_b.add_theme_font_size_override("font_size", 13)
	menu_b.pressed.connect(func():
		NetworkManager.disconnect_session()
		exit_to_menu.emit()
	)
	btn_hb.add_child(menu_b)


# ------------------------------------------------------------------------------
# VIEW SYNCHRONIZATION
# ------------------------------------------------------------------------------

func apply_view(new_view: Dictionary) -> void:
	var prev_round := int(view.get("round", 0))
	view = new_view
	var viewer := int(view["viewer"])
	var me: Dictionary = view["players"][viewer]
	var opp: Dictionary = view["players"][1 - viewer]
	var phase := str(view["phase"])

	# Reset bid spinners when a new round's bidding starts
	if phase == "initiative_bid" and int(view["round"]) != prev_round:
		_bid_vals = {"manpower": 0, "alloy": 0, "juice": 0, "resin": 0}
		_clear_selection()

	_board.supplied_hexes = _compute_client_supplied_hexes()
	_board.set_view(view)

	# Top Bar: Round Index Slab + VP Extraction Race + Chess Clock
	_round_num_lbl.text = "%02d" % int(view["round"])
	_round_max_lbl.text = "/%02d" % int(view["max_rounds"])
	var my_vp: int = int(me["vp"])
	var opp_vp: int = int(opp["vp"])
	var tgt_vp: int = int(view["vp_target"])
	var my_vp_rate: int = int(me.get("vp_per_round", 0))
	var opp_vp_rate: int = int(opp.get("vp_per_round", 0))
	var my_groves_cnt: int = int(me.get("groves_held", my_vp_rate))
	var opp_groves_cnt: int = int(opp.get("groves_held", opp_vp_rate))
	_vp_me_lbl.text = "%02d" % my_vp
	_vp_opp_lbl.text = "%02d" % opp_vp
	_vp_goal_lbl.text = "/%02d" % tgt_vp
	if _vp_rate_lbl != null:
		if my_vp_rate > 0:
			_vp_rate_lbl.text = "YOU +%d" % my_vp_rate
			_vp_rate_lbl.add_theme_color_override("font_color", ThemePalette.SIGNAL_VOLT)
		elif opp_vp_rate > 0:
			_vp_rate_lbl.text = "FOE +%d" % opp_vp_rate
			_vp_rate_lbl.add_theme_color_override("font_color", ThemePalette.SIGNAL_RED)
		elif my_groves_cnt > 0 and my_groves_cnt == opp_groves_cnt:
			_vp_rate_lbl.text = "TIED"
			_vp_rate_lbl.add_theme_color_override("font_color", ThemePalette.SIGNAL_AMBER)
		else:
			_vp_rate_lbl.text = "0/R"
			_vp_rate_lbl.add_theme_color_override("font_color", ThemePalette.TEXT_FAINT)
	if _vp_pad != null:
		_vp_pad.tooltip_text = "MAJORITY VP EXTRACTION — First to %d VP wins!\n• You: %d VP (%d Groves held → +%d VP/round)\n• Opponent: %d VP (%d Groves held → +%d VP/round)\nMajority Rule: Only the player holding MORE ★ Resin Groves at Upkeep scores the difference (e.g. 3–2 = +1 VP, 4–1 = +3 VP, 2–2 tie = 0 VP)!" % [
			tgt_vp, my_vp, my_groves_cnt, my_vp_rate, opp_vp, opp_groves_cnt, opp_vp_rate
		]
	for ch in _vp_bar_host.get_children():
		ch.queue_free()
	var vp_bar := GraphicChrome.make_vp_race_bar(my_vp, opp_vp, tgt_vp)
	vp_bar.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_vp_bar_host.add_child(vp_bar)
	_update_clock_display()

	# Industrial 4-Resource Array (+ live per-round HQ + Collector income breakdown!)
	var res: Dictionary = me["resources"]
	var inc_info: Dictionary = me.get("income", {})
	var inc_tot: Dictionary = inc_info.get("total", {})
	var inc_hq: Dictionary = inc_info.get("hq", {})
	var inc_col: Dictionary = inc_info.get("collectors", {})
	var act_cols: int = int(inc_info.get("active_collectors", 0))
	var dis_cols: int = int(inc_info.get("disabled_collectors", 0))
	for rk in _res_chip_lbls.keys():
		var rlbl: Label = _res_chip_lbls[rk]
		var ramt: int = int(res.get(rk, 0))
		var rrate: int = int(inc_tot.get(rk, 0))
		var hq_r: int = int(inc_hq.get(rk, 0))
		var col_r: int = int(inc_col.get(rk, 0))
		rlbl.text = "%02d" % ramt
		rlbl.add_theme_color_override("font_color", ThemePalette.BONE_WHITE if ramt > 0 else ThemePalette.TEXT_FAINT)
		if _res_inc_lbls.has(rk):
			var ilbl: Label = _res_inc_lbls[rk]
			ilbl.text = "+%d" % rrate
			ilbl.add_theme_color_override("font_color", ThemePalette.SIGNAL_VOLT if col_r > 0 else ThemePalette.TEXT_MUTED)
		if _res_cell_panels.has(rk):
			var rpanel: PanelContainer = _res_cell_panels[rk]
			var rname := str(rk).capitalize()
			var dis_note := "\n• Offline Collectors: %d (sabotaged)" % dis_cols if dis_cols > 0 else ""
			rpanel.tooltip_text = "%s: %d  (+%d / round at Upkeep)\n• HQ Base Production: +%d / round\n• Active Collectors (%d): +%d / round%s\nTip: Deploy Collector facilities on supplied resource hexes to harvest Node Yield + 1 every round, or play 0-AP Supply Drop cards for instant bursts." % [
				rname.to_upper(), ramt, rrate, hq_r, act_cols, col_r, dis_note
			]

	# Tactical Industrial 2x5 AP Reactor
	var cur_ap: int = int(me["ap"])
	var max_ap: int = int(me["max_ap"])
	_ap_lbl.text = "%02d" % cur_ap
	_ap_lbl.add_theme_color_override("font_color", ThemePalette.SIGNAL_VOLT if cur_ap > 0 else ThemePalette.TEXT_FAINT)
	_ap_max_lbl.text = "/%02d AP" % max_ap
	for ch in _ap_rail_host.get_children():
		ch.queue_free()
	_ap_rail_host.add_child(GraphicChrome.make_ap_pip_bar(cur_ap, max_ap))

	# Active Phase Signal Banner
	var my_turn: bool = phase == "action" and int(view["active_player"]) == viewer
	var contested_cnt: int = view.get("contested_battles", []).size()
	var pp_sb: StyleBoxFlat = _phase_pill_panel.get_theme_stylebox("panel").duplicate()
	if phase == "initiative_bid":
		pp_sb.bg_color = ThemePalette.SIGNAL_AMBER
		_phase_pill_lbl.text = "SEALED BID"
		_phase_pill_lbl.add_theme_color_override("font_color", ThemePalette.BG_CARBON)
		_phase_sub_lbl.text = "COMMIT RESOURCES FOR DICE"
		_banner_lbl.text = "SECRET INITIATIVE BIDDING"
		_banner_lbl.add_theme_color_override("font_color", ThemePalette.SIGNAL_AMBER)
	elif phase == "combat_order":
		pp_sb.bg_color = ThemePalette.SIGNAL_ORANGE
		_phase_pill_lbl.text = "COMBAT PHASE"
		_phase_pill_lbl.add_theme_color_override("font_color", ThemePalette.BG_CARBON)
		_phase_sub_lbl.text = "%d CONTESTED // PICK ORDER" % contested_cnt
		_banner_lbl.text = "SELECT ENGAGEMENT ORDER"
		_banner_lbl.add_theme_color_override("font_color", ThemePalette.SIGNAL_ORANGE)
	elif phase == "combat_priority" or phase == "combat_resolved":
		pp_sb.bg_color = ThemePalette.SIGNAL_ORANGE
		_phase_pill_lbl.text = "COMBAT STACK" if phase == "combat_priority" else "RESOLVED"
		_phase_pill_lbl.add_theme_color_override("font_color", ThemePalette.BG_CARBON)
		_phase_sub_lbl.text = "LIFO STACK // PRIORITY"
		_banner_lbl.text = "TACTICAL ENGAGEMENT"
		_banner_lbl.add_theme_color_override("font_color", ThemePalette.SIGNAL_ORANGE)
	elif phase == "game_over":
		pp_sb.bg_color = ThemePalette.SIGNAL_VOLT
		_phase_pill_lbl.text = "COMPLETE"
		_phase_pill_lbl.add_theme_color_override("font_color", ThemePalette.BG_CARBON)
		_phase_sub_lbl.text = "VESPERA-IV // DEBRIEF"
		_banner_lbl.text = "MATCH COMPLETE"
		_banner_lbl.add_theme_color_override("font_color", ThemePalette.SIGNAL_VOLT)
	elif my_turn:
		pp_sb.bg_color = ThemePalette.SIGNAL_ORANGE
		_phase_pill_lbl.text = "ACTIVE"
		_phase_pill_lbl.add_theme_color_override("font_color", ThemePalette.BG_CARBON)
		if contested_cnt > 0:
			_phase_sub_lbl.text = "%d CONTESTED — REINFORCE OR END" % contested_cnt
		else:
			_phase_sub_lbl.text = ""
		_banner_lbl.text = "YOUR ACTION PHASE"
		_banner_lbl.add_theme_color_override("font_color", ThemePalette.BONE_WHITE)
	else:
		pp_sb.bg_color = ThemePalette.SIGNAL_AMBER
		_phase_pill_lbl.text = "OPPONENT"
		_phase_pill_lbl.add_theme_color_override("font_color", ThemePalette.BG_CARBON)
		_phase_sub_lbl.text = "LIVE MOVES"
		_banner_lbl.text = str(opp["name"]).to_upper()
		_banner_lbl.add_theme_color_override("font_color", ThemePalette.AMBER_LIGHT)
	_phase_sub_lbl.visible = (_phase_sub_lbl.text != "")
	_phase_pill_panel.add_theme_stylebox_override("panel", pp_sb)

	var ap_draws_used: int = int(me.get("ap_draws_this_round", 0))
	var ap_draws_rem: int = maxi(0, MatchEngine.MAX_AP_DRAWS_PER_TURN - ap_draws_used)
	var deck_empty: bool = int(me.get("deck_count", 0)) <= 0
	_draw_btn.disabled = not my_turn or cur_ap < 1 or ap_draws_rem <= 0 or deck_empty or me["hand"].size() >= int(me.get("hand_limit", 8))
	if deck_empty:
		_draw_btn.text = "DECK EMPTY"
	elif ap_draws_rem <= 0:
		_draw_btn.text = "DRAW 0/%d" % MatchEngine.MAX_AP_DRAWS_PER_TURN
	else:
		_draw_btn.text = "DRAW · 1AP" if MatchEngine.MAX_AP_DRAWS_PER_TURN == 1 else ("DRAW 1AP (%d)" % ap_draws_rem)
	var has_doctrine: bool = _client_has_tactic_doctrine(viewer)
	_tactic_dev_btn.disabled = not my_turn or not has_doctrine or cur_ap < 1 or int(res.get("resin", 0)) < 1 or me["hand"].size() >= int(me.get("hand_limit", 8))
	if not has_doctrine:
		_tactic_dev_sub.text = "NEEDS COLLEGE / TACTICIAN"
	else:
		_tactic_dev_sub.text = "1 AP · 1 RS  //  SYNTHESIZE"
	_refresh_tactic_btn_ink()
	_end_turn_btn.disabled = not my_turn
	_end_turn_btn.text = "END PHASE  ▶" if my_turn else "STANDBY"
	_deck_stack_btn.disabled = _draw_btn.disabled
	if _deck_top_frame != null:
		_deck_top_frame.queue_redraw()

	# Update Wardeck Stack, Coalition Faction Pips, Active Forces & Hand Capacity Dock
	var deck_cnt: int = int(me.get("deck_count", 0))
	var disc_cnt: int = me.get("discard", []).size()
	var my_forces: int = 0
	for a in view.get("armies", {}).values():
		if int(a.get("owner", -1)) == viewer:
			my_forces += 1
	_hand_cur_count = me["hand"].size()
	_hand_max_count = int(me.get("hand_limit", 8))
	_deck_stack_count_lbl.text = "%02d" % deck_cnt
	_discard_stat_lbl.text = "%02d" % disc_cnt
	_forces_stat_lbl.text = "%02d" % my_forces
	_hand_count_lbl.text = "%d/%d" % [_hand_cur_count, _hand_max_count]
	_tray_count_lbl.text = "%02d" % _hand_cur_count

	# Coalition Faction Color Pips
	for ch in _coalition_pips_box.get_children():
		ch.queue_free()
	for fid in me.get("factions", []):
		var pip := ColorRect.new()
		pip.custom_minimum_size = Vector2(7, 11)
		pip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		pip.color = ThemePalette.faction_color(str(fid))
		_coalition_pips_box.add_child(pip)

	# Rebuild Hand Cards with Live Affordability Evaluation
	_rebuild_hand(me["hand"])

	# Structured Telemetry Feed
	var raw_log: Array = view.get("log", [])
	_log_count_lbl.text = "%02d EVT" % raw_log.size()
	var log_lines: Array[String] = []
	for line in raw_log:
		log_lines.append(_format_telemetry_line(str(line)))
	_log_rtl.text = "\n".join(log_lines)

	# Refresh Inspector if hex selected
	if _board.selected_key != "":
		_refresh_inspector(_board.selected_key)

	# Modals
	_bid_modal.visible = (phase == "initiative_bid")
	if _bid_modal.visible:
		_refresh_bid_modal()

	_refresh_battle_order_modal()
	_refresh_combat_modal()

	if phase == "game_over":
		_show_gameover_modal()
	else:
		_gameover_modal.visible = false

	_refresh_tutorial_overlay()


func _refresh_tactic_btn_ink() -> void:
	if _tactic_dev_title == null or _tactic_dev_sub == null:
		return
	if _tactic_dev_btn.disabled:
		_tactic_dev_title.add_theme_color_override("font_color", ThemePalette.TEXT_FAINT)
		_tactic_dev_sub.add_theme_color_override("font_color", ThemePalette.TEXT_FAINT)
	else:
		_tactic_dev_title.add_theme_color_override("font_color", ThemePalette.BONE_WHITE)
		_tactic_dev_sub.add_theme_color_override("font_color", ThemePalette.SIGNAL_AMBER)


func _update_clock_display() -> void:
	var viewer := int(view.get("viewer", 0))
	var c_me := float(view["players"][viewer].get("clock_seconds", 0.0))
	var c_op := float(view["players"][1 - viewer].get("clock_seconds", 0.0))
	_clock_lbl.text = "%s // %s" % [_fmt_time(c_me), _fmt_time(c_op)]


func _fmt_time(sec: float) -> String:
	var s := maxi(0, int(sec))
	return "%02d:%02d" % [s / 60, s % 60]


func _rebuild_hand(hand: Array) -> void:
	for ch in _hand_stage.get_children():
		ch.queue_free()
	_hand_cards.clear()

	var viewer: int = int(view.get("viewer", 0))
	var phase: String = str(view.get("phase", ""))
	var my_turn: bool = phase == "action" and int(view.get("active_player", -1)) == viewer
	var in_combat_prio: bool = phase == "combat_priority"
	var combat: Dictionary = view.get("combat", {})
	var prio_side: String = str(combat.get("awaiting_priority", ""))
	var prio_player: int = int(combat.get("defender_idx", -1)) if prio_side == "defender" else int(combat.get("attacker_idx", -1))
	var is_my_combat_prio: bool = in_combat_prio and bool(combat.get("active", false)) and prio_player == viewer
	var top_enemy_target: Dictionary = CombatResolver.get_top_counter_target(combat, prio_side) if is_my_combat_prio else {}

	var me: Dictionary = view["players"][viewer] if view.has("players") else {}
	var res: Dictionary = me.get("resources", {})
	var cur_ap: int = int(me.get("ap", 0))
	var ready_cnt: int = 0
	var combat_counter_ready_cnt: int = 0
	var combat_play_ready_cnt: int = 0
	var combat_counter_wait_cnt: int = 0

	for i in range(hand.size()):
		var c: Dictionary = hand[i]
		var cw := CardWidget.new()
		cw.hover_lift = true
		cw.in_hand_tray = true
		cw.base_z_idx = i + 1
		cw.z_index = i + 1
		var ct: String = str(c.get("card_type", "unit"))
		var timing: String = str(c.get("timing", "post_roll" if ct == "tactic" else ("any_stack" if ct == "event" else "")))
		var cost: Dictionary = c.get("cost", {})
		var pstate: String = ""
		var cbadge: String = ""
		var miss: Dictionary = {}

		if in_combat_prio or phase == "combat_resolved":
			for rk in ["manpower", "alloy", "juice", "resin"]:
				if int(cost.get(rk, 0)) > int(res.get(rk, 0)):
					miss[rk] = true
			if is_my_combat_prio and CombatResolver.is_card_playable_in_combat(c, combat, res, prio_side):
				if timing == "counter":
					pstate = "combat_counter_ready"
					cbadge = "⚡ COUNTER"
					combat_counter_ready_cnt += 1
				else:
					pstate = "combat_play_ready"
					cbadge = "▶ PLAY"
					combat_play_ready_cnt += 1
			elif in_combat_prio and ct == "event" and timing == "counter" and miss.is_empty():
				pstate = "combat_wait_enemy"
				cbadge = "STANDBY"
				combat_counter_wait_cnt += 1
			else:
				pstate = "combat_locked"
				if ct == "tactic" or ct == "event":
					if not miss.is_empty():
						cbadge = "LOW RES"
					elif timing == "action_op":
						cbadge = "ACTION"
					elif timing == "pre_combat" or timing == "action_or_pre":
						cbadge = "PRE ONLY"
					elif timing == "post_roll":
						cbadge = "POST"
					elif in_combat_prio and not is_my_combat_prio:
						cbadge = "WAIT"
		elif ct == "tactic" or (ct == "event" and timing != "action_or_pre" and timing != "action_op" and not MatchEngine.is_smoke_cover_card(c)):
			pstate = "combat"
		elif my_turn:
			var ap_need: int = int(c.get("ap_cost", 0 if (timing == "action_or_pre" or MatchEngine.is_smoke_cover_card(c)) else 1))
			var can_pay: bool = cur_ap >= ap_need
			for rk in ["manpower", "alloy", "juice", "resin"]:
				var req: int = int(cost.get(rk, 0))
				if req > int(res.get(rk, 0)):
					can_pay = false
					miss[rk] = true
			if can_pay:
				pstate = "ready"
				ready_cnt += 1
			else:
				pstate = "unaffordable"

		cw.play_state = pstate
		cw.combat_badge_text = cbadge
		cw.missing_res = miss
		cw.setup(c, i, i == _selected_hand_idx, "", true, bool(c.get("is_foil", false)), false)
		cw.size = cw.custom_minimum_size
		cw.card_clicked.connect(_on_hand_card_clicked)
		cw.card_inspect_requested.connect(func(cd, fl): _inspect_modal.show_card(cd, fl, false))
		_hand_stage.add_child(cw)
		_hand_cards.append(cw)

	# Live Command Tray concise status line (zero duplicate counts or keybind banner noise!)
	if in_combat_prio:
		if is_my_combat_prio and combat_counter_ready_cnt > 0 and not top_enemy_target.is_empty():
			_tray_status_lbl.text = "⚡ COUNTER ARMED VS [%s]" % str(top_enemy_target.get("title", "ENEMY CARD"))
			_tray_status_lbl.add_theme_color_override("font_color", ThemePalette.SIGNAL_RED)
		elif is_my_combat_prio and combat_play_ready_cnt > 0:
			_tray_status_lbl.text = "%d COMBAT CARD%s READY" % [combat_play_ready_cnt, "" if combat_play_ready_cnt == 1 else "S"]
			_tray_status_lbl.add_theme_color_override("font_color", ThemePalette.SIGNAL_VOLT)
		elif is_my_combat_prio and combat_counter_wait_cnt > 0:
			_tray_status_lbl.text = "COUNTER HELD (LIGHTS UP IF ENEMY CASTS)"
			_tray_status_lbl.add_theme_color_override("font_color", ThemePalette.SIGNAL_AMBER)
		elif is_my_combat_prio:
			_tray_status_lbl.text = "NO PLAYABLE CARDS THIS WINDOW"
			_tray_status_lbl.add_theme_color_override("font_color", ThemePalette.TEXT_FAINT)
		else:
			_tray_status_lbl.text = "OPPONENT PRIORITY"
			_tray_status_lbl.add_theme_color_override("font_color", ThemePalette.SIGNAL_AMBER)
	elif phase == "combat_resolved":
		_tray_status_lbl.text = "COMBAT RESOLVED"
		_tray_status_lbl.add_theme_color_override("font_color", ThemePalette.TEXT_MUTED)
	else:
		if _selected_hand_idx >= 0 and _selected_hand_idx < hand.size():
			var sc: Dictionary = hand[_selected_hand_idx]
			_tray_status_lbl.text = "SELECTED: %s — CLICK HIGHLIGHTED HEX" % str(sc.get("name", "")).to_upper()
			_tray_status_lbl.add_theme_color_override("font_color", ThemePalette.SIGNAL_VOLT)
		elif phase == "initiative_bid":
			_tray_status_lbl.text = "OPENING HAND PREVIEW"
			_tray_status_lbl.add_theme_color_override("font_color", ThemePalette.SIGNAL_AMBER)
		elif my_turn:
			_tray_status_lbl.text = "%d PLAYABLE" % ready_cnt
			_tray_status_lbl.add_theme_color_override("font_color", ThemePalette.SIGNAL_VOLT if ready_cnt > 0 else ThemePalette.TEXT_MUTED)
		else:
			_tray_status_lbl.text = "STANDBY"
			_tray_status_lbl.add_theme_color_override("font_color", ThemePalette.TEXT_FAINT)

	_layout_hand_cards()


func _layout_hand_cards() -> void:
	var n := _hand_cards.size()
	_hand_card_centers.clear()
	if n == 0 or _hand_stage == null:
		if _tray_bg != null:
			_tray_bg.queue_redraw()
		return
	var stage_w := _hand_stage.size.x
	var stage_h := _hand_stage.size.y
	if stage_w < 50.0:
		stage_w = 948.0
	if stage_h < 50.0:
		stage_h = 192.0

	var card_w := _hand_cards[0].custom_minimum_size.x
	var card_h := _hand_cards[0].custom_minimum_size.y
	var max_gap := 11.0
	var total_unpacked := float(n) * card_w + float(maxi(0, n - 1)) * max_gap
	var stride := card_w + max_gap
	if total_unpacked > stage_w and n > 1:
		stride = (stage_w - card_w) / float(n - 1)
	var span_w := card_w + float(maxi(0, n - 1)) * stride
	var start_x := maxf(0.0, (stage_w - span_w) * 0.5)
	var base_y := maxf(0.0, (stage_h - card_h) * 0.5 - 1.0)

	for i in range(n):
		var cw := _hand_cards[i]
		var is_sel := (i == _selected_hand_idx)
		var is_ctr_hot := (cw.play_state == "combat_counter_ready")
		var is_cmb_hot := (cw.play_state == "combat_play_ready")
		# Crisp subtle parabolic tabletop elevation (0px at center -> 2.5px at outer edges, zero blurry font rotation!)
		var arc_y := 0.0
		if n > 2:
			var t := (float(i) / float(n - 1)) * 2.0 - 1.0
			arc_y = t * t * 2.5
		var lift := 7.0 if is_ctr_hot else (5.5 if is_cmb_hot else (5.5 if is_sel else 0.0))
		cw.base_tray_y = base_y + arc_y - lift
		cw.base_z_idx = (32 if is_ctr_hot else (30 if (is_sel or is_cmb_hot) else (i + 1)))
		cw.z_index = cw.base_z_idx
		var cx := start_x + float(i) * stride
		cw.position = Vector2(cx, cw.base_tray_y)
		cw.size = Vector2(card_w, card_h)
		_hand_card_centers.append(_hand_stage.offset_left + cx + card_w * 0.5)

	if _tray_bg != null:
		_tray_bg.queue_redraw()


func _draw_hand_tray_bg() -> void:
	var c := _tray_bg
	var w := c.size.x
	var h := c.size.y
	if w < 40.0 or h < 40.0:
		return
	# Clean recessed command tray floor + active card launch rail (zero ruler ticks or 01..08 slot noise!)
	c.draw_rect(Rect2(0.0, 22.0, w, h - 22.0), Color(0.018, 0.026, 0.035, 0.96), true)
	for i in range(5):
		var alpha := (1.0 - float(i) / 5.0) * 0.28
		c.draw_rect(Rect2(0.0, 22.0 + float(i) * 2.0, w, 2.0), Color(0.0, 0.0, 0.0, alpha), true)
	c.draw_line(Vector2(0.0, 22.0), Vector2(w, 22.0), ThemePalette.LINE_FAINT, 1.0)
	var rail_y := h - 6.0
	c.draw_line(Vector2(14.0, rail_y), Vector2(w - 14.0, rail_y), Color(1, 1, 1, 0.12), 1.0)
	for i in range(_hand_card_centers.size()):
		var cx: float = _hand_card_centers[i]
		var is_sel: bool = (i == _selected_hand_idx)
		var pstate_i: String = _hand_cards[i].play_state if i < _hand_cards.size() else ""
		var is_ctr_i: bool = (pstate_i == "combat_counter_ready")
		var is_cmb_i: bool = (pstate_i == "combat_play_ready")
		c.draw_rect(Rect2(cx - 66.0, 28.0, 132.0, h - 38.0), Color(0.0, 0.0, 0.0, 0.34), true)
		if is_sel or is_ctr_i or is_cmb_i:
			var rail_col := ThemePalette.SIGNAL_RED if is_ctr_i else ThemePalette.SIGNAL_VOLT
			c.draw_rect(Rect2(cx - 66.0, rail_y - 1.5, 132.0, 3.0), rail_col, true)
			c.draw_rect(Rect2(cx - 22.0, 22.0, 44.0, 2.5), rail_col, true)


func _draw_hand_cap_meter() -> void:
	var c := _hand_cap_meter
	var w := c.size.x
	var h := c.size.y
	if w < 20.0:
		return
	var cap := maxi(1, _hand_max_count)
	var gap := 3.0
	var sw := (w - gap * float(cap - 1)) / float(cap)
	var full_col: Color = ThemePalette.SIGNAL_AMBER if _hand_cur_count >= cap else ThemePalette.SIGNAL_VOLT
	for i in range(cap):
		var rx := float(i) * (sw + gap)
		var rect := Rect2(rx, 1.0, sw, h - 2.0)
		if i < _hand_cur_count:
			# Chamfered segmented filled hand slot matching Header AP cells!
			var poly := PackedVector2Array([
				Vector2(rx, 1.0),
				Vector2(rx + sw - 3.0, 1.0),
				Vector2(rx + sw, 4.0),
				Vector2(rx + sw, h - 1.0),
				Vector2(rx, h - 1.0),
			])
			c.draw_colored_polygon(poly, full_col)
		else:
			c.draw_rect(rect, Color(0.04, 0.055, 0.07, 0.92), true)
			c.draw_rect(rect, ThemePalette.LINE_CRISP, false, 1.0)


# ------------------------------------------------------------------------------
# BOARD & HAND INTERACTION
# ------------------------------------------------------------------------------

func _clear_selection() -> void:
	_selected_hand_idx = -1
	_selected_army_id = ""
	_pending_mode = ""
	_board.clear_highlights()
	if _toast_panel != null:
		_toast_panel.visible = false
		_toast_timer = 0.0
	_refresh_tutorial_overlay()


func _on_hand_card_clicked(card: Dictionary, idx: int) -> void:
	var viewer := int(view.get("viewer", 0))
	var phase := str(view.get("phase", ""))

	# Strict Tutorial UI Lock: only allow clicking the highlighted card when the tutorial requires a card!
	if NetworkManager.is_tutorial_active():
		var tst := NetworkManager.tutorial.get_current_step()
		var tallow: Dictionary = tst.get("allowed", {})
		var rtype := str(tallow.get("type", ""))
		var rcid := str(tallow.get("card_id", ""))
		if (rtype == "DEPLOY_CARD" or rtype == "PLAY_SUPPLY_DROP") and phase == "action":
			if str(card.get("id", "")) != rcid:
				NoirAudio.play_sfx("error")
				_show_toast(str(tst.get("reject_hint", "Click the highlighted card in your hand.")))
				return
		elif rtype == "COMBAT_RESPONSE" and str(tallow.get("choice", "")) == "card" and phase == "combat_priority":
			if str(card.get("id", "")) != rcid:
				NoirAudio.play_sfx("error")
				_show_toast(str(tst.get("reject_hint", "Click the highlighted combat card.")))
				return
		else:
			NoirAudio.play_sfx("error")
			_show_toast(str(tst.get("reject_hint", "Follow the highlighted tutorial move.")))
			return

	# DIRECT COMBAT STACK CASTING FROM HAND!
	if phase == "combat_priority":
		var combat: Dictionary = view.get("combat", {})
		var prio_side := str(combat.get("awaiting_priority", ""))
		var prio_player := int(combat.get("defender_idx", -1)) if prio_side == "defender" else int(combat.get("attacker_idx", -1))
		if not bool(combat.get("active", false)) or prio_player != viewer:
			_show_toast("OPPONENT HOLDS STACK PRIORITY — WAIT FOR YOUR RESPONSE WINDOW.")
			return
		var my_res: Dictionary = view["players"][viewer].get("resources", {})
		var ct_c := str(card.get("card_type", ""))
		var timing_c := str(card.get("timing", "post_roll" if ct_c == "tactic" else "any_stack"))
		if CombatResolver.is_card_playable_in_combat(card, combat, my_res, prio_side):
			NoirAudio.play_sfx("alert" if timing_c == "counter" else "deploy")
			NetworkManager.send_match_action({"type": "COMBAT_RESPONSE", "choice": "card", "card_index": idx})
			return
		# Crystal-clear explanation why this card isn't legal at this exact beat
		if ct_c != "tactic" and ct_c != "event":
			_show_toast("[%s] DEPLOYS DURING YOUR ACTION PHASE — ONLY EVENTS & TACTICS PLAY ON THE COMBAT STACK." % str(card.get("name", "CARD")).to_upper())
		elif timing_c == "action_op":
			_show_toast("[%s] IS AN ACTION-PHASE OPERATION — PLAY IT DURING YOUR MAIN ACTION PHASE." % str(card.get("name", "CARD")).to_upper())
		elif not CombatResolver._can_afford(my_res, card.get("cost", {})):
			_show_toast("INSUFFICIENT RESOURCES FOR [%s] (REQUIRES %s)." % [str(card.get("name", "CARD")).to_upper(), CardDB.format_cost(card.get("cost", {}))])
		elif timing_c == "counter":
			var any_top := CombatResolver.get_top_counter_target(combat, "")
			if any_top.is_empty():
				_show_toast("[%s] IS A COUNTER CARD — PASS TO LET ENEMY ACT; IT LIGHTS UP IF THEY CAST A CARD!" % str(card.get("name", "CARD")).to_upper())
			else:
				_show_toast("[%s] ONLY COUNTERS AN OPPONENT'S CARD ON TOP OF THE COMBAT STACK!" % str(card.get("name", "CARD")).to_upper())
		elif timing_c in ["pre_combat", "action_or_pre"]:
			_show_toast("[%s] PLAYS IN WINDOW 1 (PRE-COMBAT) BEFORE ENGAGEMENT DICE ROLL." % str(card.get("name", "CARD")).to_upper())
		elif timing_c == "post_roll":
			_show_toast("[%s] UNLOCKS IN WINDOW 2 (AFTER DICE ROLL) TO ALTER HITS OR CANCEL DAMAGE." % str(card.get("name", "CARD")).to_upper())
		else:
			_show_toast("[%s] CANNOT BE PLAYED IN THIS COMBAT WINDOW." % str(card.get("name", "CARD")).to_upper())
		return

	if phase != "action" or int(view.get("active_player", -1)) != viewer:
		_show_toast("Wait for your Action Phase (or Combat Stack Priority for Events/Tactics).")
		return

	var ct := str(card.get("card_type", ""))
	var timing := str(card.get("timing", ""))
	if _selected_hand_idx == idx:
		if _pending_mode == "supply_drop":
			NoirAudio.play_sfx("deploy")
			_clear_selection()
			NetworkManager.send_match_action({"type": "PLAY_SUPPLY_DROP", "card_index": idx})
			return
		if _pending_mode == "operation":
			NoirAudio.play_sfx("deploy")
			_clear_selection()
			NetworkManager.send_match_action({"type": "PLAY_OPERATION", "card_index": idx})
			return
		_clear_selection()
		_rebuild_hand(view["players"][viewer]["hand"])
		return

	_selected_hand_idx = idx
	_selected_army_id = ""
	_board.clear_highlights()

	if ct == "event" and timing == "action_or_pre":
		_pending_mode = "supply_drop"
		var hq_key := str(view["players"][viewer].get("hq_key", ""))
		if hq_key != "":
			_board.deploy_highlights[hq_key] = true
		_show_toast("CLICK CARD AGAIN OR CLICK HQ TO CALL SUPPLY DROP [%s] (0 AP)." % str(card["name"]))
	elif ct == "event" and timing == "action_op":
		_pending_mode = "operation"
		var hq_key_op := str(view["players"][viewer].get("hq_key", ""))
		if hq_key_op != "":
			_board.deploy_highlights[hq_key_op] = true
		_show_toast("CLICK CARD AGAIN OR CLICK HQ TO EXECUTE OPERATION [%s] (%d AP)." % [str(card["name"]), int(card.get("ap_cost", 1))])
	elif ct == "tactic" or ct == "event":
		if MatchEngine.is_smoke_cover_card(card):
			_pending_mode = "smoke_card"
			for tk_sc in view["map"]["tiles"].keys():
				var ts_c: Dictionary = view["map"]["tiles"][tk_sc]
				if str(ts_c.get("fog", "unexplored")) != "unexplored" and not MatchEngine.is_tile_smoked(ts_c):
					_board.covert_highlights[tk_sc] = true
			_show_toast("CLICK ANY HIGHLIGHTED HEX TO DROP SMOKE COVER (0AP · BLOCKS RNG 2+) — OR HOLD FOR COMBAT EXTRACTION.")
		else:
			_pending_mode = ""
			var cname_up := str(card["name"]).to_upper()
			if timing == "counter":
				_show_toast("HOLD [%s] FOR COMBAT — LIGHTS UP AUTOMATICALLY WHEN AN ENEMY CASTS ON THE STACK (0 AP)." % cname_up)
			elif timing == "pre_combat":
				_show_toast("HOLD [%s] FOR COMBAT — PLAYS IN PRE-COMBAT BEFORE ENGAGEMENT DICE ROLL (0 AP)." % cname_up)
			elif timing == "any_stack":
				_show_toast("HOLD [%s] FOR COMBAT — PLAYS IN ANY COMBAT STACK WINDOW (0 AP)." % cname_up)
			else:
				_show_toast("HOLD [%s] FOR COMBAT — PLAYS AFTER ENGAGEMENT DICE ROLL TO SHIFT DAMAGE (0 AP)." % cname_up)
	elif ct == "tech":
		_pending_mode = "tech"
		for aid in view["armies"].keys():
			var a: Dictionary = view["armies"][aid]
			if int(a["owner"]) == viewer:
				_board.deploy_highlights[HexMath.key(Vector2i(int(a["x"]), int(a["y"])))] = true
		_show_toast("Select one of your highlighted Armies to attach [%s]." % str(card["name"]))
	else:
		_pending_mode = "deploy"
		_highlight_deploy_hexes(card)
		if ct == "facility" and MatchEngine.is_fob_kind(str(card.get("facility_kind", ""))):
			if _board.deploy_highlights.is_empty():
				_show_toast("NO ADVANCED UNIT IN FIELD — ADVANCE A UNIT 2+ HEXES FROM HQ TO BUILD [%s] 1 HEX AWAY." % str(card["name"]).to_upper())
				_pending_mode = ""
			else:
				_show_toast("SELECT A HIGHLIGHTED HEX (1 HEX FROM AN ADVANCED UNIT) TO BUILD [%s]." % str(card["name"]).to_upper())
		else:
			_show_toast("Select a highlighted hex to deploy [%s]." % str(card["name"]))

	_board.queue_redraw()
	_rebuild_hand(view["players"][viewer]["hand"])
	_refresh_tutorial_overlay()


func _highlight_deploy_hexes(card: Dictionary) -> void:
	var viewer := int(view["viewer"])
	var ct := str(card.get("card_type", ""))
	var supplied := _board.supplied_hexes
	var tiles: Dictionary = view["map"]["tiles"]
	var hq_pos := HexMath.parse_key(str(view["players"][viewer].get("hq_key", "1,4")))

	for k in tiles.keys():
		var t: Dictionary = tiles[k]
		if not t.get("enclave", {}).is_empty():
			continue
		if _find_view_army_at(k, 1 - viewer) != "":
			continue
		if ct == "facility":
			var fk_c := str(card.get("facility_kind", ""))
			if MatchEngine.is_fob_kind(fk_c):
				if MatchEngine.is_valid_fob_hex_in_state(view, viewer, k):
					_board.deploy_highlights[k] = true
			elif supplied.has(k) and t.get("facility", {}).is_empty():
				if fk_c != "collector" or not t.get("resource", {}).is_empty():
					_board.deploy_highlights[k] = true
		else:
			var fac: Dictionary = t.get("facility", {})
			var fk_h := str(fac.get("facility_kind", ""))
			var is_base := not fac.is_empty() and int(fac.get("owner", -1)) == viewer and (str(fac.get("card_type", "")) == "hq" or fk_h == "firebase" or fk_h == "outpost")
			var ex_aid := _find_view_army_at(k, viewer)
			var can_embark_here := false
			if ex_aid != "" and MatchEngine.is_troop_card(card) and supplied.has(k):
				if MatchEngine.get_cargo_free_slots(view["armies"][ex_aid]) > 0:
					can_embark_here = true
			var is_ion_v: bool = str(view.get("weather", "")) == "ion_storm"
			var has_orb_v := false
			var hq_t: Dictionary = tiles.get(str(view["players"][viewer].get("hq_key", "")), {}).get("facility", {})
			if ct == "unit" and str(card.get("subtype", "")) == "infantry" and int(card.get("tier", 1)) <= 2 and hq_t.get("abilities", []).has("orbital_drop_doctrine"):
				has_orb_v = true
			var drop_r_v := 5
			for fkv in tiles.keys():
				var fv: Dictionary = tiles[fkv].get("facility", {})
				if not fv.is_empty() and int(fv.get("owner", -1)) == viewer and str(fv.get("facility_kind", "")) == "airbase":
					drop_r_v = 7
					break
			var is_drop: bool = (not is_ion_v) and (card.get("abilities", []).has("drop_pod") or has_orb_v) and str(t.get("fog", "")) == "visible" and HexMath.distance(hq_pos, HexMath.parse_key(k)) <= drop_r_v
			var adj_base := false
			if supplied.has(k):
				for nb in HexMath.neighbors(HexMath.parse_key(k), int(view["map"]["width"]), int(view["map"]["height"])):
					var nf: Dictionary = tiles[HexMath.key(nb)].get("facility", {})
					var nfk := str(nf.get("facility_kind", ""))
					if not nf.is_empty() and int(nf.get("owner", -1)) == viewer and (str(nf.get("card_type", "")) == "hq" or nfk == "firebase" or nfk == "outpost"):
						adj_base = true
						break
			if is_base or can_embark_here or is_drop or adj_base:
				if ex_aid == "":
					_board.deploy_highlights[k] = true
				else:
					var ex_ar: Dictionary = view["armies"][ex_aid]
					if ct == "hero" and ex_ar.get("hero", {}).is_empty():
						_board.deploy_highlights[k] = true
					elif ct == "unit" and ex_ar.get("units", []).is_empty() and not ex_ar.get("hero", {}).is_empty():
						_board.deploy_highlights[k] = true
					elif can_embark_here:
						_board.embark_highlights[k] = true
		if NetworkManager.is_tutorial_active():
			var tst_d := NetworkManager.tutorial.get_current_step()
			var req_tk := str(tst_d.get("allowed", {}).get("target_key", ""))
			if req_tk != "" and _board.deploy_highlights.has(req_tk):
				_board.deploy_highlights.clear()
				_board.embark_highlights.clear()
				_board.deploy_highlights[req_tk] = true
	_refresh_tutorial_overlay()


func _on_hex_clicked(tile_key: String, button_index: int) -> void:
	if view.is_empty():
		return
	var viewer := int(view["viewer"])
	var my_turn: bool = view["phase"] == "action" and int(view["active_player"]) == viewer

	if button_index == MOUSE_BUTTON_RIGHT:
		_clear_selection()
		_rebuild_hand(view["players"][viewer]["hand"])
		return

	# Strict Tutorial UI Lock on Hex Clicks (still lets player inspect enemy/friendly hex info!)
	if NetworkManager.is_tutorial_active() and my_turn:
		var tst_h := NetworkManager.tutorial.get_current_step()
		var hall: Dictionary = tst_h.get("allowed", {})
		var htype := str(hall.get("type", ""))
		if htype == "DEPLOY_CARD":
			var req_tk := str(hall.get("target_key", ""))
			if _pending_mode != "deploy" or tile_key != req_tk:
				_refresh_inspector(tile_key)
				NoirAudio.play_sfx("error")
				_show_toast(str(tst_h.get("reject_hint", "Select the highlighted card, then click the highlighted hex.")))
				return
		elif htype == "PLAY_SUPPLY_DROP":
			var hq_sd := str(view["players"][viewer].get("hq_key", ""))
			if _pending_mode != "supply_drop" or tile_key != hq_sd:
				_refresh_inspector(tile_key)
				NoirAudio.play_sfx("error")
				_show_toast(str(tst_h.get("reject_hint", "Click the highlighted Supply Drop twice or click your HQ.")))
				return
		elif htype == "BRIBE_ENCLAVE":
			var req_bk := str(hall.get("target_key", ""))
			if tile_key != req_bk:
				_refresh_inspector(tile_key)
				NoirAudio.play_sfx("error")
				_show_toast(str(tst_h.get("reject_hint", "Click the highlighted Enclave hex, then click [BRIBE ENCLAVE].")))
				return
		elif htype == "MOVE_ARMY":
			var req_fk := str(hall.get("from_key", ""))
			var req_tk2 := str(hall.get("target_key", ""))
			if _pending_mode == "move" and tile_key == req_tk2:
				pass # Legal tutorial move target!
			elif tile_key == req_fk:
				pass # Legal tutorial army selection!
			else:
				_refresh_inspector(tile_key)
				NoirAudio.play_sfx("error")
				_show_toast(str(tst_h.get("reject_hint", "Click the highlighted hex to continue training.")))
				return
		else:
			_refresh_inspector(tile_key)
			NoirAudio.play_sfx("error")
			_show_toast(str(tst_h.get("reject_hint", "Follow the highlighted tutorial move.")))
			return

	# Execute Pending Mode
	if my_turn and _pending_mode == "supply_drop" and _board.deploy_highlights.has(tile_key):
		NoirAudio.play_sfx("deploy")
		var cidx_sd := _selected_hand_idx
		_clear_selection()
		NetworkManager.send_match_action({"type": "PLAY_SUPPLY_DROP", "card_index": cidx_sd})
		return

	if my_turn and _pending_mode == "operation" and _board.deploy_highlights.has(tile_key):
		NoirAudio.play_sfx("deploy")
		var cidx_op := _selected_hand_idx
		_clear_selection()
		NetworkManager.send_match_action({"type": "PLAY_OPERATION", "card_index": cidx_op})
		return

	if my_turn and _pending_mode == "silo_bombard" and _board.covert_highlights.has(tile_key):
		NoirAudio.play_sfx("combat")
		var fk_silo := _selected_army_id
		_clear_selection()
		NetworkManager.send_match_action({"type": "SILO_BOMBARD", "from_key": fk_silo, "target_key": tile_key})
		return

	if my_turn and _pending_mode == "deploy" and (_board.deploy_highlights.has(tile_key) or _board.embark_highlights.has(tile_key)):
		NoirAudio.play_sfx("deploy")
		var cidx := _selected_hand_idx
		_clear_selection()
		NetworkManager.send_match_action({"type": "DEPLOY_CARD", "card_index": cidx, "target_key": tile_key})
		return

	if my_turn and _pending_mode == "unload" and _board.unload_highlights.has(tile_key):
		NoirAudio.play_sfx("deploy")
		var carrier_id := _selected_army_id
		var cg_idx := _selected_cargo_idx
		_clear_selection()
		NetworkManager.send_match_action({"type": "UNLOAD_CARGO", "army_id": carrier_id, "cargo_index": cg_idx, "target_key": tile_key})
		return

	if my_turn and _pending_mode == "tech" and _board.deploy_highlights.has(tile_key):
		var target_aid := _find_view_army_at(tile_key, viewer)
		if target_aid != "":
			NoirAudio.play_sfx("deploy")
			var cidx2 := _selected_hand_idx
			_clear_selection()
			NetworkManager.send_match_action({"type": "ATTACH_TECH", "card_index": cidx2, "army_id": target_aid})
			return

	if my_turn and _pending_mode in ["spy", "sabotage", "assassinate"] and _board.covert_highlights.has(tile_key):
		NoirAudio.play_sfx("alert")
		var op := _pending_mode
		var aid := _selected_army_id
		_clear_selection()
		NetworkManager.send_match_action({"type": "COVERT_OP", "army_id": aid, "op": op, "target_key": tile_key})
		return

	if my_turn and _pending_mode == "defoliate" and _board.covert_highlights.has(tile_key):
		NoirAudio.play_sfx("combat")
		var aid := _selected_army_id
		_clear_selection()
		NetworkManager.send_match_action({"type": "DEFOLIATE_HEX", "army_id": aid, "target_key": tile_key})
		return

	if my_turn and _pending_mode == "smoke" and _board.covert_highlights.has(tile_key):
		NoirAudio.play_sfx("deploy")
		var aid_sm := _selected_army_id
		_clear_selection()
		NetworkManager.send_match_action({"type": "SMOKE_HEX", "army_id": aid_sm, "target_key": tile_key})
		return

	if my_turn and _pending_mode == "smoke_card" and _board.covert_highlights.has(tile_key):
		NoirAudio.play_sfx("deploy")
		var cidx_sm := _selected_hand_idx
		_clear_selection()
		NetworkManager.send_match_action({"type": "SMOKE_HEX", "card_index": cidx_sm, "target_key": tile_key})
		return

	if my_turn and _pending_mode == "move" and (_board.move_highlights.has(tile_key) or _board.embark_highlights.has(tile_key) or _board.attack_highlights.has(tile_key)):
		var is_atk_click := _board.attack_highlights.has(tile_key)
		NoirAudio.play_sfx("combat" if is_atk_click else "move")
		var aid := _selected_army_id
		_clear_selection()
		var act_type := "MOVE_ARMY" if (not is_atk_click or NetworkManager.is_tutorial_active()) else "STAGE_ATTACK"
		NetworkManager.send_match_action({"type": act_type, "army_id": aid, "target_key": tile_key})
		return

	# Helpful LOS / Min-Range / Anti-Air feedback if player clicks a hostile hex inside weapon range that was blocked!
	if my_turn and _pending_mode == "move" and _selected_army_id != "" and view["armies"].has(_selected_army_id):
		var sel_a: Dictionary = view["armies"][_selected_army_id]
		var ea_blk_id := _find_view_army_at(tile_key, 1 - viewer)
		var tb_blk: Dictionary = view["map"]["tiles"][tile_key]
		var has_hostile_blk: bool = ea_blk_id != "" or (not tb_blk.get("facility", {}).is_empty() and int(tb_blk["facility"].get("owner", -1)) == (1 - viewer)) or (not tb_blk.get("enclave", {}).is_empty())
		var dist_blk := HexMath.distance(Vector2i(int(sel_a["x"]), int(sel_a["y"])), HexMath.parse_key(tile_key))
		if has_hostile_blk and dist_blk > 0 and dist_blk <= MatchEngine.get_army_attack_range(sel_a):
			var abk_blk := MatchEngine.build_visible_armies_by_key(view["armies"])
			var tgt_blk: Dictionary = view["armies"][ea_blk_id] if ea_blk_id != "" else {}
			var los_blk := MatchEngine.check_attack_los(view["map"]["tiles"], abk_blk, sel_a, tile_key, tgt_blk)
			if not bool(los_blk["ok"]):
				NoirAudio.play_sfx("error")
				_show_toast(str(los_blk["reason"]).to_upper())
				return

	# Otherwise select hex & highlight friendly unit movement / embark / adjacent attack targets!
	_clear_selection()
	_rebuild_hand(view["players"][viewer]["hand"])
	_refresh_inspector(tile_key)

	var my_aid := _find_view_army_at(tile_key, viewer)
	if my_aid == "" and NetworkManager.is_tutorial_active():
		_refresh_tutorial_overlay()
	if my_turn and my_aid != "":
		var my_army: Dictionary = view["armies"][my_aid]
		var has_cargo: bool = not my_army.get("cargo", []).is_empty()
		if str(my_army.get("committed_to", "")) != "":
			if has_cargo:
				_show_toast("ATTACKING [%s] — YOU CAN STILL UNLOAD EMBARKED TROOPS (0 AP) FROM THE INSPECTOR!" % str(my_army["committed_to"]))
			else:
				_show_toast("UNIT COMMITTED TO ATTACKING [%s] — RESOLVES IN COMBAT PHASE." % str(my_army["committed_to"]))
		else:
			_selected_army_id = my_aid
			_pending_mode = "move"
			_highlight_army_moves(my_aid)
			if _board.move_highlights.is_empty() and _board.embark_highlights.is_empty() and _board.attack_highlights.is_empty():
				if bool(my_army.get("moved_this_round", false)):
					_show_toast("ALREADY MOVED — NO ENEMIES IN ATTACK RANGE.")
			if NetworkManager.is_tutorial_active():
				var tst_m := NetworkManager.tutorial.get_current_step()
				var req_mt := str(tst_m.get("allowed", {}).get("target_key", ""))
				if req_mt != "":
					var was_att := _board.attack_highlights.has(req_mt)
					_board.move_highlights.clear()
					_board.embark_highlights.clear()
					_board.attack_highlights.clear()
					if was_att:
						_board.attack_highlights[req_mt] = true
					else:
						_board.move_highlights[req_mt] = true
					_board.queue_redraw()
			_refresh_tutorial_overlay()


func _highlight_army_moves(army_id: String) -> void:
	if not view["armies"].has(army_id):
		return
	var viewer := int(view["viewer"])
	var enemy := 1 - viewer
	var army: Dictionary = view["armies"][army_id]
	var start := Vector2i(int(army["x"]), int(army["y"]))
	var width := int(view["map"]["width"])
	var height := int(view["map"]["height"])
	var tiles: Dictionary = view["map"]["tiles"]

	# 1. Hostile Attack Targets + Weapon Range Envelope (respects LOS, 1-row bypass, Artillery min range 2 & no Aircraft!)
	var max_rng := MatchEngine.get_army_attack_range(army)
	var direct_rng := MatchEngine.get_army_direct_range(army)
	var indirect_rng := MatchEngine.get_army_indirect_range(army)
	var min_vis_rng := MatchEngine.ARTILLERY_MIN_RANGE if (direct_rng == 0 and indirect_rng > 0) else 1
	var vis_keys_v: Dictionary = view.get("visible_keys", {})
	var abk_v := MatchEngine.build_visible_armies_by_key(view["armies"])
	var att_is_fly := MatchEngine.is_flying_army(army)
	if str(army.get("committed_to", "")) == "" and not bool(army.get("smoked_this_round", false)) and not bool(army.get("cloaked_this_round", false)) and int(view["players"][viewer].get("ap", 0)) >= 1:
		if max_rng >= 2 and min_vis_rng <= 1:
			_board.range_highlights[HexMath.key(start)] = true
		for pos in HexMath.hexes_in_radius(start, max_rng, width, height):
			var dist := HexMath.distance(start, pos)
			if dist <= 0 or dist > max_rng:
				continue
			var tk := HexMath.key(pos)
			if max_rng >= 2 and dist >= min_vis_rng:
				_board.range_highlights[tk] = true
			var t: Dictionary = tiles[tk]
			var ea_id := _find_view_army_at(tk, enemy)
			var has_ea: bool = ea_id != ""
			var has_ef: bool = not t.get("facility", {}).is_empty() and int(t["facility"].get("owner", -1)) == enemy
			var has_enc: bool = not t.get("enclave", {}).is_empty()
			if dist >= 2:
				# Standoff fire requires active spotter visibility (detected army or currently visible facility/enclave)
				has_ef = has_ef and vis_keys_v.has(tk)
				has_enc = has_enc and vis_keys_v.has(tk)
			if has_ea or has_ef or has_enc:
				var tgt_a_v: Dictionary = view["armies"][ea_id] if has_ea else {}
				var los_v := MatchEngine.check_attack_los(tiles, abk_v, army, tk, tgt_a_v)
				if not bool(los_v["ok"]):
					continue
				var tgt_f_v: Dictionary = t["facility"] if has_ef else {}
				var tgt_e_v: Dictionary = t["enclave"] if has_enc else {}
				var is_out := MatchEngine.defender_is_outranged(tgt_a_v, tgt_f_v, tgt_e_v, dist, att_is_fly)
				_board.attack_highlights[tk] = {"distance": dist, "outranged": is_out}

	# 2. Movement & Embark Destinations (only if unit hasn't already moved/unloaded this round)
	if bool(army.get("moved_this_round", false)) or bool(army.get("unloaded_this_round", false)) or str(army.get("committed_to", "")) != "":
		_board.queue_redraw()
		return

	var min_move := 99
	var is_deep_scout := true
	var has_spearhead := false
	for u in army["units"]:
		min_move = mini(min_move, int(u.get("move", 1)))
		var uabs: Array = u.get("abilities", [])
		var usub := str(u.get("subtype", ""))
		if usub != "recon" and usub != "spy" and int(u.get("stealth", 0)) < 3:
			is_deep_scout = false
		if uabs.has("siege") or uabs.has("breakthrough") or uabs.has("mobile_spawn"):
			has_spearhead = true
	if not army["hero"].is_empty():
		if army["units"].is_empty():
			min_move = mini(min_move, int(army["hero"].get("move", 2)))
		var habs: Array = army["hero"].get("abilities", [])
		var hsub := str(army["hero"].get("subtype", ""))
		if hsub != "recon" and hsub != "spy" and int(army["hero"].get("stealth", 0)) < 3:
			is_deep_scout = false
		if habs.has("siege") or habs.has("breakthrough") or habs.has("mobile_spawn"):
			has_spearhead = true
	if min_move == 99 or min_move <= 0:
		_board.queue_redraw()
		return
	if min_move >= 3:
		has_spearhead = true

	var squall_g: bool = str(view.get("weather", "")) == "monsoon_squall"
	var all_air: bool = (not squall_g) and MatchEngine.is_flying_army(army)
	var enemy_by_k: Dictionary = {}
	var no_pass: Dictionary = {}
	var no_stop: Dictionary = {}

	for a in view["armies"].values():
		var ak := HexMath.key(Vector2i(int(a["x"]), int(a["y"])))
		if int(a["owner"]) == enemy:
			enemy_by_k[ak] = a
			no_stop[ak] = true
		elif str(a["id"]) != army_id:
			var mover_solo_h: bool = army.get("units", []).is_empty() and not army.get("hero", {}).is_empty()
			var dest_solo_h: bool = a.get("units", []).is_empty() and not a.get("hero", {}).is_empty()
			var can_pair: bool = (mover_solo_h and a.get("hero", {}).is_empty()) or (dest_solo_h and army.get("hero", {}).is_empty() and army.get("units", []).size() == 1)
			var can_embark: bool = MatchEngine.can_army_embark_into(army, a)
			if not can_pair and not can_embark:
				no_stop[ak] = true

	for k in tiles.keys():
		var t2: Dictionary = tiles[k]
		var has_enc2: bool = not t2.get("enclave", {}).is_empty()
		var has_ef2: bool = not t2.get("facility", {}).is_empty() and int(t2["facility"].get("owner", -1)) == enemy
		var has_ea2: bool = enemy_by_k.has(k)
		if has_ea2 or has_ef2 or has_enc2:
			no_stop[k] = true
			if all_air:
				if MatchEngine.hex_blocks_air_overflight(t2, enemy_by_k.get(k, {})):
					no_pass[k] = true
			else:
				no_pass[k] = true

	var reach := HexMath.compute_reachable(start, min_move, all_air, tiles, width, height, {}, no_pass, false, no_stop)
	var supplied := _board.supplied_hexes
	var max_expedition := 3 if has_spearhead else 1
	for k in reach.keys():
		var in_sup := all_air or is_deep_scout or supplied.has(k)
		if not in_sup:
			for sk in supplied.keys():
				if HexMath.distance(HexMath.parse_key(k), HexMath.parse_key(sk)) <= max_expedition:
					in_sup = true
					break
		if not in_sup:
			continue
		var faid := _find_view_army_at(k, viewer)
		if faid != "" and faid != army_id and MatchEngine.can_army_embark_into(army, view["armies"][faid]):
			_board.embark_highlights[k] = true
		else:
			_board.move_highlights[k] = true
	_board.queue_redraw()


func _refresh_inspector(tile_key: String) -> void:
	_inspected_hex_key = tile_key
	_bribe_enclave_btn = null
	for ch in _context_actions.get_children():
		ch.queue_free()
	for ch in _feature_box.get_children():
		ch.queue_free()
	for ch in _force_box.get_children():
		ch.queue_free()
	if not view["map"]["tiles"].has(tile_key):
		return

	var viewer := int(view["viewer"])
	var my_turn: bool = view["phase"] == "action" and int(view["active_player"]) == viewer
	var t: Dictionary = view["map"]["tiles"][tile_key]
	var terrain := str(t.get("terrain", "unknown"))
	var tinfo: Dictionary = HexMath.TERRAIN_INFO.get(terrain, {
		"name": "Unexplored Canopy",
		"move_cost": 0,
		"defense_mod": 0,
		"stealth_mod": 0,
		"recon_mod": 0,
		"description": "Send Recon scouts to lift Fog of War."
	})

	var is_sup: bool = _board.supplied_hexes.has(tile_key)
	_inspect_title.text = "HEX [%s]" % tile_key
	_inspect_sector_tag.text = "IN SUPPLY" if is_sup else "FRONTIER"
	_inspect_sector_tag.add_theme_color_override("font_color", ThemePalette.SIGNAL_VOLT if is_sup else ThemePalette.TEXT_MUTED)
	_inspect_terrain_lbl.text = str(tinfo["name"]).to_upper()
	# Show ONLY special non-stat rules (the 3 stat boxes below already display DEF / STEALTH / MOVE!)
	var special_rule := ""
	match terrain:
		"canopy":
			special_rule = "2+ Canopy hexes block low-ground direct fire."
		"ridge":
			special_rule = "Blocks low-ground LOS & spotting. Elevated firing position."
		"river":
			special_rule = "Slow ground crossing. Open line of sight."
		"spore":
			special_rule = "Dense spore mist — ideal for stealth & ambush."
		"unknown":
			special_rule = "Send Recon scouts to lift Fog of War."
	_inspect_desc_lbl.text = special_rule
	_inspect_desc_lbl.visible = (special_rule != "")
	_inspect_ter_tex.texture = CardDB.get_terrain_art(terrain) if terrain != "unknown" else null

	# 3-Cell Terrain Modifier Matrix
	var def_m: int = int(tinfo.get("defense_mod", 0))
	var stl_m: int = int(tinfo.get("stealth_mod", 0))
	var mov_c: int = int(tinfo.get("move_cost", 0))
	_ter_def_lbl.text = ("+%d" % def_m) if def_m > 0 else ("00" if terrain != "unknown" else "--")
	_ter_def_lbl.add_theme_color_override("font_color", ThemePalette.SIGNAL_CYAN if def_m > 0 else ThemePalette.TEXT_FAINT)
	_ter_stl_lbl.text = ("+%d" % stl_m) if stl_m > 0 else (("%d" % stl_m) if stl_m < 0 else ("00" if terrain != "unknown" else "--"))
	_ter_stl_lbl.add_theme_color_override("font_color", ThemePalette.SIGNAL_VOLT if stl_m > 0 else (ThemePalette.SIGNAL_RED if stl_m < 0 else ThemePalette.TEXT_FAINT))
	_ter_mov_lbl.text = ("%02d" % mov_c) if mov_c > 0 else "--"
	_ter_mov_lbl.add_theme_color_override("font_color", ThemePalette.BONE_WHITE if mov_c > 0 else ThemePalette.TEXT_FAINT)

	# Dynamic Feature Strips (Grove / Resource Node / Facility / Neutral Enclave)
	var fac: Dictionary = t.get("facility", {})
	if bool(t.get("is_grove", false)):
		var g_own := int(t.get("grove_scoring_owner", t.get("owner", -1)))
		var g_con := bool(t.get("grove_contested", false))
		var otxt := "UNHELD · HOLD FOR +1VP"
		var ocol: Color = ThemePalette.SIGNAL_CYAN
		if g_con:
			otxt = "CONTESTED (0 VP)"
			ocol = ThemePalette.SIGNAL_AMBER
		elif g_own == viewer:
			otxt = "SCORING +1 VP/R"
			ocol = ThemePalette.SIGNAL_VOLT
		elif g_own >= 0:
			otxt = "ENEMY +1 VP/R"
			ocol = ThemePalette.SIGNAL_RED
		_feature_box.add_child(_make_feature_strip("★ RESIN GROVE", otxt, ocol))

	if MatchEngine.is_tile_smoked(t):
		_feature_box.add_child(_make_feature_strip("SMOKE SCREEN", "BLOCKS RNG 2+ · +2 STL · 1 TURN", Color(0.82, 0.88, 0.92)))

	var res: Dictionary = t.get("resource", {})
	if not res.is_empty():
		var rk := str(res.get("type", "resin"))
		var ry := int(res.get("yield", 1))
		var rcol: Color = ThemePalette.RESOURCE_COLORS.get(rk, ThemePalette.SIGNAL_AMBER)
		var is_col_here: bool = (not fac.is_empty()) and str(fac.get("facility_kind", "")) == "collector"
		var r_badge := ""
		var r_strip_col := rcol
		if is_col_here:
			if int(fac.get("disabled_rounds", 0)) > 0:
				r_badge = "COLLECTOR OFFLINE"
				r_strip_col = ThemePalette.SIGNAL_RED
			else:
				var h_yd := ry + (1 if fac.get("abilities", []).has("harvest_bonus") else 0)
				r_badge = "HARVESTING +%d/R" % h_yd
				r_strip_col = ThemePalette.SIGNAL_VOLT if int(fac.get("owner", -1)) == viewer else ThemePalette.SIGNAL_RED
		elif is_sup:
			r_badge = "BUILD COLLECTOR (+%d/R)" % (ry + 1)
		else:
			r_badge = "YIELD %d · NEEDS SUPPLY" % ry
			r_strip_col = ThemePalette.TEXT_MUTED
		_feature_box.add_child(_make_feature_strip("%s NODE" % rk.to_upper(), r_badge, r_strip_col, rk))

	if not fac.is_empty():
		var is_mine_f: bool = int(fac.get("owner", -1)) == viewer
		var dis: String = " [OFFLINE %dR]" % int(fac.get("disabled_rounds", 0)) if int(fac.get("disabled_rounds", 0)) > 0 else ""
		var fcol: Color = ThemePalette.SIGNAL_VOLT if is_mine_f else ThemePalette.SIGNAL_RED
		_feature_box.add_child(_make_feature_strip("%s%s" % [str(fac["name"]).to_upper(), dis], "HP %d/%d · D%d" % [int(fac["hp"]), int(fac["max_hp"]), int(fac["defense"])], fcol))
		var fkind_i := str(fac.get("facility_kind", ""))
		if is_mine_f and my_turn and int(fac.get("disabled_rounds", 0)) <= 0:
			if fkind_i == "market" and not bool(view["players"][viewer].get("market_used_this_round", false)):
				var my_r: Dictionary = view["players"][viewer].get("resources", {})
				var best_from := "resin"
				var best_fv := -1
				var best_to := "manpower"
				var best_tv := 999
				for rk_m in ["manpower", "alloy", "juice", "resin"]:
					var rv_m := int(my_r.get(rk_m, 0))
					if rv_m > best_fv:
						best_fv = rv_m
						best_from = rk_m
					if rv_m < best_tv:
						best_tv = rv_m
						best_to = rk_m
				if best_fv >= 2 and best_from != best_to:
					var rf_c := best_from
					var rt_c := best_to
					_context_actions.add_child(_make_order_button("TRADE 2 %s -> 1 %s" % [rf_c.substr(0, 2).to_upper(), rt_c.substr(0, 2).to_upper()], "0 AP", ThemePalette.SIGNAL_CYAN, func():
						NetworkManager.send_match_action({"type": "CONVERT_RESOURCE", "from": rf_c, "to": rt_c})
					))
			elif fkind_i == "silo" and not bool(fac.get("fired_this_round", false)):
				_context_actions.add_child(_make_order_button("BALLISTIC BARRAGE", "1AP · 1JU · RNG %d-%d" % [MatchEngine.ARTILLERY_MIN_RANGE, MatchEngine.SILO_BOMBARD_RANGE], ThemePalette.SIGNAL_AMBER, func():
					_selected_army_id = tile_key
					_pending_mode = "silo_bombard"
					_board.clear_highlights()
					var sp_s := HexMath.parse_key(tile_key)
					var vis_sb: Dictionary = view.get("visible_keys", {})
					var enemy_sb := 1 - viewer
					for tk_b in view["map"]["tiles"].keys():
						var dist_sb := HexMath.distance(sp_s, HexMath.parse_key(tk_b))
						if dist_sb >= MatchEngine.ARTILLERY_MIN_RANGE and dist_sb <= MatchEngine.SILO_BOMBARD_RANGE:
							_board.range_highlights[tk_b] = true
							var tb_d: Dictionary = view["map"]["tiles"][tk_b]
							if MatchEngine.is_tile_smoked(view["map"]["tiles"][tile_key]) or MatchEngine.is_tile_smoked(tb_d):
								continue
							var eaid_sb := _find_view_army_at(tk_b, enemy_sb)
							var has_det_e: bool = eaid_sb != "" and not MatchEngine.is_flying_army(view["armies"][eaid_sb])
							var has_vis_f: bool = vis_sb.has(tk_b) and not tb_d.get("facility", {}).is_empty() and int(tb_d["facility"].get("owner", -1)) == enemy_sb
							if has_det_e or has_vis_f:
								_board.covert_highlights[tk_b] = true
					_board.queue_redraw()
					_show_toast("Select spotted ground target within range %d-%d for Ballistic Silo Barrage (cannot target Aircraft)." % [MatchEngine.ARTILLERY_MIN_RANGE, MatchEngine.SILO_BOMBARD_RANGE])
				))

	var enc: Dictionary = t.get("enclave", {})
	if not enc.is_empty():
		_feature_box.add_child(_make_feature_strip("ENCLAVE: %s" % str(enc["name"]).to_upper(), CardDB.format_cost(enc["bribe_cost"]), ThemePalette.SIGNAL_AMBER))
		if my_turn:
			_bribe_enclave_btn = _make_order_button("BRIBE ENCLAVE", "1AP · %s" % CardDB.format_cost(enc["bribe_cost"]), ThemePalette.SIGNAL_AMBER, func():
				NetworkManager.send_match_action({"type": "BRIBE_ENCLAVE", "target_key": tile_key})
			)
			_context_actions.add_child(_bribe_enclave_btn)

	# Spy Intel Bonus Display
	if int(view.get("spy_intel_rounds", 0)) > 0:
		var opp: Dictionary = view["players"][1 - viewer]
		var hnames: Array[String] = []
		for hc in opp.get("hand", []):
			hnames.append(str(hc["name"]))
		_feature_box.add_child(_make_feature_strip("SPY WIRETAP (%dR)" % int(view["spy_intel_rounds"]), "%d CARDS" % hnames.size(), ThemePalette.SIGNAL_ORANGE))

	# Structured Garrison / Force Dossier
	var found_army := false
	for aid in view["armies"].keys():
		var a: Dictionary = view["armies"][aid]
		if HexMath.key(Vector2i(int(a["x"]), int(a["y"]))) == tile_key:
			found_army = true
			var mine: bool = int(a["owner"]) == viewer
			var stl: bool = bool(a.get("stealthed", false))
			var acol: Color = ThemePalette.SIGNAL_VOLT if mine else ThemePalette.SIGNAL_RED

			var fhdr := HBoxContainer.new()
			fhdr.alignment = BoxContainer.ALIGNMENT_CENTER
			fhdr.add_theme_constant_override("separation", 6)
			_force_box.add_child(fhdr)

			var sq := ColorRect.new()
			sq.custom_minimum_size = Vector2(6, 6)
			sq.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			sq.color = acol
			fhdr.add_child(sq)

			var fl := Label.new()
			fl.text = "YOUR GARRISON" if mine else "HOSTILE FORCE"
			fl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			ThemePalette.style_expanded_label(fl, 8, acol)
			fhdr.add_child(fl)

			var st_pill := PanelContainer.new()
			var spsb := StyleBoxFlat.new()
			var moved_flag: bool = bool(a.get("moved_this_round", false))
			spsb.bg_color = ThemePalette.SIGNAL_CYAN if stl else (ThemePalette.AMBER_DIM if moved_flag else Color(0.06, 0.08, 0.10, 0.9))
			spsb.content_margin_left = 5
			spsb.content_margin_right = 5
			spsb.content_margin_top = 1
			spsb.content_margin_bottom = 1
			st_pill.add_theme_stylebox_override("panel", spsb)
			fhdr.add_child(st_pill)

			var st_l := Label.new()
			st_l.text = "STEALTHED" if stl else ("MOVED" if moved_flag else "READY")
			ThemePalette.style_mono_label(st_l, 7, ThemePalette.BG_CARBON if stl else (ThemePalette.AMBER_LIGHT if moved_flag else ThemePalette.SIGNAL_VOLT), true)
			st_pill.add_child(st_l)

			var has_hero_card: bool = not a["hero"].is_empty()
			if has_hero_card:
				_force_box.add_child(_make_hero_dossier_card(a["hero"], acol))

			var units_arr: Array = a.get("units", [])
			for ui in range(units_arr.size()):
				_force_box.add_child(_make_unit_strip_card(units_arr[ui], acol))

			var cargo_arr: Array = a.get("cargo", [])
			var cap_t := MatchEngine.get_transport_capacity(a)
			if cap_t > 0:
				var cg_hdr := Label.new()
				cg_hdr.text = "APC CARGO BAY (%d/%d) — UNLOAD TO ATTACK" % [cargo_arr.size(), cap_t]
				ThemePalette.style_mono_label(cg_hdr, 7, ThemePalette.SIGNAL_AMBER, true)
				_force_box.add_child(cg_hdr)
				for cu in cargo_arr:
					_force_box.add_child(_make_unit_strip_card(cu, ThemePalette.SIGNAL_AMBER))

			# Cap Garrison scroll height smoothly so Telemetry Feed & Wardeck Dock ALWAYS remain visible!
			var est_h: int = 24 + (68 if has_hero_card else 0) + (units_arr.size() + cargo_arr.size()) * 44 + (16 if cap_t > 0 else 0)
			_force_scroll.custom_minimum_size = Vector2(0, mini(168, est_h))

			if mine and my_turn:
				_add_army_action_buttons(aid, a)
			break

	if not found_army:
		_force_scroll.custom_minimum_size = Vector2(0, 26)
		var empty_bar := PanelContainer.new()
		empty_bar.add_theme_stylebox_override("panel", ThemePalette.make_panel_style(Color(0.025, 0.035, 0.045, 0.8), ThemePalette.LINE_FAINT, 1, 0, 5))
		_force_box.add_child(empty_bar)
		var el := Label.new()
		el.text = "GARRISON  //  SECTOR UNOCCUPIED"
		ThemePalette.style_mono_label(el, 8, ThemePalette.TEXT_FAINT)
		empty_bar.add_child(el)


func _army_can_stealth(army: Dictionary) -> bool:
	for u in army.get("units", []):
		if int(u.get("stealth", 0)) <= 0:
			return false
	if not army.get("hero", {}).is_empty() and int(army["hero"].get("stealth", 0)) <= 0:
		return false
	return (not army.get("units", []).is_empty()) or (not army.get("hero", {}).is_empty())


func _client_has_tactic_doctrine(viewer: int) -> bool:
	if view.is_empty():
		return false
	for t in view.get("map", {}).get("tiles", {}).values():
		var fac: Dictionary = t.get("facility", {})
		if not fac.is_empty() and int(fac.get("owner", -1)) == viewer and int(fac.get("disabled_rounds", 0)) <= 0:
			if str(fac.get("facility_kind", "")) == "college" or fac.get("abilities", []).has("tactician"):
				return true
	for a in view.get("armies", {}).values():
		if int(a.get("owner", -1)) != viewer:
			continue
		if not a.get("hero", {}).is_empty() and a["hero"].get("abilities", []).has("tactician"):
			return true
		for u in a.get("units", []):
			if u.get("abilities", []).has("tactician"):
				return true
	return false


func _add_army_action_buttons(army_id: String, army: Dictionary) -> void:
	# Free 0-AP APC / Transport Chopper Unload Buttons (works even after moving OR while attacking!)
	var cargo_list: Array = army.get("cargo", [])
	for ci in range(cargo_list.size()):
		var ent_c: Dictionary = cargo_list[ci]
		var c_idx := ci
		_context_actions.add_child(_make_order_button(
			"▲ UNLOAD %s" % str(ent_c.get("name", "TROOPS")).to_upper(),
			"0 AP · DROP",
			ThemePalette.SIGNAL_AMBER,
			func(): _enter_unload_mode(army_id, army, c_idx)
		))

	var stl: bool = bool(army.get("stealthed", false))
	var viewer_st := int(view.get("viewer", 0))
	if stl or MatchEngine.can_army_enter_stealth(view, viewer_st, army):
		_context_actions.add_child(_make_order_button(
			"BREAK STEALTH" if stl else "ENTER STEALTH",
			"0 AP" if stl else "1 AP · NEXT RND AMBUSH",
			ThemePalette.SIGNAL_CYAN,
			func(): NetworkManager.send_match_action({"type": "TOGGLE_STEALTH", "army_id": army_id})
		))

	for op in ["spy", "sabotage", "assassinate", "defoliate"]:
		if _army_has_ability(army, op):
			var op_id: String = op
			var col: Color = ThemePalette.SIGNAL_ORANGE if op != "defoliate" else ThemePalette.SIGNAL_AMBER
			_context_actions.add_child(_make_order_button(
				"%s TARGET" % op.to_upper(),
				"1AP · 1JU",
				col,
				func(): _enter_targeted_op(army_id, army, op_id)
			))

	if MatchEngine.army_can_smoke(army) and str(army.get("committed_to", "")) == "" and not bool(army.get("smoked_this_round", false)):
		var sm_rng := MatchEngine.get_army_attack_range(army)
		_context_actions.add_child(_make_order_button(
			"SMOKE SHELL",
			"1AP · RNG %d" % sm_rng,
			Color(0.82, 0.88, 0.92),
			func(): _enter_smoke_mode(army_id, army)
		))


func _enter_unload_mode(army_id: String, army: Dictionary, cargo_idx: int) -> void:
	_clear_selection()
	_selected_army_id = army_id
	_selected_cargo_idx = cargo_idx
	_pending_mode = "unload"
	var viewer := int(view["viewer"])
	var enemy := 1 - viewer
	var cpos := Vector2i(int(army["x"]), int(army["y"]))
	var tiles: Dictionary = view["map"]["tiles"]
	for nb in HexMath.neighbors(cpos, int(view["map"]["width"]), int(view["map"]["height"])):
		var nk := HexMath.key(nb)
		var t: Dictionary = tiles[nk]
		if _find_view_army_at(nk, viewer) != "" or _find_view_army_at(nk, enemy) != "":
			continue
		if not t.get("enclave", {}).is_empty():
			continue
		if not t.get("facility", {}).is_empty() and int(t["facility"].get("owner", -1)) == enemy:
			continue
		_board.unload_highlights[nk] = true
	if _board.unload_highlights.is_empty():
		_show_toast("NO FREE ADJACENT HEX TO UNLOAD TROOPS.")
		_clear_selection()
	else:
		_show_toast("CLICK ANY [▲ DROP] HEX TO UNLOAD TROOPS (0 AP — READY TO ATTACK!).")
	_board.queue_redraw()


func _enter_targeted_op(army_id: String, army: Dictionary, op_id: String) -> void:
	_selected_army_id = army_id
	_pending_mode = op_id
	_board.clear_highlights()
	var origin := Vector2i(int(army["x"]), int(army["y"]))
	for p in HexMath.hexes_in_radius(origin, 2, int(view["map"]["width"]), int(view["map"]["height"])):
		_board.covert_highlights[HexMath.key(p)] = true
	_board.queue_redraw()
	_show_toast("Select a MAGENTA hex within range 2 for %s." % op_id.to_upper())


func _enter_smoke_mode(army_id: String, army: Dictionary) -> void:
	_selected_army_id = army_id
	_pending_mode = "smoke"
	_board.clear_highlights()
	var origin := Vector2i(int(army["x"]), int(army["y"]))
	var sm_rng := MatchEngine.get_army_attack_range(army)
	var tiles: Dictionary = view["map"]["tiles"]
	_board.range_highlights[HexMath.key(origin)] = true
	for p in HexMath.hexes_in_radius(origin, sm_rng, int(view["map"]["width"]), int(view["map"]["height"])):
		var pk := HexMath.key(p)
		_board.range_highlights[pk] = true
		if p != origin and not MatchEngine.is_tile_smoked(tiles[pk]):
			_board.covert_highlights[pk] = true
	_board.queue_redraw()
	_show_toast("Select any highlighted hex within range %d to fire a Smoke Shell (1AP · 0JU · blocks Range 2+ fire)." % sm_rng)


func _army_has_ability(army: Dictionary, ab: String) -> bool:
	for u in army["units"]:
		if u.get("abilities", []).has(ab):
			return true
	return not army["hero"].is_empty() and army["hero"].get("abilities", []).has(ab)


# ------------------------------------------------------------------------------
# MODALS: INITIATIVE BID, COMBAT PRIORITY, GAME OVER
# ------------------------------------------------------------------------------

func _try_increment_bid(rk: String) -> void:
	var viewer := int(view["viewer"])
	var me: Dictionary = view["players"][viewer]
	var base := 4 if me["factions"].size() == 1 else 3
	var sum := int(_bid_vals["manpower"]) + int(_bid_vals["alloy"]) + int(_bid_vals["juice"]) + int(_bid_vals["resin"])
	if sum >= MatchEngine.initiative_max_spend(base):
		return
	if int(_bid_vals[rk]) + 1 <= int(me["resources"][rk]):
		_bid_vals[rk] = int(_bid_vals[rk]) + 1
	_refresh_bid_modal()


func _refresh_bid_modal() -> void:
	var viewer := int(view["viewer"])
	var me: Dictionary = view["players"][viewer]
	var base := 4 if me["factions"].size() == 1 else 3
	var spent := 0
	var submitted := bool(me.get("bid_submitted", false))

	for rk in ["manpower", "alloy", "juice", "resin"]:
		spent += int(_bid_vals[rk])

	var prog := MatchEngine.initiative_bid_progress(spent, base)
	var extra := int(prog["bonus_dice"])
	var max_spend := int(prog["max_spend"])

	_bid_base_dice = base
	_bid_total_dice = mini(MatchEngine.MAX_INITIATIVE_DICE, base + extra)
	_bid_round_pill.text = "R%02d // SEALED BID" % int(view.get("round", 1))

	for rk in ["manpower", "alloy", "juice", "resin"]:
		var b := int(_bid_vals[rk])
		var avail := int(me["resources"].get(rk, 0))
		var rcol: Color = ThemePalette.RESOURCE_COLORS[rk]
		var vl: Label = _bid_card_val_lbls[rk]
		vl.text = "%02d" % b
		vl.add_theme_color_override("font_color", ThemePalette.SIGNAL_ORANGE if b > 0 else ThemePalette.TEXT_FAINT)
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
	_refresh_tutorial_overlay()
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


func _on_board_event_visualized(ev: Dictionary) -> void:
	if _ai_banner_panel == null or view.is_empty():
		return
	var viewer: int = int(view.get("viewer", 0))
	var actor: int = int(ev.get("actor", -1))
	var etype: String = str(ev.get("type", ""))
	if actor == viewer and etype != "stage_assault":
		return
	var ab_sb: StyleBoxFlat = _ai_banner_panel.get_theme_stylebox("panel").duplicate()
	if etype == "fog_activity":
		ab_sb.border_color = ThemePalette.SIGNAL_CYAN * Color(1, 1, 1, 0.55)
		_ai_banner_lbl.add_theme_color_override("font_color", ThemePalette.SIGNAL_CYAN)
	elif etype == "stage_assault":
		ab_sb.border_color = ThemePalette.SIGNAL_RED
		_ai_banner_lbl.add_theme_color_override("font_color", Color("#FF9E96"))
	elif etype == "reinforce":
		ab_sb.border_color = ThemePalette.SIGNAL_CYAN
		_ai_banner_lbl.add_theme_color_override("font_color", ThemePalette.SIGNAL_CYAN)
	else:
		ab_sb.border_color = ThemePalette.SIGNAL_AMBER
		_ai_banner_lbl.add_theme_color_override("font_color", ThemePalette.AMBER_LIGHT)
	_ai_banner_panel.add_theme_stylebox_override("panel", ab_sb)
	_ai_banner_lbl.text = str(ev.get("label", "OPPONENT ACTIVITY")).to_upper()
	_ai_banner_panel.visible = true
	_ai_banner_timer = 2.8 if etype != "fog_activity" else 1.2


func _refresh_battle_order_modal() -> void:
	var phase := str(view.get("phase", ""))
	if phase != "combat_order":
		_battle_order_modal.visible = false
		return
	_battle_order_modal.visible = true
	for ch in _battle_order_list.get_children():
		ch.queue_free()

	var viewer := int(view["viewer"])
	var my_pick: bool = int(view.get("active_player", -1)) == viewer
	var battles: Array = view.get("contested_battles", [])
	if my_pick:
		_battle_order_sub.text = "You hold Initiative — choose which contested battle opens on the Combat Stack next."
	else:
		_battle_order_sub.text = "Opponent holds Initiative and is selecting the next engagement order..."

	for i in range(battles.size()):
		var b: Dictionary = battles[i]
		var tk := str(b.get("target_key", ""))
		var tile: Dictionary = view["map"]["tiles"].get(tk, {})
		var ter := str(HexMath.TERRAIN_INFO.get(str(tile.get("terrain", "")), {}).get("name", "Sector")).to_upper()
		var att_idx := int(b.get("attacker_idx", 0))
		var def_idx := int(b.get("defender_idx", -1))
		var att_n := str(view["players"][att_idx]["name"])
		var def_n := "NEUTRAL ENCLAVE" if def_idx < 0 else str(view["players"][def_idx]["name"])
		var flanks: int = b.get("attacker_army_ids", []).size()

		var row := PanelContainer.new()
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var rsb := StyleBoxFlat.new()
		rsb.bg_color = Color(0.04, 0.055, 0.07, 0.96)
		rsb.border_color = ThemePalette.SIGNAL_RED * Color(1, 1, 1, 0.65)
		rsb.set_border_width_all(1)
		rsb.border_width_left = 3
		rsb.set_content_margin_all(10)
		row.add_theme_stylebox_override("panel", rsb)
		_battle_order_list.add_child(row)

		var hb := HBoxContainer.new()
		hb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		hb.alignment = BoxContainer.ALIGNMENT_CENTER
		hb.add_theme_constant_override("separation", 12)
		row.add_child(hb)

		var ivb := VBoxContainer.new()
		ivb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ivb.clip_contents = true
		ivb.add_theme_constant_override("separation", 2)
		hb.add_child(ivb)

		var h1 := Label.new()
		h1.text = "HEX [%s]  //  %s%s" % [tk, ter, "  ·  ★ GROVE" if bool(tile.get("is_grove", false)) else ""]
		h1.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h1.clip_text = true
		h1.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		ThemePalette.style_header_label(h1, 16, ThemePalette.BONE_WHITE)
		ivb.add_child(h1)

		var h2 := Label.new()
		h2.text = "%s (%d FLANK%s)  VS  %s" % [att_n.to_upper(), flanks, "S" if flanks > 1 else "", def_n.to_upper()]
		h2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h2.clip_text = true
		h2.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		h2.tooltip_text = h2.text
		ThemePalette.style_mono_label(h2, 9, ThemePalette.TEXT_MUTED)
		ivb.add_child(h2)

		var pick_b := Button.new()
		pick_b.text = "RESOLVE NEXT  ▶"
		pick_b.custom_minimum_size = Vector2(158, 38)
		pick_b.size_flags_horizontal = Control.SIZE_SHRINK_END
		pick_b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		pick_b.disabled = not my_pick
		ThemePalette.apply_solid_cta_button(pick_b, ThemePalette.SIGNAL_VOLT)
		pick_b.add_theme_font_size_override("font_size", 14)
		var bkey: String = tk
		var bidx: int = i
		pick_b.pressed.connect(func():
			NoirAudio.play_sfx("combat")
			NetworkManager.send_match_action({"type": "CHOOSE_BATTLE", "target_key": bkey, "battle_index": bidx})
		)
		hb.add_child(pick_b)


func _sync_top_bar_combat_dim(combat_open: bool) -> void:
	var mod := Color(0.36, 0.40, 0.44, 1.0) if combat_open else Color.WHITE
	for n in _top_bar_dim_nodes:
		if n != null:
			n.modulate = mod


func _refresh_combat_modal() -> void:
	var phase := str(view.get("phase", ""))
	if phase == "game_over" or (phase != "combat_priority" and phase != "combat_resolved"):
		_combat_modal.visible = false
		_sync_top_bar_combat_dim(false)
		_combat_last_roll_sig = ""
		return
	var combat: Dictionary = view.get("combat", {})
	if combat.is_empty():
		_combat_modal.visible = false
		_sync_top_bar_combat_dim(false)
		_combat_last_roll_sig = ""
		return

	_combat_modal.visible = true
	_sync_top_bar_combat_dim(true)
	if _combat_log_panel != null:
		_combat_log_panel.visible = _combat_log_expanded
	var viewer := int(view["viewer"])
	var att_idx := int(combat["attacker_idx"])
	var def_idx := int(combat["defender_idx"])
	var you_are_att := (att_idx == viewer)
	var you_are_def := (not bool(combat.get("is_neutral", false))) and (def_idx == viewer)
	var att_name := str(view["players"][att_idx]["name"])
	var def_name := "NEUTRAL ENCLAVE" if bool(combat["is_neutral"]) else str(view["players"][def_idx]["name"])
	var stage := str(combat.get("stage", "pre_combat"))
	var is_active := bool(combat.get("active", false)) and phase == "combat_priority"
	var stack: Array = combat.get("stack", [])
	var resolved_stack: Array = combat.get("resolved_stack", [])

	var prio_side := str(combat.get("awaiting_priority", ""))
	var prio_player := def_idx if prio_side == "defender" else att_idx
	var is_my_prio := is_active and (prio_player == viewer)
	var me: Dictionary = view["players"][viewer]
	var my_res: Dictionary = me.get("resources", {})

	# Scan player's hand for Counter & Playable Combat Cards
	var top_enemy_target: Dictionary = CombatResolver.get_top_counter_target(combat, prio_side) if is_my_prio else {}
	var playable_counters: Array = []
	var playable_others: Array = []
	var held_waiting_counters: int = 0
	for i in range(me["hand"].size()):
		var c: Dictionary = me["hand"][i]
		var ct := str(c.get("card_type", ""))
		if ct != "tactic" and ct != "event":
			continue
		var timing := str(c.get("timing", "post_roll" if ct == "tactic" else "any_stack"))
		if is_my_prio and CombatResolver.is_card_playable_in_combat(c, combat, my_res, prio_side):
			if timing == "counter":
				playable_counters.append({"idx": i, "card": c})
			else:
				playable_others.append({"idx": i, "card": c})
		elif is_active and timing == "counter" and CombatResolver._can_afford(my_res, c.get("cost", {})):
			held_waiting_counters += 1

	var has_counter_opp: bool = is_my_prio and (not playable_counters.is_empty()) and (not top_enemy_target.is_empty())
	var top_item: Dictionary = stack[stack.size() - 1] if not stack.is_empty() else {}
	var is_top_enemy: bool = (not top_item.is_empty()) and str(top_item.get("side", "")) != prio_side
	var is_top_fate: bool = (not top_item.is_empty()) and str(top_item.get("kind", "")) == "fate"

	# 1. Header Role Badge, Title, Hex/Terrain Pill & 4-Step Phase Timeline
	var rp_sb: StyleBoxFlat = _combat_role_pill.get_theme_stylebox("panel").duplicate()
	rp_sb.bg_color = ThemePalette.SIGNAL_VOLT if you_are_att else ThemePalette.SIGNAL_CYAN
	_combat_role_pill.add_theme_stylebox_override("panel", rp_sb)
	_combat_role_pill_lbl.text = "YOU: ATTACKER" if you_are_att else "YOU: DEFENDER"
	_combat_role_pill_lbl.add_theme_color_override("font_color", ThemePalette.BG_CARBON)

	var rem_battles: int = view.get("contested_battles", []).size()
	var ter_key := str(combat.get("terrain", "clearing"))
	var def_mod := HexMath.terrain_defense_mod(ter_key)
	var ter_str := "%s%s" % [ter_key.to_upper(), (" (+%d DEF)" % def_mod) if def_mod > 0 else ""]
	var queue_str := ("  ·  +%d MORE" % rem_battles) if rem_battles > 0 else ""
	_combat_title.text = "ENGAGEMENT // HEX [%s]" % str(combat["target_key"])
	_combat_hex_lbl.text = "%s%s" % [ter_str, queue_str]
	_render_combat_stepper(stage, is_active)

	# Side frame highlights: YOUR side = Electric Volt top bar, ENEMY side = Swiss Vermilion top bar
	var att_psb: StyleBoxFlat = _combat_att_panel.get_theme_stylebox("panel").duplicate()
	att_psb.border_color = ThemePalette.SIGNAL_VOLT if you_are_att else ThemePalette.SIGNAL_RED
	_combat_att_panel.add_theme_stylebox_override("panel", att_psb)
	var def_psb: StyleBoxFlat = _combat_def_panel.get_theme_stylebox("panel").duplicate()
	def_psb.border_color = ThemePalette.SIGNAL_VOLT if you_are_def else ThemePalette.SIGNAL_RED
	_combat_def_panel.add_theme_stylebox_override("panel", def_psb)

	# 2. Top Accent Bar & Plain-English Directive Banner (always surfaces opponent's last action!)
	var last_ev := str(combat.get("last_event_summary", ""))
	var last_side := str(combat.get("last_event_side", ""))
	var last_was_opp := (last_side == "attacker" and not you_are_att) or (last_side == "defender" and not you_are_def)
	var opp_prefix := (last_ev + "   |   ") if (last_was_opp and last_ev != "") else ""

	var dir_col := ThemePalette.SIGNAL_VOLT
	var dir_bg := ThemePalette.GRAPHITE_SURFACE
	var pill_txt := "▶ YOUR TURN"
	var pill_ink := ThemePalette.BG_CARBON
	var dir_txt := ""
	var att_won := bool(combat.get("attacker_won", false))
	var you_won := (att_won and you_are_att) or ((not att_won) and you_are_def)

	if not is_active:
		dir_col = ThemePalette.SIGNAL_VOLT if you_won else ThemePalette.SIGNAL_RED
		dir_bg = Color(0.055, 0.082, 0.052, 0.98) if you_won else Color(0.11, 0.036, 0.036, 0.98)
		pill_txt = "✓ HEX SECURED" if (att_won and you_are_att) else ("✓ DEFENSE HELD" if you_won else ("◆ REPELLED" if you_are_att else "✕ HEX LOST"))
		if att_won:
			dir_txt = "%s SECURED HEX [%s]! Review rolled dice & casualties below, then click CONTINUE MATCH." % [att_name.to_upper(), str(combat["target_key"])]
		else:
			dir_txt = "%s HELD HEX [%s] — %s falls back to [%s]. Click CONTINUE MATCH when ready." % [def_name.to_upper(), str(combat["target_key"]), att_name.to_upper(), str(combat.get("from_key", ""))]
	elif not is_my_prio:
		dir_col = ThemePalette.SIGNAL_AMBER
		dir_bg = Color(0.08, 0.06, 0.025, 0.96)
		pill_txt = "OPPONENT TURN"
		dir_txt = "WATCHING %s DECIDE WHETHER TO PLAY A CARD OR PASS..." % (def_name if prio_side == "defender" else att_name).to_upper()
	elif has_counter_opp:
		dir_col = ThemePalette.SIGNAL_RED
		dir_bg = Color(0.13, 0.038, 0.038, 0.98)
		pill_txt = "⚡ COUNTER!"
		dir_txt = "OPPONENT PLAYED [%s] — CLICK YOUR COUNTER CARD BELOW TO CANCEL IT, OR CLICK [LET IT RESOLVE]." % str(top_enemy_target.get("title", "CARD"))
	elif is_top_enemy and is_top_fate:
		dir_col = ThemePalette.SIGNAL_AMBER
		dir_bg = Color(0.08, 0.056, 0.024, 0.96)
		pill_txt = "★ ENEMY FATE"
		dir_txt = "OPPONENT SPENT HERO FATE TO REROLL MISSES — PLAY A COMBAT TACTIC OR CLICK [LET IT REROLL]."
	elif not top_enemy_target.is_empty():
		dir_col = ThemePalette.SIGNAL_RED
		dir_bg = Color(0.10, 0.038, 0.038, 0.96)
		pill_txt = "⚡ ENEMY CARD"
		dir_txt = "OPPONENT PLAYED [%s] — CHAIN A CARD BELOW OR CLICK [LET IT RESOLVE]." % str(top_enemy_target.get("title", "CARD"))
	elif is_top_enemy:
		dir_col = ThemePalette.SIGNAL_RED
		dir_bg = Color(0.10, 0.038, 0.038, 0.96)
		pill_txt = "⚡ ENEMY CARD"
		dir_txt = "OPPONENT PLAYED [%s] (UNCOUNTERABLE) — CHAIN A RESPONSE OR CLICK [LET IT RESOLVE]." % str(top_item.get("title", "CARD"))
	elif not stack.is_empty():
		dir_col = ThemePalette.SIGNAL_VOLT
		dir_bg = ThemePalette.GRAPHITE_SURFACE
		pill_txt = "▶ YOUR CARD"
		dir_txt = "YOUR [%s] IS ON THE STACK — CHAIN ANOTHER CARD OR CLICK [RESOLVE]." % str(top_item.get("title", "CARD"))
	elif stage == "pre_combat":
		dir_col = ThemePalette.SIGNAL_VOLT
		dir_bg = ThemePalette.GRAPHITE_SURFACE
		pill_txt = "01 PRE-COMBAT"
		var other_p := bool(combat.get("attacker_passed", false)) if prio_side == "defender" else bool(combat.get("defender_passed", false))
		var action_hint := "CLICK [ROLL DICE] TO FIGHT" if other_p else "CLICK [PASS / ROLL] TO LET OPPONENT RESPOND & ROLL DICE"
		if not playable_others.is_empty():
			dir_txt = "%sPLAY A PRE-COMBAT CARD BELOW (0 AP), OR %s." % [opp_prefix, action_hint]
		else:
			dir_txt = "%sCOMPARE ARMIES & DICE POOLS (CLICK ANY ENEMY CARD TO INSPECT), THEN %s." % [opp_prefix, action_hint]
	else:
		dir_col = ThemePalette.SIGNAL_AMBER
		dir_bg = Color(0.09, 0.06, 0.024, 0.96)
		pill_txt = "03 DAMAGE"
		var dmg_d := int(combat.get("tentative_att_damage", 0))
		var dmg_a := int(combat.get("tentative_def_damage", 0))
		var my_fate := int(combat["def_fate"]) if prio_side == "defender" else int(combat["att_fate"])
		var opt_str := "SPEND HERO FATE TO REROLL MISSES / PLAY A TACTIC, OR " if (my_fate > 0 or not playable_others.is_empty()) else ""
		dir_txt = "%sDICE ROLLED (DEF -%d DMG · ATT -%d DMG) — %sCLICK [APPLY DAMAGE] TO LOCK IN CASUALTIES." % [opp_prefix, dmg_d, dmg_a, opt_str]

	_combat_top_bar.color = dir_col
	var dsb: StyleBoxFlat = _combat_directive_panel.get_theme_stylebox("panel").duplicate()
	dsb.bg_color = dir_bg
	dsb.border_color = dir_col
	_combat_directive_panel.add_theme_stylebox_override("panel", dsb)
	var dpsb: StyleBoxFlat = _combat_directive_pill.get_theme_stylebox("panel").duplicate()
	dpsb.bg_color = dir_col
	_combat_directive_pill.add_theme_stylebox_override("panel", dpsb)
	_combat_directive_pill_lbl.text = pill_txt
	_combat_directive_pill_lbl.add_theme_color_override("font_color", pill_ink)
	_combat_directive_lbl.text = dir_txt

	# Compute live projected casualties during Post-Roll so every unit card previews exact incoming HP loss / KIA!
	var preview_map: Dictionary = CombatResolver.preview_casualties(combat) if stage == "post_roll" else {}
	var att_hp_after: Dictionary = preview_map.get("att_hp_after", {})
	var def_hp_after: Dictionary = preview_map.get("def_hp_after", {})

	# 3. Render Left Attacker Cards, Center Dice Arena + Stack + Battle Log, Right Defender Cards
	_render_combat_force_panel(
		_combat_att_panel_box, true, att_name, you_are_att,
		combat["att_front"], combat["att_back"], combat["att_hero"],
		combat.get("att_lost_entities", []),
		combat["att_roll"], int(combat["att_fate"]), int(combat["att_overstack"]),
		int(combat["tentative_def_damage"]), stage, combat.get("att_stats", {}), 0, att_hp_after
	)
	_render_combat_force_panel(
		_combat_def_panel_box, false, def_name, you_are_def,
		combat["def_front"], combat["def_back"], combat["def_hero"],
		combat.get("def_lost_entities", []),
		combat["def_roll"], int(combat["def_fate"]), int(combat["def_overstack"]),
		int(combat["tentative_att_damage"]), stage, combat.get("def_stats", {}), def_mod, def_hp_after
	)
	_render_combat_dice_arena(combat, stage, is_active, you_are_att, you_are_def, att_name, def_name)
	_render_combat_stack(stack, resolved_stack, stage, is_active, has_counter_opp, viewer, att_idx)
	_render_combat_battle_log(combat.get("phase_log", []))

	# 4. Bottom Quick-Cast Action Strip (Playable Counters / Fate / Events) + Explicit Consequence CTA
	for ch in _combat_btns_box.get_children():
		ch.queue_free()
	for ch in _combat_cta_host.get_children():
		ch.queue_free()
	_combat_fate_btn = null
	_combat_counter_btn = null
	_combat_cta_btn = null

	if not is_active:
		var status_l := Label.new()
		var aloss: Array = combat.get("att_losses", [])
		var dloss: Array = combat.get("def_losses", [])
		var loss_parts: Array[String] = []
		if not aloss.is_empty():
			loss_parts.append("ATT LOST: %s" % ", ".join(aloss))
		if not dloss.is_empty():
			loss_parts.append("DEF LOST: %s" % ", ".join(dloss))
		status_l.text = "  ·  ".join(loss_parts) if not loss_parts.is_empty() else "NO UNITS DESTROYED IN THIS CLASH."
		ThemePalette.style_mono_label(status_l, 9, ThemePalette.INDUSTRIAL_WHITE if not loss_parts.is_empty() else ThemePalette.TEXT_MUTED, true)
		_combat_btns_box.add_child(status_l)

		var next_t := ("NEXT BATTLE (%d LEFT)  ▶" % rem_battles) if rem_battles > 0 else "CONTINUE MATCH  ▶"
		var next_s := "OPEN NEXT CONTESTED HEX" if rem_battles > 0 else "RETURN TO TACTICAL MAP"
		var close_b := _make_combat_cta_btn(next_t, next_s, ThemePalette.SIGNAL_ORANGE, ThemePalette.BG_CARBON)
		close_b.pressed.connect(func():
			NoirAudio.play_sfx("click")
			NetworkManager.send_match_action({"type": "CONTINUE_COMBAT"})
		)
		_combat_cta_btn = close_b
		_combat_cta_host.add_child(close_b)
		return

	if not is_my_prio:
		var wait_p := PanelContainer.new()
		wait_p.add_theme_stylebox_override("panel", ThemePalette.make_panel_style(Color(0.06, 0.04, 0.025, 0.94), ThemePalette.SIGNAL_ORANGE * Color(1, 1, 1, 0.55), 1, 0, 9))
		var wait_l := Label.new()
		wait_l.text = "OPPONENT (%s) IS CHOOSING A RESPONSE..." % (def_name if prio_side == "defender" else att_name).to_upper()
		ThemePalette.style_mono_label(wait_l, 9, ThemePalette.SIGNAL_ORANGE, true)
		wait_p.add_child(wait_l)
		_combat_btns_box.add_child(wait_p)
		return

	# A. PLAYABLE COUNTER CARDS FIRST
	var tgt_name := str(top_enemy_target.get("title", "ENEMY CARD"))
	for entry in playable_counters:
		var c: Dictionary = entry["card"]
		var cidx: int = int(entry["idx"])
		var is_hijack := str(c.get("effect", {}).get("type", "")) == "hijack_top"
		var sub := ("HIJACK → %s" if is_hijack else "CANCEL → %s") % tgt_name
		var cb := _make_combat_quick_btn(
			"⚡ " + str(c.get("name", "COUNTER")).to_upper(),
			CardDB.format_cost(c.get("cost", {})),
			sub,
			ThemePalette.SIGNAL_ORANGE,
			true
		)
		cb.tooltip_text = CombatResolver.describe_card_effect(c)
		cb.pressed.connect(func():
			NoirAudio.play_sfx("alert")
			NetworkManager.send_match_action({"type": "COMBAT_RESPONSE", "choice": "card", "card_index": cidx})
		)
		if _combat_counter_btn == null:
			_combat_counter_btn = cb
		_combat_btns_box.add_child(cb)

	# B. HERO FATE REROLL (Window 2 — Reroll up to 3 missed/blank dice!)
	var fate_avail := int(combat["def_fate"]) if prio_side == "defender" else int(combat["att_fate"])
	if stage == "post_roll" and fate_avail > 0:
		var is_def_p := (prio_side == "defender")
		var my_roll: Dictionary = combat["def_roll"] if is_def_p else combat["att_roll"]
		var surge_on_p := bool(combat.get("att_stats", {}).get("surge_active", false))
		var misses := 0
		for rv in my_roll.get("rolls", []):
			if is_def_p:
				if CombatResolver.defense_face_kind(int(rv)) == "blank":
					misses += 1
			else:
				var fk := CombatResolver.attack_face_kind(int(rv))
				if fk == "miss" or (fk == "surge" and not surge_on_p):
					misses += 1
		var fb := _make_combat_quick_btn(
			"★ SPEND HERO FATE (%d)" % fate_avail,
			"FREE",
			("REROLL %d BLANK DICE (—)" % mini(3, misses)) if misses > 0 else "NO BLANKS TO REROLL",
			ThemePalette.SIGNAL_AMBER,
			false
		)
		fb.disabled = (misses <= 0)
		fb.pressed.connect(func():
			NoirAudio.play_sfx("alert")
			NetworkManager.send_match_action({"type": "COMBAT_RESPONSE", "choice": "fate"})
		)
		_combat_fate_btn = fb
		_combat_btns_box.add_child(fb)

	# C. OTHER PLAYABLE EVENTS / DROPS / TACTICS
	for entry in playable_others:
		var c2: Dictionary = entry["card"]
		var cidx2: int = int(entry["idx"])
		var tm2 := str(c2.get("timing", "post_roll"))
		var col2 := ThemePalette.INDUSTRIAL_WHITE if tm2 in ["action_or_pre", "pre_combat"] else ThemePalette.SIGNAL_ORANGE
		var tb := _make_combat_quick_btn(
			"▶ " + str(c2.get("name", "CARD")).to_upper(),
			CardDB.format_cost(c2.get("cost", {})),
			CombatResolver.describe_card_effect(c2),
			col2,
			false
		)
		tb.tooltip_text = CombatResolver.describe_card_effect(c2)
		tb.pressed.connect(func():
			NoirAudio.play_sfx("deploy")
			NetworkManager.send_match_action({"type": "COMBAT_RESPONSE", "choice": "card", "card_index": cidx2})
		)
		_combat_btns_box.add_child(tb)

	# D. INFORMATIVE STANDBY CHIP WHEN HOLDING COUNTER(S) OR NO PLAYABLE CARDS
	if held_waiting_counters > 0 and playable_counters.is_empty():
		var hp_chip := PanelContainer.new()
		var hcsb := StyleBoxFlat.new()
		hcsb.bg_color = Color(0.075, 0.038, 0.024, 0.94)
		hcsb.border_color = ThemePalette.SIGNAL_ORANGE * Color(1, 1, 1, 0.65)
		hcsb.set_border_width_all(1)
		hcsb.border_width_left = 3
		hcsb.content_margin_left = 10
		hcsb.content_margin_right = 10
		hcsb.content_margin_top = 5
		hcsb.content_margin_bottom = 5
		hp_chip.add_theme_stylebox_override("panel", hcsb)
		var hcvb := VBoxContainer.new()
		hcvb.alignment = BoxContainer.ALIGNMENT_CENTER
		hcvb.add_theme_constant_override("separation", 1)
		hp_chip.add_child(hcvb)
		var hl1 := Label.new()
		hl1.text = "◆ %d COUNTER CARD%s ARMED IN HAND" % [held_waiting_counters, "S" if held_waiting_counters > 1 else ""]
		ThemePalette.style_mono_label(hl1, 9, ThemePalette.SIGNAL_ORANGE, true)
		hcvb.add_child(hl1)
		var hl2 := Label.new()
		hl2.text = "LIGHTS UP AUTOMATICALLY IF OPPONENT PLAYS A CARD"
		ThemePalette.style_mono_label(hl2, 8, ThemePalette.TEXT_MUTED)
		hcvb.add_child(hl2)
		_combat_btns_box.add_child(hp_chip)
	elif _combat_btns_box.get_child_count() == 0:
		var tip_l := Label.new()
		tip_l.text = "CLICK ANY FRIENDLY OR ENEMY UNIT CARD ABOVE TO INSPECT ITS FULL 3D DOSSIER."
		ThemePalette.style_mono_label(tip_l, 8, ThemePalette.TEXT_MUTED)
		_combat_btns_box.add_child(tip_l)

	# E. EXPLICIT RIGHT-SIDE PRIMARY PASS / ROLL / APPLY DAMAGE CTA
	var other_passed := bool(combat.get("attacker_passed", false)) if prio_side == "defender" else bool(combat.get("defender_passed", false))
	var cta_title := "PASS PRIORITY"
	var cta_sub := "OPPONENT ACTS NEXT"
	var cta_col := ThemePalette.INDUSTRIAL_WHITE
	var cta_ink := ThemePalette.BG_CARBON
	if not top_enemy_target.is_empty():
		cta_title = "LET IT RESOLVE"
		cta_sub = "SKIP COUNTER · RESOLVE ENEMY CARD"
		cta_col = ThemePalette.INDUSTRIAL_WHITE
	elif is_top_enemy and is_top_fate:
		cta_title = "LET IT REROLL"
		cta_sub = "RESOLVE ENEMY HERO FATE"
	elif is_top_enemy:
		cta_title = "LET IT RESOLVE"
		cta_sub = "RESOLVE TOP ENEMY CARD"
	elif not stack.is_empty():
		cta_title = "RESOLVE STACK" if other_passed else "PASS PRIORITY"
		cta_sub = "EXECUTE TOP CARD" if other_passed else "LET OPPONENT RESPOND"
		cta_col = ThemePalette.SIGNAL_ORANGE if other_passed else ThemePalette.INDUSTRIAL_WHITE
	elif stage == "pre_combat":
		if other_passed:
			cta_title = "ROLL DICE"
			cta_sub = "ROLL BOTH ENGAGEMENT POOLS"
			cta_col = ThemePalette.SIGNAL_ORANGE
		else:
			cta_title = "PASS → ROLL"
			cta_sub = "OPPONENT RESPONDS, THEN ROLL DICE"
			cta_col = ThemePalette.SIGNAL_ORANGE
	else:
		if other_passed:
			cta_title = "APPLY DAMAGE"
			cta_sub = "LOCK IN CASUALTIES & FINISH"
			cta_col = ThemePalette.SIGNAL_ORANGE
		else:
			cta_title = "PASS → APPLY"
			cta_sub = "OPPONENT RESPONDS, THEN APPLY DMG"
			cta_col = ThemePalette.SIGNAL_ORANGE

	var pass_b := _make_combat_cta_btn(cta_title, cta_sub, cta_col, cta_ink)
	pass_b.pressed.connect(func():
		NoirAudio.play_sfx("click")
		NetworkManager.send_match_action({"type": "COMBAT_RESPONSE", "choice": "pass"})
	)
	_combat_cta_btn = pass_b
	_combat_cta_host.add_child(pass_b)


func _refresh_tutorial_overlay() -> void:
	if _tutorial_overlay == null:
		return
	if not NetworkManager.is_tutorial_active() or view.is_empty():
		_tutorial_overlay.visible = false
		if _board != null:
			_board.set_tutorial_guide("", "", "", "")
		return

	var viewer := int(view.get("viewer", 0))
	var phase := str(view.get("phase", ""))
	var hand: Array = view["players"][viewer].get("hand", [])
	var sel_cid := ""
	if _selected_hand_idx >= 0 and _selected_hand_idx < hand.size():
		sel_cid = str(hand[_selected_hand_idx].get("id", ""))
	var sel_army_key := ""
	if _selected_army_id != "" and view.get("armies", {}).has(_selected_army_id):
		var a: Dictionary = view["armies"][_selected_army_id]
		sel_army_key = HexMath.key(Vector2i(int(a["x"]), int(a["y"])))

	var dir := NetworkManager.tutorial.compute_ui_directive(view, sel_cid, sel_army_key, _bid_vals, _inspected_hex_key)
	if dir.is_empty():
		_tutorial_overlay.visible = false
		_board.set_tutorial_guide("", "", "", "")
		return

	var kind := str(dir.get("highlight_kind", ""))
	var target_ctrl: Control = null
	var active_hex := ""
	var arrow_from := ""
	var arrow_to := ""
	var beacon_txt := ""

	match kind:
		"bid_plus":
			var rk := str(dir.get("res_key", "manpower"))
			target_ctrl = _bid_card_plus.get(rk, null) as Control
		"bid_reset":
			target_ctrl = _bid_reset_btn
		"bid_submit":
			target_ctrl = _bid_submit_btn
		"hand_card":
			var req_cid := str(dir.get("card_id", ""))
			for cw in _hand_cards:
				if str(cw.card_data.get("id", "")) == req_cid:
					target_ctrl = cw
					break
		"supply_confirm":
			var req_cid_sd := str(dir.get("card_id", ""))
			for cw in _hand_cards:
				if str(cw.card_data.get("id", "")) == req_cid_sd:
					target_ctrl = cw
					break
			active_hex = str(dir.get("target_hex", ""))
			beacon_txt = "OR CLICK HQ"
		"draw_btn":
			target_ctrl = _draw_btn
		"hex_bribe":
			active_hex = str(dir.get("target_hex", ""))
			beacon_txt = "CLICK ENCLAVE"
		"bribe_btn":
			active_hex = str(dir.get("target_hex", ""))
			beacon_txt = "ENCLAVE"
			target_ctrl = _bribe_enclave_btn
		"hex_target":
			active_hex = str(dir.get("target_hex", ""))
			beacon_txt = "DEPLOY HERE"
		"hex_source":
			active_hex = str(dir.get("from_hex", ""))
			arrow_from = active_hex
			arrow_to = str(dir.get("target_hex", ""))
			beacon_txt = "CLICK ARMY"
		"hex_move":
			active_hex = str(dir.get("target_hex", ""))
			arrow_from = str(dir.get("from_hex", ""))
			arrow_to = active_hex
			beacon_txt = "ASSAULT!" if _board.attack_highlights.has(active_hex) else "MARCH HERE"
		"end_phase":
			target_ctrl = _end_turn_btn
		"combat_fate":
			target_ctrl = _combat_fate_btn
		"combat_counter":
			target_ctrl = _combat_counter_btn
		"combat_cta":
			target_ctrl = _combat_cta_btn

	_board.set_tutorial_guide(active_hex, arrow_from, arrow_to, beacon_txt)
	_tutorial_overlay.apply_directive(dir, target_ctrl, phase)


func _render_combat_stepper(stage: String, is_active: bool) -> void:
	for ch in _combat_stepper_host.get_children():
		ch.queue_free()
	var cur_step := 3
	if is_active:
		cur_step = 0 if stage == "pre_combat" else 2
	var steps := [
		{"num": "01", "lbl": "PRE-COMBAT", "col": ThemePalette.INDUSTRIAL_WHITE},
		{"num": "02", "lbl": "ROLL DICE", "col": ThemePalette.INDUSTRIAL_WHITE},
		{"num": "03", "lbl": "DAMAGE", "col": ThemePalette.SIGNAL_ORANGE},
		{"num": "04", "lbl": "RESULT", "col": ThemePalette.INDUSTRIAL_WHITE},
	]
	for idx in range(steps.size()):
		var st: Dictionary = steps[idx]
		var is_cur := (idx == cur_step)
		var is_done := (idx < cur_step)
		var chip := PanelContainer.new()
		var sb := StyleBoxFlat.new()
		if is_cur:
			sb.bg_color = st["col"]
			sb.border_color = st["col"]
		elif is_done:
			sb.bg_color = ThemePalette.GRAPHITE_SURFACE
			sb.border_color = ThemePalette.LINE_BRIGHT
		else:
			sb.bg_color = ThemePalette.BG_VOID
			sb.border_color = ThemePalette.LINE_FAINT
		sb.set_border_width_all(1)
		sb.content_margin_left = 6
		sb.content_margin_right = 6
		sb.content_margin_top = 2
		sb.content_margin_bottom = 2
		chip.add_theme_stylebox_override("panel", sb)
		var l := Label.new()
		l.text = ("%s %s" % ["✓" if is_done else str(st["num"]), str(st["lbl"])])
		var ink := ThemePalette.BG_CARBON if is_cur else (ThemePalette.INDUSTRIAL_WHITE if is_done else ThemePalette.TEXT_FAINT)
		ThemePalette.style_mono_label(l, 7, ink, true)
		chip.add_child(l)
		_combat_stepper_host.add_child(chip)
		if idx < steps.size() - 1:
			var arr := Label.new()
			arr.text = "→"
			ThemePalette.style_mono_label(arr, 7, ThemePalette.TEXT_FAINT)
			_combat_stepper_host.add_child(arr)


func _make_combat_quick_btn(title: String, cost_str: String, sub: String, accent: Color, is_counter: bool) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(240 if is_counter else 212, 46)
	var norm := StyleBoxFlat.new()
	norm.bg_color = Color(0.14, 0.048, 0.024, 0.98) if is_counter else ThemePalette.GRAPHITE_SURFACE
	norm.border_color = accent
	norm.set_border_width_all(1 if not is_counter else 2)
	norm.border_width_left = 4
	norm.content_margin_left = 8
	norm.content_margin_right = 8
	norm.content_margin_top = 4
	norm.content_margin_bottom = 4
	var hov := norm.duplicate()
	hov.bg_color = accent * Color(0.28, 0.28, 0.28, 1.0) + Color(0.05, 0.05, 0.06, 0.0)
	hov.border_color = accent.lightened(0.20)
	b.add_theme_stylebox_override("normal", norm)
	b.add_theme_stylebox_override("hover", hov)
	b.add_theme_stylebox_override("pressed", hov)

	var pad := MarginContainer.new()
	pad.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	pad.add_theme_constant_override("margin_left", 10)
	pad.add_theme_constant_override("margin_right", 8)
	pad.add_theme_constant_override("margin_top", 3)
	pad.add_theme_constant_override("margin_bottom", 3)
	pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(pad)

	var vb := VBoxContainer.new()
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_theme_constant_override("separation", 1)
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pad.add_child(vb)

	var top_hb := HBoxContainer.new()
	top_hb.add_theme_constant_override("separation", 6)
	top_hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(top_hb)

	var tl := Label.new()
	tl.text = title
	tl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tl.clip_text = true
	tl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	tl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ThemePalette.style_header_label(tl, 12, ThemePalette.INDUSTRIAL_WHITE)
	top_hb.add_child(tl)

	var cl := Label.new()
	cl.text = "[%s]" % cost_str
	cl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ThemePalette.style_mono_label(cl, 8, accent, true)
	top_hb.add_child(cl)

	var sl := Label.new()
	sl.text = sub
	sl.clip_text = true
	sl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	sl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ThemePalette.style_mono_label(sl, 7, ThemePalette.SIGNAL_ORANGE if is_counter else ThemePalette.TEXT_MUTED, is_counter)
	vb.add_child(sl)
	return b


func _make_combat_cta_btn(title: String, sub: String, bg_col: Color, ink_col: Color) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(226, 46)
	ThemePalette.apply_solid_cta_button(b, bg_col)
	b.text = ""

	var pad := MarginContainer.new()
	pad.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	pad.add_theme_constant_override("margin_left", 10)
	pad.add_theme_constant_override("margin_right", 10)
	pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(pad)

	var vb := VBoxContainer.new()
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_theme_constant_override("separation", 1)
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pad.add_child(vb)

	var title_hb := HBoxContainer.new()
	title_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	title_hb.add_theme_constant_override("separation", 6)
	title_hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(title_hb)

	var clean_t := title.replace("  ▶", "").replace(" ▶", "").strip_edges()
	var tl := Label.new()
	tl.text = clean_t
	tl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ThemePalette.style_title_label(tl, 17, ink_col)
	tl.remove_theme_color_override("font_shadow_color")
	title_hb.add_child(tl)

	var arr_l := Label.new()
	arr_l.text = "▶"
	arr_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ThemePalette.style_mono_label(arr_l, 11, ink_col, true)
	title_hb.add_child(arr_l)

	var sl := Label.new()
	sl.text = sub
	sl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ThemePalette.style_mono_label(sl, 7, Color(ink_col.r, ink_col.g, ink_col.b, 0.80), true)
	vb.add_child(sl)
	return b


func _inspect_combat_entity(ent: Dictionary) -> void:
	if _inspect_modal == null or ent.is_empty():
		return
	var cid := str(ent.get("id", ent.get("card_id", "")))
	var full_c := CardDB.get_card(cid) if cid != "" else {}
	var card_to_show := full_c if not full_c.is_empty() else ent.duplicate(true)
	if str(card_to_show.get("id", "")) == "" and cid != "":
		card_to_show["id"] = cid
	_inspect_modal.show_card(card_to_show, bool(ent.get("is_foil", false)), false)


func _render_combat_force_panel(
	host: VBoxContainer,
	is_attacker: bool,
	commander_name: String,
	is_you: bool,
	front: Array,
	back: Array,
	hero: Dictionary,
	lost_entities: Array,
	roll: Dictionary,
	fate: int,
	overstack: int,
	dmg_taking: int,
	stage: String,
	stats: Dictionary,
	cover_def: int,
	hp_after_map: Dictionary
) -> void:
	for ch in host.get_children():
		ch.queue_free()

	var side_col := ThemePalette.SIGNAL_VOLT if is_you else ThemePalette.SIGNAL_RED

	# Header Row: Side Slab + Commander Name + Click-to-Inspect cue
	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 6)
	hdr.alignment = BoxContainer.ALIGNMENT_CENTER
	host.add_child(hdr)

	var side_p := PanelContainer.new()
	var spsb := StyleBoxFlat.new()
	spsb.bg_color = side_col
	spsb.content_margin_left = 5
	spsb.content_margin_right = 5
	spsb.content_margin_top = 1
	spsb.content_margin_bottom = 1
	side_p.add_theme_stylebox_override("panel", spsb)
	hdr.add_child(side_p)

	var side_l := Label.new()
	side_l.text = "%s · %s" % ["ATT" if is_attacker else "DEF", "YOU" if is_you else "FOE"]
	ThemePalette.style_mono_label(side_l, 8, ThemePalette.BG_CARBON, true)
	side_p.add_child(side_l)

	var nm_l := Label.new()
	nm_l.text = commander_name.to_upper()
	nm_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nm_l.clip_text = true
	nm_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	ThemePalette.style_header_label(nm_l, 13, ThemePalette.INDUSTRIAL_WHITE)
	hdr.add_child(nm_l)

	var insp_hint := Label.new()
	insp_hint.text = "CLICK CARD"
	ThemePalette.style_mono_label(insp_hint, 7, ThemePalette.TEXT_FAINT, true)
	hdr.add_child(insp_hint)

	# Combat Force Pool / Result Strip
	var stat_bar := PanelContainer.new()
	stat_bar.add_theme_stylebox_override("panel", ThemePalette.make_panel_style(ThemePalette.BG_VOID, ThemePalette.LINE_FAINT, 1, 0, 5))
	host.add_child(stat_bar)

	var sb_hb := HBoxContainer.new()
	sb_hb.add_theme_constant_override("separation", 6)
	sb_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	stat_bar.add_child(sb_hb)

	var pool_l := Label.new()
	pool_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if stage == "pre_combat":
		var est := int(stats.get("atk_dice", 0)) if is_attacker else int(stats.get("def_dice", 0))
		var cap_tag := " (MAX 12)" if bool(stats.get("atk_capped" if is_attacker else "def_capped", false)) else ""
		pool_l.text = "ROLLS %02d %s DICE%s" % [est, "ATK" if is_attacker else "DEF", cap_tag]
		ThemePalette.style_title_label(pool_l, 15, side_col)
	else:
		if is_attacker:
			var cr := int(roll.get("crits", 0))
			var sh := int(roll.get("std_hits", 0)) + int(roll.get("surge_hits", 0))
			var parts_a: Array[String] = []
			if cr > 0:
				parts_a.append("%d ✦ CRIT" % cr)
			if sh > 0 or parts_a.is_empty():
				parts_a.append("%d ✕ HIT%s" % [sh, "" if sh == 1 else "S"])
			pool_l.text = "  ·  ".join(parts_a)
		else:
			var bl := int(roll.get("total_blocks", 0))
			var ct := int(roll.get("total_counters", 0))
			var parts_d: Array[String] = []
			if bl > 0 or ct == 0:
				parts_d.append("%d SHD" % bl)
			if ct > 0:
				parts_d.append("%d ⚡ CTR" % ct)
			pool_l.text = "  ·  ".join(parts_d)
		ThemePalette.style_title_label(pool_l, 15, side_col)
	pool_l.remove_theme_color_override("font_shadow_color")
	sb_hb.add_child(pool_l)

	if stage != "pre_combat":
		var dmg_p := PanelContainer.new()
		var dsb := StyleBoxFlat.new()
		dsb.bg_color = ThemePalette.SIGNAL_RED if dmg_taking > 0 else ThemePalette.GRAPHITE_SURFACE
		dsb.content_margin_left = 6
		dsb.content_margin_right = 6
		dsb.content_margin_top = 2
		dsb.content_margin_bottom = 2
		dmg_p.add_theme_stylebox_override("panel", dsb)
		var dmg_l := Label.new()
		dmg_l.text = ("TAKING -%d DMG" % dmg_taking) if dmg_taking > 0 else "0 DMG TAKEN"
		ThemePalette.style_mono_label(dmg_l, 8, Color.WHITE if dmg_taking > 0 else ThemePalette.TEXT_MUTED, true)
		dmg_p.add_child(dmg_l)
		sb_hb.add_child(dmg_p)
	else:
		var rule_p := Label.new()
		if is_attacker:
			rule_p.text = "◆ SURGE: ON" if bool(stats.get("surge_active", false)) else "✦ CRIT · ✕ HIT"
			ThemePalette.style_mono_label(rule_p, 8, ThemePalette.SIGNAL_AMBER if bool(stats.get("surge_active", false)) else ThemePalette.TEXT_MUTED, true)
		else:
			rule_p.text = "SHD · ⚡ CTR"
			ThemePalette.style_mono_label(rule_p, 8, ThemePalette.TEXT_MUTED, true)
		sb_hb.add_child(rule_p)

	# Literal Dice Source Sum Line (e.g. BARGE +3 · HALVORSEN +2 = 5 | STRIDERS +2 · RUINS +2 = 4)
	var src_list: Array = stats.get("atk_sources" if is_attacker else "def_sources", [])
	var src_parts: Array[String] = []
	for s_item in src_list:
		src_parts.append("%s +%d" % [str(s_item.get("short", "UNIT")), int(s_item.get("dice", 0))])
	if not src_parts.is_empty():
		var src_l := Label.new()
		src_l.text = "  +  ".join(src_parts)
		src_l.clip_text = true
		src_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		ThemePalette.style_mono_label(src_l, 8, ThemePalette.INDUSTRIAL_WHITE, true)
		host.add_child(src_l)

	# Modifiers Telemetry Strip (Fate / Surge Doctrine / Overstack / Keywords)
	var meta_parts: Array[String] = ["★ FATE %d" % fate]
	if is_attacker and bool(stats.get("surge_active", false)):
		meta_parts.append("◆ %s" % str(stats.get("surge_reason", "SURGE")))
	if overstack > 0:
		meta_parts.append("OVERSTACK -%d" % overstack)
	if int(stats.get("apex_hits", 0)) > 0:
		meta_parts.append("APEX +%d %s" % [int(stats["apex_hits"]), "✦" if is_attacker else "⚡"])
	if int(stats.get("siege_hits", 0)) > 0:
		meta_parts.append("SIEGE +%d ✦" % int(stats["siege_hits"]))
	if bool(stats.get("has_sniper", false)):
		meta_parts.append("SNIPER")
	if bool(stats.get("has_heavy", false)):
		meta_parts.append("HEAVY -1 HIT")
	if bool(stats.get("has_suppress", false)) and is_attacker:
		meta_parts.append("SUPPRESS -1 ⚡")
	var meta_l := Label.new()
	meta_l.text = "  ·  ".join(meta_parts)
	meta_l.clip_text = true
	meta_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	ThemePalette.style_mono_label(meta_l, 7, ThemePalette.SIGNAL_ORANGE if overstack > 0 else ThemePalette.TEXT_MUTED, true)
	host.add_child(meta_l)

	# Scrollable Clickable Unit Card List (Hero / Front / Back / Fallen KIA!)
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var sv := sc.get_v_scroll_bar()
	if sv != null:
		sv.custom_minimum_size = Vector2(3, 0)
	host.add_child(sc)

	var ulist := VBoxContainer.new()
	ulist.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ulist.add_theme_constant_override("separation", 4)
	sc.add_child(ulist)

	var rendered := 0
	if not hero.is_empty():
		var hk := str(hero.get("instance_id", hero.get("id", "hero")))
		var h_after := int(hp_after_map.get(hk, -1)) if stage == "post_roll" else -1
		var h_die := int(hero.get("attack", 1)) if is_attacker else int(hero.get("defense", 1))
		_add_combat_unit_card(ulist, hero, "HERO", ThemePalette.SIGNAL_AMBER, false, h_after, is_attacker, h_die)
		rendered += 1
	for u in front:
		var uk := str(u.get("instance_id", u.get("id", "")))
		var u_after := int(hp_after_map.get(uk, -1)) if stage == "post_roll" else -1
		var rtag := "HQ" if str(u.get("card_type", "")) == "hq" else ("FAC" if str(u.get("card_type", "")) == "facility" else "FRONT")
		var u_die := maxi(1, int(u.get("attack", 1)) - overstack) if is_attacker else maxi(1, int(u.get("defense", 1)) - overstack)
		_add_combat_unit_card(ulist, u, rtag, side_col, false, u_after, is_attacker, u_die)
		rendered += 1
	for u2 in back:
		var uk2 := str(u2.get("instance_id", u2.get("id", "")))
		var u2_after := int(hp_after_map.get(uk2, -1)) if stage == "post_roll" else -1
		var b_die := (maxi(1, int(u2.get("attack", 1)) - overstack) if int(u2.get("range", 1)) >= 2 else 0) if is_attacker else 0
		_add_combat_unit_card(ulist, u2, "BACK", ThemePalette.TEXT_MUTED, false, u2_after, is_attacker, b_die)
		rendered += 1
	for dead_u in lost_entities:
		var dtag := "HERO" if str(dead_u.get("card_type", "")) == "hero" else ("FAC" if str(dead_u.get("card_type", "")) in ["facility", "hq"] else "UNIT")
		_add_combat_unit_card(ulist, dead_u, dtag, ThemePalette.SIGNAL_RED, true, 0, is_attacker, 0)
		rendered += 1
	if rendered == 0:
		var empty_u := Label.new()
		empty_u.text = "NO FORCES RECORDED"
		ThemePalette.style_mono_label(empty_u, 9, ThemePalette.TEXT_FAINT, true)
		ulist.add_child(empty_u)


func _add_combat_unit_card(host: VBoxContainer, ent: Dictionary, role_tag: String, col: Color, is_kia: bool, projected_hp: int, is_attacker: bool = true, active_dice: int = 0) -> void:
	var btn := Button.new()
	btn.text = ""
	btn.custom_minimum_size = Vector2(0, 50)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var fcol := ThemePalette.faction_color(str(ent.get("faction", "neutral")))
	var norm := StyleBoxFlat.new()
	norm.bg_color = Color(0.065, 0.025, 0.025, 0.94) if is_kia else ThemePalette.GRAPHITE_CELL
	norm.border_color = ThemePalette.SIGNAL_RED * Color(1, 1, 1, 0.65) if is_kia else ThemePalette.LINE_CRISP
	norm.set_border_width_all(1)
	norm.border_width_left = 3
	var hov := norm.duplicate()
	hov.bg_color = ThemePalette.BG_HOVER
	hov.border_color = ThemePalette.INDUSTRIAL_WHITE
	btn.add_theme_stylebox_override("normal", norm)
	btn.add_theme_stylebox_override("hover", hov)
	btn.add_theme_stylebox_override("pressed", hov)

	var abs_list: Array = ent.get("abilities", [])
	var abs_names: Array[String] = []
	for ab in abs_list:
		abs_names.append(str(ab).replace("_", " ").to_upper())
	btn.tooltip_text = "%s — ATK %d · DEF %d · HP %d/%d%s\nClick to inspect full 3D card" % [
		str(ent.get("name", "UNIT")).to_upper(),
		int(ent.get("attack", 0)), int(ent.get("defense", 0)),
		0 if is_kia else int(ent.get("hp", 0)), int(ent.get("max_hp", 1)),
		("\nAbilities: " + ", ".join(abs_names)) if not abs_names.is_empty() else ""
	]
	var ent_ref := ent.duplicate(true)
	btn.pressed.connect(func():
		NoirAudio.play_sfx("click")
		_inspect_combat_entity(ent_ref)
	)
	btn.gui_input.connect(func(ev):
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_RIGHT:
			_inspect_combat_entity(ent_ref)
	)
	host.add_child(btn)

	var pad := MarginContainer.new()
	pad.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	pad.add_theme_constant_override("margin_left", 6)
	pad.add_theme_constant_override("margin_right", 6)
	pad.add_theme_constant_override("margin_top", 4)
	pad.add_theme_constant_override("margin_bottom", 4)
	pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(pad)

	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 7)
	hb.alignment = BoxContainer.ALIGNMENT_CENTER
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pad.add_child(hb)

	# 40x40 Painted Card Portrait Thumbnail
	var pf := PanelContainer.new()
	pf.custom_minimum_size = Vector2(40, 40)
	pf.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pf.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pf.add_theme_stylebox_override("panel", ThemePalette.make_panel_style(ThemePalette.BG_VOID, ThemePalette.SIGNAL_RED if is_kia else fcol, 1, 0, 1))
	hb.add_child(pf)

	var art_id := str(ent.get("id", ent.get("card_id", "")))
	var art_tex := CardDB.get_card_art(art_id)
	if art_tex != null:
		var tr := TextureRect.new()
		tr.texture = art_tex
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		tr.custom_minimum_size = Vector2(36, 36)
		tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if is_kia:
			tr.modulate = Color(0.45, 0.35, 0.35, 0.85)
		pf.add_child(tr)
	else:
		var fl := Label.new()
		fl.text = role_tag.substr(0, 1)
		fl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		fl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		fl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ThemePalette.style_title_label(fl, 16, col)
		pf.add_child(fl)

	var rvb := VBoxContainer.new()
	rvb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rvb.alignment = BoxContainer.ALIGNMENT_CENTER
	rvb.add_theme_constant_override("separation", 2)
	rvb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.add_child(rvb)

	# Row 1: Role Tag + Card Name + Stats
	var top_hb := HBoxContainer.new()
	top_hb.add_theme_constant_override("separation", 5)
	top_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	top_hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rvb.add_child(top_hb)

	var rtag_l := Label.new()
	rtag_l.text = role_tag
	rtag_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ThemePalette.style_mono_label(rtag_l, 7, ThemePalette.SIGNAL_RED if is_kia else col, true)
	top_hb.add_child(rtag_l)

	var nl := Label.new()
	nl.text = str(ent.get("name", "UNIT")).to_upper()
	nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nl.clip_text = true
	nl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	nl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ThemePalette.style_header_label(nl, 12, ThemePalette.TEXT_MUTED if is_kia else ThemePalette.INDUSTRIAL_WHITE)
	top_hb.add_child(nl)

	var stat_l := Label.new()
	if is_kia:
		stat_l.text = "A%d D%d" % [int(ent.get("attack", 0)), int(ent.get("defense", 0))]
		ThemePalette.style_mono_label(stat_l, 8, ThemePalette.TEXT_FAINT, true)
	elif active_dice > 0:
		stat_l.text = "+%d %s" % [active_dice, "ATK" if is_attacker else "DEF"]
		ThemePalette.style_mono_label(stat_l, 8, ThemePalette.SIGNAL_CYAN if not is_attacker else ThemePalette.SIGNAL_VOLT, true)
	else:
		stat_l.text = "0 %s (BACK)" % ("ATK" if is_attacker else "DEF")
		ThemePalette.style_mono_label(stat_l, 7, ThemePalette.TEXT_FAINT, true)
	stat_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_hb.add_child(stat_l)

	# Row 2: HP Bar + Live Incoming Damage/KIA Preview (or KIA stamp) + Ability tags
	var bot_hb := HBoxContainer.new()
	bot_hb.add_theme_constant_override("separation", 6)
	bot_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	bot_hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rvb.add_child(bot_hb)

	var cur_hp := 0 if is_kia else int(ent.get("hp", 0))
	var max_hp := maxi(1, int(ent.get("max_hp", 1)))
	var hp_bar := _make_hp_bar(cur_hp, max_hp, ThemePalette.SIGNAL_RED if (projected_hp == 0 or is_kia) else col)
	hp_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bot_hb.add_child(hp_bar)

	if is_kia:
		var kia_p := PanelContainer.new()
		kia_p.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var ksb := StyleBoxFlat.new()
		ksb.bg_color = ThemePalette.SIGNAL_RED
		ksb.content_margin_left = 5
		ksb.content_margin_right = 5
		ksb.content_margin_top = 0
		ksb.content_margin_bottom = 0
		kia_p.add_theme_stylebox_override("panel", ksb)
		var kl := Label.new()
		kl.text = "✕ KIA"
		kl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ThemePalette.style_mono_label(kl, 7, Color.WHITE, true)
		kia_p.add_child(kl)
		bot_hb.add_child(kia_p)
	elif projected_hp >= 0 and projected_hp < cur_hp:
		var prev_p := PanelContainer.new()
		prev_p.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var psb := StyleBoxFlat.new()
		psb.bg_color = ThemePalette.SIGNAL_RED if projected_hp == 0 else ThemePalette.GRAPHITE_SURFACE
		psb.border_color = ThemePalette.SIGNAL_RED
		psb.set_border_width_all(1)
		psb.content_margin_left = 4
		psb.content_margin_right = 4
		psb.content_margin_top = 0
		psb.content_margin_bottom = 0
		prev_p.add_theme_stylebox_override("panel", psb)
		var pl := Label.new()
		pl.text = ("%d→KIA!" % cur_hp) if projected_hp == 0 else ("%d→%d HP" % [cur_hp, projected_hp])
		pl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ThemePalette.style_mono_label(pl, 7, Color.WHITE if projected_hp == 0 else ThemePalette.SIGNAL_RED, true)
		prev_p.add_child(pl)
		bot_hb.add_child(prev_p)
	else:
		var hpl := Label.new()
		hpl.text = "%d/%d HP" % [cur_hp, max_hp]
		hpl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ThemePalette.style_mono_label(hpl, 8, ThemePalette.INDUSTRIAL_WHITE, true)
		bot_hb.add_child(hpl)

	if not abs_names.is_empty():
		var ab_l := Label.new()
		ab_l.text = " · ".join(abs_names.slice(0, 2))
		ab_l.clip_text = true
		ab_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		ab_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ThemePalette.style_mono_label(ab_l, 7, ThemePalette.TEXT_FAINT)
		rvb.add_child(ab_l)


func _render_combat_dice_arena(
	combat: Dictionary,
	stage: String,
	is_active: bool,
	you_are_att: bool,
	you_are_def: bool,
	att_name: String,
	def_name: String
) -> void:
	for ch in _combat_dice_box.get_children():
		ch.queue_free()

	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 6)
	hdr.alignment = BoxContainer.ALIGNMENT_CENTER
	_combat_dice_box.add_child(hdr)

	var ht := Label.new()
	ht.text = "DICE ROLL" if stage != "pre_combat" else "DICE POOLS (READY TO ROLL)"
	ht.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ThemePalette.style_expanded_label(ht, 8, ThemePalette.SIGNAL_VOLT, true)
	hdr.add_child(ht)

	var help_pill := PanelContainer.new()
	var hpsb := StyleBoxFlat.new()
	hpsb.bg_color = ThemePalette.GRAPHITE_CELL
	hpsb.border_color = ThemePalette.LINE_CRISP
	hpsb.set_border_width_all(1)
	hpsb.content_margin_left = 6
	hpsb.content_margin_right = 6
	hpsb.content_margin_top = 1
	hpsb.content_margin_bottom = 1
	help_pill.add_theme_stylebox_override("panel", hpsb)
	help_pill.mouse_filter = Control.MOUSE_FILTER_STOP
	help_pill.tooltip_text = "ATK DIE: ✦ CRIT (pierces Shields) · ✕ HIT (1 dmg) · ◆ SURGE (+1 hit with Hero)\nDEF DIE: FRT (blocks Crit + 1 Counter) · SHD (blocks Hit) · ⚡ CTR (+1 counter-fire)"
	var help_l := Label.new()
	help_l.text = "? SYMBOLS"
	ThemePalette.style_mono_label(help_l, 7, ThemePalette.TEXT_MUTED, true)
	help_pill.add_child(help_l)
	hdr.add_child(help_pill)

	var att_stats: Dictionary = combat.get("att_stats", {})
	var def_stats: Dictionary = combat.get("def_stats", {})
	var surge_on := bool(att_stats.get("surge_active", false))
	var att_col := ThemePalette.SIGNAL_VOLT if you_are_att else ThemePalette.SIGNAL_RED
	var def_col := ThemePalette.SIGNAL_VOLT if you_are_def else ThemePalette.SIGNAL_RED

	if stage == "pre_combat":
		var a_cnt := int(att_stats.get("atk_dice", 1))
		var d_cnt := int(def_stats.get("def_dice", 1))
		_combat_dice_box.add_child(_make_dice_pool_row("ATT (%s)" % ("YOU" if you_are_att else "FOE"), a_cnt, [], [], true, surge_on, att_col, "%02d ATK" % a_cnt, false, 0))
		_combat_dice_box.add_child(_make_dice_pool_row("DEF (%s)" % ("YOU" if you_are_def else "FOE"), d_cnt, [], [], false, false, def_col, "%02d DEF" % d_cnt, false, 0))

		var rule_box := PanelContainer.new()
		rule_box.add_theme_stylebox_override("panel", ThemePalette.make_panel_style(ThemePalette.BG_VOID, ThemePalette.LINE_FAINT, 1, 0, 5))
		_combat_dice_box.add_child(rule_box)
		var rvb := VBoxContainer.new()
		rvb.add_theme_constant_override("separation", 2)
		rule_box.add_child(rvb)
		var rl1 := Label.new()
		rl1.text = "ATK DIE:  ✦ CRIT (PIERCES SHIELDS)  ·  ✕ HIT (1 DMG)  ·  ◆ SURGE (%s)  ·  — MISS" % ("+1 HIT" if surge_on else "NEEDS HERO")
		rl1.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		rl1.clip_text = true
		rl1.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		ThemePalette.style_mono_label(rl1, 7, ThemePalette.INDUSTRIAL_WHITE, true)
		rvb.add_child(rl1)
		var rl2 := Label.new()
		rl2.text = "DEF DIE:  FRT (BLOCKS CRIT & +1 CTR)  ·  SHD (BLOCKS HIT)  ·  ⚡ CTR (+1 DMG BACK)"
		rl2.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		rl2.clip_text = true
		rl2.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		ThemePalette.style_mono_label(rl2, 7, ThemePalette.TEXT_MUTED, true)
		rvb.add_child(rl2)
		return

	# POST-ROLL & RESOLVED: Show EVERY rolled Tactical Symbol Die + exact symbol clash math!
	var att_roll: Dictionary = combat.get("att_roll", {})
	var def_roll: Dictionary = combat.get("def_roll", {})
	var att_rolls: Array = att_roll.get("rolls", [])
	var def_rolls: Array = def_roll.get("rolls", [])
	var att_rr: Array = combat.get("att_reroll_indices", [])
	var def_rr: Array = combat.get("def_reroll_indices", [])
	var bd: Dictionary = combat.get("dmg_breakdown", {})

	var roll_sig := "%s|%s|%s" % [str(combat.get("target_key", "")), str(att_rolls), str(def_rolls)]
	var animate_dice := (roll_sig != _combat_last_roll_sig) and DisplayServer.get_name() != "headless"
	_combat_last_roll_sig = roll_sig

	var att_crits := int(bd.get("att_crits", int(att_roll.get("crits", 0))))
	var att_std := int(bd.get("att_std_hits", int(att_roll.get("std_hits", 0)) + int(att_roll.get("surge_hits", 0))))
	var def_fort := int(bd.get("def_fortifies", int(def_roll.get("fortifies", 0))))
	var def_shd := int(bd.get("def_shields", int(def_roll.get("shields", 0))))
	var def_blk := def_fort + def_shd
	var def_ctr := int(bd.get("def_counters", int(def_roll.get("total_counters", 0))))

	var att_sum_parts: Array[String] = []
	if att_crits > 0:
		att_sum_parts.append("%d✦" % att_crits)
	if att_std > 0 or att_sum_parts.is_empty():
		att_sum_parts.append("%d✕" % att_std)
	var def_sum_parts: Array[String] = []
	if def_blk > 0 or def_ctr == 0:
		def_sum_parts.append("%d SHD" % def_blk)
	if def_ctr > 0:
		def_sum_parts.append("%d⚡" % def_ctr)

	_combat_dice_box.add_child(_make_dice_pool_row("ATT (%s)" % ("YOU" if you_are_att else "FOE"), att_rolls.size(), att_rolls, att_rr, true, surge_on, att_col, " ".join(att_sum_parts), animate_dice, 0))
	_combat_dice_box.add_child(_make_dice_pool_row("DEF (%s)" % ("YOU" if you_are_def else "FOE"), def_rolls.size(), def_rolls, def_rr, false, false, def_col, " ".join(def_sum_parts), animate_dice, att_rolls.size()))

	# Transparent Symbol Clash Equation Strip (ZERO +1 fudge — every point maps 1-to-1 to symbols!)
	var dmg_to_def := int(combat.get("tentative_att_damage", 0))
	var dmg_to_att := int(combat.get("tentative_def_damage", 0))
	var def_cancel := int(bd.get("def_cancel", 0))
	var def_heavy := int(bd.get("def_heavy_reduce", 0))
	var att_cancel := int(bd.get("att_cancel", 0))
	var att_heavy := int(bd.get("att_heavy_reduce", 0))
	var att_sup := int(bd.get("att_suppress_reduce", 0))

	var def_eq_parts: Array[String] = []
	if att_crits > 0:
		def_eq_parts.append("%d✦ CRIT" % att_crits)
	if att_std > 0:
		def_eq_parts.append("%d✕ HIT" % att_std)
	var def_eq := " + ".join(def_eq_parts) if not def_eq_parts.is_empty() else "0 HITS"
	if def_blk > 0 and not def_eq_parts.is_empty():
		def_eq += "  −  %d SHD" % def_blk
	if def_heavy > 0:
		def_eq += " −1 HVY"
	if def_cancel > 0:
		def_eq += " −%d WARD" % def_cancel

	var def_outranged := bool(bd.get("def_outranged", combat.get("def_outranged", false)))
	var att_eq := ""
	if def_outranged:
		att_eq = "OUTRANGED (R%d > DEF R%d) · 0 COUNTER" % [int(bd.get("min_att_dist", combat.get("min_att_dist", 2))), int(bd.get("def_max_range", combat.get("def_max_range", 1)))]
	else:
		att_eq = ("%d⚡ COUNTER-FIRE" % def_ctr) if def_ctr > 0 else "0⚡ COUNTER-FIRE"
		if att_sup > 0:
			att_eq += " −1 SUP"
		if att_heavy > 0:
			att_eq += " −1 HVY"
		if att_cancel > 0:
			att_eq += " −%d WARD" % att_cancel

	# Concise single-line symbol clash equation (red damage pills already live on each Army panel!)
	var math_bar := PanelContainer.new()
	math_bar.add_theme_stylebox_override("panel", ThemePalette.make_panel_style(ThemePalette.BG_VOID, ThemePalette.LINE_FAINT, 1, 0, 5))
	_combat_dice_box.add_child(math_bar)
	var math_l := Label.new()
	math_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	math_l.clip_text = true
	math_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	math_l.text = "DEF: %s → %s   |   ATT: %s → %s" % [
		def_eq,
		("-%d DMG" % dmg_to_def) if dmg_to_def > 0 else "0 DMG",
		att_eq,
		("-%d DMG" % dmg_to_att) if dmg_to_att > 0 else "0 DMG",
	]
	ThemePalette.style_mono_label(math_l, 8, ThemePalette.TEXT_MUTED, true)
	math_bar.add_child(math_l)

	if not is_active:
		var att_won := bool(combat.get("attacker_won", false))
		var you_won := (att_won and you_are_att) or ((not att_won) and you_are_def)
		var out_p := PanelContainer.new()
		var osb := StyleBoxFlat.new()
		osb.bg_color = ThemePalette.SIGNAL_VOLT if you_won else ThemePalette.SIGNAL_RED
		osb.content_margin_left = 8
		osb.content_margin_right = 8
		osb.content_margin_top = 3
		osb.content_margin_bottom = 3
		out_p.add_theme_stylebox_override("panel", osb)
		var ol := Label.new()
		ol.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		ol.text = ("✓ %s SECURES HEX [%s]" % [att_name.to_upper(), str(combat["target_key"])]) if att_won else ("◆ %s HOLDS HEX [%s] — ATTACKER REPELLED" % [def_name.to_upper(), str(combat["target_key"])])
		ThemePalette.style_mono_label(ol, 8, ThemePalette.BG_CARBON if you_won else Color.WHITE, true)
		out_p.add_child(ol)
		_combat_dice_box.add_child(out_p)


func _make_dice_pool_row(
	side_label: String,
	count: int,
	rolls: Array,
	rerolled_idxs: Array,
	is_attack_die: bool,
	surge_active: bool,
	accent: Color,
	right_sum: String,
	animate: bool,
	stagger_offset: int
) -> HBoxContainer:
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 6)
	hb.alignment = BoxContainer.ALIGNMENT_CENTER

	var sl := Label.new()
	sl.text = side_label
	sl.custom_minimum_size = Vector2(60, 0)
	ThemePalette.style_mono_label(sl, 8, accent, true)
	hb.add_child(sl)

	var dice_row := HBoxContainer.new()
	dice_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dice_row.add_theme_constant_override("separation", 4)
	hb.add_child(dice_row)

	var n := rolls.size() if not rolls.is_empty() else count
	var tile_w := 32 if n <= 8 else 24
	var tile_h := 34 if n <= 8 else 28
	for i in range(n):
		var face := int(rolls[i]) if i < rolls.size() else 0
		var is_rr := rerolled_idxs.has(i)
		var tile := _make_symbol_die_tile(face, is_attack_die, surge_active, is_rr, tile_w, tile_h)
		dice_row.add_child(tile)
		if animate and face > 0:
			tile.pivot_offset = Vector2(tile_w * 0.5, tile_h * 0.5)
			tile.scale = Vector2(0.80, 0.80)
			var tw := create_tween()
			tw.tween_interval(float(stagger_offset + i) * 0.020)
			tw.tween_property(tile, "scale", Vector2.ONE, 0.13).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

	var rl := Label.new()
	rl.text = right_sum
	rl.custom_minimum_size = Vector2(68, 0)
	rl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	ThemePalette.style_mono_label(rl, 9, accent, true)
	hb.add_child(rl)
	return hb


func _make_symbol_die_tile(face: int, is_attack_die: bool, surge_active: bool, is_rerolled: bool, w: int, h: int) -> Control:
	# Pure SL24 custom-drawn Tactical Symbol Die Tile — crisp vector military glyphs + micro-label!
	var c := Control.new()
	c.custom_minimum_size = Vector2(w, h)
	var kind := "unrolled"
	if face > 0:
		kind = CombatResolver.attack_face_kind(face) if is_attack_die else CombatResolver.defense_face_kind(face)

	match kind:
		"unrolled":
			c.tooltip_text = "Attack Symbol Die — ✦ Crit (pierce), ✕ Hit, ◆ Surge, — Miss" if is_attack_die else "Defense Symbol Die — ⛨⚡ Fortify, ⛨ Shield, ⚡ Counter-Fire, — Blank"
		"crit":
			c.tooltip_text = "✦ CRIT (BREACH) — 1 Piercing Damage (ignores standard Shields & Heavy Armor)%s" % (" · Hero Fate Reroll" if is_rerolled else "")
		"hit":
			c.tooltip_text = "✕ HIT — 1 Standard Damage (blocked by ⛨ Shield)%s" % (" · Hero Fate Reroll" if is_rerolled else "")
		"surge":
			c.tooltip_text = ("◆ SURGE (ACTIVE) — Converted into +1 ✕ HIT by Hero/Doctrine!" if surge_active else "◆ SURGE (INACTIVE) — 0 DMG (bring a Hero or Doctrine to activate)") + (" · Hero Fate Reroll" if is_rerolled else "")
		"miss":
			c.tooltip_text = "— MISS — 0 Damage (rerollable with ★ Hero Fate)%s" % (" · Hero Fate Reroll" if is_rerolled else "")
		"fortify":
			c.tooltip_text = "⛨⚡ FORTIFIED COUNTER — Blocks 1 ✦ CRIT or ✕ HIT AND deals 1 ⚡ Return Damage!%s" % (" · Hero Fate Reroll" if is_rerolled else "")
		"shield":
			c.tooltip_text = "⛨ SHIELD — Blocks 1 standard ✕ HIT%s" % (" · Hero Fate Reroll" if is_rerolled else "")
		"counter":
			c.tooltip_text = "⚡ COUNTER-FIRE — Deals 1 Return Damage to Attacker's Front Row!%s" % (" · Hero Fate Reroll" if is_rerolled else "")
		_:
			c.tooltip_text = "— BLANK — 0 Block, 0 Counter (rerollable with ★ Hero Fate)%s" % (" · Hero Fate Reroll" if is_rerolled else "")

	c.draw.connect(func():
		var rect := Rect2(Vector2.ZERO, c.size)
		var bg := Color(0.055, 0.058, 0.064, 0.96)
		var border := ThemePalette.LINE_CRISP
		var glyph_col := ThemePalette.TEXT_FAINT
		var lbl_txt := "—"
		var lbl_col := ThemePalette.TEXT_FAINT

		match kind:
			"unrolled":
				bg = ThemePalette.GRAPHITE_CELL
				border = (ThemePalette.SIGNAL_VOLT if is_attack_die else ThemePalette.SIGNAL_CYAN) * Color(1, 1, 1, 0.50)
				glyph_col = border
				lbl_txt = "ATK" if is_attack_die else "DEF"
				lbl_col = ThemePalette.TEXT_MUTED
			"crit":
				bg = ThemePalette.SIGNAL_RED
				border = ThemePalette.SIGNAL_RED
				glyph_col = Color.WHITE
				lbl_txt = "CRIT"
				lbl_col = Color.WHITE
			"hit":
				bg = ThemePalette.BONE_WHITE
				border = ThemePalette.BONE_WHITE
				glyph_col = ThemePalette.BG_CARBON
				lbl_txt = "HIT"
				lbl_col = ThemePalette.BG_CARBON
			"surge":
				if surge_active:
					bg = Color(0.18, 0.13, 0.04, 0.98)
					border = ThemePalette.SIGNAL_AMBER
					glyph_col = ThemePalette.SIGNAL_AMBER
					lbl_txt = "SRG+"
					lbl_col = ThemePalette.SIGNAL_AMBER
				else:
					bg = Color(0.06, 0.062, 0.068, 0.96)
					border = ThemePalette.LINE_CRISP
					glyph_col = ThemePalette.TEXT_MUTED
					lbl_txt = "SRG"
					lbl_col = ThemePalette.TEXT_FAINT
			"miss":
				bg = Color(0.045, 0.048, 0.054, 0.96)
				border = ThemePalette.LINE_FAINT
				glyph_col = ThemePalette.TEXT_FAINT
				lbl_txt = "MISS"
				lbl_col = ThemePalette.TEXT_FAINT
			"fortify":
				bg = ThemePalette.SIGNAL_CYAN
				border = ThemePalette.SIGNAL_RED
				glyph_col = ThemePalette.BG_CARBON
				lbl_txt = "FRT"
				lbl_col = ThemePalette.BG_CARBON
			"shield":
				bg = ThemePalette.SIGNAL_CYAN
				border = ThemePalette.SIGNAL_CYAN
				glyph_col = ThemePalette.BG_CARBON
				lbl_txt = "SHD"
				lbl_col = ThemePalette.BG_CARBON
			"counter":
				bg = ThemePalette.SIGNAL_RED
				border = ThemePalette.SIGNAL_RED
				glyph_col = Color.WHITE
				lbl_txt = "CTR"
				lbl_col = Color.WHITE
			"blank":
				bg = Color(0.045, 0.048, 0.054, 0.96)
				border = ThemePalette.LINE_FAINT
				glyph_col = ThemePalette.TEXT_FAINT
				lbl_txt = "—"
				lbl_col = ThemePalette.TEXT_FAINT

		c.draw_rect(rect, bg, true)
		if kind == "fortify":
			# Split right-half Swiss Vermilion accent slab for Fortified Counter (⛨ + ⚡)!
			c.draw_rect(Rect2(rect.size.x * 0.52, 0.0, rect.size.x * 0.48, rect.size.y), ThemePalette.SIGNAL_RED, true)
		c.draw_rect(rect, ThemePalette.SIGNAL_AMBER if is_rerolled else border, false, 2.0 if is_rerolled else 1.0)
		if is_rerolled:
			# Crisp corner Hero Fate reroll registration triangle!
			c.draw_colored_polygon(PackedVector2Array([Vector2(rect.size.x - 6.0, 0.0), Vector2(rect.size.x, 0.0), Vector2(rect.size.x, 6.0)]), ThemePalette.SIGNAL_AMBER)

		# Center of upper vector symbol viewport
		var cx := rect.size.x * 0.5
		var cy := rect.size.y * 0.38
		var r := minf(rect.size.x, rect.size.y) * 0.24

		match kind:
			"crit":
				# 4-point SL24 Tactical Breach Starburst (✦)
				var pts := PackedVector2Array([
					Vector2(cx, cy - r * 1.15), Vector2(cx + r * 0.34, cy - r * 0.34),
					Vector2(cx + r * 1.15, cy), Vector2(cx + r * 0.34, cy + r * 0.34),
					Vector2(cx, cy + r * 1.15), Vector2(cx - r * 0.34, cy + r * 0.34),
					Vector2(cx - r * 1.15, cy), Vector2(cx - r * 0.34, cy - r * 0.34),
				])
				c.draw_colored_polygon(pts, glyph_col)
			"hit":
				# Bold Military Impact Crosshair (✕)
				c.draw_line(Vector2(cx - r * 0.82, cy - r * 0.82), Vector2(cx + r * 0.82, cy + r * 0.82), glyph_col, 2.4)
				c.draw_line(Vector2(cx + r * 0.82, cy - r * 0.82), Vector2(cx - r * 0.82, cy + r * 0.82), glyph_col, 2.4)
			"surge":
				# Sharp Tactical Surge Diamond (◆)
				var dpts := PackedVector2Array([
					Vector2(cx, cy - r), Vector2(cx + r * 0.85, cy),
					Vector2(cx, cy + r), Vector2(cx - r * 0.85, cy),
				])
				if surge_active:
					c.draw_colored_polygon(dpts, glyph_col)
				else:
					c.draw_polyline(PackedVector2Array([dpts[0], dpts[1], dpts[2], dpts[3], dpts[0]]), glyph_col, 1.5)
			"shield":
				# Brutalist Angular Shield (⛨)
				var spts := PackedVector2Array([
					Vector2(cx - r * 0.82, cy - r * 0.85), Vector2(cx + r * 0.82, cy - r * 0.85),
					Vector2(cx + r * 0.82, cy + r * 0.05), Vector2(cx, cy + r * 0.98),
					Vector2(cx - r * 0.82, cy + r * 0.05),
				])
				c.draw_colored_polygon(spts, glyph_col)
			"counter":
				# Angular Return-Fire Lightning Bolt (⚡)
				var bpts := PackedVector2Array([
					Vector2(cx + r * 0.25, cy - r * 1.05), Vector2(cx - r * 0.65, cy + r * 0.08),
					Vector2(cx - r * 0.02, cy + r * 0.08), Vector2(cx - r * 0.30, cy + r * 1.05),
					Vector2(cx + r * 0.65, cy - r * 0.12), Vector2(cx + r * 0.05, cy - r * 0.12),
				])
				c.draw_colored_polygon(bpts, glyph_col)
			"fortify":
				# Dual Symbol: Compact Shield on left + Compact Bolt on right!
				var sx := rect.size.x * 0.27
				var bx := rect.size.x * 0.74
				var sr := r * 0.72
				var spts2 := PackedVector2Array([
					Vector2(sx - sr * 0.8, cy - sr * 0.85), Vector2(sx + sr * 0.8, cy - sr * 0.85),
					Vector2(sx + sr * 0.8, cy + sr * 0.05), Vector2(sx, cy + sr * 0.95),
					Vector2(sx - sr * 0.8, cy + sr * 0.05),
				])
				c.draw_colored_polygon(spts2, ThemePalette.BG_CARBON)
				var bpts2 := PackedVector2Array([
					Vector2(bx + sr * 0.25, cy - sr * 1.0), Vector2(bx - sr * 0.60, cy + sr * 0.1),
					Vector2(bx - sr * 0.02, cy + sr * 0.1), Vector2(bx - sr * 0.25, cy + sr * 1.0),
					Vector2(bx + sr * 0.60, cy - sr * 0.12), Vector2(bx + sr * 0.04, cy - sr * 0.12),
				])
				c.draw_colored_polygon(bpts2, ThemePalette.BG_CARBON)
			"unrolled":
				if is_attack_die:
					c.draw_line(Vector2(cx - r * 0.65, cy - r * 0.65), Vector2(cx + r * 0.65, cy + r * 0.65), glyph_col, 1.5)
					c.draw_line(Vector2(cx + r * 0.65, cy - r * 0.65), Vector2(cx - r * 0.65, cy + r * 0.65), glyph_col, 1.5)
				else:
					var spu := PackedVector2Array([
						Vector2(cx - r * 0.70, cy - r * 0.72), Vector2(cx + r * 0.70, cy - r * 0.72),
						Vector2(cx + r * 0.70, cy + r * 0.04), Vector2(cx, cy + r * 0.82),
						Vector2(cx - r * 0.70, cy + r * 0.04), Vector2(cx - r * 0.70, cy - r * 0.72),
					])
					c.draw_polyline(spu, glyph_col, 1.4)
			_:
				c.draw_line(Vector2(cx - r * 0.65, cy), Vector2(cx + r * 0.65, cy), glyph_col, 1.8)

		# Micro-label cleanly along bottom of die tile so EVERY player reads symbols instantly!
		var fm: Font = ThemePalette.font_mono_bold if ThemePalette.font_mono_bold != null else ThemeDB.fallback_font
		var fsz := 7 if rect.size.x >= 30.0 else 6
		c.draw_string(fm, Vector2(0.0, rect.size.y - 3.5), lbl_txt, HORIZONTAL_ALIGNMENT_CENTER, int(rect.size.x), fsz, lbl_col)
	)
	return c


func _make_clash_math_cell(title_txt: String, dmg_txt: String, eq_txt: String, hot: bool) -> PanelContainer:
	var p := PanelContainer.new()
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.095, 0.032, 0.032, 0.96) if hot else ThemePalette.BG_VOID
	sb.border_color = ThemePalette.SIGNAL_RED if hot else ThemePalette.LINE_FAINT
	sb.set_border_width_all(1)
	sb.border_width_left = 3
	sb.content_margin_left = 7
	sb.content_margin_right = 7
	sb.content_margin_top = 3
	sb.content_margin_bottom = 3
	p.add_theme_stylebox_override("panel", sb)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 1)
	p.add_child(vb)

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 6)
	top.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_child(top)

	var tl := Label.new()
	tl.text = title_txt
	tl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ThemePalette.style_mono_label(tl, 7, ThemePalette.TEXT_MUTED, true)
	top.add_child(tl)

	var dl := Label.new()
	dl.text = dmg_txt
	ThemePalette.style_title_label(dl, 16, ThemePalette.SIGNAL_RED if hot else ThemePalette.TEXT_MUTED)
	dl.remove_theme_color_override("font_shadow_color")
	top.add_child(dl)

	var el := Label.new()
	el.text = eq_txt
	el.clip_text = true
	el.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	ThemePalette.style_mono_label(el, 7, ThemePalette.INDUSTRIAL_WHITE if hot else ThemePalette.TEXT_FAINT)
	vb.add_child(el)
	return p


func _render_combat_stack(
	stack: Array,
	resolved_stack: Array,
	_stage: String,
	_is_active: bool,
	has_counter_opp: bool,
	viewer: int,
	att_idx: int
) -> void:
	for ch in _combat_stack_box.get_children():
		ch.queue_free()

	var total_shown := stack.size() + resolved_stack.size()
	_combat_stack_panel.visible = (total_shown > 0)
	if total_shown == 0:
		return

	_combat_stack_count_lbl.text = "%02d" % (stack.size() if not stack.is_empty() else resolved_stack.size())
	_combat_stack_hdr_lbl.text = "CARDS ON STACK" if not stack.is_empty() else "CARDS PLAYED THIS BATTLE"
	var st_hint := _combat_stack_panel.find_child("CombatStackHint", true, false) as Label
	if st_hint != null:
		st_hint.text = "LIFO" if not stack.is_empty() else "HISTORY"
	var st_sc := _combat_stack_panel.find_child("CombatStackScroll", true, false) as ScrollContainer
	if st_sc != null:
		var est_h := float(stack.size()) * 56.0 + float(resolved_stack.size()) * 28.0
		var max_h := 74.0 if _combat_log_expanded else 156.0
		st_sc.custom_minimum_size = Vector2(0, clampf(est_h, 30.0, max_h))
	var viewer_side := "attacker" if viewer == att_idx else "defender"

	# Render ACTIVE LIFO STACK TOP-TO-BOTTOM (index stack.size()-1 resolves FIRST!)
	for i in range(stack.size() - 1, -1, -1):
		var item: Dictionary = stack[i]
		var is_top := (i == stack.size() - 1)
		var item_side := str(item.get("side", ""))
		var is_att := (item_side == "attacker")
		var is_mine := (item_side == viewer_side)
		var is_ctr := bool(item.get("countered", false))
		var card_d: Dictionary = item.get("card", {})
		var is_counter_card := str(card_d.get("timing", "")) == "counter"
		var target_title := str(item.get("target_title", ""))
		var is_counterable_top := is_top and not is_ctr and not is_mine and str(item.get("kind", "")) == "card" and not bool(card_d.get("uncounterable", false))

		var accent := ThemePalette.SIGNAL_RED if (is_ctr or is_counter_card or not is_mine) else ThemePalette.SIGNAL_VOLT

		var card_p := PanelContainer.new()
		var csb := StyleBoxFlat.new()
		if is_ctr:
			csb.bg_color = Color(0.07, 0.028, 0.028, 0.95)
		elif is_counterable_top and has_counter_opp:
			csb.bg_color = Color(0.13, 0.036, 0.036, 0.98)
		else:
			csb.bg_color = ThemePalette.GRAPHITE_SURFACE
		csb.border_color = ThemePalette.SIGNAL_RED if (is_counterable_top and has_counter_opp) else (accent if is_top else ThemePalette.LINE_CRISP)
		csb.set_border_width_all(2 if (is_top and not is_ctr) else 1)
		csb.border_width_left = 4
		csb.content_margin_left = 6
		csb.content_margin_right = 6
		csb.content_margin_top = 4
		csb.content_margin_bottom = 4
		card_p.add_theme_stylebox_override("panel", csb)
		if not card_d.is_empty():
			card_p.mouse_filter = Control.MOUSE_FILTER_STOP
			card_p.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
			card_p.tooltip_text = "Click to inspect full 3D card"
			var cd_ref := card_d.duplicate(true)
			card_p.gui_input.connect(func(ev):
				if ev is InputEventMouseButton and ev.pressed and (ev.button_index == MOUSE_BUTTON_LEFT or ev.button_index == MOUSE_BUTTON_RIGHT):
					_inspect_modal.show_card(cd_ref, bool(cd_ref.get("is_foil", false)), false)
			)
		_combat_stack_box.add_child(card_p)

		var row_hb := HBoxContainer.new()
		row_hb.add_theme_constant_override("separation", 7)
		row_hb.alignment = BoxContainer.ALIGNMENT_CENTER
		card_p.add_child(row_hb)

		var thumb_frame := PanelContainer.new()
		thumb_frame.custom_minimum_size = Vector2(36, 36)
		thumb_frame.add_theme_stylebox_override("panel", ThemePalette.make_panel_style(ThemePalette.BG_VOID, accent, 1, 0, 1))
		row_hb.add_child(thumb_frame)

		var art_tex: Texture2D = CardDB.get_card_art(str(card_d.get("id", ""))) if not card_d.is_empty() else null
		if art_tex != null:
			var tr := TextureRect.new()
			tr.texture = art_tex
			tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
			tr.custom_minimum_size = Vector2(32, 32)
			if is_ctr:
				tr.modulate = Color(0.55, 0.35, 0.35, 0.8)
			thumb_frame.add_child(tr)
		else:
			var fl := Label.new()
			fl.text = "★"
			fl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			fl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			ThemePalette.style_title_label(fl, 20, ThemePalette.SIGNAL_AMBER)
			thumb_frame.add_child(fl)

		var cvb := VBoxContainer.new()
		cvb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cvb.add_theme_constant_override("separation", 1)
		row_hb.add_child(cvb)

		var thb := HBoxContainer.new()
		thb.add_theme_constant_override("separation", 5)
		cvb.add_child(thb)

		var side_l := Label.new()
		side_l.text = "#%02d · %s (%s)" % [i + 1, "ATT" if is_att else "DEF", "YOU" if is_mine else "OPPONENT"]
		side_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ThemePalette.style_mono_label(side_l, 7, accent, true)
		thb.add_child(side_l)

		var tag_p := PanelContainer.new()
		var tpsb := StyleBoxFlat.new()
		var tag_txt := "QUEUED"
		var tag_ink := ThemePalette.TEXT_FAINT
		if is_ctr:
			tpsb.bg_color = ThemePalette.SIGNAL_RED
			tag_txt = "✕ COUNTERED"
			tag_ink = Color.WHITE
		elif is_counterable_top and has_counter_opp:
			tpsb.bg_color = ThemePalette.SIGNAL_RED
			tag_txt = "⚡ CAN COUNTER ▲"
			tag_ink = Color.WHITE
		elif is_top:
			tpsb.bg_color = ThemePalette.INDUSTRIAL_WHITE
			tag_txt = "NEXT ▲"
			tag_ink = ThemePalette.BG_CARBON
		else:
			tpsb.bg_color = ThemePalette.BG_VOID
			tpsb.border_color = ThemePalette.LINE_FAINT
			tpsb.set_border_width_all(1)
		tpsb.content_margin_left = 5
		tpsb.content_margin_right = 5
		tpsb.content_margin_top = 1
		tpsb.content_margin_bottom = 1
		tag_p.add_theme_stylebox_override("panel", tpsb)
		var tag_l := Label.new()
		tag_l.text = tag_txt
		ThemePalette.style_mono_label(tag_l, 7, tag_ink, true)
		tag_p.add_child(tag_l)
		thb.add_child(tag_p)

		var name_l := Label.new()
		var suffix := (" → %s" % target_title) if (is_counter_card and target_title != "") else ""
		name_l.text = str(item.get("title", "EVENT")) + suffix
		name_l.clip_text = true
		name_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		ThemePalette.style_header_label(name_l, 13, ThemePalette.TEXT_FAINT if is_ctr else ThemePalette.INDUSTRIAL_WHITE)
		cvb.add_child(name_l)

		var sum_l := Label.new()
		sum_l.text = str(item.get("summary", ""))
		sum_l.clip_text = true
		sum_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		ThemePalette.style_mono_label(sum_l, 7, ThemePalette.TEXT_MUTED)
		cvb.add_child(sum_l)

	# RESOLVED / COUNTERED CARDS PLAYED THIS BATTLE (Clickable to inspect!)
	for ri in range(resolved_stack.size() - 1, -1, -1):
		var rec: Dictionary = resolved_stack[ri]
		var rstat := str(rec.get("status", "resolved"))
		var rec_mine := (str(rec.get("side", "")) == viewer_side)
		var rcol := ThemePalette.SIGNAL_RED if (rstat in ["countered", "counter_hit", "hijacked"] or not rec_mine) else ThemePalette.SIGNAL_VOLT
		var icon := "✕" if rstat == "countered" else ("⚡" if rstat in ["counter_hit", "hijacked"] else "✓")

		var rp := PanelContainer.new()
		var rsb := StyleBoxFlat.new()
		rsb.bg_color = ThemePalette.BG_VOID
		rsb.border_color = rcol * Color(1, 1, 1, 0.45)
		rsb.set_border_width_all(1)
		rsb.border_width_left = 3
		rsb.content_margin_left = 6
		rsb.content_margin_right = 6
		rsb.content_margin_top = 3
		rsb.content_margin_bottom = 3
		rp.add_theme_stylebox_override("panel", rsb)

		var rcard: Dictionary = rec.get("card", {})
		var rcid := str(rec.get("card_id", ""))
		if not rcard.is_empty() or rcid != "":
			rp.mouse_filter = Control.MOUSE_FILTER_STOP
			rp.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
			rp.tooltip_text = "Click to inspect full 3D card"
			var rref := rcard.duplicate(true) if not rcard.is_empty() else CardDB.get_card(rcid)
			rp.gui_input.connect(func(ev):
				if ev is InputEventMouseButton and ev.pressed and (ev.button_index == MOUSE_BUTTON_LEFT or ev.button_index == MOUSE_BUTTON_RIGHT):
					if not rref.is_empty():
						_inspect_modal.show_card(rref, false, false)
			)
		_combat_stack_box.add_child(rp)

		var rhb := HBoxContainer.new()
		rhb.add_theme_constant_override("separation", 5)
		rhb.alignment = BoxContainer.ALIGNMENT_CENTER
		rp.add_child(rhb)

		var il := Label.new()
		il.text = "%s %s" % [icon, "YOU" if rec_mine else "FOE"]
		ThemePalette.style_mono_label(il, 7, rcol, true)
		rhb.add_child(il)

		var rname := Label.new()
		rname.text = str(rec.get("title", "CARD"))
		ThemePalette.style_mono_label(rname, 8, ThemePalette.TEXT_FAINT if rstat == "countered" else ThemePalette.INDUSTRIAL_WHITE, true)
		rhb.add_child(rname)

		var rsum := Label.new()
		rsum.text = "· " + str(rec.get("summary", ""))
		rsum.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		rsum.clip_text = true
		rsum.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		ThemePalette.style_mono_label(rsum, 7, ThemePalette.TEXT_MUTED)
		rhb.add_child(rsum)


func _render_combat_battle_log(phase_log: Array) -> void:
	for ch in _combat_log_box.get_children():
		ch.queue_free()
	_combat_log_count_lbl.text = "%02d EVT" % phase_log.size()
	if _combat_log_toggle_btn != null:
		_combat_log_toggle_btn.text = "LOG (%d)" % phase_log.size()

	for i in range(phase_log.size() - 1, -1, -1):
		var raw := str(phase_log[i])
		var is_latest := (i == phase_log.size() - 1)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		_combat_log_box.add_child(row)

		var idx_l := Label.new()
		idx_l.text = "%02d" % (i + 1)
		idx_l.custom_minimum_size = Vector2(18, 0)
		ThemePalette.style_mono_label(idx_l, 8, ThemePalette.SIGNAL_ORANGE if is_latest else ThemePalette.TEXT_FAINT, true)
		row.add_child(idx_l)

		var col := ThemePalette.INDUSTRIAL_WHITE if is_latest else ThemePalette.TEXT_MUTED
		if raw.begins_with("DICE ROLLED:") or raw.begins_with("VICTORY:") or raw.begins_with("DEFENSE HOLDS:") or raw.begins_with("CRITICAL:"):
			col = ThemePalette.SIGNAL_ORANGE if is_latest else ThemePalette.INDUSTRIAL_WHITE
		var txt_l := Label.new()
		txt_l.text = raw
		txt_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		txt_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		ThemePalette.style_mono_label(txt_l, 8, col, is_latest)
		row.add_child(txt_l)


func _show_gameover_modal() -> void:
	if _gameover_modal.visible:
		return
	var viewer := int(view["viewer"])
	var won := int(view["winner"]) == viewer
	var wtype := str(view.get("win_type", ""))
	var reason_raw := str(view.get("win_reason", ""))
	if wtype == "":
		var rl := reason_raw.to_lower()
		if "hq" in rl or "firebase" in rl or "decapitation" in rl:
			wtype = "hq"
		elif "limit" in rl or "blackout" in rl:
			wtype = "round_limit"
		elif "clock" in rl or "time" in rl:
			wtype = "clock"
		elif "forfeit" in rl:
			wtype = "forfeit"
		elif "bootcamp" in rl or "advanced ops" in rl:
			wtype = "tutorial"
		elif "vp" in rl or "victory point" in rl or "dominion" in rl:
			wtype = "vp"

	var title_txt := "VICTORY" if won else "DEFEAT"
	match wtype:
		"hq":
			title_txt = "ENEMY HQ DESTROYED" if won else "YOUR HQ FELL"
		"vp":
			title_txt = "VICTORY ON VP" if won else "DEFEAT ON VP"
		"round_limit":
			title_txt = "VICTORY — VP DECISION" if won else "DEFEAT — VP DECISION"
		"clock":
			title_txt = "VICTORY — TIME OUT" if won else "TIME EXPIRED"
		"forfeit":
			title_txt = "OPPONENT FORFEITED" if won else "MATCH FORFEITED"
		"tutorial":
			title_txt = "DRILL COMPLETE" if won else "DRILL FAILED"

	var reward := NetworkManager.claim_match_rewards_once()
	_gameover_top_bar.color = ThemePalette.SIGNAL_VOLT if won else ThemePalette.SIGNAL_RED
	_gameover_badge.text = ("VICTORY // AFTER-ACTION DEBRIEF" if won else "DEFEAT // AFTER-ACTION DEBRIEF")
	_gameover_badge.add_theme_color_override("font_color", ThemePalette.SIGNAL_CYAN if won else ThemePalette.SIGNAL_RED)
	_gameover_title.text = title_txt
	_gameover_title.add_theme_color_override("font_color", ThemePalette.SIGNAL_VOLT if won else ThemePalette.SIGNAL_RED)

	_gameover_stat_rnd.text = "%02d" % int(view["round"])
	_gameover_stat_vp.text = "%02d – %02d" % [int(view["players"][viewer]["vp"]), int(view["players"][1 - viewer]["vp"])]
	_gameover_stat_scrip.text = "+%03d" % int(reward.get("total_scrip", 0))

	var lines: Array[String] = [
		"[b]%s[/b]" % reason_raw.to_upper(),
	]
	if not reward.is_empty():
		lines.append("")
		lines.append("[code][color=#C8FF2E][ PAYOUT BREAKDOWN ][/color][/code]")
		lines.append("  • Base Deployment: [color=#F3EFE8]+%d Scrip[/color]" % int(reward["base_scrip"]))
		if int(reward["win_bonus"]) > 0:
			lines.append("  • Victory Bonus: [color=#C8FF2E]+%d Scrip[/color]" % int(reward["win_bonus"]))
		if int(reward["vp_bonus"]) > 0:
			lines.append("  • Victory Points Bonus: [color=#F3EFE8]+%d Scrip[/color]" % int(reward["vp_bonus"]))
		if int(reward["contract_bonus"]) > 0:
			lines.append("  • Completed Contracts (%s): [color=#C8FF2E]+%d Scrip[/color]" % [", ".join(reward["completed_contracts"]), int(reward["contract_bonus"])])

	_gameover_body.text = "\n".join(lines)
	_gameover_modal.visible = true


func _compute_client_supplied_hexes() -> Dictionary:
	var viewer := int(view["viewer"])
	var w := int(view["map"]["width"])
	var h := int(view["map"]["height"])
	var sup: Dictionary = {}
	for k in view["map"]["tiles"].keys():
		var fac: Dictionary = view["map"]["tiles"][k].get("facility", {})
		if not fac.is_empty() and int(fac.get("owner", -1)) == viewer and int(fac.get("disabled_rounds", 0)) <= 0:
			for p in HexMath.hexes_in_radius(HexMath.parse_key(k), int(fac.get("supply_range", 2)), w, h):
				sup[HexMath.key(p)] = true
	for a in view["armies"].values():
		if int(a["owner"]) != viewer:
			continue
		var best_sr := 0
		for u in a["units"]:
			if u.get("abilities", []).has("airlift"):
				best_sr = maxi(best_sr, int(u.get("supply_range", 2)))
		if not a["hero"].is_empty() and a["hero"].get("abilities", []).has("airlift"):
			best_sr = maxi(best_sr, 2)
		if best_sr > 0:
			for p in HexMath.hexes_in_radius(Vector2i(int(a["x"]), int(a["y"])), best_sr, w, h):
				sup[HexMath.key(p)] = true
	return sup


func _find_view_army_at(tile_key: String, owner_idx: int) -> String:
	for aid in view.get("armies", {}).keys():
		var a: Dictionary = view["armies"][aid]
		if int(a["owner"]) == owner_idx and HexMath.key(Vector2i(int(a["x"]), int(a["y"]))) == tile_key:
			return aid
	return ""


func _show_toast(msg: String) -> void:
	_toast_lbl.text = msg.to_upper()
	var modal_open := (_combat_modal != null and _combat_modal.visible) or (_bid_modal != null and _bid_modal.visible) or (_battle_order_modal != null and _battle_order_modal.visible)
	if modal_open and _toast_panel.get_parent() is Control:
		var par_h: float = (_toast_panel.get_parent() as Control).size.y
		_toast_panel.position = Vector2(56, maxf(12.0, par_h - 34.0))
	else:
		_toast_panel.position = Vector2(14, 12)
	_toast_panel.visible = true
	_toast_timer = 4.0


func _on_peer_disconnected(reason: String) -> void:
	_show_toast(reason)
	_gameover_title.text = "LINK SEVERED"
	_gameover_body.text = reason
	_gameover_modal.visible = true


func _lbl(txt: String, col: Color, sz: int = 12) -> Label:
	var l := Label.new()
	l.text = txt
	l.add_theme_color_override("font_color", col)
	l.add_theme_font_size_override("font_size", sz)
	return l


func _make_full_vsep(col: Color) -> ColorRect:
	var s := ColorRect.new()
	s.custom_minimum_size = Vector2(1, 0)
	s.size_flags_vertical = Control.SIZE_EXPAND_FILL
	s.color = col
	return s


func _add_recon_stat_cell(parent: HBoxContainer, tag: String, val: String, accent: Color) -> Label:
	var p := PanelContainer.new()
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.024, 0.034, 0.044, 0.96)
	sb.border_color = ThemePalette.LINE_CRISP
	sb.set_border_width_all(1)
	sb.border_width_top = 2
	sb.content_margin_left = 6
	sb.content_margin_right = 6
	sb.content_margin_top = 3
	sb.content_margin_bottom = 3
	p.add_theme_stylebox_override("panel", sb)
	parent.add_child(p)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 0)
	p.add_child(vb)

	var tl := Label.new()
	tl.text = tag
	ThemePalette.style_mono_label(tl, 7, ThemePalette.TEXT_FAINT, true)
	vb.add_child(tl)

	var vl := Label.new()
	vl.text = val
	ThemePalette.style_title_label(vl, 17, accent)
	vl.remove_theme_color_override("font_shadow_color")
	vb.add_child(vl)
	return vl


func _add_dock_stat_cell(parent: HBoxContainer, tag: String, val: String, accent: Color) -> Label:
	var p := PanelContainer.new()
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.036, 0.050, 0.064, 0.96)
	sb.border_color = ThemePalette.LINE_CRISP
	sb.set_border_width_all(1)
	sb.border_width_left = 2
	sb.content_margin_left = 7
	sb.content_margin_right = 6
	sb.content_margin_top = 4
	sb.content_margin_bottom = 3
	p.add_theme_stylebox_override("panel", sb)
	parent.add_child(p)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 0)
	p.add_child(vb)

	var tl := Label.new()
	tl.text = tag
	ThemePalette.style_mono_label(tl, 7, ThemePalette.TEXT_MUTED, true)
	vb.add_child(tl)

	var vl := Label.new()
	vl.text = val
	ThemePalette.style_title_label(vl, 22, accent)
	vl.remove_theme_color_override("font_shadow_color")
	vb.add_child(vl)
	return vl


func _make_feature_strip(title_txt: String, badge_txt: String, accent: Color, res_key: String = "") -> PanelContainer:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.032, 0.045, 0.058, 0.94)
	sb.border_color = accent * Color(1, 1, 1, 0.45)
	sb.set_border_width_all(1)
	sb.border_width_left = 3
	sb.content_margin_left = 7
	sb.content_margin_right = 6
	sb.content_margin_top = 3
	sb.content_margin_bottom = 3
	p.add_theme_stylebox_override("panel", sb)

	var hb := HBoxContainer.new()
	hb.alignment = BoxContainer.ALIGNMENT_CENTER
	hb.add_theme_constant_override("separation", 5)
	p.add_child(hb)

	if res_key != "":
		hb.add_child(GraphicChrome.make_resource_icon(res_key, accent, 10.0))

	var tl := Label.new()
	tl.text = title_txt
	tl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tl.clip_text = true
	tl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	ThemePalette.style_mono_label(tl, 8, ThemePalette.BONE_WHITE, true)
	hb.add_child(tl)

	var bl := Label.new()
	bl.text = badge_txt
	ThemePalette.style_mono_label(bl, 8, accent.lightened(0.12), true)
	hb.add_child(bl)
	return p


func _make_hp_bar(cur_hp: int, max_hp: int, accent: Color) -> Control:
	var bar := Control.new()
	bar.custom_minimum_size = Vector2(0, 6)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var ratio: float = clampf(float(cur_hp) / maxf(1.0, float(max_hp)), 0.0, 1.0)
	var fill_col: Color = accent if ratio > 0.5 else (ThemePalette.SIGNAL_AMBER if ratio > 0.25 else ThemePalette.SIGNAL_RED)
	bar.draw.connect(func():
		var w := bar.size.x
		var h := bar.size.y
		bar.draw_rect(Rect2(0.0, 0.0, w, h), Color(0.02, 0.03, 0.04, 0.96), true)
		if ratio > 0.0:
			bar.draw_rect(Rect2(0.0, 0.0, maxf(3.0, w * ratio), h), fill_col, true)
		bar.draw_rect(Rect2(0.0, 0.0, w, h), ThemePalette.LINE_CRISP, false, 1.0)
	)
	return bar


func _make_hero_dossier_card(hero: Dictionary, accent: Color) -> PanelContainer:
	var p := PanelContainer.new()
	var fcol: Color = ThemePalette.faction_color(str(hero.get("faction", "neutral")))
	var sb := StyleBoxFlat.new()
	sb.bg_color = ThemePalette.GRAPHITE_CELL
	sb.border_color = fcol * Color(1, 1, 1, 0.55)
	sb.set_border_width_all(1)
	sb.border_width_left = 3
	sb.set_content_margin_all(7)
	p.add_theme_stylebox_override("panel", sb)
	p.mouse_filter = Control.MOUSE_FILTER_STOP
	p.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	p.tooltip_text = "Click to inspect Hero 3D card"
	var hero_ref := hero.duplicate(true)
	p.gui_input.connect(func(ev):
		if ev is InputEventMouseButton and ev.pressed and (ev.button_index == MOUSE_BUTTON_LEFT or ev.button_index == MOUSE_BUTTON_RIGHT):
			_inspect_combat_entity(hero_ref)
	)

	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 8)
	p.add_child(hb)

	# 42x42 Cropped Hero Portrait Thumbnail
	var port_frame := PanelContainer.new()
	port_frame.custom_minimum_size = Vector2(44, 44)
	port_frame.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	port_frame.add_theme_stylebox_override("panel", ThemePalette.make_panel_style(ThemePalette.BG_VOID, fcol, 1, 0, 1))
	hb.add_child(port_frame)

	var ptr := TextureRect.new()
	ptr.texture = CardDB.get_card_art(str(hero.get("id", hero.get("card_id", ""))))
	ptr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	ptr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	ptr.custom_minimum_size = Vector2(40, 40)
	port_frame.add_child(ptr)

	var rvb := VBoxContainer.new()
	rvb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rvb.add_theme_constant_override("separation", 4)
	hb.add_child(rvb)

	var nhb := HBoxContainer.new()
	nhb.alignment = BoxContainer.ALIGNMENT_CENTER
	nhb.add_theme_constant_override("separation", 4)
	rvb.add_child(nhb)

	var nl := Label.new()
	nl.text = ("★ " + str(hero.get("name", "HERO"))).to_upper()
	nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nl.clip_text = true
	nl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	ThemePalette.style_header_label(nl, 14, ThemePalette.AMBER_LIGHT)
	nhb.add_child(nl)

	var hpl := Label.new()
	hpl.text = "%d/%d" % [int(hero.get("hp", 0)), int(hero.get("max_hp", 1))]
	ThemePalette.style_mono_label(hpl, 9, accent, true)
	nhb.add_child(hpl)

	rvb.add_child(_make_hp_bar(int(hero.get("hp", 0)), int(hero.get("max_hp", 1)), accent))

	# 4-Cell Tabular Hero Telemetry Strip (ATK | DEF | CR | FATE)
	var st_hb := HBoxContainer.new()
	st_hb.add_theme_constant_override("separation", 4)
	rvb.add_child(st_hb)
	for pair in [
		["ATK", str(int(hero.get("attack", 0))), ThemePalette.SIGNAL_RED],
		["DEF", str(int(hero.get("defense", 0))), ThemePalette.SIGNAL_CYAN],
		["CR", str(int(hero.get("command_rating", 0))), ThemePalette.BONE_WHITE],
		["FATE", str(int(hero.get("fate", 0))), ThemePalette.SIGNAL_AMBER],
	]:
		var cell := PanelContainer.new()
		cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var csb := StyleBoxFlat.new()
		csb.bg_color = Color(0.024, 0.032, 0.042, 0.96)
		csb.border_color = ThemePalette.LINE_FAINT
		csb.set_border_width_all(1)
		csb.content_margin_left = 3
		csb.content_margin_right = 3
		csb.content_margin_top = 1
		csb.content_margin_bottom = 1
		cell.add_theme_stylebox_override("panel", csb)
		st_hb.add_child(cell)
		var cl := Label.new()
		cl.text = "%s %s" % [str(pair[0]), str(pair[1])]
		cl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		ThemePalette.style_mono_label(cl, 7, pair[2], true)
		cell.add_child(cl)

	return p


func _make_unit_strip_card(u: Dictionary, accent: Color) -> PanelContainer:
	var p := PanelContainer.new()
	var fcol: Color = ThemePalette.faction_color(str(u.get("faction", "neutral")))
	var sb := StyleBoxFlat.new()
	sb.bg_color = ThemePalette.GRAPHITE_CELL
	sb.border_color = ThemePalette.LINE_CRISP
	sb.set_border_width_all(1)
	sb.border_width_left = 3
	sb.set_content_margin_all(5)
	p.add_theme_stylebox_override("panel", sb)
	p.mouse_filter = Control.MOUSE_FILTER_STOP
	p.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	p.tooltip_text = "Click to inspect full 3D card"
	var u_ref := u.duplicate(true)
	p.gui_input.connect(func(ev):
		if ev is InputEventMouseButton and ev.pressed and (ev.button_index == MOUSE_BUTTON_LEFT or ev.button_index == MOUSE_BUTTON_RIGHT):
			_inspect_combat_entity(u_ref)
	)

	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 7)
	p.add_child(hb)

	var pf := PanelContainer.new()
	pf.custom_minimum_size = Vector2(30, 30)
	pf.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pf.add_theme_stylebox_override("panel", ThemePalette.make_panel_style(ThemePalette.BG_VOID, fcol * Color(1, 1, 1, 0.7), 1, 0, 1))
	hb.add_child(pf)

	var ptr := TextureRect.new()
	ptr.texture = CardDB.get_card_art(str(u.get("id", u.get("card_id", ""))))
	ptr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	ptr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	ptr.custom_minimum_size = Vector2(26, 26)
	pf.add_child(ptr)

	var rvb := VBoxContainer.new()
	rvb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rvb.add_theme_constant_override("separation", 3)
	hb.add_child(rvb)

	var top_r := HBoxContainer.new()
	top_r.add_theme_constant_override("separation", 4)
	rvb.add_child(top_r)

	var nl := Label.new()
	nl.text = str(u.get("name", "UNIT")).to_upper()
	nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nl.clip_text = true
	nl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	ThemePalette.style_header_label(nl, 12, ThemePalette.BONE_WHITE)
	top_r.add_child(nl)

	var st := Label.new()
	st.text = "A%d D%d R%d M%d" % [int(u.get("attack", 0)), int(u.get("defense", 0)), int(u.get("range", 1)), int(u.get("move", 1))]
	ThemePalette.style_mono_label(st, 8, ThemePalette.TEXT_MUTED, true)
	top_r.add_child(st)

	var hp_hb := HBoxContainer.new()
	hp_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	hp_hb.add_theme_constant_override("separation", 6)
	rvb.add_child(hp_hb)
	hp_hb.add_child(_make_hp_bar(int(u.get("hp", 0)), int(u.get("max_hp", 1)), accent))
	var hpl := Label.new()
	hpl.text = "%d/%d" % [int(u.get("hp", 0)), int(u.get("max_hp", 1))]
	ThemePalette.style_mono_label(hpl, 8, accent, true)
	hp_hb.add_child(hpl)

	return p


func _make_order_button(label_txt: String, cost_txt: String, accent: Color, on_press: Callable) -> Button:
	var btn := Button.new()
	btn.custom_minimum_size = Vector2(0, 28)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ThemePalette.apply_button_theme(btn, accent)
	btn.pressed.connect(func():
		NoirAudio.play_sfx("click")
		on_press.call()
	)

	var pad := MarginContainer.new()
	pad.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	pad.add_theme_constant_override("margin_left", 10)
	pad.add_theme_constant_override("margin_right", 8)
	pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(pad)

	var hb := HBoxContainer.new()
	hb.alignment = BoxContainer.ALIGNMENT_CENTER
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pad.add_child(hb)

	var tl := Label.new()
	tl.text = label_txt
	tl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tl.clip_text = true
	tl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	tl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ThemePalette.style_header_label(tl, 12, ThemePalette.BONE_WHITE)
	hb.add_child(tl)

	var cl := Label.new()
	cl.text = cost_txt
	cl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ThemePalette.style_mono_label(cl, 8, accent.lightened(0.15), true)
	hb.add_child(cl)

	var lum: float = accent.r * 0.299 + accent.g * 0.587 + accent.b * 0.114
	var hov_ink: Color = ThemePalette.BG_CARBON if lum > 0.42 else Color.WHITE
	btn.mouse_entered.connect(func():
		tl.add_theme_color_override("font_color", hov_ink)
		cl.add_theme_color_override("font_color", hov_ink)
	)
	btn.mouse_exited.connect(func():
		tl.add_theme_color_override("font_color", ThemePalette.BONE_WHITE)
		cl.add_theme_color_override("font_color", accent.lightened(0.15))
	)
	return btn


func _format_telemetry_line(raw: String) -> String:
	var rnd_tag: String = ""
	var body: String = raw
	if raw.begins_with("[R") and raw.find("]") > 0:
		var br: int = raw.find("]")
		rnd_tag = raw.substr(1, br - 1)
		body = raw.substr(br + 1).strip_edges()

	var upper: String = body.to_upper()
	var dot_col: String = "#6E808C"
	var body_col: String = "#C9D1D7"
	if "COMBAT" in upper or "CRITICAL" in upper or "ASSASSIN" in upper or "SABOTAGE" in upper or "DESTROY" in upper:
		dot_col = "#FF3B30"
		body_col = "#FFD7D4"
	elif "EXTRACTION" in upper or "VICTORY" in upper or "GROVE" in upper or " VP" in upper:
		dot_col = "#C8FF2E"
		body_col = "#F3EFE8"
	elif "INITIATIVE" in upper or "ROUND " in upper:
		dot_col = "#00E5FF"
		body_col = "#E2EAEE"
	elif "DEPLOY" in upper or "CONSTRUCT" in upper or "DRAW" in upper or "TACTIC" in upper:
		dot_col = "#F2A93B"
		body_col = "#D6DDE2"

	var prefix := ("[color=#6E808C]%s[/color] " % rnd_tag) if rnd_tag != "" else ""
	return "%s[color=%s]■[/color] [color=%s]%s[/color]" % [prefix, dot_col, body_col, body]
