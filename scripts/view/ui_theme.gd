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
static var _global_theme: Theme = null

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


## Hand-painted medieval dark-oak & wrought-gold HUD wing (replaces flat rounded boxes).
static func make_hud_wing_style(
	bg: Color = Color(0.115, 0.095, 0.076, 0.94),
	top_border: Color = GOLD,
	pad_x: float = 12.0,
	pad_y: float = 6.0
) -> PaintedPanelStyle:
	var sb: PaintedPanelStyle = PaintedPanelStyle.new()
	sb.bg_color = bg
	sb.border_color = BORDER_MUTED
	sb.border_width = 1
	sb.chamfer = 3.0
	sb.framed = true
	sb.top_trim_color = top_border
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y + 2.0
	sb.content_margin_bottom = pad_y
	return sb


## Compact hand-painted oak-and-iron badge/plaque (zero rounded corners).
static func make_pill_style(
	bg: Color = Color(0.125, 0.104, 0.084, 0.93),
	border: Color = BORDER_MUTED,
	pad_x: float = 8.0,
	pad_y: float = 4.0
) -> PaintedPanelStyle:
	var sb: PaintedPanelStyle = PaintedPanelStyle.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.border_width = 1
	sb.chamfer = 2.5
	sb.framed = false
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	return sb


## Floating hand-painted wood & forged-iron drawer anchored over HUD wings.
static func make_drawer_style(
	bg: Color = Color(0.115, 0.095, 0.075, 0.96),
	border_col: Color = GOLD,
	pad_x: float = 14.0,
	pad_y: float = 10.0
) -> PaintedPanelStyle:
	var sb: PaintedPanelStyle = PaintedPanelStyle.new()
	sb.bg_color = bg
	sb.border_color = border_col
	sb.border_width = 2
	sb.chamfer = 3.0
	sb.framed = true
	sb.top_trim_color = border_col
	sb.content_margin_left = maxf(10.0, pad_x)
	sb.content_margin_right = maxf(10.0, pad_x)
	sb.content_margin_top = maxf(8.0, pad_y + 2.0)
	sb.content_margin_bottom = maxf(8.0, pad_y)
	return sb


## Unified hand-painted medieval card style (wood surface + optional left heraldic stripe).
static func make_card_style(
	bg: Color = BG_ROW,
	border: Color = BORDER_MUTED,
	border_w: int = 1,
	pad_x: float = 10.0,
	pad_y: float = 7.0,
	accent_bar: Color = Color(0.0, 0.0, 0.0, 0.0),
	accent_bar_w: float = 4.0
) -> PaintedPanelStyle:
	var sb: PaintedPanelStyle = PaintedPanelStyle.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.border_width = border_w
	sb.chamfer = 2.5
	sb.framed = border_w >= 2
	sb.rivets = border_w >= 3
	if accent_bar.a > 0.01:
		sb.accent_bar_color = accent_bar
		sb.accent_bar_width = accent_bar_w
	var left_extra: float = (accent_bar_w + 6.0) if accent_bar.a > 0.01 else 0.0
	sb.content_margin_left = pad_x + left_extra
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	return sb


## Applies consistent medieval hand-painted tab/filter button states across normal/hover/pressed/disabled
## (eliminates flat pill/wood hover morphing).
static func apply_tab_style(
	btn: Button,
	active: bool,
	accent: Color = GOLD,
	pad_x: float = 12.0,
	pad_y: float = 5.0
) -> void:
	if btn == null:
		return
	var n_bg: Color = Color(0.245, 0.195, 0.125, 0.98) if active else Color(0.145, 0.120, 0.095, 0.94)
	var h_bg: Color = n_bg.lightened(0.09)
	var p_bg: Color = n_bg.darkened(0.14)
	var d_bg: Color = Color(0.105, 0.092, 0.078, 0.65)
	var n_border: Color = accent if active else BORDER_MUTED
	var h_border: Color = accent.lightened(0.14) if active else GOLD.darkened(0.18)
	var bw: int = 2 if active else 1

	var n_sb: PaintedPanelStyle = PaintedPanelStyle.new()
	n_sb.bg_color = n_bg
	n_sb.border_color = n_border
	n_sb.border_width = bw
	n_sb.chamfer = 2.5
	n_sb.framed = false
	if active:
		n_sb.top_trim_color = accent
	n_sb.content_margin_left = pad_x
	n_sb.content_margin_right = pad_x
	n_sb.content_margin_top = pad_y
	n_sb.content_margin_bottom = pad_y

	var h_sb: PaintedPanelStyle = PaintedPanelStyle.new()
	h_sb.bg_color = h_bg
	h_sb.border_color = h_border
	h_sb.border_width = bw
	h_sb.chamfer = 2.5
	h_sb.framed = false
	if active:
		h_sb.top_trim_color = accent.lightened(0.12)
	h_sb.content_margin_left = pad_x
	h_sb.content_margin_right = pad_x
	h_sb.content_margin_top = pad_y
	h_sb.content_margin_bottom = pad_y

	var p_sb: PaintedPanelStyle = PaintedPanelStyle.new()
	p_sb.bg_color = p_bg
	p_sb.border_color = h_border
	p_sb.border_width = bw
	p_sb.chamfer = 2.5
	p_sb.framed = false
	p_sb.inset = true
	if active:
		p_sb.top_trim_color = accent
	p_sb.content_margin_left = pad_x
	p_sb.content_margin_right = pad_x
	p_sb.content_margin_top = pad_y
	p_sb.content_margin_bottom = pad_y

	var d_sb: PaintedPanelStyle = PaintedPanelStyle.new()
	d_sb.bg_color = d_bg
	d_sb.border_color = Color(0.28, 0.24, 0.19, 0.55)
	d_sb.border_width = 1
	d_sb.chamfer = 2.5
	d_sb.framed = false
	d_sb.content_margin_left = pad_x
	d_sb.content_margin_right = pad_x
	d_sb.content_margin_top = pad_y
	d_sb.content_margin_bottom = pad_y

	btn.add_theme_stylebox_override("normal", n_sb)
	btn.add_theme_stylebox_override("hover", h_sb)
	btn.add_theme_stylebox_override("pressed", p_sb)
	btn.add_theme_stylebox_override("disabled", d_sb)
	btn.add_theme_color_override("font_color", Color(1.0, 0.93, 0.74) if active else TEXT_DIM)
	btn.add_theme_color_override("font_hover_color", Color(1.0, 0.96, 0.82))
	btn.add_theme_color_override("font_pressed_color", GOLD)
	if btn.has_meta("ui_label"):
		var lbl: Label = btn.get_meta("ui_label") as Label
		if lbl != null:
			lbl.add_theme_color_override("font_color", Color(1.0, 0.93, 0.74) if active else TEXT_DIM)
	if btn.has_meta("ui_icon"):
		var ic: UIIcon = btn.get_meta("ui_icon") as UIIcon
		if ic != null:
			ic.tint = accent if active else TEXT_DIM


## Shared medieval icon+value stat chip (replaces duplicated local builders across HUD & modals).
static func make_stat_chip(
	icon_id: String,
	value_text: String,
	icon_tint: Color = GOLD,
	text_color: Color = TEXT_MAIN,
	font_size: int = 12,
	icon_size: float = 13.0
) -> HBoxContainer:
	var hb: HBoxContainer = HBoxContainer.new()
	hb.alignment = BoxContainer.ALIGNMENT_CENTER
	hb.add_theme_constant_override("separation", 4)
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if not icon_id.is_empty():
		var ic: UIIcon = UIIcon.create(icon_id, icon_size, icon_tint)
		ic.name = "ChipIcon"
		hb.add_child(ic)
		hb.set_meta("chip_icon", ic)
	var lbl: Label = make_label(value_text, font_size, text_color)
	lbl.name = "ChipLabel"
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.add_child(lbl)
	hb.set_meta("chip_label", lbl)
	return hb


## Wax-seal crimson/gold notification badge dot with dirty-checked color setter.
class NotifDot extends Control:
	var dot_color: Color = Color(0.86, 0.30, 0.24, 1.0):
		set(v):
			if dot_color != v:
				dot_color = v
				queue_redraw()

	func _init() -> void:
		custom_minimum_size = Vector2(9.0, 9.0)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var c: Vector2 = size * 0.5
		draw_circle(c, 4.4, Color(0.05, 0.04, 0.03, 0.95))
		draw_circle(c, 3.2, dot_color)
		draw_circle(c + Vector2(-0.7, -0.7), 1.0, dot_color.lightened(0.35))


static func make_notif_dot(color: Color = Color(0.86, 0.30, 0.24, 1.0)) -> NotifDot:
	var d: NotifDot = NotifDot.new()
	d.dot_color = color
	return d


## Hand-painted medieval wide left-aligned main menu banner button:
## dark oak & wrought-iron plaque feel with forged-gold left clasp on hover (no flat rounded boxes).
static func make_menu_nav_button(
	label_text: String,
	subtitle_text: String = "",
	min_size: Vector2 = Vector2(300.0, 50.0)
) -> Button:
	var btn: Button = Button.new()
	btn.custom_minimum_size = min_size
	btn.focus_mode = Control.FOCUS_NONE
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT

	var normal_sb: PaintedPanelStyle = PaintedPanelStyle.new()
	normal_sb.bg_color = Color(0.115, 0.095, 0.075, 0.78)
	normal_sb.border_color = Color(0.42, 0.34, 0.23, 0.78)
	normal_sb.border_width = 1
	normal_sb.chamfer = 2.5
	normal_sb.framed = false
	normal_sb.accent_bar_color = Color(0.56, 0.44, 0.26, 0.65)
	normal_sb.accent_bar_width = 3.0
	normal_sb.content_margin_left = 18.0
	normal_sb.content_margin_right = 14.0
	normal_sb.content_margin_top = 6.0
	normal_sb.content_margin_bottom = 6.0

	var hover_sb: PaintedPanelStyle = PaintedPanelStyle.new()
	hover_sb.bg_color = Color(0.24, 0.185, 0.120, 0.95)
	hover_sb.border_color = GOLD
	hover_sb.border_width = 2
	hover_sb.chamfer = 2.5
	hover_sb.framed = false
	hover_sb.accent_bar_color = GOLD.lightened(0.14)
	hover_sb.accent_bar_width = 4.5
	hover_sb.content_margin_left = 20.0
	hover_sb.content_margin_right = 14.0
	hover_sb.content_margin_top = 6.0
	hover_sb.content_margin_bottom = 6.0

	var pressed_sb: PaintedPanelStyle = PaintedPanelStyle.new()
	pressed_sb.bg_color = Color(0.16, 0.125, 0.085, 0.98)
	pressed_sb.border_color = GOLD.lightened(0.20)
	pressed_sb.border_width = 2
	pressed_sb.chamfer = 2.5
	pressed_sb.framed = false
	pressed_sb.inset = true
	pressed_sb.accent_bar_color = GOLD.lightened(0.22)
	pressed_sb.accent_bar_width = 4.5
	pressed_sb.content_margin_left = 20.0
	pressed_sb.content_margin_right = 14.0
	pressed_sb.content_margin_top = 6.0
	pressed_sb.content_margin_bottom = 6.0

	var disabled_sb: PaintedPanelStyle = PaintedPanelStyle.new()
	disabled_sb.bg_color = Color(0.085, 0.075, 0.064, 0.56)
	disabled_sb.border_color = Color(0.28, 0.24, 0.19, 0.48)
	disabled_sb.border_width = 1
	disabled_sb.chamfer = 2.5
	disabled_sb.framed = false
	disabled_sb.accent_bar_color = Color(0.32, 0.28, 0.22, 0.35)
	disabled_sb.accent_bar_width = 2.5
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


## Compact hand-painted oak & forged-iron HUD button with embedded UIIcon + optional text label.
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

	var n_sb: PaintedPanelStyle = PaintedPanelStyle.new()
	n_sb.bg_color = Color(0.175, 0.145, 0.112, 0.94)
	n_sb.border_color = BORDER_MUTED
	n_sb.border_width = 1
	n_sb.chamfer = 2.5
	n_sb.framed = false
	n_sb.content_margin_left = 6.0
	n_sb.content_margin_right = 6.0
	n_sb.content_margin_top = 2.0
	n_sb.content_margin_bottom = 2.0

	var h_sb: PaintedPanelStyle = PaintedPanelStyle.new()
	h_sb.bg_color = Color(0.255, 0.205, 0.145, 0.98)
	h_sb.border_color = GOLD
	h_sb.border_width = 1
	h_sb.chamfer = 2.5
	h_sb.framed = false
	h_sb.content_margin_left = 6.0
	h_sb.content_margin_right = 6.0
	h_sb.content_margin_top = 2.0
	h_sb.content_margin_bottom = 2.0

	var p_sb: PaintedPanelStyle = PaintedPanelStyle.new()
	p_sb.bg_color = Color(0.125, 0.102, 0.080, 0.98)
	p_sb.border_color = GOLD.lightened(0.15)
	p_sb.border_width = 1
	p_sb.chamfer = 2.5
	p_sb.framed = false
	p_sb.inset = true
	p_sb.content_margin_left = 6.0
	p_sb.content_margin_right = 6.0
	p_sb.content_margin_top = 2.0
	p_sb.content_margin_bottom = 2.0

	var d_sb: PaintedPanelStyle = PaintedPanelStyle.new()
	d_sb.bg_color = Color(0.105, 0.092, 0.078, 0.65)
	d_sb.border_color = Color(0.28, 0.24, 0.19, 0.45)
	d_sb.border_width = 1
	d_sb.chamfer = 2.5
	d_sb.framed = false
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


## Builds & caches the project-wide medieval forged-iron / oak / parchment Theme so every
## CheckBox, OptionButton, PopupMenu, LineEdit, HSlider, ScrollBar, and Tooltip across the game
## has crisp, unmistakable before-and-after interaction visuals (never falling back to Godot's
## invisible dark-grey stock checkboxes or rounded plastic widgets).
static func get_global_theme() -> Theme:
	if _global_theme != null:
		return _global_theme
	var th: Theme = Theme.new()
	var empty_focus: StyleBoxEmpty = StyleBoxEmpty.new()

	# 1. CheckBox: forged iron & tarnished bronze socket (clearly visible unchecked AND checked!)
	var cb_unchecked: Texture2D = _make_checkbox_texture(false, false)
	var cb_checked: Texture2D = _make_checkbox_texture(true, false)
	var cb_unchecked_dis: Texture2D = _make_checkbox_texture(false, true)
	var cb_checked_dis: Texture2D = _make_checkbox_texture(true, true)
	var cb_radio_off: Texture2D = _make_checkbox_texture(false, false)
	var cb_radio_on: Texture2D = _make_checkbox_texture(true, false)
	th.set_icon("unchecked", "CheckBox", cb_unchecked)
	th.set_icon("checked", "CheckBox", cb_checked)
	th.set_icon("unchecked_disabled", "CheckBox", cb_unchecked_dis)
	th.set_icon("checked_disabled", "CheckBox", cb_checked_dis)
	th.set_icon("radio_unchecked", "CheckBox", cb_radio_off)
	th.set_icon("radio_checked", "CheckBox", cb_radio_on)
	th.set_icon("radio_unchecked_disabled", "CheckBox", cb_unchecked_dis)
	th.set_icon("radio_checked_disabled", "CheckBox", cb_checked_dis)
	th.set_constant("h_separation", "CheckBox", 8)
	th.set_constant("outline_size", "CheckBox", 2)
	th.set_color("font_color", "CheckBox", TEXT_MAIN)
	th.set_color("font_hover_color", "CheckBox", Color(1.0, 0.94, 0.78))
	th.set_color("font_pressed_color", "CheckBox", GOLD)
	th.set_color("font_hover_pressed_color", "CheckBox", Color(1.0, 0.96, 0.82))
	th.set_color("font_focus_color", "CheckBox", TEXT_MAIN)
	th.set_color("font_disabled_color", "CheckBox", Color(0.50, 0.45, 0.38, 0.78))
	th.set_color("font_outline_color", "CheckBox", Color(0.03, 0.02, 0.015, 0.85))
	var cb_normal: StyleBoxEmpty = StyleBoxEmpty.new()
	cb_normal.content_margin_left = 6.0
	cb_normal.content_margin_right = 8.0
	cb_normal.content_margin_top = 3.0
	cb_normal.content_margin_bottom = 3.0
	var cb_hover: PaintedPanelStyle = make_pill_style(Color(0.24, 0.19, 0.125, 0.42), BORDER_MUTED, 6.0, 3.0)
	th.set_stylebox("normal", "CheckBox", cb_normal)
	th.set_stylebox("hover", "CheckBox", cb_hover)
	th.set_stylebox("hover_pressed", "CheckBox", cb_hover)
	th.set_stylebox("pressed", "CheckBox", cb_normal)
	th.set_stylebox("disabled", "CheckBox", cb_normal)
	th.set_stylebox("focus", "CheckBox", empty_focus)

	# 2. OptionButton & PopupMenu: forged oak & iron dropdowns with antique-gold chevron
	var arrow_tex: Texture2D = _make_dropdown_arrow_texture()
	th.set_icon("arrow", "OptionButton", arrow_tex)
	th.set_constant("arrow_margin", "OptionButton", 8)
	th.set_constant("h_separation", "OptionButton", 6)
	th.set_constant("outline_size", "OptionButton", 2)
	th.set_color("font_color", "OptionButton", TEXT_MAIN)
	th.set_color("font_hover_color", "OptionButton", Color(1.0, 0.94, 0.78))
	th.set_color("font_pressed_color", "OptionButton", GOLD)
	th.set_color("font_focus_color", "OptionButton", TEXT_MAIN)
	th.set_color("font_disabled_color", "OptionButton", Color(0.48, 0.44, 0.38))
	th.set_color("font_outline_color", "OptionButton", Color(0.03, 0.02, 0.015, 0.85))
	var opt_n: PaintedPanelStyle = make_pill_style(Color(0.175, 0.145, 0.112, 0.96), BORDER_MUTED, 10.0, 4.0)
	var opt_h: PaintedPanelStyle = make_pill_style(Color(0.25, 0.20, 0.14, 0.98), GOLD, 10.0, 4.0)
	var opt_p: PaintedPanelStyle = make_pill_style(Color(0.13, 0.105, 0.08, 0.98), GOLD.lightened(0.12), 10.0, 4.0)
	opt_p.inset = true
	var opt_d: PaintedPanelStyle = make_pill_style(Color(0.11, 0.095, 0.08, 0.68), Color(0.28, 0.24, 0.19, 0.55), 10.0, 4.0)
	th.set_stylebox("normal", "OptionButton", opt_n)
	th.set_stylebox("hover", "OptionButton", opt_h)
	th.set_stylebox("pressed", "OptionButton", opt_p)
	th.set_stylebox("hover_pressed", "OptionButton", opt_p)
	th.set_stylebox("disabled", "OptionButton", opt_d)
	th.set_stylebox("focus", "OptionButton", empty_focus)

	var pop_panel: PaintedPanelStyle = make_panel_style(Color(0.12, 0.098, 0.078, 0.98), GOLD, 2, 3, 6.0, 6.0) as PaintedPanelStyle
	var pop_hover: PaintedPanelStyle = make_pill_style(Color(0.28, 0.22, 0.14, 0.96), GOLD, 8.0, 4.0)
	th.set_stylebox("panel", "PopupMenu", pop_panel)
	th.set_stylebox("hover", "PopupMenu", pop_hover)
	th.set_icon("checked", "PopupMenu", cb_checked)
	th.set_icon("unchecked", "PopupMenu", cb_unchecked)
	th.set_icon("radio_checked", "PopupMenu", cb_radio_on)
	th.set_icon("radio_unchecked", "PopupMenu", cb_radio_off)
	th.set_color("font_color", "PopupMenu", TEXT_MAIN)
	th.set_color("font_hover_color", "PopupMenu", Color(1.0, 0.95, 0.78))
	th.set_color("font_disabled_color", "PopupMenu", TEXT_DIM)
	th.set_color("font_separator_color", "PopupMenu", GOLD)
	th.set_constant("v_separation", "PopupMenu", 6)
	th.set_constant("h_separation", "PopupMenu", 8)

	# 3. LineEdit & TextEdit: deeply recessed oak input + luminous antique-gold focus rim
	var le_n: PaintedPanelStyle = make_pill_style(Color(0.085, 0.070, 0.056, 0.96), BORDER_MUTED, 10.0, 5.0)
	le_n.inset = true
	var le_f: PaintedPanelStyle = make_pill_style(Color(0.115, 0.094, 0.072, 0.98), GOLD, 10.0, 5.0)
	le_f.border_width = 2
	le_f.inset = true
	var le_ro: PaintedPanelStyle = make_pill_style(Color(0.075, 0.065, 0.055, 0.78), Color(0.28, 0.24, 0.19, 0.6), 10.0, 5.0)
	th.set_stylebox("normal", "LineEdit", le_n)
	th.set_stylebox("focus", "LineEdit", le_f)
	th.set_stylebox("read_only", "LineEdit", le_ro)
	th.set_color("font_color", "LineEdit", TEXT_MAIN)
	th.set_color("font_placeholder_color", "LineEdit", Color(0.56, 0.50, 0.42, 0.80))
	th.set_color("caret_color", "LineEdit", GOLD)
	th.set_color("selection_color", "LineEdit", Color(0.58, 0.44, 0.22, 0.55))

	# 4. HSlider: recessed forged-iron channel + antique-gold fill + hammered bronze shield grabber
	var sl_track: PaintedPanelStyle = make_pill_style(Color(0.07, 0.058, 0.046, 0.96), BORDER_MUTED, 0.0, 3.0)
	sl_track.inset = true
	sl_track.chamfer = 1.5
	var sl_fill: PaintedPanelStyle = make_pill_style(Color(0.62, 0.48, 0.24, 0.96), GOLD, 0.0, 3.0)
	sl_fill.chamfer = 1.5
	var sl_fill_hi: PaintedPanelStyle = make_pill_style(Color(0.76, 0.58, 0.28, 0.98), GOLD.lightened(0.14), 0.0, 3.0)
	sl_fill_hi.chamfer = 1.5
	th.set_stylebox("slider", "HSlider", sl_track)
	th.set_stylebox("grabber_area", "HSlider", sl_fill)
	th.set_stylebox("grabber_area_highlight", "HSlider", sl_fill_hi)
	th.set_icon("grabber", "HSlider", _make_slider_grabber_texture(false, false))
	th.set_icon("grabber_highlight", "HSlider", _make_slider_grabber_texture(true, false))
	th.set_icon("grabber_disabled", "HSlider", _make_slider_grabber_texture(false, true))

	# 5. VScrollBar & HScrollBar: slim wrought-iron channel + antique-bronze thumb
	var sb_rail: PaintedPanelStyle = make_pill_style(Color(0.06, 0.05, 0.04, 0.88), Color(0.24, 0.20, 0.15, 0.72), 4.0, 4.0)
	sb_rail.chamfer = 1.0
	var sb_grab: PaintedPanelStyle = make_pill_style(Color(0.36, 0.29, 0.20, 0.95), BORDER_MUTED, 4.0, 4.0)
	sb_grab.chamfer = 1.5
	var sb_grab_hi: PaintedPanelStyle = make_pill_style(Color(0.50, 0.40, 0.26, 0.98), GOLD, 4.0, 4.0)
	sb_grab_hi.chamfer = 1.5
	var sb_grab_pr: PaintedPanelStyle = make_pill_style(Color(0.30, 0.23, 0.14, 0.98), GOLD, 4.0, 4.0)
	sb_grab_pr.chamfer = 1.5
	sb_grab_pr.inset = true
	for sb_type: String in ["VScrollBar", "HScrollBar"]:
		th.set_stylebox("scroll", sb_type, sb_rail)
		th.set_stylebox("scroll_focus", sb_type, sb_rail)
		th.set_stylebox("grabber", sb_type, sb_grab)
		th.set_stylebox("grabber_highlight", sb_type, sb_grab_hi)
		th.set_stylebox("grabber_pressed", sb_type, sb_grab_pr)

	# 6. Tooltip & Default Button Focus Suppression
	th.set_stylebox("panel", "TooltipPanel", make_parchment_style(10.0, 6.0, Color(0.36, 0.25, 0.14, 1.0), 1))
	th.set_color("font_color", "TooltipLabel", TEXT_INK)
	th.set_constant("outline_size", "TooltipLabel", 0)
	th.set_stylebox("focus", "Button", empty_focus)
	th.set_stylebox("normal", "Button", make_pill_style(Color(0.19, 0.155, 0.118, 0.96), BORDER_MUTED, 10.0, 4.0))
	th.set_stylebox("hover", "Button", make_pill_style(Color(0.26, 0.21, 0.15, 0.98), GOLD, 10.0, 4.0))
	var btn_pr: PaintedPanelStyle = make_pill_style(Color(0.14, 0.115, 0.088, 0.98), GOLD, 10.0, 4.0)
	btn_pr.inset = true
	th.set_stylebox("pressed", "Button", btn_pr)
	th.set_stylebox("disabled", "Button", make_pill_style(Color(0.115, 0.10, 0.085, 0.68), Color(0.26, 0.23, 0.19, 0.55), 10.0, 4.0))
	th.set_color("font_color", "Button", TEXT_MAIN)
	th.set_color("font_hover_color", "Button", Color(1.0, 0.93, 0.78))
	th.set_color("font_pressed_color", "Button", GOLD)
	th.set_color("font_disabled_color", "Button", Color(0.48, 0.44, 0.38))

	_global_theme = th
	return _global_theme


static func _make_checkbox_texture(checked: bool, disabled: bool) -> ImageTexture:
	var sz: int = 18
	var img: Image = Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.0, 0.0, 0.0, 0.0))
	var ink: Color = Color(0.04, 0.03, 0.02, 0.98)
	var rim_hi: Color = Color(0.86, 0.69, 0.38, 1.0) if checked else Color(0.68, 0.55, 0.36, 0.98)
	var rim_lo: Color = Color(0.56, 0.43, 0.22, 1.0) if checked else Color(0.44, 0.35, 0.23, 0.98)
	var fill_bg: Color = Color(0.32, 0.23, 0.12, 0.98) if checked else Color(0.10, 0.082, 0.064, 0.98)
	var inner_sh: Color = Color(0.05, 0.04, 0.03, 0.78)
	if disabled:
		rim_hi = Color(0.42, 0.38, 0.33, 0.75)
		rim_lo = Color(0.28, 0.25, 0.22, 0.75)
		fill_bg = Color(0.12, 0.11, 0.095, 0.65)
	for y: int in range(sz):
		for x: int in range(sz):
			var corner: bool = (x == 0 or x == sz - 1) and (y == 0 or y == sz - 1)
			if corner:
				continue
			var outer_edge: bool = x == 0 or x == sz - 1 or y == 0 or y == sz - 1 or ((x == 1 or x == sz - 2) and (y == 1 or y == sz - 2))
			if outer_edge:
				img.set_pixel(x, y, ink)
			elif x == 1 or y == 1 or x == 2 or y == 2:
				var is_top_left: bool = (x <= 2 and y <= sz - 3) or (y <= 2 and x <= sz - 3)
				img.set_pixel(x, y, rim_hi if is_top_left else rim_lo)
			elif x >= sz - 3 or y >= sz - 3:
				img.set_pixel(x, y, rim_lo)
			elif x == 3 or y == 3:
				img.set_pixel(x, y, inner_sh)
			else:
				img.set_pixel(x, y, fill_bg)
	if checked:
		var mark_col: Color = Color(0.98, 0.91, 0.68, 1.0) if not disabled else Color(0.62, 0.58, 0.50, 0.82)
		var mark_sh: Color = Color(0.04, 0.03, 0.02, 0.92)
		var pts: Array[Vector2i] = [
			Vector2i(4, 9), Vector2i(5, 10), Vector2i(6, 11), Vector2i(7, 12),
			Vector2i(8, 11), Vector2i(9, 10), Vector2i(10, 9), Vector2i(11, 8),
			Vector2i(12, 7), Vector2i(13, 6), Vector2i(14, 5),
		]
		for pt: Vector2i in pts:
			for dy: int in range(0, 3):
				var sy: int = pt.y + dy
				if pt.x >= 2 and pt.x < sz - 2 and sy >= 2 and sy < sz - 2:
					img.set_pixel(pt.x, sy, mark_sh)
		for pt: Vector2i in pts:
			for dy: int in range(-1, 2):
				var sy: int = pt.y + dy
				if pt.x >= 2 and pt.x < sz - 2 and sy >= 2 and sy < sz - 2:
					img.set_pixel(pt.x, sy, mark_col)
	return ImageTexture.create_from_image(img)


static func _make_dropdown_arrow_texture() -> ImageTexture:
	var w: int = 12
	var h: int = 8
	var img: Image = Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.0, 0.0, 0.0, 0.0))
	var ink: Color = Color(0.04, 0.03, 0.02, 0.92)
	var gold_c: Color = Color(0.86, 0.70, 0.40, 1.0)
	for row: int in range(1, 6):
		var x0: int = row
		var x1: int = w - 1 - row
		for x: int in range(x0, x1 + 1):
			if row + 1 < h:
				img.set_pixel(x, row + 1, ink)
			img.set_pixel(x, row, gold_c)
	return ImageTexture.create_from_image(img)


static func _make_slider_grabber_texture(highlight: bool, disabled: bool) -> ImageTexture:
	var w: int = 14
	var h: int = 18
	var img: Image = Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.0, 0.0, 0.0, 0.0))
	var ink: Color = Color(0.04, 0.03, 0.02, 0.96)
	var rim: Color = Color(0.92, 0.76, 0.44, 1.0) if highlight else Color(0.74, 0.58, 0.34, 1.0)
	var body: Color = Color(0.46, 0.35, 0.19, 1.0) if highlight else Color(0.30, 0.23, 0.14, 1.0)
	if disabled:
		rim = Color(0.42, 0.38, 0.34, 0.78)
		body = Color(0.20, 0.18, 0.16, 0.78)
	for y: int in range(1, h - 1):
		var inset_x: int = 1
		if y <= 2:
			inset_x = 3 - y
		elif y >= h - 4:
			inset_x = y - (h - 4) + 1
		for x: int in range(inset_x, w - inset_x):
			var border_px: bool = (x == inset_x or x == w - inset_x - 1 or y == 1 or y == h - 2)
			var rim_px: bool = (x == inset_x + 1 or x == w - inset_x - 2 or y == 2 or y == h - 3)
			if border_px:
				img.set_pixel(x, y, ink)
			elif rim_px:
				img.set_pixel(x, y, rim)
			else:
				img.set_pixel(x, y, body)
	# Center forged rivet dot
	img.set_pixel(w / 2, h / 2, rim.lightened(0.20))
	img.set_pixel(w / 2 - 1, h / 2, rim.lightened(0.20))
	return ImageTexture.create_from_image(img)
