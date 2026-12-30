class_name LobbyView
extends Control

## Solo and P2P match setup. Once connected, table settings come from the host.

signal back_requested()

const Personality = DistilledNeuralAI.Personality
const PERSONALITY_HINTS := {
	Personality.STRATEGIST: "Contests groves and looks for openings to strike your HQ.",
	Personality.WARDEN: "Keeps troops at HQ when your forces close in.",
	Personality.BLITZ: "Deploys forward and pushes for an early attack on your HQ.",
	Personality.RANDOM: "Picks one style for the match. Find out which in the debrief.",
}

var _player_deck_opt: OptionButton
var _ai_deck_opt: OptionButton
var _ai_engine_opt: OptionButton
var _personality_box: VBoxContainer
var _personality_buttons: Dictionary[int, Button] = {}
var _personality_hint: Label
var _preset_opt: OptionButton
var _clock_opt: OptionButton
var _budget_opt: OptionButton
var _all_access_chk: CheckBox
var _room_name_edit: LineEdit
var _ip_edit: LineEdit
var _port_edit: LineEdit
var _status_lbl: Label
var _solo_status: Label
var _solo_go: Button
var _host_btn: Button
var _join_btn: Button
var _seat_cards_hb: HBoxContainer
var _lan_rooms_box: VBoxContainer
var _lan_empty_lbl: Label
var _lan_sig: Label
var _scan_timer: Timer
var _ready_btn: Button
var _ready_pending := false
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
var _tab_solo_btn: Button
var _tab_p2p_btn: Button
var _solo_host: Control
var _p2p_host: Control

var _preset_ids: Array[String] = ["blitz", "standard", "campaign"]
var _clock_vals: Array[int] = [1800, 2400, 3000, 5400]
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
	ThemePalette.apply_button_theme(back_btn, ThemePalette.BONE_WHITE)
	back_btn.pressed.connect(func():
		NoirAudio.play_sfx("click")
		NetworkManager.disconnect_session()
		back_requested.emit()
	)
	top_hb.add_child(back_btn)

	var hdr_box := GraphicChrome.make_index_header("01", "THEATER DISPATCH", "WARDECK & SECTOR", ThemePalette.BONE_WHITE, ThemePalette.SIGNAL_VOLT)
	hdr_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_hb.add_child(hdr_box)

	top_hb.add_child(GraphicChrome.make_signal_barcode("THEATER_DISPATCH_01", ThemePalette.BONE_WHITE * Color(1, 1, 1, 0.28), 52.0, 20.0))

	# Clean 2-Tab Mode Switcher (Solo Skirmish vs Multiplayer P2P — hides dead P2P forms during solo setup!)
	var mode_hb := HBoxContainer.new()
	mode_hb.add_theme_constant_override("separation", 6)
	top_hb.add_child(mode_hb)

	_tab_solo_btn = Button.new()
	_tab_solo_btn.text = "01 // SOLO VS. AI"
	_tab_solo_btn.custom_minimum_size = Vector2(146, 34)
	_tab_solo_btn.pressed.connect(func():
		NoirAudio.play_sfx("click")
		_set_mode_tab("solo")
	)
	mode_hb.add_child(_tab_solo_btn)

	_tab_p2p_btn = Button.new()
	_tab_p2p_btn.text = "02 // P2P (DESKTOP)" if OS.has_feature("web") else "02 // MULTIPLAYER P2P"
	_tab_p2p_btn.disabled = OS.has_feature("web")
	_tab_p2p_btn.tooltip_text = "LAN and direct IP games require the desktop build." if OS.has_feature("web") else ""
	_tab_p2p_btn.custom_minimum_size = Vector2(174, 34)
	_tab_p2p_btn.pressed.connect(func():
		NoirAudio.play_sfx("click")
		_set_mode_tab("p2p")
	)
	mode_hb.add_child(_tab_p2p_btn)

	root_vb.add_child(GraphicChrome.make_ruler_strip(ThemePalette.SIGNAL_VOLT, 8.0, 0.25, true))

	# 2. CONTIGUOUS 4-COLUMN MISSION CONFIG BAR (clean titles, zero C/01 or repeated specs!)
	var cfg_panel := PanelContainer.new()
	var cfg_sb := StyleBoxFlat.new()
	cfg_sb.bg_color = Color(0.032, 0.042, 0.052, 0.94)
	cfg_sb.border_color = ThemePalette.LINE_CRISP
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
	_player_deck_opt.item_selected.connect(func(_i):
		_use_saved_budget()
		_refresh_briefing_widgets()
	)
	_cfg_deck_sub = _add_cfg_cell(cfg_hb, "01", "YOUR WARDECK", ThemePalette.SIGNAL_VOLT, _player_deck_opt)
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
	_cfg_map_sub = _add_cfg_cell(cfg_hb, "02", "SECTOR MAP", ThemePalette.SIGNAL_CYAN, _preset_opt)
	cfg_hb.add_child(_make_vsep())

	_clock_opt = OptionButton.new()
	_clock_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_clock_opt.fit_to_longest_item = false
	_clock_opt.clip_text = true
	_clock_opt.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	for seconds in _clock_vals:
		_clock_opt.add_item("%d min / player" % (seconds / 60.0))
	_clock_opt.select(1)
	_clock_opt.item_selected.connect(func(_i): _refresh_briefing_widgets())
	_cfg_clk_sub = _add_cfg_cell(cfg_hb, "03", "CHESS CLOCK", ThemePalette.BONE_WHITE, _clock_opt)
	cfg_hb.add_child(_make_vsep())

	_budget_opt = OptionButton.new()
	_budget_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_budget_opt.fit_to_longest_item = false
	_budget_opt.clip_text = true
	_budget_opt.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	for budget in WardeckValidator.BUDGETS:
		_budget_opt.add_item("%d pts%s" % [budget, " (Standard)" if budget == WardeckValidator.DEFAULT_BUDGET else ""])
	_budget_opt.select(WardeckValidator.BUDGETS.find(WardeckValidator.DEFAULT_BUDGET))
	_budget_opt.item_selected.connect(func(_i): _refresh_briefing_widgets())
	_cfg_bud_sub = _add_cfg_cell(cfg_hb, "04", "DECK BUDGET", ThemePalette.SIGNAL_AMBER, _budget_opt)

	# 3. TABBED MAIN STAGE: Spacious Solo Skirmish OR Multiplayer P2P (zero split-screen noise!)
	var cols := Control.new()
	cols.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root_vb.add_child(cols)

	# === TAB 1: SOLO SKIRMISH (Spacious 2-column layout: Left Map Schematic | Right Matchup & Launch!) ===
	_solo_host = Control.new()
	_solo_host.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_solo_host.clip_contents = true
	cols.add_child(_solo_host)

	_solo_host.add_child(GraphicChrome.make_chamfer_backdrop(
		Color(0.040, 0.045, 0.052, 0.95),
		ThemePalette.LINE_CRISP,
		ThemePalette.SIGNAL_VOLT,
		18.0,
		ThemePalette.SIGNAL_VOLT,
		false
	))

	var solo_pad := MarginContainer.new()
	solo_pad.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	solo_pad.add_theme_constant_override("margin_left", 24)
	solo_pad.add_theme_constant_override("margin_right", 24)
	solo_pad.add_theme_constant_override("margin_top", 20)
	solo_pad.add_theme_constant_override("margin_bottom", 22)
	_solo_host.add_child(solo_pad)

	var solo_split := HBoxContainer.new()
	solo_split.add_theme_constant_override("separation", 24)
	solo_pad.add_child(solo_split)

	# Left half of Solo card: Map Schematic + Single Authoritative 4-Cell Spec Bar
	var solo_left := VBoxContainer.new()
	solo_left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	solo_left.size_flags_stretch_ratio = 1.15
	solo_left.add_theme_constant_override("separation", 12)
	solo_split.add_child(solo_left)

	var map_frame := PanelContainer.new()
	map_frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	map_frame.custom_minimum_size = Vector2(0, 220)
	var mf_sb := StyleBoxFlat.new()
	mf_sb.bg_color = Color(0.020, 0.028, 0.036, 0.98)
	mf_sb.border_color = ThemePalette.LINE_CRISP
	mf_sb.set_border_width_all(1)
	mf_sb.set_content_margin_all(0)
	map_frame.add_theme_stylebox_override("panel", mf_sb)
	solo_left.add_child(map_frame)

	_sector_schematic = Control.new()
	_sector_schematic.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_sector_schematic.clip_contents = true
	_sector_schematic.draw.connect(_draw_sector_schematic)
	map_frame.add_child(_sector_schematic)

	var spec_hb := HBoxContainer.new()
	spec_hb.add_theme_constant_override("separation", 6)
	solo_left.add_child(spec_hb)
	_spec_grid_lbl = _add_mini_spec(spec_hb, "HEX GRID", "13×09", ThemePalette.BONE_WHITE)
	_spec_vp_lbl = _add_mini_spec(spec_hb, "VP TARGET", "14 VP", ThemePalette.SIGNAL_VOLT)
	_spec_rnd_lbl = _add_mini_spec(spec_hb, "MAX ROUNDS", "22 RND", ThemePalette.BONE_WHITE)
	_spec_grv_lbl = _add_mini_spec(spec_hb, "GROVES", "05", ThemePalette.SIGNAL_AMBER)

	# Right half of Solo card: Title, Opponent + Engine Selectors, Matchup Summary, Hero Launch CTA
	var solo_vb := VBoxContainer.new()
	solo_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	solo_vb.size_flags_stretch_ratio = 1.0
	solo_vb.add_theme_constant_override("separation", 10)
	solo_split.add_child(solo_vb)

	var shdr_hb := HBoxContainer.new()
	shdr_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	shdr_hb.add_theme_constant_override("separation", 10)
	solo_vb.add_child(shdr_hb)

	var shdr := Label.new()
	shdr.text = "SOLO SKIRMISH VS. AI"
	shdr.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ThemePalette.style_title_label(shdr, 32, ThemePalette.BONE_WHITE)
	shdr.remove_theme_color_override("font_shadow_color")
	shdr_hb.add_child(shdr)

	shdr_hb.add_child(GraphicChrome.make_emblem("reticle", 20.0, ThemePalette.BG_CARBON, ThemePalette.SIGNAL_VOLT * Color(1, 1, 1, 0.55)))

	solo_vb.add_child(GraphicChrome.make_ruler_strip(ThemePalette.SIGNAL_VOLT, 8.0, -1.0, false))

	var ai_hdr_hb := HBoxContainer.new()
	ai_hdr_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	solo_vb.add_child(ai_hdr_hb)
	var ai_lbl := Label.new()
	ai_lbl.text = "OPPONENT WARDECK & AI ENGINE"
	ai_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ThemePalette.style_expanded_label(ai_lbl, 8, ThemePalette.TEXT_MUTED, true)
	ai_hdr_hb.add_child(ai_lbl)

	var ai_sel_hb := HBoxContainer.new()
	ai_sel_hb.add_theme_constant_override("separation", 8)
	solo_vb.add_child(ai_sel_hb)

	_ai_deck_opt = OptionButton.new()
	_ai_deck_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ai_deck_opt.fit_to_longest_item = false
	_ai_deck_opt.clip_text = true
	_ai_deck_opt.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_ai_deck_opt.item_selected.connect(func(_i): _refresh_briefing_widgets())
	ai_sel_hb.add_child(_ai_deck_opt)

	_ai_engine_opt = OptionButton.new()
	_ai_engine_opt.custom_minimum_size = Vector2(142, 0)
	_ai_engine_opt.fit_to_longest_item = false
	_ai_engine_opt.clip_text = true
	_ai_engine_opt.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_ai_engine_opt.add_item("HEURISTIC AI", NetworkManager.SoloAI.HEURISTIC)
	_ai_engine_opt.add_item("NEURAL AI", NetworkManager.SoloAI.NEURAL)
	_ai_engine_opt.tooltip_text = "Neural AI uses the built-in model. Heuristic AI uses tactical rules."
	if not OS.has_feature("web"):
		_ai_engine_opt.add_item("LOCAL PYTORCH", NetworkManager.SoloAI.LOCAL_SERVER)
		_ai_engine_opt.tooltip_text += "\nLocal PyTorch uses a teacher on localhost port 5577. If offline, Strategist takes over."
	_ai_engine_opt.item_selected.connect(func(idx: int):
		NetworkManager.solo_ai = _ai_engine_opt.get_item_id(idx)
		_refresh_personality()
	)
	ai_sel_hb.add_child(_ai_engine_opt)
	_add_personalities(solo_vb)

	# Side-by-Side Coalition Matchup Strip
	var vs_panel := PanelContainer.new()
	vs_panel.add_theme_stylebox_override("panel", ThemePalette.make_panel_style(Color(0.025, 0.035, 0.044, 0.96), ThemePalette.LINE_CRISP, 1, 0, 12))
	solo_vb.add_child(vs_panel)

	var vs_hb := HBoxContainer.new()
	vs_hb.add_theme_constant_override("separation", 12)
	vs_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	vs_panel.add_child(vs_hb)

	var p_col := VBoxContainer.new()
	p_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p_col.add_theme_constant_override("separation", 4)
	vs_hb.add_child(p_col)
	var p_t := Label.new()
	p_t.text = "YOU"
	ThemePalette.style_mono_label(p_t, 8, ThemePalette.SIGNAL_VOLT, true)
	p_col.add_child(p_t)
	_p_fac_lbl = Label.new()
	_p_fac_lbl.clip_text = true
	_p_fac_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	ThemePalette.style_header_label(_p_fac_lbl, 16, ThemePalette.BONE_WHITE)
	p_col.add_child(_p_fac_lbl)
	_p_fac_bars = HBoxContainer.new()
	_p_fac_bars.add_theme_constant_override("separation", 4)
	p_col.add_child(_p_fac_bars)

	var vs_badge := PanelContainer.new()
	var vs_sb := StyleBoxFlat.new()
	vs_sb.bg_color = ThemePalette.BG_ELEVATED
	vs_sb.border_color = ThemePalette.LINE_BRIGHT
	vs_sb.set_border_width_all(1)
	vs_sb.content_margin_left = 8
	vs_sb.content_margin_right = 8
	vs_sb.content_margin_top = 4
	vs_sb.content_margin_bottom = 4
	vs_badge.add_theme_stylebox_override("panel", vs_sb)
	vs_hb.add_child(vs_badge)
	var vs_l := Label.new()
	vs_l.text = "VS"
	ThemePalette.style_title_label(vs_l, 16, ThemePalette.TEXT_MUTED)
	vs_l.remove_theme_color_override("font_shadow_color")
	vs_badge.add_child(vs_l)

	var ai_col := VBoxContainer.new()
	ai_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ai_col.add_theme_constant_override("separation", 4)
	vs_hb.add_child(ai_col)
	var a_t := Label.new()
	a_t.text = "OPPONENT"
	a_t.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	ThemePalette.style_mono_label(a_t, 8, ThemePalette.SIGNAL_RED, true)
	ai_col.add_child(a_t)
	_ai_fac_lbl = Label.new()
	_ai_fac_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_ai_fac_lbl.clip_text = true
	_ai_fac_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	ThemePalette.style_header_label(_ai_fac_lbl, 16, ThemePalette.BONE_WHITE)
	ai_col.add_child(_ai_fac_lbl)
	_ai_fac_bars = HBoxContainer.new()
	_ai_fac_bars.alignment = BoxContainer.ALIGNMENT_END
	_ai_fac_bars.add_theme_constant_override("separation", 4)
	ai_col.add_child(_ai_fac_bars)

	_solo_status = Label.new()
	_solo_status.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_solo_status.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	_solo_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ThemePalette.style_grotesk_label(_solo_status, 14, ThemePalette.TEXT_MUTED)
	solo_vb.add_child(_solo_status)

	_solo_go = Button.new()
	_solo_go.custom_minimum_size = Vector2(0, 56)
	ThemePalette.apply_solid_cta_button(_solo_go, ThemePalette.SIGNAL_VOLT)
	_solo_go.add_theme_font_override("font", ThemePalette.font_poster)
	_solo_go.add_theme_font_size_override("font_size", 23)
	_solo_go.pressed.connect(_on_launch_solo)
	solo_vb.add_child(_solo_go)

	# === TAB 2: MULTIPLAYER P2P TABLE ===
	_p2p_host = Control.new()
	_p2p_host.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_p2p_host.visible = false
	cols.add_child(_p2p_host)

	_p2p_host.add_child(GraphicChrome.make_chamfer_backdrop(
		Color(0.040, 0.045, 0.052, 0.95),
		ThemePalette.LINE_CRISP,
		ThemePalette.BONE_WHITE,
		18.0,
		ThemePalette.BONE_WHITE,
		false
	))

	var p2p_pad := MarginContainer.new()
	p2p_pad.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	p2p_pad.add_theme_constant_override("margin_left", 24)
	p2p_pad.add_theme_constant_override("margin_right", 24)
	p2p_pad.add_theme_constant_override("margin_top", 18)
	p2p_pad.add_theme_constant_override("margin_bottom", 20)
	_p2p_host.add_child(p2p_pad)

	var p2p_vb := VBoxContainer.new()
	p2p_vb.add_theme_constant_override("separation", 10)
	p2p_pad.add_child(p2p_vb)

	var phdr_hb := HBoxContainer.new()
	phdr_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	phdr_hb.add_theme_constant_override("separation", 10)
	p2p_vb.add_child(phdr_hb)

	var phdr := Label.new()
	phdr.text = "P2P MULTIPLAYER TABLE"
	ThemePalette.style_title_label(phdr, 28, ThemePalette.BONE_WHITE)
	phdr.remove_theme_color_override("font_shadow_color")
	phdr_hb.add_child(phdr)

	var psub := Label.new()
	psub.text = "LAN · Direct IP · Tailscale"
	psub.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ThemePalette.style_grotesk_label(psub, 11, ThemePalette.TEXT_MUTED)
	phdr_hb.add_child(psub)

	phdr_hb.add_child(GraphicChrome.make_emblem("cube", 20.0, ThemePalette.BG_CARBON, ThemePalette.BONE_WHITE * Color(1, 1, 1, 0.55)))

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

	var h_tag := _make_key_tag("HOST", ThemePalette.BONE_WHITE)
	host_hb.add_child(h_tag)

	_room_name_edit = LineEdit.new()
	_room_name_edit.text = "Blue Note Table #01"
	_room_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	host_hb.add_child(_room_name_edit)

	_all_access_chk = CheckBox.new()
	_all_access_chk.text = "All-Access"
	_all_access_chk.tooltip_text = "Allow both players to use unowned cards. Point, faction and copy limits still apply."
	_all_access_chk.toggled.connect(func(_on): _refresh_briefing_widgets())
	host_hb.add_child(_all_access_chk)

	_host_btn = Button.new()
	_host_btn.text = "HOST TABLE"
	_host_btn.custom_minimum_size = Vector2(112, 32)
	ThemePalette.apply_solid_cta_button(_host_btn, ThemePalette.BONE_WHITE)
	_host_btn.pressed.connect(_on_host_pressed)
	host_hb.add_child(_host_btn)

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
	_port_edit.tooltip_text = "UDP game port for hosting or joining"
	_port_edit.custom_minimum_size = Vector2(74, 0)
	join_hb.add_child(_port_edit)

	_join_btn = Button.new()
	_join_btn.text = "JOIN TABLE"
	_join_btn.custom_minimum_size = Vector2(112, 32)
	ThemePalette.apply_button_theme(_join_btn, ThemePalette.BONE_WHITE)
	_join_btn.pressed.connect(_on_join_pressed)
	join_hb.add_child(_join_btn)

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
	_status_lbl.text = "Host a table or join by IP. Both players use their own collections unless All-Access is enabled."
	ThemePalette.style_mono_label(_status_lbl, 10, ThemePalette.BONE_WHITE)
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
	_ready_btn.clip_text = true
	_ready_btn.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_ready_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ready_btn.custom_minimum_size = Vector2(0, 40)
	ThemePalette.apply_solid_cta_button(_ready_btn, ThemePalette.SIGNAL_VOLT)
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
	p2p_vb.add_child(GraphicChrome.make_hatch_divider(ThemePalette.BONE_WHITE, 5.0))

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
	lan_t.text = "LAN DISPATCH SCANNER  //  UDP %d" % NetworkManager.LAN_DISCOVERY_PORT
	lan_t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ThemePalette.style_expanded_label(lan_t, 8, ThemePalette.BONE_WHITE, true)
	lan_hdr_hb.add_child(lan_t)
	_lan_sig = Label.new()
	ThemePalette.style_mono_label(_lan_sig, 8, ThemePalette.TEXT_MUTED)
	lan_hdr_hb.add_child(_lan_sig)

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
	_lan_empty_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ThemePalette.style_mono_label(_lan_empty_lbl, 9, ThemePalette.TEXT_MUTED)
	_lan_rooms_box.add_child(_lan_empty_lbl)
	_scan_timer = Timer.new()
	_scan_timer.wait_time = NetworkManager.BEACON_SECONDS
	_scan_timer.timeout.connect(_expire_rooms)
	add_child(_scan_timer)

	var chrome := GraphicChrome.new()
	add_child(chrome)
	_set_mode_tab("solo")


func _add_personalities(parent: VBoxContainer) -> void:
	_personality_box = VBoxContainer.new()
	_personality_box.add_theme_constant_override("separation", 6)
	parent.add_child(_personality_box)
	var heading := Label.new()
	heading.text = "AI PERSONALITY"
	ThemePalette.style_expanded_label(heading, 8, ThemePalette.TEXT_MUTED, true)
	_personality_box.add_child(heading)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	_personality_box.add_child(row)
	var group := ButtonGroup.new()
	for style in Personality.values():
		var button := Button.new()
		button.text = Personality.find_key(style)
		button.tooltip_text = PERSONALITY_HINTS[style]
		button.toggle_mode = true
		button.button_group = group
		button.custom_minimum_size.y = 48
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ThemePalette.apply_button_theme(button, ThemePalette.SIGNAL_CYAN)
		button.add_theme_font_size_override("font_size", 17)
		button.add_theme_stylebox_override("hover", ThemePalette.make_button_style(ThemePalette.SIGNAL_CYAN))
		button.add_theme_color_override("font_hover_color", ThemePalette.SIGNAL_CYAN)
		button.add_theme_color_override("font_hover_pressed_color", ThemePalette.BG_CARBON)
		button.pressed.connect(_select_personality.bind(style))
		_personality_buttons[style] = button
		row.add_child(button)
	_personality_hint = Label.new()
	_personality_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ThemePalette.style_grotesk_label(_personality_hint, 16, ThemePalette.BONE_WHITE)
	_personality_box.add_child(_personality_hint)


func _select_personality(style: int) -> void:
	NetworkManager.solo_personality = style
	_refresh_personality()


func _refresh_personality() -> void:
	_personality_box.visible = _ai_engine_opt.get_selected_id() == NetworkManager.SoloAI.NEURAL
	var style := NetworkManager.solo_personality
	_personality_buttons[style].button_pressed = true
	_personality_hint.text = PERSONALITY_HINTS[style]


func _set_mode_tab(mode_id: String) -> void:
	if _in_table() or (mode_id == "p2p" and OS.has_feature("web")):
		return
	var solo := mode_id == "solo"
	_budget_opt.set_item_disabled(0, solo)
	_budget_opt.set_item_text(0, "150 pts (P2P only)" if solo else "150 pts")
	if _solo_host != null:
		_solo_host.visible = (mode_id == "solo")
	if _p2p_host != null:
		_p2p_host.visible = (mode_id == "p2p")
	if _player_deck_opt.item_count > 0:
		_use_saved_budget()
	if _tab_solo_btn != null and _tab_p2p_btn != null:
		if mode_id == "solo":
			ThemePalette.apply_solid_cta_button(_tab_solo_btn, ThemePalette.SIGNAL_VOLT)
			ThemePalette.apply_button_theme(_tab_p2p_btn, ThemePalette.LINE_BRIGHT)
		else:
			ThemePalette.apply_button_theme(_tab_solo_btn, ThemePalette.LINE_BRIGHT)
			ThemePalette.apply_solid_cta_button(_tab_p2p_btn, ThemePalette.BONE_WHITE)
		_tab_solo_btn.add_theme_font_size_override("font_size", 13)
		_tab_p2p_btn.add_theme_font_size_override("font_size", 13)
	if _player_deck_opt.item_count > 0:
		_update_lobby_ui()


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
	if code != "":
		var cl := Label.new()
		cl.text = code
		ThemePalette.style_mono_label(cl, 8, ThemePalette.TEXT_FAINT, true)
		hdr.add_child(cl)
	var tl := Label.new()
	tl.text = title
	tl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ThemePalette.style_expanded_label(tl, 8, ThemePalette.TEXT_MUTED)
	hdr.add_child(tl)
	var sub := Label.new()
	sub.text = ""
	ThemePalette.style_mono_label(sub, 8, accent, true)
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

	# Minimal Swiss optical framing + clean legend (zero duplicated counts!)
	var fm: Font = ThemePalette.font_mono_bold if ThemePalette.font_mono_bold != null else ThemeDB.fallback_font
	var bcol := ThemePalette.BONE_WHITE * Color(1, 1, 1, 0.24)
	c.draw_line(Vector2(10, 10), Vector2(22, 10), bcol, 1.4)
	c.draw_line(Vector2(10, 10), Vector2(10, 22), bcol, 1.4)
	c.draw_line(Vector2(w - 10, 10), Vector2(w - 22, 10), bcol, 1.4)
	c.draw_line(Vector2(w - 10, 10), Vector2(w - 10, 22), bcol, 1.4)
	c.draw_line(Vector2(10, h - 10), Vector2(22, h - 10), bcol, 1.4)
	c.draw_line(Vector2(10, h - 10), Vector2(10, h - 22), bcol, 1.4)
	c.draw_line(Vector2(w - 10, h - 10), Vector2(w - 22, h - 10), bcol, 1.4)
	c.draw_line(Vector2(w - 10, h - 10), Vector2(w - 10, h - 22), bcol, 1.4)
	c.draw_string(fm, Vector2(18, 22), "SECTOR // %s" % pid.to_upper(), HORIZONTAL_ALIGNMENT_LEFT, int(w - 120), 8, ThemePalette.TEXT_MUTED)
	c.draw_string(fm, Vector2(w - 116, h - 14), "YOU ◀─▶ FOE", HORIZONTAL_ALIGNMENT_RIGHT, 98, 8, ThemePalette.TEXT_FAINT)


func _in_table() -> bool:
	return NetworkManager.mode in [NetworkManager.Mode.HOST, NetworkManager.Mode.CLIENT]


func _use_saved_budget() -> void:
	if _in_table():
		return
	var budget := WardeckValidator.budget_for(_selected_player_deck())
	if _solo_host.visible:
		budget = maxi(WardeckValidator.DEFAULT_BUDGET, budget)
	_budget_opt.select(WardeckValidator.BUDGETS.find(budget))


func _set_solo_status(message: String, ok: bool) -> void:
	_solo_status.text = message
	_solo_status.tooltip_text = message
	_solo_status.add_theme_color_override("font_color", ThemePalette.TEXT_MUTED if ok else ThemePalette.SIGNAL_RED)
	_solo_go.disabled = not ok
	_solo_go.text = "▶  LAUNCH SOLO SKIRMISH" if ok else "REVIEW WARDECK"


func _refresh_briefing_widgets() -> void:
	if _preset_opt == null or _preset_opt.item_count == 0:
		return
	var pid := _preset_ids[clampi(_preset_opt.selected, 0, _preset_ids.size() - 1)]
	var preset: Dictionary = MapGenerator.PRESETS[pid]
	_spec_grid_lbl.text = "%02d×%02d" % [int(preset["width"]), int(preset["height"])]
	_spec_vp_lbl.text = "%02d VP" % int(preset["vp_target"])
	_spec_rnd_lbl.text = "%02d RND" % int(preset["max_rounds"])
	_spec_grv_lbl.text = "%02d" % int(preset["groves"])

	var bud: int = WardeckValidator.BUDGETS[_budget_opt.selected]
	var all_access := _p2p_host.visible and _all_access_chk.button_pressed
	_cfg_map_sub.text = "HOST SET" if _in_table() else ""
	_cfg_clk_sub.text = "HOST SET" if _in_table() else ""
	_cfg_bud_sub.text = "ALL ACCESS" if all_access else "OWNED CARDS"

	var pdeck := _selected_player_deck()
	var pfacs: Array = pdeck["factions"] if pdeck.get("factions") is Array else []
	var pval := ProfileStore.validate_player_deck(pdeck, bud, all_access)
	_cfg_deck_sub.text = "%d/%dP · %s" % [int(pval["stats"]["points"]), bud, "MONO" if pfacs.size() == 1 else ("%d-FAC" % pfacs.size())]
	_cfg_deck_sub.add_theme_color_override("font_color", ThemePalette.SIGNAL_VOLT if pval["valid"] else ThemePalette.SIGNAL_RED)
	_cfg_deck_sub.tooltip_text = "\n".join(pval["errors"])
	_p_fac_lbl.text = str(pdeck.get("name", "WARDECK")).to_upper()
	_populate_faction_bars(_p_fac_bars, pfacs)

	if _solo_host.visible and _ai_deck_opt.selected >= 0:
		var aideck: Dictionary = CardDB.starter_decks[_ai_deck_opt.selected]
		_ai_fac_lbl.text = str(aideck.get("name", "OPFOR")).to_upper()
		_populate_faction_bars(_ai_fac_bars, aideck.get("factions", []))
		var aval := WardeckValidator.validate(aideck, CardDB, bud)
		if not pval["valid"]:
			_set_solo_status("Your Wardeck · " + str(pval["errors"][0]), false)
		elif not aval["valid"]:
			_set_solo_status("Opponent · " + str(aval["errors"][0]), false)
		else:
			_set_solo_status("Your Wardeck  %d/%d pts     ·     Opponent  %d/%d pts" % [pval["stats"]["points"], bud, aval["stats"]["points"], bud], true)
	elif _solo_host.visible:
		_set_solo_status("No opponent Wardeck available.", false)

	var seats: Dictionary = NetworkManager.lobby.get("players", {})
	var seat: Dictionary = seats.get(multiplayer.get_unique_id(), {}) if not seats.is_empty() else {}
	var locked := bool(seat.get("ready", false))
	if seat.is_empty() or locked:
		_ready_pending = false
	_player_deck_opt.disabled = locked or _ready_pending
	_ready_btn.disabled = seat.is_empty() or locked or _ready_pending or not pval["valid"]
	_ready_btn.text = "WARDECK LOCKED" if locked else "LOCK WARDECK & READY  ▶"
	_ready_btn.tooltip_text = ""
	if _ready_pending:
		_ready_btn.text = "WAITING FOR HOST…"
	elif _p2p_host.visible and not pval["valid"]:
		_ready_btn.text = "WARDECK · " + str(pval["errors"][0])
		_ready_btn.tooltip_text = _cfg_deck_sub.tooltip_text

	if _sector_schematic != null:
		_sector_schematic.queue_redraw()


func _populate_faction_bars(box: HBoxContainer, facs: Array) -> void:
	for ch in box.get_children():
		box.remove_child(ch)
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
		var facs: Array = d["factions"] if d.get("factions") is Array else []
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
		_ai_engine_opt.select(_ai_engine_opt.get_item_index(NetworkManager.solo_ai))
		_refresh_personality()
	_use_saved_budget()
	_update_lobby_ui()


func _selected_player_deck() -> Dictionary:
	var idx := _player_deck_opt.selected
	if idx >= 0 and idx < ProfileStore.data["decks"].size():
		return ProfileStore.decorate_deck_with_foils(ProfileStore.data["decks"][idx])
	return ProfileStore.decorate_deck_with_foils(ProfileStore.get_active_deck())


func _on_launch_solo() -> void:
	_refresh_briefing_widgets()
	if _solo_go.disabled or not _solo_host.visible or _in_table():
		return
	NoirAudio.play_sfx("deploy")
	var pdeck := _selected_player_deck()
	var aideck: Dictionary = CardDB.starter_decks[maxi(0, _ai_deck_opt.selected)].duplicate(true)
	var cfg := {
		"map_preset": _preset_ids[_preset_opt.selected],
		"deck_budget": WardeckValidator.BUDGETS[_budget_opt.selected],
		"clock_seconds": _clock_vals[_clock_opt.selected],
		"solo_ai": _ai_engine_opt.get_selected_id(),
		"solo_personality": NetworkManager.solo_personality,
	}
	var res := NetworkManager.start_solo_match(pdeck, aideck, cfg)
	if not res["ok"]:
		NoirAudio.play_sfx("error")
		_set_solo_status(str(res.get("error", "Cannot start match.")), false)


func _game_port() -> int:
	var raw := _port_edit.text.strip_edges()
	if not raw.is_valid_int() or not NetworkManager.valid_game_port(int(raw)):
		_on_net_error("Use a UDP game port from 1 to 65535 except %d." % NetworkManager.LAN_DISCOVERY_PORT)
		return -1
	return int(raw)


func _on_host_pressed() -> void:
	NoirAudio.play_sfx("click")
	var port := _game_port()
	if port < 0 or _in_table():
		return
	_stop_scan()
	var res := NetworkManager.host_lobby(
		_room_name_edit.text.strip_edges(),
		_preset_ids[_preset_opt.selected],
		WardeckValidator.BUDGETS[_budget_opt.selected],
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
	var port := _game_port()
	if port < 0 or _in_table():
		return
	_stop_scan()
	var res := NetworkManager.join_lobby(_ip_edit.text.strip_edges(), port)
	if not res["ok"]:
		NoirAudio.play_sfx("error")
		_status_lbl.text = "[ JOIN ERROR ] " + str(res.get("error", "")).to_upper()
		_update_lobby_ui()


func _on_ready_pressed() -> void:
	if _ready_btn.disabled:
		return
	NoirAudio.play_sfx("deploy")
	# A guest must keep the submitted deck selected until the host responds.
	# Set this first because local validation and host acknowledgements can be synchronous.
	_ready_pending = true
	_refresh_briefing_widgets()
	NetworkManager.submit_lobby_ready(_selected_player_deck(), str(ProfileStore.data.get("commander_name", "Commander")))


func _on_lobby_updated(table: Dictionary) -> void:
	if not _in_table():
		return
	_preset_opt.select(_preset_ids.find(str(table["map_preset"])))
	var seconds := int(table["clock_seconds"])
	if seconds not in _clock_vals:
		_clock_vals.append(seconds)
		_clock_opt.add_item("%d sec / player" % seconds)
	_clock_opt.select(_clock_vals.find(seconds))
	_budget_opt.select(WardeckValidator.BUDGETS.find(int(table["deck_budget"])))
	_all_access_chk.set_pressed_no_signal(bool(table["all_access"]))
	_room_name_edit.text = str(table["room_name"])
	_port_edit.text = str(table["port"])
	_update_lobby_ui()


func _on_net_status(txt: String) -> void:
	_status_lbl.text = "[ LINK // STATUS ] " + txt.to_upper()
	if not NetworkManager.lobby.has("players"):
		_update_lobby_ui()


func _on_net_error(msg: String) -> void:
	if _ready_pending:
		_ready_pending = false
		_refresh_briefing_widgets()
	NoirAudio.play_sfx("error")
	_status_lbl.text = "[ REJECTED ] " + msg.to_upper()


func _on_lan_room(room: Dictionary) -> void:
	var ip := str(room.get("ip", ""))
	if not ip.is_valid_ip_address() or typeof(room.get("port")) not in [TYPE_INT, TYPE_FLOAT]:
		return
	var port := int(room["port"])
	if not NetworkManager.valid_game_port(port) or float(room["port"]) != port:
		return
	var address := "%s:%d" % [ip, port]
	if typeof(room.get("players", 1)) not in [TYPE_INT, TYPE_FLOAT]:
		return
	var seats := int(room.get("players", 1))
	if seats < 1 or seats > 2 or float(room.get("players", 1)) != seats:
		return
	var details := {
		"ip": ip,
		"port": port,
		"players": seats,
		"room_name": str(room.get("room_name", "Table")).left(40),
		"map_preset": str(room.get("map_preset", "standard")).left(16),
	}
	var changed: bool = _discovered_rooms.get(address, {}).get("details", {}) != details
	_discovered_rooms[address] = {"details": details, "seen": Time.get_ticks_msec()}
	if changed:
		_redraw_rooms()


func _expire_rooms(now_ms: int = -1) -> void:
	if now_ms < 0:
		now_ms = Time.get_ticks_msec()
	var previous := _discovered_rooms.size()
	for address in _discovered_rooms.keys():
		if now_ms - int(_discovered_rooms[address]["seen"]) > 3 * NetworkManager.BEACON_SECONDS * 1000:
			_discovered_rooms.erase(address)
	if previous != _discovered_rooms.size():
		_redraw_rooms()


func _stop_scan() -> void:
	_scan_timer.stop()
	NetworkManager.stop_lan_scan()
	if not _discovered_rooms.is_empty():
		_discovered_rooms.clear()
		_redraw_rooms()


func _redraw_rooms() -> void:
	for ch in _lan_rooms_box.get_children():
		if ch == _lan_empty_lbl:
			continue
		_lan_rooms_box.remove_child(ch)
		ch.queue_free()
	_lan_empty_lbl.visible = _discovered_rooms.is_empty()
	for address in _discovered_rooms:
		var r: Dictionary = _discovered_rooms[address]["details"]
		var btn := Button.new()
		btn.text = ""
		btn.disabled = int(r["players"]) == 2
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
			[str(r["room_name"]).to_upper(), 2.0, ThemePalette.BONE_WHITE],
			[address, 1.4, ThemePalette.SIGNAL_CYAN],
			[str(r["map_preset"]).to_upper(), 1.0, ThemePalette.TEXT_MUTED],
			["%d/2" % int(r["players"]), 0.6, ThemePalette.SIGNAL_VOLT],
		]:
			var l := Label.new()
			l.text = str(pair[0])
			l.clip_text = true
			l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			l.size_flags_stretch_ratio = float(pair[1])
			l.mouse_filter = Control.MOUSE_FILTER_IGNORE
			ThemePalette.style_mono_label(l, 9, pair[2], true)
			rhb.add_child(l)
		btn.pressed.connect(func():
			_ip_edit.text = r["ip"]
			_port_edit.text = str(r["port"])
			_on_join_pressed()
		)
		_lan_rooms_box.add_child(btn)


func _update_lobby_ui() -> void:
	var in_p2p := _in_table()
	for control in [_preset_opt, _clock_opt, _budget_opt, _all_access_chk, _host_btn, _join_btn, _tab_solo_btn]:
		control.disabled = in_p2p
	for edit in [_room_name_edit, _ip_edit, _port_edit]:
		edit.editable = not in_p2p
	_leave_btn.disabled = not in_p2p
	_refresh_briefing_widgets()
	if _p2p_host.visible and not in_p2p:
		if _scan_timer.is_stopped():
			if NetworkManager.start_lan_scan():
				_scan_timer.start()
				_lan_sig.text = "SCANNING"
				_lan_empty_lbl.text = "Listening for local tables. You can also join directly by IP."
			else:
				_lan_sig.text = "UNAVAILABLE"
				_lan_empty_lbl.text = "LAN scan unavailable. Join directly using the host IP and port."
	else:
		_stop_scan()
		_lan_sig.text = "PAUSED"
		_lan_empty_lbl.text = "LAN discovery paused while connected."

	for ch in _seat_cards_hb.get_children():
		_seat_cards_hb.remove_child(ch)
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
		ThemePalette.style_header_label(nm_l, 16, ThemePalette.BONE_WHITE if occupied else ThemePalette.TEXT_FAINT)
		cvb.add_child(nm_l)

		var facs: Array = pl.get("factions", [])
		var sub_l := Label.new()
		if occupied and str(pl.get("deck_name", "")) != "":
			sub_l.text = "%s  [%s]" % [str(pl["deck_name"]).to_upper(), "+".join(facs).to_upper()]
		else:
			sub_l.text = "Port %s" % _port_edit.text
		sub_l.clip_text = true
		sub_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		ThemePalette.style_mono_label(sub_l, 8, ThemePalette.SIGNAL_CYAN if occupied else ThemePalette.TEXT_FAINT)
		cvb.add_child(sub_l)
