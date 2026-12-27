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
	_test_simulation_sight()
	_test_supply()
	_test_stealth_and_covert()
	_test_battles()
	_test_shared_rules()
	_test_deployment()
	_test_forward_deployments()
	_test_silo_and_stealth()
	_test_ai_policy()
	_test_artillery_choice()
	_test_hero_abilities()
	_test_combat_cards()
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
		var bases := MatchEngine.base_spawn_hexes(game.state, seat, supply)
		var chosen := SkirmishAI._choose_spawn_hex_for_card(
			game, seat, card, hq_key, hq, supply, bases, game.get_view_for_player(seat, false)
		)
		_check(chosen == HexMath.key(hq + forward), "A full HQ deploys toward the front for seat %d" % seat)

		# On an odd row the upper forward hex has a different column offset for each seat.
		var outpost := Vector2i(hq.x + 2 * forward.x, 3)
		var key := HexMath.key(outpost)
		game.state.map.tiles[key].facility = game._instantiate_entity(_db.get_card("riv_outpost"), seat)
		_place(game, seat, key, "riv_grunts")
		_place(game, seat, HexMath.key(outpost + forward), "riv_grunts")
		supply = game.compute_supplied_hexes(seat)
		bases = MatchEngine.base_spawn_hexes(game.state, seat, supply)
		chosen = SkirmishAI._choose_spawn_hex_for_card(
			game, seat, card, key, hq, supply, bases, game.get_view_for_player(seat, false)
		)
		var diagonal := outpost + Vector2i(1 - seat, -1)
		_check(chosen == HexMath.key(diagonal), "A blocked approach mirrors the diagonal for seat %d" % seat)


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
	_place(game, 0, "7,4", "riv_grunts")
	view = game.get_view_for_player(0, false)
	_check(game.attack_targets(0, gun, view).has("8,4"), "Spotter opens a legal artillery shot")
	_check(DistilledNeuralAI._select_order(game, 0, view, orders, scores) == cover,
		"The student keeps the gun available and can use a smoke card instead")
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
