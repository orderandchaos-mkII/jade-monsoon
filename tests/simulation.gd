extends RefCounted

## Shared match loop for the balance reports and the live playtest audit.
## Optional observers inspect accepted actions and return false to fail the run.

const STEP_LIMIT := 1800


static func games_per_pair(default_seeds: int) -> int:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--seeds="):
			var count := arg.trim_prefix("--seeds=")
			if not count.is_valid_int() or int(count) < 1:
				printerr("--seeds must be a positive integer")
				return 0
			return 2 * int(count)
	return 2 * default_seeds


# Equal round-robin schedules let both reports fit the same Bradley-Terry
# ratings from win totals. A virtual draw against 1000 keeps sweeps finite.
static func ratings(wins: Array[int], games_per_opponent: int) -> Array[float]:
	var result: Array[float] = []
	result.resize(wins.size())
	result.fill(1000.0)
	for _iteration in range(80):
		var strengths: Array[float] = []
		for value in result:
			strengths.append(pow(10.0, (value - 1000.0) / 400.0))
		var total := 0.0
		for i in range(wins.size()):
			var denominator := 1.0 / (strengths[i] + 1.0)
			for j in range(wins.size()):
				if i != j:
					denominator += games_per_opponent / (strengths[i] + strengths[j])
			result[i] = 400.0 * log((wins[i] + 0.5) / denominator) / log(10.0)
			total += result[i]
		for i in range(wins.size()):
			result[i] += 1000.0 - total / wins.size()
	return result


static func play(cdb: Node, deck0: Dictionary, deck1: Dictionary, game_seed: int, preset: String = "standard", observe: Callable = Callable()) -> Dictionary:
	var engine := MatchEngine.new()
	var init := engine.init_match({
		"map_preset": preset, "seed": game_seed,
		"decks": [deck0, deck1], "player_names": [deck0["name"], deck1["name"]],
	}, cdb)
	if not init["ok"]:
		printerr(init["error"])
		return {}

	var state := engine.state
	var drawn := [{}, {}]
	var opening := [false, false]
	var stack := [0, 0]
	var battles := 0
	var covert := 0
	var step := 0
	while state["phase"] != "game_over":
		if step >= STEP_LIMIT:
			printerr("Match stalled after ", step, " steps in ", state["phase"])
			return {}
		step += 1
		for seat in range(2):
			var player: Dictionary = state["players"][seat]
			if state["round"] == 1 and player["stats"]["units_deployed"] > 0:
				opening[seat] = true
			for card in player["hand"]:
				drawn[seat][card["id"]] = true

		var actor := int(state["active_player"])
		var action: Dictionary
		match state["phase"]:
			"initiative_bid":
				actor = 1 if state["players"][0]["bid_submitted"] else 0
				action = SkirmishAI.choose_initiative_bid(engine, actor)
			"action":
				action = SkirmishAI.choose_next_action(engine, actor)
			"combat_order":
				action = SkirmishAI.choose_next_battle(engine, actor)
			"combat_priority":
				var combat: Dictionary = state["combat"]
				actor = int(combat[str(combat["awaiting_priority"]) + "_idx"])
				action = SkirmishAI.choose_combat_response(engine, actor)
			"combat_resolved":
				actor = 0
				action = {"type": "CONTINUE_COMBAT"}
			_:
				printerr("Unexpected phase ", state["phase"])
				return {}
		# The hand, order phase and stack can all change within a single accepted move.
		var before: Dictionary
		if observe.is_valid():
			var hand: Array = state["players"][actor]["hand"]
			var index := int(action.get("card_index", -1))
			before = {
				"card": hand[index] if index >= 0 and index < hand.size() else {},
				"order_phase": state.order_phase,
				"stack_depth": state["combat"].get("stack", []).size(),
			}
		var result := engine.execute_action(actor, action)
		if not result["ok"]:
			printerr("Step ", step, " rejected for seat ", actor, ": ", action, " ", result["error"])
			return {}
		if observe.is_valid() and not observe.call(engine, actor, action, before):
			return {}
		# Destroying an HQ goes straight to game_over without a Continue action.
		if state["combat"].get("resolved", false):
			battles += 1
		match action["type"]:
			"COVERT_OP":
				covert += 1
			"COMBAT_RESPONSE":
				if action.get("choice") in ["card", "event", "tactic"]:
					stack[actor] += 1
	if state["winner"] not in [0, 1] or state["win_type"] not in ["vp", "hq", "round_limit"]:
		printerr("Unexpected match result: winner ", state["winner"], ", type ", state["win_type"])
		return {}
	return {
		"engine": engine, "steps": step, "drawn": drawn, "opening": opening,
		"stack": stack, "battles": battles, "covert": covert,
	}
