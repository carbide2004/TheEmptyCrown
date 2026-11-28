class_name SoldierSim
extends RefCounted
## Pure simulation state for a single soldier on the 2D tactical plane (height sampled from TerrainHeightField).

var id: int = 0
var squad_id: int = 0
var team: int = 0
var slot_index: int = 0

var pos: Vector2 = Vector2.ZERO
var vel: Vector2 = Vector2.ZERO
var facing: Vector2 = Vector2(0.0, -1.0)
var target_slot: Vector2 = Vector2.ZERO

var hp: float = 100.0
var max_hp: float = 100.0
var attack_timer: float = 0.0
var ammo: int = 0
var charge_momentum: float = 0.0 # 0.0 .. 1.0

var alive: bool = true
var routing: bool = false
var exited_map: bool = false

var knockback: Vector2 = Vector2.ZERO
var hit_flash: float = 0.0
var attack_lunge: float = 0.0
var attack_dir: Vector2 = Vector2.RIGHT
var anim_phase: float = 0.0
var death_time: float = 0.0

var is_commander: bool = false
var mounted: bool = false
var kills: int = 0

# Internal combat tracking
var impact_cooldown: float = 0.0
var stun_timer: float = 0.0
var in_melee: bool = false
var engaged_enemy_id: int = -1
var death_fall_dir: float = 1.0


func get_radius() -> float:
	return 0.72 if mounted else 0.44


func is_active() -> bool:
	return alive and not exited_map
