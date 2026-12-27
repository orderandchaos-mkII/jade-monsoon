extends Node

## Runs full UI smoke test inside real Godot SceneTree with all Autoloads active.
## Run with: godot --headless --path . res://tests/TestUISmoke.tscn

var _passed := 0
var _failed := 0


func _assert(cond: bool, msg: String) -> void:
	if cond:
		_passed += 1
		print("  [PASS] ", msg)
	else:
		_failed += 1
		printerr("  [FAIL] ", msg)


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	print("=== JADE MONSOON UI & SCENE SMOKE TEST ===")
	ProfileStore.reset_for_testing()

	var main_packed: PackedScene = load("res://scenes/Main.tscn")
	_assert(main_packed != null, "Loaded res://scenes/Main.tscn")
	var main_inst := main_packed.instantiate()
	add_child(main_inst)
	await get_tree().process_frame
	_assert(main_inst._current_screen is MainMenuView, "Mounted MainMenuView cleanly")

	var hub: MainMenuView = main_inst._current_screen
	ProfileStore.last_save_error = "Test write error"
	ProfileStore.recovery_path = "user://example.corrupt"
	hub.refresh()
	_assert(hub._save_notice.visible and hub._save_notice.text.contains("Test write error") and hub._save_notice.text.contains("example.corrupt"), "Hub displays save failures and recovery location")
	ProfileStore.last_save_error = ""
	ProfileStore.recovery_path = ""
	hub.refresh()
	_assert(not hub._save_notice.visible, "No warning for a healthy save")

	# Exercise LobbyView
	main_inst._show_lobby()
	await get_tree().process_frame
	_assert(main_inst._current_screen is LobbyView, "Mounted LobbyView cleanly")

	# Exercise DeckBuilderView
	main_inst._show_deck_builder()
	await get_tree().process_frame
	_assert(main_inst._current_screen is DeckBuilderView, "Mounted DeckBuilderView cleanly")

	# Exercise PackShopView + open a Welcome Pack through UI
	main_inst._show_pack_shop()
	await get_tree().process_frame
	_assert(main_inst._current_screen is PackShopView, "Mounted PackShopView cleanly")
	main_inst._current_screen._open_pack("supply_drop", true)
	_assert(ProfileStore.data["unopened_packs"].size() == 2, "PackShopView opened Welcome Pack cleanly")

	var shop: PackShopView = main_inst._current_screen
	shop._open_pack("supply_drop", true)
	shop._open_pack("faction_solari", false)
	_assert(shop._buy_open_btn.disabled and shop._open_free_btn.disabled and ProfileStore.data.unopened_packs.size() == 2 and ProfileStore.data.scrip == 250, "An unfinished reveal blocks repeat purchases")
	shop._flip_all_cards()
	_assert(shop._flipped_count == 5 and not shop._open_free_btn.disabled and not shop._buy_open_btn.disabled, "Revealing all cards restores purchases")

	# Exercise Holographic Foil CardInspectModal on an Epic with bespoke art
	var epic_card := CardDB.get_card("sol_dreadnought")
	main_inst._current_screen._inspect_modal.show_card(epic_card, true, true)
	await get_tree().process_frame
	_assert(main_inst._current_screen._inspect_modal.visible, "CardInspectModal displays Foil Epic showcase cleanly")
	var modal: CardInspectModal = main_inst._current_screen._inspect_modal
	var heavy_armor := false
	for button: Button in modal.find_children("*", "Button", true, false):
		if button.text == CardText.label("heavy_armor"):
			button.grab_focus()
			for line: Label in modal.find_children("*", "Label", true, false):
				if line.text == CardText.ABILITIES["heavy_armor"]:
					heavy_armor = button.button_pressed
			break
	_assert(heavy_armor, "Focusing an ability switches the card dossier to its rule")
	modal.close()
	main_inst._show_main_menu()
	await get_tree().process_frame
	_assert(CardDB._art_cache.keys().all(func(path): return not path.contains("/cards/") and not path.contains("/depth/")), "Returning to the menu releases card textures")

	# Start Solo Match -> verify MatchView attaches & renders view
	var pdeck := ProfileStore.decorate_deck_with_foils(CardDB.starter_decks[0])
	var res := NetworkManager.start_solo_match(pdeck, CardDB.starter_decks[2], {"map_preset": "standard", "seed": 1234})
	await get_tree().process_frame
	_assert(res["ok"], "Started solo match via NetworkManager")
	_assert(main_inst._current_screen is MatchView, "Auto-transitioned to MatchView on match_started")

	# Submit secret initiative bid for both sides
	NetworkManager.send_match_action({"type": "BID_INITIATIVE", "bid": {"manpower": 1}})
	NetworkManager.engine.execute_action(1, SkirmishAI.choose_initiative_bid(NetworkManager.engine, 1))
	NetworkManager._push_views_to_all()
	await get_tree().process_frame
	_assert(NetworkManager.current_view["phase"] == "action", "Initiative resolved cleanly into Action Phase on MatchView")

	# Verify hex selection & inspector rendering on HQ hex
	var hq_key := str(NetworkManager.current_view["players"][0]["hq_key"])
	main_inst._current_screen._on_hex_clicked(hq_key, MOUSE_BUTTON_LEFT)
	_assert(main_inst._current_screen._inspector.title_label.text.contains(hq_key), "MatchView inspector renders clicked HQ hex")

	# Exercise Advanced Ops Tutorial UI mounting & Enclave spotlight
	var adv_res := NetworkManager.start_tutorial(TutorialController.ADVANCED_SCRIPT_PATH)
	await get_tree().process_frame
	_assert(adv_res["ok"] and main_inst._current_screen is MatchView, "Mounted Advanced Ops Tutorial cleanly on MatchView")

	NetworkManager.disconnect_session()

	print("=== UI SMOKE RESULTS: %d passed, %d failed ===" % [_passed, _failed])
	get_tree().quit(0 if _failed == 0 else 1)
