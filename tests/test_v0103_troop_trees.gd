extends SceneTree
## Headless Automated Verification Suite for v0.10.3 Outlaws, Crownlands & Free Mercenaries Troop Trees.
## Run: Godot_v4.7.2-stable_win64_console.exe --headless --path "e:\Workplace_Tanhaowen\calardia" --script res://tests/test_v0103_troop_trees.gd

const DT: float = 0.05

var _registry: DataRegistry
var _passed: int = 0
var _failed: int = 0
var _failures: Array[String] = []


func _init() -> void:
	print("=========================================================================")
	print("  CALARDIA v0.10.3 OUTLAWS, CROWNLANDS & MERCENARIES TROOP TREES SUITE  ")
	print("=========================================================================")

	_registry = DataRegistry.new()
	if not _registry.load_all():
		printerr("[FATAL] Failed to load DataRegistry!")
		quit(1)
		return

	_test_1_registry_factions_and_counts()
	_test_2_campaign_bandit_spawns_are_pure_outlaws()
	_test_3_outlaw_prisoner_recruit_and_t4_cap()
	_test_4_tavern_free_mercenaries_hire_and_t5_upgrade()
	_test_5_live_combat_crownlands_outlaws_mercenaries()

	print("\n=========================================================================")
	print("  SUMMARY: %d / %d PASSED (%d FAILED)" % [_passed, _passed + _failed, _failed])
	if not _failures.is_empty():
		print("  FAILURES:")
		for f: String in _failures:
			print("    - %s" % f)
	print("=========================================================================")
	quit(0 if _failed == 0 else 1)


func _record(label: String, ok: bool, detail: String) -> void:
	if ok:
		_passed += 1
		print("[PASS] %s -- %s" % [label, detail])
	else:
		_failed += 1
		_failures.append("%s: %s" % [label, detail])
		printerr("[FAIL] %s -- %s" % [label, detail])


func _assert_true(cond: bool, msg: String) -> bool:
	if not cond:
		printerr("  [ASSERT FAIL] %s" % msg)
	return cond


func _test_1_registry_factions_and_counts() -> void:
	var major: Array[String] = _registry.get_all_faction_ids(false)
	var all_f: Array[String] = _registry.get_all_faction_ids(true)
	var outlaws: Array[Dictionary] = _registry.get_units_by_faction("outlaws")
	var crown: Array[Dictionary] = _registry.get_units_by_faction("crownlands")
	var mercs: Array[Dictionary] = _registry.get_units_by_faction("mercenaries")

	var ok: bool = true
	ok = _assert_true(major.size() == 6, "Expected 6 major kingdoms, got %d" % major.size()) and ok
	ok = _assert_true(all_f.size() == 10, "Expected 10 total factions, got %d" % all_f.size()) and ok
	ok = _assert_true(outlaws.size() == 22, "Expected 22 outlaw units, got %d" % outlaws.size()) and ok
	ok = _assert_true(crown.size() == 3, "Expected 3 crownlands units, got %d" % crown.size()) and ok
	ok = _assert_true(mercs.size() == 8, "Expected 8 mercenary units, got %d" % mercs.size()) and ok

	var max_outlaw_tier: int = 0
	var missing_sprites: int = 0
	for ulist in [outlaws, crown, mercs]:
		for u in (ulist as Array[Dictionary]):
			if String(u["faction"]) == "outlaws":
				max_outlaw_tier = maxi(max_outlaw_tier, int(u["tier"]))
			var sp: String = String(u.get("sprite_path", ""))
			if not FileAccess.file_exists(sp):
				missing_sprites += 1
				printerr("  [MISSING SPRITE] %s -> %s" % [String(u["id"]), sp])

	ok = _assert_true(max_outlaw_tier == 4, "Outlaws must cap at Tier 4, got T%d" % max_outlaw_tier) and ok
	ok = _assert_true(missing_sprites == 0, "Missing %d sprite files" % missing_sprites) and ok

	_record("Test 1 (Registry Counts, T4 Outlaw Cap & Sprites)", ok, "major=%d, total=%d, outlaws=%d(maxT%d), crown=%d, mercs=%d, missing_sp=%d" % [
		major.size(), all_f.size(), outlaws.size(), max_outlaw_tier, crown.size(), mercs.size(), missing_sprites
	])


func _test_2_campaign_bandit_spawns_are_pure_outlaws() -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "清剿佣兵团", 10302)
	var ok: bool = true
	var bandit_troop_types: Dictionary = {}
	var non_outlaw_count: int = 0
	for b in cw.bandits:
		for st in b.troops:
			var uid: String = String(st.get("unit_id", ""))
			var udef: Dictionary = cw.registry.get_unit(uid)
			if String(udef.get("faction", "")) != "outlaws":
				non_outlaw_count += 1
			bandit_troop_types[uid] = true

	ok = _assert_true(cw.bandits.size() >= 18, "Expected >=18 spawned bandits, got %d" % cw.bandits.size()) and ok
	ok = _assert_true(non_outlaw_count == 0, "Found %d non-outlaw troop stacks in spawned bandits" % non_outlaw_count) and ok
	ok = _assert_true(bandit_troop_types.size() >= 14, "Expected diverse outlaw roster across map, got %d unique types" % bandit_troop_types.size()) and ok
	ok = _assert_true(cw.faction_relations.size() == 6 and not cw.faction_relations.has("outlaws"), "faction_relations should stay limited to 6 major kingdoms") and ok

	_record("Test 2 (Pure Outlaw Bandit Spawns & Clean Relations)", ok, "bandits=%d, unique_outlaw_units=%d, non_outlaw=%d, rel_keys=%d" % [
		cw.bandits.size(), bandit_troop_types.size(), non_outlaw_count, cw.faction_relations.size()
	])


func _test_3_outlaw_prisoner_recruit_and_t4_cap() -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("valgard", "灰道募兵团", 10303)
	cw.player.gold = 3000
	var ok: bool = true

	# Add outlaw prisoners & recruit them directly into player warband
	cw.player.add_prisoners("outlaw_sea_novice", 3, 12)
	cw.player.add_prisoners("outlaw_mountain_bandit", 2, 12)
	var rec1: Dictionary = cw.recruit_prisoner_troop("outlaw_sea_novice", 3)
	var rec2: Dictionary = cw.recruit_prisoner_troop("outlaw_mountain_bandit", 2)
	ok = _assert_true(bool(rec1.get("ok", false)) and int(rec1.get("recruited", 0)) == 3, "Failed to recruit outlaw_sea_novice prisoners") and ok
	ok = _assert_true(bool(rec2.get("ok", false)) and int(rec2.get("recruited", 0)) == 2, "Failed to recruit outlaw_mountain_bandit prisoners") and ok

	# Upgrade outlaw_sea_novice (T2) -> outlaw_sea_raider (T3) -> outlaw_waveguard_raider (T4)
	cw.player.add_xp("outlaw_sea_novice", 1200)
	var u1: Dictionary = cw.upgrade_player_troop("outlaw_sea_novice", "outlaw_sea_raider", 2)
	ok = _assert_true(bool(u1.get("ok", false)) and int(u1.get("upgraded", 0)) == 2, "Failed T2->T3 outlaw sea raider upgrade") and ok
	cw.player.add_xp("outlaw_sea_raider", 1200)
	var u2: Dictionary = cw.upgrade_player_troop("outlaw_sea_raider", "outlaw_waveguard_raider", 2)
	ok = _assert_true(bool(u2.get("ok", false)) and int(u2.get("upgraded", 0)) == 2, "Failed T3->T4 outlaw waveguard upgrade") and ok

	# Verify T4 cap: cannot upgrade outlaw_waveguard_raider further
	var cap_ups: Array = cw.registry.get_unit("outlaw_waveguard_raider").get("upgrade_to", []) as Array
	ok = _assert_true(cap_ups.is_empty(), "T4 outlaw_waveguard_raider must have empty upgrade_to") and ok

	# Branching outlaw upgrade: outlaw_mountain_bandit -> crossbow + oathbreaker pikeman
	cw.player.add_xp("outlaw_mountain_bandit", 1000)
	var ub1: Dictionary = cw.upgrade_player_troop("outlaw_mountain_bandit", "outlaw_mountain_crossbow", 1)
	var ub2: Dictionary = cw.upgrade_player_troop("outlaw_mountain_bandit", "outlaw_oathbreaker_pikeman", 1)
	ok = _assert_true(bool(ub1.get("ok", false)) and bool(ub2.get("ok", false)), "Failed branching mountain outlaw upgrades") and ok

	_record("Test 3 (Outlaw Prisoner Recruit, Branching & T4 Cap)", ok, "sea_novice->raider->waveguard(T4 cap), mountain->xbow+oathbreaker")


func _test_4_tavern_free_mercenaries_hire_and_t5_upgrade() -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "白鸥佣兵团", 10304)
	cw.player.gold = 5000
	var ok: bool = true

	var town: CampaignSettlement = cw.get_settlement("aurelia_capital")
	var merc_offer_idx: int = -1
	var merc_uid: String = ""
	for i in range(town.tavern_mercenaries.size()):
		var offer: Dictionary = town.tavern_mercenaries[i]
		var uid: String = String(offer.get("unit_id", ""))
		if String(cw.registry.get_unit(uid).get("faction", "")) == "mercenaries":
			merc_offer_idx = i
			merc_uid = uid
			break

	ok = _assert_true(merc_offer_idx >= 0, "Expected at least one Free Mercenary offer in town tavern") and ok
	if merc_offer_idx >= 0:
		var hire_res: Dictionary = cw.hire_tavern_mercenary(town.id, merc_offer_idx, 2)
		ok = _assert_true(bool(hire_res.get("ok", false)) and int(hire_res.get("hired", 0)) == 2, "Failed hiring tavern Free Mercenary") and ok

	# Verify full Mercenary T2 -> T5 upgrade paths (Hired Blade & Mercenary Cavalry)
	cw.player.add_troops("merc_watchman", 4)
	cw.player.add_xp("merc_watchman", 1200)
	ok = _assert_true(bool(cw.upgrade_player_troop("merc_watchman", "merc_swordsman", 2).get("ok", false)), "merc_watchman->merc_swordsman failed") and ok
	ok = _assert_true(bool(cw.upgrade_player_troop("merc_watchman", "merc_crossbowman", 1).get("ok", false)), "merc_watchman->merc_crossbowman failed") and ok
	cw.player.add_xp("merc_swordsman", 1500)
	ok = _assert_true(bool(cw.upgrade_player_troop("merc_swordsman", "merc_heavy_infantry", 1).get("ok", false)), "merc_swordsman->merc_heavy_infantry failed") and ok
	ok = _assert_true(bool(cw.upgrade_player_troop("merc_swordsman", "merc_cavalry", 1).get("ok", false)), "merc_swordsman->merc_cavalry failed") and ok
	cw.player.add_xp("merc_heavy_infantry", 1500)
	cw.player.add_xp("merc_cavalry", 1500)
	ok = _assert_true(bool(cw.upgrade_player_troop("merc_heavy_infantry", "merc_hired_blade", 1).get("ok", false)), "merc_heavy_infantry->merc_hired_blade failed") and ok
	ok = _assert_true(bool(cw.upgrade_player_troop("merc_cavalry", "merc_knight", 1).get("ok", false)), "merc_cavalry->merc_knight failed") and ok

	_record("Test 4 (Tavern Free Mercenaries & T5 Upgrade Tree)", ok, "tavern_merc=%s, T2->T5 hired_blade & merc_knight ok" % merc_uid)


func _test_5_live_combat_crownlands_outlaws_mercenaries() -> void:
	var ok: bool = true

	# 5A: Crownlands Golden Crown Halberdiers brace & decisively defeat Outlaw Black Knights charge
	var s1: BattleSetup = BattleSetup.new()
	s1.scene_params = BattleSceneParams.create_field_default(10305)
	s1.scene_params.ruggedness = 0.0
	s1.scene_params.forest_density = 0.0
	s1.scene_params.has_river = false
	s1.team_factions = {0: "crownlands", 1: "outlaws"}
	s1.add_squad(0, "crownlands_imperial_halberdier", 20, Vector2(0.0, 14.0), Vector2(0.0, -1.0), true, "line")
	s1.add_squad(1, "outlaw_black_knight", 12, Vector2(0.0, -18.0), Vector2(0.0, 1.0), true, "wedge")

	var w1: BattleWorld = BattleWorld.new()
	w1.initialize(s1, _registry, true)
	w1.squads[0].issue_hold()
	var steps1: int = 0
	var nan1: int = 0
	while not w1.battle_over and steps1 < 1800:
		w1.step(DT)
		steps1 += 1
		w1.clear_visual_events()
	for sol in w1.all_soldiers:
		if is_nan(sol.pos.x) or is_nan(sol.hp):
			nan1 += 1
	ok = _assert_true(w1.battle_over and w1.winner_team == 0 and nan1 == 0, "Crownlands Halberdiers should beat Outlaw Black Knights cleanly (winner=%d, nan=%d)" % [w1.winner_team, nan1]) and ok

	# 5B: Free Mercenaries combined arms vs Mixed Outlaw Warband (Sea Raiders + Scorpion Marauders + Ruins Outriders)
	var s2: BattleSetup = BattleSetup.new()
	s2.scene_params = BattleSceneParams.create_field_default(10306)
	s2.scene_params.biome = "steppe"
	s2.scene_params.has_river = false
	s2.team_factions = {0: "mercenaries", 1: "outlaws"}
	s2.add_squad(0, "merc_hired_blade", 18, Vector2(-6.0, 22.0), Vector2(0.0, -1.0), true, "shield_wall")
	s2.add_squad(0, "merc_heavy_crossbowman", 16, Vector2(8.0, 28.0), Vector2(0.0, -1.0), false, "loose")
	s2.add_squad(0, "merc_knight", 10, Vector2(18.0, 20.0), Vector2(0.0, -1.0), false, "wedge")
	s2.add_squad(1, "outlaw_waveguard_raider", 18, Vector2(-6.0, -20.0), Vector2(0.0, 1.0), true, "line")
	s2.add_squad(1, "outlaw_scorpion_marauder", 10, Vector2(12.0, -22.0), Vector2(0.0, 1.0), false, "wedge")
	s2.add_squad(1, "outlaw_ruins_outrider", 12, Vector2(-18.0, -24.0), Vector2(0.0, 1.0), false, "loose")

	var w2: BattleWorld = BattleWorld.new()
	w2.initialize(s2, _registry, true)
	w2.enable_ai_for_team(0, true)
	var saw_axe: bool = false
	var saw_jav: bool = false
	var steps2: int = 0
	var nan2: int = 0
	while not w2.battle_over and steps2 < 2400:
		w2.step(DT)
		steps2 += 1
		for pr in w2.projectiles:
			if pr.kind == "throwing_axe":
				saw_axe = true
			elif pr.kind == "javelin":
				saw_jav = true
		w2.clear_visual_events()
	for sol in w2.all_soldiers:
		if is_nan(sol.pos.x) or is_nan(sol.hp):
			nan2 += 1
	ok = _assert_true(w2.battle_over and nan2 == 0 and saw_axe and saw_jav, "Mixed Merc vs Outlaw skirmish failed (over=%s, nan=%d, axe=%s, jav=%s)" % [str(w2.battle_over), nan2, str(saw_axe), str(saw_jav)]) and ok

	_record("Test 5 (Live Combat: Crownlands, Mercenaries & Outlaws)", ok, "halberd>black_knight=%.1fs | merc_vs_outlaw=%.1fs(winner=T%d, axe=%s, jav=%s)" % [
		w1.elapsed_time, w2.elapsed_time, w2.winner_team, str(saw_axe), str(saw_jav)
	])
