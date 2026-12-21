class_name MainMenuView
extends Control

## Tactical Industrial Graphic-Realism Full-Bleed Title Hub (1280x720).

signal open_lobby()
signal open_deck_builder()
signal open_pack_shop()

var _telemetry_lbl: Label
var _deck_lbl: Label
var _contracts_box: VBoxContainer
var _name_edit: LineEdit
var _mute_btn: Button
var _pack_btn: Button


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

	# 3. Left Architectural Carbon Scrim + Tactical Coordinate Chrome
	var scrim := Control.new()
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	scrim.draw.connect(func():
		var w := scrim.size.x
		var h := scrim.size.y
		for i in range(18):
			var t := float(i) / 18.0
			var x0 := w * 0.54 * t
			var sw := (w * 0.54) / 18.0 + 1.0
			scrim.draw_rect(Rect2(x0, 0, sw, h), Color(0.02, 0.028, 0.036, (1.0 - t) * (1.0 - t) * 0.92), true)
		# Crisp vertical Swiss architectural hairline separating menu column
		scrim.draw_line(Vector2(44, 24), Vector2(44, h - 54), Color(1, 1, 1, 0.14), 1.0)
		scrim.draw_rect(Rect2(0, h - 46, w, 46), Color(0.025, 0.032, 0.04, 0.90), true)
		scrim.draw_line(Vector2(0, h - 46), Vector2(w, h - 46), ThemePalette.LINE_CRISP, 1.0)
	)
	add_child(scrim)

	var chrome := GraphicChrome.new()
	chrome.accent_color = ThemePalette.SIGNAL_VOLT
	chrome.sector_code = "SYS.VESPERA-IV // BUILD 0.9"
	add_child(chrome)

	# 4. Editorial Graphic-Realism Title & Numbered Command Rail
	var left_vb := VBoxContainer.new()
	left_vb.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	left_vb.offset_left = 60
	left_vb.offset_right = 445
	left_vb.offset_top = 48
	left_vb.offset_bottom = -64
	left_vb.add_theme_constant_override("separation", 12)
	add_child(left_vb)

	# Stark Inverse Tactical Signal Tag
	var tag_hb := HBoxContainer.new()
	tag_hb.add_theme_constant_override("separation", 8)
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
	tag_l.text = "LIVE TELEMETRY"
	ThemePalette.style_mono_label(tag_l, 10, ThemePalette.BG_CARBON)
	tag_pill.add_child(tag_l)

	var coord_l := Label.new()
	coord_l.text = "VESPERA-IV // 2389.09"
	coord_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ThemePalette.style_mono_label(coord_l, 10, ThemePalette.SIGNAL_CYAN, true)
	tag_hb.add_child(coord_l)

	tag_hb.add_child(GraphicChrome.make_signal_barcode("VESPERA_IV_JM", ThemePalette.BONE_WHITE * Color(1, 1, 1, 0.7), 62.0, 15.0))

	# Monumental Stacked Poster Lockup (DINish Condensed Black, razor tight leading!)
	var title_stack := VBoxContainer.new()
	title_stack.add_theme_constant_override("separation", -14)
	left_vb.add_child(title_stack)

	var title_top := Label.new()
	title_top.text = "JADE"
	ThemePalette.style_title_label(title_top, 78, ThemePalette.BONE_WHITE)
	title_stack.add_child(title_top)

	var title_bot := Label.new()
	title_bot.text = "MONSOON"
	ThemePalette.style_title_label(title_bot, 78, ThemePalette.SIGNAL_VOLT)
	title_stack.add_child(title_bot)

	left_vb.add_child(GraphicChrome.make_hatch_divider(ThemePalette.SIGNAL_VOLT, 7.0))

	var tagline := Label.new()
	tagline.text = "HEX WARDECK STRATEGY // 1–3 FACTION COALITIONS // P2P"
	ThemePalette.style_expanded_label(tagline, 8, ThemePalette.TEXT_MUTED)
	left_vb.add_child(tagline)

	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 8)
	left_vb.add_child(gap)

	var deploy_btn := _make_menu_btn("01 // DEPLOY TO THEATER", "SOLO SKIRMISH & P2P TABLES", ThemePalette.SIGNAL_VOLT, func(): open_lobby.emit())
	ThemePalette.apply_solid_cta_button(deploy_btn, ThemePalette.SIGNAL_VOLT)
	deploy_btn.add_theme_font_size_override("font_size", 19)
	left_vb.add_child(deploy_btn)

	left_vb.add_child(_make_menu_btn("02 // WARDECK ARCHITECT", "1–3 FACTION COALITIONS · FORGE HOLO FOILS", ThemePalette.BONE_WHITE, func(): open_deck_builder.emit()))
	_pack_btn = _make_menu_btn("03 // SUPPLY REQUISITION", "UNSEAL HOLOGRAPHIC BOOSTER DROPS", ThemePalette.SIGNAL_CYAN, func(): open_pack_shop.emit())
	left_vb.add_child(_pack_btn)

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left_vb.add_child(spacer)

	# Compact Callsign + Audio Utility Strip
	var util_hb := HBoxContainer.new()
	util_hb.add_theme_constant_override("separation", 8)
	left_vb.add_child(util_hb)

	var cs_tag := Label.new()
	cs_tag.text = "ID:"
	ThemePalette.style_mono_label(cs_tag, 11, ThemePalette.TEXT_FAINT)
	util_hb.add_child(cs_tag)

	_name_edit = LineEdit.new()
	_name_edit.custom_minimum_size = Vector2(165, 30)
	_name_edit.placeholder_text = "CALLSIGN"
	_name_edit.text_submitted.connect(_on_name_changed)
	_name_edit.focus_exited.connect(func(): _on_name_changed(_name_edit.text))
	util_hb.add_child(_name_edit)

	_mute_btn = Button.new()
	_mute_btn.text = "AUDIO // ON"
	_mute_btn.custom_minimum_size = Vector2(104, 30)
	ThemePalette.apply_button_theme(_mute_btn, ThemePalette.LINE_BRIGHT)
	_mute_btn.pressed.connect(func():
		var m := NoirAudio.toggle_mute()
		_mute_btn.text = "AUDIO // OFF" if m else "AUDIO // ON"
	)
	util_hb.add_child(_mute_btn)

	# 5. Floating Telemetry Floating Field Contracts Node Card (Top-Right)
	var c_panel := PanelContainer.new()
	c_panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	c_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	c_panel.offset_right = -24
	c_panel.offset_top = 22
	c_panel.custom_minimum_size = Vector2(286, 0)
	var c_sb := ThemePalette.make_panel_style(Color(0.03, 0.04, 0.052, 0.88), ThemePalette.LINE_CRISP, 1, 0, 12)
	c_sb.border_width_top = 3
	c_sb.border_color = ThemePalette.SIGNAL_VOLT
	c_panel.add_theme_stylebox_override("panel", c_sb)
	add_child(c_panel)

	var c_vb := VBoxContainer.new()
	c_vb.add_theme_constant_override("separation", 6)
	c_panel.add_child(c_vb)

	var chdr_hb := HBoxContainer.new()
	c_vb.add_child(chdr_hb)
	var chdr := Label.new()
	chdr.text = "CONTRACTS // ACTIVE"
	chdr.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ThemePalette.style_expanded_label(chdr, 9, ThemePalette.SIGNAL_VOLT)
	chdr_hb.add_child(chdr)
	var ccode := Label.new()
	ccode.text = "03"
	ThemePalette.style_mono_label(ccode, 10, ThemePalette.TEXT_FAINT)
	chdr_hb.add_child(ccode)

	c_vb.add_child(GraphicChrome.make_hatch_divider(ThemePalette.SIGNAL_CYAN, 4.0))

	_contracts_box = VBoxContainer.new()
	_contracts_box.add_theme_constant_override("separation", 5)
	c_vb.add_child(_contracts_box)

	# 6. Bottom Monochrome Telemetry Rail
	var bot_hb := HBoxContainer.new()
	bot_hb.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bot_hb.offset_left = 60
	bot_hb.offset_right = -24
	bot_hb.offset_top = -36
	bot_hb.offset_bottom = -8
	bot_hb.add_theme_constant_override("separation", 20)
	add_child(bot_hb)

	_telemetry_lbl = Label.new()
	ThemePalette.style_mono_label(_telemetry_lbl, 11, ThemePalette.BONE_WHITE)
	bot_hb.add_child(_telemetry_lbl)

	_deck_lbl = Label.new()
	_deck_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_deck_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	ThemePalette.style_mono_label(_deck_lbl, 11, ThemePalette.SIGNAL_CYAN)
	bot_hb.add_child(_deck_lbl)


func _make_menu_btn(title: String, sub: String, accent: Color, cb: Callable) -> Button:
	var btn := Button.new()
	btn.custom_minimum_size = Vector2(360, 54)
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	btn.text = "%s\n%s" % [title, sub]
	ThemePalette.apply_button_theme(btn, accent)
	btn.add_theme_font_size_override("font_size", 15)
	btn.pressed.connect(func():
		NoirAudio.play_sfx("click")
		cb.call()
	)
	return btn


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
	var foil_total := 0
	for v in ProfileStore.data.get("owned_foils", {}).values():
		if int(v) > 0:
			foil_total += 1

	_telemetry_lbl.text = "SCRIP %04d   //   SCRAP %04d   //   ARCHIVE %d/%d   //   ★ HOLO %d" % [
		scrip, scrap, int(prog["owned"]), int(prog["total"]), foil_total
	]
	_pack_btn.text = "03 // SUPPLY REQUISITION  [%d READY]\nUNSEAL HOLOGRAPHIC BOOSTER DROPS" % packs if packs > 0 else "03 // SUPPLY REQUISITION\nUNSEAL HOLOGRAPHIC BOOSTER DROPS"

	var active := ProfileStore.get_active_deck()
	var val := WardeckValidator.validate(active, CardDB, 200)
	var facs: Array = active.get("factions", [])
	_deck_lbl.text = "ACTIVE WARDECK // %s  [%s · %d/200p]" % [
		str(active.get("name", "None")).to_upper(), "+".join(facs).to_upper(), int(val["stats"]["points"])
	]

	for ch in _contracts_box.get_children():
		ch.queue_free()
	for c in ProfileStore.data.get("contracts", []):
		var hb := HBoxContainer.new()
		hb.add_theme_constant_override("separation", 8)
		_contracts_box.add_child(hb)
		var done := bool(c.get("done", false))
		var dot := Label.new()
		dot.text = "●" if done else "○"
		ThemePalette.style_mono_label(dot, 11, ThemePalette.SIGNAL_VOLT if done else ThemePalette.SIGNAL_CYAN)
		hb.add_child(dot)
		var lbl := Label.new()
		lbl.text = str(c["title"]).to_upper()
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ThemePalette.style_mono_label(lbl, 10, ThemePalette.TEXT_FAINT if done else ThemePalette.BONE_WHITE)
		hb.add_child(lbl)
		var rew := Label.new()
		rew.text = "+%d" % int(c["reward"])
		ThemePalette.style_mono_label(rew, 10, ThemePalette.TEXT_FAINT if done else ThemePalette.SIGNAL_VOLT)
		hb.add_child(rew)
