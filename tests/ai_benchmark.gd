extends SceneTree
## Headless AI tier ladder benchmark (wide coverage, shardable for parallel runs).
## Usage:
##   godot --headless --path . -s tests/ai_benchmark.gd -- --pairs=5v1,4v2 --shard=0 --nshards=1
##        [--quick] [--matchups=mirror] [--faction=ashland] [--hi_override=posture_skill:1,cycle_charge:false]
## Each pair "AvB" is played across faction matchups x terrains x seeds with both side assignments
## (sides are swapped because the simulation has a measurable team-order bias).
## --hi_override patches the higher tier's profile for ablation studies.
## Run several shards in parallel processes and aggregate the BENCH lines.
## Prints one machine-readable line per battle:
##   BENCH,<hi>,<lo>,<f0>,<f1>,<terrain>,<seed>,<hi_team>,<winner>,<hi_fight>,<lo_fight>,<hi_surv>,<lo_surv>,<time>

const SIM_DT: float = 1.0 / 30.0
const MAX_SEC: float = 150.0

const ALL_MATCHUPS: Array = [
	["aurelia", "aurelia"], ["greystone", "greystone"], ["valgard", "valgard"],
	["frostmarch", "frostmarch"], ["ashland", "ashland"], ["solari", "solari"],
	["aurelia", "greystone"], ["valgard", "frostmarch"], ["ashland", "solari"],
	["aurelia", "ashland"], ["greystone", "valgard"], ["frostmarch", "solari"],
]
const TERRAINS: Array[String] = ["steppe", "temperate"]
const SEEDS: Array[int] = [7101, 8202, 9303, 1404]

var _registry: DataRegistry
var _only_mirror: bool = false
var _only_faction: String = ""
var _hi_override: Dictionary = {}


func _init() -> void:
	var args: Dictionary = _parse_args(OS.get_cmdline_user_args())
	var pairs: Array[Vector2i] = []
	for tok in String(args.get("pairs", "5v1")).split(",", false):
		var parts: PackedStringArray = tok.split("v")
		if parts.size() == 2:
			pairs.append(Vector2i(int(parts[0]), int(parts[1])))
	var shard: int = int(args.get("shard", "0"))
	var nshards: int = maxi(1, int(args.get("nshards", "1")))
	var quick: bool = args.has("quick")
	_only_faction = String(args.get("faction", ""))
	for kv in String(args.get("hi_override", "")).split(",", false):
		var parts_kv: PackedStringArray = kv.split(":")
		if parts_kv.size() == 2:
			_hi_override[parts_kv[0]] = str_to_var(parts_kv[1])
	if args.has("matchups"):
		_only_mirror = String(args["matchups"]) == "mirror"

	_registry = DataRegistry.new()
	if not _registry.load_all():
		printerr("[FATAL] DataRegistry failed to load")
		quit(1)
		return

	var idx: int = 0
	for pair in pairs:
		for mu in ALL_MATCHUPS:
			if _only_mirror and String(mu[0]) != String(mu[1]):
				continue
			if _only_faction != "" and String(mu[0]) != _only_faction and String(mu[1]) != _only_faction:
				continue
			for terr in TERRAINS:
				var seeds: Array[int] = SEEDS if not quick else [SEEDS[0]]
				for sd in seeds:
					for hi_team in [0, 1]:
						if idx % nshards == shard:
							_run_one(pair.x, pair.y, String(mu[0]), String(mu[1]), terr, sd, hi_team)
						idx += 1
	quit(0)


func _parse_args(raw: PackedStringArray) -> Dictionary:
	var out: Dictionary = {}
	for a in raw:
		var s: String = String(a)
		if not s.begins_with("--"):
			continue
		s = s.substr(2)
		var eq: int = s.find("=")
		if eq < 0:
			out[s] = "1"
		else:
			out[s.substr(0, eq)] = s.substr(eq + 1)
	return out


func _run_one(hi: int, lo: int, f0: String, f1: String, terr: String, sd: int, hi_team: int) -> void:
	var p: BattleSceneParams = BattleSceneParams.create_field_default(sd)
	if terr == "steppe":
		p.biome = "steppe"
		p.ruggedness = 0.05
		p.forest_density = 0.15
	p.team0_ai_tier = hi if hi_team == 0 else lo
	p.team1_ai_tier = lo if hi_team == 0 else hi
	var r0: Array[Dictionary] = BattleSetup.create_default_faction_roster(_registry, f0, false)
	var r1: Array[Dictionary] = BattleSetup.create_default_faction_roster(_registry, f1, false)
	var setup: BattleSetup = BattleSetup.create_custom_battle(_registry, p, f0, r0, f1, r1)
	var w: BattleWorld = BattleWorld.new()
	w.initialize(setup, _registry, true)
	if not _hi_override.is_empty():
		var hai: BattleAI = w.ai_controllers[hi_team] as BattleAI
		hai._rng_seeded = true
		hai.profile = _registry.get_ai_profile_by_tier(hai.difficulty_tier).duplicate(true)
		for key in _hi_override.keys():
			hai.profile[key] = _hi_override[key]
		hai.decision_interval = maxf(0.15, float(hai.profile.get("decision_interval", 0.7)))
		hai._rng.seed = int(setup.scene_params.seed) * 97 + hi_team * 7919 + hai.difficulty_tier * 31
	var steps: int = int(MAX_SEC / SIM_DT)
	for _i in range(steps):
		w.step(SIM_DT)
		w.clear_visual_events()
		if w.battle_over:
			break
	var res: BattleResult = w.build_result()
	var lo_team: int = 1 - hi_team
	print("BENCH,%d,%d,%s,%s,%s,%d,%d,%d,%d,%d,%d,%d,%.1f" % [
		hi, lo, f0, f1, terr, sd, hi_team, w.winner_team,
		w.get_team_fighting_count(hi_team), w.get_team_fighting_count(lo_team),
		int((res.team_totals[hi_team] as Dictionary)["survivors"]),
		int((res.team_totals[lo_team] as Dictionary)["survivors"]),
		w.elapsed_time,
	])
