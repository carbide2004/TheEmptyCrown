extends SceneTree
## Headless verification for v0.18 Track 2A:
## - Mount & Blade troop scales (garrisons, lords, village recruits, battle size default)
## - Skill-driven player party limit (Leadership 0.65 + Steward 0.75 + boosted perks)
## - Settlement dungeons (deposit/withdraw, NPC auto-transfer, conquest liberation, peace release, save/load)
## - Real-time lord/town economy & granary siege starvation

var _passed: int = 0
var _failed: int = 0


func _initialize() -> void:
	_test_mb_scales_and_party_limit()
	_test_dungeon_transfers_liberation_and_peace()
	_test_granary_supply_and_siege_starvation()
	_test_lord_real_economy_and_save_roundtrip()
	_test_battle_size_and_reinforcement_waves()
	print("SUMMARY: %d / %d PASSED (%d FAILED)" % [_passed, _passed + _failed, _failed])
	quit(0 if _failed == 0 else 1)


func _check(cond: bool, label: String, detail: String = "") -> void:
	if cond:
		_passed += 1
		print("[PASS] %s%s" % [label, (" — " + detail) if not detail.is_empty() else ""])
	else:
		_failed += 1
		printerr("[FAIL] %s%s" % [label, (" — " + detail) if not detail.is_empty() else ""])


func _test_mb_scales_and_party_limit() -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	_check(cw.start_new_campaign("aurelia", "空冕生态测试团", 18001), "Start campaign succeeds")
	_check(cw.get_battle_size_limit() == 600, "Default battle size limit is 600", "got=%d" % cw.get_battle_size_limit())

	var town: CampaignSettlement = cw.get_settlement("aurelia_capital")
	var castle: CampaignSettlement = cw.get_settlement("aurelia_keep_1")
	var vil: CampaignSettlement = cw.get_settlement("aurelia_vil_1")
	var cl_vil: CampaignSettlement = cw.get_settlement("crownlands_vil_1")

	var t_gar: int = town.get_garrison_total()
	var c_gar: int = castle.get_garrison_total()
	_check(t_gar >= 240 and t_gar <= 340 and cw.garrison.capacity(cw, town) == 480 and cw.garrison.prisoner_capacity(cw, town) == 90,
		"Town garrison & dungeon scaled to M&B proportions", "init=%d cap=%d pcap=%d" % [t_gar, cw.garrison.capacity(cw, town), cw.garrison.prisoner_capacity(cw, town)])
	_check(c_gar >= 140 and c_gar <= 200 and cw.garrison.capacity(cw, castle) == 260 and cw.garrison.prisoner_capacity(cw, castle) == 50,
		"Castle garrison & dungeon scaled to M&B proportions", "init=%d cap=%d pcap=%d" % [c_gar, cw.garrison.capacity(cw, castle), cw.garrison.prisoner_capacity(cw, castle)])
	_check(vil.recruits_max >= 14 and vil.recruits_max <= 22 and cl_vil.recruits_max >= 8 and cl_vil.recruits_max <= 12,
		"Village recruit pools scaled cleanly", "reg=%d crown=%d" % [vil.recruits_max, cl_vil.recruits_max])

	var king: CampaignParty = cw.get_lord("lord_aurelia_1")
	var vassal: CampaignParty = cw.get_lord("lord_aurelia_5")
	_check(king != null and king.target_troop_count >= 175 and king.target_troop_count <= 210 and king.get_total_troops() == king.target_troop_count,
		"Sovereign king commands 175..210 troops", "king=%d" % (king.target_troop_count if king != null else -1))
	_check(vassal != null and vassal.target_troop_count >= 78 and vassal.target_troop_count <= 105,
		"Standard vassal commands 78..105 troops", "vassal=%d" % (vassal.target_troop_count if vassal != null else -1))

	# Fresh player starts lean, then grows strongly via Leadership + Steward + Perks
	var start_lim: int = cw.player.get_party_limit(cw.rules, cw.get_player_modifiers())
	_check(start_lim >= 38 and start_lim <= 56, "Fresh Day-1 player party limit stays lean", "start_lim=%d" % start_lim)

	var ph: CampaignHero = cw.player.get_player_hero()
	ph.skills["leadership"] = 100
	ph.skills["steward"] = 100
	cw.player.renown = 0
	var lim_skills_only: int = cw.player.get_party_limit(cw.rules, cw.get_player_modifiers())
	var lim_fallback: int = cw.player.get_party_limit(cw.rules)
	_check(lim_skills_only == 36 + 140 and lim_fallback == 36 + 140,
		"100 Leadership + 100 Steward grants +140 party limit (both SkillSystem and fallback)",
		"mods=%d fallback=%d" % [lim_skills_only, lim_fallback])

	ph.select_perk("leadership", 25, "ldr_25_b", cw.skill_data)
	ph.select_perk("leadership", 75, "ldr_75_a", cw.skill_data)
	ph.select_perk("steward", 50, "stw_50_b", cw.skill_data)
	ph.select_perk("steward", 75, "stw_75_b", cw.skill_data)
	var lim_with_perks: int = cw.player.get_party_limit(cw.rules, cw.get_player_modifiers())
	_check(lim_with_perks == 36 + 140 + 92,
		"Party-limit perks add +92 (+12/+25/+20/+35) for 268 base before renown",
		"got=%d" % lim_with_perks)


func _test_dungeon_transfers_liberation_and_peace() -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "地牢测试团", 18002)
	var town: CampaignSettlement = cw.get_settlement("aurelia_capital")
	cw.diplomacy.set_status("vassal", "aurelia", cw.get_current_day())
	cw.conquest.grant_player_fief(cw, town)
	cw.player.pos = town.pos

	# 1. Player deposit & withdraw troop prisoners
	cw.player.add_prisoners("frostmarch_recruit", 12, 50)
	var dep: Dictionary = cw.garrison.deposit_prisoner(cw, town.id, "frostmarch_recruit", 8)
	_check(bool(dep.get("ok", false)) and town.get_prisoner_total() == 8 and cw.player.get_total_prisoners() == 4,
		"Player deposits prisoners into owned town dungeon", "dungeon=%d party=%d" % [town.get_prisoner_total(), cw.player.get_total_prisoners()])
	var wdr: Dictionary = cw.garrison.withdraw_prisoner(cw, town.id, "frostmarch_recruit", 3)
	_check(bool(wdr.get("ok", false)) and town.get_prisoner_total() == 5 and cw.player.get_total_prisoners() == 7,
		"Player withdraws prisoners back from town dungeon", "dungeon=%d party=%d" % [town.get_prisoner_total(), cw.player.get_total_prisoners()])

	# 2. Captive lord deposited into dungeon stays locked off map until peace
	var enemy_lord: CampaignParty = cw.get_lord("lord_frostmarch_2")
	var elh: CampaignHero = enemy_lord.get_primary_lord_hero()
	cw.diplomacy.declare_war("aurelia", "frostmarch", cw.get_current_day(), "地牢和约测试")
	cw._defeat_lord(enemy_lord, false)
	cw.diplomacy.captive_lords.append({
		"party_id": enemy_lord.id, "hero_id": elh.id, "name_zh": elh.name_zh,
		"faction_id": "frostmarch", "level": elh.level, "day": cw.get_current_day(),
	})
	var dep_l: Dictionary = cw.garrison.deposit_captive_lord(cw, town.id, 0)
	_check(bool(dep_l.get("ok", false)) and cw.garrison.is_lord_in_any_dungeon(cw, enemy_lord.id) and cw.diplomacy.captive_lords.is_empty(),
		"Captive enemy lord transfers cleanly into settlement dungeon")
	var timer_before: float = enemy_lord.respawn_timer_hours
	cw._step_lords(12.0)
	_check(is_equal_approx(enemy_lord.respawn_timer_hours, timer_before),
		"Dungeon-held lord does not tick respawn timer while imprisoned")

	# Peace treaty releases enemy dungeon lords automatically
	var peace_terms: Dictionary = cw.diplomacy.make_peace("aurelia", "frostmarch", cw.get_current_day())
	cw.announce_peace("aurelia", "frostmarch", peace_terms)
	_check(not cw.garrison.is_lord_in_any_dungeon(cw, enemy_lord.id) and town.dungeon_lords.is_empty(),
		"Peace treaty automatically releases captive enemy lords from dungeons")

	# 3. NPC lord prisoner auto-transfer on friendly town visit (respecting cap & ransoming excess)
	var friendly_lord: CampaignParty = cw.get_lord("lord_aurelia_2")
	town.garrison_prisoners.clear()
	town.add_dungeon_prisoners("greystone_tribesman", 85, 90) # 5 slots remaining
	friendly_lord.prisoners.clear()
	friendly_lord.add_prisoners("frostmarch_recruit", 10, 30)
	var gold_before: int = friendly_lord.gold
	var deposited_n: int = cw.garrison.transfer_npc_prisoners(cw, friendly_lord, town)
	_check(deposited_n == 5 and town.get_prisoner_total() == 90 and friendly_lord.get_total_prisoners() == 0 and friendly_lord.gold > gold_before,
		"NPC lord fills town dungeon up to cap, ransoms excess, and earns gold",
		"dep=%d cap_used=%d left=%d gold_gain=%d" % [deposited_n, town.get_prisoner_total(), friendly_lord.get_total_prisoners(), friendly_lord.gold - gold_before])

	# 4. Conquest liberation frees dungeon troops into player party & grants +15 relation with freed lord
	var enemy_fort: CampaignSettlement = cw.get_settlement("frostmarch_keep_1")
	cw.diplomacy.declare_war("aurelia", "frostmarch", cw.get_current_day(), "破狱解放测试")
	var ally_captive: CampaignParty = cw.get_lord("lord_aurelia_3")
	var alh: CampaignHero = ally_captive.get_primary_lord_hero()
	cw._defeat_lord(ally_captive, false)
	enemy_fort.add_dungeon_prisoners("aurelia_militia", 6, 50)
	enemy_fort.add_dungeon_lord({
		"lord_id": ally_captive.id, "name_zh": alh.name_zh,
		"faction_id": "aurelia", "level": alh.level, "day": cw.get_current_day(),
	})
	var rel_before: int = cw.lord_relations.get_relation(ally_captive.id)
	var troops_before: int = cw.player.get_total_troops()
	var cap_res: Dictionary = cw.transfer_settlement(enemy_fort.id, "aurelia", cw.player.id, "player_siege")
	var lib: Dictionary = cap_res.get("liberated", {}) as Dictionary
	_check(bool(cap_res.get("ok", false))
		and enemy_fort.get_prisoner_total() == 0 and enemy_fort.dungeon_lords.is_empty()
		and int(lib.get("freed_troops", 0)) == 6 and cw.player.get_total_troops() > troops_before
		and cw.lord_relations.get_relation(ally_captive.id) == rel_before + 15,
		"Conquest liberates dungeon troops into player party and grants +15 relation with freed lord",
		"freed=%d troops=%d->%d rel=%d->%d" % [int(lib.get("freed_troops", 0)), troops_before, cw.player.get_total_troops(), rel_before, cw.lord_relations.get_relation(ally_captive.id)])


func _test_granary_supply_and_siege_starvation() -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "粮仓围城测试团", 18003)
	var town: CampaignSettlement = cw.get_settlement("aurelia_capital")
	var castle: CampaignSettlement = cw.get_settlement("aurelia_keep_1")

	_check(town.food_store > 0.0 and town.food_store_max > 0.0 and cw.garrison.get_granary_days(cw, town) >= 12.0,
		"Town granary initializes with multi-day siege reserve",
		"store=%.1f/%.1f days=%.1f" % [town.food_store, town.food_store_max, cw.garrison.get_granary_days(cw, town)])

	# Peacetime town granary refill consumes real market food packs
	town.food_store = town.food_store_max * 0.5
	var mkt_food_before: int = 0
	for fid in CampaignGarrison.GRANARY_FOOD_PRIORITY:
		mkt_food_before += town.get_market_stock(fid)
	cw.garrison.daily_tick(cw, 2)
	var mkt_food_after: int = 0
	for fid in CampaignGarrison.GRANARY_FOOD_PRIORITY:
		mkt_food_after += town.get_market_stock(fid)
	_check(mkt_food_after < mkt_food_before and town.food_store > town.food_store_max * 0.5,
		"Town garrison daily refill draws real food units from town market_stock",
		"mkt_food=%d->%d store=%.1f/%.1f" % [mkt_food_before, mkt_food_after, town.food_store, town.food_store_max])

	# Castle with all bound villages raided cannot refill its granary
	castle.food_store = castle.food_store_max * 0.5
	var store_mid: float = castle.food_store
	for v in cw.settlements:
		if v.kind == "village" and v.bound_to == castle.id:
			v.raided_until_hour = cw.campaign_hours + 100.0
	cw.garrison.daily_tick(cw, 3)
	_check(castle.food_store < store_mid,
		"Castle with all bound villages raided loses granary food and gets no village refill",
		"store=%.1f->%.1f" % [store_mid, castle.food_store])

	# Siege granary drain vs starvation attrition
	var fort: CampaignSettlement = cw.get_settlement("frostmarch_keep_1")
	cw.diplomacy.set_status("vassal", "aurelia", cw.get_current_day())
	cw.diplomacy.declare_war("aurelia", "frostmarch", cw.get_current_day(), "绝粮测试")
	cw.player.add_troops("aurelia_levy", 60)
	cw.player.pos = fort.pos
	cw.lords.clear()
	var s_res: Dictionary = cw.sieges.start(cw, fort.id)
	_check(bool(s_res.get("ok", false)), "Start siege on enemy castle succeeds")
	fort.garrison_troops = [{"unit_id": "frostmarch_recruit", "count": 200, "wounded": 0, "xp": 0}]
	fort.food_store = fort.food_store_max
	var g_before_fed: int = fort.get_garrison_total()
	var f_before_fed: float = fort.food_store
	cw.garrison.daily_tick(cw, 4)
	cw.sieges.daily_tick(cw)
	var loss_fed: int = g_before_fed - fort.get_garrison_total()
	_check(fort.food_store < f_before_fed and loss_fed > 0 and loss_fed <= 3,
		"Besieged fort with food drains granary and suffers only light skirmish attrition",
		"food=%.1f->%.1f loss=%d" % [f_before_fed, fort.food_store, loss_fed])

	# Empty granary -> starvation kicks in (8% heavy loss + wounded + starvation log)
	fort.food_store = 0.0
	var g_before_starve: int = fort.get_garrison_total()
	var log_before: int = cw.event_log.size()
	cw.sieges.daily_tick(cw)
	var loss_starve: int = g_before_starve - fort.get_garrison_total()
	var wounded_starve: int = fort.get_garrison_total() - fort.get_garrison_ready()
	_check(loss_starve + wounded_starve >= 12 and loss_starve > loss_fed and cw.event_log.size() > log_before,
		"Empty granary triggers heavy siege starvation attrition, wounded troops, and starvation log",
		"lost=%d wounded=%d (vs fed_loss=%d)" % [loss_starve, wounded_starve, loss_fed])


func _test_lord_real_economy_and_save_roundtrip() -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "领主经济测试团", 18004)
	var town: CampaignSettlement = cw.get_settlement("aurelia_capital")
	var lord: CampaignParty = cw.get_lord("lord_aurelia_1")

	# Prepare lord with war loot (trade goods) and empty food rations visiting friendly town
	lord.inventory.clear()
	lord.food_partial_rations.clear()
	lord.add_item("greystone_iron", 4)
	lord.gold = 3000
	lord.target_settlement_id = town.id
	lord.pos = town.pos
	var iron_before: int = town.get_market_stock("greystone_iron")
	var food_stock_before: int = 0
	for fspec in cw.item_catalog.get_food_items():
		food_stock_before += town.get_market_stock(String(fspec["id"]))
	var gold_before: int = lord.gold

	cw._replenish_lord_troops(lord)

	var iron_after: int = town.get_market_stock("greystone_iron")
	var food_stock_after: int = 0
	for fspec in cw.item_catalog.get_food_items():
		food_stock_after += town.get_market_stock(String(fspec["id"]))
	_check(iron_after == iron_before + 4 and lord.get_item_count("greystone_iron") == 0,
		"Lord sells non-food war loot directly into town market_stock",
		"town_iron=%d->%d" % [iron_before, iron_after])
	_check(food_stock_after < food_stock_before and lord.get_total_food_rations(cw.item_catalog) >= 150.0,
		"Lord buys real food packs from town market_stock to provision army",
		"town_food=%d->%d lord_rations=%.1f gold=%d->%d" % [food_stock_before, food_stock_after, lord.get_total_food_rations(cw.item_catalog), gold_before, lord.gold])

	# Castle granary draw when lord visits friendly castle
	var castle: CampaignSettlement = cw.get_settlement("aurelia_keep_1")
	castle.food_store = castle.food_store_max
	var lord2: CampaignParty = cw.get_lord("lord_aurelia_2")
	lord2.inventory.clear()
	lord2.food_partial_rations.clear()
	lord2.target_settlement_id = castle.id
	lord2.pos = castle.pos
	var c_store_before: float = castle.food_store
	cw._replenish_lord_troops(lord2)
	_check(castle.food_store < c_store_before and lord2.get_total_food_rations(cw.item_catalog) > 20.0,
		"Lord visiting friendly castle draws rations from castle granary surplus",
		"castle_store=%.1f->%.1f lord_rations=%.1f" % [c_store_before, castle.food_store, lord2.get_total_food_rations(cw.item_catalog)])

	# Save/load round-trip preserves dungeon & granary fields, and legacy save backfills granary
	town.add_dungeon_prisoners("valgard_recruit", 7, 90)
	town.add_dungeon_lord({"lord_id": "lord_valgard_2", "name_zh": "测试俘虏", "faction_id": "valgard", "level": 6, "day": 2})
	town.food_store = 123.5
	var saved: Dictionary = JSON.parse_string(JSON.stringify(cw.to_dict())) as Dictionary
	var loaded: CampaignWorld = CampaignWorld.new()
	_check(loaded.load_from_dict(saved, cw.registry), "Save round-trip loads cleanly")
	var lt: CampaignSettlement = loaded.get_settlement(town.id)
	_check(lt.get_prisoner_total() == 7 and lt.dungeon_lords.size() == 1 and is_equal_approx(lt.food_store, 123.5),
		"Dungeon prisoners, dungeon lords, and granary store round-trip cleanly",
		"p=%d dl=%d store=%.1f" % [lt.get_prisoner_total(), lt.dungeon_lords.size(), lt.food_store])

	var legacy: Dictionary = saved.duplicate(true)
	for s_dict in (legacy["settlements"] as Array):
		(s_dict as Dictionary).erase("garrison_prisoners")
		(s_dict as Dictionary).erase("dungeon_lords")
		(s_dict as Dictionary).erase("food_store")
		(s_dict as Dictionary).erase("food_store_max")
	var leg_loaded: CampaignWorld = CampaignWorld.new()
	_check(leg_loaded.load_from_dict(legacy, cw.registry)
		and leg_loaded.get_settlement(town.id).food_store_max > 0.0
		and leg_loaded.get_settlement(town.id).get_prisoner_total() == 0,
		"Legacy save without dungeon/granary fields loads cleanly and auto-initializes granary")


func _test_battle_size_and_reinforcement_waves() -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "增援波次测试团", 18005)
	var prev_limit: int = GameSession.get_battle_size_limit()
	GameSession.set_battle_size_limit(400)
	_check(cw.get_battle_size_limit() == 400, "CampaignWorld.get_battle_size_limit reflects GameSession preset (400)")

	# 1. Large field encounter exceeding battle_size_limit (400): ~301 Team 0 vs ~300 Team 1 (incl. mixed squad + hero)
	cw.player.troops.clear()
	cw.player.add_troops("aurelia_levy", 180)
	cw.player.add_troops("aurelia_sergeant", 120)
	var mixed_groups: Array[Dictionary] = [{
		"unit_id": "aurelia_levy",
		"count": 300,
		"formation_id": "line",
		"composition": [
			{"unit_id": "aurelia_levy", "count": 180},
			{"unit_id": "aurelia_sergeant", "count": 120},
		],
	}]
	var foe: CampaignParty = cw.get_lord("lord_frostmarch_1")
	cw.diplomacy.declare_war("aurelia", "frostmarch", cw.get_current_day(), "大战场增援测试")
	foe.troops.clear()
	foe.add_troops("frostmarch_recruit", 180)
	foe.add_troops("frostmarch_longbowman", 120)
	foe.pos = cw.player.pos + Vector2(1.0, 0.0)
	var foe_expected: int = foe.get_ready_troops() + (1 if foe.get_primary_lord_hero() != null and foe.get_primary_lord_hero().alive else 0)
	var player_expected: int = 301 # 300 troops + 1 player hero
	var setup: BattleSetup = cw.prepare_encounter_battle(foe.id, mixed_groups)
	_check(setup != null, "Large encounter BattleSetup builds cleanly")
	if setup != null:
		var init_t0: int = 0
		var init_t1: int = 0
		var has_t0_hero: bool = false
		var has_t1_hero: bool = false
		for sp: Dictionary in setup.squads:
			if int(sp["team"]) == 0:
				init_t0 += int(sp["count"])
				if bool(sp.get("is_hero", false)):
					has_t0_hero = true
			else:
				init_t1 += int(sp["count"])
				if bool(sp.get("is_hero", false)):
					has_t1_hero = true
		var wave_t0: int = 0
		var wave_t1: int = 0
		var max_wave_sz: int = 0
		for team_k: int in [0, 1]:
			for w_var: Variant in (setup.reinforcement_waves.get(team_k, []) as Array):
				var w_sum: int = 0
				for sp_w: Dictionary in (w_var as Array):
					w_sum += int(sp_w.get("count", 0))
				max_wave_sz = maxi(max_wave_sz, w_sum)
				if team_k == 0:
					wave_t0 += w_sum
				else:
					wave_t1 += w_sum
		_check(init_t0 + init_t1 == 400 and has_t0_hero and has_t1_hero,
			"Initial deployment respects battle_size_limit=400 and preserves heroes on field",
			"init=%d+%d=%d h0=%s h1=%s" % [init_t0, init_t1, init_t0 + init_t1, str(has_t0_hero), str(has_t1_hero)])
		_check(wave_t0 > 0 and wave_t1 > 0 and init_t0 + wave_t0 == player_expected and init_t1 + wave_t1 == foe_expected and max_wave_sz <= 140,
			"Overflow troops split cleanly into <=140-soldier reinforcement waves with zero troop loss",
			"t0=%d+%d/%d t1=%d+%d/%d max_wave=%d" % [init_t0, wave_t0, player_expected, init_t1, wave_t1, foe_expected, max_wave_sz])

	# 2. Town siege with 300 garrison deploys template cap initially and queues excess into Team 1 reinforcement waves
	GameSession.set_battle_size_limit(600)
	var fort: CampaignSettlement = cw.get_kingdom_capital("frostmarch")
	cw.diplomacy.set_status("vassal", "aurelia", cw.get_current_day())
	cw.lords.clear()
	cw.player.troops.clear()
	cw.player.add_troops("aurelia_sergeant", 80)
	cw.player.pos = fort.pos
	fort.garrison_troops = [
		{"unit_id": "frostmarch_recruit", "count": 200, "wounded": 0, "xp": 0},
		{"unit_id": "frostmarch_longbowman", "count": 100, "wounded": 0, "xp": 0},
	]
	var s_res: Dictionary = cw.sieges.start(cw, fort.id)
	var sid: String = String(s_res.get("siege_id", ""))
	var siege: Dictionary = cw.sieges.get_by_id(sid)
	siege["state"] = "assault_ready"
	var siege_setup: BattleSetup = cw.prepare_siege_assault(sid)
	_check(siege_setup != null, "300-garrison town siege setup builds cleanly")
	if siege_setup != null:
		var t1_init: int = 0
		for sp: Dictionary in siege_setup.squads:
			if int(sp["team"]) == 1:
				t1_init += int(sp["count"])
		var t1_waves: int = 0
		for w_var: Variant in (siege_setup.reinforcement_waves.get(1, []) as Array):
			for sp_w: Dictionary in (w_var as Array):
				t1_waves += int(sp_w.get("count", 0))
		var tmpl_cap: int = int(SiegeLayout.get_template(fort.battle_template)["max_defenders"])
		_check(t1_init == tmpl_cap and t1_waves == 300 - tmpl_cap,
			"Siege assault deploys template defender cap and routes remaining garrison into Team 1 reinforcement waves",
			"init=%d waves=%d cap=%d" % [t1_init, t1_waves, tmpl_cap])

	GameSession.set_battle_size_limit(prev_limit)
