extends SceneTree

## End-to-end desktop integration test: plays a full Blitz match with NeuralAIClient (P1)
## connected to ml/inference_server.py on 127.0.0.1:5577 vs SkirmishAI (P0).

const NeuralClient = preload("res://src/ai/NeuralAIClient.gd")


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var cdb: Node = root.get_node("CardDB")
	cdb.ensure_loaded()
	if not NeuralClient.is_available("127.0.0.1", 5577):
		printerr("[FAIL] NeuralAIClient could not connect to 127.0.0.1:5577")
		quit(1)
		return
	print("[PASS] Connected to local NeuralAI inference server at 127.0.0.1:5577")

	var eng := MatchEngine.new()
	var init_r := eng.init_match({
		"map_preset": "blitz",
		"seed": 424242,
		"decks": [cdb.starter_decks[0], cdb.starter_decks[2]],
		"player_names": ["SkirmishAI", "NeuralAI"],
	}, cdb)
	if not init_r["ok"]:
		printerr("[FAIL] init_match: ", init_r["error"])
		quit(1)
		return

	var neural_turns := 0
	var neural_ms_total := 0
	var steps := 0
	while eng.state["phase"] != "game_over" and steps < 1800:
		steps += 1
		var ph := str(eng.state["phase"])
		if ph == "combat_resolved":
			eng.execute_action(0, {"type": "CONTINUE_COMBAT"})
			continue
		var pidx := -1
		if ph == "initiative_bid":
			pidx = 0 if not bool(eng.state["players"][0]["bid_submitted"]) else 1
		elif ph == "combat_order" or ph == "action":
			pidx = int(eng.state["active_player"])
		elif ph == "combat_priority":
			var side := str(eng.state["combat"].get("awaiting_priority", ""))
			pidx = int(eng.state["combat"]["defender_idx"]) if side == "defender" else int(eng.state["combat"]["attacker_idx"])
		if pidx < 0:
			break

		var act: Dictionary = {}
		if pidx == 1:
			var t0 := Time.get_ticks_msec()
			act = NeuralClient.choose_action(eng, 1, "127.0.0.1", 5577)
			neural_ms_total += (Time.get_ticks_msec() - t0)
			if act.is_empty():
				printerr("[FAIL] NeuralClient returned empty action in phase=", ph)
				quit(1)
				return
			neural_turns += 1
		else:
			if ph == "initiative_bid":
				act = SkirmishAI.choose_initiative_bid(eng, 0)
			elif ph == "combat_order":
				act = SkirmishAI.choose_next_battle(eng, 0)
			elif ph == "combat_priority":
				act = SkirmishAI.choose_combat_response(eng, 0)
			else:
				act = SkirmishAI.choose_next_action(eng, 0)

		var er := eng.execute_action(pidx, act)
		if not er["ok"]:
			printerr("[FAIL] Action rejected (p=%d, ph=%s): %s -> %s" % [pidx, ph, str(act), str(er.get("error", ""))])
			quit(1)
			return

	NeuralClient.disconnect_client()
	if eng.state["phase"] != "game_over" or neural_turns == 0 or eng.state["winner"] not in [0, 1]:
		printerr("[FAIL] Neural match did not finish after ", steps, " steps")
		quit(1)
		return
	var avg_ms := float(neural_ms_total) / maxf(1.0, float(neural_turns))
	var w := int(eng.state["winner"])
	print("[PASS] Full Blitz match completed in %d steps (Round %d)!" % [steps, int(eng.state["round"])])
	print("  Winner        : %s (%s)" % [str(eng.state["players"][w]["name"]), str(eng.state["win_reason"])])
	print("  NeuralAI turns: %d | avg end-to-end latency: %.1f ms/turn | final win_prob: %.1f%%" % [
		neural_turns, avg_ms, NeuralClient.get_last_win_prob() * 100.0
	])
	quit(0)
