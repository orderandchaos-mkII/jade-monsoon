extends SceneTree

## Deep Live Playtest Audit — Plays full Standard matches through the real FogOfWar player view,
## capturing round-by-round telemetry on opening hands, forward Firebase deployments vs HQ spawns,
## contested battle reinforcements, LIFO Combat Stack chains, AP utilization, and gameplay feel!


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var cdb: Node = load("res://src/core/CardDB.gd").new()
	cdb.ensure_loaded()

	_playtest_match(cdb, cdb.starter_decks[0], cdb.starter_decks[2], 202601, "PLAYTEST #1: 7th Air-Cav (Mono) vs Verdant Bloom (Mono)")
	_playtest_match(cdb, cdb.starter_decks[1], cdb.starter_decks[3], 202602, "PLAYTEST #2: Brass & Velvet (Dual) vs Iron Monsoon (Mono)")
	quit(0)


func _playtest_match(cdb: Node, deck0: Dictionary, deck1: Dictionary, seed_val: int, title: String) -> void:
	print("\n======================================================================")
	print(title)
	print("======================================================================")

	var eng := MatchEngine.new()
	var init_res := eng.init_match({
		"map_preset": "standard",
		"seed": seed_val,
		"decks": [deck0, deck1],
		"player_names": ["YOU (" + str(deck0["name"]) + ")", "AI (" + str(deck1["name"]) + ")"],
	}, cdb)
	if not init_res["ok"]:
		printerr("Init failed: ", init_res["error"])
		return

	var hq_spawns := [0, 0]
	var forward_spawns := [0, 0]
	var drop_pod_spawns := [0, 0]
	var first_fb_round := [-1, -1]
	var total_ap_given := [0, 0]
	var total_ap_spent := [0, 0]
	var dead_turns := [0, 0]
	var battles_total := 0
	var battles_multi_queue := 0
	var stack_chains_2plus := 0
	var counters_cast := 0
	var reinf_events_cast := 0
	var supply_drops_cast := 0
	var last_round := 0
	var turn_actions_cur := 0
	var last_active := -1
	var last_phase := ""
	var max_stack_this_battle := 0
	var counted_battle_uid := -1

	var steps := 0
	while eng.state["phase"] != "game_over" and steps < 2000:
		steps += 1
		var rnd := int(eng.state["round"])
		var ph := str(eng.state["phase"])

		if rnd != last_round:
			last_round = rnd
			var p0: Dictionary = eng.state["players"][0]
			var p1: Dictionary = eng.state["players"][1]
			var hand_names: Array[String] = []
			for c in p0["hand"]:
				hand_names.append("%s(%s)" % [str(c["id"]), str(c["card_type"]).substr(0, 3)])
			print("\n--- ROUND %02d | VP: YOU %d vs AI %d | YOUR RES: MP:%d AL:%d JU:%d RS:%d | HAND(%d): %s" % [
				rnd, int(p0["vp"]), int(p1["vp"]),
				int(p0["resources"]["manpower"]), int(p0["resources"]["alloy"]),
				int(p0["resources"]["juice"]), int(p0["resources"]["resin"]),
				p0["hand"].size(), ", ".join(hand_names)
			])

		if ph == "initiative_bid":
			if not bool(eng.state["players"][0]["bid_submitted"]):
				var b0 := SkirmishAI.choose_initiative_bid(eng, 0)
				eng.execute_action(0, b0)
			if eng.state["phase"] == "initiative_bid" and not bool(eng.state["players"][1]["bid_submitted"]):
				var b1 := SkirmishAI.choose_initiative_bid(eng, 1)
				eng.execute_action(1, b1)
				var win_i := int(eng.state["initiative"]["winner"])
				total_ap_given[win_i] += MatchEngine.WINNER_AP
				total_ap_given[1 - win_i] += MatchEngine.RUNNERUP_AP
				print("  [INIT] Winner: %s (%d AP) | P0 roll %d/%d vs P1 roll %d/%d" % [
					"YOU" if win_i == 0 else "AI",
					MatchEngine.WINNER_AP,
					int(eng.state["initiative"]["last_rolls"][0]["hits"]), int(eng.state["initiative"]["last_rolls"][0]["dice"]),
					int(eng.state["initiative"]["last_rolls"][1]["hits"]), int(eng.state["initiative"]["last_rolls"][1]["dice"]),
				])

		elif ph == "action":
			var ap_idx := int(eng.state["active_player"])
			if ap_idx != last_active or last_phase != "action":
				last_active = ap_idx
				turn_actions_cur = 0
			var ap_before := int(eng.state["players"][ap_idx]["ap"])
			var act := SkirmishAI.choose_next_action(eng, ap_idx)
			var atype := str(act.get("type", ""))

			# Inspect deployments BEFORE executing so we track HQ vs Forward Firebase vs Drop-Pod!
			var dep_card := {}
			if atype == "DEPLOY_CARD":
				var cidx := int(act.get("card_index", -1))
				if cidx >= 0 and cidx < eng.state["players"][ap_idx]["hand"].size():
					dep_card = eng.state["players"][ap_idx]["hand"][cidx].duplicate(true)

			var res := eng.execute_action(ap_idx, act)
			if not res["ok"]:
				eng.execute_action(ap_idx, {"type": "END_ACTION_PHASE"})
				continue

			var ap_after := int(eng.state["players"][ap_idx]["ap"])
			if atype != "END_ACTION_PHASE":
				total_ap_spent[ap_idx] += maxi(0, ap_before - ap_after)
				turn_actions_cur += 1
			else:
				if turn_actions_cur == 0:
					dead_turns[ap_idx] += 1

			if atype == "PLAY_SUPPLY_DROP":
				supply_drops_cast += 1
				if ap_idx == 0:
					print("  [YOU] Action Supply Drop!")
			elif atype == "DEPLOY_CARD" and not dep_card.is_empty():
				var tk := str(act["target_key"])
				var ct := str(dep_card["card_type"])
				if ct == "facility" and str(dep_card.get("facility_kind", "")) == "firebase":
					if first_fb_round[ap_idx] < 0:
						first_fb_round[ap_idx] = rnd
					print("  [%s] BUILT FORWARD FIREBASE [%s] at [%s]!" % ["YOU" if ap_idx == 0 else "AI", dep_card["name"], tk])
				elif ct == "unit" or ct == "hero":
					var hq_pos := HexMath.parse_key(str(eng.state["players"][ap_idx]["hq_key"]))
					var d_hq := HexMath.distance(hq_pos, HexMath.parse_key(tk))
					if dep_card.get("abilities", []).has("drop_pod") and d_hq >= 2:
						drop_pod_spawns[ap_idx] += 1
						print("  [%s] ORBITAL DROP-POD [%s] -> [%s] (dist %d from HQ)" % ["YOU" if ap_idx == 0 else "AI", dep_card["name"], tk, d_hq])
					elif d_hq <= 1:
						hq_spawns[ap_idx] += 1
					else:
						forward_spawns[ap_idx] += 1
						print("  [%s] FORWARD DEPLOY [%s] at [%s] (dist %d from HQ!)" % ["YOU" if ap_idx == 0 else "AI", dep_card["name"], tk, d_hq])

			# Verify FogOfWar projection works cleanly on P0's turn
			if ap_idx == 0 and atype == "END_ACTION_PHASE":
				var view0 := eng.get_view_for_player(0)
				if not view0["players"][1]["hand"].is_empty() and not bool(view0["players"][1]["intel_revealed"]):
					printerr("  [BUG!] FoW leaked AI hand to P0!")

		elif ph == "combat_order":
			battles_multi_queue += 1
			var picker := int(eng.state["active_player"])
			print("  [COMBAT ORDER] %d Contested Battles queued! %s picks first." % [eng.state["contested_battles"].size(), "YOU" if picker == 0 else "AI"])
			eng.execute_action(picker, SkirmishAI.choose_next_battle(eng, picker))

		elif ph == "combat_priority":
			var comb: Dictionary = eng.state["combat"]
			var st: Array = comb.get("stack", [])
			max_stack_this_battle = maxi(max_stack_this_battle, st.size())
			var side := str(comb["awaiting_priority"])
			var pidx := int(comb["defender_idx"]) if side == "defender" else int(comb["attacker_idx"])
			var act_c := SkirmishAI.choose_combat_response(eng, pidx)
			if str(act_c.get("choice", "")) == "card":
				var cidx_c := int(act_c.get("card_index", -1))
				if cidx_c >= 0 and cidx_c < eng.state["players"][pidx]["hand"].size():
					var cc: Dictionary = eng.state["players"][pidx]["hand"][cidx_c]
					var et := str(cc.get("effect", {}).get("type", ""))
					if et == "counter_top":
						counters_cast += 1
					elif et == "reinforce_squad":
						reinf_events_cast += 1
					elif et == "supply_drop":
						supply_drops_cast += 1
					print("    [STACK %s] %s casts [%s] (%s)" % [
						str(comb["stage"]).to_upper(), "YOU" if pidx == 0 else "AI",
						cc["name"], CombatResolver.describe_card_effect(cc)
					])
			var r_c := eng.execute_action(pidx, act_c)
			if not r_c["ok"]:
				eng.execute_action(pidx, {"type": "COMBAT_RESPONSE", "choice": "pass"})

		elif ph == "combat_resolved":
			battles_total += 1
			if max_stack_this_battle >= 2:
				stack_chains_2plus += 1
			var comb_r: Dictionary = eng.state["combat"]
			print("  [BATTLE @ %s] %s | AttRoll %d/%d vs DefRoll %d/%d | AttLosses:%s DefLosses:%s | PeakStack:%d" % [
				str(comb_r["target_key"]),
				"ATTACKER WINS" if bool(comb_r["attacker_won"]) else "DEFENDER HOLDS",
				int(comb_r["att_roll"].get("hits", 0)), int(comb_r["att_roll"].get("dice", 0)),
				int(comb_r["def_roll"].get("hits", 0)), int(comb_r["def_roll"].get("dice", 0)),
				str(comb_r.get("att_losses", [])), str(comb_r.get("def_losses", [])),
				max_stack_this_battle
			])
			max_stack_this_battle = 0
			eng.execute_action(0, {"type": "CONTINUE_COMBAT"})

		last_phase = ph

	print("\n--- PLAYTEST SUMMARY ---")
	print("  Winner        : %s in Round %d (%s)" % [
		eng.state["players"][int(eng.state["winner"])]["name"],
		int(eng.state["round"]), str(eng.state["win_reason"])
	])
	print("  Final VP      : YOU %d vs AI %d" % [int(eng.state["players"][0]["vp"]), int(eng.state["players"][1]["vp"])])
	print("  AP Efficiency : YOU %d/%d (%.0f%%) | AI %d/%d (%.0f%%) | Dead Turns: YOU=%d AI=%d" % [
		total_ap_spent[0], total_ap_given[0], 100.0 * float(total_ap_spent[0]) / maxf(1.0, float(total_ap_given[0])),
		total_ap_spent[1], total_ap_given[1], 100.0 * float(total_ap_spent[1]) / maxf(1.0, float(total_ap_given[1])),
		dead_turns[0], dead_turns[1]
	])
	print("  Deployment    : YOU HQ=%d / ForwardFB=%d / DropPod=%d (1st FB: R%d) | AI HQ=%d / ForwardFB=%d / DropPod=%d (1st FB: R%d)" % [
		hq_spawns[0], forward_spawns[0], drop_pod_spawns[0], first_fb_round[0],
		hq_spawns[1], forward_spawns[1], drop_pod_spawns[1], first_fb_round[1]
	])
	print("  Combat & Stack: Battles=%d | Multi-Battle Rounds=%d | StackChains(2+)=%d | Reinforcements=%d | Counters=%d | SupplyDrops=%d" % [
		battles_total, battles_multi_queue, stack_chains_2plus, reinf_events_cast, counters_cast, supply_drops_cast
	])
