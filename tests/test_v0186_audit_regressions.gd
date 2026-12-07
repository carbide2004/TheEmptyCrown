extends SceneTree
## Regression suite verifying v0.18.6 Batch A (P0-1 ~ P0-6) & Batch B (P0-7, P1-14 ~ P1-16, P2-5 ~ P2-8) audit fixes.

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
