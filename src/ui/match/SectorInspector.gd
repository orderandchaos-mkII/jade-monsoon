extends VBoxContainer

const Chrome = preload("res://src/ui/match/MatchChrome.gd")

signal inspect_requested(entity: Dictionary)
signal unload_requested(army_id: String, army: Dictionary, cargo_index: int)
signal operation_requested(army_id: String, army: Dictionary, op: String)
signal smoke_requested(army_id: String, army: Dictionary)
signal silo_requested(tile_key: String)

var title_label: Label
var _inspect_sector_tag: Label
var _inspect_terrain_lbl: Label
var _inspect_desc_lbl: Label
var _inspect_ter_tex: TextureRect
var _ter_def_lbl: Label
var _ter_stl_lbl: Label
var _ter_mov_lbl: Label
var _feature_box: VBoxContainer
var _force_box: VBoxContainer
var _context_actions: VBoxContainer
var inspected_key: String = ""
var bribe_button: Button = null


func _ready() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 6)
	# Hex reconnaissance card
	var recon_panel := PanelContainer.new()
	var rc_sb := StyleBoxFlat.new()
	rc_sb.bg_color = Color(0.036, 0.048, 0.062, 0.98)
	rc_sb.border_color = ThemePalette.LINE_CRISP
	rc_sb.set_border_width_all(1)
	rc_sb.border_width_top = 2
	rc_sb.set_content_margin_all(7)
	recon_panel.add_theme_stylebox_override("panel", rc_sb)
	add_child(recon_panel)

	var recon_vb := VBoxContainer.new()
	recon_vb.add_theme_constant_override("separation", 5)
	recon_panel.add_child(recon_vb)

	var recon_top := HBoxContainer.new()
	recon_top.add_theme_constant_override("separation", 8)
	recon_vb.add_child(recon_top)

	var recon_info_vb := VBoxContainer.new()
	recon_info_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	recon_info_vb.add_theme_constant_override("separation", 2)
	recon_top.add_child(recon_info_vb)

	var coord_row := HBoxContainer.new()
	coord_row.add_theme_constant_override("separation", 6)
	coord_row.alignment = BoxContainer.ALIGNMENT_CENTER
	recon_info_vb.add_child(coord_row)

	var coord_pill := PanelContainer.new()
	var cp_sb := StyleBoxFlat.new()
	cp_sb.bg_color = ThemePalette.BONE_WHITE
	cp_sb.content_margin_left = 5
	cp_sb.content_margin_right = 5
	cp_sb.content_margin_top = 1
	cp_sb.content_margin_bottom = 1
	coord_pill.add_theme_stylebox_override("panel", cp_sb)
	coord_row.add_child(coord_pill)

	title_label = Label.new()
	title_label.text = "HEX [--]"
	ThemePalette.style_mono_label(title_label, 11, ThemePalette.BG_CARBON, true)
	coord_pill.add_child(title_label)

	_inspect_sector_tag = Label.new()
	_inspect_sector_tag.text = "RECON // STANDBY"
	_inspect_sector_tag.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_inspect_sector_tag.clip_text = true
	ThemePalette.style_mono_label(_inspect_sector_tag, 10, ThemePalette.TEXT_MUTED)
	coord_row.add_child(_inspect_sector_tag)

	_inspect_terrain_lbl = Label.new()
	_inspect_terrain_lbl.text = "SELECT SECTOR HEX"
	_inspect_terrain_lbl.clip_text = true
	_inspect_terrain_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	ThemePalette.style_title_label(_inspect_terrain_lbl, 21, ThemePalette.BONE_WHITE)
	_inspect_terrain_lbl.remove_theme_color_override("font_shadow_color")
	recon_info_vb.add_child(_inspect_terrain_lbl)

	_inspect_desc_lbl = Label.new()
	_inspect_desc_lbl.text = "Click any surveyed hex to inspect terrain, nodes, or forces."
	_inspect_desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ThemePalette.style_grotesk_label(_inspect_desc_lbl, 12, ThemePalette.TEXT_MUTED)
	recon_info_vb.add_child(_inspect_desc_lbl)

	# 44x44 Framed Painted Terrain Swatch Thumbnail
	var ter_frame := PanelContainer.new()
	ter_frame.custom_minimum_size = Vector2(44, 44)
	ter_frame.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	var tf_sb := StyleBoxFlat.new()
	tf_sb.bg_color = ThemePalette.BG_VOID
	tf_sb.border_color = ThemePalette.LINE_BRIGHT
	tf_sb.set_border_width_all(1)
	tf_sb.set_content_margin_all(2)
	ter_frame.add_theme_stylebox_override("panel", tf_sb)
	recon_top.add_child(ter_frame)

	_inspect_ter_tex = TextureRect.new()
	_inspect_ter_tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_inspect_ter_tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_inspect_ter_tex.custom_minimum_size = Vector2(38, 38)
	ter_frame.add_child(_inspect_ter_tex)

	# 3-Cell Terrain Modifier Matrix (DEFENSE | STEALTH | MOVE)
	var ter_stats := HBoxContainer.new()
	ter_stats.add_theme_constant_override("separation", 4)
	recon_vb.add_child(ter_stats)

	_ter_def_lbl = Chrome.add_stat(ter_stats, "DEFENSE", "--", ThemePalette.SIGNAL_CYAN)
	_ter_stl_lbl = Chrome.add_stat(ter_stats, "STEALTH", "--", ThemePalette.SIGNAL_VOLT)
	_ter_mov_lbl = Chrome.add_stat(ter_stats, "MOVE COST", "--", ThemePalette.BONE_WHITE)

	# Dynamic Hex Features (Grove / Resource Node / Facility / Enclave)
	_feature_box = VBoxContainer.new()
	_feature_box.add_theme_constant_override("separation", 4)
	recon_vb.add_child(_feature_box)

	_context_actions = VBoxContainer.new()
	_context_actions.add_theme_constant_override("separation", 4)
	add_child(_context_actions)

	_force_box = VBoxContainer.new()
	_force_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_force_box.add_theme_constant_override("separation", 4)
	add_child(_force_box)


func refresh(view: Dictionary, tile_key: String, is_sup: bool) -> void:
	inspected_key = tile_key
	bribe_button = null
	Chrome.clear(_context_actions)
	Chrome.clear(_feature_box)
	Chrome.clear(_force_box)
	if not view["map"]["tiles"].has(tile_key):
		return

	var viewer := int(view["viewer"])
	var my_turn: bool = view["phase"] == "action" and int(view["active_player"]) == viewer
	var operations: bool = my_turn and view.order_phase == "operations"
	var t: Dictionary = view["map"]["tiles"][tile_key]
	var terrain := str(t.get("terrain", "unknown"))
	var tinfo: Dictionary = HexMath.TERRAIN_INFO.get(terrain, {
		"name": "Unexplored Canopy",
		"move_cost": 0,
		"defense_mod": 0,
		"stealth_mod": 0,
		"recon_mod": 0,
		"description": "Send Recon scouts to lift Fog of War."
	})
	title_label.text = "HEX [%s]" % tile_key
	_inspect_sector_tag.text = "IN SUPPLY" if is_sup else "FRONTIER"
	_inspect_sector_tag.add_theme_color_override("font_color", ThemePalette.SIGNAL_VOLT if is_sup else ThemePalette.TEXT_MUTED)
	_inspect_terrain_lbl.text = str(tinfo["name"]).to_upper()
	var special_rule := ""
	match terrain:
		"canopy":
			special_rule = "2+ Canopy hexes block low-ground direct fire."
		"ridge":
			special_rule = "Blocks low-ground LOS & spotting. Elevated firing position."
		"river":
			special_rule = "Slow ground crossing. Open line of sight."
		"spore":
			special_rule = "Dense spore mist — ideal for stealth & ambush."
		"unknown":
			special_rule = "Send Recon scouts to lift Fog of War."
	_inspect_desc_lbl.text = special_rule
	_inspect_desc_lbl.visible = (special_rule != "")
	_inspect_ter_tex.texture = CardDB.get_terrain_art(terrain) if terrain != "unknown" else null

	# 3-Cell Terrain Modifier Matrix
	var def_m: int = int(tinfo.get("defense_mod", 0))
	var stl_m: int = int(tinfo.get("stealth_mod", 0))
	var mov_c: int = int(tinfo.get("move_cost", 0))
	_ter_def_lbl.text = ("+%d" % def_m) if def_m > 0 else ("00" if terrain != "unknown" else "--")
	_ter_def_lbl.add_theme_color_override("font_color", ThemePalette.SIGNAL_CYAN if def_m > 0 else ThemePalette.TEXT_FAINT)
	_ter_stl_lbl.text = ("+%d" % stl_m) if stl_m > 0 else (("%d" % stl_m) if stl_m < 0 else ("00" if terrain != "unknown" else "--"))
	_ter_stl_lbl.add_theme_color_override("font_color", ThemePalette.SIGNAL_VOLT if stl_m > 0 else (ThemePalette.SIGNAL_RED if stl_m < 0 else ThemePalette.TEXT_FAINT))
	_ter_mov_lbl.text = ("%02d" % mov_c) if mov_c > 0 else "--"
	_ter_mov_lbl.add_theme_color_override("font_color", ThemePalette.BONE_WHITE if mov_c > 0 else ThemePalette.TEXT_FAINT)

	# Dynamic Feature Strips (Grove / Resource Node / Facility / Neutral Enclave)
	var fac: Dictionary = t.get("facility", {})
	if bool(t.get("is_grove", false)):
		var g_own := int(t.get("grove_scoring_owner", t.get("owner", -1)))
		var g_con := bool(t.get("grove_contested", false))
		var otxt := "UNHELD"
		var ocol: Color = ThemePalette.SIGNAL_CYAN
		if g_con:
			otxt = "CONTESTED (0 VP)"
			ocol = ThemePalette.SIGNAL_AMBER
		elif g_own == viewer:
			otxt = "HELD BY YOU"
			ocol = ThemePalette.SIGNAL_VOLT
		elif g_own >= 0:
			otxt = "HELD BY ENEMY"
			ocol = ThemePalette.SIGNAL_RED
		var grove := _make_feature_strip("★ RESIN GROVE", otxt, ocol)
		grove.tooltip_text = "At upkeep, whoever holds more groves scores the difference in VP. Ties score nothing."
		_feature_box.add_child(grove)

	if MatchEngine.is_tile_smoked(t):
		var expiry := int(t.smoke.get("expires_round", view.round))
		_feature_box.add_child(_make_feature_strip("SMOKE SCREEN", "RNG 2+ BLOCKED · +2 STL · R%d" % expiry, Color(0.82, 0.88, 0.92)))

	var res: Dictionary = t.get("resource", {})
	if not res.is_empty():
		var rk := str(res.get("type", "resin"))
		var ry := int(res.get("yield", 1)) + (1 if view.get("weather") == "amber_surge" else 0)
		var rcol: Color = ThemePalette.RESOURCE_COLORS.get(rk, ThemePalette.SIGNAL_AMBER)
		var is_col_here: bool = (not fac.is_empty()) and str(fac.get("facility_kind", "")) == "collector"
		var r_badge := ""
		var r_strip_col := rcol
		if is_col_here:
			if int(fac.get("disabled_rounds", 0)) > 0:
				r_badge = "COLLECTOR OFFLINE"
				r_strip_col = ThemePalette.SIGNAL_RED
			else:
				var h_yd := ry + (1 if fac.get("abilities", []).has("harvest_bonus") else 0)
				r_badge = "HARVESTING +%d/R" % h_yd
				r_strip_col = ThemePalette.SIGNAL_VOLT if int(fac.get("owner", -1)) == viewer else ThemePalette.SIGNAL_RED
		elif not fac.is_empty() or not t.get("enclave", {}).is_empty():
			r_badge = "YIELD %d · SITE OCCUPIED" % ry
		elif is_sup:
			r_badge = "BUILD COLLECTOR (+%d/R)" % (ry + 1)
		else:
			r_badge = "YIELD %d · NEEDS SUPPLY" % ry
			r_strip_col = ThemePalette.TEXT_MUTED
		_feature_box.add_child(_make_feature_strip("%s NODE" % rk.to_upper(), r_badge, r_strip_col, rk))

	if not fac.is_empty():
		var is_mine_f: bool = int(fac.get("owner", -1)) == viewer
		var dis: String = " [OFFLINE %dR]" % int(fac.get("disabled_rounds", 0)) if int(fac.get("disabled_rounds", 0)) > 0 else ""
		var fcol: Color = ThemePalette.SIGNAL_VOLT if is_mine_f else ThemePalette.SIGNAL_RED
		_feature_box.add_child(_make_feature_strip("%s%s" % [str(fac["name"]).to_upper(), dis], "HP %d/%d · D%d" % [int(fac["hp"]), int(fac["max_hp"]), int(fac["defense"])], fcol))
		var fkind_i := str(fac.get("facility_kind", ""))
		if is_mine_f and my_turn and int(fac.get("disabled_rounds", 0)) <= 0:
			var me: Dictionary = view["players"][viewer]
			if operations and fkind_i == "market" and not me.get("market_used_this_round", false):
				_add_market_order(me.resources)
			elif view.order_phase == "attacks" and fkind_i == "silo" and not fac.get("fired_this_round", false):
				var cost := "1JU · RNG %d-%d" % [MatchEngine.ARTILLERY_MIN_RANGE, MatchEngine.SILO_BOMBARD_RANGE]
				var barrage := _make_order_button("BALLISTIC BARRAGE", cost, ThemePalette.SIGNAL_AMBER, silo_requested.emit.bind(tile_key))
				_set_available(barrage, view.get("order_options", {}).get("silos", {}).has(tile_key))
				_context_actions.add_child(barrage)

	var enc: Dictionary = t.get("enclave", {})
	if not enc.is_empty():
		var cost := MatchEngine.effective_bribe_cost(view, viewer, enc.bribe_cost)
		var cost_label := CardDB.format_cost(cost)
		_feature_box.add_child(_make_feature_strip("ENCLAVE: %s" % str(enc["name"]).to_upper(), cost_label, ThemePalette.SIGNAL_AMBER))
		if operations:
			var me: Dictionary = view["players"][viewer]
			var adjacent := false
			var target := HexMath.parse_key(tile_key)
			for army in view.armies.values():
				if int(army.owner) == viewer and HexMath.distance(Vector2i(army.x, army.y), target) <= 1:
					adjacent = true
					break
			var title := "BRIBE ENCLAVE" if adjacent else "MOVE ADJACENT"
			bribe_button = _make_order_button(title, cost_label, ThemePalette.SIGNAL_AMBER, func():
				NetworkManager.send_match_action({"type": "BRIBE_ENCLAVE", "target_key": tile_key})
			)
			_set_available(bribe_button, adjacent and MatchEngine.can_afford(me.resources, cost))
			_context_actions.add_child(bribe_button)

	# Structured Garrison / Force Dossier
	var found_army := false
	for aid in view["armies"].keys():
		var a: Dictionary = view["armies"][aid]
		if HexMath.key(Vector2i(int(a["x"]), int(a["y"]))) == tile_key:
			found_army = true
			var mine: bool = int(a["owner"]) == viewer
			var stl: bool = bool(a.get("stealthed", false))
			var acol: Color = ThemePalette.SIGNAL_VOLT if mine else ThemePalette.SIGNAL_RED

			var fhdr := HBoxContainer.new()
			fhdr.alignment = BoxContainer.ALIGNMENT_CENTER
			fhdr.add_theme_constant_override("separation", 6)
			_force_box.add_child(fhdr)

			var sq := ColorRect.new()
			sq.custom_minimum_size = Vector2(6, 6)
			sq.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			sq.color = acol
			fhdr.add_child(sq)

			var fl := Label.new()
			fl.text = "YOUR GARRISON" if mine else "HOSTILE FORCE"
			fl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			ThemePalette.style_expanded_label(fl, 10, acol)
			fhdr.add_child(fl)

			var st_pill := PanelContainer.new()
			var spsb := StyleBoxFlat.new()
			var moved_flag: bool = bool(a.get("moved_this_round", false))
			var status := "STEALTHED" if stl else ("MOVED" if moved_flag else "READY")
			if mine and my_turn and view.order_phase == "attacks":
				if a.get("committed_to", "") != "":
					status = "COMMITTED"
				elif a.get("smoked_this_round", false):
					status = "FIRED SMOKE"
				elif a.get("cloaked_this_round", false):
					status = "CLOAKED"
				elif view.order_options.attacks.has(aid):
					status = "CAN ATTACK"
				else:
					status = "NO TARGET"
				moved_flag = status != "CAN ATTACK"
			spsb.bg_color = ThemePalette.SIGNAL_CYAN if stl else (ThemePalette.AMBER_DIM if moved_flag else Color(0.06, 0.08, 0.10, 0.9))
			spsb.content_margin_left = 5
			spsb.content_margin_right = 5
			spsb.content_margin_top = 1
			spsb.content_margin_bottom = 1
			st_pill.add_theme_stylebox_override("panel", spsb)
			fhdr.add_child(st_pill)

			var st_l := Label.new()
			st_l.text = status
			ThemePalette.style_mono_label(st_l, 10, ThemePalette.BG_CARBON if stl else (ThemePalette.AMBER_LIGHT if moved_flag else ThemePalette.SIGNAL_VOLT), true)
			st_pill.add_child(st_l)

			var units_arr: Array = a.get("units", [])
			# Tech targets the troop under a leader. Keep that recipient in view.
			var troop_equipped: bool = not units_arr.is_empty() and not units_arr[0].get("attached_tech", []).is_empty()
			if not a.hero.is_empty() and not troop_equipped:
				_force_box.add_child(_make_hero_dossier_card(a.hero, acol))
			for unit in units_arr:
				_force_box.add_child(_make_unit_strip_card(unit, acol))
			if not a.hero.is_empty() and troop_equipped:
				_force_box.add_child(_make_hero_dossier_card(a.hero, acol))

			var cargo_arr: Array = a.get("cargo", [])
			var cap_t := MatchEngine.get_transport_capacity(a)
			if cap_t > 0:
				var cg_hdr := Label.new()
				cg_hdr.text = "APC CARGO BAY (%d/%d) — UNLOAD TO ATTACK" % [cargo_arr.size(), cap_t]
				ThemePalette.style_mono_label(cg_hdr, 10, ThemePalette.SIGNAL_AMBER, true)
				_force_box.add_child(cg_hdr)
				for cu in cargo_arr:
					_force_box.add_child(_make_unit_strip_card(cu, ThemePalette.SIGNAL_AMBER))

			if mine and operations:
				_add_army_action_buttons(view, aid, a)
			break

	if not found_army:
		var empty_bar := PanelContainer.new()
		empty_bar.add_theme_stylebox_override("panel", ThemePalette.make_panel_style(Color(0.025, 0.035, 0.045, 0.8), ThemePalette.LINE_FAINT, 1, 0, 5))
		_force_box.add_child(empty_bar)
		var el := Label.new()
		el.text = "GARRISON  //  SECTOR UNOCCUPIED"
		ThemePalette.style_mono_label(el, 10, ThemePalette.TEXT_FAINT)
		empty_bar.add_child(el)


func _set_available(button: Button, available: bool) -> void:
	button.disabled = not available
	button.modulate.a = 1.0 if available else 0.50


func _add_market_order(resources: Dictionary) -> void:
	var choices := OptionButton.new()
	choices.fit_to_longest_item = false
	choices.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	choices.tooltip_text = "Select two resources to exchange for one. One trade per round."
	var best := -1
	for source in ThemePalette.RESOURCE_SHORT:
		if int(resources[source]) < 2:
			continue
		for target in ThemePalette.RESOURCE_SHORT:
			if target == source:
				continue
			var label := "2 %s  →  1 %s" % [ThemePalette.RESOURCE_SHORT[source], ThemePalette.RESOURCE_SHORT[target]]
			choices.add_item(label)
			var index := choices.item_count - 1
			choices.set_item_metadata(index, {"type": "CONVERT_RESOURCE", "from": source, "to": target})
			var difference := int(resources[source]) - int(resources[target])
			if difference > best:
				best = difference
				choices.select(index)

	if choices.item_count == 0:
		choices.free()
		_feature_box.add_child(_make_feature_strip("MARKET", "NEED 2 OF ONE RESOURCE", ThemePalette.TEXT_MUTED))
		return
	var row := HBoxContainer.new()
	row.add_child(choices)
	var trade := Button.new()
	trade.text = "TRADE"
	trade.tooltip_text = "Exchange the selected resources once per round."
	ThemePalette.apply_button_theme(trade, ThemePalette.SIGNAL_CYAN)
	trade.pressed.connect(func():
		NoirAudio.play_sfx("click")
		NetworkManager.send_match_action(choices.get_item_metadata(choices.selected))
	)
	row.add_child(trade)
	_context_actions.add_child(row)


func _add_army_action_buttons(view: Dictionary, army_id: String, army: Dictionary) -> void:
	var available: Dictionary = view.get("order_options", {}).get("armies", {}).get(army_id, {})
	var cargo_list: Array = army.get("cargo", [])
	for ci in range(cargo_list.size()):
		var ent_c: Dictionary = cargo_list[ci]
		var c_idx := ci
		var unload := _make_order_button(
			"▲ %d  UNLOAD %s" % [ci + 1, str(ent_c.get("name", "TROOPS")).to_upper()],
			"%d HP" % int(ent_c.get("hp", 0)),
			ThemePalette.SIGNAL_AMBER,
			func(): unload_requested.emit(army_id, army, c_idx)
		)
		_set_available(unload, available.has("UNLOAD_CARGO"))
		_context_actions.add_child(unload)

	var stl: bool = bool(army.get("stealthed", false))
	var viewer_st := int(view.get("viewer", 0))
	if available.has("TOGGLE_STEALTH"):
		_context_actions.add_child(_make_order_button(
			"BREAK STEALTH" if stl else "ENTER STEALTH",
			"REVEAL" if stl else "NEXT ROUND AMBUSH",
			ThemePalette.SIGNAL_CYAN,
			func(): NetworkManager.send_match_action({"type": "TOGGLE_STEALTH", "army_id": army_id})
		))

	var me: Dictionary = view.players[viewer_st]
	var free_covert := not bool(me.get("free_covert_used", false)) and MatchEngine._state_player_has_ability(view, viewer_st, "shadow_ledger")
	for op in ["spy", "sabotage", "assassinate", "defoliate"]:
		if MatchEngine._army_has_ability_static(army, op):
			var waived: bool = free_covert and op != "defoliate"
			var cost := "0JU" if waived else "1JU"
			var col: Color = ThemePalette.SIGNAL_VOLT if op != "defoliate" else ThemePalette.SIGNAL_AMBER
			var button := _make_order_button("%s TARGET" % op.to_upper(), cost, col, operation_requested.emit.bind(army_id, army, op))
			_set_available(button, available.has("DEFOLIATE_HEX" if op == "defoliate" else op))
			_context_actions.add_child(button)

	if MatchEngine.army_can_smoke(army) and str(army.get("committed_to", "")) == "" and not bool(army.get("smoked_this_round", false)):
		var cost := "RNG %d" % MatchEngine.get_army_attack_range(army)
		var smoke := _make_order_button("SMOKE SHELL", cost, Color(0.82, 0.88, 0.92), smoke_requested.emit.bind(army_id, army))
		_set_available(smoke, available.has("SMOKE_HEX"))
		_context_actions.add_child(smoke)


func _make_feature_strip(title_txt: String, badge_txt: String, accent: Color, res_key: String = "") -> PanelContainer:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.032, 0.045, 0.058, 0.94)
	sb.border_color = accent * Color(1, 1, 1, 0.45)
	sb.set_border_width_all(1)
	sb.border_width_left = 3
	sb.content_margin_left = 7
	sb.content_margin_right = 6
	sb.content_margin_top = 3
	sb.content_margin_bottom = 3
	p.add_theme_stylebox_override("panel", sb)

	var hb := HBoxContainer.new()
	hb.alignment = BoxContainer.ALIGNMENT_CENTER
	hb.add_theme_constant_override("separation", 5)
	p.add_child(hb)

	if res_key != "":
		hb.add_child(GraphicChrome.make_resource_icon(res_key, accent, 10.0))

	var tl := Label.new()
	tl.text = title_txt
	tl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ThemePalette.style_mono_label(tl, 10, ThemePalette.BONE_WHITE, true)
	hb.add_child(tl)

	var bl := Label.new()
	bl.text = badge_txt
	ThemePalette.style_mono_label(bl, 10, accent.lightened(0.12), true)
	hb.add_child(bl)
	return p


func _make_hero_dossier_card(hero: Dictionary, accent: Color) -> PanelContainer:
	var p := PanelContainer.new()
	var fcol: Color = ThemePalette.faction_color(str(hero.get("faction", "neutral")))
	var sb := StyleBoxFlat.new()
	sb.bg_color = ThemePalette.GRAPHITE_CELL
	sb.border_color = fcol * Color(1, 1, 1, 0.55)
	sb.set_border_width_all(1)
	sb.border_width_left = 3
	sb.set_content_margin_all(7)
	p.add_theme_stylebox_override("panel", sb)
	p.mouse_filter = Control.MOUSE_FILTER_STOP
	p.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	p.tooltip_text = "Click to inspect Hero 3D card"
	var hero_ref := hero.duplicate(true)
	p.gui_input.connect(func(ev):
		if ev is InputEventMouseButton and ev.pressed and (ev.button_index == MOUSE_BUTTON_LEFT or ev.button_index == MOUSE_BUTTON_RIGHT):
			inspect_requested.emit(hero_ref)
	)

	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 8)
	p.add_child(hb)

	# 42x42 Cropped Hero Portrait Thumbnail
	var port_frame := PanelContainer.new()
	port_frame.custom_minimum_size = Vector2(44, 44)
	port_frame.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	port_frame.add_theme_stylebox_override("panel", ThemePalette.make_panel_style(ThemePalette.BG_VOID, fcol, 1, 0, 1))
	hb.add_child(port_frame)

	var ptr := TextureRect.new()
	ptr.texture = CardDB.get_card_art(str(hero.get("id", hero.get("card_id", ""))))
	ptr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	ptr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	ptr.custom_minimum_size = Vector2(40, 40)
	port_frame.add_child(ptr)

	var rvb := VBoxContainer.new()
	rvb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rvb.add_theme_constant_override("separation", 4)
	hb.add_child(rvb)

	var nhb := HBoxContainer.new()
	nhb.alignment = BoxContainer.ALIGNMENT_CENTER
	nhb.add_theme_constant_override("separation", 4)
	rvb.add_child(nhb)

	var nl := Label.new()
	nl.text = ("★ " + str(hero.get("name", "HERO"))).to_upper()
	nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nl.clip_text = true
	nl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	ThemePalette.style_header_label(nl, 14, ThemePalette.AMBER_LIGHT)
	nhb.add_child(nl)

	var hpl := Label.new()
	hpl.text = "%d/%d" % [int(hero.get("hp", 0)), int(hero.get("max_hp", 1))]
	ThemePalette.style_mono_label(hpl, 9, accent, true)
	nhb.add_child(hpl)

	rvb.add_child(Chrome.hp_bar(int(hero.get("hp", 0)), int(hero.get("max_hp", 1)), accent))

	var st_hb := HBoxContainer.new()
	st_hb.add_theme_constant_override("separation", 4)
	rvb.add_child(st_hb)
	for pair in [
		["ATK", str(int(hero.get("attack", 0))), ThemePalette.SIGNAL_RED],
		["DEF", str(int(hero.get("defense", 0))), ThemePalette.SIGNAL_CYAN],

		["FATE", str(int(hero.get("fate", 0))), ThemePalette.SIGNAL_AMBER],
	]:
		var cell := PanelContainer.new()
		cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var csb := StyleBoxFlat.new()
		csb.bg_color = Color(0.024, 0.032, 0.042, 0.96)
		csb.border_color = ThemePalette.LINE_FAINT
		csb.set_border_width_all(1)
		csb.content_margin_left = 3
		csb.content_margin_right = 3
		csb.content_margin_top = 1
		csb.content_margin_bottom = 1
		cell.add_theme_stylebox_override("panel", csb)
		st_hb.add_child(cell)
		var cl := Label.new()
		cl.text = "%s %s" % [str(pair[0]), str(pair[1])]
		cl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		ThemePalette.style_mono_label(cl, 10, pair[2], true)
		cell.add_child(cl)

	_add_equipment(rvb, hero)
	return p


func _add_equipment(box: VBoxContainer, entity: Dictionary) -> void:
	var gear := CardText.equipment(entity)
	if not gear.is_empty():
		_add_gear_line(box, "TECH  " + gear, ThemePalette.SIGNAL_CYAN)
	var abilities: Array = entity.get("abilities", [])
	if abilities.has("pavise"):
		_add_gear_line(box, "PAVISE  −1 IF OUTRANGED", ThemePalette.SIGNAL_CYAN)
	for shield in CombatResolver.SINGLE_USE_SHIELDS:
		if abilities.has(shield):
			_add_gear_line(box, CardText.label(shield) + "  READY", ThemePalette.SIGNAL_CYAN)
		elif entity.get(shield + "_spent", false):
			_add_gear_line(box, CardText.label(shield) + "  SPENT", ThemePalette.SIGNAL_AMBER)


func _add_gear_line(box: VBoxContainer, caption: String, color: Color) -> void:
	var line := Label.new()
	line.text = caption
	line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ThemePalette.style_mono_label(line, 10, color, true)
	box.add_child(line)


func _make_unit_strip_card(u: Dictionary, accent: Color) -> PanelContainer:
	var p := PanelContainer.new()
	var fcol: Color = ThemePalette.faction_color(str(u.get("faction", "neutral")))
	var sb := StyleBoxFlat.new()
	sb.bg_color = ThemePalette.GRAPHITE_CELL
	sb.border_color = ThemePalette.LINE_CRISP
	sb.set_border_width_all(1)
	sb.border_width_left = 3
	sb.set_content_margin_all(5)
	p.add_theme_stylebox_override("panel", sb)
	p.mouse_filter = Control.MOUSE_FILTER_STOP
	p.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	p.tooltip_text = "Click to inspect full 3D card"
	var u_ref := u.duplicate(true)
	p.gui_input.connect(func(ev):
		if ev is InputEventMouseButton and ev.pressed and (ev.button_index == MOUSE_BUTTON_LEFT or ev.button_index == MOUSE_BUTTON_RIGHT):
			inspect_requested.emit(u_ref)
	)

	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 7)
	p.add_child(hb)

	var pf := PanelContainer.new()
	pf.custom_minimum_size = Vector2(30, 30)
	pf.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pf.add_theme_stylebox_override("panel", ThemePalette.make_panel_style(ThemePalette.BG_VOID, fcol * Color(1, 1, 1, 0.7), 1, 0, 1))
	hb.add_child(pf)

	var ptr := TextureRect.new()
	ptr.texture = CardDB.get_card_art(str(u.get("id", u.get("card_id", ""))))
	ptr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	ptr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	ptr.custom_minimum_size = Vector2(26, 26)
	pf.add_child(ptr)

	var rvb := VBoxContainer.new()
	rvb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rvb.add_theme_constant_override("separation", 3)
	hb.add_child(rvb)

	var top_r := HBoxContainer.new()
	top_r.add_theme_constant_override("separation", 4)
	rvb.add_child(top_r)

	var nl := Label.new()
	nl.text = str(u.get("name", "UNIT")).to_upper()
	nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nl.clip_text = true
	nl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	ThemePalette.style_header_label(nl, 12, ThemePalette.BONE_WHITE)
	top_r.add_child(nl)

	var st := Label.new()
	st.text = "A%d D%d R%d M%d" % [int(u.get("attack", 0)), int(u.get("defense", 0)), int(u.get("range", 1)), int(u.get("move", 1))]
	ThemePalette.style_mono_label(st, 10, ThemePalette.TEXT_MUTED, true)
	top_r.add_child(st)

	var hp_hb := HBoxContainer.new()
	hp_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	hp_hb.add_theme_constant_override("separation", 6)
	rvb.add_child(hp_hb)
	hp_hb.add_child(Chrome.hp_bar(int(u.get("hp", 0)), int(u.get("max_hp", 1)), accent))
	var hpl := Label.new()
	hpl.text = "%d/%d" % [int(u.get("hp", 0)), int(u.get("max_hp", 1))]
	ThemePalette.style_mono_label(hpl, 10, accent, true)
	hp_hb.add_child(hpl)
	_add_equipment(rvb, u)

	return p


func _make_order_button(label_txt: String, cost_txt: String, accent: Color, on_press: Callable) -> Button:
	var btn := Button.new()
	btn.custom_minimum_size = Vector2(0, 28)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ThemePalette.apply_button_theme(btn, accent)
	btn.tooltip_text = "%s   ·   %s" % [label_txt, cost_txt]
	btn.pressed.connect(func():
		NoirAudio.play_sfx("click")
		on_press.call()
	)

	var pad := MarginContainer.new()
	pad.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	pad.add_theme_constant_override("margin_left", 10)
	pad.add_theme_constant_override("margin_right", 8)
	pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(pad)

	var hb := HBoxContainer.new()
	hb.alignment = BoxContainer.ALIGNMENT_CENTER
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pad.add_child(hb)

	var tl := Label.new()
	tl.text = label_txt
	tl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tl.clip_text = true
	tl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	tl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ThemePalette.style_header_label(tl, 12, ThemePalette.BONE_WHITE)
	hb.add_child(tl)

	var cl := Label.new()
	cl.text = cost_txt
	cl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ThemePalette.style_mono_label(cl, 10, accent.lightened(0.15), true)
	hb.add_child(cl)

	var lum: float = accent.r * 0.299 + accent.g * 0.587 + accent.b * 0.114
	var hov_ink: Color = ThemePalette.BG_CARBON if lum > 0.42 else Color.WHITE
	btn.mouse_entered.connect(func():
		tl.add_theme_color_override("font_color", hov_ink)
		cl.add_theme_color_override("font_color", hov_ink)
	)
	btn.mouse_exited.connect(func():
		tl.add_theme_color_override("font_color", ThemePalette.BONE_WHITE)
		cl.add_theme_color_override("font_color", accent.lightened(0.15))
	)
	return btn
