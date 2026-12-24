extends SceneTree

## 100-Match Headless Monte Carlo Balance & Win-When-Drawn Simulator.
## Plays all 10 pairwise matchups among the 5 starter decks x 10 seeds (= 100 Standard 45-90m matches),
## swapping P1/P2 seat parity (5 games each side) to eliminate first-player bias!
## Reports:
##   - Faction / Starter Deck Winrates & Elo ratings
##   - Coalition Size Winrates (Mono vs Dual vs Tri)
##   - Win Condition Split (VP Dominion vs HQ Decapitation vs Round Limit)
##   - Match Length (Rounds), Combats/Match, Covert Ops, Stack Events Played
##   - Top & Bottom Cards by Win-When-Drawn (WWD) rate!

const SEEDS_PER_PAIR := 10  # 10 pairs * 10 seeds = 100 full Standard matches!


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var cdb: Node = load("res://src/core/CardDB.gd").new()
	cdb.ensure_loaded()
	var decks: Array = cdb.starter_decks
	var n_decks: int = decks.size()

	var wins := {}
	var games := {}
	var elo := {}
	var coal_wins := {1: 0, 2: 0, 3: 0}
	var coal_games := {1: 0, 2: 0, 3: 0}
	var win_types := {"VP_DOMINION": 0, "HQ_KILL": 0, "ROUND_LIMIT": 0}
	var seat_wins := [0, 0]
	var card_drawn_games := {}
	var card_drawn_wins := {}

	var total_matches := 0
	var total_rounds := 0
	var min_r := 999
	var max_r := 0
	var total_combats := 0
	var total_enclaves := 0
	var total_covert := 0
	var total_stack_cards := 0
	var stuck := 0

	for d in decks:
		var dn := str(d["name"])
		wins[dn] = 0
		games[dn] = 0
		elo[dn] = 1000.0

	var t0 := Time.get_ticks_msec()

	for d0 in range(n_decks):
		for d1 in range(d0 + 1, n_decks):
			for rep in range(SEEDS_PER_PAIR):
				# Swap P0 / P1 seat every odd repetition so seat order is 100% balanced!
				var i0 := d0 if (rep % 2 == 0) else d1
				var i1 := d1 if (rep % 2 == 0) else d0
				var deck0: Dictionary = decks[i0]
				var deck1: Dictionary = decks[i1]
				var n0 := str(deck0["name"])
				var n1 := str(deck1["name"])

				var eng := MatchEngine.new()
				var init_res := eng.init_match({
					"map_preset": "standard",
					"seed": 10000 + d0 * 997 + d1 * 131 + rep * 37,
					"decks": [deck0, deck1],
					"player_names": [n0, n1],
				}, cdb)
				if not init_res["ok"]:
					printerr("Init failed: ", init_res["error"])
					continue

				# Track unique card IDs seen in each player's hand during match (for Win-When-Drawn!)
				var drawn_by_p := [{}, {}]
				var match_stack_cards := 0
				var steps := 0
				var last_stack_uid := -1

				while eng.state["phase"] != "game_over" and steps < 1800:
					steps += 1
					for pi in range(2):
						for hc in eng.state["players"][pi]["hand"]:
							drawn_by_p[pi][str(hc["id"])] = true

					var ph := str(eng.state["phase"])
					if ph == "initiative_bid":
						if not bool(eng.state["players"][0]["bid_submitted"]):
							eng.execute_action(0, SkirmishAI.choose_initiative_bid(eng, 0))
						if eng.state["phase"] == "initiative_bid" and not bool(eng.state["players"][1]["bid_submitted"]):
							eng.execute_action(1, SkirmishAI.choose_initiative_bid(eng, 1))
					elif ph == "combat_order":
						var picker := int(eng.state["active_player"])
						eng.execute_action(picker, SkirmishAI.choose_next_battle(eng, picker))
					elif ph == "combat_resolved":
						eng.execute_action(0, {"type": "CONTINUE_COMBAT"})
					elif ph == "combat_priority":
						var st: Array = eng.state["combat"].get("stack", [])
						if not st.is_empty():
							var top_uid: int = int(st[st.size() - 1].get("uid", -1))
							if top_uid != last_stack_uid:
								last_stack_uid = top_uid
								if str(st[st.size() - 1].get("kind", "")) == "card":
									match_stack_cards += 1
						var side := str(eng.state["combat"]["awaiting_priority"])
						var pidx := int(eng.state["combat"]["defender_idx"]) if side == "defender" else int(eng.state["combat"]["attacker_idx"])
						var r := eng.execute_action(pidx, SkirmishAI.choose_combat_response(eng, pidx))
						if not r["ok"]:
							eng.execute_action(pidx, {"type": "COMBAT_RESPONSE", "choice": "pass"})
					elif ph == "action":
						var ap := int(eng.state["active_player"])
						var act := SkirmishAI.choose_next_action(eng, ap)
						var r := eng.execute_action(ap, act)
						if not r["ok"]:
							eng.execute_action(ap, {"type": "END_ACTION_PHASE"})

				if eng.state["phase"] != "game_over":
					stuck += 1
					continue

				total_matches += 1
				var w := int(eng.state["winner"])
				seat_wins[w] += 1
				var wn := n0 if w == 0 else n1
				var ln := n1 if w == 0 else n0
				games[n0] = int(games[n0]) + 1
				games[n1] = int(games[n1]) + 1
				wins[wn] = int(wins[wn]) + 1

				# Elo update (K = 24)
				var ew := 1.0 / (1.0 + pow(10.0, (float(elo[ln]) - float(elo[wn])) / 400.0))
				elo[wn] = float(elo[wn]) + 24.0 * (1.0 - ew)
				elo[ln] = float(elo[ln]) - 24.0 * (1.0 - ew)

				var c0: int = deck0["factions"].size()
				var c1: int = deck1["factions"].size()
				coal_games[c0] = int(coal_games[c0]) + 1
				coal_games[c1] = int(coal_games[c1]) + 1
				coal_wins[c0 if w == 0 else c1] = int(coal_wins[c0 if w == 0 else c1]) + 1

				var rnd := int(eng.state["round"])
				total_rounds += rnd
				min_r = mini(min_r, rnd)
				max_r = maxi(max_r, rnd)
				var wtype := str(eng.state.get("win_type", ""))
				var reason := str(eng.state["win_reason"])
				if wtype == "hq" or "Command HQ" in reason or "Decapitation" in reason or "Mutual HQ" in reason:
					win_types["HQ_KILL"] += 1
				elif wtype == "vp" or "Canopy Dominion" in reason or "reached" in reason:
					win_types["VP_DOMINION"] += 1
				else:
					win_types["ROUND_LIMIT"] += 1

				var p0: Dictionary = eng.state["players"][0]
				var p1: Dictionary = eng.state["players"][1]
				total_combats += int(p0["stats"]["combats_won"]) + int(p1["stats"]["combats_won"])
				total_enclaves += int(p0["stats"]["enclaves_bribed"]) + int(p1["stats"]["enclaves_bribed"])
				total_covert += int(p0["stats"]["covert_ops_succeeded"]) + int(p1["stats"]["covert_ops_succeeded"])
				total_stack_cards += match_stack_cards

				for pi in range(2):
					var won_p := (pi == w)
					for cid in drawn_by_p[pi].keys():
						card_drawn_games[cid] = int(card_drawn_games.get(cid, 0)) + 1
						if won_p:
							card_drawn_wins[cid] = int(card_drawn_wins.get(cid, 0)) + 1

	var elapsed := float(Time.get_ticks_msec() - t0) / 1000.0
	print("=== JADE MONSOON 100-MATCH MONTE CARLO BALANCE REPORT (%.1fs) ===" % elapsed)
	print("  Matches Completed : %d  |  Stuck: %d  |  Seat Split (P0/P1): %d / %d" % [total_matches, stuck, seat_wins[0], seat_wins[1]])
	print("  Avg Rounds        : %.1f (min %d, max %d)   [Target: 9.0 - 14.0]" % [float(total_rounds) / maxf(1.0, float(total_matches)), min_r, max_r])
	print("  Win Types         : VP_DOMINION=%d (%.0f%%) | HQ_KILL=%d (%.0f%%) | ROUND_LIMIT=%d (%.0f%%)" % [
		win_types["VP_DOMINION"], 100.0 * float(win_types["VP_DOMINION"]) / maxf(1.0, float(total_matches)),
		win_types["HQ_KILL"], 100.0 * float(win_types["HQ_KILL"]) / maxf(1.0, float(total_matches)),
		win_types["ROUND_LIMIT"], 100.0 * float(win_types["ROUND_LIMIT"]) / maxf(1.0, float(total_matches)),
	])
	print("  Per-Match Activity: CombatsWon=%.2f | Enclaves=%.2f | CovertOps=%.2f | StackEvents=%.2f" % [
		float(total_combats) / maxf(1.0, float(total_matches)),
		float(total_enclaves) / maxf(1.0, float(total_matches)),
		float(total_covert) / maxf(1.0, float(total_matches)),
		float(total_stack_cards) / maxf(1.0, float(total_matches)),
	])

	print("\n[DECK WINRATES & ELO] (Target band: 40% - 60%)")
	for d in decks:
		var dn := str(d["name"])
		var g: int = int(games[dn])
		var w: int = int(wins[dn])
		var wr: float = 100.0 * float(w) / maxf(1.0, float(g))
		var flag := "  [OK]" if (wr >= 38.0 and wr <= 62.0) else "  <-- NEEDS TUNING"
		print("  %-26s : %2d / %2d (%5.1f%%) | Elo %4.0f%s" % [dn, w, g, wr, float(elo[dn]), flag])

	print("\n[COALITION TIER WINRATES]")
	for cs in [1, 2, 3]:
		var cg: int = int(coal_games[cs])
		var cw: int = int(coal_wins[cs])
		var cname := "Mono (1-Fac)" if cs == 1 else ("Dual (2-Fac)" if cs == 2 else "Tri  (3-Fac)")
		print("  %-14s : %3d / %3d (%5.1f%%)" % [cname, cw, cg, 100.0 * float(cw) / maxf(1.0, float(cg))])

	# Win-When-Drawn (WWD) Extremes (cards seen in >= 15 matches)
	var wwd_rows: Array = []
	for cid in card_drawn_games.keys():
		var cg: int = int(card_drawn_games[cid])
		if cg >= 15:
			var wr: float = 100.0 * float(int(card_drawn_wins.get(cid, 0))) / float(cg)
			wwd_rows.append([wr, cg, cid])
	wwd_rows.sort_custom(func(a, b): return float(a[0]) > float(b[0]))

	print("\n[TOP 6 WIN-WHEN-DRAWN CARDS (n>=15)]")
	for i in range(mini(6, wwd_rows.size())):
		var r: Array = wwd_rows[i]
		print("  %5.1f%% (n=%3d) | %s" % [float(r[0]), int(r[1]), str(r[2])])
	print("[BOTTOM 6 WIN-WHEN-DRAWN CARDS (n>=15)]")
	for i in range(maxi(0, wwd_rows.size() - 6), wwd_rows.size()):
		var r: Array = wwd_rows[i]
		print("  %5.1f%% (n=%3d) | %s" % [float(r[0]), int(r[1]), str(r[2])])

	quit(0)
