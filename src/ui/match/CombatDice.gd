extends VBoxContainer

const Chrome = preload("res://src/ui/match/MatchChrome.gd")

var _last_roll := ""


func reset() -> void:
	_last_roll = ""


func render(combat: Dictionary, stage: String, you_are_att: bool, you_are_def: bool) -> void:
	Chrome.clear(self)
	var limit := CombatResolver.counter_fire_limit(combat)

	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 6)
	hdr.alignment = BoxContainer.ALIGNMENT_CENTER
	add_child(hdr)

	var ht := Label.new()
	ht.text = "DICE ROLL" if stage != "pre_combat" else "DICE POOLS (READY TO ROLL)"
	ht.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ThemePalette.style_expanded_label(ht, 10, ThemePalette.SIGNAL_VOLT, true)
	hdr.add_child(ht)

	var help_pill := PanelContainer.new()
	var hpsb := StyleBoxFlat.new()
	hpsb.bg_color = ThemePalette.GRAPHITE_CELL
	hpsb.border_color = ThemePalette.LINE_CRISP
	hpsb.set_border_width_all(1)
	hpsb.content_margin_left = 6
	hpsb.content_margin_right = 6
	hpsb.content_margin_top = 1
	hpsb.content_margin_bottom = 1
	help_pill.add_theme_stylebox_override("panel", hpsb)
	help_pill.mouse_filter = Control.MOUSE_FILTER_STOP
	help_pill.tooltip_text = "ATK DIE: ✦ CRIT (pierces Shields) · ✕ HIT (1 dmg) · ◆ SURGE (+1 hit with Hero)\nDEF DIE: FRT (blocks Crit + 1 Counter) · SHD (blocks Hit) · ⚡ CTR (+1 counter-fire)"
	if not limit.is_empty():
		help_pill.tooltip_text += "\nNO RETURN FIRE · " + limit + ". Blocks and card strikes still work."
	var help_l := Label.new()
	help_l.text = "? SYMBOLS"
	ThemePalette.style_mono_label(help_l, 10, ThemePalette.TEXT_MUTED, true)
	help_pill.add_child(help_l)
	hdr.add_child(help_pill)

	var att_stats: Dictionary = combat.get("att_stats", {})
	var def_stats: Dictionary = combat.get("def_stats", {})
	var surge_on := bool(att_stats.get("surge_active", false))
	var att_col := ThemePalette.SIGNAL_VOLT if you_are_att else ThemePalette.SIGNAL_RED
	var def_col := ThemePalette.SIGNAL_VOLT if you_are_def else ThemePalette.SIGNAL_RED

	if stage == "pre_combat":
		var a_cnt := int(att_stats.get("atk_dice", 1))
		var d_cnt := int(def_stats.get("def_dice", 1))
		add_child(_make_dice_pool_row("ATT (%s)" % ("YOU" if you_are_att else "FOE"), a_cnt, [], [], true, surge_on, att_col, "%02d ATK" % a_cnt, false, 0))
		add_child(_make_dice_pool_row("DEF (%s)" % ("YOU" if you_are_def else "FOE"), d_cnt, [], [], false, false, def_col, "%02d DEF" % d_cnt, false, 0, limit))

		var rule_box := PanelContainer.new()
		rule_box.add_theme_stylebox_override("panel", ThemePalette.make_panel_style(ThemePalette.BG_VOID, ThemePalette.LINE_FAINT, 1, 0, 5))
		add_child(rule_box)
		var rvb := VBoxContainer.new()
		rvb.add_theme_constant_override("separation", 2)
		rule_box.add_child(rvb)
		var rl1 := Label.new()
		rl1.text = "ATK   ✦ CRIT PIERCES SHIELDS  ·  ✕ HIT  ·  ◆ SURGE (%s)" % ("+1 HIT" if surge_on else "NEEDS HERO")
		rl1.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		rl1.clip_text = true
		rl1.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		ThemePalette.style_mono_label(rl1, 10, ThemePalette.BONE_WHITE, true)
		rvb.add_child(rl1)
		var rl2 := Label.new()
		rl2.text = "DEF   FRT GUARDS + COUNTERS  ·  SHD BLOCKS HIT  ·  ⚡ COUNTER"
		if not limit.is_empty():
			rl2.text = "DEF   NO RETURN FIRE  ·  " + limit
			rl2.tooltip_text = "Card strikes still work at any range."
			rl2.mouse_filter = Control.MOUSE_FILTER_PASS
		rl2.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		rl2.clip_text = true
		rl2.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		ThemePalette.style_mono_label(rl2, 10, ThemePalette.TEXT_MUTED if limit.is_empty() else ThemePalette.SIGNAL_AMBER, true)
		rvb.add_child(rl2)
		return

	var att_roll: Dictionary = combat.get("att_roll", {})
	var def_roll: Dictionary = combat.get("def_roll", {})
	var att_rolls: Array = att_roll.get("rolls", [])
	var def_rolls: Array = def_roll.get("rolls", [])
	var att_rr: Array = combat.get("att_reroll_indices", [])
	var def_rr: Array = combat.get("def_reroll_indices", [])
	var bd: Dictionary = combat.get("dmg_breakdown", {})

	var roll_sig := "%s|%s|%s" % [str(combat.get("target_key", "")), str(att_rolls), str(def_rolls)]
	var animate_dice := (roll_sig != _last_roll) and DisplayServer.get_name() != "headless"
	_last_roll = roll_sig

	var att_crits := int(bd.get("att_crits", int(att_roll.get("crits", 0))))
	var att_std := int(bd.get("att_std_hits", int(att_roll.get("std_hits", 0)) + int(att_roll.get("surge_hits", 0))))
	var def_fort := int(bd.get("def_fortifies", int(def_roll.get("fortifies", 0))))
	var def_shd := int(bd.get("def_shields", int(def_roll.get("shields", 0))))
	var def_blk := def_fort + def_shd
	var def_ctr := int(bd.get("def_counters", def_roll.get("total_counters", 0))) if limit.is_empty() else 0
	var card_hits := int(bd.get("def_card_hits", 0))

	var att_sum_parts: Array[String] = []
	if att_crits > 0:
		att_sum_parts.append("%d✦" % att_crits)
	if att_std > 0 or att_sum_parts.is_empty():
		att_sum_parts.append("%d✕" % att_std)
	var def_sum_parts: Array[String] = []
	if def_blk > 0 or def_ctr == 0:
		def_sum_parts.append("%d SHD" % def_blk)
	if def_ctr > 0:
		def_sum_parts.append("%d⚡" % def_ctr)

	add_child(_make_dice_pool_row("ATT (%s)" % ("YOU" if you_are_att else "FOE"), att_rolls.size(), att_rolls, att_rr, true, surge_on, att_col, " ".join(att_sum_parts), animate_dice, 0))
	add_child(_make_dice_pool_row("DEF (%s)" % ("YOU" if you_are_def else "FOE"), def_rolls.size(), def_rolls, def_rr, false, false, def_col, " ".join(def_sum_parts), animate_dice, att_rolls.size(), limit))

	var dmg_to_def := int(combat.get("tentative_att_damage", 0))
	var dmg_to_att := int(combat.get("tentative_def_damage", 0))
	var def_cancel := int(bd.get("def_cancel", 0))
	var def_heavy := int(bd.get("def_heavy_reduce", 0))
	var att_cancel := int(bd.get("att_cancel", 0))
	var att_heavy := int(bd.get("att_heavy_reduce", 0))
	var att_sup := int(bd.get("att_suppress_reduce", 0))

	var def_eq_parts: Array[String] = []
	if att_crits > 0:
		def_eq_parts.append("%d✦ CRIT" % att_crits)
	if att_std > 0:
		def_eq_parts.append("%d✕ HIT" % att_std)
	var def_eq := " + ".join(def_eq_parts) if not def_eq_parts.is_empty() else "0 HITS"
	var used_blocks := int(bd.get("def_total_blocks", def_blk))
	if used_blocks > 0:
		def_eq += " −%d SHD" % used_blocks
	if def_heavy > 0:
		def_eq += " −1 HVY"
	if def_cancel > 0:
		def_eq += " −%d WARD" % def_cancel
	if int(bd.get("def_guard", 0)) > 0:
		def_eq += " −%d %s" % [bd.def_guard, "PLATE" if bd.guard_type == "ablative" else str(bd.guard_type).to_upper()]

	var att_eq := ""
	if not limit.is_empty():
		att_eq = "NO RETURN FIRE" if card_hits else limit + " · NO RETURN FIRE"
	else:
		att_eq = ("%d⚡ COUNTER-FIRE" % def_ctr) if def_ctr > 0 else "0⚡ COUNTER-FIRE"
		if att_sup > 0:
			att_eq += " −1 SUP"
	if card_hits > 0:
		att_eq += " +%d CARD" % card_hits
	if att_heavy > 0:
		att_eq += " −1 HVY"
	if att_cancel > 0:
		att_eq += " −%d WARD" % att_cancel

	var math_bar := PanelContainer.new()
	math_bar.add_theme_stylebox_override("panel", ThemePalette.make_panel_style(ThemePalette.BG_VOID, ThemePalette.LINE_FAINT, 1, 0, 5))
	add_child(math_bar)
	var math_l := Label.new()
	math_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	math_l.clip_text = true
	math_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	math_l.text = "DEF  %s → %s\nATT  %s → %s" % [
		def_eq,
		("-%d DMG" % dmg_to_def) if dmg_to_def > 0 else "0 DMG",
		att_eq,
		("-%d DMG" % dmg_to_att) if dmg_to_att > 0 else "0 DMG",
	]
	ThemePalette.style_mono_label(math_l, 11, ThemePalette.BONE_WHITE, true)
	math_bar.add_child(math_l)


func _make_dice_pool_row(
	side_label: String,
	count: int,
	rolls: Array,
	rerolled_idxs: Array,
	is_attack_die: bool,
	surge_active: bool,
	accent: Color,
	right_sum: String,
	animate: bool,
	stagger_offset: int,
	limit: String = ""
) -> HBoxContainer:
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 6)
	hb.alignment = BoxContainer.ALIGNMENT_CENTER

	var sl := Label.new()
	sl.text = side_label
	sl.custom_minimum_size = Vector2(60, 0)
	ThemePalette.style_mono_label(sl, 10, accent, true)
	hb.add_child(sl)

	# Keep extreme dice pools inspectable without pushing the action strip off-screen.
	var roll_scroll := ScrollContainer.new()
	roll_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	roll_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	roll_scroll.custom_minimum_size.y = 44
	hb.add_child(roll_scroll)
	var dice_row := HBoxContainer.new()
	dice_row.add_theme_constant_override("separation", 4)
	roll_scroll.add_child(dice_row)

	var n := rolls.size() if not rolls.is_empty() else count
	var tile_w := 32 if n <= 8 else 24
	var tile_h := 34 if n <= 8 else 28
	for i in range(n):
		var face := int(rolls[i]) if i < rolls.size() else 0
		var is_rr := rerolled_idxs.has(i)
		var tile := _make_symbol_die_tile(face, is_attack_die, surge_active, is_rr, tile_w, tile_h, limit)
		dice_row.add_child(tile)
		if animate and face > 0:
			tile.pivot_offset = Vector2(tile_w * 0.5, tile_h * 0.5)
			tile.scale = Vector2(0.80, 0.80)
			var tw := tile.create_tween()
			tw.tween_interval(float(stagger_offset + i) * 0.020)
			tw.tween_property(tile, "scale", Vector2.ONE, 0.13).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

	var rl := Label.new()
	rl.text = right_sum
	rl.custom_minimum_size = Vector2(68, 0)
	rl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	ThemePalette.style_mono_label(rl, 9, accent, true)
	hb.add_child(rl)
	return hb


func _make_symbol_die_tile(face: int, is_attack_die: bool, surge_active: bool, is_rerolled: bool, w: int, h: int, limit: String) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(w, h)
	var kind := "unrolled"
	if face > 0:
		kind = CombatResolver.attack_face_kind(face) if is_attack_die else CombatResolver.defense_face_kind(face)

	match kind:
		"unrolled":
			c.tooltip_text = "Attack Symbol Die — ✦ Crit (pierce), ✕ Hit, ◆ Surge, — Miss" if is_attack_die else "Defense Symbol Die — ⛨⚡ Fortify, ⛨ Shield, ⚡ Counter-Fire, — Blank"
		"crit":
			c.tooltip_text = "✦ CRIT (BREACH) — 1 Piercing Damage (ignores standard Shields & Heavy Armor)%s" % (" · Hero Fate Reroll" if is_rerolled else "")
		"hit":
			c.tooltip_text = "✕ HIT — 1 Standard Damage (blocked by ⛨ Shield)%s" % (" · Hero Fate Reroll" if is_rerolled else "")
		"surge":
			c.tooltip_text = ("◆ SURGE (ACTIVE) — Converted into +1 ✕ HIT by Hero/Doctrine!" if surge_active else "◆ SURGE (INACTIVE) — 0 DMG (bring a Hero or Doctrine to activate)") + (" · Hero Fate Reroll" if is_rerolled else "")
		"miss":
			c.tooltip_text = "— MISS — 0 Damage (rerollable with ★ Hero Fate)%s" % (" · Hero Fate Reroll" if is_rerolled else "")
		"fortify":
			c.tooltip_text = "⛨⚡ FORTIFIED COUNTER — Blocks 1 ✦ CRIT or ✕ HIT AND deals 1 ⚡ Return Damage!%s" % (" · Hero Fate Reroll" if is_rerolled else "")
		"shield":
			c.tooltip_text = "⛨ SHIELD — Blocks 1 standard ✕ HIT%s" % (" · Hero Fate Reroll" if is_rerolled else "")
		"counter":
			c.tooltip_text = "⚡ COUNTER-FIRE — Deals 1 Return Damage to Attacker's Front Row!%s" % (" · Hero Fate Reroll" if is_rerolled else "")
		_:
			c.tooltip_text = "— BLANK — 0 Block, 0 Counter (rerollable with ★ Hero Fate)%s" % (" · Hero Fate Reroll" if is_rerolled else "")

	if not limit.is_empty():
		match kind:
			"unrolled":
				c.tooltip_text = "Fortify and Shield can block. No return fire. " + limit
			"fortify":
				c.tooltip_text = "Fortify blocks one Crit or Hit. No return fire. " + limit
			"counter":
				c.tooltip_text = "Counter deals no damage. " + limit
				c.modulate.a = 0.55

	c.draw.connect(func():
		var rect := Rect2(Vector2.ZERO, c.size)
		var bg := Color(0.055, 0.058, 0.064, 0.96)
		var border := ThemePalette.LINE_CRISP
		var glyph_col := ThemePalette.TEXT_FAINT
		var lbl_txt := "—"
		var lbl_col := ThemePalette.TEXT_FAINT

		match kind:
			"unrolled":
				bg = ThemePalette.GRAPHITE_CELL
				border = (ThemePalette.SIGNAL_VOLT if is_attack_die else ThemePalette.SIGNAL_CYAN) * Color(1, 1, 1, 0.50)
				glyph_col = border
				lbl_txt = "ATK" if is_attack_die else "DEF"
				lbl_col = ThemePalette.TEXT_MUTED
			"crit":
				bg = ThemePalette.SIGNAL_RED
				border = ThemePalette.SIGNAL_RED
				glyph_col = Color.WHITE
				lbl_txt = "CRIT"
				lbl_col = Color.WHITE
			"hit":
				bg = ThemePalette.BONE_WHITE
				border = ThemePalette.BONE_WHITE
				glyph_col = ThemePalette.BG_CARBON
				lbl_txt = "HIT"
				lbl_col = ThemePalette.BG_CARBON
			"surge":
				if surge_active:
					bg = Color(0.18, 0.13, 0.04, 0.98)
					border = ThemePalette.SIGNAL_AMBER
					glyph_col = ThemePalette.SIGNAL_AMBER
					lbl_txt = "SRG+"
					lbl_col = ThemePalette.SIGNAL_AMBER
				else:
					bg = Color(0.06, 0.062, 0.068, 0.96)
					border = ThemePalette.LINE_CRISP
					glyph_col = ThemePalette.TEXT_MUTED
					lbl_txt = "SRG"
					lbl_col = ThemePalette.TEXT_FAINT
			"miss":
				bg = Color(0.045, 0.048, 0.054, 0.96)
				border = ThemePalette.LINE_FAINT
				glyph_col = ThemePalette.TEXT_FAINT
				lbl_txt = "MISS"
				lbl_col = ThemePalette.TEXT_FAINT
			"fortify":
				bg = ThemePalette.SIGNAL_CYAN
				border = ThemePalette.SIGNAL_RED
				glyph_col = ThemePalette.BG_CARBON
				lbl_txt = "FRT"
				lbl_col = ThemePalette.BG_CARBON
			"shield":
				bg = ThemePalette.SIGNAL_CYAN
				border = ThemePalette.SIGNAL_CYAN
				glyph_col = ThemePalette.BG_CARBON
				lbl_txt = "SHD"
				lbl_col = ThemePalette.BG_CARBON
			"counter":
				bg = ThemePalette.SIGNAL_RED
				border = ThemePalette.SIGNAL_RED
				glyph_col = Color.WHITE
				lbl_txt = "CTR"
				lbl_col = Color.WHITE
			"blank":
				bg = Color(0.045, 0.048, 0.054, 0.96)
				border = ThemePalette.LINE_FAINT
				glyph_col = ThemePalette.TEXT_FAINT
				lbl_txt = "—"
				lbl_col = ThemePalette.TEXT_FAINT

		c.draw_rect(rect, bg, true)
		if kind == "fortify":
			c.draw_rect(Rect2(rect.size.x * 0.52, 0.0, rect.size.x * 0.48, rect.size.y), ThemePalette.SIGNAL_RED, true)
		c.draw_rect(rect, ThemePalette.SIGNAL_AMBER if is_rerolled else border, false, 2.0 if is_rerolled else 1.0)
		if is_rerolled:
			c.draw_colored_polygon(PackedVector2Array([Vector2(rect.size.x - 6.0, 0.0), Vector2(rect.size.x, 0.0), Vector2(rect.size.x, 6.0)]), ThemePalette.SIGNAL_AMBER)

		# Center of upper vector symbol viewport
		var cx := rect.size.x * 0.5
		var cy := rect.size.y * 0.38
		var r := minf(rect.size.x, rect.size.y) * 0.24

		match kind:
			"crit":
				# 4-point SL24 Tactical Breach Starburst (✦)
				var pts := PackedVector2Array([
					Vector2(cx, cy - r * 1.15), Vector2(cx + r * 0.34, cy - r * 0.34),
					Vector2(cx + r * 1.15, cy), Vector2(cx + r * 0.34, cy + r * 0.34),
					Vector2(cx, cy + r * 1.15), Vector2(cx - r * 0.34, cy + r * 0.34),
					Vector2(cx - r * 1.15, cy), Vector2(cx - r * 0.34, cy - r * 0.34),
				])
				c.draw_colored_polygon(pts, glyph_col)
			"hit":
				# Bold Military Impact Crosshair (✕)
				c.draw_line(Vector2(cx - r * 0.82, cy - r * 0.82), Vector2(cx + r * 0.82, cy + r * 0.82), glyph_col, 2.4)
				c.draw_line(Vector2(cx + r * 0.82, cy - r * 0.82), Vector2(cx - r * 0.82, cy + r * 0.82), glyph_col, 2.4)
			"surge":
				# Sharp Tactical Surge Diamond (◆)
				var dpts := PackedVector2Array([
					Vector2(cx, cy - r), Vector2(cx + r * 0.85, cy),
					Vector2(cx, cy + r), Vector2(cx - r * 0.85, cy),
				])
				if surge_active:
					c.draw_colored_polygon(dpts, glyph_col)
				else:
					c.draw_polyline(PackedVector2Array([dpts[0], dpts[1], dpts[2], dpts[3], dpts[0]]), glyph_col, 1.5)
			"shield":
				var spts := PackedVector2Array([
					Vector2(cx - r * 0.82, cy - r * 0.85), Vector2(cx + r * 0.82, cy - r * 0.85),
					Vector2(cx + r * 0.82, cy + r * 0.05), Vector2(cx, cy + r * 0.98),
					Vector2(cx - r * 0.82, cy + r * 0.05),
				])
				c.draw_colored_polygon(spts, glyph_col)
			"counter":
				# Angular Return-Fire Lightning Bolt (⚡)
				var bpts := PackedVector2Array([
					Vector2(cx + r * 0.25, cy - r * 1.05), Vector2(cx - r * 0.65, cy + r * 0.08),
					Vector2(cx - r * 0.02, cy + r * 0.08), Vector2(cx - r * 0.30, cy + r * 1.05),
					Vector2(cx + r * 0.65, cy - r * 0.12), Vector2(cx + r * 0.05, cy - r * 0.12),
				])
				c.draw_colored_polygon(bpts, glyph_col)
			"fortify":
				var sx := rect.size.x * 0.27
				var bx := rect.size.x * 0.74
				var sr := r * 0.72
				var spts2 := PackedVector2Array([
					Vector2(sx - sr * 0.8, cy - sr * 0.85), Vector2(sx + sr * 0.8, cy - sr * 0.85),
					Vector2(sx + sr * 0.8, cy + sr * 0.05), Vector2(sx, cy + sr * 0.95),
					Vector2(sx - sr * 0.8, cy + sr * 0.05),
				])
				c.draw_colored_polygon(spts2, ThemePalette.BG_CARBON)
				var bpts2 := PackedVector2Array([
					Vector2(bx + sr * 0.25, cy - sr * 1.0), Vector2(bx - sr * 0.60, cy + sr * 0.1),
					Vector2(bx - sr * 0.02, cy + sr * 0.1), Vector2(bx - sr * 0.25, cy + sr * 1.0),
					Vector2(bx + sr * 0.60, cy - sr * 0.12), Vector2(bx + sr * 0.04, cy - sr * 0.12),
				])
				c.draw_colored_polygon(bpts2, ThemePalette.BG_CARBON)
			"unrolled":
				if is_attack_die:
					c.draw_line(Vector2(cx - r * 0.65, cy - r * 0.65), Vector2(cx + r * 0.65, cy + r * 0.65), glyph_col, 1.5)
					c.draw_line(Vector2(cx + r * 0.65, cy - r * 0.65), Vector2(cx - r * 0.65, cy + r * 0.65), glyph_col, 1.5)
				else:
					var spu := PackedVector2Array([
						Vector2(cx - r * 0.70, cy - r * 0.72), Vector2(cx + r * 0.70, cy - r * 0.72),
						Vector2(cx + r * 0.70, cy + r * 0.04), Vector2(cx, cy + r * 0.82),
						Vector2(cx - r * 0.70, cy + r * 0.04), Vector2(cx - r * 0.70, cy - r * 0.72),
					])
					c.draw_polyline(spu, glyph_col, 1.4)
			_:
				c.draw_line(Vector2(cx - r * 0.65, cy), Vector2(cx + r * 0.65, cy), glyph_col, 1.8)

		var fm: Font = ThemePalette.font_mono_bold if ThemePalette.font_mono_bold != null else ThemeDB.fallback_font
		var fsz := 9 if rect.size.x >= 30.0 else 8
		c.draw_string(fm, Vector2(0.0, rect.size.y - 3.5), lbl_txt, HORIZONTAL_ALIGNMENT_CENTER, int(rect.size.x), fsz, lbl_col)
	)
	return c
