class_name CampaignBattleGroupModal
extends Control
## Encounter & Pre-Battle Free Squad Grouping modal for Calardia Campaign.
## Lets players freely organize their warband into up to MAX_BATTLE_SQUADS (6) tactical squads
## (create, split, merge, resize, reorder, pick starting formation, designate commander, keep reserves)
## before entering the 3D tactical battlefield or auto-resolving.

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

var _lbl_title: Label
var _lbl_ally_intel: Label
var _lbl_enemy_intel: Label
var _lbl_terrain_intel: Label
var _lbl_heroes_header: Label
var _heroes_hbox: HBoxContainer
var _lbl_deploy_summary: Label
var _lbl_groups_header: Label
var _pool_vbox: VBoxContainer
var _groups_vbox: VBoxContainer
var _btn_retreat: Button
var _btn_rearguard: Button
var _btn_fight: Button
var _btn_auto: Button
var _modal_panel: PanelContainer
var _detail_box: VBoxContainer
var _btn_toggle_detail: Button
var _detail_open: bool = false
var _odds_ours: ColorRect
var _odds_theirs: ColorRect
var _lbl_odds_ours: Label
var _lbl_odds_theirs: Label
var _lbl_odds_verdict: Label
var _lbl_retreat_info: Label
var _side_choice_box: HBoxContainer
var _btn_side_a: Button
var _btn_side_b: Button
var _lbl_side_note: Label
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
	if _modal_panel != null:
		_modal_panel.custom_minimum_size = Vector2(1240.0, 720.0) if open else Vector2(980.0, 0.0)
		_modal_panel.reset_size()


func close_modal() -> void:
	visible = false


func refresh_retreat_state() -> void:
	if _campaign != null and _bandit != null:
		_refresh_retreat_state()


func _build_ui() -> void:
	var backdrop: ColorRect = ColorRect.new()
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.color = Color(0.04, 0.03, 0.03, 0.76)
	add_child(backdrop)

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var modal: PanelContainer = PanelContainer.new()
	_modal_panel = modal
	modal.custom_minimum_size = Vector2(980.0, 0.0)
	modal.add_theme_stylebox_override("panel", UITheme.make_panel_style(UITheme.BG_DARK, UITheme.GOLD, 3, 6, 16.0, 14.0))
	center.add_child(modal)

	var main_vb: VBoxContainer = VBoxContainer.new()
	main_vb.add_theme_constant_override("separation", 9)
	modal.add_child(main_vb)

	_lbl_title = UITheme.make_label("遭遇敌军 · 战前自由编组", 22, UITheme.GOLD)
	_lbl_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	main_vb.add_child(_lbl_title)

	# Headline: deployed strength comparison bar (the one number that decides fight / flee)
	var odds_vb: VBoxContainer = VBoxContainer.new()
	odds_vb.add_theme_constant_override("separation", 4)
	main_vb.add_child(odds_vb)
	var odds_lbls: HBoxContainer = HBoxContainer.new()
	odds_vb.add_child(odds_lbls)
	_lbl_odds_ours = UITheme.make_label("", 17, UITheme.ACCENT_GOOD)
	_lbl_odds_ours.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	odds_lbls.add_child(_lbl_odds_ours)
	_lbl_odds_verdict = UITheme.make_label("", 20, UITheme.GOLD)
	_lbl_odds_verdict.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lbl_odds_verdict.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	odds_lbls.add_child(_lbl_odds_verdict)
	_lbl_odds_theirs = UITheme.make_label("", 17, UITheme.ACCENT_BAD)
	_lbl_odds_theirs.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_lbl_odds_theirs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	odds_lbls.add_child(_lbl_odds_theirs)
	var bar: HBoxContainer = HBoxContainer.new()
	bar.custom_minimum_size = Vector2(0.0, 14.0)
	bar.add_theme_constant_override("separation", 2)
	odds_vb.add_child(bar)
	_odds_ours = ColorRect.new()
	_odds_ours.color = Color(0.46, 0.60, 0.34)
	_odds_ours.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(_odds_ours)
	_odds_theirs = ColorRect.new()
	_odds_theirs.color = Color(0.66, 0.28, 0.22)
	_odds_theirs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(_odds_theirs)

	# Enemy & Local Battlefield Terrain Intel Strip
	var intel_panel: PanelContainer = PanelContainer.new()
	intel_panel.add_theme_stylebox_override("panel", UITheme.make_panel_style(UITheme.BG_PANEL, UITheme.BORDER_MUTED, 1, 5, 12.0, 8.0))
	main_vb.add_child(intel_panel)

	var intel_vb: VBoxContainer = VBoxContainer.new()
	intel_vb.add_theme_constant_override("separation", 4)
	intel_panel.add_child(intel_vb)

	_lbl_ally_intel = UITheme.make_label("", 13, Color(0.56, 0.94, 0.88))
	_lbl_ally_intel.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_lbl_ally_intel.visible = false
	intel_vb.add_child(_lbl_ally_intel)

	_lbl_enemy_intel = UITheme.make_label("", 13, Color(0.96, 0.78, 0.70))
	_lbl_enemy_intel.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	intel_vb.add_child(_lbl_enemy_intel)

	# Kingdom battles between two realms the player is neutral to: pick a side (attacking the other costs relation)
	_side_choice_box = HBoxContainer.new()
	_side_choice_box.add_theme_constant_override("separation", 8)
	_side_choice_box.visible = false
	intel_vb.add_child(_side_choice_box)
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

	_lbl_terrain_intel = UITheme.make_label("", 12, Color(0.76, 0.88, 0.80))
	intel_vb.add_child(_lbl_terrain_intel)

	# Deployment summary + toggle; the full grouping editor is optional and collapsed by default
	var sum_hb: HBoxContainer = HBoxContainer.new()
	sum_hb.add_theme_constant_override("separation", 10)
	main_vb.add_child(sum_hb)
	_lbl_deploy_summary = UITheme.make_label("", 14, UITheme.GOLD)
	_lbl_deploy_summary.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sum_hb.add_child(_lbl_deploy_summary)
	_btn_toggle_detail = UITheme.make_button("调整编组…", Vector2(128.0, 32.0), 13)
	_btn_toggle_detail.pressed.connect(func() -> void: _set_detail_open(not _detail_open))
	sum_hb.add_child(_btn_toggle_detail)

	_detail_box = VBoxContainer.new()
	_detail_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_detail_box.add_theme_constant_override("separation", 9)
	_detail_box.visible = false
	main_vb.add_child(_detail_box)

	# Romance Hero Deployment Strip (max 3 heroes, choose 1 as Battle Commander)
	var hero_panel: PanelContainer = PanelContainer.new()
	hero_panel.add_theme_stylebox_override("panel", UITheme.make_panel_style(Color(0.14, 0.12, 0.09, 0.94), UITheme.GOLD, 1, 5, 10.0, 7.0))
	_detail_box.add_child(hero_panel)

	var hero_vb: VBoxContainer = VBoxContainer.new()
	hero_vb.add_theme_constant_override("separation", 5)
	hero_panel.add_child(hero_vb)

	_lbl_heroes_header = UITheme.make_label("★ 演义英雄出战位（最多 %d 人，不占常规编组上限 · 从出战英雄中指定主帅）" % _max_heroes, 13, UITheme.GOLD)
	hero_vb.add_child(_lbl_heroes_header)

	var heroes_scroll: ScrollContainer = ScrollContainer.new()
	heroes_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	heroes_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	heroes_scroll.custom_minimum_size = Vector2(0.0, 72.0)
	hero_vb.add_child(heroes_scroll)

	_heroes_hbox = HBoxContainer.new()
	_heroes_hbox.add_theme_constant_override("separation", 8)
	heroes_scroll.add_child(_heroes_hbox)

	# Quick toolbar
	var tool_hb: HBoxContainer = HBoxContainer.new()
	tool_hb.add_theme_constant_override("separation", 10)
	tool_hb.alignment = BoxContainer.ALIGNMENT_END
	_detail_box.add_child(tool_hb)

	var btn_role_mix: Button = UITheme.make_button("按兵种混编", Vector2(118.0, 32.0), 12)
	btn_role_mix.tooltip_text = "按步兵 / 远程 / 骑兵 / 弓骑自动合并不同种类兵种为多兵种混编方阵"
	btn_role_mix.pressed.connect(func() -> void:
		if _campaign != null and _campaign.player != null:
			_groups = _campaign.player.build_role_mixed_battle_groups(_campaign.registry, _max_squads)
			_selected_group_idx = 0 if not _groups.is_empty() else -1
			_refresh()
	)
	tool_hb.add_child(btn_role_mix)

	var btn_smart: Button = UITheme.make_button("智能自动编组", Vector2(128.0, 32.0), 12)
	btn_smart.pressed.connect(func() -> void:
		if _campaign != null and _campaign.player != null:
			_groups = _campaign.player.build_default_battle_groups(_campaign.registry, _max_squads)
			_selected_group_idx = 0 if not _groups.is_empty() else -1
			_refresh()
	)
	tool_hb.add_child(btn_smart)

	var btn_clear: Button = UITheme.make_button("清空编组", Vector2(92.0, 32.0), 12)
	btn_clear.pressed.connect(func() -> void:
		_groups.clear()
		_selected_group_idx = -1
		_refresh()
	)
	tool_hb.add_child(btn_clear)

	_detail_box.add_child(HSeparator.new())

	# Split body: Left = Warband Ready Pool, Right = Configured Tactical Squads (up to cap)
	var cols: HBoxContainer = HBoxContainer.new()
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cols.add_theme_constant_override("separation", 14)
	_detail_box.add_child(cols)

	# Left column
	var left_vb: VBoxContainer = VBoxContainer.new()
	left_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_vb.size_flags_stretch_ratio = 1.0
	left_vb.add_theme_constant_override("separation", 6)
	cols.add_child(left_vb)
	left_vb.add_child(UITheme.make_label("我方可用兵力池（未编入的士兵留守预备，不参战）", 14, UITheme.TEXT_MAIN))

	var pool_scroll: ScrollContainer = ScrollContainer.new()
	pool_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left_vb.add_child(pool_scroll)
	_pool_vbox = VBoxContainer.new()
	_pool_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_pool_vbox.add_theme_constant_override("separation", 6)
	pool_scroll.add_child(_pool_vbox)

	cols.add_child(VSeparator.new())

	# Right column
	var right_vb: VBoxContainer = VBoxContainer.new()
	right_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_vb.size_flags_stretch_ratio = 1.45
	right_vb.add_theme_constant_override("separation", 6)
	cols.add_child(right_vb)
	_lbl_groups_header = UITheme.make_label("出战战术编组（可自由拆分/调整人数/阵型 · 组上限 %d 队）" % _max_squads, 14, UITheme.GOLD)
	right_vb.add_child(_lbl_groups_header)

	var grp_scroll: ScrollContainer = ScrollContainer.new()
	grp_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_vb.add_child(grp_scroll)
	_groups_vbox = VBoxContainer.new()
	_groups_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_groups_vbox.add_theme_constant_override("separation", 6)
	grp_scroll.add_child(_groups_vbox)

	main_vb.add_child(HSeparator.new())

	_lbl_retreat_info = UITheme.make_label("", 13, UITheme.TEXT_DIM)
	_lbl_retreat_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	main_vb.add_child(_lbl_retreat_info)

	# Footer action buttons
	var footer: HBoxContainer = HBoxContainer.new()
	footer.alignment = BoxContainer.ALIGNMENT_CENTER
	footer.add_theme_constant_override("separation", 18)
	main_vb.add_child(footer)

	_btn_retreat = UITheme.make_button("尝试撤退脱离", Vector2(165.0, 44.0), 14)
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

	_btn_rearguard = UITheme.make_button("留下断后撤离", Vector2(190.0, 44.0), 14)
	_btn_rearguard.add_theme_color_override("font_color", Color(0.98, 0.62, 0.48))
	_btn_rearguard.visible = false
	_btn_rearguard.pressed.connect(func() -> void:
		if _bandit != null:
			rearguard_requested.emit(_bandit.id)
	)
	footer.add_child(_btn_rearguard)

	_btn_auto = UITheme.make_button("坐镇指挥 · 自动结算", Vector2(205.0, 44.0), 14)
	_btn_auto.pressed.connect(func() -> void:
		if not _groups.is_empty() or not _deployed_hero_ids.is_empty():
			if _overworld_battle != null:
				join_auto_requested.emit(_overworld_battle.id, _groups.duplicate(true), _deployed_hero_ids.duplicate(), _commander_hero_id)
			elif not _siege_id.is_empty():
				siege_auto_requested.emit(_siege_id, _groups.duplicate(true), _deployed_hero_ids.duplicate(), _commander_hero_id)
			elif _bandit != null:
				auto_resolve_requested.emit(_bandit.id, _groups.duplicate(true), _deployed_hero_ids.duplicate(), _commander_hero_id)
	)
	footer.add_child(_btn_auto)

	_btn_fight = UITheme.make_button("亲自指挥 · 进入 3D 战场！", Vector2(265.0, 46.0), 16)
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
	footer.add_child(_btn_fight)


func _refresh() -> void:
	if _campaign == null or _campaign.player == null:
		return
	if _bandit == null and _overworld_battle == null and _siege_id.is_empty():
		return
	var p: CampaignParty = _campaign.player
	var reg: DataRegistry = _campaign.registry

	_groups = p.validate_battle_groups(_groups, reg, _max_squads)
	if _groups.is_empty():
		_selected_group_idx = -1
	else:
		_selected_group_idx = clampi(_selected_group_idx, 0, _groups.size() - 1)
	var h_val: Dictionary = p.validate_deployed_heroes(_deployed_hero_ids, _commander_hero_id, _max_heroes)
	_deployed_hero_ids = (h_val["hero_ids"] as Array[String]).duplicate()
	_commander_hero_id = String(h_val.get("commander_id", ""))

	var deployed_str: float = _compute_groups_strength(_groups, reg) + _compute_heroes_strength(_deployed_hero_ids, p)
	var defense: CampaignSettlement = null
	if _bandit != null:
		defense = _campaign.village_raids.defense_village(_campaign, _bandit.id)
	if _overworld_battle != null:
		_lbl_title.text = "驰援助战：%s" % _overworld_battle.label_zh
		_btn_retreat.text = "放弃介入"
		_btn_auto.text = "坐镇助战 · 自动结算"
		_btn_fight.text = "亲自率军助战 · 进入 3D 战场！"

		var j_info: Dictionary = _campaign.get_join_side_info(_overworld_battle)
		var my_side: String = String(j_info.get("side", ""))
		var needs_choice: bool = bool(j_info.get("needs_choice", false))
		_join_blocked_reason = "" if bool(j_info.get("can_join", true)) else String(j_info.get("reason", "无法介入"))
		if my_side.is_empty() and (_campaign.join_side_override == "a" or _campaign.join_side_override == "b"):
			my_side = _campaign.join_side_override
		_side_choice_box.visible = needs_choice
		if needs_choice:
			_btn_side_a.text = "助 %s" % String(j_info.get("label_a", "A 方")).left(16)
			_btn_side_b.text = "助 %s" % String(j_info.get("label_b", "B 方")).left(16)
			_btn_side_a.button_pressed = my_side == "a"
			_btn_side_b.button_pressed = my_side == "b"
			_lbl_side_note.text = "两国交战，与你无涉——选择助战一方（攻击另一方将损害关系）：" if my_side.is_empty() else "已选择阵营："
			if my_side.is_empty():
				_join_blocked_reason = "请先选择助战一方"
		var my_ids: Array[String] = _overworld_battle.side_b_ids if my_side == "b" else _overworld_battle.side_a_ids
		var foe_ids: Array[String] = _overworld_battle.side_a_ids if my_side == "b" else _overworld_battle.side_b_ids
		var ally_parts: PackedStringArray = PackedStringArray()
		var ally_str: float = 0.0
		for aid in my_ids:
			var ap: CampaignParty = _campaign.get_ai_party(aid)
			if ap == null or not ap.is_active_on_map():
				continue
			ally_str += ap.get_combat_strength(reg, _campaign.hero_rules)
			var a_n: int = ap.get_ready_troops() + ap.get_living_heroes().size()
			ally_parts.append("%s（可战 %d 人）" % [ap.name_zh, a_n])
		_lbl_ally_intel.visible = true
		_lbl_ally_intel.text = "友军助战力量：%s   |   友军战力 %.0f（将由友军 AI 自主协同作战）" % [
			"、".join(ally_parts), ally_str
		]
		if _campaign.armies.contains_members(my_ids) or _campaign.armies.contains_members(foe_ids):
			_lbl_ally_intel.text += " · 军团超额编组留作后备"

		var e_parts_j: PackedStringArray = PackedStringArray()
		var e_str_j: float = 0.0
		var neutral_foes: PackedStringArray = PackedStringArray()
		for bid in foe_ids:
			var ep: CampaignParty = _campaign.get_ai_party(bid)
			if ep != null and not _campaign.is_party_hostile_to_player(ep):
				var fz: String = String(_campaign.registry.get_faction(ep.faction_id).get("name_zh", ep.faction_id))
				if not neutral_foes.has(fz):
					neutral_foes.append(fz)
			if ep == null or not ep.is_active_on_map():
				continue
			e_str_j += ep.get_combat_strength(reg, _campaign.hero_rules)
			var e_n: int = ep.get_ready_troops() + ep.get_living_heroes().size()
			e_parts_j.append("%s（%d 人）" % [ep.name_zh, e_n])
		var combined_str: float = deployed_str + ally_str
		_set_odds(combined_str, e_str_j, "我方 %.0f + 友军 %.0f" % [deployed_str, ally_str])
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
		var ally_count: int = int(preview.get("ally_count", 0))
		var ally_strength: float = float(preview.get("ally_strength", 0.0))
		_lbl_ally_intel.visible = ally_count > 0
		_lbl_ally_intel.text = "友军 %d 人已到营，可协同攻城；超额编组留作后备。" % ally_count
		_lbl_title.text = "总攻 · %s" % String(preview.get("settlement_name_zh", "围城据点"))
		_btn_retreat.text = "返回围城营地"
		_btn_retreat.disabled = false
		_btn_rearguard.visible = false
		_btn_auto.text = "坐镇攻城 · 自动结算"
		_btn_fight.text = "亲自率军 · 登城！"
		var ally_label: String = " + 友军 %.0f" % ally_strength if ally_count > 0 else ""
		_set_odds(deployed_str + ally_strength, float(preview.get("defender_strength", 0.0)), "我方出战 %.0f%s" % [deployed_str, ally_label])
		_lbl_enemy_intel.text = String(preview.get("defender_intel_zh", ""))
		if int(preview.get("reserve_count", 0)) > 0:
			_lbl_enemy_intel.text += "   ·   部分守军留作后备"
		_lbl_terrain_intel.text = String(preview.get("terrain_zh", ""))
		_lbl_retreat_info.visible = true
		_lbl_retreat_info.text = "自动结算时，守军占据城墙优势。" if _join_blocked_reason.is_empty() else _join_blocked_reason
	else:
		_join_blocked_reason = ""
		_side_choice_box.visible = false
		_lbl_ally_intel.visible = false
		var escort: Array[CampaignParty] = _campaign.armies.nearby_lords(_campaign, p, p.pos)
		if not escort.is_empty():
			_lbl_ally_intel.visible = true
			_lbl_ally_intel.text = "军团：%d 支领主部队在场，将协同作战，超额编组留作后备。" % escort.size()
		_btn_auto.text = "坐镇指挥 · 自动结算"
		_btn_fight.text = "亲自指挥 · 进入 3D 战场！"

		var boss_list: Array[CampaignHero] = _bandit.get_living_heroes()
		var enemy_total_n: int = _bandit.get_total_troops() + boss_list.size()
		_lbl_title.text = "遭遇 %s（%d 人）" % [_bandit.name_zh, enemy_total_n]

		# Enemy breakdown & deployed combat strength comparison
		var e_parts: PackedStringArray = PackedStringArray()
		for bh in boss_list:
			e_parts.append("★%s(Lv.%d)" % [bh.name_zh, bh.level])
		for st in _bandit.troops:
			var udef: Dictionary = reg.get_unit(String(st.get("unit_id", "")))
			e_parts.append("%s ×%d" % [String(udef.get("name_zh", st["unit_id"])), int(st.get("count", 0))])
		var e_str: float = _bandit.get_combat_strength(reg, _campaign.hero_rules)
		_set_odds(deployed_str, e_str, "我方出战 %.0f" % deployed_str)
		_refresh_retreat_state()
		var pris_n: int = _bandit.get_total_prisoners()
		var pris_tag: String = ("   |   押解俘虏 %d 人（战胜可解救！）" % pris_n) if pris_n > 0 else ""
		var cargo_preview: String = _campaign.format_party_inventory_preview(_bandit, 3)
		var cargo_tag: String = ("   |   携带物资：%s" % cargo_preview) if not cargo_preview.is_empty() else ""
		_lbl_enemy_intel.text = "敌军构成：%s%s%s" % ["、".join(e_parts), pris_tag, cargo_tag]
		if _bandit.kind == "lord" or _bandit.kind == "caravan":
			var fdef_e: Dictionary = reg.get_faction(_bandit.faction_id)
			var stance: String = "敌对" if _campaign.is_party_hostile_to_player(_bandit) else "中立"
			_lbl_title.text = "遭遇 %s · %s（%d 人）" % [String(fdef_e.get("name_zh", _bandit.faction_id)), _bandit.name_zh, enemy_total_n]
			if stance == "中立":
				_lbl_enemy_intel.text += "\n⚠ 强行攻击中立方：%s关系 -%d，可能被视为敌人。可选择撤离以避免冲突。" % [
					String(fdef_e.get("name_zh", "")), int(_campaign.diplomacy.cfg("player_hostility").get("attack_neutral_relation_penalty", 25))
				]
			elif _bandit.kind == "lord" and _campaign.diplomacy.has_fief_rights():
				_lbl_enemy_intel.text += "\n★ 击败领主有机会将其俘虏（索取赎金或释放换取好感）"
		elif _bandit.kind == "militia":
			_lbl_title.text = "劫掠村庄：%s（%d 人）" % [_bandit.name_zh, enemy_total_n]
			_btn_retreat.text = "放弃劫掠"

		if defense != null:
			_lbl_title.text = "驰援 %s：击退 %s" % [defense.name_zh, _bandit.name_zh]
			_lbl_ally_intel.visible = true
			var militia: CampaignParty = _campaign.build_village_militia(defense)
			var militia_strength: float = militia.get_combat_strength(reg, _campaign.hero_rules)
			_lbl_ally_intel.text = "%d 名民兵并肩作战。击溃劫掠者，守住村心。" % militia.get_ready_troops()
			_set_odds(deployed_str + militia_strength, e_str, "我方出战 %.0f + 民兵 %.0f" % [deployed_str, militia_strength])
			_btn_auto.text = "坐镇守村 · 自动结算"
			_btn_fight.text = "亲自驰援 · 守住村庄！"
			_lbl_retreat_info.visible = true
			_lbl_retreat_info.text = "放弃驰援后，村民将独自抵挡。"
			_btn_retreat.text = "放弃驰援"
			_btn_retreat.disabled = false
			_btn_rearguard.visible = false

	if _lbl_groups_header != null:
		var hk_start: int = _deployed_hero_ids.size() + 1
		var hk_end: int = _deployed_hero_ids.size() + _max_squads
		_lbl_groups_header.text = "常规部曲编组（[%d]~[%d] · 上限 %d 队 · 点选编组可从左侧「+并入」自由混编）" % [hk_start, hk_end, _max_squads]

	# Populate Hero Deployment Strip
	if _lbl_heroes_header != null:
		var ai_info: Dictionary = _campaign.get_commander_ai_takeover_info(_commander_hero_id, true)
		var ai_summary: String = String(ai_info.get("summary_zh", ""))
		_lbl_heroes_header.text = "★ 演义英雄出战位（%d/%d 人 · [1]~[%d]）  |  %s" % [
			_deployed_hero_ids.size(), _max_heroes, maxi(1, _deployed_hero_ids.size()), ai_summary
		]
	if _heroes_hbox != null:
		for ch in _heroes_hbox.get_children():
			ch.queue_free()
		var living_h: Array[CampaignHero] = p.get_living_heroes()
		if living_h.is_empty():
			_heroes_hbox.add_child(UITheme.make_label("当前无可用英雄。", 12, UITheme.TEXT_DIM))
		else:
			for h in living_h:
				_add_hero_deploy_card(h)

	if defense != null:
		var template: Dictionary = SiegeLayout.get_template(defense.battle_template)
		_lbl_terrain_intel.text = "%s · 守住村道与中心据点" % String(template.get("name_zh", "村庄战场"))
	elif _siege_id.is_empty():
		var feat: Dictionary = _campaign.get_encounter_terrain_preview(_overworld_battle.pos if _overworld_battle != null else null)
		var biome_zh: String = _biome_label_zh(String(feat.get("biome", "temperate")))
		_lbl_terrain_intel.text = "当地战场环境：%s   ·   起伏 %.0f%%   ·   林木 %.0f%%   ·   %s" % [
			biome_zh,
			float(feat.get("ruggedness", 0.5)) * 100.0,
			float(feat.get("forest_density", 0.4)) * 100.0,
			"临近河谷渡口" if bool(feat.get("has_river", false)) else "开阔地形",
		]

	# Compute assigned counts per unit_id (across both single-unit and mixed squads)
	var assigned: Dictionary = {}
	var deployed_total: int = 0
	for g in _groups:
		for m in CampaignParty.get_group_members(g):
			var m_uid: String = String(m["unit_id"])
			var m_cnt: int = int(m["count"])
			assigned[m_uid] = int(assigned.get(m_uid, 0)) + m_cnt
			deployed_total += m_cnt

	var total_ready: int = p.get_ready_troops()
	var reserve_n: int = maxi(0, total_ready - deployed_total)
	var reserve_txt: String = ("   ·   ⚠ 留守 %d 人不参战" % reserve_n) if reserve_n > 0 else "   ·   全员上阵"
	_lbl_deploy_summary.text = "出战：英雄 %d 名 · %d 队 %d 人%s" % [
		_deployed_hero_ids.size(), _groups.size(), deployed_total, reserve_txt
	]
	_lbl_deploy_summary.add_theme_color_override("font_color", Color(0.98, 0.74, 0.34) if reserve_n > 0 else UITheme.GOLD)

	var can_start: bool = (not _groups.is_empty() or not _deployed_hero_ids.is_empty()) and _join_blocked_reason.is_empty()
	_btn_fight.disabled = not can_start
	_btn_auto.disabled = not can_start

	for ch in _pool_vbox.get_children():
		ch.queue_free()
	for ch in _groups_vbox.get_children():
		ch.queue_free()

	# Populate Left Pool
	var has_any_ready: bool = false
	for st in p.troops:
		var uid: String = String(st.get("unit_id", ""))
		var ready: int = maxi(0, int(st.get("count", 0)) - int(st.get("wounded", 0)))
		if ready <= 0:
			continue
		has_any_ready = true
		var used: int = int(assigned.get(uid, 0))
		var free_n: int = maxi(0, ready - used)
		_add_pool_row(uid, ready, free_n, int(st.get("wounded", 0)))

	if not has_any_ready:
		_pool_vbox.add_child(UITheme.make_label("⚠ 战团目前没有健康可战的士兵！请尝试撤退并前往城镇休养。", 13, Color(0.98, 0.48, 0.36)))

	# Populate Right Configured Squads
	if _groups.is_empty():
		_groups_vbox.add_child(UITheme.make_label("尚未配置出战编组：请从左侧点击「+新建组」、或点击上方「按兵种混编」/「智能自动编组」。", 13, UITheme.TEXT_DIM))
	else:
		for i in range(_groups.size()):
			var g: Dictionary = _groups[i]
			_add_group_row(i, g, assigned)


func _set_odds(ours: float, theirs: float, ours_label: String) -> void:
	var total: float = maxf(1.0, ours + theirs)
	_odds_ours.size_flags_stretch_ratio = maxf(0.02, ours / total)
	_odds_theirs.size_flags_stretch_ratio = maxf(0.02, theirs / total)
	_lbl_odds_ours.text = ours_label
	_lbl_odds_theirs.text = "敌军 %.0f" % theirs
	var verdict: String = "我方占优"
	var col: Color = UITheme.ACCENT_GOOD
	if ours < theirs * 0.85:
		verdict = "敌军凶悍！"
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
	row.add_theme_stylebox_override("panel", UITheme.make_panel_style(UITheme.BG_ROW, UITheme.BORDER_MUTED, 1, 4, 8.0, 6.0))
	_pool_vbox.add_child(row)

	var hb: HBoxContainer = HBoxContainer.new()
	hb.add_theme_constant_override("separation", 8)
	row.add_child(hb)

	var thumb: TextureRect = TextureRect.new()
	thumb.custom_minimum_size = Vector2(36.0, 36.0)
	thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	if _unit_textures.has(uid):
		thumb.texture = _unit_textures[uid] as Texture2D
	hb.add_child(thumb)

	var vb: VBoxContainer = VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(vb)
	vb.add_child(UITheme.make_label("T%d %s [%s]" % [int(udef.get("tier", 1)), String(udef.get("name_zh", uid)), role_zh], 13, UITheme.TEXT_MAIN))
	vb.add_child(UITheme.make_label(
		"未分配 %d / 可战 %d%s" % [free_n, ready, ("（伤 %d）" % wounded) if wounded > 0 else ""],
		11, Color(0.62, 0.92, 0.60) if free_n > 0 else UITheme.TEXT_DIM
	))

	var at_cap: bool = _groups.size() >= _max_squads
	var btn_new: Button = UITheme.make_button("+新建组", Vector2(72.0, 30.0), 12)
	btn_new.disabled = (free_n <= 0 or at_cap)
	btn_new.pressed.connect(func() -> void:
		_add_new_squad(uid, free_n)
	)
	hb.add_child(btn_new)

	if free_n >= 2:
		var btn_half: Button = UITheme.make_button("+拆半", Vector2(54.0, 30.0), 12)
		btn_half.disabled = at_cap
		btn_half.pressed.connect(func() -> void:
			_add_new_squad(uid, maxi(1, free_n / 2))
		)
		hb.add_child(btn_half)

	# Allow merging free troops into the currently selected squad (supports free multi-unit mixing!)
	if not _groups.is_empty() and free_n > 0:
		var tgt_idx: int = clampi(_selected_group_idx, 0, _groups.size() - 1)
		var tgt_hk: int = _deployed_hero_ids.size() + tgt_idx + 1
		var hk_tag: String = "[%d]" % tgt_hk if tgt_hk <= 9 else "#%d" % tgt_hk
		var btn_merge: Button = UITheme.make_button("+并入%s" % hk_tag, Vector2(72.0, 30.0), 11)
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
	var border_col: Color = UITheme.GOLD if is_sel else UITheme.BORDER_MUTED
	var bg_col: Color = UITheme.BG_ROW.lerp(Color(0.26, 0.22, 0.14, 0.96), 0.22) if is_sel else UITheme.BG_ROW
	row.add_theme_stylebox_override("panel", UITheme.make_panel_style(bg_col, border_col, 2 if is_sel else 1, 5, 8.0, 6.0))
	row.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton:
			var mb: InputEventMouseButton = ev as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed and _selected_group_idx != idx:
				_selected_group_idx = idx
				_refresh()
	)
	_groups_vbox.add_child(row)

	var outer_vb: VBoxContainer = VBoxContainer.new()
	outer_vb.add_theme_constant_override("separation", 5)
	row.add_child(outer_vb)

	var hb: HBoxContainer = HBoxContainer.new()
	hb.add_theme_constant_override("separation", 6)
	outer_vb.add_child(hb)

	var hk_num: int = _deployed_hero_ids.size() + idx + 1
	var hk_text: String = ("[%d]" % hk_num) if hk_num <= 9 else ("#%d" % hk_num)
	var btn_sel: Button = UITheme.make_button(hk_text, Vector2(36.0, 28.0), 12)
	btn_sel.add_theme_color_override("font_color", UITheme.GOLD if is_sel else (UITheme.TEXT_MAIN if hk_num <= 9 else UITheme.TEXT_DIM))
	btn_sel.tooltip_text = "点选为并入目标编组（左侧点「+并入%s」即可把其他兵种混编入本队）" % hk_text
	btn_sel.pressed.connect(func() -> void:
		_selected_group_idx = idx
		_refresh()
	)
	hb.add_child(btn_sel)

	var thumb: TextureRect = TextureRect.new()
	thumb.custom_minimum_size = Vector2(36.0, 36.0)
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
		var btn_m5: Button = UITheme.make_button("-5", Vector2(30.0, 28.0), 11)
		btn_m5.disabled = (cnt <= 1)
		btn_m5.pressed.connect(func() -> void: _adjust_member_count(idx, uid, -5))
		hb.add_child(btn_m5)

		var btn_m1: Button = UITheme.make_button("-", Vector2(26.0, 28.0), 12)
		btn_m1.disabled = (cnt <= 1)
		btn_m1.pressed.connect(func() -> void: _adjust_member_count(idx, uid, -1))
		hb.add_child(btn_m1)

		var cnt_lbl: Label = UITheme.make_label("%d人" % cnt, 13, UITheme.TEXT_MAIN)
		cnt_lbl.custom_minimum_size = Vector2(44.0, 0.0)
		cnt_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		hb.add_child(cnt_lbl)

		var btn_p1: Button = UITheme.make_button("+", Vector2(26.0, 28.0), 12)
		btn_p1.disabled = (free_for_unit <= 0)
		btn_p1.pressed.connect(func() -> void: _adjust_member_count(idx, uid, 1))
		hb.add_child(btn_p1)

		var btn_p5: Button = UITheme.make_button("+5", Vector2(30.0, 28.0), 11)
		btn_p5.disabled = (free_for_unit <= 0)
		btn_p5.pressed.connect(func() -> void: _adjust_member_count(idx, uid, 5))
		hb.add_child(btn_p5)

	# Formation OptionButton
	var opt_form: OptionButton = OptionButton.new()
	opt_form.custom_minimum_size = Vector2(72.0, 28.0)
	opt_form.focus_mode = Control.FOCUS_NONE
	opt_form.add_theme_font_size_override("font_size", 12)
	var sel_idx: int = 0
	for fi in range(FORMATION_OPTS.size()):
		opt_form.add_item(String(FORMATION_OPTS[fi][1]))
		if String(FORMATION_OPTS[fi][0]) == form_id:
			sel_idx = fi
	opt_form.selected = sel_idx
	opt_form.item_selected.connect(func(new_i: int) -> void:
		if idx < _groups.size() and new_i >= 0 and new_i < FORMATION_OPTS.size():
			_groups[idx]["formation_id"] = String(FORMATION_OPTS[new_i][0])
	)
	hb.add_child(opt_form)

	# Merge into previous squad button (lets player combine adjacent infantry squads in 1 click!)
	if idx > 0:
		var btn_merge_up: Button = UITheme.make_button("并↑", Vector2(36.0, 28.0), 11)
		btn_merge_up.tooltip_text = "将本组合并入上一组，组成多兵种混编方阵"
		btn_merge_up.add_theme_color_override("font_color", Color(0.76, 0.92, 0.72))
		btn_merge_up.pressed.connect(func() -> void: _merge_group_into(idx - 1, idx))
		hb.add_child(btn_merge_up)

	# Split button: extracts last member on mixed squad, or 50/50 split on single-unit squad
	var btn_split: Button = UITheme.make_button("拆出" if is_mixed else "拆分", Vector2(44.0, 28.0), 11)
	btn_split.tooltip_text = "将最后一种兵种拆出为独立编组" if is_mixed else "将本组人数对半拆分为两队"
	btn_split.disabled = ((not is_mixed and cnt < 2) or _groups.size() >= _max_squads)
	btn_split.pressed.connect(func() -> void: _split_group(idx))
	hb.add_child(btn_split)

	# Reorder up/down
	var btn_up: Button = UITheme.make_button("↑", Vector2(24.0, 28.0), 11)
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

	var btn_dn: Button = UITheme.make_button("↓", Vector2(24.0, 28.0), 11)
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

	var btn_del: Button = UITheme.make_button("×", Vector2(26.0, 28.0), 12)
	btn_del.pressed.connect(func() -> void:
		_groups.remove_at(idx)
		_refresh()
	)
	hb.add_child(btn_del)

	# Mixed-squad member breakdown sub-rows (individual +/-/remove per troop type)
	if is_mixed:
		var sub_box: VBoxContainer = VBoxContainer.new()
		sub_box.add_theme_constant_override("separation", 3)
		outer_vb.add_child(sub_box)
		for m in members:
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
			m_thumb.custom_minimum_size = Vector2(24.0, 24.0)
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
			mc_lbl.custom_minimum_size = Vector2(40.0, 0.0)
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
	for mi in range(members.size()):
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
	for sm in CampaignParty.get_group_members(src_g):
		var s_uid: String = String(sm["unit_id"])
		var s_cnt: int = int(sm["count"])
		var found: bool = false
		for mi in range(members.size()):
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
	for m in members:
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
	for mi in range(members.size()):
		if String(members[mi]["unit_id"]) == m_uid:
			target_mi = mi
			break
	if target_mi < 0:
		return
	var cur: int = int(members[target_mi]["count"])
	if delta > 0:
		var total_ready: int = _campaign.player.get_ready_count_for(m_uid)
		var total_used: int = 0
		for og in _groups:
			for om in CampaignParty.get_group_members(og):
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
	for m in members:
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
	card.custom_minimum_size = Vector2(280.0, 62.0)
	var border_c: Color = UITheme.GOLD if is_cmd else (Color(0.54, 0.84, 0.56) if is_dep else UITheme.BORDER_MUTED)
	card.add_theme_stylebox_override("panel", UITheme.make_panel_style(UITheme.BG_ROW, border_c, 2 if is_cmd else 1, 5, 8.0, 5.0))
	_heroes_hbox.add_child(card)

	var hb: HBoxContainer = HBoxContainer.new()
	hb.add_theme_constant_override("separation", 6)
	card.add_child(hb)

	var thumb: TextureRect = TextureRect.new()
	thumb.custom_minimum_size = Vector2(36.0, 36.0)
	thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	if _unit_textures.has(h.sprite_unit_id):
		thumb.texture = _unit_textures[h.sprite_unit_id] as Texture2D
	hb.add_child(thumb)

	var vb: VBoxContainer = VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override("separation", 1)
	hb.add_child(vb)

	var hk_tag: String = ("[%d] " % (dep_idx + 1)) if is_dep else ""
	var cmd_tag: String = " ★主帅" if is_cmd else ""
	vb.add_child(UITheme.make_label("%s%s Lv.%d%s" % [hk_tag, h.name_zh, h.level, cmd_tag], 12, UITheme.GOLD if is_cmd else UITheme.TEXT_MAIN))
	var status_col: Color = Color(0.58, 0.92, 0.58) if h.resilient else Color(0.98, 0.44, 0.36)
	var status_txt: String = h.get_status_label_zh()
	if not h.resilient and not h.is_player:
		status_txt = "⚠无韧性(再倒有战死风险!)"
	vb.add_child(UITheme.make_label("%s · 战术 Lv.%d · %s" % ["骑乘" if h.mounted else "步战", h.get_skill("tactics"), status_txt], 10, status_col))

	var btn_vb: VBoxContainer = VBoxContainer.new()
	btn_vb.add_theme_constant_override("separation", 3)
	hb.add_child(btn_vb)

	var hid_cap: String = h.id
	var btn_toggle: Button = UITheme.make_button("出战中" if is_dep else "+出战", Vector2(62.0, 24.0), 11)
	btn_toggle.disabled = (not is_dep and _deployed_hero_ids.size() >= _max_heroes)
	if is_dep:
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
		var btn_cmd: Button = UITheme.make_button("★主帅" if is_cmd else "设主帅", Vector2(62.0, 22.0), 10)
		if is_cmd:
			btn_cmd.add_theme_color_override("font_color", UITheme.GOLD)
		btn_cmd.pressed.connect(func() -> void:
			_commander_hero_id = hid_cap
			_refresh()
		)
		btn_vb.add_child(btn_cmd)


func _compute_heroes_strength(hero_ids: Array[String], p: CampaignParty) -> float:
	var total: float = 0.0
	for hid in hero_ids:
		var h: CampaignHero = p.get_hero(hid)
		if h != null and h.alive:
			total += h.get_combat_strength(_campaign.hero_rules)
	return total


func _compute_groups_strength(groups: Array[Dictionary], reg: DataRegistry) -> float:
	var total: float = 0.0
	for g in groups:
		for m in CampaignParty.get_group_members(g):
			var cnt: int = int(m.get("count", 0))
			if cnt <= 0:
				continue
			var udef: Dictionary = reg.get_unit(String(m.get("unit_id", "")))
			total += DataRegistry.estimate_troop_strength(udef, cnt)
	return total


func _find_first_group_of_unit(uid: String) -> int:
	for i in range(_groups.size()):
		if String(_groups[i]["unit_id"]) == uid:
			return i
	return -1


func _biome_label_zh(biome: String) -> String:
	for spec in UITheme.BIOME_SPECS:
		if String(spec[0]) == biome:
			return String(spec[1])
	return "温带草原"
