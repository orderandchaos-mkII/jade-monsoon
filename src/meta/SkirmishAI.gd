class_name SkirmishAI
extends RefCounted

## Tactical solo opponent AI that operates strictly via MatchEngine actions.


static func choose_initiative_bid(engine: MatchEngine, ai_idx: int) -> Dictionary:
	var p: Dictionary = engine.state["players"][ai_idx]
	var res: Dictionary = p["resources"]
	var total_res := int(res["manpower"]) + int(res["alloy"]) + int(res["juice"]) + int(res["resin"])

	# Measure how much each resource is actually needed by current hand cards
	var hand_need := {"manpower": 0, "alloy": 0, "juice": 0, "resin": 0}
	for c in p["hand"]:
		var cc: Dictionary = c.get("cost", {})
		for rk in ["manpower", "alloy", "juice", "resin"]:
			hand_need[rk] = int(hand_need[rk]) + int(cc.get(rk, 0))

	# Count truly surplus resources (e.g. Rusted Chorus stockpiling excess Manpower!)
	var surplus_total := 0
	for rk in ["manpower", "alloy", "juice", "resin"]:
		var spare: int = maxi(0, int(res[rk]) - maxi(2, int(hand_need[rk])))
		surplus_total += spare

	var extra_want := 0
	if surplus_total >= 4 or total_res >= 22:
		extra_want = 3
	elif surplus_total >= 2 or total_res >= 15:
		extra_want = 2
	elif total_res >= 10:
		extra_want = 1

	# Dual/Tri factions start at 3 base dice vs Mono's 4; spend surplus aggressively to contest 10 AP!
	var base_dice := 4 if p["factions"].size() == 1 else 3
	if base_dice == 3 and surplus_total >= 1 and extra_want < 3:
		extra_want += 1

	var bid := {"manpower": 0, "alloy": 0, "juice": 0, "resin": 0}
	extra_want = mini(extra_want, MatchEngine.MAX_INITIATIVE_DICE - base_dice)
	for _i in range(extra_want):
		var best_k := ""
		var best_score := -999
		for rk in ["manpower", "alloy", "juice", "resin"]:
			var avail := int(res[rk]) - int(bid[rk])
			if avail <= 2:
				continue
			# Strongly prefer bidding surplus resources not needed by hand (and spare Resin last)
			var sc := avail * 3 - int(hand_need[rk]) * 2 - (3 if rk == "resin" else 0)
			if sc > best_score:
				best_score = sc
				best_k = rk
		if best_k != "":
			bid[best_k] = int(bid[best_k]) + 1
	return {"type": "BID_INITIATIVE", "bid": bid}


static func choose_next_battle(engine: MatchEngine, ai_idx: int) -> Dictionary:
	var battles: Array = engine.state.get("contested_battles", [])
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
	var stack: Array = combat.get("stack", [])

	# 1. Counter-ECM if opponent just placed an uncountered card on top of the Stack!
	var enemy_on_stack := false
	for i in range(stack.size() - 1, -1, -1):
		var it: Dictionary = stack[i]
		if str(it.get("kind", "")) == "card" and not bool(it.get("countered", false)):
			if str(it.get("side", "")) != side:
				enemy_on_stack = true
			break
	if enemy_on_stack:
		for i in range(p["hand"].size()):
			var c: Dictionary = p["hand"][i]
			if str(c.get("timing", "")) == "counter" and CombatResolver.is_card_playable_in_combat(c, combat, p["resources"]):
				return {"type": "COMBAT_RESPONSE", "choice": "card", "card_index": i}

	# 2. Pre-Combat Window: Drop Flash Reinforcements, Supply Drops, or Pre-Combat Events!
	if stage == "pre_combat":
		for i in range(p["hand"].size()):
			var c: Dictionary = p["hand"][i]
			if str(c.get("timing", "")) == "counter":
				continue
			if CombatResolver.is_card_playable_in_combat(c, combat, p["resources"]):
				var et := str(c.get("effect", {}).get("type", ""))
				if et in ["reinforce_squad", "supply_drop", "defoliate_barrage", "add_defense_and_cancel", "sniper_strike", "terraform_combat", "bounty_on_win", "silence_fate"]:
					return {"type": "COMBAT_RESPONSE", "choice": "card", "card_index": i}
		return {"type": "COMBAT_RESPONSE", "choice": "pass"}

	# 3. Post-Roll Window: Spend Hero Fate if taking >=2 DMG (defender) or dealing <=1 (attacker)
	var fate_key := "def_fate" if side == "defender" else "att_fate"
	if int(combat.get(fate_key, 0)) > 0:
		if (side == "defender" and int(combat["tentative_att_damage"]) >= 2) or (side == "attacker" and int(combat["tentative_att_damage"]) <= 1):
			return {"type": "COMBAT_RESPONSE", "choice": "fate"}

	# 4. Play impactful Combat Tactics / Wards / Extractions / Orbital Strikes on the Stack!
	var my_taking := int(combat["tentative_att_damage"]) if side == "defender" else int(combat["tentative_def_damage"])
	var opp_taking := int(combat["tentative_def_damage"]) if side == "defender" else int(combat["tentative_att_damage"])
	for i in range(p["hand"].size()):
		var c: Dictionary = p["hand"][i]
		if str(c.get("timing", "")) == "counter":
			continue
		if CombatResolver.is_card_playable_in_combat(c, combat, p["resources"]):
			var et2 := str(c.get("effect", {}).get("type", ""))
			if et2 == "withdraw_army":
				if my_taking >= 3 and my_taking > opp_taking:
					return {"type": "COMBAT_RESPONSE", "choice": "card", "card_index": i}
				continue
			if my_taking >= 2 or opp_taking >= 1:
				return {"type": "COMBAT_RESPONSE", "choice": "card", "card_index": i}

	return {"type": "COMBAT_RESPONSE", "choice": "pass"}


static func choose_next_action(engine: MatchEngine, ai_idx: int) -> Dictionary:
	var p: Dictionary = engine.state["players"][ai_idx]
	if int(p["ap"]) <= 0:
		return {"type": "END_ACTION_PHASE"}

	var supplied := engine.compute_supplied_hexes(ai_idx)
	var tiles: Dictionary = engine.state["map"]["tiles"]
	var hq_key := str(p["hq_key"])
	var hq_pos := HexMath.parse_key(hq_key)

	# 0. Call an Action-Phase Supply Drop Event or Market Exchange Conversion (0 AP economic boost!)
	var tot_res: int = int(p["resources"]["manpower"]) + int(p["resources"]["alloy"]) + int(p["resources"]["juice"]) + int(p["resources"]["resin"])
	if tot_res <= 8:
		for i in range(p["hand"].size()):
			var c: Dictionary = p["hand"][i]
			if str(c.get("card_type", "")) == "event" and str(c.get("timing", "")) == "action_or_pre":
				if _can_afford(p["resources"], c.get("cost", {})):
					return {"type": "PLAY_SUPPLY_DROP", "card_index": i}

	# 0b. Black-Market Resource Converter: trade abundant surplus (>=6) into scarce resource (<=2) for 0 AP!
	if not bool(p.get("market_used_this_round", false)) and engine._player_has_facility_kind(ai_idx, "market"):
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

	# 0c. Action-Phase Operations (Weather / Discard Salvage / Reanimate)
	if int(engine.state["round"]) >= 3:
		for i in range(p["hand"].size()):
			var c: Dictionary = p["hand"][i]
			if str(c.get("card_type", "")) == "event" and str(c.get("timing", "")) == "action_op":
				if int(p["ap"]) >= int(c.get("ap_cost", 1)) and _can_afford(p["resources"], c.get("cost", {})):
					return {"type": "PLAY_OPERATION", "card_index": i}

	# 1. Build a Collector on an unclaimed supplied resource node
	for i in range(p["hand"].size()):
		var c: Dictionary = p["hand"][i]
		if str(c.get("card_type", "")) == "facility" and str(c.get("facility_kind", "")) == "collector":
			if int(p["ap"]) >= int(c.get("ap_cost", 1)) and _can_afford(p["resources"], c.get("cost", {})):
				var best_tile := _find_best_collector_tile(engine, ai_idx, supplied)
				if best_tile != "":
					return {"type": "DEPLOY_CARD", "card_index": i, "target_key": best_tile}

	# 2. Deploy a forward Firebase or 1-AP Outpost toward the center groves if we have few forward spawn hubs
	var my_firebases := _count_facilities(engine, ai_idx, "firebase") + _count_facilities(engine, ai_idx, "outpost")
	if my_firebases < 3:
		for i in range(p["hand"].size()):
			var c: Dictionary = p["hand"][i]
			var fk_f := str(c.get("facility_kind", ""))
			if str(c.get("card_type", "")) == "facility" and (fk_f == "outpost" or fk_f == "firebase"):
				if int(p["ap"]) >= int(c.get("ap_cost", 1)) and _can_afford(p["resources"], c.get("cost", {})):
					var fb_tile := _find_forward_firebase_tile(engine, ai_idx, supplied)
					if fb_tile != "":
						return {"type": "DEPLOY_CARD", "card_index": i, "target_key": fb_tile}

	# 2b. Construct Support Facility (Lab / War College / Listening Post / Market / Silo / Airbase / Root-Gate)
	if int(engine.state["round"]) >= 2:
		for i in range(p["hand"].size()):
			var c: Dictionary = p["hand"][i]
			var fk := str(c.get("facility_kind", ""))
			if str(c.get("card_type", "")) == "facility" and fk in ["lab", "college", "intel", "market", "silo", "airbase", "wormhole"]:
				if _count_facilities(engine, ai_idx, fk) == 0 and int(p["ap"]) >= int(c.get("ap_cost", 1)) and _can_afford(p["resources"], c.get("cost", {})):
					var sup_tile := _find_forward_firebase_tile(engine, ai_idx, supplied) if fk == "silo" else _find_support_facility_tile(engine, ai_idx, supplied, hq_pos)
					if sup_tile != "":
						return {"type": "DEPLOY_CARD", "card_index": i, "target_key": sup_tile}

	# 2c. Fire any ready Artillery Silo at enemies within range 3!
	if int(p["ap"]) >= 1 and int(p["resources"].get("juice", 0)) >= 1:
		var enemy_idx_s := 1 - ai_idx
		for sk in tiles.keys():
			var sfac: Dictionary = tiles[sk].get("facility", {})
			if sfac.is_empty() or int(sfac.get("owner", -1)) != ai_idx or str(sfac.get("facility_kind", "")) != "silo":
				continue
			if int(sfac.get("disabled_rounds", 0)) > 0 or bool(sfac.get("fired_this_round", false)):
				continue
			var spos := HexMath.parse_key(sk)
			for tk_s in tiles.keys():
				if HexMath.distance(spos, HexMath.parse_key(tk_s)) <= 3:
					var e_ar := engine._find_army_at(tk_s, enemy_idx_s)
					var e_fc: Dictionary = tiles[tk_s].get("facility", {})
					if e_ar != "" or (not e_fc.is_empty() and int(e_fc.get("owner", -1)) == enemy_idx_s):
						return {"type": "SILO_BOMBARD", "from_key": sk, "target_key": tk_s}

	# 3. Deploy Hero or Units at HQ, forward Firebase, or Orbital Drop-Pod landing zone!
	var base_spawn_hex := _pick_best_spawn_hex(engine, ai_idx)
	if base_spawn_hex != "":
		var best_card_idx := -1
		var best_target_hex := base_spawn_hex
		var best_score := -1
		var vis_drop: Dictionary = FogOfWar.compute_visibility(engine.state, ai_idx)["visible"]
		for i in range(p["hand"].size()):
			var c: Dictionary = p["hand"][i]
			var ct := str(c.get("card_type", ""))
			if ct != "unit" and ct != "hero":
				continue
			if int(p["ap"]) < int(c.get("ap_cost", 1)) or not _can_afford(p["resources"], c.get("cost", {})):
				continue

			var tgt_hex := _choose_spawn_hex_for_card(engine, ai_idx, c, base_spawn_hex, hq_pos, supplied, vis_drop)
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
			var has_lab := engine._player_has_facility_kind(ai_idx, "lab") or engine._player_has_ability(ai_idx, "scientist")
			var ap_need := int(c.get("ap_cost", 1)) + (0 if has_lab else 1)
			if int(p["ap"]) >= ap_need and _can_afford(p["resources"], c.get("cost", {})):
				var strongest := _find_strongest_army(engine, ai_idx)
				if strongest != "":
					return {"type": "ATTACH_TECH", "card_index": i, "army_id": strongest}

	# 5. Bribe adjacent Neutral Enclave if affordable
	for k in tiles.keys():
		var t: Dictionary = tiles[k]
		if t.get("enclave", {}).is_empty():
			continue
		var cost := engine.get_effective_bribe_cost(ai_idx, t["enclave"]["bribe_cost"])
		if int(p["ap"]) >= 1 and _can_afford(p["resources"], cost):
			var pos := HexMath.parse_key(k)
			for a in engine.state["armies"].values():
				if int(a["owner"]) == ai_idx and HexMath.distance(Vector2i(int(a["x"]), int(a["y"])), pos) <= 1:
					return {"type": "BRIBE_ENCLAVE", "target_key": k}

	# 5b. Execute Covert Operations (Assassinate / Sabotage / Spy) if operatives are in range 2!
	var enemy_idx := 1 - ai_idx
	if int(p["ap"]) >= 1 and int(p["resources"].get("juice", 0)) >= 1:
		var cov_act := _pick_covert_action(engine, ai_idx, enemy_idx)
		if not cov_act.is_empty():
			return cov_act

	# 6. Move armies toward unowned Resin Groves, enemy units, or enemy HQ
	var enemy_hq_pos := HexMath.parse_key(str(engine.state["players"][enemy_idx]["hq_key"]))
	var vis_info := FogOfWar.compute_visibility(engine.state, ai_idx)
	var detected: Dictionary = vis_info["detected_armies"]

	# Track friendly contested hexes under enemy assault so AI reinforces threatened battles!
	var threatened_hexes: Dictionary = {}
	for bat in engine.state.get("contested_battles", []):
		if int(bat.get("defender_idx", -1)) == ai_idx:
			threatened_hexes[str(bat.get("target_key", ""))] = true

	for aid in engine.state["armies"].keys():
		var army: Dictionary = engine.state["armies"][aid]
		if int(army["owner"]) != ai_idx or bool(army.get("moved_this_round", false)) or str(army.get("committed_to", "")) != "":
			continue
		var reachable := engine.get_valid_move_hexes(ai_idx, aid)
		if reachable.is_empty():
			continue

		var cur_pos := Vector2i(int(army["x"]), int(army["y"]))
		var army_power := _army_strength(army)
		var best_target := ""
		var best_val := -9999.0

		# Find primary strategic goal for this army (Grove control OR HQ Decapitation spearhead!)
		var goal_pos := _pick_goal_for_army(engine, ai_idx, army, army_power, cur_pos, enemy_hq_pos)

		for tk in reachable.keys():
			var tpos := HexMath.parse_key(tk)
			var tile: Dictionary = tiles[tk]
			var score := float(HexMath.distance(cur_pos, goal_pos) - HexMath.distance(tpos, goal_pos)) * 12.0

			# Huge priority to reinforce our own threatened Contested Hex before Combat Phase!
			if threatened_hexes.has(tk):
				score += 55.0

			# Huge bonus for stepping onto an unowned/enemy Resin Grove (unless spearheading Enemy HQ!)
			if bool(tile["is_grove"]) and int(tile["owner"]) != ai_idx:
				score += 24.0 if goal_pos == enemy_hq_pos else 45.0

			# Evaluate enemy attack targets
			var eaid := engine._find_army_at(tk, enemy_idx)
			var has_efac: bool = not tile.get("facility", {}).is_empty() and int(tile["facility"].get("owner", -1)) == enemy_idx
			var is_enemy_hq: bool = has_efac and str(tile["facility"].get("card_type", "")) == "hq"
			if is_enemy_hq:
				var hq_hp := int(tile["facility"].get("hp", 6))
				var hq_max := int(tile["facility"].get("max_hp", 6))
				var e_def_pow := hq_hp + (_army_strength(engine.state["armies"][eaid]) if eaid != "" else 0)
				if hq_hp < hq_max or army_power >= e_def_pow - 4 or _army_has_tier3(army) or _army_has_siege(army):
					score += 200.0 + float(hq_max - hq_hp) * 20.0
				else:
					score += 75.0
			elif eaid != "" and detected.has(eaid):
				var epow := _army_strength(engine.state["armies"][eaid])
				if army_power >= epow - 2:
					score += 36.0
				else:
					score -= 22.0
			elif has_efac:
				score += 42.0
			elif not tile.get("enclave", {}).is_empty():
				score += 20.0 if army_power >= 8 else -15.0

			# Don't abandon an unfortified Grove we're actively extracting VP from, unless attacking or pushing a lethal HQ siege!
			var cur_tile: Dictionary = tiles[HexMath.key(cur_pos)]
			var cur_has_my_fac: bool = not cur_tile.get("facility", {}).is_empty() and int(cur_tile["facility"].get("owner", -1)) == ai_idx
			if bool(cur_tile["is_grove"]) and not cur_has_my_fac and eaid == "" and not has_efac:
				score -= (14.0 if goal_pos == enemy_hq_pos else 36.0)

			# Respect army's actual effective Command Rating when considering merges!
			var faid := engine._find_army_at(tk, ai_idx)
			if faid != "" and faid != aid:
				var dest: Dictionary = engine.state["armies"][faid]
				var merged_hero: Dictionary = dest["hero"] if not dest["hero"].is_empty() else army["hero"]
				var eff_cr: int = CombatResolver.effective_command_rating(p, merged_hero, false)
				if not dest["hero"].is_empty() and not army["hero"].is_empty():
					score -= 999.0
				elif dest["units"].size() + army["units"].size() > maxi(4, eff_cr):
					score -= 40.0

			if score > best_val:
				best_val = score
				best_target = tk

		if best_target != "" and best_val > 2.0:
			return {"type": "MOVE_ARMY", "army_id": aid, "target_key": best_target}

	# 7. Develop a Tactic/Event card if we have a War College or Tactician Hero + spare Resin
	if int(p["ap"]) >= 1 and int(p["resources"].get("resin", 0)) >= 2 and p["hand"].size() < int(p.get("hand_limit", 8)):
		if engine._player_has_facility_kind(ai_idx, "college") or engine._player_has_ability(ai_idx, "tactician"):
			for dc in p["deck"]:
				var dct := str(dc.get("card_type", ""))
				if dct == "tactic" or dct == "event":
					return {"type": "DEVELOP_TACTIC"}

	# 8. Draw card if hand is light and AP remains
	if int(p["ap"]) >= 1 and p["hand"].size() < 5 and not p["deck"].is_empty():
		return {"type": "DRAW_CARD"}

	return {"type": "END_ACTION_PHASE"}


static func _pick_covert_action(engine: MatchEngine, ai_idx: int, enemy_idx: int) -> Dictionary:
	var tiles: Dictionary = engine.state["map"]["tiles"]
	var vis_info: Dictionary = FogOfWar.compute_visibility(engine.state, ai_idx)
	var detected: Dictionary = vis_info["detected_armies"]
	var spy_active: bool = int(engine.state["players"][ai_idx].get("spy_intel_rounds", 0)) > 0

	for aid in engine.state["armies"].keys():
		var army: Dictionary = engine.state["armies"][aid]
		if int(army["owner"]) != ai_idx or bool(army.get("moved_this_round", false)):
			continue
		var apos := Vector2i(int(army["x"]), int(army["y"]))

		# Priority 1: Assassinate visible enemy Hero within range 2
		if engine._best_ability_stat(army, "assassinate", "stealth") > 0:
			for eaid in engine.state["armies"].keys():
				var ea: Dictionary = engine.state["armies"][eaid]
				if int(ea["owner"]) != enemy_idx or ea.get("hero", {}).is_empty() or not detected.has(eaid):
					continue
				var epos := Vector2i(int(ea["x"]), int(ea["y"]))
				if HexMath.distance(apos, epos) <= 2:
					return {"type": "COVERT_OP", "army_id": aid, "op": "assassinate", "target_key": HexMath.key(epos)}

		# Priority 2: Sabotage non-HQ enemy Facility within range 2
		if engine._best_ability_stat(army, "sabotage", "stealth") > 0:
			for k in tiles.keys():
				var fac: Dictionary = tiles[k].get("facility", {})
				if fac.is_empty() or int(fac.get("owner", -1)) != enemy_idx or str(fac.get("card_type", "")) == "hq":
					continue
				if int(fac.get("disabled_rounds", 0)) > 0:
					continue
				if HexMath.distance(apos, HexMath.parse_key(k)) <= 2:
					return {"type": "COVERT_OP", "army_id": aid, "op": "sabotage", "target_key": k}

		# Priority 3: Spy on enemy Facility / HQ if wiretap isn't already running
		if not spy_active and engine._best_ability_stat(army, "spy", "stealth") > 0:
			for k in tiles.keys():
				var fac: Dictionary = tiles[k].get("facility", {})
				if fac.is_empty() or int(fac.get("owner", -1)) != enemy_idx:
					continue
				if HexMath.distance(apos, HexMath.parse_key(k)) <= 2:
					return {"type": "COVERT_OP", "army_id": aid, "op": "spy", "target_key": k}

	return {}


static func _pick_goal_for_army(engine: MatchEngine, ai_idx: int, army: Dictionary, army_power: int, from_pos: Vector2i, enemy_hq: Vector2i) -> Vector2i:
	var tiles: Dictionary = engine.state["map"]["tiles"]
	var my_hq := HexMath.parse_key(str(engine.state["players"][ai_idx]["hq_key"]))
	var enemy_idx := 1 - ai_idx

	# Home HQ Emergency Defense: if hostile forces breach inner perimeter (dist <= 2), nearby armies intercept!
	var hq_threat_pos := Vector2i(-1, -1)
	var min_threat_d := 99
	for ea in engine.state["armies"].values():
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

	var my_vp := int(engine.state["players"][ai_idx]["vp"])
	var en_vp := int(engine.state["players"][enemy_idx]["vp"])
	var rnd := int(engine.state["round"])
	var has_t3 := _army_has_tier3(army)
	var has_siege := _army_has_siege(army)
	var dist_hq := HexMath.distance(from_pos, enemy_hq)
	var ehq_fac: Dictionary = tiles.get(HexMath.key(enemy_hq), {}).get("facility", {})
	var ehq_wounded: bool = (not ehq_fac.is_empty()) and int(ehq_fac.get("hp", 6)) < int(ehq_fac.get("max_hp", 6))

	# Heavy Siege Spearhead: push straight for Enemy HQ Decapitation when:
	#   - Enemy HQ is already breached/wounded
	#   - Fielding Tier III Apex or Siege/Breakthrough spearhead from mid-game onward
	#   - Holding >=2 Groves with a strong strike force (power >= 21), close to HQ, or trailing on VP!
	if (ehq_wounded and army_power >= 15) \
		or ((has_t3 or has_siege) and army_power >= 18 and rnd >= 4) \
		or (army_power >= 22 and my_groves >= 2) \
		or (dist_hq <= 4 and army_power >= 17) \
		or (rnd >= 6 and en_vp >= my_vp + 3 and army_power >= 17):
		return enemy_hq

	var best_grove := enemy_hq
	var best_dist := 999
	for k in tiles.keys():
		var t: Dictionary = tiles[k]
		if bool(t["is_grove"]) and int(t["owner"]) != ai_idx:
			var gp := HexMath.parse_key(k)
			var d := HexMath.distance(from_pos, gp)
			if d < best_dist:
				best_dist = d
				best_grove = gp
	return best_grove


static func _choose_spawn_hex_for_card(
	engine: MatchEngine,
	ai_idx: int,
	card: Dictionary,
	base_spawn_hex: String,
	hq_pos: Vector2i,
	supplied: Dictionary,
	vis_drop: Dictionary
) -> String:
	var ct := str(card.get("card_type", ""))
	var enemy_idx := 1 - ai_idx
	var tiles: Dictionary = engine.state["map"]["tiles"]
	var p: Dictionary = engine.state["players"][ai_idx]

	# Orbital Drop-Pod units (or Solari Helios Infantry!) drop onto visible unowned Groves!
	var has_orb_doc := (ct == "unit" and str(card.get("subtype", "")) == "infantry" and int(card.get("tier", 1)) <= 2 and engine._player_has_ability(ai_idx, "orbital_drop_doctrine"))
	if ct == "unit" and (card.get("abilities", []).has("drop_pod") or has_orb_doc) and str(engine.state.get("weather", "")) != "ion_storm":
		var drop_rng := 7 if engine._player_has_facility_kind(ai_idx, "airbase") else 5
		var mid := Vector2i(int(engine.state["map"]["width"]) / 2, int(engine.state["map"]["height"]) / 2)
		var best_drop := ""
		var best_drop_sc := -999
		for k in vis_drop.keys():
			var t: Dictionary = tiles[k]
			if engine._find_army_at(k, enemy_idx) != "" or not t.get("enclave", {}).is_empty():
				continue
			var pos := HexMath.parse_key(k)
			if HexMath.distance(hq_pos, pos) > drop_rng:
				continue
			var sc := -HexMath.distance(pos, mid) * 3
			if bool(t["is_grove"]) and int(t["owner"]) != ai_idx:
				sc += 40
			if sc > best_drop_sc:
				best_drop_sc = sc
				best_drop = k
		if best_drop != "":
			return best_drop

	# Otherwise check primary forward Firebase/Outpost, Mobile-Spawn APCs, HQ, and adjacent supplied hexes!
	var candidates: Array[String] = [base_spawn_hex]
	if ct == "unit" and int(card.get("tier", 1)) <= 2:
		for a_m in engine.state["armies"].values():
			if int(a_m["owner"]) == ai_idx and engine._best_ability_stat(a_m, "mobile_spawn", "hp") > 0:
				var mk := HexMath.key(Vector2i(int(a_m["x"]), int(a_m["y"])))
				if supplied.has(mk) and not candidates.has(mk):
					candidates.insert(0, mk)
	var hq_k := str(p["hq_key"])
	if hq_k != base_spawn_hex:
		candidates.append(hq_k)
	var bpos := HexMath.parse_key(base_spawn_hex)
	for nb in HexMath.neighbors(bpos, int(engine.state["map"]["width"]), int(engine.state["map"]["height"])):
		var nk := HexMath.key(nb)
		if supplied.has(nk) and not candidates.has(nk):
			candidates.append(nk)

	for ck in candidates:
		var t: Dictionary = tiles[ck]
		if engine._find_army_at(ck, enemy_idx) != "" or not t.get("enclave", {}).is_empty():
			continue
		var ex_aid := engine._find_army_at(ck, ai_idx)
		if ct == "hero":
			if ex_aid != "" and not engine.state["armies"][ex_aid]["hero"].is_empty():
				continue
			return ck
		else:
			if ex_aid == "":
				return ck
			var ex_a: Dictionary = engine.state["armies"][ex_aid]
			var has_fac: bool = not t.get("facility", {}).is_empty() and int(t["facility"].get("owner", -1)) == ai_idx
			var cr := CombatResolver.effective_command_rating(p, ex_a["hero"], has_fac)
			if ex_a["units"].size() < maxi(3, cr):
				return ck
	return ""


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


static func _find_forward_firebase_tile(engine: MatchEngine, ai_idx: int, supplied: Dictionary) -> String:
	var tiles: Dictionary = engine.state["map"]["tiles"]
	var mid := Vector2i(int(engine.state["map"]["width"]) / 2, int(engine.state["map"]["height"]) / 2)
	var hq_pos := HexMath.parse_key(str(engine.state["players"][ai_idx]["hq_key"]))
	var enemy_hq := HexMath.parse_key(str(engine.state["players"][1 - ai_idx]["hq_key"]))
	var existing_fwd := _count_facilities(engine, ai_idx, "firebase") + _count_facilities(engine, ai_idx, "outpost")
	# 1st forward hub anchors central Groves; 2nd/3rd push a siege beachhead deep toward Enemy HQ!
	var anchor := enemy_hq if existing_fwd >= 1 else mid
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
		var d := HexMath.distance(pos, anchor)
		if d < best_d:
			best_d = d
			best = k
	return best


static func _pick_best_spawn_hex(engine: MatchEngine, ai_idx: int) -> String:
	var tiles: Dictionary = engine.state["map"]["tiles"]
	var hq_k := str(engine.state["players"][ai_idx]["hq_key"])
	var my_hq := HexMath.parse_key(hq_k)
	var enemy_idx := 1 - ai_idx
	# If enemy armies breach our HQ inner perimeter (dist <= 2) and our HQ garrison is light/absent, defend HQ first!
	var hq_threatened := false
	for ea in engine.state["armies"].values():
		if int(ea["owner"]) == enemy_idx and HexMath.distance(Vector2i(int(ea["x"]), int(ea["y"])), my_hq) <= 2:
			hq_threatened = true
			break
	if hq_threatened:
		var garr := engine._find_army_at(hq_k, ai_idx)
		if garr == "" or engine.state["armies"][garr]["units"].size() < 2:
			return hq_k

	var enemy_hq := HexMath.parse_key(str(engine.state["players"][enemy_idx]["hq_key"]))
	var best := hq_k
	var best_d := HexMath.distance(my_hq, enemy_hq)
	for k in tiles.keys():
		var fac: Dictionary = tiles[k].get("facility", {})
		var fk_p := str(fac.get("facility_kind", ""))
		if not fac.is_empty() and int(fac.get("owner", -1)) == ai_idx and (fk_p == "firebase" or fk_p == "outpost"):
			var d := HexMath.distance(HexMath.parse_key(k), enemy_hq)
			if d < best_d:
				best_d = d
				best = k
	return best


static func _find_strongest_army(engine: MatchEngine, ai_idx: int) -> String:
	var best_id := ""
	var best_pow := -1
	for aid in engine.state["armies"].keys():
		var a: Dictionary = engine.state["armies"][aid]
		if int(a["owner"]) == ai_idx:
			var pw := _army_strength(a)
			if pw > best_pow:
				best_pow = pw
				best_id = aid
	return best_id


static func _army_strength(army: Dictionary) -> int:
	var s := 0
	for u in army["units"]:
		s += int(u.get("attack", 2)) + int(u.get("defense", 2)) + int(u.get("hp", 2))
		if int(u.get("tier", 1)) >= 3:
			s += 6
	if not army["hero"].is_empty():
		s += int(army["hero"].get("attack", 3)) + int(army["hero"].get("fate", 2)) * 2
	return s


static func _count_facilities(engine: MatchEngine, ai_idx: int, kind: String) -> int:
	var cnt := 0
	for t in engine.state["map"]["tiles"].values():
		var fac: Dictionary = t.get("facility", {})
		if not fac.is_empty() and int(fac.get("owner", -1)) == ai_idx and str(fac.get("facility_kind", "")) == kind:
			cnt += 1
	return cnt


static func _can_afford(res: Dictionary, cost: Dictionary) -> bool:
	for k in cost.keys():
		if int(res.get(k, 0)) < int(cost[k]):
			return false
	return true
