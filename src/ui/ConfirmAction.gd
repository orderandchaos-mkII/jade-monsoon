extends Control

const Chrome = preload("res://src/ui/match/MatchChrome.gd")

signal confirmed

var warning := Label.new()
var _heading: String
var _cancel_text: String
var _confirm_text: String
var _cancel: Button
var _confirm: Button


func _init(title: String, message: String, cancel_text: String, confirm_text: String) -> void:
	_heading = title
	warning.text = message
	_cancel_text = cancel_text
	_confirm_text = confirm_text


func _ready() -> void:
	z_index = 180
	var body := Chrome.popup(self, 500, ThemePalette.SIGNAL_RED)
	var heading := Label.new()
	heading.text = _heading
	ThemePalette.style_title_label(heading, 28, ThemePalette.BONE_WHITE)
	body.add_child(heading)
	warning.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ThemePalette.style_grotesk_label(warning, 16, ThemePalette.BONE_WHITE)
	body.add_child(warning)
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 12)
	body.add_child(actions)
	_cancel = Chrome.action(actions, _cancel_text, ThemePalette.SIGNAL_VOLT, hide)
	_confirm = Chrome.action(actions, _confirm_text, ThemePalette.SIGNAL_RED, _accept)
	# Keep keyboard navigation inside the question.
	for button in [_cancel, _confirm]:
		var other := _confirm if button == _cancel else _cancel
		var target: NodePath = button.get_path_to(other)
		button.focus_next = target
		button.focus_previous = target
		for side in [SIDE_LEFT, SIDE_RIGHT, SIDE_TOP, SIDE_BOTTOM]:
			button.set_focus_neighbor(side, target)


func open() -> void:
	show()
	_cancel.grab_focus()


func _input(event: InputEvent) -> void:
	if is_visible_in_tree() and event.is_action_pressed("ui_cancel"):
		hide()
		get_viewport().set_input_as_handled()


func _accept() -> void:
	if is_visible_in_tree():
		hide()
		confirmed.emit()
