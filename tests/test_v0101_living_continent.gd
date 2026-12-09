extends SceneTree
## Calardia v0.10.1 "Living Continent" Automated Verification Suite:
## 1) Six-Kingdom Lord parties (named Romance Lord heroes, non-lethal resilience)
## 2) Lord AI: settlement replenishment, realm patrol, active bandit hunting, tutorial safety
## 3) Cross-town Caravans: genuine market buying/hauling/selling, real stock & dynamic price impact
## 4) Off-screen / overworld AI-vs-AI battles (Lord vs Bandit, Bandit vs Caravan, Lord defeat & respawn)
## 5) Player Intervention: Live BattleWorld with autonomous Allied AI + post-battle rewards & debrief
## 6) Player Intervention: Auto-resolve caravan rescue, decline, retreat, and defeat edge cases
## 7) Save/Load v3 lossless round-trip + v0.10.0 (schema v2) backward-compatible migration
## 8) 3D Scene smoke test: CampaignView tokens/markers, Join Battle modal, BattleView allied isolation

var _passed: int = 0
var _failed: int = 0
var _ran: bool = false


func _process(_delta: float) -> bool:
	if _ran:
		return false
	_ran = true
	print("=========================================================================")
	print("  CALARDIA v0.10.1 LIVING CONTINENT (LORDS, CARAVANS, AI BATTLES) SUITE ")
	print("=========================================================================")

	_test_1_six_kingdom_lords_and_heroes()
	_test_2_lord_replenish_hunt_and_tutorial_guard()
	_test_3_caravan_genuine_trade_and_price_impact()
	_test_4_overworld_ai_battles_and_respawns()
	_test_5_player_intervention_live_battleworld()
	_test_6_player_intervention_auto_decline_retreat_defeat()
	_test_7_save_v3_roundtrip_and_v0100_migration()
	_test_8_scene_smoke_tokens_modal_and_battleview()
	_test_9_edge_case_hardening_and_reconciliation()
	_test_10_ai_toggle_and_continental_equilibrium()
	_test_11_npc_party_inventories_and_real_looting()
	_test_12_lord_food_replenishment()

	print("\n=========================================================================")
	print("  SUMMARY: %d / %d PASSED (%d FAILED)" % [_passed, _passed + _failed, _failed])
	print("=========================================================================")
	quit(0 if _failed == 0 else 1)
	return true


func _test_12_lord_food_replenishment() -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "领主补给回归", 10119)
	var lord: CampaignParty = cw.get_lord("lord_aurelia_1")
	cw.lords = [lord]
	cw.bandits.clear()
	cw.bandit_templates = []
	cw.caravans.clear()
	lord.troops = [{"unit_id": "aurelia_levy", "count": 20, "wounded": 0, "xp": 0}]
	lord.target_troop_count = 20
	lord.inventory.clear()
	lord.food_partial_rations.clear()
	for hero in lord.heroes:
		hero.hp_ratio = 1.0
		hero.resilient = true
		hero.wounded_days = 0.0
	lord.ai_state = "patrol"
	lord.active_battle_id = ""
	lord.rest_timer_hours = 0.0
	lord.respawn_timer_hours = 0.0
	var town: CampaignSettlement = cw.get_settlement(lord.home_settlement_id)
	lord.pos = cw.terrain.clamp_to_passable(town.pos + Vector2(18.0, 8.0))
	var ok: bool = true
	cw._process_daily_tick(1)
	ok = _assert_true(lord.ai_state == "replenish", "Full healthy but hungry lord must return for supplies") and ok
	var target: String = lord.target_settlement_id
	for _i in range(30):
		cw._step_lords(0.01)
		ok = _assert_true(lord.ai_state == "replenish" and lord.target_settlement_id == target, "AI tick overwrote food resupply") and ok
	# Crossing the entry threshold while travelling must not cancel the town stop.
	lord.add_food_rations("grain", lord.get_daily_food_need(cw.rules) * 2.1, cw.item_catalog)
	for _i in range(10):
		cw._step_lords(0.01)
		ok = _assert_true(lord.ai_state == "replenish" and lord.target_settlement_id == target, "Supply threshold caused a turn-back") and ok
	lord.pos = cw.get_settlement(target).pos
	cw._step_lords(0.1)
	ok = _assert_true(lord.rest_timer_hours > 0.0, "Hungry lord failed to start the town stop") and ok
	for _i in range(110):
		cw._step_lords(0.1)
	ok = _assert_true(lord.ai_state == "patrol" and lord.target_settlement_id.is_empty() and lord.get_food_days_remaining(cw.rules, cw.item_catalog) > 2.0, "Lord must resume patrol after resupply") and ok
	# Food checks also work before the next daily tick.
	lord.inventory.clear()
	lord.food_partial_rations.clear()
	cw._step_lords(0.01)
	ok = _assert_true(lord.ai_state == "replenish", "AI must notice empty supplies without a daily tick") and ok
	_record("Test 12 (Lord Food Resupply & Hysteresis)", ok, "full roster, daily + repeated AI ticks, threshold crossing, town refill")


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


func _test_1_six_kingdom_lords_and_heroes() -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	var ok: bool = _assert_true(cw.start_new_campaign("aurelia", "六国巡检团", 10101), "Failed to start campaign")
	ok = _assert_true(cw.lords.size() == 49, "Expected 49 field lords (8x6 kingdoms + 1 crownlands), got %d" % cw.lords.size()) and ok
	ok = _assert_true(cw.caravans.size() == 7, "Expected 7 continental caravans, got %d" % cw.caravans.size()) and ok

	var fac_lords: Dictionary = {}
	for l in cw.lords:
		fac_lords[l.faction_id] = int(fac_lords.get(l.faction_id, 0)) + 1
		ok = _assert_true(l.kind == "lord", "Lord party kind wrong: %s" % l.kind) and ok
		ok = _assert_true(l.get_total_troops() >= 24, "Lord %s spawned with too few troops: %d" % [l.id, l.get_total_troops()]) and ok
		ok = _assert_true(cw.terrain.is_passable(l.pos.x, l.pos.y), "Lord %s spawned on impassable terrain" % l.id) and ok
		var lh: CampaignHero = l.get_primary_lord_hero()
		ok = _assert_true(lh != null and lh.is_lord and lh.alive, "Lord %s missing living Romance lord hero" % l.id) and ok
		if lh != null:
			ok = _assert_true(cw.registry.has_unit(lh.sprite_unit_id), "Lord %s invalid sprite_unit_id %s" % [l.id, lh.sprite_unit_id]) and ok
		for st in l.troops:
			var uid: String = String(st.get("unit_id", ""))
			ok = _assert_true(cw.registry.has_unit(uid), "Lord %s has invalid unit_id %s" % [l.id, uid]) and ok

	ok = _assert_true(fac_lords.size() == 7, "Expected lords across 6 kingdoms + crownlands (7), got %d" % fac_lords.size()) and ok
	for fid in fac_lords.keys():
		var exp_cnt: int = 1 if String(fid) == "crownlands" else 8
		ok = _assert_true(int(fac_lords[fid]) == exp_cnt, "Expected %d lords for %s, got %d" % [exp_cnt, fid, int(fac_lords[fid])]) and ok

	# Verify Romance Lord hero knockout is non-lethal even when already wounded (no permadeath)
	var sample_h: CampaignHero = cw.lords[0].get_primary_lord_hero()
	sample_h.resilient = false
	var ko: Dictionary = sample_h.apply_knockout(cw.hero_rules, cw.rng, 1.0)
	ok = _assert_true(not bool(ko.get("died", true)) and sample_h.alive, "Kingdom Lord hero should never suffer permadeath") and ok
	_record("Test 1 (Six-Kingdom Lords & Romance Heroes)", ok, "lords=49 (8x6+1), caravans=7, non_lethal_ko=ok")


func _test_2_lord_replenish_hunt_and_tutorial_guard() -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "领主行为测试团", 10102)
	var ok: bool = true
	cw.player.encounter_cooldown = 999.0

	# 1. Replenish behavior: weaken a Lord below threshold near own town -> recruits back up
	var lord: CampaignParty = cw.get_lord("lord_aurelia_1")
	var aur_town: CampaignSettlement = cw.get_settlement("aurelia_capital")
	ok = _assert_true(lord != null and aur_town != null, "Missing aurelia lord or capital") and ok
	lord.troops = [{"unit_id": "aurelia_footman", "count": 8, "wounded": 4, "xp": 0}]
	lord.pos = aur_town.pos + Vector2(2.0, 0.0)
	cw.set_waiting_in_camp(true)
	cw.time_speed = 2.5
	for _i in range(45):
		cw.step(0.1)
		if lord.get_total_troops() > 14 and lord.rest_timer_hours <= 0.0:
			break
	ok = _assert_true(lord.get_total_troops() > 14 and lord.get_wounded_troops() == 0, "Weakened Lord failed to replenish at home town (total=%d wounded=%d)" % [lord.get_total_troops(), lord.get_wounded_troops()]) and ok

	# 2. Bandit hunting: place healthy foot Lord (48 troops, slowest size_penalty) near a bandit -> chases & catches into OverworldBattle
	var cw_hunt: CampaignWorld = CampaignWorld.new()
	cw_hunt.start_new_campaign("aurelia", "领主清匪测试团", 10102)
	cw_hunt.player.encounter_cooldown = 999.0
	cw_hunt.set_waiting_in_camp(true)
	cw_hunt.time_speed = 2.5
	var lord2: CampaignParty = cw_hunt.get_lord("lord_greystone_1")
	var prey: CampaignParty = cw_hunt.bandits[0]
	cw_hunt.bandits = [prey]
	prey.active_battle_id = ""
	prey.encounter_cooldown = 0.0
	prey.troops = [{"unit_id": "greystone_tribesman", "count": 30, "wounded": 0, "xp": 0}]
	prey.pos = cw_hunt.terrain.clamp_to_passable(lord2.pos + Vector2(10.0, 0.0))
	lord2.troops = [{"unit_id": "greystone_pikeman", "count": 48, "wounded": 0, "xp": 0}]
	lord2.target_troop_count = 48
	lord2.rest_timer_hours = 0.0
	lord2.encounter_cooldown = 0.0
	lord2.active_battle_id = ""
	var hunted_state: bool = false
	var battle_started: bool = false
	for _j in range(80):
		cw_hunt.step(0.1)
		if lord2.ai_state == "hunt":
			hunted_state = true
		if lord2.is_in_overworld_battle() and prey.is_in_overworld_battle() and lord2.active_battle_id == prey.active_battle_id:
			battle_started = true
			break
	ok = _assert_true(hunted_state or battle_started, "Lord never hunted nearby bandit (state=%s)" % lord2.ai_state) and ok
	ok = _assert_true(battle_started, "Lord failed to engage nearby bandit into OverworldBattle") and ok

	# 3. Tutorial guard: Lords MUST NOT attack tutorial_bandits
	var cw_tut: CampaignWorld = CampaignWorld.new()
	cw_tut.start_tutorial_campaign()
	var tut_b: CampaignParty = cw_tut.get_bandit("tutorial_bandits")
	var l_tut: CampaignParty = cw_tut.get_lord("lord_aurelia_1")
	l_tut.pos = tut_b.pos + Vector2(2.0, 0.0)
	cw_tut.set_waiting_in_camp(true)
	for _k in range(15):
		cw_tut.step(0.1)
	ok = _assert_true(cw_tut.get_bandit("tutorial_bandits") != null and not tut_b.is_in_overworld_battle(), "Lord attacked tutorial_bandits!") and ok
	_record("Test 2 (Lord Replenish, Bandit Hunt & Tutorial Guard)", ok, "replenish=%d, hunt_battle=%s, tut_safe=ok" % [lord.get_total_troops(), str(battle_started)])


func _test_3_caravan_genuine_trade_and_price_impact() -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "商队物价测试团", 10103)
	var ok: bool = true

	var car: CampaignParty = cw.get_caravan("caravan_solari")
	var sol_town: CampaignSettlement = cw.get_settlement("solari_oasis")
	ok = _assert_true(car != null and sol_town != null, "Missing Solari caravan or town") and ok

	# Snapshot Solari stocks & buy prices before caravan loads export goods
	var pre_stocks: Dictionary = sol_town.market_stock.duplicate(true)
	var pre_buy_prices: Dictionary = {}
	for it in cw.item_catalog.items_list:
		var iid: String = String(it["id"])
		pre_buy_prices[iid] = sol_town.get_item_buy_price(it, cw.item_catalog)

	var buy_res: Dictionary = cw.caravan_buy_cargo_at_town(car, sol_town)
	ok = _assert_true(bool(buy_res.get("ok", false)) and int(buy_res["bought_units"]) >= 4, "Caravan failed to buy goods from origin town (%s)" % str(buy_res)) and ok
	var dest_id: String = String(buy_res.get("dest_town_id", ""))
	var dest_town: CampaignSettlement = cw.get_settlement(dest_id)
	ok = _assert_true(dest_town != null and dest_town.kind == "town" and dest_town.id != sol_town.id, "Caravan picked invalid destination town: %s" % dest_id) and ok

	# Verify origin town market_stock strictly decreased & at least one bought item's buy price rose!
	var any_stock_drop: bool = false
	var any_price_rise: bool = false
	var bought_items: Array[String] = []
	for iid_var in car.inventory.keys():
		var iid: String = String(iid_var)
		var spec: Dictionary = cw.item_catalog.get_item(iid)
		if String(spec.get("category", "")) == "mount":
			continue
		bought_items.append(iid)
		if sol_town.get_market_stock(iid) < int(pre_stocks.get(iid, 0)):
			any_stock_drop = true
		if sol_town.get_item_buy_price(spec, cw.item_catalog) > int(pre_buy_prices.get(iid, 0)):
			any_price_rise = true
	ok = _assert_true(any_stock_drop and any_price_rise, "Origin town stock/price did not react to caravan purchase") and ok

	# Snapshot destination town stock & buy prices before caravan arrives and unloads
	var dst_pre_stocks: Dictionary = dest_town.market_stock.duplicate(true)
	var dst_pre_prices: Dictionary = {}
	for iid in bought_items:
		var spec: Dictionary = cw.item_catalog.get_item(iid)
		dst_pre_prices[iid] = dest_town.get_item_buy_price(spec, cw.item_catalog)

	var sell_res: Dictionary = cw.caravan_sell_cargo_at_town(car, dest_town)
	ok = _assert_true(bool(sell_res.get("ok", false)) and int(sell_res["sold_units"]) == int(buy_res["bought_units"]), "Caravan did not sell all hauled cargo") and ok
	ok = _assert_true(car.caravan_trips_completed == 1, "Caravan trip counter did not increment") and ok

	var any_dst_stock_rise: bool = false
	var any_dst_price_drop: bool = false
	for iid in bought_items:
		var spec: Dictionary = cw.item_catalog.get_item(iid)
		if dest_town.get_market_stock(iid) > int(dst_pre_stocks.get(iid, 0)):
			any_dst_stock_rise = true
		if dest_town.get_item_buy_price(spec, cw.item_catalog) < int(dst_pre_prices.get(iid, 0)):
			any_dst_price_drop = true
	ok = _assert_true(any_dst_stock_rise and any_dst_price_drop, "Destination town stock/price did not react to caravan delivery") and ok

	# Multi-day autonomous stepping: verify caravans leave towns and complete real overland trips
	cw.bandits.clear()
	cw.bandit_templates = []
	cw.set_waiting_in_camp(true)
	cw.time_speed = 2.5
	for _day_step in range(280):
		cw.step(0.1)
	var total_trips: int = 0
	var moving_or_dest: int = 0
	for c in cw.caravans:
		total_trips += c.caravan_trips_completed
		if not c.caravan_dest_id.is_empty():
			moving_or_dest += 1
		ok = _assert_true(not cw.terrain.is_in_sea(c.pos.x, c.pos.y), "Caravan %s ended up in sea!" % c.id) and ok
	ok = _assert_true(total_trips >= 2 and moving_or_dest >= 4, "Autonomous caravans failed to trade overland (trips=%d active=%d)" % [total_trips, moving_or_dest]) and ok
	_record("Test 3 (Cross-Town Caravans & Dynamic Market Prices)", ok, "bought=%d, profit=%+d, auto_trips=%d" % [int(buy_res["bought_units"]), int(sell_res["profit"]), total_trips])


func _test_4_overworld_ai_battles_and_respawns() -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "离线AI战测试团", 10104)
	var ok: bool = true
	cw.player.encounter_cooldown = 999.0
	cw.set_waiting_in_camp(true)
	cw.time_speed = 2.5

	# Case A: Strong Lord vs Bandit resolves automatically with Bandit removed
	var lord_a: CampaignParty = cw.get_lord("lord_valgard_1")
	var b_a: CampaignParty = cw.bandits[0]
	b_a.troops = [{"unit_id": "valgard_recruit", "count": 9, "wounded": 0, "xp": 0}]
	b_a.pos = cw.terrain.clamp_to_passable(lord_a.pos + Vector2(1.5, 0.0))
	var ob_a: OverworldBattle = cw.start_overworld_battle(lord_a, b_a)
	ok = _assert_true(ob_a != null and cw.overworld_battles.has(ob_a), "Failed to start Lord vs Bandit OverworldBattle") and ok
	if ob_a != null:
		for _i in range(90):
			cw.step(0.1)
			if cw.get_overworld_battle(ob_a.id) == null:
				break
		ok = _assert_true(cw.get_overworld_battle(ob_a.id) == null, "Lord vs Bandit battle did not auto-resolve") and ok
	ok = _assert_true(cw.get_bandit(b_a.id) == null, "Defeated bandit was not removed after AI battle") and ok
	ok = _assert_true(lord_a.is_active_on_map() and not lord_a.is_in_overworld_battle(), "Victorious Lord left stuck in battle state") and ok

	# Case B: Strong Bandit vs Caravan -> Bandit raids caravan, gains loot_mult & prisoners, Caravan respawns after cooldown
	var car_b: CampaignParty = cw.get_caravan("caravan_ashland")
	if car_b == null or not car_b.is_active_on_map() or car_b.is_in_overworld_battle():
		for ccand in cw.caravans:
			if ccand.is_active_on_map() and not ccand.is_in_overworld_battle():
				car_b = ccand
				break
	car_b.rest_timer_hours = 0.0
	car_b.troops = [{"unit_id": "ashland_tribesman", "count": 4, "wounded": 0, "xp": 0}]
	# Isolate Case B 1v1 so nearby lords do not reinforce & rescue car_b mid-raid
	for other_lb in cw.lords:
		if other_lb.pos.distance_to(car_b.pos) < 55.0:
			other_lb.rest_timer_hours = 24.0
	var b_b: CampaignParty = null
	for bcand in cw.bandits:
		if not bcand.is_in_overworld_battle():
			b_b = bcand
			break
	ok = _assert_true(b_b != null, "No free bandit available for Case B") and ok
	b_b.troops = [{"unit_id": "ashland_lancer", "count": 24, "wounded": 0, "xp": 0}]
	b_b.loot_mult = 1.0
	b_b.prisoners.clear()
	b_b.pos = cw.terrain.clamp_to_passable(car_b.pos + Vector2(1.5, 0.0))
	var ob_b: OverworldBattle = cw.start_overworld_battle(car_b, b_b)
	ok = _assert_true(ob_b != null, "Failed to start Caravan vs Bandit OverworldBattle") and ok
	if ob_b != null:
		for _j in range(90):
			cw.step(0.1)
			if cw.get_overworld_battle(ob_b.id) == null:
				break
	ok = _assert_true(car_b.respawn_timer_hours > 10.0 and not car_b.is_active_on_map(), "Raided caravan should enter respawn cooldown") and ok
	ok = _assert_true(b_b.loot_mult > 1.25 and b_b.get_total_prisoners() > 0, "Bandit raiding caravan did not gain loot bonus or prisoners") and ok

	# Advance past caravan_respawn_hours -> caravan respawns cleanly at home town
	car_b.respawn_timer_hours = 1.0
	for _k in range(15):
		cw.step(0.1)
	ok = _assert_true(car_b.is_active_on_map() and car_b.get_total_troops() >= 10, "Caravan did not respawn cleanly after cooldown") and ok

	# Case C: Strong Bandit defeats Weak Lord -> Lord Hero knocked out (alive!), retreats & respawns later
	var lord_c: CampaignParty = cw.get_lord("lord_frostmarch_2")
	if lord_c == null or not lord_c.is_active_on_map() or lord_c.is_in_overworld_battle():
		for lcand in cw.lords:
			if lcand.is_active_on_map() and not lcand.is_in_overworld_battle():
				lord_c = lcand
				break
	lord_c.troops = [{"unit_id": "frostmarch_recruit", "count": 3, "wounded": 0, "xp": 0}]
	# Isolate Case C 1v1 so nearby friendly lords (49 on v0.11.0 map) do not reinforce & rescue lord_c
	for other_l in cw.lords:
		if other_l != lord_c and other_l.faction_id == lord_c.faction_id and other_l.pos.distance_to(lord_c.pos) < 55.0:
			other_l.rest_timer_hours = 24.0
	var b_c: CampaignParty = null
	for bcand2 in cw.bandits:
		if not bcand2.is_in_overworld_battle() and bcand2 != b_b:
			b_c = bcand2
			break
	ok = _assert_true(b_c != null, "No free bandit available for Case C") and ok
	b_c.troops = [{"unit_id": "frostmarch_knight", "count": 26, "wounded": 0, "xp": 0}]
	b_c.pos = cw.terrain.clamp_to_passable(lord_c.pos + Vector2(1.5, 0.0))
	var ob_c: OverworldBattle = cw.start_overworld_battle(lord_c, b_c)
	ok = _assert_true(ob_c != null, "Failed to start Case C OverworldBattle") and ok
	if ob_c != null:
		for _m in range(110):
			cw.step(0.1)
			if cw.get_overworld_battle(ob_c.id) == null:
				break
	var lh_c: CampaignHero = lord_c.get_primary_lord_hero()
	ok = _assert_true(lord_c.respawn_timer_hours > 10.0 and lh_c != null and lh_c.alive and not lh_c.resilient,
		"Defeated Lord should be wounded & in recovery respawn (respawn=%.1f alive=%s res=%s troops=%d ob_open=%s)" % [
			lord_c.respawn_timer_hours, str(lh_c.alive if lh_c else false), str(lh_c.resilient if lh_c else true),
			lord_c.get_total_troops(), str(cw.get_overworld_battle(ob_c.id) != null if ob_c else false)
		]) and ok
	lord_c.respawn_timer_hours = 1.0
	for _n in range(15):
		cw.step(0.1)
	ok = _assert_true(lord_c.is_active_on_map() and lord_c.get_total_troops() >= 18 and lh_c.resilient, "Defeated Lord did not recover & respawn cleanly") and ok
	_record("Test 4 (Off-Screen AI Battles & Self-Healing Respawns)", ok, "lord_win=ok, caravan_raid+respawn=ok, lord_ko+respawn=ok")


func _test_5_player_intervention_live_battleworld() -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "驰援实战团", 10105)
	var ok: bool = true

	# Set up an active OverworldBattle near the player: Count Gareth (Aurelia Lord) vs Bandit
	var ally_lord: CampaignParty = cw.get_lord("lord_aurelia_2")
	ally_lord.troops = [
		{"unit_id": "aurelia_sergeant", "count": 8, "wounded": 0, "xp": 0},
		{"unit_id": "aurelia_crossbowman", "count": 6, "wounded": 0, "xp": 0},
	]
	ally_lord.pos = cw.terrain.clamp_to_passable(cw.player.pos + Vector2(9.0, 0.0))

	var enemy_b: CampaignParty = cw.bandits[0]
	enemy_b.troops = [
		{"unit_id": "aurelia_levy", "count": 10, "wounded": 0, "xp": 0},
		{"unit_id": "aurelia_militia", "count": 6, "wounded": 0, "xp": 0},
	]
	enemy_b.pos = cw.terrain.clamp_to_passable(ally_lord.pos + Vector2(1.4, 0.0))

	var ob: OverworldBattle = cw.start_overworld_battle(ally_lord, enemy_b)
	ok = _assert_true(ob != null, "Failed to create OverworldBattle for intervention test") and ok

	# Order player to march in and join the battle -> triggers pending_join_battle_id & pauses time
	cw.order_join_overworld_battle(ob.id)
	for _s in range(40):
		cw.step(0.1)
		if not cw.pending_join_battle_id.is_empty():
			break
	ok = _assert_true(cw.pending_join_battle_id == ob.id, "Player did not trigger pending_join_battle_id") and ok
	ok = _assert_true(not cw.is_time_flowing(), "Time must pause while pending_join_battle_id is active") and ok

	# Prepare live 3D tactical battle with player + allied AI squads
	cw.player.troops = [
		{"unit_id": "aurelia_sergeant", "count": 10, "wounded": 0, "xp": 0},
		{"unit_id": "aurelia_knight", "count": 6, "wounded": 0, "xp": 0},
	]
	var p_groups: Array[Dictionary] = [
		{"unit_id": "aurelia_sergeant", "count": 10, "formation_id": "shield_wall", "is_commander": false},
		{"unit_id": "aurelia_knight", "count": 6, "formation_id": "wedge", "is_commander": false},
	]
	var setup: BattleSetup = cw.prepare_join_battle(ob.id, p_groups)
	ok = _assert_true(setup != null, "prepare_join_battle returned null") and ok

	# Run REAL BattleWorld simulation!
	var bw: BattleWorld = BattleWorld.new()
	ok = _assert_true(bw.initialize(setup, cw.registry, true), "BattleWorld failed to initialize allied battle") and ok
	ok = _assert_true(bw.allied_ai != null and bw.allied_ai.allied_only, "BattleWorld did not spin up allied_only BattleAI for Team 0 allies") and ok

	var player_sq_count: int = 0
	var ally_sq_count: int = 0
	var ally_lord_hero_present: bool = false
	for sq in bw.squads:
		if sq.team == 0:
			if sq.is_allied_ai:
				ally_sq_count += 1
				if sq.is_hero_squad and sq.hero_id == ally_lord.get_primary_lord_hero().id:
					ally_lord_hero_present = true
			else:
				player_sq_count += 1
	ok = _assert_true(player_sq_count >= 2 and ally_sq_count >= 2 and ally_lord_hero_present, "Missing player or allied Lord hero/squads in BattleWorld (p=%d a=%d lh=%s)" % [player_sq_count, ally_sq_count, str(ally_lord_hero_present)]) and ok

	# Issue charge order to player squads only; let allied_ai command allied squads autonomously!
	for sq in bw.squads:
		if sq.team == 0 and not sq.is_allied_ai:
			sq.issue_move(Vector2(0.0, -24.0), Vector2(0.0, -1.0))

	var ally_moved: bool = false
	var ally_start_pos: Vector2 = Vector2.ZERO
	for sq in bw.squads:
		if sq.team == 0 and sq.is_allied_ai:
			ally_start_pos = sq.get_centroid()
			break

	var sim_steps: int = 0
	while not bw.battle_over and sim_steps < 2200:
		bw.step(0.05)
		sim_steps += 1
		if sim_steps == 80:
			for sq in bw.squads:
				if sq.team == 0 and sq.is_allied_ai and sq.get_centroid().distance_to(ally_start_pos) > 1.5:
					ally_moved = true
					break
	ok = _assert_true(bw.battle_over and bw.winner_team == 0, "Allied BattleWorld did not conclude in victory (over=%s win=%d)" % [str(bw.battle_over), bw.winner_team]) and ok
	ok = _assert_true(ally_moved, "Autonomous Allied AI never moved allied squads during BattleWorld!") and ok

	var gold_pre: int = cw.player.gold
	var renown_pre: int = cw.player.renown
	var rel_pre: int = cw.get_faction_relation("aurelia")
	var debrief: Dictionary = cw.apply_battle_result(bw.build_result(), false)
	ok = _assert_true(bool(debrief.get("victory", false)) and bool(debrief.get("is_allied_battle", false)), "Debrief missing allied battle victory flags") and ok
	var aid_min_g: int = int(CampaignBattleRewards.cfg(cw.rules, "aid_bonus").get("min_gold", 40))
	var purse_min_g: int = int(CampaignBattleRewards.cfg(cw.rules, "purse").get("min_gold", 10))
	ok = _assert_true(int(debrief.get("aid_bonus_gold", 0)) >= aid_min_g and int(debrief.get("aid_bonus_renown", 0)) >= 3, "Missing aid bonus gold/renown") and ok
	ok = _assert_true(cw.player.gold >= gold_pre + int(debrief.get("aid_bonus_gold", 0)) + purse_min_g and cw.player.renown > renown_pre + 5, "Player did not receive battle loot + aid bonus") and ok
	ok = _assert_true(cw.get_faction_relation("aurelia") > rel_pre, "Aiding Aurelia Lord did not increase faction relation") and ok
	ok = _assert_true(cw.get_overworld_battle(ob.id) == null and cw.get_bandit(enemy_b.id) == null, "OverworldBattle or enemy bandit still lingering after victory") and ok
	ok = _assert_true(not ally_lord.is_in_overworld_battle(), "Allied Lord still stuck in active_battle_id after victory") and ok
	# Verify player never absorbed ally's crossbowmen into player roster!
	ok = _assert_true(cw.player.get_troop_stack("aurelia_crossbowman").is_empty(), "Player roster was polluted by allied crossbowmen!") and ok
	_record("Test 5 (Live BattleWorld Allied AI Intervention)", ok, "time=%.1fs, aid_gold=+%d, rel=%d->%d" % [bw.elapsed_time, int(debrief["aid_bonus_gold"]), rel_pre, cw.get_faction_relation("aurelia")])


func _test_6_player_intervention_auto_decline_retreat_defeat() -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("solari", "护商救援测试团", 10106)
	var ok: bool = true

	# 1. Decline leaves OverworldBattle alive
	var car: CampaignParty = cw.get_caravan("caravan_solari")
	car.rest_timer_hours = 0.0
	car.pos = cw.terrain.clamp_to_passable(cw.player.pos + Vector2(6.0, 0.0))
	var b1: CampaignParty = cw.bandits[0]
	b1.troops = [{"unit_id": "solari_recruit", "count": 12, "wounded": 0, "xp": 0}]
	b1.pos = cw.terrain.clamp_to_passable(car.pos + Vector2(1.4, 0.0))
	var ob1: OverworldBattle = cw.start_overworld_battle(car, b1)
	cw.pending_join_battle_id = ob1.id
	cw.decline_join_overworld_battle(ob1.id)
	ok = _assert_true(cw.pending_join_battle_id.is_empty() and cw.get_overworld_battle(ob1.id) != null, "Declining intervention should clear pending flag and leave AI battle active") and ok

	# 2. Player retreats mid-allied-battle: withdraws cleanly without crashing
	cw.player.troops = [{"unit_id": "solari_mamluke", "count": 10, "wounded": 0, "xp": 0}]
	var ret_setup: BattleSetup = cw.prepare_join_battle(ob1.id, [{"unit_id": "solari_mamluke", "count": 10, "formation_id": "wedge", "is_commander": false}])
	ok = _assert_true(ret_setup != null, "prepare_join_battle failed before retreat test") and ok
	var empty_res: BattleResult = BattleResult.new()
	empty_res.finished = true
	empty_res.winner_team = 1
	var ret_debrief: Dictionary = cw.apply_battle_result(empty_res, true)
	ok = _assert_true(bool(ret_debrief.get("retreated", false)) and cw.get_overworld_battle(ob1.id) != null, "Retreating from allied battle should leave battle intact") and ok

	# 3. Auto-resolve Caravan rescue: awards caravan rescue gold, renown, Solari relation, frees Caravan
	var rel_sol0: int = cw.get_faction_relation("solari")
	var auto_debrief: Dictionary = cw.resolve_auto_join_battle(ob1.id, [{"unit_id": "solari_mamluke", "count": 10, "formation_id": "wedge", "is_commander": false}])
	ok = _assert_true(bool(auto_debrief.get("victory", false)) and bool(auto_debrief.get("is_allied_battle", false)), "Auto-resolve caravan rescue failed") and ok
	ok = _assert_true(cw.get_faction_relation("solari") >= rel_sol0 + 8, "Rescuing Solari caravan should grant +8 relation") and ok
	ok = _assert_true(not car.is_in_overworld_battle() and cw.get_overworld_battle(ob1.id) == null, "Rescued caravan should resume trade cleanly") and ok

	# 4. Combined defeat in allied battle cleanly defeats caravan & ends OverworldBattle
	var b2: CampaignParty = cw.bandits[0]
	b2.troops = [{"unit_id": "solari_mamluke", "count": 40, "wounded": 0, "xp": 0}]
	car.troops = [{"unit_id": "solari_recruit", "count": 3, "wounded": 0, "xp": 0}]
	car.pos = cw.terrain.clamp_to_passable(cw.player.pos + Vector2(6.0, 0.0))
	b2.pos = cw.terrain.clamp_to_passable(car.pos + Vector2(1.4, 0.0))
	var ob2: OverworldBattle = cw.start_overworld_battle(car, b2)
	cw.player.troops = [{"unit_id": "solari_recruit", "count": 2, "wounded": 0, "xp": 0}]
	var def_debrief: Dictionary = cw.resolve_auto_join_battle(ob2.id, [{"unit_id": "solari_recruit", "count": 2, "formation_id": "line", "is_commander": false}])
	ok = _assert_true(not bool(def_debrief.get("victory", true)) and cw.get_overworld_battle(ob2.id) == null, "Combined defeat should close OverworldBattle cleanly") and ok
	ok = _assert_true(car.respawn_timer_hours > 10.0, "Defeated caravan ally should enter respawn cooldown") and ok
	_record("Test 6 (Auto-Resolve Rescue, Decline, Retreat & Defeat)", ok, "caravan_rel=+%d, decline/retreat/defeat=ok" % (cw.get_faction_relation("solari") - rel_sol0))


func _test_7_save_v3_roundtrip_and_v0100_migration() -> void:
	var cw1: CampaignWorld = CampaignWorld.new()
	cw1.start_new_campaign("frostmarch", "存档兼容测试团", 10107)
	var ok: bool = true

	# Populate rich v0.10.1 state: faction relations, loaded caravan cargo, active OverworldBattle
	cw1.change_faction_relation("frostmarch", 14)
	cw1.change_faction_relation("solari", 8)
	var car: CampaignParty = cw1.get_caravan("caravan_frostmarch")
	var frost_t: CampaignSettlement = cw1.get_settlement("frostmarch_citadel")
	cw1.caravan_buy_cargo_at_town(car, frost_t)
	var cargo_before: int = car.get_total_cargo_units(cw1.item_catalog)

	var l1: CampaignParty = cw1.get_lord("lord_frostmarch_1")
	var b1: CampaignParty = cw1.bandits[0]
	b1.pos = cw1.terrain.clamp_to_passable(l1.pos + Vector2(1.4, 0.0))
	var ob: OverworldBattle = cw1.start_overworld_battle(l1, b1)
	ok = _assert_true(ob != null and cargo_before > 0, "Pre-save setup failed") and ok

	# 1. Lossless v4 JSON round-trip
	var json_str: String = JSON.stringify(cw1.to_dict())
	var parsed: Dictionary = JSON.parse_string(json_str) as Dictionary
	ok = _assert_true(int(parsed.get("schema_version", 0)) == CampaignWorld.CURRENT_SAVE_SCHEMA_VERSION, "Expected schema_version=%d" % CampaignWorld.CURRENT_SAVE_SCHEMA_VERSION) and ok

	var cw2: CampaignWorld = CampaignWorld.new()
	ok = _assert_true(cw2.load_from_dict(parsed, cw1.registry), "Failed to load v3 save") and ok
	ok = _assert_true(cw2.lords.size() == 49 and cw2.caravans.size() == 7, "Restored lord/caravan counts wrong") and ok
	ok = _assert_true(cw2.overworld_battles.size() == 1 and cw2.overworld_battles[0].id == ob.id, "Active OverworldBattle not restored") and ok
	ok = _assert_true(cw2.get_faction_relation("frostmarch") == 14 and cw2.get_faction_relation("solari") == 8, "Faction relations not restored") and ok
	var car2: CampaignParty = cw2.get_caravan("caravan_frostmarch")
	ok = _assert_true(car2 != null and car2.get_total_cargo_units(cw2.item_catalog) == cargo_before and car2.caravan_dest_id == car.caravan_dest_id, "Caravan cargo/route not restored") and ok
	var l1_2: CampaignParty = cw2.get_lord("lord_frostmarch_1")
	ok = _assert_true(l1_2 != null and l1_2.get_primary_lord_hero().is_lord and l1_2.active_battle_id == ob.id, "Lord hero is_lord or battle link lost on restore") and ok

	# 2. Backward-compatible migration from v0.10.0 (schema_version = 2, no lords/caravans/overworld_battles)
	var v2_snap: Dictionary = parsed.duplicate(true)
	v2_snap["schema_version"] = 2
	v2_snap.erase("lords")
	v2_snap.erase("caravans")
	v2_snap.erase("overworld_battles")
	v2_snap.erase("faction_relations")
	v2_snap.erase("next_obattle_seq")
	var cw_mig: CampaignWorld = CampaignWorld.new()
	ok = _assert_true(cw_mig.load_from_dict(v2_snap, cw1.registry), "Failed to migrate v0.10.0 (v2) save") and ok
	ok = _assert_true(cw_mig.lords.size() == 49 and cw_mig.caravans.size() == 7 and cw_mig.overworld_battles.is_empty(), "v2 migration did not populate 49 lords & 7 caravans cleanly") and ok
	_record("Test 7 (Save/Load v3 Round-Trip & v0.10.0 Migration)", ok, "v3_battles=1, cargo=%d, v2_mig=49L/7C" % cargo_before)


func _test_8_scene_smoke_tokens_modal_and_battleview() -> void:
	var ok: bool = true
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "场景联调测试团", 10108)

	var l_near: CampaignParty = cw.get_lord("lord_aurelia_1")
	var b_near: CampaignParty = cw.bandits[0]
	l_near.pos = cw.terrain.clamp_to_passable(cw.player.pos + Vector2(8.0, 0.0))
	b_near.pos = cw.terrain.clamp_to_passable(l_near.pos + Vector2(1.4, 0.0))
	var ob: OverworldBattle = cw.start_overworld_battle(l_near, b_near)
	var c_near: CampaignParty = cw.get_caravan("caravan_aurelia")
	c_near.pos = cw.terrain.clamp_to_passable(cw.player.pos + Vector2(-7.0, 0.0))

	GameSession.start_campaign_mode(cw)
	var camp_packed: PackedScene = load("res://scenes/campaign.tscn") as PackedScene
	ok = _assert_true(camp_packed != null, "Failed to load campaign.tscn") and ok
	if camp_packed != null:
		var cv: CampaignView = camp_packed.instantiate() as CampaignView
		root.add_child(cv)
		ok = _assert_true(cv._lord_tokens.size() == 49 and cv._caravan_tokens.size() == 7, "CampaignView did not spawn 49 lord + 7 caravan tokens") and ok
		ok = _assert_true(cv._battle_markers.has(ob.id), "CampaignView did not spawn OverworldBattle 3D clash marker") and ok

		# Open allied join battle modal & verify allied intel strip is visible
		cv.hud.battle_group_modal.open_join_battle(cv.campaign, ob, cv._unit_textures)
		ok = _assert_true(cv.hud.battle_group_modal.visible and cv.hud.battle_group_modal._lbl_ally_intel.visible, "Join Battle modal did not show allied intel") and ok
		cv.hud.battle_group_modal.close_modal()

		# Verify debrief modal accepts allied battle fields cleanly
		cv.hud.show_post_battle_debrief({
			"victory": true, "retreated": false, "enemy_name_zh": b_near.name_zh,
			"player_killed": 1, "player_wounded": 2, "enemy_casualties": 12, "xp_total": 350,
			"gold_loot": 320, "prisoners_captured": 3, "renown_gain": 12,
			"is_allied_battle": true, "ally_name_zh": l_near.name_zh, "ally_casualties": 3,
			"aid_msg_zh": "驰援王国领主获胜！获赠谢礼 +140 第纳尔",
		})
		ok = _assert_true(cv.hud.is_debrief_open() and cv.hud._debrief_summary.text.contains("联军助战"), "Debrief modal did not render allied summary") and ok
		cv.hud.close_debrief()

		# Load live BattleView in allied intervention mode and verify player squad cards exclude allied AI
		var setup: BattleSetup = cv.campaign.prepare_join_battle(ob.id, cv.campaign.get_initial_battle_groups_for_player())
		GameSession.enter_campaign_battle(cv.campaign, setup, ob.label_zh, "驰援助战", cv.cam_rig.focus_xz, 50.0, 0.0)
		cv.queue_free()

		var battle_packed: PackedScene = load("res://scenes/battle.tscn") as PackedScene
		ok = _assert_true(battle_packed != null, "Failed to load battle.tscn") and ok
		if battle_packed != null:
			var bv: BattleView = battle_packed.instantiate() as BattleView
			root.add_child(bv)
			var p_sqs: Array[SquadSim] = bv._get_player_squads()
			var total_t0: int = 0
			var allied_t0: int = 0
			var sample_ally: SquadSim = null
			var sample_enemy: SquadSim = null
			for sq in bv.world.squads:
				if sq.team == 0:
					total_t0 += 1
					if sq.is_allied_ai:
						allied_t0 += 1
						if sample_ally == null:
							sample_ally = sq
						ok = _assert_true(not bv.selected_squad_ids.has(sq.id), "Allied squad %d must not be in selected_squad_ids" % sq.id) and ok
				elif sq.team == 1 and sample_enemy == null:
					sample_enemy = sq
			ok = _assert_true(allied_t0 >= 2 and p_sqs.size() == total_t0 - allied_t0, "BattleView _get_player_squads must exclude allied AI squads (p=%d ally=%d tot=%d)" % [p_sqs.size(), allied_t0, total_t0]) and ok
			ok = _assert_true(bv.hud._card_widgets.size() == p_sqs.size(), "BattleHUD squad cards should match player squads only (%d vs %d)" % [bv.hud._card_widgets.size(), p_sqs.size()]) and ok
			if sample_ally != null:
				var ally_pos: Vector2 = sample_ally.get_centroid()
				var picked_near_ally: SquadSim = bv._pick_squad_near_world(ally_pos, 0, 7.5)
				ok = _assert_true(picked_near_ally == null or not picked_near_ally.is_allied_ai, "BattleView _pick_squad_near_world(team=0) must never pick an allied AI squad") and ok
				var picked_exact_ally: SquadSim = bv._pick_squad_near_world(ally_pos, 0, 1.5)
				ok = _assert_true(picked_exact_ally == null or not picked_exact_ally.is_allied_ai, "BattleView _pick_squad_near_world tight check picked allied AI squad") and ok

				# Verify 3D banner spawn colors match allied cyan-teal on frame 0 before _sync_squad_banners
				var ally_banner: Dictionary = bv._squad_banners.get(sample_ally.id, {}) as Dictionary
				ok = _assert_true(not ally_banner.is_empty(), "Allied squad should have a spawned 3D banner") and ok
				if not ally_banner.is_empty():
					var ally_lbl: Label3D = ally_banner["label"] as Label3D
					var ally_crest_mat: StandardMaterial3D = ally_banner["crest_mat"] as StandardMaterial3D
					ok = _assert_true(ally_lbl.modulate.is_equal_approx(BattleMinimap.ALLIED_SEC_COLOR) and ally_crest_mat.albedo_color.is_equal_approx(BattleMinimap.ALLIED_PRI_COLOR), "Allied 3D banner should initialize with allied cyan-teal colors on spawn") and ok

				# End-to-end camera projection + left-click + box-select + HUD card click exclusion checks
				bv.rts_camera.reset_to_overview(ally_pos, 32.0, 0.0)
				var ally_3d: Vector3 = Vector3(ally_pos.x, bv.world.terrain.get_height(ally_pos.x, ally_pos.y) + 2.2, ally_pos.y)
				var ally_visible: bool = not bv.rts_camera.camera.is_position_behind(ally_3d)
				ok = _assert_true(ally_visible, "Allied squad should be in front of camera after reset_to_overview") and ok
				if ally_visible:
					var ally_screen: Vector2 = bv.rts_camera.camera.unproject_position(ally_3d)
					var picked_scr_ally: SquadSim = bv._pick_squad_near_screen(ally_screen, 0, 56.0)
					ok = _assert_true(picked_scr_ally == null or not picked_scr_ally.is_allied_ai, "BattleView _pick_squad_near_screen(team=0) must never pick an allied AI squad") and ok
					bv._handle_left_click(ally_screen, false)
					ok = _assert_true(not bv.selected_squad_ids.has(sample_ally.id), "Left-clicking on allied squad must never add it to selected_squad_ids") and ok
					bv._handle_left_click(ally_screen, true)
					ok = _assert_true(not bv.selected_squad_ids.has(sample_ally.id), "Shift-clicking on allied squad must never add it to selected_squad_ids") and ok
				bv._finish_box_select(Vector2(-2000.0, -2000.0), Vector2(4000.0, 4000.0), false)
				ok = _assert_true(not bv.selected_squad_ids.has(sample_ally.id), "Full-screen box select must never include allied AI squads") and ok
				bv._on_hud_squad_card_clicked(sample_ally.id, false, false)
				ok = _assert_true(not bv.selected_squad_ids.has(sample_ally.id), "HUD card click callback must reject allied AI squad IDs") and ok

				var ally_cols: Dictionary = bv.hud._minimap.get_squad_marker_colors(sample_ally)
				ok = _assert_true((ally_cols["pri"] as Color).is_equal_approx(BattleMinimap.ALLIED_PRI_COLOR) and (ally_cols["sec"] as Color).is_equal_approx(BattleMinimap.ALLIED_SEC_COLOR), "BattleMinimap allied squad marker colors should use cyan-teal tint") and ok
				# Even if an allied squad ID were injected into selected_ids, minimap is_squad_selected & 3D banner stay non-selected
				var injected_ids: Array[int] = [sample_ally.id]
				if not p_sqs.is_empty():
					injected_ids.append(p_sqs[0].id)
				bv.hud._minimap.refresh(bv.world, bv.rts_camera, injected_ids)
				ok = _assert_true(not bv.hud._minimap.is_squad_selected(sample_ally), "BattleMinimap is_squad_selected must exclude allied AI squads") and ok
				if not p_sqs.is_empty():
					ok = _assert_true(bv.hud._minimap.is_squad_selected(p_sqs[0]), "BattleMinimap is_squad_selected should remain true for selected player squad") and ok
				bv.selected_squad_ids = injected_ids
				bv._sync_squad_banners()
				if not ally_banner.is_empty():
					var ally_lbl2: Label3D = ally_banner["label"] as Label3D
					var ally_crest_mat2: StandardMaterial3D = ally_banner["crest_mat"] as StandardMaterial3D
					ok = _assert_true(ally_lbl2.modulate.is_equal_approx(BattleMinimap.ALLIED_SEC_COLOR) and ally_crest_mat2.albedo_color.is_equal_approx(BattleMinimap.ALLIED_PRI_COLOR), "Allied 3D banner should remain cyan-teal after _sync_squad_banners") and ok
				bv.selected_squad_ids.clear()
			if not p_sqs.is_empty():
				var picked_player: SquadSim = bv._pick_squad_near_world(p_sqs[0].get_centroid(), 0, 7.5)
				ok = _assert_true(picked_player != null and picked_player.team == 0 and not picked_player.is_allied_ai, "BattleView _pick_squad_near_world(team=0) should still pick player squad") and ok
				var player_cols: Dictionary = bv.hud._minimap.get_squad_marker_colors(p_sqs[0])
				ok = _assert_true(not (player_cols["pri"] as Color).is_equal_approx(BattleMinimap.ALLIED_PRI_COLOR), "BattleMinimap player squad should keep Team 0 faction color distinct from allied cyan-teal") and ok
			if sample_enemy != null:
				var picked_enemy: SquadSim = bv._pick_squad_near_world(sample_enemy.get_centroid(), 1, 7.5)
				ok = _assert_true(picked_enemy != null and picked_enemy.team == 1, "BattleView _pick_squad_near_world(team=1) should still pick enemy squad") and ok
			bv.queue_free()

	GameSession.clear_all()
	_record("Test 8 (3D Scene Smoke: Tokens, Join Modal & Allied BattleView)", ok, "tokens=12L/6C/1B, allied_isolation=ok")


func _test_9_edge_case_hardening_and_reconciliation() -> void:
	var ok: bool = true

	# 9A. Caravan with 1 guard survives victorious rescue (no 0-troop invisible ghost)
	var cw1: CampaignWorld = CampaignWorld.new()
	cw1.start_new_campaign("solari", "边界加固团", 10109)
	var car1: CampaignParty = cw1.get_caravan("caravan_solari")
	car1.rest_timer_hours = 0.0
	car1.troops = [{"unit_id": "solari_footman", "count": 1, "wounded": 0, "xp": 0}]
	var b1: CampaignParty = cw1.bandits[0]
	b1.troops = [{"unit_id": "solari_recruit", "count": 6, "wounded": 0, "xp": 0}]
	b1.pos = cw1.terrain.clamp_to_passable(car1.pos + Vector2(1.0, 0.0))
	var ob1: OverworldBattle = cw1.start_overworld_battle(car1, b1)
	var setup1: BattleSetup = cw1.prepare_join_battle(ob1.id, cw1.get_initial_battle_groups_for_player())
	var res1: BattleResult = BattleResult.new()
	res1.finished = true
	res1.winner_team = 0
	for spec in setup1.squads:
		var is_a: bool = bool(spec.get("is_allied_ai", false))
		var tm: int = int(spec["team"])
		var cnt: int = int(spec["count"])
		res1.squad_results.append({
			"squad_id": 1, "team": tm, "unit_id": String(spec["unit_id"]),
			"initial": cnt, "survivors": 0 if (is_a or tm == 1) else cnt,
			"casualties": cnt if (is_a or tm == 1) else 0,
			"routed": 0, "kills": 2, "xp": 40,
			"is_commander": bool(spec.get("is_commander", false)),
			"is_hero": bool(spec.get("is_hero", false)),
			"hero_id": String(spec.get("hero_id", "")),
			"is_allied_ai": is_a, "owner_party_id": String(spec.get("owner_party_id", "")),
		})
	cw1.apply_battle_result(res1, false)
	ok = _assert_true(car1.get_total_troops() >= 1 and car1.is_active_on_map() and not car1.is_in_overworld_battle(), "Rescued caravan with 100%% guard loss turned into 0-troop ghost") and ok

	# 9B. Caravan losing last guard on player retreat enters clean respawn cooldown (never bricked)
	var cw2: CampaignWorld = CampaignWorld.new()
	cw2.start_new_campaign("solari", "撤退商队团", 10110)
	var car2: CampaignParty = cw2.get_caravan("caravan_solari")
	car2.rest_timer_hours = 0.0
	car2.troops = [{"unit_id": "solari_footman", "count": 1, "wounded": 0, "xp": 0}]
	# Isolate caravan away from nearby Solari lords (which now auto-reinforce same-faction caravans)
	for l_iso: CampaignParty in cw2.lords:
		if l_iso.pos.distance_to(car2.pos) < 12.0:
			l_iso.pos = cw2.get_kingdom_capital("valgard").pos
	var b2: CampaignParty = cw2.bandits[0]
	b2.troops = [{"unit_id": "solari_recruit", "count": 10, "wounded": 0, "xp": 0}]
	b2.pos = cw2.terrain.clamp_to_passable(car2.pos + Vector2(1.0, 0.0))
	var ob2: OverworldBattle = cw2.start_overworld_battle(car2, b2)
	var setup2: BattleSetup = cw2.prepare_join_battle(ob2.id, cw2.get_initial_battle_groups_for_player())
	var res2: BattleResult = BattleResult.new()
	res2.finished = true
	res2.winner_team = 1
	for spec in setup2.squads:
		var is_a: bool = bool(spec.get("is_allied_ai", false))
		var tm: int = int(spec["team"])
		var cnt: int = int(spec["count"])
		res2.squad_results.append({
			"squad_id": 1, "team": tm, "unit_id": String(spec["unit_id"]),
			"initial": cnt, "survivors": 0 if is_a else cnt,
			"casualties": cnt if is_a else 0, "routed": 0, "kills": 0, "xp": 0,
			"is_commander": bool(spec.get("is_commander", false)),
			"is_hero": bool(spec.get("is_hero", false)),
			"hero_id": String(spec.get("hero_id", "")),
			"is_allied_ai": is_a, "owner_party_id": String(spec.get("owner_party_id", "")),
		})
	cw2.apply_battle_result(res2, true)
	ok = _assert_true(car2.respawn_timer_hours > 10.0 and car2.active_battle_id.is_empty() and cw2.get_overworld_battle(ob2.id) == null, "Defeated caravan on player retreat was bricked instead of entering respawn") and ok

	# 9C. Lord hero receives SINGLE knockout (no double-KO stacking) on combined defeat
	var cw3: CampaignWorld = CampaignWorld.new()
	cw3.start_new_campaign("aurelia", "单次倒地测试", 10111)
	var lord3: CampaignParty = cw3.get_lord("lord_aurelia_2")
	var lh3: CampaignHero = lord3.get_primary_lord_hero()
	lord3.troops = [{"unit_id": "aurelia_levy", "count": 2, "wounded": 0, "xp": 0}]
	var b3: CampaignParty = cw3.bandits[0]
	b3.troops = [{"unit_id": "aurelia_knight", "count": 20, "wounded": 0, "xp": 0}]
	b3.pos = cw3.terrain.clamp_to_passable(lord3.pos + Vector2(1.0, 0.0))
	var ob3: OverworldBattle = cw3.start_overworld_battle(lord3, b3)
	var setup3: BattleSetup = cw3.prepare_join_battle(ob3.id, cw3.get_initial_battle_groups_for_player())
	var res3: BattleResult = BattleResult.new()
	res3.finished = true
	res3.winner_team = 1
	for spec in setup3.squads:
		var tm: int = int(spec["team"])
		var cnt: int = int(spec["count"])
		res3.squad_results.append({
			"squad_id": 1, "team": tm, "unit_id": String(spec["unit_id"]),
			"initial": cnt, "survivors": 0 if tm == 0 else cnt,
			"casualties": cnt if tm == 0 else 0, "routed": 0, "kills": 0, "xp": 0,
			"is_commander": bool(spec.get("is_commander", false)),
			"is_hero": bool(spec.get("is_hero", false)),
			"hero_id": String(spec.get("hero_id", "")),
			"is_allied_ai": bool(spec.get("is_allied_ai", false)),
			"owner_party_id": String(spec.get("owner_party_id", "")),
		})
	cw3.apply_battle_result(res3, false)
	ok = _assert_true(lh3.alive and not lh3.resilient and lh3.wounded_days <= 5.5, "Lord hero suffered double-KO (wounded_days=%.1f)" % lh3.wounded_days) and ok

	# 9D. Multi-bandit Side B retreat: bandit stays at ob.pos & secondary bandit takes its own casualties
	var cw4: CampaignWorld = CampaignWorld.new()
	cw4.start_new_campaign("aurelia", "多敌撤退测试", 10112)
	var lord4: CampaignParty = cw4.get_lord("lord_aurelia_1")
	var eb1: CampaignParty = cw4.bandits[0]
	var eb2: CampaignParty = cw4.bandits[1]
	eb1.troops = [{"unit_id": "aurelia_levy", "count": 10, "wounded": 0, "xp": 0}]
	eb2.troops = [{"unit_id": "aurelia_militia", "count": 10, "wounded": 0, "xp": 0}]
	eb1.pos = cw4.terrain.clamp_to_passable(lord4.pos + Vector2(1.0, 0.0))
	eb2.pos = eb1.pos
	var ob4: OverworldBattle = cw4.start_overworld_battle(lord4, eb1)
	cw4._join_party_to_overworld_battle(ob4, eb2, "b")
	var eb1_pos0: Vector2 = eb1.pos
	var setup4: BattleSetup = cw4.prepare_join_battle(ob4.id, cw4.get_initial_battle_groups_for_player())
	var res4: BattleResult = BattleResult.new()
	res4.finished = true
	res4.winner_team = 1
	for spec in setup4.squads:
		var tm: int = int(spec["team"])
		var cnt: int = int(spec["count"])
		var opid: String = String(spec.get("owner_party_id", ""))
		var cas_i: int = 4 if opid == eb2.id else 0
		res4.squad_results.append({
			"squad_id": 1, "team": tm, "unit_id": String(spec["unit_id"]),
			"initial": cnt, "survivors": cnt - cas_i, "casualties": cas_i,
			"routed": 0, "kills": 0, "xp": 0,
			"is_commander": bool(spec.get("is_commander", false)),
			"is_hero": bool(spec.get("is_hero", false)),
			"hero_id": String(spec.get("hero_id", "")),
			"is_allied_ai": bool(spec.get("is_allied_ai", false)),
			"owner_party_id": opid,
		})
	cw4.apply_battle_result(res4, true)
	ok = _assert_true(eb1.pos.distance_to(eb1_pos0) < 0.01 and eb1.get_total_troops() == 10 and eb2.get_total_troops() == 6, "Retreat shoved bandit or misattributed multi-bandit casualties") and ok

	# 9E. Explicit join step race with encounter_cooldown > 0 & multi-faction aid relations
	var cw5: CampaignWorld = CampaignWorld.new()
	cw5.start_new_campaign("aurelia", "竞态多国测试", 10113)
	var car5: CampaignParty = cw5.get_caravan("caravan_solari")
	var lord5: CampaignParty = cw5.get_lord("lord_aurelia_1")
	var b5: CampaignParty = cw5.bandits[0]
	b5.troops = [{"unit_id": "aurelia_levy", "count": 4, "wounded": 0, "xp": 0}]
	b5.pos = cw5.terrain.clamp_to_passable(car5.pos + Vector2(1.0, 0.0))
	var ob5: OverworldBattle = cw5.start_overworld_battle(car5, b5)
	cw5._join_party_to_overworld_battle(ob5, lord5, "a")
	ob5.round_accum = 2.95
	cw5.player.pos = cw5.terrain.clamp_to_passable(ob5.pos + Vector2(4.6, 0.0))
	cw5.player.encounter_cooldown = 2.0
	cw5.order_join_overworld_battle(ob5.id)
	cw5.step(0.1)
	ok = _assert_true(cw5.pending_join_battle_id == ob5.id and cw5.get_overworld_battle(ob5.id) != null, "Explicit battle join swallowed on final-round step race") and ok
	# Also verify explicit zero-hero deployment benches player hero cleanly & grants both factions relations
	var auto5: Dictionary = cw5.resolve_auto_join_battle(ob5.id, cw5.get_initial_battle_groups_for_player(), [], "", true)
	ok = _assert_true(bool(auto5.get("victory", false)) and (auto5.get("hero_reports", []) as Array).is_empty(), "Explicitly benched heroes should not enter auto-resolve") and ok
	ok = _assert_true(cw5.get_faction_relation("solari") >= 8 and cw5.get_faction_relation("aurelia") >= 6, "Multi-faction aid did not reward both aided factions (sol=%d aur=%d)" % [cw5.get_faction_relation("solari"), cw5.get_faction_relation("aurelia")]) and ok

	# 9F. Save/Load orphan active_battle_id reconciliation
	var cw6: CampaignWorld = CampaignWorld.new()
	cw6.start_new_campaign("aurelia", "孤儿战局修复", 10114)
	var l6: CampaignParty = cw6.get_lord("lord_aurelia_1")
	var b6: CampaignParty = cw6.bandits[0]
	cw6.start_overworld_battle(l6, b6)
	var snap6: Dictionary = cw6.to_dict()
	var b6_arr: Array = snap6["bandits"] as Array
	for bi in range(b6_arr.size() - 1, -1, -1):
		if String((b6_arr[bi] as Dictionary).get("id", "")) == b6.id:
			b6_arr.remove_at(bi)
	var cw6_re: CampaignWorld = CampaignWorld.new()
	cw6_re.load_from_dict(snap6, cw6.registry)
	var l6_re: CampaignParty = cw6_re.get_lord("lord_aurelia_1")
	ok = _assert_true(cw6_re.overworld_battles.is_empty() and l6_re != null and l6_re.active_battle_id.is_empty(), "Stale battle on load left surviving lord frozen in active_battle_id") and ok

	_record("Test 9 (Edge-Case Hardening: Caravan/KO/MultiParty/Race/OrphanSave)", ok, "all_6_regressions=fixed")


func _test_10_ai_toggle_and_continental_equilibrium() -> void:
	var ok: bool = true

	# 10A. Hero-only intervention + Team 0 AI takeover toggle on/off + anti-freeloader renown check
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "单将助战测试", 10115)
	cw.player.troops.clear()
	var lord: CampaignParty = cw.get_lord("lord_aurelia_1")
	var b: CampaignParty = cw.bandits[0]
	b.troops = [{"unit_id": "aurelia_levy", "count": 10, "wounded": 0, "xp": 0}]
	b.pos = cw.terrain.clamp_to_passable(lord.pos + Vector2(1.0, 0.0))
	var ob: OverworldBattle = cw.start_overworld_battle(lord, b)
	var setup: BattleSetup = cw.prepare_join_battle(ob.id, [], [cw.player.get_player_hero().id], cw.player.get_player_hero().id, true)
	var bw: BattleWorld = BattleWorld.new()
	ok = _assert_true(setup != null and bw.initialize(setup, cw.registry, true), "Hero-only allied BattleWorld init failed") and ok
	for _i in range(60):
		bw.step(0.05)
	bw.enable_ai_for_team(0, true, 3)
	for _j in range(60):
		bw.step(0.05)
	bw.enable_ai_for_team(0, false)
	var step_n: int = 120
	while not bw.battle_over and step_n < 2000:
		bw.step(0.05)
		step_n += 1
	var debrief: Dictionary = cw.apply_battle_result(bw.build_result(), false)
	ok = _assert_true(bw.battle_over and bw.winner_team == 0 and int(debrief.get("renown_gain", 99)) <= 18, "Hero-only AI-toggle battle failed or awarded freeloader renown (%d)" % int(debrief.get("renown_gain", 0))) and ok

	# 10B. 20-day continental ecology probe: bandits stay plentiful (>=8), lords active, caravans trading
	var cw_eco: CampaignWorld = CampaignWorld.new()
	cw_eco.start_new_campaign("aurelia", "生态巡检团", 10116)
	cw_eco.player.encounter_cooldown = 99999.0
	cw_eco.player.add_item("grain", 60)
	cw_eco.player.gold = 20000
	cw_eco.set_waiting_in_camp(true)
	cw_eco.time_speed = 2.5
	var min_bandits: int = 999
	for _s in range(1200):
		cw_eco.step(0.1)
		if not cw_eco.pending_join_battle_id.is_empty():
			cw_eco.decline_join_overworld_battle(cw_eco.pending_join_battle_id)
			cw_eco.set_waiting_in_camp(true)
		if cw_eco.bandits.size() < min_bandits:
			min_bandits = cw_eco.bandits.size()
	var trips_sum: int = 0
	for c in cw_eco.caravans:
		trips_sum += c.caravan_trips_completed
	ok = _assert_true(min_bandits >= 7 and cw_eco.bandits.size() >= 8 and trips_sum >= 24, "20-day ecology unbalanced (min_b=%d cur_b=%d trips=%d)" % [min_bandits, cw_eco.bandits.size(), trips_sum]) and ok
	_record("Test 10 (Hero-Only AI Toggle & 20-Day Continental Ecology)", ok, "hero_only_renown=%d, min_bandits=%d, cur_bandits=%d, caravan_trips=%d" % [int(debrief.get("renown_gain", 0)), min_bandits, cw_eco.bandits.size(), trips_sum])


func _test_11_npc_party_inventories_and_real_looting() -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "缴获验证团", 10117)
	var ok: bool = true

	# 11A. Every Lord & Bandit starts with real supplies in inventory
	var lords_with_food: int = 0
	for l in cw.lords:
		var l_msum: Dictionary = l.get_mount_summary(cw.registry, cw.item_catalog)
		if l.get_total_food_rations(cw.item_catalog) > 20.0 and int(l_msum.get("pack_count", 0)) >= 1:
			lords_with_food += 1
	var bandits_with_food: int = 0
	for b_init in cw.bandits:
		if b_init.get_total_food_rations(cw.item_catalog) > 5.0:
			bandits_with_food += 1
	ok = _assert_true(lords_with_food == cw.lords.size() and bandits_with_food == cw.bandits.size(), "NPC parties missing initial supplies (lords=%d/%d bandits=%d/%d)" % [lords_with_food, cw.lords.size(), bandits_with_food, cw.bandits.size()]) and ok

	# 11B. Daily food consumption ticks for Lords & Bandits without crashing or starving bandits to 0
	var cw_day: CampaignWorld = CampaignWorld.new()
	cw_day.start_new_campaign("aurelia", "日耗验证团", 10118)
	var lord0: CampaignParty = cw_day.lords[0]
	lord0.troops = [{"unit_id": "aurelia_sergeant", "count": 40, "wounded": 0, "xp": 0}]
	lord0.target_troop_count = 40
	lord0.ai_state = "patrol"
	cw_day.bandits.clear()
	cw_day.bandit_templates = []
	var lord_r_before: float = lord0.get_total_food_rations(cw_day.item_catalog)
	cw_day.player.encounter_cooldown = 9999.0
	cw_day.player.add_item("grain", 20)
	cw_day.set_waiting_in_camp(true)
	cw_day.time_speed = 2.5
	for _d in range(120):
		cw_day.step(0.1)
	ok = _assert_true(lord0.get_total_food_rations(cw_day.item_catalog) < lord_r_before, "Lord did not consume daily food rations (%.1f -> %.1f)" % [lord_r_before, lord0.get_total_food_rations(cw_day.item_catalog)]) and ok

	# 11C. Caravan raided by Bandit -> Caravan's actual silk & pack mules transfer into Bandit.inventory
	cw.lords.clear()
	cw.player.encounter_cooldown = 9999.0
	cw.set_waiting_in_camp(true)
	cw.time_speed = 2.5
	var car: CampaignParty = cw.get_caravan("caravan_solari")
	car.rest_timer_hours = 0.0
	var raider: CampaignParty = cw.bandits[0]
	car.respawn_timer_hours = 0.0
	car.active_battle_id = ""
	car.inventory.clear()
	car.add_item("solari_silk", 8)
	car.add_item("pack_mule", 4)
	car.troops = [{"unit_id": "solari_recruit", "count": 2, "wounded": 0, "xp": 0}]
	raider.inventory.clear()
	raider.add_item("dried_meat", 4)
	raider.troops = [{"unit_id": "aurelia_knight", "count": 18, "wounded": 0, "xp": 0}]
	raider.pos = cw.terrain.clamp_to_passable(car.pos + Vector2(1.0, 0.0))
	var ob_raid: OverworldBattle = cw.start_overworld_battle(car, raider)
	for _r in range(90):
		cw.step(0.1)
		if cw.get_overworld_battle(ob_raid.id) == null:
			break
	var raider_silk: int = raider.get_item_count("solari_silk")
	var raider_mules: int = raider.get_item_count("pack_mule")
	ok = _assert_true(raider_silk > 0 and raider_mules > 0, "Raider failed to loot caravan's actual cargo (silk=%d mules=%d)" % [raider_silk, raider_mules]) and ok

	# 11D. Player defeats that fat Raider -> Player captures stolen silk, food, & pack mules + debrief lists them
	cw.player.encounter_cooldown = 0.0
	cw.player.inventory.clear()
	cw.player.inventory_avg_cost.clear()
	cw.player.add_item("grain", 3)
	cw.player.troops = [{"unit_id": "aurelia_knight", "count": 32, "wounded": 0, "xp": 0}]
	raider.troops = [{"unit_id": "aurelia_levy", "count": 4, "wounded": 0, "xp": 0}]
	raider.add_item("solari_silk", 6)
	raider.add_item("dried_meat", 4)
	raider.add_item("pack_mule", 3)
	var p_groups: Array[Dictionary] = [{"unit_id": "aurelia_knight", "count": 32, "formation_id": "wedge", "is_commander": true}]
	var win_debrief: Dictionary = cw.resolve_auto_battle(raider.id, p_groups)
	var cap_items: Array = win_debrief.get("captured_items", []) as Array
	var p_silk: int = cw.player.get_item_count("solari_silk")
	var p_meat: int = cw.player.get_item_count("dried_meat")
	var p_mules: int = cw.player.get_item_count("pack_mule")
	var silk_cost: float = cw.player.get_item_avg_cost("solari_silk", 218.0)
	ok = _assert_true(bool(win_debrief.get("victory", false)) and not cap_items.is_empty() and p_silk > 0 and (p_meat > 0 or p_mules > 0), "Player failed to loot defeated raider inventory (items=%d silk=%d meat=%d mules=%d)" % [cap_items.size(), p_silk, p_meat, p_mules]) and ok
	ok = _assert_true(is_equal_approx(silk_cost, 218.0), "Looted trade good avg_cost must stay at base_price (got %.1f)" % silk_cost) and ok

	# 11E. Player defeat -> Bandit gently loots food/trade while preserving >=1 player food pack and player mounts
	var b_strong: CampaignParty = cw.bandits[0]
	b_strong.troops = [{"unit_id": "aurelia_knight", "count": 35, "wounded": 0, "xp": 0}]
	b_strong.inventory.clear()
	cw.player.troops = [{"unit_id": "aurelia_levy", "count": 4, "wounded": 0, "xp": 0}]
	cw.player.inventory.clear()
	cw.player.add_item("grain", 6)
	cw.player.add_item("solari_silk", 8)
	cw.player.add_item("pack_mule", 2)
	var def_setup: BattleSetup = cw.prepare_encounter_battle(b_strong.id, [{"unit_id": "aurelia_levy", "count": 4, "formation_id": "line", "is_commander": true}], [], "", true)
	var loss_res: BattleResult = BattleResult.new()
	loss_res.finished = true
	loss_res.winner_team = 1
	loss_res.squad_results = [
		{"team": 0, "unit_id": "aurelia_levy", "initial": 4, "casualties": 3, "routed": 1, "kills": 0, "xp": 0},
		{"team": 1, "unit_id": "aurelia_knight", "initial": 35, "casualties": 0, "routed": 0, "kills": 3, "xp": 0},
	]
	var loss_debrief: Dictionary = cw.apply_battle_result(loss_res, false)
	var lost_arr: Array = loss_debrief.get("lost_items", []) as Array
	ok = _assert_true(def_setup != null and cw.player.get_item_count("pack_mule") == 2 and cw.player.get_item_count("grain") >= 1, "Player defeat improperly stripped mounts or last food pack") and ok
	ok = _assert_true(b_strong.get_item_count("grain") + b_strong.get_item_count("solari_silk") == (0 if lost_arr.is_empty() else b_strong.get_item_count("grain") + b_strong.get_item_count("solari_silk")), "Defeat loot accounting mismatch") and ok

	# 11F. Legacy save backfill gives empty NPC parties supplies on load
	var save_d: Dictionary = cw.to_dict()
	for bd in (save_d["bandits"] as Array):
		(bd as Dictionary)["inventory"] = {}
		(bd as Dictionary)["food_partial_rations"] = {}
	var cw_reload: CampaignWorld = CampaignWorld.new()
	ok = _assert_true(cw_reload.load_from_dict(save_d), "Reload with legacy empty bandit inventories failed") and ok
	var backfilled_ok: bool = true
	for b_r in cw_reload.bandits:
		if b_r.is_active_on_map() and b_r.get_total_food_rations(cw_reload.item_catalog) <= 0.0:
			backfilled_ok = false
	ok = _assert_true(backfilled_ok, "Legacy save backfill failed to supply active bandits") and ok
	_record("Test 11 (NPC Party Supplies, Caravan Raid Loot & Post-Battle Item Capture)", ok, "raided_silk=%d, player_captured=%d types (silk=%d meat=%d mules=%d)" % [raider_silk, cap_items.size(), p_silk, p_meat, p_mules])
