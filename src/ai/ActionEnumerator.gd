class_name ActionEnumerator
extends RefCounted

const ObsBuilder = preload("res://src/ai/ObservationBuilder.gd")

## Single source of truth for legal action enumeration and candidate-action featurization.
## Shared identically by Desktop Teacher training, Desktop Inference, and future Browser Student distillation.

const ACTION_DIM := 68
const COORD_DIM := 4

const VERB_BID_INITIATIVE := 0
const VERB_CHOOSE_BATTLE := 1
const VERB_COMBAT_PASS := 2
const VERB_COMBAT_FATE := 3
const VERB_COMBAT_CARD := 4
const VERB_END_ACTION_PHASE := 5
const VERB_DRAW_CARD := 6
const VERB_DEVELOP_TACTIC := 7
const VERB_CONVERT_RESOURCE := 8
const VERB_PLAY_SUPPLY_DROP := 9
const VERB_PLAY_OPERATION := 10
const VERB_DEPLOY_UNIT := 11
const VERB_DEPLOY_HERO := 12
const VERB_DEPLOY_FACILITY := 13
const VERB_ATTACH_TECH := 14
const VERB_MOVE_ARMY := 15
const VERB_STAGE_ATTACK := 16
const VERB_UNLOAD_CARGO := 17
const VERB_TOGGLE_STEALTH := 18
const VERB_SILO_BOMBARD := 19
const VERB_COVERT_OP := 20
const VERB_BRIBE_ENCLAVE := 21
const VERB_DEFOLIATE_HEX := 22

const RES_KEYS := ["manpower", "alloy", "juice", "resin"]


static func enumerate(engine: MatchEngine, player_idx: int, view: Dictionary = {}) -> Dictionary:
	## Returns {
	##   "actions": Array[Dictionary],
	##   "feats": PackedFloat32Array (len = N * ACTION_DIM),
	##   "coords": PackedInt32Array (len = N * 4, [src_gx, src_gy, tgt_gx, tgt_gy] or -1),
	## }
	var v: Dictionary = view if not view.is_empty() else engine.get_view_for_player(player_idx)
	var state: Dictionary = engine.state
	var phase := str(state.get("phase", ""))
	var actions: Array[Dictionary] = []

	match phase:
		"initiative_bid":
			_enum_initiative_bids(state, player_idx, actions)
		"combat_order":
			_enum_combat_order(state, player_idx, actions)
		"combat_priority":
			_enum_combat_priority(state, player_idx, actions)
		"action":
			_enum_action_phase(engine, state, v, player_idx, actions)

	var n := actions.size()
	var feats := PackedFloat32Array()
	feats.resize(n * ACTION_DIM)
	feats.fill(0.0)
	var coords := PackedInt32Array()
	coords.resize(n * COORD_DIM)
	coords.fill(-1)

	var ctx := _build_featurize_context(engine, v, player_idx)
	for i in range(n):
		_featurize_action(engine, v, player_idx, ctx, actions[i], feats, i * ACTION_DIM, coords, i * COORD_DIM)

	return {
		"actions": actions,
		"feats": feats,
		"coords": coords,
	}


static func match_action_index(actions: Array[Dictionary], target_action: Dictionary, hand: Array) -> int:
	## Finds the index in `actions` matching `target_action` (handling duplicate card IDs in hand).
	var ttype := str(target_action.get("type", ""))
	for i in range(actions.size()):
		if _actions_equal(actions[i], target_action, hand, false):
			return i
	# Fallback: allow card_id equivalence when a policy chose a 2nd copy of the same card in hand
	for i in range(actions.size()):
		if _actions_equal(actions[i], target_action, hand, true):
			return i
	if ttype == "MOVE_ARMY":
		# MatchEngine routes MOVE_ARMY onto a hostile tile into STAGE_ATTACK
		var as_atk := target_action.duplicate()
		as_atk["type"] = "STAGE_ATTACK"
		for i in range(actions.size()):
			if _actions_equal(actions[i], as_atk, hand, true):
				return i
	return -1


static func _actions_equal(a: Dictionary, b: Dictionary, hand: Array, match_card_id: bool) -> bool:
	var ta := str(a.get("type", ""))
	if ta != str(b.get("type", "")):
		return false
	match ta:
		"BID_INITIATIVE":
			var ba: Dictionary = a.get("bid", {})
			var bb: Dictionary = b.get("bid", {})
			for rk in RES_KEYS:
				if int(ba.get(rk, 0)) != int(bb.get(rk, 0)):
					return false
			return true
		"CHOOSE_BATTLE":
			return str(a.get("target_key", "")) == str(b.get("target_key", ""))
		"COMBAT_RESPONSE":
			var ca := str(a.get("choice", ""))
			var cb := str(b.get("choice", ""))
			if ca != cb:
				return false
			if ca == "card" or ca == "tactic" or ca == "event":
				return _same_hand_card(int(a.get("card_index", -1)), int(b.get("card_index", -1)), hand, match_card_id)
			return true
		"END_ACTION_PHASE", "DRAW_CARD", "DEVELOP_TACTIC":
			return true
		"CONVERT_RESOURCE":
			return str(a.get("from", "")) == str(b.get("from", "")) and str(a.get("to", "")) == str(b.get("to", ""))
		"PLAY_SUPPLY_DROP", "PLAY_OPERATION":
			return _same_hand_card(int(a.get("card_index", -1)), int(b.get("card_index", -1)), hand, match_card_id)
		"DEPLOY_CARD":
			return str(a.get("target_key", "")) == str(b.get("target_key", "")) and _same_hand_card(int(a.get("card_index", -1)), int(b.get("card_index", -1)), hand, match_card_id)
		"ATTACH_TECH":
			return str(a.get("army_id", "")) == str(b.get("army_id", "")) and _same_hand_card(int(a.get("card_index", -1)), int(b.get("card_index", -1)), hand, match_card_id)
		"MOVE_ARMY", "STAGE_ATTACK", "DEFOLIATE_HEX":
			return str(a.get("army_id", "")) == str(b.get("army_id", "")) and str(a.get("target_key", "")) == str(b.get("target_key", ""))
		"SMOKE_HEX":
			if str(a.get("target_key", "")) != str(b.get("target_key", "")):
				return false
			if a.has("card_index") or b.has("card_index"):
				return a.has("card_index") and b.has("card_index") and _same_hand_card(int(a.get("card_index", -1)), int(b.get("card_index", -1)), hand, match_card_id)
			return str(a.get("army_id", "")) == str(b.get("army_id", ""))
		"UNLOAD_CARGO":
			return str(a.get("army_id", "")) == str(b.get("army_id", "")) and str(a.get("target_key", "")) == str(b.get("target_key", "")) and int(a.get("cargo_index", 0)) == int(b.get("cargo_index", 0))
		"TOGGLE_STEALTH":
			return str(a.get("army_id", "")) == str(b.get("army_id", ""))
		"SILO_BOMBARD":
			return str(a.get("from_key", "")) == str(b.get("from_key", "")) and str(a.get("target_key", "")) == str(b.get("target_key", ""))
		"COVERT_OP":
			return str(a.get("army_id", "")) == str(b.get("army_id", "")) and str(a.get("op", "")) == str(b.get("op", "")) and str(a.get("target_key", "")) == str(b.get("target_key", ""))
		"BRIBE_ENCLAVE":
			return str(a.get("target_key", "")) == str(b.get("target_key", ""))
	return false


static func _same_hand_card(ia: int, ib: int, hand: Array, match_card_id: bool) -> bool:
	if ia == ib:
		return true
	if not match_card_id:
		return false
	if ia < 0 or ib < 0 or ia >= hand.size() or ib >= hand.size():
		return false
	return str(hand[ia].get("id", "")) == str(hand[ib].get("id", ""))


# ------------------------------------------------------------------------------
# PHASE ENUMERATORS
# ------------------------------------------------------------------------------

static func _enum_initiative_bids(state: Dictionary, player_idx: int, out: Array[Dictionary]) -> void:
	var p: Dictionary = state["players"][player_idx]
	if bool(p.get("bid_submitted", false)):
		return
	var res: Dictionary = p["resources"]
	var base_dice := 4 if p["factions"].size() == 1 else 3
	var max_extra := maxi(0, MatchEngine.MAX_INITIATIVE_DICE - base_dice)
	var valid_spends: Dictionary = {}
	var max_spend := 0
	for b in range(max_extra + 1):
		var c := MatchEngine.initiative_cost_for_bonus_dice(b)
		valid_spends[c] = true
		max_spend = maxi(max_spend, c)

	var max_mp := mini(max_spend, int(res.get("manpower", 0)))
	var max_al := mini(max_spend, int(res.get("alloy", 0)))
	var max_ju := mini(max_spend, int(res.get("juice", 0)))
	var max_rs := mini(max_spend, int(res.get("resin", 0)))

	for mp in range(max_mp + 1):
		for al in range(mini(max_al, max_spend - mp) + 1):
			for ju in range(mini(max_ju, max_spend - mp - al) + 1):
				var rem := max_spend - mp - al - ju
				for rs in range(mini(max_rs, rem) + 1):
					if valid_spends.has(mp + al + ju + rs):
						out.append({
							"type": "BID_INITIATIVE",
							"bid": {"manpower": mp, "alloy": al, "juice": ju, "resin": rs},
						})


static func _enum_combat_order(state: Dictionary, player_idx: int, out: Array[Dictionary]) -> void:
	if player_idx != int(state.get("active_player", -1)):
		return
	var battles: Array = state.get("contested_battles", [])
	for i in range(battles.size()):
		out.append({
			"type": "CHOOSE_BATTLE",
			"target_key": str(battles[i].get("target_key", "")),
			"battle_index": i,
		})


static func _enum_combat_priority(state: Dictionary, player_idx: int, out: Array[Dictionary]) -> void:
	var combat: Dictionary = state.get("combat", {})
	if combat.is_empty() or not bool(combat.get("active", false)):
		return
	var side := str(combat.get("awaiting_priority", ""))
	var expected := int(combat["defender_idx"]) if side == "defender" else int(combat["attacker_idx"])
	if player_idx != expected:
		return

	out.append({"type": "COMBAT_RESPONSE", "choice": "pass"})

	var stage := str(combat.get("stage", "pre_combat"))
	if stage == "post_roll":
		var fkey := "def_fate" if side == "defender" else "att_fate"
		if int(combat.get(fkey, 0)) > 0:
			out.append({"type": "COMBAT_RESPONSE", "choice": "fate"})

	var p: Dictionary = state["players"][player_idx]
	var seen_ids: Dictionary = {}
	for i in range(p["hand"].size()):
		var c: Dictionary = p["hand"][i]
		var cid := str(c.get("id", ""))
		if seen_ids.has(cid):
			continue
		if CombatResolver.is_card_playable_in_combat(c, combat, p["resources"], side):
			seen_ids[cid] = true
			out.append({"type": "COMBAT_RESPONSE", "choice": "card", "card_index": i})


static func _enum_action_phase(engine: MatchEngine, state: Dictionary, view: Dictionary, player_idx: int, out: Array[Dictionary]) -> void:
	if player_idx != int(state.get("active_player", -1)):
		return
	var p: Dictionary = state["players"][player_idx]
	var ap := int(p["ap"])
	var res: Dictionary = p["resources"]
	var tiles: Dictionary = state["map"]["tiles"]
	var width := int(state["map"]["width"])
	var height := int(state["map"]["height"])
	var enemy_idx := 1 - player_idx
	var hand: Array = p["hand"]
	var hand_limit := engine._effective_hand_limit(player_idx)
	var supplied := engine.compute_supplied_hexes(player_idx)
	var vis_keys: Dictionary = view.get("visible_keys", {})
	var vis_armies: Dictionary = view.get("armies", {})

	# 1. Always legal: end action phase
	out.append({"type": "END_ACTION_PHASE"})

	# 2. Draw card (1 AP, capped per turn by MatchEngine.MAX_AP_DRAWS_PER_TURN)
	if ap >= 1 and hand.size() < hand_limit and not p["deck"].is_empty() and int(p.get("ap_draws_this_round", 0)) < MatchEngine.MAX_AP_DRAWS_PER_TURN:
		out.append({"type": "DRAW_CARD"})

	# 3. Develop tactic (1 AP + 1 Resin + doctrine)
	if ap >= 1 and int(res.get("resin", 0)) >= 1 and hand.size() < hand_limit:
		if engine._player_has_facility_kind(player_idx, "college") or engine._player_has_ability(player_idx, "tactician") or engine._player_has_ability(player_idx, "tactic_supply"):
			for dc in p["deck"]:
				var dct := str(dc.get("card_type", ""))
				if dct == "tactic" or dct == "event":
					out.append({"type": "DEVELOP_TACTIC"})
					break

	# 4. Market convert (0 AP, once per round)
	if not bool(p.get("market_used_this_round", false)) and engine._player_has_facility_kind(player_idx, "market"):
		for rf in RES_KEYS:
			if int(res.get(rf, 0)) >= 2:
				for rt in RES_KEYS:
					if rf != rt:
						out.append({"type": "CONVERT_RESOURCE", "from": rf, "to": rt})

	# Precompute friendly armies, army-by-hex lookup, spawn facilities, airbases, and valid FOB hexes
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

	var spawn_hexes_base: Dictionary = {} # hex_key -> true (own spawn facilities + supplied adjacent hexes)
	var airbase_positions: Array[Vector2i] = []
	var has_airbase := false
	for k in tiles.keys():
		var fac: Dictionary = tiles[k].get("facility", {})
		if not fac.is_empty() and int(fac.get("owner", -1)) == player_idx:
			if MatchEngine._is_spawn_facility(fac):
				spawn_hexes_base[k] = true
				for nb in HexMath.neighbors(HexMath.parse_key(k), width, height):
					var nk := HexMath.key(nb)
					if supplied.has(nk):
						spawn_hexes_base[nk] = true
			if str(fac.get("facility_kind", "")) == "airbase":
				has_airbase = true
				airbase_positions.append(HexMath.parse_key(k))

	var is_ion: bool = str(state.get("weather", "")) == "ion_storm"
	var has_orbital_doc: bool = engine._player_has_ability(player_idx, "orbital_drop_doctrine")
	var has_lab: bool = engine._player_has_facility_kind(player_idx, "lab") or engine._player_has_ability(player_idx, "scientist")
	var hq_pos := HexMath.parse_key(str(p["hq_key"]))

	# 5. Hand cards (deduplicated by card ID — first index kept)
	var seen_card_ids: Dictionary = {}
	var fob_hexes_cached := false
	var fob_hexes: Array[String] = []

	for ci in range(hand.size()):
		var card: Dictionary = hand[ci]
		var cid := str(card.get("id", ""))
		if seen_card_ids.has(cid):
			continue
		seen_card_ids[cid] = true

		var ct := str(card.get("card_type", ""))
		var cost: Dictionary = card.get("cost", {})
		if not _can_afford(res, cost):
			continue

		if ct == "event":
			var timing := str(card.get("timing", ""))
			if timing == "action_or_pre":
				out.append({"type": "PLAY_SUPPLY_DROP", "card_index": ci})
			elif timing == "action_op" and ap >= int(card.get("ap_cost", 1)):
				out.append({"type": "PLAY_OPERATION", "card_index": ci})
			elif MatchEngine.is_smoke_cover_card(card):
				for tk_s in tiles.keys():
					var vt_s: Dictionary = view["map"]["tiles"].get(tk_s, {})
					if str(vt_s.get("fog", "unexplored")) == "unexplored" or MatchEngine.is_tile_smoked(tiles[tk_s]):
						continue
					var has_e_rng := vis_enemy_by_key.has(tk_s) and MatchEngine.get_army_attack_range(vis_enemy_by_key[tk_s]) >= 2
					if my_army_by_key.has(tk_s) or has_e_rng or bool(tiles[tk_s].get("is_grove", false)):
						out.append({"type": "SMOKE_HEX", "card_index": ci, "target_key": tk_s})
			continue

		if ct == "tech":
			var ap_need := int(card.get("ap_cost", 1)) + (0 if has_lab else 1)
			if ap >= ap_need:
				for ar in my_armies:
					if not ar["units"].is_empty() or not ar["hero"].is_empty():
						out.append({"type": "ATTACH_TECH", "card_index": ci, "army_id": str(ar["id"])})
			continue

		if ct == "facility":
			var ap_f := int(card.get("ap_cost", 1))
			if ap < ap_f:
				continue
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
				for sk in supplied.keys():
					var t: Dictionary = tiles[sk]
					if not t.get("facility", {}).is_empty() or not t.get("enclave", {}).is_empty():
						continue
					if enemy_army_by_key.has(sk):
						continue
					if fkind == "collector" and t.get("resource", {}).is_empty():
						continue
					out.append({"type": "DEPLOY_CARD", "card_index": ci, "target_key": sk})
			continue

		if ct == "unit" or ct == "hero":
			var ap_u := int(card.get("ap_cost", 1))
			if ap < ap_u:
				continue
			var is_troop := MatchEngine.is_troop_card(card)
			var is_drop: bool = (not is_ion) and (card.get("abilities", []).has("drop_pod") or (ct == "unit" and str(card.get("subtype", "")) == "infantry" and int(card.get("tier", 1)) <= 2 and has_orbital_doc))

			var cand_hexes: Dictionary = {}
			for sk in spawn_hexes_base.keys():
				cand_hexes[sk] = true
			if is_troop:
				for ar in my_armies:
					if MatchEngine.get_cargo_free_slots(ar) > 0:
						var ak := HexMath.key(Vector2i(int(ar["x"]), int(ar["y"])))
						if supplied.has(ak):
							cand_hexes[ak] = true
			if is_drop:
				var drop_range := 7 if has_airbase else 5
				for vk in vis_keys.keys():
					var vp := HexMath.parse_key(vk)
					var ok_r := HexMath.distance(hq_pos, vp) <= drop_range
					if not ok_r:
						for abp in airbase_positions:
							if HexMath.distance(abp, vp) <= drop_range:
								ok_r = true
								break
					if ok_r:
						cand_hexes[vk] = true

			for tk in cand_hexes.keys():
				var t: Dictionary = tiles[tk]
				if not t.get("enclave", {}).is_empty():
					continue
				if enemy_army_by_key.has(tk):
					continue
				if my_army_by_key.has(tk):
					var ex_a: Dictionary = my_army_by_key[tk]
					var legal_occ := false
					if ct == "hero" and ex_a.get("hero", {}).is_empty():
						legal_occ = true
					elif ct == "unit" and ex_a.get("units", []).is_empty() and not ex_a.get("hero", {}).is_empty():
						legal_occ = true
					elif is_troop and MatchEngine.get_cargo_free_slots(ex_a) > 0:
						legal_occ = true
					if not legal_occ:
						continue
				out.append({"type": "DEPLOY_CARD", "card_index": ci, "target_key": tk})

	# 6. Army actions: MOVE_ARMY, STAGE_ATTACK, UNLOAD_CARGO, TOGGLE_STEALTH, COVERT_OP, DEFOLIATE_HEX
	var free_cov: bool = engine._player_has_ability(player_idx, "shadow_ledger") and not bool(p.get("free_covert_used", false))
	var can_pay_cov: bool = ap >= 1 and (free_cov or int(res.get("juice", 0)) >= 1)
	var can_pay_juice: bool = ap >= 1 and int(res.get("juice", 0)) >= 1

	for ar in my_armies:
		var aid := str(ar["id"])
		var apos := Vector2i(int(ar["x"]), int(ar["y"]))

		# 0-AP Unload Cargo
		var cargo: Array = ar.get("cargo", [])
		if not cargo.is_empty():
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

		# 1-AP Re-Cloak: requires not committed, not adjacent to enemy, and skips attack this turn (no infinite-Ambush cheese!)
		if MatchEngine.can_army_enter_stealth(state, player_idx, ar):
			out.append({"type": "TOGGLE_STEALTH", "army_id": aid})

		if ap >= 1:
			# Move
			var move_hexes := engine.get_valid_move_hexes(player_idx, aid)
			for mk in move_hexes.keys():
				out.append({"type": "MOVE_ARMY", "army_id": aid, "target_key": mk})

			# Attack (Fog-of-War safe: only attack hexes where player knows a hostile unit/facility/enclave exists!)
			var atk_hexes := engine.get_valid_attack_hexes(player_idx, aid)
			for ak in atk_hexes.keys():
				if _is_known_hostile_fast(view, vis_enemy_by_key, ak, enemy_idx):
					out.append({"type": "STAGE_ATTACK", "army_id": aid, "target_key": ak})

		# Covert Ops
		if can_pay_cov:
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
		if can_pay_juice and engine._best_ability_stat(ar, "defoliate", "attack") > 0:
			for pos in HexMath.hexes_in_radius(apos, 2, width, height):
				var tk := HexMath.key(pos)
				var vt: Dictionary = view["map"]["tiles"].get(tk, {})
				var ter := str(vt.get("terrain", "unknown"))
				if ter != "clearing" and ter != "unknown":
					out.append({"type": "DEFOLIATE_HEX", "army_id": aid, "target_key": tk})

		# Artillery / Mortar Smoke Shell (1 AP · 0 Juice, mutually exclusive with firing HE this round)
		if MatchEngine.army_can_smoke(ar) and str(ar.get("committed_to", "")) == "" and not bool(ar.get("smoked_this_round", false)):
			var sm_rng := MatchEngine.get_army_attack_range(ar)
			for pos in HexMath.hexes_in_radius(apos, sm_rng, width, height):
				if pos == apos:
					continue
				var tk := HexMath.key(pos)
				if MatchEngine.is_tile_smoked(tiles[tk]):
					continue
				var has_e_rng := vis_enemy_by_key.has(tk) and MatchEngine.get_army_attack_range(vis_enemy_by_key[tk]) >= 2
				if my_army_by_key.has(tk) or has_e_rng or bool(tiles[tk].get("is_grove", false)):
					out.append({"type": "SMOKE_HEX", "army_id": aid, "target_key": tk})

	# 7. Silo Bombardment
	if can_pay_juice:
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
				var has_efac: bool = vis_keys.has(tk) and (not vt.get("facility", {}).is_empty()) and int(vt["facility"].get("owner", -1)) == enemy_idx
				var has_e_gnd: bool = vis_enemy_by_key.has(tk) and not MatchEngine.is_flying_army(vis_enemy_by_key[tk])
				if has_efac or has_e_gnd:
					out.append({"type": "SILO_BOMBARD", "from_key": sk, "target_key": tk})

	# 8. Bribe Neutral Enclave
	if ap >= 1:
		for tk in view["map"]["tiles"].keys():
			var vt: Dictionary = view["map"]["tiles"][tk]
			if vt.get("enclave", {}).is_empty():
				continue
			var bcost := engine.get_effective_bribe_cost(player_idx, vt["enclave"]["bribe_cost"])
			if not _can_afford(res, bcost):
				continue
			var tpos := HexMath.parse_key(tk)
			for ar in my_armies:
				if HexMath.distance(Vector2i(int(ar["x"]), int(ar["y"])), tpos) <= 1:
					out.append({"type": "BRIBE_ENCLAVE", "target_key": tk})
					break


static func _is_known_hostile_fast(view: Dictionary, vis_enemy_by_key: Dictionary, tk: String, enemy_idx: int) -> bool:
	if vis_enemy_by_key.has(tk):
		return true
	var vt: Dictionary = view["map"]["tiles"].get(tk, {})
	if not vt.get("enclave", {}).is_empty():
		return true
	var vfac: Dictionary = vt.get("facility", {})
	if not vfac.is_empty() and int(vfac.get("owner", -1)) == enemy_idx:
		return true
	return false


static func _is_known_hostile_in_view(view: Dictionary, vis_armies: Dictionary, tk: String, enemy_idx: int) -> bool:
	var vt: Dictionary = view["map"]["tiles"].get(tk, {})
	if not vt.get("enclave", {}).is_empty():
		return true
	var vfac: Dictionary = vt.get("facility", {})
	if not vfac.is_empty() and int(vfac.get("owner", -1)) == enemy_idx:
		return true
	for ea in vis_armies.values():
		if int(ea["owner"]) == enemy_idx and HexMath.key(Vector2i(int(ea["x"]), int(ea["y"]))) == tk:
			return true
	return false


# ------------------------------------------------------------------------------
# CANDIDATE-ACTION FEATURIZATION (Shared Teacher + Browser Student!)
# ------------------------------------------------------------------------------

static func _build_featurize_context(engine: MatchEngine, view: Dictionary, player_idx: int) -> Dictionary:
	var width := int(view["map"]["width"])
	var height := int(view["map"]["height"])
	var enemy_idx := 1 - player_idx
	var me: Dictionary = view["players"][player_idx]
	var my_hq_pos := HexMath.parse_key(str(me.get("hq_key", "1,4")))
	# Mirrored nominal enemy HQ location (public map-layout knowledge from MapGenerator)
	var mid_y := height / 2
	var enemy_hq_pos := Vector2i(width - 2, mid_y) if player_idx == 0 else Vector2i(1, mid_y)
	# Override if actual enemy HQ facility is visible/explored
	for tk in view["map"]["tiles"].keys():
		var fac: Dictionary = view["map"]["tiles"][tk].get("facility", {})
		if not fac.is_empty() and int(fac.get("owner", -1)) == enemy_idx and str(fac.get("card_type", "")) == "hq":
			enemy_hq_pos = HexMath.parse_key(tk)
			break

	var unowned_groves: Array[Vector2i] = []
	for tk in view["map"]["tiles"].keys():
		var t: Dictionary = view["map"]["tiles"][tk]
		if bool(t.get("is_grove", false)) and int(t.get("grove_scoring_owner", -1)) != player_idx:
			unowned_groves.append(HexMath.parse_key(tk))

	var hand_need := {"manpower": 0, "alloy": 0, "juice": 0, "resin": 0}
	for c in me.get("hand", []):
		var cc: Dictionary = c.get("cost", {})
		for rk in RES_KEYS:
			hand_need[rk] = int(hand_need[rk]) + int(cc.get(rk, 0))

	var contested_map: Dictionary = {}
	for bat in view.get("contested_battles", []):
		contested_map[str(bat.get("target_key", ""))] = bat

	var vis_army_by_key: Dictionary = {}
	for aid in view.get("armies", {}).keys():
		var a: Dictionary = view["armies"][aid]
		var k := HexMath.key(Vector2i(int(a["x"]), int(a["y"])))
		vis_army_by_key["%d:%s" % [int(a["owner"]), k]] = a

	# Check whether my HQ has a visible threat within dist 2
	var hq_threatened := false
	for a in view.get("armies", {}).values():
		if int(a["owner"]) == enemy_idx and HexMath.distance(Vector2i(int(a["x"]), int(a["y"])), my_hq_pos) <= 2:
			hq_threatened = true
			break

	return {
		"width": width,
		"height": height,
		"my_hq": my_hq_pos,
		"enemy_hq": enemy_hq_pos,
		"unowned_groves": unowned_groves,
		"hand_need": hand_need,
		"contested_map": contested_map,
		"vis_army_by_key": vis_army_by_key,
		"hq_threatened": hq_threatened,
		"has_lab": engine._player_has_facility_kind(player_idx, "lab") or engine._player_has_ability(player_idx, "scientist"),
	}


static func _featurize_action(
	engine: MatchEngine,
	view: Dictionary,
	player_idx: int,
	ctx: Dictionary,
	act: Dictionary,
	feats: PackedFloat32Array,
	off: int,
	coords: PackedInt32Array,
	coff: int
) -> void:
	var atype := str(act.get("type", ""))
	var me: Dictionary = view["players"][player_idx]
	var res: Dictionary = me.get("resources", {})
	var hand: Array = me.get("hand", [])
	var armies: Dictionary = view.get("armies", {})
	var tiles: Dictionary = view["map"]["tiles"]
	var width: int = int(ctx["width"])
	var height: int = int(ctx["height"])
	var enemy_idx := 1 - player_idx

	var src_key := ""
	var tgt_key := ""
	var card: Dictionary = {}
	var army: Dictionary = {}

	match atype:
		"BID_INITIATIVE":
			feats[off + VERB_BID_INITIATIVE] = 1.0
			var bid: Dictionary = act.get("bid", {})
			var spent := 0
			for ri in range(4):
				var rk: String = RES_KEYS[ri]
				var bval := int(bid.get(rk, 0))
				spent += bval
				feats[off + 29 + ri] = float(bval) / 5.0
				feats[off + 54 + ri] = float(int(res.get(rk, 0)) - bval) / 10.0
				feats[off + 58 + ri] = float(int(ctx["hand_need"].get(rk, 0))) / 10.0
			var base_d := 4 if me.get("factions", []).size() == 1 else 3
			var bonus_d := MatchEngine.initiative_bonus_dice_for_spend(spent, base_d)
			feats[off + 67] = float(bonus_d) / 5.0
			return

		"CHOOSE_BATTLE":
			feats[off + VERB_CHOOSE_BATTLE] = 1.0
			tgt_key = str(act.get("target_key", ""))
			var bat: Dictionary = ctx["contested_map"].get(tgt_key, {})
			if not bat.is_empty():
				feats[off + 66] = 1.0 if int(bat.get("attacker_idx", -1)) == player_idx else -1.0
				feats[off + 65] = float(bat.get("attacker_army_ids", []).size()) / 4.0

		"COMBAT_RESPONSE":
			var ch := str(act.get("choice", "pass"))
			var combat: Dictionary = view.get("combat", {})
			tgt_key = str(combat.get("target_key", ""))
			if ch == "pass":
				feats[off + VERB_COMBAT_PASS] = 1.0
			elif ch == "fate":
				feats[off + VERB_COMBAT_FATE] = 1.0
			else:
				feats[off + VERB_COMBAT_CARD] = 1.0
				var ci := int(act.get("card_index", -1))
				if ci >= 0 and ci < hand.size():
					card = hand[ci]
					_encode_combat_card_details(card, feats, off)

		"END_ACTION_PHASE":
			feats[off + VERB_END_ACTION_PHASE] = 1.0
			return

		"DRAW_CARD":
			feats[off + VERB_DRAW_CARD] = 1.0
			feats[off + 33] = 1.0 / 3.0
			return

		"DEVELOP_TACTIC":
			feats[off + VERB_DEVELOP_TACTIC] = 1.0
			feats[off + 32] = 1.0 / 5.0
			feats[off + 33] = 1.0 / 3.0
			return

		"CONVERT_RESOURCE":
			feats[off + VERB_CONVERT_RESOURCE] = 1.0
			var rf := str(act.get("from", ""))
			var rt := str(act.get("to", ""))
			var fi := RES_KEYS.find(rf)
			var ti := RES_KEYS.find(rt)
			if fi >= 0:
				feats[off + 29 + fi] = 2.0 / 5.0
			if ti >= 0:
				feats[off + 54 + ti] = 1.0
			feats[off + 67] = float(int(res.get(rf, 0)) - int(res.get(rt, 0))) / 10.0
			return

		"PLAY_SUPPLY_DROP":
			feats[off + VERB_PLAY_SUPPLY_DROP] = 1.0
			var ci_sd := int(act.get("card_index", -1))
			if ci_sd >= 0 and ci_sd < hand.size():
				card = hand[ci_sd]
				var eff_sd: Dictionary = card.get("effect", {})
				var rdict: Dictionary = eff_sd.get("resources", {})
				for ri in range(4):
					feats[off + 54 + ri] = float(int(rdict.get(RES_KEYS[ri], 0))) / 4.0
				feats[off + 58] = float(int(eff_sd.get("draw", 0))) / 3.0

		"PLAY_OPERATION":
			feats[off + VERB_PLAY_OPERATION] = 1.0
			var ci_op := int(act.get("card_index", -1))
			if ci_op >= 0 and ci_op < hand.size():
				card = hand[ci_op]
				var et_op := str(card.get("effect", {}).get("type", ""))
				if et_op == "weather_ion":
					feats[off + 54] = 1.0
				elif et_op == "weather_squall":
					feats[off + 55] = 1.0
				elif et_op == "weather_amber":
					feats[off + 56] = 1.0
				elif et_op == "salvage_unit":
					feats[off + 57] = 1.0
				elif et_op == "salvage_hero":
					feats[off + 58] = 1.0
				elif et_op == "reanimate_husk":
					feats[off + 59] = 1.0
				if et_op in ["salvage_unit", "salvage_hero", "reanimate_husk"]:
					feats[off + 67] = 1.0 if SkirmishAI._has_eligible_salvage(engine, player_idx, et_op) else -1.0

		"DEPLOY_CARD":
			var ci_d := int(act.get("card_index", -1))
			tgt_key = str(act.get("target_key", ""))
			if ci_d >= 0 and ci_d < hand.size():
				card = hand[ci_d]
				var ct := str(card.get("card_type", ""))
				if ct == "hero":
					feats[off + VERB_DEPLOY_HERO] = 1.0
				elif ct == "facility":
					feats[off + VERB_DEPLOY_FACILITY] = 1.0
					var fk := str(card.get("facility_kind", ""))
					if fk == "collector":
						feats[off + 50] = 1.0
					elif MatchEngine.is_fob_kind(fk):
						feats[off + 50] = 0.5
					else:
						feats[off + 50] = -0.5
				else:
					feats[off + VERB_DEPLOY_UNIT] = 1.0
				# Flag attaching Hero / embarking onto existing friendly army
				var fa_key := "%d:%s" % [player_idx, tgt_key]
				if ctx["vis_army_by_key"].has(fa_key):
					feats[off + 49] = 1.0

		"ATTACH_TECH":
			feats[off + VERB_ATTACH_TECH] = 1.0
			var ci_t := int(act.get("card_index", -1))
			if ci_t >= 0 and ci_t < hand.size():
				card = hand[ci_t]
			var aid_t := str(act.get("army_id", ""))
			if armies.has(aid_t):
				army = armies[aid_t]
				tgt_key = HexMath.key(Vector2i(int(army["x"]), int(army["y"])))
			var ap_t := int(card.get("ap_cost", 1)) + (0 if bool(ctx["has_lab"]) else 1)
			feats[off + 33] = float(ap_t) / 3.0

		"MOVE_ARMY":
			feats[off + VERB_MOVE_ARMY] = 1.0
			var aid_m := str(act.get("army_id", ""))
			tgt_key = str(act.get("target_key", ""))
			if armies.has(aid_m):
				army = armies[aid_m]
				src_key = HexMath.key(Vector2i(int(army["x"]), int(army["y"])))
			feats[off + 33] = 1.0 / 3.0
			var fa_m := "%d:%s" % [player_idx, tgt_key]
			if ctx["vis_army_by_key"].has(fa_m):
				feats[off + 49] = 1.0
			# Check reinforcing friendly contested hex or moving adjacent to enemy
			var bat_m: Dictionary = ctx["contested_map"].get(tgt_key, {})
			if not bat_m.is_empty() and int(bat_m.get("defender_idx", -1)) == player_idx:
				feats[off + 66] = 1.0

		"STAGE_ATTACK":
			feats[off + VERB_STAGE_ATTACK] = 1.0
			var aid_a := str(act.get("army_id", ""))
			tgt_key = str(act.get("target_key", ""))
			if armies.has(aid_a):
				army = armies[aid_a]
				src_key = HexMath.key(Vector2i(int(army["x"]), int(army["y"])))
			feats[off + 33] = 1.0 / 3.0
			if ctx["contested_map"].has(tgt_key):
				feats[off + 66] = 1.0
			if src_key != "" and tgt_key != "":
				var att_d := HexMath.distance(HexMath.parse_key(src_key), HexMath.parse_key(tgt_key))
				var ea_sa: Dictionary = ctx["vis_army_by_key"].get("%d:%s" % [enemy_idx, tgt_key], {})
				var vt_sa: Dictionary = tiles.get(tgt_key, {})
				var vf_sa: Dictionary = vt_sa.get("facility", {})
				var ef_sa: Dictionary = vf_sa if (not vf_sa.is_empty() and int(vf_sa.get("owner", -1)) == enemy_idx) else {}
				var enc_sa: Dictionary = vt_sa.get("enclave", {})
				var att_fly_sa: bool = (not army.is_empty()) and MatchEngine.is_flying_army(army)
				if MatchEngine.defender_is_outranged(ea_sa, ef_sa, enc_sa, att_d, att_fly_sa):
					feats[off + 67] = 1.0

		"UNLOAD_CARGO":
			feats[off + VERB_UNLOAD_CARGO] = 1.0
			var aid_u := str(act.get("army_id", ""))
			tgt_key = str(act.get("target_key", ""))
			if armies.has(aid_u):
				army = armies[aid_u]
				src_key = HexMath.key(Vector2i(int(army["x"]), int(army["y"])))
				var cgi := int(act.get("cargo_index", 0))
				var cg: Array = army.get("cargo", [])
				if cgi >= 0 and cgi < cg.size():
					card = cg[cgi]
			feats[off + 49] = 1.0

		"TOGGLE_STEALTH":
			feats[off + VERB_TOGGLE_STEALTH] = 1.0
			var aid_s := str(act.get("army_id", ""))
			if armies.has(aid_s):
				army = armies[aid_s]
				src_key = HexMath.key(Vector2i(int(army["x"]), int(army["y"])))
				tgt_key = src_key
				var is_stl_s := bool(army.get("stealthed", false))
				feats[off + 33] = 0.0 if is_stl_s else (1.0 / 3.0)
				feats[off + 67] = -1.0 if is_stl_s else 1.0

		"SILO_BOMBARD":
			feats[off + VERB_SILO_BOMBARD] = 1.0
			src_key = str(act.get("from_key", ""))
			tgt_key = str(act.get("target_key", ""))
			feats[off + 31] = 1.0 / 5.0
			feats[off + 33] = 1.0 / 3.0

		"COVERT_OP":
			feats[off + VERB_COVERT_OP] = 1.0
			var aid_c := str(act.get("army_id", ""))
			tgt_key = str(act.get("target_key", ""))
			if armies.has(aid_c):
				army = armies[aid_c]
				src_key = HexMath.key(Vector2i(int(army["x"]), int(army["y"])))
			feats[off + 31] = 1.0 / 5.0
			feats[off + 33] = 1.0 / 3.0
			var op := str(act.get("op", ""))
			if op == "assassinate":
				feats[off + 67] = 1.0
			elif op == "sabotage":
				feats[off + 67] = 0.5
			else:
				feats[off + 67] = 0.25

		"BRIBE_ENCLAVE":
			feats[off + VERB_BRIBE_ENCLAVE] = 1.0
			tgt_key = str(act.get("target_key", ""))
			feats[off + 33] = 1.0 / 3.0
			var vt_b: Dictionary = tiles.get(tgt_key, {})
			if not vt_b.get("enclave", {}).is_empty():
				var bc := engine.get_effective_bribe_cost(player_idx, vt_b["enclave"]["bribe_cost"])
				for ri in range(4):
					feats[off + 29 + ri] = float(int(bc.get(RES_KEYS[ri], 0))) / 5.0
				card = vt_b["enclave"].get("unit", {})

		"DEFOLIATE_HEX":
			feats[off + VERB_DEFOLIATE_HEX] = 1.0
			var aid_df := str(act.get("army_id", ""))
			tgt_key = str(act.get("target_key", ""))
			if armies.has(aid_df):
				army = armies[aid_df]
				src_key = HexMath.key(Vector2i(int(army["x"]), int(army["y"])))
			feats[off + 31] = 1.0 / 5.0
			feats[off + 33] = 1.0 / 3.0

		"SMOKE_HEX":
			feats[off + VERB_DEFOLIATE_HEX] = 1.0
			tgt_key = str(act.get("target_key", ""))
			if act.has("card_index") and int(act.get("card_index", -1)) >= 0:
				var ci_sm := int(act.get("card_index", -1))
				if ci_sm >= 0 and ci_sm < hand.size():
					card = hand[ci_sm]
				feats[off + 33] = 0.0
				feats[off + 67] = 0.5
			else:
				var aid_sm := str(act.get("army_id", ""))
				if armies.has(aid_sm):
					army = armies[aid_sm]
					src_key = HexMath.key(Vector2i(int(army["x"]), int(army["y"])))
				feats[off + 31] = 0.0
				feats[off + 33] = 1.0 / 3.0
				feats[off + 67] = 1.0

	# Encode card stats & cost if card present
	if not card.is_empty():
		var cost_c: Dictionary = card.get("cost", {})
		if atype != "BRIBE_ENCLAVE":
			for ri in range(4):
				feats[off + 29 + ri] = float(int(cost_c.get(RES_KEYS[ri], 0))) / 5.0
		if atype != "ATTACH_TECH" and atype != "COMBAT_RESPONSE" and atype != "PLAY_SUPPLY_DROP" and atype != "UNLOAD_CARGO":
			feats[off + 33] = float(int(card.get("ap_cost", 1))) / 3.0
		_encode_entity_stats_and_flags(card, feats, off)
	elif not army.is_empty():
		_encode_army_stats_and_flags(army, feats, off)

	# Encode canonical coordinates (both normalized floats and integer spatial lookup indices!)
	var src_pos := Vector2i(-1, -1)
	var tgt_pos := Vector2i(-1, -1)
	if src_key != "":
		src_pos = HexMath.parse_key(src_key)
		var csrc := ObsBuilder.canon_pos(src_pos, player_idx, width, height)
		feats[off + 23] = float(csrc.x) / 15.0
		feats[off + 24] = float(csrc.y) / 10.0
		feats[off + 27] = 1.0
		coords[coff + 0] = csrc.x
		coords[coff + 1] = csrc.y
	if tgt_key != "":
		tgt_pos = HexMath.parse_key(tgt_key)
		var ctgt := ObsBuilder.canon_pos(tgt_pos, player_idx, width, height)
		feats[off + 25] = float(ctgt.x) / 15.0
		feats[off + 26] = float(ctgt.y) / 10.0
		feats[off + 28] = 1.0
		coords[coff + 2] = ctgt.x
		coords[coff + 3] = ctgt.y

	# Target tile tactical context (for spatial actions other than COMBAT_CARD/SUPPLY_DROP/PLAY_OPERATION which use 54..62)
	if tgt_key != "" and atype != "COMBAT_RESPONSE" and atype != "PLAY_SUPPLY_DROP" and atype != "PLAY_OPERATION":
		var vt: Dictionary = tiles.get(tgt_key, {})
		var is_g := bool(vt.get("is_grove", false))
		feats[off + 54] = 1.0 if is_g else 0.0
		feats[off + 55] = 1.0 if (is_g and int(vt.get("grove_scoring_owner", -1)) != player_idx) else 0.0
		var ea_key := "%d:%s" % [enemy_idx, tgt_key]
		var ea: Dictionary = ctx["vis_army_by_key"].get(ea_key, {})
		var has_ea := not ea.is_empty()
		feats[off + 56] = 1.0 if has_ea else 0.0
		var vfac: Dictionary = vt.get("facility", {})
		var has_efac := (not vfac.is_empty()) and int(vfac.get("owner", -1)) == enemy_idx
		feats[off + 57] = 1.0 if (has_efac and str(vfac.get("card_type", "")) == "hq") else 0.0
		feats[off + 58] = 1.0 if has_efac else 0.0
		feats[off + 59] = 1.0 if not vt.get("enclave", {}).is_empty() else 0.0
		feats[off + 60] = 1.0 if ctx["contested_map"].has(tgt_key) else 0.0
		feats[off + 61] = float(HexMath.terrain_defense_mod(str(vt.get("terrain", "clearing")))) / 2.0
		feats[off + 62] = float(int(vt.get("resource", {}).get("yield", 0))) / 3.0

		# Strategic distance deltas (for moves/deploys/unloads)
		var enemy_hq: Vector2i = ctx["enemy_hq"]
		var ref_pos: Vector2i = src_pos if src_pos.x >= 0 else ctx["my_hq"]
		var d_hq_before := HexMath.distance(ref_pos, enemy_hq)
		var d_hq_after := HexMath.distance(tgt_pos, enemy_hq)
		feats[off + 63] = clampf(float(d_hq_before - d_hq_after) / 4.0, -1.5, 1.5)

		var ug: Array = ctx["unowned_groves"]
		if not ug.is_empty():
			var d_g_before := 99
			var d_g_after := 99
			for gp in ug:
				d_g_before = mini(d_g_before, HexMath.distance(ref_pos, gp))
				d_g_after = mini(d_g_after, HexMath.distance(tgt_pos, gp))
			feats[off + 64] = clampf(float(d_g_before - d_g_after) / 4.0, -1.5, 1.5)

		# Strength comparison vs target (for attacks / moves adjacent to enemies)
		if atype == "STAGE_ATTACK" and not army.is_empty():
			var my_str := _army_power(army)
			var tgt_str := 0.0
			if has_ea:
				tgt_str += _army_power(ea)
			if has_efac:
				tgt_str += float(int(vfac.get("defense", 2)) * 2 + int(vfac.get("hp", 3)))
			if not vt.get("enclave", {}).is_empty():
				var eu: Dictionary = vt["enclave"].get("unit", {})
				tgt_str += float(int(eu.get("attack", 2)) * 2 + int(eu.get("defense", 2)) * 2 + int(eu.get("hp", 3)))
			feats[off + 65] = clampf((my_str - tgt_str) / 20.0, -2.0, 2.0)
		elif atype == "DEPLOY_CARD" and bool(ctx["hq_threatened"]) and HexMath.distance(tgt_pos, ctx["my_hq"]) <= 1:
			feats[off + 66] = 1.0


static func _encode_entity_stats_and_flags(ent: Dictionary, feats: PackedFloat32Array, off: int) -> void:
	feats[off + 34] = float(int(ent.get("attack", 0))) / 6.0
	feats[off + 35] = float(int(ent.get("defense", 0))) / 6.0
	feats[off + 36] = float(int(ent.get("hp", 0))) / 8.0
	feats[off + 37] = float(int(ent.get("range", 0))) / 3.0
	feats[off + 38] = float(int(ent.get("move", 0))) / 4.0
	feats[off + 39] = float(int(ent.get("recon", 0))) / 5.0
	feats[off + 40] = float(int(ent.get("stealth", 0))) / 5.0
	feats[off + 41] = float(int(ent.get("tier", 1))) / 3.0

	var abs_arr: Array = ent.get("abilities", [])
	var sub := str(ent.get("subtype", ""))
	if abs_arr.has("drop_pod") or abs_arr.has("airlift") or sub == "air":
		feats[off + 42] = 1.0
	if abs_arr.has("heavy_armor"):
		feats[off + 43] = 1.0
	if abs_arr.has("siege") or abs_arr.has("artillery_barrage") or abs_arr.has("breakthrough"):
		feats[off + 44] = 1.0
	if abs_arr.has("anti_air"):
		feats[off + 45] = 1.0
	if abs_arr.has("sniper") or abs_arr.has("stealth_strike"):
		feats[off + 46] = 1.0
	if abs_arr.has("regen") or abs_arr.has("spore_reclaim"):
		feats[off + 47] = 1.0
	if abs_arr.has("spy") or abs_arr.has("sabotage") or abs_arr.has("assassinate"):
		feats[off + 48] = 1.0
	if int(ent.get("transport_capacity", 0)) > 0 or abs_arr.has("mobile_spawn"):
		feats[off + 49] = 1.0


static func _encode_army_stats_and_flags(army: Dictionary, feats: PackedFloat32Array, off: int) -> void:
	var atk := 0
	var def := 0
	var hp := 0
	var rng_v := 1
	var mov := 99
	var rec := 1
	var stl := 0
	var tier := 1
	var ents: Array = []
	for u in army.get("units", []):
		ents.append(u)
	if not army.get("hero", {}).is_empty():
		ents.append(army["hero"])

	for e in ents:
		atk += int(e.get("attack", 1))
		def += int(e.get("defense", 1))
		hp += int(e.get("hp", 2))
		rng_v = maxi(rng_v, int(e.get("range", 1)))
		mov = mini(mov, int(e.get("move", 2)))
		rec = maxi(rec, int(e.get("recon", 1)))
		stl = maxi(stl, int(e.get("stealth", 0)))
		tier = maxi(tier, int(e.get("tier", 1)))
		var abs_arr: Array = e.get("abilities", [])
		var sub := str(e.get("subtype", ""))
		if abs_arr.has("drop_pod") or abs_arr.has("airlift") or sub == "air":
			feats[off + 42] = 1.0
		if abs_arr.has("heavy_armor"):
			feats[off + 43] = 1.0
		if abs_arr.has("siege") or abs_arr.has("artillery_barrage") or abs_arr.has("breakthrough"):
			feats[off + 44] = 1.0
		if abs_arr.has("anti_air"):
			feats[off + 45] = 1.0
		if abs_arr.has("sniper") or abs_arr.has("stealth_strike"):
			feats[off + 46] = 1.0
		if abs_arr.has("regen") or abs_arr.has("spore_reclaim"):
			feats[off + 47] = 1.0
		if abs_arr.has("spy") or abs_arr.has("sabotage") or abs_arr.has("assassinate"):
			feats[off + 48] = 1.0
		if int(e.get("transport_capacity", 0)) > 0 or abs_arr.has("mobile_spawn"):
			feats[off + 49] = 1.0

	if mov == 99:
		mov = 0
	feats[off + 34] = float(atk) / 6.0
	feats[off + 35] = float(def) / 6.0
	feats[off + 36] = float(hp) / 8.0
	feats[off + 37] = float(rng_v) / 3.0
	feats[off + 38] = float(mov) / 4.0
	feats[off + 39] = float(rec) / 5.0
	feats[off + 40] = float(stl) / 5.0
	feats[off + 41] = float(tier) / 3.0


static func _encode_combat_card_details(card: Dictionary, feats: PackedFloat32Array, off: int) -> void:
	var eff: Dictionary = card.get("effect", {})
	var et := str(eff.get("type", ""))
	if et in ["counter_top", "hijack_top"]:
		feats[off + 51] = 1.0
	if et in ["air_strike", "sniper_strike", "add_attack_dice", "defoliate_barrage", "damage_both_front", "reinforce_squad"]:
		feats[off + 52] = 1.0
	if et in ["cancel_hits", "cancel_and_heal", "cancel_and_fate", "add_defense_dice", "add_defense_and_cancel", "withdraw_army", "terraform_combat", "rebirth_reinforce", "bonus_fate", "silence_fate"]:
		feats[off + 53] = 1.0

	# Specific effect magnitudes in 54..62
	var cancel_v := int(eff.get("cancel", int(eff.get("value", 0)) if et == "cancel_hits" else 0))
	var dice_v := int(eff.get("dice", int(eff.get("value", 0)) if et in ["add_attack_dice", "add_defense_dice", "defoliate_barrage"] else 0))
	var dmg_v := int(eff.get("impact", int(eff.get("value", 0)) if et in ["air_strike", "damage_both_front"] else 0))
	var heal_v := int(eff.get("heal", 0))
	var fate_v := int(eff.get("fate", int(eff.get("value", 0)) if et == "bonus_fate" else 0))
	feats[off + 54] = float(cancel_v) / 3.0
	feats[off + 55] = float(dice_v) / 3.0
	feats[off + 56] = float(dmg_v) / 3.0
	feats[off + 57] = float(heal_v) / 3.0
	feats[off + 58] = float(fate_v) / 2.0
	feats[off + 59] = 1.0 if et == "withdraw_army" else 0.0
	feats[off + 60] = 1.0 if et == "silence_fate" else 0.0
	feats[off + 61] = 1.0 if et in ["terraform_combat", "defoliate_barrage"] else 0.0
	feats[off + 62] = 1.0 if et in ["reinforce_squad", "rebirth_reinforce"] else 0.0
	feats[off + 67] = 1.0 if et in ["bounty_on_win", "supply_drop"] else 0.0


static func _army_power(army: Dictionary) -> float:
	var s := 0.0
	for u in army.get("units", []):
		s += float(int(u.get("attack", 2)) * 2 + int(u.get("defense", 2)) * 2 + int(u.get("hp", 2)))
		if int(u.get("tier", 1)) >= 3:
			s += 6.0
	var h: Dictionary = army.get("hero", {})
	if not h.is_empty():
		s += float(int(h.get("attack", 2)) * 2 + int(h.get("fate", 2)) * 2 + int(h.get("hp", 3)))
	return s


static func _can_afford(res: Dictionary, cost: Dictionary) -> bool:
	for k in cost.keys():
		if int(res.get(k, 0)) < int(cost[k]):
			return false
	return true
