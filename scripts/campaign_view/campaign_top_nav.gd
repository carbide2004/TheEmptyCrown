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
var _tab_dots: Dictionary[String, UITheme.NotifDot] = {}


static func compute_shell_size(vp: Vector2) -> Vector2:
	return Vector2(
		minf(1380.0, maxf(920.0, vp.x - 44.0)),
		minf(800.0, maxf(580.0, vp.y - 40.0))
	)


func _ready() -> void:
	name = "CampaignTopNav"
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var bar_sb: PaintedPanelStyle = UITheme.make_hud_wing_style(
		Color(0.095, 0.080, 0.064, 0.97),
		UITheme.GOLD,
		16.0,
		7.0
	)
	bar_sb.border_color = UITheme.GOLD.darkened(0.18)
	add_theme_stylebox_override("panel", bar_sb)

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
		UITheme.apply_tab_style(btn, false, UITheme.GOLD, 12.0, 6.0)
		var tid_cap: String = tid
		btn.pressed.connect(func() -> void: tab_selected.emit(tid_cap))
		hb.add_child(btn)
		_tab_buttons[tid] = btn

		var dot: UITheme.NotifDot = UITheme.make_notif_dot(Color(0.36, 0.88, 0.50, 1.0))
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
	UITheme.apply_tab_style(btn_close, false, UITheme.GOLD, 10.0, 5.0)
	btn_close.pressed.connect(func() -> void: close_requested.emit())
	hb.add_child(btn_close)

	if not _active_tab.is_empty():
		set_active_tab(_active_tab)


func set_active_tab(tab_id: String) -> void:
	_active_tab = tab_id
	for tid: String in _tab_buttons.keys():
		var btn: Button = _tab_buttons[tid]
		var is_act: bool = (tid == tab_id)
		UITheme.apply_tab_style(btn, is_act, UITheme.GOLD, 12.0, 6.0)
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
	var dot: UITheme.NotifDot = _tab_dots[tab_id]
	dot.dot_color = color
	if dot.visible != show_badge:
		dot.visible = show_badge


func set_management_tabs_visible(show_tabs: bool) -> void:
	for tid: String in [TAB_CHARACTER, TAB_PARTY, TAB_KINGDOM, TAB_JOURNAL]:
		if _tab_buttons.has(tid):
			var btn: Button = _tab_buttons[tid]
			btn.visible = show_tabs
			btn.disabled = not show_tabs


func are_management_tabs_visible() -> bool:
	for tid: String in [TAB_CHARACTER, TAB_PARTY, TAB_KINGDOM, TAB_JOURNAL]:
		if _tab_buttons.has(tid):
			var btn: Button = _tab_buttons[tid]
			if btn.visible and not btn.disabled:
				return true
	return false
