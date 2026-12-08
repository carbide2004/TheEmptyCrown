class_name BattleSceneParams
extends RefCounted
## Seeded procedural battlefield configuration (Mount & Blade-style scene parameters).
## Pure simulation data contract shared between TerrainHeightField, BattleSetup, BattleWorld, and BattleView.

var seed: int = 104729
var battle_mode: String = "field" # "field" | "siege" | "village"
var biome: String = "temperate" # "temperate" | "highland" | "snow" | "steppe" | "desert"
var ruggedness: float = 0.65 # 0.0 .. 1.0
var forest_density: float = 0.45 # 0.0 .. 1.0
var has_river: bool = false
var battle_template_id: String = ""
var village_attacker_team: int = 0
var siege_tier: int = 2 # 1 = timber fort, 2 = stone castle
var team0_ai_tier: int = 0 # 0 = player controlled, 1..5 = AI spectator/auto-command tier
var team1_ai_tier: int = 3 # 1..5 = enemy AI difficulty tier (default 3 = Hard)
var base_team1_ai_tier: int = 0 # Original enemy dynamic AI tier before global difficulty override (0 = use team1_ai_tier)
var team0_ai_takeover_tier: int = 4 # 0 = locked in campaign, 1..5 = tier granted when pressing G / AI接管
var team0_ai_lock_reason_zh: String = "" # Non-empty when campaign commander hasn't unlocked AI takeover
var team0_ai_commander_hint_zh: String = "" # Tooltip summary of commander tactics -> AI tier


func duplicate_params() -> BattleSceneParams:
	var copy: BattleSceneParams = BattleSceneParams.new()
	copy.seed = seed
	copy.battle_mode = battle_mode
	copy.biome = biome
	copy.ruggedness = clampf(ruggedness, 0.0, 1.0)
	copy.forest_density = clampf(forest_density, 0.0, 1.0)
	copy.has_river = has_river
	copy.battle_template_id = battle_template_id
	copy.village_attacker_team = village_attacker_team
	copy.siege_tier = clampi(siege_tier, 1, 2)
	copy.team0_ai_tier = clampi(team0_ai_tier, 0, 5)
	copy.team1_ai_tier = clampi(team1_ai_tier, 1, 5)
	copy.base_team1_ai_tier = clampi(base_team1_ai_tier, 0, 5)
	copy.team0_ai_takeover_tier = clampi(team0_ai_takeover_tier, 0, 5)
	copy.team0_ai_lock_reason_zh = team0_ai_lock_reason_zh
	copy.team0_ai_commander_hint_zh = team0_ai_commander_hint_zh
	return copy


func is_siege() -> bool:
	return battle_mode == "siege"


func is_village() -> bool:
	return battle_mode == "village"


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


static func create_for_settlement(settlement: CampaignSettlement, terrain: CampaignTerrain) -> BattleSceneParams:
	var params: BattleSceneParams = terrain.build_battle_scene_params(settlement.pos, 3, maxi(1, settlement.id.hash() & 0x7fffffff))
	params.battle_template_id = SiegeLayout.select_template(settlement.kind, params, settlement.prosperity, settlement.battle_template)
	var template: Dictionary = SiegeLayout.get_template(params.battle_template_id)
	if not template.is_empty():
		params.battle_mode = String(template["battle_mode"])
		params.has_river = bool(template.get("near_river", false))
	return params
