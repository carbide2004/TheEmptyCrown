extends SceneTree
## Automated headless unit + scene integration tests for Calardia Beginner Tutorial
## (Campaign + Battlefield interactive guidance, TutorialState machine, presets, and HUD non-overlap).

var _passed: int = 0
var _failed: int = 0
var _ran: bool = false


func _process(_delta: float) -> bool:
	if _ran:
		return false
	_ran = true
	print("=== Calardia Beginner Tutorial Test Suite ===")
	_test_tutorial_state_machine()
	_test_tutorial_campaign_and_battle_presets()
	_test_pure_tutorial_scenario()
	_test_scene_integration()
	GameSession.clear_all()
	print("\nSUMMARY: %d / %d PASSED (%d FAILED)" % [_passed, _passed + _failed, _failed])
	quit(0 if _failed == 0 else 1)
	return true


func _check(name: String, cond: bool, msg: String = "") -> void:
	if cond:
		_passed += 1
		print("[PASS] %s" % name)
	else:
		_failed += 1
		printerr("[FAIL] %s -- %s" % [name, msg])


func _test_tutorial_state_machine() -> void:
	var c_steps: Array[Dictionary] = TutorialState.get_campaign_steps()
	var b_steps: Array[Dictionary] = TutorialState.get_battle_steps()
	_check("Campaign tutorial has 7 steps", c_steps.size() == 7, "got %d" % c_steps.size())
	_check("Battle tutorial has 7 steps", b_steps.size() == 7, "got %d" % b_steps.size())

	var all_valid: bool = true
	for st in c_steps + b_steps:
		if String(st.get("id", "")).is_empty() or String(st.get("title", "")).is_empty() or String(st.get("body", "")).is_empty() or String(st.get("objective", "")).is_empty():
			all_valid = false
	_check("All tutorial step definitions have non-empty metadata", all_valid, "empty field found")

	var ts: TutorialState = TutorialState.new()
	ts.start_full_tutorial()
	_check("Full tutorial starts active on campaign step 0", ts.active and ts.track == "campaign" and ts.step_index == 0 and ts.get_current_step_id() == "camp_camera")
	_check("prev_step at index 0 returns false cleanly", not ts.prev_step() and ts.step_index == 0)

	# Irrelevant action does not complete camp_camera
	var r_wrong: Dictionary = ts.report_action("camp_march")
	_check("Out-of-order camp_march does not complete camp_camera", not bool(r_wrong["matched"]) and not ts.is_current_step_completed())

	# Correct action completes camp_camera without premature auto-advance
	var r_cam: Dictionary = ts.report_action("camp_camera")
	_check("camp_camera action completes step 0 without auto-advancing", bool(r_cam["completed_step"]) and (not bool(r_cam["auto_advance"])) and ts.is_current_step_completed())
	_check("next_step advances to camp_march when player clicks Next", ts.next_step() and ts.get_current_step_id() == "camp_march")

	# Early encounter fast-forwards cleanly to camp_prebattle_group (index 5)
	var r_int: Dictionary = ts.report_action("camp_intercept")
	_check("camp_intercept positions directly on camp_prebattle_group", bool(r_int["completed_step"]) and ts.get_current_step_id() == "camp_prebattle_group" and not bool(r_int["auto_advance"]))

	# Transition to battle from campaign
	ts.on_enter_battle_from_campaign()
	_check("Entering battle switches to battle track step 0", ts.active and ts.track == "battle" and ts.step_index == 0 and ts.awaiting_campaign_debrief)

	# Advance to drag formation step (index 2)
	ts.step_index = 2
	_check("Battle step 2 is battle_drag_formation", ts.get_current_step_id() == "battle_drag_formation")
	var r_move: Dictionary = ts.report_action("battle_move_click")
	_check("battle_move_click gives sub-hint without completing drag step", bool(r_move["matched"]) and not bool(r_move["completed_step"]) and not ts.current_sub_hint.is_empty())
	var r_drag: Dictionary = ts.report_action("battle_drag_formation")
	_check("battle_drag_formation completes step and clears sub-hint", bool(r_drag["completed_step"]) and ts.current_sub_hint.is_empty())

	# Completing final battle step in full mode closes battle panel but preserves awaiting_campaign_debrief
	ts.step_index = ts.get_step_count() - 1
	var r_vic: Dictionary = ts.report_action("battle_victory")
	_check("battle_victory completes final battle step without auto_advance", bool(r_vic["completed_step"]) and not bool(r_vic["auto_advance"]) and ts.battle_tutorial_done)
	var adv_last: bool = ts.next_step()
	_check("next_step on final battle step closes panel while preserving campaign debrief handoff", (not adv_last) and (not ts.active) and ts.awaiting_campaign_debrief)

	# Returning to campaign wakes Step 7 (camp_debrief)
	ts.on_return_to_campaign_from_battle()
	_check("Return to campaign wakes camp_debrief step", ts.active and ts.track == "campaign" and ts.get_current_step_id() == "camp_debrief" and not ts.awaiting_campaign_debrief)
	var adv_end: bool = ts.next_step()
	_check("Finishing camp_debrief marks campaign tutorial done & deactivates", (not adv_end) and (not ts.active) and ts.campaign_tutorial_done)

	# Explicit stop_tutorial cancels awaiting_campaign_debrief so user is never nagged on return
	ts.start_full_tutorial()
	ts.on_enter_battle_from_campaign()
	ts.stop_tutorial(false)
	ts.on_return_to_campaign_from_battle()
	_check("Explicit stop_tutorial does not reopen debrief on return", not ts.active and not ts.awaiting_campaign_debrief)

	# Early battle_victory from step 2 fast-forwards cleanly to battle_victory & marks done
	var ts2: TutorialState = TutorialState.new()
	ts2.start_battle_tutorial()
	ts2.step_index = 2
	var r_early_win: Dictionary = ts2.report_action("battle_victory")
	_check("Early battle_victory fast-forwards to step 7 and marks battle_tutorial_done", bool(r_early_win["completed_step"]) and ts2.get_current_step_id() == "battle_victory" and ts2.is_current_step_completed() and ts2.battle_tutorial_done)

	# battle_defeat does NOT falsely mark battle_victory completed or battle_tutorial_done
	var ts3: TutorialState = TutorialState.new()
	ts3.start_battle_tutorial()
	# Prefs persist in user:// (an earlier check marks the tutorial done), so reset for isolation.
	ts3.battle_tutorial_done = false
	ts3.step_index = 3
	var r_defeat: Dictionary = ts3.report_action("battle_defeat")
	_check("battle_defeat does not mark victory completed or battle_tutorial_done", bool(r_defeat["matched"]) and (not bool(r_defeat["completed_step"])) and (not ts3.is_current_step_completed()) and (not ts3.battle_tutorial_done) and not ts3.current_sub_hint.is_empty())

	# Retreat return from full tutorial battle shows debrief with hint without falsely marking battle_tutorial_done
	var ts4: TutorialState = TutorialState.new()
	ts4.start_full_tutorial()
	# Prefs persist in user:// (an earlier check marks the tutorial done), so reset for isolation.
	ts4.battle_tutorial_done = false
	ts4.on_enter_battle_from_campaign()
	ts4.on_return_to_campaign_from_battle(false, true)
	_check("Retreat return wakes camp_debrief with hint and keeps battle_tutorial_done false", ts4.active and ts4.get_current_step_id() == "camp_debrief" and (not ts4.battle_tutorial_done) and not ts4.current_sub_hint.is_empty())

	# Re-opening battle tutorial mid-campaign-battle preserves awaiting_campaign_debrief
	var ts5: TutorialState = TutorialState.new()
	ts5.start_full_tutorial()
	ts5.on_enter_battle_from_campaign()
	ts5.step_index = ts5.get_step_count() - 1
	ts5.next_step()
	ts5.start_battle_tutorial(true)
	_check("start_battle_tutorial(true) preserves awaiting_campaign_debrief handoff", ts5.active and ts5.awaiting_campaign_debrief and ts5.flow_mode == "full")

	# Auto-resolve on Step 6 advances cleanly to camp_debrief
	var ts6: TutorialState = TutorialState.new()
	ts6.start_full_tutorial()
	ts6.step_index = 5
	var r_auto: Dictionary = ts6.report_action("camp_auto_resolved")
	_check("camp_auto_resolved on Step 6 advances to camp_debrief with hint", bool(r_auto["completed_step"]) and ts6.get_current_step_id() == "camp_debrief" and not ts6.current_sub_hint.is_empty())

	# Prefs JSON persistence round-trip + malformed JSON resilience
	var tmp_dir: String = OS.get_environment("TEMP")
	if tmp_dir.is_empty():
		tmp_dir = OS.get_environment("TMP")
	if not tmp_dir.is_empty():
		var tmp_path: String = tmp_dir.path_join("calardia_test_tut_prefs.json")
		var ts_save: TutorialState = TutorialState.new()
		ts_save.campaign_tutorial_done = true
		ts_save.battle_tutorial_done = true
		var wrote: bool = ts_save.save_prefs(tmp_path)
		var ts_load: TutorialState = TutorialState.new()
		ts_load.ensure_prefs_loaded(tmp_path)
		_check("TutorialState prefs save/load round-trip succeeds", wrote and ts_load.campaign_tutorial_done and ts_load.battle_tutorial_done, "wrote=%s" % str(wrote))
		# Malformed JSON must fail soft
		var mf: FileAccess = FileAccess.open(tmp_path, FileAccess.WRITE)
		if mf != null:
			mf.store_string("{not valid json")
			mf.close()
		var ts_bad: TutorialState = TutorialState.new()
		ts_bad.ensure_prefs_loaded(tmp_path)
		_check("TutorialState prefs handles malformed JSON fail-soft", not ts_bad.campaign_tutorial_done and not ts_bad.battle_tutorial_done)
		DirAccess.remove_absolute(tmp_path)

	# GameSession.start_skirmish_mode clears active tutorial so it never leaks
	GameSession.tutorial.start_battle_tutorial()
	GameSession.start_skirmish_mode()
	_check("GameSession.start_skirmish_mode clears stale tutorial state", not GameSession.tutorial.active)

	# Calling TutorialGuidePanel.refresh() before _ready() must not crash
	var pre_ready_panel: TutorialGuidePanel = TutorialGuidePanel.new()
	pre_ready_panel.bind_state(ts2)
	pre_ready_panel.refresh()
	pre_ready_panel.free()
	_check("TutorialGuidePanel.refresh() before _ready() is null-safe", true)

	# Completing a step must NOT auto-advance after waiting in TutorialGuidePanel
	var ts_hold: TutorialState = TutorialState.new()
	ts_hold.start_campaign_tutorial()
	var hold_panel: TutorialGuidePanel = TutorialGuidePanel.new()
	root.add_child(hold_panel)
	hold_panel.bind_state(ts_hold)
	var r_hold: Dictionary = ts_hold.report_action("camp_camera")
	hold_panel.notify_action_result(r_hold)
	hold_panel._process(3.0)
	_check(
		"TutorialGuidePanel waits for player Next click instead of auto-advancing",
		ts_hold.step_index == 0 and ts_hold.is_current_step_completed() and hold_panel._btn_next.text == "下一步 ▶",
		"idx=%d btn=%s" % [ts_hold.step_index, hold_panel._btn_next.text]
	)
	hold_panel.free()


func _test_tutorial_campaign_and_battle_presets() -> void:
	var reg: DataRegistry = DataRegistry.new()
	_check("DataRegistry loads all JSON tables", reg.load_all(), "load_all failed")

	var cw: CampaignWorld = CampaignWorld.new()
	var ok_camp: bool = cw.start_tutorial_campaign(reg)
	_check("CampaignWorld.start_tutorial_campaign succeeds & flags is_tutorial_campaign", ok_camp and cw.is_tutorial_campaign and cw.settlements.size() == 102 and cw.player != null)
	var cw_norm: CampaignWorld = CampaignWorld.new()
	cw_norm.start_new_campaign("aurelia", "普通团", 12345, reg)
	_check("Normal start_new_campaign has is_tutorial_campaign == false", not cw_norm.is_tutorial_campaign)
	var tb: CampaignParty = cw.get_bandit("tutorial_bandits")
	var tb_dist: float = tb.pos.distance_to(cw.player.pos) if tb != null else -1.0
	_check(
		"Tutorial bandit exists on passable land near player with 10 weak troops",
		tb != null and tb.get_total_troops() == 10 and (not cw.terrain.is_in_sea(tb.pos.x, tb.pos.y)) and tb_dist >= 8.0 and tb_dist <= 22.0,
		"tb=%s dist=%.1f" % [str(tb != null), tb_dist]
	)
	var near_town: CampaignSettlement = cw.find_nearest_settlement(cw.player.pos, true)
	var near_bandit: CampaignParty = cw.find_nearest_weak_bandit(cw.player.pos)
	_check("CampaignWorld helper queries find nearest town & prioritize tutorial_bandits", near_town != null and near_town.kind == "town" and near_bandit == tb)

	# Verify tutorial_bandits does not flee uncatchably and player intercepts it cleanly within 12s
	cw.order_intercept_bandit("tutorial_bandits")
	var caught_tb: bool = false
	var catch_sec: float = -1.0
	for step_i in range(120):
		cw.step(0.1)
		if cw.pending_encounter_bandit_id == "tutorial_bandits":
			caught_tb = true
			catch_sec = float(step_i + 1) * 0.1
			break
	_check("Player reliably catches tutorial_bandits without flee deadlock", caught_tb and tb.ai_state == "patrol", "caught=%s t=%.1fs state=%s" % [str(caught_tb), catch_sec, tb.ai_state])

	var setup: BattleSetup = BattleSetup.create_tutorial_battle(reg)
	# Staged tutorial: only the player's band is placed up front; enemies arrive per step (TutorialDirector).
	_check("BattleSetup.create_tutorial_battle places the 3 player squads with Rookie enemy AI", setup != null and setup.squads.size() == 3 and setup.scene_params.team0_ai_tier == 0 and setup.scene_params.team1_ai_tier == 1)
	var bw: BattleWorld = BattleWorld.new()
	var ok_bw: bool = bw.initialize(setup, reg, true)
	if ok_bw:
		for _i in range(15):
			bw.step(1.0 / 30.0)
	_check(
		"Tutorial battle initializes and steps cleanly in BattleWorld",
		ok_bw and bw.get_team_initial_count(0) == 46 and bw.get_team_initial_count(1) == 0,
		"ok=%s t0=%d t1=%d" % [str(ok_bw), bw.get_team_initial_count(0), bw.get_team_initial_count(1)]
	)


func _test_pure_tutorial_scenario() -> void:
	var registry: DataRegistry = DataRegistry.new()
	registry.load_all()
	var world: BattleWorld = BattleWorld.new()
	world.initialize(BattleSetup.create_tutorial_battle(registry), registry)
	var scenario: TutorialBattleScenario = TutorialBattleScenario.new()
	var spawned_ids: Array[int] = []
	scenario.squad_spawned.connect(func(squad: SquadSim) -> void: spawned_ids.append(squad.id))
	var config: Dictionary = BattleSetup.load_tutorial_battle_config()
	scenario.begin(world, config, true)
	_check("Pure tutorial scenario holds battle and disables enemy AI", world.hold_battle_end and world.get_ai_difficulty(1) == 0)
	scenario.advance_to_step(3)
	var cavalry: SquadSim = scenario.get_named_squad("raid_cavalry")
	_check("Pure scenario catches up stages and emits arrivals without a view", cavalry != null and spawned_ids.size() == 1)
	scenario.complete_step("battle_formation")
	_check("Completing formation step gives scripted cavalry charge", cavalry != null and cavalry.order == SquadSim.Order.CHARGE)
	if cavalry != null:
		cavalry.issue_move(cavalry.get_centroid(), cavalry.target_facing)
	scenario.step(1.0)
	_check("Pure scenario maintains scripted orders", cavalry != null and cavalry.order == SquadSim.Order.CHARGE)
	scenario.close()
	_check("Closing tutorial early spawns remaining waves and releases AI", spawned_ids.size() == 3 and not world.hold_battle_end and world.get_ai_difficulty(1) > 0)
	scenario.close()
	scenario.advance_to_step(6)
	_check("Closing or revisiting stages never duplicates enemies", spawned_ids.size() == 3)

	var campaign_world: BattleWorld = BattleWorld.new()
	campaign_world.initialize(BattleSetup.create_tutorial_battle(registry), registry)
	campaign_world.hold_battle_end = true
	var initial_squads: int = campaign_world.squads.size()
	scenario.begin(campaign_world, config, false)
	scenario.advance_to_step(6)
	scenario.complete_step("battle_formation")
	scenario.close()
	scenario.step(1.0)
	_check("Non-staged scenario leaves campaign combat rules untouched", campaign_world.squads.size() == initial_squads and campaign_world.hold_battle_end and campaign_world.get_ai_difficulty(1) > 0)

	var below_sea: Callable = func(_x: float, _z: float) -> float: return -8.0
	var origin: Vector3 = Vector3(0.0, 20.0, 0.0)
	var field_hit: Dictionary = RTSCamera.intersect_terrain_ray(origin, Vector3.DOWN, below_sea, 2.0, 260.0)
	var campaign_hit: Dictionary = RTSCamera.intersect_terrain_ray(origin, Vector3.DOWN, below_sea, 2.6, 420.0, 0.0)
	_check("Shared ray helper preserves field depth and campaign sea-level clamp", bool(field_hit["hit"]) and bool(campaign_hit["hit"]) and is_equal_approx((field_hit["pos"] as Vector3).y, -8.0) and is_equal_approx((campaign_hit["pos"] as Vector3).y, 0.0))
	var miss: Dictionary = RTSCamera.intersect_terrain_ray(origin, Vector3.DOWN, below_sea, 2.0, 5.0)
	_check("Shared ray helper respects max distance", not bool(miss["hit"]))


func _test_scene_integration() -> void:
	# 1. MainMenuView tutorial card & new-campaign tutorial toggle
	var mm_packed: PackedScene = load("res://scenes/main_menu.tscn") as PackedScene
	var mm: MainMenuView = mm_packed.instantiate() as MainMenuView
	root.add_child(mm)
	_check("MainMenuView builds tutorial card & checkbox", mm._tutorial_card != null and mm._chk_new_campaign_tutorial != null)
	_check("New-campaign tutorial checkbox defaults to checked", mm._chk_new_campaign_tutorial.button_pressed)
	mm._open_tutorial_panel()
	_check("MainMenuView switches to tutorial panel cleanly", mm._tutorial_card.visible and not mm._menu_card.visible)
	var esc_ev: InputEventKey = InputEventKey.new()
	esc_ev.keycode = KEY_ESCAPE
	esc_ev.pressed = true
	mm._unhandled_input(esc_ev)
	_check("MainMenuView ESC returns from tutorial panel to main menu", (not mm._tutorial_card.visible) and mm._menu_card.visible)
	mm.queue_free()

	# 2. CampaignView full tutorial flow
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_tutorial_campaign()
	GameSession.tutorial.start_full_tutorial()
	GameSession.start_campaign_mode(cw)

	var camp_packed: PackedScene = load("res://scenes/campaign.tscn") as PackedScene
	var cv: CampaignView = camp_packed.instantiate() as CampaignView
	root.add_child(cv)
	_check("CampaignView shows TutorialGuidePanel on active tutorial", cv.hud.tutorial_panel.visible and GameSession.tutorial.get_current_step_id() == "camp_camera")

	# Detect camera rotation -> completes camp_camera
	cv.cam_rig.target_yaw_rad += 0.35
	cv._poll_tutorial_camera_action()
	_check("CampaignView detects camera rotation for camp_camera", GameSession.tutorial.is_current_step_completed())
	GameSession.tutorial.next_step()

	# Detect right-click march -> completes camp_march
	cv._report_tutorial_action("camp_march")
	_check("CampaignView detects march action for camp_march", GameSession.tutorial.is_current_step_completed())
	GameSession.tutorial.next_step()

	# Helper focuses nearest settlement
	var town: CampaignSettlement = cv.campaign.find_nearest_settlement(cv.campaign.player.pos, true)
	cv._on_tutorial_helper("focus_nearest_settlement")
	_check("CampaignView helper focuses nearest town", town != null and cv.cam_rig.target_focus_xz.distance_to(town.pos) < 1.0)

	# Opening settlement modal triggers compact mode + completes camp_settlement + shows close guidance
	cv.campaign.pending_settlement_id = town.id
	cv._check_pending_campaign_triggers()
	_check(
		"Opening settlement modal completes camp_settlement & switches tutorial to compact mode with close guidance",
		GameSession.tutorial.is_current_step_completed()
		and cv.hud.tutorial_panel._compact_anchor.visible
		and not cv.hud.tutorial_panel._card.visible
		and cv.hud.tutorial_panel._btn_compact_return_map.visible
		and cv.hud.tutorial_panel._btn_compact_next.text == "关闭并下一步 ▶"
	)
	cv.hud.settlement_modal.close_modal()
	cv.hud.sync_tutorial_overlay()
	_check("Closing settlement modal restores expanded tutorial card", cv.hud.tutorial_panel._card.visible and not cv.hud.tutorial_panel._compact_anchor.visible)

	# Clicking compact Next while settlement modal is open auto-closes it and advances cleanly to camp_party
	cv.campaign.pending_settlement_id = town.id
	cv._check_pending_campaign_triggers()
	cv.hud.tutorial_panel._btn_compact_next.pressed.emit()
	_check(
		"Clicking compact Next on camp_settlement auto-closes settlement modal and lands on camp_party",
		GameSession.tutorial.get_current_step_id() == "camp_party"
		and not cv.hud.settlement_modal.visible
		and cv.hud.tutorial_panel._card.visible
	)

	# Party modal step -> clicking compact Next auto-closes party modal and advances cleanly to camp_intercept
	cv._open_party_modal()
	_check(
		"Opening party modal completes camp_party & shows compact close guidance",
		GameSession.tutorial.is_current_step_completed()
		and cv.hud.tutorial_panel._compact_anchor.visible
		and cv.hud.tutorial_panel._btn_compact_return_map.visible
	)
	cv.hud.tutorial_panel._btn_compact_next.pressed.emit()
	_check(
		"Clicking compact Next on camp_party auto-closes party modal and lands on camp_intercept",
		GameSession.tutorial.get_current_step_id() == "camp_intercept"
		and not cv.hud.party_modal.visible
		and cv.hud.tutorial_panel._card.visible
	)

	# Opening an unrelated modal during camp_intercept displays return-to-map button that closes it cleanly
	cv._open_party_modal()
	_check(
		"Blocking modal during camp_intercept shows return-to-map button in compact bar",
		cv.hud.party_modal.visible and cv.hud.tutorial_panel._btn_compact_return_map.visible
	)
	cv.hud.tutorial_panel._btn_compact_return_map.pressed.emit()
	_check("Compact return-to-map button closes blocking modal and restores expanded card", (not cv.hud.party_modal.visible) and cv.hud.tutorial_panel._card.visible)

	# Intercept tutorial bandit -> opens battle group modal & advances to Step 6
	cv._on_tutorial_helper("focus_nearest_bandit")
	var tb: CampaignParty = cv.campaign.get_bandit("tutorial_bandits")
	cv.campaign.pending_encounter_bandit_id = tb.id
	cv._check_pending_campaign_triggers()
	_check("Encountering tutorial bandit lands on camp_prebattle_group in compact mode", GameSession.tutorial.get_current_step_id() == "camp_prebattle_group" and cv.hud.tutorial_panel._compact_anchor.visible)
	cv.hud.battle_group_modal.close_modal()

	# Transition to Campaign Battle
	var groups: Array[Dictionary] = cv.campaign.get_initial_battle_groups_for_player()
	var setup_camp: BattleSetup = cv.campaign.prepare_encounter_battle(tb.id, groups)
	GameSession.tutorial.on_enter_battle_from_campaign()
	GameSession.enter_campaign_battle(cv.campaign, setup_camp, tb.name_zh, "新手演练战", cv.cam_rig.focus_xz, 50.0, 0.0, 0.0)
	cv.queue_free()

	# 3. BattleView entered from campaign tutorial
	var battle_packed: PackedScene = load("res://scenes/battle.tscn") as PackedScene
	var bv_camp: BattleView = battle_packed.instantiate() as BattleView
	root.add_child(bv_camp)
	_check(
		"BattleView shows Battle Tutorial Step 1, auto-hides help panel & starts tactically paused",
		bv_camp.hud.tutorial_panel.visible and (not bv_camp.hud._help_panel.visible) and bv_camp.paused and GameSession.tutorial.get_current_step_id() == "battle_camera_pause"
	)
	var camp_res: BattleResult = bv_camp.world.build_result()
	camp_res.finished = true
	camp_res.winner_team = 0
	GameSession.complete_campaign_battle(camp_res, false)
	bv_camp.queue_free()

	# 4. Return to CampaignView shows Step 7 debrief tutorial
	var cv_ret: CampaignView = camp_packed.instantiate() as CampaignView
	root.add_child(cv_ret)
	_check(
		"Returning from campaign tutorial battle shows camp_debrief step",
		GameSession.tutorial.active and GameSession.tutorial.get_current_step_id() == "camp_debrief" and cv_ret.hud.tutorial_panel.visible
	)
	cv_ret.hud.close_debrief()
	# Verify manual save graduates tutorial campaign BOTH in memory AND on disk (so reload preserves auto-save)
	var tmp_tut_save: String = ProjectSettings.globalize_path("res://.godot/test_tutorial_manual_save.json")
	var fail_save_ok: bool = cv_ret._save_campaign_manual("res://__nonexistent_dir__/cannot_write.json")
	_check(
		"Failed manual save rolls back is_tutorial_campaign=true cleanly",
		(not fail_save_ok) and cv_ret.campaign.is_tutorial_campaign
	)
	var manual_save_ok: bool = cv_ret._save_campaign_manual(tmp_tut_save)
	var cw_reloaded: CampaignWorld = CampaignWorld.new()
	var reloaded_ok: bool = manual_save_ok and cw_reloaded.load_from_file(tmp_tut_save)
	if FileAccess.file_exists(tmp_tut_save):
		DirAccess.remove_absolute(tmp_tut_save)
	_check(
		"Manual save from tutorial CampaignView graduates is_tutorial_campaign=false both in memory and on disk",
		manual_save_ok and reloaded_ok and (not cv_ret.campaign.is_tutorial_campaign) and (not cw_reloaded.is_tutorial_campaign),
		"saved=%s reloaded=%s mem=%s disk=%s" % [str(manual_save_ok), str(reloaded_ok), str(cv_ret.campaign.is_tutorial_campaign), str(cw_reloaded.is_tutorial_campaign)]
	)
	cv_ret.queue_free()

	# 5. Standalone Tutorial Skirmish BattleView
	GameSession.start_tutorial_skirmish_mode()
	var bv_tut: BattleView = battle_packed.instantiate() as BattleView
	root.add_child(bv_tut)
	_check(
		"Standalone tutorial skirmish skips PreBattlePanel, places 3 player squads & holds enemy AI for the staged script",
		(not bv_tut.hud.is_pre_battle_open()) and bv_tut._is_tutorial_skirmish and bv_tut.world.squads.size() == 3 and bv_tut.world.get_ai_difficulty(1) == 0 and bv_tut.world.hold_battle_end
	)
	_check(
		"Standalone tutorial skirmish shows tutorial panel, hides help panel & starts tactically paused",
		bv_tut.hud.tutorial_panel.visible and (not bv_tut.hud._help_panel.visible) and bv_tut.paused
	)

	# Opening PreBattlePanel hides tutorial panel cleanly; closing restores it
	bv_tut._open_pre_battle_setup(true)
	_check("Opening PreBattlePanel hides Battle Tutorial cleanly", not bv_tut.hud.tutorial_panel.visible)
	bv_tut.hud.close_pre_battle()
	bv_tut._on_pre_battle_cancelled()
	_check("Closing PreBattlePanel restores Battle Tutorial cleanly", bv_tut.hud.tutorial_panel.visible)

	# Opening Help collapses tutorial so they never overlap
	bv_tut.hud.toggle_help()
	_check(
		"Opening Help card collapses Battle Tutorial to prevent overlap",
		bv_tut.hud._help_panel.visible and GameSession.tutorial.collapsed and not bv_tut.hud.tutorial_panel._card.visible
	)
	# Re-expanding tutorial hides Help card again
	bv_tut.hud.tutorial_panel._collapsed_btn.pressed.emit()
	_check(
		"Re-expanding Battle Tutorial hides Help card to prevent overlap",
		(not bv_tut.hud._help_panel.visible) and (not GameSession.tutorial.collapsed) and bv_tut.hud.tutorial_panel._card.visible
	)

	# Walk through all 7 battle tutorial actions via real BattleView handlers
	bv_tut._toggle_pause()
	_check("BattleView pause completes battle_camera_pause", GameSession.tutorial.is_current_step_completed())
	GameSession.tutorial.next_step()

	bv_tut._handle_key_press(KEY_1, false)
	_check("BattleView key 1 selection completes battle_select", GameSession.tutorial.is_current_step_completed())
	GameSession.tutorial.next_step()

	# Drag formation order
	bv_tut._rmb_start_ground = Vector2(-6.0, 12.0)
	bv_tut._rmb_current_ground = Vector2(6.0, 12.0)
	bv_tut._commit_formation_drag_order(false)
	_check("BattleView drag-formation completes battle_drag_formation", GameSession.tutorial.is_current_step_completed())
	GameSession.tutorial.next_step()

	bv_tut._apply_formation_to_selected("shield_wall")
	_check("BattleView formation change completes battle_formation", GameSession.tutorial.is_current_step_completed())
	GameSession.tutorial.next_step()

	# One director tick (normally a frame) brings in this step's staged enemies.
	bv_tut.tutorial_director._process(0.0)
	var enemy_sq: SquadSim = null
	for sq in bv_tut.world.squads:
		if sq.team == 1:
			enemy_sq = sq
			break
	# Ensure paused before Step 5 attack order -> should auto-unpause on attack!
	bv_tut.paused = true
	if enemy_sq != null:
		bv_tut._on_minimap_tactical_order(enemy_sq.get_centroid(), false)
	_check("BattleView attack order completes battle_attack & auto-unpauses", GameSession.tutorial.is_current_step_completed() and not bv_tut.paused)
	GameSession.tutorial.next_step()

	# Pressing H opens help & collapses tutorial without falsely completing battle_minimap_ai
	bv_tut._handle_key_press(KEY_H, false)
	_check("KEY_H opens help without falsely completing battle_minimap_ai", (not GameSession.tutorial.is_current_step_completed()) and bv_tut.hud._help_panel.visible and GameSession.tutorial.collapsed)
	bv_tut.hud.tutorial_panel._collapsed_btn.pressed.emit()

	bv_tut._toggle_ai_takeover()
	_check("BattleView AI takeover completes battle_minimap_ai", GameSession.tutorial.is_current_step_completed())
	bv_tut._toggle_ai_takeover()
	GameSession.tutorial.next_step()

	# Defeat result modal shows compact tutorial above result modal without marking victory done
	var defeat_res: BattleResult = bv_tut.world.build_result()
	defeat_res.finished = true
	defeat_res.winner_team = 1
	bv_tut._report_tutorial_action("battle_defeat")
	bv_tut.hud.show_result_modal(defeat_res, bv_tut.registry)
	_check(
		"BattleHUD ResultModal shows compact tutorial banner above modal & defeat does not mark victory",
		bv_tut.hud.tutorial_panel.visible and bv_tut.hud.tutorial_panel._compact_anchor.visible and not GameSession.tutorial.is_current_step_completed()
	)
	bv_tut.hud.hide_result_modal()

	bv_tut._report_tutorial_action("battle_victory")
	_check("BattleView victory completes battle_victory", GameSession.tutorial.is_current_step_completed() and GameSession.tutorial.battle_tutorial_done)

	# Toggle off and back on cleanly
	bv_tut._on_tutorial_toggle()
	_check("BattleView tutorial toggle turns tutorial off", not GameSession.tutorial.active and not bv_tut.hud.tutorial_panel.visible)
	bv_tut._on_tutorial_toggle()
	_check("BattleView tutorial toggle restarts tutorial cleanly", GameSession.tutorial.active and GameSession.tutorial.step_index == 0 and bv_tut.hud.tutorial_panel.visible)

	# Restarting battle in tutorial skirmish preserves tutorial setup cleanly
	bv_tut._start_new_battle()
	_check("BattleView restart preserves the staged tutorial skirmish setup", bv_tut._is_tutorial_skirmish and bv_tut.world.squads.size() == 3 and bv_tut.world.hold_battle_end)

	GameSession.tutorial.step_index = 2
	GameSession.tutorial.completed_steps.erase("battle_drag_formation")
	GameSession.tutorial.current_sub_hint = ""
	bv_tut._on_minimap_tactical_order(Vector2(48.0, 55.0), false)
	_check("Minimap movement does not report main-view move practice", GameSession.tutorial.current_sub_hint.is_empty() and not GameSession.tutorial.is_current_step_completed())
	GameSession.tutorial.step_index = 5
	GameSession.tutorial.completed_steps.erase("battle_minimap_ai")
	bv_tut._on_minimap_tactical_order(Vector2(48.0, 55.0), true)
	_check("Minimap movement reports minimap practice", GameSession.tutorial.is_current_step_completed())
	GameSession.tutorial.completed_steps.erase("battle_minimap_ai")
	bv_tut.tutorial_director._process(0.0)
	var staged_enemy: SquadSim = null
	for squad in bv_tut.world.squads:
		if squad.team == 1:
			staged_enemy = squad
			break
	if staged_enemy != null:
		bv_tut._on_minimap_tactical_order(staged_enemy.get_centroid(), true)
	_check("Minimap attack also reports minimap practice", staged_enemy != null and GameSession.tutorial.is_current_step_completed())

	bv_tut.queue_free()
