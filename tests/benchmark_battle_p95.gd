extends SceneTree
## Opt-in Headless Battle Simulation P50/P95/P99 Step-Time Benchmark.
## Measures pure 30 Hz BattleWorld.step() latency on typical armies and the 432-soldier custom cap
## (both Field and Siege) to guide PERF-05 optimization priorities.
## Run: Godot_v4.7.2-stable_win64_console.exe --headless --path . -s res://tests/benchmark_battle_p95.gd

const DT: float = 1.0 / 30.0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var reg: DataRegistry = DataRegistry.new()
	if not reg.load_all():
		push_error("DataRegistry failed to load")
		quit(1)
		return

	print("=== BattleWorld 30 Hz Simulation Step Benchmark (budget = 33.33 ms/step, 2x = 16.67 ms) ===")
	_bench_case(reg, "typical_field_120", "field", [
		{"unit_id": "aurelia_sergeant", "count": 20, "is_commander": true},
		{"unit_id": "aurelia_crossbowman", "count": 16},
		{"unit_id": "aurelia_knight", "count": 12},
		{"unit_id": "ashland_horse_archer", "count": 12},
	], [
		{"unit_id": "greystone_pikeman", "count": 20, "is_commander": true},
		{"unit_id": "greystone_crossbowman", "count": 16},
		{"unit_id": "valgard_huscarl", "count": 12},
		{"unit_id": "solari_mamluke", "count": 12},
	], 450)

	_bench_case(reg, "typical_siege_144", "siege", [
		{"unit_id": "aurelia_sergeant", "count": 24, "is_commander": true},
		{"unit_id": "aurelia_sergeant", "count": 24},
		{"unit_id": "aurelia_crossbowman", "count": 24},
	], [
		{"unit_id": "greystone_pikeman", "count": 24, "is_commander": true},
		{"unit_id": "greystone_sergeant", "count": 24},
		{"unit_id": "greystone_sharpshooter", "count": 24},
	], 450)

	_bench_case(reg, "custom_cap_field_432", "field", [
		{"unit_id": "aurelia_sergeant", "count": 36, "is_commander": true},
		{"unit_id": "aurelia_sergeant", "count": 36},
		{"unit_id": "aurelia_crossbowman", "count": 36},
		{"unit_id": "aurelia_knight", "count": 36},
		{"unit_id": "ashland_horse_archer", "count": 36},
		{"unit_id": "valgard_huscarl", "count": 36},
	], [
		{"unit_id": "greystone_pikeman", "count": 36, "is_commander": true},
		{"unit_id": "greystone_sergeant", "count": 36},
		{"unit_id": "greystone_sharpshooter", "count": 36},
		{"unit_id": "solari_mamluke", "count": 36},
		{"unit_id": "ashland_veteran_horse_archer", "count": 36},
		{"unit_id": "frostmarch_marksman", "count": 36},
	], 450)

	_bench_case(reg, "custom_cap_siege_432", "siege", [
		{"unit_id": "aurelia_sergeant", "count": 36, "is_commander": true},
		{"unit_id": "aurelia_sergeant", "count": 36},
		{"unit_id": "valgard_huscarl", "count": 36},
		{"unit_id": "valgard_huscarl", "count": 36},
		{"unit_id": "aurelia_crossbowman", "count": 36},
		{"unit_id": "frostmarch_marksman", "count": 36},
	], [
		{"unit_id": "greystone_pikeman", "count": 36, "is_commander": true},
		{"unit_id": "greystone_sergeant", "count": 36},
		{"unit_id": "greystone_sergeant", "count": 36},
		{"unit_id": "greystone_halberdier", "count": 36},
		{"unit_id": "greystone_sharpshooter", "count": 36},
		{"unit_id": "greystone_crossbowman", "count": 36},
	], 450)

	quit(0)


func _bench_case(
	reg: DataRegistry,
	label: String,
	mode: String,
	r0: Array[Dictionary],
	r1: Array[Dictionary],
	max_steps: int
) -> void:
	var params: BattleSceneParams = BattleSceneParams.new()
	params.battle_mode = mode
	params.seed = 424242
	params.ruggedness = 0.45
	params.forest_density = 0.35
	params.has_river = (mode == "field")
	params.team0_ai_tier = 4
	params.team1_ai_tier = 4
	var setup: BattleSetup = BattleSetup.create_custom_battle(reg, params, "aurelia", r0, "greystone", r1)

	var t_init0: int = Time.get_ticks_usec()
	var w: BattleWorld = BattleWorld.new()
	w.initialize(setup, reg)
	var init_ms: float = float(Time.get_ticks_usec() - t_init0) / 1000.0

	var samples: Array[float] = []
	samples.resize(0)
	var peak_proj: int = 0
	var steps_run: int = 0
	for _i in range(max_steps):
		if w.battle_over:
			break
		var t0: int = Time.get_ticks_usec()
		w.step(DT)
		var ms: float = float(Time.get_ticks_usec() - t0) / 1000.0
		samples.append(ms)
		peak_proj = maxi(peak_proj, w.projectiles.size())
		steps_run += 1

	samples.sort()
	var n: int = samples.size()
	var sum_ms: float = 0.0
	for v in samples:
		sum_ms += v
	var avg_ms: float = sum_ms / float(maxi(1, n))
	var p50: float = samples[int(floor(float(n - 1) * 0.50))] if n > 0 else 0.0
	var p95: float = samples[int(floor(float(n - 1) * 0.95))] if n > 0 else 0.0
	var p99: float = samples[int(floor(float(n - 1) * 0.99))] if n > 0 else 0.0
	var max_ms: float = samples[n - 1] if n > 0 else 0.0
	print("%-22s | units=%3d | init=%6.2fms | steps=%3d | avg=%5.2fms | p50=%5.2fms | p95=%5.2fms | p99=%5.2fms | max=%5.2fms | peak_proj=%3d" % [
		label, w.all_soldiers.size(), init_ms, steps_run, avg_ms, p50, p95, p99, max_ms, peak_proj
	])
