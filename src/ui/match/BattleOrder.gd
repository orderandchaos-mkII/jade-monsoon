extends Control

const Chrome = preload("res://src/ui/match/MatchChrome.gd")

var _battle_order_list: VBoxContainer
var _battle_order_sub: Label


func _ready() -> void:
	Chrome.cover_board(self, 22)
	var dim := ColorRect.new()
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.015, 0.022, 0.032, 0.78)
	add_child(dim)

	var wrap := CenterContainer.new()
	wrap.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(wrap)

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


func refresh(view: Dictionary) -> void:
	var phase := str(view.get("phase", ""))
	if phase != "combat_order":
		visible = false
		return
	visible = true
	Chrome.clear(_battle_order_list)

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
