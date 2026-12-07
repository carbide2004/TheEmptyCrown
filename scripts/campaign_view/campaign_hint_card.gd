class_name CampaignHintCard
extends Control
## Non-modal Just-in-Time Contextual Hint card & right-edge bookmark for the Campaign HUD.
## Also provides reusable Settlement InlineBanner and 4-edge gold Anchor Pulse highlight overlay.
## Never grabs keyboard focus, never registers in is_any_modal_open(), and uses UITheme helpers only.

signal encyclopedia_requested(concept_key: String, hint_id: String)
signal action_requested(action: Dictionary, highlight_id: String, hint_id: String)
signal dismissed(hint_id: String)
signal muted(group_id: String, hint_id: String)
signal pause_state_requested(should_pause: bool)

const CARD_WIDTH: float = 340.0
const RIGHT_MARGIN: float = 14.0
const SLIDE_OFFSET_X: float = 360.0
const SLIDE_DURATION_SEC: float = 0.2

const STATE_HIDDEN: int = 0
const STATE_EXPANDED: int = 1
const STATE_BOOKMARK: int = 2

var _state: int = STATE_HIDDEN
var _current_hint: Dictionary = {}
var _auto_hide_sec: float = 14.0
var _auto_hide_elapsed: float = 0.0
var _requested_pause: bool = false
var _top_offset: float = 254.0

var _lbl_encyc_text: String = "查看百科"
var _lbl_dismiss_text: String = "知道了"
var _lbl_mute_text: String = "不再提示此类"
var _bookmark_prefix: String = "💡"

var _card_panel: PanelContainer
var _lbl_title: Label
var _lbl_body: Label
var _btn_mute: Button
var _btn_encyclopedia: Button
var _btn_action: Button
var _btn_dismiss: Button
var _bookmark_btn: Button

var _slide_tween: Tween = null
var _active_pulses: Array[Control] = []
var _ui_built: bool = false


func _ready() -> void:
	name = "CampaignHintCard"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ensure_built()


func _ensure_built() -> void:
	if _ui_built:
		return
	_ui_built = true
	_build_ui()


func _process(delta: float) -> void:
	tick_auto_hide(delta)


func configure_labels(micro_hints: Dictionary) -> void:
	if micro_hints.is_empty():
		return
	var s_enc: String = String(micro_hints.get("hint_card_btn_encyclopedia", ""))
	if not s_enc.is_empty():
		_lbl_encyc_text = s_enc
	var s_dis: String = String(micro_hints.get("hint_card_btn_dismiss", ""))
	if not s_dis.is_empty():
		_lbl_dismiss_text = s_dis
	var s_mut: String = String(micro_hints.get("hint_card_btn_mute", ""))
	if not s_mut.is_empty():
		_lbl_mute_text = s_mut
	var s_bmk: String = String(micro_hints.get("hint_bookmark_prefix", ""))
	if not s_bmk.is_empty():
		_bookmark_prefix = s_bmk
	if _btn_encyclopedia != null:
		_btn_encyclopedia.text = _lbl_encyc_text
	if _btn_dismiss != null:
		_btn_dismiss.text = _lbl_dismiss_text
	if _btn_mute != null:
		_btn_mute.text = _lbl_mute_text
	if _bookmark_btn != null:
		_bookmark_btn.text = "%s1" % _bookmark_prefix


func set_top_offset(top_y: float) -> void:
	_top_offset = maxf(54.0, top_y)
	if _card_panel != null:
		_card_panel.offset_top = _top_offset
	if _bookmark_btn != null:
		_bookmark_btn.offset_top = _top_offset


func is_expanded() -> bool:
	return _state == STATE_EXPANDED


func is_bookmarked() -> bool:
	return _state == STATE_BOOKMARK


func has_active_hint() -> bool:
	return _state != STATE_HIDDEN and not _current_hint.is_empty()


func get_current_hint_id() -> String:
	return String(_current_hint.get("id", ""))


func present(hint: Dictionary, auto_hide_sec: float = 14.0) -> void:
	if hint.is_empty():
		return
	_ensure_built()
	# If a previous hint (e.g. collapsed bookmark) is still pending, mark it dismissed first per §3.4.
	if _state != STATE_HIDDEN and not _current_hint.is_empty():
		var old_id: String = String(_current_hint.get("id", ""))
		var had_pause: bool = _requested_pause
		_requested_pause = false
		_current_hint.clear()
		_state = STATE_HIDDEN
		if had_pause:
			pause_state_requested.emit(false)
		if not old_id.is_empty():
			dismissed.emit(old_id)

	_current_hint = hint.duplicate(true)
	_auto_hide_sec = maxf(0.1, auto_hide_sec)
	_auto_hide_elapsed = 0.0
	_state = STATE_EXPANDED

	_populate_card(_current_hint)
	if _bookmark_btn != null:
		_bookmark_btn.visible = false
	if _card_panel != null:
		_card_panel.visible = true
		_card_panel.reset_size()
		_play_slide_in()

	if bool(_current_hint.get("pause", false)):
		_requested_pause = true
		pause_state_requested.emit(true)


func tick_auto_hide(delta: float) -> void:
	if _state != STATE_EXPANDED or _auto_hide_sec <= 0.0:
		return
	_auto_hide_elapsed += maxf(0.0, delta)
	if _auto_hide_elapsed >= _auto_hide_sec:
		collapse_to_bookmark()


func collapse_to_bookmark() -> void:
	## Collapses an expanded card into the compact right-edge bookmark WITHOUT marking seen.
	if _state != STATE_EXPANDED or _current_hint.is_empty():
		return
	_kill_slide_tween()
	_state = STATE_BOOKMARK
	if _card_panel != null:
		_card_panel.visible = false
	if _bookmark_btn != null:
		_bookmark_btn.text = "%s1" % _bookmark_prefix
		_bookmark_btn.tooltip_text = "展开提示：%s" % String(_current_hint.get("title", _current_hint.get("title_zh", "")))
		_bookmark_btn.visible = true


func expand_from_bookmark() -> void:
	if _state != STATE_BOOKMARK or _current_hint.is_empty():
		return
	_state = STATE_EXPANDED
	_auto_hide_elapsed = 0.0
	if _bookmark_btn != null:
		_bookmark_btn.visible = false
	if _card_panel != null:
		_card_panel.visible = true
		_card_panel.reset_size()
		_play_slide_in()


func clear_without_dismiss() -> void:
	## Silently hides any visible card/bookmark (e.g. when hints are disabled or reset in settings).
	_kill_slide_tween()
	var had_pause: bool = _requested_pause
	_requested_pause = false
	_current_hint.clear()
	_state = STATE_HIDDEN
	_auto_hide_elapsed = 0.0
	if _card_panel != null:
		_card_panel.visible = false
	if _bookmark_btn != null:
		_bookmark_btn.visible = false
	if had_pause:
		pause_state_requested.emit(false)


func pulse_anchor(target: Control, host_parent: Node = null) -> void:
	## Draws a 4-edge gold border pulsing 3 times over target Control without altering its style.
	if target == null or not is_instance_valid(target) or not target.is_visible_in_tree():
		return
	var parent_node: Node = host_parent if (host_parent != null and is_instance_valid(host_parent)) else self
	var frame: _AnchorPulseFrame = _AnchorPulseFrame.new()
	frame.name = "HintAnchorPulse"
	parent_node.add_child(frame)
	frame.start(target)
	_active_pulses.append(frame)
	frame.tree_exited.connect(func() -> void:
		_active_pulses.erase(frame)
	)


func clear_pulses() -> void:
	for p: Control in _active_pulses.duplicate():
		if p != null and is_instance_valid(p):
			if p.has_method("stop_immediately"):
				p.call("stop_immediately")
			p.queue_free()
	_active_pulses.clear()


func _build_ui() -> void:
	_card_panel = PanelContainer.new()
	_card_panel.name = "HintCardPanel"
	_card_panel.anchor_left = 1.0
	_card_panel.anchor_right = 1.0
	_card_panel.anchor_top = 0.0
	_card_panel.anchor_bottom = 0.0
	_card_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_card_panel.offset_top = _top_offset
	_card_panel.offset_right = -RIGHT_MARGIN
	_card_panel.offset_left = -(RIGHT_MARGIN + CARD_WIDTH)
	_card_panel.custom_minimum_size = Vector2(CARD_WIDTH, 0.0)
	_card_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_card_panel.visible = false
	_card_panel.add_theme_stylebox_override(
		"panel",
		UITheme.make_card_style(Color(0.115, 0.095, 0.075, 0.96), UITheme.GOLD, 2, 12.0, 10.0, UITheme.GOLD, 4.0)
	)
	add_child(_card_panel)

	var vb: VBoxContainer = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 7)
	_card_panel.add_child(vb)

	# Header row: Gold title + top-right subtle mute link
	var head_hb: HBoxContainer = HBoxContainer.new()
	head_hb.add_theme_constant_override("separation", 6)
	head_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_child(head_hb)

	_lbl_title = UITheme.make_label("", 13, UITheme.GOLD)
	_lbl_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lbl_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	head_hb.add_child(_lbl_title)

	_btn_mute = UITheme.make_button(_lbl_mute_text, Vector2(0.0, 22.0), 10)
	_btn_mute.name = "HintMuteButton"
	_btn_mute.flat = true
	_btn_mute.focus_mode = Control.FOCUS_NONE
	_btn_mute.add_theme_color_override("font_color", UITheme.TEXT_DIM)
	_btn_mute.add_theme_color_override("font_hover_color", UITheme.TEXT_MAIN)
	_btn_mute.tooltip_text = "屏蔽同一分类的后续提示（可在战役菜单设置中重置）"
	_btn_mute.pressed.connect(_on_mute_pressed)
	head_hb.add_child(_btn_mute)

	# Body text
	_lbl_body = UITheme.make_label("", 12, UITheme.TEXT_MAIN)
	_lbl_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_lbl_body.add_theme_constant_override("line_spacing", 3)
	vb.add_child(_lbl_body)

	# Action buttons row
	var btn_hb: HBoxContainer = HBoxContainer.new()
	btn_hb.add_theme_constant_override("separation", 6)
	vb.add_child(btn_hb)

	_btn_encyclopedia = UITheme.make_button(_lbl_encyc_text, Vector2(72.0, 27.0), 11)
	_btn_encyclopedia.name = "HintEncyclopediaButton"
	_btn_encyclopedia.focus_mode = Control.FOCUS_NONE
	_btn_encyclopedia.pressed.connect(_on_encyclopedia_pressed)
	btn_hb.add_child(_btn_encyclopedia)

	_btn_action = UITheme.make_button("", Vector2(76.0, 27.0), 11)
	_btn_action.name = "HintActionButton"
	_btn_action.focus_mode = Control.FOCUS_NONE
	UITheme.apply_button_plaque(_btn_action, Color(1.12, 0.96, 0.72, 0.98), UITheme.GOLD, 10.0, 3.0)
	_btn_action.add_theme_color_override("font_color", UITheme.GOLD.lightened(0.14))
	_btn_action.pressed.connect(_on_action_pressed)
	btn_hb.add_child(_btn_action)

	var spacer: Control = Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn_hb.add_child(spacer)

	_btn_dismiss = UITheme.make_button(_lbl_dismiss_text, Vector2(60.0, 27.0), 11)
	_btn_dismiss.name = "HintDismissButton"
	_btn_dismiss.focus_mode = Control.FOCUS_NONE
	_btn_dismiss.pressed.connect(_on_dismiss_pressed)
	btn_hb.add_child(_btn_dismiss)

	# Right-edge compact bookmark button
	_bookmark_btn = UITheme.make_button("%s1" % _bookmark_prefix, Vector2(54.0, 32.0), 13)
	_bookmark_btn.name = "HintBookmarkButton"
	_bookmark_btn.focus_mode = Control.FOCUS_NONE
	_bookmark_btn.anchor_left = 1.0
	_bookmark_btn.anchor_right = 1.0
	_bookmark_btn.anchor_top = 0.0
	_bookmark_btn.anchor_bottom = 0.0
	_bookmark_btn.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_bookmark_btn.offset_top = _top_offset
	_bookmark_btn.offset_right = -RIGHT_MARGIN
	_bookmark_btn.offset_left = -(RIGHT_MARGIN + 54.0)
	_bookmark_btn.visible = false
	UITheme.apply_button_plaque(_bookmark_btn, Color(1.16, 0.98, 0.72, 0.98), UITheme.GOLD, 10.0, 4.0)
	_bookmark_btn.add_theme_color_override("font_color", UITheme.GOLD.lightened(0.18))
	_bookmark_btn.pressed.connect(expand_from_bookmark)
	add_child(_bookmark_btn)


func _populate_card(hint: Dictionary) -> void:
	if _lbl_title != null:
		_lbl_title.text = String(hint.get("title", hint.get("title_zh", "")))
	if _lbl_body != null:
		_lbl_body.text = String(hint.get("text", hint.get("text_zh", "")))

	var concept: String = String(hint.get("concept", ""))
	if _btn_encyclopedia != null:
		_btn_encyclopedia.text = _lbl_encyc_text
		_btn_encyclopedia.visible = not concept.is_empty()

	var act: Dictionary = hint.get("action", {}) as Dictionary if hint.get("action") is Dictionary else {}
	var act_type: String = String(act.get("type", "none"))
	var act_label: String = String(act.get("label_zh", ""))
	var show_act: bool = (not act_type.is_empty() and act_type != "none")
	if _btn_action != null:
		_btn_action.visible = show_act
		_btn_action.text = act_label if not act_label.is_empty() else "前往"

	if _btn_dismiss != null:
		_btn_dismiss.text = _lbl_dismiss_text
	if _btn_mute != null:
		_btn_mute.text = _lbl_mute_text


func _kill_slide_tween() -> void:
	if _slide_tween != null and is_instance_valid(_slide_tween):
		_slide_tween.kill()
	_slide_tween = null


func _play_slide_in() -> void:
	_kill_slide_tween()
	if _card_panel == null:
		return
	var target_r: float = -RIGHT_MARGIN
	var target_l: float = -(RIGHT_MARGIN + CARD_WIDTH)
	if not is_inside_tree() or DisplayServer.get_name() == "headless":
		_card_panel.offset_right = target_r
		_card_panel.offset_left = target_l
		return
	_card_panel.offset_right = target_r + SLIDE_OFFSET_X
	_card_panel.offset_left = target_l + SLIDE_OFFSET_X
	_slide_tween = create_tween()
	_slide_tween.set_parallel(true)
	_slide_tween.set_trans(Tween.TRANS_CUBIC)
	_slide_tween.set_ease(Tween.EASE_OUT)
	_slide_tween.tween_property(_card_panel, "offset_right", target_r, SLIDE_DURATION_SEC)
	_slide_tween.tween_property(_card_panel, "offset_left", target_l, SLIDE_DURATION_SEC)


func _clear_active_and_restore_pause() -> Dictionary:
	_kill_slide_tween()
	var old_hint: Dictionary = _current_hint.duplicate(true)
	var had_pause: bool = _requested_pause
	_requested_pause = false
	_current_hint.clear()
	_state = STATE_HIDDEN
	_auto_hide_elapsed = 0.0
	if _card_panel != null:
		_card_panel.visible = false
	if _bookmark_btn != null:
		_bookmark_btn.visible = false
	if had_pause:
		pause_state_requested.emit(false)
	return old_hint


func _on_encyclopedia_pressed() -> void:
	if _current_hint.is_empty():
		return
	var old_h: Dictionary = _clear_active_and_restore_pause()
	encyclopedia_requested.emit(String(old_h.get("concept", "")), String(old_h.get("id", "")))


func _on_action_pressed() -> void:
	if _current_hint.is_empty():
		return
	var old_h: Dictionary = _clear_active_and_restore_pause()
	var act: Dictionary = old_h.get("action", {}) as Dictionary if old_h.get("action") is Dictionary else {}
	action_requested.emit(act, String(old_h.get("highlight", "")), String(old_h.get("id", "")))


func _on_dismiss_pressed() -> void:
	if _current_hint.is_empty():
		return
	var old_h: Dictionary = _clear_active_and_restore_pause()
	dismissed.emit(String(old_h.get("id", "")))


func _on_mute_pressed() -> void:
	if _current_hint.is_empty():
		return
	var old_h: Dictionary = _clear_active_and_restore_pause()
	muted.emit(String(old_h.get("group", "")), String(old_h.get("id", "")))


# =========================================================================
# Reusable Inline Banner for Settlement Modal (context == "settlement")
# =========================================================================

class InlineBanner extends PanelContainer:
	signal encyclopedia_requested(concept_key: String, hint_id: String)
	signal action_requested(action: Dictionary, highlight_id: String, hint_id: String)
	signal dismissed(hint_id: String)
	signal muted(group_id: String, hint_id: String)

	var _current_hint: Dictionary = {}
	var _lbl_encyc_text: String = "查看百科"
	var _lbl_dismiss_text: String = "知道了"
	var _lbl_mute_text: String = "不再提示此类"

	var _lbl_title: Label
	var _lbl_body: Label
	var _btn_mute: Button
	var _btn_encyclopedia: Button
	var _btn_action: Button
	var _btn_dismiss: Button
	var _ui_built: bool = false

	func _ready() -> void:
		name = "SettlementHintBanner"
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		visible = false
		add_theme_stylebox_override(
			"panel",
			UITheme.make_card_style(Color(0.145, 0.118, 0.088, 0.96), UITheme.GOLD, 2, 11.0, 8.0, UITheme.GOLD, 4.0)
		)
		_ensure_built()

	func _ensure_built() -> void:
		if _ui_built:
			return
		_ui_built = true
		_build_ui()

	func _build_ui() -> void:
		var vb: VBoxContainer = VBoxContainer.new()
		vb.add_theme_constant_override("separation", 5)
		add_child(vb)

		var head: HBoxContainer = HBoxContainer.new()
		head.add_theme_constant_override("separation", 6)
		head.alignment = BoxContainer.ALIGNMENT_CENTER
		vb.add_child(head)

		_lbl_title = UITheme.make_label("", 13, UITheme.GOLD)
		_lbl_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_lbl_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		head.add_child(_lbl_title)

		_btn_mute = UITheme.make_button(_lbl_mute_text, Vector2(0.0, 20.0), 10)
		_btn_mute.flat = true
		_btn_mute.focus_mode = Control.FOCUS_NONE
		_btn_mute.add_theme_color_override("font_color", UITheme.TEXT_DIM)
		_btn_mute.add_theme_color_override("font_hover_color", UITheme.TEXT_MAIN)
		_btn_mute.pressed.connect(_on_mute)
		head.add_child(_btn_mute)

		_lbl_body = UITheme.make_label("", 12, UITheme.TEXT_MAIN)
		_lbl_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_lbl_body.add_theme_constant_override("line_spacing", 2)
		vb.add_child(_lbl_body)

		var btn_hb: HBoxContainer = HBoxContainer.new()
		btn_hb.add_theme_constant_override("separation", 6)
		vb.add_child(btn_hb)

		_btn_encyclopedia = UITheme.make_button(_lbl_encyc_text, Vector2(72.0, 25.0), 11)
		_btn_encyclopedia.focus_mode = Control.FOCUS_NONE
		_btn_encyclopedia.pressed.connect(_on_encyclopedia)
		btn_hb.add_child(_btn_encyclopedia)

		_btn_action = UITheme.make_button("", Vector2(76.0, 25.0), 11)
		_btn_action.focus_mode = Control.FOCUS_NONE
		UITheme.apply_button_plaque(_btn_action, Color(1.12, 0.96, 0.72, 0.98), UITheme.GOLD, 10.0, 3.0)
		_btn_action.add_theme_color_override("font_color", UITheme.GOLD.lightened(0.14))
		_btn_action.pressed.connect(_on_action)
		btn_hb.add_child(_btn_action)

		var sp: Control = Control.new()
		sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
		btn_hb.add_child(sp)

		_btn_dismiss = UITheme.make_button(_lbl_dismiss_text, Vector2(60.0, 25.0), 11)
		_btn_dismiss.focus_mode = Control.FOCUS_NONE
		_btn_dismiss.pressed.connect(_on_dismiss)
		btn_hb.add_child(_btn_dismiss)

	func configure_labels(micro_hints: Dictionary) -> void:
		if micro_hints.is_empty():
			return
		var s_enc: String = String(micro_hints.get("hint_card_btn_encyclopedia", ""))
		if not s_enc.is_empty():
			_lbl_encyc_text = s_enc
		var s_dis: String = String(micro_hints.get("hint_card_btn_dismiss", ""))
		if not s_dis.is_empty():
			_lbl_dismiss_text = s_dis
		var s_mut: String = String(micro_hints.get("hint_card_btn_mute", ""))
		if not s_mut.is_empty():
			_lbl_mute_text = s_mut
		if _btn_encyclopedia != null:
			_btn_encyclopedia.text = _lbl_encyc_text
		if _btn_dismiss != null:
			_btn_dismiss.text = _lbl_dismiss_text
		if _btn_mute != null:
			_btn_mute.text = _lbl_mute_text

	func has_active_hint() -> bool:
		return visible and not _current_hint.is_empty()

	func get_current_hint_id() -> String:
		return String(_current_hint.get("id", ""))

	func present(hint: Dictionary) -> void:
		if hint.is_empty():
			return
		_ensure_built()
		_current_hint = hint.duplicate(true)
		if _lbl_title != null:
			_lbl_title.text = String(_current_hint.get("title", _current_hint.get("title_zh", "")))
		if _lbl_body != null:
			_lbl_body.text = String(_current_hint.get("text", _current_hint.get("text_zh", "")))
		var concept: String = String(_current_hint.get("concept", ""))
		if _btn_encyclopedia != null:
			_btn_encyclopedia.text = _lbl_encyc_text
			_btn_encyclopedia.visible = not concept.is_empty()
		var act: Dictionary = _current_hint.get("action", {}) as Dictionary if _current_hint.get("action") is Dictionary else {}
		var act_type: String = String(act.get("type", "none"))
		var act_label: String = String(act.get("label_zh", ""))
		if _btn_action != null:
			_btn_action.visible = (not act_type.is_empty() and act_type != "none")
			_btn_action.text = act_label if not act_label.is_empty() else "前往"
		if _btn_dismiss != null:
			_btn_dismiss.text = _lbl_dismiss_text
		if _btn_mute != null:
			_btn_mute.text = _lbl_mute_text
		visible = true

	func clear_banner() -> void:
		_current_hint.clear()
		visible = false

	func _on_encyclopedia() -> void:
		if _current_hint.is_empty():
			return
		var h: Dictionary = _current_hint.duplicate(true)
		clear_banner()
		encyclopedia_requested.emit(String(h.get("concept", "")), String(h.get("id", "")))

	func _on_action() -> void:
		if _current_hint.is_empty():
			return
		var h: Dictionary = _current_hint.duplicate(true)
		clear_banner()
		var act: Dictionary = h.get("action", {}) as Dictionary if h.get("action") is Dictionary else {}
		action_requested.emit(act, String(h.get("highlight", "")), String(h.get("id", "")))

	func _on_dismiss() -> void:
		if _current_hint.is_empty():
			return
		var hid: String = String(_current_hint.get("id", ""))
		clear_banner()
		dismissed.emit(hid)

	func _on_mute() -> void:
		if _current_hint.is_empty():
			return
		var grp: String = String(_current_hint.get("group", ""))
		var hid: String = String(_current_hint.get("id", ""))
		clear_banner()
		muted.emit(grp, hid)


# =========================================================================
# 4-Edge Gold Anchor Highlight Pulse Overlay (ColorRect strips only)
# =========================================================================

class _AnchorPulseFrame extends Control:
	const BORDER_THICK: float = 3.0
	const PAD_PX: float = 3.0
	const PULSE_CYCLES: int = 3
	const HALF_CYCLE_SEC: float = 0.28

	var _target: Control = null
	var _edges: Array[ColorRect] = []
	var _tween: Tween = null
	var _elapsed: float = 0.0
	var _max_lifetime: float = 2.4

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		var col: Color = UITheme.GOLD.lightened(0.24)
		for i: int in range(4):
			var strip: ColorRect = ColorRect.new()
			strip.color = col
			strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
			add_child(strip)
			_edges.append(strip)

	func start(target: Control) -> void:
		_target = target
		_sync_rect()
		if not is_inside_tree():
			return
		modulate.a = 0.2
		_tween = create_tween()
		for _i: int in range(PULSE_CYCLES):
			_tween.tween_property(self, "modulate:a", 1.0, HALF_CYCLE_SEC).set_trans(Tween.TRANS_SINE)
			_tween.tween_property(self, "modulate:a", 0.18, HALF_CYCLE_SEC).set_trans(Tween.TRANS_SINE)
		_tween.tween_callback(queue_free)

	func stop_immediately() -> void:
		if _tween != null and is_instance_valid(_tween):
			_tween.kill()
		_tween = null

	func _process(delta: float) -> void:
		_elapsed += delta
		if _elapsed >= _max_lifetime or _target == null or not is_instance_valid(_target) or not _target.is_visible_in_tree():
			if _tween != null and is_instance_valid(_tween):
				_tween.kill()
			queue_free()
			return
		_sync_rect()

	func _sync_rect() -> void:
		if _target == null or not is_instance_valid(_target) or _edges.size() < 4:
			return
		var r: Rect2 = _target.get_global_rect().grow(PAD_PX)
		var t: float = BORDER_THICK
		# Top strip
		_edges[0].position = r.position
		_edges[0].size = Vector2(maxf(0.0, r.size.x), t)
		# Bottom strip
		_edges[1].position = Vector2(r.position.x, r.position.y + r.size.y - t)
		_edges[1].size = Vector2(maxf(0.0, r.size.x), t)
		# Left strip
		_edges[2].position = Vector2(r.position.x, r.position.y + t)
		_edges[2].size = Vector2(t, maxf(0.0, r.size.y - 2.0 * t))
		# Right strip
		_edges[3].position = Vector2(r.position.x + r.size.x - t, r.position.y + t)
		_edges[3].size = Vector2(t, maxf(0.0, r.size.y - 2.0 * t))
