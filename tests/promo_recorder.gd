extends Control

## Live 1920x1080 Apple M2 Max Metal Promo Clip Recorder for Jade Monsoon Studio Trailer.
## Captures genuine GPU-rendered 3D Sunpillar Holo Foil sweeps, Booster Pack flip choreography,
## Wardeck Architect, Secret Bidding, Live Hex Warfare + Assault Vectors, and LIFO Combat Stack!

const OUT_ROOT := "/tmp/promo_clips"


func _ready() -> void:
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_size(Vector2i(1920, 1080))
	DisplayServer.window_move_to_foreground()
	DirAccess.make_dir_recursive_absolute(OUT_ROOT)
	call_deferred("_run_all")


func _capture_frames(clip_name: String, count: int, step_fn: Callable = Callable()) -> void:
	var dir_path := OUT_ROOT + "/" + clip_name
	DirAccess.make_dir_recursive_absolute(dir_path)
	for i in range(count):
		if step_fn.is_valid():
			step_fn.call(i, count)
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var img := get_viewport().get_texture().get_image()
		if img.get_width() != 1920 or img.get_height() != 1080:
			img.resize(1920, 1080, Image.INTERPOLATE_LANCZOS)
		img.save_jpg("%s/f_%04d.jpg" % [dir_path, i], 0.94)
	print("CAPTURED_CLIP: %s (%d frames @ 1920x1080)" % [clip_name, count])


func _clear_stage() -> void:
	for ch in get_children():
		ch.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame


func _run_all() -> void:
	CardDB.ensure_loaded()
	ProfileStore.reset_for_testing("user://promo_profile_tmp.json")
	# Ensure plenty of foils & unlocked cards for gorgeous showcase
	for cid in ["sol_dreadnought", "riv_spooky", "myc_goliath", "kur_specter", "rus_colossus", "riv_hero_colonel", "sol_hero_kestrel", "kur_hero_rei", "gold_sol_riv", "gold_sol_kur"]:
		ProfileStore.data["owned_cards"][cid] = 2
		ProfileStore.data["owned_foils"][cid] = 1
	ProfileStore.data["unopened_packs"] = ["supply_drop", "supply_drop"]
	ProfileStore.data["scrip"] = 500
	theme = ThemePalette.build_global_theme()

	await get_tree().process_frame
	await get_tree().process_frame

	# =========================================================================
	# CLIP 1: REAL-TIME 3D SUNPILLAR HOLOGRAPHIC FOIL STUDIO TRIO (90 frames)
	# =========================================================================
	await _record_foil_trio()

	# =========================================================================
	# CLIP 2: LIVE BOOSTER PACK RIP & 5-CARD FOIL WAVE REVEAL (75 frames)
	# =========================================================================
	await _record_pack_open()

	# =========================================================================
	# CLIP 3: LIVE WARDECK COALITION ARCHITECT (30 frames)
	# =========================================================================
	await _record_deck_builder()

	# =========================================================================
	# CLIPS 4-6: LIVE MATCH — BIDDING, HEX WARFARE & LIFO COMBAT STACK!
	# =========================================================================
	await _record_live_match_sequences()

	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://promo_profile_tmp.json"))
	print("PROMO_RECORDING_COMPLETE")
	get_tree().quit(0)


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

	# Rip free Supply Drop right on frame 8, swap to 5 verified-art hero pulls (with 2 live Sunpillar foils!), then wave-flip!
	var curated_pack := [
		{"id": "sol_outpost", "foil": false, "badge": "NEW"},
		{"id": "myc_spore_belcher", "foil": false, "badge": "NEW"},
		{"id": "riv_amtrac_apc", "foil": false, "badge": "NEW"},
		{"id": "kur_hero_mira", "foil": true, "badge": "★ HOLO FOIL!"},
		{"id": "sol_dreadnought", "foil": true, "badge": "✦ PRISMATIC!"},
	]
	await _capture_frames("clip_pack_open", 84, func(i: int, _t: int):
		if i == 8:
			shop._open_pack("supply_drop", true)
			shop._reveal_status.text = "CRATE UNSEALED [MONSOON SUPPLY DROP] — ★ 2 HOLOGRAPHIC SIGNALS DETECTED!"
			for ch in shop._reveal_box.get_children():
				ch.queue_free()
			shop._revealed_widgets.clear()
			for idx in range(curated_pack.size()):
				var entry: Dictionary = curated_pack[idx]
				var card := CardDB.get_card(str(entry["id"])).duplicate(true)
				var is_f := bool(entry["foil"])
				var st := ParallaxCardStage.new()
				st.setup(card, idx, str(entry["badge"]), is_f, false, true, Vector2(150, 225), Vector2(11, 14), 2)
				shop._reveal_box.add_child(st)
				shop._revealed_widgets.append(st)
		elif i == 26:
			shop._flip_all_cards()
		elif i >= 44:
			var u := float(i - 44) / 40.0
			var tx := sin(u * TAU) * 0.78
			var ty := cos(u * TAU) * 0.42
			for w in shop._revealed_widgets:
				if is_instance_valid(w) and not w.face_down:
					w.set_forced_tilt(Vector2(tx, ty), 1.0)
	)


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
	eng.execute_action(0, {"type": "BID_INITIATIVE", "bid": {"manpower": 1, "alloy": 1}})
	eng.execute_action(1, {"type": "BID_INITIATIVE", "bid": {}})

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
	eng.state["map"]["tiles"]["7,4"]["facility"] = fb1
	eng.state["map"]["tiles"]["7,4"]["owner"] = 1
	eng.state["map"]["tiles"]["4,2"]["owner"] = 0
	eng.state["map"]["tiles"]["6,4"]["owner"] = 1

	# Spawn dramatic armies around the central Resin Grove [6,4]
	var a0 := eng._instantiate_entity(CardDB.get_card("sol_dreadnought"), 0)
	var a0b := eng._instantiate_entity(CardDB.get_card("sol_cataphract"), 0)
	var h0 := eng._instantiate_entity(CardDB.get_card("sol_hero_kestrel"), 0)
	var a1 := eng._instantiate_entity(CardDB.get_card("sol_drop_lancers"), 0)
	var a1b := eng._instantiate_entity(CardDB.get_card("kur_hero_rei"), 0)
	var d0 := eng._instantiate_entity(CardDB.get_card("myc_goliath"), 1)
	var d0b := eng._instantiate_entity(CardDB.get_card("myc_stalker"), 1)
	var dh := eng._instantiate_entity(CardDB.get_card("myc_hero_singer"), 1)
	var d1 := eng._instantiate_entity(CardDB.get_card("myc_wasp"), 1)

	eng.state["armies"]["p0_spear"] = {"id": "p0_spear", "owner": 0, "x": 5, "y": 4, "units": [a0, a0b], "hero": h0, "stealthed": false, "moved_this_round": false, "committed_to": ""}
	eng.state["armies"]["p0_flank"] = {"id": "p0_flank", "owner": 0, "x": 5, "y": 5, "units": [a1, a1b], "hero": {}, "stealthed": false, "moved_this_round": false, "committed_to": ""}
	eng.state["armies"]["p1_grove"] = {"id": "p1_grove", "owner": 1, "x": 6, "y": 4, "units": [d0, d0b], "hero": dh, "stealthed": false, "moved_this_round": false, "committed_to": ""}
	eng.state["armies"]["p1_air"] = {"id": "p1_air", "owner": 1, "x": 7, "y": 3, "units": [d1], "hero": {}, "stealthed": false, "moved_this_round": false, "committed_to": ""}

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
	eng.state["turn_order"] = [0, 1]
	eng.state["turn_order_pos"] = 0
	eng.state["players"][0]["ap"] = 10
	mv.apply_view(eng.get_view_for_player(0))
	await get_tree().process_frame

	# CLIP 5: LIVE HEX WARFARE — Converging Pincer Assault staged onto [6,4] Resin Grove!
	await _capture_frames("clip_match_board", 90, func(i: int, _t: int):
		if i == 16:
			eng.execute_action(0, {"type": "MOVE_ARMY", "army_id": "p0_spear", "target_key": "6,4"})
			mv.apply_view(eng.get_view_for_player(0))
		elif i == 42:
			eng.execute_action(0, {"type": "MOVE_ARMY", "army_id": "p0_flank", "target_key": "6,4"})
			mv.apply_view(eng.get_view_for_player(0))
		elif i == 66:
			eng.execute_action(0, {"type": "END_ACTION_PHASE"})
			eng.execute_action(1, {"type": "MOVE_ARMY", "army_id": "p1_air", "target_key": "6,4"})
			mv.apply_view(eng.get_view_for_player(0))
	)

	# CLIP 6: LIVE 2-WINDOW LIFO COMBAT STACK SHOWDOWN!
	eng.execute_action(1, {"type": "END_ACTION_PHASE"})
	mv.apply_view(eng.get_view_for_player(0))
	await get_tree().process_frame

	await _capture_frames("clip_match_stack", 96, func(i: int, _t: int):
		if i == 12:
			# Defender (AI) drops Flash Reinforcement onto Pre-Combat Stack!
			eng.execute_action(1, {"type": "COMBAT_RESPONSE", "choice": "card", "card_index": 0})
			mv.apply_view(eng.get_view_for_player(0))
		elif i == 30:
			# Attacker (Player) HIJACKS it on top of the Stack!
			eng.execute_action(0, {"type": "COMBAT_RESPONSE", "choice": "card", "card_index": 1})
			mv.apply_view(eng.get_view_for_player(0))
		elif i == 48:
			# Defender answers with Counter-ECM (3-card Stack war!!), then resolve pre-combat -> roll engagement dice!
			eng.execute_action(1, {"type": "COMBAT_RESPONSE", "choice": "card", "card_index": 0})
			mv.apply_view(eng.get_view_for_player(0))
		elif i == 64:
			var g := 0
			while eng.state["phase"] == "combat_priority" and str(eng.state["combat"].get("stage", "")) == "pre_combat" and g < 12:
				g += 1
				var sd := str(eng.state["combat"]["awaiting_priority"])
				eng.execute_action(1 if sd == "defender" else 0, {"type": "COMBAT_RESPONSE", "choice": "pass"})
			mv.apply_view(eng.get_view_for_player(0))
		elif i == 78:
			# Post-Roll Damage Stack: Defender casts Hallucinogenic Mist, Attacker answers with Solar Flare Mandate (UNCOUNTERABLE)!
			if eng.state["phase"] == "combat_priority":
				var sd2 := str(eng.state["combat"]["awaiting_priority"])
				var pi2 := 1 if sd2 == "defender" else 0
				if pi2 == 1 and eng.state["players"][1]["hand"].size() > 0:
					eng.execute_action(1, {"type": "COMBAT_RESPONSE", "choice": "card", "card_index": 0})
				else:
					eng.execute_action(pi2, {"type": "COMBAT_RESPONSE", "choice": "fate"})
			mv.apply_view(eng.get_view_for_player(0))
	)
