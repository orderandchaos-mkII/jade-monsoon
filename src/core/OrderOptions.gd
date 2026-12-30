class_name OrderOptions
extends RefCounted

## Shared order generation. The AI prunes low-value targets, but conditional
## passing must count every legal order, even if a bot would never choose it.
const RES_KEYS := ["manpower", "alloy", "juice", "resin"]


static func summary(engine: MatchEngine, view: Dictionary, player_idx: int) -> Dictionary:
	var orders: Array[Dictionary] = []
	collect(engine, view, player_idx, orders, true)
	var result := {"can_act": false, "cards": {}, "verbs": {}, "armies": {}, "attacks": {}, "silos": {}}
	for order in orders:
		var verb: String = order["type"]
		if verb == "PASS":
			continue
		result["can_act"] = true
		result["verbs"][verb] = true
		if order.has("card_index"):
			# Identical copies share legality, including foil variants.
			result["cards"][view["players"][player_idx]["hand"][order["card_index"]]["id"]] = true
		if order.has("army_id"):
			var aid: String = order["army_id"]
			result.armies.get_or_add(aid, {})[order.get("op", verb)] = true
			if verb == "STAGE_ATTACK":
				result.attacks.get_or_add(aid, {})[order.target_key] = true
		if verb == "SILO_BOMBARD":
			result.silos.get_or_add(order.from_key, {})[order.target_key] = true
	return result


static func collect(engine: MatchEngine, view: Dictionary, player_idx: int, out: Array[Dictionary], exhaustive := false) -> void:
	var state := engine.state
	var operations: bool = state.get("order_phase") == "operations"
	var attacks: bool = state.get("order_phase") == "attacks"
	if state.phase != "action" or not (operations or attacks) or player_idx != state.active_player:
		return
	var p: Dictionary = state["players"][player_idx]
	var res: Dictionary = p["resources"]
	var tiles: Dictionary = state["map"]["tiles"]
	var width := int(state["map"]["width"])
	var height := int(state["map"]["height"])
	var enemy_idx := 1 - player_idx
	var hand: Array = p["hand"]
	var hand_limit := int(view["players"][player_idx]["hand_limit"])
	var supplied := engine.compute_supplied_hexes(player_idx, view) if operations else {}
	var vis_keys: Dictionary = view.get("visible_keys", {})
	var vis_armies: Dictionary = view.get("armies", {})

	# 1. Always legal: pass this order
	out.append({"type": "PASS"})

	# 2. Draw card (once per round)
	if operations and hand.size() < hand_limit and not p["deck"].is_empty() and not p.get("drew_this_round", false):
		out.append({"type": "DRAW_CARD"})

	# 3. Develop tactic
	if operations and not p.get("developed_this_round", false) and int(res.get("resin", 0)) >= MatchEngine.development_cost(p) and hand.size() < hand_limit:
		if MatchEngine.has_tactic_doctrine(state, player_idx) and MatchEngine.next_card_index(p.deck, ["tactic", "event"]) >= 0:
			out.append({"type": "DEVELOP_TACTIC"})

	# 4. Market convert (once per round)
	if operations and not bool(p.get("market_used_this_round", false)) and engine._player_has_facility_kind(player_idx, "market"):
		for rf in RES_KEYS:
			if int(res.get(rf, 0)) >= 2:
				for rt in RES_KEYS:
					if rf != rt:
						out.append({"type": "CONVERT_RESOURCE", "from": rf, "to": rt})

	# Precompute friendly armies, army-by-hex lookup, spawn facilities, and valid FOB hexes
	var my_armies: Array[Dictionary] = []
	var my_army_by_key: Dictionary = {}
	var enemy_army_by_key: Dictionary = {}
	for aid in state["armies"].keys():
		var ar: Dictionary = state["armies"][aid]
		var ak_i := HexMath.key(Vector2i(int(ar["x"]), int(ar["y"])))
		if int(ar["owner"]) == player_idx:
			my_armies.append(ar)
			my_army_by_key[ak_i] = ar
		else:
			enemy_army_by_key[ak_i] = ar

	var vis_enemy_by_key: Dictionary = {}
	for eaid in vis_armies.keys():
		var ea: Dictionary = vis_armies[eaid]
		if int(ea["owner"]) == enemy_idx:
			vis_enemy_by_key[HexMath.key(Vector2i(int(ea["x"]), int(ea["y"])))] = ea

	var plan := MatchEngine.deployment_plan(state, player_idx, supplied, vis_keys) if operations else null

	# 5. Hand cards (deduplicated by card ID — first index kept)
	var seen_card_ids: Dictionary = {}
	var fob_hexes_cached := false
	var fob_hexes: Array[String] = []

	for ci in range(hand.size() if operations else 0):
		var card: Dictionary = hand[ci]
		var cid := str(card.get("id", ""))
		if seen_card_ids.has(cid):
			continue
		seen_card_ids[cid] = true

		var ct := str(card.get("card_type", ""))
		var cost: Dictionary = card.get("cost", {})
		if not MatchEngine.can_afford(res, cost):
			continue

		if ct == "event":
			var timing := str(card.get("timing", ""))
			if timing == "action_or_pre":
				out.append({"type": "PLAY_SUPPLY_DROP", "card_index": ci})
			elif timing == "action_op":
				out.append({"type": "PLAY_OPERATION", "card_index": ci})
			elif MatchEngine.is_smoke_cover_card(card):
				for tk_s in tiles.keys():
					var vt_s: Dictionary = view["map"]["tiles"].get(tk_s, {})
					if str(vt_s.get("fog", "unexplored")) == "unexplored" or MatchEngine.is_tile_smoked(tiles[tk_s]):
						continue
					if exhaustive or _smoke_target(view, player_idx, tk_s, my_army_by_key, vis_enemy_by_key):
						out.append({"type": "SMOKE_HEX", "card_index": ci, "target_key": tk_s})
			continue

		if ct == "tech":
			if MatchEngine.can_attach_tech(state, player_idx):
				for ar in my_armies:
					if not ar["units"].is_empty() or not ar["hero"].is_empty():
						out.append({"type": "ATTACH_TECH", "card_index": ci, "army_id": str(ar["id"])})
			continue

		if ct == "facility":
			var fkind := str(card.get("facility_kind", ""))
			if MatchEngine.is_fob_kind(fkind):
				if not fob_hexes_cached:
					fob_hexes_cached = true
					for fk in tiles.keys():
						if MatchEngine.is_valid_fob_hex_in_state(state, player_idx, fk):
							fob_hexes.append(fk)
				for fk in fob_hexes:
					out.append({"type": "DEPLOY_CARD", "card_index": ci, "target_key": fk})
			else:
				for key in MatchEngine.spore_relay_targets(state, player_idx, card, supplied):
					out.append({"type": "DEPLOY_CARD", "card_index": ci, "target_key": key})
				for sk in supplied.keys():
					var t: Dictionary = tiles[sk]
					if not t.get("facility", {}).is_empty() or not t.get("enclave", {}).is_empty():
						continue
					if enemy_army_by_key.has(sk):
						continue
					# Supply can extend beyond scouting range. The player can only
					# select resource nodes they have discovered.
					if fkind == "collector" and view.map.tiles[sk].resource.is_empty():
						continue
					out.append({"type": "DEPLOY_CARD", "card_index": ci, "target_key": sk})
			continue

		if ct == "unit" or ct == "hero":
			var drops := MatchEngine.orbital_drop_targets(view, player_idx, card)
			var modes := MatchEngine.troop_deployment_modes(state, player_idx, card, plan, drops)
			for tk in modes:
				out.append({"type": "DEPLOY_CARD", "card_index": ci, "target_key": tk})

	# 6. Army actions: MOVE_ARMY, STAGE_ATTACK, UNLOAD_CARGO, TOGGLE_STEALTH, COVERT_OP, DEFOLIATE_HEX
	var can_pay_cov := operations and int(res.get("juice", 0)) >= MatchEngine.covert_cost(view, player_idx)
	var can_pay_juice: bool = int(res.get("juice", 0)) >= 1

	for ar in my_armies:
		var aid := str(ar["id"])
		var apos := Vector2i(int(ar["x"]), int(ar["y"]))

		# Unload cargo
		var cargo: Array = ar.get("cargo", [])
		if operations and not cargo.is_empty():
			var unload_hexes := engine.get_valid_unload_hexes(player_idx, aid)
			if not unload_hexes.is_empty():
				var seen_cargo: Dictionary = {}
				for cgi in range(cargo.size()):
					var cgid := str(cargo[cgi].get("id", cargo[cgi].get("card_id", "")))
					if seen_cargo.has(cgid):
						continue
					seen_cargo[cgid] = true
					for uh in unload_hexes:
						out.append({"type": "UNLOAD_CARGO", "army_id": aid, "cargo_index": cgi, "target_key": uh})

		# Re-cloaking prevents attacks this round. Breaking stealth is also a legal player order.
		if operations and (MatchEngine.can_army_enter_stealth(state, player_idx, ar) or (exhaustive and ar.get("stealthed", false))):
			out.append({"type": "TOGGLE_STEALTH", "army_id": aid})

		if operations:
			# Move
			var move_hexes := engine.get_valid_move_hexes(player_idx, aid, supplied)
			for mk in move_hexes.keys():
				out.append({"type": "MOVE_ARMY", "army_id": aid, "target_key": mk})

		else:
			# Attack (Fog-of-War safe: only attack hexes where player knows a hostile unit/facility/enclave exists!)
			var atk_hexes := engine.attack_targets(player_idx, aid, view)
			for ak in atk_hexes.keys():
				if _is_known_hostile(view, vis_enemy_by_key, ak, enemy_idx):
					out.append({"type": "STAGE_ATTACK", "army_id": aid, "target_key": ak})

			continue

		# Covert Ops
		if can_pay_cov and not ar.get("utility_used", false):
			var has_spy := engine._best_ability_stat(ar, "spy", "stealth") > 0
			var has_sab := engine._best_ability_stat(ar, "sabotage", "stealth") > 0
			var has_ass := engine._best_ability_stat(ar, "assassinate", "stealth") > 0
			if has_spy or has_sab or has_ass:
				for pos in HexMath.hexes_in_radius(apos, 2, width, height):
					var tk := HexMath.key(pos)
					var vt: Dictionary = view["map"]["tiles"].get(tk, {})
					var vfac: Dictionary = vt.get("facility", {})
					var has_efac := (not vfac.is_empty()) and int(vfac.get("owner", -1)) == enemy_idx
					if has_spy and has_efac:
						out.append({"type": "COVERT_OP", "army_id": aid, "op": "spy", "target_key": tk})
					if has_sab and has_efac and str(vfac.get("card_type", "")) != "hq":
						out.append({"type": "COVERT_OP", "army_id": aid, "op": "sabotage", "target_key": tk})
					if has_ass and vis_enemy_by_key.has(tk):
						var ea_c: Dictionary = vis_enemy_by_key[tk]
						if not ea_c.get("hero", {}).is_empty():
							out.append({"type": "COVERT_OP", "army_id": aid, "op": "assassinate", "target_key": tk})

		# Defoliate Hex (strip cover / expose stealth on non-clearing visible/explored tiles)
		if can_pay_juice and not ar.get("utility_used", false) and engine._best_ability_stat(ar, "defoliate", "attack") > 0:
			for pos in HexMath.hexes_in_radius(apos, 2, width, height):
				var tk := HexMath.key(pos)
				var vt: Dictionary = view["map"]["tiles"].get(tk, {})
				var ter := str(vt.get("terrain", "unknown"))
				if exhaustive or (ter != "clearing" and ter != "unknown"):
					out.append({"type": "DEFOLIATE_HEX", "army_id": aid, "target_key": tk})

		# Artillery / Mortar Smoke Shell (no Juice, mutually exclusive with firing HE this round)
		if MatchEngine.army_can_smoke(ar) and str(ar.get("committed_to", "")) == "" and not bool(ar.get("smoked_this_round", false)):
			var sm_rng := MatchEngine.get_army_attack_range(ar)
			for pos in HexMath.hexes_in_radius(apos, sm_rng, width, height):
				if pos == apos:
					continue
				var tk := HexMath.key(pos)
				if MatchEngine.is_tile_smoked(tiles[tk]):
					continue
				if exhaustive or _smoke_target(view, player_idx, tk, my_army_by_key, vis_enemy_by_key):
					out.append({"type": "SMOKE_HEX", "army_id": aid, "target_key": tk})

	# 7. Silo Bombardment
	if attacks and can_pay_juice:
		for sk in tiles.keys():
			var sfac: Dictionary = tiles[sk].get("facility", {})
			if sfac.is_empty() or int(sfac.get("owner", -1)) != player_idx or str(sfac.get("facility_kind", "")) != "silo":
				continue
			if int(sfac.get("disabled_rounds", 0)) > 0 or bool(sfac.get("fired_this_round", false)):
				continue
			if MatchEngine.is_tile_smoked(tiles[sk]):
				continue
			var spos := HexMath.parse_key(sk)
			for pos in HexMath.hexes_in_radius(spos, MatchEngine.SILO_BOMBARD_RANGE, width, height):
				var s_dist := HexMath.distance(spos, pos)
				if s_dist < MatchEngine.ARTILLERY_MIN_RANGE:
					continue
				var tk := HexMath.key(pos)
				if tk == sk or MatchEngine.is_tile_smoked(tiles[tk]):
					continue
				var vt: Dictionary = view["map"]["tiles"].get(tk, {})
				var target_fac: Dictionary = vt.get("facility", {})
				var has_efac := int(target_fac.get("owner", -1)) == enemy_idx and FogOfWar.facility_spotted(target_fac, tk, vis_keys)
				var has_e_gnd: bool = vis_enemy_by_key.has(tk) and not MatchEngine.is_flying_army(vis_enemy_by_key[tk])
				if has_efac or has_e_gnd:
					out.append({"type": "SILO_BOMBARD", "from_key": sk, "target_key": tk})

	# 8. Bribe Neutral Enclave
	if operations:
		for tk in view["map"]["tiles"].keys():
			var vt: Dictionary = view["map"]["tiles"][tk]
			if vt.get("enclave", {}).is_empty():
				continue
			var bcost := MatchEngine.effective_bribe_cost(view, player_idx, vt["enclave"]["bribe_cost"])
			if not MatchEngine.can_afford(res, bcost):
				continue
			var tpos := HexMath.parse_key(tk)
			for ar in my_armies:
				if HexMath.distance(Vector2i(int(ar["x"]), int(ar["y"])), tpos) <= 1:
					out.append({"type": "BRIBE_ENCLAVE", "target_key": tk})
					break


static func _smoke_target(view: Dictionary, player_idx: int, key: String, friendly: Dictionary, enemies: Dictionary) -> bool:
	if friendly.has(key) or view.map.tiles[key].is_grove:
		return true
	if enemies.has(key) and MatchEngine.get_army_attack_range(enemies[key]) >= 2:
		return true
	# An empty HQ can still be destroyed by ranged fire.
	return key == view.players[player_idx].hq_key and hq_under_ranged_threat(view, player_idx)


static func hq_under_ranged_threat(view: Dictionary, player_idx: int) -> bool:
	# Only consider spotted weapons. Enemy resources and spotters are private.
	var home: String = view.players[player_idx].hq_key
	var tiles: Dictionary = view.map.tiles
	if MatchEngine.is_tile_smoked(tiles[home]):
		return false
	var pos := HexMath.parse_key(home)
	var armies := MatchEngine.build_visible_armies_by_key(view.armies)
	for army in armies.values():
		if army.owner == player_idx or not MatchEngine.army_attack_available(army):
			continue
		var distance := HexMath.distance(Vector2i(army.x, army.y), pos)
		if distance >= 2 and distance <= MatchEngine.get_army_attack_range(army):
			if MatchEngine.check_attack_los(tiles, armies, army, home, armies.get(home, {})).ok:
				return true
	for key in view.visible_keys:
		var tile: Dictionary = tiles[key]
		var fac: Dictionary = tile.facility
		if fac.get("facility_kind") != "silo" or fac.owner == player_idx or fac.get("disabled_rounds", 0) > 0:
			continue
		if fac.get("fired_this_round", false) or MatchEngine.is_tile_smoked(tile):
			continue
		var distance := HexMath.distance(HexMath.parse_key(key), pos)
		if distance >= MatchEngine.ARTILLERY_MIN_RANGE and distance <= MatchEngine.SILO_BOMBARD_RANGE:
			return true
	return false


static func _is_known_hostile(view: Dictionary, vis_enemy_by_key: Dictionary, tk: String, enemy_idx: int) -> bool:
	if vis_enemy_by_key.has(tk):
		return true
	var vt: Dictionary = view["map"]["tiles"].get(tk, {})
	if not vt.get("enclave", {}).is_empty():
		return true
	var vfac: Dictionary = vt.get("facility", {})
	if not vfac.is_empty() and int(vfac.get("owner", -1)) == enemy_idx:
		return true
	return false
