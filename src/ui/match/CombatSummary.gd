extends Control

const Chrome = preload("res://src/ui/match/MatchChrome.gd")
const DISPLAY_SECONDS := 4.0

signal review_requested

var _remaining := 0.0
var _outcome: Label
var _losses: Label
var _next: Button


func _ready() -> void:
	var body := Chrome.popup(self, 560, ThemePalette.SIGNAL_VOLT)
	_outcome = Label.new()
	ThemePalette.style_title_label(_outcome, 24, ThemePalette.BONE_WHITE)
	body.add_child(_outcome)
	_losses = Label.new()
	_losses.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ThemePalette.style_mono_label(_losses, 13, ThemePalette.BONE_WHITE)
	body.add_child(_losses)
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 10)
	body.add_child(actions)
	Chrome.action(actions, "REVIEW BATTLE", ThemePalette.BONE_WHITE, review_requested.emit)
	_next = Chrome.action(actions, "CONTINUE", ThemePalette.SIGNAL_VOLT, _continue)


func start(outcome: String, engagement: String, combat: Dictionary) -> void:
	_outcome.text = "%s    %s" % [outcome, engagement.trim_prefix("ENGAGEMENT // ")]
	var att_lost: Array = combat.get("att_losses", [])
	var def_lost: Array = combat.get("def_losses", [])
	_losses.text = "ATT  %d damage taken   ·   Lost %s\nDEF  %d damage taken   ·   Lost %s" % [
		int(combat.get("tentative_def_damage", 0)), ", ".join(att_lost) if att_lost else "none",
		int(combat.get("tentative_att_damage", 0)), ", ".join(def_lost) if def_lost else "none",
	]
	_remaining = DISPLAY_SECONDS
	show()
	advance(0.0)


func advance(delta: float) -> void:
	_remaining -= delta
	if _remaining <= 0:
		_continue()
	else:
		_next.text = "CONTINUE  (%ds)" % ceili(_remaining)


func _continue() -> void:
	if not is_visible_in_tree():
		return
	hide()
	NetworkManager.send_match_action({"type": "CONTINUE_COMBAT"})
