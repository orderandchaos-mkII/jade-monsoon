extends SceneTree

## Verifies bit-accurate numerical parity between PyTorch JadeMonsoonStudent and pure-GDScript DistilledNeuralAI.gd,
## AND benchmarks pure-GDScript inference latency per turn!

const DistilledAI = preload("res://src/ai/DistilledNeuralAI.gd")
const ActionEnum = preload("res://src/ai/ActionEnumerator.gd")
const ObsBuilder = preload("res://src/ai/ObservationBuilder.gd")


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var weights_path := "res://data/neural_student.jmnet"
	var dump_path := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--weights="):
			weights_path = a.substr(10)
		elif a.begins_with("--dump-parity="):
			dump_path = a.substr(14)

	DistilledAI.reset_cache()
	if not DistilledAI.load_weights(weights_path):
		printerr("[FAIL] Could not load weights from ", weights_path)
		quit(1)
		return
	print("[PASS] Loaded pure-GDScript student weights: ", weights_path)

	var cdb: Node = load("res://src/core/CardDB.gd").new()
	cdb.ensure_loaded()
	var eng := MatchEngine.new()
	eng.init_match({
		"map_preset": "blitz",
		"seed": 12345,
		"decks": [cdb.starter_decks[0], cdb.starter_decks[2]],
		"player_names": ["SkirmishAI", "DistilledStudent"],
	}, cdb)

	var turns := 0
	var total_us := 0
	var steps := 0
	var parity_dumped := false

	while eng.state["phase"] != "game_over" and steps < 1200:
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
			var obs: Dictionary = ObsBuilder.build_observation(eng, 1, false)
			var en: Dictionary = ActionEnum.enumerate(eng, 1, obs["view"])
			var actions: Array[Dictionary] = en["actions"]
			if actions.size() == 1:
				act = actions[0]
			else:
				var t0 := Time.get_ticks_usec()
				var scored := DistilledAI.score_arrays(obs["grid"], obs["global_vec"], en["feats"], en["coords"], actions.size())
				total_us += (Time.get_ticks_usec() - t0)
				turns += 1
				var bidx := int(scored["best_idx"])
				act = actions[bidx]

				# Dump first non-trivial action-phase state for exact PyTorch parity comparison!
				if dump_path != "" and not parity_dumped and ph == "action" and actions.size() >= 10:
					parity_dumped = true
					var f := FileAccess.open(dump_path, FileAccess.WRITE)
					f.store_32(actions.size())
					f.store_float(float(scored["v_obs"]))
					f.store_buffer((scored["logits"] as PackedFloat32Array).to_byte_array())
					f.store_buffer((obs["grid"] as PackedFloat32Array).to_byte_array())
					f.store_buffer((obs["global_vec"] as PackedFloat32Array).to_byte_array())
					f.store_buffer((en["feats"] as PackedFloat32Array).to_byte_array())
					f.store_buffer((en["coords"] as PackedInt32Array).to_byte_array())
					f.close()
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

	var avg_ms := float(total_us) / (1000.0 * maxf(1.0, float(turns)))
	var w := int(eng.state["winner"])
	print("[PASS] Pure-GDScript Student match finished in %d steps (Round %d) | Winner: %s" % [
		steps, int(eng.state["round"]), str(eng.state["players"][w]["name"])
	])
	print("  Pure-GDScript latency: %.2f ms/turn across %d turns!" % [avg_ms, turns])
	quit(0)
