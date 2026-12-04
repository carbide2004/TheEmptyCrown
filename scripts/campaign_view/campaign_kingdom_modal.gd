class_name CampaignKingdomModal
extends Control
## Kingdom overview (K) & quest journal (J): six-realm war map, the player's standing ladder
## (free -> mercenary -> vassal), captive lords (ransom / release), war chronicle, active quests & main story.

signal closed()
signal state_changed()
signal encyclopedia_requested(entry_key: String)

const TAB_REALM: String = "realm"
const TAB_JOURNAL: String = "journal"
const TAB_ARMY: String = "army"
const TAB_CROWN: String = "crown"
const EXTINCT_TINT: Color = Color(0.56, 0.56, 0.56)

var _campaign: CampaignWorld = null
var _tab: String = TAB_REALM

var _modal_panel: PanelContainer
var _btn_tab_realm: Button
var _btn_tab_journal: Button
var _btn_tab_army: Button
var _btn_tab_crown: Button
var _lbl_feedback: Label
var _body: VBoxContainer


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	_build_ui()


func open_modal(campaign: CampaignWorld, tab: String = TAB_REALM) -> void:
	_campaign = campaign
	_tab = tab
	_lbl_feedback.text = ""
	_refresh()
	visible = true


func current_tab() -> String:
	return _tab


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
	_modal_panel = PanelContainer.new()
	_modal_panel.custom_minimum_size = Vector2(1180.0, 700.0)
	_modal_panel.add_theme_stylebox_override("panel", UITheme.make_panel_style(UITheme.BG_DARK, UITheme.GOLD, 3, 6, 14.0, 12.0))
	center.add_child(_modal_panel)

	var main_vb: VBoxContainer = VBoxContainer.new()
	main_vb.add_theme_constant_override("separation", 8)
	_modal_panel.add_child(main_vb)

	var header: HBoxContainer = HBoxContainer.new()
	header.add_theme_constant_override("separation", 8)
	main_vb.add_child(header)
	var title: Label = UITheme.make_label("王国局势与任务日志", 22, UITheme.GOLD)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	_btn_tab_realm = UITheme.make_button("王国局势 (K)", Vector2(132.0, 34.0), 13)
	_btn_tab_realm.pressed.connect(func() -> void:
		_tab = TAB_REALM
		_refresh()
	)
	header.add_child(_btn_tab_realm)
	_btn_tab_army = UITheme.make_button("军团", Vector2(102.0, 34.0), 13)
	_btn_tab_army.pressed.connect(func() -> void:
		_tab = TAB_ARMY
		_refresh()
	)
	header.add_child(_btn_tab_army)
	_btn_tab_journal = UITheme.make_button("任务日志 (J)", Vector2(132.0, 34.0), 13)
	_btn_tab_journal.pressed.connect(func() -> void:
		_tab = TAB_JOURNAL
		_refresh()
	)
	header.add_child(_btn_tab_journal)
	_btn_tab_crown = UITheme.make_button("王冠", Vector2(108.0, 34.0), 13)
	_btn_tab_crown.pressed.connect(func() -> void:
		_tab = TAB_CROWN
		_lbl_feedback.text = ""
		_refresh()
	)
	header.add_child(_btn_tab_crown)
	var btn_close: Button = UITheme.make_button("关闭 (Esc)", Vector2(110.0, 34.0), 13)
	btn_close.pressed.connect(close_modal)
	header.add_child(btn_close)

	_lbl_feedback = UITheme.make_label("", 13, UITheme.GOLD)
	main_vb.add_child(_lbl_feedback)

	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	main_vb.add_child(scroll)
	_body = VBoxContainer.new()
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.add_theme_constant_override("separation", 10)
	scroll.add_child(_body)


func _style_tab(btn: Button, active: bool) -> void:
	if active:
		btn.add_theme_color_override("font_color", UITheme.GOLD)
		UITheme.apply_button_tint(btn, Color(0.28, 0.22, 0.14, 0.96), UITheme.GOLD, 2, 8.0, 4.0)
	else:
		btn.add_theme_color_override("font_color", UITheme.TEXT_MAIN)
		UITheme.apply_button_tint(btn, Color(0.20, 0.165, 0.125, 0.96), UITheme.BORDER_MUTED, 1, 8.0, 4.0)


func _refresh() -> void:
	if _campaign == null:
		return
	_style_tab(_btn_tab_realm, _tab == TAB_REALM)
	_style_tab(_btn_tab_journal, _tab == TAB_JOURNAL)
	_style_tab(_btn_tab_army, _tab == TAB_ARMY)
	_style_tab(_btn_tab_crown, _tab == TAB_CROWN)
	_btn_tab_crown.visible = not _campaign.is_tutorial_campaign
	for ch in _body.get_children():
		_body.remove_child(ch)
		ch.queue_free()
	match _tab:
		TAB_JOURNAL: _build_journal()
		TAB_ARMY: _build_army()
		TAB_CROWN: CampaignCrownPanel.build(_body, _campaign, _after_crown)
		_: _build_realm()
	if is_inside_tree():
		var vp: Vector2 = get_viewport().get_visible_rect().size
		var compact: bool = _tab == TAB_CROWN and _campaign.diplomacy.player_status != "king"
		_modal_panel.custom_minimum_size = Vector2(860.0, 275.0) if compact else Vector2(
			minf(1180.0, maxf(860.0, vp.x - 36.0)), minf(700.0, maxf(540.0, vp.y - 36.0)))
		_modal_panel.reset_size()


func _card(border: Color = UITheme.BORDER_MUTED) -> VBoxContainer:
	var card: PanelContainer = PanelContainer.new()
	card.add_theme_stylebox_override("panel", UITheme.make_panel_style(UITheme.BG_PANEL, border, 1, 5, 14.0, 10.0))
	_body.add_child(card)
	var vb: VBoxContainer = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	card.add_child(vb)
	return vb


func _wrap_label(text: String, size: int, color: Color) -> Label:
	var l: Label = UITheme.make_label(text, size, color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l


# ---------------------------------------------------------------------------
# Realm tab
# ---------------------------------------------------------------------------

func _build_realm() -> void:
	var cw: CampaignWorld = _campaign
	var dip: CampaignDiplomacy = cw.diplomacy
	var day: int = cw.get_current_day()

	# Standing
	var st: VBoxContainer = _card(UITheme.GOLD)
	st.add_child(UITheme.make_label("你的身份：%s" % dip.get_status_label_zh(cw.registry), 17, UITheme.GOLD))
	var lines: PackedStringArray = PackedStringArray()
	if dip.player_status == "free":
		var mc: Dictionary = dip.rank_cfg("mercenary")
		var vc: Dictionary = dip.rank_cfg("vassal")
		lines.append("晋升之路：声望 %d 起可在交战王国的城镇/城堡「王廷 · 委托」签订雇佣合同；声望 %d、关系 %d 以上可宣誓效忠成为封臣。当前声望 %d。" % [
			int(mc.get("min_renown", 40)), int(vc.get("min_renown", 150)), int(vc.get("min_relation", 20)), cw.player.renown])
	else:
		var inc: Dictionary = cw.get_standing_weekly_income()
		if dip.player_status != "king":
			lines.append("效力 %d 天 · 累计战功 %d · 待结算战功 %d（下个发饷日约 +%d 第纳尔）" % [
				int(dip.served_days.get(dip.player_liege, 0)), dip.total_merit, dip.merit,
				int(inc["pay"]) + int(inc["fief"]) + int(inc["merit_gold"])])
		if dip.player_status == "mercenary":
			lines.append("雇佣合同剩余 %d 天（到期自动续约，可在王廷随时解约）。雇佣兵随军助战；成为封臣后才能主动截击敌国领主与商队。" % maxi(0, dip.contract_until_day - day))
		else:
			var estates: PackedStringArray = PackedStringArray()
			for sid in dip.fief_ids:
				var fief: CampaignSettlement = cw.get_settlement(sid)
				if fief != null:
					estates.append(fief.name_zh + ("（遭劫停税）" if cw.is_settlement_raided(fief) else ""))
			lines.append("封地 %d 处  ·  每周税收 +%d 第纳尔  ·  驻军周薪 −%d 第纳尔" % [estates.size(), int(inc["fief"]), int(inc["garrison_wage"])])
			if not estates.is_empty():
				lines.append("、".join(estates))
	for ln in lines:
		st.add_child(_wrap_label(ln, 13, UITheme.TEXT_MAIN))

	# Captive lords
	if not dip.captive_lords.is_empty():
		var cv: VBoxContainer = _card(Color(0.86, 0.62, 0.30))
		cv.add_child(UITheme.make_label("营中俘虏的领主（%d）" % dip.captive_lords.size(), 15, UITheme.GOLD))
		for i in range(dip.captive_lords.size()):
			var c: Dictionary = dip.captive_lords[i]
			var row: HBoxContainer = HBoxContainer.new()
			row.add_theme_constant_override("separation", 8)
			cv.add_child(row)
			var fz: String = String(cw.registry.get_faction(String(c.get("faction_id", ""))).get("name_zh", ""))
			row.add_child(_wrap_label("%s（%s · Lv.%d）— 第 %d 天被俘" % [String(c.get("name_zh", "")), fz, int(c.get("level", 1)), int(c.get("day", 0))], 13, UITheme.TEXT_MAIN))
			var idx: int = i
			var b_r: Button = UITheme.make_button("索取赎金 +%d" % cw.get_captive_ransom(i), Vector2(150.0, 30.0), 12)
			b_r.add_theme_color_override("font_color", UITheme.GOLD)
			b_r.tooltip_text = "家族付钱赎人；关系 -%d" % int(dip.cfg("player_hostility").get("ransom_lord_relation_penalty", 4))
			b_r.pressed.connect(func() -> void: _after(cw.ransom_captive_lord(idx), "赎金已入账。"))
			row.add_child(b_r)
			var b_f: Button = UITheme.make_button("以礼释放", Vector2(110.0, 30.0), 12)
			b_f.tooltip_text = "关系 +%d、声望 +3" % int(dip.cfg("player_hostility").get("release_lord_relation_gain", 12))
			b_f.pressed.connect(func() -> void: _after(cw.release_captive_lord(idx), "领主已获释。"))
			row.add_child(b_f)

	# Kingdom table
	var kv: VBoxContainer = _card()
	kv.add_child(UITheme.make_label("王国版图", 16, UITheme.GOLD))
	var grid: GridContainer = GridContainer.new()
	grid.columns = 5
	grid.add_theme_constant_override("h_separation", 18)
	grid.add_theme_constant_override("v_separation", 6)
	kv.add_child(grid)
	for hdr in ["王国", "城池（城镇 / 城堡）", "对你", "战力（领主在野）", "战事与停战"]:
		var heading: Label = UITheme.make_label(hdr, 12, UITheme.TEXT_DIM)
		heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(heading)
	for row_d in cw.get_kingdom_overview():
		var extinct: bool = bool(row_d["extinct"])
		var col: Color = Color.from_string(String(row_d.get("color", "#888888")), Color.GRAY).lightened(0.25)
		var name_tag: String = " · 灭亡" if extinct else (" ★" if bool(row_d["is_liege"]) else "")
		var kingdom_cell: HBoxContainer = HBoxContainer.new()
		kingdom_cell.add_child(UITheme.make_label("■ %s%s" % [String(row_d["name_zh"]), name_tag], 14, EXTINCT_TINT if extinct else col))
		var faction_id: String = String(row_d["faction_id"])
		_add_encyclopedia_button(kingdom_cell, "KingdomEncyclopedia_" + faction_id, "kingdom:" + faction_id)
		grid.add_child(kingdom_cell)
		grid.add_child(UITheme.make_label("%d（%d / %d）" % [int(row_d["settlement_count"]), int(row_d["town_count"]), int(row_d["castle_count"])],
			13, EXTINCT_TINT if extinct else UITheme.TEXT_MAIN))
		if extinct:
			for _col_idx in range(3):
				grid.add_child(UITheme.make_label("—", 13, EXTINCT_TINT))
			continue
		var rel: int = int(row_d["relation"])
		var ours: String = "你的王国" if dip.player_status == "king" else "效忠"
		var stance: String = "敌对" if bool(row_d["hostile"]) else (ours if bool(row_d["is_liege"]) else "中立")
		grid.add_child(UITheme.make_label("%s %+d" % [stance, rel], 13,
			Color(0.96, 0.50, 0.42) if bool(row_d["hostile"]) else (UITheme.GOLD if bool(row_d["is_liege"]) else UITheme.TEXT_MAIN)))
		grid.add_child(UITheme.make_label("%.0f（%d/%d）" % [float(row_d["strength"]), int(row_d["lords_active"]), int(row_d["lords_total"])], 13, UITheme.TEXT_MAIN))
		var wars: PackedStringArray = row_d["wars_zh"] as PackedStringArray
		var war_text: String = "与 " + "、".join(wars) + " 交战" if not wars.is_empty() else "和平"
		var truces: PackedStringArray = PackedStringArray()
		for other in dip.kingdoms:
			var left: int = dip.truce_days_left(String(row_d["faction_id"]), other, day)
			if other != String(row_d["faction_id"]) and left > 0:
				truces.append("%s停战 %d 天" % [String(cw.registry.get_faction(other).get("name_zh", other)), left])
		if not truces.is_empty():
			war_text += " · " + "、".join(truces)
		var wl: Label = _wrap_label(war_text, 13, Color(0.98, 0.70, 0.52) if not wars.is_empty() else UITheme.TEXT_DIM)
		wl.custom_minimum_size.x = 320.0
		grid.add_child(wl)

	# War chronicle
	var lv: VBoxContainer = _card()
	lv.add_child(UITheme.make_label("战争纪事", 16, UITheme.GOLD))
	if dip.war_log.is_empty():
		lv.add_child(UITheme.make_label("六国暂且相安无事……", 12, UITheme.TEXT_DIM))
	var shown: int = 0
	for i in range(dip.war_log.size() - 1, -1, -1):
		var e: Dictionary = dip.war_log[i]
		var tone: String = String(e.get("tone", "info"))
		var colr: Color = Color(0.98, 0.56, 0.46) if tone == "danger" else (Color(0.62, 0.92, 0.66) if tone == "good" else UITheme.TEXT_MAIN)
		lv.add_child(_wrap_label("第 %d 天  %s" % [int(e.get("day", 0)), String(e.get("text", ""))], 12, colr))
		shown += 1
		if shown >= 14:
			break


# ---------------------------------------------------------------------------
# Journal tab
# ---------------------------------------------------------------------------

func _build_army() -> void:
	var cw: CampaignWorld = _campaign
	var armies: CampaignArmies = cw.armies
	var army: Dictionary = armies.get_player_army(cw)
	var members: Array = army.get("member_party_ids", []) as Array
	var cfg: Dictionary = cw.rules["army"] as Dictionary
	var summary: VBoxContainer = _card(UITheme.GOLD)
	var headline: HBoxContainer = HBoxContainer.new()
	summary.add_child(headline)
	var title: Label = UITheme.make_label("%s　 ·　影响力 %d" % ["你的军团" if not army.is_empty() else "召集军团", armies.influence], 20, UITheme.GOLD)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	headline.add_child(title)
	if not army.is_empty():
		var disband: Button = UITheme.make_button("解散军团", Vector2(115, 32), 13)
		disband.pressed.connect(func() -> void: _army_result(armies.disband_player(cw)))
		headline.add_child(disband)
	summary.add_child(_wrap_label("同行领主 %d/%d　·　每日消耗 %d　·　周发放 +%d，随战功增长" % [members.size(), int(cfg["player_max_lords"]), armies.daily_cost(cw), int(cfg["weekly_influence"])], 14, UITheme.TEXT_MAIN))
	if not army.is_empty():
		summary.add_child(_wrap_label("已到场的领主以自己的编队助战；超出上限的队伍留在后备。", 13, UITheme.TEXT_DIM))
	var rank: Dictionary = armies.rank_check(cw)
	if not bool(rank["ok"]):
		summary.add_child(_wrap_label(String(rank["reason_zh"]), 14, Color(0.95, 0.63, 0.49)))
		return
	if not members.is_empty():
		_body.add_child(UITheme.make_label("军团编制", 16, UITheme.GOLD))
		for id: String in members:
			var lord: CampaignParty = cw.get_lord(id)
			if lord != null:
				_build_army_row(cw, lord, true)
	_body.add_child(UITheme.make_label("可召集的同国领主", 16, UITheme.GOLD))
	var candidates: Array[CampaignParty] = []
	for lord in cw.lords:
		if lord.faction_id == cw.diplomacy.player_liege and not members.has(lord.id):
			candidates.append(lord)
	candidates.sort_custom(func(a: CampaignParty, b: CampaignParty) -> bool:
		return a.pos.distance_squared_to(cw.player.pos) < b.pos.distance_squared_to(cw.player.pos)
	)
	for candidate in candidates:
		_build_army_row(cw, candidate, false)


func _build_army_row(cw: CampaignWorld, lord: CampaignParty, member: bool) -> void:
	var check: Dictionary = cw.armies.invite_check(cw, lord)
	var row: HBoxContainer = HBoxContainer.new()
	_card().add_child(row)
	var detail: VBoxContainer = VBoxContainer.new()
	detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(detail)
	detail.add_child(UITheme.make_label(lord.name_zh.trim_suffix("的部队"), 15, UITheme.TEXT_MAIN))
	var status: String = "已会合" if float(check["distance"]) <= float(cw.rules["ai_battle_join_radius"]) else "正赶来会合"
	if not member:
		status = "响应 %d%%" % roundi(float(check["chance"]) * 100.0) if bool(check["ok"]) else String(check["reason_zh"])
	detail.add_child(UITheme.make_label("可战 %d　·　关系 %+d　·　距离 %.0f　·　%s" % [lord.get_ready_troops(), int(check["relation"]), float(check["distance"]), status], 13, UITheme.TEXT_DIM))
	var action: Button = UITheme.make_button("解召" if member else "召集 · %d 影响力" % int(check["cost"]), Vector2(134, 34), 13)
	action.disabled = not member and not bool(check["ok"])
	action.pressed.connect(func() -> void:
		_army_result(cw.armies.dismiss_member(cw, lord.id) if member else cw.armies.invite(cw, lord.id))
	)
	var hero: CampaignHero = lord.get_primary_lord_hero()
	_add_encyclopedia_button(row, "ArmyEncyclopedia_" + lord.id, "hero:" + (hero.id if hero != null else lord.id))
	row.add_child(action)


func _add_encyclopedia_button(row: HBoxContainer, node_name: String, key: String) -> void:
	var encyclopedia: Button = UITheme.make_button("百科", Vector2(52.0, 25.0), 12)
	encyclopedia.name = node_name
	encyclopedia.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	encyclopedia.pressed.connect(func() -> void: encyclopedia_requested.emit(key))
	row.add_child(encyclopedia)


func _army_result(result: Dictionary) -> void:
	_after({"ok": bool(result["ok"]), "reason": String(result.get("reason_zh", ""))}, String(result.get("text_zh", "")))


func _build_journal() -> void:
	var cw: CampaignWorld = _campaign
	var qs: CampaignQuests = cw.quests
	var day: int = cw.get_current_day()

	var mv: VBoxContainer = _card(UITheme.GOLD)
	mv.add_child(UITheme.make_label("主线 · %s" % String(qs.main_cfg().get("title_zh", "")), 17, UITheme.GOLD))
	var stages: Array = qs.main_stages()
	for i in range(stages.size()):
		var stg: Dictionary = stages[i] as Dictionary
		var done: bool = i < qs.main_stage
		var cur: bool = i == qs.main_stage
		if i > qs.main_stage:
			mv.add_child(UITheme.make_label("○ ？？？", 12, UITheme.TEXT_DIM))
			break
		var txt: String = "%s %s — %s" % ["✔" if done else "▶", String(stg.get("title_zh", "")), qs.stage_goal_zh(stg)]
		mv.add_child(_wrap_label(txt, 13, UITheme.GOLD if cur else UITheme.TEXT_DIM))
	if qs.is_main_done():
		mv.add_child(_wrap_label("主线已完成：你是护冕公。沙盘仍在继续。", 13, UITheme.GOLD))

	var av: VBoxContainer = _card()
	av.add_child(UITheme.make_label("进行中的委托（%d/%d）" % [qs.active.size(), int(qs.rules().get("max_active", 3))], 16, UITheme.GOLD))
	if qs.active.is_empty():
		av.add_child(_wrap_label("暂无委托。城镇名士、村长与王国领主会在「王廷 · 委托」中发布委托（约每 %d 天刷新）。" % int(qs.rules().get("offer_refresh_days", 5)), 12, UITheme.TEXT_DIM))
	for q in qs.active:
		var row: HBoxContainer = HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		av.add_child(row)
		var where: String = CampaignQuests._settlement_name(cw, String(q.get("target_settlement_id", "")))
		var prog: String = ""
		if String(q.get("type", "")).begins_with("war_"):
			prog = "  进度 %d/%d" % [int(q.get("progress", 0)), int(q.get("qty", 1))]
		var left: int = int(q.get("deadline_day", day)) - day
		row.add_child(_wrap_label("「%s」%s\n委托人：%s（%s）· 剩余 %d 天 · 报酬 %d 金%s" % [
			String(q.get("title_zh", "")), String(q.get("desc_zh", "")), String(q.get("giver_name_zh", "")), where,
			left, int(q.get("reward_gold", 0)), prog,
		], 13, Color(0.98, 0.62, 0.48) if left <= 2 else UITheme.TEXT_MAIN))
		var qid: String = String(q.get("id", ""))
		var b_ab: Button = UITheme.make_button("放弃", Vector2(80.0, 30.0), 12)
		b_ab.tooltip_text = "放弃委托不扣关系（超期失败会扣）"
		b_ab.pressed.connect(func() -> void: _after(qs.abandon(cw, qid, cw.get_current_day()), "已放弃委托。"))
		row.add_child(b_ab)

	if not qs.history.is_empty():
		var hv: VBoxContainer = _card()
		hv.add_child(UITheme.make_label("已结束（完成 %d 项）" % qs.completed_count, 14, UITheme.TEXT_DIM))
		var n: int = 0
		for i in range(qs.history.size() - 1, -1, -1):
			var h: Dictionary = qs.history[i]
			var res: String = String(h.get("result", ""))
			var tag: String = String({"done": "完成", "failed": "失败", "lapsed": "作废"}.get(res, "放弃"))
			hv.add_child(UITheme.make_label("第 %d 天 · %s · %s" % [int(h.get("day", 0)), tag, String(h.get("title_zh", ""))], 12,
				Color(0.62, 0.92, 0.66) if res == "done" else UITheme.TEXT_DIM))
			n += 1
			if n >= 8:
				break


func _after_crown(result: Dictionary) -> void:
	if bool(result.get("ok", false)):
		_after(result, String(result.get("message_zh", "")))
	else:
		_lbl_feedback.text = String(result.get("reason_zh", ""))


func _after(res: Dictionary, ok_text: String) -> void:
	_lbl_feedback.text = ok_text if bool(res.get("ok", false)) else String(res.get("reason_zh", res.get("reason", "")))
	state_changed.emit()
	_refresh()
