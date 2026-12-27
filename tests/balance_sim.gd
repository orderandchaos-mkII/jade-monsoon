extends SceneTree

## Starter deck win rates, card draw outcomes and activity per match.
## Five paired seeds (100 games) by default. Pass -- --seeds=N to change it.

const Simulation = preload("res://tests/simulation.gd")


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var cdb: Node = root.get_node("CardDB")
	cdb.ensure_loaded()
	var decks: Array = cdb.starter_decks
	var n_decks: int = decks.size()

	var wins: Array[int] = []
	wins.resize(n_decks)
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
	var total_attempts := 0
	var games_per_pair := Simulation.games_per_pair(5)
	if games_per_pair < 2:
		quit(1)
		return

	var t0 := Time.get_ticks_msec()

	for d0 in range(n_decks):
		for d1 in range(d0 + 1, n_decks):
			for rep in range(games_per_pair):
				var i0 := d0 if (rep % 2 == 0) else d1
				var i1 := d1 if (rep % 2 == 0) else d0
				var deck0: Dictionary = decks[i0]
				var deck1: Dictionary = decks[i1]

				var game_seed := 10000 + d0 * 997 + d1 * 131 + (rep >> 1) * 37
				var result := Simulation.play(cdb, deck0, deck1, game_seed)
				if result.is_empty():
					printerr("Simulation failed: ", deck0["id"], " vs ", deck1["id"], ", seed ", game_seed)
					quit(1)
					return
				var eng: MatchEngine = result["engine"]
				var drawn_by_p: Array = result["drawn"]
				total_matches += 1
				var w := int(eng.state["winner"])
				seat_wins[w] += 1
				wins[i0 if w == 0 else i1] += 1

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
				if wtype == "hq":
					win_types["HQ_KILL"] += 1
				elif wtype == "vp":
					win_types["VP_DOMINION"] += 1
				elif wtype == "round_limit":
					win_types["ROUND_LIMIT"] += 1
				else:
					push_error("Unexpected simulated win type %s" % wtype)
					quit(1)
					return

				var p0: Dictionary = eng.state["players"][0]
				var p1: Dictionary = eng.state["players"][1]
				total_combats += int(result["battles"])
				total_attempts += int(result["covert"])
				total_enclaves += int(p0["stats"]["enclaves_bribed"]) + int(p1["stats"]["enclaves_bribed"])
				total_covert += int(p0["stats"]["covert_ops_succeeded"]) + int(p1["stats"]["covert_ops_succeeded"])
				total_stack_cards += int(result["stack"][0]) + int(result["stack"][1])

				for pi in range(2):
					var won_p := (pi == w)
					for cid in drawn_by_p[pi].keys():
						card_drawn_games[cid] = int(card_drawn_games.get(cid, 0)) + 1
						if won_p:
							card_drawn_wins[cid] = int(card_drawn_wins.get(cid, 0)) + 1

	var elapsed := float(Time.get_ticks_msec() - t0) / 1000.0
	print("=== JADE MONSOON BALANCE REPORT (%d paired seeds, %.1fs) ===" % [games_per_pair >> 1, elapsed])
	print("  Matches Completed : %d  |  Seat Split (P0/P1): %d / %d" % [total_matches, seat_wins[0], seat_wins[1]])
	print("  Avg Rounds        : %.1f (min %d, max %d)   [Target: 9.0 - 14.0]" % [float(total_rounds) / maxf(1.0, float(total_matches)), min_r, max_r])
	print("  Win Types         : VP_DOMINION=%d (%.0f%%) | HQ_KILL=%d (%.0f%%) | ROUND_LIMIT=%d (%.0f%%)" % [
		win_types["VP_DOMINION"], 100.0 * float(win_types["VP_DOMINION"]) / maxf(1.0, float(total_matches)),
		win_types["HQ_KILL"], 100.0 * float(win_types["HQ_KILL"]) / maxf(1.0, float(total_matches)),
		win_types["ROUND_LIMIT"], 100.0 * float(win_types["ROUND_LIMIT"]) / maxf(1.0, float(total_matches)),
	])
	print("  Per-Match Activity: Combats=%.2f | Enclaves=%.2f | CovertWins/Attempts=%.2f/%.2f | CombatCards=%.2f" % [
		float(total_combats) / maxf(1.0, float(total_matches)),
		float(total_enclaves) / maxf(1.0, float(total_matches)),
		float(total_covert) / maxf(1.0, float(total_matches)),
		float(total_attempts) / maxf(1.0, float(total_matches)),
		float(total_stack_cards) / maxf(1.0, float(total_matches)),
	])

	var elo := Simulation.ratings(wins, games_per_pair)
	var games := (n_decks - 1) * games_per_pair
	print("\n[DECK WINRATES & ELO] (Target band: 40% - 60%)")
	for i in range(n_decks):
		var wr := 100.0 * wins[i] / games
		var flag := "  [outside target in this sample]" if wr < 40.0 or wr > 60.0 else ""
		print("  %-26s : %2d / %2d (%5.1f%%) | Elo %4.0f%s" % [decks[i].name, wins[i], games, wr, elo[i], flag])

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
