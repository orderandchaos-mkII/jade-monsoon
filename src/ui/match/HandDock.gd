extends HBoxContainer

const Chrome = preload("res://src/ui/match/MatchChrome.gd")

signal intel_requested
signal card_clicked(card: Dictionary, index: int)
signal inspect_requested(card: Dictionary, foil: bool)

var playable_combat_cards := 0
var counter_ready := false
var _intel_button: Button
var _selected_hand_idx := -1
var _slot_width := 0.0
var draw_button: Button
var _tactic_dev_btn: Button
var _tactic_dev_title: Label
var _tactic_dev_sub: Label
var _tray_bg: Control
var _tray_status_lbl: Label
var _hand_stage: Control
var _compact := false
var _inspect_hint: Label
var _hand_cards: Array[CardWidget] = []
var _hand_card_centers: Array[float] = []
var count_label: Label
var _deck_stack_count_lbl: Label
var _discard_stat_lbl: Label
var _forces_stat_lbl: Label
var _deck_stack_btn: Button
var _deck_top_frame: Control
var _coalition_pips_box: HBoxContainer


func _ready() -> void:
	custom_minimum_size = Vector2(0, Chrome.BOT_DOCK_H)
	add_theme_constant_override("separation", 0)
	var hand_panel := PanelContainer.new()
	hand_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var hp_sb := StyleBoxFlat.new()
	hp_sb.bg_color = Color(0.028, 0.038, 0.048, 0.99)
	hp_sb.border_color = ThemePalette.LINE_BRIGHT
	hp_sb.border_width_top = 2
	hp_sb.set_content_margin_all(0)
	hand_panel.add_theme_stylebox_override("panel", hp_sb)
	add_child(hand_panel)

	var hand_root := Control.new()
	hand_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hand_root.clip_contents = false
	hand_panel.add_child(hand_root)

	_tray_bg = Control.new()
	_tray_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_tray_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tray_bg.draw.connect(_draw_hand_tray_bg)
	hand_root.add_child(_tray_bg)

	var tray_hdr := HBoxContainer.new()
	tray_hdr.set_anchors_preset(Control.PRESET_TOP_WIDE)
	tray_hdr.offset_left = 12
	tray_hdr.offset_right = -12
	tray_hdr.offset_top = 2
	tray_hdr.offset_bottom = 21
	tray_hdr.add_theme_constant_override("separation", 8)
	tray_hdr.alignment = BoxContainer.ALIGNMENT_CENTER
	tray_hdr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hand_root.add_child(tray_hdr)

	var tray_tag := Label.new()
	tray_tag.text = "HAND"
	tray_tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ThemePalette.style_expanded_label(tray_tag, 9, ThemePalette.TEXT_MUTED)
	tray_hdr.add_child(tray_tag)

	_tray_status_lbl = Label.new()
	_tray_status_lbl.text = "READY"
	_tray_status_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tray_status_lbl.clip_text = true
	_tray_status_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ThemePalette.style_mono_label(_tray_status_lbl, 10, ThemePalette.SIGNAL_VOLT, true)
	tray_hdr.add_child(_tray_status_lbl)

	var inspect_hint := Label.new()
	_inspect_hint = inspect_hint
	inspect_hint.text = "HOLD TO INSPECT" if DisplayServer.is_touchscreen_available() else "RIGHT-CLICK TO INSPECT"
	inspect_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ThemePalette.style_mono_label(inspect_hint, 9, ThemePalette.TEXT_MUTED)
	tray_hdr.add_child(inspect_hint)
	_intel_button = Button.new()
	_intel_button.hide()
	_intel_button.tooltip_text = "Inspect the opponent’s revealed cards and resources."
	ThemePalette.apply_button_theme(_intel_button, ThemePalette.SIGNAL_CYAN)
	_intel_button.add_theme_font_size_override("font_size", 10)
	_intel_button.pressed.connect(intel_requested.emit)
	tray_hdr.add_child(_intel_button)

	_hand_stage = Control.new()
	_hand_stage.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_hand_stage.offset_top = 23
	_hand_stage.offset_bottom = -14
	_hand_stage.offset_left = 10
	_hand_stage.offset_right = -10
	_hand_stage.clip_contents = false
	_hand_stage.resized.connect(_layout_hand_cards)
	hand_root.add_child(_hand_stage)

	add_child(Chrome.vertical_rule(ThemePalette.LINE_BRIGHT))

	var dock_panel := PanelContainer.new()
	dock_panel.custom_minimum_size = Vector2(Chrome.RIGHT_COL_W, 0)
	var dp_sb := StyleBoxFlat.new()
	dp_sb.bg_color = ThemePalette.BG_PANEL
	dp_sb.border_color = ThemePalette.LINE_BRIGHT
	dp_sb.border_width_top = 2
	dp_sb.set_content_margin_all(10)
	dock_panel.add_theme_stylebox_override("panel", dp_sb)
	add_child(dock_panel)

	var dock_vb := VBoxContainer.new()
	dock_vb.add_theme_constant_override("separation", 8)
	dock_panel.add_child(dock_vb)

	# Top Wardeck Telemetry Ribbon + Active Coalition Faction Pips + Barcode
	var d_hdr := HBoxContainer.new()
	d_hdr.add_theme_constant_override("separation", 6)
	d_hdr.alignment = BoxContainer.ALIGNMENT_CENTER
	dock_vb.add_child(d_hdr)

	var dh_l := Label.new()
	dh_l.text = "WARDECK"
	ThemePalette.style_expanded_label(dh_l, 8, ThemePalette.TEXT_MUTED)
	d_hdr.add_child(dh_l)

	_coalition_pips_box = HBoxContainer.new()
	_coalition_pips_box.add_theme_constant_override("separation", 3)
	_coalition_pips_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	d_hdr.add_child(_coalition_pips_box)

	# Main Wardeck Split: Left Physical Draw Stack + Right Hand Slots, Secondary Stats & Tactic Synthesizer
	var dock_hb := HBoxContainer.new()
	dock_hb.size_flags_vertical = Control.SIZE_EXPAND_FILL
	dock_hb.add_theme_constant_override("separation", 12)
	dock_vb.add_child(dock_hb)

	var stack_col := VBoxContainer.new()
	stack_col.custom_minimum_size = Vector2(96, 0)
	stack_col.add_theme_constant_override("separation", 5)
	dock_hb.add_child(stack_col)

	var stack_wrap := Control.new()
	stack_wrap.custom_minimum_size = Vector2(96, 140)
	stack_wrap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stack_col.add_child(stack_wrap)

	var stack_layers := Control.new()
	stack_layers.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	stack_layers.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack_layers.draw.connect(func():
		# 3-layer offset cardstock stack thickness
		stack_layers.draw_rect(Rect2(6, 6, 88, 128), Color(0.02, 0.03, 0.04, 0.96), true)
		stack_layers.draw_rect(Rect2(6, 6, 88, 128), ThemePalette.LINE_CRISP, false, 1.0)
		stack_layers.draw_rect(Rect2(3, 3, 88, 128), Color(0.05, 0.07, 0.09, 0.98), true)
		stack_layers.draw_rect(Rect2(3, 3, 88, 128), ThemePalette.AMBER_DIM, false, 1.0)
	)
	stack_wrap.add_child(stack_layers)

	var top_card_clip := Control.new()
	top_card_clip.position = Vector2(0, 0)
	top_card_clip.size = Vector2(88, 128)
	top_card_clip.clip_contents = true
	top_card_clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack_wrap.add_child(top_card_clip)

	var deck_back_tex := CardDB.get_ui_art("card_back")
	if deck_back_tex != null:
		var dtr := TextureRect.new()
		dtr.position = Vector2(-5, -6)
		dtr.size = Vector2(98, 140)
		dtr.texture = deck_back_tex
		dtr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		dtr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		dtr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		top_card_clip.add_child(dtr)

	_deck_top_frame = Control.new()
	_deck_top_frame.position = Vector2.ZERO
	_deck_top_frame.size = Vector2(88, 128)
	_deck_top_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_deck_top_frame.draw.connect(func():
		var col: Color = ThemePalette.SIGNAL_CYAN if (draw_button != null and not draw_button.disabled) else ThemePalette.LINE_BRIGHT
		_deck_top_frame.draw_rect(Rect2(0.5, 0.5, 87, 127), col, false, 1.5)
		_deck_top_frame.draw_rect(Rect2(2, 92, 84, 34), Color(0.02, 0.03, 0.04, 0.94), true)
		_deck_top_frame.draw_line(Vector2(2, 92), Vector2(86, 92), ThemePalette.SIGNAL_AMBER, 1.5)
		var fm: Font = ThemePalette.font_mono_bold if ThemePalette.font_mono_bold != null else ThemeDB.fallback_font
		_deck_top_frame.draw_string(fm, Vector2(6, 113), "CARDS", HORIZONTAL_ALIGNMENT_RIGHT, 76, 9, ThemePalette.TEXT_MUTED)
	)
	stack_wrap.add_child(_deck_top_frame)

	_deck_stack_count_lbl = Label.new()
	_deck_stack_count_lbl.position = Vector2(7, 94)
	_deck_stack_count_lbl.size = Vector2(44, 30)
	_deck_stack_count_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_deck_stack_count_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_deck_stack_count_lbl.text = "24"
	ThemePalette.style_title_label(_deck_stack_count_lbl, 26, ThemePalette.BONE_WHITE)
	_deck_stack_count_lbl.remove_theme_color_override("font_shadow_color")
	_deck_stack_count_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack_wrap.add_child(_deck_stack_count_lbl)

	# Clickable overlay over card stack -> Draw Card
	_deck_stack_btn = Button.new()
	_deck_stack_btn.position = Vector2.ZERO
	_deck_stack_btn.size = Vector2(92, 134)
	_deck_stack_btn.flat = true
	_deck_stack_btn.tooltip_text = "Draw one extra card during Operations, once per round. You also draw %d cards at upkeep." % MatchEngine.ROUND_DRAW_COUNT
	_deck_stack_btn.pressed.connect(_draw_card)
	stack_wrap.add_child(_deck_stack_btn)

	# Fused DRAW button directly below the physical deck pile
	draw_button = Button.new()
	draw_button.text = "DRAW CARD"
	draw_button.tooltip_text = _deck_stack_btn.tooltip_text
	draw_button.custom_minimum_size = Vector2(0, 28)
	ThemePalette.apply_button_theme(draw_button, ThemePalette.BONE_WHITE)
	draw_button.add_theme_font_size_override("font_size", 11)
	draw_button.pressed.connect(_draw_card)
	stack_col.add_child(draw_button)

	# RIGHT COLUMN INSIDE WARDECK DOCK: Hand Slots + Discard/Forces + Develop Tactic Trigger
	var dock_rvb := VBoxContainer.new()
	dock_rvb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dock_rvb.add_theme_constant_override("separation", 8)
	dock_hb.add_child(dock_rvb)

	var hand_cell_hb := HBoxContainer.new()
	hand_cell_hb.add_theme_constant_override("separation", 6)
	dock_rvb.add_child(hand_cell_hb)
	count_label = Chrome.add_dock_stat(hand_cell_hb, "HAND", "0/8", ThemePalette.SIGNAL_VOLT)
	_forces_stat_lbl = Chrome.add_dock_stat(hand_cell_hb, "FORCES", "00", ThemePalette.BONE_WHITE)

	var stats_hb := HBoxContainer.new()
	stats_hb.add_theme_constant_override("separation", 6)
	dock_rvb.add_child(stats_hb)
	_discard_stat_lbl = Chrome.add_dock_stat(stats_hb, "DISCARD", "00", ThemePalette.TEXT_MUTED)

	var dock_sp := Control.new()
	dock_sp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	dock_rvb.add_child(dock_sp)

	_tactic_dev_btn = Button.new()
	_tactic_dev_btn.custom_minimum_size = Vector2(0, 44)
	_tactic_dev_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tactic_dev_btn.tooltip_text = "Draw the next Tactic or Event in deck order. Requires a College or another source of Tactic Doctrine. Normally costs 1 Resin."
	ThemePalette.apply_button_theme(_tactic_dev_btn, ThemePalette.SIGNAL_AMBER)
	_tactic_dev_btn.pressed.connect(func():
		NoirAudio.play_sfx("click")
		NetworkManager.send_match_action({"type": "DEVELOP_TACTIC"})
	)
	_tactic_dev_btn.mouse_entered.connect(func():
		if not _tactic_dev_btn.disabled:
			_tactic_dev_title.add_theme_color_override("font_color", ThemePalette.BG_CARBON)
			_tactic_dev_sub.add_theme_color_override("font_color", ThemePalette.BG_CARBON)
	)
	_tactic_dev_btn.mouse_exited.connect(func():
		_refresh_tactic_btn_ink()
	)
	dock_rvb.add_child(_tactic_dev_btn)

	var td_pad := MarginContainer.new()
	td_pad.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	td_pad.add_theme_constant_override("margin_left", 10)
	td_pad.add_theme_constant_override("margin_right", 8)
	td_pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tactic_dev_btn.add_child(td_pad)

	var td_vb := VBoxContainer.new()
	td_vb.alignment = BoxContainer.ALIGNMENT_CENTER
	td_vb.add_theme_constant_override("separation", 1)
	td_vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	td_pad.add_child(td_vb)

	_tactic_dev_title = Label.new()
	_tactic_dev_title.text = "+ DEVELOP TACTIC"
	_tactic_dev_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ThemePalette.style_header_label(_tactic_dev_title, 13, ThemePalette.BONE_WHITE)
	td_vb.add_child(_tactic_dev_title)

	_tactic_dev_sub = Label.new()
	_tactic_dev_sub.text = "1 RESIN  /  ONCE PER ROUND"
	_tactic_dev_sub.clip_text = true
	_tactic_dev_sub.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ThemePalette.style_mono_label(_tactic_dev_sub, 9, ThemePalette.SIGNAL_AMBER)
	td_vb.add_child(_tactic_dev_sub)


func _draw_card() -> void:
	NoirAudio.play_sfx("click")
	NetworkManager.send_match_action({"type": "DRAW_CARD"})


func refresh(view: Dictionary, selection: int, intel_rounds: int) -> void:
	_intel_button.visible = intel_rounds > 0
	_intel_button.text = "SPY INTEL   ·   %dR" % intel_rounds
	var viewer := int(view["viewer"])
	var me: Dictionary = view["players"][viewer]
	var my_turn := str(view["phase"]) == "action" and int(view["active_player"]) == viewer
	var options: Dictionary = view.get("order_options", {}).get("verbs", {})
	if NetworkManager.is_tutorial_active():
		var allowed: String = NetworkManager.tutorial.get_current_step().get("allowed", {}).get("type", "")
		options = {allowed: true} if options.has(allowed) else {}
	draw_button.disabled = not my_turn or not options.has("DRAW_CARD")
	if int(me.get("deck_count", 0)) <= 0:
		draw_button.text = "DECK EMPTY"
	elif me.get("drew_this_round", false):
		draw_button.text = "DRAW USED"
	else:
		draw_button.text = "DRAW CARD"
	_tactic_dev_btn.disabled = not my_turn or not options.has("DEVELOP_TACTIC")
	if me.get("developed_this_round", false):
		_tactic_dev_sub.text = "USED THIS ROUND"
	elif not MatchEngine.has_tactic_doctrine(view, viewer):
		_tactic_dev_sub.text = "NEEDS TACTIC DOCTRINE"
	elif MatchEngine.development_cost(me) == 0:
		_tactic_dev_sub.text = "FREE  /  ONCE PER ROUND"
	else:
		_tactic_dev_sub.text = "1 RESIN  /  ONCE PER ROUND"
	_refresh_tactic_btn_ink()
	_deck_stack_btn.disabled = draw_button.disabled
	if _deck_top_frame != null:
		_deck_top_frame.queue_redraw()

	# Update Wardeck Stack, Coalition Faction Pips, Active Forces & Hand Capacity Dock
	var deck_cnt: int = int(me.get("deck_count", 0))
	var disc_cnt: int = me.get("discard", []).size()
	var my_forces: int = 0
	for a in view.get("armies", {}).values():
		if int(a.get("owner", -1)) == viewer:
			my_forces += 1
	_deck_stack_count_lbl.text = "%02d" % deck_cnt
	_discard_stat_lbl.text = "%02d" % disc_cnt
	_forces_stat_lbl.text = "%02d" % my_forces
	count_label.text = "%d/%d" % [me["hand"].size(), int(me.get("hand_limit", 8))]

	# Coalition Faction Color Pips
	Chrome.clear(_coalition_pips_box)
	for fid in me.get("factions", []):
		var pip := ColorRect.new()
		pip.custom_minimum_size = Vector2(7, 11)
		pip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		pip.color = ThemePalette.faction_color(str(fid))
		_coalition_pips_box.add_child(pip)

	show_selection(view, selection)


func set_compact(compact: bool) -> void:
	if compact == _compact:
		return
	_compact = compact
	_tray_status_lbl.add_theme_font_size_override("font_size", 14 if compact else 10)
	_inspect_hint.add_theme_font_size_override("font_size", 13 if compact else 9)
	draw_button.add_theme_font_size_override("font_size", 15 if compact else 11)
	_tactic_dev_title.add_theme_font_size_override("font_size", 16 if compact else 13)
	for card in _hand_cards:
		card.compact_hand = compact


func find_card(card_id: String) -> Control:
	for card in _hand_cards:
		if card.card_data.get("id") == card_id:
			return card
	return null


func _refresh_tactic_btn_ink() -> void:
	if _tactic_dev_title == null or _tactic_dev_sub == null:
		return
	if _tactic_dev_btn.disabled:
		_tactic_dev_title.add_theme_color_override("font_color", ThemePalette.TEXT_FAINT)
		_tactic_dev_sub.add_theme_color_override("font_color", ThemePalette.TEXT_FAINT)
	else:
		_tactic_dev_title.add_theme_color_override("font_color", ThemePalette.BONE_WHITE)
		_tactic_dev_sub.add_theme_color_override("font_color", ThemePalette.SIGNAL_AMBER)


func show_selection(view: Dictionary, selection: int) -> void:
	var viewer: int = int(view.get("viewer", 0))
	var phase: String = str(view.get("phase", ""))
	var my_turn: bool = phase == "action" and int(view.get("active_player", -1)) == viewer
	_selected_hand_idx = selection if my_turn else -1
	playable_combat_cards = 0
	counter_ready = false
	var in_combat_prio: bool = phase == "combat_priority"
	var combat: Dictionary = view.get("combat", {})
	var prio_side: String = str(combat.get("awaiting_priority", ""))
	var prio_player: int = int(combat.get("defender_idx", -1)) if prio_side == "defender" else int(combat.get("attacker_idx", -1))
	var is_my_combat_prio: bool = in_combat_prio and bool(combat.get("active", false)) and prio_player == viewer
	var top_enemy_target: Dictionary = CombatResolver.get_top_counter_target(combat, prio_side) if is_my_combat_prio else {}

	var me: Dictionary = view["players"][viewer]
	var hand: Array = me["hand"]
	# Most view updates leave the hand unchanged. Keep those cards and foil materials.
	var relayout := hand.size() != _hand_cards.size()
	while _hand_cards.size() > hand.size():
		var removed: CardWidget = _hand_cards.pop_back()
		_hand_stage.remove_child(removed)
		removed.queue_free()
	var res: Dictionary = me.get("resources", {})
	var playable: Dictionary = view.get("order_options", {}).get("cards", {})
	if my_turn and NetworkManager.is_tutorial_active():
		var lesson_card: String = NetworkManager.tutorial.get_current_step().get("allowed", {}).get("card_id", "")
		playable = {lesson_card: true} if playable.has(lesson_card) else {}
	var ready_cnt: int = 0
	var combat_counter_wait_cnt: int = 0

	for i in range(hand.size()):
		var c: Dictionary = hand[i]
		var ct: String = str(c.get("card_type", "unit"))
		var timing: String = str(c.get("timing", "post_roll" if ct == "tactic" else ("any_stack" if ct == "event" else "")))
		var cost: Dictionary = c.get("cost", {})
		var pstate: String = ""
		var cbadge: String = ""
		var hint := ""
		var miss: Dictionary = {}

		if in_combat_prio or phase in ["combat_order", "combat_resolved"]:
			for rk in ["manpower", "alloy", "juice", "resin"]:
				if int(cost.get(rk, 0)) > int(res.get(rk, 0)):
					miss[rk] = true
			var can_play := is_my_combat_prio and CombatResolver.is_card_playable_in_combat(c, combat, res, prio_side)
			var lesson_locked := false
			if can_play and NetworkManager.is_tutorial_active():
				var action := {"type": "COMBAT_RESPONSE", "choice": "card", "card_index": i}
				lesson_locked = not NetworkManager.tutorial.validate_player_action(NetworkManager.engine, action).ok
			if lesson_locked:
				pstate = "combat_locked"
				cbadge = "WAIT"
			elif can_play:
				hint = CardText.combat_hint(c, prio_side, combat)
				playable_combat_cards += 1
				if timing == "counter":
					pstate = "combat_counter_ready"
					cbadge = "⚡ COUNTER"
					counter_ready = true
				else:
					pstate = "combat_play_ready"
					cbadge = CardText.combat_badge(c, prio_side, combat)
			elif is_my_combat_prio and timing == "counter" and miss.is_empty() and top_enemy_target.is_empty():
				pstate = "combat_wait_enemy"
				cbadge = "STANDBY"
				combat_counter_wait_cnt += 1
			else:
				pstate = "combat_locked"
				if ct == "tactic" or ct == "event":
					if not is_my_combat_prio:
						cbadge = "WAIT" if in_combat_prio else ""
					elif not miss.is_empty():
						cbadge = "LOW RES"
					elif timing == "action_op":
						cbadge = "OPS"
					elif timing == "pre_combat" or timing == "action_or_pre":
						cbadge = "PRE ONLY"
					elif timing == "post_roll":
						cbadge = "POST"
		elif phase == "action":
			if my_turn and playable.has(c.get("id", "")):
				pstate = "ready"
				hint = CardText.effect_rule(c)
				ready_cnt += 1
			else:
				pstate = "combat_locked"
				if my_turn and view.order_phase == "operations":
					for rk in cost:
						if int(cost[rk]) > int(res.get(rk, 0)):
							miss[rk] = true
		elif ct in ["tactic", "event"]:
			pstate = "combat"

		if i < _hand_cards.size():
			var old := _hand_cards[i]
			if old.card_data == c:
				if old.update_hand_state(i == _selected_hand_idx, pstate, cbadge, miss, hint):
					relayout = true
				continue
			_hand_stage.remove_child(old)
			old.queue_free()

		relayout = true
		var cw := CardWidget.new()
		cw.in_hand_tray = true
		cw.compact_hand = _compact
		cw.play_state = pstate
		cw.combat_badge_text = cbadge
		cw.play_hint = hint
		cw.missing_res = miss
		cw.setup(c, i, i == _selected_hand_idx, "", bool(c.get("is_foil", false)))
		cw.size = cw.custom_minimum_size
		cw.card_clicked.connect(card_clicked.emit)
		cw.card_inspect_requested.connect(inspect_requested.emit)
		_hand_stage.add_child(cw)
		if i < _hand_cards.size():
			_hand_stage.move_child(cw, i)
			_hand_cards[i] = cw
		else:
			_hand_cards.append(cw)

	if in_combat_prio:
		if counter_ready and not top_enemy_target.is_empty():
			_tray_status_lbl.text = "⚡ COUNTER ARMED VS [%s]" % str(top_enemy_target.get("title", "ENEMY CARD"))
			_tray_status_lbl.add_theme_color_override("font_color", ThemePalette.SIGNAL_RED)
		elif playable_combat_cards > 0:
			_tray_status_lbl.text = "%d COMBAT CARD%s READY" % [playable_combat_cards, "" if playable_combat_cards == 1 else "S"]
			_tray_status_lbl.add_theme_color_override("font_color", ThemePalette.SIGNAL_VOLT)
		elif is_my_combat_prio and combat_counter_wait_cnt > 0:
			_tray_status_lbl.text = "COUNTER HELD (LIGHTS UP IF ENEMY CASTS)"
			_tray_status_lbl.add_theme_color_override("font_color", ThemePalette.SIGNAL_AMBER)
		elif is_my_combat_prio:
			_tray_status_lbl.text = "NO PLAYABLE CARDS THIS WINDOW"
			_tray_status_lbl.add_theme_color_override("font_color", ThemePalette.TEXT_FAINT)
		else:
			_tray_status_lbl.text = "OPPONENT PRIORITY"
			_tray_status_lbl.add_theme_color_override("font_color", ThemePalette.SIGNAL_AMBER)
	elif phase == "combat_resolved":
		_tray_status_lbl.text = "COMBAT RESOLVED"
		_tray_status_lbl.add_theme_color_override("font_color", ThemePalette.TEXT_MUTED)
	else:
		if _selected_hand_idx >= 0 and _selected_hand_idx < hand.size():
			var sc: Dictionary = hand[_selected_hand_idx]
			var confirm: bool = sc.get("card_type") == "event" and sc.get("timing") in ["action_or_pre", "action_op"]
			var instruction := "SELECT AGAIN OR CHOOSE HQ" if confirm else "CHOOSE HIGHLIGHTED HEX"
			if sc.get("card_type") == "tech":
				instruction = "CHOOSE A FRIENDLY ARMY"
				if sc.get("bonuses", {}).get("abilities", []).has("camouflage"):
					instruction = "CLOAK IF LEGAL · COSTS ATTACK"
				elif sc.get("bonuses", {}).get("abilities", []).has("spy"):
					instruction = "SPY NEEDS STEALTH 1+"
			elif sc.get("abilities", []).has("infiltrate"):
				instruction = "FLANK · NO MOVE OR COVERT ORDER"
			elif sc.get("abilities", []).has("vanguard"):
				instruction = "FWD · SUPPLIED SECOND RING"
			_tray_status_lbl.text = "%s  /  %s" % [str(sc.get("name", "")).to_upper(), instruction]
			_tray_status_lbl.add_theme_color_override("font_color", ThemePalette.SIGNAL_VOLT)
		elif phase == "initiative_bid":
			_tray_status_lbl.text = "OPENING HAND PREVIEW"
			_tray_status_lbl.add_theme_color_override("font_color", ThemePalette.SIGNAL_AMBER)
		elif my_turn and not view.get("order_options", {}).get("can_act", true):
			_tray_status_lbl.text = "NO ORDERS AVAILABLE"
			if not NetworkManager.is_tutorial_active():
				_tray_status_lbl.text += "  /  [P] " + ("END " + str(view.order_phase).to_upper() if int(view.last_passer) >= 0 else "PASS")
			_tray_status_lbl.add_theme_color_override("font_color", ThemePalette.TEXT_MUTED)
		elif my_turn and view.order_phase == "attacks":
			var verbs: Dictionary = view.order_options.verbs
			if not verbs.has("SILO_BOMBARD"):
				_tray_status_lbl.text = "SELECT AN ARMY"
			elif not verbs.has("STAGE_ATTACK"):
				_tray_status_lbl.text = "SELECT A SILO"
			else:
				_tray_status_lbl.text = "SELECT AN ARMY OR SILO"
			_tray_status_lbl.add_theme_color_override("font_color", ThemePalette.SIGNAL_AMBER)
		elif my_turn and NetworkManager.is_tutorial_active() and ready_cnt == 0:
			_tray_status_lbl.text = "FOLLOW THE HIGHLIGHTED STEP"
			_tray_status_lbl.add_theme_color_override("font_color", ThemePalette.TEXT_MUTED)
		elif my_turn:
			_tray_status_lbl.text = "%d PLAYABLE" % ready_cnt
			_tray_status_lbl.add_theme_color_override("font_color", ThemePalette.SIGNAL_VOLT if ready_cnt > 0 else ThemePalette.TEXT_MUTED)
		else:
			_tray_status_lbl.text = "STANDBY"
			_tray_status_lbl.add_theme_color_override("font_color", ThemePalette.TEXT_FAINT)

	if relayout:
		_layout_hand_cards()


func _layout_hand_cards() -> void:
	var n := _hand_cards.size()
	_hand_card_centers.clear()
	if n == 0 or _hand_stage == null:
		if _tray_bg != null:
			_tray_bg.queue_redraw()
		return
	var stage_w := _hand_stage.size.x
	var stage_h := _hand_stage.size.y
	if stage_w < 50.0:
		stage_w = 948.0
	if stage_h < 50.0:
		stage_h = 192.0

	var card_w := _hand_cards[0].custom_minimum_size.x
	var card_h := _hand_cards[0].custom_minimum_size.y

	# Fit nine visible hit areas in the tray. Hovering restores full-size art.
	var gap := clampf((stage_w - n * card_w) / maxi(1, n - 1), 4.0, 11.0)
	_slot_width = minf(card_w, floorf((stage_w - (n - 1) * gap) / n))
	var stride := _slot_width + gap
	var span_w := n * stride - gap
	var start_x := floorf((stage_w - span_w) * 0.5)
	var base_y := maxf(0.0, floorf((stage_h - card_h) * 0.5))
	var fit := _slot_width / card_w
	for i in range(n):
		var cw := _hand_cards[i]
		var highlight := i == _selected_hand_idx or cw.is_combat_ready()
		var cx := start_x + i * stride + _slot_width * 0.5
		cw.size = Vector2(card_w, card_h)
		cw.pivot_offset = Vector2(card_w * 0.5, card_h)
		cw.tray_rest_scale = Vector2(fit, lerpf(1.0, fit, 0.4))
		cw.scale = cw.tray_rest_scale
		cw.base_tray_y = base_y - (6.0 if highlight else 0.0)
		cw.base_z_idx = 30 if highlight else i + 1
		cw.z_index = cw.base_z_idx
		cw.position = Vector2(cx - card_w * 0.5, cw.base_tray_y)
		_hand_card_centers.append(_hand_stage.offset_left + cx)
	_tray_bg.queue_redraw()


func _draw_hand_tray_bg() -> void:
	var c := _tray_bg
	var w := c.size.x
	var h := c.size.y
	if w < 40.0 or h < 40.0:
		return
	c.draw_rect(Rect2(0.0, 22.0, w, h - 22.0), Color(0.018, 0.026, 0.035, 0.96), true)
	for i in range(5):
		var alpha := (1.0 - float(i) / 5.0) * 0.28
		c.draw_rect(Rect2(0.0, 22.0 + float(i) * 2.0, w, 2.0), Color(0.0, 0.0, 0.0, alpha), true)
	c.draw_line(Vector2(0.0, 22.0), Vector2(w, 22.0), ThemePalette.LINE_FAINT, 1.0)
	var rail_y := h - 6.0
	c.draw_line(Vector2(14.0, rail_y), Vector2(w - 14.0, rail_y), Color(1, 1, 1, 0.12), 1.0)
	for i in range(_hand_card_centers.size()):
		var cx: float = _hand_card_centers[i]
		var width := _slot_width - 10.0
		var is_sel: bool = (i == _selected_hand_idx)
		var pstate_i: String = _hand_cards[i].play_state if i < _hand_cards.size() else ""
		var is_ctr_i: bool = (pstate_i == "combat_counter_ready")
		var is_cmb_i: bool = (pstate_i == "combat_play_ready")
		c.draw_rect(Rect2(cx - width * 0.5, 28.0, width, h - 38.0), Color(0.0, 0.0, 0.0, 0.34), true)
		if is_sel or is_ctr_i or is_cmb_i:
			var rail_col := ThemePalette.SIGNAL_RED if is_ctr_i else ThemePalette.SIGNAL_VOLT
			c.draw_rect(Rect2(cx - width * 0.5, rail_y - 1.5, width, 3.0), rail_col, true)
			c.draw_rect(Rect2(cx - 22.0, 22.0, 44.0, 2.5), rail_col, true)
