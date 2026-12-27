extends Node

## godot --headless --path . res://tests/TestLobbyDeck.tscn

const Store = preload("res://src/meta/ProfileStore.gd")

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
	var shared: Dictionary = CardDB.starter_decks[0].duplicate(true)
	shared["cards"].append({"id": "riv_napalm", "count": 1})
	shared["budget"] = 250
	_check(not ProfileStore.validate_player_deck(shared, 200)["valid"], "Fresh profile lacks the added bomber")
	_check(ProfileStore.validate_player_deck(shared, 200, true)["valid"], "All-Access lifts ownership requirements")
	_check(not ProfileStore.validate_player_deck(shared, 150, true)["valid"], "All-Access retains point limits")
	await _test_builder(shared)
	await _test_lobby(shared)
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
	store.data["commander_name"] = "Éclair"
	_check(store.save_profile() and store.recovery_path.is_empty(), "Save partial account without creating a backup")
	var previous := FileAccess.get_file_as_string(path)
	_check(JSON.parse_string(previous)["commander_name"] == "Éclair" and not FileAccess.file_exists(path + ".tmp"),
		"UTF-8 save replaces the live file and consumes the temporary file")
	store.data["scrip"] = 21
	DirAccess.make_dir_absolute(path + ".tmp")
	_check(not store.save_profile() and not store.last_save_error.is_empty() and FileAccess.get_file_as_string(path) == previous,
		"Failed temporary write preserves last good save and reports the failure")
	DirAccess.remove_absolute(path + ".tmp")
	_check(store.save_profile() and store.last_save_error.is_empty(), "Can retry after a transient write failure")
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
	_check(JSON.parse_string(FileAccess.get_file_as_string(path))["schema_version"] == 3 and store.data["scrap"] == 57
		and store.get_foil_count("riv_hq") == 1 and store.get_owned_count("merc_fob") >= 2,
		"Legacy migrations retain balance and persist prior grants")
	store.free()

	store = _open_fixture(path, JSON.stringify({"schema_version": 2, "owned_cards": [], "scrap": 57}))
	var repaired: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	_check(repaired["schema_version"] == 3 and repaired["owned_cards"].is_empty() and repaired["scrap"] == 57,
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
	_check(store.data["contracts"].is_empty() and store.data["stats"]["wins"] == 0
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

	var future := JSON.stringify({"schema_version": 4, "owned_cards": {}})
	store = _open_fixture(path, future)
	_check(not store.save_profile() and not store.last_save_error.is_empty() and FileAccess.get_file_as_string(path) == future,
		"Unknown future profile remains untouched")
	store.free()
	DirAccess.remove_absolute(path)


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
	var cost := int(ProfileStore.CRAFT_COST[CardDB.get_card(cid)["rarity"]])
	for i in range(2):
		var craft := grid.get_child(1).get_child(1) as Button
		_check(craft != null and not craft.disabled, "Craft next regular copy")
		if craft != null:
			craft.pressed.emit()
	_check(ProfileStore.get_owned_count(cid) == 3 and grid.get_child(1).get_child(1) is Label, "Full playset replaces craft control")
	_check(scrap_before - int(ProfileStore.data["scrap"]) == 2 * cost, "Each craft charges exactly once")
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


func _test_rewards() -> void:
	var profile := ProfileStore.data
	var before := int(profile["scrip"])
	var contracts: Array = profile["contracts"].duplicate(true)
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
	_check(profile["contracts"] == contracts and int(profile["scrip"]) == before and int(profile["stats"]["losses"]) == 1, "Quitting counts as a loss without contract credit")
	NetworkManager.disconnect_session()
	var win := ProfileStore.record_match_result({"won": true, "win_type": "forfeit"})
	_check(int(win.get("win_bonus", 0)) > 0 and int(win.get("contract_bonus", 0)) > 0, "Winner of a concession keeps win and contract rewards")
