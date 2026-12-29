extends Node

## High-Contrast Graphic-Realism Tactical Graphic Design System.
## Typeface Pairing (100% SIL OFL 1.1 embedded fonts in res://assets/fonts/):
##   - DINish (Condensed Black/Bold, Regular Bold, Expanded Heavy/Bold):
##       Monumental poster headlines, brutalist tabular numerals, industrial extended headers
##   - Space Grotesk (Regular, Medium, Bold):
##       Contemporary geometric neo-grotesk for editorial copy, rules, pull-quotes & UI
##   - Geist Mono (Medium, Bold):
##       Swiss precision micro-telemetry, serial codes, hex coordinates & order indicators

# High-Contrast Industrial Print Signal Palette (Original Jade Monsoon Palette):
#   - Deep Cold Slate-Carbon Neutrals (#07090B / #0D1115 / #13191F)
#   - Electric Acid Chartreuse Volt (#C8FF2E) — Primary tactical signal & CTAs
#   - Precision Telemetry Cyan (#00E5FF) — Recon, supply, airlift & defense shields
#   - Ochre Resin Gold (#F2A93B) — Hero Fate, APC Cargo & Rare Amber-Resin
#   - Swiss Vermilion (#FF3B30) — Enemy forces, combat damage, criticals & interrupts
#   - Archival Paper Bone (#F3EFE8) — Crisp typography & structural data
const BG_CARBON := Color("#07090B")
const BG_ELEVATED := Color("#13191F")
const BG_PANEL := Color("#0B0F13")
const BG_HOVER := Color("#161F27")
const BG_VOID := Color("#050709")

const LINE_FAINT := Color("#1A232B")
const LINE_CRISP := Color("#2B3A45")
const LINE_BRIGHT := Color("#5B7382")

const SIGNAL_VOLT := Color("#C8FF2E")      # Electric Acid Chartreuse (Primary Tactical Signal)
const SIGNAL_CYAN := Color("#00E5FF")      # Precision Telemetry Cyan
const SIGNAL_RED := Color("#FF3B30")       # Swiss Vermilion (Danger / Enemy / Combat Damage)
const SIGNAL_AMBER := Color("#F2A93B")     # Ochre Resin Gold (Hero Fate / APC Cargo / Rare)
const BONE_WHITE := Color("#F3EFE8")       # Archival Paper Bone
const GRAPHITE_SURFACE := Color("#11171D") # Slate-Carbon Surface
const GRAPHITE_CELL := Color("#0A0E12")    # Slate-Carbon Cell
const TEXT_MUTED := Color("#94A5B0")
const TEXT_FAINT := Color("#6E808C")
const TEXT_DISABLED := Color("#7D909C")

const AMBER_LIGHT := Color("#FFE094")
const AMBER_DIM := Color("#7A5218")

const FACTION_COLORS := {
	"solari": Color("#F2B84B"),     # Gilded Solar Gold
	"riverine": Color("#C8FF2E"),   # Signal Olive-Volt
	"mycelial": Color("#00E5C3"),   # Bioluminescent Teal
	"kuronoir": Color("#FF3B6B"),   # Noir Vermilion-Magenta
	"rusted": Color("#FF7A2E"),     # Oxidized Industrial Orange
	"neutral": Color("#8B9CA6"),
}

const RARITY_STRIPES := {"common": 1, "uncommon": 2, "rare": 3, "epic": 4}
const RARITY_COLORS := {
	"common": Color("#8B9CA6"),
	"uncommon": Color("#00E5C3"),
	"rare": Color("#F2B84B"),
	"epic": Color("#FF3B6B"),
}

const TERRAIN_COLORS := {
	"canopy": Color("#0F241F"),
	"river": Color("#0E2030"),
	"spore": Color("#14262E"),
	"ridge": Color("#24201A"),
	"clearing": Color("#211E19"),
	"ruins": Color("#1E1B24"),
}

const RESOURCE_COLORS := {
	"manpower": Color("#F3EFE8"),
	"alloy": Color("#9BB0BD"),
	"juice": Color("#C8FF2E"),
	"resin": Color("#00E5FF"),
}

const RESOURCE_SHORT := {
	"manpower": "MP",
	"alloy": "AL",
	"juice": "JU",
	"resin": "RS",
}

# Embedded SIL OFL Typeface Suite (FontVariation with designer tracking & hinting)
var font_poster: Font          # DINish Condensed Black (-1px tight poster tracking)
var font_display: Font         # DINish Condensed Bold (+1px CTAs & headers)
var font_card_title: Font      # DINish Condensed Bold (0px tight card nameplate fit)
var font_expanded: Font        # DINish Expanded Bold (+2px wide stance)
var font_expanded_heavy: Font  # DINish Expanded Heavy (+1px monumental industrial)
var font_condensed: Font       # DINish Bold (crisp German DIN buttons & labels)
var font_body: Font            # Space Grotesk Medium (contemporary neo-grotesk UI)
var font_grotesk_reg: Font     # Space Grotesk Regular (editorial flavor & long copy)
var font_grotesk_bold: Font    # Space Grotesk Bold (rules directives & emphasis)
var font_mono: Font            # Geist Mono Medium (+1px Modular micro-telemetry)
var font_mono_bold: Font       # Geist Mono Bold (+1px tabular tags & badges)
var _symbol_fallbacks: Array[Font] = []


func _ready() -> void:
	_init_fonts()


func _load_font_file(res_path: String) -> FontFile:
	if ResourceLoader.exists(res_path):
		var res = ResourceLoader.load(res_path)
		if res is FontFile:
			return res
	if FileAccess.file_exists(res_path):
		var ff := FontFile.new()
		ff.load_dynamic_font(ProjectSettings.globalize_path(res_path))
		return ff
	return null


func _load_font_var(res_path: String, glyph_spacing: int = 0, top_pad: int = 0, bot_pad: int = 0) -> Font:
	var base := _load_font_file(res_path)
	if base == null:
		return ThemeDB.fallback_font
	if not _symbol_fallbacks.is_empty():
		var fbs: Array[Font] = []
		for fb in _symbol_fallbacks:
			if fb != base:
				fbs.append(fb)
		base.fallbacks = fbs
	var fv := FontVariation.new()
	fv.base_font = base
	fv.spacing_glyph = glyph_spacing
	fv.spacing_top = top_pad
	fv.spacing_bottom = bot_pad
	return fv


func _init_fonts() -> void:
	# 0. Shared WebAssembly-safe Symbol Fallbacks (Geist Mono arrows/bullets + SIL OFL Noto Sans Symbols 2 stars/marks)
	_symbol_fallbacks.clear()
	var geist_fb := _load_font_file("res://assets/fonts/GeistMono-Bold.ttf")
	if geist_fb != null:
		_symbol_fallbacks.append(geist_fb)
	var sym_fb := _load_font_file("res://assets/fonts/NotoSansSymbols2-Regular.ttf")
	if sym_fb != null:
		_symbol_fallbacks.append(sym_fb)

	# 1. DINish Family (Open-Source DIN 1451 — condensed display backbone)
	font_poster = _load_font_var("res://assets/fonts/DINishCondensed-Black.otf", -1, -2, -2)
	font_display = _load_font_var("res://assets/fonts/DINishCondensed-Bold.otf", 1)
	font_card_title = _load_font_var("res://assets/fonts/DINishCondensed-Bold.otf", 0)
	font_expanded = _load_font_var("res://assets/fonts/DINishExpanded-Bold.otf", 2)
	font_expanded_heavy = _load_font_var("res://assets/fonts/DINishExpanded-Heavy.otf", 1)
	font_condensed = _load_font_var("res://assets/fonts/DINish-Bold.otf", 1)

	# 2. Space Grotesk Family (Contemporary Geometric Neo-Grotesk — geometric neo-grotesk editorial)
	font_grotesk_reg = _load_font_var("res://assets/fonts/SpaceGrotesk-Regular.ttf", 0)
	font_body = _load_font_var("res://assets/fonts/SpaceGrotesk-Medium.ttf", 0)
	font_grotesk_bold = _load_font_var("res://assets/fonts/SpaceGrotesk-Bold.ttf", 0)

	# 3. Geist Mono Family (Precision Swiss Tabular Telemetry)
	font_mono = _load_font_var("res://assets/fonts/GeistMono-Medium.ttf", 1)
	font_mono_bold = _load_font_var("res://assets/fonts/GeistMono-Bold.ttf", 1)


func faction_color(faction_id: String) -> Color:
	return FACTION_COLORS.get(faction_id, Color("#8B9CA6"))


func rarity_color(rarity: String) -> Color:
	return RARITY_COLORS.get(rarity, BONE_WHITE)


## The one-to-four stripes and the printed grade stay the same on foil copies.
func draw_rarity_mark(canvas: Control, rarity: String, seam_y: float) -> void:
	var ink := rarity_color(rarity)
	var stripes: int = RARITY_STRIPES.get(rarity, 1)
	var large := canvas.size.x >= 190.0
	var font: Font = font_mono_bold if font_mono_bold else ThemeDB.fallback_font
	var font_size := 11 if large else 9
	var text := rarity.to_upper()
	var width := ceilf(font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x)
	var step := 6.0 if large else 4.0
	var rise := 17.0 if large else 14.0
	var right := floorf(canvas.size.x) - 6.0
	var bottom := floorf(seam_y)
	var top := bottom - rise
	var label_x := right - width - step
	var first := label_x - (stripes + 1) * step
	var left := first - step
	canvas.draw_colored_polygon(PackedVector2Array([
		Vector2(left, bottom), Vector2(first, top), Vector2(right, top), Vector2(right, bottom)
	]), Color("#070C11", 0.96))
	for i in range(stripes):
		var x := first + step * i
		canvas.draw_colored_polygon(PackedVector2Array([
			Vector2(x, bottom - 3), Vector2(x + step * 0.5, top + 3),
			Vector2(x + step, top + 3), Vector2(x + step * 0.5, bottom - 3)
		]), ink)
	canvas.draw_string(font, Vector2(label_x, bottom - (4 if large else 3)), text,
			HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, BONE_WHITE)
	canvas.draw_rect(Rect2(left, bottom - 1, right - left, 2), ink)


func card_border(rarity: String, accent: Color) -> Color:
	match rarity:
		"epic":
			return RARITY_COLORS["epic"].lerp(accent, 0.25)
		"rare":
			return SIGNAL_AMBER.lerp(accent, 0.25)
		"uncommon":
			return RARITY_COLORS["uncommon"].lerp(accent, 0.30)
		_:
			return LINE_BRIGHT


func draw_card_stat(c: Control, rect: Rect2, accent: Color, tag: String, val: String, font_d: Font, font_m: Font, val_sz: int, tag_sz: int) -> void:
	c.draw_rect(rect, Color(0.04, 0.055, 0.07, 0.95), true)
	c.draw_rect(Rect2(rect.position.x, rect.position.y, rect.size.x, 2.2), accent, true)
	c.draw_rect(rect, accent * Color(1, 1, 1, 0.55), false, 1.0)
	c.draw_string(font_m, Vector2(rect.position.x + 3, rect.position.y + tag_sz + 4.5), tag, HORIZONTAL_ALIGNMENT_LEFT, int(rect.size.x - 6), tag_sz, accent)
	c.draw_string(font_d, Vector2(rect.position.x, rect.position.y + rect.size.y - 3.5), val, HORIZONTAL_ALIGNMENT_RIGHT, int(rect.size.x - 4), val_sz, BONE_WHITE)


func style_title_label(lbl: Label, sz: int = 64, col: Color = BONE_WHITE) -> void:
	if font_poster == null:
		_init_fonts()
	lbl.add_theme_font_override("font", font_poster)
	lbl.add_theme_font_size_override("font_size", sz)
	lbl.add_theme_color_override("font_color", col)
	lbl.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.78))
	lbl.add_theme_constant_override("shadow_offset_x", 0)
	lbl.add_theme_constant_override("shadow_offset_y", 3)


func style_expanded_label(lbl: Label, sz: int = 12, col: Color = BONE_WHITE, heavy: bool = false) -> void:
	if font_expanded == null:
		_init_fonts()
	lbl.add_theme_font_override("font", font_expanded_heavy if heavy else font_expanded)
	lbl.add_theme_font_size_override("font_size", sz)
	lbl.add_theme_color_override("font_color", col)


func style_header_label(lbl: Label, sz: int = 16, col: Color = BONE_WHITE) -> void:
	if font_display == null:
		_init_fonts()
	lbl.add_theme_font_override("font", font_display)
	lbl.add_theme_font_size_override("font_size", sz)
	lbl.add_theme_color_override("font_color", col)


func style_grotesk_label(lbl: Label, sz: int = 13, col: Color = BONE_WHITE, bold: bool = false) -> void:
	if font_body == null:
		_init_fonts()
	lbl.add_theme_font_override("font", font_grotesk_bold if bold else font_body)
	lbl.add_theme_font_size_override("font_size", sz)
	lbl.add_theme_color_override("font_color", col)


func style_mono_label(lbl: Label, sz: int = 10, col: Color = TEXT_MUTED, bold: bool = false) -> void:
	if font_mono == null:
		_init_fonts()
	lbl.add_theme_font_override("font", font_mono_bold if bold else font_mono)
	lbl.add_theme_font_size_override("font_size", sz)
	lbl.add_theme_color_override("font_color", col)


func make_panel_style(bg: Color = BG_PANEL, border: Color = LINE_CRISP, border_w: int = 1, _radius: int = 0, pad: int = 10) -> StyleBoxFlat:
	# Strictly 0px sharp architectural corners across every surface
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(0)
	sb.set_content_margin_all(pad)
	return sb


func make_button_style(accent: Color = SIGNAL_VOLT, hovered: bool = false, pressed: bool = false) -> StyleBoxFlat:
	# Stark inverse color-blocking on hover/press + machined bottom lip!
	var sb := StyleBoxFlat.new()
	sb.set_corner_radius_all(0)
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	if pressed:
		sb.bg_color = accent
		sb.border_color = accent
		sb.set_border_width_all(1)
	elif hovered:
		sb.bg_color = accent * Color(1, 1, 1, 0.96)
		sb.border_color = accent
		sb.set_border_width_all(1)
	else:
		sb.bg_color = Color(0.068, 0.074, 0.080, 0.95)
		sb.border_color = accent * Color(1, 1, 1, 0.44)
		sb.set_border_width_all(1)
		sb.border_width_left = 3
		sb.border_width_bottom = 2
	return sb


func apply_button_theme(btn: Button, accent: Color = SIGNAL_VOLT) -> void:
	if font_condensed == null:
		_init_fonts()
	btn.add_theme_font_override("font", font_condensed)
	btn.add_theme_stylebox_override("normal", make_button_style(accent, false, false))
	btn.add_theme_stylebox_override("hover", make_button_style(accent, true, false))
	btn.add_theme_stylebox_override("pressed", make_button_style(accent, false, true))
	btn.add_theme_stylebox_override("disabled", make_panel_style(Color(0.052, 0.068, 0.084, 0.88), LINE_CRISP, 1, 0, 6))
	btn.add_theme_color_override("font_color", BONE_WHITE)
	var lum := accent.r * 0.299 + accent.g * 0.587 + accent.b * 0.114
	var hover_ink := BG_CARBON if lum > 0.42 else Color.WHITE
	btn.add_theme_color_override("font_hover_color", hover_ink)
	btn.add_theme_color_override("font_pressed_color", hover_ink)
	btn.add_theme_color_override("font_disabled_color", TEXT_DISABLED)


func apply_solid_cta_button(btn: Button, accent: Color = SIGNAL_VOLT) -> void:
	# Monumental solid color-block CTA with razor DINish Condensed Bold!
	if font_display == null:
		_init_fonts()
	btn.add_theme_font_override("font", font_display)
	var norm := StyleBoxFlat.new()
	norm.bg_color = accent
	norm.border_color = accent.darkened(0.24)
	norm.set_border_width_all(1)
	norm.border_width_bottom = 3
	norm.content_margin_left = 16
	norm.content_margin_right = 16
	norm.content_margin_top = 7
	norm.content_margin_bottom = 7
	var hov := norm.duplicate()
	hov.bg_color = BONE_WHITE if accent != BONE_WHITE else SIGNAL_VOLT
	hov.border_color = hov.bg_color
	btn.add_theme_stylebox_override("normal", norm)
	btn.add_theme_stylebox_override("hover", hov)
	btn.add_theme_stylebox_override("pressed", norm)
	btn.add_theme_stylebox_override("disabled", make_panel_style(Color(0.055, 0.072, 0.088, 0.90), LINE_CRISP, 1, 0, 7))
	var lum := accent.r * 0.299 + accent.g * 0.587 + accent.b * 0.114
	var norm_ink := BG_CARBON if lum > 0.42 else Color.WHITE
	btn.add_theme_color_override("font_color", norm_ink)
	btn.add_theme_color_override("font_hover_color", BG_CARBON)
	btn.add_theme_color_override("font_pressed_color", norm_ink)
	btn.add_theme_color_override("font_disabled_color", TEXT_DISABLED)


func make_input_style(focused: bool = false) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.035, 0.048, 0.062, 0.98)
	sb.border_color = SIGNAL_VOLT if focused else LINE_CRISP
	sb.set_border_width_all(1)
	sb.border_width_bottom = 2
	sb.set_corner_radius_all(0)
	sb.content_margin_left = 9
	sb.content_margin_right = 9
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	return sb


func build_global_theme() -> Theme:
	if font_body == null:
		_init_fonts()
	var t := Theme.new()
	# Space Grotesk Medium as universal contemporary grotesk UI backbone!
	t.default_font = font_body
	t.default_font_size = 13

	# RichTextLabel uses Space Grotesk + Geist Mono (zero generic OS fallback fonts!)
	t.set_font("normal_font", "RichTextLabel", font_grotesk_reg)
	t.set_font("bold_font", "RichTextLabel", font_grotesk_bold)
	t.set_font("italics_font", "RichTextLabel", font_grotesk_reg)
	t.set_font("bold_italics_font", "RichTextLabel", font_grotesk_bold)
	t.set_font("mono_font", "RichTextLabel", font_mono)

	# OptionButton & PopupMenu use crisp DINish / Space Grotesk
	t.set_font("font", "OptionButton", font_body)
	t.set_font("font", "PopupMenu", font_body)
	t.set_font("font", "LineEdit", font_mono)
	t.set_font("font", "CheckBox", font_condensed)

	t.set_stylebox("panel", "PanelContainer", make_panel_style())
	t.set_stylebox("normal", "Button", make_button_style(SIGNAL_VOLT, false, false))
	t.set_stylebox("hover", "Button", make_button_style(SIGNAL_VOLT, true, false))
	t.set_stylebox("pressed", "Button", make_button_style(SIGNAL_VOLT, false, true))
	t.set_stylebox("disabled", "Button", make_panel_style(Color(0.052, 0.068, 0.084, 0.88), LINE_CRISP, 1, 0, 6))
	t.set_stylebox("normal", "LineEdit", make_input_style(false))
	t.set_stylebox("focus", "LineEdit", make_input_style(true))
	t.set_stylebox("normal", "OptionButton", make_input_style(false))
	t.set_stylebox("hover", "OptionButton", make_input_style(true))
	t.set_stylebox("pressed", "OptionButton", make_input_style(true))
	t.set_stylebox("panel", "PopupMenu", make_panel_style(BG_CARBON, SIGNAL_VOLT, 1, 0, 6))

	t.set_color("font_color", "Label", BONE_WHITE)
	t.set_color("font_color", "Button", BONE_WHITE)
	t.set_color("font_hover_color", "Button", BG_CARBON)
	t.set_color("font_disabled_color", "Button", TEXT_DISABLED)
	t.set_color("font_color", "LineEdit", BONE_WHITE)
	t.set_color("font_placeholder_color", "LineEdit", TEXT_FAINT)
	t.set_color("default_color", "RichTextLabel", BONE_WHITE)
	t.set_color("font_color", "OptionButton", BONE_WHITE)
	t.set_color("font_hover_color", "OptionButton", SIGNAL_VOLT)

	# Keep CheckBox clean carbon-and-volt instead of inheriting solid Button hover fill
	var cb_sb := make_panel_style(Color(0.05, 0.065, 0.08, 0.92), LINE_CRISP, 1, 0, 5)
	t.set_stylebox("normal", "CheckBox", cb_sb)
	t.set_stylebox("hover", "CheckBox", make_panel_style(BG_ELEVATED, SIGNAL_VOLT, 1, 0, 5))
	t.set_stylebox("pressed", "CheckBox", make_panel_style(Color(0.06, 0.085, 0.10, 0.95), SIGNAL_VOLT, 1, 0, 5))
	t.set_stylebox("hover_pressed", "CheckBox", make_panel_style(BG_ELEVATED, SIGNAL_VOLT, 1, 0, 5))
	t.set_color("font_color", "CheckBox", BONE_WHITE)
	t.set_color("font_pressed_color", "CheckBox", SIGNAL_VOLT)
	t.set_color("font_hover_color", "CheckBox", SIGNAL_VOLT)
	t.set_color("font_hover_pressed_color", "CheckBox", SIGNAL_VOLT)
	return t
