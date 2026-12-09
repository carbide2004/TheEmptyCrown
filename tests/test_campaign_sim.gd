extends SceneTree

var _passed: int = 0
var _failed: int = 0


func _init() -> void:
	print("=========================================================================")
	print("  CALARDIA v0.9 OVERWORLD CAMPAIGN & MERCENARY LOOP TEST SUITE")
	print("=========================================================================")

	_test_1_six_kingdom_map_integrity()
	_test_2_warband_time_flow()
	_test_3_settlements_economy_and_bounties()
	_test_4_branching_troop_upgrades()
	_test_5_free_battle_grouping_and_cap()
	_test_6_bandit_ai_chase_flee_and_encounter()
	_test_7_end_to_end_tactical_battle_bridge()
	_test_8_payroll_starvation_and_town_rest()
	_test_9_json_save_load_roundtrip()
	_test_10_grouping_order_retreat_xp_and_edge_cases()
	_test_11_romance_heroes_leveling_resilience_and_tavern()
	_test_12_defeat_capture_rescue_and_hero_save_roundtrip()
	_test_13_shared_rules_and_battle_return()
	_test_14_pursuit_follow_bridges_and_safe_retreat()

	print("\n=========================================================================")
	print("  SUMMARY: %d / %d PASSED (%d FAILED)" % [_passed, _passed + _failed, _failed])
	print("=========================================================================")
	quit(0 if _failed == 0 else 1)


func _test_13_shared_rules_and_battle_return() -> void:
	var ok: bool = true
	var party: CampaignParty = CampaignParty.new()
	party.add_troops("aurelia_knight", 5, 1)
	ok = _assert_true(party.wound_troops("aurelia_knight", 2) == 2, "Wounding must return the actual increase") and ok
	ok = _assert_true(party.wound_troops("aurelia_knight", 9) == 2 and party.get_total_troops() == 5, "Wounding must clamp without changing headcount") and ok
	ok = _assert_true(party.wound_troops("missing", 2) == 0 and party.wound_troops("aurelia_knight", -1) == 0, "Invalid wounds must be harmless") and ok
	ok = _assert_true(DataRegistry.default_formation_for({"mounted": true, "ammo": 5}) == "loose", "Mounted ranged formation changed") and ok
	ok = _assert_true(DataRegistry.default_formation_for({"mounted": true}) == "wedge", "Mounted melee formation changed") and ok
	ok = _assert_true(DataRegistry.default_formation_for({"shield_block_front": 0.45}) == "shield_wall", "Shield formation threshold changed") and ok
	ok = _assert_true(is_equal_approx(DataRegistry.estimate_troop_strength({"tier": 3, "mounted": true}, 4), 248.32), "Regular cavalry strength must use 1.28") and ok
	ok = _assert_true(is_equal_approx(CampaignHero.estimate_combat_strength(100.0, 20.0, 10.0, 2, true, 0.5), 39.15), "Hero strength must include cleave and discount the whole score by HP") and ok
	ok = _assert_true(is_equal_approx(CampaignHero.estimate_combat_strength(100.0, 20.0, 10.0, 2, true, 0.1), 19.575), "Hero HP estimate must retain its 25% floor") and ok

	var modal: CampaignBattleGroupModal = CampaignBattleGroupModal.new()
	for case_idx in range(12):
		var cw: CampaignWorld = CampaignWorld.new()
		cw.start_new_campaign("aurelia", "Shared strength contract", 90001 + case_idx)
		var regular_groups: Array[Dictionary] = [{"unit_id": "aurelia_knight", "count": 4}]
		cw.player.heroes.clear()
		cw.player.troops = [{"unit_id": "aurelia_knight", "count": 6, "wounded": 2, "xp": 0}]
		ok = _assert_true(is_equal_approx(cw.player.get_combat_strength(cw.registry), modal._compute_groups_strength(regular_groups, cw.registry)), "Party and UI regular strength diverged") and ok
		var hero: CampaignHero = CampaignHero.create_player_hero("Estimate contract", "aurelia", cw.hero_data)
		hero.skills["prowess"] = [10, 40, 75][case_idx % 3]
		hero.hp_ratio = [0.4, 0.7, 1.0][case_idx % 3]
		cw.player.heroes = [hero]
		cw.player.troops.clear()
		var bandit: CampaignParty = cw.bandits[0]
		bandit.heroes.clear()
		var enemy_count: int = maxi(1, int(round(hero.get_combat_strength(cw.hero_rules) / 12.5)))
		bandit.troops = [{"unit_id": "aurelia_levy", "count": enemy_count, "wounded": 0, "xp": 0}]
		var expected_rng: RandomNumberGenerator = RandomNumberGenerator.new()
		expected_rng.seed = cw.rng.seed
		expected_rng.state = cw.rng.state
		var tac_mult: float = float(cw.get_player_modifiers().get("auto_resolve_power_mult", 1.0))
		var expected_player: float = hero.get_combat_strength(cw.hero_rules) * tac_mult * expected_rng.randf_range(0.88, 1.12) * clampf(0.85 + cw.player.morale * 0.003, 0.75, 1.15)
		var expected_enemy: float = bandit.get_combat_strength(cw.registry, cw.hero_rules) * expected_rng.randf_range(0.88, 1.12)
		var hero_ids: Array[String] = [hero.id]
		var debrief: Dictionary = cw.resolve_auto_battle(bandit.id, [], hero_ids, hero.id, true)
		ok = _assert_true(not debrief.is_empty() and bool(debrief["victory"]) == (expected_player >= expected_enemy), "Auto battle must use the same deployed hero estimate (case %d)" % case_idx) and ok
	modal.free()
	var registry: DataRegistry = DataRegistry.new()
	registry.load_all()
	for tier in range(1, 6):
		var standalone_ai: BattleAI = BattleAI.new(1, tier)
		ok = _assert_true(standalone_ai.profile == registry.get_ai_profile_by_tier(tier), "Standalone AI must load tier %d from the shared JSON source" % tier) and ok

	GameSession.clear_all()
	ok = _assert_true(GameSession.consume_battle_return().is_empty(), "No return should be consumed outside campaign_return") and ok
	var result: BattleResult = BattleResult.new()
	GameSession.complete_campaign_battle(result, true)
	var payload: Dictionary = GameSession.consume_battle_return()
	ok = _assert_true(payload.get("result") == result and bool(payload.get("retreated", false)), "Return payload lost result or retreat flag") and ok
	ok = _assert_true(GameSession.mode == "campaign" and GameSession.last_battle_result == null and not GameSession.last_battle_retreated, "Consumed return must clear pending results") and ok
	ok = _assert_true(GameSession.consume_battle_return().is_empty(), "Battle result must only be consumed once") and ok
	ok = _assert_true(GameSession.DEFAULT_SAVE_PATH == CampaignWorld.DEFAULT_SAVE_PATH, "Legacy save-path alias changed") and ok
	GameSession.clear_all()
	_record("Test 13 (Shared Rules & Battle Return)", ok, "wound limits, formation defaults, UI/auto strength, one-shot return, save alias")


func _assert_true(cond: bool, msg: String) -> bool:
	if not cond:
		printerr("  [ASSERT FAIL] %s" % msg)
		return false
	return true


func _record(name: String, ok: bool, detail: String = "") -> void:
	if ok:
		_passed += 1
		print("[PASS] %s%s" % [name, (" -- " + detail) if not detail.is_empty() else ""])
	else:
		_failed += 1
		printerr("[FAIL] %s%s" % [name, (" -- " + detail) if not detail.is_empty() else ""])


func _test_1_six_kingdom_map_integrity() -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	var ok: bool = _assert_true(cw.start_new_campaign("aurelia", "测试佣兵团", 10101), "Campaign failed to initialize")
	ok = _assert_true(cw.settlements.size() == 102, "Expected 102 settlements, got %d" % cw.settlements.size()) and ok

	var towns: int = 0
	var castles: int = 0
	var villages: int = 0
	var fac_counts: Dictionary = {}
	for s in cw.settlements:
		ok = _assert_true(not cw.terrain.is_in_sea(s.pos.x, s.pos.y), "Settlement %s is in sea!" % s.id) and ok
		ok = _assert_true(cw.terrain.is_passable(s.pos.x, s.pos.y), "Settlement %s is not passable!" % s.id) and ok
		fac_counts[s.faction_id] = int(fac_counts.get(s.faction_id, 0)) + 1
		if s.kind == "town":
			towns += 1
		elif s.kind == "castle":
			castles += 1
		elif s.kind == "village":
			villages += 1

	ok = _assert_true(towns == 20 and castles == 31 and villages == 51, "Counts T=%d C=%d V=%d" % [towns, castles, villages]) and ok
	for fid in ["aurelia", "greystone", "valgard", "frostmarch", "ashland", "solari"]:
		ok = _assert_true(int(fac_counts.get(fid, 0)) == 16, "Faction %s settlement count != 16" % fid) and ok
	ok = _assert_true(int(fac_counts.get("crownlands", 0)) == 5 and int(fac_counts.get("whitegull", 0)) == 1, "Neutral hubs count mismatch") and ok

	# Biome checks at kingdom capitals (v0.11.0 480x350 geography)
	var p_aur: Vector2 = cw.get_settlement("aurelia_capital").pos
	var p_gry: Vector2 = cw.get_settlement("greystone_city").pos
	var p_frs: Vector2 = cw.get_settlement("frostmarch_citadel").pos
	var p_ash: Vector2 = cw.get_settlement("ashland_ordu").pos
	var p_sol: Vector2 = cw.get_settlement("solari_oasis").pos
	ok = _assert_true(cw.terrain.get_biome(p_aur.x, p_aur.y) == "temperate", "Aurelion should be temperate") and ok
	ok = _assert_true(cw.terrain.get_biome(p_gry.x, p_gry.y) == "highland", "Greystone should be highland") and ok
	ok = _assert_true(cw.terrain.get_biome(p_frs.x, p_frs.y) == "snow", "Frostspire should be snow") and ok
	ok = _assert_true(cw.terrain.get_biome(p_ash.x, p_ash.y) == "steppe", "Tulga Ordu should be steppe") and ok
	ok = _assert_true(cw.terrain.get_biome(p_sol.x, p_sol.y) == "desert", "Solaris should be desert") and ok
	ok = _assert_true(cw.bandits.size() >= 18, "Expected >=18 bandits spawned, got %d" % cw.bandits.size()) and ok
	_record("Test 1 (6-Kingdom Map & Biomes)", ok, "settlements=%d (20T/31C/51V), bandits=%d" % [cw.settlements.size(), cw.bandits.size()])


func _test_2_warband_time_flow() -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "时间测试团", 20202)
	var h0: float = cw.campaign_hours
	var ok: bool = true

	# Stationary -> time must NOT advance
	ok = _assert_true(not cw.is_time_flowing(), "Time should not flow while stationary") and ok
	cw.step(0.1)
	ok = _assert_true(is_equal_approx(cw.campaign_hours, h0), "Hours advanced while stationary!") and ok

	# Issue move -> time flows
	cw.order_move_to(cw.player.pos + Vector2(18.0, 0.0))
	ok = _assert_true(cw.is_time_flowing(), "Time should flow while moving") and ok
	var p0: Vector2 = cw.player.pos
	cw.step(0.1)
	ok = _assert_true(cw.campaign_hours > h0, "Hours did not advance while moving") and ok
	ok = _assert_true(cw.player.pos.distance_to(p0) > 0.1, "Player did not move") and ok

	# Manual pause freezes even while moving
	var h1: float = cw.campaign_hours
	cw.time_paused = true
	cw.step(0.1)
	ok = _assert_true(is_equal_approx(cw.campaign_hours, h1), "Hours advanced during manual pause") and ok
	cw.time_paused = false

	# Stop player -> time freezes again
	cw.stop_player()
	var h2: float = cw.campaign_hours
	cw.step(0.1)
	ok = _assert_true(is_equal_approx(cw.campaign_hours, h2), "Hours advanced after stop") and ok

	# Camp/wait -> time flows while stationary
	cw.set_waiting_in_camp(true)
	cw.step(0.1)
	ok = _assert_true(cw.campaign_hours > h2, "Hours did not advance while camping") and ok
	_record("Test 2 (Warband Time Flow)", ok, "stationary=paused, move=flowing, camp=flowing")


func _test_3_settlements_economy_and_bounties() -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "商贸佣兵团", 30303)
	var ok: bool = true

	# Village recruitment
	var vil: CampaignSettlement = cw.get_settlement("aurelia_vil_1")
	var before_troops: int = cw.player.get_total_troops()
	var before_gold: int = cw.player.gold
	var r_res: Dictionary = cw.recruit_from_village(vil.id, 3)
	ok = _assert_true(bool(r_res.get("ok", false)) and int(r_res.get("recruited", 0)) == 3, "Village recruit failed") and ok
	ok = _assert_true(cw.player.get_total_troops() == before_troops + 3, "Troop count mismatch after recruit") and ok
	ok = _assert_true(cw.player.gold == before_gold - 3 * vil.recruit_cost, "Gold mismatch after recruit") and ok

	# Town food purchase, dynamic trade good buy/sell, prisoner ransom
	var town: CampaignSettlement = cw.get_settlement("aurelia_capital")
	var food_before: float = cw.player.get_total_food_rations(cw.item_catalog)
	var buy_res: Dictionary = cw.buy_food_from_town(town.id, "cheese", 1)
	ok = _assert_true(bool(buy_res.get("ok", false)), "Buy cheese failed") and ok
	ok = _assert_true(cw.player.get_total_food_rations(cw.item_catalog) > food_before + 10.0, "Food rations did not increase") and ok

	var wine_spec: Dictionary = cw.item_catalog.get_item("aurelia_wine")
	var wine_buy_before: int = town.get_item_buy_price(wine_spec, cw.item_catalog, cw.get_player_modifiers())
	var buy_wine: Dictionary = cw.buy_item_from_town(town.id, "aurelia_wine", 2)
	ok = _assert_true(bool(buy_wine.get("ok", false)) and int(buy_wine["bought"]) == 2, "Buy trade wine failed") and ok
	var wine_buy_after: int = town.get_item_buy_price(wine_spec, cw.item_catalog, cw.get_player_modifiers())
	ok = _assert_true(wine_buy_after >= wine_buy_before, "Buying from town should not decrease local price") and ok
	var g_pre_sell: int = cw.player.gold
	var sell_res: Dictionary = cw.sell_item_to_town(town.id, "aurelia_wine", 2)
	ok = _assert_true(bool(sell_res.get("ok", false)) and int(sell_res["gold_earned"]) > 0, "Sell trade wine failed") and ok
	ok = _assert_true(cw.player.gold == g_pre_sell + int(sell_res["gold_earned"]) and cw.player.get_item_count("aurelia_wine") == 0, "Trade item not cleared/paid") and ok

	cw.player.add_prisoners("aurelia_levy", 2, 12)
	var g_pre_ransom: int = cw.player.gold
	var ran_res: Dictionary = cw.ransom_all_prisoners_at_town(town.id)
	ok = _assert_true(bool(ran_res.get("ok", false)) and int(ran_res["gold_earned"]) == 56, "Ransom mismatch") and ok
	ok = _assert_true(cw.player.gold == g_pre_ransom + 56 and cw.player.get_total_prisoners() == 0, "Prisoners not ransomed") and ok

	# Town mercenary bounty accept -> progress -> turn in
	var acc_res: Dictionary = cw.accept_town_bounty(town.id)
	ok = _assert_true(bool(acc_res.get("ok", false)) and not cw.active_bounty.is_empty(), "Bounty accept failed") and ok
	var req_n: int = int(cw.active_bounty["required"])
	cw.active_bounty["progress"] = req_n
	var g_pre_bounty: int = cw.player.gold
	var r_pre_bounty: int = cw.player.renown
	var turn_res: Dictionary = cw.turn_in_bounty(town.id)
	ok = _assert_true(bool(turn_res.get("ok", false)), "Bounty turn-in failed") and ok
	ok = _assert_true(cw.player.gold > g_pre_bounty and cw.player.renown > r_pre_bounty, "Bounty rewards missing") and ok
	ok = _assert_true(cw.active_bounty.is_empty(), "Active bounty not cleared") and ok
	_record("Test 3 (Settlements, Economy & Bounties)", ok, "recruit=3, trade=ok, ransom=+56, bounty=ok")


func _test_4_branching_troop_upgrades() -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "进阶测试团", 40404)
	var ok: bool = true

	# Aurelia Militia (T2) branches into aurelia_footman (T3) AND aurelia_skirmisher (T3)
	cw.player.add_xp("aurelia_militia", 600)
	var can_up: int = cw.player.get_upgradable_count("aurelia_militia", cw.registry, cw.rules)
	ok = _assert_true(can_up >= 4, "Expected >=4 upgradable militia, got %d" % can_up) and ok

	# Reject invalid cross-tree target
	var bad_res: Dictionary = cw.player.upgrade_troop("aurelia_militia", "aurelia_knight", 1, cw.registry, cw.rules)
	ok = _assert_true(not bool(bad_res.get("ok", false)), "Invalid upgrade target should fail") and ok

	# Upgrade 2 into Footman and 2 into Skirmisher
	var u1: Dictionary = cw.player.upgrade_troop("aurelia_militia", "aurelia_footman", 2, cw.registry, cw.rules)
	var u2: Dictionary = cw.player.upgrade_troop("aurelia_militia", "aurelia_skirmisher", 2, cw.registry, cw.rules)
	ok = _assert_true(bool(u1.get("ok", false)) and int(u1["upgraded"]) == 2, "Footman branch failed") and ok
	ok = _assert_true(bool(u2.get("ok", false)) and int(u2["upgraded"]) == 2, "Skirmisher branch failed") and ok
	ok = _assert_true(cw.player.get_ready_count_for("aurelia_footman") == 2, "Footman count should be 2") and ok
	ok = _assert_true(cw.player.get_ready_count_for("aurelia_skirmisher") == 6, "Skirmisher count should be 4+2=6") and ok
	_record("Test 4 (Branching Troop Upgrades)", ok, "militia -> 2 footman + 2 skirmisher, invalid rejected")


func _test_5_free_battle_grouping_and_cap() -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "编组测试团", 50505)
	var ok: bool = true

	# Add 8 distinct unit types + a tiny 2-man elite squad
	cw.player.troops.clear()
	var sample_units: Array[String] = [
		"aurelia_levy", "aurelia_militia", "aurelia_footman", "aurelia_infantry",
		"aurelia_sergeant", "aurelia_skirmisher", "aurelia_crossbowman", "aurelia_knight"
	]
	for uid in sample_units:
		cw.player.add_troops(uid, 5)
	cw.player.remove_troops("aurelia_knight", 3) # Leave exactly 2 Knights

	# Try submitting 8 squads -> must cap strictly at max_battle_squads (6)
	var over_cap: Array[Dictionary] = []
	for uid in sample_units:
		over_cap.append({"unit_id": uid, "count": 5, "formation_id": "line", "is_commander": false})
	var validated: Array[Dictionary] = cw.player.validate_battle_groups(over_cap, cw.registry, cw.get_max_battle_squads())
	ok = _assert_true(validated.size() == 6, "Expected squad cap 6, got %d" % validated.size()) and ok

	# Free split of one unit type into 2 squads + exact tiny squad count (2 Knights, never inflated to 4!)
	var custom_groups: Array[Dictionary] = [
		{"unit_id": "aurelia_knight", "count": 2, "formation_id": "wedge", "is_commander": true},
		{"unit_id": "aurelia_levy", "count": 3, "formation_id": "shield_wall", "is_commander": false},
		{"unit_id": "aurelia_levy", "count": 2, "formation_id": "line", "is_commander": false},
		{"unit_id": "aurelia_levy", "count": 10, "formation_id": "line", "is_commander": false}, # Exceeds remaining 0 -> must be dropped!
	]
	var clean_groups: Array[Dictionary] = cw.player.validate_battle_groups(custom_groups, cw.registry, 6)
	ok = _assert_true(clean_groups.size() == 3, "Expected 3 valid squads after pool clamp, got %d" % clean_groups.size()) and ok
	ok = _assert_true(int(clean_groups[0]["count"]) == 2, "Knight count should stay 2") and ok

	# Verify BattleSetup.create_campaign_battle NEVER inflates count=2 to 4
	var setup: BattleSetup = BattleSetup.create_campaign_battle(
		cw.registry,
		cw.terrain.build_battle_scene_params(cw.player.pos),
		"aurelia",
		clean_groups,
		"greystone",
		[{"unit_id": "greystone_tribesman", "count": 6, "formation_id": "line", "is_commander": true}]
	)
	var knight_sq_cnt: int = 0
	for sq_spec in setup.squads:
		if int(sq_spec["team"]) == 0 and String(sq_spec["unit_id"]) == "aurelia_knight":
			knight_sq_cnt = int(sq_spec["count"])
	ok = _assert_true(knight_sq_cnt == 2, "BattleSetup inflated 2 knights to %d!" % knight_sq_cnt) and ok
	_record("Test 5 (Free Battle Grouping & Cap)", ok, "cap=6 enforced, split=ok, 2-man squad preserved")


func _test_6_bandit_ai_chase_flee_and_encounter() -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "追击测试团", 60606)
	var ok: bool = true

	# Place a weak bandit near strong player -> should FLEE
	var b_weak: CampaignParty = cw.bandits[0]
	b_weak.troops = [{"unit_id": "aurelia_levy", "count": 3, "wounded": 0, "xp": 0}]
	b_weak.pos = cw.player.pos + Vector2(10.0, 0.0)
	b_weak.encounter_cooldown = 0.0
	cw.set_waiting_in_camp(true)
	cw.step(0.1)
	ok = _assert_true(b_weak.ai_state == "flee", "Weak bandit should flee, got %s" % b_weak.ai_state) and ok

	# Make bandit much stronger -> should CHASE
	b_weak.troops = [{"unit_id": "aurelia_knight", "count": 20, "wounded": 0, "xp": 0}]
	cw.step(0.1)
	ok = _assert_true(b_weak.ai_state == "chase", "Strong bandit should chase, got %s" % b_weak.ai_state) and ok

	# Place within encounter radius -> triggers pending_encounter_bandit_id
	b_weak.pos = cw.player.pos + Vector2(2.0, 0.0)
	cw.step(0.05)
	ok = _assert_true(cw.pending_encounter_bandit_id == b_weak.id, "Encounter did not trigger!") and ok

	# Retreat can fail against a pursuing enemy: then the encounter stays pending, a second attempt is
	# refused, and leaving a rearguard always breaks away (rearguard captured by the enemy).
	var pv: Dictionary = cw.get_retreat_preview(b_weak.id)
	ok = _assert_true(bool(pv["pursuit"]) and float(pv["chance"]) > 0.0 and float(pv["chance"]) < 1.0, "Strong chaser should pursue with a partial escape chance: %s" % str(pv)) and ok
	var ret: Dictionary = cw.attempt_retreat_from_encounter(b_weak.id)
	if not bool(ret.get("ok", false)):
		ok = _assert_true(bool(ret.get("caught", false)) and cw.pending_encounter_bandit_id == b_weak.id, "Failed retreat must keep the encounter pending") and ok
		var again: Dictionary = cw.attempt_retreat_from_encounter(b_weak.id)
		ok = _assert_true(not bool(again.get("ok", true)), "Second retreat attempt must be refused once caught") and ok
		var troops_before: int = cw.player.get_total_troops()
		var pris_before: int = b_weak.get_total_prisoners()
		var rg: Dictionary = cw.retreat_with_rearguard(b_weak.id)
		ok = _assert_true(bool(rg.get("ok", false)) and int(rg["lost"]) > 0 and cw.player.get_total_troops() == troops_before - int(rg["lost"]), "Rearguard should cost troops: %s" % str(rg)) and ok
		ok = _assert_true(b_weak.get_total_prisoners() == pris_before + int(rg["lost"]), "Rearguard should be captured by the enemy") and ok
	ok = _assert_true(cw.pending_encounter_bandit_id.is_empty() and cw.retreat_failed_bandit_id.is_empty(), "Escape should clear the encounter") and ok
	ok = _assert_true(cw.player.encounter_cooldown > 1.0, "Retreat should apply encounter cooldown") and ok
	# A much weaker enemy never pursues: free escape
	b_weak.troops = [{"unit_id": "outlaw_looter", "count": 1, "wounded": 0, "xp": 0}]
	ok = _assert_true(not bool(cw.get_retreat_preview(b_weak.id)["pursuit"]), "A hopeless enemy should not pursue") and ok
	_record("Test 6 (Bandit AI Chase/Flee & Encounter)", ok, "flee=ok, chase=ok, encounter+retreat=ok")


func _test_7_end_to_end_tactical_battle_bridge() -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "实战联调团", 70707)
	var ok: bool = true

	# Keep 4 knights in reserve and deploy 12 sergeants + 6 crossbowmen vs 8 looters
	cw.player.troops = [
		{"unit_id": "aurelia_sergeant", "count": 12, "wounded": 0, "xp": 0},
		{"unit_id": "aurelia_crossbowman", "count": 6, "wounded": 0, "xp": 0},
		{"unit_id": "aurelia_knight", "count": 4, "wounded": 0, "xp": 0},
	]
	var bandit: CampaignParty = cw.bandits[0]
	bandit.troops = [{"unit_id": "aurelia_levy", "count": 8, "wounded": 0, "xp": 0}]
	var bandits_before: int = cw.bandits.size()
	var gold_before: int = cw.player.gold
	var renown_before: int = cw.player.renown

	var groups: Array[Dictionary] = [
		{"unit_id": "aurelia_sergeant", "count": 12, "formation_id": "shield_wall", "is_commander": true},
		{"unit_id": "aurelia_crossbowman", "count": 6, "formation_id": "loose", "is_commander": false},
	]
	var setup: BattleSetup = cw.prepare_encounter_battle(bandit.id, groups)
	ok = _assert_true(setup != null, "prepare_encounter_battle returned null") and ok

	# Run REAL BattleWorld headless until battle finishes (enable AI for team 0 too so battle fights to completion)
	setup.scene_params.team0_ai_tier = 3
	var bw: BattleWorld = BattleWorld.new()
	ok = _assert_true(bw.initialize(setup, cw.registry, true), "BattleWorld init failed") and ok
	var ticks: int = 0
	while not bw.battle_over and ticks < 3600:
		bw.step(1.0 / 30.0)
		ticks += 1
	ok = _assert_true(bw.battle_over and bw.winner_team == 0, "Expected T0 victory, over=%s winner=%d" % [str(bw.battle_over), bw.winner_team]) and ok

	var res: BattleResult = bw.build_result()
	var debrief: Dictionary = cw.apply_battle_result(res, false)
	ok = _assert_true(bool(debrief.get("victory", false)), "Debrief should report victory") and ok
	ok = _assert_true(cw.player.get_ready_count_for("aurelia_knight") == 4, "Reserve knights must be 100%% untouched!") and ok
	ok = _assert_true(cw.bandits.size() == bandits_before - 1, "Defeated bandit was not removed") and ok
	ok = _assert_true(cw.player.gold > gold_before, "Victory did not grant direct gold") and ok
	# 8 T1 levies -> purse (30 + 8*4) * loot_mult (>= 0.85) ~ 53+ (rules.battle_rewards.purse); spoils go to the baggage
	ok = _assert_true(cw.player.gold - gold_before == int(debrief.get("gold_loot", 0)) and int(debrief.get("gold_loot", 0)) >= 40, "Victory direct gold reward mismatch") and ok
	ok = _assert_true(cw.player.renown > renown_before, "Victory did not grant renown") and ok
	ok = _assert_true(int(debrief.get("xp_total", 0)) > 0, "No XP awarded") and ok
	_record("Test 7 (End-to-End Overworld <-> BattleWorld)", ok, "time=%.1fs, direct_gold=+%d, xp=+%d, reserve=4/4" % [
		bw.elapsed_time,
		cw.player.gold - gold_before,
		int(debrief.get("xp_total", 0)),
	])


func _test_8_payroll_starvation_and_town_rest() -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "后勤测试团", 80808)
	# Clear roaming bandits & templates so 14-day camping test isn't interrupted by an ambush
	cw.bandits.clear()
	cw.bandit_templates = []
	var ok: bool = true

	var expected_wage: int = cw.player.get_weekly_wage(cw.registry, cw.rules, cw.get_player_modifiers())
	ok = _assert_true(expected_wage > 0, "Weekly wage should be > 0") and ok
	cw.player.gold = expected_wage + 100
	# Give plenty of food so starvation doesn't trigger
	cw.player.add_food_rations("grain", 200.0, cw.item_catalog)

	# Simulate 7 full days camping (7 * 24 = 168 hours -> at 2.5x * 1.65 = 4.125 h/s -> ~42s)
	cw.time_speed = 2.5
	cw.set_waiting_in_camp(true)
	for _i in range(460):
		cw.step(0.1)
	ok = _assert_true(cw.get_current_day() >= 8, "Should have reached Day 8, got Day %d" % cw.get_current_day()) and ok
	ok = _assert_true(cw.player.gold == 100, "Expected gold=100 after payroll, got %d" % cw.player.gold) and ok

	# Bankrupt payroll test (gold=20 < wage) -> gold floors at 0, morale drops
	cw.player.gold = 20
	var morale_pre: float = cw.player.morale
	for _j in range(460):
		cw.step(0.1)
	ok = _assert_true(cw.player.gold == 0, "Bankrupt gold must clamp to 0, got %d" % cw.player.gold) and ok
	ok = _assert_true(cw.player.morale < morale_pre, "Morale should drop on missed payroll") and ok

	# Town rest healing test
	cw.player.gold = 300
	cw.player.troops[0]["wounded"] = mini(4, int(cw.player.troops[0]["count"]))
	var w_before: int = cw.player.get_wounded_troops()
	var rest_res: Dictionary = cw.start_resting_in_town("aurelia_capital")
	ok = _assert_true(bool(rest_res.get("ok", false)), "Start town rest failed") and ok
	for _k in range(140):
		cw.step(0.1)
	ok = _assert_true(cw.player.get_wounded_troops() < w_before, "Town rest did not heal wounded!") and ok
	_record("Test 8 (Weekly Payroll, Bankruptcy & Town Rest)", ok, "wage=%d, bankrupt_gold=0, wounded %d->%d" % [
		expected_wage, w_before, cw.player.get_wounded_troops()
	])


func _test_9_json_save_load_roundtrip() -> void:
	var cw1: CampaignWorld = CampaignWorld.new()
	cw1.start_new_campaign("solari", "沙漠鹰佣兵团", 90909)
	cw1.player.gold = 1234
	cw1.player.renown = 42
	cw1.player.add_xp("solari_recruit", 180)
	cw1.player.add_prisoners("aurelia_levy", 3, 12)
	cw1.player.add_item("solari_silk", 3)
	cw1.player.add_item("pack_mule", 2)
	cw1.accept_town_bounty("solari_oasis")

	var save_path: String = "res://.tmp_test_campaign_save.json"
	var ok: bool = _assert_true(cw1.save_to_file(save_path), "save_to_file failed")

	var cw2: CampaignWorld = CampaignWorld.new()
	ok = _assert_true(cw2.load_from_file(save_path), "load_from_file failed") and ok
	if cw2.player != null:
		ok = _assert_true(cw2.player.name_zh == "沙漠鹰佣兵团", "Party name mismatch") and ok
		ok = _assert_true(cw2.player.gold == 1234 and cw2.player.renown == 42, "Gold/renown mismatch") and ok
		ok = _assert_true(cw2.player.get_total_prisoners() == 3, "Prisoners mismatch") and ok
		ok = _assert_true(cw2.player.get_item_count("solari_silk") == 3 and cw2.player.get_item_count("pack_mule") >= 2, "Strategic inventory mismatch") and ok
		ok = _assert_true(cw2.settlements.size() == 102 and cw2.bandits.size() == cw1.bandits.size(), "Entity count mismatch") and ok
		ok = _assert_true(not cw2.active_bounty.is_empty(), "Active bounty lost on reload") and ok
	else:
		ok = _assert_true(false, "Reloaded player is null")

	if FileAccess.file_exists(save_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(save_path))
	_record("Test 9 (JSON Save/Load Round-Trip)", ok, "all campaign state restored losslessly")


func _test_10_grouping_order_retreat_xp_and_edge_cases() -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "边界回归团", 101010)
	var ok: bool = true

	# 1. Exact hotkey order: Hero [1] followed by [2] cav, [3] ranged, [4] melee preserved in BattleSetup & BattleWorld
	cw.player.troops = [
		{"unit_id": "aurelia_knight", "count": 6, "wounded": 0, "xp": 0},
		{"unit_id": "aurelia_crossbowman", "count": 6, "wounded": 0, "xp": 0},
		{"unit_id": "aurelia_sergeant", "count": 6, "wounded": 0, "xp": 0},
	]
	var desired: Array[Dictionary] = [
		{"unit_id": "aurelia_knight", "count": 6, "formation_id": "wedge", "is_commander": false},
		{"unit_id": "aurelia_crossbowman", "count": 6, "formation_id": "loose", "is_commander": false},
		{"unit_id": "aurelia_sergeant", "count": 6, "formation_id": "shield_wall", "is_commander": false},
	]
	var ord_setup: BattleSetup = cw.prepare_encounter_battle(cw.bandits[0].id, desired)
	var bw_ord: BattleWorld = BattleWorld.new()
	ok = _assert_true(bw_ord.initialize(ord_setup, cw.registry, true), "Order test BattleWorld init failed") and ok
	var actual_order: Array[String] = []
	var regular_cmd_count: int = 0
	var hero_cmd_count: int = 0
	for sq in bw_ord.squads:
		if sq.team == 0:
			actual_order.append(sq.unit_id)
			if sq.is_commander_squad:
				if sq.is_hero_squad:
					hero_cmd_count += 1
				else:
					regular_cmd_count += 1
	ok = _assert_true(
		actual_order == ["hero::hero_player", "aurelia_knight", "aurelia_crossbowman", "aurelia_sergeant"],
		"Squad hotkey order scrambled: %s" % str(actual_order)
	) and ok
	ok = _assert_true(
		hero_cmd_count == 1 and regular_cmd_count == 0,
		"Expected hero as sole commander (hero=%d, reg=%d)" % [hero_cmd_count, regular_cmd_count]
	) and ok

	# 2. Large squad (>60 soldiers) never silently truncated
	cw.player.troops = [{"unit_id": "aurelia_levy", "count": 75, "wounded": 0, "xp": 0}]
	var big_setup: BattleSetup = cw.prepare_encounter_battle(cw.bandits[0].id, [
		{"unit_id": "aurelia_levy", "count": 75, "formation_id": "line", "is_commander": false}
	])
	var deployed_big_regular: int = 0
	for sp in big_setup.squads:
		if int(sp["team"]) == 0 and not bool(sp.get("is_hero", false)):
			deployed_big_regular += int(sp["count"])
	ok = _assert_true(deployed_big_regular == 75, "Large squad truncated from 75 to %d" % deployed_big_regular) and ok

	# 3. Instant-retreat at t=0.0 must grant ZERO free XP and separate tokens cleanly
	cw.start_new_campaign("aurelia", "撤退防刷团", 111111)
	var b0: CampaignParty = cw.bandits[0]
	b0.pos = cw.player.pos + Vector2(1.0, 0.0)
	var ret_setup: BattleSetup = cw.prepare_encounter_battle(b0.id, cw.get_initial_battle_groups_for_player())
	var bw_ret: BattleWorld = BattleWorld.new()
	bw_ret.initialize(ret_setup, cw.registry, true)
	var res_t0: BattleResult = bw_ret.build_result()
	var deb_t0: Dictionary = cw.apply_battle_result(res_t0, true)
	var xp_after_retreat: int = 0
	for st in cw.player.troops:
		xp_after_retreat += int(st["xp"])
	ok = _assert_true(xp_after_retreat == 0 and int(deb_t0.get("xp_total", -1)) == 0, "Instant retreat leaked %d XP!" % xp_after_retreat) and ok
	ok = _assert_true(cw.player.pos.distance_to(b0.pos) > 3.4, "Player & bandit still overlapping after retreat") and ok

	# 4. Full branch upgrade migrates battle_groups_pref so upgraded veterans aren't dropped to reserve
	cw.start_new_campaign("aurelia", "进阶保留团", 121212)
	cw.player.add_xp("aurelia_militia", 1000)
	var up_res: Dictionary = cw.player.upgrade_troop("aurelia_militia", "aurelia_footman", 6, cw.registry, cw.rules)
	ok = _assert_true(bool(up_res.get("ok", false)), "Upgrade failed") and ok
	var init_groups: Array[Dictionary] = cw.get_initial_battle_groups_for_player()
	var found_footman: bool = false
	for g in init_groups:
		if String(g["unit_id"]) == "aurelia_footman" and int(g["count"]) == 6:
			found_footman = true
	ok = _assert_true(found_footman, "Upgraded footmen missing from initial battle groups: %s" % str(init_groups)) and ok

	# 5. Town rest refuses wasting gold when 0 wounded & morale >= 88
	cw.player.morale = 95.0
	var rest_deny: Dictionary = cw.start_resting_in_town("aurelia_capital")
	ok = _assert_true(not bool(rest_deny.get("ok", true)), "Town rest should reject full-health high-morale party") and ok

	# 6. 100% wounded regular troops with 0 deployed heroes: prepare returns null, retreat exits cleanly
	for st in cw.player.troops:
		st["wounded"] = int(st["count"])
	ok = _assert_true(cw.player.get_ready_troops() == 0, "Expected 0 ready troops") and ok
	ok = _assert_true(cw.prepare_encounter_battle(cw.bandits[0].id, [], [], "", true) == null, "Expected null BattleSetup when 0 heroes & 0 ready troops") and ok
	var w_ret: Dictionary = cw.attempt_retreat_from_encounter(cw.bandits[0].id)
	ok = _assert_true(bool(w_ret.get("ok", false)), "Retreat failed when 100% wounded") and ok

	_record("Test 10 (Order, 75-Man Squad, Retreat XP Guard, Upgrade Sync & 0-Ready)", ok, "all 6 regressions verified")


func _test_11_romance_heroes_leveling_resilience_and_tavern() -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "演义英雄团", 131313)
	var ok: bool = true

	# 1. Protagonist starts Lv.1, mounted by default, Romance-mode starter stats (can beat small looter packs, not armies)
	var ph: CampaignHero = cw.player.get_player_hero()
	ok = _assert_true(ph != null and ph.is_player and ph.level == 1 and ph.mounted, "Player hero should start Lv.1 mounted") and ok
	var lv1_hp: float = ph.get_computed_max_hp(cw.hero_rules)
	var lv1_atk: float = ph.get_computed_attack(cw.hero_rules)
	ok = _assert_true(lv1_hp >= 180.0 and lv1_hp <= 260.0 and lv1_atk <= 30.0 and ph.get_cleave_targets(cw.hero_rules) == 1, "Lv.1 hero stats out of Romance starter range: hp=%.1f atk=%.1f cleave=%d" % [lv1_hp, lv1_atk, ph.get_cleave_targets(cw.hero_rules)]) and ok

	# 2. Leveling grants Focus (1/lv) + Attribute (every 3 lvs); skills grow leadership party limit & prowess cleave
	var gained: int = ph.add_xp(1200, cw.hero_rules)
	ok = _assert_true(gained >= 4 and ph.focus_points == gained and ph.attribute_points >= 1, "Hero leveling failed: lv=%d foc=%d attr=%d" % [ph.level, ph.focus_points, ph.attribute_points]) and ok
	var lead_before: int = cw.player.get_party_limit(cw.rules, cw.get_player_modifiers())
	var a_res: Dictionary = cw.spend_hero_attribute_point(ph.id, "vigor")
	var f_res: Dictionary = cw.spend_hero_focus_point(ph.id, "prowess")
	ok = _assert_true(bool(a_res.get("ok", false)) and bool(f_res.get("ok", false)), "Spending attr/focus failed") and ok
	ph.skills["leadership"] = 40
	ok = _assert_true(cw.player.get_party_limit(cw.rules, cw.get_player_modifiers()) > lead_before, "Leadership skill should raise party limit") and ok
	ph.skills["prowess"] = 45
	ok = _assert_true(ph.get_cleave_targets(cw.hero_rules) >= 2 and ph.get_computed_attack(cw.hero_rules) > lv1_atk + 10.0, "Prowess growth & cleave unlock failed") and ok

	# 3. Tavern NPC companions populated across towns, hireable, max 3 deployed heroes enforced
	var total_tavern_heroes: int = 0
	var hired_ids: Array[String] = [ph.id]
	cw.player.gold = 3000
	for s in cw.settlements:
		if s.kind == "town":
			total_tavern_heroes += s.tavern_companions.size()
			while not s.tavern_companions.is_empty() and hired_ids.size() < 4:
				var ch_id: String = s.tavern_companions[0].id
				var hres: Dictionary = cw.hire_tavern_companion(s.id, ch_id)
				if bool(hres.get("ok", false)):
					hired_ids.append(ch_id)
	ok = _assert_true(total_tavern_heroes == 16, "Expected 16 unique tavern companions, got %d" % total_tavern_heroes) and ok
	ok = _assert_true(hired_ids.size() == 4, "Should have hired 3 companions + player = 4") and ok

	var val_h: Dictionary = cw.player.validate_deployed_heroes(hired_ids, hired_ids[1], cw.get_max_deployed_heroes())
	var dep_ids: Array[String] = val_h["hero_ids"] as Array[String]
	ok = _assert_true(dep_ids.size() == 3 and String(val_h["commander_id"]) == hired_ids[1], "Max 3 hero deploy cap or commander selection failed") and ok

	# 4. Rare bandit boss cap <= 4 on map (most bandits have 0 heroes)
	var boss_count: int = 0
	for b in cw.bandits:
		if not b.get_living_heroes().is_empty():
			boss_count += 1
	ok = _assert_true(boss_count <= 4, "Too many bandit bosses on map: %d" % boss_count) and ok

	# 5. Total War Romance Resilience: healthy knockout -> wounded; repeat knockout -> player immortal, companion risks KIA
	var comp_h: CampaignHero = cw.player.get_hero(hired_ids[1])
	var ko1: Dictionary = comp_h.apply_knockout(cw.hero_rules, cw.rng)
	ok = _assert_true(String(ko1["outcome"]) == "wounded" and not bool(ko1["died"]) and not comp_h.resilient and comp_h.wounded_days >= 4.0, "Healthy hero KO should wound, not kill") and ok
	# Recovery restores resilience
	for _d in range(6):
		comp_h.tick_daily_recovery(1.0)
	ok = _assert_true(comp_h.resilient and comp_h.wounded_days <= 0.01, "Daily recovery should restore hero resilience") and ok
	# Player repeat knockout is always immortal
	ph.apply_knockout(cw.hero_rules, cw.rng)
	var p_ko2: Dictionary = ph.apply_knockout(cw.hero_rules, cw.rng)
	ok = _assert_true(ph.alive and not bool(p_ko2["died"]) and String(p_ko2["outcome"]) == "gravely_wounded", "Player hero must never permanently die") and ok
	# Companion repeat knockout when wounded can kill
	var comp_died: bool = false
	for _try in range(12):
		var test_c: CampaignHero = CampaignHero.from_dict(comp_h.to_dict())
		test_c.resilient = false
		test_c.wounded_days = 4.0
		var r2: Dictionary = test_c.apply_knockout(cw.hero_rules, cw.rng)
		if bool(r2["died"]) and not test_c.alive:
			comp_died = true
			break
	ok = _assert_true(comp_died, "Wounded companion repeat KO should carry lethal KIA risk") and ok

	_record(
		"Test 11 (Romance Heroes, Leveling, Tavern NPCs & Resilience)",
		ok,
		"lv1_hp=%.0f->lv%d, companions=%d, bosses=%d<=2, resilience+KIA=ok" % [lv1_hp, ph.level, total_tavern_heroes, boss_count]
	)


func _test_12_defeat_capture_rescue_and_hero_save_roundtrip() -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "俘虏营救团", 141414)
	var ok: bool = true

	# Give player 30 healthy levies + player hero, simulate a DEFEAT where 20 levies survive battle (10 casualties)
	cw.player.troops = [{"unit_id": "aurelia_levy", "count": 30, "wounded": 0, "xp": 0}]
	var b0: CampaignParty = cw.bandits[0]
	b0.prisoners.clear()
	var setup: BattleSetup = cw.prepare_encounter_battle(b0.id, [
		{"unit_id": "aurelia_levy", "count": 30, "formation_id": "line", "is_commander": false}
	])
	ok = _assert_true(setup != null, "Setup failed for defeat capture test") and ok

	var fake_defeat: BattleResult = BattleResult.new()
	fake_defeat.finished = true
	fake_defeat.winner_team = 1
	fake_defeat.elapsed_time = 35.0
	fake_defeat.team_factions = {0: "aurelia", 1: b0.faction_id}
	fake_defeat.squad_results = [
		{
			"squad_id": 1, "team": 0, "unit_id": "hero::hero_player", "name_zh": "主角",
			"initial": 1, "survivors": 0, "casualties": 1, "routed": 0, "kills": 2, "xp": 80,
			"is_commander": true, "is_hero": true, "hero_id": "hero_player", "hp_remaining": 0.0, "max_hp": 100.0
		},
		{
			"squad_id": 2, "team": 0, "unit_id": "aurelia_levy", "name_zh": "奥瑞恩征召兵",
			"initial": 30, "survivors": 20, "casualties": 10, "routed": 20, "kills": 4, "xp": 120,
			"is_commander": false, "is_hero": false, "hero_id": ""
		},
		{
			"squad_id": 3, "team": 1, "unit_id": "aurelia_levy", "name_zh": "强盗",
			"initial": 20, "survivors": 16, "casualties": 4, "routed": 0, "kills": 11, "xp": 200,
			"is_commander": false, "is_hero": false, "hero_id": ""
		},
	]
	var deb_defeat: Dictionary = cw.apply_battle_result(fake_defeat, false)
	var cap_n: int = int(deb_defeat.get("player_captured", 0))
	var des_n: int = int(deb_defeat.get("player_deserted", 0))
	ok = _assert_true(cap_n > 0 and b0.get_total_prisoners() == cap_n, "Defeat survivors should be captured into winning bandit prisoners (cap=%d, b_pris=%d)" % [cap_n, b0.get_total_prisoners()]) and ok
	ok = _assert_true(cw.player.get_total_troops() < 25, "Defeated soldiers should NOT all return free (left=%d)" % cw.player.get_total_troops()) and ok
	var ph: CampaignHero = cw.player.get_player_hero()
	ok = _assert_true(ph != null and ph.alive and not ph.resilient, "Knocked-out protagonist should escape wounded (never captured)") and ok

	# Now player hunts down the SAME bandit and WINS -> rescues captured soldiers!
	var troops_before_rescue: int = cw.player.get_total_troops()
	cw.player.add_troops("aurelia_knight", 12)
	var win_setup: BattleSetup = cw.prepare_encounter_battle(b0.id, [
		{"unit_id": "aurelia_knight", "count": 12, "formation_id": "wedge", "is_commander": false}
	], [], "", true)
	ok = _assert_true(win_setup != null, "Win setup failed") and ok
	var fake_win: BattleResult = BattleResult.new()
	fake_win.finished = true
	fake_win.winner_team = 0
	fake_win.elapsed_time = 20.0
	fake_win.team_factions = {0: "aurelia", 1: b0.faction_id}
	fake_win.squad_results = [
		{
			"squad_id": 1, "team": 0, "unit_id": "aurelia_knight", "name_zh": "奥瑞恩重装骑士",
			"initial": 12, "survivors": 12, "casualties": 0, "routed": 0, "kills": 16, "xp": 500,
			"is_commander": false, "is_hero": false, "hero_id": ""
		},
		{
			"squad_id": 2, "team": 1, "unit_id": "aurelia_levy", "name_zh": "强盗",
			"initial": 16, "survivors": 0, "casualties": 16, "routed": 0, "kills": 0, "xp": 40,
			"is_commander": false, "is_hero": false, "hero_id": ""
		},
	]
	var deb_win: Dictionary = cw.apply_battle_result(fake_win, false)
	var rescued: int = int(deb_win.get("rescued_troops", 0))
	ok = _assert_true(rescued > 0 and cw.player.get_total_troops() == troops_before_rescue + 12 + rescued, "Winning vs captor bandit should rescue captured troops (rescued=%d)" % rescued) and ok

	# Save/Load round-trip preserves hero wounded state, level, stat points, and tavern companions
	ph.add_xp(300, cw.hero_rules)
	var snap: Dictionary = cw.to_dict()
	var cw2: CampaignWorld = CampaignWorld.new()
	ok = _assert_true(cw2.load_from_dict(snap, cw.registry), "Hero save load_from_dict failed") and ok
	var ph2: CampaignHero = cw2.player.get_player_hero()
	ok = _assert_true(
		ph2 != null and ph2.level == ph.level and ph2.focus_points == ph.focus_points and ph2.attribute_points == ph.attribute_points and ph2.resilient == ph.resilient and is_equal_approx(ph2.wounded_days, ph.wounded_days),
		"Hero state mismatch after JSON roundtrip"
	) and ok

	_record(
		"Test 12 (Defeat Capture/Desertion, Prisoner Rescue & Hero Save)",
		ok,
		"captured=%d, deserted=%d, rescued=%d, hero_save=ok" % [cap_n, des_n, rescued]
	)


func _test_14_pursuit_follow_bridges_and_safe_retreat() -> void:
	print("\n--- Test 14: Dynamic Pursuit, Friendly Follow, River Bridges & Safe Retreat ---")
	var cw: CampaignWorld = CampaignWorld.new()
	var ok: bool = _assert_true(cw.start_new_campaign("aurelia", "追击测验团", 420619), "start_new_campaign failed")

	# 1. Explicit right-click orders auto-unpause the map
	cw.time_paused = true
	cw.order_move_to(cw.player.pos + Vector2(6.0, 0.0))
	ok = _assert_true(not cw.time_paused and cw.player.is_moving, "order_move_to must auto-unpause and move") and ok

	# 2. Dynamic bandit pursuit tracks shifting target (<4.2m drift) and explicit click ignores encounter_cooldown
	var b: CampaignParty = cw.bandits[0]
	b.pos = cw.terrain.clamp_to_passable(cw.player.pos + Vector2(14.0, 0.0))
	b.target_pos = b.pos
	b.is_moving = false
	cw.player.encounter_cooldown = 3.0
	cw.order_intercept_bandit(b.id)
	var b_shifted: Vector2 = cw.terrain.clamp_to_passable(b.pos + Vector2(0.0, 3.6))
	b.pos = b_shifted
	cw.step(0.4)
	ok = _assert_true(
		cw.player.target_party_id == b.id and not cw.player.nav_path.is_empty() and cw.player.nav_path.back().distance_to(b.pos) < 0.8,
		"Player pursuit route should live-track a moving bandit (nav_end=%s vs b=%s)" % [str(cw.player.nav_path.back() if not cw.player.nav_path.is_empty() else Vector2.ZERO), str(b.pos)]
	) and ok
	# Clicking a bandit already within encounter_radius triggers immediately even during cooldown
	b.pos = cw.terrain.clamp_to_passable(cw.player.pos + Vector2(2.0, 0.0))
	cw.player.encounter_cooldown = 3.5
	b.encounter_cooldown = 3.5
	cw.order_intercept_bandit(b.id)
	ok = _assert_true(cw.pending_encounter_bandit_id == b.id, "Explicit intercept within encounter_radius must trigger immediately even during cooldown") and ok
	cw.pending_encounter_bandit_id = ""

	# 3. Friendly party follow paces a moving lord without colliding or aborting
	var l: CampaignParty = cw.lords[0]
	l.rest_timer_hours = 0.0
	l.respawn_timer_hours = 0.0
	l.pos = cw.terrain.clamp_to_passable(cw.player.pos + Vector2(12.0, 2.0))
	cw.order_follow_party(l.id)
	ok = _assert_true(cw.player.target_party_id == l.id and cw.player.is_moving, "order_follow_party must set moving follow state") and ok
	var d_before_follow: float = cw.player.pos.distance_to(l.pos)
	cw.step(0.6)
	ok = _assert_true(cw.player.pos.distance_to(l.pos) < d_before_follow, "Player should close distance when following a friendly lord") and ok
	cw.stop_player()

	# 4. Seven Valleys River blocks off-bridge crossing & retreat beside a major river never teleports across
	var south_bank: Vector2 = Vector2(-128.0, 79.0)
	var north_bank: Vector2 = Vector2(-128.0, 69.0)
	ok = _assert_true(
		cw.terrain.is_passable(south_bank.x, south_bank.y) and cw.terrain.is_passable(north_bank.x, north_bank.y) and not cw.terrain.is_segment_clear(south_bank, north_bank),
		"Seven Valleys River must block straight off-bridge crossing"
	) and ok
	var river_path: Array[Vector2] = cw.terrain.find_path(south_bank, north_bank)
	ok = _assert_true(not river_path.is_empty(), "Seven Valleys River must remain routable via Ironbridge or headwaters") and ok
	# Retreat when pinned against the Caelis riverbank must stay on the same side of the river
	var west_bank: Vector2 = cw.terrain.clamp_to_passable(Vector2(-15.0, 4.0))
	var east_b_pos: Vector2 = cw.terrain.clamp_to_passable(Vector2(-18.0, 4.0))
	cw.player.pos = west_bank
	b.pos = east_b_pos # pushing player east toward Caelis River at x=-11
	cw._break_away_from(b)
	ok = _assert_true(
		cw.terrain.is_segment_clear(west_bank, cw.player.pos),
		"Retreat pushback must never teleport player across a major river (from=%s to=%s)" % [str(west_bank), str(cw.player.pos)]
	) and ok

	_record("Test 14 (Dynamic Pursuit, Follow, River Bridges & Safe Retreat)", ok, "unpause=ok, live_chase=ok, follow=ok, river+retreat=ok")
