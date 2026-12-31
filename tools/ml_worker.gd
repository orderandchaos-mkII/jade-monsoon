extends SceneTree

## Headless Godot ML Worker for Jade Monsoon.
## Modes (pass via user args after `--`):
##   1) --mode=selftest --games=20 --preset=blitz
##        Checks SkirmishAI decisions against the enumerator, samples legal actions,
##        canonical odd-r hex symmetry, and benchmarks simulation speed.
##   2) --mode=dump_bc --games=500 --preset=blitz --decks=starter --out=/tmp/bc.jmbin --seed=1000 --eps=0.05
##        Generates gzip-compressed binary trajectories of SkirmishAI vs SkirmishAI for Stage 1 BC + Value pretraining.
##   3) --mode=server --port=5555
##        Binary length-prefixed TCP environment server for parallel Colab RL / evaluation.
##
## Binary TCP Protocol (little-endian):
##   Client -> Server: [u32 payload_len][u8 cmd][payload...]
##     cmd 1 = RESET:  [i32 seed][i32 preset_id (0=blitz,1=standard,2=campaign)][i32 deck0][i32 deck1][i32 opp_mode][u8 flags]
##       Opponent modes: 0 controls both seats. 1/2 Skirmish, 3/4 Strategist,
##       5/6 Warden, 7/8 Blitz. Odd modes give the learner P0, even modes P1.
##     cmd 2 = STEP:   [i32 action_idx][u8 flags]
##       Flag bit 0 includes privileged critic inputs. Bit 1 requests smoke options.
##     cmd 3 = INFO:   (empty) -> returns schema constants + deck count
##     cmd 4 = QUIT:   (empty) -> shuts down cleanly
##   Server -> Client: [u32 payload_len][payload...]
##     For INFO:  [i32 version][i32 grid_c][i32 grid_h][i32 grid_w][i32 global_dim][i32 critic_dim][i32 action_dim][i32 num_decks]
##     For RESET/STEP:
##       [u8 done][i32 player_idx][i32 winner][i32 round][i32 vp0][i32 vp1][f32 hq0_hp][f32 hq1_hp][i32 n_actions][u8 step_ok]
##       If done == 0:
##         [f32 * GRID_SIZE][f32 * GLOBAL_DIM][f32 * CRITIC_DIM][f32 * n_actions * ACTION_DIM][i32 * n_actions * 4]
##         If requested: [u8 * n_actions] 0 other, 1 smoke shell, 2 shell costing a visible shot.

const Roster = preload("res://tools/simulation_roster.json")
const ActionEnum = preload("res://src/ai/ActionEnumerator.gd")
const ObsBuilder = preload("res://src/ai/ObservationBuilder.gd")
const SoloAI = preload("res://src/ai/DistilledNeuralAI.gd")
const SOLO_STYLES := [SoloAI.Personality.STRATEGIST, SoloAI.Personality.WARDEN, SoloAI.Personality.BLITZ]

const MAGIC_BC := "JMBC"
const PROTOCOL_VERSION := ObsBuilder.PROTOCOL_VERSION
const PRESET_NAMES := ["blitz", "standard", "campaign"]

const CMD_RESET := 1
const CMD_STEP := 2
const CMD_INFO := 3
const CMD_QUIT := 4

var _cdb: Node = null
var _decks: Array = []
var _rng := RandomNumberGenerator.new()

# Active server match state
var _engine: MatchEngine = null
var _opp_mode := 0
var _solo_rival := SoloAI.new()
var _cur_player: int = 0
var _cur_actions: Array[Dictionary] = []
var _match_steps: int = 0
var _max_match_steps: int = 1800


func _init() -> void:
	call_deferred("_run")


func _parse_args() -> Dictionary:
	var args := {}
	var raw := OS.get_cmdline_user_args()
	if raw.is_empty():
		raw = OS.get_cmdline_args()
	for a in raw:
		if a.begins_with("--"):
			var eq := a.find("=")
			if eq > 2:
				args[a.substr(2, eq - 2)] = a.substr(eq + 1)
			else:
				args[a.substr(2)] = "true"
	return args


func _run() -> void:
	_cdb = root.get_node("CardDB")
	_cdb.ensure_loaded()
	_decks = _cdb.starter_decks + Roster.data["decks"]
	for deck in _decks:
		var result := WardeckValidator.validate(deck, _cdb, WardeckValidator.DEFAULT_BUDGET)
		if not result["valid"]:
			printerr("Invalid roster deck ", deck["id"], ": ", result["errors"])
			quit(1)
			return

	var args := _parse_args()
	var mode := str(args.get("mode", "selftest"))

	if mode in ["selftest", "dump_bc"]:
		var preset := str(args.get("preset", "blitz"))
		var rotate_maps := mode == "dump_bc" and preset in ["mixed", "all"]
		if int(args.get("games", 1)) < 1 or (preset not in PRESET_NAMES and not rotate_maps):
			printerr("Expected a positive game count and a supported preset")
			quit(1)
			return
	match mode:
		"selftest":
			var ok := _run_selftest(int(args.get("games", 16)), str(args.get("preset", "blitz")))
			quit(0 if ok else 1)
		"dump_bc":
			var ok := _run_dump_bc(
				int(args.get("games", 100)),
				str(args.get("preset", "blitz")),
				str(args.get("decks", "all")),
				str(args.get("out", OS.get_cache_dir().path_join("jade_monsoon_bc.jmbin"))),
				int(args.get("seed", 10000)),
				float(args.get("eps", 0.05)),
				int(args.get("game-offset", 0))
			)
			quit(0 if ok else 1)
		"server":
			var port := int(args.get("port", 5555))
			quit(0 if _run_server(port) else 1)
		_:
			printerr("Unknown --mode=%s (expected selftest, dump_bc, or server)" % mode)
			quit(1)


# ------------------------------------------------------------------------------
# MODE 1: SELFTEST & SPEED BENCHMARK
# ------------------------------------------------------------------------------

func _run_selftest(num_games: int, preset: String) -> bool:
	print("=== JADE MONSOON ML WORKER SELFTEST (%d %s games, %d decks, roster v%d) ===" % [num_games, preset, _decks.size(), int(Roster.data["version"])])
	var failures := 0

	# 1. Verify exact odd-r 180-degree canonical hex isomorphism across all presets!
	for pname in PRESET_NAMES:
		var pinfo: Dictionary = MapGenerator.PRESETS[pname]
		var w: int = int(pinfo["width"])
		var h: int = int(pinfo["height"])
		for y in range(h):
			for x in range(w):
				var p := Vector2i(x, y)
				var cp: Vector2i = ObsBuilder.canon_pos(p, 1, w, h)
				if cp.x < 0 or cp.x >= ObsBuilder.GRID_W or cp.y < 0 or cp.y >= ObsBuilder.GRID_H:
					printerr("[FAIL] canon_pos out of bounds for %s (%s -> %s)" % [pname, str(p), str(cp)])
					failures += 1
				for nb in HexMath.neighbors(p, w, h):
					var cnb: Vector2i = ObsBuilder.canon_pos(nb, 1, w, h)
					var d := HexMath.distance(cp, cnb)
					if d != 1:
						printerr("[FAIL] canon_pos broke adjacency in %s: %s->%s vs %s->%s (dist=%d)" % [pname, str(p), str(cp), str(nb), str(cnb), d])
						failures += 1
						break
	if failures == 0:
		print("  [PASS] Odd-r 180-degree canonical hex isomorphism verified across blitz/standard/campaign")

	# 2. Verify 100% SkirmishAI action match + random legal action validity + benchmark speed
	var t0 := Time.get_ticks_msec()
	var total_decisions := 0
	var matched_skirmish := 0
	var missed_skirmish := 0
	var total_action_count := 0
	var max_action_count := 0
	var illegal_actions := 0
	var completed := 0
	_rng.seed = 4242

	for g in range(num_games):
		var d0_idx := g % _decks.size()
		var d1_idx := (g * 3 + 1) % _decks.size()
		if d1_idx == d0_idx:
			d1_idx = (d1_idx + 1) % _decks.size()
		var eng := MatchEngine.new()
		var res := eng.init_match({
			"map_preset": preset,
			"seed": 70000 + g * 97,
			"decks": [_decks[d0_idx], _decks[d1_idx]],
			"player_names": ["P0", "P1"],
		}, _cdb)
		if not res["ok"]:
			printerr("[FAIL] init_match failed: ", res["error"])
			failures += 1
			continue

		var steps := 0
		var do_random_probe := (g < 4) # First 4 games also execute random enumerated actions 15% of the time!
		while eng.state["phase"] != "game_over" and steps < _max_match_steps:
			steps += 1
			if _auto_advance_trivial(eng):
				continue
			var pidx := _next_actor_for_engine(eng)
			if pidx < 0:
				break
			var obs: Dictionary = ObsBuilder.build_observation(eng, pidx, true)
			var en: Dictionary = ActionEnum.enumerate(eng, pidx, obs["view"])
			var actions: Array[Dictionary] = en["actions"]
			if actions.is_empty():
				printerr("[FAIL] Empty legal actions in phase=%s p=%d" % [str(eng.state["phase"]), pidx])
				failures += 1
				break

			total_decisions += 1
			total_action_count += actions.size()
			max_action_count = maxi(max_action_count, actions.size())

			var expert_act := _skirmish_choose(eng, pidx)
			var hand: Array = eng.state["players"][pidx]["hand"]
			var m_idx: int = ActionEnum.match_action_index(actions, expert_act, hand)
			if m_idx >= 0:
				matched_skirmish += 1
			else:
				missed_skirmish += 1
				if missed_skirmish <= 8:
					printerr("  [MISS] phase=%s expert_act=%s (n_legal=%d)" % [str(eng.state["phase"]), str(expert_act), actions.size()])

			var exec_idx := m_idx if m_idx >= 0 else 0
			var was_random := false
			if do_random_probe and _rng.randf() < 0.15:
				exec_idx = _rng.randi_range(0, actions.size() - 1)
				was_random = true

			var er := eng.execute_action(pidx, actions[exec_idx])
			if not er["ok"]:
				illegal_actions += 1
				printerr("[FAIL] Enumerated action rejected by MatchEngine! phase=%s act=%s err=%s (random=%s)" % [
					str(eng.state["phase"]), str(actions[exec_idx]), str(er.get("error", "")), str(was_random)
				])
				failures += 1
				break

		if eng.state["phase"] == "game_over":
			completed += 1

	var elapsed := maxf(0.001, float(Time.get_ticks_msec() - t0) / 1000.0)
	var match_pct := 100.0 * float(matched_skirmish) / maxf(1.0, float(matched_skirmish + missed_skirmish))
	print("  Completed       : %d / %d games in %.2fs (%.2f games/s, %.0f decisions/s)" % [
		completed, num_games, elapsed, float(completed) / elapsed, float(total_decisions) / elapsed
	])
	print("  Action Space    : avg %.1f legal actions/step, max %d" % [
		float(total_action_count) / maxf(1.0, float(total_decisions)), max_action_count
	])
	print("  SkirmishAI Match: %d / %d (%.2f%%) | Missed: %d" % [matched_skirmish, matched_skirmish + missed_skirmish, match_pct, missed_skirmish])
	print("  Illegal Actions : %d" % illegal_actions)

	if illegal_actions > 0 or missed_skirmish > 0 or completed < num_games:
		failures += 1
	print("=== SELFTEST %s ===" % ("PASSED" if failures == 0 else "FAILED (%d issues)" % failures))
	return failures == 0


# ------------------------------------------------------------------------------
# MODE 2: FAST OFFLINE BC + VALUE DATASET DUMPER (GZIP BINARY)
# ------------------------------------------------------------------------------

func _run_dump_bc(num_games: int, preset: String, deck_mode: String, out_path: String, base_seed: int, eps: float, game_offset: int) -> bool:
	if game_offset < 0:
		printerr("Expected --game-offset to be nonnegative")
		return false
	if deck_mode not in ["all", "starter"] or not is_finite(eps) or eps < 0 or eps > 1:
		printerr("Expected --decks=all or starter and --eps between 0 and 1")
		return false
	var deck_pool: Array = _cdb.starter_decks if deck_mode == "starter" else _decks
	var n_decks := deck_pool.size()
	var t0 := Time.get_ticks_msec()
	_rng.seed = base_seed

	var raw_file := FileAccess.open(out_path, FileAccess.WRITE)
	if raw_file == null:
		printerr("Failed to open output file: ", out_path)
		return false

	# Write uncompressed header: MAGIC(4) + 7 int32 schema constants
	raw_file.store_buffer(MAGIC_BC.to_ascii_buffer())
	raw_file.store_32(PROTOCOL_VERSION)
	raw_file.store_32(ObsBuilder.GRID_C)
	raw_file.store_32(ObsBuilder.GRID_H)
	raw_file.store_32(ObsBuilder.GRID_W)
	raw_file.store_32(ObsBuilder.GLOBAL_DIM)
	raw_file.store_32(ObsBuilder.CRITIC_DIM)
	raw_file.store_32(ActionEnum.ACTION_DIM)

	var total_steps := 0
	var completed := 0
	var skipped := 0

	for g in range(num_games):
		var d0_idx := _rng.randi_range(0, n_decks - 1)
		var d1_idx := _rng.randi_range(0, n_decks - 1)
		var game_preset := preset
		if preset in ["mixed", "all"]:
			# Alternate across the entire dataset, including one-game shards.
			var map_count := 2 if preset == "mixed" else PRESET_NAMES.size()
			game_preset = PRESET_NAMES[(game_offset + g) % map_count]

		var eng := MatchEngine.new()
		var res := eng.init_match({
			"map_preset": game_preset,
			"seed": base_seed + g * 131 + 17,
			"decks": [deck_pool[d0_idx], deck_pool[d1_idx]],
			"player_names": ["P0", "P1"],
		}, _cdb)
		if not res["ok"]:
			skipped += 1
			continue

		var traj: Array = []
		var steps := 0
		while eng.state["phase"] != "game_over" and steps < _max_match_steps:
			steps += 1
			if _auto_advance_trivial(eng):
				continue
			var pidx := _next_actor_for_engine(eng)
			if pidx < 0:
				break
			var obs: Dictionary = ObsBuilder.build_observation(eng, pidx, true)
			var en: Dictionary = ActionEnum.enumerate(eng, pidx, obs["view"])
			var actions: Array[Dictionary] = en["actions"]
			if actions.is_empty():
				break

			var expert_act := _skirmish_choose(eng, pidx)
			var hand: Array = eng.state["players"][pidx]["hand"]
			var m_idx: int = ActionEnum.match_action_index(actions, expert_act, hand)

			if m_idx < 0:
				printerr("No legal action matches expert decision ", expert_act)
				break
			var exec_idx := m_idx

			# Optional light exploration so Value head sees diverse states while BC still learns expert target!
			if eps > 0.0 and actions.size() > 1 and _rng.randf() < eps:
				exec_idx = _rng.randi_range(0, actions.size() - 1)

			# Record only decisions with >= 2 choices (skip trivial 1-option steps)
			if actions.size() >= 2:
				traj.append({
					"n_actions": actions.size(),
					"chosen_idx": m_idx,
					"player_idx": pidx,
					"grid": obs["grid"],
					"global_vec": obs["global_vec"],
					"critic_vec": obs["critic_vec"],
					"feats": en["feats"],
					"coords": en["coords"],
				})

			var er := eng.execute_action(pidx, actions[exec_idx])
			if not er["ok"]:
				printerr("Rejected expert or exploration action: ", er.get("error", ""))
				break

		if eng.state["phase"] != "game_over":
			skipped += 1
			continue

		completed += 1
		var winner := int(eng.state["winner"])

		# Serialize entire game into one gzip-compressed chunk for fast streaming read & tiny disk size!
		var chunk := StreamPeerBuffer.new()
		chunk.put_32(traj.size())
		for rec in traj:
			var p_rec := int(rec["player_idx"])
			var outcome := 1.0 if p_rec == winner else -1.0
			chunk.put_32(int(rec["n_actions"]))
			chunk.put_32(int(rec["chosen_idx"]))
			chunk.put_32(p_rec)
			chunk.put_32(1) # Expert label.
			chunk.put_float(outcome)
			chunk.put_data((rec["grid"] as PackedFloat32Array).to_byte_array())
			chunk.put_data((rec["global_vec"] as PackedFloat32Array).to_byte_array())
			chunk.put_data((rec["critic_vec"] as PackedFloat32Array).to_byte_array())
			chunk.put_data((rec["feats"] as PackedFloat32Array).to_byte_array())
			chunk.put_data((rec["coords"] as PackedInt32Array).to_byte_array())
			total_steps += 1

		var comp := chunk.data_array.compress(FileAccess.COMPRESSION_GZIP)
		raw_file.store_32(comp.size())
		raw_file.store_buffer(comp)

		if (g + 1) % 50 == 0 or g == num_games - 1:
			var dt := maxf(0.001, float(Time.get_ticks_msec() - t0) / 1000.0)
			print("  [dump_bc] %d/%d games | %d steps | %.1fs (%.1f games/s)" % [
				completed, num_games, total_steps, dt, float(completed) / dt
			])

	# End-of-stream marker: 0-length chunk
	raw_file.store_32(0)
	raw_file.flush()
	var fsize_mb := float(raw_file.get_length()) / (1024.0 * 1024.0)
	var write_error := raw_file.get_error()
	raw_file.close()
	if write_error != OK or completed != num_games or total_steps == 0:
		printerr("Incomplete shard: %d/%d games, %d steps, file error %d" % [completed, num_games, total_steps, write_error])
		return false
	print("DUMP COMPLETE: %s (%.1f MB, %d games, %d steps, %d skipped)" % [out_path, fsize_mb, completed, total_steps, skipped])
	return true


# ------------------------------------------------------------------------------
# MODE 3: BINARY TCP ENVIRONMENT SERVER (RL SELF-PLAY & EVAL)
# ------------------------------------------------------------------------------

func _run_server(port: int) -> bool:
	if port < 1 or port > 65535:
		printerr("Expected a TCP port between 1 and 65535")
		return false
	var server := TCPServer.new()
	var err := server.listen(port, "127.0.0.1")
	if err != OK:
		printerr("TCPServer failed to listen on 127.0.0.1:%d (err=%d)" % [port, err])
		return false
	print("READY 127.0.0.1:%d" % port)

	# Wait for client connection
	var peer: StreamPeerTCP = null
	while peer == null:
		if server.is_connection_available():
			peer = server.take_connection()
			peer.set_no_delay(true)
			break
		OS.delay_msec(1)

	var running := true
	while running:
		peer.poll()
		var st := peer.get_status()
		if st != StreamPeerTCP.STATUS_CONNECTED:
			break
		if peer.get_available_bytes() < 4:
			OS.delay_usec(200)
			continue

		var len_arr := peer.get_data(4)
		if len_arr[0] != OK:
			break
		var hdr_buf := StreamPeerBuffer.new()
		hdr_buf.data_array = len_arr[1]
		var payload_len := hdr_buf.get_u32()
		if payload_len not in [1, 6, 22]:
			break

		var body_bytes := _read_exact(peer, int(payload_len))
		if body_bytes.size() != int(payload_len):
			break

		var req := StreamPeerBuffer.new()
		req.data_array = body_bytes
		var cmd := req.get_u8()
		var expected_length := {CMD_INFO: 1, CMD_RESET: 22, CMD_STEP: 6, CMD_QUIT: 1}
		if expected_length.get(cmd, 0) != payload_len:
			break

		match cmd:
			CMD_INFO:
				var resp := StreamPeerBuffer.new()
				resp.put_32(PROTOCOL_VERSION)
				resp.put_32(ObsBuilder.GRID_C)
				resp.put_32(ObsBuilder.GRID_H)
				resp.put_32(ObsBuilder.GRID_W)
				resp.put_32(ObsBuilder.GLOBAL_DIM)
				resp.put_32(ObsBuilder.CRITIC_DIM)
				resp.put_32(ActionEnum.ACTION_DIM)
				resp.put_32(_decks.size())
				_send_frame(peer, resp.data_array)

			CMD_RESET:
				var seed_v := req.get_32()
				var preset_id := req.get_32()
				var deck0 := req.get_32()
				var deck1 := req.get_32()
				_opp_mode = req.get_32()
				var flags := req.get_u8()
				if preset_id < 0 or preset_id >= PRESET_NAMES.size() or _opp_mode < 0 or _opp_mode > 2 + 2 * SOLO_STYLES.size() \
						or deck0 < 0 or deck0 >= _decks.size() or deck1 < 0 or deck1 >= _decks.size():
					_send_frame(peer, _reject_step())
					continue
				if _opp_mode >= 3:
					if not _solo_rival.is_available():
						_send_frame(peer, _reject_step())
						continue
					_solo_rival.configure_personality(SOLO_STYLES[(_opp_mode - 3) >> 1], seed_v)
				_engine = MatchEngine.new()
				_match_steps = 0
				var init_r := _engine.init_match({
					"map_preset": PRESET_NAMES[preset_id],
					"seed": seed_v,
					"decks": [_decks[deck0], _decks[deck1]],
					"player_names": ["P0", "P1"],
				}, _cdb)
				var step_ok := bool(init_r.get("ok", false))
				var out_bytes := _advance_and_pack(flags, step_ok)
				_send_frame(peer, out_bytes)

			CMD_STEP:
				var act_idx := req.get_32()
				var flags := req.get_u8()
				var step_ok := false
				if _engine != null and _engine.state["phase"] != "game_over" and act_idx >= 0 and act_idx < _cur_actions.size():
					var er := _engine.execute_action(_cur_player, _cur_actions[act_idx])
					step_ok = bool(er.get("ok", false))
					_match_steps += 1
				var out_bytes := _advance_and_pack(flags, step_ok)
				_send_frame(peer, out_bytes)

			CMD_QUIT:
				running = false
				_send_frame(peer, PackedByteArray([1]))

	peer.disconnect_from_host()
	server.stop()
	return true


func _reject_step() -> PackedByteArray:
	# Do not substitute another move and credit the learner for it.
	_cur_actions = []
	_engine = null
	return _pack_step_response(true, -1, {}, {}, false)


func _advance_and_pack(flags: int, step_ok: bool) -> PackedByteArray:
	# Advance past trivial phases and native opponent turns until the agent acts.
	if not step_ok or _engine == null:
		return _reject_step()
	while _engine.state["phase"] != "game_over" and _match_steps < _max_match_steps:
		if _auto_advance_trivial(_engine):
			_match_steps += 1
			continue
		var pidx := _next_actor_for_engine(_engine)
		if pidx < 0:
			return _reject_step()
		if _opp_mode != 0 and pidx == _opp_mode % 2:
			var s_act := _solo_rival.choose_action(_engine, pidx) if _opp_mode >= 3 else _skirmish_choose(_engine, pidx)
			if s_act.is_empty():
				return _reject_step()
			var sr := _engine.execute_action(pidx, s_act)
			if not sr["ok"]:
				return _reject_step()
			_match_steps += 1
			continue

		# Agent's turn! Build observation + legal actions.
		var obs: Dictionary = ObsBuilder.build_observation(_engine, pidx, (flags & 1) != 0)
		var en: Dictionary = ActionEnum.enumerate(_engine, pidx, obs["view"])
		var actions: Array[Dictionary] = en["actions"]
		if actions.is_empty():
			return _reject_step()
		# Auto-execute if only 1 legal action (saves round-trips & avoids 0-entropy PPO noise!)
		if actions.size() == 1:
			var sr1 := _engine.execute_action(pidx, actions[0])
			if not sr1["ok"]:
				return _reject_step()
			_match_steps += 1
			continue

		_cur_player = pidx
		_cur_actions = actions
		if flags & 2:
			en.smoke_options = SoloAI.smoke_options(_engine, pidx, obs.view, actions)
		return _pack_step_response(false, pidx, obs, en, true)

	if _engine.state["phase"] != "game_over":
		return _reject_step()
	_cur_actions = []
	return _pack_step_response(true, -1, {}, {}, true)


func _pack_step_response(done: bool, pidx: int, obs: Dictionary, en: Dictionary, step_ok: bool) -> PackedByteArray:
	var buf := StreamPeerBuffer.new()
	var st: Dictionary = _engine.state if _engine != null else {}
	var winner := int(st.get("winner", -1)) if done else -1
	var rnd := int(st.get("round", 1))
	var vp0 := int(st["players"][0]["vp"]) if st.has("players") else 0
	var vp1 := int(st["players"][1]["vp"]) if st.has("players") else 0
	var hq0 := _get_hq_hp_ratio(st, 0)
	var hq1 := _get_hq_hp_ratio(st, 1)
	var n_act := 0 if done else (en["actions"] as Array).size()

	buf.put_u8(1 if done else 0)
	buf.put_32(pidx)
	buf.put_32(winner)
	buf.put_32(rnd)
	buf.put_32(vp0)
	buf.put_32(vp1)
	buf.put_float(hq0)
	buf.put_float(hq1)
	buf.put_32(n_act)
	buf.put_u8(1 if step_ok else 0)

	if not done:
		buf.put_data((obs["grid"] as PackedFloat32Array).to_byte_array())
		buf.put_data((obs["global_vec"] as PackedFloat32Array).to_byte_array())
		buf.put_data((obs["critic_vec"] as PackedFloat32Array).to_byte_array())
		buf.put_data((en["feats"] as PackedFloat32Array).to_byte_array())
		buf.put_data((en["coords"] as PackedInt32Array).to_byte_array())
		if en.has("smoke_options"):
			buf.put_data(en.smoke_options)

	return buf.data_array


static func _get_hq_hp_ratio(st: Dictionary, pidx: int) -> float:
	if not st.has("players") or not st.has("map"):
		return 0.0
	var hq_k := str(st["players"][pidx].get("hq_key", ""))
	var fac: Dictionary = st["map"]["tiles"].get(hq_k, {}).get("facility", {})
	if fac.is_empty():
		return 0.0
	return float(int(fac.get("hp", 0))) / maxf(1.0, float(int(fac.get("max_hp", 6))))


static func _read_exact(peer: StreamPeerTCP, n: int) -> PackedByteArray:
	var out := PackedByteArray()
	var deadline := Time.get_ticks_msec() + 10000
	while out.size() < n:
		if Time.get_ticks_msec() >= deadline:
			return PackedByteArray()
		peer.poll()
		if peer.get_status() != StreamPeerTCP.STATUS_CONNECTED:
			return PackedByteArray()
		var avail := peer.get_available_bytes()
		if avail <= 0:
			OS.delay_usec(100)
			continue
		var want := mini(avail, n - out.size())
		var res := peer.get_data(want)
		if res[0] != OK:
			return PackedByteArray()
		out.append_array(res[1])
	return out


static func _send_frame(peer: StreamPeerTCP, payload: PackedByteArray) -> void:
	var hdr := StreamPeerBuffer.new()
	hdr.put_u32(payload.size())
	peer.put_data(hdr.data_array)
	peer.put_data(payload)


# ------------------------------------------------------------------------------
# SHARED ENGINE HELPERS
# ------------------------------------------------------------------------------

static func _auto_advance_trivial(eng: MatchEngine) -> bool:
	var ph := str(eng.state["phase"])
	if ph == "combat_resolved":
		eng.execute_action(0, {"type": "CONTINUE_COMBAT"})
		return true
	return false


static func _next_actor_for_engine(eng: MatchEngine) -> int:
	var ph := str(eng.state["phase"])
	match ph:
		"initiative_bid":
			if not bool(eng.state["players"][0]["bid_submitted"]):
				return 0
			if not bool(eng.state["players"][1]["bid_submitted"]):
				return 1
			return -1
		"combat_order", "action":
			return int(eng.state["active_player"])
		"combat_priority":
			var side := str(eng.state["combat"].get("awaiting_priority", ""))
			return int(eng.state["combat"]["defender_idx"]) if side == "defender" else int(eng.state["combat"]["attacker_idx"])
	return -1


static func _skirmish_choose(eng: MatchEngine, pidx: int) -> Dictionary:
	var ph := str(eng.state["phase"])
	match ph:
		"initiative_bid":
			return SkirmishAI.choose_initiative_bid(eng, pidx)
		"combat_order":
			return SkirmishAI.choose_next_battle(eng, pidx)
		"combat_priority":
			return SkirmishAI.choose_combat_response(eng, pidx)
		_:
			return SkirmishAI.choose_next_action(eng, pidx)
