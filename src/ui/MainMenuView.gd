class_name MainMenuView
extends Control

## Monumental Brutalist Swiss-Industrial Title Hub (1280x720).
## Combines full-bleed atmospheric Vespera-IV monsoon key art with Kseniya Artman / XCR1
## architectural typography, chamfered telemetry modules, split-flap counters & hairline grids.

signal open_lobby()
signal open_deck_builder()
signal open_pack_shop()
signal start_tutorial()
signal start_advanced_tutorial()

var _scrip_odo: Control
var _scrap_odo: Control
var _archive_lbl: Label
var _holo_lbl: Label
var _deck_lbl: Label
var _deck_meta_lbl: Label
var _contracts_box: VBoxContainer
var _contracts_count_lbl: Label
var _archive_pct_lbl: Label
var _archive_bar: Control
var _name_edit: LineEdit
var _mute_btn: Button
var _mute_dot: ColorRect
var _pack_badge_panel: PanelContainer
var _pack_badge_lbl: Label
var _deck_badge_lbl: Label
var _tut_badge_panel: PanelContainer
var _tut_badge_lbl: Label
var _adv_tut_badge_panel: PanelContainer
var _adv_tut_badge_lbl: Label


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build_ui()
	ProfileStore.profile_changed.connect(refresh)
	refresh()


func _build_ui() -> void:
	# 1. Full-Bleed Atmospheric Vespera-IV Key Art
	var key_tex := CardDB.get_ui_art("title_keyart")
	if key_tex != null:
		var bg_art := TextureRect.new()
		bg_art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		bg_art.texture = key_tex
		bg_art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		bg_art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		bg_art.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(bg_art)
	else:
		var fallback := ColorRect.new()
		fallback.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		fallback.color = ThemePalette.BG_CARBON
		add_child(fallback)

	# 2. Monsoon Rain Shader
	var rain := ColorRect.new()
	rain.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	rain.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rain.color = Color(0, 0, 0, 0)
	var rmat := ShaderMaterial.new()
	rmat.shader = load("res://shaders/monsoon_rain.gdshader")
	rain.material = rmat
	add_child(rain)

	# 3. Left Architectural Carbon Scrim + Precision Vertical Margin Spine + Bottom Footer Shelf
	var scrim := Control.new()
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	scrim.draw.connect(func():
		var w := scrim.size.x
		var h := scrim.size.y
		# Multi-stop dark editorial scrim protecting left typographic mass without muddying right key art
		for i in range(22):
			var t := float(i) / 22.0
			var x0 := w * 0.56 * t
			var sw := (w * 0.56) / 22.0 + 1.0
			var alpha := pow(1.0 - t, 1.85) * 0.94
			scrim.draw_rect(Rect2(x0, 0, sw, h), Color(0.022, 0.028, 0.035, alpha), true)
		# Crisp architectural left margin spine + fiducial crosshairs
		var spine_x := 36.0
		scrim.draw_line(Vector2(spine_x, 22.0), Vector2(spine_x, h - 56.0), Color(1, 1, 1, 0.14), 1.0)
		for fy in [46.0, 256.0, h - 108.0]:
			scrim.draw_line(Vector2(spine_x - 4.0, fy), Vector2(spine_x + 4.0, fy), ThemePalette.SIGNAL_ORANGE * Color(1, 1, 1, 0.72), 1.2)
		# Subtle diagonal hatch band behind left header block (SL24 / XCR1 texture)
		var hx := 36.0
		while hx < 460.0:
			scrim.draw_line(Vector2(hx, 224.0), Vector2(hx + 28.0, 196.0), Color(1.0, 1.0, 1.0, 0.028), 1.0)
			hx += 8.0
		# Solid Bottom Architectural Telemetry Bar Background (52px)
		var bar_h := 52.0
		scrim.draw_rect(Rect2(0, h - bar_h, w, bar_h), Color(0.025, 0.032, 0.040, 0.96), true)
		scrim.draw_line(Vector2(0, h - bar_h), Vector2(w, h - bar_h), ThemePalette.LINE_BRIGHT, 1.5)
		scrim.draw_rect(Rect2(0, h - bar_h, 36.0, 3.0), ThemePalette.SIGNAL_ORANGE, true)
	)
	add_child(scrim)

	var chrome := GraphicChrome.new()
	chrome.accent_color = ThemePalette.SIGNAL_VOLT
	chrome.secondary_accent = ThemePalette.SIGNAL_ORANGE
	chrome.sector_code = "SYS.VESPERA-IV // BUILD 0.9"
	add_child(chrome)

	# 4. Left Monumental Editorial Column (426px wide)
	var left_vb := VBoxContainer.new()
	left_vb.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	left_vb.offset_left = 54
	left_vb.offset_right = 478
	left_vb.offset_top = 22
	left_vb.offset_bottom = -62
	left_vb.add_theme_constant_override("separation", 6)
	add_child(left_vb)

	# 4A. Top Industrial Signal Ribbon (Live Pill + Orange Index + Emblem + Barcode)
	var tag_hb := HBoxContainer.new()
	tag_hb.add_theme_constant_override("separation", 6)
	tag_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	left_vb.add_child(tag_hb)

	var tag_pill := PanelContainer.new()
	var tp_sb := StyleBoxFlat.new()
	tp_sb.bg_color = ThemePalette.SIGNAL_VOLT
	tp_sb.content_margin_left = 7
	tp_sb.content_margin_right = 7
	tp_sb.content_margin_top = 2
	tp_sb.content_margin_bottom = 2
	tag_pill.add_theme_stylebox_override("panel", tp_sb)
	tag_hb.add_child(tag_pill)

	var tag_l := Label.new()
	tag_l.text = "● LIVE TELEMETRY"
	ThemePalette.style_mono_label(tag_l, 9, ThemePalette.BG_CARBON, true)
	tag_pill.add_child(tag_l)

	var idx_pill := PanelContainer.new()
	var ip_sb := StyleBoxFlat.new()
	ip_sb.bg_color = ThemePalette.BG_ELEVATED
	ip_sb.border_color = ThemePalette.LINE_BRIGHT
	ip_sb.set_border_width_all(1)
	ip_sb.content_margin_left = 6
	ip_sb.content_margin_right = 6
	ip_sb.content_margin_top = 1
	ip_sb.content_margin_bottom = 1
	idx_pill.add_theme_stylebox_override("panel", ip_sb)
	tag_hb.add_child(idx_pill)

	var idx_l := Label.new()
	idx_l.text = "V.09"
	ThemePalette.style_mono_label(idx_l, 9, ThemePalette.INDUSTRIAL_WHITE, true)
	idx_pill.add_child(idx_l)

	var coord_l := Label.new()
	coord_l.text = "VESPERA-IV // SEC.04"
	coord_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ThemePalette.style_mono_label(coord_l, 9, ThemePalette.TEXT_MUTED, true)
	tag_hb.add_child(coord_l)

	tag_hb.add_child(GraphicChrome.make_signal_barcode("VESPERA_IV_JM", ThemePalette.INDUSTRIAL_WHITE * Color(1, 1, 1, 0.78), 54.0, 16.0))
	tag_hb.add_child(GraphicChrome.make_emblem("star4", 18.0, ThemePalette.BG_CARBON, ThemePalette.SIGNAL_VOLT))

	# 4B. Unified Monumental Brutalist Poster Title Lockup (JADE + MONSOON tightly locked — zero mid-title split!)
	var title_vb := VBoxContainer.new()
	title_vb.add_theme_constant_override("separation", 0)
	left_vb.add_child(title_vb)

	var lockup_vb := VBoxContainer.new()
	lockup_vb.add_theme_constant_override("separation", -14)
	title_vb.add_child(lockup_vb)

	var top_word_hb := HBoxContainer.new()
	top_word_hb.add_theme_constant_override("separation", 12)
	top_word_hb.alignment = BoxContainer.ALIGNMENT_BEGIN
	lockup_vb.add_child(top_word_hb)

	var title_top := Label.new()
	title_top.text = "JADE"
	ThemePalette.style_title_label(title_top, 82, ThemePalette.INDUSTRIAL_WHITE)
	top_word_hb.add_child(title_top)

	# Superscript Brutalist Technical Spec Column beside "JADE" (SL24 / Ref 3 motif!)
	var spec_col := VBoxContainer.new()
	spec_col.alignment = BoxContainer.ALIGNMENT_CENTER
	spec_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spec_col.add_theme_constant_override("separation", 2)
	top_word_hb.add_child(spec_col)

	var s_code := Label.new()
	s_code.text = "024"
	ThemePalette.style_title_label(s_code, 34, ThemePalette.SIGNAL_ORANGE)
	s_code.remove_theme_color_override("font_shadow_color")
	spec_col.add_child(s_code)

	var s_line1 := Label.new()
	s_line1.text = "HEX WARDECK PROTOCOL"
	ThemePalette.style_mono_label(s_line1, 8, ThemePalette.TEXT_MUTED, true)
	spec_col.add_child(s_line1)

	var s_line2 := Label.new()
	s_line2.text = "350 CORE ASSETS // SYNCED"
	ThemePalette.style_mono_label(s_line2, 8, ThemePalette.TEXT_FAINT)
	spec_col.add_child(s_line2)

	var title_bot := Label.new()
	title_bot.text = "MONSOON"
	ThemePalette.style_title_label(title_bot, 82, ThemePalette.SIGNAL_ORANGE)
	lockup_vb.add_child(title_bot)

	var rib_pad := Control.new()
	rib_pad.custom_minimum_size = Vector2(0, 4)
	title_vb.add_child(rib_pad)

	# Full-Width Inverted Synthetic Logistics Telemetry Ribbon anchored cleanly BELOW the unified title lockup!
	title_vb.add_child(GraphicChrome.make_telemetry_ribbon(
		"SYS:// MONSOON_LIVE",
		"COALITION_V0.9",
		"ID: VSP-2389",
		ThemePalette.INDUSTRIAL_WHITE,
		ThemePalette.BG_CARBON,
		19.0
	))

	# Calibrated Millimeter Ruler Strip + 3-Column Spec Metadata (Ref 3 & Ref 10!)
	left_vb.add_child(GraphicChrome.make_ruler_strip(ThemePalette.SIGNAL_ORANGE, 10.0, 0.31, true))

	var meta3 := HBoxContainer.new()
	meta3.add_theme_constant_override("separation", 8)
	left_vb.add_child(meta3)
	for pair in [
		["CLASS", "TACTICAL HEX"],
		["COALITIONS", "1–3 FACTIONS"],
		["LINK", "SOLO · ENET P2P"],
	]:
		var mvb := VBoxContainer.new()
		mvb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mvb.add_theme_constant_override("separation", 0)
		var mk := Label.new()
		mk.text = str(pair[0])
		ThemePalette.style_mono_label(mk, 7, ThemePalette.TEXT_FAINT, true)
		mvb.add_child(mk)
		var mv := Label.new()
		mv.text = str(pair[1])
		ThemePalette.style_mono_label(mv, 9, ThemePalette.INDUSTRIAL_WHITE, true)
		mvb.add_child(mv)
		meta3.add_child(mvb)

	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 2)
	left_vb.add_child(gap)

	# 4C. Bespoke Brutalist Command Rail Buttons (01 Pure Signal Orange Hero / 02 & 03 Forged Graphite + White!)
	var deploy_btn := _make_command_slab(
		"01", "DEPLOY TO THEATER", "SOLO SKIRMISH VS. AI  ·  ENET P2P TABLES",
		ThemePalette.SIGNAL_ORANGE, true, null,
		func(): open_lobby.emit()
	)
	left_vb.add_child(deploy_btn)

	# 02 Wardeck Architect with live right-aligned deck points chip
	var deck_badge_p := PanelContainer.new()
	var db_sb := StyleBoxFlat.new()
	db_sb.bg_color = Color(0.08, 0.105, 0.125, 0.96)
	db_sb.border_color = ThemePalette.LINE_BRIGHT
	db_sb.set_border_width_all(1)
	db_sb.content_margin_left = 6
	db_sb.content_margin_right = 6
	db_sb.content_margin_top = 2
	db_sb.content_margin_bottom = 2
	deck_badge_p.add_theme_stylebox_override("panel", db_sb)
	deck_badge_p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_deck_badge_lbl = Label.new()
	_deck_badge_lbl.text = "200P"
	_deck_badge_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ThemePalette.style_mono_label(_deck_badge_lbl, 9, ThemePalette.INDUSTRIAL_WHITE, true)
	deck_badge_p.add_child(_deck_badge_lbl)

	left_vb.add_child(_make_command_slab(
		"02", "WARDECK ARCHITECT", "1–3 FACTION COALITIONS  ·  FORGE HOLO FOILS",
		ThemePalette.INDUSTRIAL_WHITE, false, deck_badge_p,
		func(): open_deck_builder.emit()
	))

	# 03 Supply Requisition with live Signal Orange unopened drops alert slab
	_pack_badge_panel = PanelContainer.new()
	var pb_sb := StyleBoxFlat.new()
	pb_sb.bg_color = ThemePalette.SIGNAL_ORANGE
	pb_sb.content_margin_left = 7
	pb_sb.content_margin_right = 7
	pb_sb.content_margin_top = 3
	pb_sb.content_margin_bottom = 3
	_pack_badge_panel.add_theme_stylebox_override("panel", pb_sb)
	_pack_badge_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pack_badge_lbl = Label.new()
	_pack_badge_lbl.text = "00 READY"
	_pack_badge_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ThemePalette.style_mono_label(_pack_badge_lbl, 9, ThemePalette.BG_CARBON, true)
	_pack_badge_panel.add_child(_pack_badge_lbl)

	left_vb.add_child(_make_command_slab(
		"03", "SUPPLY REQUISITION", "UNSEAL ORBITAL FOIL BOOSTER DROPS",
		ThemePalette.INDUSTRIAL_WHITE, false, _pack_badge_panel,
		func(): open_pack_shop.emit()
	))

	# 04 Guided Field Bootcamp (fixed-move interactive tutorial!)
	_tut_badge_panel = PanelContainer.new()
	var tb_sb := StyleBoxFlat.new()
	tb_sb.bg_color = ThemePalette.INDUSTRIAL_WHITE
	tb_sb.content_margin_left = 7
	tb_sb.content_margin_right = 7
	tb_sb.content_margin_top = 3
	tb_sb.content_margin_bottom = 3
	_tut_badge_panel.add_theme_stylebox_override("panel", tb_sb)
	_tut_badge_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tut_badge_lbl = Label.new()
	_tut_badge_lbl.text = "BOOTCAMP"
	_tut_badge_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ThemePalette.style_mono_label(_tut_badge_lbl, 9, ThemePalette.BG_CARBON, true)
	_tut_badge_panel.add_child(_tut_badge_lbl)

	var tut_slab := _make_command_slab(
		"04", "FIELD BOOTCAMP", "BIDDING · COLLECTORS · VP · STACK  ·  +150S",
		ThemePalette.INDUSTRIAL_WHITE, false, _tut_badge_panel,
		func(): start_tutorial.emit()
	)
	left_vb.add_child(tut_slab)

	# 05 Guided Advanced Operations (Mercenaries, Flying Raids, FOBs, Majority VP & HQ Destruction!)
	_adv_tut_badge_panel = PanelContainer.new()
	var atb_sb := StyleBoxFlat.new()
	atb_sb.bg_color = ThemePalette.SIGNAL_CYAN
	atb_sb.content_margin_left = 7
	atb_sb.content_margin_right = 7
	atb_sb.content_margin_top = 3
	atb_sb.content_margin_bottom = 3
	_adv_tut_badge_panel.add_theme_stylebox_override("panel", atb_sb)
	_adv_tut_badge_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_adv_tut_badge_lbl = Label.new()
	_adv_tut_badge_lbl.text = "OPS 02"
	_adv_tut_badge_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ThemePalette.style_mono_label(_adv_tut_badge_lbl, 9, ThemePalette.BG_CARBON, true)
	_adv_tut_badge_panel.add_child(_adv_tut_badge_lbl)

	var adv_tut_slab := _make_command_slab(
		"05", "ADVANCED OPS", "MERCENARIES · AIR · FOBS · HQ KILL  ·  +150S",
		ThemePalette.SIGNAL_CYAN, false, _adv_tut_badge_panel,
		func(): start_advanced_tutorial.emit()
	)
	left_vb.add_child(adv_tut_slab)

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left_vb.add_child(spacer)

	# 4D. Machined Contiguous Callsign & Audio Utility Module
	var util_panel := PanelContainer.new()
	var up_sb := StyleBoxFlat.new()
	up_sb.bg_color = Color(0.036, 0.046, 0.056, 0.94)
	up_sb.border_color = ThemePalette.LINE_CRISP
	up_sb.set_border_width_all(1)
	up_sb.border_width_bottom = 2
	up_sb.set_content_margin_all(4)
	util_panel.add_theme_stylebox_override("panel", up_sb)
	left_vb.add_child(util_panel)

	var util_hb := HBoxContainer.new()
	util_hb.add_theme_constant_override("separation", 6)
	util_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	util_panel.add_child(util_hb)

	var id_slab := PanelContainer.new()
	var ids_sb := StyleBoxFlat.new()
	ids_sb.bg_color = ThemePalette.GRAPHITE_SURFACE
	ids_sb.border_color = ThemePalette.LINE_CRISP
	ids_sb.set_border_width_all(1)
	ids_sb.content_margin_left = 7
	ids_sb.content_margin_right = 7
	ids_sb.content_margin_top = 4
	ids_sb.content_margin_bottom = 4
	id_slab.add_theme_stylebox_override("panel", ids_sb)
	util_hb.add_child(id_slab)
	var cs_tag := Label.new()
	cs_tag.text = "CALLSIGN"
	ThemePalette.style_mono_label(cs_tag, 8, ThemePalette.TEXT_MUTED, true)
	id_slab.add_child(cs_tag)

	_name_edit = LineEdit.new()
	_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name_edit.custom_minimum_size = Vector2(150, 28)
	_name_edit.placeholder_text = "COMMANDER ID"
	_name_edit.text_submitted.connect(_on_name_changed)
	_name_edit.focus_exited.connect(func(): _on_name_changed(_name_edit.text))
	util_hb.add_child(_name_edit)

	_mute_btn = Button.new()
	_mute_btn.custom_minimum_size = Vector2(106, 28)
	ThemePalette.apply_button_theme(_mute_btn, ThemePalette.LINE_BRIGHT)
	_mute_btn.pressed.connect(func():
		var m := NoirAudio.toggle_mute()
		_sync_mute_visual(m)
	)
	util_hb.add_child(_mute_btn)

	var mb_hb := HBoxContainer.new()
	mb_hb.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mb_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	mb_hb.add_theme_constant_override("separation", 6)
	mb_hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mute_btn.add_child(mb_hb)

	_mute_dot = ColorRect.new()
	_mute_dot.custom_minimum_size = Vector2(6, 6)
	_mute_dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_mute_dot.color = ThemePalette.SIGNAL_VOLT
	_mute_dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mb_hb.add_child(_mute_dot)

	var mute_lbl := Label.new()
	mute_lbl.name = "MuteLbl"
	mute_lbl.text = "AUDIO // ON"
	mute_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ThemePalette.style_mono_label(mute_lbl, 9, ThemePalette.INDUSTRIAL_WHITE, true)
	mb_hb.add_child(mute_lbl)

	# 5. Top-Right Chamfered Field Contracts Hardware Card (XCR1 C/01 Style!)
	var c_host := Control.new()
	c_host.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	c_host.offset_left = -336
	c_host.offset_right = -24
	c_host.offset_top = 24
	c_host.offset_bottom = 228
	add_child(c_host)

	c_host.add_child(GraphicChrome.make_chamfer_backdrop(
		Color(0.044, 0.048, 0.052, 0.94),
		ThemePalette.LINE_BRIGHT,
		ThemePalette.SIGNAL_VOLT,
		16.0,
		ThemePalette.INDUSTRIAL_WHITE,
		true
	))

	var c_pad := MarginContainer.new()
	c_pad.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	c_pad.add_theme_constant_override("margin_left", 14)
	c_pad.add_theme_constant_override("margin_right", 14)
	c_pad.add_theme_constant_override("margin_top", 11)
	c_pad.add_theme_constant_override("margin_bottom", 14)
	c_host.add_child(c_pad)

	var c_vb := VBoxContainer.new()
	c_vb.add_theme_constant_override("separation", 7)
	c_pad.add_child(c_vb)

	var chdr_hb := HBoxContainer.new()
	chdr_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	chdr_hb.add_theme_constant_override("separation", 6)
	c_vb.add_child(chdr_hb)

	var c_tag := Label.new()
	c_tag.text = "C/01"
	ThemePalette.style_mono_label(c_tag, 9, ThemePalette.SIGNAL_ORANGE, true)
	chdr_hb.add_child(c_tag)

	var chdr := Label.new()
	chdr.text = "FIELD CONTRACTS"
	chdr.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ThemePalette.style_expanded_label(chdr, 9, ThemePalette.INDUSTRIAL_WHITE, true)
	chdr_hb.add_child(chdr)

	var cnt_pill := PanelContainer.new()
	var cp_sb := StyleBoxFlat.new()
	cp_sb.bg_color = ThemePalette.INDUSTRIAL_WHITE
	cp_sb.content_margin_left = 5
	cp_sb.content_margin_right = 5
	cp_sb.content_margin_top = 1
	cp_sb.content_margin_bottom = 1
	cnt_pill.add_theme_stylebox_override("panel", cp_sb)
	chdr_hb.add_child(cnt_pill)
	_contracts_count_lbl = Label.new()
	_contracts_count_lbl.text = "03"
	ThemePalette.style_mono_label(_contracts_count_lbl, 9, ThemePalette.BG_CARBON, true)
	cnt_pill.add_child(_contracts_count_lbl)

	c_vb.add_child(GraphicChrome.make_ruler_strip(ThemePalette.SIGNAL_ORANGE, 8.0, -1.0, false))

	_contracts_box = VBoxContainer.new()
	_contracts_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_contracts_box.add_theme_constant_override("separation", 5)
	c_vb.add_child(_contracts_box)

	# Embedded XCR1 Lifespan-style Archive Completion Gauge inside Contracts Card
	var arch_vb := VBoxContainer.new()
	arch_vb.add_theme_constant_override("separation", 3)
	c_vb.add_child(arch_vb)

	var arch_hb := HBoxContainer.new()
	arch_vb.add_child(arch_hb)
	var arch_t := Label.new()
	arch_t.text = "CORE ARCHIVE SYNC"
	arch_t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ThemePalette.style_mono_label(arch_t, 8, ThemePalette.TEXT_MUTED, true)
	arch_hb.add_child(arch_t)
	_archive_pct_lbl = Label.new()
	_archive_pct_lbl.text = "00.0%"
	ThemePalette.style_mono_label(_archive_pct_lbl, 8, ThemePalette.INDUSTRIAL_WHITE, true)
	arch_hb.add_child(_archive_pct_lbl)

	_archive_bar = GraphicChrome.make_hatch_progress_bar(0.2, ThemePalette.SIGNAL_ORANGE, 7.0)
	arch_vb.add_child(_archive_bar)

	# 6. Bottom Contiguous Architectural Telemetry Footer Rail (52px tall!)
	var bot_hb := HBoxContainer.new()
	bot_hb.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bot_hb.offset_left = 54
	bot_hb.offset_right = -20
	bot_hb.offset_top = -48
	bot_hb.offset_bottom = -4
	bot_hb.add_theme_constant_override("separation", 16)
	bot_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	add_child(bot_hb)

	# Module A: Split-Flap Odometer SCRIP Counter (XCR1 motif!)
	var scrip_hb := HBoxContainer.new()
	scrip_hb.add_theme_constant_override("separation", 7)
	scrip_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	bot_hb.add_child(scrip_hb)
	var scrip_lbl_v := VBoxContainer.new()
	scrip_lbl_v.alignment = BoxContainer.ALIGNMENT_CENTER
	scrip_lbl_v.add_theme_constant_override("separation", 0)
	var sc_t := Label.new()
	sc_t.text = "SCRIP"
	ThemePalette.style_mono_label(sc_t, 8, ThemePalette.SIGNAL_ORANGE, true)
	scrip_lbl_v.add_child(sc_t)
	var sc_u := Label.new()
	sc_u.text = "CRDT"
	ThemePalette.style_mono_label(sc_u, 7, ThemePalette.TEXT_FAINT)
	scrip_lbl_v.add_child(sc_u)
	scrip_hb.add_child(scrip_lbl_v)
	_scrip_odo = GraphicChrome.make_odometer_counter(0, 4, true, 18.0, 26.0, ThemePalette.BONE_WHITE, ThemePalette.SIGNAL_VOLT)
	scrip_hb.add_child(_scrip_odo)

	bot_hb.add_child(_make_vbar())

	# Module B: Split-Flap Odometer SCRAP Counter
	var scrap_hb := HBoxContainer.new()
	scrap_hb.add_theme_constant_override("separation", 7)
	scrap_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	bot_hb.add_child(scrap_hb)
	var scrap_lbl_v := VBoxContainer.new()
	scrap_lbl_v.alignment = BoxContainer.ALIGNMENT_CENTER
	scrap_lbl_v.add_theme_constant_override("separation", 0)
	var sr_t := Label.new()
	sr_t.text = "SCRAP"
	ThemePalette.style_mono_label(sr_t, 8, ThemePalette.INDUSTRIAL_WHITE, true)
	scrap_lbl_v.add_child(sr_t)
	var sr_u := Label.new()
	sr_u.text = "SLVG"
	ThemePalette.style_mono_label(sr_u, 7, ThemePalette.TEXT_FAINT)
	scrap_lbl_v.add_child(sr_u)
	scrap_hb.add_child(scrap_lbl_v)
	_scrap_odo = GraphicChrome.make_odometer_counter(0, 4, false, 18.0, 26.0, ThemePalette.INDUSTRIAL_WHITE, ThemePalette.INDUSTRIAL_WHITE)
	scrap_hb.add_child(_scrap_odo)

	bot_hb.add_child(_make_vbar())

	# Module C: Archive & Holo Counts
	var meta_col := VBoxContainer.new()
	meta_col.alignment = BoxContainer.ALIGNMENT_CENTER
	meta_col.add_theme_constant_override("separation", 1)
	bot_hb.add_child(meta_col)
	_archive_lbl = Label.new()
	ThemePalette.style_mono_label(_archive_lbl, 10, ThemePalette.INDUSTRIAL_WHITE, true)
	meta_col.add_child(_archive_lbl)
	_holo_lbl = Label.new()
	ThemePalette.style_mono_label(_holo_lbl, 9, ThemePalette.SIGNAL_VOLT, true)
	meta_col.add_child(_holo_lbl)

	var bot_sp := Control.new()
	bot_sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bot_hb.add_child(bot_sp)

	# Module D: Active Wardeck Boarding Pass Manifest + 2D Data-Matrix Stamp
	var deck_col := VBoxContainer.new()
	deck_col.alignment = BoxContainer.ALIGNMENT_CENTER
	deck_col.add_theme_constant_override("separation", 1)
	bot_hb.add_child(deck_col)
	_deck_lbl = Label.new()
	_deck_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	ThemePalette.style_header_label(_deck_lbl, 15, ThemePalette.INDUSTRIAL_WHITE)
	deck_col.add_child(_deck_lbl)
	_deck_meta_lbl = Label.new()
	_deck_meta_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	ThemePalette.style_mono_label(_deck_meta_lbl, 8, ThemePalette.TEXT_MUTED, true)
	deck_col.add_child(_deck_meta_lbl)

	bot_hb.add_child(GraphicChrome.make_data_matrix("JM_VSP_2389_HUB", ThemePalette.INDUSTRIAL_WHITE * Color(1, 1, 1, 0.85), 32.0))


func _make_vbar() -> ColorRect:
	var v := ColorRect.new()
	v.custom_minimum_size = Vector2(1, 28)
	v.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	v.color = ThemePalette.LINE_CRISP
	return v


func _make_command_slab(idx_txt: String, title_txt: String, sub_txt: String, accent: Color, is_hero: bool, right_widget: Control, cb: Callable) -> Button:
	var btn := Button.new()
	btn.custom_minimum_size = Vector2(420, 54 if is_hero else 47)
	btn.text = ""
	if is_hero:
		ThemePalette.apply_solid_cta_button(btn, accent)
	else:
		var norm := StyleBoxFlat.new()
		norm.bg_color = Color(0.036, 0.048, 0.060, 0.94)
		norm.border_color = accent * Color(1, 1, 1, 0.52)
		norm.set_border_width_all(1)
		norm.border_width_left = 4
		norm.border_width_bottom = 3
		norm.set_content_margin_all(0)
		var hov := norm.duplicate()
		hov.bg_color = accent
		hov.border_color = accent
		btn.add_theme_stylebox_override("normal", norm)
		btn.add_theme_stylebox_override("hover", hov)
		btn.add_theme_stylebox_override("pressed", hov)

	var pad := MarginContainer.new()
	pad.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	pad.add_theme_constant_override("margin_left", 12)
	pad.add_theme_constant_override("margin_right", 12)
	pad.add_theme_constant_override("margin_top", 6)
	pad.add_theme_constant_override("margin_bottom", 8)
	pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(pad)

	var hb := HBoxContainer.new()
	hb.alignment = BoxContainer.ALIGNMENT_CENTER
	hb.add_theme_constant_override("separation", 12)
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pad.add_child(hb)

	var norm_ink := ThemePalette.BG_CARBON if is_hero else ThemePalette.INDUSTRIAL_WHITE
	var sub_ink := Color(0.04, 0.04, 0.05, 0.86) if is_hero else ThemePalette.TEXT_MUTED
	var idx_ink := ThemePalette.BG_CARBON if is_hero else accent

	var idx_l := Label.new()
	idx_l.text = idx_txt
	idx_l.custom_minimum_size = Vector2(30, 0)
	idx_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	idx_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ThemePalette.style_title_label(idx_l, 26, idx_ink)
	idx_l.remove_theme_color_override("font_shadow_color")
	hb.add_child(idx_l)

	var sep := ColorRect.new()
	sep.custom_minimum_size = Vector2(1, 32)
	sep.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sep.color = Color(0, 0, 0, 0.25) if is_hero else ThemePalette.LINE_CRISP
	sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.add_child(sep)

	var tvb := VBoxContainer.new()
	tvb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tvb.alignment = BoxContainer.ALIGNMENT_CENTER
	tvb.add_theme_constant_override("separation", 1)
	tvb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.add_child(tvb)

	var tl := Label.new()
	tl.text = title_txt
	tl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ThemePalette.style_header_label(tl, 20 if is_hero else 17, norm_ink)
	tvb.add_child(tl)

	var sl := Label.new()
	sl.text = sub_txt
	sl.clip_text = true
	sl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	sl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ThemePalette.style_mono_label(sl, 8, sub_ink, is_hero)
	tvb.add_child(sl)

	if right_widget != null:
		hb.add_child(right_widget)
	elif is_hero:
		hb.add_child(GraphicChrome.make_dot_chevrons(3, ThemePalette.BG_CARBON, 14.0, 1))

	var lum := accent.r * 0.299 + accent.g * 0.587 + accent.b * 0.114
	var hov_ink := ThemePalette.BG_CARBON if (is_hero or lum > 0.42) else Color.WHITE
	btn.mouse_entered.connect(func():
		idx_l.add_theme_color_override("font_color", hov_ink)
		tl.add_theme_color_override("font_color", hov_ink)
		sl.add_theme_color_override("font_color", Color(hov_ink.r, hov_ink.g, hov_ink.b, 0.80))
		sep.color = Color(hov_ink.r, hov_ink.g, hov_ink.b, 0.28)
	)
	btn.mouse_exited.connect(func():
		idx_l.add_theme_color_override("font_color", idx_ink)
		tl.add_theme_color_override("font_color", norm_ink)
		sl.add_theme_color_override("font_color", sub_ink)
		sep.color = Color(0, 0, 0, 0.25) if is_hero else ThemePalette.LINE_CRISP
	)
	btn.pressed.connect(func():
		NoirAudio.play_sfx("click")
		cb.call()
	)
	return btn


func _sync_mute_visual(muted: bool) -> void:
	_mute_dot.color = ThemePalette.SIGNAL_RED if muted else ThemePalette.SIGNAL_VOLT
	var lbl := _mute_btn.find_child("MuteLbl", true, false) as Label
	if lbl != null:
		lbl.text = "AUDIO // OFF" if muted else "AUDIO // ON"


func _on_name_changed(new_name: String) -> void:
	var clean := new_name.strip_edges()
	if clean != "":
		ProfileStore.data["commander_name"] = clean
		ProfileStore.save_profile()


func refresh() -> void:
	ProfileStore.ensure_loaded()
	_name_edit.text = str(ProfileStore.data.get("commander_name", "Commander"))
	var scrip := int(ProfileStore.data.get("scrip", 0))
	var scrap := int(ProfileStore.data.get("scrap", 0))
	var packs: int = ProfileStore.data.get("unopened_packs", []).size()
	var prog := ProfileStore.get_collection_progress()
	var owned_cnt := int(prog["owned"])
	var total_cnt := maxi(1, int(prog["total"]))
	var foil_total := 0
	for v in ProfileStore.data.get("owned_foils", {}).values():
		if int(v) > 0:
			foil_total += 1

	_scrip_odo.set_meta("odo_val", scrip)
	_scrip_odo.queue_redraw()
	_scrap_odo.set_meta("odo_val", scrap)
	_scrap_odo.queue_redraw()
	_archive_lbl.text = "ARCHIVE %03d / %03d" % [owned_cnt, total_cnt]
	_holo_lbl.text = "★ SUNPILLAR HOLO: %02d" % foil_total

	var pct := float(owned_cnt) / float(total_cnt)
	_archive_pct_lbl.text = "%.1f%%" % (pct * 100.0)
	_archive_bar.set_meta("prog_ratio", pct)
	_archive_bar.queue_redraw()

	_pack_badge_lbl.text = "%02d READY" % packs if packs > 0 else "SHOP"
	var pbsb: StyleBoxFlat = _pack_badge_panel.get_theme_stylebox("panel").duplicate()
	pbsb.bg_color = ThemePalette.SIGNAL_ORANGE if packs > 0 else ThemePalette.GRAPHITE_SURFACE
	_pack_badge_panel.add_theme_stylebox_override("panel", pbsb)
	_pack_badge_lbl.add_theme_color_override("font_color", ThemePalette.BG_CARBON if packs > 0 else ThemePalette.TEXT_MUTED)

	if _tut_badge_lbl != null and _tut_badge_panel != null:
		var tut_done := bool(ProfileStore.data.get("tutorial_completed", false))
		_tut_badge_lbl.text = "DONE" if tut_done else "START"
		var tbsb: StyleBoxFlat = _tut_badge_panel.get_theme_stylebox("panel").duplicate()
		tbsb.bg_color = ThemePalette.GRAPHITE_SURFACE if tut_done else ThemePalette.INDUSTRIAL_WHITE
		_tut_badge_panel.add_theme_stylebox_override("panel", tbsb)
		_tut_badge_lbl.add_theme_color_override("font_color", ThemePalette.TEXT_MUTED if tut_done else ThemePalette.BG_CARBON)

	if _adv_tut_badge_lbl != null and _adv_tut_badge_panel != null:
		var adv_done := bool(ProfileStore.data.get("tutorial_advanced_completed", false))
		_adv_tut_badge_lbl.text = "DONE" if adv_done else "OPS 02"
		var atbsb: StyleBoxFlat = _adv_tut_badge_panel.get_theme_stylebox("panel").duplicate()
		atbsb.bg_color = ThemePalette.GRAPHITE_SURFACE if adv_done else ThemePalette.SIGNAL_CYAN
		_adv_tut_badge_panel.add_theme_stylebox_override("panel", atbsb)
		_adv_tut_badge_lbl.add_theme_color_override("font_color", ThemePalette.TEXT_MUTED if adv_done else ThemePalette.BG_CARBON)

	var active := ProfileStore.get_active_deck()
	var val := WardeckValidator.validate(active, CardDB, 200)
	var facs: Array = active.get("factions", [])
	var pts := int(val["stats"]["points"])
	_deck_badge_lbl.text = "%03d/200P" % pts
	_deck_lbl.text = "ACTIVE // %s" % str(active.get("name", "None")).to_upper()
	_deck_meta_lbl.text = "%s  ·  %03d/200 PTS  ·  %s" % [
		"+".join(facs).to_upper(), pts, "LEGAL" if val["valid"] else "REVIEW"
	]

	for ch in _contracts_box.get_children():
		ch.queue_free()
	var contracts: Array = ProfileStore.data.get("contracts", [])
	_contracts_count_lbl.text = "%02d" % contracts.size()
	for ci in range(contracts.size()):
		var c: Dictionary = contracts[ci]
		var done := bool(c.get("done", false))
		var row := PanelContainer.new()
		var rsb := StyleBoxFlat.new()
		rsb.bg_color = Color(0.045, 0.058, 0.068, 0.90) if not done else Color(0.03, 0.04, 0.048, 0.65)
		rsb.border_color = (ThemePalette.SIGNAL_VOLT if done else ThemePalette.LINE_CRISP)
		rsb.set_border_width_all(1)
		rsb.border_width_left = 3
		rsb.content_margin_left = 7
		rsb.content_margin_right = 7
		rsb.content_margin_top = 4
		rsb.content_margin_bottom = 4
		row.add_theme_stylebox_override("panel", rsb)
		_contracts_box.add_child(row)

		var hb := HBoxContainer.new()
		hb.add_theme_constant_override("separation", 7)
		hb.alignment = BoxContainer.ALIGNMENT_CENTER
		row.add_child(hb)

		var sq := ColorRect.new()
		sq.custom_minimum_size = Vector2(7, 7)
		sq.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		sq.color = ThemePalette.SIGNAL_VOLT if done else ThemePalette.SIGNAL_AMBER
		hb.add_child(sq)

		var lbl := Label.new()
		lbl.text = str(c["title"]).to_upper()
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lbl.clip_text = true
		lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		ThemePalette.style_mono_label(lbl, 9, ThemePalette.TEXT_FAINT if done else ThemePalette.INDUSTRIAL_WHITE, not done)
		hb.add_child(lbl)

		var rew := Label.new()
		rew.text = "+%03d" % int(c["reward"])
		ThemePalette.style_mono_label(rew, 9, ThemePalette.TEXT_FAINT if done else ThemePalette.SIGNAL_VOLT, true)
		hb.add_child(rew)
