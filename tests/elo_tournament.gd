extends SceneTree

## Bradley-Terry ratings and matchups for the same roster used in training.
## One seed per pairing, played in both seats. Pass -- --seeds=N for longer runs.

const Roster = preload("res://tools/simulation_roster.json")
const Simulation = preload("res://tests/simulation.gd")


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var cdb: Node = root.get_node("CardDB")
	cdb.ensure_loaded()

	var league: Array = cdb.starter_decks + Roster.data["decks"]
	var n: int = league.size()

	# Validate every deck first!
	print("=== JADE MONSOON ELO TOURNAMENT ROSTER v%d (%d DECKS) ===" % [int(Roster.data["version"]), n])
	for i in range(n):
		var d: Dictionary = league[i]
		var v := WardeckValidator.validate(d, cdb, 200)
		var ev_cnt := 0
		var fb_cnt := 0
		for e in d["cards"]:
			var c: Dictionary = cdb.get_card(str(e["id"]))
			if str(c.get("card_type", "")) == "event":
				ev_cnt += int(e["count"])
			if str(c.get("facility_kind", "")) == "firebase":
				fb_cnt += int(e["count"])
		print("  [%02d] %-34s | %d-Fac | %2d cards | %3d/200 pts | %d FB | %d Events | %s" % [
			i + 1, str(d["name"]), d["factions"].size(),
			int(v["stats"]["card_count"]), int(v["stats"]["points"]),
			fb_cnt, ev_cnt, "OK" if v["valid"] else "INVALID: " + str(v["errors"])
		])
		if not v["valid"]:
			printerr("Aborting: invalid deck ", d["name"])
			quit(1)
			return

	# Pairwise matrix: pair_wins[i][j] = wins of deck i vs deck j
	var pair_wins: Array = []
	var deck_wins: Array[int] = []
	var deck_rounds: Array[int] = []
	var deck_vp: Array[int] = []
	var deck_combat_wins: Array[int] = []
	var deck_stack: Array[int] = []
	var deck_t1_deploy: Array[int] = []

	for i in range(n):
		var rw: Array[int] = []
		for _j in range(n):
			rw.append(0)
		pair_wins.append(rw)
		deck_wins.append(0)
		deck_rounds.append(0)
		deck_vp.append(0)
		deck_combat_wins.append(0)
		deck_stack.append(0)
		deck_t1_deploy.append(0)

	var total_matches := 0
	var games_per_pair := Simulation.games_per_pair(1)
	if games_per_pair < 2:
		quit(1)
		return
	var seat_wins := [0, 0]
	var hq_kills := 0
	var vp_wins := 0
	var limit_wins := 0
	var t0 := Time.get_ticks_msec()

	for a in range(n):
		for b in range(a + 1, n):
			for rep in range(games_per_pair):
				var i0 := a if (rep % 2 == 0) else b
				var i1 := b if (rep % 2 == 0) else a
				var deck0: Dictionary = league[i0]
				var deck1: Dictionary = league[i1]

				var game_seed := 50000 + a * 1009 + b * 197 + (rep >> 1) * 43
				var result := Simulation.play(cdb, deck0, deck1, game_seed)
				if result.is_empty():
					printerr("Simulation failed: ", deck0["id"], " vs ", deck1["id"], ", seed ", game_seed)
					quit(1)
					return
				var eng: MatchEngine = result["engine"]
				var stack_by_p: Array = result["stack"]
				var t1_dep: Array = result["opening"]
				total_matches += 1
				var w := int(eng.state["winner"])
				seat_wins[w] += 1
				var w_deck := i0 if w == 0 else i1
				var l_deck := i1 if w == 0 else i0
				pair_wins[w_deck][l_deck] = int(pair_wins[w_deck][l_deck]) + 1
				deck_wins[w_deck] += 1

				var rnd_end := int(eng.state["round"])
				deck_rounds[i0] += rnd_end
				deck_rounds[i1] += rnd_end
				deck_vp[i0] += int(eng.state["players"][0]["vp"])
				deck_vp[i1] += int(eng.state["players"][1]["vp"])
				deck_combat_wins[i0] += int(eng.state["players"][0]["stats"]["combats_won"])
				deck_combat_wins[i1] += int(eng.state["players"][1]["stats"]["combats_won"])
				deck_stack[i0] += stack_by_p[0]
				deck_stack[i1] += stack_by_p[1]
				if t1_dep[0]:
					deck_t1_deploy[i0] += 1
				if t1_dep[1]:
					deck_t1_deploy[i1] += 1

				var wtype := str(eng.state.get("win_type", ""))
				if wtype == "hq":
					hq_kills += 1
				elif wtype == "vp":
					vp_wins += 1
				elif wtype == "round_limit":
					limit_wins += 1
				else:
					push_error("Unexpected simulated win type %s" % wtype)
					quit(1)
					return

	var rating := Simulation.ratings(deck_wins, games_per_pair)
	var elapsed := float(Time.get_ticks_msec() - t0) / 1000.0
	print("\n=== CONVERGED BRADLEY-TERRY ELO LEAGUE REPORT (%d MATCHES in %.1fs) ===" % [total_matches, elapsed])
	print("  Seat Split (P0/P1): %d / %d (%.1f%% / %.1f%%)" % [
		seat_wins[0], seat_wins[1],
		100.0 * float(seat_wins[0]) / maxf(1.0, float(total_matches)),
		100.0 * float(seat_wins[1]) / maxf(1.0, float(total_matches))
	])
	print("  Win Modes: VP Dominion=%d (%.1f%%) | HQ Kill=%d (%.1f%%) | Round Limit=%d" % [
		vp_wins, 100.0 * float(vp_wins) / maxf(1.0, float(total_matches)),
		hq_kills, 100.0 * float(hq_kills) / maxf(1.0, float(total_matches)),
		limit_wins
	])

	# Sort decks by converged Elo descending
	print("  CW/G = battles won per game, STK = combat cards played per game, T1 = first-round deployment rate")
	var order: Array[int] = []
	for i in range(n):
		order.append(i)
	order.sort_custom(func(ia: int, ib: int) -> bool: return rating[ia] > rating[ib])

	print("\n[RANKED DECK ELO LADDER] (%d scheduled games/deck, mean=1000)" % ((n - 1) * games_per_pair))
	print("  RK | DECK NAME                          | ELO  | W-L   | WIN%  | RND  | VP   | CW/G | STK  | T1%  | BEST / WORST MATCHUP")
	for rk in range(n):
		var i: int = order[rk]
		var g := (n - 1) * games_per_pair
		var w: int = deck_wins[i]
		var l: int = g - w
		var wr: float = 100.0 * float(w) / float(g)
		var best_opp := ""
		var best_wr := -1.0
		var worst_opp := ""
		var worst_wr := 101.0
		for j in range(n):
			if i == j:
				continue
			var mwr := 100.0 * float(pair_wins[i][j]) / float(games_per_pair)
			if mwr > best_wr:
				best_wr = mwr
				best_opp = _short_name(str(league[j]["name"]))
			if mwr < worst_wr:
				worst_wr = mwr
				worst_opp = _short_name(str(league[j]["name"]))
		print("  %2d | %-34s | %4.0f | %2d-%2d | %4.1f%% | %4.1f | %4.1f | %4.2f | %4.2f | %3.0f%% | +%s(%.0f%%) / -%s(%.0f%%)" % [
			rk + 1, str(league[i]["name"]), rating[i], w, l, wr,
			float(deck_rounds[i]) / float(g),
			float(deck_vp[i]) / float(g),
			float(deck_combat_wins[i]) / float(g),
			float(deck_stack[i]) / float(g),
			100.0 * float(deck_t1_deploy[i]) / float(g),
			best_opp, best_wr, worst_opp, worst_wr
		])

	# Coalition Summary across all 10 Wave 2 decks
	var c_elo := {1: [], 2: [], 3: []}
	for i in range(n):
		var cs: int = league[i]["factions"].size()
		c_elo[cs].append(rating[i])
	print("\n[COALITION ARCHETYPE ELO AVERAGES (350-Card Core Set Meta)]")
	for cs in [1, 2, 3]:
		var arr: Array = c_elo[cs]
		var s := 0.0
		for v in arr:
			s += float(v)
		var avg := s / maxf(1.0, float(arr.size()))
		print("  %d-Faction (%d decks): Avg Elo = %.0f" % [cs, arr.size(), avg])

	quit(0)


static func _short_name(full: String) -> String:
	return full.substr(0, mini(12, full.length())).strip_edges()
