class_name DeckBuilderView
extends Control

## Brutalist Swiss-Industrial 1–3 Faction Wardeck Architect (engineered for 1280x720 with zero clipping).
## Features solid coalition toggles, uniform aligned catalog rows, structured manifest roster strips,
## segmented points bar & live unit/facility/tech/tactic composition telemetry.

signal back_requested()

var _current_deck: Dictionary = {}
var _show_unowned: bool = true
var _filter_type: String = "all"

var _deck_list_box: VBoxContainer
var _name_edit: LineEdit
var _faction_btns: Dictionary = {}
var _filter_btns: Dictionary = {}
var _primary_opt: OptionButton
var _hq_opt: OptionButton
var _status_lbl: Label
var _legal_pill: PanelContainer
var _legal_lbl: Label
var _pts_bar: Control
var _errors_lbl: Label
var _catalog_grid: GridContainer
var _deck_cards_box: VBoxContainer
var _roster_count_lbl: Label
var _comp_lbls: Dictionary = {}
var _inspect_modal: CardInspectModal
var _code_edit: LineEdit
var _scrap_odo: Control


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build_ui()
	ProfileStore.profile_changed.connect(refresh)
	_load_active_deck()


func _build_ui() -> void:
	var bg := ColorRect.new()
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.color = ThemePalette.BG_VOID
	add_child(bg)

	add_child(GraphicChrome.make_blueprint_bg(ThemePalette.SIGNAL_VOLT, false))

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 14)
	margin.add_theme_constant_override("margin_right", 14)
	margin.add_theme_constant_override("margin_top", 10)
	margin.add_theme_constant_override("margin_bottom", 18)
	add_child(margin)

	var root_vb := VBoxContainer.new()
	root_vb.add_theme_constant_override("separation", 7)
	margin.add_child(root_vb)

	# ==========================================================================
	# ROW 1: MONUMENTAL HEADER + WIDE DECK NAME + COALITION TOGGLES + SCRAP + SAVE
	# ==========================================================================
	var top_hb := HBoxContainer.new()
	top_hb.add_theme_constant_override("separation", 8)
	top_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	root_vb.add_child(top_hb)

	var back_btn := Button.new()
	back_btn.text = "← HUB"
	back_btn.custom_minimum_size = Vector2(70, 34)
	ThemePalette.apply_button_theme(back_btn, ThemePalette.INDUSTRIAL_WHITE)
	back_btn.pressed.connect(func():
		NoirAudio.play_sfx("click")
		back_requested.emit()
	)
	top_hb.add_child(back_btn)

	# Index Block 02 (Pure Signal Orange + Jet Carbon ink!)
	var idx_b := PanelContainer.new()
	var idx_sb := StyleBoxFlat.new()
	idx_sb.bg_color = ThemePalette.SIGNAL_ORANGE
	idx_sb.content_margin_left = 8
	idx_sb.content_margin_right = 8
	idx_sb.content_margin_top = 2
	idx_sb.content_margin_bottom = 2
	idx_b.add_theme_stylebox_override("panel", idx_sb)
	top_hb.add_child(idx_b)
	var idx_l := Label.new()
	idx_l.text = "02"
	ThemePalette.style_title_label(idx_l, 22, ThemePalette.BG_CARBON)
	idx_l.remove_theme_color_override("font_shadow_color")
	idx_b.add_child(idx_l)

	# Wide Wardeck Name Field (212px — never clips full names!)
	_name_edit = LineEdit.new()
	_name_edit.custom_minimum_size = Vector2(212, 34)
	_name_edit.placeholder_text = "WARDECK DESIGNATION"
	_name_edit.text_changed.connect(func(t): _current_deck["name"] = t)
	top_hb.add_child(_name_edit)

	# Coalition Faction Toggles (solid color-blocked when active!)
	var fidx := 1
	for fid in CardDB.faction_order:
		var f: Dictionary = CardDB.get_faction(fid)
		var short_f := str(f["name"]).replace("The ", "").replace("House ", "").replace(" Syndicate", "").replace(" Choir", "").replace(" Chorus", "").replace("7th ", "").to_upper()
		var btn := Button.new()
		btn.toggle_mode = true
		btn.custom_minimum_size = Vector2(0, 34)
		btn.text = "%02d %s" % [fidx, short_f]
		ThemePalette.apply_button_theme(btn, ThemePalette.faction_color(fid))
		btn.add_theme_font_size_override("font_size", 11)
		btn.toggled.connect(_on_faction_toggled.bind(fid))
		_faction_btns[fid] = btn
		top_hb.add_child(btn)
		fidx += 1

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_hb.add_child(spacer)

	# Split-Flap Odometer SCRAP Readout
	var scrap_hb := HBoxContainer.new()
	scrap_hb.add_theme_constant_override("separation", 5)
	scrap_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	top_hb.add_child(scrap_hb)
	var sc_tag := Label.new()
	sc_tag.text = "SCRAP"
	ThemePalette.style_mono_label(sc_tag, 8, ThemePalette.INDUSTRIAL_WHITE, true)
	scrap_hb.add_child(sc_tag)
	_scrap_odo = GraphicChrome.make_odometer_counter(0, 4, false, 16.0, 26.0, ThemePalette.INDUSTRIAL_WHITE, ThemePalette.INDUSTRIAL_WHITE)
	scrap_hb.add_child(_scrap_odo)

	var save_btn := Button.new()
	save_btn.text = "SAVE DECK"
	save_btn.custom_minimum_size = Vector2(106, 34)
	ThemePalette.apply_solid_cta_button(save_btn, ThemePalette.SIGNAL_ORANGE)
	save_btn.pressed.connect(func():
		NoirAudio.play_sfx("deploy")
		ProfileStore.save_deck(_current_deck)
		_refresh_deck_list()
	)
	top_hb.add_child(save_btn)

	# ==========================================================================
	# ROW 2: PRIMARY / HQ / SEGMENTED POINTS GAUGE / LEGAL STAMP / DIAGNOSTICS
	# ==========================================================================
	var bar2 := PanelContainer.new()
	var b2_sb := StyleBoxFlat.new()
	b2_sb.bg_color = Color(0.032, 0.042, 0.052, 0.96)
	b2_sb.border_color = ThemePalette.LINE_CRISP
	b2_sb.set_border_width_all(1)
	b2_sb.border_width_bottom = 2
	b2_sb.content_margin_left = 10
	b2_sb.content_margin_right = 10
	b2_sb.content_margin_top = 5
	b2_sb.content_margin_bottom = 5
	bar2.add_theme_stylebox_override("panel", b2_sb)
	root_vb.add_child(bar2)

	var row2 := HBoxContainer.new()
	row2.add_theme_constant_override("separation", 10)
	row2.alignment = BoxContainer.ALIGNMENT_CENTER
	bar2.add_child(row2)

	var plbl := Label.new()
	plbl.text = "PRIMARY"
	ThemePalette.style_mono_label(plbl, 8, ThemePalette.TEXT_MUTED, true)
	row2.add_child(plbl)

	_primary_opt = OptionButton.new()
	_primary_opt.custom_minimum_size = Vector2(126, 26)
	_primary_opt.item_selected.connect(_on_primary_selected)
	row2.add_child(_primary_opt)

	var hqlbl := Label.new()
	hqlbl.text = "HQ"
	ThemePalette.style_mono_label(hqlbl, 8, ThemePalette.TEXT_MUTED, true)
	row2.add_child(hqlbl)

	_hq_opt = OptionButton.new()
	_hq_opt.custom_minimum_size = Vector2(148, 26)
	_hq_opt.item_selected.connect(_on_hq_selected)
	row2.add_child(_hq_opt)

	# Segmented Wardeck Points Bar (SL24 Industrial White + Signal Orange reserve!)
	_pts_bar = GraphicChrome.make_segmented_slat_bar(0, 20, 3, ThemePalette.INDUSTRIAL_WHITE, ThemePalette.SIGNAL_ORANGE, 12.0)
	_pts_bar.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_pts_bar.custom_minimum_size = Vector2(118, 12)
	row2.add_child(_pts_bar)

	_status_lbl = Label.new()
	ThemePalette.style_mono_label(_status_lbl, 11, ThemePalette.INDUSTRIAL_WHITE, true)
	row2.add_child(_status_lbl)

	_legal_pill = PanelContainer.new()
	var lp_sb := StyleBoxFlat.new()
	lp_sb.bg_color = ThemePalette.SIGNAL_VOLT
	lp_sb.content_margin_left = 7
	lp_sb.content_margin_right = 7
	lp_sb.content_margin_top = 2
	lp_sb.content_margin_bottom = 2
	_legal_pill.add_theme_stylebox_override("panel", lp_sb)
	row2.add_child(_legal_pill)
	_legal_lbl = Label.new()
	_legal_lbl.text = "LEGAL"
	ThemePalette.style_mono_label(_legal_lbl, 9, ThemePalette.BG_CARBON, true)
	_legal_pill.add_child(_legal_lbl)

	_errors_lbl = Label.new()
	_errors_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_errors_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_errors_lbl.clip_text = true
	_errors_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	ThemePalette.style_mono_label(_errors_lbl, 9, ThemePalette.TEXT_MUTED)
	row2.add_child(_errors_lbl)

	# ==========================================================================
	# 3-COLUMN ARCHITECTURAL BODY (196 + ~778 + 262 = 1236 <= 1252px!)
	# ==========================================================================
	var cols := HBoxContainer.new()
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cols.add_theme_constant_override("separation", 8)
	root_vb.add_child(cols)

	# --- LEFT COLUMN (196px): D/01 SAVED WARDECKS + JM1 TRANSFER ---
	var left_panel := PanelContainer.new()
	left_panel.custom_minimum_size = Vector2(196, 0)
	var lpsb := ThemePalette.make_panel_style(ThemePalette.BG_PANEL, ThemePalette.LINE_CRISP, 1, 0, 8)
	lpsb.border_width_top = 3
	left_panel.add_theme_stylebox_override("panel", lpsb)
	cols.add_child(left_panel)

	var left_vb := VBoxContainer.new()
	left_vb.add_theme_constant_override("separation", 6)
	left_panel.add_child(left_vb)

	var dl_hdr_hb := HBoxContainer.new()
	dl_hdr_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	left_vb.add_child(dl_hdr_hb)
	var dl_c := Label.new()
	dl_c.text = "D/01"
	ThemePalette.style_mono_label(dl_c, 8, ThemePalette.SIGNAL_ORANGE, true)
	dl_hdr_hb.add_child(dl_c)
	var dl_hdr := Label.new()
	dl_hdr.text = " SAVED WARDECKS"
	dl_hdr.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ThemePalette.style_expanded_label(dl_hdr, 8, ThemePalette.INDUSTRIAL_WHITE, true)
	dl_hdr_hb.add_child(dl_hdr)

	var new_btn := Button.new()
	new_btn.text = "+ NEW WARDECK"
	new_btn.custom_minimum_size = Vector2(0, 30)
	ThemePalette.apply_button_theme(new_btn, ThemePalette.SIGNAL_VOLT)
	new_btn.add_theme_font_size_override("font_size", 11)
	new_btn.pressed.connect(_on_new_deck)
	left_vb.add_child(new_btn)

	var dl_scroll := ScrollContainer.new()
	dl_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	dl_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var dl_vb := dl_scroll.get_v_scroll_bar()
	if dl_vb != null:
		dl_vb.custom_minimum_size = Vector2(4, 0)
	left_vb.add_child(dl_scroll)
	_deck_list_box = VBoxContainer.new()
	_deck_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_deck_list_box.add_theme_constant_override("separation", 5)
	dl_scroll.add_child(_deck_list_box)

	# Bottom JM1 Deck Code Transfer Module
	left_vb.add_child(GraphicChrome.make_hatch_divider(ThemePalette.INDUSTRIAL_WHITE, 4.0))

	var jm_hdr := HBoxContainer.new()
	jm_hdr.alignment = BoxContainer.ALIGNMENT_CENTER
	left_vb.add_child(jm_hdr)
	var jm_l := Label.new()
	jm_l.text = "JM1 // CODE"
	jm_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ThemePalette.style_mono_label(jm_l, 8, ThemePalette.TEXT_MUTED, true)
	jm_hdr.add_child(jm_l)
	jm_hdr.add_child(GraphicChrome.make_signal_barcode("JM1_TRANSFER", ThemePalette.INDUSTRIAL_WHITE * Color(1, 1, 1, 0.55), 54.0, 10.0))

	_code_edit = LineEdit.new()
	_code_edit.placeholder_text = "JM1:... deck code"
	left_vb.add_child(_code_edit)

	var code_hb := HBoxContainer.new()
	code_hb.add_theme_constant_override("separation", 4)
	left_vb.add_child(code_hb)

	var copy_btn := Button.new()
	copy_btn.text = "COPY"
	copy_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ThemePalette.apply_button_theme(copy_btn, ThemePalette.INDUSTRIAL_WHITE)
	copy_btn.add_theme_font_size_override("font_size", 11)
	copy_btn.pressed.connect(func():
		var code := WardeckValidator.encode_deck_code(_current_deck)
		_code_edit.text = code
		DisplayServer.clipboard_set(code)
		_errors_lbl.text = "JM1 CODE COPIED TO CLIPBOARD"
		_errors_lbl.add_theme_color_override("font_color", ThemePalette.SIGNAL_VOLT)
	)
	code_hb.add_child(copy_btn)

	var imp_btn := Button.new()
	imp_btn.text = "LOAD"
	imp_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ThemePalette.apply_button_theme(imp_btn, ThemePalette.LINE_BRIGHT)
	imp_btn.add_theme_font_size_override("font_size", 11)
	imp_btn.pressed.connect(func():
		var dec := WardeckValidator.decode_deck_code(_code_edit.text)
		if dec.is_empty():
			NoirAudio.play_sfx("error")
			_errors_lbl.text = "INVALID JM1 CODE"
			_errors_lbl.add_theme_color_override("font_color", ThemePalette.SIGNAL_RED)
			return
		_current_deck = dec
		ProfileStore.save_deck(_current_deck)
		refresh()
	)
	code_hb.add_child(imp_btn)

	# --- CENTER COLUMN: FILTER TAB RAIL + 5-COL UNIFORM CARD CATALOG ---
	var mid_vb := VBoxContainer.new()
	mid_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mid_vb.add_theme_constant_override("separation", 6)
	cols.add_child(mid_vb)

	var filt_hb := HBoxContainer.new()
	filt_hb.add_theme_constant_override("separation", 3)
	filt_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	mid_vb.add_child(filt_hb)

	_filter_btns.clear()
	for ft in ["all", "unit", "hero", "facility", "tech", "tactic", "event", "gold", "merc"]:
		var fb := Button.new()
		fb.text = "FAC" if ft == "facility" else ft.to_upper()
		fb.custom_minimum_size = Vector2(0, 26)
		fb.add_theme_font_size_override("font_size", 10)
		var ft_cap: String = ft
		fb.pressed.connect(func():
			NoirAudio.play_sfx("click")
			_filter_type = ft_cap
			_sync_filter_tabs()
			_rebuild_catalog()
		)
		_filter_btns[ft] = fb
		filt_hb.add_child(fb)

	var unowned_chk := CheckBox.new()
	unowned_chk.text = "UNOWNED"
	unowned_chk.add_theme_font_size_override("font_size", 9)
	unowned_chk.button_pressed = true
	unowned_chk.toggled.connect(func(v):
		_show_unowned = v
		_rebuild_catalog()
	)
	filt_hb.add_child(unowned_chk)

	var tip_r := Label.new()
	tip_r.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tip_r.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	tip_r.clip_text = true
	tip_r.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	tip_r.text = "[LMB] ADD · [RMB] 3D"
	ThemePalette.style_mono_label(tip_r, 8, ThemePalette.TEXT_MUTED, true)
	filt_hb.add_child(tip_r)

	var cat_scroll := ScrollContainer.new()
	cat_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cat_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var cat_vb := cat_scroll.get_v_scroll_bar()
	if cat_vb != null:
		cat_vb.custom_minimum_size = Vector2(5, 0)
	mid_vb.add_child(cat_scroll)

	_catalog_grid = GridContainer.new()
	_catalog_grid.columns = 5
	_catalog_grid.add_theme_constant_override("h_separation", 7)
	_catalog_grid.add_theme_constant_override("v_separation", 8)
	cat_scroll.add_child(_catalog_grid)

	# --- RIGHT COLUMN (262px): D/02 WARDECK ROSTER + COMPOSITION MATRIX ---
	var right_panel := PanelContainer.new()
	right_panel.custom_minimum_size = Vector2(262, 0)
	var rpsb := ThemePalette.make_panel_style(ThemePalette.BG_PANEL, ThemePalette.LINE_CRISP, 1, 0, 8)
	rpsb.border_width_top = 3
	right_panel.add_theme_stylebox_override("panel", rpsb)
	cols.add_child(right_panel)

	var r_vb := VBoxContainer.new()
	r_vb.add_theme_constant_override("separation", 6)
	right_panel.add_child(r_vb)

	var r_hdr_hb := HBoxContainer.new()
	r_hdr_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	r_vb.add_child(r_hdr_hb)
	var r_c := Label.new()
	r_c.text = "D/02"
	ThemePalette.style_mono_label(r_c, 8, ThemePalette.SIGNAL_ORANGE, true)
	r_hdr_hb.add_child(r_c)
	var r_hdr := Label.new()
	r_hdr.text = " WARDECK ROSTER"
	r_hdr.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ThemePalette.style_expanded_label(r_hdr, 8, ThemePalette.INDUSTRIAL_WHITE, true)
	r_hdr_hb.add_child(r_hdr)
	_roster_count_lbl = Label.new()
	_roster_count_lbl.text = "00/45"
	ThemePalette.style_mono_label(_roster_count_lbl, 9, ThemePalette.SIGNAL_VOLT, true)
	r_hdr_hb.add_child(_roster_count_lbl)

	r_vb.add_child(GraphicChrome.make_ruler_strip(ThemePalette.SIGNAL_ORANGE, 7.0, -1.0, false))

	var dc_scroll := ScrollContainer.new()
	dc_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	dc_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var dc_vb := dc_scroll.get_v_scroll_bar()
	if dc_vb != null:
		dc_vb.custom_minimum_size = Vector2(4, 0)
	r_vb.add_child(dc_scroll)
	_deck_cards_box = VBoxContainer.new()
	_deck_cards_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_deck_cards_box.add_theme_constant_override("separation", 3)
	dc_scroll.add_child(_deck_cards_box)

	# Bottom 4-Cell Coalition Composition Matrix (UNT | FAC | TCH | TAC)
	r_vb.add_child(GraphicChrome.make_hatch_divider(ThemePalette.INDUSTRIAL_WHITE, 4.0))
	var comp_hb := HBoxContainer.new()
	comp_hb.add_theme_constant_override("separation", 4)
	r_vb.add_child(comp_hb)
	_comp_lbls.clear()
	for spec in [
		["unit", "UNT", ThemePalette.SIGNAL_VOLT],
		["facility", "FAC", ThemePalette.INDUSTRIAL_WHITE],
		["tech", "TCH", ThemePalette.TEXT_MUTED],
		["combat", "TAC", ThemePalette.SIGNAL_ORANGE],
	]:
		var cp := PanelContainer.new()
		cp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var csb := StyleBoxFlat.new()
		csb.bg_color = Color(0.022, 0.030, 0.038, 0.96)
		csb.border_color = ThemePalette.LINE_CRISP
		csb.set_border_width_all(1)
		csb.border_width_top = 2
		csb.content_margin_left = 4
		csb.content_margin_right = 4
		csb.content_margin_top = 3
		csb.content_margin_bottom = 3
		cp.add_theme_stylebox_override("panel", csb)
		comp_hb.add_child(cp)
		var cvb := VBoxContainer.new()
		cvb.alignment = BoxContainer.ALIGNMENT_CENTER
		cvb.add_theme_constant_override("separation", 0)
		cp.add_child(cvb)
		var ct := Label.new()
		ct.text = str(spec[1])
		ct.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		ThemePalette.style_mono_label(ct, 7, spec[2], true)
		cvb.add_child(ct)
		var cv := Label.new()
		cv.text = "00"
		cv.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		ThemePalette.style_title_label(cv, 17, ThemePalette.INDUSTRIAL_WHITE)
		cv.remove_theme_color_override("font_shadow_color")
		cvb.add_child(cv)
		_comp_lbls[str(spec[0])] = cv

	var chrome := GraphicChrome.new()
	chrome.accent_color = ThemePalette.SIGNAL_VOLT
	chrome.secondary_accent = ThemePalette.SIGNAL_ORANGE
	chrome.show_bottom_ruler = true
	chrome.sector_code = "ARCHITECT // 1-3 FACTION COALITION"
	add_child(chrome)

	_inspect_modal = CardInspectModal.new()
	_inspect_modal.foil_crafted.connect(func(_cid): refresh())
	add_child(_inspect_modal)

	_sync_filter_tabs()


func _sync_filter_tabs() -> void:
	for ft in _filter_btns.keys():
		var fb: Button = _filter_btns[ft]
		var active := (str(ft) == _filter_type)
		var fc := ThemePalette.SIGNAL_ORANGE if ft == "all" else ThemePalette.INDUSTRIAL_WHITE
		if active:
			ThemePalette.apply_solid_cta_button(fb, fc)
			fb.add_theme_font_size_override("font_size", 10)
		else:
			ThemePalette.apply_button_theme(fb, ThemePalette.LINE_CRISP)
			fb.add_theme_font_size_override("font_size", 10)


func _load_active_deck() -> void:
	_current_deck = ProfileStore.get_active_deck()
	refresh()


func refresh() -> void:
	ProfileStore.ensure_loaded()
	if _current_deck.is_empty():
		_current_deck = ProfileStore.get_active_deck()
	_scrap_odo.set_meta("odo_val", int(ProfileStore.data.get("scrap", 0)))
	_scrap_odo.queue_redraw()
	_name_edit.text = str(_current_deck.get("name", "Custom Wardeck"))

	var facs: Array = _current_deck.get("factions", ["riverine"])
	for fid in _faction_btns.keys():
		var b: Button = _faction_btns[fid]
		var on := facs.has(fid)
		b.set_pressed_no_signal(on)
		if on:
			ThemePalette.apply_solid_cta_button(b, ThemePalette.INDUSTRIAL_WHITE)
			b.add_theme_font_size_override("font_size", 11)
		else:
			ThemePalette.apply_button_theme(b, ThemePalette.LINE_CRISP)
			b.add_theme_font_size_override("font_size", 11)

	_sync_filter_tabs()
	_sync_primary_and_hq_dropdowns()
	_refresh_deck_list()
	_rebuild_catalog()
	_rebuild_deck_roster()
	_refresh_validation()


func _sync_primary_and_hq_dropdowns() -> void:
	var facs: Array = _current_deck.get("factions", ["riverine"])
	var primary := str(_current_deck.get("primary_faction", facs[0]))
	if not facs.has(primary):
		primary = str(facs[0])
		_current_deck["primary_faction"] = primary

	_primary_opt.clear()
	var psel := 0
	for i in range(facs.size()):
		var fid := str(facs[i])
		_primary_opt.add_item(str(CardDB.get_faction(fid).get("name", fid)))
		_primary_opt.set_item_metadata(i, fid)
		if fid == primary:
			psel = i
	_primary_opt.select(psel)

	_hq_opt.clear()
	var hqs := CardDB.get_hq_cards([primary])
	var cur_hq := str(_current_deck.get("hq_id", ""))
	var hsel := 0
	for i in range(hqs.size()):
		_hq_opt.add_item(str(hqs[i]["name"]))
		_hq_opt.set_item_metadata(i, str(hqs[i]["id"]))
		if str(hqs[i]["id"]) == cur_hq:
			hsel = i
	if not hqs.is_empty():
		_hq_opt.select(hsel)
		_current_deck["hq_id"] = str(hqs[hsel]["id"])


func _on_faction_toggled(pressed: bool, fid: String) -> void:
	var facs: Array = _current_deck.get("factions", []).duplicate()
	if pressed:
		if not facs.has(fid):
			if facs.size() >= 3:
				NoirAudio.play_sfx("error")
				_faction_btns[fid].set_pressed_no_signal(false)
				_errors_lbl.text = "MAX 3 FACTIONS PER COALITION"
				return
			facs.append(fid)
	else:
		if facs.size() <= 1:
			_faction_btns[fid].set_pressed_no_signal(true)
			return
		facs.erase(fid)
	_current_deck["factions"] = facs
	if not facs.has(_current_deck.get("primary_faction", "")):
		_current_deck["primary_faction"] = facs[0]
	refresh()


func _on_primary_selected(idx: int) -> void:
	_current_deck["primary_faction"] = str(_primary_opt.get_item_metadata(idx))
	refresh()


func _on_hq_selected(idx: int) -> void:
	_current_deck["hq_id"] = str(_hq_opt.get_item_metadata(idx))
	_refresh_validation()


func _on_new_deck() -> void:
	_current_deck = {
		"id": "deck_%d" % Time.get_unix_time_from_system(),
		"name": "New Coalition",
		"primary_faction": "riverine",
		"factions": ["riverine"],
		"hq_id": "riv_hq",
		"cards": [],
	}
	refresh()


func _refresh_deck_list() -> void:
	for ch in _deck_list_box.get_children():
		ch.queue_free()
	var decks: Array = ProfileStore.data.get("decks", [])
	for i in range(decks.size()):
		var d: Dictionary = decks[i]
		var is_cur := str(d["id"]) == str(_current_deck.get("id", ""))
		var val := WardeckValidator.validate(d, CardDB, 200)
		var pts := int(val["stats"]["points"])
		var facs: Array = d.get("factions", [])

		var hb := HBoxContainer.new()
		hb.add_theme_constant_override("separation", 3)
		_deck_list_box.add_child(hb)

		var btn := Button.new()
		btn.text = ""
		btn.custom_minimum_size = Vector2(0, 42)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var accent := ThemePalette.SIGNAL_VOLT if is_cur else ThemePalette.LINE_BRIGHT
		ThemePalette.apply_button_theme(btn, accent)

		var pad := MarginContainer.new()
		pad.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		pad.add_theme_constant_override("margin_left", 8)
		pad.add_theme_constant_override("margin_right", 6)
		pad.add_theme_constant_override("margin_top", 4)
		pad.add_theme_constant_override("margin_bottom", 4)
		pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
		btn.add_child(pad)

		var dvb := VBoxContainer.new()
		dvb.alignment = BoxContainer.ALIGNMENT_CENTER
		dvb.add_theme_constant_override("separation", 2)
		dvb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pad.add_child(dvb)

		var nl := Label.new()
		nl.text = str(d["name"]).to_upper()
		nl.clip_text = true
		nl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		nl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ThemePalette.style_header_label(nl, 12, ThemePalette.SIGNAL_VOLT if is_cur else ThemePalette.INDUSTRIAL_WHITE)
		dvb.add_child(nl)

		var sub_hb := HBoxContainer.new()
		sub_hb.add_theme_constant_override("separation", 4)
		sub_hb.alignment = BoxContainer.ALIGNMENT_CENTER
		sub_hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		dvb.add_child(sub_hb)
		for fid in facs:
			var pip := ColorRect.new()
			pip.custom_minimum_size = Vector2(6, 6)
			pip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			pip.color = ThemePalette.faction_color(str(fid))
			pip.mouse_filter = Control.MOUSE_FILTER_IGNORE
			sub_hb.add_child(pip)
		var pl := Label.new()
		pl.text = "%03dP" % pts
		pl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		pl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ThemePalette.style_mono_label(pl, 8, ThemePalette.TEXT_MUTED, true)
		sub_hb.add_child(pl)

		btn.pressed.connect(func():
			_current_deck = d.duplicate(true)
			ProfileStore.set_active_deck(str(d["id"]))
			refresh()
		)
		hb.add_child(btn)

		if decks.size() > 1:
			var del := Button.new()
			del.text = "×"
			del.custom_minimum_size = Vector2(26, 42)
			ThemePalette.apply_button_theme(del, ThemePalette.SIGNAL_RED)
			del.pressed.connect(func():
				ProfileStore.delete_deck(str(d["id"]))
				_load_active_deck()
			)
			hb.add_child(del)


func _rebuild_catalog() -> void:
	for ch in _catalog_grid.get_children():
		ch.queue_free()
	var facs: Array = _current_deck.get("factions", [])
	var primary := str(_current_deck.get("primary_faction", ""))

	for card in CardDB.card_list:
		var ct := str(card.get("card_type", ""))
		if ct == "hq":
			continue
		var cf := str(card.get("faction", ""))
		var gold_facs: Array = card.get("coalition_factions", [])
		var is_gold := gold_facs.size() >= 2
		var is_merc := (cf == "neutral")
		if is_gold:
			var both_in := true
			for gf in gold_facs:
				if not facs.has(str(gf)):
					both_in = false
					break
			if not both_in:
				continue
		elif not is_merc and not facs.has(cf):
			continue

		if _filter_type == "gold" and not is_gold:
			continue
		elif _filter_type == "merc" and not is_merc:
			continue
		elif not (_filter_type in ["all", "gold", "merc"]) and ct != _filter_type:
			continue

		var cid := str(card["id"])
		var owned := ProfileStore.get_owned_count(cid)
		var foils := ProfileStore.get_foil_count(cid)
		if not _show_unowned and owned <= 0:
			continue

		var tier_ok := WardeckValidator.is_card_legal_for_coalition(card, facs, primary)
		var in_deck := _count_in_deck(cid)
		var max_c := 1 if bool(card.get("unique", false)) else 3

		var cell := VBoxContainer.new()
		cell.add_theme_constant_override("separation", 2)
		_catalog_grid.add_child(cell)

		var badge := "%d/%d%s" % [in_deck, owned, (" ★" if foils > 0 else "")]
		if not tier_ok:
			badge = "LOCKED"
		var cw := CardWidget.new()
		cw.setup(card, -1, in_deck > 0, badge, true, foils > 0, false)
		cw.card_clicked.connect(func(_c, _i):
			if tier_ok:
				_add_card_to_deck(cid)
		)
		cw.card_inspect_requested.connect(func(cd, fl): _inspect_modal.show_card(cd, fl, true))
		cell.add_child(cw)

		# Uniform 22px Swiss Footer Strip under EVERY card so all 5 grid rows stay razor-aligned!
		if owned == 0:
			var ccost := int(ProfileStore.CRAFT_COST.get(str(card.get("rarity", "common")), 60))
			var cr_b := Button.new()
			cr_b.text = "+ CRAFT // %d" % ccost
			cr_b.custom_minimum_size = Vector2(0, 22)
			ThemePalette.apply_button_theme(cr_b, ThemePalette.INDUSTRIAL_WHITE)
			cr_b.add_theme_font_size_override("font_size", 9)
			cr_b.pressed.connect(func():
				var r := ProfileStore.craft_card(cid)
				if r["ok"]:
					NoirAudio.play_sfx("pack")
					refresh()
				else:
					NoirAudio.play_sfx("error")
					_errors_lbl.text = str(r.get("error", "")).to_upper()
					_errors_lbl.add_theme_color_override("font_color", ThemePalette.SIGNAL_RED)
			)
			cell.add_child(cr_b)
		else:
			var foot := PanelContainer.new()
			foot.custom_minimum_size = Vector2(0, 22)
			var fsb := StyleBoxFlat.new()
			fsb.bg_color = Color(0.04, 0.056, 0.044, 0.92) if in_deck > 0 else Color(0.025, 0.034, 0.042, 0.86)
			fsb.border_color = ThemePalette.SIGNAL_VOLT * Color(1, 1, 1, 0.55) if in_deck > 0 else ThemePalette.LINE_FAINT
			fsb.set_border_width_all(1)
			fsb.content_margin_left = 6
			fsb.content_margin_right = 6
			fsb.content_margin_top = 2
			fsb.content_margin_bottom = 2
			foot.add_theme_stylebox_override("panel", fsb)
			cell.add_child(foot)

			var fhb := HBoxContainer.new()
			fhb.alignment = BoxContainer.ALIGNMENT_CENTER
			foot.add_child(fhb)

			var fl1 := Label.new()
			fl1.text = "DECK %d/%d" % [in_deck, max_c] if in_deck > 0 else "OWNED %02d" % owned
			fl1.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			ThemePalette.style_mono_label(fl1, 8, ThemePalette.SIGNAL_VOLT if in_deck > 0 else ThemePalette.TEXT_MUTED, true)
			fhb.add_child(fl1)

			var fl2 := Label.new()
			fl2.text = "★ HOLO" if foils > 0 else ("T%d" % int(card.get("tier", 1)))
			ThemePalette.style_mono_label(fl2, 8, ThemePalette.SIGNAL_AMBER if foils > 0 else ThemePalette.TEXT_FAINT, true)
			fhb.add_child(fl2)


func _rebuild_deck_roster() -> void:
	for ch in _deck_cards_box.get_children():
		ch.queue_free()

	var counts := {"unit": 0, "facility": 0, "tech": 0, "combat": 0}
	var total_cards := 0

	for entry in _current_deck.get("cards", []):
		var cid := str(entry["id"])
		var cnt := int(entry["count"])
		if cnt <= 0:
			continue
		var card := CardDB.get_card(cid)
		if card.is_empty():
			continue
		total_cards += cnt
		var ct := str(card.get("card_type", "unit"))
		if ct in ["unit", "hero"]:
			counts["unit"] = int(counts["unit"]) + cnt
		elif ct == "facility":
			counts["facility"] = int(counts["facility"]) + cnt
		elif ct == "tech":
			counts["tech"] = int(counts["tech"]) + cnt
		else:
			counts["combat"] = int(counts["combat"]) + cnt

		var fcol := ThemePalette.faction_color(str(card["faction"]))
		var has_foil := ProfileStore.get_foil_count(cid) > 0
		var pts_sum := int(card["deck_points"]) * cnt

		# Structured Brutalist Roster Strip Button (Pure SL24 Graphite/White + subtle 3px faction bar!)
		var btn := Button.new()
		btn.text = ""
		btn.custom_minimum_size = Vector2(0, 28)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var r_norm := ThemePalette.make_button_style(ThemePalette.INDUSTRIAL_WHITE, false, false)
		r_norm.border_color = ThemePalette.LINE_FAINT
		r_norm.set_border_width_all(1)
		r_norm.border_width_left = 1
		var r_hov := ThemePalette.make_button_style(ThemePalette.SIGNAL_ORANGE, true, false)
		btn.add_theme_stylebox_override("normal", r_norm)
		btn.add_theme_stylebox_override("hover", r_hov)
		btn.add_theme_stylebox_override("pressed", r_hov)
		btn.pressed.connect(func(): _remove_card_from_deck(cid))
		_deck_cards_box.add_child(btn)

		var pad := MarginContainer.new()
		pad.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		pad.add_theme_constant_override("margin_left", 0)
		pad.add_theme_constant_override("margin_right", 6)
		pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
		btn.add_child(pad)

		var rhb := HBoxContainer.new()
		rhb.alignment = BoxContainer.ALIGNMENT_CENTER
		rhb.add_theme_constant_override("separation", 6)
		rhb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pad.add_child(rhb)

		var fbar := ColorRect.new()
		fbar.custom_minimum_size = Vector2(3, 26)
		fbar.color = fcol
		fbar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		rhb.add_child(fbar)

		var q_p := PanelContainer.new()
		q_p.custom_minimum_size = Vector2(22, 18)
		q_p.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var qsb := StyleBoxFlat.new()
		qsb.bg_color = ThemePalette.GRAPHITE_SURFACE
		qsb.border_color = ThemePalette.LINE_CRISP
		qsb.set_border_width_all(1)
		qsb.content_margin_left = 3
		qsb.content_margin_right = 3
		qsb.content_margin_top = 0
		qsb.content_margin_bottom = 0
		q_p.add_theme_stylebox_override("panel", qsb)
		rhb.add_child(q_p)

		var ql := Label.new()
		ql.text = "%dx" % cnt
		ql.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		ql.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ThemePalette.style_mono_label(ql, 8, ThemePalette.INDUSTRIAL_WHITE, true)
		q_p.add_child(ql)

		var nl := Label.new()
		nl.text = ("%s%s" % ["★ " if has_foil else "", str(card["name"])]).to_upper()
		nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		nl.clip_text = true
		nl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		nl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ThemePalette.style_header_label(nl, 12, ThemePalette.INDUSTRIAL_WHITE)
		rhb.add_child(nl)

		var pl := Label.new()
		pl.text = "%02dP" % pts_sum
		pl.custom_minimum_size = Vector2(32, 0)
		pl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		pl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ThemePalette.style_mono_label(pl, 9, ThemePalette.TEXT_MUTED, true)
		rhb.add_child(pl)

		btn.mouse_entered.connect(func():
			nl.add_theme_color_override("font_color", ThemePalette.BG_CARBON)
			pl.add_theme_color_override("font_color", ThemePalette.BG_CARBON)
		)
		btn.mouse_exited.connect(func():
			nl.add_theme_color_override("font_color", ThemePalette.INDUSTRIAL_WHITE)
			pl.add_theme_color_override("font_color", ThemePalette.TEXT_MUTED)
		)

	_roster_count_lbl.text = "%02d/45" % total_cards
	for ck in _comp_lbls.keys():
		(_comp_lbls[ck] as Label).text = "%02d" % int(counts.get(ck, 0))


func _refresh_validation() -> void:
	var val := WardeckValidator.validate(_current_deck, CardDB, 200, ProfileStore.data.get("owned_cards", {}), true)
	var st: Dictionary = val["stats"]
	var pts := int(st["points"])
	var mode_name := "MONO (+1D)" if int(st["coalition_size"]) == 1 else ("DUAL" if int(st["coalition_size"]) == 2 else "TRI (T1–T2)")
	_status_lbl.text = "%s · %02d/30–45 · %03d/200P" % [mode_name, int(st["card_count"]), pts]

	_pts_bar.set_meta("slat_filled", clampi(int(round(float(pts) / 10.0)), 0, 20))
	_pts_bar.set_meta("slat_total", 20)
	_pts_bar.queue_redraw()

	var lsb: StyleBoxFlat = _legal_pill.get_theme_stylebox("panel").duplicate()
	if val["valid"]:
		lsb.bg_color = ThemePalette.SIGNAL_VOLT
		_legal_lbl.text = "LEGAL"
		_legal_lbl.add_theme_color_override("font_color", ThemePalette.BG_CARBON)
		_errors_lbl.text = "READY FOR SOLO & P2P DISPATCH"
		_errors_lbl.add_theme_color_override("font_color", ThemePalette.SIGNAL_VOLT)
	else:
		lsb.bg_color = ThemePalette.SIGNAL_RED
		_legal_lbl.text = "INVALID"
		_legal_lbl.add_theme_color_override("font_color", Color.WHITE)
		_errors_lbl.text = str(val["errors"][0]).to_upper()
		_errors_lbl.add_theme_color_override("font_color", ThemePalette.SIGNAL_RED)
	_legal_pill.add_theme_stylebox_override("panel", lsb)


func _count_in_deck(cid: String) -> int:
	for e in _current_deck.get("cards", []):
		if str(e["id"]) == cid:
			return int(e["count"])
	return 0


func _add_card_to_deck(cid: String) -> void:
	var card := CardDB.get_card(cid)
	var max_c := 1 if bool(card.get("unique", false)) else 3
	if _count_in_deck(cid) >= max_c:
		NoirAudio.play_sfx("error")
		return
	var updated := false
	for e in _current_deck["cards"]:
		if str(e["id"]) == cid:
			e["count"] = int(e["count"]) + 1
			updated = true
			break
	if not updated:
		_current_deck["cards"].append({"id": cid, "count": 1})
	NoirAudio.play_sfx("click")
	_rebuild_catalog()
	_rebuild_deck_roster()
	_refresh_validation()


func _remove_card_from_deck(cid: String) -> void:
	for i in range(_current_deck["cards"].size()):
		if str(_current_deck["cards"][i]["id"]) == cid:
			_current_deck["cards"][i]["count"] = int(_current_deck["cards"][i]["count"]) - 1
			if int(_current_deck["cards"][i]["count"]) <= 0:
				_current_deck["cards"].remove_at(i)
			break
	NoirAudio.play_sfx("click")
	_rebuild_catalog()
	_rebuild_deck_roster()
	_refresh_validation()
