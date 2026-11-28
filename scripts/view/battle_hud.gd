class_name BattleHUD
extends CanvasLayer
## Clean Medieval RTS HUD built procedurally in GDScript.
## Includes Top War Balance Bar, Bottom Squad Command Cards, Formation & Commander Skill Bar,
## Toggleable Controls Help Card, Box-Selection Marquee Overlay, Callout Banner, and Result Modal.

signal squad_card_clicked(squad_id: int, shift_held: bool, double_click: bool)
signal formation_requested(formation_id: String)
signal skill_requested(skill_id: String)
signal pause_toggled()
signal speed_toggled()
signal restart_requested()

const COLOR_BG_DARK: Color = Color(0.11, 0.10, 0.09, 0.90)
const COLOR_BG_PANEL: Color = Color(0.16, 0.14, 0.12, 0.92)
const COLOR_BORDER_GOLD: Color = Color(0.76, 0.61, 0.28, 0.95)
const COLOR_BORDER_MUTED: Color = Color(0.42, 0.36, 0.26, 0.85)
const COLOR_TEXT_MAIN: Color = Color(0.95, 0.92, 0.84, 1.0)
const COLOR_TEXT_DIM: Color = Color(0.74, 0.69, 0.60, 1.0)

# Box selection overlay child class
class BoxSelectOverlay extends Control:
	var active: bool = false
	var rect: Rect2 = Rect2()

	func _draw() -> void:
		if not active:
			return
		draw_rect(rect, Color(0.85, 0.70, 0.30, 0.18), true)
		draw_rect(rect, Color(0.95, 0.82, 0.42, 0.95), false, 2.0)

var _root: Control
var _box_overlay: BoxSelectOverlay

# Top war balance bar widgets
var _lbl_team0_name: Label
var _lbl_team0_count: Label
var _lbl_team1_name: Label
var _lbl_team1_count: Label
var _bar_team0_fill: ColorRect
var _bar_team1_fill: ColorRect
var _bar_team0_morale: ProgressBar
var _bar_team1_morale: ProgressBar
var _lbl_timer: Label
var _lbl_fps: Label
var _btn_pause: Button
var _btn_speed: Button
var _btn_help: Button

# Cached reusable StyleBoxes (eliminates per-frame StyleBoxFlat allocations & layout invalidation)
var _style_form_normal: StyleBoxFlat
var _style_form_active: StyleBoxFlat
var _style_card_normal: StyleBoxFlat
var _style_card_selected: StyleBoxFlat
var _style_card_routing: StyleBoxFlat
var _style_card_dead: StyleBoxFlat
var _last_active_form: String = "__init__"

# Help card
var _help_panel: PanelContainer

# Toast callout
var _callout_panel: PanelContainer
var _callout_label: Label
var _callout_timer: float = 0.0

# Bottom action bar
var _form_buttons: Dictionary = {} # form_id -> Button
var _btn_skill_hold: Button
var _btn_skill_charge: Button

# Bottom squad cards
var _cards_hbox: HBoxContainer
var _card_widgets: Dictionary = {} # squad_id -> Dictionary of refs
var _last_card_click_id: int = -1
var _last_card_click_time: float = 0.0

# Result modal
var _result_backdrop: ColorRect
var _result_title: Label
var _result_summary: Label
var _result_rows_vbox: VBoxContainer


func _ready() -> void:
	layer = 10
	_style_form_normal = _make_panel_style(COLOR_BG_PANEL, COLOR_BORDER_MUTED, 1)
	_style_form_active = _make_panel_style(Color(0.32, 0.25, 0.14, 0.96), COLOR_BORDER_GOLD, 2)
	_style_card_normal = _make_panel_style(COLOR_BG_PANEL, COLOR_BORDER_MUTED, 1)
	_style_card_selected = _make_panel_style(Color(0.26, 0.21, 0.13, 0.96), COLOR_BORDER_GOLD, 3)
	_style_card_routing = _make_panel_style(Color(0.28, 0.14, 0.14, 0.92), Color(0.92, 0.88, 0.82, 0.95), 2)
	_style_card_dead = _make_panel_style(Color(0.10, 0.09, 0.09, 0.65), COLOR_BORDER_MUTED, 1)
	_build_ui()


func _process(delta: float) -> void:
	if _callout_timer > 0.0:
		_callout_timer -= delta
		if _callout_timer <= 0.0:
			_callout_panel.visible = false
		elif _callout_timer < 0.5:
			_callout_panel.modulate.a = clampf(_callout_timer / 0.5, 0.0, 1.0)


func show_callout(text: String, accent_color: Color = COLOR_BORDER_GOLD, duration: float = 2.6) -> void:
	_callout_label.text = text
	_callout_label.add_theme_color_override("font_color", accent_color)
	_callout_panel.visible = true
	_callout_panel.modulate.a = 1.0
	_callout_timer = duration


func set_box_select(active: bool, rect: Rect2 = Rect2()) -> void:
	_box_overlay.active = active
	_box_overlay.rect = rect
	_box_overlay.queue_redraw()


func toggle_help() -> void:
	_help_panel.visible = not _help_panel.visible


func hide_result_modal() -> void:
	_result_backdrop.visible = false


func setup_for_battle(world: BattleWorld, unit_textures: Dictionary) -> void:
	hide_result_modal()
	_last_active_form = "__init__"

	# Faction headers & colors
	var f0_id: String = String(world.setup.team_factions.get(0, "aurelia"))
	var f1_id: String = String(world.setup.team_factions.get(1, "greystone"))
	var f0: Dictionary = world.registry.get_faction(f0_id)
	var f1: Dictionary = world.registry.get_faction(f1_id)

	var c0: Color = Color.from_string(String(f0.get("primary_color", "#9E2A2B")), Color(0.62, 0.16, 0.17))
	var c1: Color = Color.from_string(String(f1.get("primary_color", "#2D5A3D")), Color(0.18, 0.35, 0.24))
	var c0_sec: Color = Color.from_string(String(f0.get("secondary_color", "#D4A338")), COLOR_BORDER_GOLD)

	_lbl_team0_name.text = String(f0.get("name_zh", "奥瑞恩王国"))
	_lbl_team1_name.text = String(f1.get("name_zh", "格雷石共和国"))
	_lbl_team0_name.add_theme_color_override("font_color", c0_sec)
	_lbl_team1_name.add_theme_color_override("font_color", Color(0.68, 0.85, 0.72))
	_bar_team0_fill.color = c0
	_bar_team1_fill.color = c1

	# Rebuild player squad command cards
	for child in _cards_hbox.get_children():
		child.queue_free()
	_card_widgets.clear()

	var hotkey_idx: int = 1
	for sq in world.squads:
		if sq.team != 0:
			continue
		var tex: Texture2D = unit_textures.get(sq.unit_id, null) as Texture2D
		var card_info: Dictionary = _create_squad_card(sq, hotkey_idx, c0, c0_sec, tex)
		_card_widgets[sq.id] = card_info
		hotkey_idx += 1


func refresh_state(
	world: BattleWorld,
	selected_ids: Array[int],
	paused: bool,
	time_scale: float
) -> void:
	# 1. Top war balance bar
	var t0_alive: int = world.get_team_alive_count(0)
	var t1_alive: int = world.get_team_alive_count(1)
	var t0_init: int = maxi(1, world.get_team_initial_count(0))
	var t1_init: int = maxi(1, world.get_team_initial_count(1))
	var total_alive: int = maxi(1, t0_alive + t1_alive)

	_lbl_team0_count.text = "%d / %d" % [t0_alive, t0_init]
	_lbl_team1_count.text = "%d / %d" % [t1_alive, t1_init]

	var ratio_0: float = float(t0_alive) / float(total_alive)
	_bar_team0_fill.size_flags_stretch_ratio = maxf(0.02, ratio_0)
	_bar_team1_fill.size_flags_stretch_ratio = maxf(0.02, 1.0 - ratio_0)

	_bar_team0_morale.value = world.get_team_average_morale(0)
	_bar_team1_morale.value = world.get_team_average_morale(1)

	var mins: int = int(world.elapsed_time) / 60
	var secs: int = int(world.elapsed_time) % 60
	_lbl_timer.text = "%02d:%02d" % [mins, secs]
	_lbl_fps.text = "%d FPS" % Engine.get_frames_per_second()
	_btn_pause.text = "▶ 继续" if paused else "⏸ 暂停"
	_btn_speed.text = "2x 速度" if time_scale > 1.5 else "1x 速度"

	# 2. Formation buttons active highlight (only update style when active formation changes)
	var active_form: String = ""
	if not selected_ids.is_empty():
		var first_sq: SquadSim = world.get_squad(selected_ids[0])
		if first_sq != null:
			active_form = first_sq.formation_id

	if active_form != _last_active_form:
		_last_active_form = active_form
		for fid in _form_buttons.keys():
			var btn: Button = _form_buttons[fid] as Button
			var is_active: bool = (String(fid) == active_form)
			btn.add_theme_stylebox_override("normal", _style_form_active if is_active else _style_form_normal)

	# 3. Commander skill cooldowns
	var cd_hold: float = world.get_skill_cooldown(0, "hold")
	var cd_charge: float = world.get_skill_cooldown(0, "charge")
	_btn_skill_hold.disabled = cd_hold > 0.05 or world.battle_over
	_btn_skill_hold.text = "[Q] 坚守阵线 (%ds)" % int(ceil(cd_hold)) if cd_hold > 0.05 else "[Q] 坚守阵线"
	_btn_skill_charge.disabled = cd_charge > 0.05 or world.battle_over
	_btn_skill_charge.text = "[E] 全军冲锋 (%ds)" % int(ceil(cd_charge)) if cd_charge > 0.05 else "[E] 全军冲锋"

	# 4. Squad cards (reuse cached StyleBoxes & skip redundant theme overrides)
	for sq_id_var in _card_widgets.keys():
		var sq_id: int = int(sq_id_var)
		var sq: SquadSim = world.get_squad(sq_id)
		if sq == null:
			continue
		var w: Dictionary = _card_widgets[sq_id] as Dictionary
		var panel: PanelContainer = w["panel"] as PanelContainer
		var lbl_count: Label = w["count"] as Label
		var lbl_order: Label = w["order"] as Label
		var bar_morale: ProgressBar = w["morale"] as ProgressBar

		var alive_n: int = sq.get_alive_count()
		lbl_count.text = "%d/%d" % [alive_n, sq.initial_count]
		lbl_order.text = sq.get_order_label_zh()
		bar_morale.value = sq.morale

		var is_sel: bool = selected_ids.has(sq_id)
		var is_routing: bool = (sq.order == SquadSim.Order.ROUTING)
		var is_dead: bool = (alive_n <= 0)

		var visual_state: int = 0
		if is_dead:
			visual_state = 3
		elif is_routing:
			visual_state = 2
		elif is_sel:
			visual_state = 1

		if visual_state != int(w.get("last_state", -1)):
			w["last_state"] = visual_state
			match visual_state:
				3:
					panel.add_theme_stylebox_override("panel", _style_card_dead)
					panel.modulate = Color(0.55, 0.55, 0.55, 0.85)
				2:
					panel.add_theme_stylebox_override("panel", _style_card_routing)
					panel.modulate = Color.WHITE
				1:
					panel.add_theme_stylebox_override("panel", _style_card_selected)
					panel.modulate = Color.WHITE
				_:
					panel.add_theme_stylebox_override("panel", _style_card_normal)
					panel.modulate = Color.WHITE

		var order_color_key: int = 2 if is_routing else (1 if sq.order == SquadSim.Order.CHARGE else 0)
		if order_color_key != int(w.get("last_order_col", -1)):
			w["last_order_col"] = order_color_key
			if order_color_key == 2:
				lbl_order.add_theme_color_override("font_color", Color(1.0, 0.45, 0.45))
			elif order_color_key == 1:
				lbl_order.add_theme_color_override("font_color", Color(1.0, 0.78, 0.35))
			else:
				lbl_order.add_theme_color_override("font_color", COLOR_TEXT_DIM)


func show_result_modal(result: BattleResult, registry: DataRegistry) -> void:
	_result_backdrop.visible = true

	var f0_id: String = String(result.team_factions.get(0, "aurelia"))
	var f1_id: String = String(result.team_factions.get(1, "greystone"))
	var f0_name: String = String(registry.get_faction(f0_id).get("name_zh", "奥瑞恩王国"))
	var f1_name: String = String(registry.get_faction(f1_id).get("name_zh", "格雷石共和国"))

	if result.winner_team == 0:
		_result_title.text = "⚔ 大获全胜 — %s 凯旋" % f0_name
		_result_title.add_theme_color_override("font_color", Color(0.95, 0.80, 0.36))
	elif result.winner_team == 1:
		_result_title.text = "☠ 遗憾败北 — %s 击溃我军" % f1_name
		_result_title.add_theme_color_override("font_color", Color(0.90, 0.38, 0.35))
	else:
		_result_title.text = "⚖ 惨烈平局"
		_result_title.add_theme_color_override("font_color", COLOR_TEXT_MAIN)

	var t0: Dictionary = result.team_totals.get(0, {}) as Dictionary
	var t1: Dictionary = result.team_totals.get(1, {}) as Dictionary
	var mins: int = int(result.elapsed_time) / 60
	var secs: int = int(result.elapsed_time) % 60

	_result_summary.text = (
		"战斗耗时 %02d:%02d   |   我军生还 %d/%d（阵亡 %d · 溃逃 %d · 击杀 %d · 获得经验 +%d XP）\n"
		+ "敌军（%s）生还 %d/%d（阵亡 %d · 溃逃 %d · 击杀 %d）"
	) % [
		mins, secs,
		int(t0.get("survivors", 0)), int(t0.get("initial", 0)),
		int(t0.get("casualties", 0)), int(t0.get("routed", 0)),
		int(t0.get("kills", 0)), int(t0.get("xp", 0)),
		f1_name,
		int(t1.get("survivors", 0)), int(t1.get("initial", 0)),
		int(t1.get("casualties", 0)), int(t1.get("routed", 0)),
		int(t1.get("kills", 0)),
	]

	for child in _result_rows_vbox.get_children():
		child.queue_free()

	# Header row
	_add_result_row("我军编制", "生还/初始", "阵亡", "溃逃", "击杀", "经验 XP", true)
	for sq_res in result.squad_results:
		if int(sq_res.get("team", 0)) != 0:
			continue
		var prefix: String = "★ " if bool(sq_res.get("is_commander", false)) else ""
		_add_result_row(
			prefix + String(sq_res.get("name_zh", "")),
			"%d / %d" % [int(sq_res.get("survivors", 0)), int(sq_res.get("initial", 0))],
			str(int(sq_res.get("casualties", 0))),
			str(int(sq_res.get("routed", 0))),
			str(int(sq_res.get("kills", 0))),
			"+%d" % int(sq_res.get("xp", 0)),
			false
		)


func _build_ui() -> void:
	_root = Control.new()
	_root.name = "HUDRoot"
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	# Box-selection overlay
	_box_overlay = BoxSelectOverlay.new()
	_box_overlay.name = "BoxSelectOverlay"
	_box_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_box_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_box_overlay)

	_build_top_bar()
	_build_help_card()
	_build_callout_banner()
	_build_bottom_dock()
	_build_result_modal()


func _build_top_bar() -> void:
	var top_anchor: CenterContainer = CenterContainer.new()
	top_anchor.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top_anchor.offset_top = 10.0
	top_anchor.offset_bottom = 86.0
	top_anchor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(top_anchor)

	var bar_panel: PanelContainer = PanelContainer.new()
	bar_panel.custom_minimum_size = Vector2(920.0, 68.0)
	bar_panel.add_theme_stylebox_override("panel", _make_panel_style(COLOR_BG_DARK, COLOR_BORDER_GOLD, 2))
	top_anchor.add_child(bar_panel)

	var hbox: HBoxContainer = HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 14)
	bar_panel.add_child(hbox)

	# Team 0 Info
	var t0_box: VBoxContainer = VBoxContainer.new()
	t0_box.custom_minimum_size = Vector2(165.0, 0.0)
	t0_box.alignment = BoxContainer.ALIGNMENT_CENTER
	hbox.add_child(t0_box)

	var t0_top: HBoxContainer = HBoxContainer.new()
	t0_box.add_child(t0_top)
	_lbl_team0_name = _make_label("奥瑞恩王国", 15, COLOR_BORDER_GOLD)
	_lbl_team0_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	t0_top.add_child(_lbl_team0_name)
	_lbl_team0_count = _make_label("112 / 112", 14, COLOR_TEXT_MAIN)
	t0_top.add_child(_lbl_team0_count)

	_bar_team0_morale = _make_morale_bar(Color(0.84, 0.65, 0.25))
	t0_box.add_child(_bar_team0_morale)

	# Center Power Balance + Timer + Speed Controls
	var center_box: VBoxContainer = VBoxContainer.new()
	center_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center_box.alignment = BoxContainer.ALIGNMENT_CENTER
	center_box.add_theme_constant_override("separation", 5)
	hbox.add_child(center_box)

	var power_track: HBoxContainer = HBoxContainer.new()
	power_track.custom_minimum_size = Vector2(360.0, 14.0)
	power_track.add_theme_constant_override("separation", 2)
	center_box.add_child(power_track)

	_bar_team0_fill = ColorRect.new()
	_bar_team0_fill.color = Color(0.62, 0.16, 0.17)
	_bar_team0_fill.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bar_team0_fill.size_flags_vertical = Control.SIZE_EXPAND_FILL
	power_track.add_child(_bar_team0_fill)

	_bar_team1_fill = ColorRect.new()
	_bar_team1_fill.color = Color(0.18, 0.35, 0.24)
	_bar_team1_fill.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bar_team1_fill.size_flags_vertical = Control.SIZE_EXPAND_FILL
	power_track.add_child(_bar_team1_fill)

	var ctrl_row: HBoxContainer = HBoxContainer.new()
	ctrl_row.alignment = BoxContainer.ALIGNMENT_CENTER
	ctrl_row.add_theme_constant_override("separation", 8)
	center_box.add_child(ctrl_row)

	_lbl_timer = _make_label("00:00", 14, COLOR_TEXT_MAIN)
	_lbl_timer.custom_minimum_size = Vector2(52.0, 0.0)
	_lbl_timer.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ctrl_row.add_child(_lbl_timer)

	_lbl_fps = _make_label("60 FPS", 12, COLOR_TEXT_DIM)
	_lbl_fps.custom_minimum_size = Vector2(54.0, 0.0)
	_lbl_fps.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ctrl_row.add_child(_lbl_fps)

	_btn_pause = _make_button("⏸ 暂停", Vector2(78.0, 26.0), 12)
	_btn_pause.pressed.connect(func() -> void: pause_toggled.emit())
	ctrl_row.add_child(_btn_pause)

	_btn_speed = _make_button("1x 速度", Vector2(76.0, 26.0), 12)
	_btn_speed.pressed.connect(func() -> void: speed_toggled.emit())
	ctrl_row.add_child(_btn_speed)

	var btn_restart: Button = _make_button("↻ 重开", Vector2(68.0, 26.0), 12)
	btn_restart.pressed.connect(func() -> void: restart_requested.emit())
	ctrl_row.add_child(btn_restart)

	_btn_help = _make_button("? 帮助", Vector2(66.0, 26.0), 12)
	_btn_help.pressed.connect(toggle_help)
	ctrl_row.add_child(_btn_help)

	# Team 1 Info
	var t1_box: VBoxContainer = VBoxContainer.new()
	t1_box.custom_minimum_size = Vector2(165.0, 0.0)
	t1_box.alignment = BoxContainer.ALIGNMENT_CENTER
	hbox.add_child(t1_box)

	var t1_top: HBoxContainer = HBoxContainer.new()
	t1_box.add_child(t1_top)
	_lbl_team1_count = _make_label("112 / 112", 14, COLOR_TEXT_MAIN)
	t1_top.add_child(_lbl_team1_count)
	_lbl_team1_name = _make_label("格雷石共和国", 15, Color(0.68, 0.85, 0.72))
	_lbl_team1_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lbl_team1_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	t1_top.add_child(_lbl_team1_name)

	_bar_team1_morale = _make_morale_bar(Color(0.36, 0.72, 0.48))
	t1_box.add_child(_bar_team1_morale)


func _build_help_card() -> void:
	_help_panel = PanelContainer.new()
	_help_panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_help_panel.offset_left = -310.0
	_help_panel.offset_right = -14.0
	_help_panel.offset_top = 90.0
	_help_panel.offset_bottom = 358.0
	_help_panel.add_theme_stylebox_override("panel", _make_panel_style(COLOR_BG_DARK, COLOR_BORDER_MUTED, 2))
	_root.add_child(_help_panel)

	var vb: VBoxContainer = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 4)
	_help_panel.add_child(vb)

	var head: HBoxContainer = HBoxContainer.new()
	vb.add_child(head)
	var title: Label = _make_label("⚔ 战场指挥指南 (H 收起)", 14, COLOR_BORDER_GOLD)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	var close_btn: Button = _make_button("×", Vector2(24.0, 22.0), 12)
	close_btn.pressed.connect(toggle_help)
	head.add_child(close_btn)

	var lines: PackedStringArray = PackedStringArray([
		"• 左键点击 / 拖拽框选：选中部队 (Shift 多选)",
		"• 右键地面：移动 | 右键敌军：进攻/冲锋",
		"• 右键按住拖拽地面：拉出战线宽度与朝向",
		"• 1-6：快选部队 | F1-F4：横列/盾墙/散兵/楔形",
		"• Q 坚守阵线（+士气/防御）| E 全军冲锋",
		"• WASD/方向键 平移 | 滚轮 缩放 | 中键/Z,X 旋转",
		"• Space 暂停 | Tab 1x/2x 加速 | R 重开",
		"• 战术提示：侧背夹击大增伤害，切忌重骑正面撞长枪！",
	])
	for line in lines:
		var lbl: Label = _make_label(line, 12, COLOR_TEXT_MAIN)
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		vb.add_child(lbl)


func _build_callout_banner() -> void:
	var anchor: CenterContainer = CenterContainer.new()
	anchor.set_anchors_preset(Control.PRESET_TOP_WIDE)
	anchor.offset_top = 94.0
	anchor.offset_bottom = 138.0
	anchor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(anchor)

	_callout_panel = PanelContainer.new()
	_callout_panel.visible = false
	_callout_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_callout_panel.add_theme_stylebox_override("panel", _make_panel_style(Color(0.12, 0.10, 0.08, 0.88), COLOR_BORDER_GOLD, 2))
	anchor.add_child(_callout_panel)

	_callout_label = _make_label("", 18, COLOR_BORDER_GOLD)
	_callout_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_callout_panel.add_child(_callout_label)


func _build_bottom_dock() -> void:
	var bottom_vbox: VBoxContainer = VBoxContainer.new()
	bottom_vbox.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bottom_vbox.offset_top = -194.0
	bottom_vbox.offset_bottom = -10.0
	bottom_vbox.alignment = BoxContainer.ALIGNMENT_END
	bottom_vbox.add_theme_constant_override("separation", 8)
	bottom_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(bottom_vbox)

	# Formation & Commander Skills Bar
	var action_center: CenterContainer = CenterContainer.new()
	action_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bottom_vbox.add_child(action_center)

	var action_panel: PanelContainer = PanelContainer.new()
	action_panel.add_theme_stylebox_override("panel", _make_panel_style(COLOR_BG_DARK, COLOR_BORDER_MUTED, 1))
	action_center.add_child(action_panel)

	var action_hbox: HBoxContainer = HBoxContainer.new()
	action_hbox.add_theme_constant_override("separation", 8)
	action_panel.add_child(action_hbox)

	var form_specs: Array[Array] = [
		["line", "[F1] 横列阵"],
		["shield_wall", "[F2] 盾墙阵"],
		["loose", "[F3] 散兵阵"],
		["wedge", "[F4] 楔形阵"],
	]
	for spec in form_specs:
		var fid: String = String(spec[0])
		var label_text: String = String(spec[1])
		var btn: Button = _make_button(label_text, Vector2(106.0, 32.0), 13)
		btn.pressed.connect(func() -> void: formation_requested.emit(fid))
		action_hbox.add_child(btn)
		_form_buttons[fid] = btn

	var sep: VSeparator = VSeparator.new()
	action_hbox.add_child(sep)

	_btn_skill_hold = _make_button("[Q] 坚守阵线", Vector2(138.0, 32.0), 13)
	_btn_skill_hold.add_theme_color_override("font_color", Color(0.95, 0.85, 0.45))
	_btn_skill_hold.pressed.connect(func() -> void: skill_requested.emit("hold"))
	action_hbox.add_child(_btn_skill_hold)

	_btn_skill_charge = _make_button("[E] 全军冲锋", Vector2(138.0, 32.0), 13)
	_btn_skill_charge.add_theme_color_override("font_color", Color(1.0, 0.56, 0.36))
	_btn_skill_charge.pressed.connect(func() -> void: skill_requested.emit("charge"))
	action_hbox.add_child(_btn_skill_charge)

	# Squad Command Cards Row
	var cards_center: CenterContainer = CenterContainer.new()
	cards_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bottom_vbox.add_child(cards_center)

	_cards_hbox = HBoxContainer.new()
	_cards_hbox.add_theme_constant_override("separation", 10)
	_cards_hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cards_center.add_child(_cards_hbox)


func _create_squad_card(
	sq: SquadSim,
	hotkey: int,
	faction_color: Color,
	trim_color: Color,
	tex: Texture2D
) -> Dictionary:
	var panel: PanelContainer = PanelContainer.new()
	panel.custom_minimum_size = Vector2(142.0, 128.0)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.add_theme_stylebox_override("panel", _make_panel_style(COLOR_BG_PANEL, COLOR_BORDER_MUTED, 1))
	_cards_hbox.add_child(panel)

	var sq_id: int = sq.id
	panel.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton:
			var mb: InputEventMouseButton = ev as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
				var now: float = Time.get_ticks_msec() * 0.001
				var is_double: bool = (_last_card_click_id == sq_id and (now - _last_card_click_time) < 0.35)
				_last_card_click_id = sq_id
				_last_card_click_time = now
				squad_card_clicked.emit(sq_id, mb.shift_pressed, is_double)
	)

	var vb: VBoxContainer = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 3)
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(vb)

	# Top faction color ribbon + hotkey + commander star
	var ribbon: HBoxContainer = HBoxContainer.new()
	ribbon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(ribbon)

	var badge: ColorRect = ColorRect.new()
	badge.custom_minimum_size = Vector2(8.0, 16.0)
	badge.color = faction_color
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ribbon.add_child(badge)

	var hk_lbl: Label = _make_label("[%d]" % hotkey, 12, trim_color)
	hk_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ribbon.add_child(hk_lbl)

	var star_text: String = " ★统帅" if sq.is_commander_squad else ""
	var unit_name: String = String(sq.unit_def.get("name_zh", sq.unit_id))
	var name_lbl: Label = _make_label(unit_name + star_text, 12, COLOR_TEXT_MAIN)
	name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_lbl.clip_text = true
	name_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ribbon.add_child(name_lbl)

	# Sprite thumbnail
	var thumb_wrap: CenterContainer = CenterContainer.new()
	thumb_wrap.custom_minimum_size = Vector2(0.0, 62.0)
	thumb_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(thumb_wrap)

	var thumb: TextureRect = TextureRect.new()
	thumb.custom_minimum_size = Vector2(64.0, 62.0)
	thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	thumb.texture = tex
	thumb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	thumb_wrap.add_child(thumb)

	# Count & Order row
	var stat_row: HBoxContainer = HBoxContainer.new()
	stat_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(stat_row)

	var count_lbl: Label = _make_label("%d/%d" % [sq.initial_count, sq.initial_count], 12, COLOR_TEXT_MAIN)
	count_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	count_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stat_row.add_child(count_lbl)

	var order_lbl: Label = _make_label("驻守", 11, COLOR_TEXT_DIM)
	order_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stat_row.add_child(order_lbl)

	# Morale bar
	var m_bar: ProgressBar = _make_morale_bar(Color(0.84, 0.68, 0.28))
	m_bar.custom_minimum_size = Vector2(0.0, 8.0)
	m_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(m_bar)

	return {
		"panel": panel,
		"count": count_lbl,
		"order": order_lbl,
		"morale": m_bar,
	}


func _build_result_modal() -> void:
	_result_backdrop = ColorRect.new()
	_result_backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	_result_backdrop.color = Color(0.04, 0.03, 0.03, 0.72)
	_result_backdrop.visible = false
	_result_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(_result_backdrop)

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_result_backdrop.add_child(center)

	var modal: PanelContainer = PanelContainer.new()
	modal.custom_minimum_size = Vector2(720.0, 440.0)
	modal.add_theme_stylebox_override("panel", _make_panel_style(Color(0.13, 0.11, 0.09, 0.97), COLOR_BORDER_GOLD, 3))
	center.add_child(modal)

	var vb: VBoxContainer = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 12)
	modal.add_child(vb)

	_result_title = _make_label("战斗结束", 26, COLOR_BORDER_GOLD)
	_result_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(_result_title)

	_result_summary = _make_label("", 14, COLOR_TEXT_MAIN)
	_result_summary.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(_result_summary)

	var sep: HSeparator = HSeparator.new()
	vb.add_child(sep)

	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0.0, 210.0)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_child(scroll)

	_result_rows_vbox = VBoxContainer.new()
	_result_rows_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_result_rows_vbox.add_theme_constant_override("separation", 6)
	scroll.add_child(_result_rows_vbox)

	var btn_center: CenterContainer = CenterContainer.new()
	vb.add_child(btn_center)

	var btn_again: Button = _make_button("⚔ 再来一局 (R)", Vector2(210.0, 42.0), 16)
	btn_again.add_theme_color_override("font_color", COLOR_BORDER_GOLD)
	btn_again.pressed.connect(func() -> void: restart_requested.emit())
	btn_center.add_child(btn_again)


func _add_result_row(c1: String, c2: String, c3: String, c4: String, c5: String, c6: String, is_header: bool) -> void:
	var hb: HBoxContainer = HBoxContainer.new()
	hb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_result_rows_vbox.add_child(hb)

	var col_color: Color = COLOR_BORDER_GOLD if is_header else COLOR_TEXT_MAIN
	var fsize: int = 14 if is_header else 13
	var widths: Array[float] = [220.0, 100.0, 75.0, 75.0, 75.0, 95.0]
	var texts: Array[String] = [c1, c2, c3, c4, c5, c6]
	for i in range(6):
		var lbl: Label = _make_label(texts[i], fsize, col_color)
		lbl.custom_minimum_size = Vector2(widths[i], 0.0)
		if i > 0:
			lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		hb.add_child(lbl)


func _make_label(text: String, font_size: int, color: Color) -> Label:
	var lbl: Label = Label.new()
	lbl.text = text
	lbl.add_theme_font_size_override("font_size", font_size)
	lbl.add_theme_color_override("font_color", color)
	return lbl


func _make_button(text: String, min_size: Vector2, font_size: int) -> Button:
	var btn: Button = Button.new()
	btn.text = text
	btn.custom_minimum_size = min_size
	btn.focus_mode = Control.FOCUS_NONE
	btn.add_theme_font_size_override("font_size", font_size)
	btn.add_theme_color_override("font_color", COLOR_TEXT_MAIN)
	btn.add_theme_stylebox_override("normal", _make_panel_style(COLOR_BG_PANEL, COLOR_BORDER_MUTED, 1))
	btn.add_theme_stylebox_override("hover", _make_panel_style(Color(0.25, 0.21, 0.16, 0.96), COLOR_BORDER_GOLD, 2))
	btn.add_theme_stylebox_override("pressed", _make_panel_style(Color(0.32, 0.26, 0.16, 0.98), COLOR_BORDER_GOLD, 2))
	btn.add_theme_stylebox_override("disabled", _make_panel_style(Color(0.12, 0.11, 0.10, 0.72), Color(0.28, 0.25, 0.22, 0.6), 1))
	return btn


func _make_morale_bar(fill_color: Color) -> ProgressBar:
	var pb: ProgressBar = ProgressBar.new()
	pb.min_value = 0.0
	pb.max_value = 100.0
	pb.value = 85.0
	pb.show_percentage = false
	pb.custom_minimum_size = Vector2(0.0, 9.0)

	var bg: StyleBoxFlat = StyleBoxFlat.new()
	bg.bg_color = Color(0.08, 0.07, 0.06, 0.95)
	bg.corner_radius_top_left = 2
	bg.corner_radius_top_right = 2
	bg.corner_radius_bottom_left = 2
	bg.corner_radius_bottom_right = 2
	pb.add_theme_stylebox_override("background", bg)

	var fg: StyleBoxFlat = StyleBoxFlat.new()
	fg.bg_color = fill_color
	fg.corner_radius_top_left = 2
	fg.corner_radius_top_right = 2
	fg.corner_radius_bottom_left = 2
	fg.corner_radius_bottom_right = 2
	pb.add_theme_stylebox_override("fill", fg)
	return pb


func _make_panel_style(bg_color: Color, border_color: Color, border_w: int) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = bg_color
	sb.border_color = border_color
	sb.border_width_left = border_w
	sb.border_width_right = border_w
	sb.border_width_top = border_w
	sb.border_width_bottom = border_w
	sb.corner_radius_top_left = 4
	sb.corner_radius_top_right = 4
	sb.corner_radius_bottom_left = 4
	sb.corner_radius_bottom_right = 4
	sb.content_margin_left = 8.0
	sb.content_margin_right = 8.0
	sb.content_margin_top = 6.0
	sb.content_margin_bottom = 6.0
	return sb
