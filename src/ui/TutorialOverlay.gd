class_name TutorialOverlay
extends Control

## Pure SL24 Non-Blocking Tutorial Briefing Card + Pulsing Target Spotlight Overlay.
## Wraps any live UI control (hand card, bid spinner, End Phase, Combat Fate/Counter/CTA)
## with a high-contrast Signal Orange pulse frame & directional pointer while passing all clicks through!

signal restart_requested()
signal exit_requested()

var _card_panel: PanelContainer
var _step_pill_lbl: Label
var _tag_lbl: Label
var _headline_lbl: Label
var _body_lbl: Label
var _action_pill: PanelContainer
var _action_lbl: Label
var _spotlight_layer: Control

var _target_ctrl: Control = null
var _target_label: String = ""
var _pulse: float = 0.0
var _directive: Dictionary = {}


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	z_index = 95
	visible = false
	_build_ui()


func _build_ui() -> void:
	# 1. Compact Pure SL24 Tactical Briefing Card (dynamically docked to zero-overlap zone!)
	_card_panel = PanelContainer.new()
	_card_panel.custom_minimum_size = Vector2(468, 120)
	_card_panel.size = Vector2(468, 126)
	_card_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	var psb := StyleBoxFlat.new()
	psb.bg_color = Color(0.038, 0.040, 0.046, 0.97)
	psb.border_color = ThemePalette.SIGNAL_ORANGE
	psb.set_border_width_all(1)
	psb.border_width_top = 3
	psb.border_width_left = 4
	psb.content_margin_left = 12
	psb.content_margin_right = 10
	psb.content_margin_top = 8
	psb.content_margin_bottom = 8
	_card_panel.add_theme_stylebox_override("panel", psb)
	add_child(_card_panel)

	# 2. Full-screen pass-through spotlight drawing layer (added AFTER card so pulse frames always render on top!)
	_spotlight_layer = Control.new()
	_spotlight_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_spotlight_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_spotlight_layer.draw.connect(_draw_spotlight)
	add_child(_spotlight_layer)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 5)
	_card_panel.add_child(vb)

	# Row 1: Step Badge + Tag + Restart/Exit micro-buttons
	var top_hb := HBoxContainer.new()
	top_hb.add_theme_constant_override("separation", 7)
	top_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_child(top_hb)

	var step_p := PanelContainer.new()
	var spsb := StyleBoxFlat.new()
	spsb.bg_color = ThemePalette.SIGNAL_ORANGE
	spsb.content_margin_left = 6
	spsb.content_margin_right = 6
	spsb.content_margin_top = 1
	spsb.content_margin_bottom = 1
	step_p.add_theme_stylebox_override("panel", spsb)
	top_hb.add_child(step_p)

	_step_pill_lbl = Label.new()
	_step_pill_lbl.text = "BOOTCAMP 01/14"
	ThemePalette.style_mono_label(_step_pill_lbl, 8, ThemePalette.BG_CARBON, true)
	step_p.add_child(_step_pill_lbl)

	_tag_lbl = Label.new()
	_tag_lbl.text = "01 // INITIATIVE BID"
	_tag_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tag_lbl.clip_text = true
	_tag_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	ThemePalette.style_mono_label(_tag_lbl, 8, ThemePalette.TEXT_MUTED, true)
	top_hb.add_child(_tag_lbl)

	var rst_b := Button.new()
	rst_b.text = "RESTART"
	rst_b.custom_minimum_size = Vector2(56, 20)
	ThemePalette.apply_button_theme(rst_b, ThemePalette.INDUSTRIAL_WHITE)
	rst_b.add_theme_font_size_override("font_size", 9)
	rst_b.pressed.connect(func():
		NoirAudio.play_sfx("click")
		restart_requested.emit()
	)
	top_hb.add_child(rst_b)

	var exit_b := Button.new()
	exit_b.text = "EXIT"
	exit_b.custom_minimum_size = Vector2(42, 20)
	ThemePalette.apply_button_theme(exit_b, ThemePalette.SIGNAL_ORANGE)
	exit_b.add_theme_font_size_override("font_size", 9)
	exit_b.pressed.connect(func():
		NoirAudio.play_sfx("click")
		exit_requested.emit()
	)
	top_hb.add_child(exit_b)

	# Row 2: Monumental Headline
	_headline_lbl = Label.new()
	_headline_lbl.text = "BID 1 MANPOWER TO WIN FIRST TURN"
	_headline_lbl.clip_text = true
	_headline_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	ThemePalette.style_header_label(_headline_lbl, 16, ThemePalette.INDUSTRIAL_WHITE)
	vb.add_child(_headline_lbl)

	# Row 3: Concise Plain-English Instruction (fixed wrap width prevents pre-layout vertical stretch!)
	_body_lbl = Label.new()
	_body_lbl.text = ""
	_body_lbl.custom_minimum_size = Vector2(442, 34)
	_body_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ThemePalette.style_grotesk_label(_body_lbl, 11, Color("#C4C7CA"))
	vb.add_child(_body_lbl)

	# Row 4: Live Action Pointer Pill
	_action_pill = PanelContainer.new()
	var apsb := StyleBoxFlat.new()
	apsb.bg_color = Color(0.052, 0.078, 0.028, 0.96)
	apsb.border_color = ThemePalette.SIGNAL_ORANGE
	apsb.set_border_width_all(1)
	apsb.border_width_left = 3
	apsb.content_margin_left = 8
	apsb.content_margin_right = 8
	apsb.content_margin_top = 3
	apsb.content_margin_bottom = 3
	_action_pill.add_theme_stylebox_override("panel", apsb)
	vb.add_child(_action_pill)

	_action_lbl = Label.new()
	_action_lbl.text = "▶ FOLLOW HIGHLIGHTED TARGET"
	_action_lbl.clip_text = true
	_action_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	ThemePalette.style_mono_label(_action_lbl, 9, ThemePalette.SIGNAL_ORANGE, true)
	_action_pill.add_child(_action_lbl)


func apply_directive(directive: Dictionary, target_ctrl: Control, phase: String) -> void:
	_directive = directive
	if directive.is_empty():
		visible = false
		_target_ctrl = null
		return
	visible = true
	_target_ctrl = target_ctrl

	var snum := int(directive.get("step_num", 1))
	var stot := int(directive.get("step_total", 14))
	var pref := str(directive.get("pill_prefix", "BOOTCAMP"))
	_step_pill_lbl.text = "%s %02d/%02d" % [pref, snum, stot]
	_tag_lbl.text = str(directive.get("tag", ""))
	_headline_lbl.text = str(directive.get("headline", "")).to_upper()
	_body_lbl.text = str(directive.get("body", ""))

	var act_txt := str(directive.get("action_badge", ""))
	if bool(directive.get("waiting_enemy", false)):
		_action_pill.visible = true
		_action_lbl.text = "◆ OPPONENT EXECUTING FIXED MOVE..."
		_action_lbl.add_theme_color_override("font_color", ThemePalette.INDUSTRIAL_WHITE)
		_target_label = ""
	elif act_txt != "":
		_action_pill.visible = true
		_action_lbl.text = "▶ " + act_txt
		_action_lbl.add_theme_color_override("font_color", ThemePalette.SIGNAL_ORANGE)
		_target_label = act_txt
	else:
		_action_pill.visible = false
		_target_label = ""

	_position_briefing_card(phase)
	_spotlight_layer.queue_redraw()


func _position_briefing_card(phase: String) -> void:
	var vp := size
	if vp.x < 100.0:
		vp = Vector2(1280.0, 720.0)
	var cw := 468.0
	_card_panel.custom_minimum_size = Vector2(cw, 118.0)
	var ch := clampf(_card_panel.get_combined_minimum_size().y, 118.0, 166.0)
	_card_panel.size = Vector2(cw, ch)

	if phase == "initiative_bid":
		# Dock cleanly in the bottom hand dock below the Initiative Bid modal (zero modal overlap!)
		_card_panel.position = Vector2(roundf((vp.x - cw) * 0.5), vp.y - ch - 14.0)
	elif phase == "combat_priority" or phase == "combat_resolved":
		# Dock cleanly over inactive unit hand slots 03-06 (leaves Battle Arena, Slots 01-02 tactics & Wardeck 100% open!)
		_card_panel.position = Vector2(468.0, vp.y - ch - 12.0)
	else:
		# Action phase on map: dock cleanly at top-left of the map board (zero overlap with center hexes [1,2]..[5,2]!)
		_card_panel.position = Vector2(14.0, 68.0)


func _process(delta: float) -> void:
	if not visible:
		return
	_pulse += delta * 5.2
	_spotlight_layer.queue_redraw()


func _draw_spotlight() -> void:
	if _target_ctrl == null or not is_instance_valid(_target_ctrl) or not _target_ctrl.is_visible_in_tree():
		return
	var gr := _target_ctrl.get_global_rect()
	if gr.size.x < 4.0 or gr.size.y < 4.0:
		return

	var local_pos := gr.position - global_position
	var p := 0.5 + 0.5 * sin(_pulse)
	var expand := 3.0 + p * 3.5
	var r := Rect2(local_pos - Vector2(expand, expand), gr.size + Vector2(expand * 2.0, expand * 2.0))
	var orange := ThemePalette.SIGNAL_ORANGE

	# Outer pulsing glow halo + razor-sharp Signal Orange frame
	_spotlight_layer.draw_rect(r.grow(3.0), Color(orange.r, orange.g, orange.b, 0.22 + 0.16 * p), false, 4.0)
	_spotlight_layer.draw_rect(r, orange, false, 2.5)

	# Bold architectural L-corner brackets around spotlight target
	var blen := minf(16.0, minf(r.size.x, r.size.y) * 0.36)
	var x0 := r.position.x - 2.0
	var y0 := r.position.y - 2.0
	var x1 := r.position.x + r.size.x + 2.0
	var y1 := r.position.y + r.size.y + 2.0
	var white := ThemePalette.INDUSTRIAL_WHITE
	for seg in [
		[Vector2(x0, y0), Vector2(x0 + blen, y0)], [Vector2(x0, y0), Vector2(x0, y0 + blen)],
		[Vector2(x1 - blen, y0), Vector2(x1, y0)], [Vector2(x1, y0), Vector2(x1, y0 + blen)],
		[Vector2(x0, y1), Vector2(x0 + blen, y1)], [Vector2(x0, y1 - blen), Vector2(x0, y1)],
		[Vector2(x1 - blen, y1), Vector2(x1, y1)], [Vector2(x1, y1 - blen), Vector2(x1, y1)],
	]:
		_spotlight_layer.draw_line(seg[0], seg[1], white, 2.2)

	# Stark floating pointer pill cleanly above (or below if near top edge) target control
	var fm: Font = ThemePalette.font_mono_bold if ThemePalette.font_mono_bold != null else ThemeDB.fallback_font
	var tag := "CLICK HERE"
	var tw := 78.0
	var th := 17.0
	var cx := clampf(r.position.x + r.size.x * 0.5, tw * 0.5 + 6.0, size.x - tw * 0.5 - 6.0)
	var place_above := (r.position.y > 42.0)
	var py := (r.position.y - th - 6.0 - p * 3.0) if place_above else (r.position.y + r.size.y + 6.0 + p * 3.0)
	var pill := Rect2(cx - tw * 0.5, py, tw, th)
	_spotlight_layer.draw_rect(pill, orange, true)
	_spotlight_layer.draw_string(fm, Vector2(pill.position.x, pill.position.y + 12.0), ("▼ " if place_above else "▲ ") + tag, HORIZONTAL_ALIGNMENT_CENTER, int(tw), 8, ThemePalette.BG_CARBON)
