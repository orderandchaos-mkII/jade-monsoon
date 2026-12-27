extends "res://tests/screen_capture.gd"

## Record at 30 fps with godot --path . --fixed-fps 30 res://tests/PromoRecorder.tscn
## Uses the same card, pack and match controls as normal play with staged pulls and armies.


func _capture_frames(clip_name: String, count: int, step_fn: Callable = Callable()) -> void:
	var dir_path := out_dir + "/" + clip_name
	DirAccess.make_dir_recursive_absolute(dir_path)
	for i in range(count):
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
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_size(Vector2i(1920, 1080))
	CardDB.ensure_loaded()
	ProfileStore.reset_for_testing()
	# Ensure plenty of foils & unlocked cards for gorgeous showcase
	for cid in ["sol_dreadnought", "riv_spooky", "myc_goliath", "kur_specter", "rus_colossus", "riv_hero_colonel", "sol_hero_kestrel", "kur_hero_rei", "gold_sol_riv", "gold_sol_kur"]:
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

	# Atmospheric key-art backdrop softly dimmed behind the 3 monumental Sunpillar foils
	var key_tex := CardDB.get_ui_art("title_keyart")
	if key_tex != null:
		var kbg := TextureRect.new()
		kbg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		kbg.texture = key_tex
		kbg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		kbg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		kbg.modulate = Color(0.16, 0.20, 0.23, 1.0)
		add_child(kbg)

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
	await _capture_frames("clip_pack_open", 162, func(i: int, _t: int):
		if i == 8:
			shop._begin_pack_reveal(pack, 0, false)
		elif i == 50:
			shop._flip_all_cards()
		elif i >= 122:
			var angle := float(i - 122) / 40.0 * TAU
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
	await _capture_frames("clip_deck_builder", 36)


func _record_live_match_sequences() -> void:
	await _clear_stage()
	var mv := MatchView.new()
	add_child(mv)
	# Start real match via NetworkManager using Brass & Velvet (Dual) vs Verdant Bloom (Mono)
	NetworkManager.start_solo_match(CardDB.starter_decks[1], CardDB.starter_decks[2], {"map_preset": "standard", "seed": 77742})
	NetworkManager.mode = NetworkManager.Mode.NONE  # Scripted camera director controls exact beats cleanly!
	await get_tree().process_frame
	await get_tree().process_frame

	# CLIP 4: Secret Initiative Bidding with 100% verified-art opening hand visible underneath!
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
	mv.apply_view(eng.get_view_for_player(0))
	await get_tree().process_frame
	await _capture_frames("clip_match_bid", 36)

	# Resolve Initiative and build a dramatic Round 6 battlefield state with Forward Firebase, Outpost, Converging Assaults & Combat Stack!
	_play(eng, 0, {"type": "BID_INITIATIVE", "bid": {"manpower": 1, "alloy": 1}})
	_play(eng, 1, {"type": "BID_INITIATIVE", "bid": {}})

	# Stage realistic mid-game armies, Forward Firebases, Groves & Assaults!
	var p0_res := {"manpower": 8, "alloy": 8, "juice": 7, "resin": 6}
	eng.state["players"][0]["resources"] = p0_res
	eng.state["players"][1]["resources"] = {"manpower": 7, "alloy": 7, "juice": 7, "resin": 6}
	eng.state["players"][0]["vp"] = 14
	eng.state["players"][1]["vp"] = 12
	eng.state["round"] = 6

	# Place Forward Firebases & Outposts so the hex map looks rich and lived-in
	var fb0 := eng._instantiate_entity(CardDB.get_card("sol_firebase"), 0)
	var out0 := eng._instantiate_entity(CardDB.get_card("sol_outpost"), 0)
	var fb1 := eng._instantiate_entity(CardDB.get_card("myc_firebase"), 1)
	eng.state["map"]["tiles"]["4,3"]["facility"] = fb0
	eng.state["map"]["tiles"]["4,3"]["owner"] = 0
	eng.state["map"]["tiles"]["5,5"]["facility"] = out0
	eng.state["map"]["tiles"]["5,5"]["owner"] = 0
	eng.state["map"]["tiles"]["6,4"]["enclave"] = {}
	eng.state["map"]["tiles"]["6,4"]["facility"] = fb1
	eng.state["map"]["tiles"]["4,2"]["owner"] = 0
	eng.state["map"]["tiles"]["6,4"]["owner"] = 1

	# Spawn dramatic armies around the central Resin Grove [6,4]
	var a0 := eng._instantiate_entity(CardDB.get_card("sol_dreadnought"), 0)
	var h0 := eng._instantiate_entity(CardDB.get_card("sol_hero_kestrel"), 0)
	var a1 := eng._instantiate_entity(CardDB.get_card("sol_drop_lancers"), 0)
	var dh := eng._instantiate_entity(CardDB.get_card("myc_hero_singer"), 1)
	var d1 := eng._instantiate_entity(CardDB.get_card("myc_wasp"), 1)

	eng.state["armies"]["p0_spear"] = {"id": "p0_spear", "owner": 0, "x": 5, "y": 4, "units": [a0], "hero": h0, "stealthed": false, "moved_this_round": false, "committed_to": ""}
	eng.state["armies"]["p0_flank"] = {"id": "p0_flank", "owner": 0, "x": 5, "y": 5, "units": [a1], "hero": {}, "stealthed": false, "moved_this_round": false, "committed_to": ""}
	eng.state["armies"]["p1_air"] = {"id": "p1_air", "owner": 1, "x": 7, "y": 4, "units": [d1], "hero": dh, "stealthed": false, "moved_this_round": false, "committed_to": ""}

	# Put awesome verified-art combat instants in both hands for the live LIFO Combat Stack sequence!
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
	mv.apply_view(eng.get_view_for_player(0))
	await get_tree().process_frame

	# Reinforce in Operations, then alternate two attacks on the grove with passes.
	await _capture_frames("clip_match_board", 90, func(i: int, _t: int):
		if i == 16:
			_play(eng, 0, {"type": "PASS"})
			_play(eng, 1, {"type": "MOVE_ARMY", "army_id": "p1_air", "target_key": "6,4"})
			mv.apply_view(eng.get_view_for_player(0))
		elif i == 42:
			_play(eng, 0, {"type": "PASS"})
			_play(eng, 1, {"type": "PASS"})
			_play(eng, 0, {"type": "STAGE_ATTACK", "army_id": "p0_spear", "target_key": "6,4"})
			mv.apply_view(eng.get_view_for_player(0))
		elif i == 66:
			_play(eng, 1, {"type": "PASS"})
			_play(eng, 0, {"type": "STAGE_ATTACK", "army_id": "p0_flank", "target_key": "6,4"})
			mv.apply_view(eng.get_view_for_player(0))
	)

	# CLIP 6: LIVE 2-WINDOW LIFO COMBAT STACK SHOWDOWN!
	_play(eng, 1, {"type": "PASS"})
	_play(eng, 0, {"type": "PASS"})
	mv.apply_view(eng.get_view_for_player(0))
	await get_tree().process_frame

	await _capture_frames("clip_match_stack", 96, func(i: int, _t: int):
		if i == 12:
			# Defender (AI) drops Flash Reinforcement onto Pre-Combat Stack!
			_play(eng, 1, {"type": "COMBAT_RESPONSE", "choice": "card", "card_index": 0})
			mv.apply_view(eng.get_view_for_player(0))
		elif i == 30:
			# Attacker (Player) HIJACKS it on top of the Stack!
			_play(eng, 0, {"type": "COMBAT_RESPONSE", "choice": "card", "card_index": 1})
			mv.apply_view(eng.get_view_for_player(0))
		elif i == 48:
			# Defender answers with Counter-ECM (3-card Stack war!!), then resolve pre-combat -> roll engagement dice!
			_play(eng, 1, {"type": "COMBAT_RESPONSE", "choice": "card", "card_index": 0})
			mv.apply_view(eng.get_view_for_player(0))
		elif i == 64:
			var g := 0
			while eng.state["phase"] == "combat_priority" and str(eng.state["combat"].get("stage", "")) == "pre_combat" and g < 12:
				g += 1
				var sd := str(eng.state["combat"]["awaiting_priority"])
				_play(eng, 1 if sd == "defender" else 0, {"type": "COMBAT_RESPONSE", "choice": "pass"})
			mv.apply_view(eng.get_view_for_player(0))
		elif i == 78:
			# Post-Roll Damage Stack: Defender casts Hallucinogenic Mist, Attacker answers with Solar Flare Mandate (UNCOUNTERABLE)!
			if eng.state["phase"] == "combat_priority":
				var sd2 := str(eng.state["combat"]["awaiting_priority"])
				var pi2 := 1 if sd2 == "defender" else 0
				if pi2 == 1 and eng.state["players"][1]["hand"].size() > 0:
					_play(eng, 1, {"type": "COMBAT_RESPONSE", "choice": "card", "card_index": 0})
				else:
					_play(eng, pi2, {"type": "COMBAT_RESPONSE", "choice": "fate"})
			mv.apply_view(eng.get_view_for_player(0))
	)
