extends Node

## Exercise real button and hex mouse input, including the live enemy controller.
## Run with godot --headless --resolution 1280x720 res://tests/TutorialClicks.tscn


var main: Node
var failures := 0


func _ready() -> void:
	call_deferred("_run")


func _settle() -> void:
	for _i in range(4):
		await get_tree().process_frame


func _check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		printerr("[FAIL] ", label)
	else:
		print("[PASS] ", label)


func _run() -> void:
	get_tree().root.size = Vector2i(1280, 720)
	ProfileStore.reset_for_testing()
	main = load("res://scenes/Main.tscn").instantiate()
	add_child(main)
	await _settle()
	for mission in [TutorialController.DEFAULT_SCRIPT_PATH, TutorialController.ADVANCED_SCRIPT_PATH]:
		ProfileStore.reset_for_testing()
		await _play(mission, true, false)
		ProfileStore.reset_for_testing()
		await _play(mission, false, false)
		await _play(mission, false, true)
	print("Tutorial UI failures = ", failures)
	get_tree().quit(0 if failures == 0 else 1)


func _play(path: String, concede: bool, replay: bool) -> void:
	NetworkManager.solo_ai = NetworkManager.SoloAI.HEURISTIC if replay else NetworkManager.SoloAI.NEURAL
	var advanced := path == TutorialController.ADVANCED_SCRIPT_PATH
	var flag := "tutorial_advanced_completed" if advanced else "tutorial_completed"
	var label := ("Advanced" if advanced else "Bootcamp") + (" exit" if concede else (" replay" if replay else " win"))
	var before_scrip := int(ProfileStore.data.scrip)
	var before_packs: int = ProfileStore.data.unopened_packs.size()
	var result := NetworkManager.start_tutorial(path)
	if not result.ok:
		_check(false, label + " start")
		return
	await _settle()
	var mv: MatchView = main._current_screen
	var tut := NetworkManager.tutorial
	if concede:
		var phase: String = mv.view.phase
		await _click_button(mv, "Forfeit / Exit Match")
		_check(mv._forfeit_dialog.visible and mv.view.phase == phase, label + " awaits confirmation")
		await _click_button(mv, "KEEP PLAYING")
		_check(not mv._forfeit_dialog.visible and mv.view.phase == phase, label + " cancel")
		await _click_button(mv, "Forfeit / Exit Match")
		await _click_button(mv, "FORFEIT MATCH")
		_check(mv.view.phase == "game_over" and mv.view.win_type == "forfeit" and not tut.completed, label)
	else:
		await _follow_guide(mv, tut)
		var expected := "hq" if advanced else "tutorial"
		var won: bool = mv.view.phase == "game_over" and mv.view.winner == 0
		_check(won and tut.completed and mv.view.win_type == expected, label + " outcome")
	var report: String = mv._gameover_modal._gameover_body.get_parsed_text()
	var expected_text := "without rewards" if concede else ("already collected" if replay else "1 bonus pack")
	_check(mv._gameover_modal.visible and report.contains(expected_text), label + " debrief")
	var bonus := 0 if concede or replay else 1
	_check(bool(ProfileStore.data.get(flag, false)) == (not concede), label + " completion flag")
	_check(ProfileStore.data.scrip == before_scrip + 150 * bonus, label + " Scrip")
	_check(ProfileStore.data.unopened_packs.size() == before_packs + bonus, label + " pack")
	NetworkManager.disconnect_session()
	main._show_main_menu()
	await _settle()


func _follow_guide(mv: MatchView, tut: TutorialController) -> void:
	for _i in range(90):
		# Speed up AI pacing only. NetworkManager still chooses and executes every response.
		NetworkManager._ai_timer = 0.0
		await _settle()
		if mv.view.phase == "game_over":
			return
		if tut.completed:
			if mv.view.phase == "combat_priority":
				continue
			print("Last directive ended in ", mv.view.phase, " with HQ alive = ", NetworkManager.engine.state.players[1].hq_alive)
			return
		var overlay := mv._tutorial_overlay
		if overlay._action_lbl.text.contains("OPPONENT EXECUTING"):
			continue
		var control := overlay._target_ctrl
		var hex_key := mv._board.tutorial_active_hex
		if is_instance_valid(control) and control.is_visible_in_tree():
			if tut.get_current_step().get("id") == "c_counter_ecm":
				_check(mv._hand_dock.playable_combat_cards == 1 and control is CardWidget and control.card_data.id == "riv_event_chaff"
					and control.is_combat_ready() and not overlay._card_panel.get_global_rect().intersects(control.get_global_rect()),
					"The counter lesson points to an uncovered, playable ECM Jam in hand")
			await _click(control.get_global_rect().get_center())
		elif hex_key != "":
			await _click(mv._board.global_position + mv._board._hex_center(hex_key))
	print("No result after 90 attempts at step ", tut.current_step_idx)


func _click_button(mv: MatchView, label: String) -> void:
	for button in mv.find_children("*", "Button", true, false):
		if button.is_visible_in_tree() and (button.tooltip_text == label or button.text == label):
			await _click(button.get_global_rect().get_center())
			await _settle()
			return
	_check(false, "Missing button " + label)


func _click(point: Vector2) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = point
	motion.global_position = point
	get_viewport().push_input(motion, true)
	for down in [true, false]:
		var mouse := InputEventMouseButton.new()
		mouse.position = point
		mouse.global_position = point
		mouse.button_index = MOUSE_BUTTON_LEFT
		mouse.pressed = down
		mouse.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
		get_viewport().push_input(mouse, true)
		await get_tree().process_frame
