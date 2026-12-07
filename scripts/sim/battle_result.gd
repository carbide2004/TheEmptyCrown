class_name BattleResult
extends RefCounted
## Clean exit contract produced by BattleWorld when a battle finishes (or snapshot mid-battle).
## Ready to feed back into Warband-style party casualties, prisoners, and troop XP upgrades.

var finished: bool = false
var winner_team: int = -1
var elapsed_time: float = 0.0
var team_factions: Dictionary = {}
var team_display_names: Dictionary = {}
## Per-team aggregates: {team_id: {initial, survivors, casualties, routed, kills, xp}}
var team_totals: Dictionary = {}
## Team-0 player-own deployed non-hero troop totals (excludes is_allied_ai, is_hero, and from_reserve)
var player_totals: Dictionary = {}
## Per-squad detailed stats
var squad_results: Array[Dictionary] = []


func to_dict() -> Dictionary:
	return {
		"finished": finished,
		"winner_team": winner_team,
		"elapsed_time": elapsed_time,
		"team_factions": team_factions.duplicate(true),
		"team_display_names": team_display_names.duplicate(true),
		"team_totals": team_totals.duplicate(true),
		"player_totals": player_totals.duplicate(true),
		"squad_results": squad_results.duplicate(true),
	}
