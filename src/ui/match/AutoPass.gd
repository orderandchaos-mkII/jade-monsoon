extends BoxContainer

## A local preference for this player's current Operations or Attacks phase.
## Only individual, turn-stamped passes ever go over the wire.
signal mode_changed

enum Mode { OFF, ALL, NO_ACTIONS }
const DELAY := 0.65

var mode := Mode.OFF
var all_button: Button
var empty_button: Button
var _status: Label
var _icon: Control
var _phase := ""
var _round := -1
var _viewer := -1
var _order_id := -1
var _remaining := DELAY
var _sent := false
var _my_turn := false
var _empty := false


func _ready() -> void:
	vertical = true
	custom_minimum_size.x = 188
	alignment = BoxContainer.ALIGNMENT_CENTER
	add_theme_constant_override("separation", 3)
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 5)
	add_child(header)
	_icon = Control.new()
	_icon.custom_minimum_size = Vector2(16, 12)
	_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_icon.draw.connect(_draw_icon)
	header.add_child(_icon)
	_status = Label.new()
	ThemePalette.style_mono_label(_status, 10, ThemePalette.TEXT_MUTED, true)
	header.add_child(_status)
	var buttons := HBoxContainer.new()
	buttons.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	buttons.add_theme_constant_override("separation", 4)
	add_child(buttons)
	all_button = _button("[A] ALL", Mode.ALL, "Pass every turn until this phase ends. Select again or press A to stop.")
	empty_button = _button("[N] IF NO ORDERS", Mode.NO_ACTIONS, "Pass only when you have no legal orders this phase. Select again or press N to stop.")
	buttons.add_child(all_button)
	buttons.add_child(empty_button)
	_update_status()
	hide()


func set_compact(compact: bool) -> void:
	# A single row lets the toggles use the full height of the bar on phones.
	vertical = not compact
	custom_minimum_size.x = 232 if compact else 188
	_status.add_theme_font_size_override("font_size", 13 if compact else 10)
	for button in [all_button, empty_button]:
		button.add_theme_font_override("font", ThemePalette.font_display if compact else ThemePalette.font_mono_bold)
		button.add_theme_font_size_override("font_size", 17 if compact else 11)
	_update_status()


func _button(title: String, choice: Mode, tip: String) -> Button:
	var button := Button.new()
	button.text = title
	button.tooltip_text = tip
	button.toggle_mode = true
	button.custom_minimum_size.y = 26
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.size_flags_stretch_ratio = 0.52 if choice == Mode.ALL else 1.0
	button.add_theme_font_override("font", ThemePalette.font_mono_bold)
	button.add_theme_font_size_override("font_size", 11)
	var accent := ThemePalette.SIGNAL_AMBER if choice == Mode.ALL else ThemePalette.SIGNAL_CYAN
	button.add_theme_stylebox_override("normal", ThemePalette.make_panel_style(ThemePalette.BG_PANEL, ThemePalette.LINE_BRIGHT, 1, 0, 2))
	button.add_theme_stylebox_override("hover", ThemePalette.make_panel_style(ThemePalette.BG_PANEL, accent, 1, 0, 2))
	button.add_theme_stylebox_override("disabled", ThemePalette.make_panel_style(ThemePalette.BG_CARBON, ThemePalette.LINE_CRISP, 1, 0, 2))
	for style in ["pressed", "hover_pressed"]:
		button.add_theme_stylebox_override(style, ThemePalette.make_panel_style(accent, accent, 1, 0, 2))
		button.add_theme_color_override("font_" + style + "_color", ThemePalette.BG_CARBON)
	button.add_theme_color_override("font_color", ThemePalette.BONE_WHITE)
	button.add_theme_color_override("font_hover_color", accent)
	button.pressed.connect(toggle.bind(choice))
	return button


func _draw_icon() -> void:
	var y := _icon.size.y * 0.5
	if mode == Mode.OFF:
		_icon.draw_circle(Vector2(8, y), 4, ThemePalette.TEXT_MUTED, false, 1.5, true)
		return
	# One chevron for conditional passing, two for passing every turn.
	for i in range(2 if mode == Mode.ALL else 1):
		var x := 1.0 + i * 7 if mode == Mode.ALL else 5.0
		_icon.draw_polyline(PackedVector2Array([Vector2(x, y - 4), Vector2(x + 5, y), Vector2(x, y + 4)]), _status.get_theme_color("font_color"), 2, true)


func _update_status() -> void:
	all_button.set_pressed_no_signal(mode == Mode.ALL)
	empty_button.set_pressed_no_signal(mode == Mode.NO_ACTIONS)
	_status.text = "AUTO\nPASS"
	if vertical:
		_status.text = "AUTO PASS / OFF" if mode == Mode.OFF else "AUTO PASS / THIS PHASE"
	_status.add_theme_color_override("font_color", [ThemePalette.TEXT_MUTED, ThemePalette.SIGNAL_AMBER, ThemePalette.SIGNAL_CYAN][mode])
	_icon.queue_redraw()


func refresh(view: Dictionary) -> void:
	var phase := str(view.get("order_phase", ""))
	var tutorial := NetworkManager.is_tutorial_active()
	var lesson := NetworkManager.tutorial.auto_pass_lesson(view) if tutorial else ""
	all_button.disabled = tutorial and lesson != "all"
	empty_button.disabled = tutorial and lesson != "if_no_orders"
	visible = view.get("phase") == "action" and phase in ["operations", "attacks"] and (not tutorial or lesson != "")
	if not visible or phase != _phase or view.round != _round or view.viewer != _viewer:
		mode = Mode.OFF
		_phase = phase
		_round = int(view.round)
		_viewer = int(view.viewer)
		_order_id = -1
		_update_status()
	if _order_id != int(view.get("order_id", -1)):
		_order_id = int(view.get("order_id", -1))
		_remaining = DELAY
		_sent = false
	_my_turn = visible and view.active_player == _viewer
	# Missing options (e.g. an older host) must never count as an empty turn.
	_empty = not view.get("order_options", {}).get("can_act", true)


func toggle(choice: Mode) -> void:
	# Keyboard shortcuts obey the same lesson restrictions as the buttons.
	if not visible or (all_button if choice == Mode.ALL else empty_button).disabled:
		return
	mode = Mode.OFF if choice == mode else choice
	_remaining = DELAY
	NoirAudio.play_sfx("click")
	_update_status()
	mode_changed.emit()


func passing() -> bool:
	return visible and _my_turn and (mode == Mode.ALL or (mode == Mode.NO_ACTIONS and _empty))


func advance(delta: float) -> void:
	if not passing() or _sent:
		return
	_remaining -= delta
	if _remaining <= 0:
		_sent = true
		NetworkManager.send_match_action({"type": "PASS", "order_id": _order_id})


func rejected() -> void:
	if _sent:
		_sent = false
		mode = Mode.OFF
		_update_status()
		mode_changed.emit()
