class_name BattleSetup
extends RefCounted
## Clean entry contract for launching any Calardia tactical battle.
## Designed to accept data from a future Mount & Blade style World Map, custom skirmish, or Siege Assault.

var terrain_seed: int = 104729
var scene_params: BattleSceneParams = BattleSceneParams.new()
var team_factions: Dictionary = {
	0: "aurelia",
	1: "greystone",
}
## Array of Dictionaries with keys:
## team: int (0 = player, 1 = AI/enemy)
## unit_id: String
## count: int
## is_commander: bool
## start_pos: Vector2
## facing: Vector2
## formation_id: String (optional, defaults by unit role)
var squads: Array[Dictionary] = []


func add_squad(
	team: int,
	unit_id: String,
	count: int,
	start_pos: Vector2,
	facing: Vector2,
	is_commander: bool = false,
	formation_id: String = ""
) -> void:
	squads.append({
		"team": team,
		"unit_id": unit_id,
		"count": count,
		"is_commander": is_commander,
		"start_pos": start_pos,
		"facing": facing.normalized() if facing.length_squared() > 0.0001 else Vector2(0.0, -1.0),
		"formation_id": formation_id,
	})


static func create_from_params(p_params: BattleSceneParams) -> BattleSetup:
	var params: BattleSceneParams = p_params.duplicate_params() if p_params != null else BattleSceneParams.create_field_default()
	if params.battle_mode == "siege":
		return _create_siege_assault(params)
	return _create_seeded_field_skirmish(params)


static func _create_siege_assault(params: BattleSceneParams) -> BattleSetup:
	## Clean 4-Ladder Siege Assault (116 Aurelia infantry/crossbows vs 104 Greystone castle defenders).
	var setup: BattleSetup = BattleSetup.new()
	setup.terrain_seed = params.seed
	setup.scene_params = params.duplicate_params()
	setup.team_factions = {
		0: "aurelia",
		1: "greystone",
	}

	# Team 0: Aurelia Attackers (116 total — all infantry & crossbows, no stranded cavalry)
	# 1x Commander Shield Sergeants (20, center-west)
	setup.add_squad(0, "aurelia_sergeant", 20, Vector2(-10.0, 11.5), Vector2(0.0, -1.0), true, "shield_wall")
	# 2x Shield Sergeants (24 each, West & East wings aligned with West/East Ladders)
	setup.add_squad(0, "aurelia_sergeant", 24, Vector2(-20.0, 6.0), Vector2(0.0, -1.0), false, "shield_wall")
	setup.add_squad(0, "aurelia_sergeant", 24, Vector2(20.0, 6.0), Vector2(0.0, -1.0), false, "shield_wall")
	# 1x Vanguard Levy Infantry (24, fast ladder raisers)
	setup.add_squad(0, "aurelia_levy", 24, Vector2(6.0, 4.0), Vector2(0.0, -1.0), false, "line")
	# 1x Crossbowmen (24, behind wooden arrow barricades suppressing wall archers)
	setup.add_squad(0, "aurelia_crossbowman", 24, Vector2(0.0, 13.5), Vector2(0.0, -1.0), false, "loose")

	# Team 1: Greystone Castle Defenders (104 total)
	# 2x Sharpshooters (16 each) on West & East battlements behind crenellations
	setup.add_squad(1, "greystone_sharpshooter", 16, Vector2(-11.5, -18.0), Vector2(0.0, 1.0), false, "line")
	setup.add_squad(1, "greystone_sharpshooter", 16, Vector2(11.5, -18.0), Vector2(0.0, 1.0), false, "line")
	# 2x Shield Sergeants (20 each) holding West & East ladder landing zones on battlements
	setup.add_squad(1, "greystone_sergeant", 20, Vector2(-20.0, -18.0), Vector2(0.0, 1.0), true, "shield_wall")
	setup.add_squad(1, "greystone_sergeant", 20, Vector2(20.0, -18.0), Vector2(0.0, 1.0), false, "shield_wall")
	# 2x Pikemen (16 each) holding the inner stairs & Courtyard Keep Flag
	setup.add_squad(1, "greystone_pikeman", 16, Vector2(0.0, -28.0), Vector2(0.0, 1.0), false, "line")
	setup.add_squad(1, "greystone_pikeman", 16, Vector2(0.0, -34.5), Vector2(0.0, 1.0), false, "line")

	return setup


static func _create_seeded_field_skirmish(params: BattleSceneParams) -> BattleSetup:
	## Classic 112v112 Aurelia vs Greystone field skirmish cleanly adapted to any seeded terrain/river.
	var setup: BattleSetup = create_mvp_skirmish(params.seed)
	setup.scene_params = params.duplicate_params()

	var probe_terrain: TerrainHeightField = TerrainHeightField.new(params.seed, params)
	for i in range(setup.squads.size()):
		var spec: Dictionary = setup.squads[i]
		var pos: Vector2 = spec["start_pos"] as Vector2
		var team: int = int(spec["team"])
		spec["start_pos"] = _find_valid_field_spawn(probe_terrain, pos, team)
		setup.squads[i] = spec

	return setup


static func _find_valid_field_spawn(terrain: TerrainHeightField, desired: Vector2, team: int) -> Vector2:
	var clamped: Vector2 = terrain.clamp_position(desired, 7.0)
	if not terrain.is_in_water(clamped.x, clamped.y) and terrain.get_slope(clamped.x, clamped.y) <= 0.52:
		return clamped

	var best_pos: Vector2 = clamped
	var best_score: float = INF
	var z_min: float = 10.0 if team == 0 else -58.0
	var z_max: float = 58.0 if team == 0 else -10.0
	for r_step in range(1, 7):
		var rad: float = float(r_step) * 3.0
		for a_idx in range(12):
			var ang: float = TAU * float(a_idx) / 12.0
			var cand: Vector2 = terrain.clamp_position(clamped + Vector2(cos(ang), sin(ang)) * rad, 7.0)
			if cand.y < z_min or cand.y > z_max:
				continue
			if terrain.is_in_water(cand.x, cand.y):
				continue
			var slope: float = terrain.get_slope(cand.x, cand.y)
			var score: float = cand.distance_to(clamped) + maxf(0.0, slope - 0.35) * 28.0
			if score < best_score:
				best_score = score
				best_pos = cand
		if best_score < rad + 1.5:
			break
	return best_pos


static func create_mvp_skirmish(seed_value: int = 104729) -> BattleSetup:
	## Classic Calardia Vertical Slice Battle (~112 vs ~112):
	## Team 0 (Player - Kingdom of Aurelia): Commander Knight Bodyguard, 2 Shield Sergeants,
	## 1 Levy Infantry, 1 Crossbowmen, 1 Heavy Knights Wing.
	## Team 1 (AI - Greystone Republic): 2 Shield Sergeants, 2 Pikemen, 2 Heavy Sharpshooters on ridge.
	var setup: BattleSetup = BattleSetup.new()
	setup.terrain_seed = seed_value
	setup.scene_params = BattleSceneParams.create_field_default(seed_value)
	setup.team_factions = {
		0: "aurelia",
		1: "greystone",
	}

	# Team 0: Aurelia (South side, facing North: Vector2(0, -1))
	setup.add_squad(0, "aurelia_knight", 10, Vector2(0.0, 42.0), Vector2(0.0, -1.0), true, "wedge")
	setup.add_squad(0, "aurelia_sergeant", 24, Vector2(-12.0, 26.0), Vector2(0.0, -1.0), false, "shield_wall")
	setup.add_squad(0, "aurelia_sergeant", 24, Vector2(12.0, 26.0), Vector2(0.0, -1.0), false, "shield_wall")
	setup.add_squad(0, "aurelia_levy", 24, Vector2(-31.0, 29.0), Vector2(0.0, -1.0), false, "line")
	setup.add_squad(0, "aurelia_crossbowman", 18, Vector2(22.0, 35.0), Vector2(0.0, -1.0), false, "loose")
	setup.add_squad(0, "aurelia_knight", 12, Vector2(36.0, 31.0), Vector2(0.0, -1.0), false, "wedge")

	# Team 1: Greystone (North ridge, facing South: Vector2(0, 1))
	setup.add_squad(1, "greystone_sergeant", 22, Vector2(-12.0, -23.0), Vector2(0.0, 1.0), true, "shield_wall")
	setup.add_squad(1, "greystone_sergeant", 22, Vector2(12.0, -23.0), Vector2(0.0, 1.0), false, "shield_wall")
	setup.add_squad(1, "greystone_pikeman", 18, Vector2(-31.0, -25.0), Vector2(0.0, 1.0), false, "line")
	setup.add_squad(1, "greystone_pikeman", 18, Vector2(31.0, -25.0), Vector2(0.0, 1.0), false, "line")
	setup.add_squad(1, "greystone_sharpshooter", 16, Vector2(-15.0, -34.0), Vector2(0.0, 1.0), false, "loose")
	setup.add_squad(1, "greystone_sharpshooter", 16, Vector2(15.0, -34.0), Vector2(0.0, 1.0), false, "loose")

	return setup
