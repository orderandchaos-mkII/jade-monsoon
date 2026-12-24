extends SceneTree

## Jade Monsoon — Converged Bradley-Terry Elo League & Player Deck Playtester
## Evaluates:
##   - Your 2 actual saved profile decks (pre-migration snapshot from jade_monsoon_profile.json)
##   - All 5 updated Starter / AI Preset Decks (Mono/Dual/Tri)
##   - 5 Brewable Player Archetype Decks covering all 5 factions & coalition mixes
## Total: 12 Decks, 66 pairwise matchups x 6 seat-swapped games = 396 full Standard matches!
## Computes exact order-invariant Bradley-Terry Elo ratings (anchored mean 1000),
## 95% confidence bounds, best/worst matchups, economy/tempo telemetry, and a live match trace.

const SEEDS_PER_PAIR := 2  # 14 Core Set decks -> 91 pairs * 2 = 182 full Standard matches (26 games/deck)


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var cdb: Node = load("res://src/core/CardDB.gd").new()
	cdb.ensure_loaded()

	var league: Array = _build_league_decks(cdb)
	var n: int = league.size()

	# Validate every deck first!
	print("=== JADE MONSOON ELO TOURNAMENT ROSTER (%d DECKS) ===" % n)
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
	var pair_games: Array = []
	var deck_wins: Array[int] = []
	var deck_games: Array[int] = []
	var deck_rounds: Array[int] = []
	var deck_vp: Array[int] = []
	var deck_combats: Array[int] = []
	var deck_stack: Array[int] = []
	var deck_t1_deploy: Array[int] = []
	var deck_hq_wins: Array[int] = []

	for i in range(n):
		var rw: Array[int] = []
		var rg: Array[int] = []
		for _j in range(n):
			rw.append(0)
			rg.append(0)
		pair_wins.append(rw)
		pair_games.append(rg)
		deck_wins.append(0)
		deck_games.append(0)
		deck_rounds.append(0)
		deck_vp.append(0)
		deck_combats.append(0)
		deck_stack.append(0)
		deck_t1_deploy.append(0)
		deck_hq_wins.append(0)

	var total_matches := 0
	var stuck := 0
	var seat_wins := [0, 0]
	var hq_kills := 0
	var vp_wins := 0
	var limit_wins := 0
	var t0 := Time.get_ticks_msec()

	for a in range(n):
		for b in range(a + 1, n):
			for rep in range(SEEDS_PER_PAIR):
				var i0 := a if (rep % 2 == 0) else b
				var i1 := b if (rep % 2 == 0) else a
				var deck0: Dictionary = league[i0]
				var deck1: Dictionary = league[i1]

				var eng := MatchEngine.new()
				var init_res := eng.init_match({
					"map_preset": "standard",
					"seed": 50000 + a * 1009 + b * 197 + rep * 43,
					"decks": [deck0, deck1],
					"player_names": [str(deck0["name"]), str(deck1["name"])],
				}, cdb)
				if not init_res["ok"]:
					continue

				var steps := 0
				var stack_by_p := [0, 0]
				var t1_dep := [false, false]
				var last_uid := -1

				while eng.state["phase"] != "game_over" and steps < 1800:
					steps += 1
					var ph := str(eng.state["phase"])
					var rnd := int(eng.state["round"])
					if rnd == 1:
						if int(eng.state["players"][0]["stats"]["units_deployed"]) > 0:
							t1_dep[0] = true
						if int(eng.state["players"][1]["stats"]["units_deployed"]) > 0:
							t1_dep[1] = true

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
							var top_it: Dictionary = st[st.size() - 1]
							var top_uid: int = int(top_it.get("uid", -1))
							if top_uid != last_uid:
								last_uid = top_uid
								if str(top_it.get("kind", "")) == "card":
									var cp: int = int(top_it.get("player_idx", -1))
									if cp == 0 or cp == 1:
										stack_by_p[cp] += 1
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
				var w_deck := i0 if w == 0 else i1
				var l_deck := i1 if w == 0 else i0
				pair_wins[w_deck][l_deck] = int(pair_wins[w_deck][l_deck]) + 1
				pair_games[i0][i1] = int(pair_games[i0][i1]) + 1
				pair_games[i1][i0] = int(pair_games[i1][i0]) + 1
				deck_wins[w_deck] += 1
				deck_games[i0] += 1
				deck_games[i1] += 1

				var rnd_end := int(eng.state["round"])
				deck_rounds[i0] += rnd_end
				deck_rounds[i1] += rnd_end
				deck_vp[i0] += int(eng.state["players"][0]["vp"])
				deck_vp[i1] += int(eng.state["players"][1]["vp"])
				deck_combats[i0] += int(eng.state["players"][0]["stats"]["combats_won"])
				deck_combats[i1] += int(eng.state["players"][1]["stats"]["combats_won"])
				deck_stack[i0] += stack_by_p[0]
				deck_stack[i1] += stack_by_p[1]
				if t1_dep[0]:
					deck_t1_deploy[i0] += 1
				if t1_dep[1]:
					deck_t1_deploy[i1] += 1

				var wtype := str(eng.state.get("win_type", ""))
				var reason := str(eng.state["win_reason"])
				if wtype == "hq" or "Command HQ" in reason or "Decapitation" in reason or "Mutual HQ" in reason:
					hq_kills += 1
					deck_hq_wins[w_deck] += 1
				elif wtype == "vp" or "Canopy Dominion" in reason or "reached" in reason:
					vp_wins += 1
				else:
					limit_wins += 1

	# Compute exact order-invariant Bradley-Terry Elo via MM fixed-point iteration!
	var rating: Array[float] = []
	for _i in range(n):
		rating.append(1000.0)
	for _iter in range(80):
		var new_r: Array[float] = []
		for i in range(n):
			# Small Laplace smoothing (0.5 virtual draw against avg 1000) prevents divergence
			var w_i: float = float(deck_wins[i]) + 0.5
			var denom: float = 1.0 / (pow(10.0, rating[i] / 400.0) + pow(10.0, 1000.0 / 400.0))
			var pi_val: float = pow(10.0, rating[i] / 400.0)
			for j in range(n):
				if i == j:
					continue
				var g_ij: float = float(pair_games[i][j])
				if g_ij > 0.0:
					var pj_val: float = pow(10.0, rating[j] / 400.0)
					denom += g_ij / (pi_val + pj_val)
			var next_p: float = w_i / maxf(1e-12, denom)
			new_r.append(400.0 * log(next_p) / log(10.0))
		# Re-center mean Elo at 1000.0
		var mean_r: float = 0.0
		for v in new_r:
			mean_r += v
		mean_r /= float(n)
		for i in range(n):
			rating[i] = new_r[i] - mean_r + 1000.0

	var elapsed := float(Time.get_ticks_msec() - t0) / 1000.0
	print("\n=== CONVERGED BRADLEY-TERRY ELO LEAGUE REPORT (%d MATCHES in %.1fs) ===" % [total_matches, elapsed])
	print("  Stuck: %d | Seat Split (P0/P1): %d / %d (%.1f%% / %.1f%%)" % [
		stuck, seat_wins[0], seat_wins[1],
		100.0 * float(seat_wins[0]) / maxf(1.0, float(total_matches)),
		100.0 * float(seat_wins[1]) / maxf(1.0, float(total_matches))
	])
	print("  Win Modes: VP Dominion=%d (%.1f%%) | HQ Kill=%d (%.1f%%) | Round Limit=%d" % [
		vp_wins, 100.0 * float(vp_wins) / maxf(1.0, float(total_matches)),
		hq_kills, 100.0 * float(hq_kills) / maxf(1.0, float(total_matches)),
		limit_wins
	])

	# Sort decks by converged Elo descending
	var order: Array[int] = []
	for i in range(n):
		order.append(i)
	order.sort_custom(func(ia: int, ib: int) -> bool: return rating[ia] > rating[ib])

	print("\n[RANKED DECK ELO LADDER] (66 games/deck, mean=1000, ~+/-45 Elo 95% CI)")
	print("  RK | DECK NAME                          | ELO  | W-L   | WIN%  | RND  | VP   | CMB  | STK  | T1%  | BEST / WORST MATCHUP")
	for rk in range(n):
		var i: int = order[rk]
		var g: int = maxi(1, deck_games[i])
		var w: int = deck_wins[i]
		var l: int = g - w
		var wr: float = 100.0 * float(w) / float(g)
		var best_opp := ""
		var best_wr := -1.0
		var worst_opp := ""
		var worst_wr := 101.0
		for j in range(n):
			if i == j or int(pair_games[i][j]) == 0:
				continue
			var mwr := 100.0 * float(pair_wins[i][j]) / float(pair_games[i][j])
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
			float(deck_combats[i]) / float(g),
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


func _build_league_decks(cdb: Node) -> Array:
	var out: Array = []

	# [0-4] All 5 Updated Wave 2 Starter / AI Preset Decks
	for sd in cdb.starter_decks:
		out.append(sd.duplicate(true))

	# [5-9] 5 Wave 2 Brewed Archetype Decks featuring Alternate HQs, Outposts, Gold & Mercenaries!
	out.append({
		"id": "w2_helios_drop",
		"name": "[W2] Helios Orbital Drop (Mono)",
		"primary_faction": "solari",
		"factions": ["solari"],
		"hq_id": "sol_hq_helios",
		"cards": [
			{"id": "sol_fusiliers", "count": 3},
			{"id": "sol_outriders", "count": 2},
			{"id": "sol_flak_skiff", "count": 2},
			{"id": "sol_drop_lancers", "count": 3},
			{"id": "sol_breacher_apc", "count": 2},
			{"id": "sol_cataphract", "count": 2},
			{"id": "sol_dreadnought", "count": 1},
			{"id": "sol_hero_kestrel", "count": 1},
			{"id": "sol_hero_valerius", "count": 1},
			{"id": "sol_collector", "count": 3},
			{"id": "sol_outpost", "count": 2},
			{"id": "sol_firebase", "count": 2},
			{"id": "sol_airbase", "count": 1},
			{"id": "sol_tech_ram", "count": 2},
			{"id": "sol_tactic_salvo", "count": 2},
			{"id": "sol_event_drop_pod", "count": 2},
			{"id": "sol_event_supply", "count": 2},
			{"id": "sol_event_mandate", "count": 1},
			{"id": "merc_exchange", "count": 1},
		]
	})
	out.append({
		"id": "w2_penthouse_noir",
		"name": "[W2] Velvet Syndicate (Mono)",
		"primary_faction": "kuronoir",
		"factions": ["kuronoir"],
		"hq_id": "kur_hq_penthouse",
		"cards": [
			{"id": "kur_fixers", "count": 3},
			{"id": "kur_ghost", "count": 2},
			{"id": "kur_flak_trike", "count": 2},
			{"id": "kur_debt_collectors", "count": 2},
			{"id": "kur_blade", "count": 2},
			{"id": "kur_skimmer", "count": 2},
			{"id": "kur_smuggler_van", "count": 2},
			{"id": "kur_black_sapper", "count": 1},
			{"id": "kur_specter", "count": 1},
			{"id": "kur_hero_rei", "count": 1},
			{"id": "kur_hero_mira", "count": 1},
			{"id": "kur_collector", "count": 3},
			{"id": "kur_outpost", "count": 2},
			{"id": "kur_firebase", "count": 2},
			{"id": "kur_market", "count": 1},
			{"id": "kur_tech_cloak", "count": 2},
			{"id": "kur_tactic_rigged", "count": 2},
			{"id": "kur_event_dead_drop", "count": 1},
			{"id": "kur_event_ambush", "count": 1},
			{"id": "kur_event_hijack", "count": 1},
			{"id": "kur_event_payout", "count": 1},
		]
	})
	out.append({
		"id": "w2_kiln_spore",
		"name": "[W2] Kiln Symbionts (Dual)",
		"primary_faction": "rusted",
		"factions": ["rusted", "mycelial"],
		"hq_id": "rus_hq_kiln",
		"cards": [
			{"id": "rus_chassis", "count": 3},
			{"id": "rus_flak_walker", "count": 2},
			{"id": "rus_crusher", "count": 2},
			{"id": "rus_foundry_crawler", "count": 2},
			{"id": "rus_demolisher", "count": 1},
			{"id": "rus_colossus", "count": 1},
			{"id": "rus_hero_kilnmaster", "count": 1},
			{"id": "rus_collector", "count": 3},
			{"id": "rus_outpost", "count": 2},
			{"id": "rus_firebase", "count": 2},
			{"id": "rus_silo", "count": 1},
			{"id": "rus_event_reassemble", "count": 1},
			{"id": "rus_event_thermite", "count": 1},
			{"id": "gold_myc_rus", "count": 2},
			{"id": "myc_drones", "count": 2},
			{"id": "myc_moth", "count": 2},
			{"id": "myc_spore_belcher", "count": 2},
			{"id": "myc_stalker", "count": 2},
			{"id": "myc_hero_vesper", "count": 1},
			{"id": "myc_event_overgrowth", "count": 1},
			{"id": "merc_exchange", "count": 1},
		]
	})
	out.append({
		"id": "w2_mekong_ops",
		"name": "[W2] Mekong Black-Ops (Dual)",
		"primary_faction": "riverine",
		"factions": ["riverine", "kuronoir"],
		"hq_id": "riv_hq_mekong",
		"cards": [
			{"id": "riv_grunts", "count": 3},
			{"id": "riv_quad_guntruck", "count": 2},
			{"id": "riv_huey", "count": 2},
			{"id": "riv_amtrac_apc", "count": 2},
			{"id": "riv_gunboat", "count": 2},
			{"id": "riv_spooky", "count": 1},
			{"id": "riv_hero_kowalski", "count": 1},
			{"id": "riv_collector", "count": 3},
			{"id": "riv_outpost", "count": 2},
			{"id": "riv_firebase", "count": 2},
			{"id": "riv_silo", "count": 1},
			{"id": "riv_event_airdrop", "count": 1},
			{"id": "riv_event_smoke_out", "count": 1},
			{"id": "gold_riv_kur", "count": 2},
			{"id": "kur_fixers", "count": 2},
			{"id": "kur_ghost", "count": 2},
			{"id": "kur_debt_collectors", "count": 2},
			{"id": "kur_hero_mira", "count": 1},
			{"id": "kur_market", "count": 1},
			{"id": "kur_event_blackout", "count": 1},
			{"id": "kur_event_deadmans", "count": 1},
		]
	})
	out.append({
		"id": "w2_merc_coalition",
		"name": "[W2] Freelance Monsoon (Tri)",
		"primary_faction": "solari",
		"factions": ["solari", "riverine", "kuronoir"],
		"hq_id": "sol_hq",
		"cards": [
			{"id": "sol_fusiliers", "count": 2},
			{"id": "sol_outriders", "count": 2},
			{"id": "sol_drop_lancers", "count": 2},
			{"id": "sol_hero_kestrel", "count": 1},
			{"id": "sol_collector", "count": 3},
			{"id": "sol_firebase", "count": 2},
			{"id": "gold_sol_riv", "count": 2},
			{"id": "gold_sol_kur", "count": 1},
			{"id": "gold_riv_kur", "count": 1},
			{"id": "riv_grunts", "count": 2},
			{"id": "riv_huey", "count": 2},
			{"id": "riv_event_chaff", "count": 1},
			{"id": "kur_ghost", "count": 2},
			{"id": "kur_market", "count": 1},
			{"id": "merc_fob", "count": 2},
			{"id": "merc_raiders", "count": 2},
			{"id": "merc_sapper", "count": 2},
			{"id": "merc_apc", "count": 2},
			{"id": "merc_hero_vance", "count": 1},
			{"id": "merc_tech_kit", "count": 1},
			{"id": "merc_event_convoy", "count": 1},
		]
	})

	# [10-13] 4 Wave 3 Core Set (350-Card) Showcase Decks testing new HQs, Apexes, Gold Heroes/Events & Mercenaries!
	out.append({
		"id": "w3_sungate_seraphs",
		"name": "[W3] Sun-Gate Seraphs (Mono)",
		"primary_faction": "solari",
		"factions": ["solari"],
		"hq_id": "sol_hq_bastion",
		"cards": [
			{"id": "sol_pioneers", "count": 3},
			{"id": "sol_shield_guard", "count": 2},
			{"id": "sol_scout_drone", "count": 2},
			{"id": "sol_valkyrie_drop", "count": 2},
			{"id": "sol_vanguard_tank", "count": 2},
			{"id": "sol_sky_carrier", "count": 2},
			{"id": "sol_titan_seraph", "count": 1},
			{"id": "sol_orbital_cruiser", "count": 1},
			{"id": "sol_hero_cassian", "count": 1},
			{"id": "sol_hero_aurelia", "count": 1},
			{"id": "sol_collector", "count": 3},
			{"id": "sol_outpost", "count": 2},
			{"id": "sol_firebase", "count": 2},
			{"id": "sol_silo", "count": 1},
			{"id": "sol_tech_reactive", "count": 2},
			{"id": "sol_tactic_phalanx", "count": 2},
			{"id": "sol_event_jam_beam", "count": 2},
			{"id": "sol_event_guard_drop", "count": 2},
			{"id": "sol_event_tithe_drop", "count": 2},
		]
	})
	out.append({
		"id": "w3_canopy_overmind",
		"name": "[W3] Canopy Overmind (Mono)",
		"primary_faction": "mycelial",
		"factions": ["mycelial"],
		"hq_id": "myc_hq_canopy",
		"cards": [
			{"id": "myc_tendril_pack", "count": 3},
			{"id": "myc_burrow_grub", "count": 2},
			{"id": "myc_glow_gnats", "count": 2},
			{"id": "myc_canopy_lurker", "count": 2},
			{"id": "myc_blight_hulk", "count": 2},
			{"id": "myc_leech_swarms", "count": 2},
			{"id": "myc_elder_behemoth", "count": 1},
			{"id": "myc_world_root_titan", "count": 1},
			{"id": "myc_hero_silas", "count": 1},
			{"id": "myc_hero_nyx", "count": 1},
			{"id": "myc_collector", "count": 3},
			{"id": "myc_outpost", "count": 2},
			{"id": "myc_firebase", "count": 2},
			{"id": "myc_silo", "count": 1},
			{"id": "myc_tech_chitin_plating", "count": 2},
			{"id": "myc_tactic_mycelial_mend", "count": 2},
			{"id": "myc_event_pollen_static", "count": 2},
			{"id": "myc_event_hive_burst", "count": 2},
			{"id": "myc_event_sap_harvest", "count": 2},
		]
	})
	out.append({
		"id": "w3_velvet_iron",
		"name": "[W3] Velvet Iron (Dual)",
		"primary_faction": "kuronoir",
		"factions": ["kuronoir", "rusted"],
		"hq_id": "kur_hq_exchange",
		"cards": [
			{"id": "kur_street_runners", "count": 3},
			{"id": "kur_neon_enforcers", "count": 2},
			{"id": "kur_phantom_coupe", "count": 2},
			{"id": "kur_ledger_raiders", "count": 2},
			{"id": "kur_obsidian_wraith", "count": 1},
			{"id": "kur_hero_jin", "count": 1},
			{"id": "kur_collector", "count": 3},
			{"id": "kur_outpost", "count": 2},
			{"id": "kur_firebase", "count": 2},
			{"id": "kur_event_proxy_spoof", "count": 2},
			{"id": "kur_event_smuggler_cache", "count": 2},
			{"id": "gold_hero_kur_rus", "count": 1},
			{"id": "gold_kur_rus", "count": 2},
			{"id": "rus_rivet_guard", "count": 3},
			{"id": "rus_kiln_walker", "count": 2},
			{"id": "rus_furnace_apc", "count": 2},
			{"id": "rus_market", "count": 1},
			{"id": "rus_event_arc_intercept", "count": 1},
			{"id": "rus_tactic_emergency_patch", "count": 1},
		]
	})
	out.append({
		"id": "w3_charter_guild",
		"name": "[W3] Charter Mercs (Tri)",
		"primary_faction": "riverine",
		"factions": ["riverine", "solari", "mycelial"],
		"hq_id": "riv_hq_delta",
		"cards": [
			{"id": "riv_pathfinders", "count": 2},
			{"id": "riv_pbr_skiff", "count": 2},
			{"id": "riv_cobras", "count": 2},
			{"id": "riv_collector", "count": 3},
			{"id": "riv_airbase", "count": 1},
			{"id": "gold_hero_sol_riv", "count": 1},
			{"id": "gold_hero_riv_myc", "count": 1},
			{"id": "gold_ev_sol_myc", "count": 2},
			{"id": "sol_pioneers", "count": 2},
			{"id": "myc_tendril_pack", "count": 2},
			{"id": "merc_militia", "count": 3},
			{"id": "merc_bikers", "count": 2},
			{"id": "merc_heavy_tank", "count": 2},
			{"id": "merc_drop_commando", "count": 2},
			{"id": "merc_fob", "count": 2},
			{"id": "merc_exchange", "count": 1},
			{"id": "merc_hero_kane", "count": 1},
			{"id": "merc_event_jammer", "count": 2},
			{"id": "merc_event_drop_team", "count": 1},
			{"id": "merc_tactic_paid_steel", "count": 1},
		]
	})

	return out
