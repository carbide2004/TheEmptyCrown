extends SceneTree
## Same-tier A/B benchmark for ai_profiles.json doctrine flags.
## The "test" side runs the profile as shipped; the "base" side runs it with --keys forced
## off. Identical armies and seeds, BOTH side assignments per case, so map/side bias cancels.
##   --keys=reserve_loose,ha_duel_orbit   flags disabled on the base side
##   --tier=5  --factions=aurelia,...  --opponents=mirror|cross
##   --terrains=steppe,temperate  --seeds=7101,8202  --max-seconds=150
##   --shard=0 --shards=1
##   --control   both sides run the shipped profile (measures side bias)
## Prints one "AI_ABL_RESULT {json}" line per game.
const DT: float = 1.0 / 30.0
const ALL_FACTIONS: String = "aurelia,greystone,valgard,frostmarch,ashland,solari"

var _registry: DataRegistry = DataRegistry.new()


func _init() -> void:
	if not _registry.load_all():
		quit(1)
		return
	var args: Dictionary = {}
	for raw in OS.get_cmdline_user_args():
		var parts: PackedStringArray = raw.trim_prefix("--").split("=", true, 1)
		args[parts[0]] = parts[1] if parts.size() > 1 else "true"
	var keys: PackedStringArray = String(args.get("keys", "reserve_loose,ha_duel_orbit")).split(",", false)
	var tier: int = int(args.get("tier", 5))
	var max_seconds: float = float(args.get("max-seconds", 150.0))
	var control: bool = args.has("control")
	var cross: bool = String(args.get("opponents", "mirror")) == "cross"
	var shard: int = int(args.get("shard", 0))
	var shards: int = maxi(1, int(args.get("shards", 1)))
	var all_factions: PackedStringArray = ALL_FACTIONS.split(",", false)
	var index: int = 0
	for faction in String(args.get("factions", ALL_FACTIONS)).split(",", false):
		var opponents: PackedStringArray = [faction]
		if cross:
			opponents = all_factions.duplicate()
			opponents.erase(faction)
		for opponent in opponents:
			for terrain_id in String(args.get("terrains", "steppe,temperate")).split(",", false):
				for seed_token in String(args.get("seeds", "7101,8202")).split(",", false):
					for test_team in [0, 1]:
						if index % shards == shard:
							var row: Dictionary = _run(faction, opponent, terrain_id, int(seed_token), int(test_team), tier, max_seconds, control, keys)
							print("AI_ABL_RESULT " + JSON.stringify(row))
						index += 1
	quit(0)


func _run(faction: String, opponent: String, terrain_id: String, seed_value: int, test_team: int, tier: int, max_seconds: float, control: bool, keys: PackedStringArray) -> Dictionary:
	var params: BattleSceneParams = BattleSceneParams.create_field_default(seed_value)
	if terrain_id == "steppe":
		params.biome = "steppe"
		params.ruggedness = 0.05
		params.forest_density = 0.15
	params.team0_ai_tier = tier
	params.team1_ai_tier = tier
	# The test faction always fields the test side's army.
	var test_roster: Array[Dictionary] = BattleSetup.create_default_faction_roster(_registry, faction, false)
	var opp_roster: Array[Dictionary] = BattleSetup.create_default_faction_roster(_registry, opponent, false)
	var setup: BattleSetup
	if test_team == 0:
		setup = BattleSetup.create_custom_battle(_registry, params, faction, test_roster, opponent, opp_roster)
	else:
		setup = BattleSetup.create_custom_battle(_registry, params, opponent, opp_roster, faction, test_roster)
	var world: BattleWorld = BattleWorld.new()
	world.initialize(setup, _registry, true)
	var base_team: int = 1 - test_team
	if not control:
		var base_ai: BattleAI = world.ai_controllers.get(base_team) as BattleAI
		# The first update reloads the profile from the registry; prime it, then override.
		base_ai.update(world, 0.0)
		for key in keys:
			base_ai.profile[key] = false
	var steps: int = ceili(max_seconds / DT)
	for _i in range(steps):
		world.step(DT)
		world.clear_visual_events()
		if world.battle_over:
			break
	var result: BattleResult = world.build_result()
	var outcome: String = "timeout"
	if world.battle_over:
		outcome = "draw" if result.winner_team == -1 else ("win" if result.winner_team == test_team else "loss")
	return {
		"faction": faction, "opponent": opponent, "terrain": terrain_id, "seed": seed_value,
		"tier": tier, "test_team": test_team, "control": control, "outcome": outcome,
		"test_survivors": int((result.team_totals[test_team] as Dictionary)["survivors"]),
		"base_survivors": int((result.team_totals[base_team] as Dictionary)["survivors"]),
		"seconds": result.elapsed_time,
	}
