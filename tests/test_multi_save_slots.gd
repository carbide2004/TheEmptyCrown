extends SceneTree
## Automated test suite for the Bannerlord-styled 6-Slot Multi-Save System
## (autosave + slot_1..slot_5), metadata peeking, legacy fallback, most-recent selection,
## slot deletion, CampaignSaveLoadModal UI, and MainMenuView/CampaignHUD wiring.

var _passed: int = 0
var _failed: int = 0
var _ran: bool = false


func _process(_delta: float) -> bool:
	if _ran:
		return false
	_ran = true
	print("=== Calardia 6-Slot Multi-Save System Test Suite ===")
	_run_all()
	print("\nSUMMARY: %d / %d PASSED (%d FAILED)" % [_passed, _passed + _failed, _failed])
	GameSession.clear_all()
	quit(0 if _failed == 0 else 1)
	return true


func _check(name: String, cond: bool, msg: String = "") -> void:
	if cond:
		_passed += 1
		print("[PASS] %s" % name)
	else:
		_failed += 1
		printerr("[FAIL] %s -- %s" % [name, msg])


func _clean_all_slots() -> void:
	for sid: String in CampaignSaveStore.ALL_FORMAL_SLOT_IDS:
		CampaignSaveStore.delete_slot(sid)
	CampaignSaveStore.delete_slot("tutorial")


func _run_all() -> void:
	var reg: DataRegistry = DataRegistry.new()
	reg.load_all()
	_clean_all_slots()

	# 1. Slot paths & titles
	var seen_paths: Dictionary = {}
	var all_distinct: bool = true
	for sid: String in CampaignSaveStore.ALL_FORMAL_SLOT_IDS:
		var p: String = CampaignSaveStore.get_slot_path(sid)
		if seen_paths.has(p):
			all_distinct = false
		seen_paths[p] = true
	_check(
		"Slot paths: autosave == DEFAULT_SAVE_PATH, slot_1..slot_5 distinct, tutorial isolated",
		CampaignSaveStore.get_slot_path("autosave") == CampaignSaveStore.DEFAULT_SAVE_PATH
		and CampaignSaveStore.get_slot_path("tutorial") == CampaignSaveStore.TUTORIAL_SAVE_PATH
		and CampaignSaveStore.get_slot_path("slot_1") == "user://empty_crown_save_slot_1.json"
		and CampaignSaveStore.get_slot_path("slot_5") == "user://empty_crown_save_slot_5.json"
		and all_distinct
		and seen_paths.size() == 6,
		"distinct=%s count=%d" % [str(all_distinct), seen_paths.size()]
	)
	_check(
		"Slot titles: autosave and slot_1..slot_5 localized titles",
		CampaignSaveStore.get_slot_title_zh("autosave") == "自动 / 快速存档 (F5)"
		and CampaignSaveStore.get_slot_title_zh("slot_1") == "手动存档槽 1"
		and CampaignSaveStore.get_slot_title_zh("slot_5") == "手动存档槽 5",
		"auto=%s s1=%s s5=%s" % [
			CampaignSaveStore.get_slot_title_zh("autosave"),
			CampaignSaveStore.get_slot_title_zh("slot_1"),
			CampaignSaveStore.get_slot_title_zh("slot_5"),
		]
	)
	_check(
		"Empty workspace reports has_any_formal_save() == false and empty most_recent",
		(not CampaignSaveStore.has_any_formal_save()) and CampaignSaveStore.find_most_recent_slot(reg).is_empty()
	)

	# 2. Save distinct campaigns into autosave, slot_1 (twice for .bak), and slot_3
	var cw_auto: CampaignWorld = CampaignWorld.new()
	cw_auto.start_new_campaign("aurelia", "金狮自动团", 10101, reg, "#9E2A2B")
	cw_auto.player.gold = 1200
	cw_auto.campaign_hours = 24.0 * 2.0 + 10.0 # Day 3
	var res_auto: Dictionary = CampaignSaveStore.save_world_to_slot(cw_auto, "autosave", "自动档备注")

	var cw_s1: CampaignWorld = CampaignWorld.new()
	cw_s1.start_new_campaign("valgard", "北境铁卫团", 20202, reg, "#3B6E8C")
	cw_s1.player.gold = 3000
	var res_s1_a: Dictionary = CampaignSaveStore.save_world_to_slot(cw_s1, "slot_1", "初版")
	cw_s1.player.gold = 3450
	cw_s1.campaign_hours = 24.0 * 6.0 + 9.0 # Day 7
	var res_s1_b: Dictionary = CampaignSaveStore.save_world_to_slot(cw_s1, "slot_1", "攻打霜原前")

	var cw_s3: CampaignWorld = CampaignWorld.new()
	cw_s3.start_new_campaign("solari", "沙海金鹰团", 30303, reg, "#C97A2B")
	cw_s3.player.gold = 8888
	cw_s3.player.renown = 245
	cw_s3.campaign_hours = 24.0 * 14.0 + 12.0 # Day 15
	var res_s3: Dictionary = CampaignSaveStore.save_world_to_slot(cw_s3, "slot_3", "自立称王前")

	_check(
		"Saving into autosave, slot_1 (with .bak rotation), and slot_3 succeeds",
		bool(res_auto.get("ok", false))
		and bool(res_s1_a.get("ok", false))
		and bool(res_s1_b.get("ok", false))
		and bool(res_s1_b.get("backup_created", false))
		and bool(res_s3.get("ok", false))
		and CampaignSaveStore.has_any_formal_save()
	)

	# 3. Verify list_formal_slots returns exact metadata & empty flags
	var slots: Array[Dictionary] = CampaignSaveStore.list_formal_slots(reg)
	var by_id: Dictionary = {}
	for s: Dictionary in slots:
		by_id[String(s["slot_id"])] = s

	var info_auto: Dictionary = by_id.get("autosave", {}) as Dictionary
	var info_s1: Dictionary = by_id.get("slot_1", {}) as Dictionary
	var info_s2: Dictionary = by_id.get("slot_2", {}) as Dictionary
	var info_s3: Dictionary = by_id.get("slot_3", {}) as Dictionary
	var info_s4: Dictionary = by_id.get("slot_4", {}) as Dictionary
	var info_s5: Dictionary = by_id.get("slot_5", {}) as Dictionary

	_check(
		"list_formal_slots returns all 6 slots with accurate occupied/empty flags",
		slots.size() == 6
		and bool(info_auto.get("exists", false))
		and bool(info_s1.get("exists", false))
		and (not bool(info_s2.get("exists", false)))
		and bool(info_s3.get("exists", false))
		and (not bool(info_s4.get("exists", false)))
		and (not bool(info_s5.get("exists", false)))
	)
	_check(
		"Occupied slot metadata matches saved warband name, gold, color, day, renown, and custom note",
		String(info_auto.get("warband_name", "")) == "金狮自动团"
		and int(info_auto.get("gold", 0)) == 1200
		and int(info_auto.get("day", 0)) == 3
		and String(info_auto.get("note_zh", "")) == "自动档备注"
		and String(info_s1.get("warband_name", "")) == "北境铁卫团"
		and int(info_s1.get("gold", 0)) == 3450
		and bool(info_s1.get("has_backup", false))
		and String(info_s1.get("note_zh", "")) == "攻打霜原前"
		and String(info_s3.get("warband_name", "")) == "沙海金鹰团"
		and int(info_s3.get("gold", 0)) == 8888
		and int(info_s3.get("renown", 0)) == 245
		and int(info_s3.get("day", 0)) == 15
		and String(info_s3.get("color_hex", "")) == "#C97A2B"
		and String(info_s3.get("note_zh", "")) == "自立称王前"
		and int(info_s3.get("party_limit", 0)) > 0
		and not String(info_s3.get("saved_at_text", "")).is_empty(),
		"s3=%s" % str(info_s3)
	)

	# 4. Legacy save fallback (without save_meta)
	var legacy_payload: Dictionary = CampaignSaveStore.serialize_world(cw_s1)
	legacy_payload.erase("save_meta")
	var leg_write: Dictionary = CampaignSaveStore.write_json_atomic(CampaignSaveStore.get_slot_path("slot_2"), legacy_payload)
	var info_leg: Dictionary = CampaignSaveStore.peek_slot_info("slot_2", reg)
	_check(
		"Legacy save without save_meta peeks warband_name, gold, day, troops, and standing_zh gracefully",
		bool(leg_write.get("ok", false))
		and bool(info_leg.get("exists", false))
		and String(info_leg.get("warband_name", "")) == "北境铁卫团"
		and int(info_leg.get("gold", 0)) == 3450
		and int(info_leg.get("day", 0)) == 7
		and int(info_leg.get("troops", 0)) > 0
		and not String(info_leg.get("standing_zh", "")).is_empty(),
		"legacy=%s" % str(info_leg)
	)
	CampaignSaveStore.delete_slot("slot_2")

	# 5. Load back from slot_3 without touching autosave or slot_1
	var loaded_s3: CampaignWorld = CampaignWorld.new()
	var load_ok: bool = loaded_s3.load_from_file(CampaignSaveStore.get_slot_path("slot_3"), reg)
	var recheck_auto: Dictionary = CampaignSaveStore.peek_slot_info("autosave", reg)
	var recheck_s1: Dictionary = CampaignSaveStore.peek_slot_info("slot_1", reg)
	_check(
		"Loading slot_3 restores exact warband state without disturbing autosave or slot_1",
		load_ok
		and loaded_s3.player != null
		and loaded_s3.player.name_zh == "沙海金鹰团"
		and loaded_s3.player.gold == 8888
		and loaded_s3.player.faction_id == "solari"
		and loaded_s3.player.color_hex == "#C97A2B"
		and int(recheck_auto.get("gold", 0)) == 1200
		and int(recheck_s1.get("gold", 0)) == 3450
	)

	# 6. find_most_recent_slot selects highest saved_at_unix
	var s3_path: String = CampaignSaveStore.get_slot_path("slot_3")
	var s3_raw: Dictionary = CampaignSaveStore._read_json_dict(s3_path)
	var s3_meta: Dictionary = s3_raw.get("save_meta", {}) as Dictionary
	s3_meta["saved_at_unix"] = int(Time.get_unix_time_from_system()) + 120
	s3_raw["save_meta"] = s3_meta
	CampaignSaveStore.write_json_atomic(s3_path, s3_raw)
	var most_recent: Dictionary = CampaignSaveStore.find_most_recent_slot(reg)
	_check(
		"find_most_recent_slot picks the latest saved slot (slot_3)",
		String(most_recent.get("slot_id", "")) == "slot_3"
		and String(most_recent.get("warband_name", "")) == "沙海金鹰团",
		"picked=%s" % String(most_recent.get("slot_id", ""))
	)

	# 7. delete_slot("slot_1") removes .json and .bak without disturbing other slots
	var s1_path: String = CampaignSaveStore.get_slot_path("slot_1")
	var s1_bak: String = CampaignSaveStore.get_backup_path(s1_path)
	var had_s1_bak: bool = FileAccess.file_exists(s1_bak)
	var del_ok: bool = CampaignSaveStore.delete_slot("slot_1")
	_check(
		"delete_slot('slot_1') removes main .json and .bak without affecting autosave or slot_3",
		had_s1_bak
		and del_ok
		and (not FileAccess.file_exists(s1_path))
		and (not FileAccess.file_exists(s1_bak))
		and (not bool(CampaignSaveStore.peek_slot_info("slot_1", reg).get("exists", false)))
		and bool(CampaignSaveStore.peek_slot_info("autosave", reg).get("exists", false))
		and bool(CampaignSaveStore.peek_slot_info("slot_3", reg).get("exists", false))
	)

	# 8. CampaignSaveLoadModal instantiates & refreshes cleanly in both modes
	var modal: CampaignSaveLoadModal = CampaignSaveLoadModal.new()
	root.add_child(modal)

	var save_sig_slot: Array[String] = []
	var load_sig_slot: Array[String] = []
	modal.save_slot_requested.connect(func(sid: String, note: String) -> void:
		save_sig_slot.append("%s|%s" % [sid, note])
	)
	modal.load_slot_requested.connect(func(sid: String) -> void:
		load_sig_slot.append(sid)
	)

	modal.open_modal(CampaignSaveLoadModal.MODE_LOAD_ONLY, reg)
	var load_only_ok: bool = (
		modal.visible
		and (not modal._note_bar.visible)
		and modal._slots_vbox.get_child_count() == 6
		and modal.get_slot_snapshots().size() == 6
	)
	# 1-click load in MODE_LOAD_ONLY
	modal._on_load_pressed("slot_3", "手动存档槽 3")
	var load_one_click_ok: bool = (load_sig_slot.size() == 1 and load_sig_slot[0] == "slot_3")

	modal.open_modal(CampaignSaveLoadModal.MODE_SAVE_LOAD, reg, loaded_s3)
	modal._input_note.text = "测试备注"
	var save_load_ok: bool = (
		modal.visible
		and modal._note_bar.visible
		and modal._slots_vbox.get_child_count() == 6
	)
	# 2-click overwrite confirm on occupied slot_3
	modal._on_save_occupied_pressed("slot_3", "手动存档槽 3")
	var armed_first_click: bool = save_sig_slot.is_empty() and modal._armed_action == "save" and modal._armed_slot_id == "slot_3"
	modal._on_save_occupied_pressed("slot_3", "手动存档槽 3")
	var confirmed_second_click: bool = save_sig_slot.size() == 1 and save_sig_slot[0] == "slot_3|测试备注"
	modal.close_modal()
	_check(
		"CampaignSaveLoadModal works in both MODE_LOAD_ONLY and MODE_SAVE_LOAD with 1-click/2-click guards",
		load_only_ok and load_one_click_ok and save_load_ok and armed_first_click and confirmed_second_click and (not modal.visible),
		"lo=%s l1=%s sl=%s arm=%s conf=%s" % [
			str(load_only_ok), str(load_one_click_ok), str(save_load_ok),
			str(armed_first_click), str(confirmed_second_click),
		]
	)
	modal.queue_free()

	# 9. MainMenuView shows Continue (most recent slot_3) and enabled Load Archive button (2 saves)
	var mm_packed: PackedScene = load("res://scenes/main_menu.tscn") as PackedScene
	var mm: MainMenuView = mm_packed.instantiate() as MainMenuView
	root.add_child(mm)
	var cont_sub: String = (mm._btn_continue.get_meta("nav_subtitle") as Label).text
	var load_sub: String = (mm._btn_load_save.get_meta("nav_subtitle") as Label).text
	mm._open_load_save_modal()
	var mm_modal_open: bool = mm._save_load_modal != null and mm._save_load_modal.visible and (not mm._menu_card.visible)
	var k_esc: InputEventKey = InputEventKey.new()
	k_esc.keycode = KEY_ESCAPE
	k_esc.pressed = true
	mm._unhandled_input(k_esc)
	var mm_modal_esc_closed: bool = (not mm._save_load_modal.visible) and mm._menu_card.visible
	_check(
		"MainMenuView wires Continue (latest slot_3) and Load Archive modal with Esc close",
		(not mm._btn_continue.disabled)
		and cont_sub.contains("沙海金鹰团")
		and (not mm._btn_load_save.disabled)
		and load_sub.contains("2 份")
		and mm_modal_open
		and mm_modal_esc_closed,
		"cont=%s load=%s open=%s esc=%s" % [cont_sub, load_sub, str(mm_modal_open), str(mm_modal_esc_closed)]
	)
	mm.queue_free()

	_clean_all_slots()
