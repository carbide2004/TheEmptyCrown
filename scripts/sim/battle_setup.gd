class_name BattleSetup
extends RefCounted
## Clean entry contract for launching any Calardia tactical battle.
## Designed to accept data from a future Mount & Blade style World Map or custom skirmish.

var terrain_seed: int = 104729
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


static func create_mvp_skirmish(seed_value: int = 104729) -> BattleSetup:
	## Classic Calardia Vertical Slice Battle (~112 vs ~112):
	## Team 0 (Player - Kingdom of Aurelia): Commander Knight Bodyguard, 2 Shield Sergeants,
	## 1 Levy Infantry, 1 Crossbowmen, 1 Heavy Knights Wing.
	## Team 1 (AI - Greystone Republic): 2 Shield Sergeants, 2 Pikemen, 2 Heavy Sharpshooters on ridge.
	var setup: BattleSetup = BattleSetup.new()
	setup.terrain_seed = seed_value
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
