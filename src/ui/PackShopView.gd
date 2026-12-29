class_name PackShopView
extends Control

## Grimdark Jungle-Platoon Field-Requisition Unboxing Theater (fits 1280x720+).
## Act I:   15-lb waterproof foil ordnance pouch slams onto wet steel deck in pouring monsoon rain.
##          Drag across the stenciled ordnance strip to physically shear it open 1:1 (or click / SPACE).
## Act II:  Heavy waxed dossiers slap flat onto the steel deck; hovering any face-down card triggers
##          gritty military recon scanlines & radar drones (slate / oxidized amber / crimson-amber lock).
## Act III: Stiff industrial reveals — dry cardstock flip, breech-lock brass Rare, and Monsoon Strike
##          blackout + lightning + overhead smoked tungsten floodlight + rising embers for Foil/Epic!
## Act IV:  Molten-amber welding salvage tracers to SCRAP, click-to-inspect 3D Foil modal, NEXT DROP.

signal back_requested()
signal find_missing_requested()

enum StageMode {
	PEDESTAL = 0,
	UNSEALING = 1,
	REVEALING = 2,
	COMPLETE = 3,
}

var _mode: StageMode = StageMode.PEDESTAL
var _selected_pack_id: String = "supply_drop"
var _scrip_lbl: Label
var _shards := GraphicChrome.ShardCounter.new()
var _find_missing := Button.new()
var _batch_shards := {}
var _scrap_lbl: Label
var _scrip_odo: Control
var _scrap_odo: Control
var _spec_name_lbl: Label
var _spec_sub_lbl: Label
var _spec_cnt_lbl: Label
var _spec_price_lbl: Label
var _slot_header: Label
var _slot_rows: Dictionary = {}
var _guarantee: Label
var _first_copy := Label.new()
var _displayed_scrap: int = 0
var _left_panel: PanelContainer
var _theater_panel: PanelContainer
var _stage_area: Control
var _mat_bg: Control
var _spotlight_rect: ColorRect
var _pack_tear: PackTearStage
var _pedestal_caption: Label
var _pedestal_sub: Label
var _bg_vfx_layer: Control
var _card_layer: Control
var _vfx_layer: Control
var _reveal_status: Label
var _action_btn: Button
var _open_free_btn: Button
var _buy_open_btn: Button
var _flash_rect: ColorRect
var _inspect_modal: CardInspectModal
var _pack_btns: Dictionary = {}

var _revealed_widgets: Array[ParallaxCardStage] = []
var _pulled_items: Array = []
var _flipped_count: int = 0
var _batch_foil_hits: int = 0
var _batch_epic_hits: int = 0
var _batch_scrap_total: int = 0
var _pending_pack_res: Dictionary = {}
var _last_stage_size: Vector2 = Vector2.ZERO
var _dealing_active: bool = false

# Live Grimdark Monsoon Atmosphere & Procedural VFX State (100% WebGL2-safe CanvasItem _draw!)
var _time: float = 0.0
var _armed_at: float = 0.30
var _shake_amp: float = 0.0
var _spotlight_target: float = 0.0
var _spotlight_alpha: float = 0.0
var _lightning_alpha: float = 0.0
var _particles: Array[Dictionary] = []
var _embers: Array[Dictionary] = []
var _smoke_plumes: Array[Dictionary] = []
var _brackets: Array[Dictionary] = []
var _pillars: Array[Dictionary] = []
var _scrap_orbs: Array[Dictionary] = []
var _rain_drops: Array[Dictionary] = []
var _mist_wisps: Array[Dictionary] = []
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_init_monsoon_atmosphere()
	_build_ui()
	ProfileStore.profile_changed.connect(refresh)
	refresh()
	_enter_pedestal_mode(true)


func _init_monsoon_atmosphere() -> void:
	_rain_drops.clear()
	for _i in range(44):
		_rain_drops.append({
			"x": _rng.randf_range(-40.0, 1080.0),
			"y": _rng.randf_range(0.0, 620.0),
			"len": _rng.randf_range(16.0, 34.0),
			"spd": _rng.randf_range(460.0, 720.0),
			"alpha": _rng.randf_range(0.07, 0.17),
		})
	_mist_wisps.clear()
	for _j in range(9):
		_mist_wisps.append({
			"x": _rng.randf_range(0.0, 1020.0),
			"y": _rng.randf_range(80.0, 560.0),
			"w": _rng.randf_range(180.0, 360.0),
			"h": _rng.randf_range(34.0, 76.0),
			"spd": _rng.randf_range(10.0, 24.0),
			"alpha": _rng.randf_range(0.04, 0.09),
		})


func _build_ui() -> void:
	# Atmospheric dimmed key art backdrop
	var key_tex := CardDB.get_ui_art("title_keyart")
	if key_tex != null:
		var bg := TextureRect.new()
		bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		bg.texture = key_tex
		bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		bg.modulate = Color(0.16, 0.19, 0.22, 1.0)
		add_child(bg)
	else:
		var bg0 := ColorRect.new()
		bg0.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		bg0.color = ThemePalette.BG_VOID
		add_child(bg0)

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

	# Top Telemetry Header Bar
	var top_hb := HBoxContainer.new()
	top_hb.add_theme_constant_override("separation", 12)
	top_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	root_vb.add_child(top_hb)

	var back_btn := Button.new()
	back_btn.text = "← HUB"
	back_btn.custom_minimum_size = Vector2(74, 34)
	ThemePalette.apply_button_theme(back_btn, ThemePalette.BONE_WHITE)
	back_btn.pressed.connect(func():
		NoirAudio.play_sfx("click")
		back_requested.emit()
	)
	top_hb.add_child(back_btn)

	var hdr_box := GraphicChrome.make_index_header("03", "SUPPLY REQUISITION", "ORBITAL FOIL DROPS", ThemePalette.SIGNAL_VOLT, ThemePalette.SIGNAL_VOLT)
	hdr_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_hb.add_child(hdr_box)

	ThemePalette.apply_button_theme(_find_missing, ThemePalette.SIGNAL_VOLT)
	_find_missing.add_theme_font_size_override("font_size", 11)
	_find_missing.pressed.connect(func():
		if _find_missing.visible and not _inspect_modal.visible:
			NoirAudio.play_sfx("click")
			find_missing_requested.emit()
	)
	top_hb.add_child(_find_missing)
	top_hb.add_child(_shards)

	# Split-Flap Odometer SCRIP Display (XCR1 motif!)
	var sc_hb := HBoxContainer.new()
	sc_hb.add_theme_constant_override("separation", 6)
	sc_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	top_hb.add_child(sc_hb)
	_scrip_lbl = Label.new()
	_scrip_lbl.text = "SCRIP"
	ThemePalette.style_mono_label(_scrip_lbl, 8, ThemePalette.SIGNAL_VOLT, true)
	sc_hb.add_child(_scrip_lbl)
	_scrip_odo = GraphicChrome.make_odometer_counter(0, 4, true, 16.0, 26.0, ThemePalette.BONE_WHITE, ThemePalette.SIGNAL_VOLT)
	sc_hb.add_child(_scrip_odo)

	# Split-Flap Odometer SCRAP Display (Monochrome Industrial White — zero cyan clash!)
	var sr_hb := HBoxContainer.new()
	sr_hb.add_theme_constant_override("separation", 6)
	sr_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	top_hb.add_child(sr_hb)
	_scrap_lbl = Label.new()
	_scrap_lbl.text = "FOIL SCRAP"
	ThemePalette.style_mono_label(_scrap_lbl, 8, ThemePalette.BONE_WHITE, true)
	sr_hb.add_child(_scrap_lbl)
	_scrap_odo = GraphicChrome.make_odometer_counter(0, 4, false, 16.0, 26.0, ThemePalette.BONE_WHITE, ThemePalette.BONE_WHITE)
	sr_hb.add_child(_scrap_odo)

	top_hb.add_child(GraphicChrome.make_data_matrix("REQ_CHAMBER_09", ThemePalette.BONE_WHITE * Color(1, 1, 1, 0.85), 26.0))

	# Main Split: Left Manifest Rail (276px) | Right Full Unboxing Theater
	var body_hb := HBoxContainer.new()
	body_hb.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body_hb.add_theme_constant_override("separation", 12)
	root_vb.add_child(body_hb)

	# LEFT: Requisition Catalog Rail (neutral forged steel perimeter — zero neon rainbow borders!)
	_left_panel = PanelContainer.new()
	_left_panel.custom_minimum_size = Vector2(276, 0)
	var lp_sb := ThemePalette.make_panel_style(Color(0.044, 0.048, 0.052, 0.95), ThemePalette.LINE_BRIGHT, 1, 0, 11)
	lp_sb.border_width_top = 3
	lp_sb.border_width_bottom = 3
	_left_panel.add_theme_stylebox_override("panel", lp_sb)
	body_hb.add_child(_left_panel)

	var lvb := VBoxContainer.new()
	lvb.add_theme_constant_override("separation", 6)
	_left_panel.add_child(lvb)

	var cat_hdr_hb := HBoxContainer.new()
	cat_hdr_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	lvb.add_child(cat_hdr_hb)
	var cat_c := Label.new()
	cat_c.text = "R/01"
	ThemePalette.style_mono_label(cat_c, 8, ThemePalette.SIGNAL_VOLT, true)
	cat_hdr_hb.add_child(cat_c)
	var cat_hdr := Label.new()
	cat_hdr.text = " REQUISITION MANIFEST"
	cat_hdr.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ThemePalette.style_expanded_label(cat_hdr, 8, ThemePalette.BONE_WHITE, true)
	cat_hdr_hb.add_child(cat_hdr)
	var cat_n := Label.new()
	cat_n.text = "%02d" % ProfileStore.PACK_CATALOG.size()
	ThemePalette.style_mono_label(cat_n, 8, ThemePalette.TEXT_MUTED, true)
	cat_hdr_hb.add_child(cat_n)

	lvb.add_child(GraphicChrome.make_ruler_strip(ThemePalette.SIGNAL_VOLT, 8.0, -1.0, false))

	var cat_list := VBoxContainer.new()
	cat_list.add_theme_constant_override("separation", 4)
	lvb.add_child(cat_list)

	var pack_idx := 1
	for p in ProfileStore.PACK_CATALOG:
		var pid := str(p["id"])
		var b := Button.new()
		b.text = "%02d  %s  [%d · %dS]" % [pack_idx, _short_pack_name(p), int(p["count"]), int(p["price"])]
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.custom_minimum_size = Vector2(0, 32)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ThemePalette.apply_button_theme(b, Color(str(p["accent"])))
		b.add_theme_font_size_override("font_size", 11)
		b.pressed.connect(func():
			NoirAudio.play_sfx("click")
			_selected_pack_id = pid
			_refresh_catalog_highlights()
			_enter_pedestal_mode(true)
		)
		_pack_btns[pid] = b
		cat_list.add_child(b)
		pack_idx += 1

	# Selected pack details
	var spec_card := PanelContainer.new()
	spec_card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var sc_sb := StyleBoxFlat.new()
	sc_sb.bg_color = Color(0.022, 0.030, 0.038, 0.96)
	sc_sb.border_color = ThemePalette.LINE_CRISP
	sc_sb.set_border_width_all(1)
	sc_sb.border_width_left = 3
	sc_sb.set_content_margin_all(9)
	spec_card.add_theme_stylebox_override("panel", sc_sb)
	lvb.add_child(spec_card)

	var svb := VBoxContainer.new()
	svb.add_theme_constant_override("separation", 5)
	spec_card.add_child(svb)

	var s_top := HBoxContainer.new()
	s_top.alignment = BoxContainer.ALIGNMENT_CENTER
	svb.add_child(s_top)
	var s_tag := Label.new()
	s_tag.text = "CRATE // SPEC"
	s_tag.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ThemePalette.style_mono_label(s_tag, 8, ThemePalette.SIGNAL_VOLT, true)
	s_top.add_child(s_tag)
	s_top.add_child(GraphicChrome.make_signal_barcode("CRATE_SPEC_09", ThemePalette.BONE_WHITE * Color(1, 1, 1, 0.55), 54.0, 11.0))

	_spec_name_lbl = Label.new()
	_spec_name_lbl.text = "SUPPLY DROP"
	_spec_name_lbl.clip_text = true
	_spec_name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	ThemePalette.style_header_label(_spec_name_lbl, 16, ThemePalette.BONE_WHITE)
	svb.add_child(_spec_name_lbl)

	_spec_sub_lbl = Label.new()
	_spec_sub_lbl.text = "Core mixed orbital requisition"
	_spec_sub_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ThemePalette.style_grotesk_label(_spec_sub_lbl, 10, ThemePalette.TEXT_MUTED)
	svb.add_child(_spec_sub_lbl)

	var odds := GridContainer.new()
	odds.columns = 3
	odds.add_theme_constant_override("h_separation", 8)
	odds.add_theme_constant_override("v_separation", 2)
	svb.add_child(odds)
	_odds_cell(odds, "PER CARD", ThemePalette.TEXT_MUTED)
	_slot_header = _odds_cell(odds, "", ThemePalette.TEXT_MUTED, true)
	_odds_cell(odds, "FINAL", ThemePalette.TEXT_MUTED, true)
	for rarity: String in ProfileStore.MIXED_ODDS:
		_odds_cell(odds, rarity.to_upper(), ThemePalette.rarity_color(rarity))
		_slot_rows[rarity] = [
			_odds_cell(odds, "", ThemePalette.BONE_WHITE, true),
			_odds_cell(odds, "", ThemePalette.BONE_WHITE, true),
		]

	ThemePalette.style_mono_label(_first_copy, 10, ThemePalette.SIGNAL_CYAN, true)
	_first_copy.mouse_filter = Control.MOUSE_FILTER_STOP
	_first_copy.tooltip_text = "Chance that your next pack of this type contains at least one card you do not own. A new finish of a card you own does not count."
	svb.add_child(_first_copy)

	var sp_flex := Control.new()
	sp_flex.size_flags_vertical = Control.SIZE_EXPAND_FILL
	svb.add_child(sp_flex)

	var sm_hb := HBoxContainer.new()
	sm_hb.add_theme_constant_override("separation", 6)
	svb.add_child(sm_hb)

	var c1 := PanelContainer.new()
	c1.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c1.add_theme_stylebox_override("panel", ThemePalette.make_panel_style(Color(0.034, 0.044, 0.054, 0.96), ThemePalette.LINE_FAINT, 1, 0, 5))
	sm_hb.add_child(c1)
	var c1_v := VBoxContainer.new()
	c1_v.add_theme_constant_override("separation", 0)
	c1.add_child(c1_v)
	var c1_t := Label.new()
	c1_t.text = "ASSETS"
	ThemePalette.style_mono_label(c1_t, 7, ThemePalette.TEXT_FAINT, true)
	c1_v.add_child(c1_t)
	_spec_cnt_lbl = Label.new()
	_spec_cnt_lbl.text = "05 CARDS"
	ThemePalette.style_mono_label(_spec_cnt_lbl, 10, ThemePalette.SIGNAL_VOLT, true)
	c1_v.add_child(_spec_cnt_lbl)

	var c2 := PanelContainer.new()
	c2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c2.add_theme_stylebox_override("panel", ThemePalette.make_panel_style(Color(0.034, 0.044, 0.054, 0.96), ThemePalette.LINE_FAINT, 1, 0, 5))
	sm_hb.add_child(c2)
	var c2_v := VBoxContainer.new()
	c2_v.add_theme_constant_override("separation", 0)
	c2.add_child(c2_v)
	var c2_t := Label.new()
	c2_t.text = "UNIT COST"
	ThemePalette.style_mono_label(c2_t, 7, ThemePalette.TEXT_FAINT, true)
	c2_v.add_child(c2_t)
	_spec_price_lbl = Label.new()
	_spec_price_lbl.text = "%d SCRIP" % ProfileStore.PACK_PRICE_SCRIP
	ThemePalette.style_mono_label(_spec_price_lbl, 10, ThemePalette.SIGNAL_VOLT, true)
	c2_v.add_child(_spec_price_lbl)

	_guarantee = Label.new()
	ThemePalette.style_mono_label(_guarantee, 9, ThemePalette.TEXT_MUTED)
	svb.add_child(_guarantee)

	_open_free_btn = Button.new()
	_open_free_btn.text = "RIP FREE DROP"
	_open_free_btn.clip_text = true
	_open_free_btn.custom_minimum_size = Vector2(0, 42)
	ThemePalette.apply_solid_cta_button(_open_free_btn, ThemePalette.SIGNAL_VOLT)
	_open_free_btn.pressed.connect(func(): _open_pack(_free_pack_id(), true))
	lvb.add_child(_open_free_btn)

	_buy_open_btn = Button.new()
	_buy_open_btn.text = "RIP PACK (%d SCRIP)" % ProfileStore.PACK_PRICE_SCRIP
	_buy_open_btn.clip_text = true
	_buy_open_btn.custom_minimum_size = Vector2(0, 38)
	ThemePalette.apply_button_theme(_buy_open_btn, ThemePalette.BONE_WHITE)
	_buy_open_btn.pressed.connect(func(): _open_pack(_selected_pack_id, false))
	lvb.add_child(_buy_open_btn)

	# RIGHT: Dedicated Full-Stage Unboxing Theater (calm forged steel frame!)
	_theater_panel = PanelContainer.new()
	_theater_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_theater_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var tp_sb := ThemePalette.make_panel_style(Color(0.038, 0.042, 0.046, 0.95), ThemePalette.LINE_BRIGHT, 1, 0, 12)
	tp_sb.border_width_top = 3
	tp_sb.border_width_bottom = 3
	_theater_panel.add_theme_stylebox_override("panel", tp_sb)
	body_hb.add_child(_theater_panel)

	var rvb := VBoxContainer.new()
	rvb.add_theme_constant_override("separation", 7)
	_theater_panel.add_child(rvb)

	# Strictly locked 34px header height + fixed 204px action slot -> ZERO layout shift when button toggles!
	var rhb := HBoxContainer.new()
	rhb.custom_minimum_size = Vector2(0, 34)
	rhb.add_theme_constant_override("separation", 10)
	rhb.alignment = BoxContainer.ALIGNMENT_CENTER
	rvb.add_child(rhb)

	var live_p := PanelContainer.new()
	var lvsb := StyleBoxFlat.new()
	lvsb.bg_color = ThemePalette.SIGNAL_VOLT
	lvsb.content_margin_left = 6
	lvsb.content_margin_right = 6
	lvsb.content_margin_top = 2
	lvsb.content_margin_bottom = 2
	live_p.add_theme_stylebox_override("panel", lvsb)
	rhb.add_child(live_p)
	var live_l := Label.new()
	live_l.text = "● BAY 09"
	ThemePalette.style_mono_label(live_l, 8, ThemePalette.BG_CARBON, true)
	live_p.add_child(live_l)

	_reveal_status = Label.new()
	_reveal_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_reveal_status.clip_text = true
	_reveal_status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_reveal_status.text = "DRAG ACROSS THE FOIL SEAL TO SLICE OPEN — OR CLICK / PRESS SPACE"
	ThemePalette.style_mono_label(_reveal_status, 10, ThemePalette.BONE_WHITE, true)
	rhb.add_child(_reveal_status)

	var action_slot := Control.new()
	action_slot.custom_minimum_size = Vector2(204, 34)
	action_slot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	rhb.add_child(action_slot)

	_action_btn = Button.new()
	_action_btn.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_action_btn.text = "QUICK SLICE [SPACE]"
	_action_btn.clip_text = true
	ThemePalette.apply_solid_cta_button(_action_btn, ThemePalette.SIGNAL_VOLT)
	_action_btn.pressed.connect(_on_primary_stage_action)
	action_slot.add_child(_action_btn)

	rvb.add_child(GraphicChrome.make_ruler_strip(ThemePalette.SIGNAL_VOLT, 8.0, -1.0, true))

	# Free-Positioned Unboxing Stage Area (clipped cleanly inside theater frame!)
	_stage_area = Control.new()
	_stage_area.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stage_area.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_stage_area.clip_contents = true
	_stage_area.resized.connect(_layout_stage_elements)
	rvb.add_child(_stage_area)

	# 1. Tactical Drop-Chamber Reticle Mat Background
	_mat_bg = Control.new()
	_mat_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_mat_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mat_bg.draw.connect(_draw_tactical_mat)
	_stage_area.add_child(_mat_bg)

	# 2. Hero-Moment Spotlight Dimming Vignette
	_spotlight_rect = ColorRect.new()
	_spotlight_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_spotlight_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_spotlight_rect.color = Color(0.01, 0.015, 0.025, 0.0)
	_stage_area.add_child(_spotlight_rect)

	# 2b. Volumetric Feathered Sunpillar Light Pillars (BEHIND pack & cards — never obscures card art!)
	_bg_vfx_layer = Control.new()
	_bg_vfx_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_bg_vfx_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bg_vfx_layer.draw.connect(_draw_bg_vfx_layer)
	_stage_area.add_child(_bg_vfx_layer)

	# 3. Interactive Center Foil Ordnance Pouch (Act I)
	_pack_tear = PackTearStage.new()
	_pack_tear.tear_completed.connect(_on_pack_tear_completed)
	_pack_tear.pack_slammed.connect(_on_pack_slammed)
	_pack_tear.tear_progress_changed.connect(_on_pack_tear_progress)
	_stage_area.add_child(_pack_tear)

	_pedestal_caption = Label.new()
	_pedestal_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pedestal_caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ThemePalette.style_title_label(_pedestal_caption, 26, ThemePalette.BONE_WHITE)
	_stage_area.add_child(_pedestal_caption)

	_pedestal_sub = Label.new()
	_pedestal_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pedestal_sub.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ThemePalette.style_mono_label(_pedestal_sub, 11, ThemePalette.TEXT_MUTED)
	_stage_area.add_child(_pedestal_sub)

	# 4. Fanned Arc Card Reveal Layer (Act II & III)
	_card_layer = Control.new()
	_card_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_card_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card_layer.clip_contents = false
	_stage_area.add_child(_card_layer)

	# 5. Live Volumetric Light Pillars, Shockwave Rings, Sparks & Scrap Ribbons Overlay
	_vfx_layer = Control.new()
	_vfx_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_vfx_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_vfx_layer.z_index = 40
	_vfx_layer.draw.connect(_draw_vfx_layer)
	_stage_area.add_child(_vfx_layer)

	var tip_bar := PanelContainer.new()
	var tb_sb := StyleBoxFlat.new()
	tb_sb.bg_color = Color(0.020, 0.028, 0.036, 0.96)
	tb_sb.border_color = ThemePalette.LINE_CRISP
	tb_sb.set_border_width_all(1)
	tb_sb.content_margin_left = 10
	tb_sb.content_margin_right = 10
	tb_sb.content_margin_top = 4
	tb_sb.content_margin_bottom = 4
	tip_bar.add_theme_stylebox_override("panel", tb_sb)
	rvb.add_child(tip_bar)

	var tip_hb := HBoxContainer.new()
	tip_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	tip_hb.add_theme_constant_override("separation", 14)
	tip_bar.add_child(tip_hb)
	for pair in [
		["DRAG", "SLICE ORDNANCE SEAL"],
		["HOVER", "RARITY RADAR TELLS"],
		["LMB", "DECRYPT / 3D INSPECT"],
		["SPACE", "QUICK ACTION"],
	]:
		var khb := HBoxContainer.new()
		khb.add_theme_constant_override("separation", 5)
		khb.alignment = BoxContainer.ALIGNMENT_CENTER
		var kp := PanelContainer.new()
		var ksb := StyleBoxFlat.new()
		ksb.bg_color = ThemePalette.GRAPHITE_SURFACE
		ksb.border_color = ThemePalette.LINE_BRIGHT
		ksb.set_border_width_all(1)
		ksb.content_margin_left = 5
		ksb.content_margin_right = 5
		ksb.content_margin_top = 1
		ksb.content_margin_bottom = 1
		kp.add_theme_stylebox_override("panel", ksb)
		var kl := Label.new()
		kl.text = str(pair[0])
		ThemePalette.style_mono_label(kl, 8, ThemePalette.SIGNAL_VOLT, true)
		kp.add_child(kl)
		khb.add_child(kp)
		var dl := Label.new()
		dl.text = str(pair[1])
		ThemePalette.style_mono_label(dl, 8, ThemePalette.TEXT_MUTED)
		khb.add_child(dl)
		tip_hb.add_child(khb)

	# Fullscreen Tear / Foil Overload Flash Overlay
	_flash_rect = ColorRect.new()
	_flash_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_flash_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_flash_rect.color = Color(1.0, 0.94, 0.78, 0.0)
	add_child(_flash_rect)

	var chrome := GraphicChrome.new()
	chrome.sector_code = "REQ.CHAMBER // DROP_09 · VESPERA-IV"
	add_child(chrome)

	_inspect_modal = CardInspectModal.new()
	add_child(_inspect_modal)


func _unhandled_input(event: InputEvent) -> void:
	if _time < _armed_at:
		return
	if _inspect_modal != null and _inspect_modal.visible:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_SPACE or event.keycode == KEY_ENTER:
			_on_primary_stage_action()
			get_viewport().set_input_as_handled()


func _sync_currency_displays() -> void:
	if _scrip_odo != null:
		_scrip_odo.set_meta("odo_val", int(ProfileStore.data.get("scrip", 0)))
		_scrip_odo.queue_redraw()
	if _scrap_odo != null:
		_scrap_odo.set_meta("odo_val", _displayed_scrap)
		_scrap_odo.queue_redraw()


func _sync_shards() -> void:
	_shards.sync(ProfileStore.data.shards)
	var collection := ProfileStore.get_collection_progress()
	var count := int(collection.craftable_new)
	_find_missing.visible = count > 0
	_find_missing.text = "FIND MISSING  ·  %d READY" % count
	_find_missing.tooltip_text = "Your shards cover %d of %d missing cards. Review them in Wardeck Architect before spending." % [
		count, collection.total - collection.owned]


func refresh() -> void:
	ProfileStore.ensure_loaded()
	if _mode in [StageMode.PEDESTAL, StageMode.COMPLETE]:
		_sync_shards()
	var actual_scrap := int(ProfileStore.data.get("scrap", 0))
	if _scrap_orbs.is_empty():
		_displayed_scrap = actual_scrap
	_sync_currency_displays()
	_update_purchase_controls()
	_refresh_catalog_highlights()
	if _mode == StageMode.PEDESTAL:
		_update_pedestal_copy()


func _free_pack_id() -> String:
	var packs: Array = ProfileStore.data["unopened_packs"]
	if packs.has(_selected_pack_id):
		return _selected_pack_id
	return "" if packs.is_empty() else packs.front()


func _short_pack_name(pack: Dictionary) -> String:
	var name_text := str(pack["name"]).trim_prefix("Monsoon ").trim_prefix("House ")
	for suffix in [" Dossier", " Crate", " Pod", " Contraband", " Telemetry Box"]:
		name_text = name_text.trim_suffix(suffix)
	return name_text.to_upper()


func _update_purchase_controls() -> void:
	var busy := _mode == StageMode.UNSEALING or _mode == StageMode.REVEALING
	for btn in _pack_btns.values():
		btn.disabled = busy
	# A free mixed pack may still be available while a paid faction crate is selected.
	var free_id := _free_pack_id()
	var free_pack := ProfileStore.get_pack_info(free_id)
	_open_free_btn.disabled = busy or free_pack.is_empty()
	_open_free_btn.text = "NO FREE DROPS"
	_open_free_btn.tooltip_text = str(free_pack.get("name", ""))
	if not free_pack.is_empty():
		_open_free_btn.text = "FREE %s  (%d)" % [_short_pack_name(free_pack), ProfileStore.data["unopened_packs"].count(free_id)]
	_buy_open_btn.disabled = busy


func _odds_cell(grid: GridContainer, text: String, color: Color, numeric := false) -> Label:
	var cell := Label.new()
	cell.text = text
	cell.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT if numeric else HORIZONTAL_ALIGNMENT_LEFT
	cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ThemePalette.style_mono_label(cell, 10, color, true)
	grid.add_child(cell)
	return cell


func _refresh_odds(info: Dictionary) -> void:
	var target := str(info["faction"])
	var regular := ProfileStore.pack_odds(target, false)
	var final := ProfileStore.pack_odds(target, true)
	_slot_header.text = "SLOTS 1–%d" % (int(info["count"]) - 1)
	for rarity: String in _slot_rows:
		var row: Array = _slot_rows[rarity]
		row[0].text = "%d%%" % regular[rarity]
		row[1].text = "%d%%" % final[rarity] if final[rarity] else "—"
	var chance := ProfileStore.first_copy_chance(info)
	var percent := "%.2f%%" % (chance * 100.0)
	if chance < 1.0 and percent == "100.00%":
		percent = ">99.99%"
	_first_copy.text = "1+ NEW CARD  ·  %s PER PACK" % percent
	_guarantee.text = "GUARANTEED %s+  ·  FOIL CHANCE" % ("UNCOMMON" if final.uncommon else "RARE")
	_guarantee.mouse_filter = Control.MOUSE_FILTER_STOP
	_guarantee.tooltip_text = "Foil chance by rarity (regular / final slot)"
	for rarity: String in regular:
		_guarantee.tooltip_text += "\n%s  %d%% / %d%%" % [
			rarity.capitalize(), ProfileStore.FOIL_ODDS[rarity], ProfileStore.FINAL_FOIL_ODDS[rarity]]


func _refresh_catalog_highlights() -> void:
	_buy_open_btn.text = "RIP PACK  (%d SCRIP)" % int(ProfileStore.get_pack_info(_selected_pack_id)["price"])
	for p in ProfileStore.PACK_CATALOG:
		var pid := str(p["id"])
		if not _pack_btns.has(pid):
			continue
		var btn: Button = _pack_btns[pid]
		if pid == _selected_pack_id:
			ThemePalette.apply_solid_cta_button(btn, ThemePalette.BONE_WHITE)
			btn.add_theme_font_size_override("font_size", 11)
		else:
			ThemePalette.apply_button_theme(btn, ThemePalette.LINE_CRISP)
			btn.add_theme_font_size_override("font_size", 11)
	if _spec_name_lbl != null:
		var info := ProfileStore.get_pack_info(_selected_pack_id)
		_spec_name_lbl.text = str(info["name"]).to_upper()
		_spec_sub_lbl.text = str(info["subtitle"])
		if not str(info["faction"]).is_empty():
			_spec_sub_lbl.text = "%d%% faction pool when available at that rarity." % ProfileStore.FACTION_BIAS_PERCENT
		_spec_cnt_lbl.text = "%02d CARDS" % int(info["count"])
		_spec_price_lbl.text = "%03d SCRIP" % int(info["price"])
		_refresh_odds(info)


func _enter_pedestal_mode(play_drop_in: bool = true) -> void:
	_mode = StageMode.PEDESTAL
	_pending_pack_res = {}
	_dealing_active = false
	_shake_amp = 0.0
	_reset_stage_layer_offsets()
	_clear_revealed_cards()
	_spotlight_target = 0.0
	_set_rail_dimmed(false)

	var info := ProfileStore.get_pack_info(_selected_pack_id)
	var tex_name := "pack_supply" if _selected_pack_id == "supply_drop" else "pack_dossier"
	_pack_tear.setup_pack(CardDB.get_ui_art(tex_name), Color(str(info["accent"])), 1, false)
	if not play_drop_in:
		_pack_tear.reset_state(false)
	_pedestal_caption.visible = true
	_pedestal_caption.modulate.a = 1.0
	_pedestal_sub.visible = true
	_pedestal_sub.modulate.a = 1.0
	_update_pedestal_copy()
	_reveal_status.text = "DRAG ACROSS THE ORDNANCE SEAL TO BREAK OPEN  —  OR CLICK PACK / PRESS SPACE"
	_action_btn.visible = true
	ThemePalette.apply_solid_cta_button(_action_btn, ThemePalette.SIGNAL_VOLT)
	call_deferred("_layout_stage_elements")


func _update_pedestal_copy() -> void:
	var info := ProfileStore.get_pack_info(_selected_pack_id)
	_pedestal_caption.text = str(info["name"]).to_upper()
	var unop: int = ProfileStore.data["unopened_packs"].count(_selected_pack_id)
	var cost_note := "FREE DROP (%d AVAILABLE)" % unop if unop > 0 else "%d SCRIP" % int(info["price"])
	_pedestal_sub.text = "%s  //  %s" % [str(info["subtitle"]).to_upper(), cost_note]
	_action_btn.text = "OPEN FREE [SPACE]" if unop > 0 else "%d SCRIP [SPACE]" % int(info["price"])


func _on_primary_stage_action() -> void:
	match _mode:
		StageMode.PEDESTAL:
			_open_pack(_selected_pack_id, _selected_pack_id == _free_pack_id())
		StageMode.REVEALING:
			_flip_all_cards()
		StageMode.COMPLETE:
			_enter_pedestal_mode(true)


func _open_pack(pack_id: String, use_unopened: bool, already_torn: bool = false) -> void:
	# A second click must not spend currency or replace an unfinished reveal.
	if _mode != StageMode.PEDESTAL and _mode != StageMode.COMPLETE:
		return

	_selected_pack_id = pack_id
	var prev_scrap := int(ProfileStore.data.get("scrap", 0))
	var prev_shards: Dictionary = ProfileStore.data.shards.duplicate()
	var res := ProfileStore.buy_and_open_pack(pack_id, use_unopened)
	if not res["ok"]:
		NoirAudio.play_sfx("error")
		if already_torn:
			_enter_pedestal_mode(false)
		_reveal_status.text = "REQUISITION DENIED: " + str(res.get("error", "")).to_upper()
		return

	# The profile signal refreshed the wallet. Hold back the rarity breakdown until the last reveal.
	_shards.sync(prev_shards)
	_find_missing.hide()
	_first_copy.visible = false
	_begin_pack_reveal(res, prev_scrap, already_torn)


func _begin_pack_reveal(res: Dictionary, prev_scrap: int, already_torn: bool) -> void:
	# Hold visual scrap counter at pre-open amount so duplicate ribbons tick it up live!
	_displayed_scrap = prev_scrap
	_sync_currency_displays()
	_pending_pack_res = res
	_mode = StageMode.UNSEALING
	_set_rail_dimmed(true)
	_pedestal_caption.visible = false
	_pedestal_sub.visible = false
	_action_btn.visible = false
	_clear_revealed_cards()

	if DisplayServer.get_name() == "headless":
		_deal_pending_pack_cards()
		return

	if already_torn:
		_on_pack_tear_completed()
	else:
		var tier := _pack_tier()
		var tex_name := "pack_supply" if _selected_pack_id == "supply_drop" else "pack_dossier"
		_pack_tear.setup_pack(CardDB.get_ui_art(tex_name), Color(str(res["pack"]["accent"])), tier["max"], tier["foil"])
		_pack_tear.reset_state(false)
		_layout_stage_elements()
		_pack_tear.trigger_auto_slice()


func _pack_tier() -> Dictionary:
	var highest := 0
	for item in _pending_pack_res["pulled"]:
		if item.get("is_foil", false):
			return {"max": 3, "foil": true}
		match item["card"].get("rarity", "common"):
			"epic": highest = 3
			"rare": highest = maxi(highest, 2)
			"uncommon": highest = maxi(highest, 1)
	return {"max": highest, "foil": false}


func _on_pack_tear_progress(_progress: float, _cut_global_pos: Vector2) -> void:
	if _mode == StageMode.PEDESTAL:
		_pedestal_caption.modulate.a = clampf(1.0 - _progress * 2.5, 0.0, 1.0)
		_pedestal_sub.modulate.a = clampf(1.0 - _progress * 2.5, 0.0, 1.0)


func _on_pack_tear_completed() -> void:
	if _mode == StageMode.PEDESTAL:
		# Manual drag-slice completed by player! Execute honest pack roll & burst!
		_open_pack(_selected_pack_id, _selected_pack_id == _free_pack_id(), true)
	elif _mode == StageMode.UNSEALING and not _pending_pack_res.is_empty():
		var tier := _pack_tier()
		_spawn_pack_burst_vfx(tier["max"], tier["foil"])
		var tw := create_tween()
		tw.tween_interval(0.18)
		tw.tween_callback(_deal_pending_pack_cards)


func _on_pack_slammed() -> void:
	if DisplayServer.get_name() == "headless" or _stage_area == null:
		return
	# Heavy wet-steel table impact recoil + spray/mud mist kicking out from pouch base!
	_shake_amp = maxf(_shake_amp, 7.5)
	var impact_pos := _stage_area.size * 0.5 + Vector2(0.0, 152.0)
	_spawn_smoke_plume(impact_pos, 9, Color(0.14, 0.17, 0.18), 64.0)
	for _i in range(18):
		var side := -1.0 if _rng.randf() < 0.5 else 1.0
		var vx := side * _rng.randf_range(95.0, 290.0)
		var vy := _rng.randf_range(-120.0, -25.0)
		var ml := _rng.randf_range(0.18, 0.42)
		_particles.append({
			"pos": impact_pos + Vector2(_rng.randf_range(-88.0, 88.0), _rng.randf_range(-6.0, 6.0)),
			"vel": Vector2(vx, vy),
			"life": ml,
			"max_life": ml,
			"size": _rng.randf_range(1.4, 2.6),
			"col": Color(0.46, 0.56, 0.62) if _rng.randf() < 0.72 else Color(0.68, 0.58, 0.38),
			"gravity": 520.0,
		})


func _spawn_pack_burst_vfx(max_tier: int, has_foil: bool) -> void:
	var center := _stage_area.size * 0.5
	var burst_col := Color("#D9383A") if (has_foil or max_tier >= 3) else (Color("#DF9328") if max_tier >= 2 else Color("#B89242"))
	# Cold monsoon lightning flicker across rain instead of bright candy flash!
	_trigger_lightning(0.24 if max_tier >= 3 else 0.14)
	_shake_amp = maxf(_shake_amp, 10.5 if max_tier >= 3 else 6.5)

	# Overhead smoked tungsten floodlight shaft behind torn canister
	_pillars.append({
		"x": center.x,
		"width": 165.0 if max_tier >= 3 else 118.0,
		"col": burst_col,
		"is_apex": has_foil or max_tier >= 3,
		"life": 0.72,
		"max_life": 0.72,
	})
	# Crisp tactical lock-on bracket snapping open
	_brackets.append({
		"pos": center + Vector2(0, -18),
		"half_w": 112.0,
		"half_h": 148.0,
		"target_w": 165.0,
		"target_h": 195.0,
		"col": burst_col,
		"life": 0.44,
		"max_life": 0.44,
	})
	# Pressurized dark canister steam plume + hot ballistic welding sparks
	_spawn_smoke_plume(center + Vector2(0, -60), 14 if max_tier >= 3 else 9, Color(0.14, 0.16, 0.17), 86.0)
	_spawn_welding_sparks(center + Vector2(0, -56), 34 if max_tier >= 3 else 20, burst_col)
	if max_tier >= 2:
		_spawn_embers(center + Vector2(0, -40), 16 if max_tier >= 3 else 8, burst_col)


func _deal_pending_pack_cards() -> void:
	if _pending_pack_res.is_empty():
		return
	var res := _pending_pack_res
	_pending_pack_res = {}
	_pulled_items = res["pulled"]
	_mode = StageMode.REVEALING
	_flipped_count = 0
	_batch_foil_hits = 0
	_batch_epic_hits = 0
	_batch_scrap_total = 0
	_batch_shards.clear()

	# Zero text spoilers before player flips!
	_reveal_status.text = "CRATE UNSEALED [%s]  //  HOVER TO SCAN · CLICK OR SWIPE CARDS TO DECRYPT" % str(res["pack"]["name"]).to_upper()
	_action_btn.visible = true
	_action_btn.text = "REVEAL ALL [SPACE]"
	ThemePalette.apply_solid_cta_button(_action_btn, ThemePalette.SIGNAL_VOLT)

	_clear_revealed_cards()

	# Pick at most ONE foil pull in this pack to trigger the surprise Mid-Flip Foil Overload Proc!
	var upgrade_idx := -1
	for fi in range(_pulled_items.size()):
		if bool(_pulled_items[fi].get("is_foil", false)) and _rng.randf() < 0.40:
			upgrade_idx = fi
			break

	var n := _pulled_items.size()
	var origin := _stage_area.size * 0.5
	var targets := _compute_arc_layout(n)
	_dealing_active = (DisplayServer.get_name() != "headless")

	for i in range(n):
		var item: Dictionary = _pulled_items[i]
		var card: Dictionary = item["card"]
		var is_f := bool(item.get("is_foil", false))
		var rarity := str(card.get("rarity", "common"))
		var badge := ""
		if int(item.get("shards", 0)) > 0:
			badge = "+1 %s SHARD" % rarity.to_upper()
		elif is_f and bool(item.is_new):
			badge = "✦ NEW · FOIL" if rarity == "epic" else "★ NEW · FOIL"
		elif is_f and rarity == "epic":
			badge = "✦ PRISMATIC!"
		elif is_f:
			badge = "★ HOLO FOIL!"
		elif bool(item.is_new):
			badge = "NEW"

		var stage := ParallaxCardStage.new()
		stage.pack_reveal_mode = true
		stage.dramatic_upgrade = (i == upgrade_idx)
		stage.setup(card, i, badge, is_f, false, true, Vector2(150, 225), Vector2(12, 14))
		stage.size = stage.custom_minimum_size
		stage.pivot_offset = stage.size * 0.5
		stage.z_index = 2 + i

		var tgt: Dictionary = targets[i]
		var tgt_pos: Vector2 = tgt["pos"]
		var tgt_rot: float = float(tgt["rot"])
		stage.set_meta("rest_pos", tgt_pos)
		stage.set_meta("rest_rot", tgt_rot)

		var cap_item := item
		stage.card_clicked.connect(func(cd, _idx):
			if stage.face_down:
				stage.flip_face_up_tiered()
			else:
				_inspect_modal.show_card(cd, is_f, _mode == StageMode.COMPLETE)
		)
		stage.card_inspect_requested.connect(func(cd, fl): _inspect_modal.show_card(cd, fl, _mode == StageMode.COMPLETE))
		stage.reveal_apex.connect(func(st, cd, fl, rar, did_upg): _on_card_reveal_apex(st, cd, fl, rar, did_upg, cap_item))
		stage.reveal_finished.connect(_on_card_reveal_finished)

		_card_layer.add_child(stage)
		_revealed_widgets.append(stage)

		if DisplayServer.get_name() == "headless":
			stage.position = tgt_pos
			stage.rotation = tgt_rot
			stage.scale = Vector2.ONE
		else:
			# Heavy waxed dossiers slap flat onto the wet steel table (zero cartoon rubbery bounce!)
			stage.position = origin - stage.size * 0.5 + Vector2(0, 14)
			stage.rotation = 0.0
			stage.scale = Vector2(0.42, 0.42)
			stage.modulate.a = 0.0
			var cap_tgt := tgt_pos + stage.size * 0.5
			var is_last_card := (i == n - 1)
			var tw := create_tween()
			tw.tween_interval(float(i) * 0.078)
			tw.tween_callback(func(): NoirAudio.play_sfx("card_deal", _rng.randf_range(0.92, 1.04), -2.0))
			tw.set_parallel(true)
			tw.tween_property(stage, "position", tgt_pos, 0.24).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
			tw.tween_property(stage, "rotation", tgt_rot, 0.24).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
			tw.tween_property(stage, "scale", Vector2.ONE, 0.22).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
			tw.tween_property(stage, "modulate:a", 1.0, 0.10)
			tw.chain().tween_callback(func():
				_shake_amp = maxf(_shake_amp, 1.8)
				_spawn_smoke_plume(cap_tgt + Vector2(0, 82), 2, Color(0.14, 0.17, 0.18), 26.0)
				if is_last_card:
					_dealing_active = false
			)


func _on_card_reveal_apex(stage: ParallaxCardStage, _card: Dictionary, is_f: bool, rarity: String, did_upgrade: bool, item: Dictionary) -> void:
	var rest_p: Vector2 = stage.get_meta("rest_pos", stage.position)
	var center := rest_p + stage.custom_minimum_size * 0.5
	var tier := stage.get_reveal_tier()

	if is_f:
		_batch_foil_hits += 1
	if rarity == "epic":
		_batch_epic_hits += 1
	var scrap_gain := int(item.get("salvaged_scrap", 0))
	_batch_scrap_total += scrap_gain
	if int(item.get("shards", 0)) > 0:
		_batch_shards[rarity] = int(_batch_shards.get(rarity, 0)) + int(item.shards)

	if DisplayServer.get_name() == "headless":
		_displayed_scrap = int(ProfileStore.data.get("scrap", 0))
		_sync_currency_displays()
		return

	if tier >= 3:
		# MONSOON STRIKE HERO MOMENT: Blackout chamber + cold lightning + overhead smoked tungsten shaft + embers!
		var pcol := Color("#D9383A") if (rarity == "epic" or did_upgrade) else Color("#E59A2E")
		_shake_amp = maxf(_shake_amp, 15.5 if did_upgrade else 12.5)
		_trigger_lightning(0.32 if did_upgrade else 0.24)
		_spotlight_target = 0.72
		# Drop sibling cards into storm shadow so the Hero Sunpillar Foil card owns the room!
		for sib in _revealed_widgets:
			if is_instance_valid(sib) and sib != stage:
				var d_tw := create_tween()
				d_tw.tween_property(sib, "modulate", Color(0.42, 0.46, 0.50, 1.0), 0.14)
				d_tw.tween_interval(0.92)
				d_tw.tween_property(sib, "modulate", Color.WHITE, 0.32)
		var sp_tw := create_tween()
		sp_tw.tween_interval(1.05)
		sp_tw.tween_callback(func(): _spotlight_target = 0.0)

		_pillars.append({
			"x": center.x,
			"width": 162.0 if did_upgrade else 138.0,
			"col": pcol,
			"is_apex": true,
			"life": 1.38,
			"max_life": 1.38,
		})
		# Crisp stenciled military lock-on brackets snapping tight onto the revealed card corners!
		_brackets.append({
			"pos": center,
			"half_w": 140.0,
			"half_h": 190.0,
			"target_w": 84.0,
			"target_h": 122.0,
			"col": pcol,
			"life": 0.68,
			"max_life": 0.68,
		})
		_spawn_smoke_plume(center + Vector2(0, 65), 11, Color(0.11, 0.13, 0.14), 72.0)
		_spawn_welding_sparks(center, 36 if did_upgrade else 26, pcol)
		_spawn_embers(center, 26 if did_upgrade else 18, pcol)
		if did_upgrade:
			_reveal_status.text = "⚠ BREAKER SURGE // ASSET UPGRADED TO ★ SUNPILLAR HOLO FOIL!"
	elif tier == 2:
		# Heavy Rare reveal: oxidized tungsten-amber overhead beam + lock brackets + brass sparks
		_shake_amp = maxf(_shake_amp, 5.2)
		_pillars.append({
			"x": center.x,
			"width": 96.0,
			"col": Color("#D98E2B"),
			"is_apex": false,
			"life": 0.74,
			"max_life": 0.74,
		})
		_brackets.append({
			"pos": center,
			"half_w": 116.0,
			"half_h": 158.0,
			"target_w": 82.0,
			"target_h": 120.0,
			"col": Color("#D98E2B"),
			"life": 0.46,
			"max_life": 0.46,
		})
		_spawn_smoke_plume(center + Vector2(0, 68), 5, Color(0.14, 0.15, 0.15), 44.0)
		_spawn_welding_sparks(center, 16, Color("#E59A2E"))
		_spawn_embers(center, 7, Color("#D98E2B"))
	elif tier == 1:
		_brackets.append({
			"pos": center,
			"half_w": 98.0,
			"half_h": 140.0,
			"target_w": 80.0,
			"target_h": 118.0,
			"col": Color("#5CA6B0"),
			"life": 0.30,
			"max_life": 0.30,
		})
		_spawn_welding_sparks(center, 6, Color("#7CB6BF"))
	else:
		_spawn_smoke_plume(center + Vector2(0, 74), 2, Color(0.15, 0.17, 0.17), 24.0)

	# Launch Duplicate -> Salvage molten-amber welding spark tracers toward the top-right SCRAP counter!
	if scrap_gain > 0:
		var dst_local := Vector2(_stage_area.size.x - 42.0, -42.0)
		var orb_cnt := clampi(scrap_gain / 10, 2, 6)
		var per_orb := int(ceil(float(scrap_gain) / float(orb_cnt)))
		var remaining := scrap_gain
		for oi in range(orb_cnt):
			var amt := mini(per_orb, remaining)
			remaining -= amt
			if amt <= 0:
				continue
			_scrap_orbs.append({
				"p0": center + Vector2(_rng.randf_range(-16, 16), _rng.randf_range(-16, 16)),
				"ctrl": Vector2(lerpf(center.x, dst_local.x, 0.45) + _rng.randf_range(-48, 48), minf(center.y, dst_local.y) - 72.0),
				"p2": dst_local,
				"t": -float(oi) * 0.055,
				"dur": 0.48,
				"amount": amt,
			})


static func _shard_summary(shards: Dictionary) -> String:
	if shards.size() == 1:
		var grade := str(shards.keys()[0])
		var count := int(shards[grade])
		return "+%d %s SHARD%s" % [count, grade.to_upper(), "" if count == 1 else "S"]
	var gains: Array[String] = []
	for grade: String in ProfileStore.MIXED_ODDS:
		if shards.has(grade):
			gains.append("+%d%s" % [shards[grade], grade.left(1).to_upper()])
	return " ".join(gains) + " SHARDS" if not gains.is_empty() else ""


func _on_card_reveal_finished(_stage: ParallaxCardStage) -> void:
	_flipped_count += 1
	if _flipped_count >= _revealed_widgets.size() and _mode == StageMode.REVEALING:
		_mode = StageMode.COMPLETE
		_set_rail_dimmed(false)
		_sync_shards()
		_first_copy.visible = true
		var added := _pulled_items.filter(func(item): return item.is_new).size()
		var parts: Array[String] = ["%d CARDS" % _revealed_widgets.size(), "%d NEW" % added]
		if _batch_foil_hits > 0:
			parts.append("★ %d HOLO FOIL%s" % [_batch_foil_hits, "S" if _batch_foil_hits > 1 else ""])
		if _batch_epic_hits > 0:
			parts.append("✦ %d EPIC%s" % [_batch_epic_hits, "S" if _batch_epic_hits > 1 else ""])
		if not _batch_shards.is_empty():
			parts.append(_shard_summary(_batch_shards))
		if _batch_scrap_total > 0:
			parts.append("+%d SCRAP" % _batch_scrap_total)
		_reveal_status.text = " · ".join(parts)

		var unop: int = ProfileStore.data["unopened_packs"].count(_selected_pack_id)
		_action_btn.visible = true
		if unop > 0:
			_action_btn.text = "NEXT FREE DROP (%d) ▶" % unop
			ThemePalette.apply_solid_cta_button(_action_btn, ThemePalette.SIGNAL_VOLT)
		else:
			var info := ProfileStore.get_pack_info(_selected_pack_id)
			_action_btn.text = "NEXT PACK (%d SCRIP) ▶" % int(info["price"])
			ThemePalette.apply_button_theme(_action_btn, ThemePalette.BONE_WHITE)


func _flip_all_cards() -> void:
	if _mode != StageMode.REVEALING:
		return
	_action_btn.visible = false
	var delay := 0.0
	for cw in _revealed_widgets:
		if cw.face_down and not cw.is_flipping():
			if DisplayServer.get_name() == "headless":
				cw.flip_face_up_tiered()
			else:
				var tw := create_tween()
				tw.tween_interval(delay)
				tw.tween_callback(func():
					if is_instance_valid(cw) and cw.face_down:
						cw.flip_face_up_tiered()
				)
				# Smart pacing: brisk 0.11s cascade across Commons/Uncommons, savor pause on Rare/Epic/Foil!
				var tier := cw.get_reveal_tier()
				delay += 0.56 if tier >= 3 else (0.26 if tier == 2 else 0.11)


func _compute_arc_layout(count: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var st_w := maxf(760.0, _stage_area.size.x)
	var st_h := maxf(360.0, _stage_area.size.y)
	var card_w := 174.0
	var card_h := 253.0
	var max_step := (st_w - card_w - 28.0) / float(maxi(1, count - 1)) if count > 1 else 0.0
	var step := minf(182.0, maxf(138.0, max_step))
	var total_w := card_w + step * float(maxi(0, count - 1))
	var start_x := roundf((st_w - total_w) * 0.5)
	# Balanced horizon: dead-centered on target reticle with safe bottom-ruler clearance even at 1.10x hero scale!
	var base_y := roundf((st_h - card_h) * 0.5 - 16.0)
	var mid := float(count - 1) * 0.5

	for i in range(count):
		var norm := (float(i) - mid) / maxf(1.0, mid) if count > 1 else 0.0
		var arc_y := roundf((norm * norm) * 14.0)
		var rot := deg_to_rad(norm * 2.8)
		out.append({
			"pos": Vector2(roundf(start_x + float(i) * step), base_y + arc_y),
			"rot": rot,
		})
	return out


func _reset_stage_layer_offsets() -> void:
	if _card_layer != null:
		_card_layer.position = Vector2.ZERO
	if _bg_vfx_layer != null:
		_bg_vfx_layer.position = Vector2.ZERO
	if _mat_bg != null:
		_mat_bg.position = Vector2.ZERO
	if _vfx_layer != null:
		_vfx_layer.position = Vector2.ZERO


func _layout_stage_elements() -> void:
	if _stage_area == null:
		return
	var st := _stage_area.size
	if st.x < 40.0 or st.y < 40.0:
		return
	var size_changed := not st.is_equal_approx(_last_stage_size)
	_last_stage_size = st
	if _pack_tear != null:
		var ps := _pack_tear.custom_minimum_size
		_pack_tear.position = Vector2(roundf((st.x - ps.x) * 0.5), roundf((st.y - ps.y) * 0.5 - 22.0))
	if _pedestal_caption != null:
		_pedestal_caption.position = Vector2(20.0, roundf(st.y * 0.5 + 172.0))
		_pedestal_caption.size = Vector2(st.x - 40.0, 32.0)
	if _pedestal_sub != null:
		_pedestal_sub.position = Vector2(20.0, roundf(st.y * 0.5 + 204.0))
		_pedestal_sub.size = Vector2(st.x - 40.0, 22.0)
	if size_changed and not _dealing_active and not _revealed_widgets.is_empty():
		var targets := _compute_arc_layout(_revealed_widgets.size())
		for i in range(_revealed_widgets.size()):
			if i < targets.size() and is_instance_valid(_revealed_widgets[i]):
				var st_card := _revealed_widgets[i]
				st_card.size = st_card.custom_minimum_size
				st_card.pivot_offset = st_card.size * 0.5
				st_card.position = targets[i]["pos"]
				st_card.rotation = float(targets[i]["rot"])
				st_card.set_meta("rest_pos", targets[i]["pos"])
				st_card.set_meta("rest_rot", float(targets[i]["rot"]))
	if _mat_bg != null:
		_mat_bg.queue_redraw()


func _clear_revealed_cards() -> void:
	for ch in _card_layer.get_children():
		ch.queue_free()
	_revealed_widgets.clear()


func _set_rail_dimmed(dimmed: bool) -> void:
	_update_purchase_controls()
	if _left_panel == null:
		return
	if DisplayServer.get_name() == "headless":
		_left_panel.modulate.a = 0.34 if dimmed else 1.0
		return
	var tw := create_tween()
	tw.tween_property(_left_panel, "modulate:a", 0.34 if dimmed else 1.0, 0.25)


func _trigger_lightning(peak_alpha: float) -> void:
	if _flash_rect == null or DisplayServer.get_name() == "headless":
		return
	# Sharp cold tropical monsoon lightning double-flicker!
	_lightning_alpha = peak_alpha
	_flash_rect.color = Color(0.74, 0.86, 0.94, peak_alpha)
	var tw := create_tween()
	tw.tween_property(_flash_rect, "color:a", 0.02, 0.09).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	tw.tween_property(_flash_rect, "color:a", peak_alpha * 0.52, 0.04)
	tw.tween_property(_flash_rect, "color:a", 0.0, 0.16).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


func _spawn_welding_sparks(origin: Vector2, count: int, base_col: Color) -> void:
	# Hot ballistic tungsten welding sparks (zero rainbow confetti dots!)
	for _i in range(count):
		var ang := _rng.randf_range(0.0, TAU)
		var spd := _rng.randf_range(135.0, 440.0)
		var col := base_col if _rng.randf() < 0.45 else (Color("#FF9E3B") if _rng.randf() < 0.72 else Color("#FFE6A8"))
		var ml := _rng.randf_range(0.32, 0.74)
		_particles.append({
			"pos": origin + Vector2(_rng.randf_range(-34, 34), _rng.randf_range(-42, 42)),
			"vel": Vector2(cos(ang) * spd, sin(ang) * spd - 95.0),
			"life": ml,
			"max_life": ml,
			"size": _rng.randf_range(1.6, 3.0),
			"col": col,
			"gravity": 460.0,
		})


func _spawn_embers(origin: Vector2, count: int, base_col: Color) -> void:
	# Slow rising glowing forge/flare ash & embers drifting up into the overhead floodlight cone
	for _i in range(count):
		var ml := _rng.randf_range(1.10, 2.20)
		var col := Color("#FF862E") if _rng.randf() < 0.58 else (base_col if _rng.randf() < 0.80 else Color("#FFD078"))
		_embers.append({
			"pos": origin + Vector2(_rng.randf_range(-92, 92), _rng.randf_range(-135, 95)),
			"vel": Vector2(_rng.randf_range(-28, 42), _rng.randf_range(-115, -38)),
			"phase": _rng.randf_range(0.0, TAU),
			"life": ml,
			"max_life": ml,
			"size": _rng.randf_range(1.8, 3.6),
			"col": col,
		})


func _spawn_smoke_plume(origin: Vector2, count: int, base_col: Color, spread_x: float) -> void:
	for _i in range(count):
		var ml := _rng.randf_range(0.55, 1.20)
		_smoke_plumes.append({
			"pos": origin + Vector2(_rng.randf_range(-spread_x, spread_x), _rng.randf_range(-14, 14)),
			"vel": Vector2(_rng.randf_range(-28, 46), _rng.randf_range(-78, -22)),
			"radius": _rng.randf_range(14.0, 28.0),
			"life": ml,
			"max_life": ml,
			"col": base_col,
		})


func _process(delta: float) -> void:
	var dt := minf(delta, 0.033)
	_time += dt
	_lightning_alpha = maxf(0.0, _lightning_alpha - dt * 1.8)

	# Smooth blackout chamber dip behind Monsoon Strike reveals
	_spotlight_alpha = lerpf(_spotlight_alpha, _spotlight_target, minf(1.0, dt * 8.5))
	if _spotlight_rect != null:
		_spotlight_rect.color.a = _spotlight_alpha

	# Trauma micro screen-shake strictly on inner stage layers (all 4 layers locked in phase — zero drift!)
	if _shake_amp > 0.08:
		_shake_amp = maxf(0.0, _shake_amp - dt * 32.0)
		var off := Vector2(_rng.randf_range(-_shake_amp, _shake_amp), _rng.randf_range(-_shake_amp * 0.72, _shake_amp * 0.72))
		if _card_layer != null:
			_card_layer.position = off
		if _bg_vfx_layer != null:
			_bg_vfx_layer.position = off
		if _mat_bg != null:
			_mat_bg.position = off * 0.5
		if _vfx_layer != null:
			_vfx_layer.position = off
	elif _card_layer != null and _card_layer.position != Vector2.ZERO:
		_reset_stage_layer_offsets()

	# Continuous slanted monsoon rain & drifting dark diesel mist
	var st_sz := _stage_area.size if _stage_area != null else Vector2(960, 560)
	if st_sz.x > 40.0 and st_sz.y > 40.0:
		for rd in _rain_drops:
			var spd := float(rd["spd"])
			rd["x"] = float(rd["x"]) - spd * 0.18 * dt
			rd["y"] = float(rd["y"]) + spd * dt
			if float(rd["y"]) > st_sz.y + 36.0 or float(rd["x"]) < -40.0:
				rd["x"] = _rng.randf_range(-10.0, st_sz.x + 120.0)
				rd["y"] = _rng.randf_range(-40.0, -4.0)
		for mw in _mist_wisps:
			mw["x"] = float(mw["x"]) + float(mw["spd"]) * dt
			if float(mw["x"]) - float(mw["w"]) * 0.5 > st_sz.x + 40.0:
				mw["x"] = -float(mw["w"]) * 0.5 - 20.0

	# Update ballistic welding sparks
	if not _particles.is_empty():
		var kept_p: Array[Dictionary] = []
		for p in _particles:
			p["life"] = float(p["life"]) - dt
			if float(p["life"]) > 0.0:
				var v: Vector2 = p["vel"]
				v *= (1.0 - dt * 1.9)
				v.y += float(p.get("gravity", 420.0)) * dt
				p["vel"] = v
				p["pos"] = Vector2(p["pos"]) + v * dt
				kept_p.append(p)
		_particles = kept_p

	# Update rising glowing forge/flare embers
	if not _embers.is_empty():
		var kept_e: Array[Dictionary] = []
		for e in _embers:
			e["life"] = float(e["life"]) - dt
			if float(e["life"]) > 0.0:
				var v: Vector2 = e["vel"]
				v.x += sin(_time * 4.5 + float(e["phase"])) * 24.0 * dt
				e["vel"] = v
				e["pos"] = Vector2(e["pos"]) + v * dt
				kept_e.append(e)
		_embers = kept_e

	# Update rising dark smoke / pressurized steam plumes
	if not _smoke_plumes.is_empty():
		var kept_s: Array[Dictionary] = []
		for sm in _smoke_plumes:
			sm["life"] = float(sm["life"]) - dt
			if float(sm["life"]) > 0.0:
				var v: Vector2 = sm["vel"]
				v.x += 22.0 * dt
				v.y *= (1.0 - dt * 1.6)
				sm["vel"] = v
				sm["pos"] = Vector2(sm["pos"]) + v * dt
				sm["radius"] = float(sm["radius"]) + dt * 36.0
				kept_s.append(sm)
		_smoke_plumes = kept_s

	# Update snapping stenciled military lock-on brackets
	if not _brackets.is_empty():
		var kept_b: Array[Dictionary] = []
		for b in _brackets:
			b["life"] = float(b["life"]) - dt
			if float(b["life"]) > 0.0:
				kept_b.append(b)
		_brackets = kept_b

	# Update overhead smoked tungsten floodlight cones
	if not _pillars.is_empty():
		var kept_l: Array[Dictionary] = []
		for l in _pillars:
			l["life"] = float(l["life"]) - dt
			if float(l["life"]) > 0.0:
				kept_l.append(l)
		_pillars = kept_l

	# Update Duplicate -> Salvage welding spark tracers flying to SCRAP counter
	if not _scrap_orbs.is_empty():
		var kept_o: Array[Dictionary] = []
		for o in _scrap_orbs:
			o["t"] = float(o["t"]) + dt
			var u := float(o["t"]) / float(o["dur"])
			if u >= 1.0:
				_displayed_scrap = mini(int(ProfileStore.data.get("scrap", 0)), _displayed_scrap + int(o["amount"]))
				_sync_currency_displays()
				NoirAudio.play_sfx("scrap_tick", _rng.randf_range(0.92, 1.08), -3.0)
			else:
				kept_o.append(o)
		_scrap_orbs = kept_o
		if _scrap_orbs.is_empty():
			_displayed_scrap = int(ProfileStore.data.get("scrap", 0))
			_sync_currency_displays()

	if _mat_bg != null:
		_mat_bg.queue_redraw()
	if _bg_vfx_layer != null:
		_bg_vfx_layer.queue_redraw()
	if _vfx_layer != null:
		_vfx_layer.queue_redraw()


func _draw_tactical_mat() -> void:
	var c := _mat_bg
	var sz := c.size
	var cx := sz.x * 0.5
	var cy := sz.y * 0.5

	# Wet dark steel plate grid + subtle deck plating seams
	var grid_col := Color(0.16, 0.21, 0.21, 0.14)
	var step := 48.0
	var gx := fmod(cx, step)
	while gx < sz.x:
		c.draw_line(Vector2(gx, 0), Vector2(gx, sz.y), grid_col, 1.0)
		gx += step
	var gy := fmod(cy, step)
	while gy < sz.y:
		c.draw_line(Vector2(0, gy), Vector2(sz.x, gy), grid_col, 1.0)
		gy += step

	# Slow drifting dark jungle/diesel mist bands across the wet drop deck
	for mw in _mist_wisps:
		var mx := float(mw["x"])
		var my := float(mw["y"])
		var w := float(mw["w"])
		var h := float(mw["h"])
		var a := float(mw["alpha"])
		c.draw_rect(Rect2(mx - w * 0.5, my - h * 0.5, w, h), Color(0.14, 0.19, 0.20, a), true)
		c.draw_rect(Rect2(mx - w * 0.34, my - h * 0.28, w * 0.68, h * 0.56), Color(0.18, 0.23, 0.24, a * 0.7), true)

	# Weathered Military Drop-Zone Target Reticle (shared horizon for both pouch & 5-card arc!)
	var ret_cy := cy - 12.0
	var r_outer := minf(sz.x, sz.y) * 0.36
	var r_inner := r_outer * 0.68
	c.draw_arc(Vector2(cx, ret_cy), r_outer, 0.0, TAU, 72, Color(0.46, 0.54, 0.44, 0.18), 1.3)
	c.draw_arc(Vector2(cx, ret_cy), r_inner, 0.0, TAU, 56, Color(0.76, 0.56, 0.24, 0.14), 1.0)
	var tick_col := Color(0.78, 0.58, 0.25, 0.32)
	c.draw_line(Vector2(cx - r_outer - 18, ret_cy), Vector2(cx - r_outer + 10, ret_cy), tick_col, 1.5)
	c.draw_line(Vector2(cx + r_outer - 10, ret_cy), Vector2(cx + r_outer + 18, ret_cy), tick_col, 1.5)
	c.draw_line(Vector2(cx, ret_cy - r_outer - 14), Vector2(cx, ret_cy - r_outer + 10), tick_col, 1.5)
	c.draw_line(Vector2(cx, ret_cy + r_outer - 10), Vector2(cx, ret_cy + r_outer + 12), tick_col, 1.5)

	# Precision calibrated bottom azimuth ruler ticks + corner registration fiducials (SL24 / XCR1!)
	var rx := 16.0
	var ridx := 0
	while rx < sz.x - 16.0:
		var t_h := 7.0 if (ridx % 10 == 0) else (4.0 if (ridx % 5 == 0) else 2.5)
		c.draw_line(Vector2(rx, sz.y - 2.0), Vector2(rx, sz.y - 2.0 - t_h), Color(0.55, 0.64, 0.60, 0.28), 1.0)
		rx += 8.0
		ridx += 1
	for fp in [Vector2(18, 28), Vector2(sz.x - 18, 28), Vector2(18, sz.y - 24), Vector2(sz.x - 18, sz.y - 24)]:
		c.draw_line(fp - Vector2(5, 0), fp + Vector2(5, 0), ThemePalette.SIGNAL_VOLT * Color(1, 1, 1, 0.45), 1.0)
		c.draw_line(fp - Vector2(0, 5), fp + Vector2(0, 5), ThemePalette.SIGNAL_VOLT * Color(1, 1, 1, 0.45), 1.0)

	# Weathered stenciled bay markings on steel deck corners
	if ThemePalette.font_mono != null:
		c.draw_string(ThemePalette.font_mono, Vector2(28, 20), "DROP DECK 09 // WET STORAGE", HORIZONTAL_ALIGNMENT_LEFT, 260, 9, Color(0.52, 0.60, 0.56, 0.50))
		c.draw_string(ThemePalette.font_mono, Vector2(sz.x - 224, sz.y - 14), "SECTOR: MONSOON CANOPY", HORIZONTAL_ALIGNMENT_RIGHT, 196, 9, Color(0.52, 0.60, 0.56, 0.44))


func _draw_bg_vfx_layer() -> void:
	var c := _bg_vfx_layer
	var h := c.size.y

	# 1. Smoked Dark Steam / Vapor Plumes rising BEHIND cards
	for sm in _smoke_plumes:
		var lr := clampf(float(sm["life"]) / float(sm["max_life"]), 0.0, 1.0)
		var col: Color = sm["col"]
		c.draw_circle(Vector2(sm["pos"]), float(sm["radius"]), col * Color(1, 1, 1, lr * 0.26))

	# 2. Tapered Overhead Industrial Tungsten / Flare-Smoked Floodlight Cones (BEHIND cards!)
	for l in _pillars:
		var ratio := clampf(float(l["life"]) / float(l["max_life"]), 0.0, 1.0)
		var env := sin(PI * minf(1.0, (1.0 - ratio) * 4.5)) if ratio > 0.78 else ratio
		var x := float(l["x"])
		var max_w := float(l["width"]) * (1.18 + 0.24 * ratio)
		var is_apex := bool(l.get("is_apex", false))
		var base_col := Color(l["col"])

		var steps := 14
		for s in range(steps):
			var u := float(s) / float(steps - 1) # 0 = wide smoked outer spill, 1 = hot tungsten core
			var top_w := lerpf(max_w * 0.65, max_w * 0.08, u)
			var bot_w := lerpf(max_w * 1.65, max_w * 0.36, u)
			var gauss := exp(-pow((1.0 - u) * 2.1, 2.0))
			# Warm oxidized tungsten amber core with smoked crimson/brass outer spill (ZERO candy rainbow!)
			var core_tint := Color("#FFE2A8") if is_apex else Color("#F5D390")
			var band_col := base_col.lerp(core_tint, u * 0.62)
			var poly := PackedVector2Array([
				Vector2(x - top_w * 0.5, 0.0),
				Vector2(x + top_w * 0.5, 0.0),
				Vector2(x + bot_w * 0.5, h),
				Vector2(x - bot_w * 0.5, h),
			])
			c.draw_colored_polygon(poly, band_col * Color(1, 1, 1, (0.020 + 0.052 * gauss) * env))


func _draw_vfx_layer() -> void:
	var c := _vfx_layer

	# 1. Continuous Slanted Monsoon Rain Streaks across the wet field deck!
	var rain_boost := 1.0 + _lightning_alpha * 3.8
	for rd in _rain_drops:
		var rx := float(rd["x"])
		var ry := float(rd["y"])
		var rl := float(rd["len"])
		var ra := minf(0.55, float(rd["alpha"]) * rain_boost)
		c.draw_line(Vector2(rx, ry), Vector2(rx - rl * 0.18, ry + rl), Color(0.62, 0.76, 0.84, ra), 1.0)

	# 2. Snapping Stenciled Military Target-Lock Corner Brackets (replaces candy circles!)
	for b in _brackets:
		var ratio := clampf(float(b["life"]) / float(b["max_life"]), 0.0, 1.0)
		var u := 1.0 - pow(ratio, 3.0) # fast snap onto corners!
		var pos: Vector2 = b["pos"]
		var hw := lerpf(float(b["half_w"]), float(b["target_w"]), u)
		var hh := lerpf(float(b["half_h"]), float(b["target_h"]), u)
		var col: Color = b["col"]
		var alpha := minf(1.0, ratio * 1.45)
		var leg := 18.0
		var bc := col * Color(1, 1, 1, alpha * 0.92)
		var thick := 2.4
		# 4 L-shaped heavy stencil brackets
		var x0 := pos.x - hw
		var x1 := pos.x + hw
		var y0 := pos.y - hh
		var y1 := pos.y + hh
		c.draw_line(Vector2(x0, y0), Vector2(x0 + leg, y0), bc, thick)
		c.draw_line(Vector2(x0, y0), Vector2(x0, y0 + leg), bc, thick)
		c.draw_line(Vector2(x1, y0), Vector2(x1 - leg, y0), bc, thick)
		c.draw_line(Vector2(x1, y0), Vector2(x1, y0 + leg), bc, thick)
		c.draw_line(Vector2(x0, y1), Vector2(x0 + leg, y1), bc, thick)
		c.draw_line(Vector2(x0, y1), Vector2(x0, y1 - leg), bc, thick)
		c.draw_line(Vector2(x1, y1), Vector2(x1 - leg, y1), bc, thick)
		c.draw_line(Vector2(x1, y1), Vector2(x1, y1 - leg), bc, thick)
		# Thin tactical hairline frame
		c.draw_rect(Rect2(x0, y0, hw * 2.0, hh * 2.0), col * Color(1, 1, 1, alpha * 0.24), false, 1.0)

	# 3. Slow Rising Glowing Forge / Signal-Flare Embers & Ash
	for e in _embers:
		var lr := clampf(float(e["life"]) / float(e["max_life"]), 0.0, 1.0)
		var flicker := 0.65 + 0.35 * sin(_time * 18.0 + float(e["phase"]))
		var pos: Vector2 = e["pos"]
		var col: Color = e["col"]
		var sz := float(e["size"]) * (0.4 + 0.6 * lr)
		c.draw_circle(pos, sz * 1.8, col * Color(1, 1, 1, lr * 0.24 * flicker))
		c.draw_circle(pos, sz, col * Color(1, 1, 1, lr * 0.92 * flicker))
		c.draw_circle(pos, sz * 0.45, Color("#FFF0C8", lr * 0.85 * flicker))

	# 4. Hot Ballistic Tungsten Welding Sparks
	for p in _particles:
		var ratio := clampf(float(p["life"]) / float(p["max_life"]), 0.0, 1.0)
		var pos: Vector2 = p["pos"]
		var vel: Vector2 = p["vel"]
		var col: Color = p["col"]
		var sz := float(p["size"]) * (0.4 + 0.6 * ratio)
		var spd := vel.length()
		if spd > 28.0:
			var tail := pos - vel.normalized() * minf(24.0, spd * 0.048)
			c.draw_line(tail, pos, col * Color(1, 1, 1, ratio * 0.92), sz * 0.82)
		c.draw_circle(pos, sz * 0.85, Color("#FFF2CC", ratio * 0.92))

	# 5. Duplicate -> Salvage Molten-Amber Welding Spark Tracers (Quadratic Bezier Arc!)
	for o in _scrap_orbs:
		var t_raw := float(o["t"])
		if t_raw < 0.0:
			continue
		var u := clampf(t_raw / float(o["dur"]), 0.0, 1.0)
		var p0: Vector2 = o["p0"]
		var ctrl: Vector2 = o["ctrl"]
		var p2: Vector2 = o["p2"]
		var pos := p0.lerp(ctrl, u).lerp(ctrl.lerp(p2, u), u)
		var prev_u := maxf(0.0, u - 0.10)
		var prev_pos := p0.lerp(ctrl, prev_u).lerp(ctrl.lerp(p2, prev_u), prev_u)
		c.draw_line(prev_pos, pos, Color("#E59A2E", 0.90), 2.8)
		c.draw_line(prev_pos.lerp(pos, 0.45), pos, Color("#FFF0C4", 0.95), 1.4)
		c.draw_circle(pos, 3.6, Color("#E59A2E", 0.88))
		c.draw_circle(pos, 1.8, Color("#FFF4D4"))
