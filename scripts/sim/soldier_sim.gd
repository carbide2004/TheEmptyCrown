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
var unit_def: Dictionary = {}:
	set(v):
		unit_def = v
		cache_from_def(v)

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
var mounted: bool = false:
	set(v):
		mounted = v
		cached_radius = 0.72 if v else 0.44
		cached_is_horse_archer = v and cached_is_ranged
var kills: int = 0

# Internal combat tracking
var impact_cooldown: float = 0.0
var stun_timer: float = 0.0
var in_melee: bool = false
var death_fall_dir: float = 1.0
var rout_stuck_time: float = 0.0

# Pre-cached typed stats extracted once from unit_def to eliminate per-tick Dictionary.get() in hot loops
var stats_cached: bool = false
var cached_radius: float = 0.44
var cached_base_hp: float = 100.0
var cached_armor: float = 20.0
var cached_armor_load: float = 1.0
var cached_shield_block: float = 0.0
var cached_attack_damage: float = 12.0
var cached_armor_pierce: float = 0.2
var cached_attack_range: float = 2.0
var cached_attack_cooldown: float = 1.2
var cached_move_speed: float = 4.0
var cached_anti_cav_mult: float = 1.0
var cached_charge_bonus: float = 0.0
var cached_mass: float = 1.0
var cached_is_ranged: bool = false
var cached_is_horse_archer: bool = false
var cached_has_thrown: bool = false
var cached_thrown_kind: String = ""
var cached_thrown_range: float = 18.0
var cached_thrown_cooldown: float = 1.85
var cached_thrown_damage: float = 28.0
var cached_thrown_ap: float = 0.40
var cached_thrown_speed: float = 26.0
var cached_thrown_accuracy: float = 0.76
var cached_ranged_damage: float = 20.0
var cached_ranged_range: float = 36.0
var cached_ranged_cooldown: float = 1.2
var cached_ranged_accuracy: float = 0.72
var cached_proj_speed: float = 34.0
var cached_ranged_hg_mult: float = 1.0
var cached_siege_attack_mult: float = 1.0
var cached_cleave_targets: int = 0
var cached_cleave_mult: float = 0.55
var cached_is_arrow: bool = false
var cached_slope_dir: float = 0.0


func cache_from_def(udef: Dictionary) -> void:
	if udef.is_empty():
		stats_cached = false
		return
	stats_cached = true
	cached_base_hp = maxf(1.0, float(udef.get("hp", 100.0)))
	cached_armor = float(udef.get("armor", 20.0))
	cached_armor_load = 0.88 + clampf(float(udef.get("armor", 15.0)) / 80.0, 0.0, 0.48)
	cached_shield_block = float(udef.get("shield_block_front", 0.0))
	cached_attack_damage = float(udef.get("attack_damage", 12.0))
	cached_armor_pierce = float(udef.get("armor_pierce", 0.2))
	cached_attack_range = float(udef.get("attack_range", 2.0))
	cached_attack_cooldown = maxf(0.25, float(udef.get("attack_cooldown", 1.2)))
	cached_move_speed = float(udef.get("move_speed", 4.0))
	cached_anti_cav_mult = float(udef.get("anti_cavalry_mult", 1.0))
	cached_charge_bonus = float(udef.get("charge_bonus", 0.0))
	cached_mass = float(udef.get("mass", 2.5 if bool(udef.get("mounted", false)) else 1.0))
	cached_is_ranged = int(udef.get("ammo", 0)) > 0
	var is_mnt: bool = mounted or bool(udef.get("mounted", false))
	cached_radius = 0.72 if is_mnt else 0.44
	cached_is_horse_archer = is_mnt and cached_is_ranged
	cached_has_thrown = int(udef.get("thrown_ammo", 0)) > 0 and float(udef.get("thrown_range", 0.0)) > 4.0
	cached_thrown_kind = String(udef.get("thrown_weapon", ""))
	cached_thrown_range = float(udef.get("thrown_range", 18.0))
	cached_thrown_cooldown = maxf(0.4, float(udef.get("thrown_cooldown", 1.85)))
	cached_thrown_damage = float(udef.get("thrown_damage", 28.0))
	cached_thrown_ap = float(udef.get("thrown_armor_pierce", 0.40))
	cached_thrown_speed = maxf(16.0, float(udef.get("thrown_speed", 26.0)))
	cached_thrown_accuracy = clampf(float(udef.get("thrown_accuracy", 0.76)), 0.25, 0.96)
	cached_ranged_damage = float(udef.get("attack_damage", 20.0))
	cached_ranged_range = float(udef.get("attack_range", 36.0))
	cached_ranged_cooldown = cached_attack_cooldown
	cached_ranged_accuracy = clampf(float(udef.get("ranged_accuracy", 0.72)), 0.2, 0.98)
	cached_proj_speed = maxf(18.0, float(udef.get("projectile_speed", 34.0)))
	cached_ranged_hg_mult = clampf(float(udef.get("ranged_high_ground_mult", 1.0)), 1.0, 1.5)
	cached_siege_attack_mult = float(udef.get("siege_attack_mult", 1.0))
	cached_cleave_targets = int(udef.get("cleave_targets", 0))
	cached_cleave_mult = float(udef.get("cleave_mult", 0.55))
	var role_str: String = String(udef.get("role", ""))
	cached_is_arrow = (role_str == "archer" or role_str == "horse_archer")


func get_radius() -> float:
	return cached_radius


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
