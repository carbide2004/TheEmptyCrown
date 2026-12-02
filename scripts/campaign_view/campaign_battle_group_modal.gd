class_name CampaignBattleGroupModal
extends Control
## Encounter & Pre-Battle Free Squad Grouping modal for Calardia Campaign.
## Lets players freely organize their warband into up to MAX_BATTLE_SQUADS (6) tactical squads
## (create, split, merge, resize, reorder, pick starting formation, designate commander, keep reserves)
## before entering the 3D tactical battlefield or auto-resolving.

signal fight_requested(bandit_id: String, groups: Array[Dictionary], hero_ids: Array[String], commander_hero_id: String)
signal auto_resolve_requested(bandit_id: String, groups: Array[Dictionary], hero_ids: Array[String], commander_hero_id: String)
signal retreat_requested(bandit_id: String)
signal join_fight_requested(battle_id: String, groups: Array[Dictionary], hero_ids: Array[String], commander_hero_id: String)
signal join_auto_requested(battle_id: String, groups: Array[Dictionary], hero_ids: Array[String], commander_hero_id: String)
signal join_decline_requested(battle_id: String)

const FORMATION_OPTS: Array[Array] = [
	["line", "方阵"],
	["shield_wall", "盾墙"],
	["loose", "散阵"],
	["wedge", "楔形"],
]

var _campaign: CampaignWorld = null
var _bandit: CampaignParty = null
var _overworld_battle: OverworldBattle = null
var _unit_textures: Dictionary = {}
var _groups: Array[Dictionary] = []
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
var _btn_fight: Button
var _btn_auto: Button


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	_build_ui()


func open_encounter(campaign: CampaignWorld, bandit: CampaignParty, unit_textures: Dictionary) -> void:
	_campaign = campaign
	_bandit = bandit
	_overworld_battle = null
	_unit_textures = unit_textures
	_max_squads = campaign.get_max_battle_squads()
	_max_heroes = campaign.get_max_deployed_heroes()
	_groups = campaign.get_initial_battle_groups_for_player()
	var h_init: Dictionary = campaign.get_initial_battle_heroes_for_player()
	_deployed_hero_ids = (h_init["hero_ids"] as Array[String]).duplicate()
	_commander_hero_id = String(h_init.get("commander_id", ""))
	_refresh()
	visible = true


func open_join_battle(campaign: CampaignWorld, ob: OverworldBattle, unit_textures: Dictionary) -> void:
	_campaign = campaign
	_bandit = null
	_overworld_battle = ob
	_unit_textures = unit_textures
	_max_squads = campaign.get_max_battle_squads()
	_max_heroes = campaign.get_max_deployed_heroes()
	_groups = campaign.get_initial_battle_groups_for_player()
	var h_init: Dictionary = campaign.get_initial_battle_heroes_for_player()
	_deployed_hero_ids = (h_init["hero_ids"] as Array[String]).duplicate()
	_commander_hero_id = String(h_init.get("commander_id", ""))
	_refresh()
	visible = true


func close_modal() -> void:
	visible = false


func _build_ui() -> void:
	var backdrop: ColorRect = ColorRect.new()
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.color = Color(0.04, 0.03, 0.03, 0.76)
	add_child(backdrop)

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var modal: PanelContainer = PanelContainer.new()
	modal.custom_minimum_size = Vector2(1240.0, 720.0)
	modal.add_theme_stylebox_override("panel", UITheme.make_panel_style(UITheme.BG_DARK, UITheme.GOLD, 3, 6, 16.0, 14.0))
	center.add_child(modal)

	var main_vb: VBoxContainer = VBoxContainer.new()
	main_vb.add_theme_constant_override("separation", 9)
	modal.add_child(main_vb)

	_lbl_title = UITheme.make_label("遭遇敌军 · 战前自由编组", 22, UITheme.GOLD)
	_lbl_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	main_vb.add_child(_lbl_title)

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

	_lbl_terrain_intel = UITheme.make_label("", 12, Color(0.76, 0.88, 0.80))
	intel_vb.add_child(_lbl_terrain_intel)

	# Romance Hero Deployment Strip (max 3 heroes, choose 1 as Battle Commander)
	var hero_panel: PanelContainer = PanelContainer.new()
	hero_panel.add_theme_stylebox_override("panel", UITheme.make_panel_style(Color(0.14, 0.12, 0.09, 0.94), UITheme.GOLD, 1, 5, 10.0, 7.0))
	main_vb.add_child(hero_panel)

	var hero_vb: VBoxContainer = VBoxContainer.new()
	hero_vb.add_theme_constant_override("separation", 5)
	hero_panel.add_child(hero_vb)

	_lbl_heroes_header = UITheme.make_label("★ 演义英雄出战位（最多 %d 人，不占常规编组上限 · 从出战英雄中指定主帅）" % _max_heroes, 13, UITheme.GOLD)
	hero_vb.add_child(_lbl_heroes_header)

	_heroes_hbox = HBoxContainer.new()
	_heroes_hbox.add_theme_constant_override("separation", 8)
	hero_vb.add_child(_heroes_hbox)

	# Quick toolbar
	var tool_hb: HBoxContainer = HBoxContainer.new()
	tool_hb.add_theme_constant_override("separation", 10)
	main_vb.add_child(tool_hb)

	_lbl_deploy_summary = UITheme.make_label("", 14, UITheme.GOLD)
	_lbl_deploy_summary.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tool_hb.add_child(_lbl_deploy_summary)

	var btn_smart: Button = UITheme.make_button("智能自动编组", Vector2(138.0, 32.0), 12)
	btn_smart.pressed.connect(func() -> void:
		if _campaign != null and _campaign.player != null:
			_groups = _campaign.player.build_default_battle_groups(_campaign.registry, _max_squads)
			_refresh()
	)
	tool_hb.add_child(btn_smart)

	var btn_clear: Button = UITheme.make_button("清空编组", Vector2(92.0, 32.0), 12)
	btn_clear.pressed.connect(func() -> void:
		_groups.clear()
		_refresh()
	)
	tool_hb.add_child(btn_clear)

	main_vb.add_child(HSeparator.new())

	# Split body: Left = Warband Ready Pool, Right = Configured Tactical Squads (up to cap)
	var cols: HBoxContainer = HBoxContainer.new()
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cols.add_theme_constant_override("separation", 14)
	main_vb.add_child(cols)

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
		elif _bandit != null:
			visible = false
			retreat_requested.emit(_bandit.id)
	)
	footer.add_child(_btn_retreat)

	_btn_auto = UITheme.make_button("坐镇指挥 · 自动结算", Vector2(205.0, 44.0), 14)
	_btn_auto.pressed.connect(func() -> void:
		if not _groups.is_empty() or not _deployed_hero_ids.is_empty():
			if _overworld_battle != null:
				visible = false
				join_auto_requested.emit(_overworld_battle.id, _groups.duplicate(true), _deployed_hero_ids.duplicate(), _commander_hero_id)
			elif _bandit != null:
				visible = false
				auto_resolve_requested.emit(_bandit.id, _groups.duplicate(true), _deployed_hero_ids.duplicate(), _commander_hero_id)
	)
	footer.add_child(_btn_auto)

	_btn_fight = UITheme.make_button("亲自指挥 · 进入 3D 战场！", Vector2(265.0, 46.0), 16)
	_btn_fight.add_theme_color_override("font_color", UITheme.GOLD)
	_btn_fight.add_theme_stylebox_override("normal", UITheme.make_panel_style(Color(0.32, 0.24, 0.12, 0.96), UITheme.GOLD, 2, 5, 10.0, 6.0))
	_btn_fight.pressed.connect(func() -> void:
		if not _groups.is_empty() or not _deployed_hero_ids.is_empty():
			if _overworld_battle != null:
				visible = false
				join_fight_requested.emit(_overworld_battle.id, _groups.duplicate(true), _deployed_hero_ids.duplicate(), _commander_hero_id)
			elif _bandit != null:
				visible = false
				fight_requested.emit(_bandit.id, _groups.duplicate(true), _deployed_hero_ids.duplicate(), _commander_hero_id)
	)
	footer.add_child(_btn_fight)


func _refresh() -> void:
	if _campaign == null or _campaign.player == null:
		return
	if _bandit == null and _overworld_battle == null:
		return
	var p: CampaignParty = _campaign.player
	var reg: DataRegistry = _campaign.registry

	_groups = p.validate_battle_groups(_groups, reg, _max_squads)
	var h_val: Dictionary = p.validate_deployed_heroes(_deployed_hero_ids, _commander_hero_id, _max_heroes)
	_deployed_hero_ids = (h_val["hero_ids"] as Array[String]).duplicate()
	_commander_hero_id = String(h_val.get("commander_id", ""))

	var deployed_str: float = _compute_groups_strength(_groups, reg) + _compute_heroes_strength(_deployed_hero_ids, p)
	if _overworld_battle != null:
		_lbl_title.text = "驰援助战：%s — 战前英雄与编组" % _overworld_battle.label_zh
		_btn_retreat.text = "放弃介入"
		_btn_auto.text = "坐镇助战 · 自动结算"
		_btn_fight.text = "亲自率军助战 · 进入 3D 战场！"

		var ally_parts: PackedStringArray = PackedStringArray()
		var ally_str: float = 0.0
		for aid in _overworld_battle.side_a_ids:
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

		var e_parts_j: PackedStringArray = PackedStringArray()
		var e_str_j: float = 0.0
		for bid in _overworld_battle.side_b_ids:
			var ep: CampaignParty = _campaign.get_ai_party(bid)
			if ep == null or not ep.is_active_on_map():
				continue
			e_str_j += ep.get_combat_strength(reg, _campaign.hero_rules)
			var e_n: int = ep.get_ready_troops() + ep.get_living_heroes().size()
			e_parts_j.append("%s（%d 人）" % [ep.name_zh, e_n])
		var combined_str: float = deployed_str + ally_str
		var odds_j: String = "联军大优" if combined_str >= e_str_j * 1.25 else ("势均力敌" if combined_str >= e_str_j * 0.85 else "敌军凶悍！")
		_lbl_enemy_intel.text = "敌军：%s   |   综合战力：我方 %.0f + 友军 %.0f = %.0f vs 敌方 %.0f（%s）" % [
			"、".join(e_parts_j), deployed_str, ally_str, combined_str, e_str_j, odds_j
		]
	else:
		_lbl_ally_intel.visible = false
		_btn_retreat.text = "尝试撤退脱离"
		_btn_auto.text = "坐镇指挥 · 自动结算"
		_btn_fight.text = "亲自指挥 · 进入 3D 战场！"

		var boss_list: Array[CampaignHero] = _bandit.get_living_heroes()
		var enemy_total_n: int = _bandit.get_total_troops() + boss_list.size()
		_lbl_title.text = "遭遇 %s（%d 人）— 战前英雄与编组" % [_bandit.name_zh, enemy_total_n]

		# Enemy breakdown & deployed combat strength comparison
		var e_parts: PackedStringArray = PackedStringArray()
		for bh in boss_list:
			e_parts.append("★%s(Lv.%d)" % [bh.name_zh, bh.level])
		for st in _bandit.troops:
			var udef: Dictionary = reg.get_unit(String(st.get("unit_id", "")))
			e_parts.append("%s ×%d" % [String(udef.get("name_zh", st["unit_id"])), int(st.get("count", 0))])
		var e_str: float = _bandit.get_combat_strength(reg, _campaign.hero_rules)
		var odds_str: String = "我方占优" if deployed_str >= e_str * 1.2 else ("势均力敌" if deployed_str >= e_str * 0.85 else "敌军凶悍！")
		var pris_n: int = _bandit.get_total_prisoners()
		var pris_tag: String = ("   |   押解俘虏 %d 人（战胜可解救！）" % pris_n) if pris_n > 0 else ""
		var cargo_preview: String = _campaign.format_party_inventory_preview(_bandit, 3)
		var cargo_tag: String = ("   |   携带物资：%s" % cargo_preview) if not cargo_preview.is_empty() else ""
		_lbl_enemy_intel.text = "敌军构成：%s   |   出战战力：我方 %.0f vs 敌方 %.0f（%s）%s%s" % [
			"、".join(e_parts), deployed_str, e_str, odds_str, pris_tag, cargo_tag
		]

	if _lbl_groups_header != null:
		var hk_start: int = _deployed_hero_ids.size() + 1
		var hk_end: int = _deployed_hero_ids.size() + _max_squads
		_lbl_groups_header.text = "常规部曲编组（快捷键 [%d]~[%d] · 组上限 %d 队 · 主帅由英雄担任）" % [hk_start, hk_end, _max_squads]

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

	var feat: Dictionary = _campaign.get_encounter_terrain_preview(_overworld_battle.pos if _overworld_battle != null else null)
	var biome_zh: String = _biome_label_zh(String(feat.get("biome", "temperate")))
	_lbl_terrain_intel.text = "当地战场环境：%s   ·   起伏 %.0f%%   ·   林木 %.0f%%   ·   %s" % [
		biome_zh,
		float(feat.get("ruggedness", 0.5)) * 100.0,
		float(feat.get("forest_density", 0.4)) * 100.0,
		"临近河谷渡口" if bool(feat.get("has_river", false)) else "开阔地形",
	]

	# Compute assigned counts per unit_id
	var assigned: Dictionary = {}
	var deployed_total: int = 0
	for g in _groups:
		var uid: String = String(g["unit_id"])
		var cnt: int = int(g["count"])
		assigned[uid] = int(assigned.get(uid, 0)) + cnt
		deployed_total += cnt

	var total_ready: int = p.get_ready_troops()
	var reserve_n: int = maxi(0, total_ready - deployed_total)
	var reserve_txt: String = ("⚠ 留守预备：%d 人不参战" % reserve_n) if reserve_n > 0 else "全员上阵"
	_lbl_deploy_summary.text = "英雄：%d/%d   |   常规编组：%d/%d 队   |   出战士兵：%d/%d 人   |   %s" % [
		_deployed_hero_ids.size(), _max_heroes, _groups.size(), _max_squads, deployed_total, total_ready, reserve_txt
	]
	_lbl_deploy_summary.add_theme_color_override("font_color", Color(0.98, 0.74, 0.34) if reserve_n > 0 else UITheme.GOLD)

	var can_start: bool = (not _groups.is_empty() or not _deployed_hero_ids.is_empty())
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
		_groups_vbox.add_child(UITheme.make_label("尚未配置出战编组：请从左侧点击「+新建组」或点击上方「智能自动编组」。", 13, UITheme.TEXT_DIM))
	else:
		for i in range(_groups.size()):
			var g: Dictionary = _groups[i]
			var uid: String = String(g["unit_id"])
			var ready: int = p.get_ready_count_for(uid)
			var free_n: int = maxi(0, ready - int(assigned.get(uid, 0)))
			_add_group_row(i, g, free_n)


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

	# If there's an existing squad of same unit_id and free_n > 0, offer quick merge
	var existing_idx: int = _find_first_group_of_unit(uid)
	if existing_idx >= 0 and free_n > 0:
		var btn_merge: Button = UITheme.make_button("+并入", Vector2(54.0, 30.0), 12)
		btn_merge.pressed.connect(func() -> void:
			_groups[existing_idx]["count"] = int(_groups[existing_idx]["count"]) + free_n
			_refresh()
		)
		hb.add_child(btn_merge)


func _add_group_row(idx: int, g: Dictionary, free_for_unit: int) -> void:
	var uid: String = String(g["unit_id"])
	var cnt: int = int(g["count"])
	var form_id: String = String(g.get("formation_id", "line"))
	var udef: Dictionary = _campaign.registry.get_unit(uid)

	var row: PanelContainer = PanelContainer.new()
	row.add_theme_stylebox_override("panel", UITheme.make_panel_style(UITheme.BG_ROW, UITheme.BORDER_MUTED, 1, 5, 8.0, 6.0))
	_groups_vbox.add_child(row)

	var hb: HBoxContainer = HBoxContainer.new()
	hb.add_theme_constant_override("separation", 6)
	row.add_child(hb)

	var hk_num: int = _deployed_hero_ids.size() + idx + 1
	var hk_lbl: Label = UITheme.make_label("[%d]" % hk_num, 14, UITheme.GOLD)
	hk_lbl.custom_minimum_size = Vector2(28.0, 0.0)
	hb.add_child(hk_lbl)

	var thumb: TextureRect = TextureRect.new()
	thumb.custom_minimum_size = Vector2(36.0, 36.0)
	thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	if _unit_textures.has(uid):
		thumb.texture = _unit_textures[uid] as Texture2D
	hb.add_child(thumb)

	var name_lbl: Label = UITheme.make_label(String(udef.get("name_zh", uid)), 13, UITheme.TEXT_MAIN)
	name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_lbl.clip_text = true
	hb.add_child(name_lbl)

	# Count adjusters (-5, -1, label, +1, +5, 满)
	var btn_m5: Button = UITheme.make_button("-5", Vector2(30.0, 28.0), 11)
	btn_m5.disabled = (cnt <= 1)
	btn_m5.pressed.connect(func() -> void: _adjust_group_count(idx, -5))
	hb.add_child(btn_m5)

	var btn_m1: Button = UITheme.make_button("-", Vector2(26.0, 28.0), 12)
	btn_m1.disabled = (cnt <= 1)
	btn_m1.pressed.connect(func() -> void: _adjust_group_count(idx, -1))
	hb.add_child(btn_m1)

	var cnt_lbl: Label = UITheme.make_label("%d人" % cnt, 13, UITheme.TEXT_MAIN)
	cnt_lbl.custom_minimum_size = Vector2(44.0, 0.0)
	cnt_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hb.add_child(cnt_lbl)

	var btn_p1: Button = UITheme.make_button("+", Vector2(26.0, 28.0), 12)
	btn_p1.disabled = (free_for_unit <= 0)
	btn_p1.pressed.connect(func() -> void: _adjust_group_count(idx, 1))
	hb.add_child(btn_p1)

	var btn_p5: Button = UITheme.make_button("+5", Vector2(30.0, 28.0), 11)
	btn_p5.disabled = (free_for_unit <= 0)
	btn_p5.pressed.connect(func() -> void: _adjust_group_count(idx, 5))
	hb.add_child(btn_p5)

	# Formation OptionButton
	var opt_form: OptionButton = OptionButton.new()
	opt_form.custom_minimum_size = Vector2(74.0, 28.0)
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

	# Split 50/50 button for quick tactical wing splitting
	var btn_split: Button = UITheme.make_button("拆分", Vector2(44.0, 28.0), 11)
	btn_split.disabled = (cnt < 2 or _groups.size() >= _max_squads)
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
			_refresh()
	)
	hb.add_child(btn_dn)

	var btn_del: Button = UITheme.make_button("×", Vector2(26.0, 28.0), 12)
	btn_del.pressed.connect(func() -> void:
		_groups.remove_at(idx)
		_refresh()
	)
	hb.add_child(btn_del)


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
	_refresh()


func _adjust_group_count(idx: int, delta: int) -> void:
	if idx < 0 or idx >= _groups.size() or _campaign == null or _campaign.player == null:
		return
	var uid: String = String(_groups[idx]["unit_id"])
	var cur: int = int(_groups[idx]["count"])
	if delta > 0:
		var total_ready: int = _campaign.player.get_ready_count_for(uid)
		var total_used: int = 0
		for g in _groups:
			if String(g["unit_id"]) == uid:
				total_used += int(g["count"])
		var free_n: int = maxi(0, total_ready - total_used)
		delta = mini(delta, free_n)
	var next_c: int = maxi(1, cur + delta)
	_groups[idx]["count"] = next_c
	_refresh()


func _split_group(idx: int) -> void:
	if idx < 0 or idx >= _groups.size() or _groups.size() >= _max_squads:
		return
	var orig: Dictionary = _groups[idx]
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
		var cnt: int = int(g.get("count", 0))
		if cnt <= 0:
			continue
		var udef: Dictionary = reg.get_unit(String(g.get("unit_id", "")))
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
