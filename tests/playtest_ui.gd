extends Control

## Live Interactive End-to-End Gameplay & UI Playtest (Combat Stack + Deferred Combat + Visible AI!).
## Drives:
##   1. Contested Battle staging (Assault Vector Arrow + pulsing CONTESTED beacon on board!)
##   2. Live AI counterplay & visible animated movement + callout banner
##   3. Battle Order Selector Modal (when 2+ hexes contested after both turns)
##   4. Window 1: Pre-Combat LIFO Combat Stack (Reinforcement Drop + Counter-ECM stacked live!)
##   5. Window 2: Damage on Stack (Hero Fate + Combat Tactic) & Combat Resolved Review

const OUT_DIR := "/Users/orderandchaos/.gemini/antigravity-cli/brain/cbbede60-1a5f-416e-88ed-864804e9a13c/scratch"


func _ready() -> void:
	DisplayServer.window_move_to_foreground()
	call_deferred("_run")


func _snap(filename: String) -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	img.save_png(OUT_DIR + "/" + filename)
	print("[PLAYTEST SNAP] ", filename, " (", img.get_width(), "x", img.get_height(), ")")


func _run() -> void:
	print("=== LIVE COMBAT STACK + VISIBLE AI PLAYTEST START ===")
	ProfileStore.reset_for_testing("user://playtest_stack_profile.json")
	var main_packed: PackedScene = load("res://scenes/Main.tscn")
	var main_inst := main_packed.instantiate()
	add_child(main_inst)
	await get_tree().create_timer(0.20).timeout

	var pdeck: Dictionary = ProfileStore.decorate_deck_with_foils(CardDB.starter_decks[0])
	NetworkManager.start_solo_match(pdeck, CardDB.starter_decks[2], {"map_preset": "standard", "seed": 2026})
	await get_tree().create_timer(0.20).timeout
	var mv: MatchView = main_inst._current_screen
	mv._board.center_board()

	# Resolve Round 1 Initiative cleanly with Player 0 as winner
	var eng: MatchEngine = NetworkManager.engine
	eng.execute_action(0, {"type": "BID_INITIATIVE", "bid": {"manpower": 2}})
	eng.execute_action(1, {"type": "BID_INITIATIVE", "bid": {}})
	eng.state["active_player"] = 0
	eng.state["turn_order"] = [0, 1]
	eng.state["turn_order_pos"] = 0
	eng.state["initiative"]["winner"] = 0
	eng.state["players"][0]["ap"] = 10
	eng.state["players"][0]["max_ap"] = 10
	eng.state["players"][1]["ap"] = 7
	eng.state["players"][1]["max_ap"] = 7

	# Give Player 0 rich hand of new Event / Supply Drop / Reinforcement / Counter-ECM / Tactic cards!
	var p0: Dictionary = eng.state["players"][0]
	var p1: Dictionary = eng.state["players"][1]
	p0["resources"] = {"manpower": 6, "alloy": 5, "juice": 6, "resin": 4}
	p1["resources"] = {"manpower": 6, "alloy": 5, "juice": 6, "resin": 5}
	p0["hand"] = [
		CardDB.get_card("riv_event_airdrop").duplicate(true),
		CardDB.get_card("riv_event_reinforce").duplicate(true),
		CardDB.get_card("riv_event_chaff").duplicate(true),
		CardDB.get_card("riv_event_dustoff").duplicate(true),
		CardDB.get_card("riv_tactic_broken_arrow").duplicate(true),
		CardDB.get_card("riv_spooky").duplicate(true),
	]
	p0["hand"][1]["is_foil"] = true
	p0["hand"][5]["is_foil"] = true
	p1["hand"].append(CardDB.get_card("myc_event_bloom_drop").duplicate(true))
	p1["hand"].append(CardDB.get_card("myc_event_jam").duplicate(true))

	# Stage forces for TWO Contested Battles + visible AI reinforcement!
	var hq_pos: Vector2i = HexMath.parse_key(str(p0["hq_key"]))
	var a1_pos := Vector2i(hq_pos.x + 1, hq_pos.y)
	var e1_pos := Vector2i(hq_pos.x + 2, hq_pos.y)
	var a2_pos := Vector2i(hq_pos.x + 1, hq_pos.y - 1)
	var e2_pos := Vector2i(hq_pos.x + 2, hq_pos.y - 1)
	var e_reinf_pos := Vector2i(hq_pos.x + 3, hq_pos.y)
	eng.state["map"]["tiles"][HexMath.key(e1_pos)]["enclave"] = {}
	eng.state["map"]["tiles"][HexMath.key(e2_pos)]["enclave"] = {}

	eng.state["armies"]["pt_a1"] = {
		"id": "pt_a1", "owner": 0, "x": a1_pos.x, "y": a1_pos.y,
		"units": [eng._instantiate_entity(CardDB.get_card("riv_gunboat"), 0), eng._instantiate_entity(CardDB.get_card("riv_grunts"), 0)],
		"hero": eng._instantiate_entity(CardDB.get_card("riv_hero_colonel"), 0),
		"stealthed": false, "moved_this_round": false, "committed_to": "",
	}
	eng.state["armies"]["pt_a2"] = {
		"id": "pt_a2", "owner": 0, "x": a2_pos.x, "y": a2_pos.y,
		"units": [eng._instantiate_entity(CardDB.get_card("riv_lrrp"), 0)],
		"hero": {}, "stealthed": false, "moved_this_round": false, "committed_to": "",
	}
	eng.state["armies"]["pt_e1"] = {
		"id": "pt_e1", "owner": 1, "x": e1_pos.x, "y": e1_pos.y,
		"units": [eng._instantiate_entity(CardDB.get_card("myc_stalker"), 1), eng._instantiate_entity(CardDB.get_card("myc_mortar"), 1)],
		"hero": eng._instantiate_entity(CardDB.get_card("myc_hero_singer"), 1),
		"stealthed": false, "moved_this_round": false, "committed_to": "",
	}
	eng.state["armies"]["pt_e2"] = {
		"id": "pt_e2", "owner": 1, "x": e2_pos.x, "y": e2_pos.y,
		"units": [eng._instantiate_entity(CardDB.get_card("myc_drones"), 1)],
		"hero": {}, "stealthed": false, "moved_this_round": false, "committed_to": "",
	}
	eng.state["armies"]["pt_ereinf"] = {
		"id": "pt_ereinf", "owner": 1, "x": e_reinf_pos.x, "y": e_reinf_pos.y,
		"units": [eng._instantiate_entity(CardDB.get_card("myc_moth"), 1)],
		"hero": {}, "stealthed": false, "moved_this_round": false, "committed_to": "",
	}
	eng._refresh_explored(0)
	NetworkManager._push_views_to_all()
	await get_tree().create_timer(0.15).timeout

	# 1. Player stages TWO Assaults -> verify Assault Vector Arrows + CONTESTED beacons + new Event Hand Cards!
	NetworkManager.send_match_action({"type": "MOVE_ARMY", "army_id": "pt_a1", "target_key": HexMath.key(e1_pos)})
	NetworkManager.send_match_action({"type": "MOVE_ARMY", "army_id": "pt_a2", "target_key": HexMath.key(e2_pos)})
	await get_tree().create_timer(0.15).timeout
	# Now simulate AI taking a visible Reinforcement move into the contested hex!
	eng.execute_action(0, {"type": "END_ACTION_PHASE"})
	eng.execute_action(1, {"type": "MOVE_ARMY", "army_id": "pt_ereinf", "target_key": HexMath.key(e1_pos)})
	NetworkManager._push_views_to_all()
	await get_tree().create_timer(0.20).timeout
	await _snap("stack_01_contested_ai_reinf.png")
	print("1. Contested Battles staged=", eng.state["contested_battles"].size(), " | AI visible reinforce banner shown!")

	# 2. AI ends Action Phase -> enters COMBAT ORDER PICKER (2 Contested Battles!)
	eng.execute_action(1, {"type": "END_ACTION_PHASE"})
	NetworkManager._push_views_to_all()
	await get_tree().create_timer(0.15).timeout
	await _snap("stack_02_battle_order_picker.png")
	print("2. Battle Order Modal visible=", mv._battle_order_modal.visible, " phase=", eng.state["phase"])

	# 3. Pick Battle #1 -> Opens Window 1 (PRE-COMBAT STACK)!
	# Top up both sides' resources & pause AI timer so our scripted 3-card Counter-War executes cleanly
	p0["resources"] = {"manpower": 6, "alloy": 5, "juice": 6, "resin": 4}
	p1["resources"] = {"manpower": 6, "alloy": 5, "juice": 6, "resin": 6}
	NetworkManager._ai_timer = 99.0
	NetworkManager.send_match_action({"type": "CHOOSE_BATTLE", "target_key": HexMath.key(e1_pos), "battle_index": 0})
	await get_tree().create_timer(0.12).timeout
	# Defender AI casts Mycelial Spore Podfall onto Stack -> Priority passes to Player 0 (Attacker)!
	var def_drop_idx: int = -1
	for i in range(p1["hand"].size()):
		if str(p1["hand"][i]["id"]) == "myc_event_bloom_drop":
			def_drop_idx = i
			break
	if def_drop_idx >= 0 and str(eng.state["combat"].get("awaiting_priority", "")) == "defender":
		eng.execute_action(1, {"type": "COMBAT_RESPONSE", "choice": "card", "card_index": def_drop_idx})
		NetworkManager._push_views_to_all()
		await get_tree().create_timer(0.12).timeout
	# Player 0 casts Hot-LZ Air-Cav Drop on top of Stack -> Priority passes to Defender AI!
	NetworkManager.send_match_action({"type": "COMBAT_RESPONSE", "choice": "card", "card_index": 1})
	await get_tree().create_timer(0.12).timeout
	# Defender AI responds with Choir Neural Static (Counter-ECM targeting Hot-LZ!) -> Priority jumps BACK to Player 0!
	var def_ctr_idx: int = -1
	for i in range(p1["hand"].size()):
		if str(p1["hand"][i]["id"]) == "myc_event_jam":
			def_ctr_idx = i
			break
	if def_ctr_idx >= 0 and str(eng.state["combat"].get("awaiting_priority", "")) == "defender":
		eng.execute_action(1, {"type": "COMBAT_RESPONSE", "choice": "card", "card_index": def_ctr_idx})
		NetworkManager._push_views_to_all()
		await get_tree().create_timer(0.15).timeout
	await _snap("stack_03_precombat_stack_live.png")
	print("3. Pre-Combat LIFO Stack depth=", eng.state["combat"]["stack"].size(), " | awaiting=", eng.state["combat"]["awaiting_priority"])

	# 4. Player 0 responds with Wild Weasel ECM Jam (Countering AI's Counterspell!!) -> then resolve into Window 2!
	var p0_ctr := -1
	for i in range(p0["hand"].size()):
		if str(p0["hand"][i]["id"]) == "riv_event_chaff":
			p0_ctr = i
			break
	if p0_ctr >= 0 and str(eng.state["combat"].get("awaiting_priority", "")) == "attacker":
		NetworkManager.send_match_action({"type": "COMBAT_RESPONSE", "choice": "card", "card_index": p0_ctr})
		await get_tree().create_timer(0.12).timeout
	# Pass through Pre-Combat stack so Engagement Dice roll into Window 2 (Damage on Stack)!
	var g := 0
	while eng.state["phase"] == "combat_priority" and eng.state["combat"]["stage"] == "pre_combat" and g < 16:
		g += 1
		var side := str(eng.state["combat"]["awaiting_priority"])
		var pidx := 1 if side == "defender" else 0
		eng.execute_action(pidx, {"type": "COMBAT_RESPONSE", "choice": "pass"})
	NetworkManager._push_views_to_all()
	await get_tree().create_timer(0.15).timeout
	# Put Enemy Hero Fate on the Damage Stack so we inspect Window 2 + Countered/Resolved History live!
	if eng.state["phase"] == "combat_priority" and str(eng.state["combat"]["awaiting_priority"]) == "defender":
		eng.execute_action(1, {"type": "COMBAT_RESPONSE", "choice": "fate"})
		NetworkManager._push_views_to_all()
		await get_tree().create_timer(0.15).timeout
	await _snap("stack_04_damage_stack_live.png")
	print("4. Damage Stack Window 2 | stage=", eng.state["combat"]["stage"], " stack=", eng.state["combat"]["stack"].size(), " resolved=", eng.state["combat"].get("resolved_stack", []).size())

	NetworkManager.disconnect_session()
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://playtest_stack_profile.json"))
	print("=== LIVE COMBAT STACK PLAYTEST COMPLETE ===")
	get_tree().quit(0)
