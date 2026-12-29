class_name DeckBuilderView
extends Control

## Build and share Wardecks. Unfinished decks and decks with unowned cards
## can be saved as drafts. Match setup checks them against the table rules.

signal back_requested()

const FOOTER_HEIGHT := 24
const CELL_SIZE := Vector2(142, 190 + 2 + FOOTER_HEIGHT)
const ROW_GAP := 8

var _current_deck: Dictionary = {}
var _unowned_chk: CheckBox
var _missing: Dictionary = {}
var _filter_type: String = "all"

var _deck_list_box: VBoxContainer
var _name_edit: LineEdit
var _faction_btns: Dictionary = {}
var _filter_btns: Dictionary = {}
var _primary_opt: OptionButton
var _hq_opt: OptionButton
var _budget_opt: OptionButton
var _save_btn: Button
var _status_lbl: Label
var _legal_pill: PanelContainer
var _legal_lbl: Label
var _pts_bar: Control
var _errors_lbl: Label
var _catalog_grid: GridContainer
var _catalog_scroll: ScrollContainer
var _catalog_ids: Array[String] = []
var _rendered_cells: Dictionary = {}
var _deck_cards_box: VBoxContainer
var _roster_count_lbl: Label
var _comp_lbls: Dictionary = {}
var _drops_cell: PanelContainer
var _inspect_modal: CardInspectModal
var _code_edit: LineEdit
var _shards := GraphicChrome.ShardCounter.new()
var _archive := Button.new()
var _archive_title := Label.new()
var _rarity_totals := {}
var _stock_grade := OptionButton.new()
var _spares := Button.new()
var _empty_catalog := Label.new()
var _catalog_hint := Label.new()


func _init(find_missing := false) -> void:
	if find_missing:
		_filter_type = "uncollected"


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build_ui()
	ProfileStore.profile_changed.connect(refresh)
	refresh()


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
	# ROW 1: MONUMENTAL HEADER + WIDE DECK NAME + COALITION TOGGLES + SHARDS + SAVE
	# ==========================================================================
	var top_hb := HBoxContainer.new()
	top_hb.add_theme_constant_override("separation", 8)
	top_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	root_vb.add_child(top_hb)

	var back_btn := Button.new()
	back_btn.text = "← HUB"
	back_btn.custom_minimum_size = Vector2(70, 34)
	ThemePalette.apply_button_theme(back_btn, ThemePalette.BONE_WHITE)
	back_btn.pressed.connect(func():
		NoirAudio.play_sfx("click")
		back_requested.emit()
	)
	top_hb.add_child(back_btn)

	var idx_b := PanelContainer.new()
	var idx_sb := StyleBoxFlat.new()
	idx_sb.bg_color = ThemePalette.SIGNAL_VOLT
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

	# Let the name field absorb changes in shard counter width.
	_name_edit = LineEdit.new()
	_name_edit.custom_minimum_size = Vector2(148, 34)
	_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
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

	_spares.text = "SPARES"
	_spares.tooltip_text = "Find duplicates across all factions, with unused copies first. Review the return before burning."
	_spares.custom_minimum_size = Vector2(0, 30)
	_spares.pressed.connect(_toggle_collection.bind("spares"))
	top_hb.add_child(_spares)
	top_hb.add_child(_shards)

	_save_btn = Button.new()
	_save_btn.text = "SAVE DECK"
	_save_btn.custom_minimum_size = Vector2(106, 34)
	ThemePalette.apply_solid_cta_button(_save_btn, ThemePalette.SIGNAL_VOLT)
	_save_btn.pressed.connect(func():
		NoirAudio.play_sfx("deploy")
		ProfileStore.save_deck(_current_deck)
	)
	top_hb.add_child(_save_btn)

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

	_budget_opt = OptionButton.new()
	for budget in WardeckValidator.BUDGETS:
		_budget_opt.add_item("%d pts" % budget)
	_budget_opt.tooltip_text = "Point budget for this Wardeck. 150 points is for P2P tables only."
	_budget_opt.item_selected.connect(func(i):
		_current_deck["budget"] = WardeckValidator.BUDGETS[i]
		_refresh_validation()
	)
	row2.add_child(_budget_opt)

	# Restrained Swiss segmented points bar (proper vertical centering, industrial white slats!)
	_pts_bar = GraphicChrome.make_segmented_slat_bar(0, 20, 0, ThemePalette.BONE_WHITE, ThemePalette.SIGNAL_VOLT, 11.0)
	_pts_bar.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_pts_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_pts_bar.custom_minimum_size = Vector2(72, 11)
	row2.add_child(_pts_bar)

	_status_lbl = Label.new()
	ThemePalette.style_mono_label(_status_lbl, 11, ThemePalette.BONE_WHITE, true)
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

	var dl_hdr := Label.new()
	dl_hdr.text = "SAVED WARDECKS"
	ThemePalette.style_expanded_label(dl_hdr, 8, ThemePalette.TEXT_MUTED, true)
	left_vb.add_child(dl_hdr)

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

	# Collection filters include every faction, independently of the open deck.
	left_vb.add_child(GraphicChrome.make_hatch_divider(ThemePalette.BONE_WHITE, 4.0))
	ThemePalette.style_mono_label(_archive_title, 10, ThemePalette.BONE_WHITE, true)
	left_vb.add_child(_archive_title)
	for rarity: String in ThemePalette.RARITY_COLORS:
		var line := HBoxContainer.new()
		left_vb.add_child(line)
		var label := Label.new()
		label.text = rarity.to_upper()
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ThemePalette.style_mono_label(label, 9, ThemePalette.rarity_color(rarity), true)
		line.add_child(label)
		var amount := Label.new()
		ThemePalette.style_mono_label(amount, 10, ThemePalette.BONE_WHITE)
		line.add_child(amount)
		_rarity_totals[rarity] = amount
	_archive.custom_minimum_size.y = 30
	_archive.tooltip_text = "Find first copies across every faction. Cards you can craft come first. Click a card to inspect it."
	_archive.pressed.connect(_toggle_collection.bind("uncollected"))
	left_vb.add_child(_archive)

	# Bottom JM1 Deck Code Transfer Module
	left_vb.add_child(GraphicChrome.make_hatch_divider(ThemePalette.BONE_WHITE, 4.0))

	var jm_hdr := HBoxContainer.new()
	jm_hdr.alignment = BoxContainer.ALIGNMENT_CENTER
	left_vb.add_child(jm_hdr)
	var jm_l := Label.new()
	jm_l.text = "DECK CODE"
	jm_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ThemePalette.style_mono_label(jm_l, 8, ThemePalette.TEXT_MUTED, true)
	jm_hdr.add_child(jm_l)
	jm_hdr.add_child(GraphicChrome.make_signal_barcode("JM1_TRANSFER", ThemePalette.BONE_WHITE * Color(1, 1, 1, 0.28), 46.0, 9.0))

	_code_edit = LineEdit.new()
	_code_edit.placeholder_text = "JM1:... deck code"
	_code_edit.text_submitted.connect(func(_text): _import_deck_code())
	left_vb.add_child(_code_edit)

	var code_hb := HBoxContainer.new()
	code_hb.add_theme_constant_override("separation", 4)
	left_vb.add_child(code_hb)

	var copy_btn := Button.new()
	copy_btn.text = "COPY"
	copy_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ThemePalette.apply_button_theme(copy_btn, ThemePalette.BONE_WHITE)
	copy_btn.add_theme_font_size_override("font_size", 11)
	copy_btn.pressed.connect(func():
		var legal := WardeckValidator.validate(_current_deck, CardDB, WardeckValidator.budget_for(_current_deck))
		if not legal["valid"]:
			_show_error("Cannot share · " + str(legal["errors"][0]))
			return
		var code := WardeckValidator.encode_deck_code(_current_deck)
		_code_edit.text = code
		DisplayServer.clipboard_set(code)
		_errors_lbl.text = "JM1 CODE COPIED TO CLIPBOARD"
		_errors_lbl.tooltip_text = _errors_lbl.text
		_errors_lbl.add_theme_color_override("font_color", ThemePalette.SIGNAL_VOLT)
	)
	code_hb.add_child(copy_btn)

	var imp_btn := Button.new()
	imp_btn.text = "LOAD"
	imp_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ThemePalette.apply_button_theme(imp_btn, ThemePalette.LINE_BRIGHT)
	imp_btn.add_theme_font_size_override("font_size", 11)
	imp_btn.pressed.connect(_import_deck_code)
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
	_filter_btns["spares"] = _spares
	_filter_btns["uncollected"] = _archive
	for ft in ["all", "unit", "hero", "facility", "tech", "tactic", "event", "drops", "gold", "merc", "hq", "needed"]:
		var fb := Button.new()
		fb.text = "FAC" if ft == "facility" else ft.to_upper()
		if ft == "drops":
			fb.tooltip_text = "Supply Drop events that deliver resources during Operations or before combat dice."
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

	_unowned_chk = CheckBox.new()
	_unowned_chk.text = "UNOWNED"
	_unowned_chk.tooltip_text = "Include cards you do not own in the deck catalog."
	_unowned_chk.add_theme_font_size_override("font_size", 9)
	_unowned_chk.button_pressed = true
	_unowned_chk.toggled.connect(func(_v): _rebuild_catalog())
	filt_hb.add_child(_unowned_chk)

	_stock_grade.add_item("All rarities")
	for rarity: String in ThemePalette.RARITY_COLORS:
		_stock_grade.add_item(rarity.capitalize())
	_stock_grade.item_selected.connect(func(_i): _rebuild_catalog())
	filt_hb.add_child(_stock_grade)

	_catalog_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_catalog_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_catalog_hint.clip_text = true
	ThemePalette.style_mono_label(_catalog_hint, 8, ThemePalette.TEXT_MUTED)
	filt_hb.add_child(_catalog_hint)

	_empty_catalog.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ThemePalette.style_grotesk_label(_empty_catalog, 15, ThemePalette.TEXT_MUTED)
	mid_vb.add_child(_empty_catalog)

	_catalog_scroll = ScrollContainer.new()
	_catalog_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_catalog_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var cat_vb := _catalog_scroll.get_v_scroll_bar()
	cat_vb.custom_minimum_size = Vector2(5, 0)
	cat_vb.value_changed.connect(func(_value): _refresh_visible_cards())
	_catalog_scroll.resized.connect(_refresh_visible_cards)
	mid_vb.add_child(_catalog_scroll)

	_catalog_grid = GridContainer.new()
	_catalog_grid.columns = 5
	_catalog_grid.add_theme_constant_override("h_separation", 7)
	_catalog_grid.add_theme_constant_override("v_separation", ROW_GAP)
	_catalog_scroll.add_child(_catalog_grid)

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
	var r_hdr := Label.new()
	r_hdr.text = "ROSTER"
	r_hdr.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ThemePalette.style_expanded_label(r_hdr, 8, ThemePalette.TEXT_MUTED, true)
	r_hdr_hb.add_child(r_hdr)
	_roster_count_lbl = Label.new()
	_roster_count_lbl.text = "00/45"
	ThemePalette.style_mono_label(_roster_count_lbl, 9, ThemePalette.SIGNAL_VOLT, true)
	r_hdr_hb.add_child(_roster_count_lbl)

	r_vb.add_child(GraphicChrome.make_ruler_strip(ThemePalette.SIGNAL_VOLT, 7.0, -1.0, false))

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

	# Count every copy once, including Supply Drops separately from other events.
	r_vb.add_child(GraphicChrome.make_hatch_divider(ThemePalette.BONE_WHITE, 4.0))
	var comp_hb := HBoxContainer.new()
	comp_hb.add_theme_constant_override("separation", 4)
	r_vb.add_child(comp_hb)
	_comp_lbls.clear()
	for spec in [
		["unit", "UNITS", ThemePalette.SIGNAL_VOLT, "Units and heroes"],
		["facility", "FAC", ThemePalette.BONE_WHITE, "Facilities"],
		["tech", "TECH", ThemePalette.SIGNAL_CYAN, "Tech attachments"],
		["drops", "DROPS", ThemePalette.SIGNAL_VOLT, "Supply Drop events"],
		["combat", "TAC", ThemePalette.SIGNAL_AMBER, "Tactics and all other events"],
	]:
		var cp := PanelContainer.new()
		cp.tooltip_text = spec[3]
		if spec[0] == "drops":
			_drops_cell = cp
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
		cvb.mouse_filter = Control.MOUSE_FILTER_IGNORE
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
		ThemePalette.style_title_label(cv, 17, ThemePalette.BONE_WHITE)
		cv.remove_theme_color_override("font_shadow_color")
		cvb.add_child(cv)
		_comp_lbls[str(spec[0])] = cv

	var chrome := GraphicChrome.new()
	chrome.sector_code = "ARCHITECT // 1-3 FACTION COALITION"
	add_child(chrome)

	_inspect_modal = CardInspectModal.new()
	add_child(_inspect_modal)


func _show_error(message: String) -> void:
	NoirAudio.play_sfx("error")
	_errors_lbl.text = message
	_errors_lbl.tooltip_text = message
	_errors_lbl.add_theme_color_override("font_color", ThemePalette.SIGNAL_RED)


func _import_deck_code() -> void:
	var deck := WardeckValidator.decode_deck_code(_code_edit.text)
	if deck.is_empty():
		_show_error("Invalid JM1 code.")
		return
	# Ownership is deliberately separate. Shared lists can be crafted later or
	# taken to an All-Access table, but their cards and coalition must be valid.
	var check := WardeckValidator.validate(deck, CardDB, WardeckValidator.budget_for(deck))
	if not check["valid"]:
		_show_error("Cannot load · " + str(check["errors"][0]))
		return
	_current_deck = deck
	ProfileStore.save_deck(deck)


func _toggle_collection(mode: String) -> void:
	NoirAudio.play_sfx("click")
	_filter_type = "all" if _filter_type == mode else mode
	_sync_filter_tabs()
	_rebuild_catalog()


func _refresh_collection() -> void:
	var progress := ProfileStore.get_collection_progress()
	_archive_title.tooltip_text = "Distinct cards across all factions, including starting HQs. Foils count as the same card."
	_archive_title.mouse_filter = Control.MOUSE_FILTER_STOP
	_archive_title.text = "COLLECTION   %d/%d" % [progress.owned, progress.total]
	for rarity: String in _rarity_totals:
		var counts: Dictionary = progress.by_rarity[rarity]
		var total: Label = _rarity_totals[rarity]
		total.text = "%d/%d" % [counts.owned, counts.total]
		if counts.craftable_new > 0:
			total.text = "+%d READY   " % counts.craftable_new + total.text
		total.mouse_filter = Control.MOUSE_FILTER_STOP
		total.tooltip_text = "New %s cards you can craft with your shards now  ·  %d" % [rarity.capitalize(), counts.craftable_new]
	_archive.text = "FIND MISSING  ·  %d" % (progress.total - progress.owned) if progress.total > progress.owned else "COLLECTION COMPLETE"


func _sync_filter_tabs() -> void:
	_stock_grade.visible = _filter_type in ["spares", "uncollected"]
	_unowned_chk.visible = not _stock_grade.visible and _filter_type != "needed"
	_catalog_hint.visible = not _stock_grade.visible
	_catalog_hint.text = "HOLD\nINSPECT" if DisplayServer.is_touchscreen_available() else "RMB\nINSPECT"
	if _filter_type == "needed":
		_catalog_hint.text = "INSPECT\nTO CRAFT"
	for ft in _filter_btns.keys():
		var fb: Button = _filter_btns[ft]
		var active := (str(ft) == _filter_type)
		var fc := ThemePalette.SIGNAL_VOLT if ft == "all" else ThemePalette.BONE_WHITE
		if active:
			ThemePalette.apply_solid_cta_button(fb, fc)
			fb.add_theme_font_size_override("font_size", 10)
		else:
			ThemePalette.apply_button_theme(fb, ThemePalette.LINE_CRISP)
			fb.add_theme_font_size_override("font_size", 10)


func refresh() -> void:
	ProfileStore.ensure_loaded()
	if _current_deck.is_empty():
		_current_deck = ProfileStore.get_active_deck()
	# Earlier builds accepted malformed JM1 codes. Leave their saved copies
	# untouched and offer a clean, editable draft instead of indexing bad data.
	if WardeckValidator.format_error(_current_deck) != "":
		_on_new_deck()
		_show_error("Damaged Wardeck · Opened a new draft. The original is still saved.")
		return
	_budget_opt.select(WardeckValidator.BUDGETS.find(WardeckValidator.budget_for(_current_deck)))
	_shards.sync(ProfileStore.data.shards)
	_refresh_collection()
	_name_edit.text = str(_current_deck.get("name", "Custom Wardeck"))

	var facs: Array = _current_deck.get("factions", ["riverine"])
	for fid in _faction_btns.keys():
		var b: Button = _faction_btns[fid]
		var on := facs.has(fid)
		b.set_pressed_no_signal(on)
		if on:
			ThemePalette.apply_solid_cta_button(b, ThemePalette.BONE_WHITE)
			b.add_theme_font_size_override("font_size", 11)
		else:
			ThemePalette.apply_button_theme(b, ThemePalette.LINE_CRISP)
			b.add_theme_font_size_override("font_size", 11)

	_sync_primary_and_hq_dropdowns()
	_refresh_deck_list()
	_refresh_validation()
	_sync_filter_tabs()
	_rebuild_catalog(_stock_grade.visible or _filter_type == "needed")
	_rebuild_deck_roster()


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
				_faction_btns[fid].set_pressed_no_signal(false)
				_show_error("MAX 3 FACTIONS PER COALITION")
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
	_refresh_visible_cards()
	_refresh_validation()


func _on_new_deck() -> void:
	_current_deck = {
		"id": "deck_%d" % int(Time.get_unix_time_from_system() * 1000000),
		"budget": WardeckValidator.DEFAULT_BUDGET,
		"name": "New Coalition",
		"primary_faction": "riverine",
		"factions": ["riverine"],
		"hq_id": "riv_hq",
		"cards": [],
	}
	refresh()


func _refresh_deck_list() -> void:
	_clear_children(_deck_list_box)
	var decks: Array = ProfileStore.data.get("decks", [])
	for i in range(decks.size()):
		var d: Dictionary = decks[i]
		var is_cur := str(d["id"]) == str(_current_deck.get("id", ""))
		var budget := WardeckValidator.budget_for(d)
		var val := ProfileStore.validate_player_deck(d, budget)
		var pts := int(val["stats"]["points"])
		var facs: Array = d["factions"] if d.get("factions") is Array else []

		var hb := HBoxContainer.new()
		hb.add_theme_constant_override("separation", 3)
		_deck_list_box.add_child(hb)

		var btn := Button.new()
		btn.text = ""
		btn.tooltip_text = "\n".join(val["errors"])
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
		ThemePalette.style_header_label(nl, 12, ThemePalette.SIGNAL_VOLT if is_cur else ThemePalette.BONE_WHITE)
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
		pl.text = "%s%d/%dP" % ["" if val["valid"] else "DRAFT · ", pts, budget]
		pl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		pl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ThemePalette.style_mono_label(pl, 8, ThemePalette.TEXT_MUTED, true)
		sub_hb.add_child(pl)

		btn.pressed.connect(func():
			_current_deck = d.duplicate(true)
			ProfileStore.set_active_deck(str(d["id"]))
		)
		hb.add_child(btn)

		if decks.size() > 1:
			var del := Button.new()
			del.text = "×"
			del.custom_minimum_size = Vector2(26, 42)
			ThemePalette.apply_button_theme(del, ThemePalette.SIGNAL_RED)
			del.pressed.connect(func():
				if str(d["id"]) == str(_current_deck.get("id", "")):
					_current_deck = {}
				ProfileStore.delete_deck(str(d["id"]))
			)
			hb.add_child(del)


func _rebuild_catalog(keep_scroll := false) -> void:
	var ids: Array[String] = []
	var trailing: Array[String] = []
	var facs: Array = _current_deck.get("factions", [])
	var spares := _filter_type == "spares"
	var selected := _stock_grade.get_item_text(_stock_grade.selected).to_lower()
	for card in CardDB.card_list:
		var cid := str(card.id)
		if _stock_grade.visible and _stock_grade.selected > 0 and card.rarity != selected:
			continue
		if _filter_type == "uncollected":
			if ProfileStore.get_owned_count(cid) == 0:
				if ProfileStore.get_shard_count(card.rarity) >= ProfileStore.SHARDS_PER_CARD:
					ids.append(cid)
				else:
					trailing.append(cid)
			continue
		if spares:
			var quote := ProfileStore.burn_quote(cid)
			if not quote.is_empty():
				if quote.affected or _count_in_deck(cid) >= int(quote.owned):
					trailing.append(cid)
				else:
					ids.append(cid)
			continue
		var ct := str(card.get("card_type", ""))
		var cf := str(card.get("faction", ""))
		if ct == "hq" and cf != _current_deck["primary_faction"]:
			continue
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

		if _filter_type == "needed":
			if _missing.has(cid):
				ids.append(cid)
			continue
		if _filter_type == "drops":
			if card.get("subtype", "") != "supply_drop":
				continue
		elif _filter_type == "gold" and not is_gold:
			continue
		elif _filter_type == "merc" and not is_merc:
			continue
		elif not (_filter_type in ["all", "gold", "merc"]) and ct != _filter_type:
			continue

		if _unowned_chk.button_pressed or ProfileStore.get_owned_count(cid) > 0:
			if ct == "hq":
				trailing.append(cid)
			else:
				ids.append(cid)
	# Show mandatory HQs last in the catalog and copies needed by decks last in Spares.
	ids.append_array(trailing)
	_empty_catalog.visible = _stock_grade.visible and ids.is_empty()
	if _empty_catalog.visible:
		_empty_catalog.text = "No spare copies here. Your last copy is always protected." if spares else "You have collected every card in this selection."

	# Empty cells keep the scrollbar and grid stable without instantiating a
	# CardWidget (and its art and foil shaders) for the entire collection.
	if ids != _catalog_ids:
		_catalog_ids.clear()
		_rendered_cells.clear()
		_clear_children(_catalog_grid)
		if not keep_scroll:
			_catalog_scroll.scroll_vertical = 0
		for cid in ids:
			var cell := VBoxContainer.new()
			cell.custom_minimum_size = CELL_SIZE
			cell.add_theme_constant_override("separation", 2)
			_catalog_grid.add_child(cell)
		_catalog_ids = ids
	_refresh_visible_cards()


func _clear_children(parent: Node) -> void:
	for child in parent.get_children():
		parent.remove_child(child)
		child.queue_free()


func _refresh_visible_cards() -> void:
	if _catalog_ids.is_empty():
		return
	# One extra row on either side makes scrolling into the next row seamless.
	var step := CELL_SIZE.y + ROW_GAP
	var offset := _catalog_scroll.scroll_vertical
	var first := maxi(0, floori(offset / step) - 1) * _catalog_grid.columns
	var end := (ceili((offset + _catalog_scroll.size.y) / step) + 1) * _catalog_grid.columns
	for index in _rendered_cells.keys():
		if index < first or index >= end:
			_clear_children(_catalog_grid.get_child(index))
			_rendered_cells.erase(index)
	for index in range(first, mini(end, _catalog_ids.size())):
		_refresh_cell(index)


func _refresh_cell(index: int) -> void:
	var cid := _catalog_ids[index]
	var card := CardDB.get_card(cid)
	var owned := ProfileStore.get_owned_count(cid)
	var foils := ProfileStore.get_foil_count(cid)
	var is_hq: bool = card.get("card_type") == "hq"
	var in_deck := int(_current_deck["hq_id"] == cid) if is_hq else _count_in_deck(cid)
	var tier_ok := WardeckValidator.is_card_legal_for_coalition(card, _current_deck["factions"], _current_deck["primary_faction"])
	var max_c := 1 if bool(card.get("unique", false)) else 3
	var rarity := str(card.rarity)
	var cost := ProfileStore.SHARDS_PER_CARD
	var can_afford := owned < max_c and ProfileStore.get_shard_count(rarity) >= cost
	var spares := _filter_type == "spares"
	var uncollected := _filter_type == "uncollected"
	var needed := _filter_type == "needed"
	var craft_to := in_deck if needed else (1 if uncollected else 0)
	var used := spares and (in_deck >= owned or int(ProfileStore.burn_quote(cid).get("affected", 0)) > 0)
	var state := [owned, foils, in_deck, tier_ok, can_afford, _filter_type, used]
	if _rendered_cells.get(index, []) == state:
		return
	_rendered_cells[index] = state
	var cell := _catalog_grid.get_child(index)
	_clear_children(cell)

	var badge := "LOCKED" if not tier_ok else ""
	var cw := CardWidget.new()
	cw.tooltip_text = "Left-click to add to deck · Right-click to inspect in 3D" if tier_ok else "Unavailable at this coalition tier · Right-click to inspect"
	if is_hq:
		cw.tooltip_text = "Left-click to set HQ · Right-click to inspect in 3D"
	if spares:
		badge = "IN USE" if used else ""
		cw.tooltip_text = "Inspect this duplicate. Review the return and any affected decks before burning."
	elif uncollected:
		badge = "READY" if can_afford else ""
		cw.tooltip_text = "Inspect to compare pack odds or craft a first copy. This view shows all factions."
	elif needed:
		badge = "NEED %d" % (in_deck - owned)
		cw.tooltip_text = "Inspect this card to craft the missing copies. The deck list stays the same."
	elif owned > 1:
		cw.tooltip_text += " or burn a spare"
	cw.setup(card, -1, in_deck > 0, badge, foils > 0)
	cw.mouse_filter = Control.MOUSE_FILTER_PASS
	cw.card_clicked.connect(func(_c, _i):
		if spares or craft_to > 0:
			_inspect_modal.show_card(card, foils > 0, true, in_deck, craft_to)
		elif tier_ok:
			_add_card_to_deck(cid)
	)
	cw.card_inspect_requested.connect(func(cd, fl): _inspect_modal.show_card(cd, fl, true, in_deck, craft_to))
	cell.add_child(cw)

	if spares:
		var burn := Button.new()
		burn.text = "OWN %d · BURN FOR +1%s" % [owned, rarity.left(1).to_upper()]
		burn.tooltip_text = "A deck needs this copy. Check before burning." if used else "Review one spare copy before burning."
		burn.custom_minimum_size.y = FOOTER_HEIGHT
		ThemePalette.apply_button_theme(burn, ThemePalette.SIGNAL_AMBER if used else ThemePalette.rarity_color(rarity))
		burn.add_theme_font_size_override("font_size", 9)
		burn.clip_text = true
		burn.pressed.connect(func(): _inspect_modal.review_duplicate(card, foils > 0, in_deck))
		cell.add_child(burn)
	elif owned < max_c:
		var craft := Button.new()
		craft.text = "IN %d · OWN %d · CRAFT %d%s" % [in_deck, owned, cost, rarity.left(1).to_upper()]
		craft.tooltip_text = "%d in deck · %d/%d owned. Craft a copy for %d %s shards." % [in_deck, owned, max_c, cost, rarity.capitalize()]
		craft.tooltip_text += "\nRight-click a spare card to burn it for one matching shard."
		craft.custom_minimum_size = Vector2(0, FOOTER_HEIGHT)
		ThemePalette.apply_button_theme(craft, ThemePalette.rarity_color(rarity))
		craft.add_theme_font_size_override("font_size", 8)
		if craft_to > 0:
			# A craft removes its cell. Review first so a second tap cannot
			# accidentally buy the next card as the grid shifts.
			craft.text = "INSPECT · %d%s EACH" % [cost, rarity.left(1).to_upper()]
			craft.pressed.connect(func(): _inspect_modal.show_card(card, foils > 0, true, in_deck, craft_to))
		else:
			craft.disabled = not can_afford
			craft.pressed.connect(func():
				var result := ProfileStore.craft_card(cid)
				if result["ok"]:
					NoirAudio.play_sfx("pack")
				else:
					_show_error(result["error"])
			)
		cell.add_child(craft)
	else:
		var foot := Label.new()
		foot.text = "IN %d/%d · OWN %d%s" % [in_deck, max_c, owned, " · ★ HOLO" if foils > 0 else ""]
		foot.custom_minimum_size = Vector2(0, FOOTER_HEIGHT)
		foot.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		foot.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		ThemePalette.style_mono_label(foot, 8, ThemePalette.SIGNAL_VOLT if in_deck > 0 else ThemePalette.TEXT_MUTED, true)
		cell.add_child(foot)


static func _supply_tip(total: int, drops: int, fobs: int) -> String:
	var hand := MatchEngine.OPENING_HAND_SIZE
	if total < hand:
		return "Supply Drop events. Add at least %d cards to see opening hand odds." % hand
	# A shuffled opening excludes forward bases when there are enough other cards.
	var pool := total - fobs if total - fobs >= hand else total
	var miss := 1.0
	for i in hand:
		miss *= float(maxi(0, pool - drops - i)) / (pool - i)
	var tip := "%.1f%% chance to draw at least one Supply Drop in your opening %d." % [100.0 * (1.0 - miss), hand]
	if pool < total:
		tip += "\nOutposts and Firebases are set aside for the opening draw."
	return tip


func _rebuild_deck_roster(changed_id: String = "") -> void:
	for ch in _deck_cards_box.get_children():
		if changed_id != "" and ch.get_meta("card_id") != changed_id:
			continue
		_deck_cards_box.remove_child(ch)
		ch.queue_free()

	var counts := {"unit": 0, "facility": 0, "tech": 0, "drops": 0, "combat": 0}
	var total_cards := 0
	var fobs := 0

	var row := 0
	for entry in _current_deck.get("cards", []):
		var cid := str(entry["id"])
		var cnt := int(entry["count"])
		if cnt <= 0:
			continue
		var card := CardDB.get_card(cid)
		if card.is_empty():
			card = {"name": "Unknown · " + cid, "deck_points": 0, "faction": "neutral"}
		total_cards += cnt
		var ct := str(card.get("card_type", "unit"))
		if ct in ["unit", "hero"]:
			counts["unit"] = int(counts["unit"]) + cnt
		elif ct == "facility":
			counts["facility"] = int(counts["facility"]) + cnt
			if MatchEngine.is_fob_kind(str(card.get("facility_kind", ""))):
				fobs += cnt
		elif ct == "tech":
			counts["tech"] = int(counts["tech"]) + cnt
		elif card.get("subtype", "") == "supply_drop":
			counts["drops"] += cnt
		else:
			counts["combat"] = int(counts["combat"]) + cnt

		row += 1
		if changed_id != "" and cid != changed_id:
			continue
		var fcol := ThemePalette.faction_color(str(card["faction"]))
		var has_foil := ProfileStore.get_foil_count(cid) > 0
		var pts_sum := int(card["deck_points"]) * cnt

		# Structured Brutalist Roster Strip Button (Pure SL24 Graphite/White + subtle 3px faction bar!)
		var btn := Button.new()
		btn.text = ""
		btn.custom_minimum_size = Vector2(0, 28)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var r_norm := ThemePalette.make_button_style(ThemePalette.BONE_WHITE, false, false)
		r_norm.border_color = ThemePalette.LINE_FAINT
		r_norm.set_border_width_all(1)
		r_norm.border_width_left = 1
		var r_hov := ThemePalette.make_button_style(ThemePalette.SIGNAL_VOLT, true, false)
		btn.add_theme_stylebox_override("normal", r_norm)
		btn.add_theme_stylebox_override("hover", r_hov)
		btn.add_theme_stylebox_override("pressed", r_hov)
		btn.pressed.connect(func(): _remove_card_from_deck(cid))
		btn.set_meta("card_id", cid)
		_deck_cards_box.add_child(btn)
		_deck_cards_box.move_child(btn, row - 1)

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
		ThemePalette.style_mono_label(ql, 8, ThemePalette.BONE_WHITE, true)
		q_p.add_child(ql)

		var nl := Label.new()
		nl.text = ("%s%s" % ["★ " if has_foil else "", str(card["name"])]).to_upper()
		nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		nl.clip_text = true
		nl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		nl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ThemePalette.style_header_label(nl, 12, ThemePalette.BONE_WHITE)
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
			nl.add_theme_color_override("font_color", ThemePalette.BONE_WHITE)
			pl.add_theme_color_override("font_color", ThemePalette.TEXT_MUTED)
		)

	_roster_count_lbl.text = "%02d/45" % total_cards
	_drops_cell.tooltip_text = _supply_tip(total_cards, counts.drops, fobs)
	for ck in _comp_lbls.keys():
		(_comp_lbls[ck] as Label).text = "%02d" % int(counts.get(ck, 0))


func _refresh_validation() -> void:
	var budget := WardeckValidator.budget_for(_current_deck)
	var val := ProfileStore.validate_player_deck(_current_deck, budget)
	var st: Dictionary = val["stats"]
	var pts := int(st["points"])
	var mode_name := "MONO (+1D)" if int(st["coalition_size"]) == 1 else ("DUAL" if int(st["coalition_size"]) == 2 else "TRI (T1–T2)")
	_status_lbl.text = "%s · %02d/30–45 · %03d/%dP" % [mode_name, int(st["card_count"]), pts, budget]

	_pts_bar.set_meta("slat_filled", clampi(roundi(20.0 * pts / budget), 0, 20))
	_pts_bar.set_meta("slat_total", 20)
	_pts_bar.queue_redraw()

	var lsb: StyleBoxFlat = _legal_pill.get_theme_stylebox("panel").duplicate()
	_save_btn.text = "SAVE DECK" if val["valid"] else "SAVE DRAFT"
	_save_btn.tooltip_text = "Save as active Wardeck." if val["valid"] else "Save for editing. Fix the listed errors before playing Solo."
	_missing = st["missing"]
	var needed: Button = _filter_btns["needed"]
	needed.visible = not _missing.is_empty()
	if not needed.visible and _filter_type == "needed":
		_filter_type = "all"
		_sync_filter_tabs()
	_errors_lbl.tooltip_text = "\n".join(val["errors"])
	if val["valid"]:
		lsb.bg_color = ThemePalette.SIGNAL_VOLT
		_legal_lbl.text = "LEGAL"
		_legal_lbl.add_theme_color_override("font_color", ThemePalette.BG_CARBON)
		_errors_lbl.text = ""
	else:
		lsb.bg_color = ThemePalette.SIGNAL_RED
		_legal_lbl.text = "INVALID"
		_legal_lbl.add_theme_color_override("font_color", Color.WHITE)
		_errors_lbl.text = str(val["errors"][0])
		_errors_lbl.add_theme_color_override("font_color", ThemePalette.SIGNAL_RED)
		if not _missing.is_empty():
			var copies := 0
			var costs := {}
			for cid in _missing:
				var rarity := str(CardDB.get_card(cid)["rarity"])
				copies += int(_missing[cid])
				costs[rarity] = int(costs.get(rarity, 0)) + int(_missing[cid]) * ProfileStore.SHARDS_PER_CARD
			var prices: Array[String] = []
			var details: Array[String] = []
			for rarity: String in ThemePalette.RARITY_COLORS:
				if costs.has(rarity):
					prices.append("%d%s" % [costs[rarity], rarity.left(1).to_upper()])
					details.append("%s shards · need %d · have %d" % [
						rarity.capitalize(), costs[rarity], ProfileStore.get_shard_count(rarity)])
			var summary := "%d unowned · %s shards" % [copies, " ".join(prices)]
			needed.tooltip_text = "Show missing copies in this deck.\n" + "\n".join(details)
			_errors_lbl.tooltip_text = "\n".join(details) + "\n" + _errors_lbl.tooltip_text
			if val["errors"].size() == _missing.size():
				_errors_lbl.text = summary
	_legal_pill.add_theme_stylebox_override("panel", lsb)


func _count_in_deck(cid: String) -> int:
	var total := 0
	for entry in _current_deck.get("cards", []):
		if entry.id == cid:
			total += int(entry.count)
	return total


func _add_card_to_deck(cid: String) -> void:
	var card := CardDB.get_card(cid)
	if card.get("card_type") == "hq":
		for i in range(_hq_opt.item_count):
			if _hq_opt.get_item_metadata(i) == cid:
				_hq_opt.select(i)
				_on_hq_selected(i)
				NoirAudio.play_sfx("click")
				break
		return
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
	_card_count_changed(cid)


func _remove_card_from_deck(cid: String) -> void:
	for i in range(_current_deck["cards"].size()):
		if str(_current_deck["cards"][i]["id"]) == cid:
			_current_deck["cards"][i]["count"] = int(_current_deck["cards"][i]["count"]) - 1
			if int(_current_deck["cards"][i]["count"]) <= 0:
				_current_deck["cards"].remove_at(i)
			break
	NoirAudio.play_sfx("click")
	_card_count_changed(cid)


func _card_count_changed(cid: String) -> void:
	var rebuild := _filter_type in ["needed", "spares"]
	_refresh_validation()
	var index := _catalog_ids.find(cid)
	if rebuild:
		_rebuild_catalog()
	elif _rendered_cells.has(index):
		_refresh_cell(index)
	_rebuild_deck_roster(cid)
