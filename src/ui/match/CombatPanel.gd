extends Control

const Chrome = preload("res://src/ui/match/MatchChrome.gd")

signal inspect_requested(card: Dictionary)

const CombatDice = preload("res://src/ui/match/CombatDice.gd")
const CombatForces = preload("res://src/ui/match/CombatForces.gd")
const CombatSummary = preload("res://src/ui/match/CombatSummary.gd")

var _result_data: Dictionary = {}
var _resolved := false
var _details: Control
var _quick_button: Button
var _summary: CombatSummary
var _dice_panel: PanelContainer
var _combat_log_panel: PanelContainer
var _combat_log_toggle_btn: Button
var _combat_log_expanded: bool = false
var _combat_top_bar: ColorRect
var _combat_role_pill: PanelContainer
var _combat_role_pill_lbl: Label
var _combat_title: Label
var _combat_hex_lbl: Label
var _combat_stepper_host: HBoxContainer
var _combat_directive_panel: PanelContainer
var _combat_directive_pill: PanelContainer
var _combat_directive_pill_lbl: Label
var _combat_directive_lbl: Label
var _combat_att_panel: PanelContainer
var _combat_att_panel_box: CombatForces
var _combat_dice_box: CombatDice
var _combat_stack_panel: PanelContainer
var _combat_stack_hdr_lbl: Label
var _stack_hint: Label
var _combat_stack_count_lbl: Label
var _combat_stack_box: VBoxContainer
var _combat_log_count_lbl: Label
var _combat_log_box: VBoxContainer
var _combat_def_panel: PanelContainer
var _combat_def_panel_box: CombatForces
var _combat_btns_box: HBoxContainer
var _combat_cta_host: HBoxContainer
var _combat_fate_btn: Button = null
var _combat_counter_btn: Button = null
var _combat_cta_btn: Button = null


func _ready() -> void:
	Chrome.cover_board(self, 25)
	_summary = CombatSummary.new()
	_summary.review_requested.connect(_show_details)
	var dim := ColorRect.new()
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.012, 0.018, 0.028, 0.80)
	add_child(dim)

	var wrap := CenterContainer.new()
	wrap.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(wrap)

	_details = wrap
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(1204, 430)
	panel.add_theme_stylebox_override("panel", ThemePalette.make_panel_style(ThemePalette.BG_CARBON, ThemePalette.LINE_BRIGHT, 1, 0, 0))
	wrap.add_child(panel)

	var frame_root := Control.new()
	frame_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	frame_root.clip_contents = true
	panel.add_child(frame_root)

	_combat_top_bar = ColorRect.new()
	_combat_top_bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_combat_top_bar.offset_bottom = 4
	_combat_top_bar.color = ThemePalette.SIGNAL_VOLT
	_combat_top_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame_root.add_child(_combat_top_bar)

	var pad := MarginContainer.new()
	pad.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	pad.add_theme_constant_override("margin_left", 14)
	pad.add_theme_constant_override("margin_right", 14)
	pad.add_theme_constant_override("margin_top", 10)
	pad.add_theme_constant_override("margin_bottom", 8)
	frame_root.add_child(pad)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	pad.add_child(vb)

	var hdr_hb := HBoxContainer.new()
	hdr_hb.add_theme_constant_override("separation", 8)
	hdr_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_child(hdr_hb)

	_combat_role_pill = PanelContainer.new()
	var rp_sb := StyleBoxFlat.new()
	rp_sb.bg_color = ThemePalette.BONE_WHITE
	rp_sb.content_margin_left = 7
	rp_sb.content_margin_right = 7
	rp_sb.content_margin_top = 3
	rp_sb.content_margin_bottom = 3
	_combat_role_pill.add_theme_stylebox_override("panel", rp_sb)
	hdr_hb.add_child(_combat_role_pill)

	_combat_role_pill_lbl = Label.new()
	_combat_role_pill_lbl.text = "YOU: ATTACKER"
	ThemePalette.style_mono_label(_combat_role_pill_lbl, 10, ThemePalette.BG_CARBON, true)
	_combat_role_pill.add_child(_combat_role_pill_lbl)

	_combat_title = Label.new()
	_combat_title.text = "TACTICAL ENGAGEMENT"
	ThemePalette.style_title_label(_combat_title, 22, ThemePalette.BONE_WHITE)
	_combat_title.remove_theme_color_override("font_shadow_color")
	hdr_hb.add_child(_combat_title)

	var hex_pill := PanelContainer.new()
	var hp_sb := StyleBoxFlat.new()
	hp_sb.bg_color = ThemePalette.GRAPHITE_SURFACE
	hp_sb.border_color = ThemePalette.LINE_CRISP
	hp_sb.set_border_width_all(1)
	hp_sb.border_width_left = 3
	hp_sb.content_margin_left = 7
	hp_sb.content_margin_right = 7
	hp_sb.content_margin_top = 2
	hp_sb.content_margin_bottom = 2
	hex_pill.add_theme_stylebox_override("panel", hp_sb)
	hdr_hb.add_child(hex_pill)

	_combat_hex_lbl = Label.new()
	_combat_hex_lbl.text = "HEX [--]  ·  SECTOR"
	ThemePalette.style_mono_label(_combat_hex_lbl, 10, ThemePalette.BONE_WHITE, true)
	hex_pill.add_child(_combat_hex_lbl)

	var hdr_sp := Control.new()
	hdr_sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr_hb.add_child(hdr_sp)

	_combat_stepper_host = HBoxContainer.new()
	_combat_stepper_host.add_theme_constant_override("separation", 4)
	_combat_stepper_host.alignment = BoxContainer.ALIGNMENT_END
	hdr_hb.add_child(_combat_stepper_host)

	_quick_button = Button.new()
	_quick_button.text = "QUICK RESULTS"
	_quick_button.tooltip_text = "Solo only. Show results for four seconds, then continue automatically. Decisions always wait for you."
	_quick_button.toggle_mode = true
	ThemePalette.apply_button_theme(_quick_button, ThemePalette.SIGNAL_VOLT)
	_quick_button.add_theme_font_size_override("font_size", 10)
	_quick_button.toggled.connect(func(pressed: bool):
		_quick_button.text = "QUICK ✓" if pressed else "QUICK RESULTS"
		# Starting quick mode on a result should also shorten the current review.
		if pressed and _resolved:
			_show_summary()
	)
	hdr_hb.add_child(_quick_button)
	_combat_log_toggle_btn = Button.new()
	_combat_log_toggle_btn.text = "LOG (0)"
	_combat_log_toggle_btn.custom_minimum_size = Vector2(68, 22)
	_combat_log_toggle_btn.tooltip_text = "Toggle step-by-step battle play-by-play log"
	ThemePalette.apply_button_theme(_combat_log_toggle_btn, ThemePalette.LINE_BRIGHT)
	_combat_log_toggle_btn.add_theme_font_size_override("font_size", 9)
	_combat_log_toggle_btn.pressed.connect(func():
		NoirAudio.play_sfx("click")
		_combat_log_expanded = not _combat_log_expanded

		_update_log_visibility()
	)
	hdr_hb.add_child(_combat_log_toggle_btn)

	# Dynamic plain-english priority & opponent-action banner
	_combat_directive_panel = PanelContainer.new()
	var dir_sb := StyleBoxFlat.new()
	dir_sb.bg_color = ThemePalette.GRAPHITE_SURFACE
	dir_sb.border_color = ThemePalette.SIGNAL_VOLT
	dir_sb.set_border_width_all(1)
	dir_sb.border_width_left = 4
	dir_sb.content_margin_left = 8
	dir_sb.content_margin_right = 10
	dir_sb.content_margin_top = 4
	dir_sb.content_margin_bottom = 4
	_combat_directive_panel.add_theme_stylebox_override("panel", dir_sb)
	vb.add_child(_combat_directive_panel)

	var dir_hb := HBoxContainer.new()
	dir_hb.add_theme_constant_override("separation", 9)
	dir_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	_combat_directive_panel.add_child(dir_hb)

	_combat_directive_pill = PanelContainer.new()
	var dp_sb := StyleBoxFlat.new()
	dp_sb.bg_color = ThemePalette.SIGNAL_VOLT
	dp_sb.content_margin_left = 7
	dp_sb.content_margin_right = 7
	dp_sb.content_margin_top = 2
	dp_sb.content_margin_bottom = 2
	_combat_directive_pill.add_theme_stylebox_override("panel", dp_sb)
	dir_hb.add_child(_combat_directive_pill)

	_combat_directive_pill_lbl = Label.new()
	_combat_directive_pill_lbl.text = "▶ YOUR TURN"
	ThemePalette.style_mono_label(_combat_directive_pill_lbl, 10, ThemePalette.BG_CARBON, true)
	_combat_directive_pill.add_child(_combat_directive_pill_lbl)

	_combat_directive_lbl = Label.new()
	_combat_directive_lbl.text = "REVIEW FORCES & ROLL DICE."
	_combat_directive_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_combat_directive_lbl.clip_text = true
	_combat_directive_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	ThemePalette.style_mono_label(_combat_directive_lbl, 11, ThemePalette.BONE_WHITE, true)
	dir_hb.add_child(_combat_directive_lbl)

	# 3-column tactical battle arena: attacker
	var sides := HBoxContainer.new()
	sides.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sides.add_theme_constant_override("separation", 8)
	vb.add_child(sides)

	# Left column: attacker force cards
	_combat_att_panel = PanelContainer.new()
	_combat_att_panel.custom_minimum_size = Vector2(344, 0)
	var att_sb := ThemePalette.make_panel_style(ThemePalette.BG_PANEL, ThemePalette.LINE_CRISP, 1, 0, 7)
	att_sb.border_width_top = 3
	_combat_att_panel.add_theme_stylebox_override("panel", att_sb)
	sides.add_child(_combat_att_panel)

	_combat_att_panel_box = CombatForces.new()
	_combat_att_panel_box.inspect_requested.connect(inspect_requested.emit)
	_combat_att_panel_box.add_theme_constant_override("separation", 5)
	_combat_att_panel.add_child(_combat_att_panel_box)

	var center_vb := VBoxContainer.new()
	center_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center_vb.size_flags_vertical = Control.SIZE_EXPAND_FILL
	center_vb.add_theme_constant_override("separation", 6)
	sides.add_child(center_vb)

	_dice_panel = PanelContainer.new()
	var dice_sb := ThemePalette.make_panel_style(Color(0.045, 0.048, 0.052, 0.99), ThemePalette.LINE_BRIGHT, 1, 0, 7)
	dice_sb.border_width_top = 3
	dice_sb.border_color = ThemePalette.SIGNAL_VOLT
	_dice_panel.add_theme_stylebox_override("panel", dice_sb)
	center_vb.add_child(_dice_panel)

	_combat_dice_box = CombatDice.new()
	_combat_dice_box.add_theme_constant_override("separation", 5)
	_dice_panel.add_child(_combat_dice_box)

	_combat_stack_panel = PanelContainer.new()
	var st_sb := ThemePalette.make_panel_style(ThemePalette.BG_PANEL, ThemePalette.SIGNAL_VOLT * Color(1, 1, 1, 0.72), 1, 0, 6)
	st_sb.border_width_left = 3
	_combat_stack_panel.add_theme_stylebox_override("panel", st_sb)
	center_vb.add_child(_combat_stack_panel)

	var st_vb := VBoxContainer.new()
	st_vb.add_theme_constant_override("separation", 4)
	_combat_stack_panel.add_child(st_vb)

	var st_hdr_hb := HBoxContainer.new()
	st_hdr_hb.add_theme_constant_override("separation", 6)
	st_hdr_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	st_vb.add_child(st_hdr_hb)

	_combat_stack_hdr_lbl = Label.new()
	_combat_stack_hdr_lbl.text = "CARDS ON STACK"
	ThemePalette.style_expanded_label(_combat_stack_hdr_lbl, 10, ThemePalette.SIGNAL_VOLT, true)
	st_hdr_hb.add_child(_combat_stack_hdr_lbl)

	var cnt_pill := PanelContainer.new()
	var cnt_sb := StyleBoxFlat.new()
	cnt_sb.bg_color = ThemePalette.SIGNAL_VOLT
	cnt_sb.content_margin_left = 5
	cnt_sb.content_margin_right = 5
	cnt_sb.content_margin_top = 1
	cnt_sb.content_margin_bottom = 1
	cnt_pill.add_theme_stylebox_override("panel", cnt_sb)
	st_hdr_hb.add_child(cnt_pill)

	_combat_stack_count_lbl = Label.new()
	_combat_stack_count_lbl.text = "00"
	ThemePalette.style_mono_label(_combat_stack_count_lbl, 10, ThemePalette.BG_CARBON, true)
	cnt_pill.add_child(_combat_stack_count_lbl)

	_stack_hint = Label.new()
	_stack_hint.text = "LIFO"
	_stack_hint.tooltip_text = "Last card played resolves first. Click any card to inspect in 3D."
	_stack_hint.mouse_filter = Control.MOUSE_FILTER_STOP
	_stack_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stack_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	ThemePalette.style_mono_label(_stack_hint, 10, ThemePalette.TEXT_FAINT, true)
	st_hdr_hb.add_child(_stack_hint)

	var st_scroll := ScrollContainer.new()
	_combat_stack_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	st_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	st_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var st_vbar := st_scroll.get_v_scroll_bar()
	if st_vbar != null:
		st_vbar.custom_minimum_size = Vector2(4, 0)
	st_vb.add_child(st_scroll)

	_combat_stack_box = VBoxContainer.new()
	_combat_stack_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_combat_stack_box.add_theme_constant_override("separation", 4)
	st_scroll.add_child(_combat_stack_box)

	_combat_log_panel = PanelContainer.new()
	_combat_log_panel.visible = false
	_combat_log_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_combat_log_panel.add_theme_stylebox_override("panel", ThemePalette.make_panel_style(ThemePalette.BG_VOID, ThemePalette.LINE_CRISP, 1, 0, 6))
	center_vb.add_child(_combat_log_panel)
	var log_panel := _combat_log_panel

	var log_vb := VBoxContainer.new()
	log_vb.add_theme_constant_override("separation", 4)
	log_panel.add_child(log_vb)

	var log_hdr := HBoxContainer.new()
	log_hdr.add_theme_constant_override("separation", 6)
	log_vb.add_child(log_hdr)

	var lh_t := Label.new()
	lh_t.text = "BATTLE TIMELINE  //  PLAY-BY-PLAY"
	lh_t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ThemePalette.style_mono_label(lh_t, 10, ThemePalette.TEXT_MUTED, true)
	log_hdr.add_child(lh_t)

	_combat_log_count_lbl = Label.new()
	_combat_log_count_lbl.text = "00 EVT"
	ThemePalette.style_mono_label(_combat_log_count_lbl, 10, ThemePalette.TEXT_FAINT, true)
	log_hdr.add_child(_combat_log_count_lbl)

	var log_scroll := ScrollContainer.new()
	log_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	log_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var lg_vbar := log_scroll.get_v_scroll_bar()
	if lg_vbar != null:
		lg_vbar.custom_minimum_size = Vector2(4, 0)
	log_vb.add_child(log_scroll)

	_combat_log_box = VBoxContainer.new()
	_combat_log_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_combat_log_box.add_theme_constant_override("separation", 3)
	log_scroll.add_child(_combat_log_box)

	# Right column: defender force cards
	_combat_def_panel = PanelContainer.new()
	_combat_def_panel.custom_minimum_size = Vector2(344, 0)
	var def_sb := ThemePalette.make_panel_style(ThemePalette.BG_PANEL, ThemePalette.LINE_CRISP, 1, 0, 7)
	def_sb.border_width_top = 3
	_combat_def_panel.add_theme_stylebox_override("panel", def_sb)
	sides.add_child(_combat_def_panel)

	_combat_def_panel_box = CombatForces.new()
	_combat_def_panel_box.inspect_requested.connect(inspect_requested.emit)
	_combat_def_panel_box.add_theme_constant_override("separation", 5)
	_combat_def_panel.add_child(_combat_def_panel_box)

	var bot_row := HBoxContainer.new()
	bot_row.custom_minimum_size = Vector2(0, 48)
	bot_row.add_theme_constant_override("separation", 10)
	bot_row.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_child(bot_row)

	var btns_scroll := ScrollContainer.new()
	btns_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btns_scroll.custom_minimum_size = Vector2(0, 48)
	btns_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var b_hbar := btns_scroll.get_h_scroll_bar()
	if b_hbar != null:
		b_hbar.custom_minimum_size = Vector2(0, 4)
	bot_row.add_child(btns_scroll)

	_combat_btns_box = HBoxContainer.new()
	_combat_btns_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_combat_btns_box.alignment = BoxContainer.ALIGNMENT_BEGIN
	_combat_btns_box.add_theme_constant_override("separation", 8)
	btns_scroll.add_child(_combat_btns_box)

	_combat_cta_host = HBoxContainer.new()
	_combat_cta_host.alignment = BoxContainer.ALIGNMENT_END
	bot_row.add_child(_combat_cta_host)

	add_child(_summary)


func _update_log_visibility() -> void:
	_combat_log_panel.visible = _combat_log_expanded
	_dice_panel.visible = not _combat_log_expanded
	_combat_log_toggle_btn.text = "DICE" if _combat_log_expanded else "LOG (%d)" % _combat_log_box.get_child_count()


func tutorial_target(kind: String) -> Control:
	match kind:
		"combat_cta":
			return _combat_cta_btn
		"combat_counter":
			return _combat_counter_btn
		"combat_fate":
			return _combat_fate_btn
	return null


func _show_details() -> void:
	_summary.hide()
	_details.show()


func _show_summary() -> void:
	_details.hide()
	_summary.start(_combat_directive_pill_lbl.text, _combat_title.text, _result_data)


func advance_summary(delta: float) -> void:
	if _resolved and _summary.is_visible_in_tree() and NetworkManager.mode == NetworkManager.Mode.SOLO and NetworkManager.tutorial == null:
		_summary.advance(delta)


func refresh(view: Dictionary) -> void:
	_show_details()
	_resolved = false
	_result_data = {}
	var phase := str(view.get("phase", ""))
	var combat: Dictionary = view.get("combat", {})
	visible = not combat.is_empty() and phase in ["combat_priority", "combat_resolved"]
	if not visible:
		_combat_dice_box.reset()
		return
	_quick_button.visible = NetworkManager.mode == NetworkManager.Mode.SOLO and NetworkManager.tutorial == null
	_resolved = phase == "combat_resolved" and not combat.get("active", false)
	var viewer := int(view["viewer"])
	var att_idx := int(combat["attacker_idx"])
	var def_idx := int(combat["defender_idx"])
	var you_are_att := (att_idx == viewer)
	var you_are_def := (not bool(combat.get("is_neutral", false))) and (def_idx == viewer)
	var att_name := str(view["players"][att_idx]["name"])
	var def_name := "NEUTRAL ENCLAVE" if bool(combat["is_neutral"]) else str(view["players"][def_idx]["name"])
	var stage := str(combat.get("stage", "pre_combat"))
	var is_active := bool(combat.get("active", false)) and phase == "combat_priority"
	var stack: Array = combat.get("stack", [])
	var resolved_stack: Array = combat.get("resolved_stack", [])

	var prio_side := str(combat.get("awaiting_priority", ""))
	var prio_player := def_idx if prio_side == "defender" else att_idx
	var is_my_prio := is_active and (prio_player == viewer)
	var fate_avail := int(combat["def_fate"] if prio_side == "defender" else combat["att_fate"])
	var misses := CombatResolver.fate_reroll_indices(combat, prio_side).size() if is_my_prio and stage == "post_roll" and fate_avail > 0 else 0
	var me: Dictionary = view["players"][viewer]
	var my_res: Dictionary = me.get("resources", {})

	# Scan player's hand for Counter & Playable Combat Cards
	var top_enemy_target: Dictionary = CombatResolver.get_top_counter_target(combat, prio_side) if is_my_prio else {}
	var playable_counters: Array = []
	var playable_others: Array = []
	var held_waiting_counters: int = 0
	for i in range(me["hand"].size()):
		var c: Dictionary = me["hand"][i]
		var ct := str(c.get("card_type", ""))
		if ct != "tactic" and ct != "event":
			continue
		var timing := str(c.get("timing", "post_roll" if ct == "tactic" else "any_stack"))
		if is_my_prio and CombatResolver.is_card_playable_in_combat(c, combat, my_res, prio_side):
			if timing == "counter":
				playable_counters.append({"idx": i, "card": c})
			else:
				playable_others.append({"idx": i, "card": c})
		elif is_active and timing == "counter" and MatchEngine.can_afford(my_res, c.get("cost", {})):
			held_waiting_counters += 1

	var has_counter_opp: bool = is_my_prio and (not playable_counters.is_empty()) and (not top_enemy_target.is_empty())
	var top_item: Dictionary = stack[stack.size() - 1] if not stack.is_empty() else {}
	var is_top_enemy: bool = (not top_item.is_empty()) and str(top_item.get("side", "")) != prio_side
	var is_top_fate: bool = (not top_item.is_empty()) and str(top_item.get("kind", "")) == "fate"

	var rp_sb: StyleBoxFlat = _combat_role_pill.get_theme_stylebox("panel").duplicate()
	rp_sb.bg_color = ThemePalette.SIGNAL_VOLT if you_are_att else ThemePalette.SIGNAL_CYAN
	_combat_role_pill.add_theme_stylebox_override("panel", rp_sb)
	_combat_role_pill_lbl.text = "YOU: ATTACKER" if you_are_att else "YOU: DEFENDER"
	_combat_role_pill_lbl.add_theme_color_override("font_color", ThemePalette.BG_CARBON)

	var rem_battles: int = view.get("contested_battles", []).size()
	var ter_key := str(combat.get("terrain", "clearing"))
	var def_mod := HexMath.terrain_defense_mod(ter_key)
	var ter_str := "%s%s" % [ter_key.to_upper(), (" (+%d DEF)" % def_mod) if def_mod > 0 else ""]
	var queue_str := ("  ·  +%d MORE" % rem_battles) if rem_battles > 0 else ""
	_combat_title.text = "ENGAGEMENT // HEX [%s]" % str(combat["target_key"])
	_combat_hex_lbl.text = "%s%s" % [ter_str, queue_str]
	_render_combat_stepper(stage, is_active)

	var att_psb: StyleBoxFlat = _combat_att_panel.get_theme_stylebox("panel").duplicate()
	att_psb.border_color = ThemePalette.SIGNAL_VOLT if you_are_att else ThemePalette.SIGNAL_RED
	_combat_att_panel.add_theme_stylebox_override("panel", att_psb)
	var def_psb: StyleBoxFlat = _combat_def_panel.get_theme_stylebox("panel").duplicate()
	def_psb.border_color = ThemePalette.SIGNAL_VOLT if you_are_def else ThemePalette.SIGNAL_RED
	_combat_def_panel.add_theme_stylebox_override("panel", def_psb)

	var last_ev := str(combat.get("last_event_summary", ""))
	var last_side := str(combat.get("last_event_side", ""))
	var last_was_opp := (last_side == "attacker" and not you_are_att) or (last_side == "defender" and not you_are_def)
	var opp_prefix := (last_ev + "   |   ") if (last_was_opp and last_ev != "") else ""

	var dir_col := ThemePalette.SIGNAL_VOLT
	var dir_bg := ThemePalette.GRAPHITE_SURFACE
	var pill_txt := "▶ YOUR TURN"
	var pill_ink := ThemePalette.BG_CARBON
	var dir_txt := ""
	var att_won := bool(combat.get("attacker_won", false))
	var you_won := (att_won and you_are_att) or ((not att_won) and you_are_def)

	if not is_active:
		dir_col = ThemePalette.SIGNAL_VOLT if you_won else ThemePalette.SIGNAL_RED
		dir_bg = Color(0.055, 0.082, 0.052, 0.98) if you_won else Color(0.11, 0.036, 0.036, 0.98)
		pill_txt = "✓ HEX SECURED" if (att_won and you_are_att) else ("✓ DEFENSE HELD" if you_won else ("◆ REPELLED" if you_are_att else "✕ HEX LOST"))
		if att_won:
			dir_txt = "%s SECURED HEX [%s]! Review rolled dice & casualties below, then continue when ready." % [att_name.to_upper(), str(combat["target_key"])]
		else:

			dir_txt = "%s HELD HEX [%s]." % [def_name.to_upper(), str(combat["target_key"])]
			var origin := str(combat.get("from_key", ""))
			if not origin.is_empty():
				dir_txt += " %s falls back to [%s]." % [att_name.to_upper(), origin]
	elif not is_my_prio:
		dir_col = ThemePalette.SIGNAL_AMBER
		dir_bg = Color(0.08, 0.06, 0.025, 0.96)
		pill_txt = "OPPONENT TURN"
		dir_txt = "WATCHING %s DECIDE WHETHER TO PLAY A CARD OR PASS..." % (def_name if prio_side == "defender" else att_name).to_upper()
	elif has_counter_opp:
		dir_col = ThemePalette.SIGNAL_RED
		dir_bg = Color(0.13, 0.038, 0.038, 0.98)
		pill_txt = "⚡ COUNTER!"
		dir_txt = "COUNTER [%s] WITH A HIGHLIGHTED CARD BELOW OR LET IT RESOLVE." % str(top_enemy_target.get("title", "CARD"))
	elif is_top_enemy and is_top_fate:
		dir_col = ThemePalette.SIGNAL_AMBER
		dir_bg = Color(0.08, 0.056, 0.024, 0.96)
		pill_txt = "★ ENEMY FATE"
		dir_txt = "ENEMY FATE REROLLS MISSES. PLAY A TACTIC OR LET IT REROLL."
	elif not top_enemy_target.is_empty():
		dir_col = ThemePalette.SIGNAL_RED
		dir_bg = Color(0.10, 0.038, 0.038, 0.96)
		pill_txt = "⚡ ENEMY CARD"
		dir_txt = "OPPONENT PLAYED [%s] — CHAIN A CARD BELOW OR CLICK [LET IT RESOLVE]." % str(top_enemy_target.get("title", "CARD"))
	elif is_top_enemy:
		dir_col = ThemePalette.SIGNAL_RED
		dir_bg = Color(0.10, 0.038, 0.038, 0.96)
		pill_txt = "⚡ ENEMY CARD"
		dir_txt = "OPPONENT PLAYED [%s] (UNCOUNTERABLE) — CHAIN A RESPONSE OR CLICK [LET IT RESOLVE]." % str(top_item.get("title", "CARD"))
	elif not stack.is_empty():
		dir_col = ThemePalette.SIGNAL_VOLT
		dir_bg = ThemePalette.GRAPHITE_SURFACE
		pill_txt = "▶ YOUR CARD"
		dir_txt = "YOUR [%s] IS ON THE STACK — CHAIN ANOTHER CARD OR CLICK [RESOLVE]." % str(top_item.get("title", "CARD"))
	elif stage == "pre_combat":
		dir_col = ThemePalette.SIGNAL_VOLT
		dir_bg = ThemePalette.GRAPHITE_SURFACE
		pill_txt = "01 PRE-COMBAT"
		var other_p := bool(combat.get("attacker_passed", false)) if prio_side == "defender" else bool(combat.get("defender_passed", false))
		var action_hint := "ROLL DICE TO FIGHT" if other_p else "PASS TO LET YOUR OPPONENT RESPOND"
		if not playable_others.is_empty():
			dir_txt = "%sPLAY A PRE-COMBAT CARD BELOW (0 AP), OR %s." % [opp_prefix, action_hint]
		else:
			dir_txt = "%sINSPECT UNITS OR %s." % [opp_prefix, action_hint]
	else:
		dir_col = ThemePalette.SIGNAL_AMBER
		dir_bg = Color(0.09, 0.06, 0.024, 0.96)
		pill_txt = "03 DAMAGE"
		var dmg_d := int(combat.get("tentative_att_damage", 0))
		var dmg_a := int(combat.get("tentative_def_damage", 0))
		var opt_str := "RESPOND BELOW OR " if (misses > 0 or not playable_others.is_empty()) else ""
		dir_txt = "%sDICE ROLLED (DEF -%d DMG · ATT -%d DMG) — %sCONFIRM DAMAGE." % [opp_prefix, dmg_d, dmg_a, opt_str]

	_combat_top_bar.color = dir_col
	var dsb: StyleBoxFlat = _combat_directive_panel.get_theme_stylebox("panel").duplicate()
	dsb.bg_color = dir_bg
	dsb.border_color = dir_col
	_combat_directive_panel.add_theme_stylebox_override("panel", dsb)
	var dpsb: StyleBoxFlat = _combat_directive_pill.get_theme_stylebox("panel").duplicate()
	dpsb.bg_color = dir_col
	_combat_directive_pill.add_theme_stylebox_override("panel", dpsb)
	_combat_directive_pill_lbl.text = pill_txt
	_combat_directive_pill_lbl.add_theme_color_override("font_color", pill_ink)
	_combat_directive_lbl.text = dir_txt
	_combat_directive_lbl.tooltip_text = dir_txt
	_combat_directive_lbl.mouse_filter = Control.MOUSE_FILTER_PASS

	var preview_map: Dictionary = CombatResolver.preview_casualties(combat) if stage == "post_roll" else {}
	var att_hp_after: Dictionary = preview_map.get("att_hp_after", {})
	var def_hp_after: Dictionary = preview_map.get("def_hp_after", {})

	_combat_att_panel_box.render(combat, true, att_name, you_are_att, att_hp_after)
	_combat_def_panel_box.render(combat, false, def_name, you_are_def, def_hp_after)
	_combat_dice_box.render(combat, stage, you_are_att, you_are_def)
	_render_combat_stack(stack, resolved_stack, has_counter_opp, viewer, att_idx)
	_render_combat_battle_log(combat.get("phase_log", []))

	_update_log_visibility()
	Chrome.clear(_combat_btns_box)
	Chrome.clear(_combat_cta_host)
	_combat_fate_btn = null
	_combat_counter_btn = null
	_combat_cta_btn = null

	if not is_active:
		var status_l := Label.new()
		var aloss: Array = combat.get("att_losses", [])
		var dloss: Array = combat.get("def_losses", [])
		var loss_parts: Array[String] = []
		if not aloss.is_empty():
			loss_parts.append("ATT LOST: %s" % ", ".join(aloss))
		if not dloss.is_empty():
			loss_parts.append("DEF LOST: %s" % ", ".join(dloss))
		status_l.text = "  ·  ".join(loss_parts) if not loss_parts.is_empty() else "NO UNITS DESTROYED IN THIS CLASH."
		ThemePalette.style_mono_label(status_l, 11, ThemePalette.BONE_WHITE if not loss_parts.is_empty() else ThemePalette.TEXT_MUTED, true)
		_combat_btns_box.add_child(status_l)

		var next_t := ("NEXT BATTLE (%d LEFT)  ▶" % rem_battles) if rem_battles > 0 else "CONTINUE MATCH  ▶"
		var next_s := "OPEN NEXT CONTESTED HEX" if rem_battles > 0 else "RETURN TO TACTICAL MAP"
		var close_b := _make_combat_cta_btn(next_t, next_s, ThemePalette.SIGNAL_VOLT, ThemePalette.BG_CARBON)
		close_b.pressed.connect(func():
			NoirAudio.play_sfx("click")
			NetworkManager.send_match_action({"type": "CONTINUE_COMBAT"})
		)
		_combat_cta_btn = close_b
		_combat_cta_host.add_child(close_b)

		_result_data = combat
		if _quick_button.visible and _quick_button.button_pressed and _resolved:
			_show_summary()
		return

	if not is_my_prio:
		var wait_p := PanelContainer.new()
		wait_p.add_theme_stylebox_override("panel", ThemePalette.make_panel_style(Color(0.06, 0.04, 0.025, 0.94), ThemePalette.SIGNAL_VOLT * Color(1, 1, 1, 0.55), 1, 0, 9))
		var wait_l := Label.new()
		wait_l.text = "OPPONENT (%s) IS CHOOSING A RESPONSE..." % (def_name if prio_side == "defender" else att_name).to_upper()
		ThemePalette.style_mono_label(wait_l, 11, ThemePalette.SIGNAL_VOLT, true)
		wait_p.add_child(wait_l)
		_combat_btns_box.add_child(wait_p)
		return

	# A. PLAYABLE COUNTER CARDS FIRST
	var tgt_name := str(top_enemy_target.get("title", "ENEMY CARD"))
	for entry in playable_counters:
		var c: Dictionary = entry["card"]
		var cidx: int = int(entry["idx"])
		var is_hijack := str(c.get("effect", {}).get("type", "")) == "hijack_top"
		var sub := ("HIJACK → %s" if is_hijack else "CANCEL → %s") % tgt_name
		var cb := _make_combat_quick_btn(
			"⚡ " + str(c.get("name", "COUNTER")).to_upper(),
			CardDB.format_cost(c.get("cost", {})),
			sub,
			ThemePalette.SIGNAL_VOLT,
			true
		)
		cb.tooltip_text = CombatResolver.describe_card_effect(c)
		cb.pressed.connect(func():
			NoirAudio.play_sfx("alert")
			NetworkManager.send_match_action({"type": "COMBAT_RESPONSE", "choice": "card", "card_index": cidx})
		)
		if _combat_counter_btn == null:
			_combat_counter_btn = cb
		_combat_btns_box.add_child(cb)

	if stage == "post_roll" and fate_avail > 0:
		var fb := _make_combat_quick_btn(
			"★ SPEND HERO FATE (%d)" % fate_avail,
			"FREE",
			("REROLL %d BLANK %s" % [misses, "DIE" if misses == 1 else "DICE"]) if misses > 0 else "NO BLANKS TO REROLL",
			ThemePalette.SIGNAL_AMBER,
			false
		)
		fb.disabled = (misses <= 0)
		fb.pressed.connect(func():
			NoirAudio.play_sfx("alert")
			NetworkManager.send_match_action({"type": "COMBAT_RESPONSE", "choice": "fate"})
		)
		_combat_fate_btn = fb
		_combat_btns_box.add_child(fb)

	# C. OTHER PLAYABLE EVENTS / DROPS / TACTICS
	for entry in playable_others:
		var c2: Dictionary = entry["card"]
		var cidx2: int = int(entry["idx"])
		var tm2 := str(c2.get("timing", "post_roll"))
		var col2 := ThemePalette.BONE_WHITE if tm2 in ["action_or_pre", "pre_combat"] else ThemePalette.SIGNAL_VOLT
		var tb := _make_combat_quick_btn(
			"▶ " + str(c2.get("name", "CARD")).to_upper(),
			CardDB.format_cost(c2.get("cost", {})),
			CombatResolver.describe_card_effect(c2),
			col2,
			false
		)
		tb.tooltip_text = CombatResolver.describe_card_effect(c2)
		tb.pressed.connect(func():
			NoirAudio.play_sfx("deploy")
			NetworkManager.send_match_action({"type": "COMBAT_RESPONSE", "choice": "card", "card_index": cidx2})
		)
		_combat_btns_box.add_child(tb)

	# D. INFORMATIVE STANDBY CHIP WHEN HOLDING COUNTER(S) OR NO PLAYABLE CARDS
	if held_waiting_counters > 0 and playable_counters.is_empty():
		var hp_chip := PanelContainer.new()
		var hcsb := StyleBoxFlat.new()
		hcsb.bg_color = Color(0.075, 0.038, 0.024, 0.94)
		hcsb.border_color = ThemePalette.SIGNAL_VOLT * Color(1, 1, 1, 0.65)
		hcsb.set_border_width_all(1)
		hcsb.border_width_left = 3
		hcsb.content_margin_left = 10
		hcsb.content_margin_right = 10
		hcsb.content_margin_top = 5
		hcsb.content_margin_bottom = 5
		hp_chip.add_theme_stylebox_override("panel", hcsb)
		var hcvb := VBoxContainer.new()
		hcvb.alignment = BoxContainer.ALIGNMENT_CENTER
		hcvb.add_theme_constant_override("separation", 1)
		hp_chip.add_child(hcvb)
		var hl1 := Label.new()
		hl1.text = "◆ %d COUNTER CARD%s ARMED IN HAND" % [held_waiting_counters, "S" if held_waiting_counters > 1 else ""]
		ThemePalette.style_mono_label(hl1, 9, ThemePalette.SIGNAL_VOLT, true)
		hcvb.add_child(hl1)
		var hl2 := Label.new()
		hl2.text = "LIGHTS UP AUTOMATICALLY IF OPPONENT PLAYS A CARD"
		ThemePalette.style_mono_label(hl2, 10, ThemePalette.TEXT_MUTED)
		hcvb.add_child(hl2)
		_combat_btns_box.add_child(hp_chip)
	elif _combat_btns_box.get_child_count() == 0:
		var tip_l := Label.new()
		tip_l.text = "CLICK ANY FRIENDLY OR ENEMY UNIT CARD ABOVE TO INSPECT ITS FULL 3D DOSSIER."
		ThemePalette.style_mono_label(tip_l, 10, ThemePalette.TEXT_MUTED)
		_combat_btns_box.add_child(tip_l)

	# E. EXPLICIT RIGHT-SIDE PRIMARY PASS / ROLL / APPLY DAMAGE CTA
	var other_passed := bool(combat.get("attacker_passed", false)) if prio_side == "defender" else bool(combat.get("defender_passed", false))
	var cta_title := "PASS PRIORITY"
	var cta_sub := "OPPONENT ACTS NEXT"
	var cta_col := ThemePalette.BONE_WHITE
	var cta_ink := ThemePalette.BG_CARBON
	if not top_enemy_target.is_empty():
		cta_title = "LET IT RESOLVE"
		cta_sub = "SKIP THE COUNTER WINDOW"
		cta_col = ThemePalette.BONE_WHITE
	elif is_top_enemy and is_top_fate:
		cta_title = "LET IT REROLL"
		cta_sub = "RESOLVE ENEMY HERO FATE"
	elif is_top_enemy:
		cta_title = "LET IT RESOLVE"
		cta_sub = "RESOLVE TOP ENEMY CARD"
	elif not stack.is_empty():
		cta_title = "RESOLVE STACK" if other_passed else "PASS PRIORITY"
		cta_sub = "EXECUTE TOP CARD" if other_passed else "LET OPPONENT RESPOND"
		cta_col = ThemePalette.SIGNAL_VOLT if other_passed else ThemePalette.BONE_WHITE
	elif stage == "pre_combat":
		if other_passed:
			cta_title = "ROLL DICE"
			cta_sub = "ROLL BOTH ENGAGEMENT POOLS"
			cta_col = ThemePalette.SIGNAL_VOLT
		else:
			cta_title = "PASS → ROLL"
			cta_sub = "ALLOW A REPLY FIRST"
			cta_col = ThemePalette.SIGNAL_VOLT
	else:
		if other_passed:
			cta_title = "APPLY DAMAGE"
			cta_sub = "LOCK IN CASUALTIES & FINISH"
			cta_col = ThemePalette.SIGNAL_VOLT
		else:
			cta_title = "PASS → APPLY"
			cta_sub = "ALLOW A REPLY FIRST"
			cta_col = ThemePalette.SIGNAL_VOLT

	var pass_b := _make_combat_cta_btn(cta_title, cta_sub, cta_col, cta_ink)
	pass_b.pressed.connect(func():
		NoirAudio.play_sfx("click")
		NetworkManager.send_match_action({"type": "COMBAT_RESPONSE", "choice": "pass"})
	)
	_combat_cta_btn = pass_b
	_combat_cta_host.add_child(pass_b)


func _render_combat_stepper(stage: String, is_active: bool) -> void:
	Chrome.clear(_combat_stepper_host)
	var cur_step := 3
	if is_active:
		cur_step = 0 if stage == "pre_combat" else 2
	var steps := [
		{"num": "01", "lbl": "PRE-COMBAT", "col": ThemePalette.BONE_WHITE},
		{"num": "02", "lbl": "ROLL DICE", "col": ThemePalette.BONE_WHITE},
		{"num": "03", "lbl": "DAMAGE", "col": ThemePalette.SIGNAL_VOLT},
		{"num": "04", "lbl": "RESULT", "col": ThemePalette.BONE_WHITE},
	]
	for idx in range(steps.size()):
		var st: Dictionary = steps[idx]
		var is_cur := (idx == cur_step)
		var is_done := (idx < cur_step)
		var chip := PanelContainer.new()
		var sb := StyleBoxFlat.new()
		if is_cur:
			sb.bg_color = st["col"]
			sb.border_color = st["col"]
		elif is_done:
			sb.bg_color = ThemePalette.GRAPHITE_SURFACE
			sb.border_color = ThemePalette.LINE_BRIGHT
		else:
			sb.bg_color = ThemePalette.BG_VOID
			sb.border_color = ThemePalette.LINE_FAINT
		sb.set_border_width_all(1)
		sb.content_margin_left = 6
		sb.content_margin_right = 6
		sb.content_margin_top = 2
		sb.content_margin_bottom = 2
		chip.add_theme_stylebox_override("panel", sb)
		var l := Label.new()
		l.text = ("%s %s" % ["✓" if is_done else str(st["num"]), str(st["lbl"])])
		var ink := ThemePalette.BG_CARBON if is_cur else (ThemePalette.BONE_WHITE if is_done else ThemePalette.TEXT_FAINT)
		ThemePalette.style_mono_label(l, 10, ink, true)
		chip.add_child(l)
		_combat_stepper_host.add_child(chip)
		if idx < steps.size() - 1:
			var arr := Label.new()
			arr.text = "→"
			ThemePalette.style_mono_label(arr, 10, ThemePalette.TEXT_FAINT)
			_combat_stepper_host.add_child(arr)


func _make_combat_quick_btn(title: String, cost_str: String, sub: String, accent: Color, is_counter: bool) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(240 if is_counter else 212, 46)
	var norm := StyleBoxFlat.new()
	norm.bg_color = Color(0.14, 0.048, 0.024, 0.98) if is_counter else ThemePalette.GRAPHITE_SURFACE
	norm.border_color = accent
	norm.set_border_width_all(1 if not is_counter else 2)
	norm.border_width_left = 4
	norm.content_margin_left = 8
	norm.content_margin_right = 8
	norm.content_margin_top = 4
	norm.content_margin_bottom = 4
	var hov := norm.duplicate()
	hov.bg_color = accent * Color(0.28, 0.28, 0.28, 1.0) + Color(0.05, 0.05, 0.06, 0.0)
	hov.border_color = accent.lightened(0.20)
	b.add_theme_stylebox_override("normal", norm)
	b.add_theme_stylebox_override("hover", hov)
	b.add_theme_stylebox_override("pressed", hov)

	var pad := MarginContainer.new()
	pad.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	pad.add_theme_constant_override("margin_left", 10)
	pad.add_theme_constant_override("margin_right", 8)
	pad.add_theme_constant_override("margin_top", 3)
	pad.add_theme_constant_override("margin_bottom", 3)
	pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(pad)

	var vb := VBoxContainer.new()
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_theme_constant_override("separation", 1)
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pad.add_child(vb)

	var top_hb := HBoxContainer.new()
	top_hb.add_theme_constant_override("separation", 6)
	top_hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(top_hb)

	var tl := Label.new()
	tl.text = title
	tl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tl.clip_text = true
	tl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	tl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ThemePalette.style_header_label(tl, 12, ThemePalette.BONE_WHITE)
	top_hb.add_child(tl)

	var cl := Label.new()
	cl.text = "[%s]" % cost_str
	cl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ThemePalette.style_mono_label(cl, 11, accent, true)
	top_hb.add_child(cl)

	var sl := Label.new()
	sl.text = sub
	sl.clip_text = true
	sl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	sl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ThemePalette.style_mono_label(sl, 10, ThemePalette.SIGNAL_VOLT if is_counter else ThemePalette.TEXT_MUTED, is_counter)
	vb.add_child(sl)
	return b


func _make_combat_cta_btn(title: String, sub: String, bg_col: Color, ink_col: Color) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(244, 46)
	ThemePalette.apply_solid_cta_button(b, bg_col)
	b.text = ""

	var pad := MarginContainer.new()
	pad.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	pad.add_theme_constant_override("margin_left", 10)
	pad.add_theme_constant_override("margin_right", 10)
	pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(pad)

	var vb := VBoxContainer.new()
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_theme_constant_override("separation", 1)
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pad.add_child(vb)

	var title_hb := HBoxContainer.new()
	title_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	title_hb.add_theme_constant_override("separation", 6)
	title_hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(title_hb)

	var clean_t := title.replace("  ▶", "").replace(" ▶", "").strip_edges()
	var tl := Label.new()
	tl.text = clean_t
	tl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ThemePalette.style_title_label(tl, 19, ink_col)
	tl.remove_theme_color_override("font_shadow_color")
	title_hb.add_child(tl)

	var arr_l := Label.new()
	arr_l.text = "▶"
	arr_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ThemePalette.style_mono_label(arr_l, 11, ink_col, true)
	title_hb.add_child(arr_l)

	var sl := Label.new()
	sl.text = sub
	sl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ThemePalette.style_mono_label(sl, 10, Color(ink_col.r, ink_col.g, ink_col.b, 0.80), true)
	vb.add_child(sl)
	return b


func _render_combat_stack(
	stack: Array,
	resolved_stack: Array,
	has_counter_opp: bool,
	viewer: int,
	att_idx: int
) -> void:
	Chrome.clear(_combat_stack_box)

	var total_shown := stack.size() + resolved_stack.size()
	_combat_stack_panel.visible = (total_shown > 0)
	if total_shown == 0:
		return

	_combat_stack_count_lbl.text = "%02d" % (stack.size() if not stack.is_empty() else resolved_stack.size())
	_combat_stack_hdr_lbl.text = "CARDS ON STACK" if not stack.is_empty() else "CARDS PLAYED THIS BATTLE"
	_stack_hint.text = "TOP CARD FIRST" if not stack.is_empty() else "HISTORY"

	var viewer_side := "attacker" if viewer == att_idx else "defender"

	for i in range(stack.size() - 1, -1, -1):
		var item: Dictionary = stack[i]
		var is_top := (i == stack.size() - 1)
		var item_side := str(item.get("side", ""))
		var is_att := (item_side == "attacker")
		var is_mine := (item_side == viewer_side)
		var is_ctr := bool(item.get("countered", false))
		var card_d: Dictionary = item.get("card", {})
		var is_counter_card := str(card_d.get("timing", "")) == "counter"
		var target_title := str(item.get("target_title", ""))
		var is_counterable_top := is_top and not is_ctr and not is_mine and str(item.get("kind", "")) == "card" and not bool(card_d.get("uncounterable", false))

		var accent := ThemePalette.SIGNAL_RED if (is_ctr or is_counter_card or not is_mine) else ThemePalette.SIGNAL_VOLT

		var card_p := PanelContainer.new()
		var csb := StyleBoxFlat.new()
		if is_ctr:
			csb.bg_color = Color(0.07, 0.028, 0.028, 0.95)
		elif is_counterable_top and has_counter_opp:
			csb.bg_color = Color(0.13, 0.036, 0.036, 0.98)
		else:
			csb.bg_color = ThemePalette.GRAPHITE_SURFACE
		csb.border_color = ThemePalette.SIGNAL_RED if (is_counterable_top and has_counter_opp) else (accent if is_top else ThemePalette.LINE_CRISP)
		csb.set_border_width_all(2 if (is_top and not is_ctr) else 1)
		csb.border_width_left = 4
		csb.content_margin_left = 6
		csb.content_margin_right = 6
		csb.content_margin_top = 4
		csb.content_margin_bottom = 4
		card_p.add_theme_stylebox_override("panel", csb)
		if not card_d.is_empty():
			card_p.mouse_filter = Control.MOUSE_FILTER_STOP
			card_p.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
			card_p.tooltip_text = "Click to inspect full 3D card"
			var cd_ref := card_d.duplicate(true)
			card_p.gui_input.connect(func(ev):
				if ev is InputEventMouseButton and ev.pressed and (ev.button_index == MOUSE_BUTTON_LEFT or ev.button_index == MOUSE_BUTTON_RIGHT):
					inspect_requested.emit(cd_ref)
			)
		_combat_stack_box.add_child(card_p)

		var row_hb := HBoxContainer.new()
		row_hb.add_theme_constant_override("separation", 7)
		row_hb.alignment = BoxContainer.ALIGNMENT_CENTER
		card_p.add_child(row_hb)

		var thumb_frame := PanelContainer.new()
		thumb_frame.custom_minimum_size = Vector2(36, 36)
		thumb_frame.add_theme_stylebox_override("panel", ThemePalette.make_panel_style(ThemePalette.BG_VOID, accent, 1, 0, 1))
		row_hb.add_child(thumb_frame)

		var art_tex: Texture2D = CardDB.get_card_art(str(card_d.get("id", ""))) if not card_d.is_empty() else null
		if art_tex != null:
			var tr := TextureRect.new()
			tr.texture = art_tex
			tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
			tr.custom_minimum_size = Vector2(32, 32)
			if is_ctr:
				tr.modulate = Color(0.55, 0.35, 0.35, 0.8)
			thumb_frame.add_child(tr)
		else:
			var fl := Label.new()
			fl.text = "★"
			fl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			fl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			ThemePalette.style_title_label(fl, 20, ThemePalette.SIGNAL_AMBER)
			thumb_frame.add_child(fl)

		var cvb := VBoxContainer.new()
		cvb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cvb.add_theme_constant_override("separation", 1)
		row_hb.add_child(cvb)

		var thb := HBoxContainer.new()
		thb.add_theme_constant_override("separation", 5)
		cvb.add_child(thb)

		var side_l := Label.new()
		side_l.text = "#%02d · %s (%s)" % [i + 1, "ATT" if is_att else "DEF", "YOU" if is_mine else "OPPONENT"]
		side_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ThemePalette.style_mono_label(side_l, 10, accent, true)
		thb.add_child(side_l)

		var tag_p := PanelContainer.new()
		var tpsb := StyleBoxFlat.new()
		var tag_txt := "QUEUED"
		var tag_ink := ThemePalette.TEXT_FAINT
		if is_ctr:
			tpsb.bg_color = ThemePalette.SIGNAL_RED
			tag_txt = "✕ COUNTERED"
			tag_ink = Color.WHITE
		elif is_counterable_top and has_counter_opp:
			tpsb.bg_color = ThemePalette.SIGNAL_RED
			tag_txt = "⚡ CAN COUNTER ▲"
			tag_ink = Color.WHITE
		elif is_top:
			tpsb.bg_color = ThemePalette.BONE_WHITE
			tag_txt = "NEXT ▲"
			tag_ink = ThemePalette.BG_CARBON
		else:
			tpsb.bg_color = ThemePalette.BG_VOID
			tpsb.border_color = ThemePalette.LINE_FAINT
			tpsb.set_border_width_all(1)
		tpsb.content_margin_left = 5
		tpsb.content_margin_right = 5
		tpsb.content_margin_top = 1
		tpsb.content_margin_bottom = 1
		tag_p.add_theme_stylebox_override("panel", tpsb)
		var tag_l := Label.new()
		tag_l.text = tag_txt
		ThemePalette.style_mono_label(tag_l, 10, tag_ink, true)
		tag_p.add_child(tag_l)
		thb.add_child(tag_p)

		var name_l := Label.new()
		var suffix := (" → %s" % target_title) if (is_counter_card and target_title != "") else ""
		name_l.text = str(item.get("title", "EVENT")) + suffix
		name_l.clip_text = true
		name_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		ThemePalette.style_header_label(name_l, 13, ThemePalette.TEXT_FAINT if is_ctr else ThemePalette.BONE_WHITE)
		cvb.add_child(name_l)

		var sum_l := Label.new()
		sum_l.text = str(item.get("summary", ""))
		sum_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		ThemePalette.style_mono_label(sum_l, 10, ThemePalette.TEXT_MUTED)
		cvb.add_child(sum_l)

	for ri in range(resolved_stack.size() - 1, -1, -1):
		var rec: Dictionary = resolved_stack[ri]
		var rstat := str(rec.get("status", "resolved"))
		var rec_mine := (str(rec.get("side", "")) == viewer_side)
		var rcol := ThemePalette.SIGNAL_RED if (rstat in ["countered", "counter_hit", "hijacked"] or not rec_mine) else ThemePalette.SIGNAL_VOLT
		var icon := "✕" if rstat == "countered" else ("⚡" if rstat in ["counter_hit", "hijacked"] else "✓")

		var rp := PanelContainer.new()
		var rsb := StyleBoxFlat.new()
		rsb.bg_color = ThemePalette.BG_VOID
		rsb.border_color = rcol * Color(1, 1, 1, 0.45)
		rsb.set_border_width_all(1)
		rsb.border_width_left = 3
		rsb.content_margin_left = 6
		rsb.content_margin_right = 6
		rsb.content_margin_top = 3
		rsb.content_margin_bottom = 3
		rp.add_theme_stylebox_override("panel", rsb)

		var rcard: Dictionary = rec.get("card", {})
		var rcid := str(rec.get("card_id", ""))
		if not rcard.is_empty() or rcid != "":
			rp.mouse_filter = Control.MOUSE_FILTER_STOP
			rp.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
			rp.tooltip_text = "Click to inspect full 3D card"
			var rref := rcard.duplicate(true) if not rcard.is_empty() else CardDB.get_card(rcid)
			rp.gui_input.connect(func(ev):
				if ev is InputEventMouseButton and ev.pressed and (ev.button_index == MOUSE_BUTTON_LEFT or ev.button_index == MOUSE_BUTTON_RIGHT):
					if not rref.is_empty():
						inspect_requested.emit(rref)
			)
		_combat_stack_box.add_child(rp)

		var rhb := HBoxContainer.new()
		rhb.add_theme_constant_override("separation", 5)
		rhb.alignment = BoxContainer.ALIGNMENT_CENTER
		rp.add_child(rhb)

		var il := Label.new()
		il.text = "%s %s" % [icon, "YOU" if rec_mine else "FOE"]
		ThemePalette.style_mono_label(il, 10, rcol, true)
		rhb.add_child(il)

		var rname := Label.new()
		rname.text = str(rec.get("title", "CARD"))
		ThemePalette.style_mono_label(rname, 10, ThemePalette.TEXT_FAINT if rstat == "countered" else ThemePalette.BONE_WHITE, true)
		rhb.add_child(rname)

		var rsum := Label.new()
		rsum.text = "· " + str(rec.get("summary", ""))
		rsum.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		rsum.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		ThemePalette.style_mono_label(rsum, 10, ThemePalette.TEXT_MUTED)
		rhb.add_child(rsum)


func _render_combat_battle_log(phase_log: Array) -> void:
	Chrome.clear(_combat_log_box)
	_combat_log_count_lbl.text = "%02d EVT" % phase_log.size()

	for i in range(phase_log.size() - 1, -1, -1):
		var raw := str(phase_log[i])
		var is_latest := (i == phase_log.size() - 1)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		_combat_log_box.add_child(row)

		var idx_l := Label.new()
		idx_l.text = "%02d" % (i + 1)
		idx_l.custom_minimum_size = Vector2(18, 0)
		ThemePalette.style_mono_label(idx_l, 10, ThemePalette.SIGNAL_VOLT if is_latest else ThemePalette.TEXT_FAINT, true)
		row.add_child(idx_l)

		var col := ThemePalette.BONE_WHITE if is_latest else ThemePalette.TEXT_MUTED
		if raw.begins_with("DICE ROLLED:") or raw.begins_with("VICTORY:") or raw.begins_with("DEFENSE HOLDS:") or raw.begins_with("CRITICAL:"):
			col = ThemePalette.SIGNAL_VOLT if is_latest else ThemePalette.BONE_WHITE
		var txt_l := Label.new()
		txt_l.text = raw
		txt_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		txt_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		ThemePalette.style_mono_label(txt_l, 11, col, is_latest)
		row.add_child(txt_l)
