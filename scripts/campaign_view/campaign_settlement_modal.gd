class_name CampaignSettlementModal
extends Control
## Settlement interaction modal for Villages (T1 recruitment), Castles, and Towns
## (Unified Bannerlord-style 3-Category Dynamic Market [Food/Trade/Mount] with Click=1/Shift=5/Ctrl=All,
## Tavern Companions/Mercenaries/Ransom/Rest, and Mercenary Bounties).

signal closed()
signal state_changed()
signal rest_started(settlement_id: String)
signal encyclopedia_requested(entry_key: String)

var _campaign: CampaignWorld = null
var _settlement: CampaignSettlement = null
var _unit_textures: Dictionary = {}

var _town_tab: String = "market"
var _market_cat: String = "all"  # "all" | "food" | "trade" | "mount"

var _lbl_title: Label
var _lbl_subtitle: Label
var _lbl_feedback: Label
var _body_container: VBoxContainer
var _modal_panel: PanelContainer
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
	_town_tab = "overview" if settlement.kind == "castle" else "market"
	_market_cat = "all"
	_saved_buy_scroll_v = 0
	_saved_sell_scroll_v = 0
	_refresh()
	visible = true


func _set_feedback(text: String) -> void:
	_lbl_feedback.text = text
	_lbl_feedback.visible = not text.is_empty()


func close_modal() -> void:
	visible = false
	closed.emit()


func _build_ui() -> void:
	var backdrop: ColorRect = ColorRect.new()
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.color = Color(0.04, 0.03, 0.03, 0.72)
	add_child(backdrop)

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var modal: PanelContainer = PanelContainer.new()
	_modal_panel = modal
	modal.custom_minimum_size = Vector2(1240.0, 710.0)
	modal.add_theme_stylebox_override("panel", UITheme.make_panel_style(UITheme.BG_DARK, UITheme.GOLD, 3, 6, 16.0, 14.0))
	center.add_child(modal)

	var vb: VBoxContainer = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 8)
	modal.add_child(vb)

	var header: HBoxContainer = HBoxContainer.new()
	vb.add_child(header)
	_lbl_title = UITheme.make_label("定居点", 24, UITheme.GOLD)
	_lbl_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_lbl_title)

	var encyclopedia: Button = UITheme.make_button("查看百科", Vector2(98.0, 34.0), 13)
	encyclopedia.name = "SettlementEncyclopediaButton"
	encyclopedia.pressed.connect(func() -> void:
		encyclopedia_requested.emit("settlement:" + _settlement.id)
	)
	header.add_child(encyclopedia)

	var btn_leave: Button = UITheme.make_button("离开定居点 (Esc)", Vector2(150.0, 36.0), 13)
	btn_leave.pressed.connect(close_modal)
	header.add_child(btn_leave)

	_lbl_subtitle = UITheme.make_label("", 13, UITheme.TEXT_DIM)
	_lbl_subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(_lbl_subtitle)

	_lbl_feedback = UITheme.make_label("", 13, Color(0.96, 0.84, 0.36))
	vb.add_child(_lbl_feedback)

	vb.add_child(HSeparator.new())

	_body_container = VBoxContainer.new()
	_body_container.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body_container.add_theme_constant_override("separation", 8)
	vb.add_child(_body_container)


func _refresh() -> void:
	if _campaign == null or _settlement == null:
		return
	var s: CampaignSettlement = _settlement
	var p: CampaignParty = _campaign.player
	var mods: Dictionary = _campaign.get_player_modifiers()
	var cat: ItemCatalog = _campaign.item_catalog
	var fdef: Dictionary = _campaign.registry.get_faction(s.faction_id)
	var fname: String = String(fdef.get("name_zh", s.faction_id))
	var kind_zh: String = "大城镇" if s.kind == "town" else ("要塞城堡" if s.kind == "castle" else "村庄")
	var used_w: float = p.get_inventory_weight(cat)
	var max_w: float = p.get_carry_capacity(cat, mods)

	var region_tag: String = (" · " + s.region_zh) if not s.region_zh.is_empty() else ""
	_lbl_title.text = "%s（%s · %s%s）" % [s.name_zh, kind_zh, fname, region_tag]
	_lbl_subtitle.text = "%s  |  第纳尔：%d  ·  兵力：%d/%d（伤%d）  ·  负重：%.0f/%.0f%s  ·  军粮：%.1f天（%d种）" % [
		s.description_zh,
		p.gold,
		p.get_total_troops(), p.get_party_limit(_campaign.rules, mods), p.get_wounded_troops(),
		used_w, max_w, " [超重!]" if used_w > max_w + 0.01 else "",
		p.get_food_days_remaining(_campaign.rules, cat, mods, _campaign.waiting_in_camp),
		p.get_food_variety_count(cat),
	]

	if _buy_scroll != null and is_instance_valid(_buy_scroll):
		_saved_buy_scroll_v = _buy_scroll.scroll_vertical
	if _sell_scroll != null and is_instance_valid(_sell_scroll):
		_saved_sell_scroll_v = _sell_scroll.scroll_vertical
	_buy_scroll = null
	_sell_scroll = null
	_garrison_scrolls.clear()

	for ch in _body_container.get_children():
		_body_container.remove_child(ch)
		ch.queue_free()

	if s.kind == "village":
		if _town_tab == "construction":
			_add_affair_button(_body_container, "返回村庄", true, "", func() -> void:
				_open_settlement_tab("market")
			)
			CampaignSettlementEconomyPanel.build_construction(_body_container, _campaign, s, _after_economy_action)
		else:
			if _can_manage_fief():
				_add_affair_button(_body_container, "封地建设", true, "", func() -> void:
					_open_settlement_tab("construction")
				, true)
			_build_village_body(mods)
			_build_affairs_section()
	else:
		_build_fortified_body(mods)
	# Give market and garrison lists room to scroll without overflowing the viewport.
	var vp: Vector2 = get_viewport().get_visible_rect().size if is_inside_tree() else Vector2(1280.0, 720.0)
	if s.kind == "town":
		_modal_panel.custom_minimum_size = Vector2(minf(1240.0, maxf(880.0, vp.x - 36.0)), minf(710.0, maxf(560.0, vp.y - 36.0)))
	else:
		var height: float = minf(596.0 if _town_tab == "construction" else 500.0, vp.y - 36.0) if _town_tab in ["garrison", "construction"] else 0.0
		_modal_panel.custom_minimum_size = Vector2(minf(1000.0, maxf(760.0, vp.x - 36.0)), height)
	_modal_panel.reset_size()
	if _buy_scroll != null or _sell_scroll != null:
		call_deferred("_restore_market_scrolls", _saved_buy_scroll_v, _saved_sell_scroll_v)


func _restore_market_scrolls(buy_v: int, sell_v: int) -> void:
	if _buy_scroll != null and is_instance_valid(_buy_scroll):
		_buy_scroll.scroll_vertical = buy_v
	if _sell_scroll != null and is_instance_valid(_sell_scroll):
		_sell_scroll.scroll_vertical = sell_v


func _build_village_body(mods: Dictionary) -> void:
	var s: CampaignSettlement = _settlement
	var p: CampaignParty = _campaign.player
	var udef: Dictionary = _campaign.registry.get_unit(s.recruits_unit_id)
	var eff_cost: int = _campaign.get_effective_village_recruit_cost(s)
	var cap: int = p.get_party_limit(_campaign.rules, mods)

	var card: PanelContainer = PanelContainer.new()
	card.add_theme_stylebox_override("panel", UITheme.make_panel_style(UITheme.BG_PANEL, UITheme.GOLD, 2, 6, 16.0, 14.0))
	_body_container.add_child(card)

	var hb: HBoxContainer = HBoxContainer.new()
	hb.add_theme_constant_override("separation", 16)
	card.add_child(hb)

	var thumb: TextureRect = TextureRect.new()
	thumb.custom_minimum_size = Vector2(92.0, 92.0)
	thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	if _unit_textures.has(s.recruits_unit_id):
		thumb.texture = _unit_textures[s.recruits_unit_id] as Texture2D
	hb.add_child(thumb)

	var info_vb: VBoxContainer = VBoxContainer.new()
	info_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info_vb.add_theme_constant_override("separation", 6)
	hb.add_child(info_vb)

	info_vb.add_child(UITheme.make_label(
		"招募志愿兵：T%d %s（当前可招：%d / %d 人）" % [
			int(udef.get("tier", 1)), String(udef.get("name_zh", s.recruits_unit_id)), s.recruits_available, s.recruits_max,
		],
		18, UITheme.GOLD
	))
	info_vb.add_child(UITheme.make_label(
		"招募费：%d 第纳尔/人   |   周薪：%d 第纳尔/人   |   HP %.0f · 甲 %.0f · 攻 %.0f" % [
			eff_cost,
			CampaignParty.get_unit_weekly_wage(udef, _campaign.rules),
			float(udef.get("hp", 72.0)), float(udef.get("armor", 6.0)), float(udef.get("attack_damage", 13.0)),
		],
		13, UITheme.TEXT_MAIN
	))
	info_vb.add_child(UITheme.make_label(
		"提示：每日村庄都会补充志愿兵。作战或每日操练积累经验后，可在「部队管理 (P)」沿王国兵种树自由进阶（骑兵无需战马但进阶费与周薪更高）。",
		12, UITheme.TEXT_DIM
	))

	var btn_vb: VBoxContainer = VBoxContainer.new()
	btn_vb.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_vb.add_theme_constant_override("separation", 8)
	hb.add_child(btn_vb)

	var btn_r1: Button = UITheme.make_button("招募 1 人（%d 第纳尔）" % eff_cost, Vector2(196.0, 38.0), 14)
	var recruit_blocked: bool = _campaign.is_settlement_raided(s) or _campaign.is_faction_hostile_to_player(s.faction_id)
	btn_r1.disabled = (recruit_blocked or s.recruits_available <= 0 or p.gold < eff_cost or p.get_total_troops() >= cap)
	if recruit_blocked:
		btn_r1.tooltip_text = "村庄遭劫或敌对，无人应募"
	btn_r1.pressed.connect(func() -> void:
		var res: Dictionary = _campaign.recruit_from_village(s.id, 1)
		_set_feedback(("招募了 %d 名 %s！" % [int(res["recruited"]), String(res["unit_name_zh"])]) if bool(res.get("ok", false)) else String(res.get("reason", "")))
		state_changed.emit()
		_refresh()
	)
	btn_vb.add_child(btn_r1)

	var max_possible: int = mini(s.recruits_available, mini(maxi(0, cap - p.get_total_troops()), p.gold / maxi(1, eff_cost)))
	var btn_all: Button = UITheme.make_button("全部招募（%d 人 · %d 金）" % [max_possible, max_possible * eff_cost], Vector2(196.0, 38.0), 13)
	btn_all.disabled = (max_possible <= 0 or recruit_blocked)
	btn_all.add_theme_color_override("font_color", UITheme.GOLD)
	btn_all.pressed.connect(func() -> void:
		var res: Dictionary = _campaign.recruit_from_village(s.id, s.recruits_available)
		_set_feedback(("招募了 %d 名 %s！" % [int(res["recruited"]), String(res["unit_name_zh"])]) if bool(res.get("ok", false)) else String(res.get("reason", "")))
		state_changed.emit()
		_refresh()
	)
	btn_vb.add_child(btn_all)


func _build_fortified_body(mods: Dictionary) -> void:
	var tab_hb: HBoxContainer = HBoxContainer.new()
	tab_hb.add_theme_constant_override("separation", 10)
	_body_container.add_child(tab_hb)

	var court_label: String = "王廷 · 委托" if _settlement.kind == "town" else "要塞 · 委托"
	if _has_court_highlight():
		court_label += " ★"
	var tabs: Array[Array] = [["overview", court_label]]
	if _settlement.kind == "town":
		tabs = [
			["market", "城镇市场（军粮 · 特产 · 坐骑）"],
			["tavern", "酒馆 · 旅店"],
			["bounty", "佣兵行会 · 清剿悬赏"],
			["court", court_label],
		]
	tabs.append(["garrison", "驻军"])
	if _can_manage_fief():
		tabs.append(["construction", "封地建设"])
	if _settlement.kind == "town" and not _campaign.is_tutorial_campaign:
		tabs.append(["business", "工坊 · 商队"])
	for tspec in tabs:
		var tid: String = String(tspec[0])
		var btn: Button = UITheme.make_button(String(tspec[1]), Vector2(0.0, 34.0), 13)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if _town_tab == tid:
			btn.add_theme_color_override("font_color", UITheme.GOLD)
			UITheme.apply_button_tint(btn, Color(0.28, 0.22, 0.14, 0.96), UITheme.GOLD, 2, 8.0, 4.0)
		btn.pressed.connect(_open_settlement_tab.bind(tid))
		tab_hb.add_child(btn)

	if _town_tab == "market" or _town_tab == "overview":
		_build_siege_action()

	match _town_tab:
		"market": _build_town_market_tab(mods)
		"tavern": _build_town_tavern_tab(mods)
		"bounty": _build_town_bounty_tab(mods)
		"court": _build_affairs_section()
		"garrison": _build_garrison_tab(mods)
		"construction": CampaignSettlementEconomyPanel.build_construction(_body_container, _campaign, _settlement, _after_economy_action)
		"business": CampaignSettlementEconomyPanel.build_business(_body_container, _campaign, _settlement, _after_economy_action)
		"overview":
			_build_castle_body()
			_build_affairs_section()


func _can_manage_fief() -> bool:
	return not _campaign.is_tutorial_campaign and _settlement.owner_lord_id == _campaign.player.id


func _open_settlement_tab(id: String) -> void:
	_town_tab = id
	_set_feedback("")
	_refresh()


func _after_economy_action(result: Dictionary, success: String) -> void:
	_set_feedback(success if bool(result["ok"]) else String(result["reason_zh"]))
	state_changed.emit()
	_refresh()


func _build_siege_action() -> void:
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
	card.add_theme_stylebox_override("panel", UITheme.make_panel_style(UITheme.BG_PANEL, UITheme.BORDER_MUTED, 1, 5, 12.0, 8.0))
	_body_container.add_child(card)
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	card.add_child(row)
	var text: VBoxContainer = VBoxContainer.new()
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(text)
	var title: String = "敌方据点 · " + _campaign.garrison.intel_text(_campaign, s)
	if present:
		var attacker: String = String(siege["attacker_faction"])
		var attacker_name: String = String(_campaign.registry.get_faction(attacker).get("name_zh", attacker))
		title = "%s正向此处进军" % attacker_name if siege["state"] == "march" else "%s正在围攻此地" % attacker_name
	text.add_child(UITheme.make_label(title, 15, UITheme.GOLD))
	var description: String = String(check.get("reason_zh", ""))
	if viewing_defense:
		description = "据点守军正在备战。"
	elif is_here:
		description = "你的部队已在围城营地。"
	elif enabled:
		description = "加入友军营地。准备就绪后，可参加总攻。" if allied else "扎营准备云梯，期间会消耗军粮。"
	var summary: Label = UITheme.make_label(description, 13, UITheme.TEXT_DIM)
	text.add_child(summary)
	var action: String = "查看围城战况" if viewing_defense else ("返回围城营地" if is_here else ("加入围城" if allied else "扎营围城"))
	var btn: Button = UITheme.make_button(action, Vector2(152.0, 40.0), 15)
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
	row.add_child(btn)


func _build_garrison_tab(mods: Dictionary) -> void:
	var check: Dictionary = _campaign.garrison.transfer_check(_campaign, _settlement)
	var blocked: String = String(check.get("reason_zh", "")) if not bool(check["ok"]) else ""
	var help: String = "存取以兵种为单位。伤员优先转移；「全部」按剩余位置尽量转移。"
	_body_container.add_child(UITheme.make_label(help if blocked.is_empty() else blocked, 13, UITheme.TEXT_DIM))

	var cols: HBoxContainer = HBoxContainer.new()
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cols.add_theme_constant_override("separation", 12)
	_body_container.add_child(cols)
	var party_limit: int = _campaign.player.get_party_limit(_campaign.rules, mods)
	var garrison_limit: int = _campaign.garrison.capacity(_campaign, _settlement)
	_build_garrison_column(cols, true, blocked, party_limit, garrison_limit)
	_build_garrison_column(cols, false, blocked, party_limit, garrison_limit)


func _build_garrison_column(cols: HBoxContainer, deposit: bool, blocked: String, party_limit: int, garrison_limit: int) -> void:
	var party: CampaignParty = _campaign.player
	var s: CampaignSettlement = _settlement
	var party_total: int = party.get_total_troops()
	var garrison_total: int = s.get_garrison_total()
	var inspected: bool = deposit or _campaign.garrison.can_inspect(_campaign, s)
	var room: int = maxi(0, garrison_limit - garrison_total if deposit else party_limit - party_total)
	var title: String = "你的战团  %d / %d" % [party_total, party_limit] if deposit else "驻军  %d / %d" % [garrison_total, garrison_limit]
	if not inspected:
		title = _campaign.garrison.intel_text(_campaign, s)

	var card: PanelContainer = PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.add_theme_stylebox_override("panel", UITheme.make_panel_style(UITheme.BG_PANEL, UITheme.BORDER_MUTED, 1, 5, 12.0, 10.0))
	cols.add_child(card)
	var body: VBoxContainer = VBoxContainer.new()
	body.add_theme_constant_override("separation", 8)
	card.add_child(body)
	body.add_child(UITheme.make_label(title, 16, UITheme.GOLD))
	body.add_child(HSeparator.new())
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(scroll)
	_garrison_scrolls.append(scroll)
	var rows: VBoxContainer = VBoxContainer.new()
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows.add_theme_constant_override("separation", 6)
	scroll.add_child(rows)
	if not inspected:
		rows.add_child(UITheme.make_label("无法查看敌方驻军名册。", 13, UITheme.TEXT_DIM))
		return
	var stacks: Array[Dictionary] = party.troops if deposit else s.garrison_troops
	if stacks.is_empty():
		rows.add_child(UITheme.make_label("没有士兵。", 13, UITheme.TEXT_DIM))
	for stack in stacks:
		_add_garrison_row(rows, stack, deposit, room, blocked)


func _add_garrison_row(rows: VBoxContainer, stack: Dictionary, deposit: bool, room: int, blocked: String) -> void:
	var unit_id: String = String(stack["unit_id"])
	var unit: Dictionary = _campaign.registry.get_unit(unit_id)
	var count: int = int(stack["count"])
	var wounded: int = int(stack["wounded"])
	var unit_name: String = String(unit.get("name_zh", unit_id))
	var card: PanelContainer = PanelContainer.new()
	card.add_theme_stylebox_override("panel", UITheme.make_panel_style(UITheme.BG_ROW, UITheme.BORDER_MUTED, 1, 4, 8.0, 5.0))
	rows.add_child(card)
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	card.add_child(row)
	var portrait: TextureRect = TextureRect.new()
	portrait.custom_minimum_size = Vector2(32.0, 34.0)
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	portrait.texture = _unit_textures.get(unit_id) as Texture2D
	row.add_child(portrait)
	var info: VBoxContainer = VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(info)
	info.add_child(UITheme.make_label("T%d %s" % [int(unit.get("tier", 1)), unit_name], 14))
	info.add_child(UITheme.make_label("%d 人%s" % [count, " · 伤 %d" % wounded if wounded > 0 else ""], 12, UITheme.TEXT_DIM))

	var action: String = "存入" if deposit else "取出"
	var available: int = mini(count, room)
	var amounts: Array[int] = [1, 10, available]
	var captions: Array[String] = ["%s 1" % action, "10", "最多 %d" % available if available > 0 and available < count else "全部"]
	for i in range(amounts.size()):
		var quantity: int = amounts[i]
		var btn: Button = UITheme.make_button(captions[i], Vector2(58.0, 29.0), 13)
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
	for scroll in _garrison_scrolls:
		positions.append(scroll.scroll_vertical)
	_set_feedback("已%s %d 名%s。" % ["存入" if deposit else "取出", int(res["count"]), unit_name])
	state_changed.emit()
	_refresh()
	for i in range(positions.size()):
		_garrison_scrolls[i].set_deferred("scroll_vertical", positions[i])


func _build_town_market_tab(mods: Dictionary) -> void:
	var s: CampaignSettlement = _settlement
	var p: CampaignParty = _campaign.player
	var cat: ItemCatalog = _campaign.item_catalog

	# Category filter + Trade skill status strip
	var filter_hb: HBoxContainer = HBoxContainer.new()
	filter_hb.add_theme_constant_override("separation", 8)
	_body_container.add_child(filter_hb)

	var cats: Array[Array] = [
		["all", "全品类"],
		["food", "军粮（非酒类）"],
		["trade", "贸易特产（含酒类）"],
		["mount", "坐骑与驮畜"],
	]
	for cspec in cats:
		var cid: String = String(cspec[0])
		var active: bool = (_market_cat == cid)
		var btn_c: Button = UITheme.make_button(String(cspec[1]), Vector2(138.0, 28.0), 12)
		if active:
			btn_c.add_theme_color_override("font_color", UITheme.GOLD)
			UITheme.apply_button_tint(btn_c, Color(0.26, 0.20, 0.13, 0.96), UITheme.GOLD, 2, 6.0, 3.0)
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

	# Split Market View: Left = Town Stock (Buy), Right = Player Inventory (Sell)
	var cols: HBoxContainer = HBoxContainer.new()
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cols.add_theme_constant_override("separation", 12)
	_body_container.add_child(cols)

	# Left Pane: Buy from Town
	var buy_panel: PanelContainer = PanelContainer.new()
	buy_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	buy_panel.add_theme_stylebox_override("panel", UITheme.make_panel_style(UITheme.BG_PANEL, UITheme.BORDER_MUTED, 1, 5, 10.0, 8.0))
	cols.add_child(buy_panel)

	var buy_vb: VBoxContainer = VBoxContainer.new()
	buy_vb.add_theme_constant_override("separation", 6)
	buy_panel.add_child(buy_vb)
	buy_vb.add_child(UITheme.make_label("城镇货栈 · 买入（买得越多当地单价越涨）", 14, UITheme.GOLD))

	var buy_scroll: ScrollContainer = ScrollContainer.new()
	buy_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	buy_vb.add_child(buy_scroll)
	_buy_scroll = buy_scroll
	var buy_list: VBoxContainer = VBoxContainer.new()
	buy_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	buy_list.add_theme_constant_override("separation", 4)
	buy_scroll.add_child(buy_list)

	for spec in cat.get_items_by_category(_market_cat):
		var iid: String = String(spec.get("id", ""))
		var stock: int = s.get_market_stock(iid)
		var buy_p: int = s.get_item_buy_price(spec, cat, mods)
		var hint: Dictionary = s.get_price_hint(spec, cat, true, mods)
		_add_market_buy_row(buy_list, s, spec, stock, buy_p, hint)

	# Right Pane: Sell from Player Inventory
	var sell_panel: PanelContainer = PanelContainer.new()
	sell_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sell_panel.add_theme_stylebox_override("panel", UITheme.make_panel_style(UITheme.BG_PANEL, UITheme.BORDER_MUTED, 1, 5, 10.0, 8.0))
	cols.add_child(sell_panel)

	var sell_vb: VBoxContainer = VBoxContainer.new()
	sell_vb.add_theme_constant_override("separation", 6)
	sell_panel.add_child(sell_vb)
	sell_vb.add_child(UITheme.make_label("战团行囊 · 卖出（卖得越多当地收价越跌）", 14, UITheme.GOLD))

	var sell_scroll: ScrollContainer = ScrollContainer.new()
	sell_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sell_vb.add_child(sell_scroll)
	_sell_scroll = sell_scroll
	var sell_list: VBoxContainer = VBoxContainer.new()
	sell_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sell_list.add_theme_constant_override("separation", 4)
	sell_scroll.add_child(sell_list)

	var owned_rows: int = 0
	for spec in cat.get_items_by_category(_market_cat):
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
	row.add_theme_stylebox_override("panel", UITheme.make_panel_style(UITheme.BG_ROW, UITheme.BORDER_MUTED, 1, 4, 7.0, 4.0))
	parent.add_child(row)

	var hb: HBoxContainer = HBoxContainer.new()
	hb.add_theme_constant_override("separation", 6)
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

	var btn_buy: Button = UITheme.make_button("买 %d金%s" % [buy_p, hint_txt], Vector2(156.0, 28.0), 11)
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
	row.add_theme_stylebox_override("panel", UITheme.make_panel_style(UITheme.BG_ROW, UITheme.BORDER_MUTED, 1, 4, 7.0, 4.0))
	parent.add_child(row)

	var hb: HBoxContainer = HBoxContainer.new()
	hb.add_theme_constant_override("separation", 6)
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

	var btn_sell: Button = UITheme.make_button("卖 +%d金%s" % [sell_p, hint_txt], Vector2(156.0, 28.0), 11)
	btn_sell.add_theme_color_override("font_color", p_col)
	btn_sell.tooltip_text = "左键：卖 1 · Shift+点击：卖 5 · Ctrl+点击：全部卖出"
	btn_sell.pressed.connect(func() -> void:
		var req_n: int = CampaignPartyModal.resolve_upgrade_batch_count(
			owned,
			Input.is_key_pressed(KEY_CTRL),
			Input.is_key_pressed(KEY_SHIFT)
		)
		var res: Dictionary = _campaign.sell_item_to_town(s.id, iid, req_n)
		_set_feedback(("售出 %d 份 %s（+%d 第纳尔）！" % [int(res["sold"]), String(res["item_name_zh"]), int(res["gold_earned"])]) if bool(res.get("ok", false)) else String(res.get("reason", "")))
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
	c1.add_theme_stylebox_override("panel", UITheme.make_panel_style(UITheme.BG_PANEL, UITheme.BORDER_MUTED, 1, 5, 12.0, 10.0))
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
		_set_feedback(("赎卖 %d 名俘虏，获得 +%d 第纳尔！" % [int(res["prisoners_sold"]), int(res["gold_earned"])]) if bool(res.get("ok", false)) else String(res.get("reason", "")))
		state_changed.emit()
		_refresh()
	)
	c1_vb.add_child(btn_ransom)

	var rest_cost: int = _campaign.get_effective_town_rest_cost()
	var needs_rest: bool = (p.get_wounded_troops() > 0 or p.has_any_wounded_hero() or p.morale < 88.0)
	var btn_rest: Button = UITheme.make_button(
		("旅店休养伤员与英雄（%d 第纳尔/天 · 医官/工程师加速）" % rest_cost) if needs_rest else "全员士兵与英雄健康（无需休养）",
		Vector2(0.0, 36.0), 12
	)
	btn_rest.disabled = (not needs_rest or p.gold < rest_cost)
	btn_rest.pressed.connect(func() -> void:
		var res: Dictionary = _campaign.start_resting_in_town(s.id)
		if bool(res.get("ok", false)):
			visible = false
			rest_started.emit(s.id)
		else:
			_set_feedback(String(res.get("reason", "")))
	)
	c1_vb.add_child(btn_rest)

	c1_vb.add_child(HSeparator.new())
	c1_vb.add_child(UITheme.make_label("酒馆待雇佣兵（骑兵招募费与周薪更高）：", 13, UITheme.GOLD))
	if s.tavern_mercenaries.is_empty():
		c1_vb.add_child(UITheme.make_label("今日酒馆暂无待雇佣兵，明日再来查看。", 12, UITheme.TEXT_DIM))
	else:
		var cap: int = p.get_party_limit(_campaign.rules, mods)
		for i in range(s.tavern_mercenaries.size()):
			var offer: Dictionary = s.tavern_mercenaries[i]
			var uid: String = String(offer.get("unit_id", ""))
			var cnt: int = int(offer.get("count", 0))
			var cost_u: int = maxi(10, int(round(float(offer.get("cost_per_unit", 65)) * float(mods.get("recruit_cost_mult", 1.0)))))
			var udef: Dictionary = _campaign.registry.get_unit(uid)
			var mnt_tag: String = " [骑兵]" if bool(udef.get("mounted", false)) else ""
			var mrow: HBoxContainer = HBoxContainer.new()
			mrow.add_theme_constant_override("separation", 6)
			c1_vb.add_child(mrow)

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
				_set_feedback(("雇佣了 %d 名 %s！" % [int(res["hired"]), String(res["unit_name_zh"])]) if bool(res.get("ok", false)) else String(res.get("reason", "")))
				state_changed.emit()
				_refresh()
			)
			mrow.add_child(btn_h1)

	# Right: Tavern Companions (Heroes & Party Role Specialists)
	var c2: PanelContainer = PanelContainer.new()
	c2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c2.add_theme_stylebox_override("panel", UITheme.make_panel_style(UITheme.BG_PANEL, UITheme.GOLD, 1, 5, 12.0, 10.0))
	cols.add_child(c2)

	var c2_vb: VBoxContainer = VBoxContainer.new()
	c2_vb.add_theme_constant_override("separation", 8)
	c2.add_child(c2_vb)
	c2_vb.add_child(UITheme.make_label("酒馆知名同伴（英雄 · 可任斥候/军需官/医官/工程师）", 15, UITheme.GOLD))
	if s.tavern_companions.is_empty():
		c2_vb.add_child(UITheme.make_label("本城酒馆目前暂无可招募的英雄同伴，可走访大陆其他大城镇寻访英才。", 12, UITheme.TEXT_DIM))
	else:
		var comp_scroll: ScrollContainer = ScrollContainer.new()
		comp_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		c2_vb.add_child(comp_scroll)
		var comp_list: VBoxContainer = VBoxContainer.new()
		comp_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		comp_list.add_theme_constant_override("separation", 6)
		comp_scroll.add_child(comp_list)

		for ch_hero in s.tavern_companions:
			var h_box: PanelContainer = PanelContainer.new()
			h_box.add_theme_stylebox_override("panel", UITheme.make_panel_style(UITheme.BG_ROW, UITheme.BORDER_MUTED, 1, 4, 8.0, 6.0))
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
				_set_feedback(("英雄同伴 %s 已加入战团！可按 C 任命战团职务。" % String(res["hero_name_zh"])) if bool(res.get("ok", false)) else String(res.get("reason", "")))
				state_changed.emit()
				_refresh()
			)
			h_hb.add_child(btn_hire_h)


func _build_town_bounty_tab(_mods: Dictionary) -> void:
	var s: CampaignSettlement = _settlement
	var card: PanelContainer = PanelContainer.new()
	card.add_theme_stylebox_override("panel", UITheme.make_panel_style(UITheme.BG_PANEL, UITheme.GOLD, 1, 5, 16.0, 14.0))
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
			var btn_claim: Button = UITheme.make_button("交付悬赏 · 领取赏金！", Vector2(240.0, 42.0), 14)
			btn_claim.add_theme_color_override("font_color", UITheme.GOLD)
			btn_claim.pressed.connect(func() -> void:
				var res: Dictionary = _campaign.turn_in_bounty(s.id)
				_set_feedback(("悬赏交付！获得 +%d 第纳尔，+%d 声望！" % [int(res["gold_earned"]), int(res["renown_earned"])]) if bool(res.get("ok", false)) else String(res.get("reason", "")))
				state_changed.emit()
				_refresh()
			)
			c3_vb.add_child(btn_claim)
		else:
			c3_vb.add_child(UITheme.make_label(
				"已达成！请返回 %s 领取赏金。" % String(ab.get("issuer_name_zh", "")) if done else "在大地图击溃目标区域盗匪即可推进进度。",
				12, UITheme.TEXT_DIM
			))
	elif not s.offered_bounty.is_empty():
		var ob: Dictionary = s.offered_bounty
		var oinfo: Label = UITheme.make_label(
			"城镇长官发布了一份佣兵清剿委托：\n\n目标：击溃 %d 股%s\n报酬：%d 第纳尔 + %d 声望\n\n完成委托可快速积累军费并提升佣兵团声望与统御经验。" % [
				int(ob.get("required", 2)), String(ob.get("target_label_zh", "盗匪")),
				int(ob.get("reward_gold", 400)), int(ob.get("reward_renown", 14)),
			],
			14, UITheme.TEXT_MAIN
		)
		oinfo.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		c3_vb.add_child(oinfo)

		var btn_accept: Button = UITheme.make_button("接取悬赏令", Vector2(220.0, 42.0), 14)
		btn_accept.add_theme_color_override("font_color", UITheme.GOLD)
		btn_accept.pressed.connect(func() -> void:
			var res: Dictionary = _campaign.accept_town_bounty(s.id)
			_set_feedback("已接取 %s 的清剿悬赏令！" % s.name_zh if bool(res.get("ok", false)) else String(res.get("reason", "")))
			state_changed.emit()
			_refresh()
		)
		c3_vb.add_child(btn_accept)
	else:
		c3_vb.add_child(UITheme.make_label("今日行会暂无新的悬赏委托，次日将刷新。", 12, UITheme.TEXT_DIM))

	# Town Notable & Resident Neutral Dignitaries (Worldbuilding Chronicle Panel)
	var dignitaries: Array[Dictionary] = _campaign.get_settlement_dignitaries(s.id)
	if not s.notable.is_empty() or not dignitaries.is_empty():
		var lore_card: PanelContainer = PanelContainer.new()
		lore_card.size_flags_vertical = Control.SIZE_EXPAND_FILL
		lore_card.add_theme_stylebox_override("panel", UITheme.make_panel_style(UITheme.BG_PANEL, UITheme.BORDER_MUTED, 1, 5, 16.0, 12.0))
		_body_container.add_child(lore_card)

		var l_scroll: ScrollContainer = ScrollContainer.new()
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
		for dig in dignitaries:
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
	card.add_theme_stylebox_override("panel", UITheme.make_panel_style(UITheme.BG_PANEL, UITheme.BORDER_MUTED, 2, 6, 16.0, 14.0))
	_body_container.add_child(card)

	var vb: VBoxContainer = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	card.add_child(vb)
	vb.add_child(UITheme.make_label("军事要塞 — %s%s" % [s.name_zh, ("（" + s.region_zh + "）") if not s.region_zh.is_empty() else ""], 18, UITheme.GOLD))
	var gov_c: String = String(fdef.get("government_zh", ""))
	var rul_c: String = String(fdef.get("ruler_zh", ""))
	var desc: Label = UITheme.make_label(
		"所属势力：%s%s\n\n要塞志：%s\n\n势力概况：%s" % [
			String(fdef.get("name_zh", s.faction_id)),
			("（%s · %s）" % [gov_c, rul_c]) if not gov_c.is_empty() else "",
			s.description_zh,
			String(fdef.get("description_zh", "")),
		],
		14, UITheme.TEXT_MAIN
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


func _after_affair(res: Dictionary, ok_text: String) -> void:
	_set_feedback(ok_text if bool(res.get("ok", false)) else String(res.get("reason", "")))
	state_changed.emit()
	_refresh()


func _build_affairs_section() -> void:
	var s: CampaignSettlement = _settlement
	var cw: CampaignWorld = _campaign
	var dip: CampaignDiplomacy = cw.diplomacy
	var day: int = cw.get_current_day()

	var card: PanelContainer = PanelContainer.new()
	card.add_theme_stylebox_override("panel", UITheme.make_panel_style(UITheme.BG_PANEL, UITheme.BORDER_MUTED, 1, 5, 14.0, 10.0))
	_body_container.add_child(card)
	var vb: VBoxContainer = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 8)
	card.add_child(vb)

	# --- Court: contract / fealty (kingdom towns & castles) ---
	if s.kind != "village" and dip.is_kingdom(s.faction_id) and not cw.is_tutorial_campaign:
		var fname: String = String(cw.registry.get_faction(s.faction_id).get("name_zh", s.faction_id))
		var lord: CampaignParty = cw.get_lord(s.owner_lord_id)
		var host: String = "王廷" if cw.get_kingdom_capital(s.faction_id) == s else "领主厅"
		var enemies: PackedStringArray = PackedStringArray()
		for e in dip.get_enemies(s.faction_id):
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
				String(mchk.get("reason", "")) if not bool(mchk.get("ok", false)) else "每周军饷 %d + 每名士兵 %d，另按战功结算赏金；可随时解约" % [int(mc.get("weekly_base_pay", 60)), int(mc.get("weekly_pay_per_soldier", 6))],
				func() -> void: _after_affair(cw.sign_mercenary_contract(s.faction_id), "已成为%s的雇佣兵！" % fname), true)
		if not dip.has_fief_rights():
			var vchk: Dictionary = cw.get_rank_check("vassal", s.faction_id)
			_add_affair_button(row, "宣誓效忠（成为封臣）", bool(vchk.get("ok", false)),
				String(vchk.get("reason", "")) if not bool(vchk.get("ok", false)) else "获得采邑收入与扩编；可主动截击敌国领主/商队并俘虏领主",
				func() -> void: _after_affair(cw.swear_vassal_oath(s.faction_id), "你已宣誓效忠%s！" % fname), true)
		if is_liege and dip.player_status == "mercenary":
			var early: bool = day < dip.contract_until_day
			_add_affair_button(row, "解除雇佣合同", true,
				("合同还剩 %d 天，提前解约关系 -%d" % [dip.contract_until_day - day, int(dip.rank_cfg("mercenary").get("cancel_relation_penalty", 5))]) if early else "合同已满，可无损解约",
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
			var owner: String = cw.get_settlement_owner_name(s)
			vb.add_child(UITheme.make_label("隶属：%s%s" % [fort.name_zh, " · 领主：" + owner if not owner.is_empty() else ""], 12, UITheme.TEXT_DIM))
		if cw.is_settlement_raided(s):
			vb.add_child(UITheme.make_label("这座村庄刚遭洗劫，屋舍焦黑，村民四散（约 %d 小时后恢复）。" % int(ceil(s.raided_until_hour - cw.campaign_hours)), 13, Color(0.96, 0.62, 0.48)))
		elif cw.is_faction_hostile_to_player(s.faction_id):
			var rchk: Dictionary = cw.get_raid_check(s.id)
			var rrow: HBoxContainer = HBoxContainer.new()
			rrow.add_theme_constant_override("separation", 10)
			vb.add_child(rrow)
			rrow.add_child(UITheme.make_label("敌对村庄", 14, Color(0.96, 0.52, 0.42)))
			var rb: Button = _add_affair_button(rrow, "劫掠村庄（民兵约 %d 人）" % int(rchk.get("militia", 0)) if bool(rchk.get("ok", false)) else "劫掠村庄",
				bool(rchk.get("ok", false)),
				String(rchk.get("reason", "")) if not bool(rchk.get("ok", false)) else "击败民兵后掠夺钱粮，增加战争比分与战功；关系 -%d" % int(dip.cfg("player_hostility").get("raid_relation_penalty", 10)),
				func() -> void:
					var r: Dictionary = cw.start_village_raid(s.id)
					if bool(r.get("ok", false)):
						close_modal()
					else:
						_set_feedback(String(r.get("reason", ""))))
			rb.add_theme_color_override("font_color", Color(1.0, 0.56, 0.44))

	# --- Quests: active ones due here, then this settlement's offer ---
	var due_here: int = 0
	for q in cw.quests.active:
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
		var ql: Label = UITheme.make_label("委托「%s」：%s（剩 %d 天）" % [String(q["title_zh"]), String(q["desc_zh"]), int(q["deadline_day"]) - day], 13, UITheme.TEXT_MAIN)
		ql.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		ql.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		qrow.add_child(ql)
		var qid: String = String(q["id"])
		_add_affair_button(qrow, "交付（+%d 金）" % int(q.get("reward_gold", 0)), bool(chk.get("ok", false)), String(chk.get("reason", "")),
			func() -> void: _after_affair(cw.quests.turn_in(cw, qid, s.id, cw.get_current_day()), "委托完成！"), true)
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
		], 13, Color(0.94, 0.86, 0.64))
		ol.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		ol.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		orow.add_child(ol)
		var full: bool = cw.quests.active.size() >= int(cw.quests.rules().get("max_active", 3))
		_add_affair_button(orow, "接取委托", not full, "同时最多 %d 个委托" % int(cw.quests.rules().get("max_active", 3)) if full else "",
			func() -> void: _after_affair(cw.quests.accept(cw, s.id, cw.get_current_day()), "已接取委托（任务日志 J）"), true)
	elif due_here == 0 and vb.get_child_count() == 0:
		vb.add_child(UITheme.make_label("此地暂无委托（每 %d 天刷新）。" % int(cw.quests.rules().get("offer_refresh_days", 5)), 12, UITheme.TEXT_DIM))
	if vb.get_child_count() == 0:
		card.queue_free()


func _has_court_highlight() -> bool:
	## Something actionable at the court: a quest due here, an offer, or the main-story letter.
	if _campaign == null or _settlement == null:
		return false
	if _campaign.quests.can_present_letter_at(_campaign, _settlement) or not _campaign.quests.get_offer(_settlement.id).is_empty():
		return true
	for q in _campaign.quests.active:
		if String(q.get("target_settlement_id", "")) == _settlement.id:
			return true
	return false
