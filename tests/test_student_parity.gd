extends SceneTree

## Play a deterministic full match and time embedded inference. With
## --dump-parity=PATH, save a real decision for ml/check_student.py.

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

	var cdb: Node = root.get_node("CardDB")
	cdb.ensure_loaded()
	var eng := MatchEngine.new()
	var init := eng.init_match({
		"map_preset": "blitz",
		"seed": 12345,
		"decks": [cdb.starter_decks[0], cdb.starter_decks[2]],
		"player_names": ["SkirmishAI", "DistilledStudent"],
	}, cdb)
	if not init["ok"]:
		printerr("[FAIL] ", init["error"])
		quit(1)
		return

	var turns := 0
	var total_us := 0
	var steps := 0
	var parity_dumped := false

	while eng.state["phase"] != "game_over" and steps < 1200:
		steps += 1
		var ph := str(eng.state["phase"])
		var pidx := -1
		if ph == "combat_resolved":
			pidx = 0
		elif ph == "initiative_bid":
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
			if actions.is_empty():
				printerr("[FAIL] No legal action for student in ", ph)
				quit(1)
				return
			if actions.size() == 1:
				act = actions[0]
			else:
				var t0 := Time.get_ticks_usec()
				var scored := DistilledAI.score_arrays(obs["grid"], obs["global_vec"], en["feats"], en["coords"], actions.size())
				total_us += (Time.get_ticks_usec() - t0)
				turns += 1
				var bidx := int(scored["best_idx"])
				if bidx < 0 or bidx >= actions.size() or not is_finite(scored["v_obs"]):
					printerr("[FAIL] Invalid neural prediction")
					quit(1)
					return
				act = actions[bidx]

				# Include both the scores and their inputs. Python uses the exported
				# quantized weights to isolate inference from quantization error.
				if dump_path != "" and not parity_dumped and ph == "action" and actions.size() >= 10:
					parity_dumped = true
					var f := FileAccess.open(dump_path, FileAccess.WRITE)
					if f == null:
						printerr("[FAIL] Cannot write ", dump_path)
						quit(1)
						return
					f.store_32(actions.size())
					f.store_float(float(scored["v_obs"]))
					f.store_buffer((scored["logits"] as PackedFloat32Array).to_byte_array())
					f.store_buffer((obs["grid"] as PackedFloat32Array).to_byte_array())
					f.store_buffer((obs["global_vec"] as PackedFloat32Array).to_byte_array())
					f.store_buffer((en["feats"] as PackedFloat32Array).to_byte_array())
					f.store_buffer((en["coords"] as PackedInt32Array).to_byte_array())
					f.close()
		else:
			if ph == "combat_resolved":
				act = {"type": "CONTINUE_COMBAT"}
			elif ph == "initiative_bid":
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

	if eng.state["phase"] != "game_over" or turns == 0 or eng.state["winner"] not in [0, 1]:
		printerr("[FAIL] Student match did not finish after ", steps, " steps")
		quit(1)
		return
	if dump_path != "" and not parity_dumped:
		printerr("[FAIL] No suitable decision for numerical comparison")
		quit(1)
		return
	var avg_ms := float(total_us) / (1000.0 * maxf(1.0, float(turns)))
	var w := int(eng.state["winner"])
	print("[PASS] Pure-GDScript Student match finished in %d steps (Round %d) | Winner: %s" % [
		steps, int(eng.state["round"]), str(eng.state["players"][w]["name"])
	])
	print("  Pure-GDScript latency: %.2f ms/turn across %d turns!" % [avg_ms, turns])
	quit(0)
