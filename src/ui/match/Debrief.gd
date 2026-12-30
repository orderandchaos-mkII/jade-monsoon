extends Control

const Chrome = preload("res://src/ui/match/MatchChrome.gd")

signal exit_to_packs
signal exit_to_menu

var _gameover_top_bar: ColorRect
var _gameover_badge: Label
var title_label: Label
var _gameover_stat_rnd: Label
var _gameover_stat_vp: Label
var _gameover_stat_scrip: Label
var _gameover_body: RichTextLabel


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	z_index = 120
	visible = false
	var dim := ColorRect.new()
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.015, 0.024, 0.034, 0.88)
	add_child(dim)

	var wrap := CenterContainer.new()
	wrap.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(wrap)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(616, 490)
	var go_psb := ThemePalette.make_panel_style(ThemePalette.BG_CARBON, ThemePalette.LINE_BRIGHT, 1, 0, 0)
	go_psb.border_width_bottom = 3
	panel.add_theme_stylebox_override("panel", go_psb)
	wrap.add_child(panel)

	var frame_root := Control.new()
	frame_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	frame_root.clip_contents = true
	panel.add_child(frame_root)

	_gameover_top_bar = ColorRect.new()
	_gameover_top_bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_gameover_top_bar.offset_bottom = 4
	_gameover_top_bar.color = ThemePalette.SIGNAL_VOLT
	frame_root.add_child(_gameover_top_bar)

	var pad := MarginContainer.new()
	pad.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	pad.add_theme_constant_override("margin_left", 24)
	pad.add_theme_constant_override("margin_right", 24)
	pad.add_theme_constant_override("margin_top", 20)
	pad.add_theme_constant_override("margin_bottom", 20)
	frame_root.add_child(pad)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 12)
	pad.add_child(vb)

	var rib := HBoxContainer.new()
	rib.add_theme_constant_override("separation", 8)
	vb.add_child(rib)

	_gameover_badge = Label.new()
	_gameover_badge.text = "AFTER-ACTION DEBRIEF // VESPERA-IV"
	_gameover_badge.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ThemePalette.style_expanded_label(_gameover_badge, 9, ThemePalette.SIGNAL_CYAN)
	rib.add_child(_gameover_badge)
	rib.add_child(GraphicChrome.make_signal_barcode("DEBRIEF_JM", ThemePalette.BONE_WHITE * Color(1, 1, 1, 0.28), 54.0, 16.0))
	rib.add_child(GraphicChrome.make_data_matrix("JM_DEBRIEF", ThemePalette.BONE_WHITE * Color(1, 1, 1, 0.34), 20.0))

	title_label = Label.new()
	title_label.text = "VICTORY ON VP"
	ThemePalette.style_title_label(title_label, 44, ThemePalette.SIGNAL_VOLT)
	title_label.remove_theme_color_override("font_shadow_color")
	vb.add_child(title_label)

	vb.add_child(GraphicChrome.make_ruler_strip(ThemePalette.SIGNAL_VOLT, 8.0, 0.50, true))

	var go_stats := HBoxContainer.new()
	go_stats.add_theme_constant_override("separation", 6)
	vb.add_child(go_stats)
	_gameover_stat_rnd = Chrome.add_stat(go_stats, "01 // ROUNDS", "00", ThemePalette.BONE_WHITE)
	_gameover_stat_vp = Chrome.add_stat(go_stats, "02 // FINAL VP", "00–00", ThemePalette.SIGNAL_VOLT)
	_gameover_stat_scrip = Chrome.add_stat(go_stats, "03 // SCRIP PAYOUT", "+000", ThemePalette.SIGNAL_VOLT)

	var body_panel := PanelContainer.new()
	body_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body_panel.add_theme_stylebox_override("panel", ThemePalette.make_panel_style(Color(0.025, 0.034, 0.044, 0.96), ThemePalette.LINE_CRISP, 1, 0, 10))
	vb.add_child(body_panel)

	_gameover_body = RichTextLabel.new()
	_gameover_body.bbcode_enabled = true
	_gameover_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_gameover_body.add_theme_font_size_override("normal_font_size", 12)
	body_panel.add_child(_gameover_body)

	var btn_hb := HBoxContainer.new()
	btn_hb.add_theme_constant_override("separation", 10)
	vb.add_child(btn_hb)

	var packs_b := Button.new()
	packs_b.text = "SUPPLY REQUISITION"
	packs_b.custom_minimum_size = Vector2(0, 42)
	packs_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ThemePalette.apply_solid_cta_button(packs_b, ThemePalette.SIGNAL_VOLT)
	packs_b.add_theme_font_size_override("font_size", 16)
	packs_b.pressed.connect(func():
		NetworkManager.disconnect_session()
		exit_to_packs.emit()
	)
	btn_hb.add_child(packs_b)

	var menu_b := Button.new()
	menu_b.text = "COMMAND HUB"
	menu_b.custom_minimum_size = Vector2(0, 42)
	menu_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ThemePalette.apply_button_theme(menu_b, ThemePalette.BONE_WHITE)
	menu_b.add_theme_font_size_override("font_size", 13)
	menu_b.pressed.connect(func():
		NetworkManager.disconnect_session()
		exit_to_menu.emit()
	)
	btn_hb.add_child(menu_b)


func show_result(view: Dictionary) -> void:
	if visible:
		return
	var viewer := int(view["viewer"])
	var won := int(view["winner"]) == viewer
	var wtype := str(view.get("win_type", ""))
	var reason_raw := str(view.get("win_reason", ""))
	var title_txt := "VICTORY" if won else "DEFEAT"
	match wtype:
		"hq":
			title_txt = "ENEMY HQ DESTROYED" if won else "YOUR HQ FELL"
		"vp":
			title_txt = "VICTORY ON VP" if won else "DEFEAT ON VP"
		"round_limit":
			title_txt = "VICTORY — VP DECISION" if won else "DEFEAT — VP DECISION"
		"clock":
			title_txt = "VICTORY — TIME OUT" if won else "TIME EXPIRED"
		"forfeit":
			title_txt = "OPPONENT FORFEITED" if won else "MATCH FORFEITED"
		"tutorial":
			title_txt = "DRILL COMPLETE" if won else "DRILL FAILED"

	var reward := NetworkManager.claim_match_rewards_once()
	_gameover_top_bar.color = ThemePalette.SIGNAL_VOLT if won else ThemePalette.SIGNAL_RED
	_gameover_badge.text = ("VICTORY // AFTER-ACTION DEBRIEF" if won else "DEFEAT // AFTER-ACTION DEBRIEF")
	_gameover_badge.add_theme_color_override("font_color", ThemePalette.SIGNAL_CYAN if won else ThemePalette.SIGNAL_RED)
	title_label.text = title_txt
	title_label.add_theme_color_override("font_color", ThemePalette.SIGNAL_VOLT if won else ThemePalette.SIGNAL_RED)

	_gameover_stat_rnd.text = "%02d" % int(view["round"])
	_gameover_stat_vp.text = "%02d – %02d" % [int(view["players"][viewer]["vp"]), int(view["players"][1 - viewer]["vp"])]
	var payout := int(reward.get("total_scrip", 0))
	_gameover_stat_scrip.text = "+%d" % payout if payout > 0 else "0"

	var report: Array[String] = ["[b]%s[/b]" % reason_raw.to_upper().replace("[", "[lb]")]
	if view.has("revealed_personality"):
		report.append("Your opponent was [b]%s[/b]." % str(view.revealed_personality).capitalize().replace("[", "[lb]"))
	report.append("")
	if wtype == "forfeit" and not won:
		report.append("Forfeiting ends the match without rewards or mission progress.")
	elif reward.has("first_time"):
		if reward["first_time"]:
			report.append("[color=#C8FF2E]First completion   +%d Scrip[/color]" % int(reward["total_scrip"]))
			if reward.get("bonus_pack", false):
				report.append("1 bonus pack added to Supply Requisition.")
		else:
			report.append("You already collected the first completion reward for this drill.")
	elif not reward.is_empty():
		for item in [["base_scrip", "Match completed"], ["win_bonus", "Victory"], ["vp_bonus", "Victory points (up to %d)" % ProfileStore.VP_SCRIP_LIMIT]]:
			var scrip := int(reward.get(item[0], 0))
			if scrip > 0:
				report.append("%s   [color=#C8FF2E]+%d Scrip[/color]" % [item[1], scrip])
		for task in reward.get("completed_missions", []):
			report.append("%s · %s   [color=#C8FF2E]+%d Scrip[/color]" % [
				str(task.period).capitalize(), task.title, int(task.reward)])
		for task in reward.get("mission_progress", []):
			report.append("%s · %s   [color=#56D8EA]%d/%d[/color]" % [
				str(task.period).capitalize(), task.title, int(task.progress), int(task.goal)])
	if payout > 0:
		var wallet := int(ProfileStore.data.scrip)
		var packs := wallet / ProfileStore.PACK_PRICE_SCRIP
		var status := "%d more to buy a pack" % (ProfileStore.PACK_PRICE_SCRIP - wallet)
		if packs > 0:
			status = "Enough for %d pack%s" % [packs, "" if packs == 1 else "s"]
		report.append("\n[b]Wallet   %d Scrip[/b]   ·   %s" % [wallet, status])
	_gameover_body.text = "\n".join(report)
	show()


func disconnected(reason: String) -> void:
	if visible:
		return
	title_label.text = "LINK SEVERED"
	_gameover_top_bar.color = ThemePalette.SIGNAL_RED
	_gameover_badge.text = "CONNECTION LOST"
	for stat in [_gameover_stat_scrip, _gameover_stat_rnd, _gameover_stat_vp]:
		stat.text = "—"
	_gameover_body.text = reason.replace("[", "[lb]")
	show()
