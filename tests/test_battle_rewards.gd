extends SceneTree
## Battle reward rebalance regression suite (rules.battle_rewards in data/campaign_world.json).
## Verifies:
##  1. Purse (direct gold) and aid bonus read their coefficients from data
##  2. Spoils only use existing food / trade / mount catalog items
##  3. Riding horses only drop when the defeated side had riders
##  4. Spoils stay within their base-price budget (overshoot <= one item)
##  5. Join-battle loot share scales purse and spoils
##  6. Fixed RNG seed -> identical spoils
##  7. Purse + spoils sold at an average market ~= 60% of the legacy battle gold (+-15%) for
##     reference battles; prints the before/after table
##  8. End-to-end apply_battle_result: gold == purse, spoils land in the baggage and the debrief
##  9. Post-battle debrief panel stays compact with many captured item kinds

const SAMPLE_ROLLS: int = 200
const TARGET_RATIO: float = 0.60
const TARGET_TOL: float = 0.15 # relative

var _passed: int = 0
var _failed: int = 0
var _ran: bool = false


func _process(_delta: float) -> bool:
	# Run on the first frame so HUD nodes added to root get their _ready() (debrief panel check).
	if _ran:
		return false
	_ran = true
	_run_suite()
	return false


func _run_suite() -> void:
	print("=== Calardia Battle Rewards Verification Suite ===")
	var reg: DataRegistry = DataRegistry.new()
	if not reg.load_all():
		printerr("[FATAL] DataRegistry failed to load")
		quit(1)
		return
	var cw: CampaignWorld = CampaignWorld.new()
	if not cw.start_new_campaign("aurelia", "战利校验团", 20261208, reg):
		printerr("[FATAL] CampaignWorld failed to start")
		quit(1)
		return

	_test_purse_and_aid_read_data(cw)
	_test_spoils_use_existing_items(cw)
	_test_horses_need_riders(cw)
	_test_budget_respected(cw)
	_test_join_share_scaling(cw)
	_test_determinism(cw)
	_test_reference_battles_table(cw)
	_test_end_to_end_victory(reg)
	_test_debrief_panel_many_items(cw)

	print("=== SUMMARY: test_battle_rewards: %d passed, %d failed ===" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _check(label: String, cond: bool, detail: String = "") -> void:
	if cond:
		_passed += 1
		print("[PASS] %s%s" % [label, (" -- " + detail) if not detail.is_empty() else ""])
	else:
		_failed += 1
		printerr("[FAIL] %s%s" % [label, (" -- " + detail) if not detail.is_empty() else ""])


## Pre-rebalance (v0.19.5) formulas, kept here only as the comparison baseline.
static func _legacy_gold(tier_sum: int, l_mult: float, boss: bool, share: float) -> int:
	return maxi(25, int(round(((72.0 + float(tier_sum) * 14.5) * l_mult + (260.0 if boss else 0.0)) * share)))


static func _legacy_aid(has_caravan: bool, has_lord: bool) -> int:
	return maxi(80, int(round((180.0 if has_caravan else 0.0) + (140.0 if has_lord else 0.0))))


func _max_item_price(cw: CampaignWorld) -> float:
	var m: float = 0.0
	for cat: String in CampaignBattleRewards.SPOIL_CATEGORIES:
		for spec: Dictionary in cw.item_catalog.get_items_by_category(cat):
			m = maxf(m, float(spec.get("base_price", 0.0)))
	return m


# ---------------------------------------------------------------------------

func _test_purse_and_aid_read_data(cw: CampaignWorld) -> void:
	var purse_cfg: Dictionary = CampaignBattleRewards.cfg(cw.rules, "purse")
	_check("battle_rewards block loaded from data", not purse_cfg.is_empty()
		and not CampaignBattleRewards.cfg(cw.rules, "spoils").is_empty()
		and not CampaignBattleRewards.cfg(cw.rules, "aid_bonus").is_empty())
	var base: float = float(purse_cfg["base"])
	var per_tier: float = float(purse_cfg["per_tier"])
	var boss_b: float = float(purse_cfg["boss_bonus"])
	var expect: int = maxi(int(purse_cfg["min_gold"]), int(round(((base + 50.0 * per_tier) * 1.15 + boss_b) * 0.8 * 1.15)))
	var got: int = CampaignBattleRewards.purse_gold(cw.rules, 50, 1.15, true, 0.8, 1.15)
	_check("Purse formula matches data coefficients", got == expect, "got=%d expect=%d" % [got, expect])
	_check("Purse uses the approved numbers (30 + 4/tier, boss 130, min 10)",
		is_equal_approx(base, 30.0) and is_equal_approx(per_tier, 4.0) and is_equal_approx(boss_b, 130.0) and int(purse_cfg["min_gold"]) == 10,
		str(purse_cfg))
	_check("Purse floor is min_gold", CampaignBattleRewards.purse_gold(cw.rules, 0, 0.1, false, 0.3, 1.0) == int(purse_cfg["min_gold"]))

	# Changing the data changes the result (no hidden script constants).
	var old_per: Variant = purse_cfg["per_tier"]
	purse_cfg["per_tier"] = 10.0
	var bumped: int = CampaignBattleRewards.purse_gold(cw.rules, 50, 1.0, false, 1.0, 1.0)
	purse_cfg["per_tier"] = old_per
	_check("Purse follows edited data", bumped == int(round(base + 500.0)), "bumped=%d" % bumped)

	var spoils_cfg: Dictionary = CampaignBattleRewards.cfg(cw.rules, "spoils")
	var sb: float = CampaignBattleRewards.spoils_budget(cw.rules, 40, 1.2, 1.0, 1.0)
	var sb_expect: float = (float(spoils_cfg["base"]) + 40.0 * float(spoils_cfg["per_tier"])) * 1.2
	_check("Spoils budget matches data coefficients", is_equal_approx(sb, sb_expect), "got=%.1f expect=%.1f" % [sb, sb_expect])
	_check("No spoils when nothing was defeated", CampaignBattleRewards.spoils_budget(cw.rules, 0, 1.0, 1.0, 1.0) == 0.0)

	var aid_cfg: Dictionary = CampaignBattleRewards.cfg(cw.rules, "aid_bonus")
	var car: int = CampaignBattleRewards.aid_bonus_gold(cw.rules, true, false, 1.0)
	var lord: int = CampaignBattleRewards.aid_bonus_gold(cw.rules, false, true, 1.0)
	var both: int = CampaignBattleRewards.aid_bonus_gold(cw.rules, true, true, 1.0)
	var neither: int = CampaignBattleRewards.aid_bonus_gold(cw.rules, false, false, 1.0)
	_check("Aid bonus reads data (caravan 90, lord 70, min 40)",
		car == int(aid_cfg["caravan_gold"]) and lord == int(aid_cfg["lord_gold"]) and both == car + lord
		and neither == int(aid_cfg["min_gold"]) and car == 90 and lord == 70 and neither == 40,
		"car=%d lord=%d both=%d neither=%d" % [car, lord, both, neither])


func _test_spoils_use_existing_items(cw: CampaignWorld) -> void:
	var regions: Array[String] = ["aurelia", "greystone", "valgard", "frostmarch", "ashland", "solari", "crownlands", ""]
	var allowed: Array[String] = ["food", "trade", "mount"]
	var bad: PackedStringArray = PackedStringArray()
	var seen_cats: Dictionary = {}
	cw.rng.seed = 7101
	for region: String in regions:
		for budget: float in [40.0, 260.0, 1800.0]:
			for mounted: int in [0, 12]:
				var sp: Dictionary = CampaignBattleRewards.roll_spoils(cw, budget, region, mounted)
				for iid_var in sp.keys():
					var iid: String = String(iid_var)
					var spec: Dictionary = cw.item_catalog.get_item(iid)
					var cat: String = String(spec.get("category", ""))
					seen_cats[cat] = true
					if spec.is_empty() or not allowed.has(cat) or int(sp[iid_var]) <= 0:
						bad.append("%s(%s)" % [iid, cat])
	_check("Spoils only use existing food/trade/mount items", bad.is_empty(), ", ".join(bad))
	_check("Spoils include trade goods, rations and mounts", seen_cats.has("trade") and seen_cats.has("food") and seen_cats.has("mount"), str(seen_cats.keys()))

	# Trade goods come from the enemy's home region when that region produces any.
	cw.rng.seed = 7102
	var off_region: int = 0
	var total_trade: int = 0
	for _i in range(60):
		var sp_s: Dictionary = CampaignBattleRewards.roll_spoils(cw, 900.0, "solari", 0)
		for iid_var in sp_s.keys():
			var spec_s: Dictionary = cw.item_catalog.get_item(String(iid_var))
			if String(spec_s.get("category", "")) != "trade":
				continue
			total_trade += int(sp_s[iid_var])
			if not (spec_s.get("producer_factions", []) as Array).has("solari"):
				off_region += int(sp_s[iid_var])
	_check("Trade spoils come from the enemy region (solari)", total_trade > 0 and off_region == 0, "trade=%d off_region=%d" % [total_trade, off_region])


func _test_horses_need_riders(cw: CampaignWorld) -> void:
	var horse_id: String = String(CampaignBattleRewards.cfg(cw.rules, "spoils").get("riding_mount_id", "riding_horse"))
	var mule_id: String = String(CampaignBattleRewards.cfg(cw.rules, "spoils").get("pack_mount_id", "pack_mule"))
	cw.rng.seed = 7201
	var horses_no_riders: int = 0
	var mules_no_riders: int = 0
	for _i in range(SAMPLE_ROLLS):
		var sp: Dictionary = CampaignBattleRewards.roll_spoils(cw, 1600.0, "aurelia", 0)
		horses_no_riders += int(sp.get(horse_id, 0))
		mules_no_riders += int(sp.get(mule_id, 0))
	var horses_riders: int = 0
	var horses_few: int = 0
	for _i in range(SAMPLE_ROLLS):
		horses_riders += int(CampaignBattleRewards.roll_spoils(cw, 1600.0, "ashland", 25).get(horse_id, 0))
		horses_few += int(CampaignBattleRewards.roll_spoils(cw, 1600.0, "ashland", 2).get(horse_id, 0))
	_check("No riding horses when the enemy had no cavalry", horses_no_riders == 0, "horses=%d mules=%d" % [horses_no_riders, mules_no_riders])
	_check("Pack mules still drop occasionally without cavalry", mules_no_riders > 0, "mules=%d / %d rolls" % [mules_no_riders, SAMPLE_ROLLS])
	_check("Horse odds scale with mounted soldiers defeated", horses_riders > horses_few and horses_few > 0,
		"25 riders -> %d horses, 2 riders -> %d horses (%d rolls each)" % [horses_riders, horses_few, SAMPLE_ROLLS])


func _test_budget_respected(cw: CampaignWorld) -> void:
	var max_p: float = _max_item_price(cw)
	cw.rng.seed = 7301
	var worst_over: float = 0.0
	var worst_under: float = 0.0
	var violations: PackedStringArray = PackedStringArray()
	for budget: float in [12.0, 59.5, 290.0, 1665.0, 4800.0]:
		var sum_v: float = 0.0
		for _i in range(SAMPLE_ROLLS):
			var sp: Dictionary = CampaignBattleRewards.roll_spoils(cw, budget, "greystone", 6)
			var v: float = float(CampaignBattleRewards.items_base_value(cw.item_catalog, sp))
			sum_v += v
			worst_over = maxf(worst_over, v - budget)
			worst_under = maxf(worst_under, budget - v)
			if v > budget + max_p or v < budget - max_p:
				violations.append("budget=%.0f value=%.0f" % [budget, v])
		var mean_v: float = sum_v / float(SAMPLE_ROLLS)
		_check("Spoils mean value tracks budget %.0f" % budget, absf(mean_v - budget) <= maxf(8.0, budget * 0.06), "mean=%.1f" % mean_v)
	_check("Spoils never exceed budget by more than one item", violations.is_empty(),
		"worst over=%.0f under=%.0f (max item %.0f) %s" % [worst_over, worst_under, max_p, ", ".join(violations)])
	_check("Empty budget -> no spoils", CampaignBattleRewards.roll_spoils(cw, 0.0, "aurelia", 5).is_empty())


func _test_join_share_scaling(cw: CampaignWorld) -> void:
	var full_p: int = CampaignBattleRewards.purse_gold(cw.rules, 60, 1.1, false, 1.0, 1.0)
	var half_p: int = CampaignBattleRewards.purse_gold(cw.rules, 60, 1.1, false, 0.5, 1.0)
	var full_s: float = CampaignBattleRewards.spoils_budget(cw.rules, 60, 1.1, 1.0, 1.0)
	var half_s: float = CampaignBattleRewards.spoils_budget(cw.rules, 60, 1.1, 0.5, 1.0)
	_check("Join share halves the purse", absi(half_p * 2 - full_p) <= 1, "full=%d half=%d" % [full_p, half_p])
	_check("Join share halves the spoils budget", is_equal_approx(half_s * 2.0, full_s), "full=%.1f half=%.1f" % [full_s, half_s])
	var perk_s: float = CampaignBattleRewards.spoils_budget(cw.rules, 60, 1.1, 1.0, 1.15)
	_check("victory_gold_mult perks also scale the spoils", is_equal_approx(perk_s, full_s * 1.15))


func _test_determinism(cw: CampaignWorld) -> void:
	cw.rng.seed = 424242
	var a: Dictionary = CampaignBattleRewards.roll_spoils(cw, 1234.0, "frostmarch", 9)
	cw.rng.seed = 424242
	var b: Dictionary = CampaignBattleRewards.roll_spoils(cw, 1234.0, "frostmarch", 9)
	var same: bool = a.size() == b.size()
	for k in a.keys():
		same = same and b.has(k) and int(b[k]) == int(a[k])
	_check("Fixed seed -> identical spoils", same and not a.is_empty(), "%s vs %s" % [str(a), str(b)])


func _avg_town_sale(cw: CampaignWorld, items: Dictionary) -> float:
	## Proceeds of selling the whole pile in one town (stock rises with each unit), averaged over all towns.
	var total: float = 0.0
	var towns: int = 0
	for s: CampaignSettlement in cw.settlements:
		if s.kind != "town":
			continue
		towns += 1
		for iid_var in items.keys():
			var iid: String = String(iid_var)
			var spec: Dictionary = cw.item_catalog.get_item(iid)
			var stock: int = s.get_market_stock(iid)
			for _u in range(int(items[iid_var])):
				total += float(s.get_item_sell_price(spec, cw.item_catalog, {}, stock))
				stock += 1
	return total / float(maxi(1, towns))


func _avg_carried_loot(cw: CampaignWorld, kind: String, region: String, troops: Array[Dictionary], loot_mult: float, boss: bool, capture_p: float) -> float:
	## Expected base value of the (unchanged) loot taken from what the defeated party actually carries.
	var sum_v: float = 0.0
	for _i in range(60):
		var p: CampaignParty = CampaignParty.new()
		p.kind = kind
		p.faction_id = region
		p.loot_mult = loot_mult
		for t: Dictionary in troops:
			p.add_troops(String(t["unit_id"]), int(t["count"]))
		cw.npc_sim._seed_npc_party_supplies(cw, p, boss)
		sum_v += float(CampaignBattleRewards.items_base_value(cw.item_catalog, p.inventory)) * capture_p
	return sum_v / 60.0


func _test_reference_battles_table(cw: CampaignWorld) -> void:
	var spread: float = float(cw.item_catalog.rules.get("market_sell_spread_base", 0.86))
	# name, region, tier_sum, mounted, loot_mult, boss, share, caravan aid, troops (for the carried-loot estimate)
	var scenarios: Array[Dictionary] = [
		{"name": "10 T1 looters", "region": "aurelia", "tier_sum": 10, "mounted": 0, "l": 0.85, "boss": false, "share": 1.0, "aid": false,
			"troops": [{"unit_id": "outlaw_looter", "count": 10}]},
		{"name": "25 T2 bandits", "region": "greystone", "tier_sum": 50, "mounted": 0, "l": 1.15, "boss": false, "share": 1.0, "aid": false,
			"troops": [{"unit_id": "outlaw_mountain_bandit", "count": 25}]},
		{"name": "25 T2 steppe riders", "region": "ashland", "tier_sum": 50, "mounted": 25, "l": 1.32, "boss": false, "share": 1.0, "aid": false,
			"troops": [{"unit_id": "outlaw_steppe_bandit", "count": 25}]},
		{"name": "boss band 14xT2+8xT3", "region": "aurelia", "tier_sum": 52, "mounted": 0, "l": 1.08 * 1.6, "boss": true, "share": 1.0, "aid": false,
			"troops": [{"unit_id": "outlaw_forest_poacher", "count": 14}, {"unit_id": "outlaw_forest_bandit", "count": 8}]},
		{"name": "100-man T3 lord party", "kind": "lord", "region": "aurelia", "tier_sum": 300, "mounted": 0, "l": 1.0, "boss": true, "share": 1.0, "aid": false,
			"troops": [{"unit_id": "aurelia_footman", "count": 100}]},
		{"name": "join 25xT2 @50% +caravan aid", "region": "greystone", "tier_sum": 50, "mounted": 0, "l": 1.15, "boss": false, "share": 0.5, "aid": true,
			"troops": [{"unit_id": "outlaw_mountain_bandit", "count": 25}]},
	]
	print("")
	print("| Scenario | Old gold | New purse | Spoils base | Spoils @x%.2f | Spoils avg-town | New total | %% of old | Carried loot (unchanged) |" % spread)
	print("|---|---|---|---|---|---|---|---|---|")
	cw.rng.seed = 7401
	for sc: Dictionary in scenarios:
		var t_sum: int = int(sc["tier_sum"])
		var l: float = float(sc["l"])
		var boss: bool = bool(sc["boss"])
		var share: float = float(sc["share"])
		var aid: bool = bool(sc["aid"])
		var old_g: int = _legacy_gold(t_sum, l, boss, share) + (_legacy_aid(true, false) if aid else 0)
		var purse: int = CampaignBattleRewards.purse_gold(cw.rules, t_sum, l, boss, share, 1.0)
		var aid_g: int = CampaignBattleRewards.aid_bonus_gold(cw.rules, true, false, 1.0) if aid else 0
		var budget: float = CampaignBattleRewards.spoils_budget(cw.rules, t_sum, l, share, 1.0)
		var sum_base: float = 0.0
		var sum_town: float = 0.0
		var town_samples: int = 0
		for i in range(SAMPLE_ROLLS):
			var sp: Dictionary = CampaignBattleRewards.roll_spoils(cw, budget, String(sc["region"]), int(sc["mounted"]))
			sum_base += float(CampaignBattleRewards.items_base_value(cw.item_catalog, sp))
			if i < 24:
				sum_town += _avg_town_sale(cw, sp)
				town_samples += 1
		var avg_base: float = sum_base / float(SAMPLE_ROLLS)
		var est_sale: float = avg_base * spread
		var town_sale: float = sum_town / float(maxi(1, town_samples))
		var new_total: float = float(purse + aid_g) + est_sale
		var ratio: float = new_total / float(maxi(1, old_g))
		var troops_arr: Array[Dictionary] = []
		for t_var in (sc["troops"] as Array):
			troops_arr.append(t_var as Dictionary)
		var carried_s: String = "-"
		if not troops_arr.is_empty():
			var cap_p: float = CampaignBattleRewards.inventory_capture_chance(cw.rules, share)
			carried_s = "%.0f" % _avg_carried_loot(cw, String(sc.get("kind", "bandit")), String(sc["region"]), troops_arr, l, boss, cap_p)
		print("| %s | %d | %d%s | %.0f (budget %.0f) | %.0f | %.0f | %.0f | %.0f%% | %s |" % [
			String(sc["name"]), old_g, purse, (" +aid %d" % aid_g) if aid else "", avg_base, budget, est_sale, town_sale,
			new_total, ratio * 100.0, carried_s,
		])
		_check("%s: purse + spoils ~= 60%% of legacy gold" % String(sc["name"]),
			ratio >= TARGET_RATIO * (1.0 - TARGET_TOL) and ratio <= TARGET_RATIO * (1.0 + TARGET_TOL),
			"old=%d new=%.0f ratio=%.2f" % [old_g, new_total, ratio])
	print("")


func _test_end_to_end_victory(reg: DataRegistry) -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "战利实战团", 8808, reg)
	cw.player.add_troops("aurelia_sergeant", 30)
	var b: CampaignParty = cw.bandits[0]
	b.heroes.clear()
	b.troops = [{"unit_id": "outlaw_brigand", "count": 25, "wounded": 0, "xp": 0}]
	b.inventory.clear()
	var setup: BattleSetup = cw.prepare_encounter_battle(b.id, cw.get_initial_battle_groups_for_player())
	_check("E2E: encounter setup", setup != null)
	if setup == null:
		return
	# Fake a clean sweep: every team-1 squad wiped. Clear any helper party's baggage so every
	# captured item below is a battlefield spoil.
	var res: BattleResult = BattleResult.new()
	res.finished = true
	res.winner_team = 0
	res.elapsed_time = 40.0
	var tier_sum: int = 0
	var has_boss: bool = false
	var sq_id: int = 1
	for sq: Dictionary in setup.squads:
		var team: int = int(sq.get("team", 0))
		var n: int = int(sq.get("count", 1))
		var hid: String = String(sq.get("hero_id", ""))
		if team == 1:
			if hid.is_empty():
				tier_sum += int(cw.registry.get_unit(String(sq.get("unit_id", ""))).get("tier", 1)) * n
			else:
				has_boss = true
			var owner: CampaignParty = cw.get_ai_party(String(sq.get("owner_party_id", "")))
			if owner != null:
				owner.inventory.clear()
		res.squad_results.append({
			"squad_id": sq_id, "team": team, "unit_id": String(sq.get("unit_id", "")), "name_zh": "",
			"initial": n, "survivors": n if team == 0 else 0, "casualties": 0 if team == 0 else n,
			"routed": 0, "kills": 1, "xp": 20, "is_commander": bool(sq.get("is_commander", false)),
			"is_hero": not hid.is_empty(), "hero_id": hid, "hp_remaining": 100.0, "max_hp": 100.0,
			"is_allied_ai": bool(sq.get("is_allied_ai", false)), "owner_party_id": String(sq.get("owner_party_id", "")),
		})
		sq_id += 1
	var mods: Dictionary = cw.get_player_modifiers()
	var g_mult: float = float(mods.get("victory_gold_mult", 1.0))
	var expect_purse: int = CampaignBattleRewards.purse_gold(cw.rules, tier_sum, b.loot_mult, has_boss, 1.0, g_mult)
	var budget: float = CampaignBattleRewards.spoils_budget(cw.rules, tier_sum, b.loot_mult, 1.0, g_mult)
	var inv_before: Dictionary = cw.player.inventory.duplicate()
	var gold_before: int = cw.player.gold
	var deb: Dictionary = cw.apply_battle_result(res, false)

	var delta: Dictionary = {}
	for iid_var in cw.player.inventory.keys():
		var d: int = int(cw.player.inventory[iid_var]) - int(inv_before.get(iid_var, 0))
		if d > 0:
			delta[String(iid_var)] = d
	var cap_items: Array = deb.get("captured_items", []) as Array
	var cap_map: Dictionary = {}
	for ci_var in cap_items:
		var ci: Dictionary = ci_var as Dictionary
		cap_map[String(ci["item_id"])] = int(ci["count"])
	var listed_match: bool = cap_map.size() == delta.size()
	for k in delta.keys():
		listed_match = listed_match and int(cap_map.get(k, -1)) == int(delta[k])
	var delta_base: int = CampaignBattleRewards.items_base_value(cw.item_catalog, delta)
	var max_p: float = _max_item_price(cw)

	_check("E2E: victory", bool(deb.get("victory", false)))
	_check("E2E: direct gold == data purse", cw.player.gold - gold_before == expect_purse and int(deb.get("gold_loot", 0)) == expect_purse,
		"gold +%d debrief=%d expect=%d (tier_sum=%d loot_mult=%.2f)" % [cw.player.gold - gold_before, int(deb.get("gold_loot", 0)), expect_purse, tier_sum, b.loot_mult])
	_check("E2E: spoils land in the baggage within budget", not delta.is_empty() and float(delta_base) <= budget + max_p and float(delta_base) >= budget - max_p,
		"spoils base=%d budget=%.0f items=%s" % [delta_base, budget, str(delta)])
	_check("E2E: debrief lists every spoil", listed_match, "debrief=%s inventory=%s" % [str(cap_map), str(delta)])
	_check("E2E: debrief carries the estimated sale value",
		int(deb.get("captured_items_value", 0)) == CampaignBattleRewards.estimate_sale_value(cw.item_catalog, delta) and int(deb.get("captured_items_value", 0)) > 0,
		"value=%d" % int(deb.get("captured_items_value", 0)))
	var cost_ok: bool = true
	for k in delta.keys():
		var base_p: float = float(cw.item_catalog.get_item(String(k)).get("base_price", 0.0))
		if not inv_before.has(k):
			cost_ok = cost_ok and is_equal_approx(cw.player.get_item_avg_cost(String(k), -1.0), base_p)
	_check("E2E: spoils carry base-price cost basis (no Trade XP farming)", cost_ok)


func _test_debrief_panel_many_items(cw: CampaignWorld) -> void:
	var counts: Dictionary = {}
	for cat: String in CampaignBattleRewards.SPOIL_CATEGORIES:
		for spec: Dictionary in cw.item_catalog.get_items_by_category(cat):
			if counts.size() < 12:
				counts[String(spec["id"])] = 1 + counts.size() % 3
	var items: Array[Dictionary] = cw.encounter_bridge._build_item_summary_array(cw, counts)
	var hud: CampaignHUD = CampaignHUD.new()
	root.add_child(hud)
	hud.show_post_battle_debrief({
		"victory": true, "retreated": false, "enemy_name_zh": "测试匪帮",
		"player_killed": 0, "player_wounded": 1, "enemy_casualties": 30, "xp_total": 200,
		"gold_loot": 265, "prisoners_captured": 6, "renown_gain": 7,
		"captured_items": items,
		"captured_items_value": CampaignBattleRewards.estimate_sale_value(cw.item_catalog, counts),
		"per_unit": [], "hero_reports": [],
	})
	var text: String = hud._debrief_summary.text
	var first_name: String = String(items[0]["name_zh"])
	var ninth_name: String = String(items[8]["name_zh"])
	var item_line: String = ""
	for line: String in text.split("\n"):
		if line.begins_with("缴获物资"):
			item_line = line
	_check("Debrief lists spoils with value and a kind cap",
		hud.is_debrief_open() and item_line.contains(first_name) and not item_line.contains(ninth_name)
		and item_line.contains("等共 12 种") and item_line.contains("约值"),
		item_line)
	hud.close_debrief()
	hud.queue_free()
