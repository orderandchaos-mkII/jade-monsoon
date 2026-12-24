class_name LobbyView
extends Control

## Brutalist Swiss-Industrial Theater Dispatch Console (1280x720):
##   - 4-column contiguous mission config manifest
##   - Left M/01 Solo Skirmish chamfered module with live procedural hex-sector schematic & coalition comparison
##   - Right M/02 ENet P2P chamfered dispatch module with 2-seat boarding passes & structured LAN scanner

signal back_requested()

var _player_deck_opt: OptionButton
var _ai_deck_opt: OptionButton
var _ai_engine_opt: OptionButton
var _preset_opt: OptionButton
var _clock_opt: OptionButton
var _budget_opt: OptionButton
var _all_access_chk: CheckBox
var _room_name_edit: LineEdit
var _ip_edit: LineEdit
var _port_edit: LineEdit
var _status_lbl: Label
var _seat_cards_hb: HBoxContainer
var _lan_rooms_box: VBoxContainer
var _lan_empty_lbl: Label
var _ready_btn: Button
var _leave_btn: Button
var _sector_schematic: Control
var _spec_grid_lbl: Label
var _spec_vp_lbl: Label
var _spec_rnd_lbl: Label
var _spec_grv_lbl: Label
var _p_fac_lbl: Label
var _ai_fac_lbl: Label
var _p_fac_bars: HBoxContainer
var _ai_fac_bars: HBoxContainer
var _cfg_deck_sub: Label
var _cfg_map_sub: Label
var _cfg_clk_sub: Label
var _cfg_bud_sub: Label

var _preset_ids: Array[String] = ["blitz", "standard", "campaign"]
var _clock_vals: Array[int] = [1800, 2400, 3000, 5400]
var _budget_vals: Array[int] = [150, 200, 250]
var _discovered_rooms: Dictionary = {}


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build_ui()
	NetworkManager.lobby_updated.connect(_on_lobby_updated)
	NetworkManager.network_status_changed.connect(_on_net_status)
	NetworkManager.action_rejected.connect(_on_net_error)
	NetworkManager.lan_room_discovered.connect(_on_lan_room)
	refresh()


func _exit_tree() -> void:
	NetworkManager.stop_lan_scan()


func _build_ui() -> void:
	# Dimmed atmospheric key art + architectural blueprint grid backdrop
	var key_tex := CardDB.get_ui_art("title_keyart")
	if key_tex != null:
		var bg := TextureRect.new()
		bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		bg.texture = key_tex
		bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		bg.modulate = Color(0.14, 0.17, 0.20, 1.0)
		add_child(bg)
	else:
		var bg0 := ColorRect.new()
		bg0.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		bg0.color = ThemePalette.BG_VOID
		add_child(bg0)

	add_child(GraphicChrome.make_blueprint_bg(ThemePalette.SIGNAL_VOLT, true))

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 22)
	margin.add_theme_constant_override("margin_right", 22)
	margin.add_theme_constant_override("margin_top", 14)
	margin.add_theme_constant_override("margin_bottom", 22)
	add_child(margin)

	var root_vb := VBoxContainer.new()
	root_vb.add_theme_constant_override("separation", 10)
	margin.add_child(root_vb)

	# 1. HEADER BAR
	var top_hb := HBoxContainer.new()
	top_hb.add_theme_constant_override("separation", 12)
	top_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	root_vb.add_child(top_hb)

	var back_btn := Button.new()
	back_btn.text = "← HUB"
	back_btn.custom_minimum_size = Vector2(76, 34)
	ThemePalette.apply_button_theme(back_btn, ThemePalette.INDUSTRIAL_WHITE)
	back_btn.pressed.connect(func():
		NoirAudio.play_sfx("click")
		NetworkManager.disconnect_session()
		back_requested.emit()
	)
	top_hb.add_child(back_btn)

	var hdr_box := GraphicChrome.make_index_header("01", "THEATER DISPATCH", "SOLO SKIRMISH & ENET P2P TABLES", ThemePalette.INDUSTRIAL_WHITE, ThemePalette.SIGNAL_ORANGE)
	hdr_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_hb.add_child(hdr_box)

	var proto_chip := PanelContainer.new()
	var pc_sb := StyleBoxFlat.new()
	pc_sb.bg_color = ThemePalette.GRAPHITE_CELL
	pc_sb.border_color = ThemePalette.LINE_CRISP
	pc_sb.set_border_width_all(1)
	pc_sb.border_width_left = 3
	pc_sb.content_margin_left = 8
	pc_sb.content_margin_right = 8
	pc_sb.content_margin_top = 3
	pc_sb.content_margin_bottom = 3
	proto_chip.add_theme_stylebox_override("panel", pc_sb)
	top_hb.add_child(proto_chip)
	var proto_l := Label.new()
	proto_l.text = "PROTO // UDP 4550–4551"
	ThemePalette.style_mono_label(proto_l, 9, ThemePalette.TEXT_MUTED, true)
	proto_chip.add_child(proto_l)

	top_hb.add_child(GraphicChrome.make_signal_barcode("THEATER_DISPATCH_01", ThemePalette.INDUSTRIAL_WHITE * Color(1, 1, 1, 0.75), 58.0, 22.0))
	top_hb.add_child(GraphicChrome.make_data_matrix("JM_LOBBY_01", ThemePalette.INDUSTRIAL_WHITE * Color(1, 1, 1, 0.88), 28.0))

	root_vb.add_child(GraphicChrome.make_ruler_strip(ThemePalette.SIGNAL_ORANGE, 9.0, 0.25, true))

	# 2. CONTIGUOUS 4-COLUMN MISSION MANIFEST BAR
	var cfg_panel := PanelContainer.new()
	var cfg_sb := StyleBoxFlat.new()
	cfg_sb.bg_color = Color(0.032, 0.042, 0.052, 0.94)
	cfg_sb.border_color = ThemePalette.LINE_BRIGHT
	cfg_sb.set_border_width_all(1)
	cfg_sb.border_width_bottom = 2
	cfg_sb.set_content_margin_all(0)
	cfg_panel.add_theme_stylebox_override("panel", cfg_sb)
	root_vb.add_child(cfg_panel)

	var cfg_hb := HBoxContainer.new()
	cfg_hb.add_theme_constant_override("separation", 0)
	cfg_panel.add_child(cfg_hb)

	_player_deck_opt = OptionButton.new()
	_player_deck_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_player_deck_opt.fit_to_longest_item = false
	_player_deck_opt.clip_text = true
	_player_deck_opt.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_player_deck_opt.item_selected.connect(func(_i): _refresh_briefing_widgets())
	_cfg_deck_sub = _add_cfg_cell(cfg_hb, "C/01", "YOUR WARDECK", ThemePalette.SIGNAL_VOLT, _player_deck_opt)
	cfg_hb.add_child(_make_vsep())

	_preset_opt = OptionButton.new()
	_preset_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_preset_opt.fit_to_longest_item = false
	_preset_opt.clip_text = true
	_preset_opt.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	for pid in _preset_ids:
		_preset_opt.add_item(str(MapGenerator.PRESETS[pid]["name"]))
	_preset_opt.select(1)
	_preset_opt.item_selected.connect(func(_i): _refresh_briefing_widgets())
	_cfg_map_sub = _add_cfg_cell(cfg_hb, "C/02", "SECTOR MAP", ThemePalette.SIGNAL_CYAN, _preset_opt)
	cfg_hb.add_child(_make_vsep())

	_clock_opt = OptionButton.new()
	_clock_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_clock_opt.fit_to_longest_item = false
	_clock_opt.clip_text = true
	_clock_opt.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_clock_opt.add_item("30 min / player")
	_clock_opt.add_item("40 min / player")
	_clock_opt.add_item("50 min / player")
	_clock_opt.add_item("90 min / player")
	_clock_opt.select(1)
	_clock_opt.item_selected.connect(func(_i): _refresh_briefing_widgets())
	_cfg_clk_sub = _add_cfg_cell(cfg_hb, "C/03", "CHESS CLOCK", ThemePalette.INDUSTRIAL_WHITE, _clock_opt)
	cfg_hb.add_child(_make_vsep())

	_budget_opt = OptionButton.new()
	_budget_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_budget_opt.fit_to_longest_item = false
	_budget_opt.clip_text = true
	_budget_opt.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_budget_opt.add_item("150 pts")
	_budget_opt.add_item("200 pts (Standard)")
	_budget_opt.add_item("250 pts")
	_budget_opt.select(1)
	_budget_opt.item_selected.connect(func(_i): _refresh_briefing_widgets())
	_cfg_bud_sub = _add_cfg_cell(cfg_hb, "C/04", "DECK BUDGET", ThemePalette.SIGNAL_AMBER, _budget_opt)

	# 3. MAIN SPLIT: LEFT M/01 SOLO SKIRMISH (460px) | RIGHT M/02 P2P DISPATCH (EXPAND)
	var cols := HBoxContainer.new()
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cols.add_theme_constant_override("separation", 14)
	root_vb.add_child(cols)

	# === LEFT: M/01 SOLO SKIRMISH CHAMFERED MODULE ===
	var solo_host := Control.new()
	solo_host.custom_minimum_size = Vector2(464, 0)
	solo_host.size_flags_vertical = Control.SIZE_EXPAND_FILL
	solo_host.clip_contents = true
	cols.add_child(solo_host)

	solo_host.add_child(GraphicChrome.make_chamfer_backdrop(
		Color(0.044, 0.046, 0.050, 0.95),
		ThemePalette.LINE_BRIGHT,
		ThemePalette.SIGNAL_ORANGE,
		18.0,
		ThemePalette.SIGNAL_ORANGE,
		true
	))

	var solo_pad := MarginContainer.new()
	solo_pad.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	solo_pad.add_theme_constant_override("margin_left", 16)
	solo_pad.add_theme_constant_override("margin_right", 16)
	solo_pad.add_theme_constant_override("margin_top", 12)
	solo_pad.add_theme_constant_override("margin_bottom", 16)
	solo_host.add_child(solo_pad)

	var solo_vb := VBoxContainer.new()
	solo_vb.add_theme_constant_override("separation", 9)
	solo_pad.add_child(solo_vb)

	# Module Header
	var shdr_hb := HBoxContainer.new()
	shdr_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	shdr_hb.add_theme_constant_override("separation", 8)
	solo_vb.add_child(shdr_hb)

	var sm_code := PanelContainer.new()
	var sm_sb := StyleBoxFlat.new()
	sm_sb.bg_color = ThemePalette.SIGNAL_ORANGE
	sm_sb.content_margin_left = 6
	sm_sb.content_margin_right = 6
	sm_sb.content_margin_top = 1
	sm_sb.content_margin_bottom = 1
	sm_code.add_theme_stylebox_override("panel", sm_sb)
	shdr_hb.add_child(sm_code)
	var sml := Label.new()
	sml.text = "M/01"
	ThemePalette.style_mono_label(sml, 9, ThemePalette.BG_CARBON, true)
	sm_code.add_child(sml)

	var shdr := Label.new()
	shdr.text = "SOLO SKIRMISH VS. AI"
	shdr.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ThemePalette.style_title_label(shdr, 25, ThemePalette.INDUSTRIAL_WHITE)
	shdr.remove_theme_color_override("font_shadow_color")
	shdr_hb.add_child(shdr)

	shdr_hb.add_child(GraphicChrome.make_emblem("reticle", 18.0, ThemePalette.BG_CARBON, ThemePalette.SIGNAL_ORANGE))

	# LIVE PROCEDURAL HEX-SECTOR BLUEPRINT PREVIEW (XCR1 Patrol Map + Wireframe Elevation feel!)
	var map_frame := PanelContainer.new()
	map_frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	map_frame.custom_minimum_size = Vector2(0, 174)
	var mf_sb := StyleBoxFlat.new()
	mf_sb.bg_color = Color(0.020, 0.028, 0.036, 0.98)
	mf_sb.border_color = ThemePalette.LINE_CRISP
	mf_sb.set_border_width_all(1)
	mf_sb.set_content_margin_all(0)
	map_frame.add_theme_stylebox_override("panel", mf_sb)
	solo_vb.add_child(map_frame)

	_sector_schematic = Control.new()
	_sector_schematic.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_sector_schematic.clip_contents = true
	_sector_schematic.draw.connect(_draw_sector_schematic)
	map_frame.add_child(_sector_schematic)

	# Contiguous 4-Cell Sector Spec Bar directly beneath the schematic!
	var spec_hb := HBoxContainer.new()
	spec_hb.add_theme_constant_override("separation", 4)
	solo_vb.add_child(spec_hb)
	_spec_grid_lbl = _add_mini_spec(spec_hb, "HEX GRID", "13×09", ThemePalette.INDUSTRIAL_WHITE)
	_spec_vp_lbl = _add_mini_spec(spec_hb, "VP TARGET", "14 VP", ThemePalette.SIGNAL_VOLT)
	_spec_rnd_lbl = _add_mini_spec(spec_hb, "MAX ROUNDS", "22 RND", ThemePalette.INDUSTRIAL_WHITE)
	_spec_grv_lbl = _add_mini_spec(spec_hb, "GROVES", "05", ThemePalette.SIGNAL_AMBER)

	# AI Opponent Selector + Engine Selector (Heuristic vs Neural)
	var ai_hdr_hb := HBoxContainer.new()
	ai_hdr_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	solo_vb.add_child(ai_hdr_hb)
	var ai_lbl := Label.new()
	ai_lbl.text = "OPFOR // WARDECK & AI ENGINE"
	ai_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ThemePalette.style_expanded_label(ai_lbl, 8, ThemePalette.INDUSTRIAL_WHITE, true)
	ai_hdr_hb.add_child(ai_lbl)
	var ai_r := Label.new()
	ai_r.text = "SCRIP + CONTRACTS ACTIVE"
	ThemePalette.style_mono_label(ai_r, 8, ThemePalette.TEXT_MUTED)
	ai_hdr_hb.add_child(ai_r)

	var ai_sel_hb := HBoxContainer.new()
	ai_sel_hb.add_theme_constant_override("separation", 6)
	solo_vb.add_child(ai_sel_hb)

	_ai_deck_opt = OptionButton.new()
	_ai_deck_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ai_deck_opt.fit_to_longest_item = false
	_ai_deck_opt.clip_text = true
	_ai_deck_opt.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_ai_deck_opt.item_selected.connect(func(_i): _refresh_briefing_widgets())
	ai_sel_hb.add_child(_ai_deck_opt)

	_ai_engine_opt = OptionButton.new()
	_ai_engine_opt.custom_minimum_size = Vector2(126, 0)
	_ai_engine_opt.fit_to_longest_item = false
	_ai_engine_opt.clip_text = true
	_ai_engine_opt.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_ai_engine_opt.add_item("HEURISTIC AI")
	_ai_engine_opt.add_item("NEURAL AI")
	_ai_engine_opt.select(1 if NetworkManager.use_neural_ai else 0)
	_ai_engine_opt.tooltip_text = "NEURAL AI: retrained distilled neural student (Range 1-6, LOS, Smoke & Majority VP).\nHEURISTIC AI: rule-based SkirmishAI."
	_ai_engine_opt.item_selected.connect(func(idx: int):
		NetworkManager.use_neural_ai = (idx == 1)
		_refresh_briefing_widgets()
	)
	ai_sel_hb.add_child(_ai_engine_opt)

	# Side-by-Side Coalition Force Comparison Strip
	var vs_panel := PanelContainer.new()
	vs_panel.add_theme_stylebox_override("panel", ThemePalette.make_panel_style(Color(0.025, 0.035, 0.044, 0.96), ThemePalette.LINE_CRISP, 1, 0, 8))
	solo_vb.add_child(vs_panel)

	var vs_hb := HBoxContainer.new()
	vs_hb.add_theme_constant_override("separation", 10)
	vs_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	vs_panel.add_child(vs_hb)

	var p_col := VBoxContainer.new()
	p_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p_col.add_theme_constant_override("separation", 3)
	vs_hb.add_child(p_col)
	var p_t := Label.new()
	p_t.text = "YOU // DEPLOYING"
	ThemePalette.style_mono_label(p_t, 7, ThemePalette.SIGNAL_VOLT, true)
	p_col.add_child(p_t)
	_p_fac_lbl = Label.new()
	_p_fac_lbl.clip_text = true
	_p_fac_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	ThemePalette.style_header_label(_p_fac_lbl, 13, ThemePalette.INDUSTRIAL_WHITE)
	p_col.add_child(_p_fac_lbl)
	_p_fac_bars = HBoxContainer.new()
	_p_fac_bars.add_theme_constant_override("separation", 3)
	p_col.add_child(_p_fac_bars)

	var vs_badge := PanelContainer.new()
	var vs_sb := StyleBoxFlat.new()
	vs_sb.bg_color = ThemePalette.SIGNAL_ORANGE
	vs_sb.content_margin_left = 7
	vs_sb.content_margin_right = 7
	vs_sb.content_margin_top = 3
	vs_sb.content_margin_bottom = 3
	vs_badge.add_theme_stylebox_override("panel", vs_sb)
	vs_hb.add_child(vs_badge)
	var vs_l := Label.new()
	vs_l.text = "VS"
	ThemePalette.style_title_label(vs_l, 16, ThemePalette.BG_CARBON)
	vs_l.remove_theme_color_override("font_shadow_color")
	vs_badge.add_child(vs_l)

	var ai_col := VBoxContainer.new()
	ai_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ai_col.add_theme_constant_override("separation", 3)
	vs_hb.add_child(ai_col)
	var a_t := Label.new()
	a_t.text = "OPFOR // HOSTILE"
	a_t.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	ThemePalette.style_mono_label(a_t, 7, ThemePalette.SIGNAL_RED, true)
	ai_col.add_child(a_t)
	_ai_fac_lbl = Label.new()
	_ai_fac_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_ai_fac_lbl.clip_text = true
	_ai_fac_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	ThemePalette.style_header_label(_ai_fac_lbl, 13, ThemePalette.INDUSTRIAL_WHITE)
	ai_col.add_child(_ai_fac_lbl)
	_ai_fac_bars = HBoxContainer.new()
	_ai_fac_bars.alignment = BoxContainer.ALIGNMENT_END
	_ai_fac_bars.add_theme_constant_override("separation", 3)
	ai_col.add_child(_ai_fac_bars)

	# Hero Launch CTA — Pure Signal Orange slab with crisp Jet Carbon ink & dot-matrix chevrons!
	var solo_go := Button.new()
	solo_go.text = ""
	solo_go.custom_minimum_size = Vector2(0, 50)
	ThemePalette.apply_solid_cta_button(solo_go, ThemePalette.SIGNAL_ORANGE)
	solo_go.pressed.connect(_on_launch_solo)
	solo_vb.add_child(solo_go)

	var sg_hb := HBoxContainer.new()
	sg_hb.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	sg_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	sg_hb.add_theme_constant_override("separation", 10)
	sg_hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	solo_go.add_child(sg_hb)
	sg_hb.add_child(GraphicChrome.make_dot_chevrons(2, ThemePalette.BG_CARBON, 13.0, 1))
	var sg_l := Label.new()
	sg_l.text = "01 // LAUNCH SOLO SKIRMISH"
	sg_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ThemePalette.style_title_label(sg_l, 21, ThemePalette.BG_CARBON)
	sg_l.remove_theme_color_override("font_shadow_color")
	sg_hb.add_child(sg_l)
	sg_hb.add_child(GraphicChrome.make_dot_chevrons(2, ThemePalette.BG_CARBON, 13.0, 1))

	# === RIGHT: M/02 P2P MULTIPLAYER DISPATCH CHAMFERED MODULE ===
	var p2p_host := Control.new()
	p2p_host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p2p_host.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cols.add_child(p2p_host)

	p2p_host.add_child(GraphicChrome.make_chamfer_backdrop(
		Color(0.044, 0.048, 0.052, 0.95),
		ThemePalette.LINE_BRIGHT,
		ThemePalette.INDUSTRIAL_WHITE,
		18.0,
		ThemePalette.INDUSTRIAL_WHITE,
		true
	))

	var p2p_pad := MarginContainer.new()
	p2p_pad.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	p2p_pad.add_theme_constant_override("margin_left", 16)
	p2p_pad.add_theme_constant_override("margin_right", 16)
	p2p_pad.add_theme_constant_override("margin_top", 12)
	p2p_pad.add_theme_constant_override("margin_bottom", 16)
	p2p_host.add_child(p2p_pad)

	var p2p_vb := VBoxContainer.new()
	p2p_vb.add_theme_constant_override("separation", 9)
	p2p_pad.add_child(p2p_vb)

	var phdr_hb := HBoxContainer.new()
	phdr_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	phdr_hb.add_theme_constant_override("separation", 8)
	p2p_vb.add_child(phdr_hb)

	var pm_code := PanelContainer.new()
	var pm_sb := StyleBoxFlat.new()
	pm_sb.bg_color = ThemePalette.INDUSTRIAL_WHITE
	pm_sb.content_margin_left = 6
	pm_sb.content_margin_right = 6
	pm_sb.content_margin_top = 1
	pm_sb.content_margin_bottom = 1
	pm_code.add_theme_stylebox_override("panel", pm_sb)
	phdr_hb.add_child(pm_code)
	var pml := Label.new()
	pml.text = "M/02"
	ThemePalette.style_mono_label(pml, 9, ThemePalette.BG_CARBON, true)
	pm_code.add_child(pml)

	var phdr := Label.new()
	phdr.text = "P2P MULTIPLAYER TABLE"
	ThemePalette.style_title_label(phdr, 25, ThemePalette.INDUSTRIAL_WHITE)
	phdr.remove_theme_color_override("font_shadow_color")
	phdr_hb.add_child(phdr)

	var psub := Label.new()
	psub.text = "// LAN · DIRECT IP · TAILSCALE"
	psub.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ThemePalette.style_mono_label(psub, 9, ThemePalette.TEXT_MUTED, true)
	phdr_hb.add_child(psub)

	phdr_hb.add_child(GraphicChrome.make_emblem("cube", 20.0, ThemePalette.BG_CARBON, ThemePalette.INDUSTRIAL_WHITE))

	# Structured Connection Matrix (Host Row + Join Row)
	var conn_box := PanelContainer.new()
	conn_box.add_theme_stylebox_override("panel", ThemePalette.make_panel_style(Color(0.030, 0.033, 0.038, 0.96), ThemePalette.LINE_CRISP, 1, 0, 9))
	p2p_vb.add_child(conn_box)

	var conn_vb := VBoxContainer.new()
	conn_vb.add_theme_constant_override("separation", 7)
	conn_box.add_child(conn_vb)

	var host_hb := HBoxContainer.new()
	host_hb.add_theme_constant_override("separation", 6)
	host_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	conn_vb.add_child(host_hb)

	var h_tag := _make_key_tag("HOST", ThemePalette.INDUSTRIAL_WHITE)
	host_hb.add_child(h_tag)

	_room_name_edit = LineEdit.new()
	_room_name_edit.text = "Blue Note Table #01"
	_room_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	host_hb.add_child(_room_name_edit)

	_all_access_chk = CheckBox.new()
	_all_access_chk.text = "All-Access"
	host_hb.add_child(_all_access_chk)

	var host_btn := Button.new()
	host_btn.text = "HOST TABLE"
	host_btn.custom_minimum_size = Vector2(112, 32)
	ThemePalette.apply_solid_cta_button(host_btn, ThemePalette.INDUSTRIAL_WHITE)
	host_btn.pressed.connect(_on_host_pressed)
	host_hb.add_child(host_btn)

	var join_hb := HBoxContainer.new()
	join_hb.add_theme_constant_override("separation", 6)
	join_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	conn_vb.add_child(join_hb)

	var j_tag := _make_key_tag("JOIN", ThemePalette.TEXT_MUTED)
	join_hb.add_child(j_tag)

	_ip_edit = LineEdit.new()
	_ip_edit.text = "127.0.0.1"
	_ip_edit.placeholder_text = "Host IP (LAN or Tailscale)"
	_ip_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	join_hb.add_child(_ip_edit)

	_port_edit = LineEdit.new()
	_port_edit.text = str(NetworkManager.DEFAULT_PORT)
	_port_edit.custom_minimum_size = Vector2(74, 0)
	join_hb.add_child(_port_edit)

	var join_btn := Button.new()
	join_btn.text = "JOIN TABLE"
	join_btn.custom_minimum_size = Vector2(112, 32)
	ThemePalette.apply_button_theme(join_btn, ThemePalette.INDUSTRIAL_WHITE)
	join_btn.pressed.connect(_on_join_pressed)
	join_hb.add_child(join_btn)

	# Bracketed Telemetry Status Bar (Urban Robotics Initiative Log Strip)
	var stat_bar := PanelContainer.new()
	var st_sb := StyleBoxFlat.new()
	st_sb.bg_color = Color(0.028, 0.031, 0.035, 0.98)
	st_sb.border_color = ThemePalette.LINE_CRISP
	st_sb.set_border_width_all(1)
	st_sb.border_width_left = 3
	st_sb.content_margin_left = 8
	st_sb.content_margin_right = 8
	st_sb.content_margin_top = 5
	st_sb.content_margin_bottom = 5
	stat_bar.add_theme_stylebox_override("panel", st_sb)
	p2p_vb.add_child(stat_bar)

	var stat_hb := HBoxContainer.new()
	stat_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	stat_hb.add_theme_constant_override("separation", 8)
	stat_bar.add_child(stat_hb)

	_status_lbl = Label.new()
	_status_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status_lbl.clip_text = true
	_status_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	if OS.has_feature("web"):
		host_btn.disabled = true
		join_btn.disabled = true
		_status_lbl.text = "[ WASM ] SOLO SKIRMISH ACTIVE ON LEFT // ENET UDP P2P AVAILABLE IN DESKTOP BUILDS"
		ThemePalette.style_mono_label(_status_lbl, 9, ThemePalette.SIGNAL_VOLT, true)
	else:
		_status_lbl.text = "[ LINK // IDLE ] HOST A TABLE, DIAL A DIRECT IP, OR SELECT A LAN DISPATCH BELOW"
		ThemePalette.style_mono_label(_status_lbl, 9, ThemePalette.INDUSTRIAL_WHITE, true)
	stat_hb.add_child(_status_lbl)

	# 2-SEAT ROUTING GATE BOARDING PASS GRID (Synthetic Logistics Ref 5 motif!)
	_seat_cards_hb = HBoxContainer.new()
	_seat_cards_hb.add_theme_constant_override("separation", 8)
	p2p_vb.add_child(_seat_cards_hb)

	# Ready / Disconnect Command Strip
	var ready_hb := HBoxContainer.new()
	ready_hb.add_theme_constant_override("separation", 8)
	p2p_vb.add_child(ready_hb)

	_ready_btn = Button.new()
	_ready_btn.text = "LOCK WARDECK & READY  ▶"
	_ready_btn.disabled = true
	_ready_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ready_btn.custom_minimum_size = Vector2(0, 40)
	ThemePalette.apply_solid_cta_button(_ready_btn, ThemePalette.SIGNAL_ORANGE)
	_ready_btn.add_theme_font_size_override("font_size", 16)
	_ready_btn.pressed.connect(_on_ready_pressed)
	ready_hb.add_child(_ready_btn)

	_leave_btn = Button.new()
	_leave_btn.text = "DISCONNECT"
	_leave_btn.disabled = true
	_leave_btn.custom_minimum_size = Vector2(124, 40)
	ThemePalette.apply_button_theme(_leave_btn, ThemePalette.SIGNAL_RED)
	_leave_btn.pressed.connect(func():
		NetworkManager.disconnect_session()
		_update_lobby_ui()
		_status_lbl.text = "[ LINK // CLOSED ] DISCONNECTED FROM P2P SESSION."
	)
	ready_hb.add_child(_leave_btn)

	# Structured LAN Sector Scanner Matrix (Fills lower half cleanly with real table chrome!)
	p2p_vb.add_child(GraphicChrome.make_hatch_divider(ThemePalette.INDUSTRIAL_WHITE, 5.0))

	var lan_hdr_hb := HBoxContainer.new()
	lan_hdr_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	lan_hdr_hb.add_theme_constant_override("separation", 8)
	p2p_vb.add_child(lan_hdr_hb)
	var lan_dot := ColorRect.new()
	lan_dot.custom_minimum_size = Vector2(6, 6)
	lan_dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	lan_dot.color = ThemePalette.SIGNAL_VOLT
	lan_hdr_hb.add_child(lan_dot)
	var lan_t := Label.new()
	lan_t.text = "LAN DISPATCH SCANNER  //  UDP 4551"
	lan_t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ThemePalette.style_expanded_label(lan_t, 8, ThemePalette.INDUSTRIAL_WHITE, true)
	lan_hdr_hb.add_child(lan_t)
	var lan_sig := Label.new()
	lan_sig.text = "AUTO-SWEEP ACTIVE"
	ThemePalette.style_mono_label(lan_sig, 8, ThemePalette.TEXT_MUTED)
	lan_hdr_hb.add_child(lan_sig)

	var lan_frame := PanelContainer.new()
	lan_frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	lan_frame.add_theme_stylebox_override("panel", ThemePalette.make_panel_style(Color(0.018, 0.026, 0.034, 0.96), ThemePalette.LINE_CRISP, 1, 0, 8))
	p2p_vb.add_child(lan_frame)

	var lan_in_vb := VBoxContainer.new()
	lan_in_vb.add_theme_constant_override("separation", 6)
	lan_frame.add_child(lan_in_vb)

	# Column Header Bar
	var col_hdr := HBoxContainer.new()
	col_hdr.add_theme_constant_override("separation", 8)
	lan_in_vb.add_child(col_hdr)
	for pair in [["TABLE ID", 2.0], ["ENDPOINT", 1.4], ["SECTOR", 1.0], ["SEATS", 0.6]]:
		var cl := Label.new()
		cl.text = str(pair[0])
		cl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cl.size_flags_stretch_ratio = float(pair[1])
		ThemePalette.style_mono_label(cl, 8, ThemePalette.TEXT_FAINT, true)
		col_hdr.add_child(cl)

	var hrule := ColorRect.new()
	hrule.custom_minimum_size = Vector2(0, 1)
	hrule.color = ThemePalette.LINE_FAINT
	lan_in_vb.add_child(hrule)

	var lan_scroll := ScrollContainer.new()
	lan_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	lan_in_vb.add_child(lan_scroll)
	_lan_rooms_box = VBoxContainer.new()
	_lan_rooms_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lan_rooms_box.add_theme_constant_override("separation", 5)
	lan_scroll.add_child(_lan_rooms_box)

	_lan_empty_lbl = Label.new()
	_lan_empty_lbl.text = "[ 00 TABLES DETECTED ]  LISTENING ON LOCAL SUBNET UDP:4551 — CLICK HOST TABLE ABOVE TO BROADCAST"
	_lan_empty_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ThemePalette.style_mono_label(_lan_empty_lbl, 9, ThemePalette.TEXT_MUTED)
	_lan_rooms_box.add_child(_lan_empty_lbl)

	var chrome := GraphicChrome.new()
	chrome.accent_color = ThemePalette.SIGNAL_VOLT
	chrome.secondary_accent = ThemePalette.SIGNAL_ORANGE
	chrome.show_bottom_ruler = true
	chrome.sector_code = "DISPATCH // ENET P2P · VESPERA-IV"
	add_child(chrome)


func _make_vsep() -> ColorRect:
	var s := ColorRect.new()
	s.custom_minimum_size = Vector2(1, 0)
	s.size_flags_vertical = Control.SIZE_EXPAND_FILL
	s.color = ThemePalette.LINE_CRISP
	return s


func _add_cfg_cell(parent: HBoxContainer, code: String, title: String, accent: Color, opt: OptionButton) -> Label:
	var m := MarginContainer.new()
	m.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	m.add_theme_constant_override("margin_left", 10)
	m.add_theme_constant_override("margin_right", 10)
	m.add_theme_constant_override("margin_top", 7)
	m.add_theme_constant_override("margin_bottom", 7)
	parent.add_child(m)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 4)
	m.add_child(vb)

	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 6)
	vb.add_child(hdr)
	var cl := Label.new()
	cl.text = code
	ThemePalette.style_mono_label(cl, 8, accent, true)
	hdr.add_child(cl)
	var tl := Label.new()
	tl.text = title
	tl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ThemePalette.style_expanded_label(tl, 8, ThemePalette.INDUSTRIAL_WHITE)
	hdr.add_child(tl)
	var sub := Label.new()
	sub.text = "--"
	ThemePalette.style_mono_label(sub, 8, ThemePalette.TEXT_MUTED)
	hdr.add_child(sub)

	vb.add_child(opt)
	return sub


func _add_mini_spec(parent: HBoxContainer, tag: String, val: String, col: Color) -> Label:
	var p := PanelContainer.new()
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.025, 0.034, 0.044, 0.96)
	sb.border_color = ThemePalette.LINE_CRISP
	sb.set_border_width_all(1)
	sb.border_width_top = 2
	sb.content_margin_left = 7
	sb.content_margin_right = 7
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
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
	ThemePalette.style_title_label(vl, 17, col)
	vl.remove_theme_color_override("font_shadow_color")
	vb.add_child(vl)
	return vl


func _make_key_tag(txt: String, col: Color) -> PanelContainer:
	var p := PanelContainer.new()
	p.custom_minimum_size = Vector2(54, 30)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.045, 0.06, 0.072, 0.96)
	sb.border_color = col * Color(1, 1, 1, 0.65)
	sb.set_border_width_all(1)
	sb.border_width_left = 3
	sb.content_margin_left = 6
	sb.content_margin_right = 6
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	p.add_theme_stylebox_override("panel", sb)
	var l := Label.new()
	l.text = txt
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	ThemePalette.style_mono_label(l, 8, col, true)
	p.add_child(l)
	return p


func _draw_sector_schematic() -> void:
	var c := _sector_schematic
	var w := c.size.x
	var h := c.size.y
	if w < 60.0 or h < 60.0:
		return

	var pid := _preset_ids[clampi(_preset_opt.selected, 0, _preset_ids.size() - 1)]
	var preset: Dictionary = MapGenerator.PRESETS[pid]
	var cols: int = int(preset["width"])
	var rows: int = int(preset["height"])
	var groves: int = int(preset["groves"])

	# Subtle coordinate backdrop grid + diagonal scan lines
	var step := 22.0
	var gx := step
	while gx < w:
		c.draw_line(Vector2(gx, 0), Vector2(gx, h), Color(1, 1, 1, 0.03), 1.0)
		gx += step
	var gy := step
	while gy < h:
		c.draw_line(Vector2(0, gy), Vector2(w, gy), Color(1, 1, 1, 0.03), 1.0)
		gy += step

	# Procedural crisp miniature hex lattice scaled cleanly inside the schematic viewport
	var pad_x := 28.0
	var pad_y := 26.0
	var r_x := (w - pad_x * 2.0) / (HexMath.SQRT3 * (float(cols) + 0.5))
	var r_y := (h - pad_y * 2.0) / (1.5 * float(rows) + 0.5)
	var rad := minf(r_x, r_y)
	var grid_w := HexMath.SQRT3 * rad * (float(cols - 1) + 0.5)
	var grid_h := rad * 1.5 * float(rows - 1)
	var ox := (w - grid_w) * 0.5
	var oy := (h - grid_h) * 0.5 + 4.0

	var p0_hq := Vector2i(1, rows / 2)
	var p1_hq := Vector2i(cols - 2, rows / 2)
	var grove_coords: Array[Vector2i] = []
	var mid_x := cols / 2
	var mid_y := rows / 2
	grove_coords.append(Vector2i(mid_x, mid_y))
	if groves >= 5:
		var ny := maxi(1, mid_y - 2)
		var sy := mini(rows - 2, mid_y + 2)
		grove_coords.append(Vector2i(mid_x - 1, ny))
		grove_coords.append(Vector2i(mid_x + 1, ny))
		grove_coords.append(Vector2i(mid_x - 1, sy))
		grove_coords.append(Vector2i(mid_x + 1, sy))
	elif groves >= 3:
		grove_coords.append(Vector2i(mid_x, 1))
		grove_coords.append(Vector2i(mid_x, rows - 2))

	var hex_center := func(hx: int, hy: int) -> Vector2:
		return Vector2(ox + HexMath.SQRT3 * rad * (float(hx) + (0.5 if (hy % 2 == 1) else 0.0)), oy + rad * 1.5 * float(hy))

	for hy in range(rows):
		for hx in range(cols):
			var ctr: Vector2 = hex_center.call(hx, hy)
			var pts := PackedVector2Array()
			for i in range(7):
				var ang := deg_to_rad(60.0 * float(i % 6) - 30.0)
				pts.append(ctr + Vector2(cos(ang), sin(ang)) * (rad * 0.92))
			var pos := Vector2i(hx, hy)
			if pos == p0_hq:
				c.draw_colored_polygon(pts.slice(0, 6), ThemePalette.SIGNAL_VOLT * Color(1, 1, 1, 0.28))
				c.draw_polyline(pts, ThemePalette.SIGNAL_VOLT, 1.8)
			elif pos == p1_hq:
				c.draw_colored_polygon(pts.slice(0, 6), ThemePalette.SIGNAL_RED * Color(1, 1, 1, 0.28))
				c.draw_polyline(pts, ThemePalette.SIGNAL_RED, 1.8)
			elif grove_coords.has(pos):
				c.draw_colored_polygon(pts.slice(0, 6), ThemePalette.SIGNAL_AMBER * Color(1, 1, 1, 0.18))
				c.draw_polyline(pts, ThemePalette.SIGNAL_AMBER * Color(1, 1, 1, 0.82), 1.4)
			else:
				var fill_a := 0.055 if ((hx + hy) % 3 == 0) else 0.022
				c.draw_colored_polygon(pts.slice(0, 6), Color(0.75, 0.78, 0.80, fill_a))
				c.draw_polyline(pts, Color(0.40, 0.44, 0.47, 0.34), 0.9)

	# XCR1-style Tactical Advance Vector Line connecting HQs through center Grove!
	var c0: Vector2 = hex_center.call(p0_hq.x, p0_hq.y)
	var c1: Vector2 = hex_center.call(p1_hq.x, p1_hq.y)
	var cm: Vector2 = hex_center.call(mid_x, rows / 2)
	c.draw_line(c0, cm, ThemePalette.SIGNAL_VOLT * Color(1, 1, 1, 0.65), 1.4)
	c.draw_line(cm, c1, ThemePalette.SIGNAL_RED * Color(1, 1, 1, 0.65), 1.4)
	c.draw_circle(c0, 3.0, ThemePalette.SIGNAL_VOLT)
	c.draw_circle(c1, 3.0, ThemePalette.SIGNAL_RED)

	# Crisp corner crosshairs & HUD stamp overlays
	var fm: Font = ThemePalette.font_mono_bold if ThemePalette.font_mono_bold != null else ThemeDB.fallback_font
	c.draw_rect(Rect2(8, 7, 46, 13), ThemePalette.SIGNAL_VOLT, true)
	c.draw_string(fm, Vector2(8, 17), "● RECON", HORIZONTAL_ALIGNMENT_CENTER, 46, 7, ThemePalette.BG_CARBON)
	c.draw_string(fm, Vector2(60, 17), "SECTOR SCHEMATIC // %s" % pid.to_upper(), HORIZONTAL_ALIGNMENT_LEFT, int(w - 110), 8, ThemePalette.TEXT_MUTED)
	c.draw_string(fm, Vector2(w - 96, h - 7), "HQ1 ◀─▶ HQ2", HORIZONTAL_ALIGNMENT_RIGHT, 88, 8, ThemePalette.TEXT_MUTED)
	c.draw_string(fm, Vector2(8, h - 7), "GROVES: %02d  ·  ENCLAVES: %02d" % [groves, int(preset["enclaves"])], HORIZONTAL_ALIGNMENT_LEFT, 240, 8, ThemePalette.INDUSTRIAL_WHITE)


func _refresh_briefing_widgets() -> void:
	if _preset_opt == null or _preset_opt.item_count == 0:
		return
	var pid := _preset_ids[clampi(_preset_opt.selected, 0, _preset_ids.size() - 1)]
	var preset: Dictionary = MapGenerator.PRESETS[pid]
	_spec_grid_lbl.text = "%02d×%02d" % [int(preset["width"]), int(preset["height"])]
	_spec_vp_lbl.text = "%02d VP" % int(preset["vp_target"])
	_spec_rnd_lbl.text = "%02d RND" % int(preset["max_rounds"])
	_spec_grv_lbl.text = "%02d" % int(preset["groves"])

	_cfg_map_sub.text = "%dx%d · %dVP" % [int(preset["width"]), int(preset["height"]), int(preset["vp_target"])]
	var clk_m := _clock_vals[clampi(_clock_opt.selected, 0, _clock_vals.size() - 1)] / 60
	_cfg_clk_sub.text = "%02d:00 / SIDE" % clk_m
	var bud := _budget_vals[clampi(_budget_opt.selected, 0, _budget_vals.size() - 1)]
	_cfg_bud_sub.text = "%03d PTS CAP" % bud

	var pdeck := _selected_player_deck()
	var pfacs: Array = pdeck.get("factions", [])
	var pval := WardeckValidator.validate(pdeck, CardDB, bud)
	_cfg_deck_sub.text = "%03d/%03dP · %s" % [int(pval["stats"]["points"]), bud, "MONO" if pfacs.size() == 1 else ("%d-FAC" % pfacs.size())]
	_p_fac_lbl.text = str(pdeck.get("name", "WARDECK")).to_upper()
	_populate_faction_bars(_p_fac_bars, pfacs)

	if not CardDB.starter_decks.is_empty():
		var aideck: Dictionary = CardDB.starter_decks[clampi(_ai_deck_opt.selected, 0, CardDB.starter_decks.size() - 1)]
		_ai_fac_lbl.text = str(aideck.get("name", "OPFOR")).to_upper()
		_populate_faction_bars(_ai_fac_bars, aideck.get("factions", []))

	if _sector_schematic != null:
		_sector_schematic.queue_redraw()


func _populate_faction_bars(box: HBoxContainer, facs: Array) -> void:
	for ch in box.get_children():
		ch.queue_free()
	for fid in facs:
		var chip := PanelContainer.new()
		var sb := StyleBoxFlat.new()
		var fcol := ThemePalette.faction_color(str(fid))
		sb.bg_color = fcol * Color(1, 1, 1, 0.20)
		sb.border_color = fcol
		sb.set_border_width_all(1)
		sb.border_width_left = 3
		sb.content_margin_left = 5
		sb.content_margin_right = 5
		sb.content_margin_top = 1
		sb.content_margin_bottom = 1
		chip.add_theme_stylebox_override("panel", sb)
		var l := Label.new()
		l.text = str(fid).substr(0, 3).to_upper()
		ThemePalette.style_mono_label(l, 7, fcol.lightened(0.18), true)
		chip.add_child(l)
		box.add_child(chip)


func refresh() -> void:
	ProfileStore.ensure_loaded()
	CardDB.ensure_loaded()
	_player_deck_opt.clear()
	var active_id := str(ProfileStore.data.get("active_deck_id", ""))
	var sel_idx := 0
	for i in range(ProfileStore.data["decks"].size()):
		var d: Dictionary = ProfileStore.data["decks"][i]
		var facs: Array = d.get("factions", [])
		_player_deck_opt.add_item("%s [%s]" % [str(d["name"]), "+".join(facs).to_upper()])
		if str(d["id"]) == active_id:
			sel_idx = i
	if _player_deck_opt.item_count > 0:
		_player_deck_opt.select(sel_idx)

	_ai_deck_opt.clear()
	for sd in CardDB.starter_decks:
		var facs: Array = sd.get("factions", [])
		_ai_deck_opt.add_item("%s [%s]" % [str(sd["name"]), "+".join(facs).to_upper()])
	if _ai_deck_opt.item_count > 2:
		_ai_deck_opt.select(2)

	if _ai_engine_opt != null:
		_ai_engine_opt.select(1 if NetworkManager.use_neural_ai else 0)
	NetworkManager.start_lan_scan()
	_refresh_briefing_widgets()
	_update_lobby_ui()


func _selected_player_deck() -> Dictionary:
	var idx := _player_deck_opt.selected
	if idx >= 0 and idx < ProfileStore.data["decks"].size():
		return ProfileStore.decorate_deck_with_foils(ProfileStore.data["decks"][idx])
	return ProfileStore.decorate_deck_with_foils(ProfileStore.get_active_deck())


func _on_launch_solo() -> void:
	NoirAudio.play_sfx("deploy")
	var pdeck := _selected_player_deck()
	var aideck: Dictionary = CardDB.starter_decks[maxi(0, _ai_deck_opt.selected)].duplicate(true)
	var cfg := {
		"map_preset": _preset_ids[_preset_opt.selected],
		"deck_budget": _budget_vals[_budget_opt.selected],
		"clock_seconds": _clock_vals[_clock_opt.selected],
		"use_neural_ai": (_ai_engine_opt != null and _ai_engine_opt.selected == 1),
	}
	var res := NetworkManager.start_solo_match(pdeck, aideck, cfg)
	if not res["ok"]:
		NoirAudio.play_sfx("error")
		_status_lbl.text = "[ ERROR ] " + str(res.get("error", "Cannot start match.")).to_upper()


func _on_host_pressed() -> void:
	NoirAudio.play_sfx("click")
	var port := int(_port_edit.text) if int(_port_edit.text) > 0 else NetworkManager.DEFAULT_PORT
	var res := NetworkManager.host_lobby(
		_room_name_edit.text.strip_edges(),
		_preset_ids[_preset_opt.selected],
		_budget_vals[_budget_opt.selected],
		_clock_vals[_clock_opt.selected],
		_all_access_chk.button_pressed,
		port
	)
	if not res["ok"]:
		NoirAudio.play_sfx("error")
		_status_lbl.text = "[ HOST ERROR ] " + str(res.get("error", "")).to_upper()
	_update_lobby_ui()


func _on_join_pressed() -> void:
	NoirAudio.play_sfx("click")
	var port := int(_port_edit.text) if int(_port_edit.text) > 0 else NetworkManager.DEFAULT_PORT
	var res := NetworkManager.join_lobby(_ip_edit.text.strip_edges(), port)
	if not res["ok"]:
		NoirAudio.play_sfx("error")
		_status_lbl.text = "[ JOIN ERROR ] " + str(res.get("error", "")).to_upper()
	_update_lobby_ui()


func _on_ready_pressed() -> void:
	NoirAudio.play_sfx("deploy")
	NetworkManager.submit_lobby_ready(_selected_player_deck(), str(ProfileStore.data.get("commander_name", "Commander")))


func _on_lobby_updated(_l: Dictionary) -> void:
	_update_lobby_ui()


func _on_net_status(txt: String) -> void:
	_status_lbl.text = "[ LINK // STATUS ] " + txt.to_upper()
	_update_lobby_ui()


func _on_net_error(msg: String) -> void:
	NoirAudio.play_sfx("error")
	_status_lbl.text = "[ REJECTED ] " + msg.to_upper()


func _on_lan_room(room: Dictionary) -> void:
	var ip := str(room.get("ip", ""))
	if ip == "":
		return
	_discovered_rooms[ip] = room
	for ch in _lan_rooms_box.get_children():
		ch.queue_free()
	for rip in _discovered_rooms.keys():
		var r: Dictionary = _discovered_rooms[rip]
		var btn := Button.new()
		btn.text = ""
		btn.custom_minimum_size = Vector2(0, 34)
		ThemePalette.apply_button_theme(btn, ThemePalette.SIGNAL_CYAN)
		var pad := MarginContainer.new()
		pad.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		pad.add_theme_constant_override("margin_left", 10)
		pad.add_theme_constant_override("margin_right", 10)
		pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
		btn.add_child(pad)
		var rhb := HBoxContainer.new()
		rhb.alignment = BoxContainer.ALIGNMENT_CENTER
		rhb.add_theme_constant_override("separation", 8)
		rhb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pad.add_child(rhb)
		for pair in [
			[str(r.get("room_name", "Table")).to_upper(), 2.0, ThemePalette.INDUSTRIAL_WHITE],
			["%s:%d" % [rip, int(r.get("port", 4550))], 1.4, ThemePalette.SIGNAL_CYAN],
			[str(r.get("map_preset", "standard")).to_upper(), 1.0, ThemePalette.TEXT_MUTED],
			["%d/2" % int(r.get("players", 1)), 0.6, ThemePalette.SIGNAL_VOLT],
		]:
			var l := Label.new()
			l.text = str(pair[0])
			l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			l.size_flags_stretch_ratio = float(pair[1])
			l.mouse_filter = Control.MOUSE_FILTER_IGNORE
			ThemePalette.style_mono_label(l, 9, pair[2], true)
			rhb.add_child(l)
		btn.pressed.connect(func():
			_ip_edit.text = rip
			_port_edit.text = str(int(r.get("port", 4550)))
			_on_join_pressed()
		)
		_lan_rooms_box.add_child(btn)


func _update_lobby_ui() -> void:
	var in_p2p := NetworkManager.mode == NetworkManager.Mode.HOST or NetworkManager.mode == NetworkManager.Mode.CLIENT
	_ready_btn.disabled = not in_p2p
	_leave_btn.disabled = not in_p2p

	for ch in _seat_cards_hb.get_children():
		ch.queue_free()

	var slot_data: Array = [{}, {}]
	if in_p2p:
		var l: Dictionary = NetworkManager.lobby
		for pid in l.get("players", {}).keys():
			var pl: Dictionary = l["players"][pid]
			var sidx := clampi(int(pl.get("slot", 0)), 0, 1)
			slot_data[sidx] = pl

	for s in range(2):
		var pl: Dictionary = slot_data[s]
		var occupied := not pl.is_empty()
		var is_ready := bool(pl.get("ready", false))
		var seat_accent := ThemePalette.SIGNAL_VOLT if is_ready else (ThemePalette.SIGNAL_CYAN if occupied else ThemePalette.LINE_CRISP)

		var card := PanelContainer.new()
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var csb := StyleBoxFlat.new()
		csb.bg_color = Color(0.028, 0.040, 0.050, 0.96) if occupied else Color(0.022, 0.030, 0.038, 0.88)
		csb.border_color = seat_accent
		csb.set_border_width_all(1)
		csb.border_width_top = 3
		csb.set_content_margin_all(10)
		card.add_theme_stylebox_override("panel", csb)
		_seat_cards_hb.add_child(card)

		var cvb := VBoxContainer.new()
		cvb.add_theme_constant_override("separation", 5)
		card.add_child(cvb)

		var top_r := HBoxContainer.new()
		top_r.alignment = BoxContainer.ALIGNMENT_CENTER
		cvb.add_child(top_r)

		var gate_l := Label.new()
		gate_l.text = "SEAT 0%d // %s" % [s + 1, "HOST" if s == 0 else "CHALLENGER"]
		gate_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ThemePalette.style_mono_label(gate_l, 8, ThemePalette.TEXT_MUTED, true)
		top_r.add_child(gate_l)

		var st_p := PanelContainer.new()
		var spsb := StyleBoxFlat.new()
		spsb.bg_color = ThemePalette.SIGNAL_VOLT if is_ready else (ThemePalette.SIGNAL_AMBER if occupied else Color(0.06, 0.08, 0.10, 0.9))
		spsb.content_margin_left = 6
		spsb.content_margin_right = 6
		spsb.content_margin_top = 1
		spsb.content_margin_bottom = 1
		st_p.add_theme_stylebox_override("panel", spsb)
		top_r.add_child(st_p)
		var stl := Label.new()
		stl.text = "VALID" if is_ready else ("PREPARING" if occupied else "OPEN")
		ThemePalette.style_mono_label(stl, 7, ThemePalette.BG_CARBON if (is_ready or occupied) else ThemePalette.TEXT_FAINT, true)
		st_p.add_child(stl)

		var nm_l := Label.new()
		nm_l.text = str(pl.get("name", "AWAITING COMMANDER")).to_upper() if occupied else "STANDBY // UNLINKED"
		nm_l.clip_text = true
		nm_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		ThemePalette.style_header_label(nm_l, 16, ThemePalette.INDUSTRIAL_WHITE if occupied else ThemePalette.TEXT_FAINT)
		cvb.add_child(nm_l)

		var facs: Array = pl.get("factions", [])
		var sub_l := Label.new()
		if occupied and str(pl.get("deck_name", "")) != "":
			sub_l.text = "%s  [%s]" % [str(pl["deck_name"]).to_upper(), "+".join(facs).to_upper()]
		else:
			sub_l.text = "ROUTING GATE B%02d · PORT %s" % [11 + s, _port_edit.text]
		sub_l.clip_text = true
		sub_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		ThemePalette.style_mono_label(sub_l, 8, ThemePalette.SIGNAL_CYAN if occupied else ThemePalette.TEXT_FAINT)
		cvb.add_child(sub_l)
