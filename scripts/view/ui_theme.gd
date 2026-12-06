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
