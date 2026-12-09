extends SceneTree
## Headless regression suite for Mixed-Unit Squads (多兵种自由混编):
## 1. SquadSim / BattleWorld mixed spawning, front-to-back rank sorting, per-soldier stats & tooltips
## 2. Per-soldier combat authenticity (throwing axes + anti-cav pike brace) & per-unit BattleResult rows
## 3. CampaignParty mixed validation, role-based auto-mixing, upgrade sync, and save/load round-trip
## 4. CampaignAutoResolver strict pool-invariance (split squads == mixed squad)
## 5. CampaignBattleGroupModal UI mixing / merging / splitting / count-adjusting smoke test

var _passed: int = 0
var _failed: int = 0


func _assert(cond: bool, msg: String) -> void:
	if cond:
		_passed += 1
		print("  [PASS] %s" % msg)
	else:
		_failed += 1
		printerr("  [FAIL] %s" % msg)


func _init() -> void:
	print("=== Mixed-Unit Squads Regression Suite ===")
	var reg: DataRegistry = DataRegistry.new()
	_assert(reg.load_all(), "DataRegistry loaded cleanly")

	_test_sim_spawn_ordering_and_combat(reg)
	_test_tactical_ai_mixed_awareness(reg)
	_test_campaign_party_mixed_lifecycle(reg)
	_test_auto_resolver_mixed_invariance(reg)
	_test_campaign_modal_mixed_ui(reg)

	print("=== Mixed-Unit Squads Summary: %d passed, %d failed ===" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _test_sim_spawn_ordering_and_combat(reg: DataRegistry) -> void:
	print("-- 1. Sim Spawn, Front-to-Back Sorting, Authentic Combat & Per-Unit Result --")
	var params: BattleSceneParams = BattleSceneParams.create_field_default(202612)
	params.ruggedness = 0.1
	params.forest_density = 0.0
	params.has_river = false
	var setup: BattleSetup = BattleSetup.new()
	setup.terrain_seed = params.seed
	setup.scene_params = params
	setup.team_factions = {0: "aurelia", 1: "aurelia"}

	var comp: Array[Dictionary] = [
		{"unit_id": "aurelia_crossbowman", "count": 4},
		{"unit_id": "greystone_pikeman", "count": 6},
		{"unit_id": "aurelia_sergeant", "count": 6},
		{"unit_id": "valgard_huscarl", "count": 6},
	]
	setup.add_squad(0, "aurelia_sergeant", 22, Vector2(0.0, 14.0), Vector2(0.0, -1.0), true, "shield_wall", {}, "", 1.0, false, "", comp)
	setup.add_squad(1, "aurelia_knight", 10, Vector2(0.0, -16.0), Vector2(0.0, 1.0), true, "wedge")
	setup.add_squad(1, "aurelia_footman", 14, Vector2(8.0, -12.0), Vector2(0.0, 1.0), false, "line")

	var world: BattleWorld = BattleWorld.new()
	_assert(world.initialize(setup, reg, false), "BattleWorld initialized with mixed squad")
	_assert(world.squads.size() == 3, "Spawned 3 squads total (1 mixed player + 2 enemy)")

	var msq: SquadSim = world.squads[0]
	_assert(msq.is_mixed, "Player squad flagged as is_mixed")
	_assert(msq.initial_count == 22 and msq.soldiers.size() == 22, "Mixed squad spawned exact 22 soldiers (got %d)" % msq.soldiers.size())
	_assert(msq.has_thrown_weapon(), "Mixed squad detects thrown weapons from Valgard Huscarls")
	_assert(msq.get_thrown_weapon_kind() == "throwing_axe", "Mixed squad resolves thrown_weapon_kind == throwing_axe")
	_assert(msq.get_max_thrown_ammo() > 0, "Mixed squad reports max_thrown_ammo > 0")
	_assert(msq.is_braced(), "Mixed squad holding shield_wall is braced")
	_assert(msq.get_display_name_zh().find("混编") >= 0, "Display name contains 混编: %s" % msq.get_display_name_zh())
	_assert(msq.get_composition_tooltip_zh().find("格雷石") >= 0 and msq.get_composition_tooltip_zh().find("瓦尔加") >= 0, "Composition tooltip lists constituent units")

	var counts_by_uid: Dictionary = {}
	var max_shield_slot: int = -1
	var min_pike_slot: int = 999
	var min_ranged_slot: int = 999
	var huscarl_thrown_init: int = 0
	var sergeant_thrown_init: int = 0
	for s in msq.soldiers:
		counts_by_uid[s.unit_id] = int(counts_by_uid.get(s.unit_id, 0)) + 1
		if s.unit_id == "aurelia_sergeant":
			max_shield_slot = maxi(max_shield_slot, s.slot_index)
			sergeant_thrown_init += s.thrown_ammo
		elif s.unit_id == "valgard_huscarl":
			max_shield_slot = maxi(max_shield_slot, s.slot_index)
			huscarl_thrown_init += s.thrown_ammo
		elif s.unit_id == "greystone_pikeman":
			min_pike_slot = mini(min_pike_slot, s.slot_index)
		elif s.unit_id == "aurelia_crossbowman":
			min_ranged_slot = mini(min_ranged_slot, s.slot_index)

	_assert(
		int(counts_by_uid.get("aurelia_sergeant", 0)) == 6
		and int(counts_by_uid.get("greystone_pikeman", 0)) == 6
		and int(counts_by_uid.get("valgard_huscarl", 0)) == 6
		and int(counts_by_uid.get("aurelia_crossbowman", 0)) == 4,
		"Per-soldier unit_id counts match composition exactly (6/6/6/4)"
	)
	_assert(max_shield_slot < min_pike_slot and min_pike_slot < min_ranged_slot, "Front-to-back rank sorting: shield (%d) < pike (%d) < ranged (%d)" % [max_shield_slot, min_pike_slot, min_ranged_slot])
	_assert(huscarl_thrown_init > 0 and sergeant_thrown_init == 0, "Per-soldier thrown_ammo assigned only to Huscarls (%d) not Sergeants (%d)" % [huscarl_thrown_init, sergeant_thrown_init])

	# Order enemy knights to charge into the braced mixed squad, and run combat for 18s
	world.squads[1].issue_attack(msq.id, true)
	world.squads[2].issue_attack(msq.id, false)
	var saw_counter_or_proj: bool = false
	for _tick in range(540):
		world.step(1.0 / 30.0)
		for ch in world.recent_charge_impacts:
			if bool(ch.get("countered", false)):
				saw_counter_or_proj = true
		if not world.recent_ranged_shots.is_empty():
			saw_counter_or_proj = true
		world.clear_visual_events()
		if world.battle_over:
			break

	var huscarl_thrown_after: int = 0
	var xbow_ammo_after: int = 0
	for s in msq.soldiers:
		if s.unit_id == "valgard_huscarl":
			huscarl_thrown_after += s.thrown_ammo
		elif s.unit_id == "aurelia_crossbowman":
			xbow_ammo_after += s.ammo
	_assert(saw_counter_or_proj, "Mixed squad fired projectiles / countered cavalry charge authentically")
	_assert(huscarl_thrown_after < huscarl_thrown_init, "Valgard Huscarls inside mixed squad threw axes (%d -> %d)" % [huscarl_thrown_init, huscarl_thrown_after])
	_assert(xbow_ammo_after < 4 * int(reg.get_unit("aurelia_crossbowman").get("ammo", 24)), "Crossbowmen inside mixed squad fired bolts")

	var res: BattleResult = world.build_result()
	var t0_rows: Array[Dictionary] = []
	var sum_init: int = 0
	var sum_surv: int = 0
	var sum_cas: int = 0
	var sum_kills: int = 0
	var sum_xp: int = 0
	for row in res.squad_results:
		if int(row["team"]) == 0:
			t0_rows.append(row)
			sum_init += int(row["initial"])
			sum_surv += int(row["survivors"])
			sum_cas += int(row["casualties"])
			sum_kills += int(row["kills"])
			sum_xp += int(row["xp"])
	_assert(t0_rows.size() == 4, "BattleResult emits 4 distinct per-unit rows for 4-type mixed squad (got %d)" % t0_rows.size())
	var tot0: Dictionary = res.team_totals[0] as Dictionary
	_assert(
		sum_init == 22
		and sum_init == int(tot0["initial"])
		and sum_surv == int(tot0["survivors"])
		and sum_cas == int(tot0["casualties"])
		and sum_kills == int(tot0["kills"])
		and sum_xp == int(tot0["xp"]),
		"Mixed squad per-unit result rows sum identically to team_totals"
	)


func _test_tactical_ai_mixed_awareness(reg: DataRegistry) -> void:
	print("-- 1b. Tactical AI Mixed-Squad Awareness (Pikes, Shields, Power, Takeover) --")
	var params: BattleSceneParams = BattleSceneParams.create_field_default(202613)
	params.ruggedness = 0.05
	params.forest_density = 0.0
	params.has_river = false
	var setup: BattleSetup = BattleSetup.new()
	setup.terrain_seed = params.seed
	setup.scene_params = params
	setup.team_factions = {0: "aurelia", 1: "greystone"}

	# sq0: dominant Sergeant + 44% Pikemen -> AI must detect anti-cav pike threat
	setup.add_squad(0, "aurelia_sergeant", 18, Vector2(-12.0, 18.0), Vector2(0.0, -1.0), true, "shield_wall", {}, "", 1.0, false, "", [
		{"unit_id": "aurelia_sergeant", "count": 10},
		{"unit_id": "greystone_pikeman", "count": 8},
	])
	# sq1: anti-cheese: 12 Sergeants + 1 token Pikeman (7.7% < 25%) -> NOT classified as pike wall
	setup.add_squad(0, "aurelia_sergeant", 13, Vector2(0.0, 18.0), Vector2(0.0, -1.0), false, "line", {}, "", 1.0, false, "", [
		{"unit_id": "aurelia_sergeant", "count": 12},
		{"unit_id": "greystone_pikeman", "count": 1},
	])
	# sq2: dominant Pikeman + 44% Shield Sergeants -> AI must recognize front shield cover
	setup.add_squad(0, "greystone_pikeman", 18, Vector2(12.0, 18.0), Vector2(0.0, -1.0), false, "line", {}, "", 1.0, false, "", [
		{"unit_id": "greystone_pikeman", "count": 10},
		{"unit_id": "aurelia_sergeant", "count": 8},
	])
	# sq3: dominant Sergeant + 6 embedded Crossbowmen -> ranged_power > 0
	setup.add_squad(0, "aurelia_sergeant", 18, Vector2(22.0, 22.0), Vector2(0.0, -1.0), false, "line", {}, "", 1.0, false, "", [
		{"unit_id": "aurelia_sergeant", "count": 12},
		{"unit_id": "aurelia_crossbowman", "count": 6},
	])
	# sq4/5/6: power comparison (20 levies vs 10+10 mixed vs 20 sergeants) + enemy cav
	setup.add_squad(1, "aurelia_levy", 20, Vector2(-16.0, -20.0), Vector2(0.0, 1.0), false, "line")
	setup.add_squad(1, "aurelia_sergeant", 20, Vector2(0.0, -20.0), Vector2(0.0, 1.0), true, "line", {}, "", 1.0, false, "", [
		{"unit_id": "aurelia_levy", "count": 10},
		{"unit_id": "aurelia_sergeant", "count": 10},
	])
	setup.add_squad(1, "aurelia_sergeant", 20, Vector2(16.0, -20.0), Vector2(0.0, 1.0), false, "line")
	setup.add_squad(1, "aurelia_knight", 12, Vector2(28.0, -20.0), Vector2(0.0, 1.0), false, "wedge")

	var world: BattleWorld = BattleWorld.new()
	_assert(world.initialize(setup, reg, true), "Initialized AI mixed-awareness battle world")
	var sq_pike_mix: SquadSim = world.squads[0]
	var sq_token_pike: SquadSim = world.squads[1]
	var sq_shield_mix: SquadSim = world.squads[2]
	var sq_xbow_mix: SquadSim = world.squads[3]
	var sq_pure_levy: SquadSim = world.squads[4]
	var sq_half_mix: SquadSim = world.squads[5]
	var sq_pure_sgt: SquadSim = world.squads[6]

	_assert(sq_pike_mix.get_effective_anti_cavalry() >= CombatResolver.PIKE_BRACE_ANTI_CAV_THRESHOLD, "44% pike mixed squad exposes anti-cav strength to AI (%.2f)" % sq_pike_mix.get_effective_anti_cavalry())
	_assert(sq_token_pike.get_effective_anti_cavalry() < CombatResolver.PIKE_BRACE_ANTI_CAV_THRESHOLD, "1 token pikeman does NOT cheese AI anti-cav threshold (%.2f)" % sq_token_pike.get_effective_anti_cavalry())
	_assert(sq_shield_mix.get_effective_shield_block() >= 0.35, "44% front-rank shield mixed squad exposes shield cover to AI (%.2f)" % sq_shield_mix.get_effective_shield_block())
	_assert(AITacticalIntel.ranged_power(sq_xbow_mix) > 0.0, "Mixed infantry+crossbow squad reports non-zero ranged_power (%.1f)" % AITacticalIntel.ranged_power(sq_xbow_mix))

	var intel_t0: AITacticalIntel = AITacticalIntel.build(world, 0)
	var intel_t1: AITacticalIntel = AITacticalIntel.build(world, 1)
	_assert(intel_t0.own_pikes.has(sq_pike_mix), "Player AI takeover classifies 44%-pike mixed squad into own_pikes")
	_assert(not intel_t0.own_pikes.has(sq_token_pike), "Player AI takeover keeps 1-token-pike squad out of own_pikes")
	_assert(intel_t1.enemy_pikes.has(sq_pike_mix), "Enemy cavalry AI detects 44%-pike mixed squad in enemy_pikes")

	var v_levy: float = AITacticalIntel.combat_value(sq_pure_levy)
	var v_mix: float = AITacticalIntel.combat_value(sq_half_mix)
	var v_sgt: float = AITacticalIntel.combat_value(sq_pure_sgt)
	_assert(v_mix > v_levy and v_mix < v_sgt, "Mixed combat_value lies accurately between pure levy (%.0f) < mixed (%.0f) < pure sergeant (%.0f)" % [v_levy, v_mix, v_sgt])

	# Enable Tier-4 AI on both sides and run 10s of live AI-vs-AI tactical combat
	world.enable_ai_for_team(0, true, 4)
	world.enable_ai_for_team(1, true, 4)
	for _tick in range(300):
		world.step(1.0 / 30.0)
		world.clear_visual_events()
		if world.battle_over:
			break
	_assert(world.elapsed_time > 2.0, "Tier-4 AI-vs-AI ran cleanly with mixed squads for %.1fs" % world.elapsed_time)


func _test_campaign_party_mixed_lifecycle(reg: DataRegistry) -> void:
	print("-- 2. CampaignParty Mixed Groups, Role Mix, Upgrade Sync & Save Round-Trip --")
	var p: CampaignParty = CampaignParty.new()
	p.id = "player"
	p.faction_id = "aurelia"
	p.gold = 5000
	p.add_troops("aurelia_militia", 6, 0, 1200)
	p.add_troops("aurelia_footman", 8, 0, 0)
	p.add_troops("greystone_pikeman", 7, 0, 0)
	p.add_troops("valgard_huscarl", 5, 0, 0)
	p.add_troops("aurelia_crossbowman", 9, 0, 0)
	p.add_troops("frostmarch_longbowman", 6, 0, 0)
	p.add_troops("aurelia_knight", 5, 0, 0)

	var role_groups: Array[Dictionary] = p.build_role_mixed_battle_groups(reg, 6)
	_assert(role_groups.size() == 3, "build_role_mixed_battle_groups groups 7 unit types into 3 arm squads (inf/rng/cav), got %d" % role_groups.size())
	var inf_g: Dictionary = role_groups[0]
	var rng_g: Dictionary = role_groups[1]
	var cav_g: Dictionary = role_groups[2]
	_assert(int(inf_g["count"]) == 26 and (inf_g.get("composition", []) as Array).size() == 4, "Infantry mixed squad holds all 4 foot melee types (26 men)")
	_assert(int(rng_g["count"]) == 15 and (rng_g.get("composition", []) as Array).size() == 2, "Ranged mixed squad holds both ranged types (15 men)")
	_assert(int(cav_g["count"]) == 5 and not cav_g.has("composition"), "Single-type cavalry squad has no redundant composition key")

	# Validate over-allocated mixed group gets clamped cleanly to ready counts
	var over_groups: Array[Dictionary] = [{
		"unit_id": "aurelia_footman",
		"count": 99,
		"formation_id": "shield_wall",
		"is_commander": true,
		"composition": [
			{"unit_id": "aurelia_footman", "count": 50},
			{"unit_id": "greystone_pikeman", "count": 50},
		],
	}]
	var clamped: Array[Dictionary] = p.validate_battle_groups(over_groups, reg, 6)
	_assert(clamped.size() == 1 and int(clamped[0]["count"]) == 15, "validate_battle_groups clamps mixed members to ready counts (8+7=15)")

	# Save/load round-trip preserves composition
	p.battle_groups_pref = role_groups.duplicate(true)
	var saved: Dictionary = p.to_dict()
	var loaded: CampaignParty = CampaignParty.from_dict(saved)
	_assert(loaded.battle_groups_pref.size() == 3, "Loaded party retains 3 battle_groups_pref")
	_assert((loaded.battle_groups_pref[0].get("composition", []) as Array).size() == 4, "Loaded mixed squad preserves all 4 composition members")

	# Upgrade troops inside a mixed squad keeps upgraded soldiers inside the mixed squad
	var rules: Dictionary = {"xp_upgrade_thresholds": {"1": 80, "2": 150, "3": 260, "4": 420}, "max_battle_squads": 6}
	var up_res: Dictionary = p.upgrade_troop("aurelia_militia", "aurelia_footman", 4, reg, rules, {}, 6)
	_assert(bool(up_res.get("ok", false)) and int(up_res.get("upgraded", 0)) == 4, "Upgraded 4 aurelia_militia -> aurelia_footman")
	var post_inf: Dictionary = p.battle_groups_pref[0]
	var post_members: Array[Dictionary] = CampaignParty.get_group_members(post_inf)
	var mil_cnt: int = 0
	var foot_cnt: int = 0
	for m in post_members:
		if String(m["unit_id"]) == "aurelia_militia":
			mil_cnt = int(m["count"])
		elif String(m["unit_id"]) == "aurelia_footman":
			foot_cnt = int(m["count"])
	_assert(mil_cnt == 2 and foot_cnt == 12 and int(post_inf["count"]) == 26, "Upgrade synced cleanly inside mixed squad (militia 6->2, footman 8->12, total 26)")

	# Smart default grouping with 9 unit types (> 6 max_squads) + tiny straggler must deploy 100% ready troops in tactical order
	var p_smart: CampaignParty = CampaignParty.new()
	p_smart.id = "player_smart"
	p_smart.faction_id = "aurelia"
	p_smart.add_troops("aurelia_sergeant", 10)
	p_smart.add_troops("aurelia_footman", 8)
	p_smart.add_troops("aurelia_militia", 2) # straggler <= 3 -> absorbed into infantry
	p_smart.add_troops("greystone_pikeman", 9)
	p_smart.add_troops("valgard_huscarl", 6)
	p_smart.add_troops("aurelia_crossbowman", 8)
	p_smart.add_troops("frostmarch_longbowman", 7)
	p_smart.add_troops("aurelia_knight", 6)
	p_smart.add_troops("ashland_horse_archer", 5)
	var smart_groups: Array[Dictionary] = p_smart.build_default_battle_groups(reg, 6)
	var smart_total: int = 0
	for sg in smart_groups:
		smart_total += int(sg["count"])
	_assert(smart_groups.size() <= 6 and smart_total == p_smart.get_ready_troops(), "Smart grouping deploys 100%% of 9 unit types (%d/%d) within 6 squads (got %d squads)" % [smart_total, p_smart.get_ready_troops(), smart_groups.size()])
	var first_arm: String = CampaignParty.get_role_bucket(reg.get_unit(String(smart_groups[0]["unit_id"])))
	var last_arm: String = CampaignParty.get_role_bucket(reg.get_unit(String(smart_groups[smart_groups.size() - 1]["unit_id"])))
	_assert(first_arm == "infantry" and (last_arm == "horse_archer" or last_arm == "cavalry"), "Smart grouping orders squads tactically (infantry first -> cavalry/horse archer last, got %s..%s)" % [first_arm, last_arm])

	# Newly recruited / healed troops are topped up cleanly instead of silently sitting in reserve
	p_smart.battle_groups_pref = smart_groups.duplicate(true)
	p_smart.add_troops("solari_mamluke", 5)
	p_smart.add_troops("aurelia_sergeant", 4)
	var topped: Array[Dictionary] = p_smart.top_up_battle_groups_with_unassigned(p_smart.battle_groups_pref, reg, 6)
	var topped_total: int = 0
	for tg in topped:
		topped_total += int(tg["count"])
	_assert(topped.size() <= 6 and topped_total == p_smart.get_ready_troops(), "top_up_battle_groups_with_unassigned deploys newly recruited troops (%d/%d)" % [topped_total, p_smart.get_ready_troops()])

	# Troop list sorting by tier & by tactical role preserves counts and orders deterministically
	p_smart.sort_troops(reg, "tier", true)
	var first_t: int = int(reg.get_unit(String(p_smart.troops[0]["unit_id"])).get("tier", 0))
	var last_t: int = int(reg.get_unit(String(p_smart.troops[p_smart.troops.size() - 1]["unit_id"])).get("tier", 0))
	_assert(first_t >= last_t and first_t >= 4 and last_t <= 2, "sort_troops('tier', desc=true) puts highest tier first (%d -> %d)" % [first_t, last_t])
	p_smart.sort_troops(reg, "tier", false)
	var asc_first_t: int = int(reg.get_unit(String(p_smart.troops[0]["unit_id"])).get("tier", 0))
	_assert(asc_first_t == last_t, "sort_troops('tier', desc=false) puts lowest tier first (%d)" % asc_first_t)
	p_smart.sort_troops(reg, "role", true)
	var role_first: String = CampaignParty.get_role_bucket(reg.get_unit(String(p_smart.troops[0]["unit_id"])))
	var role_last: String = CampaignParty.get_role_bucket(reg.get_unit(String(p_smart.troops[p_smart.troops.size() - 1]["unit_id"])))
	_assert(role_first == "infantry" and role_last == "horse_archer", "sort_troops('role', desc=true) orders infantry -> ranged -> cavalry -> horse_archer (%s .. %s)" % [role_first, role_last])


func _test_auto_resolver_mixed_invariance(reg: DataRegistry) -> void:
	print("-- 3. CampaignAutoResolver Pool Invariance (Split vs Mixed) --")
	var params: BattleSceneParams = BattleSceneParams.create_field_default(777)

	var setup_split: BattleSetup = BattleSetup.new()
	setup_split.scene_params = params
	setup_split.team_factions = {0: "aurelia", 1: "greystone"}
	setup_split.add_squad(0, "aurelia_sergeant", 8, Vector2(-8, 20), Vector2(0, -1), true)
	setup_split.add_squad(0, "greystone_pikeman", 8, Vector2(0, 20), Vector2(0, -1), false)
	setup_split.add_squad(0, "valgard_huscarl", 8, Vector2(8, 20), Vector2(0, -1), false)
	setup_split.add_squad(1, "greystone_sergeant", 20, Vector2(0, -20), Vector2(0, 1), true)

	var setup_mixed: BattleSetup = BattleSetup.new()
	setup_mixed.scene_params = params
	setup_mixed.team_factions = {0: "aurelia", 1: "greystone"}
	setup_mixed.add_squad(0, "aurelia_sergeant", 24, Vector2(0, 20), Vector2(0, -1), true, "shield_wall", {}, "", 1.0, false, "", [
		{"unit_id": "aurelia_sergeant", "count": 8},
		{"unit_id": "greystone_pikeman", "count": 8},
		{"unit_id": "valgard_huscarl", "count": 8},
	])
	setup_mixed.add_squad(1, "greystone_sergeant", 20, Vector2(0, -20), Vector2(0, 1), true)

	var rng_a: RandomNumberGenerator = RandomNumberGenerator.new()
	rng_a.seed = 424242
	var res_split: BattleResult = CampaignAutoResolver.simulate(setup_split, reg, {}, 75.0, rng_a)

	var rng_b: RandomNumberGenerator = RandomNumberGenerator.new()
	rng_b.seed = 424242
	var res_mixed: BattleResult = CampaignAutoResolver.simulate(setup_mixed, reg, {}, 75.0, rng_b)

	_assert(res_split.winner_team == res_mixed.winner_team, "Auto-resolve winner identical between split and mixed squads")
	var split_by_u: Dictionary = {}
	var mixed_by_u: Dictionary = {}
	for r in res_split.squad_results:
		if int(r["team"]) == 0:
			split_by_u[String(r["unit_id"])] = [int(r["casualties"]), int(r["kills"]), int(r["xp"])]
	for r in res_mixed.squad_results:
		if int(r["team"]) == 0:
			mixed_by_u[String(r["unit_id"])] = [int(r["casualties"]), int(r["kills"]), int(r["xp"])]
	_assert(split_by_u == mixed_by_u, "Auto-resolve per-unit casualties/kills/XP strictly invariant between split and mixed (%s == %s)" % [str(split_by_u), str(mixed_by_u)])


func _test_campaign_modal_mixed_ui(reg: DataRegistry) -> void:
	print("-- 4. CampaignBattleGroupModal UI Mixing Smoke --")
	var cw: CampaignWorld = CampaignWorld.new()
	_assert(cw.start_new_campaign("aurelia", "混编测试团", 88888, reg), "Started campaign world for modal UI smoke")
	cw.player.troops.clear()
	cw.player.add_troops("aurelia_sergeant", 10)
	cw.player.add_troops("greystone_pikeman", 8)
	cw.player.add_troops("valgard_huscarl", 6)
	cw.player.add_troops("aurelia_crossbowman", 10)
	cw.player.battle_groups_pref = cw.player.build_default_battle_groups(reg, 6)

	var target_bandit: CampaignParty = null
	for ap in cw.bandits:
		if ap.is_active_on_map():
			target_bandit = ap
			break
	_assert(target_bandit != null, "Found active AI party for encounter modal")

	var modal: CampaignBattleGroupModal = CampaignBattleGroupModal.new()
	modal._ready()
	root.add_child(modal)
	modal.open_encounter(cw, target_bandit, {})
	modal._set_detail_open(true)
	var initial_count: int = modal._groups.size()
	_assert(initial_count >= 2, "Modal populated %d initial groups" % initial_count)

	# Merge group 1 into group 0 -> creates a mixed group!
	modal._merge_group_into(0, 1)
	_assert(modal._groups.size() == initial_count - 1, "Merging group 1 into 0 reduced squad count by 1")
	_assert(CampaignParty.get_group_members(modal._groups[0]).size() >= 2, "Group 0 is now a mixed squad")

	# Adjust a member count inside mixed group & verify UI rows built cleanly
	modal._adjust_member_count(0, String(CampaignParty.get_group_members(modal._groups[0])[0]["unit_id"]), -2)
	var live_cards: int = 0
	for ch in modal._groups_vbox.get_children():
		if not ch.is_queued_for_deletion():
			live_cards += 1
	_assert(live_cards == modal._groups.size(), "Right panel rendered %d live squad cards cleanly" % live_cards)

	# Extract last member back out via _split_group
	var before_split_n: int = modal._groups.size()
	modal._split_group(0)
	_assert(modal._groups.size() == before_split_n + 1, "Splitting mixed group extracted member into its own squad")

	# Build role mixed groups cleanly
	modal._groups = cw.player.build_role_mixed_battle_groups(reg, modal._max_squads)
	modal._refresh()
	_assert(modal._groups.size() == 2, "Role mix combined 3 infantry types + 1 ranged into 2 squads (got %d)" % modal._groups.size())
	_assert(int(modal._groups[0]["count"]) == 24, "Combined infantry squad totals 24 men")

	modal.free()
