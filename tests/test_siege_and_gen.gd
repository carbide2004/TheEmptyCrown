extends SceneTree
## Automated Headless Verification Suite for Calardia's Procedural Scene Generator
## and Fortress Siege Battle Simulation.
## Run via:
##   E:\InfraSoftware\Godot\Godot_v4.7.2-stable_win64_console.exe --headless --path "e:\Workplace_Tanhaowen\calardia" --script res://tests/test_siege_and_gen.gd

const DT: float = 0.05
const MAX_SIEGE_TIME: float = 240.0

var _registry: DataRegistry = null
var _passed: int = 0
var _failed: int = 0
var _failure_notes: Array[String] = []


func _init() -> void:
	print("=========================================================================")
	print("  CALARDIA PROCEDURAL SCENE GENERATOR & SIEGE BATTLE HEADLESS TEST SUITE ")
	print("=========================================================================")

	_registry = DataRegistry.new()
	if not _registry.load_all():
		printerr("[FATAL] Failed to load DataRegistry.")
		quit(1)
		return

	_test_1_seed_determinism()
	_test_2_dramatic_elevation_scaling()
	_test_3_river_ford_mechanics()
	_test_4_siege_wall_blocking_and_rampart_elevation()
	_test_5_siege_gate_breach_and_assault_flow()
	_test_6_courtyard_keep_capture_victory()

	print("\n=========================================================================")
	print("  SUMMARY: %d / %d PASSED (%d FAILED)" % [_passed, _passed + _failed, _failed])
	if not _failure_notes.is_empty():
		print("  FAILURES:")
		for note: String in _failure_notes:
			print("    - %s" % note)
	print("=========================================================================")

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
# Test 1: Seed Determinism
# Same BattleSceneParams (seed + ruggedness + biome + river) produces
# bitwise-identical heights across 100 sampled points; different seeds produce
# distinctly different hills.
# ------------------------------------------------------------------------------
func _test_1_seed_determinism() -> void:
	print("\n--- Test 1: Seed Determinism ---")
	var p1: BattleSceneParams = BattleSceneParams.create_field_default(424242)
	p1.ruggedness = 0.72
	p1.biome = "highland"
	p1.has_river = true

	var p1_copy: BattleSceneParams = p1.duplicate_params()
	var p2: BattleSceneParams = p1.duplicate_params()
	p2.seed = 987654

	var t_a: TerrainHeightField = TerrainHeightField.new(p1.seed, p1)
	var t_b: TerrainHeightField = TerrainHeightField.new(p1_copy.seed, p1_copy)
	var t_c: TerrainHeightField = TerrainHeightField.new(p2.seed, p2)

	var sample_count: int = 0
	var exact_matches: int = 0
	var water_matches: int = 0
	var diff_count: int = 0
	var max_diff_same: float = 0.0
	var max_diff_other: float = 0.0
	var sum_diff_other: float = 0.0

	for gx: int in range(10):
		var x: float = -58.5 + float(gx) * 13.0
		for gz: int in range(10):
			var z: float = -58.5 + float(gz) * 13.0
			sample_count += 1

			var ha: float = t_a.get_height(x, z)
			var hb: float = t_b.get_height(x, z)
			var hc: float = t_c.get_height(x, z)

			if ha == hb:
				exact_matches += 1
			max_diff_same = maxf(max_diff_same, absf(ha - hb))

			if t_a.is_in_water(x, z) == t_b.is_in_water(x, z):
				water_matches += 1

			var d_other: float = absf(ha - hc)
			sum_diff_other += d_other
			max_diff_other = maxf(max_diff_other, d_other)
			if d_other > 0.25:
				diff_count += 1

	var mean_diff_other: float = sum_diff_other / float(maxi(1, sample_count))
	print("  Sampled %d points (seed %d vs %d, highland, rug=0.72, river=true)" % [
		sample_count, p1.seed, p2.seed
	])
	print("  Same-seed exact matches: %d/%d (max_diff=%.8fm, water_matches=%d/%d)" % [
		exact_matches, sample_count, max_diff_same, water_matches, sample_count
	])
	print("  Diff-seed terrain delta: max_diff=%.2fm, mean_diff=%.2fm, distinct_pts=%d/%d" % [
		max_diff_other, mean_diff_other, diff_count, sample_count
	])

	var ok: bool = (
		sample_count == 100
		and exact_matches == 100
		and water_matches == 100
		and max_diff_same == 0.0
		and max_diff_other >= 1.5
		and mean_diff_other >= 0.35
		and diff_count >= 50
	)
	_record_check(
		"Test 1 (Seed Determinism)",
		ok,
		"same_seed=%d/100 exact, diff_seed max=%.2fm mean=%.2fm (%d/100 distinct)" % [
			exact_matches, max_diff_other, mean_diff_other, diff_count
		]
	)


# ------------------------------------------------------------------------------
# Test 2: Dramatic Elevation Scaling
# ruggedness = 0.0 (gentle < 6m) < ruggedness = 0.65 (>= 10m peak) <
# ruggedness = 1.0 (>= 14m peak)
# ------------------------------------------------------------------------------
func _test_2_dramatic_elevation_scaling() -> void:
	print("\n--- Test 2: Dramatic Elevation Scaling ---")
	var rug_levels: Array[float] = [0.0, 0.65, 1.0]
	var peaks: Array[float] = []
	var mins: Array[float] = []

	for rug: float in rug_levels:
		var p: BattleSceneParams = BattleSceneParams.create_field_default(104729)
		p.biome = "temperate"
		p.ruggedness = rug
		p.has_river = false
		var t: TerrainHeightField = TerrainHeightField.new(p.seed, p)
		var max_h: float = -INF
		var min_h: float = INF
		for gx: int in range(-64, 65, 2):
			for gz: int in range(-64, 65, 2):
				var h: float = t.get_height(float(gx), float(gz))
				if h > max_h:
					max_h = h
				if h < min_h:
					min_h = h
		peaks.append(max_h)
		mins.append(min_h)
		print("  ruggedness=%.2f -> min_h=%.2fm, peak_h=%.2fm, relief=%.2fm" % [
			rug, min_h, max_h, max_h - min_h
		])

	var peak_0: float = peaks[0]
	var peak_65: float = peaks[1]
	var peak_100: float = peaks[2]

	var ok: bool = (
		peak_0 < 6.0
		and peak_65 >= 10.0
		and peak_100 >= 14.0
		and peak_0 < peak_65
		and peak_65 < peak_100
	)
	_record_check(
		"Test 2 (Dramatic Elevation Scaling)",
		ok,
		"peaks: rug0=%.2fm (<6m) < rug0.65=%.2fm (>=10m) < rug1.0=%.2fm (>=14m)" % [
			peak_0, peak_65, peak_100
		]
	)


# ------------------------------------------------------------------------------
# Test 3: River Ford Mechanics
# has_river = true carves riverbed below water_level, is_in_water() returns true
# inside riverbed, and units wading through water have reduced move speed &
# capped cavalry charge momentum.
# ------------------------------------------------------------------------------
func _test_3_river_ford_mechanics() -> void:
	print("\n--- Test 3: River Ford Mechanics ---")
	var seed_val: int = 104729
	var wet_params: BattleSceneParams = BattleSceneParams.create_field_default(seed_val)
	wet_params.ruggedness = 0.35
	wet_params.has_river = true

	var dry_params: BattleSceneParams = wet_params.duplicate_params()
	dry_params.has_river = false

	var wet_terrain: TerrainHeightField = TerrainHeightField.new(seed_val, wet_params)
	var water_lvl: float = wet_terrain.get_water_level()

	# 3A. Verify riverbed carving & is_in_water() along the river centerline
	var river_samples: int = 0
	var carved_ok: int = 0
	var in_water_ok: int = 0
	var bank_dry_ok: int = 0
	var min_bed_y: float = INF
	var max_bed_y: float = -INF

	for xi: int in range(-50, 51, 5):
		var x: float = float(xi)
		var rz: float = wet_terrain.river_center_z(x)
		var h_bed: float = wet_terrain.get_height(x, rz)
		river_samples += 1
		min_bed_y = minf(min_bed_y, h_bed)
		max_bed_y = maxf(max_bed_y, h_bed)
		if h_bed < water_lvl:
			carved_ok += 1
		if wet_terrain.is_in_water(x, rz):
			in_water_ok += 1
		if not wet_terrain.is_in_water(x, rz + 22.0):
			bank_dry_ok += 1

	# 3B. Compare Cavalry wading along riverbed vs identical dry terrain
	# Run a single Aurelia Knight squad charging along the exact river centerline path
	# in wet_world (has_river=true) vs dry_world (has_river=false).
	var wet_stats: Dictionary = _simulate_river_cavalry_run(wet_params, wet_terrain)
	var dry_stats: Dictionary = _simulate_river_cavalry_run(dry_params, wet_terrain)

	var wet_avg_spd: float = float(wet_stats["avg_speed"])
	var dry_avg_spd: float = float(dry_stats["avg_speed"])
	var wet_peak_mom: float = float(wet_stats["peak_momentum"])
	var dry_peak_mom: float = float(dry_stats["peak_momentum"])
	var wet_water_ratio: float = float(wet_stats["in_water_ratio"])
	var speed_ratio: float = wet_avg_spd / maxf(0.01, dry_avg_spd)

	print("  Riverbed (water_level=%.2fm): %d/%d carved below water [%.2fm .. %.2fm], %d/%d is_in_water=true, %d/%d dry_bank=true" % [
		water_lvl, carved_ok, river_samples, min_bed_y, max_bed_y, in_water_ok, river_samples, bank_dry_ok, river_samples
	])
	print("  Cavalry Wading (in_water=%.0f%% of steps): avg_speed=%.2fm/s (%.1f%% of dry %.2fm/s) | peak_momentum=%.3f (dry=%.3f)" % [
		wet_water_ratio * 100.0, wet_avg_spd, speed_ratio * 100.0, dry_avg_spd, wet_peak_mom, dry_peak_mom
	])

	var ok: bool = (
		carved_ok == river_samples
		and in_water_ok == river_samples
		and bank_dry_ok == river_samples
		and wet_water_ratio >= 0.85
		and speed_ratio <= 0.78
		and wet_peak_mom <= 0.605
		and dry_peak_mom >= 0.85
		and wet_peak_mom < dry_peak_mom - 0.20
	)
	_record_check(
		"Test 3 (River Ford Mechanics)",
		ok,
		"bed=%.2f..%.2fm (<%.2fm), wet_spd=%.2f vs dry=%.2f (%.0f%%), wet_mom=%.2f (<=0.60) vs dry=%.2f" % [
			min_bed_y, max_bed_y, water_lvl, wet_avg_spd, dry_avg_spd, speed_ratio * 100.0, wet_peak_mom, dry_peak_mom
		]
	)


func _simulate_river_cavalry_run(p_params: BattleSceneParams, ref_river_terrain: TerrainHeightField) -> Dictionary:
	var start_x: float = -34.0
	var start_z: float = ref_river_terrain.river_center_z(start_x)
	var end_x: float = 42.0
	var end_z: float = ref_river_terrain.river_center_z(end_x)

	var setup: BattleSetup = BattleSetup.new()
	setup.terrain_seed = p_params.seed
	setup.scene_params = p_params.duplicate_params()
	setup.team_factions = {0: "aurelia", 1: "greystone"}
	# Single knight advancing straight down the river channel toward distant dummy target
	setup.add_squad(0, "aurelia_knight", 1, Vector2(start_x, start_z), Vector2(1.0, 0.0), false, "wedge")
	setup.add_squad(1, "greystone_sergeant", 2, Vector2(end_x, end_z), Vector2(-1.0, 0.0), false, "line")

	var world: BattleWorld = BattleWorld.new()
	world.initialize(setup, _registry, false)

	var cav_sq: SquadSim = world.squads[0]
	var dummy_sq: SquadSim = world.squads[1]
	dummy_sq.issue_hold()
	cav_sq.order = SquadSim.Order.CHARGE
	cav_sq.target_squad_id = dummy_sq.id

	var speed_sum: float = 0.0
	var speed_samples: int = 0
	var peak_mom: float = 0.0
	var water_steps: int = 0
	var total_steps: int = 0

	# Step 4.5 seconds (90 steps), placing a moving bait target ahead along the river centerline
	# so the charging knight stays strictly inside the riverbed channel without entering melee.
	for step_i: int in range(90):
		var rider: SoldierSim = cav_sq.soldiers[0]
		var bait_x: float = minf(60.0, rider.pos.x + 18.0)
		var bait_z: float = ref_river_terrain.river_center_z(bait_x)
		for ds: SoldierSim in dummy_sq.soldiers:
			ds.pos = Vector2(bait_x, bait_z)
			ds.target_slot = ds.pos
		dummy_sq.refresh_cache()
		cav_sq.order = SquadSim.Order.CHARGE
		cav_sq.target_squad_id = dummy_sq.id

		world.step(DT)
		world.clear_visual_events()

		total_steps += 1
		var in_w: bool = world.terrain.is_in_water(rider.pos.x, rider.pos.y)
		if in_w:
			water_steps += 1
		# Sample steady-state speed & peak momentum after initial 0.8s acceleration
		if step_i >= 16:
			speed_sum += rider.vel.length()
			speed_samples += 1
		if rider.charge_momentum > peak_mom:
			peak_mom = rider.charge_momentum

	return {
		"avg_speed": speed_sum / float(maxi(1, speed_samples)),
		"peak_momentum": peak_mom,
		"in_water_ratio": float(water_steps) / float(maxi(1, total_steps)),
	}


# ------------------------------------------------------------------------------
# Test 4: Siege Wall Blocking & Rampart Elevation
# Castle rampart sits at ~10.6m (>= 4.5m above courtyard), solid wall blocks
# direct movement, intact gate blocks passage, and cavalry cannot climb narrow
# siege ramps.
# ------------------------------------------------------------------------------
func _test_4_siege_wall_blocking_and_rampart_elevation() -> void:
	print("\n--- Test 4: Siege Wall Blocking & Rampart Elevation ---")
	var p: BattleSceneParams = BattleSceneParams.create_siege_default()
	var terrain: TerrainHeightField = TerrainHeightField.new(p.seed, p)
	var siege: SiegeLayout = terrain.siege_layout

	if siege == null:
		_record_check("Test 4 (Siege Wall & Rampart)", false, "terrain.siege_layout is null in siege mode")
		return

	# 4A. Rampart & Courtyard Elevation
	var courtyard_h: float = terrain.get_height(siege.flag_pos.x, siege.flag_pos.y)
	var west_rampart_h: float = terrain.get_height(-15.0, siege.wall_center_z)
	var east_rampart_h: float = terrain.get_height(15.0, siege.wall_center_z)
	var elev_delta: float = minf(west_rampart_h, east_rampart_h) - courtyard_h
	var elev_ok: bool = (
		absf(west_rampart_h - 10.6) <= 0.15
		and absf(east_rampart_h - 10.6) <= 0.15
		and elev_delta >= 4.5
	)

	# 4B. Solid front curtain wall blocks direct infantry & cavalry movement
	var wall_inf_res: Vector2 = siege.resolve_movement(Vector2(10.0, -14.0), Vector2(10.0, -16.8), false)
	var wall_cav_res: Vector2 = siege.resolve_movement(Vector2(10.0, -14.0), Vector2(10.0, -16.8), true)
	var side_wall_res: Vector2 = siege.resolve_movement(Vector2(-47.0, -30.0), Vector2(-43.0, -30.0), false)
	var rear_wall_res: Vector2 = siege.resolve_movement(Vector2(0.0, -51.0), Vector2(0.0, -47.0), false)
	var solid_wall_ok: bool = (
		wall_inf_res.y >= -14.85
		and wall_cav_res.y >= -14.85
		and side_wall_res.x <= -46.15
		and rear_wall_res.y <= -50.15
	)

	# 4C. Intact gate blocks passage for both infantry & cavalry
	var gate_inf_blocked: Vector2 = siege.resolve_movement(Vector2(0.0, -14.2), Vector2(0.0, -17.2), false)
	var gate_cav_blocked: Vector2 = siege.resolve_movement(Vector2(0.0, -14.2), Vector2(0.0, -17.2), true)
	var intact_gate_ok: bool = (
		not siege.gate_breached
		and gate_inf_blocked.y >= -14.75
		and gate_cav_blocked.y >= -14.65
	)

	# 4D. Cavalry cannot climb narrow siege ramps, while infantry CAN climb to rampart
	var inf_pos: Vector2 = Vector2(siege.west_ramp_center_x, -1.0)
	var cav_pos: Vector2 = Vector2(siege.west_ramp_center_x, -1.0)
	for _s: int in range(50):
		inf_pos = siege.resolve_movement(inf_pos, inf_pos + Vector2(0.0, -0.36), false)
		cav_pos = siege.resolve_movement(cav_pos, cav_pos + Vector2(0.0, -0.36), true)
	var inf_climbed_ok: bool = siege.is_on_rampart(inf_pos) and terrain.get_height(inf_pos.x, inf_pos.y) >= 10.4
	var cav_blocked_ramp_ok: bool = cav_pos.y >= -3.85 and not siege.is_on_rampart(cav_pos)

	# Also verify inner courtyard stair blocks cavalry from climbing up from inside
	var cav_inner: Vector2 = Vector2(siege.east_ramp_center_x, -29.0)
	for _s2: int in range(30):
		cav_inner = siege.resolve_movement(cav_inner, cav_inner + Vector2(0.0, 0.36), true)
	var cav_blocked_inner_ok: bool = cav_inner.y <= -27.15 and not siege.is_on_rampart(cav_inner)

	# 4E. Verify breaching the gate opens passage cleanly
	var breached_now: bool = siege.damage_gate(siege.gate_max_hp)
	var gate_cav_pass: Vector2 = siege.resolve_movement(Vector2(0.0, -14.2), Vector2(0.0, -17.2), true)
	var breached_pass_ok: bool = breached_now and siege.gate_breached and gate_cav_pass.y <= -17.0

	print("  Elevations: courtyard=%.2fm, west_rampart=%.2fm, east_rampart=%.2fm (delta=+%.2fm)" % [
		courtyard_h, west_rampart_h, east_rampart_h, elev_delta
	])
	print("  Wall Blocking: front_inf.y=%.2f, front_cav.y=%.2f, side.x=%.2f, rear.y=%.2f" % [
		wall_inf_res.y, wall_cav_res.y, side_wall_res.x, rear_wall_res.y
	])
	print("  Gate Intact->Breached: intact_inf.y=%.2f, intact_cav.y=%.2f | breached_cav.y=%.2f" % [
		gate_inf_blocked.y, gate_cav_blocked.y, gate_cav_pass.y
	])
	print("  West Ramp Climb: inf_end=(%.1f, %.1f, y=%.2fm, on_rampart=%s) | cav_end=(%.1f, %.1f, blocked=%s) | inner_cav.y=%.2f" % [
		inf_pos.x, inf_pos.y, terrain.get_height(inf_pos.x, inf_pos.y), str(siege.is_on_rampart(inf_pos)),
		cav_pos.x, cav_pos.y, str(cav_blocked_ramp_ok), cav_inner.y
	])

	var ok: bool = (
		elev_ok
		and solid_wall_ok
		and intact_gate_ok
		and inf_climbed_ok
		and cav_blocked_ramp_ok
		and cav_blocked_inner_ok
		and breached_pass_ok
	)
	_record_check(
		"Test 4 (Siege Wall & Rampart)",
		ok,
		"rampart=%.1fm (+%.1fm), wall_blocked=%s, gate_blocked=%s->pass=%s, inf_ramp=%s, cav_ramp_blocked=%s" % [
			west_rampart_h, elev_delta, str(solid_wall_ok), str(intact_gate_ok), str(breached_pass_ok),
			str(inf_climbed_ok), str(cav_blocked_ramp_ok and cav_blocked_inner_ok)
		]
	)


# ------------------------------------------------------------------------------
# Test 5: Siege Gate Breach & Assault Flow
# Full automated Siege Battle (BattleSetup.create_from_params(
# BattleSceneParams.create_siege_default()) with both Team 0 & Team 1 AI
# enabled) -- verify gate takes damage and breaches cleanly, attackers climb
# ramps / storm breached gate, zero runtime errors, and battle finishes cleanly.
# ------------------------------------------------------------------------------
func _test_5_siege_gate_breach_and_assault_flow() -> void:
	print("\n--- Test 5: Siege Gate Breach & Assault Flow (Full AI vs AI Siege) ---")
	var params: BattleSceneParams = BattleSceneParams.create_siege_default()
	var setup: BattleSetup = BattleSetup.create_from_params(params)
	var world: BattleWorld = BattleWorld.new()
	if not world.initialize(setup, _registry, true):
		_record_check("Test 5 (Siege Assault Flow)", false, "BattleWorld.initialize failed")
		return
	world.enable_ai_for_team(0, true)

	var siege: SiegeLayout = world.siege_layout
	if siege == null:
		_record_check("Test 5 (Siege Assault Flow)", false, "world.siege_layout is null")
		return

	var t0_init: int = world.get_team_initial_count(0)
	var t1_init: int = world.get_team_initial_count(1)
	var gate_hit_count: int = 0
	var gate_damage_total: float = 0.0
	var gate_breach_time: float = -1.0
	var max_attackers_on_ramps: int = 0
	var max_attackers_on_ramparts: int = 0
	var max_attackers_in_courtyard: int = 0
	var max_cav_in_courtyard: int = 0
	var max_capture_progress: float = 0.0
	var cav_rampart_violations: int = 0
	var nan_pos_violations: int = 0

	var steps: int = int(MAX_SIEGE_TIME / DT)
	for _i: int in range(steps):
		world.step(DT)

		for ev: Dictionary in world.recent_gate_hits:
			gate_hit_count += 1
			gate_damage_total += float(ev.get("damage", 0.0))
		world.clear_visual_events()

		if siege.gate_breached and gate_breach_time < 0.0:
			gate_breach_time = world.elapsed_time

		max_capture_progress = maxf(max_capture_progress, siege.capture_progress)

		var att_ramps: int = 0
		var att_ramparts: int = 0
		var att_court: int = 0
		var cav_court: int = 0
		for s: SoldierSim in world.all_soldiers:
			if not s.alive or s.exited_map:
				continue
			if is_nan(s.pos.x) or is_nan(s.pos.y):
				nan_pos_violations += 1
				continue
			if s.mounted and siege.is_on_rampart(s.pos):
				cav_rampart_violations += 1
			if s.team == 0 and not s.routing:
				if siege.is_in_ramp_corridor(s.pos):
					att_ramps += 1
				if siege.is_on_rampart(s.pos):
					att_ramparts += 1
				if siege.is_inside_courtyard(s.pos):
					att_court += 1
					if s.mounted:
						cav_court += 1

		max_attackers_on_ramps = maxi(max_attackers_on_ramps, att_ramps)
		max_attackers_on_ramparts = maxi(max_attackers_on_ramparts, att_ramparts)
		max_attackers_in_courtyard = maxi(max_attackers_in_courtyard, att_court)
		max_cav_in_courtyard = maxi(max_cav_in_courtyard, cav_court)

		if world.battle_over:
			break

	var res: BattleResult = world.build_result()
	var t0: Dictionary = res.team_totals[0] as Dictionary
	var t1: Dictionary = res.team_totals[1] as Dictionary

	print("  Forces: Attackers=%d (Aurelia) vs Defenders=%d (Greystone)" % [t0_init, t1_init])
	print("  Finished: %s | Duration: %.1fs | Winner: Team %d (%s)" % [
		str(res.finished), res.elapsed_time, res.winner_team,
		String(res.team_factions.get(res.winner_team, "draw"))
	])
	print("  Main Gate: hits=%d, total_dmg=%.0f, end_hp=%.0f/%.0f, breached=%s (at %.1fs)" % [
		gate_hit_count, gate_damage_total, siege.gate_hp, siege.gate_max_hp,
		str(siege.gate_breached), gate_breach_time
	])
	print("  Assault Telemetry: peak_on_ramps=%d, peak_on_ramparts=%d, peak_in_courtyard=%d (cav=%d), peak_capture=%.2f" % [
		max_attackers_on_ramps, max_attackers_on_ramparts, max_attackers_in_courtyard,
		max_cav_in_courtyard, max_capture_progress
	])
	print("  Integrity Checks: cav_rampart_violations=%d, nan_pos_violations=%d" % [
		cav_rampart_violations, nan_pos_violations
	])
	print("  Team 0 (Attackers): surv=%d, cas=%d, rout=%d, kills=%d" % [
		int(t0["survivors"]), int(t0["casualties"]), int(t0["routed"]), int(t0["kills"])
	])
	print("  Team 1 (Defenders): surv=%d, cas=%d, rout=%d, kills=%d" % [
		int(t1["survivors"]), int(t1["casualties"]), int(t1["routed"]), int(t1["kills"])
	])

	var ok: bool = (
		gate_hit_count >= 10
		and siege.gate_breached
		and gate_breach_time > 0.0
		and max_attackers_on_ramps >= 5
		and max_attackers_on_ramparts >= 3
		and max_attackers_in_courtyard >= 5
		and cav_rampart_violations == 0
		and nan_pos_violations == 0
		and res.finished
		and (res.winner_team == 0 or res.winner_team == 1)
	)
	_record_check(
		"Test 5 (Siege Gate Breach & Assault Flow)",
		ok,
		"breached@%.1fs (%d hits), ramps=%d, ramparts=%d, courtyard=%d (cav=%d), winner=Team %d in %.1fs" % [
			gate_breach_time, gate_hit_count, max_attackers_on_ramps, max_attackers_on_ramparts,
			max_attackers_in_courtyard, max_cav_in_courtyard, res.winner_team, res.elapsed_time
		]
	)


# ------------------------------------------------------------------------------
# Test 6: Courtyard Keep Capture Victory
# Attackers holding siege_layout.flag_pos uncontested drive capture_progress
# from 0.0 -> 1.0 and trigger Team 0 Siege Victory cleanly (even while defenders
# remain alive outside the capture zone).
# ------------------------------------------------------------------------------
func _test_6_courtyard_keep_capture_victory() -> void:
	print("\n--- Test 6: Courtyard Keep Capture Victory ---")
	var params: BattleSceneParams = BattleSceneParams.create_siege_default()
	var setup: BattleSetup = BattleSetup.new()
	setup.terrain_seed = params.seed
	setup.scene_params = params
	setup.team_factions = {0: "aurelia", 1: "greystone"}

	# Team 0 squad deployed directly at the Courtyard Keep Capture Flag (0, -34)
	setup.add_squad(0, "aurelia_sergeant", 12, Vector2(0.0, -34.0), Vector2(0.0, -1.0), true, "shield_wall")
	# Team 1 defender stationed on the far West Rampart (-35, -18), well outside capture_radius (12m),
	# so victory MUST come strictly from Keep Capture (capture_progress == 1.0), NOT defender elimination!
	setup.add_squad(1, "greystone_sergeant", 12, Vector2(-35.0, -18.0), Vector2(0.0, 1.0), true, "shield_wall")

	var world: BattleWorld = BattleWorld.new()
	if not world.initialize(setup, _registry, false):
		_record_check("Test 6 (Courtyard Keep Capture)", false, "BattleWorld.initialize failed")
		return

	var siege: SiegeLayout = world.siege_layout
	if siege == null:
		_record_check("Test 6 (Courtyard Keep Capture)", false, "world.siege_layout is null")
		return

	var att_sq: SquadSim = world.squads[0]
	var def_sq: SquadSim = world.squads[1]
	att_sq.issue_hold()
	def_sq.issue_hold()

	var initial_progress: float = siege.capture_progress
	var saw_mid_progress: bool = false
	var saw_contested: bool = false
	var monotonic_ok: bool = true
	var prev_progress: float = initial_progress

	var max_steps: int = int(30.0 / DT)
	for _i: int in range(max_steps):
		world.step(DT)
		world.clear_visual_events()

		if siege.capture_progress < prev_progress - 0.0001:
			monotonic_ok = false
		prev_progress = siege.capture_progress
		if siege.capture_progress >= 0.45 and siege.capture_progress <= 0.65:
			saw_mid_progress = true
		if siege.capture_contested:
			saw_contested = true

		if world.battle_over:
			break

	var res: BattleResult = world.build_result()
	var def_fighting_at_end: int = world.get_team_fighting_count(1)
	var att_in_zone: int = siege.capture_attacker_count
	var def_in_zone: int = siege.capture_defender_count

	print("  Capture Progress: %.2f -> %.2f in %.2fs (monotonic=%s, mid_sampled=%s, contested=%s)" % [
		initial_progress, siege.capture_progress, res.elapsed_time,
		str(monotonic_ok), str(saw_mid_progress), str(saw_contested)
	])
	print("  Zone Counts at End: attackers=%d, defenders=%d | Defenders Still Fighting on Wall: %d/12" % [
		att_in_zone, def_in_zone, def_fighting_at_end
	])
	print("  Battle Result: finished=%s, winner=Team %d" % [str(res.finished), res.winner_team])

	var ok: bool = (
		initial_progress == 0.0
		and monotonic_ok
		and saw_mid_progress
		and not saw_contested
		and siege.capture_progress >= 1.0
		and att_in_zone == 12
		and def_in_zone == 0
		and def_fighting_at_end == 12
		and res.finished
		and res.winner_team == 0
		and res.elapsed_time >= 11.5
		and res.elapsed_time <= 13.0
	)
	_record_check(
		"Test 6 (Courtyard Keep Capture Victory)",
		ok,
		"progress=0.0->%.2f in %.2fs, winner=Team %d while %d defenders still alive" % [
			siege.capture_progress, res.elapsed_time, res.winner_team, def_fighting_at_end
		]
	)
