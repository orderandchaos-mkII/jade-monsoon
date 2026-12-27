extends "res://tests/screen_capture.gd"

## Record at 30 fps with godot --path . --fixed-fps 30 res://tests/PromoRecorder.tscn
## Uses the same card, pack and match controls as normal play with staged pulls and armies.


func _capture_frames(clip_name: String, count: int, step_fn: Callable = Callable()) -> void:
	var dir_path := out_dir + "/" + clip_name
	DirAccess.make_dir_recursive_absolute(dir_path)
	for i in range(count):
		if _failed:
			return
		if step_fn.is_valid():
			step_fn.call(i, count)
		await get_tree().process_frame
		RenderingServer.force_draw(false)
		var img := get_viewport().get_texture().get_image()
		if img.get_width() != 1920 or img.get_height() != 1080:
			img.resize(1920, 1080, Image.INTERPOLATE_LANCZOS)
		if img.save_jpg("%s/f_%04d.jpg" % [dir_path, i], 0.94) != OK:
			printerr("Cannot write frame ", i, " of ", clip_name)
			get_tree().quit(1)
			return
	print("CAPTURED_CLIP: %s (%d frames @ 1920x1080)" % [clip_name, count])


func _clear_stage() -> void:
	for ch in get_children():
		ch.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame


func _run() -> void:
	# Only the frames are recorded. Let the mixer release its looping ambience
	# before fixed-rate drawing starts, including with the dummy audio driver.
	NoirAudio.muted = true
	await NoirAudio.stop_playback()
	get_viewport().gui_disable_input = true
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_size(Vector2i(1920, 1080))
	CardDB.ensure_loaded()
	ProfileStore.reset_for_testing()
	for cid in ["sol_dreadnought", "riv_spooky", "myc_goliath", "riv_hero_colonel", "sol_hero_kestrel", "kur_hero_rei"]:
		ProfileStore.data["owned_cards"][cid] = maxi(ProfileStore.get_owned_count(cid), 2)
		ProfileStore.data["owned_foils"][cid] = 1
	ProfileStore.data["unopened_packs"] = ["supply_drop", "supply_drop"]
	ProfileStore.data["scrip"] = 500
	theme = ThemePalette.build_global_theme()

	await get_tree().process_frame
	await get_tree().process_frame

	await _record_foil_trio()
	await _record_pack_open()
	await _record_deck_builder()
	await _record_live_match_sequences()
	if not _failed:
		await _record_outro()
	await _clear_stage()
	if not _failed:
		print("PROMO_RECORDING_COMPLETE")
	await _finish()


func _record_foil_trio() -> void:
	await _clear_stage()
	var bg := ColorRect.new()
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.color = Color("#050709")
	add_child(bg)

	_add_backdrop(0.16)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var hb := HBoxContainer.new()
	hb.alignment = BoxContainer.ALIGNMENT_CENTER
	hb.add_theme_constant_override("separation", 22)
	center.add_child(hb)

	var trio_ids := ["sol_dreadnought", "riv_spooky", "myc_goliath"]
	var stages: Array[ParallaxCardStage] = []
	for idx in range(trio_ids.size()):
		var card := CardDB.get_card(trio_ids[idx]).duplicate(true)
		var st := ParallaxCardStage.new()
		var csz := Vector2(328, 492) if idx == 1 else Vector2(292, 438)
		st.setup(card, idx, "★ SUNPILLAR HOLO", true, true, false, csz, Vector2(36, 36), 2)
		hb.add_child(st)
		stages.append(st)

	await get_tree().process_frame
	await get_tree().process_frame

	await _capture_frames("clip_foil_trio", 96, func(i: int, total: int):
		var u := float(i) / float(total)
		var ang := u * TAU
		for s_i in range(stages.size()):
			var phase_off := float(s_i) * 1.05
			var tx := sin(ang + phase_off) * 0.88
			var ty := cos(ang * 2.0 + phase_off) * 0.48
			stages[s_i].set_forced_tilt(Vector2(tx, ty), 1.0)
	)


func _add_backdrop(brightness: float) -> void:
	var key_tex := CardDB.get_ui_art("title_keyart")
	if key_tex != null:
		var kbg := TextureRect.new()
		kbg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		kbg.texture = key_tex
		kbg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		kbg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		kbg.modulate = Color(brightness, brightness + 0.04, brightness + 0.07)
		add_child(kbg)

func _record_outro() -> void:
	await _clear_stage()
	_add_backdrop(0.59)
	var rain := ColorRect.new()
	rain.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var material := ShaderMaterial.new()
	material.shader = preload("res://shaders/monsoon_rain.gdshader")
	material.set_shader_parameter("rain_opacity", 0.38)
	rain.material = material
	add_child(rain)
	await _capture_frames("clip_outro", 170)


func _record_pack_open() -> void:
	await _clear_stage()
	var shop := PackShopView.new()
	add_child(shop)
	await get_tree().process_frame
	await get_tree().process_frame

	# Feed a fixed set of pulls through the real pack animation, without a purchase.
	var pulled: Array = []
	for cid in ["sol_outpost", "myc_spore_belcher", "riv_amtrac_apc", "kur_hero_mira", "sol_dreadnought"]:
		pulled.append({
			"card": CardDB.get_card(cid),
			"is_foil": cid in ["kur_hero_mira", "sol_dreadnought"],
			"is_new": true, "salvaged_scrap": 0,
		})
	var pack := {"pack": ProfileStore.get_pack_info("supply_drop"), "pulled": pulled}
	await _capture_frames("clip_pack_open", 144, func(i: int, _t: int):
		if i == 8:
			shop._begin_pack_reveal(pack, 0, false)
		elif i == 50:
			shop._flip_all_cards()
		elif i >= 122:
			var angle := float(i - 122) / 36.0 * TAU
			for stage in shop._revealed_widgets:
				stage.set_forced_tilt(Vector2(sin(angle) * 0.78, cos(angle) * 0.42), 1.0)
	)
	if shop._mode != PackShopView.StageMode.COMPLETE or shop._flipped_count != 5:
		_fail("Pack did not finish. Record with --fixed-fps 30.")


func _record_deck_builder() -> void:
	await _clear_stage()
	var dbv := DeckBuilderView.new()
	add_child(dbv)
	await get_tree().process_frame
	await get_tree().process_frame
	await _capture_frames("clip_deck_builder", 56, func(i: int, _t: int):
		dbv._catalog_scroll.scroll_vertical = roundi(202 * smoothstep(5, 46, i))
	)


func _record_live_match_sequences() -> void:
	await _clear_stage()
	var mv := MatchView.new()
	add_child(mv)
	# Start real match via NetworkManager using Brass & Velvet (Dual) vs Verdant Bloom (Mono)
	var result := NetworkManager.start_solo_match(CardDB.starter_decks[1], CardDB.starter_decks[2], {"map_preset": "standard", "seed": 77742})
	if not result.ok:
		_fail(result.error)
		return
	# Keep real hand and pass inputs active, but stage the enemy's timing.
	NetworkManager.set_process(false)
	await get_tree().process_frame
	await get_tree().process_frame

	# Show both resources being committed to the sealed bid.
	var eng: MatchEngine = NetworkManager.engine
	eng.state["players"][0]["hand"] = [
		CardDB.get_card("sol_outpost").duplicate(true),
		CardDB.get_card("sol_event_drop_pod").duplicate(true),
		CardDB.get_card("sol_tactic_salvo").duplicate(true),
		CardDB.get_card("kur_market").duplicate(true),
		CardDB.get_card("sol_fusiliers").duplicate(true),
		CardDB.get_card("kur_hero_rei").duplicate(true),
	]
	eng.state["players"][0]["hand"][5]["is_foil"] = true
	NetworkManager._push_views_to_all()
	await get_tree().process_frame
	await _capture_frames("clip_match_bid", 78, func(i: int, _t: int):
		if i == 20:
			mv._bid_modal.try_increment("manpower")
		elif i == 42:
			mv._bid_modal.try_increment("alloy")
	)

	# Cut to a round-six position with two armies in reach of the grove.
	_play(eng, 0, {"type": "BID_INITIATIVE", "bid": {"manpower": 1, "alloy": 1}})
	_play(eng, 1, {"type": "BID_INITIATIVE", "bid": {}})

	# Stage realistic mid-game armies, Forward Firebases, Groves & Assaults!
	var p0_res := {"manpower": 8, "alloy": 8, "juice": 7, "resin": 6}
	eng.state["players"][0]["resources"] = p0_res
	eng.state["players"][1]["resources"] = {"manpower": 7, "alloy": 7, "juice": 7, "resin": 6}
	eng.state["players"][0]["vp"] = 9
	eng.state["players"][1]["vp"] = 8
	eng.state["round"] = 6
	eng.state["players"][0]["clock_seconds"] = 1894.0
	eng.state["players"][1]["clock_seconds"] = 1756.0
	for player_log in eng.state["logs_by_player"]:
		player_log.clear()
	eng._log("R6 OPERATIONS — Commander opens the phase.")

	# Place the forward bases on the approach to the grove.
	var fb0 := eng._instantiate_entity(CardDB.get_card("sol_firebase"), 0)
	var out0 := eng._instantiate_entity(CardDB.get_card("sol_outpost"), 0)
	var fb1 := eng._instantiate_entity(CardDB.get_card("myc_firebase"), 1)
	eng.state["map"]["tiles"]["4,3"]["facility"] = fb0
	eng.state["map"]["tiles"]["4,3"]["owner"] = 0
	eng.state["map"]["tiles"]["4,5"]["enclave"] = {}
	eng.state["map"]["tiles"]["5,5"]["enclave"] = {}
	eng.state["map"]["tiles"]["5,5"]["terrain"] = "clearing"
	eng.state["map"]["tiles"]["5,5"]["facility"] = out0
	eng.state["map"]["tiles"]["5,5"]["owner"] = 0
	eng.state["map"]["tiles"]["6,4"]["enclave"] = {}
	eng.state["map"]["tiles"]["6,4"]["facility"] = fb1
	eng.state["map"]["tiles"]["4,2"]["owner"] = 0
	eng.state["map"]["tiles"]["6,4"]["owner"] = 1

	# Stage an army on each flank of the central grove at [6,4].
	var a0 := eng._instantiate_entity(CardDB.get_card("sol_dreadnought"), 0)
	var h0 := eng._instantiate_entity(CardDB.get_card("sol_hero_kestrel"), 0)
	var a1 := eng._instantiate_entity(CardDB.get_card("sol_drop_lancers"), 0)
	var dh := eng._instantiate_entity(CardDB.get_card("myc_hero_singer"), 1)
	var d1 := eng._instantiate_entity(CardDB.get_card("myc_wasp"), 1)

	eng.state["armies"]["p0_spear"] = {"id": "p0_spear", "owner": 0, "x": 5, "y": 4, "units": [a0], "hero": h0, "stealthed": false, "moved_this_round": false, "committed_to": ""}
	eng.state["armies"]["p0_flank"] = {"id": "p0_flank", "owner": 0, "x": 4, "y": 5, "units": [a1], "hero": {}, "stealthed": false, "moved_this_round": false, "committed_to": ""}
	eng.state["armies"]["p1_air"] = {"id": "p1_air", "owner": 1, "x": 7, "y": 4, "units": [d1], "hero": dh, "stealthed": false, "moved_this_round": false, "committed_to": ""}

	# Include a reinforcement and counters on opposite sides of the stack.
	eng.state["players"][0]["hand"] = [
		CardDB.get_card("sol_event_drop_pod").duplicate(true),
		CardDB.get_card("kur_event_blackout").duplicate(true),
		CardDB.get_card("sol_event_lance").duplicate(true),
		CardDB.get_card("sol_tactic_salvo").duplicate(true),
		CardDB.get_card("sol_outpost").duplicate(true),
		CardDB.get_card("sol_dreadnought").duplicate(true),
	]
	eng.state["players"][0]["hand"][5]["is_foil"] = true
	eng.state["players"][1]["hand"] = [
		CardDB.get_card("myc_event_bloom_drop").duplicate(true),
		CardDB.get_card("myc_event_jam").duplicate(true),
		CardDB.get_card("myc_tactic_bloom").duplicate(true),
	]

	eng._refresh_explored(0)
	eng._refresh_explored(1)
	eng.state["active_player"] = 0
	NetworkManager._push_views_to_all()
	await get_tree().process_frame

	# Use the normal board, Auto Pass and hand controls throughout the clip.
	await _capture_frames("clip_match_board", 282, func(i: int, _t: int):
		match i:
			8:
				_click_hex(mv._board, "4,5")
			30:
				_click_hex(mv._board, "5,5")
			50:
				_play(eng, 1, {"type": "MOVE_ARMY", "army_id": "p1_air", "target_key": "6,4"})
				NetworkManager._push_views_to_all()
			64:
				mv._auto_pass.empty_button.pressed.emit()
			85:
				mv._auto_pass.all_button.pressed.emit()
			125:
				_play(eng, 1, {"type": "PASS"})
				NetworkManager._push_views_to_all()
			142:
				if mv.view.order_phase != "attacks" or mv._auto_pass.all_button.button_pressed:
					_fail("Attacks should begin with Auto Pass off.")
				_click_hex(mv._board, "5,4")
			167:
				_click_hex(mv._board, "6,4")
			187, 232:
				_play(eng, 1, {"type": "PASS"})
				NetworkManager._push_views_to_all()
			199:
				_click_hex(mv._board, "5,5")
			216:
				_click_hex(mv._board, "6,4")
	)
	if _failed:
		return
	if mv._inspector.inspected_key != "6,4" or not mv._pass_button.text.contains("END ATTACKS"):
		_fail("Expected the selected grove and the final attack pass.")
		return
	mv._pass_button.pressed.emit()
	await get_tree().process_frame
	if eng.state.phase != "combat_priority":
		_fail("The final pass did not open the grove battle.")
		return

	# The defender reinforces, the attacker hijacks and the defender counters.
	# Let the effects resolve on camera, then show the post-roll hand.
	await _capture_frames("clip_match_stack", 302, func(i: int, _t: int):
		match i:
			18, 115:
				_play(eng, 1, {"type": "COMBAT_RESPONSE", "choice": "card", "card_index": 0})
				NetworkManager._push_views_to_all()
			76:
				_play_from_hand(mv, "kur_event_blackout")
			150, 166, 182, 198:
				# Advance one item at a time (both commanders pass).
				var depth: int = eng.state.combat.stack.size()
				for _pass in 2:
					if eng.state.phase != "combat_priority" or eng.state.combat.stage != "pre_combat" or eng.state.combat.stack.size() != depth:
						break
					var side := 1 if eng.state.combat.awaiting_priority == "defender" else 0
					_play(eng, side, {"type": "COMBAT_RESPONSE", "choice": "pass"})
				NetworkManager._push_views_to_all()
			223:
				if eng.state.phase != "combat_priority" or eng.state.combat.stage == "pre_combat":
					_fail("Expected a post-roll response window.")
					return
				if eng.state.combat.awaiting_priority == "defender":
					_play(eng, 1, {"type": "COMBAT_RESPONSE", "choice": "card", "card_index": 0})
					NetworkManager._push_views_to_all()
			260:
				_play_from_hand(mv, "sol_tactic_salvo")
	)


func _click_hex(board: HexBoardView, key: String) -> void:
	# Route through the board so the sector inspector follows each target.
	var click := InputEventMouseButton.new()
	click.position = board._hex_center(key)
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	board._gui_input(click)
	if board.selected_key != key:
		_fail("Could not select the hex at " + key)


func _play_from_hand(mv: MatchView, card_id: String) -> void:
	var card := mv._hand_dock.find_card(card_id) as CardWidget
	if card == null or not card.is_combat_ready():
		_fail("Missing playable card in the hand: " + card_id)
		return
	card.card_clicked.emit(card.card_data, card.card_index)
