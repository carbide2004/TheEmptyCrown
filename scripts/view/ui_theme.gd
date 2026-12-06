class_name UITheme
extends RefCounted
## Shared medieval parchment-and-iron UI styling helpers & metadata for BattleHUD and PreBattlePanel.

# Palette: desaturated, earthy, painted. Avoid saturated "UI" colours; accents are antique metals.
const BG_DARK: Color = Color(0.105, 0.088, 0.072, 0.95)
const BG_PANEL: Color = Color(0.150, 0.125, 0.100, 0.95)
const BG_ROW: Color = Color(0.190, 0.160, 0.125, 0.93)
const GOLD: Color = Color(0.80, 0.64, 0.36, 1.0)
const BORDER_MUTED: Color = Color(0.40, 0.33, 0.24, 0.90)
const TEXT_MAIN: Color = Color(0.92, 0.87, 0.76, 1.0)
const TEXT_DIM: Color = Color(0.68, 0.62, 0.52, 1.0)
const TEXT_INK: Color = Color(0.17, 0.11, 0.06, 1.0)
const TEXT_INK_DIM: Color = Color(0.36, 0.26, 0.16, 1.0)
const ACCENT_GOOD: Color = Color(0.62, 0.74, 0.46, 1.0)
const ACCENT_BAD: Color = Color(0.80, 0.38, 0.30, 1.0)
const BG_PARCHMENT: Color = Color(1.0, 0.97, 0.92, 0.98)

const FONT_BOLD_PATH: String = "res://assets/fonts/NotoSerifSC-Bold.ttf"
const CROWN_EMBLEM_PATH: String = "res://assets/ui/ui_crown_emblem.png"
const DIVIDER_ORNAMENT_PATH: String = "res://assets/ui/ui_divider_ornament.png"
static var _font_bold: Font = null
static var _crown_emblem_tex: Texture2D = null
static var _divider_ornament_tex: Texture2D = null

const BIOME_SPECS: Array[Array] = [
	["temperate", "温带草原"],
	["highland", "格雷石山地"],
	["snow", "霜原雪地"],
	["steppe", "阿什兰荒原"],
	["desert", "日轮沙漠"],
]

const ROLE_LABELS_ZH: Dictionary = {
	"levy": "征召",
	"shield_infantry": "盾步",
	"pikeman": "长枪",
	"crossbowman": "弩手",
	"archer": "弓手",
	"heavy_cavalry": "重骑",
	"horse_archer": "骑射",
}


static func font_bold() -> Font:
	if _font_bold == null:
		_font_bold = load(FONT_BOLD_PATH) as Font
	return _font_bold


## Painted dark panel (hand-painted wood/leather surface + 9-slice forged iron/gold/timber frame).
static func make_panel_style(
	bg: Color,
	border: Color,
	border_w: int = 1,
	radius: int = 4,
	pad_x: float = 8.0,
	pad_y: float = 6.0
) -> StyleBox:
	var sb: PaintedPanelStyle = PaintedPanelStyle.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.border_width = border_w
	sb.chamfer = clampf(float(radius) * 0.75, 0.0, 6.0)
	sb.rivets = border_w >= 3
	# Keep inner list rows (BG_ROW with thin border) in clean pure-wood L3 tier instead of heavy iron corners.
	if border_w <= 1 and bg.is_equal_approx(BG_ROW):
		sb.framed = false
	var min_px: float = 14.0 if sb.rivets else 6.0
	var min_py: float = 12.0 if sb.rivets else 4.0
	sb.content_margin_left = maxf(min_px, pad_x + 2.0)
	sb.content_margin_right = maxf(min_px, pad_x + 2.0)
	sb.content_margin_top = maxf(min_py, pad_y + 1.0)
	sb.content_margin_bottom = maxf(min_py, pad_y + 1.0)
	return sb


## Light parchment "document" panel for reading-heavy content (tutorial text, tooltips, reports).
static func make_parchment_style(pad_x: float = 18.0, pad_y: float = 16.0, border: Color = Color(0.36, 0.25, 0.14, 1.0), border_w: int = 2) -> StyleBox:
	var sb: PaintedPanelStyle = PaintedPanelStyle.new()
	sb.parchment = true
	sb.bg_color = BG_PARCHMENT
	sb.border_color = border
	sb.border_width = border_w
	sb.chamfer = 2.0
	var min_px: float = 18.0 if border_w >= 2 else 10.0
	var min_py: float = 16.0 if border_w >= 2 else 7.0
	sb.content_margin_left = maxf(min_px, pad_x)
	sb.content_margin_right = maxf(min_px, pad_x)
	sb.content_margin_top = maxf(min_py, pad_y)
	sb.content_margin_bottom = maxf(min_py, pad_y)
	return sb


## Hand-painted forged iron & antique bronze button plaque style with customizable color tint.
static func make_button_style(
	tint: Color = Color(1.0, 0.96, 0.90, 0.98),
	border: Color = BORDER_MUTED,
	border_w: int = 1,
	pad_x: float = 12.0,
	pad_y: float = 4.0,
	is_inset: bool = false
) -> PaintedPanelStyle:
	var sb: PaintedPanelStyle = PaintedPanelStyle.new()
	sb.button_plaque = true
	sb.button_tint = tint
	sb.bg_color = Color(0.20 * tint.r, 0.165 * tint.g, 0.125 * tint.b, tint.a)
	sb.border_color = border
	sb.border_width = border_w
	sb.inset = is_inset
	sb.chamfer = 2.5
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	return sb


## Hand-painted heraldic Empty Crown emblem for title cards & ceremonial headers.
static func make_crown_emblem(icon_size: Vector2 = Vector2(104.0, 96.0)) -> TextureRect:
	if _crown_emblem_tex == null and ResourceLoader.exists(CROWN_EMBLEM_PATH):
		_crown_emblem_tex = load(CROWN_EMBLEM_PATH) as Texture2D
	var tr: TextureRect = TextureRect.new()
	tr.texture = _crown_emblem_tex
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.custom_minimum_size = icon_size
	tr.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return tr


## Hand-painted antique wrought-iron & tarnished-gold filigree horizontal divider.
static func make_divider(max_width: float = 380.0, height: float = 22.0) -> Control:
	if _divider_ornament_tex == null and ResourceLoader.exists(DIVIDER_ORNAMENT_PATH):
		_divider_ornament_tex = load(DIVIDER_ORNAMENT_PATH) as Texture2D
	if _divider_ornament_tex == null:
		return HSeparator.new()
	var tr: TextureRect = TextureRect.new()
	tr.texture = _divider_ornament_tex
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.custom_minimum_size = Vector2(max_width, height)
	tr.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return tr


## Recessed track behind stat bars.
static func make_bar_bg() -> StyleBox:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = Color(0.06, 0.05, 0.04, 0.92)
	sb.border_color = Color(0.03, 0.025, 0.02, 1.0)
	sb.set_border_width_all(1)
	return sb


## Bar fill: square, slightly darkened at the bottom edge so it reads as paint, not a plastic pill.
static func make_bar_fill(fill: Color) -> StyleBox:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = fill
	sb.border_color = fill.darkened(0.35)
	sb.border_width_bottom = 1
	return sb


static func make_label(text: String, font_size: int, color: Color = TEXT_MAIN) -> Label:
	var lbl: Label = Label.new()
	lbl.text = text
	if font_size >= 16:
		lbl.add_theme_font_override("font", font_bold())
	lbl.add_theme_font_size_override("font_size", font_size)
	lbl.add_theme_color_override("font_color", color)
	lbl.add_theme_color_override("font_outline_color", Color(0.04, 0.03, 0.02, 0.85))
	lbl.add_theme_constant_override("outline_size", 3 if font_size >= 16 else 2)
	return lbl


## Dark ink label without outline, for text placed on parchment.
static func make_ink_label(text: String, font_size: int, color: Color = TEXT_INK) -> Label:
	var lbl: Label = Label.new()
	lbl.text = text
	if font_size >= 15:
		lbl.add_theme_font_override("font", font_bold())
	lbl.add_theme_font_size_override("font_size", font_size)
	lbl.add_theme_color_override("font_color", color)
	lbl.add_theme_constant_override("outline_size", 0)
	return lbl


static var _btn_style_normal: StyleBox = null
static var _btn_style_hover: StyleBox = null
static var _btn_style_pressed: StyleBox = null
static var _btn_style_disabled: StyleBox = null


## Applies the sculpted iron-clasp button plaque consistently across normal/hover/pressed/disabled
## so hovering keeps the exact same shape & hue with only a subtle warm light lift.
static func apply_button_plaque(
	btn: Button,
	normal_tint: Color = Color(1.0, 0.96, 0.90, 0.98),
	border: Color = BORDER_MUTED,
	pad_x: float = 14.0,
	pad_y: float = 5.0
) -> void:
	var hover_tint: Color = Color(
		minf(1.38, normal_tint.r * 1.13),
		minf(1.34, normal_tint.g * 1.13),
		minf(1.28, normal_tint.b * 1.12),
		minf(1.0, normal_tint.a + 0.02)
	)
	var pressed_tint: Color = Color(
		normal_tint.r * 0.80,
		normal_tint.g * 0.80,
		normal_tint.b * 0.80,
		minf(1.0, normal_tint.a + 0.02)
	)
	var disabled_tint: Color = Color(0.56, 0.54, 0.52, 0.72)
	btn.add_theme_stylebox_override("normal", make_button_style(normal_tint, border, 1, pad_x, pad_y, false))
	btn.add_theme_stylebox_override("hover", make_button_style(hover_tint, border, 1, pad_x, pad_y, false))
	btn.add_theme_stylebox_override("pressed", make_button_style(pressed_tint, border, 1, pad_x, pad_y, true))
	btn.add_theme_stylebox_override("disabled", make_button_style(disabled_tint, Color(0.25, 0.22, 0.18, 0.6), 1, pad_x, pad_y, false))


## Applies a custom-tinted wood-and-iron button style consistently across normal/hover/pressed
## (ideal for faction cards or highlighted buttons so hover never morphs shape or hue).
static func apply_button_tint(
	btn: Button,
	bg: Color,
	border: Color,
	border_w: int = 2,
	pad_x: float = 8.0,
	pad_y: float = 6.0
) -> void:
	var n_sb: StyleBox = make_panel_style(bg, border, border_w, 4, pad_x, pad_y)
	var h_sb: StyleBox = make_panel_style(bg.lightened(0.09), border, border_w, 4, pad_x, pad_y)
	var p_sb: PaintedPanelStyle = make_panel_style(bg.darkened(0.16), border, border_w, 4, pad_x, pad_y) as PaintedPanelStyle
	p_sb.inset = true
	btn.add_theme_stylebox_override("normal", n_sb)
	btn.add_theme_stylebox_override("hover", h_sb)
	btn.add_theme_stylebox_override("pressed", p_sb)


## Styles a compact medieval heraldry color swatch button consistently across all states.
static func style_color_swatch(btn: Button, swatch_hex: String, selected: bool) -> void:
	var col: Color = Color.from_string(swatch_hex, GOLD)
	if selected:
		apply_button_tint(btn, col, GOLD.lightened(0.30), 2, 2.0, 2.0)
		btn.text = "✓"
		var check_col: Color = TEXT_INK if col.get_luminance() > 0.52 else Color(1.0, 0.96, 0.84)
		btn.add_theme_color_override("font_color", check_col)
		btn.add_theme_color_override("font_hover_color", check_col)
		btn.add_theme_color_override("font_pressed_color", check_col)
	else:
		apply_button_tint(btn, col.darkened(0.08), BORDER_MUTED, 1, 2.0, 2.0)
		btn.text = ""


static func make_button(text: String, min_size: Vector2, font_size: int) -> Button:
	if _btn_style_normal == null:
		# Share the exact same ui_frame_wood geometry as make_panel_style() so any caller overriding
		# only "normal" with make_panel_style() never causes a border-shape or color jump on hover.
		var hover_border: Color = Color(0.56, 0.46, 0.31, 0.95)
		_btn_style_normal = make_panel_style(Color(0.20, 0.165, 0.125, 0.96), BORDER_MUTED, 1, 3, 8.0, 3.0)
		_btn_style_hover = make_panel_style(Color(0.255, 0.212, 0.162, 0.98), hover_border, 1, 3, 8.0, 3.0)
		var pr: PaintedPanelStyle = make_panel_style(Color(0.145, 0.120, 0.092, 0.98), hover_border, 1, 3, 8.0, 3.0) as PaintedPanelStyle
		pr.inset = true
		_btn_style_pressed = pr
		_btn_style_disabled = make_panel_style(Color(0.125, 0.110, 0.095, 0.72), Color(0.26, 0.23, 0.19, 0.55), 1, 3, 8.0, 3.0)
	var btn: Button = Button.new()
	btn.text = text
	btn.custom_minimum_size = min_size
	btn.focus_mode = Control.FOCUS_NONE
	btn.add_theme_font_size_override("font_size", font_size)
	btn.add_theme_color_override("font_color", TEXT_MAIN)
	btn.add_theme_color_override("font_hover_color", Color(1.0, 0.93, 0.78))
	btn.add_theme_color_override("font_pressed_color", GOLD)
	btn.add_theme_color_override("font_disabled_color", Color(0.48, 0.44, 0.38))
	btn.add_theme_color_override("font_outline_color", Color(0.03, 0.02, 0.015, 0.8))
	btn.add_theme_constant_override("outline_size", 2)
	btn.add_theme_stylebox_override("normal", _btn_style_normal)
	btn.add_theme_stylebox_override("hover", _btn_style_hover)
	btn.add_theme_stylebox_override("pressed", _btn_style_pressed)
	btn.add_theme_stylebox_override("disabled", _btn_style_disabled)
	return btn


## Sleek Bannerlord-inspired translucent dark HUD wing with crisp antique-gold top accent line.
static func make_hud_wing_style(
	bg: Color = Color(0.085, 0.072, 0.058, 0.88),
	top_border: Color = GOLD,
	pad_x: float = 12.0,
	pad_y: float = 6.0
) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = top_border
	sb.border_width_top = 2
	sb.border_width_left = 0
	sb.border_width_right = 0
	sb.border_width_bottom = 0
	sb.corner_radius_top_left = 3
	sb.corner_radius_top_right = 3
	sb.corner_radius_bottom_left = 2
	sb.corner_radius_bottom_right = 2
	sb.shadow_color = Color(0.02, 0.015, 0.01, 0.45)
	sb.shadow_size = 5
	sb.shadow_offset = Vector2(0.0, 2.0)
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	return sb


## Compact dark translucent capsule for top-right system bar & lightweight badges.
static func make_pill_style(
	bg: Color = Color(0.085, 0.072, 0.058, 0.84),
	border: Color = BORDER_MUTED,
	pad_x: float = 8.0,
	pad_y: float = 4.0
) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(4)
	sb.shadow_color = Color(0.02, 0.015, 0.01, 0.36)
	sb.shadow_size = 4
	sb.shadow_offset = Vector2(0.0, 1.0)
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	return sb


## Floating expandable logistics / reference drawer anchored over HUD wings.
static func make_drawer_style(
	bg: Color = Color(0.075, 0.064, 0.052, 0.92),
	border_col: Color = GOLD,
	pad_x: float = 14.0,
	pad_y: float = 10.0
) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border_col
	sb.border_width_top = 2
	sb.border_width_left = 1
	sb.border_width_right = 1
	sb.border_width_bottom = 1
	sb.set_corner_radius_all(4)
	sb.shadow_color = Color(0.015, 0.01, 0.008, 0.55)
	sb.shadow_size = 8
	sb.shadow_offset = Vector2(0.0, 3.0)
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	return sb


## Bannerlord-style wide left-aligned main menu link button:
## clean translucent resting state with thin bottom hairline, luminous antique-gold hover band + left gold bar.
static func make_menu_nav_button(
	label_text: String,
	subtitle_text: String = "",
	min_size: Vector2 = Vector2(300.0, 50.0)
) -> Button:
	var btn: Button = Button.new()
	btn.custom_minimum_size = min_size
	btn.focus_mode = Control.FOCUS_NONE
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT

	var normal_sb: StyleBoxFlat = StyleBoxFlat.new()
	normal_sb.bg_color = Color(0.06, 0.05, 0.04, 0.14)
	normal_sb.border_color = Color(0.60, 0.48, 0.30, 0.26)
	normal_sb.border_width_bottom = 1
	normal_sb.border_width_left = 2
	normal_sb.content_margin_left = 18.0
	normal_sb.content_margin_right = 14.0
	normal_sb.content_margin_top = 6.0
	normal_sb.content_margin_bottom = 6.0

	var hover_sb: StyleBoxFlat = StyleBoxFlat.new()
	hover_sb.bg_color = Color(0.32, 0.24, 0.12, 0.54)
	hover_sb.border_color = GOLD
	hover_sb.border_width_left = 4
	hover_sb.border_width_bottom = 1
	hover_sb.corner_radius_top_right = 3
	hover_sb.corner_radius_bottom_right = 3
	hover_sb.content_margin_left = 20.0
	hover_sb.content_margin_right = 14.0
	hover_sb.content_margin_top = 6.0
	hover_sb.content_margin_bottom = 6.0

	var pressed_sb: StyleBoxFlat = StyleBoxFlat.new()
	pressed_sb.bg_color = Color(0.24, 0.17, 0.08, 0.72)
	pressed_sb.border_color = GOLD.lightened(0.20)
	pressed_sb.border_width_left = 4
	pressed_sb.border_width_bottom = 1
	pressed_sb.corner_radius_top_right = 3
	pressed_sb.corner_radius_bottom_right = 3
	pressed_sb.content_margin_left = 20.0
	pressed_sb.content_margin_right = 14.0
	pressed_sb.content_margin_top = 6.0
	pressed_sb.content_margin_bottom = 6.0

	var disabled_sb: StyleBoxFlat = StyleBoxFlat.new()
	disabled_sb.bg_color = Color(0.05, 0.045, 0.04, 0.08)
	disabled_sb.border_color = Color(0.34, 0.29, 0.22, 0.18)
	disabled_sb.border_width_bottom = 1
	disabled_sb.border_width_left = 2
	disabled_sb.content_margin_left = 18.0
	disabled_sb.content_margin_right = 14.0
	disabled_sb.content_margin_top = 6.0
	disabled_sb.content_margin_bottom = 6.0

	btn.add_theme_stylebox_override("normal", normal_sb)
	btn.add_theme_stylebox_override("hover", hover_sb)
	btn.add_theme_stylebox_override("pressed", pressed_sb)
	btn.add_theme_stylebox_override("disabled", disabled_sb)

	btn.add_theme_font_override("font", font_bold())
	btn.add_theme_font_size_override("font_size", 17)
	btn.add_theme_color_override("font_color", TEXT_MAIN)
	btn.add_theme_color_override("font_hover_color", Color(1.0, 0.94, 0.76))
	btn.add_theme_color_override("font_pressed_color", GOLD)
	btn.add_theme_color_override("font_disabled_color", Color(0.46, 0.42, 0.36, 0.75))
	btn.add_theme_color_override("font_outline_color", Color(0.03, 0.02, 0.015, 0.92))
	btn.add_theme_constant_override("outline_size", 3)

	if subtitle_text.is_empty():
		btn.text = label_text
	else:
		btn.text = ""
		var mc: MarginContainer = MarginContainer.new()
		mc.set_anchors_preset(Control.PRESET_FULL_RECT)
		mc.mouse_filter = Control.MOUSE_FILTER_IGNORE
		mc.add_theme_constant_override("margin_left", 20)
		mc.add_theme_constant_override("margin_right", 12)
		mc.add_theme_constant_override("margin_top", 5)
		mc.add_theme_constant_override("margin_bottom", 5)
		btn.add_child(mc)

		var vb: VBoxContainer = VBoxContainer.new()
		vb.alignment = BoxContainer.ALIGNMENT_CENTER
		vb.add_theme_constant_override("separation", 1)
		vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		mc.add_child(vb)

		var title_lbl: Label = make_label(label_text, 17, TEXT_MAIN)
		title_lbl.name = "NavTitle"
		title_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		vb.add_child(title_lbl)

		var sub_lbl: Label = make_label(subtitle_text, 11, TEXT_DIM)
		sub_lbl.name = "NavSubtitle"
		sub_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		vb.add_child(sub_lbl)
		btn.set_meta("nav_title", title_lbl)
		btn.set_meta("nav_subtitle", sub_lbl)

	return btn


## Compact lightweight Bannerlord-style HUD button with embedded crisp UIIcon + optional text label.
static func make_icon_button(
	icon_id: String,
	text: String,
	min_size: Vector2,
	font_size: int = 12,
	icon_size: float = 15.0,
	icon_tint: Color = GOLD
) -> Button:
	var btn: Button = Button.new()
	btn.text = ""
	btn.custom_minimum_size = min_size
	btn.focus_mode = Control.FOCUS_NONE

	var n_sb: StyleBoxFlat = StyleBoxFlat.new()
	n_sb.bg_color = Color(0.14, 0.118, 0.094, 0.72)
	n_sb.border_color = Color(0.46, 0.38, 0.27, 0.65)
	n_sb.set_border_width_all(1)
	n_sb.set_corner_radius_all(3)
	n_sb.content_margin_left = 6.0
	n_sb.content_margin_right = 6.0
	n_sb.content_margin_top = 2.0
	n_sb.content_margin_bottom = 2.0

	var h_sb: StyleBoxFlat = StyleBoxFlat.new()
	h_sb.bg_color = Color(0.26, 0.20, 0.13, 0.90)
	h_sb.border_color = GOLD
	h_sb.set_border_width_all(1)
	h_sb.set_corner_radius_all(3)
	h_sb.content_margin_left = 6.0
	h_sb.content_margin_right = 6.0
	h_sb.content_margin_top = 2.0
	h_sb.content_margin_bottom = 2.0

	var p_sb: StyleBoxFlat = StyleBoxFlat.new()
	p_sb.bg_color = Color(0.11, 0.09, 0.07, 0.95)
	p_sb.border_color = GOLD.lightened(0.15)
	p_sb.set_border_width_all(1)
	p_sb.set_corner_radius_all(3)
	p_sb.content_margin_left = 6.0
	p_sb.content_margin_right = 6.0
	p_sb.content_margin_top = 2.0
	p_sb.content_margin_bottom = 2.0

	var d_sb: StyleBoxFlat = StyleBoxFlat.new()
	d_sb.bg_color = Color(0.09, 0.08, 0.07, 0.45)
	d_sb.border_color = Color(0.28, 0.24, 0.19, 0.40)
	d_sb.set_border_width_all(1)
	d_sb.set_corner_radius_all(3)
	d_sb.content_margin_left = 6.0
	d_sb.content_margin_right = 6.0
	d_sb.content_margin_top = 2.0
	d_sb.content_margin_bottom = 2.0

	btn.add_theme_stylebox_override("normal", n_sb)
	btn.add_theme_stylebox_override("hover", h_sb)
	btn.add_theme_stylebox_override("pressed", p_sb)
	btn.add_theme_stylebox_override("disabled", d_sb)

	var hb: HBoxContainer = HBoxContainer.new()
	hb.name = "IconButtonContent"
	hb.set_anchors_preset(Control.PRESET_FULL_RECT)
	hb.alignment = BoxContainer.ALIGNMENT_CENTER
	hb.add_theme_constant_override("separation", 5 if not text.is_empty() else 0)
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(hb)

	if not icon_id.is_empty():
		var ic: UIIcon = UIIcon.create(icon_id, icon_size, icon_tint)
		ic.name = "Icon"
		hb.add_child(ic)
		btn.set_meta("ui_icon", ic)

	var lbl: Label = make_label(text, font_size, TEXT_MAIN)
	lbl.name = "TextLabel"
	lbl.visible = not text.is_empty()
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.add_child(lbl)
	btn.set_meta("ui_label", lbl)

	return btn


static func set_icon_button_state(btn: Button, text: String, icon_id: String = "", text_color: Color = Color(-1.0, 0.0, 0.0, 0.0), icon_tint: Color = Color(-1.0, 0.0, 0.0, 0.0)) -> void:
	if btn == null:
		return
	if btn.has_meta("ui_label"):
		var lbl: Label = btn.get_meta("ui_label") as Label
		if lbl != null:
			lbl.text = text
			lbl.visible = not text.is_empty()
			if text_color.r >= 0.0:
				lbl.add_theme_color_override("font_color", text_color)
	else:
		btn.text = text
		if text_color.r >= 0.0:
			btn.add_theme_color_override("font_color", text_color)
	if btn.has_meta("ui_icon"):
		var ic: UIIcon = btn.get_meta("ui_icon") as UIIcon
		if ic != null:
			if not icon_id.is_empty():
				ic.icon_id = icon_id
			if icon_tint.r >= 0.0:
				ic.tint = icon_tint
