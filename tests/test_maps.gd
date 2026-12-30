extends SceneTree

## Check the actual board, independent of the generator's reflection formula.
## godot --headless --path . --script tests/test_maps.gd -- 1000

func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var db := root.get_node("CardDB")
	db.ensure_loaded()
	var args := OS.get_cmdline_user_args()
	var samples := maxi(1, int(args[0])) if not args.is_empty() else 64
	for preset in MapGenerator.PRESETS:
		for map_seed in range(1, samples + 1):
			var board := MapGenerator.generate(preset, map_seed)
			var problem := _check_board(board)
			if map_seed == 1 and board != MapGenerator.generate(preset, map_seed):
				problem = "same seed produced different boards"
			if problem == "":
				problem = _check_river_landings(board, db)
			if problem != "":
				printerr("[FAIL] %s seed %d: %s" % [preset, map_seed, problem])
				quit(1)
				return
		print("[PASS] ", preset, " · ", samples, " maps with equal starts, paired resources and river landings")
	quit()


func _check_board(board: Dictionary) -> String:
	var preset: Dictionary = MapGenerator.PRESETS[board.preset]
	if board.tiles.size() != board.width * board.height:
		return "unexpected tile count"
	var left: Vector2i = board.hq_spawns[0]
	var right: Vector2i = board.hq_spawns[1]
	var starters := [{}, {}]
	var enclaves := 0
	var groves := 0
	var caches := 0
	for k in board.tiles:
		var tile: Dictionary = board.tiles[k]
		var pos := HexMath.parse_key(k)
		var dl := HexMath.distance(pos, left)
		var dr := HexMath.distance(pos, right)
		if tile.is_grove:
			groves += 1
			if tile.resource != {"type": "resin", "yield": 2} or not tile.enclave.is_empty():
				return "invalid grove at " + k
		if not tile.enclave.is_empty():
			enclaves += 1
			if mini(dl, dr) <= 2 or tile.resource.is_empty():
				return "enclave too close or without a resource at " + k
		if tile.resource.is_empty():
			continue
		if tile.resource.yield == 1:
			starters[0 if dl < dr else 1][tile.resource.type] = mini(dl, dr)
		elif not tile.is_grove:
			caches += 1

		# Reflect the axial column (vertical reflection sends q to -q-r).
		var axial := HexMath.offset_to_axial(pos)
		var axis := HexMath.offset_to_axial(left).x + HexMath.offset_to_axial(right).x
		var other := HexMath.axial_to_offset(Vector2i(axis + left.y - axial.x - axial.y, axial.y))
		var pair: Dictionary = board.tiles.get(HexMath.key(other), {})
		if pair.is_empty() or dl != HexMath.distance(other, right):
			return "unmatched reach at " + k
		for field in ["resource", "enclave", "terrain", "is_grove"]:
			if tile[field] != pair[field]:
				return "unpaired %s at %s" % [field, k]
	var expected := {"manpower": 1, "alloy": 1, "juice": 2, "resin": 2}
	if starters[0] != expected or starters[1] != expected:
		return "invalid starting rings " + str(starters)
	if enclaves != preset.enclaves or groves != preset.groves or caches != 16:
		return "incorrect counts of enclaves, groves or caches"
	return ""


func _check_river_landings(board: Dictionary, db: Node) -> String:
	# Use the same board players receive, including terrain, enclaves, supply
	# and sight. A river in the ordinary HQ spawn ring grants no extra route.
	var state := {"map": board, "players": [], "armies": {}, "round": 1}
	for seat in 2:
		var key := HexMath.key(board.hq_spawns[seat])
		state.players.append({"hq_key": key})
		var hq: Dictionary = db.get_card("riv_hq_mekong").duplicate()
		hq.owner = seat
		board.tiles[key].facility = hq
	var supplied := MatchEngine.supply_by_player(state)
	for seat in 2:
		var sight: Dictionary = FogOfWar.compute_visibility(state, seat).visible
		var plan := MatchEngine.deployment_plan(state, seat, supplied[seat], sight)
		var modes := MatchEngine.troop_deployment_modes(state, seat, db.get_card("riv_grunts"), plan, {})
		if not modes.values().has("river_landing"):
			return "no river landing for seat %d with Command Barge Mekong-4" % seat
	return ""
