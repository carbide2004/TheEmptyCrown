class_name CampaignSettlementModal
extends Control
## Mount & Blade II: Bannerlord-inspired Two-Layer Settlement Menu & Workbench.
## Layer 1 (Overview / Village): Left-docked vertical drawer + top-center settlement header plaque
## leaving ~70% of the live 3D campaign map open on the right.
## Layer 2 (Workbench): Full-screen focused management for Market, Tavern, Bounty, Court, Garrison,
## Construction, and Workshops/Caravans with 1-click sub-tab switching.

signal closed()
signal state_changed()
signal rest_started(settlement_id: String)
signal encyclopedia_requested(entry_key: String)
signal hint_encyclopedia_requested(concept_key: String, hint_id: String)
signal hint_action_requested(action: Dictionary, highlight_id: String, hint_id: String)
signal hint_dismissed(hint_id: String)
signal hint_muted(group_id: String, hint_id: String)
signal anchor_registered(anchor_id: String, ctrl: Control)

var _campaign: CampaignWorld = null
var _settlement: CampaignSettlement = null
var _unit_textures: Dictionary = {}

var _town_tab: String = "overview"
var _garrison_subtab: String = "troops" # "troops" | "dungeon"
var _market_cat: String = "all"  # "all" | "food" | "trade" | "mount"

var _backdrop: ColorRect
var _layer1_root: Control
var _header_plaque_wrap: MarginContainer
var _header_plaque: PanelContainer
var _header_plaque_style: PaintedPanelStyle
var _header_faction_bar: ColorRect
var _plaque_title: Label
var _plaque_sub: Label
var _plaque_stats_hb: HFlowContainer

var _drawer_panel: PanelContainer
var _drawer_panel_style: PaintedPanelStyle
var _drawer_faction_bar: ColorRect
var _drawer_kind_lbl: Label
var _drawer_title_lbl: Label
var _drawer_desc_lbl: Label
var _drawer_body: VBoxContainer
var _drawer_hint_slot: VBoxContainer
var _drawer_feedback_slot: VBoxContainer
var _drawer_footer: HBoxContainer

var _layer2_center: CenterContainer
var _modal_panel: PanelContainer
var _btn_back_overview: Button
var _lbl_title: Label
var _lbl_subtitle: Label
var _workbench_tabs_hb: HBoxContainer
var _workbench_res_hb: HBoxContainer
var _workbench_actions_hb: HBoxContainer
var _workbench_hint_slot: VBoxContainer
var _workbench_feedback_slot: VBoxContainer
var _body_container: VBoxContainer

var _hint_banner: CampaignHintCard.InlineBanner
var _lbl_feedback: Label
var _btn_encyclopedia: Button
var _btn_leave: Button

var _buy_scroll: ScrollContainer = null
var _sell_scroll: ScrollContainer = null
var _saved_buy_scroll_v: int = 0
var _saved_sell_scroll_v: int = 0
var _garrison_scrolls: Array[ScrollContainer] = []


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	_build_ui()


func open_for_settlement(campaign: CampaignWorld, settlement: CampaignSettlement, unit_textures: Dictionary) -> void:
	_campaign = campaign
	_settlement = settlement
	_unit_textures = unit_textures
	_set_feedback("")
	clear_inline_hint()
	if _campaign != null:
		configure_hint_labels(_campaign.hints.micro_hints)
	_town_tab = "overview"
	_garrison_subtab = "troops"
	_market_cat = "all"
	_saved_buy_scroll_v = 0
	_saved_sell_scroll_v = 0
	_refresh()
	visible = true
	if _campaign != null and _settlement != null and _settlement.kind == "village" and not _campaign.is_faction_hostile_to_player(_settlement.faction_id):
		_campaign.hints.notify_ui("settlement_village", {
			"n": str(_settlement.recruits_available),
			"village": _settlement.name_zh,
		}, _campaign)


func configure_hint_labels(micro_hints: Dictionary) -> void:
	if _hint_banner != null:
		_hint_banner.configure_labels(micro_hints)


func present_inline_hint(hint: Dictionary) -> void:
	if _hint_banner == null or hint.is_empty():
		return
	if _campaign != null:
		_hint_banner.configure_labels(_campaign.hints.micro_hints)
	_hint_banner.present(hint)


func clear_inline_hint() -> void:
	if _hint_banner != null:
		_hint_banner.clear_banner()


func has_active_inline_hint() -> bool:
	return _hint_banner != null and _hint_banner.has_active_hint()


func _play_ui_sfx(cue_id: String, gain_db: float = 0.0) -> void:
	var tree: SceneTree = get_tree()
	var ua: Node = tree.root.get_node_or_null("UIAudio") if (tree != null and tree.root != null) else null
	if ua != null:
		ua.call("play_sfx", cue_id, gain_db)


func _set_feedback(text: String) -> void:
	if _lbl_feedback == null:
		return
	_lbl_feedback.text = text
	_lbl_feedback.visible = not text.is_empty()


func close_modal() -> void:
	clear_inline_hint()
	visible = false
	closed.emit()


func _is_layer1() -> bool:
	return _town_tab == "overview"


func _reparent_control(ctrl: Control, target: Control) -> void:
	if ctrl == null or target == null or ctrl.get_parent() == target:
		return
	if ctrl.get_parent() != null:
		ctrl.get_parent().remove_child(ctrl)
	target.add_child(ctrl)


func _make_drawer_panel_style() -> PaintedPanelStyle:
	var sb: PaintedPanelStyle = PaintedPanelStyle.new()
	sb.bg_color = UITheme.BG_DARK
	sb.border_color = UITheme.GOLD
	sb.border_width = 2
	sb.chamfer = 3.0
	sb.framed = true
	sb.top_trim_color = UITheme.GOLD
	sb.content_margin_left = 18.0
	sb.content_margin_right = 18.0
	sb.content_margin_top = 16.0
	sb.content_margin_bottom = 14.0
	return sb


func _make_section_card_style(
	bg: Color = UITheme.BG_PANEL,
	border: Color = UITheme.BORDER_MUTED,
	pad_x: float = 12.0,
	pad_y: float = 10.0,
	accent_bar: Color = Color(0.0, 0.0, 0.0, 0.0)
) -> PaintedPanelStyle:
	return UITheme.make_card_style(bg, border, 2, pad_x, pad_y, accent_bar, 4.0)


func _make_row_card_style(
	bg: Color = UITheme.BG_ROW,
	pad_x: float = 9.0,
	pad_y: float = 5.0,
	accent_bar: Color = Color(0.0, 0.0, 0.0, 0.0)
) -> PaintedPanelStyle:
	return UITheme.make_card_style(bg, UITheme.BORDER_MUTED, 1, pad_x, pad_y, accent_bar, 3.5)


func _make_nav_button(icon_id: String, title_text: String, subtitle_text: String, badge_text: String, badge_color: Color, on_press: Callable, icon_tint: Color = UITheme.GOLD) -> Button:
	var btn: Button = UITheme.make_menu_nav_button(title_text, "", Vector2(0.0, 52.0))
	btn.text = ""
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var mc: MarginContainer = MarginContainer.new()
	mc.set_anchors_preset(Control.PRESET_FULL_RECT)
	mc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mc.add_theme_constant_override("margin_left", 14)
	mc.add_theme_constant_override("margin_right", 12)
	mc.add_theme_constant_override("margin_top", 5)
	mc.add_theme_constant_override("margin_bottom", 5)
	btn.add_child(mc)

	var hb: HBoxContainer = HBoxContainer.new()
	hb.alignment = BoxContainer.ALIGNMENT_CENTER
	hb.add_theme_constant_override("separation", 12)
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mc.add_child(hb)

	var ic: UIIcon = UIIcon.create(icon_id, 18.0, icon_tint)
	hb.add_child(ic)

	var text_vb: VBoxContainer = VBoxContainer.new()
	text_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text_vb.alignment = BoxContainer.ALIGNMENT_CENTER
	text_vb.add_theme_constant_override("separation", 1)
	text_vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.add_child(text_vb)

	var t_lbl: Label = UITheme.make_label(title_text, 16, UITheme.TEXT_MAIN)
	t_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	text_vb.add_child(t_lbl)

	if not subtitle_text.is_empty():
		var s_lbl: Label = UITheme.make_label(subtitle_text, 11, UITheme.TEXT_DIM)
		s_lbl.clip_text = true
		s_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		text_vb.add_child(s_lbl)

	if not badge_text.is_empty():
		var b_lbl: Label = UITheme.make_label(badge_text, 12, badge_color)
		b_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		b_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hb.add_child(b_lbl)

	btn.pressed.connect(on_press)
	return btn


func _build_ui() -> void:
	_backdrop = ColorRect.new()
	_backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	_backdrop.color = Color(0.03, 0.025, 0.02, 0.18)
	add_child(_backdrop)

	# Shared interactive controls (always single-instance, reparented between Layer 1 and Layer 2)
	_hint_banner = CampaignHintCard.InlineBanner.new()
	_hint_banner.encyclopedia_requested.connect(func(ck: String, hid: String) -> void: hint_encyclopedia_requested.emit(ck, hid))
	_hint_banner.action_requested.connect(func(act: Dictionary, hl: String, hid: String) -> void: hint_action_requested.emit(act, hl, hid))
	_hint_banner.dismissed.connect(func(hid: String) -> void: hint_dismissed.emit(hid))
	_hint_banner.muted.connect(func(grp: String, hid: String) -> void: hint_muted.emit(grp, hid))

	_lbl_feedback = UITheme.make_label("", 12, Color(0.96, 0.84, 0.36))
	_lbl_feedback.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_lbl_feedback.visible = false

	_lbl_subtitle = UITheme.make_label("", 12, UITheme.TEXT_DIM)
	_lbl_subtitle.visible = false
	add_child(_lbl_subtitle)

	_btn_encyclopedia = UITheme.make_button("查看百科", Vector2(94.0, 32.0), 12)
	_btn_encyclopedia.name = "SettlementEncyclopediaButton"
	_btn_encyclopedia.pressed.connect(func() -> void:
		if _settlement != null:
			encyclopedia_requested.emit("settlement:" + _settlement.id)
	)

	_btn_leave = UITheme.make_button("离开定居点 (Esc)", Vector2(138.0, 32.0), 12)
	_btn_leave.pressed.connect(close_modal)
	_btn_leave.set_meta("anchor_id", "settlement.leave")

	# =========================================================================
	# LAYER 1: Bannerlord Left-Docked Curtain + Top-Center Settlement Plaque
	# =========================================================================
	_layer1_root = Control.new()
	_layer1_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_layer1_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_layer1_root)

	# Top-Center Settlement Header Plaque (bounded over the open 3D map area to the right of drawer)
	_header_plaque_wrap = MarginContainer.new()
	_header_plaque_wrap.anchor_left = 0.0
	_header_plaque_wrap.anchor_right = 1.0
	_header_plaque_wrap.anchor_top = 0.0
	_header_plaque_wrap.anchor_bottom = 0.0
	_header_plaque_wrap.offset_left = 456.0
	_header_plaque_wrap.offset_right = -352.0
	_header_plaque_wrap.offset_top = 12.0
	_header_plaque_wrap.offset_bottom = 152.0
	_header_plaque_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer1_root.add_child(_header_plaque_wrap)

	_header_plaque = PanelContainer.new()
	_header_plaque.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_header_plaque.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_header_plaque_style = UITheme.make_drawer_style(UITheme.BG_DARK, UITheme.GOLD, 14.0, 9.0)
	_header_plaque.add_theme_stylebox_override("panel", _header_plaque_style)
	_header_plaque_wrap.add_child(_header_plaque)

	var plaque_vb: VBoxContainer = VBoxContainer.new()
	plaque_vb.add_theme_constant_override("separation", 5)
	plaque_vb.alignment = BoxContainer.ALIGNMENT_CENTER
	_header_plaque.add_child(plaque_vb)

	_header_faction_bar = ColorRect.new()
	_header_faction_bar.custom_minimum_size = Vector2(180.0, 3.0)
	_header_faction_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_header_faction_bar.color = UITheme.GOLD
	plaque_vb.add_child(_header_faction_bar)

	var plaque_head_hb: HBoxContainer = HBoxContainer.new()
	plaque_head_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	plaque_head_hb.add_theme_constant_override("separation", 10)
	plaque_vb.add_child(plaque_head_hb)

	_plaque_title = UITheme.make_label("定居点", 20, UITheme.GOLD)
	plaque_head_hb.add_child(_plaque_title)
	_plaque_sub = UITheme.make_label("", 12, UITheme.TEXT_DIM)
	_plaque_sub.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_plaque_sub.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	plaque_head_hb.add_child(_plaque_sub)

	_plaque_stats_hb = HFlowContainer.new()
	_plaque_stats_hb.alignment = FlowContainer.ALIGNMENT_CENTER
	_plaque_stats_hb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_plaque_stats_hb.add_theme_constant_override("h_separation", 10)
	_plaque_stats_hb.add_theme_constant_override("v_separation", 4)
	plaque_vb.add_child(_plaque_stats_hb)

	# Left Vertical Bannerlord Menu Drawer
	_drawer_panel = PanelContainer.new()
	_drawer_panel.anchor_left = 0.0
	_drawer_panel.anchor_top = 0.0
	_drawer_panel.anchor_right = 0.0
	_drawer_panel.anchor_bottom = 1.0
	_drawer_panel.offset_left = 0.0
	_drawer_panel.offset_top = 0.0
	_drawer_panel.offset_right = 420.0
	_drawer_panel.offset_bottom = 0.0
	_drawer_panel_style = _make_drawer_panel_style()
	_drawer_panel.add_theme_stylebox_override("panel", _drawer_panel_style)
	_layer1_root.add_child(_drawer_panel)

	var drawer_vb: VBoxContainer = VBoxContainer.new()
	drawer_vb.add_theme_constant_override("separation", 8)
	_drawer_panel.add_child(drawer_vb)

	_drawer_faction_bar = ColorRect.new()
	_drawer_faction_bar.custom_minimum_size = Vector2(0.0, 4.0)
	_drawer_faction_bar.color = UITheme.GOLD
	drawer_vb.add_child(_drawer_faction_bar)

	var drawer_head_vb: VBoxContainer = VBoxContainer.new()
	drawer_head_vb.add_theme_constant_override("separation", 3)
	drawer_vb.add_child(drawer_head_vb)

	_drawer_kind_lbl = UITheme.make_label("", 11, UITheme.GOLD.lightened(0.10))
	drawer_head_vb.add_child(_drawer_kind_lbl)

	_drawer_title_lbl = UITheme.make_label("定居点", 24, UITheme.GOLD)
	drawer_head_vb.add_child(_drawer_title_lbl)

	_drawer_desc_lbl = UITheme.make_label("", 12, UITheme.TEXT_DIM)
	_drawer_desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	drawer_head_vb.add_child(_drawer_desc_lbl)

	drawer_vb.add_child(UITheme.make_divider(340.0, 14.0))

	_drawer_hint_slot = VBoxContainer.new()
	_drawer_hint_slot.add_theme_constant_override("separation", 4)
	drawer_vb.add_child(_drawer_hint_slot)

	var drawer_scroll: ScrollContainer = ScrollContainer.new()
	drawer_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	drawer_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	drawer_vb.add_child(drawer_scroll)

	_drawer_body = VBoxContainer.new()
	_drawer_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_drawer_body.add_theme_constant_override("separation", 7)
	drawer_scroll.add_child(_drawer_body)

	_drawer_feedback_slot = VBoxContainer.new()
	_drawer_feedback_slot.add_theme_constant_override("separation", 4)
	drawer_vb.add_child(_drawer_feedback_slot)

	var foot_line: ColorRect = ColorRect.new()
	foot_line.custom_minimum_size = Vector2(0.0, 1.0)
	foot_line.color = Color(0.60, 0.48, 0.30, 0.35)
	drawer_vb.add_child(foot_line)

	_drawer_footer = HBoxContainer.new()
	_drawer_footer.add_theme_constant_override("separation", 10)
	drawer_vb.add_child(_drawer_footer)

	# =========================================================================
	# LAYER 2: Full-Screen Focused Workbench
	# =========================================================================
	_layer2_center = CenterContainer.new()
	_layer2_center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_layer2_center.visible = false
	add_child(_layer2_center)

	_modal_panel = PanelContainer.new()
	_modal_panel.custom_minimum_size = Vector2(1240.0, 720.0)
	_modal_panel.add_theme_stylebox_override("panel", UITheme.make_panel_style(UITheme.BG_DARK, UITheme.GOLD, 3, 4, 16.0, 12.0))
	_layer2_center.add_child(_modal_panel)

	var wb_vb: VBoxContainer = VBoxContainer.new()
	wb_vb.add_theme_constant_override("separation", 8)
	_modal_panel.add_child(wb_vb)

	# Workbench Header Bar
	var wb_header: HBoxContainer = HBoxContainer.new()
	wb_header.add_theme_constant_override("separation", 10)
	wb_vb.add_child(wb_header)

	_btn_back_overview = UITheme.make_button("← 返回城池菜单", Vector2(126.0, 32.0), 12)
	_btn_back_overview.add_theme_color_override("font_color", UITheme.GOLD)
	_btn_back_overview.pressed.connect(func() -> void:
		_open_settlement_tab("overview")
	)
	wb_header.add_child(_btn_back_overview)

	_lbl_title = UITheme.make_label("定居点", 18, UITheme.GOLD)
	_lbl_title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	wb_header.add_child(_lbl_title)

	_workbench_tabs_hb = HBoxContainer.new()
	_workbench_tabs_hb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_workbench_tabs_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	_workbench_tabs_hb.add_theme_constant_override("separation", 5)
	wb_header.add_child(_workbench_tabs_hb)

	var res_pill: PanelContainer = PanelContainer.new()
	res_pill.add_theme_stylebox_override("panel", UITheme.make_pill_style(Color(0.08, 0.068, 0.056, 0.88), UITheme.BORDER_MUTED, 10.0, 4.0))
	wb_header.add_child(res_pill)

	_workbench_res_hb = HBoxContainer.new()
	_workbench_res_hb.add_theme_constant_override("separation", 12)
	res_pill.add_child(_workbench_res_hb)

	_workbench_actions_hb = HBoxContainer.new()
	_workbench_actions_hb.add_theme_constant_override("separation", 6)
	wb_header.add_child(_workbench_actions_hb)

	var wb_line: ColorRect = ColorRect.new()
	wb_line.custom_minimum_size = Vector2(0.0, 1.0)
	wb_line.color = Color(0.68, 0.54, 0.32, 0.42)
	wb_vb.add_child(wb_line)

	_workbench_hint_slot = VBoxContainer.new()
	_workbench_hint_slot.add_theme_constant_override("separation", 4)
	wb_vb.add_child(_workbench_hint_slot)

	_workbench_feedback_slot = VBoxContainer.new()
	_workbench_feedback_slot.add_theme_constant_override("separation", 2)
	wb_vb.add_child(_workbench_feedback_slot)

	_body_container = VBoxContainer.new()
	_body_container.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body_container.add_theme_constant_override("separation", 8)
	wb_vb.add_child(_body_container)

	# Place shared controls initially in Layer 1
	_reparent_control(_hint_banner, _drawer_hint_slot)
	_reparent_control(_lbl_feedback, _drawer_feedback_slot)
	_reparent_control(_btn_encyclopedia, _drawer_footer)
	_reparent_control(_btn_leave, _drawer_footer)


func _refresh() -> void:
	if _campaign == null or _settlement == null:
		return
	var s: CampaignSettlement = _settlement
	var p: CampaignParty = _campaign.player
	var mods: Dictionary = _campaign.get_player_modifiers()
	var cat: ItemCatalog = _campaign.item_catalog
	var fdef: Dictionary = _campaign.registry.get_faction(s.faction_id)
	var fname: String = String(fdef.get("name_zh", s.faction_id))
	var fcol: Color = Color.from_string(String(fdef.get("primary_color", "#D4A338")), UITheme.GOLD)
	var kind_zh: String = "大城镇" if s.kind == "town" else ("要塞城堡" if s.kind == "castle" else "村庄")
	var used_w: float = p.get_inventory_weight(cat)
	var max_w: float = p.get_carry_capacity(cat, mods)
	var cap: int = p.get_party_limit(_campaign.rules, mods)
	var food_days: float = p.get_food_days_remaining(_campaign.rules, cat, mods, _campaign.waiting_in_camp)
	var region_tag: String = (" · " + s.region_zh) if not s.region_zh.is_empty() else ""

	# Keep _lbl_subtitle updated for diagnostics/compat
	_lbl_subtitle.text = "%s  |  第纳尔：%d  ·  兵力：%d/%d（伤%d）  ·  负重：%.0f/%.0f%s  ·  军粮：%.1f天（%d种）" % [
		s.description_zh,
		p.gold,
		p.get_total_troops(), cap, p.get_wounded_troops(),
		used_w, max_w, " [超重]" if used_w > max_w + 0.01 else "",
		food_days,
		p.get_food_variety_count(cat),
	]

	if _buy_scroll != null and is_instance_valid(_buy_scroll):
		_saved_buy_scroll_v = _buy_scroll.scroll_vertical
	if _sell_scroll != null and is_instance_valid(_sell_scroll):
		_saved_sell_scroll_v = _sell_scroll.scroll_vertical
	_buy_scroll = null
	_sell_scroll = null
	_garrison_scrolls.clear()

	for ch: Node in _drawer_body.get_children():
		_drawer_body.remove_child(ch)
		ch.queue_free()
	for ch: Node in _body_container.get_children():
		_body_container.remove_child(ch)
		ch.queue_free()
	for ch: Node in _workbench_tabs_hb.get_children():
		_workbench_tabs_hb.remove_child(ch)
		ch.queue_free()
	for ch: Node in _workbench_res_hb.get_children():
		_workbench_res_hb.remove_child(ch)
		ch.queue_free()
	for ch: Node in _plaque_stats_hb.get_children():
		_plaque_stats_hb.remove_child(ch)
		ch.queue_free()

	var is_hostile: bool = _campaign.is_faction_hostile_to_player(s.faction_id)
	if is_hostile and _town_tab != "overview":
		_town_tab = "overview"

	# Always populate workbench sub-tabs for friendly/neutral fortified settlements
	if s.kind != "village" and not is_hostile:
		_populate_workbench_tabs()

	var is_l1: bool = _is_layer1()
	var vp: Vector2 = get_viewport().get_visible_rect().size if is_inside_tree() else Vector2(1280.0, 720.0)

	_layer1_root.visible = is_l1
	_layer2_center.visible = not is_l1
	_backdrop.color = Color(0.03, 0.025, 0.02, 0.18) if is_l1 else Color(0.03, 0.025, 0.02, 0.72)

	if is_l1:
		var drawer_w: float = minf(468.0 if s.kind == "village" else 440.0, vp.x * 0.36)
		_drawer_panel.offset_right = drawer_w
		var right_margin: float = 352.0
		var avail_w: float = maxf(300.0, vp.x - drawer_w - 16.0 - right_margin)
		var plaque_w: float = minf(avail_w, 680.0)
		var extra_pad: float = maxf(0.0, (avail_w - plaque_w) * 0.5)
		_header_plaque_wrap.offset_left = drawer_w + 16.0 + extra_pad
		_header_plaque_wrap.offset_right = -(right_margin + extra_pad)

		_header_faction_bar.color = fcol
		_drawer_faction_bar.color = fcol
		if _header_plaque_style != null:
			_header_plaque_style.top_trim_color = fcol
			_header_plaque.queue_redraw()
		if _drawer_panel_style != null:
			_drawer_panel_style.top_trim_color = fcol
			_drawer_panel.queue_redraw()
		_plaque_title.text = s.name_zh
		_plaque_sub.text = "%s · %s%s" % [kind_zh, fname, region_tag]
		_drawer_kind_lbl.text = "%s · %s%s" % [kind_zh, fname, region_tag]
		_drawer_title_lbl.text = s.name_zh
		_drawer_desc_lbl.text = s.description_zh

		# Top-center stat icon strip (intel-gated for hostile settlements to prevent scouting leaks)
		var can_insp: bool = _campaign.garrison.can_inspect(_campaign, s)
		var can_est: bool = _campaign.garrison.can_estimate_exact(_campaign, s)
		var def_text: String = ("志愿兵 %d/%d" % [s.recruits_available, s.recruits_max]) if s.kind == "village" else _garrison_compact_label(s)
		_plaque_stats_hb.add_child(UITheme.make_stat_chip("troops", def_text, fcol.lightened(0.25), UITheme.TEXT_MAIN, 12, 13.0))
		if s.kind != "village":
			if can_est:
				var granary_days: float = _campaign.garrison.get_granary_days(_campaign, s)
				var g_txt: String = "粮仓告罄" if granary_days <= 0.1 else ("粮仓 %.0f天" % granary_days)
				var g_col: Color = UITheme.ACCENT_BAD if granary_days <= 0.1 else (UITheme.GOLD if granary_days < 4.0 else UITheme.ACCENT_GOOD)
				_plaque_stats_hb.add_child(UITheme.make_stat_chip("food", g_txt, g_col, g_col, 12, 13.0))
			else:
				_plaque_stats_hb.add_child(UITheme.make_stat_chip("food", "粮仓：未知", UITheme.TEXT_DIM, UITheme.TEXT_DIM, 12, 13.0))
			if can_insp:
				var dung_total: int = s.get_prisoner_total() + s.dungeon_lords.size()
				if dung_total > 0:
					_plaque_stats_hb.add_child(UITheme.make_stat_chip("crown" if not s.dungeon_lords.is_empty() else "troops", "地牢 %d俘" % dung_total, Color(0.88, 0.68, 0.42), UITheme.TEXT_MAIN, 12, 13.0))
			else:
				_plaque_stats_hb.add_child(UITheme.make_stat_chip("troops", "地牢：未知", UITheme.TEXT_DIM, UITheme.TEXT_DIM, 12, 13.0))
		var owner_name: String = _campaign.get_settlement_owner_name(s)
		if owner_name.is_empty():
			owner_name = fname
		elif s.owner_lord_id == p.id:
			owner_name += "（你）"
		_plaque_stats_hb.add_child(UITheme.make_stat_chip("crown", owner_name, UITheme.GOLD, UITheme.TEXT_MAIN, 12, 13.0))
		_plaque_stats_hb.add_child(UITheme.make_stat_chip("gold", "%d" % p.gold, UITheme.GOLD, UITheme.GOLD, 12, 13.0))
		_plaque_stats_hb.add_child(UITheme.make_stat_chip("party", "%d/%d" % [p.get_total_troops(), cap], UITheme.TEXT_MAIN, UITheme.TEXT_MAIN, 12, 13.0))
		var food_col: Color = UITheme.ACCENT_BAD if food_days < 3.0 else UITheme.ACCENT_GOOD
		_plaque_stats_hb.add_child(UITheme.make_stat_chip("food", "%.1f天" % food_days, food_col, food_col, 12, 13.0))

		# Footer buttons in Layer 1
		_btn_encyclopedia.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_btn_leave.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_btn_leave.text = "离开定居点 (Esc)"
		_reparent_control(_hint_banner, _drawer_hint_slot)
		_reparent_control(_lbl_feedback, _drawer_feedback_slot)
		_reparent_control(_btn_encyclopedia, _drawer_footer)
		_reparent_control(_btn_leave, _drawer_footer)

		# Populate Layer 1 Drawer Body
		if s.kind == "village":
			_build_village_drawer_body(mods)
		else:
			_build_fortified_drawer_body()
	else:
		# Layer 2: Full-Screen Workbench
		_btn_back_overview.text = "← 返回村庄" if s.kind == "village" else "← 返回城池菜单"
		_lbl_title.text = "%s · %s" % [s.name_zh, _workspace_title_zh(_town_tab)]

		_workbench_res_hb.add_child(UITheme.make_stat_chip("gold", "%d" % p.gold, UITheme.GOLD, UITheme.GOLD, 12, 13.0))
		_workbench_res_hb.add_child(UITheme.make_stat_chip("party", "%d/%d" % [p.get_total_troops(), cap], UITheme.TEXT_MAIN, UITheme.TEXT_MAIN, 12, 13.0))
		var w_col: Color = UITheme.ACCENT_BAD if used_w > max_w + 0.01 else UITheme.TEXT_DIM
		_workbench_res_hb.add_child(UITheme.make_stat_chip("weight", "%.0f/%.0f" % [used_w, max_w], w_col, w_col, 12, 13.0))
		var f_col: Color = UITheme.ACCENT_BAD if food_days < 3.0 else UITheme.ACCENT_GOOD
		_workbench_res_hb.add_child(UITheme.make_stat_chip("food", "%.1f天" % food_days, f_col, f_col, 12, 13.0))

		_btn_encyclopedia.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		_btn_leave.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		_btn_leave.text = "离开 (Esc)"
		_reparent_control(_hint_banner, _workbench_hint_slot)
		_reparent_control(_lbl_feedback, _workbench_feedback_slot)
		_reparent_control(_btn_encyclopedia, _workbench_actions_hb)
		_reparent_control(_btn_leave, _workbench_actions_hb)

		# Populate Workbench Content
		match _town_tab:
			"market":
				_build_town_market_tab(mods)
			"tavern":
				_build_town_tavern_tab(mods)
			"bounty":
				_build_town_bounty_tab(mods)
			"court":
				if s.kind == "castle":
					_build_castle_body()
				_build_affairs_section(_body_container)
			"garrison":
				_build_garrison_tab(mods)
			"construction":
				CampaignSettlementEconomyPanel.build_construction(_body_container, _campaign, s, _after_economy_action)
			"business":
				CampaignSettlementEconomyPanel.build_business(_body_container, _campaign, s, _after_economy_action)

		var wb_w: float = minf(1360.0, maxf(960.0, vp.x - 48.0))
		var wb_h: float = minf(780.0, maxf(580.0, vp.y - 44.0))
		_modal_panel.custom_minimum_size = Vector2(wb_w, wb_h)
		_modal_panel.reset_size()

	if _buy_scroll != null or _sell_scroll != null:
		call_deferred("_restore_market_scrolls", _saved_buy_scroll_v, _saved_sell_scroll_v)


func _garrison_compact_label(s: CampaignSettlement) -> String:
	if _campaign.garrison.can_inspect(_campaign, s):
		return "驻军 %d/%d" % [s.get_garrison_total(), _campaign.garrison.capacity(_campaign, s)]
	return _campaign.garrison.intel_text(_campaign, s)


func _workspace_title_zh(tab_id: String) -> String:
	match tab_id:
		"market": return "城镇市场"
		"tavern": return "酒馆旅店"
		"bounty": return "佣兵行会"
		"court": return "王廷厅堂" if _settlement.kind == "town" else "要塞大厅"
		"garrison": return "驻军管理"
		"construction": return "封地建设"
		"business": return "工坊与商队"
		_: return "总览"


func _populate_workbench_tabs() -> void:
	if _campaign != null and _settlement != null and _campaign.is_faction_hostile_to_player(_settlement.faction_id):
		return
	var tabs: Array[Array] = []
	var court_lbl: String = ("王廷 ★" if _has_court_highlight() else "王廷") if _settlement.kind == "town" else ("要塞 ★" if _has_court_highlight() else "要塞")
	if _settlement.kind == "town":
		tabs = [
			["market", "市场"],
			["tavern", "酒馆"],
			["bounty", "悬赏"],
			["court", court_lbl],
			["garrison", "驻军"],
		]
	else:
		tabs = [
			["court", court_lbl],
			["garrison", "驻军"],
		]
	if _can_manage_fief():
		tabs.append(["construction", "建设"])
	if _settlement.kind == "town" and not _campaign.is_tutorial_campaign:
		tabs.append(["business", "商队"])

	for tspec: Array in tabs:
		var tid: String = String(tspec[0])
		var tlabel: String = String(tspec[1])
		var btn: Button = UITheme.make_button(tlabel, Vector2(62.0, 30.0), 12)
		UITheme.apply_tab_style(btn, _town_tab == tid, UITheme.GOLD, 10.0, 4.0)
		btn.pressed.connect(_open_settlement_tab.bind(tid))
		_workbench_tabs_hb.add_child(btn)


func _restore_market_scrolls(buy_v: int, sell_v: int) -> void:
	if _buy_scroll != null and is_instance_valid(_buy_scroll):
		_buy_scroll.scroll_vertical = buy_v
	if _sell_scroll != null and is_instance_valid(_sell_scroll):
		_sell_scroll.scroll_vertical = sell_v


# =========================================================================
# LAYER 1: Fortified Settlement (Town / Castle) Left Drawer Menu
# =========================================================================

func _build_fortified_drawer_body() -> void:
	var s: CampaignSettlement = _settlement
	_build_siege_action(_drawer_body)

	if _campaign.is_faction_hostile_to_player(s.faction_id):
		var warn_card: PanelContainer = PanelContainer.new()
		warn_card.name = "HostileSettlementNotice"
		warn_card.add_theme_stylebox_override("panel", _make_section_card_style(Color(0.16, 0.10, 0.08, 0.92), UITheme.ACCENT_BAD, 12.0, 10.0, UITheme.ACCENT_BAD))
		_drawer_body.add_child(warn_card)
		var wvb: VBoxContainer = VBoxContainer.new()
		wvb.add_theme_constant_override("separation", 5)
		warn_card.add_child(wvb)
		wvb.add_child(UITheme.make_label("城门紧闭 · 敌对势力", 14, UITheme.ACCENT_BAD))
		var wbody: Label = UITheme.make_label(
			"此地与你敌对，城门紧闭，市场与王廷一律拒客。你只能扎营围城，或转身离去。",
			12, UITheme.TEXT_MAIN
		)
		wbody.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		wvb.add_child(wbody)
		return

	var garrison_sub: String = _garrison_compact_label(s)
	var dung_drawer_n: int = s.get_prisoner_total() + s.dungeon_lords.size()
	if dung_drawer_n > 0 and _campaign.garrison.can_inspect(_campaign, s):
		garrison_sub += " · 地牢 %d 俘" % dung_drawer_n
	var court_badge: String = "★" if _has_court_highlight() else ""

	if s.kind == "town":
		_drawer_body.add_child(_make_nav_button(
			"gold", "前往市场", "军粮 · 特产 · 坐骑", "", UITheme.GOLD,
			func() -> void: _open_settlement_tab("market")
		))

		var tavern_badge: String = ""
		var comp_n: int = s.tavern_companions.size()
		var pris_n: int = _campaign.player.get_total_prisoners()
		if comp_n > 0:
			tavern_badge = "%d 同伴" % comp_n
		elif pris_n > 0:
			tavern_badge = "%d 俘虏" % pris_n
		_drawer_body.add_child(_make_nav_button(
			"morale", "进入酒馆", "招募雇佣兵 · 英雄同伴 · 赎俘休整", tavern_badge, UITheme.ACCENT_GOOD,
			func() -> void: _open_settlement_tab("tavern")
		))

		var bounty_badge: String = ""
		var ab: Dictionary = _campaign.active_bounty
		if not ab.is_empty() and String(ab.get("issuer_settlement_id", "")) == s.id and int(ab.get("progress", 0)) >= int(ab.get("required", 1)):
			bounty_badge = "可领赏 ★"
		elif ab.is_empty() and not s.offered_bounty.is_empty():
			bounty_badge = "新悬赏"
		_drawer_body.add_child(_make_nav_button(
			"journal", "佣兵行会", "清剿悬赏任务 · 城邦纪略", bounty_badge, UITheme.GOLD,
			func() -> void: _open_settlement_tab("bounty")
		))

		_drawer_body.add_child(_make_nav_button(
			"crown", "前往王廷", "雇佣合同 · 效忠誓言 · 领主委托", court_badge, UITheme.GOLD,
			func() -> void: _open_settlement_tab("court")
		))

		_drawer_body.add_child(_make_nav_button(
			"troops", "管理驻军", garrison_sub, "", UITheme.TEXT_MAIN,
			func() -> void: _open_settlement_tab("garrison")
		))

		if _can_manage_fief():
			var q_badge: String = ("%d 施工中" % s.building_queue.size()) if not s.building_queue.is_empty() else ""
			_drawer_body.add_child(_make_nav_button(
				"kingdom", "封地建设", "繁荣度 · 城防与税收工程", q_badge, UITheme.GOLD,
				func() -> void: _open_settlement_tab("construction")
			))

		if not _campaign.is_tutorial_campaign:
			var biz_badge: String = "已置工坊" if not s.workshop_id.is_empty() else ""
			_drawer_body.add_child(_make_nav_button(
				"map", "工坊与商队", "购置城镇工坊 · 组建贸易商队", biz_badge, UITheme.ACCENT_GOOD,
				func() -> void: _open_settlement_tab("business")
			))
	else:
		# Castle overview card + action nav list
		var fdef: Dictionary = _campaign.registry.get_faction(s.faction_id)
		var gov_c: String = String(fdef.get("government_zh", ""))
		var rul_c: String = String(fdef.get("ruler_zh", ""))
		var info_card: PanelContainer = PanelContainer.new()
		info_card.add_theme_stylebox_override("panel", _make_section_card_style(UITheme.BG_PANEL, UITheme.BORDER_MUTED, 12.0, 9.0))
		_drawer_body.add_child(info_card)
		var ivb: VBoxContainer = VBoxContainer.new()
		ivb.add_theme_constant_override("separation", 4)
		info_card.add_child(ivb)
		if not gov_c.is_empty() or not rul_c.is_empty():
			ivb.add_child(UITheme.make_label("%s · %s" % [gov_c, rul_c], 12, UITheme.GOLD))
		var fdesc: Label = UITheme.make_label(String(fdef.get("description_zh", "")), 11, UITheme.TEXT_DIM)
		fdesc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		ivb.add_child(fdesc)

		_drawer_body.add_child(_make_nav_button(
			"crown", "要塞与王廷委托", "外交效忠 · 领主厅委托", court_badge, UITheme.GOLD,
			func() -> void: _open_settlement_tab("court")
		))
		_drawer_body.add_child(_make_nav_button(
			"troops", "管理驻军", garrison_sub, "", UITheme.TEXT_MAIN,
			func() -> void: _open_settlement_tab("garrison")
		))
		if _can_manage_fief():
			var q_badge_c: String = ("%d 施工中" % s.building_queue.size()) if not s.building_queue.is_empty() else ""
			_drawer_body.add_child(_make_nav_button(
				"kingdom", "封地建设", "城防工事 · 税收与繁荣工程", q_badge_c, UITheme.GOLD,
				func() -> void: _open_settlement_tab("construction")
			))


# =========================================================================
# LAYER 1: Village Left Drawer (Recruit Card + Construction + Affairs)
# =========================================================================

func _build_village_drawer_body(mods: Dictionary) -> void:
	var s: CampaignSettlement = _settlement
	var p: CampaignParty = _campaign.player
	if _campaign.is_faction_hostile_to_player(s.faction_id):
		var hcard: PanelContainer = PanelContainer.new()
		hcard.name = "HostileVillageNotice"
		hcard.add_theme_stylebox_override("panel", _make_section_card_style(Color(0.16, 0.10, 0.08, 0.92), UITheme.ACCENT_BAD, 12.0, 10.0, UITheme.ACCENT_BAD))
		_drawer_body.add_child(hcard)
		var hvb: VBoxContainer = VBoxContainer.new()
		hvb.add_theme_constant_override("separation", 5)
		hcard.add_child(hvb)
		hvb.add_child(UITheme.make_label("敌对村庄 · 拒绝募兵", 14, UITheme.ACCENT_BAD))
		var hbody: Label = UITheme.make_label(
			"此村归属敌对王国，村民紧闭门户，不会为你提供兵源或委托。",
			12, UITheme.TEXT_MAIN
		)
		hbody.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		hvb.add_child(hbody)
		_build_affairs_section(_drawer_body)
		return
	var udef: Dictionary = _campaign.registry.get_unit(s.recruits_unit_id)
	var eff_cost: int = _campaign.get_effective_village_recruit_cost(s)
	var cap: int = p.get_party_limit(_campaign.rules, mods)

	var card: PanelContainer = PanelContainer.new()
	card.add_theme_stylebox_override("panel", _make_section_card_style(UITheme.BG_PANEL, UITheme.GOLD.darkened(0.18), 12.0, 12.0, UITheme.GOLD))
	_drawer_body.add_child(card)
	anchor_registered.emit("settlement.recruit_card", card)

	var card_vb: VBoxContainer = VBoxContainer.new()
	card_vb.add_theme_constant_override("separation", 10)
	card.add_child(card_vb)

	var top_hb: HBoxContainer = HBoxContainer.new()
	top_hb.add_theme_constant_override("separation", 12)
	card_vb.add_child(top_hb)

	var portrait_box: PanelContainer = PanelContainer.new()
	portrait_box.add_theme_stylebox_override("panel", UITheme.make_panel_style(Color(0.08, 0.068, 0.056, 0.95), UITheme.BORDER_MUTED, 2, 2, 4.0, 4.0))
	top_hb.add_child(portrait_box)
	var thumb: TextureRect = TextureRect.new()
	thumb.custom_minimum_size = Vector2(72.0, 78.0)
	thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	if _unit_textures.has(s.recruits_unit_id):
		thumb.texture = _unit_textures[s.recruits_unit_id] as Texture2D
	portrait_box.add_child(thumb)

	var info_vb: VBoxContainer = VBoxContainer.new()
	info_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info_vb.add_theme_constant_override("separation", 4)
	top_hb.add_child(info_vb)

	info_vb.add_child(UITheme.make_label(
		"T%d %s" % [int(udef.get("tier", 1)), String(udef.get("name_zh", s.recruits_unit_id))],
		17, UITheme.GOLD
	))
	var v_micro: String = _campaign.hints.get_micro_hint("village_recruit", {})
	if not v_micro.is_empty():
		var v_micro_lbl: Label = UITheme.make_label(v_micro, 10, UITheme.TEXT_DIM)
		v_micro_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		info_vb.add_child(v_micro_lbl)
	info_vb.add_child(UITheme.make_label(
		"可招志愿兵：%d / %d 人  ·  招募 %d 金/人" % [s.recruits_available, s.recruits_max, eff_cost],
		12, UITheme.TEXT_MAIN
	))
	info_vb.add_child(UITheme.make_label(
		"周薪 %d金  ·  HP %.0f · 甲 %.0f · 攻 %.0f" % [
			CampaignParty.get_unit_weekly_wage(udef, _campaign.rules),
			float(udef.get("hp", 72.0)), float(udef.get("armor", 6.0)), float(udef.get("attack_damage", 13.0)),
		],
		11, UITheme.TEXT_DIM
	))

	var btn_hb: HBoxContainer = HBoxContainer.new()
	btn_hb.add_theme_constant_override("separation", 8)
	card_vb.add_child(btn_hb)

	var btn_r1: Button = UITheme.make_button("招募 1 人（%d 第纳尔）" % eff_cost, Vector2(0.0, 36.0), 13)
	btn_r1.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var recruit_blocked: bool = _campaign.is_settlement_raided(s) or _campaign.is_faction_hostile_to_player(s.faction_id)
	btn_r1.disabled = (recruit_blocked or s.recruits_available <= 0 or p.gold < eff_cost or p.get_total_troops() >= cap)
	if recruit_blocked:
		btn_r1.tooltip_text = "村庄遭劫或敌对，无人应募"
	btn_r1.pressed.connect(func() -> void:
		var res: Dictionary = _campaign.recruit_from_village(s.id, 1)
		_set_feedback(("招募了 %d 名 %s。" % [int(res["recruited"]), String(res["unit_name_zh"])]) if bool(res.get("ok", false)) else String(res.get("reason", "")))
		state_changed.emit()
		_refresh()
	)
	btn_r1.set_meta("anchor_id", "settlement.recruit_one")
	btn_hb.add_child(btn_r1)

	var max_possible: int = mini(s.recruits_available, mini(maxi(0, cap - p.get_total_troops()), p.gold / maxi(1, eff_cost)))
	var btn_all: Button = UITheme.make_button("全部招募（%d 人 · %d 金）" % [max_possible, max_possible * eff_cost], Vector2(0.0, 36.0), 13)
	btn_all.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_all.disabled = (max_possible <= 0 or recruit_blocked)
	if not btn_all.disabled:
		UITheme.apply_button_plaque(btn_all, Color(0.50, 0.34, 0.15, 1.0))
		btn_all.add_theme_color_override("font_color", UITheme.GOLD)
	btn_all.pressed.connect(func() -> void:
		var res: Dictionary = _campaign.recruit_from_village(s.id, s.recruits_available)
		_set_feedback(("招募了 %d 名 %s。" % [int(res["recruited"]), String(res["unit_name_zh"])]) if bool(res.get("ok", false)) else String(res.get("reason", "")))
		state_changed.emit()
		_refresh()
	)
	btn_all.set_meta("anchor_id", "settlement.recruit_all")
	btn_hb.add_child(btn_all)

	var tip: Label = UITheme.make_label(
		"每日村庄补充志愿兵；作战或操练获得经验后，按 P 在「部队管理」沿王国兵种树进阶。",
		11, UITheme.TEXT_DIM
	)
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	card_vb.add_child(tip)

	if _can_manage_fief():
		var q_badge: String = ("%d 施工中" % s.building_queue.size()) if not s.building_queue.is_empty() else ""
		_drawer_body.add_child(_make_nav_button(
			"kingdom", "封地建设", "村庄水利 · 粮仓与繁荣工程", q_badge, UITheme.GOLD,
			func() -> void: _open_settlement_tab("construction")
		))

	_build_affairs_section(_drawer_body)


func _can_manage_fief() -> bool:
	return not _campaign.is_tutorial_campaign and _settlement.owner_lord_id == _campaign.player.id


func _open_settlement_tab(id: String) -> void:
	if id != "overview" and _campaign != null and _settlement != null and _campaign.is_faction_hostile_to_player(_settlement.faction_id):
		_town_tab = "overview"
		_set_feedback("敌对定居点城门紧闭，禁止城内事务。")
		_refresh()
		return
	_town_tab = id
	_set_feedback("")
	if _campaign != null and _settlement != null:
		if id == "tavern":
			_campaign.hints.notify_ui("tavern", {"town": _settlement.name_zh}, _campaign)
		elif id == "market":
			_campaign.hints.notify_ui("market", {"town": _settlement.name_zh}, _campaign)
	_refresh()


func _after_economy_action(result: Dictionary, success: String) -> void:
	_set_feedback(success if bool(result["ok"]) else String(result["reason_zh"]))
	state_changed.emit()
	_refresh()


# =========================================================================
# Siege Action Banner (Shown prominently at top of Left Drawer)
# =========================================================================

func _build_siege_action(parent: VBoxContainer) -> void:
	var s: CampaignSettlement = _settlement
	var siege: Dictionary = _campaign.sieges.get_for_settlement(s.id)
	var hostile: bool = _campaign.is_faction_hostile_to_player(s.faction_id)
	var present: bool = not siege.is_empty()
	if not present and not hostile:
		return
	var is_here: bool = present and (siege["attacker_party_ids"] as Array).has(_campaign.player.id)
	var siege_id: String = String(siege.get("id", ""))
	var allied: bool = present and siege["attacker_faction"] == _campaign.diplomacy.player_liege
	var viewing_defense: bool = present and not hostile and not allied
	var check: Dictionary = {}
	if not viewing_defense and not is_here:
		check = _campaign.sieges.join_check(_campaign, siege_id) if allied else _campaign.sieges.start_check(_campaign, s.id)
	var enabled: bool = viewing_defense or is_here or bool(check.get("ok", false))

	var card: PanelContainer = PanelContainer.new()
	card.add_theme_stylebox_override("panel", _make_section_card_style(Color(0.21, 0.12, 0.085, 0.94), UITheme.ACCENT_BAD.lerp(UITheme.GOLD, 0.45), 12.0, 10.0, UITheme.ACCENT_BAD))
	parent.add_child(card)

	var vb: VBoxContainer = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	card.add_child(vb)

	var title: String = "敌方据点 · " + _campaign.garrison.intel_text(_campaign, s)
	if present:
		var attacker: String = String(siege["attacker_faction"])
		var attacker_name: String = String(_campaign.registry.get_faction(attacker).get("name_zh", attacker))
		title = "%s正向此处进军" % attacker_name if siege["state"] == "march" else "%s正在围攻此地" % attacker_name
	var title_hb: HBoxContainer = HBoxContainer.new()
	title_hb.add_theme_constant_override("separation", 6)
	vb.add_child(title_hb)
	title_hb.add_child(UIIcon.create("camp", 15.0, UITheme.GOLD))
	var t_lbl: Label = UITheme.make_label(title, 14, UITheme.GOLD)
	t_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	t_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_hb.add_child(t_lbl)

	var description: String = String(check.get("reason_zh", ""))
	if viewing_defense:
		description = "据点守军正在备战。"
	elif is_here:
		description = "你的部队已在围城营地。"
	elif enabled:
		description = "加入友军营地。准备就绪后，可参加总攻。" if allied else "扎营准备云梯，期间会消耗军粮。"
	var summary: Label = UITheme.make_label(description, 12, UITheme.TEXT_MAIN)
	summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(summary)

	var action: String = "查看围城战况" if viewing_defense else ("返回围城营地" if is_here else ("加入围城" if allied else "扎营围城"))
	var btn: Button = UITheme.make_button(action, Vector2(0.0, 38.0), 14)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.disabled = not enabled
	btn.tooltip_text = description
	if not btn.disabled:
		UITheme.apply_button_plaque(btn, Color(0.56, 0.36, 0.14))
		btn.add_theme_color_override("font_color", UITheme.GOLD)
	btn.pressed.connect(func() -> void:
		if viewing_defense:
			var progress: int = roundi(100.0 * _campaign.sieges.progress_ratio(siege))
			summary.text = "攻城准备 %d%% · %s" % [progress, _campaign.garrison.intel_text(_campaign, s)]
			return
		if not is_here:
			var result: Dictionary = _campaign.sieges.join(_campaign, siege_id) if allied else _campaign.sieges.start(_campaign, s.id)
			if not bool(result.get("ok", false)):
				_set_feedback(String(result.get("reason_zh", "")))
				return
		close_modal()
	)
	vb.add_child(btn)


# =========================================================================
# LAYER 2 WORKBENCH TABS: Garrison / Market / Tavern / Bounty / Castle / Affairs
# =========================================================================

func _build_garrison_tab(mods: Dictionary) -> void:
	var s: CampaignSettlement = _settlement
	var check: Dictionary = _campaign.garrison.transfer_check(_campaign, s)
	var blocked: String = String(check.get("reason_zh", "")) if not bool(check["ok"]) else ""
	var garrison_limit: int = _campaign.garrison.capacity(_campaign, s)
	var dungeon_cap: int = _campaign.garrison.prisoner_capacity(_campaign, s)
	var dung_lords_n: int = s.dungeon_lords.size()

	var can_insp: bool = _campaign.garrison.can_inspect(_campaign, s)
	var can_est: bool = _campaign.garrison.can_estimate_exact(_campaign, s)

	# Sub-tab switcher: Garrison Troops | Settlement Dungeon + Granary badge (strictly intel-gated)
	var sub_hb: HBoxContainer = HBoxContainer.new()
	sub_hb.add_theme_constant_override("separation", 8)
	_body_container.add_child(sub_hb)

	var troops_lbl: String = ("驻军编队 (%d/%d)" % [s.get_garrison_total(), garrison_limit]) if can_insp else "驻军编队"
	var dung_lbl: String = ("地牢俘虏 (%d/%d%s)" % [
		s.get_prisoner_total(),
		dungeon_cap,
		(" · %d领主" % dung_lords_n) if dung_lords_n > 0 else "",
	]) if can_insp else "地牢俘虏"
	for tab_spec: Array in [["troops", troops_lbl], ["dungeon", dung_lbl]]:
		var tid: String = String(tab_spec[0])
		var btn_sub: Button = UITheme.make_button(String(tab_spec[1]), Vector2(180.0, 30.0), 12)
		UITheme.apply_tab_style(btn_sub, _garrison_subtab == tid, UITheme.GOLD, 12.0, 4.0)
		btn_sub.pressed.connect(func() -> void:
			if _garrison_subtab != tid:
				_garrison_subtab = tid
				_set_feedback("")
				_refresh()
		)
		sub_hb.add_child(btn_sub)

	var g_txt: String = "据点粮仓：未知（需更高斥候等级侦察）"
	var g_col: Color = UITheme.TEXT_DIM
	if can_est:
		var granary_days: float = _campaign.garrison.get_granary_days(_campaign, s)
		g_txt = "⚠ 粮仓告罄（围城将陷入饥荒）" if granary_days <= 0.1 else ("据点粮仓：约 %.0f 天存粮" % granary_days)
		g_col = UITheme.ACCENT_BAD if granary_days <= 0.1 else (UITheme.GOLD if granary_days < 4.0 else UITheme.TEXT_DIM)
	var lbl_granary: Label = UITheme.make_label(g_txt, 12, g_col)
	lbl_granary.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl_granary.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	sub_hb.add_child(lbl_granary)

	if _garrison_subtab == "dungeon":
		_build_dungeon_subtab(mods, blocked, dungeon_cap)
		return

	var help: String = "存取以兵种为单位。伤员优先转移；「全部」按剩余位置尽量转移。"
	_body_container.add_child(UITheme.make_label(help if blocked.is_empty() else blocked, 12, UITheme.TEXT_DIM))

	var cols: HBoxContainer = HBoxContainer.new()
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cols.add_theme_constant_override("separation", 12)
	_body_container.add_child(cols)
	var party_limit: int = _campaign.player.get_party_limit(_campaign.rules, mods)
	_build_garrison_column(cols, true, blocked, party_limit, garrison_limit)
	_build_garrison_column(cols, false, blocked, party_limit, garrison_limit)


func _build_dungeon_subtab(mods: Dictionary, blocked: String, dungeon_cap: int) -> void:
	var s: CampaignSettlement = _settlement
	var p: CampaignParty = _campaign.player
	var p_pris_limit: int = p.get_prisoner_limit(_campaign.rules, mods)
	var help: String = "可将随军俘虏与被俘领主关入直辖据点地牢；和平条约生效或据点陷落时俘虏将被释放。"
	_body_container.add_child(UITheme.make_label(help if blocked.is_empty() else blocked, 12, UITheme.TEXT_DIM))

	var cols: HBoxContainer = HBoxContainer.new()
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cols.add_theme_constant_override("separation", 12)
	_body_container.add_child(cols)

	var dung_room: int = maxi(0, dungeon_cap - s.get_prisoner_total())
	var party_room: int = maxi(0, p_pris_limit - p.get_total_prisoners())

	# Left Column: Player Escorted Prisoners + Captive Lords
	var left_card: PanelContainer = PanelContainer.new()
	left_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_card.add_theme_stylebox_override("panel", _make_section_card_style(UITheme.BG_PANEL, UITheme.BORDER_MUTED, 12.0, 10.0))
	cols.add_child(left_card)
	var left_vb: VBoxContainer = VBoxContainer.new()
	left_vb.add_theme_constant_override("separation", 7)
	left_card.add_child(left_vb)
	var l_head: HBoxContainer = HBoxContainer.new()
	l_head.add_theme_constant_override("separation", 7)
	left_vb.add_child(l_head)
	l_head.add_child(UIIcon.create("party", 15.0, UITheme.GOLD))
	var l_title_s: String = "我方押解俘虏  %d / %d" % [p.get_total_prisoners(), p_pris_limit]
	if not _campaign.diplomacy.captive_lords.is_empty():
		l_title_s += " · 押解领主 %d 人" % _campaign.diplomacy.captive_lords.size()
	l_head.add_child(UITheme.make_label(l_title_s, 15, UITheme.GOLD))
	var l_sep: ColorRect = ColorRect.new()
	l_sep.custom_minimum_size = Vector2(0.0, 1.0)
	l_sep.color = Color(0.55, 0.45, 0.30, 0.32)
	left_vb.add_child(l_sep)

	var l_scroll: ScrollContainer = ScrollContainer.new()
	l_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	l_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left_vb.add_child(l_scroll)
	_garrison_scrolls.append(l_scroll)
	var l_rows: VBoxContainer = VBoxContainer.new()
	l_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l_rows.add_theme_constant_override("separation", 4)
	l_scroll.add_child(l_rows)

	var has_party_captives: bool = false
	if not _campaign.diplomacy.captive_lords.is_empty():
		has_party_captives = true
		l_rows.add_child(UITheme.make_label("押解中的敌国领主", 12, UITheme.GOLD))
		for li: int in range(_campaign.diplomacy.captive_lords.size()):
			var cl: Dictionary = _campaign.diplomacy.captive_lords[li]
			_add_dungeon_lord_row(l_rows, cl, true, li, "", blocked)
	if not p.prisoners.is_empty():
		has_party_captives = true
		if not _campaign.diplomacy.captive_lords.is_empty():
			l_rows.add_child(UITheme.make_label("押解中的士兵俘虏", 12, UITheme.TEXT_DIM))
		for pr: Dictionary in p.prisoners:
			_add_dungeon_prisoner_row(l_rows, pr, true, dung_room, blocked)
	if not has_party_captives:
		l_rows.add_child(UITheme.make_label("随军暂无俘虏。", 13, UITheme.TEXT_DIM))

	# Right Column: Settlement Dungeon
	var inspected: bool = _campaign.garrison.can_inspect(_campaign, s)
	var right_card: PanelContainer = PanelContainer.new()
	right_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_card.add_theme_stylebox_override("panel", _make_section_card_style(UITheme.BG_PANEL, UITheme.BORDER_MUTED, 12.0, 10.0))
	cols.add_child(right_card)
	var right_vb: VBoxContainer = VBoxContainer.new()
	right_vb.add_theme_constant_override("separation", 7)
	right_card.add_child(right_vb)
	var r_head: HBoxContainer = HBoxContainer.new()
	r_head.add_theme_constant_override("separation", 7)
	right_vb.add_child(r_head)
	r_head.add_child(UIIcon.create("crown", 15.0, UITheme.GOLD))
	var r_title_s: String = "据点地牢  %d / %d" % [s.get_prisoner_total(), dungeon_cap]
	if not inspected:
		r_title_s = "敌方地牢"
	elif not s.dungeon_lords.is_empty():
		r_title_s += " · 关押领主 %d 人" % s.dungeon_lords.size()
	r_head.add_child(UITheme.make_label(r_title_s, 15, UITheme.GOLD))
	var r_sep: ColorRect = ColorRect.new()
	r_sep.custom_minimum_size = Vector2(0.0, 1.0)
	r_sep.color = Color(0.55, 0.45, 0.30, 0.32)
	right_vb.add_child(r_sep)

	var r_scroll: ScrollContainer = ScrollContainer.new()
	r_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	r_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_vb.add_child(r_scroll)
	_garrison_scrolls.append(r_scroll)
	var r_rows: VBoxContainer = VBoxContainer.new()
	r_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r_rows.add_theme_constant_override("separation", 4)
	r_scroll.add_child(r_rows)

	if not inspected:
		r_rows.add_child(UITheme.make_label("无法查看敌方地牢。", 13, UITheme.TEXT_DIM))
		return

	var has_dung_captives: bool = false
	if not s.dungeon_lords.is_empty():
		has_dung_captives = true
		r_rows.add_child(UITheme.make_label("关押中的领主", 12, UITheme.GOLD))
		for dl: Dictionary in s.dungeon_lords:
			_add_dungeon_lord_row(r_rows, dl, false, -1, String(dl.get("lord_id", "")), blocked)
	if not s.garrison_prisoners.is_empty():
		has_dung_captives = true
		if not s.dungeon_lords.is_empty():
			r_rows.add_child(UITheme.make_label("关押中的士兵俘虏", 12, UITheme.TEXT_DIM))
		for dpr: Dictionary in s.garrison_prisoners:
			_add_dungeon_prisoner_row(r_rows, dpr, false, party_room, blocked)
	if not has_dung_captives:
		r_rows.add_child(UITheme.make_label("地牢目前空置。", 13, UITheme.TEXT_DIM))


func _add_dungeon_lord_row(rows: VBoxContainer, entry: Dictionary, deposit: bool, captive_idx: int, lord_id: String, blocked: String) -> void:
	var lname: String = String(entry.get("name_zh", "领主"))
	var lfid: String = String(entry.get("faction_id", ""))
	var fname: String = String(_campaign.registry.get_faction(lfid).get("name_zh", lfid))
	var lv: int = int(entry.get("level", 1))
	var day: int = int(entry.get("day", 1))

	var card: PanelContainer = PanelContainer.new()
	card.add_theme_stylebox_override("panel", _make_row_card_style(Color(0.20, 0.16, 0.11, 0.94), 9.0, 5.0, UITheme.GOLD))
	rows.add_child(card)
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	card.add_child(row)
	row.add_child(UIIcon.create("crown", 18.0, UITheme.GOLD))
	var info: VBoxContainer = VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_theme_constant_override("separation", 1)
	row.add_child(info)
	info.add_child(UITheme.make_label("%s（Lv.%d）" % [lname, lv], 13, UITheme.GOLD))
	info.add_child(UITheme.make_label("%s · 第 %d 天被俘" % [fname, day], 11, UITheme.TEXT_DIM))

	var btn_txt: String = "关入地牢" if deposit else "带出地牢"
	var btn: Button = UITheme.make_button(btn_txt, Vector2(88.0, 28.0), 12)
	btn.disabled = not blocked.is_empty()
	btn.tooltip_text = blocked if not blocked.is_empty() else ("将 %s %s" % [lname, btn_txt])
	if deposit:
		btn.pressed.connect(_transfer_dungeon_lord.bind(true, captive_idx, "", lname))
	else:
		btn.pressed.connect(_transfer_dungeon_lord.bind(false, -1, lord_id, lname))
	row.add_child(btn)


func _add_dungeon_prisoner_row(rows: VBoxContainer, stack: Dictionary, deposit: bool, room: int, blocked: String) -> void:
	var unit_id: String = String(stack.get("unit_id", ""))
	var count: int = int(stack.get("count", 0))
	if unit_id.is_empty() or count <= 0:
		return
	var unit: Dictionary = _campaign.registry.get_unit(unit_id)
	var unit_name: String = String(unit.get("name_zh", unit_id))

	var card: PanelContainer = PanelContainer.new()
	card.add_theme_stylebox_override("panel", _make_row_card_style())
	rows.add_child(card)
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	card.add_child(row)
	var portrait: TextureRect = TextureRect.new()
	portrait.custom_minimum_size = Vector2(32.0, 34.0)
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	portrait.texture = _unit_textures.get(unit_id) as Texture2D
	row.add_child(portrait)
	var info: VBoxContainer = VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_theme_constant_override("separation", 1)
	row.add_child(info)
	info.add_child(UITheme.make_label("T%d %s" % [int(unit.get("tier", 1)), unit_name], 13))
	info.add_child(UITheme.make_label("%d 名俘虏" % count, 11, UITheme.TEXT_DIM))

	var action: String = "关押" if deposit else "取出"
	var available: int = mini(count, room)
	var amounts: Array[int] = [1, 10, available]
	var captions: Array[String] = ["%s 1" % action, "10", "最多 %d" % available if available > 0 and available < count else "全部"]
	for i: int in range(amounts.size()):
		var quantity: int = amounts[i]
		var btn: Button = UITheme.make_button(captions[i], Vector2(58.0, 28.0), 12)
		btn.disabled = not blocked.is_empty() or quantity <= 0 or quantity > available
		btn.tooltip_text = blocked if not blocked.is_empty() else ("%s %d 名俘虏" % [action, quantity] if not btn.disabled else "俘虏数量或剩余位置不足。")
		btn.pressed.connect(_transfer_dungeon_prisoner.bind(deposit, unit_id, unit_name, quantity))
		row.add_child(btn)


func _transfer_dungeon_prisoner(deposit: bool, unit_id: String, unit_name: String, count: int) -> void:
	var res: Dictionary = (
		_campaign.garrison.deposit_prisoner(_campaign, _settlement.id, unit_id, count)
		if deposit
		else _campaign.garrison.withdraw_prisoner(_campaign, _settlement.id, unit_id, count)
	)
	if not bool(res.get("ok", false)):
		_set_feedback(String(res.get("reason_zh", "")))
		return
	var positions: Array[int] = []
	for scroll: ScrollContainer in _garrison_scrolls:
		positions.append(scroll.scroll_vertical)
	_set_feedback("已%s %d 名%s俘虏。" % ["关押" if deposit else "取出", int(res.get("count", count)), unit_name])
	state_changed.emit()
	_refresh()
	for i: int in range(positions.size()):
		if i < _garrison_scrolls.size():
			_garrison_scrolls[i].set_deferred("scroll_vertical", positions[i])


func _transfer_dungeon_lord(deposit: bool, captive_idx: int, lord_id: String, lord_name: String) -> void:
	var res: Dictionary = (
		_campaign.garrison.deposit_captive_lord(_campaign, _settlement.id, captive_idx)
		if deposit
		else _campaign.garrison.withdraw_captive_lord(_campaign, _settlement.id, lord_id)
	)
	if not bool(res.get("ok", false)):
		_set_feedback(String(res.get("reason_zh", "")))
		return
	var positions: Array[int] = []
	for scroll: ScrollContainer in _garrison_scrolls:
		positions.append(scroll.scroll_vertical)
	_set_feedback("已将 %s %s。" % [lord_name, "关入地牢" if deposit else "带出地牢"])
	state_changed.emit()
	_refresh()
	for i: int in range(positions.size()):
		if i < _garrison_scrolls.size():
			_garrison_scrolls[i].set_deferred("scroll_vertical", positions[i])


func _build_garrison_column(cols: HBoxContainer, deposit: bool, blocked: String, party_limit: int, garrison_limit: int) -> void:
	var party: CampaignParty = _campaign.player
	var s: CampaignSettlement = _settlement
	var party_total: int = party.get_total_troops()
	var garrison_total: int = s.get_garrison_total()
	var inspected: bool = deposit or _campaign.garrison.can_inspect(_campaign, s)
	var room: int = maxi(0, garrison_limit - garrison_total if deposit else party_limit - party_total)
	var title: String = "你的战团  %d / %d" % [party_total, party_limit] if deposit else "据点驻军  %d / %d" % [garrison_total, garrison_limit]
	if not inspected:
		title = _campaign.garrison.intel_text(_campaign, s)

	var card: PanelContainer = PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.add_theme_stylebox_override("panel", _make_section_card_style(UITheme.BG_PANEL, UITheme.BORDER_MUTED, 12.0, 10.0))
	cols.add_child(card)
	var body: VBoxContainer = VBoxContainer.new()
	body.add_theme_constant_override("separation", 7)
	card.add_child(body)
	var head_hb: HBoxContainer = HBoxContainer.new()
	head_hb.add_theme_constant_override("separation", 7)
	body.add_child(head_hb)
	head_hb.add_child(UIIcon.create("party" if deposit else "troops", 15.0, UITheme.GOLD))
	head_hb.add_child(UITheme.make_label(title, 15, UITheme.GOLD))
	var sep: ColorRect = ColorRect.new()
	sep.custom_minimum_size = Vector2(0.0, 1.0)
	sep.color = Color(0.55, 0.45, 0.30, 0.32)
	body.add_child(sep)

	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(scroll)
	_garrison_scrolls.append(scroll)
	var rows: VBoxContainer = VBoxContainer.new()
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows.add_theme_constant_override("separation", 4)
	scroll.add_child(rows)
	if not inspected:
		rows.add_child(UITheme.make_label("无法查看敌方驻军名册。", 13, UITheme.TEXT_DIM))
		return
	var stacks: Array[Dictionary] = party.troops if deposit else s.garrison_troops
	if stacks.is_empty():
		rows.add_child(UITheme.make_label("没有士兵。", 13, UITheme.TEXT_DIM))
	for stack: Dictionary in stacks:
		_add_garrison_row(rows, stack, deposit, room, blocked)


func _add_garrison_row(rows: VBoxContainer, stack: Dictionary, deposit: bool, room: int, blocked: String) -> void:
	var unit_id: String = String(stack["unit_id"])
	var unit: Dictionary = _campaign.registry.get_unit(unit_id)
	var count: int = int(stack["count"])
	var wounded: int = int(stack["wounded"])
	var unit_name: String = String(unit.get("name_zh", unit_id))
	var card: PanelContainer = PanelContainer.new()
	card.add_theme_stylebox_override("panel", _make_row_card_style())
	rows.add_child(card)
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	card.add_child(row)
	var portrait: TextureRect = TextureRect.new()
	portrait.custom_minimum_size = Vector2(32.0, 34.0)
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	portrait.texture = _unit_textures.get(unit_id) as Texture2D
	row.add_child(portrait)
	var info: VBoxContainer = VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_theme_constant_override("separation", 1)
	row.add_child(info)
	info.add_child(UITheme.make_label("T%d %s" % [int(unit.get("tier", 1)), unit_name], 13))
	info.add_child(UITheme.make_label("%d 人%s" % [count, " · 伤 %d" % wounded if wounded > 0 else ""], 11, UITheme.TEXT_DIM))

	var action: String = "存入" if deposit else "取出"
	var available: int = mini(count, room)
	var amounts: Array[int] = [1, 10, available]
	var captions: Array[String] = ["%s 1" % action, "10", "最多 %d" % available if available > 0 and available < count else "全部"]
	for i: int in range(amounts.size()):
		var quantity: int = amounts[i]
		var btn: Button = UITheme.make_button(captions[i], Vector2(58.0, 28.0), 12)
		btn.disabled = not blocked.is_empty() or quantity <= 0 or quantity > available
		btn.tooltip_text = blocked if not blocked.is_empty() else ("%s %d 人" % [action, quantity] if not btn.disabled else "兵员或剩余位置不足。")
		btn.pressed.connect(_transfer_garrison.bind(deposit, unit_id, unit_name, quantity))
		row.add_child(btn)


func _transfer_garrison(deposit: bool, unit_id: String, unit_name: String, count: int) -> void:
	var res: Dictionary = _campaign.garrison.deposit(_campaign, _settlement.id, unit_id, count) if deposit else _campaign.garrison.withdraw(_campaign, _settlement.id, unit_id, count)
	if not bool(res["ok"]):
		_set_feedback(String(res["reason_zh"]))
		return
	var positions: Array[int] = []
	for scroll: ScrollContainer in _garrison_scrolls:
		positions.append(scroll.scroll_vertical)
	_set_feedback("已%s %d 名%s。" % ["存入" if deposit else "取出", int(res["count"]), unit_name])
	state_changed.emit()
	_refresh()
	for i: int in range(positions.size()):
		if i < _garrison_scrolls.size():
			_garrison_scrolls[i].set_deferred("scroll_vertical", positions[i])


func _build_town_market_tab(mods: Dictionary) -> void:
	var s: CampaignSettlement = _settlement
	var p: CampaignParty = _campaign.player
	var cat: ItemCatalog = _campaign.item_catalog

	var filter_hb: HBoxContainer = HBoxContainer.new()
	filter_hb.add_theme_constant_override("separation", 6)
	_body_container.add_child(filter_hb)

	var cats: Array[Array] = [
		["all", "全品类"],
		["food", "军粮"],
		["trade", "贸易特产"],
		["mount", "坐骑驮畜"],
	]
	for cspec: Array in cats:
		var cid: String = String(cspec[0])
		var active: bool = (_market_cat == cid)
		var btn_c: Button = UITheme.make_button(String(cspec[1]), Vector2(96.0, 28.0), 12)
		UITheme.apply_tab_style(btn_c, active, UITheme.GOLD, 10.0, 3.0)
		btn_c.pressed.connect(func() -> void:
			_market_cat = cid
			_saved_buy_scroll_v = 0
			_saved_sell_scroll_v = 0
			if _buy_scroll != null and is_instance_valid(_buy_scroll):
				_buy_scroll.scroll_vertical = 0
			if _sell_scroll != null and is_instance_valid(_sell_scroll):
				_sell_scroll.scroll_vertical = 0
			_refresh()
		)
		filter_hb.add_child(btn_c)

	var trd_lv: int = int((mods.get("skills", {}) as Dictionary).get("trade", 0))
	var hint_lv: int = int(mods.get("price_hint_level", 0))
	var hint_s: String = "绿/红精确差价已开启" if hint_lv >= 2 else ("绿/红高低价提示已开启" if hint_lv >= 1 else "交易≥15级解锁绿/红价差提示")
	var lbl_hint: Label = UITheme.make_label("点击 ×1 · Shift ×5 · Ctrl 全部   |   交易 %d级（%s）" % [trd_lv, hint_s], 12, UITheme.TEXT_DIM)
	lbl_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	filter_hb.add_child(lbl_hint)

	var cols: HBoxContainer = HBoxContainer.new()
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cols.add_theme_constant_override("separation", 12)
	_body_container.add_child(cols)

	# Left Pane: Buy from Town
	var buy_panel: PanelContainer = PanelContainer.new()
	buy_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	buy_panel.add_theme_stylebox_override("panel", _make_section_card_style(UITheme.BG_PANEL, UITheme.BORDER_MUTED, 10.0, 8.0))
	cols.add_child(buy_panel)

	var buy_vb: VBoxContainer = VBoxContainer.new()
	buy_vb.add_theme_constant_override("separation", 6)
	buy_panel.add_child(buy_vb)
	buy_vb.add_child(UITheme.make_label("城镇货栈 · 买入（买得越多当地单价越涨）", 14, UITheme.GOLD))

	var buy_scroll: ScrollContainer = ScrollContainer.new()
	buy_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	buy_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	buy_vb.add_child(buy_scroll)
	_buy_scroll = buy_scroll
	var buy_list: VBoxContainer = VBoxContainer.new()
	buy_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	buy_list.add_theme_constant_override("separation", 3)
	buy_scroll.add_child(buy_list)

	for spec: Dictionary in cat.get_items_by_category(_market_cat):
		var iid: String = String(spec.get("id", ""))
		var stock: int = s.get_market_stock(iid)
		var buy_p: int = s.get_item_buy_price(spec, cat, mods)
		var hint: Dictionary = s.get_price_hint(spec, cat, true, mods)
		_add_market_buy_row(buy_list, s, spec, stock, buy_p, hint)

	# Right Pane: Sell from Player Inventory
	var sell_panel: PanelContainer = PanelContainer.new()
	sell_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sell_panel.add_theme_stylebox_override("panel", _make_section_card_style(UITheme.BG_PANEL, UITheme.BORDER_MUTED, 10.0, 8.0))
	cols.add_child(sell_panel)

	var sell_vb: VBoxContainer = VBoxContainer.new()
	sell_vb.add_theme_constant_override("separation", 6)
	sell_panel.add_child(sell_vb)

	var sell_hdr: HBoxContainer = HBoxContainer.new()
	sell_hdr.add_theme_constant_override("separation", 8)
	sell_vb.add_child(sell_hdr)
	var sell_title: Label = UITheme.make_label("战团行囊 · 卖出", 14, UITheme.GOLD)
	sell_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sell_title.tooltip_text = "卖得越多当地收价越跌；可锁定不想被一键卖出的商品"
	sell_hdr.add_child(sell_title)

	var bulk_prev: Dictionary = _campaign.preview_sell_unlocked_trade_goods(s.id)
	var bulk_cnt: int = int(bulk_prev.get("total_count", 0))
	var bulk_gold: int = int(bulk_prev.get("total_gold", 0))
	var bulk_kinds: int = int(bulk_prev.get("kind_count", 0))
	var bulk_locked_k: int = int(bulk_prev.get("locked_kinds", 0))
	var btn_sell_all_trade: Button = UITheme.make_button(
		("一键卖商货 (+%d金)" % bulk_gold) if bulk_cnt > 0 else "一键卖商货",
		Vector2(158.0, 28.0), 11
	)
	btn_sell_all_trade.disabled = (bulk_cnt <= 0)
	if bulk_cnt > 0:
		btn_sell_all_trade.add_theme_color_override("font_color", UITheme.GOLD)
		btn_sell_all_trade.tooltip_text = "一键出售全部未锁定商货（共 %d 种 %d 份，预计 +%d 第纳尔；自动保留军粮、坐骑与已锁定 %d 种商货）" % [
			bulk_kinds, bulk_cnt, bulk_gold, bulk_locked_k
		]
	elif bulk_locked_k > 0:
		btn_sell_all_trade.tooltip_text = "当前 %d 种商货均已锁定，请先点击行内「已锁」解锁后再出售" % bulk_locked_k
	else:
		btn_sell_all_trade.tooltip_text = "行囊中暂无可出售商货（仅一键出售商货类，不会误卖军粮和坐骑）"
	btn_sell_all_trade.pressed.connect(func() -> void:
		var res: Dictionary = _campaign.sell_all_unlocked_trade_goods(s.id)
		if bool(res.get("ok", false)):
			var skip_n: int = int(res.get("skipped_locked", 0))
			var skip_s: String = ("（保留已锁 %d 种）" % skip_n) if skip_n > 0 else ""
			_set_feedback("一键售出 %d 种共 %d 份商货（+%d 第纳尔）%s。" % [
				int(res["kind_count"]), int(res["sold"]), int(res["gold_earned"]), skip_s
			])
		else:
			_set_feedback(String(res.get("reason", "")))
		state_changed.emit()
		_refresh()
	)
	sell_hdr.add_child(btn_sell_all_trade)

	var sell_scroll: ScrollContainer = ScrollContainer.new()
	sell_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sell_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sell_vb.add_child(sell_scroll)
	_sell_scroll = sell_scroll
	var sell_list: VBoxContainer = VBoxContainer.new()
	sell_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sell_list.add_theme_constant_override("separation", 3)
	sell_scroll.add_child(sell_list)

	var owned_rows: int = 0
	for spec: Dictionary in cat.get_items_by_category(_market_cat):
		var iid: String = String(spec.get("id", ""))
		var owned: int = p.get_item_count(iid)
		if owned <= 0:
			continue
		owned_rows += 1
		var sell_p: int = s.get_item_sell_price(spec, cat, mods)
		var hint: Dictionary = s.get_price_hint(spec, cat, false, mods)
		_add_market_sell_row(sell_list, s, spec, owned, sell_p, hint)

	if owned_rows == 0:
		sell_list.add_child(UITheme.make_label("此分类下战团行囊无可出售整份物资。", 12, UITheme.TEXT_DIM))


func _add_market_buy_row(
	parent: VBoxContainer,
	s: CampaignSettlement,
	spec: Dictionary,
	stock: int,
	buy_p: int,
	hint: Dictionary
) -> void:
	var iid: String = String(spec.get("id", ""))
	var icat: String = String(spec.get("category", "food"))
	var sub_zh: String = ItemCatalog.get_subkind_label_zh(String(spec.get("subkind", "")))
	var row: PanelContainer = PanelContainer.new()
	row.add_theme_stylebox_override("panel", _make_row_card_style())
	parent.add_child(row)

	var hb: HBoxContainer = HBoxContainer.new()
	hb.add_theme_constant_override("separation", 8)
	row.add_child(hb)

	var info_vb: VBoxContainer = VBoxContainer.new()
	info_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info_vb.add_theme_constant_override("separation", 1)
	hb.add_child(info_vb)

	var name_str: String = "[%s] %s（余 %d）" % [sub_zh, String(spec.get("name_zh", iid)), stock]
	info_vb.add_child(UITheme.make_label(name_str, 12, UITheme.TEXT_MAIN if stock > 0 else UITheme.TEXT_DIM))
	var detail_str: String = ""
	if icat == "food":
		detail_str = "%.0f份口粮 · 士气+%.1f · 重%.0f" % [float(spec.get("rations", 14.0)), float(spec.get("morale_bonus", 1.0)), float(spec.get("weight", 8.0))]
	elif icat == "mount":
		var r_s: String = "步兵代步加速" if bool(spec.get("riding_bonus", false)) else "纯负重驮畜"
		detail_str = "负重+%.0f · %s" % [float(spec.get("carry_bonus", 0.0)), r_s]
	else:
		detail_str = "重%.1f · %s" % [float(spec.get("weight", 8.0)), String(spec.get("desc_zh", ""))]
	var dlbl: Label = UITheme.make_label(detail_str, 10, UITheme.TEXT_DIM)
	dlbl.clip_text = true
	info_vb.add_child(dlbl)

	var p_col: Color = UITheme.TEXT_MAIN
	var hint_txt: String = ""
	if bool(hint.get("show", false)):
		var tier: String = String(hint.get("tier", "neutral"))
		p_col = Color(0.56, 0.95, 0.56) if tier == "good" else (Color(0.98, 0.46, 0.38) if tier == "bad" else UITheme.TEXT_MAIN)
		hint_txt = " " + String(hint.get("label_zh", ""))

	var btn_buy: Button = UITheme.make_button("买 %d金%s" % [buy_p, hint_txt], Vector2(152.0, 28.0), 11)
	btn_buy.add_theme_color_override("font_color", p_col)
	btn_buy.disabled = (stock <= 0 or _campaign.player.gold < buy_p)
	btn_buy.tooltip_text = "左键：买 1 · Shift+点击：买 5 · Ctrl+点击：尽可能全买\n%s" % String(spec.get("desc_zh", ""))
	btn_buy.pressed.connect(func() -> void:
		var req_n: int = CampaignPartyModal.resolve_upgrade_batch_count(
			stock,
			Input.is_key_pressed(KEY_CTRL),
			Input.is_key_pressed(KEY_SHIFT)
		)
		var res: Dictionary = _campaign.buy_item_from_town(s.id, iid, req_n)
		_set_feedback(("购入 %d 份 %s（-%d 第纳尔）。" % [int(res["bought"]), String(res["item_name_zh"]), int(res["gold_spent"])]) if bool(res.get("ok", false)) else String(res.get("reason", "")))
		state_changed.emit()
		_refresh()
	)
	hb.add_child(btn_buy)


func _add_market_sell_row(
	parent: VBoxContainer,
	s: CampaignSettlement,
	spec: Dictionary,
	owned: int,
	sell_p: int,
	hint: Dictionary
) -> void:
	var iid: String = String(spec.get("id", ""))
	var sub_zh: String = ItemCatalog.get_subkind_label_zh(String(spec.get("subkind", "")))
	var row: PanelContainer = PanelContainer.new()
	row.add_theme_stylebox_override("panel", _make_row_card_style())
	parent.add_child(row)

	var hb: HBoxContainer = HBoxContainer.new()
	hb.add_theme_constant_override("separation", 8)
	row.add_child(hb)

	var info_vb: VBoxContainer = VBoxContainer.new()
	info_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info_vb.add_theme_constant_override("separation", 1)
	hb.add_child(info_vb)

	info_vb.add_child(UITheme.make_label("[%s] %s  ×%d" % [sub_zh, String(spec.get("name_zh", iid)), owned], 12, UITheme.TEXT_MAIN))
	var cost_tag: String = ""
	if _campaign.player.inventory_avg_cost.has(iid):
		var avg_c: int = int(round(float(_campaign.player.inventory_avg_cost[iid])))
		var diff_c: int = sell_p - avg_c
		cost_tag = " · 购入均价 %d金(%s%d)" % [avg_c, "+" if diff_c >= 0 else "", diff_c]
	info_vb.add_child(UITheme.make_label(
		"大陆均价 %d金%s · 重 %.1f · 镇余 %d" % [int(spec.get("base_price", 30)), cost_tag, float(spec.get("weight", 0.0)), s.get_market_stock(iid)],
		10, UITheme.TEXT_DIM
	))

	var p_col: Color = UITheme.GOLD
	var hint_txt: String = ""
	if bool(hint.get("show", false)):
		var tier: String = String(hint.get("tier", "neutral"))
		p_col = Color(0.56, 0.95, 0.56) if tier == "good" else (Color(0.98, 0.46, 0.38) if tier == "bad" else UITheme.GOLD)
		hint_txt = " " + String(hint.get("label_zh", ""))

	var is_locked: bool = _campaign.player.is_item_locked(iid)
	var btn_lock: Button = UITheme.make_button("已锁" if is_locked else "锁", Vector2(46.0, 28.0), 11)
	if is_locked:
		btn_lock.add_theme_color_override("font_color", UITheme.GOLD)
		UITheme.apply_button_tint(btn_lock, Color(0.28, 0.21, 0.10, 0.96), UITheme.GOLD, 1, 6.0, 3.0)
		btn_lock.tooltip_text = "已锁定：防止误卖或被「一键卖商货」售出（点击解锁）"
	else:
		btn_lock.add_theme_color_override("font_color", UITheme.TEXT_DIM)
		btn_lock.tooltip_text = "锁定该物品：锁定后不会被「一键卖商货」或误点卖出"
	btn_lock.pressed.connect(func() -> void:
		var now_locked: bool = _campaign.player.toggle_item_locked(iid)
		_set_feedback(("已锁定 %s。" if now_locked else "已解锁 %s。") % String(spec.get("name_zh", iid)))
		state_changed.emit()
		_refresh()
	)
	hb.add_child(btn_lock)

	var btn_sell: Button = UITheme.make_button("卖 +%d金%s" % [sell_p, hint_txt], Vector2(142.0, 28.0), 11)
	btn_sell.add_theme_color_override("font_color", UITheme.TEXT_DIM if is_locked else p_col)
	btn_sell.disabled = is_locked
	btn_sell.tooltip_text = "该物品已锁定，请先点击左侧「已锁」解锁后再出售" if is_locked else "左键：卖 1 · Shift+点击：卖 5 · Ctrl+点击：全部卖出"
	btn_sell.pressed.connect(func() -> void:
		var req_n: int = CampaignPartyModal.resolve_upgrade_batch_count(
			owned,
			Input.is_key_pressed(KEY_CTRL),
			Input.is_key_pressed(KEY_SHIFT)
		)
		var res: Dictionary = _campaign.sell_item_to_town(s.id, iid, req_n)
		_set_feedback(("售出 %d 份 %s（+%d 第纳尔）。" % [int(res["sold"]), String(res["item_name_zh"]), int(res["gold_earned"])]) if bool(res.get("ok", false)) else String(res.get("reason", "")))
		state_changed.emit()
		_refresh()
	)
	hb.add_child(btn_sell)


func _build_town_tavern_tab(mods: Dictionary) -> void:
	var s: CampaignSettlement = _settlement
	var p: CampaignParty = _campaign.player

	var cols: HBoxContainer = HBoxContainer.new()
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cols.add_theme_constant_override("separation", 12)
	_body_container.add_child(cols)

	# Left: Ransom, Rest & Tavern Mercenaries
	var c1: PanelContainer = PanelContainer.new()
	c1.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c1.add_theme_stylebox_override("panel", _make_section_card_style(UITheme.BG_PANEL, UITheme.BORDER_MUTED, 12.0, 10.0))
	cols.add_child(c1)

	var c1_vb: VBoxContainer = VBoxContainer.new()
	c1_vb.add_theme_constant_override("separation", 8)
	c1.add_child(c1_vb)
	c1_vb.add_child(UITheme.make_label("赎俘、旅店休养与待雇佣兵", 15, UITheme.GOLD))

	var pris_n: int = p.get_total_prisoners()
	var pris_val: int = p.get_total_prisoner_ransom(_campaign.registry, _campaign.rules, mods)
	var btn_ransom: Button = UITheme.make_button(
		"赎卖全部俘虏（%d 人 · +%d 第纳尔）" % [pris_n, pris_val] if pris_n > 0 else "当前无押解俘虏",
		Vector2(0.0, 36.0), 13
	)
	btn_ransom.disabled = (pris_n <= 0)
	if pris_n > 0:
		btn_ransom.add_theme_color_override("font_color", UITheme.GOLD)
	btn_ransom.pressed.connect(func() -> void:
		var res: Dictionary = _campaign.ransom_all_prisoners_at_town(s.id)
		_set_feedback(("赎卖 %d 名俘虏，得 %d 第纳尔。" % [int(res["prisoners_sold"]), int(res["gold_earned"])]) if bool(res.get("ok", false)) else String(res.get("reason", "")))
		state_changed.emit()
		_refresh()
	)
	c1_vb.add_child(btn_ransom)
	anchor_registered.emit("settlement.tavern_ransom", btn_ransom)

	var rest_cost: int = _campaign.get_effective_town_rest_cost()
	var free_charity: bool = _campaign.is_free_charity_rest_eligible()
	var needs_rest: bool = (p.get_wounded_troops() > 0 or p.has_any_wounded_hero() or p.morale < 88.0)
	var rest_label: String = "全员士兵与英雄健康（无需休养）"
	if needs_rest:
		if free_charity:
			rest_label = "免费伤员收容休养（0 第纳尔/天 · 救济院）"
		else:
			rest_label = "旅店休养（%d 第纳尔/天）" % rest_cost
	var btn_rest: Button = UITheme.make_button(
		rest_label,
		Vector2(0.0, 36.0), 12
	)
	btn_rest.disabled = (not needs_rest or (not free_charity and p.gold < rest_cost))
	btn_rest.pressed.connect(func() -> void:
		var res: Dictionary = _campaign.start_resting_in_town(s.id)
		if bool(res.get("ok", false)):
			visible = false
			rest_started.emit(s.id)
		else:
			_set_feedback(String(res.get("reason", "")))
	)
	c1_vb.add_child(btn_rest)

	var sep: ColorRect = ColorRect.new()
	sep.custom_minimum_size = Vector2(0.0, 1.0)
	sep.color = Color(0.55, 0.45, 0.30, 0.32)
	c1_vb.add_child(sep)
	c1_vb.add_child(UITheme.make_label("酒馆待雇佣兵（骑兵招募费与周薪更高）：", 13, UITheme.GOLD))
	if s.tavern_mercenaries.is_empty():
		c1_vb.add_child(UITheme.make_label("今日酒馆暂无待雇佣兵，明日再来查看。", 12, UITheme.TEXT_DIM))
	else:
		var cap: int = p.get_party_limit(_campaign.rules, mods)
		for i: int in range(s.tavern_mercenaries.size()):
			var offer: Dictionary = s.tavern_mercenaries[i]
			var uid: String = String(offer.get("unit_id", ""))
			var cnt: int = int(offer.get("count", 0))
			var cost_u: int = maxi(10, int(round(float(offer.get("cost_per_unit", 65)) * float(mods.get("recruit_cost_mult", 1.0)))))
			var udef: Dictionary = _campaign.registry.get_unit(uid)
			var mnt_tag: String = " [骑兵]" if bool(udef.get("mounted", false)) else ""
			var m_card: PanelContainer = PanelContainer.new()
			m_card.add_theme_stylebox_override("panel", _make_row_card_style())
			c1_vb.add_child(m_card)
			var mrow: HBoxContainer = HBoxContainer.new()
			mrow.add_theme_constant_override("separation", 6)
			m_card.add_child(mrow)

			var mlbl: Label = UITheme.make_label(
				"T%d %s%s ×%d（周薪 %d金）" % [
					int(udef.get("tier", 2)), String(udef.get("name_zh", uid)), mnt_tag, cnt,
					CampaignParty.get_unit_weekly_wage(udef, _campaign.rules)
				],
				12, UITheme.TEXT_MAIN
			)
			mlbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			mrow.add_child(mlbl)

			var idx_cap: int = i
			var btn_h1: Button = UITheme.make_button("雇1(%d金)" % cost_u, Vector2(92.0, 28.0), 11)
			btn_h1.disabled = (p.gold < cost_u or p.get_total_troops() >= cap)
			btn_h1.pressed.connect(func() -> void:
				var res: Dictionary = _campaign.hire_tavern_mercenary(s.id, idx_cap, 1)
				_set_feedback(("雇佣了 %d 名 %s。" % [int(res["hired"]), String(res["unit_name_zh"])]) if bool(res.get("ok", false)) else String(res.get("reason", "")))
				state_changed.emit()
				_refresh()
			)
			mrow.add_child(btn_h1)

	# Right: Tavern Companions (Heroes & Party Role Specialists)
	var c2: PanelContainer = PanelContainer.new()
	c2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c2.add_theme_stylebox_override("panel", _make_section_card_style(UITheme.BG_PANEL, UITheme.GOLD.darkened(0.22), 12.0, 10.0))
	cols.add_child(c2)

	var c2_vb: VBoxContainer = VBoxContainer.new()
	c2_vb.add_theme_constant_override("separation", 8)
	c2.add_child(c2_vb)
	c2_vb.add_child(UITheme.make_label("酒馆同伴（可任斥候 / 军需官 / 医官 / 工程师）", 15, UITheme.GOLD))
	if s.tavern_companions.is_empty():
		c2_vb.add_child(UITheme.make_label("此城酒馆暂无可雇同伴，可去其他城镇打听。", 12, UITheme.TEXT_DIM))
	else:
		var comp_scroll: ScrollContainer = ScrollContainer.new()
		comp_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		comp_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		c2_vb.add_child(comp_scroll)
		var comp_list: VBoxContainer = VBoxContainer.new()
		comp_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		comp_list.add_theme_constant_override("separation", 5)
		comp_scroll.add_child(comp_list)

		for ch_hero: CampaignHero in s.tavern_companions:
			var h_box: PanelContainer = PanelContainer.new()
			h_box.add_theme_stylebox_override("panel", _make_row_card_style(UITheme.BG_ROW, 10.0, 7.0, UITheme.GOLD.darkened(0.15)))
			comp_list.add_child(h_box)
			var h_hb: HBoxContainer = HBoxContainer.new()
			h_hb.add_theme_constant_override("separation", 8)
			h_box.add_child(h_hb)

			var h_vb: VBoxContainer = VBoxContainer.new()
			h_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			h_vb.add_theme_constant_override("separation", 2)
			h_hb.add_child(h_vb)
			h_vb.add_child(UITheme.make_label(
				"%s · %s (Lv.%d · %s · 周薪%d金)" % [ch_hero.name_zh, ch_hero.title_zh, ch_hero.level, "骑乘" if ch_hero.mounted else "步战", ch_hero.weekly_wage],
				13, UITheme.GOLD
			))
			h_vb.add_child(UITheme.make_label("专长技能：" + ch_hero.get_top_skills_summary(_campaign.skill_data, 4), 11, Color(0.68, 0.92, 0.68)))
			var rel_parts: Array[String] = []
			if not ch_hero.ally_id.is_empty():
				rel_parts.append("契合：%s(+士气)" % _campaign.get_companion_name_by_id(ch_hero.ally_id))
			if not ch_hero.rival_id.is_empty():
				rel_parts.append("宿怨：%s(-士气)" % _campaign.get_companion_name_by_id(ch_hero.rival_id))
			if not rel_parts.is_empty():
				h_vb.add_child(UITheme.make_label(" · ".join(rel_parts), 11, Color(0.88, 0.80, 0.62)))
			var bio_l: Label = UITheme.make_label(ch_hero.bio_zh, 11, UITheme.TEXT_DIM)
			bio_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			h_vb.add_child(bio_l)

			var hid_c: String = ch_hero.id
			var btn_hire_h: Button = UITheme.make_button("招募(%d金)" % ch_hero.hire_cost, Vector2(96.0, 34.0), 12)
			btn_hire_h.disabled = (p.gold < ch_hero.hire_cost)
			if not btn_hire_h.disabled:
				btn_hire_h.add_theme_color_override("font_color", Color(0.62, 0.96, 0.62))
			btn_hire_h.pressed.connect(func() -> void:
				var res: Dictionary = _campaign.hire_tavern_companion(s.id, hid_c)
				_set_feedback(("同伴 %s 已入队，按 C 可任命职务。" % String(res["hero_name_zh"])) if bool(res.get("ok", false)) else String(res.get("reason", "")))
				state_changed.emit()
				_refresh()
			)
			h_hb.add_child(btn_hire_h)


func _build_town_bounty_tab(_mods: Dictionary) -> void:
	var s: CampaignSettlement = _settlement
	var card: PanelContainer = PanelContainer.new()
	card.add_theme_stylebox_override("panel", _make_section_card_style(UITheme.BG_PANEL, UITheme.GOLD.darkened(0.18), 16.0, 14.0, UITheme.GOLD))
	_body_container.add_child(card)

	var c3_vb: VBoxContainer = VBoxContainer.new()
	c3_vb.add_theme_constant_override("separation", 10)
	card.add_child(c3_vb)
	c3_vb.add_child(UITheme.make_label("佣兵行会 · 清剿悬赏令", 16, UITheme.GOLD))

	var ab: Dictionary = _campaign.active_bounty
	if not ab.is_empty():
		var is_issuer: bool = (String(ab.get("issuer_settlement_id", "")) == s.id)
		var done: bool = int(ab.get("progress", 0)) >= int(ab.get("required", 1))
		var binfo: Label = UITheme.make_label(
			"当前进行中悬赏：\n发布城：%s\n清剿目标：%s\n进度：%d / %d\n赏金：%d 第纳尔 + %d 声望" % [
				String(ab.get("issuer_name_zh", "")), String(ab.get("target_label_zh", "盗匪")),
				int(ab.get("progress", 0)), int(ab.get("required", 2)),
				int(ab.get("reward_gold", 0)), int(ab.get("reward_renown", 0)),
			],
			14, UITheme.TEXT_MAIN
		)
		binfo.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		c3_vb.add_child(binfo)

		if is_issuer and done:
			var btn_claim: Button = UITheme.make_button("交付悬赏 · 领取赏金", Vector2(240.0, 42.0), 14)
			UITheme.apply_button_plaque(btn_claim, Color(0.54, 0.36, 0.14, 1.0))
			btn_claim.add_theme_color_override("font_color", UITheme.GOLD)
			btn_claim.pressed.connect(func() -> void:
				var res: Dictionary = _campaign.turn_in_bounty(s.id)
				_set_feedback(("已交付悬赏，得 %d 第纳尔、%d 声望。" % [int(res["gold_earned"]), int(res["renown_earned"])]) if bool(res.get("ok", false)) else String(res.get("reason", "")))
				state_changed.emit()
				_refresh()
			)
			c3_vb.add_child(btn_claim)
		else:
			c3_vb.add_child(UITheme.make_label(
				"已完成，返回 %s 领取赏金。" % String(ab.get("issuer_name_zh", "")) if done else "在大地图击溃目标区域盗匪即可推进进度。",
				12, UITheme.TEXT_DIM
			))
	elif not s.offered_bounty.is_empty():
		var ob: Dictionary = s.offered_bounty
		var oinfo: Label = UITheme.make_label(
			"本地治安官悬赏清剿周边盗匪：\n\n目标：击溃 %d 股%s\n报酬：%d 第纳尔 + %d 声望" % [
				int(ob.get("required", 2)), String(ob.get("target_label_zh", "盗匪")),
				int(ob.get("reward_gold", 400)), int(ob.get("reward_renown", 14)),
			],
			14, UITheme.TEXT_MAIN
		)
		oinfo.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		c3_vb.add_child(oinfo)

		var btn_accept: Button = UITheme.make_button("接取悬赏令", Vector2(220.0, 42.0), 14)
		UITheme.apply_button_plaque(btn_accept, Color(0.54, 0.36, 0.14, 1.0))
		btn_accept.add_theme_color_override("font_color", UITheme.GOLD)
		btn_accept.pressed.connect(func() -> void:
			var res: Dictionary = _campaign.accept_town_bounty(s.id)
			_set_feedback("已接取 %s 的清剿悬赏。" % s.name_zh if bool(res.get("ok", false)) else String(res.get("reason", "")))
			state_changed.emit()
			_refresh()
		)
		c3_vb.add_child(btn_accept)
	else:
		c3_vb.add_child(UITheme.make_label("今日行会暂无新的悬赏委托，次日将刷新。", 12, UITheme.TEXT_DIM))

	var dignitaries: Array[Dictionary] = _campaign.get_settlement_dignitaries(s.id)
	if not s.notable.is_empty() or not dignitaries.is_empty():
		var lore_card: PanelContainer = PanelContainer.new()
		lore_card.size_flags_vertical = Control.SIZE_EXPAND_FILL
		lore_card.add_theme_stylebox_override("panel", _make_section_card_style(UITheme.BG_PANEL, UITheme.BORDER_MUTED, 16.0, 12.0))
		_body_container.add_child(lore_card)

		var l_scroll: ScrollContainer = ScrollContainer.new()
		l_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		l_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		lore_card.add_child(l_scroll)

		var l_vb: VBoxContainer = VBoxContainer.new()
		l_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l_vb.add_theme_constant_override("separation", 8)
		l_scroll.add_child(l_vb)

		var fdef_t: Dictionary = _campaign.registry.get_faction(s.faction_id)
		var gov_s: String = String(fdef_t.get("government_zh", ""))
		var rul_s: String = String(fdef_t.get("ruler_zh", ""))
		var mot_s: String = String(fdef_t.get("motto_zh", ""))
		if not gov_s.is_empty() or not rul_s.is_empty():
			l_vb.add_child(UITheme.make_label(
				"城邦纪略 — %s · %s%s" % [gov_s, rul_s, ("  「" + mot_s + "」") if not mot_s.is_empty() else ""],
				14, UITheme.GOLD
			))
		if not s.notable.is_empty():
			var n_lbl: Label = UITheme.make_label(
				"【城镇名人】%s（%s）：「%s」" % [
					String(s.notable.get("name_zh", "")),
					String(s.notable.get("role_zh", "")),
					String(s.notable.get("rumor_zh", "")),
				],
				13, UITheme.TEXT_MAIN
			)
			n_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			l_vb.add_child(n_lbl)
		for dig: Dictionary in dignitaries:
			var d_lbl: Label = UITheme.make_label(
				"【常驻要人】%s · %s — %s" % [
					String(dig.get("name_zh", "")),
					String(dig.get("title_zh", "")),
					String(dig.get("bio_zh", "")),
				],
				13, Color(0.94, 0.86, 0.64)
			)
			d_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			l_vb.add_child(d_lbl)


func _build_castle_body() -> void:
	var s: CampaignSettlement = _settlement
	var fdef: Dictionary = _campaign.registry.get_faction(s.faction_id)
	var card: PanelContainer = PanelContainer.new()
	card.add_theme_stylebox_override("panel", _make_section_card_style(UITheme.BG_PANEL, UITheme.BORDER_MUTED, 16.0, 12.0))
	_body_container.add_child(card)

	var vb: VBoxContainer = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 8)
	card.add_child(vb)
	vb.add_child(UITheme.make_label("军事要塞 — %s%s" % [s.name_zh, ("（" + s.region_zh + "）") if not s.region_zh.is_empty() else ""], 17, UITheme.GOLD))
	var gov_c: String = String(fdef.get("government_zh", ""))
	var rul_c: String = String(fdef.get("ruler_zh", ""))
	var desc: Label = UITheme.make_label(
		"所属势力：%s%s\n\n要塞志：%s\n\n势力概况：%s" % [
			String(fdef.get("name_zh", s.faction_id)),
			("（%s · %s）" % [gov_c, rul_c]) if not gov_c.is_empty() else "",
			s.description_zh,
			String(fdef.get("description_zh", "")),
		],
		13, UITheme.TEXT_MAIN
	)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(desc)


# =========================================================================
# Court (contracts / fealty / letter), quests ("issues") and raids
# =========================================================================

func _add_affair_button(parent: Control, text: String, enabled: bool, tip: String, on_press: Callable, gold: bool = false) -> Button:
	var b: Button = UITheme.make_button(text, Vector2(0.0, 34.0), 13)
	b.disabled = not enabled
	b.tooltip_text = tip
	if gold and enabled:
		b.add_theme_color_override("font_color", UITheme.GOLD)
	b.pressed.connect(on_press)
	parent.add_child(b)
	return b


func _after_affair(res: Dictionary, ok_text: String, sfx_cue: String = "") -> void:
	if bool(res.get("ok", false)) and not sfx_cue.is_empty():
		_play_ui_sfx(sfx_cue)
	_set_feedback(ok_text if bool(res.get("ok", false)) else String(res.get("reason", "")))
	state_changed.emit()
	_refresh()


func _build_affairs_section(parent: VBoxContainer = null) -> void:
	var target: VBoxContainer = parent if parent != null else _body_container
	var s: CampaignSettlement = _settlement
	var cw: CampaignWorld = _campaign
	var dip: CampaignDiplomacy = cw.diplomacy
	var day: int = cw.get_current_day()

	var card: PanelContainer = PanelContainer.new()
	card.add_theme_stylebox_override("panel", _make_section_card_style(UITheme.BG_PANEL, UITheme.BORDER_MUTED, 14.0, 10.0))
	target.add_child(card)
	var vb: VBoxContainer = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 8)
	card.add_child(vb)

	# --- Court: contract / fealty (kingdom towns & castles) ---
	if s.kind != "village" and dip.is_kingdom(s.faction_id) and not cw.is_tutorial_campaign:
		var fname: String = String(cw.registry.get_faction(s.faction_id).get("name_zh", s.faction_id))
		var lord: CampaignParty = cw.get_lord(s.owner_lord_id)
		var host: String = "王廷" if cw.get_kingdom_capital(s.faction_id) == s else "领主厅"
		var enemies: PackedStringArray = PackedStringArray()
		for e: String in dip.get_enemies(s.faction_id):
			enemies.append(String(cw.registry.get_faction(e).get("name_zh", e)))
		vb.add_child(UITheme.make_label("%s · %s  |  你的身份：%s  |  关系 %+d  |  战事：%s" % [
			host, fname, dip.get_status_label_zh(cw.registry), cw.get_faction_relation(s.faction_id),
			"与%s交战" % "、".join(enemies) if not enemies.is_empty() else "和平",
		], 14, UITheme.GOLD))
		var row: HBoxContainer = HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		vb.add_child(row)
		var is_liege: bool = dip.player_liege == s.faction_id
		if dip.player_status == "free" or (dip.player_status == "mercenary" and not is_liege):
			var mchk: Dictionary = cw.get_rank_check("mercenary", s.faction_id)
			var mc: Dictionary = dip.rank_cfg("mercenary")
			_add_affair_button(row, "签订雇佣合同", bool(mchk.get("ok", false)),
				String(mchk.get("reason", "")) if not bool(mchk.get("ok", false)) else "每周军饷 %d + 每名士兵 %d，另按战功结算赏金；可参战、截击敌军与劫掠敌村，但无封地权（攻下的城池归王国议会分配）" % [int(mc.get("weekly_base_pay", 60)), int(mc.get("weekly_pay_per_soldier", 6))],
				func() -> void: _after_affair(cw.sign_mercenary_contract(s.faction_id), "已成为%s的雇佣兵。" % fname, "sfx_war_horn_diplomacy"), true)
		if not dip.has_fief_rights():
			var vchk: Dictionary = cw.get_rank_check("vassal", s.faction_id)
			_add_affair_button(row, "宣誓效忠（成为封臣）", bool(vchk.get("ok", false)),
				String(vchk.get("reason", "")) if not bool(vchk.get("ok", false)) else "获得封地权、采邑税收、扩编上限与更高领主俘虏赎金",
				func() -> void: _after_affair(cw.swear_vassal_oath(s.faction_id), "你已宣誓效忠%s。" % fname, "sfx_war_horn_diplomacy"), true)
		if is_liege and dip.player_status == "mercenary":
			var mc_cfg: Dictionary = dip.rank_cfg("mercenary")
			var grace_days: int = maxi(0, int(mc_cfg.get("contract_renewal_grace_days", 3)))
			var early: bool = day < dip.contract_until_day
			var cancel_tip: String = ""
			if early:
				cancel_tip = "合同还剩 %d 天，提前解约关系 -%d（期满后有 %d 天无损宽限期）" % [
					dip.contract_until_day - day, int(mc_cfg.get("cancel_relation_penalty", 5)), grace_days
				]
			else:
				var grace_left: int = maxi(1, dip.contract_until_day + grace_days - day)
				cancel_tip = "当前处于期满宽限期（剩余 %d 天），可无损解约" % grace_left
			_add_affair_button(row, "解除雇佣合同", true, cancel_tip,
				func() -> void: _after_affair(cw.end_mercenary_contract(), "已解除雇佣合同。"))
		if is_liege and dip.player_status == "vassal":
			_add_affair_button(row, "背弃誓言", true, "交还采邑，关系 -%d" % int(dip.rank_cfg("vassal").get("renounce_relation_penalty", 20)),
				func() -> void: _after_affair(cw.renounce_vassal(), "你已脱离王国。"))
		if cw.quests.can_present_letter_at(cw, s):
			_add_affair_button(row, "呈交黑羽密函（主线）", true, "密函的去向将影响奥瑞恩与霜原的战局",
				func() -> void:
					var r: Dictionary = cw.quests.present_letter(cw, s, cw.get_current_day())
					_after_affair(r, String(r.get("text_zh", "密函已呈交。"))), true)
		var owner: String = cw.get_settlement_owner_name(s)
		if s.owner_lord_id == cw.player.id:
			owner += "（你）"
		if lord != null and lord.get_primary_lord_hero() != null:
			var where: String = "坐镇于此" if lord.is_active_on_map() and lord.pos.distance_to(s.pos) < 8.0 else ("出征在外" if lord.is_active_on_map() else ("身陷囹圄" if dip.is_lord_captive(lord.id) else "重整兵马中"))
			vb.add_child(UITheme.make_label("领主：%s · %s · 兵力 %d" % [owner, where, lord.get_total_troops()], 12, UITheme.TEXT_DIM))
		elif not owner.is_empty():
			vb.add_child(UITheme.make_label("领地归属：%s" % owner, 12, UITheme.TEXT_DIM))

	# --- Village raid ---
	if s.kind == "village" and not cw.is_tutorial_campaign:
		var fort: CampaignSettlement = cw.get_settlement(s.bound_to)
		if fort != null:
			var owner_v: String = cw.get_settlement_owner_name(s)
			vb.add_child(UITheme.make_label("隶属：%s%s" % [fort.name_zh, " · 领主：" + owner_v if not owner_v.is_empty() else ""], 12, UITheme.TEXT_DIM))
		if cw.is_settlement_raided(s):
			var raid_lbl: Label = UITheme.make_label("这座村庄刚遭洗劫，屋舍焦黑，村民四散（约 %d 小时后恢复）。" % int(ceil(s.raided_until_hour - cw.campaign_hours)), 12, Color(0.96, 0.62, 0.48))
			raid_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			vb.add_child(raid_lbl)
		elif cw.is_faction_hostile_to_player(s.faction_id):
			var rchk: Dictionary = cw.get_raid_check(s.id)
			var rrow: HBoxContainer = HBoxContainer.new()
			rrow.add_theme_constant_override("separation", 10)
			vb.add_child(rrow)
			rrow.add_child(UITheme.make_label("敌对村庄", 13, Color(0.96, 0.52, 0.42)))
			var rb: Button = _add_affair_button(rrow, "劫掠村庄（民兵约 %d 人）" % int(rchk.get("militia", 0)) if bool(rchk.get("ok", false)) else "劫掠村庄",
				bool(rchk.get("ok", false)),
				String(rchk.get("reason", "")) if not bool(rchk.get("ok", false)) else "击败民兵后掠夺钱粮，增加战争比分与战功；关系 -%d" % int(dip.cfg("player_hostility").get("raid_relation_penalty", 10)),
				func() -> void:
					var r: Dictionary = cw.start_village_raid(s.id)
					if bool(r.get("ok", false)):
						close_modal()
					else:
						_set_feedback(String(r.get("reason", ""))))
			rb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			rb.add_theme_color_override("font_color", Color(1.0, 0.56, 0.44))

	# --- Quests: active ones due here, then this settlement's offer ---
	var due_here: int = 0
	for q: Dictionary in cw.quests.active:
		if String(q.get("target_settlement_id", "")) != s.id:
			continue
		var t: String = String(q.get("type", ""))
		if t != "deliver_goods" and t != "village_supplies" and t != "lord_recruits" and t != "lord_prisoners":
			continue
		due_here += 1
		var qrow: HBoxContainer = HBoxContainer.new()
		qrow.add_theme_constant_override("separation", 10)
		vb.add_child(qrow)
		var chk: Dictionary = cw.quests.check_turn_in(cw, q, s.id)
		var ql: Label = UITheme.make_label("委托「%s」：%s（剩 %d 天）" % [String(q["title_zh"]), String(q["desc_zh"]), int(q["deadline_day"]) - day], 12, UITheme.TEXT_MAIN)
		ql.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		ql.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		qrow.add_child(ql)
		var qid: String = String(q["id"])
		_add_affair_button(qrow, "交付（+%d 金）" % int(q.get("reward_gold", 0)), bool(chk.get("ok", false)), String(chk.get("reason", "")),
			func() -> void: _after_affair(cw.quests.turn_in(cw, qid, s.id, cw.get_current_day()), "已交付委托。"), true)
	var offer: Dictionary = cw.quests.get_offer(s.id)
	if cw.is_faction_hostile_to_player(s.faction_id):
		offer = {}
	if not offer.is_empty():
		var orow: HBoxContainer = HBoxContainer.new()
		orow.add_theme_constant_override("separation", 10)
		vb.add_child(orow)
		var ol: Label = UITheme.make_label("【委托】%s：%s（期限 %d 天 · 报酬 %d 金、声望 +%d、关系 +%d）" % [
			String(offer["title_zh"]), String(offer["desc_zh"]), int(offer.get("days", 10)),
			int(offer.get("reward_gold", 0)), int(offer.get("reward_renown", 0)), int(offer.get("reward_relation", 0)),
		], 12, Color(0.94, 0.86, 0.64))
		ol.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		ol.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		orow.add_child(ol)
		var full: bool = cw.quests.active.size() >= int(cw.quests.rules().get("max_active", 3))
		_add_affair_button(orow, "接取委托", not full, "同时最多 %d 个委托" % int(cw.quests.rules().get("max_active", 3)) if full else "",
			func() -> void: _after_affair(cw.quests.accept(cw, s.id, cw.get_current_day()), "已接取委托（任务日志 J）"), true)
	elif due_here == 0 and vb.get_child_count() == 0:
		vb.add_child(UITheme.make_label("此地暂无委托（每 %d 天刷新）。" % int(cw.quests.rules().get("offer_refresh_days", 5)), 12, UITheme.TEXT_DIM))
	if vb.get_child_count() == 0:
		target.remove_child(card)
		card.queue_free()


func _has_court_highlight() -> bool:
	## Something actionable at the court: a quest due here, an offer, or the main-story letter.
	if _campaign == null or _settlement == null:
		return false
	if _campaign.is_faction_hostile_to_player(_settlement.faction_id):
		return false
	if _campaign.quests.can_present_letter_at(_campaign, _settlement) or not _campaign.quests.get_offer(_settlement.id).is_empty():
		return true
	for q: Dictionary in _campaign.quests.active:
		if String(q.get("target_settlement_id", "")) == _settlement.id:
			return true
	return false
