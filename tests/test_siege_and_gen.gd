extends SceneTree
## Headless Automated Verification Suite for Calardia's Procedural Scene Generator
## and 4-Ladder Siege Assault (v0.3.0).
## Run: Godot_v4.7.2-stable_win64_console.exe --headless --path "e:\Workplace_Tanhaowen\calardia" --script res://tests/test_siege_and_gen.gd

const DT: float = 0.05

var _registry: DataRegistry
var _passed: int = 0
var _failed: int = 0


func _init() -> void:
	print("=========================================================================")
	print("  CALARDIA SCENE GENERATOR & 4-LADDER SIEGE ASSAULT TEST SUITE (v0.3.0)")
	print("=========================================================================")

	_registry = DataRegistry.new()
	if not _registry.load_all():
		push_error("Failed to load DataRegistry!")
		quit(1)
		return

	_test_1_seed_determinism()
	_test_2_elevation_scaling()
	_test_3_river_ford_mechanics()
	_test_4_sealed_walls_and_ladder_access()
	_test_5_ladder_raise_climb_and_pushdown()
	_test_6_full_ladder_siege_and_keep_capture()
	_test_7_archetype_diversity_and_spawn_elevation()

	print("=========================================================================")
	print("  SUMMARY: %d / %d PASSED (%d FAILED)" % [_passed, _passed + _failed, _failed])
	print("=========================================================================")
	quit(0 if _failed == 0 else 1)


func _record(label: String, ok: bool, detail: String) -> void:
	if ok:
		_passed += 1
		print("[PASS] %s -- %s" % [label, detail])
	else:
		_failed += 1
		print("[FAIL] %s -- %s" % [label, detail])


func _test_1_seed_determinism() -> void:
	print("\n--- Test 1: Seed Determinism ---")
	var p1: BattleSceneParams = BattleSceneParams.create_field_default(424242)
	p1.biome = "highland"
	p1.ruggedness = 0.72
	p1.has_river = true

	var t1a: TerrainHeightField = TerrainHeightField.new(p1.seed, p1.duplicate_params())
	var t1b: TerrainHeightField = TerrainHeightField.new(p1.seed, p1.duplicate_params())

	var p2: BattleSceneParams = p1.duplicate_params()
	p2.seed = 987654
	var t2: TerrainHeightField = TerrainHeightField.new(p2.seed, p2)

	var exact_matches: int = 0
	var max_same_diff: float = 0.0
	var max_other_diff: float = 0.0
	var distinct_pts: int = 0
	for iz in range(10):
		for ix in range(10):
			var x: float = -60.0 + float(ix) * 13.3
			var z: float = -60.0 + float(iz) * 13.3
			var h1a: float = t1a.get_height(x, z)
			var h1b: float = t1b.get_height(x, z)
			var h2: float = t2.get_height(x, z)
			var d_same: float = absf(h1a - h1b)
			max_same_diff = maxf(max_same_diff, d_same)
			if d_same == 0.0 and t1a.is_in_water(x, z) == t1b.is_in_water(x, z):
				exact_matches += 1
			var d_other: float = absf(h1a - h2)
			max_other_diff = maxf(max_other_diff, d_other)
			if d_other > 0.25:
				distinct_pts += 1

	var ok: bool = (exact_matches == 100 and max_same_diff == 0.0 and max_other_diff >= 2.0 and distinct_pts >= 50)
	_record("Test 1 (Seed Determinism)", ok, "same=%d/100 exact, diff_max=%.2fm (%d/100 distinct)" % [exact_matches, max_other_diff, distinct_pts])


func _test_2_elevation_scaling() -> void:
	print("\n--- Test 2: Dramatic Elevation Scaling ---")
	var peaks: Array[float] = []
	for rug in [0.0, 0.65, 1.0]:
		var p: BattleSceneParams = BattleSceneParams.create_field_default(104729)
		p.ruggedness = float(rug)
		var tf: TerrainHeightField = TerrainHeightField.new(p.seed, p)
		var peak_h: float = -999.0
		for iz in range(-65, 66, 5):
			for ix in range(-65, 66, 5):
				peak_h = maxf(peak_h, tf.get_height(float(ix), float(iz)))
		peaks.append(peak_h)

	var ok: bool = (peaks[0] < 6.0 and peaks[1] >= 10.0 and peaks[2] >= 14.0 and peaks[0] < peaks[1] and peaks[1] < peaks[2])
	_record("Test 2 (Elevation Scaling)", ok, "peaks: rug0=%.2fm < rug0.65=%.2fm < rug1.0=%.2fm" % [peaks[0], peaks[1], peaks[2]])


func _test_3_river_ford_mechanics() -> void:
	print("\n--- Test 3: River Ford Mechanics ---")
	var p_wet: BattleSceneParams = BattleSceneParams.create_field_default(104729)
	p_wet.has_river = true
	var tf_wet: TerrainHeightField = TerrainHeightField.new(p_wet.seed, p_wet)

	var wet_hits: int = 0
	for ix in range(-50, 51, 5):
		var cz: float = tf_wet.river_center_z(float(ix))
		if tf_wet.get_height(float(ix), cz) < tf_wet.get_water_level() and tf_wet.is_in_water(float(ix), cz):
			wet_hits += 1

	var s_wet: BattleSetup = BattleSetup.new()
	s_wet.scene_params = p_wet
	s_wet.terrain_seed = p_wet.seed
	var cz0: float = tf_wet.river_center_z(-20.0)
	s_wet.squads = [
		{"team": 0, "unit_id": "aurelia_knight", "count": 6, "start_pos": Vector2(-20.0, cz0), "facing": Vector2(1.0, 0.0)},
		{"team": 1, "unit_id": "greystone_sergeant", "count": 6, "start_pos": Vector2(55.0, -55.0), "facing": Vector2(0.0, 1.0)},
	]
	var w_wet: BattleWorld = BattleWorld.new()
	w_wet.initialize(s_wet, _registry, false)
	w_wet.squads[0].issue_move(Vector2(20.0, tf_wet.river_center_z(20.0)), Vector2(1.0, 0.0))

	var p_dry: BattleSceneParams = p_wet.duplicate_params()
	p_dry.has_river = false
	var s_dry: BattleSetup = BattleSetup.new()
	s_dry.scene_params = p_dry
	s_dry.terrain_seed = p_dry.seed
	s_dry.squads = [
		{"team": 0, "unit_id": "aurelia_knight", "count": 6, "start_pos": Vector2(-20.0, cz0), "facing": Vector2(1.0, 0.0)},
		{"team": 1, "unit_id": "greystone_sergeant", "count": 6, "start_pos": Vector2(55.0, -55.0), "facing": Vector2(0.0, 1.0)},
	]
	var w_dry: BattleWorld = BattleWorld.new()
	w_dry.initialize(s_dry, _registry, false)
	w_dry.squads[0].issue_move(Vector2(20.0, cz0), Vector2(1.0, 0.0))

	var wet_mom: float = 0.0
	var dry_mom: float = 0.0
	var wet_spd_sum: float = 0.0
	var dry_spd_sum: float = 0.0
	for _i in range(40):
		w_wet.step(DT)
		w_dry.step(DT)
		var sw: SoldierSim = w_wet.squads[0].soldiers[0]
		var sd: SoldierSim = w_dry.squads[0].soldiers[0]
		wet_mom = maxf(wet_mom, sw.charge_momentum)
		dry_mom = maxf(dry_mom, sd.charge_momentum)
		wet_spd_sum += sw.vel.length()
		dry_spd_sum += sd.vel.length()

	var ok: bool = (wet_hits == 21 and wet_spd_sum < dry_spd_sum * 0.82 and wet_mom <= 0.62 and dry_mom > 0.85)
	_record("Test 3 (River Ford)", ok, "carved=%d/21, wet_spd=%.1f vs dry=%.1f, wet_mom=%.2f vs dry=%.2f" % [wet_hits, wet_spd_sum / 40.0, dry_spd_sum / 40.0, wet_mom, dry_mom])


func _test_4_sealed_walls_and_ladder_access() -> void:
	print("\n--- Test 4: Sealed Walls/Gate & Closed-Until-Raised Ladders ---")
	var params: BattleSceneParams = BattleSceneParams.create_siege_default(204811)
	var tf: TerrainHeightField = TerrainHeightField.new(params.seed, params)
	var sl: SiegeLayout = tf.siege_layout
	var engines: Array[SiegeEngineSim] = sl.create_default_engines()

	var engine_count_ok: bool = (engines.size() == 4)
	var all_ladders_flat: bool = (sl.ladders_raised_count == 0)
	for eng in engines:
		if eng.kind != SiegeEngineSim.Kind.LADDER or eng.raised_progress != 0.0:
			all_ladders_flat = false

	# Solid wall, sealed main gate, and unraised ladder lanes all block movement
	var gate_blocked: Vector2 = sl.resolve_movement(Vector2(0.0, -14.6), Vector2(0.0, -18.5), false)
	var wall_blocked: Vector2 = sl.resolve_movement(Vector2(-30.0, -14.6), Vector2(-30.0, -18.5), false)
	var ladder_closed: Vector2 = sl.resolve_movement(Vector2(-23.0, -14.6), Vector2(-23.0, -18.5), false)

	# Raise West Left Ladder -> infantry climbs smoothly to 10.6m battlements, cavalry remains blocked
	engines[0].raised_progress = 1.0
	engines[0].docked = true
	sl.sync_engine_access(engines)

	var inf_pos: Vector2 = Vector2(-23.0, -10.5)
	for _step in range(18):
		inf_pos = sl.resolve_movement(inf_pos, inf_pos + Vector2(0.0, -0.5), false)
	var cav_pos: Vector2 = sl.resolve_movement(Vector2(-23.0, -14.6), Vector2(-23.0, -18.5), true)
	var rampart_y: float = tf.get_height(-23.0, -18.0)

	var ok: bool = (
		engine_count_ok
		and all_ladders_flat
		and gate_blocked.y >= -15.1
		and wall_blocked.y >= -15.1
		and ladder_closed.y >= -15.1
		and sl.is_on_rampart(inf_pos)
		and cav_pos.y >= -15.1
		and absf(rampart_y - 10.6) < 0.25
	)
	_record("Test 4 (Sealed Gate & Ladders)", ok, "engines=4, gate_blk=%.1f, closed_lad=%.1f, inf_on_wall=%s (y=%.1fm), cav_blk=%.1f" % [gate_blocked.y, ladder_closed.y, str(sl.is_on_rampart(inf_pos)), rampart_y, cav_pos.y])


func _test_5_ladder_raise_climb_and_pushdown() -> void:
	print("\n--- Test 5: Ladder Raise, Climb & Defender Push-Down ---")
	var params: BattleSceneParams = BattleSceneParams.create_siege_default(204811)
	var setup: BattleSetup = BattleSetup.new()
	setup.scene_params = params
	setup.terrain_seed = params.seed
	setup.squads = [
		{"team": 0, "unit_id": "aurelia_sergeant", "count": 16, "start_pos": Vector2(-23.0, -5.0), "facing": Vector2(0.0, -1.0)},
		{"team": 1, "unit_id": "greystone_sergeant", "count": 16, "start_pos": Vector2(23.0, -18.0), "facing": Vector2(0.0, 1.0)},
	]
	var world: BattleWorld = BattleWorld.new()
	world.initialize(setup, _registry, false)

	var west_lad: SiegeEngineSim = world.get_siege_engine(1)
	var east_lad: SiegeEngineSim = world.get_siege_engine(4)
	world.command_squad_to_engine(world.squads[0].id, west_lad.id)

	# Pre-raise East Ladder with defenders standing uncontested at its top -> should be pushed down!
	east_lad.raised_progress = 1.0
	east_lad.docked = true
	world.siege_layout.sync_engine_access(world.siege_engines)

	var raised_event: bool = false
	var pushed_event: bool = false
	var peak_rampart_climbers: int = 0
	for _i in range(280):
		world.step(DT)
		for ev in world.recent_siege_events:
			var t: String = String(ev.get("type", ""))
			if t == "ladder_raised" and int(ev.get("engine_id", 0)) == west_lad.id:
				raised_event = true
			elif t == "ladder_pushed" and int(ev.get("engine_id", 0)) == east_lad.id:
				pushed_event = true
		world.clear_visual_events()

		var on_wall: int = 0
		for s in world.squads[0].soldiers:
			if s.alive and world.siege_layout.is_on_rampart(s.pos):
				on_wall += 1
		peak_rampart_climbers = maxi(peak_rampart_climbers, on_wall)
		if raised_event and pushed_event and peak_rampart_climbers >= 6:
			break

	var ok: bool = (raised_event and pushed_event and west_lad.is_ladder_raised() and not east_lad.is_ladder_raised() and peak_rampart_climbers >= 6)
	_record("Test 5 (Raise/Climb/PushDown)", ok, "raised=%s, pushed=%s, climbers_on_wall=%d" % [str(raised_event), str(pushed_event), peak_rampart_climbers])


func _test_6_full_ladder_siege_and_keep_capture() -> void:
	print("\n--- Test 6: Full 2x Assault vs 104 Ladder Siege Assault & Courtyard Keep Capture ---")
	# 6A: Full AI vs AI Ladder Siege Assault
	var params: BattleSceneParams = BattleSceneParams.create_siege_default(204811)
	var setup: BattleSetup = BattleSetup.create_from_params(params)
	# Walls give the garrison a real edge (v0.8 balance), so an even assault is expected to fail.
	# Double the assault column here so this test still exercises ladder -> rampart -> courtyard pathing.
	var extra: Array[Dictionary] = []
	for spec in setup.squads:
		if int(spec.get("team", 0)) == 0:
			var dup: Dictionary = (spec as Dictionary).duplicate(true)
			dup["start_pos"] = (dup["start_pos"] as Vector2) + Vector2(0.0, 7.0)
			dup["is_commander"] = false
			extra.append(dup)
	setup.squads.append_array(extra)
	var world: BattleWorld = BattleWorld.new()
	world.initialize(setup, _registry, true)
	world.enable_ai_for_team(0, true)

	var raised_events: int = 0
	var peak_courtyard_att: int = 0
	var nan_violations: int = 0
	var steps: int = 0
	while not world.battle_over and steps < 3600:
		world.step(DT)
		steps += 1
		for ev in world.recent_siege_events:
			if String(ev.get("type", "")) == "ladder_raised":
				raised_events += 1
		world.clear_visual_events()

		var cy_att: int = 0
		for s in world.all_soldiers:
			if is_nan(s.pos.x) or is_nan(s.pos.y):
				nan_violations += 1
			if s.alive and s.team == 0 and world.siege_layout.is_inside_courtyard(s.pos):
				cy_att += 1
		peak_courtyard_att = maxi(peak_courtyard_att, cy_att)

	# 6B: Uncontested Courtyard Keep Capture Victory
	var cap_setup: BattleSetup = BattleSetup.new()
	cap_setup.scene_params = params.duplicate_params()
	cap_setup.terrain_seed = params.seed
	cap_setup.squads = [
		{"team": 0, "unit_id": "aurelia_sergeant", "count": 12, "start_pos": Vector2(0.0, -34.0), "facing": Vector2(0.0, -1.0)},
		{"team": 1, "unit_id": "greystone_sharpshooter", "count": 12, "start_pos": Vector2(-34.0, -18.0), "facing": Vector2(0.0, 1.0)},
	]
	var cap_world: BattleWorld = BattleWorld.new()
	cap_world.initialize(cap_setup, _registry, false)
	var cap_steps: int = 0
	while not cap_world.battle_over and cap_steps < 400:
		cap_world.step(DT)
		cap_steps += 1

	var ok: bool = (
		world.battle_over
		and world.siege_engines.size() == 4
		and raised_events >= 2
		and peak_courtyard_att >= 4
		and nan_violations == 0
		and cap_world.battle_over
		and cap_world.winner_team == 0
		and cap_world.siege_layout.capture_progress >= 0.99
	)
	_record(
		"Test 6 (Full Ladder Siege & Keep)",
		ok,
		"siege_done=%s (%.1fs, winner=T%d, raised=%d, courtyard_att=%d) | keep_cap=%.2f (%.1fs, winner=T%d)" % [
			str(world.battle_over), world.elapsed_time, world.winner_team, raised_events, peak_courtyard_att,
			cap_world.siege_layout.capture_progress, cap_world.elapsed_time, cap_world.winner_team
		]
	)


func _test_7_archetype_diversity_and_spawn_elevation() -> void:
	print("\n--- Test 7: Multi-Archetype Diversity & Non-Forced Spawn High Ground ---")
	# 7A: Standard rug=0.65 across 24 seeds yields >=4 distinct archetypes & >=65% flat/non-high-ground spawns
	var arch_counts: Dictionary = {}
	var flat_spawns_std: int = 0
	for i in range(24):
		var p: BattleSceneParams = BattleSceneParams.create_field_default(100001 + i * 9973)
		p.ruggedness = 0.65
		var tf: TerrainHeightField = TerrainHeightField.new(p.seed, p)
		arch_counts[tf.archetype] = int(arch_counts.get(tf.archetype, 0)) + 1
		if tf.get_height(0.0, 30.0) < 6.5:
			flat_spawns_std += 1

	# 7B: Plains rug=0.25 across 16 seeds produces open_plains frequently & ZERO spawns on high ground (>=6.5m)
	var plains_cnt: int = 0
	var plains_high_spawns: int = 0
	for i in range(16):
		var pp: BattleSceneParams = BattleSceneParams.create_field_default(300007 + i * 7919)
		pp.ruggedness = 0.25
		var tfp: TerrainHeightField = TerrainHeightField.new(pp.seed, pp)
		if tfp.archetype == TerrainHeightField.ARCHETYPE_OPEN_PLAINS:
			plains_cnt += 1
		if tfp.get_height(0.0, 30.0) >= 6.5 or tfp.get_height(0.0, -30.0) >= 6.5:
			plains_high_spawns += 1

	# 7C: Tutorial seed 202601 preserves south ridge at (2, 31) elevated above (-26, 46)
	var p_tut: BattleSceneParams = BattleSceneParams.create_field_default(202601)
	p_tut.ruggedness = 0.55
	var tf_tut: TerrainHeightField = TerrainHeightField.new(202601, p_tut)
	var tut_ridge_h: float = tf_tut.get_height(2.0, 31.0)
	var tut_dip_h: float = tf_tut.get_height(-26.0, 46.0)

	var ok: bool = (
		arch_counts.size() >= 4
		and flat_spawns_std >= 16
		and plains_cnt >= 4
		and plains_high_spawns == 0
		and tf_tut.archetype == TerrainHeightField.ARCHETYPE_TUTORIAL_RIDGE
		and tut_ridge_h > tut_dip_h + 2.0
	)
	_record(
		"Test 7 (Multi-Archetype Diversity & Flat Spawn Variety)",
		ok,
		"archs=%s flat_std=%d/24 plains=%d/16 high_on_plains=%d tut=%.1fm>%.1fm" % [
			str(arch_counts), flat_spawns_std, plains_cnt, plains_high_spawns, tut_ridge_h, tut_dip_h
		]
	)
