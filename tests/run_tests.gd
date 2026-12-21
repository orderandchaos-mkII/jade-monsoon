extends SceneTree

## Headless verification test suite for Jade Monsoon core engine.
## Run with: godot --headless --path . --script res://tests/run_tests.gd

var _passed := 0
var _failed := 0


func _assert(cond: bool, msg: String) -> void:
	if cond:
		_passed += 1
		print("  [PASS] ", msg)
	else:
		_failed += 1
		printerr("  [FAIL] ", msg)


func _initialize() -> void:
	print("=== JADE MONSOON HEADLESS TEST SUITE ===")
	var card_db = root.get_node_or_null("CardDB")
	if card_db == null:
		card_db = load("res://src/core/CardDB.gd").new()
		root.add_child(card_db)
	card_db.ensure_loaded()

	_test_card_db(card_db)
	_test_wardeck_validator(card_db)
	_test_hex_math()
	_test_map_generator()
	_test_match_flow_and_fow(card_db)
	_test_combat_and_priority(card_db)
	_test_profile_and_packs()
	_test_ai_vs_ai_simulation(card_db)

	print("=== RESULTS: %d passed, %d failed ===" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _test_card_db(card_db: Node) -> void:
	print("\n[1] Testing CardDB & Starter Decks...")
	_assert(card_db.factions.size() == 5, "Loaded 5 factions")
	_assert(card_db.cards.size() == 350, "Loaded 350 distinct Core Set cards (found %d)" % card_db.cards.size())
	var art_loaded_ok := 0
	var unique_art_ok := 0
	var depth_split_ok := 0
	for c in card_db.card_list:
		var cid := str(c["id"])
		if card_db.get_card_art(cid) != null:
			art_loaded_ok += 1
		if FileAccess.file_exists("res://assets/art/cards/%s.png" % cid) and card_db.get_card_art(cid) != null:
			unique_art_ok += 1
		if card_db.get_card_depth(cid) != null and card_db.get_card_fg(cid) != null and card_db.get_card_bg(cid) != null:
			depth_split_ok += 1
	_assert(art_loaded_ok == 350, "All %d/350 cards resolve painted artwork cleanly" % art_loaded_ok)
	_assert(unique_art_ok == 350, "Complete 350-card Core Set bespoke artwork loaded (%d/350 unique PNGs on disk)" % unique_art_ok)
	_assert(depth_split_ok == 350, "All %d/350 cards have neural Depth Field + FG cutout + BG inpaint loaded" % depth_split_ok)
	var ter_ok := 0
	for tid in ["canopy", "river", "spore", "ridge", "clearing", "ruins", "hex_grove", "hex_enclave", "hex_fog_canopy"]:
		if card_db.get_terrain_art(tid) != null:
			ter_ok += 1
	_assert(ter_ok == 9, "All %d/9 painted hex terrain & landmark textures loaded" % ter_ok)
	_assert(card_db.starter_decks.size() == 5, "Loaded 5 starter/preset decks")
	for d in card_db.starter_decks:
		var res := WardeckValidator.validate(d, card_db, 200)
		_assert(res["valid"], "Starter deck '%s' is legal (%d cards, %d pts) %s" % [
			d["name"], int(res["stats"]["card_count"]), int(res["stats"]["points"]), str(res["errors"])
		])


func _test_wardeck_validator(card_db: Node) -> void:
	print("\n[2] Testing 1-3 Faction Wardeck Rules & Deck Codes...")
	# Test deck code round-trip
	var orig: Dictionary = card_db.starter_decks[1]
	var code := WardeckValidator.encode_deck_code(orig)
	_assert(code.begins_with("JM1:"), "Deck code has JM1 prefix")
	var decoded := WardeckValidator.decode_deck_code(code)
	_assert(decoded["hq_id"] == orig["hq_id"] and decoded["factions"].size() == 2, "Deck code round-trips cleanly")

	# Test Tri-faction forbidding Tier III card
	var bad_tri: Dictionary = card_db.starter_decks[4].duplicate(true)
	bad_tri["cards"].append({"id": "riv_spooky", "count": 1}) # Tier 3!
	var res_tri := WardeckValidator.validate(bad_tri, card_db, 200)
	_assert(not res_tri["valid"], "Tri-faction rejects Tier III card")

	# Test Dual-faction forbidding secondary Tier III card
	var bad_dual: Dictionary = card_db.starter_decks[1].duplicate(true)
	bad_dual["cards"].append({"id": "kur_specter", "count": 1}) # Secondary Tier 3!
	var res_dual := WardeckValidator.validate(bad_dual, card_db, 200)
	_assert(not res_dual["valid"], "Dual-faction rejects secondary Tier III card")

	# Test 4-faction rejection
	var bad_quad: Dictionary = bad_tri.duplicate(true)
	bad_quad["factions"].append("solari")
	var res_quad := WardeckValidator.validate(bad_quad, card_db, 200)
	_assert(not res_quad["valid"], "Rejects 4-faction deck")

	# Test Neutral Mercenary legality in any Mono deck & Dual-Faction Gold rejection in Mono
	var mono_with_merc: Dictionary = card_db.starter_decks[0].duplicate(true)
	mono_with_merc["cards"].append({"id": "merc_fob", "count": 1})
	var res_merc := WardeckValidator.validate(mono_with_merc, card_db, 200)
	_assert(res_merc["valid"], "Neutral Mercenary card is legal in Mono-faction Wardeck")

	var mono_with_gold: Dictionary = card_db.starter_decks[0].duplicate(true)
	mono_with_gold["cards"].append({"id": "gold_sol_riv", "count": 1})
	var res_gold := WardeckValidator.validate(mono_with_gold, card_db, 200)
	_assert(not res_gold["valid"], "Mono-faction deck rejects Dual-Faction Coalition Gold card")


func _test_hex_math() -> void:
	print("\n[3] Testing HexMath Coordinates & Distance...")
	var a := Vector2i(3, 4)
	var b := Vector2i(5, 4)
	_assert(HexMath.distance(a, b) == 2, "Horizontal distance (3,4)->(5,4) == 2")
	var px := HexMath.hex_to_pixel(Vector2i(6, 5), 42.0)
	var back := HexMath.pixel_to_hex(px, 42.0)
	_assert(back == Vector2i(6, 5), "Pixel <-> Hex round-trip exact at (6,5)")
	var nbs := HexMath.neighbors(Vector2i(4, 4), 13, 9)
	_assert(nbs.size() == 6, "Interior hex has 6 neighbors")


func _test_map_generator() -> void:
	print("\n[4] Testing MapGenerator Fairness & Determinism...")
	var m1 := MapGenerator.generate("standard", 424242)
	var m2 := MapGenerator.generate("standard", 424242)
	_assert(m1["width"] == 13 and m1["height"] == 9, "Standard map is 13x9")
	_assert(m1["tiles"].size() == 117, "Standard map has 117 hex tiles")
	_assert(m1["tiles"]["6,4"]["terrain"] == m2["tiles"]["6,4"]["terrain"], "Same seed produces deterministic map")
	var grove_count := 0
	for t in m1["tiles"].values():
		if t["is_grove"]:
			grove_count += 1
	_assert(grove_count == 5, "Standard map places 5 contested Resin Groves")


func _test_match_flow_and_fow(card_db: Node) -> void:
	print("\n[5] Testing MatchEngine Lifecycle, Initiative, Supply & Fog of War...")
	var eng := MatchEngine.new()
	var init_res := eng.init_match({
		"map_preset": "standard",
		"seed": 1998,
		"decks": [card_db.starter_decks[0], card_db.starter_decks[1]],
		"player_names": ["Spike", "Faye"],
	}, card_db)
	_assert(init_res["ok"], "Match initialized successfully")
	_assert(eng.state["phase"] == "initiative_bid", "Starts in secret initiative_bid phase")

	# Verify FoW hides opponent hand & bid before resolution
	var b0 := eng.execute_action(0, {"type": "BID_INITIATIVE", "bid": {"juice": 1}})
	_assert(b0["ok"], "Player 0 submits secret bid")
	var view1 := eng.get_view_for_player(1)
	_assert(not view1["initiative"]["bids"].has(0), "FogOfWar hides Player 0's secret bid from Player 1")
	_assert(view1["players"][0]["hand"].is_empty(), "FogOfWar hides Player 0's hand cards from Player 1")
	_assert(view1["players"][0]["hand_count"] == 6, "FogOfWar still exposes Player 0's hand count (6)")

	var b1 := eng.execute_action(1, {"type": "BID_INITIATIVE", "bid": {}})
	_assert(b1["ok"], "Player 1 submits secret bid -> resolves initiative")
	_assert(eng.state["phase"] == "action", "Transitioned to action phase")
	var active := int(eng.state["active_player"])
	_assert(int(eng.state["players"][active]["ap"]) == MatchEngine.WINNER_AP, "Initiative winner gets 10 AP")
	_assert(int(eng.state["players"][1 - active]["ap"]) == MatchEngine.RUNNERUP_AP, "Runner-up gets 7 AP")

	# Test deploying an affordable unit from active player's hand onto their HQ
	var hq_key := str(eng.state["players"][active]["hq_key"])
	var deploy_idx := -1
	for i in range(eng.state["players"][active]["hand"].size()):
		var c: Dictionary = eng.state["players"][active]["hand"][i]
		if c["card_type"] == "unit" and eng._can_afford(eng.state["players"][active]["resources"], c.get("cost", {})):
			deploy_idx = i
			break
	if deploy_idx >= 0:
		var dep := eng.execute_action(active, {"type": "DEPLOY_CARD", "card_index": deploy_idx, "target_key": hq_key})
		_assert(dep["ok"], "Deployed affordable unit card onto HQ (%s)" % str(dep.get("error", "ok")))
		_assert(eng.state["armies"].size() == 1, "Army created on board")

	# Verify Spy Intel reveal in FogOfWar
	eng.state["players"][1]["spy_intel_rounds"] = 2
	var spy_view := eng.get_view_for_player(1)
	_assert(bool(spy_view["players"][0]["intel_revealed"]) and not spy_view["players"][0]["hand"].is_empty(), "Active Spy Intel reveals opponent hand cards")
	eng.state["players"][1]["spy_intel_rounds"] = 0

	# End both turns -> verify Round 2 upkeep + resource harvest
	_assert(eng.execute_action(active, {"type": "END_ACTION_PHASE"})["ok"], "First player ends turn")
	var second := int(eng.state["active_player"])
	_assert(second == 1 - active, "Turn passed to second player")
	_assert(eng.execute_action(second, {"type": "END_ACTION_PHASE"})["ok"], "Second player ends turn")
	_assert(int(eng.state["round"]) == 2 and eng.state["phase"] == "initiative_bid", "Advanced cleanly to Round 2 bidding")


func _test_combat_and_priority(card_db: Node) -> void:
	print("\n[6] Testing Front/Back Row Combat & Defender's Prerogative...")
	# Verify formation rule: Front Row > Back Row
	var units := [
		card_db.get_card("sol_howitzer").duplicate(true),
		card_db.get_card("sol_howitzer").duplicate(true),
		card_db.get_card("sol_fusiliers").duplicate(true),
		card_db.get_card("sol_cataphract").duplicate(true),
	]
	var form := CombatResolver.build_formation(units)
	_assert(form["front"].size() > form["back"].size(), "Formation guarantees Front (%d) > Back (%d)" % [form["front"].size(), form["back"].size()])

	# Set up adjacent opposing armies with Heroes (Fate > 0) to trigger Defender's Prerogative
	var eng := MatchEngine.new()
	eng.init_match({
		"map_preset": "blitz",
		"seed": 777,
		"decks": [card_db.starter_decks[0], card_db.starter_decks[1]],
		"player_names": ["Alpha", "Beta"],
	}, card_db)
	eng.execute_action(0, {"type": "BID_INITIATIVE", "bid": {"manpower": 2}})
	eng.execute_action(1, {"type": "BID_INITIATIVE", "bid": {}})
	var att := int(eng.state["active_player"])
	var def := 1 - att

	# Spawn test armies adjacent inside supply near att's HQ
	var p_att := HexMath.parse_key(eng.state["players"][att]["hq_key"])
	var p_def := Vector2i(p_att.x + 1, p_att.y)
	var u_att := eng._instantiate_entity(card_db.get_card("riv_gunboat"), att)
	var h_att := eng._instantiate_entity(card_db.get_card("riv_hero_colonel"), att)
	var u_def := eng._instantiate_entity(card_db.get_card("sol_fusiliers"), def)
	var h_def := eng._instantiate_entity(card_db.get_card("sol_hero_kestrel"), def)

	eng.state["armies"]["a_att"] = {"id": "a_att", "owner": att, "x": p_att.x, "y": p_att.y, "units": [u_att], "hero": h_att, "stealthed": false, "moved_this_round": false}
	eng.state["armies"]["a_def"] = {"id": "a_def", "owner": def, "x": p_def.x, "y": p_def.y, "units": [u_def], "hero": h_def, "stealthed": false, "moved_this_round": false}

	var mv := eng.execute_action(att, {"type": "MOVE_ARMY", "army_id": "a_att", "target_key": HexMath.key(p_def)})
	_assert(mv["ok"], "Moving into enemy hex stages a Contested Battle (deferred until after turns)")
	_assert(eng.state["phase"] == "action" and eng.state["contested_battles"].size() == 1, "Battle stays queued while both players finish Action Phases")

	# Seed a Pre-Combat Reinforcement Event + Counter-ECM card so we test the FULL LIFO Combat Stack!
	eng.state["players"][def]["resources"] = {"manpower": 5, "alloy": 5, "juice": 5, "resin": 5}
	eng.state["players"][att]["resources"] = {"manpower": 5, "alloy": 5, "juice": 5, "resin": 5}
	eng.state["players"][def]["hand"].append(card_db.get_card("sol_event_drop_pod").duplicate(true))
	eng.state["players"][att]["hand"].append(card_db.get_card("riv_event_chaff").duplicate(true))
	var drop_idx: int = eng.state["players"][def]["hand"].size() - 1
	var ctr_idx: int = eng.state["players"][att]["hand"].size() - 1

	# Both players end Action Phases -> enters Post-Turn Combat Phase (Window 1: Pre-Combat Stack)!
	eng.execute_action(att, {"type": "END_ACTION_PHASE"})
	eng.execute_action(def, {"type": "END_ACTION_PHASE"})
	_assert(eng.state["phase"] == "combat_priority" and eng.state["combat"]["stage"] == "pre_combat", "Combat opens in Pre-Combat Stack window after both turns")
	_assert(eng.state["combat"]["awaiting_priority"] == "defender", "Defender holds priority first")

	# Defender casts Flash Reinforcement onto Stack -> Attacker responds with Counter-ECM (LIFO)!
	var r_drop := eng.execute_action(def, {"type": "COMBAT_RESPONSE", "choice": "card", "card_index": drop_idx})
	_assert(r_drop["ok"] and eng.state["combat"]["stack"].size() == 1, "Defender places Reinforcement Event onto Combat Stack")
	var r_ctr := eng.execute_action(att, {"type": "COMBAT_RESPONSE", "choice": "card", "card_index": ctr_idx})
	_assert(r_ctr["ok"] and eng.state["combat"]["stack"].size() == 2, "Attacker responds with Counter-ECM on top of LIFO Stack")

	# Pass priority until pre_combat stack resolves & rolls Engagement Dice into post_roll!
	var step_g := 0
	while eng.state["phase"] == "combat_priority" and eng.state["combat"]["stage"] == "pre_combat" and step_g < 8:
		step_g += 1
		var side := str(eng.state["combat"]["awaiting_priority"])
		var pidx := def if side == "defender" else att
		eng.execute_action(pidx, {"type": "COMBAT_RESPONSE", "choice": "pass"})
	_assert(eng.state["combat"]["stage"] == "post_roll", "LIFO Stack resolved cleanly and rolled Engagement Dice into Window 2 (Damage on Stack)")

	# Defender spends 1 Hero Fate on the Damage Stack, then both pass -> Combat resolves cleanly!
	if eng.state["phase"] == "combat_priority" and eng.state["combat"]["awaiting_priority"] == "defender":
		var r_fate := eng.execute_action(def, {"type": "COMBAT_RESPONSE", "choice": "fate"})
		_assert(r_fate["ok"], "Defender spends Hero Fate onto Damage Stack")
	var step_g2 := 0
	while eng.state["phase"] == "combat_priority" and step_g2 < 10:
		step_g2 += 1
		var side2 := str(eng.state["combat"]["awaiting_priority"])
		var pidx2 := def if side2 == "defender" else att
		eng.execute_action(pidx2, {"type": "COMBAT_RESPONSE", "choice": "pass"})
	_assert(eng.state["phase"] == "combat_resolved" and bool(eng.state["combat"]["resolved"]), "Combat resolves into Combat Review phase")
	eng.execute_action(att, {"type": "CONTINUE_COMBAT"})
	_assert(eng.state["phase"] == "initiative_bid" and int(eng.state["round"]) == 2, "Continuing after final contested battle cleanly advances to Round 2")


func _test_profile_and_packs() -> void:
	print("\n[7] Testing Collectible ProfileStore, Packs, Crafting & Rewards...")
	var store = root.get_node_or_null("ProfileStore")
	if store == null:
		store = load("res://src/meta/ProfileStore.gd").new()
	store.reset_for_testing("user://test_profile_tmp.json")
	_assert(int(store.data["scrip"]) == 250, "Fresh profile starts with 250 Scrip")
	_assert(store.data["unopened_packs"].size() == 3, "Fresh profile starts with 3 Welcome Packs")
	_assert(store.data["decks"].size() == 2, "Fresh profile grants 2 playable starter decks")

	var open_res: Dictionary = store.buy_and_open_pack("supply_drop", true)
	_assert(open_res["ok"] and open_res["pulled"].size() == 5, "Opened Welcome Supply Drop (5 cards)")
	_assert(store.data["unopened_packs"].size() == 2, "Unopened pack count decremented to 2")

	var buy_res: Dictionary = store.buy_and_open_pack("faction_kuronoir", false)
	_assert(buy_res["ok"] and buy_res["pulled"].size() == 4, "Purchased Kuro-Noir pack (4 cards)")
	_assert(int(store.data["scrip"]) == 150, "Scrip deducted to 150")

	var craft_res: Dictionary = store.craft_card("myc_stalker")
	_assert(craft_res["ok"], "Crafted card with starting Scrap")

	_assert(store.get_foil_count("riv_hq") == 1 and store.get_foil_count("sol_hero_kestrel") == 1, "Starter profile grants Foil Rare HQs & Heroes")
	var fcraft: Dictionary = store.craft_foil_card("riv_grunts")
	_assert(fcraft["ok"] and store.get_foil_count("riv_grunts") == 1, "Forged Holo Foil copy with Scrap")
	var dec: Dictionary = store.decorate_deck_with_foils(store.get_active_deck())
	_assert(bool(dec.get("hq_foil", false)), "Deck decorated with owned Foil HQ")

	var reward: Dictionary = store.record_match_result({
		"won": true, "vp": 12, "coalition_size": 2,
		"stats": {"covert_ops_succeeded": 1, "enclaves_bribed": 0}
	})
	_assert(int(reward["total_scrip"]) >= 300, "Match rewards + contracts granted (%d Scrip)" % int(reward["total_scrip"]))

	# Verify v3 pre-expansion starter-deck migration adds Outposts, Alt HQs & Mercenaries
	store.data["schema_version"] = 1
	store.data["decks"][0]["cards"] = [{"id": "riv_grunts", "count": 3}]
	store.data["owned_cards"].erase("riv_outpost")
	store.data["owned_cards"].erase("merc_fob")
	store.save_profile()
	store._loaded = false
	store.ensure_loaded()
	_assert(int(store.data.get("schema_version", 0)) == 3 and store.get_owned_count("riv_outpost") >= 2 and store.get_owned_count("merc_fob") >= 2, "ProfileStore v3 migration unlocks Outposts, Mercenaries & updates untouched starter decks")
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://test_profile_tmp.json"))


func _test_ai_vs_ai_simulation(card_db: Node) -> void:
	print("\n[8] Simulating Full AI vs AI Match (Blitz Preset)...")
	var eng := MatchEngine.new()
	eng.init_match({
		"map_preset": "blitz",
		"seed": 2026,
		"decks": [card_db.starter_decks[0], card_db.starter_decks[4]],
		"player_names": ["AI-Riverine", "AI-TriCoalition"],
	}, card_db)

	var safety := 0
	while eng.state["phase"] != "game_over" and safety < 800:
		safety += 1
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
			var side := str(eng.state["combat"]["awaiting_priority"])
			var pidx := int(eng.state["combat"]["defender_idx"]) if side == "defender" else int(eng.state["combat"]["attacker_idx"])
			var cr := eng.execute_action(pidx, SkirmishAI.choose_combat_response(eng, pidx))
			if not cr["ok"]:
				eng.execute_action(pidx, {"type": "COMBAT_RESPONSE", "choice": "pass"})
		elif ph == "action":
			var ap := int(eng.state["active_player"])
			var act := SkirmishAI.choose_next_action(eng, ap)
			var ar := eng.execute_action(ap, act)
			if not ar["ok"]:
				eng.execute_action(ap, {"type": "END_ACTION_PHASE"})

	_assert(eng.state["phase"] == "game_over", "AI vs AI match terminated cleanly in %d steps (Round %d, Reason: %s)" % [
		safety, int(eng.state["round"]), str(eng.state["win_reason"])
	])
	_assert(int(eng.state["winner"]) in [0, 1], "Valid winner determined: Player %d" % (int(eng.state["winner"]) + 1))
