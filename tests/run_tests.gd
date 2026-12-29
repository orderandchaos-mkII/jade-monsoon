extends SceneTree

## Headless verification test suite for Jade Monsoon core engine.
## Run with: godot --headless --path . --script res://tests/run_tests.gd

const Simulation = preload("res://tests/simulation.gd")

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
	var card_db := root.get_node("CardDB")
	card_db.ensure_loaded()

	_test_card_db(card_db)
	_test_wardeck_validator(card_db)
	_test_hex_math()
	_test_map_generator()
	_test_match_flow_and_fow(card_db)
	_test_combat_and_priority(card_db)
	_test_profile_and_packs()
	_test_ai_vs_ai_simulation(card_db)
	_test_scripted_tutorial(card_db)
	_test_advanced_tutorial(card_db)
	_test_1upt_transports_and_air_overflight(card_db)

	print("=== RESULTS: %d passed, %d failed ===" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _test_card_db(card_db: Node) -> void:
	print("\n[1] Testing CardDB & Starter Decks...")
	_assert(card_db.factions.size() == 5, "Loaded 5 factions")
	_assert(card_db.cards.size() == 350, "Loaded 350 distinct Core Set cards (found %d)" % card_db.cards.size())
	for faction in card_db.faction_order:
		var supply := false
		var flak := false
		var counter := false
		for card: Dictionary in card_db.card_list:
			if card.faction != faction or card.rarity != "common":
				continue
			var effect: Dictionary = card.get("effect", {})
			supply = supply or effect.get("type") == "supply_drop"
			counter = counter or effect.get("type") == "counter_top"
			flak = flak or (card.card_type == "unit" and "anti_air" in card.get("abilities", []))
		_assert(supply and flak and counter, "%s has native supply, anti-air and a counter at Common" % faction)
	var missing: Array[String] = []
	var invalid_layers: Array[String] = []
	var single_count := 0
	var missing_rules: Array[String] = []
	for c in card_db.card_list:
		var cid := str(c.id)
		for ability in c.get("abilities", []) + c.get("bonuses", {}).get("abilities", []):
			if not CardText.ABILITIES.has(ability):
				missing_rules.append("%s/%s" % [cid, ability])
		if c.card_type == "facility" and CardText.facility_rule(c).is_empty():
			missing_rules.append(cid)
		if c.has("timing") and not CardText.TIMINGS.has(c.timing):
			missing_rules.append(cid)
		var art: Texture2D = card_db.get_card_art(cid)
		var images: Dictionary = card_db.get_foil_images(cid)
		var fg: Texture2D = images.cutout
		var bg: Texture2D = images.base
		if art == null or images.depth == null or bg == null:
			missing.append(cid)
			continue
		var layers := int(c.get("foil_layers", 2))
		if layers == 1:
			single_count += 1
			if bg != art or fg != null:
				invalid_layers.append(cid)
		elif layers != 2 or fg == null or fg.get_size() != bg.get_size() or not fg.get_image().get_used_rect().has_area():
			invalid_layers.append(cid)
	_assert(missing_rules.is_empty(), "All abilities, facilities and play windows have descriptions. Missing %s" % [missing_rules])
	_assert(missing.is_empty(), "Base and depth images exist for every card. Missing %s" % [missing])
	_assert(invalid_layers.is_empty(), "Foil layers match metadata with visible cutouts. Invalid %s" % [invalid_layers])
	_assert(single_count > 0 and single_count < card_db.card_list.size(), "Tested both foil render paths")
	_assert(card_db._art_cache.size() <= card_db.ART_CACHE_LIMIT, "Art cache stays bounded across the full catalog")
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
	_assert(nbs.is_read_only() and HexMath.neighbors(Vector2i(4, 4), 5, 5).size() == 3,
		"Shared neighbors are immutable and match the board boundaries")
	var radius := HexMath.hexes_in_radius(a, 2, 13, 9)
	_assert(radius.is_read_only() and radius.size() == 19 and HexMath.hexes_in_radius(a, 1, 13, 9).size() == 7,
		"Each radius has its own immutable result")
	_assert(HexMath.hexes_in_radius(a, 2, 4, 5).size() < radius.size(), "Radius queries respect map size")
	var disk := HexMath.radius_keys(a, 2, 13, 9)
	_assert(disk.is_read_only() and disk.size() == radius.size() and disk.has("5,4"),
		"Shared supply disks are immutable and use the same hex geometry")
	_assert(HexMath.distance(Vector2i(3, -1), Vector2i(4, 0)) == 1, "Negative odd rows use the same offset")
	var lines := HexMath.interior_hex_lines(a, b)
	_assert(lines.is_read_only() and lines[0].is_read_only() and lines[0] == [Vector2i(4, 4)],
		"An intervening hex is shared without exposing mutable rays")
	_assert(HexMath.parse_key(HexMath.key(Vector2i(-1, 9))) == Vector2i(-1, 9)
		and HexMath.parse_key("missing") == Vector2i(-1, -1), "Hex keys still handle signed and missing positions")
	var moves := HexMath.compute_reachable(a, 2, false, {}, 13, 9, {}, {}, false, {"4,4": true})
	_assert(not moves.has("4,4") and moves["5,4"].path == [Vector2i(4, 4), b],
		"Armies can pass through a friendly hex without stopping there")
	var river := {"4,4": {"terrain": "river"}}
	_assert(not HexMath.compute_reachable(a, 2, false, river, 13, 9, {}, {}).has("5,4")
		and HexMath.compute_reachable(a, 2, false, river, 13, 9, {}, {}, true)["5,4"].cost == 2,
		"River mastery changes the reachable frontier")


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
	_assert(eng.state["phase"] == "action", "Initiative bidding has ended")
	var active := int(eng.state["active_player"])
	_assert(eng.state.order_phase == "operations" and eng.state.initiative.winner == active, "The winning bidder opens Operations")
	_assert(eng.get_view_for_player(active).order_options.can_act and not eng.get_view_for_player(1-active).has("order_options"),
		"Only the active player receives the legal order summary")
	_assert(not eng.execute_action(1 - active, {"type": "PASS"}).ok, "Opponent cannot pass out of turn")


	# Test deploying an affordable unit from active player's hand onto their HQ
	var hq_key := str(eng.state["players"][active]["hq_key"])
	var deploy_idx := -1
	for i in range(eng.state["players"][active]["hand"].size()):
		var c: Dictionary = eng.state["players"][active]["hand"][i]
		if c["card_type"] == "unit" and MatchEngine.can_afford(eng.state["players"][active]["resources"], c.get("cost", {})):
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

	var first := int(eng.state.active_player)
	_assert(first == 1 - active if deploy_idx >= 0 else first == active, "Deployment hands initiative to the opponent")
	var old_id := int(eng.state.order_id)
	_assert(eng.execute_action(first, {"type": "PASS", "order_id": old_id}).ok, "A pass hands over one decision")
	_assert(eng.state.active_player == 1 - first and eng.state.last_passer == first, "One pass keeps Operations open")
	_assert(eng.execute_action(1 - first, {"type": "DRAW_CARD"}).ok, "A legal order can interrupt a pass")
	_assert(eng.state.active_player == first and eng.state.last_passer == -1, "An intervening order clears the pass")
	_assert(not eng.execute_action(first, {"type": "PASS", "order_id": old_id}).ok and eng.state.last_passer == -1,
		"A delayed duplicate pass cannot spend the next decision")
	_assert(eng.execute_action(first, {"type": "PASS"}).ok and eng.execute_action(1 - first, {"type": "PASS"}).ok,
		"Two consecutive passes close Operations")
	_assert(eng.state.active_player == first and eng.state.order_phase == "attacks" and eng.state.last_passer == -1,
		"The first passer opens Attacks with a fresh pass count")
	_assert(not eng.execute_action(first, {"type": "DRAW_CARD"}).ok and eng.state.active_player == first,
		"Rejected Operations order during Attacks preserves initiative")
	_assert(eng.execute_action(first, {"type": "PASS"}).ok and eng.execute_action(1 - first, {"type": "PASS"}).ok,
		"Two more passes close Attacks")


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
		"scripted_rolls": {"combat_def": [[1]]}, # Give Fate a blank to reroll.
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

	var assault := {"type": "STAGE_ATTACK", "army_id": "a_att", "target_key": HexMath.key(p_def)}
	_assert(not eng.execute_action(att, {"type": "MOVE_ARMY", "army_id": "a_att", "target_key": HexMath.key(p_def)}).ok,
		"A hostile move cannot bypass the Attacks phase")
	_assert(not eng.execute_action(att, assault).ok and eng.get_valid_attack_hexes(att, "a_att").is_empty(),
		"Operations cannot stage a battle, even in range")
	eng.execute_action(att, {"type": "PASS"})
	eng.execute_action(def, {"type": "PASS"})
	_assert(eng.execute_action(att, assault).ok and eng.state.active_player == def, "Staging a battle passes initiative to the defender")
	_assert(eng.state.order_phase == "attacks" and eng.state.contested_battles.size() == 1, "Staged battle waits for both passes")


	# Seed a Pre-Combat Reinforcement Event + Counter-ECM card so we test the FULL LIFO Combat Stack!
	eng.state["players"][def]["resources"] = {"manpower": 5, "alloy": 5, "juice": 5, "resin": 5}
	eng.state["players"][att]["resources"] = {"manpower": 5, "alloy": 5, "juice": 5, "resin": 5}
	eng.state["players"][def]["hand"].append(card_db.get_card("sol_event_drop_pod").duplicate(true))
	eng.state["players"][att]["hand"].append(card_db.get_card("riv_event_chaff").duplicate(true))
	var drop_idx: int = eng.state["players"][def]["hand"].size() - 1
	var ctr_idx: int = eng.state["players"][att]["hand"].size() - 1

	# Two consecutive passes close Attacks and open the combat stack.
	eng.execute_action(def, {"type": "PASS"})
	eng.execute_action(att, {"type": "PASS"})


	_assert(eng.state["phase"] == "combat_priority" and eng.state["combat"]["stage"] == "pre_combat", "Combat opens in Pre-Combat Stack window after both passes")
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
	var store = root.get_node("ProfileStore")
	store.reset_for_testing("user://test_profile_%d.json" % OS.get_process_id())
	_assert(int(store.data["scrip"]) == 250, "Fresh profile starts with 250 Scrip")
	_assert(store.data["unopened_packs"].size() == 3, "Fresh profile starts with 3 Welcome Packs")
	_assert(store.data["decks"].size() == 2, "Fresh profile grants 2 playable starter decks")

	# Verify starter inventory and crafting before a random pack can change either.
	var starting_scrap := int(store.data["scrap"])
	_assert(not store.craft_card("myc_stalker").ok and not store.craft_foil_card("myc_stalker").ok,
		"Starting Scrap cannot unlock cards directly or through foils")
	store.data.shards.uncommon = 2
	var craft_res: Dictionary = store.craft_card("myc_stalker")
	_assert(craft_res.ok and craft_res.cost == 2 and store.get_shard_count("uncommon") == 0,
		"Two matching shards craft a regular copy")

	_assert(store.get_foil_count("riv_hq") == 1 and store.get_foil_count("sol_hero_kestrel") == 1, "Starter profile grants Foil Rare HQs & Heroes")
	var fcraft: Dictionary = store.craft_foil_card("riv_grunts")
	_assert(fcraft["ok"] and store.get_foil_count("riv_grunts") == 1, "Forged Holo Foil copy with Scrap")
	_assert(int(store.data["scrap"]) == starting_scrap - int(fcraft.cost), "Only the foil upgrade deducts Scrap")
	var dec: Dictionary = store.decorate_deck_with_foils(store.get_active_deck())
	_assert(bool(dec.get("hq_foil", false)), "Deck decorated with owned Foil HQ")

	var open_res: Dictionary = store.buy_and_open_pack("supply_drop", true)
	_assert(open_res["ok"] and open_res["pulled"].size() == 5, "Opened Welcome Supply Drop (5 cards)")
	_assert(store.data["unopened_packs"].size() == 2, "Unopened pack count decremented to 2")

	var bad_pack: Dictionary = store.buy_and_open_pack("not_a_pack", false)
	_assert(not bad_pack.ok and int(store.data.scrip) == 250 and int(store.data.stats.packs_opened) == 1, "Unknown packs do not charge Scrip or open a substitute")

	var buy_res: Dictionary = store.buy_and_open_pack("faction_kuronoir", false)
	_assert(buy_res["ok"] and buy_res["pulled"].size() == 4, "Purchased Kuro-Noir pack (4 cards)")
	_assert(int(store.data["scrip"]) == 150, "Scrip deducted to 150")

	var reward: Dictionary = store.record_match_result({
		"won": true, "vp": 12, "coalition_size": 2,
		"stats": {"covert_ops_succeeded": 1, "enclaves_bribed": 0}
	})
	_assert(reward.base_scrip == store.MATCH_SCRIP and reward.win_bonus == store.WIN_SCRIP
		and reward.vp_bonus == store.VP_SCRIP_LIMIT and reward.mission_bonus == 0
		and int(store.data.scrip) == 150 + reward.total_scrip, "Match earnings cap VP and keep unearned mission bonuses separate")

	# Verify v3 pre-expansion starter-deck migration adds Outposts, Alt HQs & Mercenaries
	store.data["schema_version"] = 1
	store.data["decks"][0]["cards"] = [{"id": "riv_grunts", "count": 3}]
	store.data["owned_cards"].erase("riv_outpost")
	store.data["owned_cards"].erase("merc_fob")
	store.save_profile()
	store._loaded = false
	store.ensure_loaded()
	_assert(int(store.data.get("schema_version", 0)) == store.PROFILE_VERSION and store.get_owned_count("riv_outpost") >= 2 and store.get_owned_count("merc_fob") >= 2, "ProfileStore v3 migration unlocks Outposts, Mercenaries & updates untouched starter decks")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(store.save_path))

	store.reset_for_testing()
	store.data.owned_cards["riv_grunts"] = 4
	store.data.owned_cards["riv_hq"] = 4
	store.data.owned_foils["riv_hq"] = 4
	store.data.owned_cards["other_edition"] = 5
	_assert(store._repair_profile() and store.get_owned_count("riv_grunts") == 3
		and store.get_owned_count("riv_hq") == 1 and store.get_foil_count("riv_hq") == 1
		and store.get_owned_count("other_edition") == 5 and store.validate_player_deck(store.get_active_deck(), 200).valid,
		"Repair oversized inventory counts without invalidating a starter deck or rewriting unknown cards")

	_test_field_missions(store)
	_test_shards(store)
	_test_pack_odds(store)
	store._rng.seed = 20261226
	for pack in store.PACK_CATALOG:
		var valid := true
		var allowed := ["rare", "epic"] if pack.faction == "" else ["uncommon", "rare", "epic"]
		for i in range(64):
			store.data.unopened_packs.append(pack.id)
			var result: Dictionary = store.buy_and_open_pack(pack.id, true)
			if not result.ok or result.pulled.size() != pack.count or not result.pulled[-1].card.rarity in allowed:
				valid = false
				break
		_assert(valid, "%s keeps the finale rarity guarantee across 64 packs" % pack.name)


func _test_field_missions(store: Node) -> void:
	const Tasks := preload("res://src/meta/FieldMissions.gd")
	var real_clock: Callable = store.clock
	var monday := Tasks.day_at(Time.get_unix_time_from_datetime_string("2026-12-28T00:00:00"))
	var seconds := [monday * Tasks.DAY_SECONDS]
	store.clock = func(): return seconds[0]
	store.reset_for_testing()
	var board: Dictionary = store.data.missions
	_assert(Tasks.week_start(monday) == monday and board.daily == {"play": 0}
		and board.weekly == {"play": 0, "win": 0}, "Start with one daily and two independent weeklies")
	var initial := board.duplicate(true)
	store.claim_tutorial_reward()
	var quit_reward: Dictionary = store.record_match_result({"won": false, "vp": 12, "win_type": "forfeit"})
	_assert(quit_reward.is_empty() and board == initial, "Drills and concessions do not advance missions")
	var loss: Dictionary = store.record_match_result({"won": false, "vp": 4})
	_assert(loss.mission_bonus == 0 and loss.total_scrip == store.MATCH_SCRIP + 4
		and board.daily.play == 1 and board.weekly.play == 1, "Completed losses earn Scrip and move both counters")
	_assert(loss.completed_missions.is_empty() and loss.mission_progress.size() == 2
		and loss.mission_progress[0].progress == 1 and loss.mission_progress[0].goal == 2
		and loss.mission_progress[1].goal == 10, "Only missions that advanced appear in the receipt")
	seconds[0] += Tasks.DAY_SECONDS - 1
	store.refresh_missions()
	_assert(board.daily.size() == 1, "No early refresh before midnight UTC")
	seconds[0] += 1
	store.refresh_missions()
	_assert(board.daily.size() == 2 and board.daily.play == 1 and board.weekly.play == 1, "A day adds a mission and keeps partial progress")
	var reward: Dictionary = store.record_match_result({"won": false})
	_assert(reward.total_scrip == store.MATCH_SCRIP + Tasks.DAILY_REWARD
		and reward.completed_missions.size() == 1 and reward.completed_missions[0].period == "daily",
		"A daily pays immediately, once")
	_assert(reward.mission_progress.size() == 1 and reward.mission_progress[0].period == "weekly"
		and reward.mission_progress[0].progress == 2, "A paid daily leaves only partial weekly progress to report")
	var paid := board.duplicate(true)
	seconds[0] -= Tasks.DAY_SECONDS
	store.refresh_missions()
	_assert(board == paid, "A backwards clock cannot reopen a paid mission")
	seconds[0] += Tasks.DAY_SECONDS
	_assert(store.record_match_result({"won": false}).mission_bonus == 0,
		"Repeating a completed daily gives only the match payout")
	seconds[0] += 3 * Tasks.DAY_SECONDS
	store.refresh_missions()
	_assert(board.daily.size() == 3 and board.weekly.play == 3, "Three dailies can be banked without resetting the week")
	var victory := {"won": true, "vp": 12, "stats": {"units_deployed": 10, "combats_won": 4}}
	var first: Dictionary = store.record_match_result(victory)
	var second: Dictionary = store.record_match_result(victory)
	_assert(first.mission_bonus + second.mission_bonus == 3 * Tasks.DAILY_REWARD,
		"One or two games can complete all three banked dailies")
	store.record_match_result(victory)
	var weekly: Dictionary = store.record_match_result(victory)
	_assert(weekly.mission_bonus == Tasks.WEEKLY_REWARD and board.weekly.play == 7
		and board.weekly.win == 4, "The win mission pays while participation is still open")
	for i in 2:
		store.record_match_result({"won": false})
	_assert(store.record_match_result({"won": false}).mission_bonus == Tasks.WEEKLY_REWARD
		and store.record_match_result(victory).mission_bonus == 0, "The second weekly pays without resetting the first")
	seconds[0] = (monday + 7) * Tasks.DAY_SECONDS - 1
	store.refresh_missions()
	_assert(board.weekly.play == 10 and board.weekly.win == 4, "Both weekly rewards stay paid through Sunday")
	store.record_match_result({"won": false, "vp": 1, "stats": {"units_deployed": 1, "combats_won": 1}})
	var carried: Dictionary = board.daily.duplicate()
	seconds[0] += 1
	store.refresh_missions()
	_assert(board.weekly == {"play": 0, "win": 0} and board.daily.size() == 3
		and carried.keys().all(func(id): return board.daily[id] == carried[id]), "Monday renews weeklies and carries unfinished dailies")
	var full: Dictionary = board.daily.duplicate()
	seconds[0] += 52 * 7 * Tasks.DAY_SECONDS
	store.refresh_missions()
	_assert(board.daily == full, "Long absences preserve a full bank without granting money or extra slots")
	var all_at_once := {"day": monday, "daily": {"score": 9, "deploy": 7, "attack": 1}, "weekly": {"play": 9, "win": 3}}
	_assert(Tasks.advance(all_at_once, victory).size() == 5 and Tasks.advance(all_at_once, victory).is_empty(),
		"One win can pay five missions exactly once")
	store.clock = real_clock
	store.reset_for_testing()


func _test_shards(store: Node) -> void:
	var db := root.get_node("CardDB")
	for cid in ["riv_grunts", "myc_stalker", "riv_napalm", "sol_dreadnought"]:
		store.reset_for_testing()
		var card: Dictionary = db.get_card(cid)
		var rarity: String = card.rarity
		store.data.owned_cards[cid] = 3
		for grade in store.data.shards:
			store.data.shards[grade] = 0 if grade == rarity else 100
		var quote: Dictionary = store.burn_quote(cid)
		var fake := quote.duplicate()
		fake.scrap = 9999
		var before: Dictionary = store.data.duplicate(true)
		_assert(not store.burn_duplicate(fake).ok and before == store.data, "Altered %s burn quotes are rejected" % rarity)
		var first: Dictionary = store.burn_duplicate(quote)
		_assert(first.ok and store.get_owned_count(cid) == 2 and store.get_shard_count(rarity) == 1
			and store.data.scrap == before.scrap + store.SALVAGE_VALUE[rarity] and not store.burn_duplicate(quote).ok,
			"Burn one %s duplicate exactly once" % rarity)
		before = store.data.duplicate(true)
		_assert(not store.craft_card(cid).ok and store.data == before, "Other shards cannot fill a %s recipe" % rarity)
		var second: Dictionary = store.burn_duplicate(store.burn_quote(cid))
		_assert(second.ok and store.get_owned_count(cid) == 1 and store.burn_quote(cid).is_empty()
			and not store.burn_duplicate({}).ok, "Keep the last %s copy" % rarity)
		_assert(store.craft_card(cid).ok and store.get_owned_count(cid) == 2 and store.get_shard_count(rarity) == 0,
			"Only the correct type of shard pays a %s recipe" % rarity)

		var next: Dictionary = store._collect_pull(card, false)
		var excess: Dictionary = store._collect_pull(card, false)
		_assert(next.shards == 0 and excess.shards == 1 and store.get_shard_count(rarity) == 1
			and store.get_owned_count(cid) == 3, "Only excess %s pulls burn automatically" % rarity)
		for i in 3:
			var foil: Dictionary = store._collect_pull(card, true)
			_assert(not foil.is_new and foil.foils_now == i + 1 and foil.owned_now == 3 and foil.shards == 1
				and foil.salvaged_scrap == store.SALVAGE_VALUE[rarity], "At the cap keep a better finish and burn the replaced %s" % rarity)
		var last: Dictionary = store._collect_pull(card, true)
		_assert(last.shards == 1 and last.salvaged_scrap == store.FOIL_SALVAGE_VALUE[rarity]
			and store.get_shard_count(rarity) == 5 and store.get_foil_count(cid) == 3,
			"An excess %s foil yields one matching shard and foil Scrap" % rarity)
		var foil_quote: Dictionary = store.burn_quote(cid)
		_assert(foil_quote.foil and store.burn_duplicate(foil_quote).ok and store.get_foil_count(cid) == 2
			and store.get_owned_count(cid) == 2, "A spare %s foil can be burned when there are no regular copies" % rarity)
		_assert(store.craft_card(cid).ok and not store.burn_quote(cid).foil and not store.craft_card(cid).ok
			and store.get_foil_count(cid) == 2, "Prefer burning a regular copy and enforce the %s playset limit" % rarity)
	store.reset_for_testing()
	var unowned: Dictionary = db.get_card("sol_college")
	var new_foil: Dictionary = store._collect_pull(unowned, true)
	var repeat: Dictionary = store._collect_pull(unowned, false)
	_assert(new_foil.is_new and not repeat.is_new and repeat.owned_now == 2,
		"Only the first copy of a new card counts, even when the first pull is foil")
	var new_finish: Dictionary = store._collect_pull(db.get_card("myc_drones"), true)
	_assert(not new_finish.is_new and new_finish.foils_now == 1 and new_finish.shards == 0,
		"The first foil of an owned card leaves the distinct card count unchanged")
	var hero: Dictionary = db.get_card("riv_hero_colonel")
	var extra: Dictionary = store._collect_pull(hero, false)
	_assert(extra.shards == 1 and store.burn_quote(hero.id).is_empty() and store.get_owned_count(hero.id) == 1
		and store.get_foil_count(hero.id) == 1 and not store.craft_card(hero.id).ok,
		"A unique hero burns only on an excess pull, never from the collection")
	_assert(store.burn_quote("riv_hq").is_empty() and store.burn_quote("no_card").is_empty()
		and not store.craft_foil_card("no_card").ok, "HQs and unknown cards cannot be burned")
	store.reset_for_testing()


func _test_pack_odds(store: Node) -> void:
	var mixed: Dictionary = store.get_pack_info("supply_drop")
	var river: Dictionary = store.get_pack_info("faction_riverine")
	_assert(store.card_pack_chance("riv_hq", mixed) == 0.0, "Granted HQs never take pack slots")
	_assert(store.card_pack_chance("riv_grunts", river) > store.card_pack_chance("riv_grunts", mixed)
			and store.card_pack_chance("sol_fusiliers", river) < store.card_pack_chance("sol_fusiliers", mixed),
		"Faction weighting improves the odds of a matching card")
	var gold := "gold_sol_riv"
	var owned: Dictionary = store.data.owned_cards
	store.data.owned_cards = {}
	for pack in store.PACK_CATALOG:
		_assert(is_equal_approx(store.first_copy_chance(pack), 1.0), "%s always gives a first copy in an empty collection" % pack.name)
	for card in root.get_node("CardDB").card_list:
		store.data.owned_cards[card.id] = 1
	_assert(store.first_copy_chance(mixed) == 0.0, "A full collection cannot pull a new name")
	store.data.owned_cards.erase(gold)
	for pack in store.PACK_CATALOG:
		_assert(is_equal_approx(store.first_copy_chance(pack), store.card_pack_chance(gold, pack)),
			"%s first-copy odds for a single missing coalition card" % pack.name)
	store.data.owned_cards.erase("riv_grunts")
	var expected := 1.0 - pow(1.0 - 0.5 / 104.0 - 0.06 / 92.0, 4) * (1.0 - 0.81 / 92.0)
	_assert(is_equal_approx(store.first_copy_chance(mixed), expected), "New card odds combine slots, rarities and repeated draws")
	# One missing Common and one missing Rare. Spare shards cannot cross rarities.
	var shards: Dictionary = store.data.shards
	store.data.shards = {"common": 5, "uncommon": 6, "rare": 1, "epic": 10}
	var collection: Dictionary = store.get_collection_progress()
	_assert(collection.craftable_new == 1 and collection.by_rarity.common.craftable_new == 1
		and collection.by_rarity.rare.craftable_new == 0, "Only affordable missing names count towards new crafts")
	store.data.shards.rare = 2
	_assert(store.get_collection_progress().craftable_new == 2, "The last missing names are affordable across both rarities")
	store.data.shards = shards
	store.data.owned_cards = owned
	for target in ["faction_solari", "faction_riverine", "faction_neutral"]:
		_assert(store.card_pack_chance(gold, store.get_pack_info(target)) > store.card_pack_chance(gold, mixed),
			"Coalition card benefits from %s" % target)
	for pack in store.PACK_CATALOG:
		var exact := true
		for final in [false, true]:
			var weights: Dictionary = store.pack_odds(pack.faction, final)
			var counts := {}
			for grade in weights:
				counts[grade] = 0
			for roll in range(1, 101):
				counts[store._rarity_at(weights, roll)] += 1
			exact = exact and counts == weights
		_assert(exact, "%s rolls match the displayed slot odds at all 100 thresholds" % pack.name)
		var previous := 1.0
		for grade in ["common", "uncommon", "rare", "epic"]:
			var eligible: Array = store._pack_pool(grade, pack.faction)
			if eligible.is_empty():
				continue
			var chance: float = store.card_pack_chance(eligible[0].id, pack)
			_assert(chance > 0.0 and chance < previous, "%s · chance for a specific eligible %s decreases" % [pack.name, grade])
			previous = chance


func _test_ai_vs_ai_simulation(card_db: Node) -> void:
	print("\n[8] Simulating Full AI vs AI Match (Blitz Preset)...")
	var ratings := Simulation.ratings([4, 2, 0], 2)
	var swapped := Simulation.ratings([0, 2, 4], 2)
	_assert(ratings[0] > ratings[1] and ratings[1] > ratings[2] and is_finite(ratings[0]) and is_finite(ratings[2]),
		"Round-robin ratings remain finite after a sweep")
	_assert(is_equal_approx(ratings[0], swapped[2]) and is_equal_approx(ratings[1], swapped[1]) and is_equal_approx(ratings[2], swapped[0]),
		"Deck order does not affect simulated ratings")
	var result := Simulation.play(card_db, card_db.starter_decks[0], card_db.starter_decks[4], 2026, "blitz")
	_assert(not result.is_empty(), "Blitz match finished without rejected moves")
	if result.is_empty():
		return
	var state: Dictionary = result.engine.state
	_assert(state.winner in [0, 1] and state.phase == "game_over", "Player %d won in %d steps (round %d, %s)" % [
		state.winner + 1, result.steps, state.round, state.win_reason
	])


func _test_scripted_tutorial(card_db: Node) -> void:
	print("\n[9] Testing Deterministic Field Bootcamp Tutorial with fixed enemy moves...")
	var tut := TutorialController.new()
	_assert(tut.load_script(), "Loaded data/tutorial_boot_camp.json cleanly")

	var eng := MatchEngine.new()
	var init_res := eng.init_match(tut.build_match_config("Cadet"), card_db)
	_assert(init_res["ok"], "Tutorial match initialized on curated 7x5 bootcamp sector")
	_assert(int(eng.state["map"]["width"]) == 7 and int(eng.state["map"]["height"]) == 5, "Tutorial map is compact 7x5")
	_assert(bool(eng.state["reveal_all"]) and bool(eng.state["disable_clock"]), "Tutorial disables clock & reveals map for clear enemy observation")
	var tview0 := eng.get_view_for_player(0)
	_assert(int(tview0.get("viewer", -1)) == 0 and tview0.get("map", {}).get("tiles", {}).size() == 35, "FogOfWar projection works cleanly with reveal_all tutorial mode")

	# Helper to step enemy moves automatically whenever Player 1 needs to act
	var step_enemy := func() -> void:
		var g := 0
		while eng.state["phase"] != "game_over" and g < 20:
			g += 1
			var ph := str(eng.state["phase"])
			var needs := false
			if ph == "initiative_bid" and not bool(eng.state["players"][1]["bid_submitted"]):
				needs = true
			elif ph == "action" and int(eng.state["active_player"]) == 1:
				needs = true
			elif ph == "combat_priority":
				var ps := str(eng.state["combat"].get("awaiting_priority", ""))
				var pp := int(eng.state["combat"]["defender_idx"]) if ps == "defender" else int(eng.state["combat"]["attacker_idx"])
				if pp == 1:
					needs = true
			if not needs:
				break
			var eact := tut.choose_enemy_action(eng)
			var eres := eng.execute_action(1, eact)
			_assert(eres["ok"], "Fixed enemy action executed cleanly (%s)" % str(eact.get("type", "")))
			tut.on_action_executed(eng, 1, eact)

	var play_p0 := func(action: Dictionary) -> Dictionary:
		var chk := tut.validate_player_action(eng, action)
		if not bool(chk.get("ok", false)):
			return chk
		var r := eng.execute_action(0, action)
		if r["ok"]:
			tut.on_action_executed(eng, 0, action)
		return r

	var find_hand_idx := func(cid: String) -> int:
		var h: Array = eng.state["players"][0]["hand"]
		for i in range(h.size()):
			if str(h[i].get("id", "")) == cid:
				return i
		return -1

	var find_army_at := func(tk: String) -> String:
		for aid in eng.state["armies"].keys():
			var a: Dictionary = eng.state["armies"][aid]
			if int(a["owner"]) == 0 and HexMath.key(Vector2i(int(a["x"]), int(a["y"]))) == tk:
				return aid
		return ""

	# Step 01: Verify strict lock rejects 0 bid, then submit 1 MP bid
	_assert(not play_p0.call({"type": "BID_INITIATIVE", "bid": {}})["ok"], "Strict lock rejects wrong 0-bid on Step 01")
	_assert(play_p0.call({"type": "BID_INITIATIVE", "bid": {"manpower": 1}})["ok"], "Step 01: Bid 1 Manpower accepted")
	step_enemy.call()
	_assert(eng.state.order_phase == "operations" and eng.state.active_player == 0, "The scripted initiative roll opens Operations for the player")

	# Step 02: Deploy Field Pump Station (Collector) onto Alloy Node [1,3] -> live Alloy income jumps from +2 -> +5/R!
	var barge_wrong: int = find_hand_idx.call("riv_gunboat")
	_assert(not play_p0.call({"type": "DEPLOY_CARD", "card_index": barge_wrong, "target_key": "1,2"})["ok"], "Strict lock rejects off-script unit on Step 02")
	var col_i: int = find_hand_idx.call("riv_collector")
	_assert(col_i >= 0 and play_p0.call({"type": "DEPLOY_CARD", "card_index": col_i, "target_key": "1,3"})["ok"], "Step 02: Deployed Field Pump Station (Collector) onto Alloy node [1,3]")
	var tv_col := FogOfWar.project_for_player(eng.state, 0)
	step_enemy.call()
	_assert(int(tv_col["players"][0]["income"]["total"]["alloy"]) == 5 and int(tv_col["players"][0]["income"]["active_collectors"]) == 1, "Live HUD income projection jumps Alloy rate from +2/R to +5/R after Collector built")

	# Step 03: Supply Drop spends 1 AL, gains 2 MP and 1 JU and yields initiative.
	var order_before_sd := int(eng.state.order_id)

	var mp_before_sd: int = int(eng.state["players"][0]["resources"]["manpower"])
	var sd_i: int = find_hand_idx.call("riv_event_airdrop")
	_assert(sd_i >= 0 and play_p0.call({"type": "PLAY_SUPPLY_DROP", "card_index": sd_i})["ok"], "Step 03: Fired Sling-Load Supply Drop")
	_assert(eng.state.order_id == order_before_sd + 1 and eng.state.active_player == 1 and eng.state.players[0].resources.manpower == mp_before_sd + 2,
		"Supply Drop adds two manpower and yields initiative")
	step_enemy.call()

	# Step 04: Click DRAW to pull an extra card in Operations
	var hand_before_draw: int = eng.state["players"][0]["hand"].size()
	_assert(play_p0.call({"type": "DRAW_CARD"})["ok"], "Step 04: Drew extra card via DRAW")
	_assert(eng.state["players"][0]["hand"].size() == hand_before_draw + 1, "Hand grew by +1 card cleanly after DRAW")
	step_enemy.call()

	# Step 05: Deploy Delta Monitor Barge to [1,2]
	var barge_i: int = find_hand_idx.call("riv_gunboat")
	_assert(barge_i >= 0 and play_p0.call({"type": "DEPLOY_CARD", "card_index": barge_i, "target_key": "1,2"})["ok"], "Step 05: Deployed Delta Monitor Barge to HQ [1,2]")
	step_enemy.call()

	# Step 06: Deploy Col. Smoke Halvorsen to [1,2]
	var hero_i: int = find_hand_idx.call("riv_hero_colonel")
	_assert(hero_i >= 0 and play_p0.call({"type": "DEPLOY_CARD", "card_index": hero_i, "target_key": "1,2"})["ok"], "Step 06: Deployed Col. 'Smoke' Halvorsen to HQ [1,2]")
	step_enemy.call()

	# Step 07: Move army [1,2] -> [2,2]
	var a12: String = find_army_at.call("1,2")
	_assert(a12 != "" and play_p0.call({"type": "MOVE_ARMY", "army_id": a12, "target_key": "2,2"})["ok"], "Step 07: Marched army [1,2] -> [2,2]")
	step_enemy.call()

	# The enemy has already deployed and seized the grove between player orders.
	_assert(play_p0.call({"type": "PASS"}).ok, "Step 08: Passed Operations")
	step_enemy.call()
	_assert(eng.state.order_phase == "attacks" and play_p0.call({"type": "PASS"}).ok, "Step 09: Passed Attacks")

	step_enemy.call()
	var enemy_on_grove := false
	for a in eng.state["armies"].values():
		if int(a["owner"]) == 1 and HexMath.key(Vector2i(int(a["x"]), int(a["y"]))) == "3,2":
			enemy_on_grove = true
	_assert(enemy_on_grove and int(eng.state["round"]) == 2 and eng.state["phase"] == "initiative_bid", "Fixed enemy deployed Symbiote Striders & seized Resin Grove [3,2] before Round 2")
	_assert(int(eng.state["players"][0]["resources"]["alloy"]) == 5 and int(eng.state["players"][1]["vp"]) == 1, "Round 1 Upkeep paid +5 Alloy from HQ+Collector and scored +1 VP for enemy holding Grove [3,2]")

	# Step 09: Round 2 bid 0 -> scripted win
	_assert(play_p0.call({"type": "BID_INITIATIVE", "bid": {}})["ok"], "Step 10: Submitted 0-resource Round 2 bid")
	step_enemy.call()
	_assert(eng.state["phase"] == "action" and int(eng.state["active_player"]) == 0, "Round 2 Initiative won cleanly")
	_assert(play_p0.call({"type": "PASS"}).ok, "Step 11: Passed Operations before attacking the grove")
	step_enemy.call()
	# Step 12 & 11: Assault [2,2] -> [3,2], End Phase -> enters Battle Arena Pre-Combat!
	var a22: String = find_army_at.call("2,2")
	_assert(a22 != "" and play_p0.call({"type": "STAGE_ATTACK", "army_id": a22, "target_key": "3,2"})["ok"], "Step 12: Staged Contested Battle on [3,2]")
	step_enemy.call()
	_assert(play_p0.call({"type": "PASS"})["ok"], "Step 13: Passed Attacks")
	step_enemy.call()
	_assert(eng.state["phase"] == "combat_priority" and str(eng.state["combat"]["stage"]) == "pre_combat", "Battle Arena opened in Pre-Combat window for player inspection")
	_assert(int(eng.state["combat"]["att_stats"]["atk_dice"]) == 5 and int(eng.state["combat"]["def_stats"]["def_dice"]) == 4, "Literal 1-to-1 dice pools: Barge(3)+Halvorsen(2)=5 ATK vs Striders(2)+Ruins(2)=4 DEF")

	# Step 14: Roll Symbol Dice -> [CRIT, SURGE(+1), -, -, -] vs [SHIELD, CTR, CTR, -] -> DEF -1 DMG / ATT -2 DMG
	_assert(play_p0.call({"type": "COMBAT_RESPONSE", "choice": "pass"})["ok"], "Step 14: Rolled engagement symbol dice")
	step_enemy.call()
	_assert(str(eng.state["combat"]["stage"]) == "post_roll" and int(eng.state["combat"]["att_roll"]["crits"]) == 1 and int(eng.state["combat"]["att_roll"]["surge_hits"]) == 1 and int(eng.state["combat"]["def_roll"]["total_counters"]) == 2 and int(eng.state["combat"]["tentative_att_damage"]) == 1 and int(eng.state["combat"]["tentative_def_damage"]) == 2, "Symbol dice produced exact 1 CRIT (pierce) + 1 SURGE vs 1 SHIELD + 2 COUNTERS (DEF -1 / ATT -2)")

	# Step 15: Spend Hero Fate -> Enemy fixedly responds with Hallucinogenic Mist on top of Stack!
	_assert(not play_p0.call({"type": "COMBAT_RESPONSE", "choice": "pass"})["ok"], "Strict lock requires spending Hero Fate on Step 15")
	_assert(play_p0.call({"type": "COMBAT_RESPONSE", "choice": "fate"})["ok"], "Step 15: Committed Hero Fate onto Stack")
	step_enemy.call()
	_assert(eng.state["combat"]["stack"].size() == 2 and str(eng.state["combat"]["stack"][1]["card"]["id"]) == "myc_tactic_bloom", "Fixed enemy responded with Hallucinogenic Mist on top of Stack")

	# Step 16: Counter with Wild Weasel ECM Jam!
	var ecm_i: int = find_hand_idx.call("riv_event_chaff")
	_assert(ecm_i >= 0 and play_p0.call({"type": "COMBAT_RESPONSE", "choice": "card", "card_index": ecm_i})["ok"], "Step 16: Played Wild Weasel ECM Jam to counter Hallucinogenic Mist")
	step_enemy.call()

	# Step 17: Resolve Counter-ECM (auto-fizzles Hallucinogenic Mist, leaving Hero Fate!)
	_assert(play_p0.call({"type": "COMBAT_RESPONSE", "choice": "pass"})["ok"], "Step 17: Resolved Counter-ECM (Hallucinogenic Mist cancelled)")
	step_enemy.call()

	# Step 18: Resolve Hero Fate (rerolls 3 blanks into [CRIT, HIT, HIT] -> 4 DMG lethal on Symbiote Striders!)
	_assert(play_p0.call({"type": "COMBAT_RESPONSE", "choice": "pass"})["ok"], "Step 18: Resolved Hero Fate reroll & applied lethal damage")
	_assert(eng.state["phase"] == "combat_resolved" and bool(eng.state["combat"]["attacker_won"]) and int(eng.state["combat"]["att_roll"]["crits"]) == 2 and int(eng.state["combat"]["tentative_att_damage"]) == 4, "Hero Fate rerolled into 2 CRIT + 3 HIT (4 DMG lethal), wiping Symbiote Striders & capturing [3,2]")
	_assert(eng.state["combat"].get("def_lost_entities", []).size() == 1, "Fallen enemy card preserved in def_lost_entities for KIA display")

	# Verify live Grove VP projection: held [3,2] scores +1 VP/R; abandoning it drops scoring owner to -1 (0 VP/R)!
	var tv_held := FogOfWar.project_for_player(eng.state, 0)
	_assert(int(tv_held["map"]["tiles"]["3,2"]["grove_scoring_owner"]) == 0 and int(tv_held["players"][0]["vp_per_round"]) == 1, "Captured Grove [3,2] projects SCORING +1 VP/R while army holds it")
	var saved_armies: Dictionary = eng.state["armies"].duplicate(true)
	eng.state["armies"].clear()
	var tv_unheld := FogOfWar.project_for_player(eng.state, 0)
	_assert(int(tv_unheld["map"]["tiles"]["3,2"]["grove_scoring_owner"]) == -1 and int(tv_unheld["players"][0]["vp_per_round"]) == 0, "Abandoned Grove without supplied facility immediately projects UNHELD (0 VP/R)")
	eng.state["armies"] = saved_armies

	# Step 19: Continue Match -> Round 2 Upkeep scores +1 VP for Player 0 from [3,2] & Tutorial completes cleanly!
	_assert(play_p0.call({"type": "CONTINUE_COMBAT"})["ok"], "Step 19: Acknowledged battle victory")
	_assert(int(eng.state["players"][0]["vp"]) == 1, "Round 2 Upkeep scored +1 VP for Player holding Resin Grove [3,2]")
	_assert(tut.completed and eng.state["phase"] == "game_over" and int(eng.state["winner"]) == 0, "Field Bootcamp Tutorial (19 steps) completed cleanly with Commander Victory!")


func _test_advanced_tutorial(card_db: Node) -> void:
	print("\n[9b] Testing Advanced Ops Tutorial (Mercenaries, Majority VP, Flying Overflight, FOBs & HQ Destruction)...")
	var tut := TutorialController.new()
	_assert(tut.load_script(TutorialController.ADVANCED_SCRIPT_PATH), "Loaded data/tutorial_advanced_ops.json cleanly")
	var eng := MatchEngine.new()
	var init_res := eng.init_match(tut.build_match_config("Commander"), card_db)
	_assert(init_res["ok"], "Advanced Ops match initialized cleanly with initial_armies & Neutral Enclave")
	_assert(not eng.state["map"]["tiles"]["2,3"].get("enclave", {}).is_empty(), "Neutral Mercenary Enclave spawned on [2,3]")

	var play_p0 := func(act: Dictionary) -> Dictionary:
		var chk := tut.validate_player_action(eng, act)
		if not chk["ok"]:
			return chk
		var r := eng.execute_action(0, act)
		if r["ok"]:
			tut.on_action_executed(eng, 0, act)
		return r

	var step_enemy := func() -> void:
		var g := 0
		while g < 24 and eng.state["phase"] != "game_over":
			g += 1
			var ph := str(eng.state["phase"])
			var need := false
			if ph == "initiative_bid" and not bool(eng.state["players"][1]["bid_submitted"]):
				need = true
			elif (ph == "action" or ph == "combat_order") and int(eng.state["active_player"]) == 1:
				need = true
			elif ph == "combat_priority":
				var side := str(eng.state["combat"].get("awaiting_priority", ""))
				var target := int(eng.state["combat"]["defender_idx"]) if side == "defender" else int(eng.state["combat"]["attacker_idx"])
				need = (target == 1)
			if not need:
				break
			var eact := tut.choose_enemy_action(eng)
			var er := eng.execute_action(1, eact)
			_assert(er["ok"], "Advanced Ops enemy action executed cleanly (%s)" % str(eact.get("type", "")))

	var find_hand := func(cid: String) -> int:
		var h: Array = eng.state["players"][0]["hand"]
		for i in range(h.size()):
			if str(h[i].get("id", "")) == cid:
				return i
		return -1

	var find_army := func(tk: String) -> String:
		for aid in eng.state["armies"].keys():
			var a: Dictionary = eng.state["armies"][aid]
			if int(a["owner"]) == 0 and HexMath.key(Vector2i(int(a["x"]), int(a["y"]))) == tk:
				return aid
		return ""

	# Step 01: Bid 0 -> scripted win
	_assert(play_p0.call({"type": "BID_INITIATIVE", "bid": {}})["ok"], "Adv Step 01: Saved resources with 0 bid")
	step_enemy.call()
	_assert(eng.state["phase"] == "action" and int(eng.state["active_player"]) == 0, "Adv Round 1 Initiative won")

	# Step 02: Bribe Neutral Mercenary Enclave at [2,3]
	var dir_b1 := tut.compute_ui_directive(FogOfWar.project_for_player(eng.state, 0), "", "", {}, "")
	var dir_b2 := tut.compute_ui_directive(FogOfWar.project_for_player(eng.state, 0), "", "", {}, "2,3")
	_assert(str(dir_b1["highlight_kind"]) == "hex_bribe" and str(dir_b2["highlight_kind"]) == "bribe_btn", "Tutorial UI directive spotlights Enclave hex then [BRIBE ENCLAVE] button")
	_assert(play_p0.call({"type": "BRIBE_ENCLAVE", "target_key": "2,3"})["ok"], "Adv Step 02: Bribed Neutral Mercenary Enclave at [2,3]")
	step_enemy.call()
	_assert(find_army.call("2,3") != "", "Bribed Delta River Raiders joined Player 0 on [2,3]")

	# Step 03: Move bribed Raiders [2,3] -> [3,3] -> Ties Groves 1-1 (0 VP/R Majority deadlock!)
	_assert(play_p0.call({"type": "MOVE_ARMY", "army_id": find_army.call("2,3"), "target_key": "3,3"})["ok"], "Adv Step 03: Seized South Grove [3,3]")
	step_enemy.call()
	var v_tie := FogOfWar.project_for_player(eng.state, 0)
	_assert(int(v_tie["players"][0]["vp_per_round"]) == 0 and int(v_tie["players"][1]["vp_per_round"]) == 0, "1-1 Grove tie drops BOTH players to 0 VP/R under Majority Control")

	# Step 04: Deploy Neutral Flying Mercenary (Hired Rotor-Skiff) onto HQ [1,2]
	var gun_i: int = find_hand.call("merc_gunship")
	_assert(gun_i >= 0 and play_p0.call({"type": "DEPLOY_CARD", "card_index": gun_i, "target_key": "1,2"})["ok"], "Adv Step 04: Deployed Neutral Flying Mercenary (Hired Rotor-Skiff) to HQ [1,2]")
	step_enemy.call()

	# Step 05: Fly over enemy ground wall [2,1]/[3,2] onto North Ridge Grove [3,1] -> 2-1 Majority (+1 VP/R!)
	_assert(play_p0.call({"type": "MOVE_ARMY", "army_id": find_army.call("1,2"), "target_key": "3,1"})["ok"], "Adv Step 05: Flew over enemy ground line to North Grove [3,1]")
	step_enemy.call()
	var v_maj := FogOfWar.project_for_player(eng.state, 0)
	_assert(int(v_maj["players"][0]["groves_held"]) == 2 and int(v_maj["players"][0]["vp_per_round"]) == 1, "2-1 Grove majority immediately projects +1 VP/R")

	# Step 06: End Round 1 -> scores +1 Majority VP!
	_assert(play_p0.call({"type": "PASS"}).ok, "Adv Step 06: Passed Operations")
	step_enemy.call()
	_assert(eng.state.order_phase == "attacks" and play_p0.call({"type": "PASS"}).ok, "Adv Step 07: Passed Attacks")
	step_enemy.call()
	_assert(int(eng.state["round"]) == 2 and int(eng.state["players"][0]["vp"]) == 1 and int(eng.state["players"][1]["vp"]) == 0, "Round 1 Upkeep awarded +1 Majority VP (01-00)")

	# Step 08: Bid 1 MP on Round 2
	_assert(play_p0.call({"type": "BID_INITIATIVE", "bid": {"manpower": 1}})["ok"], "Adv Step 08: Bid 1 MP on Round 2")
	step_enemy.call()

	# Step 09: Build Modular Field Outpost (FOB) on [4,1] next to advanced Rotor-Skiff [3,1]
	var fob_i: int = find_hand.call("merc_fob")
	_assert(fob_i >= 0 and play_p0.call({"type": "DEPLOY_CARD", "card_index": fob_i, "target_key": "4,1"})["ok"], "Adv Step 09: Built Forward Operating Base (FOB) at [4,1]")
	step_enemy.call()

	# Step 10: Spawn Hired Demolition Crawler directly at new FOB [4,1]
	var siege_i: int = find_hand.call("merc_siege_crawler")
	_assert(siege_i >= 0 and play_p0.call({"type": "DEPLOY_CARD", "card_index": siege_i, "target_key": "4,1"})["ok"], "Adv Step 10: Deployed Siege Crawler directly at FOB [4,1]")
	step_enemy.call()
	_assert(play_p0.call({"type": "PASS"}).ok, "Adv Step 11: Passed Operations before the siege")
	step_enemy.call()
	# Step 12 & 11: Coordinated HQ Assault (FOB Siege Crawler [4,1] + Range-2 Rotor-Skiff [3,1] -> Enemy HQ [5,2])
	_assert(play_p0.call({"type": "STAGE_ATTACK", "army_id": find_army.call("4,1"), "target_key": "5,2"})["ok"], "Adv Step 12: Committed FOB Siege Crawler against Enemy HQ [5,2]")
	step_enemy.call()
	_assert(play_p0.call({"type": "STAGE_ATTACK", "army_id": find_army.call("3,1"), "target_key": "5,2"})["ok"], "Adv Step 13: Coordinated Range-2 Rotor-Skiff strike on Enemy HQ [5,2]")
	step_enemy.call()

	# Step 14: End Phase -> opens Battle Arena on Enemy HQ [5,2]
	_assert(play_p0.call({"type": "PASS"})["ok"], "Adv Step 14: Ended Round 2 to trigger HQ siege")
	step_enemy.call()
	_assert(eng.state["phase"] == "combat_priority" and int(eng.state["combat"]["att_stats"]["siege_hits"]) == 2, "HQ Siege opened with +2 locked SIEGE hits")

	# Step 15: Roll Dice -> 7+ lethal damage obliterates Enemy HQ -> instant Decapitation Victory!
	_assert(play_p0.call({"type": "COMBAT_RESPONSE", "choice": "pass"})["ok"], "Adv Step 15: Rolled lethal HQ Siege volley")
	step_enemy.call()
	_assert(tut.completed and eng.state["phase"] == "game_over" and int(eng.state["winner"]) == 0 and (not bool(eng.state["players"][1]["hq_alive"])), "Advanced Ops completed cleanly with real HQ Decapitation Victory (Command Firebase destroyed)!")


func _test_1upt_transports_and_air_overflight(card_db: Node) -> void:
	print("\n[10] Testing 1-Unit-Per-Tile, Per-Card APC Transports, Unload Before Attacks & Air Overflight...")
	# Verify per-card transport capacities (1, 2, 3)
	_assert(int(card_db.get_card("riv_huey").get("transport_capacity", 0)) == 1, "Valkyrie-77 VTOL has per-card transport capacity 1")
	_assert(int(card_db.get_card("riv_amtrac_apc").get("transport_capacity", 0)) == 2, "Delta Amtrac Carrier has per-card transport capacity 2")
	_assert(int(card_db.get_card("kur_noir_dread_skiff").get("transport_capacity", 0)) == 3, "Midnight Syndicate Yacht has per-card transport capacity 3")

	var eng := MatchEngine.new()
	var cfg := {
		"map_preset": "tutorial",
		"custom_map": {
			"width": 7, "height": 5, "vp_target": 10, "max_rounds": 8,
			"hq_spawns": ["1,2", "5,2"], "default_terrain": "clearing", "tiles": {}
		},
		"seed": 777,
		"decks": [card_db.starter_decks[0], card_db.starter_decks[2]],
		"validate_decks": false,
		"reveal_all": true,
	}
	eng.init_match(cfg, card_db)
	eng.execute_action(0, {"type": "BID_INITIATIVE", "bid": {"manpower": 2}})
	eng.execute_action(1, {"type": "BID_INITIATIVE", "bid": {}})
	eng.state["active_player"] = 0
	eng.state["players"][0]["resources"] = {"manpower": 20, "alloy": 20, "juice": 20, "resin": 20}
	eng.state["players"][0]["hand"] = [
		card_db.get_card("riv_gunboat").duplicate(true),     # 0: regular armor
		card_db.get_card("riv_gunboat").duplicate(true),     # 1: 2nd regular armor (should be blocked on same hex!)
		card_db.get_card("riv_hero_colonel").duplicate(true),# 2: Hero (should attach to unit hex!)
		card_db.get_card("riv_amtrac_apc").duplicate(true),  # 3: APC Cap 2
		card_db.get_card("riv_lrrp").duplicate(true),        # 4: Troop 1 (deploy directly into APC!)
		card_db.get_card("riv_lrrp").duplicate(true),        # 5: Troop 2 (deploy adjacent, move into APC!)
		card_db.get_card("riv_lrrp").duplicate(true),        # 6: Troop 3 (should be rejected when APC 2/2 full!)
	]

	# 1. Strict 1UPT + Hero attachment
	_assert(eng.execute_action(0, {"type": "DEPLOY_CARD", "card_index": 0, "target_key": "1,2"})["ok"], "Deployed 1st unit onto open HQ [1,2]")
	eng.execute_action(1, {"type": "PASS"})
	_assert(not eng.execute_action(0, {"type": "DEPLOY_CARD", "card_index": 0, "target_key": "1,2"})["ok"], "1UPT rejects deploying 2nd regular unit onto occupied [1,2]")
	_assert(eng.execute_action(0, {"type": "DEPLOY_CARD", "card_index": 1, "target_key": "1,2"})["ok"], "Hero attaches cleanly onto friendly unit hex [1,2]")
	eng.execute_action(1, {"type": "PASS"})

	# 2. APC Per-Card Capacity (2) — Deploy directly into APC + Move into APC + Reject overflow!
	_assert(eng.execute_action(0, {"type": "DEPLOY_CARD", "card_index": 1, "target_key": "1,1"})["ok"], "Deployed Delta Amtrac Carrier (Cap 2) onto open adjacent [1,1]")
	eng.execute_action(1, {"type": "PASS"})
	var apc_id := eng._find_army_at("1,1", 0)
	_assert(apc_id != "" and MatchEngine.get_transport_capacity(eng.state["armies"][apc_id]) == 2, "APC army reports transport capacity 2")
	_assert(eng.execute_action(0, {"type": "DEPLOY_CARD", "card_index": 1, "target_key": "1,1"})["ok"], "Troop 1 deployed directly into APC cargo bay on [1,1]")
	eng.execute_action(1, {"type": "PASS"})
	_assert(eng.state["armies"][apc_id]["cargo"].size() == 1, "APC cargo bay holds 1/2 troops")
	_assert(eng.execute_action(0, {"type": "DEPLOY_CARD", "card_index": 1, "target_key": "0,2"})["ok"], "Troop 2 deployed onto open tile [0,2]")
	eng.execute_action(1, {"type": "PASS"})
	var t2_id := eng._find_army_at("0,2", 0)
	_assert(eng.execute_action(0, {"type": "MOVE_ARMY", "army_id": t2_id, "target_key": "1,1"})["ok"], "Troop 2 moved into APC [1,1] to embark")
	eng.execute_action(1, {"type": "PASS"})
	_assert(eng.state["armies"][apc_id]["cargo"].size() == 2 and not eng.state["armies"].has(t2_id), "APC cargo bay now full (2/2) and embarked troop merged into cargo")
	_assert(not eng.execute_action(0, {"type": "DEPLOY_CARD", "card_index": 1, "target_key": "1,1"})["ok"], "APC at full 2/2 capacity rejects 3rd troop deployment")

	# 3. Adjacent-Only Attack + Unload Before Attacks + Embarked Troops Don't Fight Inside APC!
	# Place enemy squad on [3,2] (distance 2 from APC on [1,1] -> must move adjacent first!)
	eng.state["armies"]["e_target"] = {
		"id": "e_target", "owner": 1, "x": 3, "y": 2,
		"units": [eng._instantiate_entity(card_db.get_card("myc_drones"), 1)],
		"hero": {}, "cargo": [], "stealthed": false, "moved_this_round": false, "unloaded_this_round": false, "committed_to": "",
	}
	_assert(not eng.attack_targets(0, apc_id).has("3,2"), "Melee APC at distance 2 cannot fire without moving adjacent")
	_assert(eng.execute_action(0, {"type": "MOVE_ARMY", "army_id": apc_id, "target_key": "2,2"})["ok"], "Loaded APC moves to [2,2] adjacent to enemy [3,2]")
	eng.execute_action(1, {"type": "PASS"})
	# Check that APC attacking alone does NOT count cargo dice!
	var solo_cmb := CombatResolver.start_combat(eng.state, 0, 1, [apc_id], "3,2", {apc_id: "2,2"}, eng.rng)
	_assert(int(solo_cmb["att_stats"]["atk_dice"]) == int(eng.state["armies"][apc_id]["units"][0]["attack"]) + 1, "Embarked cargo does NOT roll dice inside APC (only APC + open clearing armor charge)")

	# Deploy the infantry before both the carrier and the squad commit.
	_assert(eng.attack_targets(0, apc_id).has("3,2") and eng.get_valid_attack_hexes(0, apc_id).is_empty(), "In range, awaiting Attacks")
	var unload := {"type": "UNLOAD_CARGO", "army_id": apc_id, "cargo_index": 0, "target_key": "2,1"}
	var un_res := eng.execute_action(0, unload)
	_assert(un_res.ok, "APC unloads onto a free adjacent hex in Operations")


	var un_aid := str(un_res.get("unloaded_army_id", ""))
	_assert(un_aid != "" and eng.state["armies"][apc_id]["cargo"].size() == 1, "Unloaded troop spawned on [2,1] (APC cargo now 1/2)")
	eng.execute_action(1, {"type": "PASS"})
	eng.execute_action(0, {"type": "PASS"})
	eng.execute_action(1, {"type": "PASS"})
	_assert(not eng.execute_action(0, unload).ok and eng.get_valid_unload_hexes(0, apc_id).is_empty(), "No cargo orders in Attacks")
	_assert(eng.execute_action(0, {"type": "STAGE_ATTACK", "army_id": apc_id, "target_key": "3,2"}).ok, "APC commits its attack after moving and unloading")
	eng.execute_action(1, {"type": "PASS"})
	_assert(eng.execute_action(0, {"type": "STAGE_ATTACK", "army_id": un_aid, "target_key": "3,2"})["ok"], "Freshly unloaded troop joins coordinated assault [2,1] -> [3,2]")
	_assert(eng.state["contested_battles"][0]["attacker_army_ids"].size() == 2, "Both APC [2,2] and unloaded troops [2,1] coordinate in one Battle Arena clash")

	# Verify 1UPT preservation on victory: wipe enemy, ONLY 1 lead melee attacker advances to [3,2], other stays on own tile!
	var bat_cmb := CombatResolver.start_combat(eng.state, 0, 1, [apc_id, un_aid], "3,2", {apc_id: "2,2", un_aid: "2,1"}, eng.rng)
	bat_cmb["stage"] = "post_roll"
	bat_cmb["tentative_att_damage"] = 6
	bat_cmb["tentative_def_damage"] = 0
	CombatResolver.finalize_combat(eng.state, bat_cmb)
	var occ_32 := eng._find_army_at("3,2", 0)
	var occ_21 := eng._find_army_at("2,1", 0)
	_assert(occ_32 == apc_id and occ_21 == un_aid, "On victory, lead melee attacker advances onto [3,2] while 2nd attacker stays on [2,1] (strict 1UPT preserved!)")

	eng.state.order_phase = "operations"
	eng.state.active_player = 0
	eng.state.last_passer = -1
	# 4. Flying Chopper Overflight: flies OVER ground enemy, BLOCKED by enemy Anti-Air & enemy Air!
	eng.state["armies"].clear()
	eng.state["contested_battles"].clear()
	# Narrow 1-hex corridor by placing enemy ground units on flanking tiles [2,1] and [2,3] too
	eng.state["armies"]["chopper"] = {
		"id": "chopper", "owner": 0, "x": 1, "y": 2,
		"units": [eng._instantiate_entity(card_db.get_card("riv_huey"), 0)],
		"hero": {}, "cargo": [], "stealthed": false, "moved_this_round": false, "unloaded_this_round": false, "committed_to": "",
	}
	eng.state["armies"]["e_gnd_mid"] = {
		"id": "e_gnd_mid", "owner": 1, "x": 2, "y": 2,
		"units": [eng._instantiate_entity(card_db.get_card("myc_drones"), 1)],
		"hero": {}, "cargo": [], "stealthed": false, "moved_this_round": false, "unloaded_this_round": false, "committed_to": "",
	}
	eng.state["armies"]["e_gnd_top"] = {
		"id": "e_gnd_top", "owner": 1, "x": 2, "y": 1,
		"units": [eng._instantiate_entity(card_db.get_card("myc_drones"), 1)],
		"hero": {}, "cargo": [], "stealthed": false, "moved_this_round": false, "unloaded_this_round": false, "committed_to": "",
	}
	eng.state["armies"]["e_gnd_bot"] = {
		"id": "e_gnd_bot", "owner": 1, "x": 2, "y": 3,
		"units": [eng._instantiate_entity(card_db.get_card("myc_drones"), 1)],
		"hero": {}, "cargo": [], "stealthed": false, "moved_this_round": false, "unloaded_this_round": false, "committed_to": "",
	}
	# Ensure chopper can move 2+ hexes straight through column x=2 to [3,2]!
	eng.state["armies"]["chopper"]["units"][0]["move"] = 2
	var air_moves_gnd := eng.get_valid_move_hexes(0, "chopper")
	_assert(air_moves_gnd.has("3,2") and not air_moves_gnd.has("2,2"), "Chopper flies OVER ground enemy wall at [2,1]/[2,2]/[2,3] to land at [3,2] (cannot land on enemy)")

	# Now replace wall with enemy Anti-Air -> blocks chopper overflight to [3,2]!
	for ek in ["e_gnd_mid", "e_gnd_top", "e_gnd_bot"]:
		eng.state["armies"][ek]["units"] = [eng._instantiate_entity(card_db.get_card("rus_flak_walker"), 1)]
	var air_moves_aa := eng.get_valid_move_hexes(0, "chopper")
	_assert(not air_moves_aa.has("3,2"), "Enemy Anti-Air blocks chopper overflight to [3,2]")

	# Now replace wall with enemy Flying units -> also blocks chopper overflight to [3,2]!
	for ek2 in ["e_gnd_mid", "e_gnd_top", "e_gnd_bot"]:
		eng.state["armies"][ek2]["units"] = [eng._instantiate_entity(card_db.get_card("myc_wasp"), 1)]
	var air_moves_air := eng.get_valid_move_hexes(0, "chopper")
	_assert(not air_moves_air.has("3,2"), "Enemy Flying units block chopper overflight to [3,2]")

	# 5. FOB Placement Rules: No FOB at game start; ONLY 1 hex away from an advanced unit (2+ hexes from HQ)!
	var eng_fob := MatchEngine.new()
	eng_fob.init_match({
		"map_preset": "standard", "seed": 4242,
		"decks": [card_db.starter_decks[0], card_db.starter_decks[2]],
		"validate_decks": false,
	}, card_db)
	var opening_has_fob := false
	for oc in eng_fob.state["players"][0]["hand"]:
		if str(oc.get("card_type", "")) == "facility" and MatchEngine.is_fob_kind(str(oc.get("facility_kind", ""))):
			opening_has_fob = true
	_assert(not opening_has_fob, "Opening hand never starts with an unplayable FOB/Outpost card")
	eng_fob.execute_action(0, {"type": "BID_INITIATIVE", "bid": {"manpower": 2}})
	eng_fob.execute_action(1, {"type": "BID_INITIATIVE", "bid": {}})
	eng_fob.state["active_player"] = 0
	eng_fob.state["players"][0]["resources"] = {"manpower": 15, "alloy": 15, "juice": 15, "resin": 15}
	eng_fob.state["players"][0]["hand"] = [
		card_db.get_card("riv_outpost").duplicate(true),
		card_db.get_card("riv_firebase").duplicate(true),
	]
	var hq_f := str(eng_fob.state["players"][0]["hq_key"])
	var hq_fp := HexMath.parse_key(hq_f)
	var near_2 := HexMath.key(Vector2i(hq_fp.x + 2, hq_fp.y))
	_assert(not eng_fob.execute_action(0, {"type": "DEPLOY_CARD", "card_index": 0, "target_key": near_2})["ok"], "Cannot place FOB at start of game with no advanced units")
	# Unit sitting on HQ or 1 hex from HQ is NOT an advanced unit yet -> still rejected!
	eng_fob.state["armies"]["u_home"] = {
		"id": "u_home", "owner": 0, "x": hq_fp.x + 1, "y": hq_fp.y,
		"units": [eng_fob._instantiate_entity(card_db.get_card("riv_lrrp"), 0)],
		"hero": {}, "cargo": [], "stealthed": false, "moved_this_round": false, "unloaded_this_round": false, "committed_to": "",
	}
	_assert(not eng_fob.execute_action(0, {"type": "DEPLOY_CARD", "card_index": 0, "target_key": near_2})["ok"], "Cannot place FOB next to a unit still within 1 hex of HQ")
	# Advance unit to 2 hexes from HQ -> can now place FOB on an open hex 1 hex away from that advanced unit!
	eng_fob.state["armies"]["u_home"]["x"] = hq_fp.x + 2
	eng_fob.state["armies"]["u_home"]["y"] = hq_fp.y
	var fob_ok_k := HexMath.key(Vector2i(hq_fp.x + 3, hq_fp.y))
	var fob_far_k := HexMath.key(Vector2i(hq_fp.x + 4, hq_fp.y))
	eng_fob.state["map"]["tiles"][fob_ok_k]["facility"] = {}
	eng_fob.state["map"]["tiles"][fob_ok_k]["enclave"] = {}
	_assert(not eng_fob.execute_action(0, {"type": "DEPLOY_CARD", "card_index": 0, "target_key": fob_far_k})["ok"], "Cannot place FOB 2 hexes away from advanced unit")
	_assert(eng_fob.execute_action(0, {"type": "DEPLOY_CARD", "card_index": 0, "target_key": fob_ok_k})["ok"], "Placed FOB cleanly 1 hex away from advanced friendly unit!")

	# 6. Stress-discovered invariants: Tech transport grant, Hero-surviving carrier cargo bailout, Enclave-bribe battle refresh, Flash-drop 1UPT overflow!
	eng_fob.state["players"][0]["hand"] = [card_db.get_card("sol_tech_beacon").duplicate(true)]
	eng_fob.execute_action(1, {"type": "PASS"})
	eng_fob.state["players"][0]["resources"] = {"manpower": 15, "alloy": 15, "juice": 15, "resin": 15}
	var attach_res := eng_fob.execute_action(0, {"type": "ATTACH_TECH", "card_index": 0, "army_id": "u_home"})
	_assert(attach_res["ok"] and MatchEngine.get_transport_capacity(eng_fob.state["armies"]["u_home"]) == 1, "Attaching mobile_spawn Tech grants +1 transport capacity cleanly")

	# Hero-surviving carrier cargo bailout invariant
	var bail_army := {
		"id": "bail_car", "owner": 0, "x": hq_fp.x + 2, "y": hq_fp.y,
		"units": [], "hero": eng_fob._instantiate_entity(card_db.get_card("riv_hero_doc"), 0),
		"cargo": [eng_fob._instantiate_entity(card_db.get_card("riv_grunts"), 0)],
		"stealthed": false, "moved_this_round": false, "unloaded_this_round": false, "committed_to": "",
	}
	eng_fob.state["armies"]["bail_car"] = bail_army
	CombatResolver._bail_out_excess_cargo(eng_fob.state, eng_fob.state["armies"]["bail_car"], {"phase_log": []})
	_assert(eng_fob.state["armies"]["bail_car"]["cargo"].is_empty(), "Excess cargo bails out when carrier unit dies leaving non-carrier Hero")

	# Enclave bribed after attack staged updates defender_idx cleanly (no ghost neutral collision!)
	var enc_k := HexMath.key(Vector2i(hq_fp.x + 3, hq_fp.y))
	eng_fob.state["map"]["tiles"][enc_k]["facility"] = {}
	eng_fob.state["armies"]["bribed_foe"] = {
		"id": "bribed_foe", "owner": 1, "x": hq_fp.x + 3, "y": hq_fp.y,
		"units": [eng_fob._instantiate_entity(card_db.get_card("myc_drones"), 1)],
		"hero": {}, "cargo": [], "stealthed": false, "moved_this_round": false, "unloaded_this_round": false, "committed_to": "",
	}
	eng_fob.state["contested_battles"] = [{
		"id": "bat_enc_test", "target_key": enc_k, "attacker_idx": 0, "defender_idx": -1,
		"attacker_army_ids": ["u_home"], "from_keys": {"u_home": HexMath.key(Vector2i(hq_fp.x + 2, hq_fp.y))},
	}]
	eng_fob._prune_invalid_battles()
	_assert(eng_fob.state["contested_battles"].size() == 1 and int(eng_fob.state["contested_battles"][0]["defender_idx"]) == 1, "Battle targeting bribed Neutral Enclave refreshes defender_idx to enemy owner")

	# Strict 1UPT post-combat Flash Drop overflow spreads excess surviving unit onto open adjacent hex
	var before_armies: int = eng_fob.state["armies"].size()
	CombatResolver._place_overflow_units_1upt(eng_fob.state, [eng_fob._instantiate_entity(card_db.get_card("riv_grunts"), 0)], 0, HexMath.key(Vector2i(hq_fp.x + 2, hq_fp.y)), {"phase_log": []})
	_assert(eng_fob.state["armies"].size() == before_armies + 1, "Post-combat Flash Drop overflow spawns onto open adjacent hex preserving strict 1UPT")

	# 7. Rock-Paper-Scissors Counter Mechanics: bribe_master non-zero floor, Siege +2 AP vs Heavy Armor, Radar jamming Ambush, Solari Flank Discipline!
	var kur_deck := {
		"id": "t_kur", "name": "KurTest", "primary_faction": "kuronoir", "factions": ["kuronoir"], "hq_id": "kur_hq",
		"cards": [{"id": "kur_fixers", "count": 3}],
	}
	var sol_deck := {
		"id": "t_sol", "name": "SolTest", "primary_faction": "solari", "factions": ["solari"], "hq_id": "sol_hq_bastion",
		"cards": [{"id": "sol_fusiliers", "count": 3}],
	}
	var eng_rps := MatchEngine.new()
	eng_rps.init_match({"map_preset": "blitz", "seed": 7777, "decks": [kur_deck, sol_deck], "validate_decks": false}, card_db)
	var disc_raiders := MatchEngine.effective_bribe_cost(eng_rps.state, 0, {"manpower": 1, "alloy": 1, "juice": 1, "resin": 0})
	var disc_sum: int = int(disc_raiders["manpower"]) + int(disc_raiders["alloy"]) + int(disc_raiders["juice"]) + int(disc_raiders["resin"])
	_assert(disc_sum == 2, "bribe_master grants crisp -1 discount on 1/1/1 enclave without dropping to 0 cost (cost=%d)" % disc_sum)

	# Siege vs Heavy Armor: locks +2 AP CRIT AND bypasses Heavy Armor -1 standard-hit reduction!
	eng_rps.state["armies"] = {
		"att_siege": {
			"id": "att_siege", "owner": 0, "x": 4, "y": 3,
			"units": [eng_rps._instantiate_entity(card_db.get_card("myc_burrow_grub"), 0)],
			"hero": {}, "cargo": [], "stealthed": false, "moved_this_round": false, "unloaded_this_round": false, "committed_to": "",
		},
		"def_heavy": {
			"id": "def_heavy", "owner": 1, "x": 5, "y": 3,
			"units": [eng_rps._instantiate_entity(card_db.get_card("rus_crusher"), 1)],
			"hero": {}, "cargo": [], "stealthed": false, "moved_this_round": false, "unloaded_this_round": false, "committed_to": "",
		},
	}
	eng_rps.state["map"]["tiles"]["5,3"]["terrain"] = "clearing"
	var rps_rng := RandomNumberGenerator.new()
	rps_rng.seed = 42
	var c_ap := CombatResolver.start_combat(eng_rps.state, 0, 1, ["att_siege"], "5,3", {"att_siege": "4,3"}, rps_rng)
	_assert(int(c_ap["att_stats"]["ap_hits"]) == 2, "Siege locks +2 Armor-Piercing CRIT vs Heavy Armor")
	c_ap["stage"] = "post_roll"
	c_ap["att_roll"] = {"rolls": [4, 5]} # 2 standard hits
	c_ap["def_roll"] = {"rolls": [1, 2]} # 0 blocks
	CombatResolver._recalc_tentative_damage(c_ap)
	_assert(int(c_ap["dmg_breakdown"]["def_heavy_reduce"]) == 0 and int(c_ap["tentative_att_damage"]) == 4, "Siege bypasses Heavy Armor -1 hit reduction (2 std + 2 AP CRIT = 4 DMG)")

	# Radar Array jams enemy Ambush (stealth_strike) within 3 hexes, and Ion Storm disables Radar jamming!
	eng_rps.state["armies"] = {
		"att_amb": {
			"id": "att_amb", "owner": 0, "x": 4, "y": 3,
			"units": [eng_rps._instantiate_entity(card_db.get_card("kur_fixers"), 0)],
			"hero": {}, "cargo": [], "stealthed": true, "moved_this_round": false, "unloaded_this_round": false, "committed_to": "",
		},
		"def_rad": {
			"id": "def_rad", "owner": 1, "x": 5, "y": 3,
			"units": [eng_rps._instantiate_entity(card_db.get_card("sol_scout_drone"), 1)],
			"hero": {}, "cargo": [], "stealthed": false, "moved_this_round": false, "unloaded_this_round": false, "committed_to": "",
		},
	}
	var c_rad := CombatResolver.start_combat(eng_rps.state, 0, 1, ["att_amb"], "5,3", {"att_amb": "4,3"}, rps_rng)
	_assert(bool(c_rad["att_stats"]["radar_jammed"]) and int(c_rad["att_stats"]["ambush_bonus"]) == 0, "Radar Array jams enemy Stealth Ambush strike within 3 hexes")
	eng_rps.state["weather"] = "ion_storm"
	CombatResolver._recompute_preview_stats(eng_rps.state, c_rad)
	_assert((not bool(c_rad["att_stats"]["radar_jammed"])) and int(c_rad["att_stats"]["ambush_bonus"]) == 1, "Ion Storm jams defender Radar Array, restoring Stealth Ambush")
	eng_rps.state["weather"] = ""

	# Solari command_aura fires on coordinated multi-hex flanks (2+ units) and NOT solo skirmishes
	eng_rps.state["armies"] = {
		"sol_1": {
			"id": "sol_1", "owner": 1, "x": 5, "y": 3,
			"units": [eng_rps._instantiate_entity(card_db.get_card("sol_fusiliers"), 1)],
			"hero": {}, "cargo": [], "stealthed": false, "moved_this_round": false, "unloaded_this_round": false, "committed_to": "",
		},
		"sol_2": {
			"id": "sol_2", "owner": 1, "x": 5, "y": 4,
			"units": [eng_rps._instantiate_entity(card_db.get_card("sol_fusiliers"), 1)],
			"hero": {}, "cargo": [], "stealthed": false, "moved_this_round": false, "unloaded_this_round": false, "committed_to": "",
		},
		"kur_def": {
			"id": "kur_def", "owner": 0, "x": 4, "y": 3,
			"units": [eng_rps._instantiate_entity(card_db.get_card("kur_fixers"), 0)],
			"hero": {}, "cargo": [], "stealthed": false, "moved_this_round": false, "unloaded_this_round": false, "committed_to": "",
		},
	}
	var c_solo := CombatResolver.start_combat(eng_rps.state, 1, 0, ["sol_1"], "4,3", {"sol_1": "5,3"}, rps_rng)
	var c_flank := CombatResolver.start_combat(eng_rps.state, 1, 0, ["sol_1", "sol_2"], "4,3", {"sol_1": "5,3", "sol_2": "5,4"}, rps_rng)
	_assert((not bool(c_solo["att_stats"]["surge_active"])) and bool(c_flank["att_stats"]["surge_active"]) and str(c_flank["att_stats"]["surge_reason"]) == "SOLARI DISCIPLINE", "Solari command_aura activates SURGE on coordinated flank assaults (not lone solo attacks)")

	# A player can order one additional card draw each round.
	var eng_draw := MatchEngine.new()
	eng_draw.init_match({"map_preset": "blitz", "seed": 8888, "decks": [card_db.starter_decks[0], card_db.starter_decks[1]]}, card_db)
	eng_draw.execute_action(0, {"type": "BID_INITIATIVE", "bid": {}})
	eng_draw.execute_action(1, {"type": "BID_INITIATIVE", "bid": {}})
	var act_p := int(eng_draw.state["active_player"])
	# Shrink hand so hand limit doesn't interfere
	eng_draw.state["players"][act_p]["hand"] = eng_draw.state["players"][act_p]["hand"].slice(0, 2)
	var dr := eng_draw.execute_action(act_p, {"type": "DRAW_CARD"})
	_assert(dr.ok and eng_draw.state.active_player == 1 - act_p, "An extra draw uses one order")
	eng_draw.execute_action(1 - act_p, {"type": "PASS"})
	var dr_over := eng_draw.execute_action(act_p, {"type": "DRAW_CARD"})
	_assert(not dr_over.ok and eng_draw.state.last_passer == 1 - act_p, "A second draw is rejected and preserves the opponent's pass")
	for who in [act_p, 1 - act_p, act_p]:
		eng_draw.execute_action(who, {"type": "PASS"})
	_assert(eng_draw.state.round == 2 and not eng_draw.state.players[act_p].drew_this_round, "Upkeep resets the extra draw")


	# New Rules Tests: 5-Grove Quincunx, Escalating Initiative Bids, Majority VP Scoring, Deep Flanker Reach
	var bmap := MapGenerator.generate("blitz", 4242)
	var b_groves := 0
	for k_bg in bmap["tiles"].keys():
		if bool(bmap["tiles"][k_bg]["is_grove"]):
			b_groves += 1
	_assert(b_groves == 5 and str(bmap["tiles"]["5,3"]["terrain"]) == "spore" and str(bmap["tiles"]["4,1"]["terrain"]) == "ridge" and str(bmap["tiles"]["4,5"]["terrain"]) == "canopy", "Blitz generates 5-Grove Central Quincunx (Spore hub + Ridge North + Canopy South)")

	_assert(MatchEngine.initiative_cost_for_bonus_dice(1) == 1 and MatchEngine.initiative_cost_for_bonus_dice(2) == 2 and MatchEngine.initiative_cost_for_bonus_dice(3) == 4 and MatchEngine.initiative_cost_for_bonus_dice(4) == 6 and MatchEngine.initiative_cost_for_bonus_dice(5) == 9, "Escalating initiative die costs match 1, 1, 2, 2, 3 (cumulative 1, 2, 4, 6, 9)")
	_assert(MatchEngine.initiative_bonus_dice_for_spend(3, 4) == 2 and MatchEngine.initiative_bonus_dice_for_spend(4, 4) == 3 and MatchEngine.initiative_bonus_dice_for_spend(6, 4) == 4, "Escalating bonus dice calculation awards exact threshold dice")

	# Majority VP scoring: 2-2 tie scores 0 VP; 3-2 scores +1 VP only to leader
	var eng_maj := MatchEngine.new()
	eng_maj.init_match({"map_preset": "blitz", "seed": 4242, "decks": [card_db.starter_decks[0], card_db.starter_decks[1]]}, card_db)
	eng_maj.execute_action(0, {"type": "BID_INITIATIVE", "bid": {"manpower": 2}})
	eng_maj.execute_action(1, {"type": "BID_INITIATIVE", "bid": {}})
	eng_maj.state["armies"] = {
		"m_p0_a": {"id": "m_p0_a", "owner": 0, "x": 4, "y": 1, "units": [eng_maj._instantiate_entity(card_db.get_card("riv_grunts"), 0)], "hero": {}, "cargo": [], "stealthed": false, "moved_this_round": false, "unloaded_this_round": false, "committed_to": ""},
		"m_p0_b": {"id": "m_p0_b", "owner": 0, "x": 4, "y": 5, "units": [eng_maj._instantiate_entity(card_db.get_card("riv_grunts"), 0)], "hero": {}, "cargo": [], "stealthed": false, "moved_this_round": false, "unloaded_this_round": false, "committed_to": ""},
		"m_p1_a": {"id": "m_p1_a", "owner": 1, "x": 6, "y": 1, "units": [eng_maj._instantiate_entity(card_db.get_card("sol_fusiliers"), 1)], "hero": {}, "cargo": [], "stealthed": false, "moved_this_round": false, "unloaded_this_round": false, "committed_to": ""},
		"m_p1_b": {"id": "m_p1_b", "owner": 1, "x": 6, "y": 5, "units": [eng_maj._instantiate_entity(card_db.get_card("sol_fusiliers"), 1)], "hero": {}, "cargo": [], "stealthed": false, "moved_this_round": false, "unloaded_this_round": false, "committed_to": ""},
	}
	var inc_tie0 := MatchEngine.compute_player_income_breakdown(eng_maj.state, 0)
	var inc_tie1 := MatchEngine.compute_player_income_breakdown(eng_maj.state, 1)
	_assert(int(inc_tie0["groves_held"]) == 2 and int(inc_tie0["vp_per_round"]) == 0 and int(inc_tie1["vp_per_round"]) == 0, "2-2 Grove deadlock projects 0 VP/R for both players")
	eng_maj.state["armies"]["m_p0_c"] = {"id": "m_p0_c", "owner": 0, "x": 5, "y": 3, "units": [eng_maj._instantiate_entity(card_db.get_card("riv_grunts"), 0)], "hero": {}, "cargo": [], "stealthed": false, "moved_this_round": false, "unloaded_this_round": false, "committed_to": ""}
	var inc_lead0 := MatchEngine.compute_player_income_breakdown(eng_maj.state, 0)
	var inc_lead1 := MatchEngine.compute_player_income_breakdown(eng_maj.state, 1)
	_assert(int(inc_lead0["groves_held"]) == 3 and int(inc_lead0["vp_per_round"]) == 1 and int(inc_lead1["vp_per_round"]) == 0, "3-2 Grove majority projects +1 VP/R for leader and 0 VP/R for trailer")

	# Deep Recon Scout (stealth/recon) can move freely behind enemy lines outside supply tether to raid back Groves!
	eng_maj.state["armies"]["deep_scout"] = {"id": "deep_scout", "owner": 0, "x": 5, "y": 1, "units": [eng_maj._instantiate_entity(card_db.get_card("riv_lrrp"), 0)], "hero": {}, "cargo": [], "stealthed": true, "moved_this_round": false, "unloaded_this_round": false, "committed_to": ""}
	eng_maj.state["map"]["tiles"]["6,1"]["enclave"] = {}
	eng_maj.state["armies"].erase("m_p1_a")
	var scout_moves := eng_maj.get_valid_move_hexes(0, "deep_scout")
	_assert(scout_moves.has("6,1"), "Deep Recon Scout operates beyond supply tether to raid enemy back Grove [6,1]")

	# 1-6 Tactical Weapon Range Tiers + Spotter Visibility + Standoff 0-Counter Tests!
	_assert(int(card_db.get_card("sol_fusiliers").get("range", 1)) == 2 and int(card_db.get_card("riv_grunts").get("range", 1)) == 2, "General firefight infantry have weapon Range 2")
	_assert(int(card_db.get_card("riv_lrrp").get("range", 1)) == 3 and int(card_db.get_card("merc_sniper_pair").get("range", 1)) == 4, "Snipers have weapon Range 3-4")
	_assert(int(card_db.get_card("sol_howitzer").get("range", 1)) == 5 and int(card_db.get_card("rus_monolith_strider").get("range", 1)) == 6 and int(card_db.get_card("riv_silo").get("range", 1)) == 6, "Heavy Artillery & Ballistic Silos have weapon Range 5-6")
	var eng_rng := MatchEngine.new()
	eng_rng.init_match({"map_preset": "blitz", "seed": 4242, "decks": [card_db.starter_decks[0], card_db.starter_decks[1]]}, card_db)
	eng_rng.execute_action(0, {"type": "BID_INITIATIVE", "bid": {"manpower": 2}})
	eng_rng.execute_action(1, {"type": "BID_INITIATIVE", "bid": {}})
	eng_rng.state["active_player"] = 0
	eng_rng.state["armies"] = {
		"arty_p0": {"id": "arty_p0", "owner": 0, "x": 1, "y": 3, "units": [eng_rng._instantiate_entity(card_db.get_card("sol_howitzer"), 0)], "hero": {}, "cargo": [], "stealthed": false, "moved_this_round": false, "unloaded_this_round": false, "committed_to": ""},
		"vp_def_p1": {"id": "vp_def_p1", "owner": 1, "x": 5, "y": 3, "units": [eng_rng._instantiate_entity(card_db.get_card("sol_fusiliers"), 1)], "hero": {}, "cargo": [], "stealthed": false, "moved_this_round": false, "unloaded_this_round": false, "committed_to": ""},
	}
	eng_rng.state["map"]["tiles"]["5,3"]["owner"] = 1
	# Without a forward spotter, Range-5 Artillery at HQ [1,3] cannot fire blindly into Fog of War at [5,3] (dist 4)!
	var blind_tgts := eng_rng.attack_targets(0, "arty_p0")
	_assert(not blind_tgts.has("5,3"), "Standoff Artillery cannot fire blindly into Fog of War without a Forward Spotter")
	# Add a Recon spotter at [4,3] -> immediately illuminates [5,3] for Range-5 Artillery at HQ [1,3]!
	eng_rng.state["armies"]["spotter_p0"] = {"id": "spotter_p0", "owner": 0, "x": 4, "y": 3, "units": [eng_rng._instantiate_entity(card_db.get_card("riv_lrrp"), 0)], "hero": {}, "cargo": [], "stealthed": false, "moved_this_round": false, "unloaded_this_round": false, "committed_to": ""}
	var arty_tgts := eng_rng.attack_targets(0, "arty_p0")
	_assert(arty_tgts.has("5,3") and int(arty_tgts["5,3"]["distance"]) == 4, "Spotted by Forward Recon, Range-5 Artillery at [1,3] targets enemy infantry holding Center VP Grove [5,3] at distance 4")
	var rng_cr := RandomNumberGenerator.new()
	rng_cr.seed = 99
	var c_standoff := CombatResolver.start_combat(eng_rng.state, 0, 1, ["arty_p0"], "5,3", {"arty_p0": "1,3"}, rng_cr)
	_assert(bool(c_standoff["def_outranged"]) and int(c_standoff["min_att_dist"]) == 4 and int(c_standoff["def_max_range"]) == 2, "Range-5 Artillery shelling Range-2 Infantry at dist 4 flags def_outranged=true")
	_assert(CombatResolver.counter_fire_limit(c_standoff) == "OUT OF RANGE (R4 > R2)", "Only a reach gap displays a greater-than comparison")
	c_standoff["stage"] = "post_roll"
	c_standoff["att_roll"] = {"rolls": [6, 6, 5, 5]} # 4 lethal hits
	c_standoff["def_roll"] = {"rolls": [3, 3, 6]}    # 3 counter bolts!
	CombatResolver._recalc_tentative_damage(c_standoff)
	_assert(int(c_standoff["tentative_def_damage"]) == 0 and int(c_standoff["tentative_att_damage"]) >= 3, "Outranged Range-2 VP defender deals 0 counter-fire damage back to Range-5 Artillery despite rolling 3 counter bolts")
	CombatResolver.finalize_combat(eng_rng.state, c_standoff)
	_assert((not eng_rng.state["armies"].has("vp_def_p1")) and int(eng_rng.state["map"]["tiles"]["5,3"]["owner"]) == -1, "Ranged artillery kill wipes defender off VP Grove [5,3] and immediately clears enemy Grove ownership")

	# On-Map Tactical Smoke Screen Tests (Artillery Smoke Shell + Dual-Use Smoke Card + Standoff Blocking + 1-Opponent-Turn Decay)
	var eng_sm := MatchEngine.new()
	eng_sm.init_match({"map_preset": "blitz", "seed": 4242, "decks": [card_db.starter_decks[0], card_db.starter_decks[1]]}, card_db)
	eng_sm.execute_action(0, {"type": "BID_INITIATIVE", "bid": {"manpower": 2}})
	eng_sm.execute_action(1, {"type": "BID_INITIATIVE", "bid": {}})
	eng_sm.state["active_player"] = 0
	eng_sm.state["players"][0]["resources"]["juice"] = 0
	eng_sm.state["players"][1]["resources"]["juice"] = 5
	eng_sm.state["players"][1]["resources"]["manpower"] = 5
	eng_sm.state["armies"] = {
		"mortar_p0": {"id": "mortar_p0", "owner": 0, "x": 1, "y": 3, "units": [eng_sm._instantiate_entity(card_db.get_card("riv_puff_mortar"), 0)], "hero": {}, "cargo": [], "stealthed": false, "moved_this_round": false, "unloaded_this_round": false, "committed_to": ""},
		"screened_p0": {"id": "screened_p0", "owner": 0, "x": 5, "y": 3, "units": [eng_sm._instantiate_entity(card_db.get_card("riv_grunts"), 0)], "hero": {}, "cargo": [], "stealthed": false, "moved_this_round": false, "unloaded_this_round": false, "committed_to": ""},
		"sniper_p1": {"id": "sniper_p1", "owner": 1, "x": 8, "y": 3, "units": [eng_sm._instantiate_entity(card_db.get_card("merc_sniper_pair"), 1)], "hero": {}, "cargo": [], "stealthed": false, "moved_this_round": false, "unloaded_this_round": false, "committed_to": ""},
		"melee_p1": {"id": "melee_p1", "owner": 1, "x": 6, "y": 3, "units": [eng_sm._instantiate_entity(card_db.get_card("sol_cataphract"), 1)], "hero": {}, "cargo": [], "stealthed": false, "moved_this_round": false, "unloaded_this_round": false, "committed_to": ""},
	}
	var res_sm := eng_sm.execute_action(0, {"type": "SMOKE_HEX", "army_id": "mortar_p0", "target_key": "5,3"})
	_assert(bool(res_sm["ok"]) and MatchEngine.is_tile_smoked(eng_sm.state["map"]["tiles"]["5,3"]), "Artillery/Mortar fires Smoke Shell onto [5,3]")
	_assert(eng_sm.attack_targets(0, "mortar_p0").is_empty(), "Mortar cannot also fire lethal HE in the same round after firing Smoke")
	_assert(eng_sm.state.active_player == 1, "Firing smoke passes initiative")

	_assert(not eng_sm.attack_targets(1, "sniper_p1").has("5,3"), "Smoke Screen on [5,3] blocks enemy Range-4 Sniper standoff fire")
	_assert(eng_sm.attack_targets(1, "melee_p1").has("5,3"), "Adjacent melee (dist 1) can still attack into a Smoked hex")
	# The opposing player can also play Smoke Cover in Operations.

	eng_sm.state["players"][1]["explored"]["6,3"] = true
	eng_sm.state["players"][1]["hand"].append(card_db.get_card("merc_event_smoke").duplicate(true))
	var sm_card_idx: int = eng_sm.state["players"][1]["hand"].size() - 1
	var res_smc := eng_sm.execute_action(1, {"type": "SMOKE_HEX", "card_index": sm_card_idx, "target_key": "6,3"})
	_assert(bool(res_smc["ok"]) and MatchEngine.is_tile_smoked(eng_sm.state["map"]["tiles"]["6,3"]), "Dual-use Smoke Cover card deploys on-map Smoke Screen onto [6,3]")
	for who in [0, 1]:
		eng_sm.execute_action(who, {"type": "PASS"})
	_assert(eng_sm.state.order_phase == "attacks" and MatchEngine.is_tile_smoked(eng_sm.state.map.tiles["5,3"])
		and MatchEngine.is_tile_smoked(eng_sm.state.map.tiles["6,3"]), "Both smoke screens last through Attacks")
	for who in [0, 1]:
		eng_sm.execute_action(who, {"type": "PASS"})
	_assert(eng_sm.state.round == 2 and not MatchEngine.is_tile_smoked(eng_sm.state.map.tiles["5,3"])
		and not MatchEngine.is_tile_smoked(eng_sm.state.map.tiles["6,3"]), "Both Operations screens dissipate together at upkeep")


	# Terrain LOS, Direct 1-Row Bypass, Artillery Indirect Arc + Min Range (2), and Aircraft Immunity Tests!
	var eng_los := MatchEngine.new()
	eng_los.init_match({"map_preset": "blitz", "seed": 4242, "decks": [card_db.starter_decks[0], card_db.starter_decks[1]]}, card_db)
	eng_los.execute_action(0, {"type": "BID_INITIATIVE", "bid": {"manpower": 2}})
	eng_los.execute_action(1, {"type": "BID_INITIATIVE", "bid": {}})
	eng_los.state["active_player"] = 0
	eng_los.state["reveal_all"] = true
	for k_clr in ["1,3", "2,3", "3,3", "4,3", "5,3", "6,3"]:
		eng_los.state["map"]["tiles"][k_clr]["terrain"] = "clearing"
		eng_los.state["map"]["tiles"][k_clr]["smoke"] = {}
	eng_los.state["armies"] = {
		"sniper_p0": {"id": "sniper_p0", "owner": 0, "x": 1, "y": 3, "units": [eng_los._instantiate_entity(card_db.get_card("merc_sniper_pair"), 0)], "hero": {}, "cargo": [], "stealthed": false, "moved_this_round": false, "unloaded_this_round": false, "committed_to": ""},
		"arty_p0": {"id": "arty_p0", "owner": 0, "x": 1, "y": 4, "units": [eng_los._instantiate_entity(card_db.get_card("sol_howitzer"), 0)], "hero": {}, "cargo": [], "stealthed": false, "moved_this_round": false, "unloaded_this_round": false, "committed_to": ""},
		"tgt_gnd": {"id": "tgt_gnd", "owner": 1, "x": 5, "y": 3, "units": [eng_los._instantiate_entity(card_db.get_card("sol_fusiliers"), 1)], "hero": {}, "cargo": [], "stealthed": false, "moved_this_round": false, "unloaded_this_round": false, "committed_to": ""},
		"tgt_air": {"id": "tgt_air", "owner": 1, "x": 4, "y": 4, "units": [eng_los._instantiate_entity(card_db.get_card("riv_huey"), 1)], "hero": {}, "cargo": [], "stealthed": false, "moved_this_round": false, "unloaded_this_round": false, "committed_to": ""},
		"adj_enemy": {"id": "adj_enemy", "owner": 1, "x": 2, "y": 4, "units": [eng_los._instantiate_entity(card_db.get_card("sol_cataphract"), 1)], "hero": {}, "cargo": [], "stealthed": false, "moved_this_round": false, "unloaded_this_round": false, "committed_to": ""},
	}
	# 1. Direct Fire bypasses 1 row of units, blocked by 2+ rows of units
	eng_los.state["armies"]["row1"] = {"id": "row1", "owner": 0, "x": 2, "y": 3, "units": [eng_los._instantiate_entity(card_db.get_card("riv_grunts"), 0)], "hero": {}, "cargo": [], "stealthed": false, "moved_this_round": false, "unloaded_this_round": false, "committed_to": ""}
	_assert(eng_los.attack_targets(0, "sniper_p0").has("5,3"), "Direct fire (Sniper R4) bypasses 1 row of units at [2,3]")
	eng_los.state["armies"]["row2"] = {"id": "row2", "owner": 0, "x": 3, "y": 3, "units": [eng_los._instantiate_entity(card_db.get_card("riv_grunts"), 0)], "hero": {}, "cargo": [], "stealthed": false, "moved_this_round": false, "unloaded_this_round": false, "committed_to": ""}
	_assert(not eng_los.attack_targets(0, "sniper_p0").has("5,3"), "Direct fire is blocked by 2+ rows of intervening units ([2,3] & [3,3])")
	# 2. Artillery arcs cleanly over 2+ rows of units & Ridge/Canopy terrain!
	eng_los.state["map"]["tiles"]["3,3"]["terrain"] = "ridge"
	_assert(eng_los.attack_targets(0, "arty_p0").has("5,3"), "Indirect Artillery arcs cleanly over 2+ rows of units and Highland Ridges")
	# 3. Artillery CANNOT target Aircraft and CANNOT fire inside minimum range (dist 1)!
	_assert(not eng_los.attack_targets(0, "arty_p0").has("4,4"), "Indirect Artillery cannot target Flying Aircraft at [4,4]")
	_assert(not eng_los.attack_targets(0, "arty_p0").has("2,4"), "Indirect Artillery cannot fire into adjacent minimum-range deadzone [2,4] (dist 1)")
	# 4. Direct fire CAN target Aircraft, and Ridge blocks low-ground direct fire unless shooter is ON a Ridge!
	eng_los.state["armies"].erase("row1")
	eng_los.state["armies"].erase("row2")
	_assert(eng_los.attack_targets(0, "sniper_p0").has("4,4"), "Direct fire (Sniper) CAN target Flying Aircraft at [4,4]")
	_assert(not eng_los.attack_targets(0, "sniper_p0").has("5,3"), "Highland Ridge at [3,3] blocks low-ground direct fire from [1,3] to [5,3]")
	# Strict elevation: Ridge -> Ridge -> low valley is still shadowed, while Ridge -> Ridge -> Ridge (or Ridge over deep Canopy) stays clear!
	eng_los.state["map"]["tiles"]["1,3"]["terrain"] = "ridge"
	_assert(not eng_los.attack_targets(0, "sniper_p0").has("5,3"), "Ridge [1,3] shooting across a 2nd Ridge [3,3] into low valley [5,3] is shadowed")
	eng_los.state["map"]["tiles"]["5,3"]["terrain"] = "ridge"
	_assert(eng_los.attack_targets(0, "sniper_p0").has("5,3"), "Ridge-to-Ridge fire [1,3] -> [5,3] clears intervening crest cleanly")
	eng_los.state["map"]["tiles"]["5,3"]["terrain"] = "clearing"
	# 5. Deep Jungle (2+ Dense Canopy) blocks low-ground direct fire; 1 Canopy hex stays open; Ridge overlooks deep Canopy; Smoke curtain blocks interior LOS!
	eng_los.state["map"]["tiles"]["3,3"]["terrain"] = "canopy"
	eng_los.state["map"]["tiles"]["4,3"]["terrain"] = "canopy"
	_assert(eng_los.attack_targets(0, "sniper_p0").has("5,3"), "Shooter elevated on Highland Ridge [1,3] shoots over 2+ Dense Canopy hexes cleanly")
	eng_los.state["map"]["tiles"]["1,3"]["terrain"] = "clearing"
	_assert(not eng_los.attack_targets(0, "sniper_p0").has("5,3"), "2+ intervening Dense Canopy hexes ([3,3] & [4,3]) block low-ground direct fire")
	eng_los.state["map"]["tiles"]["4,3"]["terrain"] = "clearing"
	_assert(eng_los.attack_targets(0, "sniper_p0").has("5,3"), "Direct fire shoots across 1 intervening Dense Canopy hex [3,3]")
	eng_los.state["map"]["tiles"]["2,3"]["smoke"] = {"owner": 1, "opp_acted": false}
	_assert(not eng_los.attack_targets(0, "sniper_p0").has("5,3"), "Smoke curtain on interior hex [2,3] blocks direct Line of Sight")
	# 6. Fog-of-War Terrain & Smoke Vision Shadows (ground spotter shadowed behind Ridge/Smoke, Flying recon sees over!)
	eng_los.state["reveal_all"] = false
	for k_f in eng_los.state["map"]["tiles"].keys():
		eng_los.state["map"]["tiles"][k_f]["facility"] = {}
	eng_los.state["map"]["tiles"]["2,3"]["smoke"] = {}
	eng_los.state["map"]["tiles"]["3,3"]["terrain"] = "ridge"
	eng_los.state["armies"] = {
		"gnd_scout": {"id": "gnd_scout", "owner": 0, "x": 2, "y": 3, "units": [eng_los._instantiate_entity(card_db.get_card("riv_lrrp"), 0)], "hero": {}, "cargo": [], "stealthed": false, "moved_this_round": false, "unloaded_this_round": false, "committed_to": ""},
		"hidden_tgt": {"id": "hidden_tgt", "owner": 1, "x": 4, "y": 3, "units": [eng_los._instantiate_entity(card_db.get_card("sol_fusiliers"), 1)], "hero": {}, "cargo": [], "stealthed": false, "moved_this_round": false, "unloaded_this_round": false, "committed_to": ""},
	}
	var vis_ridge_blk := FogOfWar.compute_visibility(eng_los.state, 0)
	_assert(vis_ridge_blk["visible"].has("3,3") and not vis_ridge_blk["visible"].has("4,3"), "Ground Recon sees adjacent Highland Ridge [3,3] but is shadowed behind it at [4,3]")
	eng_los.state["map"]["tiles"]["3,3"]["terrain"] = "clearing"
	eng_los.state["map"]["tiles"]["3,3"]["smoke"] = {"owner": 1, "opp_acted": false}
	var vis_smoke_blk := FogOfWar.compute_visibility(eng_los.state, 0)
	_assert(vis_smoke_blk["visible"].has("3,3") and not vis_smoke_blk["visible"].has("4,3"), "Smoke curtain on [3,3] shadows ground Fog-of-War spotting behind it at [4,3]")
	eng_los.state["armies"]["air_scout"] = {"id": "air_scout", "owner": 0, "x": 2, "y": 3, "units": [eng_los._instantiate_entity(card_db.get_card("riv_huey"), 0)], "hero": {}, "cargo": [], "stealthed": false, "moved_this_round": false, "unloaded_this_round": false, "committed_to": ""}
	var vis_air_over := FogOfWar.compute_visibility(eng_los.state, 0)
	_assert(vis_air_over["visible"].has("4,3"), "Flying unit sees over Ridge/Smoke shadows to spot [4,3]")
	# 7. Unguarded Artillery deals 0 counter-fire when attacked by Adjacent melee (inside min range) OR by Aircraft!
	eng_los.state["armies"] = {
		"arty_p0": {"id": "arty_p0", "owner": 0, "x": 1, "y": 4, "units": [eng_los._instantiate_entity(card_db.get_card("sol_howitzer"), 0)], "hero": {}, "cargo": [], "stealthed": false, "moved_this_round": false, "unloaded_this_round": false, "committed_to": ""},
		"tgt_air": {"id": "tgt_air", "owner": 1, "x": 4, "y": 4, "units": [eng_los._instantiate_entity(card_db.get_card("riv_huey"), 1)], "hero": {}, "cargo": [], "stealthed": false, "moved_this_round": false, "unloaded_this_round": false, "committed_to": ""},
		"adj_enemy": {"id": "adj_enemy", "owner": 1, "x": 2, "y": 4, "units": [eng_los._instantiate_entity(card_db.get_card("sol_cataphract"), 1)], "hero": {}, "cargo": [], "stealthed": false, "moved_this_round": false, "unloaded_this_round": false, "committed_to": ""},
	}
	var rng_los := RandomNumberGenerator.new()
	rng_los.seed = 77
	var c_deadzone := CombatResolver.start_combat(eng_los.state, 1, 0, ["adj_enemy"], "1,4", {"adj_enemy": "2,4"}, rng_los)
	_assert(bool(c_deadzone["def_outranged"]), "Adjacent melee rushing inside Artillery min range (dist 1) triggers 0 counter-fire (def_outranged=true)")
	_assert(CombatResolver.counter_fire_limit(c_deadzone) == "TOO CLOSE FOR ARTILLERY", "The artillery dead zone is explained at point blank range")
	var c_air_raid := CombatResolver.start_combat(eng_los.state, 1, 0, ["tgt_air"], "1,4", {"tgt_air": "4,4"}, rng_los)
	_assert(bool(c_air_raid["def_outranged"]), "Aircraft raiding unguarded Artillery triggers 0 counter-fire (Artillery cannot shoot Aircraft)")
	_assert(CombatResolver.counter_fire_limit(c_air_raid) == "ARTILLERY CANNOT TARGET AIR", "Air immunity has its own explanation")
	CombatResolver.roll_engagement_volleys(eng_los.state, c_air_raid, rng_los)
	_assert(c_air_raid.phase_log.has("NO RETURN FIRE · ARTILLERY CANNOT TARGET AIR"), "The log explains the missing return fire")
	# 8. Fog-of-War regressions caught by 100-game Round-Robin audit:
	#    (a) COVERT_OP spy/sabotage cannot peek past a Ridge shadow into an unseen enemy facility
	#    (b) STAGE_ATTACK at dist 1 does NOT leak an undetected ultra-stealthed enemy (Canopy + Smoke)
	eng_los.state["reveal_all"] = false
	eng_los.state["players"][0]["explored"] = {}
	eng_los.state["players"][0]["resources"]["juice"] = 5
	for k_f2 in eng_los.state["map"]["tiles"].keys():
		eng_los.state["map"]["tiles"][k_f2]["facility"] = {}
		eng_los.state["map"]["tiles"][k_f2]["smoke"] = {}
		eng_los.state["map"]["tiles"][k_f2]["terrain"] = "clearing"
	eng_los.state["map"]["tiles"]["3,3"]["terrain"] = "ridge"
	eng_los.state["map"]["tiles"]["4,3"]["facility"] = eng_los._instantiate_entity(card_db.get_card("sol_collector"), 1)
	eng_los.state["map"]["tiles"]["2,2"]["terrain"] = "canopy"
	eng_los.state["map"]["tiles"]["2,2"]["smoke"] = {"owner": 1, "opp_acted": false}
	eng_los.state["armies"] = {
		"spy_p0": {"id": "spy_p0", "owner": 0, "x": 2, "y": 3, "units": [eng_los._instantiate_entity(card_db.get_card("kur_ghost"), 0)], "hero": {}, "cargo": [], "stealthed": true, "moved_this_round": false, "unloaded_this_round": false, "committed_to": ""},
		"ninja_p1": {"id": "ninja_p1", "owner": 1, "x": 2, "y": 2, "units": [eng_los._instantiate_entity(card_db.get_card("kur_ghost"), 1)], "hero": {}, "cargo": [], "stealthed": true, "moved_this_round": false, "unloaded_this_round": false, "committed_to": ""},
	}
	var res_blind_spy := eng_los.execute_action(0, {"type": "COVERT_OP", "army_id": "spy_p0", "op": "spy", "target_key": "4,3"})
	_assert(not bool(res_blind_spy["ok"]), "COVERT_OP spy cannot peek past Highland Ridge Fog-of-War shadow onto hidden facility [4,3]")
	_assert(not eng_los.attack_targets(0, "spy_p0").has("2,2"), "STAGE_ATTACK at dist 1 does NOT leak undetected Canopy+Smoke stealthed enemy at [2,2]")
	# Re-cloaking requires disengagement and prevents attacking this round.
	eng_los.state["armies"]["spy_p0"]["stealthed"] = false
	var res_adj_cloak := eng_los.execute_action(0, {"type": "TOGGLE_STEALTH", "army_id": "spy_p0"})
	_assert(not bool(res_adj_cloak["ok"]), "Cannot enter Stealth while adjacent to an enemy unit at [2,2]")
	eng_los.state["armies"]["ninja_p1"]["x"] = 4
	eng_los.state["armies"]["ninja_p1"]["y"] = 3
	eng_los.state["armies"]["ninja_p1"]["stealthed"] = false
	eng_los.state["armies"]["spy_p0"]["units"] = [eng_los._instantiate_entity(card_db.get_card("kur_fixers"), 0)]

	var res_dis_cloak := eng_los.execute_action(0, {"type": "TOGGLE_STEALTH", "army_id": "spy_p0"})
	_assert(res_dis_cloak.ok and eng_los.state.active_player == 1 and eng_los.state.armies.spy_p0.stealthed, "Re-cloaking costs one order")
	_assert(eng_los.attack_targets(0, "spy_p0").is_empty(), "Freshly cloaked unit cannot Ambush-attack on the same round (next-round Ambush)")

	# 10. Bribed Neutral Mercenary Enclave portrait art & id regression check
	var all_enc_art_ok := true
	for enc_tpl in MapGenerator.NEUTRAL_ENCLAVES:
		var u_enc: Dictionary = enc_tpl["unit"]
		var u_id := str(u_enc.get("id", u_enc.get("card_id", "")))
		if u_id == "" or card_db.get_card_art(u_id) == null:
			all_enc_art_ok = false
	_assert(all_enc_art_ok, "All 4 Neutral Enclave mercenary units carry valid id and resolve painted portrait artwork")
	eng_los.state["map"]["tiles"]["2,2"]["enclave"] = MapGenerator.NEUTRAL_ENCLAVES[0].duplicate(true)
	eng_los.execute_action(1, {"type": "PASS"})
	eng_los.state["players"][0]["resources"] = {"manpower": 5, "alloy": 5, "juice": 5, "resin": 5}
	var res_bribe_art := eng_los.execute_action(0, {"type": "BRIBE_ENCLAVE", "target_key": "2,2"})
	var bribed_aid := eng_los._find_army_at("2,2", 0)
	var bribed_u: Dictionary = eng_los.state["armies"][bribed_aid]["units"][0] if bribed_aid != "" else {}
	_assert(bool(res_bribe_art["ok"]) and str(bribed_u.get("id", "")) == "neutral_raiders" and card_db.get_card_art(str(bribed_u.get("id", ""))) != null, "Bribed Neutral Enclave mercenary spawns with populated id and non-null portrait texture")
