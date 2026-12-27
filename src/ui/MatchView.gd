class_name MatchView
extends Control

## Synchronizes the player view with the board, match HUD and phase controls.

signal exit_to_menu
signal exit_to_packs

const Chrome = preload("res://src/ui/match/MatchChrome.gd")
const AutoPass = preload("res://src/ui/match/AutoPass.gd")
const HandDock = preload("res://src/ui/match/HandDock.gd")
const SectorInspector = preload("res://src/ui/match/SectorInspector.gd")
const InitiativeBid = preload("res://src/ui/match/InitiativeBid.gd")
const BattleOrder = preload("res://src/ui/match/BattleOrder.gd")
const CombatPanel = preload("res://src/ui/match/CombatPanel.gd")
const Debrief = preload("res://src/ui/match/Debrief.gd")
const ForfeitDialog = preload("res://src/ui/match/ForfeitDialog.gd")
const SpyIntel = preload("res://src/ui/match/SpyIntel.gd")

var view: Dictionary = {}
var _selected_hand_idx: int = -1
var _selected_army_id: String = ""
var _selected_cargo_idx: int = 0
var _pending_mode: String = "" # "", "deploy", "tech", "move", "unload", "spy", "sabotage", "assassinate", "defoliate"

# HUD widgets
var _hud: VBoxContainer
var _map_row: HBoxContainer
var _board: HexBoardView
var _round_num_lbl: Label
var _round_max_lbl: Label
var _vp_me_lbl: Label
var _vp_opp_lbl: Label
var _vp_goal_lbl: Label
var _vp_rate_lbl: Label
var _vp_pad: MarginContainer
var _vp_bar_host: Control
var _clock_lbl: Label
var _phase_pill_panel: PanelContainer
var _phase_pill_lbl: Label
var _phase_sub_lbl: Label
var _banner_lbl: Label
var _res_chip_lbls: Dictionary = {}
var _res_inc_lbls: Dictionary = {}
var _res_cell_panels: Dictionary = {}
var _auto_pass: AutoPass
var _pass_button: Button
var _pass_hint: Label
var _log_count_lbl: Label
var _log_rtl: RichTextLabel
var _log_frame: PanelContainer
var _log_toggle_btn: Button
var _top_bar_dim_nodes: Array[Control] = []
var _toast_panel: PanelContainer
var _toast_lbl: Label
var _toast_timer: float = 0.0
var _ai_banner_panel: PanelContainer
var _ai_banner_lbl: Label
var _ai_banner_timer: float = 0.0
var _ai_speed_btn: Button
var _inspect_modal: CardInspectModal
var _tutorial_overlay: TutorialOverlay

var _hand_dock: HandDock
var _inspector: SectorInspector
var _sector_scroll: ScrollContainer
var _bid_modal: InitiativeBid
var _battle_order_modal: BattleOrder
var _combat_modal: CombatPanel
var _combat_input_pending := false
var _gameover_modal: Debrief
var _forfeit_dialog: ForfeitDialog
var _spy_intel: SpyIntel


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build_ui()
	get_window().size_changed.connect(_refresh_screen_size)
	_refresh_screen_size()
	NetworkManager.view_updated.connect(apply_view)
	NetworkManager.action_rejected.connect(func(reason: String):
		_combat_input_pending = false
		_auto_pass.rejected()
		_hand_dock.show_selection(_order_view(), _selected_hand_idx)
		_show_toast(reason)
	)
	NetworkManager.peer_disconnected_notice.connect(_on_peer_disconnected)
	if not NetworkManager.current_view.is_empty():
		apply_view(NetworkManager.current_view)


func _refresh_screen_size() -> void:
	# The canvas stretches from 1280 × 720. Use the displayed size so a high
	# pixel density phone gets the same controls as a low density one.
	var pixels := get_window().size
	if OS.has_feature("web"):
		var browser := JavaScriptBridge.get_interface("window")
		pixels = Vector2i(browser.innerWidth, browser.innerHeight)
	var compact := pixels.x < 1040 or pixels.y < 585
	_auto_pass.set_compact(compact)
	_hand_dock.set_compact(compact)
	_tutorial_overlay.set_compact(compact)
	if _tutorial_overlay.visible:
		_refresh_tutorial_overlay.call_deferred()
	for cell in _res_cell_panels.values():
		cell.custom_minimum_size.x = 58 if compact else 67
	_phase_pill_lbl.add_theme_font_size_override("font_size", 12 if compact else 10)
	_phase_sub_lbl.add_theme_font_size_override("font_size", 12 if compact else 10)
	_pass_hint.add_theme_font_size_override("font_size", 15 if compact else 13)
	_log_toggle_btn.custom_minimum_size = Vector2(78, 44) if compact else Vector2(46, 18)
	_log_toggle_btn.add_theme_font_size_override("font_size", 14 if compact else 9)
	for style in ["normal_font_size", "bold_font_size", "mono_font_size"]:
		_log_rtl.add_theme_font_size_override(style, 17 if compact else 12)
	_log_frame.size_flags_stretch_ratio = 1.8 if compact else 1.0


func _process(delta: float) -> void:
	if _toast_timer > 0.0:
		_toast_timer -= delta
		if _toast_timer <= 0.0:
			_hide_toast()
	if _ai_banner_timer > 0.0:
		_ai_banner_timer -= delta
		if _ai_banner_timer <= 0.0 and _ai_banner_panel != null:
			_ai_banner_panel.visible = false
	if not view.is_empty() and view.has("players"):
		_update_clock_display()

	if not _dialog_open():
		_combat_modal.advance_summary(delta)
		_auto_pass.advance(delta)


func _dialog_open() -> bool:
	return _inspect_modal.visible or _spy_intel.visible or _forfeit_dialog.visible or _gameover_modal.visible


func _pass_turn() -> void:
	if _pass_button.disabled or _dialog_open():
		return
	NoirAudio.play_sfx("click")
	_clear_selection()
	NetworkManager.send_match_action({"type": "PASS"})


func _order_view() -> Dictionary:
	# Keep inspection available during the cancel window, but block new orders.
	if not _auto_pass.passing():
		return view
	var waiting := view.duplicate()
	waiting["active_player"] = -1
	return waiting


func _on_auto_pass_changed() -> void:
	if _auto_pass.passing():
		_clear_selection()
	elif NetworkManager.is_tutorial_active():
		_refresh_tutorial_overlay()
	_refresh_pass_button()
	_hand_dock.refresh(_order_view(), _selected_hand_idx, int(view.get("spy_intel_rounds", 0)))
	if _inspector.inspected_key != "":
		_refresh_inspector(_inspector.inspected_key)


func _refresh_pass_button() -> void:
	var my_turn: bool = view.phase == "action" and view.active_player == view.viewer
	_pass_button.disabled = not my_turn or _auto_pass.passing()
	_pass_button.tooltip_text = ""
	_pass_hint.text = ""
	if view.phase == "action":
		var closes: bool = int(view.last_passer) >= 0
		_pass_button.tooltip_text = "Two consecutive passes end %s. If your opponent acts, you get another turn.\nThe first to pass opens Attacks or gets the first battle pick." % str(view.order_phase).capitalize()
		if _auto_pass.passing():
			_pass_button.text = "AUTO PASSING  »"
		elif my_turn:
			_pass_button.text = "[P]  END " + str(view.order_phase).to_upper() if closes else "[P]  PASS"
		else:
			_pass_button.text = "YOU PASSED" if closes else "STANDBY"
		_pass_hint.text = _pass_outcome(my_turn, closes)
	else:
		_pass_button.text = "STANDBY"
	if my_turn and NetworkManager.is_tutorial_active():
		var step := NetworkManager.tutorial.get_current_step()
		if _auto_pass.visible or step.get("allowed", {}).get("type") != "PASS":
			_pass_button.disabled = true
			_pass_button.tooltip_text = step.get("reject_hint", "")
			if not _auto_pass.visible:
				_pass_button.text = "FOLLOW GUIDE"
				_pass_hint.text = ""
			elif not _auto_pass.passing():
				_pass_button.text = "◀ AUTO PASS"
	_pass_hint.add_theme_color_override("font_color", ThemePalette.TEXT_MUTED if _pass_button.disabled else ThemePalette.BG_CARBON)
	_pass_button.get_theme_stylebox("disabled").content_margin_bottom = 1 if _pass_hint.text.is_empty() else 18
	_pass_button.accessibility_description = _pass_hint.text


func _pass_outcome(my_turn: bool, closes: bool) -> String:
	if not my_turn and not closes:
		return "Opponent has one order"
	if view.order_phase == "operations":
		return "Opponent opens Attacks" if my_turn and closes else "You open Attacks if they pass"
	# Use only the projected battles. Private enclave fights may be hidden,
	# and a commander cannot choose the order of someone else's fights.
	var battles: Array = view.get("contested_battles", [])
	if not my_turn or not closes:
		return "You pick first if they pass" if battles.size() > 1 else "Two passes end Attacks"
	if battles.is_empty():
		return "Upkeep after any battles"
	var shared := 0
	for battle in battles:
		if int(battle.defender_idx) >= 0:
			shared += 1
	if shared > 1:
		return "Opponent picks first battle"
	return "Resolve battles before upkeep" if battles.size() > 1 else "Resolve battle before upkeep"


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and view.get("phase") == "action" and not _dialog_open():
		var key: Key = event.get_keycode_with_modifiers()
		if key == KEY_P:
			_pass_turn()
		elif key == KEY_A and _auto_pass.visible:
			_auto_pass.toggle(AutoPass.Mode.ALL)
		elif key == KEY_N and _auto_pass.visible:
			_auto_pass.toggle(AutoPass.Mode.NO_ACTIONS)
		else:
			key = KEY_NONE
		if key != KEY_NONE:
			get_viewport().set_input_as_handled()
			return
	if not event.is_action_pressed("ui_cancel") or _inspect_modal.visible or _gameover_modal.visible:
		return
	if _spy_intel.visible:
		_spy_intel.hide()
	elif _pending_mode != "" or _selected_hand_idx >= 0 or _selected_army_id != "":
		_clear_selection()
		_hand_dock.show_selection(_order_view(), _selected_hand_idx)
	else:
		return
	get_viewport().set_input_as_handled()


func _build_ui() -> void:
	var bg := ColorRect.new()
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.color = ThemePalette.BG_VOID
	add_child(bg)

	_hud = VBoxContainer.new()
	_hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_hud.add_theme_constant_override("separation", 0)
	add_child(_hud)

	var top_bar := PanelContainer.new()
	top_bar.custom_minimum_size = Vector2(0, Chrome.TOP_BAR_H)
	var tb_sb := StyleBoxFlat.new()
	tb_sb.bg_color = ThemePalette.BG_CARBON
	tb_sb.border_color = ThemePalette.LINE_BRIGHT
	tb_sb.border_width_bottom = 2
	tb_sb.set_content_margin_all(0)
	top_bar.add_theme_stylebox_override("panel", tb_sb)
	_hud.add_child(top_bar)

	var top_root := HBoxContainer.new()
	top_root.add_theme_constant_override("separation", 0)
	top_bar.add_child(top_root)

	var top_left := HBoxContainer.new()
	top_left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_left.add_theme_constant_override("separation", 0)
	top_root.add_child(top_left)

	var rnd_slab := PanelContainer.new()
	rnd_slab.custom_minimum_size = Vector2(78, 0)
	var rnd_sb := StyleBoxFlat.new()
	rnd_sb.bg_color = ThemePalette.SIGNAL_VOLT
	rnd_sb.content_margin_left = 8
	rnd_sb.content_margin_right = 8
	rnd_sb.content_margin_top = 4
	rnd_sb.content_margin_bottom = 3
	rnd_slab.add_theme_stylebox_override("panel", rnd_sb)
	top_left.add_child(rnd_slab)
	_top_bar_dim_nodes.clear()
	_top_bar_dim_nodes.append(rnd_slab)

	var rnd_vb := VBoxContainer.new()
	rnd_vb.alignment = BoxContainer.ALIGNMENT_CENTER
	rnd_vb.add_theme_constant_override("separation", 0)
	rnd_slab.add_child(rnd_vb)

	var rnd_tag := Label.new()
	rnd_tag.text = "ROUND"
	rnd_tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ThemePalette.style_mono_label(rnd_tag, 8, ThemePalette.BG_CARBON, true)
	rnd_vb.add_child(rnd_tag)

	var rnd_num_hb := HBoxContainer.new()
	rnd_num_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	rnd_num_hb.add_theme_constant_override("separation", 2)
	rnd_vb.add_child(rnd_num_hb)

	_round_num_lbl = Label.new()
	_round_num_lbl.text = "01"
	ThemePalette.style_title_label(_round_num_lbl, 31, ThemePalette.BG_CARBON)
	_round_num_lbl.remove_theme_color_override("font_shadow_color")
	rnd_num_hb.add_child(_round_num_lbl)

	_round_max_lbl = Label.new()
	_round_max_lbl.text = "/22"
	_round_max_lbl.size_flags_vertical = Control.SIZE_SHRINK_END
	ThemePalette.style_mono_label(_round_max_lbl, 9, Color(0.08, 0.12, 0.04, 0.85), true)
	rnd_num_hb.add_child(_round_max_lbl)

	top_left.add_child(Chrome.vertical_rule(ThemePalette.LINE_CRISP))

	# Module 2: VP Extraction Race Gauge + Precision Chess Clock (182px)
	var vp_pad := MarginContainer.new()
	vp_pad.custom_minimum_size = Vector2(182, 0)
	vp_pad.mouse_filter = Control.MOUSE_FILTER_STOP
	vp_pad.add_theme_constant_override("margin_left", 10)
	vp_pad.add_theme_constant_override("margin_right", 10)
	vp_pad.add_theme_constant_override("margin_top", 4)
	vp_pad.add_theme_constant_override("margin_bottom", 4)
	top_left.add_child(vp_pad)
	_vp_pad = vp_pad
	_top_bar_dim_nodes.append(vp_pad)

	var vp_vb := VBoxContainer.new()
	vp_vb.alignment = BoxContainer.ALIGNMENT_CENTER
	vp_vb.add_theme_constant_override("separation", 3)
	vp_pad.add_child(vp_vb)

	var vp_top := HBoxContainer.new()
	vp_top.alignment = BoxContainer.ALIGNMENT_CENTER
	vp_top.add_theme_constant_override("separation", 3)
	vp_vb.add_child(vp_top)

	var vp_tag := Label.new()
	vp_tag.text = "VP"
	ThemePalette.style_mono_label(vp_tag, 8, ThemePalette.BONE_WHITE, true)
	vp_top.add_child(vp_tag)

	_vp_rate_lbl = Label.new()
	_vp_rate_lbl.text = "0/R"
	_vp_rate_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ThemePalette.style_mono_label(_vp_rate_lbl, 8, ThemePalette.TEXT_MUTED, true)
	vp_top.add_child(_vp_rate_lbl)

	_vp_me_lbl = Label.new()
	_vp_me_lbl.text = "00"
	ThemePalette.style_title_label(_vp_me_lbl, 18, ThemePalette.SIGNAL_VOLT)
	_vp_me_lbl.remove_theme_color_override("font_shadow_color")
	vp_top.add_child(_vp_me_lbl)

	var vp_dash := Label.new()
	vp_dash.text = "–"
	ThemePalette.style_mono_label(vp_dash, 10, ThemePalette.TEXT_FAINT)
	vp_top.add_child(vp_dash)

	_vp_opp_lbl = Label.new()
	_vp_opp_lbl.text = "00"
	ThemePalette.style_title_label(_vp_opp_lbl, 18, ThemePalette.SIGNAL_RED)
	_vp_opp_lbl.remove_theme_color_override("font_shadow_color")
	vp_top.add_child(_vp_opp_lbl)

	_vp_goal_lbl = Label.new()
	_vp_goal_lbl.text = "/18"
	ThemePalette.style_mono_label(_vp_goal_lbl, 9, ThemePalette.TEXT_MUTED, true)
	vp_top.add_child(_vp_goal_lbl)

	_vp_bar_host = Control.new()
	_vp_bar_host.custom_minimum_size = Vector2(0, 10)
	_vp_bar_host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vp_vb.add_child(_vp_bar_host)

	var clk_hb := HBoxContainer.new()
	clk_hb.add_theme_constant_override("separation", 5)
	clk_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	vp_vb.add_child(clk_hb)

	var clk_dot := ColorRect.new()
	clk_dot.custom_minimum_size = Vector2(4, 4)
	clk_dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	clk_dot.color = ThemePalette.SIGNAL_CYAN
	clk_hb.add_child(clk_dot)

	var clk_tag := Label.new()
	clk_tag.text = "CLK"
	ThemePalette.style_mono_label(clk_tag, 8, ThemePalette.TEXT_FAINT)
	clk_hb.add_child(clk_tag)

	_clock_lbl = Label.new()
	_clock_lbl.text = "40:00 // 40:00"
	_clock_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_clock_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	ThemePalette.style_mono_label(_clock_lbl, 10, ThemePalette.BONE_WHITE, true)
	clk_hb.add_child(_clock_lbl)

	top_left.add_child(Chrome.vertical_rule(ThemePalette.LINE_CRISP))

	var ph_pad := MarginContainer.new()
	ph_pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ph_pad.custom_minimum_size = Vector2(180, 0)
	ph_pad.add_theme_constant_override("margin_left", 12)
	ph_pad.add_theme_constant_override("margin_right", 10)
	ph_pad.add_theme_constant_override("margin_top", 5)
	ph_pad.add_theme_constant_override("margin_bottom", 4)
	top_left.add_child(ph_pad)
	_top_bar_dim_nodes.append(ph_pad)

	var ph_vb := VBoxContainer.new()
	ph_vb.alignment = BoxContainer.ALIGNMENT_CENTER
	ph_vb.add_theme_constant_override("separation", 2)
	ph_pad.add_child(ph_vb)

	var ph_meta := HBoxContainer.new()
	ph_meta.add_theme_constant_override("separation", 6)
	ph_meta.alignment = BoxContainer.ALIGNMENT_CENTER
	ph_vb.add_child(ph_meta)

	_phase_pill_panel = PanelContainer.new()
	var pp_sb := StyleBoxFlat.new()
	pp_sb.bg_color = ThemePalette.SIGNAL_VOLT
	pp_sb.content_margin_left = 5
	pp_sb.content_margin_right = 5
	pp_sb.content_margin_top = 1
	pp_sb.content_margin_bottom = 1
	_phase_pill_panel.add_theme_stylebox_override("panel", pp_sb)
	ph_meta.add_child(_phase_pill_panel)

	_phase_pill_lbl = Label.new()
	_phase_pill_lbl.text = "ACTIVE"
	ThemePalette.style_mono_label(_phase_pill_lbl, 9, ThemePalette.BG_CARBON, true)
	_phase_pill_panel.add_child(_phase_pill_lbl)

	_phase_sub_lbl = Label.new()
	_phase_sub_lbl.text = "VESPERA-IV // MONSOON"
	_phase_sub_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_phase_sub_lbl.clip_text = true
	_phase_sub_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	ThemePalette.style_mono_label(_phase_sub_lbl, 10, ThemePalette.TEXT_MUTED)
	ph_meta.add_child(_phase_sub_lbl)

	_banner_lbl = Label.new()
	_banner_lbl.text = "MONSOON SECTOR"
	_banner_lbl.clip_text = true
	_banner_lbl.mouse_filter = Control.MOUSE_FILTER_PASS
	_banner_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	ThemePalette.style_title_label(_banner_lbl, 22, ThemePalette.BONE_WHITE)
	_banner_lbl.remove_theme_color_override("font_shadow_color")
	ph_vb.add_child(_banner_lbl)

	top_left.add_child(Chrome.vertical_rule(ThemePalette.LINE_CRISP))

	var res_pad := MarginContainer.new()
	res_pad.add_theme_constant_override("margin_left", 7)
	res_pad.add_theme_constant_override("margin_right", 7)
	res_pad.add_theme_constant_override("margin_top", 5)
	res_pad.add_theme_constant_override("margin_bottom", 5)
	top_left.add_child(res_pad)

	var res_hb := HBoxContainer.new()
	res_hb.add_theme_constant_override("separation", 4)
	res_pad.add_child(res_hb)
	_res_chip_lbls.clear()
	_res_inc_lbls.clear()
	_res_cell_panels.clear()
	for rk in ["manpower", "alloy", "juice", "resin"]:
		var rcol: Color = ThemePalette.RESOURCE_COLORS[rk]
		var rcell := PanelContainer.new()
		rcell.custom_minimum_size = Vector2(67, 46)
		rcell.mouse_filter = Control.MOUSE_FILTER_STOP
		var rsb := StyleBoxFlat.new()
		rsb.bg_color = Color(0.042, 0.058, 0.072, 0.96)
		rsb.border_color = rcol * Color(1, 1, 1, 0.42)
		rsb.set_border_width_all(1)
		rsb.border_width_top = 3
		rsb.content_margin_left = 5
		rsb.content_margin_right = 5
		rsb.content_margin_top = 3
		rsb.content_margin_bottom = 2
		rcell.add_theme_stylebox_override("panel", rsb)
		res_hb.add_child(rcell)
		_res_cell_panels[rk] = rcell

		var rvb := VBoxContainer.new()
		rvb.alignment = BoxContainer.ALIGNMENT_CENTER
		rvb.add_theme_constant_override("separation", 0)
		rvb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		rcell.add_child(rvb)

		var rhdr := HBoxContainer.new()
		rhdr.add_theme_constant_override("separation", 3)
		rhdr.alignment = BoxContainer.ALIGNMENT_CENTER
		rhdr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		rvb.add_child(rhdr)
		rhdr.add_child(GraphicChrome.make_resource_icon(rk, rcol, 9.0))
		var rcode := Label.new()
		rcode.text = str(ThemePalette.RESOURCE_SHORT[rk])
		rcode.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		rcode.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ThemePalette.style_mono_label(rcode, 8, rcol.lightened(0.14), true)
		rhdr.add_child(rcode)

		var rinc := Label.new()
		rinc.text = "+0"
		rinc.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ThemePalette.style_mono_label(rinc, 8, ThemePalette.SIGNAL_VOLT, true)
		_res_inc_lbls[rk] = rinc
		rhdr.add_child(rinc)

		var rval := Label.new()
		rval.text = "00"
		rval.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		rval.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ThemePalette.style_title_label(rval, 22, ThemePalette.BONE_WHITE)
		rval.remove_theme_color_override("font_shadow_color")
		_res_chip_lbls[rk] = rval
		rvb.add_child(rval)

	top_left.add_child(Chrome.vertical_rule(ThemePalette.LINE_CRISP))

	var pass_pad := MarginContainer.new()
	pass_pad.add_theme_constant_override("margin_left", 10)
	pass_pad.add_theme_constant_override("margin_right", 10)
	pass_pad.add_theme_constant_override("margin_top", 4)
	pass_pad.add_theme_constant_override("margin_bottom", 4)
	top_left.add_child(pass_pad)
	_top_bar_dim_nodes.append(pass_pad)

	_auto_pass = AutoPass.new()
	_auto_pass.mode_changed.connect(_on_auto_pass_changed)
	pass_pad.add_child(_auto_pass)

	top_root.add_child(Chrome.vertical_rule(ThemePalette.LINE_BRIGHT))

	var top_right := MarginContainer.new()
	top_right.custom_minimum_size = Vector2(Chrome.RIGHT_COL_W, 0)
	top_right.add_theme_constant_override("margin_left", 10)
	top_right.add_theme_constant_override("margin_right", 10)
	top_right.add_theme_constant_override("margin_top", 6)
	top_right.add_theme_constant_override("margin_bottom", 6)
	top_root.add_child(top_right)
	_top_bar_dim_nodes.append(top_right)

	var tr_hb := HBoxContainer.new()
	tr_hb.add_theme_constant_override("separation", 6)
	top_right.add_child(tr_hb)

	_pass_button = Button.new()
	_pass_button.text = "STANDBY"
	_pass_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_pass_button.custom_minimum_size = Vector2(0, 42)
	ThemePalette.apply_solid_cta_button(_pass_button, ThemePalette.SIGNAL_VOLT)
	_pass_button.add_theme_font_size_override("font_size", 19)
	for state in ["normal", "hover", "pressed", "disabled"]:
		var style := _pass_button.get_theme_stylebox(state)
		style.content_margin_top = 1
		style.content_margin_bottom = 18
	_pass_button.pressed.connect(_pass_turn)
	tr_hb.add_child(_pass_button)
	_pass_hint = Label.new()
	_pass_hint.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_pass_hint.offset_top = -22
	_pass_hint.offset_bottom = -4
	_pass_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pass_hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_pass_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ThemePalette.style_grotesk_label(_pass_hint, 13, ThemePalette.BG_CARBON)
	_pass_button.add_child(_pass_hint)

	var quit_btn := Button.new()
	quit_btn.text = "✕"
	quit_btn.tooltip_text = "Forfeit / Exit Match"
	quit_btn.custom_minimum_size = Vector2(46, 42)
	var q_norm := StyleBoxFlat.new()
	q_norm.bg_color = Color(0.055, 0.032, 0.038, 0.94)
	q_norm.border_color = ThemePalette.SIGNAL_RED * Color(1, 1, 1, 0.52)
	q_norm.set_border_width_all(1)
	q_norm.border_width_top = 3
	var q_hov := q_norm.duplicate()
	q_hov.bg_color = ThemePalette.SIGNAL_RED
	q_hov.border_color = ThemePalette.SIGNAL_RED
	quit_btn.add_theme_stylebox_override("normal", q_norm)
	quit_btn.add_theme_stylebox_override("hover", q_hov)
	quit_btn.add_theme_stylebox_override("pressed", q_hov)
	quit_btn.add_theme_font_override("font", ThemePalette.font_condensed)
	quit_btn.add_theme_font_size_override("font_size", 15)
	quit_btn.add_theme_color_override("font_color", ThemePalette.SIGNAL_RED.lightened(0.15))
	quit_btn.add_theme_color_override("font_hover_color", ThemePalette.BG_CARBON)
	quit_btn.add_theme_color_override("font_pressed_color", ThemePalette.BG_CARBON)
	quit_btn.pressed.connect(func():
		if view.get("phase", "") == "game_over":
			NetworkManager.disconnect_session()
			exit_to_menu.emit()
		else:
			_forfeit_dialog.open()
	)
	tr_hb.add_child(quit_btn)

	_map_row = HBoxContainer.new()
	_map_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_map_row.add_theme_constant_override("separation", 0)
	_hud.add_child(_map_row)

	var board_wrap := Control.new()
	board_wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	board_wrap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_map_row.add_child(board_wrap)

	_board = HexBoardView.new()
	_board.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_board.hex_clicked.connect(_on_hex_clicked)
	_board.board_event_visualized.connect(_on_board_event_visualized)
	board_wrap.add_child(_board)

	# Monsoon rain ambient overlay over board (non-blocking)
	var rain := ColorRect.new()
	rain.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	rain.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rain.color = Color(0, 0, 0, 0)
	var rmat := ShaderMaterial.new()
	rmat.shader = load("res://shaders/monsoon_rain.gdshader")
	rain.material = rmat
	board_wrap.add_child(rain)

	_toast_panel = PanelContainer.new()
	_toast_panel.position = Vector2(14, 12)
	_toast_panel.z_index = 90
	_toast_panel.visible = false
	_toast_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var t_sb := StyleBoxFlat.new()
	t_sb.bg_color = Color(0.03, 0.045, 0.058, 0.94)
	t_sb.border_color = ThemePalette.SIGNAL_VOLT
	t_sb.set_border_width_all(1)
	t_sb.border_width_left = 4
	t_sb.content_margin_left = 10
	t_sb.content_margin_right = 12
	t_sb.content_margin_top = 5
	t_sb.content_margin_bottom = 5
	_toast_panel.add_theme_stylebox_override("panel", t_sb)
	board_wrap.add_child(_toast_panel)

	_toast_lbl = Label.new()
	ThemePalette.style_mono_label(_toast_lbl, 10, ThemePalette.SIGNAL_VOLT, true)
	_toast_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_panel.add_child(_toast_lbl)

	_ai_banner_panel = PanelContainer.new()
	_ai_banner_panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_ai_banner_panel.offset_left = -424
	_ai_banner_panel.offset_right = -14
	_ai_banner_panel.offset_top = 12
	_ai_banner_panel.offset_bottom = 38
	_ai_banner_panel.visible = false
	_ai_banner_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ab_sb := StyleBoxFlat.new()
	ab_sb.bg_color = Color(0.055, 0.025, 0.032, 0.94)
	ab_sb.border_color = ThemePalette.SIGNAL_AMBER
	ab_sb.set_border_width_all(1)
	ab_sb.border_width_right = 4
	ab_sb.content_margin_left = 10
	ab_sb.content_margin_right = 10
	ab_sb.content_margin_top = 4
	ab_sb.content_margin_bottom = 4
	_ai_banner_panel.add_theme_stylebox_override("panel", ab_sb)
	board_wrap.add_child(_ai_banner_panel)

	_ai_banner_lbl = Label.new()
	_ai_banner_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_ai_banner_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_ai_banner_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ThemePalette.style_mono_label(_ai_banner_lbl, 10, ThemePalette.AMBER_LIGHT, true)
	_ai_banner_panel.add_child(_ai_banner_lbl)

	var cam_panel := PanelContainer.new()
	cam_panel.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	cam_panel.offset_left = 12
	cam_panel.offset_top = -40
	cam_panel.offset_right = 236
	cam_panel.offset_bottom = -10
	var cam_sb := StyleBoxFlat.new()
	cam_sb.bg_color = Color(0.03, 0.045, 0.06, 0.92)
	cam_sb.border_color = ThemePalette.LINE_BRIGHT
	cam_sb.set_border_width_all(1)
	cam_sb.border_width_left = 3
	cam_sb.set_content_margin_all(3)
	cam_panel.add_theme_stylebox_override("panel", cam_sb)
	board_wrap.add_child(cam_panel)

	var cam_hb := HBoxContainer.new()
	cam_hb.add_theme_constant_override("separation", 3)
	cam_panel.add_child(cam_hb)

	var recenter := Button.new()
	recenter.text = "FIT VIEW"
	recenter.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ThemePalette.apply_button_theme(recenter, ThemePalette.BONE_WHITE)
	recenter.add_theme_font_size_override("font_size", 10)
	recenter.pressed.connect(func(): _board.center_board())
	cam_hb.add_child(recenter)

	var z_in := Button.new()
	z_in.text = "+"
	z_in.custom_minimum_size = Vector2(24, 0)
	ThemePalette.apply_button_theme(z_in, ThemePalette.TEXT_MUTED)
	z_in.add_theme_font_size_override("font_size", 11)
	z_in.pressed.connect(func(): _board.adjust_zoom(1.18))
	cam_hb.add_child(z_in)

	var z_out := Button.new()
	z_out.text = "−"
	z_out.custom_minimum_size = Vector2(24, 0)
	ThemePalette.apply_button_theme(z_out, ThemePalette.TEXT_MUTED)
	z_out.add_theme_font_size_override("font_size", 11)
	z_out.pressed.connect(func(): _board.adjust_zoom(0.84))
	cam_hb.add_child(z_out)

	_ai_speed_btn = Button.new()
	_ai_speed_btn.text = "AI 1X"
	_ai_speed_btn.tooltip_text = "Toggle AI move playback speed (1x Cinematic / 2x Fast)"
	_ai_speed_btn.custom_minimum_size = Vector2(54, 0)
	ThemePalette.apply_button_theme(_ai_speed_btn, ThemePalette.LINE_BRIGHT)
	_ai_speed_btn.add_theme_font_size_override("font_size", 10)
	_ai_speed_btn.pressed.connect(func():
		NoirAudio.play_sfx("click")
		NetworkManager.ai_speed_mult = 2.0 if NetworkManager.ai_speed_mult < 1.5 else 1.0
		_ai_speed_btn.text = "AI 2X" if NetworkManager.ai_speed_mult >= 1.5 else "AI 1X"
	)
	cam_hb.add_child(_ai_speed_btn)

	_map_row.add_child(Chrome.vertical_rule(ThemePalette.LINE_BRIGHT))

	var side_panel := PanelContainer.new()
	side_panel.custom_minimum_size = Vector2(Chrome.RIGHT_COL_W, 0)
	side_panel.clip_contents = true
	var sp_sb := StyleBoxFlat.new()
	sp_sb.bg_color = ThemePalette.BG_PANEL
	sp_sb.set_content_margin_all(10)
	side_panel.add_theme_stylebox_override("panel", sp_sb)
	_map_row.add_child(side_panel)

	var side_vb := VBoxContainer.new()
	side_vb.add_theme_constant_override("separation", 6)
	side_panel.add_child(side_vb)

	# One scroll area keeps every action accessible even with full infantry transports.
	_sector_scroll = ScrollContainer.new()
	_sector_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_sector_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_sector_scroll.size_flags_stretch_ratio = 3
	side_vb.add_child(_sector_scroll)
	_inspector = SectorInspector.new()
	_inspector.inspect_requested.connect(_inspect_combat_entity)
	_inspector.unload_requested.connect(_enter_unload_mode)
	_inspector.operation_requested.connect(_enter_targeted_op)
	_inspector.smoke_requested.connect(_enter_smoke_mode)
	_inspector.silo_requested.connect(_enter_silo_mode)
	_sector_scroll.add_child(_inspector)

	var log_rule := ColorRect.new()
	log_rule.custom_minimum_size = Vector2(0, 1)
	log_rule.color = ThemePalette.LINE_CRISP
	side_vb.add_child(log_rule)

	var log_hdr_hb := HBoxContainer.new()
	log_hdr_hb.add_theme_constant_override("separation", 6)
	log_hdr_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	side_vb.add_child(log_hdr_hb)

	var log_hdr := Label.new()
	log_hdr.text = "MATCH LOG"
	ThemePalette.style_expanded_label(log_hdr, 10, ThemePalette.TEXT_MUTED)
	log_hdr_hb.add_child(log_hdr)

	_log_count_lbl = Label.new()
	_log_count_lbl.text = "00"
	_log_count_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_log_count_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	ThemePalette.style_mono_label(_log_count_lbl, 10, ThemePalette.TEXT_FAINT)
	log_hdr_hb.add_child(_log_count_lbl)

	_log_toggle_btn = Button.new()
	_log_toggle_btn.text = "HIDE"
	_log_toggle_btn.custom_minimum_size = Vector2(46, 18)
	ThemePalette.apply_button_theme(_log_toggle_btn, ThemePalette.LINE_BRIGHT)
	_log_toggle_btn.add_theme_font_size_override("font_size", 9)
	_log_toggle_btn.pressed.connect(func():
		NoirAudio.play_sfx("click")
		if _log_frame != null:
			_log_frame.visible = not _log_frame.visible
			_log_toggle_btn.text = "HIDE" if _log_frame.visible else "SHOW"
	)
	log_hdr_hb.add_child(_log_toggle_btn)

	_log_frame = PanelContainer.new()
	_log_frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_log_frame.add_theme_stylebox_override("panel", ThemePalette.make_panel_style(ThemePalette.BG_VOID, ThemePalette.LINE_FAINT, 1, 0, 7))
	side_vb.add_child(_log_frame)

	_log_rtl = RichTextLabel.new()
	_log_rtl.bbcode_enabled = true
	_log_rtl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_log_rtl.scroll_following = true
	_log_rtl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_log_rtl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_log_rtl.add_theme_font_size_override("normal_font_size", 12)
	_log_rtl.add_theme_font_size_override("bold_font_size", 12)
	_log_rtl.add_theme_font_size_override("mono_font_size", 11)
	_log_rtl.add_theme_constant_override("line_separation", 2)
	var vbar := _log_rtl.get_v_scroll_bar()
	if vbar != null:
		vbar.custom_minimum_size = Vector2(5, 0)
		var track_sb := StyleBoxFlat.new()
		track_sb.bg_color = Color(0.03, 0.045, 0.058, 0.9)
		var grab_sb := StyleBoxFlat.new()
		grab_sb.bg_color = ThemePalette.LINE_BRIGHT
		vbar.add_theme_stylebox_override("scroll", track_sb)
		vbar.add_theme_stylebox_override("grabber", grab_sb)
		vbar.add_theme_stylebox_override("grabber_highlight", grab_sb)
		vbar.add_theme_stylebox_override("grabber_pressed", grab_sb)
	_log_frame.add_child(_log_rtl)

	_hand_dock = HandDock.new()
	_hand_dock.card_clicked.connect(_on_hand_card_clicked)
	_hand_dock.inspect_requested.connect(func(card: Dictionary, foil: bool):
		_inspect_modal.show_card(card, foil, false)
	)
	_hud.add_child(_hand_dock)
	_build_overlays()


func _build_overlays() -> void:
	_bid_modal = InitiativeBid.new()
	_bid_modal.allocation_changed.connect(_refresh_tutorial_overlay)
	add_child(_bid_modal)
	_battle_order_modal = BattleOrder.new()
	add_child(_battle_order_modal)
	_combat_modal = CombatPanel.new()
	_combat_modal.inspect_requested.connect(_inspect_combat_entity)
	_combat_modal.action_requested.connect(_queue_combat_action)
	add_child(_combat_modal)
	_spy_intel = SpyIntel.new()
	_spy_intel.inspect_requested.connect(_inspect_combat_entity)
	_hand_dock.intel_requested.connect(_spy_intel.open)
	add_child(_spy_intel)
	_gameover_modal = Debrief.new()
	_gameover_modal.exit_to_menu.connect(exit_to_menu.emit)
	_gameover_modal.exit_to_packs.connect(exit_to_packs.emit)
	add_child(_gameover_modal)
	_inspect_modal = CardInspectModal.new()
	add_child(_inspect_modal)
	_tutorial_overlay = TutorialOverlay.new()
	_tutorial_overlay.restart_requested.connect(func():
		var sp := NetworkManager.tutorial.script_path if NetworkManager.tutorial != null else TutorialController.DEFAULT_SCRIPT_PATH
		NetworkManager.start_tutorial(sp)
	)

	_forfeit_dialog = ForfeitDialog.new()
	_forfeit_dialog.confirmed.connect(func():
		if not view.is_empty() and view["phase"] != "game_over":
			NetworkManager.send_match_action({"type": "FORFEIT"})
	)
	_tutorial_overlay.exit_requested.connect(_forfeit_dialog.open)
	add_child(_tutorial_overlay)
	add_child(_forfeit_dialog)
	for layer in [_forfeit_dialog, _inspect_modal, _gameover_modal, _spy_intel, _bid_modal, _battle_order_modal, _combat_modal]:
		layer.visibility_changed.connect(_sync_focus)


func _sync_focus() -> void:
	# A modal hides controls from the mouse but leaves their keyboard focus intact.
	# Disable covered subtrees, keeping the hand and top bar live during battles.
	if not is_inside_tree() or is_queued_for_deletion():
		return
	var blocked := false
	for layer in [_forfeit_dialog, _inspect_modal, _gameover_modal, _spy_intel]:
		layer.focus_behavior_recursive = FOCUS_BEHAVIOR_DISABLED if blocked else FOCUS_BEHAVIOR_INHERITED
		blocked = blocked or layer.visible
	for layer in [_hud, _tutorial_overlay, _bid_modal, _battle_order_modal, _combat_modal]:
		layer.focus_behavior_recursive = FOCUS_BEHAVIOR_DISABLED if blocked else FOCUS_BEHAVIOR_INHERITED
	var covered := blocked or _bid_modal.visible or _battle_order_modal.visible or _combat_modal.visible
	_map_row.focus_behavior_recursive = FOCUS_BEHAVIOR_DISABLED if covered else FOCUS_BEHAVIOR_INHERITED
	var focused := get_viewport().gui_get_focus_owner()
	if focused != null and focused.get_focus_mode_with_override() == FOCUS_NONE:
		focused.release_focus()


func apply_view(new_view: Dictionary) -> void:
	var prev_round := int(view.get("round", 0))
	var order_changed: bool = new_view.get("order_id") != view.get("order_id")
	if view.get("phase") == "combat_priority":
		# Card hints apply to one response window, including the other side's turn.
		_hide_toast()
	view = new_view
	_auto_pass.refresh(view)
	_combat_input_pending = false
	var viewer := int(view["viewer"])
	var me: Dictionary = view["players"][viewer]
	var opp: Dictionary = view["players"][1 - viewer]
	var phase := str(view["phase"])
	if order_changed or (phase == "initiative_bid" and int(view["round"]) != prev_round):
		_clear_selection()

	_board.supplied_hexes = MatchEngine.compute_supplied_hexes_for_state(view, viewer)
	_board.set_view(view)

	# Top Bar: Round Index Slab + VP Extraction Race + Chess Clock
	_round_num_lbl.text = "%02d" % int(view["round"])
	_round_max_lbl.text = "/%02d" % int(view["max_rounds"])
	var my_vp: int = int(me["vp"])
	var opp_vp: int = int(opp["vp"])
	var tgt_vp: int = int(view["vp_target"])
	var my_vp_rate: int = int(me.get("vp_per_round", 0))
	var opp_vp_rate: int = int(opp.get("vp_per_round", 0))
	var my_groves_cnt: int = int(me.get("groves_held", my_vp_rate))
	var opp_groves_cnt: int = int(opp.get("groves_held", opp_vp_rate))
	_vp_me_lbl.text = "%02d" % my_vp
	_vp_opp_lbl.text = "%02d" % opp_vp
	_vp_goal_lbl.text = "/%02d" % tgt_vp
	if _vp_rate_lbl != null:
		if my_vp_rate > 0:
			_vp_rate_lbl.text = "YOU +%d" % my_vp_rate
			_vp_rate_lbl.add_theme_color_override("font_color", ThemePalette.SIGNAL_VOLT)
		elif opp_vp_rate > 0:
			_vp_rate_lbl.text = "FOE +%d" % opp_vp_rate
			_vp_rate_lbl.add_theme_color_override("font_color", ThemePalette.SIGNAL_RED)
		elif my_groves_cnt > 0 and my_groves_cnt == opp_groves_cnt:
			_vp_rate_lbl.text = "TIED"
			_vp_rate_lbl.add_theme_color_override("font_color", ThemePalette.SIGNAL_AMBER)
		else:
			_vp_rate_lbl.text = "0/R"
			_vp_rate_lbl.add_theme_color_override("font_color", ThemePalette.TEXT_FAINT)
	if _vp_pad != null:
		_vp_pad.tooltip_text = "FIRST TO %d VP WINS\nYou · %d VP · %d groves · +%d VP/round\nOpponent · %d VP · %d groves · +%d VP/round\n\nAt upkeep, score 1 VP for each grove\nyou hold above your opponent’s total." % [
			tgt_vp, my_vp, my_groves_cnt, my_vp_rate, opp_vp, opp_groves_cnt, opp_vp_rate
		]
	Chrome.clear(_vp_bar_host)
	var vp_bar := GraphicChrome.make_vp_race_bar(my_vp, opp_vp, tgt_vp)
	vp_bar.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_vp_bar_host.add_child(vp_bar)
	_update_clock_display()

	var res: Dictionary = me["resources"]
	var inc_info: Dictionary = me.get("income", {})
	var inc_tot: Dictionary = inc_info.get("total", {})
	var inc_hq: Dictionary = inc_info.get("hq", {})
	var inc_col: Dictionary = inc_info.get("collectors", {})
	var act_cols: int = int(inc_info.get("active_collectors", 0))
	var dis_cols: int = int(inc_info.get("disabled_collectors", 0))
	for rk in _res_chip_lbls.keys():
		var rlbl: Label = _res_chip_lbls[rk]
		var ramt: int = int(res.get(rk, 0))
		var rrate: int = int(inc_tot.get(rk, 0))
		var hq_r: int = int(inc_hq.get(rk, 0))
		var col_r: int = int(inc_col.get(rk, 0))
		rlbl.text = "%02d" % ramt
		rlbl.add_theme_color_override("font_color", ThemePalette.BONE_WHITE if ramt > 0 else ThemePalette.TEXT_FAINT)
		if _res_inc_lbls.has(rk):
			var ilbl: Label = _res_inc_lbls[rk]
			ilbl.text = "+%d" % rrate
			ilbl.add_theme_color_override("font_color", ThemePalette.SIGNAL_VOLT if col_r > 0 else ThemePalette.TEXT_MUTED)
		if _res_cell_panels.has(rk):
			var rpanel: PanelContainer = _res_cell_panels[rk]
			var rname := str(rk).capitalize()
			var dis_note := "\n• Offline Collectors: %d (sabotaged)" % dis_cols if dis_cols > 0 else ""
			rpanel.tooltip_text = "%s: %d  (+%d / round at Upkeep)\n• HQ Base Production: +%d / round\n• Active Collectors (%d): +%d / round%s\nTip: Deploy Collector facilities on supplied resource hexes to harvest Node Yield + 1 every round, or play Supply Drop cards for instant bursts." % [
				rname.to_upper(), ramt, rrate, hq_r, act_cols, col_r, dis_note
			]

	# Active Phase Signal Banner
	var my_turn: bool = phase == "action" and int(view["active_player"]) == viewer
	var contested_cnt: int = view.get("contested_battles", []).size()
	var pp_sb: StyleBoxFlat = _phase_pill_panel.get_theme_stylebox("panel").duplicate()
	if phase == "initiative_bid":
		pp_sb.bg_color = ThemePalette.SIGNAL_AMBER
		_phase_pill_lbl.text = "SEALED BID"
		_phase_pill_lbl.add_theme_color_override("font_color", ThemePalette.BG_CARBON)
		_phase_sub_lbl.text = "BID FOR DICE"
		_banner_lbl.text = "SECRET INITIATIVE"
		_banner_lbl.add_theme_color_override("font_color", ThemePalette.SIGNAL_AMBER)
	elif phase == "combat_order":
		pp_sb.bg_color = ThemePalette.SIGNAL_VOLT
		_phase_pill_lbl.text = "COMBAT PHASE"
		_phase_pill_lbl.add_theme_color_override("font_color", ThemePalette.BG_CARBON)
		_phase_sub_lbl.text = "%d CONTESTED" % contested_cnt
		_banner_lbl.text = "ORDER BATTLES"
		_banner_lbl.add_theme_color_override("font_color", ThemePalette.SIGNAL_VOLT)
	elif phase == "combat_priority" or phase == "combat_resolved":
		pp_sb.bg_color = ThemePalette.SIGNAL_VOLT
		_phase_pill_lbl.text = "COMBAT STACK" if phase == "combat_priority" else "RESOLVED"
		_phase_pill_lbl.add_theme_color_override("font_color", ThemePalette.BG_CARBON)
		_phase_sub_lbl.text = "REACTION WINDOW" if phase == "combat_priority" else "BATTLE REPORT"
		_banner_lbl.text = "TACTICAL ENGAGEMENT"

		if view.get("combat", {}).is_empty():
			_phase_pill_lbl.text = "OPPONENT"
			_phase_sub_lbl.text = "RESOLVING"
			_banner_lbl.text = "ENEMY ENGAGEMENT"
		_banner_lbl.add_theme_color_override("font_color", ThemePalette.SIGNAL_VOLT)
	elif phase == "game_over":
		pp_sb.bg_color = ThemePalette.SIGNAL_VOLT
		_phase_pill_lbl.text = "COMPLETE"
		_phase_pill_lbl.add_theme_color_override("font_color", ThemePalette.BG_CARBON)
		_phase_sub_lbl.text = "DEBRIEF"
		_banner_lbl.text = "MATCH COMPLETE"
		_banner_lbl.add_theme_color_override("font_color", ThemePalette.SIGNAL_VOLT)
	else:
		pp_sb.bg_color = ThemePalette.SIGNAL_VOLT if my_turn else ThemePalette.SIGNAL_AMBER
		_phase_pill_lbl.text = "YOUR TURN" if my_turn else "OPPONENT"
		if int(view.last_passer) >= 0:
			_phase_sub_lbl.text = "FOE PASSED" if my_turn else "YOU PASSED"
		elif my_turn and not view.get("order_options", {}).get("can_act", true):
			_phase_sub_lbl.text = "NO ORDERS"
		else:
			_phase_sub_lbl.text = "ONE ORDER" if view.order_phase == "operations" else "%d CONTESTED" % contested_cnt
		_banner_lbl.text = str(view.order_phase).to_upper()
		_banner_lbl.add_theme_color_override("font_color", ThemePalette.BONE_WHITE if my_turn else ThemePalette.AMBER_LIGHT)
	_banner_lbl.tooltip_text = _banner_lbl.text
	_phase_sub_lbl.visible = (_phase_sub_lbl.text != "")
	_phase_pill_panel.add_theme_stylebox_override("panel", pp_sb)

	_refresh_pass_button()

	var intel_open := _spy_intel.visible
	var intel_rounds := _spy_intel.refresh(view)
	if intel_open and intel_rounds == 0:
		_inspect_modal.close()
	_hand_dock.refresh(_order_view(), _selected_hand_idx, intel_rounds)

	# Structured Telemetry Feed
	var raw_log: Array = view.get("log", [])
	_log_count_lbl.text = "%02d EVT" % raw_log.size()
	var log_lines: Array[String] = []
	for line in raw_log:
		log_lines.append(_format_telemetry_line(str(line)))
	_log_rtl.text = "\n".join(log_lines)

	# Refresh Inspector if hex selected
	if _board.selected_key != "":
		_refresh_inspector(_board.selected_key)

	_bid_modal.refresh(view)
	_battle_order_modal.refresh(view)
	_combat_modal.refresh(view, _hand_dock.playable_combat_cards, _hand_dock.counter_ready)
	_sync_top_bar_combat_dim(_combat_modal.visible)
	if phase == "game_over":
		_close_dialogs()
		_gameover_modal.show_result(view)
	else:
		_gameover_modal.hide()
	_refresh_tutorial_overlay()


func _close_dialogs() -> void:
	_forfeit_dialog.hide()
	_inspect_modal.close()
	_spy_intel.hide()
	_tutorial_overlay.hide()


func _on_peer_disconnected(reason: String) -> void:
	_auto_pass.hide()
	_close_dialogs()
	_gameover_modal.disconnected(reason)


func _refresh_inspector(tile_key: String) -> void:
	if _inspector.inspected_key != tile_key:
		_sector_scroll.scroll_vertical = 0
	_inspector.refresh(_order_view(), tile_key, _board.supplied_hexes.has(tile_key))


func _enter_silo_mode(tile_key: String) -> void:
	_clear_selection()
	var viewer := int(view["viewer"])
	var player: Dictionary = view["players"][viewer]
	var tiles: Dictionary = view["map"]["tiles"]
	if int(player["resources"].get("juice", 0)) < 1:
		_show_toast("Silo bombardment requires 1 Juice.")
		return
	if MatchEngine.is_tile_smoked(tiles[tile_key]):
		_show_toast("Smoke blocks this silo's targeting.")
		return

	var origin := HexMath.parse_key(tile_key)
	for key in tiles:
		var distance := HexMath.distance(origin, HexMath.parse_key(key))
		if distance >= MatchEngine.ARTILLERY_MIN_RANGE and distance <= MatchEngine.SILO_BOMBARD_RANGE:
			_board.range_highlights[key] = true
	for key in view.get("order_options", {}).get("silos", {}).get(tile_key, {}):
		_board.covert_highlights[key] = true
	if _board.covert_highlights.is_empty():
		_board.clear_highlights()
		_show_toast("No spotted ground targets within silo range.")
		return
	_selected_army_id = tile_key
	_pending_mode = "silo_bombard"
	_board.queue_redraw()
	_show_toast("Select a spotted ground target within %d-%d hexes for a ballistic barrage." % [MatchEngine.ARTILLERY_MIN_RANGE, MatchEngine.SILO_BOMBARD_RANGE])


func _update_clock_display() -> void:
	var viewer := int(view.get("viewer", 0))
	var c_me := float(view["players"][viewer].get("clock_seconds", 0.0))
	var c_op := float(view["players"][1 - viewer].get("clock_seconds", 0.0))
	_clock_lbl.text = "%s // %s" % [_fmt_time(c_me), _fmt_time(c_op)]


func _fmt_time(sec: float) -> String:
	var s := maxi(0, int(sec))
	return "%02d:%02d" % [s / 60, s % 60]


func _clear_selection() -> void:
	_selected_hand_idx = -1
	_selected_army_id = ""
	_pending_mode = ""
	_board.clear_highlights()
	_hide_toast()
	_refresh_tutorial_overlay()


func _queue_combat_action(action: Dictionary, sound := "click") -> void:
	# Local play replaces the hand and stack synchronously. Finish the input
	# callback first, and only send one response per view while awaiting a peer.
	if _combat_input_pending:
		return
	_combat_input_pending = true
	_send_combat_action.call_deferred(action, view, sound)


func _send_combat_action(action: Dictionary, expected_view: Dictionary, sound: String) -> void:
	if not is_inside_tree() or is_queued_for_deletion() or not is_same(view, expected_view):
		return
	if not is_same(NetworkManager.current_view, expected_view):
		_combat_input_pending = false
		return
	NoirAudio.play_sfx("alert" if action.get("choice") == "fate" else sound)
	NetworkManager.send_match_action(action)


func _on_hand_card_clicked(card: Dictionary, idx: int) -> void:
	var viewer := int(view.get("viewer", 0))
	var phase := str(view.get("phase", ""))

	if NetworkManager.is_tutorial_active():
		var tst := NetworkManager.tutorial.get_current_step()
		var tallow: Dictionary = tst.get("allowed", {})
		var rtype := str(tallow.get("type", ""))
		var rcid := str(tallow.get("card_id", ""))
		if (rtype == "DEPLOY_CARD" or rtype == "PLAY_SUPPLY_DROP") and phase == "action":
			if str(card.get("id", "")) != rcid:
				NoirAudio.play_sfx("error")
				_show_toast(str(tst.get("reject_hint", "Click the highlighted card in your hand.")))
				return
		elif rtype == "COMBAT_RESPONSE" and str(tallow.get("choice", "")) == "card" and phase == "combat_priority":
			if str(card.get("id", "")) != rcid:
				NoirAudio.play_sfx("error")
				_show_toast(str(tst.get("reject_hint", "Click the highlighted combat card.")))
				return
		else:
			NoirAudio.play_sfx("error")
			_show_toast(str(tst.get("reject_hint", "Follow the highlighted tutorial move.")))
			return

	var hand: Array = view["players"][viewer]["hand"]
	if idx < 0 or idx >= hand.size() or hand[idx] != card:
		return
	if phase == "combat_priority":
		var combat: Dictionary = view.get("combat", {})
		var prio_side := str(combat.get("awaiting_priority", ""))
		var prio_player := int(combat.get("defender_idx", -1)) if prio_side == "defender" else int(combat.get("attacker_idx", -1))
		if not bool(combat.get("active", false)) or prio_player != viewer:
			_show_toast("OPPONENT HOLDS STACK PRIORITY — WAIT FOR YOUR RESPONSE WINDOW.")
			return
		var my_res: Dictionary = view["players"][viewer].get("resources", {})
		var ct_c := str(card.get("card_type", ""))
		var timing_c := str(card.get("timing", "post_roll" if ct_c == "tactic" else "any_stack"))
		if CombatResolver.is_card_playable_in_combat(card, combat, my_res, prio_side):
			var sound := "alert" if timing_c == "counter" else "deploy"
			_queue_combat_action({"type": "COMBAT_RESPONSE", "choice": "card", "card_index": idx}, sound)
			return
		# Crystal-clear explanation why this card isn't legal at this exact beat
		if ct_c != "tactic" and ct_c != "event":
			_show_toast("[%s] DEPLOYS DURING OPERATIONS — ONLY EVENTS & TACTICS PLAY ON THE COMBAT STACK." % str(card.get("name", "CARD")).to_upper())
		elif timing_c == "action_op":
			_show_toast("[%s] CAN ONLY BE PLAYED DURING OPERATIONS." % str(card.get("name", "CARD")).to_upper())
		elif not MatchEngine.can_afford(my_res, card.get("cost", {})):
			_show_toast("INSUFFICIENT RESOURCES FOR [%s] (REQUIRES %s)." % [str(card.get("name", "CARD")).to_upper(), CardDB.format_cost(card.get("cost", {}))])
		elif timing_c == "counter":
			var any_top := CombatResolver.get_top_counter_target(combat, "")
			if any_top.is_empty():
				_show_toast("[%s] IS A COUNTER CARD — PASS TO LET ENEMY ACT; IT LIGHTS UP IF THEY CAST A CARD!" % str(card.get("name", "CARD")).to_upper())
			else:
				_show_toast("[%s] ONLY COUNTERS AN OPPONENT'S CARD ON TOP OF THE COMBAT STACK!" % str(card.get("name", "CARD")).to_upper())
		elif timing_c in ["pre_combat", "action_or_pre"]:
			_show_toast("[%s] PLAYS IN WINDOW 1 (PRE-COMBAT) BEFORE ENGAGEMENT DICE ROLL." % str(card.get("name", "CARD")).to_upper())
		elif timing_c == "post_roll":
			_show_toast("[%s] UNLOCKS IN WINDOW 2 (AFTER DICE ROLL) TO ALTER HITS OR CANCEL DAMAGE." % str(card.get("name", "CARD")).to_upper())
		else:
			_show_toast("[%s] CANNOT BE PLAYED IN THIS COMBAT WINDOW." % str(card.get("name", "CARD")).to_upper())
		return

	if _auto_pass.passing():
		_show_toast("Turn off Auto Pass to give an order.")
		return
	if view.get("order_phase") == "attacks":
		_show_toast("Select an army or a silo to attack. Cards are available in Operations or combat.")
		return
	if phase != "action" or int(view.get("active_player", -1)) != viewer:
		_show_toast("Wait for your turn or a combat response window.")
		return

	var ct := str(card.get("card_type", ""))
	var timing := str(card.get("timing", ""))
	if not view.get("order_options", {}).get("cards", {}).has(card.get("id", "")):
		if ct == "tactic" or (ct == "event" and timing not in ["action_or_pre", "action_op"] and not MatchEngine.is_smoke_cover_card(card)):
			_show_toast("Hold [%s] for a combat response window." % card.name)
		elif not MatchEngine.can_afford(view.players[viewer].resources, card.get("cost", {})):
			_show_toast("Insufficient resources for [%s]. Requires %s." % [card.name, CardDB.format_cost(card.get("cost", {}))])
		elif ct == "tech" and not MatchEngine.can_attach_tech(view, viewer):
			_show_toast("A second Tech this round needs a Lab or Scientist.")
		elif card.get("facility_kind") == "collector":
			_show_toast("A collector needs an open, supplied resource node.")
		elif ct == "facility" and MatchEngine.is_fob_kind(str(card.get("facility_kind", ""))):
			_show_toast("Build beside a friendly unit at least two hexes from HQ.")
		else:
			_show_toast("No legal target for [%s]." % card.name)
		return
	if _selected_hand_idx == idx:
		if _pending_mode == "supply_drop":
			NoirAudio.play_sfx("deploy")
			_clear_selection()
			NetworkManager.send_match_action({"type": "PLAY_SUPPLY_DROP", "card_index": idx})
			return
		if _pending_mode == "operation":
			NoirAudio.play_sfx("deploy")
			_clear_selection()
			NetworkManager.send_match_action({"type": "PLAY_OPERATION", "card_index": idx})
			return
		_clear_selection()
		_hand_dock.show_selection(_order_view(), _selected_hand_idx)
		return

	_selected_hand_idx = idx
	_selected_army_id = ""
	_board.clear_highlights()

	if ct == "event" and timing == "action_or_pre":
		_pending_mode = "supply_drop"
		var hq_key := str(view["players"][viewer].get("hq_key", ""))
		if hq_key != "":
			_board.deploy_highlights[hq_key] = true
		_show_toast("CLICK CARD AGAIN OR CLICK HQ TO CALL SUPPLY DROP [%s]." % str(card["name"]))
	elif ct == "event" and timing == "action_op":
		_pending_mode = "operation"
		var hq_key_op := str(view["players"][viewer].get("hq_key", ""))
		if hq_key_op != "":
			_board.deploy_highlights[hq_key_op] = true
		_show_toast("CLICK CARD AGAIN OR CLICK HQ TO EXECUTE OPERATION [%s]." % card["name"])
	elif MatchEngine.is_smoke_cover_card(card):
		_pending_mode = "smoke_card"
		for tk_sc in view["map"]["tiles"].keys():
			var ts_c: Dictionary = view["map"]["tiles"][tk_sc]
			if str(ts_c.get("fog", "unexplored")) != "unexplored" and not MatchEngine.is_tile_smoked(ts_c):
				_board.covert_highlights[tk_sc] = true
		_show_toast("CLICK ANY HIGHLIGHTED HEX TO DROP SMOKE COVER (BLOCKS RNG 2+) — OR HOLD FOR COMBAT EXTRACTION.")
	elif ct == "tech":
		_pending_mode = "tech"
		for aid in view["armies"].keys():
			var a: Dictionary = view["armies"][aid]
			if int(a["owner"]) == viewer:
				_board.deploy_highlights[HexMath.key(Vector2i(int(a["x"]), int(a["y"])))] = true
		_show_toast("Select a highlighted army to attach [%s]." % card["name"])
	else:
		_pending_mode = "deploy"
		_highlight_deploy_hexes(card)
		_show_toast("Select a highlighted hex to deploy [%s]." % card["name"])

	_board.queue_redraw()
	_hand_dock.show_selection(_order_view(), _selected_hand_idx)
	_refresh_tutorial_overlay()


func _highlight_deploy_hexes(card: Dictionary) -> void:
	var viewer := int(view["viewer"])
	var ct := str(card.get("card_type", ""))
	var supplied := _board.supplied_hexes
	var tiles: Dictionary = view["map"]["tiles"]

	if ct == "facility":
		var kind := str(card.get("facility_kind", ""))
		for k in tiles:
			var tile: Dictionary = tiles[k]
			if not tile.get("enclave", {}).is_empty() or _find_view_army_at(k, 1 - viewer) != "":
				continue
			if MatchEngine.is_fob_kind(kind):
				if MatchEngine.is_valid_fob_hex_in_state(view, viewer, k):
					_board.deploy_highlights[k] = true
			elif supplied.has(k) and tile.get("facility", {}).is_empty():
				if kind != "collector" or not tile.get("resource", {}).is_empty():
					_board.deploy_highlights[k] = true
	else:
		var bases := MatchEngine.base_spawn_hexes(view, viewer, supplied)
		var drops := MatchEngine.orbital_drop_targets(view, viewer, card)
		var modes := MatchEngine.troop_deployment_modes(view, viewer, card, supplied, bases, drops)
		for k in modes:
			if modes[k] == "embark":
				_board.embark_highlights[k] = true
			else:
				_board.deploy_highlights[k] = true
	if NetworkManager.is_tutorial_active():
		var tst_d := NetworkManager.tutorial.get_current_step()
		var req_tk := str(tst_d.get("allowed", {}).get("target_key", ""))
		if req_tk != "" and _board.deploy_highlights.has(req_tk):
			_board.deploy_highlights.clear()
			_board.embark_highlights.clear()
			_board.deploy_highlights[req_tk] = true
	_refresh_tutorial_overlay()


func _on_hex_clicked(tile_key: String, button_index: int) -> void:
	if view.is_empty():
		return
	var viewer := int(view["viewer"])
	var my_turn: bool = view["phase"] == "action" and int(view["active_player"]) == viewer and not _auto_pass.passing()

	if button_index == MOUSE_BUTTON_RIGHT:
		_clear_selection()
		_hand_dock.show_selection(_order_view(), _selected_hand_idx)
		return

	if NetworkManager.is_tutorial_active() and my_turn:
		var tst_h := NetworkManager.tutorial.get_current_step()
		var hall: Dictionary = tst_h.get("allowed", {})
		var htype := str(hall.get("type", ""))
		if htype == "DEPLOY_CARD":
			var req_tk := str(hall.get("target_key", ""))
			if _pending_mode != "deploy" or tile_key != req_tk:
				_refresh_inspector(tile_key)
				NoirAudio.play_sfx("error")
				_show_toast(str(tst_h.get("reject_hint", "Select the highlighted card, then click the highlighted hex.")))
				return
		elif htype == "PLAY_SUPPLY_DROP":
			var hq_sd := str(view["players"][viewer].get("hq_key", ""))
			if _pending_mode != "supply_drop" or tile_key != hq_sd:
				_refresh_inspector(tile_key)
				NoirAudio.play_sfx("error")
				_show_toast(str(tst_h.get("reject_hint", "Click the highlighted Supply Drop twice or click your HQ.")))
				return
		elif htype == "BRIBE_ENCLAVE":
			var req_bk := str(hall.get("target_key", ""))
			if tile_key != req_bk:
				_refresh_inspector(tile_key)
				NoirAudio.play_sfx("error")
				_show_toast(str(tst_h.get("reject_hint", "Click the highlighted Enclave hex, then click [BRIBE ENCLAVE].")))
				return
		elif htype in ["MOVE_ARMY", "STAGE_ATTACK"]:
			var req_fk := str(hall.get("from_key", ""))
			var req_tk2 := str(hall.get("target_key", ""))
			if _pending_mode == "move" and tile_key == req_tk2:
				pass # Legal tutorial move target!
			elif tile_key == req_fk:
				pass # Legal tutorial army selection!
			else:
				_refresh_inspector(tile_key)
				NoirAudio.play_sfx("error")
				_show_toast(str(tst_h.get("reject_hint", "Click the highlighted hex to continue training.")))
				return
		else:
			_refresh_inspector(tile_key)
			NoirAudio.play_sfx("error")
			_show_toast(str(tst_h.get("reject_hint", "Follow the highlighted tutorial move.")))
			return

	# Execute Pending Mode
	if my_turn and _pending_mode == "supply_drop" and _board.deploy_highlights.has(tile_key):
		NoirAudio.play_sfx("deploy")
		var cidx_sd := _selected_hand_idx
		_clear_selection()
		NetworkManager.send_match_action({"type": "PLAY_SUPPLY_DROP", "card_index": cidx_sd})
		return

	if my_turn and _pending_mode == "operation" and _board.deploy_highlights.has(tile_key):
		NoirAudio.play_sfx("deploy")
		var cidx_op := _selected_hand_idx
		_clear_selection()
		NetworkManager.send_match_action({"type": "PLAY_OPERATION", "card_index": cidx_op})
		return

	if my_turn and _pending_mode == "silo_bombard" and _board.covert_highlights.has(tile_key):
		NoirAudio.play_sfx("combat")
		var fk_silo := _selected_army_id
		_clear_selection()
		NetworkManager.send_match_action({"type": "SILO_BOMBARD", "from_key": fk_silo, "target_key": tile_key})
		return

	if my_turn and _pending_mode == "deploy" and (_board.deploy_highlights.has(tile_key) or _board.embark_highlights.has(tile_key)):
		NoirAudio.play_sfx("deploy")
		var cidx := _selected_hand_idx
		_clear_selection()
		NetworkManager.send_match_action({"type": "DEPLOY_CARD", "card_index": cidx, "target_key": tile_key})
		return

	if my_turn and _pending_mode == "unload" and _board.unload_highlights.has(tile_key):
		NoirAudio.play_sfx("deploy")
		var carrier_id := _selected_army_id
		var cg_idx := _selected_cargo_idx
		_clear_selection()
		NetworkManager.send_match_action({"type": "UNLOAD_CARGO", "army_id": carrier_id, "cargo_index": cg_idx, "target_key": tile_key})
		return

	if my_turn and _pending_mode == "tech" and _board.deploy_highlights.has(tile_key):
		var target_aid := _find_view_army_at(tile_key, viewer)
		if target_aid != "":
			NoirAudio.play_sfx("deploy")
			var cidx2 := _selected_hand_idx
			_clear_selection()
			NetworkManager.send_match_action({"type": "ATTACH_TECH", "card_index": cidx2, "army_id": target_aid})
			return

	if my_turn and _pending_mode in ["spy", "sabotage", "assassinate"] and _board.covert_highlights.has(tile_key):
		NoirAudio.play_sfx("alert")
		var op := _pending_mode
		var aid := _selected_army_id
		_clear_selection()
		NetworkManager.send_match_action({"type": "COVERT_OP", "army_id": aid, "op": op, "target_key": tile_key})
		return

	if my_turn and _pending_mode == "defoliate" and _board.covert_highlights.has(tile_key):
		NoirAudio.play_sfx("combat")
		var aid := _selected_army_id
		_clear_selection()
		NetworkManager.send_match_action({"type": "DEFOLIATE_HEX", "army_id": aid, "target_key": tile_key})
		return

	if my_turn and _pending_mode == "smoke" and _board.covert_highlights.has(tile_key):
		NoirAudio.play_sfx("deploy")
		var aid_sm := _selected_army_id
		_clear_selection()
		NetworkManager.send_match_action({"type": "SMOKE_HEX", "army_id": aid_sm, "target_key": tile_key})
		return

	if my_turn and _pending_mode == "smoke_card" and _board.covert_highlights.has(tile_key):
		NoirAudio.play_sfx("deploy")
		var cidx_sm := _selected_hand_idx
		_clear_selection()
		NetworkManager.send_match_action({"type": "SMOKE_HEX", "card_index": cidx_sm, "target_key": tile_key})
		return

	if my_turn and _pending_mode == "move" and (_board.move_highlights.has(tile_key) or _board.embark_highlights.has(tile_key) or _board.attack_highlights.has(tile_key)):
		var is_atk_click := _board.attack_highlights.has(tile_key)
		NoirAudio.play_sfx("combat" if is_atk_click else "move")
		var aid := _selected_army_id
		_clear_selection()
		var act_type := "STAGE_ATTACK" if is_atk_click else "MOVE_ARMY"
		NetworkManager.send_match_action({"type": act_type, "army_id": aid, "target_key": tile_key})
		return

	if my_turn and view.get("order_phase") == "attacks" and _pending_mode == "move" and _selected_army_id != "" and view["armies"].has(_selected_army_id):
		var sel_a: Dictionary = view["armies"][_selected_army_id]
		var ea_blk_id := _find_view_army_at(tile_key, 1 - viewer)
		var tb_blk: Dictionary = view["map"]["tiles"][tile_key]
		var has_hostile_blk: bool = ea_blk_id != "" or (not tb_blk.get("facility", {}).is_empty() and int(tb_blk["facility"].get("owner", -1)) == (1 - viewer)) or (not tb_blk.get("enclave", {}).is_empty())
		var dist_blk := HexMath.distance(Vector2i(int(sel_a["x"]), int(sel_a["y"])), HexMath.parse_key(tile_key))
		if has_hostile_blk and dist_blk > 0 and dist_blk <= MatchEngine.get_army_attack_range(sel_a):
			var abk_blk := MatchEngine.build_visible_armies_by_key(view["armies"])
			var tgt_blk: Dictionary = view["armies"][ea_blk_id] if ea_blk_id != "" else {}
			var los_blk := MatchEngine.check_attack_los(view["map"]["tiles"], abk_blk, sel_a, tile_key, tgt_blk)
			if not bool(los_blk["ok"]):
				NoirAudio.play_sfx("error")
				_show_toast(str(los_blk["reason"]).to_upper())
				return

	_clear_selection()
	_hand_dock.show_selection(_order_view(), _selected_hand_idx)
	_refresh_inspector(tile_key)

	var my_aid := _find_view_army_at(tile_key, viewer)
	if my_aid == "" and NetworkManager.is_tutorial_active():
		_refresh_tutorial_overlay()
	if my_turn and my_aid != "":
		var my_army: Dictionary = view["armies"][my_aid]
		if str(my_army.get("committed_to", "")) != "":
			_show_toast("Unit committed to [%s]. The battle resolves after Attacks." % my_army["committed_to"])
		else:
			_selected_army_id = my_aid
			_pending_mode = "move"
			_highlight_army_moves(my_aid)
			if _board.move_highlights.is_empty() and _board.embark_highlights.is_empty() and _board.attack_highlights.is_empty():
				if view.get("order_phase") == "attacks":
					_show_toast("No eligible attack from this sector.")
				else:
					_show_toast("No move available. Check unit orders or wait for Attacks.")
			if NetworkManager.is_tutorial_active():
				var tst_m := NetworkManager.tutorial.get_current_step()
				var req_mt := str(tst_m.get("allowed", {}).get("target_key", ""))
				if req_mt != "":
					var was_att := _board.attack_highlights.has(req_mt)
					_board.move_highlights.clear()
					_board.embark_highlights.clear()
					_board.attack_highlights.clear()
					if was_att:
						_board.attack_highlights[req_mt] = true
					else:
						_board.move_highlights[req_mt] = true
					_board.queue_redraw()
			_refresh_tutorial_overlay()


func _highlight_army_moves(army_id: String) -> void:
	if not view["armies"].has(army_id):
		return
	var viewer := int(view["viewer"])
	var enemy := 1 - viewer
	var army: Dictionary = view["armies"][army_id]
	var start := Vector2i(int(army["x"]), int(army["y"]))
	var width := int(view["map"]["width"])
	var height := int(view["map"]["height"])
	var tiles: Dictionary = view["map"]["tiles"]

	if view.get("order_phase") == "attacks":
		# Draw the weapon's reach separately from the host's legal, spotted targets.
		if not army.get("smoked_this_round", false) and not army.get("cloaked_this_round", false) and army.get("committed_to", "") == "":
			var max_rng := MatchEngine.get_army_attack_range(army)
			if max_rng >= 2:
				var indirect_only := MatchEngine.get_army_direct_range(army) == 0 and MatchEngine.get_army_indirect_range(army) > 0
				for pos in HexMath.hexes_in_radius(start, max_rng, width, height):
					if not indirect_only or HexMath.distance(start, pos) >= MatchEngine.ARTILLERY_MIN_RANGE:
						_board.range_highlights[HexMath.key(pos)] = true
			var flying := MatchEngine.is_flying_army(army)
			for key in view.get("order_options", {}).get("attacks", {}).get(army_id, {}):
				var target: Dictionary = tiles[key]
				var defender: Dictionary = view.armies.get(_find_view_army_at(key, enemy), {})
				var distance := HexMath.distance(start, HexMath.parse_key(key))
				var outranged := MatchEngine.defender_is_outranged(defender, target.facility, target.enclave, distance, flying)
				_board.attack_highlights[key] = {"distance": distance, "outranged": outranged}
		_board.queue_redraw()
		return

	if view.get("order_phase") != "operations" or army.get("moved_this_round", false) or army.get("unloaded_this_round", false) or army.get("committed_to", "") != "":
		_board.queue_redraw()
		return

	var min_move := 99
	var is_deep_scout := true
	var has_spearhead := false
	for u in army["units"]:
		min_move = mini(min_move, int(u.get("move", 1)))
		var uabs: Array = u.get("abilities", [])
		var usub := str(u.get("subtype", ""))
		if usub != "recon" and usub != "spy" and int(u.get("stealth", 0)) < 3:
			is_deep_scout = false
		if uabs.has("siege") or uabs.has("breakthrough") or uabs.has("mobile_spawn"):
			has_spearhead = true
	if not army["hero"].is_empty():
		if army["units"].is_empty():
			min_move = mini(min_move, int(army["hero"].get("move", 2)))
		var habs: Array = army["hero"].get("abilities", [])
		var hsub := str(army["hero"].get("subtype", ""))
		if hsub != "recon" and hsub != "spy" and int(army["hero"].get("stealth", 0)) < 3:
			is_deep_scout = false
		if habs.has("siege") or habs.has("breakthrough") or habs.has("mobile_spawn"):
			has_spearhead = true
	if min_move == 99 or min_move <= 0:
		_board.queue_redraw()
		return
	if min_move >= 3:
		has_spearhead = true

	var squall_g: bool = str(view.get("weather", "")) == "monsoon_squall"
	var all_air: bool = (not squall_g) and MatchEngine.is_flying_army(army)
	var enemy_by_k: Dictionary = {}
	var no_pass: Dictionary = {}
	var no_stop: Dictionary = {}

	for a in view["armies"].values():
		var ak := HexMath.key(Vector2i(int(a["x"]), int(a["y"])))
		if int(a["owner"]) == enemy:
			enemy_by_k[ak] = a
			no_stop[ak] = true
		elif str(a["id"]) != army_id:
			var mover_solo_h: bool = army.get("units", []).is_empty() and not army.get("hero", {}).is_empty()
			var dest_solo_h: bool = a.get("units", []).is_empty() and not a.get("hero", {}).is_empty()
			var can_pair: bool = (mover_solo_h and a.get("hero", {}).is_empty()) or (dest_solo_h and army.get("hero", {}).is_empty() and army.get("units", []).size() == 1)
			var can_embark: bool = MatchEngine.can_army_embark_into(army, a)
			if not can_pair and not can_embark:
				no_stop[ak] = true

	for k in tiles.keys():
		var t2: Dictionary = tiles[k]
		var has_enc2: bool = not t2.get("enclave", {}).is_empty()
		var has_ef2: bool = not t2.get("facility", {}).is_empty() and int(t2["facility"].get("owner", -1)) == enemy
		var has_ea2: bool = enemy_by_k.has(k)
		if has_ea2 or has_ef2 or has_enc2:
			no_stop[k] = true
			if all_air:
				if MatchEngine.hex_blocks_air_overflight(t2, enemy_by_k.get(k, {})):
					no_pass[k] = true
			else:
				no_pass[k] = true

	var reach := HexMath.compute_reachable(start, min_move, all_air, tiles, width, height, {}, no_pass, false, no_stop)
	var supplied := _board.supplied_hexes
	var max_expedition := 3 if has_spearhead else 1
	for k in reach.keys():
		var in_sup := all_air or is_deep_scout or supplied.has(k)
		if not in_sup:
			for sk in supplied.keys():
				if HexMath.distance(HexMath.parse_key(k), HexMath.parse_key(sk)) <= max_expedition:
					in_sup = true
					break
		if not in_sup:
			continue
		var faid := _find_view_army_at(k, viewer)
		if faid != "" and faid != army_id and MatchEngine.can_army_embark_into(army, view["armies"][faid]):
			_board.embark_highlights[k] = true
		else:
			_board.move_highlights[k] = true
	_board.queue_redraw()


func _enter_unload_mode(army_id: String, army: Dictionary, cargo_idx: int) -> void:
	_clear_selection()
	_selected_army_id = army_id
	_selected_cargo_idx = cargo_idx
	_pending_mode = "unload"
	var viewer := int(view["viewer"])
	var enemy := 1 - viewer
	var cpos := Vector2i(int(army["x"]), int(army["y"]))
	var tiles: Dictionary = view["map"]["tiles"]
	for nb in HexMath.neighbors(cpos, int(view["map"]["width"]), int(view["map"]["height"])):
		var nk := HexMath.key(nb)
		var t: Dictionary = tiles[nk]
		if _find_view_army_at(nk, viewer) != "" or _find_view_army_at(nk, enemy) != "":
			continue
		if not t.get("enclave", {}).is_empty():
			continue
		if not t.get("facility", {}).is_empty() and int(t["facility"].get("owner", -1)) == enemy:
			continue
		_board.unload_highlights[nk] = true
	if _board.unload_highlights.is_empty():
		_show_toast("NO FREE ADJACENT HEX TO UNLOAD TROOPS.")
		_clear_selection()
	else:
		_show_toast("CLICK ANY [▲ DROP] HEX TO UNLOAD TROOPS (READY TO ATTACK!).")
	_board.queue_redraw()


func _enter_targeted_op(army_id: String, army: Dictionary, op_id: String) -> void:
	_clear_selection()
	var enemy := 1 - int(view.viewer)
	var origin := Vector2i(int(army["x"]), int(army["y"]))
	for pos in HexMath.hexes_in_radius(origin, 2, int(view.map.width), int(view.map.height)):
		var key := HexMath.key(pos)
		var tile: Dictionary = view.map.tiles[key]
		var facility: Dictionary = tile.facility
		# Only the viewer's known targets may be marked. Explored HQs remain valid for a wiretap.
		if op_id == "assassinate":
			var target := _find_view_army_at(key, enemy)
			if target.is_empty() or view.armies[target].hero.is_empty():
				continue
		elif op_id == "spy" or op_id == "sabotage":
			if int(facility.get("owner", -1)) != enemy:
				continue
			if op_id == "sabotage" and facility.get("card_type") == "hq":
				continue
		_board.covert_highlights[key] = true
	if _board.covert_highlights.is_empty():
		_show_toast("No known target within two hexes for %s." % op_id.to_upper())
		return
	_selected_army_id = army_id
	_pending_mode = op_id
	_board.queue_redraw()
	_show_toast("Select a highlighted hex for %s." % op_id.to_upper())


func _enter_smoke_mode(army_id: String, army: Dictionary) -> void:
	_selected_army_id = army_id
	_pending_mode = "smoke"
	_board.clear_highlights()
	var origin := Vector2i(int(army["x"]), int(army["y"]))
	var sm_rng := MatchEngine.get_army_attack_range(army)
	var tiles: Dictionary = view["map"]["tiles"]
	_board.range_highlights[HexMath.key(origin)] = true
	for p in HexMath.hexes_in_radius(origin, sm_rng, int(view["map"]["width"]), int(view["map"]["height"])):
		var pk := HexMath.key(p)
		_board.range_highlights[pk] = true
		if p != origin and not MatchEngine.is_tile_smoked(tiles[pk]):
			_board.covert_highlights[pk] = true
	_board.queue_redraw()
	_show_toast("Select any highlighted hex within range %d to fire a Smoke Shell (blocks Range 2+ fire)." % sm_rng)


func _on_board_event_visualized(ev: Dictionary) -> void:
	if _ai_banner_panel == null or view.is_empty():
		return
	if NetworkManager.is_tutorial_active() and _auto_pass.visible:
		return
	var viewer: int = int(view.get("viewer", 0))
	var actor: int = int(ev.get("actor", -1))
	var etype: String = str(ev.get("type", ""))
	if actor == viewer and etype != "stage_assault":
		return
	var ab_sb: StyleBoxFlat = _ai_banner_panel.get_theme_stylebox("panel").duplicate()
	if etype == "fog_activity":
		ab_sb.border_color = ThemePalette.SIGNAL_CYAN * Color(1, 1, 1, 0.55)
		_ai_banner_lbl.add_theme_color_override("font_color", ThemePalette.SIGNAL_CYAN)
	elif etype == "stage_assault":
		ab_sb.border_color = ThemePalette.SIGNAL_RED
		_ai_banner_lbl.add_theme_color_override("font_color", Color("#FF9E96"))
	else:
		ab_sb.border_color = ThemePalette.SIGNAL_AMBER
		_ai_banner_lbl.add_theme_color_override("font_color", ThemePalette.AMBER_LIGHT)
	_ai_banner_panel.add_theme_stylebox_override("panel", ab_sb)
	_ai_banner_lbl.text = str(ev.get("label", "OPPONENT ACTIVITY")).to_upper()
	_ai_banner_panel.visible = true
	_ai_banner_timer = 2.8 if etype != "fog_activity" else 1.2


func _sync_top_bar_combat_dim(combat_open: bool) -> void:
	var mod := Color(0.36, 0.40, 0.44, 1.0) if combat_open else Color.WHITE
	for n in _top_bar_dim_nodes:
		if n != null:
			n.modulate = mod


func _refresh_tutorial_overlay() -> void:
	if _tutorial_overlay == null:
		return
	if not NetworkManager.is_tutorial_active() or view.is_empty() or view["phase"] == "game_over":
		_tutorial_overlay.visible = false
		if _board != null:
			_board.set_tutorial_guide("", "", "", "")
		return

	var viewer := int(view.get("viewer", 0))
	var phase := str(view.get("phase", ""))
	var hand: Array = view["players"][viewer].get("hand", [])
	var sel_cid := ""
	if _selected_hand_idx >= 0 and _selected_hand_idx < hand.size():
		sel_cid = str(hand[_selected_hand_idx].get("id", ""))
	var sel_army_key := ""
	if _selected_army_id != "" and view.get("armies", {}).has(_selected_army_id):
		var a: Dictionary = view["armies"][_selected_army_id]
		sel_army_key = HexMath.key(Vector2i(int(a["x"]), int(a["y"])))

	var dir := NetworkManager.tutorial.compute_ui_directive(view, sel_cid, sel_army_key, _bid_modal.values, _inspector.inspected_key)
	if dir.is_empty():
		_tutorial_overlay.visible = false
		_board.set_tutorial_guide("", "", "", "")
		return

	var kind := str(dir.get("highlight_kind", ""))
	var target_ctrl: Control = null
	var active_hex := ""
	var arrow_from := ""
	var arrow_to := ""
	var beacon_txt := ""

	match kind:

		"bid_plus", "bid_reset", "bid_submit":
			target_ctrl = _bid_modal.tutorial_target(kind, str(dir.get("res_key", "manpower")))
		"hand_card", "supply_confirm":
			target_ctrl = _hand_dock.find_card(str(dir.get("card_id", "")))
			if kind == "supply_confirm":
				active_hex = str(dir.get("target_hex", ""))
				beacon_txt = "OR CLICK HQ"
		"draw_btn":
			target_ctrl = _hand_dock.draw_button
		"hex_bribe":
			active_hex = str(dir.get("target_hex", ""))
			beacon_txt = "CLICK ENCLAVE"
		"bribe_btn":
			active_hex = str(dir.get("target_hex", ""))
			beacon_txt = "ENCLAVE"
			target_ctrl = _inspector.bribe_button
		"hex_target":
			active_hex = str(dir.get("target_hex", ""))
			beacon_txt = "DEPLOY HERE"
		"hex_source":
			active_hex = str(dir.get("from_hex", ""))
			arrow_from = active_hex
			arrow_to = str(dir.get("target_hex", ""))
			beacon_txt = "CLICK ARMY"
		"hex_move":
			active_hex = str(dir.get("target_hex", ""))
			arrow_from = str(dir.get("from_hex", ""))
			arrow_to = active_hex
			beacon_txt = "ASSAULT!" if _board.attack_highlights.has(active_hex) else "MARCH HERE"
		"pass_order":
			target_ctrl = _pass_button
		"auto_pass_all", "auto_pass_empty":
			# The pointer sits just below the toggles, over the event banner.
			_ai_banner_panel.hide()
			target_ctrl = _auto_pass.all_button if kind == "auto_pass_all" else _auto_pass.empty_button
			if _auto_pass.passing():
				var key := "A" if kind == "auto_pass_all" else "N"
				dir["action_badge"] = "PASS QUEUED · PRESS [%s] AGAIN TO CANCEL" % key

		"combat_fate", "combat_cta":
			target_ctrl = _combat_modal.tutorial_target(kind)

	if DisplayServer.is_touchscreen_available():
		beacon_txt = beacon_txt.replace("CLICK ", "TAP ")
	_board.set_tutorial_guide(active_hex, arrow_from, arrow_to, beacon_txt)
	var board_target := Vector2.INF
	if active_hex != "" and target_ctrl == null:
		board_target = _board.global_position + _board._hex_center(active_hex)
	_tutorial_overlay.apply_directive(dir, target_ctrl, phase, board_target)


func _inspect_combat_entity(ent: Dictionary) -> void:
	if _inspect_modal == null or ent.is_empty():
		return
	var cid := str(ent.get("id", ent.get("card_id", "")))
	var full_c := CardDB.get_card(cid) if cid != "" else {}
	var card_to_show := full_c if not full_c.is_empty() else ent.duplicate(true)
	if str(card_to_show.get("id", "")) == "" and cid != "":
		card_to_show["id"] = cid
	_inspect_modal.show_card(card_to_show, bool(ent.get("is_foil", false)), false)


func _find_view_army_at(tile_key: String, owner_idx: int) -> String:
	for aid in view.get("armies", {}).keys():
		var a: Dictionary = view["armies"][aid]
		if int(a["owner"]) == owner_idx and HexMath.key(Vector2i(int(a["x"]), int(a["y"]))) == tile_key:
			return aid
	return ""


func _hide_toast() -> void:
	_toast_timer = 0.0
	if _toast_panel != null:
		_toast_panel.hide()


func _show_toast(msg: String) -> void:
	var message := msg.to_upper()
	if DisplayServer.is_touchscreen_available():
		message = message.replace("CLICK ", "TAP ")
	var font := _toast_lbl.get_theme_font("font")
	var font_size := _toast_lbl.get_theme_font_size("font_size")
	var width := font.get_string_size(message, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	_toast_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_toast_lbl.custom_minimum_size.x = minf(475.0, width + 2.0)
	# Wrapping uses the label's current width. Before the first layout pass
	# that would be zero, leaving the panel as tall as one line per letter.
	_toast_lbl.size.x = _toast_lbl.custom_minimum_size.x
	_toast_lbl.text = message
	_toast_panel.show()
	_toast_panel.reset_size()
	var modal_open := (_combat_modal != null and _combat_modal.visible) or (_bid_modal != null and _bid_modal.visible) or (_battle_order_modal != null and _battle_order_modal.visible)
	if modal_open and _toast_panel.get_parent() is Control:
		var par_h: float = (_toast_panel.get_parent() as Control).size.y
		_toast_panel.position = Vector2(56, maxf(12.0, par_h - _toast_panel.size.y - 8.0))
	else:
		_toast_panel.position = Vector2(14, 12)
	_toast_timer = 4.0


func _format_telemetry_line(raw: String) -> String:
	var rnd_tag: String = ""
	var body: String = raw
	if raw.begins_with("[R") and raw.find("]") > 0:
		var br: int = raw.find("]")
		rnd_tag = raw.substr(1, br - 1)
		body = raw.substr(br + 1).strip_edges()

	var upper: String = body.to_upper()
	var dot_col: String = "#6E808C"
	var body_col: String = "#C9D1D7"
	if "COMBAT" in upper or "CRITICAL" in upper or "ASSASSIN" in upper or "SABOTAGE" in upper or "DESTROY" in upper:
		dot_col = "#FF3B30"
		body_col = "#FFD7D4"
	elif "EXTRACTION" in upper or "VICTORY" in upper or "GROVE" in upper or " VP" in upper:
		dot_col = "#C8FF2E"
		body_col = "#F3EFE8"
	elif "INITIATIVE" in upper or "ROUND " in upper:
		dot_col = "#00E5FF"
		body_col = "#E2EAEE"
	elif "DEPLOY" in upper or "CONSTRUCT" in upper or "DRAW" in upper or "TACTIC" in upper:
		dot_col = "#F2A93B"
		body_col = "#D6DDE2"

	var prefix := ("[color=#6E808C]%s[/color] " % rnd_tag.replace("[", "[lb]")) if rnd_tag != "" else ""
	return "%s[color=%s]■[/color] [color=%s]%s[/color]" % [prefix, dot_col, body_col, body.replace("[", "[lb]")]
