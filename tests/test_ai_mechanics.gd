extends "res://tests/test_visibility.gd"

## Every hand card gets its own affordable position. The embedded student gets
## a free choice. If it declines, separately exercise the corresponding legal
## order. A successful forced play is a rules check, never evidence of AI use.
const Playbook = preload("res://tools/playbook.json")
const Parity = preload("res://tests/test_student_parity.gd")
const Personality = DistilledNeuralAI.Personality

var _student: DistilledNeuralAI
var _dump: FileAccess
var _offered := {}
var _chosen := {}
var _tested := {}
var _headquarters := {}
var _encodings := {}
var _cases := 0


func _run() -> void:
	_db = root.get_node("CardDB")
	_db.ensure_loaded()
	var weights := DistilledNeuralAI.DEFAULT_WEIGHTS_PATH
	var dump_path := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--weights="):
			weights = arg.trim_prefix("--weights=")
		elif arg.begins_with("--dump-parity="):
			dump_path = arg.trim_prefix("--dump-parity=")
	_student = DistilledNeuralAI.new(weights)
	_test_direct_scoring()
	if not _student.is_available():
		printerr("[FAIL] Could not load student from ", weights)
		quit(1)
		return
	if not dump_path.is_empty():
		_dump = FileAccess.open(dump_path, FileAccess.WRITE)
		if _dump == null:
			printerr("[FAIL] Cannot open the mechanics parity file")
			quit(1)
			return
	_test_hq_estimate()
	_test_scientist()
	_test_order_inputs()
	_test_smoke_inputs()
	_test_hq_screen()
	if weights == DistilledNeuralAI.DEFAULT_WEIGHTS_PATH:
		_test_personalities()
	for card in _db.card_list:
		match card.card_type:
			"hq":
				_headquarters_case(card)
			"event", "tactic":
				var timing: String = card.get("timing", "post_roll")
				if timing != "action_op":
					for seat in 2:
						_battle_case(card, seat, timing in ["post_roll", "counter"])
						if timing == "any_stack":
							_battle_case(card, seat, true)
				if timing in ["action_op", "action_or_pre"] or MatchEngine.is_smoke_cover_card(card):
					_order_case(card)
			_:
				_order_case(card)
	var hand_count: int = _db.card_list.size() - _headquarters.size()
	_check(_tested.size() == hand_count, "Every non-HQ card was executed")
	_check(_offered.size() == hand_count, "Every non-HQ card was offered")
	if _dump != null:
		_check(_dump.get_position() > 0, "Saved mechanics parity samples")
		_dump.close()
	if "--details" in OS.get_cmdline_user_args():
		print("DETAILS ", JSON.stringify({"chosen": _chosen, "executed": _tested, "hq": _headquarters.keys()}))
	print("Embedded AI · %d HQs, %d cards executed in %d scenarios, %d distinct cards chosen freely in those fixtures" % [
		_headquarters.size(), _tested.size(), _cases, _chosen.size()])
	print("Mechanics · %d passed, %d failed" % [_passed, _failed])
	quit(int(_failed > 0))


func _sample(game: MatchEngine, seat: int) -> void:
	if _dump == null:
		return
	var obs := ObservationBuilder.build_observation(game, seat)
	var choices := ActionEnumerator.enumerate(game, seat, obs.view)
	var count: int = choices.actions.size()
	if count < 2:
		return
	var scores := _student.score_arrays(obs.grid, obs.global_vec, choices.feats, choices.coords, count)
	_check(is_finite(scores.v_obs), "Finite card position value")
	Parity.write_sample(_dump, scores, obs, choices)


func _test_direct_scoring() -> void:
	var game := _game(0)
	var obs := ObservationBuilder.build_observation(game, 0)
	var orders := ActionEnumerator.enumerate(game, 0, obs.view)
	var count: int = orders.actions.size()
	var scores := _student.score_arrays(obs.grid, obs.global_vec, orders.feats, orders.coords, count)
	_check(scores.get("logits", []).size() == count, "Direct scoring loads the embedded weights")
	_check(_student.score_arrays(obs.grid, obs.global_vec, orders.feats, orders.coords, count + 1).is_empty(),
		"An incomplete order batch cannot index past the last coordinate")
	var missing := DistilledNeuralAI.new("res://tests/nonexistent.jmnet")
	_check(missing.score_arrays(obs.grid, obs.global_vec, orders.feats, orders.coords, count).is_empty(),
		"Missing weights cannot produce a score")


func _test_personalities() -> void:
	# Same army, map and orders for every pilot. These particular choices
	# test the bundled student, not an arbitrary candidate under training.
	var blitz_advances := 0
	for scenario: String in ["defense", "opening", "0,3", "2,5"]:
		var threatened := scenario == "defense"
		var opening := scenario == "opening"
		var origin := "1,3" if threatened else ("4,3" if opening else "2,3")
		var game := _game(0)
		var me: Dictionary = game.state.players[0]
		me.drew_this_round = true
		me.developed_this_round = true
		me.market_used_this_round = true
		var infantry := _place(game, 0, origin, "riv_grunts")
		if threatened:
			me.hand = []
			var gun := _place(game, 1, "3,4", "sol_howitzer")
			game.state.armies[gun].stealthed = false
		elif opening:
			me.hand = [_db.get_card("riv_puff_mortar")]
		else:
			# A flanking attacker on either side of our HQ. There is no
			# deployment in hand to compete with moving the infantry.
			me.hand = [_db.get_card("riv_event_chaff")]
			_place(game, 1, scenario, "riv_grunts")
		_sample(game, 0)
		var rng_state := game.rng.state
		var baseline := _student.choose_action(game, 0)
		var choices := ActionEnumerator.choices(game, 0, game.get_view_for_player(0, false))
		_student.configure_personality(Personality.WARDEN if threatened else Personality.BLITZ, 123)
		var specialist := _student.choose_action(game, 0)
		_check(choices.has(specialist) and choices.has(baseline), "Both pilots choose legal orders")
		if threatened:
			_check(specialist.get("army_id") == infantry and specialist.get("target_key") == me.hq_key
				and baseline.get("target_key") != me.hq_key,
				"Warden moves a nearby defender onto the threatened HQ")
		else:
			var target := HexMath.parse_key(game.state.players[1].hq_key)
			var moves: bool = baseline.type == "MOVE_ARMY" and baseline.army_id == infantry
			_check(moves or (opening and baseline.type == "DEPLOY_CARD"),
				"Strategist moves the infantry or deploys the opening mortar")
			var reference := HexMath.parse_key(baseline.target_key if moves else origin)
			_check(specialist.type == "MOVE_ARMY" and specialist.army_id == infantry, "Blitz orders the infantry forward")
			var advance := HexMath.distance(reference, target) - HexMath.distance(
				HexMath.parse_key(specialist.get("target_key", origin)), target)
			if opening:
				_check(advance > 0, "Blitz gets infantry closer to the enemy HQ in the opening")
			else:
				_check(advance >= 0, "Blitz keeps up with Strategist in a flanking attack")
				blitz_advances += int(advance > 0)
		_student.configure_personality(Personality.STRATEGIST, 123)
		_check(game.rng.state == rng_state and _student.choose_action(game, 0) == baseline,
			"Restoring Strategist preserves the original decision and match randomness")
		_play(game, 0, specialist)
	_check(blitz_advances > 0, "Blitz moves the same infantry closer to the enemy HQ on at least one flank")


func _test_hq_estimate() -> void:
	# A custom map can put either HQ away from the usual spawn. A second
	# marker makes PyTorch and the embedded range scorer pick different HQs.
	var game := MatchEngine.new()
	var status := game.init_match({
		"decks": [_db.starter_decks[0], _db.starter_decks[2]], "seed": 73,
		"custom_map": {"width": 11, "height": 7, "hq_spawns": ["1,1", "9,5"]},
	}, _db)
	_check(status.ok, "Custom HQ fixture starts")
	const PLANE := ObservationBuilder.GRID_W * ObservationBuilder.GRID_H
	for revealed in [false, true]:
		game.state.reveal_all = revealed
		for seat in 2:
			game.state.phase = "action"
			game.state.order_phase = "operations"
			game.state.active_player = seat
			_sample(game, seat)
			var grid := ObservationBuilder.build_observation(game, seat, false).grid as PackedFloat32Array
			var targets := grid.slice(19 * PLANE, 20 * PLANE)
			var expected := Vector2i(9, 3) if seat == 0 else Vector2i(1, 3)
			if revealed:
				expected = game.state.map.hq_spawns[1 - seat]
			var pos := ObservationBuilder.canon_pos(expected, seat, 11, 7)
			_check(targets.count(1.0) == 1 and targets[pos.y * ObservationBuilder.GRID_W + pos.x] == 1.0,
				"Only one enemy HQ estimate for seat %d with reveal %s" % [seat, revealed])


func _test_scientist() -> void:
	var game := _game(0)
	var id := _place(game, 0, "1,4", "myc_drones")
	var me: Dictionary = game.state.players[0]
	# A Scientist permits a second attachment without a Lab.
	me.hand = [_db.get_card("myc_tech_carapace"), _db.get_card("myc_tech_sporesac")]
	var equip := {"type": "ATTACH_TECH", "card_index": 0, "army_id": id}
	_play(game, 0, equip)
	_check(not MatchEngine.can_attach_tech(game.state, 0), "One attachment before recruiting a Scientist")
	game.state.armies[id].hero = game._instantiate_entity(_db.get_card("myc_hero_singer"), 0)
	_play(game, 1, {"type": "PASS"})
	_check(ActionEnumerator.enumerate(game, 0).actions.has(equip), "Scientist unlocks another AI equipment order")
	_play(game, 0, equip)
	_check(game.state.armies[id].units[0].attached_tech.size() == 2, "Both Scientist attachments resolve")


func _test_order_inputs() -> void:
	var game := _game(0)
	var me: Dictionary = game.state.players[0]
	game.state.map.tiles[me.hq_key].facility = game._instantiate_entity(_db.get_card("kur_hq_penthouse"), 0)
	game.state.map.tiles["2,4"].facility = game._instantiate_entity(_db.get_card("rus_college"), 0)
	game.state.map.tiles["4,4"].facility = game._instantiate_entity(_db.get_card("sol_collector"), 1)
	me.deck = [_db.get_card("sol_tactic_salvo")]
	var id := _place(game, 0, "3,4", "kur_ghost")
	var orders: Array[Dictionary] = [
		{"type": "COVERT_OP", "army_id": id, "target_key": "4,4", "op": "spy"},
		{"type": "DEVELOP_TACTIC"},
	]
	for free in [true, false]:
		me.free_development = free
		me.free_covert_used = not free
		var view := game.get_view_for_player(0, false)
		var legal := ActionEnumerator.choices(game, 0, view)
		_check(legal.has(orders[0]) and legal.has(orders[1]), "Covert and development orders are both legal")
		var features := ActionEnumerator.encode(0, view, orders)
		var expected := 0.0 if free else 0.2
		_check(is_equal_approx(features.feats[31], expected), "Shadow Ledger changes the quoted Juice cost")
		_check(is_equal_approx(features.feats[ActionEnumerator.ACTION_DIM + 32], expected), "Free Doctrine changes the quoted Resin cost")

	var ward: Dictionary = _db.get_card("sol_tactic_aegis_vow")
	var combat := _battle(game, "sol_hero_kestrel", "sol_hero_cassian")
	game.state.combat = combat
	game.state.phase = "combat_priority"
	combat.min_att_dist = combat.def_max_range + 1
	orders = [{"type": "COMBAT_RESPONSE", "choice": "card", "card_index": 0}]
	for seat in 2:
		game.state.players[seat].hand = [ward]
		combat.awaiting_priority = "attacker" if seat == 0 else "defender"
		var view := game.get_view_for_player(seat, false)
		var features := ActionEnumerator.encode(seat, view, orders)
		var cancel := CombatResolver.ward_strength(ward.effect, combat.awaiting_priority, combat)
		_check(is_equal_approx(features.feats[54] * 3.0, cancel), "Ward protection matches the acting side")


func _test_smoke_inputs() -> void:
	var game := _game(0)
	var id := _place(game, 0, "2,4", "riv_puff_mortar")
	var army: Dictionary = game.state.armies[id]
	var tile: Dictionary = game.state.map.tiles["2,4"]
	const PLANE := ObservationBuilder.GRID_W * ObservationBuilder.GRID_H
	const CELL := 4 * ObservationBuilder.GRID_W + 2
	var grid := ObservationBuilder.build_observation(game, 0, false).grid as PackedFloat32Array
	_check(grid[35 * PLANE + CELL] == 1.0 and grid[32 * PLANE + CELL] > 1.0, "A fresh mortar has long reach")
	var move: Array[Dictionary] = [{"type": "MOVE_ARMY", "army_id": id, "target_key": "3,4"}]
	game.state.map.tiles["3,4"].smoke = {"owner": 1, "expires_round": game.state.round}
	_sample(game, 0)
	var projected := ActionEnumerator.encode(0, game.get_view_for_player(0, false), move)
	_check(projected.feats[50] == -1 and projected.feats[51] == 0, "Moving a mortar into smoke loses its shot")
	game.state.map.tiles["3,4"].smoke = {}
	tile.smoke = {"owner": 1, "expires_round": game.state.round}
	_sample(game, 0)
	grid = ObservationBuilder.build_observation(game, 0, false).grid
	_check(grid[32 * PLANE + CELL] == 0.0, "Smoke blocks an indirect-only weapon")
	army.hero = game._instantiate_entity(_db.get_card("sol_hero_kestrel"), 0)
	_sample(game, 0)
	grid = ObservationBuilder.build_observation(game, 0, false).grid
	_check(is_equal_approx(grid[32 * PLANE + CELL] * 3, 1.0), "A direct weapon still fires at adjacent targets in smoke")
	projected = ActionEnumerator.encode(0, game.get_view_for_player(0, false), move)
	_check(projected.feats[50] == 0 and projected.feats[51] == 1, "Leaving smoke restores full reach")
	tile.smoke = {}
	for flag in ["smoked_this_round", "cloaked_this_round"]:
		army[flag] = true
		grid = ObservationBuilder.build_observation(game, 0, false).grid
		_check(grid[35 * PLANE + CELL] == 0.0, "Attack readiness respects " + flag)
		army[flag] = false


func _test_hq_screen() -> void:
	var game := _game(0)
	var me: Dictionary = game.state.players[0]
	me.hand = [_db.get_card("merc_event_smoke")]
	var gun := _place(game, 0, "1,3", "riv_puff_mortar")
	var card := {"type": "SMOKE_HEX", "card_index": 0, "target_key": me.hq_key}
	var shell := {"type": "SMOKE_HEX", "army_id": gun, "target_key": me.hq_key}
	var quiet := ActionEnumerator.enumerate(game, 0)
	_check(not quiet.actions.has(card) and not quiet.actions.has(shell), "AI does not waste cover on an empty unthreatened HQ")
	var foe := _place(game, 1, "4,4", "sol_howitzer")
	game.state.armies[foe].stealthed = false
	var threatened := ActionEnumerator.enumerate(game, 0)
	_sample(game, 0)
	_check(threatened.actions.has(card) and threatened.actions.has(shell), "Both AI smoke sources can screen an exposed HQ")
	game.state.armies[foe].smoked_this_round = true
	_check(not ActionEnumerator.enumerate(game, 0).actions.has(card), "A spent battery cannot threaten the HQ")
	game.state.armies[foe].smoked_this_round = false
	_play(game, 0, card)
	_check(not MatchEngine.check_attack_los(game.state.map.tiles, {}, game.state.armies[foe], me.hq_key).ok,
		"Smoke on the HQ blocks incoming bombardment")


func _headquarters_case(card: Dictionary) -> void:
	for deck in Playbook.data:
		if deck.primary_faction != card.faction:
			continue
		var own: Dictionary = deck.duplicate(true)
		own.hq_id = card.id
		var game := MatchEngine.new()
		var status := game.init_match({"decks": [own, _db.starter_decks[0]], "seed": 73}, _db)
		_check(status.ok, "Start with " + card.name)
		if status.ok:
			var key: String = game.state.players[0].hq_key
			_check(game.state.map.tiles[key].facility.id == card.id, "Correct HQ for " + card.name)
			_play(game, 0, _student.choose_action(game, 0))
			_headquarters[card.id] = true
		return
	_check(false, "No faction deck for " + card.name)


func _order_case(card: Dictionary) -> void:
	var game := _game(0)
	var p: Dictionary = game.state.players[0]
	p.hand = [card.duplicate(true)]
	p.drew_this_round = true
	p.discard = [_db.get_card("riv_grunts"), _db.get_card("riv_hero_mac")]
	var aid := _place(game, 0, "4,4", "riv_grunts")
	game.state.armies[aid].moved_this_round = true
	var action := _select(game, 0, card, "operations")
	if action.is_empty():
		return
	var status := game.execute_action(0, action)
	_check(status.ok, card.name + " " + str(status.get("error", "")))
	if status.ok:
		_tested[card.id] = true
		if card.card_type == "tech":
			var unit: Dictionary = game.state.armies[aid].units[0]
			_check(unit.attached_tech.has(card.name), "Equipment applied for " + card.name)
			for ability in card.bonuses.get("abilities", []):
				_check(unit.abilities.has(ability), "Equipment grants " + ability)


func _battle_case(card: Dictionary, seat: int, rolled: bool) -> void:
	var game := _game(seat)
	var combat := _battle(game, "sol_hero_kestrel", "sol_hero_cassian")
	var side := "attacker" if seat == 0 else "defender"
	var other := "defender" if seat == 0 else "attacker"
	var p: Dictionary = game.state.players[seat]
	p.hand = [card.duplicate(true)]
	var enemy: Dictionary = game.state.players[1 - seat]
	enemy.hand.clear()
	combat.att_fate = 0
	combat.def_fate = 0
	if rolled:
		CombatResolver.roll_engagement_volleys(game.state, combat, game.rng)
	if card.get("timing") == "counter":
		enemy.hand.append(_db.get_card("sol_tactic_salvo"))
		enemy.resources = p.resources.duplicate()
		var start := CombatResolver.apply_priority_action(game.state, combat, other, "card", 0, game.rng)
		_check(start.ok, "Prepare target for " + card.name)
	game.state.combat = combat
	game.state.phase = "combat_priority"
	combat.awaiting_priority = side
	var action := _select(game, seat, card, combat.stage + "/" + side)
	if action.is_empty():
		return
	var result := game.execute_action(seat, action)
	_check(result.ok, card.name + " " + str(result.get("error", "")))
	if not result.ok:
		return
	for i in 12:
		if game.state.phase != "combat_priority":
			break
		var responder := 0 if combat.awaiting_priority == "attacker" else 1
		_play(game, responder, {"type": "COMBAT_RESPONSE", "choice": "pass"})
	_check(game.state.phase == "combat_resolved", "Window closed after " + card.name)
	for item in combat.get("resolved_stack", []):
		if item.card_id == card.id and item.status != "countered":
			_tested[card.id] = true
			return
	_check(false, "Missing resolution for " + card.name)


func _select(game: MatchEngine, seat: int, card: Dictionary, label: String) -> Dictionary:
	_cases += 1
	var view := game.get_view_for_player(seat, false)
	var actions := ActionEnumerator.choices(game, seat, view)
	var pick := _student.choose_action(game, seat)
	_sample(game, seat)
	_check(actions.has(pick), "Valid student order for " + card.name)
	var selected: bool = pick.get("card_index", -1) == 0
	if selected:
		_chosen.get_or_add(card.id, []).append(label)
	for action in actions:
		if action.get("card_index", -1) == 0:
			_offered[card.id] = true
			_check_card_input(card, ActionEnumerator.encode(seat, view, [action]).feats)
			return pick if selected else action
	_check(false, "No " + label + " play for " + card.name)
	return {}


func _check_card_input(card: Dictionary, features: PackedFloat32Array) -> void:
	# Compare the first offer in each repeatable position. Two names for
	# the same in-game effect can share an encoding. Different gameplay
	# effects must not reduce the choice to the order of cards in hand.
	var key := features.to_byte_array().hex_encode()
	var other: Dictionary = _encodings.get_or_add(key, card)
	if other.id == card.id:
		return
	var a := card.duplicate()
	var b := other.duplicate()
	for field in ["id", "name", "flavor", "foil_layers", "rarity", "deck_points", "faction"]:
		a.erase(field)
		b.erase(field)
	_check(a == b, "Indistinguishable actions for %s and %s" % [card.name, other.name])
