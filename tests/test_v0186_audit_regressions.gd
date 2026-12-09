extends SceneTree
## Regression suite verifying v0.18.6 Batch A (P0-1 ~ P0-6), Batch B (P0-7, P1-14 ~ P1-16, P2-5 ~ P2-8), Batch C (P0-8, P1-1 ~ P1-7, P2-1 ~ P2-4, P2-9), and Batch D (P1-8 ~ P1-13, P2-10 ~ P2-13) audit fixes.

var _passed: int = 0
var _failed: int = 0
var _ran: bool = false


func _check(cond: bool, label: String, detail: String = "") -> void:
	if cond:
		_passed += 1
	else:
		_failed += 1
		printerr("[FAIL] %s%s" % [label, (" — " + detail) if not detail.is_empty() else ""])


func _process(_delta: float) -> bool:
	if _ran:
		return false
	_ran = true
	_run_suite()
	return false


func _run_suite() -> void:
	var reg: DataRegistry = DataRegistry.new()
	reg.load_all()

	_test_p0_1_lord_challenge_guards(reg)
	_test_p0_2_troop_xp_proportional_loss(reg)
	_test_p0_3_npc_prisoners_and_captive_rescue(reg)
	_test_p0_4_weekly_payroll_arrears_and_hud(reg)
	_test_p0_5_player_settlement_garrison(reg)
	_test_p0_6_hostile_town_services_blocked(reg)

	await _test_p0_7_and_p2_5_tutorial_campaign_flow(reg)
	_test_batch_b_overworld_ui_regressions(reg)

	_test_p0_8_player_army_siege_followers(reg)
	_test_p1_1_mercenary_grace_window(reg)
	_test_p1_2_ai_ambush_not_blamed_as_aggression(reg)
	_test_p1_3_ai_siege_player_timeout(reg)
	_test_p1_4_encounter_retreat_save_load(reg)
	_test_p1_5_over_cap_attrition_and_ui_warnings(reg)
	_test_p1_6_conquest_garrison_evacuate_radius(reg)
	_test_p1_7_non_victory_bandit_wipe_quest_credit(reg)
	_test_p2_1_encyclopedia_enemy_army_intel(reg)
	_test_p2_2_mercenary_combat_and_raid_rights(reg)
	_test_p2_3_king_war_peace_relation_laundering(reg)
	_test_p2_4_total_defeat_bailout_cooldown(reg)
	_test_p2_9_invalid_siege_load_silent_cooldown(reg)

	_test_p1_8_rallied_enemy_blocks_withdraw(reg)
	_test_p1_9_reinforcements_respect_battle_size_limit(reg)
	_test_p1_10_rally_grace_window_and_horn(reg)
	_test_p1_11_draw_battle_campaign_settlement(reg)
	_test_p1_12_siege_empty_fort_access_and_surrender(reg)
	_test_p1_13_trapped_siege_routers_exit_and_free_budget(reg)
	_test_p2_10_dynamic_ai_takeover_thresholds(reg)
	_test_p2_11_post_battle_summary_player_totals_and_estimated_xp(reg)
	_test_p2_12_tutorial_hold_battle_end_allows_player_wipeout(reg)
	_test_p2_13_mixed_squad_commander_badge_row(reg)
	_test_incapacitated_party_cannot_fight(reg)

	GameSession.clear_all()
	print("=== SUMMARY: test_v0186_audit_regressions: %d passed, %d failed ===" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _test_p0_1_lord_challenge_guards(reg: DataRegistry) -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "让路审计团", 18601, reg)
	var lr: CampaignLordRelations = cw.lord_relations
	var fort: CampaignSettlement = cw.get_kingdom_capital("aurelia")
	var enemy_lord: CampaignParty = cw.get_lord("lord_frostmarch_1")
	var enemy_ally: CampaignParty = cw.get_lord("lord_frostmarch_2")
	_check(enemy_lord != null and enemy_ally != null and fort != null, "P0-1: Test fixture lords and fort loaded")
	if enemy_lord == null or enemy_ally == null or fort == null:
		return

	# 1. Hostile besieging lord in an AI army cannot be challenged to yield; siege stays active
	cw.diplomacy.set_status("vassal", "aurelia", cw.get_current_day())
	cw.diplomacy.declare_war("aurelia", "frostmarch", cw.get_current_day(), "测试宣战")
	enemy_lord.pos = fort.pos
	enemy_ally.pos = fort.pos
	cw.player.pos = fort.pos
	cw.player.add_troops("aurelia_knight", 200)
	var siege: Dictionary = cw.sieges.start_ai_march(cw, fort.id, [enemy_lord.id, enemy_ally.id] as Array[String])
	cw.armies.create_ai_army(cw, [enemy_lord.id, enemy_ally.id] as Array[String], String(siege["id"]))
	var grp_power: float = lr._lord_group_power(cw, enemy_lord)
	var solo_power: float = enemy_lord.get_combat_strength(cw.registry, cw.hero_rules)
	_check(grp_power > solo_power + 1.0,
		"P0-1: _lord_group_power includes army members' strength",
		"solo=%.1f group=%.1f" % [solo_power, grp_power])
	var hostile_chk: Dictionary = lr.challenge_check(cw, enemy_lord.id)
	_check(not bool(hostile_chk.get("ok", true)) and not String(hostile_chk.get("reason_zh", "")).is_empty(),
		"P0-1: Hostile besieging lord rejects challenge_check", str(hostile_chk))
	var hostile_res: Dictionary = lr.challenge(cw, enemy_lord.id)
	_check(not bool(hostile_res.get("ok", true)) and cw.sieges.is_active_operation(cw.sieges.get_by_id(String(siege["id"])))
		and cw.armies.is_assigned(enemy_lord.id),
		"P0-1: Challenge against hostile besieging lord leaves siege and army intact")

	# 2. Neutral lord on a military operation (army/siege/raid) also refuses passage
	var cw2: CampaignWorld = CampaignWorld.new()
	cw2.start_new_campaign("greystone", "中立军务测试团", 18602, reg)
	var neutral_a: CampaignParty = cw2.get_lord("lord_aurelia_1")
	var neutral_b: CampaignParty = cw2.get_lord("lord_aurelia_2")
	var target_fort: CampaignSettlement = cw2.get_kingdom_capital("frostmarch")
	cw2.diplomacy.declare_war("aurelia", "frostmarch", cw2.get_current_day(), "邻国战争")
	neutral_a.pos = target_fort.pos
	neutral_b.pos = target_fort.pos
	cw2.player.pos = target_fort.pos
	cw2.player.add_troops("greystone_pikeman", 220)
	var s2: Dictionary = cw2.sieges.start_ai_march(cw2, target_fort.id, [neutral_a.id, neutral_b.id] as Array[String])
	cw2.armies.create_ai_army(cw2, [neutral_a.id, neutral_b.id] as Array[String], String(s2["id"]))
	var busy_chk: Dictionary = cw2.lord_relations.challenge_check(cw2, neutral_a.id)
	_check(not bool(busy_chk.get("ok", true)),
		"P0-1: Neutral lord on active siege/army operation refuses passage", str(busy_chk))

	# 3. Neutral lord on active village raid also refuses passage
	var raider: CampaignParty = cw2.get_lord("lord_aurelia_3")
	var target_vil: CampaignSettlement = null
	for s in cw2.settlements:
		if s.kind == "village" and s.faction_id == "frostmarch":
			target_vil = s
			break
	if raider != null and target_vil != null:
		raider.pos = target_vil.pos
		cw2.player.pos = target_vil.pos
		cw2.village_raids._active[raider.id] = {
			"village_id": target_vil.id,
			"deadline": cw2.campaign_hours + 12.0,
			"attacker_faction": raider.faction_id,
			"defender_faction": target_vil.faction_id,
			"march_until": cw2.campaign_hours + 12.0,
			"ignored": false,
		}
		var raid_chk: Dictionary = cw2.lord_relations.challenge_check(cw2, raider.id)
		_check(not bool(raid_chk.get("ok", true)),
			"P0-1: Neutral lord on active village raid refuses passage", str(raid_chk))

	# 4. Forcing a neutral non-busy lord to yield applies diplomatic hostility (and declares war for a king)
	cw2.player.add_troops("aurelia_knight", 600)
	var idle_neutral: CampaignParty = cw2.get_lord("lord_valgard_1")
	idle_neutral.pos = cw2.player.pos
	var rel_before: int = cw2.get_faction_relation(idle_neutral.faction_id)
	var yield_res: Dictionary = cw2.lord_relations.challenge(cw2, idle_neutral.id)
	_check(bool(yield_res.get("ok", false)) and not bool(yield_res.get("fight", true)),
		"P0-1: Overwhelming player forces idle neutral lord to yield", str(yield_res))
	_check(cw2.is_faction_hostile_to_player(idle_neutral.faction_id)
		and cw2.get_faction_relation(idle_neutral.faction_id) < rel_before,
		"P0-1: Forcing a neutral lord off the road triggers faction hostility penalty",
		"rel=%d->%d hostile=%s" % [rel_before, cw2.get_faction_relation(idle_neutral.faction_id), str(cw2.is_faction_hostile_to_player(idle_neutral.faction_id))])

	# As independent king, forcing another neutral lord to yield triggers formal war
	cw2.player.renown = 300
	cw2.faction_relations["greystone"] = 60
	cw2.swear_vassal_oath("greystone")
	cw2.conquest.grant_player_fief(cw2, cw2.get_kingdom_capital("greystone"))
	cw2.crown.found(cw2, "铁冠王国", Color("#3F8587"))
	var solari_lord: CampaignParty = cw2.get_lord("lord_solari_1")
	solari_lord.pos = cw2.player.pos
	var king_yield: Dictionary = cw2.lord_relations.challenge(cw2, solari_lord.id)
	_check(bool(king_yield.get("ok", false)) and not bool(king_yield.get("fight", true))
		and cw2.diplomacy.is_at_war(CampaignCrown.REALM_ID, "solari"),
		"P0-1: Independent king intimidating a neutral lord into yielding triggers war",
		"res=%s at_war=%s" % [str(king_yield), str(cw2.diplomacy.is_at_war(CampaignCrown.REALM_ID, "solari"))])


func _test_p0_2_troop_xp_proportional_loss(reg: DataRegistry) -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "经验比例团", 18603, reg)
	cw.player.troops.clear()
	cw.player.add_troops("aurelia_levy", 20, 0, 1500)
	_check(cw.player.get_upgradable_count("aurelia_levy", cw.registry, cw.rules) == 20,
		"P0-2: 20 T1 levies with 1500 XP have 20 upgradable")

	cw.player.remove_troops("aurelia_levy", 15, true)
	var st_after: Dictionary = cw.player.get_troop_stack("aurelia_levy")
	_check(int(st_after.get("count", 0)) == 5 and int(st_after.get("xp", -1)) == 375,
		"P0-2: Removing 15 of 20 troops scales 1500 XP proportionally to 375",
		"stack=%s" % str(st_after))

	# Recruiting 15 fresh troops must NOT grant instant upgrades to them
	cw.player.add_troops("aurelia_levy", 15, 0, 0)
	var up_after_refill: int = cw.player.get_upgradable_count("aurelia_levy", cw.registry, cw.rules)
	_check(up_after_refill == 5,
		"P0-2: Adding 15 fresh recruits leaves upgradable count at 5 (not 20)",
		"upgradable=%d" % up_after_refill)

	# add_xp with registry/rules clamps XP to count * xp_req
	cw.player.add_xp("aurelia_levy", 99999, cw.registry, cw.rules)
	var xp_clamped: int = int(cw.player.get_troop_stack("aurelia_levy").get("xp", 0))
	var xp_req: int = CampaignParty.get_unit_xp_req("aurelia_levy", cw.registry, cw.rules)
	_check(xp_clamped == 20 * xp_req,
		"P0-2: add_xp with registry clamps pool to count * xp_req",
		"xp=%d max=%d" % [xp_clamped, 20 * xp_req])


func _test_p0_3_npc_prisoners_and_captive_rescue(reg: DataRegistry) -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "俘虏解救团", 18604, reg)
	cw.diplomacy.set_status("vassal", "aurelia", cw.get_current_day())
	cw.diplomacy.declare_war("aurelia", "frostmarch", cw.get_current_day(), "俘虏测试")
	cw.diplomacy.declare_war("frostmarch", "valgard", cw.get_current_day(), "三方测试")

	# 1. AI lord vs AI lord defeat never fabricates T4/T5 elite leader-unit prisoners
	var victor_lord: CampaignParty = cw.get_lord("lord_frostmarch_1")
	var loser_lord: CampaignParty = cw.get_lord("lord_valgard_1")
	victor_lord.prisoners.clear()
	cw.overworld_battle_sim._finish_npc_battle_defeat(cw, loser_lord, victor_lord)
	var max_tier_seen: int = 0
	for pr in victor_lord.prisoners:
		var udef: Dictionary = cw.registry.get_unit(String(pr.get("unit_id", "")))
		max_tier_seen = maxi(max_tier_seen, int(udef.get("tier", 1)))
	var cap_max_tier: int = int((cw.rules.get("ai_lord_capture_prisoners", {}) as Dictionary).get("max_tier", 3))
	_check(victor_lord.get_total_prisoners() > 0 and max_tier_seen <= cap_max_tier,
		"P0-3: AI lord victory samples realistic <=T%d prisoners instead of T5 elites" % cap_max_tier,
		"total=%d max_tier=%d prisoners=%s" % [victor_lord.get_total_prisoners(), max_tier_seen, str(victor_lord.prisoners)])

	# 2. Defeating enemy carrying hostile vs neutral vs player-origin prisoners
	var foe: CampaignParty = cw.get_lord("lord_frostmarch_2")
	foe.troops = [{"unit_id": "frostmarch_recruit", "count": 4, "wounded": 0, "xp": 0}]
	foe.prisoners.clear()
	foe.add_prisoners("frostmarch_knight", 5, 40) # Hostile kingdom captive -> must go to player prisoners
	foe.add_prisoners("outlaw_sea_raider", 3, 40) # Outlaw captive -> must go to player prisoners
	foe.add_prisoners("merc_watchman", 2, 40) # Neutral caravan guard -> rescued into player troops
	foe.add_prisoners("frostmarch_knight", 2, 40, "player") # Originally player's own troop -> rescued into player troops!

	cw.player.troops = [{"unit_id": "aurelia_sergeant", "count": 10, "wounded": 0, "xp": 0}]
	cw.player.prisoners.clear()
	cw.player.renown = 100
	var troops_before: int = cw.player.get_total_troops()
	var ctx: Dictionary = {
		"mode": "encounter",
		"bandit_id": foe.id,
		"bandit_name_zh": foe.name_zh,
		"bandit_loot_mult": 1.0,
		"player_strength": 500.0,
		"bandit_strength": 50.0,
	}
	var squads: Dictionary = {
		"enemy_units": {"frostmarch_recruit": {"initial": 4, "casualties": 4}},
		"enemy_units_by_party": {},
		"enemy_heroes": [] as Array[Dictionary],
		"enemy_heroes_by_party": {},
	}
	var losses: Dictionary = {"killed": 0, "wounded": 0, "captured": 0, "deserted": 0}
	var res: Dictionary = cw.encounter_bridge._apply_enemy_battle_results(cw, ctx, squads, losses, foe, true, false, cw.get_player_modifiers())
	var knight_troops: int = int(cw.player.get_troop_stack("frostmarch_knight").get("count", 0))
	var watchman_troops: int = int(cw.player.get_troop_stack("merc_watchman").get("count", 0))
	var outlaw_troops: int = int(cw.player.get_troop_stack("outlaw_sea_raider").get("count", 0))
	var knight_pris: int = 0
	var outlaw_pris: int = 0
	for pr in cw.player.prisoners:
		if String(pr.get("unit_id", "")) == "frostmarch_knight":
			knight_pris += int(pr.get("count", 0))
		elif String(pr.get("unit_id", "")) == "outlaw_sea_raider":
			outlaw_pris += int(pr.get("count", 0))
	_check(knight_troops == 2 and watchman_troops == 2 and outlaw_troops == 0
		and cw.player.get_total_troops() == troops_before + 4 and int(res.get("rescued_troops", 0)) == 4,
		"P0-3: Only neutral/player-origin captives join troops; hostile/outlaw captives do not join free",
		"knights=%d watchmen=%d outlaws=%d rescued=%d" % [knight_troops, watchman_troops, outlaw_troops, int(res.get("rescued_troops", 0))])
	_check(knight_pris == 5 and outlaw_pris == 3,
		"P0-3: Hostile and outlaw enemy captives transfer to player's prisoner pool",
		"knight_pris=%d outlaw_pris=%d" % [knight_pris, outlaw_pris])

	# 3. Excess prisoners over prisoner_limit are logged as released, not silently lost
	var foe2: CampaignParty = cw.get_lord("lord_frostmarch_3")
	foe2.troops = [{"unit_id": "frostmarch_recruit", "count": 2, "wounded": 0, "xp": 0}]
	foe2.prisoners.clear()
	foe2.add_prisoners("frostmarch_knight", 30, 40)
	var log_before: int = cw.event_log.size()
	cw.encounter_bridge._apply_enemy_battle_results(cw, {"mode": "encounter", "bandit_id": foe2.id, "bandit_name_zh": foe2.name_zh, "bandit_loot_mult": 1.0, "player_strength": 500.0, "bandit_strength": 50.0}, squads, losses, foe2, true, false, cw.get_player_modifiers())
	var saw_release_log: bool = false
	for i: int in range(log_before, cw.event_log.size()):
		if String(cw.event_log[i].get("text", "")).contains("就地释放"):
			saw_release_log = true
			break
	_check(saw_release_log and cw.player.get_total_prisoners() <= cw.player.get_prisoner_limit(cw.rules, cw.get_player_modifiers()),
		"P0-3: Excess hostile captives respect prisoner_limit and log explicit release")

	# 4. Save/load preserves prisoner origin tag
	var p_test: CampaignParty = CampaignParty.new()
	p_test.add_prisoners("aurelia_levy", 3, 20, "player")
	var restored_p: CampaignParty = CampaignParty.from_dict(JSON.parse_string(JSON.stringify(p_test.to_dict())) as Dictionary)
	_check(restored_p.prisoners.size() == 1 and String(restored_p.prisoners[0].get("origin", "")) == "player",
		"P0-3: CampaignParty serialization preserves prisoner origin='player'")


func _test_p0_4_weekly_payroll_arrears_and_hud(reg: DataRegistry) -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "欠饷审计团", 18605, reg)
	cw.player.troops = [{"unit_id": "aurelia_sergeant", "count": 20, "wounded": 0, "xp": 0}]
	cw.player.add_food_rations("grain", 200.0, cw.item_catalog)
	var expected_wage: int = cw.player.get_weekly_wage(cw.registry, cw.rules, cw.get_player_modifiers())
	cw.player.gold = 0
	cw.player.morale = 70.0
	cw._process_weekly_payroll()
	_check(cw.player.gold == 0 and cw.player.wage_arrears == expected_wage,
		"P0-4: Missed weekly payroll records exact wage_arrears instead of forgiving debt",
		"arrears=%d expected=%d" % [cw.player.wage_arrears, expected_wage])

	# Save/load preserves wage_arrears, legacy save defaults to 0
	var snap: Dictionary = JSON.parse_string(JSON.stringify(cw.to_dict())) as Dictionary
	var loaded: CampaignWorld = CampaignWorld.new()
	_check(loaded.load_from_dict(snap, reg) and loaded.player.wage_arrears == expected_wage,
		"P0-4: Save/load roundtrip preserves player.wage_arrears")
	var legacy_snap: Dictionary = snap.duplicate(true)
	(legacy_snap["player"] as Dictionary).erase("wage_arrears")
	var legacy_loaded: CampaignWorld = CampaignWorld.new()
	_check(legacy_loaded.load_from_dict(legacy_snap, reg) and legacy_loaded.player.wage_arrears == 0,
		"P0-4: Legacy save without wage_arrears loads cleanly with 0")

	# Daily tick while unpaid drops morale and causes proportional desertion
	var troops_before_des: int = cw.player.get_total_troops()
	var morale_before_des: float = cw.player.morale
	cw._process_daily_tick(1)
	_check(cw.player.morale < morale_before_des and cw.player.get_total_troops() < troops_before_des
		and cw.player.get_total_troops() >= 4,
		"P0-4: Unpaid arrears cause daily morale drop and desertion above floor",
		"morale=%.1f->%.1f troops=%d->%d" % [morale_before_des, cw.player.morale, troops_before_des, cw.player.get_total_troops()])

	# HUD displays arrears clearly when wage_arrears > 0 and omits it when cleared
	var hud: CampaignHUD = CampaignHUD.new()
	root.add_child(hud)
	hud.refresh_hud(cw, cw.player.pos)
	var shows_arrears: bool = hud._lbl_gold.text.contains("欠") and hud._lbl_payroll.text.contains("欠")
	_check(shows_arrears, "P0-4: CampaignHUD displays arrears in gold & payroll labels when wage_arrears > 0",
		"gold=%s payroll=%s" % [hud._lbl_gold.text, hud._lbl_payroll.text])

	# Acquiring gold automatically repays arrears on next daily tick
	cw.player.gold = 5000
	var arrears_before_pay: int = cw.player.wage_arrears
	cw._process_daily_tick(2)
	_check(cw.player.wage_arrears == 0 and cw.player.gold == 5000 - arrears_before_pay,
		"P0-4: Daily tick automatically pays down wage_arrears first when gold returns",
		"arrears=%d gold=%d" % [cw.player.wage_arrears, cw.player.gold])
	hud.refresh_hud(cw, cw.player.pos)
	_check(not hud._lbl_gold.text.contains("欠") and not hud._lbl_payroll.text.contains("欠"),
		"P0-4: CampaignHUD hides arrears indicator once debt is cleared")
	hud.queue_free()


func _test_p0_5_player_settlement_garrison(reg: DataRegistry) -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "驻军审计团", 18606, reg)
	cw.player.renown = 260
	cw.faction_relations["aurelia"] = 50
	cw.swear_vassal_oath("aurelia")
	cw.diplomacy.declare_war("aurelia", "frostmarch", cw.get_current_day(), "驻军测试")
	var enemy_town: CampaignSettlement = cw.get_kingdom_capital("frostmarch")
	var enemy_castle: CampaignSettlement = null
	for s in cw.settlements:
		if s.kind == "castle" and s.faction_id == "frostmarch":
			enemy_castle = s
			break
	_check(enemy_town != null and enemy_castle != null, "P0-5: Target enemy town and castle found")
	if enemy_town == null or enemy_castle == null:
		return

	# 1. Player capturing a town does NOT spawn free 30% garrison
	var p_cap: Dictionary = cw.transfer_settlement(enemy_town.id, "aurelia", cw.player.id, "player_siege")
	_check(bool(p_cap.get("ok", false)) and enemy_town.owner_lord_id == cw.player.id
		and enemy_town.get_garrison_total() == 0,
		"P0-5: Player-captured town starts with 0 free garrison (no 30% troop exploit)",
		"garrison=%d" % enemy_town.get_garrison_total())

	# 2. AI capturing a castle still spawns normal AI garrison
	var ai_lord: CampaignParty = cw.get_lord("lord_aurelia_1")
	var ai_cap: Dictionary = cw.transfer_settlement(enemy_castle.id, "aurelia", ai_lord.id, "siege")
	_check(bool(ai_cap.get("ok", false)) and enemy_castle.get_garrison_total() > 0,
		"P0-5: AI-captured castle still receives normal garrison",
		"ai_garrison=%d" % enemy_castle.get_garrison_total())

	# 3. Player settlement daily_tick does NOT recruit for free when gold is low or in arrears
	cw.player.gold = 100
	cw.player.wage_arrears = 0
	cw.garrison.daily_tick(cw, 1)
	_check(enemy_town.get_garrison_total() == 0 and cw.player.gold == 100,
		"P0-5: Player fief recruits 0 troops when below gold reserve (no free regen)",
		"gar=%d gold=%d" % [enemy_town.get_garrison_total(), cw.player.gold])

	cw.player.gold = 2000
	cw.player.wage_arrears = 50
	cw.garrison.daily_tick(cw, 2)
	_check(enemy_town.get_garrison_total() == 0 and cw.player.gold == 2000,
		"P0-5: Player fief recruits 0 troops while player has wage_arrears")

	# 4. With gold above reserve and 0 arrears, player fief recruits T1 levies and charges gold
	cw.player.wage_arrears = 0
	var gold_before: int = cw.player.gold
	cw.garrison.daily_tick(cw, 3)
	var added: int = enemy_town.get_garrison_total()
	var unit_cost: int = int(cw.rules.get("village_recruit_cost", 18))
	var only_t1: bool = true
	for st in enemy_town.garrison_troops:
		var udef: Dictionary = cw.registry.get_unit(String(st.get("unit_id", "")))
		if int(udef.get("tier", 1)) != 1:
			only_t1 = false
	_check(added > 0 and only_t1 and cw.player.gold == gold_before - added * unit_cost,
		"P0-5: Player fief daily recruitment charges gold per T1 levy",
		"added=%d only_t1=%s gold=%d->%d" % [added, str(only_t1), gold_before, cw.player.gold])


func _test_p0_6_hostile_town_services_blocked(reg: DataRegistry) -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "敌城封禁团", 18607, reg)
	cw.diplomacy.set_status("vassal", "aurelia", cw.get_current_day())
	cw.diplomacy.declare_war("aurelia", "frostmarch", cw.get_current_day(), "封禁测试")
	var enemy_town: CampaignSettlement = cw.get_kingdom_capital("frostmarch")
	var enemy_vil: CampaignSettlement = null
	for s in cw.settlements:
		if s.kind == "village" and s.faction_id == "frostmarch":
			enemy_vil = s
			break
	_check(enemy_town != null and enemy_vil != null, "P0-6: Hostile town and village located")
	if enemy_town == null or enemy_vil == null:
		return

	cw.player.gold = 5000
	cw.player.pos = enemy_town.pos
	cw.player.add_item("grain", 5)
	cw.player.add_prisoners("outlaw_looter", 3, 20)
	enemy_town.market_stock["grain"] = 30
	if enemy_town.tavern_mercenaries.is_empty():
		enemy_town.tavern_mercenaries.append({"unit_id": "merc_watchman", "count": 4, "cost_per_unit": 40})
	var dummy_comp: CampaignHero = CampaignHero.new()
	dummy_comp.id = "comp_hostile_test"
	dummy_comp.name_zh = "测试酒馆客"
	dummy_comp.hire_cost = 100
	enemy_town.tavern_companions.append(dummy_comp)

	_check(not bool(cw.buy_item_from_town(enemy_town.id, "grain", 1).get("ok", true)),
		"P0-6: buy_item_from_town blocked in hostile town")
	_check(not bool(cw.sell_item_to_town(enemy_town.id, "grain", 1).get("ok", true)),
		"P0-6: sell_item_to_town blocked in hostile town")
	_check(not bool(cw.ransom_all_prisoners_at_town(enemy_town.id).get("ok", true)),
		"P0-6: ransom_all_prisoners_at_town blocked in hostile town")
	_check(not bool(cw.hire_tavern_mercenary(enemy_town.id, 0, 1).get("ok", true)),
		"P0-6: hire_tavern_mercenary blocked in hostile town")
	_check(not bool(cw.hire_tavern_companion(enemy_town.id, dummy_comp.id).get("ok", true)),
		"P0-6: hire_tavern_companion blocked in hostile town")
	_check(not bool(cw.accept_town_bounty(enemy_town.id).get("ok", true)),
		"P0-6: accept_town_bounty blocked in hostile town")

	# Even if a bounty was accepted before war broke out, turn_in_bounty is blocked while hostile
	cw.active_bounty = {
		"issuer_settlement_id": enemy_town.id,
		"issuer_name_zh": enemy_town.name_zh,
		"required": 1,
		"progress": 1,
		"reward_gold": 300,
		"reward_renown": 10,
	}
	_check(not bool(cw.turn_in_bounty(enemy_town.id).get("ok", true)),
		"P0-6: turn_in_bounty blocked in hostile town")
	_check(not bool(cw.start_resting_in_town(enemy_town.id).get("ok", true)),
		"P0-6: start_resting_in_town blocked in hostile town")
	_check(not bool(cw.recruit_from_village(enemy_vil.id, 1).get("ok", true)),
		"P0-6: recruit_from_village blocked in hostile village")

	# UI check: hostile settlement modal hides friendly tabs and blocks switching to market/tavern
	var modal: CampaignSettlementModal = CampaignSettlementModal.new()
	root.add_child(modal)
	modal.open_for_settlement(cw, enemy_town, {})
	var no_workbench_tabs: bool = modal._workbench_tabs_hb.get_child_count() == 0
	var has_hostile_notice: bool = modal._drawer_body.find_child("HostileSettlementNotice", true, false) != null
	modal._open_settlement_tab("market")
	var blocked_market_tab: bool = (modal._town_tab == "overview")
	_check(no_workbench_tabs and has_hostile_notice and blocked_market_tab,
		"P0-6: Hostile town modal hides workbench tabs, shows hostile notice, and blocks market tab",
		"tabs=%d notice=%s tab=%s" % [modal._workbench_tabs_hb.get_child_count(), str(has_hostile_notice), modal._town_tab])

	modal.open_for_settlement(cw, enemy_vil, {})
	var has_vil_notice: bool = modal._drawer_body.find_child("HostileVillageNotice", true, false) != null
	_check(has_vil_notice, "P0-6: Hostile village modal displays hostile notice instead of recruit form")
	modal.queue_free()


func _make_key(keycode: Key, pressed: bool = true) -> InputEventKey:
	var ev: InputEventKey = InputEventKey.new()
	ev.keycode = keycode
	ev.pressed = pressed
	return ev


func _find_first_button_with_text(root_node: Node, exact_text: String) -> Button:
	if root_node is Button and (root_node as Button).text == exact_text and not (root_node as Button).disabled:
		return root_node as Button
	for ch in root_node.get_children():
		var found: Button = _find_first_button_with_text(ch, exact_text)
		if found != null:
			return found
	return null


func _test_p0_7_and_p2_5_tutorial_campaign_flow(reg: DataRegistry) -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_tutorial_campaign(reg)
	GameSession.tutorial.start_full_tutorial()
	GameSession.start_campaign_mode(cw)

	var camp_packed: PackedScene = load("res://scenes/campaign.tscn") as PackedScene
	var cv: CampaignView = camp_packed.instantiate() as CampaignView
	root.add_child(cv)
	current_scene = cv
	await process_frame

	# P2-5: Quick Save from Pause Menu in tutorial campaign shows confirm dialog ABOVE pause menu
	cv._open_pause_menu()
	_check(cv.hud.pause_menu_modal.visible, "P2-5: Pause menu opens in tutorial campaign")
	cv.hud.pause_menu_modal.quick_save_requested.emit()
	var confirm_open: bool = cv.hud.is_save_confirm_open()
	var confirm_above_pause: bool = (
		confirm_open
		and cv.hud._save_confirm_backdrop.get_parent() == cv.hud.pause_menu_modal.get_parent()
		and cv.hud._save_confirm_backdrop.get_index() > cv.hud.pause_menu_modal.get_index()
	)
	_check(confirm_above_pause,
		"P2-5: Tutorial quick-save confirm dialog renders strictly above Pause Menu",
		"open=%s confirm_idx=%d pause_idx=%d" % [
			str(confirm_open),
			cv.hud._save_confirm_backdrop.get_index(),
			cv.hud.pause_menu_modal.get_index(),
		])
	cv._unhandled_input(_make_key(KEY_ESCAPE, true))
	var esc_closed_confirm_first: bool = (not cv.hud.is_save_confirm_open()) and cv.hud.pause_menu_modal.visible
	cv._unhandled_input(_make_key(KEY_ESCAPE, true))
	_check(esc_closed_confirm_first and not cv.hud.pause_menu_modal.visible,
		"P2-5: Esc closes save confirm dialog first, then closes Pause Menu")

	# P1-16 (tutorial exit check): _try_autosave() still returns true for tutorial campaigns
	_check(cv._try_autosave(), "P1-16: Tutorial campaign _try_autosave() returns true cleanly")

	# P0-7: Step 6 helper does NOT enter standalone tutorial skirmish dead-end
	var step6_def: Dictionary = TutorialState.get_campaign_steps()[5]
	_check(String(step6_def.get("helper_id", "")) == "launch_battle_tutorial"
		and String(step6_def.get("helper_label", "")) != "直接进入3D演练场",
		"P0-7: Step 6 tutorial helper label updated away from standalone skirmish dead-end",
		str(step6_def.get("helper_label", "")))

	GameSession.tutorial.step_index = 5 # camp_prebattle_group
	var tb: CampaignParty = cv.campaign.get_bandit("tutorial_bandits")
	cv.campaign.pending_encounter_bandit_id = ""
	if tb != null:
		tb.encounter_cooldown = 15.0
	cv._on_tutorial_helper("launch_battle_tutorial")
	_check(
		(not GameSession.is_tutorial_skirmish)
		and GameSession.mode == "campaign"
		and cv.hud.battle_group_modal.visible
		and cv.campaign.pending_encounter_bandit_id == "tutorial_bandits"
		and tb != null and is_equal_approx(tb.encounter_cooldown, 0.0),
		"P0-7: Step 6 helper re-opens battle group modal for tutorial_bandits after retreat instead of skirmish dead-end",
		"skirmish=%s mode=%s modal=%s pending=%s" % [
			str(GameSession.is_tutorial_skirmish),
			GameSession.mode,
			str(cv.hud.battle_group_modal.visible),
			cv.campaign.pending_encounter_bandit_id,
		]
	)

	# P0-7 fallback: even if all bandits are gone, Step 6 helper spawns tutorial_bandits & opens modal
	cv.hud.battle_group_modal.close_modal()
	cv.campaign.pending_encounter_bandit_id = ""
	cv.campaign.bandits.clear()
	cv.campaign.bandit_by_id.clear()
	cv._on_tutorial_helper("launch_battle_tutorial")
	var tb_respawned: CampaignParty = cv.campaign.get_bandit("tutorial_bandits")
	_check(
		tb_respawned != null and cv.hud.battle_group_modal.visible and cv.campaign.pending_encounter_bandit_id == "tutorial_bandits",
		"P0-7: Step 6 helper spawns tutorial_bandits nearby if no bandits exist and opens battle group modal"
	)

	# P0-7 end-to-end: entering battle from Step 6 parks CampaignView via CampaignSceneFlow & returns to camp_debrief
	var flow: CampaignSceneFlow = root.get_node_or_null("CampaignFlow") as CampaignSceneFlow
	var groups: Array[Dictionary] = cv.campaign.get_initial_battle_groups_for_player()
	cv._on_encounter_fight(tb_respawned.id, groups)
	await process_frame
	await process_frame
	var parked_ok: bool = (
		flow != null
		and flow._parked_map == cv
		and current_scene is BattleView
		and not GameSession.is_tutorial_skirmish
		and GameSession.tutorial.awaiting_campaign_debrief
		and GameSession.tutorial.track == "battle"
	)
	_check(parked_ok,
		"P0-7: Entering battle from Step 6 helper parks overworld in CampaignSceneFlow and preserves campaign battle track",
		"parked=%s cur=%s skirmish=%s awaiting=%s track=%s" % [
			str(flow != null and flow._parked_map == cv),
			str(current_scene),
			str(GameSession.is_tutorial_skirmish),
			str(GameSession.tutorial.awaiting_campaign_debrief),
			GameSession.tutorial.track,
		])
	if current_scene is BattleView:
		var bv: BattleView = current_scene as BattleView
		var bres: BattleResult = bv.world.build_result()
		bres.finished = true
		bres.winner_team = 0
		GameSession.complete_campaign_battle(bres, false)
		CampaignSceneFlow.return_to_map(self)
		await process_frame
		await process_frame
	_check(
		current_scene == cv
		and GameSession.tutorial.active
		and GameSession.tutorial.track == "campaign"
		and GameSession.tutorial.get_current_step_id() == "camp_debrief"
		and cv.hud.is_debrief_open(),
		"P0-7: Post-battle returns to parked CampaignView and advances tutorial cleanly to camp_debrief",
		"cur_same=%s active=%s track=%s step=%s debrief=%s" % [
			str(current_scene == cv),
			str(GameSession.tutorial.active),
			GameSession.tutorial.track,
			GameSession.tutorial.get_current_step_id(),
			str(cv.hud.is_debrief_open()),
		]
	)
	if is_instance_valid(current_scene):
		current_scene.free()
	current_scene = null
	GameSession.clear_all()


func _test_batch_b_overworld_ui_regressions(reg: DataRegistry) -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "界面回归团", 18620, reg)
	GameSession.start_campaign_mode(cw)

	var camp_packed: PackedScene = load("res://scenes/campaign.tscn") as PackedScene
	var cv: CampaignView = camp_packed.instantiate() as CampaignView
	root.add_child(cv)

	# --- P1-14: Opening C / P / K must NOT clear marching destination or pursuit target ---
	var dest: Vector2 = cw.terrain.clamp_to_passable(cw.player.pos + Vector2(14.0, 6.0))
	var b0: CampaignParty = cw.bandits[0]
	cw.player.is_moving = true
	cw.player.target_pos = dest
	cw.player.nav_path.assign([dest])
	cw.player.target_party_id = b0.id

	cv._open_party_modal()
	var p_kept: bool = cw.player.is_moving and cw.player.target_pos == dest and cw.player.target_party_id == b0.id and not cw.player.nav_path.is_empty()
	cv.hud.party_modal.close_modal()

	cv._open_character_modal()
	var c_kept: bool = cw.player.is_moving and cw.player.target_pos == dest and cw.player.target_party_id == b0.id and not cw.player.nav_path.is_empty()
	cv.hud.character_modal.close_modal()

	cv._open_kingdom_modal()
	var k_kept: bool = cw.player.is_moving and cw.player.target_pos == dest and cw.player.target_party_id == b0.id and not cw.player.nav_path.is_empty()
	cv.hud.kingdom_modal.close_modal()

	_check(p_kept and c_kept and k_kept,
		"P1-14: Opening Party (P), Character (C), and Kingdom (K) modals preserves active march & pursuit orders",
		"P=%s C=%s K=%s" % [str(p_kept), str(c_kept), str(k_kept)])
	cw.stop_player()

	# --- P1-15: Encyclopedia opened over Settlement or Lord Dialogue locks management tabs & cannot silently hide them ---
	var town: CampaignSettlement = cw.get_kingdom_capital("aurelia")
	cv.hud.settlement_modal.open_for_settlement(cw, town, cv._unit_textures)
	cv.hud.open_encyclopedia("settlement:" + town.id)
	var enc: CampaignEncyclopediaModal = cv.hud.encyclopedia_modal
	var tabs_hidden_on_town: bool = enc.visible and (not enc.are_management_tabs_allowed()) and (not enc._top_nav.are_management_tabs_visible())
	# Attempt programmatic switch to Party / Character / Kingdom -> must be blocked and settlement_modal must remain visible!
	enc._top_nav.tab_selected.emit(CampaignTopNav.TAB_PARTY)
	cv.hud.switch_management_screen(CampaignTopNav.TAB_CHARACTER)
	cv.hud.switch_management_screen(CampaignTopNav.TAB_KINGDOM)
	var town_preserved: bool = cv.hud.settlement_modal.visible and (not cv.hud.party_modal.visible) and (not cv.hud.character_modal.visible) and (not cv.hud.kingdom_modal.visible)
	enc.close_modal()
	cv.hud.settlement_modal.close_modal()
	_check(tabs_hidden_on_town and town_preserved,
		"P1-15: Encyclopedia over Settlement modal hides management tabs and blocks bypassing settlement lock",
		"hidden=%s preserved=%s" % [str(tabs_hidden_on_town), str(town_preserved)])

	var lord: CampaignParty = cw.get_lord("lord_aurelia_1")
	cv.hud.lord_dialogue_modal.open_for_lord(cw, lord, cv._unit_textures)
	cv.hud.open_encyclopedia("hero:" + lord.id)
	var tabs_hidden_on_lord: bool = enc.visible and (not enc.are_management_tabs_allowed()) and (not enc._top_nav.are_management_tabs_visible())
	cv.hud.switch_management_screen(CampaignTopNav.TAB_PARTY)
	var lord_preserved: bool = cv.hud.lord_dialogue_modal.visible and (not cv.hud.party_modal.visible)
	enc.close_modal()
	cv.hud.lord_dialogue_modal.close_modal()
	_check(tabs_hidden_on_lord and lord_preserved,
		"P1-15: Encyclopedia over Lord Dialogue modal hides management tabs and blocks bypassing dialogue lock",
		"hidden=%s preserved=%s" % [str(tabs_hidden_on_lord), str(lord_preserved)])

	# Opening Encyclopedia cleanly from overworld re-enables management tabs
	cv.hud.open_encyclopedia("")
	var tabs_restored: bool = enc.visible and enc.are_management_tabs_allowed() and enc._top_nav.are_management_tabs_visible()
	enc.close_modal()
	_check(tabs_restored, "P1-15: Encyclopedia opened on free overworld restores management navigation tabs")

	# --- P1-16: Failed autosave on Return to Main Menu stays on Pause Menu and arms force-quit confirmation ---
	var pm: CampaignPauseMenuModal = cv.hud.pause_menu_modal
	cv._autosave_path_override = "res://__nonexistent_dir__/cannot_write_autosave.json"
	cv._open_pause_menu()
	# Click 1: arm normal confirmation
	pm._btn_main_menu.pressed.emit()
	# Click 2: attempts autosave -> fails -> stays on pause menu with error & force-quit armed
	pm._btn_main_menu.pressed.emit()
	var stayed_with_error: bool = (
		pm.visible
		and pm.is_force_main_menu_armed()
		and pm._lbl_status.visible
		and pm._lbl_status.text.contains("自动存档失败")
	)
	var force_btn_title: Label = pm._btn_main_menu.get_meta("nav_title", null) as Label
	var force_label_ok: bool = force_btn_title != null and force_btn_title.text.contains("仍然退出")
	# Switching view or closing resets force-armed state
	var force_box: Array[bool] = [false]
	var on_force: Callable = func() -> void: force_box[0] = true
	pm.force_main_menu_requested.connect(on_force)
	# Verify Quick Save resets force-armed state cleanly
	pm._switch_view(CampaignPauseMenuModal.VIEW_AUDIO)
	var reset_on_view_switch: bool = not pm.is_force_main_menu_armed()
	pm._switch_view(CampaignPauseMenuModal.VIEW_MAIN)
	# Re-arm via failed autosave and confirm third click emits force_main_menu_requested (disconnect CampaignView scene change first)
	cv._on_main_menu_requested(false)
	var rearmed_ok: bool = pm.is_force_main_menu_armed()
	# Disconnect hud -> cv force handler momentarily so unit test doesn't trigger change_scene_to_file
	var force_conns: Array = cv.hud.force_main_menu_requested.get_connections()
	for c_var in force_conns:
		var c: Dictionary = c_var as Dictionary
		cv.hud.force_main_menu_requested.disconnect(c["callable"] as Callable)
	pm._btn_main_menu.pressed.emit()
	pm.force_main_menu_requested.disconnect(on_force)
	for c_var in force_conns:
		var c: Dictionary = c_var as Dictionary
		cv.hud.force_main_menu_requested.connect(c["callable"] as Callable)
	cv._autosave_path_override = ""
	var force_signal_fired: bool = force_box[0]
	_check(
		stayed_with_error and force_label_ok and reset_on_view_switch and rearmed_ok and force_signal_fired and not pm.visible,
		"P1-16: Failed autosave on Return to Main Menu keeps Pause Menu open, shows error, and requires force-quit confirmation",
		"stayed=%s lbl=%s reset=%s rearm=%s forced=%s pm_vis=%s" % [
			str(stayed_with_error), str(force_label_ok), str(reset_on_view_switch),
			str(rearmed_ok), str(force_signal_fired), str(pm.visible),
		]
	)

	# --- P2-6: Holding Space while time_paused unpauses time so waiting advances time ---
	cw.time_paused = true
	cw.set_waiting_in_camp(false)
	cv._unhandled_input(_make_key(KEY_SPACE, true))
	var space_unpaused: bool = (not cw.time_paused) and cw.waiting_in_camp and cw.is_time_flowing()
	var hours_before: float = cw.campaign_hours
	cw.step(0.5)
	var time_advanced: bool = cw.campaign_hours > hours_before
	cv._input(_make_key(KEY_SPACE, false))
	var space_released: bool = (not cw.waiting_in_camp) and (not cv._space_camp_held)
	_check(space_unpaused and time_advanced and space_released,
		"P2-6: Holding Space while time_paused unpauses time and advances campaign_hours cleanly",
		"unpaused=%s advanced=%s released=%s" % [str(space_unpaused), str(time_advanced), str(space_released)])

	# --- P2-7: Post-battle result modal allows P and C hotkeys matching button labels ---
	var sample_debrief: Dictionary = {
		"won": true,
		"retreated": false,
		"enemy_name": "测试匪帮",
		"kills": 5,
		"casualties": 0,
		"wounded": 0,
		"loot_gold": 120,
		"renown_gain": 4,
		"has_upgrades": true,
		"has_hero_points": true,
		"per_unit": [],
		"hero_reports": [],
	}
	cv.hud.show_post_battle_debrief(sample_debrief)
	cv._unhandled_input(_make_key(KEY_P, true))
	var p_from_debrief: bool = (not cv.hud.is_debrief_open()) and cv.hud.party_modal.visible
	cv.hud.party_modal.close_modal()

	cv.hud.show_post_battle_debrief(sample_debrief)
	cv._unhandled_input(_make_key(KEY_C, true))
	var c_from_debrief: bool = (not cv.hud.is_debrief_open()) and cv.hud.character_modal.visible
	cv.hud.character_modal.close_modal()

	# K must still stay blocked while debrief is open
	cv.hud.show_post_battle_debrief(sample_debrief)
	cv._unhandled_input(_make_key(KEY_K, true))
	var k_still_blocked: bool = cv.hud.is_debrief_open() and (not cv.hud.kingdom_modal.visible)
	cv.hud.close_debrief()

	_check(p_from_debrief and c_from_debrief and k_still_blocked,
		"P2-7: Post-battle debrief modal allows P (Party) and C (Character) hotkeys while keeping K blocked",
		"P=%s C=%s K_blocked=%s" % [str(p_from_debrief), str(c_from_debrief), str(k_still_blocked)])

	# --- P2-8: Returning from Encyclopedia to already-open Character modal preserves session undo stack ---
	var cm: CampaignCharacterModal = cv.hud.character_modal
	var ph: CampaignHero = cw.player.get_player_hero()
	if ph != null:
		ph.attribute_points += 1
		cv._open_character_modal(ph.id)
		var btn_attr: Button = _find_first_button_with_text(cm._skills_vbox, "+1 属性")
		if btn_attr != null:
			btn_attr.pressed.emit()
		var undo_before_enc: int = cm.get_session_undo_count(ph.id)
		# Open encyclopedia on top of already-open character modal, then switch back via TopNav TAB_CHARACTER
		cv.hud.open_encyclopedia("hero:" + ph.id)
		var enc_over_char: bool = enc.visible and cm.visible
		cv.hud.switch_management_screen(CampaignTopNav.TAB_CHARACTER)
		var undo_after_return: int = cm.get_session_undo_count(ph.id)
		var returned_cleanly: bool = (not enc.visible) and cm.visible and undo_before_enc == 1 and undo_after_return == 1
		var undo_still_works: bool = cm.undo_last_session_edit()
		cm.close_modal()
		_check(enc_over_char and returned_cleanly and undo_still_works,
			"P2-8: Returning from Encyclopedia to already-open Character modal preserves session undo stack",
			"over=%s before=%d after=%d undo_ok=%s" % [str(enc_over_char), undo_before_enc, undo_after_return, str(undo_still_works)])

	cv.queue_free()


func _test_p0_8_player_army_siege_followers(reg: DataRegistry) -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "围城随军团", 18680, reg)
	cw.bandits.clear()
	cw.bandit_by_id.clear()
	cw.player.add_troops("aurelia_sergeant", 80)
	cw.player.renown = int(cw.rules["army"]["min_renown"]) + 40
	cw.diplomacy.set_status("vassal", "aurelia", cw.get_current_day())
	cw.diplomacy.declare_war("aurelia", "frostmarch", cw.get_current_day(), "P0-8测试")
	var fort: CampaignSettlement = cw.get_kingdom_capital("frostmarch")
	var ally: CampaignParty = cw.get_lord("lord_aurelia_2")
	for l: CampaignParty in cw.lords:
		if l != ally:
			l.respawn_timer_hours = 999.0
	cw.armies.influence = 200
	cw.lord_relations.change_relation(ally.id, 100)
	var approach: Vector2 = Vector2(1.0, 0.0)
	cw.player.pos = cw.terrain.clamp_to_passable(fort.pos + approach * 4.0)
	ally.pos = cw.terrain.clamp_to_passable(cw.player.pos + approach * 2.5)
	ally.rest_timer_hours = 0.0
	var inv: Dictionary = cw.armies.invite(cw, ally.id)
	var started: Dictionary = cw.sieges.start(cw, fort.id)
	var sid: String = String(started.get("siege_id", ""))
	_check(bool(inv.get("ok", false)) and bool(started.get("ok", false)) and not sid.is_empty(),
		"P0-8: Player army invite and siege camp setup succeed")
	if sid.is_empty():
		return
	for _i in range(40):
		cw.step(0.15)
	var siege: Dictionary = cw.sieges.get_by_id(sid)
	var preview: Dictionary = cw.sieges.get_assault_preview(cw, sid)
	var attackers: Array = siege.get("attacker_party_ids", []) as Array
	_check(attackers.has(ally.id) and int(preview.get("ally_count", 0)) > 0
		and ally.pos.distance_to(fort.pos) <= float(cw.rules["siege"]["camp_radius"]) + 0.5,
		"P0-8: Trailing player-army follower marches into siege camp and joins assault preview ally_count",
		"ally_dist=%.2f attackers=%s ally_count=%d" % [
			ally.pos.distance_to(fort.pos), str(attackers), int(preview.get("ally_count", 0))
		])


func _test_p1_1_mercenary_grace_window(reg: DataRegistry) -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "佣兵宽限团", 18681, reg)
	cw.diplomacy.declare_war("aurelia", "frostmarch", cw.get_current_day(), "宽限期测试")
	cw.player.renown = 80
	cw.faction_relations["aurelia"] = 10
	var signed: Dictionary = cw.sign_mercenary_contract("aurelia")
	var mc: Dictionary = cw.diplomacy.rank_cfg("mercenary")
	var grace_days: int = int(mc.get("contract_renewal_grace_days", 3))
	var expiry_day: int = cw.diplomacy.contract_until_day
	_check(bool(signed.get("ok", false)) and grace_days >= 1,
		"P1-1: Mercenary contract signed with data-driven grace window (%d days)" % grace_days)

	# Reach exact contract expiry day -> enters grace window instead of auto-renewing immediately
	cw.campaign_hours = float(expiry_day - 1) * 24.0 + 10.0
	cw._process_kingdom_daily()
	_check(cw.diplomacy.contract_until_day == expiry_day,
		"P1-1: Daily tick on contract_until_day does not immediately auto-renew",
		"until=%d expected=%d" % [cw.diplomacy.contract_until_day, expiry_day])

	# UI check in grace window
	var town: CampaignSettlement = cw.get_kingdom_capital("aurelia")
	var modal: CampaignSettlementModal = CampaignSettlementModal.new()
	root.add_child(modal)
	modal.open_for_settlement(cw, town, {})
	modal._open_settlement_tab("court")
	var cancel_btn: Button = _find_first_button_with_text(modal._body_container, "解除雇佣合同")
	var tip_ok: bool = cancel_btn != null and cancel_btn.tooltip_text.contains("宽限期") and cancel_btn.tooltip_text.contains("无损解约")
	_check(tip_ok, "P1-1: Settlement court modal shows grace-window penalty-free tooltip",
		cancel_btn.tooltip_text if cancel_btn != null else "button_not_found")
	modal.queue_free()

	# Cancel during grace window -> 0 relation penalty!
	var rel_before: int = cw.get_faction_relation("aurelia")
	var end_res: Dictionary = cw.end_mercenary_contract()
	_check(bool(end_res.get("ok", false)) and cw.get_faction_relation("aurelia") == rel_before,
		"P1-1: Cancelling mercenary contract during grace window incurs 0 relation penalty",
		"rel=%d->%d" % [rel_before, cw.get_faction_relation("aurelia")])

	# Once grace window passes (day >= contract_until_day + grace_days), contract auto-renews
	cw.sign_mercenary_contract("aurelia")
	var expiry2: int = cw.diplomacy.contract_until_day
	cw.campaign_hours = float(expiry2 + grace_days - 1) * 24.0 + 10.0
	cw._process_kingdom_daily()
	_check(cw.diplomacy.contract_until_day > expiry2,
		"P1-1: Mercenary contract auto-renews once grace window ends",
		"old=%d new=%d" % [expiry2, cw.diplomacy.contract_until_day])


func _test_p1_2_ai_ambush_not_blamed_as_aggression(reg: DataRegistry) -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "反击自卫团", 18682, reg)
	cw.player.renown = 280
	cw.faction_relations["aurelia"] = 50
	cw.swear_vassal_oath("aurelia")
	cw.conquest.grant_player_fief(cw, cw.get_kingdom_capital("aurelia"))
	cw.crown.found(cw, "自卫王国", Color("#3F8587"))
	# Set truce with greystone, but personal relation is already hostile so a greystone lord hunts the player
	var day: int = cw.get_current_day()
	cw.diplomacy.store_truce(CampaignCrown.REALM_ID, "greystone", day)
	cw.faction_relations["greystone"] = -45
	var g_lord: CampaignParty = cw.get_lord("lord_greystone_1")
	g_lord.pos = cw.player.pos
	g_lord.ai_state = "hunt"
	g_lord.target_party_id = "player"
	g_lord.ai_scan_cooldown_hours = 1.0
	g_lord.encounter_cooldown = 0.0
	g_lord.rest_timer_hours = 0.0
	cw.player.encounter_cooldown = 0.0
	cw.npc_sim._step_lords(cw, 0.1)
	_check(cw.pending_encounter_bandit_id == g_lord.id and cw.encounter_initiator == "ai",
		"P1-2: AI lord ambushing player sets encounter_initiator='ai'",
		"pending=%s init=%s" % [cw.pending_encounter_bandit_id, cw.encounter_initiator])
	var rel_before: int = cw.get_faction_relation("greystone")
	var setup: BattleSetup = cw.prepare_encounter_battle(g_lord.id, cw.get_initial_battle_groups_for_player())
	_check(setup != null and not cw.diplomacy.is_at_war(CampaignCrown.REALM_ID, "greystone")
		and cw.diplomacy.truce_days_left(CampaignCrown.REALM_ID, "greystone", day) > 0
		and cw.get_faction_relation("greystone") == rel_before,
		"P1-2: Defending against AI ambush skips unprovoked war and truce-break penalties",
		"war=%s truce=%d rel=%d->%d" % [
			str(cw.diplomacy.is_at_war(CampaignCrown.REALM_ID, "greystone")),
			cw.diplomacy.truce_days_left(CampaignCrown.REALM_ID, "greystone", day),
			rel_before, cw.get_faction_relation("greystone")
		])


func _test_p1_3_ai_siege_player_timeout(reg: DataRegistry) -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "超时攻城团", 18683, reg)
	cw.bandits.clear()
	cw.bandit_by_id.clear()
	cw.diplomacy.set_status("vassal", "aurelia", cw.get_current_day())
	cw.diplomacy.declare_war("aurelia", "frostmarch", cw.get_current_day(), "P1-3测试")
	var fort: CampaignSettlement = cw.get_kingdom_capital("frostmarch")
	fort.garrison_troops = [{"unit_id": "frostmarch_recruit", "count": 8, "wounded": 0, "xp": 0}]
	var ai_lead: CampaignParty = cw.get_lord("lord_aurelia_1")
	for l: CampaignParty in cw.lords:
		if l != ai_lead:
			l.respawn_timer_hours = 999.0
	ai_lead.pos = fort.pos
	ai_lead.rest_timer_hours = 0.0
	ai_lead.add_troops("aurelia_knight", 90)
	var siege: Dictionary = cw.sieges.start_ai_march(cw, fort.id, [ai_lead.id] as Array[String])
	var sid: String = String(siege["id"])
	cw.sieges.step(cw, 0.5) # transitions march -> camp
	cw.player.pos = fort.pos
	var joined: Dictionary = cw.sieges.join(cw, sid)
	_check(bool(joined.get("ok", false)), "P1-3: Player joins active AI siege camp")
	# Advance preparation to assault_ready
	siege["prep_progress"] = float(siege["prep_hours_required"]) - 0.01
	cw.sieges.step(cw, 1.0)
	_check(String(siege["state"]) == "assault_ready", "P1-3: Joined AI siege reaches assault_ready and waits initially")
	# Step past ai_assault_wait_player_hours -> AI commander must launch assault automatically
	var wait_h: float = float((cw.rules["siege"] as Dictionary).get("ai_assault_wait_player_hours", 12.0))
	cw.sieges.step(cw, wait_h + 1.0)
	_check(not cw.sieges.is_active_operation(siege),
		"P1-3: AI siege commander auto-launches assault after wait timeout instead of freezing kingdom sieges",
		"state=%s" % String(siege.get("state", "")))

	# Also verify ai_camp_max_hours lifts a stalled AI camp
	var fort2: CampaignSettlement = null
	for s: CampaignSettlement in cw.settlements:
		if s.kind == "castle" and s.faction_id == "frostmarch":
			fort2 = s
			break
	if fort2 != null:
		ai_lead.pos = fort2.pos
		var s2: Dictionary = cw.sieges.start_ai_march(cw, fort2.id, [ai_lead.id] as Array[String])
		cw.sieges.step(cw, 0.5) # enters camp
		# Stall the camp by moving ai_lead just outside camp_radius + 0.5 so prep stalls
		ai_lead.pos = fort2.pos + Vector2(6.0, 0.0)
		var camp_max: float = float((cw.rules["siege"] as Dictionary).get("ai_camp_max_hours", 96.0))
		cw.sieges.step(cw, camp_max + 1.0)
		_check(String(s2.get("state", "")) == "lifted",
			"P1-3: Stalled AI siege camp is lifted when ai_camp_max_hours expires",
			"state=%s" % String(s2.get("state", "")))


func _test_p1_4_encounter_retreat_save_load(reg: DataRegistry) -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "存档咬住团", 18684, reg)
	var b: CampaignParty = cw.bandits[0]
	b.pos = cw.terrain.clamp_to_passable(cw.player.pos + Vector2(2.0, 0.0))
	cw.pending_encounter_bandit_id = b.id
	cw.retreat_failed_bandit_id = b.id
	cw.encounter_initiator = "ai"

	var snap: Dictionary = JSON.parse_string(JSON.stringify(cw.to_dict())) as Dictionary
	var loaded: CampaignWorld = CampaignWorld.new()
	var ok_load: bool = loaded.load_from_dict(snap, reg)
	var pv: Dictionary = loaded.get_retreat_preview(b.id)
	_check(ok_load and loaded.pending_encounter_bandit_id == b.id
		and loaded.retreat_failed_bandit_id == b.id
		and loaded.encounter_initiator == "ai"
		and bool(pv.get("caught", false)),
		"P1-4: Save/load preserves pending_encounter, retreat_failed_bandit_id, and encounter_initiator when enemy is nearby",
		"pending=%s failed=%s init=%s caught=%s" % [
			loaded.pending_encounter_bandit_id, loaded.retreat_failed_bandit_id, loaded.encounter_initiator, str(pv.get("caught", false))
		])

	# Opening CampaignView with a restored pending encounter automatically opens the battle group modal
	GameSession.start_campaign_mode(loaded)
	var camp_packed: PackedScene = load("res://scenes/campaign.tscn") as PackedScene
	var cv: CampaignView = camp_packed.instantiate() as CampaignView
	root.add_child(cv)
	_check(cv.hud.battle_group_modal.visible and loaded.retreat_failed_bandit_id == b.id,
		"P1-4: Entering CampaignView with restored pinned encounter auto-opens battle group modal")
	cv.queue_free()
	GameSession.clear_all()

	# If the saved enemy was moved far away, load does NOT restore stale pending encounter
	var far_snap: Dictionary = snap.duplicate(true)
	for b_d_var in (far_snap["bandits"] as Array):
		var b_d: Dictionary = b_d_var as Dictionary
		if String(b_d.get("id", "")) == b.id:
			b_d["pos"] = [cw.player.pos.x + 80.0, cw.player.pos.y + 80.0]
	var loaded_far: CampaignWorld = CampaignWorld.new()
	loaded_far.load_from_dict(far_snap, reg)
	_check(loaded_far.pending_encounter_bandit_id.is_empty() and loaded_far.retreat_failed_bandit_id.is_empty(),
		"P1-4: Far-away stale pending encounter is cleared on load")


func _test_p1_5_over_cap_attrition_and_ui_warnings(reg: DataRegistry) -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "超编审计团", 18685, reg)
	var comp: CampaignHero = CampaignHero.create_from_template(cw.companion_templates[0] as Dictionary)
	comp.skills["steward"] = 100
	comp.selected_perks["steward"] = {"75": "stw_75_b"}
	cw.player.heroes.append(comp)
	cw.assign_party_role("quartermaster", comp.id)
	var lim_with_qm: int = cw.player.get_party_limit(cw.rules, cw.get_player_modifiers())
	var lim_without_qm: int = cw.preview_party_limit_after_role("quartermaster", "")
	var lim_after_dismiss: int = cw.preview_party_limit_after_dismiss_companion(comp.id)
	_check(lim_with_qm > lim_without_qm and lim_after_dismiss <= lim_without_qm and lim_after_dismiss < lim_with_qm,
		"P1-5: Preview helpers detect party limit drop from removing high-steward quartermaster",
		"with=%d without=%d dismiss=%d" % [lim_with_qm, lim_without_qm, lim_after_dismiss])

	cw.player.troops = [{"unit_id": "aurelia_levy", "count": lim_with_qm, "wounded": 0, "xp": 0}]
	cw.player.add_food_rations("grain", 400.0, cw.item_catalog)

	# UI check: Character modal warns on quartermaster swap & Party modal warns when arming dismiss
	var cm: CampaignCharacterModal = CampaignCharacterModal.new()
	root.add_child(cm)
	cm.open_modal(cw, {}, comp.id)
	var has_role_warn: bool = cm._roles_vbox.find_child("OverCapRoleWarning", true, false) != null
	cm.queue_free()

	var pm: CampaignPartyModal = CampaignPartyModal.new()
	root.add_child(pm)
	pm.open_modal(cw, {})
	pm._dismiss_armed_hero_id = comp.id
	pm._refresh()
	var has_dis_warn: bool = pm._heroes_vbox.find_child("OverCapDismissWarning", true, false) != null
	pm.queue_free()
	_check(has_role_warn and has_dis_warn,
		"P1-5: Character & Party modals display clear over-cap warnings before role swap / companion dismissal",
		"role_warn=%s dis_warn=%s" % [str(has_role_warn), str(has_dis_warn)])

	# Swap quartermaster away -> now over cap -> daily tick causes morale penalty & desertion
	var swap_res: Dictionary = cw.assign_party_role("quartermaster", "")
	_check(not String(swap_res.get("over_cap_warning_zh", "")).is_empty(),
		"P1-5: assign_party_role returns over_cap_warning_zh when cap drops below troop count")
	var troops_before: int = cw.player.get_total_troops()
	var morale_before: float = cw.player.morale
	cw._process_daily_tick(1)
	_check(cw.player.get_total_troops() < troops_before and cw.player.morale < morale_before,
		"P1-5: Daily tick applies morale loss and desertion when troops exceed party_limit",
		"troops=%d->%d morale=%.1f->%.1f" % [troops_before, cw.player.get_total_troops(), morale_before, cw.player.morale])


func _test_p1_6_conquest_garrison_evacuate_radius(reg: DataRegistry) -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "守军撤离团", 18686, reg)
	cw.diplomacy.declare_war("aurelia", "frostmarch", cw.get_current_day(), "P1-6测试")
	var fort1: CampaignSettlement = cw.get_kingdom_capital("frostmarch")
	var lord1: CampaignParty = cw.find_lord_for_settlement(fort1)
	_check(fort1 != null and lord1 != null, "P1-6: Fixture fort and former lord found")
	if fort1 == null or lord1 == null:
		return
	# Distant former lord: NO garrison teleportation
	fort1.owner_lord_id = lord1.id
	fort1.garrison_troops = [{"unit_id": "frostmarch_recruit", "count": 60, "wounded": 0, "xp": 0}]
	lord1.pos = fort1.pos + Vector2(40.0, 0.0)
	lord1.troops = [{"unit_id": "frostmarch_recruit", "count": 20, "wounded": 0, "xp": 0}]
	lord1.target_troop_count = 100
	cw.transfer_settlement(fort1.id, "aurelia", "lord_aurelia_1", "siege")
	_check(lord1.get_total_troops() == 20,
		"P1-6: Distant former lord receives 0 teleported garrison troops on fort capture",
		"troops=%d" % lord1.get_total_troops())

	# Nearby former lord within lord_evacuate_radius: receives garrison ONLY up to target_troop_count
	var fort2: CampaignSettlement = null
	for s: CampaignSettlement in cw.settlements:
		if s.kind == "castle" and s.faction_id == "frostmarch":
			fort2 = s
			break
	if fort2 != null:
		fort2.owner_lord_id = lord1.id
		fort2.garrison_troops = [{"unit_id": "frostmarch_recruit", "count": 80, "wounded": 0, "xp": 0}]
		lord1.pos = fort2.pos + Vector2(2.0, 0.0)
		lord1.troops = [{"unit_id": "frostmarch_recruit", "count": 70, "wounded": 0, "xp": 0}]
		lord1.target_troop_count = 95
		cw.transfer_settlement(fort2.id, "aurelia", "lord_aurelia_1", "siege")
		_check(lord1.get_total_troops() == 95,
			"P1-6: Nearby former lord evacuates garrison capped at target_troop_count",
			"troops=%d cap=%d" % [lord1.get_total_troops(), lord1.target_troop_count])


func _test_p1_7_non_victory_bandit_wipe_quest_credit(reg: DataRegistry) -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "互毁任务团", 18687, reg)
	var town: CampaignSettlement = cw.get_kingdom_capital("aurelia")
	var b: CampaignParty = cw.bandits[0]
	b.troops = [{"unit_id": "outlaw_looter", "count": 5, "wounded": 0, "xp": 0}]
	b.heroes.clear()
	var q: Dictionary = {
		"id": "q_p17_test",
		"type": "bandit_lair",
		"title_zh": "清剿测试匪帮",
		"giver_settlement_id": town.id,
		"giver_faction_id": town.faction_id,
		"party_id": b.id,
		"reward_gold": 250,
		"reward_renown": 8,
		"reward_relation": 5,
		"deadline_day": cw.get_current_day() + 10,
	}
	cw.quests.active.append(q)
	cw.active_bounty = {
		"issuer_settlement_id": town.id,
		"issuer_name_zh": town.name_zh,
		"region_faction": b.faction_id,
		"target_template_id": b.template_id,
		"target_label_zh": b.name_zh,
		"required": 2,
		"progress": 0,
		"reward_gold": 300,
		"reward_renown": 10,
	}
	var ctx: Dictionary = {
		"mode": "encounter",
		"bandit_id": b.id,
		"bandit_name_zh": b.name_zh,
		"bandit_loot_mult": 1.0,
		"player_strength": 80.0,
		"bandit_strength": 80.0,
	}
	var squads: Dictionary = {
		"enemy_units": {"outlaw_looter": {"initial": 5, "casualties": 5}},
		"enemy_units_by_party": {},
		"enemy_heroes": [] as Array[Dictionary],
		"enemy_heroes_by_party": {},
	}
	var losses: Dictionary = {"killed": 0, "wounded": 0, "captured": 0, "deserted": 0}
	cw.encounter_bridge._apply_enemy_battle_results(cw, ctx, squads, losses, b, false, true, cw.get_player_modifiers())
	var quest_done: bool = false
	for h: Dictionary in cw.quests.history:
		if String(h.get("title_zh", "")) == "清剿测试匪帮" and String(h.get("result", "")) == "done":
			quest_done = true
	_check(cw.get_bandit(b.id) == null and quest_done and int(cw.active_bounty.get("progress", 0)) == 1,
		"P1-7: Bandits wiped out in non-victory branch still grant quest completion and bounty progress",
		"quest_done=%s bounty_prog=%d" % [str(quest_done), int(cw.active_bounty.get("progress", 0))])


func _test_p2_1_encyclopedia_enemy_army_intel(reg: DataRegistry) -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "情报遮罩团", 18688, reg)
	cw.diplomacy.set_status("vassal", "aurelia", cw.get_current_day())
	var model: CampaignEncyclopedia = CampaignEncyclopedia.new()
	model.configure(cw.registry)

	# Foreign army (frostmarch) while player serves aurelia -> must NOT leak roster or leader
	var f1: CampaignParty = cw.get_lord("lord_frostmarch_1")
	var f2: CampaignParty = cw.get_lord("lord_frostmarch_2")
	cw.armies.create_ai_army(cw, [f1.id, f2.id] as Array[String], "siege_intel_test")
	var f_hero_page: Dictionary = model.get_page("hero:" + f1.id, cw)
	var f_kingdom_page: Dictionary = model.get_page("kingdom:frostmarch", cw)
	var leaked_hero_army: bool = false
	var leaked_kingdom_leader: bool = false
	var has_unknown_army_intel: bool = false
	for sec: Dictionary in (f_hero_page.get("sections", []) as Array):
		for fld: Dictionary in (sec.get("fields", []) as Array):
			if String(fld.get("label", "")) == "所在军团":
				leaked_hero_army = true
	for sec2: Dictionary in (f_kingdom_page.get("sections", []) as Array):
		for fld2: Dictionary in (sec2.get("fields", []) as Array):
			if String(fld2.get("label", "")) == "军团领袖":
				leaked_kingdom_leader = true
			if String(fld2.get("label", "")) == "军团情报" and String(fld2.get("text", "")).contains("情报不足"):
				has_unknown_army_intel = true
	_check((not leaked_hero_army) and (not leaked_kingdom_leader) and has_unknown_army_intel,
		"P2-1: Encyclopedia hides enemy army affiliation and leader without intel",
		"hero_leak=%s kingdom_leak=%s unknown_lbl=%s" % [str(leaked_hero_army), str(leaked_kingdom_leader), str(has_unknown_army_intel)])

	# Own-realm army (aurelia) IS revealed
	var a1: CampaignParty = cw.get_lord("lord_aurelia_1")
	var a2: CampaignParty = cw.get_lord("lord_aurelia_2")
	cw.armies.create_ai_army(cw, [a1.id, a2.id] as Array[String], "siege_own_test")
	var a_hero_page: Dictionary = model.get_page("hero:" + a1.id, cw)
	var a_kingdom_page: Dictionary = model.get_page("kingdom:aurelia", cw)
	var shows_own_hero_army: bool = false
	var shows_own_kingdom_leader: bool = false
	for sec3: Dictionary in (a_hero_page.get("sections", []) as Array):
		for fld3: Dictionary in (sec3.get("fields", []) as Array):
			if String(fld3.get("label", "")) == "所在军团":
				shows_own_hero_army = true
	for sec4: Dictionary in (a_kingdom_page.get("sections", []) as Array):
		for fld4: Dictionary in (sec4.get("fields", []) as Array):
			if String(fld4.get("label", "")) == "军团领袖":
				shows_own_kingdom_leader = true
	_check(shows_own_hero_army and shows_own_kingdom_leader,
		"P2-1: Encyclopedia still reveals own-realm army details")


func _test_p2_2_mercenary_combat_and_raid_rights(reg: DataRegistry) -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "自由雇佣团", 18689, reg)
	cw.diplomacy.declare_war("aurelia", "frostmarch", cw.get_current_day(), "P2-2测试")
	cw.player.renown = 80
	cw.player.add_troops("aurelia_knight", 60)
	var signed: Dictionary = cw.sign_mercenary_contract("aurelia")
	_check(bool(signed.get("ok", false)) and not cw.diplomacy.has_fief_rights(),
		"P2-2: Mercenary contract active with has_fief_rights == false")

	var foe_lord: CampaignParty = cw.get_lord("lord_frostmarch_1")
	var foe_caravan: CampaignParty = null
	for c: CampaignParty in cw.caravans:
		if c.faction_id == "frostmarch" and c.is_active_on_map():
			foe_caravan = c
			break
	var foe_vil: CampaignSettlement = null
	for s: CampaignSettlement in cw.settlements:
		if s.kind == "village" and s.faction_id == "frostmarch":
			foe_vil = s
			break
	var lord_chk: Dictionary = cw.get_intercept_check(foe_lord.id)
	var car_chk: Dictionary = cw.get_intercept_check(foe_caravan.id) if foe_caravan != null else {"ok": true, "hostile": true}
	var raid_chk: Dictionary = cw.get_raid_check(foe_vil.id) if foe_vil != null else {"ok": false}
	_check(bool(lord_chk.get("ok", false)) and bool(car_chk.get("ok", false)) and bool(raid_chk.get("ok", false)),
		"P2-2: Mercenary can intercept warring enemy lords & caravans and raid enemy villages",
		"lord=%s car=%s raid=%s" % [str(lord_chk), str(car_chk), str(raid_chk)])

	# Mercenary can capture defeated warring enemy lords
	cw.diplomacy.data["captivity"]["base_capture_chance"] = 1.0
	cw.kingdom_ops._defeat_party_after_player_battle(cw, foe_lord)
	_check(cw.diplomacy.is_lord_captive(foe_lord.id),
		"P2-2: Mercenary beating warring enemy lord can capture them")

	# Capturing a fort while mercenary NEVER grants ownership to the mercenary
	var foe_fort: CampaignSettlement = cw.get_kingdom_capital("frostmarch")
	var cap_res: Dictionary = cw.transfer_settlement(foe_fort.id, "aurelia", cw.player.id, "player_siege")
	_check(bool(cap_res.get("ok", false)) and foe_fort.faction_id == "aurelia"
		and foe_fort.owner_lord_id != cw.player.id and not cw.diplomacy.fief_ids.has(foe_fort.id),
		"P2-2: Fort captured by mercenary belongs to employer kingdom, never kept personally by mercenary",
		"owner=%s fiefs=%s" % [foe_fort.owner_lord_id, str(cw.diplomacy.fief_ids)])


func _test_p2_3_king_war_peace_relation_laundering(reg: DataRegistry) -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "反洗白王国", 18690, reg)
	cw.player.renown = 300
	cw.faction_relations["aurelia"] = 50
	cw.swear_vassal_oath("aurelia")
	cw.conquest.grant_player_fief(cw, cw.get_kingdom_capital("aurelia"))
	cw.crown.found(cw, "反洗白王国", Color("#3F8587"))
	var min_war_days: int = int(cw.diplomacy.cfg("diplomacy")["min_war_days"])
	var war_pen: int = int(cw.diplomacy.cfg("diplomacy").get("declare_war_relation_penalty", 20))

	# Case 1: Already hostile (-50) -> declare war -> make peace must NOT launder relation to -20
	cw.faction_relations["greystone"] = -50
	var dw1: Dictionary = cw.crown.set_war(cw, "greystone", true)
	var after_dw1: int = cw.get_faction_relation("greystone")
	cw.campaign_hours += float(min_war_days) * 24.0
	cw.player.gold = 10000
	var mp1: Dictionary = cw.crown.set_war(cw, "greystone", false)
	var after_mp1: int = cw.get_faction_relation("greystone")
	_check(bool(dw1.get("ok", false)) and after_dw1 == -50 - war_pen
		and bool(mp1.get("ok", false)) and after_mp1 <= -50,
		"P2-3: Declaring war penalizes relation and making peace cannot launder pre-existing hostility (-50)",
		"dw=%d mp=%d" % [after_dw1, after_mp1])

	# Case 2: Neutral (0) -> declare war -> make peace yields strictly negative net relation
	cw.faction_relations["solari"] = 0
	var dw2: Dictionary = cw.crown.set_war(cw, "solari", true)
	var after_dw2: int = cw.get_faction_relation("solari")
	cw.campaign_hours += float(min_war_days) * 24.0
	cw.player.gold = 10000
	var mp2: Dictionary = cw.crown.set_war(cw, "solari", false)
	var after_mp2: int = cw.get_faction_relation("solari")
	_check(bool(dw2.get("ok", false)) and after_dw2 == -war_pen
		and bool(mp2.get("ok", false)) and after_mp2 <= -war_pen,
		"P2-3: Neutral king war/peace cycle leaves net negative relation",
		"dw=%d mp=%d" % [after_dw2, after_mp2])


func _test_p2_4_total_defeat_bailout_cooldown(reg: DataRegistry) -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "保底冷却团", 18691, reg)
	var b: CampaignParty = cw.bandits[0]
	var ctx: Dictionary = {
		"mode": "encounter",
		"bandit_id": b.id,
		"bandit_name_zh": b.name_zh,
		"bandit_loot_mult": 1.0,
		"player_strength": 10.0,
		"bandit_strength": 100.0,
	}
	var squads: Dictionary = {
		"enemy_units": {},
		"enemy_units_by_party": {},
		"enemy_heroes": [] as Array[Dictionary],
		"enemy_heroes_by_party": {},
	}
	var losses: Dictionary = {"killed": 10, "wounded": 0, "captured": 0, "deserted": 0}
	var cd_days: int = int((cw.rules.get("bailout", {}) as Dictionary).get("cooldown_days", 7))

	# First total defeat -> bailout granted
	cw.player.troops.clear()
	cw.player.gold = 0
	cw.encounter_bridge._apply_enemy_battle_results(cw, ctx, squads, losses, b, false, false, cw.get_player_modifiers())
	_check(cw.player.get_total_troops() == 4 and cw.player.gold == 120 and cw.last_bailout_day == cw.get_current_day(),
		"P2-4: First total defeat grants bailout troops and gold and records last_bailout_day",
		"troops=%d gold=%d day=%d" % [cw.player.get_total_troops(), cw.player.gold, cw.last_bailout_day])

	# Save/load preserves last_bailout_day
	var snap: Dictionary = JSON.parse_string(JSON.stringify(cw.to_dict())) as Dictionary
	var loaded: CampaignWorld = CampaignWorld.new()
	_check(loaded.load_from_dict(snap, reg) and loaded.last_bailout_day == cw.last_bailout_day,
		"P2-4: Save/load preserves last_bailout_day")

	# Second total defeat 2 days later (< cooldown) -> NO free troops or gold
	cw.campaign_hours += 2.0 * 24.0
	cw.player.troops.clear()
	cw.player.gold = 0
	cw.encounter_bridge._apply_enemy_battle_results(cw, ctx, squads, losses, b, false, false, cw.get_player_modifiers())
	_check(cw.player.get_total_troops() == 0 and cw.player.gold == 0,
		"P2-4: Second total defeat within cooldown grants 0 free troops and 0 free gold",
		"troops=%d gold=%d" % [cw.player.get_total_troops(), cw.player.gold])

	# After cooldown elapses -> bailout available again
	cw.campaign_hours += float(cd_days) * 24.0
	cw.encounter_bridge._apply_enemy_battle_results(cw, ctx, squads, losses, b, false, false, cw.get_player_modifiers())
	_check(cw.player.get_total_troops() == 4 and cw.player.gold == 120,
		"P2-4: Total defeat after cooldown expires grants bailout again")


func _test_p2_9_invalid_siege_load_silent_cooldown(reg: DataRegistry) -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "读档围城团", 18692, reg)
	cw.diplomacy.set_status("vassal", "aurelia", cw.get_current_day())
	cw.diplomacy.declare_war("aurelia", "frostmarch", cw.get_current_day(), "P2-9测试")
	var fort: CampaignSettlement = cw.get_kingdom_capital("frostmarch")
	cw.player.add_troops("aurelia_sergeant", 80)
	cw.player.pos = fort.pos
	var started: Dictionary = cw.sieges.start(cw, fort.id)
	var sid: String = String(started.get("siege_id", ""))
	_check(bool(started.get("ok", false)) and not sid.is_empty(), "P2-9: Fixture siege started")
	if sid.is_empty():
		return

	var snap: Dictionary = JSON.parse_string(JSON.stringify(cw.to_dict())) as Dictionary
	var saved_events_n: int = (snap["event_log"] as Array).size()
	var saved_chron_n: int = ((snap["campaign_chronicle"] as Dictionary).get("records", []) as Array).size()
	# Invalidate siege by clearing wars before load
	(snap["diplomacy"] as Dictionary)["wars"].clear()

	var loaded: CampaignWorld = CampaignWorld.new()
	var ok_load: bool = loaded.load_from_dict(snap, reg)
	var rec: Dictionary = loaded.sieges.get_by_id(sid)
	var retry_days: int = int((loaded.rules["war_ai"] as Dictionary).get("failed_siege_retry_days", 5))
	_check(ok_load
		and loaded.sieges.get_for_settlement(fort.id).is_empty()
		and String(rec.get("state", "")) == "lifted"
		and not loaded.sieges.is_target_available(fort.id, loaded.campaign_hours, retry_days)
		and loaded.event_log.size() == saved_events_n
		and loaded.chronicle.get_events("", -1).size() == saved_chron_n,
		"P2-9: Invalid siege on load transitions silently to lifted, preserves re-siege cooldown, and logs no chronicle/event",
		"state=%s avail=%s ev=%d/%d chron=%d/%d" % [
			String(rec.get("state", "")),
			str(loaded.sieges.is_target_available(fort.id, loaded.campaign_hours, retry_days)),
			loaded.event_log.size(), saved_events_n,
			loaded.chronicle.get_events("", -1).size(), saved_chron_n,
		])


func _make_flat_battle_setup(seed_val: int) -> BattleSetup:
	var setup: BattleSetup = BattleSetup.new()
	setup.terrain_seed = seed_val
	setup.scene_params = BattleSceneParams.create_field_default(seed_val)
	setup.scene_params.ruggedness = 0.0
	setup.scene_params.forest_density = 0.0
	setup.scene_params.has_river = false
	setup.team_factions = {0: "aurelia", 1: "greystone"}
	return setup


func _test_p1_8_rallied_enemy_blocks_withdraw(reg: DataRegistry) -> void:
	var setup: BattleSetup = _make_flat_battle_setup(18681)
	setup.add_squad(0, "aurelia_sergeant", 10, Vector2(0.0, 4.0), Vector2(0.0, -1.0), true)
	setup.add_squad(1, "greystone_pikeman", 10, Vector2(0.0, -4.0), Vector2(0.0, 1.0), false)
	var bw: BattleWorld = BattleWorld.new()
	bw.initialize(setup, reg, false)
	var enemy_sq: SquadSim = bw.squads[1]
	enemy_sq.order = SquadSim.Order.ROUTING
	enemy_sq.rout_triggered = true
	enemy_sq.morale = 10.0
	for s in enemy_sq.soldiers:
		s.routing = true
	enemy_sq.refresh_cache()
	_check(bw.get_withdraw_block_reason(0).is_empty(),
		"P1-8: Currently routing enemy does not block withdrawal")

	bw._rally_squad(enemy_sq)
	for s in enemy_sq.soldiers:
		s.pos = Vector2(0.0, -4.0)
	enemy_sq.refresh_cache()
	_check(enemy_sq.rout_triggered and enemy_sq.order != SquadSim.Order.ROUTING
		and not bw.get_withdraw_block_reason(0).is_empty(),
		"P1-8: Previously routed enemy that has rallied blocks withdrawal again",
		"rout_triggered=%s order=%d reason=%s" % [str(enemy_sq.rout_triggered), int(enemy_sq.order), bw.get_withdraw_block_reason(0)])


func _test_p1_9_reinforcements_respect_battle_size_limit(reg: DataRegistry) -> void:
	# Part A: BattleWorld reinforcement spawning never exceeds battle_size_limit and pushes overflow back to queue front
	var setup: BattleSetup = _make_flat_battle_setup(18682)
	setup.battle_size_limit = 200
	setup.add_squad(0, "aurelia_sergeant", 90, Vector2(0.0, 32.0), Vector2(0.0, -1.0), true)
	setup.add_squad(1, "greystone_sergeant", 110, Vector2(0.0, -32.0), Vector2(0.0, 1.0), true)
	setup.add_reinforcement_wave(0, [
		{"team": 0, "unit_id": "aurelia_levy", "count": 60, "facing": Vector2(0.0, -1.0)},
	])
	var bw: BattleWorld = BattleWorld.new()
	bw.initialize(setup, reg, false)
	bw._wave_cooldown[0] = 0.0
	# Kill 50 of team 0 so team 0 hits <= 52% threshold while total field = 40 + 110 = 150 (room = 50 < 60 wave!)
	for i in range(50):
		bw.squads[0].soldiers[i].alive = false
	bw.squads[0].refresh_cache()
	bw._step_reinforcements()
	var field_after: int = bw.get_team_fighting_count(0) + bw.get_team_fighting_count(1)
	var rem_pending: int = bw.get_pending_reinforcement_count(0)
	var res: BattleResult = bw.build_result()
	var t0_init_total: int = int((res.team_totals[0] as Dictionary).get("initial", 0))
	_check(field_after <= 200 and bw.get_team_fighting_count(0) == 90 and rem_pending == 10 and t0_init_total == 150,
		"P1-9: Oversized reinforcement wave is sliced to battle_size_limit room and overflow returns to queue front",
		"field=%d t0_fight=%d pending=%d total_init=%d" % [field_after, bw.get_team_fighting_count(0), rem_pending, t0_init_total])

	# Part B: Campaign siege assault setup unifies defender reserve_entries through bounded wave chunking
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "援军上限团", 18683, reg)
	cw.set_battle_size_limit(200)
	cw.diplomacy.set_status("vassal", "aurelia", cw.get_current_day())
	cw.diplomacy.declare_war("aurelia", "frostmarch", cw.get_current_day(), "P1-9围城测试")
	cw.lords.clear()
	var fort: CampaignSettlement = cw.get_kingdom_capital("frostmarch")
	cw.player.add_troops("aurelia_sergeant", 140)
	cw.player.pos = fort.pos
	fort.garrison_troops = [{"unit_id": "frostmarch_recruit", "count": 360, "wounded": 0, "xp": 0}]
	var st_siege: Dictionary = cw.sieges.start(cw, fort.id)
	var sid: String = String(st_siege.get("siege_id", ""))
	if not sid.is_empty():
		var rec: Dictionary = cw.sieges.get_by_id(sid)
		rec["state"] = "assault_ready"
		var siege_setup: BattleSetup = cw.prepare_siege_assault(sid)
		var init_sum: int = 0
		for sp in siege_setup.squads:
			init_sum += int(sp.get("count", 0))
		var max_t1_wave: int = 0
		var t1_waves: Array = siege_setup.reinforcement_waves.get(1, []) as Array
		for w_var in t1_waves:
			var w_sum: int = 0
			for sp_var in w_var as Array:
				w_sum += int((sp_var as Dictionary).get("count", 0))
			max_t1_wave = maxi(max_t1_wave, w_sum)
		_check(siege_setup != null and init_sum <= 200 and not t1_waves.is_empty() and max_t1_wave <= 100,
			"P1-9: Siege assault respects battle_size_limit=200 and chunks defender reserve_entries <= 100/wave",
			"init=%d waves=%d max_wave=%d" % [init_sum, t1_waves.size(), max_t1_wave])


func _test_p1_10_rally_grace_window_and_horn(reg: DataRegistry) -> void:
	# 1. Momentary full-army rout holds battle open within rally_grace_seconds so player can blow Rally Horn
	var setup: BattleSetup = _make_flat_battle_setup(18684)
	setup.add_squad(0, "aurelia_sergeant", 16, Vector2(0.0, 20.0), Vector2(0.0, -1.0), true)
	setup.add_squad(1, "greystone_sergeant", 16, Vector2(0.0, -35.0), Vector2(0.0, 1.0), false)
	var bw: BattleWorld = BattleWorld.new()
	bw.initialize(setup, reg, false)
	var p_sq: SquadSim = bw.squads[0]
	p_sq.order = SquadSim.Order.ROUTING
	p_sq.rout_triggered = true
	p_sq.rout_count = 1
	p_sq.rout_elapsed = 0.0
	p_sq.shattered = false
	p_sq.morale = 10.0
	for s in p_sq.soldiers:
		s.routing = true
	p_sq.refresh_cache()

	for _i in range(20):
		bw.step(0.05) # 1.0s < 5.0s grace
	var held_open: bool = not bw.battle_over
	var horn_ok: bool = bw.trigger_commander_skill(0, "hold")
	for _j in range(90):
		bw.step(0.05) # 4.5s -> should rally cleanly!
		if p_sq.order != SquadSim.Order.ROUTING:
			break
	var rallied_ok: bool = (not bw.battle_over) and (p_sq.order != SquadSim.Order.ROUTING) and (bw.get_team_fighting_count(0) > 0)
	_check(held_open and horn_ok and rallied_ok,
		"P1-10: Momentary full-army rout stays open during grace window and Rally Horn ('hold') rallies the squad",
		"held=%s horn=%s rallied=%s order=%d" % [str(held_open), str(horn_ok), str(rallied_ok), int(p_sq.order)])

	# 2. Battle must NOT end prematurely while routing soldiers are still alive on the map;
	# defeat triggers only once every last soldier of Team 0 is killed or exits the map.
	var setup2: BattleSetup = _make_flat_battle_setup(18685)
	setup2.add_squad(0, "aurelia_sergeant", 16, Vector2(0.0, 20.0), Vector2(0.0, -1.0), true)
	setup2.add_squad(1, "aurelia_knight", 16, Vector2(0.0, 12.0), Vector2(0.0, 1.0), false)
	var bw2: BattleWorld = BattleWorld.new()
	bw2.initialize(setup2, reg, false)
	var p2: SquadSim = bw2.squads[0]
	p2.order = SquadSim.Order.ROUTING
	p2.rout_triggered = true
	p2.rout_count = 1
	p2.shattered = false
	p2.morale = 8.0
	for s in p2.soldiers:
		s.routing = true
	p2.refresh_cache()
	bw2.squads[1].issue_attack(p2.id, true, true) # cavalry pursuit keeps p2 from rallying
	for _k in range(120):
		bw2.step(0.05) # 6.0s -> routing soldiers still alive on field, battle must remain open!
	var held_while_alive: bool = (not bw2.battle_over) and (bw2.get_team_alive_count(0) > 0)
	for _m in range(1600):
		bw2.step(0.05) # run until all routing soldiers are cut down or cross the map edge
		if bw2.squads[1].order == SquadSim.Order.HOLD and p2.get_alive_count() > 0:
			bw2.squads[1].issue_attack(p2.id, true, true)
		if bw2.battle_over:
			break
	_check(held_while_alive and bw2.battle_over and bw2.winner_team == 1 and bw2.get_team_alive_count(0) == 0,
		"P1-10: Routing army keeps battle open while alive on field and ends cleanly once every last soldier dies or exits map",
		"held=%s over=%s winner=%d t0_alive=%d t=%.2fs" % [str(held_while_alive), str(bw2.battle_over), bw2.winner_team, bw2.get_team_alive_count(0), bw2.elapsed_time])

	# 3. Pursuit victory helper: blocked while enemies can still rally; allowed once all remaining enemies are shattered
	var setup3: BattleSetup = _make_flat_battle_setup(18686)
	setup3.add_squad(0, "aurelia_sergeant", 16, Vector2(0.0, 18.0), Vector2(0.0, -1.0), true)
	setup3.add_squad(1, "greystone_sergeant", 10, Vector2(0.0, -18.0), Vector2(0.0, 1.0), false)
	var bw3: BattleWorld = BattleWorld.new()
	bw3.initialize(setup3, reg, false)
	var e3: SquadSim = bw3.squads[1]
	e3.order = SquadSim.Order.ROUTING
	e3.rout_triggered = true
	e3.rout_count = 1
	e3.shattered = false
	for s in e3.soldiers:
		s.routing = true
	e3.refresh_cache()
	var blocked_while_rallyable: bool = not bw3.can_conclude_pursuit_victory()
	e3.shattered = true
	e3.refresh_cache()
	var allowed_when_shattered: bool = bw3.can_conclude_pursuit_victory()
	var concluded_ok: bool = bw3.conclude_pursuit_victory()
	_check(blocked_while_rallyable and allowed_when_shattered and concluded_ok and bw3.battle_over and bw3.winner_team == 0,
		"P1-10: Pursuit victory conclusion blocked while enemies can rally, allowed & resolves victory once all shattered",
		"blk=%s allow=%s ok=%s over=%s win=%d" % [str(blocked_while_rallyable), str(allowed_when_shattered), str(concluded_ok), str(bw3.battle_over), bw3.winner_team])

	# 4. Market item lock + one-click sell unlocked trade goods + save/load persistence
	var cw_mkt: CampaignWorld = CampaignWorld.new()
	cw_mkt.start_new_campaign("aurelia", "锁货商队", 18687, reg)
	cw_mkt.player.inventory.clear()
	cw_mkt.player.add_item("aurelia_wine", 4)
	cw_mkt.player.add_item("valgard_furs", 3)
	cw_mkt.player.add_item("bread", 5)
	cw_mkt.player.add_item("pack_mule", 2)
	cw_mkt.player.set_item_locked("aurelia_wine", true)
	var deny_locked: Dictionary = cw_mkt.sell_item_to_town("aurelia_capital", "aurelia_wine", 1)
	var prev_bulk: Dictionary = cw_mkt.preview_sell_unlocked_trade_goods("aurelia_capital")
	var gold_pre: int = cw_mkt.player.gold
	var bulk_res: Dictionary = cw_mkt.sell_all_unlocked_trade_goods("aurelia_capital")
	var saved_p: CampaignParty = CampaignParty.from_dict(cw_mkt.player.to_dict())
	_check(
		(not bool(deny_locked.get("ok", true)))
		and bool(bulk_res.get("ok", false))
		and int(bulk_res.get("gold_earned", -1)) == int(prev_bulk.get("total_gold", -2))
		and (cw_mkt.player.gold - gold_pre) == int(bulk_res.get("gold_earned", 0))
		and cw_mkt.player.get_item_count("aurelia_wine") == 4
		and cw_mkt.player.get_item_count("valgard_furs") == 0
		and cw_mkt.player.get_item_count("bread") == 5
		and cw_mkt.player.get_item_count("pack_mule") == 2
		and saved_p.is_item_locked("aurelia_wine"),
		"Market item lock protects locked goods & food/mounts while one-click sells unlocked trade goods and persists in save",
		"deny=%s prev=%s res=%s wine=%d furs=%d bread=%d mule=%d lock_saved=%s" % [
			str(deny_locked.get("ok", true)), str(prev_bulk), str(bulk_res),
			cw_mkt.player.get_item_count("aurelia_wine"), cw_mkt.player.get_item_count("valgard_furs"),
			cw_mkt.player.get_item_count("bread"), cw_mkt.player.get_item_count("pack_mule"),
			str(saved_p.is_item_locked("aurelia_wine"))
		]
	)

	# 5. P1-1: Town siege with wall_taken=true but capture_progress < 1.0 must NOT allow conclude_pursuit_victory()
	var s_siege: BattleSetup = BattleSetup.new()
	s_siege.terrain_seed = 18688
	var sp_siege: BattleSceneParams = BattleSceneParams.create_siege_default(18688)
	sp_siege.battle_template_id = "town_walled_plain"
	s_siege.scene_params = sp_siege
	s_siege.team_factions = {0: "aurelia", 1: "greystone"}
	s_siege.add_squad(0, "aurelia_sergeant", 16, Vector2(0.0, 26.0), Vector2(0.0, -1.0), true)
	s_siege.add_squad(1, "greystone_sergeant", 8, Vector2(0.0, -12.0), Vector2(0.0, 1.0), false)
	var bw_siege: BattleWorld = BattleWorld.new()
	bw_siege.initialize(s_siege, reg, false)
	bw_siege.siege_layout.wall_taken = true
	bw_siege.siege_layout.capture_progress = 0.25
	var esq: SquadSim = bw_siege.squads[1]
	esq.order = SquadSim.Order.ROUTING
	esq.shattered = true
	for s in esq.soldiers:
		s.routing = true
	esq.refresh_cache()
	_check(
		not bw_siege.can_conclude_pursuit_victory(),
		"P1-1: Multi-stage town siege blocks conclude_pursuit_victory while capture_progress < 1.0 even after wall_taken"
	)

	# 6. P2-2: food_low contextual hint still triggers when rations hit 0.0 (true starvation)
	var cw_starve: CampaignWorld = CampaignWorld.new()
	cw_starve.start_new_campaign("aurelia", "断粮测试团", 18689, reg)
	cw_starve.campaign_hours = 36.0
	cw_starve.player.inventory.clear()
	cw_starve.player.food_partial_rations.clear()
	cw_starve.hints.evaluate_state(cw_starve)
	_check(
		cw_starve.hints.is_queued("food_low"),
		"P2-2: food_low hint still triggers when food rations drop to 0 (starvation)"
	)

	# 7. P1-4: 2D intro view audio mix obeys GameSettings BGM & SFX mute
	var prev_bgm_m: bool = GameSettings.bgm_muted
	var prev_sfx_m: bool = GameSettings.sfx_muted
	var intro_v: CampaignIntro2DView = CampaignIntro2DView.new()
	GameSettings.bgm_muted = true
	GameSettings.sfx_muted = true
	var bgm_off_muted: float = intro_v._effective_bgm_offset_db()
	var sfx_off_muted: float = intro_v._effective_sfx_offset_db()
	GameSettings.bgm_muted = prev_bgm_m
	GameSettings.sfx_muted = prev_sfx_m
	intro_v.free()
	_check(
		bgm_off_muted <= -79.0 and sfx_off_muted <= -79.0,
		"P1-4: CampaignIntro2DView respects GameSettings BGM and SFX mute (bgm=%.1f sfx=%.1f)" % [bgm_off_muted, sfx_off_muted]
	)


func _test_p1_11_draw_battle_campaign_settlement(reg: DataRegistry) -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "平局结算团", 18686, reg)
	var b: CampaignParty = cw.bandits[0]
	b.add_troops(String(b.troops[0]["unit_id"]), 45) # Much stronger -> retreat would normally cause pursuit!
	b.pos = cw.terrain.clamp_to_passable(cw.player.pos + Vector2(1.0, 0.0))
	cw.player.add_item("grain", 10)
	cw.pending_encounter_bandit_id = b.id
	var setup: BattleSetup = cw.prepare_encounter_battle(b.id, cw.get_initial_battle_groups_for_player())
	_check(setup != null, "P1-11: Draw encounter setup prepared")

	var draw_res: BattleResult = BattleResult.new()
	draw_res.finished = true
	draw_res.winner_team = -1
	draw_res.squad_results = [
		{"team": 0, "unit_id": "aurelia_levy", "initial": 10, "survivors": 4, "casualties": 6, "routed": 4, "kills": 5, "xp": 120},
		{"team": 1, "unit_id": String(b.troops[0]["unit_id"]), "initial": 20, "survivors": 8, "casualties": 12, "routed": 8, "kills": 6, "xp": 0},
	]
	var debrief: Dictionary = cw.apply_battle_result(draw_res, false)
	_check(
		not bool(debrief.get("victory", true))
		and not bool(debrief.get("retreated", true))
		and bool(debrief.get("draw", false))
		and not bool(debrief.get("still_engaged", true))
		and cw.pending_encounter_bandit_id.is_empty()
		and cw.retreat_failed_bandit_id.is_empty()
		and int(debrief.get("player_captured", -1)) == 0
		and (debrief.get("lost_items", []) as Array).is_empty()
		and String(debrief.get("draw_msg_zh", "")).contains("惨烈平局"),
		"P1-11: Draw (winner_team == -1) settles via dedicated draw branch with no retreat pursuit, no prisoner capture, and clear copy",
		"debrief=%s pending=%s" % [str(debrief.get("draw_msg_zh", "")), cw.pending_encounter_bandit_id]
	)


func _test_p1_12_siege_empty_fort_access_and_surrender(reg: DataRegistry) -> void:
	# Part A: Sealed empty walled town with unraised ladders settles immediately (outside_access checks raised ladders only)
	var params: BattleSceneParams = BattleSceneParams.create_siege_default(204811)
	params.battle_template_id = "town_walled_plain"
	var setup_a: BattleSetup = BattleSetup.new()
	setup_a.scene_params = params.duplicate_params()
	setup_a.terrain_seed = params.seed
	setup_a.add_squad(0, "aurelia_sergeant", 12, Vector2(-18.0, 8.0), Vector2.UP, true)
	var bw_a: BattleWorld = BattleWorld.new()
	bw_a.initialize(setup_a, reg, false)
	bw_a.step(0.05)
	_check(bw_a.battle_over and bw_a.winner_team == 0,
		"P1-12: Empty walled town with unraised ladders and intact gate settles immediately instead of hanging",
		"over=%s winner=%d" % [str(bw_a.battle_over), bw_a.winner_team])

	# Part B: Breached empty town with idle attackers displays HUD prompt and auto-surrenders after empty_fort_surrender_seconds
	var setup_b: BattleSetup = BattleSetup.new()
	setup_b.scene_params = params.duplicate_params()
	setup_b.terrain_seed = params.seed
	setup_b.add_squad(0, "aurelia_sergeant", 12, Vector2(0.0, 8.0), Vector2.UP, true)
	var bw_b: BattleWorld = BattleWorld.new()
	bw_b.initialize(setup_b, reg, false)
	bw_b.siege_layout.gate_hp = 0.0
	bw_b.squads[0].issue_hold()
	for _i in range(40):
		bw_b.step(0.05) # 2.0s
	var pending_at_2s: bool = (not bw_b.battle_over) and bw_b.is_empty_fort_capture_pending() and bw_b.get_empty_fort_surrender_remaining() > 0.0
	var hud: BattleHUD = BattleHUD.new()
	root.add_child(hud)
	hud.setup_for_battle(bw_b, {})
	hud._refresh_siege_bar(bw_b)
	var hud_prompt_ok: bool = hud._lbl_keep_cap.text.contains("守军已全灭")
	hud.queue_free()
	for _j in range(280):
		bw_b.step(0.05) # +14.0s -> total 16.0s > 15.0s
		if bw_b.battle_over:
			break
	_check(pending_at_2s and hud_prompt_ok and bw_b.battle_over and bw_b.winner_team == 0,
		"P1-12: Breached empty town shows HUD objective prompt and auto-surrenders after idle timeout",
		"pending=%s prompt=%s over=%s t=%.1fs" % [str(pending_at_2s), str(hud_prompt_ok), str(bw_b.battle_over), bw_b.elapsed_time])


func _test_p1_13_trapped_siege_routers_exit_and_free_budget(reg: DataRegistry) -> void:
	# Part A: Routing attacker trapped inside a sealed courtyard exits after rout_stuck_exit_seconds (8.0s)
	var params: BattleSceneParams = BattleSceneParams.create_siege_default(204811)
	var setup_a: BattleSetup = BattleSetup.new()
	setup_a.scene_params = params
	setup_a.terrain_seed = params.seed
	setup_a.add_squad(0, "aurelia_sergeant", 4, Vector2(0.0, -30.0), Vector2.UP, false)
	setup_a.add_squad(0, "aurelia_sergeant", 10, Vector2(0.0, 20.0), Vector2.UP, true) # keeps battle alive
	setup_a.add_squad(1, "greystone_sergeant", 10, Vector2(20.0, -18.0), Vector2.DOWN, true)
	var bw_a: BattleWorld = BattleWorld.new()
	bw_a.initialize(setup_a, reg, false)
	var trapped_sq: SquadSim = bw_a.squads[0]
	trapped_sq.order = SquadSim.Order.ROUTING
	trapped_sq.shattered = true
	trapped_sq.rout_triggered = true
	trapped_sq.morale = 0.0
	for s in trapped_sq.soldiers:
		s.pos = Vector2(0.0, -23.0) # trapped behind intact front curtain wall with no ladders raised
		s.routing = true
	trapped_sq.refresh_cache()
	for _i in range(260): # 13.0s
		bw_a.step(0.05)
	var all_exited: bool = true
	for s in trapped_sq.soldiers:
		if not s.exited_map:
			all_exited = false
	_check(all_exited and trapped_sq.get_alive_count() == 0,
		"P1-13: Routing soldiers trapped inside a sealed siege courtyard exit off-field after stuck timeout",
		"alive_remaining=%d" % trapped_sq.get_alive_count())

	# Part B: Routing soldiers do NOT occupy battlefield size_limit budget in _step_reinforcements
	var setup_b: BattleSetup = _make_flat_battle_setup(18687)
	setup_b.battle_size_limit = 200
	setup_b.add_squad(0, "aurelia_sergeant", 100, Vector2(0.0, 18.0), Vector2.UP, false)
	setup_b.add_squad(0, "aurelia_sergeant", 20, Vector2(20.0, 28.0), Vector2.UP, true)
	setup_b.add_squad(1, "greystone_sergeant", 80, Vector2(0.0, -28.0), Vector2.DOWN, true)
	setup_b.add_reinforcement_wave(1, [
		{"team": 1, "unit_id": "greystone_pikeman", "count": 50, "facing": Vector2.DOWN},
	])
	var bw_b: BattleWorld = BattleWorld.new()
	bw_b.initialize(setup_b, reg, false)
	# Force the 100-man team 0 squad to rout -> total alive = 200, but active fighting = 20 + 80 = 100 (room = 100 >= 50)
	var rout_sq: SquadSim = bw_b.squads[0]
	rout_sq.order = SquadSim.Order.ROUTING
	rout_sq.shattered = true
	rout_sq.rout_triggered = true
	for s in rout_sq.soldiers:
		s.routing = true
	rout_sq.refresh_cache()
	bw_b._wave_cooldown[1] = 0.0
	bw_b._step_reinforcements()
	_check(bw_b.get_team_fighting_count(1) == 130 and bw_b.get_pending_reinforcement_count(1) == 0,
		"P1-13: Routing soldiers do not block reinforcement budget (full 50-man wave spawned)",
		"t1_fighting=%d pending=%d" % [bw_b.get_team_fighting_count(1), bw_b.get_pending_reinforcement_count(1)])


func _test_p2_10_dynamic_ai_takeover_thresholds(reg: DataRegistry) -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "战术门槛团", 18688, reg)
	var ph: CampaignHero = cw.player.get_player_hero()
	ph.skills["tactics"] = 0
	var info0: Dictionary = cw.get_commander_ai_takeover_info(ph.id, true)
	ph.skills["tactics"] = 20
	var info20: Dictionary = cw.get_commander_ai_takeover_info(ph.id, true)
	var custom_info: Dictionary = SkillSystem.get_ai_takeover_unlock_info(0, {"ai_takeover_tactics_thresholds": {"2": 15}})
	_check(
		int(info0.get("tier", -1)) == 0
		and int(info0.get("min_unlock_level", -1)) == 20
		and String(info0.get("lock_reason_zh", "")).contains("20")
		and not String(info0.get("lock_reason_zh", "")).contains("25")
		and int(info20.get("tier", 0)) == 2
		and int(custom_info.get("min_unlock_level", 0)) == 15,
		"P2-10: AI takeover unlock thresholds and copy dynamically read data/skills.json (20/40/65/82, not stale 25)",
		"lv0=%s lv20_tier=%d custom=%d" % [String(info0.get("lock_reason_zh", "")), int(info20.get("tier", 0)), int(custom_info.get("min_unlock_level", 0))]
	)


func _test_p2_11_post_battle_summary_player_totals_and_estimated_xp(reg: DataRegistry) -> void:
	var setup: BattleSetup = _make_flat_battle_setup(18689)
	setup.add_squad(0, "aurelia_sergeant", 10, Vector2(0.0, 20.0), Vector2.UP, true)
	setup.add_squad(0, "aurelia_knight", 1, Vector2(6.0, 22.0), Vector2.UP, false, "", {}, "hero_player_test", 1.0)
	setup.add_squad(0, "aurelia_footman", 12, Vector2(-12.0, 20.0), Vector2.UP, false, "", {}, "", 1.0, true, "lord_aurelia_1")
	setup.add_squad(1, "greystone_sergeant", 8, Vector2(0.0, -20.0), Vector2.DOWN, true)
	setup.add_reinforcement_wave(0, [
		{"team": 0, "unit_id": "aurelia_levy", "count": 15, "facing": Vector2.UP},
	])
	var bw: BattleWorld = BattleWorld.new()
	bw.initialize(setup, reg, false)
	bw.battle_over = true
	bw.winner_team = 0
	var res: BattleResult = bw.build_result()
	var pt: Dictionary = res.player_totals
	var tt0: Dictionary = res.team_totals[0] as Dictionary
	_check(
		int(pt.get("initial", -1)) == 10
		and int(pt.get("survivors", -1)) == 10
		and int(pt.get("hero_initial", -1)) == 1
		and int(pt.get("ally_initial", -1)) == 12
		and int(pt.get("reserve_count", -1)) == 15
		and int(tt0.get("initial", -1)) == 38,
		"P2-11: BattleResult.player_totals isolates player-own deployed troops from heroes, allied AI, and reserves while keeping team_totals intact",
		"pt=%s tt0=%s" % [str(pt), str(tt0)]
	)

	var hud: BattleHUD = BattleHUD.new()
	root.add_child(hud)
	hud.set_campaign_battle_mode(true)
	hud.show_result_modal(res, reg)
	var camp_txt: String = hud._result_summary.text
	hud.set_campaign_battle_mode(false)
	hud.show_result_modal(res, reg)
	var skir_txt: String = hud._result_summary.text
	hud.queue_free()
	_check(
		camp_txt.contains("我军生还 10/10")
		and camp_txt.contains("预估经验")
		and skir_txt.contains("获得经验"),
		"P2-11: BattleHUD result modal shows player-own 10/10 counts and labels XP as 预估经验 in campaign mode",
		"camp=%s" % camp_txt
	)


func _test_p2_12_tutorial_hold_battle_end_allows_player_wipeout(reg: DataRegistry) -> void:
	var setup: BattleSetup = _make_flat_battle_setup(18690)
	setup.add_squad(0, "aurelia_sergeant", 8, Vector2(0.0, 20.0), Vector2.UP, true)
	var bw: BattleWorld = BattleWorld.new()
	bw.initialize(setup, reg, false)
	var scen: TutorialBattleScenario = TutorialBattleScenario.new()
	scen.begin(bw, BattleSetup.load_tutorial_battle_config(), true)
	bw.step(0.05)
	var stayed_open_with_player_alive: bool = bw.hold_battle_end and not bw.battle_over
	for s in bw.squads[0].soldiers:
		s.alive = false
	bw.squads[0].refresh_cache()
	bw.step(0.05)
	_check(stayed_open_with_player_alive and bw.battle_over and bw.winner_team == 1,
		"P2-12: Staged tutorial hold_battle_end stays open with 0 enemies while player lives, but ends in defeat if player army is wiped out",
		"stayed=%s over=%s winner=%d" % [str(stayed_open_with_player_alive), str(bw.battle_over), bw.winner_team])


func _test_p2_13_mixed_squad_commander_badge_row(reg: DataRegistry) -> void:
	var setup: BattleSetup = _make_flat_battle_setup(18691)
	# Dominant count = aurelia_crossbowman (10), front-rank shield = aurelia_sergeant (4) -> commander soldier[0] is sergeant!
	var comp: Array[Dictionary] = [
		{"unit_id": "aurelia_crossbowman", "count": 10},
		{"unit_id": "aurelia_sergeant", "count": 4},
	]
	setup.add_squad(0, "aurelia_crossbowman", 14, Vector2(0.0, 20.0), Vector2.UP, true, "line", {}, "", 1.0, false, "", comp)
	setup.add_squad(1, "greystone_sergeant", 8, Vector2(0.0, -20.0), Vector2.DOWN, false)
	var bw: BattleWorld = BattleWorld.new()
	bw.initialize(setup, reg, false)
	var msq: SquadSim = bw.squads[0]
	var cmd_uid: String = msq.get_commander_unit_id()
	var res: BattleResult = bw.build_result()
	var sgt_cmd: bool = false
	var xbow_cmd: bool = true
	for row in res.squad_results:
		if int(row.get("team", -1)) != 0:
			continue
		var r_uid: String = String(row.get("unit_id", ""))
		if r_uid == "aurelia_sergeant":
			sgt_cmd = bool(row.get("is_commander", false))
		elif r_uid == "aurelia_crossbowman":
			xbow_cmd = bool(row.get("is_commander", false))
	_check(msq.unit_id == "aurelia_crossbowman" and cmd_uid == "aurelia_sergeant" and sgt_cmd and not xbow_cmd,
		"P2-13: Mixed-squad commander badge (★) is placed on the actual soldier.is_commander unit_id row, not the dominant sq.unit_id row",
		"sq_uid=%s cmd_uid=%s sgt_cmd=%s xbow_cmd=%s" % [msq.unit_id, cmd_uid, str(sgt_cmd), str(xbow_cmd)])


func _test_incapacitated_party_cannot_fight(reg: DataRegistry) -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "重伤测试团", 18692, reg)
	var ph: CampaignHero = cw.player.get_player_hero()
	cw.player.battle_heroes_pref = [ph.id]
	cw.player.battle_commander_hero_id = ph.id
	for st in cw.player.troops:
		st["wounded"] = int(st["count"])
	ph.resilient = false
	ph.wounded_days = 5.0
	ph.hp_ratio = 0.25

	var b: CampaignParty = cw.bandits[0]
	b.pos = cw.terrain.clamp_to_passable(cw.player.pos + Vector2(1.5, 0.0))

	_check(not cw.player.has_combat_capable_forces(),
		"Incapacitated guard: 0 ready troops + gravely wounded protagonist reports has_combat_capable_forces == false")

	var init_h: Dictionary = cw.get_initial_battle_heroes_for_player()
	var def_h: Dictionary = cw.player.build_default_deployed_heroes(3)
	var val_h: Dictionary = cw.player.validate_deployed_heroes([ph.id], ph.id, 3, true)
	_check(
		(init_h["hero_ids"] as Array).is_empty()
		and (def_h["hero_ids"] as Array).is_empty()
		and (val_h["hero_ids"] as Array).is_empty(),
		"Incapacitated guard: gravely wounded hero is never auto-deployed or allowed to fight solo with 0 ready troops",
		"init=%s def=%s val=%s" % [str(init_h["hero_ids"]), str(def_h["hero_ids"]), str(val_h["hero_ids"])]
	)

	var ichk: Dictionary = cw.get_intercept_check(b.id)
	var setup_blocked: BattleSetup = cw.prepare_encounter_battle(b.id, [], [ph.id], ph.id, true)
	_check(not bool(ichk.get("ok", true)) and setup_blocked == null,
		"Incapacitated guard: overworld intercept check and prepare_encounter_battle both refuse battle when 0 ready troops + all heroes gravely wounded",
		"ichk=%s setup=%s" % [str(ichk), str(setup_blocked)])

	var modal: CampaignBattleGroupModal = CampaignBattleGroupModal.new()
	root.add_child(modal)
	modal.open_encounter(cw, b, {})
	var fight_disabled: bool = modal._btn_fight.disabled
	var auto_disabled: bool = modal._btn_auto.disabled
	var retreat_enabled: bool = not modal._btn_retreat.disabled
	var summary_txt: String = modal._lbl_deploy_summary.text
	modal.queue_free()
	_check(fight_disabled and auto_disabled and retreat_enabled and summary_txt.contains("重伤"),
		"Incapacitated guard: BattleGroupModal disables Fight & Auto-Resolve, shows wounded notice, and keeps Retreat enabled",
		"fight_dis=%s auto_dis=%s retreat_en=%s summary=%s" % [str(fight_disabled), str(auto_disabled), str(retreat_enabled), summary_txt])

	# Recovery restores combat capability
	ph.resilient = true
	ph.wounded_days = 0.0
	ph.hp_ratio = 1.0
	_check(cw.player.has_combat_capable_forces() and bool(cw.get_intercept_check(b.id).get("ok", false)),
		"Incapacitated guard: healed protagonist restores combat capability")
