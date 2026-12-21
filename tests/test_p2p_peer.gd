extends Node

## Headless P2P ENet integration peer (runs either as --p2p-host or --p2p-client on 127.0.0.1:4555).
## Proves real Authoritative-Host ENet handshake, deck validation, Fog-of-War projection,
## secret simultaneous initiative bidding, and turn action sync across two live Godot processes!

var _role := "host"
var _port := 4555
var _done := false
var _timeout := 12.0
var _sent_bid := false
var _sent_end := false


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg == "client":
			_role = "client"
		elif arg == "host":
			_role = "host"
	print("[P2P-%s] Booting on port %d..." % [_role.to_upper(), _port])
	NetworkManager.lobby_updated.connect(_on_lobby_updated)
	NetworkManager.match_started.connect(_on_match_started)
	NetworkManager.view_updated.connect(_on_view_updated)
	NetworkManager.action_rejected.connect(func(m): printerr("[P2P-%s] REJECTED: %s" % [_role.to_upper(), m]))

	if _role == "host":
		var r := NetworkManager.host_lobby("Loopback Test", "blitz", 200, 1800, false, _port)
		if not r["ok"]:
			printerr("[P2P-HOST] Failed to host: ", r["error"])
			get_tree().quit(1)
	else:
		var r := NetworkManager.join_lobby("127.0.0.1", _port)
		if not r["ok"]:
			printerr("[P2P-CLIENT] Failed to join: ", r["error"])
			get_tree().quit(1)


func _process(delta: float) -> void:
	_timeout -= delta
	if _timeout <= 0.0 and not _done:
		printerr("[P2P-%s] TIMEOUT waiting for P2P flow!" % _role.to_upper())
		get_tree().quit(1)


func _on_lobby_updated(lobby: Dictionary) -> void:
	var my_pid := multiplayer.get_unique_id()
	if lobby.get("players", {}).has(my_pid) and not bool(lobby["players"][my_pid]["ready"]):
		var deck: Dictionary = CardDB.starter_decks[0] if _role == "host" else CardDB.starter_decks[1]
		print("[P2P-%s] Submitting Wardeck '%s' & locking READY..." % [_role.to_upper(), deck["name"]])
		NetworkManager.submit_lobby_ready(deck, "HostCmdr" if _role == "host" else "GuestCmdr")


func _on_match_started(view: Dictionary) -> void:
	var viewer := int(view["viewer"])
	var opp_hand: Array = view["players"][1 - viewer]["hand"]
	if not opp_hand.is_empty():
		printerr("[P2P-%s] FAIL: Opponent hand leaked in initial view!" % _role.to_upper())
		get_tree().quit(1)
	print("[P2P-%s] Match started! Viewer=%d, Phase=%s, FoW OK (opp hand hidden, count=%d)." % [
		_role.to_upper(), viewer, view["phase"], int(view["players"][1 - viewer]["hand_count"])
	])
	if not _sent_bid:
		_sent_bid = true
		NetworkManager.send_match_action({"type": "BID_INITIATIVE", "bid": {"manpower": 1 if _role == "host" else 0}})


func _on_view_updated(view: Dictionary) -> void:
	var viewer := int(view["viewer"])
	if view["phase"] == "action":
		if int(view["active_player"]) == viewer and not _sent_end:
			_sent_end = true
			print("[P2P-%s] Active turn received (%d AP)! Ending Action Phase over ENet RPC..." % [
				_role.to_upper(), int(view["players"][viewer]["ap"])
			])
			NetworkManager.send_match_action({"type": "END_ACTION_PHASE"})
	elif view["phase"] == "initiative_bid" and int(view["round"]) == 2 and not _done:
		_done = true
		print("[P2P-%s] SUCCESS! Synced through Round 1 bidding + both turns -> Round 2!" % _role.to_upper())
		await get_tree().create_timer(0.25).timeout
		NetworkManager.disconnect_session()
		get_tree().quit(0)
