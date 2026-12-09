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
signal save_load_modal_requested()
signal save_to_slot_requested(slot_id: String, note_zh: String)
signal load_from_slot_requested(slot_id: String)
signal delete_save_slot_requested(slot_id: String)
signal tutorial_save_slot_confirmed()
signal tutorial_save_formal_confirmed()
signal pause_menu_requested()
signal battle_size_changed(limit: int)
signal main_menu_requested()
signal force_main_menu_requested()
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
var pause_menu_modal: CampaignPauseMenuModal
var save_load_modal: CampaignSaveLoadModal
var tutorial_panel: TutorialGuidePanel
var hint_card: CampaignHintCard
var _hint_pulse_layer: CanvasLayer
var _anchors: Dictionary = {}

var _root: Control
var _time_dial: _TimeDialWidget
var _lbl_time: Label
var _lbl_status: Label
var _lbl_gold: Label
var _lbl_food: Label
var _lbl_speed: Label
var _lbl_weight: Label
var _lbl_morale: Label
var _lbl_party: Label
var _lbl_payroll: Label
var _lbl_drawer_troops: Label
var _lbl_drawer_prisoner_hint: Label
var _lbl_drawer_food_hint: Label
var _lbl_drawer_speed: Label
var _lbl_drawer_realm: Label
var _btn_pause: Button
var _btn_speed: Button
var _btn_camp: Button
var _btn_party: Button
var _btn_character: Button
var _btn_stop_rest: Button
var _btn_tutorial: Button
var _btn_bgm_mute: Button
var _btn_drawer_toggle: Button
var _party_notif_dot: UITheme.NotifDot
var _char_notif_dot: UITheme.NotifDot
var _drawer_alert_dot: UITheme.NotifDot
var _logistics_drawer: PanelContainer
var _drawer_open: bool = false
var _top_left_stack: VBoxContainer
var _minimap_panel: PanelContainer
var _btn_minimap_toggle: Button
var _minimap_collapsed: bool = false
var _bounty_panel: PanelContainer
var _lbl_bounty: Label
var _btn_bounty_abandon: Button
var _bounty_abandon_armed: bool = false
var _event_vbox: VBoxContainer
var _log_scroll: ScrollContainer
var _log_style_collapsed: StyleBox
var _log_style_expanded: StyleBox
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
var _hint_wrap: CenterContainer
var _hint_panel: PanelContainer
var _hint_timer: float = 0.0 # Hidden by default; H or Help button toggles
var _recent_hints_title: Label
var _recent_hints_vbox: VBoxContainer
var _log_panel: PanelContainer
var _log_expanded: bool = false
var _last_log_sig: String = ""
var _last_campaign: CampaignWorld = null
var _last_cam_focus: Vector2 = Vector2.ZERO
var _last_vision: float = 46.0
var _last_can_up: bool = false
var _last_has_h_pts: bool = false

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
	_connect_bgm_signal()
	_sync_bgm_mute_button()


func _enter_tree() -> void:
	_connect_bgm_signal()
	_sync_bgm_mute_button()


func _exit_tree() -> void:
	var bgm: Node = _get_bgm()
	if bgm != null and bgm.is_connected("bgm_mute_changed", _on_bgm_mute_changed):
		bgm.disconnect("bgm_mute_changed", _on_bgm_mute_changed)


func _get_bgm() -> Node:
	var tree: SceneTree = get_tree()
	return tree.root.get_node_or_null("BgmManager") if (tree != null and tree.root != null) else null


func _connect_bgm_signal() -> void:
	var bgm: Node = _get_bgm()
	if bgm != null and not bgm.is_connected("bgm_mute_changed", _on_bgm_mute_changed):
		bgm.connect("bgm_mute_changed", _on_bgm_mute_changed)


func _on_bgm_mute_pressed() -> void:
	var bgm: Node = _get_bgm()
	if bgm != null:
		bgm.call("toggle_bgm_mute")


func _on_bgm_mute_changed(_muted: bool) -> void:
	_sync_bgm_mute_button()


func _sync_bgm_mute_button() -> void:
	if _btn_bgm_mute == null:
		return
	var bgm: Node = _get_bgm()
	var muted: bool = bool(bgm.call("is_bgm_muted")) if bgm != null else false
	UITheme.set_icon_button_state(_btn_bgm_mute, "静音" if muted else "音乐", "", UITheme.TEXT_DIM if muted else UITheme.GOLD)


func _process(delta: float) -> void:
	if _hint_timer > 0.0 and _hint_panel != null:
		_hint_timer -= delta
		if _hint_timer <= 0.0:
			_hint_panel.visible = false
	if _callout_timer > 0.0:
		_callout_timer -= delta
		if _callout_timer <= 0.0 and _callout_panel != null:
			_callout_panel.visible = false
	if _callout_wrap != null:
		_callout_wrap.visible = not is_any_modal_open()
		if _callout_panel != null and _callout_panel.visible:
			_callout_wrap.offset_top = 14.0
	if _hint_wrap != null and _hint_panel != null and _hint_panel.visible:
		_hint_wrap.offset_top = 62.0 if (_callout_panel != null and _callout_panel.visible) else 14.0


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
			"当前为新手教程战役，且已存在正式战役存档。\n\n"
			+ "· 保存至独立教程存档槽：不影响现有正式存档。\n"
			+ "· 覆盖正式档并转为正式战役：原正式档会留存 .bak 备份。"
		)
		_btn_save_formal.text = "覆盖正式档并转为正式战役"
	else:
		_save_confirm_body.text = (
			"当前为新手教程战役。\n\n"
			+ "· 保存至独立教程存档槽：可在主菜单教程页继续。\n"
			+ "· 保存为正式战役存档：后续自动存档将写入正式档。"
		)
		_btn_save_formal.text = "保存为正式战役存档"
	_save_confirm_backdrop.visible = true
	_save_confirm_backdrop.move_to_front()
	if _callout_wrap != null:
		_callout_wrap.move_to_front()
	modal_state_changed.emit()


func close_tutorial_save_confirm() -> void:
	if _save_confirm_backdrop != null and _save_confirm_backdrop.visible:
		_save_confirm_backdrop.visible = false
		modal_state_changed.emit()


func is_save_confirm_open() -> bool:
	return _save_confirm_backdrop != null and _save_confirm_backdrop.visible


func are_management_screens_blocked() -> bool:
	return (
		(settlement_modal != null and settlement_modal.visible)
		or (lord_dialogue_modal != null and lord_dialogue_modal.visible)
		or (battle_group_modal != null and battle_group_modal.visible)
		or (ending_modal != null and ending_modal.visible)
		or (pause_menu_modal != null and pause_menu_modal.visible)
		or (save_load_modal != null and save_load_modal.visible)
		or is_debrief_open()
		or is_save_confirm_open()
	)


func open_encyclopedia(entry_key: String = "") -> void:
	if _last_campaign != null:
		_last_campaign.hints.record_activity("opened_encyclopedia", true)
		encyclopedia_modal.open_modal(_last_campaign, entry_key, not are_management_screens_blocked())


func register_anchor(anchor_id: String, ctrl: Control) -> void:
	if anchor_id.is_empty():
		return
	if ctrl == null or not is_instance_valid(ctrl):
		_anchors.erase(anchor_id)
		return
	_anchors[anchor_id] = ctrl
	# Same id as a node meta so tooling (showcase director) can find anchors by a recursive tree search;
	# a control's own, more specific anchor_id (e.g. party.upgrade:<from>:<to>) is kept.
	if not ctrl.has_meta("anchor_id"):
		ctrl.set_meta("anchor_id", anchor_id)


func get_anchor(anchor_id: String) -> Control:
	if not _anchors.has(anchor_id):
		return null
	var ctrl: Variant = _anchors[anchor_id]
	if ctrl is Control and is_instance_valid(ctrl):
		return ctrl as Control
	_anchors.erase(anchor_id)
	return null


func configure_hint_labels(micro_hints: Dictionary) -> void:
	if hint_card != null:
		hint_card.configure_labels(micro_hints)
	if settlement_modal != null:
		settlement_modal.configure_hint_labels(micro_hints)


func pulse_hint_anchor(anchor_id: String) -> void:
	if hint_card == null or anchor_id.is_empty():
		return
	var target: Control = get_anchor(anchor_id)
	if target != null and target.is_visible_in_tree():
		hint_card.pulse_anchor(target, _hint_pulse_layer)


func _close_other_management_screens(keep: String) -> void:
	if encyclopedia_modal != null and encyclopedia_modal.visible and keep != CampaignTopNav.TAB_ENCYCLOPEDIA:
		encyclopedia_modal.close_modal()
	if party_modal != null and party_modal.visible and keep != CampaignTopNav.TAB_PARTY:
		party_modal.visible = false
	if character_modal != null and character_modal.visible and keep != CampaignTopNav.TAB_CHARACTER:
		character_modal.visible = false
	if kingdom_modal != null and kingdom_modal.visible and keep != CampaignTopNav.TAB_KINGDOM and keep != CampaignTopNav.TAB_JOURNAL:
		kingdom_modal.visible = false
	if pause_menu_modal != null and pause_menu_modal.visible:
		pause_menu_modal.close_modal()
	if save_load_modal != null and save_load_modal.visible:
		save_load_modal.close_modal()


func switch_management_screen(target_tab: String) -> void:
	_switch_management_screen(target_tab)


func _switch_management_screen(target_tab: String) -> void:
	if target_tab != CampaignTopNav.TAB_ENCYCLOPEDIA and are_management_screens_blocked():
		return
	match target_tab:
		CampaignTopNav.TAB_CHARACTER:
			if character_modal != null and character_modal.visible:
				if encyclopedia_modal != null and encyclopedia_modal.visible:
					_close_other_management_screens(CampaignTopNav.TAB_CHARACTER)
					_sync_top_nav_badges()
					modal_state_changed.emit()
				return
			_close_other_management_screens(CampaignTopNav.TAB_CHARACTER)
			character_modal_requested.emit("")
		CampaignTopNav.TAB_PARTY:
			if party_modal != null and party_modal.visible:
				if encyclopedia_modal != null and encyclopedia_modal.visible:
					_close_other_management_screens(CampaignTopNav.TAB_PARTY)
					_sync_top_nav_badges()
					modal_state_changed.emit()
				return
			_close_other_management_screens(CampaignTopNav.TAB_PARTY)
			party_modal_requested.emit()
		CampaignTopNav.TAB_KINGDOM:
			if kingdom_modal != null and kingdom_modal.visible and kingdom_modal.current_tab() != CampaignKingdomModal.TAB_JOURNAL:
				if encyclopedia_modal != null and encyclopedia_modal.visible:
					_close_other_management_screens(CampaignTopNav.TAB_KINGDOM)
					_sync_top_nav_badges()
					modal_state_changed.emit()
				return
			_close_other_management_screens(CampaignTopNav.TAB_KINGDOM)
			kingdom_modal_requested.emit(CampaignKingdomModal.TAB_REALM)
		CampaignTopNav.TAB_JOURNAL:
			if kingdom_modal != null and kingdom_modal.visible and kingdom_modal.current_tab() == CampaignKingdomModal.TAB_JOURNAL:
				if encyclopedia_modal != null and encyclopedia_modal.visible:
					_close_other_management_screens(CampaignTopNav.TAB_JOURNAL)
					_sync_top_nav_badges()
					modal_state_changed.emit()
				return
			_close_other_management_screens(CampaignTopNav.TAB_JOURNAL)
			kingdom_modal_requested.emit(CampaignKingdomModal.TAB_JOURNAL)
		CampaignTopNav.TAB_ENCYCLOPEDIA:
			if encyclopedia_modal != null and encyclopedia_modal.visible:
				return
			_close_other_management_screens(CampaignTopNav.TAB_ENCYCLOPEDIA)
			open_encyclopedia("")
	_sync_top_nav_badges()
	modal_state_changed.emit()


func refresh_nav_badges_only(campaign: CampaignWorld) -> void:
	if campaign == null or campaign.player == null:
		return
	var p: CampaignParty = campaign.player
	var mods: Dictionary = campaign.get_player_modifiers()
	_last_can_up = p.has_any_upgradable_troops(campaign.registry, campaign.rules, mods)
	_last_has_h_pts = p.has_any_hero_progression_pending(campaign.skill_data)
	_sync_top_nav_badges()


func _sync_top_nav_badges() -> void:
	if party_modal != null:
		party_modal.set_nav_badges(_last_can_up, _last_has_h_pts)
	if character_modal != null:
		character_modal.set_nav_badges(_last_can_up, _last_has_h_pts)
	if kingdom_modal != null:
		kingdom_modal.set_nav_badges(_last_can_up, _last_has_h_pts)
	if encyclopedia_modal != null:
		encyclopedia_modal.set_nav_badges(_last_can_up, _last_has_h_pts)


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
		or (pause_menu_modal != null and pause_menu_modal.visible)
		or (save_load_modal != null and save_load_modal.visible)
		or (_debrief_backdrop != null and _debrief_backdrop.visible)
		or (_save_confirm_backdrop != null and _save_confirm_backdrop.visible)
	)


func is_full_screen_modal_open() -> bool:
	var settle_layer2: bool = (
		settlement_modal != null
		and settlement_modal.visible
		and settlement_modal._layer2_center != null
		and settlement_modal._layer2_center.visible
	)
	return (
		(encyclopedia_modal != null and encyclopedia_modal.visible)
		or (party_modal != null and party_modal.visible)
		or (character_modal != null and character_modal.visible)
		or (kingdom_modal != null and kingdom_modal.visible)
		or (pause_menu_modal != null and pause_menu_modal.visible)
		or (save_load_modal != null and save_load_modal.visible)
		or (ending_modal != null and ending_modal.visible)
		or settle_layer2
	)


func is_controls_hint_open() -> bool:
	return _hint_panel != null and _hint_panel.visible


func close_controls_hint() -> void:
	if _hint_panel != null and _hint_panel.visible:
		_hint_panel.visible = false
		_hint_timer = 0.0


func toggle_controls_hint() -> void:
	if _hint_panel != null:
		_hint_panel.visible = not _hint_panel.visible
		_hint_timer = 0.0
		if _hint_panel.visible:
			_refresh_recent_hints_section()


func _refresh_recent_hints_section() -> void:
	if _recent_hints_vbox == null:
		return
	if _recent_hints_title != null and _last_campaign != null:
		var t_lbl: String = _last_campaign.hints.get_micro_hint("recent_hints_title", {})
		_recent_hints_title.text = t_lbl if not t_lbl.is_empty() else "最近提示"
	for ch: Node in _recent_hints_vbox.get_children():
		_recent_hints_vbox.remove_child(ch)
		ch.queue_free()
	var recents: Array[Dictionary] = _last_campaign.hints.get_recent_shown() if _last_campaign != null else []
	if recents.is_empty():
		_recent_hints_vbox.add_child(UITheme.make_label("暂无", 11, UITheme.TEXT_DIM))
		return
	var count: int = mini(5, recents.size())
	for i: int in range(count):
		var entry: Dictionary = recents[i]
		var title_s: String = String(entry.get("title_zh", entry.get("id", "")))
		var concept_s: String = String(entry.get("concept", ""))
		var day_n: int = int(entry.get("day", 1))
		var btn: Button = UITheme.make_button("[第%d天] %s" % [day_n, title_s], Vector2(0.0, 24.0), 11)
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.focus_mode = Control.FOCUS_NONE
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if concept_s.is_empty():
			btn.disabled = true
			btn.tooltip_text = "本条提示无关联百科条目"
		else:
			btn.add_theme_color_override("font_color", UITheme.GOLD.lightened(0.12))
			btn.tooltip_text = "点击打开百科条目"
			var cap_concept: String = concept_s
			btn.pressed.connect(func() -> void:
				close_controls_hint()
				open_encyclopedia(cap_concept)
			)
		_recent_hints_vbox.add_child(btn)


func _set_stat(lbl: Label, text: String, tip: String) -> void:
	lbl.text = text
	lbl.tooltip_text = tip
	var p_ctrl: Node = lbl.get_parent()
	if p_ctrl is Control and p_ctrl.has_meta("chip_label"):
		(p_ctrl as Control).tooltip_text = tip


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
	if settlement.kind != "village" and campaign.garrison.can_estimate_exact(campaign, settlement):
		var g_days: float = campaign.garrison.get_granary_days(campaign, settlement)
		var g_str: String = "粮仓告罄" if g_days <= 0.1 else ("粮仓约 %.0f 天" % g_days)
		var dung_n: int = settlement.get_prisoner_total() + settlement.dungeon_lords.size()
		if dung_n > 0:
			g_str += " · 地牢 %d 俘" % dung_n
		info += "\n" + g_str
	var siege: Dictionary = campaign.sieges.get_for_settlement(settlement.id)
	if not siege.is_empty() and _siege_markers.has(String(siege["id"])):
		var attacker: String = String(siege["attacker_faction"])
		info += "\n%s · %s" % [String(campaign.registry.get_faction(attacker).get("name_zh", attacker)), _siege_stage_zh(siege, campaign.sieges.progress_ratio(siege))]
	if not campaign.is_faction_hostile_to_player(settlement.faction_id):
		var notices: PackedStringArray = PackedStringArray()
		if settlement.kind == "town" and campaign.active_bounty.is_empty() and not settlement.offered_bounty.is_empty():
			notices.append("旅店有悬赏")
		if campaign.quests != null and campaign.quests.offers.has(settlement.id):
			notices.append("有委托可接")
		if not notices.is_empty():
			info += "\n" + " · ".join(notices)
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


static func _time_period_zh(hour_f: float) -> String:
	if hour_f >= 5.0 and hour_f < 9.0:
		return "清晨"
	if hour_f >= 9.0 and hour_f < 12.0:
		return "上午"
	if hour_f >= 12.0 and hour_f < 16.0:
		return "正午"
	if hour_f >= 16.0 and hour_f < 20.0:
		return "黄昏"
	return "深夜"


func refresh_hud(campaign: CampaignWorld, cam_focus: Vector2) -> void:
	if campaign == null or campaign.player == null:
		return
	var p: CampaignParty = campaign.player
	var day: int = campaign.get_current_day()
	var hour_f: float = campaign.get_current_hour_of_day()
	var hour: int = int(floor(hour_f))
	var minute: int = int(floor((hour_f - float(hour)) * 60.0))

	if _time_dial != null:
		_time_dial.set_time_of_day(hour_f)
	_lbl_time.text = "第 %d 天 · %s %02d:%02d" % [day, _time_period_zh(hour_f), hour, minute]
	_lbl_status.text = campaign.get_time_status_zh()
	_lbl_status.add_theme_color_override("font_color", Color(0.62, 0.94, 0.62) if campaign.is_time_flowing() else UITheme.TEXT_DIM)

	var mods: Dictionary = campaign.get_player_modifiers()
	var vision: float = campaign.get_player_vision_radius(mods)
	var cat: ItemCatalog = campaign.item_catalog
	_last_campaign = campaign
	_last_cam_focus = cam_focus
	_last_vision = vision

	var gold_text: String = ("%d (欠%d)" % [p.gold, p.wage_arrears]) if p.wage_arrears > 0 else ("%d" % p.gold)
	var gold_tip: String = "第纳尔（金币）：%d\n用于招募兵员、购买军粮与支付周薪" % p.gold
	if p.wage_arrears > 0:
		gold_tip += "\n⚠ 当前欠饷：%d 第纳尔（每日自动优先扣款，未清偿前持续掉士气并出现逃兵）" % p.wage_arrears
	_set_stat(_lbl_gold, gold_text, gold_tip)
	_lbl_gold.add_theme_color_override("font_color", UITheme.ACCENT_BAD if p.wage_arrears > 0 else UITheme.GOLD)

	var siege: Dictionary = campaign.sieges.get_player_siege(campaign)
	var food_days: float = p.get_food_days_remaining(campaign.rules, cat, mods, campaign.waiting_in_camp or not siege.is_empty())
	_set_stat(_lbl_food, "%.0f天" % floor(food_days), "军粮余量：约 %.1f 天\n断粮将每日扣士气并出现逃兵" % food_days)
	_lbl_food.add_theme_color_override("font_color", Color(0.98, 0.45, 0.35) if food_days < 2.5 else UITheme.TEXT_MAIN)

	var used_w: float = p.get_inventory_weight(cat)
	var max_w: float = p.get_carry_capacity(cat, mods)
	var over_w: bool = used_w > max_w + 0.01
	var near_w: bool = used_w > max_w * 0.80
	_set_stat(
		_lbl_weight,
		("超重 %.0f / %.0f" if over_w else "负重 %.0f / %.0f") % [used_w, max_w],
		"行囊负重 / 承载上限；超重会拖慢行军（多买骡马可提高上限）"
	)
	_lbl_weight.add_theme_color_override("font_color", Color(0.98, 0.45, 0.35) if over_w else (Color(0.98, 0.74, 0.36) if near_w else UITheme.TEXT_MAIN))

	_set_stat(_lbl_morale, "%.0f" % p.morale, "战团士气：%.0f\n低于 30 会出现逃兵。多种军粮、按时发饷与胜仗可提升士气" % p.morale)
	_lbl_morale.add_theme_color_override("font_color", Color(0.98, 0.45, 0.35) if p.morale < 30.0 else (Color(0.98, 0.74, 0.36) if p.morale < 50.0 else UITheme.TEXT_MAIN))

	var total_t: int = p.get_total_troops()
	var party_lim: int = p.get_party_limit(campaign.rules, mods)
	var wounded_n: int = p.get_wounded_troops()
	var pris_n: int = p.get_total_prisoners()
	var pris_lim: int = p.get_prisoner_limit(campaign.rules, mods)
	var hero_n: int = p.get_living_heroes().size()
	var party_tip: String = "战团兵力：%d / %d（英雄 %d 名不占名额）" % [total_t, party_lim, hero_n]
	if wounded_n > 0:
		party_tip += "\n伤兵：%d 人（不可出战，城镇休养或随时间恢复）" % wounded_n
	if pris_n > 0:
		party_tip += "\n俘虏：%d / %d 人" % [pris_n, pris_lim]
	_set_stat(_lbl_party, "%d/%d" % [total_t, party_lim], party_tip)
	_lbl_party.add_theme_color_override("font_color", Color(0.98, 0.78, 0.42) if wounded_n > 0 else UITheme.TEXT_MAIN)

	var garrison_wage: int = campaign.garrison.player_weekly_wage(campaign)
	var wage: int = p.get_weekly_wage(campaign.registry, campaign.rules, mods) + garrison_wage
	var pay_days: int = campaign.get_days_until_payroll()
	var payroll_tip: String = "每 7 天发放全军周薪，不足则累计欠饷并扣士气、出逃兵"
	if garrison_wage > 0:
		payroll_tip += "\n其中驻军周薪 %d 第纳尔" % garrison_wage
	if p.wage_arrears > 0:
		payroll_tip += "\n当前欠饷 %d 第纳尔，金币回升时将优先扣还" % p.wage_arrears
	var payroll_text: String = ("发饷 %d 天后 · %d 金（欠%d）" % [pay_days, wage, p.wage_arrears]) if p.wage_arrears > 0 else ("发饷 %d 天后 · %d 金" % [pay_days, wage])
	_set_stat(_lbl_payroll, payroll_text, payroll_tip)
	_lbl_payroll.add_theme_color_override("font_color", UITheme.ACCENT_BAD if (p.wage_arrears > 0 or wage + p.wage_arrears > p.gold) else UITheme.TEXT_MAIN)

	if _lbl_drawer_troops != null:
		_set_stat(
			_lbl_drawer_troops,
			"伤兵 %d · 俘虏 %d/%d · 英雄 %d" % [wounded_n, pris_n, pris_lim, hero_n],
			"战团伤员、押解俘虏上限与随行英雄数量"
		)
		_lbl_drawer_troops.add_theme_color_override("font_color", Color(0.98, 0.78, 0.42) if wounded_n > 0 else UITheme.TEXT_DIM)

	if _lbl_drawer_prisoner_hint != null:
		var pris_val: int = p.get_total_prisoner_ransom(campaign.registry, campaign.rules, mods) if pris_n > 0 else 0
		var pris_hint_txt: String = campaign.hints.get_micro_hint("prisoners_ransom", {"value": str(pris_val)}) if pris_val > 0 else ""
		_lbl_drawer_prisoner_hint.text = pris_hint_txt
		_lbl_drawer_prisoner_hint.visible = not pris_hint_txt.is_empty()

	if _lbl_drawer_food_hint != null:
		var food_hint_txt: String = campaign.hints.get_micro_hint("food_market", {})
		_lbl_drawer_food_hint.text = food_hint_txt
		_lbl_drawer_food_hint.visible = not food_hint_txt.is_empty()

	var spd_info: Dictionary = build_speed_tooltip_info(campaign, p, mods)
	var map_spd: float = float(spd_info.get("total", 5.0))
	var spd_tip: String = String(spd_info.get("tooltip", ""))
	if _lbl_speed != null:
		_set_stat(_lbl_speed, "%.1f" % map_spd, spd_tip)
		_lbl_speed.add_theme_color_override("font_color", Color(0.98, 0.72, 0.36) if map_spd < 3.6 else UITheme.TEXT_MAIN)

	if _lbl_drawer_speed != null:
		_set_stat(
			_lbl_drawer_speed,
			"行军速度 %.1f · 声望 %d" % [map_spd, p.renown],
			spd_tip
		)

	if _drawer_alert_dot != null:
		var has_danger: bool = over_w or (p.wage_arrears > 0) or (wage + p.wage_arrears > p.gold) or (food_days < 2.5)
		var has_warn: bool = near_w or (p.morale < 35.0)
		_drawer_alert_dot.visible = has_danger or has_warn
		_drawer_alert_dot.dot_color = Color(0.96, 0.34, 0.28, 1.0) if has_danger else Color(0.96, 0.76, 0.30, 1.0)

	_refresh_standing_label(campaign)

	UITheme.set_icon_button_state(
		_btn_pause,
		"",
		"play" if campaign.time_paused else "pause",
		UITheme.GOLD if campaign.time_paused else UITheme.TEXT_MAIN,
		Color(0.62, 0.94, 0.62) if campaign.time_paused else UITheme.GOLD
	)
	_btn_pause.tooltip_text = "继续时间流动" if campaign.time_paused else "暂停时间"

	var fast_on: bool = campaign.time_speed > 1.5
	UITheme.set_icon_button_state(
		_btn_speed,
		"2.5x" if fast_on else "1x",
		"fast",
		UITheme.GOLD.lightened(0.15) if fast_on else UITheme.TEXT_MAIN,
		UITheme.GOLD.lightened(0.18) if fast_on else UITheme.TEXT_DIM
	)
	UITheme.set_icon_button_state(
		_btn_camp,
		"停营" if campaign.waiting_in_camp else "扎营",
		"camp",
		Color(0.62, 0.94, 0.62) if campaign.waiting_in_camp else UITheme.TEXT_MAIN,
		Color(0.62, 0.94, 0.62) if campaign.waiting_in_camp else UITheme.GOLD
	)
	_btn_stop_rest.visible = not campaign.resting_settlement_id.is_empty()
	_refresh_siege_panel(campaign, siege)
	_refresh_siege_markers(campaign, vision)

	var can_up: bool = p.has_any_upgradable_troops(campaign.registry, campaign.rules, mods)
	var has_h_pts: bool = p.has_any_hero_progression_pending(campaign.skill_data)
	_last_can_up = can_up
	_last_has_h_pts = has_h_pts
	_sync_top_nav_badges()
	if _party_notif_dot != null:
		_party_notif_dot.visible = can_up
	if _char_notif_dot != null:
		_char_notif_dot.visible = has_h_pts
	UITheme.set_icon_button_state(_btn_party, "部队 P", "party", Color(0.76, 0.96, 0.72) if can_up else UITheme.TEXT_MAIN, Color(0.56, 0.92, 0.56) if can_up else UITheme.GOLD)
	UITheme.set_icon_button_state(_btn_character, "角色 C", "character", UITheme.GOLD.lightened(0.16) if has_h_pts else UITheme.TEXT_MAIN, UITheme.GOLD.lightened(0.18) if has_h_pts else UITheme.GOLD)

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
			"\n已完成，回城领 %d 金" % payout_g if done else " · 赏%d金" % payout_g,
		]
		_lbl_bounty.add_theme_color_override("font_color", Color(0.98, 0.88, 0.42) if done else UITheme.TEXT_MAIN)
		if _btn_bounty_abandon != null:
			_btn_bounty_abandon.visible = not done
			_btn_bounty_abandon.text = "确认?" if _bounty_abandon_armed else "放弃"

	_refresh_event_log(campaign)

	# Minimap refresh (skipped while collapsed or covered by a full-screen modal)
	if _minimap != null and not _minimap_collapsed and not is_full_screen_modal_open():
		_minimap.update_snapshot(campaign, cam_focus, vision)

	sync_tutorial_overlay()


func _refresh_event_log(campaign: CampaignWorld) -> void:
	## Sleek borderless ticker: latest 3 events; click to expand into a scrollable 10-event log drawer.
	var n_ev: int = campaign.event_log.size()
	var last_txt: String = String(campaign.event_log[n_ev - 1].get("text", "")) if n_ev > 0 else ""
	var sig: String = "%d|%s|%s" % [n_ev, last_txt, "1" if _log_expanded else "0"]
	if sig == _last_log_sig:
		return
	_last_log_sig = sig
	for ch in _event_vbox.get_children():
		_event_vbox.remove_child(ch)
		ch.queue_free()
	var start_i: int = maxi(0, n_ev - (10 if _log_expanded else 3))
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
		lbl.add_theme_constant_override("outline_size", 3)
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_event_vbox.add_child(lbl)
	if _log_expanded:
		var collapse_hint: Label = UITheme.make_label("▲ 点击收起战报日志", 10, UITheme.TEXT_DIM)
		collapse_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_event_vbox.add_child(collapse_hint)
	elif n_ev > 3:
		var more_hint: Label = UITheme.make_label("点击展开最近战报 (%d 条)…" % mini(10, n_ev), 10, Color(0.82, 0.76, 0.64, 0.94))
		more_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_event_vbox.add_child(more_hint)


func _has_tutorial_blocking_modal(keep_battle_group: bool = false, keep_settlement: bool = false, keep_party: bool = false, keep_debrief: bool = false) -> bool:
	return (
		(encyclopedia_modal != null and encyclopedia_modal.visible)
		or (settlement_modal != null and settlement_modal.visible and not keep_settlement)
		or (party_modal != null and party_modal.visible and not keep_party)
		or (character_modal != null and character_modal.visible)
		or (kingdom_modal != null and kingdom_modal.visible)
		or (battle_group_modal != null and battle_group_modal.visible and not keep_battle_group)
		or (_debrief_backdrop != null and _debrief_backdrop.visible and not keep_debrief)
	)


func close_tutorial_blocking_modals(keep_battle_group: bool = false, keep_settlement: bool = false, keep_party: bool = false, keep_debrief: bool = false) -> void:
	if encyclopedia_modal != null and encyclopedia_modal.visible:
		encyclopedia_modal.close_modal()
	if settlement_modal != null and settlement_modal.visible and not keep_settlement:
		settlement_modal.close_modal()
	if party_modal != null and party_modal.visible and not keep_party:
		party_modal.close_modal()
	if character_modal != null and character_modal.visible:
		character_modal.close_modal()
	if kingdom_modal != null and kingdom_modal.visible:
		kingdom_modal.close_modal()
	if battle_group_modal != null and battle_group_modal.visible and not keep_battle_group:
		battle_group_modal.close_modal()
	if _debrief_backdrop != null and _debrief_backdrop.visible and not keep_debrief:
		close_debrief()


func sync_tutorial_overlay() -> void:
	var top_off: float = 90.0 if _minimap_collapsed else 254.0
	if _minimap_panel != null and _minimap_panel.size.y > 10.0:
		top_off = clampf(_minimap_panel.position.y + _minimap_panel.size.y + 8.0, 86.0, 264.0)
	if hint_card != null:
		hint_card.set_top_offset(top_off)
	if tutorial_panel != null:
		var modal_open: bool = is_any_modal_open()
		var close_hint: String = ""
		var show_return_btn: bool = false
		var next_closes_modal: bool = false
		if modal_open and GameSession.tutorial.active and GameSession.tutorial.track == "campaign":
			var step_id: String = GameSession.tutorial.get_current_step_id()
			var step_done: bool = GameSession.tutorial.is_current_step_completed()
			if step_id == "camp_settlement" and settlement_modal != null and settlement_modal.visible:
				if step_done:
					close_hint = "✓ 已进城！浏览完毕可按 Esc / 点「离开」返回地图，或点右侧「关闭并下一步 ▶」"
					show_return_btn = true
					next_closes_modal = true
			elif step_id == "camp_party" and party_modal != null and party_modal.visible:
				if step_done:
					close_hint = "✓ 已打开部队界面！浏览完毕可按 Esc / 点「返回地图」，或点右侧「关闭并下一步 ▶」"
					show_return_btn = true
					next_closes_modal = true
			elif step_id == "camp_prebattle_group" and battle_group_modal != null and battle_group_modal.visible and not _has_tutorial_blocking_modal(true):
				close_hint = ""
				show_return_btn = false
				next_closes_modal = false
			elif step_id == "camp_debrief" and _debrief_backdrop != null and _debrief_backdrop.visible:
				close_hint = "✓ 首战完成！看完战报后关闭即可，或直接点右侧「完成教程」"
				show_return_btn = true
				next_closes_modal = false
			elif _has_tutorial_blocking_modal(step_id == "camp_prebattle_group"):
				var obj_txt: String = String(GameSession.tutorial.get_current_step().get("objective", ""))
				close_hint = "请先按 Esc 或点右侧「返回地图」关闭当前界面，再继续：%s" % obj_txt
				show_return_btn = true
				next_closes_modal = true
		tutorial_panel.set_top_offset(top_off)
		tutorial_panel.set_modal_overlay_active(modal_open)
		tutorial_panel.set_compact_mode(modal_open)
		tutorial_panel.set_modal_guidance(close_hint, show_return_btn, next_closes_modal)
		tutorial_panel.refresh()
	if _btn_tutorial != null:
		var tut_on: bool = GameSession.tutorial.active and GameSession.tutorial.track == "campaign"
		UITheme.set_icon_button_state(
			_btn_tutorial,
			"教程",
			"tutorial",
			Color(0.62, 0.96, 0.64) if tut_on else UITheme.TEXT_MAIN,
			Color(0.62, 0.96, 0.64) if tut_on else UITheme.GOLD
		)


func show_post_battle_debrief(debrief: Dictionary) -> void:
	if debrief.is_empty():
		return
	var won: bool = bool(debrief.get("victory", false))
	var ret: bool = bool(debrief.get("retreated", false))
	var is_draw: bool = bool(debrief.get("draw", false))
	var enemy_name: String = String(debrief.get("enemy_name_zh", "盗匪"))
	var siege_id: String = String(debrief.get("siege_id", ""))
	var retreat_to_camp: bool = not siege_id.is_empty() and not won and not _last_campaign.sieges.get_player_siege(_last_campaign).is_empty()

	if not siege_id.is_empty():
		_debrief_title.text = ("攻陷 %s" if won else ("攻城僵局 · %s" if is_draw else ("撤回营地 · %s" if ret and retreat_to_camp else "总攻失利 · %s"))) % enemy_name.trim_suffix("守军")
		_debrief_title.add_theme_color_override("font_color", UITheme.GOLD if won else (Color(0.88, 0.84, 0.72) if is_draw else UITheme.ACCENT_BAD))
	elif won:
		_debrief_title.text = "击败 %s" % enemy_name
		_debrief_title.add_theme_color_override("font_color", UITheme.GOLD)
	elif is_draw:
		_debrief_title.text = "惨烈平局 — %s" % enemy_name
		_debrief_title.add_theme_color_override("font_color", Color(0.88, 0.84, 0.72))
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
		var rescue_s: String = ("  ·  解救被俘士兵 +%d 人" % rescued_n) if rescued_n > 0 else ""
		summary_lines += "\n直接缴获金币 +%d 第纳尔  ·  俘获 %d 人  ·  声望 +%d%s" % [
			int(debrief.get("gold_loot", 0)),
			int(debrief.get("prisoners_captured", 0)),
			int(debrief.get("renown_gain", 0)),
			rescue_s,
		]
		var cap_items: Array = debrief.get("captured_items", []) as Array
		if not cap_items.is_empty():
			# Spoils can span many item kinds after big fights: list the first few, then summarise.
			var max_kinds: int = 8
			var item_parts: PackedStringArray = PackedStringArray()
			for ci_i in range(mini(max_kinds, cap_items.size())):
				var ci: Dictionary = cap_items[ci_i] as Dictionary
				item_parts.append("%s ×%d" % [String(ci.get("name_zh", ci.get("item_id", ""))), int(ci.get("count", 0))])
			var more_s: String = ("  等共 %d 种" % cap_items.size()) if cap_items.size() > max_kinds else ""
			var cap_val: int = int(debrief.get("captured_items_value", 0))
			var val_s: String = ("（约值 %d 第纳尔，可到城镇市场出售）" % cap_val) if cap_val > 0 else ""
			summary_lines += "\n缴获物资%s：%s%s" % [val_s, " · ".join(item_parts), more_s]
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
	if is_draw:
		var draw_msg: String = String(debrief.get("draw_msg_zh", "惨烈平局：双方均无力再战，各自脱离接触"))
		if not draw_msg.is_empty():
			summary_lines += "\n" + draw_msg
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
			summary_lines += "\n战团溃败：你率部突围，在「%s」附近收拢了 4 名残部。" % rtown
		else:
			summary_lines += "\n战团溃败：你率部突围，在附近城镇收拢了 4 名残部。"
	_debrief_summary.text = summary_lines

	for ch: Node in _debrief_rows.get_children():
		_debrief_rows.remove_child(ch)
		ch.queue_free()

	# Hero outcome lines first
	var hero_reps: Array = debrief.get("hero_reports", []) as Array
	for h_var in hero_reps:
		var hr: Dictionary = h_var as Dictionary
		var out_str: String = String(hr.get("outcome", "survived"))
		var status_s: String = "健康突围" if out_str == "survived" else (
			"阵亡" if out_str == "killed" else ("重伤撤离（休%d天）" % maxi(1, int(ceil(float(hr.get("wounded_days", 5.0))))))
		)
		var lv_g: int = int(hr.get("levels_gained", 0))
		var lv_tag: String = ("  升至 Lv.%d" % int(hr.get("level", 1))) if lv_g > 0 else ""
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

	_build_top_left_stack()
	_build_top_right_system_and_minimap()
	_build_controls_hint_card()
	_build_bottom_left_wing_and_log()
	_build_bottom_center_time_dial()
	_build_bottom_right_wing_and_drawer()
	_build_settlement_hover()
	_build_debrief_modal()

	# Embedded campaign modals
	party_modal = CampaignPartyModal.new()
	party_modal.name = "CampaignPartyModal"
	party_modal.party_changed.connect(func() -> void: modal_state_changed.emit())
	party_modal.closed.connect(func() -> void: modal_state_changed.emit())
	party_modal.open_character_requested.connect(func(hid: String) -> void: character_modal_requested.emit(hid))
	party_modal.encyclopedia_requested.connect(open_encyclopedia)
	party_modal.screen_switch_requested.connect(_switch_management_screen)
	party_modal.anchor_registered.connect(register_anchor)
	_root.add_child(party_modal)

	character_modal = CampaignCharacterModal.new()
	character_modal.name = "CampaignCharacterModal"
	character_modal.character_changed.connect(func() -> void: modal_state_changed.emit())
	character_modal.closed.connect(func() -> void: modal_state_changed.emit())
	character_modal.screen_switch_requested.connect(_switch_management_screen)
	_root.add_child(character_modal)

	kingdom_modal = CampaignKingdomModal.new()
	kingdom_modal.name = "CampaignKingdomModal"
	kingdom_modal.state_changed.connect(func() -> void: modal_state_changed.emit())
	kingdom_modal.closed.connect(func() -> void: modal_state_changed.emit())
	kingdom_modal.encyclopedia_requested.connect(open_encyclopedia)
	kingdom_modal.screen_switch_requested.connect(_switch_management_screen)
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
	settlement_modal.anchor_registered.connect(register_anchor)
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

	pause_menu_modal = CampaignPauseMenuModal.new()
	pause_menu_modal.name = "CampaignPauseMenuModal"
	pause_menu_modal.closed.connect(func() -> void: modal_state_changed.emit())
	pause_menu_modal.quick_save_requested.connect(func() -> void: save_requested.emit())
	pause_menu_modal.save_load_requested.connect(func() -> void: save_load_modal_requested.emit())
	pause_menu_modal.main_menu_requested.connect(func() -> void: main_menu_requested.emit())
	pause_menu_modal.force_main_menu_requested.connect(func() -> void: force_main_menu_requested.emit())
	pause_menu_modal.battle_size_changed.connect(func(lim: int) -> void: battle_size_changed.emit(lim))
	_root.add_child(pause_menu_modal)

	save_load_modal = CampaignSaveLoadModal.new()
	save_load_modal.name = "CampaignSaveLoadModal"
	save_load_modal.closed.connect(func() -> void: modal_state_changed.emit())
	save_load_modal.save_slot_requested.connect(func(slot_id: String, note_zh: String) -> void:
		save_to_slot_requested.emit(slot_id, note_zh)
	)
	save_load_modal.load_slot_requested.connect(func(slot_id: String) -> void:
		load_from_slot_requested.emit(slot_id)
	)
	save_load_modal.delete_slot_requested.connect(func(slot_id: String) -> void:
		delete_save_slot_requested.emit(slot_id)
	)
	_root.add_child(save_load_modal)
	_build_save_confirm_modal()
	# Keep global callout banner above all modals so save errors and notices are never occluded
	_build_callout_banner()
	ending_modal = CampaignEndingModal.new()
	ending_modal.name = "CampaignEndingModal"
	ending_modal.finished.connect(func() -> void: modal_state_changed.emit())
	_root.add_child(ending_modal)

	# Contextual Hint Card layer (non-modal, below callout/tutorial/encyclopedia)
	var hint_layer: CanvasLayer = CanvasLayer.new()
	hint_layer.name = "CampaignHintLayer"
	hint_layer.layer = 12
	add_child(hint_layer)
	hint_card = CampaignHintCard.new()
	hint_card.set_top_offset(254.0)
	hint_layer.add_child(hint_card)

	# Tutorial overlay on a higher CanvasLayer so compact guidance stays visible above modals
	var tut_layer: CanvasLayer = CanvasLayer.new()
	tut_layer.name = "CampaignTutorialLayer"
	tut_layer.layer = 15
	add_child(tut_layer)

	tutorial_panel = TutorialGuidePanel.new()
	tutorial_panel.name = "TutorialGuidePanel"
	tutorial_panel.set_top_offset(254.0)
	tutorial_panel.helper_action_requested.connect(func(aid: String) -> void: tutorial_helper_requested.emit(aid))
	tutorial_panel.return_to_map_requested.connect(func() -> void:
		close_tutorial_blocking_modals(false)
		sync_tutorial_overlay()
	)
	tutorial_panel.step_changed.connect(func(new_step_id: String) -> void:
		if GameSession.tutorial.active and GameSession.tutorial.track == "campaign":
			close_tutorial_blocking_modals(
				new_step_id == "camp_prebattle_group",
				new_step_id == "camp_settlement",
				new_step_id == "camp_party",
				new_step_id == "camp_debrief"
			)
		sync_tutorial_overlay()
	)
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
	encyclopedia_modal.screen_switch_requested.connect(_switch_management_screen)
	encyclopedia_layer.add_child(encyclopedia_modal)

	_hint_pulse_layer = CanvasLayer.new()
	_hint_pulse_layer.name = "CampaignHintPulseLayer"
	_hint_pulse_layer.layer = 17
	add_child(_hint_pulse_layer)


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
			var old_marker: SiegeMapMarker = _siege_markers[sid]
			old_marker.hide()
			if old_marker.get_parent() != null:
				old_marker.get_parent().remove_child(old_marker)
			old_marker.queue_free()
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


func _build_siege_panel(parent: Control) -> void:
	_siege_panel = PanelContainer.new()
	_siege_panel.name = "SiegeCampPanel"
	_siege_panel.custom_minimum_size.x = 342.0
	_siege_panel.add_theme_stylebox_override("panel", UITheme.make_drawer_style(Color(0.085, 0.072, 0.058, 0.92), UITheme.GOLD, 12.0, 9.0))
	_siege_panel.hide()
	parent.add_child(_siege_panel)
	var content: VBoxContainer = VBoxContainer.new()
	content.add_theme_constant_override("separation", 6)
	_siege_panel.add_child(content)
	_siege_title = UITheme.make_label("", 17, UITheme.GOLD)
	content.add_child(_siege_title)
	_siege_status = UITheme.make_label("", 13)
	content.add_child(_siege_status)
	_siege_progress = _make_siege_progress(8.0)
	content.add_child(_siege_progress)
	_siege_hint = UITheme.make_label("", 11, UITheme.TEXT_DIM)
	content.add_child(_siege_hint)
	var actions: HBoxContainer = HBoxContainer.new()
	actions.add_theme_constant_override("separation", 6)
	content.add_child(actions)
	_siege_attack = UITheme.make_button("发起总攻", Vector2(108.0, 34.0), 14)
	UITheme.apply_button_plaque(_siege_attack, Color(0.56, 0.36, 0.14))
	_siege_attack.add_theme_color_override("font_color", UITheme.GOLD)
	_siege_attack.pressed.connect(func() -> void: siege_attack_requested.emit(_siege_id))
	actions.add_child(_siege_attack)
	_siege_auto = UITheme.make_button("自动结算", Vector2(102.0, 34.0), 13)
	_siege_auto.tooltip_text = "使用默认出战编组；自动结算时，守军占据城墙优势。"
	_siege_auto.pressed.connect(func() -> void: siege_quick_resolve_requested.emit(_siege_id))
	actions.add_child(_siege_auto)
	_siege_lift = UITheme.make_button("撤围", Vector2(78.0, 34.0), 13)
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


func _build_top_left_stack() -> void:
	_top_left_stack = VBoxContainer.new()
	_top_left_stack.name = "TopLeftContextStack"
	_top_left_stack.anchor_left = 0.0
	_top_left_stack.anchor_top = 0.0
	_top_left_stack.offset_left = 14.0
	_top_left_stack.offset_top = 14.0
	_top_left_stack.add_theme_constant_override("separation", 8)
	_top_left_stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_top_left_stack)

	_build_siege_panel(_top_left_stack)

	_bounty_panel = PanelContainer.new()
	_bounty_panel.name = "BountyBadgePanel"
	_bounty_panel.custom_minimum_size = Vector2(364.0, 0.0)
	_bounty_panel.visible = false
	_bounty_panel.add_theme_stylebox_override("panel", UITheme.make_card_style(Color(0.115, 0.095, 0.075, 0.94), UITheme.GOLD, 1, 10.0, 6.0, UITheme.GOLD, 3.5))
	_bounty_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_top_left_stack.add_child(_bounty_panel)

	var bounty_hb: HBoxContainer = HBoxContainer.new()
	bounty_hb.add_theme_constant_override("separation", 8)
	bounty_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	_bounty_panel.add_child(bounty_hb)

	bounty_hb.add_child(UIIcon.create("journal", 14.0, UITheme.GOLD))

	_lbl_bounty = UITheme.make_label("", 12, UITheme.TEXT_MAIN)
	_lbl_bounty.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lbl_bounty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_lbl_bounty.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bounty_hb.add_child(_lbl_bounty)

	_btn_bounty_abandon = UITheme.make_button("放弃", Vector2(46.0, 24.0), 11)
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


func _build_top_right_system_and_minimap() -> void:
	# 1. Slim Top-Right System Plaque
	var sys_capsule: PanelContainer = PanelContainer.new()
	sys_capsule.name = "TopRightSystemBar"
	sys_capsule.anchor_left = 1.0
	sys_capsule.anchor_right = 1.0
	sys_capsule.anchor_top = 0.0
	sys_capsule.anchor_bottom = 0.0
	sys_capsule.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	sys_capsule.offset_top = 10.0
	sys_capsule.offset_right = -14.0
	sys_capsule.add_theme_stylebox_override("panel", UITheme.make_hud_wing_style(Color(0.105, 0.088, 0.070, 0.92), UITheme.BORDER_MUTED, 7.0, 4.0))
	_root.add_child(sys_capsule)

	var sys_hb: HBoxContainer = HBoxContainer.new()
	sys_hb.add_theme_constant_override("separation", 4)
	sys_capsule.add_child(sys_hb)

	var btn_focus: Button = UITheme.make_icon_button("focus", "回中 F", Vector2(68.0, 26.0), 11, 13.0, UITheme.GOLD)
	btn_focus.tooltip_text = "视角回到战团所在位置 (F)"
	btn_focus.pressed.connect(func() -> void: focus_player_requested.emit())
	sys_hb.add_child(btn_focus)

	_btn_tutorial = UITheme.make_icon_button("tutorial", "教程", Vector2(56.0, 26.0), 11, 13.0, UITheme.GOLD)
	_btn_tutorial.tooltip_text = "开启或关闭新手引导"
	_btn_tutorial.pressed.connect(func() -> void: tutorial_toggle_requested.emit())
	sys_hb.add_child(_btn_tutorial)

	var btn_help: Button = UITheme.make_icon_button("help", "帮助 H", Vector2(68.0, 26.0), 11, 13.0, UITheme.GOLD)
	btn_help.tooltip_text = "查看操作说明 (H)"
	btn_help.pressed.connect(toggle_controls_hint)
	sys_hb.add_child(btn_help)

	var btn_menu: Button = UITheme.make_icon_button("menu", "菜单 Esc", Vector2(78.0, 26.0), 11, 13.0, UITheme.GOLD)
	btn_menu.name = "PauseMenuButton"
	btn_menu.tooltip_text = "战役菜单：存档、设置、返回主菜单 (Esc)"
	btn_menu.pressed.connect(func() -> void: pause_menu_requested.emit())
	sys_hb.add_child(btn_menu)

	# 2. Collapsible Strategic Minimap directly below System Capsule
	_minimap_panel = PanelContainer.new()
	_minimap_panel.name = "CampaignMinimapPanel"
	_minimap_panel.anchor_left = 1.0
	_minimap_panel.anchor_right = 1.0
	_minimap_panel.anchor_top = 0.0
	_minimap_panel.anchor_bottom = 0.0
	_minimap_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_minimap_panel.offset_top = 48.0
	_minimap_panel.offset_right = -14.0
	_minimap_panel.add_theme_stylebox_override("panel", UITheme.make_drawer_style(Color(0.08, 0.068, 0.055, 0.88), UITheme.GOLD, 6.0, 5.0))
	_root.add_child(_minimap_panel)

	var vb: VBoxContainer = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 4)
	_minimap_panel.add_child(vb)

	var head: HBoxContainer = HBoxContainer.new()
	head.add_theme_constant_override("separation", 5)
	head.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_child(head)

	head.add_child(UIIcon.create("map", 13.0, UITheme.GOLD))

	var mlbl: Label = UITheme.make_label("大陆地图", 11, UITheme.GOLD)
	mlbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mlbl.tooltip_text = "点击地图跳转视角"
	head.add_child(mlbl)

	_btn_minimap_toggle = UITheme.make_button("−", Vector2(22.0, 20.0), 12)
	_btn_minimap_toggle.tooltip_text = "折叠 / 展开小地图"
	_btn_minimap_toggle.pressed.connect(_toggle_minimap_collapse)
	head.add_child(_btn_minimap_toggle)

	_minimap = CampaignMinimapWidget.new()
	_minimap.custom_minimum_size = Vector2(236.0, 162.0)
	_minimap.clicked_world.connect(func(xz: Vector2) -> void: minimap_clicked.emit(xz))
	vb.add_child(_minimap)


func _toggle_minimap_collapse() -> void:
	_minimap_collapsed = not _minimap_collapsed
	if _minimap != null:
		_minimap.visible = not _minimap_collapsed
		if not _minimap_collapsed and _last_campaign != null:
			_minimap.update_snapshot(_last_campaign, _last_cam_focus, _last_vision)
	if _btn_minimap_toggle != null:
		_btn_minimap_toggle.text = "+" if _minimap_collapsed else "−"
	if _minimap_panel != null:
		_minimap_panel.reset_size()
		_minimap_panel.call_deferred("reset_size")
	call_deferred("sync_tutorial_overlay")


func _build_controls_hint_card() -> void:
	_hint_wrap = CenterContainer.new()
	_hint_wrap.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_hint_wrap.offset_top = 62.0
	_hint_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_hint_wrap)

	_hint_panel = PanelContainer.new()
	_hint_panel.name = "ControlsHintPanel"
	_hint_panel.visible = false # Hidden by default; H or Help button toggles
	_hint_panel.custom_minimum_size = Vector2(460.0, 0.0)
	_hint_panel.add_theme_stylebox_override("panel", UITheme.make_panel_style(UITheme.BG_DARK, UITheme.GOLD, 3, 4, 16.0, 12.0))
	_hint_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_hint_wrap.add_child(_hint_panel)

	var vb: VBoxContainer = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 5)
	_hint_panel.add_child(vb)

	var head: HBoxContainer = HBoxContainer.new()
	vb.add_child(head)
	var title: Label = UITheme.make_label("操作说明", 13, UITheme.GOLD)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	var btn_x: Button = UITheme.make_button("×", Vector2(22.0, 22.0), 12)
	btn_x.pressed.connect(toggle_controls_hint)
	head.add_child(btn_x)

	vb.add_child(UITheme.make_divider(400.0, 10.0))

	var body: Label = UITheme.make_label(
		"· 右键：行军 / 进城 / 与领主交谈 / 追击 / 助战\n"
		+ "· 左键短按：停止行军   · 左键拖拽或 Q/E：360°旋转   · WASD / 滚轮：平移缩放\n"
		+ "· Alt+左键：查阅百科   · Alt+右键：与领主交涉   · Ctrl+右键：强攻中立方\n"
		+ "· Space（长按）：扎营休整   · C / P / K / J / N：角色 / 部队 / 王国 / 任务 / 百科\n"
		+ "· F：视角回中   · F5：快速存档   · Esc：战役菜单 / 关闭界面   · H：收起说明",
		11, UITheme.TEXT_MAIN
	)
	body.add_theme_constant_override("line_spacing", 3)
	vb.add_child(body)

	vb.add_child(UITheme.make_divider(400.0, 10.0))

	_recent_hints_title = UITheme.make_label("最近提示", 12, UITheme.GOLD)
	vb.add_child(_recent_hints_title)

	_recent_hints_vbox = VBoxContainer.new()
	_recent_hints_vbox.add_theme_constant_override("separation", 3)
	vb.add_child(_recent_hints_vbox)
	_recent_hints_vbox.add_child(UITheme.make_label("暂无", 11, UITheme.TEXT_DIM))


func _build_callout_banner() -> void:
	var callout_layer: CanvasLayer = CanvasLayer.new()
	callout_layer.name = "CampaignCalloutLayer"
	callout_layer.layer = 14
	add_child(callout_layer)

	_callout_wrap = CenterContainer.new()
	_callout_wrap.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_callout_wrap.offset_top = 14.0
	_callout_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	callout_layer.add_child(_callout_wrap)

	_callout_panel = PanelContainer.new()
	_callout_panel.visible = false
	_callout_panel.add_theme_stylebox_override("panel", UITheme.make_hud_wing_style(Color(0.105, 0.088, 0.070, 0.96), UITheme.GOLD, 16.0, 7.0))
	_callout_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_callout_panel.tooltip_text = "点击关闭"
	_callout_panel.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and (ev as InputEventMouseButton).pressed:
			dismiss_callout()
			_callout_panel.accept_event()
	)
	_callout_wrap.add_child(_callout_panel)

	_lbl_callout = UITheme.make_label("", 14, UITheme.GOLD)
	_lbl_callout.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_callout_panel.add_child(_lbl_callout)


func _build_bottom_left_wing_and_log() -> void:
	# 1. Hand-painted Event Feed sitting cleanly above the Bottom-Left Wing (zero StyleBoxFlat rounded boxes)
	_log_style_collapsed = UITheme.make_card_style(
		Color(0.085, 0.072, 0.058, 0.72),
		Color(0.40, 0.33, 0.24, 0.65),
		1,
		10.0,
		5.0,
		Color(0.80, 0.64, 0.36, 0.72),
		3.0
	)
	_log_style_expanded = UITheme.make_drawer_style(Color(0.095, 0.080, 0.064, 0.94), UITheme.GOLD, 10.0, 8.0)

	_log_panel = PanelContainer.new()
	_log_panel.name = "EventLogPanel"
	_log_panel.anchor_left = 0.0
	_log_panel.anchor_top = 1.0
	_log_panel.anchor_bottom = 1.0
	_log_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_log_panel.offset_left = 14.0
	_log_panel.offset_bottom = -60.0
	_log_panel.custom_minimum_size = Vector2(432.0, 0.0)
	_log_panel.add_theme_stylebox_override("panel", _log_style_collapsed)
	_log_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_log_panel.tooltip_text = "点击展开 / 收起战报日志"
	_log_panel.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and (ev as InputEventMouseButton).pressed and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
			_log_expanded = not _log_expanded
			_log_panel.add_theme_stylebox_override("panel", _log_style_expanded if _log_expanded else _log_style_collapsed)
			if _log_scroll != null:
				_log_scroll.custom_minimum_size = Vector2(412.0, 184.0 if _log_expanded else 0.0)
				_log_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO if _log_expanded else ScrollContainer.SCROLL_MODE_DISABLED
			if _last_campaign != null:
				_refresh_event_log(_last_campaign)
			_log_panel.reset_size()
			_log_panel.call_deferred("reset_size")
	)
	_root.add_child(_log_panel)

	_log_scroll = ScrollContainer.new()
	_log_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_log_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_log_scroll.custom_minimum_size = Vector2(412.0, 0.0)
	_log_scroll.mouse_filter = Control.MOUSE_FILTER_PASS
	_log_panel.add_child(_log_scroll)

	_event_vbox = VBoxContainer.new()
	_event_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_event_vbox.add_theme_constant_override("separation", 2)
	_event_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_log_scroll.add_child(_event_vbox)

	# 2. Bottom-Left Wing: 5 Core Gameplay Buttons (Character, Party, Kingdom, Journal, Encyclopedia)
	var left_wing: PanelContainer = PanelContainer.new()
	left_wing.name = "BottomLeftWing"
	left_wing.anchor_left = 0.0
	left_wing.anchor_top = 1.0
	left_wing.anchor_bottom = 1.0
	left_wing.grow_vertical = Control.GROW_DIRECTION_BEGIN
	left_wing.offset_left = 14.0
	left_wing.offset_bottom = -6.0
	left_wing.add_theme_stylebox_override("panel", UITheme.make_hud_wing_style(Color(0.085, 0.072, 0.058, 0.88), UITheme.GOLD, 10.0, 6.0))
	_root.add_child(left_wing)

	var btn_hb: HBoxContainer = HBoxContainer.new()
	btn_hb.name = "CampaignActions"
	btn_hb.add_theme_constant_override("separation", 5)
	left_wing.add_child(btn_hb)

	_btn_character = UITheme.make_icon_button("character", "角色 C", Vector2(82.0, 34.0), 12, 14.0, UITheme.GOLD)
	_btn_character.tooltip_text = "查看主帅与随行英雄的属性、技能加点与装备 (C)"
	_btn_character.pressed.connect(func() -> void: character_modal_requested.emit(""))
	btn_hb.add_child(_btn_character)
	_char_notif_dot = _attach_notif_dot(_btn_character, Color(0.96, 0.79, 0.30, 1.0))

	_btn_party = UITheme.make_icon_button("party", "部队 P", Vector2(82.0, 34.0), 12, 14.0, UITheme.GOLD)
	_btn_party.tooltip_text = "管理战团兵种进阶、伤兵、俘虏、行囊与旗帜色 (P)"
	_btn_party.pressed.connect(func() -> void: party_modal_requested.emit())
	btn_hb.add_child(_btn_party)
	_party_notif_dot = _attach_notif_dot(_btn_party, Color(0.32, 0.90, 0.48, 1.0))

	var btn_kingdom: Button = UITheme.make_icon_button("kingdom", "王国 K", Vector2(82.0, 34.0), 12, 14.0, UITheme.GOLD)
	btn_kingdom.tooltip_text = "六国战局、你的身份（雇佣兵/封臣）、军团与俘虏领主 (K)"
	btn_kingdom.pressed.connect(func() -> void: kingdom_modal_requested.emit(CampaignKingdomModal.TAB_REALM))
	btn_hb.add_child(btn_kingdom)

	var btn_journal: Button = UITheme.make_icon_button("journal", "任务 J", Vector2(82.0, 34.0), 12, 14.0, UITheme.GOLD)
	btn_journal.tooltip_text = "主线「空冕：护冕之路」与进行中的委托 (J)"
	btn_journal.pressed.connect(func() -> void: kingdom_modal_requested.emit(CampaignKingdomModal.TAB_JOURNAL))
	btn_hb.add_child(btn_journal)

	var btn_encyclopedia: Button = UITheme.make_icon_button("encyclopedia", "百科 N", Vector2(82.0, 34.0), 12, 14.0, UITheme.GOLD)
	btn_encyclopedia.name = "EncyclopediaButton"
	btn_encyclopedia.tooltip_text = "查阅人物、王国、兵种树与战役史料 (N)"
	btn_encyclopedia.pressed.connect(func() -> void: encyclopedia_requested.emit(""))
	btn_hb.add_child(btn_encyclopedia)

	register_anchor("btn_character", _btn_character)
	register_anchor("btn_party", _btn_party)
	register_anchor("btn_kingdom", btn_kingdom)
	register_anchor("btn_quests", btn_journal)
	register_anchor("btn_encyclopedia", btn_encyclopedia)


func _attach_notif_dot(parent_btn: Control, col: Color) -> UITheme.NotifDot:
	var dot: UITheme.NotifDot = UITheme.make_notif_dot(col)
	dot.anchor_left = 1.0
	dot.anchor_right = 1.0
	dot.anchor_top = 0.0
	dot.anchor_bottom = 0.0
	dot.offset_left = -10.0
	dot.offset_right = 0.0
	dot.offset_top = 0.0
	dot.offset_bottom = 10.0
	dot.visible = false
	parent_btn.add_child(dot)
	return dot


func _build_bottom_center_time_dial() -> void:
	# Floating "Stop Resting" pill directly above the time dial (only visible while resting in town)
	var rest_wrap: CenterContainer = CenterContainer.new()
	rest_wrap.anchor_left = 0.5
	rest_wrap.anchor_right = 0.5
	rest_wrap.anchor_top = 1.0
	rest_wrap.anchor_bottom = 1.0
	rest_wrap.offset_left = -110.0
	rest_wrap.offset_right = 110.0
	rest_wrap.offset_top = -126.0
	rest_wrap.offset_bottom = -94.0
	rest_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(rest_wrap)

	_btn_stop_rest = UITheme.make_button("结束休养 · 离城", Vector2(180.0, 28.0), 12)
	_btn_stop_rest.visible = false
	_btn_stop_rest.add_theme_color_override("font_color", UITheme.GOLD)
	UITheme.apply_button_plaque(_btn_stop_rest, Color(1.16, 0.98, 0.72, 0.98), UITheme.GOLD, 10.0, 4.0)
	_btn_stop_rest.pressed.connect(func() -> void: stop_rest_requested.emit())
	rest_wrap.add_child(_btn_stop_rest)

	# Bannerlord-style Arched Bottom-Center Day/Night Time Dial
	_time_dial = _TimeDialWidget.new()
	_time_dial.name = "CampaignTimeDial"
	_time_dial.anchor_left = 0.5
	_time_dial.anchor_right = 0.5
	_time_dial.anchor_top = 1.0
	_time_dial.anchor_bottom = 1.0
	_time_dial.offset_left = -132.0
	_time_dial.offset_right = 132.0
	_time_dial.offset_top = -90.0
	_time_dial.offset_bottom = -4.0
	_time_dial.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(_time_dial)

	var dial_vb: VBoxContainer = VBoxContainer.new()
	dial_vb.set_anchors_preset(Control.PRESET_FULL_RECT)
	dial_vb.offset_left = 10.0
	dial_vb.offset_right = -10.0
	dial_vb.offset_top = 34.0
	dial_vb.offset_bottom = -5.0
	dial_vb.alignment = BoxContainer.ALIGNMENT_END
	dial_vb.add_theme_constant_override("separation", 3)
	dial_vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_time_dial.add_child(dial_vb)

	var info_hb: HBoxContainer = HBoxContainer.new()
	info_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	info_hb.add_theme_constant_override("separation", 6)
	info_hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dial_vb.add_child(info_hb)

	_lbl_time = UITheme.make_label("第 1 天 · 清晨 08:00", 12, UITheme.GOLD)
	_lbl_time.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info_hb.add_child(_lbl_time)

	_lbl_status = UITheme.make_label("原地静止", 11, UITheme.TEXT_DIM)
	_lbl_status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info_hb.add_child(_lbl_status)

	var ctrl_hb: HBoxContainer = HBoxContainer.new()
	ctrl_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	ctrl_hb.add_theme_constant_override("separation", 6)
	dial_vb.add_child(ctrl_hb)

	_btn_pause = UITheme.make_icon_button("pause", "", Vector2(38.0, 24.0), 11, 12.0, UITheme.GOLD)
	_btn_pause.tooltip_text = "暂停 / 继续时间"
	_btn_pause.pressed.connect(func() -> void: pause_toggled.emit())
	ctrl_hb.add_child(_btn_pause)

	_btn_speed = UITheme.make_icon_button("fast", "1x", Vector2(54.0, 24.0), 11, 12.0, UITheme.TEXT_DIM)
	_btn_speed.tooltip_text = "切换大地图时间流速 (1x / 2.5x · 快捷键 3)"
	_btn_speed.pressed.connect(func() -> void: speed_toggled.emit())
	ctrl_hb.add_child(_btn_speed)

	_btn_camp = UITheme.make_icon_button("camp", "扎营", Vector2(70.0, 24.0), 11, 13.0, UITheme.GOLD)
	_btn_camp.tooltip_text = "原地扎营休整并恢复伤兵（也可长按 Space）"
	_btn_camp.pressed.connect(func() -> void: camp_toggled.emit())
	ctrl_hb.add_child(_btn_camp)


func _add_hud_stat_chip(parent: HBoxContainer, icon_id: String, init_text: String, font_size: int, color: Color, icon_tint: Color) -> Label:
	var hb: HBoxContainer = UITheme.make_stat_chip(icon_id, init_text, icon_tint, color, font_size, 14.0)
	hb.mouse_filter = Control.MOUSE_FILTER_PASS
	var lbl: Label = hb.get_meta("chip_label") as Label
	lbl.mouse_filter = Control.MOUSE_FILTER_PASS
	parent.add_child(hb)
	return lbl


func _build_bottom_right_wing_and_drawer() -> void:
	# 1. Expandable Logistics Drawer floating directly above Bottom-Right Wing
	_logistics_drawer = PanelContainer.new()
	_logistics_drawer.name = "LogisticsDrawer"
	_logistics_drawer.anchor_left = 1.0
	_logistics_drawer.anchor_right = 1.0
	_logistics_drawer.anchor_top = 1.0
	_logistics_drawer.anchor_bottom = 1.0
	_logistics_drawer.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_logistics_drawer.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_logistics_drawer.offset_right = -14.0
	_logistics_drawer.offset_bottom = -60.0
	_logistics_drawer.custom_minimum_size = Vector2(310.0, 0.0)
	_logistics_drawer.visible = false
	_logistics_drawer.add_theme_stylebox_override("panel", UITheme.make_drawer_style(Color(0.105, 0.088, 0.070, 0.96), UITheme.GOLD, 12.0, 9.0))
	_root.add_child(_logistics_drawer)

	var d_vb: VBoxContainer = VBoxContainer.new()
	d_vb.add_theme_constant_override("separation", 6)
	_logistics_drawer.add_child(d_vb)

	var d_head: Label = UITheme.make_label("后勤与战团明细", 12, UITheme.GOLD)
	d_vb.add_child(d_head)
	d_vb.add_child(UITheme.make_divider(260.0, 10.0))

	var pay_row: HBoxContainer = HBoxContainer.new()
	pay_row.add_theme_constant_override("separation", 6)
	pay_row.add_child(UIIcon.create("gold", 13.0, UITheme.GOLD))
	_lbl_payroll = UITheme.make_label("发饷 7 天后 · 0 金", 12, UITheme.TEXT_MAIN)
	_lbl_payroll.mouse_filter = Control.MOUSE_FILTER_PASS
	pay_row.add_child(_lbl_payroll)
	d_vb.add_child(pay_row)

	var weight_row: HBoxContainer = HBoxContainer.new()
	weight_row.add_theme_constant_override("separation", 6)
	weight_row.add_child(UIIcon.create("weight", 13.0, UITheme.GOLD))
	_lbl_weight = UITheme.make_label("负重 0 / 340", 12, UITheme.TEXT_MAIN)
	_lbl_weight.mouse_filter = Control.MOUSE_FILTER_PASS
	weight_row.add_child(_lbl_weight)
	d_vb.add_child(weight_row)

	var troop_row: HBoxContainer = HBoxContainer.new()
	troop_row.add_theme_constant_override("separation", 6)
	troop_row.add_child(UIIcon.create("troops", 13.0, UITheme.TEXT_DIM))
	_lbl_drawer_troops = UITheme.make_label("伤兵 0 · 俘虏 0/10 · 英雄 1", 11, UITheme.TEXT_DIM)
	_lbl_drawer_troops.mouse_filter = Control.MOUSE_FILTER_PASS
	troop_row.add_child(_lbl_drawer_troops)
	d_vb.add_child(troop_row)

	_lbl_drawer_prisoner_hint = UITheme.make_label("", 10, UITheme.TEXT_DIM)
	_lbl_drawer_prisoner_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_lbl_drawer_prisoner_hint.visible = false
	d_vb.add_child(_lbl_drawer_prisoner_hint)

	_lbl_drawer_food_hint = UITheme.make_label("", 10, UITheme.TEXT_DIM)
	_lbl_drawer_food_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_lbl_drawer_food_hint.visible = false
	d_vb.add_child(_lbl_drawer_food_hint)

	var spd_row: HBoxContainer = HBoxContainer.new()
	spd_row.add_theme_constant_override("separation", 6)
	spd_row.add_child(UIIcon.create("morale", 13.0, UITheme.TEXT_DIM))
	_lbl_drawer_speed = UITheme.make_label("行军速度 5.0 · 声望 0", 11, UITheme.TEXT_DIM)
	_lbl_drawer_speed.mouse_filter = Control.MOUSE_FILTER_PASS
	spd_row.add_child(_lbl_drawer_speed)
	d_vb.add_child(spd_row)

	var realm_row: HBoxContainer = HBoxContainer.new()
	realm_row.add_theme_constant_override("separation", 6)
	realm_row.add_child(UIIcon.create("crown", 13.0, UITheme.GOLD))
	_lbl_drawer_realm = UITheme.make_label("自由佣兵 · 声望达标可受雇各国", 11, UITheme.GOLD)
	_lbl_drawer_realm.mouse_filter = Control.MOUSE_FILTER_PASS
	realm_row.add_child(_lbl_drawer_realm)
	d_vb.add_child(realm_row)

	# 2. Bottom-Right Wing: Compact Primary Resource Bar + Drawer Toggle
	var right_wing: PanelContainer = PanelContainer.new()
	right_wing.name = "BottomRightWing"
	right_wing.anchor_left = 1.0
	right_wing.anchor_right = 1.0
	right_wing.anchor_top = 1.0
	right_wing.anchor_bottom = 1.0
	right_wing.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	right_wing.grow_vertical = Control.GROW_DIRECTION_BEGIN
	right_wing.offset_right = -14.0
	right_wing.offset_bottom = -6.0
	right_wing.add_theme_stylebox_override("panel", UITheme.make_hud_wing_style(Color(0.085, 0.072, 0.058, 0.88), UITheme.GOLD, 12.0, 6.0))
	_root.add_child(right_wing)

	var r_hb: HBoxContainer = HBoxContainer.new()
	r_hb.add_theme_constant_override("separation", 10)
	r_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	right_wing.add_child(r_hb)

	_lbl_gold = _add_hud_stat_chip(r_hb, "gold", "650", 13, UITheme.GOLD, UITheme.GOLD)
	_lbl_food = _add_hud_stat_chip(r_hb, "food", "14天", 13, UITheme.TEXT_MAIN, Color(0.84, 0.72, 0.42))
	_lbl_party = _add_hud_stat_chip(r_hb, "troops", "20/40", 13, UITheme.TEXT_MAIN, Color(0.80, 0.78, 0.72))
	_lbl_morale = _add_hud_stat_chip(r_hb, "morale", "75", 13, UITheme.TEXT_MAIN, Color(0.86, 0.66, 0.36))
	_lbl_speed = _add_hud_stat_chip(r_hb, "fast", "5.0", 13, UITheme.TEXT_MAIN, Color(0.76, 0.86, 0.94))
	_lbl_standing = _add_hud_stat_chip(r_hb, "crown", "自由佣兵", 12, UITheme.GOLD, UITheme.GOLD)

	register_anchor("gold_label", _lbl_gold.get_parent() as Control)
	register_anchor("food_label", _lbl_food.get_parent() as Control)
	register_anchor("troops_label", _lbl_party.get_parent() as Control)
	register_anchor("speed_label", _lbl_speed.get_parent() as Control)

	_btn_drawer_toggle = UITheme.make_icon_button("chevron_up", "", Vector2(28.0, 32.0), 11, 13.0, UITheme.GOLD)
	_btn_drawer_toggle.tooltip_text = "展开 / 收起后勤抽屉（发饷、负重、伤兵、俘虏、行军速度）"
	_btn_drawer_toggle.pressed.connect(_toggle_logistics_drawer)
	r_hb.add_child(_btn_drawer_toggle)
	_drawer_alert_dot = _attach_notif_dot(_btn_drawer_toggle, Color(0.96, 0.34, 0.28, 1.0))


func _toggle_logistics_drawer() -> void:
	_drawer_open = not _drawer_open
	if _logistics_drawer != null:
		_logistics_drawer.visible = _drawer_open
		_logistics_drawer.reset_size()
	UITheme.set_icon_button_state(_btn_drawer_toggle, "", "chevron_down" if _drawer_open else "chevron_up")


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

	vb.add_child(UITheme.make_divider(660.0, 14.0))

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

	var btn_ok: Button = UITheme.make_button("继续", Vector2(160.0, 40.0), 14)
	btn_ok.add_theme_color_override("font_color", UITheme.GOLD)
	UITheme.apply_button_plaque(btn_ok, Color(1.18, 0.98, 0.72, 1.0), UITheme.GOLD, 14.0, 5.0)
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
	modal.add_theme_stylebox_override("panel", UITheme.make_panel_style(UITheme.BG_DARK, UITheme.GOLD, 3, 4, 22.0, 18.0))
	center.add_child(modal)

	var vb: VBoxContainer = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 12)
	modal.add_child(vb)

	var title: Label = UITheme.make_label("保存新手教程进度", 20, UITheme.GOLD)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(title)

	vb.add_child(UITheme.make_divider(460.0, 12.0))

	_save_confirm_body = UITheme.make_label("", 13, UITheme.TEXT_MAIN)
	_save_confirm_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(_save_confirm_body)

	var btn_tut: Button = UITheme.make_button("保存到独立教程存档槽（推荐，不覆盖正式档）", Vector2(460.0, 42.0), 14)
	btn_tut.add_theme_color_override("font_color", Color(0.76, 0.96, 0.72))
	UITheme.apply_button_tint(btn_tut, Color(0.15, 0.22, 0.14, 0.96), Color(0.52, 0.74, 0.44, 0.95), 2, 12.0, 8.0)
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
	var _faction_color_cache: Dictionary[String, Color] = {}

	func _get_faction_color(registry: DataRegistry, faction_id: String) -> Color:
		if _faction_color_cache.has(faction_id):
			return _faction_color_cache[faction_id]
		var fdef: Dictionary = registry.get_faction(faction_id)
		var col: Color = Color.from_string(String(fdef.get("primary_color", "#D4A338")), UITheme.GOLD)
		_faction_color_cache[faction_id] = col
		return col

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
		if not visible or not is_visible_in_tree():
			return
		_half_x = campaign.terrain.half_x
		_half_z = campaign.terrain.half_z
		_ensure_terrain_texture(campaign.terrain)
		_player_pos = campaign.player.pos
		_cam_pos = cam_focus
		_vision_radius = vision_radius_override if vision_radius_override >= 0.0 else campaign.get_player_vision_radius()
		_settlements.clear()
		for s in campaign.settlements:
			var col: Color = _get_faction_color(campaign.registry, s.faction_id)
			_settlements.append({"pos": s.pos, "kind": s.kind, "col": col})
		_bandits.clear()
		for b in campaign.bandits:
			if campaign.is_bandit_spotted(b, _vision_radius):
				_bandits.append(b.pos)
		_lords.clear()
		for l in campaign.lords:
			if l.is_active_on_map() and campaign.is_party_spotted(l, _vision_radius):
				var lcol: Color = _get_faction_color(campaign.registry, l.faction_id)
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


static func _describe_terrain_zh(feat: Dictionary) -> String:
	var on_road: bool = bool(feat.get("on_road", false))
	var h: float = float(feat.get("height", 0.0))
	var forest: float = float(feat.get("forest_density", 0.0))
	var biome: String = String(feat.get("biome", "temperate"))
	var tags: PackedStringArray = PackedStringArray()
	if h > 5.8:
		tags.append("高山")
	elif h > 4.2:
		tags.append("山地")
	if forest > 0.58 and not on_road:
		tags.append("森林")
	if biome == "snow":
		tags.append("雪原")
	elif biome == "desert":
		tags.append("沙漠")
	if on_road:
		tags.insert(0, "大道")
	if tags.is_empty():
		return "平原"
	return "·".join(tags)


static func build_speed_tooltip_info(campaign: CampaignWorld, p: CampaignParty, mods: Dictionary) -> Dictionary:
	var feat: Dictionary = campaign.terrain.get_terrain_features(p.pos.x, p.pos.y)
	var bd: Dictionary = p.get_map_speed_breakdown(
		campaign.registry,
		float(feat.get("move_speed_mult", 1.0)),
		campaign.item_catalog,
		mods,
		feat,
		campaign.rules
	)
	var total_t: int = 0
	var mounted_n: int = 0
	for st: Dictionary in p.troops:
		var cnt_st: int = int(st.get("count", 0))
		total_t += cnt_st
		var udef: Dictionary = campaign.registry.get_unit(String(st.get("unit_id", "")))
		if bool(udef.get("mounted", false)):
			mounted_n += cnt_st
	var living_h: int = 0
	var mounted_h: int = 0
	for h: CampaignHero in p.heroes:
		if h.alive:
			living_h += 1
			if h.mounted:
				mounted_h += 1
	var eff_total: int = total_t + living_h
	var cav_pct: int = int(round(float(mounted_n + mounted_h) / float(maxi(1, eff_total)) * 100.0))
	var mnt_sum: Dictionary = p.get_mount_summary(campaign.registry, campaign.item_catalog)
	var foot_mounts: int = int(mnt_sum.get("mounted_foot_soldiers", 0))
	var tooltip: String = CampaignHints.format_speed_breakdown(
		bd,
		campaign.hints.get_speed_labels(),
		_describe_terrain_zh(feat),
		cav_pct,
		foot_mounts,
		int(round(p.morale)),
		eff_total,
		p.get_total_prisoners()
	)
	return {
		"total": float(bd.get("total", 0.0)),
		"tooltip": tooltip,
	}


func _refresh_standing_label(campaign: CampaignWorld) -> void:
	if _lbl_standing == null:
		return
	var dip: CampaignDiplomacy = campaign.diplomacy
	var short_label: String = dip.get_status_label_zh(campaign.registry)
	if dip.player_status == "free":
		short_label = "自由佣兵"
	var detail_parts: PackedStringArray = PackedStringArray()
	var tip: PackedStringArray = PackedStringArray()
	var at_war: bool = false
	if dip.player_status == "free":
		var merc_ren: int = int(dip.rank_cfg("mercenary").get("min_renown", 40))
		var vas_ren: int = int(dip.rank_cfg("vassal").get("min_renown", 150))
		var vas_rel: int = int(dip.rank_cfg("vassal").get("min_relation", 20))
		detail_parts.append("自由佣兵 · 声望 %d（%d 可受雇）" % [campaign.player.renown, merc_ren])
		tip.append("声望 %d：声望 %d 可受雇于交战王国，%d 且关系 %d 可宣誓成为封臣" % [
			campaign.player.renown, merc_ren, vas_ren, vas_rel])
	else:
		var enemies: PackedStringArray = PackedStringArray()
		for e in dip.get_enemies(dip.player_liege):
			enemies.append(String(campaign.registry.get_faction(e).get("name_zh", e)))
		at_war = not enemies.is_empty()
		if dip.player_status != "king":
			detail_parts.append("战功 %d" % dip.merit)
		detail_parts.append("影响力 %d" % campaign.armies.influence)
		var army: Dictionary = campaign.armies.get_player_army(campaign)
		if not army.is_empty():
			tip.append("军团：%d 支领主部队同行 · 每日消耗 %d 影响力" % [(army["member_party_ids"] as Array).size(), campaign.armies.daily_cost(campaign)])
		tip.append("敌国：%s" % ("、".join(enemies) if at_war else "无（和平）"))
	if not dip.captive_lords.is_empty():
		detail_parts.append("俘领主 %d" % dip.captive_lords.size())
	tip.append("按 K 查看王国局势与军团、J 查看任务日志")
	_set_stat(_lbl_standing, short_label, "%s\n%s" % [" · ".join(detail_parts), "\n".join(tip)])
	_lbl_standing.add_theme_color_override("font_color", Color(0.98, 0.62, 0.48) if at_war else UITheme.GOLD)
	if _lbl_drawer_realm != null:
		_set_stat(_lbl_drawer_realm, " · ".join(detail_parts), "\n".join(tip))
		_lbl_drawer_realm.add_theme_color_override("font_color", Color(0.98, 0.62, 0.48) if at_war else UITheme.GOLD)


class _TimeDialWidget extends Control:
	## Medieval forged-iron & antique-brass astrolabe medallion with hand-painted dark oak body,
	## live day/night sky arch, sun / crescent moon, etched bezel ticks, and brass rivets.
	var hour_of_day: float = 8.0

	func set_time_of_day(h: float) -> void:
		var wrapped: float = fposmod(h, 24.0)
		if absf(wrapped - hour_of_day) > 0.03:
			hour_of_day = wrapped
			queue_redraw()

	func _sky_color_for_hour(h: float) -> Color:
		var c_night: Color = Color(0.08, 0.11, 0.22, 0.96)
		var c_dawn: Color = Color(0.58, 0.34, 0.24, 0.96)
		var c_day: Color = Color(0.24, 0.44, 0.64, 0.96)
		var c_dusk: Color = Color(0.54, 0.27, 0.22, 0.96)
		if h < 4.5:
			return c_night
		if h < 7.0:
			return c_night.lerp(c_dawn, (h - 4.5) / 2.5)
		if h < 10.0:
			return c_dawn.lerp(c_day, (h - 7.0) / 3.0)
		if h < 16.0:
			return c_day
		if h < 18.5:
			return c_day.lerp(c_dusk, (h - 16.0) / 2.5)
		if h < 21.0:
			return c_dusk.lerp(c_night, (h - 18.5) / 2.5)
		return c_night

	func _draw_rivet(pt: Vector2) -> void:
		draw_circle(pt, 3.0, PaintedPanelStyle.INK)
		draw_circle(pt, 1.9, UITheme.GOLD.darkened(0.08))
		draw_circle(pt + Vector2(-0.5, -0.5), 0.7, UITheme.GOLD.lightened(0.26))

	func _draw() -> void:
		var w: float = size.x
		var h: float = size.y
		if w < 20.0 or h < 20.0:
			return
		PaintedPanelStyle._ensure_textures()

		var cx: float = w * 0.5
		var arch_top: float = 4.0
		var wing_y: float = 28.0
		var chamfer_x: float = 18.0
		var base_y: float = h - 1.0

		# 1. Drop shadow behind medallion
		var body_pts: PackedVector2Array = PackedVector2Array([
			Vector2(0.0, base_y),
			Vector2(0.0, wing_y + 6.0),
			Vector2(chamfer_x, wing_y),
			Vector2(cx - 64.0, wing_y),
			Vector2(cx - 46.0, 12.0),
			Vector2(cx - 22.0, arch_top),
			Vector2(cx + 22.0, arch_top),
			Vector2(cx + 46.0, 12.0),
			Vector2(cx + 64.0, wing_y),
			Vector2(w - chamfer_x, wing_y),
			Vector2(w, wing_y + 6.0),
			Vector2(w, base_y),
		])
		var shadow_pts: PackedVector2Array = PackedVector2Array()
		for pt: Vector2 in body_pts:
			shadow_pts.append(pt + Vector2(0.0, 3.0))
		draw_colored_polygon(shadow_pts, Color(0.015, 0.01, 0.008, 0.60))

		# 2. Hand-painted smoked oak / hammered iron medallion body
		var body_col: Color = Color(0.145, 0.120, 0.095, 0.97)
		var wood_tex: Texture2D = PaintedPanelStyle._wood_surface_tex
		if wood_tex != null:
			var uvs: PackedVector2Array = PackedVector2Array()
			var cols: PackedColorArray = PackedColorArray()
			for pt: Vector2 in body_pts:
				uvs.append(Vector2(pt.x / 512.0, pt.y / 512.0))
				cols.append(body_col)
			draw_polygon(body_pts, cols, uvs, wood_tex)
		else:
			draw_colored_polygon(body_pts, Color(0.095, 0.080, 0.064, 0.96))

		# 3. Live Day/Night Sky Window inside the upper astrolabe arch
		var sky_pts: PackedVector2Array = PackedVector2Array()
		var arc_cx: float = cx
		var arc_cy: float = 34.0
		var rx: float = 52.0
		var ry: float = 25.0
		for i: int in range(19):
			var t: float = float(i) / 18.0
			var ang: float = lerpf(PI, 0.0, t)
			sky_pts.append(Vector2(arc_cx + cos(ang) * rx, arc_cy - sin(ang) * ry))
		var sky_col: Color = _sky_color_for_hour(hour_of_day)
		draw_colored_polygon(sky_pts, sky_col)

		# Subtle horizon glow strip along the bottom of the sky dome
		var horizon_col: Color = sky_col.lightened(0.22)
		horizon_col.a = 0.45
		draw_line(Vector2(arc_cx - rx + 2.0, arc_cy - 1.0), Vector2(arc_cx + rx - 2.0, arc_cy - 1.0), horizon_col, 3.0, true)

		# Night stars when dark
		var is_day: bool = hour_of_day >= 6.0 and hour_of_day < 18.0
		if not is_day or hour_of_day < 7.0 or hour_of_day > 17.5:
			var star_alpha: float = 0.78 if not is_day else 0.30
			var star_col: Color = Color(0.95, 0.94, 0.84, star_alpha)
			var stars: Array[Vector2] = [
				Vector2(-28.0, -11.0), Vector2(-12.0, -18.0), Vector2(6.0, -20.0),
				Vector2(24.0, -13.0), Vector2(-36.0, -5.0), Vector2(34.0, -6.0),
			]
			for st: Vector2 in stars:
				draw_circle(Vector2(arc_cx + st.x, arc_cy + st.y), 1.1, star_col)

		# Moving glowing Sun (6h..18h) or silver Crescent Moon (18h..6h)
		var orb_t: float = 0.0
		if is_day:
			orb_t = clampf((hour_of_day - 6.0) / 12.0, 0.0, 1.0)
		else:
			var night_h: float = (hour_of_day - 18.0) if hour_of_day >= 18.0 else (hour_of_day + 6.0)
			orb_t = clampf(night_h / 12.0, 0.0, 1.0)
		var orb_ang: float = lerpf(PI * 0.90, PI * 0.10, orb_t)
		var orb_pos: Vector2 = Vector2(arc_cx + cos(orb_ang) * (rx * 0.76), arc_cy - sin(orb_ang) * (ry * 0.76))

		if is_day:
			draw_circle(orb_pos, 8.5, Color(1.0, 0.84, 0.42, 0.24))
			draw_circle(orb_pos, 5.2, Color(1.0, 0.88, 0.46, 0.98))
			draw_circle(orb_pos, 3.4, Color(1.0, 0.96, 0.76, 1.0))
		else:
			draw_circle(orb_pos, 7.5, Color(0.76, 0.84, 0.98, 0.20))
			draw_circle(orb_pos, 4.6, Color(0.88, 0.92, 0.98, 0.96))
			draw_circle(orb_pos + Vector2(2.2, -1.0), 3.7, sky_col)

		# Forged dark-iron & antique-brass astrolabe bezel rim around sky arch + sun-hour ticks
		var arc_rim: PackedVector2Array = sky_pts.duplicate()
		arc_rim.append(sky_pts[0])
		draw_polyline(arc_rim, PaintedPanelStyle.INK, 4.4, true)
		draw_polyline(arc_rim, Color(0.30, 0.24, 0.17, 0.98), 2.8, true)
		draw_polyline(arc_rim, UITheme.GOLD.darkened(0.05), 1.4, true)

		# Etched astrolabe hour tick marks along the arch bezel
		for k: int in range(1, 6):
			var tick_ang: float = lerpf(PI * 0.88, PI * 0.12, float(k) / 6.0)
			var p_in: Vector2 = Vector2(arc_cx + cos(tick_ang) * (rx - 1.5), arc_cy - sin(tick_ang) * (ry - 1.0))
			var p_out: Vector2 = Vector2(arc_cx + cos(tick_ang) * (rx + 4.0), arc_cy - sin(tick_ang) * (ry + 3.0))
			draw_line(p_in, p_out, PaintedPanelStyle.INK, 2.4, true)
			draw_line(p_in, p_out, UITheme.GOLD, 1.1, true)

		# 4. Thick hand-inked wrought-iron & tarnished-brass outer contour
		var full_rim: PackedVector2Array = body_pts.duplicate()
		full_rim.append(body_pts[0])
		draw_polyline(full_rim, PaintedPanelStyle.INK, 4.0, true)

		var top_contour: PackedVector2Array = PackedVector2Array([
			Vector2(1.5, wing_y + 6.0),
			Vector2(chamfer_x, wing_y + 1.0),
			Vector2(cx - 64.0, wing_y + 1.0),
			Vector2(cx - 46.0, 13.0),
			Vector2(cx - 22.0, arch_top + 1.0),
			Vector2(cx + 22.0, arch_top + 1.0),
			Vector2(cx + 46.0, 13.0),
			Vector2(cx + 64.0, wing_y + 1.0),
			Vector2(w - chamfer_x, wing_y + 1.0),
			Vector2(w - 1.5, wing_y + 6.0),
		])
		draw_polyline(top_contour, Color(0.28, 0.23, 0.17, 0.96), 2.8, true)
		draw_polyline(top_contour, UITheme.GOLD, 1.6, true)
		draw_line(Vector2(10.0, base_y - 1.0), Vector2(w - 10.0, base_y - 1.0), Color(0.46, 0.36, 0.22, 0.78), 1.4, true)

		# 5. Forged antique-brass rivets anchoring the iron shoulders & arch flanks
		_draw_rivet(Vector2(chamfer_x + 4.0, wing_y + 8.0))
		_draw_rivet(Vector2(w - chamfer_x - 4.0, wing_y + 8.0))
		_draw_rivet(Vector2(cx - 60.0, wing_y + 5.0))
		_draw_rivet(Vector2(cx + 60.0, wing_y + 5.0))
		_draw_rivet(Vector2(cx, arch_top + 3.0))
