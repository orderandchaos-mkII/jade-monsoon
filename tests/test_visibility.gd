extends SceneTree

## Regression checks for the actual peer payload, clocks and shared deployment rules.
## godot --headless --path . --script tests/test_visibility.gd

var _db: Node
var _passed := 0
var _failed := 0


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	_db = root.get_node("CardDB")
	_db.ensure_loaded()
	_test_bids()
	_test_orders()
	_test_battle_order()
	_test_visibility_history()
	_test_move_rejection()
	_test_hidden_targets()
	_test_collector_scouting()
	_test_simulation_sight()
	_test_supply()
	_test_stealth_and_covert()
	_test_battles()
	_test_shared_rules()
	_test_deployment()
	_test_forward_deployments()
	_test_counter_deployments()
	_test_raider_movement()
	_test_landing_networks()
	_test_support_orders()
	_test_counter_gear()
	_test_silo_and_stealth()
	_test_ai_policy()
	_test_artillery_choice()
	_test_joint_return_fire()
	_test_private_discard()
	_test_hero_abilities()
	_test_combat_cards()
	_test_card_strikes()
	_test_range_shields()
	_test_recovery()
	print("Visibility and rules: %d passed, %d failed" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _check(ok: bool, label: String) -> void:
	if ok:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL: ", label)


func _game(active: int = -1, order_phase := "operations") -> MatchEngine:
	var game := MatchEngine.new()
	var config := {"decks": [_db.starter_decks[0], _db.starter_decks[2]], "seed": 123, "clock_seconds": 10}
	var result := game.init_match(config, _db)
	_check(result["ok"], "Fixture starts")
	for tile in game.state.map.tiles.values():
		tile.terrain = "clearing"
		tile.enclave = {}
	if active >= 0:
		game.state.phase = "action"
		game.state.active_player = active
		game.state.order_phase = order_phase
		game.state.players[active].resources = {"manpower": 9, "alloy": 9, "juice": 9, "resin": 9}
	return game


func _play(game: MatchEngine, who: int, action: Dictionary) -> void:
	var result := game.execute_action(who, action)
	_check(result["ok"], "%s: %s" % [action["type"], result.get("error", "")])


func _place(game: MatchEngine, who: int, key: String, card_id: String) -> String:
	var army_id := "army_%d" % game._alloc_uid()
	var pos := HexMath.parse_key(key)
	var unit := game._instantiate_entity(_db.get_card(card_id), who)
	game.state.armies[army_id] = {
		"id": army_id, "owner": who, "x": pos.x, "y": pos.y,
		"units": [unit], "hero": {}, "cargo": [], "moved_this_round": false,
		"stealthed": unit.get("stealth", 0) > 0, "committed_to": "",
	}
	return army_id


func _history(view: Dictionary) -> String:
	return JSON.stringify([view.log, view.recent_events])


func _test_orders() -> void:
	# A pass is always legal. No Actions must ignore only that single option.
	var game := _game(0)
	var me: Dictionary = game.state.players[0]
	me.hand = [_db.get_card("riv_event_chaff")]
	me.deck = []
	var idle := game.get_view_for_player(0)
	_check(not idle.order_options.can_act and idle.order_options.cards.is_empty(), "Combat reactions do not hold Operations open")
	_check(not game.get_view_for_player(1).has("order_options"), "The waiting player cannot see their opponent's options")
	me.deck = [_db.get_card("riv_grunts")]
	_check(game.get_view_for_player(0).order_options.verbs.keys() == ["DRAW_CARD"], "An extra draw alone prevents an automatic pass")
	me.drew_this_round = true
	me.hand = [_db.get_card("riv_event_airdrop")]
	me.resources.alloy = 0
	_check(not game.get_view_for_player(0).order_options.can_act, "An unaffordable supply drop is not playable")
	me.resources.alloy = 1
	var ready := game.get_view_for_player(0)
	_check(ready.order_options.cards.has("riv_event_airdrop") and ready.order_options.verbs.keys() == ["PLAY_SUPPLY_DROP"],
		"A supply drop counts even without an army on the board")
	me.hand = [_db.get_card("merc_event_smoke")]
	me.resources.alloy = 9
	_check(game.get_view_for_player(0).order_options.verbs.keys() == ["SMOKE_HEX"], "Smoke Cover counts on open terrain")
	me.hand.clear()

	var carrier := _place(game, 0, "3,4", "riv_amtrac_apc")
	game.state.armies[carrier].moved_this_round = true
	game.state.armies[carrier].cargo = [game._instantiate_entity(_db.get_card("riv_grunts"), 0)]
	_check(game.get_view_for_player(0).order_options.verbs.keys() == ["UNLOAD_CARGO"], "A moved carrier with cargo still has an order")
	game.state.armies.clear()
	var agent := _place(game, 0, "3,4", "kur_ghost")
	game.state.armies[agent].moved_this_round = true
	_check(game.get_view_for_player(0).order_options.verbs.keys() == ["TOGGLE_STEALTH"], "Breaking stealth counts even when the AI would stay hidden")
	game.state.armies.clear()
	var battery := _place(game, 0, "3,4", "sol_howitzer")
	game.state.armies[battery].moved_this_round = true
	_check(game.get_view_for_player(0).order_options.verbs.keys() == ["SMOKE_HEX"], "A smoke shell counts with no visible enemy")
	game.state.armies.clear()
	var monitor := _place(game, 0, "3,4", "riv_river_monitor")
	game.state.armies[monitor].moved_this_round = true
	_check(game.get_view_for_player(0).order_options.armies[monitor].has("DEFOLIATE_HEX"), "A moved army can expose stealth on open terrain")
	var burn := {"type": "DEFOLIATE_HEX", "army_id": monitor, "target_key": "4,4"}
	_play(game, 0, burn)
	_play(game, 1, {"type": "PASS"})
	_check(not game.get_view_for_player(0).order_options.verbs.has("DEFOLIATE_HEX") and not game.execute_action(0, burn).ok,
		"Defoliate cannot repeat after an opposing pass")
	var ops := ObservationBuilder.build_observation(game, 0, false)
	_check(ops.global_vec[10] == 1.0 and ops.global_vec[11] == 0.0 and ops.global_vec[13] == 1.0,
		"Neural observations identify Operations and the opponent's pass")
	_play(game, 0, {"type": "PASS"})
	var attacks := ObservationBuilder.build_observation(game, 1, false)
	_check(attacks.global_vec[10] == 0.0 and attacks.global_vec[11] == 1.0 and attacks.global_vec[13] == 0.0,
		"Neural observations reset the pass flag in Attacks")
	_check(not game.get_view_for_player(1).order_options.can_act and SkirmishAI.choose_next_action(game, 1).type == "PASS",
		"Cards, income and noncombat orders do not prevent passing in Attacks")


func _test_battle_order() -> void:
	var game := _game(0, "attacks")
	for player in game.state.players:
		player.hand.clear()
	for y in [1, 4, 7]:
		var attacker := _place(game, 0, "6,%d" % y, "riv_grunts")
		var target := "7,%d" % y
		_place(game, 1, target, "sol_fusiliers")
		_check(game.get_view_for_player(0).order_options.armies[attacker].has("STAGE_ATTACK"), "A visible army is a legal attack")
		_play(game, 0, {"type": "STAGE_ATTACK", "army_id": attacker, "target_key": target})
		_play(game, 1, {"type": "PASS"})
	_play(game, 0, {"type": "PASS"})
	_check(game.state.phase == "combat_order" and game.state.active_player == 1, "First passer chooses the first battle")
	var pick := {"type": "CHOOSE_BATTLE", "target_key": "7,4"}
	_check(not game.execute_action(0, pick).ok, "An attacker cannot preempt the defender's pick")
	_play(game, 1, pick)
	_check(game.state.combat.target_key == "7,4", "The chosen battle opens first")
	for i in range(6):
		if game.state.phase != "combat_priority":
			break
		var c: Dictionary = game.state.combat
		_play(game, c.attacker_idx if c.awaiting_priority == "attacker" else c.defender_idx, {"type": "COMBAT_RESPONSE", "choice": "pass"})
	_play(game, 1, {"type": "CONTINUE_COMBAT"})
	_check(game.state.phase == "combat_order" and game.state.active_player == 0 and game.state.contested_battles.size() == 2,
		"Battle selection alternates regardless of who acknowledges the result")


func _test_bids() -> void:
	var game := _game()
	var players: Array = game.state.players
	players[0].spy_intel_rounds = 2
	var initial := int(players[1].resources.alloy)
	game.tick_clock(2.0)
	_check(players[0].clock_seconds == 8 and players[1].clock_seconds == 8, "Both uncommitted clocks tick")
	_play(game, 1, {"type": "BID_INITIATIVE", "bid": {"alloy": 1}})
	game.tick_clock(3.0)
	var view := game.get_view_for_player(0)
	_check(players[0].clock_seconds == 5 and players[1].clock_seconds == 8, "Submitted bidder stops spending time")
	_check(view.initiative.bids.is_empty() and view.players[1].resources.alloy == initial, "Wiretap cannot infer sealed bid")
	_check(view.players[1].hand.size() == 6 and not view.players[1].has("deck"), "Wiretap still reveals current hand only")
	_play(game, 0, {"type": "BID_INITIATIVE", "bid": {}})
	_check(players[1].resources.alloy == initial - 1, "Resolving bids spends resources once")
	_check(not game.get_view_for_player(0).initiative.bids.has(1), "Published rolls do not disclose resource mix")
	game = _game()
	_play(game, 0, {"type": "BID_INITIATIVE", "bid": {"manpower": 1}})
	game.tick_clock(120.0)
	_check(game.state.win_type == "clock" and game.state.winner == 0, "Unsubmitted bidder times out")
	_check(game.state.players[1].clock_seconds == 0 and game.state.players[0].clock_seconds == 10, "No negative clock")
	_check(game.get_view_for_player(1).initiative.bids.is_empty(), "Timeout does not unseal the submitted bid")
	game = _game()
	game.state.tutorial_mode = true
	game.tick_clock(120.0)
	_check(game.state.players[0].clock_seconds == 10 and game.state.players[1].clock_seconds == 10, "Tutorial clocks frozen")
	game.state.tutorial_mode = false
	game.state.players[1].clock_seconds = 4
	game.tick_clock(120.0)
	_check(game.state.winner == 0 and game.state.players[0].clock_seconds == 6, "Long frame ends at first expiry")


func _test_visibility_history() -> void:
	var game := _game(1)
	game.state.players[1].hand = [_db.get_card("myc_blight_hulk")]
	_play(game, 1, {"type": "DEPLOY_CARD", "card_index": 0, "target_key": "11,4"})
	var aid := game._find_army_at("11,4", 1)
	var view := game.get_view_for_player(0)
	_check(view.armies.is_empty() and view.recent_events.back().type == "fog_activity", "Hidden deployment sends a ping only")
	_check(not _history(view).contains("Coral-Shell Brute") and not _history(view).contains("11,4"), "No hidden deployment log")
	_check(_history(game.get_view_for_player(1)).contains("Coral-Shell Brute"), "Owner retains deployment details")
	_play(game, 0, {"type": "PASS"})
	var scout := _place(game, 0, "8,4", "riv_gunboat")
	_play(game, 1, {"type": "MOVE_ARMY", "army_id": aid, "target_key": "10,4"})
	view = game.get_view_for_player(0)
	_check(view.armies.has(aid) and not _history(view).contains("11,4"), "Visible arrival does not expose origin")
	_play(game, 0, {"type": "PASS"})
	game.state.armies[aid].moved_this_round = false
	_play(game, 1, {"type": "MOVE_ARMY", "army_id": aid, "target_key": "9,4"})
	game._refresh_explored(0)
	game.state.armies.erase(scout)
	game.state.map.tiles["9,4"].terrain = "spore"
	game.state.map.tiles["9,4"].smoke = {"rounds": 1}
	view = game.get_view_for_player(0)
	_check(view.map.tiles["9,4"].terrain == "clearing" and view.map.tiles["9,4"].smoke.is_empty(), "Explored ground has no live hidden terrain updates")
	_check(view.recent_events.back().type == "move" and _history(view).contains("Coral-Shell Brute"), "Seen actions stay in history after losing sight")
	game.state.reveal_all = true
	_check(not _history(game.get_view_for_player(0)).contains("11,4"), "Later reveal cannot reconstruct hidden history")
	_play(game, 0, {"type": "PASS"})
	game.state.armies[aid].moved_this_round = false
	_play(game, 1, {"type": "MOVE_ARMY", "army_id": aid, "target_key": "10,4"})
	_check(game.get_view_for_player(0).recent_events.back().type == "move", "Revealed training actions are shared")


func _test_move_rejection() -> void:
	var game := _game(0)
	var mover := _place(game, 0, "2,4", "riv_grunts")
	var move := {"type": "MOVE_ARMY", "army_id": mover, "target_key": "9,4"}
	var empty := game.execute_action(0, move)
	var contact := _place(game, 1, "9,4", "riv_grunts")
	_check(not game.get_view_for_player(0).armies.has(contact), "Distant destination is hidden")
	var occupied := game.execute_action(0, move)
	_check(not empty.ok and occupied == empty, "Movement errors keep unseen occupants hidden")
	game.state.armies[contact].x = 3
	move.target_key = "3,4"
	_check(not game.execute_action(0, move).ok and game.state.armies[mover].x == 2,
		"Movement cannot enter a nearby enemy position")


func _test_hidden_targets() -> void:
	var game := _game(0)
	var me: Dictionary = game.state.players[0]
	me.hand = [_db.get_card("riv_grunts"), _db.get_card("merc_event_smoke")]
	var key := "9,4"
	var tile: Dictionary = game.state.map.tiles[key]
	var deploy := {"type": "DEPLOY_CARD", "card_index": 0, "target_key": key}
	var bribe := {"type": "BRIBE_ENCLAVE", "target_key": key}
	var smoke := {"type": "SMOKE_HEX", "card_index": 1, "target_key": key}
	var empty := game.execute_action(0, deploy)
	var no_enclave := game.execute_action(0, bribe)
	var no_smoke := game.execute_action(0, smoke)
	var enemy := _place(game, 1, key, "riv_grunts")
	_check(not empty.ok and game.execute_action(0, deploy) == empty, "Invalid deployment conceals unseen troops")
	game.state.armies.erase(enemy)
	tile.enclave = MapGenerator.NEUTRAL_ENCLAVES[0].duplicate(true)
	_check(not no_enclave.ok and game.execute_action(0, bribe) == no_enclave
		and game.execute_action(0, deploy) == empty, "A distant order cannot identify a hidden enclave")
	tile.enclave = {}
	tile.smoke = {"owner": 1, "expires_round": game.state.round}
	_check(not no_smoke.ok and game.execute_action(0, smoke) == no_smoke, "Unexplored smoke stays hidden")
	tile.smoke = {}
	var aid := _place(game, 0, "7,4", "kur_ghost")
	var facility := game._instantiate_entity(_db.get_card("myc_lab"), 1)
	facility.stealth = 10
	for op in ["spy", "sabotage"]:
		var order := {"type": "COVERT_OP", "op": op, "army_id": aid, "target_key": key}
		var missing := game.execute_action(0, order)
		tile.facility = facility
		_check(not missing.ok and game.execute_action(0, order) == missing, "Hidden facility stays private on " + op)
		tile.facility = {}


func _test_collector_scouting() -> void:
	for seat in [0, 1]:
		var game := _game(seat)
		var me: Dictionary = game.state.players[seat]
		me.hand = [_db.get_card("sol_collector")]
		me.drew_this_round = true
		var tiles: Dictionary = game.state.map.tiles
		for tile in tiles.values():
			tile.resource = {}
		# Aurelia supplies one hex beyond its vision. Groves are marked from
		# orbit, but even their resource node must first be surveyed.
		tiles[me.hq_key].facility = game._instantiate_entity(_db.get_card("sol_hq"), seat)
		var key := "6,4"
		me.explored.erase(key)
		var build := {"type": "DEPLOY_CARD", "card_index": 0, "target_key": key}
		var empty := game.execute_action(seat, build)
		tiles[key].resource = {"type": "resin", "yield": 2}
		var view := game.get_view_for_player(seat)
		_check(game.compute_supplied_hexes(seat).has(key) and view.map.tiles[key].fog == "unexplored"
			and not view.order_options.cards.has("sol_collector"), "An unseen node cannot light up the collector card")
		_check(not ActionEnumerator.enumerate(game, seat).actions.has(build)
			and SkirmishAI.choose_next_action(game, seat) != build, "Neither AI locates an undiscovered node")
		_check(not empty.ok and empty == game.execute_action(seat, build), "Blind building cannot reveal a node")
		var army := _place(game, seat, key, "riv_grunts")
		_check(ActionEnumerator.enumerate(game, seat).actions.has(build), "A new sighting immediately enables construction")
		game._refresh_explored(seat)
		game.state.armies.erase(army)
		view = game.get_view_for_player(seat)
		_check(view.map.tiles[key].fog == "explored" and view.order_options.cards.has("sol_collector")
			and ActionEnumerator.enumerate(game, seat).actions.has(build) and SkirmishAI.choose_next_action(game, seat) == build,
			"A surveyed resource stays available under fog")
		_play(game, seat, build)


func _test_simulation_sight() -> void:
	var game := _game(0)
	var own := game.get_view_for_player(0, false)
	var orders := FogOfWar.project_for_player(game.state, 0, false, true)
	_check(own.map == orders.map and own.visible_keys == orders.visible_keys and own.armies == orders.armies,
		"The heuristic sees exactly the same board and contacts as the player")
	_check(not orders.players[0].has("deck") and not orders.players[1].has("hand")
		and not orders.players[1].has("resources"), "The order projection omits private player data")
	_check(own.supplied_keys == game.compute_supplied_hexes(0), "AI supply matches a fresh calculation")
	_check(not game.get_view_for_player(0).has("supplied_keys"), "Supply cache stays out of network views")
	_check(game.compute_supplied_hexes(1, own) == game.compute_supplied_hexes(1), "Supply never crosses seats")
	for tile in game.state.map.tiles.values():
		tile.facility = {}
	var scout := _place(game, 0, "4,4", "riv_grunts")
	var enemy := _place(game, 1, "7,4", "riv_grunts")
	var unit: Dictionary = game.state.armies[scout].units[0]
	unit.recon = 4
	unit.abilities = []
	game.state.armies[enemy].stealthed = false
	var baseline := game.state.duplicate()
	game.state["_sight_cache"] = FogOfWar.SightCache.new()
	var clear := FogOfWar.compute_visibility(game.state, 0)
	_check(clear == FogOfWar.compute_visibility(baseline, 0) and clear.detected_armies.has(enemy),
		"Simulations see the same contacts as normal play")
	clear.visible.clear()
	_check(FogOfWar.compute_visibility(game.state, 0).visible["7,4"] == 3, "Sight results are independent")
	var blocker: Dictionary = game.state.map.tiles["5,4"]
	blocker.smoke = {"owner": 1, "expires_round": 1}
	_check(not FogOfWar.compute_visibility(game.state, 0).detected_armies.has(enemy), "Smoke blocks cached rays")
	unit.abilities = ["radar_array"]
	_check(FogOfWar.compute_visibility(game.state, 0).detected_armies.has(enemy), "Radar sees through smoke")
	game.state.weather = "ion_storm"
	_check(not FogOfWar.compute_visibility(game.state, 0).detected_armies.has(enemy), "Ion storms disable radar")
	blocker.smoke = {}
	_check(FogOfWar.compute_visibility(game.state, 0).detected_armies.has(enemy), "Cleared smoke restores sight")
	blocker.terrain = "ridge"
	_check(not FogOfWar.compute_visibility(game.state, 0).detected_armies.has(enemy), "New ridges block sight")
	blocker.terrain = "clearing"
	game.state.map.tiles["7,4"].terrain = "canopy"
	_check(FogOfWar.compute_visibility(game.state, 0).visible["7,4"] == 2, "Canopy affects recon strength")
	game.state.armies[enemy].stealthed = true
	game.state.armies[enemy].units[0].stealth = 5
	_check(not FogOfWar.compute_visibility(game.state, 0).detected_armies.has(enemy), "Detection uses live stealth")
	game.state.armies[enemy].x = 5
	_check(FogOfWar.compute_visibility(game.state, 0).detected_armies.has(enemy), "Close detection uses current positions")


func _test_supply() -> void:
	var game := _game(0)
	var board: Dictionary = game.state.map
	for tile in board.tiles.values():
		tile.facility = {}
	board.tiles["0,0"].facility = {"owner": 0, "supply_range": 2}
	board.tiles["1,0"].facility = {"owner": 1, "supply_range": 1}
	board.tiles["2,0"].facility = {"owner": 0, "supply_range": 2}
	board.tiles["5,4"].facility = {"owner": 0, "supply_range": 1, "disabled_rounds": 1}
	var carrier := _place(game, 1, "12,8", "riv_grunts")
	var army: Dictionary = game.state.armies[carrier]
	army.units[0].supply_range = 1
	army.hero = {"supply_range": 2}
	var expected: Array[Dictionary] = [{}, {}]
	for source in [[0, "0,0", 2], [1, "1,0", 1], [0, "2,0", 2], [1, "12,8", 2]]:
		for pos in HexMath.hexes_in_radius(HexMath.parse_key(source[1]), source[2], board.width, board.height):
			expected[source[0]][HexMath.key(pos)] = true
	var supplies := MatchEngine.supply_by_player(game.state)
	for side in [0, 1]:
		_check(supplies[side].keys() == expected[side].keys() and supplies[side] == game.compute_supplied_hexes(side),
			"Supply overlaps preserve order for both seats, including heroes and map edges")
	supplies[0].clear()
	_check(supplies[1] == expected[1] and game.compute_supplied_hexes(0) == expected[0],
		"Editing a result cannot affect shared geometry or the other seat")
	board.tiles["5,4"].facility.disabled_rounds = 0
	army.x = 6
	supplies = MatchEngine.supply_by_player(game.state)
	_check(supplies[0].has("5,4") and supplies[1].has("6,8") and not supplies[1].has("12,8"),
		"Supply follows movement and facility repairs")
	_check(game.compute_supplied_hexes(-1).is_empty(), "An invalid seat cannot read the second player's supply")


func _test_stealth_and_covert() -> void:
	var game := _game(1)
	_place(game, 0, "9,4", "riv_gunboat")
	game.state.map.tiles["11,4"].terrain = "canopy"
	game.state.players[1].hand = [_db.get_card("kur_ghost")]
	_play(game, 1, {"type": "DEPLOY_CARD", "card_index": 0, "target_key": "11,4"})
	var aid := game._find_army_at("11,4", 1)
	var view := game.get_view_for_player(0)
	_play(game, 0, {"type": "PASS"})
	_check(view.visible_keys.has("11,4") and not view.armies.has(aid), "Visible ground does not reveal stealth")
	_play(game, 1, {"type": "MOVE_ARMY", "army_id": aid, "target_key": "10,4"})
	view = game.get_view_for_player(0)
	_check(view.armies.has(aid) and not _history(view).contains("Midnight Wiretappers"), "New detection cannot identify previous stealth actions")
	game = _game(1)
	aid = _place(game, 1, "3,4", "kur_ghost")
	_play(game, 1, {"type": "COVERT_OP", "army_id": aid, "target_key": "1,4", "op": "spy"})
	_check(not _history(game.get_view_for_player(0)).contains("SPY") and _history(game.get_view_for_player(1)).contains("SPY"), "Only operative receives wiretap history")


func _test_battles() -> void:
	var game := _game(0, "attacks")
	game.state.map.tiles["6,4"].enclave = MapGenerator.NEUTRAL_ENCLAVES[0].duplicate(true)
	for source in ["5,4", "7,4", "5,3", "7,3"]:
		var who := int(game.state.active_player)
		var squad := _place(game, who, source, "riv_grunts")
		_play(game, who, {"type": "STAGE_ATTACK", "army_id": squad, "target_key": "6,4"})
	for who in [0, 1]:
		var known: Array = game.get_view_for_player(who).contested_battles
		_check(known.size() == 1 and known[0].attacker_idx == who and known[0].attacker_army_ids.size() == 2,
			"Attacks from each side on the same enclave join the correct private engagement")
	game = _game(1, "attacks")
	for y in [4, 5]:
		var key := "10,%d" % y
		game.state.map.tiles[key].enclave = MapGenerator.NEUTRAL_ENCLAVES[0].duplicate(true)
		var aid := _place(game, 1, "11,%d" % y, "sol_fusiliers")
		_play(game, 1, {"type": "STAGE_ATTACK", "army_id": aid, "target_key": key})
		_play(game, 0, {"type": "PASS"})
	var view := game.get_view_for_player(0)
	_check(view.contested_battles.is_empty() and not _history(view).contains("10,4"), "Private enclave staging has no exposed target")
	game._enter_combat_phase_or_upkeep()
	view = game.get_view_for_player(0)
	_check(view.phase == "combat_order" and view.active_player == 1 and view.contested_battles.is_empty(),
		"Only the involved player chooses between private engagements")
	var choose := {"type": "CHOOSE_BATTLE", "battle_index": 0}
	_check(not game.execute_action(0, choose).ok, "Uninvolved player cannot choose a hidden battle")
	_play(game, 1, choose)
	view = game.get_view_for_player(0)
	_check(not _history(view).contains("10,4") and not game.get_view_for_player(1).combat.is_empty(), "Neutral battle report is private")
	game = _game(1, "attacks")
	var attacker := _place(game, 1, "8,4", "kur_ghost")
	game.state.armies[attacker].units[0].stealth = 9
	_place(game, 0, "7,4", "riv_gunboat")
	_play(game, 1, {"type": "STAGE_ATTACK", "army_id": attacker, "target_key": "7,4"})
	view = game.get_view_for_player(0)
	_check(view.contested_battles.size() == 1 and view.contested_battles[0].from_keys.is_empty(), "Defender sees contested hex only")
	_check(not view.armies.has(attacker) and not _history(view).contains("8,4"), "Staging cannot promote an unseen attacker")
	game._enter_combat_phase_or_upkeep()
	view = game.get_view_for_player(0)
	_check(view.combat.target_key == "7,4" and view.combat.from_key == "", "Defender receives combat with no hidden retreat coordinates")
	CombatResolver._place_overflow_units_1upt(game.state, [_db.get_card("myc_blight_hulk")], 1, "11,4", game.state.combat)
	view = game.get_view_for_player(0)
	_check(not JSON.stringify(view.combat).contains("Coral-Shell Brute"), "Battle reports hide off-screen reinforcements")
	_check(JSON.stringify(game.get_view_for_player(1).combat.phase_log).contains("Coral-Shell Brute"), "Owner sees reinforcement report")


func _test_shared_rules() -> void:
	var game := _game(0)
	var tiles: Dictionary = game.state.map.tiles
	var card: Dictionary = _db.get_card("sol_drop_lancers")
	game.state.players[0].hand = [card]
	tiles["7,4"].facility = game._instantiate_entity(_db.get_card("sol_airbase"), 0)
	var view := game.get_view_for_player(0)
	_check(MatchEngine.orbital_drop_targets(view, 0, card).has("10,4"), "Airbase extends range beyond seven hexes from HQ")
	_check(not MatchEngine.orbital_drop_targets(view, 0, card).has("12,8"), "Drops require vision")
	tiles["7,4"].facility.disabled_rounds = 1
	_check(not MatchEngine.orbital_drop_targets(game.state, 0, card).has("10,4"), "Disabled airbase grants no drop range")
	tiles["7,4"].facility.disabled_rounds = 0
	game.state.weather = "ion_storm"
	_check(MatchEngine.orbital_drop_targets(game.state, 0, card).is_empty(), "Ion storm blocks orbital drops")
	game.state.weather = ""
	var actions: Array = ActionEnumerator.enumerate(game, 0).actions
	_check(actions.any(func(a): return a.type == "DEPLOY_CARD" and a.target_key == "10,4"), "AI can use the same forward drop")
	_play(game, 0, {"type": "DEPLOY_CARD", "card_index": 0, "target_key": "10,4"})
	_play(game, 1, {"type": "PASS"})
	tiles["1,4"].facility = game._instantiate_entity(_db.get_card("sol_hq_bastion"), 0)
	game.state.players[0].deck = [_db.get_card("sol_event_drop_pod")]
	_check(MatchEngine.has_tactic_doctrine(game.get_view_for_player(0), 0), "Bastion provides tactic doctrine")
	_play(game, 0, {"type": "DEVELOP_TACTIC"})
	_check(not _history(game.get_view_for_player(1)).contains("develops"), "Developed hand card remains private")
	tiles["1,4"].facility.disabled_rounds = 1
	_check(not MatchEngine.has_tactic_doctrine(game.state, 0), "Disabled doctrine source does not count")


func _test_forward_deployments() -> void:
	var card: Dictionary = _db.get_card("riv_grunts")
	for seat in [0, 1]:
		var game := _game(seat)
		var hq_key: String = game.state.players[seat].hq_key
		var hq := HexMath.parse_key(hq_key)
		var forward := Vector2i.RIGHT if seat == 0 else Vector2i.LEFT
		_place(game, seat, hq_key, "riv_grunts")
		var supply := game.compute_supplied_hexes(seat)
		var plan := MatchEngine.deployment_plan(game.state, seat, supply)
		var chosen := SkirmishAI._choose_spawn_hex_for_card(
			game, seat, card, hq_key, hq, plan, game.get_view_for_player(seat, false)
		)
		_check(chosen == HexMath.key(hq + forward), "A full HQ deploys toward the front for seat %d" % seat)

		# On an odd row the upper forward hex has a different column offset for each seat.
		var outpost := Vector2i(hq.x + 2 * forward.x, 3)
		var key := HexMath.key(outpost)
		game.state.map.tiles[key].facility = game._instantiate_entity(_db.get_card("riv_outpost"), seat)
		_place(game, seat, key, "riv_grunts")
		_place(game, seat, HexMath.key(outpost + forward), "riv_grunts")
		supply = game.compute_supplied_hexes(seat)
		plan = MatchEngine.deployment_plan(game.state, seat, supply)
		chosen = SkirmishAI._choose_spawn_hex_for_card(
			game, seat, card, key, hq, plan, game.get_view_for_player(seat, false)
		)
		var diagonal := outpost + Vector2i(1 - seat, -1)
		_check(chosen == HexMath.key(diagonal), "A blocked approach mirrors the diagonal for seat %d" % seat)


func _test_counter_deployments() -> void:
	var ui = load("res://src/ui/MatchView.gd").new()
	ui._board = load("res://src/ui/HexBoardView.gd").new()
	ui.add_child(ui._board)
	for seat in [0, 1]:
		var enemy: int = 1 - seat
		var game := _game(seat)
		var me: Dictionary = game.state.players[seat]
		var target := "3,4" if seat == 0 else "9,4"
		var deploy := {"type": "DEPLOY_CARD", "card_index": 0, "target_key": target}
		me.hand = [_db.get_card("riv_pathfinders" if seat == 0 else "sol_lancer_cav")]
		var blocker := _place(game, enemy, "4,4" if seat == 0 else "8,4", "riv_grunts")
		_check(not game.execute_action(seat, deploy).ok and not ActionEnumerator.enumerate(game, seat).actions.has(deploy),
			"Enemy screen denies the extra ring for both the host and AI")
		_check(me.hand.size() == 1 and me.resources.manpower == 9 and game.state.order_id == 0, "Blocked advances spend nothing")
		game.state.armies.erase(blocker)
		ui.view = game.get_view_for_player(seat)
		ui._board.clear_highlights()
		ui._board.supplied_hexes = game.compute_supplied_hexes(seat)
		ui._highlight_deploy_hexes(me.hand[0])
		_check(ui._board.deploy_highlights.get(target) == "vanguard" and ActionEnumerator.enumerate(game, seat).actions.has(deploy),
			"Second ring appears as a special deployment for both seats")
		_play(game, seat, deploy)
		_check(not game.state.armies[game._find_army_at(target, seat)].moved_this_round, "Recon keeps movement")

		game = _game(seat)
		me = game.state.players[seat]
		me.hand = [_db.get_card("kur_blade" if seat == 0 else "kur_wetwork_team")]
		target = "7,4" if seat == 0 else "5,4"
		deploy.target_key = target
		_check(not game.execute_action(seat, deploy).ok, "Infiltration needs current vision")
		_place(game, seat, "8,4" if seat == 0 else "4,4", "riv_pathfinders")
		var close := "9,4" if seat == 0 else "3,4"
		_check(not game.execute_action(seat, {"type": "DEPLOY_CARD", "card_index": 0, "target_key": close}).ok,
			"No insertion within two of the opposing HQ")
		game.state.map.tiles[close].facility = game._instantiate_entity(_db.get_card("rus_firebase"), enemy)
		_check(not game.execute_action(seat, deploy).ok and not ActionEnumerator.enumerate(game, seat).actions.has(deploy),
			"Active radar denies a visible landing")
		game.state.weather = "ion_storm"
		ui.view = game.get_view_for_player(seat)
		ui._board.clear_highlights()
		ui._board.supplied_hexes = game.compute_supplied_hexes(seat)
		ui._highlight_deploy_hexes(me.hand[0])
		_check(ui._board.deploy_highlights.get(target) == "infiltrate" and ActionEnumerator.enumerate(game, seat).actions.has(deploy),
			"Offline radar opens a flank for the AI and the board")
		_play(game, seat, deploy)
		var army: Dictionary = game.state.armies[game._find_army_at(target, seat)]
		_check(not army.stealthed and army.utility_used and game.get_valid_move_hexes(seat, army.id).is_empty(),
			"Flank entry is exposed and spends covert and movement orders")
		game.state.order_phase = "attacks"
		_check(not army.get("cloaked_this_round", false), "Flank entry leaves the weapon ready")
	ui.free()


func _test_raider_movement() -> void:
	for id in ["rus_scrap_hounds", "myc_stalker"]:
		var game := _game(0)
		var mover := _place(game, 0, "3,4", id)
		_check(not game.get_valid_move_hexes(0, mover).has("7,4"), "Raiders normally move three")
		var tile: Dictionary = game.state.map.tiles["2,4"]
		if id == "rus_scrap_hounds":
			tile.facility = game._instantiate_entity(_db.get_card("riv_outpost"), 0)
			tile.facility.disabled_rounds = 1
			_check(not game.get_valid_move_hexes(0, mover).has("7,4"), "Disabled FOB cannot launch a sortie")
			tile.facility.disabled_rounds = 0
		else:
			tile.terrain = "spore"
			game.state.armies[mover].stealthed = false
			_check(not game.get_valid_move_hexes(0, mover).has("7,4"), "Spore Step needs a hidden stalker")
			game.state.armies[mover].stealthed = true
		_check(game.get_valid_move_hexes(0, mover).has("7,4") and not game.get_valid_move_hexes(0, mover).has("8,4"),
			"Raiders gain exactly one point from their launch terrain")
		_play(game, 0, {"type": "MOVE_ARMY", "army_id": mover, "target_key": "7,4"})
		_check(game.get_valid_move_hexes(0, mover).is_empty(), "Launch bonus never grants another move")
	for engaged in [false, true]:
		var game := _game(0)
		var aid := _place(game, 0, "3,4", "sol_fusiliers")
		if engaged:
			_place(game, 1, "4,4", "riv_grunts")
		game.state.players[0].hand = [_db.get_card("riv_tech_ghillie")]
		_play(game, 0, {"type": "ATTACH_TECH", "army_id": aid, "card_index": 0})
		var army: Dictionary = game.state.armies[aid]
		_check(army.units[0].stealth >= 2 and army.stealthed == (not engaged) and army.get("cloaked_this_round", false) == (not engaged),
			"Netting only spends the attack when its immediate cloak is legal")


func _test_landing_networks() -> void:
	for source in ["riv_airbase", "merc_airbase", "rus_furnace_apc", "riv_hq_mekong"]:
		var game := _game(0)
		var me: Dictionary = game.state.players[0]
		var key := "4,4"
		var tile: Dictionary = game.state.map.tiles[key]
		var origin: Dictionary = game.state.map.tiles["3,4"]
		var route := "airbridge"
		var flight: bool = source in ["riv_airbase", "merc_airbase"]
		if flight:
			origin.facility = game._instantiate_entity(_db.get_card(source), 0)
		elif source == "rus_furnace_apc":
			_place(game, 0, "3,4", source)
			route = "assembly"
		else:
			game.state.map.tiles[me.hq_key].facility = game._instantiate_entity(_db.get_card(source), 0)
			tile.terrain = "river"
			route = "river_landing"
		var order := {"type": "DEPLOY_CARD", "card_index": 0, "target_key": key}
		me.hand = [_db.get_card("rus_scrap_hounds")]
		if source == "merc_airbase":
			_check(not ActionEnumerator.enumerate(game, 0).actions.has(order), "Charter strip requires tier I infantry")
			me.hand = [_db.get_card("riv_grunts")]
		if flight:
			game.state.weather = "ion_storm"
			_check(not game.execute_action(0, order).ok, "Ion storms ground short flights")
			game.state.weather = ""
			origin.facility.disabled_rounds = 1
			_check(not game.execute_action(0, order).ok, "Disabled airfield cannot launch troops")
			origin.facility.disabled_rounds = 0
		var blocker := _place(game, 1, "5,4", "riv_grunts")
		_check(not game.execute_action(0, order).ok, "An adjacent screen stops " + source)
		game.state.armies.erase(blocker)
		var supply := game.compute_supplied_hexes(0)
		var plan := MatchEngine.deployment_plan(game.state, 0, supply)
		var modes := MatchEngine.troop_deployment_modes(game.get_view_for_player(0), 0, me.hand[0], plan, {})
		_check(modes.get(key) == route and ActionEnumerator.enumerate(game, 0).actions.has(order), "Preview and AI include " + source)
		var card: Dictionary = me.hand[0]
		_play(game, 0, order)
		_check(me.resources.manpower == 9 - card.cost.manpower and me.resources.alloy == 9 - card.cost.alloy, "Landing costs full price")
		game.state.armies.erase(game._find_army_at(key, 0))
		_play(game, 1, {"type": "PASS"})
		me.hand = [card]
		_check(not game.execute_action(0, order).ok and not ActionEnumerator.enumerate(game, 0).actions.has(order),
			"Only one use per network per round")
		game.state.round += 1
		_check(ActionEnumerator.enumerate(game, 0).actions.has(order), "Landing restored next round")


func _test_support_orders() -> void:
	var game := _game(0)
	var me: Dictionary = game.state.players[0]
	var build := {"type": "DEPLOY_CARD", "card_index": 0, "target_key": "2,4"}
	me.hand = [_db.get_card("rus_college")]
	me.deck = [_db.get_card("riv_event_chaff"), _db.get_card("sol_tactic_phalanx"), _db.get_card("riv_grunts")]
	me.resources.resin = 1
	_play(game, 0, build)
	_play(game, 1, {"type": "PASS"})
	var develop := {"type": "DEVELOP_TACTIC"}
	_check(me.resources.resin == 0 and ActionEnumerator.enumerate(game, 0).actions.has(develop), "First Core development works without Resin")
	var room: int = me.hand_limit
	for _i in room:
		me.hand.append(_db.get_card("riv_grunts"))
	_check(not game.execute_action(0, develop).ok and MatchEngine.development_cost(me) == 0, "Full hand preserves the free order")
	me.hand.clear()
	_play(game, 0, develop)
	_check(me.hand[0].id == "sol_tactic_phalanx" and me.deck.back().id == "riv_grunts" and MatchEngine.development_cost(me) == 1,
		"Develop takes the next eligible card in draw order")
	game._on_construction(_db.get_card("rus_college"), 0)
	_check(MatchEngine.development_cost(me) == 1, "Rebuilding cannot renew the free order")
	for lab in ["myc_lab", "kur_lab"]:
		for stocked in [false, true]:
			game = _game(0)
			me = game.state.players[0]
			me.hand = [_db.get_card(lab)]
			if stocked:
				me.hand.append(_db.get_card("riv_tech_ghillie"))
			me.deck = [_db.get_card("sol_tech_shield"), _db.get_card("merc_tech_scope"), _db.get_card("riv_grunts")]
			_play(game, 0, build)
			var draw: bool = not stocked or lab == "myc_lab"
			_check(me.hand.size() == int(stocked) + int(draw) and (not draw or me.hand.back().id == "merc_tech_scope")
				and me.deck.back().id == "riv_grunts" and not me.attached_this_round, "Tech search preserves draw order and attachment cost")
	game = _game(0)
	game.state.players[0].hand = [_db.get_card("merc_intel")]
	_play(game, 0, build)
	_check(FogOfWar.compute_visibility(game.state, 0).visible.has("8,4"), "Pulse extends current sight by one")
	game.state.weather = "ion_storm"
	_check(not FogOfWar.compute_visibility(game.state, 0).visible.has("8,4"), "An ion storm interrupts the scan")
	game.state.weather = ""
	game.state.round += 1
	_check(not FogOfWar.compute_visibility(game.state, 0).visible.has("8,4"), "Scan expires after construction round")
	game = _game(0)
	me = game.state.players[0]
	me.hand = [_db.get_card("myc_intel")]
	build.target_key = "6,4"
	game.state.map.tiles["6,4"].terrain = "spore"
	_check(not game.execute_action(0, build).ok, "Supply extension needs a friendly scout on the spore")
	_place(game, 0, "6,4", "myc_stalker")
	_check(ActionEnumerator.enumerate(game, 0).actions.has(build), "Spore relay appears in legal choices")
	_play(game, 0, build)
	_check(game.compute_supplied_hexes(0).has("8,4"), "Forward sensor supplies the next two hexes")
	game = _game(0)
	me = game.state.players[0]
	game.state.map.tiles[me.hq_key].facility = game._instantiate_entity(_db.get_card("kur_hq"), 0)
	_place(game, 0, "3,4", "riv_grunts")
	for key in ["4,4", "2,4"]:
		game.state.map.tiles[key].enclave = {"name": "Mercs", "bribe_cost": {"alloy": 3}, "unit": _db.get_card("merc_raiders")}
		_play(game, 0, {"type": "BRIBE_ENCLAVE", "target_key": key})
		_play(game, 1, {"type": "PASS"})
	_check(me.resources.manpower == 10 and me.resources.alloy == 5, "Riverbarge pays the first signing bonus only once")


func _test_counter_gear() -> void:
	var frond := _game(0)
	var owner: Dictionary = frond.state.players[0]
	frond.state.map.tiles[owner.hq_key].facility = frond._instantiate_entity(_db.get_card("myc_hq"), 0)
	var carrier := _place(frond, 0, "3,4", "myc_stalker")
	var attach := {"type": "ATTACH_TECH", "army_id": carrier, "card_index": 0}
	owner.hand = [_db.get_card("sol_tech_optics"), _db.get_card("myc_tech_carapace"), _db.get_card("myc_tech_nectar_gland")]
	owner.resources.resin = 1
	_play(frond, 0, attach)
	_check(owner.resources.resin == 1 and not owner.get("resin_rebated", false), "Zero-Resin gear preserves the Frond refund")
	_play(frond, 1, {"type": "PASS"})
	frond.state.map.tiles["3,4"].facility = frond._instantiate_entity(_db.get_card("myc_lab"), 0)
	_check(not frond.execute_action(0, attach).ok, "The Frond refund cannot finance the purchase")
	owner.resources.resin = 2
	_play(frond, 0, attach)
	_check(owner.resources.resin == 1 and owner.resin_rebated, "The Frond refunds the first Resin purchase")
	_play(frond, 1, {"type": "PASS"})
	_play(frond, 0, attach)
	_check(owner.resources.resin == 0, "A second paid attachment has no refund")
	for gear in ["sol_tech_reactive", "kur_tech_holo_decoy"]:
		var game := _game(1)
		var origin := _place(game, 0, "3,4", "riv_grunts")
		var aid := _place(game, 1, "4,4", "riv_grunts")
		game.state.players[1].hand = [_db.get_card(gear)]
		_play(game, 1, {"type": "ATTACH_TECH", "card_index": 0, "army_id": aid})
		var battle := CombatResolver.start_combat(game.state, 0, 1, [origin], "4,4", {}, game.rng)
		battle.stage = "post_roll"
		battle.att_roll = {"rolls": [4]}
		battle.def_roll = {"rolls": [1]}
		CombatResolver._recalc_tentative_damage(battle)
		_check(battle.tentative_att_damage == 1, "Ordinary fire bypasses specialist gear")
		if gear == "sol_tech_reactive":
			battle.att_roll.rolls = [6]
		else:
			battle.att_stats.has_sniper = true
		CombatResolver._recalc_tentative_damage(battle)
		_check(battle.tentative_att_damage == 0 and battle.dmg_breakdown.def_guard == 1, "Specialist gear stops the correct threat")
		CombatResolver.finalize_combat(game.state, battle)
		var spent: String = battle.dmg_breakdown.guard_type
		var unit: Dictionary = game.state.armies[aid].units[0]
		_check(unit.get(spent + "_spent", false) and not unit.abilities.has(spent), "Spent gear is consumed on resolution")
	var game := _game(1)
	var fac := game._instantiate_entity(_db.get_card("rus_firebase"), 1)
	fac.disabled_rounds = 2
	game.state.map.tiles["7,4"].facility = fac
	var battle := _battle(game, "", "")
	battle.stage = "post_roll"
	_cast(game, battle, "defender", "rus_event_weld")
	CombatResolver.finalize_combat(game.state, battle)
	_check(game.state.map.tiles["7,4"].facility.disabled_rounds == 1, "Slag-Weld restores one disabled round")
	game = _game(1)
	battle = _battle(game, "", "")
	game.state.combat = battle
	game.state.players[0].hand = [_db.get_card("rus_event_overdrive"), _db.get_card("sol_event_lance"), _db.get_card("riv_grunts")]
	_check(CombatResolver.apply_priority_action(game.state, battle, "attacker", "card", 0, game.rng).ok, "Counter target enters the stack")
	_cast(game, battle, "defender", "kur_event_proxy_spoof")
	var private_view := game.get_view_for_player(1)
	var report := str(private_view.combat.phase_log.back())
	_check(report.contains(_db.get_card("sol_event_lance").name) and not report.contains(_db.get_card("riv_grunts").name),
		"Signal Cut lists only remaining combat cards")
	_check(not str(game.get_view_for_player(0).combat.phase_log).contains("SIGNAL CUT ·") and not private_view.combat.has("private_reports"),
		"Interception stays private to the caster")


func _test_deployment() -> void:
	var game := _game(0)
	var tiles: Dictionary = game.state.map.tiles
	var me: Dictionary = game.state.players[0]
	me.hand = [_db.get_card("riv_grunts")]
	var outpost := game._instantiate_entity(_db.get_card("riv_outpost"), 0)
	tiles["4,4"].facility = outpost
	outpost.disabled_rounds = 1
	tiles["2,4"].facility = game._instantiate_entity(_db.get_card("myc_collector"), 1)
	var supplied := game.compute_supplied_hexes(0)
	_check(supplied.has("4,4") and supplied.has("5,4"), "HQ supply overlaps disabled outpost and its neighbor")
	var actions: Array = ActionEnumerator.enumerate(game, 0).actions
	var ui = load("res://src/ui/MatchView.gd").new()
	ui._board = load("res://src/ui/HexBoardView.gd").new()
	ui.add_child(ui._board)
	ui.view = game.get_view_for_player(0)
	ui._board.supplied_hexes = supplied
	ui._highlight_deploy_hexes(me.hand[0])
	for key in ["4,4", "5,4", "2,4"]:
		var attempt := {"type": "DEPLOY_CARD", "card_index": 0, "target_key": key}
		_check(not game.execute_action(0, attempt).ok and not actions.has(attempt) and not ui._board.deploy_highlights.has(key),
			"Host, AI and preview reject blocked spawn at %s" % key)
	_check(SkirmishAI.choose_next_action(game, 0).target_key == "1,4", "AI bypasses disabled forward base")
	_check(game.state.order_id == 0 and me.hand.size() == 1 and me.resources.manpower == 9, "Rejected spawns cost nothing")
	outpost.disabled_rounds = 0
	_check(SkirmishAI.choose_next_action(game, 0).target_key == "4,4", "Repaired outpost resumes forward deployment")
	_play(game, 0, {"type": "DEPLOY_CARD", "card_index": 0, "target_key": "5,4"})

	_play(game, 1, {"type": "PASS"})
	me.hand = [_db.get_card("sol_drop_lancers")]
	tiles["7,4"].facility = game._instantiate_entity(_db.get_card("sol_airbase"), 0)
	var grove: Dictionary = tiles["6,4"]
	grove.is_grove = true
	grove.owner = 1
	grove.facility = game._instantiate_entity(_db.get_card("myc_firebase"), 1)
	grove.facility.disabled_rounds = 1
	var drop := {"type": "DEPLOY_CARD", "card_index": 0, "target_key": "6,4"}
	ui.view = game.get_view_for_player(0)
	ui._board.clear_highlights()
	ui._board.supplied_hexes = game.compute_supplied_hexes(0)
	ui._highlight_deploy_hexes(me.hand[0])
	_check(MatchEngine.orbital_drop_targets(ui.view, 0, me.hand[0]).has("6,4"), "Enemy structure is inside orbital range")
	_check(not ui._board.deploy_highlights.has("6,4") and not ActionEnumerator.enumerate(game, 0).actions.has(drop),
		"Preview and AI exclude drops onto a disabled hostile structure")
	_check(SkirmishAI.choose_next_action(game, 0) != drop, "Skirmish AI cannot bypass hostile garrison")
	_check(not game.execute_action(0, drop).ok and grove.owner == 1, "Orbital drop cannot steal a fortified grove")
	grove.facility = {}
	_play(game, 0, drop)
	_check(grove.owner == 0, "Orbital drop can still take an open enemy grove")
	ui.free()


func _test_silo_and_stealth() -> void:
	var game := _game(0, "attacks")
	game.state.players[0].hand = []
	var tiles: Dictionary = game.state.map.tiles
	tiles["9,4"].facility = game._instantiate_entity(_db.get_card("riv_silo"), 0)
	tiles["11,4"].facility = game._instantiate_entity(_db.get_card("kur_hq"), 1)
	tiles["11,4"].terrain = "canopy"
	var salvo := {"type": "SILO_BOMBARD", "from_key": "9,4", "target_key": "11,4"}
	var ui = load("res://src/ui/MatchView.gd").new()
	ui._board = load("res://src/ui/HexBoardView.gd").new()
	ui._toast_panel = PanelContainer.new()
	ui._toast_lbl = Label.new()
	ui.add_child(ui._board)
	ui.add_child(ui._toast_panel)
	ui._toast_panel.add_child(ui._toast_lbl)
	ui.view = game.get_view_for_player(0)
	ui._enter_silo_mode("9,4")
	_check(ui.view.visible_keys.has("11,4") and not ui.view.map.tiles["11,4"].facility.is_empty(),
		"Known HQ is on a visible hex below its detection threshold")
	_check(not ui._board.covert_highlights.has("11,4") and not ActionEnumerator.enumerate(game, 0).actions.has(salvo),
		"Known HQ still requires a spotter for silo preview and AI")
	_check(SkirmishAI.choose_next_action(game, 0) != salvo and not game.execute_action(0, salvo).ok,
		"Skirmish and host reject a concealed silo target")
	tiles["11,4"].terrain = "clearing"
	ui.view = game.get_view_for_player(0)
	ui._enter_silo_mode("9,4")
	_check(ui._board.covert_highlights.has("11,4") and ActionEnumerator.enumerate(game, 0).actions.has(salvo)
		and SkirmishAI.choose_next_action(game, 0) == salvo, "All previews and AIs allow a spotted HQ")
	_play(game, 0, salvo)
	ui.free()

	game = _game(0)
	tiles = game.state.map.tiles
	var agent := _place(game, 0, "3,4", "kur_ghost")
	var cloak := {"type": "TOGGLE_STEALTH", "army_id": agent}
	_play(game, 0, cloak) # Break initial concealment.
	_play(game, 1, {"type": "PASS"})
	_play(game, 0, cloak)
	_play(game, 1, {"type": "PASS"})
	_play(game, 0, cloak)
	_play(game, 1, {"type": "PASS"})
	_check(not game.execute_action(0, cloak).ok and game.state.armies[agent].cloaked_this_round
		and not ActionEnumerator.enumerate(game, 0).actions.has(cloak), "Only one re-cloak per round")
	var cost := {"manpower": 1, "alloy": 2, "juice": 0, "resin": 0}
	var source := game._instantiate_entity(_db.get_card("kur_firebase"), 0)
	tiles["2,4"].facility = source
	_check(MatchEngine.effective_bribe_cost(game.get_view_for_player(0), 0, cost).alloy == 1 and cost.alloy == 2,
		"Bribe preview discounts the largest cost without changing the printed price")
	source.disabled_rounds = 1
	_check(MatchEngine.effective_bribe_cost(game.get_view_for_player(0), 0, cost) == cost, "Offline base cannot discount a bribe")


func _test_artillery_choice() -> void:
	var game := _game(0)
	game.state.players[0].hand = [_db.get_card("merc_event_smoke")]
	var gun := _place(game, 0, "4,4", "sol_howitzer")
	game.state.armies[gun].units[0].recon = 1
	var enemy := _place(game, 1, "8,4", "riv_grunts")
	var shell := {"type": "SMOKE_HEX", "army_id": gun, "target_key": "6,4"}
	var cover := {"type": "SMOKE_HEX", "card_index": 0, "target_key": "4,4"}
	var orders := [shell, {"type": "PASS"}, cover]
	var scores := {"best_idx": 0, "logits": PackedFloat32Array([4.0, 2.0, 3.0])}
	var view := game.get_view_for_player(0, false)
	_check(not view.armies.has(enemy) and DistilledNeuralAI._select_order(game, 0, view, orders, scores) == shell,
		"A hidden unit cannot change the student's smoke choice")
	_check(DistilledNeuralAI.smoke_options(game, 0, view, orders) == PackedByteArray([1, 0, 0]),
		"The trainer cannot infer a hidden target from the artillery check")
	_place(game, 0, "7,4", "riv_grunts")
	view = game.get_view_for_player(0, false)
	_check(game.attack_targets(0, gun, view).has("8,4"), "Spotter opens a legal artillery shot")
	_check(DistilledNeuralAI._select_order(game, 0, view, orders, scores) == cover,
		"The student keeps the gun available and can use a smoke card instead")
	_check(DistilledNeuralAI.smoke_options(game, 0, view, orders) == PackedByteArray([2, 0, 0]),
		"The trainer preserves the spotter's shot and the smoke card remains available")
	var choices: Array[Dictionary] = []
	OrderOptions.collect(game, view, 0, choices, true)
	_check(choices.has(shell) and choices.has(cover), "Both smoke orders remain available to the player")
	_play(game, 0, shell)
	_check(game.state.armies[gun].smoked_this_round, "The player can always spend the shot on smoke")
	game.state.armies[gun].smoked_this_round = false
	game.state.map.tiles[shell.target_key].smoke = {}
	game.state.armies.erase(enemy)
	game.state.map.tiles["8,4"].enclave = MapGenerator.NEUTRAL_ENCLAVES[0].duplicate(true)
	view = game.get_view_for_player(0, false)
	_check(game.attack_targets(0, gun, view).has("8,4") and DistilledNeuralAI._select_order(game, 0, view, orders, scores) == shell,
		"An optional shot at an enclave does not preempt smoke")


func _test_joint_return_fire() -> void:
	var game := _game(0, "attacks")
	var mortar := _place(game, 1, "7,4", "riv_puff_mortar")
	var close := _place(game, 0, "6,4", "riv_grunts")
	var ground := _place(game, 0, "5,4", "sol_fusiliers")
	var aircraft := _place(game, 0, "9,4", "riv_huey")
	var distant := _place(game, 0, "2,4", "sol_howitzer")
	# The mortar has a 2–4 hex firing band. A formation is exposed if
	# at least one ground attacker actually falls in that band.
	for attackers in [[close, ground], [ground, close], [aircraft, distant], [distant, aircraft]]:
		var combat := CombatResolver.start_combat(game.state, 0, 1, attackers, "7,4", {}, game.rng)
		var exposed: bool = attackers.has(ground)
		_check(combat.def_outranged != exposed, "Return fire checks each member of a joint assault")
		game.state.contested_battles.clear()
		var first: Dictionary = game.state.armies[attackers[0]]
		game._stage_contested_battle(0, 1, first.id, HexMath.key(Vector2i(first.x, first.y)), "7,4")
		var view := game.get_view_for_player(0, false)
		_check(MatchEngine.assault_is_outranged(view, view.armies[attackers[1]], "7,4", view.armies[mortar])
			== combat.def_outranged, "Joint attack preview agrees with resolution")
		var orders: Array[Dictionary] = [{"type": "STAGE_ATTACK", "army_id": attackers[1], "target_key": "7,4"}]
		var encoded := ActionEnumerator.encode(0, view, orders)
		_check(encoded.feats[67] == float(combat.def_outranged), "Neural standoff input agrees with resolution")
		combat.stage = "post_roll"
		combat.att_roll = {"rolls": [1]}
		combat.def_roll = {"rolls": [3]}
		CombatResolver._recalc_tentative_damage(combat)
		_check(combat.dmg_breakdown.def_counters == int(exposed), "Only reachable attackers enable weapon counters")


func _test_private_discard() -> void:
	var game := _game(0)
	var me: Dictionary = game.state.players[0]
	me.hand = [_db.get_card("myc_event_necrobloom")]
	var before := ActionEnumerator.enumerate(game, 0)
	var order := SkirmishAI.choose_next_action(game, 0)
	game.state.players[1].discard.append(_db.get_card("riv_grunts"))
	var after := ActionEnumerator.enumerate(game, 0)
	_check(before.feats == after.feats, "Private enemy discards cannot change neural salvage features")
	_check(SkirmishAI.choose_next_action(game, 0) == order, "Private enemy discards cannot change heuristic salvage")
	me.discard.append(_db.get_card("riv_grunts"))
	_check(ActionEnumerator.enumerate(game, 0).feats != before.feats, "Own discard is available for salvage planning")
	while me.hand.size() < me.hand_limit:
		me.hand.append(_db.get_card("sol_tactic_salvo"))
	var salvage := SkirmishAI.choose_next_action(game, 0)
	_check(salvage.type == "PLAY_OPERATION", "Playing recovery frees a slot even at the hand limit")
	_play(game, 0, salvage)
	_check(me.hand.size() == me.hand_limit and me.hand.back().id == "riv_grunts", "Salvage returns a unit to the freed slot")


func _test_ai_policy() -> void:
	var game := _game()
	var me: Dictionary = game.state.players[0]
	me.hand = [_db.get_card("riv_spooky")]
	me.resources = me.hand[0].cost.duplicate()
	_play(game, 0, SkirmishAI.choose_initiative_bid(game, 0))
	_check(game.state.initiative.bids[0].total_spent == 0, "AI preserves the only affordable opening unit when bidding")

	game = _game()
	me = game.state.players[0]
	me.hand = [_db.get_card("riv_spooky"), _db.get_card("riv_spooky")]
	me.resources = {"manpower": 4, "alloy": 6, "juice": 6, "resin": 2}
	var reserve: Dictionary = SkirmishAI.choose_initiative_bid(game, 0)
	_check(reserve.bid == {"manpower": 0, "alloy": 0, "juice": 0, "resin": 0},
		"The AI budgets for every card in hand, including duplicate costs")
	me.resources.juice += 2
	me.resources.alloy += 1
	var before_bid: Dictionary = me.resources.duplicate()
	var offer := SkirmishAI.choose_initiative_bid(game, 0)
	_check(offer.bid == {"manpower": 0, "alloy": 0, "juice": 1, "resin": 0} and me.resources == before_bid,
		"Only the largest surplus pays for one die and selecting a bid spends nothing")
	_play(game, 0, offer)
	_check(game.state.initiative.bids[0].total_spent == 1, "The extra die is a legal initiative bid")
	var other: Dictionary = game.state.players[1]
	other.hand.clear()
	other.resources = {"manpower": 2, "alloy": 2, "juice": 2, "resin": 2}
	_play(game, 1, SkirmishAI.choose_initiative_bid(game, 1))
	_check(game.state.initiative.bids[1].total_spent == 0,
		"The AI keeps two of each resource even with no cards in hand")

	game = _game(0)
	me = game.state.players[0]
	me.hand.clear()
	for i in range(MatchEngine.OPENING_HAND_SIZE):
		me.hand.append(_db.get_card("riv_collector"))
	me.deck = [_db.get_card("riv_grunts")]
	var draw := SkirmishAI.choose_next_action(game, 0)
	_check(draw.type == "DRAW_CARD", "AI draws before building when its entire opening hand lacks troops")
	_play(game, 0, draw)
	_check(me.drew_this_round and me.hand.back().id == "riv_grunts", "Extra opening draw uses one order and draws the next card")
	_play(game, 1, {"type": "PASS"})
	me.hand.pop_back()
	me.deck = [_db.get_card("riv_grunts")]
	_check(SkirmishAI.choose_next_action(game, 0).type != "DRAW_CARD", "An empty field never overrides the extra draw cap")

	game = _game(0)
	me = game.state.players[0]
	me.hand = [_db.get_card("riv_event_airdrop"), _db.get_card("riv_collector"), _db.get_card("riv_grunts")]
	me.resources = {"manpower": 2, "alloy": 1, "juice": 0, "resin": 0}
	game.state.map.tiles["2,4"].resource = {"type": "juice", "yield": 1}
	var action := SkirmishAI.choose_next_action(game, 0)
	_check(action.type == "DEPLOY_CARD" and action.card_index == 2, "AI keeps enough alloy for troops before supply and construction")
	_play(game, 0, action)

	game = _game(1)
	game.state.players[1].hand = []
	var spy := _place(game, 1, "4,4", "kur_ghost")
	_play(game, 1, {"type": "MOVE_ARMY", "army_id": spy, "target_key": "3,4"})
	_play(game, 0, {"type": "PASS"})
	action = SkirmishAI.choose_next_action(game, 1)
	_check(action.type == "COVERT_OP" and action.op == "spy", "AI can use a covert ability after moving into range")
	_play(game, 1, action)

	game = _game(0)
	me = game.state.players[0]
	me.hand = [_db.get_card("riv_grunts")]
	game.state.map.tiles["4,4"].facility = game._instantiate_entity(_db.get_card("riv_outpost"), 0)
	var hidden := _place(game, 1, "3,4", "kur_ghost")
	game.state.armies[hidden].units[0].stealth = 9
	var obs := ObservationBuilder.build_observation(game, 0)
	var weights := PackedFloat32Array()
	weights.resize(8)
	var ranges := DistilledNeuralAI.Ranges.new(obs.grid, weights)
	_check(ranges.foes.is_empty() and ranges.threats.is_empty(), "Neural range planning cannot see a cloaked enemy")
	action = SkirmishAI.choose_next_action(game, 0)
	_check(action.get("target_key") == "4,4", "Hidden enemies cannot trigger emergency HQ defense")
	game.state.armies[hidden].stealthed = false
	obs = ObservationBuilder.build_observation(game, 0)
	ranges = DistilledNeuralAI.Ranges.new(obs.grid, weights)
	_check(Vector2i(3, 4) in ranges.threats, "The revealed army registers as an HQ threat")
	action = SkirmishAI.choose_next_action(game, 0)
	_check(action.get("target_key") == "1,4", "Detected enemies still trigger emergency HQ defense")

	me.hand = [_db.get_card("riv_tactic_broken_arrow")]
	game.state.combat = {
		"stage": "post_roll", "awaiting_priority": "attacker",
		"attacker_idx": 0, "defender_idx": 1, "active": true,
		"att_front": [], "att_back": [], "att_hero": {"hp": 3}, "att_fate": 1,
		"def_front": [], "def_back": [], "def_hero": {"hp": 3},
		"tentative_att_damage": 1, "tentative_def_damage": 0,
		"att_roll": {"rolls": [6]}, "att_stats": {"surge_active": false},
	}
	action = SkirmishAI.choose_combat_response(game, 0)
	_check(action.choice == "card", "AI attacks a lone Hero without wasting Fate on a perfect roll")
	game.state.phase = "combat_priority"
	me.hand = []
	var wasted := game.execute_action(0, {"type": "COMBAT_RESPONSE", "choice": "fate"})
	_check(not wasted.ok and game.state.combat.att_fate == 1, "No Fate spent on an empty reroll")
	_check(not CombatResolver.side_can_respond(game.state, game.state.combat, "attacker"), "No forced pass for unplayable Fate")
	game.state.combat.att_roll.rolls = [3, 1, 3, 2, 6]
	_check(CombatResolver.fate_reroll_indices(game.state.combat, "attacker") == [1, 3, 0], "Fate prioritizes misses then inactive surges")
	game.state.combat.att_roll.rolls = [1]
	action = SkirmishAI.choose_combat_response(game, 0)
	_check(action.choice == "fate", "AI can still reroll a miss")


func _battle(game: MatchEngine, attacker: String, defender: String) -> Dictionary:
	var aid := _place(game, 0, "6,4", "riv_grunts")
	var did := _place(game, 1, "7,4", "riv_grunts")
	if not attacker.is_empty():
		game.state.armies[aid].hero = game._instantiate_entity(_db.get_card(attacker), 0)
	if not defender.is_empty():
		game.state.armies[did].hero = game._instantiate_entity(_db.get_card(defender), 1)
	return CombatResolver.start_combat(game.state, 0, 1, [aid], "7,4", {}, game.rng)


func _cast(game: MatchEngine, combat: Dictionary, side: String, card_id: String) -> void:
	var player: Dictionary = game.state.players[0 if side == "attacker" else 1]
	var index: int = player.hand.size()
	player.hand.append(_db.get_card(card_id))
	var result := CombatResolver.apply_priority_action(game.state, combat, side, "card", index, game.rng)
	_check(result.ok, "%s accepted on %s stack" % [card_id, side])
	_check(CombatResolver.resolve_top_of_stack(game.state, combat, game.rng), "%s resolves" % card_id)


func _test_hero_abilities() -> void:
	var game := _game(0)
	var combat := _battle(game, "riv_hero_mac", "rus_hero_ironclad")
	_check(combat.att_stats.barrage_bonus == 1 and combat.att_stats.ap_hits == 2, "Hero Barrage grants a die and pierces Heavy Armor")
	_check(combat.def_stats.has_heavy, "Heavy Armor on a defending hero protects their side")
	var infantry: Dictionary = _db.get_card("sol_drop_lancers")
	var scout: Dictionary = _db.get_card("kur_ghost")
	var hero: Dictionary = _db.get_card("sol_hero_kestrel")
	var mixed := CombatResolver._compute_side_power([infantry, scout], [], hero, "clearing", false, false, 0)
	_check(mixed.atk_raw_sum == infantry.attack + scout.attack + hero.attack + 1, "Hero grants Combined Arms across two unit subtypes")
	var single := CombatResolver._compute_side_power([infantry], [], hero, "clearing", false, false, 0)
	_check(single.atk_raw_sum == infantry.attack + hero.attack, "Hero alone is not another troop type")

	game = _game(0)
	combat = _battle(game, "rus_hero_ironclad", "")
	combat.stage = "post_roll"
	combat.att_roll = {"rolls": [1]}
	combat.def_roll = {"rolls": [3, 3]}
	CombatResolver._recalc_tentative_damage(combat)
	_check(combat.tentative_def_damage == 1, "Attacker's own Siege does not remove their armor")
	combat.def_stats.has_siege = true
	CombatResolver._recalc_tentative_damage(combat)
	_check(combat.tentative_def_damage == 2, "Defending Siege bypasses attacker armor")

	game = _game(0)
	var aid := _place(game, 0, "6,4", "kur_ghost")
	game.state.armies[aid].hero = game._instantiate_entity(_db.get_card("myc_hero_nyx"), 0)
	_place(game, 1, "7,4", "riv_grunts")
	game.state.map.tiles["8,4"].facility = game._instantiate_entity(_db.get_card("rus_firebase"), 1)
	combat = CombatResolver.start_combat(game.state, 0, 1, [aid], "7,4", {}, game.rng)
	_check(combat.att_stats.ambush_bonus == 0, "Radar suppresses hero ambush")
	game.state.map.tiles["8,4"].facility.disabled_rounds = 1
	combat = CombatResolver.start_combat(game.state, 0, 1, [aid], "7,4", {}, game.rng)
	_check(combat.att_stats.ambush_bonus == 1, "Disabled radar cannot suppress hero ambush")
	var resin := int(game.state.players[0].resources.resin)
	combat.tentative_att_damage = 10
	CombatResolver.finalize_combat(game.state, combat)
	_check(game.state.map.tiles["7,4"].terrain == "spore" and game.state.players[0].resources.resin == resin + 1, "Surviving hero reclaims a captured hex")


func _test_combat_cards() -> void:
	for side in ["attacker", "defender"]:
		var game := _game(0)
		var combat := _battle(game, "sol_hero_kestrel", "sol_hero_cassian")
		combat.stage = "post_roll"
		combat.att_roll = {"rolls": [1]}
		combat.def_roll = {"rolls": [1]}
		_cast(game, combat, side, "sol_tactic_precision")
		var target := "def" if side == "attacker" else "att"
		var victim: Dictionary = combat[target + "_hero"]
		var expected := int(victim.hp) - 1
		var preview := CombatResolver.preview_casualties(combat)
		_check(preview[target + "_hp_after"][victim.instance_id] == expected, "Post-roll sniper targets the opposing hero in preview")
		CombatResolver.finalize_combat(game.state, combat)
		_check(combat[target + "_hero"].hp == expected, "Post-roll sniper resolves as previewed")

	for event in ["kur_event_dead_drop", "kur_event_payout"]:
		var game := _game(0)
		var combat := _battle(game, "sol_hero_sable", "")
		var player: Dictionary = game.state.players[0]
		MatchEngine.draw_cards(game.state, 0, 2)
		_cast(game, combat, "attacker", event)
		combat.tentative_att_damage = 10
		CombatResolver.finalize_combat(game.state, combat)
		_check(player.hand.size() == 9 and MatchEngine.draw_cards(game.state, 0, 1) == 0, "%s honors the hero hand cap" % event)


func _test_card_strikes() -> void:
	var count := 0
	for card in _db.card_list:
		var effect: Dictionary = card.get("effect", {})
		if effect.get("type") not in ["air_strike", "sniper_strike", "damage_both_front"]:
			continue
		count += 1
		var hits := int(effect.get("impact", effect.get("value")))
		for distance in [2, 5]:
			var game := _game(1)
			var origin := _place(game, 0, "3,4", "myc_mortar")
			var target := "%d,4" % (3 + distance)
			_place(game, 1, target, "riv_grunts")
			var combat := CombatResolver.start_combat(game.state, 0, 1, [origin], target, {}, game.rng)
			combat.stage = "post_roll"
			combat.att_roll = {"rolls": [1]}
			combat.def_roll = {"rolls": [1]}
			_cast(game, combat, "defender", card.id)
			if effect.type == "sniper_strike":
				_check(combat.def_roll.rolls.size() == 1 + effect.dice, "Sniper adds dice on the defending side")
			# Isolate the card from any new dice. A real counter die at five
			# must be suppressed independently of the fixed impact.
			combat.def_roll.rolls = [3] if distance == 5 else [1]
			CombatResolver._recalc_tentative_damage(combat)
			var self_hits := hits if effect.type == "damage_both_front" else 0
			_check(combat.def_outranged == (distance == 5) and combat.dmg_breakdown.def_counters == 0
				and combat.dmg_breakdown.def_card_hits == hits and combat.tentative_def_damage == hits
				and combat.tentative_att_damage == self_hits, "%s separates card and weapon hits at %d" % [card.id, distance])
			var gun: Dictionary = combat.att_front[0]
			var after := int(gun.hp) - hits
			_check(CombatResolver.preview_casualties(combat).att_hp_after[gun.instance_id] == after, "Card impact in preview")
			CombatResolver.finalize_combat(game.state, combat)
			_check((combat.att_front.is_empty() if after == 0 else combat.att_front[0].hp == after)
				and combat.def_front[0].hp == 3 - self_hits, "%s resolves as previewed" % card.id)
	_check(count == 11, "All fixed-impact cards tested")


func _test_range_shields() -> void:
	for ward in ["myc_tactic_bloom", "gold_ev_riv_kur"]:
		for bonus in [false, true]:
			var fixture := _game(1)
			var origin := _place(fixture, 0, "3,4", "myc_mortar")
			var at_range: bool = ward == "gold_ev_riv_kur" and bonus
			var target := "8,4" if at_range else "5,4"
			_place(fixture, 1, target, "riv_grunts")
			if ward == "myc_tactic_bloom" and bonus:
				fixture.state.map.tiles[target].terrain = "spore"
			var clash := CombatResolver.start_combat(fixture.state, 0, 1, [origin], target, {}, fixture.rng)
			clash.stage = "post_roll"
			clash.att_roll = {"rolls": [4, 4, 4]}
			clash.def_roll = {"rolls": [1]}
			var card: Dictionary = _db.get_card(ward)
			var amount := 2 + int(bonus)
			_check(CardText.combat_badge(card, "defender", clash) == "−%d HITS" % amount
				and CombatResolver.ward_strength(card.effect, "attacker", clash) == 2, "Only an eligible defense previews an extra ward")
			_cast(fixture, clash, "defender", ward)
			_check(clash.def_cancel_hits == amount and clash.tentative_att_damage == 3 - amount,
				"Previewed conditional protection applies to the battle · " + ward)
	var game := _game(1)
	var gun := _place(game, 0, "3,4", "myc_pollen_mortar")
	var guard := _place(game, 1, "8,4", "sol_shield_guard")
	var battle := CombatResolver.start_combat(game.state, 0, 1, [gun], "8,4", {}, game.rng)
	_check(battle.def_stats.range_guard == 1 and battle.att_stats.ap_hits == 0, "Pavise protects without attracting piercing crits")
	battle.stage = "post_roll"
	battle.att_roll = {"rolls": [6, 4, 4, 4]}
	battle.def_roll = {"rolls": [1]}
	_cast(game, battle, "defender", "sol_tactic_aegis_vow")
	_check(battle.dmg_breakdown.def_cancel == 3 and battle.dmg_breakdown.def_guard == 1
		and battle.tentative_att_damage == 0, "The extra ranged ward and Pavise stop a mixed volley")
	var flanker := _place(game, 0, "7,4", "riv_grunts")
	battle = CombatResolver.start_combat(game.state, 0, 1, [gun, flanker], "8,4", {}, game.rng)
	_check(battle.def_stats.get("range_guard", 0) == 0
		and CombatResolver.ward_strength(_db.get_card("sol_tactic_aegis_vow").effect, "defender", battle) == 2,
		"A close flanker breaks the long-range defense")
	game.state.players[1].hand = [_db.get_card("rus_tech_plating")]
	_play(game, 1, {"type": "ATTACH_TECH", "card_index": 0, "army_id": guard})
	for outcome in ["withdraw", "block", "hit", "spent"]:
		battle = CombatResolver.start_combat(game.state, 0, 1, [gun], "8,4", {}, game.rng)
		battle.stage = "post_roll"
		battle.att_roll = {"rolls": [6, 4]}
		battle.def_roll = {"rolls": [1]}
		CombatResolver._recalc_tentative_damage(battle)
		_check(battle.dmg_breakdown.def_guard == (1 if outcome == "spent" else 2), "Only the strongest ready shield works · " + outcome)
		CombatResolver.preview_casualties(battle)
		CombatResolver.preview_casualties(battle)
		if outcome == "withdraw":
			battle.withdrawn_side = "defender"
		elif outcome == "block":
			battle.def_roll.rolls = [6, 4]
			CombatResolver._recalc_tentative_damage(battle)
			_check(battle.dmg_breakdown.def_guard == 0, "A better reroll frees the plate")
		CombatResolver.finalize_combat(game.state, battle)
		var piece: Dictionary = game.state.armies[guard].units[0]
		_check(piece.abilities.has("ablative") == (outcome in ["withdraw", "block"])
			and piece.abilities.has("pavise") and piece.hp == (3 if outcome == "spent" else 4),
			"Only finalized unblocked hits spend the plate · " + outcome)
	_check(_db.get_card("rus_tech_plating").bonuses.abilities.has("ablative"), "Using a shield leaves the printed card intact")


func _test_recovery() -> void:
	var game := _game(0)
	var combat := _battle(game, "myc_hero_vesper", "")
	_check(MatchEngine.get_transport_capacity(game.state.armies[combat.attacker_army_id]) == 1, "Mobile Spawn hero provides a cargo bay")
	var victim: Dictionary = combat.def_front[0]
	var expected := int(victim.hp) - 1
	combat.tentative_def_damage = 20
	var preview := CombatResolver.preview_casualties(combat)
	_check(preview.def_hp_after[victim.instance_id] == expected, "Preview includes volatile hero backlash")
	CombatResolver.finalize_combat(game.state, combat)
	_check(combat.def_front[0].hp == expected, "Volatile hero backlash matches preview")
	var hq: Dictionary = game.state.map.tiles["11,4"].facility
	var collector := game._instantiate_entity(_db.get_card("myc_collector"), 1)
	game.state.map.tiles["10,4"].facility = collector
	hq.hp -= 1
	collector.hp -= 1
	collector.disabled_rounds = 1
	game._advance_round()
	_check(hq.hp == hq.max_hp and collector.hp == collector.max_hp - 1, "Only active supplied structures regenerate")
	game._advance_round()
	_check(hq.hp == hq.max_hp and collector.hp == collector.max_hp, "Repaired structure resumes regeneration up to its cap")
