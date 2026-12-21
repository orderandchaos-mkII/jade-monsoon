extends Control

## Captures real GPU-rendered 1280x720 screenshots of every screen to scratch/ for visual QA!

const OUT_DIR := "/Users/orderandchaos/.gemini/antigravity-cli/brain/cbbede60-1a5f-416e-88ed-864804e9a13c/scratch"


func _ready() -> void:
	call_deferred("_run")


func _snap(filename: String) -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	img.save_png(OUT_DIR + "/" + filename)
	print("Saved screenshot: ", filename, " (", img.get_width(), "x", img.get_height(), ")")


func _run() -> void:
	ProfileStore.reset_for_testing("user://qa_snap_profile.json")
	var main_packed: PackedScene = load("res://scenes/Main.tscn")
	var main_inst := main_packed.instantiate()
	add_child(main_inst)
	await get_tree().create_timer(0.25).timeout

	# 1. Main Menu
	await _snap("01_main_menu.png")

	# 2. Pack Shop (open pack -> face-down card backs)
	main_inst._show_pack_shop()
	await get_tree().create_timer(0.2).timeout
	main_inst._current_screen._open_pack("supply_drop", true)
	await get_tree().create_timer(0.45).timeout
	await _snap("02_pack_backs.png")

	# 3. Pack Shop flipped face-up (tilt middle card so 3D Parallax + Sunpillar Foil shows live on pack table!)
	main_inst._current_screen._flip_all_cards()
	await get_tree().create_timer(0.95).timeout
	var pack_stages: Array = main_inst._current_screen._revealed_widgets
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

	NetworkManager.disconnect_session()
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://qa_snap_profile.json"))
	get_tree().quit(0)
