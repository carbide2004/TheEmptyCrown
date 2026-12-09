class_name BattleWorld
extends RefCounted
## Pure headless-safe tactical battle simulation world for Calardia.
## Zero dependencies on Godot visual/UI/Audio nodes.

const COMMANDER_AURA_RADIUS: float = 22.0
const COMMANDER_AURA_BONUS: float = 12.0
const GARRISON_RESOLVE_BONUS: float = 25.0
const LADDER_CLIMB_SPEED_MULT: float = 0.32 # one man at a time: an assault column strings out on the rungs
const HOLD_SKILL_COOLDOWN: float = 28.0
const HOLD_SKILL_DURATION: float = 10.0
const CHARGE_SKILL_COOLDOWN: float = 30.0
const CHARGE_SKILL_DURATION: float = 8.0
const MAX_VISUAL_EVENTS: int = 128
## Bannerlord-style withdrawal rule: a team may only leave the field while it is not in contact.
const WITHDRAW_ENEMY_CLEAR_RADIUS: float = 18.0

var registry: DataRegistry
var terrain: TerrainHeightField
var setup: BattleSetup
var scene_params: BattleSceneParams = null
var siege_layout: SiegeLayout = null
var village_layout: VillageLayout = null
var spatial_grid: SpatialHashGrid = SpatialHashGrid.new()
var _combat: CombatResolver = CombatResolver.new()

var squads: Array[SquadSim] = []
var squad_by_id: Dictionary = {} # int -> SquadSim
var all_soldiers: Array[SoldierSim] = []
var soldier_by_id: Dictionary = {} # int -> SoldierSim
var projectiles: Array[ProjectileSim] = []
var siege_engines: Array[SiegeEngineSim] = []

var ai_controllers: Dictionary = {} # team_id -> BattleAI
var allied_ai: BattleAI = null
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
var recent_reinforcement_events: Array[Dictionary] = []

var _next_projectile_id: int = 1
var _slot_recalc_timer: float = 0.0
var _step_parity: bool = false
var _tick_counter: int = 0
var _team_has_commander_setup: Dictionary = {0: false, 1: false}
var _next_squad_id: int = 1
var _next_soldier_id: int = 1
## Real-time reinforcement wave queue copied from setup.reinforcement_waves
var _pending_waves: Dictionary = {0: [], 1: []}
var _initial_field_total: int = 0
var _initial_team_counts: Dictionary = {0: 0, 1: 0}
var _team_spawn_z_bounds: Dictionary = {0: Vector2(10.0, 58.0), 1: Vector2(-58.0, -10.0)}
var _wave_cooldown: Dictionary = {0: 4.0, 1: 4.0}
var _query_buf: Array[SoldierSim] = []
var _grid_fresh_in_step: bool = false
## Flat cached forest zone arrays for zero-Dictionary per-soldier cover checks
var _forest_count: int = 0
var _forest_cx: PackedFloat32Array = PackedFloat32Array()
var _forest_cz: PackedFloat32Array = PackedFloat32Array()
var _forest_r: PackedFloat32Array = PackedFloat32Array()
var _forest_r2: PackedFloat32Array = PackedFloat32Array()
var _forest_dens: PackedFloat32Array = PackedFloat32Array()
var _forest_min_x: float = INF
var _forest_max_x: float = -INF
var _forest_min_z: float = INF
var _forest_max_z: float = -INF
## When true the battle never ends on its own (scripted scenarios that bring enemies in stages).
var hold_battle_end: bool = false
## Optional per-team campaign skill/perk tactical modifiers (empty in skirmish/balance tests).
var team_modifiers: Dictionary = {}
## Per-team grace timer while fighting count == 0 but rallyable routing squads remain (P1-10).
var _rally_grace_timers: Dictionary = {0: 0.0, 1: 0.0}
## Empty-fort siege surrender timers when all defenders are eliminated in a wall-stage town (P1-12).
var _empty_fort_idle_timer: float = 0.0
var _empty_fort_total_timer: float = 0.0
var _empty_fort_capture_pending: bool = false
var _empty_fort_prev_progress: float = 0.0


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
	else:
		scene_params = BattleSceneParams.create_field_default(setup.terrain_seed)

	terrain = TerrainHeightField.new(scene_params.seed, scene_params)
	siege_layout = terrain.siege_layout
	village_layout = terrain.village_layout
	rng = RandomNumberGenerator.new()
	rng.seed = scene_params.seed * 31 + 17

	squads.clear()
	squad_by_id.clear()
	all_soldiers.clear()
	soldier_by_id.clear()
	projectiles.clear()
	siege_engines.clear()
	ai_controllers.clear()
	allied_ai = null
	recent_melee_hits.clear()
	recent_ranged_shots.clear()
	recent_charge_impacts.clear()
	recent_skill_events.clear()
	recent_siege_events.clear()
	recent_rally_events.clear()
	recent_rout_events.clear()
	recent_reinforcement_events.clear()

	elapsed_time = 0.0
	battle_over = false
	winner_team = -1
	_next_projectile_id = 1
	_slot_recalc_timer = 0.0
	_step_parity = false
	_tick_counter = 0

	skill_cooldowns = {
		0: {"hold": 0.0, "charge": 0.0},
		1: {"hold": 0.0, "charge": 0.0},
	}
	_team_has_commander_setup = {0: false, 1: false}
	_pending_waves = {0: [], 1: []}
	_wave_cooldown = {0: 4.0, 1: 4.0}
	_query_buf.clear()
	_grid_fresh_in_step = false
	if setup != null and setup.reinforcement_waves is Dictionary:
		for team_k: int in [0, 1]:
			var raw_waves: Array = setup.reinforcement_waves.get(team_k, []) as Array
			var copied_waves: Array = []
			for w_var in raw_waves:
				if w_var is Array:
					var w_copy: Array[Dictionary] = []
					for sp_var in w_var as Array:
						if sp_var is Dictionary:
							w_copy.append((sp_var as Dictionary).duplicate(true))
					if not w_copy.is_empty():
						copied_waves.append(w_copy)
			_pending_waves[team_k] = copied_waves

	_next_squad_id = 1
	_next_soldier_id = 1
	hold_battle_end = false
	team_modifiers = setup.team_modifiers.duplicate(true) if setup != null else {}
	_rally_grace_timers = {0: 0.0, 1: 0.0}
	_empty_fort_idle_timer = 0.0
	_empty_fort_total_timer = 0.0
	_empty_fort_capture_pending = false
	_empty_fort_prev_progress = 0.0

	for spec in setup.squads:
		spawn_squad(spec)

	_initial_team_counts = {
		0: get_team_initial_count(0),
		1: get_team_initial_count(1),
	}
	_initial_field_total = int(_initial_team_counts[0]) + int(_initial_team_counts[1])
	_init_team_spawn_z_bounds()
	_sync_forest_cache()

	if siege_layout != null:
		siege_engines = siege_layout.create_default_engines()
		siege_layout.sync_engine_access(siege_engines)

	if scene_params != null and scene_params.team0_ai_tier > 0:
		ai_controllers[0] = BattleAI.new(0, scene_params.team0_ai_tier, registry)
	if enable_ai_team_1:
		var t1_tier: int = clampi(scene_params.team1_ai_tier, 1, 5) if scene_params != null else 3
		ai_controllers[1] = BattleAI.new(1, t1_tier, registry)

	var has_allied_t0: bool = false
	for sq_chk in squads:
		if sq_chk.team == 0 and sq_chk.is_allied_ai:
			has_allied_t0 = true
			break
	if has_allied_t0:
		allied_ai = BattleAI.new(0, 3, registry)
		allied_ai.allied_only = true

	spatial_grid.rebuild(all_soldiers)
	return true


## Creates a squad from a BattleSetup-style spec ({team, unit_id, count, start_pos, facing,
## is_commander, formation_id, ...}) and adds it to the world. Used for the initial roster and
## for mid-battle arrivals (reinforcements, scripted tutorial stages). Returns null on bad unit id.
func spawn_squad(spec: Dictionary) -> SquadSim:
	var team: int = int(spec.get("team", 0))
	var unit_id: String = String(spec.get("unit_id", ""))
	var udef_override: Dictionary = spec.get("unit_def_override", {}) as Dictionary
	var unit_def: Dictionary = udef_override if not udef_override.is_empty() else registry.get_unit(unit_id)
	if unit_def.is_empty():
		push_error("BattleWorld: Unknown unit_id '%s' in squad spec." % unit_id)
		return null

	var is_hero_spec: bool = bool(spec.get("is_hero", false)) or not String(spec.get("hero_id", "")).is_empty()
	var is_ally_spec: bool = bool(spec.get("is_allied_ai", false))
	var apply_tmod: bool = (
		not is_hero_spec
		and not is_ally_spec
		and team_modifiers.has(team)
		and team_modifiers[team] is Dictionary
		and not (team_modifiers[team] as Dictionary).is_empty()
	)
	var tmod: Dictionary = (team_modifiers[team] as Dictionary) if apply_tmod else {}
	if apply_tmod:
		unit_def = _apply_team_modifiers_to_unit_def(unit_def, tmod, siege_layout != null)

	var count: int = int(spec.get("count", int(unit_def.get("default_squad_size", 16))))
	var resolved_comp: Array[Dictionary] = []
	if not is_hero_spec and spec.has("composition") and spec["composition"] is Array:
		var comp_total: int = 0
		var best_uid: String = ""
		var best_udef: Dictionary = {}
		var best_cnt: int = -1
		var best_tier: int = -1
		for raw_mc in spec["composition"] as Array:
			if not (raw_mc is Dictionary):
				continue
			var m_uid: String = String((raw_mc as Dictionary).get("unit_id", ""))
			var m_cnt: int = int((raw_mc as Dictionary).get("count", 0))
			if m_uid.is_empty() or m_cnt <= 0:
				continue
			var m_def: Dictionary = registry.get_unit(m_uid)
			if m_def.is_empty():
				continue
			if apply_tmod:
				m_def = _apply_team_modifiers_to_unit_def(m_def, tmod, siege_layout != null)
			resolved_comp.append({"unit_id": m_uid, "count": m_cnt, "unit_def": m_def})
			comp_total += m_cnt
			var m_tier: int = int(m_def.get("tier", 1))
			if m_cnt > best_cnt or (m_cnt == best_cnt and m_tier > best_tier):
				best_cnt = m_cnt
				best_tier = m_tier
				best_uid = m_uid
				best_udef = m_def
		if resolved_comp.size() >= 2 and comp_total > 0:
			count = comp_total
			if not best_uid.is_empty() and not best_udef.is_empty():
				unit_id = best_uid
				unit_def = best_udef
		else:
			resolved_comp.clear()
	var start_pos: Vector2 = terrain.clamp_position(spec.get("start_pos", Vector2.ZERO) as Vector2, 5.0)
	var facing: Vector2 = spec.get("facing", Vector2(0.0, -1.0 if team == 0 else 1.0)) as Vector2
	var is_cmd: bool = bool(spec.get("is_commander", false))
	if is_cmd:
		_team_has_commander_setup[team] = true

	var form_id: String = String(spec.get("formation_id", ""))
	if form_id.is_empty():
		form_id = DataRegistry.default_formation_for(unit_def)
	var form_def: Dictionary = registry.get_formation(form_id)

	var spec_hero_id: String = String(spec.get("hero_id", ""))
	var spec_is_hero: bool = bool(spec.get("is_hero", false)) or not spec_hero_id.is_empty()
	if spec_is_hero:
		var hero_udef: Dictionary = unit_def.duplicate(true)
		hero_udef["is_hero"] = true
		if not spec_hero_id.is_empty():
			hero_udef["hero_id"] = spec_hero_id
		unit_def = hero_udef

	var sq: SquadSim = SquadSim.new()
	sq.bind_reachability(terrain, siege_layout)
	sq.start_hp_ratio = float(spec.get("start_hp_ratio", 1.0))
	_next_soldier_id = sq.setup(
		_next_squad_id,
		team,
		unit_id,
		unit_def,
		form_id,
		form_def,
		count,
		start_pos,
		facing,
		is_cmd,
		_next_soldier_id,
		rng,
		resolved_comp
	)
	sq.is_allied_ai = is_ally_spec
	sq.owner_party_id = String(spec.get("owner_party_id", ""))
	_next_squad_id += 1

	squads.append(sq)
	squad_by_id[sq.id] = sq
	for s in sq.soldiers:
		if siege_layout != null:
			s.pos = siege_layout.resolve_movement(start_pos, terrain.clamp_position(s.pos, 2.5), s.mounted)
			s.target_slot = s.pos
		elif village_layout != null:
			s.pos = village_layout.resolve_movement(start_pos, terrain.clamp_position(s.pos, 2.5))
			s.target_slot = s.pos
		all_soldiers.append(s)
		soldier_by_id[s.id] = s
	if siege_layout != null or village_layout != null:
		sq.refresh_cache()
	if sq.team == 0 and sq.is_allied_ai and allied_ai == null:
		allied_ai = BattleAI.new(0, 3, registry)
		allied_ai.allied_only = true
	spatial_grid.rebuild(all_soldiers)
	return sq


func allocate_projectile_id() -> int:
	var pid: int = _next_projectile_id
	_next_projectile_id += 1
	return pid


func push_event(queue: Array[Dictionary], payload: Dictionary) -> void:
	if queue.size() >= MAX_VISUAL_EVENTS:
		queue.remove_at(0)
	queue.append(payload)


func enable_ai_for_team(team: int, enabled: bool = true, difficulty_tier: int = 3) -> void:
	if enabled:
		ai_controllers[team] = BattleAI.new(team, clampi(difficulty_tier, 1, 5), registry)
	else:
		ai_controllers.erase(team)


func get_ai_difficulty(team: int) -> int:
	if ai_controllers.has(team):
		var ai: BattleAI = ai_controllers[team] as BattleAI
		return ai.difficulty_tier
	return 0


func get_ai_difficulty_label(team: int) -> String:
	if ai_controllers.has(team):
		var ai: BattleAI = ai_controllers[team] as BattleAI
		return ai.get_difficulty_name_zh()
	return "玩家"


func clear_visual_events() -> void:
	recent_melee_hits.clear()
	recent_ranged_shots.clear()
	recent_charge_impacts.clear()
	recent_skill_events.clear()
	recent_siege_events.clear()
	recent_rally_events.clear()
	recent_rout_events.clear()
	recent_reinforcement_events.clear()


func has_pending_reinforcements(team: int) -> bool:
	var waves: Array = _pending_waves.get(team, []) as Array
	return not waves.is_empty()


func get_pending_wave_count(team: int) -> int:
	var waves: Array = _pending_waves.get(team, []) as Array
	return waves.size()


func get_pending_reinforcement_count(team: int) -> int:
	var waves: Array = _pending_waves.get(team, []) as Array
	var total: int = 0
	for w_var in waves:
		if not (w_var is Array):
			continue
		for sp_var in w_var as Array:
			if not (sp_var is Dictionary):
				continue
			var sp: Dictionary = sp_var as Dictionary
			var is_h: bool = bool(sp.get("is_hero", false)) or not String(sp.get("hero_id", "")).is_empty()
			if is_h:
				total += 1
			elif sp.has("composition") and sp["composition"] is Array and (sp["composition"] as Array).size() >= 2:
				for mc_var in sp["composition"] as Array:
					if mc_var is Dictionary:
						total += maxi(0, int((mc_var as Dictionary).get("count", 0)))
			else:
				total += maxi(0, int(sp.get("count", 0)))
	return total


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
	if sq.team != eng.team or not sq.has_fighting_infantry():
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
		sq.pending_ladder_engine_id = eng.id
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

	# Require at least one living fighting squad (or, for Rally Horn "hold", a rallyable routing squad)
	var any_alive: bool = false
	for sq in squads:
		if sq.team == team and sq.get_fighting_count() > 0:
			any_alive = true
			break
	if not any_alive and not (skill_id == "hold" and has_rallyable_routing_squad(team)):
		return false

	if skill_id == "hold":
		team_cds["hold"] = HOLD_SKILL_COOLDOWN
		var cmd_positions: Array[Vector2] = []
		for sq in squads:
			if sq.team == team and sq.is_commander_squad and sq.has_living_commander():
				cmd_positions.append(sq.get_commander_position())
		var boosted_router: bool = false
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
				var near_cmd: bool = false
				var sq_c: Vector2 = sq.get_centroid()
				for cp in cmd_positions:
					if sq_c.distance_to(cp) <= 42.0:
						near_cmd = true
						break
				var rally_boost: float = 24.0 if near_cmd else 14.0
				sq.hold_buff_timer = HOLD_SKILL_DURATION
				sq.morale = minf(65.0, sq.morale + rally_boost)
				boosted_router = true
		if boosted_router:
			_rally_grace_timers[team] = 0.0
		push_event(recent_skill_events, {"team": team, "skill": "hold"})
		return true
	elif skill_id == "charge":
		team_cds["charge"] = CHARGE_SKILL_COOLDOWN
		for sq in squads:
			if sq.team == team and sq.get_fighting_count() > 0:
				sq.charge_buff_timer = CHARGE_SKILL_DURATION
				sq.morale = minf(sq.morale_max, sq.morale + 8.0)
				if sq.order == SquadSim.Order.ATTACK_SQUAD:
					sq.order = SquadSim.Order.CHARGE
		push_event(recent_skill_events, {"team": team, "skill": "charge"})
		return true
	return false


func get_skill_cooldown(team: int, skill_id: String) -> float:
	if skill_cooldowns.has(team):
		var d: Dictionary = skill_cooldowns[team] as Dictionary
		return float(d.get(skill_id, 0.0))
	return 0.0


func get_withdraw_block_reason(team: int = 0) -> String:
	## "" when the team's own (player-commanded) squads can disengage and leave the field; otherwise why not.
	## Allied-AI squads do not pin the player down. Routing enemies do not count as a threat.
	var clear_r2: float = WITHDRAW_ENEMY_CLEAR_RADIUS * WITHDRAW_ENEMY_CLEAR_RADIUS
	for sq in squads:
		if sq.team != team or sq.is_allied_ai or sq.cached_alive_count <= 0:
			continue
		if sq.engaged_in_melee:
			return "部队正在白刃战中，无法撤离（先下令脱离接触）"
		for en in squads:
			if en.team == team or en.cached_alive_count <= 0 or en.order == SquadSim.Order.ROUTING:
				continue
			if sq.cached_centroid.distance_squared_to(en.cached_centroid) <= clear_r2:
				return "敌军近在咫尺，无法撤离（先拉开 %.0f 米距离）" % WITHDRAW_ENEMY_CLEAR_RADIUS
	return ""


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
	_tick_counter += 1
	_sync_forest_cache()

	# 1. Cooldowns & squad buff timers
	_wave_cooldown[0] = maxf(0.0, float(_wave_cooldown.get(0, 0.0)) - clamped_dt)
	_wave_cooldown[1] = maxf(0.0, float(_wave_cooldown.get(1, 0.0)) - clamped_dt)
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
	if allied_ai != null and not ai_controllers.has(0):
		allied_ai.update(self, clamped_dt)

	# 3. Spatial grid rebuild
	spatial_grid.rebuild(all_soldiers)
	_grid_fresh_in_step = true

	# 4. Periodic slot compaction so living soldiers close ranks naturally
	_slot_recalc_timer += clamped_dt
	if _slot_recalc_timer >= 0.6:
		_slot_recalc_timer = 0.0
		for sq in squads:
			if sq.order != SquadSim.Order.ROUTING and sq.get_alive_count() > 0:
				sq.assign_slots_to_soldiers()

	# 4b. Update Assault Ladders & sync raised corridors BEFORE soldier movement/combat
	# so climbing_ladder state stays 100% consistent across movement, throws, and post-step inspection.
	if siege_layout != null:
		_step_siege_systems(clamped_dt)

	# 5. Update squad orders & soldier movement + separation + cavalry charge impact + melee + ranged
	# Alternate the iteration direction every tick: soldiers resolve melee sequentially, so a fixed
	# order would let team 0 (spawned first) always strike first.
	_step_parity = not _step_parity
	if _step_parity:
		for sq in squads:
			_step_squad_movement_and_combat(sq, clamped_dt)
	else:
		for i in range(squads.size() - 1, -1, -1):
			_step_squad_movement_and_combat(squads[i], clamped_dt)

	# 6. Update ballistic projectiles
	_combat.step_projectiles(self, clamped_dt, true)

	# 7. Refresh squad centroids/alive counts & evaluate dynamic morale / routing
	for sq in squads:
		sq.refresh_cache()
	_step_morale(clamped_dt)

	# 7b. Update Siege Courtyard Capture objective
	if siege_layout != null:
		_step_siege_capture(clamped_dt)

	if village_layout != null:
		var broken: int = village_layout.step(clamped_dt, all_soldiers)
		if broken > 0:
			push_event(recent_siege_events, {"type": "village_barricade_broken"})

	# 7c. Trigger real-time reinforcement waves when casualty / battlefield cap thresholds are met
	_step_reinforcements()

	# 8. Check victory / defeat condition
	_check_battle_end(clamped_dt)
	_grid_fresh_in_step = false


func _sync_forest_cache() -> void:
	if not terrain.has_forest_flag or terrain.forest_zones.is_empty():
		_forest_count = 0
		_forest_min_x = INF
		_forest_max_x = -INF
		_forest_min_z = INF
		_forest_max_z = -INF
		return
	var zones: Array[Dictionary] = terrain.forest_zones
	var n: int = zones.size()
	_forest_count = n
	if _forest_cx.size() != n:
		_forest_cx.resize(n)
		_forest_cz.resize(n)
		_forest_r.resize(n)
		_forest_r2.resize(n)
		_forest_dens.resize(n)
	var min_x: float = INF
	var max_x: float = -INF
	var min_z: float = INF
	var max_z: float = -INF
	for i in range(n):
		var z: Dictionary = zones[i]
		var c: Vector2 = z["center"] as Vector2
		var r: float = float(z["radius"])
		_forest_cx[i] = c.x
		_forest_cz[i] = c.y
		_forest_r[i] = r
		_forest_r2[i] = r * r
		_forest_dens[i] = float(z.get("density", 1.0))
		if c.x - r < min_x:
			min_x = c.x - r
		if c.x + r > max_x:
			max_x = c.x + r
		if c.y - r < min_z:
			min_z = c.y - r
		if c.y + r > max_z:
			max_z = c.y + r
	_forest_min_x = min_x
	_forest_max_x = max_x
	_forest_min_z = min_z
	_forest_max_z = max_z


func _init_team_spawn_z_bounds() -> void:
	for team: int in [0, 1]:
		if village_layout != null:
			var is_south: bool = (team == village_layout.attacker_team)
			_team_spawn_z_bounds[team] = Vector2(10.0, 58.0) if is_south else Vector2(-58.0, -10.0)
			continue
		var sum_z: float = 0.0
		var min_z: float = INF
		var max_z: float = -INF
		var count: int = 0
		for sq: SquadSim in squads:
			if sq.team != team:
				continue
			var sz: float = sq.target_pos.y
			sum_z += sz
			min_z = minf(min_z, sz)
			max_z = maxf(max_z, sz)
			count += 1
		if count <= 0:
			_team_spawn_z_bounds[team] = Vector2(10.0, 58.0) if team == 0 else Vector2(-58.0, -10.0)
		else:
			var avg_z: float = sum_z / float(count)
			var z_lim: float = TerrainHeightField.HALF_SIZE - 7.0
			if avg_z >= 0.0:
				_team_spawn_z_bounds[team] = Vector2(clampf(minf(10.0, min_z - 6.0), -z_lim, z_lim), clampf(maxf(58.0, max_z + 6.0), -z_lim, z_lim))
			else:
				_team_spawn_z_bounds[team] = Vector2(clampf(minf(-58.0, min_z - 6.0), -z_lim, z_lim), clampf(maxf(-10.0, max_z + 6.0), -z_lim, z_lim))


func _step_reinforcements() -> void:
	var w0: Array = _pending_waves.get(0, []) as Array
	var w1: Array = _pending_waves.get(1, []) as Array
	if w0.is_empty() and w1.is_empty():
		return
	var size_limit: int = clampi(setup.battle_size_limit if setup != null else 600, 200, 1200)
	var effective_cap: int = mini(size_limit, maxi(1, _initial_field_total))
	var field_threshold: int = floori(float(effective_cap) * 0.72)
	# Exclude routing soldiers from active field headcount budget (P1-9 / P1-13)
	var total_field: int = get_team_fighting_count(0) + get_team_fighting_count(1)
	var is_siege_battle: bool = (siege_layout != null) or (setup != null and setup.is_siege())
	for team: int in [0, 1]:
		var waves: Array = _pending_waves.get(team, []) as Array
		if waves.is_empty():
			continue
		if float(_wave_cooldown.get(team, 0.0)) > 0.0:
			continue
		var room: int = size_limit - total_field
		if room <= 0:
			continue
		var team_fighting: int = get_team_fighting_count(team)
		var init_t: int = maxi(1, int(_initial_team_counts.get(team, 0)))
		var team_threshold: int = maxi(12, floori(float(init_t) * 0.52))
		var should_spawn: bool = false
		if is_siege_battle and team == 1:
			should_spawn = (team_fighting <= team_threshold)
		else:
			should_spawn = (team_fighting <= team_threshold) or (total_field <= field_threshold)
		if should_spawn:
			var spawned_n: int = _spawn_next_reinforcement_wave(team, room)
			total_field += spawned_n


static func _spec_soldier_count(sp: Dictionary) -> int:
	var is_h: bool = bool(sp.get("is_hero", false)) or not String(sp.get("hero_id", "")).is_empty()
	if is_h:
		return 1
	if sp.has("composition") and sp["composition"] is Array and (sp["composition"] as Array).size() >= 2:
		var sum_c: int = 0
		for mc_var in sp["composition"] as Array:
			if mc_var is Dictionary:
				sum_c += maxi(0, int((mc_var as Dictionary).get("count", 0)))
		return sum_c
	return maxi(0, int(sp.get("count", 0)))


func _spawn_next_reinforcement_wave(team: int, max_count: int = -1) -> int:
	var waves: Array = _pending_waves.get(team, []) as Array
	if waves.is_empty():
		return 0
	var size_limit: int = clampi(setup.battle_size_limit if setup != null else 600, 200, 1200)
	var budget: int = max_count
	if budget < 0:
		var total_field: int = get_team_fighting_count(0) + get_team_fighting_count(1)
		budget = maxi(0, size_limit - total_field)
	if budget <= 0:
		return 0

	var next_wave: Array = waves.pop_front() as Array
	var to_spawn: Array[Dictionary] = []
	var overflow: Array[Dictionary] = []
	var remaining: int = budget
	for sp_var in next_wave:
		if not (sp_var is Dictionary):
			continue
		var sp: Dictionary = sp_var as Dictionary
		var sp_cnt: int = _spec_soldier_count(sp)
		if sp_cnt <= 0:
			continue
		if remaining <= 0:
			overflow.append(sp.duplicate(true))
		elif sp_cnt <= remaining:
			to_spawn.append(sp.duplicate(true))
			remaining -= sp_cnt
		else:
			var split_res: Dictionary = BattleSetup.split_squad_spec(sp, remaining)
			var head_sp: Dictionary = split_res["head"] as Dictionary
			var tail_sp: Dictionary = split_res["tail"] as Dictionary
			if _spec_soldier_count(head_sp) > 0:
				to_spawn.append(head_sp)
			if _spec_soldier_count(tail_sp) > 0:
				overflow.append(tail_sp)
			remaining = 0

	if not overflow.is_empty():
		waves.push_front(overflow)
	if to_spawn.is_empty():
		return 0

	_wave_cooldown[team] = 10.0

	var wave_len: int = to_spawn.size()
	var spawned_count: int = 0
	var spawned_ids: Array[int] = []
	var z_bounds: Vector2 = _team_spawn_z_bounds.get(team, Vector2(10.0, 58.0) if team == 0 else Vector2(-58.0, -10.0)) as Vector2
	var is_south_side: bool = (team == 0) if siege_layout != null else ((z_bounds.x + z_bounds.y) >= 0.0)
	var inward_facing: Vector2 = Vector2(0.0, -1.0 if is_south_side else 1.0)
	if village_layout != null:
		inward_facing = Vector2.UP if team == village_layout.attacker_team else Vector2.DOWN

	for i in range(wave_len):
		var spec: Dictionary = to_spawn[i].duplicate(true)
		spec["team"] = team
		var uid: String = String(spec.get("unit_id", ""))
		var udef_ov: Dictionary = spec.get("unit_def_override", {}) as Dictionary
		var udef: Dictionary = udef_ov if not udef_ov.is_empty() else registry.get_unit(uid)
		var is_mnt: bool = bool(udef.get("mounted", false))
		var spawn_pos: Vector2 = _compute_reinforcement_spawn_pos(team, i, wave_len, is_mnt)
		spec["start_pos"] = spawn_pos
		spec["facing"] = inward_facing
		var sq: SquadSim = spawn_squad(spec)
		if sq != null:
			spawned_count += sq.initial_count
			spawned_ids.append(sq.id)
			# March newly arrived squads gently onto the field so they clear the border
			var march_goal: Vector2 = terrain.clamp_position(spawn_pos + inward_facing * 8.0, 6.0)
			if siege_layout != null:
				march_goal = siege_layout.clamp_order_anchor(march_goal, is_mnt)
			elif village_layout != null:
				march_goal = village_layout.resolve_movement(spawn_pos, march_goal)
			sq.issue_move(march_goal, inward_facing)

	if spawned_count > 0:
		push_event(recent_reinforcement_events, {
			"team": team,
			"count": spawned_count,
			"squad_ids": spawned_ids,
			"remaining_waves": waves.size(),
		})
	return spawned_count


func _compute_reinforcement_spawn_pos(team: int, idx: int, wave_len: int, is_mounted: bool) -> Vector2:
	var spread_x: float = (float(idx) - float(wave_len - 1) * 0.5) * 14.0
	if siege_layout != null:
		var max_x: float = maxf(8.0, siege_layout.wall_half_width - 10.0)
		var sx: float = clampf(spread_x, -max_x, max_x)
		if team == 0:
			var att_z: float = minf(TerrainHeightField.HALF_SIZE - 8.0, siege_layout.approach_min_z + 24.0)
			return siege_layout.clamp_order_anchor(terrain.clamp_position(Vector2(sx, att_z), 7.0), is_mounted)
		else:
			var def_z: float = siege_layout.rear_wall_front_z + 6.5
			return siege_layout.clamp_order_anchor(terrain.clamp_position(Vector2(sx, def_z), 7.0), is_mounted)

	var z_bounds: Vector2 = _team_spawn_z_bounds.get(team, Vector2(10.0, 58.0) if team == 0 else Vector2(-58.0, -10.0)) as Vector2
	var is_south_side: bool = (z_bounds.x + z_bounds.y) >= 0.0
	var edge_z: float = 61.0 if is_south_side else -61.0
	if village_layout != null:
		edge_z = 61.0 if team == village_layout.attacker_team else -61.0
	var desired: Vector2 = Vector2(clampf(spread_x, -52.0, 52.0), edge_z)
	var valid: Vector2 = BattleSetup.find_valid_field_spawn(terrain, desired, team, z_bounds.x, z_bounds.y)
	if village_layout != null:
		valid = village_layout.resolve_movement(valid, valid)
	return valid


func build_result() -> BattleResult:
	var res: BattleResult = BattleResult.new()
	res.finished = battle_over
	res.winner_team = winner_team
	res.elapsed_time = elapsed_time
	res.team_factions = setup.team_factions.duplicate(true)
	res.team_display_names = setup.team_display_names.duplicate(true)
	res.team_totals = {
		0: {"initial": 0, "survivors": 0, "casualties": 0, "routed": 0, "kills": 0, "xp": 0},
		1: {"initial": 0, "survivors": 0, "casualties": 0, "routed": 0, "kills": 0, "xp": 0},
	}
	res.player_totals = {
		"initial": 0,
		"survivors": 0,
		"casualties": 0,
		"routed": 0,
		"kills": 0,
		"xp": 0,
		"hero_initial": 0,
		"hero_survivors": 0,
		"hero_casualties": 0,
		"hero_kills": 0,
		"ally_initial": 0,
		"ally_survivors": 0,
		"ally_casualties": 0,
		"reserve_count": 0,
	}

	for sq in squads:
		var victory_bonus: int = 80 if (winner_team == sq.team) else 25
		if sq.is_mixed and not sq.soldiers.is_empty():
			# Emit one exact per-unit result row for every constituent troop type in a mixed squad
			# so campaign casualties, wound saving, XP upgrades, and debrief screens stay 100% exact.
			var by_uid: Dictionary = {}
			var uid_order: Array[String] = []
			for mc in sq.composition:
				var m_uid_c: String = String(mc.get("unit_id", ""))
				if not m_uid_c.is_empty() and not by_uid.has(m_uid_c):
					by_uid[m_uid_c] = {"initial": 0, "casualties": 0, "routed": 0, "kills": 0, "has_commander": false, "udef": mc.get("unit_def", registry.get_unit(m_uid_c)) as Dictionary}
					uid_order.append(m_uid_c)
			for s in sq.soldiers:
				var suid: String = s.unit_id if not s.unit_id.is_empty() else sq.unit_id
				if not by_uid.has(suid):
					by_uid[suid] = {"initial": 0, "casualties": 0, "routed": 0, "kills": 0, "has_commander": false, "udef": s.unit_def if not s.unit_def.is_empty() else sq.unit_def}
					uid_order.append(suid)
				var bucket: Dictionary = by_uid[suid] as Dictionary
				bucket["initial"] = int(bucket["initial"]) + 1
				if s.is_commander:
					bucket["has_commander"] = true
				if not s.alive:
					bucket["casualties"] = int(bucket["casualties"]) + 1
				elif s.routing or s.exited_map:
					bucket["routed"] = int(bucket["routed"]) + 1
				bucket["kills"] = int(bucket["kills"]) + s.kills

			var total_init_f: float = float(maxi(1, sq.initial_count))
			for m_uid in uid_order:
				var b: Dictionary = by_uid[m_uid] as Dictionary
				var m_init: int = int(b["initial"])
				if m_init <= 0:
					continue
				var m_cas: int = int(b["casualties"])
				var m_rout: int = int(b["routed"])
				var m_surv: int = m_init - m_cas
				var m_kills: int = int(b["kills"])
				var m_udef: Dictionary = b["udef"] as Dictionary
				var m_tier: int = int(m_udef.get("tier", 1))
				var m_vbonus: int = maxi(1, int(round(float(victory_bonus) * float(m_init) / total_init_f)))
				var m_xp: int = m_kills * (28 + m_tier * 6) + m_surv * 8 + m_vbonus
				res.squad_results.append({
					"squad_id": sq.id,
					"team": sq.team,
					"unit_id": m_uid,
					"name_zh": String(m_udef.get("name_zh", m_uid)),
					"initial": m_init,
					"survivors": m_surv,
					"casualties": m_cas,
					"routed": m_rout,
					"kills": m_kills,
					"xp": m_xp,
					"is_commander": sq.is_commander_squad and bool(b.get("has_commander", false)),
					"is_hero": false,
					"hero_id": "",
					"is_allied_ai": sq.is_allied_ai,
					"owner_party_id": sq.owner_party_id,
					"from_mixed_squad": true,
				})
				if res.team_totals.has(sq.team):
					var tot_m: Dictionary = res.team_totals[sq.team] as Dictionary
					tot_m["initial"] = int(tot_m["initial"]) + m_init
					tot_m["survivors"] = int(tot_m["survivors"]) + m_surv
					tot_m["casualties"] = int(tot_m["casualties"]) + m_cas
					tot_m["routed"] = int(tot_m["routed"]) + m_rout
					tot_m["kills"] = int(tot_m["kills"]) + m_kills
					tot_m["xp"] = int(tot_m["xp"]) + m_xp
				if sq.team == 0:
					if sq.is_allied_ai:
						res.player_totals["ally_initial"] = int(res.player_totals["ally_initial"]) + m_init
						res.player_totals["ally_survivors"] = int(res.player_totals["ally_survivors"]) + m_surv
						res.player_totals["ally_casualties"] = int(res.player_totals["ally_casualties"]) + m_cas
					else:
						res.player_totals["initial"] = int(res.player_totals["initial"]) + m_init
						res.player_totals["survivors"] = int(res.player_totals["survivors"]) + m_surv
						res.player_totals["casualties"] = int(res.player_totals["casualties"]) + m_cas
						res.player_totals["routed"] = int(res.player_totals["routed"]) + m_rout
						res.player_totals["kills"] = int(res.player_totals["kills"]) + m_kills
						res.player_totals["xp"] = int(res.player_totals["xp"]) + m_xp
			continue

		var kills: int = sq.get_total_kills()
		var casualties: int = sq.get_casualty_count()
		var routed: int = sq.get_routed_count()
		var survivors: int = sq.initial_count - casualties
		var tier: int = int(sq.unit_def.get("tier", 1))
		var xp: int = kills * (28 + tier * 6) + survivors * 8 + victory_bonus

		var sq_entry: Dictionary = {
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
			"is_hero": sq.is_hero_squad,
			"hero_id": sq.hero_id,
			"is_allied_ai": sq.is_allied_ai,
			"owner_party_id": sq.owner_party_id,
		}
		if sq.is_hero_squad and not sq.soldiers.is_empty():
			var hs: SoldierSim = sq.soldiers[0]
			sq_entry["hp_remaining"] = maxf(0.0, hs.hp) if hs.alive else 0.0
			sq_entry["max_hp"] = maxf(1.0, hs.max_hp)
			sq_entry["exited_map"] = hs.exited_map
		res.squad_results.append(sq_entry)

		if res.team_totals.has(sq.team):
			var tot: Dictionary = res.team_totals[sq.team] as Dictionary
			tot["initial"] = int(tot["initial"]) + sq.initial_count
			tot["survivors"] = int(tot["survivors"]) + survivors
			tot["casualties"] = int(tot["casualties"]) + casualties
			tot["routed"] = int(tot["routed"]) + routed
			tot["kills"] = int(tot["kills"]) + kills
			tot["xp"] = int(tot["xp"]) + xp
		if sq.team == 0:
			if sq.is_allied_ai:
				res.player_totals["ally_initial"] = int(res.player_totals["ally_initial"]) + sq.initial_count
				res.player_totals["ally_survivors"] = int(res.player_totals["ally_survivors"]) + survivors
				res.player_totals["ally_casualties"] = int(res.player_totals["ally_casualties"]) + casualties
			elif sq.is_hero_squad:
				res.player_totals["hero_initial"] = int(res.player_totals["hero_initial"]) + sq.initial_count
				res.player_totals["hero_survivors"] = int(res.player_totals["hero_survivors"]) + survivors
				res.player_totals["hero_casualties"] = int(res.player_totals["hero_casualties"]) + casualties
				res.player_totals["hero_kills"] = int(res.player_totals["hero_kills"]) + kills
			else:
				res.player_totals["initial"] = int(res.player_totals["initial"]) + sq.initial_count
				res.player_totals["survivors"] = int(res.player_totals["survivors"]) + survivors
				res.player_totals["casualties"] = int(res.player_totals["casualties"]) + casualties
				res.player_totals["routed"] = int(res.player_totals["routed"]) + routed
				res.player_totals["kills"] = int(res.player_totals["kills"]) + kills
				res.player_totals["xp"] = int(res.player_totals["xp"]) + xp

	# Account for any unspawned reinforcement reserves as intact survivors (0 casualties, 0 XP)
	# so campaign party totals NEVER lose troops that stayed in reserve!
	for r_team: int in [0, 1]:
		var rem_waves: Array = _pending_waves.get(r_team, []) as Array
		for w_var in rem_waves:
			if not (w_var is Array):
				continue
			for sp_var in w_var as Array:
				if not (sp_var is Dictionary):
					continue
				var sp: Dictionary = sp_var as Dictionary
				var sp_uid: String = String(sp.get("unit_id", ""))
				var sp_hero_id: String = String(sp.get("hero_id", ""))
				var sp_is_hero: bool = bool(sp.get("is_hero", false)) or not sp_hero_id.is_empty()
				var sp_is_cmd: bool = bool(sp.get("is_commander", false))
				var sp_is_ally: bool = bool(sp.get("is_allied_ai", false))
				var sp_owner: String = String(sp.get("owner_party_id", ""))
				if not sp_is_hero and sp.has("composition") and sp["composition"] is Array and (sp["composition"] as Array).size() >= 2:
					for mc_var in sp["composition"] as Array:
						if not (mc_var is Dictionary):
							continue
						var mc: Dictionary = mc_var as Dictionary
						var m_uid: String = String(mc.get("unit_id", ""))
						var m_cnt: int = maxi(0, int(mc.get("count", 0)))
						if m_uid.is_empty() or m_cnt <= 0:
							continue
						var m_udef: Dictionary = registry.get_unit(m_uid)
						res.squad_results.append({
							"squad_id": -1,
							"team": r_team,
							"unit_id": m_uid,
							"name_zh": String(m_udef.get("name_zh", m_uid)),
							"initial": m_cnt,
							"survivors": m_cnt,
							"casualties": 0,
							"routed": 0,
							"kills": 0,
							"xp": 0,
							"is_commander": sp_is_cmd and m_uid == sp_uid,
							"is_hero": false,
							"hero_id": "",
							"is_allied_ai": sp_is_ally,
							"owner_party_id": sp_owner,
							"from_mixed_squad": true,
							"from_reserve": true,
						})
						if res.team_totals.has(r_team):
							var tot_rm: Dictionary = res.team_totals[r_team] as Dictionary
							tot_rm["initial"] = int(tot_rm["initial"]) + m_cnt
							tot_rm["survivors"] = int(tot_rm["survivors"]) + m_cnt
						if r_team == 0 and not sp_is_ally:
							res.player_totals["reserve_count"] = int(res.player_totals["reserve_count"]) + m_cnt
				else:
					var sp_udef_ov: Dictionary = sp.get("unit_def_override", {}) as Dictionary
					var sp_udef: Dictionary = sp_udef_ov if not sp_udef_ov.is_empty() else registry.get_unit(sp_uid)
					var sp_cnt: int = 1 if sp_is_hero else maxi(0, int(sp.get("count", 0)))
					if sp_cnt <= 0:
						continue
					var r_entry: Dictionary = {
						"squad_id": -1,
						"team": r_team,
						"unit_id": sp_uid,
						"name_zh": String(sp_udef.get("name_zh", sp_uid)),
						"initial": sp_cnt,
						"survivors": sp_cnt,
						"casualties": 0,
						"routed": 0,
						"kills": 0,
						"xp": 0,
						"is_commander": sp_is_cmd,
						"is_hero": sp_is_hero,
						"hero_id": sp_hero_id,
						"is_allied_ai": sp_is_ally,
						"owner_party_id": sp_owner,
						"from_reserve": true,
					}
					if sp_is_hero:
						var h_max: float = maxf(1.0, float(sp_udef.get("hp", 100.0)))
						var h_ratio: float = clampf(float(sp.get("start_hp_ratio", 1.0)), 0.10, 1.0)
						r_entry["hp_remaining"] = maxf(1.0, h_max * h_ratio)
						r_entry["max_hp"] = h_max
						r_entry["exited_map"] = false
					res.squad_results.append(r_entry)
					if res.team_totals.has(r_team):
						var tot_r: Dictionary = res.team_totals[r_team] as Dictionary
						tot_r["initial"] = int(tot_r["initial"]) + sp_cnt
						tot_r["survivors"] = int(tot_r["survivors"]) + sp_cnt
					if r_team == 0 and not sp_is_ally and not sp_is_hero:
						res.player_totals["reserve_count"] = int(res.player_totals["reserve_count"]) + sp_cnt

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
	var active_count: int = 0
	var arrived_count: int = 0
	var slot_sum: Vector2 = Vector2.ZERO
	var pos_sum: Vector2 = Vector2.ZERO
	var speed_sum: float = 0.0

	# Hoist squad- and map-invariant values outside the per-soldier hot loop
	var has_siege: bool = (siege_layout != null)
	var has_river: bool = terrain.has_river_flag
	var has_forest: bool = terrain.has_forest_flag
	var is_snow: bool = terrain.is_snow_biome
	var is_desert: bool = terrain.is_desert_biome
	var sq_order: int = sq.order
	var sq_fire_at_will: bool = sq.fire_at_will
	var is_routing_sq: bool = (sq_order == SquadSim.Order.ROUTING)
	var is_attack_or_charge: bool = (sq_order == SquadSim.Order.ATTACK_SQUAD or sq_order == SquadSim.Order.CHARGE)
	var is_charge_order: bool = (sq_order == SquadSim.Order.CHARGE)
	var soldier_radius: float = 0.72 if is_mounted_unit else 0.44
	var ha_kiting_active: bool = is_horse_archer_unit and sq_order == SquadSim.Order.ATTACK_SQUAD and sq_fire_at_will and sq.has_ammo()
	var melee_detect_radius: float = maxf(3.4, atk_range + 1.4) if not is_ranged_unit else (13.5 if ha_kiting_active else (3.6 if is_horse_archer_unit else 3.2))
	var melee_reach: float = (atk_range if not is_ranged_unit else 1.85) + soldier_radius + 0.45
	var base_squad_speed: float = base_speed * squad_speed_mult
	var vel_lerp_t: float = minf(1.0, dt * (5.5 if is_mounted_unit else 9.0))
	var kb_lerp_t: float = minf(1.0, dt * 6.5)
	var turn_max_step: float = (1.65 if sq.formation_id == "shield_wall" else (3.0 if is_mounted_unit else 3.4)) * dt
	var clamp_limit: float = TerrainHeightField.HALF_SIZE - 2.5
	var ladder_climb_speed_mult: float = LADDER_CLIMB_SPEED_MULT
	if has_siege and team_modifiers.has(sq.team) and team_modifiers[sq.team] is Dictionary:
		ladder_climb_speed_mult *= clampf(float((team_modifiers[sq.team] as Dictionary).get("siege_ladder_speed_mult", 1.0)), 0.5, 2.2)
	var enemy_center_cached: Vector2 = target_enemy_sq.get_centroid() if target_enemy_sq != null else Vector2.ZERO
	var ranged_pref_sq: SquadSim = target_enemy_sq
	if ranged_pref_sq == null and sq.focus_target_squad_id > 0:
		ranged_pref_sq = get_squad(sq.focus_target_squad_id)
	var ranged_los_clear: bool = true
	if is_ranged_unit and is_attack_or_charge and not is_charge_order and sq_fire_at_will and target_enemy_sq != null and sq.has_ammo():
		var sq_c: Vector2 = sq.get_centroid()
		var d_to_ec: float = sq_c.distance_to(enemy_center_cached)
		if d_to_ec > 6.0 and d_to_ec <= atk_range * 0.95:
			var sq_arrow: bool = String(sq.unit_def.get("role", "")) != "crossbowman"
			var sq_spd: float = float(sq.unit_def.get("projectile_speed", 36.0))
			ranged_los_clear = CombatResolver.has_clear_ballistic_arc(
				terrain, sq_c, enemy_center_cached, sq_spd, false, sq_arrow, is_mounted_unit, target_enemy_sq.is_mounted()
			)
	var ha_orbit_sign: float = 1.0 if (sq.id % 2 == 0) else -1.0
	var ha_team_sign: float = 1.0 if sq.team == 0 else -1.0
	var ha_opt_r: float = clampf(atk_range * 0.62, 17.0, 26.0)
	var is_mixed_sq: bool = sq.is_mixed
	var sq_team: int = sq.team
	var sq_target_pos: Vector2 = sq.target_pos
	var sq_target_facing: Vector2 = sq.target_facing
	var sq_is_wedge: bool = (sq.formation_id == "wedge")
	var sq_charge_active: bool = (sq.charge_buff_timer > 0.0 or sq_order == SquadSim.Order.CHARGE)
	var sq_is_hold: bool = (sq_order == SquadSim.Order.HOLD)
	var has_forest_zones: bool = (_forest_count > 0)
	var f_min_x: float = _forest_min_x
	var f_max_x: float = _forest_max_x
	var f_min_z: float = _forest_min_z
	var f_max_z: float = _forest_max_z
	var tick_mod: int = _tick_counter
	var force_slope_refresh: bool = (_tick_counter <= 2)

	for s in sq.soldiers:
		if not s.alive:
			s.death_time += dt
			if s.hit_flash > 0.0:
				s.hit_flash = maxf(0.0, s.hit_flash - dt * 4.5)
			continue
		if s.exited_map:
			continue

		# Per-soldier stats (zero-overhead copy for homogeneous squads; cached typed fields for mixed squads)
		var s_mounted: bool = is_mounted_unit
		var s_ranged: bool = is_ranged_unit
		var s_ha: bool = is_horse_archer_unit
		var s_thrown: bool = has_thrown_unit
		var s_atk_range: float = atk_range
		var s_atk_cd: float = atk_cooldown
		var s_armor_load: float = armor_load
		var s_thrown_cd: float = thrown_cooldown
		var s_base_speed: float = base_speed
		var s_base_squad_speed: float = base_squad_speed
		var s_melee_detect: float = melee_detect_radius
		var s_melee_reach: float = melee_reach
		var s_vel_lerp_t: float = vel_lerp_t
		var s_turn_max_step: float = turn_max_step
		var s_ha_opt_r: float = ha_opt_r
		if is_mixed_sq and s.stats_cached:
			s_mounted = s.mounted
			s_ranged = s.cached_is_ranged
			s_ha = s.cached_is_horse_archer
			s_thrown = s.cached_has_thrown
			s_atk_range = s.cached_attack_range
			s_atk_cd = s.cached_attack_cooldown
			s_armor_load = s.cached_armor_load
			s_thrown_cd = s.cached_thrown_cooldown
			s_base_speed = s.cached_move_speed
			var paced_speed: float = minf(s_base_speed, base_speed * 1.15) if sq_order == SquadSim.Order.MOVE else s_base_speed
			s_base_squad_speed = paced_speed * squad_speed_mult
			var s_rad: float = s.cached_radius
			var s_ha_kite: bool = s_ha and sq_order == SquadSim.Order.ATTACK_SQUAD and sq_fire_at_will and s.ammo > 0
			s_melee_detect = maxf(3.4, s_atk_range + 1.4) if not s_ranged else (13.5 if s_ha_kite else (3.6 if s_ha else 3.2))
			s_melee_reach = (s_atk_range if not s_ranged else 1.85) + s_rad + 0.45
			s_vel_lerp_t = minf(1.0, dt * (5.5 if s_mounted else 9.0))
			s_turn_max_step = (1.65 if sq.formation_id == "shield_wall" else (3.0 if s_mounted else 3.4)) * dt
			s_ha_opt_r = clampf(s_atk_range * 0.62, 17.0, 26.0)

		if s.hit_flash > 0.0:
			s.hit_flash = maxf(0.0, s.hit_flash - dt * 4.5)
		if s.attack_lunge > 0.0:
			s.attack_lunge = maxf(0.0, s.attack_lunge - dt * 3.4)
		if s.attack_timer > 0.0:
			s.attack_timer = maxf(0.0, s.attack_timer - dt)
		if s.thrown_timer > 0.0:
			s.thrown_timer = maxf(0.0, s.thrown_timer - dt)
		if s.recent_fire_timer > 0.0:
			s.recent_fire_timer = maxf(0.0, s.recent_fire_timer - dt)
		if s.impact_cooldown > 0.0:
			s.impact_cooldown = maxf(0.0, s.impact_cooldown - dt)
		if s.stun_timer > 0.0:
			s.stun_timer = maxf(0.0, s.stun_timer - dt)

		var sx: float = s.pos.x
		var sz: float = s.pos.y
		var in_water: bool = terrain.is_in_water(sx, sz) if has_river else false
		var forest_cover: float = 0.0
		if has_forest_zones and not in_water and sx >= f_min_x and sx <= f_max_x and sz >= f_min_z and sz <= f_max_z:
			var skip_f: bool = has_siege and (siege_layout.is_on_rampart(s.pos) or siege_layout.is_inside_courtyard(s.pos))
			if not skip_f:
				for fi in range(_forest_count):
					var fdx: float = sx - _forest_cx[fi]
					var fdz: float = sz - _forest_cz[fi]
					var fd2: float = fdx * fdx + fdz * fdz
					if fd2 >= _forest_r2[fi]:
						continue
					var fr: float = _forest_r[fi]
					var fdist: float = sqrt(fd2)
					var fdens: float = _forest_dens[fi]
					var fcov: float = fdens
					var fcore: float = fr * 0.72
					if fdist > fcore:
						fcov = fdens * lerpf(1.0, 0.35, clampf((fdist - fcore) / maxf(0.01, fr - fcore), 0.0, 1.0))
					if fcov > forest_cover:
						forest_cover = fcov
				if forest_cover > 1.0:
					forest_cover = 1.0
		var snow_depth: float = terrain.get_snow_depth(sx, sz) if is_snow else 0.0
		var desert_heat: float = terrain.get_desert_heat(sx, sz) if is_desert else 0.0

		if s.routing or is_routing_sq:
			s.anim_phase += dt * (2.6 + s.vel.length() * (1.15 if s_mounted else 1.55))
			_step_routing_soldier(s, sq, dt, s_base_speed, s_armor_load, in_water, forest_cover, snow_depth, desert_heat)
			continue

		if s.stun_timer > 0.0:
			s.anim_phase += dt * (2.6 + s.vel.length() * (1.15 if s_mounted else 1.55))
			_step_stunned_soldier(s, dt, s_mounted)
			all_arrived = false
			continue

		var nearest_enemy: SoldierSim = spatial_grid.find_nearest_enemy(s.pos, sq_team, s_melee_detect, terrain, has_siege, pursue_target_id)
		var dist_to_nearest: float = s.pos.distance_to(nearest_enemy.pos) if nearest_enemy != null else INF
		s.in_melee = (nearest_enemy != null and dist_to_nearest <= s_melee_reach + 0.65)

		# Desired goal & facing
		var desired_pos: Vector2 = s.target_slot
		var desired_facing: Vector2 = sq_target_facing
		var engaging_close: bool = false
		if is_attack_or_charge:
			var ha_skirmish_mode: bool = s_ha and s.ammo > 0 and sq_order == SquadSim.Order.ATTACK_SQUAD and sq_fire_at_will
			if ha_skirmish_mode and target_enemy_sq != null:
				# Mounted archery skirmish/Cantabrian orbit: keep standoff distance & kite approaching threats!
				var dist_ec: float = s.pos.distance_to(enemy_center_cached)
				var kiting_close: bool = (nearest_enemy != null and dist_to_nearest < 13.0)
				var threat_p: Vector2 = nearest_enemy.pos if kiting_close else enemy_center_cached
				var ha_res: Dictionary = SquadSim.compute_horse_archer_skirmish_steer(
					s.pos,
					threat_p,
					enemy_center_cached,
					kiting_close,
					dist_ec,
					s_ha_opt_r + 5.0,
					s_ha_opt_r,
					ha_orbit_sign,
					ha_team_sign,
					14.0,
					14.0,
					12.0,
					0.45
				)
				var steer_ha: Vector2 = ha_res["steer"] as Vector2
				var step_ha: float = float(ha_res["step"])
				desired_pos = terrain.clamp_position(s.pos + steer_ha * step_ha, 8.0)
				if has_siege and sz > siege_layout.wall_front_z:
					# Keep besieging horse archers on the open south approach instead of hugging sealed castle walls
					desired_pos.y = maxf(desired_pos.y, siege_layout.approach_min_z)
				desired_facing = steer_ha
			elif nearest_enemy != null and dist_to_nearest < 10.5:
				desired_facing = (nearest_enemy.pos - s.pos).normalized()
				if s_ranged and s.ammo > 0 and not is_charge_order and sq_fire_at_will and dist_to_nearest > 3.2:
					desired_pos = s.pos
				else:
					desired_pos = nearest_enemy.pos
					engaging_close = true
			elif target_enemy_sq != null:
				desired_facing = (enemy_center_cached - s.pos).normalized()
				if s_ranged and s.ammo > 0 and not is_charge_order and sq_fire_at_will and ranged_los_clear and s.pos.distance_to(enemy_center_cached) <= s_atk_range * 0.88:
					desired_pos = s.pos
				else:
					desired_pos = enemy_center_cached + (s.target_slot - sq_target_pos) * 0.65
		elif nearest_enemy != null and dist_to_nearest < s_melee_reach + 0.75 and not s_ranged:
			var to_e_dir: Vector2 = (nearest_enemy.pos - s.pos).normalized()
			if s.facing.dot(to_e_dir) >= -0.15 or dist_to_nearest <= s_melee_reach:
				desired_pos = s.target_slot.lerp(nearest_enemy.pos, 0.52)
				desired_facing = to_e_dir
				engaging_close = true

		var raw_desired_pos: Vector2 = desired_pos
		if has_siege and not engaging_close:
			desired_pos = siege_layout.get_assault_waypoint(s.pos, desired_pos, s_mounted)
		elif village_layout != null:
			desired_pos = village_layout.waypoint(s.pos, desired_pos, sq_team == village_layout.attacker_team and not s_mounted)

		var to_goal: Vector2 = desired_pos - s.pos
		var dist_goal_sq: float = to_goal.length_squared()
		var dist_goal: float = sqrt(dist_goal_sq) if dist_goal_sq > 0.000001 else 0.0
		active_count += 1
		slot_sum += raw_desired_pos
		if s.pos.distance_squared_to(raw_desired_pos) <= 1.44:
			arrived_count += 1
		else:
			all_arrived = false

		var move_dir: Vector2 = to_goal / dist_goal if dist_goal > 0.001 else Vector2.ZERO
		var slope_dir: float = 0.0
		if dist_goal > 0.15:
			if force_slope_refresh or ((s.id + tick_mod) % 3 == 0):
				s.cached_slope_dir = terrain.get_directional_slope_unit(sx, sz, move_dir)
			slope_dir = s.cached_slope_dir
		var climbing_ladder: bool = (has_siege and not s_mounted and siege_layout.is_climbing_ladder(s.pos))

		# Inlined max speed computation (avoids per-soldier VM call overhead)
		var stam_f: float = s.stamina
		var fat_tier: int = 0 if stam_f >= 75.0 else (1 if stam_f >= 50.0 else (2 if stam_f >= 25.0 else (3 if stam_f >= 10.0 else 4)))
		var max_spd: float = s_base_squad_speed * SoldierSim.FATIGUE_SPEED_MULTS[fat_tier]
		if s_mounted and village_layout != null and village_layout.is_in_streets(s.pos):
			max_spd *= village_layout.mounted_speed_mult
		if in_water:
			max_spd *= 0.65
		if forest_cover >= 0.25:
			max_spd *= lerpf(1.0, 0.66 if s_mounted else 0.90, forest_cover)
		if snow_depth >= 0.50:
			max_spd *= lerpf(1.0, 0.70 if s_mounted else 0.82, snow_depth)
		if desert_heat >= 0.50:
			max_spd *= lerpf(1.0, 0.94 if s_mounted else 0.96, desert_heat)
		if climbing_ladder:
			max_spd *= ladder_climb_speed_mult
		if slope_dir != 0.0:
			max_spd *= clampf(1.0 - slope_dir * 0.65, 0.66, 1.16)

		var desired_vel: Vector2 = Vector2.ZERO
		if dist_goal > 0.22:
			var arrive_scale: float = 1.0 if engaging_close else clampf(dist_goal / 1.4, 0.2, 1.0)
			desired_vel = move_dir * (max_spd * arrive_scale)
		desired_vel += spatial_grid.compute_separation(s)
		var max_vel_cap: float = max_spd * 1.15
		if desired_vel.length_squared() > max_vel_cap * max_vel_cap:
			desired_vel = desired_vel.normalized() * max_vel_cap

		s.vel = s.vel.lerp(desired_vel, s_vel_lerp_t)

		# Inlined motion integration
		var raw_nx: float = clampf(sx + (s.vel.x + s.knockback.x) * dt, -clamp_limit, clamp_limit)
		var raw_nz: float = clampf(sz + (s.vel.y + s.knockback.y) * dt, -clamp_limit, clamp_limit)
		var next_pos: Vector2 = Vector2(raw_nx, raw_nz)
		if has_siege:
			next_pos = siege_layout.resolve_movement(s.pos, next_pos, s_mounted)
			if absf(next_pos.x - raw_nx) > 0.01:
				s.vel.x *= 0.2
			if absf(next_pos.y - raw_nz) > 0.01:
				s.vel.y *= 0.2
			if not s_mounted:
				climbing_ladder = siege_layout.is_climbing_ladder(next_pos)
		elif village_layout != null:
			next_pos = village_layout.resolve_movement(s.pos, next_pos)
		s.pos = next_pos
		pos_sum += next_pos
		if s.knockback.length_squared() > 0.000001:
			s.knockback = s.knockback.lerp(Vector2.ZERO, kb_lerp_t)
		else:
			s.knockback = Vector2.ZERO
		var vel_len: float = s.vel.length()
		speed_sum += vel_len
		s.anim_phase += dt * (2.6 + vel_len * (1.15 if s_mounted else 1.55))

		# Inlined facing turn (fast-path skips trig when already aligned)
		var target_face: Vector2 = desired_facing
		if vel_len > 0.75 and not engaging_close:
			target_face = s.vel / vel_len
		elif nearest_enemy != null and dist_to_nearest < 4.5:
			var to_near: Vector2 = (nearest_enemy.pos - s.pos).normalized()
			if is_attack_or_charge or dist_to_nearest <= s_melee_reach or s.facing.dot(to_near) >= -0.15:
				target_face = to_near
		var tf_len2: float = target_face.length_squared()
		if tf_len2 > 0.001:
			var tf_n: Vector2 = target_face if absf(tf_len2 - 1.0) < 0.002 else (target_face / sqrt(tf_len2))
			if s.facing.dot(tf_n) < 0.9994:
				s.facing = s.facing.rotated(clampf(s.facing.angle_to(tf_n), -s_turn_max_step, s_turn_max_step)).normalized()

		# Inlined charge momentum (avoids per-soldier GDScript call frame)
		if s_mounted:
			if s_ha and s.ammo > 0 and not is_charge_order:
				s.charge_momentum = maxf(0.0, s.charge_momentum - dt * 1.8)
			else:
				var f_chg_m: float = SoldierSim.FATIGUE_CHARGE_MULTS[fat_tier]
				var m_cap: float = f_chg_m
				var b_rate: float = 0.62 * f_chg_m
				if in_water:
					m_cap = minf(m_cap, 0.60)
					b_rate *= 0.65
				if forest_cover >= 0.25:
					m_cap = minf(m_cap, lerpf(1.0, 0.45, forest_cover))
					b_rate *= lerpf(1.0, 0.48, forest_cover)
				if snow_depth >= 0.50:
					m_cap = minf(m_cap, lerpf(1.0, 0.72, snow_depth))
					b_rate *= lerpf(1.0, 0.74, snow_depth)
				if vel_len / maxf(1.0, s_base_speed) >= 0.55 and not s.in_melee:
					if sq_is_wedge:
						b_rate *= 1.25
					if sq_charge_active:
						b_rate *= 1.3
					if s.charge_momentum < m_cap:
						s.charge_momentum = minf(m_cap, s.charge_momentum + dt * b_rate)
					elif s.charge_momentum > m_cap:
						s.charge_momentum = maxf(m_cap, s.charge_momentum - dt * 1.8)
				else:
					s.charge_momentum = maxf(0.0, s.charge_momentum - dt * 1.35)

		# Inlined stamina update (avoids per-soldier GDScript call frame)
		var in_snow_s: bool = snow_depth >= 0.50
		var in_forest_s: bool = forest_cover >= 0.25
		var in_desert_s: bool = desert_heat >= 0.50
		var stam_delta: float = 0.0
		if s.in_melee:
			stam_delta = -2.6 * s_armor_load
			if in_snow_s:
				stam_delta -= 0.9 * snow_depth
			if in_desert_s:
				stam_delta -= 0.75 * s_armor_load * desert_heat
			if in_water:
				stam_delta -= 1.0
		elif vel_len >= 0.45:
			var is_chg_now: bool = sq_charge_active or s.charge_momentum >= 0.45
			stam_delta = -(4.1 if is_chg_now else 1.15) * s_armor_load
			if slope_dir > 0.05:
				stam_delta -= slope_dir * 4.5 * s_armor_load
			if in_water:
				stam_delta -= 2.4
			if in_snow_s:
				stam_delta -= (2.3 if s_mounted else 1.45) * snow_depth
			if in_desert_s:
				stam_delta -= (0.95 if s_mounted else 0.85) * s_armor_load * desert_heat
			if in_forest_s:
				stam_delta -= (1.65 if s_mounted else 0.35) * forest_cover
			if climbing_ladder:
				stam_delta -= 3.2
		else:
			var rec_r: float = 5.4 if sq_is_hold else 4.2
			if s.recent_fire_timer > 0.0:
				rec_r *= 0.18
			if in_water:
				rec_r *= 0.50
			if in_snow_s:
				rec_r *= lerpf(1.0, 0.72, snow_depth)
			if in_desert_s:
				rec_r *= lerpf(1.0, 0.84, desert_heat)
			stam_delta = rec_r
		s.stamina = clampf(s.stamina + stam_delta * dt, 0.0, 100.0)

		# Combat actions: charge impact, melee, thrown weapons (throwing axes / javelins), primary ranged
		if s_mounted and s.charge_momentum >= 0.42 and s.impact_cooldown <= 0.0:
			var impact_target: SoldierSim = spatial_grid.find_nearest_enemy(s.pos, sq_team, 1.9, terrain, has_siege, pursue_target_id)
			if impact_target != null:
				_combat.resolve_cavalry_charge_impact(self, s, sq, impact_target)
				if not s.alive:
					continue

		if nearest_enemy != null and nearest_enemy.alive and dist_to_nearest <= s_melee_reach and s.attack_timer <= 0.0:
			if _combat.resolve_melee_attack(self, s, sq, nearest_enemy):
				s.attack_timer = s_atk_cd * SoldierSim.get_fatigue_cooldown_mult(s.stamina) * rng.randf_range(0.88, 1.14)
		elif not climbing_ladder:
			var threw_now: bool = false
			if s_thrown and s.thrown_ammo > 0 and not s.in_melee and s.thrown_timer <= 0.0 and sq_fire_at_will:
				var threw: bool = _combat.try_launch_projectile(self, s, sq, ranged_pref_sq, true)
				if threw:
					var throw_cd_mult: float = lerpf(1.0, SoldierSim.get_fatigue_cooldown_mult(s.stamina), 0.55)
					s.thrown_timer = s_thrown_cd * throw_cd_mult * rng.randf_range(0.9, 1.15)
					if s_ranged:
						# Share weapon recovery so dual-weapon skirmishers do not fire a bow 0.05s after throwing a javelin
						s.attack_timer = maxf(s.attack_timer, s.thrown_timer)
					threw_now = true
				else:
					s.thrown_timer = 0.35

			if not threw_now and s_ranged and s.ammo > 0 and not s.in_melee and s.attack_timer <= 0.0 and sq_fire_at_will:
				var can_fire_now: bool = s_ha or (vel_len < 1.8)
				if can_fire_now:
					var fired: bool = _combat.try_launch_projectile(self, s, sq, ranged_pref_sq, false)
					if fired:
						var ranged_cd_mult: float = lerpf(1.0, SoldierSim.get_fatigue_cooldown_mult(s.stamina), 0.55)
						s.attack_timer = s_atk_cd * ranged_cd_mult * rng.randf_range(0.9, 1.15)
						if s_thrown:
							s.thrown_timer = maxf(s.thrown_timer, s.attack_timer)
					else:
						s.attack_timer = 0.35

	if sq.order == SquadSim.Order.MOVE:
		var effective_center: Vector2 = (slot_sum / float(active_count)) if active_count > 0 else sq.target_pos
		var live_centroid: Vector2 = (pos_sum / float(active_count)) if active_count > 0 else sq.get_centroid()
		var has_next_wp: bool = not sq.order_queue.is_empty()
		var passed_intermediate: bool = has_next_wp and live_centroid.distance_to(effective_center) <= (4.6 if is_mounted_unit else 3.4)
		var majority_settled: bool = (
			active_count > 0
			and (float(arrived_count) / float(active_count) >= 0.72)
			and live_centroid.distance_to(effective_center) <= 2.4
			and (speed_sum / float(active_count)) < 0.75
		)
		if passed_intermediate or all_arrived or majority_settled:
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
	if siege_layout != null:
		if sq.team == 0 and (siege_layout.is_inside_courtyard(s.pos) or siege_layout.is_on_rampart(s.pos)):
			var escape_goal: Vector2 = Vector2(s.pos.x, TerrainHeightField.HALF_SIZE + 5.0)
			var escape_wp: Vector2 = siege_layout.get_assault_waypoint(s.pos, escape_goal, s.mounted)
			var to_wp: Vector2 = escape_wp - s.pos
			if to_wp.length_squared() > 0.01:
				flee_dir = to_wp.normalized()
		elif sq.team == 1:
			var keep_retreat: Vector2 = Vector2(clampf(s.pos.x, siege_layout.flag_pos.x - siege_layout.capture_radius, siege_layout.flag_pos.x + siege_layout.capture_radius), siege_layout.rear_wall_front_z + 0.4)
			var def_wp: Vector2 = siege_layout.get_assault_waypoint(s.pos, keep_retreat, s.mounted) if siege_layout.is_on_rampart(s.pos) else keep_retreat
			var to_keep: Vector2 = def_wp - s.pos
			if to_keep.length_squared() > 0.01:
				flee_dir = to_keep.normalized()
	elif village_layout != null:
		var retreat_z: float = (TerrainHeightField.HALF_SIZE + 5.0) * (1.0 if sq.team == village_layout.attacker_team else -1.0)
		var escape_wp: Vector2 = village_layout.waypoint(s.pos, Vector2(s.pos.x, retreat_z), false)
		flee_dir = s.pos.direction_to(escape_wp)
	elif absf(s.pos.x) > 52.0:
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
	var prev_pos: Vector2 = s.pos
	var next_flee: Vector2 = s.pos + (s.vel + s.knockback) * dt
	if siege_layout != null:
		next_flee = siege_layout.resolve_movement(s.pos, next_flee, s.mounted)
	elif village_layout != null:
		next_flee = village_layout.resolve_movement(s.pos, next_flee)
	s.pos = next_flee
	s.knockback = s.knockback.lerp(Vector2.ZERO, minf(1.0, dt * 7.0))
	if s.vel.length_squared() > 0.05:
		s.facing = s.vel.normalized()
	var snow_drain: float = 1.2 * snow_depth if snow_depth >= 0.50 else 0.0
	var heat_drain: float = 0.75 * armor_load * desert_heat if desert_heat >= 0.50 else 0.0
	s.stamina = maxf(0.0, s.stamina - (1.8 * armor_load + snow_drain + heat_drain) * dt)
	var min_stuck_spd: float = registry.get_battle_rule_float("rout_stuck_min_speed", 0.45) if registry != null else 0.45
	var stuck_exit_sec: float = registry.get_battle_rule_float("rout_stuck_exit_seconds", 8.0) if registry != null else 8.0
	var siege_sealed_trap: bool = (
		siege_layout != null
		and sq.team == 0
		and (siege_layout.is_inside_courtyard(s.pos) or siege_layout.is_on_rampart(s.pos))
		and not siege_layout.is_gate_breached()
		and not siege_layout.is_any_ladder_raised()
	)
	if siege_sealed_trap or s.pos.distance_to(prev_pos) < min_stuck_spd * dt:
		s.rout_stuck_time += dt
	else:
		s.rout_stuck_time = maxf(0.0, s.rout_stuck_time - dt * 0.5)
	if terrain.is_outside_bounds(s.pos, 1.5):
		s.exited_map = true
	elif s.rout_stuck_time >= stuck_exit_sec:
		# Trapped router (wedged against siege walls/gate/houses) flees off-field / surrenders (P1-13)
		s.exited_map = true
	elif siege_layout != null and sq.team == 1 and sq.shattered and siege_layout.is_inside_courtyard(s.pos) and s.pos.y <= siege_layout.rear_wall_front_z + 1.5:
		# Shattered garrison retreats into the inner keep instead of slamming into the rear stone wall forever (SIM-07)
		s.exited_map = true


func _step_stunned_soldier(s: SoldierSim, dt: float, is_mounted_unit: bool) -> void:
	s.in_melee = false
	s.vel = s.vel.lerp(Vector2.ZERO, minf(1.0, dt * 7.5))
	var next_stun: Vector2 = terrain.clamp_position(s.pos + (s.vel + s.knockback) * dt, 2.5)
	if siege_layout != null:
		next_stun = siege_layout.resolve_movement(s.pos, next_stun, is_mounted_unit)
	elif village_layout != null:
		next_stun = village_layout.resolve_movement(s.pos, next_stun)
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
		var ladder_mult: float = 1.0
		if team_modifiers.has(s.team) and team_modifiers[s.team] is Dictionary:
			ladder_mult = clampf(float((team_modifiers[s.team] as Dictionary).get("siege_ladder_speed_mult", 1.0)), 0.5, 2.2)
		spd *= LADDER_CLIMB_SPEED_MULT * ladder_mult
	if slope_dir != 0.0:
		spd *= clampf(1.0 - slope_dir * 0.65, 0.66, 1.16)
	return spd


static func _apply_team_modifiers_to_unit_def(base_def: Dictionary, tmod: Dictionary, is_siege: bool = false) -> Dictionary:
	## Applies campaign skill & perk tactical bonuses to a cloned unit_def without mutating units.json.
	var u: Dictionary = base_def.duplicate(true)
	var role: String = String(u.get("role", ""))
	var is_mounted: bool = bool(u.get("mounted", false))
	var is_ranged: bool = int(u.get("ammo", 0)) > 0
	var is_infantry: bool = (role == "levy" or role == "shield_infantry" or role == "pikeman")

	# Army-wide modifiers
	u["hp"] = float(u.get("hp", 100.0)) * float(tmod.get("army_hp_mult", 1.0))
	u["armor"] = float(u.get("armor", 10.0)) * float(tmod.get("army_armor_mult", 1.0))
	u["move_speed"] = float(u.get("move_speed", 4.5)) * float(tmod.get("army_speed_mult", 1.0))
	u["morale_base"] = clampf(float(u.get("morale_base", 65.0)) + float(tmod.get("army_morale_add", 0.0)), 15.0, 100.0)
	var siege_atk_m: float = float(tmod.get("siege_attack_mult", 1.0))
	if not is_equal_approx(siege_atk_m, 1.0):
		u["siege_attack_mult"] = siege_atk_m
	if is_siege:
		var siege_mor_m: float = float(tmod.get("siege_morale_mult", 1.0))
		if not is_equal_approx(siege_mor_m, 1.0):
			u["morale_base"] = clampf(float(u["morale_base"]) * siege_mor_m, 15.0, 100.0)

	# Infantry / Shield / Pike bonuses (步阵)
	if is_infantry:
		u["hp"] = float(u["hp"]) * float(tmod.get("infantry_hp_mult", 1.0))
		u["armor"] = float(u["armor"]) * float(tmod.get("infantry_armor_mult", 1.0))
		u["attack_damage"] = float(u.get("attack_damage", 15.0)) * float(tmod.get("infantry_damage_mult", 1.0))
		u["armor_pierce"] = clampf(float(u.get("armor_pierce", 0.1)) + float(tmod.get("infantry_ap_add", 0.0)), 0.0, 0.85)
		u["charge_bonus"] = float(u.get("charge_bonus", 5.0)) * float(tmod.get("infantry_charge_mult", 1.0))
		u["morale_base"] = clampf(float(u["morale_base"]) + float(tmod.get("infantry_morale_add", 0.0)), 15.0, 100.0)
		if role == "shield_infantry" and float(u.get("shield_block_front", 0.0)) > 0.01:
			u["shield_block_front"] = clampf(float(u["shield_block_front"]) + float(tmod.get("infantry_shield_add", 0.0)), 0.0, 0.85)
		if role == "pikeman":
			u["anti_cavalry_mult"] = float(u.get("anti_cavalry_mult", 1.0)) * float(tmod.get("pike_anti_cav_mult", 1.0))

	# Cavalry & Horse Archer bonuses (骑战)
	if is_mounted:
		u["move_speed"] = float(u["move_speed"]) * float(tmod.get("cavalry_speed_mult", 1.0))
		u["charge_bonus"] = float(u.get("charge_bonus", 15.0)) * float(tmod.get("cavalry_charge_mult", 1.0))
		u["armor"] = float(u["armor"]) * float(tmod.get("cavalry_armor_mult", 1.0))
		u["mass"] = float(u.get("mass", 2.0)) * float(tmod.get("cavalry_mass_mult", 1.0))
		if not is_ranged:
			u["attack_damage"] = float(u.get("attack_damage", 24.0)) * float(tmod.get("cavalry_damage_mult", 1.0))
			u["armor_pierce"] = clampf(float(u.get("armor_pierce", 0.15)) + float(tmod.get("cavalry_ap_add", 0.0)), 0.0, 0.85)
		else:
			u["attack_cooldown"] = maxf(0.8, float(u.get("attack_cooldown", 2.0)) * float(tmod.get("horse_archer_reload_mult", 1.0)))
			u["ranged_accuracy"] = clampf(float(u.get("ranged_accuracy", 0.7)) + float(tmod.get("horse_archer_acc_add", 0.0)), 0.2, 0.98)

	# Ranged & Thrown bonuses (远程)
	if is_ranged:
		u["ranged_accuracy"] = clampf(float(u.get("ranged_accuracy", 0.7)) + float(tmod.get("ranged_acc_add", 0.0)), 0.2, 0.98)
		u["attack_cooldown"] = maxf(0.75, float(u.get("attack_cooldown", 2.0)) * float(tmod.get("ranged_reload_mult", 1.0)))
		u["ammo"] = maxi(1, int(u.get("ammo", 24)) + int(tmod.get("ranged_ammo_add", 0)))
		u["attack_damage"] = float(u.get("attack_damage", 20.0)) * float(tmod.get("ranged_damage_mult", 1.0))
		u["armor_pierce"] = clampf(float(u.get("armor_pierce", 0.2)) + float(tmod.get("ranged_ap_add", 0.0)), 0.0, 0.85)
		u["ranged_high_ground_mult"] = float(tmod.get("ranged_high_ground_mult", 1.0))
	if int(u.get("thrown_ammo", 0)) > 0:
		u["thrown_ammo"] = int(u.get("thrown_ammo", 0)) + int(tmod.get("thrown_ammo_add", 0))
		u["thrown_accuracy"] = clampf(float(u.get("thrown_accuracy", 0.76)) + float(tmod.get("ranged_acc_add", 0.0)), 0.25, 0.96)
		u["thrown_damage"] = float(u.get("thrown_damage", 28.0)) * float(tmod.get("ranged_damage_mult", 1.0))
		u["thrown_armor_pierce"] = clampf(float(u.get("thrown_armor_pierce", 0.40)) + float(tmod.get("ranged_ap_add", 0.0)), 0.0, 0.85)
		u["ranged_high_ground_mult"] = float(tmod.get("ranged_high_ground_mult", 1.0))
	return u


func _step_morale(dt: float) -> void:
	# Locate all living commanders per team (SIM-08: multi-commander armies take highest in-range aura)
	var cmd_list: Dictionary = {0: [] as Array[Dictionary], 1: [] as Array[Dictionary]}
	var siege_t0_fighting: int = 0
	var siege_t0_can_assault: bool = false
	var siege_t1_fighting: int = 0
	for sq in squads:
		if sq.is_commander_squad and sq.has_living_commander():
			(cmd_list[sq.team] as Array[Dictionary]).append({
				"pos": sq.get_commander_position(),
				"bonus": sq.commander_aura_bonus,
			})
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
		var team_cmds: Array[Dictionary] = cmd_list[sq.team] as Array[Dictionary]
		var has_cmd_alive: bool = not team_cmds.is_empty()
		var best_cmd_aura: float = -1.0
		if has_cmd_alive:
			var sq_c: Vector2 = sq.get_centroid()
			for cm in team_cmds:
				if sq_c.distance_to(cm["pos"] as Vector2) <= COMMANDER_AURA_RADIUS:
					best_cmd_aura = maxf(best_cmd_aura, float(cm["bonus"]))
		var in_cmd_aura: bool = best_cmd_aura > 0.0
		var team_cmd_dead: bool = bool(_team_has_commander_setup.get(sq.team, false)) and not has_cmd_alive

		if sq.order == SquadSim.Order.ROUTING:
			_step_routing_morale(sq, dt, base_morale, alive_ratio, in_cmd_aura, best_cmd_aura if in_cmd_aura else 0.0, team_cmd_dead)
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
				var rc_ex: Vector2 = sq.get_centroid()
				push_event(recent_rout_events, {
					"pos": Vector3(rc_ex.x, terrain.get_height(rc_ex.x, rc_ex.y) + 0.2, rc_ex.y),
					"team": sq.team,
					"shattered": true,
				})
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
			target_m += best_cmd_aura
		elif team_cmd_dead:
			target_m -= 12.0
		if siege_layout != null and sq.team == 1:
			var gc: Vector2 = sq.get_centroid()
			if siege_layout.is_on_rampart(gc) or siege_layout.is_inside_courtyard(gc):
				target_m += GARRISON_RESOLVE_BONUS # behind walls, with nowhere to run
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
			sq.shattered = (sq.rout_count >= 2) if sq.is_hero_squad else (sq.rout_count >= 2 or alive_ratio < 0.25 or sq.get_alive_count() < 3)
			for s in sq.soldiers:
				if s.alive:
					s.routing = true
			var rc: Vector2 = sq.get_centroid()
			push_event(recent_rout_events, {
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
	cmd_aura_bonus: float,
	team_cmd_dead: bool
) -> void:
	sq.rout_elapsed += dt
	if not sq.shattered and not sq.is_hero_squad and (alive_ratio < 0.25 or sq.get_alive_count() < 3):
		sq.shattered = true
	if sq.shattered:
		sq.morale = maxf(0.0, sq.morale - dt * 6.0)
		return

	var baseline_resolve: float = base_morale - (1.0 - alive_ratio) * 60.0
	if siege_layout != null and sq.team == 1:
		var gc: Vector2 = sq.get_centroid()
		if siege_layout.is_on_rampart(gc) or siege_layout.is_inside_courtyard(gc):
			baseline_resolve += GARRISON_RESOLVE_BONUS # trapped garrisons regroup instead of fleeing
	if in_cmd_aura:
		baseline_resolve += cmd_aura_bonus
	elif team_cmd_dead:
		baseline_resolve -= 12.0
	if sq.hold_buff_timer > 0.0:
		baseline_resolve += 24.0

	if spatial_grid.find_nearest_enemy(sq.get_centroid(), sq.team, 14.0, terrain, siege_layout != null) != null:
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
			s.rout_stuck_time = 0.0
			s.stamina = minf(100.0, s.stamina + 12.0)
	var c: Vector2 = sq.get_centroid()
	sq.target_pos = terrain.clamp_position(c, 5.0)
	var nearest_e_sq: SquadSim = _find_nearest_enemy_squad(sq)
	if nearest_e_sq != null:
		var to_e: Vector2 = nearest_e_sq.get_centroid() - c
		if to_e.length_squared() > 0.01:
			sq.target_facing = to_e.normalized()
	sq.assign_slots_to_soldiers()
	push_event(recent_rally_events, {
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

	# Step the assault ladders
	for eng in siege_engines:
		eng.hit_flash = maxf(0.0, eng.hit_flash - dt * 4.5)
		if not eng.alive:
			eng.crew_count = 0
			continue
		if eng.kind == SiegeEngineSim.Kind.LADDER:
			_step_ladder_engine(eng, dt)

	# Sync live raised ladder access corridors into SiegeLayout
	siege_layout.sync_engine_access(siege_engines)
	if siege_layout.gate_hp > 0.0:
		_step_siege_gate(dt)


func _step_siege_gate(dt: float) -> void:
	if not _grid_fresh_in_step:
		spatial_grid.rebuild(all_soldiers)
	var radius: float = siege_layout.gate_attack_radius
	var radius_sq: float = radius * radius
	var gate: Vector2 = siege_layout.gate_pos
	var attackers: int = 0
	spatial_grid.query_into(gate, radius, _query_buf, 0)
	for soldier: SoldierSim in _query_buf:
		if not soldier.routing and not soldier.mounted and soldier.stun_timer <= 0.0 \
				and soldier.pos.y > siege_layout.wall_front_z \
				and soldier.pos.distance_squared_to(gate) < radius_sq:
			attackers += 1
	if attackers == 0:
		return
	siege_layout.gate_hp = maxf(0.0, siege_layout.gate_hp - float(attackers) * siege_layout.gate_damage_per_infantry_second * dt)
	if siege_layout.is_gate_breached():
		push_event(recent_siege_events, {"type": "gate_breached", "pos": Vector3(gate.x, siege_layout.courtyard_y, gate.y), "team": 0})
	else:
		push_event(recent_siege_events, {"type": "gate_hit", "pos": Vector3(gate.x, siege_layout.courtyard_y + 1.5, gate.y), "team": 0})


func _step_ladder_engine(eng: SiegeEngineSim, dt: float) -> void:
	if not _grid_fresh_in_step:
		spatial_grid.rebuild(all_soldiers)
	var raise_r2: float = 5.5 * 5.5
	var guard_r2: float = 5.0 * 5.0
	var top_pos: Vector2 = siege_layout.get_ladder_top_pos(eng.pos.x)
	var att_raise: int = 0
	var att_guard: int = 0
	var def_top: int = 0

	spatial_grid.query_into(eng.pos, 5.5, _query_buf, 0)
	for s: SoldierSim in _query_buf:
		if s.routing or s.mounted or s.stun_timer > 0.0:
			continue
		# Only ground-level attackers outside the wall can raise or guard the base of a ladder (SIM-06)
		if siege_layout.is_on_rampart(s.pos) or siege_layout.is_inside_courtyard(s.pos):
			continue
		var d2_att: float = s.pos.distance_squared_to(eng.pos)
		if d2_att <= raise_r2:
			att_raise += 1
		if d2_att <= guard_r2:
			att_guard += 1

	if eng.raised_progress >= 1.0:
		spatial_grid.query_into(top_pos, 3.8, _query_buf, 1)
		for s: SoldierSim in _query_buf:
			if s.routing or s.mounted or s.stun_timer > 0.0:
				continue
			if siege_layout.is_on_rampart(s.pos):
				def_top += 1

	eng.crew_count = att_raise

	if eng.raised_progress < 1.0:
		if att_raise >= 1:
			eng.raised_progress = minf(1.0, eng.raised_progress + dt / 2.4)
			if eng.raised_progress >= 1.0:
				eng.docked = true
				var lad_world: Vector3 = Vector3(eng.pos.x, siege_layout.wall_top_y, siege_layout.wall_front_z)
				push_event(recent_siege_events, {
					"type": "ladder_raised",
					"engine_id": eng.id,
					"name_zh": eng.name_zh,
					"pos": lad_world,
					"team": eng.team,
				})
				# Dispatch only squads that STILL hold an active climb intent for this ladder
				# (explicit stop/re-order clears pending_ladder_engine_id so orders are never overwritten).
				for asq in squads:
					if asq.pending_ladder_engine_id != eng.id:
						continue
					asq.pending_ladder_engine_id = -1
					if asq.get_fighting_count() > 0 and (asq.order == SquadSim.Order.MOVE or asq.order == SquadSim.Order.HOLD):
						asq.issue_move(Vector2(eng.pos.x, siege_layout.wall_center_z), Vector2(0.0, -1.0))
	else:
		# Defenders push ladder back down if zero attackers are within 5.0m AND >=2 defenders stand near top (<3.8m)
		if att_guard == 0 and def_top >= 2:
			eng.raised_progress = 0.0
			eng.docked = false
			var lad_world: Vector3 = Vector3(eng.pos.x, siege_layout.wall_top_y, siege_layout.wall_front_z)
			push_event(recent_siege_events, {
				"type": "ladder_pushed",
				"engine_id": eng.id,
				"name_zh": eng.name_zh,
				"pos": lad_world,
				"team": 1,
			})


func _step_siege_capture(dt: float) -> void:
	if siege_layout == null:
		return
	if not _grid_fresh_in_step:
		spatial_grid.rebuild(all_soldiers)
	if not siege_layout.can_capture_keep():
		_step_wall_capture(dt)
		return
	var cap_r: float = siege_layout.capture_radius
	var r2: float = cap_r * cap_r
	var flag_p: Vector2 = siege_layout.flag_pos
	var att_n: int = 0
	var def_n: int = 0
	spatial_grid.query_into(flag_p, cap_r + 1.0, _query_buf, -1)
	for s: SoldierSim in _query_buf:
		if s.routing:
			continue
		if s.pos.distance_squared_to(flag_p) <= r2:
			if s.team == 0:
				att_n += 1
			elif s.team == 1:
				def_n += 1

	siege_layout.capture_attacker_count = att_n
	siege_layout.capture_defender_count = def_n
	siege_layout.capture_contested = (att_n > 0 and def_n > 0)

	if att_n > 0 and def_n == 0:
		# The keep only falls once it is cleared: any standing defender in the zone halts the capture.
		siege_layout.capture_progress = minf(1.0, siege_layout.capture_progress + dt / siege_layout.capture_hold_seconds)
	elif def_n > att_n and siege_layout.capture_progress > 0.0:
		siege_layout.capture_progress = maxf(0.0, siege_layout.capture_progress - dt / siege_layout.capture_decay_seconds)


func _step_wall_capture(dt: float) -> void:
	for i in range(siege_layout.wall_objectives.size()):
		var objective: Dictionary = siege_layout.wall_objectives[i]
		var center: Vector2 = objective["center"] as Vector2
		var obj_r: float = float(objective["radius"])
		var radius_sq: float = obj_r * obj_r
		var attackers: int = 0
		var defenders: int = 0
		spatial_grid.query_into(center, obj_r + 1.0, _query_buf, -1)
		for soldier: SoldierSim in _query_buf:
			if soldier.routing or not siege_layout.is_on_rampart(soldier.pos):
				continue
			if soldier.pos.distance_squared_to(center) <= radius_sq:
				if soldier.team == 0:
					attackers += 1
				elif soldier.team == 1:
					defenders += 1
		var hold: float = siege_layout.wall_capture_progress[i]
		if attackers > defenders:
			hold = minf(1.0, hold + dt / float(objective["hold_seconds"]))
		else:
			hold = maxf(0.0, hold - dt / float(objective["decay_seconds"]))
		siege_layout.wall_capture_progress[i] = hold
		if hold >= 1.0:
			siege_layout.wall_taken = true
			push_event(recent_siege_events, {"type": "wall_taken", "pos": Vector3(center.x, siege_layout.wall_top_y, center.y), "team": 0})
			return


func has_rallyable_routing_squad(team: int) -> bool:
	for sq in squads:
		if sq.team == team and sq.can_rally():
			return true
	return false


func has_rally_capability(team: int) -> bool:
	## Player-controlled team 0 can always blow the Rally Horn during grace; AI/enemy teams
	## only get the grace window when they have a commander setup and rally capability ready/active.
	if team == 0 and not ai_controllers.has(0):
		return true
	if not bool(_team_has_commander_setup.get(team, false)):
		return false
	if get_skill_cooldown(team, "hold") <= 0.0 and ai_controllers.has(team):
		return true
	for sq in squads:
		if sq.team == team and sq.can_rally() and sq.hold_buff_timer > 0.0:
			return true
	return false


func is_empty_fort_capture_pending() -> bool:
	return _empty_fort_capture_pending


func get_empty_fort_surrender_remaining() -> float:
	if not _empty_fort_capture_pending:
		return 0.0
	var idle_lim: float = registry.get_battle_rule_float("empty_fort_surrender_seconds", 15.0) if registry != null else 15.0
	var max_lim: float = registry.get_battle_rule_float("empty_fort_max_seconds", 65.0) if registry != null else 65.0
	return maxf(0.0, minf(idle_lim - _empty_fort_idle_timer, max_lim - _empty_fort_total_timer))


func _update_rally_grace(team: int, fighting_count: int, dt: float) -> bool:
	var grace_lim: float = registry.get_battle_rule_float("rally_grace_seconds", 5.0) if registry != null else 5.0
	if fighting_count > 0:
		_rally_grace_timers[team] = 0.0
		return false
	if not has_rallyable_routing_squad(team) or not has_rally_capability(team):
		_rally_grace_timers[team] = grace_lim
		return false
	var next_t: float = float(_rally_grace_timers.get(team, 0.0)) + dt
	_rally_grace_timers[team] = next_t
	return next_t < grace_lim


func can_conclude_pursuit_victory() -> bool:
	## True only once EVERY remaining enemy on the field is permanently shattered (cannot rally),
	## no enemy reinforcements remain, and the player still has fighting troops.
	if battle_over or hold_battle_end:
		return false
	if siege_layout != null and siege_layout.has_wall_stage() and not siege_layout.wall_taken:
		return false
	if get_team_fighting_count(0) <= 0:
		return false
	if get_team_fighting_count(1) > 0 or has_pending_reinforcements(1):
		return false
	if has_rallyable_routing_squad(1):
		return false
	return get_team_alive_count(1) > 0


func conclude_pursuit_victory() -> bool:
	if not can_conclude_pursuit_victory():
		return false
	for sq in squads:
		if sq.team != 1:
			continue
		for s in sq.soldiers:
			if s.alive and not s.exited_map:
				s.exited_map = true
		sq.refresh_cache()
	_check_battle_end(0.0)
	return battle_over and winner_team == 0


func _check_battle_end(dt: float = 0.0) -> void:
	var size_limit: int = clampi(setup.battle_size_limit if setup != null else 600, 200, 1200)
	if hold_battle_end:
		# Staged tutorial holds victory open while enemy waves arrive, but still ends cleanly once every Team 0 soldier dies or exits the map (P2-12).
		var t0_hold_fight: int = get_team_fighting_count(0)
		if t0_hold_fight <= 0 and has_pending_reinforcements(0):
			var r0_h: int = maxi(1, size_limit - (t0_hold_fight + get_team_fighting_count(1)))
			_spawn_next_reinforcement_wave(0, r0_h)
		if get_team_alive_count(0) <= 0 and not has_pending_reinforcements(0):
			battle_over = true
			winner_team = 1
		return
	if siege_layout != null and siege_layout.capture_progress >= 1.0:
		_empty_fort_capture_pending = false
		battle_over = true
		winner_team = 0
		return
	if village_layout != null and village_layout.progress >= 1.0:
		battle_over = true
		winner_team = village_layout.attacker_team
		return
	var t0_fighting: int = get_team_fighting_count(0)
	var t1_fighting: int = get_team_fighting_count(1)
	if t0_fighting <= 0 and has_pending_reinforcements(0):
		var r0: int = maxi(1, size_limit - (t0_fighting + t1_fighting))
		_spawn_next_reinforcement_wave(0, r0)
		t0_fighting = get_team_fighting_count(0)
	if t1_fighting <= 0 and has_pending_reinforcements(1):
		var r1: int = maxi(1, size_limit - (t0_fighting + t1_fighting))
		_spawn_next_reinforcement_wave(1, r1)
		t1_fighting = get_team_fighting_count(1)
	# Require every soldier on the losing side to be dead or off-map (exited_map) before settling,
	# so routing squads always retain a genuine chance to rally and the winning side can pursue fleeing foes.
	var t0_alive: int = get_team_alive_count(0)
	var t1_alive: int = get_team_alive_count(1)
	var t0_gone: bool = (t0_alive <= 0 and not has_pending_reinforcements(0))
	var t1_gone: bool = (t1_alive <= 0 and not has_pending_reinforcements(1))
	if t0_gone and t1_gone:
		_empty_fort_capture_pending = false
		battle_over = true
		winner_team = -1
	elif t1_gone:
		# An empty town still requires capture when its objectives are reachable via a breach, raised ladder, or inside troops,
		# with a data-driven auto-surrender timeout so idle or obstructed attackers never hang forever (P1-12).
		if siege_layout != null and siege_layout.has_wall_stage():
			var outside_access: bool = siege_layout.is_gate_breached()
			for engine: SiegeEngineSim in siege_engines:
				if engine.alive and engine.kind == SiegeEngineSim.Kind.LADDER and engine.team == 0 and engine.is_ladder_raised():
					outside_access = true
					break
			var any_reachable: bool = false
			var actively_moving: bool = false
			for soldier: SoldierSim in all_soldiers:
				if soldier.team != 0 or not soldier.is_fighting() or soldier.mounted:
					continue
				if outside_access or siege_layout.is_inside_courtyard(soldier.pos) or siege_layout.is_on_rampart(soldier.pos):
					any_reachable = true
					if soldier.vel.length_squared() > 0.25:
						actively_moving = true
			if any_reachable:
				_empty_fort_capture_pending = true
				var cur_prog: float = (1.0 + siege_layout.capture_progress) if siege_layout.wall_taken else float(siege_layout.wall_capture_progress.max())
				var prog_advancing: bool = cur_prog > _empty_fort_prev_progress + 0.0001
				_empty_fort_prev_progress = cur_prog
				_empty_fort_total_timer += dt
				if prog_advancing or actively_moving:
					_empty_fort_idle_timer = 0.0
				else:
					_empty_fort_idle_timer += dt
				var idle_lim: float = registry.get_battle_rule_float("empty_fort_surrender_seconds", 15.0) if registry != null else 15.0
				var max_lim: float = registry.get_battle_rule_float("empty_fort_max_seconds", 65.0) if registry != null else 65.0
				if _empty_fort_idle_timer < idle_lim and _empty_fort_total_timer < max_lim:
					return
		_empty_fort_capture_pending = false
		battle_over = true
		winner_team = 0
	elif t0_gone:
		_empty_fort_capture_pending = false
		battle_over = true
		winner_team = 1
	else:
		_empty_fort_capture_pending = false
		_empty_fort_idle_timer = 0.0
		_empty_fort_total_timer = 0.0


func _update_post_battle_timers(dt: float) -> void:
	for s in all_soldiers:
		if not s.alive:
			s.death_time += dt
		s.hit_flash = maxf(0.0, s.hit_flash - dt * 4.0)
	_combat.step_projectiles(self, dt, false)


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
