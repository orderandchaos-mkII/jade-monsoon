extends Node

## godot --headless --path . res://tests/TestLobbyDeck.tscn

const Store = preload("res://src/meta/ProfileStore.gd")
const Personality = DistilledNeuralAI.Personality

var _failures := 0
var _passed := 0


func _check(ok: bool, description: String) -> void:
	if ok:
		_passed += 1
	else:
		_failures += 1
		printerr("[FAIL] ", description)


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	ProfileStore.reset_for_testing()
	_test_persistence()
	await _test_burn_dialog()
	ProfileStore.reset_for_testing()
	await _test_uncollected()
	ProfileStore.reset_for_testing()
	await _test_needed()
	ProfileStore.reset_for_testing()
	var shared: Dictionary = CardDB.starter_decks[0].duplicate(true)
	shared["cards"].append({"id": "riv_napalm", "count": 1})
	shared["budget"] = 250
	_check(not ProfileStore.validate_player_deck(shared, 200)["valid"], "Fresh profile lacks the added bomber")
	_check(ProfileStore.validate_player_deck(shared, 200, true)["valid"], "All-Access lifts ownership requirements")
	_check(not ProfileStore.validate_player_deck(shared, 150, true)["valid"], "All-Access retains point limits")
	await _test_builder(shared)
	await _test_lobby(shared)
	ProfileStore.reset_for_testing()
	await _test_personalities()
	ProfileStore.reset_for_testing()
	_test_rewards()
	await get_tree().process_frame
	print("=== LOBBY & DECK RESULTS: %d passed, %d failed ===" % [_passed, _failures])
	get_tree().quit(1 if _failures else 0)


func _open_fixture(path: String, contents: String) -> Store:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(contents)
	file.close()
	var store := Store.new()
	store.save_path = path
	store.ensure_loaded()
	return store


func _test_persistence() -> void:
	var path := "user://test_profile_%d.json" % Time.get_ticks_usec()
	var store := _open_fixture(path, JSON.stringify({"schema_version": 3, "owned_cards": {"riv_hq": 1}, "scrip": 17, "stats": {"wins": 5}}))
	_check(store.data["stats"]["wins"] == 5 and store.data["stats"]["losses"] == 0 and store.data["decks"].is_empty(),
		"Partial profile gains missing fields without losing progress")
	_check(store.data["scrip"] == 17 and store.data["scrap"] == 0 and store.data["unopened_packs"].is_empty()
		and store.data["owned_foils"].is_empty() and store.data["owned_cards"].size() == 1,
		"Partial profile receives no starter items")
	_check(store.data.schema_version == 4 and store.data.shards == {"common": 0, "uncommon": 0, "rare": 0, "epic": 0},
		"Existing profiles gain four empty shard balances")
	store.data["commander_name"] = "Éclair"
	_check(store.save_profile() and store.recovery_path.is_empty(), "Save partial account without creating a backup")
	var previous := FileAccess.get_file_as_string(path)
	_check(JSON.parse_string(previous)["commander_name"] == "Éclair" and not FileAccess.file_exists(path + ".tmp"),
		"UTF-8 save replaces the live file and consumes the temporary file")
	store.data["scrip"] = 21
	DirAccess.make_dir_absolute(path + ".tmp")
	_check(not store.save_profile() and not store.last_save_error.is_empty() and FileAccess.get_file_as_string(path) == previous,
		"Failed temporary write preserves last good save and reports the failure")
	store.data.owned_cards.riv_grunts = 2
	store.data.shards.common = 2
	store.data.scrap = 100
	store.data.scrip = 100
	var old := store.data.duplicate(true)
	_check(not store.burn_duplicate(store.burn_quote("riv_grunts")).ok and store.data == old
		and not store.craft_card("riv_grunts").ok and store.data == old
		and not store.craft_foil_card("riv_grunts").ok and store.data == old
		and not store.buy_and_open_pack("supply_drop").ok and store.data == old,
		"A failed write rolls back the whole exchange, including currency and inventory")
	DirAccess.remove_absolute(path + ".tmp")
	_check(store.save_profile() and store.last_save_error.is_empty(), "Can retry after a transient write failure")
	_check(store.burn_duplicate(store.burn_quote("riv_grunts")).ok, "Successful burn after save recovery")
	store.free()
	store = Store.new()
	store.save_path = path
	store.ensure_loaded()
	_check(store.get_shard_count("common") == 3 and store.get_owned_count("riv_grunts") == 1
		and store.data.scrap == 105 and store.craft_card("riv_grunts").ok,
		"Burn produces persisted same-rarity shards that can craft a card after reload")
	store.free()
	store = _open_fixture(path, JSON.stringify({"schema_version": 4, "owned_cards": {"riv_grunts": 2},
		"shards": {"common": -1, "uncommon": 0.5, "rare": [], "epic": 4}}))
	_check(not store.recovery_path.is_empty() and store.get_shard_count("epic") == 4
		and store.get_shard_count("common") == 0 and store.get_shard_count("uncommon") == 0 and store.get_shard_count("rare") == 0,
		"Repair invalid shard balances separately and retain healthy balances")
	DirAccess.remove_absolute(store.recovery_path)
	store.free()

	var missing: Dictionary = CardDB.starter_decks[0].duplicate(true)
	var blank: Dictionary = CardDB.starter_decks[1].duplicate(true)
	missing.erase("primary_faction")
	blank["primary_faction"] = ""
	_check(not WardeckValidator.validate(blank, CardDB).valid and not WardeckValidator.validate(missing, CardDB).valid,
		"Live submissions require an explicit primary faction")
	store = _open_fixture(path, JSON.stringify({"schema_version": 3, "decks": [missing, blank]}))
	_check(store.data.decks.size() == 2 and store.data.decks.all(func(deck):
		return deck.primary_faction == deck.factions[0] and WardeckValidator.validate(deck, CardDB).valid
	), "Legacy decks recover missing and empty primary factions before validation")
	if not store.recovery_path.is_empty():
		DirAccess.remove_absolute(store.recovery_path)
	store.free()

	store = _open_fixture(path, JSON.stringify({"schema_version": 2, "owned_cards": {"riv_hq": 1}, "scrap": 57}))
	_check(JSON.parse_string(FileAccess.get_file_as_string(path))["schema_version"] == Store.PROFILE_VERSION and store.data["scrap"] == 57
		and store.get_foil_count("riv_hq") == 1 and store.get_owned_count("merc_fob") >= 2,
		"Legacy migrations retain balance and persist prior grants")
	store.free()

	store = _open_fixture(path, JSON.stringify({"schema_version": 2, "owned_cards": [], "scrap": 57}))
	var repaired: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	_check(repaired["schema_version"] == Store.PROFILE_VERSION and repaired["owned_cards"].is_empty() and repaired["scrap"] == 57,
		"Corrupt legacy inventory cannot trigger starter grants on reload")
	DirAccess.remove_absolute(store.recovery_path)
	store.free()

	var truncated := '{"owned_cards":'
	DirAccess.make_dir_absolute(path + ".corrupt")
	store = _open_fixture(path, truncated)
	DirAccess.remove_absolute(path + ".corrupt")
	_check(not store.save_profile() and not store.last_save_error.is_empty() and FileAccess.get_file_as_string(path) == truncated,
		"Unrecoverable backup failure blocks further writes to the damaged file")
	store.free()
	store = _open_fixture(path, truncated)
	var backup := store.recovery_path
	_check(FileAccess.get_file_as_string(backup) == truncated and store.save_profile(), "Truncated save preserved before starting a fresh profile")
	store.free()
	var damaged := JSON.stringify({
		"schema_version": 3, "owned_cards": {"riv_hq": 1, "bad": []}, "owned_foils": [],
		"scrip": 51, "decks": [null, CardDB.starter_decks[0]], "contracts": [{}],
		"unopened_packs": ["supply_drop", 4], "stats": {"wins": -2},
	})
	store = _open_fixture(path, damaged)
	_check(store.recovery_path != backup and FileAccess.get_file_as_string(backup) == truncated
		and FileAccess.get_file_as_string(store.recovery_path) == damaged,
		"Recovery preserves each damaged file separately")
	_check(store.data["decks"].size() == 1 and store.data["scrip"] == 51
		and store.get_owned_count("riv_hq") == 1 and store.data["unopened_packs"].size() == 1,
		"Repair retains healthy decks, inventory and currency")
	_check(not store.data.has("contracts") and store.data.missions.daily.size() == 1 and store.data["stats"]["wins"] == 0
		and store.get_foil_count("riv_hq") == 0 and store.get_owned_count("bad") == 0,
		"Invalid nested entries do not reach menus or rewards")
	DirAccess.remove_absolute(backup)
	DirAccess.remove_absolute(store.recovery_path)
	store.free()

	store = _open_fixture(path, "")
	_check(FileAccess.file_exists(store.recovery_path) and FileAccess.get_file_as_string(store.recovery_path).is_empty()
		and store.save_profile(), "Empty save recovers without losing the original file")
	DirAccess.remove_absolute(store.recovery_path)
	store.free()

	var board_clock := [Time.get_unix_time_from_datetime_string("2026-12-28T12:00:00")]
	store = Store.new()
	store.clock = func(): return board_clock[0]
	store.reset_for_testing(path)
	store.record_match_result({"won": true})
	var saved_scrip := int(store.data.scrip)
	store.free()
	store = Store.new()
	store.clock = func(): return board_clock[0]
	store.save_path = path
	store.ensure_loaded()
	_check(store.data.missions.daily.play == 1 and store.data.missions.weekly.win == 1
		and int(store.data.scrip) == saved_scrip, "Reload restores daily and weekly counters alongside Scrip")
	var paid := store.record_match_result({"won": false})
	store.free()
	board_clock[0] += 2 * 86400
	store = Store.new()
	store.clock = func(): return board_clock[0]
	store.save_path = path
	store.ensure_loaded()
	_check(store.data.missions.daily.size() == 2 and store.data.missions.weekly.play == 2
		and int(store.data.scrip) == saved_scrip + paid.total_scrip
		and store.recovery_path.is_empty(), "Offline refresh retains weekly progress and never repays a completed daily")
	store.free()

	var invalid_board := {"day": 1234, "daily": {"play": -1}, "weekly": {"play": 10, "win": 2}}
	store = _open_fixture(path, JSON.stringify({"schema_version": 4, "owned_cards": {"riv_hq": 1},
		"missions": invalid_board, "scrip": 131, "shards": {"rare": 7}}))
	_check(not store.recovery_path.is_empty() and store.data.missions.daily == {"play": 0}
		and store.get_shard_count("rare") == 7 and int(store.data.scrip) == 131,
		"Repair a malformed board without losing currency or awarding any missions")
	DirAccess.remove_absolute(store.recovery_path)
	store.free()

	var future := JSON.stringify({"schema_version": Store.PROFILE_VERSION + 1, "owned_cards": {}})
	store = _open_fixture(path, future)
	_check(not store.save_profile() and not store.last_save_error.is_empty() and FileAccess.get_file_as_string(path) == future,
		"Unknown future profile remains untouched")
	store.free()
	DirAccess.remove_absolute(path)


func _test_uncollected() -> void:
	var builder := DeckBuilderView.new()
	ProfileStore.data.shards.rare = 4
	builder.theme = ThemePalette.build_global_theme()
	add_child(builder)
	await get_tree().process_frame
	var original := builder._current_deck.duplicate(true)
	var totals := ProfileStore.get_collection_progress()
	_check(totals.owned == 70 and totals.total == 350 and totals.by_rarity.rare.total == 107,
		"Distinct collection progress includes free HQs and counts duplicates once")
	builder._unowned_chk.button_pressed = false
	builder._archive.pressed.emit()
	_check(builder._rarity_totals.rare.text.contains("+2 READY") and not builder._rarity_totals.common.text.contains("READY"),
		"Find Missing shows how many first copies each shard balance can buy")
	var ids := builder._catalog_ids
	var picker := builder._stock_grade
	_check(ids.size() == 280 and picker.visible and not builder._unowned_chk.visible
		and ids.all(func(id): return ProfileStore.get_owned_count(id) == 0),
		"Find Missing shows first copies across every faction regardless of the deck filter")
	var rare := int(totals.by_rarity.rare.total - totals.by_rarity.rare.owned)
	_check(ids.slice(0, rare).all(func(id): return CardDB.get_card(id).rarity == "rare")
		and CardDB.get_card(ids[rare]).rarity != "rare", "Craftable cards appear first")
	var grade_index := ThemePalette.RARITY_COLORS.keys().find("rare") + 1
	picker.select(grade_index)
	picker.item_selected.emit(grade_index)
	await get_tree().process_frame
	_check(builder._catalog_ids.size() == rare, "Filter uncollected cards by rarity")
	builder._catalog_scroll.scroll_vertical = 664
	await get_tree().process_frame
	var index := 15
	var target := builder._catalog_ids[index]
	var cell := builder._catalog_grid.get_child(index)
	var modal := builder._inspect_modal
	cell.get_child(1).pressed.emit()
	_check(modal.visible and modal._card_data.id == target and not modal._craft_btn.disabled
		and ProfileStore.get_shard_count("rare") == 4, "Preview a missing card before spending shards")
	modal._craft_btn.pressed.emit()
	_check(modal._craft_btn.disabled, "Find Missing stops at the first copy even with more shards available")
	modal._craft_btn.pressed.emit()
	modal.close()
	await get_tree().process_frame
	_check(not builder._catalog_ids.has(target) and builder._catalog_ids.size() == rare - 1
		and ProfileStore.get_shard_count("rare") == 2 and builder._archive_title.text.contains("71/350")
		and builder._rarity_totals.rare.text.contains("+1 READY")
		and builder._catalog_scroll.scroll_vertical > 0, "First craft removes one card and preserves the scroll position")
	for id in builder._catalog_ids:
		ProfileStore.data.owned_cards[id] = 1
	builder.refresh()
	_check(builder._empty_catalog.visible and builder._catalog_ids.is_empty()
		and not builder._rarity_totals.rare.text.contains("READY"), "A complete rarity has an empty state despite unspent shards")
	builder._archive.pressed.emit()
	_check(builder._current_deck == original and builder._filter_type == "all"
		and not builder._unowned_chk.button_pressed and builder._unowned_chk.visible,
		"Inspecting and crafting did not change the deck or the normal ownership filter")
	for grade in ProfileStore.data.shards:
		ProfileStore.data.shards[grade] = 123456
	builder.refresh()
	await get_tree().process_frame
	await get_tree().process_frame
	_check(builder._shards.tooltip_text.contains("Rare  123456")
		and builder._shards._amounts.rare.text == "R 9999+"
		and builder.get_global_rect().encloses(builder._save_btn.get_global_rect()),
		"Large shard balances keep the save button visible and show exact values on hover")
	builder.queue_free()
	await get_tree().process_frame


func _test_burn_dialog() -> void:
	var builder := DeckBuilderView.new()
	builder.theme = ThemePalette.build_global_theme()
	add_child(builder)
	await get_tree().process_frame
	var modal := builder._inspect_modal
	builder._spares.pressed.emit()
	var picker := builder._stock_grade
	_check(picker.visible and builder._catalog_ids.has("myc_drones")
		and builder._catalog_ids.all(func(cid): return ProfileStore.get_owned_count(cid) > 1),
		"Spares finds duplicates across factions and excludes single copies")
	for i in range(1, picker.item_count):
		picker.select(i)
		picker.item_selected.emit(i)
		var grade := picker.get_item_text(i).to_lower()
		var expected := CardDB.card_list.filter(func(c): return c.rarity == grade and ProfileStore.get_owned_count(c.id) > 1)
		_check(builder._catalog_ids.size() == expected.size() and builder._empty_catalog.visible == expected.is_empty()
			and builder._catalog_ids.all(func(cid): return CardDB.get_card(cid).rarity == grade),
			"Filter duplicates by %s including the empty state" % grade)
	picker.select(0)
	picker.item_selected.emit(0)
	await get_tree().process_frame
	var original_deck := builder._current_deck.duplicate(true)
	var first_spare := builder._catalog_ids[0]
	var cell := builder._catalog_grid.get_child(0)
	cell.get_child(1).pressed.emit()
	_check(modal._burn_dialog.visible and modal._burn_quote.id == first_spare and modal._burn_quote.affected == 0
		and builder._current_deck == original_deck, "Spare button previews an unused copy without changing the deck")
	modal._burn_dialog._cancel.pressed.emit()
	modal.close()
	builder._spares.pressed.emit()
	var grunts := CardDB.get_card("riv_grunts")
	modal.show_card(grunts, false, false)
	_check(not modal._stock_actions.is_visible_in_tree() and not modal._foil_btn.is_visible_in_tree(),
		"Match inspection has no collection controls")
	modal.close()
	modal.show_card(grunts, false, true, 3)
	var dialog := modal._burn_dialog
	var original := ProfileStore.data.duplicate(true)
	modal._burn_btn.pressed.emit()
	_check(dialog.visible and dialog._cancel.has_focus() and dialog.warning.text.contains("1 Common shard")
		and dialog.warning.text.contains("5 Scrap") and dialog.warning.text.contains("saved deck")
		and dialog.warning.text.contains("open deck") and ProfileStore.data == original,
		"Burn preview explains the return and deck impact and starts on Keep")
	dialog._cancel.pressed.emit()
	_check(not dialog.visible and ProfileStore.data == original, "Cancel a burn without changing inventory")
	modal._burn_btn.pressed.emit()
	var escape := InputEventKey.new()
	escape.keycode = KEY_ESCAPE
	escape.pressed = true
	Input.parse_input_event(escape)
	await get_tree().process_frame
	escape.pressed = false
	Input.parse_input_event(escape)
	_check(not dialog.visible and modal.visible and ProfileStore.data == original, "Escape cancels just the burn")
	modal._burn_btn.pressed.emit()
	dialog._confirm.pressed.emit()
	dialog._confirm.pressed.emit()
	_check(ProfileStore.get_owned_count("riv_grunts") == 2 and ProfileStore.get_shard_count("common") == 1
		and modal._craft_btn.disabled and builder._filter_btns.needed.visible and ProfileStore.data.decks == original.decks,
		"One confirmation burns only once and leaves a short deck editable")
	builder._spares.pressed.emit()
	await get_tree().process_frame
	await get_tree().process_frame
	_check(builder._save_btn.get_global_rect().end.x <= get_viewport().get_visible_rect().end.x
		and builder._stock_grade.visible and builder._filter_btns.needed.visible, "Spares and Needed fit together")
	modal.show_card(CardDB.get_card("myc_drones"), false)
	modal._burn_btn.pressed.emit()
	dialog._confirm.pressed.emit()
	_check(modal._burn_btn.disabled and ProfileStore.get_shard_count("common") == 2
		and not builder._catalog_ids.has("myc_drones"), "Last copies are protected and leave the Spares list")
	modal.show_card(grunts, false, true, 3)
	_check(not modal._craft_btn.disabled and modal._stock_label.text.contains("COMMON SHARDS"), "Inspect a craftable copy")
	modal._craft_btn.pressed.emit()
	_check(ProfileStore.get_owned_count("riv_grunts") == 3 and ProfileStore.get_shard_count("common") == 0
		and not builder._filter_btns.needed.visible and modal._craft_btn.disabled,
		"Crafting in the dossier restores deck legality and updates balances")
	modal.close()
	builder.queue_free()
	await get_tree().process_frame


func _test_needed() -> void:
	var builder := DeckBuilderView.new()
	ProfileStore.data.shards.common = 8
	builder.theme = ThemePalette.build_global_theme()
	add_child(builder)
	await get_tree().process_frame
	builder._add_card_to_deck("merc_event_convoy")
	builder._add_card_to_deck("merc_event_convoy")
	builder._add_card_to_deck("riv_event_airdrop")
	var draft := builder._current_deck.duplicate(true)
	builder._filter_btns.needed.pressed.emit()
	var modal := builder._inspect_modal
	var cell := builder._catalog_grid.get_child(builder._catalog_ids.find("merc_event_convoy"))
	var card := cell.get_child(0) as CardWidget
	card.card_clicked.emit(card.card_data, -1)
	_check(card.badge_text == "NEED 2" and modal.visible and modal._stock_label.text.contains("COPIES  0/2")
		and builder._current_deck == draft, "Needed opens a preview without adding another copy to the deck")
	modal.close()
	cell.get_child(1).pressed.emit()
	_check(modal.visible and ProfileStore.get_shard_count("common") == 8, "Needed footer opens the same preview before spending")
	modal._craft_btn.pressed.emit()
	_check(not modal._craft_btn.disabled and modal._stock_label.text.contains("COPIES  1/2")
		and builder._missing.merc_event_convoy == 1, "The remaining count updates after each craft")
	modal._craft_btn.pressed.emit()
	modal._craft_btn.pressed.emit()
	_check(modal._craft_btn.disabled and ProfileStore.get_shard_count("common") == 4 and builder._current_deck == draft
		and builder._catalog_ids == ["riv_event_airdrop"], "Crafting stops at the requested count as the next card moves into place")
	modal.close()
	cell = builder._catalog_grid.get_child(0)
	cell.get_child(1).pressed.emit()
	modal._craft_btn.pressed.emit()
	_check(modal._craft_btn.disabled and builder._filter_type == "all" and ProfileStore.get_shard_count("common") == 2,
		"Final missing copy restores the catalog behind the inspector")
	modal.show_card(CardDB.get_card("merc_event_convoy"), false)
	_check(not modal._craft_btn.disabled, "The regular catalog can still craft extra copies")
	builder.queue_free()
	await get_tree().process_frame


func _test_builder(shared: Dictionary) -> void:
	var builder := DeckBuilderView.new()
	builder.theme = ThemePalette.build_global_theme()
	add_child(builder)
	await get_tree().process_frame
	await get_tree().process_frame
	var grid := builder._catalog_grid
	var total := grid.get_child_count()
	var first := grid.get_child(0)
	var kept := first.get_child(0)
	_check(builder._save_btn.text == "SAVE DECK", "Initial save button labeled")
	_check(total > builder._rendered_cells.size() and grid.get_child(-1).get_child_count() == 0, "Only visible catalog rows load art")
	_check(first.size == builder.CELL_SIZE, "Empty and rendered cells use the same grid spacing")
	_check(builder._catalog_scroll.get_global_rect().end.x <= get_viewport().get_visible_rect().end.x, "Catalog fits viewport")

	# Craft from one copy to a complete three-copy playset through the live UI.
	var index := builder._catalog_ids.find("riv_napalm")
	var cid := builder._catalog_ids[1]
	var owned := ProfileStore.get_owned_count(cid)
	_check(owned == 1 and index > 0, "Starter includes a single copy of the second visible card")
	var scrap_before := int(ProfileStore.data["scrap"])
	var grade: String = CardDB.get_card(cid).rarity
	_check(grid.get_child(1).get_child(1).disabled, "Scrap alone cannot enable crafting")
	ProfileStore.data.shards[grade] = 2 * ProfileStore.SHARDS_PER_CARD
	builder.refresh()
	for i in range(2):
		var craft := grid.get_child(1).get_child(1) as Button
		_check(craft != null and not craft.disabled, "Craft next regular copy")
		if craft != null:
			craft.pressed.emit()
	_check(ProfileStore.get_owned_count(cid) == 3 and grid.get_child(1).get_child(1) is Label, "Full playset replaces craft control")
	_check(scrap_before == int(ProfileStore.data.scrap) and ProfileStore.get_shard_count(grade) == 0, "Each craft charges matching shards only")
	_check(first.get_child(0) == kept, "Crafting retains unrelated visible cards")
	var roster_first := builder._deck_cards_box.get_child(0)
	builder._add_card_to_deck("riv_napalm")
	_check(builder._save_btn.text == "SAVE DRAFT" and builder._errors_lbl.text.contains("owned"), "Unowned list labeled draft")
	builder._remove_card_from_deck("riv_napalm")
	_check(first.get_child(0) == kept and builder._deck_cards_box.get_child(0) == roster_first, "Adding and removing updates only affected rows")

	builder._catalog_scroll.scroll_vertical = 100000
	await get_tree().process_frame
	_check(first.get_child_count() == 0 and grid.get_child(-1).get_child_count() == 2, "Scrolling releases offscreen cards and loads the last row")
	builder._filter_btns["tactic"].pressed.emit()
	_check(builder._catalog_scroll.scroll_vertical == 0 and grid.get_child_count() < total, "Filter resets scroll and removes stale slots")
	builder._filter_btns["drops"].pressed.emit()
	var supplies := builder._catalog_ids.duplicate()
	supplies.sort()
	_check(supplies == ["merc_event_convoy", "riv_event_airdrop", "riv_event_river_resupply"],
		"Drops lists the two native deliveries and the neutral convoy")
	var drops: Label = builder._comp_lbls.drops
	var other_cards: String = builder._comp_lbls.combat.text
	_check(drops.text == "02", "Supply total counts both copies in the starting deck")
	_check(builder._drops_cell.tooltip_text.begins_with("34.5%"), "Opening odds exclude the starter's three forward bases")
	_check(builder._supply_tip(30, 6, 0).begins_with("77.3%") and builder._supply_tip(6, 1, 1).begins_with("100.0%"),
		"Supply odds use six draws without replacement and fall back to the full deck for a short opening pool")
	_check(builder._supply_tip(30, 0, 0).begins_with("0.0%") and "%" not in builder._supply_tip(0, 0, 0),
		"Supply odds handle missing drops and incomplete decks")
	builder._add_card_to_deck("merc_event_convoy")
	_check(builder._drops_cell.tooltip_text.begins_with("46.4%"), "Adding a neutral convoy updates opening odds")
	_check(drops.text == "03" and builder._comp_lbls.combat.text == other_cards,
		"Supply copies are counted separately from tactics and other events")
	builder._remove_card_from_deck("merc_event_convoy")
	builder._filter_btns["event"].pressed.emit()
	_check(drops.text == "02" and builder._catalog_ids.has("riv_event_airdrop") and builder._catalog_ids.has("riv_event_smoke_out"),
		"Removing a supply updates the roster and Event still lists all event types")
	_check(not builder._filter_btns.needed.visible, "Complete decks hide the Needed filter")
	var impossible: Dictionary = builder._current_deck.duplicate(true)
	impossible.cards.append({"id": "myc_spine_hydra", "count": 1})
	impossible.cards.append({"id": "merc_event_convoy", "count": 2})
	impossible.cards.append({"id": "merc_event_convoy", "count": 2})
	var blocked := ProfileStore.validate_player_deck(impossible, 200)
	_check(not blocked.valid and blocked.stats.missing.is_empty(),
		"Out-of-faction and excess copies cannot be solved by crafting")
	builder._unowned_chk.button_pressed = false
	builder._add_card_to_deck("riv_event_airdrop")
	builder._add_card_to_deck("merc_event_convoy")
	builder._add_card_to_deck("merc_event_convoy")
	var before_filter: Dictionary = ProfileStore.data.shards.duplicate()
	builder._filter_btns.needed.pressed.emit()
	_check(builder._filter_btns.needed.visible and builder._catalog_ids.size() == 2
		and builder._catalog_ids.has("riv_event_airdrop") and builder._catalog_ids.has("merc_event_convoy"),
		"Needed shows partially owned and absent cards, even with unowned cards hidden")
	_check(builder._errors_lbl.text.contains("3 unowned · 6C shards") and ProfileStore.data.shards == before_filter,
		"Craft estimate counts only missing copies and spends nothing")
	builder._remove_card_from_deck("merc_event_convoy")
	_check(builder._errors_lbl.text.contains("2 unowned · 4C shards"), "Removing a duplicate lowers the estimate")
	builder._budget_opt.select(2)
	builder._budget_opt.item_selected.emit(2)
	builder._add_card_to_deck("riv_napalm")
	_check(builder._errors_lbl.text.contains("3 unowned · 4C 2R shards") and builder._filter_btns.needed.tooltip_text.contains("Rare shards"),
		"Estimate separates common and rare recipes")
	builder._remove_card_from_deck("riv_napalm")
	builder._budget_opt.select(1)
	builder._budget_opt.item_selected.emit(1)
	builder._remove_card_from_deck("merc_event_convoy")
	_check(builder._catalog_ids == ["riv_event_airdrop"], "Removing the last missing copy refreshes the Needed list")
	ProfileStore.data.shards.common = ProfileStore.SHARDS_PER_CARD
	ProfileStore.craft_card("riv_event_airdrop")
	_check(not builder._filter_btns.needed.visible and builder._filter_type == "all"
		and not builder._unowned_chk.button_pressed and builder._save_btn.text == "SAVE DECK",
		"Completing a deck restores the player's ownership preference")
	builder._remove_card_from_deck("riv_event_airdrop")
	builder._unowned_chk.button_pressed = true
	var roster: Array = builder._current_deck.cards.duplicate(true)
	builder._filter_btns["hq"].pressed.emit()
	_check(builder._catalog_ids.size() == 3 and builder._catalog_ids.all(func(id):
		return CardDB.get_card(id).faction == builder._current_deck.primary_faction
	), "HQ filter lists only the three primary faction HQs")
	var next_hq := builder._catalog_ids[1]
	var hq_card = grid.get_child(1).get_child(0)
	hq_card.card_clicked.emit(hq_card.card_data, -1)
	_check(builder._current_deck.hq_id == next_hq and builder._hq_opt.selected == 1 and builder._current_deck.cards == roster,
		"Catalog HQ selection updates the HQ slot without changing the roster")
	builder._hq_opt.select(0)
	builder._hq_opt.item_selected.emit(0)
	builder._budget_opt.select(0)
	builder._budget_opt.item_selected.emit(0)
	_check(builder._status_lbl.text.ends_with("/150P") and builder._save_btn.text == "SAVE DRAFT", "Selected budget controls deck legality")

	var original := ProfileStore.get_active_deck()
	var before: int = ProfileStore.data["decks"].size()
	var compact := {"f": ["riverine"], "p": "riverine", "h": "riv_hq", "c": [{"id": "riv_napalm", "count": 1}]}
	var legacy := compact.duplicate(true)
	legacy.erase("p")
	var decoded := WardeckValidator.decode_deck_code("JM1:" + Marshalls.utf8_to_base64(JSON.stringify(legacy)))
	_check(decoded.get("primary_faction") == "riverine", "Legacy share codes restore the first coalition member")
	for bad in [{"f": []}, {"f": [null]}, {"p": ""}, {"p": null}, {"c": ["bad"]}, {"c": [{"id": "x", "count": -2}]}, {"c": [{"id": "x", "count": 1.5}]}, {"b": 900}]:
		var payload := compact.duplicate(true)
		payload.merge(bad, true)
		_check(WardeckValidator.decode_deck_code("JM1:" + Marshalls.utf8_to_base64(JSON.stringify(payload))).is_empty(), "Reject malformed JM1 fields")
	for code in ["garbage", "JM1:////?", "JM1:" + Marshalls.utf8_to_base64(JSON.stringify(compact))]:
		builder._code_edit.text = code
		builder._import_deck_code()
		_check(ProfileStore.data["decks"].size() == before and ProfileStore.get_active_deck() == original, "Rejected import preserves saved decks")
	builder._code_edit.text = WardeckValidator.encode_deck_code(shared)
	builder._import_deck_code()
	var imported := ProfileStore.get_active_deck()
	_check(ProfileStore.data["decks"].size() == before + 1 and int(imported["budget"]) == 250, "JM1 budget survives sharing and saving")
	_check(builder._save_btn.text == "SAVE DRAFT" and builder._budget_opt.selected == 2, "Legal but unowned import is editable as a draft")
	builder._current_deck = {"factions": [], "cards": []}
	builder.refresh()
	_check(builder._primary_opt.item_count > 0 and ProfileStore.get_active_deck() == imported, "Legacy damaged deck opens safely without overwriting saved data")
	builder.queue_free()
	await get_tree().process_frame


func _test_lobby(shared: Dictionary) -> void:
	var ui := LobbyView.new()
	ui.theme = ThemePalette.build_global_theme()
	add_child(ui)
	await get_tree().process_frame
	_check(ui._budget_opt.is_item_disabled(0) and ui._budget_opt.selected == 2, "Solo blocks 150 and restores saved budget")
	_check(ui._solo_go.disabled and ui._solo_status.text.contains("owned"), "Solo shows an inline ownership error")
	var result := NetworkManager.start_solo_match(shared, CardDB.starter_decks[1], {"validate_decks": false, "all_access": true})
	_check(not result["ok"] and NetworkManager.engine == null, "Solo checks ownership independently of UI")
	result = NetworkManager.start_solo_match(CardDB.starter_decks[0], CardDB.starter_decks[1], {"deck_budget": 150})
	_check(not result["ok"] and str(result["error"]).contains("P2P"), "Solo explains the unsupported 150-point budget")
	ui._player_deck_opt.select(0)
	ui._player_deck_opt.item_selected.emit(0)
	_check(not ui._solo_go.disabled and ui._solo_status.text.contains("Opponent"), "Solo displays both valid point totals")

	var roster := {"hq_id": "riv_hq", "cards": [
		{"id": "riv_grunts", "count": 1}, {"id": "riv_huey", "count": 1}, {"id": "riv_grunts", "count": 1},
	]}
	_check(ProfileStore.get_owned_count("riv_grunts") == 3 and ProfileStore.get_owned_count("riv_huey") == 2
		and NetworkManager._ready_copy_counts(roster, false) == {"riv_hq": 1, "riv_grunts": 2, "riv_huey": 1},
		"Guest confirms combined roster counts without revealing spare copies or unrelated cards")
	_check(NetworkManager._ready_copy_counts(roster, true).is_empty(), "All-Access never sends collection counts")
	ui._ready_pending = true
	ui._on_net_status("Disconnected from Host.")
	_check(not ui._ready_pending and not ui._player_deck_opt.disabled and ui._ready_btn.disabled,
		"Leaving a pending table restores deck selection without enabling READY")
	NetworkManager.mode = NetworkManager.Mode.CLIENT
	NetworkManager._rpc_sync_lobby({"players": {}})
	_check(NetworkManager.mode == NetworkManager.Mode.NONE and ui._status_lbl.text.contains("VERSION MISMATCH"),
		"Direct IP rejects a legacy host before showing a table with incompatible rules")

	# Directly inject JSON-shaped LAN advertisements. No socket is opened here.
	var room := {"ip": "127.0.0.1", "port": 4555.0, "players": 1.0}
	ui._on_lan_room(room)
	ui._on_lan_room(room)
	room["port"] = 4556
	ui._on_lan_room(room)
	_check(ui._discovered_rooms.size() == 2 and not ui._lan_empty_lbl.visible, "Tables on the same IP are keyed by port")
	ui._expire_rooms(Time.get_ticks_msec() + 10000)
	_check(ui._discovered_rooms.is_empty() and ui._lan_empty_lbl.visible, "Expired tables clear the list")
	_check(not NetworkManager.valid_game_port(4551) and not NetworkManager.valid_game_port(65536), "Discovery and overflow ports rejected")
	ui.queue_free()
	await get_tree().process_frame


func _test_personalities() -> void:
	var ui := LobbyView.new()
	ui.theme = ThemePalette.build_global_theme()
	add_child(ui)
	for frame in 3:
		await get_tree().process_frame
	var buttons := ui._personality_buttons
	_check(ui._personality_box.is_visible_in_tree() and buttons.size() == 4 and buttons[Personality.STRATEGIST].button_pressed,
		"Solo offers three neural opponents and Random, starting on Strategist")
	var initial_deck := ui._ai_deck_opt.selected
	for style in [Personality.WARDEN, Personality.BLITZ, Personality.RANDOM]:
		buttons[style].pressed.emit()
		await get_tree().process_frame
		_check(buttons[style].button_pressed and ui._personality_hint.text == buttons[style].tooltip_text
			and ui._ai_deck_opt.selected == initial_deck, "Selecting a style explains it and keeps the opponent deck")
		_check(ui._solo_host.get_global_rect().encloses(ui._solo_go.get_global_rect()), "Launch fits below the AI options")
		ui._on_launch_solo()
		var pilot := NetworkManager._student.personality
		var view := NetworkManager.current_view
		_check(view.players[1].name.begins_with(buttons[style].text + " AI") and not view.has("revealed_personality"),
			"Match names show only the public selection")
		_check(pilot == style if style != Personality.RANDOM else pilot in [Personality.STRATEGIST, Personality.WARDEN, Personality.BLITZ],
			"Launch configures the chosen pilot")
		NetworkManager._step_solo_ai(2.0)
		_check(NetworkManager._student.personality == pilot and not NetworkManager.current_view.has("revealed_personality"),
			"An AI turn cannot reroll or disclose a random style")
		NetworkManager.send_match_action({"type": "FORFEIT"})
		var revealed := str(NetworkManager.current_view.get("revealed_personality", ""))
		_check(revealed == (Personality.find_key(pilot) if style == Personality.RANDOM else ""),
			"The debrief reveals the hidden opponent exactly when Random was chosen")
		NetworkManager.disconnect_session()
	ui.refresh()
	_check(buttons[Personality.RANDOM].button_pressed, "The lobby remembers Random, not the rolled pilot")
	var engines := ui._ai_engine_opt
	for id in [NetworkManager.SoloAI.LOCAL_SERVER, NetworkManager.SoloAI.HEURISTIC, NetworkManager.SoloAI.NEURAL]:
		var item := engines.get_item_index(id)
		if item < 0:
			continue
		engines.select(item)
		engines.item_selected.emit(item)
		_check(ui._personality_box.visible == (id == NetworkManager.SoloAI.NEURAL), "Style choices apply only to Neural AI")
		if id == NetworkManager.SoloAI.HEURISTIC:
			ui._on_launch_solo()
			_check(NetworkManager.current_view.players[1].name.begins_with("HEURISTIC AI"),
				"A remembered personality cannot replace the heuristic")
			NetworkManager.disconnect_session()
	var seen := {}
	var ai := DistilledNeuralAI.new()
	for game_seed in 32:
		ai.configure_personality(Personality.RANDOM, game_seed)
		var style := ai.personality
		seen[style] = true
		ai.configure_personality(Personality.RANDOM, game_seed)
		_check(ai.personality == style, "Replaying a seed reproduces its hidden opponent")
	_check(seen.size() == 3 and not seen.has(Personality.RANDOM), "Random draws from all three opponents")
	NetworkManager.solo_personality = Personality.STRATEGIST
	ui.queue_free()
	await get_tree().process_frame


func _test_rewards() -> void:
	var profile := ProfileStore.data
	var before := int(profile["scrip"])
	var missions: Dictionary = profile.missions.duplicate(true)
	var result := NetworkManager.start_solo_match(CardDB.starter_decks[0], CardDB.starter_decks[2], {"solo_ai": NetworkManager.SoloAI.HEURISTIC})
	_check(result["ok"], "AI may use a deck outside the player collection")
	# A visible battle has a review button. An AI vs enclave fight has none.
	var engine := NetworkManager.engine
	engine.state["phase"] = "combat_resolved"
	NetworkManager.current_view["combat"] = {"target_key": "5,4"}
	NetworkManager._step_solo_ai(2.0)
	_check(engine.state["phase"] == "combat_resolved", "Human combat review waits for acknowledgement")
	NetworkManager.current_view["combat"] = {}
	NetworkManager._step_solo_ai(2.0)
	_check(engine.state["phase"] == "initiative_bid" and engine.state["round"] == 2, "Unseen AI combat auto-advances after resolution")
	NetworkManager.send_match_action({"type": "FORFEIT"})
	_check(NetworkManager.claim_match_rewards_once().is_empty(), "Quitting grants no participation rewards")
	_check(profile.missions == missions and int(profile["scrip"]) == before and int(profile["stats"]["losses"]) == 1, "Quitting counts as a loss without mission credit")
	NetworkManager.disconnect_session()
	var win := ProfileStore.record_match_result({"won": true, "win_type": "forfeit"})
	_check(int(win.get("win_bonus", 0)) > 0 and profile.missions.weekly.win == 1, "Winner of a concession keeps win and weekly progress")
