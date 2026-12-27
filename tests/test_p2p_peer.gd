extends Node

## Run two processes with res://tests/TestP2PPeer.tscn -- host and -- client.
## Add all_access to both argument lists to test unowned cards on an open table.
## Both discovery and gameplay stay on the loopback interface.

const PORT := 4555
const LOOPBACK := "127.0.0.1"

var _role := "host"
var _all_access := false
var _lobby: LobbyView
var _joining := false
var _submitted := false
var _expect_version_rejection := false
var _expect_rejection := false
var _expect_stale_order := false
var _draw_id := -1
var _done := false
var _timeout := 12.0
var _sent_bid := false
const AutoPass = preload("res://src/ui/match/AutoPass.gd")
var _auto := AutoPass.new()
var _phase_seen := ""


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg == "client":
			_role = "client"
		elif arg == "all_access":
			_all_access = true
	ProfileStore.reset_for_testing()
	print("[P2P-%s] Booting on port %d..." % [_role.to_upper(), PORT])
	add_child(_auto)
	_lobby = LobbyView.new()
	add_child(_lobby)
	# Bypass the multiplayer tab's subnet scan and bind discovery to loopback.
	_lobby._solo_host.hide()
	_lobby._p2p_host.show()
	NetworkManager.lobby_updated.connect(_on_lobby_updated)
	NetworkManager.match_started.connect(_on_match_started)
	NetworkManager.view_updated.connect(_on_view_updated)
	NetworkManager.action_rejected.connect(_on_rejected)

	if _role == "host":
		var r := NetworkManager.host_lobby("Loopback Test", "blitz", 200, 1800, _all_access, PORT, LOOPBACK)
		if not r["ok"]:
			_fail(r["error"])
	else:
		NetworkManager.lan_room_discovered.connect(_on_beacon)
		if not NetworkManager.start_lan_scan(LOOPBACK):
			_fail("Cannot bind loopback discovery port")


func _fail(reason: String) -> void:
	_done = true
	printerr("[P2P-%s] FAIL: %s" % [_role.to_upper(), reason])
	get_tree().quit(1)


func _on_beacon(room: Dictionary) -> void:
	if _joining or room["room_name"] != "Loopback Test":
		return
	_joining = true
	if int(room["port"]) != PORT or room["ip"] != LOOPBACK or room.get("version") != NetworkManager.game_version:
		_fail("Beacon advertised the wrong endpoint")
		return
	print("[P2P-CLIENT] Joining advertised endpoint ", room["ip"], ":", int(room["port"]))
	var result := NetworkManager.join_lobby(room["ip"], int(room["port"]))
	if not result["ok"]:
		_fail(result["error"])


func _process(delta: float) -> void:
	_auto.advance(delta)
	_timeout -= delta
	if _timeout <= 0.0 and not _done:
		_fail("Timeout waiting for match sync")


func _on_lobby_updated(lobby: Dictionary) -> void:
	if _submitted:
		return
	if lobby.get("version") != NetworkManager.game_version:
		_fail("Host did not advertise the game version")
		return
	if not _lobby._budget_opt.disabled or _lobby._preset_opt.selected != 0 or _lobby._clock_opt.selected != 0 or _lobby._all_access_chk.button_pressed != _all_access or _lobby._port_edit.text != str(PORT):
		_fail("Host settings not reflected in lobby controls")
		return
	var my_pid := multiplayer.get_unique_id()
	if lobby.get("players", {}).has(my_pid) and not bool(lobby["players"][my_pid]["ready"]):
		_submitted = true
		var deck: Dictionary = CardDB.starter_decks[0].duplicate(true)
		if _all_access:
			deck["cards"].append({"id": "riv_napalm", "count": 1})
		elif _role == "client":
			# An older guest uses the original three-argument RPC.
			_expect_version_rejection = true
			_lobby._ready_pending = true
			_lobby._refresh_briefing_widgets()
			NetworkManager._rpc_submit_ready.rpc_id(1, deck, "GuestCmdr", {})
			return
		print("[P2P-%s] Submitting Wardeck '%s' & locking READY..." % [_role.to_upper(), deck["name"]])
		if _role == "client":
			ProfileStore.data.decks[0] = deck
			_submit_guest_deck(0)
		else:
			NetworkManager.submit_lobby_ready(deck, "HostCmdr")


func _submit_guest_deck(index: int) -> void:
	_lobby._player_deck_opt.select(index)
	_lobby._player_deck_opt.item_selected.emit(index)
	_lobby._on_ready_pressed()
	if not _lobby._ready_pending or not _lobby._player_deck_opt.disabled or not _lobby._ready_btn.disabled:
		_fail("Guest can change Wardeck while waiting for the host")


func _on_rejected(message: String) -> void:
	if _expect_stale_order:
		if not message.contains("turn has already ended"):
			_fail(message)
			return
		_expect_stale_order = false
		print("[P2P-CLIENT] Host rejected a delayed pass from the previous turn")
		_auto.toggle(AutoPass.Mode.ALL)
		return
	if _expect_version_rejection:
		if not message.contains("Version mismatch"):
			_fail(message)
			return
		_expect_version_rejection = false
		print("[P2P-CLIENT] Host rejected incompatible rules")
		_expect_rejection = true
		_lobby._ready_pending = true
		_lobby._refresh_briefing_widgets()
		NetworkManager._rpc_submit_ready.rpc_id(1, CardDB.starter_decks[0], "GuestCmdr", {}, NetworkManager.game_version)
		return
	if not _expect_rejection or not message.contains("own"):
		_fail(message)
		return
	_expect_rejection = false
	print("[P2P-CLIENT] Host rejected missing ownership report")
	if _lobby._ready_pending or _lobby._player_deck_opt.disabled or _lobby._ready_btn.disabled:
		_fail("Rejected guest cannot correct their Wardeck")
		return
	_submit_guest_deck(1)


func _on_match_started(view: Dictionary) -> void:
	if _expect_rejection or _expect_version_rejection:
		_fail("Host accepted an incompatible or incomplete Ready request")
		return
	if _lobby._ready_pending or not _lobby._player_deck_opt.disabled:
		_fail("Acknowledged Wardeck did not lock")
		return
	_lobby.queue_free()
	var viewer := int(view["viewer"])
	var opp_hand: Array = view["players"][1 - viewer]["hand"]
	if not opp_hand.is_empty():
		_fail("Opponent hand leaked in initial view")
		return
	print("[P2P-%s] Match started! Viewer=%d, Phase=%s, FoW OK (opp hand hidden, count=%d)." % [
		_role.to_upper(), viewer, view["phase"], int(view["players"][1 - viewer]["hand_count"])
	])
	if not _sent_bid:
		_sent_bid = true
		NetworkManager.send_match_action({"type": "BID_INITIATIVE", "bid": {"manpower": 1 if _role == "host" else 0}})


func _on_view_updated(view: Dictionary) -> void:
	var viewer := int(view["viewer"])
	_auto.refresh(view)
	if view.phase == "action":
		if view.has("order_options") != (view.active_player == viewer):
			_fail("Only the active peer may receive the legal order summary")
			return
		if view.order_id < 2:
			# Each player takes one real order before testing passes.
			if view.active_player == viewer:
				if _draw_id >= 0 or not view.order_options.verbs.has("DRAW_CARD"):
					_fail("Draw did not alternate between players")
					return
				_draw_id = view.order_id
				NetworkManager.send_match_action.call_deferred({"type": "DRAW_CARD", "order_id": _draw_id})
			return
		if view.order_phase != _phase_seen:
			if _auto.all_button.button_pressed or _auto.empty_button.button_pressed:
				_fail("Auto Pass carried into another phase")
				return
			_phase_seen = view.order_phase
			if view.order_phase == "attacks":
				_auto.toggle(AutoPass.Mode.NO_ACTIONS)
			elif _role == "host":
				_auto.toggle(AutoPass.Mode.ALL)
		if _role == "client" and view.order_phase == "operations" and view.active_player == viewer:
			_expect_stale_order = true
			NetworkManager.send_match_action.call_deferred({"type": "PASS", "order_id": _draw_id})
	elif view["phase"] == "initiative_bid" and int(view["round"]) == 2 and not _done:
		if view.order_id != 6 or _draw_id < 0 or _expect_stale_order or _phase_seen != "attacks" or _auto.visible:
			_fail("Expected two draws and two passes per phase")
			return
		if _role == "client":
			NetworkManager.send_match_action({"type": "FORFEIT"})
	elif view["phase"] == "game_over" and not _done:
		var rewards := NetworkManager.claim_match_rewards_once()
		if view["win_type"] != "forfeit" or (_role == "host") != (int(rewards.get("win_bonus", 0)) > 0) or (_role == "client" and not rewards.is_empty()):
			_fail("Incorrect concession result or rewards")
			return
		_done = true
		print("[P2P-%s] SUCCESS! Synced bids, both Auto Pass modes, round 2 and concession rewards." % _role.to_upper())
		await get_tree().create_timer(0.25).timeout
		NetworkManager.disconnect_session()
		get_tree().quit(0)
