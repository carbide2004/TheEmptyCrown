class_name BattleAI
extends RefCounted
## Standalone 5-Tier Tactical AI Commander for Calardia (decoupled under scripts/ai/).
## Pure headless-safe, zero stat cheating: strength scales solely through reaction speed,
## tactical decision quality, formation mastery, flanking, cycle charging, focus fire,
## terrain awareness, reserve commitment, and siege coordination.

const FALLBACK_PROFILES: Dictionary = {
	1: {
		"tier": 1, "id": "easy", "name_zh": "1-简单", "decision_interval": 2.1, "hesitation_chance": 0.32, "formation_skill": 0,
		"line_cohesion": 0, "concentration_skill": 0, "posture_skill": 0, "high_ground_search": false, "pike_intercept_skill": 0, "ranged_kite_skill": 0,
		"ranged_focus_fire": 0, "cavalry_tactic_tier": 0, "cycle_charge": false, "horse_archer_skill": 0, "terrain_awareness": 0, "flank_exploitation": 0,
		"reserve_tactics": false, "pursue_shatter": false, "siege_coordination": 0,
	},
	2: {
		"tier": 2, "id": "normal", "name_zh": "2-普通", "decision_interval": 1.35, "hesitation_chance": 0.14, "formation_skill": 1,
		"line_cohesion": 1, "concentration_skill": 1, "posture_skill": 0, "high_ground_search": false, "pike_intercept_skill": 1, "ranged_kite_skill": 1,
		"ranged_focus_fire": 0, "cavalry_tactic_tier": 1, "cycle_charge": false, "horse_archer_skill": 1, "terrain_awareness": 1, "flank_exploitation": 0,
		"reserve_tactics": false, "pursue_shatter": false, "siege_coordination": 1,
	},
	3: {
		"tier": 3, "id": "hard", "name_zh": "3-困难", "decision_interval": 0.7, "hesitation_chance": 0.04, "formation_skill": 2,
		"line_cohesion": 1, "concentration_skill": 2, "posture_skill": 1, "high_ground_search": true, "pike_intercept_skill": 2, "ranged_kite_skill": 2,
		"ranged_focus_fire": 2, "cavalry_tactic_tier": 2, "cycle_charge": false, "horse_archer_skill": 2, "terrain_awareness": 2, "flank_exploitation": 1,
		"reserve_tactics": false, "pursue_shatter": false, "siege_coordination": 2,
	},
	4: {
		"tier": 4, "id": "very_hard", "name_zh": "4-极难", "decision_interval": 0.42, "hesitation_chance": 0.0, "formation_skill": 3,
		"line_cohesion": 2, "concentration_skill": 2, "posture_skill": 1, "high_ground_search": true, "pike_intercept_skill": 3, "ranged_kite_skill": 3,
		"ranged_focus_fire": 3, "cavalry_tactic_tier": 3, "cycle_charge": true, "horse_archer_skill": 3, "terrain_awareness": 3, "flank_exploitation": 2,
		"reserve_tactics": true, "pursue_shatter": true, "siege_coordination": 3,
	},
	5: {
		"tier": 5, "id": "legendary", "name_zh": "5-传奇", "decision_interval": 0.25, "hesitation_chance": 0.0, "formation_skill": 3,
		"line_cohesion": 2, "concentration_skill": 2, "posture_skill": 2, "high_ground_search": true, "pike_intercept_skill": 4, "ranged_kite_skill": 4,
		"ranged_focus_fire": 4, "cavalry_tactic_tier": 4, "cycle_charge": true, "horse_archer_skill": 4, "terrain_awareness": 4, "flank_exploitation": 3,
		"reserve_tactics": true, "pursue_shatter": true, "siege_coordination": 4,
	},
}

var team: int = 1
var difficulty_tier: int = 3
var profile: Dictionary = {}
var decision_interval: float = 0.70
var _timer: float = 0.15
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _rng_seeded: bool = false

# Persistent per-squad tactical memory (anchors, cycle-charge phase, orbit signs)
var ranged_anchors: Dictionary = {} # squad_id -> Vector2
var ramp_anchors: Dictionary = {} # squad_id -> Vector2
var ha_orbit_signs: Dictionary = {} # squad_id -> float (+1.0 or -1.0)
var _squad_state: Dictionary = {} # squad_id -> Dictionary
var plan_state: Dictionary = {} # team-level doctrine memory (posture, stall timers)


func _init(p_team: int = 1, p_difficulty: int = 3, p_registry: DataRegistry = null) -> void:
	team = p_team
	set_difficulty(p_difficulty, p_registry)


func set_difficulty(tier: int, p_registry: DataRegistry = null) -> void:
	difficulty_tier = clampi(tier, 1, 5)
	var loaded: Dictionary = {}
	if p_registry != null and p_registry.is_loaded():
		loaded = p_registry.get_ai_profile_by_tier(difficulty_tier)
	if loaded.is_empty():
		loaded = (FALLBACK_PROFILES[difficulty_tier] as Dictionary).duplicate(true)
	else:
		loaded = loaded.duplicate(true)
	profile = loaded
	decision_interval = maxf(0.15, float(profile.get("decision_interval", 0.70)))
	_timer = minf(_timer, decision_interval * 0.35)


func get_difficulty_name_zh() -> String:
	return String(profile.get("name_zh", "%d档" % difficulty_tier))


func get_squad_state(squad_id: int) -> Dictionary:
	if not _squad_state.has(squad_id):
		_squad_state[squad_id] = {}
	return _squad_state[squad_id] as Dictionary


func should_hesitate() -> bool:
	var chance: float = float(profile.get("hesitation_chance", 0.0))
	if chance <= 0.001:
		return false
	return _rng.randf() < chance


func update(world: Variant, dt: float) -> void:
	if not _rng_seeded:
		_rng_seeded = true
		var base_seed: int = int(world.scene_params.seed) if world.scene_params != null else 104729
		_rng.seed = base_seed * 97 + team * 7919 + difficulty_tier * 31
		# Refresh profile from world.registry if available and not yet loaded from JSON
		if world.registry != null and world.registry.is_loaded():
			var reg_prof: Dictionary = world.registry.get_ai_profile_by_tier(difficulty_tier)
			if not reg_prof.is_empty():
				profile = reg_prof.duplicate(true)
				decision_interval = maxf(0.15, float(profile.get("decision_interval", 0.70)))

	_timer -= dt
	if _timer > 0.0:
		return
	_timer = decision_interval

	var intel: AITacticalIntel = AITacticalIntel.build(world, team)
	if intel.enemy_all.is_empty() or intel.own_all.is_empty():
		return

	if world.siege_layout != null:
		if team == 1:
			TacticalAISiege.update_defense(self, world, intel, profile)
		else:
			TacticalAISiege.update_assault(self, world, intel, profile)
	else:
		TacticalAIField.update(self, world, intel, profile)


func ensure_formation(sq: SquadSim, world: Variant, form_id: String) -> void:
	if sq.formation_id != form_id:
		sq.set_formation(form_id, world.registry.get_formation(form_id))


func move_or_hold(sq: SquadSim, dst: Vector2, face: Vector2, tol: float, reassign_slots: bool) -> void:
	if sq.get_centroid().distance_to(dst) > tol:
		sq.issue_move(dst, face)
	else:
		var safe_face: Vector2 = face.normalized() if face.length_squared() > 0.0001 else sq.target_facing
		var needs_update: bool = (
			sq.order != SquadSim.Order.HOLD
			or sq.target_pos.distance_to(dst) > 1.5
			or sq.target_facing.dot(safe_face) < 0.94
		)
		sq.order = SquadSim.Order.HOLD
		if reassign_slots and needs_update:
			sq.target_pos = dst
			sq.target_facing = safe_face
			sq.assign_slots_to_soldiers()
		elif not reassign_slots:
			sq.target_facing = safe_face
