class_name DeckBuilderView
extends Control

## 1–3 Faction Wardeck Architect (tightly engineered to fit 1280x720 with zero clipping!).

signal back_requested()

var _current_deck: Dictionary = {}
var _show_unowned: bool = true
var _filter_type: String = "all"

var _deck_list_box: VBoxContainer
var _name_edit: LineEdit
var _faction_btns: Dictionary = {}
var _primary_opt: OptionButton
var _hq_opt: OptionButton
var _status_lbl: Label
var _errors_lbl: Label
var _catalog_grid: GridContainer
var _deck_cards_box: VBoxContainer
var _inspect_modal: CardInspectModal
var _code_edit: LineEdit
var _scrap_lbl: Label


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

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 14)
	margin.add_theme_constant_override("margin_right", 14)
	margin.add_theme_constant_override("margin_top", 10)
	margin.add_theme_constant_override("margin_bottom", 10)
	add_child(margin)

	var root_vb := VBoxContainer.new()
	root_vb.add_theme_constant_override("separation", 8)
	margin.add_child(root_vb)

	# Row 1: Top Header + Coalition Faction Toggles + Save
	var top_hb := HBoxContainer.new()
	top_hb.add_theme_constant_override("separation", 8)
	root_vb.add_child(top_hb)

	var back_btn := Button.new()
	back_btn.text = "← HUB"
	ThemePalette.apply_button_theme(back_btn, ThemePalette.TEXT_MUTED)
	back_btn.pressed.connect(func():
		NoirAudio.play_sfx("click")
		back_requested.emit()
	)
	top_hb.add_child(back_btn)

	_name_edit = LineEdit.new()
	_name_edit.custom_minimum_size = Vector2(132, 0)
	_name_edit.placeholder_text = "Wardeck Name"
	_name_edit.text_changed.connect(func(t): _current_deck["name"] = t)
	top_hb.add_child(_name_edit)

	var fidx := 1
	for fid in CardDB.faction_order:
		var f: Dictionary = CardDB.get_faction(fid)
		var btn := Button.new()
		btn.toggle_mode = true
		btn.text = "%02d %s" % [fidx, str(f["name"]).replace("The ", "").replace("House ", "").replace(" Syndicate", "").replace(" Choir", "").replace(" Chorus", "").to_upper()]
		ThemePalette.apply_button_theme(btn, ThemePalette.faction_color(fid))
		btn.add_theme_font_size_override("font_size", 11)
		btn.toggled.connect(_on_faction_toggled.bind(fid))
		_faction_btns[fid] = btn
		top_hb.add_child(btn)
		fidx += 1

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_hb.add_child(spacer)

	_scrap_lbl = Label.new()
	ThemePalette.style_mono_label(_scrap_lbl, 12, ThemePalette.SIGNAL_CYAN)
	top_hb.add_child(_scrap_lbl)

	var save_btn := Button.new()
	save_btn.text = "SAVE DECK"
	ThemePalette.apply_solid_cta_button(save_btn, ThemePalette.SIGNAL_VOLT)
	save_btn.pressed.connect(func():
		NoirAudio.play_sfx("deploy")
		ProfileStore.save_deck(_current_deck)
		_refresh_deck_list()
	)
	top_hb.add_child(save_btn)

	# Row 2: Primary / HQ / Live Legality Bar
	var bar2 := PanelContainer.new()
	bar2.add_theme_stylebox_override("panel", ThemePalette.make_panel_style(ThemePalette.BG_PANEL, ThemePalette.LINE_CRISP, 1, 0, 6))
	root_vb.add_child(bar2)

	var row2 := HBoxContainer.new()
	row2.add_theme_constant_override("separation", 10)
	bar2.add_child(row2)

	var plbl := Label.new()
	plbl.text = "PRIMARY:"
	ThemePalette.style_expanded_label(plbl, 9, ThemePalette.TEXT_MUTED)
	row2.add_child(plbl)

	_primary_opt = OptionButton.new()
	_primary_opt.custom_minimum_size = Vector2(130, 0)
	_primary_opt.item_selected.connect(_on_primary_selected)
	row2.add_child(_primary_opt)

	var hqlbl := Label.new()
	hqlbl.text = "HQ:"
	ThemePalette.style_expanded_label(hqlbl, 9, ThemePalette.TEXT_MUTED)
	row2.add_child(hqlbl)

	_hq_opt = OptionButton.new()
	_hq_opt.custom_minimum_size = Vector2(150, 0)
	_hq_opt.item_selected.connect(_on_hq_selected)
	row2.add_child(_hq_opt)

	_status_lbl = Label.new()
	ThemePalette.style_mono_label(_status_lbl, 12, ThemePalette.PHOSPHOR)
	row2.add_child(_status_lbl)

	_errors_lbl = Label.new()
	_errors_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_errors_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_errors_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_errors_lbl.add_theme_font_size_override("font_size", 11)
	row2.add_child(_errors_lbl)

	# 3-Column Body strictly sized for 1280px (185 + expand ~790 + 250 = 1225 < 1252!)
	var cols := HBoxContainer.new()
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cols.add_theme_constant_override("separation", 10)
	root_vb.add_child(cols)

	# LEFT: Saved Decks + JM1 Share Code
	var left_panel := PanelContainer.new()
	left_panel.custom_minimum_size = Vector2(185, 0)
	left_panel.add_theme_stylebox_override("panel", ThemePalette.make_panel_style(ThemePalette.BG_PANEL, ThemePalette.LINE_CRISP, 1, 0, 8))
	cols.add_child(left_panel)

	var left_vb := VBoxContainer.new()
	left_vb.add_theme_constant_override("separation", 6)
	left_panel.add_child(left_vb)

	var dl_hdr := Label.new()
	dl_hdr.text = "SAVED WARDECKS"
	ThemePalette.style_expanded_label(dl_hdr, 9, ThemePalette.SIGNAL_VOLT)
	left_vb.add_child(dl_hdr)

	var new_btn := Button.new()
	new_btn.text = "+ NEW WARDECK"
	ThemePalette.apply_button_theme(new_btn, ThemePalette.PHOSPHOR)
	new_btn.pressed.connect(_on_new_deck)
	left_vb.add_child(new_btn)

	var dl_scroll := ScrollContainer.new()
	dl_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left_vb.add_child(dl_scroll)
	_deck_list_box = VBoxContainer.new()
	_deck_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_deck_list_box.add_theme_constant_override("separation", 5)
	dl_scroll.add_child(_deck_list_box)

	_code_edit = LineEdit.new()
	_code_edit.placeholder_text = "JM1:... deck code"
	left_vb.add_child(_code_edit)

	var code_hb := HBoxContainer.new()
	code_hb.add_theme_constant_override("separation", 4)
	left_vb.add_child(code_hb)

	var copy_btn := Button.new()
	copy_btn.text = "COPY"
	copy_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ThemePalette.apply_button_theme(copy_btn, ThemePalette.BIO_TEAL)
	copy_btn.pressed.connect(func():
		var code := WardeckValidator.encode_deck_code(_current_deck)
		_code_edit.text = code
		DisplayServer.clipboard_set(code)
		_errors_lbl.text = "JM1 code copied!"
		_errors_lbl.add_theme_color_override("font_color", ThemePalette.PHOSPHOR)
	)
	code_hb.add_child(copy_btn)

	var imp_btn := Button.new()
	imp_btn.text = "LOAD"
	imp_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ThemePalette.apply_button_theme(imp_btn, ThemePalette.AMBER)
	imp_btn.pressed.connect(func():
		var dec := WardeckValidator.decode_deck_code(_code_edit.text)
		if dec.is_empty():
			NoirAudio.play_sfx("error")
			_errors_lbl.text = "Invalid JM1 code"
			return
		_current_deck = dec
		ProfileStore.save_deck(_current_deck)
		refresh()
	)
	code_hb.add_child(imp_btn)

	# CENTER: 2:3 Vertical Card Grid (5 columns of 138x204 fits ~740px!)
	var mid_vb := VBoxContainer.new()
	mid_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mid_vb.add_theme_constant_override("separation", 6)
	cols.add_child(mid_vb)

	var filt_hb := HBoxContainer.new()
	filt_hb.add_theme_constant_override("separation", 3)
	mid_vb.add_child(filt_hb)
	for ft in ["all", "unit", "hero", "facility", "tech", "tactic", "event", "gold", "merc"]:
		var fb := Button.new()
		fb.text = "FAC" if ft == "facility" else ft.to_upper()
		var fc := ThemePalette.AMBER if ft in ["all", "gold"] else (ThemePalette.SIGNAL_CYAN if ft == "merc" else ThemePalette.BORDER_BRIGHT)
		ThemePalette.apply_button_theme(fb, fc)
		fb.add_theme_font_size_override("font_size", 10)
		fb.pressed.connect(func():
			_filter_type = ft
			_rebuild_catalog()
		)
		filt_hb.add_child(fb)

	var unowned_chk := CheckBox.new()
	unowned_chk.text = "Unowned"
	unowned_chk.add_theme_font_size_override("font_size", 10)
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
	tip_r.text = "L:Add · R:3D Foil"
	tip_r.add_theme_font_size_override("font_size", 10)
	tip_r.add_theme_color_override("font_color", ThemePalette.BIO_TEAL)
	filt_hb.add_child(tip_r)

	var cat_scroll := ScrollContainer.new()
	cat_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cat_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	mid_vb.add_child(cat_scroll)

	_catalog_grid = GridContainer.new()
	_catalog_grid.columns = 5
	_catalog_grid.add_theme_constant_override("h_separation", 8)
	_catalog_grid.add_theme_constant_override("v_separation", 8)
	cat_scroll.add_child(_catalog_grid)

	# RIGHT: Deck Roster List
	var right_panel := PanelContainer.new()
	right_panel.custom_minimum_size = Vector2(246, 0)
	right_panel.add_theme_stylebox_override("panel", ThemePalette.make_panel_style(ThemePalette.BG_PANEL, ThemePalette.BORDER_DIM, 1, 3, 8))
	cols.add_child(right_panel)

	var r_vb := VBoxContainer.new()
	r_vb.add_theme_constant_override("separation", 6)
	right_panel.add_child(r_vb)

	var r_hdr := Label.new()
	r_hdr.text = "WARDECK ROSTER (CLICK REMOVE)"
	ThemePalette.style_header_label(r_hdr, 12, ThemePalette.PHOSPHOR)
	r_vb.add_child(r_hdr)

	var dc_scroll := ScrollContainer.new()
	dc_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	r_vb.add_child(dc_scroll)
	_deck_cards_box = VBoxContainer.new()
	_deck_cards_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_deck_cards_box.add_theme_constant_override("separation", 3)
	dc_scroll.add_child(_deck_cards_box)

	var chrome := GraphicChrome.new()
	chrome.accent_color = ThemePalette.SIGNAL_VOLT
	chrome.show_bottom_ruler = true
	chrome.sector_code = "ARCHITECT // 1-3 COALITION"
	add_child(chrome)

	_inspect_modal = CardInspectModal.new()
	_inspect_modal.foil_crafted.connect(func(_cid): refresh())
	add_child(_inspect_modal)


func _load_active_deck() -> void:
	_current_deck = ProfileStore.get_active_deck()
	refresh()


func refresh() -> void:
	ProfileStore.ensure_loaded()
	if _current_deck.is_empty():
		_current_deck = ProfileStore.get_active_deck()
	_scrap_lbl.text = "SCRAP: %d" % int(ProfileStore.data.get("scrap", 0))
	_name_edit.text = str(_current_deck.get("name", "Custom Wardeck"))

	var facs: Array = _current_deck.get("factions", ["riverine"])
	for fid in _faction_btns.keys():
		var b: Button = _faction_btns[fid]
		b.set_pressed_no_signal(facs.has(fid))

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
				_errors_lbl.text = "Max 3 factions per Coalition!"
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
	for d in ProfileStore.data.get("decks", []):
		var hb := HBoxContainer.new()
		hb.add_theme_constant_override("separation", 3)
		_deck_list_box.add_child(hb)

		var btn := Button.new()
		btn.text = str(d["name"])
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var is_cur := str(d["id"]) == str(_current_deck.get("id", ""))
		ThemePalette.apply_button_theme(btn, ThemePalette.PHOSPHOR if is_cur else ThemePalette.AMBER)
		btn.pressed.connect(func():
			_current_deck = d.duplicate(true)
			ProfileStore.set_active_deck(str(d["id"]))
			refresh()
		)
		hb.add_child(btn)

		if ProfileStore.data["decks"].size() > 1:
			var del := Button.new()
			del.text = "×"
			ThemePalette.apply_button_theme(del, ThemePalette.CRIMSON)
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

		# Quick craft button only if player doesn't own a copy yet
		if owned == 0:
			var ccost := int(ProfileStore.CRAFT_COST.get(str(card.get("rarity", "common")), 60))
			var cr_b := Button.new()
			cr_b.text = "CRAFT (%d)" % ccost
			ThemePalette.apply_button_theme(cr_b, ThemePalette.BIO_TEAL)
			cr_b.pressed.connect(func():
				var r := ProfileStore.craft_card(cid)
				if r["ok"]:
					NoirAudio.play_sfx("pack")
					refresh()
				else:
					NoirAudio.play_sfx("error")
					_errors_lbl.text = str(r.get("error", ""))
			)
			cell.add_child(cr_b)


func _rebuild_deck_roster() -> void:
	for ch in _deck_cards_box.get_children():
		ch.queue_free()
	for entry in _current_deck.get("cards", []):
		var cid := str(entry["id"])
		var cnt := int(entry["count"])
		if cnt <= 0:
			continue
		var card := CardDB.get_card(cid)
		if card.is_empty():
			continue
		var fmark := "★ " if ProfileStore.get_foil_count(cid) > 0 else ""
		var btn := Button.new()
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.text = "%dx %s%s (%dp)" % [cnt, fmark, str(card["name"]), int(card["deck_points"]) * cnt]
		ThemePalette.apply_button_theme(btn, ThemePalette.faction_color(str(card["faction"])))
		btn.pressed.connect(func(): _remove_card_from_deck(cid))
		_deck_cards_box.add_child(btn)


func _refresh_validation() -> void:
	var val := WardeckValidator.validate(_current_deck, CardDB, 200, ProfileStore.data.get("owned_cards", {}), true)
	var st: Dictionary = val["stats"]
	var mode_name := "MONO (+1d)" if int(st["coalition_size"]) == 1 else ("DUAL" if int(st["coalition_size"]) == 2 else "TRI (T1–T2)")
	_status_lbl.text = "%s · %d/30–45 · %d/200p · %s" % [
		mode_name, int(st["card_count"]), int(st["points"]), "LEGAL" if val["valid"] else "INVALID"
	]
	_status_lbl.add_theme_color_override("font_color", ThemePalette.PHOSPHOR if val["valid"] else ThemePalette.AMBER)
	if val["valid"]:
		_errors_lbl.text = "Ready for Solo & P2P"
		_errors_lbl.add_theme_color_override("font_color", ThemePalette.PHOSPHOR)
	else:
		_errors_lbl.text = str(val["errors"][0])
		_errors_lbl.add_theme_color_override("font_color", ThemePalette.CRIMSON)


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
