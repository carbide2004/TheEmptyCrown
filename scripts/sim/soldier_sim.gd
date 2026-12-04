class_name SoldierSim
extends RefCounted
## Pure simulation state for a single soldier on the 2D tactical plane (height sampled from TerrainHeightField).

enum FatigueTier {
	FRESH = 0,
	ACTIVE = 1,
	TIRED = 2,
	VERY_TIRED = 3,
	EXHAUSTED = 4,
}

var id: int = 0
var squad_id: int = 0
var team: int = 0
var slot_index: int = 0
var unit_id: String = ""
var unit_def: Dictionary = {}

var pos: Vector2 = Vector2.ZERO
var vel: Vector2 = Vector2.ZERO
var facing: Vector2 = Vector2(0.0, -1.0)
var target_slot: Vector2 = Vector2.ZERO

var hp: float = 100.0
var max_hp: float = 100.0
var stamina: float = 100.0 # 0.0 .. 100.0
var attack_timer: float = 0.0
var recent_fire_timer: float = 0.0
var ammo: int = 0
var thrown_ammo: int = 0
var thrown_timer: float = 0.0
var charge_momentum: float = 0.0 # 0.0 .. 1.0

var alive: bool = true
var routing: bool = false
var exited_map: bool = false

var knockback: Vector2 = Vector2.ZERO
var hit_flash: float = 0.0
var attack_lunge: float = 0.0
var attack_dir: Vector2 = Vector2.RIGHT
var last_attack_kind: int = 0 # 0 = melee/charge, 1 = bow/crossbow, 2 = thrown
var anim_phase: float = 0.0
var death_time: float = 0.0

var is_commander: bool = false
var is_hero: bool = false
var mounted: bool = false
var kills: int = 0

# Internal combat tracking
var impact_cooldown: float = 0.0
var stun_timer: float = 0.0
var in_melee: bool = false
var death_fall_dir: float = 1.0


func get_radius() -> float:
	return 0.72 if mounted else 0.44


const FATIGUE_SPEED_MULTS: PackedFloat32Array = [1.00, 0.94, 0.85, 0.74, 0.62]
const FATIGUE_MELEE_MULTS: PackedFloat32Array = [1.00, 0.95, 0.87, 0.77, 0.66]
const FATIGUE_COOLDOWN_MULTS: PackedFloat32Array = [1.00, 1.06, 1.16, 1.30, 1.45]
const FATIGUE_CHARGE_MULTS: PackedFloat32Array = [1.00, 0.92, 0.78, 0.62, 0.45]
const FATIGUE_MORALE_PENALTIES: PackedFloat32Array = [0.0, 3.0, 7.0, 13.0, 20.0]
const FATIGUE_LABELS_ZH: PackedStringArray = ["充沛", "轻疲", "疲惫", "极疲", "力竭"]


func is_active() -> bool:
	return alive and not exited_map


func is_fighting() -> bool:
	return is_active() and not routing


static func get_fatigue_tier(stam: float) -> int:
	if stam >= 75.0:
		return FatigueTier.FRESH
	if stam >= 50.0:
		return FatigueTier.ACTIVE
	if stam >= 25.0:
		return FatigueTier.TIRED
	if stam >= 10.0:
		return FatigueTier.VERY_TIRED
	return FatigueTier.EXHAUSTED


static func get_fatigue_speed_mult(stam: float) -> float:
	return FATIGUE_SPEED_MULTS[get_fatigue_tier(stam)]


static func get_fatigue_melee_mult(stam: float) -> float:
	return FATIGUE_MELEE_MULTS[get_fatigue_tier(stam)]


static func get_fatigue_cooldown_mult(stam: float) -> float:
	return FATIGUE_COOLDOWN_MULTS[get_fatigue_tier(stam)]


static func get_fatigue_charge_mult(stam: float) -> float:
	return FATIGUE_CHARGE_MULTS[get_fatigue_tier(stam)]


static func get_fatigue_morale_penalty(stam: float) -> float:
	return FATIGUE_MORALE_PENALTIES[get_fatigue_tier(stam)]


static func get_fatigue_label_zh(stam: float) -> String:
	return FATIGUE_LABELS_ZH[get_fatigue_tier(stam)]
