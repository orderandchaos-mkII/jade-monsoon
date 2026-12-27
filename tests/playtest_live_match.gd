extends SceneTree

## Two seeded Standard matches with an observer on the shared simulation loop.
## godot --headless --path . --script tests/playtest_live_match.gd

const Simulation = preload("res://tests/simulation.gd")


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var db: Node = root.get_node("CardDB")
	db.ensure_loaded()
	for pairing in [[0, 2, 202601], [1, 3, 202602]]:
		var p0: Dictionary = db.starter_decks[pairing[0]]
		var p1: Dictionary = db.starter_decks[pairing[1]]
		var game_seed := int(pairing[2])
		print("\n=== Standard seed %d | P0 %s vs P1 %s ===" % [game_seed, p0.name, p1.name])
		var audit := Audit.new()
		var result := Simulation.play(db, p0, p1, game_seed, "standard", audit.observe)
		if result.is_empty():
			printerr("[FAIL] Live match audit failed for seed ", game_seed)
			quit(1)
			return
		audit.summarize(result)
	quit(0)


class Audit:
	var operations := [0, 0]
	var attacks := [0, 0]
	var passes := [0, 0]
	var forward_deploys := [0, 0]
	var first_fob := ["none", "none"]
	var battles_per_round := {}
	var peak_depth := 0
	var chained_battles := 0
	var effects := {}

	func observe(engine: MatchEngine, actor: int, action: Dictionary, before: Dictionary) -> bool:
		var state := engine.state
		var players: Array = state.players
		for seat in range(2):
			var view := engine.get_view_for_player(seat)
			var opponent: Dictionary = view.players[1 - seat]
			var actual: Dictionary = players[1 - seat]
			var spy := int(players[seat].spy_intel_rounds) > 0
			if opponent.intel_revealed != spy or opponent.hand != (actual.hand if spy else []) \
					or opponent.resources != (actual.resources if spy else {}):
				printerr("Incorrect opponent intel for P%d after %s in round %d" % [seat, action.type, state.round])
				return false

		var player: Dictionary = players[actor]
		var card: Dictionary = before.card
		if action.type == "BID_INITIATIVE" and state.phase == "action":
			_start_round(state)
		elif before.order_phase != "":
			if state.phase == "action" and state.active_player == actor:
				printerr("Initiative stuck on P%d after %s" % [actor, action.type])
				return false
			if action.type == "PASS":
				passes[actor] += 1
			elif before.order_phase == "operations":
				operations[actor] += 1
			elif before.order_phase == "attacks":
				attacks[actor] += 1

		if action.type == "DEPLOY_CARD":
			if MatchEngine.is_fob_kind(str(card.get("facility_kind", ""))) and first_fob[actor] == "none":
				first_fob[actor] = "R%d" % state.round
			if card.card_type in ["unit", "hero"]:
				# Range alone cannot distinguish drop pods from a base or a carrier.
				if HexMath.distance(HexMath.parse_key(player.hq_key), HexMath.parse_key(action.target_key)) > 1:
					forward_deploys[actor] += 1
		if action.type == "COMBAT_RESPONSE" and action.choice != "pass":
			# A response can resolve immediately without another priority window.
			peak_depth = maxi(peak_depth, int(before.stack_depth) + 1)
		if action.type in ["COMBAT_RESPONSE", "PLAY_SUPPLY_DROP"] and not card.is_empty():
			var effect: String = card.effect.type
			effects[effect] = int(effects.get(effect, 0)) + 1
		if state.combat.get("resolved", false):
			_record_battle(state.round, state.combat)
		return true

	func _start_round(state: Dictionary) -> void:
		var players: Array = state.players
		for seat in range(2):
			if state.round == 1:
				var hand: Array = players[seat].hand.map(func(card): return card.id)
				print("Opening hand P%d | %s" % [seat, ", ".join(hand)])
		print("R%02d | VP %d-%d | P%d takes initiative" % [
			state.round, players[0].vp, players[1].vp, state.initiative.winner,
		])

	func _record_battle(round_num: int, combat: Dictionary) -> void:
		battles_per_round[round_num] = int(battles_per_round.get(round_num, 0)) + 1
		if peak_depth >= 2:
			chained_battles += 1
		print("  [%s] P%d attacks | Rolled hits/blocks %d/%d | Losses (att/def) %d/%d | Peak stack %d" % [
			combat.target_key, combat.attacker_idx, combat.att_roll.hits, combat.def_roll.total_blocks,
			combat.att_losses.size(), combat.def_losses.size(), peak_depth,
		])
		peak_depth = 0

	func summarize(result: Dictionary) -> void:
		var state: Dictionary = result.engine.state
		var players: Array = state.players
		print("[PASS] P%d wins in round %d (%s) | Final VP %d-%d" % [
			state.winner, state.round, state.win_type, players[0].vp, players[1].vp,
		])
		for seat in range(2):
			print("  P%d | Operations %d | Attacks %d | Passes %d | Units and heroes %d (%d beyond HQ range 1) | First FOB %s | Combat cards %d" % [
				seat, operations[seat], attacks[seat], passes[seat], players[seat].stats.units_deployed,
				forward_deploys[seat], first_fob[seat], result.stack[seat],
			])
		var multi := battles_per_round.values().filter(func(n): return n > 1).size()
		print("  Battles %d | Multi-battle rounds %d | Battles with stack depth 2+ %d" % [result.battles, multi, chained_battles])
		print("  Combat and supply cards played by effect (including countered cards) ", effects)
