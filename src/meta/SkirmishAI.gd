class_name SkirmishAI
extends RefCounted

## Tactical solo opponent AI that operates strictly via MatchEngine actions.


static func choose_initiative_bid(engine: MatchEngine, ai_idx: int) -> Dictionary:
	# Alternating orders give both players regular opportunities to respond.
	# Buy at most one die from the largest surplus. Reserve the hand's
	# total cost in each resource, with a minimum reserve of two.
	var player: Dictionary = engine.state.players[ai_idx]
	var need := {"manpower": 0, "alloy": 0, "juice": 0, "resin": 0}
	for card in player.hand:
		var cost: Dictionary = card.get("cost", {})
		for key in need:
			need[key] += int(cost.get(key, 0))

	var bid := {"manpower": 0, "alloy": 0, "juice": 0, "resin": 0}
	var best := ""
	var spare := 0
	for key in need:
		var available := int(player.resources[key]) - maxi(2, need[key])
		if available > spare:
			best = key
			spare = available
	if best != "":
		bid[best] = 1
	return {"type": "BID_INITIATIVE", "bid": bid}


static func choose_next_battle(engine: MatchEngine, ai_idx: int) -> Dictionary:
	var battles := FogOfWar.involved_battles(engine.state, ai_idx)
	if battles.is_empty():
		return {"type": "CONTINUE_COMBAT"}
	var best_idx := 0
	var best_sc := -999
	for i in range(battles.size()):
		var b: Dictionary = battles[i]
		var sc := 0
		if int(b.get("attacker_idx", -1)) == ai_idx:
			sc += 20
		var tk := str(b.get("target_key", ""))
		if bool(engine.state["map"]["tiles"].get(tk, {}).get("is_grove", false)):
			sc += 15
		if sc > best_sc:
			best_sc = sc
			best_idx = i
	return {"type": "CHOOSE_BATTLE", "target_key": str(battles[best_idx]["target_key"]), "battle_index": best_idx}


static func choose_combat_response(engine: MatchEngine, ai_idx: int) -> Dictionary:
	var combat: Dictionary = engine.state["combat"]
	var side := str(combat.get("awaiting_priority", ""))
	var stage := str(combat.get("stage", "pre_combat"))
	var p: Dictionary = engine.state["players"][ai_idx]

	# 1. Counter-ECM if opponent just placed an uncountered high-impact card on top of the Stack!
	var top_enemy_item: Dictionary = CombatResolver.get_top_counter_target(combat, side)
	if not top_enemy_item.is_empty():
		var opp_et := str(top_enemy_item.get("card", {}).get("effect", {}).get("type", ""))
		var worth_counter := opp_et in [
			"reinforce_squad", "rebirth_reinforce", "air_strike", "defoliate_barrage",
			"sniper_strike", "cancel_hits", "cancel_and_heal", "cancel_and_fate",
			"add_attack_dice", "add_defense_dice", "add_defense_and_cancel",
			"withdraw_army", "damage_both_front", "terraform_combat", "hijack_top", "counter_top"
		]
		if worth_counter:
			for i in range(p["hand"].size()):
				var c: Dictionary = p["hand"][i]
				if str(c.get("timing", "")) == "counter" and CombatResolver.is_card_playable_in_combat(c, combat, p["resources"], side):
					return {"type": "COMBAT_RESPONSE", "choice": "card", "card_index": i}

	var is_att := (side == "attacker")
	var my_units: Array = (combat["att_front"] + combat["att_back"]) if is_att else (combat["def_front"] + combat["def_back"])
	var opp_units: Array = (combat["def_front"] + combat["def_back"]) if is_att else (combat["att_front"] + combat["att_back"])
	var my_hero: Dictionary = combat["att_hero"] if is_att else combat["def_hero"]
	var opp_hero: Dictionary = combat["def_hero"] if is_att else combat["att_hero"]
	var my_front_hp := int(my_units[0]["hp"]) if not my_units.is_empty() else int(my_hero.get("hp", 0))
	var opp_front_hp := int(opp_units[0]["hp"]) if not opp_units.is_empty() else int(opp_hero.get("hp", 0))
	var opp_total_hp := int(opp_hero.get("hp", 0))
	for ou in opp_units:
		opp_total_hp += int(ou.get("hp", 2))

	# 2. Pre-Combat Window: Score pre-combat cards cleanly for the side we're actually playing!
	if stage == "pre_combat":
		var best_pre_i := -1
		var best_pre_sc := 0
		for i in range(p["hand"].size()):
			var c: Dictionary = p["hand"][i]
			if str(c.get("timing", "")) == "counter":
				continue
			if not CombatResolver.is_card_playable_in_combat(c, combat, p["resources"], side):
				continue
			var et := str(c.get("effect", {}).get("type", ""))
			var sc := 0
			match et:
				"reinforce_squad":
					sc = 50
				"defoliate_barrage":
					sc = 55 if (is_att and str(combat.get("terrain", "")) in ["canopy", "spore"]) else (35 if is_att else 0)
				"terraform_combat":
					sc = 48 if (not is_att and str(combat.get("terrain", "")) == "clearing") else (28 if not is_att else 0)
				"add_defense_and_cancel":
					sc = 40
				"add_defense_dice", "add_attack_dice":
					sc = 32
				"sniper_strike":
					sc = 42 if is_att else 20
				"silence_fate":
					var opp_fate := int(combat["def_fate"]) if is_att else int(combat["att_fate"])
					sc = 45 if opp_fate >= 2 else 0
				"bounty_on_win":
					sc = 30
				"supply_drop":
					sc = 22
			if sc > best_pre_sc:
				best_pre_sc = sc
				best_pre_i = i
		if best_pre_i >= 0:
			return {"type": "COMBAT_RESPONSE", "choice": "card", "card_index": best_pre_i}
		return {"type": "COMBAT_RESPONSE", "choice": "pass"}

	# 3. Post-Roll Window: Spend Hero Fate intelligently (reroll when it saves a unit or secures a kill!)
	var my_taking := int(combat["tentative_att_damage"]) if not is_att else int(combat["tentative_def_damage"])
	var opp_taking := int(combat["tentative_def_damage"]) if not is_att else int(combat["tentative_att_damage"])
	var fate_key := "att_fate" if is_att else "def_fate"
	if int(combat.get(fate_key, 0)) > 0:
		var should_fate := false
		if not is_att and (my_taking >= my_front_hp or my_taking >= 2):
			should_fate = true
		elif is_att and opp_taking < opp_total_hp and opp_taking <= 2:
			should_fate = true
		if should_fate and not CombatResolver.fate_reroll_indices(combat, side).is_empty():
			return {"type": "COMBAT_RESPONSE", "choice": "fate"}

	# 4. Score Post-Roll Combat Tactics / Wards / Strikes against actual damage & lethality!
	var best_post_i := -1
	var best_post_sc := 0
	for i in range(p["hand"].size()):
		var c: Dictionary = p["hand"][i]
		if str(c.get("timing", "")) == "counter":
			continue
		if not CombatResolver.is_card_playable_in_combat(c, combat, p["resources"], side):
			continue
		var et2 := str(c.get("effect", {}).get("type", ""))
		var sc2 := 0
		match et2:
			"withdraw_army":
				if my_taking >= my_front_hp and opp_taking < opp_total_hp:
					sc2 = 65
			"cancel_hits", "cancel_and_heal", "cancel_and_fate", "rebirth_reinforce":
				if my_taking >= my_front_hp:
					sc2 = 60
				elif my_taking >= 2:
					sc2 = 42
				if sc2 > 0:
					sc2 += mini(my_taking, CombatResolver.ward_strength(c.effect, side, combat))
			"add_attack_dice", "add_defense_dice", "add_defense_and_cancel":
				if not is_att and my_taking >= 2:
					sc2 = 38
				elif is_att and opp_taking < opp_total_hp:
					sc2 = 36
				if et2 == "add_defense_and_cancel" and my_taking == my_front_hp:
					sc2 = 56
			"air_strike", "sniper_strike":
				var hits := int(c.effect.get("impact", c.effect.get("value", 0)))
				if opp_taking < opp_total_hp:
					if opp_taking < opp_front_hp and opp_taking + hits >= opp_front_hp:
						sc2 = 55
					elif is_att or CombatResolver.beyond_return_range(combat):
						sc2 = 35
				if not is_att and et2 == "sniper_strike" and my_taking >= my_front_hp:
					sc2 = maxi(sc2, 42)
			"damage_both_front":
				if opp_taking + 2 >= opp_front_hp and my_taking + 2 < my_front_hp:
					sc2 = 48
			"bonus_fate":
				if (my_taking >= 2 or (is_att and opp_taking <= 1)) and not CombatResolver.fate_reroll_indices(combat, side).is_empty():
					sc2 = 30
			"silence_fate":
				var opp_fate2 := int(combat["def_fate"]) if is_att else int(combat["att_fate"])
				if opp_fate2 >= 2:
					sc2 = 35
		if sc2 > best_post_sc:
			best_post_sc = sc2
			best_post_i = i
	if best_post_i >= 0:
		return {"type": "COMBAT_RESPONSE", "choice": "card", "card_index": best_post_i}

	return {"type": "COMBAT_RESPONSE", "choice": "pass"}


# Reserve enough resources for one unit or hero when we have no army.
static func _can_field_unit(player: Dictionary, resources: Dictionary) -> bool:
	for card in player["hand"]:
		if card["card_type"] in ["unit", "hero"] and MatchEngine.can_afford(resources, card.get("cost", {})):
			return true
	return false


static func _needs_deployment(state: Dictionary, ai_idx: int) -> bool:
	for army in state["armies"].values():
		if int(army["owner"]) == ai_idx:
			return false
	var p: Dictionary = state["players"][ai_idx]
	return _can_field_unit(p, p["resources"])


static func _can_play_before_deploy(player: Dictionary, card: Dictionary, keep_unit: bool) -> bool:
	var cost: Dictionary = card.get("cost", {})
	if not MatchEngine.can_afford(player["resources"], cost):
		return false
	if not keep_unit:
		return true
	var remaining: Dictionary = player["resources"].duplicate()
	var gain: Dictionary = card.get("effect", {}).get("resources", {})
	for resource in remaining:
		remaining[resource] += int(gain.get(resource, 0)) - int(cost.get(resource, 0))
	return _can_field_unit(player, remaining)


static func choose_next_action(engine: MatchEngine, ai_idx: int) -> Dictionary:
	var p: Dictionary = engine.state["players"][ai_idx]
	var view := FogOfWar.project_for_player(engine.state, ai_idx, false, true)
	if engine.state["order_phase"] == "attacks":
		return _choose_attack(engine, ai_idx, view)
	var keep_unit := _needs_deployment(engine.state, ai_idx)
	var supplied := engine.compute_supplied_hexes(ai_idx, view)
	# Score the same contacts and objectives the player can see. The engine
	# remains authoritative for legality, including blocked movement.
	var tiles: Dictionary = view["map"]["tiles"]
	var detected: Dictionary = view["armies"]
	var enemy_idx := 1 - ai_idx
	var enemy_hq_pos := FogOfWar.estimated_enemy_hq(view, ai_idx)
	var hq_key := str(p["hq_key"])
	var hq_pos := HexMath.parse_key(hq_key)

	var can_draw: bool = (p["hand"].size() < int(view["players"][ai_idx]["hand_limit"])
		and not p.get("drew_this_round", false)
		and not p["deck"].is_empty())
	# An opening hand of only facilities and operations can leave the HQ undefended.
	# Take the extra draw before spending the resources a new unit would need.
	if can_draw and engine.state.round == 1 and p.stats.units_deployed == 0 and p.hand.size() >= MatchEngine.OPENING_HAND_SIZE:
		if not p.hand.any(func(c): return c.card_type in ["unit", "hero"]):
			return {"type": "DRAW_CARD"}

	# 0. Call a supply drop or trade at a market
	var tot_res: int = int(p["resources"]["manpower"]) + int(p["resources"]["alloy"]) + int(p["resources"]["juice"]) + int(p["resources"]["resin"])
	if tot_res <= 8:
		for i in range(p["hand"].size()):
			var c: Dictionary = p["hand"][i]
			if str(c.get("card_type", "")) == "event" and str(c.get("timing", "")) == "action_or_pre":
				if _can_play_before_deploy(p, c, keep_unit):
					return {"type": "PLAY_SUPPLY_DROP", "card_index": i}

	# 0b. Black-Market Resource Converter: trade abundant surplus (>=6) into scarce resource (<=2).
	if not keep_unit and not bool(p.get("market_used_this_round", false)) and engine._player_has_facility_kind(ai_idx, "market"):
		var max_rk := ""
		var max_rv := 5
		var min_rk := ""
		var min_rv := 3
		for rk in ["manpower", "alloy", "juice", "resin"]:
			var rv := int(p["resources"].get(rk, 0))
			if rv > max_rv:
				max_rv = rv
				max_rk = rk
			if rv < min_rv:
				min_rv = rv
				min_rk = rk
		if max_rk != "" and min_rk != "" and max_rk != min_rk:
			return {"type": "CONVERT_RESOURCE", "from": max_rk, "to": min_rk}

	# 0c. Operations (only trigger weather counters vs relevant enemy doctrines; salvage when corpse exists!)
	for i in range(p["hand"].size()):
		var c: Dictionary = p["hand"][i]
		if str(c.get("card_type", "")) == "event" and str(c.get("timing", "")) == "action_op":
			var et_op := str(c.get("effect", {}).get("type", ""))
			if not _can_play_before_deploy(p, c, keep_unit):
				continue
			if et_op == "weather_ion":
				if str(engine.state.get("weather", "")) != "":
					continue
				if _enemy_uses_drop_pods(view, enemy_idx) and int(engine.state["round"]) <= 8:
					return {"type": "PLAY_OPERATION", "card_index": i}
			elif et_op == "weather_squall":
				if str(engine.state.get("weather", "")) != "":
					continue
				if _enemy_uses_airlift(view, enemy_idx):
					return {"type": "PLAY_OPERATION", "card_index": i}
			elif et_op == "weather_amber":
				if str(engine.state.get("weather", "")) == "" and _count_facilities(engine, ai_idx, "collector") >= 1:
					return {"type": "PLAY_OPERATION", "card_index": i}
			elif et_op in ["salvage_unit", "salvage_hero", "reanimate_husk"]:
				if _has_eligible_salvage(engine, ai_idx, et_op) and p["hand"].size() < int(view["players"][ai_idx]["hand_limit"]):
					return {"type": "PLAY_OPERATION", "card_index": i}

	# 1. Build a Collector on an unclaimed supplied resource node
	for i in range(p["hand"].size()):
		var c: Dictionary = p["hand"][i]
		if str(c.get("card_type", "")) == "facility" and str(c.get("facility_kind", "")) == "collector":
			if _can_play_before_deploy(p, c, keep_unit):
				var best_tile := _find_best_collector_tile(engine, ai_idx, supplied)
				if best_tile != "":
					return {"type": "DEPLOY_CARD", "card_index": i, "target_key": best_tile}

	# 2. Deploy a forward Firebase or Outpost toward the center groves if we have few forward spawn hubs
	var my_firebases := _count_facilities(engine, ai_idx, "firebase") + _count_facilities(engine, ai_idx, "outpost")
	if my_firebases < 3:
		for i in range(p["hand"].size()):
			var c: Dictionary = p["hand"][i]
			var fk_f := str(c.get("facility_kind", ""))
			if str(c.get("card_type", "")) == "facility" and (fk_f == "outpost" or fk_f == "firebase"):
				if _can_play_before_deploy(p, c, keep_unit):
					var fb_tile := _find_forward_firebase_tile(engine, ai_idx, enemy_hq_pos)
					if fb_tile != "":
						return {"type": "DEPLOY_CARD", "card_index": i, "target_key": fb_tile}

	# 2b. Construct Support Facility (Lab / War College / Listening Post / Market / Silo / Airbase / Root-Gate)
	if int(engine.state["round"]) >= 2:
		for i in range(p["hand"].size()):
			var c: Dictionary = p["hand"][i]
			var fk := str(c.get("facility_kind", ""))
			if str(c.get("card_type", "")) == "facility" and fk in ["lab", "college", "intel", "market", "silo", "airbase", "wormhole"]:
				if _count_facilities(engine, ai_idx, fk) == 0 and _can_play_before_deploy(p, c, keep_unit):
					var forward := fk in ["silo", "airbase", "intel"]
					var sup_tile := _find_forward_support_tile(engine, ai_idx, supplied) if forward else ""
					if sup_tile.is_empty():
						sup_tile = _find_support_facility_tile(engine, ai_idx, supplied, hq_pos)
					var relays := MatchEngine.spore_relay_targets(view, ai_idx, c, supplied)
					if not relays.is_empty():
						sup_tile = relays.keys()[0]
					if sup_tile != "":
						return {"type": "DEPLOY_CARD", "card_index": i, "target_key": sup_tile}

	# 3. Deploy Hero or Units at HQ, forward Firebase, or Orbital Drop-Pod landing zone!
	var base_spawn_hex := _pick_best_spawn_hex(view, ai_idx, enemy_hq_pos)
	if base_spawn_hex != "":
		var best_card_idx := -1
		var best_target_hex := base_spawn_hex
		var plan := MatchEngine.deployment_plan(engine.state, ai_idx, supplied, view.visible_keys)
		var best_score := -1
		for i in range(p["hand"].size()):
			var c: Dictionary = p["hand"][i]
			var ct := str(c.get("card_type", ""))
			if ct != "unit" and ct != "hero":
				continue
			if not MatchEngine.can_afford(p["resources"], c.get("cost", {})):
				continue

			var tgt_hex := _choose_spawn_hex_for_card(engine, ai_idx, c, base_spawn_hex, hq_pos, plan, view)
			if tgt_hex == "":
				continue
			var sc := int(c.get("attack", 2)) + int(c.get("defense", 2)) + int(c.get("hp", 2)) + (6 if ct == "hero" else 0) + (6 if int(c.get("tier", 1)) >= 3 else 0)
			if sc > best_score:
				best_score = sc
				best_card_idx = i
				best_target_hex = tgt_hex
		if best_card_idx >= 0:
			return {"type": "DEPLOY_CARD", "card_index": best_card_idx, "target_key": best_target_hex}

	# 4. Attach Tech upgrade to strongest friendly army
	for i in range(p["hand"].size()):
		var c: Dictionary = p["hand"][i]
		if str(c.get("card_type", "")) == "tech":
			if MatchEngine.can_attach_tech(engine.state, ai_idx) and MatchEngine.can_afford(p["resources"], c.get("cost", {})):
				var strongest := _equipment_target(view, ai_idx, c)
				if strongest != "":
					return {"type": "ATTACH_TECH", "card_index": i, "army_id": strongest}

	# 5. Bribe adjacent Neutral Enclave if affordable
	for k in tiles.keys():
		var t: Dictionary = tiles[k]
		if t.get("enclave", {}).is_empty():
			continue
		var cost := MatchEngine.effective_bribe_cost(view, ai_idx, t["enclave"]["bribe_cost"])
		if MatchEngine.can_afford(p["resources"], cost):
			var pos := HexMath.parse_key(k)
			for a in engine.state["armies"].values():
				if int(a["owner"]) == ai_idx and HexMath.distance(Vector2i(int(a["x"]), int(a["y"])), pos) <= 1:
					return {"type": "BRIBE_ENCLAVE", "target_key": k}

	# 5b. Execute Covert Operations (Assassinate / Sabotage / Spy) — supports free 0-Juice shadow_ledger!
	var free_cov_ok: bool = engine._player_has_ability(ai_idx, "shadow_ledger") and not bool(p.get("free_covert_used", false))
	if (free_cov_ok or int(p["resources"].get("juice", 0)) >= 1):
		var cov_act := _pick_covert_action(engine, ai_idx, enemy_idx, view)
		if not cov_act.is_empty():
			return cov_act

	# 5c. Active Defoliation: strip Canopy/Spore (+2 DEF cover & Mycelial spore_nexus regen!) under visible enemies!
	if int(p["resources"].get("juice", 0)) >= 1:
		var def_act := _pick_defoliate_action(engine, ai_idx, enemy_idx, detected)
		if not def_act.is_empty():
			return def_act

	# 5d. Proactive Tactical Smoke (Smoke Cover card or Artillery Smoke Shell vs R3+ threats / threatened Groves)
	var sm_pro := _pick_smoke_action(engine, ai_idx, enemy_idx, view, true)
	if not sm_pro.is_empty():
		return sm_pro

	# 6. Move & Fight with Doctrine-Aware Role Positioning!
	var doc := _detect_doctrine(engine, ai_idx)
	var enemies_by_key := {}
	var enemy_positions: Array[Vector2i] = []
	for enemy in detected.values():
		if int(enemy["owner"]) == enemy_idx:
			var pos := Vector2i(enemy["x"], enemy["y"])
			enemies_by_key[HexMath.key(pos)] = enemy
			enemy_positions.append(pos)
	var enemy_fac_positions: Array[Vector2i] = []
	for key in tiles:
		if int(tiles[key].get("facility", {}).get("owner", -1)) == enemy_idx:
			enemy_fac_positions.append(HexMath.parse_key(key))

	# 6A. Unload APC / Transport Chopper cargo onto free adjacent tiles near enemies or Resin Groves
	for aid_c in engine.state["armies"].keys():
		var car: Dictionary = engine.state["armies"][aid_c]
		if int(car["owner"]) != ai_idx or car.get("cargo", []).is_empty():
			continue
		var unload_hexes := engine.get_valid_unload_hexes(ai_idx, aid_c)
		if unload_hexes.is_empty():
			continue
		var best_uh := ""
		var best_usc := -999
		for uh in unload_hexes:
			var upos := HexMath.parse_key(uh)
			var ut: Dictionary = tiles[uh]
			var usc := 0
			if bool(ut["is_grove"]) and int(ut["owner"]) != ai_idx:
				usc += 60
			# Huge bonus if unloading onto a hex adjacent to an enemy unit/facility
			for nb in HexMath.neighbors(upos, int(engine.state["map"]["width"]), int(engine.state["map"]["height"])):
				var nk := HexMath.key(nb)
				var nt: Dictionary = tiles[nk]
				var has_e: bool = enemies_by_key.has(nk) or (not nt.get("facility", {}).is_empty() and int(nt["facility"].get("owner", -1)) == enemy_idx)
				if has_e:
					usc += 45
			if usc > best_usc:
				best_usc = usc
				best_uh = uh
		if best_uh != "" and best_usc >= 40:
			return {"type": "UNLOAD_CARGO", "army_id": aid_c, "cargo_index": 0, "target_key": best_uh}

	# 6C. Role-Aware Movement: Artillery/Snipers kite at R2-R3, Spies stage at R2 of facilities, Spore favors Canopy/Spore, Wetwork hunts Enclaves!
	for aid in engine.state["armies"].keys():
		var army: Dictionary = engine.state["armies"][aid]
		if int(army["owner"]) != ai_idx or bool(army.get("moved_this_round", false)) or bool(army.get("unloaded_this_round", false)) or str(army.get("committed_to", "")) != "":
			continue
		var reachable := engine.get_valid_move_hexes(ai_idx, aid, supplied)
		if reachable.is_empty():
			continue

		var cur_pos := Vector2i(int(army["x"]), int(army["y"]))
		var army_power := _army_strength(army)
		var best_target := ""
		var best_val := -9999.0
		# A good firing position is worth holding until Attacks. Occupying a
		# scoring grove or closing on the enemy HQ can still take precedence.
		var hold_value := 0.0
		if not engine.attack_targets(ai_idx, aid, view).is_empty():
			hold_value = 32.0
			if HexMath.distance(cur_pos, enemy_hq_pos) == 1:
				hold_value = 95.0
		var max_rng := MatchEngine.get_army_attack_range(army)
		var is_ranged_kiter := _is_ranged_kiter(army)
		var is_covert_scout: bool = _is_pure_covert_agent(army) or (army["units"].is_empty() and _army_has_any_ability(army, ["assassinate", "sabotage", "spy"]))
		var goal_pos := _pick_goal_for_army(view, ai_idx, army, army_power, cur_pos, enemy_hq_pos, enemies_by_key)

		var goal_distance := HexMath.distance(cur_pos, goal_pos)
		var cur_tile: Dictionary = tiles[HexMath.key(cur_pos)]
		var cur_has_my_fac: bool = cur_tile.get("facility", {}).get("owner", -1) == ai_idx
		for tk in reachable.keys():
			var tpos := HexMath.parse_key(tk)
			var tile: Dictionary = tiles[tk]
			var rinfo: Dictionary = reachable[tk]
			var score := float(goal_distance - HexMath.distance(tpos, goal_pos)) * 12.0

			# Stepping onto an unowned/enemy Resin Grove
			if bool(tile["is_grove"]) and int(tile["owner"]) != ai_idx:
				score += 24.0 if goal_pos == enemy_hq_pos else 45.0

			# Spore Nexus / Regen Doctrine: strongly value ending on Canopy or Spore tiles (+2 DEF + free regen!)
			var ter_t := str(tile.get("terrain", "clearing"))
			if bool(doc["is_spore_sustain"]) and (ter_t == "spore" or ter_t == "canopy"):
				score += 12.0

			# Opportunistic Enclave Bribe positioning (all factions when affordable; stronger priority for Wetwork/Bribe Master)
			if not is_ranged_kiter:
				for nb_b in HexMath.neighbors(tpos, int(engine.state["map"]["width"]), int(engine.state["map"]["height"])):
					var nt_b: Dictionary = tiles[HexMath.key(nb_b)]
					if not nt_b.get("enclave", {}).is_empty():
						var bcost := MatchEngine.effective_bribe_cost(view, ai_idx, nt_b["enclave"]["bribe_cost"])
						if MatchEngine.can_afford(p["resources"], bcost):
							score += (34.0 if bool(doc["is_wetwork"]) else 24.0)
							break

			# Role-specific range positioning!
			var adj_to_enemy := false
			if is_covert_scout:
				# Pure spies/saboteurs stay at range 2 of enemy facilities/heroes and AVOID adjacent melee!
				var in_cov_rng := false
				for fp in enemy_fac_positions:
					var fd := HexMath.distance(tpos, fp)
					if fd == 2:
						score += 36.0
						in_cov_rng = true
					elif fd == 1:
						score += 14.0
						in_cov_rng = true
				for ep in enemy_positions:
					var ed := HexMath.distance(tpos, ep)
					if ed == 1:
						score -= 22.0
					elif ed == 2 and not in_cov_rng:
						score += 18.0
			elif is_ranged_kiter:
				# Artillery (R3) & Glass Snipers (R2, HP<=3) park at range 2..max_rng behind frontline screens!
				var best_e_dist := 99
				for ep in enemy_positions:
					best_e_dist = mini(best_e_dist, HexMath.distance(tpos, ep))
				for fp in enemy_fac_positions:
					best_e_dist = mini(best_e_dist, HexMath.distance(tpos, fp))
				if best_e_dist >= 2 and best_e_dist <= max_rng:
					score += 34.0
					adj_to_enemy = true
				elif best_e_dist == 1:
					score -= 26.0
			else:
				# Frontline melee / armor / APCs move ADJACENT to enemy HQ / enemy armies to STAGE_ATTACK!
				for nb_e in HexMath.neighbors(tpos, int(engine.state["map"]["width"]), int(engine.state["map"]["height"])):
					var nk_e := HexMath.key(nb_e)
					var nt_e: Dictionary = tiles[nk_e]
					var ef_nb: bool = not nt_e.get("facility", {}).is_empty() and int(nt_e["facility"].get("owner", -1)) == enemy_idx
					if ef_nb and str(nt_e["facility"].get("card_type", "")) == "hq":
						score += 48.0
						adj_to_enemy = true
					elif enemies_by_key.has(nk_e):
						score += 22.0 + (12.0 if not army.get("cargo", []).is_empty() else 0.0)
						adj_to_enemy = true
					elif ef_nb:
						score += 26.0
						adj_to_enemy = true

			# Don't abandon an unfortified Grove we're extracting VP from unless moving into attack position!
			if bool(cur_tile["is_grove"]) and not cur_has_my_fac and not adj_to_enemy:
				score -= (14.0 if goal_pos == enemy_hq_pos else 36.0)

			# Hero attachment is great; embarking into a forward APC is good when far from goal
			if bool(rinfo.get("attach_hero", false)):
				score += 20.0
			elif bool(rinfo.get("embark", false)):
				score += (14.0 if goal_distance >= 3 else -25.0)

			if score > best_val:
				best_val = score
				best_target = tk

		if best_target != "" and best_val > 2.0 + hold_value:
			return {"type": "MOVE_ARMY", "army_id": aid, "target_key": best_target}

	# Disengaged operatives may re-cloak if they have no shot to take.
	for aid_s in engine.state["armies"].keys():
		var ar_s: Dictionary = engine.state["armies"][aid_s]
		if int(ar_s["owner"]) != ai_idx:
			continue
		if MatchEngine.can_army_enter_stealth(engine.state, ai_idx, ar_s) and _army_has_any_ability(ar_s, ["stealth_strike", "assassinate", "sabotage", "spy"]) and engine.attack_targets(ai_idx, aid_s, view).is_empty():
			return {"type": "TOGGLE_STEALTH", "army_id": aid_s}

	# Screen threatened positions with otherwise idle batteries.
	var sm_act := _pick_smoke_action(engine, ai_idx, enemy_idx, view, false)
	if not sm_act.is_empty():
		return sm_act

	# 7. Develop a Tactic/Event card if we have a War College, Bastion HQ (tactic_supply), or Tactician Hero + spare Resin
	if not p.get("developed_this_round", false) and int(p.resources.resin) >= 2 * MatchEngine.development_cost(p) and p.hand.size() < int(view.players[ai_idx].hand_limit):
		if MatchEngine.has_tactic_doctrine(engine.state, ai_idx) and MatchEngine.next_card_index(p.deck, ["tactic", "event"]) >= 0:
			return {"type": "DEVELOP_TACTIC"}

	# 8. Refill a light hand.
	if can_draw:
		return {"type": "DRAW_CARD"}

	return {"type": "PASS"}


static func _choose_attack(engine: MatchEngine, ai_idx: int, view: Dictionary) -> Dictionary:
	# Re-score the current visible board after every opposing order. Silos can
	# remove a target immediately, while committed armies fight after both pass.
	var orders: Array[Dictionary] = []
	OrderOptions.collect(engine, view, ai_idx, orders)
	var contacts := {}
	for army in view.armies.values():
		if int(army.owner) != ai_idx:
			contacts[HexMath.key(Vector2i(army.x, army.y))] = army
	var flanks := {}
	for battle in view.contested_battles:
		if int(battle.attacker_idx) == ai_idx:
			flanks[battle.target_key] = true
	var best := {"type": "PASS"}
	var high := 5.0
	for order in orders:
		if order.type == "PASS":
			continue
		var key: String = order.target_key
		var tile: Dictionary = view.map.tiles[key]
		var enemy: Dictionary = contacts.get(key, {})
		var facility: Dictionary = tile.facility
		var hq: bool = facility.get("card_type") == "hq" and facility.get("owner") != ai_idx
		var score := 180.0 if hq else 0.0
		if tile.is_grove and tile.owner != ai_idx:
			score += 35.0
		if order.type == "SILO_BOMBARD":
			score += 90.0
			if not enemy.is_empty() and _army_strength(enemy) <= 4:
				score += 25.0
		else:
			var army: Dictionary = view.armies[order.army_id]
			if _is_pure_covert_agent(army):
				continue
			if flanks.has(key):
				score += 65.0
			var strength := _army_strength(army)
			var siege := _army_has_any_ability(army, ["siege", "artillery_barrage"])
			if not enemy.is_empty():
				var dist := HexMath.distance(Vector2i(army.x, army.y), HexMath.parse_key(key))
				var safe := MatchEngine.defender_is_outranged(enemy, facility, {}, dist, MatchEngine.is_flying_army(army))
				if safe:
					score += 68.0
				elif strength + 3 >= _army_strength(enemy) or flanks.has(key):
					score += 50.0
				else:
					score -= 15.0
				if siege and _army_has_any_ability(enemy, ["heavy_armor"]):
					score += 32.0
				if MatchEngine.is_flying_army(enemy) and _army_has_any_ability(army, ["anti_air"]):
					score += 28.0
			elif not facility.is_empty():
				score += 80.0 if siege else 55.0
			elif not tile.enclave.is_empty():
				var cost := MatchEngine.effective_bribe_cost(view, ai_idx, tile.enclave.bribe_cost)
				score += 30.0 if strength >= 7 and not MatchEngine.can_afford(view.players[ai_idx].resources, cost) else -15.0
		if score > high:
			high = score
			best = order
	return best


static func _pick_covert_action(engine: MatchEngine, ai_idx: int, enemy_idx: int, view: Dictionary) -> Dictionary:
	# Covert operations, like attacks, remain legal after a march.
	var tiles: Dictionary = view["map"]["tiles"]
	var spy_active: bool = int(engine.state["players"][ai_idx].get("spy_intel_rounds", 0)) > 0

	for aid in view["armies"].keys():
		var army: Dictionary = view["armies"][aid]
		if int(army["owner"]) != ai_idx or army.get("utility_used", false):
			continue
		var apos := Vector2i(int(army["x"]), int(army["y"]))

		# Priority 1: Assassinate visible enemy Hero within range 2
		if engine._best_ability_stat(army, "assassinate", "stealth") > 0:
			for eaid in view["armies"].keys():
				var ea: Dictionary = view["armies"][eaid]
				if int(ea["owner"]) != enemy_idx or ea.get("hero", {}).is_empty():
					continue
				var epos := Vector2i(int(ea["x"]), int(ea["y"]))
				if HexMath.distance(apos, epos) <= 2:
					return {"type": "COVERT_OP", "army_id": aid, "op": "assassinate", "target_key": HexMath.key(epos)}

		# Priority 2: Sabotage spotted non-HQ enemy Facility within range 2
		if engine._best_ability_stat(army, "sabotage", "stealth") > 0:
			for k in tiles.keys():
				var fac: Dictionary = tiles[k].get("facility", {})
				if fac.is_empty() or int(fac.get("owner", -1)) != enemy_idx or str(fac.get("card_type", "")) == "hq":
					continue
				if int(fac.get("disabled_rounds", 0)) > 0:
					continue
				if HexMath.distance(apos, HexMath.parse_key(k)) <= 2:
					return {"type": "COVERT_OP", "army_id": aid, "op": "sabotage", "target_key": k}

		# Priority 3: Spy on spotted enemy Facility / explored HQ if wiretap isn't already running
		if not spy_active and engine._best_ability_stat(army, "spy", "stealth") > 0:
			for k in tiles.keys():
				var fac: Dictionary = tiles[k].get("facility", {})
				if fac.is_empty() or int(fac.get("owner", -1)) != enemy_idx:
					continue
				if HexMath.distance(apos, HexMath.parse_key(k)) <= 2:
					return {"type": "COVERT_OP", "army_id": aid, "op": "spy", "target_key": k}

	return {}


static func _pick_goal_for_army(view: Dictionary, ai_idx: int, army: Dictionary, army_power: int, from_pos: Vector2i, enemy_hq: Vector2i, enemies_by_key: Dictionary) -> Vector2i:
	var tiles: Dictionary = view["map"]["tiles"]
	var my_hq := HexMath.parse_key(str(view["players"][ai_idx]["hq_key"]))
	var enemy_idx := 1 - ai_idx

	# Home HQ Emergency Defense: if hostile forces breach inner perimeter (dist <= 2), nearby armies intercept!
	var hq_threat_pos := Vector2i(-1, -1)
	var min_threat_d := 99
	for ea in view["armies"].values():
		if int(ea["owner"]) != enemy_idx:
			continue
		var ep := Vector2i(int(ea["x"]), int(ea["y"]))
		var td := HexMath.distance(ep, my_hq)
		if td <= 2 and td < min_threat_d:
			min_threat_d = td
			hq_threat_pos = ep
	if hq_threat_pos.x >= 0 and HexMath.distance(from_pos, my_hq) <= 3:
		return hq_threat_pos if HexMath.distance(from_pos, hq_threat_pos) <= 2 else my_hq

	var my_groves := 0
	for t in tiles.values():
		if bool(t["is_grove"]) and int(t["owner"]) == ai_idx:
			my_groves += 1

	var my_vp := int(view["players"][ai_idx]["vp"])
	var en_vp := int(view["players"][enemy_idx]["vp"])
	var rnd := int(view["round"])
	var has_t3 := _army_has_tier3(army)
	var has_siege := _army_has_siege(army)
	var dist_hq := HexMath.distance(from_pos, enemy_hq)
	var ehq_fac: Dictionary = tiles.get(HexMath.key(enemy_hq), {}).get("facility", {})
	var ehq_wounded: bool = (not ehq_fac.is_empty()) and int(ehq_fac.get("hp", 6)) < int(ehq_fac.get("max_hp", 6))

	# Heavy Siege Spearhead: push straight for Enemy HQ Decapitation when:
	#   - Enemy HQ is already breached/wounded
	#   - Fielding Tier III Apex or Siege/Breakthrough spearhead from mid-game onward
	#   - Holding >=3 Groves (majority!) with a strong 1UPT strike unit (power >= 15), close to HQ, or trailing on VP!
	if (ehq_wounded and army_power >= 11) \
		or ((has_t3 or has_siege) and army_power >= 14 and rnd >= 4) \
		or (army_power >= 15 and my_groves >= 3) \
		or (dist_hq <= 4 and army_power >= 13) \
		or (rnd >= 6 and en_vp >= my_vp + 3 and army_power >= 13):
		return enemy_hq

	# Flying / Deep Stealth / Fast Flankers actively hunt lightly-defended enemy back Groves to break stalemates & reverse breakthroughs!
	var is_raider: bool = MatchEngine.is_flying_army(army)
	if not is_raider:
		for u_r in army.get("units", []):
			if str(u_r.get("subtype", "")) in ["recon", "spy"] or int(u_r.get("stealth", 0)) >= 3 or int(u_r.get("move", 1)) >= 3:
				is_raider = true
				break

	var best_grove := enemy_hq
	var best_sc := -9999.0
	for k in tiles.keys():
		var t: Dictionary = tiles[k]
		if bool(t["is_grove"]) and int(t["owner"]) != ai_idx:
			var gp := HexMath.parse_key(k)
			var d := HexMath.distance(from_pos, gp)
			var gsc := -float(d) * 10.0
			var garrison: Dictionary = enemies_by_key.get(k, {})
			var g_enemy_owned: bool = int(t["owner"]) == enemy_idx
			if g_enemy_owned:
				# Flipping an enemy Grove is a 2-Grove Majority swing!
				gsc += 18.0
			if is_raider:
				if garrison.is_empty():
					# Ungarrisoned or Collector-only back Grove -> prime raid target for Air / Flankers!
					gsc += 26.0
				elif _army_strength(garrison) <= army_power + 2:
					gsc += 12.0
				else:
					gsc -= 14.0
			if gsc > best_sc:
				best_sc = gsc
				best_grove = gp
	return best_grove


static func _choose_spawn_hex_for_card(
	engine: MatchEngine,
	ai_idx: int,
	card: Dictionary,
	base_spawn_hex: String,
	hq_pos: Vector2i,
	plan: MatchEngine.DeploymentPlan,
	view: Dictionary
) -> String:
	var drops := MatchEngine.orbital_drop_targets(view, ai_idx, card)
	var modes := MatchEngine.troop_deployment_modes(engine.state, ai_idx, card, plan, drops)
	if modes.is_empty():
		return ""

	# Prefer special routes that take a grove or put a raider inside an
	# unguarded battery's minimum range. Only score visible contacts.
	var board: Dictionary = view["map"]
	var width := int(board["width"])
	var height := int(board["height"])
	if not drops.is_empty() or modes.values().any(func(mode): return mode in MatchEngine.FORWARD_MODES):
		var mid := Vector2i(width / 2, height / 2)
		var best_drop := ""
		var best_drop_sc := -999
		var contacts := MatchEngine.build_visible_armies_by_key(view.armies)
		for k in modes:
			if not (drops.has(k) and modes[k] == "new") and modes[k] not in MatchEngine.FORWARD_MODES:
				continue
			var t: Dictionary = board["tiles"][k]
			var pos := HexMath.parse_key(k)
			var sc := -HexMath.distance(pos, mid) * 3
			if bool(t["is_grove"]) and int(t["owner"]) != ai_idx:
				sc += 40
			for neighbor in HexMath.neighbors(pos, width, height):
				var key := HexMath.key(neighbor)
				var contact: Dictionary = contacts.get(key, {})
				if contact.get("owner", -1) == 1 - ai_idx and MatchEngine.get_army_indirect_range(contact) > 0:
					if MatchEngine.defender_is_outranged(contact, board.tiles[key].facility, {}, 1, MatchEngine.is_flying_entity(card)):
						sc += 45
						break
			if sc > best_drop_sc:
				best_drop_sc = sc
				best_drop = k
		if best_drop != "":
			return best_drop

	# Prioritize supplied transports, the preferred base, HQ and their neighbors.
	var candidates: Array[String] = [base_spawn_hex]
	if MatchEngine.is_troop_card(card):
		for army in view["armies"].values():
			if int(army["owner"]) == ai_idx and MatchEngine.get_cargo_free_slots(army) > 0:
				var key := HexMath.key(Vector2i(int(army["x"]), int(army["y"])))
				if plan.supplied.has(key) and not candidates.has(key):
					candidates.push_front(key)
	candidates.append(HexMath.key(hq_pos))
	# Try the hex facing the front first on either side. Reflect east/west
	# only, preserving the same preference for the upper row in a tie.
	var order := [3, 2, 1, 0, 5, 4] if hq_pos.x > width / 2 else [0, 1, 2, 3, 4, 5]
	for origin: Vector2i in [HexMath.parse_key(base_spawn_hex), hq_pos]:
		var dirs: Array = HexMath.ODD_ROW_DIRS if origin.y & 1 else HexMath.EVEN_ROW_DIRS
		for direction in order:
			candidates.append(HexMath.key(origin + dirs[direction]))
	for key in candidates:
		if modes.has(key):
			return key
	# Other active outposts can still reinforce when the preferred sites are full.
	return str(modes.keys()[0])


static func _army_has_tier3(army: Dictionary) -> bool:
	for u in army.get("units", []):
		if int(u.get("tier", 1)) >= 3:
			return true
	return false


static func _army_has_siege(army: Dictionary) -> bool:
	for u in army.get("units", []):
		var uabs: Array = u.get("abilities", [])
		if uabs.has("siege") or uabs.has("breakthrough"):
			return true
	if not army.get("hero", {}).is_empty():
		var habs: Array = army["hero"].get("abilities", [])
		if habs.has("siege") or habs.has("breakthrough"):
			return true
	return false


static func _find_best_collector_tile(engine: MatchEngine, ai_idx: int, supplied: Dictionary) -> String:
	var tiles: Dictionary = engine.state["map"]["tiles"]
	var best := ""
	var best_y := -1
	for k in supplied.keys():
		var t: Dictionary = tiles[k]
		if t.get("resource", {}).is_empty() or not t.get("facility", {}).is_empty() or not t.get("enclave", {}).is_empty():
			continue
		if engine._find_army_at(k, 1 - ai_idx) != "":
			continue
		var yd := int(t["resource"].get("yield", 1)) + (3 if bool(t["is_grove"]) else 0)
		if yd > best_y:
			best_y = yd
			best = k
	return best


static func _find_support_facility_tile(engine: MatchEngine, ai_idx: int, supplied: Dictionary, hq_pos: Vector2i) -> String:
	var tiles: Dictionary = engine.state["map"]["tiles"]
	var best := ""
	var best_d := 999
	for k in supplied.keys():
		var t: Dictionary = tiles[k]
		if not t.get("facility", {}).is_empty() or not t.get("enclave", {}).is_empty() or not t.get("resource", {}).is_empty():
			continue
		if engine._find_army_at(k, 1 - ai_idx) != "":
			continue
		var d := HexMath.distance(HexMath.parse_key(k), hq_pos)
		if d >= 1 and d < best_d:
			best_d = d
			best = k
	return best


static func _find_forward_firebase_tile(engine: MatchEngine, ai_idx: int, enemy_hq: Vector2i) -> String:
	# FOBs / Firebases can ONLY be placed on an open hex 1 hex away from an advanced friendly unit (2+ hexes from HQ)!
	var tiles: Dictionary = engine.state["map"]["tiles"]
	var mid := Vector2i(int(engine.state["map"]["width"]) / 2, int(engine.state["map"]["height"]) / 2)
	var existing_fwd := _count_facilities(engine, ai_idx, "firebase") + _count_facilities(engine, ai_idx, "outpost")
	var anchor := enemy_hq if existing_fwd >= 1 else mid
	var best := ""
	var best_d := 999
	for k in tiles.keys():
		if not MatchEngine.is_valid_fob_hex_in_state(engine.state, ai_idx, k):
			continue
		var d := HexMath.distance(HexMath.parse_key(k), anchor)
		if d < best_d:
			best_d = d
			best = k
	return best


static func _find_forward_support_tile(engine: MatchEngine, ai_idx: int, supplied: Dictionary) -> String:
	var tiles: Dictionary = engine.state["map"]["tiles"]
	var mid := Vector2i(int(engine.state["map"]["width"]) / 2, int(engine.state["map"]["height"]) / 2)
	var hq_pos := HexMath.parse_key(str(engine.state["players"][ai_idx]["hq_key"]))
	var best := ""
	var best_d := 999
	for k in supplied.keys():
		var t: Dictionary = tiles[k]
		if not t.get("facility", {}).is_empty() or not t.get("enclave", {}).is_empty():
			continue
		if engine._find_army_at(k, 1 - ai_idx) != "":
			continue
		var pos := HexMath.parse_key(k)
		if HexMath.distance(pos, hq_pos) < 2:
			continue
		var d := HexMath.distance(pos, mid)
		if d < best_d:
			best_d = d
			best = k
	return best


static func _pick_best_spawn_hex(view: Dictionary, ai_idx: int, enemy_hq: Vector2i) -> String:
	var tiles: Dictionary = view["map"]["tiles"]
	var hq_k := str(view["players"][ai_idx]["hq_key"])
	var my_hq := HexMath.parse_key(hq_k)
	var enemy_idx := 1 - ai_idx
	# If enemy armies breach our HQ inner perimeter (dist <= 2) and our HQ garrison is light/absent, defend HQ first!
	var hq_threatened := false
	for ea in view["armies"].values():
		if int(ea["owner"]) == enemy_idx and HexMath.distance(Vector2i(int(ea["x"]), int(ea["y"])), my_hq) <= 2:
			hq_threatened = true
			break
	if hq_threatened:
		if not MatchEngine.build_visible_armies_by_key(view["armies"]).has(hq_k):
			return hq_k

	var best := hq_k
	var best_d := HexMath.distance(my_hq, enemy_hq)
	for k in tiles.keys():
		var fac: Dictionary = tiles[k].get("facility", {})
		if int(fac.get("owner", -1)) == ai_idx and MatchEngine._is_spawn_facility(fac):
			var d := HexMath.distance(HexMath.parse_key(k), enemy_hq)
			if d < best_d:
				best_d = d
				best = k
	return best


static func _equipment_target(view: Dictionary, ai_idx: int, card: Dictionary) -> String:
	var best_id := ""
	var best_pow := -1000
	var traits: Array = card.bonuses.get("abilities", [])
	for aid in view.armies:
		var a: Dictionary = view.armies[aid]
		if a.owner != ai_idx:
			continue
		var host := MatchEngine.tech_recipient(a)
		if host.is_empty():
			continue
		var pw := _army_strength(a)
		if MatchEngine.tech_spy_inactive(host, card):
			pw -= 30
		if traits.has("pavise") or traits.has("ablative"):
			if _army_has_any_ability(a, ["pavise", "ablative"]):
				pw -= 30
			elif MatchEngine.get_army_attack_range(a) <= 2 and not MatchEngine.is_flying_army(a):
				pw += 18
		if pw > best_pow:
			best_pow = pw
			best_id = aid
	return best_id


static func _army_strength(army: Dictionary) -> int:
	var s := 0
	for u in army["units"]:
		s += int(u.get("attack", 2)) * 2 + int(u.get("defense", 2)) * 2 + int(u.get("hp", 2))
		if int(u.get("tier", 1)) >= 3:
			s += 6
	if not army["hero"].is_empty():
		s += int(army["hero"].get("attack", 2)) * 2 + int(army["hero"].get("fate", 2)) * 2
	return s


static func _count_facilities(engine: MatchEngine, ai_idx: int, kind: String) -> int:
	var cnt := 0
	for t in engine.state["map"]["tiles"].values():
		var fac: Dictionary = t.get("facility", {})
		if not fac.is_empty() and int(fac.get("owner", -1)) == ai_idx and str(fac.get("facility_kind", "")) == kind:
			cnt += 1
	return cnt


static func _detect_doctrine(engine: MatchEngine, ai_idx: int) -> Dictionary:
	var p: Dictionary = engine.state["players"][ai_idx]
	var hq_f: Dictionary = engine.state["map"]["tiles"].get(str(p.get("hq_key", "")), {}).get("facility", {})
	var hq_abs: Array = hq_f.get("abilities", [])
	return {
		"is_drop_tempo": hq_abs.has("orbital_drop_doctrine") or engine._player_has_facility_kind(ai_idx, "airbase"),
		"is_air_blitz": hq_abs.has("river_mastery"),
		"is_spore_sustain": hq_abs.has("spore_nexus") or hq_abs.has("spore_harvest"),
		"is_wetwork": hq_abs.has("bribe_master") or hq_abs.has("shadow_ledger") or str(p.get("primary_faction", "")) == "kuronoir",
	}


static func _enemy_uses_drop_pods(view: Dictionary, enemy_idx: int) -> bool:
	var ep: Dictionary = view["players"][enemy_idx]
	var key := HexMath.key(FogOfWar.estimated_enemy_hq(view, 1 - enemy_idx))
	var ehq: Dictionary = view["map"]["tiles"].get(key, {}).get("facility", {})
	if ehq.get("abilities", []).has("orbital_drop_doctrine"):
		return true
	if str(ep.get("primary_faction", "")) == "solari":
		return true
	for a in view["armies"].values():
		if int(a["owner"]) == enemy_idx and _army_has_any_ability(a, ["drop_pod"]):
			return true
	return false


static func _enemy_uses_airlift(view: Dictionary, enemy_idx: int) -> bool:
	var ep: Dictionary = view["players"][enemy_idx]
	if str(ep.get("primary_faction", "")) == "riverine":
		return true
	var air_cnt := 0
	for a in view["armies"].values():
		if int(a["owner"]) == enemy_idx and MatchEngine.is_flying_army(a):
			air_cnt += 1
	return air_cnt >= 2


static func _has_eligible_salvage(engine: MatchEngine, ai_idx: int, etype: String) -> bool:
	var want_hero := (etype == "salvage_hero")
	var search_ps: Array[int] = [ai_idx]
	if etype == "reanimate_husk":
		search_ps.append(1 - ai_idx)
	for sp in search_ps:
		for dc in engine.state["players"][sp]["discard"]:
			var dct := str(dc.get("card_type", ""))
			if (want_hero and dct == "hero") or (not want_hero and dct == "unit"):
				return true
	return false


static func _pick_defoliate_action(engine: MatchEngine, ai_idx: int, enemy_idx: int, detected: Dictionary) -> Dictionary:
	var tiles: Dictionary = engine.state["map"]["tiles"]
	for aid in engine.state["armies"].keys():
		var army: Dictionary = engine.state["armies"][aid]
		if int(army["owner"]) != ai_idx or army.get("utility_used", false) or engine._best_ability_stat(army, "defoliate", "attack") <= 0:
			continue
		var apos := Vector2i(int(army["x"]), int(army["y"]))
		for eaid in detected.keys():
			if not engine.state["armies"].has(eaid):
				continue
			var ea: Dictionary = engine.state["armies"][eaid]
			if int(ea["owner"]) != enemy_idx:
				continue
			var epos := Vector2i(int(ea["x"]), int(ea["y"]))
			if HexMath.distance(apos, epos) <= 2:
				var ek := HexMath.key(epos)
				var ter := str(tiles[ek].get("terrain", ""))
				if ter == "canopy" or ter == "spore":
					return {"type": "DEFOLIATE_HEX", "army_id": aid, "target_key": ek}
	return {}


static func _pick_smoke_action(engine: MatchEngine, ai_idx: int, enemy_idx: int, view: Dictionary, proactive: bool) -> Dictionary:
	# Restrained tactical smoke:
	# - Mode A (Smoke Cover card): proactively shield a Grove defender under heavy ranged threat (2+ ranged enemies or R3+ sniper/artillery)
	#   or blind an exposed enemy R4+ sniper/artillery nest threatening our units.
	# - Mode B (Artillery Smoke Shell): blind an enemy R3+ sniper/artillery nest threatening our VP holder (proactive),
	#   or screen a threatened VP defender if the battery has no better HE shot left (fallback).
	var tiles: Dictionary = engine.state["map"]["tiles"]
	var p: Dictionary = engine.state["players"][ai_idx]
	var detected: Dictionary = view["armies"]
	var vis_tiles: Dictionary = view["visible_keys"]

	# Pre-collect spotted enemy ranged units (Range 2+)
	var enemy_ranged: Array = []
	for eaid in detected.keys():
		if not engine.state["armies"].has(eaid):
			continue
		var ea: Dictionary = engine.state["armies"][eaid]
		if int(ea["owner"]) != enemy_idx:
			continue
		var er := MatchEngine.get_army_attack_range(ea)
		if er >= 2:
			enemy_ranged.append({"army": ea, "pos": Vector2i(int(ea["x"]), int(ea["y"])), "range": er})
	if enemy_ranged.is_empty():
		return {}

	# Find friendly Grove defenders currently under ranged fire (and count threats)
	var threatened_groves: Array = []
	for faid in engine.state["armies"].keys():
		var fa: Dictionary = engine.state["armies"][faid]
		if int(fa["owner"]) != ai_idx or MatchEngine.get_army_attack_range(fa) > 2:
			continue
		var fpos := Vector2i(int(fa["x"]), int(fa["y"]))
		var fk := HexMath.key(fpos)
		if not bool(tiles[fk].get("is_grove", false)) or MatchEngine.is_tile_smoked(tiles[fk]):
			continue
		var threats := 0
		var has_long := false
		for er_info in enemy_ranged:
			var d_e := HexMath.distance(fpos, er_info["pos"])
			if d_e >= 2 and d_e <= int(er_info["range"]):
				threats += 1
				if int(er_info["range"]) >= 3:
					has_long = true
		if threats >= 1:
			threatened_groves.append({"key": fk, "pos": fpos, "threats": threats, "has_long": has_long})

	# Find high-value enemy Range 3+ sniper/artillery nests threatening our forces
	var long_nests: Array = []
	for er_info in enemy_ranged:
		if int(er_info["range"]) < 3:
			continue
		var epos: Vector2i = er_info["pos"]
		var ek := HexMath.key(epos)
		if MatchEngine.is_tile_smoked(tiles[ek]):
			continue
		long_nests.append({"key": ek, "pos": epos, "range": int(er_info["range"])})

	# 1. Dual-use Smoke Cover Card (card resource cost): play proactively on high-threat VP Grove or R4+ nest!
	if proactive:
		for ci in range(p["hand"].size()):
			var c: Dictionary = p["hand"][ci]
			if not MatchEngine.is_smoke_cover_card(c):
				continue
			if not MatchEngine.can_afford(p["resources"], c.get("cost", {})):
				continue
			for tg in threatened_groves:
				var tk_g: String = str(tg["key"])
				if (int(tg["threats"]) >= 2 or bool(tg["has_long"])) and (vis_tiles.has(tk_g) or p["explored"].has(tk_g)):
					return {"type": "SMOKE_HEX", "card_index": ci, "target_key": tk_g}
			for ln in long_nests:
				var tk_n: String = str(ln["key"])
				if int(ln["range"]) >= 4 and (vis_tiles.has(tk_n) or p["explored"].has(tk_n)):
					return {"type": "SMOKE_HEX", "card_index": ci, "target_key": tk_n}

	# 2. Artillery / Mortar Smoke Shell (no Juice, mutually exclusive with firing HE this round)
	for aid in engine.state["armies"].keys():
		var army: Dictionary = engine.state["armies"][aid]
		if int(army["owner"]) != ai_idx or not MatchEngine.army_can_smoke(army):
			continue
		if str(army.get("committed_to", "")) != "" or bool(army.get("smoked_this_round", false)):
			continue
		var apos := Vector2i(int(army["x"]), int(army["y"]))
		var sm_rng := MatchEngine.get_army_attack_range(army)
		# Proactive mode: only trade away HE when shielding a heavily threatened VP Grove (2+ threats or R3+ sniper/arty)
		# OR blinding an enemy R3+ battery while our own HE has no easy target!
		var he_tgts := engine.attack_targets(ai_idx, aid, view)
		if proactive:
			for tg in threatened_groves:
				if int(tg["threats"]) >= 2 or (bool(tg["has_long"]) and he_tgts.is_empty()):
					var dist_g := HexMath.distance(apos, tg["pos"])
					if dist_g >= 1 and dist_g <= sm_rng:
						return {"type": "SMOKE_HEX", "army_id": aid, "target_key": str(tg["key"])}
			if he_tgts.is_empty():
				for ln in long_nests:
					var dist_n := HexMath.distance(apos, ln["pos"])
					if dist_n >= 1 and dist_n <= sm_rng:
						return {"type": "SMOKE_HEX", "army_id": aid, "target_key": str(ln["key"])}
		elif he_tgts.is_empty():
			for ln in long_nests:
				var dist_n2 := HexMath.distance(apos, ln["pos"])
				if dist_n2 >= 1 and dist_n2 <= sm_rng:
					return {"type": "SMOKE_HEX", "army_id": aid, "target_key": str(ln["key"])}
			for tg in threatened_groves:
				var dist_g2 := HexMath.distance(apos, tg["pos"])
				if dist_g2 >= 1 and dist_g2 <= sm_rng:
					return {"type": "SMOKE_HEX", "army_id": aid, "target_key": str(tg["key"])}
	return {}


static func _army_has_any_ability(army: Dictionary, wanted: Array) -> bool:
	for ability in wanted:
		if MatchEngine._army_has_ability_static(army, ability):
			return true
	return false


static func _is_ranged_kiter(army: Dictionary) -> bool:
	var units: Array = army.get("units", [])
	if units.is_empty():
		return false
	var u: Dictionary = units[0]
	var rng_v := int(u.get("range", 1))
	if rng_v >= 3 or str(u.get("subtype", "")) == "artillery":
		return true
	return rng_v == 2 and u.get("abilities", []).has("sniper") and int(u.get("hp", 3)) <= 3


static func _is_pure_covert_agent(army: Dictionary) -> bool:
	if not army.get("hero", {}).is_empty():
		return false
	var units: Array = army.get("units", [])
	if units.size() != 1:
		return false
	var u: Dictionary = units[0]
	return int(u.get("attack", 2)) <= 1 and (u.get("abilities", []).has("spy") or u.get("abilities", []).has("sabotage"))
