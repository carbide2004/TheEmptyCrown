extends SceneTree
## Headless unit & integration tests for the Contextual Hints system (Stage 1).
## Covers all 12 test suites specified in docs/plans/contextual_hints_plan.md §10.

var _passed: int = 0
var _failed: int = 0
var _errors: Array[String] = []
var _ran: bool = false


func _process(_delta: float) -> bool:
	if _ran:
		return false
	_ran = true
	print("=== Calardia Contextual Hints Test ===")
	_test_01_data_validation()
	_test_02_once_dedup_and_dismiss()
	_test_03_throttling_and_new_day()
	_test_04_priority_ordering()
	_test_05_still_valid_recheck()
	_test_06_context_filtering()
	_test_07_mute_toggle_and_reset()
	_test_08_prefs_persistence_and_corrupt_fallback()
	_test_09_tutorial_suppression_and_demotion()
	_test_10_tutorial_campaign_skip()
	_test_11_state_evaluators()
	_test_12_speed_tooltip_formatter()
	_test_13_repeatable_cooldown_and_save_roundtrip()
	_test_14_hint_card_ui_smoke()

	print("SUMMARY: %d passed, %d failed" % [_passed, _failed])
	if _failed > 0:
		for e: String in _errors:
			printerr("  FAIL: %s" % e)
		quit(1)
	else:
		quit(0)
	return true


func _expect(cond: bool, msg: String) -> void:
	if cond:
		_passed += 1
	else:
		_failed += 1
		_errors.append(msg)


func _make_world(tutorial_campaign: bool = false) -> CampaignWorld:
	var cw: CampaignWorld = CampaignWorld.new()
	var ok: bool = cw.start_tutorial_campaign() if tutorial_campaign else cw.start_new_campaign("aurelia", "测试佣兵团", 12345)
	_expect(ok, "CampaignWorld failed to start")
	return cw


func _strip_placeholders(text: String) -> String:
	var rx: RegEx = RegEx.new()
	rx.compile("\\{[^}]+\\}")
	return rx.sub(text, "", true)


func _test_01_data_validation() -> void:
	var reg: DataRegistry = DataRegistry.new()
	_expect(reg.load_all(), "T01: DataRegistry.load_all() failed")
	var hints_root: Dictionary = reg.hints_data
	_expect(not hints_root.is_empty(), "T01: DataRegistry.hints_data must not be empty")
	_expect(int(hints_root.get("schema_version", 0)) == 1, "T01: schema_version must be 1")

	var enc_root: Dictionary = DataRegistry._load_json_dict("res://data/encyclopedia.json")
	var valid_concepts: Dictionary = {}
	for c_var: Variant in (enc_root.get("concepts", []) as Array):
		if c_var is Dictionary:
			valid_concepts["concept:" + String((c_var as Dictionary).get("id", ""))] = true

	var supported_triggers: Array[String] = CampaignHints.get_supported_triggers()
	var raw_hints: Array = hints_root.get("hints", []) as Array
	_expect(raw_hints.size() == 27, "T01: Expected 27 hints in data/hints.json, got %d" % raw_hints.size())

	var seen_ids: Dictionary = {}
	for h_var: Variant in raw_hints:
		var h: Dictionary = h_var as Dictionary
		var hid: String = String(h.get("id", ""))
		_expect(not hid.is_empty() and not seen_ids.has(hid), "T01: Duplicate or empty hint id '%s'" % hid)
		seen_ids[hid] = true

		var grp: String = String(h.get("group", ""))
		_expect(not grp.is_empty(), "T01: Hint '%s' has empty group" % hid)

		var trig: String = String(h.get("trigger", ""))
		_expect(supported_triggers.has(trig), "T01: Hint '%s' has unimplemented trigger '%s'" % [hid, trig])

		var concept: String = String(h.get("concept", ""))
		if not concept.is_empty():
			_expect(valid_concepts.has(concept), "T01: Hint '%s' concept '%s' missing in encyclopedia.json" % [hid, concept])
		else:
			_expect(hid == "save_reminder", "T01: Non-P2-save hint '%s' must have a valid encyclopedia concept" % hid)

		var act: Dictionary = h.get("action", {}) as Dictionary
		var act_type: String = String(act.get("type", ""))
		_expect(CampaignHints.VALID_ACTION_TYPES.has(act_type), "T01: Hint '%s' invalid action.type '%s'" % [hid, act_type])

		var text_zh: String = String(h.get("text_zh", ""))
		var stripped: String = _strip_placeholders(text_zh)
		_expect(stripped.length() > 0 and stripped.length() <= 70, "T01: Hint '%s' text length without placeholders=%d (must be 1..70)" % [hid, stripped.length()])
		_expect(text_zh.find("你应该") == -1 and text_zh.find("建议你") == -1, "T01: Hint '%s' violates §11 copy style" % hid)


func _test_02_once_dedup_and_dismiss() -> void:
	var cw: CampaignWorld = _make_world()
	cw.player.add_prisoners("outlaw_looter", 4, 20)
	cw.hints.notify("prisoners_gained", {"count": 4, "value": 140}, cw)
	cw.hints.notify("prisoners_gained", {"count": 4, "value": 140}, cw)
	_expect(cw.hints.get_queue_size() == 1, "T02: Same event notified twice must only enqueue once (got %d)" % cw.hints.get_queue_size())

	var shown: Dictionary = cw.hints.pop_ready(100000, "map", cw)
	_expect(String(shown.get("id", "")) == "prisoners_first", "T02: Expected prisoners_first to pop")
	_expect(String(shown.get("text_zh", "")).find("4 名俘虏") != -1 and String(shown.get("text_zh", "")).find("140 第纳尔") != -1, "T02: Placeholders must be filled")
	_expect(not cw.hints.seen.has("prisoners_first"), "T02: Popping alone must not mark seen before dismiss")

	cw.hints.dismiss("prisoners_first", cw.get_current_day())
	_expect(cw.hints.seen.has("prisoners_first"), "T02: Dismiss must mark once hint as seen")

	cw.hints.notify("prisoners_gained", {"count": 6, "value": 210}, cw)
	_expect(cw.hints.get_queue_size() == 0, "T02: Once hint must not re-enqueue after dismiss")


func _test_03_throttling_and_new_day() -> void:
	var cw: CampaignWorld = _make_world()
	cw.hints.notify("quest_accepted", {"title": "测试任务", "days": 10}, cw)
	cw.hints.notify("companion_hired", {"name": "巴雷特"}, cw)
	cw.hints.notify("lord_dialogue_opened", {"lord": "奥德里克王"}, cw)
	cw.hints.notify("fief_granted", {"settlement": "橡木堡"}, cw)

	var h1: Dictionary = cw.hints.pop_ready(100000, "map", cw)
	_expect(not h1.is_empty(), "T03: First pop must succeed")
	# Within 40s global cooldown -> must return empty
	var h_cd: Dictionary = cw.hints.pop_ready(120000, "map", cw)
	_expect(h_cd.is_empty(), "T03: Pop within global cooldown must return empty")

	var h2: Dictionary = cw.hints.pop_ready(145000, "map", cw)
	var h3: Dictionary = cw.hints.pop_ready(190000, "map", cw)
	_expect(not h2.is_empty() and not h3.is_empty(), "T03: 2nd and 3rd pops after cooldown must succeed")

	# 4th pop on same day exceeds max_per_game_day (3)
	var h4_blocked: Dictionary = cw.hints.pop_ready(240000, "map", cw)
	_expect(h4_blocked.is_empty(), "T03: 4th pop on same day must be blocked by max_per_game_day")

	cw.hints.on_new_day()
	var h4_ok: Dictionary = cw.hints.pop_ready(240000, "map", cw)
	_expect(not h4_ok.is_empty(), "T03: Pop must resume after on_new_day()")


func _test_04_priority_ordering() -> void:
	var cw: CampaignWorld = _make_world()
	cw.player.add_prisoners("outlaw_looter", 3, 20)
	# Enqueue lower priority first, higher priority second
	cw.hints.notify("companion_hired", {"name": "伊琳娜"}, cw) # priority 52
	cw.hints.notify("prisoners_gained", {"count": 3, "value": 105}, cw) # priority 90

	var first: Dictionary = cw.hints.pop_ready(100000, "map", cw)
	_expect(String(first.get("id", "")) == "prisoners_first", "T04: Higher priority hint must pop first (got %s)" % String(first.get("id", "")))
	var second: Dictionary = cw.hints.pop_ready(150000, "map", cw)
	_expect(String(second.get("id", "")) == "companion_first", "T04: Lower priority hint must pop second")


func _test_05_still_valid_recheck() -> void:
	var cw: CampaignWorld = _make_world()
	cw.campaign_hours = 30.0 # Day 2 so state hints are active
	cw.player.add_prisoners("outlaw_looter", 15, 20) # >= 70% capacity & high penalty
	cw.hints.evaluate_state(cw)
	_expect(cw.hints.is_queued("prisoners_heavy"), "T05: prisoners_heavy should be queued when holding 15 prisoners")

	# Player ransoms/releases all prisoners before card pops
	cw.player.prisoners.clear()
	var popped: Dictionary = cw.hints.pop_ready(100000, "map", cw)
	_expect(String(popped.get("id", "")) != "prisoners_heavy", "T05: prisoners_heavy must be discarded when prisoners are cleared")
	_expect(not cw.hints.is_queued("prisoners_heavy"), "T05: Discarded hint must be removed from queue")


func _test_06_context_filtering() -> void:
	var cw: CampaignWorld = _make_world()
	cw.hints.notify_ui("settlement_village", {"n": 8}, cw) # context = "settlement"
	_expect(cw.hints.is_queued("village_recruit"), "T06: village_recruit should enqueue")

	var map_pop: Dictionary = cw.hints.pop_ready(100000, "map", cw)
	_expect(map_pop.is_empty(), "T06: settlement hint must not pop in map context")
	_expect(cw.hints.is_queued("village_recruit"), "T06: settlement hint must remain queued after map check")

	var set_pop: Dictionary = cw.hints.pop_ready(100000, "settlement", cw)
	_expect(String(set_pop.get("id", "")) == "village_recruit", "T06: settlement hint must pop in settlement context")


func _test_07_mute_toggle_and_reset() -> void:
	var cw: CampaignWorld = _make_world()
	cw.player.add_prisoners("outlaw_looter", 15, 20)
	cw.hints.mute("prisoners")
	cw.hints.notify("prisoners_gained", {"count": 15, "value": 525}, cw)
	cw.campaign_hours = 30.0
	cw.hints.evaluate_state(cw)
	_expect(not cw.hints.is_queued("prisoners_first") and not cw.hints.is_queued("prisoners_heavy"), "T07: Muted group hints must not enqueue")

	# Disable completely
	cw.hints.enabled = false
	cw.hints.notify("companion_hired", {"name": "巴雷特"}, cw)
	_expect(not cw.hints.is_queued("companion_first"), "T07: Disabled hints must not enqueue")

	# Reset restores muted groups & seen
	cw.hints.enabled = true
	cw.hints.reset_all()
	cw.hints.notify("prisoners_gained", {"count": 15, "value": 525}, cw)
	var popped: Dictionary = cw.hints.pop_ready(100000, "map", cw)
	_expect(String(popped.get("id", "")) == "prisoners_first", "T07: reset_all must restore muted/seen hints")


func _test_08_prefs_persistence_and_corrupt_fallback() -> void:
	var tmp_path: String = "user://test_hint_prefs_%d.json" % Time.get_ticks_usec()
	var payload: Dictionary = {
		"enabled": false,
		"seen": {"prisoners_first": 3, "village_recruit": true},
		"muted_groups": {"tips": true},
	}
	_expect(HintPrefsStore.save_prefs(payload, tmp_path), "T08: save_prefs must succeed")
	var loaded: Dictionary = HintPrefsStore.load_prefs(tmp_path)
	_expect(bool(loaded.get("enabled", true)) == false, "T08: loaded enabled mismatch")
	var lseen: Dictionary = loaded.get("seen", {}) as Dictionary
	_expect(int(lseen.get("prisoners_first", 0)) == 3 and bool(lseen.get("village_recruit", false)) == true, "T08: loaded seen mismatch")
	var lmuted: Dictionary = loaded.get("muted_groups", {}) as Dictionary
	_expect(bool(lmuted.get("tips", false)) == true, "T08: loaded muted_groups mismatch")

	# Corrupt JSON fallback
	var cf: FileAccess = FileAccess.open(tmp_path, FileAccess.WRITE)
	_expect(cf != null, "T08: failed to open temp path to write corrupt JSON")
	if cf != null:
		cf.store_string("{not valid json ::::")
		cf.close()
	var fallback: Dictionary = HintPrefsStore.load_prefs(tmp_path)
	_expect(bool(fallback.get("enabled", false)) == true, "T08: corrupt JSON must fall back to enabled=true")
	_expect((fallback.get("seen", {}) as Dictionary).is_empty(), "T08: corrupt JSON must fall back to empty seen")
	_expect((fallback.get("muted_groups", {}) as Dictionary).is_empty(), "T08: corrupt JSON must fall back to empty muted_groups")

	# Cleanup temp file
	var abs_p: String = ProjectSettings.globalize_path(tmp_path)
	if FileAccess.file_exists(abs_p):
		DirAccess.remove_absolute(abs_p)


func _test_09_tutorial_suppression_and_demotion() -> void:
	var cw: CampaignWorld = _make_world()
	cw.hints.notify("companion_hired", {"name": "梅里克"}, cw)
	# Active tutorial blocks pop_ready
	var blocked: Dictionary = cw.hints.pop_ready(100000, "map", cw, true)
	_expect(blocked.is_empty(), "T09: Active tutorial must block pop_ready")

	# Completing camp_settlement suppresses village_recruit / tavern_first / market_first
	cw.hints.sync_tutorial_steps({"camp_settlement": true, "camp_party": true})
	_expect(cw.hints.seen.has("village_recruit"), "T09: camp_settlement must mark village_recruit seen")
	_expect(cw.hints.seen.has("tavern_first"), "T09: camp_settlement must mark tavern_first seen")
	_expect(cw.hints.seen.has("market_first"), "T09: camp_settlement must mark market_first seen")
	cw.hints.notify_ui("settlement_village", {"n": 6}, cw)
	_expect(not cw.hints.is_queued("village_recruit"), "T09: Suppressed village_recruit must not enqueue")

	# Completing camp_party demotes upgrade_ready to priority 20 (below companion_first=52)
	cw.campaign_hours = 30.0
	if not cw.player.troops.is_empty():
		var uid: String = String(cw.player.troops[0]["unit_id"])
		cw.player.add_xp(uid, 5000, cw.registry, cw.rules)
		cw.player.gold = 5000
	cw.hints.evaluate_state(cw)
	_expect(cw.hints.is_queued("upgrade_ready"), "T09: upgrade_ready should still enqueue after camp_party")
	var first_out: Dictionary = cw.hints.pop_ready(100000, "map", cw, false)
	_expect(String(first_out.get("id", "")) == "companion_first", "T09: Demoted upgrade_ready (20) must yield to companion_first (52), got %s" % String(first_out.get("id", "")))


func _test_10_tutorial_campaign_skip() -> void:
	var cw: CampaignWorld = _make_world(true)
	_expect(cw.is_tutorial_campaign, "T10: World must be tutorial campaign")
	cw.campaign_hours = 30.0
	cw.player.renown = 120
	cw.hints.evaluate_state(cw)
	cw.hints.notify("faction_war_involving_player", {"kingdom": "奥瑞恩", "enemy": "霜原"}, cw)
	cw.hints.notify("fief_granted", {"settlement": "金狮村"}, cw)
	cw.hints.notify("siege_available", {"settlement": "铁炉堡"}, cw)

	_expect(not cw.hints.is_queued("renown_contract"), "T10: renown_contract must skip in tutorial campaign")
	_expect(not cw.hints.is_queued("war_involved"), "T10: war_involved must skip in tutorial campaign")
	_expect(not cw.hints.is_queued("fief_first"), "T10: fief_first must skip in tutorial campaign")
	_expect(not cw.hints.is_queued("siege_first"), "T10: siege_first must skip in tutorial campaign")
	_expect(not cw.hints.seen.has("renown_contract") and not cw.hints.seen.has("war_involved") and not cw.hints.seen.has("fief_first"), "T10: Skipped tutorial-campaign hints must NOT be marked seen")


func _test_11_state_evaluators() -> void:
	# 11a. Day 1 respects min_day_for_state_hints = 1
	var cw_d1: CampaignWorld = _make_world()
	cw_d1.player.morale = 25.0
	cw_d1.hints.evaluate_state(cw_d1)
	_expect(not cw_d1.hints.is_queued("morale_low"), "T11a: State hints must not trigger on Day 1")

	# 11b. Food low (< 2 days, > 0 rations)
	var cw_food: CampaignWorld = _make_world()
	cw_food.campaign_hours = 30.0 # Day 2
	cw_food.player.inventory.clear()
	cw_food.player.food_partial_rations.clear()
	var daily_need: float = cw_food.player.get_daily_food_need(cw_food.rules, cw_food.get_player_modifiers(), false)
	cw_food.player.add_food_rations("grain", daily_need * 1.1, cw_food.item_catalog)
	cw_food.hints.evaluate_state(cw_food)
	var food_h: Dictionary = cw_food.hints.pop_ready(100000, "map", cw_food)
	_expect(String(food_h.get("id", "")) == "food_low", "T11b: Expected food_low, got %s" % String(food_h.get("id", "")))
	_expect(bool(food_h.get("pause", false)) == true, "T11b: food_low must have pause=true")
	_expect(String(food_h.get("text_zh", "")).find("1.1 天") != -1, "T11b: food_low text must include accurate days: %s" % String(food_h.get("text_zh", "")))

	# 11c. Overweight & speed_slow
	var cw_ow: CampaignWorld = _make_world()
	cw_ow.campaign_hours = 30.0
	cw_ow.player.add_item("grain", 120)
	cw_ow.hints.evaluate_state(cw_ow)
	_expect(cw_ow.hints.is_queued("overweight"), "T11c: overweight should queue when carrying heavy cargo")
	_expect(cw_ow.hints.is_queued("speed_slow"), "T11c: speed_slow should queue when severely slowed by overweight")

	# 11d. Prisoners heavy
	var cw_pr: CampaignWorld = _make_world()
	cw_pr.campaign_hours = 30.0
	cw_pr.player.add_prisoners("outlaw_looter", 14, 20)
	cw_pr.hints.evaluate_state(cw_pr)
	_expect(cw_pr.hints.is_queued("prisoners_heavy"), "T11d: prisoners_heavy should queue when prisoners >= 70% cap")

	# 11e. Morale low
	var cw_mo: CampaignWorld = _make_world()
	cw_mo.campaign_hours = 30.0
	cw_mo.player.morale = 32.0
	cw_mo.hints.evaluate_state(cw_mo)
	var mo_h: Dictionary = cw_mo.hints.pop_ready(100000, "map", cw_mo)
	_expect(String(mo_h.get("id", "")) == "morale_low", "T11e: Expected morale_low, got %s" % String(mo_h.get("id", "")))
	_expect(String(mo_h.get("text_zh", "")).find("32") != -1, "T11e: morale_low text must contain '32': %s" % String(mo_h.get("text_zh", "")))

	# 11f. Payday short & Levelup points
	var cw_pay: CampaignWorld = _make_world()
	cw_pay.campaign_hours = 24.0 * 6.0 + 2.0 # Day 7, 1 day until payroll
	cw_pay.player.gold = 5
	var ph: CampaignHero = cw_pay.player.get_player_hero()
	if ph != null:
		ph.focus_points = 2
	cw_pay.hints.evaluate_state(cw_pay)
	_expect(cw_pay.hints.is_queued("payday_short"), "T11f: payday_short should queue near payday with low gold")
	_expect(cw_pay.hints.is_queued("levelup_points"), "T11f: levelup_points should queue when hero has focus_points")


func _test_12_speed_tooltip_formatter() -> void:
	var reg: DataRegistry = DataRegistry.new()
	reg.load_all()
	var labels: Dictionary = reg.hints_data.get("speed_labels", {}) as Dictionary
	var bd: Dictionary = {
		"total": 4.3,
		"base": 5.6,
		"cavalry_bonus": 0.9,
		"foot_mount_bonus": 0.4,
		"scouting_bonus": 0.0,
		"morale_bonus": 0.3,
		"size_penalty": 0.6,
		"prisoner_penalty": 0.8,
		"wound_penalty": 0.2,
		"overweight_penalty": 0.0,
		"herd_penalty": 0.0,
		"terrain_mult": 0.75,
	}
	var text: String = CampaignHints.format_speed_breakdown(bd, labels, "森林", 40, 12, 72, 46, 18)
	_expect(text.find("行军速度 4.3") != -1, "T12: Missing header total")
	_expect(text.find("骑兵比例 (40%)") != -1, "T12: Missing cavalry bonus line")
	_expect(text.find("步兵骑乘 (12 匹)") != -1, "T12: Missing foot mount bonus line")
	_expect(text.find("向导技能") == -1, "T12: Zero scouting_bonus must be omitted")
	_expect(text.find("超重") == -1, "T12: Zero overweight_penalty must be omitted")
	_expect(text.find("牲口群") == -1, "T12: Zero herd_penalty must be omitted")
	_expect(text.find("地形：森林") != -1 and text.find("×0.75") != -1, "T12: Missing terrain multiplier")
	_expect(text.find("详见百科：战团职务与负重") != -1, "T12: Missing footer")

	# Verify worst drag tag is ONLY on prisoner_penalty line
	var tag_count: int = 0
	var prisoner_tagged: bool = false
	for line: String in text.split("\n"):
		if line.find("← 最大拖累") != -1:
			tag_count += 1
			if line.find("俘虏 18 人") != -1:
				prisoner_tagged = true
	_expect(tag_count == 1 and prisoner_tagged, "T12: Worst drag tag must appear once on prisoner_penalty line:\n%s" % text)


func _test_13_repeatable_cooldown_and_save_roundtrip() -> void:
	var cw: CampaignWorld = _make_world()
	cw.campaign_hours = 30.0 # Day 2
	cw.player.inventory.clear()
	cw.player.food_partial_rations.clear()
	var daily_need: float = cw.player.get_daily_food_need(cw.rules, cw.get_player_modifiers(), false)
	cw.player.add_food_rations("grain", daily_need * 1.0, cw.item_catalog)

	cw.hints.evaluate_state(cw)
	var h1: Dictionary = cw.hints.pop_ready(100000, "map", cw)
	_expect(String(h1.get("id", "")) == "food_low", "T13: food_low first trigger")
	cw.hints.dismiss("food_low", cw.get_current_day())
	_expect(not cw.hints.seen.has("food_low"), "T13: Repeatable food_low must not permanently enter seen")

	# 2 days later (Day 4): still within 5-day cooldown
	cw.campaign_hours = 24.0 * 3.0 + 6.0
	cw.hints.on_new_day()
	cw.hints.evaluate_state(cw)
	_expect(not cw.hints.is_queued("food_low"), "T13: food_low must respect 5-day repeat cooldown")

	# 5 days later (Day 7): cooldown elapsed -> can trigger again
	cw.campaign_hours = 24.0 * 6.0 + 6.0
	cw.hints.on_new_day()
	cw.hints.evaluate_state(cw)
	_expect(cw.hints.is_queued("food_low"), "T13: food_low must re-trigger after 5-day repeat cooldown")

	# Save/load roundtrip clears unshown queue without marking seen, and preserves activity state
	cw.hints.record_activity("last_recruit_day", 5)
	cw.hints.record_activity("opened_encyclopedia", true)
	var snap: Dictionary = cw.to_dict()
	var cw2: CampaignWorld = CampaignWorld.new()
	_expect(cw2.load_from_dict(snap, cw.registry), "T13: load_from_dict must succeed")
	_expect(cw2.hints.get_queue_size() == 0, "T13: Loaded world must start with empty unshown queue")
	_expect(cw2.hints.last_recruit_day == 5 and cw2.hints.opened_encyclopedia == true, "T13: Activity flags must roundtrip")
	_expect(int(cw2.hints.last_shown_day.get("food_low", -1)) == 2, "T13: last_shown_day must roundtrip")


func _test_14_hint_card_ui_smoke() -> void:
	var cw: CampaignWorld = _make_world()
	var card: CampaignHintCard = CampaignHintCard.new()
	root.add_child(card)
	card.configure_labels(cw.hints.micro_hints)

	var dismissed_ids: Array[String] = []
	var muted_pairs: Array[String] = []
	var encyc_hits: Array[String] = []
	var action_hits: Array[String] = []
	var pause_events: Array[bool] = []

	card.dismissed.connect(func(hid: String) -> void:
		dismissed_ids.append(hid)
		cw.hints.dismiss(hid, cw.get_current_day())
	)
	card.muted.connect(func(grp: String, hid: String) -> void:
		muted_pairs.append("%s:%s" % [grp, hid])
		cw.hints.mute(grp)
		cw.hints.dismiss(hid, cw.get_current_day())
	)
	card.encyclopedia_requested.connect(func(ck: String, hid: String) -> void:
		encyc_hits.append("%s|%s" % [ck, hid])
		cw.hints.dismiss(hid, cw.get_current_day())
	)
	card.action_requested.connect(func(act: Dictionary, hl: String, hid: String) -> void:
		action_hits.append("%s|%s|%s" % [String(act.get("type", "")), hl, hid])
		cw.hints.dismiss(hid, cw.get_current_day())
	)
	card.pause_state_requested.connect(func(p_on: bool) -> void:
		pause_events.append(p_on)
	)

	# 1. Present normal hint -> expanded, buttons match concept/action
	var h_pris: Dictionary = {
		"id": "prisoners_first",
		"group": "prisoners",
		"title": "抓到了俘虏",
		"text": "测试文案",
		"concept": "concept:captivity_ransom",
		"action": {"type": "focus_nearest", "arg": "town", "label_zh": "最近的城镇"},
		"highlight": "speed_label",
		"pause": false,
	}
	card.present(h_pris, 14.0)
	_expect(card.is_expanded() and card.get_current_hint_id() == "prisoners_first", "T14: Card must expand on present")
	_expect(card._btn_encyclopedia.visible and card._btn_action.visible and card._btn_dismiss.visible, "T14: Buttons must match concept & action")
	_expect(card._btn_dismiss.focus_mode == Control.FOCUS_NONE, "T14: Hint buttons must never grab keyboard focus")

	# 2. Auto-collapse after timeout -> bookmark state, MUST NOT dismiss or mark seen
	card.tick_auto_hide(14.5)
	_expect(card.is_bookmarked() and not card.is_expanded(), "T14: Auto-hide must collapse into bookmark")
	_expect(dismissed_ids.is_empty() and not cw.hints.seen.has("prisoners_first"), "T14: Auto-collapse must NOT dismiss or mark seen")

	# 3. Expand from bookmark -> expanded again
	card.expand_from_bookmark()
	_expect(card.is_expanded() and not card.is_bookmarked(), "T14: Clicking bookmark must expand card back")

	# 4. Collapse again, then present a new hint -> old hint MUST be dismissed and replaced
	card.collapse_to_bookmark()
	var h_food: Dictionary = {
		"id": "food_low",
		"group": "supply",
		"title": "军粮即将告罄",
		"text": "军粮只够吃 1 天了。",
		"concept": "concept:wages_supply",
		"action": {"type": "focus_nearest", "arg": "town", "label_zh": "最近的城镇"},
		"highlight": "food_label",
		"pause": true,
	}
	card.present(h_food, 14.0)
	_expect(dismissed_ids.size() == 1 and dismissed_ids[0] == "prisoners_first", "T14: New hint replacing bookmark must dismiss old hint")
	_expect(cw.hints.seen.has("prisoners_first"), "T14: Replaced old once-hint must be marked seen")
	_expect(card.is_expanded() and card.get_current_hint_id() == "food_low", "T14: New hint must be active")
	_expect(pause_events.size() == 1 and pause_events[0] == true, "T14: pause=true hint must request pause on present")

	# 5. Clicking action button dismisses and restores pause
	card._btn_action.pressed.emit()
	_expect(not card.has_active_hint(), "T14: Card must hide after clicking action")
	_expect(action_hits.size() == 1 and action_hits[0] == "focus_nearest|food_label|food_low", "T14: Action signal payload mismatch")
	_expect(pause_events.size() == 2 and pause_events[1] == false, "T14: Dismissing/actioning pause=true hint must restore pause")

	# 6. Clicking mute button mutes group
	var h_tip: Dictionary = {
		"id": "save_reminder",
		"group": "tips",
		"title": "记得随时存档",
		"text": "测试",
		"concept": "",
		"action": {"type": "none", "arg": "", "label_zh": ""},
		"highlight": "",
		"pause": false,
	}
	card.present(h_tip, 14.0)
	_expect(not card._btn_encyclopedia.visible and not card._btn_action.visible, "T14: Empty concept and action=none must hide those buttons")
	card._btn_mute.pressed.emit()
	_expect(muted_pairs.size() == 1 and muted_pairs[0] == "tips:save_reminder", "T14: Mute signal payload mismatch")
	_expect(cw.hints.muted_groups.has("tips"), "T14: Group must be muted")

	# 7. pulse_anchor safe with mock Control and null
	var mock_ctrl: Control = Control.new()
	mock_ctrl.position = Vector2(100.0, 100.0)
	mock_ctrl.size = Vector2(80.0, 32.0)
	root.add_child(mock_ctrl)
	card.pulse_anchor(null)
	card.pulse_anchor(mock_ctrl)
	_expect(card._active_pulses.size() == 1, "T14: pulse_anchor must attach pulse overlay for visible Control")
	card.clear_pulses()
	mock_ctrl.free()

	# 8. InlineBanner smoke check
	var banner: CampaignHintCard.InlineBanner = CampaignHintCard.InlineBanner.new()
	root.add_child(banner)
	banner.configure_labels(cw.hints.micro_hints)
	var b_dismissed: Array[String] = []
	banner.dismissed.connect(func(hid: String) -> void: b_dismissed.append(hid))
	banner.present({
		"id": "village_recruit",
		"group": "recruiting",
		"title": "村庄可招募志愿兵",
		"text": "测试村庄提示",
		"concept": "concept:recruiting",
		"action": {"type": "none", "arg": "", "label_zh": ""},
		"highlight": "settlement.recruit_card",
	})
	_expect(banner.has_active_hint() and banner.get_current_hint_id() == "village_recruit", "T14: InlineBanner must present hint")
	banner._btn_dismiss.pressed.emit()
	_expect(not banner.has_active_hint() and b_dismissed == ["village_recruit"], "T14: InlineBanner dismiss must emit and hide")

	banner.free()
	card.free()
