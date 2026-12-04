class_name CampaignHUD
extends CanvasLayer
## Overworld Campaign HUD: Warband time/resource top bar, controls guide, bounty tracker,
## event ticker, action dock, interactive 6-kingdom continental minimap, post-battle debrief modal,
## and embedded Party / Settlement / Pre-Battle Grouping modals.

signal pause_toggled()
signal speed_toggled()
signal camp_toggled()
signal stop_rest_requested()
signal party_modal_requested()
signal character_modal_requested(hero_id: String)
signal focus_player_requested()
signal save_requested()
signal tutorial_save_slot_confirmed()
signal tutorial_save_formal_confirmed()
signal main_menu_requested()
signal minimap_clicked(world_xz: Vector2)
signal encounter_fight_requested(bandit_id: String, groups: Array[Dictionary], hero_ids: Array[String], commander_hero_id: String)
signal encounter_auto_requested(bandit_id: String, groups: Array[Dictionary], hero_ids: Array[String], commander_hero_id: String)
signal encounter_retreat_requested(bandit_id: String)
signal encounter_rearguard_requested(bandit_id: String)
signal join_fight_requested(battle_id: String, groups: Array[Dictionary], hero_ids: Array[String], commander_hero_id: String)
signal join_auto_requested(battle_id: String, groups: Array[Dictionary], hero_ids: Array[String], commander_hero_id: String)
signal join_decline_requested(battle_id: String)
signal siege_attack_requested(siege_id: String)
signal siege_quick_resolve_requested(siege_id: String)
signal siege_lift_requested(siege_id: String)
signal siege_fight_requested(siege_id: String, groups: Array[Dictionary], hero_ids: Array[String], commander_hero_id: String)
signal siege_auto_requested(siege_id: String, groups: Array[Dictionary], hero_ids: Array[String], commander_hero_id: String)
signal settlement_rest_started(settlement_id: String)
signal modal_state_changed()
signal tutorial_toggle_requested()
signal tutorial_helper_requested(action_id: String)
signal tutorial_finished(track: String)
signal bounty_abandon_requested()
signal kingdom_modal_requested(tab: String)
signal encyclopedia_requested(entry_key: String)

var party_modal: CampaignPartyModal
var character_modal: CampaignCharacterModal
var kingdom_modal: CampaignKingdomModal
var lord_dialogue_modal: CampaignLordDialogueModal
var ending_modal: CampaignEndingModal
var _lbl_standing: Label
var settlement_modal: CampaignSettlementModal
var battle_group_modal: CampaignBattleGroupModal
var tutorial_panel: TutorialGuidePanel

var _root: Control
var _lbl_time: Label
var _lbl_status: Label
var _lbl_gold: Label
var _lbl_food: Label
var _lbl_weight: Label
var _lbl_morale: Label
var _lbl_party: Label
var _lbl_payroll: Label
var _btn_pause: Button
var _btn_speed: Button
var _btn_camp: Button
var _btn_party: Button
var _btn_character: Button
var _btn_stop_rest: Button
var _btn_tutorial: Button
var _bounty_panel: PanelContainer
var _lbl_bounty: Label
var _btn_bounty_abandon: Button
var _bounty_abandon_armed: bool = false
var _event_vbox: VBoxContainer
var _log_scroll: ScrollContainer
var encyclopedia_modal: CampaignEncyclopediaModal
var _minimap: CampaignMinimapWidget
var _settlement_hover: PanelContainer
var _settlement_hover_title: Label
var _settlement_hover_info: Label
var _siege_id: String = ""
var _siege_target: CampaignSettlement
var _siege_panel: PanelContainer
var _siege_title: Label
var _siege_status: Label
var _siege_progress: ProgressBar
var _siege_attack: Button
var _siege_auto: Button
var _siege_hint: Label
var _siege_lift: Button
var _siege_markers: Dictionary[String, SiegeMapMarker] = {}
var _callout_wrap: CenterContainer
var _callout_panel: PanelContainer
var _lbl_callout: Label
var _callout_timer: float = 0.0
var _hint_panel: PanelContainer
var _hint_timer: float = 45.0 # controls cheat-sheet fades out after the first minute; H brings it back
var _log_panel: PanelContainer
var _log_expanded: bool = false
var _last_log_sig: String = ""
var _last_campaign: CampaignWorld = null

# Post-battle Debrief Modal
var _debrief_backdrop: ColorRect
var _debrief_title: Label
var _debrief_summary: Label
var _debrief_rows: VBoxContainer
var _btn_debrief_upgrade: Button
var _btn_debrief_character: Button

# Tutorial Save Confirmation Modal (protects formal save from silent F5 overwrite)
var _save_confirm_backdrop: ColorRect
var _save_confirm_body: Label
var _btn_save_formal: Button


func _ready() -> void:
	layer = 10
	_build_ui()


func _process(delta: float) -> void:
	if _hint_timer > 0.0 and _hint_panel != null:
		_hint_timer -= delta
		if _hint_timer <= 0.0:
			_hint_panel.visible = false
	if _callout_timer > 0.0:
		_callout_timer -= delta
		if _callout_timer <= 0.0 and _callout_panel != null:
			_callout_panel.visible = false
	if _callout_wrap != null and _callout_panel != null and _callout_panel.visible:
		_callout_wrap.offset_top = 12.0 if is_any_modal_open() else 74.0


func is_debrief_open() -> bool:
	return _debrief_backdrop != null and _debrief_backdrop.visible


func close_debrief() -> void:
	if _debrief_backdrop != null and _debrief_backdrop.visible:
		_debrief_backdrop.visible = false
		modal_state_changed.emit()


func open_tutorial_save_confirm(has_formal_save: bool) -> void:
	if _save_confirm_backdrop == null:
		return
	if has_formal_save:
		_save_confirm_body.text = (
			"当前处于【新手教程战役】，且检测到已存在正式战役存档。\n\n"
			+ "· 推荐保存至「独立教程存档槽」，不会影响或覆盖你的正式战役档。\n"
			+ "· 若选择「覆盖正式档并转为正式战役」，原正式档会自动留存一份 .bak 备份。"
		)
		_btn_save_formal.text = "覆盖正式档并转为正式战役"
	else:
		_save_confirm_body.text = (
			"当前处于【新手教程战役】。\n\n"
			+ "· 可保存至「独立教程存档槽」（在主菜单新手教程页继续）。\n"
			+ "· 或直接「保存为正式战役存档」（后续自动存档也将写入正式档）。"
		)
		_btn_save_formal.text = "保存为正式战役存档"
	_save_confirm_backdrop.visible = true
	modal_state_changed.emit()


func close_tutorial_save_confirm() -> void:
	if _save_confirm_backdrop != null and _save_confirm_backdrop.visible:
		_save_confirm_backdrop.visible = false
		modal_state_changed.emit()


func is_save_confirm_open() -> bool:
	return _save_confirm_backdrop != null and _save_confirm_backdrop.visible


func open_encyclopedia(entry_key: String = "") -> void:
	if _last_campaign != null:
		encyclopedia_modal.open_modal(_last_campaign, entry_key)


func is_any_modal_open() -> bool:
	return (
		(encyclopedia_modal != null and encyclopedia_modal.visible)
		or (party_modal != null and party_modal.visible)
		or (character_modal != null and character_modal.visible)
		or (kingdom_modal != null and kingdom_modal.visible)
		or (lord_dialogue_modal != null and lord_dialogue_modal.visible)
		or (ending_modal != null and ending_modal.visible)
		or (settlement_modal != null and settlement_modal.visible)
		or (battle_group_modal != null and battle_group_modal.visible)
		or (_debrief_backdrop != null and _debrief_backdrop.visible)
		or (_save_confirm_backdrop != null and _save_confirm_backdrop.visible)
	)


func toggle_controls_hint() -> void:
	if _hint_panel != null:
		_hint_panel.visible = not _hint_panel.visible
		_hint_timer = 0.0


func _set_stat(lbl: Label, text: String, tip: String) -> void:
	lbl.text = text
	lbl.tooltip_text = tip


func is_callout_visible() -> bool:
	return _callout_panel != null and _callout_panel.visible


func dismiss_callout() -> void:
	_callout_timer = 0.0
	if _callout_panel != null:
		_callout_panel.visible = false


func update_settlement_hover(campaign: CampaignWorld, settlement: CampaignSettlement, cursor: Vector2) -> void:
	_settlement_hover.visible = settlement != null
	if settlement == null:
		return
	var faction: Dictionary = campaign.registry.get_faction(settlement.faction_id)
	_settlement_hover_title.text = settlement.name_zh
	var info: String = String(faction.get("name_zh", settlement.faction_id))
	var fort: CampaignSettlement = campaign.get_settlement(settlement.bound_to)
	if fort != null:
		info += "\n隶属：" + fort.name_zh
	var owner: String = campaign.get_settlement_owner_name(settlement)
	if not owner.is_empty():
		info += "\n领主：" + owner
		if settlement.owner_lord_id == campaign.player.id:
			info += "（你）"
	var intel: String = campaign.garrison.intel_text(campaign, settlement)
	if not intel.is_empty():
		info += "\n" + intel
	var siege: Dictionary = campaign.sieges.get_for_settlement(settlement.id)
	if not siege.is_empty() and _siege_markers.has(String(siege["id"])):
		var attacker: String = String(siege["attacker_faction"])
		info += "\n%s · %s" % [String(campaign.registry.get_faction(attacker).get("name_zh", attacker)), _siege_stage_zh(siege, campaign.sieges.progress_ratio(siege))]
	_settlement_hover_info.text = info
	var bounds: Vector2 = _root.size
	var size: Vector2 = _settlement_hover.get_combined_minimum_size()
	var pos: Vector2 = cursor + Vector2(16.0, 18.0)
	if pos.x + size.x + 6.0 > bounds.x:
		pos.x = cursor.x - 16.0 - size.x
	if pos.y + size.y + 6.0 > bounds.y:
		pos.y = cursor.y - 14.0 - size.y
	_settlement_hover.position = pos.max(Vector2(6.0, 6.0))
	_settlement_hover.size = size


func update_siege_markers(camera: Camera3D, terrain: CampaignTerrain) -> void:
	for marker: SiegeMapMarker in _siege_markers.values():
		var target: Vector2 = marker.target
		var anchor: Vector3 = Vector3(target.x, terrain.get_height(target.x, target.y) + 3.2, target.y)
		if is_any_modal_open() or camera.is_position_behind(anchor):
			marker.hide()
			continue
		var projected: Vector2 = camera.unproject_position(anchor)
		var pos: Vector2 = projected + Vector2(56.0, 14.0)
		if pos.x + marker.size.x > _root.size.x:
			pos.x = projected.x - 56.0 - marker.size.x
		if pos.y + marker.size.y > _root.size.y:
			pos.y = projected.y - marker.size.y - 14.0
		marker.position = pos
		marker.visible = _root.get_rect().has_point(projected)


func show_callout(text: String, color: Color = UITheme.GOLD, duration: float = 3.0) -> void:
	_lbl_callout.text = text
	_lbl_callout.add_theme_color_override("font_color", color)
	_callout_panel.visible = true
	_callout_timer = duration


func refresh_hud(campaign: CampaignWorld, cam_focus: Vector2) -> void:
	if campaign == null or campaign.player == null:
		return
	var p: CampaignParty = campaign.player
	var day: int = campaign.get_current_day()
	var hour: int = int(floor(campaign.get_current_hour_of_day()))
	var minute: int = int(floor((campaign.get_current_hour_of_day() - float(hour)) * 60.0))

	_lbl_time.text = "第 %d 天  %02d:%02d" % [day, hour, minute]
	_lbl_status.text = campaign.get_time_status_zh()
	_lbl_status.add_theme_color_override("font_color", Color(0.62, 0.94, 0.62) if campaign.is_time_flowing() else UITheme.TEXT_DIM)

	var mods: Dictionary = campaign.get_player_modifiers()
	var vision: float = campaign.get_player_vision_radius(mods)
	var cat: ItemCatalog = campaign.item_catalog
	_last_campaign = campaign
	_set_stat(_lbl_gold, "金 %d" % p.gold, "第纳尔（金币）：招募、购买军粮与发饷")
	var siege: Dictionary = campaign.sieges.get_player_siege(campaign)
	var food_days: float = p.get_food_days_remaining(campaign.rules, cat, mods, campaign.waiting_in_camp or not siege.is_empty())
	_set_stat(_lbl_food, "军粮 %.0f 天" % floor(food_days), "按当前人数还能吃 %.1f 天；断粮会每天大幅降低士气并导致逃兵" % food_days)
	_lbl_food.add_theme_color_override("font_color", Color(0.98, 0.45, 0.35) if food_days < 2.5 else UITheme.TEXT_MAIN)

	var used_w: float = p.get_inventory_weight(cat)
	var max_w: float = p.get_carry_capacity(cat, mods)
	var over_w: bool = used_w > max_w + 0.01
	# Load only matters when it is getting close to the limit
	_lbl_weight.visible = used_w > max_w * 0.8
	_set_stat(_lbl_weight, ("超重 %.0f/%.0f" if over_w else "负重 %.0f/%.0f") % [used_w, max_w], "行囊负重 / 承载上限；超重会拖慢行军（多买骡马可提高上限）")
	_lbl_weight.add_theme_color_override("font_color", Color(0.98, 0.45, 0.35) if over_w else Color(0.98, 0.74, 0.36))

	_set_stat(_lbl_morale, "士气 %.0f" % p.morale, "士气：影响战斗中的坚守与溃逃；低于 30 会出现逃兵。吃得好、按时发饷、打胜仗都会提升")
	_lbl_morale.add_theme_color_override("font_color", Color(0.98, 0.45, 0.35) if p.morale < 30.0 else (Color(0.98, 0.74, 0.36) if p.morale < 50.0 else UITheme.TEXT_MAIN))
	var wounded_n: int = p.get_wounded_troops()
	var pris_n: int = p.get_total_prisoners()
	var party_txt: String = "兵力 %d/%d" % [p.get_total_troops(), p.get_party_limit(campaign.rules, mods)]
	if wounded_n > 0:
		party_txt += "（伤 %d）" % wounded_n
	if pris_n > 0:
		party_txt += " · 俘虏 %d" % pris_n
	_set_stat(_lbl_party, party_txt, "士兵人数 / 带兵上限（声望越高上限越大）；伤兵不能出战，在城镇休养或随时间恢复。英雄 %d 名不占名额" % p.get_living_heroes().size())
	var garrison_wage: int = campaign.garrison.player_weekly_wage(campaign)
	var wage: int = p.get_weekly_wage(campaign.registry, campaign.rules, mods) + garrison_wage
	var pay_days: int = campaign.get_days_until_payroll()
	var payroll_tip: String = "每 7 天自动支付全军周薪；金币不足会拖欠，士气骤降"
	if garrison_wage > 0:
		payroll_tip += "\n其中驻军周薪 %d 第纳尔" % garrison_wage
	_set_stat(_lbl_payroll, "发饷 %d 天后 · %d 金" % [pay_days, wage], payroll_tip)
	_lbl_payroll.add_theme_color_override("font_color", Color(0.98, 0.45, 0.35) if wage > p.gold else UITheme.TEXT_DIM)
	_refresh_standing_label(campaign)

	_btn_pause.text = "▶ 继续" if campaign.time_paused else "暂停"
	_btn_speed.text = "2.5x" if campaign.time_speed > 1.5 else "1.0x"
	_btn_camp.text = "停止扎营" if campaign.waiting_in_camp else "扎营休整"
	_btn_stop_rest.visible = not campaign.resting_settlement_id.is_empty()
	_refresh_siege_panel(campaign, siege)
	_refresh_siege_markers(campaign, vision)

	var can_up: bool = p.has_any_upgradable_troops(campaign.registry, campaign.rules, mods)
	var has_h_pts: bool = p.has_any_hero_progression_pending(campaign.skill_data)
	_btn_party.text = "↑ 部队 (P)" if can_up else "部队 (P)"
	_btn_party.add_theme_color_override("font_color", Color(0.58, 0.96, 0.56) if can_up else UITheme.TEXT_MAIN)
	_btn_character.text = "★ 角色 (C)" if has_h_pts else "角色 (C)"
	_btn_character.add_theme_color_override("font_color", Color(0.58, 0.96, 0.56) if has_h_pts else UITheme.TEXT_MAIN)

	# Bounty tracker badge
	if campaign.active_bounty.is_empty():
		_bounty_panel.visible = false
		_bounty_abandon_armed = false
	else:
		_bounty_panel.visible = true
		var ab: Dictionary = campaign.active_bounty
		var prog: int = int(ab.get("progress", 0))
		var req: int = int(ab.get("required", 2))
		var done: bool = prog >= req
		var payout_g: int = int(round(float(ab.get("reward_gold", 0)) * float(mods.get("bounty_gold_mult", 1.0))))
		_lbl_bounty.text = "%s悬赏：%s (%d/%d)%s" % [
			String(ab.get("issuer_name_zh", "")),
			String(ab.get("target_label_zh", "盗匪")),
			prog, req,
			"\n★ 已完成！回城领 %d 金！" % payout_g if done else " · 赏%d金" % payout_g,
		]
		_lbl_bounty.add_theme_color_override("font_color", Color(0.98, 0.88, 0.42) if done else UITheme.TEXT_MAIN)
		if _btn_bounty_abandon != null:
			_btn_bounty_abandon.visible = not done
			_btn_bounty_abandon.text = "确认?" if _bounty_abandon_armed else "放弃"

	_refresh_event_log(campaign)

	# Minimap refresh
	if _minimap != null:
		_minimap.update_snapshot(campaign, cam_focus, vision)

	sync_tutorial_overlay()


func _refresh_event_log(campaign: CampaignWorld) -> void:
	## Compact ticker: latest 2 events; click the panel to see the last 8. Dirty-checked so idle ticks don't rebuild UI.
	var n_ev: int = campaign.event_log.size()
	var last_txt: String = String(campaign.event_log[n_ev - 1].get("text", "")) if n_ev > 0 else ""
	var sig: String = "%d|%s|%s" % [n_ev, last_txt, "1" if _log_expanded else "0"]
	if sig == _last_log_sig:
		return
	_last_log_sig = sig
	for ch in _event_vbox.get_children():
		_event_vbox.remove_child(ch)
		ch.queue_free()
	var start_i: int = maxi(0, n_ev - (8 if _log_expanded else 2))
	for i in range(start_i, n_ev):
		var ev: Dictionary = campaign.event_log[i]
		var tone: String = String(ev.get("tone", "info"))
		var col: Color = UITheme.TEXT_MAIN
		if tone == "gold":
			col = UITheme.GOLD
		elif tone == "good":
			col = Color(0.64, 0.94, 0.64)
		elif tone == "warn":
			col = Color(0.98, 0.72, 0.36)
		elif tone == "danger":
			col = Color(0.98, 0.46, 0.40)
		var lbl: Label = UITheme.make_label("[第%d天] %s" % [int(ev.get("day", 1)), String(ev.get("text", ""))], 11, col)

		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_event_vbox.add_child(lbl)
	var more: Label = UITheme.make_label("收起日志" if _log_expanded else "点击查看更多战报…", 10, UITheme.TEXT_DIM)
	more.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_event_vbox.add_child(more)


func sync_tutorial_overlay() -> void:
	if tutorial_panel != null:
		tutorial_panel.set_top_offset(148.0 if (_bounty_panel != null and _bounty_panel.visible) else 76.0)
		tutorial_panel.set_compact_mode(is_any_modal_open())
		tutorial_panel.refresh()
	if _btn_tutorial != null:
		var tut_on: bool = GameSession.tutorial.active and GameSession.tutorial.track == "campaign"
		_btn_tutorial.add_theme_color_override("font_color", Color(0.62, 0.96, 0.64) if tut_on else UITheme.TEXT_MAIN)


func show_post_battle_debrief(debrief: Dictionary) -> void:
	if debrief.is_empty():
		return
	var won: bool = bool(debrief.get("victory", false))
	var ret: bool = bool(debrief.get("retreated", false))
	var enemy_name: String = String(debrief.get("enemy_name_zh", "盗匪"))
	var siege_id: String = String(debrief.get("siege_id", ""))
	var retreat_to_camp: bool = not siege_id.is_empty() and not won and not _last_campaign.sieges.get_player_siege(_last_campaign).is_empty()

	if not siege_id.is_empty():
		_debrief_title.text = ("攻陷 %s" if won else ("撤回营地 · %s" if ret and retreat_to_camp else "总攻失利 · %s")) % enemy_name.trim_suffix("守军")
		_debrief_title.add_theme_color_override("font_color", UITheme.GOLD if won else UITheme.ACCENT_BAD)
	elif won:
		_debrief_title.text = "凯旋而归 — 击溃 %s！" % enemy_name
		_debrief_title.add_theme_color_override("font_color", UITheme.GOLD)
	elif ret:
		_debrief_title.text = "撤出战场 — 脱离 %s" % enemy_name
		_debrief_title.add_theme_color_override("font_color", Color(0.86, 0.82, 0.68))
	else:
		_debrief_title.text = "战败退却 — 败于 %s" % enemy_name
		_debrief_title.add_theme_color_override("font_color", Color(0.95, 0.42, 0.38))

	var cap_by_e: int = int(debrief.get("player_captured", 0))
	var des_n: int = int(debrief.get("player_deserted", 0))
	var cap_txt: String = (" · 被敌俘虏 %d · 逃散 %d" % [cap_by_e, des_n]) if (cap_by_e > 0 or des_n > 0) else ""
	var summary_lines: String = "我军阵亡 %d · 负伤 %d%s  |  敌军减员 %d  |  全军经验 +%d XP" % [
		int(debrief.get("player_killed", 0)),
		int(debrief.get("player_wounded", 0)),
		cap_txt,
		int(debrief.get("enemy_casualties", 0)),
		int(debrief.get("xp_total", 0)),
	]
	if won:
		var rescued_n: int = int(debrief.get("rescued_troops", 0))
		var rescue_s: String = ("  ·  解救被俘士兵 +%d 人！" % rescued_n) if rescued_n > 0 else ""
		summary_lines += "\n直接缴获金币 +%d 第纳尔  ·  俘获 %d 人  ·  声望 +%d%s" % [
			int(debrief.get("gold_loot", 0)),
			int(debrief.get("prisoners_captured", 0)),
			int(debrief.get("renown_gain", 0)),
			rescue_s,
		]
		var cap_items: Array = debrief.get("captured_items", []) as Array
		if not cap_items.is_empty():
			var item_parts: PackedStringArray = PackedStringArray()
			for ci_var in cap_items:
				var ci: Dictionary = ci_var as Dictionary
				item_parts.append("%s ×%d" % [String(ci.get("name_zh", ci.get("item_id", ""))), int(ci.get("count", 0))])
			summary_lines += "\n缴获物资：%s" % " · ".join(item_parts)
	var lost_items: Array = debrief.get("lost_items", []) as Array
	if not won and not lost_items.is_empty():
		var l_parts: PackedStringArray = PackedStringArray()
		for li_var in lost_items:
			var li: Dictionary = li_var as Dictionary
			l_parts.append("%s ×%d" % [String(li.get("name_zh", li.get("item_id", ""))), int(li.get("count", 0))])
		summary_lines += "\n被敌劫掠物资：%s" % " · ".join(l_parts)
	var bmsg: String = String(debrief.get("bounty_msg", ""))
	if not bmsg.is_empty():
		summary_lines += "\n" + bmsg
	if not siege_id.is_empty() and not won:
		summary_lines += "\n围城仍在继续。重新准备云梯后可再次总攻。" if retreat_to_camp else "\n围城已经解除。"
	if bool(debrief.get("still_engaged", false)):
		summary_lines += "\n⚠ 敌军仍紧咬不放：关闭战报后需再战，或留下断后部队才能脱身。"
	for note_var in (debrief.get("kingdom_notes", []) as Array):
		summary_lines += "\n⚑ " + String(note_var)
	if bool(debrief.get("is_allied_battle", false)):
		var aid_msg: String = String(debrief.get("aid_msg_zh", ""))
		var ally_n: String = String(debrief.get("ally_name_zh", "友军"))
		var ally_cas: int = int(debrief.get("ally_casualties", 0))
		summary_lines += "\n★ 联军助战（友军：%s · 减员 %d）：%s" % [ally_n, ally_cas, aid_msg]
	if bool(debrief.get("regrouped", false)):
		var rtown: String = String(debrief.get("regroup_town_zh", ""))
		if not rtown.is_empty():
			summary_lines += "\n战团溃败：主帅率英雄突围脱险，已在「%s」附近收拢 4 名残部重整旗鼓。" % rtown
		else:
			summary_lines += "\n战团溃败：主帅率英雄突围脱险，已在附近城镇收拢 4 名残部重整旗鼓。"
	_debrief_summary.text = summary_lines

	for ch in _debrief_rows.get_children():
		ch.queue_free()

	# Hero outcome lines first
	var hero_reps: Array = debrief.get("hero_reports", []) as Array
	for h_var in hero_reps:
		var hr: Dictionary = h_var as Dictionary
		var out_str: String = String(hr.get("outcome", "survived"))
		var status_s: String = "健康突围" if out_str == "survived" else (
			"战死沙场！" if out_str == "killed" else ("重伤撤离（休%d天）" % maxi(1, int(ceil(float(hr.get("wounded_days", 5.0))))))
		)
		var lv_g: int = int(hr.get("levels_gained", 0))
		var lv_tag: String = ("  升至Lv.%d!" % int(hr.get("level", 1))) if lv_g > 0 else ""
		var h_col: Color = Color(0.98, 0.40, 0.36) if out_str == "killed" else (Color(0.98, 0.72, 0.36) if out_str != "survived" else UITheme.GOLD)
		var h_lbl: Label = UITheme.make_label(
			"★ 英雄 %s (Lv.%d)：击杀 %d · 经验 +%d XP · %s%s" % [
				String(hr.get("name_zh", "")),
				int(hr.get("level", 1)),
				int(hr.get("kills", 0)),
				int(hr.get("xp", 0)),
				status_s,
				lv_tag,
			],
			13, h_col
		)
		_debrief_rows.add_child(h_lbl)

	var per_u: Array = debrief.get("per_unit", []) as Array
	for item_var in per_u:
		var it: Dictionary = item_var as Dictionary
		var u_cap: int = int(it.get("captured", 0))
		var u_des: int = int(it.get("deserted", 0))
		var loss_s: String = (" · 被俘 %d · 逃散 %d" % [u_cap, u_des]) if (u_cap > 0 or u_des > 0) else ""
		var row_lbl: Label = UITheme.make_label(
			"· %s：出战 %d 人 · 击杀 %d · 阵亡 %d · 负伤 %d%s · 经验 +%d XP" % [
				String(it.get("name_zh", "")),
				int(it.get("deployed", 0)),
				int(it.get("kills", 0)),
				int(it.get("killed", 0)),
				int(it.get("wounded", 0)),
				loss_s,
				int(it.get("xp", 0)),
			],
			13, UITheme.TEXT_MAIN
		)
		_debrief_rows.add_child(row_lbl)

	_btn_debrief_upgrade.visible = bool(debrief.get("has_upgrades", false))
	_btn_debrief_character.visible = bool(debrief.get("has_hero_points", false))
	_debrief_backdrop.visible = true


func _build_ui() -> void:
	_root = Control.new()
	_root.name = "CampaignHUDRoot"
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	_build_top_bar()
	_build_controls_hint_and_bounty()
	_build_bottom_dock()
	_build_minimap_panel()
	_build_settlement_hover()
	_build_siege_panel()
	_build_debrief_modal()

	# Embedded campaign modals
	party_modal = CampaignPartyModal.new()
	party_modal.name = "CampaignPartyModal"
	party_modal.party_changed.connect(func() -> void: modal_state_changed.emit())
	party_modal.closed.connect(func() -> void: modal_state_changed.emit())
	party_modal.open_character_requested.connect(func(hid: String) -> void: character_modal_requested.emit(hid))
	party_modal.encyclopedia_requested.connect(open_encyclopedia)
	_root.add_child(party_modal)

	character_modal = CampaignCharacterModal.new()
	character_modal.name = "CampaignCharacterModal"
	character_modal.character_changed.connect(func() -> void: modal_state_changed.emit())
	character_modal.closed.connect(func() -> void: modal_state_changed.emit())
	character_modal.open_party_requested.connect(func() -> void: party_modal_requested.emit())
	_root.add_child(character_modal)

	kingdom_modal = CampaignKingdomModal.new()
	kingdom_modal.name = "CampaignKingdomModal"
	kingdom_modal.state_changed.connect(func() -> void: modal_state_changed.emit())
	kingdom_modal.closed.connect(func() -> void: modal_state_changed.emit())
	kingdom_modal.encyclopedia_requested.connect(open_encyclopedia)
	_root.add_child(kingdom_modal)
	lord_dialogue_modal = CampaignLordDialogueModal.new()
	lord_dialogue_modal.name = "CampaignLordDialogueModal"
	lord_dialogue_modal.finished.connect(func() -> void: modal_state_changed.emit())
	lord_dialogue_modal.allegiance_changed.connect(func() -> void: modal_state_changed.emit())
	lord_dialogue_modal.encyclopedia_requested.connect(open_encyclopedia)
	_root.add_child(lord_dialogue_modal)

	settlement_modal = CampaignSettlementModal.new()
	settlement_modal.name = "CampaignSettlementModal"
	settlement_modal.state_changed.connect(func() -> void: modal_state_changed.emit())
	settlement_modal.closed.connect(func() -> void: modal_state_changed.emit())
	settlement_modal.rest_started.connect(func(sid: String) -> void: settlement_rest_started.emit(sid))
	settlement_modal.encyclopedia_requested.connect(open_encyclopedia)
	_root.add_child(settlement_modal)

	battle_group_modal = CampaignBattleGroupModal.new()
	battle_group_modal.name = "CampaignBattleGroupModal"
	battle_group_modal.fight_requested.connect(func(bid: String, gs: Array[Dictionary], hids: Array[String], cmd_id: String) -> void:
		encounter_fight_requested.emit(bid, gs, hids, cmd_id)
	)
	battle_group_modal.auto_resolve_requested.connect(func(bid: String, gs: Array[Dictionary], hids: Array[String], cmd_id: String) -> void:
		encounter_auto_requested.emit(bid, gs, hids, cmd_id)
	)
	battle_group_modal.retreat_requested.connect(func(bid: String) -> void: encounter_retreat_requested.emit(bid))
	battle_group_modal.rearguard_requested.connect(func(bid: String) -> void: encounter_rearguard_requested.emit(bid))
	battle_group_modal.join_fight_requested.connect(func(ob_id: String, gs: Array[Dictionary], hids: Array[String], cmd_id: String) -> void:
		join_fight_requested.emit(ob_id, gs, hids, cmd_id)
	)
	battle_group_modal.join_auto_requested.connect(func(ob_id: String, gs: Array[Dictionary], hids: Array[String], cmd_id: String) -> void:
		join_auto_requested.emit(ob_id, gs, hids, cmd_id)
	)
	battle_group_modal.join_decline_requested.connect(func(ob_id: String) -> void: join_decline_requested.emit(ob_id))
	battle_group_modal.siege_fight_requested.connect(siege_fight_requested.emit)
	battle_group_modal.siege_auto_requested.connect(siege_auto_requested.emit)
	_root.add_child(battle_group_modal)

	_build_save_confirm_modal()
	# Keep global callout banner above all modals so save errors and notices are never occluded
	_build_callout_banner()
	ending_modal = CampaignEndingModal.new()
	ending_modal.name = "CampaignEndingModal"
	ending_modal.finished.connect(func() -> void: modal_state_changed.emit())
	_root.add_child(ending_modal)

	# Tutorial overlay on a higher CanvasLayer so compact guidance stays visible above modals
	var tut_layer: CanvasLayer = CanvasLayer.new()
	tut_layer.name = "CampaignTutorialLayer"
	tut_layer.layer = 15
	add_child(tut_layer)

	tutorial_panel = TutorialGuidePanel.new()
	tutorial_panel.name = "TutorialGuidePanel"
	tutorial_panel.set_top_offset(76.0)
	tutorial_panel.helper_action_requested.connect(func(aid: String) -> void: tutorial_helper_requested.emit(aid))
	tutorial_panel.tutorial_closed.connect(func() -> void: sync_tutorial_overlay())
	tutorial_panel.tutorial_finished.connect(func(tr: String) -> void:
		sync_tutorial_overlay()
		tutorial_finished.emit(tr)
	)
	tut_layer.add_child(tutorial_panel)

	var encyclopedia_layer: CanvasLayer = CanvasLayer.new()
	encyclopedia_layer.name = "EncyclopediaLayer"
	encyclopedia_layer.layer = 16
	add_child(encyclopedia_layer)
	encyclopedia_modal = CampaignEncyclopediaModal.new()
	encyclopedia_modal.name = "Encyclopedia"
	encyclopedia_modal.visibility_changed.connect(func() -> void: modal_state_changed.emit())
	encyclopedia_layer.add_child(encyclopedia_modal)


func _build_settlement_hover() -> void:
	_settlement_hover = PanelContainer.new()
	_settlement_hover.name = "SettlementHover"
	_settlement_hover.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_settlement_hover.add_theme_stylebox_override("panel", UITheme.make_panel_style(UITheme.BG_DARK, UITheme.BORDER_MUTED, 1, 4, 11.0, 7.0))
	_settlement_hover.hide()
	_root.add_child(_settlement_hover)
	var content: VBoxContainer = VBoxContainer.new()
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_theme_constant_override("separation", 3)
	_settlement_hover.add_child(content)
	_settlement_hover_title = UITheme.make_label("", 16, UITheme.GOLD)
	_settlement_hover_info = UITheme.make_label("", 13, UITheme.TEXT_MAIN)
	content.add_child(_settlement_hover_title)
	content.add_child(_settlement_hover_info)


func _refresh_siege_panel(campaign: CampaignWorld, siege: Dictionary) -> void:
	_siege_id = String(siege.get("id", ""))
	_siege_target = campaign.get_settlement(String(siege["settlement_id"])) if not siege.is_empty() else null
	_siege_panel.visible = _siege_target != null
	if _siege_target == null:
		return
	var ready: bool = String(siege["state"]) == "assault_ready"
	var allied: bool = (siege["attacker_party_ids"] as Array).front() != campaign.player.id
	var progress: float = campaign.sieges.progress_ratio(siege)
	_siege_title.text = "%s · %s" % ["联军围城" if allied else "围城", _siege_target.name_zh]
	_siege_status.text = "云梯就绪 · 可发起总攻" if ready else _siege_stage_zh(siege, progress)
	_siege_hint.text = "驻扎消耗军粮。离营后，友军仍可继续围城。" if allied else "驻扎消耗军粮。撤离营地将解除围城。"
	_siege_progress.value = progress
	_siege_attack.disabled = not ready
	_siege_auto.disabled = not ready
	_siege_lift.text = "退出围城" if allied else "撤围"


static func _siege_stage_zh(siege: Dictionary, progress: float) -> String:
	match String(siege["state"]):
		"march": return "向据点进军"
		"assault_ready": return "云梯就绪"
		"assaulting": return "正在总攻"
		_: return "云梯准备 %d%%" % floori(progress * 100.0)


func _refresh_siege_markers(campaign: CampaignWorld, vision: float) -> void:
	var alive: Dictionary = {}
	for siege: Dictionary in campaign.sieges.active_sieges():
		var sid: String = String(siege["id"])
		var fort: CampaignSettlement = campaign.get_settlement(String(siege["settlement_id"]))
		var allied: bool = siege["attacker_faction"] == campaign.diplomacy.player_liege
		if not allied and campaign.player.pos.distance_squared_to(fort.pos) > vision * vision:
			continue
		alive[sid] = true
		if not _siege_markers.has(sid):
			var new_marker: SiegeMapMarker = SiegeMapMarker.new()
			new_marker.name = "SiegeMarker_" + sid
			_root.add_child(new_marker)
			_root.move_child(new_marker, 0)
			_siege_markers[sid] = new_marker
		var marker: SiegeMapMarker = _siege_markers[sid]
		var tint: Color = UITheme.GOLD if sid == _siege_id else (UITheme.ACCENT_GOOD if allied else UITheme.ACCENT_BAD)
		var progress: float = campaign.sieges.progress_ratio(siege)
		marker.target = fort.pos
		marker.set_stage(_siege_stage_zh(siege, progress), progress, tint)
	for sid in _siege_markers.keys():
		if not alive.has(sid):
			_siege_markers[sid].hide()
			_siege_markers[sid].queue_free()
			_siege_markers.erase(sid)


static func _make_siege_progress(height: float) -> ProgressBar:
	var progress: ProgressBar = ProgressBar.new()
	progress.max_value = 1.0
	progress.step = 0.0
	progress.show_percentage = false
	progress.mouse_filter = Control.MOUSE_FILTER_IGNORE
	progress.custom_minimum_size.y = height
	progress.add_theme_stylebox_override("background", UITheme.make_bar_bg())
	progress.add_theme_stylebox_override("fill", UITheme.make_bar_fill(UITheme.GOLD))
	return progress


func _build_siege_panel() -> void:
	_siege_panel = PanelContainer.new()
	_siege_panel.name = "SiegeCampPanel"
	_siege_panel.position = Vector2(14.0, 111.0)
	_siege_panel.custom_minimum_size.x = 352.0
	_siege_panel.add_theme_stylebox_override("panel", UITheme.make_panel_style(UITheme.BG_PANEL, UITheme.GOLD, 2, 5, 12.0, 9.0))
	_siege_panel.hide()
	_root.add_child(_siege_panel)
	var content: VBoxContainer = VBoxContainer.new()
	content.add_theme_constant_override("separation", 6)
	_siege_panel.add_child(content)
	_siege_title = UITheme.make_label("", 18, UITheme.GOLD)
	content.add_child(_siege_title)
	_siege_status = UITheme.make_label("", 14)
	content.add_child(_siege_status)
	_siege_progress = _make_siege_progress(9.0)
	content.add_child(_siege_progress)
	_siege_hint = UITheme.make_label("", 12, UITheme.TEXT_DIM)
	content.add_child(_siege_hint)
	var actions: HBoxContainer = HBoxContainer.new()
	actions.add_theme_constant_override("separation", 6)
	content.add_child(actions)
	_siege_attack = UITheme.make_button("发起总攻", Vector2(112.0, 35.0), 15)
	UITheme.apply_button_plaque(_siege_attack, Color(0.56, 0.36, 0.14))
	_siege_attack.add_theme_color_override("font_color", UITheme.GOLD)
	_siege_attack.pressed.connect(func() -> void: siege_attack_requested.emit(_siege_id))
	actions.add_child(_siege_attack)
	_siege_auto = UITheme.make_button("自动结算", Vector2(108.0, 35.0), 14)
	_siege_auto.tooltip_text = "使用默认出战编组；自动结算时，守军占据城墙优势。"
	_siege_auto.pressed.connect(func() -> void: siege_quick_resolve_requested.emit(_siege_id))
	actions.add_child(_siege_auto)
	_siege_lift = UITheme.make_button("撤围", Vector2(82.0, 35.0), 14)
	_siege_lift.pressed.connect(func() -> void: siege_lift_requested.emit(_siege_id))
	actions.add_child(_siege_lift)


class SiegeMapMarker extends PanelContainer:
	var target: Vector2
	var _progress: ProgressBar
	var _status: Label
	var _tint: Color

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_theme_stylebox_override("panel", UITheme.make_panel_style(UITheme.BG_DARK, UITheme.BORDER_MUTED, 1, 4, 7.0, 4.0))
		hide()
		var row: HBoxContainer = HBoxContainer.new()
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(row)
		var icon: TextureRect = TextureRect.new()
		icon.texture = ViewAssetUtils.load_texture("res://assets/sprites/siege/war_tent.png")
		icon.custom_minimum_size = Vector2(34.0, 28.0)
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(icon)
		var text: VBoxContainer = VBoxContainer.new()
		text.custom_minimum_size.x = 80.0
		text.mouse_filter = Control.MOUSE_FILTER_IGNORE
		text.add_theme_constant_override("separation", 2)
		row.add_child(text)
		_status = UITheme.make_label("", 13, UITheme.GOLD)
		text.add_child(_status)
		_progress = CampaignHUD._make_siege_progress(5.0)
		text.add_child(_progress)

	func set_stage(caption: String, ratio: float, tint: Color) -> void:
		_status.text = caption
		_progress.value = ratio
		if tint != _tint:
			_tint = tint
			_status.add_theme_color_override("font_color", tint)
			_progress.add_theme_stylebox_override("fill", UITheme.make_bar_fill(tint))


func _build_top_bar() -> void:
	var top_center: CenterContainer = CenterContainer.new()
	top_center.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top_center.offset_top = 8.0
	top_center.offset_bottom = 66.0
	top_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(top_center)

	var bar: PanelContainer = PanelContainer.new()
	bar.custom_minimum_size = Vector2(1280.0, 52.0)
	bar.add_theme_stylebox_override("panel", UITheme.make_panel_style(UITheme.BG_DARK, UITheme.GOLD, 2, 5, 12.0, 6.0))
	top_center.add_child(bar)

	var hb: HBoxContainer = HBoxContainer.new()
	hb.add_theme_constant_override("separation", 10)
	hb.alignment = BoxContainer.ALIGNMENT_CENTER
	bar.add_child(hb)

	_lbl_time = UITheme.make_label("第 1 天 08:00", 15, UITheme.GOLD)
	hb.add_child(_lbl_time)

	_lbl_status = UITheme.make_label("原地静止", 12, UITheme.TEXT_DIM)
	_lbl_status.custom_minimum_size = Vector2(118.0, 0.0)
	hb.add_child(_lbl_status)

	_btn_pause = UITheme.make_button("暂停", Vector2(68.0, 30.0), 12)
	_btn_pause.pressed.connect(func() -> void: pause_toggled.emit())
	hb.add_child(_btn_pause)

	_btn_speed = UITheme.make_button("1.0x", Vector2(60.0, 30.0), 12)
	_btn_speed.pressed.connect(func() -> void: speed_toggled.emit())
	hb.add_child(_btn_speed)

	_btn_camp = UITheme.make_button("扎营休整", Vector2(92.0, 30.0), 12)
	_btn_camp.pressed.connect(func() -> void: camp_toggled.emit())
	hb.add_child(_btn_camp)

	_btn_stop_rest = UITheme.make_button("结束休养", Vector2(78.0, 30.0), 12)
	_btn_stop_rest.visible = false
	_btn_stop_rest.add_theme_color_override("font_color", UITheme.GOLD)
	_btn_stop_rest.pressed.connect(func() -> void: stop_rest_requested.emit())
	hb.add_child(_btn_stop_rest)

	hb.add_child(VSeparator.new())

	_lbl_gold = UITheme.make_label("金", 15, UITheme.GOLD)
	hb.add_child(_lbl_gold)

	_lbl_food = UITheme.make_label("军粮", 14, UITheme.TEXT_MAIN)
	hb.add_child(_lbl_food)

	_lbl_weight = UITheme.make_label("重35/340", 12, UITheme.TEXT_DIM)
	hb.add_child(_lbl_weight)

	_lbl_morale = UITheme.make_label("士气", 14, UITheme.TEXT_MAIN)
	hb.add_child(_lbl_morale)

	_lbl_party = UITheme.make_label("兵力", 14, UITheme.TEXT_MAIN)
	hb.add_child(_lbl_party)

	_lbl_payroll = UITheme.make_label("发饷", 12, UITheme.TEXT_DIM)
	hb.add_child(_lbl_payroll)

	_lbl_standing = UITheme.make_label("自由佣兵团", 13, UITheme.GOLD)
	hb.add_child(_lbl_standing)
	for stat_lbl in [_lbl_gold, _lbl_food, _lbl_weight, _lbl_morale, _lbl_party, _lbl_payroll, _lbl_standing]:
		(stat_lbl as Label).mouse_filter = Control.MOUSE_FILTER_PASS


func _build_controls_hint_and_bounty() -> void:
	var hint_panel: PanelContainer = PanelContainer.new()
	_hint_panel = hint_panel
	hint_panel.anchor_left = 0.0
	hint_panel.anchor_top = 0.0
	hint_panel.offset_left = 14.0
	hint_panel.offset_top = 74.0
	hint_panel.add_theme_stylebox_override("panel", UITheme.make_panel_style(Color(0.11, 0.10, 0.09, 0.80), UITheme.BORDER_MUTED, 1, 4, 8.0, 5.0))
	hint_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(hint_panel)

	var hlbl: Label = UITheme.make_label(
		"右键：行军 / 进城 / 交谈 / 追击 / 助战  |  Alt+左键：百科  |  Alt+右键：交涉  |  Ctrl+右键：强攻  |  滚轮：缩放  |  WASD：平移  |  Space：扎营  |  F：回中  |  N：百科  |  H：提示",
		11, UITheme.TEXT_DIM
	)
	hlbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hint_panel.add_child(hlbl)

	_bounty_panel = PanelContainer.new()
	_bounty_panel.anchor_left = 1.0
	_bounty_panel.anchor_right = 1.0
	_bounty_panel.anchor_top = 0.0
	_bounty_panel.offset_left = -360.0
	_bounty_panel.offset_right = -14.0
	_bounty_panel.offset_top = 74.0
	_bounty_panel.visible = false
	_bounty_panel.add_theme_stylebox_override("panel", UITheme.make_panel_style(UITheme.BG_PANEL, UITheme.GOLD, 1, 5, 10.0, 6.0))
	_bounty_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(_bounty_panel)

	var bounty_hb: HBoxContainer = HBoxContainer.new()
	bounty_hb.add_theme_constant_override("separation", 8)
	bounty_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	_bounty_panel.add_child(bounty_hb)

	_lbl_bounty = UITheme.make_label("", 12, UITheme.TEXT_MAIN)
	_lbl_bounty.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lbl_bounty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_lbl_bounty.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bounty_hb.add_child(_lbl_bounty)

	_btn_bounty_abandon = UITheme.make_button("放弃", Vector2(46.0, 26.0), 11)
	_btn_bounty_abandon.tooltip_text = "双击放弃当前城镇悬赏（可重新接取其他城镇任务）"
	_btn_bounty_abandon.add_theme_color_override("font_color", Color(0.94, 0.64, 0.56))
	_btn_bounty_abandon.pressed.connect(func() -> void:
		if not _bounty_abandon_armed:
			_bounty_abandon_armed = true
			_btn_bounty_abandon.text = "确认?"
			return
		_bounty_abandon_armed = false
		bounty_abandon_requested.emit()
	)
	bounty_hb.add_child(_btn_bounty_abandon)


func _build_callout_banner() -> void:
	var callout_layer: CanvasLayer = CanvasLayer.new()
	callout_layer.name = "CampaignCalloutLayer"
	callout_layer.layer = 14
	add_child(callout_layer)

	_callout_wrap = CenterContainer.new()
	_callout_wrap.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_callout_wrap.offset_top = 74.0
	_callout_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	callout_layer.add_child(_callout_wrap)

	_callout_panel = PanelContainer.new()
	_callout_panel.visible = false
	_callout_panel.add_theme_stylebox_override("panel", UITheme.make_panel_style(UITheme.BG_DARK, UITheme.GOLD, 2, 5, 16.0, 7.0))
	_callout_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_callout_panel.tooltip_text = "点击或按 Esc 关闭"
	_callout_panel.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and (ev as InputEventMouseButton).pressed:
			dismiss_callout()
			_callout_panel.accept_event()
	)
	_callout_wrap.add_child(_callout_panel)

	_lbl_callout = UITheme.make_label("", 15, UITheme.GOLD)
	_lbl_callout.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_callout_panel.add_child(_lbl_callout)


func _build_bottom_dock() -> void:
	var dock_vb: VBoxContainer = VBoxContainer.new()
	dock_vb.anchor_left = 0.0
	dock_vb.anchor_top = 1.0
	dock_vb.anchor_bottom = 1.0
	dock_vb.grow_vertical = Control.GROW_DIRECTION_BEGIN
	dock_vb.offset_left = 14.0
	dock_vb.offset_right = 784.0
	dock_vb.offset_top = -174.0
	dock_vb.offset_bottom = -14.0
	dock_vb.alignment = BoxContainer.ALIGNMENT_END
	dock_vb.add_theme_constant_override("separation", 6)
	dock_vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(dock_vb)

	# Event log panel (grows upward with bounded scroll when expanded so action buttons stay anchored)
	var log_panel: PanelContainer = PanelContainer.new()
	_log_panel = log_panel
	log_panel.custom_minimum_size = Vector2(540.0, 0.0)
	log_panel.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	log_panel.add_theme_stylebox_override("panel", UITheme.make_panel_style(Color(0.10, 0.09, 0.08, 0.84), UITheme.BORDER_MUTED, 1, 4, 8.0, 6.0))
	log_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	log_panel.tooltip_text = "点击展开 / 收起战报日志"
	log_panel.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and (ev as InputEventMouseButton).pressed and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
			_log_expanded = not _log_expanded
			if _log_scroll != null:
				_log_scroll.custom_minimum_size = Vector2(524.0, 176.0 if _log_expanded else 0.0)
				_log_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO if _log_expanded else ScrollContainer.SCROLL_MODE_DISABLED
			if _last_campaign != null:
				_refresh_event_log(_last_campaign)
	)
	dock_vb.add_child(log_panel)

	_log_scroll = ScrollContainer.new()
	_log_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_log_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_log_scroll.custom_minimum_size = Vector2(524.0, 0.0)
	_log_scroll.mouse_filter = Control.MOUSE_FILTER_PASS
	log_panel.add_child(_log_scroll)

	_event_vbox = VBoxContainer.new()
	_event_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_event_vbox.add_theme_constant_override("separation", 2)
	_event_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_log_scroll.add_child(_event_vbox)

	# Action buttons row
	var btn_hb: HBoxContainer = HBoxContainer.new()
	btn_hb.name = "CampaignActions"
	btn_hb.add_theme_constant_override("separation", 6)
	dock_vb.add_child(btn_hb)

	_btn_party = UITheme.make_button("部队 (P)", Vector2(102.0, 38.0), 13)
	_btn_party.pressed.connect(func() -> void: party_modal_requested.emit())
	btn_hb.add_child(_btn_party)

	_btn_character = UITheme.make_button("角色 (C)", Vector2(90.0, 38.0), 13)
	_btn_character.pressed.connect(func() -> void: character_modal_requested.emit(""))
	btn_hb.add_child(_btn_character)

	var btn_kingdom: Button = UITheme.make_button("王国 (K)", Vector2(76.0, 38.0), 13)
	btn_kingdom.tooltip_text = "六国战局、你的身份（雇佣兵/封臣）、俘虏的领主"
	btn_kingdom.pressed.connect(func() -> void: kingdom_modal_requested.emit(CampaignKingdomModal.TAB_REALM))
	btn_hb.add_child(btn_kingdom)

	var btn_journal: Button = UITheme.make_button("任务 (J)", Vector2(76.0, 38.0), 13)
	btn_journal.tooltip_text = "主线「空冕：护冕之路」与进行中的委托"
	btn_journal.pressed.connect(func() -> void: kingdom_modal_requested.emit(CampaignKingdomModal.TAB_JOURNAL))
	btn_hb.add_child(btn_journal)

	var btn_encyclopedia: Button = UITheme.make_button("百科 (N)", Vector2(86.0, 38.0), 13)
	btn_encyclopedia.name = "EncyclopediaButton"
	btn_encyclopedia.tooltip_text = "查阅人物、王国、兵种与战役史料"
	btn_encyclopedia.pressed.connect(func() -> void: encyclopedia_requested.emit(""))
	btn_hb.add_child(btn_encyclopedia)

	var btn_focus: Button = UITheme.make_button("回中 (F)", Vector2(78.0, 38.0), 12)
	btn_focus.pressed.connect(func() -> void: focus_player_requested.emit())
	btn_hb.add_child(btn_focus)

	var btn_save: Button = UITheme.make_button("保存 (F5)", Vector2(88.0, 38.0), 12)
	btn_save.pressed.connect(func() -> void: save_requested.emit())
	btn_hb.add_child(btn_save)

	_btn_tutorial = UITheme.make_button("教程", Vector2(62.0, 38.0), 12)
	_btn_tutorial.tooltip_text = "开启或关闭大世界战役新手实操指引"
	_btn_tutorial.pressed.connect(func() -> void: tutorial_toggle_requested.emit())
	btn_hb.add_child(_btn_tutorial)

	var btn_menu: Button = UITheme.make_button("菜单", Vector2(58.0, 38.0), 12)
	btn_menu.tooltip_text = "返回主菜单"
	btn_menu.pressed.connect(func() -> void: main_menu_requested.emit())
	btn_hb.add_child(btn_menu)


func _build_minimap_panel() -> void:
	var panel: PanelContainer = PanelContainer.new()
	panel.name = "CampaignMinimapPanel"
	panel.anchor_left = 1.0
	panel.anchor_right = 1.0
	panel.anchor_top = 1.0
	panel.anchor_bottom = 1.0
	panel.offset_left = -268.0
	panel.offset_right = -14.0
	panel.offset_top = -208.0
	panel.offset_bottom = -14.0
	panel.add_theme_stylebox_override("panel", UITheme.make_panel_style(UITheme.BG_DARK, UITheme.GOLD, 2, 5, 6.0, 6.0))
	_root.add_child(panel)

	var vb: VBoxContainer = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 4)
	panel.add_child(vb)

	var mlbl: Label = UITheme.make_label("六国战略沙盘（点击跳转视角）", 11, UITheme.GOLD)
	mlbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(mlbl)

	_minimap = CampaignMinimapWidget.new()
	_minimap.custom_minimum_size = Vector2(236.0, 162.0)
	_minimap.clicked_world.connect(func(xz: Vector2) -> void: minimap_clicked.emit(xz))
	vb.add_child(_minimap)


func _build_debrief_modal() -> void:
	_debrief_backdrop = ColorRect.new()
	_debrief_backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	_debrief_backdrop.color = Color(0.04, 0.03, 0.03, 0.74)
	_debrief_backdrop.visible = false
	_debrief_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(_debrief_backdrop)

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_debrief_backdrop.add_child(center)

	var modal: PanelContainer = PanelContainer.new()
	modal.custom_minimum_size = Vector2(760.0, 440.0)
	modal.add_theme_stylebox_override("panel", UITheme.make_panel_style(UITheme.BG_DARK, UITheme.GOLD, 3, 6, 18.0, 14.0))
	center.add_child(modal)

	var vb: VBoxContainer = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	modal.add_child(vb)

	_debrief_title = UITheme.make_label("战斗结算", 24, UITheme.GOLD)
	_debrief_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(_debrief_title)

	_debrief_summary = UITheme.make_label("", 14, UITheme.TEXT_MAIN)
	_debrief_summary.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_debrief_summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(_debrief_summary)

	vb.add_child(HSeparator.new())

	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_child(scroll)
	_debrief_rows = VBoxContainer.new()
	_debrief_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_debrief_rows.add_theme_constant_override("separation", 5)
	scroll.add_child(_debrief_rows)

	var footer: HBoxContainer = HBoxContainer.new()
	footer.alignment = BoxContainer.ALIGNMENT_CENTER
	footer.add_theme_constant_override("separation", 14)
	vb.add_child(footer)

	_btn_debrief_upgrade = UITheme.make_button("⬆ 立即进阶兵种 (P)", Vector2(180.0, 40.0), 14)
	_btn_debrief_upgrade.add_theme_color_override("font_color", Color(0.58, 0.96, 0.56))
	_btn_debrief_upgrade.pressed.connect(func() -> void:
		_debrief_backdrop.visible = false
		party_modal_requested.emit()
	)
	footer.add_child(_btn_debrief_upgrade)

	_btn_debrief_character = UITheme.make_button("★ 分配英雄技能 (C)", Vector2(180.0, 40.0), 14)
	_btn_debrief_character.add_theme_color_override("font_color", UITheme.GOLD)
	_btn_debrief_character.pressed.connect(func() -> void:
		_debrief_backdrop.visible = false
		character_modal_requested.emit("")
	)
	footer.add_child(_btn_debrief_character)

	var btn_ok: Button = UITheme.make_button("继续征程", Vector2(160.0, 40.0), 14)
	btn_ok.add_theme_color_override("font_color", UITheme.GOLD)
	btn_ok.pressed.connect(func() -> void:
		_debrief_backdrop.visible = false
		modal_state_changed.emit()
	)
	footer.add_child(btn_ok)


func _build_save_confirm_modal() -> void:
	_save_confirm_backdrop = ColorRect.new()
	_save_confirm_backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	_save_confirm_backdrop.color = Color(0.03, 0.03, 0.02, 0.66)
	_save_confirm_backdrop.visible = false
	_save_confirm_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(_save_confirm_backdrop)

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_save_confirm_backdrop.add_child(center)

	var modal: PanelContainer = PanelContainer.new()
	modal.custom_minimum_size = Vector2(560.0, 260.0)
	modal.add_theme_stylebox_override("panel", UITheme.make_panel_style(UITheme.BG_DARK, UITheme.GOLD, 2, 7, 22.0, 18.0))
	center.add_child(modal)

	var vb: VBoxContainer = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 14)
	modal.add_child(vb)

	var title: Label = UITheme.make_label("保存新手教程进度", 20, UITheme.GOLD)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(title)

	_save_confirm_body = UITheme.make_label("", 13, UITheme.TEXT_MAIN)
	_save_confirm_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(_save_confirm_body)

	var btn_tut: Button = UITheme.make_button("保存到独立教程存档槽（推荐，不覆盖正式档）", Vector2(460.0, 42.0), 14)
	btn_tut.add_theme_color_override("font_color", Color(0.76, 0.96, 0.72))
	btn_tut.add_theme_stylebox_override("normal", UITheme.make_panel_style(Color(0.15, 0.22, 0.14, 0.96), Color(0.52, 0.74, 0.44, 0.95), 2, 5, 12.0, 8.0))
	btn_tut.pressed.connect(func() -> void:
		_save_confirm_backdrop.visible = false
		modal_state_changed.emit()
		tutorial_save_slot_confirmed.emit()
	)
	vb.add_child(btn_tut)

	var foot: HBoxContainer = HBoxContainer.new()
	foot.alignment = BoxContainer.ALIGNMENT_CENTER
	foot.add_theme_constant_override("separation", 12)
	vb.add_child(foot)

	_btn_save_formal = UITheme.make_button("覆盖正式档并转为正式战役", Vector2(250.0, 38.0), 13)
	_btn_save_formal.add_theme_color_override("font_color", Color(0.98, 0.78, 0.42))
	_btn_save_formal.pressed.connect(func() -> void:
		_save_confirm_backdrop.visible = false
		modal_state_changed.emit()
		tutorial_save_formal_confirmed.emit()
	)
	foot.add_child(_btn_save_formal)

	var btn_cancel: Button = UITheme.make_button("取消", Vector2(120.0, 38.0), 13)
	btn_cancel.pressed.connect(close_tutorial_save_confirm)
	foot.add_child(btn_cancel)


class CampaignMinimapWidget extends Control:
	signal clicked_world(xz: Vector2)

	var _half_x: float = 240.0
	var _half_z: float = 175.0
	var _settlements: Array[Dictionary] = []
	var _bandits: Array[Vector2] = []
	var _lords: Array[Dictionary] = []
	var _caravans: Array[Vector2] = []
	var _battles: Array[Vector2] = []
	var _player_pos: Vector2 = Vector2.ZERO
	var _cam_pos: Vector2 = Vector2.ZERO
	var _vision_radius: float = 46.0
	var _terrain_tex: ImageTexture = null
	var _terrain_tex_key: String = ""

	func _ensure_terrain_texture(terrain: CampaignTerrain) -> void:
		var key: String = "%.1f_%.1f_%d" % [terrain.half_x, terrain.half_z, terrain.bridges.size()]
		if _terrain_tex != null and _terrain_tex_key == key:
			return
		var w: int = 192
		var h: int = 140
		var img: Image = Image.create(w, h, false, Image.FORMAT_RGBA8)
		for py in range(h):
			var wz: float = lerpf(-terrain.half_z, terrain.half_z, (float(py) + 0.5) / float(h))
			for px in range(w):
				var wx: float = lerpf(-terrain.half_x, terrain.half_x, (float(px) + 0.5) / float(w))
				if terrain.is_in_sea(wx, wz):
					img.set_pixel(px, py, Color(0.11, 0.20, 0.27, 1.0))
					continue
				var lk: String = terrain.get_lake_kind_at(wx, wz)
				if lk == "alpine":
					img.set_pixel(px, py, Color(0.16, 0.34, 0.46, 1.0))
					continue
				elif lk == "salt":
					img.set_pixel(px, py, Color(0.62, 0.72, 0.72, 1.0))
					continue
				elif lk == "oasis":
					img.set_pixel(px, py, Color(0.24, 0.50, 0.42, 1.0))
					continue
				var bw: Dictionary = terrain.get_biome_weights(wx, wz)
				var col: Color = (
					Color(0.39, 0.47, 0.28) * float(bw["temperate"])
					+ Color(0.33, 0.40, 0.29) * float(bw["highland"])
					+ Color(0.29, 0.39, 0.36) * float(bw["valgard"])
					+ Color(0.76, 0.80, 0.84) * float(bw["snow"])
					+ Color(0.62, 0.48, 0.30) * float(bw["steppe"])
					+ Color(0.76, 0.64, 0.41) * float(bw["desert"])
				)
				var gy: float = terrain.get_height(wx, wz)
				if terrain.is_blocked_by_mountain(wx, wz) or gy > 6.2:
					col = col.lerp(Color(0.32, 0.28, 0.25), 0.65)
				elif terrain.get_major_river_distance(wx, wz) < 3.4:
					col = Color(0.17, 0.37, 0.50)
				elif terrain.get_river_distance(wx, wz) < 2.2:
					col = col.lerp(Color(0.20, 0.40, 0.52), 0.7)
				elif terrain.get_road_distance(wx, wz) < 2.2:
					col = col.lerp(Color(0.74, 0.66, 0.48), 0.48)
				img.set_pixel(px, py, col)
		_terrain_tex = ImageTexture.create_from_image(img)
		_terrain_tex_key = key

	func update_snapshot(campaign: CampaignWorld, cam_focus: Vector2, vision_radius_override: float = -1.0) -> void:
		_half_x = campaign.terrain.half_x
		_half_z = campaign.terrain.half_z
		_ensure_terrain_texture(campaign.terrain)
		_player_pos = campaign.player.pos
		_cam_pos = cam_focus
		_vision_radius = vision_radius_override if vision_radius_override >= 0.0 else campaign.get_player_vision_radius()
		_settlements.clear()
		for s in campaign.settlements:
			var fdef: Dictionary = campaign.registry.get_faction(s.faction_id)
			var col: Color = Color.from_string(String(fdef.get("primary_color", "#D4A338")), UITheme.GOLD)
			_settlements.append({"pos": s.pos, "kind": s.kind, "col": col})
		_bandits.clear()
		for b in campaign.bandits:
			if campaign.is_bandit_spotted(b, _vision_radius):
				_bandits.append(b.pos)
		_lords.clear()
		for l in campaign.lords:
			if l.is_active_on_map() and campaign.is_party_spotted(l, _vision_radius):
				var lfdef: Dictionary = campaign.registry.get_faction(l.faction_id)
				var lcol: Color = Color.from_string(String(lfdef.get("primary_color", "#D4A338")), UITheme.GOLD)
				_lords.append({"pos": l.pos, "col": lcol})
		_caravans.clear()
		for c in campaign.caravans:
			if c.is_active_on_map() and campaign.is_party_spotted(c, _vision_radius):
				_caravans.append(c.pos)
		_battles.clear()
		for ob in campaign.overworld_battles:
			if campaign.is_battle_spotted(ob, _vision_radius):
				_battles.append(ob.pos)
		queue_redraw()

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton:
			var mb: InputEventMouseButton = event as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
				var uv: Vector2 = Vector2(
					clampf(mb.position.x / maxf(1.0, size.x), 0.0, 1.0),
					clampf(mb.position.y / maxf(1.0, size.y), 0.0, 1.0)
				)
				var wx: float = lerpf(-_half_x, _half_x, uv.x)
				var wz: float = lerpf(-_half_z, _half_z, uv.y)
				clicked_world.emit(Vector2(wx, wz))

	func _draw() -> void:
		# Real baked terrain/coast/biome/mountain/river cartography texture
		if _terrain_tex != null:
			draw_texture_rect(_terrain_tex, Rect2(Vector2.ZERO, size), false)
		else:
			draw_rect(Rect2(Vector2.ZERO, size), Color(0.13, 0.22, 0.29, 1.0))

		# Settlements (villages first, then castles, then towns on top so major hubs stay clear across 102 dots)
		for pass_kind in ["village", "castle", "town"]:
			for s in _settlements:
				var kind: String = String(s["kind"])
				if kind != pass_kind:
					continue
				var sp: Vector2 = _world_to_px(s["pos"] as Vector2)
				var col: Color = s["col"] as Color
				var r: float = 3.5 if kind == "town" else (2.3 if kind == "castle" else 1.45)
				draw_circle(sp, r + 0.85, Color(0.08, 0.07, 0.06))
				draw_circle(sp, r, col.lightened(0.25))

		# Roaming bandits
		for bp in _bandits:
			draw_circle(_world_to_px(bp), 2.1, Color(0.92, 0.32, 0.26))

		# Kingdom Caravans (warm ivory/gold squares)
		for cp_v in _caravans:
			var cpx: Vector2 = _world_to_px(cp_v)
			draw_rect(Rect2(cpx - Vector2(2.6, 2.6), Vector2(5.2, 5.2)), Color(0.10, 0.08, 0.05))
			draw_rect(Rect2(cpx - Vector2(1.8, 1.8), Vector2(3.6, 3.6)), Color(0.96, 0.88, 0.58))

		# Kingdom Lords (faction-colored diamonds)
		for ld in _lords:
			var lpx: Vector2 = _world_to_px(ld["pos"] as Vector2)
			var lcol: Color = (ld["col"] as Color).lightened(0.32)
			var d_out: PackedVector2Array = PackedVector2Array([
				lpx + Vector2(0.0, -4.0), lpx + Vector2(3.6, 0.0), lpx + Vector2(0.0, 4.0), lpx + Vector2(-3.6, 0.0)
			])
			var d_in: PackedVector2Array = PackedVector2Array([
				lpx + Vector2(0.0, -2.8), lpx + Vector2(2.5, 0.0), lpx + Vector2(0.0, 2.8), lpx + Vector2(-2.5, 0.0)
			])
			draw_colored_polygon(d_out, Color(0.08, 0.06, 0.04))
			draw_colored_polygon(d_in, lcol)

		# Active Overworld AI Battles (vivid clash rings)
		for ob_p in _battles:
			var bpx: Vector2 = _world_to_px(ob_p)
			draw_arc(bpx, 5.4, 0.0, TAU, 16, Color(1.0, 0.42, 0.18, 0.95), 1.8)
			draw_circle(bpx, 2.4, Color(1.0, 0.86, 0.30))

		# Player scouting vision ring & gold star marker
		var pp: Vector2 = _world_to_px(_player_pos)
		var vis_px_r: float = (_vision_radius / maxf(1.0, 2.0 * _half_x)) * size.x
		draw_arc(pp, vis_px_r, 0.0, TAU, 36, Color(0.96, 0.86, 0.44, 0.34), 1.2)
		draw_circle(pp, 4.8, Color(0.08, 0.06, 0.04))
		draw_circle(pp, 3.6, Color(1.0, 0.88, 0.32))

		# Camera viewport reticle
		var cp: Vector2 = _world_to_px(_cam_pos)
		draw_rect(Rect2(cp - Vector2(14.0, 10.0), Vector2(28.0, 20.0)), Color(1.0, 0.96, 0.82, 0.65), false, 1.2)

	func _world_to_px(xz: Vector2) -> Vector2:
		var u: float = (xz.x + _half_x) / (2.0 * _half_x)
		var v: float = (xz.y + _half_z) / (2.0 * _half_z)
		return Vector2(clampf(u, 0.0, 1.0) * size.x, clampf(v, 0.0, 1.0) * size.y)


func _refresh_standing_label(campaign: CampaignWorld) -> void:
	if _lbl_standing == null:
		return
	var dip: CampaignDiplomacy = campaign.diplomacy
	var label: String = dip.get_status_label_zh(campaign.registry)
	var tip: PackedStringArray = PackedStringArray()
	var at_war: bool = false
	if dip.player_status == "free":
		tip.append("声望 %d：声望 %d 可受雇于交战王国，%d 且关系 %d 可宣誓成为封臣" % [
			campaign.player.renown, int(dip.rank_cfg("mercenary").get("min_renown", 40)),
			int(dip.rank_cfg("vassal").get("min_renown", 150)), int(dip.rank_cfg("vassal").get("min_relation", 20))])
	else:
		var enemies: PackedStringArray = PackedStringArray()
		for e in dip.get_enemies(dip.player_liege):
			enemies.append(String(campaign.registry.get_faction(e).get("name_zh", e)))
		at_war = not enemies.is_empty()
		if dip.player_status != "king":
			label += " · 战功 %d" % dip.merit
		label += " · 影响力 %d" % campaign.armies.influence
		var army: Dictionary = campaign.armies.get_player_army(campaign)
		if not army.is_empty():
			tip.append("军团：%d 支领主部队同行 · 每日消耗 %d 影响力" % [(army["member_party_ids"] as Array).size(), campaign.armies.daily_cost(campaign)])
		tip.append("敌国：%s" % ("、".join(enemies) if at_war else "无（和平）"))
	if not dip.captive_lords.is_empty():
		label += " · 俘领主 %d" % dip.captive_lords.size()
	tip.append("按 K 查看王国局势与军团、J 查看任务日志")
	_set_stat(_lbl_standing, label, "\n".join(tip))
	_lbl_standing.add_theme_color_override("font_color", Color(0.98, 0.62, 0.48) if at_war else UITheme.GOLD)
