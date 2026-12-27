extends Node

## Exercise real button and hex mouse input, including the live enemy controller.
## Run with godot --headless --resolution 1280x720 res://tests/TutorialClicks.tscn

const AutoPass = preload("res://src/ui/match/AutoPass.gd")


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
	ProfileStore.reset_for_testing()
	main = load("res://scenes/Main.tscn").instantiate()
	add_child(main)
	await _settle()
	for mission in [TutorialController.DEFAULT_SCRIPT_PATH, TutorialController.ADVANCED_SCRIPT_PATH]:
		get_tree().root.size = Vector2i(1280, 720)
		ProfileStore.reset_for_testing()
		await _play(mission, true, false)
		ProfileStore.reset_for_testing()
		await _play(mission, false, false)
		get_tree().root.size = Vector2i(844, 390)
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
	if not result.ok or not main._current_screen is MatchView:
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
		await _follow_guide(mv, tut, replay)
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


func _follow_guide(mv: MatchView, tut: TutorialController, replay: bool) -> void:
	var practiced: Array[String] = []
	for _i in range(90):
		# Speed up AI pacing only. NetworkManager still chooses and executes every response.
		NetworkManager._ai_timer = 0.0
		await _settle()
		if mv.view.phase == "game_over":
			var expected := [] if tut.script_path == TutorialController.ADVANCED_SCRIPT_PATH else ["all", "if_no_orders"]
			_check(practiced == expected, "Only Bootcamp teaches both Auto Pass modes in order")
			return
		if tut.completed:
			if mv.view.phase == "combat_priority":
				continue
			print("Last directive ended in ", mv.view.phase, " with HQ alive = ", NetworkManager.engine.state.players[1].hq_alive)
			return
		var overlay := mv._tutorial_overlay
		if overlay._action_lbl.text.contains("OPPONENT EXECUTING"):
			if mv._auto_pass.visible:
				_check(false, "Auto Pass hidden while the tutorial opponent acts")
				return
			continue
		var control := overlay._target_ctrl
		var hex_key := mv._board.tutorial_active_hex
		var step := tut.get_current_step()
		var lesson := str(step.allowed.get("auto_pass", ""))
		if lesson != "":
			if not await _practice_pass(mv, tut, lesson, replay):
				return
			practiced.append(lesson)
			continue
		if mv._auto_pass.visible or mv._auto_pass.mode != AutoPass.Mode.OFF:
			_check(false, "No Auto Pass outside its lesson on " + str(step.id))
			return
		if step.id == "r1_deploy_unit" and mv._selected_hand_idx < 0:
			var highlighted := mv._hand_dock._hand_cards.filter(func(card): return card.play_state == "ready")
			_check(highlighted == [control] and mv._pass_button.disabled,
				"Only the guided deployment card is bright, and unrelated passes are disabled")
			_check((overlay._card_panel.scale.x > 1.0) == replay, "The phone briefing uses larger text")
		if step.id == "r2_assault" and mv._selected_army_id == "":
			_key(KEY_A)
			_key(KEY_N)
			_check(mv._auto_pass.mode == AutoPass.Mode.OFF and mv.view.order_options.can_act,
				"Attacks reset Auto Pass and ordinary lessons ignore A and N")
		if step.allowed.type == "PASS":
			var label := "END " + str(mv.view.order_phase).to_upper()
			_check(control == mv._pass_button and mv._pass_button.text.contains(label)
				and overlay._action_lbl.text.contains(label) and step.reject_hint.contains(label), str(step.id) + " names the phase being closed")
			if replay:
				_key(KEY_P)
				continue
		if is_instance_valid(control) and control.is_visible_in_tree():
			if step.id == "c_counter_ecm":
				_check(mv._hand_dock.playable_combat_cards == 1 and control is CardWidget and control.card_data.id == "riv_event_chaff"
					and control.is_combat_ready() and not overlay._card_panel.get_global_rect().intersects(control.get_global_rect()),
					"The counter lesson points to an uncovered, playable ECM Jam in hand")
			await _click(control.get_global_rect().get_center())
		elif hex_key != "":
			var point := mv._board.global_position + mv._board._hex_center(hex_key)
			if overlay._card_panel.get_global_rect().has_point(point):
				_check(false, "Briefing covers tutorial hex on " + str(step.id))
				return
			await _click(point)
	print("No result after 90 attempts at step ", tut.current_step_idx)


func _practice_pass(mv: MatchView, tut: TutorialController, lesson: String, keyboard: bool) -> bool:
	var auto := mv._auto_pass
	var all_orders := lesson == "all"
	var button := auto.all_button if all_orders else auto.empty_button
	var other := auto.empty_button if all_orders else auto.all_button
	var key := KEY_A if all_orders else KEY_N
	var step := tut.current_step_idx
	var order := int(mv.view.order_id)
	var overlay := mv._tutorial_overlay
	var ready := button.is_visible_in_tree() and not button.disabled and other.disabled and button == overlay._target_ctrl
	_check(ready and not overlay._card_panel.get_global_rect().intersects(button.get_global_rect()), lesson + " highlights the usable control")
	if not ready:
		return false
	_check(mv.view.order_options.can_act == all_orders, lesson + " uses the real legal order list")
	_check(mv._hand_dock._hand_cards.all(func(card): return card.is_combat_dimmed()),
		lesson + " dims cards that the guide will not accept")
	if not all_orders and not keyboard:
		var live := mv.view
		var changed := live.duplicate(true)
		changed.order_options.can_act = true
		mv.apply_view(changed)
		_check(not auto.visible and not mv._pass_button.disabled and overlay._target_ctrl == mv._pass_button,
			"A remaining legal order offers a manual pass to avoid blocking the lesson")
		mv.apply_view(live)
		await _settle()
	_key(KEY_P)
	_key(KEY_N if all_orders else KEY_A)
	_check(mv._pass_button.disabled and auto.mode == AutoPass.Mode.OFF and tut.current_step_idx == step, lesson + " blocks shortcuts for other actions")
	await _toggle_pass(button, key, keyboard)
	_check(auto.passing() and overlay._action_lbl.text.contains("CANCEL"), lesson + " queues a cancellable pass")
	await _toggle_pass(button, key, keyboard)
	_check(auto.mode == AutoPass.Mode.OFF and mv.view.order_id == order and tut.current_step_idx == step
		and not overlay._action_lbl.text.contains("CANCEL"), lesson + " cancellation restores the lesson and keeps the turn")
	await _toggle_pass(button, key, keyboard)
	await get_tree().create_timer(AutoPass.DELAY + 0.1).timeout
	var advanced: bool = tut.current_step_idx == step + 1 and mv.view.order_id != order
	_check(advanced and auto.mode == AutoPass.Mode.OFF, lesson + " sends one real pass and resets")
	return advanced


func _toggle_pass(button: Button, key: Key, keyboard: bool) -> void:
	if keyboard:
		_key(key)
	else:
		await _click(button.get_global_rect().get_center())


func _key(code: Key) -> void:
	for down in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.pressed = down
		get_viewport().push_input(event, true)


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
