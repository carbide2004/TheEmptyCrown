class_name CampaignEndingModal
extends Control

signal finished()

var _world: CampaignWorld
var _title: Label
var _summary: Label
var _days: Label
var _battles: Label
var _towns: Label
var _forts: Label
var _continue: Button


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var backdrop: ColorRect = ColorRect.new()
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.color = Color(0.035, 0.028, 0.02, 0.78)
	add_child(backdrop)
	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel: PanelContainer = PanelContainer.new()
	panel.name = "EndingCard"
	panel.custom_minimum_size.x = 750
	panel.add_theme_stylebox_override("panel", UITheme.make_panel_style(UITheme.BG_DARK, UITheme.GOLD, 2, 7, 25, 23))
	center.add_child(panel)
	var stack: VBoxContainer = VBoxContainer.new()
	stack.add_theme_constant_override("separation", 16)
	panel.add_child(stack)
	stack.add_child(_centered("战役终章", 15, UITheme.TEXT_DIM))
	_title = _centered("", 35, UITheme.GOLD)
	stack.add_child(_title)
	_summary = _centered("", 17, UITheme.TEXT_MAIN)
	_summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	stack.add_child(_summary)
	stack.add_child(HSeparator.new())
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	stack.add_child(row)
	_days = _metric(row, "达成日")
	_battles = _metric(row, "参战次数")
	_towns = _metric(row, "控制城镇 / 全部")
	_forts = _metric(row, "控制城池")
	stack.add_child(HSeparator.new())
	stack.add_child(_centered("终局达成后，仍可在这片大陆继续征途。", 14, UITheme.TEXT_DIM))
	_continue = UITheme.make_button("继续战役", Vector2(230, 42), 17)
	_continue.focus_mode = Control.FOCUS_ALL
	_continue.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_continue.add_theme_color_override("font_color", UITheme.GOLD)
	_continue.pressed.connect(continue_campaign)
	stack.add_child(_continue)
	hide()


func present(world: CampaignWorld) -> void:
	_world = world
	var summary: Dictionary = world.crown.ending
	_title.text = String(summary["title_zh"])
	_summary.text = String(summary["description_zh"])
	_days.text = "第 %d 天" % int(summary["day"])
	_battles.text = str(summary["battles"])
	_towns.text = "%d / %d" % [int(summary["towns"]), int(summary["all_towns"])]
	_forts.text = str(summary["forts"])
	show()
	_continue.grab_focus()


func continue_campaign() -> void:
	if not visible:
		return
	_world.crown.ending_seen = true
	hide()
	finished.emit()


static func _centered(message: String, font_size: int, color: Color) -> Label:
	var label: Label = UITheme.make_label(message, font_size, color)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return label


static func _metric(row: HBoxContainer, title: String) -> Label:
	var box: VBoxContainer = VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(box)
	var value: Label = _centered("", 23, UITheme.GOLD)
	box.add_child(value)
	box.add_child(_centered(title, 13, UITheme.TEXT_DIM))
	return value
