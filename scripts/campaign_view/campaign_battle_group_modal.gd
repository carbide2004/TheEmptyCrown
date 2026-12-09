class_name CampaignBattleGroupModal
extends Control
## Mount & Blade II: Bannerlord-inspired Encounter Card & Pre-Battle Free Squad Grouping Workbench.
## Compact mode: Symmetric Left-vs-Right Versus Encounter Card with Duel Power-Balance Bar,
## Hero Commander Roster Strip, and crisp Action Footer.
## Expanded mode: Full-screen 2-column tactical squad workbench (Troop Pool | Tactical Squads 1..6).

signal fight_requested(bandit_id: String, groups: Array[Dictionary], hero_ids: Array[String], commander_hero_id: String)
signal auto_resolve_requested(bandit_id: String, groups: Array[Dictionary], hero_ids: Array[String], commander_hero_id: String)
signal retreat_requested(bandit_id: String)
signal rearguard_requested(bandit_id: String)
signal join_fight_requested(battle_id: String, groups: Array[Dictionary], hero_ids: Array[String], commander_hero_id: String)
signal join_auto_requested(battle_id: String, groups: Array[Dictionary], hero_ids: Array[String], commander_hero_id: String)
signal join_decline_requested(battle_id: String)
signal siege_fight_requested(siege_id: String, groups: Array[Dictionary], hero_ids: Array[String], commander_hero_id: String)
signal siege_auto_requested(siege_id: String, groups: Array[Dictionary], hero_ids: Array[String], commander_hero_id: String)

const FORMATION_OPTS: Array[Array] = [
	["line", "方阵"],
	["shield_wall", "盾墙"],
	["loose", "散阵"],
	["wedge", "楔形"],
]

var _campaign: CampaignWorld = null
var _bandit: CampaignParty = null
var _overworld_battle: OverworldBattle = null
var _siege_id: String = ""
var _unit_textures: Dictionary = {}
var _groups: Array[Dictionary] = []
var _selected_group_idx: int = -1
var _deployed_hero_ids: Array[String] = []
var _commander_hero_id: String = ""
var _max_squads: int = 6
var _max_heroes: int = 3

var _backdrop: ColorRect
var _modal_panel: PanelContainer
var _lbl_title: Label
var _lbl_terrain_intel: Label
var _our_card_style: PaintedPanelStyle
var _our_accent_bar: ColorRect
var _our_icon: UIIcon
var _lbl_our_name: Label
var _lbl_ally_intel: Label
var _enemy_card_style: PaintedPanelStyle
var _enemy_accent_bar: ColorRect
var _enemy_icon: UIIcon
var _lbl_enemy_name: Label
var _lbl_enemy_intel: Label
var _odds_ours: ColorRect
var _odds_theirs: ColorRect
var _lbl_odds_ours: Label
var _lbl_odds_theirs: Label
var _lbl_odds_verdict: Label
var _lbl_odds_ratio: Label
var _side_choice_panel: PanelContainer
var _side_choice_box: HBoxContainer
var _btn_side_a: Button
var _btn_side_b: Button
var _lbl_side_note: Label
var _lbl_heroes_header: Label
var _hero_panel: PanelContainer
var _heroes_hbox: HBoxContainer
var _lbl_deploy_summary: Label
var _detail_box: VBoxContainer
var _lbl_groups_header: Label
var _pool_scroll: ScrollContainer
var _groups_scroll: ScrollContainer
var _pool_vbox: VBoxContainer
var _groups_vbox: VBoxContainer
var _lbl_retreat_info: Label
var _bsize_bar: HBoxContainer
var _battle_size_buttons: Dictionary = {} # int preset -> Button
var _lbl_reinforcement_tag: Label
var _btn_retreat: Button
var _btn_rearguard: Button
var _btn_toggle_detail: Button
var _btn_auto: Button
var _btn_fight: Button
var _detail_open: bool = false
var _join_blocked_reason: String = ""


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	_build_ui()


func open_encounter(campaign: CampaignWorld, bandit: CampaignParty, unit_textures: Dictionary) -> void:
	_bandit = bandit
	_overworld_battle = null
	_siege_id = ""
	_open_for_campaign(campaign, unit_textures)


func open_join_battle(campaign: CampaignWorld, ob: OverworldBattle, unit_textures: Dictionary) -> void:
	_bandit = null
	_overworld_battle = ob
	_siege_id = ""
	campaign.join_side_override = ""
	_open_for_campaign(campaign, unit_textures)


func open_siege_assault(campaign: CampaignWorld, siege_id: String, unit_textures: Dictionary) -> void:
	_bandit = null
	_overworld_battle = null
	_siege_id = siege_id
	_open_for_campaign(campaign, unit_textures)


func is_siege_assault_open() -> bool:
	return visible and not _siege_id.is_empty()


func _open_for_campaign(campaign: CampaignWorld, unit_textures: Dictionary) -> void:
	_campaign = campaign
	_unit_textures = unit_textures
	_max_squads = campaign.get_max_battle_squads()
	_max_heroes = campaign.get_max_deployed_heroes()
	_groups = campaign.get_initial_battle_groups_for_player()
	var h_init: Dictionary = campaign.get_initial_battle_heroes_for_player()
	_deployed_hero_ids = (h_init["hero_ids"] as Array[String]).duplicate()
	_commander_hero_id = String(h_init.get("commander_id", ""))
	_set_detail_open(false)
	_refresh()
	visible = true


func _set_detail_open(open: bool) -> void:
	_detail_open = open
	if _detail_box != null:
		_detail_box.visible = open
	if _btn_toggle_detail != null:
		_btn_toggle_detail.text = "收起编组" if open else "调整编组…"
	if _backdrop != null:
		_backdrop.color = Color(0.03, 0.025, 0.02, 0.76) if open else Color(0.03, 0.025, 0.02, 0.64)
	_sync_compact_section_visibility()
	if _modal_panel != null:
		var vp: Vector2 = get_viewport().get_visible_rect().size if is_inside_tree() else Vector2(1280.0, 720.0)
		if open:
			_modal_panel.custom_minimum_size = Vector2(
				minf(1340.0, maxf(960.0, vp.x - 40.0)),
				minf(780.0, maxf(580.0, vp.y - 36.0))
			)
		else:
			_modal_panel.custom_minimum_size = Vector2(minf(920.0, maxf(760.0, vp.x - 72.0)), 0.0)
		_modal_panel.reset_size()


func _sync_compact_section_visibility(over_bsize_cap: bool = false) -> void:
	if _hero_panel != null:
		var hero_count: int = _campaign.player.get_living_heroes().size() if (_campaign != null and _campaign.player != null) else 0
		# Hide solo-hero roster strip on compact skirmishes; show once companions join, if no hero is deployed, or when expanded.
		_hero_panel.visible = _detail_open or hero_count >= 2 or _deployed_hero_ids.is_empty()
	if _bsize_bar != null:
		# Only show battle-size presets when total forces exceed the current cap or when the workbench is expanded.
		_bsize_bar.visible = _detail_open or over_bsize_cap


func close_modal() -> void:
	visible = false


func refresh_retreat_state() -> void:
	if _campaign != null and _bandit != null:
		_refresh_retreat_state()


func _build_ui() -> void:
	_backdrop = ColorRect.new()
	_backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	_backdrop.color = Color(0.03, 0.025, 0.02, 0.64)
	add_child(_backdrop)

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var modal: PanelContainer = PanelContainer.new()
	_modal_panel = modal
	modal.custom_minimum_size = Vector2(980.0, 0.0)
	modal.add_theme_stylebox_override("panel", UITheme.make_panel_style(UITheme.BG_DARK, UITheme.GOLD, 3, 4, 18.0, 14.0))
	center.add_child(modal)

	var main_vb: VBoxContainer = VBoxContainer.new()
	main_vb.add_theme_constant_override("separation", 9)
	modal.add_child(main_vb)

	# --- Top Header Row: Title + Compact Terrain/Biome Pill ---
	var head_hb: HBoxContainer = HBoxContainer.new()
	head_hb.add_theme_constant_override("separation", 12)
	main_vb.add_child(head_hb)

	_lbl_title = UITheme.make_label("遭遇敌军", 21, UITheme.GOLD)
	_lbl_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head_hb.add_child(_lbl_title)

	var terrain_pill: PanelContainer = PanelContainer.new()
	terrain_pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	terrain_pill.add_theme_stylebox_override("panel", UITheme.make_pill_style(Color(0.10, 0.088, 0.072, 0.90), UITheme.BORDER_MUTED, 10.0, 4.0))
	head_hb.add_child(terrain_pill)

	var terrain_hb: HBoxContainer = HBoxContainer.new()
	terrain_hb.add_theme_constant_override("separation", 6)
	terrain_pill.add_child(terrain_hb)
	terrain_hb.add_child(UIIcon.create("map", 14.0, UITheme.ACCENT_GOOD))
	_lbl_terrain_intel = UITheme.make_label("", 12, Color(0.80, 0.88, 0.78))
	terrain_hb.add_child(_lbl_terrain_intel)

	main_vb.add_child(UITheme.make_divider(520.0, 12.0))

	# --- Symmetric Left vs Right Banner Confrontation Row ---
	var versus_hb: HBoxContainer = HBoxContainer.new()
	versus_hb.add_theme_constant_override("separation", 12)
	main_vb.add_child(versus_hb)

	# Left Card: Our Force
	var our_card: PanelContainer = PanelContainer.new()
	our_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	our_card.size_flags_stretch_ratio = 1.15
	_our_card_style = UITheme.make_card_style(Color(0.130, 0.112, 0.090, 0.95), Color(0.46, 0.56, 0.38, 0.78), 2, 12.0, 9.0)
	_our_card_style.top_trim_color = UITheme.ACCENT_GOOD
	our_card.add_theme_stylebox_override("panel", _our_card_style)
	versus_hb.add_child(our_card)

	var our_vb: VBoxContainer = VBoxContainer.new()
	our_vb.add_theme_constant_override("separation", 4)
	our_card.add_child(our_vb)

	_our_accent_bar = ColorRect.new()
	_our_accent_bar.custom_minimum_size = Vector2(0.0, 3.0)
	_our_accent_bar.color = UITheme.ACCENT_GOOD
	our_vb.add_child(_our_accent_bar)

	var our_title_hb: HBoxContainer = HBoxContainer.new()
	our_title_hb.add_theme_constant_override("separation", 6)
	our_vb.add_child(our_title_hb)
	_our_icon = UIIcon.create("party", 15.0, UITheme.ACCENT_GOOD)
	our_title_hb.add_child(_our_icon)
	_lbl_our_name = UITheme.make_label("我方战团", 15, UITheme.GOLD)
	_lbl_our_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lbl_our_name.clip_text = true
	our_title_hb.add_child(_lbl_our_name)

	_lbl_odds_ours = UITheme.make_label("", 15, UITheme.ACCENT_GOOD)
	our_vb.add_child(_lbl_odds_ours)

	_lbl_deploy_summary = UITheme.make_label("", 12, UITheme.GOLD)
	_lbl_deploy_summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	our_vb.add_child(_lbl_deploy_summary)

	_lbl_ally_intel = UITheme.make_label("", 11, Color(0.58, 0.92, 0.86))
	_lbl_ally_intel.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_lbl_ally_intel.visible = false
	our_vb.add_child(_lbl_ally_intel)

	# Center Duel Power-Balance Column
	var duel_vb: VBoxContainer = VBoxContainer.new()
	duel_vb.custom_minimum_size = Vector2(196.0, 0.0)
	duel_vb.alignment = BoxContainer.ALIGNMENT_CENTER
	duel_vb.add_theme_constant_override("separation", 7)
	versus_hb.add_child(duel_vb)

	var verdict_pill: PanelContainer = PanelContainer.new()
	verdict_pill.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	verdict_pill.add_theme_stylebox_override("panel", UITheme.make_pill_style(Color(0.11, 0.095, 0.075, 0.94), UITheme.GOLD.darkened(0.18), 14.0, 4.0))
	duel_vb.add_child(verdict_pill)

	_lbl_odds_verdict = UITheme.make_label("势均力敌", 17, UITheme.GOLD)
	_lbl_odds_verdict.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	verdict_pill.add_child(_lbl_odds_verdict)

	var bar_frame: PanelContainer = PanelContainer.new()
	bar_frame.add_theme_stylebox_override("panel", UITheme.make_bar_bg())
	duel_vb.add_child(bar_frame)

	var bar: HBoxContainer = HBoxContainer.new()
	bar.custom_minimum_size = Vector2(180.0, 14.0)
	bar.add_theme_constant_override("separation", 0)
	bar_frame.add_child(bar)

	_odds_ours = ColorRect.new()
	_odds_ours.color = Color(0.46, 0.62, 0.36)
	_odds_ours.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(_odds_ours)

	var mid_mark: ColorRect = ColorRect.new()
	mid_mark.custom_minimum_size = Vector2(2.0, 14.0)
	mid_mark.color = UITheme.GOLD
	bar.add_child(mid_mark)

	_odds_theirs = ColorRect.new()
	_odds_theirs.color = Color(0.68, 0.28, 0.22)
	_odds_theirs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(_odds_theirs)

	_lbl_odds_ratio = UITheme.make_label("战力对比", 11, UITheme.TEXT_DIM)
	_lbl_odds_ratio.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	duel_vb.add_child(_lbl_odds_ratio)

	# Right Card: Enemy Force
	var enemy_card: PanelContainer = PanelContainer.new()
	enemy_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	enemy_card.size_flags_stretch_ratio = 1.15
	_enemy_card_style = UITheme.make_card_style(Color(0.138, 0.106, 0.092, 0.95), Color(0.62, 0.32, 0.28, 0.78), 2, 12.0, 9.0)
	_enemy_card_style.top_trim_color = UITheme.ACCENT_BAD
	enemy_card.add_theme_stylebox_override("panel", _enemy_card_style)
	versus_hb.add_child(enemy_card)

	var enemy_vb: VBoxContainer = VBoxContainer.new()
	enemy_vb.add_theme_constant_override("separation", 4)
	enemy_card.add_child(enemy_vb)

	_enemy_accent_bar = ColorRect.new()
	_enemy_accent_bar.custom_minimum_size = Vector2(0.0, 3.0)
	_enemy_accent_bar.color = UITheme.ACCENT_BAD
	enemy_vb.add_child(_enemy_accent_bar)

	var enemy_title_hb: HBoxContainer = HBoxContainer.new()
	enemy_title_hb.add_theme_constant_override("separation", 6)
	enemy_vb.add_child(enemy_title_hb)
	_lbl_enemy_name = UITheme.make_label("敌军", 15, Color(0.96, 0.78, 0.68))
	_lbl_enemy_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_lbl_enemy_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lbl_enemy_name.clip_text = true
	enemy_title_hb.add_child(_lbl_enemy_name)
	_enemy_icon = UIIcon.create("troops", 15.0, UITheme.ACCENT_BAD)
	enemy_title_hb.add_child(_enemy_icon)

	_lbl_odds_theirs = UITheme.make_label("", 15, UITheme.ACCENT_BAD)
	_lbl_odds_theirs.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	enemy_vb.add_child(_lbl_odds_theirs)

	_lbl_enemy_intel = UITheme.make_label("", 12, Color(0.95, 0.80, 0.72))
	_lbl_enemy_intel.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	enemy_vb.add_child(_lbl_enemy_intel)

	# --- Join-Battle Side Choice Strip (centered cleanly when neutral realm battle) ---
	_side_choice_panel = PanelContainer.new()
	_side_choice_panel.visible = false
	_side_choice_panel.add_theme_stylebox_override("panel", UITheme.make_card_style(Color(0.145, 0.118, 0.088, 0.95), UITheme.GOLD.darkened(0.18), 2, 12.0, 7.0, UITheme.GOLD, 4.0))
	main_vb.add_child(_side_choice_panel)

	_side_choice_box = HBoxContainer.new()
	_side_choice_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_side_choice_box.add_theme_constant_override("separation", 10)
	_side_choice_box.visible = false
	_side_choice_panel.add_child(_side_choice_box)

	_lbl_side_note = UITheme.make_label("选择助战一方：", 13, UITheme.GOLD)
	_side_choice_box.add_child(_lbl_side_note)
	_btn_side_a = UITheme.make_button("助 A 方", Vector2(200.0, 30.0), 13)
	_btn_side_a.toggle_mode = true
	_btn_side_a.pressed.connect(func() -> void:
		if _campaign != null:
			_campaign.join_side_override = "a"
			_refresh()
	)
	_side_choice_box.add_child(_btn_side_a)
	_btn_side_b = UITheme.make_button("助 B 方", Vector2(200.0, 30.0), 13)
	_btn_side_b.toggle_mode = true
	_btn_side_b.pressed.connect(func() -> void:
		if _campaign != null:
			_campaign.join_side_override = "b"
			_refresh()
	)
	_side_choice_box.add_child(_btn_side_b)

	# --- Hero Commander Roster Strip (hidden in compact mode for solo protagonist; shown when companions join or expanded) ---
	_hero_panel = PanelContainer.new()
	_hero_panel.add_theme_stylebox_override("panel", UITheme.make_card_style(UITheme.BG_PANEL, UITheme.GOLD.darkened(0.25), 2, 10.0, 7.0))
	main_vb.add_child(_hero_panel)

	var hero_vb: VBoxContainer = VBoxContainer.new()
	hero_vb.add_theme_constant_override("separation", 5)
	_hero_panel.add_child(hero_vb)

	_lbl_heroes_header = UITheme.make_label("将领出战位（最多 %d 人 · 指定主帅）" % _max_heroes, 12, UITheme.GOLD)
	hero_vb.add_child(_lbl_heroes_header)

	var heroes_scroll: ScrollContainer = ScrollContainer.new()
	heroes_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	heroes_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	heroes_scroll.custom_minimum_size = Vector2(0.0, 64.0)
	hero_vb.add_child(heroes_scroll)

	_heroes_hbox = HBoxContainer.new()
	_heroes_hbox.add_theme_constant_override("separation", 8)
	heroes_scroll.add_child(_heroes_hbox)

	# --- Expanded Grouping Workbench (2-column split, hidden in compact mode) ---
	_detail_box = VBoxContainer.new()
	_detail_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_detail_box.add_theme_constant_override("separation", 7)
	_detail_box.visible = false
	main_vb.add_child(_detail_box)

	var tool_hb: HBoxContainer = HBoxContainer.new()
	tool_hb.add_theme_constant_override("separation", 8)
	_detail_box.add_child(tool_hb)

	var tool_hint: Label = UITheme.make_label("战前自由编组 · 未编入士兵留守预备", 12, UITheme.TEXT_DIM)
	tool_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tool_hb.add_child(tool_hint)

	var btn_role_mix: Button = UITheme.make_button("按兵种混编", Vector2(110.0, 30.0), 12)
	btn_role_mix.tooltip_text = "按步兵 / 远程 / 骑兵 / 弓骑 4 大兵种合并为精简混编队（全员参战）"
	btn_role_mix.pressed.connect(func() -> void:
		if _campaign != null and _campaign.player != null:
			_groups = _campaign.player.build_role_mixed_battle_groups(_campaign.registry, _max_squads)
			_selected_group_idx = 0 if not _groups.is_empty() else -1
			_refresh()
	)
	btn_role_mix.set_meta("anchor_id", "encounter.role_mix_groups")
	tool_hb.add_child(btn_role_mix)

	var btn_smart: Button = UITheme.make_button("智能自动编组", Vector2(118.0, 30.0), 12)
	btn_smart.tooltip_text = "按盾步 / 长枪 / 突击步兵 / 远程 / 重骑 / 弓骑智能分队并按战术位排序，超上限自动按定位混编（全员参战）"
	btn_smart.pressed.connect(func() -> void:
		if _campaign != null and _campaign.player != null:
			_groups = _campaign.player.build_default_battle_groups(_campaign.registry, _max_squads)
			_selected_group_idx = 0 if not _groups.is_empty() else -1
			_refresh()
	)
	btn_smart.set_meta("anchor_id", "encounter.smart_groups")
	tool_hb.add_child(btn_smart)

	var btn_clear: Button = UITheme.make_button("清空编组", Vector2(88.0, 30.0), 12)
	btn_clear.pressed.connect(func() -> void:
		_groups.clear()
		_selected_group_idx = -1
		_refresh()
	)
	tool_hb.add_child(btn_clear)

	var cols: HBoxContainer = HBoxContainer.new()
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cols.add_theme_constant_override("separation", 12)
	_detail_box.add_child(cols)

	# Left Column: Available Troop Pool
	var left_panel: PanelContainer = PanelContainer.new()
	left_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_panel.size_flags_stretch_ratio = 1.0
	left_panel.add_theme_stylebox_override("panel", UITheme.make_card_style(UITheme.BG_PANEL, UITheme.BORDER_MUTED, 2, 10.0, 8.0))
	cols.add_child(left_panel)

	var left_vb: VBoxContainer = VBoxContainer.new()
	left_vb.add_theme_constant_override("separation", 6)
	left_panel.add_child(left_vb)
	left_vb.add_child(UITheme.make_label("我方可用兵力池（未编入士兵留守预备）", 13, UITheme.TEXT_MAIN))

	var pool_scroll: ScrollContainer = ScrollContainer.new()
	pool_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	pool_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left_vb.add_child(pool_scroll)
	_pool_scroll = pool_scroll
	_pool_vbox = VBoxContainer.new()
	_pool_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_pool_vbox.add_theme_constant_override("separation", 4)
	pool_scroll.add_child(_pool_vbox)

	# Right Column: Tactical Squad Slots 1..6
	var right_panel: PanelContainer = PanelContainer.new()
	right_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_panel.size_flags_stretch_ratio = 1.45
	right_panel.add_theme_stylebox_override("panel", UITheme.make_card_style(UITheme.BG_PANEL, UITheme.GOLD.darkened(0.22), 2, 10.0, 8.0))
	cols.add_child(right_panel)

	var right_vb: VBoxContainer = VBoxContainer.new()
	right_vb.add_theme_constant_override("separation", 6)
	right_panel.add_child(right_vb)
	_lbl_groups_header = UITheme.make_label("出战战术编组（上限 %d 队）" % _max_squads, 13, UITheme.GOLD)
	right_vb.add_child(_lbl_groups_header)

	var grp_scroll: ScrollContainer = ScrollContainer.new()
	grp_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	grp_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_vb.add_child(grp_scroll)
	_groups_scroll = grp_scroll
	_groups_vbox = VBoxContainer.new()
	_groups_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_groups_vbox.add_theme_constant_override("separation", 4)
	grp_scroll.add_child(_groups_vbox)

	# --- Retreat Info, Battle-Size Selector & Action Footer ---
	var foot_sep: ColorRect = ColorRect.new()
	foot_sep.custom_minimum_size = Vector2(0.0, 1.0)
	foot_sep.color = Color(0.62, 0.50, 0.32, 0.35)
	main_vb.add_child(foot_sep)

	_bsize_bar = HBoxContainer.new()
	_bsize_bar.alignment = BoxContainer.ALIGNMENT_CENTER
	_bsize_bar.add_theme_constant_override("separation", 10)
	main_vb.add_child(_bsize_bar)

	var bsize_pill: PanelContainer = PanelContainer.new()
	bsize_pill.add_theme_stylebox_override("panel", UITheme.make_pill_style(Color(0.10, 0.088, 0.072, 0.90), UITheme.BORDER_MUTED, 10.0, 3.0))
	_bsize_bar.add_child(bsize_pill)

	var bsize_hb: HBoxContainer = HBoxContainer.new()
	bsize_hb.add_theme_constant_override("separation", 5)
	bsize_pill.add_child(bsize_hb)
	bsize_hb.add_child(UITheme.make_label("同屏规模", 11, UITheme.TEXT_DIM))
	_battle_size_buttons.clear()
	for preset: int in GameSession.BATTLE_SIZE_PRESETS:
		var btn_p: Button = UITheme.make_button("%d" % preset, Vector2(46.0, 22.0), 11)
		btn_p.tooltip_text = "战场最大同屏 %d 人，超出部分分波增援" % preset
		btn_p.pressed.connect(func() -> void:
			GameSettings.set_battle_size_limit(preset, get_tree())
			if _campaign != null:
				_campaign.set_battle_size_limit(GameSettings.battle_size_limit)
			_refresh()
		)
		bsize_hb.add_child(btn_p)
		_battle_size_buttons[preset] = btn_p

	_lbl_reinforcement_tag = UITheme.make_label("超同屏上限 · 其余自动分波增援", 12, UITheme.GOLD)
	_lbl_reinforcement_tag.visible = false
	_bsize_bar.add_child(_lbl_reinforcement_tag)

	_lbl_retreat_info = UITheme.make_label("", 12, UITheme.TEXT_DIM)
	_lbl_retreat_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	main_vb.add_child(_lbl_retreat_info)

	var footer: HBoxContainer = HBoxContainer.new()
	footer.alignment = BoxContainer.ALIGNMENT_CENTER
	footer.add_theme_constant_override("separation", 12)
	main_vb.add_child(footer)

	_btn_retreat = UITheme.make_button("尝试撤退", Vector2(126.0, 38.0), 12)
	_btn_retreat.pressed.connect(func() -> void:
		if _overworld_battle != null:
			visible = false
			join_decline_requested.emit(_overworld_battle.id)
		elif not _siege_id.is_empty():
			close_modal()
		elif _bandit != null:
			retreat_requested.emit(_bandit.id)
	)
	footer.add_child(_btn_retreat)

	_btn_rearguard = UITheme.make_button("留下断后撤离", Vector2(154.0, 38.0), 12)
	_btn_rearguard.add_theme_color_override("font_color", Color(0.98, 0.62, 0.48))
	_btn_rearguard.visible = false
	_btn_rearguard.pressed.connect(func() -> void:
		if _bandit != null:
			rearguard_requested.emit(_bandit.id)
	)
	footer.add_child(_btn_rearguard)

	_btn_toggle_detail = UITheme.make_button("调整编组…", Vector2(114.0, 38.0), 12)
	_btn_toggle_detail.pressed.connect(func() -> void: _set_detail_open(not _detail_open))
	_btn_toggle_detail.set_meta("anchor_id", "encounter.adjust_groups")
	footer.add_child(_btn_toggle_detail)

	_btn_auto = UITheme.make_button("自动结算", Vector2(138.0, 38.0), 12)
	_btn_auto.tooltip_text = "坐镇指挥 · 立即自动结算本场战斗"
	_btn_auto.pressed.connect(func() -> void:
		if not _groups.is_empty() or not _deployed_hero_ids.is_empty():
			if _overworld_battle != null:
				join_auto_requested.emit(_overworld_battle.id, _groups.duplicate(true), _deployed_hero_ids.duplicate(), _commander_hero_id)
			elif not _siege_id.is_empty():
				siege_auto_requested.emit(_siege_id, _groups.duplicate(true), _deployed_hero_ids.duplicate(), _commander_hero_id)
			elif _bandit != null:
				auto_resolve_requested.emit(_bandit.id, _groups.duplicate(true), _deployed_hero_ids.duplicate(), _commander_hero_id)
	)
	_btn_auto.set_meta("anchor_id", "encounter.auto_resolve")
	footer.add_child(_btn_auto)

	_btn_fight = UITheme.make_button("亲自指挥", Vector2(236.0, 44.0), 15)
	UITheme.apply_button_plaque(_btn_fight, Color(0.56, 0.36, 0.14, 1.0))
	_btn_fight.add_theme_color_override("font_color", UITheme.GOLD)
	_btn_fight.pressed.connect(func() -> void:
		if not _groups.is_empty() or not _deployed_hero_ids.is_empty():
			if _overworld_battle != null:
				join_fight_requested.emit(_overworld_battle.id, _groups.duplicate(true), _deployed_hero_ids.duplicate(), _commander_hero_id)
			elif not _siege_id.is_empty():
				siege_fight_requested.emit(_siege_id, _groups.duplicate(true), _deployed_hero_ids.duplicate(), _commander_hero_id)
			elif _bandit != null:
				fight_requested.emit(_bandit.id, _groups.duplicate(true), _deployed_hero_ids.duplicate(), _commander_hero_id)
	)
	_btn_fight.set_meta("anchor_id", "encounter.fight")
	footer.add_child(_btn_fight)


func _faction_color(fid: String, fallback: Color) -> Color:
	if _campaign == null or fid.is_empty():
		return fallback
	var fdef: Dictionary = _campaign.registry.get_faction(fid)
	if fdef.is_empty():
		return fallback
	return Color.from_string(String(fdef.get("primary_color", "")), fallback)


func _refresh() -> void:
	if _campaign == null or _campaign.player == null:
		return
	if _bandit == null and _overworld_battle == null and _siege_id.is_empty():
		return
	var p: CampaignParty = _campaign.player
	var reg: DataRegistry = _campaign.registry
	var saved_pool_v: int = _pool_scroll.scroll_vertical if _pool_scroll != null else 0
	var saved_grp_v: int = _groups_scroll.scroll_vertical if _groups_scroll != null else 0

	_groups = p.validate_battle_groups(_groups, reg, _max_squads)
	if _groups.is_empty():
		_selected_group_idx = -1
	else:
		_selected_group_idx = clampi(_selected_group_idx, 0, _groups.size() - 1)
	var h_val: Dictionary = p.validate_deployed_heroes(_deployed_hero_ids, _commander_hero_id, _max_heroes)
	_deployed_hero_ids = (h_val["hero_ids"] as Array[String]).duplicate()
	_commander_hero_id = String(h_val.get("commander_id", ""))

	var our_col: Color = _faction_color(_campaign.diplomacy.player_liege if not _campaign.diplomacy.player_liege.is_empty() else p.faction_id, Color(0.46, 0.62, 0.36))
	if not p.color_hex.is_empty():
		var norm_hex: String = BattleSetup.normalize_color_hex(p.color_hex)
		if not norm_hex.is_empty():
			our_col = Color.from_string(norm_hex, our_col)
	var enemy_col: Color = Color(0.72, 0.30, 0.24)
	if BattleSetup.color_perceptual_distance(our_col, enemy_col) < BattleSetup.COLOR_CONTRAST_THRESHOLD:
		enemy_col = Color(0.82, 0.56, 0.20) if our_col.r > our_col.b else Color(0.78, 0.28, 0.24)
	_our_accent_bar.color = our_col
	if _our_card_style != null:
		_our_card_style.top_trim_color = our_col
	_our_icon.tint = our_col.lightened(0.25)
	_lbl_our_name.text = p.name_zh

	var deployed_str: float = _compute_groups_strength(_groups, reg) + _compute_heroes_strength(_deployed_hero_ids, p)
	var defense: CampaignSettlement = null
	if _bandit != null:
		defense = _campaign.village_raids.defense_village(_campaign, _bandit.id)
	var ally_total_count: int = 0
	var enemy_total_count: int = 0

	if _overworld_battle != null:
		_lbl_title.text = "加入会战 · %s" % _overworld_battle.label_zh
		_btn_retreat.text = "放弃介入"
		_btn_auto.text = "坐镇助战 · 自动结算"
		_btn_fight.text = "亲自助战"

		var j_info: Dictionary = _campaign.get_join_side_info(_overworld_battle)
		var my_side: String = String(j_info.get("side", ""))
		var needs_choice: bool = bool(j_info.get("needs_choice", false))
		_join_blocked_reason = "" if bool(j_info.get("can_join", true)) else String(j_info.get("reason", "无法介入"))
		if my_side.is_empty() and (_campaign.join_side_override == "a" or _campaign.join_side_override == "b"):
			my_side = _campaign.join_side_override
		_side_choice_box.visible = needs_choice
		_side_choice_panel.visible = needs_choice
		if needs_choice:
			_btn_side_a.text = "助 %s" % String(j_info.get("label_a", "A 方")).left(16)
			_btn_side_b.text = "助 %s" % String(j_info.get("label_b", "B 方")).left(16)
			_btn_side_a.button_pressed = my_side == "a"
			_btn_side_b.button_pressed = my_side == "b"
			UITheme.apply_tab_style(_btn_side_a, my_side == "a", UITheme.GOLD, 12.0, 4.0)
			UITheme.apply_tab_style(_btn_side_b, my_side == "b", UITheme.GOLD, 12.0, 4.0)
			_lbl_side_note.text = "两国交战，选择助战一方（攻击另一方将损害关系）：" if my_side.is_empty() else "已选择助战阵营："
			if my_side.is_empty():
				_join_blocked_reason = "请先选择助战一方"
		var my_ids: Array[String] = _overworld_battle.side_b_ids if my_side == "b" else _overworld_battle.side_a_ids
		var foe_ids: Array[String] = _overworld_battle.side_a_ids if my_side == "b" else _overworld_battle.side_b_ids
		var ally_parts: PackedStringArray = PackedStringArray()
		var ally_str: float = 0.0
		for aid: String in my_ids:
			var ap: CampaignParty = _campaign.get_ai_party(aid)
			if ap == null or not ap.is_active_on_map():
				continue
			ally_str += ap.get_combat_strength(reg, _campaign.hero_rules)
			var a_n: int = ap.get_ready_troops() + ap.get_living_heroes().size()
			ally_total_count += a_n
			ally_parts.append("%s（%d 人）" % [ap.name_zh, a_n])
		_lbl_ally_intel.visible = true
		_lbl_ally_intel.text = "友军协同：%s（战力 %.0f）" % ["、".join(ally_parts), ally_str]
		if _campaign.armies.contains_members(my_ids) or _campaign.armies.contains_members(foe_ids):
			_lbl_ally_intel.text += " · 军团超额留作后备"

		var e_parts_j: PackedStringArray = PackedStringArray()
		var e_str_j: float = 0.0
		var e_total_j: int = 0
		var first_foe_fid: String = ""
		var neutral_foes: PackedStringArray = PackedStringArray()
		for bid: String in foe_ids:
			var ep: CampaignParty = _campaign.get_ai_party(bid)
			if ep != null and first_foe_fid.is_empty():
				first_foe_fid = ep.faction_id
			if ep != null and not _campaign.is_party_hostile_to_player(ep):
				var fz: String = String(_campaign.registry.get_faction(ep.faction_id).get("name_zh", ep.faction_id))
				if not neutral_foes.has(fz):
					neutral_foes.append(fz)
			if ep == null or not ep.is_active_on_map():
				continue
			e_str_j += ep.get_combat_strength(reg, _campaign.hero_rules)
			var e_n: int = ep.get_ready_troops() + ep.get_living_heroes().size()
			e_total_j += e_n
			e_parts_j.append("%s（%d 人）" % [ep.name_zh, e_n])
		enemy_total_count = e_total_j
		enemy_col = _faction_color(first_foe_fid, enemy_col)
		_lbl_enemy_name.text = "敌对联军（%d 人）" % e_total_j
		var combined_str: float = deployed_str + ally_str
		_set_odds(combined_str, e_str_j, "我方 %.0f + 友军 %.0f" % [deployed_str, ally_str], our_col, enemy_col)
		_lbl_enemy_intel.text = "敌军：%s" % "、".join(e_parts_j)
		if not neutral_foes.is_empty():
			_lbl_enemy_intel.text += "\n⚠ 与%s并无战事：参战将使关系 -%d" % ["、".join(neutral_foes), int(_campaign.diplomacy.cfg("player_hostility").get("attack_neutral_relation_penalty", 25))]
		if not _join_blocked_reason.is_empty() and not needs_choice:
			_lbl_enemy_intel.text += "\n%s" % _join_blocked_reason
		_btn_retreat.disabled = false
		_btn_rearguard.visible = false
		_lbl_retreat_info.visible = false
	elif not _siege_id.is_empty():
		var preview: Dictionary = _campaign.sieges.get_assault_preview(_campaign, _siege_id)
		_join_blocked_reason = "" if bool(preview.get("ok", false)) else String(preview.get("reason_zh", "无法发起总攻"))
		_side_choice_box.visible = false
		_side_choice_panel.visible = false
		var ally_count: int = int(preview.get("ally_count", 0))
		var ally_strength: float = float(preview.get("ally_strength", 0.0))
		ally_total_count = ally_count
		enemy_total_count = int(preview.get("defender_count", 0)) + int(preview.get("reserve_count", 0))
		_lbl_ally_intel.visible = ally_count > 0
		_lbl_ally_intel.text = "友军 %d 人已到营，可协同攻城；超额编组留作后备。" % ally_count
		var s_name_zh: String = String(preview.get("settlement_name_zh", "围城据点"))
		_lbl_title.text = "攻城总攻 · %s" % s_name_zh
		_lbl_enemy_name.text = "%s 守军" % s_name_zh
		_btn_retreat.text = "返回围城营地"
		_btn_retreat.disabled = false
		_btn_rearguard.visible = false
		_btn_auto.text = "坐镇攻城 · 自动结算"
		_btn_fight.text = "亲自攻城"
		var ally_label: String = " + 友军 %.0f" % ally_strength if ally_count > 0 else ""
		_set_odds(deployed_str + ally_strength, float(preview.get("defender_strength", 0.0)), "我方出战 %.0f%s" % [deployed_str, ally_label], our_col, enemy_col)
		_lbl_enemy_intel.text = String(preview.get("defender_intel_zh", ""))
		if int(preview.get("reserve_count", 0)) > 0:
			_lbl_enemy_intel.text += "   ·   超员守军分波增援"
		_lbl_terrain_intel.text = String(preview.get("terrain_zh", ""))
		_lbl_retreat_info.visible = true
		_lbl_retreat_info.text = "自动结算时，守军占据城墙优势。" if _join_blocked_reason.is_empty() else _join_blocked_reason
	else:
		_join_blocked_reason = ""
		_side_choice_box.visible = false
		_side_choice_panel.visible = false
		_lbl_ally_intel.visible = false
		var enemy_sup: Array[CampaignParty] = []
		var b_army_m: Dictionary = _campaign.armies.army_for_party(_bandit.id)
		var same_as_p_army_m: bool = (not b_army_m.is_empty()) and b_army_m == _campaign.armies.get_player_army(_campaign)
		if _bandit.kind != "militia" and not same_as_p_army_m:
			enemy_sup = _campaign.armies.nearby_battle_allies(_campaign, _bandit, [p], _bandit.pos)
		var foes_for_escort: Array[CampaignParty] = [_bandit]
		foes_for_escort.append_array(enemy_sup)
		var escort: Array[CampaignParty] = _campaign.armies.nearby_battle_allies(_campaign, p, foes_for_escort, p.pos)
		var ally_sup_str: float = 0.0
		if not escort.is_empty():
			var ally_names: PackedStringArray = PackedStringArray()
			for el: CampaignParty in escort:
				ally_total_count += el.get_ready_troops() + el.get_living_heroes().size()
				ally_sup_str += el.get_combat_strength(reg, _campaign.hero_rules)
				ally_names.append(el.name_zh)
			_lbl_ally_intel.visible = true
			_lbl_ally_intel.text = "友军驰援：%s（+%d 人，超额编组留作后备）" % ["、".join(ally_names), ally_total_count]
		_btn_auto.text = "坐镇指挥 · 自动结算"
		_btn_fight.text = "亲自指挥"

		var boss_list: Array[CampaignHero] = _bandit.get_living_heroes()
		var enemy_total_n: int = _bandit.get_total_troops() + boss_list.size()
		enemy_total_count = _bandit.get_ready_troops() + boss_list.size()
		var e_sup_str: float = 0.0
		var e_sup_names: PackedStringArray = PackedStringArray()
		for e_sup: CampaignParty in enemy_sup:
			enemy_total_count += e_sup.get_ready_troops() + e_sup.get_living_heroes().size()
			e_sup_str += e_sup.get_combat_strength(reg, _campaign.hero_rules)
			e_sup_names.append(e_sup.name_zh)
		enemy_col = _faction_color(_bandit.faction_id, enemy_col)
		_lbl_title.text = "遭遇敌军 · %s（%d 人）" % [_bandit.name_zh, enemy_total_n]
		_lbl_enemy_name.text = "%s（%d 人）" % [_bandit.name_zh, enemy_total_n]

		var e_parts: PackedStringArray = PackedStringArray()
		for bh: CampaignHero in boss_list:
			e_parts.append("★%s(Lv.%d)" % [bh.name_zh, bh.level])
		for st: Dictionary in _bandit.troops:
			var udef: Dictionary = reg.get_unit(String(st.get("unit_id", "")))
			e_parts.append("%s ×%d" % [String(udef.get("name_zh", st["unit_id"])), int(st.get("count", 0))])
		var e_str: float = _bandit.get_combat_strength(reg, _campaign.hero_rules) + e_sup_str
		var our_odds_lbl: String = ("我方 %.0f + 友军 %.0f" % [deployed_str, ally_sup_str]) if ally_sup_str > 0.01 else ("我方出战 %.0f" % deployed_str)
		_set_odds(deployed_str + ally_sup_str, e_str, our_odds_lbl, our_col, enemy_col)
		_refresh_retreat_state()
		var pris_n: int = _bandit.get_total_prisoners()
		var pris_tag: String = ("  |  押俘 %d 人（战胜可解救）" % pris_n) if pris_n > 0 else ""
		var cargo_preview: String = _campaign.format_party_inventory_preview(_bandit, 3)
		var cargo_tag: String = ("  |  携带：%s" % cargo_preview) if not cargo_preview.is_empty() else ""
		var e_sup_tag: String = ("\n附近增援：%s" % "、".join(e_sup_names)) if not e_sup_names.is_empty() else ""
		_lbl_enemy_intel.text = "构成：%s%s%s%s" % ["、".join(e_parts), pris_tag, cargo_tag, e_sup_tag]
		if _bandit.kind == "lord" or _bandit.kind == "caravan":
			var fdef_e: Dictionary = reg.get_faction(_bandit.faction_id)
			var stance: String = "敌对" if _campaign.is_party_hostile_to_player(_bandit) else "中立"
			var fn_e: String = String(fdef_e.get("name_zh", _bandit.faction_id))
			_lbl_title.text = "遭遇 %s · %s（%d 人）" % [fn_e, _bandit.name_zh, enemy_total_n]
			_lbl_enemy_name.text = "%s · %s（%d 人）" % [fn_e, _bandit.name_zh, enemy_total_n]
			if stance == "中立":
				_lbl_enemy_intel.text += "\n⚠ 强行攻击中立方：%s关系 -%d，可能被视为敌人。" % [
					fn_e, int(_campaign.diplomacy.cfg("player_hostility").get("attack_neutral_relation_penalty", 25))
				]
			elif _bandit.kind == "lord" and (_campaign.diplomacy.has_fief_rights() or (_campaign.diplomacy.player_status == "mercenary" and _campaign.diplomacy.is_at_war(_campaign.diplomacy.player_liege, _bandit.faction_id))):
				_lbl_enemy_intel.text += "\n★ 击败领主有机会将其俘虏（索取赎金或释放换取好感）"
		elif _bandit.kind == "militia":
			_lbl_title.text = "劫掠村庄 · %s（%d 人）" % [_bandit.name_zh, enemy_total_n]
			_btn_retreat.text = "放弃劫掠"

		if defense != null:
			_lbl_title.text = "驰援 %s · 击退 %s" % [defense.name_zh, _bandit.name_zh]
			_lbl_ally_intel.visible = true
			var militia: CampaignParty = _campaign.build_village_militia(defense)
			ally_total_count += militia.get_ready_troops()
			var militia_strength: float = militia.get_combat_strength(reg, _campaign.hero_rules)
			_lbl_ally_intel.text = "%d 名村中民兵共同守卫村心。" % militia.get_ready_troops()
			_set_odds(deployed_str + militia_strength, e_str, "我方 %.0f + 民兵 %.0f" % [deployed_str, militia_strength], our_col, enemy_col)
			_btn_auto.text = "坐镇守村 · 自动结算"
			_btn_fight.text = "亲自守村"
			_lbl_retreat_info.visible = true
			_lbl_retreat_info.text = "放弃驰援后，村民将独自抵挡。"
			_btn_retreat.text = "放弃驰援"
			_btn_retreat.disabled = false
			_btn_rearguard.visible = false

	_enemy_accent_bar.color = enemy_col
	if _enemy_card_style != null:
		_enemy_card_style.top_trim_color = enemy_col
	_enemy_icon.tint = enemy_col.lightened(0.25)

	if _lbl_groups_header != null:
		var hk_start: int = _deployed_hero_ids.size() + 1
		var hk_end: int = _deployed_hero_ids.size() + _max_squads
		_lbl_groups_header.text = "出战战术编组（[%d]~[%d] · 上限 %d 队 · 点选编组后从左侧「+并入」混编）" % [hk_start, hk_end, _max_squads]

	if _lbl_heroes_header != null:
		var ai_info: Dictionary = _campaign.get_commander_ai_takeover_info(_commander_hero_id, true)
		var ai_summary: String = String(ai_info.get("summary_zh", ""))
		_lbl_heroes_header.text = "将领出战位（%d/%d 人 · [1]~[%d]）  |  %s" % [
			_deployed_hero_ids.size(), _max_heroes, maxi(1, _deployed_hero_ids.size()), ai_summary
		]
	if _heroes_hbox != null:
		for ch: Node in _heroes_hbox.get_children():
			_heroes_hbox.remove_child(ch)
			ch.queue_free()
		var living_h: Array[CampaignHero] = p.get_living_heroes()
		if living_h.is_empty():
			_heroes_hbox.add_child(UITheme.make_label("当前无可用英雄。", 12, UITheme.TEXT_DIM))
		else:
			for h: CampaignHero in living_h:
				_add_hero_deploy_card(h)

	if defense != null:
		var template: Dictionary = SiegeLayout.get_template(defense.battle_template)
		_lbl_terrain_intel.text = "%s · 守住村道与中心据点" % String(template.get("name_zh", "村庄战场"))
	elif _siege_id.is_empty():
		var feat: Dictionary = _campaign.get_encounter_terrain_preview(_overworld_battle.pos if _overworld_battle != null else null)
		var biome_zh: String = _biome_label_zh(String(feat.get("biome", "temperate")))
		_lbl_terrain_intel.text = "%s · 起伏 %.0f%% · 林木 %.0f%% · %s" % [
			biome_zh,
			float(feat.get("ruggedness", 0.5)) * 100.0,
			float(feat.get("forest_density", 0.4)) * 100.0,
			"河谷渡口" if bool(feat.get("has_river", false)) else "开阔地形",
		]

	# Compute assigned counts per unit_id
	var assigned: Dictionary = {}
	var deployed_total: int = 0
	for g: Dictionary in _groups:
		for m: Dictionary in CampaignParty.get_group_members(g):
			var m_uid: String = String(m["unit_id"])
			var m_cnt: int = int(m["count"])
			assigned[m_uid] = int(assigned.get(m_uid, 0)) + m_cnt
			deployed_total += m_cnt

	var total_ready: int = p.get_ready_troops()
	var reserve_n: int = maxi(0, total_ready - deployed_total)
	if deployed_total == 0 and _deployed_hero_ids.is_empty():
		if not p.has_combat_capable_forces():
			_lbl_deploy_summary.text = "⚠ 已无可战士兵且将领均在重伤休养，请先突围回城休整"
		else:
			_lbl_deploy_summary.text = "出战：英雄 0 名 · 0 队 0 人（请配置可战单位或撤退）"
		_lbl_deploy_summary.add_theme_color_override("font_color", UITheme.ACCENT_BAD)
	else:
		var reserve_txt: String = (" · ⚠留守 %d人" % reserve_n) if reserve_n > 0 else " · 全员上阵"
		_lbl_deploy_summary.text = "出战：英雄 %d 名 · %d 队 %d 人%s" % [
			_deployed_hero_ids.size(), _groups.size(), deployed_total, reserve_txt
		]
		_lbl_deploy_summary.add_theme_color_override("font_color", Color(0.98, 0.74, 0.34) if reserve_n > 0 else UITheme.GOLD)

	var cur_bsize: int = GameSession.get_battle_size_limit()
	for preset_k: Variant in _battle_size_buttons:
		var preset_v: int = int(preset_k)
		var btn_p: Button = _battle_size_buttons[preset_k] as Button
		UITheme.apply_tab_style(btn_p, preset_v == cur_bsize, UITheme.GOLD, 6.0, 2.0)
	var total_participating: int = deployed_total + _deployed_hero_ids.size() + ally_total_count + enemy_total_count
	var over_cap: bool = total_participating > cur_bsize
	if _lbl_reinforcement_tag != null:
		_lbl_reinforcement_tag.visible = over_cap
		if over_cap:
			_lbl_reinforcement_tag.text = "★ 总参战 %d 人 · 超同屏上限，其余自动分波增援" % total_participating
	_sync_compact_section_visibility(over_cap)
	if not _detail_open and _modal_panel != null:
		_modal_panel.reset_size()

	var can_start: bool = (not _groups.is_empty() or not _deployed_hero_ids.is_empty()) and _join_blocked_reason.is_empty()
	_btn_fight.disabled = not can_start
	_btn_auto.disabled = not can_start

	for ch: Node in _pool_vbox.get_children():
		_pool_vbox.remove_child(ch)
		ch.queue_free()
	for ch: Node in _groups_vbox.get_children():
		_groups_vbox.remove_child(ch)
		ch.queue_free()

	# Populate Left Pool
	var has_any_ready: bool = false
	for st: Dictionary in p.troops:
		var uid: String = String(st.get("unit_id", ""))
		var ready: int = maxi(0, int(st.get("count", 0)) - int(st.get("wounded", 0)))
		if ready <= 0:
			continue
		has_any_ready = true
		var used: int = int(assigned.get(uid, 0))
		var free_n: int = maxi(0, ready - used)
		_add_pool_row(uid, ready, free_n, int(st.get("wounded", 0)))

	if not has_any_ready:
		var no_troops_msg: String = "⚠ 已无可战士兵且将领均在重伤休养，无法开战。请先「丢弃辎重突围」回城休养。" if p.get_ready_heroes().is_empty() else "⚠ 当前没有可战士兵。可先突围回城休养，或由健康将领迎战。"
		_pool_vbox.add_child(UITheme.make_label(no_troops_msg, 12, Color(0.98, 0.48, 0.36)))

	# Populate Right Configured Squads
	if _groups.is_empty():
		_groups_vbox.add_child(UITheme.make_label("尚未配置出战编组：请从左侧点击「+新建组」、或点击上方「按兵种混编」/「智能自动编组」。", 12, UITheme.TEXT_DIM))
	else:
		for i: int in range(_groups.size()):
			var g: Dictionary = _groups[i]
			_add_group_row(i, g, assigned)

	if _pool_scroll != null:
		_pool_scroll.set_deferred("scroll_vertical", saved_pool_v)
	if _groups_scroll != null:
		_groups_scroll.set_deferred("scroll_vertical", saved_grp_v)


func _set_odds(ours: float, theirs: float, ours_label: String, our_col: Color = Color(0.46, 0.62, 0.36), enemy_col: Color = Color(0.68, 0.28, 0.22)) -> void:
	var total: float = maxf(1.0, ours + theirs)
	_odds_ours.size_flags_stretch_ratio = maxf(0.04, ours / total)
	_odds_theirs.size_flags_stretch_ratio = maxf(0.04, theirs / total)
	_odds_ours.color = our_col.lightened(0.08)
	_odds_theirs.color = enemy_col.lightened(0.08)
	_lbl_odds_ours.text = ours_label
	_lbl_odds_theirs.text = "敌军战力 %.0f" % theirs
	var pct_ours: int = int(round((ours / total) * 100.0))
	_lbl_odds_ratio.text = "战力比  %d%% : %d%%" % [pct_ours, 100 - pct_ours]
	var verdict: String = "我方占优"
	var col: Color = UITheme.ACCENT_GOOD
	if ours < theirs * 0.85:
		verdict = "敌方占优"
		col = UITheme.ACCENT_BAD
	elif ours < theirs * 1.2:
		verdict = "势均力敌"
		col = UITheme.GOLD
	_lbl_odds_verdict.text = verdict
	_lbl_odds_verdict.add_theme_color_override("font_color", col)


func _refresh_retreat_state() -> void:
	var pv: Dictionary = _campaign.get_retreat_preview(_bandit.id)
	var rg_n: int = int(pv.get("rearguard_n", 0))
	_lbl_retreat_info.visible = true
	_btn_rearguard.visible = false
	_btn_retreat.disabled = false
	_lbl_retreat_info.remove_theme_color_override("font_color")
	if bool(pv.get("caught", false)):
		_btn_retreat.text = "撤退失败"
		_btn_retreat.disabled = true
		_btn_rearguard.visible = bool(pv.get("can_rearguard", false))
		_btn_rearguard.text = "留下 %d 人断后撤离" % rg_n
		_lbl_retreat_info.text = "敌军已咬住后队：只能迎战，或留下 %d 名最廉价的士兵断后（会被俘）换主力脱身。" % rg_n
		_lbl_retreat_info.add_theme_color_override("font_color", Color(0.98, 0.56, 0.42))
	elif bool(pv.get("helpless", false)):
		_btn_retreat.text = "丢弃辎重突围"
		_lbl_retreat_info.text = "战团已无可战之兵：突围必定成功，但会丢下部分金币与物资。"
	elif not bool(pv.get("pursuit", true)):
		_btn_retreat.text = "撤退（敌不敢追）"
		_lbl_retreat_info.text = "敌军自知不敌，不会追击。"
	else:
		var pct: int = int(round(float(pv.get("chance", 0.5)) * 100.0))
		_btn_retreat.text = "尝试撤退（%d%%）" % pct
		_lbl_retreat_info.text = "撤退成功率 %d%%（%s；林地有利脱身）。失败会被追上，只能迎战或留下断后部队。" % [
			pct, "我军更快" if bool(pv.get("faster", false)) else "敌军更快，即使成功也要舍弃辎重"
		]


func _add_pool_row(uid: String, ready: int, free_n: int, wounded: int) -> void:
	var udef: Dictionary = _campaign.registry.get_unit(uid)
	var role_zh: String = String(UITheme.ROLE_LABELS_ZH.get(String(udef.get("role", "")), "步兵"))
	var row: PanelContainer = PanelContainer.new()
	row.add_theme_stylebox_override("panel", UITheme.make_card_style(UITheme.BG_ROW, UITheme.BORDER_MUTED, 1, 9.0, 5.0))
	_pool_vbox.add_child(row)

	var hb: HBoxContainer = HBoxContainer.new()
	hb.add_theme_constant_override("separation", 8)
	row.add_child(hb)

	var thumb: TextureRect = TextureRect.new()
	thumb.custom_minimum_size = Vector2(34.0, 34.0)
	thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	if _unit_textures.has(uid):
		thumb.texture = _unit_textures[uid] as Texture2D
	hb.add_child(thumb)

	var vb: VBoxContainer = VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override("separation", 1)
	hb.add_child(vb)
	vb.add_child(UITheme.make_label("T%d %s [%s]" % [int(udef.get("tier", 1)), String(udef.get("name_zh", uid)), role_zh], 12, UITheme.TEXT_MAIN))
	vb.add_child(UITheme.make_label(
		"未分配 %d / 可战 %d%s" % [free_n, ready, ("（伤 %d）" % wounded) if wounded > 0 else ""],
		11, Color(0.62, 0.92, 0.60) if free_n > 0 else UITheme.TEXT_DIM
	))

	var at_cap: bool = _groups.size() >= _max_squads
	var btn_new: Button = UITheme.make_button("+新建组", Vector2(68.0, 28.0), 11)
	btn_new.disabled = (free_n <= 0 or at_cap)
	btn_new.pressed.connect(func() -> void:
		_add_new_squad(uid, free_n)
	)
	hb.add_child(btn_new)

	if free_n >= 2:
		var btn_half: Button = UITheme.make_button("+拆半", Vector2(52.0, 28.0), 11)
		btn_half.disabled = at_cap
		btn_half.pressed.connect(func() -> void:
			_add_new_squad(uid, maxi(1, free_n / 2))
		)
		hb.add_child(btn_half)

	if not _groups.is_empty() and free_n > 0:
		var tgt_idx: int = clampi(_selected_group_idx, 0, _groups.size() - 1)
		var tgt_hk: int = _deployed_hero_ids.size() + tgt_idx + 1
		var hk_tag: String = "[%d]" % tgt_hk if tgt_hk <= 9 else "#%d" % tgt_hk
		var btn_merge: Button = UITheme.make_button("+并入%s" % hk_tag, Vector2(68.0, 28.0), 11)
		btn_merge.tooltip_text = "将剩余 %d 名 %s 并入当前选中的 %s 队（支持不同兵种自由混编）" % [
			free_n, String(udef.get("name_zh", uid)), hk_tag
		]
		btn_merge.add_theme_color_override("font_color", UITheme.GOLD)
		btn_merge.pressed.connect(func() -> void:
			_add_unit_to_group(tgt_idx, uid, free_n)
		)
		hb.add_child(btn_merge)


func _add_group_row(idx: int, g: Dictionary, assigned: Dictionary) -> void:
	var uid: String = String(g["unit_id"])
	var cnt: int = int(g["count"])
	var form_id: String = String(g.get("formation_id", "line"))
	var udef: Dictionary = _campaign.registry.get_unit(uid)
	var members: Array[Dictionary] = CampaignParty.get_group_members(g)
	var is_mixed: bool = members.size() >= 2
	var is_sel: bool = (idx == _selected_group_idx)

	var row: PanelContainer = PanelContainer.new()
	var bg_col: Color = Color(0.22, 0.180, 0.125, 0.96) if is_sel else UITheme.BG_ROW
	var acc_col: Color = UITheme.GOLD if is_sel else Color(0.0, 0.0, 0.0, 0.0)
	row.add_theme_stylebox_override("panel", UITheme.make_card_style(bg_col, UITheme.GOLD if is_sel else UITheme.BORDER_MUTED, 1, 9.0, 5.0, acc_col, 4.0))
	row.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton:
			var mb: InputEventMouseButton = ev as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed and _selected_group_idx != idx:
				_selected_group_idx = idx
				_refresh()
	)
	_groups_vbox.add_child(row)

	var outer_vb: VBoxContainer = VBoxContainer.new()
	outer_vb.add_theme_constant_override("separation", 4)
	row.add_child(outer_vb)

	var hb: HBoxContainer = HBoxContainer.new()
	hb.add_theme_constant_override("separation", 6)
	outer_vb.add_child(hb)

	var hk_num: int = _deployed_hero_ids.size() + idx + 1
	var hk_text: String = ("[%d]" % hk_num) if hk_num <= 9 else ("#%d" % hk_num)
	var btn_sel: Button = UITheme.make_button(hk_text, Vector2(36.0, 26.0), 12)
	btn_sel.add_theme_color_override("font_color", UITheme.GOLD if is_sel else (UITheme.TEXT_MAIN if hk_num <= 9 else UITheme.TEXT_DIM))
	btn_sel.tooltip_text = "点选为并入目标编组（左侧点「+并入%s」即可把其他兵种混编入本队）" % hk_text
	btn_sel.pressed.connect(func() -> void:
		_selected_group_idx = idx
		_refresh()
	)
	hb.add_child(btn_sel)

	var thumb: TextureRect = TextureRect.new()
	thumb.custom_minimum_size = Vector2(34.0, 34.0)
	thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	if _unit_textures.has(uid):
		thumb.texture = _unit_textures[uid] as Texture2D
	hb.add_child(thumb)

	var title_txt: String = ("%s 等混编 (%d种·%d人)" % [String(udef.get("name_zh", uid)), members.size(), cnt]) if is_mixed else String(udef.get("name_zh", uid))
	var name_lbl: Label = UITheme.make_label(title_txt, 13, Color(0.86, 0.94, 0.78) if is_mixed else UITheme.TEXT_MAIN)
	name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_lbl.clip_text = true
	name_lbl.tooltip_text = title_txt
	hb.add_child(name_lbl)

	if not is_mixed:
		var ready_u: int = _campaign.player.get_ready_count_for(uid)
		var free_for_unit: int = maxi(0, ready_u - int(assigned.get(uid, 0)))
		var btn_m5: Button = UITheme.make_button("-5", Vector2(30.0, 26.0), 11)
		btn_m5.disabled = (cnt <= 1)
		btn_m5.pressed.connect(func() -> void: _adjust_member_count(idx, uid, -5))
		hb.add_child(btn_m5)

		var btn_m1: Button = UITheme.make_button("-", Vector2(26.0, 26.0), 12)
		btn_m1.disabled = (cnt <= 1)
		btn_m1.pressed.connect(func() -> void: _adjust_member_count(idx, uid, -1))
		hb.add_child(btn_m1)

		var cnt_lbl: Label = UITheme.make_label("%d人" % cnt, 12, UITheme.TEXT_MAIN)
		cnt_lbl.custom_minimum_size = Vector2(42.0, 0.0)
		cnt_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		hb.add_child(cnt_lbl)

		var btn_p1: Button = UITheme.make_button("+", Vector2(26.0, 26.0), 12)
		btn_p1.disabled = (free_for_unit <= 0)
		btn_p1.pressed.connect(func() -> void: _adjust_member_count(idx, uid, 1))
		hb.add_child(btn_p1)

		var btn_p5: Button = UITheme.make_button("+5", Vector2(30.0, 26.0), 11)
		btn_p5.disabled = (free_for_unit <= 0)
		btn_p5.pressed.connect(func() -> void: _adjust_member_count(idx, uid, 5))
		hb.add_child(btn_p5)

	var opt_form: OptionButton = OptionButton.new()
	opt_form.custom_minimum_size = Vector2(72.0, 26.0)
	opt_form.focus_mode = Control.FOCUS_NONE
	opt_form.add_theme_font_size_override("font_size", 12)
	var sel_idx: int = 0
	for fi: int in range(FORMATION_OPTS.size()):
		opt_form.add_item(String(FORMATION_OPTS[fi][1]))
		if String(FORMATION_OPTS[fi][0]) == form_id:
			sel_idx = fi
	opt_form.selected = sel_idx
	opt_form.item_selected.connect(func(new_i: int) -> void:
		if idx < _groups.size() and new_i >= 0 and new_i < FORMATION_OPTS.size():
			_groups[idx]["formation_id"] = String(FORMATION_OPTS[new_i][0])
	)
	hb.add_child(opt_form)

	if idx > 0:
		var btn_merge_up: Button = UITheme.make_button("并↑", Vector2(36.0, 26.0), 11)
		btn_merge_up.tooltip_text = "将本组合并入上一组，组成多兵种混编方阵"
		btn_merge_up.add_theme_color_override("font_color", Color(0.76, 0.92, 0.72))
		btn_merge_up.pressed.connect(func() -> void: _merge_group_into(idx - 1, idx))
		hb.add_child(btn_merge_up)

	var btn_split: Button = UITheme.make_button("拆出" if is_mixed else "拆分", Vector2(44.0, 26.0), 11)
	btn_split.tooltip_text = "将最后一种兵种拆出为独立编组" if is_mixed else "将本组人数对半拆分为两队"
	btn_split.disabled = ((not is_mixed and cnt < 2) or _groups.size() >= _max_squads)
	btn_split.pressed.connect(func() -> void: _split_group(idx))
	hb.add_child(btn_split)

	var btn_up: Button = UITheme.make_button("↑", Vector2(24.0, 26.0), 11)
	btn_up.disabled = (idx == 0)
	btn_up.pressed.connect(func() -> void:
		if idx > 0:
			var tmp: Dictionary = _groups[idx - 1]
			_groups[idx - 1] = _groups[idx]
			_groups[idx] = tmp
			if _selected_group_idx == idx:
				_selected_group_idx = idx - 1
			elif _selected_group_idx == idx - 1:
				_selected_group_idx = idx
			_refresh()
	)
	hb.add_child(btn_up)

	var btn_dn: Button = UITheme.make_button("↓", Vector2(24.0, 26.0), 11)
	btn_dn.disabled = (idx >= _groups.size() - 1)
	btn_dn.pressed.connect(func() -> void:
		if idx < _groups.size() - 1:
			var tmp: Dictionary = _groups[idx + 1]
			_groups[idx + 1] = _groups[idx]
			_groups[idx] = tmp
			if _selected_group_idx == idx:
				_selected_group_idx = idx + 1
			elif _selected_group_idx == idx + 1:
				_selected_group_idx = idx
			_refresh()
	)
	hb.add_child(btn_dn)

	var btn_del: Button = UITheme.make_button("×", Vector2(26.0, 26.0), 12)
	btn_del.pressed.connect(func() -> void:
		_groups.remove_at(idx)
		_refresh()
	)
	hb.add_child(btn_del)

	if is_mixed:
		var sub_box: VBoxContainer = VBoxContainer.new()
		sub_box.add_theme_constant_override("separation", 3)
		outer_vb.add_child(sub_box)
		for m: Dictionary in members:
			var m_uid: String = String(m["unit_id"])
			var m_cnt: int = int(m["count"])
			var m_def: Dictionary = _campaign.registry.get_unit(m_uid)
			var m_role: String = String(UITheme.ROLE_LABELS_ZH.get(String(m_def.get("role", "")), "步兵"))
			var m_ready: int = _campaign.player.get_ready_count_for(m_uid)
			var m_free: int = maxi(0, m_ready - int(assigned.get(m_uid, 0)))

			var sub_hb: HBoxContainer = HBoxContainer.new()
			sub_hb.add_theme_constant_override("separation", 5)
			sub_box.add_child(sub_hb)

			var indent: Control = Control.new()
			indent.custom_minimum_size = Vector2(24.0, 0.0)
			sub_hb.add_child(indent)

			var m_thumb: TextureRect = TextureRect.new()
			m_thumb.custom_minimum_size = Vector2(22.0, 22.0)
			m_thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			m_thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			if _unit_textures.has(m_uid):
				m_thumb.texture = _unit_textures[m_uid] as Texture2D
			sub_hb.add_child(m_thumb)

			var m_lbl: Label = UITheme.make_label("T%d %s [%s]" % [int(m_def.get("tier", 1)), String(m_def.get("name_zh", m_uid)), m_role], 12, UITheme.TEXT_DIM.lerp(UITheme.TEXT_MAIN, 0.65))
			m_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			m_lbl.clip_text = true
			sub_hb.add_child(m_lbl)

			var bm5: Button = UITheme.make_button("-5", Vector2(28.0, 24.0), 10)
			bm5.disabled = (m_cnt <= 1)
			bm5.pressed.connect(func() -> void: _adjust_member_count(idx, m_uid, -5))
			sub_hb.add_child(bm5)

			var bm1: Button = UITheme.make_button("-", Vector2(24.0, 24.0), 11)
			bm1.disabled = (m_cnt <= 1)
			bm1.pressed.connect(func() -> void: _adjust_member_count(idx, m_uid, -1))
			sub_hb.add_child(bm1)

			var mc_lbl: Label = UITheme.make_label("%d人" % m_cnt, 12, UITheme.TEXT_MAIN)
			mc_lbl.custom_minimum_size = Vector2(38.0, 0.0)
			mc_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			sub_hb.add_child(mc_lbl)

			var bp1: Button = UITheme.make_button("+", Vector2(24.0, 24.0), 11)
			bp1.disabled = (m_free <= 0)
			bp1.pressed.connect(func() -> void: _adjust_member_count(idx, m_uid, 1))
			sub_hb.add_child(bp1)

			var bp5: Button = UITheme.make_button("+5", Vector2(28.0, 24.0), 10)
			bp5.disabled = (m_free <= 0)
			bp5.pressed.connect(func() -> void: _adjust_member_count(idx, m_uid, 5))
			sub_hb.add_child(bp5)

			var brm: Button = UITheme.make_button("×", Vector2(24.0, 24.0), 11)
			brm.tooltip_text = "将 %s 移回预备兵池" % String(m_def.get("name_zh", m_uid))
			brm.pressed.connect(func() -> void: _remove_member_from_group(idx, m_uid))
			sub_hb.add_child(brm)


func _add_new_squad(uid: String, count: int) -> void:
	if _groups.size() >= _max_squads or count <= 0:
		return
	var udef: Dictionary = _campaign.registry.get_unit(uid)
	_groups.append({
		"unit_id": uid,
		"count": count,
		"formation_id": DataRegistry.default_formation_for(udef),
		"is_commander": _groups.is_empty(),
	})
	_selected_group_idx = _groups.size() - 1
	_refresh()


func _add_unit_to_group(idx: int, uid: String, add_count: int) -> void:
	if idx < 0 or idx >= _groups.size() or add_count <= 0:
		return
	var g: Dictionary = _groups[idx]
	var members: Array[Dictionary] = CampaignParty.get_group_members(g)
	var found: bool = false
	for mi: int in range(members.size()):
		if String(members[mi]["unit_id"]) == uid:
			members[mi]["count"] = int(members[mi]["count"]) + add_count
			found = true
			break
	if not found:
		members.append({"unit_id": uid, "count": add_count})
	_write_members_to_group(g, members)
	_groups[idx] = g
	_selected_group_idx = idx
	_refresh()


func _merge_group_into(dst_idx: int, src_idx: int) -> void:
	if dst_idx < 0 or dst_idx >= _groups.size() or src_idx < 0 or src_idx >= _groups.size() or dst_idx == src_idx:
		return
	var dst_g: Dictionary = _groups[dst_idx]
	var src_g: Dictionary = _groups[src_idx]
	var members: Array[Dictionary] = CampaignParty.get_group_members(dst_g)
	for sm: Dictionary in CampaignParty.get_group_members(src_g):
		var s_uid: String = String(sm["unit_id"])
		var s_cnt: int = int(sm["count"])
		var found: bool = false
		for mi: int in range(members.size()):
			if String(members[mi]["unit_id"]) == s_uid:
				members[mi]["count"] = int(members[mi]["count"]) + s_cnt
				found = true
				break
		if not found:
			members.append({"unit_id": s_uid, "count": s_cnt})
	_write_members_to_group(dst_g, members)
	_groups[dst_idx] = dst_g
	_groups.remove_at(src_idx)
	_selected_group_idx = dst_idx if src_idx > dst_idx else maxi(0, dst_idx - 1)
	_refresh()


func _remove_member_from_group(idx: int, m_uid: String) -> void:
	if idx < 0 or idx >= _groups.size():
		return
	var g: Dictionary = _groups[idx]
	var members: Array[Dictionary] = CampaignParty.get_group_members(g)
	var next_m: Array[Dictionary] = []
	for m: Dictionary in members:
		if String(m["unit_id"]) != m_uid:
			next_m.append(m)
	if next_m.is_empty():
		_groups.remove_at(idx)
	else:
		_write_members_to_group(g, next_m)
		_groups[idx] = g
	_refresh()


func _adjust_member_count(idx: int, m_uid: String, delta: int) -> void:
	if idx < 0 or idx >= _groups.size() or _campaign == null or _campaign.player == null:
		return
	var g: Dictionary = _groups[idx]
	var members: Array[Dictionary] = CampaignParty.get_group_members(g)
	var target_mi: int = -1
	for mi: int in range(members.size()):
		if String(members[mi]["unit_id"]) == m_uid:
			target_mi = mi
			break
	if target_mi < 0:
		return
	var cur: int = int(members[target_mi]["count"])
	if delta > 0:
		var total_ready: int = _campaign.player.get_ready_count_for(m_uid)
		var total_used: int = 0
		for og: Dictionary in _groups:
			for om: Dictionary in CampaignParty.get_group_members(og):
				if String(om["unit_id"]) == m_uid:
					total_used += int(om["count"])
		var free_n: int = maxi(0, total_ready - total_used)
		delta = mini(delta, free_n)
	members[target_mi]["count"] = maxi(1, cur + delta)
	_write_members_to_group(g, members)
	_groups[idx] = g
	_refresh()


func _write_members_to_group(g: Dictionary, members: Array[Dictionary]) -> void:
	var total_c: int = 0
	var dom_uid: String = ""
	var dom_cnt: int = -1
	var dom_tier: int = -1
	for m: Dictionary in members:
		var mu: String = String(m["unit_id"])
		var mc: int = int(m["count"])
		total_c += mc
		var mt: int = int(_campaign.registry.get_unit(mu).get("tier", 1)) if _campaign != null else 1
		if mc > dom_cnt or (mc == dom_cnt and mt > dom_tier):
			dom_cnt = mc
			dom_tier = mt
			dom_uid = mu
	g["unit_id"] = dom_uid
	g["count"] = total_c
	if members.size() >= 2:
		g["composition"] = members
	else:
		g.erase("composition")


func _split_group(idx: int) -> void:
	if idx < 0 or idx >= _groups.size() or _groups.size() >= _max_squads:
		return
	var orig: Dictionary = _groups[idx]
	var members: Array[Dictionary] = CampaignParty.get_group_members(orig)
	if members.size() >= 2:
		var extracted: Dictionary = members.pop_back()
		_write_members_to_group(orig, members)
		_groups[idx] = orig
		var ex_uid: String = String(extracted["unit_id"])
		var ex_def: Dictionary = _campaign.registry.get_unit(ex_uid)
		_groups.insert(idx + 1, {
			"unit_id": ex_uid,
			"count": int(extracted["count"]),
			"formation_id": DataRegistry.default_formation_for(ex_def),
			"is_commander": false,
		})
		_selected_group_idx = idx + 1
		_refresh()
		return
	var cur: int = int(orig.get("count", 0))
	if cur < 2:
		return
	var half_a: int = (cur + 1) / 2
	var half_b: int = cur - half_a
	orig["count"] = half_a
	_groups[idx] = orig
	_groups.insert(idx + 1, {
		"unit_id": String(orig["unit_id"]),
		"count": half_b,
		"formation_id": String(orig.get("formation_id", "line")),
		"is_commander": false,
	})
	_refresh()


func _add_hero_deploy_card(h: CampaignHero) -> void:
	var dep_idx: int = _deployed_hero_ids.find(h.id)
	var is_dep: bool = dep_idx >= 0
	var is_cmd: bool = (is_dep and h.id == _commander_hero_id)
	var card: PanelContainer = PanelContainer.new()
	card.custom_minimum_size = Vector2(276.0, 56.0)
	var border_c: Color = UITheme.GOLD if is_cmd else (Color(0.50, 0.78, 0.52, 0.85) if is_dep else UITheme.BORDER_MUTED)
	var bg_c: Color = Color(0.21, 0.17, 0.12, 0.95) if is_cmd else UITheme.BG_ROW
	var acc_c: Color = UITheme.GOLD if is_cmd else (Color(0.50, 0.78, 0.52, 0.90) if is_dep else Color(0.0, 0.0, 0.0, 0.0))
	card.add_theme_stylebox_override("panel", UITheme.make_card_style(bg_c, border_c, 1, 8.0, 4.0, acc_c, 3.5))
	_heroes_hbox.add_child(card)

	var hb: HBoxContainer = HBoxContainer.new()
	hb.add_theme_constant_override("separation", 6)
	card.add_child(hb)

	var thumb: TextureRect = TextureRect.new()
	thumb.custom_minimum_size = Vector2(34.0, 34.0)
	thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	if _unit_textures.has(h.sprite_unit_id):
		thumb.texture = _unit_textures[h.sprite_unit_id] as Texture2D
	hb.add_child(thumb)

	var vb: VBoxContainer = VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_theme_constant_override("separation", 1)
	hb.add_child(vb)

	var title_hb: HBoxContainer = HBoxContainer.new()
	title_hb.add_theme_constant_override("separation", 4)
	vb.add_child(title_hb)
	if is_cmd:
		title_hb.add_child(UIIcon.create("crown", 13.0, UITheme.GOLD))
	var hk_tag: String = ("[%d] " % (dep_idx + 1)) if is_dep else ""
	title_hb.add_child(UITheme.make_label("%s%s Lv.%d" % [hk_tag, h.name_zh, h.level], 12, UITheme.GOLD if is_cmd else UITheme.TEXT_MAIN))

	var status_col: Color = Color(0.58, 0.92, 0.58) if h.resilient else Color(0.98, 0.44, 0.36)
	var status_txt: String = h.get_status_label_zh()
	if not h.resilient and not h.is_player:
		status_txt = "⚠ 带伤强行出战（再倒可能阵亡）"
	vb.add_child(UITheme.make_label("%s · 战术 Lv.%d · %s" % ["骑乘" if h.mounted else "步战", h.get_skill("tactics"), status_txt], 10, status_col))

	var btn_vb: VBoxContainer = VBoxContainer.new()
	btn_vb.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_vb.add_theme_constant_override("separation", 2)
	hb.add_child(btn_vb)

	var hid_cap: String = h.id
	var blocked_wounded_solo: bool = (not h.is_combat_ready()) and _campaign.player.get_ready_troops() <= 0
	var btn_toggle: Button = UITheme.make_button("重伤休养" if blocked_wounded_solo else ("出战中" if is_dep else "+出战"), Vector2(58.0, 22.0), 10)
	btn_toggle.disabled = blocked_wounded_solo or (not is_dep and _deployed_hero_ids.size() >= _max_heroes)
	if blocked_wounded_solo:
		btn_toggle.tooltip_text = "战团无可战士兵掩护，重伤英雄无法孤身出战，请先前往城镇休养"
		btn_toggle.add_theme_color_override("font_color", Color(0.96, 0.48, 0.40))
	elif is_dep:
		btn_toggle.add_theme_color_override("font_color", Color(0.62, 0.96, 0.62))
	btn_toggle.pressed.connect(func() -> void:
		if _deployed_hero_ids.has(hid_cap):
			_deployed_hero_ids.erase(hid_cap)
			if _commander_hero_id == hid_cap:
				_commander_hero_id = _deployed_hero_ids[0] if not _deployed_hero_ids.is_empty() else ""
		elif _deployed_hero_ids.size() < _max_heroes:
			_deployed_hero_ids.append(hid_cap)
			if _commander_hero_id.is_empty():
				_commander_hero_id = hid_cap
		_refresh()
	)
	btn_vb.add_child(btn_toggle)

	if is_dep:
		var btn_cmd: Button = UITheme.make_button("★主帅" if is_cmd else "设主帅", Vector2(58.0, 20.0), 10)
		if is_cmd:
			btn_cmd.add_theme_color_override("font_color", UITheme.GOLD)
		btn_cmd.pressed.connect(func() -> void:
			_commander_hero_id = hid_cap
			_refresh()
		)
		btn_vb.add_child(btn_cmd)


func _compute_heroes_strength(hero_ids: Array[String], p: CampaignParty) -> float:
	var total: float = 0.0
	for hid: String in hero_ids:
		var h: CampaignHero = p.get_hero(hid)
		if h != null and h.alive:
			total += h.get_combat_strength(_campaign.hero_rules)
	return total


func _compute_groups_strength(groups: Array[Dictionary], reg: DataRegistry) -> float:
	var total: float = 0.0
	for g: Dictionary in groups:
		for m: Dictionary in CampaignParty.get_group_members(g):
			var cnt: int = int(m.get("count", 0))
			if cnt <= 0:
				continue
			var udef: Dictionary = reg.get_unit(String(m.get("unit_id", "")))
			total += DataRegistry.estimate_troop_strength(udef, cnt)
	return total


func _find_first_group_of_unit(uid: String) -> int:
	for i: int in range(_groups.size()):
		if String(_groups[i]["unit_id"]) == uid:
			return i
	return -1


func _biome_label_zh(biome: String) -> String:
	for spec: Array in UITheme.BIOME_SPECS:
		if String(spec[0]) == biome:
			return String(spec[1])
	return "温带草原"
