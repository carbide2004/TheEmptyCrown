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
	[TAB_CHARACTER, "角色 (C)", "character"],
	[TAB_PARTY, "部队 (P)", "party"],
	[TAB_KINGDOM, "王国 (K)", "kingdom"],
	[TAB_JOURNAL, "任务 (J)", "journal"],
	[TAB_ENCYCLOPEDIA, "百科 (N)", "encyclopedia"],
]

var _active_tab: String = ""
var _tab_buttons: Dictionary[String, Button] = {}
var _tab_dots: Dictionary[String, _NavBadgeDot] = {}
var _style_tab_idle: StyleBoxFlat
var _style_tab_hover: StyleBoxFlat
var _style_tab_active: StyleBoxFlat


func _ready() -> void:
	name = "CampaignTopNav"
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var bar_sb: StyleBoxFlat = StyleBoxFlat.new()
	bar_sb.bg_color = Color(0.075, 0.064, 0.052, 0.94)
	bar_sb.border_color = UITheme.GOLD
	bar_sb.border_width_bottom = 2
	bar_sb.content_margin_left = 16.0
	bar_sb.content_margin_right = 14.0
	bar_sb.content_margin_top = 6.0
	bar_sb.content_margin_bottom = 6.0
	add_theme_stylebox_override("panel", bar_sb)

	_style_tab_idle = StyleBoxFlat.new()
	_style_tab_idle.bg_color = Color(0.12, 0.10, 0.08, 0.45)
	_style_tab_idle.border_color = Color(0.42, 0.35, 0.24, 0.55)
	_style_tab_idle.border_width_bottom = 2
	_style_tab_idle.corner_radius_top_left = 3
	_style_tab_idle.corner_radius_top_right = 3
	_style_tab_idle.content_margin_left = 10.0
	_style_tab_idle.content_margin_right = 10.0
	_style_tab_idle.content_margin_top = 4.0
	_style_tab_idle.content_margin_bottom = 4.0

	_style_tab_hover = StyleBoxFlat.new()
	_style_tab_hover.bg_color = Color(0.24, 0.19, 0.12, 0.78)
	_style_tab_hover.border_color = UITheme.GOLD.darkened(0.10)
	_style_tab_hover.border_width_bottom = 2
	_style_tab_hover.corner_radius_top_left = 3
	_style_tab_hover.corner_radius_top_right = 3
	_style_tab_hover.content_margin_left = 10.0
	_style_tab_hover.content_margin_right = 10.0
	_style_tab_hover.content_margin_top = 4.0
	_style_tab_hover.content_margin_bottom = 4.0

	_style_tab_active = StyleBoxFlat.new()
	_style_tab_active.bg_color = Color(0.30, 0.23, 0.12, 0.90)
	_style_tab_active.border_color = UITheme.GOLD.lightened(0.15)
	_style_tab_active.border_width_bottom = 3
	_style_tab_active.corner_radius_top_left = 3
	_style_tab_active.corner_radius_top_right = 3
	_style_tab_active.content_margin_left = 10.0
	_style_tab_active.content_margin_right = 10.0
	_style_tab_active.content_margin_top = 4.0
	_style_tab_active.content_margin_bottom = 4.0

	_build_ui()


func _build_ui() -> void:
	var hb: HBoxContainer = HBoxContainer.new()
	hb.add_theme_constant_override("separation", 8)
	hb.alignment = BoxContainer.ALIGNMENT_CENTER
	add_child(hb)

	var left_sp: Control = Control.new()
	left_sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.add_child(left_sp)

	for spec: Array in TAB_SPECS:
		var tid: String = String(spec[0])
		var label_zh: String = String(spec[1])
		var icon_id: String = String(spec[2])
		var btn: Button = UITheme.make_icon_button(icon_id, label_zh, Vector2(108.0, 34.0), 13, 15.0, UITheme.GOLD)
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

	var btn_close: Button = UITheme.make_icon_button("", "✕ (Esc)", Vector2(78.0, 32.0), 12, 0.0, UITheme.TEXT_DIM)
	btn_close.name = "TopNavCloseButton"
	btn_close.tooltip_text = "关闭界面并返回沙盘 (Esc)"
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
		var txt_col: Color = Color(1.0, 0.94, 0.74) if is_act else UITheme.TEXT_MAIN
		var ic_col: Color = UITheme.GOLD.lightened(0.18) if is_act else UITheme.GOLD.darkened(0.08)
		if btn.has_meta("ui_label"):
			var lbl: Label = btn.get_meta("ui_label") as Label
			if lbl != null:
				lbl.add_theme_color_override("font_color", txt_col)
		if btn.has_meta("ui_icon"):
			var ic: UIIcon = btn.get_meta("ui_icon") as UIIcon
			if ic != null:
				ic.tint = ic_col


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
