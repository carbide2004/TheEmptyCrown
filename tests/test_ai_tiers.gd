extends SceneTree
## Headless 5-Tier Tactical AI Test & Ladder Benchmark Suite for Calardia (v0.8.0)
## Verifies:
## 1. data/ai_profiles.json 5-tier integrity & zero stat cheating
## 2. Deterministic AI reproducibility
## 3. Tactical capabilities (pike intercept, cavalry flanking & cycle charge, focus fire)
## 4. Multi-seed fair mirror AI-vs-AI ladder win-rate & casualty progression (T5 > T4 > T3 > T2 > T1)
## 5. Siege AI coordination progression
## 6. Team 0 AI spectator mode plumbing via BattleSceneParams

const SIM_DT: float = 1.0 / 30.0
var _registry: DataRegistry
var _passed: int = 0
var _failed: int = 0


func _init() -> void:
	var suite: String = "all"
	for arg in OS.get_cmdline_user_args():
		var s: String = String(arg).trim_prefix("--")
		if s.begins_with("suite="):
			suite = s.substr(6)

	print("=========================================================================")
	print("  CALARDIA 5-TIER TACTICAL AI TEST & LADDER BENCHMARK SUITE (%s)" % suite)
	print("=========================================================================")

	_registry = DataRegistry.new()
	if not _registry.load_all():
		printerr("[FATAL] DataRegistry failed to load data/*.json!")
		quit(1)
		return

	match suite:
		"core":
			_test_1_profiles_and_zero_cheat()
			_test_2_determinism()
			_test_3_tactical_capabilities()
			_test_5_siege_ai_progression()
			_test_6_spectator_mode_contract()
		"ladder_a":
			_test_4_five_tier_mirror_ladder(["5v1", "5v2"])
		"ladder_b":
			_test_4_five_tier_mirror_ladder(["4v1", "3v1"])
		"ladder_c":
			_test_4_five_tier_mirror_ladder(["5v3"])
		"factions":
			_test_7_all_6_factions_t5_vs_t1()
		_:
			_test_1_profiles_and_zero_cheat()
			_test_2_determinism()
			_test_3_tactical_capabilities()
			_test_4_five_tier_mirror_ladder()
			_test_5_siege_ai_progression()
			_test_6_spectator_mode_contract()
			_test_7_all_6_factions_t5_vs_t1()

	print("=========================================================================")
	print("  SUMMARY: %d / %d PASSED (%d FAILED)" % [_passed, _passed + _failed, _failed])
	print("=========================================================================")
	quit(0 if _failed == 0 else 1)


func _record(ok: bool, name: String, detail: String) -> void:
	if ok:
		_passed += 1
		print("[PASS] %s -- %s" % [name, detail])
	else:
		_failed += 1
		printerr("[FAIL] %s -- %s" % [name, detail])


func _build_mirror_setup(seed_val: int, t0_tier: int, t1_tier: int) -> BattleSetup:
	## Perfectly symmetric 112v112 mixed-arms mirror army on fair open steppe terrain
	## so battle outcomes reflect pure tactical AI quality with ZERO stat or mountain-spawn asymmetry.
	var params: BattleSceneParams = BattleSceneParams.create_field_default(seed_val)
	params.biome = "steppe"
	params.ruggedness = 0.05
	params.forest_density = 0.15
	params.team0_ai_tier = t0_tier
	params.team1_ai_tier = t1_tier

	var setup: BattleSetup = BattleSetup.new()
	setup.terrain_seed = seed_val
	setup.scene_params = params
	setup.team_factions = {0: "aurelia", 1: "aurelia"}

	# Team 0 (South, facing North)
	setup.add_squad(0, "aurelia_sergeant", 22, Vector2(-12.0, 26.0), Vector2(0.0, -1.0), true, "shield_wall")
	setup.add_squad(0, "aurelia_sergeant", 22, Vector2(12.0, 26.0), Vector2(0.0, -1.0), false, "shield_wall")
	setup.add_squad(0, "greystone_pikeman", 18, Vector2(-28.0, 29.0), Vector2(0.0, -1.0), false, "line")
	setup.add_squad(0, "aurelia_crossbowman", 18, Vector2(-8.0, 38.0), Vector2(0.0, -1.0), false, "loose")
	setup.add_squad(0, "aurelia_crossbowman", 18, Vector2(10.0, 38.0), Vector2(0.0, -1.0), false, "loose")
	setup.add_squad(0, "aurelia_knight", 14, Vector2(30.0, 30.0), Vector2(0.0, -1.0), false, "wedge")

	# Team 1 (North, exact mirror facing South)
	setup.add_squad(1, "aurelia_sergeant", 22, Vector2(12.0, -26.0), Vector2(0.0, 1.0), true, "shield_wall")
	setup.add_squad(1, "aurelia_sergeant", 22, Vector2(-12.0, -26.0), Vector2(0.0, 1.0), false, "shield_wall")
	setup.add_squad(1, "greystone_pikeman", 18, Vector2(28.0, -29.0), Vector2(0.0, 1.0), false, "line")
	setup.add_squad(1, "aurelia_crossbowman", 18, Vector2(8.0, -38.0), Vector2(0.0, 1.0), false, "loose")
	setup.add_squad(1, "aurelia_crossbowman", 18, Vector2(-10.0, -38.0), Vector2(0.0, 1.0), false, "loose")
	setup.add_squad(1, "aurelia_knight", 14, Vector2(-30.0, -30.0), Vector2(0.0, 1.0), false, "wedge")
	return setup


func _run_world(setup: BattleSetup, max_sec: float = 120.0) -> BattleWorld:
	var w: BattleWorld = BattleWorld.new()
	w.initialize(setup, _registry, true)
	var steps: int = int(max_sec / SIM_DT)
	for _i in range(steps):
		w.step(SIM_DT)
		w.clear_visual_events()
		if w.battle_over:
			break
	return w


func _test_1_profiles_and_zero_cheat() -> void:
	print("\n--- Test 1: AI Profiles Data Integrity & Zero-Cheat Guarantee ---")
	var profs: Array[Dictionary] = _registry.get_all_ai_profiles_sorted()
	var ok_count: bool = profs.size() == 5
	var mono_interval: bool = true
	var mono_hesitate: bool = true
	var prev_iv: float = 99.0
	var prev_hes: float = 99.0
	var names: Array[String] = []

	for i in range(profs.size()):
		var p: Dictionary = profs[i]
		names.append(String(p.get("name_zh", "")))
		var iv: float = float(p.get("decision_interval", 99.0))
		var hes: float = float(p.get("hesitation_chance", 99.0))
		if int(p.get("tier", 0)) != i + 1:
			ok_count = false
		if iv >= prev_iv:
			mono_interval = false
		if hes > prev_hes:
			mono_hesitate = false
		prev_iv = iv
		prev_hes = hes

	# Verify zero soldier stat differences between Tier 1 and Tier 5
	var w1: BattleWorld = BattleWorld.new()
	w1.initialize(_build_mirror_setup(42, 1, 5), _registry, true)
	var s0_hp: float = w1.squads[0].soldiers[1].max_hp
	var s1_hp: float = w1.squads[6].soldiers[1].max_hp
	var zero_cheat: bool = is_equal_approx(s0_hp, s1_hp) and w1.get_ai_difficulty(0) == 1 and w1.get_ai_difficulty(1) == 5

	_record(
		ok_count and mono_interval and mono_hesitate and zero_cheat,
		"Test 1 (AI Profiles & Zero-Cheat)",
		"tiers=%s | mono_iv=%s | mono_hes=%s | equal_hp=%.0f==%.0f" % [str(names), str(mono_interval), str(mono_hesitate), s0_hp, s1_hp]
	)


func _test_2_determinism() -> void:
	print("\n--- Test 2: Deterministic AI Reproducibility ---")
	var w_a: BattleWorld = _run_world(_build_mirror_setup(888, 2, 5), 60.0)
	var w_b: BattleWorld = _run_world(_build_mirror_setup(888, 2, 5), 60.0)
	var ra: BattleResult = w_a.build_result()
	var rb: BattleResult = w_b.build_result()
	var exact: bool = (
		ra.winner_team == rb.winner_team
		and is_equal_approx(ra.elapsed_time, rb.elapsed_time)
		and int((ra.team_totals[0] as Dictionary)["casualties"]) == int((rb.team_totals[0] as Dictionary)["casualties"])
		and int((ra.team_totals[1] as Dictionary)["casualties"]) == int((rb.team_totals[1] as Dictionary)["casualties"])
	)
	_record(
		exact,
		"Test 2 (AI Determinism)",
		"winner=%d==%d | t=%.2f==%.2f | cas=(%d,%d)" % [
			ra.winner_team, rb.winner_team, ra.elapsed_time, rb.elapsed_time,
			int((ra.team_totals[0] as Dictionary)["casualties"]), int((ra.team_totals[1] as Dictionary)["casualties"])
		]
	)


func _test_3_tactical_capabilities() -> void:
	print("\n--- Test 3: Tactical Capabilities (Focus Fire / Pike Intercept / Cycle Charge) ---")
	# 3a. Focus Fire: Tier 5 archers target unshielded pikemen/archers rather than heavy shield wall
	var fsetup: BattleSetup = BattleSetup.new()
	fsetup.terrain_seed = 301
	fsetup.scene_params.team0_ai_tier = 5
	fsetup.scene_params.team1_ai_tier = 1
	fsetup.add_squad(0, "aurelia_crossbowman", 18, Vector2(0.0, 26.0), Vector2(0.0, -1.0), false, "loose")
	fsetup.add_squad(1, "greystone_sergeant", 20, Vector2(0.0, 0.0), Vector2(0.0, 1.0), false, "shield_wall")
	fsetup.add_squad(1, "greystone_sharpshooter", 16, Vector2(6.0, -6.0), Vector2(0.0, 1.0), false, "loose")
	var fw: BattleWorld = BattleWorld.new()
	fw.initialize(fsetup, _registry, false)
	for _i in range(45):
		fw.step(SIM_DT)
		fw.clear_visual_events()
	var focus_id: int = fw.squads[0].focus_target_squad_id
	var archer_id: int = fw.squads[2].id
	var focus_ok: bool = (focus_id == archer_id)

	# 3b. Cavalry Cycle Charge: Tier 5 knights fighting heavy shield infantry execute pullout phase
	var csetup: BattleSetup = BattleSetup.new()
	csetup.terrain_seed = 302
	csetup.scene_params.team0_ai_tier = 5
	csetup.scene_params.team1_ai_tier = 2
	csetup.add_squad(0, "aurelia_sergeant", 20, Vector2(0.0, 14.0), Vector2(0.0, -1.0), false, "shield_wall")
	csetup.add_squad(0, "aurelia_knight", 10, Vector2(22.0, 18.0), Vector2(0.0, -1.0), false, "wedge")
	csetup.add_squad(1, "greystone_sergeant", 28, Vector2(0.0, -8.0), Vector2(0.0, 1.0), true, "shield_wall")
	csetup.add_squad(1, "greystone_sergeant", 24, Vector2(-10.0, -14.0), Vector2(0.0, 1.0), false, "shield_wall")
	var cw: BattleWorld = BattleWorld.new()
	cw.initialize(csetup, _registry, true)
	var saw_pullout: bool = false
	var t0_ai: BattleAI = cw.ai_controllers[0] as BattleAI
	var knight_id: int = cw.squads[1].id
	for _i in range(900):
		cw.step(SIM_DT)
		cw.clear_visual_events()
		var kst: Dictionary = t0_ai.get_squad_state(knight_id)
		if String(kst.get("cav_phase", "")) == "pullout":
			saw_pullout = true
			break
		if cw.battle_over:
			break

	# 3c. Pikeman Intercept: Tier 5 pikes beat knights while Tier 1 pikes fail to brace properly
	var psetup5: BattleSetup = BattleSetup.new()
	psetup5.terrain_seed = 303
	psetup5.scene_params.team0_ai_tier = 1
	psetup5.scene_params.team1_ai_tier = 5
	psetup5.add_squad(0, "aurelia_knight", 12, Vector2(0.0, 24.0), Vector2(0.0, -1.0), false, "wedge")
	psetup5.add_squad(1, "greystone_pikeman", 20, Vector2(0.0, -10.0), Vector2(0.0, 1.0), false, "line")
	var pw5: BattleWorld = _run_world(psetup5, 40.0)
	var pike_win_t5: bool = (pw5.winner_team == 1)

	_record(
		focus_ok and saw_pullout and pike_win_t5,
		"Test 3 (Tactical Capabilities)",
		"focus_archer=%s (tgt=%d==%d) | cycle_pullout=%s | t5_pike_intercept_win=%s" % [
			str(focus_ok), focus_id, archer_id, str(saw_pullout), str(pike_win_t5)
		]
	)


func _run_matchup_series(high_tier: int, low_tier: int, seeds: Array[int]) -> Dictionary:
	var high_wins: int = 0
	var high_surv_sum: int = 0
	var low_surv_sum: int = 0
	for i in range(seeds.size()):
		var sd: int = seeds[i]
		# Alternate sides (even seeds: high=Team0, odd seeds: high=Team1) to eliminate any map side bias!
		var high_is_t0: bool = (i % 2 == 0)
		var t0_tier: int = high_tier if high_is_t0 else low_tier
		var t1_tier: int = low_tier if high_is_t0 else high_tier
		var w: BattleWorld = _run_world(_build_mirror_setup(sd, t0_tier, t1_tier), 130.0)
		var res: BattleResult = w.build_result()
		var t0_surv: int = int((res.team_totals[0] as Dictionary)["survivors"])
		var t1_surv: int = int((res.team_totals[1] as Dictionary)["survivors"])
		var h_team: int = 0 if high_is_t0 else 1
		if res.winner_team == h_team or (res.winner_team == -1 and (t0_surv > t1_surv if high_is_t0 else t1_surv > t0_surv)):
			high_wins += 1
		high_surv_sum += t0_surv if high_is_t0 else t1_surv
		low_surv_sum += t1_surv if high_is_t0 else t0_surv
	return {
		"wins": high_wins,
		"total": seeds.size(),
		"high_avg_surv": float(high_surv_sum) / float(seeds.size()),
		"low_avg_surv": float(low_surv_sum) / float(seeds.size()),
	}


func _test_4_five_tier_mirror_ladder(only_pairs: Array[String] = []) -> void:
	print("\n--- Test 4: 5-Tier Fair Mirror AI-vs-AI Ladder (Zero Cheating, Side-Swapped) ---")
	var seeds: Array[int] = [1011, 2022, 3033, 4044]
	var pairs: Array[Array] = [
		["5v1", 5, 1, false],
		["5v2", 5, 2, false],
		["4v1", 4, 1, false],
		["3v1", 3, 1, false],
		["5v3", 5, 3, true],
	]
	var ok: bool = true
	var summary_parts: PackedStringArray = PackedStringArray()
	for p in pairs:
		var label: String = String(p[0])
		if not only_pairs.is_empty() and not (label in only_pairs):
			continue
		var hi: int = int(p[1])
		var lo: int = int(p[2])
		var allow_surv_tiebreak: bool = bool(p[3])
		var m: Dictionary = _run_matchup_series(hi, lo, seeds)
		print("  T%d vs T%d: %d/%d wins (avg surv %.1f vs %.1f)" % [hi, lo, m["wins"], m["total"], m["high_avg_surv"], m["low_avg_surv"]])
		var pair_ok: bool = int(m["wins"]) >= 3 or (allow_surv_tiebreak and float(m["high_avg_surv"]) > float(m["low_avg_surv"]) + 5.0)
		ok = ok and pair_ok
		summary_parts.append("%s=%d/4" % [label, m["wins"]])

	_record(
		ok,
		"Test 4 (5-Tier Mirror Ladder)",
		" | ".join(summary_parts)
	)


func _test_5_siege_ai_progression() -> void:
	print("\n--- Test 5: Siege AI Tier Progression (Multi-Ladder Assault & Defense) ---")
	# Compare Tier 5 attacker vs Tier 1 attacker raising ladders against Tier 3 defenders over first 30s
	var p1: BattleSceneParams = BattleSceneParams.create_siege_default(204811)
	p1.team0_ai_tier = 1
	p1.team1_ai_tier = 3
	var w1: BattleWorld = BattleWorld.new()
	w1.initialize(BattleSetup.create_from_params(p1), _registry, true)
	var raised_t1: int = 0
	for _i in range(900): # 30s
		w1.step(SIM_DT)
		for ev in w1.recent_siege_events:
			if String(ev.get("type", "")) == "ladder_raised":
				raised_t1 += 1
		w1.clear_visual_events()

	var p5: BattleSceneParams = BattleSceneParams.create_siege_default(204811)
	p5.team0_ai_tier = 5
	p5.team1_ai_tier = 3
	var w5: BattleWorld = BattleWorld.new()
	w5.initialize(BattleSetup.create_from_params(p5), _registry, true)
	var raised_t5: int = 0
	for _i in range(900): # 30s
		w5.step(SIM_DT)
		for ev in w5.recent_siege_events:
			if String(ev.get("type", "")) == "ladder_raised":
				raised_t5 += 1
		w5.clear_visual_events()

	var ok: bool = (raised_t5 >= 2 and raised_t5 > raised_t1)
	_record(
		ok,
		"Test 5 (Siege Multi-Ladder Coordination)",
		"30s ladders_raised: T5=%d > T1=%d" % [raised_t5, raised_t1]
	)


func _test_6_spectator_mode_contract() -> void:
	print("\n--- Test 6: Team 0 AI Spectator Mode Contract ---")
	var p: BattleSceneParams = BattleSceneParams.create_field_default(7070)
	p.team0_ai_tier = 4
	p.team1_ai_tier = 2
	var setup: BattleSetup = BattleSetup.create_from_params(p)
	var w: BattleWorld = _run_world(setup, 110.0)
	var ok: bool = (
		w.get_ai_difficulty(0) == 4
		and w.get_ai_difficulty(1) == 2
		and w.get_ai_difficulty_label(0) == "4-极难"
		and w.get_ai_difficulty_label(1) == "2-普通"
		and w.battle_over
	)
	_record(
		ok,
		"Test 6 (Team 0 AI Spectator Contract)",
		"t0=%s vs t1=%s | finished=%s in %.1fs (winner=T%d)" % [
			w.get_ai_difficulty_label(0), w.get_ai_difficulty_label(1), str(w.battle_over), w.elapsed_time, w.winner_team
		]
	)


func _test_7_all_6_factions_t5_vs_t1() -> void:
	print("\n--- Test 7: All 6 Kingdoms Native Roster Mirror Progression (T5 vs T1) ---")
	var factions: Array[String] = ["aurelia", "greystone", "valgard", "frostmarch", "ashland", "solari"]
	var seeds: Array[int] = [1111, 2222]
	var total_t5_wins: int = 0
	var total_games: int = 0
	var factions_positive_surv: int = 0
	var parts: PackedStringArray = []

	for fid in factions:
		var roster: Array[Dictionary] = BattleSetup.create_default_faction_roster(_registry, fid, false)
		var f_wins: int = 0
		var h_surv: float = 0.0
		var l_surv: float = 0.0
		for i in range(seeds.size()):
			var high_is_t0: bool = (i % 2 == 0)
			var p: BattleSceneParams = BattleSceneParams.create_field_default(seeds[i])
			p.biome = "steppe"
			p.ruggedness = 0.05
			p.forest_density = 0.15
			p.team0_ai_tier = 5 if high_is_t0 else 1
			p.team1_ai_tier = 1 if high_is_t0 else 5
			var setup: BattleSetup = BattleSetup.create_custom_battle(_registry, p, fid, roster, fid, roster)
			var w: BattleWorld = _run_world(setup, 110.0)
			var res: BattleResult = w.build_result()
			var s0: int = int((res.team_totals[0] as Dictionary)["survivors"])
			var s1: int = int((res.team_totals[1] as Dictionary)["survivors"])
			var h_team: int = 0 if high_is_t0 else 1
			if res.winner_team == h_team or (res.winner_team == -1 and (s0 > s1 if high_is_t0 else s1 > s0)):
				f_wins += 1
				total_t5_wins += 1
			h_surv += float(s0 if high_is_t0 else s1)
			l_surv += float(s1 if high_is_t0 else s0)
			total_games += 1
		h_surv /= float(seeds.size())
		l_surv /= float(seeds.size())
		if h_surv > l_surv:
			factions_positive_surv += 1
		parts.append("%s:%d/2(%.0f vs %.0f)" % [fid, f_wins, h_surv, l_surv])
		print("  [%-10s] T5 vs T1: %d/2 wins (avg surv %.1f vs %.1f)" % [fid, f_wins, h_surv, l_surv])

	var ok: bool = (total_t5_wins >= 9 and factions_positive_surv >= 5)
	_record(
		ok,
		"Test 7 (All 6 Factions T5 vs T1)",
		"total=%d/%d wins | pos_surv=%d/6 | %s" % [total_t5_wins, total_games, factions_positive_surv, ", ".join(parts)]
	)
