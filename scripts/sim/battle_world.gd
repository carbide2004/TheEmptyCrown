class_name BattleWorld
extends RefCounted
## Pure headless-safe tactical battle simulation world for Calardia.
## Zero dependencies on Godot visual/UI/Audio nodes.

const CELL_SIZE: float = 3.5
const GRAVITY: float = 18.0
const COMMANDER_AURA_RADIUS: float = 22.0
const COMMANDER_AURA_BONUS: float = 12.0
const HOLD_SKILL_COOLDOWN: float = 28.0
const HOLD_SKILL_DURATION: float = 10.0
const CHARGE_SKILL_COOLDOWN: float = 30.0
const CHARGE_SKILL_DURATION: float = 8.0
const MAX_VISUAL_EVENTS: int = 128

var registry: DataRegistry
var terrain: TerrainHeightField
var setup: BattleSetup
var scene_params: BattleSceneParams = null
var siege_layout: SiegeLayout = null

var squads: Array[SquadSim] = []
var squad_by_id: Dictionary = {} # int -> SquadSim
var all_soldiers: Array[SoldierSim] = []
var soldier_by_id: Dictionary = {} # int -> SoldierSim
var projectiles: Array[ProjectileSim] = []
var siege_engines: Array[SiegeEngineSim] = []

var ai_controllers: Dictionary = {} # team_id -> BattleAI
var elapsed_time: float = 0.0
var battle_over: bool = false
var winner_team: int = -1

var rng: RandomNumberGenerator = RandomNumberGenerator.new()

var skill_cooldowns: Dictionary = {
	0: {"hold": 0.0, "charge": 0.0},
	1: {"hold": 0.0, "charge": 0.0},
}

# Decoupled visual/audio event queues consumed by BattleView & BattleAudioView
var recent_melee_hits: Array[Dictionary] = []
var recent_ranged_shots: Array[Dictionary] = []
var recent_charge_impacts: Array[Dictionary] = []
var recent_skill_events: Array[Dictionary] = []
var recent_siege_events: Array[Dictionary] = []
var recent_rally_events: Array[Dictionary] = []
var recent_rout_events: Array[Dictionary] = []

var _spatial_grid: Dictionary = {} # Vector2i -> Array[SoldierSim]
var _next_projectile_id: int = 1
var _slot_recalc_timer: float = 0.0
var _team_has_commander_setup: Dictionary = {0: false, 1: false}


func initialize(p_setup: BattleSetup, p_registry: DataRegistry = null, enable_ai_team_1: bool = true) -> bool:
	setup = p_setup
	if p_registry != null and p_registry.is_loaded():
		registry = p_registry
	else:
		registry = DataRegistry.new()
		if not registry.load_all():
			push_error("BattleWorld: Failed to load DataRegistry.")
			return false

	if setup.scene_params != null:
		scene_params = setup.scene_params.duplicate_params()
		if setup.terrain_seed != scene_params.seed and scene_params.seed == 104729:
			scene_params.seed = setup.terrain_seed
	else:
		scene_params = BattleSceneParams.create_field_default(setup.terrain_seed)

	terrain = TerrainHeightField.new(scene_params.seed, scene_params)
	siege_layout = terrain.siege_layout
	rng = RandomNumberGenerator.new()
	rng.seed = scene_params.seed * 31 + 17

	squads.clear()
	squad_by_id.clear()
	all_soldiers.clear()
	soldier_by_id.clear()
	projectiles.clear()
	siege_engines.clear()
	ai_controllers.clear()
	recent_melee_hits.clear()
	recent_ranged_shots.clear()
	recent_charge_impacts.clear()
	recent_skill_events.clear()
	recent_siege_events.clear()
	recent_rally_events.clear()
	recent_rout_events.clear()

	elapsed_time = 0.0
	battle_over = false
	winner_team = -1
	_next_projectile_id = 1
	_slot_recalc_timer = 0.0

	skill_cooldowns = {
		0: {"hold": 0.0, "charge": 0.0},
		1: {"hold": 0.0, "charge": 0.0},
	}
	_team_has_commander_setup = {0: false, 1: false}

	var next_squad_id: int = 1
	var next_soldier_id: int = 1

	for spec in setup.squads:
		var team: int = int(spec.get("team", 0))
		var unit_id: String = String(spec.get("unit_id", ""))
		var unit_def: Dictionary = registry.get_unit(unit_id)
		if unit_def.is_empty():
			push_error("BattleWorld: Unknown unit_id '%s' in BattleSetup." % unit_id)
			continue

		var count: int = int(spec.get("count", int(unit_def.get("default_squad_size", 16))))
		var start_pos: Vector2 = terrain.clamp_position(spec.get("start_pos", Vector2.ZERO) as Vector2, 5.0)
		var facing: Vector2 = spec.get("facing", Vector2(0.0, -1.0 if team == 0 else 1.0)) as Vector2
		var is_cmd: bool = bool(spec.get("is_commander", false))
		if is_cmd:
			_team_has_commander_setup[team] = true

		var form_id: String = String(spec.get("formation_id", ""))
		if form_id.is_empty():
			form_id = _default_formation_for_unit(unit_def)
		var form_def: Dictionary = registry.get_formation(form_id)

		var sq: SquadSim = SquadSim.new()
		next_soldier_id = sq.setup(
			next_squad_id,
			team,
			unit_id,
			unit_def,
			form_id,
			form_def,
			count,
			start_pos,
			facing,
			is_cmd,
			next_soldier_id,
			rng
		)
		next_squad_id += 1

		squads.append(sq)
		squad_by_id[sq.id] = sq
		for s in sq.soldiers:
			if siege_layout != null:
				s.pos = siege_layout.resolve_movement(start_pos, terrain.clamp_position(s.pos, 2.5), s.mounted)
				s.target_slot = s.pos
			all_soldiers.append(s)
			soldier_by_id[s.id] = s
		if siege_layout != null:
			sq.refresh_cache()

	if siege_layout != null:
		siege_engines = siege_layout.create_default_engines()
		siege_layout.sync_engine_access(siege_engines)

	if enable_ai_team_1:
		ai_controllers[1] = BattleAI.new(1)

	_rebuild_spatial_grid()
	return true


func enable_ai_for_team(team: int, enabled: bool = true) -> void:
	if enabled:
		ai_controllers[team] = BattleAI.new(team)
	else:
		ai_controllers.erase(team)


func clear_visual_events() -> void:
	recent_melee_hits.clear()
	recent_ranged_shots.clear()
	recent_charge_impacts.clear()
	recent_skill_events.clear()
	recent_siege_events.clear()
	recent_rally_events.clear()
	recent_rout_events.clear()


func get_siege_engine(engine_id: int) -> SiegeEngineSim:
	for eng in siege_engines:
		if eng.id == engine_id:
			return eng
	return null


func command_squad_to_engine(squad_id: int, engine_id: int) -> bool:
	## Total War RTS order: assigns an infantry squad to raise or climb an Assault Ladder.
	if siege_layout == null or battle_over:
		return false
	var sq: SquadSim = get_squad(squad_id)
	var eng: SiegeEngineSim = get_siege_engine(engine_id)
	if sq == null or eng == null or not eng.alive:
		return false
	if sq.team != eng.team or sq.get_fighting_count() <= 0 or sq.is_mounted():
		return false
	if eng.kind != SiegeEngineSim.Kind.LADDER:
		return false

	# Clear this squad from any previously assigned ladder
	for other in siege_engines:
		if other.assigned_squad_id == squad_id and other.id != engine_id:
			other.assigned_squad_id = -1

	eng.assigned_squad_id = squad_id
	if eng.is_ladder_raised():
		sq.issue_move(Vector2(eng.pos.x, siege_layout.wall_center_z), Vector2(0.0, -1.0))
	else:
		sq.issue_move(eng.pos + Vector2(0.0, 0.8), Vector2(0.0, -1.0))
	return true


func trigger_commander_skill(team: int, skill_id: String) -> bool:
	if battle_over:
		return false
	if not skill_cooldowns.has(team):
		return false
	var team_cds: Dictionary = skill_cooldowns[team] as Dictionary
	if not team_cds.has(skill_id):
		return false
	if float(team_cds[skill_id]) > 0.0:
		return false

	# Require at least one living fighting squad on this team
	var any_alive: bool = false
	for sq in squads:
		if sq.team == team and sq.get_fighting_count() > 0:
			any_alive = true
			break
	if not any_alive:
		return false

	if skill_id == "hold":
		team_cds["hold"] = HOLD_SKILL_COOLDOWN
		var cmd_has_pos: bool = false
		var cmd_pos_v: Vector2 = Vector2.ZERO
		for sq in squads:
			if sq.team == team and sq.is_commander_squad and sq.has_living_commander():
				cmd_has_pos = true
				cmd_pos_v = sq.get_commander_position()
				break
		for sq in squads:
			if sq.team != team:
				continue
			if sq.get_fighting_count() > 0:
				sq.hold_buff_timer = HOLD_SKILL_DURATION
				sq.morale = minf(sq.morale_max, sq.morale + 14.0)
				for s in sq.soldiers:
					if s.alive and not s.exited_map:
						s.stamina = minf(100.0, s.stamina + 12.0)
				sq.refresh_cache()
			elif sq.can_rally():
				# Commander horn inspires non-shattered routing squads to rally!
				var near_cmd: bool = cmd_has_pos and sq.get_centroid().distance_to(cmd_pos_v) <= 42.0
				var rally_boost: float = 24.0 if near_cmd else 14.0
				sq.hold_buff_timer = HOLD_SKILL_DURATION
				sq.morale = minf(65.0, sq.morale + rally_boost)
		_push_event(recent_skill_events, {"team": team, "skill": "hold"})
		return true
	elif skill_id == "charge":
		team_cds["charge"] = CHARGE_SKILL_COOLDOWN
		for sq in squads:
			if sq.team == team and sq.get_fighting_count() > 0:
				sq.charge_buff_timer = CHARGE_SKILL_DURATION
				sq.morale = minf(sq.morale_max, sq.morale + 8.0)
				if sq.order == SquadSim.Order.ATTACK_SQUAD:
					sq.order = SquadSim.Order.CHARGE
		_push_event(recent_skill_events, {"team": team, "skill": "charge"})
		return true
	return false


func get_skill_cooldown(team: int, skill_id: String) -> float:
	if skill_cooldowns.has(team):
		var d: Dictionary = skill_cooldowns[team] as Dictionary
		return float(d.get(skill_id, 0.0))
	return 0.0


func get_squad(squad_id: int) -> SquadSim:
	if squad_by_id.has(squad_id):
		return squad_by_id[squad_id] as SquadSim
	return null


func step(dt: float) -> void:
	if dt <= 0.0:
		return
	var clamped_dt: float = minf(dt, 0.05)

	if battle_over:
		# Still decay visual timers on corpses/projectiles gently
		_update_post_battle_timers(clamped_dt)
		return

	elapsed_time += clamped_dt

	# 1. Cooldowns & squad buff timers
	for team_key in skill_cooldowns.keys():
		var cds: Dictionary = skill_cooldowns[team_key] as Dictionary
		cds["hold"] = maxf(0.0, float(cds["hold"]) - clamped_dt)
		cds["charge"] = maxf(0.0, float(cds["charge"]) - clamped_dt)

	for sq in squads:
		sq.hold_buff_timer = maxf(0.0, sq.hold_buff_timer - clamped_dt)
		sq.charge_buff_timer = maxf(0.0, sq.charge_buff_timer - clamped_dt)
		sq.recent_casualties = maxf(0.0, sq.recent_casualties - clamped_dt * 0.45)
		sq.flank_pressure = maxf(0.0, sq.flank_pressure - clamped_dt * 0.38)
		sq.rear_pressure = maxf(0.0, sq.rear_pressure - clamped_dt * 0.38)
		sq.shock_penalty = maxf(0.0, sq.shock_penalty - clamped_dt * 2.2)

	# 2. AI commanders
	for ai_team in ai_controllers.keys():
		var ai: BattleAI = ai_controllers[ai_team] as BattleAI
		ai.update(self, clamped_dt)

	# 3. Spatial grid rebuild
	_rebuild_spatial_grid()

	# 4. Periodic slot compaction so living soldiers close ranks naturally
	_slot_recalc_timer += clamped_dt
	if _slot_recalc_timer >= 0.6:
		_slot_recalc_timer = 0.0
		for sq in squads:
			if sq.order != SquadSim.Order.ROUTING and sq.get_alive_count() > 0:
				sq.assign_slots_to_soldiers()

	# 5. Update squad orders & soldier movement + separation + cavalry charge impact + melee + ranged
	for sq in squads:
		_step_squad_movement_and_combat(sq, clamped_dt)

	# 6. Update ballistic projectiles
	_step_projectiles(clamped_dt)

	# 6b. Update Assault Ladders
	if siege_layout != null:
		_step_siege_systems(clamped_dt)

	# 7. Refresh squad centroids/alive counts & evaluate dynamic morale / routing
	for sq in squads:
		sq.refresh_cache()
	_step_morale(clamped_dt)

	# 7b. Update Siege Courtyard Capture objective
	if siege_layout != null:
		_step_siege_capture(clamped_dt)

	# 8. Check victory / defeat condition
	_check_battle_end()


func build_result() -> BattleResult:
	var res: BattleResult = BattleResult.new()
	res.finished = battle_over
	res.winner_team = winner_team
	res.elapsed_time = elapsed_time
	res.team_factions = setup.team_factions.duplicate(true)
	res.team_totals = {
		0: {"initial": 0, "survivors": 0, "casualties": 0, "routed": 0, "kills": 0, "xp": 0},
		1: {"initial": 0, "survivors": 0, "casualties": 0, "routed": 0, "kills": 0, "xp": 0},
	}

	for sq in squads:
		var kills: int = sq.get_total_kills()
		var casualties: int = sq.get_casualty_count()
		var routed: int = sq.get_routed_count()
		var survivors: int = sq.initial_count - casualties
		var tier: int = int(sq.unit_def.get("tier", 1))
		var victory_bonus: int = 80 if (winner_team == sq.team) else 25
		var xp: int = kills * (28 + tier * 6) + survivors * 8 + victory_bonus

		res.squad_results.append({
			"squad_id": sq.id,
			"team": sq.team,
			"unit_id": sq.unit_id,
			"name_zh": String(sq.unit_def.get("name_zh", sq.unit_id)),
			"initial": sq.initial_count,
			"survivors": survivors,
			"casualties": casualties,
			"routed": routed,
			"kills": kills,
			"xp": xp,
			"is_commander": sq.is_commander_squad,
		})

		if res.team_totals.has(sq.team):
			var tot: Dictionary = res.team_totals[sq.team] as Dictionary
			tot["initial"] = int(tot["initial"]) + sq.initial_count
			tot["survivors"] = int(tot["survivors"]) + survivors
			tot["casualties"] = int(tot["casualties"]) + casualties
			tot["routed"] = int(tot["routed"]) + routed
			tot["kills"] = int(tot["kills"]) + kills
			tot["xp"] = int(tot["xp"]) + xp

	return res


func get_team_alive_count(team: int) -> int:
	var n: int = 0
	for sq in squads:
		if sq.team == team:
			n += sq.get_alive_count()
	return n


func get_team_fighting_count(team: int) -> int:
	var n: int = 0
	for sq in squads:
		if sq.team == team:
			n += sq.get_fighting_count()
	return n


func get_team_initial_count(team: int) -> int:
	var n: int = 0
	for sq in squads:
		if sq.team == team:
			n += sq.initial_count
	return n


func get_team_average_morale(team: int) -> float:
	var sum_m: float = 0.0
	var weight: float = 0.0
	for sq in squads:
		if sq.team == team and sq.get_alive_count() > 0:
			var w: float = float(sq.get_alive_count())
			sum_m += sq.morale * w
			weight += w
	if weight <= 0.0:
		return 0.0
	return sum_m / weight


func _step_squad_movement_and_combat(sq: SquadSim, dt: float) -> void:
	var unit_def: Dictionary = sq.unit_def
	var form_def: Dictionary = sq.formation_def

	var base_speed: float = float(unit_def.get("move_speed", 4.0))
	var squad_speed_mult: float = (
		float(form_def.get("move_speed_mult", 1.0))
		* (1.22 if sq.charge_buff_timer > 0.0 else 1.0)
		* (1.15 if sq.order == SquadSim.Order.CHARGE else 1.0)
	)
	var atk_range: float = float(unit_def.get("attack_range", 2.0))
	var atk_cooldown: float = maxf(0.25, float(unit_def.get("attack_cooldown", 1.2)))
	var armor_load: float = 0.88 + clampf(float(unit_def.get("armor", 15.0)) / 80.0, 0.0, 0.48)
	var is_ranged_unit: bool = sq.is_ranged()
	var is_mounted_unit: bool = sq.is_mounted()
	var is_horse_archer_unit: bool = sq.is_horse_archer()
	var has_thrown_unit: bool = sq.has_thrown_weapon()
	var thrown_cooldown: float = maxf(0.4, float(unit_def.get("thrown_cooldown", 1.85)))

	var target_enemy_sq: SquadSim = _resolve_squad_attack_target(sq)
	var pursue_target_id: int = target_enemy_sq.id if (sq.pursue_routing and target_enemy_sq != null) else -1
	var all_arrived: bool = true

	for s in sq.soldiers:
		if not s.alive:
			s.death_time += dt
			s.hit_flash = maxf(0.0, s.hit_flash - dt * 4.5)
			continue
		if s.exited_map:
			continue

		s.hit_flash = maxf(0.0, s.hit_flash - dt * 5.0)
		s.attack_lunge = maxf(0.0, s.attack_lunge - dt * 5.5)
		s.attack_timer = maxf(0.0, s.attack_timer - dt)
		s.thrown_timer = maxf(0.0, s.thrown_timer - dt)
		s.recent_fire_timer = maxf(0.0, s.recent_fire_timer - dt)
		s.impact_cooldown = maxf(0.0, s.impact_cooldown - dt)
		s.stun_timer = maxf(0.0, s.stun_timer - dt)
		s.anim_phase += dt * (2.6 + s.vel.length() * (1.15 if is_mounted_unit else 1.55))

		var in_water: bool = terrain.is_in_water(s.pos.x, s.pos.y)
		var forest_cover: float = terrain.get_forest_cover(s.pos.x, s.pos.y)
		var snow_depth: float = terrain.get_snow_depth(s.pos.x, s.pos.y)
		var desert_heat: float = terrain.get_desert_heat(s.pos.x, s.pos.y)

		if s.routing or sq.order == SquadSim.Order.ROUTING:
			_step_routing_soldier(s, sq, dt, base_speed, armor_load, in_water, forest_cover, snow_depth, desert_heat)
			continue

		if s.stun_timer > 0.0:
			_step_stunned_soldier(s, dt, is_mounted_unit)
			all_arrived = false
			continue

		var melee_detect_radius: float = maxf(3.4, atk_range + 1.4) if not is_ranged_unit else (13.5 if is_horse_archer_unit else 3.2)
		var nearest_enemy: SoldierSim = _find_nearest_enemy_soldier(s.pos, sq.team, melee_detect_radius, pursue_target_id)
		var melee_reach: float = (atk_range if not is_ranged_unit else 1.85) + s.get_radius() + 0.45
		var dist_to_nearest: float = s.pos.distance_to(nearest_enemy.pos) if nearest_enemy != null else INF
		s.in_melee = (nearest_enemy != null and dist_to_nearest <= melee_reach + 0.65)

		# Desired goal & facing
		var desired_pos: Vector2 = s.target_slot
		var desired_facing: Vector2 = sq.target_facing
		var engaging_close: bool = false
		if sq.order == SquadSim.Order.ATTACK_SQUAD or sq.order == SquadSim.Order.CHARGE:
			var ha_skirmish_mode: bool = is_horse_archer_unit and s.ammo > 0 and sq.order == SquadSim.Order.ATTACK_SQUAD and sq.fire_at_will
			if ha_skirmish_mode and target_enemy_sq != null:
				# Mounted archery skirmish/Cantabrian orbit: keep standoff distance & kite approaching threats!
				var enemy_center: Vector2 = target_enemy_sq.get_centroid()
				var to_enemy_c: Vector2 = enemy_center - s.pos
				var dist_ec: float = to_enemy_c.length()
				var orbit_sign: float = 1.0 if (sq.id % 2 == 0) else -1.0
				var opt_r: float = clampf(atk_range * 0.62, 17.0, 26.0)
				var near_edge: bool = absf(s.pos.x) > 54.0 or absf(s.pos.y) > 54.0
				var inward: Vector2 = (-s.pos).normalized() if near_edge else Vector2.ZERO
				var steer_ha: Vector2 = Vector2.ZERO
				var step_ha: float = 12.0
				var kiting_close: bool = false
				var away_close: Vector2 = Vector2.ZERO
				var tang_close: Vector2 = Vector2.ZERO
				if nearest_enemy != null and dist_to_nearest < 13.0:
					kiting_close = true
					away_close = (s.pos - nearest_enemy.pos).normalized()
					if away_close.length_squared() < 0.001:
						away_close = Vector2(0.0, 1.0 if sq.team == 0 else -1.0)
					tang_close = Vector2(-away_close.y, away_close.x) * orbit_sign
					if near_edge and tang_close.dot(inward) < 0.0:
						tang_close = -tang_close
					steer_ha = (away_close * 0.72 + tang_close * 0.68).normalized()
					step_ha = 14.0
				elif dist_ec > opt_r + 5.0:
					var dir_ec: Vector2 = to_enemy_c / maxf(0.01, dist_ec)
					var tang_ec: Vector2 = Vector2(-dir_ec.y, dir_ec.x) * orbit_sign
					steer_ha = (dir_ec * 0.76 + tang_ec * 0.42).normalized()
					step_ha = 14.0
				else:
					var away_ec: Vector2 = (-to_enemy_c / maxf(0.01, dist_ec)) if dist_ec > 0.01 else Vector2(0.0, 1.0)
					var tang_ec: Vector2 = Vector2(-away_ec.y, away_ec.x) * orbit_sign
					if near_edge and tang_ec.dot(inward) < 0.0:
						tang_ec = -tang_ec
					var radial_bias: float = clampf((opt_r - dist_ec) / 10.0, -0.35, 0.65)
					steer_ha = (tang_ec * 0.85 + away_ec * radial_bias).normalized()
					step_ha = 12.0
				if near_edge:
					if kiting_close and inward.dot(away_close) < 0.0:
						# Pursuer is between us and map center: peel tangentially along the border instead of riding through them
						steer_ha = (tang_close * 0.86 + away_close * 0.34 + inward * 0.22).normalized()
					else:
						steer_ha = (steer_ha * 0.45 + inward * 0.85).normalized()
				desired_pos = terrain.clamp_position(s.pos + steer_ha * step_ha, 8.0)
				if siege_layout != null and s.pos.y > siege_layout.wall_front_z:
					# Keep besieging horse archers on the open south approach instead of hugging sealed castle walls
					desired_pos.y = maxf(desired_pos.y, 2.0)
				desired_facing = steer_ha
			elif nearest_enemy != null and dist_to_nearest < 10.5:
				desired_facing = (nearest_enemy.pos - s.pos).normalized()
				if is_ranged_unit and s.ammo > 0 and sq.order != SquadSim.Order.CHARGE and sq.fire_at_will and dist_to_nearest > 3.2:
					desired_pos = s.pos
				else:
					desired_pos = nearest_enemy.pos
					engaging_close = true
			elif target_enemy_sq != null:
				var enemy_center: Vector2 = target_enemy_sq.get_centroid()
				desired_facing = (enemy_center - s.pos).normalized()
				if is_ranged_unit and s.ammo > 0 and sq.order != SquadSim.Order.CHARGE and sq.fire_at_will and s.pos.distance_to(enemy_center) <= atk_range * 0.88:
					desired_pos = s.pos
				else:
					desired_pos = enemy_center + (s.target_slot - sq.target_pos) * 0.65
		elif nearest_enemy != null and dist_to_nearest < melee_reach + 0.75 and not is_ranged_unit:
			var to_e_dir: Vector2 = (nearest_enemy.pos - s.pos).normalized()
			if s.facing.dot(to_e_dir) >= -0.15 or dist_to_nearest <= melee_reach:
				desired_pos = s.target_slot.lerp(nearest_enemy.pos, 0.52)
				desired_facing = to_e_dir
				engaging_close = true

		var raw_desired_pos: Vector2 = desired_pos
		if siege_layout != null and not engaging_close:
			desired_pos = siege_layout.get_assault_waypoint(s.pos, desired_pos, is_mounted_unit)

		var to_goal: Vector2 = desired_pos - s.pos
		var dist_goal: float = to_goal.length()
		if s.pos.distance_to(raw_desired_pos) > 1.2:
			all_arrived = false

		var move_dir: Vector2 = to_goal / dist_goal if dist_goal > 0.001 else Vector2.ZERO
		var slope_dir: float = terrain.get_directional_slope(s.pos.x, s.pos.y, move_dir) if dist_goal > 0.15 else 0.0
		var climbing_ladder: bool = (siege_layout != null and not is_mounted_unit and siege_layout.is_climbing_ladder(s.pos))
		var max_spd: float = _compute_soldier_max_speed(
			s, base_speed * squad_speed_mult, in_water, forest_cover, snow_depth, desert_heat, climbing_ladder, slope_dir
		)

		var desired_vel: Vector2 = Vector2.ZERO
		if dist_goal > 0.22:
			var arrive_scale: float = 1.0 if engaging_close else clampf(dist_goal / 1.4, 0.2, 1.0)
			desired_vel = move_dir * (max_spd * arrive_scale)
		desired_vel += _compute_separation(s)
		if desired_vel.length() > max_spd * 1.15:
			desired_vel = desired_vel.normalized() * (max_spd * 1.15)

		s.vel = s.vel.lerp(desired_vel, minf(1.0, dt * (5.5 if is_mounted_unit else 9.0)))
		_apply_soldier_motion(s, dt, is_mounted_unit)
		_step_soldier_facing(s, sq, dt, desired_facing, engaging_close, nearest_enemy, dist_to_nearest, melee_reach)
		_step_soldier_charge_momentum(s, sq, dt, base_speed, in_water, forest_cover, snow_depth)
		_step_soldier_stamina(s, sq, dt, armor_load, slope_dir, in_water, forest_cover, snow_depth, desert_heat, climbing_ladder)

		# Combat actions: charge impact, melee, thrown weapons (throwing axes / javelins), primary ranged
		if is_mounted_unit and s.charge_momentum >= 0.42 and s.impact_cooldown <= 0.0:
			var impact_target: SoldierSim = _find_nearest_enemy_soldier(s.pos, sq.team, 1.9, pursue_target_id)
			if impact_target != null:
				_resolve_cavalry_charge_impact(s, sq, impact_target)

		if nearest_enemy != null and dist_to_nearest <= melee_reach and s.attack_timer <= 0.0:
			_resolve_melee_attack(s, sq, nearest_enemy)
			s.attack_timer = atk_cooldown * SoldierSim.get_fatigue_cooldown_mult(s.stamina) * rng.randf_range(0.88, 1.14)
		elif not climbing_ladder:
			var threw_now: bool = false
			if has_thrown_unit and s.thrown_ammo > 0 and not s.in_melee and s.thrown_timer <= 0.0 and sq.fire_at_will:
				var threw: bool = _try_throw_weapon(s, sq, target_enemy_sq)
				if threw:
					var throw_cd_mult: float = lerpf(1.0, SoldierSim.get_fatigue_cooldown_mult(s.stamina), 0.55)
					s.thrown_timer = thrown_cooldown * throw_cd_mult * rng.randf_range(0.9, 1.15)
					if is_ranged_unit:
						# Share weapon recovery so dual-weapon skirmishers do not fire a bow 0.05s after throwing a javelin
						s.attack_timer = maxf(s.attack_timer, s.thrown_timer)
					threw_now = true
				else:
					s.thrown_timer = 0.35

			if not threw_now and is_ranged_unit and s.ammo > 0 and not s.in_melee and s.attack_timer <= 0.0 and sq.fire_at_will:
				var can_fire_now: bool = is_horse_archer_unit or (s.vel.length() < 1.8)
				if can_fire_now:
					var fired: bool = _try_fire_ranged(s, sq, target_enemy_sq)
					if fired:
						var ranged_cd_mult: float = lerpf(1.0, SoldierSim.get_fatigue_cooldown_mult(s.stamina), 0.55)
						s.attack_timer = atk_cooldown * ranged_cd_mult * rng.randf_range(0.9, 1.15)
						if has_thrown_unit:
							s.thrown_timer = maxf(s.thrown_timer, s.attack_timer)
					else:
						s.attack_timer = 0.35

	if sq.order == SquadSim.Order.MOVE:
		var has_next_wp: bool = not sq.order_queue.is_empty()
		var passed_intermediate: bool = has_next_wp and sq.get_centroid().distance_to(sq.target_pos) <= (4.6 if is_mounted_unit else 3.4)
		if passed_intermediate or all_arrived:
			if not _advance_squad_order_queue(sq):
				sq.order = SquadSim.Order.HOLD


func _advance_squad_order_queue(sq: SquadSim) -> bool:
	while not sq.order_queue.is_empty():
		var item: Dictionary = sq.pop_next_queued_order()
		var kind: String = String(item.get("type", ""))
		if kind == "move":
			sq.issue_move(item["pos"] as Vector2, item["facing"] as Vector2, int(item.get("cols", -1)), false)
			return true
		elif kind == "attack":
			var tid: int = int(item.get("target_squad_id", -1))
			var tsq: SquadSim = get_squad(tid)
			var allow_pursue: bool = bool(item.get("pursue_routing", false))
			if tsq != null and (tsq.get_fighting_count() > 0 or (allow_pursue and tsq.get_alive_count() > 0)):
				sq.issue_attack(tid, bool(item.get("charge", false)), allow_pursue, false)
				return true
	return false


func _resolve_squad_attack_target(sq: SquadSim) -> SquadSim:
	if sq.order != SquadSim.Order.ATTACK_SQUAD and sq.order != SquadSim.Order.CHARGE:
		return null
	var target_sq: SquadSim = get_squad(sq.target_squad_id)
	if target_sq != null:
		if target_sq.get_fighting_count() > 0:
			# Clear pursuit flag if a previously chased routing squad rallied back into combat
			sq.pursue_routing = false
			return target_sq
		if sq.pursue_routing and target_sq.get_alive_count() > 0:
			return target_sq

	sq.pursue_routing = false
	if _advance_squad_order_queue(sq):
		return get_squad(sq.target_squad_id) if (sq.order == SquadSim.Order.ATTACK_SQUAD or sq.order == SquadSim.Order.CHARGE) else null
	target_sq = _find_nearest_enemy_squad(sq)
	if target_sq != null:
		sq.target_squad_id = target_sq.id
		return target_sq
	sq.order = SquadSim.Order.HOLD
	sq.target_squad_id = -1
	return null


func _step_routing_soldier(
	s: SoldierSim,
	sq: SquadSim,
	dt: float,
	base_speed: float,
	armor_load: float,
	in_water: bool,
	forest_cover: float,
	snow_depth: float,
	desert_heat: float = 0.0
) -> void:
	s.routing = true
	s.in_melee = false
	var flee_dir: Vector2 = Vector2(0.0, 1.0 if sq.team == 0 else -1.0)
	if absf(s.pos.x) > 52.0:
		flee_dir = Vector2(signf(s.pos.x), flee_dir.y * 0.5).normalized()
	var flee_speed: float = base_speed * 1.18 * maxf(0.75, SoldierSim.get_fatigue_speed_mult(s.stamina))
	if in_water:
		flee_speed *= 0.65
	if forest_cover >= 0.25:
		flee_speed *= lerpf(1.0, 0.72 if s.mounted else 0.92, forest_cover)
	if snow_depth >= 0.50:
		flee_speed *= lerpf(1.0, 0.78 if s.mounted else 0.86, snow_depth)
	if desert_heat >= 0.50:
		flee_speed *= lerpf(1.0, 0.95, desert_heat)
	s.vel = s.vel.lerp(flee_dir * flee_speed, minf(1.0, dt * 6.0))
	var next_flee: Vector2 = s.pos + (s.vel + s.knockback) * dt
	if siege_layout != null:
		next_flee = siege_layout.resolve_movement(s.pos, next_flee, s.mounted)
	s.pos = next_flee
	s.knockback = s.knockback.lerp(Vector2.ZERO, minf(1.0, dt * 7.0))
	if s.vel.length_squared() > 0.05:
		s.facing = s.vel.normalized()
	var snow_drain: float = 1.2 * snow_depth if snow_depth >= 0.50 else 0.0
	var heat_drain: float = 0.75 * armor_load * desert_heat if desert_heat >= 0.50 else 0.0
	s.stamina = maxf(0.0, s.stamina - (1.8 * armor_load + snow_drain + heat_drain) * dt)
	if terrain.is_outside_bounds(s.pos, 1.5):
		s.exited_map = true


func _step_stunned_soldier(s: SoldierSim, dt: float, is_mounted_unit: bool) -> void:
	s.in_melee = false
	s.vel = s.vel.lerp(Vector2.ZERO, minf(1.0, dt * 7.5))
	var next_stun: Vector2 = terrain.clamp_position(s.pos + (s.vel + s.knockback) * dt, 2.5)
	if siege_layout != null:
		next_stun = siege_layout.resolve_movement(s.pos, next_stun, is_mounted_unit)
	s.pos = next_stun
	s.knockback = s.knockback.lerp(Vector2.ZERO, minf(1.0, dt * 6.0))


func _compute_soldier_max_speed(
	s: SoldierSim,
	base_squad_speed: float,
	in_water: bool,
	forest_cover: float,
	snow_depth: float,
	desert_heat: float,
	climbing_ladder: bool,
	slope_dir: float
) -> float:
	var spd: float = base_squad_speed * SoldierSim.get_fatigue_speed_mult(s.stamina)
	if in_water:
		spd *= 0.65
	if forest_cover >= 0.25:
		spd *= lerpf(1.0, 0.66 if s.mounted else 0.90, forest_cover)
	if snow_depth >= 0.50:
		spd *= lerpf(1.0, 0.70 if s.mounted else 0.82, snow_depth)
	if desert_heat >= 0.50:
		spd *= lerpf(1.0, 0.94 if s.mounted else 0.96, desert_heat)
	if climbing_ladder:
		spd *= 0.58
	if slope_dir != 0.0:
		spd *= clampf(1.0 - slope_dir * 0.65, 0.66, 1.16)
	return spd


func _apply_soldier_motion(s: SoldierSim, dt: float, is_mounted_unit: bool) -> void:
	var raw_next: Vector2 = terrain.clamp_position(s.pos + (s.vel + s.knockback) * dt, 2.5)
	var next_pos: Vector2 = raw_next
	if siege_layout != null:
		next_pos = siege_layout.resolve_movement(s.pos, raw_next, is_mounted_unit)
		if absf(next_pos.x - raw_next.x) > 0.01:
			s.vel.x *= 0.2
		if absf(next_pos.y - raw_next.y) > 0.01:
			s.vel.y *= 0.2
	s.pos = next_pos
	s.knockback = s.knockback.lerp(Vector2.ZERO, minf(1.0, dt * 6.5))


func _step_soldier_facing(
	s: SoldierSim,
	sq: SquadSim,
	dt: float,
	desired_facing: Vector2,
	engaging_close: bool,
	nearest_enemy: SoldierSim,
	dist_to_nearest: float,
	melee_reach: float
) -> void:
	var target_face: Vector2 = desired_facing
	if s.vel.length() > 0.75 and not engaging_close:
		target_face = s.vel.normalized()
	elif nearest_enemy != null and dist_to_nearest < 4.5:
		var to_near: Vector2 = (nearest_enemy.pos - s.pos).normalized()
		var allow_turn: bool = (
			sq.order == SquadSim.Order.ATTACK_SQUAD
			or sq.order == SquadSim.Order.CHARGE
			or dist_to_nearest <= melee_reach
			or s.facing.dot(to_near) >= -0.15
		)
		if allow_turn:
			target_face = to_near
	if target_face.length_squared() > 0.001:
		var turn_rate: float = 1.65 if sq.formation_id == "shield_wall" else (3.0 if s.mounted else 3.4)
		var max_step: float = turn_rate * dt
		s.facing = s.facing.rotated(clampf(s.facing.angle_to(target_face.normalized()), -max_step, max_step)).normalized()


func _step_soldier_charge_momentum(
	s: SoldierSim,
	sq: SquadSim,
	dt: float,
	base_speed: float,
	in_water: bool,
	forest_cover: float,
	snow_depth: float
) -> void:
	if not s.mounted:
		s.charge_momentum = 0.0
		return
	# Skirmishing horse archers with ammo do not build lance-charge momentum unless explicitly charging
	if sq.is_horse_archer() and s.ammo > 0 and sq.order != SquadSim.Order.CHARGE:
		s.charge_momentum = maxf(0.0, s.charge_momentum - dt * 1.8)
		return
	var fatigue_charge_mult: float = SoldierSim.get_fatigue_charge_mult(s.stamina)
	var momentum_cap: float = fatigue_charge_mult
	var build_rate: float = 0.62 * fatigue_charge_mult
	if in_water:
		momentum_cap = minf(momentum_cap, 0.60)
		build_rate *= 0.65
	if forest_cover >= 0.25:
		momentum_cap = minf(momentum_cap, lerpf(1.0, 0.45, forest_cover))
		build_rate *= lerpf(1.0, 0.48, forest_cover)
	if snow_depth >= 0.50:
		momentum_cap = minf(momentum_cap, lerpf(1.0, 0.72, snow_depth))
		build_rate *= lerpf(1.0, 0.74, snow_depth)
	if s.vel.length() / maxf(1.0, base_speed) >= 0.55 and not s.in_melee:
		if sq.formation_id == "wedge":
			build_rate *= 1.25
		if sq.charge_buff_timer > 0.0 or sq.order == SquadSim.Order.CHARGE:
			build_rate *= 1.3
		if s.charge_momentum < momentum_cap:
			s.charge_momentum = minf(momentum_cap, s.charge_momentum + dt * build_rate)
		elif s.charge_momentum > momentum_cap:
			s.charge_momentum = maxf(momentum_cap, s.charge_momentum - dt * 1.8)
	else:
		s.charge_momentum = maxf(0.0, s.charge_momentum - dt * 1.35)


func _step_soldier_stamina(
	s: SoldierSim,
	sq: SquadSim,
	dt: float,
	armor_load: float,
	slope_dir: float,
	in_water: bool,
	forest_cover: float,
	snow_depth: float,
	desert_heat: float,
	climbing_ladder: bool
) -> void:
	var in_snow: bool = snow_depth >= 0.50
	var in_forest: bool = forest_cover >= 0.25
	var in_desert: bool = desert_heat >= 0.50
	var stam_delta: float = 0.0
	if s.in_melee:
		stam_delta = -2.6 * armor_load
		if in_snow:
			stam_delta -= 0.9 * snow_depth
		if in_desert:
			stam_delta -= 0.75 * armor_load * desert_heat
		if in_water:
			stam_delta -= 1.0
	elif s.vel.length() >= 0.45:
		var is_charging_now: bool = (
			sq.order == SquadSim.Order.CHARGE
			or sq.charge_buff_timer > 0.0
			or s.charge_momentum >= 0.45
		)
		stam_delta = -(4.1 if is_charging_now else 1.15) * armor_load
		if slope_dir > 0.05:
			stam_delta -= slope_dir * 4.5 * armor_load
		if in_water:
			stam_delta -= 2.4
		if in_snow:
			stam_delta -= (2.3 if s.mounted else 1.45) * snow_depth
		if in_desert:
			stam_delta -= (0.95 if s.mounted else 0.85) * armor_load * desert_heat
		if in_forest:
			stam_delta -= (1.65 if s.mounted else 0.35) * forest_cover
		if climbing_ladder:
			stam_delta -= 3.2
	else:
		var rec_rate: float = 5.4 if sq.order == SquadSim.Order.HOLD else 4.2
		if s.recent_fire_timer > 0.0:
			rec_rate *= 0.18
		if in_water:
			rec_rate *= 0.50
		if in_snow:
			rec_rate *= lerpf(1.0, 0.72, snow_depth)
		if in_desert:
			rec_rate *= lerpf(1.0, 0.84, desert_heat)
		stam_delta = rec_rate
	s.stamina = clampf(s.stamina + stam_delta * dt, 0.0, 100.0)


func _resolve_cavalry_charge_impact(attacker: SoldierSim, atk_sq: SquadSim, defender: SoldierSim) -> void:
	var def_sq: SquadSim = get_squad(defender.squad_id)
	if def_sq == null or not defender.alive:
		return

	var to_attacker: Vector2 = (attacker.pos - defender.pos).normalized()
	var dot_front: float = defender.facing.dot(to_attacker)
	var def_anti_cav: float = float(def_sq.unit_def.get("anti_cavalry_mult", 1.0))
	var def_form_charge_res: float = float(def_sq.formation_def.get("charge_resist_mult", 1.0))

	# Hard counter: Frontal Braced Pikemen (anti_cavalry_mult >= 1.95) impale the charging horse!
	if def_sq.is_braced() and dot_front >= 0.15 and def_anti_cav >= 1.95:
		var def_atk: float = float(def_sq.unit_def.get("attack_damage", 16.0))
		var def_fatigue_mult: float = lerpf(1.0, SoldierSim.get_fatigue_melee_mult(defender.stamina), 0.5)
		var counter_raw: float = def_atk * def_anti_cav * (1.1 + attacker.charge_momentum * 0.95) * def_form_charge_res * def_fatigue_mult
		var counter_ap: float = float(def_sq.unit_def.get("armor_pierce", 0.35)) + 0.18
		_apply_damage(defender, def_sq, attacker, atk_sq, counter_raw, counter_ap, false, false, 1.0)

		# Stop the horse cold and recoil backward
		var recoil_dir: Vector2 = (attacker.pos - defender.pos).normalized()
		attacker.knockback += recoil_dir * 4.2
		attacker.vel *= 0.12
		attacker.charge_momentum = 0.0
		attacker.impact_cooldown = 1.6
		attacker.stamina = maxf(0.0, attacker.stamina - 4.0)
		defender.attack_lunge = 1.0
		defender.attack_dir = to_attacker

		# Morale shock to the impaled cavalry squad
		atk_sq.shock_penalty = minf(36.0, atk_sq.shock_penalty + 5.0)

		var impact_world: Vector3 = Vector3(
			(attacker.pos.x + defender.pos.x) * 0.5,
			terrain.get_height(defender.pos.x, defender.pos.y) + 1.1,
			(attacker.pos.y + defender.pos.y) * 0.5
		)
		_push_event(recent_charge_impacts, {
			"pos": impact_world,
			"dir": recoil_dir,
			"countered": true,
			"team": defender.team,
		})
		return

	# Unbraced or Flank/Rear Cavalry Charge: EXPLOSIVE IMPACT!
	# (Braced shield sergeants still blunt frontal shock and deal minor brace counter-damage)
	if def_sq.is_braced() and dot_front >= 0.35 and def_anti_cav >= 1.35:
		var brace_atk: float = float(def_sq.unit_def.get("attack_damage", 16.0)) * def_anti_cav * 0.42
		_apply_damage(defender, def_sq, attacker, atk_sq, brace_atk, float(def_sq.unit_def.get("armor_pierce", 0.15)), true, false, 1.0)
	var dir_mult: float = _get_directional_multiplier(dot_front)
	var charge_bonus: float = float(atk_sq.unit_def.get("charge_bonus", 24.0))
	var form_charge_mult: float = float(atk_sq.formation_def.get("charge_damage_mult", 1.0))
	var buff_mult: float = 1.3 if atk_sq.charge_buff_timer > 0.0 else 1.0
	var fatigue_charge_dmg: float = lerpf(1.0, SoldierSim.get_fatigue_melee_mult(attacker.stamina), 0.65)
	var def_forest_cov: float = terrain.get_forest_cover(defender.pos.x, defender.pos.y)
	var forest_charge_damp: float = lerpf(1.0, 0.75, def_forest_cov) if def_forest_cov >= 0.25 else 1.0
	var raw_dmg: float = charge_bonus * attacker.charge_momentum * form_charge_mult * dir_mult * buff_mult * fatigue_charge_dmg * forest_charge_damp
	# Reduce damage slightly if enemy is in dense shield_wall frontally
	if dot_front >= 0.35 and def_form_charge_res > 1.0:
		raw_dmg /= (1.0 + (def_form_charge_res - 1.0) * 0.55)

	var ap: float = float(atk_sq.unit_def.get("armor_pierce", 0.3)) + 0.12
	_apply_damage(attacker, atk_sq, defender, def_sq, raw_dmg, ap, dot_front >= 0.35, false, dir_mult)

	# Knockback proportional to mass ratio
	var atk_mass: float = float(atk_sq.unit_def.get("mass", 2.5))
	var def_mass: float = maxf(0.6, float(def_sq.unit_def.get("mass", 1.0)) * def_form_charge_res)
	var push_dir: Vector2 = attacker.vel.normalized() if attacker.vel.length_squared() > 0.1 else attacker.facing
	defender.knockback += push_dir * clampf((5.2 * atk_mass / def_mass) * attacker.charge_momentum, 2.2, 9.5)

	# Morale shock to impacted infantry (devastating from flank/rear!)
	var shock: float = (2.8 + 2.4 * attacker.charge_momentum) * dir_mult * forest_charge_damp
	def_sq.shock_penalty = minf(40.0, def_sq.shock_penalty + shock)
	if dot_front < -0.35:
		def_sq.rear_pressure = minf(2.0, def_sq.rear_pressure + 0.75)
	elif dot_front < 0.35:
		def_sq.flank_pressure = minf(2.0, def_sq.flank_pressure + 0.5)

	attacker.attack_lunge = 1.0
	attacker.attack_dir = push_dir
	attacker.charge_momentum *= 0.32
	attacker.impact_cooldown = 1.2
	attacker.stamina = maxf(0.0, attacker.stamina - 3.5)

	var world_pos: Vector3 = Vector3(
		defender.pos.x,
		terrain.get_height(defender.pos.x, defender.pos.y) + 1.0,
		defender.pos.y
	)
	_push_event(recent_charge_impacts, {
		"pos": world_pos,
		"dir": push_dir,
		"countered": false,
		"team": attacker.team,
	})


func _resolve_melee_attack(attacker: SoldierSim, atk_sq: SquadSim, defender: SoldierSim) -> void:
	var def_sq: SquadSim = get_squad(defender.squad_id)
	if def_sq == null or not defender.alive:
		return

	var to_attacker: Vector2 = (attacker.pos - defender.pos).normalized()
	var dot_front: float = defender.facing.dot(to_attacker)
	var is_frontal: bool = dot_front >= 0.35
	var dir_mult: float = _get_directional_multiplier(dot_front)

	var base_dmg: float = float(atk_sq.unit_def.get("attack_damage", 12.0))
	if atk_sq.is_ranged():
		# Ranged troops use sidearm daggers/swords in melee (weaker than primary ranged damage)
		base_dmg *= 0.52

	# Anti-cavalry bonus in regular melee too (e.g., pikemen stabbing stuck horses)
	if defender.mounted:
		var anti_cav: float = float(atk_sq.unit_def.get("anti_cavalry_mult", 1.0))
		base_dmg *= anti_cav

	# Commander charge buff adds melee ferocity
	if atk_sq.charge_buff_timer > 0.0:
		base_dmg *= 1.25

	# Elevation melee bonus (slight uphill advantage)
	var dh: float = terrain.get_height(attacker.pos.x, attacker.pos.y) - terrain.get_height(defender.pos.x, defender.pos.y)
	if dh > 0.4:
		base_dmg *= (1.0 + clampf(dh * 0.05, 0.0, 0.15))

	# Fatigue melee penalty
	base_dmg *= SoldierSim.get_fatigue_melee_mult(attacker.stamina)

	# Mounted troops lose melee leverage inside dense forest woods
	if attacker.mounted:
		var atk_forest: float = terrain.get_forest_cover(attacker.pos.x, attacker.pos.y)
		if atk_forest >= 0.25:
			base_dmg *= lerpf(1.0, 0.78, atk_forest)

	var raw_dmg: float = base_dmg * dir_mult * rng.randf_range(0.9, 1.1)
	var ap: float = float(atk_sq.unit_def.get("armor_pierce", 0.2))

	var blocked: bool = _apply_damage(attacker, atk_sq, defender, def_sq, raw_dmg, ap, is_frontal, false, dir_mult)

	attacker.attack_lunge = 1.0
	attacker.attack_dir = (defender.pos - attacker.pos).normalized()
	attacker.stamina = maxf(0.0, attacker.stamina - 1.1)

	# Track flank/rear morale pressure
	if dot_front < -0.35:
		def_sq.rear_pressure = minf(2.0, def_sq.rear_pressure + 0.35)
		def_sq.shock_penalty = minf(42.0, def_sq.shock_penalty + 2.2)
	elif dot_front < 0.35:
		def_sq.flank_pressure = minf(2.0, def_sq.flank_pressure + 0.25)
		def_sq.shock_penalty = minf(42.0, def_sq.shock_penalty + 1.1)

	var mid_pos: Vector2 = attacker.pos.lerp(defender.pos, 0.65)
	_push_event(recent_melee_hits, {
		"pos": Vector3(mid_pos.x, terrain.get_height(mid_pos.x, mid_pos.y) + (1.3 if attacker.mounted else 1.0), mid_pos.y),
		"dir": attacker.attack_dir,
		"blocked": blocked,
		"heavy": dir_mult >= 1.5 or attacker.mounted,
		"team": attacker.team,
	})


func _try_fire_ranged(shooter: SoldierSim, sq: SquadSim, preferred_sq: SquadSim) -> bool:
	var base_range: float = float(sq.unit_def.get("attack_range", 36.0))
	var shooter_y: float = terrain.get_height(shooter.pos.x, shooter.pos.y)

	# Pick target squad (preferred if in range, including explicitly pursued routing squads)
	var target_sq: SquadSim = null
	var pref_valid: bool = preferred_sq != null and (
		preferred_sq.get_fighting_count() > 0
		or (sq.pursue_routing and preferred_sq.get_alive_count() > 0)
	)
	if pref_valid:
		var pref_c: Vector2 = preferred_sq.get_centroid()
		var pref_dh: float = shooter_y - terrain.get_height(pref_c.x, pref_c.y)
		var eff_range: float = base_range + clampf(pref_dh * 1.6, -4.0, 12.0)
		if shooter.pos.distance_to(pref_c) <= eff_range + 5.0:
			target_sq = preferred_sq

	if target_sq == null:
		var best_dist: float = INF
		for other in squads:
			if other.team == sq.team or other.get_fighting_count() <= 0:
				continue
			var c: Vector2 = other.get_centroid()
			var dh: float = shooter_y - terrain.get_height(c.x, c.y)
			var eff_range: float = base_range + clampf(dh * 1.6, -4.0, 12.0)
			var d: float = shooter.pos.distance_to(c)
			if d <= eff_range and d < best_dist:
				best_dist = d
				target_sq = other

	if target_sq == null:
		return false

	# Pick a random living soldier inside target_sq
	var living_targets: Array[SoldierSim] = []
	for ts in target_sq.soldiers:
		if ts.alive and not ts.exited_map:
			living_targets.append(ts)
	if living_targets.is_empty():
		return false

	var target: SoldierSim = living_targets[rng.randi_range(0, living_targets.size() - 1)]
	var target_y: float = terrain.get_height(target.pos.x, target.pos.y)

	# Face target (galloping horse archers keep smooth movement facing while loosing Parthian shots)
	var to_t: Vector2 = (target.pos - shooter.pos)
	var horiz_dist: float = to_t.length()
	if horiz_dist < 2.0:
		return false
	var aim_dir: Vector2 = to_t / horiz_dist
	var moving_shot: bool = shooter.vel.length() > 2.5
	if not moving_shot:
		shooter.facing = aim_dir

	var proj_speed: float = maxf(18.0, float(sq.unit_def.get("projectile_speed", 34.0)))
	var flight_t: float = clampf(horiz_dist / proj_speed, 0.15, 2.8)

	# Lead moving target + accuracy dispersion (slight obstruction in dense woods or while galloping)
	var accuracy: float = clampf(float(sq.unit_def.get("ranged_accuracy", 0.72)), 0.2, 0.98)
	var spread_rad: float = (1.0 - accuracy) * horiz_dist * 0.095
	if moving_shot:
		spread_rad *= 1.18
	if terrain.is_in_forest(shooter.pos.x, shooter.pos.y):
		spread_rad *= 1.18
	var aim_2d: Vector2 = target.pos + target.vel * (flight_t * 0.68) + Vector2(
		rng.randf_range(-spread_rad, spread_rad),
		rng.randf_range(-spread_rad, spread_rad)
	)
	var aim_y: float = terrain.get_height(aim_2d.x, aim_2d.y) + (1.45 if target.mounted else 1.05)

	var start_pos: Vector3 = Vector3(shooter.pos.x, shooter_y + (1.75 if shooter.mounted else 1.35), shooter.pos.y)
	var delta_x: float = aim_2d.x - start_pos.x
	var delta_z: float = aim_2d.y - start_pos.z
	var delta_y: float = aim_y - start_pos.y

	var vx: float = delta_x / flight_t
	var vz: float = delta_z / flight_t
	var vy: float = (delta_y + 0.5 * GRAVITY * flight_t * flight_t) / flight_t

	# High-ground ranged damage bonus: +15% per 3m elevation advantage, capped at +45% on dramatic ridges/battlements
	var dh_elev: float = shooter_y - target_y
	var elev_mult: float = 1.0
	if dh_elev > 0.3:
		elev_mult = 1.0 + clampf((dh_elev / 3.0) * 0.15, 0.0, 0.45)
	elif dh_elev < -1.5:
		elev_mult = 0.90

	var role_str: String = String(sq.unit_def.get("role", ""))
	var p: ProjectileSim = ProjectileSim.new()
	p.id = _next_projectile_id
	_next_projectile_id += 1
	p.pos = start_pos
	p.prev_pos = start_pos
	p.vel = Vector3(vx, vy, vz)
	p.team = sq.team
	p.source_squad_id = sq.id
	p.source_soldier_id = shooter.id
	p.damage = float(sq.unit_def.get("attack_damage", 20.0)) * elev_mult
	p.armor_pierce = float(sq.unit_def.get("armor_pierce", 0.4))
	p.launch_y = shooter_y
	p.kind = "arrow" if (role_str == "archer" or role_str == "horse_archer") else "bolt"

	projectiles.append(p)
	_push_event(recent_ranged_shots, {"pos": start_pos, "kind": p.kind})
	shooter.ammo = maxi(0, shooter.ammo - 1)
	shooter.stamina = maxf(0.0, shooter.stamina - 2.0)
	shooter.recent_fire_timer = 1.6
	shooter.attack_lunge = 0.45
	shooter.attack_dir = aim_dir
	return true


func _try_throw_weapon(thrower: SoldierSim, sq: SquadSim, preferred_sq: SquadSim) -> bool:
	var base_range: float = float(sq.unit_def.get("thrown_range", 18.0))
	var thrower_y: float = terrain.get_height(thrower.pos.x, thrower.pos.y)

	var target_sq: SquadSim = null
	var pref_valid: bool = preferred_sq != null and (
		preferred_sq.get_fighting_count() > 0
		or (sq.pursue_routing and preferred_sq.get_alive_count() > 0)
	)
	if pref_valid:
		var pref_c: Vector2 = preferred_sq.get_centroid()
		var pref_dh: float = thrower_y - terrain.get_height(pref_c.x, pref_c.y)
		var eff_range: float = base_range + clampf(pref_dh * 0.9, -2.5, 6.0)
		var d_pref: float = thrower.pos.distance_to(pref_c)
		if d_pref >= 4.2 and d_pref <= eff_range + 3.5:
			target_sq = preferred_sq

	if target_sq == null:
		var best_dist: float = INF
		for other in squads:
			if other.team == sq.team or other.get_fighting_count() <= 0:
				continue
			var c: Vector2 = other.get_centroid()
			var dh: float = thrower_y - terrain.get_height(c.x, c.y)
			var eff_range: float = base_range + clampf(dh * 0.9, -2.5, 6.0)
			var d: float = thrower.pos.distance_to(c)
			if d >= 4.2 and d <= eff_range and d < best_dist:
				best_dist = d
				target_sq = other

	if target_sq == null:
		return false

	var living_targets: Array[SoldierSim] = []
	for ts in target_sq.soldiers:
		if ts.alive and not ts.exited_map:
			living_targets.append(ts)
	if living_targets.is_empty():
		return false

	var target: SoldierSim = living_targets[rng.randi_range(0, living_targets.size() - 1)]
	var to_t: Vector2 = target.pos - thrower.pos
	var horiz_dist: float = to_t.length()
	var target_y: float = terrain.get_height(target.pos.x, target.pos.y)
	var max_allowed: float = base_range + clampf((thrower_y - target_y) * 0.9, -2.5, 6.0) + 3.0
	if horiz_dist < 4.2 or horiz_dist > max_allowed:
		return false

	var aim_dir: Vector2 = to_t / horiz_dist
	if thrower.vel.length() < 1.8:
		thrower.facing = aim_dir

	var weapon_kind: String = sq.get_thrown_weapon_kind()
	if weapon_kind != "throwing_axe" and weapon_kind != "javelin":
		weapon_kind = "javelin"
	var proj_speed: float = maxf(16.0, float(sq.unit_def.get("thrown_speed", 26.0)))
	var flight_t: float = clampf(horiz_dist / proj_speed, 0.14, 2.2)

	var accuracy: float = clampf(float(sq.unit_def.get("thrown_accuracy", 0.76)), 0.25, 0.96)
	var spread_rad: float = (1.0 - accuracy) * horiz_dist * 0.09
	if thrower.vel.length() > 1.8:
		spread_rad *= 1.14
	if terrain.is_in_forest(thrower.pos.x, thrower.pos.y):
		spread_rad *= 1.15
	var aim_2d: Vector2 = target.pos + target.vel * (flight_t * 0.62) + Vector2(
		rng.randf_range(-spread_rad, spread_rad),
		rng.randf_range(-spread_rad, spread_rad)
	)
	var aim_y: float = terrain.get_height(aim_2d.x, aim_2d.y) + (1.45 if target.mounted else 1.05)

	var start_pos: Vector3 = Vector3(thrower.pos.x, thrower_y + 1.42, thrower.pos.y)
	var vx: float = (aim_2d.x - start_pos.x) / flight_t
	var vz: float = (aim_2d.y - start_pos.z) / flight_t
	var vy: float = ((aim_y - start_pos.y) + 0.5 * GRAVITY * flight_t * flight_t) / flight_t

	var dh_elev: float = thrower_y - target_y
	var elev_mult: float = 1.0 + clampf((dh_elev / 3.0) * 0.12, 0.0, 0.30) if dh_elev > 0.3 else (0.92 if dh_elev < -1.5 else 1.0)

	var p: ProjectileSim = ProjectileSim.new()
	p.id = _next_projectile_id
	_next_projectile_id += 1
	p.pos = start_pos
	p.prev_pos = start_pos
	p.vel = Vector3(vx, vy, vz)
	p.team = sq.team
	p.source_squad_id = sq.id
	p.source_soldier_id = thrower.id
	p.damage = float(sq.unit_def.get("thrown_damage", 28.0)) * elev_mult
	p.armor_pierce = float(sq.unit_def.get("thrown_armor_pierce", 0.40))
	p.launch_y = thrower_y
	p.kind = weapon_kind
	if weapon_kind == "throwing_axe":
		# Heavy throwing axes punch through shields and spin end-over-end
		p.shield_pen = 0.22
		p.anti_cavalry_mult = 1.0
		p.spin_rate = 14.0
	else:
		# Desert javelins pierce shields and punish mounted charges
		p.shield_pen = 0.14
		p.anti_cavalry_mult = 1.32
		p.spin_rate = 0.0

	projectiles.append(p)
	_push_event(recent_ranged_shots, {"pos": start_pos, "kind": p.kind})
	thrower.thrown_ammo = maxi(0, thrower.thrown_ammo - 1)
	thrower.stamina = maxf(0.0, thrower.stamina - 2.2)
	thrower.recent_fire_timer = 1.1
	thrower.attack_lunge = 0.65
	thrower.attack_dir = aim_dir
	return true


func _step_projectiles(dt: float) -> void:
	var kept: Array[ProjectileSim] = []
	for p in projectiles:
		if not p.alive:
			continue
		if p.stuck:
			p.stuck_timer -= dt
			if p.stuck_timer > 0.0:
				kept.append(p)
			continue

		p.age += dt
		if p.age >= p.max_flight_time:
			p.alive = false
			continue

		p.prev_pos = p.pos
		p.vel.y -= GRAVITY * dt
		p.pos += p.vel * dt

		# Check ground elevation
		var ground_y: float = terrain.get_height(p.pos.x, p.pos.z)

		# Check soldier collision when bolt is in human/horse height band
		var height_above_ground: float = p.pos.y - ground_y
		var hit_soldier: SoldierSim = null
		if height_above_ground <= 2.45 and height_above_ground >= -0.2:
			hit_soldier = _check_projectile_hit(p)

		if hit_soldier != null:
			var def_sq: SquadSim = get_squad(hit_soldier.squad_id)
			var src_sq: SquadSim = get_squad(p.source_squad_id)
			var src_soldier: SoldierSim = soldier_by_id.get(p.source_soldier_id, null) as SoldierSim
			if def_sq != null:
				var incoming_2d: Vector2 = Vector2(-p.vel.x, -p.vel.z).normalized()
				# Forest canopy cover intercepts incoming bolts/arrows and softens glancing hits
				var def_forest_cov: float = terrain.get_forest_cover(hit_soldier.pos.x, hit_soldier.pos.y)
				if def_forest_cov >= 0.25 and rng.randf() < (0.35 * def_forest_cov):
					_push_event(recent_melee_hits, {
						"pos": p.pos,
						"dir": -incoming_2d,
						"blocked": true,
						"canopy_blocked": true,
						"heavy": false,
						"team": p.team,
					})
					p.alive = false
					continue

				var dot_front: float = hit_soldier.facing.dot(incoming_2d)
				var is_frontal: bool = dot_front >= 0.25
				var dir_mult: float = 1.0 if is_frontal else (1.35 if dot_front >= -0.35 else 1.6)
				var ranged_vuln: float = float(def_sq.formation_def.get("ranged_vuln_mult", 1.0))
				var raw_dmg: float = p.damage * dir_mult * ranged_vuln
				if hit_soldier.mounted and p.anti_cavalry_mult > 1.0:
					raw_dmg *= p.anti_cavalry_mult
				if def_forest_cov >= 0.25:
					raw_dmg *= lerpf(1.0, 0.82, def_forest_cov)
				# Siege rampart crenellations grant 45% incoming frontal ranged cover reduction
				if siege_layout != null and is_frontal and siege_layout.is_on_rampart(hit_soldier.pos):
					raw_dmg *= 0.55
				# Plunging fire + throwing-weapon shield penetration partially bypasses frontal shields
				var dh_plunge: float = p.launch_y - ground_y
				var plunge_shield_pen: float = clampf((dh_plunge - 3.0) / 10.0 * 0.14, 0.0, 0.14) if dh_plunge > 3.0 else 0.0
				var total_shield_pen: float = plunge_shield_pen + p.shield_pen
				var blocked: bool = _apply_damage(src_soldier, src_sq, hit_soldier, def_sq, raw_dmg, p.armor_pierce, is_frontal, true, dir_mult, total_shield_pen)
				if not blocked:
					var shock_add: float = 1.8 if p.kind == "throwing_axe" else (1.5 if p.kind == "javelin" else 1.2)
					def_sq.shock_penalty = minf(40.0, def_sq.shock_penalty + shock_add)
				_push_event(recent_melee_hits, {
					"pos": p.pos,
					"dir": -incoming_2d,
					"blocked": blocked,
					"heavy": not blocked and (p.armor_pierce >= 0.5 or p.kind == "throwing_axe" or p.kind == "javelin"),
					"team": p.team,
				})
			p.alive = false
			continue

		# Check ground impact
		if p.pos.y <= ground_y:
			p.pos.y = ground_y
			p.stuck = true
			p.stuck_timer = 4.0
			kept.append(p)
			continue

		kept.append(p)

	projectiles = kept


func _check_projectile_hit(p: ProjectileSim) -> SoldierSim:
	var cell: Vector2i = _pos_to_cell(Vector2(p.pos.x, p.pos.z))
	var p2d: Vector2 = Vector2(p.pos.x, p.pos.z)
	for dx in range(-1, 2):
		for dz in range(-1, 2):
			var key: Vector2i = Vector2i(cell.x + dx, cell.y + dz)
			if not _spatial_grid.has(key):
				continue
			var bucket: Array = _spatial_grid[key] as Array
			for s_var in bucket:
				var s: SoldierSim = s_var as SoldierSim
				if s.team == p.team or not s.alive or s.exited_map:
					continue
				var hit_r: float = 0.85 if s.mounted else 0.58
				if s.pos.distance_squared_to(p2d) <= hit_r * hit_r:
					return s
	return null


func _apply_damage(
	attacker: SoldierSim,
	atk_sq: SquadSim,
	defender: SoldierSim,
	def_sq: SquadSim,
	raw_damage: float,
	armor_pierce: float,
	is_frontal: bool,
	is_ranged: bool,
	_dir_mult: float,
	plunge_shield_pen: float = 0.0
) -> bool:
	if not defender.alive:
		return false

	var def_unit: Dictionary = def_sq.unit_def
	var form_def_mult: float = float(def_sq.formation_def.get("defense_mult", 1.0))
	if def_sq.hold_buff_timer > 0.0:
		form_def_mult *= 1.25

	# Frontal Shield Block check
	var shield_block: float = float(def_unit.get("shield_block_front", 0.0))
	if is_frontal and shield_block > 0.01:
		var effective_block: float = clampf(shield_block * (0.85 + 0.25 * form_def_mult) - plunge_shield_pen, 0.0, 0.85)
		if is_ranged:
			if rng.randf() < effective_block:
				defender.hit_flash = 0.35
				return true
		else:
			# Melee frontal shield mitigates portion of blow & occasionally parries cleanly
			if rng.randf() < effective_block * 0.45:
				defender.hit_flash = 0.35
				return true
			raw_damage *= (1.0 - effective_block * 0.38)

	# Armor + Armor Pierce calculation
	var armor: float = float(def_unit.get("armor", 20.0)) * clampf(form_def_mult, 0.8, 1.45)
	var eff_armor: float = armor * (1.0 - clampf(armor_pierce, 0.0, 0.92))
	var armor_factor: float = 100.0 / (100.0 + eff_armor * 1.85)
	var final_dmg: float = maxf(2.0, raw_damage * armor_factor)

	defender.hp -= final_dmg
	defender.hit_flash = 1.0

	if defender.hp <= 0.0:
		defender.hp = 0.0
		defender.alive = false
		defender.death_time = 0.0
		defender.vel = Vector2.ZERO
		def_sq.recent_casualties += 1.0
		def_sq.shock_penalty = minf(48.0, def_sq.shock_penalty + (4.0 if defender.is_commander else 1.5))
		if attacker != null:
			attacker.kills += 1

	return false


func _step_morale(dt: float) -> void:
	# Locate living commanders per team
	var cmd_alive: Dictionary = {0: false, 1: false}
	var cmd_pos: Dictionary = {0: Vector2.ZERO, 1: Vector2.ZERO}
	var siege_t0_fighting: int = 0
	var siege_t0_can_assault: bool = false
	var siege_t1_fighting: int = 0
	for sq in squads:
		if sq.is_commander_squad and sq.has_living_commander():
			cmd_alive[sq.team] = true
			cmd_pos[sq.team] = sq.get_commander_position()
		if siege_layout != null and sq.get_fighting_count() > 0:
			if sq.team == 0:
				siege_t0_fighting += 1
				var c0: Vector2 = sq.get_centroid()
				if not sq.is_mounted() or sq.has_ammo() or sq.has_thrown_ammo() or siege_layout.is_inside_courtyard(c0) or siege_layout.is_on_rampart(c0):
					siege_t0_can_assault = true
			elif sq.team == 1:
				siege_t1_fighting += 1
	var siege_assault_exhausted: bool = (
		siege_layout != null
		and elapsed_time > 10.0
		and siege_t0_fighting > 0
		and siege_t1_fighting > 0
		and not siege_t0_can_assault
	)

	for sq in squads:
		if sq.get_alive_count() <= 0:
			continue

		var base_morale: float = float(sq.unit_def.get("morale_base", 75.0))
		if sq.is_commander_squad:
			base_morale += 10.0

		var alive_ratio: float = float(sq.get_alive_count()) / float(maxi(1, sq.initial_count))
		var has_cmd_alive: bool = bool(cmd_alive.get(sq.team, false))
		var in_cmd_aura: bool = has_cmd_alive and sq.get_centroid().distance_to(cmd_pos[sq.team] as Vector2) <= COMMANDER_AURA_RADIUS
		var team_cmd_dead: bool = bool(_team_has_commander_setup.get(sq.team, false)) and not has_cmd_alive

		if sq.order == SquadSim.Order.ROUTING:
			_step_routing_morale(sq, dt, base_morale, alive_ratio, in_cmd_aura, team_cmd_dead)
			continue

		if siege_assault_exhausted and sq.team == 0:
			# Mounted-only attackers with 0 ammo cannot breach sealed castle walls: collapse morale cleanly instead of soft-locking
			sq.morale = maxf(0.0, sq.morale - dt * 16.0)
			if sq.morale <= 12.0:
				sq.order = SquadSim.Order.ROUTING
				sq.clear_order_queue()
				sq.rout_triggered = true
				sq.rout_count += 1
				sq.rout_elapsed = 0.0
				sq.pursue_routing = false
				sq.shattered = true
				for s in sq.soldiers:
					if s.alive:
						s.routing = true
			continue

		var target_m: float = base_morale
		target_m -= (1.0 - alive_ratio) * 60.0
		target_m -= sq.recent_casualties * 5.2
		target_m -= sq.shock_penalty
		target_m -= sq.flank_pressure * 12.0 + sq.rear_pressure * 22.0
		target_m -= SoldierSim.get_fatigue_morale_penalty(sq.cached_avg_stamina)

		# Nearby friendly routing panic (capped to avoid instant chain-rout on fresh elites)
		var near_routs: int = 0
		for other in squads:
			if other.id != sq.id and other.team == sq.team and other.order == SquadSim.Order.ROUTING and other.get_alive_count() > 0:
				if sq.get_centroid().distance_to(other.get_centroid()) < 22.0:
					near_routs += 1
		target_m -= float(mini(2, near_routs)) * 9.0

		if in_cmd_aura:
			target_m += COMMANDER_AURA_BONUS
		elif team_cmd_dead:
			target_m -= 12.0
		if sq.hold_buff_timer > 0.0:
			target_m += 24.0
		if sq.charge_buff_timer > 0.0:
			target_m += 10.0

		target_m = clampf(target_m, 0.0, 100.0)

		var rate: float = 0.85 if target_m < sq.morale else 0.55
		sq.morale = lerpf(sq.morale, target_m, minf(1.0, dt * rate))

		# Trigger ROUTING when morale breaks!
		if sq.morale <= 12.0:
			sq.order = SquadSim.Order.ROUTING
			sq.clear_order_queue()
			sq.rout_triggered = true
			sq.rout_count += 1
			sq.rout_elapsed = 0.0
			sq.pursue_routing = false
			sq.shattered = (sq.rout_count >= 2 or alive_ratio < 0.25 or sq.get_alive_count() < 3)
			for s in sq.soldiers:
				if s.alive:
					s.routing = true
			var rc: Vector2 = sq.get_centroid()
			_push_event(recent_rout_events, {
				"pos": Vector3(rc.x, terrain.get_height(rc.x, rc.y) + 0.2, rc.y),
				"team": sq.team,
				"shattered": sq.shattered,
			})


func _step_routing_morale(
	sq: SquadSim,
	dt: float,
	base_morale: float,
	alive_ratio: float,
	in_cmd_aura: bool,
	team_cmd_dead: bool
) -> void:
	sq.rout_elapsed += dt
	if not sq.shattered and (alive_ratio < 0.25 or sq.get_alive_count() < 3):
		sq.shattered = true
	if sq.shattered:
		sq.morale = maxf(0.0, sq.morale - dt * 6.0)
		return

	var baseline_resolve: float = base_morale - (1.0 - alive_ratio) * 60.0
	if in_cmd_aura:
		baseline_resolve += COMMANDER_AURA_BONUS
	elif team_cmd_dead:
		baseline_resolve -= 12.0
	if sq.hold_buff_timer > 0.0:
		baseline_resolve += 24.0

	if _find_nearest_enemy_soldier(sq.get_centroid(), sq.team, 14.0) != null:
		sq.morale = maxf(0.0, sq.morale - dt * 3.5)
		return
	if baseline_resolve < 16.0:
		sq.morale = maxf(0.0, sq.morale - dt * 2.5)
		return

	var rec_rate: float = 5.5
	if in_cmd_aura:
		rec_rate += 7.5
	if alive_ratio >= 0.55:
		rec_rate += 2.5
	if base_morale >= 78.0:
		rec_rate += 2.0
	if sq.hold_buff_timer > 0.0:
		rec_rate += 8.0
	if sq.cached_avg_stamina < 25.0:
		rec_rate *= 0.65
	if team_cmd_dead:
		rec_rate *= 0.65
	sq.morale = minf(65.0, sq.morale + dt * rec_rate)

	var min_rout_t: float = 1.2 if sq.hold_buff_timer > 0.0 else 3.2
	if sq.rout_elapsed >= min_rout_t and sq.morale >= 34.0:
		_rally_squad(sq)


func _rally_squad(sq: SquadSim) -> void:
	sq.order = SquadSim.Order.HOLD
	sq.rally_count += 1
	sq.rout_elapsed = 0.0
	sq.morale = maxf(sq.morale, 42.0)
	sq.shock_penalty *= 0.25
	sq.flank_pressure = 0.0
	sq.rear_pressure = 0.0
	sq.recent_casualties *= 0.35
	for s in sq.soldiers:
		if s.alive and not s.exited_map:
			s.routing = false
			s.stamina = minf(100.0, s.stamina + 12.0)
	var c: Vector2 = sq.get_centroid()
	sq.target_pos = terrain.clamp_position(c, 5.0)
	var nearest_e_sq: SquadSim = _find_nearest_enemy_squad(sq)
	if nearest_e_sq != null:
		var to_e: Vector2 = nearest_e_sq.get_centroid() - c
		if to_e.length_squared() > 0.01:
			sq.target_facing = to_e.normalized()
	sq.assign_slots_to_soldiers()
	_push_event(recent_rally_events, {
		"squad_id": sq.id,
		"team": sq.team,
		"unit_id": sq.unit_id,
		"name_zh": String(sq.unit_def.get("name_zh", sq.unit_id)),
		"pos": Vector3(c.x, terrain.get_height(c.x, c.y) + 0.2, c.y),
		"alive_count": sq.get_alive_count(),
	})


func _step_siege_systems(dt: float) -> void:
	if siege_layout == null:
		return

	# Step all 4 Assault Ladders
	for eng in siege_engines:
		eng.hit_flash = maxf(0.0, eng.hit_flash - dt * 4.5)
		if not eng.alive:
			eng.crew_count = 0
			continue
		if eng.kind == SiegeEngineSim.Kind.LADDER:
			_step_ladder_engine(eng, dt)

	# Sync live raised ladder access corridors into SiegeLayout
	siege_layout.sync_engine_access(siege_engines)


func _step_ladder_engine(eng: SiegeEngineSim, dt: float) -> void:
	var raise_r2: float = 5.5 * 5.5
	var guard_r2: float = 5.0 * 5.0
	var def_r2: float = 3.8 * 3.8
	var top_pos: Vector2 = Vector2(eng.pos.x, -16.0)
	var att_raise: int = 0
	var att_guard: int = 0
	var def_top: int = 0

	for s in all_soldiers:
		if not s.alive or s.exited_map or s.routing or s.mounted or s.stun_timer > 0.0:
			continue
		if s.team == 0:
			var d2_att: float = s.pos.distance_squared_to(eng.pos)
			if d2_att <= raise_r2:
				att_raise += 1
			if d2_att <= guard_r2:
				att_guard += 1
		elif s.team == 1:
			if s.pos.distance_squared_to(top_pos) <= def_r2 and siege_layout.is_on_rampart(s.pos):
				def_top += 1

	eng.crew_count = att_raise

	if eng.raised_progress < 1.0:
		if att_raise >= 1:
			eng.raised_progress = minf(1.0, eng.raised_progress + dt / 2.4)
			if eng.raised_progress >= 1.0:
				eng.docked = true
				var lad_world: Vector3 = Vector3(eng.pos.x, siege_layout.wall_top_y, siege_layout.wall_front_z)
				_push_event(recent_siege_events, {
					"type": "ladder_raised",
					"engine_id": eng.id,
					"name_zh": eng.name_zh,
					"pos": lad_world,
					"team": eng.team,
				})
				if eng.assigned_squad_id > 0:
					var asq: SquadSim = get_squad(eng.assigned_squad_id)
					if asq != null and asq.get_fighting_count() > 0 and (asq.order == SquadSim.Order.MOVE or asq.order == SquadSim.Order.HOLD):
						if asq.target_pos.distance_to(eng.pos) <= 9.0:
							asq.issue_move(Vector2(eng.pos.x, siege_layout.wall_center_z), Vector2(0.0, -1.0))
	else:
		# Defenders push ladder back down if zero attackers are within 5.0m AND >=2 defenders stand near top (<3.8m)
		if att_guard == 0 and def_top >= 2:
			eng.raised_progress = 0.0
			eng.docked = false
			var lad_world: Vector3 = Vector3(eng.pos.x, siege_layout.wall_top_y, siege_layout.wall_front_z)
			_push_event(recent_siege_events, {
				"type": "ladder_pushed",
				"engine_id": eng.id,
				"name_zh": eng.name_zh,
				"pos": lad_world,
				"team": 1,
			})


func _step_siege_capture(dt: float) -> void:
	if siege_layout == null:
		return
	var r2: float = siege_layout.capture_radius * siege_layout.capture_radius
	var flag_p: Vector2 = siege_layout.flag_pos
	var att_n: int = 0
	var def_n: int = 0
	for s in all_soldiers:
		if not s.alive or s.exited_map or s.routing:
			continue
		if s.pos.distance_squared_to(flag_p) <= r2:
			if s.team == 0:
				att_n += 1
			elif s.team == 1:
				def_n += 1

	siege_layout.capture_attacker_count = att_n
	siege_layout.capture_defender_count = def_n
	siege_layout.capture_contested = (att_n > 0 and def_n > 0)

	if att_n > 0 and att_n > def_n:
		var adv: float = float(att_n - def_n) / float(maxi(1, att_n + def_n))
		var rate: float = (1.0 / 12.0) * (1.0 if def_n == 0 else clampf(adv * 1.25, 0.25, 1.0))
		siege_layout.capture_progress = minf(1.0, siege_layout.capture_progress + dt * rate)
	elif def_n > att_n and siege_layout.capture_progress > 0.0:
		siege_layout.capture_progress = maxf(0.0, siege_layout.capture_progress - dt * (1.0 / 16.0))


func _check_battle_end() -> void:
	if siege_layout != null and siege_layout.capture_progress >= 1.0:
		battle_over = true
		winner_team = 0
		return
	var t0_fighting: int = get_team_fighting_count(0)
	var t1_fighting: int = get_team_fighting_count(1)
	if t0_fighting <= 0 and t1_fighting <= 0:
		battle_over = true
		winner_team = -1
	elif t1_fighting <= 0:
		battle_over = true
		winner_team = 0
	elif t0_fighting <= 0:
		battle_over = true
		winner_team = 1


func _update_post_battle_timers(dt: float) -> void:
	for s in all_soldiers:
		if not s.alive:
			s.death_time += dt
		s.hit_flash = maxf(0.0, s.hit_flash - dt * 4.0)
	_step_projectiles(dt)


func _rebuild_spatial_grid() -> void:
	_spatial_grid.clear()
	for s in all_soldiers:
		if not s.alive or s.exited_map:
			continue
		var cell: Vector2i = _pos_to_cell(s.pos)
		if not _spatial_grid.has(cell):
			_spatial_grid[cell] = []
		var bucket: Array = _spatial_grid[cell] as Array
		bucket.append(s)


func _pos_to_cell(p: Vector2) -> Vector2i:
	return Vector2i(int(floor(p.x / CELL_SIZE)), int(floor(p.y / CELL_SIZE)))


func _compute_separation(s: SoldierSim) -> Vector2:
	var push: Vector2 = Vector2.ZERO
	var cell: Vector2i = _pos_to_cell(s.pos)
	var r_self: float = s.get_radius()
	for dx in range(-1, 2):
		for dz in range(-1, 2):
			var key: Vector2i = Vector2i(cell.x + dx, cell.y + dz)
			if not _spatial_grid.has(key):
				continue
			var bucket: Array = _spatial_grid[key] as Array
			for o_var in bucket:
				var o: SoldierSim = o_var as SoldierSim
				if o.id == s.id or not o.alive or o.exited_map:
					continue
				var diff: Vector2 = s.pos - o.pos
				var dist2: float = diff.length_squared()
				var min_d: float = r_self + o.get_radius()
				if dist2 < min_d * min_d:
					var dist: float = sqrt(maxf(0.0001, dist2))
					var strength: float = (min_d - dist) / min_d
					var weight: float = 3.2 if o.team == s.team else 2.2
					push += (diff / dist) * (strength * weight)
	return push


func _find_nearest_enemy_soldier(pos: Vector2, my_team: int, max_radius: float, pursue_squad_id: int = -1) -> SoldierSim:
	var best: SoldierSim = null
	var best_d2: float = max_radius * max_radius
	var cell: Vector2i = _pos_to_cell(pos)
	var cell_range: int = int(ceil(max_radius / CELL_SIZE))
	var check_siege_wall: bool = (siege_layout != null)
	var my_h: float = terrain.get_height(pos.x, pos.y) if check_siege_wall else 0.0
	for dx in range(-cell_range, cell_range + 1):
		for dz in range(-cell_range, cell_range + 1):
			var key: Vector2i = Vector2i(cell.x + dx, cell.y + dz)
			if not _spatial_grid.has(key):
				continue
			var bucket: Array = _spatial_grid[key] as Array
			for o_var in bucket:
				var o: SoldierSim = o_var as SoldierSim
				if o.team == my_team or not o.alive or o.exited_map:
					continue
				if o.routing and o.squad_id != pursue_squad_id:
					continue
				var d2: float = pos.distance_squared_to(o.pos)
				if d2 >= best_d2:
					continue
				if check_siege_wall:
					# Prevent melee locking across a 5m vertical stone wall
					if absf(my_h - terrain.get_height(o.pos.x, o.pos.y)) > 2.6:
						continue
				best_d2 = d2
				best = o
	return best


func _find_nearest_enemy_squad(sq: SquadSim) -> SquadSim:
	var best: SquadSim = null
	var best_d2: float = INF
	var origin: Vector2 = sq.get_centroid()
	for other in squads:
		if other.team == sq.team or other.get_fighting_count() <= 0:
			continue
		var d2: float = origin.distance_squared_to(other.get_centroid())
		if d2 < best_d2:
			best_d2 = d2
			best = other
	return best


func _get_directional_multiplier(dot_front: float) -> float:
	if dot_front >= 0.35:
		return 1.0
	elif dot_front >= -0.35:
		return 1.5
	else:
		return 2.1


func _default_formation_for_unit(unit_def: Dictionary) -> String:
	if bool(unit_def.get("mounted", false)):
		return "loose" if int(unit_def.get("ammo", 0)) > 0 else "wedge"
	if int(unit_def.get("ammo", 0)) > 0:
		return "loose"
	if float(unit_def.get("shield_block_front", 0.0)) >= 0.45:
		return "shield_wall"
	return "line"


func _push_event(queue: Array[Dictionary], payload: Dictionary) -> void:
	if queue.size() >= MAX_VISUAL_EVENTS:
		queue.remove_at(0)
	queue.append(payload)
