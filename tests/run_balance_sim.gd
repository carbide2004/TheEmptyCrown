extends SceneTree
## Automated Headless Balance & Tactical Counter Verification Suite for Calardia.
## Run via:
##   Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://tests/run_balance_sim.gd

const DT: float = 0.05
const MAX_SIM_TIME: float = 180.0

var _registry: DataRegistry = null
var _passed: int = 0
var _failed: int = 0
var _failure_notes: Array[String] = []


func _init() -> void:
	print("=================================================================")
	print("  CALARDIA HEADLESS BALANCE & TACTICAL COUNTER SIMULATION SUITE  ")
	print("=================================================================")

	_registry = DataRegistry.new()
	if not _registry.load_all():
		printerr("[FATAL] Failed to load DataRegistry.")
		quit(1)
		return

	_run_scenario_1_cavalry_vs_braced_pikemen()
	_run_scenario_2_cavalry_rear_charge_vs_shield_infantry()
	_run_scenario_3_high_ground_crossbows_vs_shield_infantry()
	_run_scenario_4_infantry_tier_gap()
	_run_scenario_5_full_mvp_skirmish()

	print("\n=================================================================")
	print("  SUMMARY: %d PASSED / %d FAILED" % [_passed, _failed])
	if not _failure_notes.is_empty():
		print("  FAILURES:")
		for note: String in _failure_notes:
			print("    - %s" % note)
	print("=================================================================")

	quit(0 if _failed == 0 else 1)


func _record_check(name: String, ok: bool, detail: String) -> void:
	if ok:
		_passed += 1
		print("[PASS] %s -- %s" % [name, detail])
	else:
		_failed += 1
		_failure_notes.append("%s: %s" % [name, detail])
		printerr("[FAIL] %s -- %s" % [name, detail])


# ------------------------------------------------------------------------------
# Scenario 1: Cavalry Frontal Charge vs Braced Pikemen
# 12 aurelia_knight charging head-on into 22 braced greystone_pikeman
# ------------------------------------------------------------------------------
func _run_scenario_1_cavalry_vs_braced_pikemen() -> void:
	print("\n--- Scenario 1: Cavalry Frontal Charge vs Braced Pikemen ---")
	var setup: BattleSetup = BattleSetup.new()
	setup.terrain_seed = 104729
	setup.team_factions = {0: "aurelia", 1: "greystone"}
	# Pikemen braced on flat valley floor facing South (0, 1); Knights charge North (0, -1) from 26m away
	setup.add_squad(0, "aurelia_knight", 12, Vector2(0.0, 26.0), Vector2(0.0, -1.0), false, "wedge")
	setup.add_squad(1, "greystone_pikeman", 22, Vector2(0.0, 0.0), Vector2(0.0, 1.0), false, "line")

	var world: BattleWorld = BattleWorld.new()
	var init_ok: bool = world.initialize(setup, _registry, false)
	if not init_ok:
		_record_check("Scenario 1 (Cav vs Braced Pikes)", false, "BattleWorld.initialize failed")
		return

	var cav_sq: SquadSim = world.squads[0]
	var pike_sq: SquadSim = world.squads[1]
	pike_sq.issue_hold()
	cav_sq.issue_attack(pike_sq.id, true)

	var countered_impacts: int = 0
	var uncountered_impacts: int = 0
	var peak_cav_momentum: float = 0.0
	var first_impact_time: float = -1.0
	var cav_hp_before_impact: float = _sum_squad_hp(cav_sq)
	var cav_hp_after_3s: float = -1.0

	var steps: int = int(MAX_SIM_TIME / DT)
	for _i: int in range(steps):
		world.step(DT)
		for s: SoldierSim in cav_sq.soldiers:
			if s.alive and s.charge_momentum > peak_cav_momentum:
				peak_cav_momentum = s.charge_momentum
		for ev: Dictionary in world.recent_charge_impacts:
			if first_impact_time < 0.0:
				first_impact_time = world.elapsed_time
			if bool(ev.get("countered", false)):
				countered_impacts += 1
			else:
				uncountered_impacts += 1
		world.clear_visual_events()

		if first_impact_time > 0.0 and cav_hp_after_3s < 0.0 and world.elapsed_time >= first_impact_time + 3.0:
			cav_hp_after_3s = _sum_squad_hp(cav_sq)

		if world.battle_over:
			break

	var res: BattleResult = world.build_result()
	var t0: Dictionary = res.team_totals[0] as Dictionary
	var t1: Dictionary = res.team_totals[1] as Dictionary
	var pike_survivors: int = int(t1["survivors"])
	var cav_casualties: int = int(t0["casualties"])
	var cav_routed: int = int(t0["routed"])
	var burst_counter_dmg: float = cav_hp_before_impact - (cav_hp_after_3s if cav_hp_after_3s >= 0.0 else _sum_squad_hp(cav_sq))

	print("  Duration: %.1fs | Winner: Team %d" % [res.elapsed_time, res.winner_team])
	print("  Peak Cav Momentum: %.2f | Charge Impacts: %d countered / %d uncountered (first at %.1fs)" % [
		peak_cav_momentum, countered_impacts, uncountered_impacts, first_impact_time
	])
	print("  Cav HP lost within 3s of impact: %.0f / %.0f" % [burst_counter_dmg, cav_hp_before_impact])
	print("  Aurelia Knights (12): survivors=%d, casualties=%d, routed=%d, kills=%d, end_morale=%.1f" % [
		int(t0["survivors"]), cav_casualties, cav_routed, int(t0["kills"]), cav_sq.morale
	])
	print("  Greystone Pikemen (22): survivors=%d, casualties=%d, routed=%d, kills=%d, end_morale=%.1f" % [
		pike_survivors, int(t1["casualties"]), int(t1["routed"]), int(t1["kills"]), pike_sq.morale
	])

	var ok: bool = (
		res.finished
		and res.winner_team == 1
		and countered_impacts >= 3
		and pike_survivors >= 13
	)
	_record_check(
		"Scenario 1 (Cav vs Braced Pikes)",
		ok,
		"winner=Team %d, countered=%d, pikes_alive=%d/22, cav_loss=%d+routed=%d in %.1fs" % [
			res.winner_team, countered_impacts, pike_survivors, cav_casualties, cav_routed, res.elapsed_time
		]
	)


# ------------------------------------------------------------------------------
# Scenario 2: Cavalry Rear Charge vs Shield Infantry
# 12 aurelia_knight charging into the REAR of 22 greystone_sergeant facing away
# ------------------------------------------------------------------------------
func _run_scenario_2_cavalry_rear_charge_vs_shield_infantry() -> void:
	print("\n--- Scenario 2: Cavalry Rear Charge vs Shield Infantry ---")
	var setup: BattleSetup = BattleSetup.new()
	setup.terrain_seed = 104729
	setup.team_factions = {0: "aurelia", 1: "greystone"}
	# Greystone Sergeants in shield_wall facing North (0, -1), Knights charge straight into their REAR from South (0, 26)
	setup.add_squad(0, "aurelia_knight", 12, Vector2(0.0, 26.0), Vector2(0.0, -1.0), false, "wedge")
	setup.add_squad(1, "greystone_sergeant", 22, Vector2(0.0, 0.0), Vector2(0.0, -1.0), false, "shield_wall")

	var world: BattleWorld = BattleWorld.new()
	if not world.initialize(setup, _registry, false):
		_record_check("Scenario 2 (Cav Rear Charge)", false, "BattleWorld.initialize failed")
		return

	var cav_sq: SquadSim = world.squads[0]
	var inf_sq: SquadSim = world.squads[1]
	inf_sq.issue_hold()
	cav_sq.issue_attack(inf_sq.id, true, true)

	var inf_initial_hp: float = _sum_squad_hp(inf_sq)
	var inf_initial_morale: float = inf_sq.morale
	var first_impact_time: float = -1.0
	var charge_impacts: int = 0
	var peak_shock: float = 0.0
	var peak_rear_pressure: float = 0.0
	var morale_after_4s: float = -1.0
	var hp_after_4s: float = -1.0
	var rout_time: float = -1.0

	var steps: int = int(MAX_SIM_TIME / DT)
	for _i: int in range(steps):
		world.step(DT)
		if inf_sq.shock_penalty > peak_shock:
			peak_shock = inf_sq.shock_penalty
		if inf_sq.rear_pressure > peak_rear_pressure:
			peak_rear_pressure = inf_sq.rear_pressure
		if inf_sq.rout_triggered and rout_time < 0.0:
			rout_time = world.elapsed_time

		for ev: Dictionary in world.recent_charge_impacts:
			if not bool(ev.get("countered", false)):
				charge_impacts += 1
				if first_impact_time < 0.0:
					first_impact_time = world.elapsed_time
		world.clear_visual_events()

		if first_impact_time > 0.0 and morale_after_4s < 0.0 and world.elapsed_time >= first_impact_time + 4.0:
			morale_after_4s = inf_sq.morale
			hp_after_4s = _sum_squad_hp(inf_sq)

		if cav_sq.order == SquadSim.Order.HOLD and inf_sq.get_alive_count() > 0:
			cav_sq.issue_attack(inf_sq.id, true, true)

		if world.battle_over:
			break

	var res: BattleResult = world.build_result()
	var t0: Dictionary = res.team_totals[0] as Dictionary
	var t1: Dictionary = res.team_totals[1] as Dictionary
	var burst_dmg_4s: float = inf_initial_hp - (hp_after_4s if hp_after_4s >= 0.0 else _sum_squad_hp(inf_sq))
	var morale_drop_4s: float = inf_initial_morale - (morale_after_4s if morale_after_4s >= 0.0 else inf_sq.morale)

	print("  Duration: %.1fs | Winner: Team %d" % [res.elapsed_time, res.winner_team])
	print("  Rear Charge Impacts: %d (first at %.1fs) | Peak Shock: %.1f | Peak Rear Pressure: %.2f" % [
		charge_impacts, first_impact_time, peak_shock, peak_rear_pressure
	])
	print("  Burst within 4s of impact: DMG=%.0f / %.0f (%.1f%%), Morale Drop=%.1f (%.1f -> %.1f)" % [
		burst_dmg_4s, inf_initial_hp, (burst_dmg_4s / maxf(1.0, inf_initial_hp)) * 100.0,
		morale_drop_4s, inf_initial_morale, morale_after_4s if morale_after_4s >= 0.0 else inf_sq.morale
	])
	print("  Infantry Rout Triggered: %s (at %.1fs)" % [str(inf_sq.rout_triggered), rout_time])
	print("  Aurelia Knights (12): survivors=%d, casualties=%d, kills=%d, end_morale=%.1f" % [
		int(t0["survivors"]), int(t0["casualties"]), int(t0["kills"]), cav_sq.morale
	])
	print("  Greystone Sergeants (22): survivors=%d, casualties=%d, routed=%d, kills=%d, end_morale=%.1f" % [
		int(t1["survivors"]), int(t1["casualties"]), int(t1["routed"]), int(t1["kills"]), inf_sq.morale
	])

	var ok: bool = (
		charge_impacts >= 4
		and burst_dmg_4s >= 500.0
		and morale_drop_4s >= 25.0
		and inf_sq.rout_triggered
		and res.winner_team == 0
	)
	_record_check(
		"Scenario 2 (Cav Rear Charge)",
		ok,
		"impacts=%d, 4s_dmg=%.0f, 4s_morale_drop=%.1f, rout=%s@%.1fs, winner=Team %d" % [
			charge_impacts, burst_dmg_4s, morale_drop_4s, str(inf_sq.rout_triggered), rout_time, res.winner_team
		]
	)


# ------------------------------------------------------------------------------
# Scenario 3: High-Ground Crossbowmen vs Low-Ground Shield Infantry
# 16 greystone_sharpshooter on Northern Ridge firing down at 22 aurelia_sergeant
# Also compares against a flat-ground baseline to verify elevation advantage.
# ------------------------------------------------------------------------------
func _run_scenario_3_high_ground_crossbows_vs_shield_infantry() -> void:
	print("\n--- Scenario 3: High-Ground Crossbowmen vs Low-Ground Shield Infantry ---")
	var probe_terrain: TerrainHeightField = TerrainHeightField.new(104729)
	var crest_pos: Vector2 = probe_terrain.find_high_ground_near(Vector2(0.0, 0.0), 48.0, -52.0, 52.0)
	var valley_pos: Vector2 = probe_terrain.clamp_position(crest_pos + Vector2(0.0, 32.0), 10.0)
	var best_low_h: float = INF
	for a_i in range(16):
		var ang: float = TAU * float(a_i) / 16.0
		var cand: Vector2 = probe_terrain.clamp_position(crest_pos + Vector2(cos(ang), sin(ang)) * 32.0, 10.0)
		var ch: float = probe_terrain.get_height(cand.x, cand.y)
		if ch < best_low_h:
			best_low_h = ch
			valley_pos = cand
	var h_crest: float = probe_terrain.get_height(crest_pos.x, crest_pos.y)
	var h_valley: float = probe_terrain.get_height(valley_pos.x, valley_pos.y)
	var elev_diff: float = h_crest - h_valley

	# Run 60s of downhill crossbow volley fire against shield_wall sergeants holding facing uphill
	var high_stats: Dictionary = _simulate_ranged_volley(crest_pos, valley_pos, 60.0)
	# Baseline: reversed positions (shooters in valley firing uphill at crest) for direct elevation contrast
	var low_stats: Dictionary = _simulate_ranged_volley(valley_pos, crest_pos, 60.0)

	print("  High-Ground Crest: (%.1f, %.1f) y=%.2fm -> Low-Ground Valley: (%.1f, %.1f) y=%.2fm (dh=+%.2fm)" % [
		crest_pos.x, crest_pos.y, h_crest, valley_pos.x, valley_pos.y, h_valley, elev_diff
	])
	print("  [High-Ground Firing Down - 60s] Shots=%d | Hits=%d (Blocked=%d [%.1f%%], Penetrated=%d) | DMG=%.0f | Casualties=%d/22 | Routed=%s | EndMorale=%.1f" % [
		int(high_stats["shots"]),
		int(high_stats["hits"]),
		int(high_stats["blocked"]),
		float(high_stats["block_rate"]) * 100.0,
		int(high_stats["penetrated"]),
		float(high_stats["dmg_dealt"]),
		int(high_stats["casualties"]),
		str(high_stats["routed"]),
		float(high_stats["end_morale"]),
	])
	print("  [Low-Ground Firing Up   - 60s] Shots=%d | Hits=%d (Blocked=%d [%.1f%%], Penetrated=%d) | DMG=%.0f | Casualties=%d/22 | Routed=%s | EndMorale=%.1f" % [
		int(low_stats["shots"]),
		int(low_stats["hits"]),
		int(low_stats["blocked"]),
		float(low_stats["block_rate"]) * 100.0,
		int(low_stats["penetrated"]),
		float(low_stats["dmg_dealt"]),
		int(low_stats["casualties"]),
		str(low_stats["routed"]),
		float(low_stats["end_morale"]),
	])

	var high_dmg: float = float(high_stats["dmg_dealt"])
	var low_dmg: float = float(low_stats["dmg_dealt"])
	var high_cas: int = int(high_stats["casualties"])
	var high_blocked: int = int(high_stats["blocked"])
	var high_pen: int = int(high_stats["penetrated"])
	var block_rate: float = float(high_stats["block_rate"])

	var ok: bool = (
		elev_diff >= 3.5
		and high_cas >= 2 # v0.8: crossbow reload slowed 25%, so fewer kills inside the fixed 60s window
		and high_pen >= 10
		and high_blocked >= 10
		and block_rate >= 0.35
		and block_rate <= 0.85
		and high_dmg > low_dmg * 1.15
	)
	_record_check(
		"Scenario 3 (High-Ground Crossbows)",
		ok,
		"dh=+%.1fm, cas=%d/22, shield_block=%.1f%% (%d/%d), high_dmg=%.0f vs low_dmg=%.0f" % [
			elev_diff, high_cas, block_rate * 100.0, high_blocked, int(high_stats["hits"]), high_dmg, low_dmg
		]
	)


func _simulate_ranged_volley(shooter_pos: Vector2, target_pos: Vector2, duration: float) -> Dictionary:
	var setup: BattleSetup = BattleSetup.new()
	setup.terrain_seed = 104729
	setup.team_factions = {0: "aurelia", 1: "greystone"}
	var dir_to_target: Vector2 = (target_pos - shooter_pos).normalized()
	setup.add_squad(0, "aurelia_sergeant", 22, target_pos, -dir_to_target, false, "shield_wall")
	setup.add_squad(1, "greystone_sharpshooter", 16, shooter_pos, dir_to_target, false, "loose")

	var world: BattleWorld = BattleWorld.new()
	world.initialize(setup, _registry, false)
	var inf_sq: SquadSim = world.squads[0]
	var xbow_sq: SquadSim = world.squads[1]
	inf_sq.issue_hold()
	xbow_sq.issue_hold()

	var initial_hp: float = _sum_squad_hp(inf_sq)
	var initial_ammo: int = _sum_squad_ammo(xbow_sq)
	var hits: int = 0
	var blocked: int = 0
	var penetrated: int = 0

	var steps: int = int(duration / DT)
	for _i: int in range(steps):
		world.step(DT)
		for ev: Dictionary in world.recent_melee_hits:
			if int(ev.get("team", -1)) == 1:
				hits += 1
				if bool(ev.get("blocked", false)):
					blocked += 1
				else:
					penetrated += 1
		world.clear_visual_events()
		if world.battle_over:
			break

	var final_hp: float = _sum_squad_hp(inf_sq)
	var final_ammo: int = _sum_squad_ammo(xbow_sq)
	return {
		"shots": initial_ammo - final_ammo,
		"hits": hits,
		"blocked": blocked,
		"penetrated": penetrated,
		"block_rate": float(blocked) / float(maxi(1, hits)),
		"dmg_dealt": initial_hp - final_hp,
		"casualties": inf_sq.get_casualty_count(),
		"routed": inf_sq.rout_triggered,
		"end_morale": inf_sq.morale,
	}


# ------------------------------------------------------------------------------
# Scenario 4: Infantry Tier Gap (Mount & Blade feel)
# 20 aurelia_sergeant vs 24 aurelia_levy
# ------------------------------------------------------------------------------
func _run_scenario_4_infantry_tier_gap() -> void:
	print("\n--- Scenario 4: Infantry Tier Gap (Mount & Blade Feel) ---")
	var setup: BattleSetup = BattleSetup.new()
	setup.terrain_seed = 104729
	setup.team_factions = {0: "aurelia", 1: "aurelia"}
	setup.add_squad(0, "aurelia_sergeant", 20, Vector2(0.0, 10.0), Vector2(0.0, -1.0), false, "shield_wall")
	setup.add_squad(1, "aurelia_levy", 24, Vector2(0.0, -10.0), Vector2(0.0, 1.0), false, "line")

	var world: BattleWorld = BattleWorld.new()
	if not world.initialize(setup, _registry, false):
		_record_check("Scenario 4 (Infantry Tier Gap)", false, "BattleWorld.initialize failed")
		return

	var vet_sq: SquadSim = world.squads[0]
	var levy_sq: SquadSim = world.squads[1]
	vet_sq.issue_attack(levy_sq.id, false)
	levy_sq.issue_attack(vet_sq.id, false)

	var steps: int = int(MAX_SIM_TIME / DT)
	for _i: int in range(steps):
		world.step(DT)
		world.clear_visual_events()
		if world.battle_over:
			break

	var res: BattleResult = world.build_result()
	var t0: Dictionary = res.team_totals[0] as Dictionary
	var t1: Dictionary = res.team_totals[1] as Dictionary
	var vet_tier: int = int(vet_sq.unit_def.get("tier", 0))
	var levy_tier: int = int(levy_sq.unit_def.get("tier", 0))
	var vet_survivors: int = int(t0["survivors"])

	print("  Duration: %.1fs | Winner: Team %d" % [res.elapsed_time, res.winner_team])
	print("  Aurelia Sergeants (T%d, 20): survivors=%d, casualties=%d, kills=%d, end_morale=%.1f" % [
		vet_tier, vet_survivors, int(t0["casualties"]), int(t0["kills"]), vet_sq.morale
	])
	print("  Aurelia Levies    (T%d, 24): survivors=%d, casualties=%d, routed=%d, kills=%d, end_morale=%.1f" % [
		levy_tier, int(t1["survivors"]), int(t1["casualties"]), int(t1["routed"]), int(t1["kills"]), levy_sq.morale
	])

	var ok: bool = (
		res.finished
		and res.winner_team == 0
		and vet_survivors >= 16
		and (int(t1["casualties"]) + int(t1["routed"])) == 24
	)
	_record_check(
		"Scenario 4 (Infantry Tier Gap)",
		ok,
		"winner=Team %d, vet_survivors=%d/20, levy_cas=%d, levy_routed=%d in %.1fs" % [
			res.winner_team, vet_survivors, int(t1["casualties"]), int(t1["routed"]), res.elapsed_time
		]
	)


# ------------------------------------------------------------------------------
# Scenario 5: Full MVP 112v112 Skirmish (BattleSetup.create_mvp_skirmish())
# Greystone controlled by BattleAI; Aurelia given tactical test orders
# (infantry advances in shield wall, crossbows hold/support, knights flank & charge)
# ------------------------------------------------------------------------------
func _run_scenario_5_full_mvp_skirmish() -> void:
	print("\n--- Scenario 5: Full MVP 112v112 Skirmish (Aurelia vs Greystone AI) ---")
	var setup: BattleSetup = BattleSetup.create_mvp_skirmish(104729)
	var world: BattleWorld = BattleWorld.new()
	if not world.initialize(setup, _registry, true):
		_record_check("Scenario 5 (Full 112v112 Skirmish)", false, "BattleWorld.initialize failed")
		return

	var t0_init: int = world.get_team_initial_count(0)
	var t1_init: int = world.get_team_initial_count(1)
	var order_timer: float = 0.0
	var flank_stage: int = 0 # 0 = swing wide east, 1 = dive Greystone rear/ranged
	var total_countered: int = 0
	var total_charges: int = 0
	var routed_squad_ids: Dictionary = {}

	var steps: int = int(MAX_SIM_TIME / DT)
	for _i: int in range(steps):
		order_timer -= DT
		if order_timer <= 0.0:
			order_timer = 1.0
			flank_stage = _issue_aurelia_tactical_orders(world, flank_stage)

		world.step(DT)

		for ev: Dictionary in world.recent_charge_impacts:
			if bool(ev.get("countered", false)):
				total_countered += 1
			else:
				total_charges += 1
		world.clear_visual_events()

		for sq: SquadSim in world.squads:
			if sq.rout_triggered:
				routed_squad_ids[sq.id] = true

		if world.battle_over:
			break

	var res: BattleResult = world.build_result()
	var t0: Dictionary = res.team_totals[0] as Dictionary
	var t1: Dictionary = res.team_totals[1] as Dictionary

	print("  Initial Force: Aurelia %d vs Greystone %d | Finished: %s | Duration: %.1fs | Winner: Team %d (%s)" % [
		t0_init,
		t1_init,
		str(res.finished),
		res.elapsed_time,
		res.winner_team,
		String(res.team_factions.get(res.winner_team, "draw")),
	])
	print("  Charge Telemetry: %d shock impacts, %d pike-countered impacts | Squads Routed: %d / %d" % [
		total_charges, total_countered, routed_squad_ids.size(), world.squads.size()
	])
	print("  Team 0 (Aurelia):   survivors=%d, casualties=%d, routed=%d, kills=%d, xp=%d" % [
		int(t0["survivors"]), int(t0["casualties"]), int(t0["routed"]), int(t0["kills"]), int(t0["xp"])
	])
	print("  Team 1 (Greystone): survivors=%d, casualties=%d, routed=%d, kills=%d, xp=%d" % [
		int(t1["survivors"]), int(t1["casualties"]), int(t1["routed"]), int(t1["kills"]), int(t1["xp"])
	])
	print("  Per-Squad Breakdown:")
	for sr: Dictionary in res.squad_results:
		var cmd_tag: String = " [CMD]" if bool(sr["is_commander"]) else ""
		print("    T%d #%02d %-22s%s | init=%2d surv=%2d cas=%2d rout=%2d kills=%2d xp=%4d" % [
			int(sr["team"]),
			int(sr["squad_id"]),
			String(sr["unit_id"]),
			cmd_tag,
			int(sr["initial"]),
			int(sr["survivors"]),
			int(sr["casualties"]),
			int(sr["routed"]),
			int(sr["kills"]),
			int(sr["xp"]),
		])

	var ok: bool = (
		t0_init == 112
		and t1_init == 112
		and res.finished
		and (res.winner_team == 0 or res.winner_team == 1)
		and routed_squad_ids.size() >= 2
		and res.elapsed_time >= 15.0
		and res.elapsed_time <= MAX_SIM_TIME
	)
	_record_check(
		"Scenario 5 (Full 112v112 Skirmish)",
		ok,
		"winner=Team %d (%s), duration=%.1fs, routs=%d, T0_cas=%d, T1_cas=%d" % [
			res.winner_team,
			String(res.team_factions.get(res.winner_team, "draw")),
			res.elapsed_time,
			routed_squad_ids.size(),
			int(t0["casualties"]),
			int(t1["casualties"]),
		]
	)


func _issue_aurelia_tactical_orders(world: BattleWorld, flank_stage: int) -> int:
	var enemies_all: Array[SquadSim] = []
	var enemies_ranged: Array[SquadSim] = []
	var enemies_infantry: Array[SquadSim] = []

	for sq: SquadSim in world.squads:
		if sq.team == 1 and sq.get_fighting_count() > 0:
			enemies_all.append(sq)
			if sq.is_ranged():
				enemies_ranged.append(sq)
			elif float(sq.unit_def.get("anti_cavalry_mult", 1.0)) < 2.0:
				enemies_infantry.append(sq)

	if enemies_all.is_empty():
		return flank_stage

	var next_stage: int = flank_stage
	var any_engaged: bool = false
	var any_low_morale: bool = false

	for sq: SquadSim in world.squads:
		if sq.team != 0 or sq.get_fighting_count() <= 0:
			continue
		if sq.engaged_in_melee:
			any_engaged = true
			if sq.morale < 55.0:
				any_low_morale = true

		if sq.is_mounted():
			if sq.is_commander_squad:
				# Commander cavalry supports center/flank once infantry clashes
				if world.elapsed_time < 12.0:
					sq.issue_move(Vector2(-10.0, 12.0), Vector2(0.0, -1.0))
				else:
					var tgt_pool: Array[SquadSim] = enemies_infantry if not enemies_infantry.is_empty() else enemies_all
					var tgt: SquadSim = _nearest_squad(sq.get_centroid(), tgt_pool)
					sq.issue_attack(tgt.id, true)
			else:
				# Flanking Knight Wing: swing wide east then dive enemy ranged/rear
				var waypoint: Vector2 = Vector2(54.0, -14.0)
				if next_stage == 0:
					if sq.get_centroid().distance_to(waypoint) < 8.0 or world.elapsed_time > 14.0:
						next_stage = 1
					else:
						sq.issue_move(waypoint, Vector2(-0.7, -0.7).normalized())
				if next_stage == 1:
					var tgt_pool: Array[SquadSim] = enemies_ranged if not enemies_ranged.is_empty() else enemies_all
					var tgt: SquadSim = _nearest_squad(sq.get_centroid(), tgt_pool)
					sq.issue_attack(tgt.id, true)
		elif sq.is_ranged() and sq.has_ammo():
			# Advance crossbows to firing ridge ~28m from enemy line, then fire
			var tgt: SquadSim = _nearest_squad(sq.get_centroid(), enemies_all)
			var dist_e: float = sq.get_centroid().distance_to(tgt.get_centroid())
			if dist_e > 34.0:
				var move_pt: Vector2 = sq.get_centroid().lerp(tgt.get_centroid(), 0.35)
				sq.issue_move(move_pt, (tgt.get_centroid() - sq.get_centroid()).normalized())
			else:
				sq.issue_hold()
				sq.target_facing = (tgt.get_centroid() - sq.get_centroid()).normalized()
		else:
			# Infantry & levies advance steadily into Greystone front line
			var tgt_pool: Array[SquadSim] = enemies_infantry if not enemies_infantry.is_empty() else enemies_all
			var tgt: SquadSim = _nearest_squad(sq.get_centroid(), tgt_pool)
			sq.issue_attack(tgt.id, false)

	if any_low_morale:
		world.trigger_commander_skill(0, "hold")
	elif any_engaged and world.elapsed_time > 15.0:
		world.trigger_commander_skill(0, "charge")

	return next_stage


func _nearest_squad(origin: Vector2, pool: Array[SquadSim]) -> SquadSim:
	var best: SquadSim = pool[0]
	var best_d2: float = origin.distance_squared_to(best.get_centroid())
	for i: int in range(1, pool.size()):
		var d2: float = origin.distance_squared_to(pool[i].get_centroid())
		if d2 < best_d2:
			best_d2 = d2
			best = pool[i]
	return best


func _sum_squad_hp(sq: SquadSim) -> float:
	var total: float = 0.0
	for s: SoldierSim in sq.soldiers:
		if s.alive:
			total += s.hp
	return total


func _sum_squad_ammo(sq: SquadSim) -> int:
	var total: int = 0
	for s: SoldierSim in sq.soldiers:
		if s.alive:
			total += s.ammo
	return total
