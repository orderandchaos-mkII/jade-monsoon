class_name MatchEngine
extends RefCounted

## Authoritative, headless rules engine for Jade Monsoon.
## Decoupled from Godot scene nodes so it runs identically on Host, Solo AI, and headless tests.
## Round Flow:
##   1. "initiative_bid"  — Secret resource bidding for turn order (10 AP vs 7 AP)
##   2. "action"          — Sequential Action Phases; moving into hostile hex stages a Contested Battle,
##                          while moving into a friendly Contested Hex reinforces it before combat!
##   3. "combat_order"    — When 2+ battles are contested after both turns, Initiative Winner picks order
##   4. "combat_priority" — True two-window LIFO Combat Stack (Pre-Combat Events/Drops/Reinforcements
##                          -> Engagement Roll -> Post-Roll Fate/Tactics/Wards/Counters)
##   5. "combat_resolved" — Battle outcome review before next contested battle or Round Upkeep

const MAX_INITIATIVE_DICE := 8
const WINNER_AP := 10
const RUNNERUP_AP := 7
const OPENING_HAND_SIZE := 6
const ROUND_DRAW_COUNT := 2

var state: Dictionary = {}
var rng := RandomNumberGenerator.new()
var _next_uid: int = 100
var _card_db: Node = null


func init_match(config: Dictionary, card_db: Node) -> Dictionary:
	_card_db = card_db
	_card_db.ensure_loaded()

	var preset: String = str(config.get("map_preset", "standard"))
	var map_seed: int = int(config.get("seed", Time.get_unix_time_from_system()))
	var budget: int = int(config.get("deck_budget", WardeckValidator.DEFAULT_BUDGET))
	var clock_sec: float = float(config.get("clock_seconds", 2400.0))
	var decks: Array = config.get("decks", [])
	var names: Array = config.get("player_names", ["Commander Alpha", "Commander Bravo"])
	var validate_decks: bool = bool(config.get("validate_decks", true))

	if decks.size() != 2:
		return {"ok": false, "error": "Match requires exactly 2 Wardecks."}

	if validate_decks:
		for i in range(2):
			var v := WardeckValidator.validate(decks[i], _card_db, budget)
			if not v["valid"]:
				return {"ok": false, "error": "Player %d Wardeck invalid: %s" % [i + 1, "; ".join(v["errors"])]}

	rng = RandomNumberGenerator.new()
	rng.seed = map_seed
	_next_uid = 100

	var map_data := MapGenerator.generate(preset, map_seed)
	var players: Array = []

	for i in range(2):
		var d: Dictionary = decks[i]
		var deck_cards: Array = []
		for entry in d.get("cards", []):
			var cid := str(entry.get("id", ""))
			var cnt := int(entry.get("count", 0))
			var foil_cnt := int(entry.get("foil_count", 0))
			var tpl: Dictionary = _card_db.get_card(cid)
			if tpl.is_empty():
				continue
			for copy_i in range(cnt):
				var card_copy := tpl.duplicate(true)
				card_copy["is_foil"] = (copy_i < foil_cnt)
				deck_cards.append(card_copy)
		_shuffle_array(deck_cards)

		var primary_f := str(d.get("primary_faction", "riverine"))
		var coalition: Array = d.get("factions", [primary_f]).duplicate()
		var base_hand := 9 if primary_f == "rusted" else 8
		var hq_tpl: Dictionary = _card_db.get_card(str(d.get("hq_id", "riv_hq"))).duplicate(true)
		hq_tpl["is_foil"] = bool(d.get("hq_foil", false))
		if hq_tpl.get("abilities", []).has("hand_plus_1") or hq_tpl.get("abilities", []).has("shadow_ledger"):
			base_hand = maxi(base_hand, 9)

		var start_res := {"manpower": 5, "alloy": 5, "juice": 4, "resin": 3}
		if hq_tpl.get("abilities", []).has("auto_foundry"):
			start_res = {"manpower": 4, "alloy": 6, "juice": 4, "resin": 3}
		elif hq_tpl.get("abilities", []).has("spore_harvest"):
			start_res = {"manpower": 5, "alloy": 4, "juice": 4, "resin": 4}
		elif hq_tpl.get("abilities", []).has("airlift"):
			start_res = {"manpower": 5, "alloy": 5, "juice": 5, "resin": 3}

		var p := {
			"index": i,
			"name": str(names[i]),
			"primary_faction": primary_f,
			"factions": coalition,
			"hq_id": str(d.get("hq_id", "")),
			"hq_key": HexMath.key(map_data["hq_spawns"][i]),
			"hq_alive": true,
			"resources": start_res,
			"vp": 0,
			"ap": 0,
			"max_ap": 0,
			"hand_limit": base_hand,
			"deck": deck_cards,
			"hand": [],
			"discard": [],
			"explored": {},
			"spy_intel_rounds": 0,
			"market_used_this_round": false,
			"free_covert_used": false,
			"clock_seconds": clock_sec,
			"bid_submitted": false,
			"stats": {
				"units_deployed": 0,
				"combats_won": 0,
				"covert_ops_succeeded": 0,
				"enclaves_bribed": 0,
				"heroes_assassinated": 0,
				"facilities_sabotaged": 0,
			}
		}
		players.append(p)

		var hq_inst := _instantiate_entity(hq_tpl, i)
		map_data["tiles"][p["hq_key"]]["facility"] = hq_inst
		map_data["tiles"][p["hq_key"]]["owner"] = i

	state = {
		"round": 1,
		"phase": "initiative_bid", # "initiative_bid", "action", "combat_order", "combat_priority", "combat_resolved", "game_over"
		"active_player": -1,
		"turn_order": [0, 1],
		"turn_order_pos": 0,
		"winner": -1,
		"win_reason": "",
		"map": map_data,
		"armies": {},
		"players": players,
		"initiative": {
			"bids": {},
			"last_rolls": {},
			"winner": 0,
		},
		"contested_battles": [],
		"combat": {},
		"weather": "",
		"weather_rounds": 0,
		"recent_events": [],
		"event_seq": 0,
		"log": [],
	}

	for i in range(2):
		_draw_cards(i, OPENING_HAND_SIZE)
		_refresh_explored(i)

	_log("MATCH START: %s vs %s on %s (VP Target: %d, Max Rounds: %d)." % [
		players[0]["name"], players[1]["name"],
		MapGenerator.PRESETS.get(preset, {}).get("name", preset),
		int(map_data["vp_target"]), int(map_data["max_rounds"])
	])
	_log("ROUND 1 — Secret Initiative Bidding open.")
	return {"ok": true}


func get_view_for_player(player_idx: int) -> Dictionary:
	return FogOfWar.project_for_player(state, player_idx)


func tick_clock(delta_sec: float) -> void:
	if state.is_empty() or state["phase"] == "game_over":
		return
	var target_p := -1
	if state["phase"] == "action" or state["phase"] == "combat_order":
		target_p = int(state["active_player"])
	elif state["phase"] == "combat_priority":
		var side := str(state["combat"].get("awaiting_priority", ""))
		if side == "defender":
			target_p = int(state["combat"]["defender_idx"])
		elif side == "attacker":
			target_p = int(state["combat"]["attacker_idx"])
	if target_p >= 0 and target_p < state["players"].size():
		var rem: float = float(state["players"][target_p]["clock_seconds"]) - delta_sec
		state["players"][target_p]["clock_seconds"] = maxf(0.0, rem)
		if rem <= 0.0:
			_finish_game(1 - target_p, "Opponent ran out of time on the tactical clock.")


func execute_action(player_idx: int, action: Dictionary) -> Dictionary:
	if state.is_empty():
		return {"ok": false, "error": "Match not initialized."}
	if state["phase"] == "game_over":
		return {"ok": false, "error": "Match is already over."}
	if player_idx < 0 or player_idx > 1:
		return {"ok": false, "error": "Invalid player index."}

	var atype := str(action.get("type", ""))
	if atype == "FORFEIT":
		_log("%s concedes the sector." % state["players"][player_idx]["name"])
		_finish_game(1 - player_idx, "Opponent forfeited.")
		return {"ok": true}

	match state["phase"]:
		"initiative_bid":
			if atype != "BID_INITIATIVE":
				return {"ok": false, "error": "Must submit initiative bid first."}
			return _handle_bid_initiative(player_idx, action)

		"combat_order":
			if atype != "CHOOSE_BATTLE":
				return {"ok": false, "error": "Select the next contested battle to resolve."}
			return _handle_choose_battle(player_idx, action)

		"combat_priority":
			if atype != "COMBAT_RESPONSE":
				return {"ok": false, "error": "Resolve active combat stack priority first."}
			return _handle_combat_response(player_idx, action)

		"combat_resolved":
			if atype != "CONTINUE_COMBAT":
				return {"ok": false, "error": "Acknowledge the battle result to continue."}
			return _handle_continue_combat()

		"action":
			if player_idx != int(state["active_player"]):
				return {"ok": false, "error": "Not your active turn."}
			match atype:
				"DRAW_CARD":
					return _handle_draw_card(player_idx)
				"DEPLOY_CARD":
					return _handle_deploy_card(player_idx, action)
				"PLAY_SUPPLY_DROP":
					return _handle_play_supply_drop(player_idx, action)
				"PLAY_OPERATION":
					return _handle_play_operation(player_idx, action)
				"CONVERT_RESOURCE":
					return _handle_convert_resource(player_idx, action)
				"SILO_BOMBARD":
					return _handle_silo_bombard(player_idx, action)
				"ATTACH_TECH":
					return _handle_attach_tech(player_idx, action)
				"MOVE_ARMY":
					return _handle_move_army(player_idx, action)
				"TOGGLE_STEALTH":
					return _handle_toggle_stealth(player_idx, action)
				"COVERT_OP":
					return _handle_covert_op(player_idx, action)
				"BRIBE_ENCLAVE":
					return _handle_bribe_enclave(player_idx, action)
				"DEFOLIATE_HEX":
					return _handle_defoliate_hex(player_idx, action)
				"DEVELOP_TACTIC":
					return _handle_develop_tactic(player_idx)
				"END_ACTION_PHASE":
					return _handle_end_action_phase(player_idx)
				_:
					return {"ok": false, "error": "Unknown action type: " + atype}

	return {"ok": false, "error": "Unhandled match phase."}


# ------------------------------------------------------------------------------
# INITIATIVE PHASE
# ------------------------------------------------------------------------------

func _handle_bid_initiative(player_idx: int, action: Dictionary) -> Dictionary:
	var p: Dictionary = state["players"][player_idx]
	if bool(p["bid_submitted"]):
		return {"ok": false, "error": "Initiative bid already submitted."}

	var bid: Dictionary = action.get("bid", {})
	var total_extra := 0
	for rk in ["manpower", "alloy", "juice", "resin"]:
		var amt := maxi(0, int(bid.get(rk, 0)))
		if amt > int(p["resources"].get(rk, 0)):
			return {"ok": false, "error": "Insufficient %s for initiative bid." % rk}
		total_extra += amt

	var base_dice := 4 if p["factions"].size() == 1 else 3
	if base_dice + total_extra > MAX_INITIATIVE_DICE:
		return {"ok": false, "error": "Maximum %d initiative dice allowed." % MAX_INITIATIVE_DICE}

	for rk in ["manpower", "alloy", "juice", "resin"]:
		var amt := maxi(0, int(bid.get(rk, 0)))
		p["resources"][rk] = int(p["resources"][rk]) - amt

	p["bid_submitted"] = true
	state["initiative"]["bids"][player_idx] = {
		"extra_dice": total_extra,
		"total_dice": base_dice + total_extra,
		"spent": bid.duplicate(true),
	}

	if state["players"][0]["bid_submitted"] and state["players"][1]["bid_submitted"]:
		_resolve_initiative()

	return {"ok": true}


func _resolve_initiative() -> void:
	var r0 := CombatResolver.roll_tactical_dice(int(state["initiative"]["bids"][0]["total_dice"]), rng)
	var r1 := CombatResolver.roll_tactical_dice(int(state["initiative"]["bids"][1]["total_dice"]), rng)

	var winner := 0
	if int(r1["hits"]) > int(r0["hits"]):
		winner = 1
	elif int(r1["hits"]) == int(r0["hits"]):
		if int(r1["dice"]) > int(r0["dice"]):
			winner = 1
		elif int(r1["dice"]) == int(r0["dice"]):
			winner = rng.randi_range(0, 1)

	var runner_up := 1 - winner
	state["initiative"]["last_rolls"] = {0: r0, 1: r1}
	state["initiative"]["winner"] = winner
	state["turn_order"] = [winner, runner_up]
	state["turn_order_pos"] = 0
	state["active_player"] = winner
	state["phase"] = "action"
	state["contested_battles"] = []
	state["combat"] = {}

	state["players"][winner]["ap"] = WINNER_AP
	state["players"][winner]["max_ap"] = WINNER_AP
	state["players"][runner_up]["ap"] = RUNNERUP_AP
	state["players"][runner_up]["max_ap"] = RUNNERUP_AP
	state["players"][0]["bid_submitted"] = false
	state["players"][1]["bid_submitted"] = false

	for aid in state["armies"].keys():
		state["armies"][aid]["moved_this_round"] = false
		state["armies"][aid]["committed_to"] = ""

	_log("INITIATIVE R%d: %s rolled %d/%d vs %s %d/%d -> %s goes FIRST (%d AP vs %d AP)." % [
		int(state["round"]),
		state["players"][0]["name"], int(r0["hits"]), int(r0["dice"]),
		state["players"][1]["name"], int(r1["hits"]), int(r1["dice"]),
		state["players"][winner]["name"], WINNER_AP, RUNNERUP_AP
	])


# ------------------------------------------------------------------------------
# ACTION PHASE HANDLERS
# ------------------------------------------------------------------------------

func _handle_draw_card(player_idx: int) -> Dictionary:
	var p: Dictionary = state["players"][player_idx]
	if int(p["ap"]) < 1:
		return {"ok": false, "error": "Need 1 AP to draw a card."}
	if p["hand"].size() >= _effective_hand_limit(player_idx):
		return {"ok": false, "error": "Hand is already at limit (%d)." % _effective_hand_limit(player_idx)}
	if p["deck"].is_empty():
		return {"ok": false, "error": "Wardeck is empty."}
	p["ap"] = int(p["ap"]) - 1
	_draw_cards(player_idx, 1)
	_log("%s draws 1 card (1 AP)." % p["name"])
	return {"ok": true}


func _handle_play_supply_drop(player_idx: int, action: Dictionary) -> Dictionary:
	var p: Dictionary = state["players"][player_idx]
	var card_idx := int(action.get("card_index", -1))
	if card_idx < 0 or card_idx >= p["hand"].size():
		return {"ok": false, "error": "Invalid card index."}
	var card: Dictionary = p["hand"][card_idx]
	if str(card.get("card_type", "")) != "event" or str(card.get("timing", "")) != "action_or_pre":
		return {"ok": false, "error": "[%s] can only be played on the Combat Stack." % str(card.get("name", "Card"))}
	var cost: Dictionary = card.get("cost", {})
	if not _can_afford(p["resources"], cost):
		return {"ok": false, "error": "Insufficient resources for %s." % str(card["name"])}

	_spend_resources(p, cost)
	p["hand"].remove_at(card_idx)
	p["discard"].append(card)

	var eff: Dictionary = card.get("effect", {})
	var rdict: Dictionary = eff.get("resources", {})
	for rk in rdict.keys():
		p["resources"][rk] = int(p["resources"].get(rk, 0)) + int(rdict[rk])
	if int(eff.get("draw", 0)) > 0:
		var room := maxi(0, _effective_hand_limit(player_idx) - p["hand"].size())
		_draw_cards(player_idx, mini(int(eff["draw"]), room))
	_emit_event("supply_drop", player_idx, "", str(p["hq_key"]), str(card["id"]), "%s calls [%s]!" % [p["name"], card["name"]])
	_log("%s calls Supply Drop [%s] (%s)!" % [p["name"], card["name"], CombatResolver.describe_card_effect(card)])
	return {"ok": true}


func _handle_play_operation(player_idx: int, action: Dictionary) -> Dictionary:
	var p: Dictionary = state["players"][player_idx]
	var card_idx := int(action.get("card_index", -1))
	if card_idx < 0 or card_idx >= p["hand"].size():
		return {"ok": false, "error": "Invalid card index."}
	var card: Dictionary = p["hand"][card_idx]
	if str(card.get("card_type", "")) != "event" or str(card.get("timing", "")) != "action_op":
		return {"ok": false, "error": "[%s] is not an Action-Phase Operation." % str(card.get("name", "Card"))}
	var ap_need := int(card.get("ap_cost", 1))
	if int(p["ap"]) < ap_need:
		return {"ok": false, "error": "Need %d AP for %s." % [ap_need, str(card["name"])]}
	var cost: Dictionary = card.get("cost", {})
	if not _can_afford(p["resources"], cost):
		return {"ok": false, "error": "Insufficient resources for %s." % str(card["name"])}

	_spend_resources(p, cost)
	p["ap"] = int(p["ap"]) - ap_need
	p["hand"].remove_at(card_idx)
	p["discard"].append(card)

	var eff: Dictionary = card.get("effect", {})
	var etype := str(eff.get("type", ""))
	match etype:
		"weather_squall":
			state["weather"] = "monsoon_squall"
			state["weather_rounds"] = 1
			_log("SECTOR WEATHER [%s]: Category-5 Monsoon Squall grounds Airlift & cuts Recon by 1 for 1 round!" % card["name"])
		"weather_ion":
			state["weather"] = "ion_storm"
			state["weather_rounds"] = 1
			_log("SECTOR WEATHER [%s]: Solar Ion Storm disables Radar & Drop-Pods for 1 round!" % card["name"])
		"weather_amber":
			state["weather"] = "amber_surge"
			state["weather_rounds"] = 1
			_log("SECTOR WEATHER [%s]: Amber Monsoon Surge adds +1 yield to all Collectors this round!" % card["name"])
		"salvage_unit", "salvage_hero", "reanimate_husk":
			var want_hero := (etype == "salvage_hero")
			var best_idx := -1
			var best_src := player_idx
			var best_pow := -1
			var search_players: Array[int] = [player_idx]
			if etype == "reanimate_husk":
				search_players.append(1 - player_idx)
			for sp in search_players:
				var disc: Array = state["players"][sp]["discard"]
				for di in range(disc.size()):
					var dc: Dictionary = disc[di]
					var dcid := str(dc.get("id", dc.get("card_id", "")))
					if dcid == "":
						continue
					var dct := str(dc.get("card_type", ""))
					if (want_hero and dct == "hero") or (not want_hero and dct == "unit"):
						var pw := int(dc.get("attack", 2)) + int(dc.get("defense", 2)) + int(dc.get("hp", 2))
						if pw > best_pow:
							best_pow = pw
							best_idx = di
							best_src = sp
			if best_idx >= 0 and p["hand"].size() < _effective_hand_limit(player_idx):
				var raw_rec: Dictionary = state["players"][best_src]["discard"][best_idx]
				var rcid := str(raw_rec.get("id", raw_rec.get("card_id", "")))
				var rec: Dictionary = _card_db.get_card(rcid).duplicate(true) if (_card_db != null and not _card_db.get_card(rcid).is_empty()) else raw_rec.duplicate(true)
				rec["id"] = rcid
				state["players"][best_src]["discard"].remove_at(best_idx)
				rec["hp"] = int(rec.get("max_hp", rec.get("hp", 3)))
				rec["owner"] = player_idx
				if etype == "reanimate_husk":
					var ab_r: Array = rec.get("abilities", []).duplicate()
					if not ab_r.has("regen"):
						ab_r.append("regen")
					rec["abilities"] = ab_r
				p["hand"].append(rec)
				_log("DISCARD RECOVERY [%s]: %s recovers [%s] to hand!" % [card["name"], p["name"], str(rec.get("name", "Unit"))])
			else:
				# Fallback resource + card burst so discard recursion is never a dead play!
				p["resources"]["alloy"] = int(p["resources"]["alloy"]) + 2
				p["resources"]["resin"] = int(p["resources"]["resin"]) + 1
				var room := maxi(0, _effective_hand_limit(player_idx) - p["hand"].size())
				_draw_cards(player_idx, mini(1, room))
				_log("FIELD SALVAGE [%s]: No eligible corpse in discard — recovers +2AL, +1RS & draws 1!" % card["name"])
		_:
			var room2 := maxi(0, _effective_hand_limit(player_idx) - p["hand"].size())
			_draw_cards(player_idx, mini(1, room2))
			_log("%s executes Operation [%s]." % [p["name"], card["name"]])

	_emit_event("supply_drop", player_idx, "", str(p["hq_key"]), str(card["id"]), "%s triggers [%s]!" % [p["name"], card["name"]])
	return {"ok": true}


func _handle_convert_resource(player_idx: int, action: Dictionary) -> Dictionary:
	var p: Dictionary = state["players"][player_idx]
	if not _player_has_facility_kind(player_idx, "market"):
		return {"ok": false, "error": "Requires an active Market Exchange facility."}
	if bool(p.get("market_used_this_round", false)):
		return {"ok": false, "error": "Market Exchange already used this round."}
	var r_from := str(action.get("from", ""))
	var r_to := str(action.get("to", ""))
	var valid_r := ["manpower", "alloy", "juice", "resin"]
	if not valid_r.has(r_from) or not valid_r.has(r_to) or r_from == r_to:
		return {"ok": false, "error": "Choose two different resources to convert (2 -> 1)."}
	if int(p["resources"].get(r_from, 0)) < 2:
		return {"ok": false, "error": "Need at least 2 %s to trade." % r_from}
	p["resources"][r_from] = int(p["resources"][r_from]) - 2
	p["resources"][r_to] = int(p["resources"][r_to]) + 1
	p["market_used_this_round"] = true
	_log("EXCHANGE: %s converts 2 %s -> 1 %s (0 AP)." % [p["name"], r_from.to_upper(), r_to.to_upper()])
	return {"ok": true}


func _handle_silo_bombard(player_idx: int, action: Dictionary) -> Dictionary:
	var p: Dictionary = state["players"][player_idx]
	if int(p["ap"]) < 1 or int(p["resources"].get("juice", 0)) < 1:
		return {"ok": false, "error": "Need 1 AP and 1 Juice for Silo Bombardment."}
	var from_key := str(action.get("from_key", ""))
	var target_key := str(action.get("target_key", ""))
	if not state["map"]["tiles"].has(from_key) or not state["map"]["tiles"].has(target_key):
		return {"ok": false, "error": "Invalid bombardment coordinates."}
	var fac: Dictionary = state["map"]["tiles"][from_key].get("facility", {})
	if fac.is_empty() or int(fac.get("owner", -1)) != player_idx or str(fac.get("facility_kind", "")) != "silo":
		return {"ok": false, "error": "Select an active friendly Artillery Silo."}
	if int(fac.get("disabled_rounds", 0)) > 0 or bool(fac.get("fired_this_round", false)):
		return {"ok": false, "error": "Artillery Silo is disabled or already fired this round."}
	if HexMath.distance(HexMath.parse_key(from_key), HexMath.parse_key(target_key)) > 3:
		return {"ok": false, "error": "Target exceeds Artillery Silo range (3 hexes)."}

	var enemy_idx := 1 - player_idx
	var eaid := _find_army_at(target_key, enemy_idx)
	var etile: Dictionary = state["map"]["tiles"][target_key]
	var efac: Dictionary = etile.get("facility", {})
	var has_efac := (not efac.is_empty()) and int(efac.get("owner", -1)) == enemy_idx
	if eaid == "" and not has_efac:
		return {"ok": false, "error": "No hostile target at %s." % target_key}

	p["ap"] = int(p["ap"]) - 1
	p["resources"]["juice"] = int(p["resources"]["juice"]) - 1
	fac["fired_this_round"] = true

	if eaid != "":
		var ea: Dictionary = state["armies"][eaid]
		if not ea["units"].is_empty():
			ea["units"][0]["hp"] = int(ea["units"][0].get("hp", 2)) - 1
			var uname := str(ea["units"][0].get("name", "Unit"))
			if int(ea["units"][0]["hp"]) <= 0:
				state["players"][enemy_idx]["discard"].append(ea["units"][0])
				ea["units"].remove_at(0)
				if ea["units"].is_empty() and ea["hero"].is_empty():
					state["armies"].erase(eaid)
				_log("SILO BARRAGE: %s destroys [%s] at [%s]!" % [p["name"], uname, target_key])
			else:
				_log("SILO BARRAGE: %s shells [%s] at [%s] (-1 HP)." % [p["name"], uname, target_key])
		elif not ea["hero"].is_empty():
			ea["hero"]["hp"] = int(ea["hero"].get("hp", 3)) - 1
			if int(ea["hero"]["hp"]) <= 0:
				state["players"][enemy_idx]["discard"].append(ea["hero"])
				state["armies"].erase(eaid)
				_log("SILO BARRAGE: %s eliminates enemy Hero at [%s]!" % [p["name"], target_key])
			else:
				_log("SILO BARRAGE: %s wounds enemy Hero at [%s] (-1 HP)." % [p["name"], target_key])
	elif has_efac:
		efac["hp"] = int(efac.get("hp", 3)) - 1
		if int(efac["hp"]) <= 0:
			var was_hq := str(efac.get("card_type", "")) == "hq"
			state["players"][enemy_idx]["discard"].append(efac)
			etile["facility"] = {}
			if was_hq:
				state["players"][enemy_idx]["hq_alive"] = false
			_log("SILO BARRAGE: %s obliterates [%s] at [%s]!" % [p["name"], str(efac.get("name", "Facility")), target_key])
			_check_victory_conditions()
		else:
			_log("SILO BARRAGE: %s shells [%s] at [%s] (-1 HP)." % [p["name"], str(efac.get("name", "Facility")), target_key])

	_emit_event("defoliate", player_idx, from_key, target_key, str(fac.get("id", "")), "%s SILO BARRAGE on [%s]!" % [p["name"], target_key])
	return {"ok": true}


func _handle_deploy_card(player_idx: int, action: Dictionary) -> Dictionary:
	var p: Dictionary = state["players"][player_idx]
	var card_idx := int(action.get("card_index", -1))
	var target_key := str(action.get("target_key", ""))
	if card_idx < 0 or card_idx >= p["hand"].size():
		return {"ok": false, "error": "Invalid card index."}
	if not state["map"]["tiles"].has(target_key):
		return {"ok": false, "error": "Invalid target hex."}

	var card: Dictionary = p["hand"][card_idx]
	var ctype := str(card.get("card_type", ""))
	if ctype == "tactic" or ctype == "tech" or ctype == "event":
		return {"ok": false, "error": "Events/Tactics resolve on the Combat Stack; Supply Drops play directly."}

	var ap_cost := int(card.get("ap_cost", 1))
	if int(p["ap"]) < ap_cost:
		return {"ok": false, "error": "Need %d AP to deploy %s." % [ap_cost, str(card["name"])]}
	var cost: Dictionary = card.get("cost", {})
	if not _can_afford(p["resources"], cost):
		return {"ok": false, "error": "Insufficient resources for %s." % str(card["name"])}

	var tile: Dictionary = state["map"]["tiles"][target_key]
	var pos := HexMath.parse_key(target_key)
	var supplied := compute_supplied_hexes(player_idx)

	if _find_army_at(target_key, 1 - player_idx) != "":
		return {"ok": false, "error": "Cannot deploy onto enemy-occupied hex."}
	if not tile.get("enclave", {}).is_empty():
		return {"ok": false, "error": "Clear or bribe Neutral Enclave first."}

	if ctype == "facility":
		if not supplied.has(target_key):
			return {"ok": false, "error": "Facilities must be built within friendly Supply Range."}
		if not tile.get("facility", {}).is_empty():
			return {"ok": false, "error": "Hex already has a facility."}
		var fkind := str(card.get("facility_kind", ""))
		if fkind == "collector" and tile.get("resource", {}).is_empty():
			return {"ok": false, "error": "Collectors must be built on a Resource Node."}

		_spend_resources(p, cost)
		p["ap"] = int(p["ap"]) - ap_cost
		p["hand"].remove_at(card_idx)

		var fac := _instantiate_entity(card, player_idx)
		fac["disabled_rounds"] = 0
		tile["facility"] = fac
		if tile["is_grove"]:
			tile["owner"] = player_idx
		_refresh_explored(player_idx)
		_emit_event("construct", player_idx, "", target_key, str(card["id"]), "%s builds [%s] at [%s]" % [p["name"], card["name"], target_key])
		_log("%s constructs [%s] at %s." % [p["name"], card["name"], target_key])
		return {"ok": true}

	# Unit or Hero deployment
	var is_ion: bool = str(state.get("weather", "")) == "ion_storm"
	var has_orbital_doc: bool = (ctype == "unit" and str(card.get("subtype", "")) == "infantry" and int(card.get("tier", 1)) <= 2 and _player_has_ability(player_idx, "orbital_drop_doctrine"))
	var is_drop_pod: bool = (not is_ion) and (card.get("abilities", []).has("drop_pod") or has_orbital_doc)
	var valid_spawn := false
	var fac: Dictionary = tile.get("facility", {})
	if not fac.is_empty() and int(fac.get("owner", -1)) == player_idx and _is_spawn_facility(fac):
		valid_spawn = true
	elif ctype == "unit" and int(card.get("tier", 1)) <= 2 and supplied.has(target_key):
		# Mobile Spawn Transports (APCs/Carriers) allow front-line Tier 1-2 unit deployment onto their hex!
		var mob_aid := _find_army_at(target_key, player_idx)
		if mob_aid != "" and _best_ability_stat(state["armies"][mob_aid], "mobile_spawn", "hp") > 0:
			valid_spawn = true
	if not valid_spawn and is_drop_pod:
		var drop_range := 7 if _player_has_facility_kind(player_idx, "airbase") else 5
		var vis: Dictionary = FogOfWar.compute_visibility(state, player_idx)["visible"]
		if vis.has(target_key):
			var hq_pos := HexMath.parse_key(p["hq_key"])
			if HexMath.distance(hq_pos, pos) <= drop_range:
				valid_spawn = true
			else:
				for fk in state["map"]["tiles"].keys():
					var f_ab: Dictionary = state["map"]["tiles"][fk].get("facility", {})
					if not f_ab.is_empty() and int(f_ab.get("owner", -1)) == player_idx and str(f_ab.get("facility_kind", "")) == "airbase":
						if HexMath.distance(HexMath.parse_key(fk), pos) <= drop_range:
							valid_spawn = true
							break
	if not valid_spawn and supplied.has(target_key):
		for nb in HexMath.neighbors(pos, int(state["map"]["width"]), int(state["map"]["height"])):
			var nbf: Dictionary = state["map"]["tiles"][HexMath.key(nb)].get("facility", {})
			if not nbf.is_empty() and int(nbf.get("owner", -1)) == player_idx and _is_spawn_facility(nbf):
				valid_spawn = true
				break

	if not valid_spawn:
		return {"ok": false, "error": "Deploy units at an owned HQ, Firebase, Outpost, Mobile-Spawn APC, or adjacent supplied hex."}

	var existing_aid := _find_army_at(target_key, player_idx)
	if ctype == "hero" and existing_aid != "" and not state["armies"][existing_aid].get("hero", {}).is_empty():
		return {"ok": false, "error": "Army at %s already has a commanding Hero." % target_key}

	_spend_resources(p, cost)
	p["ap"] = int(p["ap"]) - ap_cost
	p["hand"].remove_at(card_idx)
	p["stats"]["units_deployed"] = int(p["stats"]["units_deployed"]) + 1

	var ent := _instantiate_entity(card, player_idx)
	if existing_aid == "":
		var aid := "army_%d" % _alloc_uid()
		var start_stealth := int(ent.get("stealth", 0)) > 0
		state["armies"][aid] = {
			"id": aid,
			"owner": player_idx,
			"x": pos.x,
			"y": pos.y,
			"units": [] if ctype == "hero" else [ent],
			"hero": ent if ctype == "hero" else {},
			"stealthed": start_stealth,
			"moved_this_round": false,
			"committed_to": "",
		}
	else:
		var army: Dictionary = state["armies"][existing_aid]
		if ctype == "hero":
			army["hero"] = ent
		else:
			army["units"].append(ent)
		if int(ent.get("stealth", 0)) <= 0:
			army["stealthed"] = false

	if tile["is_grove"]:
		tile["owner"] = player_idx
	_refresh_explored(player_idx)
	var is_reinf_hex: bool = _find_contested_battle_idx(target_key) >= 0
	_emit_event("reinforce" if is_reinf_hex else "deploy", player_idx, "", target_key, str(card.get("id", card.get("card_id", ""))), "%s %s [%s] at [%s]" % [p["name"], "reinforces" if is_reinf_hex else "deploys", str(card.get("name", "Unit")), target_key])
	_log("%s deploys [%s] to %s." % [p["name"], card["name"], target_key])
	return {"ok": true}


func _handle_attach_tech(player_idx: int, action: Dictionary) -> Dictionary:
	var p: Dictionary = state["players"][player_idx]
	var card_idx := int(action.get("card_index", -1))
	var army_id := str(action.get("army_id", ""))
	if card_idx < 0 or card_idx >= p["hand"].size():
		return {"ok": false, "error": "Invalid card index."}
	if not state["armies"].has(army_id) or int(state["armies"][army_id]["owner"]) != player_idx:
		return {"ok": false, "error": "Select one of your armies to upgrade."}

	var card: Dictionary = p["hand"][card_idx]
	if str(card.get("card_type", "")) != "tech":
		return {"ok": false, "error": "Card is not a Tech attachment."}

	var has_lab := _player_has_facility_kind(player_idx, "lab") or _player_has_ability(player_idx, "scientist")
	var ap_cost := int(card.get("ap_cost", 1)) + (0 if has_lab else 1)
	if int(p["ap"]) < ap_cost:
		return {"ok": false, "error": "Need %d AP (build a Lab or Scientist for -1 AP)." % ap_cost}
	var cost: Dictionary = card.get("cost", {})
	if not _can_afford(p["resources"], cost):
		return {"ok": false, "error": "Insufficient resources for Tech upgrade."}

	var army: Dictionary = state["armies"][army_id]
	var target_unit: Dictionary = {}
	if not army["units"].is_empty():
		target_unit = army["units"][0]
	elif not army["hero"].is_empty():
		target_unit = army["hero"]
	else:
		return {"ok": false, "error": "No valid unit in army."}

	_spend_resources(p, cost)
	p["ap"] = int(p["ap"]) - ap_cost
	var spent_tech: Dictionary = p["hand"][card_idx]
	p["hand"].remove_at(card_idx)
	p["discard"].append(spent_tech)

	var bonuses: Dictionary = card.get("bonuses", {})
	target_unit["attack"] = clampi(int(target_unit.get("attack", 1)) + int(bonuses.get("attack", 0)), 1, 10)
	target_unit["defense"] = clampi(int(target_unit.get("defense", 1)) + int(bonuses.get("defense", 0)), 1, 10)
	var hp_add := int(bonuses.get("hp", 0))
	target_unit["max_hp"] = int(target_unit.get("max_hp", 2)) + hp_add
	target_unit["hp"] = int(target_unit.get("hp", 2)) + hp_add
	target_unit["stealth"] = int(target_unit.get("stealth", 0)) + int(bonuses.get("stealth", 0))
	target_unit["recon"] = int(target_unit.get("recon", 1)) + int(bonuses.get("recon", 0))
	for ab in bonuses.get("abilities", []):
		if not target_unit["abilities"].has(ab):
			target_unit["abilities"].append(ab)
	var tech_list: Array = target_unit.get("attached_tech", [])
	tech_list.append(card["name"])
	target_unit["attached_tech"] = tech_list

	var ak := HexMath.key(Vector2i(int(army["x"]), int(army["y"])))
	_emit_event("deploy", player_idx, "", ak, str(card["id"]), "%s attaches [%s] at [%s]" % [p["name"], card["name"], ak])
	_log("%s attaches [%s] to %s!" % [p["name"], card["name"], target_unit["name"]])
	return {"ok": true}


func _handle_move_army(player_idx: int, action: Dictionary) -> Dictionary:
	var p: Dictionary = state["players"][player_idx]
	var army_id := str(action.get("army_id", ""))
	var target_key := str(action.get("target_key", ""))
	if int(p["ap"]) < 1:
		return {"ok": false, "error": "Need 1 AP to issue a movement order."}
	if not state["armies"].has(army_id):
		return {"ok": false, "error": "Army not found."}
	var army: Dictionary = state["armies"][army_id]
	if int(army["owner"]) != player_idx:
		return {"ok": false, "error": "Not your army."}
	if str(army.get("committed_to", "")) != "":
		return {"ok": false, "error": "This army is already committed to an assault on [%s]." % str(army["committed_to"])}
	if bool(army.get("moved_this_round", false)):
		return {"ok": false, "error": "This army has already moved this round."}
	if not state["map"]["tiles"].has(target_key):
		return {"ok": false, "error": "Target hex out of bounds."}

	var reachable := get_valid_move_hexes(player_idx, army_id)
	if not reachable.has(target_key):
		return {"ok": false, "error": "Target hex is out of movement or supply range."}

	var from_key := HexMath.key(Vector2i(int(army["x"]), int(army["y"])))
	var enemy_idx := 1 - player_idx
	var tile: Dictionary = state["map"]["tiles"][target_key]
	var has_enemy_army: bool = _find_army_at(target_key, enemy_idx) != ""
	var has_enemy_fac: bool = not tile.get("facility", {}).is_empty() and int(tile["facility"].get("owner", -1)) == enemy_idx
	var has_enclave: bool = not tile.get("enclave", {}).is_empty()
	var existing_bat_idx: int = _find_contested_battle_idx(target_key)
	var lead_id := _army_lead_card_id(army)
	var lead_name := _army_lead_name(army)

	# 1. Moving into a Hostile Hex -> STAGE A CONTESTED BATTLE (Deferred until after both Action Phases!)
	if has_enemy_army or has_enemy_fac or has_enclave:
		var def_idx := -1 if has_enclave and not has_enemy_army and not has_enemy_fac else enemy_idx
		# Prevent Hero conflict if joining an existing friendly assault on same hex
		if existing_bat_idx >= 0 and int(state["contested_battles"][existing_bat_idx]["attacker_idx"]) == player_idx:
			if not army["hero"].is_empty() and _battle_attacker_has_hero(state["contested_battles"][existing_bat_idx]):
				return {"ok": false, "error": "Assault on [%s] already has a commanding Hero." % target_key}
		p["ap"] = int(p["ap"]) - 1
		army["moved_this_round"] = true
		army["committed_to"] = target_key
		_stage_contested_battle(player_idx, def_idx, army_id, from_key, target_key)
		_emit_event("stage_assault", player_idx, from_key, target_key, lead_id, "%s commits [%s] to ASSAULT [%s]!" % [p["name"], lead_name, target_key])
		_log("ASSAULT STAGED: %s commits [%s] from [%s] -> [%s] (resolves in Combat Phase)." % [p["name"], lead_name, from_key, target_key])
		return {"ok": true}

	# 2. Friendly merge / reinforcement / clean movement
	var friendly_aid := _find_army_at(target_key, player_idx)
	if friendly_aid != "" and friendly_aid != army_id:
		var dest_chk: Dictionary = state["armies"][friendly_aid]
		if not dest_chk["hero"].is_empty() and not army["hero"].is_empty():
			return {"ok": false, "error": "Cannot merge two armies that both contain Heroes."}

	p["ap"] = int(p["ap"]) - 1
	army["moved_this_round"] = true

	var tpos := HexMath.parse_key(target_key)
	var is_reinforce: bool = existing_bat_idx >= 0 and int(state["contested_battles"][existing_bat_idx]["defender_idx"]) == player_idx
	if friendly_aid != "" and friendly_aid != army_id:
		var dest: Dictionary = state["armies"][friendly_aid]
		dest["units"].append_array(army["units"])
		if dest["hero"].is_empty() and not army["hero"].is_empty():
			dest["hero"] = army["hero"]
		if not bool(army["stealthed"]):
			dest["stealthed"] = false
		state["armies"].erase(army_id)
		if is_reinforce:
			_emit_event("reinforce", player_idx, from_key, target_key, lead_id, "%s REINFORCES contested hex [%s]!" % [p["name"], target_key])
			_log("REINFORCEMENT: %s marches [%s] into contested [%s]!" % [p["name"], lead_name, target_key])
		else:
			_emit_event("move", player_idx, from_key, target_key, lead_id, "%s merges [%s] at [%s]" % [p["name"], lead_name, target_key])
			_log("%s merges forces at %s." % [p["name"], target_key])
	else:
		army["x"] = tpos.x
		army["y"] = tpos.y
		if tile["is_grove"]:
			tile["owner"] = player_idx
			_emit_event("move", player_idx, from_key, target_key, lead_id, "%s secures GROVE at [%s]!" % [p["name"], target_key])
			_log("%s secures Resin Grove at %s!" % [p["name"], target_key])
		elif is_reinforce:
			_emit_event("reinforce", player_idx, from_key, target_key, lead_id, "%s REINFORCES contested [%s]!" % [p["name"], target_key])
			_log("REINFORCEMENT: %s rushes [%s] to defend [%s]!" % [p["name"], lead_name, target_key])
		else:
			_emit_event("move", player_idx, from_key, target_key, lead_id, "%s moves [%s] to [%s]" % [p["name"], lead_name, target_key])
			_log("%s moves force to %s." % [p["name"], target_key])

	_refresh_explored(player_idx)
	return {"ok": true}


func _stage_contested_battle(attacker_idx: int, defender_idx: int, army_id: String, from_key: String, target_key: String) -> void:
	var idx: int = _find_contested_battle_idx(target_key)
	if idx >= 0 and int(state["contested_battles"][idx]["attacker_idx"]) == attacker_idx:
		var bat: Dictionary = state["contested_battles"][idx]
		if not bat["attacker_army_ids"].has(army_id):
			bat["attacker_army_ids"].append(army_id)
		bat["from_keys"][army_id] = from_key
		return
	var bat_id := "bat_%d" % _alloc_uid()
	state["contested_battles"].append({
		"id": bat_id,
		"target_key": target_key,
		"attacker_idx": attacker_idx,
		"defender_idx": defender_idx,
		"attacker_army_ids": [army_id],
		"from_keys": {army_id: from_key},
	})


func _find_contested_battle_idx(target_key: String) -> int:
	for i in range(state.get("contested_battles", []).size()):
		if str(state["contested_battles"][i].get("target_key", "")) == target_key:
			return i
	return -1


func _battle_attacker_has_hero(bat: Dictionary) -> bool:
	for raw_aid in bat.get("attacker_army_ids", []):
		var aid := str(raw_aid)
		if state["armies"].has(aid) and not state["armies"][aid].get("hero", {}).is_empty():
			return true
	return false


func _handle_toggle_stealth(player_idx: int, action: Dictionary) -> Dictionary:
	var army_id := str(action.get("army_id", ""))
	if not state["armies"].has(army_id):
		return {"ok": false, "error": "Army not found."}
	var army: Dictionary = state["armies"][army_id]
	if int(army["owner"]) != player_idx:
		return {"ok": false, "error": "Not your army."}
	if bool(army["stealthed"]):
		army["stealthed"] = false
		return {"ok": true}
	for u in army["units"]:
		if int(u.get("stealth", 0)) <= 0:
			return {"ok": false, "error": "%s cannot enter Stealth (Stealth 0)." % u["name"]}
	if not army["hero"].is_empty() and int(army["hero"].get("stealth", 0)) <= 0:
		return {"ok": false, "error": "Hero %s cannot enter Stealth." % army["hero"]["name"]}
	army["stealthed"] = true
	return {"ok": true}


func _handle_covert_op(player_idx: int, action: Dictionary) -> Dictionary:
	var p: Dictionary = state["players"][player_idx]
	var army_id := str(action.get("army_id", ""))
	var op := str(action.get("op", ""))
	var target_key := str(action.get("target_key", ""))
	if int(p["ap"]) < 1:
		return {"ok": false, "error": "Need 1 AP for Covert Operation."}
	var free_cov: bool = _player_has_ability(player_idx, "shadow_ledger") and not bool(p.get("free_covert_used", false))
	if not free_cov and int(p["resources"]["juice"]) < 1:
		return {"ok": false, "error": "Need 1 Juice for Covert Operation."}
	if not state["armies"].has(army_id) or int(state["armies"][army_id]["owner"]) != player_idx:
		return {"ok": false, "error": "Invalid operative army."}
	if not state["map"]["tiles"].has(target_key):
		return {"ok": false, "error": "Invalid target hex."}

	var army: Dictionary = state["armies"][army_id]
	var apos := Vector2i(int(army["x"]), int(army["y"]))
	var tpos := HexMath.parse_key(target_key)
	if HexMath.distance(apos, tpos) > 2:
		return {"ok": false, "error": "Operative must be within 2 hexes of target."}

	var stealth_power := _best_ability_stat(army, op, "stealth")
	if stealth_power <= 0:
		return {"ok": false, "error": "No unit in this army has the '%s' covert ability." % op}

	var enemy_idx := 1 - player_idx
	var tile: Dictionary = state["map"]["tiles"][target_key]

	if op == "spy":
		if tile.get("facility", {}).is_empty() or int(tile["facility"].get("owner", -1)) != enemy_idx:
			return {"ok": false, "error": "Spy op requires an enemy HQ or Facility."}
	elif op == "sabotage":
		if tile.get("facility", {}).is_empty() or int(tile["facility"].get("owner", -1)) != enemy_idx:
			return {"ok": false, "error": "Sabotage requires an enemy Facility."}
		if str(tile["facility"].get("card_type", "")) == "hq":
			return {"ok": false, "error": "Cannot sabotage a fortified HQ directly."}
	elif op == "assassinate":
		var eaid_chk := _find_army_at(target_key, enemy_idx)
		if eaid_chk == "" or state["armies"][eaid_chk].get("hero", {}).is_empty():
			return {"ok": false, "error": "Assassinate requires an enemy army led by a Hero."}
	else:
		return {"ok": false, "error": "Unknown covert op: " + op}

	p["ap"] = int(p["ap"]) - 1
	if free_cov:
		p["free_covert_used"] = true
	else:
		p["resources"]["juice"] = int(p["resources"]["juice"]) - 1

	var off_roll := CombatResolver.roll_tactical_dice(clampi(stealth_power + 1, 2, 10), rng)
	var def_stat := 3
	if not tile.get("facility", {}).is_empty():
		def_stat = int(tile["facility"].get("recon", 3)) + (2 if tile["facility"].get("abilities", []).has("radar_array") else 0)
	var def_roll := CombatResolver.roll_tactical_dice(clampi(def_stat, 2, 10), rng)
	var succeeded := int(off_roll["hits"]) >= int(def_roll["hits"])
	var from_key := HexMath.key(apos)

	if op == "spy":
		if succeeded:
			p["spy_intel_rounds"] = 3
			p["stats"]["covert_ops_succeeded"] = int(p["stats"]["covert_ops_succeeded"]) + 1
			_emit_event("covert", player_idx, from_key, target_key, _army_lead_card_id(army), "%s SPY wiretap succeeds on [%s]!" % [p["name"], target_key])
			_log("COVERT SPY SUCCESS (%d vs %d): %s taps enemy comms for 3 rounds!" % [int(off_roll["hits"]), int(def_roll["hits"]), p["name"]])
		else:
			army["stealthed"] = false
			_emit_event("covert", player_idx, from_key, target_key, _army_lead_card_id(army), "%s SPY blown at [%s]!" % [p["name"], from_key])
			_log("COVERT SPY BLOWN (%d vs %d): Operative exposed at %s!" % [int(off_roll["hits"]), int(def_roll["hits"]), from_key])
		return {"ok": true}

	if op == "sabotage":
		if succeeded:
			tile["facility"]["disabled_rounds"] = 2
			tile["facility"]["hp"] = int(tile["facility"].get("hp", 3)) - 2
			p["stats"]["covert_ops_succeeded"] = int(p["stats"]["covert_ops_succeeded"]) + 1
			p["stats"]["facilities_sabotaged"] = int(p["stats"]["facilities_sabotaged"]) + 1
			_emit_event("covert", player_idx, from_key, target_key, _army_lead_card_id(army), "%s SABOTAGES [%s]!" % [p["name"], target_key])
			if int(tile["facility"]["hp"]) <= 0:
				_log("SABOTAGE CRITICAL (%d vs %d): Enemy [%s] destroyed at %s!" % [int(off_roll["hits"]), int(def_roll["hits"]), tile["facility"]["name"], target_key])
				state["players"][enemy_idx]["discard"].append(tile["facility"])
				tile["facility"] = {}
			else:
				_log("SABOTAGE SUCCESS (%d vs %d): Enemy [%s] disabled for 2 rounds (-2 HP)." % [int(off_roll["hits"]), int(def_roll["hits"]), tile["facility"]["name"]])
		else:
			army["stealthed"] = false
			_log("SABOTAGE FAILED (%d vs %d): Charges defused; agent exposed." % [int(off_roll["hits"]), int(def_roll["hits"])])
		return {"ok": true}

	if op == "assassinate":
		var eaid := _find_army_at(target_key, enemy_idx)
		var hero: Dictionary = state["armies"][eaid]["hero"]
		if succeeded:
			var dmg := 2 + maxi(0, int(off_roll["hits"]) - int(def_roll["hits"]))
			hero["hp"] = int(hero.get("hp", 3)) - dmg
			p["stats"]["covert_ops_succeeded"] = int(p["stats"]["covert_ops_succeeded"]) + 1
			_emit_event("covert", player_idx, from_key, target_key, _army_lead_card_id(army), "%s ASSASSINATION strike on [%s]!" % [p["name"], target_key])
			if int(hero["hp"]) <= 0:
				_log("ASSASSINATION (%d vs %d): Enemy Hero [%s] eliminated!" % [int(off_roll["hits"]), int(def_roll["hits"]), hero["name"]])
				state["players"][enemy_idx]["discard"].append(hero)
				state["armies"][eaid]["hero"] = {}
				p["stats"]["heroes_assassinated"] = int(p["stats"]["heroes_assassinated"]) + 1
				if state["armies"][eaid]["units"].is_empty():
					state["armies"].erase(eaid)
			else:
				_log("ASSASSINATION WOUND (%d vs %d): Enemy Hero [%s] takes %d DMG (%d HP left)." % [int(off_roll["hits"]), int(def_roll["hits"]), hero["name"], dmg, int(hero["hp"])])
		else:
			army["stealthed"] = false
			_log("ASSASSINATION FOILED (%d vs %d): Bodyguards intercept strike!" % [int(off_roll["hits"]), int(def_roll["hits"])])
		return {"ok": true}

	return {"ok": false, "error": "Unknown covert op: " + op}


func _handle_bribe_enclave(player_idx: int, action: Dictionary) -> Dictionary:
	var p: Dictionary = state["players"][player_idx]
	var target_key := str(action.get("target_key", ""))
	if int(p["ap"]) < 1:
		return {"ok": false, "error": "Need 1 AP to negotiate with enclave."}
	if not state["map"]["tiles"].has(target_key):
		return {"ok": false, "error": "Invalid hex."}
	var tile: Dictionary = state["map"]["tiles"][target_key]
	if tile.get("enclave", {}).is_empty():
		return {"ok": false, "error": "No neutral enclave at this hex."}

	var tpos := HexMath.parse_key(target_key)
	var adjacent := false
	for a in state["armies"].values():
		if int(a["owner"]) == player_idx and HexMath.distance(Vector2i(int(a["x"]), int(a["y"])), tpos) <= 1:
			adjacent = true
			break
	if not adjacent:
		return {"ok": false, "error": "Move a friendly army adjacent to bribe this enclave."}

	var cost := get_effective_bribe_cost(player_idx, tile["enclave"]["bribe_cost"])
	if not _can_afford(p["resources"], cost):
		return {"ok": false, "error": "Insufficient resources to bribe enclave."}

	_spend_resources(p, cost)
	p["ap"] = int(p["ap"]) - 1
	p["stats"]["enclaves_bribed"] = int(p["stats"]["enclaves_bribed"]) + 1

	var unit_tpl: Dictionary = tile["enclave"]["unit"].duplicate(true)
	unit_tpl["instance_id"] = "ent_%d" % _alloc_uid()
	unit_tpl["owner"] = player_idx
	var ename := str(tile["enclave"]["name"])
	tile["enclave"] = {}

	var aid := "army_%d" % _alloc_uid()
	state["armies"][aid] = {
		"id": aid,
		"owner": player_idx,
		"x": tpos.x,
		"y": tpos.y,
		"units": [unit_tpl],
		"hero": {},
		"stealthed": int(unit_tpl.get("stealth", 0)) > 0,
		"moved_this_round": false,
		"committed_to": "",
	}
	_refresh_explored(player_idx)
	_emit_event("bribe", player_idx, "", target_key, "", "%s bribes [%s] at [%s]!" % [p["name"], ename, target_key])
	_log("%s bribes [%s] at %s — they join the coalition!" % [p["name"], ename, target_key])
	return {"ok": true}


func _handle_defoliate_hex(player_idx: int, action: Dictionary) -> Dictionary:
	var p: Dictionary = state["players"][player_idx]
	var army_id := str(action.get("army_id", ""))
	var target_key := str(action.get("target_key", ""))
	if int(p["ap"]) < 1 or int(p["resources"]["juice"]) < 1:
		return {"ok": false, "error": "Need 1 AP and 1 Juice to launch Defoliant Strike."}
	if not state["armies"].has(army_id) or int(state["armies"][army_id]["owner"]) != player_idx:
		return {"ok": false, "error": "Invalid army."}
	if not state["map"]["tiles"].has(target_key):
		return {"ok": false, "error": "Invalid target hex."}

	var army: Dictionary = state["armies"][army_id]
	if _best_ability_stat(army, "defoliate", "attack") <= 0:
		return {"ok": false, "error": "Army has no Defoliate unit."}
	var apos := Vector2i(int(army["x"]), int(army["y"]))
	var tpos := HexMath.parse_key(target_key)
	if HexMath.distance(apos, tpos) > 2:
		return {"ok": false, "error": "Target must be within 2 hexes."}

	p["ap"] = int(p["ap"]) - 1
	p["resources"]["juice"] = int(p["resources"]["juice"]) - 1
	state["map"]["tiles"][target_key]["terrain"] = "clearing"
	var eaid := _find_army_at(target_key, 1 - player_idx)
	if eaid != "":
		state["armies"][eaid]["stealthed"] = false
	_emit_event("defoliate", player_idx, HexMath.key(apos), target_key, _army_lead_card_id(army), "%s DEFOLIATES [%s]!" % [p["name"], target_key])
	_log("DEFOLIANT STRIKE: %s burns %s to Scorched Clearing (all stealth exposed)!" % [p["name"], target_key])
	return {"ok": true}


func _handle_develop_tactic(player_idx: int) -> Dictionary:
	var p: Dictionary = state["players"][player_idx]
	if int(p["ap"]) < 1 or int(p["resources"]["resin"]) < 1:
		return {"ok": false, "error": "Need 1 AP and 1 Resin to develop a Tactic/Event."}
	if not _player_has_facility_kind(player_idx, "college") and not _player_has_ability(player_idx, "tactician"):
		return {"ok": false, "error": "Requires a War College facility or Tactician Hero."}
	if p["hand"].size() >= _effective_hand_limit(player_idx):
		return {"ok": false, "error": "Hand is full."}

	var found_idx := -1
	for i in range(p["deck"].size()):
		var ct := str(p["deck"][i].get("card_type", ""))
		if ct == "tactic" or ct == "event":
			found_idx = i
			break
	if found_idx == -1:
		return {"ok": false, "error": "No Tactics or Events remaining in deck."}

	p["ap"] = int(p["ap"]) - 1
	p["resources"]["resin"] = int(p["resources"]["resin"]) - 1
	var card: Dictionary = p["deck"][found_idx]
	p["deck"].remove_at(found_idx)
	p["hand"].append(card)
	_log("%s develops [%s] via Command Doctrine." % [p["name"], card["name"]])
	return {"ok": true}


# ------------------------------------------------------------------------------
# POST-TURN COMBAT PHASE & LIFO COMBAT STACK RESOLUTION
# ------------------------------------------------------------------------------

func _enter_combat_phase_or_upkeep() -> void:
	_prune_invalid_battles()
	var cnt: int = state["contested_battles"].size()
	if cnt == 0:
		state["combat"] = {}
		_advance_round()
		return
	if cnt == 1:
		_begin_contested_battle(0)
		return
	# 2+ Contested Battles -> Initiative Winner chooses resolution order!
	state["phase"] = "combat_order"
	state["active_player"] = int(state["initiative"].get("winner", 0))
	state["combat"] = {}
	_log("COMBAT PHASE (%d CONTESTED HEXES): %s holds Initiative to choose battle order." % [
		cnt, state["players"][int(state["active_player"])]["name"]
	])


func _prune_invalid_battles() -> void:
	var kept: Array = []
	for bat in state.get("contested_battles", []):
		var valid_aids: Array = []
		for raw_aid in bat.get("attacker_army_ids", []):
			if state["armies"].has(str(raw_aid)):
				valid_aids.append(str(raw_aid))
		if valid_aids.is_empty():
			continue
		bat["attacker_army_ids"] = valid_aids
		var tk := str(bat["target_key"])
		var tile: Dictionary = state["map"]["tiles"][tk]
		var att_idx := int(bat["attacker_idx"])
		var enemy_idx := 1 - att_idx
		var has_def: bool = (_find_army_at(tk, enemy_idx) != "") or (not tile.get("facility", {}).is_empty() and int(tile["facility"].get("owner", -1)) == enemy_idx) or (not tile.get("enclave", {}).is_empty())
		if not has_def:
			# Defender fled or died before combat -> attacker captures uncontested hex cleanly!
			var lead_aid := str(valid_aids[0])
			var tpos := HexMath.parse_key(tk)
			state["armies"][lead_aid]["x"] = tpos.x
			state["armies"][lead_aid]["y"] = tpos.y
			state["armies"][lead_aid]["committed_to"] = ""
			for i in range(1, valid_aids.size()):
				state["armies"][str(valid_aids[i])]["committed_to"] = ""
			if bool(tile["is_grove"]):
				tile["owner"] = att_idx
			_log("UNCONTESTED CAPTURE: %s walks into abandoned [%s]!" % [state["players"][att_idx]["name"], tk])
			continue
		kept.append(bat)
	state["contested_battles"] = kept


func _handle_choose_battle(player_idx: int, action: Dictionary) -> Dictionary:
	if player_idx != int(state["active_player"]):
		return {"ok": false, "error": "Only the Initiative Winner chooses battle order."}
	var target_key := str(action.get("target_key", ""))
	var bidx := _find_contested_battle_idx(target_key)
	if bidx < 0:
		var raw_idx := int(action.get("battle_index", -1))
		if raw_idx >= 0 and raw_idx < state["contested_battles"].size():
			bidx = raw_idx
		else:
			return {"ok": false, "error": "Invalid contested battle selection."}
	_begin_contested_battle(bidx)
	return {"ok": true}


func _begin_contested_battle(battle_idx: int) -> void:
	var bat: Dictionary = state["contested_battles"][battle_idx]
	state["contested_battles"].remove_at(battle_idx)

	var att_idx := int(bat["attacker_idx"])
	var def_idx := int(bat["defender_idx"])
	var target_key := str(bat["target_key"])
	var combat := CombatResolver.start_combat(state, att_idx, def_idx, bat["attacker_army_ids"], target_key, bat["from_keys"], rng)
	state["combat"] = combat
	_log("COMBAT PHASE: Engagement opens at [%s] (%s)!" % [target_key, str(combat["terrain"]).to_upper()])

	# Open Window 1: PRE-COMBAT DECLARATION & LIFO STACK (Defender's Prerogative first!)
	_open_priority_window_or_advance()


func _open_priority_window_or_advance() -> void:
	var combat: Dictionary = state["combat"]
	var def_can: bool = not bool(combat["is_neutral"]) and CombatResolver.side_can_respond(state, combat, "defender")
	var att_can: bool = CombatResolver.side_can_respond(state, combat, "attacker")

	if def_can:
		combat["awaiting_priority"] = "defender"
		state["phase"] = "combat_priority"
		return
	combat["defender_passed"] = true
	if att_can:
		combat["awaiting_priority"] = "attacker"
		state["phase"] = "combat_priority"
		return
	combat["attacker_passed"] = true

	# Neither side can act right now -> resolve top of stack or advance combat stage!
	_resolve_stack_or_advance_stage()


func _handle_combat_response(player_idx: int, action: Dictionary) -> Dictionary:
	var combat: Dictionary = state["combat"]
	if combat.is_empty() or not bool(combat.get("active", false)):
		return {"ok": false, "error": "No active combat."}
	var side := str(combat.get("awaiting_priority", ""))
	var expected_player := int(combat["defender_idx"]) if side == "defender" else int(combat["attacker_idx"])
	if player_idx != expected_player:
		return {"ok": false, "error": "Waiting for %s priority response." % side}

	var choice := str(action.get("choice", "pass"))
	var card_idx := int(action.get("card_index", -1))
	var res := CombatResolver.apply_priority_action(state, combat, side, choice, card_idx, rng)
	if not res["ok"]:
		return res

	var other_side := "attacker" if side == "defender" else "defender"
	if bool(res.get("pushed_to_stack", false)):
		# Stack Rule: Casting onto the Stack immediately gives opponent priority to respond (e.g. Counter-ECM)!
		var other_can: bool = not (other_side == "defender" and bool(combat["is_neutral"])) and CombatResolver.side_can_respond(state, combat, other_side)
		if other_can:
			combat["awaiting_priority"] = other_side
			state["phase"] = "combat_priority"
			return {"ok": true}
		# Opponent has no legal responses -> auto-pass opponent; let caster hold priority if they can still chain, else resolve top!
		if other_side == "defender":
			combat["defender_passed"] = true
		else:
			combat["attacker_passed"] = true
		if CombatResolver.side_can_respond(state, combat, side):
			combat["awaiting_priority"] = side
			state["phase"] = "combat_priority"
			return {"ok": true}
		if side == "defender":
			combat["defender_passed"] = true
		else:
			combat["attacker_passed"] = true
		_resolve_stack_or_advance_stage()
		return {"ok": true}

	# Player passed priority
	var both_passed: bool = bool(combat["defender_passed"]) and bool(combat["attacker_passed"])
	if not both_passed:
		var other_can2: bool = not (other_side == "defender" and bool(combat["is_neutral"])) and CombatResolver.side_can_respond(state, combat, other_side)
		if other_can2:
			combat["awaiting_priority"] = other_side
			state["phase"] = "combat_priority"
			return {"ok": true}
		combat["defender_passed"] = true
		combat["attacker_passed"] = true

	_resolve_stack_or_advance_stage()
	return {"ok": true}


func _resolve_stack_or_advance_stage() -> void:
	var combat: Dictionary = state["combat"]
	# Pop & resolve top-most item on LIFO Stack; re-open priority if stack still has items AND someone can respond!
	while not combat.get("stack", []).is_empty():
		CombatResolver.resolve_top_of_stack(state, combat, rng)
		combat["defender_passed"] = false
		combat["attacker_passed"] = false
		if not combat["stack"].is_empty():
			var def_can: bool = not bool(combat["is_neutral"]) and CombatResolver.side_can_respond(state, combat, "defender")
			var att_can: bool = CombatResolver.side_can_respond(state, combat, "attacker")
			if def_can:
				combat["awaiting_priority"] = "defender"
				state["phase"] = "combat_priority"
				return
			elif att_can:
				combat["defender_passed"] = true
				combat["awaiting_priority"] = "attacker"
				state["phase"] = "combat_priority"
				return

	# Stack is now empty -> advance stage!
	if str(combat.get("stage", "")) == "pre_combat":
		CombatResolver.roll_engagement_volleys(state, combat, rng)
		_open_priority_window_or_advance()
	else:
		_finalize_active_combat()


func _finalize_active_combat() -> void:
	var combat := CombatResolver.finalize_combat(state, state["combat"])
	state["combat"] = combat
	for line in combat["phase_log"]:
		_log("  > " + str(line))

	var att_idx := int(combat["attacker_idx"])
	if bool(combat["attacker_won"]):
		state["players"][att_idx]["stats"]["combats_won"] = int(state["players"][att_idx]["stats"]["combats_won"]) + 1

	_refresh_explored(0)
	_refresh_explored(1)

	if _check_victory_conditions():
		return

	state["phase"] = "combat_resolved"
	state["active_player"] = int(state["initiative"].get("winner", 0))


func _handle_continue_combat() -> Dictionary:
	state["combat"] = {}
	_enter_combat_phase_or_upkeep()
	return {"ok": true}


# ------------------------------------------------------------------------------
# END TURN & ROUND UPKEEP
# ------------------------------------------------------------------------------

func _handle_end_action_phase(player_idx: int) -> Dictionary:
	var p: Dictionary = state["players"][player_idx]
	p["ap"] = 0
	_log("%s ends Action Phase." % p["name"])

	if int(state["turn_order_pos"]) == 0:
		state["turn_order_pos"] = 1
		state["active_player"] = int(state["turn_order"][1])
		_log("%s begins Action Phase (%d AP)." % [
			state["players"][state["active_player"]]["name"],
			int(state["players"][state["active_player"]]["ap"])
		])
	else:
		# Both players completed their Action Phases -> Resolve all Contested Battles before Upkeep!
		_enter_combat_phase_or_upkeep()
	return {"ok": true}


func _advance_round() -> void:
	for i in range(2):
		var p: Dictionary = state["players"][i]
		if bool(p["hq_alive"]):
			var hq_f: Dictionary = state["map"]["tiles"].get(str(p["hq_key"]), {}).get("facility", {})
			var hq_abs: Array = hq_f.get("abilities", [])
			if _player_has_ability(i, "auto_foundry"):
				p["resources"]["manpower"] = int(p["resources"]["manpower"]) + 1
				p["resources"]["alloy"] = int(p["resources"]["alloy"]) + 3
				p["resources"]["juice"] = int(p["resources"]["juice"]) + 2
				p["resources"]["resin"] = int(p["resources"]["resin"]) + 1
			elif _player_has_ability(i, "spore_harvest"):
				p["resources"]["manpower"] = int(p["resources"]["manpower"]) + 2
				p["resources"]["alloy"] = int(p["resources"]["alloy"]) + 1
				p["resources"]["juice"] = int(p["resources"]["juice"]) + 2
				p["resources"]["resin"] = int(p["resources"]["resin"]) + 2
			elif hq_abs.has("airlift"):
				p["resources"]["manpower"] = int(p["resources"]["manpower"]) + 2
				p["resources"]["alloy"] = int(p["resources"]["alloy"]) + 2
				p["resources"]["juice"] = int(p["resources"]["juice"]) + 3
				p["resources"]["resin"] = int(p["resources"]["resin"]) + 1
			else:
				p["resources"]["manpower"] = int(p["resources"]["manpower"]) + 2
				p["resources"]["alloy"] = int(p["resources"]["alloy"]) + 2
				p["resources"]["juice"] = int(p["resources"]["juice"]) + 2
				p["resources"]["resin"] = int(p["resources"]["resin"]) + 1

	var is_amber_surge: bool = str(state.get("weather", "")) == "amber_surge"
	var sup0 := compute_supplied_hexes(0)
	var sup1 := compute_supplied_hexes(1)
	var grove_scores := [0, 0]
	for k in state["map"]["tiles"].keys():
		var tile: Dictionary = state["map"]["tiles"][k]
		var fac: Dictionary = tile.get("facility", {})
		if not fac.is_empty():
			fac["fired_this_round"] = false
			var fowner := int(fac.get("owner", -1))
			if int(fac.get("disabled_rounds", 0)) > 0:
				fac["disabled_rounds"] = int(fac["disabled_rounds"]) - 1
			elif fowner >= 0 and str(fac.get("facility_kind", "")) == "collector" and not tile.get("resource", {}).is_empty():
				var rt := str(tile["resource"]["type"])
				var yd := int(tile["resource"]["yield"]) + (1 if is_amber_surge else 0)
				if fac.get("abilities", []).has("harvest_bonus"):
					yd += 1
				state["players"][fowner]["resources"][rt] = int(state["players"][fowner]["resources"][rt]) + yd
				if str(tile["terrain"]) == "spore":
					state["players"][fowner]["resources"]["resin"] = int(state["players"][fowner]["resources"]["resin"]) + 1
			elif fowner >= 0 and str(fac.get("facility_kind", "")) == "wormhole":
				state["players"][fowner]["resources"]["resin"] = int(state["players"][fowner]["resources"]["resin"]) + 1

		if bool(tile["is_grove"]):
			var a0 := _find_army_at(k, 0) != ""
			var a1 := _find_army_at(k, 1) != ""
			var fac_own: int = int(fac.get("owner", -1)) if not fac.is_empty() else -1
			if a0 and not a1:
				tile["owner"] = 0
			elif a1 and not a0:
				tile["owner"] = 1
			elif not a0 and not a1 and fac_own >= 0:
				tile["owner"] = fac_own
			var own := int(tile["owner"])
			# Active Grove Extraction: must hold Grove with a friendly army OR facility (Collector/Outpost/Firebase)
			if own == 0 and (a0 or (fac_own == 0 and sup0.has(k))):
				grove_scores[0] += 1
			elif own == 1 and (a1 or (fac_own == 1 and sup1.has(k))):
				grove_scores[1] += 1

	for i in range(2):
		if grove_scores[i] > 0:
			state["players"][i]["vp"] = int(state["players"][i]["vp"]) + grove_scores[i]
			_log("EXTRACTION: %s harvests +%d VP from %d Resin Grove(s) (Total: %d/%d VP)." % [
				state["players"][i]["name"], grove_scores[i], grove_scores[i],
				int(state["players"][i]["vp"]), int(state["map"]["vp_target"])
			])

	for i in range(2):
		state["players"][i]["market_used_this_round"] = false
		state["players"][i]["free_covert_used"] = false
		var has_spore_nexus: bool = _player_has_ability(i, "spore_nexus")
		var sup := compute_supplied_hexes(i)
		for army in state["armies"].values():
			if int(army["owner"]) != i:
				continue
			var ak := HexMath.key(Vector2i(int(army["x"]), int(army["y"])))
			if not sup.has(ak):
				continue
			var on_jungle: bool = str(state["map"]["tiles"][ak].get("terrain", "")) in ["spore", "canopy"]
			for u in army["units"]:
				if (u.get("abilities", []).has("regen") or (has_spore_nexus and on_jungle)) and int(u["hp"]) < int(u["max_hp"]):
					u["hp"] = mini(int(u["max_hp"]), int(u["hp"]) + 1)
			if not army["hero"].is_empty() and (army["hero"].get("abilities", []).has("regen") or (has_spore_nexus and on_jungle)):
				army["hero"]["hp"] = mini(int(army["hero"]["max_hp"]), int(army["hero"]["hp"]) + 1)

		if int(state["players"][i]["spy_intel_rounds"]) > 0:
			state["players"][i]["spy_intel_rounds"] = int(state["players"][i]["spy_intel_rounds"]) - 1

		var room := maxi(0, _effective_hand_limit(i) - state["players"][i]["hand"].size())
		_draw_cards(i, mini(ROUND_DRAW_COUNT, room))

	if int(state.get("weather_rounds", 0)) > 0:
		state["weather_rounds"] = int(state["weather_rounds"]) - 1
		if int(state["weather_rounds"]) <= 0:
			state["weather"] = ""

	if _check_victory_conditions():
		return

	state["round"] = int(state["round"]) + 1
	if int(state["round"]) > int(state["map"]["max_rounds"]):
		var vp0 := int(state["players"][0]["vp"])
		var vp1 := int(state["players"][1]["vp"])
		var w := _resolve_vp_tiebreaker(vp0, vp1)
		_finish_game(w, "Monsoon Blackout (Round %d limit): %s leads in Extraction VP (%d vs %d)." % [
			int(state["map"]["max_rounds"]), state["players"][w]["name"], int(state["players"][w]["vp"]), int(state["players"][1 - w]["vp"])
		])
		return

	state["phase"] = "initiative_bid"
	state["active_player"] = -1
	state["initiative"]["bids"] = {}
	_log("ROUND %d — Resources harvested. Secret Initiative Bidding open." % int(state["round"]))


func _check_victory_conditions() -> bool:
	if state["phase"] == "game_over":
		return true
	var alive0 := bool(state["players"][0]["hq_alive"])
	var alive1 := bool(state["players"][1]["hq_alive"])
	if not alive0 and not alive1:
		_finish_game(0, "Mutual HQ destruction; Player 1 claims sector priority.")
		return true
	if not alive0:
		_finish_game(1, "Decapitation Victory — Command Firebase destroyed!")
		return true
	if not alive1:
		_finish_game(0, "Decapitation Victory — Command Firebase destroyed!")
		return true

	var target := int(state["map"]["vp_target"])
	var vp0 := int(state["players"][0]["vp"])
	var vp1 := int(state["players"][1]["vp"])
	if vp0 >= target or vp1 >= target:
		var w := _resolve_vp_tiebreaker(vp0, vp1)
		_finish_game(w, "Canopy Dominion — %s reached %d Extraction VP!" % [state["players"][w]["name"], int(state["players"][w]["vp"])])
		return true
	return false


func _resolve_vp_tiebreaker(vp0: int, vp1: int) -> int:
	if vp0 != vp1:
		return 0 if vp0 > vp1 else 1
	var g0 := 0
	var g1 := 0
	for t in state["map"]["tiles"].values():
		if bool(t.get("is_grove", false)):
			if int(t.get("owner", -1)) == 0:
				g0 += 1
			elif int(t.get("owner", -1)) == 1:
				g1 += 1
	if g0 != g1:
		return 0 if g0 > g1 else 1
	var f0 := 0
	var f1 := 0
	for a in state["armies"].values():
		var cnt: int = a["units"].size() + (0 if a["hero"].is_empty() else 1)
		if int(a["owner"]) == 0:
			f0 += cnt
		else:
			f1 += cnt
	if f0 != f1:
		return 0 if f0 > f1 else 1
	return 0 if rng.randi_range(0, 1) == 0 else 1


func _finish_game(winner_idx: int, reason: String) -> void:
	state["phase"] = "game_over"
	state["winner"] = winner_idx
	state["win_reason"] = reason
	state["active_player"] = -1
	_log("MATCH COMPLETE: %s WINS! (%s)" % [state["players"][winner_idx]["name"], reason])


# ------------------------------------------------------------------------------
# HELPER QUERIES (Public for UI / AI)
# ------------------------------------------------------------------------------

func compute_supplied_hexes(player_idx: int) -> Dictionary:
	var width := int(state["map"]["width"])
	var height := int(state["map"]["height"])
	var supplied: Dictionary = {}

	for k in state["map"]["tiles"].keys():
		var fac: Dictionary = state["map"]["tiles"][k].get("facility", {})
		if not fac.is_empty() and int(fac.get("owner", -1)) == player_idx and int(fac.get("disabled_rounds", 0)) <= 0:
			var sr := int(fac.get("supply_range", 2))
			for p in HexMath.hexes_in_radius(HexMath.parse_key(k), sr, width, height):
				supplied[HexMath.key(p)] = true

	for army in state["armies"].values():
		if int(army["owner"]) != player_idx:
			continue
		var best_sr := 0
		for u in army["units"]:
			var usr := int(u.get("supply_range", 0))
			if usr > 0:
				best_sr = maxi(best_sr, usr)
		if not army["hero"].is_empty():
			var hsr := int(army["hero"].get("supply_range", 0))
			if hsr > 0:
				best_sr = maxi(best_sr, hsr)
		if best_sr > 0:
			var ap := Vector2i(int(army["x"]), int(army["y"]))
			for p in HexMath.hexes_in_radius(ap, best_sr, width, height):
				supplied[HexMath.key(p)] = true

	return supplied


func get_valid_move_hexes(player_idx: int, army_id: String) -> Dictionary:
	if not state["armies"].has(army_id):
		return {}
	var army: Dictionary = state["armies"][army_id]
	if int(army["owner"]) != player_idx:
		return {}
	if str(army.get("committed_to", "")) != "" or bool(army.get("moved_this_round", false)):
		return {}
	var width := int(state["map"]["width"])
	var height := int(state["map"]["height"])
	var start := Vector2i(int(army["x"]), int(army["y"]))

	var min_move := 99
	var all_air := true
	var is_deep_scout := true
	var has_spearhead := false
	for u in army["units"]:
		min_move = mini(min_move, int(u.get("move", 1)))
		var uabs: Array = u.get("abilities", [])
		if not uabs.has("airlift"):
			all_air = false
		if str(u.get("subtype", "")) != "recon" and int(u.get("stealth", 0)) < 3:
			is_deep_scout = false
		if uabs.has("siege") or uabs.has("breakthrough") or uabs.has("mobile_spawn"):
			has_spearhead = true
	if not army["hero"].is_empty():
		min_move = mini(min_move, int(army["hero"].get("move", 2)))
		var habs: Array = army["hero"].get("abilities", [])
		if not habs.has("airlift"):
			all_air = false
		if int(army["hero"].get("stealth", 0)) < 3:
			is_deep_scout = false
		if habs.has("siege") or habs.has("breakthrough") or habs.has("mobile_spawn"):
			has_spearhead = true
	if min_move == 99 or min_move <= 0:
		return {}

	var enemy_keys: Dictionary = {}
	var enemy_idx := 1 - player_idx
	for a in state["armies"].values():
		if int(a["owner"]) == enemy_idx:
			enemy_keys[HexMath.key(Vector2i(int(a["x"]), int(a["y"])))] = true
	for k in state["map"]["tiles"].keys():
		var t: Dictionary = state["map"]["tiles"][k]
		if not t.get("enclave", {}).is_empty():
			enemy_keys[k] = true
		elif not t.get("facility", {}).is_empty() and int(t["facility"].get("owner", -1)) == enemy_idx:
			enemy_keys[k] = true

	var squall_grounded: bool = str(state.get("weather", "")) == "monsoon_squall"
	if squall_grounded:
		all_air = false
	var river_free: bool = _player_has_ability(player_idx, "river_mastery")
	var raw := HexMath.compute_reachable(start, min_move, all_air, state["map"]["tiles"], width, height, {}, enemy_keys, river_free)
	var supplied := compute_supplied_hexes(player_idx)
	# Expeditionary reach beyond supply: 1 hex for standard forces, 2 hexes for Deep Scouts or Siege/Breakthrough Spearheads
	var max_expedition := 2 if (is_deep_scout or has_spearhead) else 1

	var valid: Dictionary = {}
	for k in raw.keys():
		if all_air or supplied.has(k):
			valid[k] = raw[k]
		else:
			var pos := HexMath.parse_key(k)
			var near_supply := false
			for sk in supplied.keys():
				if HexMath.distance(pos, HexMath.parse_key(sk)) <= max_expedition:
					near_supply = true
					break
			if near_supply:
				valid[k] = raw[k]
	return valid


func get_effective_bribe_cost(player_idx: int, base_cost: Dictionary) -> Dictionary:
	var discount := _player_has_ability(player_idx, "bribe_master")
	var out: Dictionary = {}
	for rk in base_cost.keys():
		var v := int(base_cost[rk])
		out[rk] = int(v / 2) if discount else v
	return out


func build_match_summary(player_idx: int) -> Dictionary:
	var p: Dictionary = state["players"][player_idx]
	return {
		"won": int(state["winner"]) == player_idx,
		"win_reason": str(state["win_reason"]),
		"rounds": int(state["round"]),
		"vp": int(p["vp"]),
		"coalition_size": p["factions"].size(),
		"factions": p["factions"].duplicate(),
		"stats": p["stats"].duplicate(true),
	}


# ------------------------------------------------------------------------------
# INTERNAL UTILITIES
# ------------------------------------------------------------------------------

func _emit_event(etype: String, actor: int, from_key: String, to_key: String, card_id: String, label_txt: String) -> void:
	state["event_seq"] = int(state.get("event_seq", 0)) + 1
	var ev := {
		"seq": int(state["event_seq"]),
		"type": etype,
		"actor": actor,
		"from_key": from_key,
		"to_key": to_key,
		"card_id": card_id,
		"label": label_txt,
	}
	state["recent_events"].append(ev)
	if state["recent_events"].size() > 24:
		state["recent_events"].remove_at(0)


func _army_lead_card_id(army: Dictionary) -> String:
	if not army.get("hero", {}).is_empty():
		return str(army["hero"].get("id", ""))
	if not army.get("units", []).is_empty():
		return str(army["units"][0].get("id", ""))
	return ""


func _army_lead_name(army: Dictionary) -> String:
	if not army.get("hero", {}).is_empty():
		return str(army["hero"].get("name", "Hero"))
	if not army.get("units", []).is_empty():
		return str(army["units"][0].get("name", "Squad"))
	return "Force"


func _instantiate_entity(card: Dictionary, owner_idx: int) -> Dictionary:
	if card.is_empty():
		return {}
	var inst := card.duplicate(true)
	inst["instance_id"] = "ent_%d" % _alloc_uid()
	inst["owner"] = owner_idx
	inst["max_hp"] = int(card.get("hp", 3))
	inst["hp"] = int(card.get("hp", 3))
	inst["attached_tech"] = []
	return inst


func _alloc_uid() -> int:
	_next_uid += 1
	return _next_uid


func _draw_cards(player_idx: int, count: int) -> void:
	var p: Dictionary = state["players"][player_idx]
	for _i in range(count):
		if p["deck"].is_empty():
			break
		p["hand"].append(p["deck"].pop_back())


func _effective_hand_limit(player_idx: int) -> int:
	var base := int(state["players"][player_idx]["hand_limit"])
	if _player_has_ability(player_idx, "hand_plus_1"):
		return maxi(base, 9)
	return base


static func _is_spawn_facility(fac: Dictionary) -> bool:
	var ct := str(fac.get("card_type", ""))
	var fk := str(fac.get("facility_kind", ""))
	return ct == "hq" or fk == "firebase" or fk == "outpost"


func _player_has_facility_kind(player_idx: int, kind: String) -> bool:
	for k in state["map"]["tiles"].keys():
		var fac: Dictionary = state["map"]["tiles"][k].get("facility", {})
		if not fac.is_empty() and int(fac.get("owner", -1)) == player_idx and int(fac.get("disabled_rounds", 0)) <= 0:
			if str(fac.get("facility_kind", "")) == kind:
				return true
	return false


func _player_has_ability(player_idx: int, ability: String) -> bool:
	for k in state["map"]["tiles"].keys():
		var fac: Dictionary = state["map"]["tiles"][k].get("facility", {})
		if not fac.is_empty() and int(fac.get("owner", -1)) == player_idx and fac.get("abilities", []).has(ability):
			return true
	for army in state["armies"].values():
		if int(army["owner"]) != player_idx:
			continue
		if not army["hero"].is_empty() and army["hero"].get("abilities", []).has(ability):
			return true
		for u in army["units"]:
			if u.get("abilities", []).has(ability):
				return true
	return false


func _best_ability_stat(army: Dictionary, ability: String, stat_key: String) -> int:
	var best := 0
	for u in army["units"]:
		if u.get("abilities", []).has(ability):
			best = maxi(best, int(u.get(stat_key, 1)))
	if not army["hero"].is_empty() and army["hero"].get("abilities", []).has(ability):
		best = maxi(best, int(army["hero"].get(stat_key, 1)))
	return best


func _find_army_at(tile_key: String, owner_idx: int) -> String:
	for aid in state["armies"].keys():
		var a: Dictionary = state["armies"][aid]
		if int(a["owner"]) == owner_idx and HexMath.key(Vector2i(int(a["x"]), int(a["y"]))) == tile_key:
			return aid
	return ""


func _refresh_explored(player_idx: int) -> void:
	var vis: Dictionary = FogOfWar.compute_visibility(state, player_idx)["visible"]
	var exp_dict: Dictionary = state["players"][player_idx]["explored"]
	for k in vis.keys():
		exp_dict[k] = true


func _can_afford(res: Dictionary, cost: Dictionary) -> bool:
	for rk in cost.keys():
		if int(res.get(rk, 0)) < int(cost[rk]):
			return false
	return true


func _spend_resources(p: Dictionary, cost: Dictionary) -> void:
	for rk in cost.keys():
		p["resources"][rk] = int(p["resources"].get(rk, 0)) - int(cost[rk])


func _shuffle_array(arr: Array) -> void:
	for i in range(arr.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp


func _log(msg: String) -> void:
	state["log"].append("[R%02d] %s" % [int(state.get("round", 1)), msg])
