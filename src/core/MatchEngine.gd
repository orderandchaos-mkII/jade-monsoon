class_name MatchEngine
extends RefCounted

## Authoritative, headless rules engine for Jade Monsoon.
## Decoupled from Godot scene nodes so it runs identically on Host, Solo AI, and headless tests.
## Round Flow:
##   1. "initiative_bid"  — Secret resource bidding for the opening turn
##   2. "action"          — Alternate single orders in Operations, then Attacks
##   3. "combat_order"    — Take turns choosing contested battles
##   4. "combat_priority" — True two-window LIFO Combat Stack (Pre-Combat Events/Drops/Reinforcements
##                          -> Engagement Roll -> Post-Roll Fate/Tactics/Wards/Counters)
##   5. "combat_resolved" — Battle outcome review before next contested battle or Round Upkeep

const MAX_INITIATIVE_DICE := 8
const INITIATIVE_DIE_COSTS := [1, 1, 2, 2, 3] # Escalating cost per bonus die (+1..+5 dice -> 1, 2, 4, 6, 9 res)
const ARMY_ORDER_FLAGS := ["utility_used", "cloaked_this_round", "smoked_this_round"]
const LIMITED_LANDINGS := ["airbridge", "river_landing", "assembly"]
const FORWARD_MODES := ["vanguard", "infiltrate", "airbridge", "river_landing", "assembly"]
const OPENING_HAND_SIZE := 6
const ROUND_DRAW_COUNT := 2
const SILO_BOMBARD_RANGE := 6
const ARTILLERY_MIN_RANGE := 2 # Indirect Artillery & Ballistic Silos cannot fire into adjacent (dist 1) deadzone


static func initiative_cost_for_bonus_dice(bonus_dice: int) -> int:
	var cost := 0
	for i in range(maxi(0, bonus_dice)):
		cost += INITIATIVE_DIE_COSTS[mini(i, INITIATIVE_DIE_COSTS.size() - 1)]
	return cost


static func initiative_max_spend(base_dice: int) -> int:
	return initiative_cost_for_bonus_dice(maxi(0, MAX_INITIATIVE_DICE - base_dice))


static func initiative_bonus_dice_for_spend(total_spent: int, base_dice: int) -> int:
	var max_extra := maxi(0, MAX_INITIATIVE_DICE - base_dice)
	var rem := maxi(0, total_spent)
	var bonus := 0
	for i in range(max_extra):
		var c: int = INITIATIVE_DIE_COSTS[mini(i, INITIATIVE_DIE_COSTS.size() - 1)]
		if rem >= c:
			rem -= c
			bonus += 1
		else:
			break
	return bonus


static func initiative_bid_progress(total_spent: int, base_dice: int) -> Dictionary:
	var max_extra := maxi(0, MAX_INITIATIVE_DICE - base_dice)
	var bonus := initiative_bonus_dice_for_spend(total_spent, base_dice)
	var used_for_bonus := initiative_cost_for_bonus_dice(bonus)
	var partial := maxi(0, total_spent - used_for_bonus)
	var at_cap := bonus >= max_extra
	var next_cost: int = 0 if at_cap else int(INITIATIVE_DIE_COSTS[mini(bonus, INITIATIVE_DIE_COSTS.size() - 1)])
	var needed := 0 if at_cap else maxi(0, next_cost - partial)
	return {
		"bonus_dice": bonus,
		"next_cost": next_cost,
		"partial": partial,
		"needed_for_next": needed,
		"at_cap": at_cap,
		"max_spend": initiative_cost_for_bonus_dice(max_extra),
	}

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

	var map_data: Dictionary = MapGenerator.build_custom_map(config["custom_map"]) if (config.has("custom_map") and config["custom_map"] is Dictionary) else MapGenerator.generate(preset, map_seed)
	var fixed_deck_order: bool = bool(config.get("fixed_deck_order", false))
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
		if not fixed_deck_order:
			_shuffle_array(deck_cards)
			# Ensure opening 6-card hand never starts clogged with unplayable Turn-1 FOBs (move FOBs deeper in deck!)
			var non_fobs: Array = []
			var fobs: Array = []
			for dc_i in deck_cards:
				if str(dc_i.get("card_type", "")) == "facility" and is_fob_kind(str(dc_i.get("facility_kind", ""))):
					fobs.append(dc_i)
				else:
					non_fobs.append(dc_i)
			if non_fobs.size() >= OPENING_HAND_SIZE and not fobs.is_empty():
				# Remember draw_cards pops from back(): place 6 non-FOBs at the back, mix FOBs into the rest of deck!
				var top_hand: Array = non_fobs.slice(non_fobs.size() - OPENING_HAND_SIZE)
				var rest_deck: Array = non_fobs.slice(0, non_fobs.size() - OPENING_HAND_SIZE)
				rest_deck.append_array(fobs)
				_shuffle_array(rest_deck)
				rest_deck.append_array(top_hand)
				deck_cards = rest_deck

		var primary_f := str(d.get("primary_faction", "riverine"))
		var coalition: Array = d.get("factions", [primary_f]).duplicate()
		var base_hand := 9 if primary_f == "rusted" else 8
		var hq_tpl: Dictionary = _card_db.get_card(str(d.get("hq_id", "riv_hq"))).duplicate(true)
		hq_tpl["is_foil"] = bool(d.get("hq_foil", false))
		if hq_tpl.get("abilities", []).has("hand_plus_1"):
			base_hand = maxi(base_hand, 9)

		var is_tutorial: bool = bool(config.get("tutorial_mode", false))
		var start_res := {"manpower": 5, "alloy": 5, "juice": 4, "resin": 3} if is_tutorial else {"manpower": 3, "alloy": 3, "juice": 3, "resin": 2}
		if not is_tutorial:
			if hq_tpl.get("abilities", []).has("auto_foundry"):
				start_res = {"manpower": 2, "alloy": 4, "juice": 3, "resin": 2}
			elif hq_tpl.get("abilities", []).has("spore_harvest"):
				start_res = {"manpower": 3, "alloy": 2, "juice": 3, "resin": 3}
			elif hq_tpl.get("abilities", []).has("command_aura"):
				start_res = {"manpower": 3, "alloy": 3, "juice": 2, "resin": 3}
		else:
			if hq_tpl.get("abilities", []).has("auto_foundry"):
				start_res = {"manpower": 4, "alloy": 6, "juice": 4, "resin": 3}
			elif hq_tpl.get("abilities", []).has("spore_harvest"):
				start_res = {"manpower": 5, "alloy": 4, "juice": 4, "resin": 4}
			elif hq_tpl.get("abilities", []).has("command_aura"):
				start_res = {"manpower": 5, "alloy": 5, "juice": 3, "resin": 4}

		var custom_sr: Array = config.get("start_resources", [])
		if i < custom_sr.size() and custom_sr[i] is Dictionary:
			start_res = custom_sr[i].duplicate(true)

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
			"hand_limit": base_hand,
			"deck": deck_cards,
			"hand": [],
			"discard": [],
			"explored": {},
			"spy_intel_rounds": 0,
			"market_used_this_round": false,
			"free_covert_used": false,
			"drew_this_round": false,
			"developed_this_round": false,
			"attached_this_round": false,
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
		"order_phase": "",
		"order_id": 0,
		"last_passer": -1,
		"battle_picker": 0,
		"winner": -1,
		"win_type": "",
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
		"events_by_player": [[], []],
		"event_seq": 0,
		"logs_by_player": [[], []],
		"tutorial_mode": bool(config.get("tutorial_mode", false)),
		"disable_clock": bool(config.get("disable_clock", false)),
		"reveal_all": bool(config.get("reveal_all", false)),
		"scripted_rolls": config.get("scripted_rolls", {}).duplicate(true),
	}

	# Optional pre-deployed units for curated scenarios / advanced training missions
	for ia in config.get("initial_armies", []):
		if not (ia is Dictionary):
			continue
		var i_own := int(ia.get("owner", 0))
		var i_cid := str(ia.get("card_id", ""))
		var i_key := str(ia.get("key", ""))
		if i_own < 0 or i_own > 1 or not state["map"]["tiles"].has(i_key):
			continue
		var itpl: Dictionary = _card_db.get_card(i_cid)
		if itpl.is_empty():
			continue
		var ient := _instantiate_entity(itpl, i_own)
		var ipos := HexMath.parse_key(i_key)
		var iaid := "army_%d" % _alloc_uid()
		var is_h := str(itpl.get("card_type", "")) == "hero"
		state["armies"][iaid] = {
			"id": iaid,
			"owner": i_own,
			"x": ipos.x,
			"y": ipos.y,
			"units": [] if is_h else [ient],
			"hero": ient if is_h else {},
			"cargo": [],
			"stealthed": bool(ia.get("stealthed", int(ient.get("stealth", 0)) > 0)),
			"moved_this_round": false,
			"unloaded_this_round": false,
			"committed_to": "",
		}
		if bool(state["map"]["tiles"][i_key].get("is_grove", false)):
			state["map"]["tiles"][i_key]["owner"] = i_own

	for i in range(2):
		draw_cards(state, i, OPENING_HAND_SIZE)
		_refresh_explored(i)

	_log("MATCH START: %s vs %s on %s (VP Target: %d, Max Rounds: %d)." % [
		players[0]["name"], players[1]["name"],
		MapGenerator.PRESETS.get(preset, {}).get("name", preset),
		int(map_data["vp_target"]), int(map_data["max_rounds"])
	])
	_log("ROUND 1 — Secret Initiative Bidding open.")
	return {"ok": true}


func get_view_for_player(player_idx: int, for_ui := true) -> Dictionary:
	var view := FogOfWar.project_for_player(state, player_idx, for_ui)
	if for_ui and state["phase"] == "action" and state["active_player"] == player_idx:
		view["order_options"] = OrderOptions.summary(self, view, player_idx)
	return view


func tick_clock(delta_sec: float) -> void:
	if delta_sec <= 0.0 or state.is_empty() or bool(state.get("disable_clock", false)) or bool(state.get("tutorial_mode", false)):
		return
	var running: Array[int] = []
	var players: Array = state["players"]
	match state["phase"]:
		"initiative_bid":
			for i in range(2):
				if not players[i]["bid_submitted"]:
					running.append(i)
		"action", "combat_order":
			running.append(int(state["active_player"]))
		"combat_priority":
			var combat: Dictionary = state["combat"]
			var side := str(combat.get("awaiting_priority", ""))
			if side in ["attacker", "defender"] and int(combat[side + "_idx"]) >= 0:
				running.append(int(combat[side + "_idx"]))
		_:
			return

	# Both uncommitted players are on the clock. Stop at the first expiry, even
	# when one long frame would otherwise take both clocks below zero.
	var elapsed := delta_sec
	for i in running:
		elapsed = minf(elapsed, float(players[i]["clock_seconds"]))
	var expired := -1
	for i in running:
		players[i]["clock_seconds"] = float(players[i]["clock_seconds"]) - elapsed
		if players[i]["clock_seconds"] <= 0.0:
			if expired != -1:
				var winner := _resolve_vp_tiebreaker(int(players[0]["vp"]), int(players[1]["vp"]))
				_finish_game(winner, "Both clocks expired simultaneously. Sector tiebreak applied.", "clock")
				return
			expired = i
	if expired >= 0:
		_finish_game(1 - expired, "%s ran out of time on the tactical clock." % players[expired]["name"], "clock")


func execute_action(player_idx: int, action: Dictionary) -> Dictionary:
	if state.is_empty():
		return {"ok": false, "error": "Match not initialized."}
	if state["phase"] == "game_over":
		return {"ok": false, "error": "Match is already over."}
	if player_idx < 0 or player_idx > 1:
		return {"ok": false, "error": "Invalid player index."}

	var atype := str(action.get("type", ""))
	if atype == "FORFEIT":
		var forfeiter_name := str(state["players"][player_idx]["name"])
		_log("%s concedes the sector." % forfeiter_name)
		_finish_game(1 - player_idx, "%s forfeited the match." % forfeiter_name, "forfeit")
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
			if int(action.get("order_id", state["order_id"])) != int(state["order_id"]):
				return {"ok": false, "error": "That turn has already ended."}
			if atype == "PASS":
				_pass_order(player_idx)
				return {"ok": true}
			var attack := atype in ["STAGE_ATTACK", "SILO_BOMBARD"]
			if attack != (state["order_phase"] == "attacks"):
				return {"ok": false, "error": "Wait for Attacks." if attack else "That order requires Operations."}
			var result := _execute_order(player_idx, action, atype)
			if result["ok"] and state["phase"] == "action":
				state["last_passer"] = -1
				_transfer_order(player_idx)
			return result

	return {"ok": false, "error": "Unhandled match phase."}


func _execute_order(player_idx: int, action: Dictionary, atype: String) -> Dictionary:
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
		"STAGE_ATTACK":
			return _handle_stage_attack(player_idx, action)
		"UNLOAD_CARGO":
			return _handle_unload_cargo(player_idx, action)
		"TOGGLE_STEALTH":
			return _handle_toggle_stealth(player_idx, action)
		"COVERT_OP":
			return _handle_covert_op(player_idx, action)
		"BRIBE_ENCLAVE":
			return _handle_bribe_enclave(player_idx, action)
		"DEFOLIATE_HEX":
			return _handle_defoliate_hex(player_idx, action)
		"SMOKE_HEX":
			return _handle_smoke_hex(player_idx, action)
		"DEVELOP_TACTIC":
			return _handle_develop_tactic(player_idx)
		_:
			return {"ok": false, "error": "Unknown action type: " + atype}


func _transfer_order(player_idx: int) -> void:
	state["order_id"] += 1
	state["active_player"] = 1 - player_idx


func _pass_order(player_idx: int) -> void:
	_log("%s passes." % state["players"][player_idx]["name"])
	_transfer_order(player_idx)
	if state["last_passer"] == -1:
		state["last_passer"] = player_idx
		return

	# The second pass hands the next decision back to the first passer.
	state["last_passer"] = -1
	if state["order_phase"] == "operations":
		state["order_phase"] = "attacks"
		_log("ATTACKS — %s has initiative." % state["players"][state["active_player"]]["name"])
	else:
		state["order_phase"] = ""
		state["battle_picker"] = state["active_player"]
		_enter_combat_phase_or_upkeep()


# ------------------------------------------------------------------------------
# INITIATIVE PHASE
# ------------------------------------------------------------------------------

func _handle_bid_initiative(player_idx: int, action: Dictionary) -> Dictionary:
	var p: Dictionary = state["players"][player_idx]
	if bool(p["bid_submitted"]):
		return {"ok": false, "error": "Initiative bid already submitted."}

	if not action.get("bid", {}) is Dictionary:
		return {"ok": false, "error": "Invalid initiative bid."}
	var bid: Dictionary = action.get("bid", {})
	var spent := {}
	var total_spent := 0
	for rk in ["manpower", "alloy", "juice", "resin"]:
		var amt := int(bid.get(rk, 0))
		if amt < 0 or amt > int(p["resources"].get(rk, 0)):
			return {"ok": false, "error": "Insufficient %s for initiative bid." % rk}
		if amt > 0:
			spent[rk] = amt
		total_spent += amt

	var base_dice := 4 if p["factions"].size() == 1 else 3
	var max_spend := initiative_max_spend(base_dice)
	if total_spent > max_spend:
		return {"ok": false, "error": "Maximum bid spend is %d resources (%d dice cap)." % [max_spend, MAX_INITIATIVE_DICE]}

	var bonus_dice := initiative_bonus_dice_for_spend(total_spent, base_dice)
	p["bid_submitted"] = true
	state["initiative"]["bids"][player_idx] = {
		"extra_dice": bonus_dice,
		"total_dice": base_dice + bonus_dice,
		"total_spent": total_spent,
		"spent": spent,
	}

	if state["players"][0]["bid_submitted"] and state["players"][1]["bid_submitted"]:
		_resolve_initiative()

	return {"ok": true}


func _resolve_initiative() -> void:
	# Settle both bids together. A wiretap must not reveal a sealed bid through
	# the change in the opponent's resources before the other player commits.
	for i in range(2):
		_spend_resources(state["players"][i], state["initiative"]["bids"][i]["spent"])
	var s0 := CombatResolver._pop_scripted_faces(state, "init_p0")
	var s1 := CombatResolver._pop_scripted_faces(state, "init_p1")
	var r0 := CombatResolver.roll_tactical_dice(int(state["initiative"]["bids"][0]["total_dice"]), rng, s0)
	var r1 := CombatResolver.roll_tactical_dice(int(state["initiative"]["bids"][1]["total_dice"]), rng, s1)

	var winner := 0
	if int(r1["hits"]) > int(r0["hits"]):
		winner = 1
	elif int(r1["hits"]) == int(r0["hits"]):
		if int(r1["dice"]) > int(r0["dice"]):
			winner = 1
		elif int(r1["dice"]) == int(r0["dice"]):
			winner = rng.randi_range(0, 1)

	state["initiative"]["last_rolls"] = {0: r0, 1: r1}
	state["initiative"]["winner"] = winner
	state["active_player"] = winner
	state["phase"] = "action"
	state["contested_battles"] = []
	state["combat"] = {}

	state["order_phase"] = "operations"
	state["last_passer"] = -1
	state["battle_picker"] = winner
	for i in range(2):
		var p: Dictionary = state["players"][i]
		p["bid_submitted"] = false

	for aid in state["armies"].keys():
		state["armies"][aid]["moved_this_round"] = false
		state["armies"][aid]["unloaded_this_round"] = false
		for flag in ARMY_ORDER_FLAGS:
			state["armies"][aid][flag] = false
		state["armies"][aid]["committed_to"] = ""

	_log("INITIATIVE R%d: %s rolled %d/%d vs %s %d/%d -> %s opens Operations." % [
		int(state["round"]),
		state["players"][0]["name"], int(r0["hits"]), int(r0["dice"]),
		state["players"][1]["name"], int(r1["hits"]), int(r1["dice"]),
		state["players"][winner]["name"]
	])


# ------------------------------------------------------------------------------
# ORDER HANDLERS
# ------------------------------------------------------------------------------

func _handle_draw_card(player_idx: int) -> Dictionary:
	var p: Dictionary = state["players"][player_idx]
	if p.get("drew_this_round", false):
		return {"ok": false, "error": "Already drew an extra card this round."}
	if p["hand"].size() >= effective_hand_limit(state, player_idx):
		return {"ok": false, "error": "Hand is already at limit (%d)." % effective_hand_limit(state, player_idx)}
	if p["deck"].is_empty():
		return {"ok": false, "error": "Wardeck is empty."}
	p["drew_this_round"] = true
	draw_cards(state, player_idx, 1)
	_log("%s draws 1 card." % p["name"])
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
	if not can_afford(p["resources"], cost):
		return {"ok": false, "error": "Insufficient resources for %s." % str(card["name"])}

	_spend_resources(p, cost)
	p["hand"].remove_at(card_idx)
	p["discard"].append(card)

	var eff: Dictionary = card.get("effect", {})
	var rdict: Dictionary = eff.get("resources", {})
	for rk in rdict.keys():
		p["resources"][rk] = int(p["resources"].get(rk, 0)) + int(rdict[rk])
	draw_cards(state, player_idx, int(eff.get("draw", 0)))
	_emit_event("supply_drop", player_idx, "", str(p["hq_key"]), str(card["id"]), "%s calls [%s]!" % [p["name"], card["name"]],
		"%s calls Supply Drop [%s] (%s)!" % [p["name"], card["name"], CombatResolver.describe_card_effect(card)])
	return {"ok": true}


func _handle_play_operation(player_idx: int, action: Dictionary) -> Dictionary:
	var p: Dictionary = state["players"][player_idx]
	var card_idx := int(action.get("card_index", -1))
	if card_idx < 0 or card_idx >= p["hand"].size():
		return {"ok": false, "error": "Invalid card index."}
	var card: Dictionary = p["hand"][card_idx]
	if str(card.get("card_type", "")) != "event" or str(card.get("timing", "")) != "action_op":
		return {"ok": false, "error": "[%s] cannot be played as an operation." % str(card.get("name", "Card"))}

	var cost: Dictionary = card.get("cost", {})
	if not can_afford(p["resources"], cost):
		return {"ok": false, "error": "Insufficient resources for %s." % str(card["name"])}

	_spend_resources(p, cost)
	p["hand"].remove_at(card_idx)
	p["discard"].append(card)

	var eff: Dictionary = card.get("effect", {})
	var etype := str(eff.get("type", ""))
	match etype:
		"weather_squall":
			state["weather"] = "monsoon_squall"
			state["weather_rounds"] = 2
			_log("SECTOR WEATHER [%s]: Category-5 Monsoon Squall grounds Airlift & cuts Recon by 1 for 2 rounds!" % card["name"])
		"weather_ion":
			state["weather"] = "ion_storm"
			state["weather_rounds"] = 2
			_log("SECTOR WEATHER [%s]: Solar Ion Storm disables Radar & Drop-Pods for 2 rounds!" % card["name"])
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
			if best_idx >= 0 and p["hand"].size() < effective_hand_limit(state, player_idx):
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
				_log("DISCARD RECOVERY [%s]: %s recovers [%s] to hand!" % [card["name"], p["name"], str(rec.get("name", "Unit"))], player_idx)
			else:
				# Fallback resource + card burst so discard recursion is never a dead play!
				p["resources"]["alloy"] = int(p["resources"]["alloy"]) + 2
				p["resources"]["resin"] = int(p["resources"]["resin"]) + 1
				draw_cards(state, player_idx, 1)
				_log("FIELD SALVAGE [%s]: No eligible corpse in discard — recovers +2AL, +1RS & draws 1!" % card["name"], player_idx)
		_:
			draw_cards(state, player_idx, 1)
			_log("%s executes Operation [%s]." % [p["name"], card["name"]], player_idx)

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
	_log("EXCHANGE: %s converts 2 %s -> 1 %s." % [p["name"], r_from.to_upper(), r_to.to_upper()], player_idx)
	return {"ok": true}


func _handle_silo_bombard(player_idx: int, action: Dictionary) -> Dictionary:
	var p: Dictionary = state["players"][player_idx]
	if int(p["resources"].get("juice", 0)) < 1:
		return {"ok": false, "error": "Need 1 Juice for Silo Bombardment."}
	var from_key := str(action.get("from_key", ""))
	var target_key := str(action.get("target_key", ""))
	if not state["map"]["tiles"].has(from_key) or not state["map"]["tiles"].has(target_key):
		return {"ok": false, "error": "Invalid bombardment coordinates."}
	var fac: Dictionary = state["map"]["tiles"][from_key].get("facility", {})
	if fac.is_empty() or int(fac.get("owner", -1)) != player_idx or str(fac.get("facility_kind", "")) != "silo":
		return {"ok": false, "error": "Select an active friendly Artillery Silo."}
	if int(fac.get("disabled_rounds", 0)) > 0 or bool(fac.get("fired_this_round", false)):
		return {"ok": false, "error": "Artillery Silo is disabled or already fired this round."}
	var silo_dist := HexMath.distance(HexMath.parse_key(from_key), HexMath.parse_key(target_key))
	if silo_dist < ARTILLERY_MIN_RANGE:
		return {"ok": false, "error": "Target is inside Ballistic Silo minimum range (min %d hexes)." % ARTILLERY_MIN_RANGE}
	if silo_dist > SILO_BOMBARD_RANGE:
		return {"ok": false, "error": "Target exceeds Ballistic Silo range (%d hexes)." % SILO_BOMBARD_RANGE}
	var enemy_idx := 1 - player_idx
	var vis_info := FogOfWar.compute_visibility(state, player_idx)
	var vis_tiles: Dictionary = vis_info["visible"]
	var det_armies: Dictionary = vis_info["detected_armies"]
	var raw_eaid := _find_army_at(target_key, enemy_idx)
	var eaid := raw_eaid if (raw_eaid != "" and det_armies.has(raw_eaid)) else ""
	if eaid != "" and is_flying_army(state["armies"][eaid]):
		eaid = ""
	var etile: Dictionary = state["map"]["tiles"][target_key]
	var efac: Dictionary = etile.get("facility", {})
	var has_efac := int(efac.get("owner", -1)) == enemy_idx and FogOfWar.facility_spotted(efac, target_key, vis_tiles)
	if eaid == "" and not has_efac:
		if raw_eaid != "" and det_armies.has(raw_eaid) and is_flying_army(state["armies"][raw_eaid]):
			return {"ok": false, "error": "Ballistic Silos cannot target Aircraft at [%s]." % target_key}
		return {"ok": false, "error": "No spotted hostile ground target at %s (send Recon/Spotter to reveal target)." % target_key}
	if is_tile_smoked(state["map"]["tiles"][from_key]) or is_tile_smoked(etile):
		return {"ok": false, "error": "Smoke Screen blocks ballistic targeting at [%s]." % target_key}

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


func _explored_or_visible(player_idx: int, key: String) -> bool:
	return state.players[player_idx].explored.has(key) or FogOfWar.compute_visibility(state, player_idx).visible.has(key)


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
	if ctype not in ["unit", "hero", "facility"]:
		return {"ok": false, "error": "Only units, heroes and facilities can be deployed."}

	var cost: Dictionary = card.get("cost", {})
	if not can_afford(p["resources"], cost):
		return {"ok": false, "error": "Insufficient resources for %s." % str(card["name"])}

	var tile: Dictionary = state["map"]["tiles"][target_key]
	var pos := HexMath.parse_key(target_key)
	var supplied := compute_supplied_hexes(player_idx)

	# Check reach before occupancy. A rejected order must not identify a
	# hidden army, structure or enclave to the player.
	if ctype == "facility":
		var fkind := str(card.get("facility_kind", ""))
		if is_fob_kind(fkind):
			if not is_valid_fob_hex_in_state(state, player_idx, target_key):
				return {"ok": false, "error": "FOBs can only be placed on an open hex 1 hex away from an advanced friendly unit (2+ hexes from HQ)."}
		else:
			if not supplied.has(target_key) and not spore_relay_targets(state, player_idx, card, supplied).has(target_key):
				return {"ok": false, "error": "Facilities must be built within friendly Supply Range."}
			if fkind == "collector" and (tile.resource.is_empty() or not _explored_or_visible(player_idx, target_key)):
				return {"ok": false, "error": "Collectors need a scouted resource node within supply range."}
		if not tile.facility.is_empty() or not tile.enclave.is_empty() or _find_army_at(target_key, 1 - player_idx) != "":
			return {"ok": false, "error": "Construction blocked. Choose another open hex."}

		_spend_resources(p, cost)
		p["hand"].remove_at(card_idx)

		var fac := _instantiate_entity(card, player_idx)
		fac["disabled_rounds"] = 0
		tile["facility"] = fac
		_on_construction(fac, player_idx)
		if tile["is_grove"]:
			tile["owner"] = player_idx
		_refresh_explored(player_idx)
		_emit_event("construct", player_idx, "", target_key, str(card["id"]), "%s builds [%s] at [%s]" % [p["name"], card["name"], target_key],
			"%s constructs [%s] at %s." % [p["name"], card["name"], target_key])
		return {"ok": true}

	var plan := deployment_plan(state, player_idx, supplied)
	var drops := orbital_drop_targets(state, player_idx, card)
	var modes := troop_deployment_modes(state, player_idx, card, plan, drops)
	var deploy_mode := str(modes.get(target_key, ""))
	var existing_aid := _find_army_at(target_key, player_idx)
	if deploy_mode == "":
		if existing_aid != "":
			return {"ok": false, "error": "Cannot join this army. Check its hero, troop and cargo slots."}
		return {"ok": false, "error": "Deployment blocked. Choose an open base, transport or highlighted landing zone."}

	_spend_resources(p, cost)
	p["hand"].remove_at(card_idx)
	p["stats"]["units_deployed"] = int(p["stats"]["units_deployed"]) + 1

	var ent := _instantiate_entity(card, player_idx)
	if deploy_mode == "new" or deploy_mode in FORWARD_MODES:
		if deploy_mode in LIMITED_LANDINGS:
			p[deploy_mode + "_round"] = state.round
		var aid := "army_%d" % _alloc_uid()
		var infiltrated := deploy_mode == "infiltrate"
		state["armies"][aid] = {
			"id": aid,
			"owner": player_idx,
			"x": pos.x,
			"y": pos.y,
			"units": [] if ctype == "hero" else [ent],
			"hero": ent if ctype == "hero" else {},
			"cargo": [],
			"stealthed": not infiltrated and int(ent.get("stealth", 0)) > 0,
			"moved_this_round": infiltrated,
			"utility_used": infiltrated,
			"unloaded_this_round": false,
			"committed_to": "",
		}
	elif deploy_mode == "attach_hero":
		var army_h: Dictionary = state["armies"][existing_aid]
		army_h["hero"] = ent
		if int(ent.get("stealth", 0)) <= 0:
			army_h["stealthed"] = false
	elif deploy_mode == "pair_with_hero":
		var army_p: Dictionary = state["armies"][existing_aid]
		army_p["units"] = [ent]
		if int(ent.get("stealth", 0)) <= 0:
			army_p["stealthed"] = false
	elif deploy_mode == "embark":
		var carrier_d: Dictionary = state["armies"][existing_aid]
		if not carrier_d.has("cargo"):
			carrier_d["cargo"] = []
		carrier_d["cargo"].append(ent)
		_refresh_explored(player_idx)
		_emit_event("embark", player_idx, "", target_key, str(card.get("id", "")), "%s loads [%s] into [%s] at [%s]" % [p["name"], card["name"], _army_lead_name(carrier_d), target_key],
			"%s loads [%s] into [%s] at %s (%d/%d cargo)." % [p["name"], card["name"], _army_lead_name(carrier_d), target_key, carrier_d["cargo"].size(), get_transport_capacity(carrier_d)])
		return {"ok": true}

	if tile["is_grove"]:
		tile["owner"] = player_idx
	_refresh_explored(player_idx)
	_emit_event("deploy", player_idx, "", target_key, str(card.get("id", card.get("card_id", ""))), "%s deploys [%s] at [%s]" % [p["name"], card["name"], target_key],
		"%s deploys [%s] to %s." % [p["name"], card["name"], target_key])
	return {"ok": true}


static func can_attach_tech(st: Dictionary, player_idx: int) -> bool:
	return (not st["players"][player_idx].get("attached_this_round", false)
		or _has_active_facility(st, player_idx, "lab")
		or _state_player_has_ability(st, player_idx, "scientist"))


static func tech_recipient(army: Dictionary) -> Dictionary:
	return army.units[0] if not army.units.is_empty() else army.hero


static func tech_spy_inactive(recipient: Dictionary, card: Dictionary) -> bool:
	var bonuses: Dictionary = card.get("bonuses", {})
	return (bonuses.get("abilities", []).has("spy")
		and int(recipient.get("stealth", 0)) + int(bonuses.get("stealth", 0)) < 1)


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

	if not can_attach_tech(state, player_idx):
		return {"ok": false, "error": "A second Tech this round requires a Lab or Scientist."}
	var cost: Dictionary = card.get("cost", {})
	if not can_afford(p["resources"], cost):
		return {"ok": false, "error": "Insufficient resources for Tech upgrade."}

	var army: Dictionary = state["armies"][army_id]
	var target_unit := tech_recipient(army)
	if target_unit.is_empty():
		return {"ok": false, "error": "No valid unit in army."}

	_spend_resources(p, cost)
	p["attached_this_round"] = true
	if int(cost.get("resin", 0)) > 0 and not p.get("resin_rebated", false) and _player_has_ability(player_idx, "resin_rebate"):
		p.resources.resin += 1
		p.resin_rebated = true
		_log("Mother Frond · +1 Resin for the first Tech paid with Resin.", player_idx)
	var spent_tech: Dictionary = p["hand"][card_idx]
	p["hand"].remove_at(card_idx)
	p["discard"].append(spent_tech)

	var bonuses: Dictionary = card.get("bonuses", {})
	target_unit["attack"] = clampi(int(target_unit.get("attack", 1)) + int(bonuses.get("attack", 0)), 1, 6)
	target_unit["defense"] = clampi(int(target_unit.get("defense", 1)) + int(bonuses.get("defense", 0)), 1, 6)
	var hp_add := int(bonuses.get("hp", 0))
	target_unit["max_hp"] = int(target_unit.get("max_hp", 2)) + hp_add
	target_unit["hp"] = int(target_unit.get("hp", 2)) + hp_add
	target_unit["stealth"] = int(target_unit.get("stealth", 0)) + int(bonuses.get("stealth", 0))
	target_unit["recon"] = int(target_unit.get("recon", 1)) + int(bonuses.get("recon", 0))
	var cap_add := int(bonuses.get("transport_capacity", 0))
	var granted_mobile := false
	for ab in bonuses.get("abilities", []):
		if not target_unit["abilities"].has(ab):
			target_unit["abilities"].append(ab)
		if ab in CombatResolver.SINGLE_USE_SHIELDS:
			target_unit.erase(ab + "_spent")
		if str(ab) == "mobile_spawn":
			granted_mobile = true
	if cap_add <= 0 and granted_mobile:
		cap_add = 1
	if cap_add > 0:
		target_unit["transport_capacity"] = int(target_unit.get("transport_capacity", 0)) + cap_add
	var tech_list: Array = target_unit.get("attached_tech", [])
	tech_list.append(card["name"])
	target_unit["attached_tech"] = tech_list
	# The net is a single paid order, with the usual adjacency, hero and
	# once-per-round checks. Concealment commits this round's attack.
	if bonuses.get("abilities", []).has("camouflage") and can_army_enter_stealth(state, player_idx, army):
		army["stealthed"] = true
		army["cloaked_this_round"] = true

	var ak := HexMath.key(Vector2i(int(army["x"]), int(army["y"])))
	_emit_event("deploy", player_idx, "", ak, str(card["id"]), "%s attaches [%s] at [%s]" % [p["name"], card["name"], ak],
		"%s attaches [%s] to %s!" % [p["name"], card["name"], target_unit["name"]])
	return {"ok": true}


func _handle_move_army(player_idx: int, action: Dictionary) -> Dictionary:
	var p: Dictionary = state["players"][player_idx]
	var army_id := str(action.get("army_id", ""))
	var target_key := str(action.get("target_key", ""))
	if not state["armies"].has(army_id):
		return {"ok": false, "error": "Unit not found."}
	var army: Dictionary = state["armies"][army_id]
	if int(army["owner"]) != player_idx:
		return {"ok": false, "error": "Not your unit."}
	if not state["map"]["tiles"].has(target_key):
		return {"ok": false, "error": "Target hex out of bounds."}

	var enemy_idx := 1 - player_idx
	var tile: Dictionary = state["map"]["tiles"][target_key]

	if str(army.get("committed_to", "")) != "":
		return {"ok": false, "error": "Unit is already committed to attacking [%s]." % str(army["committed_to"])}
	if bool(army.get("unloaded_this_round", false)):
		return {"ok": false, "error": "Freshly unloaded troops can attack later this round. They cannot march further."}
	if bool(army.get("moved_this_round", false)):
		return {"ok": false, "error": "This unit already moved this round."}

	# A rejected destination must not disclose an unseen occupant.
	var reachable := get_valid_move_hexes(player_idx, army_id)
	if not reachable.has(target_key):
		return {"ok": false, "error": "Target hex is out of movement range, blocked, or occupied."}

	var from_key := HexMath.key(Vector2i(int(army["x"]), int(army["y"])))
	var lead_id := _army_lead_card_id(army)
	var lead_name := _army_lead_name(army)
	var friendly_aid := _find_army_at(target_key, player_idx)
	# A stealth unit can become visible when it merges or emerges from cover.
	# Record detection before changing its position or removing the old army.
	var origin_seen: bool = not army.get("stealthed", false) or FogOfWar.compute_visibility(state, enemy_idx)["detected_armies"].has(army_id)

	# 1. Embark into friendly APC / Transport Chopper OR attach Hero!
	if friendly_aid != "" and friendly_aid != army_id:
		var dest: Dictionary = state["armies"][friendly_aid]
		var mover_is_solo_hero: bool = army.get("units", []).is_empty() and not army.get("hero", {}).is_empty()
		var dest_is_solo_hero: bool = dest.get("units", []).is_empty() and not dest.get("hero", {}).is_empty()
		var joins_hero: bool = dest_is_solo_hero and army.get("hero", {}).is_empty() and army.get("units", []).size() == 1
		var joins_unit: bool = mover_is_solo_hero and dest.get("hero", {}).is_empty()
		if joins_unit or joins_hero:
			for flag in ARMY_ORDER_FLAGS:
				if army.get(flag, false):
					dest[flag] = true
		if joins_unit:
			dest["hero"] = army["hero"]
			if not bool(army["stealthed"]):
				dest["stealthed"] = false
			state["armies"].erase(army_id)
			_emit_event("move", player_idx, from_key, target_key, lead_id, "%s attaches [%s] to [%s] at [%s]" % [p["name"], lead_name, _army_lead_name(dest), target_key],
				"%s attaches Hero [%s] to [%s] at %s." % [p["name"], lead_name, _army_lead_name(dest), target_key], origin_seen)
			_refresh_explored(player_idx)
			return {"ok": true}
		elif joins_hero:
			dest["units"] = army["units"].duplicate(true)
			if not army.get("cargo", []).is_empty():
				dest["cargo"] = army["cargo"].duplicate(true)
			dest["moved_this_round"] = true
			if not bool(army["stealthed"]):
				dest["stealthed"] = false
			state["armies"].erase(army_id)
			_emit_event("move", player_idx, from_key, target_key, lead_id, "%s pairs [%s] with Hero at [%s]" % [p["name"], lead_name, target_key],
				"%s pairs [%s] with Hero at %s." % [p["name"], lead_name, target_key], origin_seen)
			_refresh_explored(player_idx)
			return {"ok": true}
		elif can_army_embark_into(army, dest):
			if not dest.has("cargo"):
				dest["cargo"] = []
			var boarding: Array = army["units"].duplicate()
			if not army.get("hero", {}).is_empty():
				boarding.append(army["hero"])
			for entity in boarding:
				for flag in ARMY_ORDER_FLAGS:
					if army.get(flag, false):
						entity[flag] = state["round"]
				dest["cargo"].append(entity)
			state["armies"].erase(army_id)
			_emit_event("embark", player_idx, from_key, target_key, lead_id, "%s embarks [%s] into [%s] at [%s]" % [p["name"], lead_name, _army_lead_name(dest), target_key],
				"%s embarks [%s] into [%s] at %s (%d/%d cargo)." % [p["name"], lead_name, _army_lead_name(dest), target_key, dest["cargo"].size(), get_transport_capacity(dest)], origin_seen)
			_refresh_explored(player_idx)
			return {"ok": true}
		else:
			return {"ok": false, "error": "Hex [%s] is occupied — only troops can board a friendly APC/Carrier with free cargo space." % target_key}

	# 2. Moving onto an open tile preserves the attack later this round.
	army["moved_this_round"] = true
	var tpos := HexMath.parse_key(target_key)
	army["x"] = tpos.x
	army["y"] = tpos.y
	if tile["is_grove"]:
		tile["owner"] = player_idx
		_emit_event("move", player_idx, from_key, target_key, lead_id, "%s secures GROVE at [%s]!" % [p["name"], target_key],
			"%s secures Resin Grove at %s!" % [p["name"], target_key], origin_seen)
	else:
		_emit_event("move", player_idx, from_key, target_key, lead_id, "%s moves [%s] to [%s]" % [p["name"], lead_name, target_key],
			"%s moves [%s] to %s." % [p["name"], lead_name, target_key], origin_seen)

	_refresh_explored(player_idx)
	return {"ok": true}


func _handle_stage_attack(player_idx: int, action: Dictionary) -> Dictionary:
	var p: Dictionary = state["players"][player_idx]
	var army_id := str(action.get("army_id", ""))
	var target_key := str(action.get("target_key", ""))
	if not state["armies"].has(army_id):
		return {"ok": false, "error": "Unit not found."}
	var army: Dictionary = state["armies"][army_id]
	if int(army["owner"]) != player_idx:
		return {"ok": false, "error": "Not your unit."}
	if str(army.get("committed_to", "")) != "":
		return {"ok": false, "error": "Unit is already committed to attacking [%s]." % str(army["committed_to"])}
	if bool(army.get("smoked_this_round", false)):
		return {"ok": false, "error": "Battery already fired a Smoke Shell this round."}
	if bool(army.get("cloaked_this_round", false)):
		return {"ok": false, "error": "Unit just entered Stealth this round — Ambush unlocks next round!"}
	if not state["map"]["tiles"].has(target_key):
		return {"ok": false, "error": "Invalid target hex."}

	var atk_targets := get_valid_attack_hexes(player_idx, army_id)
	if not atk_targets.has(target_key):
		var rng_max := get_army_attack_range(army)
		var dist_chk := HexMath.distance(Vector2i(int(army["x"]), int(army["y"])), HexMath.parse_key(target_key))
		if dist_chk > 0 and dist_chk <= rng_max:
			var vis_chk := FogOfWar.compute_visibility(state, player_idx)
			var abk_chk := build_visible_armies_by_key(state["armies"], player_idx, vis_chk["detected_armies"])
			var tgt_ea_id := _find_army_at(target_key, 1 - player_idx)
			var tgt_ea: Dictionary = state["armies"][tgt_ea_id] if (tgt_ea_id != "" and vis_chk["detected_armies"].has(tgt_ea_id)) else {}
			var los_chk := check_attack_los(state["map"]["tiles"], abk_chk, army, target_key, tgt_ea)
			if not bool(los_chk["ok"]):
				return {"ok": false, "error": str(los_chk["reason"])}
		if rng_max <= 1:
			return {"ok": false, "error": "Must move to an ADJACENT hex before attacking [%s]!" % target_key}
		return {"ok": false, "error": "Target [%s] is out of weapon range (max %d hexes)." % [target_key, rng_max]}

	var enemy_idx := 1 - player_idx
	var tile: Dictionary = state["map"]["tiles"][target_key]
	var has_enemy_army: bool = _find_army_at(target_key, enemy_idx) != ""
	var has_enemy_fac: bool = not tile.get("facility", {}).is_empty() and int(tile["facility"].get("owner", -1)) == enemy_idx
	var has_enclave: bool = not tile.get("enclave", {}).is_empty()
	var def_idx := -1 if (has_enclave and not has_enemy_army and not has_enemy_fac) else enemy_idx
	var from_key := HexMath.key(Vector2i(int(army["x"]), int(army["y"])))
	var lead_id := _army_lead_card_id(army)
	var lead_name := _army_lead_name(army)
	army["moved_this_round"] = true
	army["committed_to"] = target_key
	_stage_contested_battle(player_idx, def_idx, army_id, from_key, target_key)
	_emit_event("stage_assault", player_idx, from_key, target_key, lead_id, "%s commits [%s] from [%s] → ASSAULT [%s]!" % [p["name"], lead_name, from_key, target_key],
		"ASSAULT STAGED: %s commits [%s] from [%s] -> [%s] (resolves in Combat Phase)." % [p["name"], lead_name, from_key, target_key])
	return {"ok": true}


func _handle_unload_cargo(player_idx: int, action: Dictionary) -> Dictionary:
	# Cargo can disembark after the carrier has moved.
	var p: Dictionary = state["players"][player_idx]
	var army_id := str(action.get("army_id", ""))
	var cargo_idx := int(action.get("cargo_index", 0))
	var target_key := str(action.get("target_key", ""))
	if not state["armies"].has(army_id):
		return {"ok": false, "error": "Carrier not found."}
	var carrier: Dictionary = state["armies"][army_id]
	if int(carrier["owner"]) != player_idx:
		return {"ok": false, "error": "Not your carrier."}
	var cargo: Array = carrier.get("cargo", [])
	if cargo.is_empty() or cargo_idx < 0 or cargo_idx >= cargo.size():
		return {"ok": false, "error": "No embarked troop in that cargo bay."}
	var valid_hexes := get_valid_unload_hexes(player_idx, army_id)
	if not valid_hexes.has(target_key):
		return {"ok": false, "error": "Unload onto an open adjacent hex (must be free of units/enemies)."}

	var ent: Dictionary = cargo[cargo_idx]
	cargo.remove_at(cargo_idx)
	carrier["cargo"] = cargo

	var is_hero := str(ent.get("card_type", "")) == "hero"
	var tpos := HexMath.parse_key(target_key)
	var from_key := HexMath.key(Vector2i(int(carrier["x"]), int(carrier["y"])))
	var new_aid := "army_%d" % _alloc_uid()
	state["armies"][new_aid] = {
		"id": new_aid,
		"owner": player_idx,
		"x": tpos.x,
		"y": tpos.y,
		"units": [] if is_hero else [ent],
		"hero": ent if is_hero else {},
		"cargo": [],
		"stealthed": int(ent.get("stealth", 0)) > 0,
		"moved_this_round": true,
		"unloaded_this_round": true,
		"committed_to": "",
	}
	for flag in ARMY_ORDER_FLAGS:
		if ent.get(flag, -1) == state["round"]:
			state["armies"][new_aid][flag] = true
		ent.erase(flag)
	var tile: Dictionary = state["map"]["tiles"][target_key]
	if tile["is_grove"]:
		tile["owner"] = player_idx
	_refresh_explored(player_idx)
	_emit_event("unload", player_idx, from_key, target_key, str(ent.get("id", "")), "%s unloads [%s] from [%s] → [%s] (ready to attack!)" % [p["name"], str(ent.get("name", "Troops")), _army_lead_name(carrier), target_key],
		"DISEMBARK: %s unloads [%s] from [%s] onto [%s] (ready to attack!)." % [p["name"], str(ent.get("name", "Troops")), _army_lead_name(carrier), target_key])
	return {"ok": true, "unloaded_army_id": new_aid}


func _stage_contested_battle(attacker_idx: int, defender_idx: int, army_id: String, from_key: String, target_key: String) -> void:
	var idx := _find_contested_battle_idx(target_key, attacker_idx)
	if idx >= 0:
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


func _find_contested_battle_idx(target_key: String, attacker_idx: int) -> int:
	# Both players can independently stage attacks on the same neutral enclave.
	for i in range(state.get("contested_battles", []).size()):
		var battle: Dictionary = state.contested_battles[i]
		if battle.target_key == target_key and battle.attacker_idx == attacker_idx:
			return i
	return -1


func _battle_attacker_has_hero(bat: Dictionary) -> bool:
	for raw_aid in bat.get("attacker_army_ids", []):
		var aid := str(raw_aid)
		if state["armies"].has(aid) and not state["armies"][aid].get("hero", {}).is_empty():
			return true
	return false


static func can_army_enter_stealth(st: Dictionary, player_idx: int, army: Dictionary) -> bool:
	return _stealth_entry_error(st, player_idx, army).is_empty()


static func _stealth_entry_error(st: Dictionary, player_idx: int, army: Dictionary) -> String:
	if int(army.get("owner", -1)) != player_idx:
		return "Not your army."
	if bool(army.get("stealthed", false)):
		return "Army is already in Stealth."
	if bool(army.get("cloaked_this_round", false)):
		return "This army can only enter Stealth once per round."
	if str(army.get("committed_to", "")) != "":
		return "Cannot enter Stealth after committing an attack!"
	if st.get("order_phase") == "attacks":
		return "Stealth requires Operations."
	if army.get("units", []).is_empty() and army.get("hero", {}).is_empty():
		return "No troops to conceal."
	for u in army.get("units", []):
		if int(u.get("stealth", 0)) <= 0:
			return "%s cannot enter Stealth (Stealth 0)." % u.get("name", "Unit")
	if not army.get("hero", {}).is_empty() and int(army["hero"].get("stealth", 0)) <= 0:
		return "Hero %s cannot enter Stealth." % army["hero"].get("name", "")
	var apos := Vector2i(int(army["x"]), int(army["y"]))
	for ea in st.get("armies", {}).values():
		if int(ea["owner"]) == 1 - player_idx and HexMath.distance(apos, Vector2i(int(ea["x"]), int(ea["y"]))) <= 1:
			return "Cannot enter Stealth while adjacent to an enemy unit — disengage first!"
	return ""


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
	var reason := _stealth_entry_error(state, player_idx, army)
	if not reason.is_empty():
		return {"ok": false, "error": reason}
	army["stealthed"] = true
	army["cloaked_this_round"] = true
	return {"ok": true}


static func covert_cost(st: Dictionary, player_idx: int) -> int:
	if not st.players[player_idx].get("free_covert_used", false) and _state_player_has_ability(st, player_idx, "shadow_ledger"):
		return 0
	return 1


func _handle_covert_op(player_idx: int, action: Dictionary) -> Dictionary:
	var p: Dictionary = state["players"][player_idx]
	var army_id := str(action.get("army_id", ""))
	var op := str(action.get("op", ""))
	var target_key := str(action.get("target_key", ""))
	var price := covert_cost(state, player_idx)
	if int(p["resources"]["juice"]) < price:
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
	var vis_cov := FogOfWar.compute_visibility(state, player_idx)
	var vis_tiles_cov: Dictionary = vis_cov["visible"]
	var det_cov: Dictionary = vis_cov["detected_armies"]

	if op in ["spy", "sabotage"]:
		var facility: Dictionary = tile.facility
		var hq: bool = facility.get("card_type") == "hq"
		var known_hq: bool = hq and p.explored.has(target_key)
		if facility.get("owner") != enemy_idx or (not known_hq and not FogOfWar.facility_spotted(facility, target_key, vis_tiles_cov)):
			return {"ok": false, "error": "Select a spotted enemy facility."}
		if op == "sabotage" and hq:
			return {"ok": false, "error": "Cannot sabotage a fortified HQ directly."}
	elif op == "assassinate":
		var eaid_chk := _find_army_at(target_key, enemy_idx)
		if eaid_chk == "" or not det_cov.has(eaid_chk) or state["armies"][eaid_chk].get("hero", {}).is_empty():
			return {"ok": false, "error": "Assassinate requires a spotted enemy army led by a Hero."}
	else:
		return {"ok": false, "error": "Unknown covert op: " + op}

	if army.get("utility_used", false):
		return {"ok": false, "error": "This army already used a covert or defoliant order this round."}
	army["utility_used"] = true
	if price == 0:
		p["free_covert_used"] = true
	else:
		p["resources"]["juice"] = int(p["resources"]["juice"]) - price

	var off_roll := CombatResolver.roll_tactical_dice(clampi(stealth_power + 1, 2, 10), rng)
	var def_stat := 3
	if not tile.get("facility", {}).is_empty():
		def_stat = int(tile["facility"].get("recon", 3))
		if FogOfWar.facility_radar_active(tile["facility"], str(state["weather"])):
			def_stat += 2
	var def_roll := CombatResolver.roll_tactical_dice(clampi(def_stat, 2, 10), rng)
	var succeeded := int(off_roll["hits"]) >= int(def_roll["hits"])
	var from_key := HexMath.key(apos)

	if op == "spy":
		if succeeded:
			p["spy_intel_rounds"] = 3
			p["stats"]["covert_ops_succeeded"] = int(p["stats"]["covert_ops_succeeded"]) + 1
			_emit_event("covert", player_idx, from_key, target_key, _army_lead_card_id(army), "%s SPY wiretap succeeds on [%s]!" % [p["name"], target_key],
				"COVERT SPY SUCCESS (%d vs %d): %s taps enemy comms for 3 rounds!" % [int(off_roll["hits"]), int(def_roll["hits"]), p["name"]])
		else:
			army["stealthed"] = false
			_emit_event("covert", player_idx, from_key, target_key, _army_lead_card_id(army), "%s SPY blown at [%s]!" % [p["name"], from_key],
				"COVERT SPY BLOWN (%d vs %d): Operative exposed at %s!" % [int(off_roll["hits"]), int(def_roll["hits"]), from_key])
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
					CombatResolver._bail_out_destroyed_cargo(state, state["armies"][eaid], {"phase_log": []})
					state["armies"].erase(eaid)
				else:
					CombatResolver._bail_out_excess_cargo(state, state["armies"][eaid], {"phase_log": []})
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
	if not state["map"]["tiles"].has(target_key):
		return {"ok": false, "error": "Invalid hex."}
	var tile: Dictionary = state["map"]["tiles"][target_key]
	var tpos := HexMath.parse_key(target_key)
	var adjacent := false
	for a in state["armies"].values():
		if int(a["owner"]) == player_idx and HexMath.distance(Vector2i(int(a["x"]), int(a["y"])), tpos) <= 1:
			adjacent = true
			break
	if not adjacent:
		return {"ok": false, "error": "Move a friendly army adjacent to bribe this enclave."}
	if tile.get("enclave", {}).is_empty():
		return {"ok": false, "error": "No neutral enclave at this hex."}

	var cost := effective_bribe_cost(state, player_idx, tile["enclave"]["bribe_cost"])
	if not can_afford(p["resources"], cost):
		return {"ok": false, "error": "Insufficient resources to bribe enclave."}

	_spend_resources(p, cost)
	if p.stats.enclaves_bribed == 0 and _player_has_ability(player_idx, "signing_bonus"):
		var paid := 0
		for value in cost.values():
			paid += int(value)
		if paid >= 2:
			p.resources.manpower += 1
			_log("Signing bonus · +1 Manpower for the first enclave contract.", player_idx)
	p["stats"]["enclaves_bribed"] = int(p["stats"]["enclaves_bribed"]) + 1

	var unit_tpl: Dictionary = tile["enclave"]["unit"].duplicate(true)
	if str(unit_tpl.get("id", "")) == "":
		unit_tpl["id"] = str(unit_tpl.get("card_id", ""))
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
		"cargo": [],
		"stealthed": int(unit_tpl.get("stealth", 0)) > 0,
		"moved_this_round": false,
		"unloaded_this_round": false,
		"committed_to": "",
	}
	_refresh_explored(player_idx)
	_emit_event("bribe", player_idx, "", target_key, str(unit_tpl.get("id", "")), "%s bribes [%s] at [%s]!" % [p["name"], ename, target_key],
		"%s bribes [%s] at %s — they join the coalition!" % [p["name"], ename, target_key])
	return {"ok": true}


func _handle_defoliate_hex(player_idx: int, action: Dictionary) -> Dictionary:
	var p: Dictionary = state["players"][player_idx]
	var army_id := str(action.get("army_id", ""))
	var target_key := str(action.get("target_key", ""))
	if int(p["resources"]["juice"]) < 1:
		return {"ok": false, "error": "Need 1 Juice to launch Defoliant Strike."}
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

	if army.get("utility_used", false):
		return {"ok": false, "error": "This army already used a covert or defoliant order this round."}
	army["utility_used"] = true
	p["resources"]["juice"] = int(p["resources"]["juice"]) - 1
	state["map"]["tiles"][target_key]["terrain"] = "clearing"
	var eaid := _find_army_at(target_key, 1 - player_idx)
	if eaid != "":
		state["armies"][eaid]["stealthed"] = false
	_refresh_explored(0)
	_refresh_explored(1)
	_emit_event("defoliate", player_idx, HexMath.key(apos), target_key, _army_lead_card_id(army), "%s DEFOLIATES [%s]!" % [p["name"], target_key],
		"DEFOLIANT STRIKE: %s burns %s to Scorched Clearing (all stealth exposed)!" % [p["name"], target_key])
	return {"ok": true}


func _handle_smoke_hex(player_idx: int, action: Dictionary) -> Dictionary:
	var p: Dictionary = state["players"][player_idx]
	var target_key := str(action.get("target_key", ""))
	if not state["map"]["tiles"].has(target_key):
		return {"ok": false, "error": "Invalid smoke target hex."}
	var tile: Dictionary = state["map"]["tiles"][target_key]
	# Mode A: Dual-use Smoke Cover card played during Operations
	if action.has("card_index") and int(action.get("card_index", -1)) >= 0:
		var cidx := int(action.get("card_index", -1))
		if cidx < 0 or cidx >= p["hand"].size():
			return {"ok": false, "error": "Invalid card index."}
		var card: Dictionary = p["hand"][cidx]
		if not is_smoke_cover_card(card):
			return {"ok": false, "error": "[%s] cannot deploy an on-map Smoke Screen." % str(card.get("name", "Card"))}
		var cost: Dictionary = card.get("cost", {})
		if not can_afford(p["resources"], cost):
			return {"ok": false, "error": "Insufficient resources for %s." % str(card["name"])}
		if not _explored_or_visible(player_idx, target_key):
			return {"ok": false, "error": "Target hex must be explored or visible to drop Smoke Cover."}
		if is_tile_smoked(tile):
			return {"ok": false, "error": "Hex [%s] is already covered by a Smoke Screen." % target_key}
		_spend_resources(p, cost)
		p["hand"].remove_at(cidx)
		p["discard"].append(card)
		tile["smoke"] = {"owner": player_idx, "expires_round": state["round"]}
		_emit_event("smoke", player_idx, str(p["hq_key"]), target_key, str(card.get("id", "")), "%s DROPS SMOKE SCREEN on [%s]!" % [p["name"], target_key],
			"SMOKE COVER [%s]: %s blankets [%s] in Smoke (blocks Range 2+ fire)." % [card["name"], p["name"], target_key])
		return {"ok": true}

	# Mode B: Artillery / Mortar Smoke Shell (no Juice, mutually exclusive with firing HE this round)
	var army_id := str(action.get("army_id", ""))
	if not state["armies"].has(army_id) or int(state["armies"][army_id]["owner"]) != player_idx:
		return {"ok": false, "error": "Invalid artillery unit."}
	var army: Dictionary = state["armies"][army_id]
	if not army_can_smoke(army):
		return {"ok": false, "error": "Only Mortar & Artillery batteries (Range 4+) can fire Smoke Shells."}
	if str(army.get("committed_to", "")) != "" or bool(army.get("smoked_this_round", false)):
		return {"ok": false, "error": "Battery has already fired or laid Smoke this round."}
	var apos := Vector2i(int(army["x"]), int(army["y"]))
	var tpos := HexMath.parse_key(target_key)
	var dist := HexMath.distance(apos, tpos)
	var rng_max := get_army_attack_range(army)
	if dist <= 0 or dist > rng_max:
		return {"ok": false, "error": "Smoke target must be within artillery range (1-%d hexes)." % rng_max}
	if is_tile_smoked(tile):
		return {"ok": false, "error": "Hex [%s] is already covered by a Smoke Screen." % target_key}

	army["smoked_this_round"] = true
	tile["smoke"] = {"owner": player_idx, "expires_round": state["round"]}
	_emit_event("smoke", player_idx, HexMath.key(apos), target_key, _army_lead_card_id(army), "%s FIRES SMOKE SHELL → [%s]!" % [p["name"], target_key],
		"SMOKE SHELL: %s's [%s] blankets [%s] in Smoke (blocks Range 2+ fire)." % [p["name"], _army_lead_name(army), target_key])
	return {"ok": true}


## Deck order matches draw_cards, which takes the last entry first.
static func next_card_index(deck: Array, kinds: Array) -> int:
	for i in range(deck.size() - 1, -1, -1):
		if deck[i].get("card_type", "") in kinds:
			return i
	return -1


func _on_construction(fac: Dictionary, player_idx: int) -> void:
	var p: Dictionary = state.players[player_idx]
	var traits: Array = fac.get("abilities", [])
	if traits.has("pulse_scan"):
		fac.scan_round = state.round
	if traits.has("free_doctrine") and not p.get("doctrine_claimed", false):
		p.doctrine_claimed = true
		p.free_development = true
	var source := traits.has("tech_source") and next_card_index(p.hand, ["tech"]) == -1
	if (traits.has("tech_cache") or source) and p.hand.size() < effective_hand_limit(state, player_idx):
		var index := next_card_index(p.deck, ["tech"])
		if index >= 0:
			var gear: Dictionary = p.deck.pop_at(index)
			p.hand.append(gear)
			_log("%s draws [%s] into hand." % [fac.name, gear.name], player_idx)


static func development_cost(player: Dictionary) -> int:
	return 0 if player.get("free_development", false) else 1


func _handle_develop_tactic(player_idx: int) -> Dictionary:
	var p: Dictionary = state["players"][player_idx]
	var price := development_cost(p)
	if int(p["resources"]["resin"]) < price:
		return {"ok": false, "error": "Need 1 Resin to develop a Tactic/Event."}
	if p.get("developed_this_round", false):
		return {"ok": false, "error": "Already developed a tactic this round."}
	if not has_tactic_doctrine(state, player_idx):
		return {"ok": false, "error": "Requires a War College, Bastion HQ, or Tactician Hero."}
	if p["hand"].size() >= effective_hand_limit(state, player_idx):
		return {"ok": false, "error": "Hand is full."}

	var found_idx := next_card_index(p.deck, ["tactic", "event"])
	if found_idx == -1:
		return {"ok": false, "error": "No Tactics or Events remaining in deck."}

	p["resources"]["resin"] = int(p["resources"]["resin"]) - price
	p.erase("free_development")
	p["developed_this_round"] = true
	var card: Dictionary = p["deck"][found_idx]
	p["deck"].remove_at(found_idx)
	p["hand"].append(card)
	_log("%s develops [%s] via Command Doctrine." % [p["name"], card["name"]], player_idx)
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
	var picker := int(state["battle_picker"])
	var choices := FogOfWar.involved_battles(state, picker)
	if choices.is_empty():
		# Private enclave battles can only be ordered by the involved player.
		picker = 1 - picker
		state["battle_picker"] = picker
		choices = FogOfWar.involved_battles(state, picker)
	if choices.size() <= 1:
		# A picker with no known battles cannot select a private enclave.
		var next: int = 0 if choices.is_empty() else state["contested_battles"].find(choices[0])
		_begin_contested_battle(next)
		return
	state["phase"] = "combat_order"
	state["active_player"] = picker
	state["combat"] = {}
	_log("COMBAT PHASE: %s holds Initiative to choose battle order." % state["players"][picker]["name"])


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
		var has_enemy_def: bool = (_find_army_at(tk, enemy_idx) != "") or (not tile.get("facility", {}).is_empty() and int(tile["facility"].get("owner", -1)) == enemy_idx)
		var has_enc_def: bool = not tile.get("enclave", {}).is_empty()
		if has_enemy_def:
			# Refresh defender_idx in case an enclave on this hex was bribed by enemy_idx before Combat Phase!
			bat["defender_idx"] = enemy_idx
		elif has_enc_def:
			bat["defender_idx"] = -1
		var has_def: bool = has_enemy_def or has_enc_def
		if not has_def:
			# Defender fled, died, or was bribed by attacker before combat -> advance lead adjacent melee attacker if tile is open!
			var tpos := HexMath.parse_key(tk)
			var advanced := false
			if _find_army_at(tk, att_idx) == "" and _find_army_at(tk, enemy_idx) == "":
				for raw_a in valid_aids:
					var aid_c := str(raw_a)
					var ar_c: Dictionary = state["armies"][aid_c]
					if HexMath.distance(Vector2i(int(ar_c["x"]), int(ar_c["y"])), tpos) == 1:
						ar_c["x"] = tpos.x
						ar_c["y"] = tpos.y
						advanced = true
						break
			for raw_a2 in valid_aids:
				state["armies"][str(raw_a2)]["committed_to"] = ""
			if advanced and bool(tile["is_grove"]):
				tile["owner"] = att_idx
			_log("UNCONTESTED SECTOR: %s claims abandoned [%s]!" % [state["players"][att_idx]["name"], tk], att_idx)
			continue
		kept.append(bat)
	state["contested_battles"] = kept


func _handle_choose_battle(player_idx: int, action: Dictionary) -> Dictionary:
	if player_idx != int(state["active_player"]):
		return {"ok": false, "error": "Only the player with initiative can choose a battle."}
	var target_key := str(action.get("target_key", ""))
	var choices := FogOfWar.involved_battles(state, player_idx)
	for i in range(choices.size()):
		var matches: bool = choices[i]["target_key"] == target_key if target_key != "" else i == int(action.get("battle_index", -1))
		if matches:
			_begin_contested_battle(state["contested_battles"].find(choices[i]))
			return {"ok": true}
	return {"ok": false, "error": "Invalid contested battle selection."}


func _begin_contested_battle(battle_idx: int) -> void:
	var bat: Dictionary = state["contested_battles"][battle_idx]
	state["contested_battles"].remove_at(battle_idx)
	state["battle_picker"] = 1 - int(state["battle_picker"])

	var att_idx := int(bat["attacker_idx"])
	var def_idx := int(bat["defender_idx"])
	var target_key := str(bat["target_key"])
	var combat := CombatResolver.start_combat(state, att_idx, def_idx, bat["attacker_army_ids"], target_key, bat["from_keys"], rng)
	state["combat"] = combat
	_log("COMBAT PHASE: Engagement opens at [%s] (%s)!" % [target_key, str(combat["terrain"]).to_upper()], att_idx if def_idx < 0 else -1)

	# Open Window 1: PRE-COMBAT DECLARATION & LIFO STACK (Defender's Prerogative first!)
	_open_priority_window_or_advance()


func _open_priority_window_or_advance() -> void:
	var combat: Dictionary = state["combat"]
	var def_can: bool = not bool(combat["is_neutral"]) and CombatResolver.side_can_respond(state, combat, "defender")
	var att_can: bool = CombatResolver.side_can_respond(state, combat, "attacker")

	# In Tutorial mode, always pause in Pre-Combat for the human player so they can inspect enemy cards & roll dice!
	if bool(state.get("tutorial_mode", false)) and str(combat.get("stage", "")) == "pre_combat":
		if int(combat.get("attacker_idx", -1)) == 0 and not bool(combat.get("attacker_passed", false)):
			att_can = true
		elif int(combat.get("defender_idx", -1)) == 0 and not bool(combat.get("defender_passed", false)):
			def_can = true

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
	# Pop & resolve top-most item on LIFO Stack; auto-fizzle countered items, re-open priority if live items remain!
	while not combat.get("stack", []).is_empty():
		CombatResolver.resolve_top_of_stack(state, combat, rng)
		while not combat.get("stack", []).is_empty() and bool(combat["stack"][combat["stack"].size() - 1].get("countered", false)):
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
	var att_idx := int(combat["attacker_idx"])
	for line in combat["phase_log"]:
		_log("  > " + str(line), att_idx if combat["is_neutral"] else -1)
	if combat.has("private_reports"):
		for i in range(2):
			for line in combat["private_reports"][i]:
				_log("  > " + str(line), i)

	if bool(combat["attacker_won"]):
		state["players"][att_idx]["stats"]["combats_won"] = int(state["players"][att_idx]["stats"]["combats_won"]) + 1

	_refresh_explored(0)
	_refresh_explored(1)

	if _check_victory_conditions():
		return

	state["phase"] = "combat_resolved"
	state["active_player"] = int(state["battle_picker"])


func _handle_continue_combat() -> Dictionary:
	state["combat"] = {}
	_enter_combat_phase_or_upkeep()
	return {"ok": true}


# ------------------------------------------------------------------------------
# ROUND UPKEEP
# ------------------------------------------------------------------------------

func _advance_round() -> void:
	var coverage := supply_by_player(state)
	var sup0 := coverage[0]
	var sup1 := coverage[1]
	var inc_before := [
		compute_player_income_breakdown(state, 0, sup0, sup1),
		compute_player_income_breakdown(state, 1, sup0, sup1),
	]

	for i in range(2):
		var p: Dictionary = state["players"][i]
		var inc: Dictionary = inc_before[i]
		var tot: Dictionary = inc["total"]
		for rk in ["manpower", "alloy", "juice", "resin"]:
			p["resources"][rk] = int(p["resources"].get(rk, 0)) + int(tot.get(rk, 0))
		var act_c: int = int(inc.get("active_collectors", 0))
		var src_txt := "HQ" if bool(p["hq_alive"]) else "No HQ"
		if act_c > 0:
			src_txt += " + %d Collector%s" % [act_c, "s" if act_c != 1 else ""]
		_log("UPKEEP INCOME: %s receives +%d MP, +%d AL, +%d JU, +%d RS (%s)." % [
			p["name"],
			int(tot.get("manpower", 0)), int(tot.get("alloy", 0)),
			int(tot.get("juice", 0)), int(tot.get("resin", 0)),
			src_txt
		], i)

	var grove_scores := [0, 0]
	for k in state["map"]["tiles"].keys():
		var tile: Dictionary = state["map"]["tiles"][k]
		var sm_up: Dictionary = tile.get("smoke", {})
		if not sm_up.is_empty() and int(sm_up.get("expires_round", 0)) <= int(state["round"]):
			tile["smoke"] = {}
		var fac: Dictionary = tile.get("facility", {})
		if not fac.is_empty():
			fac["fired_this_round"] = false
			if int(fac.get("disabled_rounds", 0)) > 0:
				fac["disabled_rounds"] = int(fac["disabled_rounds"]) - 1
			elif fac.get("abilities", []).has("regen"):
				var supply := sup0 if int(fac["owner"]) == 0 else sup1
				if supply.has(k):
					fac["hp"] = mini(int(fac["max_hp"]), int(fac["hp"]) + 1)

		if bool(tile["is_grove"]):
			var scoring_own := compute_grove_scoring_owner(state, k, sup0, sup1)
			tile["owner"] = scoring_own
			if scoring_own == 0:
				grove_scores[0] += 1
			elif scoring_own == 1:
				grove_scores[1] += 1

	var vp_gains := [maxi(0, grove_scores[0] - grove_scores[1]), maxi(0, grove_scores[1] - grove_scores[0])]
	if vp_gains[0] > 0 or vp_gains[1] > 0:
		for i in range(2):
			if vp_gains[i] > 0:
				state["players"][i]["vp"] = int(state["players"][i]["vp"]) + vp_gains[i]
				_log("EXTRACTION MAJORITY: %s holds %d-%d Groves -> +%d VP (Total: %d/%d VP)." % [
					state["players"][i]["name"], grove_scores[i], grove_scores[1 - i], vp_gains[i],
					int(state["players"][i]["vp"]), int(state["map"]["vp_target"])
				])
	elif grove_scores[0] > 0 and grove_scores[0] == grove_scores[1]:
		_log("EXTRACTION DEADLOCK: Groves tied %d-%d -> 0 VP scored (contest Center or break a flank!)." % [grove_scores[0], grove_scores[1]])

	# Repaired facilities can supply regeneration this round.
	coverage = supply_by_player(state)
	for i in range(2):
		state["players"][i]["market_used_this_round"] = false
		state["players"][i]["free_covert_used"] = false
		state["players"][i]["drew_this_round"] = false
		state["players"][i]["developed_this_round"] = false
		state["players"][i]["attached_this_round"] = false
		var has_spore_nexus: bool = _player_has_ability(i, "spore_nexus")
		var sup := coverage[i]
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

		draw_cards(state, i, ROUND_DRAW_COUNT)

	if int(state.get("weather_rounds", 0)) > 0:
		state["weather_rounds"] = int(state["weather_rounds"]) - 1
		if int(state["weather_rounds"]) <= 0:
			state["weather"] = ""

	if _check_victory_conditions():
		return

	if int(state["round"]) >= int(state["map"]["max_rounds"]):
		var vp0 := int(state["players"][0]["vp"])
		var vp1 := int(state["players"][1]["vp"])
		var w := _resolve_vp_tiebreaker(vp0, vp1)
		_finish_game(w, "Round %d limit reached — %s wins on Victory Points (%d–%d)." % [
			int(state["map"]["max_rounds"]), state["players"][w]["name"], int(state["players"][w]["vp"]), int(state["players"][1 - w]["vp"])
		], "round_limit")
		return

	state["round"] = int(state["round"]) + 1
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
		_finish_game(0, "Mutual HQ destruction — %s claims sector priority." % str(state["players"][0]["name"]), "hq")
		return true
	if not alive0:
		_finish_game(1, "%s destroyed %s's Command HQ!" % [str(state["players"][1]["name"]), str(state["players"][0]["name"])], "hq")
		return true
	if not alive1:
		_finish_game(0, "%s destroyed %s's Command HQ!" % [str(state["players"][0]["name"]), str(state["players"][1]["name"])], "hq")
		return true

	var target := int(state["map"]["vp_target"])
	var vp0 := int(state["players"][0]["vp"])
	var vp1 := int(state["players"][1]["vp"])
	if vp0 >= target or vp1 >= target:
		var w := _resolve_vp_tiebreaker(vp0, vp1)
		_finish_game(w, "%s reached %d Victory Points (%d–%d)." % [
			state["players"][w]["name"], int(state["players"][w]["vp"]), int(state["players"][w]["vp"]), int(state["players"][1 - w]["vp"])
		], "vp")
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


func _finish_game(winner_idx: int, reason: String, win_type: String = "") -> void:
	state["phase"] = "game_over"
	state["order_phase"] = ""
	state["last_passer"] = -1
	state["winner"] = winner_idx
	state["win_type"] = win_type
	state["win_reason"] = reason
	state["active_player"] = -1
	_log("MATCH COMPLETE: %s WINS! (%s)" % [state["players"][winner_idx]["name"], reason])


# ------------------------------------------------------------------------------
# HELPER QUERIES (Public for UI / AI)
# ------------------------------------------------------------------------------

func compute_supplied_hexes(player_idx: int, view: Dictionary = {}) -> Dictionary:
	if view.get("viewer") == player_idx and view.has("supplied_keys"):
		return view.supplied_keys
	return compute_supplied_hexes_for_state(state, player_idx)


static func compute_supplied_hexes_for_state(st: Dictionary, player_idx: int) -> Dictionary:
	if player_idx < 0 or player_idx > 1:
		return {}
	return supply_by_player(st, player_idx)[player_idx]


static func supply_by_player(st: Dictionary, only_player: int = -1) -> Array[Dictionary]:
	var width: int = st.map.width
	var height: int = st.map.height
	var supplied: Array[Dictionary] = [{}, {}]
	var tiles: Dictionary = st.map.tiles
	for k in tiles:
		var fac: Dictionary = tiles[k].get("facility", {})
		if fac.is_empty() or int(fac.get("disabled_rounds", 0)) > 0:
			continue
		var owner := int(fac.get("owner", -1))
		if owner < 0 or owner > 1 or (only_player != -1 and owner != only_player):
			continue
		var sr := int(fac.get("supply_range", 2))
		supplied[owner].merge(HexMath.radius_keys(HexMath.parse_key(k), sr, width, height))

	for army in st.armies.values():
		var owner := int(army.owner)
		if owner < 0 or owner > 1 or (only_player != -1 and owner != only_player):
			continue
		var sr := int(army.hero.get("supply_range", 0))
		for unit in army.units:
			sr = maxi(sr, int(unit.get("supply_range", 0)))
		if sr > 0:
			var pos := Vector2i(army.x, army.y)
			supplied[owner].merge(HexMath.radius_keys(pos, sr, width, height))
	return supplied


static func _state_has_army_at(st: Dictionary, tile_key: String, player_idx: int) -> bool:
	for a in st.get("armies", {}).values():
		if int(a.get("owner", -1)) == player_idx and HexMath.key(Vector2i(int(a["x"]), int(a["y"]))) == tile_key:
			return true
	return false


static func _has_active_facility(st: Dictionary, player_idx: int, kind: String) -> bool:
	for tile in st["map"]["tiles"].values():
		var fac: Dictionary = tile.get("facility", {})
		if int(fac.get("owner", -1)) == player_idx and int(fac.get("disabled_rounds", 0)) <= 0 and fac.get("facility_kind", "") == kind:
			return true
	return false


static func has_tactic_doctrine(st: Dictionary, player_idx: int) -> bool:
	return (
		_has_active_facility(st, player_idx, "college")
		or _state_player_has_ability(st, player_idx, "tactician")
		or _state_player_has_ability(st, player_idx, "tactic_supply")
	)


## A Sensor Web can follow a scout onto spore soil just outside supply.
static func spore_relay_targets(st: Dictionary, player_idx: int, card: Dictionary, supplied: Dictionary) -> Dictionary:
	var targets := {}
	if not card.get("abilities", []).has("spore_relay"):
		return targets
	for a in st.armies.values():
		if a.owner != player_idx:
			continue
		var pos := Vector2i(a.x, a.y)
		var key := HexMath.key(pos)
		var tile: Dictionary = st.map.tiles[key]
		if supplied.has(key) or tile.terrain != "spore" or not tile.facility.is_empty() or not tile.enclave.is_empty():
			continue
		for near in HexMath.neighbors(pos, st.map.width, st.map.height):
			if supplied.has(HexMath.key(near)):
				targets[key] = true
				break
	return targets


## The UI, both AIs and the host share this range and visibility calculation.
## Occupancy and resources are checked separately from orbital reach.
static func orbital_drop_targets(st: Dictionary, player_idx: int, card: Dictionary) -> Dictionary:
	if st.get("weather", "") == "ion_storm":
		return {}
	var infantry: bool = card.get("card_type") == "unit" and card.get("subtype") == "infantry" and int(card.get("tier", 1)) <= 2
	if not card.get("abilities", []).has("drop_pod") and not (infantry and _state_player_has_ability(st, player_idx, "orbital_drop_doctrine")):
		return {}

	var origins := [HexMath.parse_key(st["players"][player_idx]["hq_key"])]
	var tiles: Dictionary = st["map"]["tiles"]
	for k in tiles:
		var fac: Dictionary = tiles[k].get("facility", {})
		if fac.get("facility_kind") == "airbase" and int(fac.get("owner", -1)) == player_idx and int(fac.get("disabled_rounds", 0)) <= 0:
			origins.append(HexMath.parse_key(k))
	var drop_range := 7 if origins.size() > 1 else 5
	var visible: Dictionary = st["visible_keys"] if st.has("visible_keys") else FogOfWar.compute_visibility(st, player_idx)["visible"]
	var targets := {}
	for key in visible:
		var pos := HexMath.parse_key(key)
		for origin in origins:
			if HexMath.distance(origin, pos) <= drop_range:
				targets[key] = true
				break
	return targets


static func _state_player_has_ability(st: Dictionary, pidx: int, ab: String) -> bool:
	for a in st.get("armies", {}).values():
		if int(a.get("owner", -1)) == pidx and _army_has_ability_static(a, ab):
			return true
	for t in st.get("map", {}).get("tiles", {}).values():
		var fac: Dictionary = t.get("facility", {})
		if not fac.is_empty() and int(fac.get("owner", -1)) == pidx and int(fac.get("disabled_rounds", 0)) <= 0:
			if fac.get("abilities", []).has(ab):
				return true
	return false


static func compute_grove_scoring_owner(st: Dictionary, tile_key: String, sup0: Dictionary, sup1: Dictionary) -> int:
	# Returns 0 or 1 ONLY if that player is actively holding the Grove right now (army present without enemy, OR supplied facility with no armies), else -1!
	var tile: Dictionary = st["map"]["tiles"].get(tile_key, {})
	if not bool(tile.get("is_grove", false)):
		return -1
	var a0 := _state_has_army_at(st, tile_key, 0)
	var a1 := _state_has_army_at(st, tile_key, 1)
	if a0 and a1:
		return -1
	if a0:
		return 0
	if a1:
		return 1
	var fac: Dictionary = tile.get("facility", {})
	if not fac.is_empty():
		var fown := int(fac.get("owner", -1))
		if fown == 0 and sup0.has(tile_key):
			return 0
		if fown == 1 and sup1.has(tile_key):
			return 1
	return -1


static func is_grove_contested(st: Dictionary, tile_key: String) -> bool:
	if _state_has_army_at(st, tile_key, 0) and _state_has_army_at(st, tile_key, 1):
		return true
	for bat in st.get("contested_battles", []):
		if str(bat.get("target_key", "")) == tile_key:
			return true
	return false


static func compute_player_income_breakdown(st: Dictionary, pidx: int, sup0: Dictionary = {}, sup1: Dictionary = {}) -> Dictionary:
	var hq_inc := {"manpower": 0, "alloy": 0, "juice": 0, "resin": 0}
	var col_inc := {"manpower": 0, "alloy": 0, "juice": 0, "resin": 0}
	var p: Dictionary = st["players"][pidx]
	if bool(p.get("hq_alive", false)):
		var hq_f: Dictionary = st["map"]["tiles"].get(str(p.get("hq_key", "")), {}).get("facility", {})
		var hq_abs: Array = hq_f.get("abilities", [])
		if bool(st.get("tutorial_mode", false)):
			if _state_player_has_ability(st, pidx, "auto_foundry"):
				hq_inc = {"manpower": 1, "alloy": 3, "juice": 2, "resin": 1}
			elif _state_player_has_ability(st, pidx, "spore_harvest"):
				hq_inc = {"manpower": 2, "alloy": 1, "juice": 2, "resin": 2}
			elif hq_abs.has("command_aura"):
				hq_inc = {"manpower": 2, "alloy": 2, "juice": 1, "resin": 2}
			else:
				hq_inc = {"manpower": 2, "alloy": 2, "juice": 2, "resin": 1}
		else:
			if _state_player_has_ability(st, pidx, "auto_foundry"):
				hq_inc = {"manpower": 1, "alloy": 2, "juice": 1, "resin": 1}
			elif _state_player_has_ability(st, pidx, "spore_harvest"):
				hq_inc = {"manpower": 1, "alloy": 1, "juice": 1, "resin": 2}
			elif hq_abs.has("command_aura"):
				hq_inc = {"manpower": 1, "alloy": 1, "juice": 1, "resin": 2}
			else:
				hq_inc = {"manpower": 1, "alloy": 1, "juice": 2, "resin": 1}

	var is_amber_surge: bool = str(st.get("weather", "")) == "amber_surge"
	var active_collectors := 0
	var disabled_collectors := 0
	var s0: Dictionary = sup0 if not sup0.is_empty() else compute_supplied_hexes_for_state(st, 0)
	var s1: Dictionary = sup1 if not sup1.is_empty() else compute_supplied_hexes_for_state(st, 1)
	var my_groves := 0
	var opp_groves := 0
	for k in st["map"]["tiles"].keys():
		var tile: Dictionary = st["map"]["tiles"][k]
		var fac: Dictionary = tile.get("facility", {})
		if not fac.is_empty() and int(fac.get("owner", -1)) == pidx:
			var fkind := str(fac.get("facility_kind", ""))
			if int(fac.get("disabled_rounds", 0)) > 0:
				if fkind == "collector":
					disabled_collectors += 1
			elif fkind == "collector" and not tile.get("resource", {}).is_empty():
				active_collectors += 1
				var rt := str(tile["resource"]["type"])
				var yd := int(tile["resource"]["yield"]) + (1 if is_amber_surge else 0)
				if fac.get("abilities", []).has("harvest_bonus"):
					yd += 1
				elif str(tile.get("terrain", "")) == "spore":
					col_inc["resin"] = int(col_inc["resin"]) + 1
				col_inc[rt] = int(col_inc.get(rt, 0)) + yd
			elif fkind == "wormhole":
				col_inc["resin"] = int(col_inc["resin"]) + 1
		if bool(tile.get("is_grove", false)):
			var g_own := compute_grove_scoring_owner(st, k, s0, s1)
			if g_own == pidx:
				my_groves += 1
			elif g_own == (1 - pidx):
				opp_groves += 1

	var total := {}
	for rk in ["manpower", "alloy", "juice", "resin"]:
		total[rk] = int(hq_inc[rk]) + int(col_inc[rk])
	return {
		"hq": hq_inc,
		"collectors": col_inc,
		"total": total,
		"active_collectors": active_collectors,
		"disabled_collectors": disabled_collectors,
		"groves_held": my_groves,
		"opp_groves_held": opp_groves,
		"vp_per_round": maxi(0, my_groves - opp_groves),
	}


static func get_transport_capacity(army: Dictionary) -> int:
	var cap := 0
	for u in army.get("units", []):
		var tc := int(u.get("transport_capacity", 0))
		if tc <= 0 and u.get("abilities", []).has("mobile_spawn"):
			tc = 1
		cap += tc
	var h: Dictionary = army.get("hero", {})
	if not h.is_empty():
		var htc := int(h.get("transport_capacity", 0))
		if htc <= 0 and h.get("abilities", []).has("mobile_spawn"):
			htc = 1
		cap += htc
	return cap


static func get_cargo_free_slots(army: Dictionary) -> int:
	return maxi(0, get_transport_capacity(army) - army.get("cargo", []).size())


static func is_troop_card(card: Dictionary) -> bool:
	var ct := str(card.get("card_type", ""))
	if ct == "hero":
		return true
	return ct == "unit" and str(card.get("subtype", "")) in ["infantry", "recon"]


static func can_army_embark_into(mover: Dictionary, carrier: Dictionary) -> bool:
	var free_slots := get_cargo_free_slots(carrier)
	if free_slots <= 0:
		return false
	if not mover.get("cargo", []).is_empty():
		return false
	var needed := 0
	for u in mover.get("units", []):
		if not is_troop_card(u):
			return false
		needed += 1
	if not mover.get("hero", {}).is_empty():
		needed += 1
	return needed >= 1 and needed <= free_slots


static func is_flying_entity(ent: Dictionary) -> bool:
	return str(ent.get("subtype", "")) == "air" or ent.get("abilities", []).has("airlift")


static func is_flying_army(army: Dictionary) -> bool:
	var units: Array = army.get("units", [])
	if not units.is_empty():
		return is_flying_entity(units[0])
	var hero: Dictionary = army.get("hero", {})
	if not hero.is_empty():
		return is_flying_entity(hero)
	return false


static func _army_has_ability_static(army: Dictionary, ab: String) -> bool:
	for u in army.get("units", []):
		if u.get("abilities", []).has(ab):
			return true
	var h: Dictionary = army.get("hero", {})
	return (not h.is_empty()) and h.get("abilities", []).has(ab)


static func hex_blocks_air_overflight(tile: Dictionary, enemy_army: Dictionary) -> bool:
	# Choppers & flying vehicles fly right over ground enemies, EXCEPT enemy Flying or Anti-Air hexes!
	if not enemy_army.is_empty():
		if is_flying_army(enemy_army) or _army_has_ability_static(enemy_army, "anti_air"):
			return true
	var fac: Dictionary = tile.get("facility", {})
	if not fac.is_empty() and fac.get("abilities", []).has("anti_air"):
		return true
	var enc: Dictionary = tile.get("enclave", {})
	if not enc.is_empty():
		var eu: Dictionary = enc.get("unit", {})
		if is_flying_entity(eu) or eu.get("abilities", []).has("anti_air"):
			return true
	return false


static func is_tile_smoked(tile: Dictionary) -> bool:
	return not tile.get("smoke", {}).is_empty()


static func is_smoke_cover_card(card: Dictionary) -> bool:
	return str(card.get("effect", {}).get("type", "")) == "withdraw_army"


static func is_indirect_artillery_unit(ent: Dictionary) -> bool:
	return str(ent.get("subtype", "")) == "artillery" and int(ent.get("range", 1)) >= 4


static func army_can_smoke(army: Dictionary) -> bool:
	for u in army.get("units", []):
		if is_indirect_artillery_unit(u):
			return true
	return false


static func get_army_direct_range(army: Dictionary) -> int:
	var best := 0
	for u in army.get("units", []):
		if not is_indirect_artillery_unit(u):
			best = maxi(best, int(u.get("range", 1)))
	var h: Dictionary = army.get("hero", {})
	if not h.is_empty() and not is_indirect_artillery_unit(h):
		best = maxi(best, int(h.get("range", 1)))
	return best


static func get_army_indirect_range(army: Dictionary) -> int:
	var best := 0
	for u in army.get("units", []):
		if is_indirect_artillery_unit(u):
			best = maxi(best, int(u.get("range", 1)))
	return best


static func get_army_attack_range(army: Dictionary) -> int:
	return maxi(1, maxi(get_army_direct_range(army), get_army_indirect_range(army)))


static func defender_is_outranged(target_army: Dictionary, target_fac: Dictionary, target_enc: Dictionary, att_dist: int, att_is_flying: bool) -> bool:
	var def_dir := 0
	var def_ind := 0
	if not target_army.is_empty():
		def_dir = maxi(def_dir, get_army_direct_range(target_army))
		def_ind = maxi(def_ind, get_army_indirect_range(target_army))
	if not target_fac.is_empty():
		def_dir = maxi(def_dir, int(target_fac.get("range", 1)))
	if not target_enc.is_empty():
		var eu: Dictionary = target_enc.get("unit", {})
		if is_indirect_artillery_unit(eu):
			def_ind = maxi(def_ind, int(eu.get("range", 1)))
		else:
			def_dir = maxi(def_dir, int(eu.get("range", 1)))
	var can_dir := def_dir >= att_dist
	var can_ind := (not att_is_flying) and def_ind >= att_dist and att_dist >= ARTILLERY_MIN_RANGE
	return not (can_dir or can_ind)


## Preview the whole assault from the player's view. A second army can
## expose the formation to weapon fire even when the new attacker is safe.
static func assault_is_outranged(view: Dictionary, army: Dictionary, target_key: String, defender: Dictionary) -> bool:
	var tile: Dictionary = view.map.tiles[target_key]
	var target := HexMath.parse_key(target_key)
	var distance := HexMath.distance(Vector2i(army.x, army.y), target)
	if not defender_is_outranged(defender, tile.facility, tile.enclave, distance, is_flying_army(army)):
		return false
	for battle in view.contested_battles:
		if battle.target_key != target_key or battle.attacker_idx != army.owner:
			continue
		for aid in battle.attacker_army_ids:
			var ally: Dictionary = view.armies.get(aid, {})
			if ally.is_empty():
				continue
			var origin := HexMath.parse_key(battle.from_keys[aid])
			if not defender_is_outranged(defender, tile.facility, tile.enclave, HexMath.distance(origin, target), is_flying_army(ally)):
				return false
	return true


static func build_visible_armies_by_key(armies: Dictionary, viewer_idx: int = -1, detected_armies: Dictionary = {}) -> Dictionary:
	var out: Dictionary = {}
	for aid in armies.keys():
		var a: Dictionary = armies[aid]
		if viewer_idx >= 0 and int(a.get("owner", -1)) != viewer_idx and not detected_armies.has(aid):
			continue
		out[HexMath.key(Vector2i(int(a["x"]), int(a["y"])))] = a
	return out


static func check_attack_los(
	tiles: Dictionary,
	armies_by_key: Dictionary,
	army: Dictionary,
	target_key: String,
	target_army: Dictionary = {}
) -> Dictionary:
	## Single source of truth for Line of Sight, Direct 1-Row Bypass, Indirect Artillery Arc,
	## Artillery Min Range (2), Smoke Curtains, and Aircraft Immunity to Artillery.
	var apos := Vector2i(int(army["x"]), int(army["y"]))
	var tpos := HexMath.parse_key(target_key)
	var dist := HexMath.distance(apos, tpos)
	if dist <= 0:
		return {"ok": false, "mode": "", "reason": "Cannot target own hex."}

	var direct_rng := get_army_direct_range(army)
	var indirect_rng := get_army_indirect_range(army)
	var tgt_is_air := (not target_army.is_empty()) and is_flying_army(target_army)
	var src_key := HexMath.key(apos)
	var src_tile: Dictionary = tiles.get(src_key, {})
	var tgt_tile: Dictionary = tiles.get(target_key, {})
	var src_smoked := is_tile_smoked(src_tile)
	var tgt_smoked := is_tile_smoked(tgt_tile)

	var direct_reason := ""
	# 1. Direct Fire (Infantry, Armor, Snipers, Anti-Air, Heroes, Aircraft)
	if direct_rng >= dist:
		if dist == 1:
			return {"ok": true, "mode": "direct", "reason": ""}
		if src_smoked or tgt_smoked:
			direct_reason = "Smoke Screen blocks Range 2+ fire — close to adjacent (dist 1) to engage!"
		elif is_flying_army(army):
			# Flying units shoot over ground units, Ridges, and Canopy
			return {"ok": true, "mode": "direct", "reason": ""}
		else:
			var src_ridge: bool = str(src_tile.get("terrain", "")) == "ridge"
			var tgt_ridge: bool = str(tgt_tile.get("terrain", "")) == "ridge"
			var elevated_canopy: bool = src_ridge or tgt_ridge or tgt_is_air
			var lines := HexMath.interior_hex_lines(apos, tpos)
			for line in lines:
				var smoke_hit := 0
				var ridge_hit := 0
				var canopy_hit := 0
				var unit_hit := 0
				for hp in line:
					var hk := HexMath.key(hp)
					var ht: Dictionary = tiles.get(hk, {})
					if is_tile_smoked(ht):
						smoke_hit += 1
					var hter := str(ht.get("terrain", ""))
					if hter == "ridge":
						ridge_hit += 1
					elif hter == "canopy":
						canopy_hit += 1
					if armies_by_key.has(hk) and not is_flying_army(armies_by_key[hk]):
						unit_hit += 1
				# Strict elevation: Ridge -> Ridge -> low valley is shadowed by the second Ridge,
				# while Ridge -> low -> low, Ridge -> low -> Ridge, and Ridge -> Ridge -> Ridge/Air stay clear!
				var ridge_ok: bool = tgt_is_air or ridge_hit == 0 or (src_ridge and tgt_ridge)
				var canopy_ok: bool = elevated_canopy or canopy_hit <= 1
				var units_ok: bool = tgt_is_air or unit_hit <= 1
				if smoke_hit == 0 and ridge_ok and canopy_ok and units_ok:
					return {"ok": true, "mode": "direct", "reason": ""}
				if direct_reason == "":
					if smoke_hit > 0:
						direct_reason = "Smoke curtain blocks Line of Sight!"
					elif not ridge_ok:
						direct_reason = "Highland Ridge blocks direct Line of Sight!"
					elif not canopy_ok:
						direct_reason = "Dense Canopy (2+ hexes) blocks direct Line of Sight!"
					elif not units_ok:
						direct_reason = "Blocked by 2+ rows of units (direct fire bypasses 1 row max)!"

	# 2. Indirect Artillery Fire (Mortars & Howitzers R4-6: arcs over all units/terrain, min range 2, no Aircraft)
	if indirect_rng > 0:
		if tgt_is_air:
			return {"ok": false, "mode": "", "reason": direct_reason if direct_reason != "" else "Artillery cannot target Aircraft!"}
		if dist < ARTILLERY_MIN_RANGE:
			return {"ok": false, "mode": "", "reason": "Target inside Artillery minimum range (min %d hexes)!" % ARTILLERY_MIN_RANGE}
		if dist > indirect_rng:
			return {"ok": false, "mode": "", "reason": direct_reason if direct_reason != "" else "Target out of Artillery range (max %d hexes)." % indirect_rng}
		if src_smoked or tgt_smoked:
			return {"ok": false, "mode": "", "reason": "Smoke Screen blocks Artillery targeting!"}
		return {"ok": true, "mode": "indirect", "reason": ""}

	if direct_reason != "":
		return {"ok": false, "mode": "", "reason": direct_reason}
	return {"ok": false, "mode": "", "reason": "Target out of weapon range (max %d hexes)." % get_army_attack_range(army)}


func get_valid_attack_hexes(player_idx: int, army_id: String) -> Dictionary:
	if state.get("order_phase") != "attacks":
		return {}
	return attack_targets(player_idx, army_id)


static func army_attack_available(army: Dictionary) -> bool:
	return (str(army.get("committed_to", "")) == ""
		and not army.get("smoked_this_round", false)
		and not army.get("cloaked_this_round", false))


## Also used to plan positioning and smoke during Operations.
func attack_targets(player_idx: int, army_id: String, view: Dictionary = {}) -> Dictionary:
	# Hostile hexes within weapon range of army's CURRENT tile respecting LOS, 1-row bypass,
	# Artillery indirect arc + min range 2 + no Aircraft, Spotter visibility, and Smoke Screens.
	if not state["armies"].has(army_id):
		return {}
	var army: Dictionary = state["armies"][army_id]
	if int(army["owner"]) != player_idx or not army_attack_available(army):
		return {}
	var apos := Vector2i(int(army["x"]), int(army["y"]))
	var max_rng := get_army_attack_range(army)
	var width := int(state["map"]["width"])
	var height := int(state["map"]["height"])
	var enemy_idx := 1 - player_idx
	# A batch of orders shares one visibility calculation. Actual attacks
	# still validate against the live board without accepting a client view.
	var vis_tiles: Dictionary
	var det_armies: Dictionary
	if view.get("viewer") == player_idx:
		vis_tiles = view.visible_keys
		det_armies = view.armies
	else:
		var vis_info := FogOfWar.compute_visibility(state, player_idx)
		vis_tiles = vis_info.visible
		det_armies = vis_info.detected_armies
	var armies_by_key := build_visible_armies_by_key(state["armies"], player_idx, det_armies)
	var out: Dictionary = {}
	for pos in HexMath.hexes_in_radius(apos, max_rng, width, height):
		if pos == apos:
			continue
		var tk := HexMath.key(pos)
		var tile: Dictionary = state["map"]["tiles"][tk]
		var contact: Dictionary = armies_by_key.get(tk, {})
		var has_ea: bool = contact.get("owner", -1) == enemy_idx
		var raw_ef: Dictionary = tile.get("facility", {})
		var has_ef: bool = (not raw_ef.is_empty()) and int(raw_ef.get("owner", -1)) == enemy_idx
		var has_enc: bool = not tile.get("enclave", {}).is_empty() and vis_tiles.has(tk)
		if not (has_ea or has_ef or has_enc):
			continue
		var dist := HexMath.distance(apos, pos)
		if has_ef:
			var see_ef := FogOfWar.facility_spotted(raw_ef, tk, vis_tiles)
			if dist == 1:
				has_ef = see_ef or (str(raw_ef.get("card_type", "")) == "hq" and bool(state["players"][player_idx]["explored"].has(tk)))
			else:
				has_ef = see_ef
			if not (has_ea or has_ef or has_enc):
				continue
		var tgt_army: Dictionary = contact if has_ea else {}
		var los := check_attack_los(state["map"]["tiles"], armies_by_key, army, tk, tgt_army)
		if not bool(los["ok"]):
			continue
		# Avoid Hero conflict on existing friendly battle on same target
		var bidx := _find_contested_battle_idx(tk, player_idx)
		if bidx >= 0:
			if not army.get("hero", {}).is_empty() and _battle_attacker_has_hero(state["contested_battles"][bidx]):
				continue
		out[tk] = {"distance": dist, "mode": str(los["mode"])}
	return out


func get_valid_unload_hexes(player_idx: int, army_id: String) -> Array[String]:
	# Cargo can disembark onto an open adjacent hex during Operations.
	var out: Array[String] = []
	if state.get("order_phase") != "operations" or not state["armies"].has(army_id):
		return out
	var carrier: Dictionary = state["armies"][army_id]
	if int(carrier["owner"]) != player_idx or carrier.get("cargo", []).is_empty():
		return out
	var cpos := Vector2i(int(carrier["x"]), int(carrier["y"]))
	var width := int(state["map"]["width"])
	var height := int(state["map"]["height"])
	var enemy_idx := 1 - player_idx
	for nb in HexMath.neighbors(cpos, width, height):
		var nk := HexMath.key(nb)
		var tile: Dictionary = state["map"]["tiles"][nk]
		if _find_army_at(nk, player_idx) != "" or _find_army_at(nk, enemy_idx) != "":
			continue
		if not tile.get("enclave", {}).is_empty():
			continue
		if not tile.get("facility", {}).is_empty() and int(tile["facility"].get("owner", -1)) == enemy_idx:
			continue
		out.append(nk)
	return out


func get_valid_move_hexes(player_idx: int, army_id: String, supplied: Dictionary = {}) -> Dictionary:
	return move_options(state, player_idx, army_id, supplied)


## A preview uses the player's projected board. Validation uses all blockers.
static func move_options(st: Dictionary, player_idx: int, army_id: String, supplied: Dictionary) -> Dictionary:
	if st.get("order_phase") != "operations" or not st["armies"].has(army_id):
		return {}
	var army: Dictionary = st["armies"][army_id]
	if int(army["owner"]) != player_idx:
		return {}
	if str(army.get("committed_to", "")) != "" or bool(army.get("moved_this_round", false)) or bool(army.get("unloaded_this_round", false)):
		return {}
	var width := int(st["map"]["width"])
	var height := int(st["map"]["height"])
	var start := Vector2i(int(army["x"]), int(army["y"]))

	var min_move := 99
	var is_deep_scout := true
	var has_spearhead := false
	var sortie := false
	var spore_step := false
	for u in army["units"]:
		min_move = mini(min_move, int(u.get("move", 1)))
		var uabs: Array = u.get("abilities", [])
		sortie = sortie or uabs.has("sortie")
		spore_step = spore_step or uabs.has("spore_step")
		var usub := str(u.get("subtype", ""))
		if usub != "recon" and usub != "spy" and int(u.get("stealth", 0)) < 3:
			is_deep_scout = false
		if uabs.has("siege") or uabs.has("breakthrough") or uabs.has("mobile_spawn"):
			has_spearhead = true
	if not army["hero"].is_empty():
		if army["units"].is_empty():
			min_move = mini(min_move, int(army["hero"].get("move", 2)))
		var habs: Array = army["hero"].get("abilities", [])
		var hsub := str(army["hero"].get("subtype", ""))
		if hsub != "recon" and hsub != "spy" and int(army["hero"].get("stealth", 0)) < 3:
			is_deep_scout = false
		if habs.has("siege") or habs.has("breakthrough") or habs.has("mobile_spawn"):
			has_spearhead = true
	if min_move == 99 or min_move <= 0:
		return {}
	if sortie or (spore_step and army.get("stealthed", false)):
		min_move += _launch_bonus(st, player_idx, start, sortie, spore_step and army.get("stealthed", false))
	if min_move >= 3:
		has_spearhead = true

	var squall_grounded: bool = str(st.get("weather", "")) == "monsoon_squall"
	var all_air: bool = (not squall_grounded) and is_flying_army(army)
	var enemy_idx := 1 - player_idx
	var enemy_armies_by_key: Dictionary = {}
	var no_pass_keys: Dictionary = {}
	var no_stop_keys: Dictionary = {}
	var friends: Dictionary = {}

	# Gather enemy hexes (never stop on enemy hexes — attack from adjacent! Air flies over non-air/non-AA enemies!)
	for a in st["armies"].values():
		var ak := HexMath.key(Vector2i(int(a["x"]), int(a["y"])))
		if int(a["owner"]) == enemy_idx:
			enemy_armies_by_key[ak] = a
			no_stop_keys[ak] = true
		elif str(a["id"]) != army_id:
			friends[ak] = a
			# Friendly occupied hex: pass-through allowed, stopping ONLY allowed if embarking into APC or pairing Hero!
			var mover_solo_h: bool = army.get("units", []).is_empty() and not army.get("hero", {}).is_empty()
			var dest_solo_h: bool = a.get("units", []).is_empty() and not a.get("hero", {}).is_empty()
			var can_pair: bool = (mover_solo_h and a.get("hero", {}).is_empty()) or (dest_solo_h and army.get("hero", {}).is_empty() and army.get("units", []).size() == 1)
			var can_embark: bool = can_army_embark_into(army, a)
			if not can_pair and not can_embark:
				no_stop_keys[ak] = true

	# Every step costs at least one. Distant occupants cannot affect this move.
	var tiles: Dictionary = st["map"]["tiles"]
	for pos in HexMath.hexes_in_radius(start, min_move, width, height):
		var k := HexMath.key(pos)
		var t: Dictionary = tiles[k]
		var has_enc: bool = not t.get("enclave", {}).is_empty()
		var has_efac: bool = not t.get("facility", {}).is_empty() and int(t["facility"].get("owner", -1)) == enemy_idx
		var has_ea: bool = enemy_armies_by_key.has(k)
		if has_ea or has_efac or has_enc:
			no_stop_keys[k] = true
			if all_air:
				if hex_blocks_air_overflight(t, enemy_armies_by_key.get(k, {})):
					no_pass_keys[k] = true
			else:
				no_pass_keys[k] = true

	var river_free: bool = _state_player_has_ability(st, player_idx, "river_mastery")
	var raw := HexMath.compute_reachable(start, min_move, all_air, st["map"]["tiles"], width, height, {}, no_pass_keys, river_free, no_stop_keys, false)
	if supplied.is_empty() and not all_air and not is_deep_scout:
		supplied = compute_supplied_hexes_for_state(st, player_idx)
	# Air & Deep Scouts (Recon/Spy/Stealth>=3) operate freely behind enemy lines; fast flankers & spearheads reach 3 hexes beyond supply!
	var max_expedition := 3 if has_spearhead else 1

	var valid: Dictionary = {}
	for k in raw.keys():
		var ok_sup := all_air or is_deep_scout or supplied.has(k)
		if not ok_sup:
			var pos := HexMath.parse_key(k)
			for near in HexMath.hexes_in_radius(pos, max_expedition, width, height):
				if supplied.has(HexMath.key(near)):
					ok_sup = true
					break
		if ok_sup:
			var entry: Dictionary = raw[k]
			if friends.has(k):
				var f_ar: Dictionary = friends[k]
				if can_army_embark_into(army, f_ar):
					entry["embark"] = true
				else:
					entry["attach_hero"] = true
			valid[k] = entry
	return valid


static func _launch_bonus(st: Dictionary, owner: int, start: Vector2i, sortie: bool, spores: bool) -> int:
	for pos in HexMath.hexes_in_radius(start, 1, st.map.width, st.map.height):
		var tile: Dictionary = st.map.tiles[HexMath.key(pos)]
		if spores and tile.terrain == "spore":
			return 1
		var fac: Dictionary = tile.get("facility", {})
		if sortie and fac.get("owner", -1) == owner and is_fob_kind(fac.get("facility_kind", "")) and _is_spawn_facility(fac):
			return 1
	return 0


static func effective_bribe_cost(st: Dictionary, player_idx: int, base_cost: Dictionary) -> Dictionary:
	var discount := _state_player_has_ability(st, player_idx, "bribe_master")
	var out: Dictionary = {}
	var total := 0
	for rk in base_cost.keys():
		var v := int(base_cost[rk])
		out[rk] = v
		total += v
	if not discount or total <= 1:
		return out
	# Crisp flat -1 discount on the highest resource component (keeps floor >= 1 total cost).
	var best_rk := ""
	var best_v := 0
	for rk in ["manpower", "alloy", "juice", "resin"]:
		var v := int(out.get(rk, 0))
		if v > best_v:
			best_v = v
			best_rk = rk
	if best_rk != "":
		out[best_rk] = best_v - 1
	return out


func build_match_summary(player_idx: int) -> Dictionary:
	var p: Dictionary = state["players"][player_idx]
	return {
		"won": int(state["winner"]) == player_idx,
		"win_type": str(state.get("win_type", "")),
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

# Send both the animation and its log text to the same audience. Decide this
# at action time: scouting a hex later must never reveal its hidden history.
func _emit_event(
	etype: String, actor: int, from_key: String, to_key: String, card_id: String,
	label_txt: String, log_txt: String = "", origin_seen: bool = true
) -> void:
	state["event_seq"] += 1
	var observed := bool(state["reveal_all"]) or (origin_seen and _opponent_observed(etype, actor, from_key, to_key, card_id))
	if not log_txt.is_empty():
		_log(log_txt, -1 if observed else actor)
	for i in range(2):
		var full := i == actor or observed
		if not full and etype in ["covert", "supply_drop"]:
			continue
		var events: Array = state["events_by_player"][i]
		events.append({
			"seq": state["event_seq"],
			"type": etype if full else "fog_activity",
			"actor": actor,
			"from_key": from_key if full else "",
			"to_key": to_key if full else "",
			"card_id": card_id if full else "",
			"label": label_txt if full else "SENSOR PING: Unseen enemy movement in Fog of War",
		})
		if events.size() > 24:
			events.pop_front()


func _opponent_observed(etype: String, actor: int, from_key: String, to_key: String, card_id: String) -> bool:
	if etype in ["covert", "supply_drop"]:
		return false
	var sight := FogOfWar.compute_visibility(state, 1 - actor)
	var visible: Dictionary = sight["visible"]
	if not visible.has(to_key) or (from_key != "" and not visible.has(from_key)):
		return false
	var detected: Dictionary = sight["detected_armies"]
	match etype:
		"construct":
			return FogOfWar.facility_spotted(state["map"]["tiles"][to_key]["facility"], to_key, visible)
		"deploy", "move", "embark", "bribe":
			return detected.has(_find_army_at(to_key, actor))
		"unload":
			return detected.has(_find_army_at(from_key, actor)) and detected.has(_find_army_at(to_key, actor))
		"stage_assault", "defoliate", "smoke":
			var fac: Dictionary = state["map"]["tiles"][from_key].get("facility", {})
			if fac.get("id") == card_id:
				return FogOfWar.facility_spotted(fac, from_key, visible)
			return detected.has(_find_army_at(from_key, actor))
	return false


func _army_lead_card_id(army: Dictionary) -> String:
	if not army.get("hero", {}).is_empty():
		return str(army["hero"].get("id", army["hero"].get("card_id", "")))
	if not army.get("units", []).is_empty():
		return str(army["units"][0].get("id", army["units"][0].get("card_id", "")))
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


static func effective_hand_limit(st: Dictionary, player_idx: int) -> int:
	var base := int(st["players"][player_idx]["hand_limit"])
	return maxi(base, 9) if _state_player_has_ability(st, player_idx, "hand_plus_1") else base


static func draw_cards(st: Dictionary, player_idx: int, count: int) -> int:
	if count <= 0:
		return 0
	var p: Dictionary = st["players"][player_idx]
	var room := effective_hand_limit(st, player_idx) - int(p["hand"].size())
	var drawn := maxi(0, mini(count, mini(room, p["deck"].size())))
	for _i in range(drawn):
		p["hand"].append(p["deck"].pop_back())
	return drawn


static func _is_spawn_facility(fac: Dictionary) -> bool:
	return int(fac.get("disabled_rounds", 0)) <= 0 and (
		fac.get("card_type") == "hq" or is_fob_kind(str(fac.get("facility_kind", "")))
	)


## Build once for a hand, discard after any change of board or turn. Host
## validation and an AI's legal moves use real occupancy. A client's plan
## only contains contacts and bases present in its projected board.
class DeploymentPlan:
	var supplied: Dictionary
	var visible: Dictionary
	var armies: Dictionary
	var bases := {}
	var origins: Array[Vector2i] = []
	var sites: Array[Dictionary] = []
	var landings := {}


static func deployment_plan(st: Dictionary, player_idx: int, supplied: Dictionary, visible: Dictionary = {}) -> DeploymentPlan:
	var plan := DeploymentPlan.new()
	plan.supplied = supplied
	plan.visible = visible
	plan.armies = build_visible_armies_by_key(st.armies)
	var board: Dictionary = st.map
	var p: Dictionary = st.players[player_idx]
	if p.get("assembly_round", -1) != st.round:
		for key in plan.armies:
			var army: Dictionary = plan.armies[key]
			if army.owner == player_idx and supplied.has(key) and _army_has_ability_static(army, "assembly"):
				plan.sites.append({"origin": HexMath.parse_key(key), "radius": 1, "mode": "assembly"})
	var hq: Dictionary = board.tiles.get(p.get("hq_key", ""), {}).get("facility", {})
	if p.get("river_landing_round", -1) != st.round and _is_spawn_facility(hq) and hq.get("abilities", []).has("river_landing"):
		plan.sites.append({"origin": HexMath.parse_key(p.hq_key), "radius": MapGenerator.RIVER_LANDING_RADIUS, "mode": "river_landing"})
	var can_fly: bool = p.get("airbridge_round", -1) != st.round and st.get("weather", "") != "ion_storm"
	for k in board.tiles:
		var fac: Dictionary = board.tiles[k].get("facility", {})
		if fac.get("owner", -1) != player_idx or int(fac.get("disabled_rounds", 0)) > 0:
			continue
		if can_fly and fac.get("facility_kind") == "airbase":
			var traits: Array = fac.get("abilities", [])
			if traits.has("heliport") or traits.has("airbridge"):
				plan.sites.append({"origin": HexMath.parse_key(k), "radius": 2, "mode": "airbridge", "recruits_only": traits.has("airbridge")})
		if not _is_spawn_facility(fac):
			continue
		var origin := HexMath.parse_key(k)
		plan.origins.append(origin)
		plan.bases[k] = true
		for nb in HexMath.neighbors(origin, board.width, board.height):
			var key := HexMath.key(nb)
			if supplied.has(key):
				plan.bases[key] = true
	return plan

## Ordinary deployments take priority over a limited landing or infiltration.
static func troop_deployment_modes(
	st: Dictionary, player_idx: int, card: Dictionary, plan: DeploymentPlan, drops: Dictionary
) -> Dictionary:
	var kind := str(card.get("card_type", ""))
	if kind not in ["unit", "hero"]:
		return {}
	var armies := plan.armies
	var supplied := plan.supplied
	var candidates := plan.bases.duplicate()
	var troop := is_troop_card(card)
	if troop:
		for key in armies:
			var carrier: Dictionary = armies[key]
			if int(carrier["owner"]) == player_idx and supplied.has(key) and get_cargo_free_slots(carrier) > 0:
				candidates[key] = true
	candidates.merge(drops)

	var modes := {}
	for key in candidates:
		var tile: Dictionary = st["map"]["tiles"][key]
		if not tile.get("enclave", {}).is_empty() or int(tile.get("facility", {}).get("owner", -1)) == 1 - player_idx:
			continue
		var army: Dictionary = armies.get(key, {})
		if army.is_empty():
			modes[key] = "new"
		elif int(army["owner"]) != player_idx:
			continue
		elif kind == "hero" and army.get("hero", {}).is_empty():
			modes[key] = "attach_hero"
		elif kind == "unit" and army.get("units", []).is_empty() and not army.get("hero", {}).is_empty():
			modes[key] = "pair_with_hero"
		elif troop and get_cargo_free_slots(army) > 0:
			modes[key] = "embark"

	var traits: Array = card.get("abilities", [])
	var eligible := not plan.sites.is_empty() and kind == "unit" and troop and int(card.get("tier", 1)) <= 2
	if not eligible and not traits.has("vanguard") and not traits.has("infiltrate"):
		return modes
	if plan.visible.is_empty():
		plan.visible = st.visible_keys if st.has("visible_keys") else FogOfWar.compute_visibility(st, player_idx).visible
	var routes := {}
	if eligible:
		var recruit: bool = card.get("tier") == 1 and card.get("subtype") == "infantry"
		if not plan.landings.has(recruit):
			plan.landings[recruit] = _landing_routes(st, player_idx, plan, recruit)
		routes.merge(plan.landings[recruit])
	if traits.has("vanguard"):
		for origin in plan.origins:
			for pos in HexMath.hexes_in_radius(origin, 2, st.map.width, st.map.height):
				var key := HexMath.key(pos)
				if HexMath.distance(origin, pos) == 2 and plan.visible.has(key) and supplied.has(key) and not FogOfWar.has_adjacent_force(st, 1 - player_idx, pos):
					routes[key] = "vanguard"
	elif traits.has("infiltrate"):
		var hq := FogOfWar.estimated_enemy_hq(st, player_idx)
		var radar := FogOfWar.radar_sources(st, 1 - player_idx)
		var middle := int(st.map.width) / 2
		for key in plan.visible:
			var pos := HexMath.parse_key(key)
			var on_enemy_side := pos.x > middle if player_idx == 0 else pos.x < middle
			if on_enemy_side and not routes.has(key) and HexMath.distance(pos, hq) >= 3 and not FogOfWar.under_radar(pos, radar):
				routes[key] = "infiltrate"
	for key in routes:
		var tile: Dictionary = st.map.tiles[key]
		if candidates.has(key) or armies.has(key) or not tile.facility.is_empty() or not tile.enclave.is_empty():
			continue
		modes[key] = routes[key]
	return modes


static func _landing_routes(st: Dictionary, player_idx: int, plan: DeploymentPlan, recruit: bool) -> Dictionary:
	var targets := {}
	for site in plan.sites:
		if site.get("recruits_only", false) and not recruit:
			continue
		for pos in HexMath.hexes_in_radius(site.origin, site.radius, st.map.width, st.map.height):
			var key := HexMath.key(pos)
			if not plan.visible.has(key) or targets.has(key):
				continue
			if site.mode != "airbridge" and not plan.supplied.has(key):
				continue
			if site.mode == "river_landing" and st.map.tiles[key].terrain != "river":
				continue
			if not FogOfWar.has_adjacent_force(st, 1 - player_idx, pos):
				targets[key] = site.mode
	return targets

static func is_fob_kind(fkind: String) -> bool:
	return fkind == "outpost" or fkind == "firebase"


static func is_valid_fob_hex_in_state(st: Dictionary, player_idx: int, target_key: String) -> bool:
	# FOBs / Forward Bases cannot be placed at match start — ONLY on an open hex 1 hex away from an advanced unit (2+ hexes from HQ)!
	var tiles: Dictionary = st.get("map", {}).get("tiles", {})
	if not tiles.has(target_key):
		return false
	var t: Dictionary = tiles[target_key]
	if not t.get("facility", {}).is_empty() or not t.get("enclave", {}).is_empty():
		return false
	var players: Array = st.get("players", [])
	if player_idx < 0 or player_idx >= players.size():
		return false
	var hq_pos := HexMath.parse_key(str(players[player_idx].get("hq_key", "")))
	var tpos := HexMath.parse_key(target_key)
	if HexMath.distance(tpos, hq_pos) < 2:
		return false

	var has_adj_advanced_unit := false
	for a in st.get("armies", {}).values():
		var apos := Vector2i(int(a["x"]), int(a["y"]))
		if HexMath.key(apos) == target_key:
			# Target FOB tile must be open (not occupied by any unit)
			return false
		if int(a.get("owner", -1)) == player_idx:
			if a.get("units", []).is_empty() and a.get("hero", {}).is_empty():
				continue
			if HexMath.distance(apos, hq_pos) >= 2 and HexMath.distance(apos, tpos) == 1:
				has_adj_advanced_unit = true
	return has_adj_advanced_unit


func _player_has_facility_kind(player_idx: int, kind: String) -> bool:
	return _has_active_facility(state, player_idx, kind)


func _player_has_ability(player_idx: int, ability: String) -> bool:
	return _state_player_has_ability(state, player_idx, ability)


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
		# Remember the last observed terrain, never live changes under fog.
		exp_dict[k] = state["map"]["tiles"][k]["terrain"]


static func can_afford(res: Dictionary, cost: Dictionary) -> bool:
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


func _log(msg: String, recipient: int = -1) -> void:
	var line := "[R%02d] %s" % [int(state["round"]), msg]
	for i in range(2):
		if recipient == -1 or recipient == i or state["reveal_all"]:
			var lines: Array = state["logs_by_player"][i]
			lines.append(line)
			if lines.size() > 60:
				lines.pop_front()
