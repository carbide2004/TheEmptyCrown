class_name BattleSceneParams
extends RefCounted
## Seeded procedural battlefield configuration (Mount & Blade-style scene parameters).
## Pure simulation data contract shared between TerrainHeightField, BattleSetup, BattleWorld, and BattleView.

var seed: int = 104729
var battle_mode: String = "field" # "field" | "siege"
var biome: String = "temperate" # "temperate" | "highland" | "snow" | "steppe" | "desert"
var ruggedness: float = 0.65 # 0.0 .. 1.0
var forest_density: float = 0.45 # 0.0 .. 1.0
var has_river: bool = false
var siege_tier: int = 2 # 1 = timber fort, 2 = stone castle
var team0_ai_tier: int = 0 # 0 = player controlled, 1..5 = AI spectator/auto-command tier
var team1_ai_tier: int = 3 # 1..5 = enemy AI difficulty tier (default 3 = Hard)


func duplicate_params() -> BattleSceneParams:
	var copy: BattleSceneParams = BattleSceneParams.new()
	copy.seed = seed
	copy.battle_mode = battle_mode
	copy.biome = biome
	copy.ruggedness = clampf(ruggedness, 0.0, 1.0)
	copy.forest_density = clampf(forest_density, 0.0, 1.0)
	copy.has_river = has_river
	copy.siege_tier = clampi(siege_tier, 1, 2)
	copy.team0_ai_tier = clampi(team0_ai_tier, 0, 5)
	copy.team1_ai_tier = clampi(team1_ai_tier, 1, 5)
	return copy


func is_siege() -> bool:
	return battle_mode == "siege"


static func create_field_default(seed_val: int = 104729) -> BattleSceneParams:
	var p: BattleSceneParams = BattleSceneParams.new()
	p.seed = seed_val
	p.battle_mode = "field"
	p.biome = "temperate"
	p.ruggedness = 0.65
	p.forest_density = 0.45
	p.has_river = false
	p.siege_tier = 2
	return p


static func create_siege_default(seed_val: int = 204811) -> BattleSceneParams:
	var p: BattleSceneParams = BattleSceneParams.new()
	p.seed = seed_val
	p.battle_mode = "siege"
	p.biome = "temperate"
	p.ruggedness = 0.55
	p.forest_density = 0.35
	p.has_river = false
	p.siege_tier = 2
	return p
