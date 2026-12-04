class_name BattleAI
extends RefCounted
## Standalone 5-Tier Tactical AI Commander for Calardia (decoupled under scripts/ai/).
## Pure headless-safe, zero stat cheating: strength scales solely through reaction speed,
## tactical decision quality, formation mastery, flanking, cycle charging, focus fire,
## terrain awareness, reserve commitment, and siege coordination.

# JSON owns all five difficulty tiers. This conservative profile is only for missing data.
const FALLBACK_PROFILE: Dictionary = {
	"id": "fallback", "decision_interval": 2.1, "hesitation_chance": 0.32,
	"formation_skill": 0, "line_cohesion": 0, "concentration_skill": 0, "posture_skill": 0,
	"high_ground_search": false, "pike_intercept_skill": 0, "ranged_kite_skill": 0,
	"ranged_focus_fire": 0, "cavalry_tactic_tier": 0, "cycle_charge": false,
	"horse_archer_skill": 0, "terrain_awareness": 0,
	"pursue_shatter": false, "siege_coordination": 0,
	"reserve_loose": false, "ha_duel_orbit": false,
}

var team: int = 1
var difficulty_tier: int = 3
var allied_only: bool = false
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
		loaded = DataRegistry.load_ai_profile_by_tier(difficulty_tier)
	if loaded.is_empty():
		profile = FALLBACK_PROFILE.duplicate(true)
		profile["tier"] = difficulty_tier
	else:
		profile = loaded.duplicate(true)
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

	var intel: AITacticalIntel = AITacticalIntel.build(world, team, allied_only)
	if intel.own_all.is_empty():
		return
	if intel.enemy_all.is_empty():
		var siege: SiegeLayout = world.siege_layout as SiegeLayout
		if team == 0 and siege != null and siege.has_wall_stage():
			TacticalAISiege.capture_empty_town(world, intel, siege)
		return

	if world.siege_layout != null:
		if team == 1:
			TacticalAISiege.update_defense(self, world, intel, profile)
		else:
			TacticalAISiege.update_assault(self, world, intel, profile)
	elif world.village_layout != null:
		_update_village(world.village_layout as VillageLayout, intel)
	else:
		TacticalAIField.update(self, world, intel, profile)


func _update_village(village: VillageLayout, intel: AITacticalIntel) -> void:
	var attacking: bool = team == village.attacker_team
	var face: Vector2 = Vector2.UP if attacking else Vector2.DOWN
	for i in range(intel.own_all.size()):
		var squad: SquadSim = intel.own_all[i]
		var pos: Vector2 = squad.get_centroid()
		var enemy: SquadSim = intel.find_nearest_squad(pos, intel.enemy_all)
		var enemy_pos: Vector2 = enemy.get_centroid()
		var lane: float = (float(i % 3) - 1.0) * village.radius * 0.55
		var post: Vector2 = village.goal + Vector2(lane, (float(i / 3) + 0.4) * 2.5 * face.y)
		var armed_ranged: bool = squad.fire_at_will and squad.has_ammo()
		if armed_ranged:
			squad.set_focus_target(enemy.id)
			var skirmish: bool = squad.is_horse_archer() and pos.distance_to(enemy_pos) < float(squad.unit_def["attack_range"])
			if attacking or skirmish:
				# A normal attack keeps foot archers at firing distance and lets horse archers skirmish.
				squad.issue_attack(enemy.id)
			else:
				var firing_post: Vector2 = village.goal + Vector2(lane, -6.0 - float(i / 3) * 2.5)
				move_or_hold(squad, firing_post, pos.direction_to(enemy_pos), 2.5, true)
		elif pos.distance_to(enemy_pos) < (14.0 if attacking else 9.0) or squad.is_mounted():
			squad.issue_attack(enemy.id, squad.is_mounted())
		else:
			move_or_hold(squad, post, face, 2.5, true)


func ensure_formation(sq: SquadSim, world: Variant, form_id: String) -> void:
	if sq.formation_id != form_id:
		sq.set_formation(form_id, world.registry.get_formation(form_id))


func move_or_hold(sq: SquadSim, dst: Vector2, face: Vector2, tol: float, reassign_slots: bool) -> void:
	if sq.get_centroid().distance_to(dst) > tol:
		sq.issue_move(dst, face)
	else:
		var safe_face: Vector2 = face.normalized() if face.length_squared() > 0.0001 else sq.target_facing
		var was_not_hold: bool = (sq.order != SquadSim.Order.HOLD)
		var target_stale: bool = sq.target_pos.distance_to(sq.get_centroid()) > 3.0
		var needs_update: bool = (
			was_not_hold
			or sq.target_pos.distance_to(dst) > 1.5
			or sq.target_facing.dot(safe_face) < 0.94
		)
		sq.order = SquadSim.Order.HOLD
		sq.target_squad_id = -1
		sq.pursue_routing = false
		sq.pending_ladder_engine_id = -1
		sq.clear_order_queue()
		if reassign_slots and needs_update:
			sq.target_pos = dst
			sq.target_facing = safe_face
			sq.assign_slots_to_soldiers()
		elif not reassign_slots:
			sq.target_facing = safe_face
			if was_not_hold or target_stale:
				# Prevent _slot_recalc_timer from pulling halted/resting squads back to a stale target_pos (AI-01)
				sq.target_pos = dst
				sq.assign_slots_to_soldiers()
