extends Control

signal inspect_requested(card: Dictionary)

const Chrome = preload("res://src/ui/match/MatchChrome.gd")
const RESOURCES := ["manpower", "alloy", "juice", "resin"]

var _heading: Label
var _resources: HBoxContainer
var _cards: GridContainer
var _caption: Label
var _rounds := 0
var _opponent: Dictionary = {}


func _ready() -> void:
	z_index = 90
	var body := Chrome.popup(self, 768, ThemePalette.SIGNAL_CYAN)
	_heading = Label.new()
	ThemePalette.style_title_label(_heading, 25, ThemePalette.BONE_WHITE)
	body.add_child(_heading)
	_resources = HBoxContainer.new()
	_resources.add_theme_constant_override("separation", 6)
	body.add_child(_resources)
	_caption = Label.new()
	ThemePalette.style_mono_label(_caption, 12, ThemePalette.BONE_WHITE)
	body.add_child(_caption)
	_cards = GridContainer.new()
	_cards.columns = 2
	_cards.add_theme_constant_override("h_separation", 10)
	_cards.add_theme_constant_override("v_separation", 6)
	body.add_child(_cards)
	Chrome.action(body, "RETURN TO MATCH", ThemePalette.SIGNAL_VOLT, hide)


func refresh(view: Dictionary) -> int:
	var opponent: Dictionary = view["players"][1 - int(view["viewer"])]
	_rounds = int(view.get("spy_intel_rounds", 0))
	if not opponent.get("intel_revealed", false) or view["phase"] == "game_over":
		_rounds = 0
	_opponent = opponent if _rounds > 0 else {}
	# Never retain expired hand rows or a previous resource snapshot during a bid.
	Chrome.clear(_cards)
	Chrome.clear(_resources)
	if _rounds == 0:
		hide()
	elif visible:
		open()
	return _rounds


func open() -> void:
	if _rounds <= 0:
		return
	Chrome.clear(_cards)
	Chrome.clear(_resources)
	_heading.text = "SPY WIRETAP    //    %d ROUND%s LEFT" % [_rounds, "" if _rounds == 1 else "S"]
	var stock: Dictionary = _opponent.get("resources", {})
	for res in RESOURCES:
		Chrome.add_stat(_resources, res.to_upper(), str(stock.get(res, "—")), ThemePalette.SIGNAL_CYAN)
	var cards: Array = _opponent.get("hand", [])
	_caption.text = "OPPONENT’S HAND   (%d)    ·    SELECT A CARD TO INSPECT" % cards.size()
	if stock.is_empty():
		_caption.text += "    ·    RESOURCES SEALED DURING BID"
	for card in cards:
		var button := Chrome.action(_cards, card.get("name", "CARD").to_upper(), ThemePalette.BONE_WHITE, inspect_requested.emit.bind(card))
		button.clip_text = true
		button.tooltip_text = "%s   ·   %s" % [card.get("name", "Card"), CardDB.format_cost(card.get("cost", {}))]
	show()
