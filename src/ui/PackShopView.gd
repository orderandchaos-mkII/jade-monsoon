class_name PackShopView
extends Control

## Studio-Grade Orbital Drop & Foil-Slice Collectible Pack Unboxing Theater (fits 1280x720+).
## Act I:   Heavyweight 3D-tilting booster pack on center orbital pedestal — drag across the
##          perforated foil seal to physically slice it open 1:1 (or click / press SPACE to quick-rip).
## Act II:  Cards launch out of the torn pouch into a fanned tabletop arc; hovering any face-down
##          card triggers escalating rarity tells (cyan / amber / prismatic tremor + tension hum).
## Act III: Tiered reveal choreography (pentatonic common cascade, noir-brass Rare, spotlight Hero
##          Moment + auto 3D parallax sweep + surprise mid-flip Foil Overload proc for Foil/Epic!).
## Act IV:  Duplicate-to-Scrap energy ribbons, click-to-inspect 3D modal, and zero-friction NEXT DROP.

signal back_requested()

enum StageMode {
	PEDESTAL = 0,
	UNSEALING = 1,
	REVEALING = 2,
	COMPLETE = 3,
}

var _mode: StageMode = StageMode.PEDESTAL
var _selected_pack_id: String = "supply_drop"
var _scrip_lbl: Label
var _scrap_lbl: Label
var _displayed_scrap: int = 0
var _left_panel: PanelContainer
var _theater_panel: PanelContainer
var _stage_area: Control
var _mat_bg: Control
var _spotlight_rect: ColorRect
var _pack_tear: PackTearStage
var _pedestal_caption: Label
var _pedestal_sub: Label
var _bg_vfx_layer: Control
var _card_layer: Control
var _vfx_layer: Control
var _reveal_status: Label
var _action_btn: Button
var _open_free_btn: Button
var _buy_open_btn: Button
var _flash_rect: ColorRect
var _inspect_modal: CardInspectModal
var _pack_btns: Dictionary = {}

var _revealed_widgets: Array[ParallaxCardStage] = []
var _pulled_items: Array = []
var _flip_combo: int = 0
var _flipped_count: int = 0
var _batch_foil_hits: int = 0
var _batch_epic_hits: int = 0
var _batch_scrap_total: int = 0
var _pending_pack_res: Dictionary = {}

# Live Procedural VFX State (100% WebGL2-safe CanvasItem _draw!)
var _time: float = 0.0
var _armed_at: float = 0.30
var _shake_amp: float = 0.0
var _spotlight_target: float = 0.0
var _spotlight_alpha: float = 0.0
var _particles: Array[Dictionary] = []
var _rings: Array[Dictionary] = []
var _pillars: Array[Dictionary] = []
var _scrap_orbs: Array[Dictionary] = []
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build_ui()
	ProfileStore.profile_changed.connect(refresh)
	refresh()
	_enter_pedestal_mode(true)


func _build_ui() -> void:
	# Atmospheric dimmed key art backdrop
	var key_tex := CardDB.get_ui_art("title_keyart")
	if key_tex != null:
		var bg := TextureRect.new()
		bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		bg.texture = key_tex
		bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		bg.modulate = Color(0.16, 0.19, 0.22, 1.0)
		add_child(bg)
	else:
		var bg0 := ColorRect.new()
		bg0.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		bg0.color = ThemePalette.BG_VOID
		add_child(bg0)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 22)
	margin.add_theme_constant_override("margin_right", 22)
	margin.add_theme_constant_override("margin_top", 14)
	margin.add_theme_constant_override("margin_bottom", 16)
	add_child(margin)

	var root_vb := VBoxContainer.new()
	root_vb.add_theme_constant_override("separation", 10)
	margin.add_child(root_vb)

	# Top Telemetry Header Bar
	var top_hb := HBoxContainer.new()
	top_hb.add_theme_constant_override("separation", 14)
	root_vb.add_child(top_hb)

	var back_btn := Button.new()
	back_btn.text = "← HUB"
	ThemePalette.apply_button_theme(back_btn, ThemePalette.TEXT_MUTED)
	back_btn.pressed.connect(func():
		NoirAudio.play_sfx("click")
		back_requested.emit()
	)
	top_hb.add_child(back_btn)

	var hdr_box := GraphicChrome.make_index_header("03", "SUPPLY REQUISITION", "ORBITAL FOIL DROPS", ThemePalette.SIGNAL_VOLT)
	hdr_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_hb.add_child(hdr_box)

	_scrip_lbl = Label.new()
	ThemePalette.style_mono_label(_scrip_lbl, 13, ThemePalette.AMBER, true)
	top_hb.add_child(_scrip_lbl)

	_scrap_lbl = Label.new()
	ThemePalette.style_mono_label(_scrap_lbl, 13, ThemePalette.BIO_TEAL, true)
	top_hb.add_child(_scrap_lbl)

	# Main Split: Left Compact Catalog Rail (258px) | Right Full Unboxing Theater
	var body_hb := HBoxContainer.new()
	body_hb.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body_hb.add_theme_constant_override("separation", 14)
	root_vb.add_child(body_hb)

	# LEFT: Requisition Catalog Rail (dims gracefully during active unboxing!)
	_left_panel = PanelContainer.new()
	_left_panel.custom_minimum_size = Vector2(258, 0)
	var lp_sb := ThemePalette.make_panel_style(ThemePalette.BG_PANEL_GLASS, ThemePalette.LINE_CRISP, 1, 0, 12)
	lp_sb.border_width_top = 3
	lp_sb.border_color = ThemePalette.SIGNAL_AMBER
	_left_panel.add_theme_stylebox_override("panel", lp_sb)
	body_hb.add_child(_left_panel)

	var lvb := VBoxContainer.new()
	lvb.add_theme_constant_override("separation", 7)
	_left_panel.add_child(lvb)

	var cat_hdr := Label.new()
	cat_hdr.text = "REQUISITION MANIFEST"
	ThemePalette.style_expanded_label(cat_hdr, 9, ThemePalette.TEXT_MUTED)
	lvb.add_child(cat_hdr)
	lvb.add_child(GraphicChrome.make_hatch_divider(ThemePalette.SIGNAL_AMBER, 4.0))

	var cat_list := VBoxContainer.new()
	cat_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cat_list.add_theme_constant_override("separation", 5)
	lvb.add_child(cat_list)

	for p in ProfileStore.PACK_CATALOG:
		var pid := str(p["id"])
		var b := Button.new()
		var short_name := str(p["name"]).replace("Monsoon ", "").replace("House ", "").replace(" Dossier", "").replace(" Crate", "").replace(" Pod", "").replace(" Contraband", "").replace(" Telemetry Box", "")
		b.text = "%s  [%d]" % [short_name.to_upper(), int(p["count"])]
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.custom_minimum_size = Vector2(0, 34)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ThemePalette.apply_button_theme(b, Color(str(p["accent"])))
		b.pressed.connect(func():
			NoirAudio.play_sfx("click")
			_selected_pack_id = pid
			_refresh_catalog_highlights()
			if _mode == StageMode.PEDESTAL or _mode == StageMode.COMPLETE:
				_enter_pedestal_mode(true)
		)
		_pack_btns[pid] = b
		cat_list.add_child(b)

	_open_free_btn = Button.new()
	_open_free_btn.text = "RIP FREE DROP"
	_open_free_btn.custom_minimum_size = Vector2(0, 42)
	ThemePalette.apply_solid_cta_button(_open_free_btn, ThemePalette.SIGNAL_VOLT)
	_open_free_btn.pressed.connect(func(): _open_pack("supply_drop", true))
	lvb.add_child(_open_free_btn)

	_buy_open_btn = Button.new()
	_buy_open_btn.text = "RIP PACK (100 SCRIP)"
	_buy_open_btn.custom_minimum_size = Vector2(0, 38)
	ThemePalette.apply_button_theme(_buy_open_btn, ThemePalette.SIGNAL_CYAN)
	_buy_open_btn.pressed.connect(func(): _open_pack(_selected_pack_id, false))
	lvb.add_child(_buy_open_btn)

	# RIGHT: Dedicated Full-Stage Unboxing Theater
	_theater_panel = PanelContainer.new()
	_theater_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_theater_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var tp_sb := ThemePalette.make_panel_style(Color(0.032, 0.044, 0.056, 0.92), ThemePalette.LINE_BRIGHT, 1, 0, 14)
	tp_sb.border_width_top = 2
	tp_sb.border_color = ThemePalette.SIGNAL_VOLT
	_theater_panel.add_theme_stylebox_override("panel", tp_sb)
	body_hb.add_child(_theater_panel)

	var rvb := VBoxContainer.new()
	rvb.add_theme_constant_override("separation", 8)
	_theater_panel.add_child(rvb)

	var rhb := HBoxContainer.new()
	rhb.add_theme_constant_override("separation", 10)
	rvb.add_child(rhb)

	_reveal_status = Label.new()
	_reveal_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_reveal_status.text = "DRAG ACROSS THE FOIL SEAL TO SLICE OPEN — OR CLICK / PRESS SPACE"
	ThemePalette.style_expanded_label(_reveal_status, 10, ThemePalette.BONE_WHITE)
	rhb.add_child(_reveal_status)

	_action_btn = Button.new()
	_action_btn.text = "QUICK SLICE [SPACE]"
	_action_btn.custom_minimum_size = Vector2(184, 32)
	ThemePalette.apply_solid_cta_button(_action_btn, ThemePalette.SIGNAL_VOLT)
	_action_btn.pressed.connect(_on_primary_stage_action)
	rhb.add_child(_action_btn)

	rvb.add_child(GraphicChrome.make_hatch_divider(ThemePalette.SIGNAL_VOLT, 4.0))

	# Free-Positioned Unboxing Stage Area (clipped cleanly inside theater frame!)
	_stage_area = Control.new()
	_stage_area.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stage_area.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_stage_area.clip_contents = true
	_stage_area.resized.connect(_layout_stage_elements)
	rvb.add_child(_stage_area)

	# 1. Tactical Drop-Chamber Reticle Mat Background
	_mat_bg = Control.new()
	_mat_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_mat_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mat_bg.draw.connect(_draw_tactical_mat)
	_stage_area.add_child(_mat_bg)

	# 2. Hero-Moment Spotlight Dimming Vignette
	_spotlight_rect = ColorRect.new()
	_spotlight_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_spotlight_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_spotlight_rect.color = Color(0.01, 0.015, 0.025, 0.0)
	_stage_area.add_child(_spotlight_rect)

	# 2b. Volumetric Feathered Sunpillar Light Pillars (BEHIND pack & cards — never obscures card art!)
	_bg_vfx_layer = Control.new()
	_bg_vfx_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_bg_vfx_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bg_vfx_layer.draw.connect(_draw_bg_vfx_layer)
	_stage_area.add_child(_bg_vfx_layer)

	# 3. Interactive Center Foil Booster Pack (Act I)
	_pack_tear = PackTearStage.new()
	_pack_tear.tear_completed.connect(_on_pack_tear_completed)
	_pack_tear.tear_progress_changed.connect(_on_pack_tear_progress)
	_stage_area.add_child(_pack_tear)

	_pedestal_caption = Label.new()
	_pedestal_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pedestal_caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ThemePalette.style_title_label(_pedestal_caption, 26, ThemePalette.BONE_WHITE)
	_stage_area.add_child(_pedestal_caption)

	_pedestal_sub = Label.new()
	_pedestal_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pedestal_sub.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ThemePalette.style_mono_label(_pedestal_sub, 11, ThemePalette.TEXT_MUTED)
	_stage_area.add_child(_pedestal_sub)

	# 4. Fanned Arc Card Reveal Layer (Act II & III)
	_card_layer = Control.new()
	_card_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_card_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card_layer.clip_contents = false
	_stage_area.add_child(_card_layer)

	# 5. Live Volumetric Light Pillars, Shockwave Rings, Sparks & Scrap Ribbons Overlay
	_vfx_layer = Control.new()
	_vfx_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_vfx_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_vfx_layer.z_index = 40
	_vfx_layer.draw.connect(_draw_vfx_layer)
	_stage_area.add_child(_vfx_layer)

	var tip := Label.new()
	tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tip.text = "HOVER FACE-DOWN CARDS FOR RARITY TELLS  ·  CLICK OR SWIPE TO FLIP  ·  CLICK REVEALED CARD FOR 3D FOIL INSPECT"
	ThemePalette.style_mono_label(tip, 10, ThemePalette.TEXT_MUTED)
	rvb.add_child(tip)

	# Fullscreen Tear / Foil Overload Flash Overlay
	_flash_rect = ColorRect.new()
	_flash_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_flash_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_flash_rect.color = Color(1.0, 0.94, 0.78, 0.0)
	add_child(_flash_rect)

	var chrome := GraphicChrome.new()
	chrome.accent_color = ThemePalette.SIGNAL_VOLT
	chrome.show_bottom_ruler = true
	chrome.sector_code = "REQ.CHAMBER // DROP_09"
	add_child(chrome)

	_inspect_modal = CardInspectModal.new()
	add_child(_inspect_modal)


func _unhandled_input(event: InputEvent) -> void:
	if _time < _armed_at:
		return
	if _inspect_modal != null and _inspect_modal.visible:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_SPACE or event.keycode == KEY_ENTER:
			_on_primary_stage_action()
			get_viewport().set_input_as_handled()


func refresh() -> void:
	ProfileStore.ensure_loaded()
	_scrip_lbl.text = "SCRIP: %d" % int(ProfileStore.data.get("scrip", 0))
	var actual_scrap := int(ProfileStore.data.get("scrap", 0))
	if _scrap_orbs.is_empty():
		_displayed_scrap = actual_scrap
	_scrap_lbl.text = "SCRAP: %d" % _displayed_scrap
	var unop: int = ProfileStore.data.get("unopened_packs", []).size()
	_open_free_btn.visible = unop > 0
	_open_free_btn.text = "RIP FREE DROP  (%d LEFT)" % unop
	var info := ProfileStore.get_pack_info(_selected_pack_id)
	_buy_open_btn.text = "RIP PACK  (%d SCRIP)" % int(info["price"])
	_refresh_catalog_highlights()
	if _mode == StageMode.PEDESTAL:
		_update_pedestal_copy()


func _refresh_catalog_highlights() -> void:
	for p in ProfileStore.PACK_CATALOG:
		var pid := str(p["id"])
		if not _pack_btns.has(pid):
			continue
		var btn: Button = _pack_btns[pid]
		var col := Color(str(p["accent"]))
		if pid == _selected_pack_id:
			ThemePalette.apply_solid_cta_button(btn, col)
		else:
			ThemePalette.apply_button_theme(btn, col)


func _enter_pedestal_mode(play_drop_in: bool = true) -> void:
	_mode = StageMode.PEDESTAL
	_pending_pack_res = {}
	_clear_revealed_cards()
	_spotlight_target = 0.0
	_set_rail_dimmed(false)

	var info := ProfileStore.get_pack_info(_selected_pack_id)
	var tex_name := "pack_supply" if _selected_pack_id == "supply_drop" else "pack_dossier"
	_pack_tear.setup_pack(CardDB.get_ui_art(tex_name), Color(str(info["accent"])), 1, false)
	if not play_drop_in:
		_pack_tear.reset_state(false)
	_pedestal_caption.visible = true
	_pedestal_caption.modulate.a = 1.0
	_pedestal_sub.visible = true
	_pedestal_sub.modulate.a = 1.0
	_update_pedestal_copy()
	_reveal_status.text = "DRAG ACROSS THE FOIL SEAL TO SLICE OPEN  —  OR CLICK PACK / PRESS SPACE"
	_action_btn.visible = true
	_action_btn.text = "SLICE SEAL [SPACE]"
	ThemePalette.apply_solid_cta_button(_action_btn, ThemePalette.SIGNAL_VOLT)
	call_deferred("_layout_stage_elements")


func _update_pedestal_copy() -> void:
	var info := ProfileStore.get_pack_info(_selected_pack_id)
	_pedestal_caption.text = str(info["name"]).to_upper()
	var unop: int = ProfileStore.data.get("unopened_packs", []).size()
	var cost_note := "FREE WELCOME DROP (%d AVAILABLE)" % unop if (_selected_pack_id == "supply_drop" and unop > 0) else "%d SCRIP" % int(info["price"])
	_pedestal_sub.text = "%s  //  %s" % [str(info["subtitle"]).to_upper(), cost_note]


func _on_primary_stage_action() -> void:
	match _mode:
		StageMode.PEDESTAL:
			var unop: int = ProfileStore.data.get("unopened_packs", []).size()
			var use_free := (_selected_pack_id == "supply_drop" and unop > 0)
			_open_pack(_selected_pack_id, use_free)
		StageMode.REVEALING:
			_flip_all_cards()
		StageMode.COMPLETE:
			_enter_pedestal_mode(true)


func _open_pack(pack_id: String, use_unopened: bool, already_torn: bool = false) -> void:
	# Guard against double-triggering while unsealing
	if _mode == StageMode.UNSEALING and not already_torn:
		return

	_selected_pack_id = pack_id
	var prev_scrap := int(ProfileStore.data.get("scrap", 0))
	var res := ProfileStore.buy_and_open_pack(pack_id, use_unopened)
	if not res["ok"]:
		NoirAudio.play_sfx("error")
		_reveal_status.text = "REQUISITION DENIED: " + str(res.get("error", "")).to_upper()
		if already_torn:
			_enter_pedestal_mode(false)
		return

	# Hold visual scrap counter at pre-open amount so duplicate ribbons tick it up live!
	_displayed_scrap = prev_scrap
	_scrap_lbl.text = "SCRAP: %d" % _displayed_scrap
	_pending_pack_res = res
	_mode = StageMode.UNSEALING
	_set_rail_dimmed(true)
	_pedestal_caption.visible = false
	_pedestal_sub.visible = false
	_action_btn.visible = false
	_clear_revealed_cards()

	# Inspect highest tier strictly for pack-rip burst color (never spoiled in header text!)
	var max_tier := 0
	var has_foil := false
	for item in res["pulled"]:
		var r := str(item["card"].get("rarity", "common"))
		if bool(item.get("is_foil", false)):
			has_foil = true
			max_tier = 3
		elif r == "epic":
			max_tier = maxi(max_tier, 3)
		elif r == "rare":
			max_tier = maxi(max_tier, 2)
		elif r == "uncommon":
			max_tier = maxi(max_tier, 1)

	var info := ProfileStore.get_pack_info(pack_id)
	var tex_name := "pack_supply" if pack_id == "supply_drop" else "pack_dossier"

	if DisplayServer.get_name() == "headless":
		_deal_pending_pack_cards()
		return

	if already_torn:
		# User already physically sliced the center pack open — burst straight into the card deal!
		_spawn_pack_burst_vfx(max_tier, has_foil, Color(str(info["accent"])))
		var tw := create_tween()
		tw.tween_interval(0.18)
		tw.tween_callback(_deal_pending_pack_cards)
	else:
		# Triggered from left rail button or SPACE -> run crisp 0.36s auto-slice on center pack!
		_pack_tear.setup_pack(CardDB.get_ui_art(tex_name), Color(str(info["accent"])), max_tier, has_foil)
		_pack_tear.reset_state(false)
		_layout_stage_elements()
		_pack_tear.trigger_auto_slice()


func _on_pack_tear_progress(_progress: float, _cut_global_pos: Vector2) -> void:
	if _mode == StageMode.PEDESTAL:
		_pedestal_caption.modulate.a = clampf(1.0 - _progress * 2.5, 0.0, 1.0)
		_pedestal_sub.modulate.a = clampf(1.0 - _progress * 2.5, 0.0, 1.0)


func _on_pack_tear_completed() -> void:
	if _mode == StageMode.PEDESTAL:
		# Manual drag-slice completed by player! Execute honest pack roll & burst!
		var unop: int = ProfileStore.data.get("unopened_packs", []).size()
		var use_free := (_selected_pack_id == "supply_drop" and unop > 0)
		_open_pack(_selected_pack_id, use_free, true)
	elif _mode == StageMode.UNSEALING and not _pending_pack_res.is_empty():
		var max_tier := 0
		var has_foil := false
		for item in _pending_pack_res["pulled"]:
			var r := str(item["card"].get("rarity", "common"))
			if bool(item.get("is_foil", false)) or r == "epic":
				max_tier = 3
				has_foil = has_foil or bool(item.get("is_foil", false))
			elif r == "rare":
				max_tier = maxi(max_tier, 2)
		var info := ProfileStore.get_pack_info(_selected_pack_id)
		_spawn_pack_burst_vfx(max_tier, has_foil, Color(str(info["accent"])))
		var tw := create_tween()
		tw.tween_interval(0.18)
		tw.tween_callback(_deal_pending_pack_cards)


func _spawn_pack_burst_vfx(max_tier: int, has_foil: bool, pack_accent: Color) -> void:
	var center := _stage_area.size * 0.5
	var burst_col := Color("#FF79F2") if (has_foil or max_tier >= 3) else (ThemePalette.SIGNAL_AMBER if max_tier >= 2 else pack_accent)
	_trigger_flash(burst_col, 0.42 if max_tier >= 3 else 0.28, 0.34)
	_shake_amp = maxf(_shake_amp, 9.0 if max_tier >= 3 else 5.5)

	# Vertical volumetric light shaft erupting from torn foil pouch!
	_pillars.append({
		"x": center.x,
		"width": 160.0 if max_tier >= 3 else 110.0,
		"col": burst_col,
		"prismatic": has_foil or max_tier >= 3,
		"life": 0.72,
		"max_life": 0.72,
	})
	_rings.append({
		"pos": center + Vector2(0, -40),
		"radius": 24.0,
		"max_radius": 290.0 if max_tier >= 3 else 210.0,
		"col": burst_col,
		"life": 0.48,
		"max_life": 0.48,
	})
	_spawn_burst_particles(center + Vector2(0, -48), 38 if max_tier >= 3 else 22, burst_col, has_foil or max_tier >= 3)


func _deal_pending_pack_cards() -> void:
	if _pending_pack_res.is_empty():
		return
	var res := _pending_pack_res
	_pending_pack_res = {}
	_pulled_items = res["pulled"]
	_mode = StageMode.REVEALING
	_flip_combo = 0
	_flipped_count = 0
	_batch_foil_hits = 0
	_batch_epic_hits = 0
	_batch_scrap_total = 0

	# Zero text spoilers before player flips!
	_reveal_status.text = "CRATE UNSEALED [%s]  //  HOVER TO SCAN · CLICK OR SWIPE CARDS TO DECRYPT" % str(res["pack"]["name"]).to_upper()
	_action_btn.visible = true
	_action_btn.text = "REVEAL ALL [SPACE]"
	ThemePalette.apply_solid_cta_button(_action_btn, ThemePalette.SIGNAL_VOLT)

	_clear_revealed_cards()

	# Pick at most ONE foil pull in this pack to trigger the surprise Mid-Flip Foil Overload Proc!
	var upgrade_idx := -1
	for fi in range(_pulled_items.size()):
		if bool(_pulled_items[fi].get("is_foil", false)) and _rng.randf() < 0.40:
			upgrade_idx = fi
			break

	var n := _pulled_items.size()
	var origin := _stage_area.size * 0.5
	var targets := _compute_arc_layout(n)

	for i in range(n):
		var item: Dictionary = _pulled_items[i]
		var card: Dictionary = item["card"]
		var is_f := bool(item.get("is_foil", false))
		var rarity := str(card.get("rarity", "common"))
		var badge := ""
		if int(item["salvaged_scrap"]) > 0:
			badge = "+%d SCRAP" % int(item["salvaged_scrap"])
		elif is_f and rarity == "epic":
			badge = "✦ PRISMATIC!"
		elif is_f:
			badge = "★ HOLO FOIL!"
		elif bool(item["is_new"]):
			badge = "NEW"

		var stage := ParallaxCardStage.new()
		stage.pack_reveal_mode = true
		stage.dramatic_upgrade = (i == upgrade_idx)
		stage.setup(card, i, badge, is_f, false, true, Vector2(150, 225), Vector2(12, 14))
		stage.pivot_offset = stage.custom_minimum_size * 0.5
		stage.z_index = 2 + i

		var cap_item := item
		stage.card_clicked.connect(func(cd, _idx):
			if stage.face_down:
				if not stage.is_flipping():
					var c_idx := _flip_combo
					_flip_combo += 1
					stage.flip_face_up_tiered(c_idx)
			else:
				_inspect_modal.show_card(cd, is_f, true)
		)
		stage.card_inspect_requested.connect(func(cd, fl): _inspect_modal.show_card(cd, fl, true))
		stage.reveal_apex.connect(func(st, cd, fl, rar, did_upg): _on_card_reveal_apex(st, cd, fl, rar, did_upg, cap_item))
		stage.reveal_finished.connect(_on_card_reveal_finished)

		_card_layer.add_child(stage)
		_revealed_widgets.append(stage)

		var tgt: Dictionary = targets[i]
		var tgt_pos: Vector2 = tgt["pos"]
		var tgt_rot: float = float(tgt["rot"])

		if DisplayServer.get_name() == "headless":
			stage.position = tgt_pos
			stage.rotation = tgt_rot
			stage.scale = Vector2.ONE
		else:
			stage.position = origin - stage.custom_minimum_size * 0.5 + Vector2(0, 18)
			stage.rotation = 0.0
			stage.scale = Vector2(0.32, 0.32)
			stage.modulate.a = 0.0
			var tw := create_tween()
			tw.tween_interval(float(i) * 0.085)
			tw.tween_callback(func(): NoirAudio.play_sfx("card_deal", 0.94 + float(i) * 0.04, -2.5))
			tw.set_parallel(true)
			tw.tween_property(stage, "position", tgt_pos, 0.34).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			tw.tween_property(stage, "rotation", tgt_rot, 0.34).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
			tw.tween_property(stage, "scale", Vector2.ONE, 0.32).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			tw.tween_property(stage, "modulate:a", 1.0, 0.14)


func _on_card_reveal_apex(stage: ParallaxCardStage, _card: Dictionary, is_f: bool, rarity: String, did_upgrade: bool, item: Dictionary) -> void:
	var center := stage.position + stage.custom_minimum_size * 0.5
	var tier := stage.get_reveal_tier()

	if is_f:
		_batch_foil_hits += 1
	if rarity == "epic":
		_batch_epic_hits += 1
	var scrap_gain := int(item.get("salvaged_scrap", 0))
	_batch_scrap_total += scrap_gain

	if DisplayServer.get_name() == "headless":
		_displayed_scrap = int(ProfileStore.data.get("scrap", 0))
		_scrap_lbl.text = "SCRAP: %d" % _displayed_scrap
		return

	if tier >= 3:
		# HERO MOMENT: Spotlight vignette dim + Sunpillar vertical beam + dual shockwave + heavy shake!
		var pcol := Color("#FF72EE") if (is_f and rarity == "epic") else (ThemePalette.SIGNAL_VOLT if did_upgrade else Color("#F5C35B"))
		_shake_amp = maxf(_shake_amp, 12.0 if did_upgrade else 9.5)
		_trigger_flash(pcol, 0.44 if did_upgrade else 0.30, 0.42)
		_spotlight_target = 0.56
		var sp_tw := create_tween()
		sp_tw.tween_interval(0.95)
		sp_tw.tween_callback(func(): _spotlight_target = 0.0)

		_pillars.append({
			"x": center.x,
			"width": 146.0 if did_upgrade else 124.0,
			"col": pcol,
			"prismatic": true,
			"life": 1.25,
			"max_life": 1.25,
		})
		_rings.append({
			"pos": center,
			"radius": 18.0,
			"max_radius": 235.0,
			"col": pcol,
			"life": 0.56,
			"max_life": 0.56,
		})
		_rings.append({
			"pos": center,
			"radius": 8.0,
			"max_radius": 150.0,
			"col": Color(1.0, 0.99, 0.92),
			"life": 0.36,
			"max_life": 0.36,
		})
		_spawn_burst_particles(center, 48 if did_upgrade else 36, pcol, true)
		if did_upgrade:
			_reveal_status.text = "⚡ FOIL OVERLOAD DETECTED — SIGNAL SURGED TO ★ SUNPILLAR HOLO FOIL!"
	elif tier == 2:
		# Warm Amber Rare shockwave + subtle beam
		_shake_amp = maxf(_shake_amp, 4.0)
		_pillars.append({
			"x": center.x,
			"width": 84.0,
			"col": ThemePalette.SIGNAL_AMBER,
			"prismatic": false,
			"life": 0.65,
			"max_life": 0.65,
		})
		_rings.append({
			"pos": center,
			"radius": 16.0,
			"max_radius": 145.0,
			"col": ThemePalette.SIGNAL_AMBER,
			"life": 0.40,
			"max_life": 0.40,
		})
		_spawn_burst_particles(center, 18, ThemePalette.SIGNAL_AMBER, false)
	elif tier == 1:
		_rings.append({
			"pos": center,
			"radius": 14.0,
			"max_radius": 100.0,
			"col": ThemePalette.SIGNAL_CYAN,
			"life": 0.30,
			"max_life": 0.30,
		})
		_spawn_burst_particles(center, 9, ThemePalette.SIGNAL_CYAN, false)
	else:
		_spawn_burst_particles(center, 5, ThemePalette.BONE_WHITE, false)

	# Launch Duplicate -> Scrap telemetry energy orbs toward the top-right Scrap counter!
	if scrap_gain > 0:
		var dst_local := Vector2(_stage_area.size.x - 42.0, -42.0)
		var orb_cnt := clampi(scrap_gain / 10, 2, 6)
		var per_orb := int(ceil(float(scrap_gain) / float(orb_cnt)))
		var remaining := scrap_gain
		for oi in range(orb_cnt):
			var amt := mini(per_orb, remaining)
			remaining -= amt
			if amt <= 0:
				continue
			_scrap_orbs.append({
				"p0": center + Vector2(_rng.randf_range(-18, 18), _rng.randf_range(-18, 18)),
				"ctrl": Vector2(lerpf(center.x, dst_local.x, 0.45) + _rng.randf_range(-60, 60), minf(center.y, dst_local.y) - 90.0),
				"p2": dst_local,
				"t": -float(oi) * 0.06,
				"dur": 0.56,
				"amount": amt,
			})


func _on_card_reveal_finished(_stage: ParallaxCardStage) -> void:
	_flipped_count += 1
	if _flipped_count >= _revealed_widgets.size() and _mode == StageMode.REVEALING:
		_mode = StageMode.COMPLETE
		_set_rail_dimmed(false)
		var parts: Array[String] = ["%d CARDS ARCHIVED" % _revealed_widgets.size()]
		if _batch_foil_hits > 0:
			parts.append("★ %d HOLO FOIL%s" % [_batch_foil_hits, "S" if _batch_foil_hits > 1 else ""])
		if _batch_epic_hits > 0:
			parts.append("✦ %d EPIC%s" % [_batch_epic_hits, "S" if _batch_epic_hits > 1 else ""])
		if _batch_scrap_total > 0:
			parts.append("+%d SCRAP" % _batch_scrap_total)
		_reveal_status.text = "  ·  ".join(parts)

		var unop: int = ProfileStore.data.get("unopened_packs", []).size()
		_action_btn.visible = true
		if unop > 0:
			_action_btn.text = "NEXT FREE DROP (%d) ▶" % unop
			ThemePalette.apply_solid_cta_button(_action_btn, ThemePalette.SIGNAL_VOLT)
		else:
			var info := ProfileStore.get_pack_info(_selected_pack_id)
			_action_btn.text = "NEXT PACK (%d SCRIP) ▶" % int(info["price"])
			ThemePalette.apply_button_theme(_action_btn, ThemePalette.SIGNAL_CYAN)


func _flip_all_cards() -> void:
	if _mode != StageMode.REVEALING:
		return
	_action_btn.visible = false
	var delay := 0.0
	for i in range(_revealed_widgets.size()):
		var cw := _revealed_widgets[i]
		if cw.face_down and not cw.is_flipping():
			if DisplayServer.get_name() == "headless":
				cw.flip_face_up_tiered(i)
			else:
				var c_idx := _flip_combo
				_flip_combo += 1
				var tw := create_tween()
				tw.tween_interval(delay)
				tw.tween_callback(func():
					if is_instance_valid(cw) and cw.face_down:
						cw.flip_face_up_tiered(c_idx)
				)
				# Smart pacing: brisk 0.11s cascade across Commons/Uncommons, savor pause on Rare/Epic/Foil!
				var tier := cw.get_reveal_tier()
				delay += 0.56 if tier >= 3 else (0.26 if tier == 2 else 0.11)


func _compute_arc_layout(count: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var st_w := maxf(760.0, _stage_area.size.x)
	var st_h := maxf(360.0, _stage_area.size.y)
	var card_w := 174.0
	var card_h := 253.0
	var max_step := (st_w - card_w - 24.0) / float(maxi(1, count - 1)) if count > 1 else 0.0
	var step := minf(182.0, maxf(138.0, max_step))
	var total_w := card_w + step * float(maxi(0, count - 1))
	var start_x := (st_w - total_w) * 0.5
	var base_y := (st_h - card_h) * 0.5 - 6.0
	var mid := float(count - 1) * 0.5

	for i in range(count):
		var norm := (float(i) - mid) / maxf(1.0, mid) if count > 1 else 0.0
		var arc_y := (norm * norm) * 24.0
		var rot := deg_to_rad(norm * 3.8)
		out.append({
			"pos": Vector2(start_x + float(i) * step, base_y + arc_y),
			"rot": rot,
		})
	return out


func _layout_stage_elements() -> void:
	if _stage_area == null:
		return
	var st := _stage_area.size
	if st.x < 40.0 or st.y < 40.0:
		return
	if _pack_tear != null:
		var ps := _pack_tear.custom_minimum_size
		_pack_tear.position = Vector2((st.x - ps.x) * 0.5, (st.y - ps.y) * 0.5 - 22.0)
	if _pedestal_caption != null:
		_pedestal_caption.position = Vector2(20.0, st.y * 0.5 + 172.0)
		_pedestal_caption.size = Vector2(st.x - 40.0, 32.0)
	if _pedestal_sub != null:
		_pedestal_sub.position = Vector2(20.0, st.y * 0.5 + 204.0)
		_pedestal_sub.size = Vector2(st.x - 40.0, 22.0)
	if not _revealed_widgets.is_empty():
		var targets := _compute_arc_layout(_revealed_widgets.size())
		for i in range(_revealed_widgets.size()):
			if i < targets.size() and is_instance_valid(_revealed_widgets[i]):
				_revealed_widgets[i].position = targets[i]["pos"]
				_revealed_widgets[i].rotation = float(targets[i]["rot"])
	if _mat_bg != null:
		_mat_bg.queue_redraw()


func _clear_revealed_cards() -> void:
	for ch in _card_layer.get_children():
		ch.queue_free()
	_revealed_widgets.clear()


func _set_rail_dimmed(dimmed: bool) -> void:
	if _left_panel == null:
		return
	if DisplayServer.get_name() == "headless":
		_left_panel.modulate.a = 0.34 if dimmed else 1.0
		return
	var tw := create_tween()
	tw.tween_property(_left_panel, "modulate:a", 0.34 if dimmed else 1.0, 0.25)


func _trigger_flash(col: Color, peak_alpha: float, duration: float) -> void:
	if _flash_rect == null or DisplayServer.get_name() == "headless":
		return
	_flash_rect.color = Color(col.r, col.g, col.b, peak_alpha)
	var tw := create_tween()
	tw.tween_property(_flash_rect, "color:a", 0.0, duration).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


func _spawn_burst_particles(origin: Vector2, count: int, base_col: Color, prismatic: bool) -> void:
	for _i in range(count):
		var ang := _rng.randf_range(0.0, TAU)
		var spd := _rng.randf_range(75.0, 390.0 if prismatic else 240.0)
		var col := Color.from_hsv(_rng.randf(), 0.78, 1.0) if (prismatic and _rng.randf() < 0.72) else (base_col if _rng.randf() < 0.75 else Color("#FFF8E0"))
		var ml := _rng.randf_range(0.32, 0.85 if prismatic else 0.56)
		_particles.append({
			"pos": origin + Vector2(_rng.randf_range(-10, 10), _rng.randf_range(-12, 12)),
			"vel": Vector2(cos(ang) * spd, sin(ang) * spd - (45.0 if prismatic else 20.0)),
			"life": ml,
			"max_life": ml,
			"size": _rng.randf_range(2.0, 4.6 if prismatic else 3.2),
			"col": col,
		})


func _process(delta: float) -> void:
	var dt := minf(delta, 0.033)
	_time += dt

	# Smooth spotlight dim behind Hero-Moment reveals
	_spotlight_alpha = lerpf(_spotlight_alpha, _spotlight_target, minf(1.0, dt * 8.0))
	if _spotlight_rect != null:
		_spotlight_rect.color.a = _spotlight_alpha

	# Trauma micro screen-shake strictly on inner stage layers (never fights VBoxContainer layout!)
	if _shake_amp > 0.08:
		_shake_amp = maxf(0.0, _shake_amp - dt * 28.0)
		var off := Vector2(_rng.randf_range(-_shake_amp, _shake_amp), _rng.randf_range(-_shake_amp * 0.7, _shake_amp * 0.7))
		if _card_layer != null:
			_card_layer.position = off
		if _mat_bg != null:
			_mat_bg.position = off * 0.5
		if _vfx_layer != null:
			_vfx_layer.position = off
	elif _card_layer != null and _card_layer.position != Vector2.ZERO:
		_card_layer.position = Vector2.ZERO
		if _mat_bg != null:
			_mat_bg.position = Vector2.ZERO
		if _vfx_layer != null:
			_vfx_layer.position = Vector2.ZERO

	var need_vfx_draw := false

	# Update radial particles
	if not _particles.is_empty():
		need_vfx_draw = true
		var kept_p: Array[Dictionary] = []
		for p in _particles:
			p["life"] = float(p["life"]) - dt
			if float(p["life"]) > 0.0:
				var v: Vector2 = p["vel"]
				v *= (1.0 - dt * 2.2)
				v.y += 140.0 * dt
				p["vel"] = v
				p["pos"] = Vector2(p["pos"]) + v * dt
				kept_p.append(p)
		_particles = kept_p

	# Update expanding shockwave rings
	if not _rings.is_empty():
		need_vfx_draw = true
		var kept_r: Array[Dictionary] = []
		for r in _rings:
			r["life"] = float(r["life"]) - dt
			if float(r["life"]) > 0.0:
				var u := 1.0 - clampf(float(r["life"]) / float(r["max_life"]), 0.0, 1.0)
				r["radius"] = lerpf(16.0, float(r["max_radius"]), 1.0 - pow(1.0 - u, 3.0))
				kept_r.append(r)
		_rings = kept_r

	# Update vertical volumetric light pillars
	if not _pillars.is_empty():
		need_vfx_draw = true
		var kept_l: Array[Dictionary] = []
		for l in _pillars:
			l["life"] = float(l["life"]) - dt
			if float(l["life"]) > 0.0:
				kept_l.append(l)
		_pillars = kept_l

	# Update Duplicate -> Scrap energy ribbons flying to Scrap counter
	if not _scrap_orbs.is_empty():
		need_vfx_draw = true
		var kept_o: Array[Dictionary] = []
		for o in _scrap_orbs:
			o["t"] = float(o["t"]) + dt
			var u := float(o["t"]) / float(o["dur"])
			if u >= 1.0:
				_displayed_scrap = mini(int(ProfileStore.data.get("scrap", 0)), _displayed_scrap + int(o["amount"]))
				_scrap_lbl.text = "SCRAP: %d" % _displayed_scrap
				NoirAudio.play_sfx("scrap_tick", randf_range(0.95, 1.15), -3.0)
			else:
				kept_o.append(o)
		_scrap_orbs = kept_o
		if _scrap_orbs.is_empty():
			_displayed_scrap = int(ProfileStore.data.get("scrap", 0))
			_scrap_lbl.text = "SCRAP: %d" % _displayed_scrap

	if need_vfx_draw:
		if _bg_vfx_layer != null:
			_bg_vfx_layer.queue_redraw()
		if _vfx_layer != null:
			_vfx_layer.queue_redraw()
	elif _particles.is_empty() and _rings.is_empty() and _pillars.is_empty() and _scrap_orbs.is_empty():
		if _bg_vfx_layer != null:
			_bg_vfx_layer.queue_redraw()
		if _vfx_layer != null:
			_vfx_layer.queue_redraw()


func _draw_tactical_mat() -> void:
	var c := _mat_bg
	var sz := c.size
	var cx := sz.x * 0.5
	var cy := sz.y * 0.5

	# Subtle tactical calibration grid lines
	var grid_col := Color(0.18, 0.25, 0.30, 0.16)
	var step := 48.0
	var gx := fmod(cx, step)
	while gx < sz.x:
		c.draw_line(Vector2(gx, 0), Vector2(gx, sz.y), grid_col, 1.0)
		gx += step
	var gy := fmod(cy, step)
	while gy < sz.y:
		c.draw_line(Vector2(0, gy), Vector2(sz.x, gy), grid_col, 1.0)
		gy += step

	# Orbital Drop Target Reticle at center of table
	var r_outer := minf(sz.x, sz.y) * 0.41
	var r_inner := r_outer * 0.68
	c.draw_arc(Vector2(cx, cy), r_outer, 0.0, TAU, 72, ThemePalette.SIGNAL_VOLT * Color(1, 1, 1, 0.14), 1.2)
	c.draw_arc(Vector2(cx, cy), r_inner, 0.0, TAU, 56, ThemePalette.SIGNAL_CYAN * Color(1, 1, 1, 0.12), 1.0)
	# Crosshair tick marks
	c.draw_line(Vector2(cx - r_outer - 18, cy), Vector2(cx - r_outer + 10, cy), ThemePalette.SIGNAL_VOLT * Color(1, 1, 1, 0.28), 1.5)
	c.draw_line(Vector2(cx + r_outer - 10, cy), Vector2(cx + r_outer + 18, cy), ThemePalette.SIGNAL_VOLT * Color(1, 1, 1, 0.28), 1.5)
	c.draw_line(Vector2(cx, cy - r_outer - 14), Vector2(cx, cy - r_outer + 10), ThemePalette.SIGNAL_VOLT * Color(1, 1, 1, 0.28), 1.5)
	c.draw_line(Vector2(cx, cy + r_outer - 10), Vector2(cx, cy + r_outer + 14), ThemePalette.SIGNAL_VOLT * Color(1, 1, 1, 0.28), 1.5)


func _draw_bg_vfx_layer() -> void:
	var c := _bg_vfx_layer
	var h := c.size.y

	# Silky 14-Band Gaussian-Feathered Volumetric Sunpillar Light Pillars (drawn BEHIND cards!)
	for l in _pillars:
		var ratio := clampf(float(l["life"]) / float(l["max_life"]), 0.0, 1.0)
		var env := sin(PI * minf(1.0, (1.0 - ratio) * 4.5)) if ratio > 0.78 else ratio
		var x := float(l["x"])
		var max_w := float(l["width"]) * (1.25 + 0.35 * ratio)
		var is_prism := bool(l["prismatic"])
		var base_col: Color = Color.from_hsv(fmod(_time * 0.55 + x * 0.0018, 1.0), 0.72, 1.0) if is_prism else Color(l["col"])

		var steps := 14
		for s in range(steps):
			var u := float(s) / float(steps - 1) # 0 = wide soft outer halo, 1 = bright warm core
			var bw := lerpf(max_w * 1.45, max_w * 0.14, u)
			var gauss := exp(-pow((1.0 - u) * 2.1, 2.0))
			var band_col := base_col
			if is_prism:
				band_col = Color.from_hsv(fmod(_time * 0.55 + u * 0.28, 1.0), lerpf(0.82, 0.30, u), 1.0)
			else:
				band_col = base_col.lerp(Color(1.0, 0.97, 0.88), u * 0.65)
			c.draw_rect(Rect2(x - bw * 0.5, 0.0, bw, h), band_col * Color(1, 1, 1, (0.022 + 0.055 * gauss) * env), true)


func _draw_vfx_layer() -> void:
	var c := _vfx_layer

	# 1. Crisp Expanding Shockwave Rings & Delicate Geometric Diamond Reticles
	for r in _rings:
		var ratio := clampf(float(r["life"]) / float(r["max_life"]), 0.0, 1.0)
		var pos: Vector2 = r["pos"]
		var rad := float(r["radius"])
		var col: Color = r["col"]
		c.draw_arc(pos, rad, 0.0, TAU, 56, col * Color(1, 1, 1, ratio * 0.78), 1.8 * ratio + 0.6)
		var d := rad * 0.68
		var pts := PackedVector2Array([pos + Vector2(0, -d), pos + Vector2(d, 0), pos + Vector2(0, d), pos + Vector2(-d, 0), pos + Vector2(0, -d)])
		c.draw_polyline(pts, col * Color(1, 1, 1, ratio * 0.35), 1.1)

	# 3. Velocity-Damped Sparks & Embers
	for p in _particles:
		var ratio := clampf(float(p["life"]) / float(p["max_life"]), 0.0, 1.0)
		var pos: Vector2 = p["pos"]
		var vel: Vector2 = p["vel"]
		var col: Color = p["col"]
		var sz := float(p["size"]) * (0.45 + 0.55 * ratio)
		var spd := vel.length()
		if spd > 25.0:
			var tail := pos - vel.normalized() * minf(22.0, spd * 0.045)
			c.draw_line(tail, pos, col * Color(1, 1, 1, ratio * 0.85), sz * 0.85)
		c.draw_circle(pos, sz, col * Color(1, 1, 1, ratio))
		c.draw_circle(pos, sz * 0.45, Color(1.0, 1.0, 0.96, ratio * 0.9))

	# 4. Duplicate -> Scrap Telemetry Orbs (Quadratic Bezier Arc!)
	for o in _scrap_orbs:
		var t_raw := float(o["t"])
		if t_raw < 0.0:
			continue
		var u := clampf(t_raw / float(o["dur"]), 0.0, 1.0)
		var p0: Vector2 = o["p0"]
		var ctrl: Vector2 = o["ctrl"]
		var p2: Vector2 = o["p2"]
		var pos := p0.lerp(ctrl, u).lerp(ctrl.lerp(p2, u), u)
		var prev_u := maxf(0.0, u - 0.08)
		var prev_pos := p0.lerp(ctrl, prev_u).lerp(ctrl.lerp(p2, prev_u), prev_u)
		c.draw_line(prev_pos, pos, ThemePalette.BIO_TEAL * Color(1, 1, 1, 0.85), 3.0)
		c.draw_circle(pos, 4.5, ThemePalette.SIGNAL_VOLT)
		c.draw_circle(pos, 2.2, Color.WHITE)
