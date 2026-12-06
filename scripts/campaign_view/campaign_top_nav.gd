class_name CampaignTopNav
extends PanelContainer
## Reusable Bannerlord-style unified top navigation ribbon for full-screen campaign modals.
## Provides instant switching between Character (C), Party (P), Kingdom (K), Journal (J),
## and Encyclopedia (N), plus optional notification dots and a right-aligned Esc close button.

signal tab_selected(tab_id: String)
signal close_requested()

const TAB_CHARACTER: String = "character"
const TAB_PARTY: String = "party"
const TAB_KINGDOM: String = "kingdom"
const TAB_JOURNAL: String = "journal"
const TAB_ENCYCLOPEDIA: String = "encyclopedia"

const TAB_SPECS: Array[Array] = [
	[TAB_CHARACTER, "角色 C", "character"],
	[TAB_PARTY, "部队 P", "party"],
	[TAB_KINGDOM, "王国 K", "kingdom"],
	[TAB_JOURNAL, "任务 J", "journal"],
	[TAB_ENCYCLOPEDIA, "百科 N", "encyclopedia"],
]

var _active_tab: String = ""
var _tab_buttons: Dictionary[String, Button] = {}
var _tab_dots: Dictionary[String, _NavBadgeDot] = {}
var _style_tab_idle: StyleBoxFlat
var _style_tab_hover: StyleBoxFlat
var _style_tab_active: StyleBoxFlat


static func compute_shell_size(vp: Vector2) -> Vector2:
	return Vector2(
		minf(1380.0, maxf(920.0, vp.x - 44.0)),
		minf(800.0, maxf(580.0, vp.y - 40.0))
	)


func _ready() -> void:
	name = "CampaignTopNav"
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var bar_sb: StyleBoxFlat = StyleBoxFlat.new()
	bar_sb.bg_color = Color(0.068, 0.058, 0.047, 0.97)
	bar_sb.border_color = UITheme.GOLD
	bar_sb.border_width_bottom = 2
	bar_sb.border_width_top = 0
	bar_sb.corner_radius_top_left = 4
	bar_sb.corner_radius_top_right = 4
	bar_sb.content_margin_left = 16.0
	bar_sb.content_margin_right = 14.0
	bar_sb.content_margin_top = 7.0
	bar_sb.content_margin_bottom = 7.0
	add_theme_stylebox_override("panel", bar_sb)

	_style_tab_idle = StyleBoxFlat.new()
	_style_tab_idle.bg_color = Color(0.115, 0.096, 0.078, 0.50)
	_style_tab_idle.border_color = Color(0.40, 0.33, 0.23, 0.42)
	_style_tab_idle.border_width_bottom = 2
	_style_tab_idle.corner_radius_top_left = 3
	_style_tab_idle.corner_radius_top_right = 3
	_style_tab_idle.content_margin_left = 12.0
	_style_tab_idle.content_margin_right = 12.0
	_style_tab_idle.content_margin_top = 5.0
	_style_tab_idle.content_margin_bottom = 5.0

	_style_tab_hover = StyleBoxFlat.new()
	_style_tab_hover.bg_color = Color(0.24, 0.185, 0.115, 0.84)
	_style_tab_hover.border_color = UITheme.GOLD.darkened(0.06)
	_style_tab_hover.border_width_bottom = 2
	_style_tab_hover.corner_radius_top_left = 3
	_style_tab_hover.corner_radius_top_right = 3
	_style_tab_hover.content_margin_left = 12.0
	_style_tab_hover.content_margin_right = 12.0
	_style_tab_hover.content_margin_top = 5.0
	_style_tab_hover.content_margin_bottom = 5.0

	_style_tab_active = StyleBoxFlat.new()
	_style_tab_active.bg_color = Color(0.30, 0.225, 0.115, 0.94)
	_style_tab_active.border_color = UITheme.GOLD.lightened(0.16)
	_style_tab_active.border_width_left = 1
	_style_tab_active.border_width_right = 1
	_style_tab_active.border_width_top = 1
	_style_tab_active.border_width_bottom = 3
	_style_tab_active.corner_radius_top_left = 4
	_style_tab_active.corner_radius_top_right = 4
	_style_tab_active.content_margin_left = 12.0
	_style_tab_active.content_margin_right = 12.0
	_style_tab_active.content_margin_top = 5.0
	_style_tab_active.content_margin_bottom = 5.0

	_build_ui()


func _build_ui() -> void:
	var hb: HBoxContainer = HBoxContainer.new()
	hb.add_theme_constant_override("separation", 8)
	hb.alignment = BoxContainer.ALIGNMENT_CENTER
	add_child(hb)

	# Left balance spacer so primary tabs stay centered relative to right close button
	var left_sp: Control = Control.new()
	left_sp.custom_minimum_size = Vector2(96.0, 0.0)
	left_sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.add_child(left_sp)

	for spec: Array in TAB_SPECS:
		var tid: String = String(spec[0])
		var label_zh: String = String(spec[1])
		var icon_id: String = String(spec[2])
		var btn: Button = UITheme.make_icon_button(icon_id, label_zh, Vector2(114.0, 35.0), 13, 15.0, UITheme.GOLD)
		btn.name = "TopNavTab_" + tid
		btn.add_theme_stylebox_override("normal", _style_tab_idle)
		btn.add_theme_stylebox_override("hover", _style_tab_hover)
		btn.add_theme_stylebox_override("pressed", _style_tab_active)
		var tid_cap: String = tid
		btn.pressed.connect(func() -> void: tab_selected.emit(tid_cap))
		hb.add_child(btn)
		_tab_buttons[tid] = btn

		var dot: _NavBadgeDot = _NavBadgeDot.new()
		dot.anchor_left = 1.0
		dot.anchor_right = 1.0
		dot.anchor_top = 0.0
		dot.anchor_bottom = 0.0
		dot.offset_left = -12.0
		dot.offset_right = -2.0
		dot.offset_top = 2.0
		dot.offset_bottom = 12.0
		dot.visible = false
		btn.add_child(dot)
		_tab_dots[tid] = dot

	var right_sp: Control = Control.new()
	right_sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.add_child(right_sp)

	var btn_close: Button = UITheme.make_button("✕ 关闭 (Esc)", Vector2(104.0, 32.0), 12)
	btn_close.name = "TopNavCloseButton"
	btn_close.tooltip_text = "关闭界面并返回沙盘 (Esc)"
	btn_close.add_theme_stylebox_override("normal", _style_tab_idle)
	btn_close.add_theme_stylebox_override("hover", _style_tab_hover)
	btn_close.add_theme_stylebox_override("pressed", _style_tab_active)
	btn_close.add_theme_color_override("font_color", UITheme.TEXT_DIM)
	btn_close.add_theme_color_override("font_hover_color", Color(1.0, 0.94, 0.78))
	btn_close.pressed.connect(func() -> void: close_requested.emit())
	hb.add_child(btn_close)

	if not _active_tab.is_empty():
		set_active_tab(_active_tab)


func set_active_tab(tab_id: String) -> void:
	_active_tab = tab_id
	for tid: String in _tab_buttons.keys():
		var btn: Button = _tab_buttons[tid]
		var is_act: bool = (tid == tab_id)
		btn.add_theme_stylebox_override("normal", _style_tab_active if is_act else _style_tab_idle)
		var txt_col: Color = Color(1.0, 0.95, 0.78) if is_act else UITheme.TEXT_MAIN
		var ic_col: Color = UITheme.GOLD.lightened(0.20) if is_act else UITheme.GOLD.darkened(0.10)
		if btn.has_meta("ui_label"):
			var lbl: Label = btn.get_meta("ui_label") as Label
			if lbl != null:
				lbl.add_theme_color_override("font_color", txt_col)
		if btn.has_meta("ui_icon"):
			var ic: UIIcon = btn.get_meta("ui_icon") as UIIcon
			if ic != null:
				ic.tint = ic_col


func set_badge(tab_id: String, show_badge: bool, color: Color = Color(0.36, 0.88, 0.50, 1.0)) -> void:
	set_tab_badge(tab_id, show_badge, color)


func set_tab_badge(tab_id: String, show_badge: bool, color: Color = Color(0.36, 0.88, 0.50, 1.0)) -> void:
	if not _tab_dots.has(tab_id):
		return
	var dot: _NavBadgeDot = _tab_dots[tab_id]
	dot.dot_color = color
	dot.visible = show_badge


class _NavBadgeDot extends Control:
	var dot_color: Color = Color(0.36, 0.88, 0.50, 1.0):
		set(v):
			dot_color = v
			queue_redraw()

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var c: Vector2 = size * 0.5
		var r: float = minf(size.x, size.y) * 0.42
		draw_circle(c, r + 1.2, Color(0.05, 0.04, 0.03, 0.95))
		draw_circle(c, r, dot_color)
