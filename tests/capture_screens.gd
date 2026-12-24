extends Control

## Captures real GPU-rendered 1280x720 screenshots of every screen to scratch/ for visual QA!

var out_dir: String = "/Users/orderandchaos/.gemini/antigravity-cli/brain/ca1eb4a9-af9b-4c79-bb98-e1fcc7c32fb6/scratch"


func _ready() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var env_dir := OS.get_environment("SNAP_OUT_DIR")
	if env_dir != "":
		out_dir = env_dir
	call_deferred("_run")


func _snap(filename: String) -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	DirAccess.make_dir_recursive_absolute(out_dir)
	img.save_png(out_dir + "/" + filename)
	print("Saved screenshot: ", filename, " (", img.get_width(), "x", img.get_height(), ")")


func _run() -> void:
	ProfileStore.reset_for_testing("user://qa_snap_profile.json")
	var main_packed: PackedScene = load("res://scenes/Main.tscn")
	var main_inst := main_packed.instantiate()
	add_child(main_inst)
	await get_tree().create_timer(0.25).timeout

	# 1. Main Menu
	await _snap("01_main_menu.png")

	if OS.get_environment("SNAP_FILTER") == "tutorial":
		await _run_tutorial_snaps(main_inst)
		NetworkManager.disconnect_session()
		DirAccess.remove_absolute(ProjectSettings.globalize_path("user://qa_snap_profile.json"))
		get_tree().quit(0)
		return

	# 2. Pack Shop Pedestal (Act I — sealed ordnance pouch + manifest spec card!)
	main_inst._show_pack_shop()
	await get_tree().create_timer(0.38).timeout
	var ps: PackShopView = main_inst._current_screen as PackShopView
	var rect_pedestal: Rect2 = ps._stage_area.get_global_rect()
	await _snap("02_pack_pedestal.png")

	# 2a. Faction Dossier Pack Pedestal QA (inverted Industrial White foil pouch!)
	ps._selected_pack_id = "faction_solari"
	ps._refresh_catalog_highlights()
	ps._enter_pedestal_mode(false)
	await get_tree().create_timer(0.18).timeout
	await _snap("02b_pack_dossier_pedestal.png")
	ps._selected_pack_id = "supply_drop"
	ps._refresh_catalog_highlights()
	ps._enter_pedestal_mode(false)
	await get_tree().create_timer(0.12).timeout

	# 2b. Pack Shop (open pack -> face-down card backs)
	ps._open_pack("supply_drop", true)
	await get_tree().create_timer(0.15).timeout
	var rect_unsealing: Rect2 = ps._stage_area.get_global_rect()
	await get_tree().create_timer(1.15).timeout
	var rect_backs: Rect2 = ps._stage_area.get_global_rect()
	var pre_positions: Array[Vector2] = []
	for st in ps._revealed_widgets:
		pre_positions.append(st.position)
	await _snap("02_pack_backs.png")

	# 3. Pack Shop flipped face-up (wait until ALL 5 cards finish flipping & verify ZERO layout drift!)
	ps._flip_all_cards()
	await get_tree().create_timer(0.20).timeout
	var rect_midflip: Rect2 = ps._stage_area.get_global_rect()
	var wait_t := 0.0
	while ps._mode != PackShopView.StageMode.COMPLETE and wait_t < 4.5:
		await get_tree().create_timer(0.10).timeout
		wait_t += 0.10
	await get_tree().create_timer(0.25).timeout
	var rect_complete: Rect2 = ps._stage_area.get_global_rect()
	var max_card_drift := 0.0
	for ci in range(mini(pre_positions.size(), ps._revealed_widgets.size())):
		max_card_drift = maxf(max_card_drift, pre_positions[ci].distance_to(ps._revealed_widgets[ci].position))
	print("DRIFT CHECK -> stage_rects equal: ", rect_pedestal.is_equal_approx(rect_unsealing) and rect_pedestal.is_equal_approx(rect_backs) and rect_pedestal.is_equal_approx(rect_midflip) and rect_pedestal.is_equal_approx(rect_complete), " | rect=", rect_pedestal, " | max_card_drift=", max_card_drift)
	var pack_stages: Array = ps._revealed_widgets
	if pack_stages.size() >= 3:
		pack_stages[1].set_forced_tilt(Vector2(-0.75, -0.25), 0.9)
		pack_stages[2].set_forced_tilt(Vector2(0.80, -0.35), 1.0)
	await get_tree().create_timer(0.15).timeout
	await _snap("03_pack_revealed.png")

	# 4. Editorial Collector Dossier Captures (Clean, zero demo buttons; Sunpillar + Image-Only 3D Parallax on Foils!)
	var modal: CardInspectModal = main_inst._current_screen._inspect_modal
	# 4a. Foil Epic tilted right-up (Sunpillar + Image-Only 3D depth parallax, locked card frame!)
	modal.show_card(CardDB.get_card("sol_dreadnought"), true, true)
	await get_tree().create_timer(0.20).timeout
	modal.get_card_stage().set_forced_tilt(Vector2(0.85, -0.45), 1.0)
	await get_tree().create_timer(0.12).timeout
	await _snap("04_card_showcase_holo.png")

	# 4b. Foil Hero tilted left-down (Sunpillar + Image-Only 3D depth parallax!)
	modal.show_card(CardDB.get_card("kur_hero_rei"), true, true)
	await get_tree().create_timer(0.18).timeout
	modal.get_card_stage().set_forced_tilt(Vector2(-0.85, 0.38), 1.0)
	await get_tree().create_timer(0.12).timeout
	await _snap("08_foil_cosmos_left.png")

	# 4c. Standard Non-Foil Tactic Editorial Dossier (Danger Close Barrage — clean no-demo-buttons layout!)
	modal.show_card(CardDB.get_card("riv_tactic_broken_arrow"), false, false)
	await get_tree().create_timer(0.15).timeout
	modal.get_card_stage().set_forced_tilt(Vector2(0.45, -0.22), 0.75)
	await get_tree().create_timer(0.12).timeout
	await _snap("12_dossier_tactic.png")
	modal.close()

	# 5. Deck Builder
	main_inst._show_deck_builder()
	await get_tree().create_timer(0.25).timeout
	await _snap("05_deck_builder.png")

	# 5b. Lobby View
	main_inst._show_lobby()
	await get_tree().create_timer(0.25).timeout
	await _snap("07_lobby.png")

	# 6. Active Match Board — first snap the redesigned Secret Initiative Bidding Modal!
	var pdeck := ProfileStore.decorate_deck_with_foils(CardDB.starter_decks[0])
	NetworkManager.start_solo_match(pdeck, CardDB.starter_decks[2], {"map_preset": "standard", "seed": 2026})
	await get_tree().create_timer(0.22).timeout
	main_inst._current_screen._board.center_board()
	# Allocate 2 bonus dice so the live 8-slot dice meter & 4-col resource cards show active state!
	main_inst._current_screen._try_increment_bid("manpower")
	main_inst._current_screen._try_increment_bid("juice")
	await get_tree().create_timer(0.12).timeout
	await _snap("13_initiative_bid.png")

	NetworkManager.send_match_action({"type": "BID_INITIATIVE", "bid": {"manpower": 2, "juice": 1}})
	NetworkManager.engine.execute_action(1, {"type": "BID_INITIATIVE", "bid": {}})
	NetworkManager._push_views_to_all()
	await get_tree().create_timer(0.25).timeout
	# Deploy a unit and Hero near HQ so we visually QA enlarged portrait tokens, hero star, supply perimeter & hand!
	var eng := NetworkManager.engine
	var hq_pos := HexMath.parse_key(str(eng.state["players"][0]["hq_key"]))
	var hero_pos := Vector2i(hq_pos.x, maxi(0, hq_pos.y - 1))
	var unit_pos := Vector2i(hq_pos.x + 1, hq_pos.y)
	eng.state["armies"]["qa_hero"] = {
		"id": "qa_hero", "owner": 0, "x": hero_pos.x, "y": hero_pos.y,
		"units": [], "hero": eng._instantiate_entity(CardDB.get_card("riv_hero_colonel"), 0),
		"stealthed": false, "moved_this_round": false,
	}
	eng.state["armies"]["qa_unit"] = {
		"id": "qa_unit", "owner": 0, "x": unit_pos.x, "y": unit_pos.y,
		"units": [eng._instantiate_entity(CardDB.get_card("riv_lrrp"), 0)], "hero": {},
		"stealthed": false, "moved_this_round": false,
	}
	eng._refresh_explored(0)
	NetworkManager._push_views_to_all()
	await get_tree().create_timer(0.25).timeout
	main_inst._current_screen._board.center_board()
	main_inst._current_screen._on_hex_clicked(HexMath.key(hero_pos), MOUSE_BUTTON_LEFT)
	await get_tree().create_timer(0.15).timeout
	await _snap("06_match_board.png")

	# 6b. Combat Battle Arena QA (Pre-Combat, Post-Roll Dice + Stack + Casualty Preview, and Resolved KIA!)
	var enemy_pos := Vector2i(unit_pos.x + 1, unit_pos.y)
	eng.state["armies"]["qa_att"] = {
		"id": "qa_att", "owner": 0, "x": unit_pos.x, "y": unit_pos.y,
		"units": [
			eng._instantiate_entity(CardDB.get_card("riv_gunboat"), 0),
			eng._instantiate_entity(CardDB.get_card("riv_lrrp"), 0),
		],
		"hero": eng._instantiate_entity(CardDB.get_card("riv_hero_colonel"), 0),
		"stealthed": false, "moved_this_round": false,
	}
	eng.state["armies"]["qa_def"] = {
		"id": "qa_def", "owner": 1, "x": enemy_pos.x, "y": enemy_pos.y,
		"units": [
			eng._instantiate_entity(CardDB.get_card("myc_drones"), 1),
			eng._instantiate_entity(CardDB.get_card("myc_mortar"), 1),
		],
		"hero": eng._instantiate_entity(CardDB.get_card("myc_hero_singer"), 1),
		"stealthed": false, "moved_this_round": false,
	}
	eng.state["players"][0]["resources"] = {"manpower": 5, "alloy": 5, "juice": 5, "resin": 5}
	eng.state["players"][1]["resources"] = {"manpower": 5, "alloy": 5, "juice": 5, "resin": 5}
	eng.state["players"][0]["hand"].append(CardDB.get_card("riv_tactic_broken_arrow").duplicate(true))
	eng.state["players"][0]["hand"].append(CardDB.get_card("riv_event_chaff").duplicate(true))
	eng.state["players"][1]["hand"].append(CardDB.get_card("myc_tactic_bloom").duplicate(true))
	var cmb := CombatResolver.start_combat(eng.state, 0, 1, ["qa_att"], HexMath.key(enemy_pos), {"qa_att": HexMath.key(unit_pos)}, eng.rng)
	cmb["awaiting_priority"] = "attacker"
	cmb["defender_passed"] = true
	cmb["last_event_side"] = "defender"
	cmb["last_event_summary"] = "AI — VERDANT BLOOM (DEF) PASSED"
	cmb["phase_log"].append("AI — VERDANT BLOOM (DEF) passed priority.")
	eng.state["combat"] = cmb
	eng.state["phase"] = "combat_priority"
	NetworkManager._push_views_to_all()
	await get_tree().create_timer(0.20).timeout
	await _snap("15_combat_pre.png")

	# Roll engagement dice + have enemy push a card onto stack so we QA rolled dice tiles, clash equation, casualty preview & enemy stack card!
	CombatResolver.roll_engagement_volleys(eng.state, eng.state["combat"], eng.rng)
	var def_drop_idx: int = eng.state["players"][1]["hand"].size() - 1
	CombatResolver.apply_priority_action(eng.state, eng.state["combat"], "defender", "card", def_drop_idx, eng.rng)
	eng.state["combat"]["awaiting_priority"] = "attacker"
	NetworkManager._push_views_to_all()
	await get_tree().create_timer(0.35).timeout
	await _snap("16_combat_post_roll.png")

	# Resolve stack + finalize combat so we QA KIA fallen unit cards, survivors, rolled dice & battle log!
	while not eng.state["combat"]["stack"].is_empty():
		CombatResolver.resolve_top_of_stack(eng.state, eng.state["combat"], eng.rng)
	eng.state["combat"] = CombatResolver.finalize_combat(eng.state, eng.state["combat"])
	eng.state["phase"] = "combat_resolved"
	NetworkManager._push_views_to_all()
	await get_tree().create_timer(0.25).timeout
	await _snap("17_combat_resolved.png")

	# 7. After-Action Debrief Modal QA
	eng.state["phase"] = "game_over"
	eng.state["winner"] = 0
	eng.state["players"][0]["vp"] = 28
	eng.state["players"][1]["vp"] = 19
	eng.state["win_type"] = "vp"
	eng.state["win_reason"] = "Commander reached 14 Victory Points (14–9)."
	NetworkManager._push_views_to_all()
	await get_tree().create_timer(0.15).timeout
	await _snap("14_gameover_debrief.png")

	# 8. Guided Field Bootcamp Tutorial QA (Spotlights on Bid, Hand Card, Hex Arrow, Combat Fate & Counter!)
	await _run_tutorial_snaps(main_inst)

	NetworkManager.disconnect_session()
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://qa_snap_profile.json"))
	get_tree().quit(0)


func _run_tutorial_snaps(main_inst: Node) -> void:
	NetworkManager.start_tutorial()
	NetworkManager._ai_timer = 99.0
	await get_tree().create_timer(0.28).timeout
	var mv_t: MatchView = main_inst._current_screen as MatchView
	mv_t._board.center_board()
	await get_tree().create_timer(0.15).timeout
	await _snap("18_tutorial_bid.png")

	# Step 01 -> 02 (Hand Card Spotlight on Field Pump Station Collector!)
	NetworkManager._ai_timer = 99.0
	NetworkManager.send_match_action({"type": "BID_INITIATIVE", "bid": {"manpower": 1}})
	var teng := NetworkManager.engine
	var ttut := NetworkManager.tutorial
	var e1 := ttut.choose_enemy_action(teng)
	teng.execute_action(1, e1)
	ttut.on_action_executed(teng, 1, e1)
	NetworkManager._ai_timer = 99.0
	NetworkManager._push_views_to_all()
	await get_tree().create_timer(0.22).timeout
	mv_t._board.center_board()
	mv_t._refresh_inspector("1,3")
	await get_tree().create_timer(0.12).timeout
	await _snap("19_tutorial_collector.png")

	var find_h := func(cid: String) -> int:
		for hi in range(teng.state["players"][0]["hand"].size()):
			if str(teng.state["players"][0]["hand"][hi]["id"]) == cid:
				return hi
		return -1

	# Step 02 -> 03 (Collector deployed on [1,3], AL +5/R live! Spotlight on 0-AP Supply Drop!)
	NetworkManager.send_match_action({"type": "DEPLOY_CARD", "card_index": find_h.call("riv_collector"), "target_key": "1,3"})
	mv_t._refresh_inspector("1,3")
	await get_tree().create_timer(0.18).timeout
	await _snap("19b_tutorial_supply_drop.png")

	# Step 03 -> 04 (Supply Drop fired for 0 AP! Spotlight on DRAW · 1AP!)
	NetworkManager.send_match_action({"type": "PLAY_SUPPLY_DROP", "card_index": find_h.call("riv_event_airdrop")})
	await get_tree().create_timer(0.18).timeout
	await _snap("19c_tutorial_draw.png")

	# Step 04 -> 05 -> 06 -> 07 (Draw Card + Deploy Barge & Hero -> Pulsing Hex Beacon + Arrow [1,2] -> [2,2])
	NetworkManager.send_match_action({"type": "DRAW_CARD"})
	NetworkManager.send_match_action({"type": "DEPLOY_CARD", "card_index": find_h.call("riv_gunboat"), "target_key": "1,2"})
	NetworkManager.send_match_action({"type": "DEPLOY_CARD", "card_index": find_h.call("riv_hero_colonel"), "target_key": "1,2"})
	mv_t._refresh_inspector("3,2")
	NetworkManager._ai_timer = 99.0
	await get_tree().create_timer(0.20).timeout
	await _snap("20_tutorial_move.png")

	# Advance cleanly to Step 10 (Combat Hero Fate Spotlight) & Step 11 (Combat Counter Spotlight!)
	var a_tut := ""
	for aid in teng.state["armies"].keys():
		if int(teng.state["armies"][aid]["owner"]) == 0:
			a_tut = aid
			break
	NetworkManager.send_match_action({"type": "MOVE_ARMY", "army_id": a_tut, "target_key": "2,2"})
	NetworkManager.send_match_action({"type": "END_ACTION_PHASE"})
	for _k in range(5):
		if teng.state["phase"] == "action" and int(teng.state["active_player"]) == 1:
			var ea := ttut.choose_enemy_action(teng)
			teng.execute_action(1, ea)
			ttut.on_action_executed(teng, 1, ea)
	NetworkManager.send_match_action({"type": "BID_INITIATIVE", "bid": {}})
	var eb2 := ttut.choose_enemy_action(teng)
	teng.execute_action(1, eb2)
	ttut.on_action_executed(teng, 1, eb2)
	NetworkManager.send_match_action({"type": "MOVE_ARMY", "army_id": a_tut, "target_key": "3,2"})
	NetworkManager.send_match_action({"type": "END_ACTION_PHASE"})
	var ea2 := ttut.choose_enemy_action(teng)
	teng.execute_action(1, ea2)
	ttut.on_action_executed(teng, 1, ea2)
	NetworkManager._ai_timer = 99.0
	NetworkManager._push_views_to_all()
	await get_tree().create_timer(0.25).timeout
	await _snap("20b_tutorial_combat_pre.png")

	NetworkManager.send_match_action({"type": "COMBAT_RESPONSE", "choice": "pass"})
	var ec1 := ttut.choose_enemy_action(teng)
	teng.execute_action(1, ec1)
	ttut.on_action_executed(teng, 1, ec1)
	NetworkManager._ai_timer = 99.0
	NetworkManager._push_views_to_all()
	await get_tree().create_timer(0.32).timeout
	await _snap("21_tutorial_combat_fate.png")

	NetworkManager.send_match_action({"type": "COMBAT_RESPONSE", "choice": "fate"})
	var ec2 := ttut.choose_enemy_action(teng)
	teng.execute_action(1, ec2)
	ttut.on_action_executed(teng, 1, ec2)
	NetworkManager._ai_timer = 99.0
	NetworkManager._push_views_to_all()
	await get_tree().create_timer(0.28).timeout
	await _snap("22_tutorial_combat_counter.png")

	# Counter Mist -> Resolve Counter -> Resolve Hero Fate -> Resolved Victory KIA screen!
	NetworkManager.send_match_action({"type": "COMBAT_RESPONSE", "choice": "card", "card_index": find_h.call("riv_event_chaff")})
	NetworkManager.send_match_action({"type": "COMBAT_RESPONSE", "choice": "pass"})
	NetworkManager.send_match_action({"type": "COMBAT_RESPONSE", "choice": "pass"})
	NetworkManager._ai_timer = 99.0
	NetworkManager._push_views_to_all()
	await get_tree().create_timer(0.32).timeout
	await _snap("23_tutorial_combat_resolved.png")

	# Showcase 1UPT + APC Cargo Unload + Air Overflight + Anti-Air Map Visuals!
	NetworkManager.tutorial.active = false
	teng.state["phase"] = "action"
	teng.state["active_player"] = 0
	teng.state["players"][0]["ap"] = 10
	teng.state["combat"] = {}
	teng.state["contested_battles"] = []
	teng.state["armies"] = {
		"qa_apc": {
			"id": "qa_apc", "owner": 0, "x": 2, "y": 2,
			"units": [teng._instantiate_entity(CardDB.get_card("riv_amtrac_apc"), 0)],
			"hero": {}, "cargo": [teng._instantiate_entity(CardDB.get_card("riv_lrrp"), 0), teng._instantiate_entity(CardDB.get_card("riv_lrrp"), 0)],
			"stealthed": false, "moved_this_round": false, "unloaded_this_round": false, "committed_to": "3,2",
		},
		"qa_chopper": {
			"id": "qa_chopper", "owner": 0, "x": 1, "y": 1,
			"units": [teng._instantiate_entity(CardDB.get_card("riv_huey"), 0)],
			"hero": {}, "cargo": [teng._instantiate_entity(CardDB.get_card("riv_lrrp"), 0)],
			"stealthed": false, "moved_this_round": false, "unloaded_this_round": false, "committed_to": "",
		},
		"qa_enemy_gnd": {
			"id": "qa_enemy_gnd", "owner": 1, "x": 3, "y": 2,
			"units": [teng._instantiate_entity(CardDB.get_card("myc_drones"), 1)],
			"hero": {}, "cargo": [], "stealthed": false, "moved_this_round": false, "unloaded_this_round": false, "committed_to": "",
		},
		"qa_enemy_aa": {
			"id": "qa_enemy_aa", "owner": 1, "x": 4, "y": 1,
			"units": [teng._instantiate_entity(CardDB.get_card("rus_flak_walker"), 1)],
			"hero": {}, "cargo": [], "stealthed": false, "moved_this_round": false, "unloaded_this_round": false, "committed_to": "",
		},
	}
	teng.state["contested_battles"] = [{
		"id": "bat_qa", "target_key": "3,2", "attacker_idx": 0, "defender_idx": 1,
		"attacker_army_ids": ["qa_apc"], "from_keys": {"qa_apc": "2,2"},
	}]
	NetworkManager._push_views_to_all()
	await get_tree().create_timer(0.18).timeout
	mv_t._board.center_board()
	mv_t._refresh_inspector("2,2")
	mv_t._enter_unload_mode("qa_apc", mv_t.view["armies"]["qa_apc"], 0)
	await get_tree().create_timer(0.18).timeout
	await _snap("24_apc_unload_and_air.png")
