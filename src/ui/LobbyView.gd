class_name LobbyView
extends Control

## Sleek Glass Theater Lobby: Solo Skirmish vs. AI + P2P ENet Host/Join + LAN Scanner (fits 1280x720).

signal back_requested()

var _player_deck_opt: OptionButton
var _ai_deck_opt: OptionButton
var _preset_opt: OptionButton
var _clock_opt: OptionButton
var _budget_opt: OptionButton
var _all_access_chk: CheckBox
var _room_name_edit: LineEdit
var _ip_edit: LineEdit
var _port_edit: LineEdit
var _status_lbl: Label
var _lobby_players_box: VBoxContainer
var _lan_rooms_box: VBoxContainer
var _ready_btn: Button
var _leave_btn: Button

var _preset_ids := ["blitz", "standard", "campaign"]
var _clock_vals := [1800, 2400, 3000, 5400]
var _budget_vals := [150, 200, 250]
var _discovered_rooms: Dictionary = {}


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build_ui()
	NetworkManager.lobby_updated.connect(_on_lobby_updated)
	NetworkManager.network_status_changed.connect(_on_net_status)
	NetworkManager.action_rejected.connect(_on_net_error)
	NetworkManager.lan_room_discovered.connect(_on_lan_room)
	refresh()


func _exit_tree() -> void:
	NetworkManager.stop_lan_scan()


func _build_ui() -> void:
	var key_tex := CardDB.get_ui_art("title_keyart")
	if key_tex != null:
		var bg := TextureRect.new()
		bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		bg.texture = key_tex
		bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		bg.modulate = Color(0.22, 0.25, 0.28, 1.0)
		add_child(bg)
	else:
		var bg0 := ColorRect.new()
		bg0.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		bg0.color = ThemePalette.BG_VOID
		add_child(bg0)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 24)
	margin.add_theme_constant_override("margin_right", 24)
	margin.add_theme_constant_override("margin_top", 16)
	margin.add_theme_constant_override("margin_bottom", 16)
	add_child(margin)

	var root_vb := VBoxContainer.new()
	root_vb.add_theme_constant_override("separation", 12)
	margin.add_child(root_vb)

	# Header
	var top_hb := HBoxContainer.new()
	root_vb.add_child(top_hb)
	var back_btn := Button.new()
	back_btn.text = "← HUB"
	ThemePalette.apply_button_theme(back_btn, ThemePalette.TEXT_MUTED)
	back_btn.pressed.connect(func():
		NoirAudio.play_sfx("click")
		NetworkManager.disconnect_session()
		back_requested.emit()
	)
	top_hb.add_child(back_btn)

	var hdr_box := GraphicChrome.make_index_header("01", "THEATER LOBBY", "SOLO SKIRMISH & P2P TABLES", ThemePalette.SIGNAL_VOLT)
	hdr_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_hb.add_child(hdr_box)

	# Match Settings Bar
	var cfg_panel := PanelContainer.new()
	cfg_panel.add_theme_stylebox_override("panel", ThemePalette.make_panel_style(ThemePalette.BG_PANEL_GLASS, ThemePalette.LINE_BRIGHT, 1, 0, 12))
	root_vb.add_child(cfg_panel)

	var cfg_grid := GridContainer.new()
	cfg_grid.columns = 4
	cfg_grid.add_theme_constant_override("h_separation", 14)
	cfg_grid.add_theme_constant_override("v_separation", 4)
	cfg_panel.add_child(cfg_grid)

	cfg_grid.add_child(_hdr_lbl("YOUR WARDECK", ThemePalette.PHOSPHOR))
	cfg_grid.add_child(_hdr_lbl("SECTOR MAP", ThemePalette.AMBER))
	cfg_grid.add_child(_hdr_lbl("CHESS CLOCK", ThemePalette.BIO_TEAL))
	cfg_grid.add_child(_hdr_lbl("DECK BUDGET", ThemePalette.PARCHMENT))

	_player_deck_opt = OptionButton.new()
	_player_deck_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cfg_grid.add_child(_player_deck_opt)

	_preset_opt = OptionButton.new()
	_preset_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for pid in _preset_ids:
		_preset_opt.add_item(str(MapGenerator.PRESETS[pid]["name"]))
	_preset_opt.select(1)
	cfg_grid.add_child(_preset_opt)

	_clock_opt = OptionButton.new()
	_clock_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_clock_opt.add_item("30 min / player")
	_clock_opt.add_item("40 min / player")
	_clock_opt.add_item("50 min / player")
	_clock_opt.add_item("90 min / player")
	_clock_opt.select(1)
	cfg_grid.add_child(_clock_opt)

	_budget_opt = OptionButton.new()
	_budget_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_budget_opt.add_item("150 pts")
	_budget_opt.add_item("200 pts (Standard)")
	_budget_opt.add_item("250 pts")
	_budget_opt.select(1)
	cfg_grid.add_child(_budget_opt)

	# Split Columns
	var cols := HBoxContainer.new()
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cols.add_theme_constant_override("separation", 16)
	root_vb.add_child(cols)

	# LEFT: Solo Skirmish
	var solo_panel := PanelContainer.new()
	solo_panel.custom_minimum_size = Vector2(390, 0)
	var sp_sb := ThemePalette.make_panel_style(ThemePalette.BG_PANEL_GLASS, ThemePalette.LINE_CRISP, 1, 0, 16)
	sp_sb.border_width_top = 3
	sp_sb.border_color = ThemePalette.SIGNAL_VOLT
	solo_panel.add_theme_stylebox_override("panel", sp_sb)
	cols.add_child(solo_panel)

	var solo_vb := VBoxContainer.new()
	solo_vb.add_theme_constant_override("separation", 12)
	solo_panel.add_child(solo_vb)

	var shdr := Label.new()
	shdr.text = "SOLO SKIRMISH VS. AI"
	ThemePalette.style_title_label(shdr, 24, ThemePalette.SIGNAL_VOLT)
	solo_vb.add_child(shdr)
	var sdesc := Label.new()
	sdesc.text = "Deploy immediately against an AI commander to test coalitions and earn Scrip + Field Contracts."
	sdesc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ThemePalette.style_grotesk_label(sdesc, 12, ThemePalette.TEXT_MUTED)
	solo_vb.add_child(sdesc)

	solo_vb.add_child(_hdr_lbl("AI OPPONENT COALITION", ThemePalette.AMBER, 10))
	_ai_deck_opt = OptionButton.new()
	solo_vb.add_child(_ai_deck_opt)

	var solo_go := Button.new()
	solo_go.text = "01 // LAUNCH SOLO SKIRMISH"
	solo_go.custom_minimum_size = Vector2(0, 48)
	ThemePalette.apply_solid_cta_button(solo_go, ThemePalette.SIGNAL_VOLT)
	solo_go.add_theme_font_size_override("font_size", 18)
	solo_go.pressed.connect(_on_launch_solo)
	solo_vb.add_child(solo_go)

	# RIGHT: P2P Host/Join Table
	var p2p_panel := PanelContainer.new()
	p2p_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var p2p_sb := ThemePalette.make_panel_style(ThemePalette.BG_PANEL_GLASS, ThemePalette.LINE_CRISP, 1, 0, 16)
	p2p_sb.border_width_top = 3
	p2p_sb.border_color = ThemePalette.SIGNAL_CYAN
	p2p_panel.add_theme_stylebox_override("panel", p2p_sb)
	cols.add_child(p2p_panel)

	var p2p_vb := VBoxContainer.new()
	p2p_vb.add_theme_constant_override("separation", 10)
	p2p_panel.add_child(p2p_vb)

	var phdr := Label.new()
	phdr.text = "P2P MULTIPLAYER TABLE  //  LAN · DIRECT IP · TAILSCALE"
	ThemePalette.style_title_label(phdr, 24, ThemePalette.BONE_WHITE)
	p2p_vb.add_child(phdr)

	var host_hb := HBoxContainer.new()
	host_hb.add_theme_constant_override("separation", 8)
	p2p_vb.add_child(host_hb)

	_room_name_edit = LineEdit.new()
	_room_name_edit.text = "Blue Note Table #01"
	_room_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	host_hb.add_child(_room_name_edit)

	_all_access_chk = CheckBox.new()
	_all_access_chk.text = "All-Access"
	host_hb.add_child(_all_access_chk)

	var host_btn := Button.new()
	host_btn.text = "HOST TABLE"
	ThemePalette.apply_button_theme(host_btn, ThemePalette.AMBER)
	host_btn.pressed.connect(_on_host_pressed)
	host_hb.add_child(host_btn)

	var join_hb := HBoxContainer.new()
	join_hb.add_theme_constant_override("separation", 8)
	p2p_vb.add_child(join_hb)

	_ip_edit = LineEdit.new()
	_ip_edit.text = "127.0.0.1"
	_ip_edit.placeholder_text = "Host IP (LAN or Tailscale)"
	_ip_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	join_hb.add_child(_ip_edit)

	_port_edit = LineEdit.new()
	_port_edit.text = str(NetworkManager.DEFAULT_PORT)
	_port_edit.custom_minimum_size = Vector2(72, 0)
	join_hb.add_child(_port_edit)

	var join_btn := Button.new()
	join_btn.text = "JOIN TABLE"
	ThemePalette.apply_button_theme(join_btn, ThemePalette.BIO_TEAL)
	join_btn.pressed.connect(_on_join_pressed)
	join_hb.add_child(join_btn)

	_status_lbl = Label.new()
	if OS.has_feature("web"):
		host_btn.disabled = true
		join_btn.disabled = true
		_status_lbl.text = "WEB ASSEMBLY DEMO: Solo Skirmish vs. AI is live on the left! (Direct ENet UDP P2P runs in Desktop builds.)"
		ThemePalette.style_mono_label(_status_lbl, 11, ThemePalette.SIGNAL_VOLT)
	else:
		_status_lbl.text = "STATUS: IDLE — Host a table, join an IP, or pick a LAN table below."
		ThemePalette.style_mono_label(_status_lbl, 11, ThemePalette.BIO_TEAL)
	p2p_vb.add_child(_status_lbl)

	var seats_panel := PanelContainer.new()
	seats_panel.add_theme_stylebox_override("panel", ThemePalette.make_panel_style(Color(0.03, 0.05, 0.07, 0.88), ThemePalette.BORDER_DIM, 1, 3, 10))
	p2p_vb.add_child(seats_panel)
	_lobby_players_box = VBoxContainer.new()
	_lobby_players_box.add_theme_constant_override("separation", 4)
	seats_panel.add_child(_lobby_players_box)

	var ready_hb := HBoxContainer.new()
	ready_hb.add_theme_constant_override("separation", 10)
	p2p_vb.add_child(ready_hb)

	_ready_btn = Button.new()
	_ready_btn.text = "LOCK WARDECK & READY"
	_ready_btn.disabled = true
	_ready_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ready_btn.custom_minimum_size = Vector2(0, 40)
	ThemePalette.apply_solid_cta_button(_ready_btn, ThemePalette.SIGNAL_VOLT)
	_ready_btn.pressed.connect(_on_ready_pressed)
	ready_hb.add_child(_ready_btn)

	_leave_btn = Button.new()
	_leave_btn.text = "DISCONNECT"
	_leave_btn.disabled = true
	ThemePalette.apply_button_theme(_leave_btn, ThemePalette.CRIMSON)
	_leave_btn.pressed.connect(func():
		NetworkManager.disconnect_session()
		_update_lobby_ui()
		_status_lbl.text = "STATUS: Disconnected."
	)
	ready_hb.add_child(_leave_btn)

	p2p_vb.add_child(_hdr_lbl("LAN TABLES (AUTO-SCANNING UDP 4551)", ThemePalette.TEXT_MUTED, 11))
	var lan_scroll := ScrollContainer.new()
	lan_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	p2p_vb.add_child(lan_scroll)
	_lan_rooms_box = VBoxContainer.new()
	_lan_rooms_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lan_scroll.add_child(_lan_rooms_box)

	var chrome := GraphicChrome.new()
	chrome.accent_color = ThemePalette.SIGNAL_VOLT
	chrome.show_bottom_ruler = true
	chrome.sector_code = "DISPATCH // ENET P2P"
	add_child(chrome)


func refresh() -> void:
	ProfileStore.ensure_loaded()
	CardDB.ensure_loaded()
	_player_deck_opt.clear()
	var active_id := str(ProfileStore.data.get("active_deck_id", ""))
	var sel_idx := 0
	for i in range(ProfileStore.data["decks"].size()):
		var d: Dictionary = ProfileStore.data["decks"][i]
		var facs: Array = d.get("factions", [])
		_player_deck_opt.add_item("%s [%s]" % [str(d["name"]), "+".join(facs).to_upper()])
		if str(d["id"]) == active_id:
			sel_idx = i
	if _player_deck_opt.item_count > 0:
		_player_deck_opt.select(sel_idx)

	_ai_deck_opt.clear()
	for sd in CardDB.starter_decks:
		var facs: Array = sd.get("factions", [])
		_ai_deck_opt.add_item("%s [%s]" % [str(sd["name"]), "+".join(facs).to_upper()])
	if _ai_deck_opt.item_count > 2:
		_ai_deck_opt.select(2)

	NetworkManager.start_lan_scan()
	_update_lobby_ui()


func _selected_player_deck() -> Dictionary:
	var idx := _player_deck_opt.selected
	if idx >= 0 and idx < ProfileStore.data["decks"].size():
		return ProfileStore.decorate_deck_with_foils(ProfileStore.data["decks"][idx])
	return ProfileStore.decorate_deck_with_foils(ProfileStore.get_active_deck())


func _on_launch_solo() -> void:
	NoirAudio.play_sfx("deploy")
	var pdeck := _selected_player_deck()
	var aideck: Dictionary = CardDB.starter_decks[maxi(0, _ai_deck_opt.selected)].duplicate(true)
	var cfg := {
		"map_preset": _preset_ids[_preset_opt.selected],
		"deck_budget": _budget_vals[_budget_opt.selected],
		"clock_seconds": _clock_vals[_clock_opt.selected],
	}
	var res := NetworkManager.start_solo_match(pdeck, aideck, cfg)
	if not res["ok"]:
		NoirAudio.play_sfx("error")
		_status_lbl.text = "ERROR: " + str(res.get("error", "Cannot start match."))


func _on_host_pressed() -> void:
	NoirAudio.play_sfx("click")
	var port := int(_port_edit.text) if int(_port_edit.text) > 0 else NetworkManager.DEFAULT_PORT
	var res := NetworkManager.host_lobby(
		_room_name_edit.text.strip_edges(),
		_preset_ids[_preset_opt.selected],
		_budget_vals[_budget_opt.selected],
		_clock_vals[_clock_opt.selected],
		_all_access_chk.button_pressed,
		port
	)
	if not res["ok"]:
		NoirAudio.play_sfx("error")
		_status_lbl.text = "HOST ERROR: " + str(res.get("error", ""))
	_update_lobby_ui()


func _on_join_pressed() -> void:
	NoirAudio.play_sfx("click")
	var port := int(_port_edit.text) if int(_port_edit.text) > 0 else NetworkManager.DEFAULT_PORT
	var res := NetworkManager.join_lobby(_ip_edit.text.strip_edges(), port)
	if not res["ok"]:
		NoirAudio.play_sfx("error")
		_status_lbl.text = "JOIN ERROR: " + str(res.get("error", ""))
	_update_lobby_ui()


func _on_ready_pressed() -> void:
	NoirAudio.play_sfx("deploy")
	NetworkManager.submit_lobby_ready(_selected_player_deck(), str(ProfileStore.data.get("commander_name", "Commander")))


func _on_lobby_updated(_l: Dictionary) -> void:
	_update_lobby_ui()


func _on_net_status(txt: String) -> void:
	_status_lbl.text = "STATUS: " + txt
	_update_lobby_ui()


func _on_net_error(msg: String) -> void:
	NoirAudio.play_sfx("error")
	_status_lbl.text = "REJECTED: " + msg


func _on_lan_room(room: Dictionary) -> void:
	var ip := str(room.get("ip", ""))
	if ip == "":
		return
	_discovered_rooms[ip] = room
	for ch in _lan_rooms_box.get_children():
		ch.queue_free()
	for rip in _discovered_rooms.keys():
		var r: Dictionary = _discovered_rooms[rip]
		var btn := Button.new()
		btn.text = "%s — %s:%d [%s · %d/2]" % [
			str(r.get("room_name", "Table")), rip, int(r.get("port", 4550)),
			str(r.get("map_preset", "standard")).to_upper(), int(r.get("players", 1))
		]
		ThemePalette.apply_button_theme(btn, ThemePalette.BIO_TEAL)
		btn.pressed.connect(func():
			_ip_edit.text = rip
			_port_edit.text = str(int(r.get("port", 4550)))
			_on_join_pressed()
		)
		_lan_rooms_box.add_child(btn)


func _update_lobby_ui() -> void:
	var in_p2p := NetworkManager.mode == NetworkManager.Mode.HOST or NetworkManager.mode == NetworkManager.Mode.CLIENT
	_ready_btn.disabled = not in_p2p
	_leave_btn.disabled = not in_p2p

	for ch in _lobby_players_box.get_children():
		ch.queue_free()
	if not in_p2p:
		var l0 := Label.new()
		l0.text = "Not connected to a P2P table."
		l0.add_theme_color_override("font_color", ThemePalette.TEXT_FAINT)
		_lobby_players_box.add_child(l0)
		return

	var l: Dictionary = NetworkManager.lobby
	for pid in l.get("players", {}).keys():
		var pl: Dictionary = l["players"][pid]
		var rtxt := "READY" if bool(pl.get("ready", false)) else "PREPARING..."
		var col := ThemePalette.PHOSPHOR if bool(pl.get("ready", false)) else ThemePalette.TEXT_MUTED
		var facs: Array = pl.get("factions", [])
		var dinfo := " (%s · %s)" % [str(pl.get("deck_name", "")), "+".join(facs).to_upper()] if str(pl.get("deck_name", "")) != "" else ""
		var row := Label.new()
		row.text = "Seat %d: %s%s — [%s]" % [int(pl.get("slot", 0)) + 1, str(pl.get("name", "")), dinfo, rtxt]
		row.add_theme_color_override("font_color", col)
		_lobby_players_box.add_child(row)


func _hdr_lbl(txt: String, col: Color, sz: int = 9) -> Label:
	var l := Label.new()
	l.text = txt
	ThemePalette.style_expanded_label(l, sz, col)
	return l
