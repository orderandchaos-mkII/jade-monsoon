extends Node

## Match HUD regression checks at the design resolution. Both the hand and the
## information panel receive the same player projection used in a normal match.


var _failures := 0
var _match: MatchView
var _engine: MatchEngine


func _ready() -> void:
	call_deferred("_run")


func _check(ok: bool, message: String) -> void:
	if not ok:
		_failures += 1
		printerr("[FAIL] ", message)
	else:
		print("[PASS] ", message)


func _settle() -> void:
	for i in 4:
		await get_tree().process_frame


func _run() -> void:
	get_tree().root.size = Vector2i(1280, 720)
	ProfileStore.reset_for_testing()
	NetworkManager.set_process(false)
	await _check_card_touch()
	var result := NetworkManager.start_solo_match(CardDB.starter_decks[0], CardDB.starter_decks[2], {"seed": 123, "solo_ai": NetworkManager.SoloAI.HEURISTIC})
	if not result.ok:
		printerr(result.error)
		get_tree().quit(1)
		return
	_engine = NetworkManager.engine
	_match = MatchView.new()
	add_child(_match)
	await _settle()
	await _check_bid_focus()
	await _check_hints()
	_engine.execute_action(0, {"type": "BID_INITIATIVE", "bid": {}})
	_engine.execute_action(1, {"type": "BID_INITIATIVE", "bid": {}})
	_engine.state.active_player = 0
	await _check_tech()
	await _check_hand()
	await _check_board_input()
	await _check_river_movement()
	await _check_sector_orders()
	await _check_wiretap()
	await _check_return_fire()
	await _check_combat()
	await _check_exit()
	await _check_new_session()
	await _check_auto_pass()
	await _check_mission_progress()
	NetworkManager.disconnect_session()
	print("Match UI failures = ", _failures)
	get_tree().quit(0 if _failures == 0 else 1)


func _check_card_touch() -> void:
	var card := CardWidget.new()
	card.setup(CardDB.get_card("riv_lrrp"), 0, false, "", false)
	add_child(card)
	var actions: Array[String] = []
	card.card_clicked.connect(func(_data, _index): actions.append("select"))
	card.card_inspect_requested.connect(func(_data, _foil): actions.append("inspect"))
	var press := InputEventMouseButton.new()
	press.device = InputEvent.DEVICE_ID_EMULATION
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	var release := press.duplicate() as InputEventMouseButton
	release.pressed = false
	card._gui_input(press)
	_check(actions.is_empty(), "Touch waits for a card gesture before changing the deck")
	card._gui_input(release)
	_check(actions == ["select"], "A short tap selects once")
	actions.clear()
	card._gui_input(press)
	# A frame timer can count time from before the press on a slow first frame.
	var held_until := Time.get_ticks_msec() + CardWidget.TOUCH_HOLD_MS
	while Time.get_ticks_msec() < held_until:
		await get_tree().process_frame
	card._gui_input(release)
	_check(actions == ["inspect"], "Holding a card opens its dossier without selecting it")
	actions.clear()
	card._gui_input(press)
	var motion := InputEventMouseMotion.new()
	motion.global_position = Vector2(0, 60)
	card._gui_input(motion)
	card._gui_input(release)
	_check(actions.is_empty(), "Scrolling across a card cancels selection even after returning to the start")
	card.in_hand_tray = true
	card.play_state = "combat_play_ready"
	press.double_click = true
	card._gui_input(press)
	card._gui_input(release)
	_check(actions.is_empty(), "A second tap cannot play a replacement battle card")
	card.queue_free()


func _army(id: String, owner: int, pos: Vector2i, unit: String, hero: String) -> Dictionary:
	return {
		"id": id, "owner": owner, "x": pos.x, "y": pos.y,
		"units": [_engine._instantiate_entity(CardDB.get_card(unit), owner)],
		"hero": _engine._instantiate_entity(CardDB.get_card(hero), owner),
		"stealthed": false, "moved_this_round": false,
	}


func _key(code: Key) -> void:
	for down in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.pressed = down
		get_viewport().push_input(event, true)
	await _settle()


func _click(control: Control, button := MOUSE_BUTTON_LEFT, drag := Vector2.ZERO, double_click := false) -> void:
	var center := control.get_global_rect().get_center()
	var motion := InputEventMouseMotion.new()
	motion.position = center
	motion.global_position = center
	get_viewport().push_input(motion, true)
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = center if down else center + drag
		event.global_position = event.position
		event.button_index = button
		event.pressed = down
		event.double_click = double_click and down
		get_viewport().push_input(event, true)
		if down and drag != Vector2.ZERO:
			var move := InputEventMouseMotion.new()
			move.button_mask = MOUSE_BUTTON_MASK_RIGHT
			move.position = center + drag
			move.global_position = move.position
			move.relative = drag
			get_viewport().push_input(move, true)
	await _settle()


func _check_bid_focus() -> void:
	var zoom := _match._board.zoom
	await _click(_match._board, MOUSE_BUTTON_WHEEL_UP)
	_check(is_equal_approx(_match._board.zoom, zoom), "Bid overlay blocks wheel input to the map")
	_check(_match._log_toggle_btn.get_focus_mode_with_override() == Control.FOCUS_NONE, "Covered controls cannot receive keyboard focus")
	var bid := _match._bid_modal
	bid.tutorial_target("bid_submit", "").grab_focus()
	await _click(_match._hand_dock._hand_cards[0], MOUSE_BUTTON_RIGHT)
	await _key(KEY_ENTER)
	_check(_match._inspect_modal.visible and not _engine.state.players[0].bid_submitted, "Inspecting a card cannot accidentally lock a bid")
	await _key(KEY_ESCAPE)
	_check(not _match._inspect_modal.visible and _match._bid_modal.visible, "Escape returns to bidding")
	_check(bid.tutorial_target("bid_submit", "").get_focus_mode_with_override() != Control.FOCUS_NONE, "Closing inspection restores bid navigation")


func _check_hints() -> void:
	# No earlier hint has given the label a width. The first long message must
	# wrap in the board area, even if no layout pass has run since the click.
	var panel := _match._toast_panel
	var board := _match._board
	_match._show_toast("The Monsoon Gunship deploys during Operations. Only Events and Tactics can be played during combat.")
	await _settle()
	_check(panel.visible and panel.size.y < 60 and board.get_global_rect().encloses(panel.get_global_rect()),
		"The first multiline hint stays compact and clear of the hand")
	var lines := _match._toast_lbl.get_line_count()
	_match._show_toast("Wait for priority.")
	await _settle()
	_check(lines > 1 and _match._toast_lbl.get_line_count() == 1 and panel.size.y < 35,
		"A short hint shrinks after a wrapped hint")


func _check_board_input() -> void:
	var tray := _match._hand_dock
	await _click(tray._hand_cards[0])
	await _click(tray._hand_cards[1])
	_check(not tray._hand_cards[0].selected and tray._hand_cards[1].selected, "Switching cards moves selection")
	var board := _match._board
	var offset := board.pan_offset
	await _click(board, MOUSE_BUTTON_RIGHT, Vector2(30.0, 4.0))
	_check(not board.pan_offset.is_equal_approx(offset) and tray._hand_cards[1].selected, "Right drag pans without cancelling a card")
	var fitted := board.zoom
	await _click(board, MOUSE_BUTTON_WHEEL_UP)
	_check(board.zoom > fitted, "Wheel zooms the active map")
	for button in _match.find_children("*", "Button", true, false):
		if button.text == "FIT VIEW":
			await _click(button)
			break
	_check(is_equal_approx(board.zoom, fitted) and board.pan_offset.is_equal_approx(offset), "Fit restores the board")
	await _key(KEY_ESCAPE)
	_check(_match._pending_mode == "" and not tray._hand_cards[1].selected and board.deploy_highlights.is_empty(), "Escape clears targeting and hand highlights")


func _check_river_movement() -> void:
	var original := _engine.state
	_engine.state = original.duplicate(true)
	var st := _engine.state
	st.armies.clear()
	st.armies.walk = _army("walk", 0, Vector2i(2, 4), "riv_grunts", "riv_hero_colonel")
	st.armies.walk.hero = {}
	st.armies.walk.committed_to = ""
	var hq := str(st.players[0].hq_key)
	st.map.tiles[hq].facility = _engine._instantiate_entity(CardDB.get_card("riv_hq"), 0)
	for k in ["2,4", "3,4", "4,4"]:
		st.map.tiles[k].terrain = "river" if k == "3,4" else "clearing"
		st.map.tiles[k].enclave = {}
	_engine._refresh_explored(0)
	for mastery in [true, false]:
		if not mastery:
			st.map.tiles[hq].facility.abilities = []
		NetworkManager._push_views_to_all()
		await _settle()
		_match._clear_selection()
		_match._highlight_army_moves("walk")
		_check(_engine.get_valid_move_hexes(0, "walk").has("4,4") == mastery
			and _match._board.move_highlights.has("4,4") == mastery,
			"Movement preview and host agree across a river with River Mastery %s" % mastery)
	_match._clear_selection()
	_engine.state = original
	NetworkManager._push_views_to_all()
	await _settle()


func _check_tech() -> void:
	var me: Dictionary = _engine.state.players[0]
	var saved: Dictionary = me.resources
	me.resources = {"manpower": 4, "alloy": 4, "juice": 4, "resin": 4}
	me.hand = [CardDB.get_card("sol_tech_shield")]
	me.attached_this_round = true
	var tray := _match._hand_dock
	var squad := _army("squad", 0, Vector2i(7, 4), "riv_grunts", "sol_hero_sable")
	var shields := VBoxContainer.new()
	_match._inspector._add_equipment(shields, {"abilities": ["ablative"]})
	_match._inspector._add_equipment(shields, {"abilities": [], "ablative_spent": true})
	_check(shields.get_child_count() == 2 and shields.get_child(0).text.ends_with("READY")
		and shields.get_child(1).text.ends_with("SPENT"), "The sector shows a shield breaking even on troops without equipment")
	shields.free()
	_engine.state.armies.squad = squad
	NetworkManager._push_views_to_all()
	await _settle()
	_check(tray._hand_cards[0].play_state == "ready", "A Scientist permits another Tech attachment")
	var stealth: int = squad.units[0].stealth
	squad.units[0].stealth = 0
	me.hand = [CardDB.get_card("kur_tech_bribe_chip")]
	NetworkManager._push_views_to_all()
	await _settle()
	await _click(tray._hand_cards[0])
	_check(_match._board.deploy_highlights.get("7,4") == "no_spy", "Ledger warns about the recipient’s Stealth even when a hero accompanies it")
	_match._clear_selection()
	squad.units[0].stealth = stealth
	me.hand = [CardDB.get_card("sol_tech_shield")]
	squad.hero = {}
	NetworkManager._push_views_to_all()
	await _settle()
	_check(tray._hand_cards[0].is_combat_dimmed(), "Second Tech dims when the Scientist leaves")
	await _click(tray._hand_cards[0])
	_check(_match._selected_hand_idx == -1 and _match._board.deploy_highlights.is_empty(), "A dimmed Tech cannot start targeting")
	var action := {"type": "ATTACH_TECH", "army_id": "squad", "card_index": 0}
	_check(not _engine.execute_action(0, action).ok and _engine.state.active_player == 0, "A rejected second attachment leaves initiative intact")
	var tile: Dictionary = _engine.state.map.tiles["7,4"]
	var original: Dictionary = tile.facility
	tile.facility = _engine._instantiate_entity(CardDB.get_card("kur_lab"), 0)
	_engine._refresh_explored(0)
	NetworkManager._push_views_to_all()
	await _settle()
	var printed := CardDB.get_card("riv_grunts").duplicate(true)
	var gear: String = me.hand[0].name
	_check(tray._hand_cards[0].play_state == "ready", "An active Lab permits the second attachment")
	await _click(tray._hand_cards[0])
	_check(_match._pending_mode == "tech" and _match._board.deploy_highlights.has("7,4"), "Choosing Tech highlights its recipient")
	_check(tray._tray_status_lbl.text.ends_with("CHOOSE A FRIENDLY ARMY"), "Tech targeting names the required recipient")
	_match._on_hex_clicked("7,4", MOUSE_BUTTON_LEFT)
	await _settle()
	_check(_engine.state.active_player == 1 and me.hand.is_empty() and squad.units[0].attached_tech == [gear],
		"Choosing the unit equips Tech immediately in one order")
	_match._refresh_inspector("7,4")
	await _settle()
	var labels := _match._inspector.find_children("*", "Label", true, false)
	_check(labels.any(func(line): return line.text == "TECH  " + gear), "The sector lists the unit's equipment")
	_match._inspect_combat_entity(_match.view.armies.squad.units[0])
	await _settle()
	var dossier := _match._inspect_modal
	var live: Dictionary = dossier._card_data
	_check(live.defense == printed.defense + 2 and live.hp == printed.hp + 1 and live.abilities == printed.abilities,
		"The field harness grants its stats without making the wearer Heavy")
	_check(dossier.find_children("*", "Label", true, false).any(func(line): return line.text == gear),
		"The dossier identifies the equipped Tech")
	_check(CardDB.get_card("riv_grunts") == printed, "Inspection leaves the printed unit unchanged")
	_check(CardText.equipment({"attached_tech": [gear, gear]}) == gear + " ×2", "Stacked copies share a label")
	dossier.close()
	_engine.execute_action(1, {"type": "PASS"})
	squad.units = []
	squad.hero = _engine._instantiate_entity(CardDB.get_card("sol_hero_sable"), 0)
	me.hand = [CardDB.get_card("sol_tech_shield")]
	_check(_engine.execute_action(0, action).ok and squad.hero.attached_tech == [gear], "A lone hero receives Tech directly")
	NetworkManager._push_views_to_all()
	await _settle()
	_match._refresh_inspector("7,4")
	await _settle()
	labels = _match._inspector.find_children("*", "Label", true, false)
	_check(labels.any(func(line): return line.text == "TECH  " + gear), "The sector shows a lone hero's equipment")
	_engine.execute_action(1, {"type": "PASS"})
	tile.facility = original
	me.resources = saved


func _check_hand() -> void:
	var me: Dictionary = _engine.state.players[0]
	me.hand = []
	for i in 8:
		me.hand.append(CardDB.get_card("riv_grunts").duplicate(true))
	_engine.state.armies["squad"] = _army("squad", 0, Vector2i(7, 4), "rus_carrier", "sol_hero_sable")
	_engine._refresh_explored(0)
	NetworkManager._push_views_to_all()
	await _settle()
	_check(_match._hand_dock.count_label.text == "8/9" and not _match._hand_dock.draw_button.disabled, "Hand bonus enables ninth draw")
	var first := _match._hand_dock._hand_cards[0]
	_match._hand_dock.draw_button.pressed.emit()
	await _settle()
	_check(is_instance_valid(first) and first == _match._hand_dock._hand_cards[0], "Unchanged cards survive hand updates")
	_check(_match._hand_dock.count_label.text == "9/9" and _match._hand_dock.draw_button.disabled, "Draw respects the effective limit")
	_engine.execute_action(1, {"type": "PASS"})
	NetworkManager._push_views_to_all()
	await _settle()
	var tray := _match._hand_dock
	var prev_end := 0.0
	var fits := tray._hand_cards.size() == 9
	for card in tray._hand_cards:
		var bounds := card.get_global_rect()
		fits = fits and bounds.position.x >= prev_end and tray._hand_stage.get_global_rect().encloses(bounds)
		prev_end = bounds.end.x
	_check(fits, "Nine separate card hit areas fit in the tray")
	_match._highlight_deploy_hexes(CardDB.get_card("riv_collector"))
	_check(_match._board.deploy_highlights.has("6,4"), "Carrier supply permits a collector")
	_engine.state.armies.squad.units = [_engine._instantiate_entity(CardDB.get_card("riv_recon_chopper"), 0)]
	_match._clear_selection()
	NetworkManager._push_views_to_all()
	_match._highlight_deploy_hexes(CardDB.get_card("riv_collector"))
	_check(not _match._board.deploy_highlights.has("6,4"), "Chopper does not supply a collector")


func _check_sector_orders() -> void:
	var original := _engine.state
	_engine.state = original.duplicate(true)
	var st := _engine.state
	var me: Dictionary = st.players[0]
	me.resources = {"manpower": 4, "alloy": 4, "juice": 4, "resin": 4}
	st.map.tiles[me.hq_key].facility = _engine._instantiate_entity(CardDB.get_card("kur_hq_penthouse"), 0)
	st.map.tiles["2,4"].facility = _engine._instantiate_entity(CardDB.get_card("kur_market"), 0)
	st.armies.scout = _army("scout", 0, Vector2i(2, 4), "riv_grunts", "kur_hero_rei")
	_engine._refresh_explored(0)
	NetworkManager._push_views_to_all()
	_match._board.selected_key = "2,4"
	_match._on_hex_clicked("2,4", MOUSE_BUTTON_LEFT)
	await _settle()
	var box := _match._inspector._context_actions
	var menu := box.find_children("*", "OptionButton", true, false)[0] as OptionButton
	_check(menu.item_count == 12, "Equal holdings make all twelve market exchanges available")
	for i in menu.item_count:
		var order: Dictionary = menu.get_item_metadata(i)
		if order.from == "resin" and order.to == "manpower":
			menu.select(i)
			break
	menu.get_parent().get_child(1).pressed.emit()
	await _settle()
	_check(me.resources.manpower == 5 and me.resources.resin == 2 and st.active_player == 1, "Trade uses the chosen pair and hands over initiative")
	_engine.execute_action(1, {"type": "PASS"})
	NetworkManager._push_views_to_all()
	await _settle()
	_check(box.find_children("*", "OptionButton", true, false).is_empty(), "Exchange disappears after the once-per-round trade")
	var spy: Button
	for button: Button in box.find_children("*", "Button", true, false):
		if button.tooltip_text.begins_with("SPY TARGET"):
			spy = button
	_check(spy != null and spy.tooltip_text.contains("0JU"), "Shadow Ledger shows the waived Juice cost")
	var tiles: Dictionary = _match.view.map.tiles
	tiles["3,4"].facility = {"owner": 1, "card_type": "hq"}
	tiles["4,4"].facility = {"owner": 1, "card_type": "facility"}
	_match.view.armies.guard = _army("guard", 1, Vector2i(3, 3), "myc_drones", "myc_hero_singer")
	spy.pressed.emit()
	var targets := _match._board.covert_highlights
	_check(targets.size() == 2 and targets.has("3,4") and targets.has("4,4"), "Spy highlights only known enemy facilities and HQs")
	_match._enter_targeted_op("scout", st.armies.scout, "sabotage")
	_check(targets.keys() == ["4,4"], "Sabotage excludes HQs")
	_match._enter_targeted_op("scout", st.armies.scout, "assassinate")
	_check(targets.keys() == ["3,3"], "Assassination requires an enemy hero")
	_match._clear_selection()
	tiles["3,4"].facility = {}
	tiles["3,4"].enclave = {"name": "Market test", "bribe_cost": {"alloy": 2}}
	_match._refresh_inspector("3,4")
	var bribe := _match._inspector.bribe_button
	_check(not bribe.disabled and bribe.tooltip_text.contains("1AL"), "Enclave price includes the Bribe Master discount")
	_engine.state = original
	NetworkManager._push_views_to_all()
	await _settle()


func _check_wiretap() -> void:
	var intel := _match._spy_intel
	var button := _match._hand_dock._intel_button
	_check(not button.visible, "No wiretap without Spy")
	var me: Dictionary = _engine.state.players[0]
	me.spy_intel_rounds = 2
	var rival: Dictionary = _engine.state.players[1]
	rival.resources.juice = 19
	NetworkManager._push_views_to_all()
	var position_before: int = _engine.state.order_id
	_match._pass_button.grab_focus()
	button.pressed.emit()
	await _settle()
	await _key(KEY_SPACE)
	_check(_engine.state.order_id == position_before, "Spy panel blocks keyboard actions behind it")
	_check(button.visible and intel.visible and intel._cards.get_child_count() == rival.hand.size(), "Spy reveals only the projected hand")
	var labels := intel._resources.find_children("*", "Label", true, false)
	_check(labels.any(func(label: Label): return label.text == "19"), "Spy shows revealed resources")
	intel._cards.get_child(0).pressed.emit()
	_check(_match._inspect_modal.visible and _match._inspect_modal._card_data.id == rival.hand[0].id, "Revealed cards can be inspected")
	me.spy_intel_rounds = 0
	NetworkManager._push_views_to_all()
	_check(not _match._inspect_modal.visible and not button.visible and not intel.visible and intel._cards.get_child_count() == 0, "Expiring intel closes its dossier and clears rows")


func _check_return_fire() -> void:
	var st := _engine.state.duplicate(true)
	st.map.tiles["4,4"].facility = {}
	st.armies = {
		"air": _army("air", 0, Vector2i(2, 4), "riv_huey", ""),
		"gun": _army("gun", 1, Vector2i(4, 4), "sol_howitzer", ""),
	}
	var rng := RandomNumberGenerator.new()
	rng.seed = 522
	var battle := CombatResolver.start_combat(st, 0, 1, ["air"], "4,4", {"air": "2,4"}, rng)
	var dice := _match._combat_modal._combat_dice_box
	for stage in ["pre_combat", "post_roll"]:
		if stage == "post_roll":
			st.scripted_rolls = {"combat_def": [[3, 6, 3, 6]]}
			CombatResolver.roll_engagement_volleys(st, battle, rng)
		dice.render(battle, stage, true, false)
		await _settle()
		var labels := dice.find_children("*", "Label", true, false)
		_check(labels.any(func(line): return "ARTILLERY CANNOT TARGET AIR" in line.text and "NO RETURN FIRE" in line.text),
			"The battle explains why aircraft avoid artillery in %s" % stage)
	_check(dice.find_children("*", "Control", true, false).any(func(c): return "Counter deals no damage" in c.tooltip_text),
		"A rolled counter cannot promise damage against aircraft beyond the gun's capabilities")
	battle.def_bonus_damage = 2
	CombatResolver._recalc_tentative_damage(battle)
	dice.render(battle, "post_roll", true, false)
	await _settle()
	_check(dice.find_children("*", "Label", true, false).any(func(line): return "NO RETURN FIRE +2 CARD" in line.text),
		"Strikes are visible separately from a blocked weapon counter")
	var decoy := CardDB.get_card("kur_event_decoy")
	_check(CardText.combat_badge(decoy, "defender", battle) == "−1 HIT"
		and CardText.body(decoy, true).ends_with("CANCEL 1 HIT"), "Single-hit wards agree on the card and in combat")
	_check(CardText.combat_badge(CardDB.get_card("rus_event_thermite"), "defender", battle) == "2 TO BOTH"
		and CardText.combat_hint(CardDB.get_card("rus_event_thermite"), "defender", battle).contains("own force"),
		"Two-sided damage warns the player before spending")
	_check(CardText.combat_hint(CardDB.get_card("sol_tactic_salvo"), "defender", battle).contains("DEF DICE")
		and CardText.combat_hint(CardDB.get_card("sol_tactic_phalanx"), "attacker", battle).contains("ATK DICE"),
		"The dice preview follows the player’s side")
	st.armies.gun = _army("gun", 1, Vector2i(4, 4), "sol_flak_skiff", "")
	battle = CombatResolver.start_combat(st, 0, 1, ["air"], "4,4", {"air": "2,4"}, rng)
	var defenders := _match._combat_modal._combat_def_panel_box
	defenders.render(battle, false, "Opponent", false, {})
	await _settle()
	_check(CombatResolver.counter_fire_limit(battle).is_empty() and defenders.find_children("*", "Label", true, false).any(
		func(line): return "FLAK +1" in line.text), "Anti-air in range shows its return-fire bonus")


func _check_combat() -> void:
	var st := _engine.state
	var origin := Vector2i(2, 4)
	var target := Vector2i(3, 4)
	st.armies = {
		"att": _army("att", 0, origin, "riv_lrrp", "riv_hero_colonel"),
		"def": _army("def", 1, target, "myc_drones", "myc_hero_singer"),
	}
	st.players[0].hand = []
	for id in ["riv_event_chaff", "riv_event_airdrop", "riv_event_reinforce", "riv_tactic_broken_arrow", "riv_spooky"]:
		st.players[0].hand.append(CardDB.get_card(id).duplicate(true))
	st.players[0].hand.front()["is_foil"] = true
	st.players[0].hand.back()["is_foil"] = true
	st.players[1].hand = [CardDB.get_card("myc_tactic_bloom").duplicate(true), CardDB.get_card("myc_event_jam").duplicate(true)]
	for player in st.players:
		player.resources = {"manpower": 5, "alloy": 5, "juice": 5, "resin": 5}
	st.players[0].resources.manpower = 0
	st.combat = CombatResolver.start_combat(st, 0, 1, ["att"], HexMath.key(target), {"att": HexMath.key(origin)}, _engine.rng)
	st.phase = "combat_priority"
	st.combat.awaiting_priority = "attacker"
	NetworkManager._push_views_to_all()
	await _settle()
	var panel := _match._combat_modal
	var tray := _match._hand_dock
	var pass_button := panel._combat_cta_btn
	var drop := tray.find_card("riv_event_airdrop") as CardWidget
	var unit := tray.find_card("riv_spooky") as CardWidget
	_check(tray.playable_combat_cards == 1 and drop.is_combat_ready(), "Only the affordable pre-combat supply drop lights up")
	_check(tray._hand_cards[0].is_combat_dimmed() and tray._hand_cards[2].is_combat_dimmed()
		and tray._hand_cards[3].is_combat_dimmed() and unit.is_combat_dimmed(), "Waiting counters, low resources, wrong timing and units are dimmed")
	_check(unit.is_foil and not unit.is_processing() and unit._frame_holo_mat == null,
		"Dimmed foils keep their finish without animating in the hand")
	var footer := pass_button.get_parent()
	_check(footer.find_children("*", "Button", true, false).size() == 2 and not panel._combat_fate_btn.visible,
		"Battle footer contains only the primary action and Hero Fate")
	await _click(unit)
	_check(st.combat.stack.is_empty() and st.players[0].hand.size() == 5, "A dimmed foil cannot enter the stack")
	_check(_match._toast_panel.visible and _match._board.get_global_rect().encloses(_match._toast_panel.get_global_rect()),
		"The unavailable card hint leaves the hand clear")
	await _click(unit, MOUSE_BUTTON_RIGHT)
	_check(_match._inspect_modal.visible and _match._inspect_modal._card_data.id == "riv_spooky"
		and _match._inspect_modal._is_foil, "A dimmed foil remains inspectable in full foil")
	var stage := _match._inspect_modal.get_card_stage()
	_match._inspect_modal.close()
	await _settle()
	_check(not is_instance_valid(stage) and _match._inspect_modal.get_card_stage() == null, "Closing inspection releases its 3D preview")

	drop.card_clicked.emit(drop.card_data, drop.card_index)
	_check(drop.is_inside_tree() and st.combat.stack.is_empty(), "Card dispatch finishes before any hand rebuild")
	NetworkManager._push_views_to_all()
	await _settle()
	_check(st.combat.stack.is_empty() and st.players[0].hand.size() == 5, "A stale click cannot act on a newer view")
	await _click(drop, MOUSE_BUTTON_LEFT, Vector2.ZERO, true)
	_check(st.combat.stack.is_empty() and st.players[0].hand.size() == 5, "The second click of a double-click cannot play a new card")
	await _click(unit)
	_check(_match._toast_panel.visible, "A repeated click on a dimmed card explains its timing")
	drop.grab_focus()
	await _key(KEY_ENTER)
	_check(st.players[0].hand.size() == 4 and st.combat.stack.size() == 1 and st.combat.stack[0].card.id == "riv_event_airdrop",
		"Keyboard activation plays the focused event from hand")
	_check(not _match._toast_panel.visible, "Responding clears the previous card hint")
	_check(st.combat.awaiting_priority == "defender" and tray.playable_combat_cards == 0
		and tray._hand_cards.all(func(c: CardWidget): return c.is_combat_dimmed()), "All cards dim while the opponent has priority")
	CombatResolver.resolve_top_of_stack(st, st.combat, _engine.rng)
	st.combat.awaiting_priority = "attacker"
	NetworkManager._push_views_to_all()
	await _settle()
	panel._quick_button.button_pressed = true
	panel.advance_summary(10.0)
	_check(panel._details.visible and panel._combat_cta_btn != null and st.phase == "combat_priority", "Quick results wait for player decisions")
	CombatResolver.roll_engagement_volleys(st, st.combat, _engine.rng)
	CombatResolver.apply_priority_action(st, st.combat, "defender", "card", 0, _engine.rng)
	st.combat.awaiting_priority = "attacker"
	NetworkManager._push_views_to_all()
	await _settle()
	panel.advance_summary(10.0)
	var counter := tray.find_card("riv_event_chaff") as CardWidget
	_check(counter.is_combat_ready() and tray.counter_ready and st.phase == "combat_priority", "An enemy spell enables the counter in hand")
	_check(counter.is_processing() and counter._frame_holo_mat != null, "The counter's foil returns when the card becomes playable")
	_check(tray._hand_cards[1].is_combat_dimmed() and tray._hand_cards[2].is_combat_ready(), "Rolling dice swaps pre-combat and damage card availability")
	_check(pass_button == panel._combat_cta_btn and panel.get_global_rect().encloses(footer.get_global_rect()), "The same battle controls stay above the hand")
	await _click(counter)
	_check(st.combat.stack.size() == 2 and st.combat.stack.back().card.id == "riv_event_chaff"
		and tray.find_card("riv_event_chaff") == null, "Clicking the hand counter plays it exactly once")
	while not st.combat.stack.is_empty():
		CombatResolver.resolve_top_of_stack(st, st.combat, _engine.rng)
	st.combat = CombatResolver.finalize_combat(st, st.combat)
	st.phase = "combat_resolved"
	NetworkManager._push_views_to_all()
	await _settle()
	_check(tray._hand_cards.all(func(c: CardWidget): return c.is_combat_dimmed()), "Battle results leave no cards highlighted")
	_check(panel._summary.is_visible_in_tree(), "Finished solo battle offers quick review")
	panel._summary.review_requested.emit()
	panel.advance_summary(10.0)
	panel._combat_log_toggle_btn.pressed.emit()
	await _settle()
	_check(panel._combat_log_panel.is_visible_in_tree() and st.phase == "combat_resolved", "Review stops the countdown and retains the battle log")
	panel._quick_button.button_pressed = false
	panel._quick_button.button_pressed = true
	_match._forfeit_dialog.open()
	_match._process(10.0)
	_check(st.phase == "combat_resolved", "Forfeit question suspends quick results")
	_match._forfeit_dialog.hide()
	_match._process(10.0)
	_check(st.phase != "combat_resolved", "Quick results advance only after review closes")


func _check_exit() -> void:
	for button in _match.find_children("*", "Button", true, false):
		if button.tooltip_text == "Forfeit / Exit Match":
			await _click(button)
			break
	var question := _match._forfeit_dialog
	_check(question.visible and question._cancel.has_focus(), "Forfeit defaults to keep playing")
	await _key(KEY_TAB)
	await _key(KEY_TAB)
	_check(question._cancel.has_focus(), "Tab stays in the forfeit dialog")
	await _key(KEY_ESCAPE)
	_check(not question.visible and _engine.state.phase != "game_over", "Escape cancels the forfeit")
	question.open()
	await _click(question._confirm)
	_check(_match._gameover_modal.title_label.text == "MATCH FORFEITED", "Confirmed exit opens the correct debrief")
	for button in _match.find_children("*", "Button", true, false):
		if button.text == "COMMAND HUB":
			await _click(button)
			break
	_check(NetworkManager.mode == NetworkManager.Mode.NONE and NetworkManager.current_view.is_empty(), "Returning to the hub clears the session")


func _check_new_session() -> void:
	_match.queue_free()
	await _settle()
	var result := NetworkManager.start_solo_match(CardDB.starter_decks[0], CardDB.starter_decks[2], {"seed": 124, "solo_ai": NetworkManager.SoloAI.HEURISTIC})
	if not result.ok:
		_check(false, "Restarting Solo after a concession")
		return
	_match = MatchView.new()
	add_child(_match)
	await _settle()
	_check(_match._bid_modal.visible and not _match._gameover_modal.visible and not _match._combat_modal._quick_button.button_pressed, "New match starts free of the previous result and preferences")
	_match._forfeit_dialog.open()
	NetworkManager.peer_disconnected_notice.emit("Connection lost")
	await _settle()
	_check(not _match._forfeit_dialog.visible and _match._gameover_modal.title_label.text == "LINK SEVERED", "Disconnection closes a pending concession")


func _check_auto_pass() -> void:
	_match.queue_free()
	await _settle()
	NetworkManager.start_solo_match(CardDB.starter_decks[0], CardDB.starter_decks[2], {
		"seed": 126, "solo_ai": NetworkManager.SoloAI.NEURAL, "solo_personality": DistilledNeuralAI.Personality.RANDOM,
	})
	_engine = NetworkManager.engine
	var st := _engine.state
	_match = MatchView.new()
	add_child(_match)
	_match.set_process(false) # Step the cancel window explicitly.
	await _settle()
	var auto := _match._auto_pass
	await _key(KEY_A)
	await _key(KEY_P)
	_check(not auto.visible and not st.players[0].bid_submitted, "Pass shortcuts stay inactive during sealed bids")
	_engine.execute_action(0, {"type": "BID_INITIATIVE", "bid": {}})
	_engine.execute_action(1, {"type": "BID_INITIATIVE", "bid": {}})
	st.active_player = 0
	st.players[1].hand = [CardDB.get_card("riv_event_airdrop"), CardDB.get_card("riv_event_airdrop")]
	st.players[1].resources.alloy = 5
	NetworkManager._push_views_to_all()
	await _settle()
	_check(auto.visible and not auto.all_button.button_pressed and not auto.empty_button.button_pressed, "Auto Pass starts off in Operations")
	_check(auto.get_global_rect().end.x < _match._pass_button.get_global_rect().position.x
		and _match._pass_button.get_global_rect().end.x <= 1280, "Both pass controls fit beside the manual pass at 1280")
	_check(_match._pass_button.text == "[P]  PASS" and _match._pass_hint.text == "You open Attacks if they pass",
		"The first pass explains the conditional initiative transfer")
	await _check_pass_layout()
	await _click(auto.all_button)
	_match._process(0.1)
	_check(auto.all_button.button_pressed and auto.passing() and st.active_player == 0, "All shows its active state before passing")
	await _key(KEY_A)
	_match._process(1.0)
	_check(not auto.passing() and st.order_id == 0, "Pressing the active shortcut cancels a pending pass")
	await _key(KEY_A)
	_match._forfeit_dialog.open()
	await _key(KEY_N)
	_match._process(1.0)
	_check(st.order_id == 0 and auto.all_button.button_pressed, "A dialog blocks automatic passing and mode hotkeys")
	_match._forfeit_dialog.hide()
	_match._process(1.0)
	_match._process(1.0)
	_check(st.active_player == 1 and st.order_id == 1 and auto.all_button.button_pressed, "All passes once and remains on while the opponent acts")
	_engine.execute_action(1, {"type": "DRAW_CARD"})
	NetworkManager._push_views_to_all()
	_match._process(1.0)
	_check(st.order_id == 3 and st.last_passer == 0, "All passes again when the opponent takes another order")
	await _click(auto.empty_button)
	_check(auto.empty_button.button_pressed and not auto.all_button.button_pressed, "Can change modes during the opponent's turn")
	_engine.execute_action(1, {"type": "PLAY_SUPPLY_DROP", "card_index": 0})
	NetworkManager._push_views_to_all()
	_match._process(1.0)
	_check(st.active_player == 0 and st.last_passer == -1 and not auto.passing(), "If no orders keeps control when a legal draw or deployment exists")
	_check(auto.empty_button.text == "[N] IF NO ORDERS" and auto._status.text == "AUTO PASS / THIS PHASE"
		and _match._phase_sub_lbl.text == "ONE ORDER", "Conditional passing cannot be mistaken for an empty turn")
	await _key(KEY_P)
	_check(st.active_player == 1 and st.last_passer == 0 and auto.empty_button.button_pressed, "P passes once without changing the selected mode")
	st.players[0].hand.clear()
	st.players[0].deck.clear()
	_engine.execute_action(1, {"type": "PLAY_SUPPLY_DROP", "card_index": 0})
	NetworkManager._push_views_to_all()
	_check(auto.passing() and _match._phase_sub_lbl.text == "NO ORDERS", "An empty turn shows No orders before passing")
	_match._process(1.0)
	_check(st.active_player == 1 and st.order_phase == "operations", "If no orders passes a turn with no order")
	_engine.execute_action(1, {"type": "PASS"})
	NetworkManager._push_views_to_all()
	_match._process(1.0)
	_check(st.order_phase == "attacks" and st.active_player == 0 and not auto.empty_button.button_pressed, "Changing phase cancels Auto Pass even when the next turn is empty")
	_check(_match._hand_dock._tray_status_lbl.text == "NO ORDERS AVAILABLE  /  [P] PASS",
		"An empty attack turn points to Pass instead of asking for an army or silo")
	await _key(KEY_N)
	_match._process(1.0)
	_check(st.active_player == 1 and auto.empty_button.button_pressed, "N activates conditional passing for Attacks only")
	_engine.execute_action(1, {"type": "PASS"})
	NetworkManager._push_views_to_all()
	_match._process(1.0)
	_check(st.round == 2 and st.phase == "initiative_bid" and not auto.visible and not auto.empty_button.button_pressed, "No setting carries through upkeep or into the new bid")
	_check(_match._pass_hint.text.is_empty(), "Pass advice clears before bidding")


func _check_mission_progress() -> void:
	ProfileStore.reset_for_testing()
	ProfileStore.data.scrip = 0
	var st := _engine.state
	st.phase = "game_over"
	st.win_type = "vp"
	st.winner = 1
	st.win_reason = "Enemy holds the groves."
	st.players[0].vp = 4
	NetworkManager._push_views_to_all()
	await _settle()
	var modal := _match._gameover_modal
	var report := modal._gameover_body.get_parsed_text()
	var rival := str(DistilledNeuralAI.Personality.find_key(NetworkManager._student.personality)).capitalize()
	_check("Your opponent was %s." % rival in report, "Debrief identifies the opponent behind Random")
	_check(modal.visible and modal._gameover_stat_scrip.text == "+19"
		and "Daily · Finish 2 matches   1/2" in report and "Weekly · Finish 10 matches   1/10" in report
		and "Win 4 matches" not in report, "Debrief distinguishes partial progress from payments after a loss")
	_check("Wallet   19 Scrip" in report and "81 more to buy a pack" in report,
		"Debrief shows how far the player is from the next pack")
	NetworkManager._push_views_to_all()
	_check(ProfileStore.data.scrip == 19 and modal._gameover_body.get_parsed_text() == report,
		"A repeated game-over view retains the receipt and pays only once")


func _check_pass_layout() -> void:
	var original := _match.view
	var preview := original.duplicate()
	preview.last_passer = 1
	_match.apply_view(preview)
	await _settle()
	_check(_match._pass_button.text == "[P]  END OPERATIONS" and _match._pass_hint.text == "Opponent opens Attacks",
		"A second pass names the phase and next commander")
	preview.order_phase = "attacks"
	_match.apply_view(preview)
	_check(_match._pass_button.text == "[P]  END ATTACKS" and _match._pass_hint.text.contains("Upkeep"),
		"Attacks with no visible fights points to upkeep")
	# Only project battles visible to this player. Another player's private
	# enclave cannot be inferred from their choice of battle order.
	var choice := {"defender_idx": 1}
	preview.contested_battles = [choice, choice]
	_match._refresh_pass_button()
	_check(_match._pass_hint.text == "Opponent picks first battle", "Multiple shared fights explain battle priority")
	preview.contested_battles = [choice, {"defender_idx": -1}]
	_match._refresh_pass_button()
	_check(not _match._pass_hint.text.contains("Opponent"), "A private battle does not promise the opponent a choice")
	_match.apply_view(original)
	for resolution in [Vector2i(640, 360), Vector2i(844, 390), Vector2i(1280, 720)]:
		get_tree().root.size = resolution
		await _settle()
		var compact: bool = resolution.y < 585
		var auto := _match._auto_pass
		_check(auto.vertical != compact and _match._hand_dock._hand_cards[0].compact_hand == compact,
			"Hand and Auto Pass adapt to %s" % resolution)
		_check(auto.empty_button.size.y >= (44 if compact else 26)
			and auto.get_global_rect().end.x <= _match._pass_button.get_global_rect().position.x
			and _match._hud.size.x <= _match.size.x + 1
			and _match._pass_button.get_global_rect().encloses(_match._pass_hint.get_global_rect()),
			"Pass controls fit the top bar at %s" % resolution)
