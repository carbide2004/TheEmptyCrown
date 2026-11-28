class_name UITheme
extends RefCounted
## Shared medieval parchment-and-iron UI styling helpers & metadata for BattleHUD and PreBattlePanel.

const BG_DARK: Color = Color(0.11, 0.10, 0.09, 0.94)
const BG_PANEL: Color = Color(0.16, 0.14, 0.12, 0.94)
const BG_ROW: Color = Color(0.20, 0.18, 0.15, 0.92)
const GOLD: Color = Color(0.84, 0.68, 0.30, 1.0)
const BORDER_MUTED: Color = Color(0.42, 0.36, 0.26, 0.85)
const TEXT_MAIN: Color = Color(0.95, 0.92, 0.84, 1.0)
const TEXT_DIM: Color = Color(0.72, 0.67, 0.58, 1.0)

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


static func make_panel_style(
	bg: Color,
	border: Color,
	border_w: int = 1,
	radius: int = 4,
	pad_x: float = 8.0,
	pad_y: float = 6.0
) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	return sb


static func make_label(text: String, font_size: int, color: Color = TEXT_MAIN) -> Label:
	var lbl: Label = Label.new()
	lbl.text = text
	lbl.add_theme_font_size_override("font_size", font_size)
	lbl.add_theme_color_override("font_color", color)
	lbl.add_theme_color_override("font_outline_color", Color(0.05, 0.04, 0.03, 0.9))
	lbl.add_theme_constant_override("outline_size", 2)
	return lbl


static func make_button(text: String, min_size: Vector2, font_size: int) -> Button:
	var btn: Button = Button.new()
	btn.text = text
	btn.custom_minimum_size = min_size
	btn.focus_mode = Control.FOCUS_NONE
	btn.add_theme_font_size_override("font_size", font_size)
	btn.add_theme_color_override("font_color", TEXT_MAIN)
	btn.add_theme_stylebox_override("normal", make_panel_style(Color(0.20, 0.17, 0.14, 0.94), BORDER_MUTED, 1, 4, 6.0, 4.0))
	btn.add_theme_stylebox_override("hover", make_panel_style(Color(0.28, 0.23, 0.18, 0.98), GOLD, 1, 4, 6.0, 4.0))
	btn.add_theme_stylebox_override("pressed", make_panel_style(Color(0.15, 0.13, 0.10, 0.98), GOLD, 2, 4, 6.0, 4.0))
	btn.add_theme_stylebox_override("disabled", make_panel_style(Color(0.12, 0.11, 0.10, 0.65), Color(0.25, 0.23, 0.20, 0.5), 1, 4, 6.0, 4.0))
	return btn
