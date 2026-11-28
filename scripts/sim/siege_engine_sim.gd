class_name SiegeEngineSim
extends RefCounted
## Pure headless-safe simulation state for Calardia's Assault Ladders.

enum Kind {
	LADDER,
}

var id: int = 0
var kind: Kind = Kind.LADDER
var team: int = 0
var name_zh: String = ""

var pos: Vector2 = Vector2.ZERO
var start_pos: Vector2 = Vector2.ZERO
var dock_pos: Vector2 = Vector2.ZERO
var facing: Vector2 = Vector2(0.0, -1.0)

var hp: float = 600.0
var max_hp: float = 600.0
var alive: bool = true

var docked: bool = false
var raised_progress: float = 0.0 # 0..1 (>= 1.0 means raised & climbable)

var crew_count: int = 0
var assigned_squad_id: int = -1
var radius: float = 2.2
var hit_flash: float = 0.0
var ladder_slot_index: int = -1


func is_operational() -> bool:
	return alive


func is_ladder_raised() -> bool:
	return alive and kind == Kind.LADDER and raised_progress >= 1.0


func get_hp_ratio() -> float:
	if max_hp <= 0.0:
		return 0.0
	return clampf(hp / max_hp, 0.0, 1.0)


func take_damage(amount: float) -> bool:
	## Applies structural damage to the siege ladder.
	## Returns true ONLY on the hit that destroys it.
	if not alive or amount <= 0.0:
		return false
	hp = maxf(0.0, hp - amount)
	hit_flash = 1.0
	if hp <= 0.0:
		alive = false
		crew_count = 0
		return true
	return false


func get_kind_name() -> String:
	match kind:
		Kind.LADDER:
			return "ladder"
	return "engine"
