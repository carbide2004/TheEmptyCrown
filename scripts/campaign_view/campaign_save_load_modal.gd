class_name CampaignSaveLoadModal
extends Control
## Bannerlord-styled 6-Slot Save & Load Manager Modal (autosave + slot_1..slot_5).
## Supports two modes:
## - MODE_SAVE_LOAD: in-campaign manager (Save with optional note + Load + Delete)
## - MODE_LOAD_ONLY: main-menu archive browser (Load + Delete)

signal closed()
signal save_slot_requested(slot_id: String, note_zh: String)
signal load_slot_requested(slot_id: String)
signal delete_slot_requested(slot_id: String)

const MODE_SAVE_LOAD: String = "save_load"
const MODE_LOAD_ONLY: String = "load_only"

var _mode: String = MODE_LOAD_ONLY
var _registry: DataRegistry = null
var _current_campaign: CampaignWorld = null
var _armed_action: String = "" # "" | "save" | "load" | "delete"
var _armed_slot_id: String = ""
var _last_slots: Array[Dictionary] = []

var _modal_panel: PanelContainer
var _lbl_title: Label
var _lbl_slot_count: Label
var _note_bar: PanelContainer
var _input_note: LineEdit
var _lbl_tutorial_notice: Label
var _lbl_feedback: Label
var _scroll: ScrollContainer
var _slots_vbox: VBoxContainer


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	set_process_input(false)
	_build_ui()


func open_modal(mode: String, registry: DataRegistry, current_campaign: CampaignWorld = null) -> void:
	_mode = mode if (mode == MODE_SAVE_LOAD or mode == MODE_LOAD_ONLY) else MODE_LOAD_ONLY
	_registry = registry
	_current_campaign = current_campaign
	_armed_action = ""
	_armed_slot_id = ""
	_sync_panel_size()
	if _lbl_title != null:
		_lbl_title.text = "存档与读档管理" if _mode == MODE_SAVE_LOAD else "读取战役存档"
	if _note_bar != null:
		_note_bar.visible = (_mode == MODE_SAVE_LOAD)
	if _lbl_tutorial_notice != null:
		_lbl_tutorial_notice.visible = (_mode == MODE_SAVE_LOAD and _current_campaign != null and _current_campaign.is_tutorial_campaign)
	if _input_note != null:
		_input_note.release_focus()
	refresh_slots("")
	visible = true
	set_process_input(true)


func close_modal() -> void:
	if not visible:
		return
	_armed_action = ""
	_armed_slot_id = ""
	if _input_note != null:
		_input_note.release_focus()
	set_process_input(false)
	visible = false
	closed.emit()


func is_text_input_focused() -> bool:
	return _input_note != null and _input_note.has_focus()


func clear_note_input() -> void:
	if _input_note != null:
		_input_note.text = ""


func get_slot_snapshots() -> Array[Dictionary]:
	return _last_slots


func refresh_slots(feedback_text: String = "", is_error: bool = false) -> void:
	_armed_action = ""
	_armed_slot_id = ""
	_set_feedback(feedback_text, is_error)
	_rebuild_slot_cards()


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event is InputEventKey:
		var kev: InputEventKey = event as InputEventKey
		if kev.pressed and not kev.echo and kev.keycode == KEY_ESCAPE:
			get_viewport().set_input_as_handled()
			close_modal()


func _sync_panel_size() -> void:
	if _modal_panel == null:
		return
	var target_w: float = 920.0
	var target_h: float = 680.0
	if is_inside_tree():
		var vp: Vector2 = get_viewport().get_visible_rect().size
		if vp.x > 120.0 and vp.y > 120.0:
			target_w = minf(920.0, vp.x - 48.0)
			target_h = minf(680.0, vp.y - 44.0)
	_modal_panel.custom_minimum_size = Vector2(target_w, target_h)


func _set_feedback(text: String, is_error: bool = false) -> void:
	if _lbl_feedback == null:
		return
	_lbl_feedback.text = text
	_lbl_feedback.visible = not text.is_empty()
	if is_error:
		_lbl_feedback.add_theme_color_override("font_color", Color(0.98, 0.50, 0.42))
	else:
		_lbl_feedback.add_theme_color_override("font_color", Color(0.68, 0.96, 0.68))


func _set_confirm_feedback(text: String) -> void:
	if _lbl_feedback == null:
		return
	_lbl_feedback.text = text
	_lbl_feedback.visible = not text.is_empty()
	_lbl_feedback.add_theme_color_override("font_color", Color(0.98, 0.78, 0.36))


func _build_ui() -> void:
	var backdrop: ColorRect = ColorRect.new()
	backdrop.name = "SaveLoadBackdrop"
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.color = Color(0.035, 0.028, 0.022, 0.78)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(backdrop)

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	_modal_panel = PanelContainer.new()
	_modal_panel.name = "SaveLoadPanel"
	_modal_panel.custom_minimum_size = Vector2(920.0, 680.0)
	_modal_panel.add_theme_stylebox_override("panel", UITheme.make_panel_style(UITheme.BG_DARK, UITheme.GOLD, 3, 4, 18.0, 14.0))
	center.add_child(_modal_panel)

	var vb: VBoxContainer = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	_modal_panel.add_child(vb)

	# Header Row
	var header: HBoxContainer = HBoxContainer.new()
	header.alignment = BoxContainer.ALIGNMENT_CENTER
	header.add_theme_constant_override("separation", 10)
	vb.add_child(header)

	header.add_child(UIIcon.create("save", 22.0, UITheme.GOLD))

	_lbl_title = UITheme.make_label("存档与读档管理", 21, UITheme.GOLD)
	_lbl_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_lbl_title)

	_lbl_slot_count = UITheme.make_label("已有 0 / 6 份存档", 12, UITheme.TEXT_DIM)
	header.add_child(_lbl_slot_count)

	var btn_close: Button = UITheme.make_button("关闭 (Esc)", Vector2(106.0, 32.0), 13)
	btn_close.pressed.connect(close_modal)
	header.add_child(btn_close)

	vb.add_child(UITheme.make_divider(820.0, 12.0))

	# Optional Save Note Bar (shown in MODE_SAVE_LOAD)
	_note_bar = PanelContainer.new()
	_note_bar.name = "SaveNoteBar"
	_note_bar.add_theme_stylebox_override("panel", UITheme.make_card_style(Color(0.115, 0.096, 0.078, 0.94), UITheme.BORDER_MUTED, 1, 12.0, 7.0))
	vb.add_child(_note_bar)

	var note_hb: HBoxContainer = HBoxContainer.new()
	note_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	note_hb.add_theme_constant_override("separation", 10)
	_note_bar.add_child(note_hb)

	note_hb.add_child(UITheme.make_label("存档备注：", 13, UITheme.GOLD))

	_input_note = LineEdit.new()
	_input_note.name = "SaveNoteLineEdit"
	_input_note.placeholder_text = "可选备注（例如：攻打金狮城前 / 自立称王前）"
	_input_note.max_length = 40
	_input_note.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_input_note.custom_minimum_size = Vector2(260.0, 30.0)
	_input_note.add_theme_font_size_override("font_size", 13)
	_input_note.add_theme_color_override("font_color", UITheme.TEXT_MAIN)
	_input_note.add_theme_color_override("font_placeholder_color", UITheme.TEXT_DIM)
	_input_note.add_theme_stylebox_override("normal", UITheme.make_panel_style(Color(0.09, 0.075, 0.06, 0.96), UITheme.BORDER_MUTED, 1, 2, 10.0, 5.0))
	_input_note.add_theme_stylebox_override("focus", UITheme.make_panel_style(Color(0.115, 0.094, 0.072, 0.98), UITheme.GOLD, 1, 2, 10.0, 5.0))
	_input_note.text_submitted.connect(func(_t: String) -> void: _input_note.release_focus())
	note_hb.add_child(_input_note)

	var hint_lbl: Label = UITheme.make_label("F5 随时快速存入「自动/快速存档」", 11, UITheme.TEXT_DIM)
	note_hb.add_child(hint_lbl)

	# Optional Tutorial notice (shown when opening Save/Load from a tutorial campaign)
	_lbl_tutorial_notice = UITheme.make_label(
		"当前处于【新手教程战役】：可直接读取任意正式存档槽；若保存到下方正式槽位，将自动转为正式战役（按 F5 可存入独立教程槽）。",
		12, UITheme.GOLD
	)
	_lbl_tutorial_notice.visible = false
	_lbl_tutorial_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(_lbl_tutorial_notice)

	# Instant confirmation / status feedback label
	_lbl_feedback = UITheme.make_label("", 13, Color(0.68, 0.96, 0.68))
	_lbl_feedback.visible = false
	_lbl_feedback.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(_lbl_feedback)

	# Scrollable 6-Slot Cards List
	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vb.add_child(_scroll)

	_slots_vbox = VBoxContainer.new()
	_slots_vbox.name = "SaveSlotCards"
	_slots_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_slots_vbox.add_theme_constant_override("separation", 8)
	_scroll.add_child(_slots_vbox)


func _rebuild_slot_cards() -> void:
	if _slots_vbox == null:
		return
	var prev_scroll: int = _scroll.scroll_vertical if _scroll != null else 0
	for ch: Node in _slots_vbox.get_children():
		_slots_vbox.remove_child(ch)
		ch.queue_free()

	_last_slots = CampaignSaveStore.list_formal_slots(_registry)
	var occupied_count: int = 0
	for slot: Dictionary in _last_slots:
		if bool(slot.get("exists", false)):
			occupied_count += 1
			_slots_vbox.add_child(_build_occupied_card(slot))
		else:
			_slots_vbox.add_child(_build_empty_card(slot))

	if _lbl_slot_count != null:
		_lbl_slot_count.text = "已有 %d / %d 份存档" % [occupied_count, _last_slots.size()]
	if _scroll != null:
		_scroll.scroll_vertical = prev_scroll


func _build_occupied_card(slot: Dictionary) -> PanelContainer:
	var sid: String = String(slot.get("slot_id", ""))
	var is_auto: bool = (sid == CampaignSaveStore.AUTO_SLOT_ID)
	var title_zh: String = String(slot.get("title_zh", sid))
	var warband: String = String(slot.get("warband_name", "自由佣兵团"))
	var note_zh: String = String(slot.get("note_zh", ""))
	var color_hex: String = String(slot.get("color_hex", "#D4A338"))
	var day_num: int = int(slot.get("day", 1))
	var gold_num: int = int(slot.get("gold", 0))
	var troops_num: int = int(slot.get("troops", 0))
	var party_lim: int = int(slot.get("party_limit", 0))
	var fac_name: String = String(slot.get("faction_name_zh", ""))
	var standing_zh: String = String(slot.get("standing_zh", ""))
	var saved_text: String = String(slot.get("saved_at_text", ""))

	var card: PanelContainer = PanelContainer.new()
	card.name = "SlotCard_" + sid
	var border_col: Color = UITheme.GOLD if is_auto else UITheme.BORDER_MUTED
	var accent_bar_col: Color = Color.from_string(color_hex, UITheme.GOLD)
	card.add_theme_stylebox_override("panel", UITheme.make_card_style(UITheme.BG_ROW, border_col, 1, 12.0, 8.0, accent_bar_col, 4.0))

	var row: HBoxContainer = HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 12)
	card.add_child(row)

	# Middle info column
	var info_vb: VBoxContainer = VBoxContainer.new()
	info_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info_vb.add_theme_constant_override("separation", 5)
	row.add_child(info_vb)

	# Line 1: Bold gold slot title + warband name + optional note tag
	var line1: HBoxContainer = HBoxContainer.new()
	line1.alignment = BoxContainer.ALIGNMENT_BEGIN
	line1.add_theme_constant_override("separation", 8)
	info_vb.add_child(line1)

	var lbl_slot: Label = UITheme.make_label(title_zh, 15, UITheme.GOLD)
	line1.add_child(lbl_slot)

	var lbl_band: Label = UITheme.make_label("·  %s" % warband, 15, UITheme.TEXT_MAIN)
	line1.add_child(lbl_band)

	if not note_zh.is_empty():
		var lbl_note: Label = UITheme.make_label("「%s」" % note_zh, 12, Color(0.88, 0.82, 0.62))
		line1.add_child(lbl_note)

	# Line 2: Crisp UIIcon chips
	var line2: HBoxContainer = HBoxContainer.new()
	line2.alignment = BoxContainer.ALIGNMENT_BEGIN
	line2.add_theme_constant_override("separation", 12)
	info_vb.add_child(line2)

	line2.add_child(UITheme.make_stat_chip("sun", "第 %d 天" % day_num, UITheme.GOLD, UITheme.TEXT_MAIN, 12, 13.0))

	var realm_label: String = standing_zh
	if realm_label.is_empty():
		realm_label = fac_name if not fac_name.is_empty() else "自由佣兵团"
	elif realm_label == "自由佣兵团" and not fac_name.is_empty():
		realm_label = "%s · 自由佣兵" % fac_name
	line2.add_child(UITheme.make_stat_chip("crown", realm_label, UITheme.GOLD, UITheme.TEXT_MAIN, 12, 13.0))

	line2.add_child(UITheme.make_stat_chip("gold", "%d 金" % gold_num, UITheme.GOLD, UITheme.GOLD, 12, 13.0))

	var troop_str: String = ("%d/%d 人" % [troops_num, party_lim]) if party_lim > 0 else ("%d 人" % troops_num)
	line2.add_child(UITheme.make_stat_chip("troops", troop_str, Color(0.80, 0.78, 0.72), UITheme.TEXT_MAIN, 12, 13.0))

	var time_str: String = saved_text if not saved_text.is_empty() else "旧版存档"
	line2.add_child(UITheme.make_stat_chip("journal", time_str, UITheme.TEXT_DIM, UITheme.TEXT_DIM, 12, 13.0))

	# Right-side action buttons
	var actions: HBoxContainer = HBoxContainer.new()
	actions.alignment = BoxContainer.ALIGNMENT_END
	actions.add_theme_constant_override("separation", 6)
	row.add_child(actions)

	if _mode == MODE_SAVE_LOAD:
		var save_armed: bool = (_armed_action == "save" and _armed_slot_id == sid)
		var btn_save: Button = UITheme.make_button("确认覆盖?" if save_armed else "保存", Vector2(84.0, 34.0), 13)
		btn_save.name = "BtnSave_" + sid
		if save_armed:
			btn_save.add_theme_color_override("font_color", Color(1.0, 0.84, 0.42))
			UITheme.apply_button_tint(btn_save, Color(0.36, 0.24, 0.10, 0.96), UITheme.GOLD, 2, 8.0, 4.0)
		var sid_save: String = sid
		var title_save: String = title_zh
		btn_save.pressed.connect(func() -> void: _on_save_occupied_pressed(sid_save, title_save))
		actions.add_child(btn_save)

	var load_armed: bool = (_mode == MODE_SAVE_LOAD and _armed_action == "load" and _armed_slot_id == sid)
	var btn_load: Button = UITheme.make_button("确认读取?" if load_armed else "读取", Vector2(84.0, 34.0), 13)
	btn_load.name = "BtnLoad_" + sid
	btn_load.add_theme_color_override("font_color", UITheme.GOLD.lightened(0.12))
	UITheme.apply_button_plaque(
		btn_load,
		Color(1.24, 1.00, 0.68, 1.0) if load_armed else Color(1.16, 0.96, 0.72, 1.0),
		UITheme.GOLD,
		10.0,
		4.0
	)
	var sid_load: String = sid
	var title_load: String = title_zh
	btn_load.pressed.connect(func() -> void: _on_load_pressed(sid_load, title_load))
	actions.add_child(btn_load)

	var del_armed: bool = (_armed_action == "delete" and _armed_slot_id == sid)
	var btn_del: Button = UITheme.make_button("确认删除?" if del_armed else "删除", Vector2(78.0, 34.0), 13)
	btn_del.name = "BtnDelete_" + sid
	btn_del.add_theme_color_override("font_color", Color(1.0, 0.46, 0.40) if del_armed else Color(0.92, 0.56, 0.48))
	if del_armed:
		UITheme.apply_button_tint(btn_del, Color(0.34, 0.13, 0.11, 0.96), Color(0.92, 0.42, 0.36), 2, 8.0, 4.0)
	var sid_del: String = sid
	var title_del: String = title_zh
	btn_del.pressed.connect(func() -> void: _on_delete_pressed(sid_del, title_del))
	actions.add_child(btn_del)

	return card


func _build_empty_card(slot: Dictionary) -> PanelContainer:
	var sid: String = String(slot.get("slot_id", ""))
	var title_zh: String = String(slot.get("title_zh", sid))

	var card: PanelContainer = PanelContainer.new()
	card.name = "SlotCard_" + sid
	card.add_theme_stylebox_override(
		"panel",
		UITheme.make_card_style(Color(0.105, 0.090, 0.074, 0.82), Color(0.32, 0.27, 0.20, 0.72), 1, 12.0, 8.0, Color(0.34, 0.29, 0.22, 0.52), 4.0)
	)

	var row: HBoxContainer = HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 12)
	card.add_child(row)

	var lbl_empty: Label = UITheme.make_label("%s · 空闲" % title_zh, 14, UITheme.TEXT_DIM)
	lbl_empty.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(lbl_empty)

	if _mode == MODE_SAVE_LOAD:
		var btn_save_here: Button = UITheme.make_button("保存至此槽", Vector2(118.0, 34.0), 13)
		btn_save_here.name = "BtnSave_" + sid
		btn_save_here.add_theme_color_override("font_color", UITheme.GOLD)
		var sid_cap: String = sid
		btn_save_here.pressed.connect(func() -> void:
			_armed_action = ""
			_armed_slot_id = ""
			save_slot_requested.emit(sid_cap, _get_note_text())
		)
		row.add_child(btn_save_here)

	return card


func _get_note_text() -> String:
	return _input_note.text.strip_edges() if _input_note != null else ""


func _on_save_occupied_pressed(slot_id: String, title_zh: String) -> void:
	if _armed_action == "save" and _armed_slot_id == slot_id:
		_armed_action = ""
		_armed_slot_id = ""
		save_slot_requested.emit(slot_id, _get_note_text())
		return
	_armed_action = "save"
	_armed_slot_id = slot_id
	_set_confirm_feedback("再次点击「确认覆盖?」将覆盖 %s（旧档自动留存 .bak 备份）。" % title_zh)
	_rebuild_slot_cards()


func _on_load_pressed(slot_id: String, title_zh: String) -> void:
	if _mode == MODE_LOAD_ONLY:
		_armed_action = ""
		_armed_slot_id = ""
		load_slot_requested.emit(slot_id)
		return
	if _armed_action == "load" and _armed_slot_id == slot_id:
		_armed_action = ""
		_armed_slot_id = ""
		load_slot_requested.emit(slot_id)
		return
	_armed_action = "load"
	_armed_slot_id = slot_id
	_set_confirm_feedback("再次点击「确认读取?」将加载 %s（当前未保存的进度将会丢失）。" % title_zh)
	_rebuild_slot_cards()


func _on_delete_pressed(slot_id: String, title_zh: String) -> void:
	if _armed_action == "delete" and _armed_slot_id == slot_id:
		_armed_action = ""
		_armed_slot_id = ""
		delete_slot_requested.emit(slot_id)
		return
	_armed_action = "delete"
	_armed_slot_id = slot_id
	_set_confirm_feedback("再次点击「确认删除?」将永久移除 %s 及其 .bak 备份！" % title_zh)
	_rebuild_slot_cards()
