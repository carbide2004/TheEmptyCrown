extends SceneTree

var _passed: int = 0
var _failed: int = 0


func _init() -> void:
	print("=========================================================================")
	print("  CALARDIA v0.10.0 ATTRIBUTES, 12 SKILLS, PERKS & STRATEGIC ITEMS SUITE ")
	print("=========================================================================")

	_test_1_data_schema_and_categories()
	_test_2_attributes_focus_learning_rate_and_caps()
	_test_3_perks_mutual_exclusivity_and_tactics_squad_cap()
	_test_4_party_roles_and_companion_xp_routing()
	_test_5_cavalry_costs_without_warhorse_gating()
	_test_6_dynamic_market_supply_demand_and_trade_hints()
	_test_7_carry_weight_overweight_food_variety_and_herd()
	_test_8_battle_skill_modifiers_and_registry_immutability()
	_test_9_legacy_v09_save_migration_and_v2_roundtrip()
	_test_10_adversarial_edge_cases_and_deep_hooks()
	_test_11_anti_arbitrage_morale_cap_perks_vision_and_captain_xp()
	_test_12_legacy_item_cost_and_market_migration()
	_test_13_commander_tactics_ai_takeover_unlocks()

	print("\n=========================================================================")
	print("  SUMMARY: %d / %d PASSED (%d FAILED)" % [_passed, _passed + _failed, _failed])
	print("=========================================================================")
	quit(0 if _failed == 0 else 1)


func _test_12_legacy_item_cost_and_market_migration() -> void:
	var ok: bool = true
	for inventory in [{"steppe_pony": 2, "solari_charger": 6}, {"solari_charger": 6, "steppe_pony": 2}]:
		var party: CampaignParty = CampaignParty.from_dict({
			"inventory": inventory,
			"inventory_avg_cost": {"steppe_pony": 50.0, "solari_charger": 150.0},
		})
		ok = _assert_true(party.get_item_count("riding_horse") == 8, "Legacy horses must merge to 8 horses") and ok
		ok = _assert_true(is_equal_approx(party.get_item_avg_cost("riding_horse"), 125.0), "Legacy horse cost must be (2*50+6*150)/8=125, independent of key order") and ok
		var restored: CampaignParty = CampaignParty.from_dict(party.to_dict())
		ok = _assert_true(restored.inventory == party.inventory and restored.inventory_avg_cost == party.inventory_avg_cost, "Migrated inventory/cost must survive another round-trip") and ok
	var town: CampaignSettlement = CampaignSettlement.from_dict({
		"market_stock": {"steppe_pony": 2, "solari_charger": 6, "riding_horse": 1, "desert_camel": 2, "pack_mule": 1, "spiced_wine": 3, "spiced_ale": 4},
		"market_target_stock": {"steppe_pony": 4, "solari_charger": 6, "riding_horse": 2, "desert_camel": 3, "pack_mule": 2, "spiced_wine": 2, "spiced_ale": 4},
	})
	ok = _assert_true(town.get_market_stock("riding_horse") == 9 and town.get_market_stock("pack_mule") == 3 and town.get_market_stock("spiced_ale") == 7, "Town stock must sum legacy and current item IDs") and ok
	ok = _assert_true(int(town.market_target_stock["riding_horse"]) == 12 and int(town.market_target_stock["pack_mule"]) == 5 and int(town.market_target_stock["spiced_ale"]) == 6, "Town target stock must sum legacy IDs") and ok
	for legacy_id in ItemCatalog.LEGACY_ITEM_IDS.keys():
		ok = _assert_true(not town.market_stock.has(legacy_id) and not town.market_target_stock.has(legacy_id), "Legacy item ID remained in town market") and ok
	var restored_town: CampaignSettlement = CampaignSettlement.from_dict(town.to_dict())
	ok = _assert_true(restored_town.market_stock == town.market_stock and restored_town.market_target_stock == town.market_target_stock, "Migrated town stock must be stable on reload") and ok
	ok = _assert_true(ItemCatalog.resolve_legacy_item_id("grain") == "grain", "Current item IDs must remain unchanged") and ok
	_record("Test 12 (Legacy Item Costs & Town Markets)", ok, "8 horses @125, key-order independence, merged market stock/targets, stable round-trips")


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


func _test_1_data_schema_and_categories() -> void:
	var ok: bool = true
	var sdata: Dictionary = SkillSystem.load_skill_data()
	var attrs: Array = sdata.get("attributes", []) as Array
	var skills: Dictionary = sdata.get("skills", {}) as Dictionary
	var roles: Array = sdata.get("party_roles", []) as Array

	ok = _assert_true(attrs.size() == 6, "Expected 6 attributes, got %d" % attrs.size()) and ok
	ok = _assert_true(skills.size() == 12, "Expected 12 skills, got %d" % skills.size()) and ok
	ok = _assert_true(roles.size() == 4, "Expected 4 party roles, got %d" % roles.size()) and ok

	var perk_ids: Dictionary = {}
	for a_var in attrs:
		var adef: Dictionary = a_var as Dictionary
		var askills: Array = adef.get("skills", []) as Array
		ok = _assert_true(askills.size() == 2, "Attribute %s must have 2 skills" % String(adef.get("id", ""))) and ok
	for sid in SkillSystem.SKILL_IDS:
		ok = _assert_true(skills.has(sid), "Missing skill %s" % sid) and ok
		var sdef: Dictionary = skills.get(sid, {}) as Dictionary
		var perks: Dictionary = sdef.get("perks", {}) as Dictionary
		for tier in SkillSystem.PERK_TIERS:
			var opts: Array = perks.get(str(tier), []) as Array
			ok = _assert_true(opts.size() == 2, "Skill %s tier %d must have 2 perk options" % [sid, tier]) and ok
			for o_var in opts:
				var pid: String = String((o_var as Dictionary).get("id", ""))
				ok = _assert_true(not pid.is_empty() and not perk_ids.has(pid), "Duplicate or empty perk id: %s" % pid) and ok
				perk_ids[pid] = true
	ok = _assert_true(perk_ids.size() == 72, "Expected 72 unique perks (12x3x2), got %d" % perk_ids.size()) and ok

	var cat: ItemCatalog = ItemCatalog.new()
	ok = _assert_true(cat.load_from_file(), "ItemCatalog failed to load data/items.json") and ok
	ok = _assert_true(cat.categories.size() == 3, "Expected exactly 3 item categories (food/trade/mount), got %d" % cat.categories.size()) and ok
	var food_items: Array[Dictionary] = cat.get_food_items()
	var trade_items: Array[Dictionary] = cat.get_trade_items()
	var mount_items: Array[Dictionary] = cat.get_mount_items()
	ok = _assert_true(food_items.size() >= 8, "Expected >=8 richer non-alcoholic foods, got %d" % food_items.size()) and ok
	ok = _assert_true(trade_items.size() >= 10, "Expected >=10 regional trade goods, got %d" % trade_items.size()) and ok
	ok = _assert_true(mount_items.size() == 2, "Expected 2 simplified mounts (mule + horse), got %d" % mount_items.size()) and ok

	# Verify ZERO alcohol in Food and alcohol IS in Trade Goods, and ZERO spoils category
	var food_alcohol: int = 0
	for fi in food_items:
		if String(fi.get("subkind", "")) == "alcohol" or String(fi.get("name_zh", "")).find("酒") >= 0:
			food_alcohol += 1
	var trade_alcohol: int = 0
	for ti in trade_items:
		if String(ti.get("subkind", "")) == "alcohol":
			trade_alcohol += 1
	ok = _assert_true(food_alcohol == 0, "Alcohol must NOT be in Food category (found %d)" % food_alcohol) and ok
	ok = _assert_true(trade_alcohol >= 2, "Alcohol must be in Trade Goods category (found %d)" % trade_alcohol) and ok
	_record("Test 1 (Data Schema: 6x12x72 Skills & 3-Cat Non-Alcoholic Food Items)", ok, "perks=%d, food=%d, trade=%d(alc=%d), mount=%d" % [
		perk_ids.size(), food_items.size(), trade_items.size(), trade_alcohol, mount_items.size()
	])


func _test_2_attributes_focus_learning_rate_and_caps() -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "技能测试团", 10001)
	var ph: CampaignHero = cw.player.get_player_hero()
	var ok: bool = true

	# Leveling from Lv.1 -> Lv.7: 6 levels -> 6 Focus points, 2 Attribute points (at Lv.3 and Lv.6)
	var lv_gained: int = 0
	for _i in range(6):
		var req: int = ph.get_xp_for_next_level(cw.hero_rules)
		lv_gained += ph.add_xp(req, cw.hero_rules)
	ok = _assert_true(lv_gained == 6 and ph.level == 7, "Expected Lv.7, got Lv.%d" % ph.level) and ok
	ok = _assert_true(ph.focus_points == 6, "Expected 6 focus points (1/lv), got %d" % ph.focus_points) and ok
	ok = _assert_true(ph.attribute_points == 2, "Expected 2 attribute points (every 3 lvs), got %d" % ph.attribute_points) and ok

	# Learning rate scales with Attribute & Focus and stops at hard cap
	var r_low: float = SkillSystem.get_learning_rate(1, 0, 10, cw.skill_rules)
	var r_mid: float = SkillSystem.get_learning_rate(3, 2, 10, cw.skill_rules)
	var r_high: float = SkillSystem.get_learning_rate(6, 4, 10, cw.skill_rules)
	ok = _assert_true(r_low < r_mid and r_mid < r_high, "Learning rate must increase with attr & focus: %.2f < %.2f < %.2f" % [r_low, r_mid, r_high]) and ok

	var soft_cap_1_0: float = SkillSystem.get_soft_cap(1, 0, cw.skill_rules)
	var hard_cap_1_0: float = SkillSystem.get_hard_cap(1, 0, cw.skill_rules)
	var r_over_soft: float = SkillSystem.get_learning_rate(1, 0, int(soft_cap_1_0) + 5, cw.skill_rules)
	var r_at_hard: float = SkillSystem.get_learning_rate(1, 0, int(hard_cap_1_0), cw.skill_rules)
	ok = _assert_true(r_over_soft < r_low and r_over_soft > 0.0, "Rate above soft cap should decay smoothly: %.2f" % r_over_soft) and ok
	ok = _assert_true(is_equal_approx(r_at_hard, 0.0), "Rate at hard cap must be 0.0, got %.3f" % r_at_hard) and ok

	# Learn-by-doing XP stops cleanly at hard cap and feeds Hero XP
	ph.attributes["cunning"] = 1
	ph.focus["scouting"] = 0
	ph.skills["scouting"] = int(hard_cap_1_0)
	var blocked_res: Dictionary = ph.add_skill_xp("scouting", 500.0, cw.skill_data, cw.hero_rules)
	ok = _assert_true(int(blocked_res["skill_levels_gained"]) == 0, "Should not gain skill levels past hard cap") and ok

	# Spending focus unlocks learning immediately
	var f_res: Dictionary = cw.spend_hero_focus_point(ph.id, "scouting")
	ok = _assert_true(bool(f_res.get("ok", false)) and ph.get_focus("scouting") == 1, "Focus spend failed") and ok
	var xp_before_h: int = ph.xp
	var lv_before_h: int = ph.level
	var unblocked_res: Dictionary = ph.add_skill_xp("scouting", 300.0, cw.skill_data, cw.hero_rules)
	ok = _assert_true(int(unblocked_res["skill_levels_gained"]) > 0, "Investing focus should unlock skill learning") and ok
	ok = _assert_true(ph.level > lv_before_h or ph.xp > xp_before_h, "Skill level-up should feed Hero XP") and ok

	# Clamp attribute at 10 and focus at 5
	ph.attributes["vigor"] = 10
	ph.attribute_points = 2
	ok = _assert_true(not ph.spend_attribute_point("vigor", cw.skill_rules), "Attribute must cap at 10") and ok
	ph.focus["prowess"] = 5
	ph.focus_points = 2
	ok = _assert_true(not ph.spend_focus_point("prowess", cw.skill_rules), "Focus must cap at 5") and ok

	_record("Test 2 (Attributes, Focus, Soft/Hard Caps & Learn-by-Doing XP)", ok, "rates=%.2f/%.2f/%.2f, hard_cap=%.0f" % [r_low, r_mid, r_high, hard_cap_1_0])


func _test_3_perks_mutual_exclusivity_and_tactics_squad_cap() -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "专精测试团", 10002)
	var ph: CampaignHero = cw.player.get_player_hero()
	var ok: bool = true

	# Cannot pick Lv.25 perk when skill < 25
	ph.skills["tactics"] = 20
	ok = _assert_true(not bool(cw.select_hero_perk(ph.id, "tactics", 25, "tac_25_a").get("ok", true)), "Should block perk below Lv.25") and ok
	ok = _assert_true(cw.get_max_battle_squads() == 6, "Base max battle squads should be 6") and ok

	# Reach Lv.50 -> pick tac_50_a -> max squads becomes 7, and tac_50_b is locked out
	ph.skills["tactics"] = 52
	var p50: Dictionary = cw.select_hero_perk(ph.id, "tactics", 50, "tac_50_a")
	ok = _assert_true(bool(p50.get("ok", false)), "Selecting tac_50_a failed") and ok
	ok = _assert_true(not bool(cw.select_hero_perk(ph.id, "tactics", 50, "tac_50_b").get("ok", true)), "Mutual exclusivity violated at Lv.50") and ok
	ok = _assert_true(cw.get_max_battle_squads() == 7, "Tactics Lv.50 perk should raise squad cap to 7, got %d" % cw.get_max_battle_squads()) and ok

	# Reach Lv.75 -> pick tac_75_a -> max squads becomes 8
	ph.skills["tactics"] = 78
	ok = _assert_true(bool(cw.select_hero_perk(ph.id, "tactics", 75, "tac_75_a").get("ok", false)), "Selecting tac_75_a failed") and ok
	ok = _assert_true(cw.get_max_battle_squads() == 8, "Tactics Lv.75 perk should raise squad cap to 8, got %d" % cw.get_max_battle_squads()) and ok

	# Steward Lv.50 & Leadership Lv.75 perks raise party limit & carry capacity
	var lim_before: int = cw.player.get_party_limit(cw.rules, cw.get_player_modifiers())
	var cap_before: float = cw.player.get_carry_capacity(cw.item_catalog, cw.get_player_modifiers())
	ph.skills["steward"] = 75
	cw.select_hero_perk(ph.id, "steward", 50, "stw_50_a")
	cw.select_hero_perk(ph.id, "steward", 75, "stw_75_b")
	ok = _assert_true(cw.player.get_party_limit(cw.rules, cw.get_player_modifiers()) > lim_before + 20, "Steward skill+perk should boost party limit") and ok
	ok = _assert_true(cw.player.get_carry_capacity(cw.item_catalog, cw.get_player_modifiers()) > cap_before + 400.0, "Steward skill+perks should boost carry weight") and ok

	_record("Test 3 (Milestone Perks, Exclusivity & Tactics 6->7->8 Squad Cap)", ok, "max_squads=6->7->8, carry=%.0f->%.0f" % [cap_before, cw.player.get_carry_capacity(cw.item_catalog, cw.get_player_modifiers())])


func _test_4_party_roles_and_companion_xp_routing() -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("solari", "职务测试团", 10003)
	var ok: bool = true

	var ph: CampaignHero = cw.player.get_player_hero()
	# Unassigned roles fall back to Player hero
	ok = _assert_true(cw.player.get_role_holder("surgeon") == ph, "Unassigned surgeon should default to player") and ok
	ok = _assert_true(cw.player.get_role_holder("quartermaster") == ph, "Unassigned quartermaster should default to player") and ok

	# Hire Tariq (Solari oasis town companion: Medicine 42, Steward 36)
	cw.player.gold = 2000
	var sol_town: CampaignSettlement = cw.get_settlement("solari_oasis")
	var tariq_id: String = ""
	for ch in sol_town.tavern_companions:
		if ch.id == "comp_tariq":
			tariq_id = ch.id
			break
	ok = _assert_true(not tariq_id.is_empty(), "Tariq should be in Solaris tavern") and ok
	var hire_r: Dictionary = cw.hire_tavern_companion(sol_town.id, tariq_id)
	ok = _assert_true(bool(hire_r.get("ok", false)), "Failed to hire Tariq") and ok

	var save_before: float = float(cw.get_player_modifiers()["wound_save_bonus"])
	var lim_before: int = cw.player.get_party_limit(cw.rules, cw.get_player_modifiers())
	ok = _assert_true(bool(cw.assign_party_role("surgeon", tariq_id).get("ok", false)), "Assign surgeon failed") and ok
	ok = _assert_true(bool(cw.assign_party_role("quartermaster", tariq_id).get("ok", false)), "Assign quartermaster failed") and ok
	var save_after: float = float(cw.get_player_modifiers()["wound_save_bonus"])
	var lim_after: int = cw.player.get_party_limit(cw.rules, cw.get_player_modifiers())
	ok = _assert_true(save_after > save_before + 0.05, "Tariq as Surgeon should raise wound_save_bonus (%.3f -> %.3f)" % [save_before, save_after]) and ok
	ok = _assert_true(lim_after > lim_before + 5, "Tariq as Quartermaster should raise party limit (%d -> %d)" % [lim_before, lim_after]) and ok

	# Daily well-fed tick routes Steward XP to Tariq (the Quartermaster), NOT player!
	var tariq: CampaignHero = cw.player.get_hero(tariq_id)
	var t_stw_xp0: float = tariq.get_skill_xp("steward")
	var t_stw_lv0: int = tariq.get_skill("steward")
	var p_stw_xp0: float = ph.get_skill_xp("steward")
	cw.bandits.clear()
	cw.bandit_templates = []
	cw.set_waiting_in_camp(true)
	cw.time_speed = 2.5
	for _i in range(65):
		cw.step(0.1)
	ok = _assert_true(tariq.get_skill("steward") > t_stw_lv0 or tariq.get_skill_xp("steward") > t_stw_xp0, "Quartermaster companion did not earn Steward XP") and ok
	ok = _assert_true(is_equal_approx(ph.get_skill_xp("steward"), p_stw_xp0), "Player should not steal Quartermaster Steward XP when companion assigned") and ok

	# Dismissing Tariq clears assigned roles cleanly back to player
	cw.dismiss_companion(tariq_id)
	ok = _assert_true(cw.player.get_role_holder("surgeon") == ph and cw.player.get_role_holder("quartermaster") == ph, "Dismissing companion must revert roles to player") and ok
	_record("Test 4 (Party Roles, Modifiers & Companion XP Routing)", ok, "wound_save=%.2f->%.2f, limit=%d->%d" % [save_before, save_after, lim_before, lim_after])


func _test_5_cavalry_costs_without_warhorse_gating() -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "骑兵费用测试团", 10004)
	var ok: bool = true

	# Remove ALL mounts from inventory -> confirm 0 warhorses
	cw.player.inventory.clear()
	cw.player.gold = 2000
	cw.player.troops = [{"unit_id": "aurelia_footman", "count": 4, "wounded": 0, "xp": 2000}]
	var mods: Dictionary = cw.get_player_modifiers()

	# Compare infantry vs cavalry upgrade gold cost from the SAME T3 footman
	var inf_cost: int = cw.player.get_upgrade_gold_cost("aurelia_footman", cw.registry, cw.rules, "aurelia_infantry", mods)
	var cav_cost: int = cw.player.get_upgrade_gold_cost("aurelia_footman", cw.registry, cw.rules, "aurelia_man_at_arms", mods)
	ok = _assert_true(cav_cost > inf_cost, "Cavalry upgrade (%d) must cost strictly more than infantry (%d)" % [cav_cost, inf_cost]) and ok

	# Upgrade to mounted heavy cavalry with ZERO warhorses in inventory -> MUST SUCCEED!
	var up_res: Dictionary = cw.upgrade_player_troop("aurelia_footman", "aurelia_man_at_arms", 2)
	ok = _assert_true(bool(up_res.get("ok", false)) and int(up_res["upgraded"]) == 2, "Cavalry upgrade must NOT be gated by warhorses!") and ok
	ok = _assert_true(int(up_res["gold_spent"]) == cav_cost * 2, "Cavalry upgrade gold mismatch") and ok

	# Verify mounted weekly upkeep is higher than infantry of same tier (T5 sergeant vs T5 knight)
	var ser_wage: int = CampaignParty.get_unit_weekly_wage(cw.registry.get_unit("aurelia_sergeant"), cw.rules)
	var knt_wage: int = CampaignParty.get_unit_weekly_wage(cw.registry.get_unit("aurelia_knight"), cw.rules)
	ok = _assert_true(knt_wage > ser_wage * 1.5, "Mounted knight upkeep (%d) must significantly exceed sergeant (%d)" % [knt_wage, ser_wage]) and ok

	# Verify mounted tavern hire cost applies cavalry_tavern_hire_mult
	var ash_town: CampaignSettlement = cw.get_settlement("ashland_ordu")
	var found_cav_merc: bool = false
	var base_t2: int = int((cw.rules["tavern_hire_costs"] as Dictionary)["2"])
	var base_t3: int = int((cw.rules["tavern_hire_costs"] as Dictionary)["3"])
	for offer in ash_town.tavern_mercenaries:
		var udef: Dictionary = cw.registry.get_unit(String(offer["unit_id"]))
		if bool(udef.get("mounted", false)):
			found_cav_merc = true
			var t: int = int(udef.get("tier", 2))
			var base_c: int = base_t2 if t == 2 else base_t3
			ok = _assert_true(int(offer["cost_per_unit"]) > base_c, "Mounted tavern hire (%d) should exceed base (%d)" % [int(offer["cost_per_unit"]), base_c]) and ok
	ok = _assert_true(found_cav_merc, "Expected mounted tavern mercenary in Ashland capital") and ok

	_record("Test 5 (Cavalry Higher Costs & Zero Warhorse Upgrade Gating)", ok, "up_inf=%d vs up_cav=%d, wage_inf=%d vs wage_cav=%d" % [inf_cost, cav_cost, ser_wage, knt_wage])


func _test_6_dynamic_market_supply_demand_and_trade_hints() -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "丝路商贸团", 10005)
	var ok: bool = true

	var aur: CampaignSettlement = cw.get_settlement("aurelia_capital")
	var sol: CampaignSettlement = cw.get_settlement("solari_oasis")
	var frs: CampaignSettlement = cw.get_settlement("frostmarch_citadel")
	var mods: Dictionary = cw.get_player_modifiers()

	# Regional price arbitrage: Solari Silk is cheaper to buy in Solari than sell in Aurelia/Frostmarch
	var silk_spec: Dictionary = cw.item_catalog.get_item("solari_silk")
	var buy_sol: int = sol.get_item_buy_price(silk_spec, cw.item_catalog, mods)
	var sell_aur: int = aur.get_item_sell_price(silk_spec, cw.item_catalog, mods)
	var buy_aur: int = aur.get_item_buy_price(silk_spec, cw.item_catalog, mods)
	ok = _assert_true(buy_sol < buy_aur, "Producer town (%d) must be cheaper than consumer town (%d)" % [buy_sol, buy_aur]) and ok
	ok = _assert_true(sell_aur > buy_sol, "Cross-kingdom trade route should be profitable (buy %d -> sell %d)" % [buy_sol, sell_aur]) and ok

	# Buying raises town price; selling lowers town price
	cw.player.gold = 5000
	var wine_spec: Dictionary = cw.item_catalog.get_item("aurelia_wine")
	var p_before_buy: int = aur.get_item_buy_price(wine_spec, cw.item_catalog, mods)
	var bres: Dictionary = cw.buy_item_from_town(aur.id, "aurelia_wine", 6)
	ok = _assert_true(bool(bres.get("ok", false)) and int(bres["bought"]) >= 4, "Bulk buy wine failed") and ok
	var p_after_buy: int = aur.get_item_buy_price(wine_spec, cw.item_catalog, mods)
	ok = _assert_true(p_after_buy > p_before_buy, "Buying should raise local price (%d -> %d)" % [p_before_buy, p_after_buy]) and ok

	var s_before_sell: int = frs.get_item_sell_price(wine_spec, cw.item_catalog, mods)
	var sres: Dictionary = cw.sell_item_to_town(frs.id, "aurelia_wine", cw.player.get_item_count("aurelia_wine"))
	ok = _assert_true(bool(sres.get("ok", false)) and int(sres["gold_earned"]) > int(bres["gold_spent"]), "Selling Aurelia wine in Frostmarch should yield profit!") and ok
	var s_after_sell: int = frs.get_item_sell_price(wine_spec, cw.item_catalog, mods)
	ok = _assert_true(s_after_sell < s_before_sell, "Selling should lower local price (%d -> %d)" % [s_before_sell, s_after_sell]) and ok

	# Anti-exploit: even at Trade Lv.100 + all Trade perks, sell_price < buy_price at same town/stock
	var ph: CampaignHero = cw.player.get_player_hero()
	ph.skills["trade"] = 100
	cw.select_hero_perk(ph.id, "trade", 25, "trd_25_b")
	cw.select_hero_perk(ph.id, "trade", 50, "trd_50_a")
	cw.select_hero_perk(ph.id, "trade", 75, "trd_75_a")
	var max_mods: Dictionary = cw.get_player_modifiers()
	for spec in cw.item_catalog.items_list:
		var bp: int = aur.get_item_buy_price(spec, cw.item_catalog, max_mods)
		var sp: int = aur.get_item_sell_price(spec, cw.item_catalog, max_mods)
		ok = _assert_true(sp < bp, "Same-town arbitrage exploit on %s: sell %d >= buy %d" % [String(spec["id"]), sp, bp]) and ok

	# Trade skill price hints: hidden at Lv.6, shown with % at Lv.40+
	ph.skills["trade"] = 6
	ph.selected_perks.erase("trade")
	var h0: Dictionary = sol.get_price_hint(silk_spec, cw.item_catalog, true, cw.get_player_modifiers())
	ok = _assert_true(not bool(h0["show"]), "Price hints should be hidden below Trade Lv.15") and ok
	ph.skills["trade"] = 45
	var h2: Dictionary = sol.get_price_hint(silk_spec, cw.item_catalog, true, cw.get_player_modifiers())
	ok = _assert_true(bool(h2["show"]) and String(h2["tier"]) == "good" and String(h2["label_zh"]).find("%") >= 0, "Trade Lv.45 should show green %% hint in producer town: %s" % str(h2)) and ok

	_record("Test 6 (Dynamic Supply/Demand Pricing, Anti-Exploit & Trade Hints)", ok, "silk_sol=%d->aur=%d, wine_buy=%d->%d" % [buy_sol, sell_aur, p_before_buy, p_after_buy])


func _test_7_carry_weight_overweight_food_variety_and_herd() -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("valgard", "后勤驮畜测试团", 10006)
	var ok: bool = true
	var p: CampaignParty = cw.player
	var mods: Dictionary = cw.get_player_modifiers()

	# Base speed without overweight
	var spd_normal: float = p.get_map_speed(cw.registry, 1.0, cw.item_catalog, mods)
	ok = _assert_true(not p.is_overweight(cw.item_catalog, mods), "Starter party should not be overweight") and ok

	# Overload with heavy timber -> overweight slows party!
	p.add_item("frostmarch_timber", 40) # 600 weight
	ok = _assert_true(p.is_overweight(cw.item_catalog, mods), "Party with 40 timber should be overweight") and ok
	var spd_heavy: float = p.get_map_speed(cw.registry, 1.0, cw.item_catalog, mods)
	ok = _assert_true(spd_heavy < spd_normal - 0.5, "Overweight must slow map speed (%.2f -> %.2f)" % [spd_normal, spd_heavy]) and ok

	# Buy pack mules -> increases carry capacity and clears overweight
	p.add_item("pack_mule", 6) # +630 carry
	ok = _assert_true(not p.is_overweight(cw.item_catalog, mods), "Pack mules should restore carry capacity") and ok
	var spd_pack: float = p.get_map_speed(cw.registry, 1.0, cw.item_catalog, mods)
	ok = _assert_true(spd_pack > spd_heavy + 0.4, "Clearing overweight via mules should restore speed") and ok

	# Footmen on Horses (Valgard has 100% foot troops!) -> riding horses boost speed
	p.inventory.clear()
	var spd_foot: float = p.get_map_speed(cw.registry, 1.0, cw.item_catalog, mods)
	p.add_item("riding_horse", 15)
	var spd_mounted_foot: float = p.get_map_speed(cw.registry, 1.0, cw.item_catalog, mods)
	ok = _assert_true(spd_mounted_foot > spd_foot + 0.5, "Riding mounts must boost foot army speed (%.2f -> %.2f)" % [spd_foot, spd_mounted_foot]) and ok

	# Herd penalty guard: hoarding 90 mules slows party down!
	p.add_item("pack_mule", 90)
	var spd_herd: float = p.get_map_speed(cw.registry, 1.0, cw.item_catalog, mods)
	ok = _assert_true(spd_herd < spd_mounted_foot - 0.5, "Excessive herd must apply herd penalty (%.2f -> %.2f)" % [spd_mounted_foot, spd_herd]) and ok

	# Balanced food variety consumption across 5 varieties
	p.inventory.clear()
	p.food_partial_rations.clear()
	for fid in ["grain", "bread", "cheese", "dates", "cured_venison"]:
		p.add_item(fid, 1)
	ok = _assert_true(p.get_food_variety_count(cw.item_catalog) == 5, "Expected 5 food varieties") and ok
	var fed: bool = p.consume_food(10.0, cw.item_catalog)
	ok = _assert_true(fed and p.get_food_variety_count(cw.item_catalog) == 5, "Balanced daily consumption should preserve all 5 varieties on day 1") and ok

	_record("Test 7 (Carry Weight, Overweight, Foot Mounts, Herd & Food Variety)", ok, "foot=%.2f, mounted_foot=%.2f, herd=%.2f, over=%.2f" % [spd_foot, spd_mounted_foot, spd_herd, spd_heavy])


func _test_8_battle_skill_modifiers_and_registry_immutability() -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "战场技能加成团", 10007)
	var ok: bool = true

	var base_ser_hp: float = float(cw.registry.get_unit("aurelia_sergeant")["hp"])
	var base_xbow_ammo: int = int(cw.registry.get_unit("aurelia_crossbowman")["ammo"])
	var base_knt_chg: float = float(cw.registry.get_unit("aurelia_knight")["charge_bonus"])

	var ph: CampaignHero = cw.player.get_player_hero()
	ph.skills["infantry_tactics"] = 80
	ph.skills["riding_combat"] = 80
	ph.skills["ranged_command"] = 80
	cw.select_hero_perk(ph.id, "infantry_tactics", 75, "inf_75_a")
	cw.select_hero_perk(ph.id, "riding_combat", 75, "rid_75_b")
	cw.select_hero_perk(ph.id, "ranged_command", 25, "rng_25_a")

	cw.player.troops = [
		{"unit_id": "aurelia_sergeant", "count": 10, "wounded": 0, "xp": 0},
		{"unit_id": "aurelia_crossbowman", "count": 10, "wounded": 0, "xp": 0},
		{"unit_id": "aurelia_knight", "count": 6, "wounded": 0, "xp": 0},
	]
	var setup: BattleSetup = cw.prepare_encounter_battle(cw.bandits[0].id, [
		{"unit_id": "aurelia_sergeant", "count": 10, "formation_id": "shield_wall", "is_commander": false},
		{"unit_id": "aurelia_crossbowman", "count": 10, "formation_id": "loose", "is_commander": false},
		{"unit_id": "aurelia_knight", "count": 6, "formation_id": "wedge", "is_commander": false},
	])
	var bw: BattleWorld = BattleWorld.new()
	ok = _assert_true(bw.initialize(setup, cw.registry, true), "BattleWorld init failed") and ok

	for sq in bw.squads:
		if sq.team != 0 or sq.is_hero_squad:
			continue
		if sq.unit_id == "aurelia_sergeant":
			ok = _assert_true(float(sq.unit_def["hp"]) > base_ser_hp * 1.20, "Infantry skill+perk did not boost HP (%.1f vs %.1f)" % [float(sq.unit_def["hp"]), base_ser_hp]) and ok
		elif sq.unit_id == "aurelia_crossbowman":
			ok = _assert_true(int(sq.unit_def["ammo"]) >= base_xbow_ammo + 10, "Ranged skill+perk did not boost ammo (%d vs %d)" % [int(sq.unit_def["ammo"]), base_xbow_ammo]) and ok
		elif sq.unit_id == "aurelia_knight":
			ok = _assert_true(float(sq.unit_def["charge_bonus"]) > base_knt_chg * 1.35, "Riding skill+perk did not boost charge (%.1f vs %.1f)" % [float(sq.unit_def["charge_bonus"]), base_knt_chg]) and ok

	# DataRegistry must NEVER be mutated
	ok = _assert_true(is_equal_approx(float(cw.registry.get_unit("aurelia_sergeant")["hp"]), base_ser_hp), "DataRegistry sergeant HP was mutated!") and ok
	ok = _assert_true(int(cw.registry.get_unit("aurelia_crossbowman")["ammo"]) == base_xbow_ammo, "DataRegistry crossbow ammo was mutated!") and ok
	_record("Test 8 (Battle Tactical Modifiers & DataRegistry Immutability)", ok, "infantry/ranged/cavalry bonuses live, registry clean")


func _test_9_legacy_v09_save_migration_and_v2_roundtrip() -> void:
	var ok: bool = true
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "旧档迁移测试", 10008)
	var base_snap: Dictionary = cw.to_dict()

	# Craft a synthetic v0.9 legacy save payload
	var legacy_snap: Dictionary = base_snap.duplicate(true)
	legacy_snap["schema_version"] = 1
	var lp: Dictionary = legacy_snap["player"] as Dictionary
	lp.erase("inventory")
	lp.erase("food_partial_rations")
	lp.erase("party_roles")
	lp["gold"] = 500
	lp["food_inventory"] = {"grain": 28.0, "spiced_wine": 24.0}
	lp["loot_items"] = [{"name_zh": "旧版银杯", "value": 120, "count": 2}]
	lp["heroes"] = [{
		"id": "hero_player",
		"name_zh": "老档团长",
		"title_zh": "佣兵团长",
		"faction_id": "aurelia",
		"role": "heavy_cavalry",
		"mounted": true,
		"sprite_unit_id": "aurelia_man_at_arms",
		"is_player": true,
		"level": 5,
		"xp": 40,
		"stat_points": 3,
		"vigor": 4,
		"martial": 5,
		"leadership": 3,
		"medicine": 2,
		"alive": true,
		"resilient": true,
	}]
	for s_var in (legacy_snap["settlements"] as Array):
		var sd: Dictionary = s_var as Dictionary
		sd.erase("market_stock")
		sd.erase("market_target_stock")
		sd["market_food_stock"] = {"grain": 5, "spiced_wine": 3}

	var cw_mig: CampaignWorld = CampaignWorld.new()
	ok = _assert_true(cw_mig.load_from_dict(legacy_snap), "Legacy v0.9 save failed to load") and ok
	# Loot liquidated into gold (500 + 240 = 740)
	ok = _assert_true(cw_mig.player.gold == 740, "Legacy loot_items should convert to gold (expected 740, got %d)" % cw_mig.player.gold) and ok
	# spiced_wine migrated to trade good spiced_ale, grain migrated to food
	ok = _assert_true(cw_mig.player.get_item_count("spiced_ale") >= 2, "Legacy spiced_wine should migrate to trade spiced_ale") and ok
	ok = _assert_true(cw_mig.player.get_food_rations_for("grain", cw_mig.item_catalog) >= 27.5, "Legacy grain rations lost") and ok
	# Hero migrated from 4-stat -> 6 attributes + 12 skills + focus/attr points
	var mh: CampaignHero = cw_mig.player.get_player_hero()
	ok = _assert_true(mh != null and mh.get_skill("prowess") >= 40 and mh.get_skill("leadership") >= 30 and mh.focus_points == 3, "Legacy hero migration failed") and ok
	# Towns got full 3-category markets
	var m_town: CampaignSettlement = cw_mig.get_settlement("aurelia_capital")
	ok = _assert_true(m_town.get_market_stock("aurelia_wine") > 0 and m_town.get_market_stock("pack_mule") > 0, "Legacy town did not initialize 3-category market") and ok

	# v2 Round-trip with Perks, Party Roles, Partial Food, Market Stocks
	mh.skills["tactics"] = 55
	cw_mig.select_hero_perk(mh.id, "tactics", 50, "tac_50_a")
	cw_mig.player.add_item("aurelia_warhorse", 2) # Legacy mount ID -> migrates cleanly to riding_horse
	cw_mig.player.consume_food(5.0, cw_mig.item_catalog)
	var v2_snap: Dictionary = cw_mig.to_dict()
	var cw_v2: CampaignWorld = CampaignWorld.new()
	ok = _assert_true(cw_v2.load_from_dict(v2_snap), "v2 round-trip load failed") and ok
	var mh2: CampaignHero = cw_v2.player.get_player_hero()
	ok = _assert_true(mh2.has_perk("tac_50_a") and cw_v2.get_max_battle_squads() == 7, "v2 perk / squad cap lost on reload") and ok
	ok = _assert_true(cw_v2.player.get_item_count("riding_horse") == 2, "Legacy mount ID should migrate to riding_horse on reload") and ok
	ok = _assert_true(is_equal_approx(cw_v2.player.get_total_food_rations(cw_v2.item_catalog), cw_mig.player.get_total_food_rations(cw_mig.item_catalog)), "v2 partial food rations lost on reload") and ok

	_record("Test 9 (Legacy v0.9 Save Migration & v2 Lossless Round-Trip)", ok, "gold=500+240, wine->trade, hero=6x12, v2=ok")


func _test_10_adversarial_edge_cases_and_deep_hooks() -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "边界抗压测试团", 10010)
	var ok: bool = true
	var aur: CampaignSettlement = cw.get_settlement("aurelia_capital")
	var ph: CampaignHero = cw.player.get_player_hero()

	# 1. Invalid inputs to trade, roles, perks
	ok = _assert_true(not bool(cw.buy_item_from_town(aur.id, "grain", 0).get("ok", true)), "Buy 0 must fail") and ok
	ok = _assert_true(not bool(cw.buy_item_from_town(aur.id, "grain", -3).get("ok", true)), "Buy negative must fail") and ok
	ok = _assert_true(not bool(cw.buy_item_from_town(aur.id, "nonexistent_item", 1).get("ok", true)), "Buy unknown must fail") and ok
	ok = _assert_true(not bool(cw.sell_item_to_town(aur.id, "solari_silk", 1).get("ok", true)), "Sell unowned must fail") and ok
	ok = _assert_true(not bool(cw.assign_party_role("invalid_role", ph.id).get("ok", true)), "Invalid role must fail") and ok
	ok = _assert_true(not bool(cw.assign_party_role("scout", "ghost_hero").get("ok", true)), "Missing hero role must fail") and ok
	ok = _assert_true(not bool(cw.select_hero_perk(ph.id, "tactics", 25, "wrong_perk_id").get("ok", true)), "Wrong perk id must fail") and ok

	# 2. Opened partial food pack cannot be sold as a whole pack; starvation returns false cleanly
	cw.player.inventory.clear()
	cw.player.food_partial_rations.clear()
	cw.player.add_item("grain", 1) # 14 rations
	ok = _assert_true(cw.player.consume_food(3.0, cw.item_catalog), "Consuming 3 rations from 14 should succeed") and ok
	ok = _assert_true(cw.player.get_item_count("grain") == 0 and cw.player.get_food_rations_for("grain", cw.item_catalog) > 10.5, "Partial pack buffer mismatch") and ok
	ok = _assert_true(not bool(cw.sell_item_to_town(aur.id, "grain", 1).get("ok", true)), "Cannot sell an opened partial pack as whole pack") and ok
	cw.player.food_partial_rations.clear()
	ok = _assert_true(not cw.player.consume_food(5.0, cw.item_catalog), "Consuming from empty food inventory must return false") and ok

	# 3. Buying more than stock/gold clamps cleanly and never produces negative gold or stock
	cw.player.gold = 95
	var stock_pre: int = aur.get_market_stock("grain")
	var clamp_buy: Dictionary = cw.buy_item_from_town(aur.id, "grain", 999)
	ok = _assert_true(bool(clamp_buy.get("ok", false)) and cw.player.gold >= 0 and aur.get_market_stock("grain") >= 0 and int(clamp_buy["bought"]) <= stock_pre, "Bulk buy over gold/stock leaked negative values") and ok

	# 4. Scouting terrain slowdown reduction accelerates snow/desert movement
	var snow_feat: Dictionary = {"biome": "snow", "height": 5.2, "forest_density": 0.70, "move_speed_mult": 0.68}
	ph.skills["scouting"] = 0
	var spd_no_scout: float = cw.player.get_map_speed(cw.registry, 0.68, cw.item_catalog, cw.get_player_modifiers(), snow_feat)
	ph.skills["scouting"] = 75
	cw.select_hero_perk(ph.id, "scouting", 25, "sct_25_a")
	cw.select_hero_perk(ph.id, "scouting", 50, "sct_50_b")
	var spd_hi_scout: float = cw.player.get_map_speed(cw.registry, 0.68, cw.item_catalog, cw.get_player_modifiers(), snow_feat)
	ok = _assert_true(spd_hi_scout > spd_no_scout + 0.8, "Scouting + perks should mitigate rough snow/forest slowdown (%.2f -> %.2f)" % [spd_no_scout, spd_hi_scout]) and ok

	# 5. Daily Drill grants passive XP to low-tier troops and Drill XP to leader
	ph.skills["drill"] = 55
	cw.select_hero_perk(ph.id, "drill", 25, "drl_25_a")
	cw.select_hero_perk(ph.id, "drill", 50, "drl_50_a")
	cw.player.troops = [
		{"unit_id": "aurelia_levy", "count": 10, "wounded": 0, "xp": 0},
		{"unit_id": "aurelia_footman", "count": 5, "wounded": 0, "xp": 0},
	]
	cw.player.add_item("grain", 10)
	cw.bandits.clear()
	cw.bandit_templates = []
	cw.set_waiting_in_camp(true)
	cw.time_speed = 2.5
	for _d in range(65):
		cw.step(0.1)
	ok = _assert_true(int(cw.player.get_troop_stack("aurelia_levy")["xp"]) > 200, "Daily drill did not train T1 levies") and ok
	ok = _assert_true(int(cw.player.get_troop_stack("aurelia_footman")["xp"]) > 50, "Drill Lv.50 perk did not train T3 footmen") and ok

	# 6. Engineering siege ladder climb speed modifier live inside BattleWorld
	var s_params: BattleSceneParams = BattleSceneParams.create_siege_default(777)
	var s_setup: BattleSetup = BattleSetup.create_from_params(s_params)
	var bw_base: BattleWorld = BattleWorld.new()
	bw_base.initialize(s_setup, cw.registry, false)
	var test_s: SoldierSim = bw_base.squads[0].soldiers[0]
	var spd_lad_base: float = bw_base._compute_soldier_max_speed(test_s, 4.5, false, 0.0, 0.0, 0.0, true, 0.0)
	s_setup.team_modifiers[0] = {"siege_ladder_speed_mult": 1.65}
	var bw_eng: BattleWorld = BattleWorld.new()
	bw_eng.initialize(s_setup, cw.registry, false)
	var spd_lad_eng: float = bw_eng._compute_soldier_max_speed(bw_eng.squads[0].soldiers[0], 4.5, false, 0.0, 0.0, 0.0, true, 0.0)
	ok = _assert_true(spd_lad_eng > spd_lad_base * 1.5, "Engineering ladder speed modifier did not apply (%.2f -> %.2f)" % [spd_lad_base, spd_lad_eng]) and ok

	_record("Test 10 (Adversarial Edge Cases: Partial Food, Clamp, Scout, Drill & Siege Eng)", ok, "scout=%.2f->%.2f, ladder=%.2f->%.2f" % [spd_no_scout, spd_hi_scout, spd_lad_base, spd_lad_eng])


func _test_11_anti_arbitrage_morale_cap_perks_vision_and_captain_xp() -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "深度回归审计团", 10011)
	var ok: bool = true
	var ph: CampaignHero = cw.player.get_player_hero()
	var aur: CampaignSettlement = cw.get_settlement("aurelia_capital")
	var sol: CampaignSettlement = cw.get_settlement("solari_oasis")

	# 1. Exhaustive same-town buy-then-sell anti-arbitrage & zero flip-XP check across ALL items at max Trade
	ph.skills["trade"] = 100
	cw.select_hero_perk(ph.id, "trade", 25, "trd_25_b")
	cw.select_hero_perk(ph.id, "trade", 50, "trd_50_a")
	cw.select_hero_perk(ph.id, "trade", 75, "trd_75_a")
	cw.player.gold = 50000
	cw.player.inventory.clear()
	cw.player.inventory_avg_cost.clear()
	var max_flip_delta: int = -999999
	for spec in cw.item_catalog.items_list:
		var iid: String = String(spec["id"])
		for qty in [1, 3]:
			if aur.get_market_stock(iid) < qty:
				continue
			var g_before: int = cw.player.gold
			var bres: Dictionary = cw.buy_item_from_town(aur.id, iid, qty)
			var got_n: int = int(bres.get("bought", 0))
			if got_n > 0:
				cw.sell_item_to_town(aur.id, iid, got_n)
				var delta: int = cw.player.gold - g_before
				max_flip_delta = maxi(max_flip_delta, delta)
				ok = _assert_true(delta < 0, "Same-town buy+sell arbitrage exploit on %s (qty=%d): net=%+d" % [iid, got_n, delta]) and ok

	# Also confirm flipping at a loss grants ZERO Trade XP, while cross-kingdom profit DOES grant Trade XP
	ph.skills["trade"] = 20
	ph.skill_xp["trade"] = 0.0
	ph.selected_perks.erase("trade")
	var txp_before_flip: float = ph.get_skill_xp("trade")
	cw.buy_item_from_town(aur.id, "grain", 2)
	cw.sell_item_to_town(aur.id, "grain", 2)
	ok = _assert_true(is_equal_approx(ph.get_skill_xp("trade"), txp_before_flip), "Same-town flip at a loss should grant 0 Trade XP (got %.2f)" % ph.get_skill_xp("trade")) and ok

	var buy_silk: Dictionary = cw.buy_item_from_town(sol.id, "solari_silk", 2)
	var sell_silk: Dictionary = cw.sell_item_to_town(aur.id, "solari_silk", int(buy_silk.get("bought", 0)))
	ok = _assert_true(int(sell_silk.get("profit", 0)) > 0 and ph.get_skill_xp("trade") > txp_before_flip + 5.0, "Profitable cross-kingdom trade should earn Trade XP") and ok

	# 2. Leadership morale cap + ldr_75_b (>100) and save/load preservation
	ph.skills["leadership"] = 75
	cw.select_hero_perk(ph.id, "leadership", 75, "ldr_75_b")
	var mcap: float = cw.get_player_morale_cap()
	ok = _assert_true(mcap > 105.0, "Leadership 75 + ldr_75_b morale cap should exceed 105 (got %.1f)" % mcap) and ok
	cw.player.morale = 104.5
	var snap_m: Dictionary = cw.to_dict()
	var cw_m2: CampaignWorld = CampaignWorld.new()
	cw_m2.load_from_dict(snap_m, cw.registry)
	ok = _assert_true(cw_m2.player.morale > 104.0, "High Leadership morale (>100) was clamped on save/load (got %.1f)" % cw_m2.player.morale) and ok

	# 3. prowess_50_a lightly & gravely wounded deploy HP floor
	ph.skills["prowess"] = 55
	ph.resilient = true
	ph.hp_ratio = 0.30
	var floor_no_p: float = ph.get_deploy_start_hp_ratio(cw.hero_rules)
	cw.select_hero_perk(ph.id, "prowess", 50, "prowess_50_a")
	var floor_with_p: float = ph.get_deploy_start_hp_ratio(cw.hero_rules)
	ok = _assert_true(is_equal_approx(floor_no_p, 0.35) and is_equal_approx(floor_with_p, 0.50), "prowess_50_a lightly wounded floor mismatch: %.2f -> %.2f" % [floor_no_p, floor_with_p]) and ok

	# 4. eng_50_a rest morale bonus & eng_50_b siege morale +12%
	ph.skills["engineering"] = 55
	var m_base_rest: float = float(cw.get_player_modifiers().get("rest_morale_bonus", 0.0))
	cw.select_hero_perk(ph.id, "engineering", 50, "eng_50_a")
	var m_eng_rest: float = float(cw.get_player_modifiers().get("rest_morale_bonus", 0.0))
	ok = _assert_true(m_eng_rest > m_base_rest + 2.0, "eng_50_a should grant rest_morale_bonus") and ok

	ph.selected_perks.erase("engineering")
	cw.select_hero_perk(ph.id, "engineering", 50, "eng_50_b")
	var s_params: BattleSceneParams = BattleSceneParams.create_siege_default(456)
	var s_setup: BattleSetup = BattleSetup.create_from_params(s_params)
	var u0_id: String = String(s_setup.squads[0]["unit_id"])
	var base_u0_m: float = float(cw.registry.get_unit(u0_id)["morale_base"])
	s_setup.team_modifiers[0] = {"siege_morale_mult": 1.12}
	var bw_siege: BattleWorld = BattleWorld.new()
	bw_siege.initialize(s_setup, cw.registry, false)
	var siege_u0_m: float = float(bw_siege.squads[0].unit_def["morale_base"])
	var field_u0_m: float = float(BattleWorld._apply_team_modifiers_to_unit_def(cw.registry.get_unit(u0_id), {"siege_morale_mult": 1.12}, false)["morale_base"])
	ok = _assert_true(siege_u0_m > base_u0_m + 5.0 and is_equal_approx(field_u0_m, base_u0_m), "eng_50_b should boost morale in siege only (base=%.1f siege=%.1f field=%.1f)" % [base_u0_m, siege_u0_m, field_u0_m]) and ok

	# 5. Thrown weapon damage/AP perks + Ranged Hero perks
	ph.skills["ranged_command"] = 80
	cw.select_hero_perk(ph.id, "ranged_command", 50, "rng_50_a")
	cw.select_hero_perk(ph.id, "ranged_command", 75, "rng_75_b")
	var base_hus: Dictionary = cw.registry.get_unit("valgard_huscarl")
	var mod_hus: Dictionary = BattleWorld._apply_team_modifiers_to_unit_def(base_hus, cw.get_player_modifiers()["battle_bonuses"], false)
	ok = _assert_true(float(mod_hus["thrown_damage"]) > float(base_hus["thrown_damage"]) * 1.18, "Thrown damage did not scale with ranged perks") and ok
	ok = _assert_true(float(mod_hus["thrown_armor_pierce"]) > float(base_hus["thrown_armor_pierce"]) + 0.06, "Thrown AP did not scale with rng_50_a") and ok

	# 6. Scouting vision radius governs is_bandit_spotted()
	ph.skills["scouting"] = 0
	ph.selected_perks.erase("scouting")
	var dummy_b: CampaignParty = CampaignParty.new()
	dummy_b.id = "bandit_scout_probe"
	dummy_b.pos = cw.player.pos + Vector2(48.0, 0.0)
	var spotted_low: bool = cw.is_bandit_spotted(dummy_b)
	ph.skills["scouting"] = 60
	cw.select_hero_perk(ph.id, "scouting", 50, "sct_50_a")
	var spotted_hi: bool = cw.is_bandit_spotted(dummy_b)
	ok = _assert_true((not spotted_low) and spotted_hi, "Scouting vision should reveal 48m bandit only after upgrading Scouting") and ok
	var vision_r: float = cw.get_player_vision_radius()
	ok = _assert_true(cw.is_bandit_spotted(dummy_b, vision_r) == spotted_hi and cw.is_party_spotted(dummy_b, vision_r) == spotted_hi, "Cached vision must match the default party/bandit checks") and ok
	ok = _assert_true(not cw.is_bandit_spotted(dummy_b, 0.0) and cw.is_bandit_spotted(dummy_b, -1.0) == spotted_hi, "Zero vision must be honored; negative overrides must use default vision") and ok
	var battle_probe: OverworldBattle = OverworldBattle.new()
	battle_probe.id = "vision_battle_probe"
	var spot_mult: float = float(cw.rules.get("ai_battle_spot_mult", 1.35))
	battle_probe.pos = cw.player.pos + Vector2(vision_r * spot_mult - 0.1, 0.0)
	ok = _assert_true(cw.is_battle_spotted(battle_probe, vision_r) and not cw.is_battle_spotted(battle_probe, 0.0), "Cached battle visibility must preserve the battle spot multiplier") and ok
	battle_probe.pos.x += 0.2
	ok = _assert_true(not cw.is_battle_spotted(battle_probe, vision_r), "Battle beyond the scaled radius must remain hidden") and ok
	cw.player.target_battle_id = battle_probe.id
	ok = _assert_true(cw.is_battle_spotted(battle_probe, 0.0), "Explicitly targeted battles must remain visible with an override") and ok
	cw.player.target_battle_id = ""

	# 7. Companion Combat Captain XP routing + Tactics orderly retreat XP
	var frs_town: CampaignSettlement = cw.get_settlement("frostmarch_citadel")
	var verena_id: String = ""
	for ch in frs_town.tavern_companions:
		if ch.id == "comp_verena":
			verena_id = ch.id
			break
	if not verena_id.is_empty():
		cw.hire_tavern_companion(frs_town.id, verena_id)
	var verena: CampaignHero = cw.player.get_hero("comp_verena")
	ph.skills["ranged_command"] = 10
	ph.skills["tactics"] = 15
	ph.skill_xp["tactics"] = 0.0
	var v_rng_xp0: float = verena.get_skill_xp("ranged_command") if verena != null else 0.0
	var v_rng_lv0: int = verena.get_skill("ranged_command") if verena != null else 0
	var mock_squads: Dictionary = {
		"player_units": {"frostmarch_marksman": {"deployed": 10, "casualties": 1, "routed": 0, "kills": 8, "xp": 200}},
		"enemy_casualties": 8,
	}
	cw._award_battle_command_skill_xp({"bandit_strength": 150.0, "player_strength": 100.0}, mock_squads, {"wounded": 1}, false, true)
	ok = _assert_true(verena != null and (verena.get_skill("ranged_command") > v_rng_lv0 or verena.get_skill_xp("ranged_command") > v_rng_xp0), "Companion ranged captain should earn ranged_command XP from archer kills") and ok
	ok = _assert_true(ph.get_skill("tactics") > 15 or ph.get_skill_xp("tactics") > 0.0, "Orderly retreat with enemy casualties should grant Tactics XP") and ok

	_record("Test 11 (Anti-Arbitrage, Morale Cap, Perks, Vision & Captain XP)", ok, "max_flip=%d, mcap=%.1f, siege_m=%.1f->%.1f" % [max_flip_delta, mcap, base_u0_m, siege_u0_m])


func _test_13_commander_tactics_ai_takeover_unlocks() -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "战术接管测试团", 10013)
	var ok: bool = true

	# 1. Data-driven threshold curve from data/skills.json: <25 locked, 25->T2, 50->T3, 75->T4, 90->T5
	var i0: Dictionary = SkillSystem.get_ai_takeover_unlock_info(0, cw.skill_rules)
	var i24: Dictionary = SkillSystem.get_ai_takeover_unlock_info(24, cw.skill_rules)
	var i25: Dictionary = SkillSystem.get_ai_takeover_unlock_info(25, cw.skill_rules)
	var i49: Dictionary = SkillSystem.get_ai_takeover_unlock_info(49, cw.skill_rules)
	var i50: Dictionary = SkillSystem.get_ai_takeover_unlock_info(50, cw.skill_rules)
	var i75: Dictionary = SkillSystem.get_ai_takeover_unlock_info(75, cw.skill_rules)
	var i90: Dictionary = SkillSystem.get_ai_takeover_unlock_info(90, cw.skill_rules)
	ok = _assert_true(int(i0["tier"]) == 0 and int(i24["tier"]) == 0 and int(i24["next_req_level"]) == 25, "tactics < 25 must be locked") and ok
	ok = _assert_true(int(i25["tier"]) == 2 and int(i49["tier"]) == 2 and int(i25["next_req_level"]) == 50, "tactics 25..49 must unlock T2") and ok
	ok = _assert_true(int(i50["tier"]) == 3 and int(i50["next_req_level"]) == 75, "tactics 50..74 must unlock T3") and ok
	ok = _assert_true(int(i75["tier"]) == 4 and int(i75["next_req_level"]) == 90, "tactics 75..89 must unlock T4") and ok
	ok = _assert_true(int(i90["tier"]) == 5 and int(i90["next_tier"]) == 0, "tactics 90+ must unlock T5 max") and ok

	# 2. Campaign encounter uses appointed battle commander's tactics level
	var ph: CampaignHero = cw.player.get_player_hero()
	ph.skills["tactics"] = 10
	var comp: CampaignHero = CampaignHero.create_from_template({
		"id": "comp_tactician_probe",
		"name_zh": "军师测试员",
		"faction_id": "aurelia",
		"role": "heavy_infantry",
		"skills": {"tactics": 55, "prowess": 15},
	}, false)
	cw.player.heroes.append(comp)
	var b: CampaignParty = cw.bandits[0]
	var groups: Array[Dictionary] = cw.player.build_default_battle_groups(cw.registry, 6)

	var setup_locked: BattleSetup = cw.prepare_encounter_battle(b.id, groups, [ph.id], ph.id, true)
	ok = _assert_true(setup_locked != null and setup_locked.scene_params.team0_ai_takeover_tier == 0 and not setup_locked.scene_params.team0_ai_lock_reason_zh.is_empty(), "Low-tactics commander should lock AI takeover") and ok

	var setup_comp: BattleSetup = cw.prepare_encounter_battle(b.id, groups, [ph.id, comp.id], comp.id, true)
	ok = _assert_true(setup_comp != null and setup_comp.scene_params.team0_ai_takeover_tier == 3 and setup_comp.scene_params.team0_ai_lock_reason_zh.is_empty(), "High-tactics companion commander (Lv.55) should unlock T3 AI takeover") and ok

	var setup_no_hero: BattleSetup = cw.prepare_encounter_battle(b.id, groups, [], "", true)
	ok = _assert_true(setup_no_hero != null and setup_no_hero.scene_params.team0_ai_takeover_tier == 0, "Deploying 0 heroes must lock AI takeover") and ok

	# 3. Tutorial campaign grants temporary T2 override so Step 6 AI toggle never deadlocks
	var cw_tut: CampaignWorld = CampaignWorld.new()
	cw_tut.start_tutorial_campaign(cw.registry)
	var tb: CampaignParty = cw_tut.get_bandit("tutorial_bandits")
	var t_groups: Array[Dictionary] = cw_tut.player.build_default_battle_groups(cw_tut.registry, 6)
	var setup_tut: BattleSetup = cw_tut.prepare_encounter_battle(tb.id, t_groups)
	ok = _assert_true(setup_tut != null and setup_tut.scene_params.team0_ai_takeover_tier == 2, "Tutorial campaign should grant temporary T2 AI takeover") and ok

	_record("Test 13 (Commander Tactics -> Battle AI Takeover Unlocks)", ok, "0/24->lock, 25->T2, 50->T3, 75->T4, 90->T5, comp=T3, tut=T2")
