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
static var _font_bold: Font = null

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


## Painted dark panel (wood/leather grain + ink outline + metal trim). radius is the corner cut size.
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
	sb.content_margin_left = pad_x + 2.0
	sb.content_margin_right = pad_x + 2.0
	sb.content_margin_top = pad_y + 1.0
	sb.content_margin_bottom = pad_y + 1.0
	return sb


## Light parchment "document" panel for reading-heavy content (tutorial text, tooltips, reports).
static func make_parchment_style(pad_x: float = 16.0, pad_y: float = 14.0, border: Color = Color(0.36, 0.25, 0.14, 1.0), border_w: int = 2) -> StyleBox:
	var sb: PaintedPanelStyle = PaintedPanelStyle.new()
	sb.parchment = true
	sb.bg_color = BG_PARCHMENT
	sb.border_color = border
	sb.border_width = border_w
	sb.chamfer = 2.0
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	return sb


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


static func make_button(text: String, min_size: Vector2, font_size: int) -> Button:
	if _btn_style_normal == null:
		_btn_style_normal = make_panel_style(Color(0.20, 0.165, 0.125, 0.96), BORDER_MUTED, 1, 3, 8.0, 3.0)
		_btn_style_hover = make_panel_style(Color(0.27, 0.215, 0.155, 0.98), GOLD, 1, 3, 8.0, 3.0)
		var pr: PaintedPanelStyle = make_panel_style(Color(0.13, 0.105, 0.08, 0.98), GOLD, 1, 3, 8.0, 3.0) as PaintedPanelStyle
		pr.inset = true
		_btn_style_pressed = pr
		_btn_style_disabled = make_panel_style(Color(0.12, 0.105, 0.09, 0.75), Color(0.25, 0.22, 0.18, 0.6), 1, 3, 8.0, 3.0)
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
