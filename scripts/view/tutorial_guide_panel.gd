class_name TutorialGuidePanel
extends Control
## Shared non-blocking medieval interactive tutorial guide overlay for CampaignHUD and BattleHUD.
## Reads live step definitions & state from TutorialState, displays step progress, instructions,
## live objective completion feedback (with brief celebration before auto-advancing),
## contextual helper buttons, collapse pill, and compact modal-safe top strip mode.

signal helper_action_requested(action_id: String)
signal tutorial_closed()
signal tutorial_finished(track: String)
signal tutorial_expanded()
signal step_changed(step_id: String)
signal return_to_map_requested()

const AUTO_ADVANCE_DELAY: float = 1.15
## Card is a parchment "field order"; accents are inks, not neon UI colours.
const OBJ_PENDING_INK: Color = Color(0.50, 0.14, 0.08, 1.0)
const OBJ_DONE_INK: Color = Color(0.22, 0.36, 0.14, 1.0)

var _state: TutorialState = null
var _top_offset: float = 92.0
var _compact_mode: bool = false
var _modal_overlay_active: bool = false
var _modal_close_hint: String = ""
var _show_compact_return_map: bool = false
var _compact_next_closes_modal: bool = false
var _auto_advance_timer: float = -1.0
var _last_card_layout_key: String = ""

# Expanded top-right card
var _card: PanelContainer
var _lbl_track_badge: Label
var _lbl_step_counter: Label
var _progress_bar: ProgressBar
var _lbl_title: Label
var _lbl_body: Label
var _obj_panel: PanelContainer
var _lbl_objective: Label
var _lbl_sub_hint: Label
var _btn_helper: Button
var _btn_prev: Button
var _btn_next: Button

# Collapsed top-right pill
var _collapsed_btn: Button

# Compact top-center banner (shown when a full-screen campaign modal is open)
var _compact_anchor: CenterContainer
var _compact_panel: PanelContainer
var _lbl_compact_text: Label
var _btn_compact_return_map: Button
var _btn_compact_next: Button

# Cached styles
var _style_obj_pending: StyleBox
var _style_obj_done: StyleBox
var _style_next_default: StyleBox
var _style_next_default_hover: StyleBox
var _style_next_ready: StyleBox
var _style_next_ready_hover: StyleBox


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false

	_style_obj_pending = UITheme.make_parchment_style(12.0, 8.0, OBJ_PENDING_INK, 1)
	(_style_obj_pending as PaintedPanelStyle).bg_color = Color(0.86, 0.78, 0.64, 1.0)
	_style_obj_done = UITheme.make_parchment_style(12.0, 8.0, OBJ_DONE_INK, 2)
	(_style_obj_done as PaintedPanelStyle).bg_color = Color(0.94, 1.0, 0.82, 1.0)
	_style_next_ready = UITheme.make_panel_style(Color(0.32, 0.24, 0.10, 0.98), UITheme.GOLD, 2, 3, 10.0, 4.0)
	_style_next_ready_hover = UITheme.make_panel_style(Color(0.40, 0.30, 0.14, 0.99), UITheme.GOLD.lightened(0.14), 2, 3, 10.0, 4.0)

	_build_ui()
	_style_next_default = _btn_next.get_theme_stylebox("normal")
	_style_next_default_hover = _btn_next.get_theme_stylebox("hover")
	_apply_layout_positions()
	if _state != null:
		refresh()


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		_apply_layout_positions()


func _process(delta: float) -> void:
	if _auto_advance_timer > 0.0:
		_auto_advance_timer -= delta
		if _auto_advance_timer <= 0.0:
			_auto_advance_timer = -1.0
			if _state != null and _state.active:
				_advance_now()


func bind_state(state: TutorialState) -> void:
	_state = state
	_auto_advance_timer = -1.0
	refresh()


func set_top_offset(y: float) -> void:
	if is_equal_approx(_top_offset, y):
		return
	_top_offset = y
	_apply_layout_positions()


func set_compact_mode(compact: bool) -> void:
	if _compact_mode == compact:
		return
	_compact_mode = compact
	_apply_layout_positions()
	refresh()


func set_modal_overlay_active(active: bool) -> void:
	if _modal_overlay_active == active:
		return
	_modal_overlay_active = active
	_apply_layout_positions()
	refresh()


func set_modal_guidance(close_hint: String, show_return_btn: bool = false, next_closes_modal: bool = false) -> void:
	if _modal_close_hint == close_hint and _show_compact_return_map == show_return_btn and _compact_next_closes_modal == next_closes_modal:
		return
	_modal_close_hint = close_hint
	_show_compact_return_map = show_return_btn
	_compact_next_closes_modal = next_closes_modal
	refresh()


func notify_action_result(result: Dictionary) -> void:
	if _state == null:
		return
	if bool(result.get("completed_step", false)):
		if bool(result.get("auto_advance", false)):
			_auto_advance_timer = AUTO_ADVANCE_DELAY
		else:
			_auto_advance_timer = -1.0
	refresh()


func refresh() -> void:
	if _card == null:
		return
	if _state == null or not _state.active:
		visible = false
		_auto_advance_timer = -1.0
		return

	visible = true
	var step: Dictionary = _state.get_current_step()
	if step.is_empty():
		visible = false
		return

	var total: int = maxi(1, _state.get_step_count())
	var idx1: int = _state.step_index + 1
	var track_label: String = "战场指挥教程" if _state.track == "battle" else "大世界战役教程"
	var step_done: bool = _state.is_current_step_completed()
	var is_last: bool = _state.is_last_step()

	# Mode visibility switch
	_compact_anchor.visible = _compact_mode
	_collapsed_btn.visible = (not _compact_mode) and _state.collapsed
	_card.visible = (not _compact_mode) and (not _state.collapsed)

	if _compact_mode:
		var compact_msg: String = ""
		if not _modal_close_hint.is_empty():
			compact_msg = _modal_close_hint
		elif not _state.current_sub_hint.is_empty() and not step_done:
			compact_msg = _state.current_sub_hint
		elif step_done and not is_last:
			compact_msg = "✓ 已达成！浏览完毕后按 Esc 返回地图，或点右侧「下一步 ▶」"
		else:
			compact_msg = String(step.get("objective", ""))
		_lbl_compact_text.text = "[%s %d/%d] %s — %s" % [
			track_label,
			idx1,
			total,
			String(step.get("title", "")),
			compact_msg,
		]
		_lbl_compact_text.add_theme_color_override("font_color", UITheme.ACCENT_GOOD if step_done else UITheme.GOLD)
		if _btn_compact_return_map != null:
			_btn_compact_return_map.visible = _show_compact_return_map
		if is_last:
			_btn_compact_next.text = "完成教程"
		elif step_done and _compact_next_closes_modal:
			_btn_compact_next.text = "关闭并下一步 ▶"
		elif step_done:
			_btn_compact_next.text = "下一步 ▶"
		else:
			_btn_compact_next.text = "跳过 ▶"
		_btn_compact_next.add_theme_color_override("font_color", UITheme.GOLD if step_done else UITheme.TEXT_MAIN)
		if step_done and _style_next_ready != null:
			_btn_compact_next.add_theme_stylebox_override("normal", _style_next_ready)
			_btn_compact_next.add_theme_stylebox_override("hover", _style_next_ready_hover)
		elif _style_next_default != null:
			_btn_compact_next.add_theme_stylebox_override("normal", _style_next_default)
			_btn_compact_next.add_theme_stylebox_override("hover", _style_next_default_hover)
		return

	if _state.collapsed:
		_collapsed_btn.text = "%s (%d/%d) 展开" % [
			"战场引导" if _state.track == "battle" else "战役引导",
			idx1,
			total,
		]
		return

	_lbl_track_badge.text = track_label
	_lbl_step_counter.text = "%d / %d" % [idx1, total]
	_progress_bar.value = (float(idx1) / float(total)) * 100.0
	_lbl_title.text = String(step.get("title", ""))
	_lbl_body.text = String(step.get("body", ""))

	if step_done:
		_obj_panel.add_theme_stylebox_override("panel", _style_obj_done)
		if is_last:
			_lbl_objective.text = "✓ 目标达成！%s" % String(step.get("objective", ""))
		else:
			_lbl_objective.text = "✓ 目标达成！可继续试按本步其余按键，准备好后点下方「下一步 ▶」"
		_lbl_objective.add_theme_color_override("font_color", OBJ_DONE_INK)
	else:
		_obj_panel.add_theme_stylebox_override("panel", _style_obj_pending)
		_lbl_objective.text = "当前目标：%s" % String(step.get("objective", ""))
		_lbl_objective.add_theme_color_override("font_color", OBJ_PENDING_INK)

	var sub_h: String = _state.current_sub_hint
	_lbl_sub_hint.visible = not sub_h.is_empty()
	if _lbl_sub_hint.visible:
		_lbl_sub_hint.text = "" + sub_h

	var helper_id: String = String(step.get("helper_id", ""))
	var helper_lbl: String = String(step.get("helper_label", ""))
	_btn_helper.visible = (not helper_id.is_empty()) and (not helper_lbl.is_empty())
	if _btn_helper.visible:
		_btn_helper.text = helper_lbl

	_btn_prev.disabled = (_state.step_index <= 0)
	if is_last:
		_btn_next.text = "✓ 完成教程"
		_btn_next.add_theme_color_override("font_color", UITheme.ACCENT_GOOD)
		if _style_next_ready != null:
			_btn_next.add_theme_stylebox_override("normal", _style_next_ready)
			_btn_next.add_theme_stylebox_override("hover", _style_next_ready_hover)
	elif step_done:
		_btn_next.text = "下一步 ▶"
		_btn_next.add_theme_color_override("font_color", UITheme.GOLD)
		if _style_next_ready != null:
			_btn_next.add_theme_stylebox_override("normal", _style_next_ready)
			_btn_next.add_theme_stylebox_override("hover", _style_next_ready_hover)
	else:
		_btn_next.text = "跳过此步 ▶"
		_btn_next.add_theme_color_override("font_color", UITheme.TEXT_MAIN)
		if _style_next_default != null:
			_btn_next.add_theme_stylebox_override("normal", _style_next_default)
			_btn_next.add_theme_stylebox_override("hover", _style_next_default_hover)

	var layout_key: String = "%s|%d|%s|%s" % [_state.track, _state.step_index, str(step_done), sub_h]
	if layout_key != _last_card_layout_key:
		_last_card_layout_key = layout_key
		_card.offset_bottom = _top_offset
		_card.reset_size()
		# Autowrapped labels report a huge min height until they have a real width; shrink again after layout.
		_card.call_deferred("reset_size")


func _apply_layout_positions() -> void:
	if _card != null:
		_card.offset_left = -394.0
		_card.offset_right = -14.0
		_card.offset_top = _top_offset
		_card.offset_bottom = _top_offset
	if _collapsed_btn != null:
		_collapsed_btn.offset_left = -214.0
		_collapsed_btn.offset_right = -14.0
		_collapsed_btn.offset_top = _top_offset
		_collapsed_btn.offset_bottom = _top_offset + 34.0
	if _compact_anchor != null and _compact_panel != null:
		var vp_w: float = 1280.0
		if is_inside_tree():
			var vp_sz: Vector2 = get_viewport().get_visible_rect().size
			if vp_sz.x > 120.0:
				vp_w = vp_sz.x
		if _modal_overlay_active:
			# Dock compactly above the bottom HUD bar so CampaignTopNav & Settlement headers are NEVER occluded.
			_compact_anchor.anchor_left = 0.0
			_compact_anchor.anchor_right = 1.0
			_compact_anchor.anchor_top = 1.0
			_compact_anchor.anchor_bottom = 1.0
			_compact_anchor.offset_left = 0.0
			_compact_anchor.offset_right = 0.0
			_compact_anchor.offset_top = -134.0
			_compact_anchor.offset_bottom = -86.0
			_compact_panel.custom_minimum_size = Vector2(minf(760.0, maxf(460.0, vp_w - 48.0)), 42.0)
		else:
			# Dock at top-center with generous right-side clearance for top-right system bar even at 1280x720.
			_compact_anchor.anchor_left = 0.0
			_compact_anchor.anchor_right = 1.0
			_compact_anchor.anchor_top = 0.0
			_compact_anchor.anchor_bottom = 0.0
			_compact_anchor.offset_left = 0.0
			_compact_anchor.offset_right = 0.0
			_compact_anchor.offset_top = 8.0
			_compact_anchor.offset_bottom = 56.0
			_compact_panel.custom_minimum_size = Vector2(minf(620.0, maxf(420.0, vp_w - 460.0)), 42.0)


func _advance_now() -> void:
	if _state == null:
		return
	var prev_track: String = _state.track
	var was_last: bool = _state.is_last_step()
	_state.next_step()
	refresh()
	if was_last:
		tutorial_finished.emit(prev_track)
	elif _state.active:
		step_changed.emit(_state.get_current_step_id())


func _build_ui() -> void:
	# 1. Expanded Top-Right Card
	_card = PanelContainer.new()
	_card.name = "TutorialCard"
	_card.anchor_left = 1.0
	_card.anchor_right = 1.0
	_card.anchor_top = 0.0
	_card.anchor_bottom = 0.0
	_card.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_card.grow_vertical = Control.GROW_DIRECTION_END
	_card.custom_minimum_size = Vector2(380.0, 0.0)
	_card.mouse_filter = Control.MOUSE_FILTER_STOP
	_card.add_theme_stylebox_override("panel", UITheme.make_parchment_style(18.0, 16.0))
	add_child(_card)

	var vb: VBoxContainer = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 8)
	_card.add_child(vb)

	# Header row
	var head: HBoxContainer = HBoxContainer.new()
	head.add_theme_constant_override("separation", 6)
	vb.add_child(head)

	_lbl_track_badge = UITheme.make_ink_label("大世界战役教程", 13, UITheme.TEXT_INK_DIM)
	_lbl_track_badge.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(_lbl_track_badge)

	_lbl_step_counter = UITheme.make_ink_label("1 / 7", 13, UITheme.TEXT_INK_DIM)
	head.add_child(_lbl_step_counter)

	var btn_min: Button = UITheme.make_button("—", Vector2(26.0, 24.0), 12)
	btn_min.tooltip_text = "折叠新手引导"
	btn_min.pressed.connect(func() -> void:
		if _state != null:
			_state.collapsed = true
			refresh()
	)
	head.add_child(btn_min)

	var btn_close: Button = UITheme.make_button("×", Vector2(26.0, 24.0), 12)
	btn_close.tooltip_text = "退出新手引导（随时可在界面重新打开）"
	btn_close.pressed.connect(_on_close_pressed)
	head.add_child(btn_close)

	# Progress bar
	_progress_bar = ProgressBar.new()
	_progress_bar.min_value = 0.0
	_progress_bar.max_value = 100.0
	_progress_bar.value = 15.0
	_progress_bar.show_percentage = false
	_progress_bar.custom_minimum_size = Vector2(0.0, 6.0)
	_progress_bar.add_theme_stylebox_override("background", UITheme.make_bar_bg())
	_progress_bar.add_theme_stylebox_override("fill", UITheme.make_bar_fill(UITheme.GOLD))
	vb.add_child(_progress_bar)

	# Step Title
	_lbl_title = UITheme.make_ink_label("", 19, UITheme.TEXT_INK)
	_lbl_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(_lbl_title)

	# Step Body
	_lbl_body = UITheme.make_ink_label("", 14, UITheme.TEXT_INK)
	_lbl_body.add_theme_constant_override("line_spacing", 3)
	_lbl_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(_lbl_body)

	# Highlighted Objective Box
	_obj_panel = PanelContainer.new()
	_obj_panel.add_theme_stylebox_override("panel", _style_obj_pending)
	vb.add_child(_obj_panel)

	var obj_vb: VBoxContainer = VBoxContainer.new()
	obj_vb.add_theme_constant_override("separation", 4)
	_obj_panel.add_child(obj_vb)

	_lbl_objective = UITheme.make_ink_label("", 14, OBJ_PENDING_INK)
	_lbl_objective.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	obj_vb.add_child(_lbl_objective)

	_lbl_sub_hint = UITheme.make_ink_label("", 13, UITheme.TEXT_INK_DIM)
	_lbl_sub_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_lbl_sub_hint.visible = false
	obj_vb.add_child(_lbl_sub_hint)

	# Optional Contextual Helper Button
	_btn_helper = UITheme.make_button("", Vector2(0.0, 32.0), 13)
	_btn_helper.add_theme_color_override("font_color", UITheme.GOLD)
	UITheme.apply_button_tint(_btn_helper, Color(0.24, 0.185, 0.105, 0.96), UITheme.GOLD, 1, 8.0, 4.0)
	_btn_helper.visible = false
	_btn_helper.pressed.connect(func() -> void:
		if _state != null:
			var hid: String = String(_state.get_current_step().get("helper_id", ""))
			if not hid.is_empty():
				helper_action_requested.emit(hid)
	)
	vb.add_child(_btn_helper)

	# Footer Navigation Row
	var foot: HBoxContainer = HBoxContainer.new()
	foot.add_theme_constant_override("separation", 8)
	vb.add_child(foot)

	_btn_prev = UITheme.make_button("◀ 上一步", Vector2(90.0, 30.0), 12)
	_btn_prev.pressed.connect(func() -> void:
		_auto_advance_timer = -1.0
		if _state != null:
			_state.prev_step()
			refresh()
			if _state.active:
				step_changed.emit(_state.get_current_step_id())
	)
	foot.add_child(_btn_prev)

	var spacer: Control = Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(spacer)

	_btn_next = UITheme.make_button("跳过此步 ▶", Vector2(114.0, 30.0), 12)
	_btn_next.pressed.connect(func() -> void:
		_auto_advance_timer = -1.0
		_advance_now()
	)
	foot.add_child(_btn_next)

	# 2. Collapsed Plaque Button
	_collapsed_btn = UITheme.make_button("新手引导 展开", Vector2(200.0, 34.0), 13)
	_collapsed_btn.anchor_left = 1.0
	_collapsed_btn.anchor_right = 1.0
	_collapsed_btn.anchor_top = 0.0
	_collapsed_btn.anchor_bottom = 0.0
	_collapsed_btn.add_theme_color_override("font_color", UITheme.GOLD)
	UITheme.apply_button_plaque(_collapsed_btn, Color(1.10, 0.96, 0.74, 0.98), UITheme.GOLD, 12.0, 5.0)
	_collapsed_btn.visible = false
	_collapsed_btn.pressed.connect(func() -> void:
		if _state != null:
			_state.collapsed = false
			refresh()
			tutorial_expanded.emit()
	)
	add_child(_collapsed_btn)

	# 3. Compact Modal-Safe Strip (bottom-center above HUD when modal is open; top-center otherwise)
	_compact_anchor = CenterContainer.new()
	_compact_anchor.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_compact_anchor.offset_top = 8.0
	_compact_anchor.offset_bottom = 56.0
	_compact_anchor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_compact_anchor.visible = false
	add_child(_compact_anchor)

	_compact_panel = PanelContainer.new()
	_compact_panel.custom_minimum_size = Vector2(620.0, 42.0)
	_compact_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_compact_panel.add_theme_stylebox_override("panel", UITheme.make_hud_wing_style(Color(0.115, 0.095, 0.075, 0.96), UITheme.GOLD, 14.0, 6.0))
	_compact_anchor.add_child(_compact_panel)

	var chb: HBoxContainer = HBoxContainer.new()
	chb.add_theme_constant_override("separation", 10)
	chb.alignment = BoxContainer.ALIGNMENT_CENTER
	_compact_panel.add_child(chb)

	_lbl_compact_text = UITheme.make_label("", 13, UITheme.GOLD)
	_lbl_compact_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lbl_compact_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	chb.add_child(_lbl_compact_text)

	_btn_compact_return_map = UITheme.make_button("返回地图 (Esc)", Vector2(106.0, 28.0), 12)
	_btn_compact_return_map.add_theme_color_override("font_color", UITheme.GOLD)
	_btn_compact_return_map.visible = false
	_btn_compact_return_map.pressed.connect(func() -> void:
		return_to_map_requested.emit()
	)
	chb.add_child(_btn_compact_return_map)

	_btn_compact_next = UITheme.make_button("下一步", Vector2(98.0, 28.0), 12)
	_btn_compact_next.pressed.connect(func() -> void:
		_auto_advance_timer = -1.0
		_advance_now()
	)
	chb.add_child(_btn_compact_next)

	var btn_c_close: Button = UITheme.make_button("退出引导", Vector2(78.0, 28.0), 12)
	btn_c_close.pressed.connect(_on_close_pressed)
	chb.add_child(btn_c_close)


func _on_close_pressed() -> void:
	_auto_advance_timer = -1.0
	if _state != null:
		_state.stop_tutorial(false)
	refresh()
	tutorial_closed.emit()
