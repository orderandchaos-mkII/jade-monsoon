extends "res://tools/ml_worker.gd"

## Play through the actual embedded AI without fallback. Use --dump-parity=PATH
## for PyTorch comparisons or --all-matchups for a mirrored deck tournament.
## Use --opponent-weights=PATH to play another embedded model instead of SkirmishAI.

const DistilledAI = preload("res://src/ai/DistilledNeuralAI.gd")

var _student: DistilledAI
var _opponent: DistilledAI
var _dump: FileAccess
var _sampled := {}
var _turns := 0
var _inference_us := 0


func _check_dense_blocks() -> bool:
	# Include a zero input block and partial blocks on both axes. This catches
	# transposed weights and padding errors even when production widths align.
	var x := PackedFloat32Array([1, -2, 3, 0, 0, 0, 0, 0, -1, 2])
	var bias := PackedFloat32Array([-10, 8, -3, 20, 0])
	var weights := PackedFloat32Array()
	for i in range(x.size() * bias.size()):
		weights.append(i % 7 - 3)
	var layer := DistilledAI.Dense.new(weights, bias)
	var packed := DistilledAI.Dense.pack(x)
	var outputs := layer.apply(packed, false)
	var sparse := layer.apply(packed, false, true)
	var relu := layer.apply(packed)
	if outputs != sparse or outputs.size() != 2 or outputs[1] != Vector4(outputs[1].x, 0, 0, 0):
		return false
	for row in range(bias.size()):
		var expected := bias[row]
		for i in range(x.size()):
			expected += weights[row * x.size() + i] * x[i]
		if outputs[row / 4][row % 4] != expected or relu[row / 4][row % 4] != maxf(0, expected):
			return false
	return true


func _run() -> void:
	var args := _parse_args()
	var path: String = args.get("weights", DistilledAI.DEFAULT_WEIGHTS_PATH)
	_student = DistilledAI.new(path)
	if not _check_dense_blocks() or not _student.is_available():
		printerr("[FAIL] Could not initialize embedded inference from ", path)
		quit(1)
		return
	if args.has("opponent-weights"):
		_opponent = DistilledAI.new(args["opponent-weights"])
		if not _opponent.is_available():
			printerr("[FAIL] Could not initialize opponent from ", args["opponent-weights"])
			quit(1)
			return
	_cdb = root.get_node("CardDB")
	_cdb.ensure_loaded()
	_decks = _cdb.starter_decks + Roster.data["decks"]
	if args.has("dump-parity"):
		_dump = FileAccess.open(args["dump-parity"], FileAccess.WRITE)
		if _dump == null:
			printerr("[FAIL] Cannot write ", args["dump-parity"])
			quit(1)
			return

	var success := false
	if args.has("all-matchups"):
		success = _sweep(args)
	else:
		success = not _play("blitz", 12345, 0, 2, 1).is_empty()
	if _dump != null:
		_dump.close()
		if not _sampled.has("operations"):
			printerr("[FAIL] No Operations decision for numerical comparison")
			success = false
	if not success or _turns == 0:
		printerr("[FAIL] Student evaluation did not complete")
		quit(1)
		return
	print("[PASS] Embedded student finished. %.2f ms/decision across %d turns" % [
		float(_inference_us) / (1000 * _turns), _turns])
	quit(0)


func _sweep(args: Dictionary) -> bool:
	var preset := str(args.get("preset", "blitz"))
	var base_seed := int(args.get("seed", 4203000))
	var shards := int(args.get("shards", 1))
	var shard := int(args.get("shard", 0))
	var pairs := _decks.size() * (_decks.size() - 1) / 2
	if preset not in PRESET_NAMES or shard < 0 or shard >= shards or shards > pairs:
		printerr("[FAIL] Invalid preset or shard")
		return false
	var pair := -1
	var games := 0
	var wins := 0
	for a in range(_decks.size()):
		for b in range(a + 1, _decks.size()):
			pair += 1
			if pair % shards != shard:
				continue
			var game_seed := base_seed + 197 * pair + 13
			for seat in [0, 1]:
				for order in [[a, b], [b, a]]:
					var result := _play(preset, game_seed, order[0], order[1], seat)
					if result.is_empty():
						return false
					print(JSON.stringify(result))
					wins += int(result.winner == seat)
					games += 1
	print("%s shard %d/%d | %d/%d wins (%.2f%%)" % [preset, shard + 1, shards, wins, games, 100.0 * wins / games])
	return games == 4 * ((pairs - 1 - shard) / shards + 1)


func _match_engine() -> MatchEngine:
	return MatchEngine.new()


func _play(preset: String, game_seed: int, left: int, right: int, seat: int) -> Dictionary:
	var eng := _match_engine()
	var init := eng.init_match({
		"map_preset": preset, "seed": game_seed, "decks": [_decks[left], _decks[right]],
		"player_names": ["P0", "P1"],
	}, _cdb)
	if not init.ok:
		printerr("[FAIL] ", init.error)
		return {}
	var steps := 0
	while eng.state.phase != "game_over" and steps < _max_match_steps:
		steps += 1
		if _auto_advance_trivial(eng):
			continue
		var p := _next_actor_for_engine(eng)
		if p < 0:
			return {}
		var action: Dictionary
		if p == seat:
			var start := Time.get_ticks_usec()
			action = _student.choose_action(eng, p)
			_inference_us += Time.get_ticks_usec() - start
			_turns += 1
			if _dump != null and not _sample_decision(eng, p, action):
				return {}
		elif _opponent != null:
			action = _opponent.choose_action(eng, p)
		else:
			action = _skirmish_choose(eng, p)
		if action.is_empty():
			printerr("[FAIL] No action in ", eng.state.phase, " from seat ", p)
			return {}
		var reply := eng.execute_action(p, action)
		if not reply.ok:
			printerr("[FAIL] Rejected action in ", eng.state.phase, " ", action, " ", reply.error)
			return {}
	if eng.state.phase != "game_over" or eng.state.winner not in [0, 1]:
		return {}
	return {
		"sequence": {"map": preset, "seed": game_seed, "left": left, "right": right, "seat": seat},
		"winner": eng.state.winner, "win_type": eng.state.win_type, "r": eng.state.round, "steps": steps,
	}


func _sample_decision(eng: MatchEngine, p: int, action: Dictionary) -> bool:
	var phase: String = eng.state.order_phase if eng.state.phase == "action" else eng.state.phase
	# The opening Operations sample rarely has an enemy in sight. Also check
	# a real move against a visible enemy in the desktop and web parity tests.
	if phase == "operations" and _sampled.has(phase) and action.type == "MOVE_ARMY":
		phase = "contact"
	if _sampled.has(phase):
		return true
	var obs := ObsBuilder.build_observation(eng, p, false)
	if phase == "contact":
		var plane := ObsBuilder.GRID_W * ObsBuilder.GRID_H
		if not obs.grid.slice(28 * plane, 29 * plane).has(1.0):
			return true
	var choices := ActionEnum.enumerate(eng, p, obs.view)
	var count: int = choices.actions.size()
	if count < 2:
		return true
	var scores := _student.score_arrays(obs.grid, obs.global_vec, choices.feats, choices.coords, count)
	if not is_finite(scores.v_obs) or DistilledAI._select_order(eng, p, obs.view, choices.actions, scores) != action:
		return false
	_sampled[phase] = true
	write_sample(_dump, scores, obs, choices)
	return true


# The full match and the card fixtures share one replay format for PyTorch and WebAssembly.
static func write_sample(dump: FileAccess, scores: Dictionary, obs: Dictionary, choices: Dictionary) -> void:
	dump.store_32(choices.actions.size())
	dump.store_float(scores.v_obs)
	for values in [scores.logits, obs.grid, obs.global_vec, choices.feats, choices.coords]:
		dump.store_buffer(values.to_byte_array())
