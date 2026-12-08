extends SceneTree
## Round 4 Audit Regression Suite:
## Verifies the final 10 audit items (SIM-10, SIM-11, SIM-13, SIM-14, SIM-15, SIM-16, SIM-17, SIM-18, AI-06, AI-07).
## Run: Godot_v4.7.2-stable_win64_console.exe --headless --path . -s res://tests/test_round4_regressions.gd

var _passed: int = 0
var _failed: int = 0
var _reg: DataRegistry = null


func _initialize() -> void:
	_run.call_deferred()


func _check(label: String, ok: bool, detail: String = "") -> void:
	if ok:
		_passed += 1
		print("[PASS] %s" % label)
	else:
		_failed += 1
		print("[FAIL] %s :: %s" % [label, detail])


func _run() -> void:
	_reg = DataRegistry.new()
	if not _reg.load_all():
		_check("DataRegistry loads cleanly", false, "load_all() failed")
		quit(1)
		return

	_test_sim10_overlapping_separation_and_frontal_dot()
	_test_sim11_hero_cleave_siege_wall_elevation()
	_test_sim13_infantry_charge_mult_opening_impact()
	_test_sim14_sim18_thrown_high_ground_and_bow_straggler_cap()
	_test_sim15_tutorial_campaign_only_victory_hint()
	_test_sim16_campaign_battle_siege_deployment()
	_test_sim17_horse_archer_detect_radius_gated()
	_test_ai06_allied_ai_team_awareness_without_player_command()
	_test_ai07_hold_infantry_ignores_ha_bait_and_pike_brace()
	_test_sim18_hygiene_and_boundary_guards()
	_test_ranged_hillside_arc_clearance()

	print("")
	print("SUMMARY: %d / %d PASSED (%d FAILED)" % [_passed, _passed + _failed, _failed])
	quit(0 if _failed == 0 else 1)


func _make_field_world(squads_spec: Array[Dictionary], seed_val: int = 202640, team_mods: Dictionary = {}) -> BattleWorld:
	var setup: BattleSetup = BattleSetup.new()
	setup.terrain_seed = seed_val
	setup.scene_params.ruggedness = 0.0
	setup.scene_params.forest_density = 0.0
	setup.scene_params.has_river = false
	setup.team_factions = {0: "aurelia", 1: "greystone"}
	setup.scene_params.team0_ai_tier = 0
	setup.scene_params.team1_ai_tier = 0
	setup.squads = squads_spec
	setup.team_modifiers = team_mods
	var w: BattleWorld = BattleWorld.new()
	w.initialize(setup, _reg, false)
	return w


func _make_siege_world(squads_spec: Array[Dictionary], seed_val: int = 202641, team_mods: Dictionary = {}) -> BattleWorld:
	var setup: BattleSetup = BattleSetup.new()
	setup.terrain_seed = seed_val
	setup.scene_params.battle_mode = "siege"
	setup.scene_params.siege_tier = 2
	setup.scene_params.ruggedness = 0.0
	setup.scene_params.forest_density = 0.0
	setup.scene_params.has_river = false
	setup.team_factions = {0: "aurelia", 1: "greystone"}
	setup.scene_params.team0_ai_tier = 0
	setup.scene_params.team1_ai_tier = 0
	setup.squads = squads_spec
	setup.team_modifiers = team_mods
	var w: BattleWorld = BattleWorld.new()
	w.initialize(setup, _reg, false)
	return w


func _test_sim10_overlapping_separation_and_frontal_dot() -> void:
	# 1. Exact same position separation returns non-zero opposing pushes
	var w: BattleWorld = _make_field_world([
		{"team": 0, "unit_id": "aurelia_sergeant", "count": 2, "start_pos": Vector2(0.0, 0.0), "facing": Vector2(0.0, -1.0)},
		{"team": 1, "unit_id": "greystone_pikeman", "count": 2, "start_pos": Vector2(0.0, -10.0), "facing": Vector2(0.0, 1.0)},
	])
	var s0: SoldierSim = w.squads[0].soldiers[0]
	var s1: SoldierSim = w.squads[0].soldiers[1]
	s0.pos = Vector2(3.0, 3.0)
	s1.pos = Vector2(3.0, 3.0)
	w.spatial_grid.rebuild(w.all_soldiers)
	var p0: Vector2 = w.spatial_grid.compute_separation(s0)
	var p1: Vector2 = w.spatial_grid.compute_separation(s1)
	_check("SIM-10: overlapping soldiers get non-zero opposing separation", p0.length() > 1.0 and p1.length() > 1.0 and p0.dot(p1) < -0.5, "p0=%s p1=%s" % [str(p0), str(p1)])

	# 2. Overlapping cavalry vs braced pikeman still triggers frontal brace counter (not free 1.5x flank)
	var w2: BattleWorld = _make_field_world([
		{"team": 0, "unit_id": "aurelia_knight", "count": 1, "start_pos": Vector2(0.0, 0.0), "facing": Vector2(0.0, -1.0)},
		{"team": 1, "unit_id": "greystone_pikeman", "count": 1, "start_pos": Vector2(0.0, 0.0), "facing": Vector2(0.0, 1.0)},
	])
	var cav_sq: SquadSim = w2.squads[0]
	var pike_sq: SquadSim = w2.squads[1]
	pike_sq.issue_hold()
	pike_sq.target_facing = Vector2(0.0, 1.0)
	pike_sq.cached_avg_speed = 0.0
	var cav_s: SoldierSim = cav_sq.soldiers[0]
	var pike_s: SoldierSim = pike_sq.soldiers[0]
	cav_s.pos = Vector2(0.0, 0.0)
	pike_s.pos = Vector2(0.0, 0.0)
	pike_s.facing = Vector2(0.0, 1.0)
	cav_s.charge_momentum = 1.0
	cav_s.impact_cooldown = 0.0
	var pike_hp_before: float = pike_s.hp
	var cav_hp_before: float = cav_s.hp
	w2._combat.resolve_cavalry_charge_impact(w2, cav_s, cav_sq, pike_s)
	_check("SIM-10: overlapping cav charge countered frontally by braced pike", cav_s.hp < cav_hp_before and is_equal_approx(pike_s.hp, pike_hp_before), "cav_hp=%.1f->%.1f pike_hp=%.1f->%.1f" % [cav_hp_before, cav_s.hp, pike_hp_before, pike_s.hp])

	# 3. Custom siege deployment with >6 melee squads staggers overflow slots
	var att_roster: Array[Dictionary] = []
	for _i in range(8):
		att_roster.append({"unit_id": "aurelia_sergeant", "count": 8})
	var def_roster: Array[Dictionary] = [{"unit_id": "greystone_pikeman", "count": 8}]
	var p_siege: BattleSceneParams = BattleSceneParams.create_siege_default(202642)
	var siege_setup: BattleSetup = BattleSetup.create_custom_battle(_reg, p_siege, "aurelia", att_roster, "greystone", def_roster)
	var seen_pos: Dictionary = {}
	var dup_count: int = 0
	for sq_cfg in siege_setup.squads:
		if int(sq_cfg.get("team", -1)) != 0:
			continue
		var sp: Vector2 = sq_cfg["start_pos"] as Vector2
		var key: String = "%.2f,%.2f" % [sp.x, sp.y]
		if seen_pos.has(key):
			dup_count += 1
		seen_pos[key] = true
	_check("SIM-10: >6 custom siege squads have distinct staggered start positions", dup_count == 0 and seen_pos.size() == 8, "unique=%d dup=%d" % [seen_pos.size(), dup_count])


func _test_sim11_hero_cleave_siege_wall_elevation() -> void:
	var hero_def: Dictionary = _reg.get_unit("aurelia_sergeant").duplicate(true)
	hero_def["is_hero"] = true
	hero_def["cleave_targets"] = 2
	hero_def["cleave_mult"] = 0.65
	hero_def["attack_range"] = 2.6
	hero_def["attack_damage"] = 40.0
	var w: BattleWorld = _make_siege_world([
		{"team": 0, "unit_id": "aurelia_sergeant", "count": 1, "start_pos": Vector2(-15.0, -14.2), "facing": Vector2(0.0, -1.0), "unit_def_override": hero_def, "hero_id": "test_hero"},
		{"team": 1, "unit_id": "greystone_pikeman", "count": 2, "start_pos": Vector2(-15.0, -14.0), "facing": Vector2(0.0, 1.0)},
	])
	var hero_sq: SquadSim = w.squads[0]
	var def_sq: SquadSim = w.squads[1]
	var hero_s: SoldierSim = hero_sq.soldiers[0]
	var ground_foe: SoldierSim = def_sq.soldiers[0]
	var wall_foe: SoldierSim = def_sq.soldiers[1]
	# Place hero & ground_foe right outside wall foot; wall_foe right above on rampart (5m vertical delta, <2.5m horizontal)
	hero_s.pos = Vector2(-15.0, -14.2)
	hero_s.facing = Vector2(0.0, -1.0)
	ground_foe.pos = Vector2(-15.0, -14.8)
	wall_foe.pos = Vector2(-15.0, -16.2)
	var dh: float = absf(w.terrain.get_height(hero_s.pos.x, hero_s.pos.y) - w.terrain.get_height(wall_foe.pos.x, wall_foe.pos.y))
	w.spatial_grid.rebuild(w.all_soldiers)
	var wall_hp_before: float = wall_foe.hp
	w._combat.resolve_melee_attack(w, hero_s, hero_sq, ground_foe)
	_check("SIM-11: hero cleave does not hit enemies 5m up on siege rampart", dh > 3.0 and is_equal_approx(wall_foe.hp, wall_hp_before), "dh=%.2f wall_hp=%.1f->%.1f" % [dh, wall_hp_before, wall_foe.hp])


func _test_sim13_infantry_charge_mult_opening_impact() -> void:
	var w_base: BattleWorld = _make_field_world([
		{"team": 0, "unit_id": "aurelia_sergeant", "count": 1, "start_pos": Vector2(0.0, 0.0), "facing": Vector2(0.0, -1.0)},
		{"team": 1, "unit_id": "greystone_pikeman", "count": 1, "start_pos": Vector2(0.0, -1.2), "facing": Vector2(0.0, 1.0)},
	], 202643, {0: {"infantry_charge_mult": 1.0}})
	var w_boost: BattleWorld = _make_field_world([
		{"team": 0, "unit_id": "aurelia_sergeant", "count": 1, "start_pos": Vector2(0.0, 0.0), "facing": Vector2(0.0, -1.0)},
		{"team": 1, "unit_id": "greystone_pikeman", "count": 1, "start_pos": Vector2(0.0, -1.2), "facing": Vector2(0.0, 1.0)},
	], 202643, {0: {"infantry_charge_mult": 2.5}})
	for w in [w_base, w_boost]:
		w.squads[0].order = SquadSim.Order.CHARGE
		w.squads[0].soldiers[0].pos = Vector2(0.0, 0.0)
		w.squads[0].soldiers[0].impact_cooldown = 0.0
		w.squads[1].soldiers[0].pos = Vector2(0.0, -1.2)
		w.squads[1].soldiers[0].facing = Vector2(0.0, 1.0)
	var base_before: float = w_base.squads[1].soldiers[0].hp
	var boost_before: float = w_boost.squads[1].soldiers[0].hp
	w_base._combat.resolve_melee_attack(w_base, w_base.squads[0].soldiers[0], w_base.squads[0], w_base.squads[1].soldiers[0])
	w_boost._combat.resolve_melee_attack(w_boost, w_boost.squads[0].soldiers[0], w_boost.squads[0], w_boost.squads[1].soldiers[0])
	var dmg_base: float = base_before - w_base.squads[1].soldiers[0].hp
	var dmg_boost: float = boost_before - w_boost.squads[1].soldiers[0].hp
	_check("SIM-13: infantry_charge_mult boosts opening CHARGE melee impact & sets impact_cooldown", dmg_boost > dmg_base + 1.5 and w_boost.squads[0].soldiers[0].impact_cooldown > 1.0, "dmg_base=%.2f dmg_boost=%.2f cd=%.2f" % [dmg_base, dmg_boost, w_boost.squads[0].soldiers[0].impact_cooldown])


func _test_sim14_sim18_thrown_high_ground_and_bow_straggler_cap() -> void:
	# 1. Thrown weapon high-ground range scaling via ranged_high_ground_mult on siege rampart
	var w_base: BattleWorld = _make_siege_world([
		{"team": 1, "unit_id": "valgard_huscarl", "count": 1, "start_pos": Vector2(-15.0, -18.0), "facing": Vector2(0.0, 1.0)},
		{"team": 0, "unit_id": "aurelia_sergeant", "count": 1, "start_pos": Vector2(-15.0, 6.0), "facing": Vector2(0.0, -1.0)},
	], 202644, {1: {"ranged_high_ground_mult": 1.0}})
	var w_hg: BattleWorld = _make_siege_world([
		{"team": 1, "unit_id": "valgard_huscarl", "count": 1, "start_pos": Vector2(-15.0, -18.0), "facing": Vector2(0.0, 1.0)},
		{"team": 0, "unit_id": "aurelia_sergeant", "count": 1, "start_pos": Vector2(-15.0, 6.0), "facing": Vector2(0.0, -1.0)},
	], 202644, {1: {"ranged_high_ground_mult": 1.5}})
	var base_r: float = float(w_base.squads[0].unit_def.get("thrown_range", 18.0))
	var shooter_y: float = w_base.terrain.get_height(-15.0, -18.0)
	var target_y: float = w_base.terrain.get_height(-15.0, 8.0)
	var dh: float = shooter_y - target_y
	# Pick a distance strictly beyond base max_allowed (base_r + dh*0.9 + 3.0) but within 1.5x high-ground bonus
	var test_dist: float = base_r + clampf(dh * 0.9, -2.5, 6.0) + 4.2
	for w in [w_base, w_hg]:
		var sh: SoldierSim = w.squads[0].soldiers[0]
		var tg: SoldierSim = w.squads[1].soldiers[0]
		sh.pos = Vector2(-15.0, -18.0)
		sh.thrown_ammo = 4
		tg.pos = Vector2(-15.0, -18.0 + test_dist)
		tg.in_melee = false
		w.squads[1].cached_centroid = tg.pos
	var fired_base: bool = w_base._combat.try_launch_projectile(w_base, w_base.squads[0].soldiers[0], w_base.squads[0], w_base.squads[1], true)
	var fired_hg: bool = w_hg._combat.try_launch_projectile(w_hg, w_hg.squads[0].soldiers[0], w_hg.squads[0], w_hg.squads[1], true)
	_check("SIM-14: thrown weapon individual range honors ranged_high_ground_mult", (not fired_base) and fired_hg, "dh=%.2f dist=%.2f fired_base=%s fired_hg=%s" % [dh, test_dist, str(fired_base), str(fired_hg)])

	# 2. SIM-18: bowman rejects dispersed individual straggler far past max range even if squad centroid is in range
	var w_bow: BattleWorld = _make_field_world([
		{"team": 0, "unit_id": "frostmarch_longbowman", "count": 1, "start_pos": Vector2(0.0, 0.0), "facing": Vector2(0.0, -1.0)},
		{"team": 1, "unit_id": "greystone_pikeman", "count": 1, "start_pos": Vector2(0.0, -20.0), "facing": Vector2(0.0, 1.0)},
	], 202645)
	var bow_sq: SquadSim = w_bow.squads[0]
	var tgt_sq: SquadSim = w_bow.squads[1]
	bow_sq.soldiers[0].pos = Vector2(0.0, 0.0)
	tgt_sq.cached_centroid = Vector2(0.0, -20.0)
	tgt_sq.soldiers[0].pos = Vector2(0.0, -95.0) # straggler way beyond bow max range
	tgt_sq.soldiers[0].in_melee = false
	var fired_straggler: bool = w_bow._combat.try_launch_projectile(w_bow, bow_sq.soldiers[0], bow_sq, tgt_sq, false)
	_check("SIM-18: bowman rejects far-out-of-range straggler soldier", not fired_straggler, "fired_straggler=%s" % str(fired_straggler))


func _test_sim15_tutorial_campaign_only_victory_hint() -> void:
	var ts: TutorialState = TutorialState.new()
	ts.start_campaign_tutorial()
	ts.on_enter_battle_from_campaign()
	var res: Dictionary = ts.report_action("battle_victory")
	_check("SIM-15: campaign_only battle_victory hints returning to world map", bool(res.get("completed_step", false)) and ts.current_sub_hint.contains("返回大地图"), "hint=%s" % ts.current_sub_hint)


func _test_sim16_campaign_battle_siege_deployment() -> void:
	var p_siege: BattleSceneParams = BattleSceneParams.create_siege_default(202646)
	var hero_def: Dictionary = _reg.get_unit("aurelia_sergeant").duplicate(true)
	hero_def["is_hero"] = true
	var t0: Array[Dictionary] = [
		{"unit_id": "aurelia_sergeant", "count": 1, "is_hero": true, "hero_id": "player", "unit_def_override": hero_def, "is_commander": true},
		{"unit_id": "aurelia_sergeant", "count": 3, "formation_id": "shield_wall"},
		{"unit_id": "aurelia_crossbowman", "count": 2},
	]
	var t1: Array[Dictionary] = [
		{"unit_id": "greystone_crossbowman", "count": 4},
		{"unit_id": "greystone_pikeman", "count": 5},
	]
	var setup: BattleSetup = BattleSetup.create_campaign_battle(_reg, p_siege, "aurelia", t0, "greystone", t1, false)
	var att_ok: bool = true
	var def_ok: bool = true
	var counts_t0: Array[int] = []
	for sq_cfg in setup.squads:
		var team_i: int = int(sq_cfg["team"])
		var sp: Vector2 = sq_cfg["start_pos"] as Vector2
		if team_i == 0:
			counts_t0.append(int(sq_cfg["count"]))
			if sp.y <= 0.0:
				att_ok = false
		else:
			if sp.y > -15.0:
				def_ok = false
	_check("SIM-16: create_campaign_battle deploys siege positions & preserves exact headcounts", att_ok and def_ok and counts_t0 == [1, 3, 2] and String(setup.squads[1].get("formation_id", "")) == "shield_wall", "att_ok=%s def_ok=%s counts=%s" % [str(att_ok), str(def_ok), str(counts_t0)])


func _test_sim17_horse_archer_detect_radius_gated() -> void:
	# Dry horse archer with MOVE order must NOT aggro an enemy passing 9m away (previously caught by 13.5m radius)
	var w: BattleWorld = _make_field_world([
		{"team": 0, "unit_id": "ashland_horse_archer", "count": 4, "start_pos": Vector2(0.0, 10.0), "facing": Vector2(1.0, 0.0)},
		{"team": 1, "unit_id": "greystone_pikeman", "count": 4, "start_pos": Vector2(0.0, 1.0), "facing": Vector2(0.0, 1.0)},
	], 202647)
	var ha_sq: SquadSim = w.squads[0]
	var enemy_sq: SquadSim = w.squads[1]
	for s in ha_sq.soldiers:
		s.ammo = 0
	ha_sq.issue_move(Vector2(25.0, 10.0), Vector2(1.0, 0.0))
	enemy_sq.issue_hold()
	for _i in range(20):
		w.step(0.05)
	_check("SIM-17: dry horse archer on MOVE keeps moving past enemy 9m away without 13.5m pull", ha_sq.get_centroid().x > 3.5 and ha_sq.get_centroid().y > 7.5, "centroid=%s" % str(ha_sq.get_centroid()))


func _test_ai06_allied_ai_team_awareness_without_player_command() -> void:
	var w: BattleWorld = _make_field_world([
		{"team": 0, "unit_id": "aurelia_sergeant", "count": 12, "start_pos": Vector2(-8.0, 12.0), "facing": Vector2(0.0, -1.0), "is_allied_ai": false, "is_commander": true},
		{"team": 0, "unit_id": "aurelia_crossbowman", "count": 10, "start_pos": Vector2(-8.0, 22.0), "facing": Vector2(0.0, -1.0), "is_allied_ai": false},
		{"team": 0, "unit_id": "aurelia_knight", "count": 8, "start_pos": Vector2(18.0, 16.0), "facing": Vector2(0.0, -1.0), "is_allied_ai": true},
		{"team": 1, "unit_id": "greystone_pikeman", "count": 12, "start_pos": Vector2(-8.0, -12.0), "facing": Vector2(0.0, 1.0)},
	], 202648)
	var player_inf: SquadSim = w.squads[0]
	var player_xbow: SquadSim = w.squads[1]
	var ally_cav: SquadSim = w.squads[2]
	player_inf.engaged_in_melee = true
	player_inf.issue_hold()
	player_xbow.issue_hold()

	var intel: AITacticalIntel = AITacticalIntel.build(w, 0, true)
	var sees_team: bool = (
		intel.team_all.size() == 3
		and intel.team_ranged.size() == 1
		and intel.own_all.size() == 1
		and intel.own_all[0].id == ally_cav.id
		and intel.own_fighting_total == 30
		and intel.main_line_engaged
		and intel.own_commander == player_inf
	)
	_check("AI-06: allied_only intel sees full team strength/ranged/engagement while limiting own_all to allied AI", sees_team, "team_all=%d team_r=%d own_all=%d fighting=%d main_eng=%s" % [intel.team_all.size(), intel.team_ranged.size(), intel.own_all.size(), intel.own_fighting_total, str(intel.main_line_engaged)])

	# Ensure running BattleAI.update with allied_only=true does NOT touch player squad orders
	var ai: BattleAI = BattleAI.new(0, 4, _reg)
	ai.allied_only = true
	ai.update(w, 2.0)
	_check("AI-06: allied BattleAI never mutates player squad orders", player_inf.order == SquadSim.Order.HOLD and player_xbow.order == SquadSim.Order.HOLD, "inf_order=%d xbow_order=%d" % [player_inf.order, player_xbow.order])


func _test_ai07_hold_infantry_ignores_ha_bait_and_pike_brace() -> void:
	# 1. Hold infantry is not baited by a close skirmishing horse archer when enemy melee infantry is far away
	var w: BattleWorld = _make_field_world([
		{"team": 1, "unit_id": "greystone_sergeant", "count": 12, "start_pos": Vector2(0.0, -25.0), "facing": Vector2(0.0, 1.0)},
		{"team": 1, "unit_id": "greystone_crossbowman", "count": 12, "start_pos": Vector2(0.0, -34.0), "facing": Vector2(0.0, 1.0)},
		{"team": 0, "unit_id": "ashland_horse_archer", "count": 6, "start_pos": Vector2(0.0, -13.0), "facing": Vector2(0.0, -1.0)},
		{"team": 0, "unit_id": "aurelia_sergeant", "count": 12, "start_pos": Vector2(0.0, 26.0), "facing": Vector2(0.0, -1.0)},
	], 202649)
	var ai: BattleAI = BattleAI.new(1, 4, _reg)
	var def_inf: SquadSim = w.squads[0]
	ai.update(w, 2.0)
	_check("AI-07: holding infantry does not break formation to chase kiting horse archer", def_inf.order != SquadSim.Order.ATTACK_SQUAD and def_inf.order != SquadSim.Order.CHARGE, "order=%d target_id=%d" % [def_inf.order, def_inf.target_squad_id])

	# 2. Engaged slow pikemen stay braced even when target_pos is stale (>15m away)
	var w2: BattleWorld = _make_field_world([
		{"team": 1, "unit_id": "greystone_pikeman", "count": 12, "start_pos": Vector2(0.0, 0.0), "facing": Vector2(0.0, 1.0)},
		{"team": 0, "unit_id": "aurelia_sergeant", "count": 12, "start_pos": Vector2(0.0, 3.0), "facing": Vector2(0.0, -1.0)},
	], 202650)
	var pike_sq: SquadSim = w2.squads[0]
	pike_sq.target_pos = Vector2(0.0, -30.0) # stale target_pos
	pike_sq.issue_attack(w2.squads[1].id, false)
	pike_sq.engaged_in_melee = true
	pike_sq.cached_avg_speed = 0.5
	_check("AI-07: slow engaged pikemen remain braced even with stale target_pos", pike_sq.is_braced(), "braced=%s dist=%.1f" % [str(pike_sq.is_braced()), pike_sq.cached_centroid.distance_to(pike_sq.target_pos)])


func _test_sim18_hygiene_and_boundary_guards() -> void:
	# 1. GameSession.DEFAULT_SAVE_PATH matches CampaignWorld without coupling sim -> campaign
	_check("SIM-18: GameSession.DEFAULT_SAVE_PATH matches CampaignWorld", GameSession.DEFAULT_SAVE_PATH == CampaignWorld.DEFAULT_SAVE_PATH)

	# 2. BattleSetup.scene_params setter keeps terrain_seed in sync
	var setup: BattleSetup = BattleSetup.new()
	var custom_p: BattleSceneParams = BattleSceneParams.create_field_default(987654)
	setup.scene_params = custom_p
	_check("SIM-18: replacing scene_params syncs terrain_seed", setup.terrain_seed == 987654, "terrain_seed=%d" % setup.terrain_seed)

	# 3. TerrainHeightField.find_high_ground_near respects z_min/z_max and avoids water start point
	var p_riv: BattleSceneParams = BattleSceneParams.create_field_default(202651)
	p_riv.has_river = true
	var thf: TerrainHeightField = TerrainHeightField.new(202651, p_riv)
	var hg: Vector2 = thf.find_high_ground_near(Vector2(0.0, 50.0), 18.0, -40.0, 10.0)
	_check("SIM-18: find_high_ground_near clamps initial z into [z_min, z_max]", hg.y >= -40.0 and hg.y <= 10.0, "hg=%s" % str(hg))

	# 4. TutorialBattleScenario.begin resets _order_timer and guards null _world
	var tbs: TutorialBattleScenario = TutorialBattleScenario.new()
	tbs._order_timer = 9.5
	tbs.begin(null, {}, false)
	tbs.step(0.5)
	_check("SIM-18: TutorialBattleScenario.begin resets _order_timer & step handles null _world", is_equal_approx(tbs._order_timer, 0.0), "timer=%.2f" % tbs._order_timer)


class _RidgeTerrain extends TerrainHeightField:
	var ridge_z: float = 0.0
	var ridge_height: float = 5.5
	var ridge_sigma: float = 5.0

	func _init(p_ridge_z: float = 0.0, p_ridge_h: float = 5.5, p_sigma: float = 5.0) -> void:
		super._init(202699, BattleSceneParams.create_field_default(202699))
		ridge_z = p_ridge_z
		ridge_height = p_ridge_h
		ridge_sigma = p_sigma

	func get_height(_x: float, z: float) -> float:
		var dz: float = (z - ridge_z) / maxf(0.5, ridge_sigma)
		return ridge_height * exp(-0.5 * dz * dz)


func _test_ranged_hillside_arc_clearance() -> void:
	# 1. Archers automatically loft arrows over a 5.5m hillside ridge instead of burying them in the slope
	var ridge: _RidgeTerrain = _RidgeTerrain.new(0.0, 5.5, 4.5)
	var start_p: Vector3 = Vector3(0.0, ridge.get_height(0.0, 16.0) + 1.35, 16.0)
	var end_2d: Vector2 = Vector2(0.0, -16.0)
	var end_y: float = ridge.get_height(0.0, -16.0) + 1.05
	var base_t: float = 32.0 / 38.0
	var loft_t: float = CombatResolver.solve_clear_flight_time(ridge, start_p, end_2d, end_y, base_t, 38.0, false, true)
	var mid_h: float = lerpf(start_p.y, end_y, 0.5) + 0.5 * CombatResolver.GRAVITY * loft_t * loft_t * 0.25
	_check(
		"Ballistics: archer lofts arrow over 5.5m hillside crest instead of flat shot into dirt",
		loft_t > base_t + 0.35 and mid_h >= ridge.get_height(0.0, 0.0) + 0.55,
		"base_t=%.2f loft_t=%.2f mid_h=%.2f ridge_h=%.2f" % [base_t, loft_t, mid_h, ridge.get_height(0.0, 0.0)]
	)

	# 2. Steep cliff right in front of crossbowman blocks fire (returns -1.0) so ammo is not wasted into dirt
	var cliff: _RidgeTerrain = _RidgeTerrain.new(10.0, 14.0, 2.0)
	var cb_start: Vector3 = Vector3(0.0, cliff.get_height(0.0, 15.0) + 1.35, 15.0)
	var cb_end_2d: Vector2 = Vector2(0.0, -10.0)
	var cb_end_y: float = cliff.get_height(0.0, -10.0) + 1.05
	var cb_t: float = CombatResolver.solve_clear_flight_time(cliff, cb_start, cb_end_2d, cb_end_y, 25.0 / 38.0, 38.0, false, false)
	_check(
		"Ballistics: crossbowman detects steep blocking cliff and holds fire instead of shooting into hillside",
		cb_t < 0.0,
		"cb_t=%.2f" % cb_t
	)

	# 3. End-to-end BattleWorld volley over a 5.5m ridge: arrows clear the hill and actually hit enemies
	var w: BattleWorld = _make_field_world([
		{"team": 0, "unit_id": "frostmarch_longbowman", "count": 16, "start_pos": Vector2(0.0, 16.0), "facing": Vector2(0.0, -1.0)},
		{"team": 1, "unit_id": "aurelia_levy", "count": 20, "start_pos": Vector2(0.0, -16.0), "facing": Vector2(0.0, 1.0)},
	], 202699)
	w.terrain = ridge
	w.squads[0].issue_hold()
	w.squads[1].issue_hold()
	var init_hp_sum: float = 0.0
	for s in w.squads[1].soldiers:
		init_hp_sum += s.hp
	for _i in range(140): # 7 seconds of firing over the ridge
		w.step(0.05)
	var end_hp_sum: float = 0.0
	for s in w.squads[1].soldiers:
		if s.alive:
			end_hp_sum += s.hp
	var dmg_dealt: float = init_hp_sum - end_hp_sum
	_check(
		"Ballistics: BattleWorld longbowmen deal real ranged damage over 5.5m hillside ridge",
		dmg_dealt > 150.0,
		"dmg_dealt=%.1f arrows_left=%d" % [dmg_dealt, w.squads[0].soldiers[0].ammo]
	)
