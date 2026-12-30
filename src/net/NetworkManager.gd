extends Node

## Authoritative-Host P2P Multiplayer & Solo Match Controller.
## Uses Godot 4 ENetMultiplayerPeer + UDP LAN Discovery + sanitized Fog-of-War view projections.

signal lobby_updated(lobby: Dictionary)
signal match_started(view: Dictionary)
signal view_updated(view: Dictionary)
signal action_rejected(error_msg: String)
signal network_status_changed(status: String)
signal lan_room_discovered(room: Dictionary)
signal peer_disconnected_notice(reason: String)

const DEFAULT_PORT := 4550
const LAN_DISCOVERY_PORT := 4551
const BEACON_SECONDS := 1.5
const NeuralClient = preload("res://src/ai/NeuralAIClient.gd")
const DistilledAI = preload("res://src/ai/DistilledNeuralAI.gd")

enum Mode { NONE, SOLO, HOST, CLIENT }
enum SoloAI { HEURISTIC, NEURAL, LOCAL_SERVER }

var game_version: String = ProjectSettings.get_setting("application/config/version")
var mode: Mode = Mode.NONE
var local_player_idx: int = 0
var engine: MatchEngine = null
var tutorial: TutorialController = null
var current_view: Dictionary = {}

var lobby: Dictionary = {}

var _peer_decks: Dictionary = {} # peer_id -> full deck dict (Host only!)
var _client_peer_id: int = -1
var _enet: ENetMultiplayerPeer = null
var _udp_broadcaster: PacketPeerUDP = null
var _udp_listener: PacketPeerUDP = null
var _broadcast_timer: float = 0.0
var _clock_sync_timer: float = 0.0
var _ai_timer: float = 0.0
var ai_speed_mult: float = 1.0 # 1.0 = visible cinematic pacing (0.9s), 2.0 = brisk (0.45s)
var solo_ai := SoloAI.NEURAL
var solo_personality := DistilledAI.Personality.STRATEGIST
var _student := DistilledAI.new()
var _server_active := false
var _match_active: bool = false
var _order_pending := false
var _result_recorded: bool = false


func _ready() -> void:
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)


func _process(delta: float) -> void:
	# LAN Host Beacon
	if mode == Mode.HOST and not _match_active and _udp_broadcaster != null:
		_broadcast_timer += delta
		if _broadcast_timer >= BEACON_SECONDS:
			_broadcast_timer = 0.0
			var payload := JSON.stringify({
				"game": "jade_monsoon",
				"version": game_version,
				"room_name": lobby["room_name"],
				"map_preset": lobby["map_preset"],
				"port": lobby["port"],
				"players": lobby["players"].size(),
			}).to_utf8_buffer()
			_udp_broadcaster.put_packet(payload)

	# LAN Room Listener
	# A discovery handler can immediately join and close the listener.
	while _udp_listener != null and _udp_listener.get_available_packet_count() > 0:
		var pkt := _udp_listener.get_packet()
		var ip := _udp_listener.get_packet_ip()
		var parsed = JSON.parse_string(pkt.get_string_from_utf8())
		if parsed is Dictionary and parsed.get("game") == "jade_monsoon" and parsed.get("version") == game_version:
			parsed["ip"] = ip
			lan_room_discovered.emit(parsed)

	# Active match chess clock & AI stepping
	if _match_active and engine != null and engine.state.get("phase", "") != "game_over":
		if mode == Mode.SOLO or mode == Mode.HOST:
			engine.tick_clock(delta)
			if engine.state["phase"] == "game_over":
				_push_views_to_all()
				return
			_clock_sync_timer += delta
			if _clock_sync_timer >= 1.0:
				_clock_sync_timer = 0.0
				_sync_clocks()

		if mode == Mode.SOLO:
			_step_solo_ai(delta)


# ------------------------------------------------------------------------------
# LAN DISCOVERY
# ------------------------------------------------------------------------------

func start_lan_scan(bind_ip: String = "*") -> bool:
	stop_lan_scan()
	if OS.has_feature("web"):
		return false
	_udp_listener = PacketPeerUDP.new()
	if _udp_listener.bind(LAN_DISCOVERY_PORT, bind_ip) != OK:
		_udp_listener = null
		return false
	return true


func stop_lan_scan() -> void:
	if _udp_listener != null:
		_udp_listener.close()
		_udp_listener = null


# ------------------------------------------------------------------------------
# SOLO SKIRMISH MODE
# ------------------------------------------------------------------------------

func is_tutorial_active() -> bool:
	return tutorial != null and tutorial.active and not tutorial.completed


func start_tutorial(script_path: String = TutorialController.DEFAULT_SCRIPT_PATH) -> Dictionary:
	disconnect_session()
	var ctrl := TutorialController.new()
	if not ctrl.load_script(script_path):
		return {"ok": false, "error": "Failed to load tutorial script."}
	mode = Mode.SOLO
	local_player_idx = 0
	_result_recorded = false
	tutorial = ctrl

	engine = MatchEngine.new()
	var cfg := ctrl.build_match_config(str(ProfileStore.data.get("commander_name", "Commander")))
	var res := engine.init_match(cfg, CardDB)
	if not res["ok"]:
		tutorial = null
		mode = Mode.NONE
		engine = null
		return res

	_match_active = true
	_ai_timer = 0.45
	current_view = engine.get_view_for_player(0)
	match_started.emit(current_view)
	return {"ok": true}


func start_solo_match(player_deck: Dictionary, ai_deck: Dictionary, config: Dictionary) -> Dictionary:
	var budget := int(config.get("deck_budget", WardeckValidator.DEFAULT_BUDGET))
	if budget not in WardeckValidator.BUDGETS or budget < WardeckValidator.DEFAULT_BUDGET:
		return {"ok": false, "error": "Choose 200 or 250 points for Solo. 150 is available at P2P tables."}
	var validation := ProfileStore.validate_player_deck(player_deck, budget)
	if not validation["valid"]:
		return {"ok": false, "error": "Your Wardeck · " + str(validation["errors"][0])}
	var choice = config.get("solo_personality", solo_personality)
	if choice not in DistilledAI.Personality.values():
		return {"ok": false, "error": "Choose an available AI personality."}
	disconnect_session()
	mode = Mode.SOLO
	local_player_idx = 0
	_result_recorded = false

	engine = MatchEngine.new()
	var match_seed := int(config.get("seed", Time.get_unix_time_from_system()))
	solo_ai = config.get("solo_ai", solo_ai)
	solo_personality = choice
	# Local PyTorch always falls back to the default student, even if the
	# previous Solo game used a specialist. Keep the lobby preference separate.
	var pilot := solo_personality if solo_ai == SoloAI.NEURAL else DistilledAI.Personality.STRATEGIST
	_student.configure_personality(pilot, match_seed)
	_server_active = solo_ai == SoloAI.LOCAL_SERVER and NeuralClient.is_available()
	var ai_prefix := "HEURISTIC AI — "
	if _server_active:
		ai_prefix = "LOCAL PYTORCH — "
	elif solo_ai != SoloAI.HEURISTIC and _student.is_available():
		# Use the public choice in combat, logs and names. Random stays hidden.
		ai_prefix = "%s AI — " % DistilledAI.Personality.find_key(pilot)
	var full_cfg := {
		"map_preset": str(config.get("map_preset", "standard")),
		"seed": match_seed,
		"deck_budget": budget,
		"clock_seconds": float(config.get("clock_seconds", 2400.0)),
		"player_names": [
			str(ProfileStore.data.get("commander_name", "Commander")),
			ai_prefix + str(ai_deck.get("name", "Vespera Rival")),
		],
		"decks": [player_deck, ai_deck],
	}
	var res := engine.init_match(full_cfg, CardDB)
	if not res["ok"]:
		mode = Mode.NONE
		engine = null
		return res

	_match_active = true
	_ai_timer = 0.4
	current_view = engine.get_view_for_player(0)
	match_started.emit(current_view)
	return {"ok": true}


func _step_solo_ai(delta: float) -> void:
	var phase := str(engine.state["phase"])
	var ai_needs_turn := false
	if phase == "initiative_bid" and not bool(engine.state["players"][1]["bid_submitted"]):
		ai_needs_turn = true
	elif phase == "action" and int(engine.state["active_player"]) == 1:
		ai_needs_turn = true
	elif phase == "combat_order" and int(engine.state["active_player"]) == 1:
		ai_needs_turn = true
	elif phase == "combat_priority":
		var side := str(engine.state["combat"].get("awaiting_priority", ""))
		var target := int(engine.state["combat"]["defender_idx"]) if side == "defender" else int(engine.state["combat"]["attacker_idx"])
		if target == 1:
			ai_needs_turn = true
	elif phase == "combat_resolved":
		# A hidden battle against a neutral enclave has no player review button.
		ai_needs_turn = current_view.get("combat", {}).is_empty()

	if not ai_needs_turn:
		return

	_ai_timer -= delta
	if _ai_timer > 0.0:
		return

	var prev_seq: int = int(engine.state.get("event_seq", 0))
	var act: Dictionary = {}
	# The last player directive can finish before the defender's response.
	# Keep scripted enemy decisions until the tutorial match has resolved.
	if phase == "combat_resolved":
		act = {"type": "CONTINUE_COMBAT"}
	elif tutorial != null:
		act = tutorial.choose_enemy_action(engine)
	else:
		if _server_active:
			act = NeuralClient.choose_action(engine, 1)
			if act.is_empty():
				_server_active = false
				NeuralClient.disconnect_client()
		if act.is_empty() and solo_ai != SoloAI.HEURISTIC:
			act = _student.choose_action(engine, 1)
		if act.is_empty():
			if phase == "initiative_bid":
				act = SkirmishAI.choose_initiative_bid(engine, 1)
			elif phase == "combat_order":
				act = SkirmishAI.choose_next_battle(engine, 1)
			elif phase == "combat_priority":
				act = SkirmishAI.choose_combat_response(engine, 1)
			else:
				act = SkirmishAI.choose_next_action(engine, 1)

	var res := engine.execute_action(1, act)
	if not res["ok"]:
		if phase == "action":
			engine.execute_action(1, {"type": "PASS"})
		elif phase == "combat_priority":
			engine.execute_action(1, {"type": "COMBAT_RESPONSE", "choice": "pass"})
		elif phase == "combat_order":
			engine.execute_action(1, {"type": "CHOOSE_BATTLE", "battle_index": 0})
	if is_tutorial_active():
		tutorial.on_action_executed(engine, 1, act)
	_push_views_to_all()

	# Adaptive pacing: visible AI moves & combat stack actions pace at ~0.95s so player clearly watches
	# glides, trajectory arrows & callouts; unseen Fog-of-War steps stay crisp at ~0.28s!
	var new_seq: int = int(engine.state.get("event_seq", 0))
	var is_vis_beat := (phase == "combat_priority" or phase == "combat_order" or is_tutorial_active())
	if new_seq > prev_seq and not current_view.is_empty():
		for ev in current_view.get("recent_events", []):
			if int(ev.get("seq", 0)) == new_seq and str(ev.get("type", "")) != "fog_activity":
				is_vis_beat = true
				break
	var base_delay: float = (1.05 if is_tutorial_active() else 0.95) if is_vis_beat else 0.28
	_ai_timer = base_delay / maxf(0.5, ai_speed_mult)


# ------------------------------------------------------------------------------
# P2P HOST & JOIN (ENet Authoritative Host)
# ------------------------------------------------------------------------------

func host_lobby(room_name: String, map_preset: String, budget: int, clock_sec: int, all_access: bool, port: int = DEFAULT_PORT, bind_ip: String = "*") -> Dictionary:
	if OS.has_feature("web"):
		return {"ok": false, "error": "P2P ENet requires the Desktop build. Launch Solo Skirmish to play right here in the Web demo!"}
	if not valid_game_port(port):
		return {"ok": false, "error": "Use port 1–65535, excluding discovery port %d." % LAN_DISCOVERY_PORT}
	if not MapGenerator.PRESETS.has(map_preset) or budget not in WardeckValidator.BUDGETS or clock_sec <= 0:
		return {"ok": false, "error": "Select a valid map, Wardeck budget and clock."}
	disconnect_session()
	_enet = ENetMultiplayerPeer.new()
	if bind_ip != "*":
		_enet.set_bind_ip(bind_ip)
	var err := _enet.create_server(port, 1)
	if err != OK:
		_enet = null
		return {"ok": false, "error": "Failed to bind UDP port %d (code %d)." % [port, err]}

	multiplayer.multiplayer_peer = _enet
	mode = Mode.HOST
	local_player_idx = 0
	_match_active = false
	_result_recorded = false
	_peer_decks.clear()
	_client_peer_id = -1

	lobby = {
		"version": game_version,
		"room_name": room_name if room_name != "" else "Monsoon Table #01",
		"map_preset": map_preset,
		"deck_budget": budget,
		"clock_seconds": clock_sec,
		"all_access": all_access,
		"port": port,
		"players": {
			1: {
				"slot": 0,
				"name": str(ProfileStore.data.get("commander_name", "Host Commander")),
				"ready": false,
				"deck_name": "",
				"factions": [],
			}
		}
	}

	# Start LAN broadcast beacon
	_udp_broadcaster = PacketPeerUDP.new()
	_udp_broadcaster.set_broadcast_enabled(bind_ip == "*")
	_udp_broadcaster.set_dest_address("255.255.255.255" if bind_ip == "*" else bind_ip, LAN_DISCOVERY_PORT)

	network_status_changed.emit("HOSTING on UDP :%d (waiting for challenger...)" % port)
	lobby_updated.emit(lobby)
	return {"ok": true}


static func valid_game_port(port: int) -> bool:
	return port >= 1 and port <= 65535 and port != LAN_DISCOVERY_PORT


func join_lobby(host_ip: String, port: int = DEFAULT_PORT) -> Dictionary:
	if OS.has_feature("web"):
		return {"ok": false, "error": "P2P ENet requires the Desktop build. Launch Solo Skirmish to play right here in the Web demo!"}
	if not valid_game_port(port) or host_ip.strip_edges().is_empty():
		return {"ok": false, "error": "Enter the host address and game port."}
	disconnect_session()
	_enet = ENetMultiplayerPeer.new()
	var err := _enet.create_client(host_ip.strip_edges(), port)
	if err != OK:
		_enet = null
		return {"ok": false, "error": "Failed to connect to %s:%d (code %d)." % [host_ip, port, err]}

	multiplayer.multiplayer_peer = _enet
	mode = Mode.CLIENT
	lobby = {"port": port}
	local_player_idx = 1
	_match_active = false
	_result_recorded = false
	network_status_changed.emit("CONNECTING to %s:%d..." % [host_ip, port])
	return {"ok": true}


func disconnect_session() -> void:
	_order_pending = false
	_server_active = false
	NeuralClient.disconnect_client()
	stop_lan_scan()
	if _udp_broadcaster != null:
		_udp_broadcaster.close()
		_udp_broadcaster = null
	if _enet != null:
		_enet.close()
		_enet = null
	if multiplayer != null:
		multiplayer.multiplayer_peer = null
	mode = Mode.NONE
	engine = null
	tutorial = null
	_match_active = false
	_client_peer_id = -1
	_peer_decks.clear()
	lobby = {}
	_broadcast_timer = 0.0
	_clock_sync_timer = 0.0
	current_view = {}


func submit_lobby_ready(deck: Dictionary, player_name: String) -> void:
	if _match_active or lobby.get("players", {}).is_empty():
		return
	if mode == Mode.HOST:
		_server_receive_ready(1, deck, player_name)
	elif mode == Mode.CLIENT:
		var all_access := bool(lobby.get("all_access", false))
		var check := ProfileStore.validate_player_deck(deck, int(lobby["deck_budget"]), all_access)
		if not check["valid"]:
			action_rejected.emit(str(check["errors"][0]))
			return
		var copies := _ready_copy_counts(deck, all_access)
		if rpc_id(1, &"_rpc_submit_ready", deck, player_name, copies, game_version) != OK:
			action_rejected.emit("Could not send your Wardeck to the host.")


func _ready_copy_counts(deck: Dictionary, all_access: bool) -> Dictionary:
	# The host only needs confirmation of the copies used, including split
	# entries. Leave spare copies and cards outside this roster private.
	var copies := {}
	if all_access:
		return copies
	var hq_id := str(deck["hq_id"])
	copies[hq_id] = mini(1, ProfileStore.get_owned_count(hq_id))
	for entry in deck["cards"]:
		var cid := str(entry["id"])
		var needed := int(copies.get(cid, 0)) + int(entry["count"])
		copies[cid] = mini(needed, ProfileStore.get_owned_count(cid))
	return copies


func send_match_action(action: Dictionary) -> void:
	# A delayed double click must never become the player's *next* order.
	if current_view.get("phase") == "action" and action.get("type") != "FORFEIT":
		if _order_pending:
			return
		action = action.duplicate()
		action["order_id"] = action.get("order_id", current_view.order_id)
		_order_pending = mode == Mode.CLIENT
	if mode == Mode.SOLO:
		if engine == null:
			return
		if is_tutorial_active():
			var check := tutorial.validate_player_action(engine, action)
			if not bool(check.get("ok", true)):
				action_rejected.emit(str(check.get("error", "Follow the highlighted tutorial move.")))
				return
		var res := engine.execute_action(0, action)
		if not res["ok"]:
			action_rejected.emit(str(res.get("error", "Illegal action.")))
			return
		if is_tutorial_active():
			tutorial.on_action_executed(engine, 0, action)
		_push_views_to_all()
	elif mode == Mode.HOST:
		_server_execute_action(1, action)
	elif mode == Mode.CLIENT:
		if rpc_id(1, "_rpc_request_action", action) != OK:
			_order_pending = false
			action_rejected.emit("Could not send your order to the host.")


# ------------------------------------------------------------------------------
# ENet SIGNALS & RPC HANDLERS
# ------------------------------------------------------------------------------

func _on_peer_connected(id: int) -> void:
	if mode != Mode.HOST:
		return
	if _client_peer_id != -1 or _match_active:
		# Room full
		multiplayer.multiplayer_peer.disconnect_peer(id)
		return
	_client_peer_id = id
	lobby["players"][id] = {
		"slot": 1,
		"name": "Challenger",
		"ready": false,
		"deck_name": "",
		"factions": [],
	}
	network_status_changed.emit("CHALLENGER CONNECTED (Peer %d)" % id)
	_rpc_sync_lobby.rpc(lobby)


func _on_peer_disconnected(id: int) -> void:
	if mode == Mode.HOST:
		if id == _client_peer_id:
			_client_peer_id = -1
			lobby["players"].erase(id)
			_peer_decks.erase(id)
			if _match_active:
				var finished: bool = current_view.get("phase", "") == "game_over"
				disconnect_session()
				if not finished:
					peer_disconnected_notice.emit("Challenger disconnected from the match.")
			else:
				network_status_changed.emit("Challenger left lobby. Waiting...")
				lobby_updated.emit(lobby)


func _on_connected_to_server() -> void:
	network_status_changed.emit("CONNECTED TO HOST — Select your Wardeck and lock READY.")


func _on_connection_failed() -> void:
	var port := int(lobby.get("port", DEFAULT_PORT))
	disconnect_session()
	network_status_changed.emit("CONNECTION FAILED — Check Host IP / UDP port %d." % port)


func _on_server_disconnected() -> void:
	var was_active := _match_active
	var finished: bool = current_view.get("phase", "") == "game_over"
	disconnect_session()
	if was_active and not finished:
		peer_disconnected_notice.emit("Host disconnected. Match closed.")
	elif not was_active:
		network_status_changed.emit("Disconnected from Host.")


@rpc("any_peer", "reliable")
func _rpc_submit_ready(deck: Dictionary, player_name: String, copies: Dictionary, version := "") -> void:
	if mode != Mode.HOST:
		return
	var sender := multiplayer.get_remote_sender_id()
	if version != game_version:
		_rpc_action_rejected.rpc_id(sender, "Version mismatch. Join with Jade Monsoon %s." % game_version)
		return
	_server_receive_ready(sender, deck, player_name, copies)


func _server_receive_ready(peer_id: int, deck: Dictionary, player_name: String, copies: Dictionary = {}) -> void:
	if _match_active or not lobby["players"].has(peer_id) or lobby["players"][peer_id]["ready"]:
		return
	var budget := int(lobby["deck_budget"])
	var owned: Dictionary = ProfileStore.data["owned_cards"] if peer_id == 1 else copies
	var val := WardeckValidator.validate(deck, CardDB, budget, owned, not bool(lobby.get("all_access", false)))
	if not val["valid"]:
		var msg := "Wardeck rejected · " + str(val["errors"][0])
		if peer_id == 1:
			action_rejected.emit(msg)
		else:
			_rpc_action_rejected.rpc_id(peer_id, msg)
		return

	_peer_decks[peer_id] = deck.duplicate(true)
	lobby["players"][peer_id]["name"] = player_name if player_name != "" else "Commander"
	lobby["players"][peer_id]["ready"] = true
	lobby["players"][peer_id]["deck_name"] = str(deck.get("name", "Custom Wardeck"))
	lobby["players"][peer_id]["factions"] = deck.get("factions", []).duplicate()
	_rpc_sync_lobby.rpc(lobby)

	# If both Host (1) and Client are ready, launch the authoritative match!
	if _client_peer_id != -1 and lobby["players"].has(1) and lobby["players"].has(_client_peer_id):
		if bool(lobby["players"][1]["ready"]) and bool(lobby["players"][_client_peer_id]["ready"]):
			_start_p2p_match()


func _start_p2p_match() -> void:
	engine = MatchEngine.new()
	var res := engine.init_match({
		"map_preset": str(lobby["map_preset"]),
		"seed": Time.get_unix_time_from_system(),
		"deck_budget": int(lobby["deck_budget"]),
		"clock_seconds": float(lobby["clock_seconds"]),
		"player_names": [
			str(lobby["players"][1]["name"]),
			str(lobby["players"][_client_peer_id]["name"]),
		],
		"decks": [_peer_decks[1], _peer_decks[_client_peer_id]],
		"validate_decks": true,
	}, CardDB)

	if not res["ok"]:
		action_rejected.emit(str(res.get("error", "Failed to start match.")))
		return

	_match_active = true
	_result_recorded = false
	var v0 := engine.get_view_for_player(0)
	var v1 := engine.get_view_for_player(1)
	current_view = v0
	_rpc_match_started.rpc_id(_client_peer_id, v1)
	match_started.emit(v0)


@rpc("any_peer", "reliable")
func _rpc_request_action(action: Dictionary) -> void:
	if mode != Mode.HOST:
		return
	var sender := multiplayer.get_remote_sender_id()
	_server_execute_action(sender, action)


func _server_execute_action(peer_id: int, action: Dictionary) -> void:
	if engine == null or not _match_active:
		return
	var pidx := 0 if peer_id == 1 else (1 if peer_id == _client_peer_id else -1)
	if pidx < 0:
		return
	var res := engine.execute_action(pidx, action)
	if not res["ok"]:
		var err_msg := str(res.get("error", "Illegal action."))
		if peer_id == 1:
			action_rejected.emit(err_msg)
		else:
			_rpc_action_rejected.rpc_id(peer_id, err_msg)
		return
	_push_views_to_all()


func _push_views_to_all() -> void:
	if engine == null:
		return
	var v0 := engine.get_view_for_player(0)
	if mode == Mode.SOLO and tutorial == null and v0.phase == "game_over" \
			and solo_ai == SoloAI.NEURAL and solo_personality == DistilledAI.Personality.RANDOM and _student.is_available():
		v0["revealed_personality"] = DistilledAI.Personality.find_key(_student.personality)
	current_view = v0
	if mode == Mode.HOST and _client_peer_id != -1:
		var v1 := engine.get_view_for_player(1)
		_rpc_view_updated.rpc_id(_client_peer_id, v1)
	view_updated.emit(v0)


func _sync_clocks() -> void:
	if engine == null:
		return
	var c0 := float(engine.state["players"][0]["clock_seconds"])
	var c1 := float(engine.state["players"][1]["clock_seconds"])
	if not current_view.is_empty():
		current_view["players"][0]["clock_seconds"] = c0
		current_view["players"][1]["clock_seconds"] = c1
	if mode == Mode.HOST and _client_peer_id != -1:
		_rpc_sync_clocks.rpc_id(_client_peer_id, c0, c1)


@rpc("authority", "call_local", "reliable")
func _rpc_sync_lobby(new_lobby: Dictionary) -> void:
	# A direct IP connection can bypass the LAN beacon's version filter.
	if mode == Mode.CLIENT and new_lobby.get("version") != game_version:
		disconnect_session()
		network_status_changed.emit("Version mismatch. Both players need Jade Monsoon %s." % game_version)
		return
	lobby = new_lobby
	lobby_updated.emit(lobby)


@rpc("authority", "reliable")
func _rpc_match_started(view: Dictionary) -> void:
	_match_active = true
	_result_recorded = false
	current_view = view
	match_started.emit(view)


@rpc("authority", "reliable")
func _rpc_view_updated(view: Dictionary) -> void:
	_order_pending = false
	current_view = view
	view_updated.emit(view)


@rpc("authority", "reliable")
func _rpc_sync_clocks(c0: float, c1: float) -> void:
	if not current_view.is_empty() and current_view.has("players"):
		current_view["players"][0]["clock_seconds"] = c0
		current_view["players"][1]["clock_seconds"] = c1


@rpc("authority", "reliable")
func _rpc_action_rejected(msg: String) -> void:
	_order_pending = false
	action_rejected.emit(msg)


func claim_match_rewards_once() -> Dictionary:
	if _result_recorded or current_view.is_empty() or current_view.get("phase", "") != "game_over":
		return {}
	_result_recorded = true
	if tutorial != null:
		if not tutorial.completed or int(current_view.get("winner", -1)) != local_player_idx:
			return {}
		return ProfileStore.claim_tutorial_reward(str(tutorial.script_data.get("id", "boot_camp_01")))
	if engine != null and (mode == Mode.SOLO or mode == Mode.HOST):
		return ProfileStore.record_match_result(engine.build_match_summary(local_player_idx))
	# Client fallback summary from sanitized view
	var p: Dictionary = current_view["players"][local_player_idx]
	return ProfileStore.record_match_result({
		"won": int(current_view["winner"]) == local_player_idx,
		"win_type": str(current_view.get("win_type", "")),
		"win_reason": str(current_view.get("win_reason", "")),
		"rounds": int(current_view.get("round", 1)),
		"vp": int(p.get("vp", 0)),
		"coalition_size": p.get("factions", []).size(),
		"factions": p.get("factions", []),
		"stats": p.get("stats", {}),
	})
