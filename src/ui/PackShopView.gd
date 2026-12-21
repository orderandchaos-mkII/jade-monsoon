class_name PackShopView
extends Control

## Tactile Collectible Booster Pack Opener with Illustrated Foil Wrappers,
## Card-Back Anticipation Auras, 3D Card-Flip Reveal, and 3D Holo Inspection (fits 1280x720).

signal back_requested()

var _selected_pack_id: String = "supply_drop"
var _scrip_lbl: Label
var _scrap_lbl: Label
var _pack_art: TextureRect
var _pack_title_lbl: Label
var _pack_sub_lbl: Label
var _open_free_btn: Button
var _buy_open_btn: Button
var _flip_all_btn: Button
var _reveal_box: HBoxContainer
var _reveal_status: Label
var _flash_rect: ColorRect
var _inspect_modal: CardInspectModal
var _revealed_widgets: Array[ParallaxCardStage] = []
var _pack_btns: Dictionary = {}


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build_ui()
	ProfileStore.profile_changed.connect(refresh)
	refresh()


func _build_ui() -> void:
	# Atmospheric dimmed key art backdrop
	var key_tex := CardDB.get_ui_art("title_keyart")
	if key_tex != null:
		var bg := TextureRect.new()
		bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		bg.texture = key_tex
		bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		bg.modulate = Color(0.22, 0.25, 0.28, 1.0)
		add_child(bg)
	else:
		var bg0 := ColorRect.new()
		bg0.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		bg0.color = ThemePalette.BG_VOID
		add_child(bg0)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 24)
	margin.add_theme_constant_override("margin_right", 24)
	margin.add_theme_constant_override("margin_top", 16)
	margin.add_theme_constant_override("margin_bottom", 16)
	add_child(margin)

	var root_vb := VBoxContainer.new()
	root_vb.add_theme_constant_override("separation", 12)
	margin.add_child(root_vb)

	# Top Bar
	var top_hb := HBoxContainer.new()
	top_hb.add_theme_constant_override("separation", 14)
	root_vb.add_child(top_hb)

	var back_btn := Button.new()
	back_btn.text = "← HUB"
	ThemePalette.apply_button_theme(back_btn, ThemePalette.TEXT_MUTED)
	back_btn.pressed.connect(func():
		NoirAudio.play_sfx("click")
		back_requested.emit()
	)
	top_hb.add_child(back_btn)

	var hdr_box := GraphicChrome.make_index_header("03", "SUPPLY REQUISITION", "HOLOGRAPHIC FOIL DROPS", ThemePalette.SIGNAL_VOLT)
	hdr_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_hb.add_child(hdr_box)

	_scrip_lbl = Label.new()
	ThemePalette.style_mono_label(_scrip_lbl, 13, ThemePalette.AMBER, true)
	top_hb.add_child(_scrip_lbl)

	_scrap_lbl = Label.new()
	ThemePalette.style_mono_label(_scrap_lbl, 13, ThemePalette.BIO_TEAL, true)
	top_hb.add_child(_scrap_lbl)

	# Main Split: Left Pack Pedestal (310px) | Right Card Reveal Stage (expand)
	var body_hb := HBoxContainer.new()
	body_hb.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body_hb.add_theme_constant_override("separation", 18)
	root_vb.add_child(body_hb)

	# LEFT: Tactile Illustrated Booster Pack Pedestal
	var left_panel := PanelContainer.new()
	left_panel.custom_minimum_size = Vector2(310, 0)
	var lp_sb := ThemePalette.make_panel_style(ThemePalette.BG_PANEL_GLASS, ThemePalette.LINE_CRISP, 1, 0, 14)
	lp_sb.border_width_top = 3
	lp_sb.border_color = ThemePalette.SIGNAL_AMBER
	left_panel.add_theme_stylebox_override("panel", lp_sb)
	body_hb.add_child(left_panel)

	var lvb := VBoxContainer.new()
	lvb.add_theme_constant_override("separation", 8)
	left_panel.add_child(lvb)

	# Pack Selector Grid (2x3 compact buttons)
	var sel_grid := GridContainer.new()
	sel_grid.columns = 2
	sel_grid.add_theme_constant_override("h_separation", 6)
	sel_grid.add_theme_constant_override("v_separation", 6)
	lvb.add_child(sel_grid)

	for p in ProfileStore.PACK_CATALOG:
		var pid := str(p["id"])
		var b := Button.new()
		b.text = str(p["name"]).replace("Monsoon ", "").replace("House ", "").replace(" Dossier", "").replace(" Crate", "").replace(" Pod", "").replace(" Contraband", "").replace(" Telemetry Box", "")
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ThemePalette.apply_button_theme(b, Color(str(p["accent"])))
		b.pressed.connect(func():
			NoirAudio.play_sfx("click")
			_selected_pack_id = pid
			_refresh_pack_pedestal()
		)
		_pack_btns[pid] = b
		sel_grid.add_child(b)

	# Illustrated Foil Booster Pack Wrapper
	var art_center := CenterContainer.new()
	art_center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	lvb.add_child(art_center)

	var pack_holder := PanelContainer.new()
	pack_holder.custom_minimum_size = Vector2(180, 266)
	pack_holder.clip_contents = true
	pack_holder.add_theme_stylebox_override("panel", ThemePalette.make_panel_style(Color(0, 0, 0, 0.4), ThemePalette.AMBER, 2, 4, 2))
	art_center.add_child(pack_holder)

	_pack_art = TextureRect.new()
	_pack_art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pack_art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_pack_art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	var pmat := ShaderMaterial.new()
	pmat.shader = load("res://shaders/iridescent_foil.gdshader")
	pmat.set_shader_parameter("render_mode_id", 0)
	pmat.set_shader_parameter("holo_style", 2)
	pmat.set_shader_parameter("foil_intensity", 0.72)
	pmat.set_shader_parameter("accent_color", ThemePalette.AMBER)
	_pack_art.material = pmat
	pack_holder.add_child(_pack_art)

	_pack_title_lbl = Label.new()
	_pack_title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ThemePalette.style_title_label(_pack_title_lbl, 22, ThemePalette.BONE_WHITE)
	lvb.add_child(_pack_title_lbl)

	_pack_sub_lbl = Label.new()
	_pack_sub_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ThemePalette.style_grotesk_label(_pack_sub_lbl, 11, ThemePalette.TEXT_MUTED)
	lvb.add_child(_pack_sub_lbl)

	_open_free_btn = Button.new()
	_open_free_btn.text = "RIP FREE SUPPLY DROP"
	_open_free_btn.custom_minimum_size = Vector2(0, 40)
	ThemePalette.apply_solid_cta_button(_open_free_btn, ThemePalette.SIGNAL_VOLT)
	_open_free_btn.pressed.connect(func(): _open_pack("supply_drop", true))
	lvb.add_child(_open_free_btn)

	_buy_open_btn = Button.new()
	_buy_open_btn.text = "RIP PACK  (100 SCRIP)"
	_buy_open_btn.custom_minimum_size = Vector2(0, 38)
	ThemePalette.apply_button_theme(_buy_open_btn, ThemePalette.SIGNAL_CYAN)
	_buy_open_btn.pressed.connect(func(): _open_pack(_selected_pack_id, false))
	lvb.add_child(_buy_open_btn)

	# RIGHT: Cinematic Card Flip & Holo Inspection Table
	var right_panel := PanelContainer.new()
	right_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_panel.add_theme_stylebox_override("panel", ThemePalette.make_panel_style(ThemePalette.BG_PANEL_GLASS, ThemePalette.LINE_BRIGHT, 1, 0, 16))
	body_hb.add_child(right_panel)

	var rvb := VBoxContainer.new()
	rvb.add_theme_constant_override("separation", 12)
	right_panel.add_child(rvb)

	var rhb := HBoxContainer.new()
	rvb.add_child(rhb)

	_reveal_status = Label.new()
	_reveal_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_reveal_status.text = "Select a Supply Drop on the left and RIP PACK to unveil cards."
	ThemePalette.style_expanded_label(_reveal_status, 10, ThemePalette.BONE_WHITE)
	rhb.add_child(_reveal_status)

	_flip_all_btn = Button.new()
	_flip_all_btn.text = "REVEAL ALL"
	_flip_all_btn.visible = false
	ThemePalette.apply_solid_cta_button(_flip_all_btn, ThemePalette.SIGNAL_VOLT)
	_flip_all_btn.pressed.connect(_flip_all_cards)
	rhb.add_child(_flip_all_btn)

	rvb.add_child(GraphicChrome.make_hatch_divider(ThemePalette.SIGNAL_VOLT, 5.0))

	var center_stage := CenterContainer.new()
	center_stage.size_flags_vertical = Control.SIZE_EXPAND_FILL
	center_stage.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rvb.add_child(center_stage)

	_reveal_box = HBoxContainer.new()
	_reveal_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_reveal_box.add_theme_constant_override("separation", 0)
	center_stage.add_child(_reveal_box)

	var tip := Label.new()
	tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tip.text = "Click face-down cards to flip  ·  Click any revealed card to open the 3D Holographic Tilt Showcase"
	tip.add_theme_font_size_override("font_size", 11)
	tip.add_theme_color_override("font_color", ThemePalette.TEXT_MUTED)
	rvb.add_child(tip)

	# White-Gold Tear Flash Overlay
	_flash_rect = ColorRect.new()
	_flash_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_flash_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_flash_rect.color = Color(1.0, 0.92, 0.72, 0.0)
	add_child(_flash_rect)

	var chrome := GraphicChrome.new()
	chrome.accent_color = ThemePalette.SIGNAL_VOLT
	chrome.show_bottom_ruler = true
	chrome.sector_code = "REQ.CHAMBER // DROP_09"
	add_child(chrome)

	_inspect_modal = CardInspectModal.new()
	add_child(_inspect_modal)


func refresh() -> void:
	ProfileStore.ensure_loaded()
	_scrip_lbl.text = "SCRIP: %d" % int(ProfileStore.data.get("scrip", 0))
	_scrap_lbl.text = "SCRAP: %d" % int(ProfileStore.data.get("scrap", 0))
	var unop: int = ProfileStore.data.get("unopened_packs", []).size()
	_open_free_btn.visible = unop > 0
	_open_free_btn.text = "RIP FREE SUPPLY DROP  (%d LEFT)" % unop
	_refresh_pack_pedestal()


func _refresh_pack_pedestal() -> void:
	var info := ProfileStore.get_pack_info(_selected_pack_id)
	_pack_title_lbl.text = str(info["name"]).to_upper()
	_pack_sub_lbl.text = str(info["subtitle"])
	_buy_open_btn.text = "RIP PACK  (%d SCRIP)" % int(info["price"])
	var tex_name := "pack_supply" if _selected_pack_id == "supply_drop" else "pack_dossier"
	_pack_art.texture = CardDB.get_ui_art(tex_name)


func _open_pack(pack_id: String, use_unopened: bool) -> void:
	var res := ProfileStore.buy_and_open_pack(pack_id, use_unopened)
	if not res["ok"]:
		NoirAudio.play_sfx("error")
		_reveal_status.text = "DENIED: " + str(res.get("error", ""))
		return
	NoirAudio.play_sfx("pack")

	# Brief bright pack-rip flash
	if DisplayServer.get_name() != "headless":
		_flash_rect.color = Color(1.0, 0.90, 0.65, 0.55)
		var ftw := create_tween()
		ftw.tween_property(_flash_rect, "color:a", 0.0, 0.35)

	var foil_hits := 0
	for item in res["pulled"]:
		if bool(item.get("is_foil", false)):
			foil_hits += 1

	_reveal_status.text = "CRATE UNSEALED [%s] — %s" % [
		str(res["pack"]["name"]).to_upper(),
		("★ %d HOLOGRAPHIC SIGNAL%s DETECTED!" % [foil_hits, "S" if foil_hits > 1 else ""]) if foil_hits > 0 else "Click cards to flip!"
	]
	_flip_all_btn.visible = true

	for ch in _reveal_box.get_children():
		ch.queue_free()
	_revealed_widgets.clear()

	var idx := 0
	for item in res["pulled"]:
		var card: Dictionary = item["card"]
		var is_f := bool(item.get("is_foil", false))
		var rarity := str(card.get("rarity", "common"))
		var badge := ""
		if int(item["salvaged_scrap"]) > 0:
			badge = "+%d SCRAP" % int(item["salvaged_scrap"])
		elif is_f and rarity == "epic":
			badge = "✦ PRISMATIC!"
		elif is_f:
			badge = "★ HOLO FOIL!"
		elif bool(item["is_new"]):
			badge = "NEW"

		var stage := ParallaxCardStage.new()
		# 3D layered parallax card stage (150x225 card + 11x14 transparent tilt padding -> 5 * 172 = 860px fits 1280x720!)
		stage.setup(card, idx, badge, is_f, false, true, Vector2(150, 225), Vector2(11, 14))
		stage.card_clicked.connect(func(cd, _i):
			if stage.face_down:
				NoirAudio.play_sfx("deploy" if is_f else "click")
				stage.flip_face_up()
			else:
				_inspect_modal.show_card(cd, is_f, true)
		)
		stage.card_inspect_requested.connect(func(cd, fl): _inspect_modal.show_card(cd, fl, true))
		_reveal_box.add_child(stage)
		_revealed_widgets.append(stage)

		if DisplayServer.get_name() != "headless":
			stage.modulate = Color(1, 1, 1, 0)
			stage.scale = Vector2(0.84, 0.84)
			var tw := create_tween()
			tw.tween_interval(float(idx) * 0.07)
			tw.set_parallel(true)
			tw.tween_property(stage, "modulate", Color(1, 1, 1, 1), 0.20)
			tw.tween_property(stage, "scale", Vector2.ONE, 0.24).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		idx += 1


func _flip_all_cards() -> void:
	NoirAudio.play_sfx("pack")
	for i in range(_revealed_widgets.size()):
		var cw := _revealed_widgets[i]
		if cw.face_down:
			if DisplayServer.get_name() == "headless":
				cw.flip_face_up()
			else:
				var tw := create_tween()
				tw.tween_interval(float(i) * 0.11)
				tw.tween_callback(cw.flip_face_up)
	_flip_all_btn.visible = false
