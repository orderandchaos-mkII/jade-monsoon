extends VBoxContainer

const Chrome = preload("res://src/ui/match/MatchChrome.gd")

signal inspect_requested(entity: Dictionary)


func render(combat: Dictionary, is_attacker: bool, commander_name: String, is_you: bool, hp_after_map: Dictionary) -> void:
	var side := "att" if is_attacker else "def"
	var front: Array = combat[side + "_front"]
	var back: Array = combat[side + "_back"]
	var hero: Dictionary = combat[side + "_hero"]
	var lost_entities: Array = combat.get(side + "_lost_entities", [])
	var roll: Dictionary = combat[side + "_roll"]
	var fate := int(combat[side + "_fate"])
	var dmg_taking := int(combat["tentative_def_damage" if is_attacker else "tentative_att_damage"])
	var stage := str(combat.get("stage", "pre_combat"))
	var stats: Dictionary = combat.get(side + "_stats", {})
	var can_fire := is_attacker or not bool(combat.get("def_outranged", false))
	Chrome.clear(self)

	var side_col := ThemePalette.SIGNAL_VOLT if is_you else ThemePalette.SIGNAL_RED

	# Header Row: Side Slab + Commander Name + Click-to-Inspect cue
	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 6)
	hdr.alignment = BoxContainer.ALIGNMENT_CENTER
	add_child(hdr)

	var side_p := PanelContainer.new()
	var spsb := StyleBoxFlat.new()
	spsb.bg_color = side_col
	spsb.content_margin_left = 5
	spsb.content_margin_right = 5
	spsb.content_margin_top = 1
	spsb.content_margin_bottom = 1
	side_p.add_theme_stylebox_override("panel", spsb)
	hdr.add_child(side_p)

	var side_l := Label.new()
	side_l.text = "%s · %s" % ["ATT" if is_attacker else "DEF", "YOU" if is_you else "FOE"]
	ThemePalette.style_mono_label(side_l, 10, ThemePalette.BG_CARBON, true)
	side_p.add_child(side_l)

	var nm_l := Label.new()
	nm_l.text = commander_name.to_upper()
	nm_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nm_l.clip_text = true
	nm_l.tooltip_text = commander_name
	nm_l.mouse_filter = Control.MOUSE_FILTER_PASS
	nm_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	ThemePalette.style_header_label(nm_l, 13, ThemePalette.BONE_WHITE)
	hdr.add_child(nm_l)


	# Combat Force Pool / Result Strip
	var stat_bar := PanelContainer.new()
	stat_bar.add_theme_stylebox_override("panel", ThemePalette.make_panel_style(ThemePalette.BG_VOID, ThemePalette.LINE_FAINT, 1, 0, 5))
	add_child(stat_bar)

	var sb_hb := HBoxContainer.new()
	sb_hb.add_theme_constant_override("separation", 6)
	sb_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	stat_bar.add_child(sb_hb)

	var pool_l := Label.new()
	pool_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if stage == "pre_combat":
		var est := int(stats.get("atk_dice", 0)) if is_attacker else int(stats.get("def_dice", 0))
		var cap_tag := " (MAX 12)" if bool(stats.get("atk_capped" if is_attacker else "def_capped", false)) else ""
		pool_l.text = "ROLLS %02d %s DICE%s" % [est, "ATK" if is_attacker else "DEF", cap_tag]
		ThemePalette.style_title_label(pool_l, 18, side_col)
	else:
		if is_attacker:
			var cr := int(roll.get("crits", 0))
			var sh := int(roll.get("std_hits", 0)) + int(roll.get("surge_hits", 0))
			var parts_a: Array[String] = []
			if cr > 0:
				parts_a.append("%d ✦ CRIT" % cr)
			if sh > 0 or parts_a.is_empty():
				parts_a.append("%d ✕ HIT%s" % [sh, "" if sh == 1 else "S"])
			pool_l.text = "  ·  ".join(parts_a)
		else:
			var bl := int(roll.get("total_blocks", 0))
			var ct := int(roll.get("total_counters", 0)) if can_fire else 0
			var parts_d: Array[String] = []
			if bl > 0 or ct == 0:
				parts_d.append("%d SHD" % bl)
			if ct > 0:
				parts_d.append("%d ⚡ CTR" % ct)
			pool_l.text = "  ·  ".join(parts_d)
		ThemePalette.style_title_label(pool_l, 18, side_col)
	pool_l.remove_theme_color_override("font_shadow_color")
	sb_hb.add_child(pool_l)

	if stage != "pre_combat":
		var dmg_p := PanelContainer.new()
		var dsb := StyleBoxFlat.new()
		dsb.bg_color = ThemePalette.SIGNAL_RED if dmg_taking > 0 else ThemePalette.GRAPHITE_SURFACE
		dsb.content_margin_left = 6
		dsb.content_margin_right = 6
		dsb.content_margin_top = 2
		dsb.content_margin_bottom = 2
		dmg_p.add_theme_stylebox_override("panel", dsb)
		var dmg_l := Label.new()
		dmg_l.text = "%d DMG" % dmg_taking if dmg_taking > 0 else "NO DAMAGE"
		ThemePalette.style_mono_label(dmg_l, 12, Color.WHITE if dmg_taking > 0 else ThemePalette.TEXT_MUTED, true)
		dmg_p.add_child(dmg_l)
		sb_hb.add_child(dmg_p)
	else:
		var rule_p := Label.new()
		if is_attacker:
			rule_p.text = "◆ SURGE: ON" if bool(stats.get("surge_active", false)) else "✦ CRIT · ✕ HIT"
			ThemePalette.style_mono_label(rule_p, 10, ThemePalette.SIGNAL_AMBER if bool(stats.get("surge_active", false)) else ThemePalette.TEXT_MUTED, true)
		else:
			rule_p.text = "SHD · ⚡ CTR" if can_fire else "BLOCK ONLY"
			ThemePalette.style_mono_label(rule_p, 10, ThemePalette.TEXT_MUTED, true)
		sb_hb.add_child(rule_p)

	# Literal Dice Source Sum Line (e.g. BARGE +3 · HALVORSEN +2 = 5 | STRIDERS +2 · RUINS +2 = 4)
	var src_list: Array = stats.get("atk_sources" if is_attacker else "def_sources", [])
	var src_parts: Array[String] = []
	for s_item in src_list:
		src_parts.append("%s +%d" % [str(s_item.get("short", "UNIT")), int(s_item.get("dice", 0))])
	if not src_parts.is_empty():
		var src_l := Label.new()
		src_l.text = "  ·  ".join(src_parts)
		src_l.tooltip_text = src_l.text
		src_l.mouse_filter = Control.MOUSE_FILTER_PASS
		src_l.clip_text = true
		src_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		ThemePalette.style_mono_label(src_l, 10, ThemePalette.BONE_WHITE, true)
		add_child(src_l)

	# Modifiers Telemetry Strip (Fate / Surge Doctrine / Keywords)
	var meta_parts: Array[String] = ["★ FATE %d" % fate]
	if not is_attacker and (stats.get("pavise", false) or stats.get("ablative", false)):
		var shield := "PLATE" if stats.ablative else "PAVISE"
		var capacity := int(stats.get("range_guard", 0))
		if capacity > 0:
			meta_parts.append("%s −%d" % [shield, capacity])
		else:
			meta_parts.append(shield + " BYPASSED")
	if not is_attacker and stats.get("reactive", false):
		meta_parts.append("REACTIVE")
	if not is_attacker and stats.get("decoy", false):
		meta_parts.append("DECOY")
	var impact := int(combat.get(side + "_bonus_damage", 0))
	if impact > 0:
		meta_parts.append("CARD +%d ✕" % impact)
	if can_fire and int(stats.get("ap_hits", 0)) > 0:
		meta_parts.append("PIERCE +%d %s" % [stats.ap_hits, "✦" if is_attacker else "⚡"])
	if is_attacker and bool(stats.get("surge_active", false)):
		meta_parts.append("◆ %s" % str(stats.get("surge_reason", "SURGE")))
	if can_fire and int(stats.get("aa_hits", 0)) > 0:
		meta_parts.append("FLAK +1 ✕" if is_attacker else "FLAK +1 ⚡")
	if can_fire and int(stats.get("apex_hits", 0)) > 0:
		meta_parts.append("APEX +%d %s" % [int(stats["apex_hits"]), "✦" if is_attacker else "⚡"])
	if int(stats.get("siege_hits", 0)) > 0:
		meta_parts.append("SIEGE +%d ✦" % int(stats["siege_hits"]))
	if bool(stats.get("has_sniper", false)):
		meta_parts.append("SNIPER")
	if bool(stats.get("has_heavy", false)):
		var enemy: Dictionary = combat.get("def_stats" if is_attacker else "att_stats", {})
		meta_parts.append("HEAVY PIERCED" if int(enemy.get("ap_hits", 0)) > 0 else "HEAVY")
	if bool(stats.get("has_suppress", false)) and is_attacker:
		meta_parts.append("SUPPRESS -1 ⚡")
	var meta_l := Label.new()
	meta_l.text = "  ·  ".join(meta_parts)
	meta_l.tooltip_text = meta_l.text
	meta_l.mouse_filter = Control.MOUSE_FILTER_PASS
	meta_l.clip_text = true
	meta_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	ThemePalette.style_mono_label(meta_l, 10, ThemePalette.TEXT_MUTED, true)
	add_child(meta_l)

	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var sv := sc.get_v_scroll_bar()
	if sv != null:
		sv.custom_minimum_size = Vector2(3, 0)
	add_child(sc)

	var ulist := VBoxContainer.new()
	ulist.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ulist.add_theme_constant_override("separation", 4)
	sc.add_child(ulist)

	var rendered := 0
	if not hero.is_empty():
		var hk := str(hero.get("instance_id", hero.get("id", "hero")))
		var h_after := int(hp_after_map.get(hk, -1)) if stage == "post_roll" else -1
		var h_die := int(hero.get("attack", 1)) if is_attacker else int(hero.get("defense", 1))
		_add_combat_unit_card(ulist, hero, "HERO", ThemePalette.SIGNAL_AMBER, false, h_after, is_attacker, h_die)
		rendered += 1
	for u in front:
		var uk := str(u.get("instance_id", u.get("id", "")))
		var u_after := int(hp_after_map.get(uk, -1)) if stage == "post_roll" else -1
		var rtag := "HQ" if str(u.get("card_type", "")) == "hq" else ("FAC" if str(u.get("card_type", "")) == "facility" else "FRONT")
		var u_die := maxi(1, int(u.get("attack", 1))) if is_attacker else maxi(1, int(u.get("defense", 1)))
		_add_combat_unit_card(ulist, u, rtag, side_col, false, u_after, is_attacker, u_die)
		rendered += 1
	for u2 in back:
		var uk2 := str(u2.get("instance_id", u2.get("id", "")))
		var u2_after := int(hp_after_map.get(uk2, -1)) if stage == "post_roll" else -1
		var b_die := (maxi(1, int(u2.get("attack", 1))) if int(u2.get("range", 1)) >= 2 else 0) if is_attacker else 0
		_add_combat_unit_card(ulist, u2, "BACK", ThemePalette.TEXT_MUTED, false, u2_after, is_attacker, b_die)
		rendered += 1
	for dead_u in lost_entities:
		var dtag := "HERO" if str(dead_u.get("card_type", "")) == "hero" else ("FAC" if str(dead_u.get("card_type", "")) in ["facility", "hq"] else "UNIT")
		_add_combat_unit_card(ulist, dead_u, dtag, ThemePalette.SIGNAL_RED, true, 0, is_attacker, 0)
		rendered += 1
	if rendered == 0:
		var empty_u := Label.new()
		empty_u.text = "NO FORCES RECORDED"
		ThemePalette.style_mono_label(empty_u, 9, ThemePalette.TEXT_FAINT, true)
		ulist.add_child(empty_u)


func _add_combat_unit_card(host: VBoxContainer, ent: Dictionary, role_tag: String, col: Color, is_kia: bool, projected_hp: int, is_attacker: bool, active_dice: int) -> void:
	var btn := Button.new()
	btn.text = ""
	btn.custom_minimum_size = Vector2(0, 58)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var fcol := ThemePalette.faction_color(str(ent.get("faction", "neutral")))
	var norm := StyleBoxFlat.new()
	norm.bg_color = Color(0.065, 0.025, 0.025, 0.94) if is_kia else ThemePalette.GRAPHITE_CELL
	norm.border_color = ThemePalette.SIGNAL_RED * Color(1, 1, 1, 0.65) if is_kia else ThemePalette.LINE_CRISP
	norm.set_border_width_all(1)
	norm.border_width_left = 3
	var hov := norm.duplicate()
	hov.bg_color = ThemePalette.BG_HOVER
	hov.border_color = ThemePalette.BONE_WHITE
	btn.add_theme_stylebox_override("normal", norm)
	btn.add_theme_stylebox_override("hover", hov)
	btn.add_theme_stylebox_override("pressed", hov)

	var abs_list: Array = ent.get("abilities", [])
	var abs_names: Array[String] = []
	for ab in abs_list:
		abs_names.append(str(ab).replace("_", " ").to_upper())
	btn.tooltip_text = "%s — ATK %d · DEF %d · HP %d/%d%s\nClick to inspect full 3D card" % [
		str(ent.get("name", "UNIT")).to_upper(),
		int(ent.get("attack", 0)), int(ent.get("defense", 0)),
		0 if is_kia else int(ent.get("hp", 0)), int(ent.get("max_hp", 1)),
		("\nAbilities: " + ", ".join(abs_names)) if not abs_names.is_empty() else ""
	]
	var ent_ref := ent.duplicate(true)
	btn.pressed.connect(func():
		NoirAudio.play_sfx("click")
		inspect_requested.emit(ent_ref)
	)
	btn.gui_input.connect(func(ev):
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_RIGHT:
			inspect_requested.emit(ent_ref)
	)
	host.add_child(btn)

	var pad := MarginContainer.new()
	pad.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	pad.add_theme_constant_override("margin_left", 6)
	pad.add_theme_constant_override("margin_right", 6)
	pad.add_theme_constant_override("margin_top", 4)
	pad.add_theme_constant_override("margin_bottom", 4)
	pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(pad)

	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 7)
	hb.alignment = BoxContainer.ALIGNMENT_CENTER
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pad.add_child(hb)

	# 40x40 Painted Card Portrait Thumbnail
	var pf := PanelContainer.new()
	pf.custom_minimum_size = Vector2(40, 40)
	pf.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pf.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pf.add_theme_stylebox_override("panel", ThemePalette.make_panel_style(ThemePalette.BG_VOID, ThemePalette.SIGNAL_RED if is_kia else fcol, 1, 0, 1))
	hb.add_child(pf)

	var art_id := str(ent.get("id", ent.get("card_id", "")))
	var art_tex := CardDB.get_card_art(art_id)
	if art_tex != null:
		var tr := TextureRect.new()
		tr.texture = art_tex
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		tr.custom_minimum_size = Vector2(36, 36)
		tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if is_kia:
			tr.modulate = Color(0.45, 0.35, 0.35, 0.85)
		pf.add_child(tr)
	else:
		var fl := Label.new()
		fl.text = role_tag.substr(0, 1)
		fl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		fl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		fl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ThemePalette.style_title_label(fl, 16, col)
		pf.add_child(fl)

	var rvb := VBoxContainer.new()
	rvb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rvb.alignment = BoxContainer.ALIGNMENT_CENTER
	rvb.add_theme_constant_override("separation", 1)
	rvb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.add_child(rvb)

	# Row 1: Role Tag + Card Name + Stats
	var top_hb := HBoxContainer.new()
	top_hb.add_theme_constant_override("separation", 5)
	top_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	top_hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rvb.add_child(top_hb)

	var rtag_l := Label.new()
	rtag_l.text = role_tag
	rtag_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ThemePalette.style_mono_label(rtag_l, 10, ThemePalette.SIGNAL_RED if is_kia else col, true)
	top_hb.add_child(rtag_l)

	var nl := Label.new()
	nl.text = str(ent.get("name", "UNIT")).to_upper()
	nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nl.clip_text = true
	nl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	nl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ThemePalette.style_header_label(nl, 13, ThemePalette.TEXT_MUTED if is_kia else ThemePalette.BONE_WHITE)
	top_hb.add_child(nl)

	var stat_l := Label.new()
	if is_kia:
		stat_l.text = "A%d D%d" % [int(ent.get("attack", 0)), int(ent.get("defense", 0))]
		ThemePalette.style_mono_label(stat_l, 10, ThemePalette.TEXT_FAINT, true)
	elif active_dice > 0:
		stat_l.text = "+%d %s" % [active_dice, "ATK" if is_attacker else "DEF"]
		ThemePalette.style_mono_label(stat_l, 10, ThemePalette.SIGNAL_CYAN if not is_attacker else ThemePalette.SIGNAL_VOLT, true)
	else:
		stat_l.text = "0 %s (BACK)" % ("ATK" if is_attacker else "DEF")
		ThemePalette.style_mono_label(stat_l, 10, ThemePalette.TEXT_FAINT, true)
	stat_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_hb.add_child(stat_l)

	# Row 2: HP Bar + Live Incoming Damage/KIA Preview (or KIA stamp) + Ability tags
	var bot_hb := HBoxContainer.new()
	bot_hb.add_theme_constant_override("separation", 6)
	bot_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	bot_hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rvb.add_child(bot_hb)

	var cur_hp := 0 if is_kia else int(ent.get("hp", 0))
	var max_hp := maxi(1, int(ent.get("max_hp", 1)))
	var hp_bar := Chrome.hp_bar(cur_hp, max_hp, ThemePalette.SIGNAL_RED if (projected_hp == 0 or is_kia) else col)
	hp_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hp_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bot_hb.add_child(hp_bar)

	if is_kia:
		var kia_p := PanelContainer.new()
		kia_p.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var ksb := StyleBoxFlat.new()
		ksb.bg_color = ThemePalette.SIGNAL_RED
		ksb.content_margin_left = 5
		ksb.content_margin_right = 5
		ksb.content_margin_top = 0
		ksb.content_margin_bottom = 0
		kia_p.add_theme_stylebox_override("panel", ksb)
		var kl := Label.new()
		kl.text = "✕ KIA"
		kl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ThemePalette.style_mono_label(kl, 10, Color.WHITE, true)
		kia_p.add_child(kl)
		bot_hb.add_child(kia_p)
	elif projected_hp >= 0 and projected_hp < cur_hp:
		var prev_p := PanelContainer.new()
		prev_p.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var psb := StyleBoxFlat.new()
		psb.bg_color = ThemePalette.SIGNAL_RED if projected_hp == 0 else ThemePalette.GRAPHITE_SURFACE
		psb.border_color = ThemePalette.SIGNAL_RED
		psb.set_border_width_all(1)
		psb.content_margin_left = 4
		psb.content_margin_right = 4
		psb.content_margin_top = 0
		psb.content_margin_bottom = 0
		prev_p.add_theme_stylebox_override("panel", psb)
		var pl := Label.new()
		pl.text = ("%d→KIA!" % cur_hp) if projected_hp == 0 else ("%d→%d HP" % [cur_hp, projected_hp])
		pl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ThemePalette.style_mono_label(pl, 10, Color.WHITE if projected_hp == 0 else ThemePalette.SIGNAL_RED, true)
		prev_p.add_child(pl)
		bot_hb.add_child(prev_p)
	else:
		var hpl := Label.new()
		hpl.text = "%d/%d HP" % [cur_hp, max_hp]
		hpl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ThemePalette.style_mono_label(hpl, 10, ThemePalette.BONE_WHITE, true)
		bot_hb.add_child(hpl)

	if not abs_names.is_empty():
		var ab_l := Label.new()
		ab_l.text = " · ".join(abs_names.slice(0, 2))
		ab_l.clip_text = true
		ab_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		ab_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ThemePalette.style_mono_label(ab_l, 10, ThemePalette.TEXT_MUTED)
		rvb.add_child(ab_l)
