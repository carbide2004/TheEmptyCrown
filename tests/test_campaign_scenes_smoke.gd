extends SceneTree
## Headless scene instantiation & compile-check smoke test for:
## 1) scenes/main_menu.tscn
## 2) scenes/campaign.tscn (fresh start + modal opening)
## 3) scenes/battle.tscn in campaign_battle mode (prepared from CampaignWorld)
## 4) scenes/campaign.tscn in campaign_return mode (applying BattleResult + Post-Battle Debrief)
## 5) scenes/battle.tscn in skirmish mode (preserving custom skirmish/siege)

var _passed: int = 0
var _failed: int = 0


var _ran: bool = false


func _process(_delta: float) -> bool:
	if _ran:
		return false
	_ran = true
	print("=== Calardia Scene Smoke Test (MainMenu / Campaign / Battle Bridge) ===")
	_test_scene_load_and_lifecycle()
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


func _test_scene_load_and_lifecycle() -> void:
	# 1. MainMenu scene
	var mm_packed: PackedScene = load("res://scenes/main_menu.tscn") as PackedScene
	_check("Load main_menu.tscn", mm_packed != null, "PackedScene is null")
	if mm_packed != null:
		var mm: Node = mm_packed.instantiate()
		root.add_child(mm)
		_check("MainMenuView ready", mm is MainMenuView, "Not MainMenuView")
		if mm is MainMenuView:
			var mmv: MainMenuView = mm as MainMenuView
			mmv._open_settings_modal()
			var s_open: bool = mmv._settings_modal != null and mmv._settings_modal.visible and not mmv._menu_card.visible
			mmv._settings_modal.switch_tab(GameSettingsModal.TAB_VIDEO)
			var s_vid: bool = mmv._settings_modal.get_active_tab() == GameSettingsModal.TAB_VIDEO
			mmv._settings_modal.switch_tab(GameSettingsModal.TAB_DIFFICULTY)
			var s_diff_tab: bool = mmv._settings_modal.get_active_tab() == GameSettingsModal.TAB_DIFFICULTY
			mmv._settings_modal._opt_npc_ai_difficulty.item_selected.emit(4) # tier 4
			var s_diff_set: bool = GameSettings.npc_ai_difficulty == 4 and GameSession.resolve_enemy_ai_tier(2) == 4
			mmv._settings_modal._on_reset_current_tab()
			var s_diff_reset: bool = GameSettings.npc_ai_difficulty == GameSession.NPC_AI_DIFFICULTY_AUTO and GameSession.resolve_enemy_ai_tier(2) == 2
			var mm_esc: InputEventKey = InputEventKey.new()
			mm_esc.keycode = KEY_ESCAPE
			mm_esc.pressed = true
			mmv._unhandled_input(mm_esc)
			var s_closed: bool = (not mmv._settings_modal.visible) and mmv._menu_card.visible
			_check(
				"MainMenuView left-nav unified Settings modal opens, switches Audio/Video/Difficulty tabs, updates NPC AI difficulty, and Esc returns",
				s_open and s_vid and s_diff_tab and s_diff_set and s_diff_reset and s_closed,
				"open=%s vid=%s diff=%s/%s/%s close=%s" % [str(s_open), str(s_vid), str(s_diff_tab), str(s_diff_set), str(s_diff_reset), str(s_closed)]
			)
		mm.queue_free()

	# 2. Campaign scene (fresh start + open all 3 modals)
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("valgard", "烟测佣兵团", 551122)
	GameSession.start_campaign_mode(cw)

	var camp_packed: PackedScene = load("res://scenes/campaign.tscn") as PackedScene
	_check("Load campaign.tscn", camp_packed != null, "PackedScene is null")
	var setup_for_battle: BattleSetup = null
	if camp_packed != null:
		var cv: CampaignView = camp_packed.instantiate() as CampaignView
		root.add_child(cv)
		_check("CampaignView initialized with 102 settlements", cv.campaign != null and cv.campaign.settlements.size() == 102, "settlements mismatch")
		var lm_pos_ok: bool = cv.map_mesh != null and cv.map_mesh.landmark_nodes.size() == 7
		if lm_pos_ok:
			for lid_v in cv.map_mesh.landmark_nodes.keys():
				var lrec: Dictionary = cv.map_mesh.landmark_nodes[lid_v] as Dictionary
				var lroot: Node3D = lrec["root"] as Node3D
				if Vector2(lroot.position.x, lroot.position.z).length() < 5.0:
					lm_pos_ok = false
		_check("CampaignMapMesh spawned all 7 outdoor landmarks at real world coordinates", lm_pos_ok, "landmarks missing or stacked at origin")

		# Open Party modal, Character modal (v0.10.0), Settlement modal (Village & Town tabs), and Pre-Battle Grouping modal
		cv.hud.party_modal.open_modal(cv.campaign, cv._unit_textures)
		_check("CampaignPartyModal opens cleanly", cv.hud.party_modal.visible, "party modal not visible")
		cv.hud.party_modal._inv_filter_cat = "mount"
		cv.hud.party_modal._refresh()
		cv.hud.party_modal.close_modal()

		cv.hud.character_modal.open_modal(cv.campaign, cv._unit_textures)
		_check("CampaignCharacterModal opens cleanly", cv.hud.character_modal.visible, "character modal not visible")
		cv.hud.character_modal._selected_skill_id = "tactics"
		cv.hud.character_modal._refresh()
		# Direct P <-> C hotkey switching
		var k_p: InputEventKey = InputEventKey.new()
		k_p.keycode = KEY_P
		k_p.pressed = true
		cv._unhandled_input(k_p)
		var switched_to_party: bool = cv.hud.party_modal.visible and not cv.hud.character_modal.visible
		var k_c: InputEventKey = InputEventKey.new()
		k_c.keycode = KEY_C
		k_c.pressed = true
		cv._unhandled_input(k_c)
		var switched_to_char: bool = cv.hud.character_modal.visible and not cv.hud.party_modal.visible
		_check("Direct P <-> C modal hotkey switching works", switched_to_party and switched_to_char, "to_party=%s to_char=%s" % [str(switched_to_party), str(switched_to_char)])
		_test_character_session_undo(cv)
		cv.hud.character_modal.close_modal()

		var town: CampaignSettlement = cv.campaign.get_settlement("valgard_harbor")
		cv.hud.settlement_modal.open_for_settlement(cv.campaign, town, cv._unit_textures)
		_check("CampaignSettlementModal (Town Market) opens cleanly", cv.hud.settlement_modal.visible, "town modal not visible")
		cv.hud.settlement_modal._market_cat = "trade"
		cv.hud.settlement_modal._refresh()
		cv.hud.settlement_modal._town_tab = "tavern"
		cv.hud.settlement_modal._refresh()
		cv.hud.settlement_modal._town_tab = "bounty"
		cv.hud.settlement_modal._refresh()
		cv.hud.settlement_modal.close_modal()

		var vil: CampaignSettlement = cv.campaign.get_settlement("valgard_vil_1")
		cv.hud.settlement_modal.open_for_settlement(cv.campaign, vil, cv._unit_textures)
		_check("CampaignSettlementModal (Village) opens cleanly", cv.hud.settlement_modal.visible, "village modal not visible")
		cv.hud.settlement_modal.close_modal()

		var b0: CampaignParty = cv.campaign.bandits[0]
		cv.hud.battle_group_modal.open_encounter(cv.campaign, b0, cv._unit_textures)
		_check("CampaignBattleGroupModal opens cleanly", cv.hud.battle_group_modal.visible, "battle group modal not visible")
		var sq_before_split: int = cv.hud.battle_group_modal._groups.size()
		cv.hud.battle_group_modal._split_group(0)
		_check("CampaignBattleGroupModal splits squad cleanly", cv.hud.battle_group_modal._groups.size() == sq_before_split + 1, "split did not create new squad")
		cv.hud.battle_group_modal.close_modal()

		# Verify none of the 6 kingdom realm Label3Ds are buried below terrain
		var buried_labels: int = 0
		for ch in cv.map_mesh.get_children():
			if ch is Label3D:
				var l3: Label3D = ch as Label3D
				var gh: float = cv.campaign.terrain.get_height(l3.position.x, l3.position.z)
				if l3.position.y <= gh:
					buried_labels += 1
		_check("All 6 kingdom realm labels sit above terrain", buried_labels == 0, "%d labels buried" % buried_labels)

		# Verify camera-aware sprite flip_h responds to 180-deg map rotation
		cv.campaign.player.facing = Vector2(1.0, 0.0)
		cv.cam_rig.yaw_rad = 0.0
		cv._sync_player_token(0.0)
		var flip_0: bool = (cv._player_token["sprite"] as Sprite3D).flip_h
		cv.cam_rig.yaw_rad = PI
		cv._sync_player_token(0.0)
		var flip_pi: bool = (cv._player_token["sprite"] as Sprite3D).flip_h
		_check("Party sprite flip_h adapts to 360-deg sandbox rotation", (not flip_0) and flip_pi, "flip_0=%s flip_pi=%s" % [str(flip_0), str(flip_pi)])

		# A new order must update the route immediately, even inside the geometry refresh interval.
		var player_pos: Vector2 = cv.campaign.player.pos
		var first_target: Vector2 = player_pos + Vector2(5.0, 2.0)
		var second_target: Vector2 = player_pos + Vector2(2.0, 6.0)
		cv.campaign.player.is_moving = true
		cv.campaign.player.nav_path.assign([first_target])
		cv._sync_path_visuals(0.001)
		var first_shown: bool = cv._path_line_mesh.get_surface_count() == 1 and cv._waypoint_ring.visible
		cv.campaign.player.nav_path.assign([second_target])
		cv._sync_path_visuals(0.001)
		var marker_pos: Vector3 = cv._waypoint_ring.position
		var retargeted: bool = Vector2(marker_pos.x, marker_pos.z).is_equal_approx(second_target)
		cv.campaign.stop_player()
		cv._sync_path_visuals(0.001)
		_check("Route appears, follows a new order immediately, and clears when stopped",
			first_shown and retargeted and not cv._waypoint_ring.visible and cv._path_line_mesh.get_surface_count() == 0)

		# Regression: resting lord/caravan in a town must hide its overworld token and must NOT hijack town clicks,
		# and clicking a town's high nameplate or outer footprint must resolve to the town.
		var town_s: CampaignSettlement = cv.campaign.get_settlement(cv.campaign.settlements[0].id)
		for st in cv.campaign.settlements:
			if st.kind == "town":
				town_s = st
				break
		cv.cam_rig.reset_to(town_s.pos, 32.0, 0.0, 0.0)
		var rest_c: CampaignParty = cv.campaign.caravans[0]
		rest_c.pos = town_s.pos
		rest_c.rest_timer_hours = 4.0
		cv._sync_all_overworld_tokens(0.0)
		var c_tok: Dictionary = cv._caravan_tokens.get(rest_c.id, {}) as Dictionary
		var resting_hidden: bool = (not c_tok.is_empty()) and not (c_tok["root"] as Node3D).visible
		var t_gy: float = cv.campaign.terrain.get_height(town_s.pos.x, town_s.pos.y)
		var label_screen: Vector2 = cv.cam_rig.camera.unproject_position(Vector3(town_s.pos.x, t_gy + 6.2, town_s.pos.y))
		var ally_hit_rest: Dictionary = cv._pick_friendly_party_near_screen_scored(label_screen, 42.0, 999.0)
		var settle_hit_lbl: Dictionary = cv._pick_settlement_near_screen_scored(label_screen, 46.0)
		var foot_hit: CampaignSettlement = cv._find_settlement_at_footprint(town_s.pos + Vector2(3.6, 0.0))
		_check(
			"Town nameplate/footprint picking succeeds & resting caravan cannot hijack town clicks",
			resting_hidden and ally_hit_rest["target"] == null and settle_hit_lbl["target"] == town_s and foot_hit == town_s,
			"hidden=%s ally=%s settle=%s foot=%s" % [str(resting_hidden), str(ally_hit_rest["target"]), str(settle_hit_lbl["target"]), str(foot_hit)]
		)

		_test_encyclopedia_modal(cv)
		_test_encyclopedia_jumps(cv, town_s, label_screen)
		_test_campaign_pause_menu(cv)
		_test_contextual_hints_ui(cv)

		var groups: Array[Dictionary] = cv.campaign.get_initial_battle_groups_for_player()
		var setup_locked_check: BattleSetup = cv.campaign.prepare_encounter_battle(b0.id, groups)
		_check("Lv.1 commander locks campaign battle AI takeover (<20 tactics)", setup_locked_check != null and setup_locked_check.scene_params.team0_ai_takeover_tier == 0, "expected tier 0")
		var ph_smoke: CampaignHero = cv.campaign.player.get_player_hero()
		if ph_smoke != null:
			ph_smoke.skills["tactics"] = 20
		setup_for_battle = cv.campaign.prepare_encounter_battle(b0.id, groups)
		GameSession.enter_campaign_battle(cv.campaign, setup_for_battle, b0.name_zh, "烟测战斗", Vector2.ZERO, 50.0, 0.35, 9.5)
		cv.queue_free()

	# 3. Battle scene in campaign_battle mode
	var battle_packed: PackedScene = load("res://scenes/battle.tscn") as PackedScene
	_check("Load battle.tscn", battle_packed != null, "PackedScene is null")
	if battle_packed != null and setup_for_battle != null:
		var bv: BattleView = battle_packed.instantiate() as BattleView
		root.add_child(bv)
		_check("BattleView entered campaign battle mode", bv._is_campaign_battle and bv.world != null and bv.world.squads.size() >= 2, "campaign battle init failed")
		var camp_help_txt: String = ""
		for ch in bv.hud._help_lines_vbox.get_children():
			if ch is Label:
				camp_help_txt += (ch as Label).text + "\n"
		_check(
			"Campaign BattleHUD help card hides skirmish-only B/R hints and shows retreat hint",
			camp_help_txt.find("B 战前整军") == -1 and camp_help_txt.find("R 重开") == -1 and camp_help_txt.find("撤退回大地图") >= 0,
			"help_txt=%s" % camp_help_txt
		)
		var disp_t0: String = String(setup_for_battle.team_display_names.get(0, ""))
		var disp_t1: String = String(setup_for_battle.team_display_names.get(1, ""))
		_check(
			"BattleHUD top bar shows party names instead of kingdom names",
			(not disp_t0.is_empty()) and (not disp_t1.is_empty()) and bv.hud._lbl_team0_name.text.find(disp_t0) >= 0 and bv.hud._lbl_team1_name.text.find(disp_t1) >= 0,
			"t0=(%s vs %s) t1=(%s vs %s)" % [bv.hud._lbl_team0_name.text, disp_t0, bv.hud._lbl_team1_name.text, disp_t1]
		)
		var ai_init: int = bv.world.get_ai_difficulty(0)
		bv._toggle_ai_takeover()
		var ai_on: int = bv.world.get_ai_difficulty(0)
		bv.world.step(0.05)
		bv.hud.refresh_state(bv.world, bv.selected_squad_ids, bv.paused, bv.time_scale)
		var btn_txt_on: String = bv.hud._btn_ai_takeover.text
		bv._toggle_ai_takeover()
		var ai_off: int = bv.world.get_ai_difficulty(0)
		bv.hud.refresh_state(bv.world, bv.selected_squad_ids, bv.paused, bv.time_scale)
		var btn_txt_off: String = bv.hud._btn_ai_takeover.text
		_check(
			"Live battle AI takeover toggles on/off cleanly at commander tier (T2)",
			ai_init == 0 and ai_on == 2 and ai_off == 0 and btn_txt_on.find("取消接管") >= 0 and btn_txt_off.find("AI接管·T2") >= 0,
			"init=%d on=%d off=%d txt=(%s, %s)" % [ai_init, ai_on, ai_off, btn_txt_on, btn_txt_off]
		)
		var orig_enemy_ai: int = bv.world.get_ai_difficulty(1)
		GameSettings.set_npc_ai_difficulty(5, bv.get_tree())
		bv._on_settings_npc_ai_difficulty_changed(5)
		var live_ai_5: int = bv.world.get_ai_difficulty(1)
		GameSettings.reset_difficulty_defaults(bv.get_tree())
		bv._on_settings_npc_ai_difficulty_changed(GameSession.NPC_AI_DIFFICULTY_AUTO)
		var live_ai_restored: int = bv.world.get_ai_difficulty(1)
		_check(
			"Live battle settings updates enemy NPC tactical AI difficulty and restores dynamic base tier",
			live_ai_5 == 5 and live_ai_restored == orig_enemy_ai,
			"orig=%d live5=%d restored=%d" % [orig_enemy_ai, live_ai_5, live_ai_restored]
		)
		var res: BattleResult = bv.world.build_result()
		res.finished = true
		res.winner_team = 0
		GameSession.complete_campaign_battle(res, false)
		bv.queue_free()

	# 4. Campaign scene returning from battle (campaign_return mode)
	if camp_packed != null:
		var cv_ret: CampaignView = camp_packed.instantiate() as CampaignView
		root.add_child(cv_ret)
		_check("CampaignView return debrief shown", cv_ret.hud.is_debrief_open(), "debrief modal did not open on return")
		_check(
			"CampaignView battle return preserves camera pitch/yaw/distance",
			is_equal_approx(cv_ret.cam_rig.distance, 50.0)
			and is_equal_approx(cv_ret.cam_rig.yaw_rad, 0.35)
			and is_equal_approx(cv_ret.cam_rig.pitch_offset_deg, 9.5),
			"dist=%.1f yaw=%.2f pitch=%.2f" % [cv_ret.cam_rig.distance, cv_ret.cam_rig.yaw_rad, cv_ret.cam_rig.pitch_offset_deg]
		)
		cv_ret.hud.close_debrief()
		_check("CampaignHUD debrief closes cleanly", not cv_ret.hud.is_debrief_open(), "debrief modal stayed open")

		# Regression A: far auto-resolve wipeout regroup teleport (> 8.0 units) refocuses camera AND preserves pitch/yaw/distance
		var b_wipe: CampaignParty = cv_ret.campaign.bandits[0] if not cv_ret.campaign.bandits.is_empty() else null
		# Pick an open wilderness spot (>18u from any town; (0,0) is now right beside Caelis Capital)
		var start_far: Vector2 = cv_ret.campaign.terrain.clamp_to_passable(Vector2(-48.0, -32.0))
		var wiped_far: bool = false
		if b_wipe != null:
			for _attempt in range(30):
				cv_ret.hud.close_debrief()
				cv_ret.campaign.player.pos = start_far
				cv_ret.campaign.player.target_pos = start_far
				cv_ret.campaign.player.troops = [{"unit_id": "aurelia_levy", "count": 1, "wounded": 0, "xp": 0}]
				b_wipe.pos = start_far + Vector2(1.0, 0.0)
				b_wipe.troops = [{"unit_id": "aurelia_knight", "count": 30, "wounded": 0, "xp": 0}]
				cv_ret.cam_rig.reset_to(start_far, 48.0, 0.75, 10.0)
				var wipe_groups: Array[Dictionary] = [{"unit_id": "aurelia_levy", "count": 1, "formation_id": "line", "is_commander": true}]
				cv_ret._on_encounter_auto_resolve(b_wipe.id, wipe_groups)
				if bool(cv_ret.campaign.last_debrief.get("regrouped", false)) and cv_ret.campaign.player.pos.distance_to(start_far) > 8.0:
					wiped_far = true
					break
		_check(
			"Auto-resolve far wipeout teleports player, refocuses camera & preserves pitch",
			wiped_far
			and cv_ret.cam_rig.focus_xz.distance_to(cv_ret.campaign.player.pos) < 0.05
			and cv_ret.cam_rig.target_focus_xz.distance_to(cv_ret.campaign.player.pos) < 0.05
			and is_equal_approx(cv_ret.cam_rig.distance, 48.0)
			and is_equal_approx(cv_ret.cam_rig.yaw_rad, 0.75)
			and is_equal_approx(cv_ret.cam_rig.pitch_offset_deg, 10.0)
			and is_equal_approx(cv_ret.cam_rig.target_pitch_offset_deg, 10.0)
			and cv_ret.hud.is_debrief_open(),
			"wiped=%s player=%s cam=%s dist=%.1f yaw=%.2f pitch=%.2f debrief=%s" % [
				str(wiped_far),
				str(cv_ret.campaign.player.pos),
				str(cv_ret.cam_rig.focus_xz),
				cv_ret.cam_rig.distance,
				cv_ret.cam_rig.yaw_rad,
				cv_ret.cam_rig.pitch_offset_deg,
				str(cv_ret.hud.is_debrief_open()),
			]
		)
		cv_ret.hud.close_debrief()

		# Regression B: short-distance wipeout regroup (<= 8.0 units from nearest town) with camera panned away MUST STILL refocus camera
		var nearest_town: CampaignSettlement = cv_ret.campaign.get_settlement("valgard_harbor")
		var regroup_spot: Vector2 = cv_ret.campaign.terrain.clamp_to_passable(nearest_town.pos + Vector2(0.0, 5.0)) if nearest_town != null else start_far
		var start_near: Vector2 = cv_ret.campaign.terrain.clamp_to_passable(regroup_spot + Vector2(3.0, 0.0))
		var cam_panned_away: Vector2 = cv_ret.cam_rig._clamp_xz(start_near + Vector2(30.0, 15.0))
		var wiped_near: bool = false
		if b_wipe != null and nearest_town != null:
			for _attempt in range(30):
				cv_ret.hud.close_debrief()
				cv_ret.campaign.player.pos = start_near
				cv_ret.campaign.player.target_pos = start_near
				cv_ret.campaign.player.troops = [{"unit_id": "aurelia_levy", "count": 1, "wounded": 0, "xp": 0}]
				b_wipe.pos = start_near + Vector2(1.0, 0.0)
				b_wipe.troops = [{"unit_id": "aurelia_knight", "count": 30, "wounded": 0, "xp": 0}]
				cv_ret.cam_rig.reset_to(cam_panned_away, 56.0, -0.45, -8.0)
				var near_groups: Array[Dictionary] = [{"unit_id": "aurelia_levy", "count": 1, "formation_id": "line", "is_commander": true}]
				cv_ret._on_encounter_auto_resolve(b_wipe.id, near_groups)
				if bool(cv_ret.campaign.last_debrief.get("regrouped", false)):
					wiped_near = true
					break
		_check(
			"Auto-resolve short-distance wipeout (<=8m) still refocuses panned camera via regrouped flag",
			wiped_near
			and cv_ret.campaign.player.pos.distance_to(start_near) <= 8.0
			and cv_ret.cam_rig.focus_xz.distance_to(cv_ret.campaign.player.pos) < 0.05
			and cv_ret.cam_rig.target_focus_xz.distance_to(cv_ret.campaign.player.pos) < 0.05
			and is_equal_approx(cv_ret.cam_rig.distance, 56.0)
			and is_equal_approx(cv_ret.cam_rig.yaw_rad, -0.45)
			and is_equal_approx(cv_ret.cam_rig.pitch_offset_deg, -8.0),
			"wiped_near=%s move_dist=%.2f player=%s cam=%s pitch=%.2f" % [
				str(wiped_near),
				cv_ret.campaign.player.pos.distance_to(start_near),
				str(cv_ret.campaign.player.pos),
				str(cv_ret.cam_rig.focus_xz),
				cv_ret.cam_rig.pitch_offset_deg,
			]
		)
		cv_ret.hud.close_debrief()

		# Regression C: normal non-teleport auto-resolve victory does not yank camera focus or pitch
		var b_win: CampaignParty = cv_ret.campaign.bandits[0] if not cv_ret.campaign.bandits.is_empty() else null
		var cam_offset_focus: Vector2 = cv_ret.cam_rig._clamp_xz(cv_ret.campaign.player.pos + Vector2(6.0, 0.0))
		if b_win != null:
			cv_ret.campaign.player.troops = [{"unit_id": "aurelia_knight", "count": 25, "wounded": 0, "xp": 0}]
			b_win.pos = cv_ret.campaign.player.pos + Vector2(1.0, 0.0)
			b_win.troops = [{"unit_id": "aurelia_levy", "count": 2, "wounded": 0, "xp": 0}]
			cv_ret.cam_rig.reset_to(cam_offset_focus, 48.0, 0.75, 6.5)
			var win_groups: Array[Dictionary] = [{"unit_id": "aurelia_knight", "count": 25, "formation_id": "wedge", "is_commander": true}]
			cv_ret._on_encounter_auto_resolve(b_win.id, win_groups)
		_check(
			"Auto-resolve victory without teleport preserves camera focus & pitch",
			b_win != null
			and not bool(cv_ret.campaign.last_debrief.get("regrouped", true))
			and cv_ret.cam_rig.focus_xz.distance_to(cam_offset_focus) < 0.05
			and is_equal_approx(cv_ret.cam_rig.pitch_offset_deg, 6.5)
			and cv_ret.hud.is_debrief_open(),
			"cam=%s expected=%s pitch=%.2f" % [str(cv_ret.cam_rig.focus_xz), str(cam_offset_focus), cv_ret.cam_rig.pitch_offset_deg]
		)
		cv_ret.hud.close_debrief()

		# Regression D: invalid auto-resolve (nonexistent bandit) returns cleanly without opening debrief or yanking camera
		cv_ret.cam_rig.reset_to(cam_offset_focus, 48.0, 0.75, 6.5)
		cv_ret._on_encounter_auto_resolve("nonexistent_bandit_id", [])
		_check(
			"Invalid auto-resolve exits cleanly without debrief or camera jump",
			not cv_ret.hud.is_debrief_open() and cv_ret.cam_rig.focus_xz.distance_to(cam_offset_focus) < 0.05,
			"debrief=%s cam=%s" % [str(cv_ret.hud.is_debrief_open()), str(cv_ret.cam_rig.focus_xz)]
		)

		# Regression E: LMB drag rotates sandbox camera & Warband upgrade batch modifiers (Ctrl=All, Shift=5, plain=1)
		var yaw_before: float = cv_ret.cam_rig.target_yaw_rad
		var lmb_down: InputEventMouseButton = InputEventMouseButton.new()
		lmb_down.button_index = MOUSE_BUTTON_LEFT
		lmb_down.pressed = true
		cv_ret.cam_rig._unhandled_input(lmb_down)
		var drag_ev: InputEventMouseMotion = InputEventMouseMotion.new()
		drag_ev.relative = Vector2(30.0, 4.0)
		cv_ret.cam_rig._unhandled_input(drag_ev)
		var lmb_up: InputEventMouseButton = InputEventMouseButton.new()
		lmb_up.button_index = MOUSE_BUTTON_LEFT
		lmb_up.pressed = false
		cv_ret.cam_rig._input(lmb_up)
		_check(
			"CampaignCamera LMB drag rotates sandbox cleanly",
			cv_ret.cam_rig.was_lmb_rotate_drag() and not is_equal_approx(cv_ret.cam_rig.target_yaw_rad, yaw_before) and not cv_ret.cam_rig._is_rotating,
			"drag=%s yaw=%.3f->%.3f rot=%s" % [str(cv_ret.cam_rig.was_lmb_rotate_drag()), yaw_before, cv_ret.cam_rig.target_yaw_rad, str(cv_ret.cam_rig._is_rotating)]
		)
		var mod_ok: bool = (
			CampaignPartyModal.resolve_upgrade_batch_count(12, false, false) == 1
			and CampaignPartyModal.resolve_upgrade_batch_count(12, false, true) == 5
			and CampaignPartyModal.resolve_upgrade_batch_count(3, false, true) == 3
			and CampaignPartyModal.resolve_upgrade_batch_count(12, true, false) == 12
			and CampaignPartyModal.resolve_upgrade_batch_count(12, true, true) == 12
		)
		_check("Warband upgrade modifiers (Click=1, Shift=5, Ctrl=All)", mod_ok, "modifier batch count mismatch")
		cv_ret.queue_free()

	# 5. Battle scene in default custom skirmish mode + Tactics AI takeover lock/tier gate
	GameSession.start_skirmish_mode()
	if battle_packed != null:
		var bv_skirm: BattleView = battle_packed.instantiate() as BattleView
		root.add_child(bv_skirm)
		_check("BattleView skirmish mode preserved", not bv_skirm._is_campaign_battle and bv_skirm.world != null, "skirmish init failed")
		# Locked campaign takeover must refuse toggle; unlocked T3 takeover must activate T3
		bv_skirm.current_params.team0_ai_tier = 0
		bv_skirm.current_params.team0_ai_takeover_tier = 0
		bv_skirm.current_params.team0_ai_lock_reason_zh = "主帅战术 Lv.10，需达到 Lv.25 解锁"
		bv_skirm._toggle_ai_takeover()
		var locked_ok: bool = (bv_skirm.world.get_ai_difficulty(0) == 0)
		bv_skirm.current_params.team0_ai_takeover_tier = 3
		bv_skirm.current_params.team0_ai_lock_reason_zh = ""
		bv_skirm._toggle_ai_takeover()
		var t3_ok: bool = (bv_skirm.world.get_ai_difficulty(0) == 3)
		bv_skirm._toggle_ai_takeover()
		var off_ok: bool = (bv_skirm.world.get_ai_difficulty(0) == 0)
		_check("BattleView AI takeover enforces lock and commander tier", locked_ok and t3_ok and off_ok, "locked=%s t3=%s off=%s" % [str(locked_ok), str(t3_ok), str(off_ok)])
		bv_skirm.queue_free()

	# 6. Global UIAudio autoload hooks buttons across scenes & respects silent opt-out
	var ui_audio: Node = root.get_node_or_null("UIAudio")
	var ui_streams: Array = ui_audio.get("_streams") as Array if ui_audio != null else []
	var click_ok: bool = false
	if ui_audio != null and ui_streams.size() == 2:
		ui_audio.set("_last_play_ms", -99999)
		var next_before: int = int(ui_audio.get("_next_player"))
		var probe_btn: Button = UITheme.make_button("Probe", Vector2(40.0, 24.0), 12)
		root.add_child(probe_btn)
		probe_btn.pressed.emit()
		var after_click: int = int(ui_audio.get("_next_player"))
		probe_btn.queue_free()

		ui_audio.set("_last_play_ms", -99999)
		var silent_btn: Button = UITheme.make_button("Silent", Vector2(40.0, 24.0), 12)
		silent_btn.set_meta("ui_audio_silent", true)
		root.add_child(silent_btn)
		silent_btn.pressed.emit()
		var after_silent: int = int(ui_audio.get("_next_player"))
		silent_btn.queue_free()
		click_ok = (after_click != next_before) and (after_silent == after_click)
	_check("UIAudio autoload loads click SFX, hooks buttons & obeys silent opt-out", click_ok, "ui_audio=%s streams=%d" % [str(ui_audio), ui_streams.size()])

	# 7. UIAudio loads the 3 restrained UI/diplomacy foley cues & BgmManager supports multi-track playlists
	var sfx_cues_loaded: Array = ui_audio.call("get_loaded_sfx_cues") as Array if ui_audio != null else []
	var sfx_play_ok: bool = false
	if ui_audio != null and sfx_cues_loaded.size() == 3:
		var sfx_before: int = int(ui_audio.get("_next_sfx_player"))
		var fired: bool = bool(ui_audio.call("play_sfx", "sfx_save_quill"))
		var sfx_after: int = int(ui_audio.get("_next_sfx_player"))
		sfx_play_ok = fired and (sfx_after != sfx_before)
	_check("UIAudio loads the 3 restrained UI foley cues and plays via SFX pool", sfx_play_ok, "loaded=%d" % sfx_cues_loaded.size())

	var bgm_mgr: Node = root.get_node_or_null("BgmManager")
	var bgm_chains_ok: bool = false
	if bgm_mgr != null:
		var v_menu: Array = bgm_mgr.call("resolve_track_variants", "main_menu") as Array
		var v_camp: Array = bgm_mgr.call("resolve_track_variants", "campaign_field") as Array
		var v_war: Array = bgm_mgr.call("resolve_track_variants", "campaign_war") as Array
		var v_bat: Array = bgm_mgr.call("resolve_track_variants", "battle_field") as Array
		var v_siege: Array = bgm_mgr.call("resolve_track_variants", "battle_siege") as Array
		var v_crown: Array = bgm_mgr.call("resolve_track_variants", "crown_triumph") as Array
		var has_main: bool = bool(bgm_mgr.call("has_dedicated_track", "main_menu"))
		# Verify multi-track variant picker avoids repeating the currently playing track
		var fake_pool: Array[String] = ["bgm_campaign_field", "bgm_campaign_field_02", "bgm_campaign_field_03"]
		var next_pick: String = String(bgm_mgr.call("_pick_variant_for_context", "campaign_field", fake_pool, false, "bgm_campaign_field"))
		bgm_chains_ok = (not v_menu.is_empty() and not v_camp.is_empty() and not v_war.is_empty()
			and not v_bat.is_empty() and not v_siege.is_empty() and not v_crown.is_empty()
			and has_main and next_pick != "bgm_campaign_field" and fake_pool.has(next_pick))
	_check("BgmManager resolves core contexts and rotates multi-track playlists without repeat", bgm_chains_ok)
	GameSession.clear_all()

func _test_encyclopedia_modal(view: CampaignView) -> void:
	var modal: CampaignEncyclopediaModal = view.hud.encyclopedia_modal
	var key: InputEventKey = InputEventKey.new()
	key.keycode = KEY_N
	key.pressed = true
	view._unhandled_input(key)
	_check("N opens the campaign encyclopedia", modal.visible and view.hud.is_any_modal_open())
	var clock: float = view.campaign.campaign_hours
	view.campaign.set_waiting_in_camp(true)
	view._process(0.13)
	_check("The encyclopedia pauses the map", is_equal_approx(view.campaign.campaign_hours, clock))
	key.keycode = KEY_ESCAPE
	view._unhandled_input(key)
	view._process(0.13)
	_check("Escape closes the encyclopedia and restores map time", not modal.visible and view.campaign.campaign_hours > clock)
	view.campaign.set_waiting_in_camp(false)

	var entry: Button = view.hud.find_child("EncyclopediaButton", true, false) as Button
	if entry != null:
		entry.pressed.emit()
	_check("The encyclopedia opens from the campaign action row", modal.visible)
	var model: CampaignEncyclopedia = CampaignEncyclopedia.new()
	model.configure(view.campaign.registry)
	var opened: bool = true
	for category: Dictionary in model.get_categories():
		var entries: Array[Dictionary] = model.get_entries(String(category.get("id", "")))
		if entries.is_empty():
			continue
		var row: Dictionary = entries.front()
		var first: String = String(row.get("key", ""))
		modal.open_entry(first)
		opened = opened and modal.current_entry_key() == first
	_check("The first entry in each encyclopedia category renders", opened)
	modal.open_entry("settlement:aurelia_capital")
	var clicked: bool = false
	for item: Node in modal.find_children("*", "RichTextLabel", true, false):
		var rich: RichTextLabel = item as RichTextLabel
		var name: String = String(view.campaign.registry.get_faction("aurelia").get("name_zh", ""))
		if not name.is_empty() and rich.get_parsed_text().strip_edges() == name:
			rich.meta_clicked.emit("kingdom:aurelia")
			clicked = modal.current_entry_key() == "kingdom:aurelia"
			break
	modal.go_back()
	_check("Encyclopedia links open a page and Back restores the previous page",
		clicked and modal.current_entry_key() == "settlement:aurelia_capital")
	modal.open_entry("settlement:aurelia_capital")
	var bookmark: Button = modal.find_child("EncyclopediaBookmarkToggle", true, false) as Button
	if bookmark != null:
		bookmark.pressed.emit()
	_check("The encyclopedia star updates the campaign's bookmarks",
		view.campaign.encyclopedia_bookmarks.has("settlement:aurelia_capital"))
	modal.open_entry("chronicle:all")
	_check("The chronicle has its own browsable page", modal.current_entry_key() == "chronicle:all")
	modal.close_modal()
	view._open_kingdom_modal()
	key.keycode = KEY_N
	view._unhandled_input(key)
	_check("N does not replace an existing campaign modal", not modal.visible and view.hud.kingdom_modal.visible)
	view.hud.kingdom_modal.close_modal()

func _test_encyclopedia_jumps(view: CampaignView, town: CampaignSettlement, screen_pos: Vector2) -> void:
	var hud: CampaignHUD = view.hud
	var modal: CampaignEncyclopediaModal = hud.encyclopedia_modal
	var world: CampaignWorld = view.campaign
	var escape: InputEventKey = InputEventKey.new()
	escape.keycode = KEY_ESCAPE
	escape.pressed = true
	var lord: CampaignParty = world.get_lord("lord_aurelia_1")
	hud.lord_dialogue_modal.open_for_lord(world, lord, {})
	var speech: String = hud.lord_dialogue_modal._speech.text
	var lord_button: Button = hud.lord_dialogue_modal.find_child("LordEncyclopediaButton", true, false) as Button
	var opened: bool = _open_encyclopedia_from(lord_button, modal, "hero:" + lord.id)
	view._unhandled_input(escape)
	_check("The lord dialogue opens a person page and Escape preserves its dialogue",
		opened and not modal.visible and hud.lord_dialogue_modal.visible and hud.lord_dialogue_modal._speech.text == speech)
	hud.lord_dialogue_modal.close_modal()

	hud.settlement_modal.open_for_settlement(world, town, {})
	hud.settlement_modal._open_settlement_tab("tavern")
	var town_button: Button = hud.settlement_modal.find_child("SettlementEncyclopediaButton", true, false) as Button
	opened = _open_encyclopedia_from(town_button, modal, "settlement:" + town.id)
	view._unhandled_input(escape)
	_check("The settlement jump preserves its original tavern tab after Escape",
		opened and not modal.visible and hud.settlement_modal.visible and hud.settlement_modal._town_tab == "tavern")
	hud.settlement_modal.close_modal()

	view._open_party_modal()
	var stack: Dictionary = world.player.troops[0]
	var unit: String = String(stack.get("unit_id", ""))
	var troop_button: Button = hud.party_modal.find_child("TroopEncyclopedia_" + unit, true, false) as Button
	opened = _open_encyclopedia_from(troop_button, modal, "unit:" + unit)
	view._unhandled_input(escape)
	_check("Troop rows open the selected troop article and preserve the roster", opened and hud.party_modal.visible)
	hud.party_modal.close_modal()

	view._open_kingdom_modal()
	var polity_button: Button = hud.kingdom_modal.find_child("KingdomEncyclopedia_aurelia", true, false) as Button
	opened = _open_encyclopedia_from(polity_button, modal, "kingdom:aurelia")
	view._unhandled_input(escape)
	_check("The kingdom table opens the corresponding article and preserves the panel", opened and hud.kingdom_modal.visible)
	hud.kingdom_modal.close_modal()

	world.player.is_moving = true
	var route: Vector2 = world.player.pos + Vector2(5.0, 1.0)
	world.player.target_pos = route
	world.player.nav_path.assign([route])
	var old_party: String = world.player.target_party_id
	var old_encounter: String = world.pending_encounter_bandit_id
	var old_site: String = world.pending_settlement_id
	var click: InputEventMouseButton = InputEventMouseButton.new()
	click.position = screen_pos
	click.button_index = MOUSE_BUTTON_LEFT
	click.alt_pressed = true
	click.pressed = true
	view._unhandled_input(click)
	var targeted: bool = modal.visible and modal.current_entry_key() == "settlement:" + town.id
	click.pressed = false
	click.alt_pressed = false
	view._input(click)
	_check("Alt+left-click jumps to a settlement and consumes release even if Alt is released first",
		targeted and not view._encyclopedia_pointer_captured and world.player.is_moving
		and world.player.nav_path == [route] and world.player.target_pos == route
		and world.player.target_party_id == old_party and world.pending_encounter_bandit_id == old_encounter
		and world.pending_settlement_id == old_site)
	modal.close_modal()

	var player_pos: Vector2 = world.player.pos
	var lord_pos: Vector2 = lord.pos
	var lord_rest: float = lord.rest_timer_hours
	world.player.pos = town.pos
	lord.pos = world.terrain.clamp_to_passable(town.pos + Vector2(10.0, 7.0))
	lord.rest_timer_hours = 0.0
	view.cam_rig.reset_to(lord.pos, 34.0, 0.0, 0.0)
	var ground: float = world.terrain.get_height(lord.pos.x, lord.pos.y)
	click.position = view.cam_rig.camera.unproject_position(Vector3(lord.pos.x, ground + 2.4, lord.pos.y))
	click.alt_pressed = true
	click.pressed = true
	view._unhandled_input(click)
	click.pressed = false
	view._input(click)
	_check("Alt+left-click opens a spotted lord's article without issuing an encounter",
		modal.visible and modal.current_entry_key() == "hero:" + lord.id and world.player.nav_path == [route]
		and world.player.target_party_id == old_party and world.pending_encounter_bandit_id == old_encounter)
	modal.close_modal()
	lord.pos = lord_pos
	lord.rest_timer_hours = lord_rest
	world.player.pos = player_pos
	world.stop_player()


func _open_encyclopedia_from(button: Button, modal: CampaignEncyclopediaModal, key: String) -> bool:
	if button == null or not button.visible or button.disabled:
		return false
	button.pressed.emit()
	return modal.visible and modal.current_entry_key() == key


func _find_first_button_with_text(root_node: Node, exact_text: String) -> Button:
	if root_node is Button and (root_node as Button).text == exact_text and not (root_node as Button).disabled:
		return root_node as Button
	for ch in root_node.get_children():
		var found: Button = _find_first_button_with_text(ch, exact_text)
		if found != null:
			return found
	return null


func _test_character_session_undo(cv: CampaignView) -> void:
	var cm: CampaignCharacterModal = cv.hud.character_modal
	var ph: CampaignHero = cv.campaign.player.get_player_hero()
	if ph == null:
		return
	var orig_attr_pts: int = ph.attribute_points
	var orig_foc_pts: int = ph.focus_points
	var orig_vigor: int = ph.get_attribute("vigor")
	var orig_prow_foc: int = ph.get_focus("prowess")
	var orig_prow_lv: int = ph.get_skill("prowess")
	var orig_perk: String = ph.get_selected_perk("prowess", 25)

	ph.attribute_points += 2
	ph.focus_points += 1
	ph.skills["prowess"] = 30
	cm.open_modal(cv.campaign, cv._unit_textures, ph.id)
	cm._selected_skill_id = "prowess"
	cm._refresh()

	var btn_attr: Button = _find_first_button_with_text(cm._skills_vbox, "+1 属性")
	if btn_attr != null:
		btn_attr.pressed.emit()
	var btn_foc: Button = _find_first_button_with_text(cm._skills_vbox, "+专注")
	if btn_foc != null:
		btn_foc.pressed.emit()
	var btn_perk: Button = _find_first_button_with_text(cm._detail_vbox, "选择此专精")
	if btn_perk != null:
		btn_perk.pressed.emit()

	var after_spend_ok: bool = (
		cm.get_session_undo_count() == 3
		and ph.get_attribute("vigor") == orig_vigor + 1
		and ph.get_focus("prowess") == orig_prow_foc + 1
		and not ph.get_selected_perk("prowess", 25).is_empty()
		and not cm._btn_undo.disabled
	)

	var u1: bool = cm.undo_last_session_edit()
	var u2: bool = cm.undo_last_session_edit()
	var u3: bool = cm.undo_last_session_edit()
	var u4: bool = cm.undo_last_session_edit()
	var after_undo_ok: bool = (
		u1 and u2 and u3 and not u4
		and cm.get_session_undo_count() == 0
		and ph.get_attribute("vigor") == orig_vigor
		and ph.get_focus("prowess") == orig_prow_foc
		and ph.get_selected_perk("prowess", 25) == orig_perk
		and ph.attribute_points == orig_attr_pts + 2
		and ph.focus_points == orig_foc_pts + 1
		and cm._btn_undo.disabled
	)

	# Spend again, then close & reopen modal -> previous session edit must be locked and NOT undoable.
	var btn_attr2: Button = _find_first_button_with_text(cm._skills_vbox, "+1 属性")
	if btn_attr2 != null:
		btn_attr2.pressed.emit()
	var spent_before_close: bool = cm.get_session_undo_count() == 1 and ph.get_attribute("vigor") == orig_vigor + 1
	cm.close_modal()
	cm.open_modal(cv.campaign, cv._unit_textures, ph.id)
	var locked_after_reopen: bool = (
		cm.get_session_undo_count() == 0
		and not cm.undo_last_session_edit()
		and ph.get_attribute("vigor") == orig_vigor + 1
		and cm._btn_undo.disabled
	)

	_check(
		"CampaignCharacterModal session-only undo reverts current edits and locks after closing",
		after_spend_ok and after_undo_ok and spent_before_close and locked_after_reopen,
		"spend=%s undo=%s pre_close=%s locked=%s" % [str(after_spend_ok), str(after_undo_ok), str(spent_before_close), str(locked_after_reopen)]
	)

	# Restore clean hero state for subsequent smoke checks
	ph.attributes["vigor"] = orig_vigor
	ph.attribute_points = orig_attr_pts
	ph.focus_points = orig_foc_pts
	ph.skills["prowess"] = orig_prow_lv
	cm._refresh()


func _test_campaign_pause_menu(cv: CampaignView) -> void:
	var pm: CampaignPauseMenuModal = cv.hud.pause_menu_modal
	if pm == null:
		_check("CampaignPauseMenuModal exists", false, "pause_menu_modal is null")
		return
	var k_esc: InputEventKey = InputEventKey.new()
	k_esc.keycode = KEY_ESCAPE
	k_esc.pressed = true

	# 1. Esc on open overworld opens Pause Menu on main view
	cv._unhandled_input(k_esc)
	var opened_main: bool = pm.visible and pm.get_current_view() == CampaignPauseMenuModal.VIEW_MAIN and cv.hud.is_any_modal_open()

	# 2. Audio sub-view: adjust master/sfx & Esc steps back to main view
	pm._switch_view(CampaignPauseMenuModal.VIEW_AUDIO)
	var in_audio: bool = pm.get_current_view() == CampaignPauseMenuModal.VIEW_AUDIO
	pm._sl_master.value = 72.0
	pm._sl_sfx.value = 64.0
	var audio_updated: bool = is_equal_approx(GameSettings.master_volume, 0.72) and is_equal_approx(GameSettings.sfx_volume, 0.64)
	cv._unhandled_input(k_esc)
	var audio_esc_back: bool = pm.visible and pm.get_current_view() == CampaignPauseMenuModal.VIEW_MAIN

	# 3. Video sub-view: change battle size limit -> syncs campaign & Esc steps back to main view
	var prev_bsz: int = cv.campaign.get_battle_size_limit()
	pm._switch_view(CampaignPauseMenuModal.VIEW_VIDEO)
	var in_video: bool = pm.get_current_view() == CampaignPauseMenuModal.VIEW_VIDEO
	pm._opt_battle_size.item_selected.emit(2) # 800
	var video_updated: bool = cv.campaign.get_battle_size_limit() == 800 and GameSettings.battle_size_limit == 800
	cv._unhandled_input(k_esc)
	var video_esc_back: bool = pm.visible and pm.get_current_view() == CampaignPauseMenuModal.VIEW_MAIN

	# 3b. Difficulty sub-view: adjust NPC tactical AI difficulty & Esc steps back to main view
	pm._switch_view(CampaignPauseMenuModal.VIEW_DIFFICULTY)
	var in_diff: bool = pm.get_current_view() == CampaignPauseMenuModal.VIEW_DIFFICULTY
	pm._opt_npc_ai_difficulty.item_selected.emit(5) # 5-传奇
	var diff_updated: bool = GameSettings.npc_ai_difficulty == 5 and GameSession.resolve_enemy_ai_tier(1) == 5
	cv._unhandled_input(k_esc)
	var diff_esc_back: bool = pm.visible and pm.get_current_view() == CampaignPauseMenuModal.VIEW_MAIN

	# 4. Save/Load modal opens cleanly from Pause Menu; Esc closes Save/Load first, then next Esc closes Pause Menu
	pm.save_load_requested.emit()
	var save_opened: bool = cv.hud.save_load_modal != null and cv.hud.save_load_modal.visible and pm.visible
	cv._unhandled_input(k_esc)
	var save_closed_pm_kept: bool = (not cv.hud.save_load_modal.visible) and pm.visible
	cv._unhandled_input(k_esc)
	var pm_closed: bool = not pm.visible

	# Restore defaults so later tests run untouched
	GameSettings.reset_audio_defaults(cv.get_tree())
	GameSettings.reset_difficulty_defaults(cv.get_tree())
	GameSettings.set_battle_size_limit(prev_bsz, cv.get_tree())
	cv.campaign.set_battle_size_limit(prev_bsz)

	_check(
		"Overworld Esc opens CampaignPauseMenuModal with Audio/Video/Difficulty settings, Save/Load, and layered Esc",
		opened_main and in_audio and audio_updated and audio_esc_back and in_video and video_updated and video_esc_back and in_diff and diff_updated and diff_esc_back and save_opened and save_closed_pm_kept and pm_closed,
		"open=%s aud=%s/%s/%s vid=%s/%s/%s diff=%s/%s/%s save=%s/%s close=%s" % [
			str(opened_main), str(in_audio), str(audio_updated), str(audio_esc_back),
			str(in_video), str(video_updated), str(video_esc_back),
			str(in_diff), str(diff_updated), str(diff_esc_back),
			str(save_opened), str(save_closed_pm_kept), str(pm_closed),
		]
	)


func _test_contextual_hints_ui(cv: CampaignView) -> void:
	var hud: CampaignHUD = cv.hud
	var cw: CampaignWorld = cv.campaign
	var orig_prefs: Dictionary = cw.hints.export_prefs()
	cw.hints.enabled = true
	cw.hints.reset_all()

	# 1. Core HUD anchors registered and speed breakdown tooltip populated
	var core_anchors: Array[String] = [
		"btn_party", "btn_character", "btn_quests", "btn_kingdom",
		"btn_encyclopedia", "speed_label", "food_label", "gold_label",
	]
	var anchors_ok: bool = true
	for aid: String in core_anchors:
		if hud.get_anchor(aid) == null:
			anchors_ok = false
	hud.refresh_hud(cw, cv.cam_rig.focus_xz)
	var spd_tip_ok: bool = (
		hud._lbl_speed != null
		and hud._lbl_speed.tooltip_text.find("行军速度") != -1
		and hud._lbl_drawer_speed != null
		and hud._lbl_drawer_speed.tooltip_text.find("行军速度") != -1
	)
	_check("CampaignHUD registers core hint anchors and speed breakdown tooltips", anchors_ok and spd_tip_ok, "anchors=%s spd_tip=%s" % [str(anchors_ok), str(spd_tip_ok)])

	# 2. Settlement inline banner + village/tavern/market hooks + anchors
	var vil: CampaignSettlement = cw.get_settlement("valgard_vil_1")
	hud.settlement_modal.open_for_settlement(cw, vil, cv._unit_textures)
	var vil_queued: bool = cw.hints.is_queued("village_recruit")
	var vil_anchor_ok: bool = hud.get_anchor("settlement.recruit_card") != null
	cv._poll_contextual_hints(true)
	var inline_shown: bool = hud.settlement_modal.has_active_inline_hint()
	if inline_shown:
		hud.settlement_modal._hint_banner._btn_dismiss.pressed.emit()
	var vil_seen_ok: bool = cw.hints.seen.has("village_recruit")
	hud.settlement_modal.close_modal()

	var town: CampaignSettlement = cw.get_settlement("valgard_harbor")
	hud.settlement_modal.open_for_settlement(cw, town, cv._unit_textures)
	hud.settlement_modal._open_settlement_tab("tavern")
	var tav_ok: bool = cw.hints.is_queued("tavern_first") and hud.get_anchor("settlement.tavern_ransom") != null
	hud.settlement_modal._open_settlement_tab("market")
	var mkt_ok: bool = cw.hints.is_queued("market_first")
	hud.settlement_modal.close_modal()
	_check(
		"Settlement modal hooks village/tavern/market hints, anchors, and inline banner",
		vil_queued and vil_anchor_ok and inline_shown and vil_seen_ok and tav_ok and mkt_ok,
		"vq=%s va=%s inl=%s vs=%s tav=%s mkt=%s" % [str(vil_queued), str(vil_anchor_ok), str(inline_shown), str(vil_seen_ok), str(tav_ok), str(mkt_ok)]
	)

	# 3. Party upgrade anchor & lord dialogue hook
	hud.party_modal.open_modal(cw, cv._unit_textures)
	var party_up_anchor_ok: bool = hud.get_anchor("party.upgrade_button") != null
	hud.party_modal.close_modal()
	var lord: CampaignParty = cw.get_lord("lord_aurelia_1")
	hud.lord_dialogue_modal.open_for_lord(cw, lord, {})
	var lord_hook_ok: bool = cw.hints.is_queued("lord_met_first")
	hud.lord_dialogue_modal.close_modal()
	_check("Party modal upgrade anchor and Lord Dialogue hint hook work", party_up_anchor_ok and lord_hook_ok, "up=%s lord=%s" % [str(party_up_anchor_ok), str(lord_hook_ok)])

	# 4. H-key panel recent hints + Pause menu gameplay toggle & 2-step reset
	hud.toggle_controls_hint()
	var h_has_recent: bool = hud._recent_hints_vbox != null and hud._recent_hints_vbox.get_child_count() >= 1
	hud.close_controls_hint()

	var pm: CampaignPauseMenuModal = hud.pause_menu_modal
	pm.open_modal(cw)
	pm._switch_view(CampaignPauseMenuModal.VIEW_GAMEPLAY)
	var gp_view_ok: bool = pm.get_current_view() == CampaignPauseMenuModal.VIEW_GAMEPLAY
	pm._chk_hints_enabled.button_pressed = false
	var toggled_off: bool = not cw.hints.enabled
	pm._chk_hints_enabled.button_pressed = true
	pm._btn_hints_reset.pressed.emit() # Step 1: arm
	var armed_still_seen: bool = cw.hints.seen.has("village_recruit")
	pm._btn_hints_reset.pressed.emit() # Step 2: confirm reset
	var reset_cleared: bool = cw.hints.seen.is_empty() and cw.hints.muted_groups.is_empty()
	pm.close_modal()
	_check(
		"H-key recent hints & Pause Menu Gameplay hints toggle / 2-step reset work",
		h_has_recent and gp_view_ok and toggled_off and armed_still_seen and reset_cleared,
		"h=%s gp=%s off=%s arm=%s clr=%s" % [str(h_has_recent), str(gp_view_ok), str(toggled_off), str(armed_still_seen), str(reset_cleared)]
	)

	# Restore original hint prefs without leaving test artifacts
	cw.hints.apply_prefs(orig_prefs)
