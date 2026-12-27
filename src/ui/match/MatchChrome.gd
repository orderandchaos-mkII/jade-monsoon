extends RefCounted

## Shared dimensions keep the board, action panels and hand aligned.
const RIGHT_COL_W := 312
const TOP_BAR_H := 58
const BOT_DOCK_H := 222


static func cover_board(panel: Control, layer: int) -> void:
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel.offset_top = TOP_BAR_H
	panel.offset_bottom = -BOT_DOCK_H
	panel.z_index = layer
	panel.hide()


static func clear(container: Node) -> void:
	# Remove immediately so the layout and tutorial see only current controls.
	for child in container.get_children():
		container.remove_child(child)
		child.queue_free()


static func vertical_rule(col: Color) -> ColorRect:
	var s := ColorRect.new()
	s.custom_minimum_size = Vector2(1, 0)
	s.size_flags_vertical = Control.SIZE_EXPAND_FILL
	s.color = col
	return s


static func add_stat(parent: HBoxContainer, tag: String, val: String, accent: Color, dock := false) -> Label:
	var p := PanelContainer.new()
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.024, 0.034, 0.044, 0.96)
	sb.border_color = ThemePalette.LINE_CRISP
	sb.set_border_width_all(1)
	if dock:
		sb.border_width_left = 2
	else:
		sb.border_width_top = 2
	sb.content_margin_left = 6
	sb.content_margin_right = 6
	sb.content_margin_top = 3
	sb.content_margin_bottom = 3
	p.add_theme_stylebox_override("panel", sb)
	parent.add_child(p)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 0)
	p.add_child(vb)

	var tl := Label.new()
	tl.text = tag
	ThemePalette.style_mono_label(tl, 9, ThemePalette.TEXT_MUTED, true)
	vb.add_child(tl)

	var vl := Label.new()
	vl.text = val
	ThemePalette.style_title_label(vl, 22 if dock else 17, accent)
	vl.remove_theme_color_override("font_shadow_color")
	vb.add_child(vl)
	return vl

static func add_dock_stat(parent: HBoxContainer, tag: String, val: String, accent: Color) -> Label:
	return add_stat(parent, tag, val, accent, true)


static func hp_bar(cur_hp: int, max_hp: int, accent: Color) -> Control:
	var bar := Control.new()
	bar.custom_minimum_size = Vector2(0, 6)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var ratio: float = clampf(float(cur_hp) / maxf(1.0, float(max_hp)), 0.0, 1.0)
	var fill_col: Color = accent if ratio > 0.5 else (ThemePalette.SIGNAL_AMBER if ratio > 0.25 else ThemePalette.SIGNAL_RED)
	bar.draw.connect(func():
		var w := bar.size.x
		var h := bar.size.y
		bar.draw_rect(Rect2(0.0, 0.0, w, h), Color(0.02, 0.03, 0.04, 0.96), true)
		if ratio > 0.0:
			bar.draw_rect(Rect2(0.0, 0.0, maxf(3.0, w * ratio), h), fill_col, true)
		bar.draw_rect(Rect2(0.0, 0.0, w, h), ThemePalette.LINE_CRISP, false, 1.0)
	)
	return bar

static func popup(panel: Control, width: int, accent: Color) -> VBoxContainer:
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel.hide()
	var dim := ColorRect.new()
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.01, 0.02, 0.03, 0.79)
	panel.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel.add_child(center)
	var frame := PanelContainer.new()
	frame.custom_minimum_size.x = width
	var border := ThemePalette.make_panel_style(ThemePalette.BG_CARBON, accent, 1, 0, 22)
	border.border_width_top = 4
	frame.add_theme_stylebox_override("panel", border)
	center.add_child(frame)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 14)
	frame.add_child(body)
	return body


static func action(parent: Container, title: String, accent: Color, handler: Callable) -> Button:
	var button := Button.new()
	button.text = title
	button.custom_minimum_size.y = 38
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ThemePalette.apply_button_theme(button, accent)
	button.add_theme_font_size_override("font_size", 13)
	button.pressed.connect(handler)
	parent.add_child(button)
	return button
