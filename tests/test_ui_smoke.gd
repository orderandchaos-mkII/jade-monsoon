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
	_assert(hub._mission_rows.get_child_count() == 5 and hub._daily_time.text.begins_with("NEXT IN"),
		"Hub shows a fresh daily, both weeklies and the next reset")
	var real_clock: Callable = ProfileStore.clock
	var later := int(real_clock.call()) + 4 * 86400
	ProfileStore.clock = func(): return later
	hub._tick_missions()
	await get_tree().process_frame
	_assert(hub._mission_rows.get_child_count() == 7 and hub._daily_time.text == "BANK FULL"
		and hub._mission_panel.get_global_rect().encloses(hub._mission_rows.get_global_rect()),
		"Open hub refreshes a full bank of missions without clipping the panel")
	ProfileStore.clock = real_clock
	ProfileStore.reset_for_testing()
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
	var shop: PackShopView = main_inst._current_screen
	for pack in ProfileStore.PACK_CATALOG:
		shop._pack_btns[pack.id].pressed.emit()
		var regular := ProfileStore.pack_odds(pack.faction, false)
		var final := ProfileStore.pack_odds(pack.faction, true)
		var new_pct := ProfileStore.first_copy_chance(pack) * 100.0
		var chance_text := ">99.99%" if new_pct >= 99.995 and new_pct < 100 else "%.2f%%" % new_pct
		_assert(shop._first_copy.visible and shop._first_copy.text.contains(chance_text),
			"First-copy probability uses the selected %s" % pack.name)
		var matches := shop._guarantee.text.contains("GUARANTEED RARE+" if pack.faction == "" else "GUARANTEED UNCOMMON+")
		for grade in regular:
			var row: Array = shop._slot_rows[grade]
			matches = matches and row[0].text == "%d%%" % regular[grade]
			matches = matches and row[1].text == ("%d%%" % final[grade] if final[grade] else "—")
		_assert(matches, "Shop shows the correct odds and guarantee for %s" % pack.name)
		_assert(shop._action_btn.text.contains("FREE" if pack.faction == "" else "%d SCRIP" % pack.price)
			and shop._open_free_btn.text.contains("FREE SUPPLY DROP"),
			"Opening price and available gift are explicit for %s" % pack.name)
	_assert(PackShopView._shard_summary({"epic": 1}) == "+1 EPIC SHARD"
		and PackShopView._shard_summary({"rare": 2}) == "+2 RARE SHARDS"
		and PackShopView._shard_summary({"epic": 1, "common": 2}) == "+2C +1E SHARDS",
		"Pack summary names single-rarity burns and orders mixed payouts like the wallet")
	_assert(not shop._find_missing.visible, "No shortcut with an empty shard wallet")
	ProfileStore.data.shards.rare = 4
	shop.refresh()
	_assert(shop._find_missing.visible and shop._find_missing.text.contains("2 READY"),
		"Shop offers a route to two new cards without suggesting an extra pack")
	var initial_cards := int(ProfileStore.get_collection_progress().owned)
	shop._open_free_btn.pressed.emit()
	_assert(ProfileStore.data["unopened_packs"].size() == 2, "PackShopView opened Welcome Pack cleanly")

	_assert(not shop._first_copy.visible and not shop._find_missing.visible, "Odds and craft totals stay hidden until the last reveal")
	shop._find_missing.pressed.emit()
	_assert(main_inst._current_screen == shop, "The shortcut cannot interrupt a reveal")
	_assert(shop._guarantee.text.contains("GUARANTEED RARE+"), "A free mixed pack restores the mixed guarantee")
	shop._open_pack("supply_drop", true)
	shop._open_pack("faction_solari", false)
	_assert(shop._buy_open_btn.disabled and shop._open_free_btn.disabled and ProfileStore.data.unopened_packs.size() == 2 and ProfileStore.data.scrip == 250, "An unfinished reveal blocks repeat purchases")
	shop._flip_all_cards()
	_assert(shop._find_missing.visible, "The last reveal restores crafting access")
	_assert(shop._first_copy.visible and shop._first_copy.text.contains("%.2f%%" % (
		100.0 * ProfileStore.first_copy_chance(ProfileStore.get_pack_info("supply_drop")))),
		"Next pack odds use the updated collection")
	var added := int(ProfileStore.get_collection_progress().owned) - initial_cards
	_assert(shop._reveal_status.text.contains("%d NEW" % added), "Pack summary agrees with the change in unique cards")
	_assert(shop._flipped_count == 5 and not shop._open_free_btn.disabled and not shop._buy_open_btn.disabled, "Revealing all cards restores purchases")

	# With a full collection every pull burns a copy of the rolled rarity.
	var account := ProfileStore.data.duplicate(true)
	for card in CardDB.card_list:
		ProfileStore.data.owned_cards[card.id] = 1 if card.unique else 3
	var wallet: Dictionary = ProfileStore.data.shards.duplicate()
	shop._open_pack("supply_drop", true)
	var revealed := true
	for grade in wallet:
		revealed = revealed and shop._shards._amounts[grade].text.ends_with(" %d" % wallet[grade])
	_assert(revealed, "The shard counters do not spoil face-down cards")
	shop._flip_all_cards()
	for item in shop._pulled_items:
		wallet[item.card.rarity] += 1
		revealed = revealed and item.shards == 1
	for grade in wallet:
		revealed = revealed and shop._shards._amounts[grade].text.ends_with(" %d" % wallet[grade])
	_assert(shop._reveal_status.text.contains("0 NEW") and not shop._find_missing.visible,
		"A full collection has no new names to pull or craft, even on a foil")
	_assert(revealed and wallet == ProfileStore.data.shards and shop._reveal_status.text.contains("SHARDS"),
		"The reveal credits every excess copy to its own rarity")
	ProfileStore.data = account
	shop.refresh()

	# Exercise Holographic Foil CardInspectModal on an Epic with bespoke art
	var epic_card := CardDB.get_card("sol_dreadnought")
	main_inst._current_screen._inspect_modal.show_card(epic_card, true, true)
	await get_tree().process_frame
	_assert(main_inst._current_screen._inspect_modal.visible, "CardInspectModal displays Foil Epic showcase cleanly")
	var modal: CardInspectModal = main_inst._current_screen._inspect_modal
	var chance := ProfileStore.card_pack_chance(epic_card.id, ProfileStore.get_pack_info("supply_drop"))
	_assert(modal.find_children("*", "Label", true, false).any(func(line):
		return line.text.contains("Mixed %.2f%%" % (chance * 100.0)) and line.text.contains("House Solari Dossier")),
		"Card dossier shows the pack odds for this specific card, including both finishes")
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
	await get_tree().process_frame
	for cid in ["rus_event_weld", "myc_event_necrobloom", "rus_event_reassemble", "sol_hq"]:
		modal.show_card(CardDB.get_card(cid), false)
		await get_tree().process_frame
		await get_tree().process_frame
		var panel := modal._watermark_ctrl.get_global_rect()
		var hint: Label = modal._dossier_host.get_child(-1)
		var forge := modal._foil_btn.get_global_rect()
		_assert(panel.encloses(forge) and panel.encloses(hint.get_global_rect()) \
			and not forge.intersects(hint.get_global_rect()), "Source and actions fit the card dossier for %s" % cid)
		if cid == "sol_hq":
			_assert(hint.text.contains("Included") and not hint.text.contains("%"), "HQs are granted outside packs")
		modal.close()
		await get_tree().process_frame
	var before_review := ProfileStore.data.duplicate(true)
	shop._find_missing.pressed.emit()
	await get_tree().process_frame
	_assert(main_inst._current_screen is DeckBuilderView and main_inst._current_screen._filter_type == "uncollected"
		and main_inst._current_screen._catalog_ids.size() == 350 - int(ProfileStore.get_collection_progress().owned)
		and ProfileStore.data == before_review, "Find Missing opens the whole collection without spending or editing")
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
	_assert(NetworkManager.current_view.order_phase == "operations", "Initiative opened Operations on MatchView")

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
