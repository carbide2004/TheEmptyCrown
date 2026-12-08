class_name CombatResolver
extends RefCounted
## Pure headless-safe combat resolution subsystem for Calardia:
## cavalry charge impacts & pike bracing, melee attacks, unified ranged/thrown ballistics,
## projectile stepping, and armor/shield damage mitigation.

const GRAVITY: float = 18.0
const TERRAIN_ARC_CLEARANCE: float = 1.05
const LOFT_EULER_VY_COMP: float = 0.45 # Compensates 0.5 * GRAVITY * 0.05s symplectic Euler sag on lofted arcs
# Hard-counter pike brace threshold shared between CombatResolver and Tactical AI (AI-03)
const PIKE_BRACE_ANTI_CAV_THRESHOLD: float = 1.95
# Siege wall tuning (defender advantage; historically an assault needed several times the garrison)
const LADDER_ATTACK_MULT: float = 0.45 # melee dealt by a man still on the ladder
const LADDER_EXPOSED_MULT: float = 1.6 # melee taken by a man on the ladder
const RAMPART_MELEE_COVER_MULT: float = 0.75 # melee taken on the wall walk from attackers below it
const RAMPART_RANGED_COVER_MULT: float = 0.7 # frontal missiles that get past the merlons
const RANGED_SHOCK_CAP: float = 28.0 # morale shock missile hits alone can build up
const RAMPART_MERLON_BLOCK_CHANCE: float = 0.55 # frontal missiles from below stopped by the stonework


static func _ensure_cached(s: SoldierSim, sq: SquadSim) -> void:
	if not s.stats_cached and sq != null and not sq.unit_def.is_empty():
		s.cache_from_def(sq.unit_def)


func resolve_cavalry_charge_impact(world: Variant, attacker: SoldierSim, atk_sq: SquadSim, defender: SoldierSim) -> void:
	if not attacker.alive:
		return
	var def_sq: SquadSim = world.get_squad(defender.squad_id)
	if def_sq == null or not defender.alive:
		return
	_ensure_cached(attacker, atk_sq)
	_ensure_cached(defender, def_sq)

	var terrain: TerrainHeightField = world.terrain as TerrainHeightField
	var diff_pos: Vector2 = attacker.pos - defender.pos
	var overlapped: bool = diff_pos.length_squared() < 0.0001
	var to_attacker: Vector2 = defender.facing if overlapped else diff_pos.normalized()
	var dot_front: float = 1.0 if overlapped else defender.facing.dot(to_attacker)
	var def_anti_cav: float = defender.cached_anti_cav_mult
	var def_form_charge_res: float = float(def_sq.formation_def.get("charge_resist_mult", 1.0))

	# Hard counter: Frontal Braced Pikemen (anti_cavalry_mult >= PIKE_BRACE_ANTI_CAV_THRESHOLD) impale the charging horse!
	if def_sq.is_braced() and dot_front >= 0.15 and def_anti_cav >= PIKE_BRACE_ANTI_CAV_THRESHOLD:
		var def_atk: float = defender.cached_attack_damage
		var def_fatigue_mult: float = lerpf(1.0, SoldierSim.get_fatigue_melee_mult(defender.stamina), 0.5)
		var counter_raw: float = def_atk * def_anti_cav * (1.1 + attacker.charge_momentum * 0.95) * def_form_charge_res * def_fatigue_mult
		# A braced pike head meeting a galloping horse goes through mail and plate alike.
		var counter_ap: float = defender.cached_armor_pierce + 0.4
		apply_damage(world, defender, def_sq, attacker, atk_sq, counter_raw, counter_ap, false, false, 1.0)

		# Stop the horse cold and recoil backward
		var recoil_dir: Vector2 = to_attacker
		attacker.knockback += recoil_dir * 4.2
		attacker.vel *= 0.12
		attacker.charge_momentum = 0.0
		attacker.impact_cooldown = 1.6
		attacker.stamina = maxf(0.0, attacker.stamina - 4.0)
		defender.attack_lunge = 1.0
		defender.attack_dir = to_attacker
		defender.last_attack_kind = 0

		# Morale shock to the impaled cavalry squad
		var counter_shock: float = 5.0
		atk_sq.shock_penalty = minf(36.0, atk_sq.shock_penalty + counter_shock)

		var impact_world: Vector3 = Vector3(
			(attacker.pos.x + defender.pos.x) * 0.5,
			terrain.get_height(defender.pos.x, defender.pos.y) + 1.1,
			(attacker.pos.y + defender.pos.y) * 0.5
		)
		world.push_event(world.recent_charge_impacts, {
			"pos": impact_world,
			"dir": recoil_dir,
			"countered": true,
			"shock": counter_shock,
			"team": defender.team,
		})
		return

	# Unbraced or Flank/Rear Cavalry Charge: EXPLOSIVE IMPACT!
	# (Braced shield sergeants still blunt frontal shock and deal minor brace counter-damage)
	if def_sq.is_braced() and dot_front >= 0.35 and def_anti_cav >= 1.35:
		var brace_atk: float = defender.cached_attack_damage * def_anti_cav * 0.42
		apply_damage(world, defender, def_sq, attacker, atk_sq, brace_atk, defender.cached_armor_pierce, true, false, 1.0)
		if not attacker.alive:
			return
	var dir_mult: float = get_directional_multiplier(dot_front)
	var charge_bonus: float = attacker.cached_charge_bonus
	var form_charge_mult: float = float(atk_sq.formation_def.get("charge_damage_mult", 1.0))
	var buff_mult: float = 1.3 if atk_sq.charge_buff_timer > 0.0 else 1.0
	var fatigue_charge_dmg: float = lerpf(1.0, SoldierSim.get_fatigue_melee_mult(attacker.stamina), 0.65)
	var def_forest_cov: float = terrain.get_forest_cover(defender.pos.x, defender.pos.y) if terrain.has_forest_flag else 0.0
	var forest_charge_damp: float = lerpf(1.0, 0.75, def_forest_cov) if def_forest_cov >= 0.25 else 1.0
	var raw_dmg: float = charge_bonus * attacker.charge_momentum * form_charge_mult * dir_mult * buff_mult * fatigue_charge_dmg * forest_charge_damp
	# Reduce damage slightly if enemy is in dense shield_wall frontally
	if dot_front >= 0.35 and def_form_charge_res > 1.0:
		raw_dmg /= (1.0 + (def_form_charge_res - 1.0) * 0.55)
	# Even unbraced, a hedge of pike/spear points facing the horses blunts a frontal charge.
	if dot_front >= 0.35 and def_anti_cav >= 1.35:
		raw_dmg /= clampf(def_anti_cav * 0.8, 1.0, 1.9)

	var ap: float = attacker.cached_armor_pierce + 0.12
	apply_damage(world, attacker, atk_sq, defender, def_sq, raw_dmg, ap, dot_front >= 0.35, false, dir_mult)

	# Knockback proportional to mass ratio
	var atk_mass: float = attacker.cached_mass
	var def_mass: float = maxf(0.6, defender.cached_mass * def_form_charge_res)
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
	attacker.last_attack_kind = 0
	attacker.charge_momentum *= 0.32
	attacker.impact_cooldown = 1.2
	attacker.stamina = maxf(0.0, attacker.stamina - 3.5)

	var world_pos: Vector3 = Vector3(
		defender.pos.x,
		terrain.get_height(defender.pos.x, defender.pos.y) + 1.0,
		defender.pos.y
	)
	world.push_event(world.recent_charge_impacts, {
		"pos": world_pos,
		"dir": push_dir,
		"countered": false,
		"shock": shock,
		"team": attacker.team,
	})


func resolve_melee_attack(world: Variant, attacker: SoldierSim, atk_sq: SquadSim, defender: SoldierSim) -> bool:
	if not attacker.alive:
		return false
	var def_sq: SquadSim = world.get_squad(defender.squad_id)
	if def_sq == null or not defender.alive:
		return false
	_ensure_cached(attacker, atk_sq)
	_ensure_cached(defender, def_sq)

	var terrain: TerrainHeightField = world.terrain as TerrainHeightField
	var rng: RandomNumberGenerator = world.rng as RandomNumberGenerator
	var atk_is_ranged: bool = attacker.cached_is_ranged
	var diff_pos: Vector2 = attacker.pos - defender.pos
	var overlapped: bool = diff_pos.length_squared() < 0.0001
	var to_attacker: Vector2 = defender.facing if overlapped else diff_pos.normalized()
	var dot_front: float = 1.0 if overlapped else defender.facing.dot(to_attacker)
	var is_frontal: bool = dot_front >= 0.35
	# Romance Hero single-entity 360° martial awareness: does not suffer full formation 2.1x backstab
	var dir_mult: float = (1.0 if dot_front >= 0.35 else (1.10 if dot_front >= -0.35 else 1.18)) if defender.is_hero else get_directional_multiplier(dot_front)

	var base_dmg: float = attacker.cached_attack_damage
	if atk_is_ranged:
		# Ranged troops use sidearm daggers/swords in melee (weaker than primary ranged damage)
		base_dmg *= 0.52

	# Infantry opening charge impact (activates campaign infantry_charge_mult on Order.CHARGE / charge buff, SIM-13)
	if (
		not attacker.mounted
		and not atk_is_ranged
		and (atk_sq.order == SquadSim.Order.CHARGE or atk_sq.charge_buff_timer > 0.0)
		and attacker.impact_cooldown <= 0.0
	):
		var inf_charge_bonus: float = maxf(0.0, attacker.cached_charge_bonus)
		if inf_charge_bonus > 0.0:
			var form_chg_mult: float = float(atk_sq.formation_def.get("charge_damage_mult", 1.0))
			base_dmg += inf_charge_bonus * 0.45 * form_chg_mult
			attacker.impact_cooldown = 2.5

	# Anti-cavalry bonus in regular melee too (e.g., pikemen stabbing stuck horses)
	var atk_anti_cav: float = attacker.cached_anti_cav_mult
	if defender.mounted:
		base_dmg *= atk_anti_cav

	# Commander charge buff adds melee ferocity
	if atk_sq.charge_buff_timer > 0.0:
		base_dmg *= 1.25

	# Elevation melee bonus (slight uphill advantage)
	var dh: float = terrain.get_height(attacker.pos.x, attacker.pos.y) - terrain.get_height(defender.pos.x, defender.pos.y)
	if dh > 0.4:
		base_dmg *= (1.0 + clampf(dh * 0.05, 0.0, 0.15))

	# Fatigue melee penalty
	base_dmg *= SoldierSim.get_fatigue_melee_mult(attacker.stamina)

	# Siege walls: a man on a ladder fights one-handed and off balance; defenders on the wall walk
	# fight from behind crenellations against men below them.
	var siege: SiegeLayout = world.siege_layout as SiegeLayout
	if siege != null:
		base_dmg *= attacker.cached_siege_attack_mult
		if siege.is_climbing_ladder(attacker.pos):
			base_dmg *= LADDER_ATTACK_MULT
		if siege.is_climbing_ladder(defender.pos):
			base_dmg *= LADDER_EXPOSED_MULT
		elif siege.is_on_rampart(defender.pos) and not siege.is_on_rampart(attacker.pos):
			base_dmg *= RAMPART_MELEE_COVER_MULT

	# Mounted troops lose melee leverage inside dense forest woods
	if attacker.mounted and terrain.has_forest_flag:
		var atk_forest: float = terrain.get_forest_cover(attacker.pos.x, attacker.pos.y)
		if atk_forest >= 0.25:
			base_dmg *= lerpf(1.0, 0.78, atk_forest)

	var raw_dmg: float = base_dmg * dir_mult * rng.randf_range(0.9, 1.1)
	var ap: float = attacker.cached_armor_pierce
	# Polearms go for the horse, which wears far less armour than its rider.
	if defender.mounted and atk_anti_cav >= 1.8:
		ap += 0.25

	var blocked: bool = apply_damage(world, attacker, atk_sq, defender, def_sq, raw_dmg, ap, is_frontal, false, dir_mult, 0.0, true)

	# Romance Hero bounded melee cleave (unlocked at higher Martial stat; hits up to 1-2 extra adjacent foes)
	if atk_sq.is_hero_squad and not atk_is_ranged:
		var cleave_n: int = attacker.cached_cleave_targets
		if cleave_n > 0:
			var cleave_mult: float = attacker.cached_cleave_mult
			var cleave_r: float = attacker.cached_attack_range + 1.05
			var grid: SpatialHashGrid = world.spatial_grid as SpatialHashGrid
			var extras: Array[SoldierSim] = grid.find_nearby_enemies(attacker.pos, attacker.team, cleave_r, defender.id, cleave_n + 2, terrain, siege != null)
			var hit_extra: int = 0
			for ex in extras:
				if hit_extra >= cleave_n:
					break
				var ex_diff: Vector2 = ex.pos - attacker.pos
				var to_ex: Vector2 = attacker.facing if ex_diff.length_squared() < 0.0001 else ex_diff.normalized()
				if attacker.facing.dot(to_ex) < -0.15:
					continue
				var ex_sq: SquadSim = world.get_squad(ex.squad_id)
				if ex_sq == null:
					continue
				var ex_dot: float = 1.0 if ex_diff.length_squared() < 0.0001 else ex.facing.dot(-to_ex)
				apply_damage(world, attacker, atk_sq, ex, ex_sq, raw_dmg * cleave_mult, ap, ex_dot >= 0.35, false, 1.0)
				ex.knockback += to_ex * 1.4
				hit_extra += 1

	attacker.attack_lunge = 1.0
	attacker.attack_dir = attacker.facing if overlapped else -to_attacker
	attacker.last_attack_kind = 0
	attacker.stamina = maxf(0.0, attacker.stamina - 1.1)

	# Track flank/rear morale pressure (reduced on single-entity Romance Heroes)
	var flank_scale: float = 0.35 if defender.is_hero else 1.0
	if dot_front < -0.35:
		def_sq.rear_pressure = minf(2.0, def_sq.rear_pressure + 0.35 * flank_scale)
		def_sq.shock_penalty = minf(42.0, def_sq.shock_penalty + 2.2 * flank_scale)
	elif dot_front < 0.35:
		def_sq.flank_pressure = minf(2.0, def_sq.flank_pressure + 0.25 * flank_scale)
		def_sq.shock_penalty = minf(42.0, def_sq.shock_penalty + 1.1 * flank_scale)

	var mid_pos: Vector2 = attacker.pos.lerp(defender.pos, 0.65)
	var is_pike_or_lance: bool = attacker.mounted or atk_anti_cav >= SquadSim.PIKE_BRACE_MIN_REACH
	var hit_style: String = "cleave" if (atk_sq.is_hero_squad and not atk_is_ranged) else ("thrust" if is_pike_or_lance else "slash")
	world.push_event(world.recent_melee_hits, {
		"pos": Vector3(mid_pos.x, terrain.get_height(mid_pos.x, mid_pos.y) + (1.35 if attacker.mounted else 1.05), mid_pos.y),
		"dir": attacker.attack_dir,
		"blocked": blocked,
		"heavy": dir_mult >= 1.5 or attacker.mounted or atk_sq.is_hero_squad,
		"style": hit_style,
		"team": attacker.team,
	})
	return true


static func _pick_unengaged_soldier(target_sq: SquadSim, rng: RandomNumberGenerator) -> SoldierSim:
	var chosen: SoldierSim = null
	var seen: int = 0
	for ts in target_sq.soldiers:
		if ts.alive and not ts.exited_map and not ts.in_melee:
			seen += 1
			if seen == 1 or rng.randi_range(0, seen - 1) == 0:
				chosen = ts
	return chosen


static func solve_clear_flight_time(
	terrain: TerrainHeightField,
	start_pos: Vector3,
	end_2d: Vector2,
	end_y: float,
	base_flight_t: float,
	proj_speed: float,
	is_thrown: bool,
	is_arrow: bool
) -> float:
	## Computes the minimum flight time T >= base_flight_t so the parabolic trajectory
	## y(u) = lerp(y0, y1, u) + 0.5 * g * T^2 * u * (1 - u) clears intermediate hillsides/walls.
	## Returns -1.0 when terrain blocks even the weapon's steepest physically valid arc.
	var start_2d: Vector2 = Vector2(start_pos.x, start_pos.z)
	var horiz_dist: float = start_2d.distance_to(end_2d)
	if horiz_dist < 1.5:
		return base_flight_t

	var steps: int = clampi(int(ceil(horiz_dist / 4.5)), 4, 14)
	var y0: float = start_pos.y
	var max_t_sq: float = base_flight_t * base_flight_t

	for i: int in range(1, steps):
		var u: float = float(i) / float(steps)
		var d_u: float = u * horiz_dist
		if d_u < 1.2 or (horiz_dist - d_u) < 1.2:
			continue
		var px: float = lerpf(start_2d.x, end_2d.x, u)
		var pz: float = lerpf(start_2d.y, end_2d.y, u)
		var terrain_h: float = terrain.get_height(px, pz)
		var chord_y: float = lerpf(y0, end_y, u)
		var bulge: float = (terrain_h + TERRAIN_ARC_CLEARANCE) - chord_y
		if bulge > 0.0:
			var need_t_sq: float = (2.0 * bulge) / (GRAVITY * u * (1.0 - u))
			if need_t_sq > max_t_sq:
				max_t_sq = need_t_sq

	if max_t_sq <= base_flight_t * base_flight_t + 0.0001:
		return base_flight_t

	var req_t: float = sqrt(max_t_sq)
	var max_t: float = 2.2 if is_thrown else (3.2 if is_arrow else 2.4)
	var max_tan_pitch: float = 1.25 if is_thrown else (1.95 if is_arrow else 0.95)
	var max_speed_mult: float = 1.15 if is_thrown else (1.18 if is_arrow else 1.12)
	if req_t > max_t:
		return -1.0

	var vh: float = horiz_dist / req_t
	var vy: float = ((end_y - y0) + 0.5 * GRAVITY * req_t * req_t) / req_t
	if vy > vh * max_tan_pitch:
		return -1.0
	var v_total_sq: float = vh * vh + vy * vy
	var speed_cap: float = proj_speed * max_speed_mult
	if v_total_sq > speed_cap * speed_cap:
		return -1.0
	return req_t


static func has_clear_ballistic_arc(
	terrain: TerrainHeightField,
	shooter_2d: Vector2,
	target_2d: Vector2,
	proj_speed: float,
	is_thrown: bool,
	is_arrow: bool,
	shooter_mounted: bool = false,
	target_mounted: bool = false
) -> bool:
	var horiz_dist: float = shooter_2d.distance_to(target_2d)
	if horiz_dist < 1.5:
		return true
	var shooter_y: float = terrain.get_height(shooter_2d.x, shooter_2d.y)
	var target_y: float = terrain.get_height(target_2d.x, target_2d.y)
	var launch_offset_y: float = 1.42 if is_thrown else (1.75 if shooter_mounted else 1.35)
	var start_pos: Vector3 = Vector3(shooter_2d.x, shooter_y + launch_offset_y, shooter_2d.y)
	var aim_y: float = target_y + (1.45 if target_mounted else 1.05)
	var base_t: float = clampf(horiz_dist / maxf(1.0, proj_speed), 0.14 if is_thrown else 0.15, 2.2 if is_thrown else 2.8)
	return solve_clear_flight_time(terrain, start_pos, target_2d, aim_y, base_t, proj_speed, is_thrown, is_arrow) > 0.0


func try_launch_projectile(
	world: Variant,
	shooter: SoldierSim,
	sq: SquadSim,
	preferred_sq: SquadSim,
	is_thrown: bool
) -> bool:
	## Unified projectile launcher for bows/crossbows (is_thrown=false) and throwing axes/javelins (is_thrown=true).
	_ensure_cached(shooter, sq)
	var terrain: TerrainHeightField = world.terrain as TerrainHeightField
	var rng: RandomNumberGenerator = world.rng as RandomNumberGenerator

	var base_range: float = shooter.cached_thrown_range if is_thrown else shooter.cached_ranged_range
	var hg_skill_mult: float = shooter.cached_ranged_hg_mult
	var elev_range_mult: float = (0.9 if is_thrown else 1.6) * hg_skill_mult
	var elev_range_min: float = -2.5 if is_thrown else -4.0
	var elev_range_max: float = (6.0 if is_thrown else 12.0) * hg_skill_mult
	var min_range: float = 4.2 if is_thrown else 0.0
	var pref_slack: float = 3.5 if is_thrown else 5.0
	var shooter_y: float = terrain.get_height(shooter.pos.x, shooter.pos.y)
	var launch_offset_y: float = 1.42 if is_thrown else (1.75 if shooter.mounted else 1.35)
	var start_pos: Vector3 = Vector3(shooter.pos.x, shooter_y + launch_offset_y, shooter.pos.y)
	var proj_speed: float = shooter.cached_thrown_speed if is_thrown else shooter.cached_proj_speed
	var is_arrow: bool = (not is_thrown) and shooter.cached_is_arrow

	# Pick target squad + unengaged soldier whose trajectory can clear intermediate hillsides/walls
	var target_sq: SquadSim = null
	var target: SoldierSim = null
	var solved_flight_t: float = -1.0
	var base_flight_t: float = 0.15

	var pref_valid: bool = preferred_sq != null and preferred_sq.has_unengaged_targets() and (
		preferred_sq.get_fighting_count() > 0
		or (sq.pursue_routing and preferred_sq.get_alive_count() > 0)
	)
	if pref_valid:
		var pref_c: Vector2 = preferred_sq.get_centroid()
		var pref_dh: float = shooter_y - terrain.get_height(pref_c.x, pref_c.y)
		var eff_range: float = base_range + clampf(pref_dh * elev_range_mult, elev_range_min, elev_range_max)
		var d_pref: float = shooter.pos.distance_to(pref_c)
		if d_pref >= min_range and d_pref <= eff_range + pref_slack:
			var cand_pref: SoldierSim = _pick_unengaged_soldier(preferred_sq, rng)
			if cand_pref != null:
				var c_dist: float = shooter.pos.distance_to(cand_pref.pos)
				var c_base_t: float = clampf(c_dist / proj_speed, 0.14 if is_thrown else 0.15, 2.2 if is_thrown else 2.8)
				var c_aim_y: float = terrain.get_height(cand_pref.pos.x, cand_pref.pos.y) + (1.45 if cand_pref.mounted else 1.05)
				var c_t: float = solve_clear_flight_time(terrain, start_pos, cand_pref.pos, c_aim_y, c_base_t, proj_speed, is_thrown, is_arrow)
				if c_t > 0.0:
					target_sq = preferred_sq
					target = cand_pref
					base_flight_t = c_base_t
					solved_flight_t = c_t

	if target == null:
		var best_dist: float = INF
		for other_var in world.squads:
			var other: SquadSim = other_var as SquadSim
			if other.team == sq.team or other == preferred_sq or other.get_fighting_count() <= 0 or not other.has_unengaged_targets():
				continue
			var c: Vector2 = other.get_centroid()
			var dh: float = shooter_y - terrain.get_height(c.x, c.y)
			var eff_range: float = base_range + clampf(dh * elev_range_mult, elev_range_min, elev_range_max)
			var d: float = shooter.pos.distance_to(c)
			if d >= min_range and d <= eff_range and d < best_dist:
				var cand: SoldierSim = _pick_unengaged_soldier(other, rng)
				if cand != null:
					var c_dist2: float = shooter.pos.distance_to(cand.pos)
					var c_base_t2: float = clampf(c_dist2 / proj_speed, 0.14 if is_thrown else 0.15, 2.2 if is_thrown else 2.8)
					var c_aim_y2: float = terrain.get_height(cand.pos.x, cand.pos.y) + (1.45 if cand.mounted else 1.05)
					var c_t2: float = solve_clear_flight_time(terrain, start_pos, cand.pos, c_aim_y2, c_base_t2, proj_speed, is_thrown, is_arrow)
					if c_t2 > 0.0:
						best_dist = d
						target_sq = other
						target = cand
						base_flight_t = c_base_t2
						solved_flight_t = c_t2

	if target_sq == null or target == null or solved_flight_t <= 0.0:
		return false
	var to_t: Vector2 = target.pos - shooter.pos
	var horiz_dist: float = to_t.length()
	var target_y: float = terrain.get_height(target.pos.x, target.pos.y)
	var elev_range_bonus: float = clampf((shooter_y - target_y) * elev_range_mult, elev_range_min, elev_range_max)
	if is_thrown:
		var max_allowed: float = base_range + elev_range_bonus + 3.0
		if horiz_dist < 4.2 or horiz_dist > max_allowed:
			return false
	else:
		var max_ranged_allowed: float = base_range + elev_range_bonus + pref_slack + 3.0
		if horiz_dist < 2.0 or horiz_dist > max_ranged_allowed:
			return false

	var aim_dir: Vector2 = to_t / horiz_dist
	var move_thresh: float = 1.8 if is_thrown else 2.5
	var moving_shot: bool = shooter.vel.length_squared() > (move_thresh * move_thresh)
	if not moving_shot:
		shooter.facing = aim_dir

	var flight_t: float = solved_flight_t
	var loft_ratio: float = clampf((flight_t - base_flight_t) / maxf(0.25, base_flight_t), 0.0, 1.0)

	var accuracy: float = shooter.cached_thrown_accuracy if is_thrown else shooter.cached_ranged_accuracy
	var spread_rad: float = (1.0 - accuracy) * horiz_dist * (0.09 if is_thrown else 0.095)
	if moving_shot:
		spread_rad *= (1.14 if is_thrown else 1.18)
	if terrain.has_forest_flag and terrain.is_in_forest(shooter.pos.x, shooter.pos.y):
		spread_rad *= (1.15 if is_thrown else 1.18)
	if loft_ratio > 0.05:
		# Indirect high-arc volley over a crest is slightly less precise than direct line-of-sight fire
		spread_rad *= lerpf(1.0, 1.24, loft_ratio)
	var lead_factor: float = 0.62 if is_thrown else 0.68
	var aim_2d: Vector2 = target.pos + target.vel * (flight_t * lead_factor) + Vector2(
		rng.randf_range(-spread_rad, spread_rad),
		rng.randf_range(-spread_rad, spread_rad)
	)
	var aim_y: float = terrain.get_height(aim_2d.x, aim_2d.y) + (1.45 if target.mounted else 1.05)

	# Re-verify terrain clearance after target lead + spread so the final parabola still clears crests
	var final_t: float = solve_clear_flight_time(terrain, start_pos, aim_2d, aim_y, flight_t, proj_speed, is_thrown, is_arrow)
	if final_t > 0.0:
		flight_t = final_t
	var vx: float = (aim_2d.x - start_pos.x) / flight_t
	var vz: float = (aim_2d.y - start_pos.z) / flight_t
	var vy: float = ((aim_y - start_pos.y) + 0.5 * GRAVITY * flight_t * flight_t) / flight_t
	if flight_t > base_flight_t + 0.02:
		vy += LOFT_EULER_VY_COMP

	# High-ground ranged damage bonus
	var dh_elev: float = shooter_y - target_y
	var elev_mult: float = 1.0
	if dh_elev > 0.3:
		elev_mult = 1.0 + clampf((dh_elev / 3.0) * (0.12 if is_thrown else 0.15) * hg_skill_mult, 0.0, (0.30 if is_thrown else 0.45) * hg_skill_mult)
	elif dh_elev < -1.5:
		elev_mult = 0.92 if is_thrown else 0.90

	var p: ProjectileSim = ProjectileSim.new()
	p.id = world.allocate_projectile_id()
	p.pos = start_pos
	p.prev_pos = start_pos
	p.vel = Vector3(vx, vy, vz)
	p.team = sq.team
	p.source_squad_id = sq.id
	p.source_soldier_id = shooter.id
	p.launch_y = shooter_y

	if is_thrown:
		var weapon_kind: String = shooter.cached_thrown_kind
		if weapon_kind.is_empty():
			weapon_kind = sq.get_thrown_weapon_kind()
		if weapon_kind != "throwing_axe" and weapon_kind != "javelin":
			weapon_kind = "javelin"
		p.damage = shooter.cached_thrown_damage * elev_mult
		p.armor_pierce = shooter.cached_thrown_ap
		p.kind = weapon_kind
		if weapon_kind == "throwing_axe":
			p.shield_pen = 0.22
			p.anti_cavalry_mult = 1.0
			p.spin_rate = 14.0
		else:
			p.shield_pen = 0.14
			p.anti_cavalry_mult = 1.32
			p.spin_rate = 0.0
		shooter.thrown_ammo = maxi(0, shooter.thrown_ammo - 1)
		shooter.stamina = maxf(0.0, shooter.stamina - 2.2)
		shooter.recent_fire_timer = 1.1
		shooter.attack_lunge = 1.0
		shooter.last_attack_kind = 2
	else:
		p.damage = shooter.cached_ranged_damage * elev_mult
		p.armor_pierce = shooter.cached_armor_pierce
		p.kind = "arrow" if shooter.cached_is_arrow else "bolt"
		shooter.ammo = maxi(0, shooter.ammo - 1)
		shooter.stamina = maxf(0.0, shooter.stamina - 2.0)
		shooter.recent_fire_timer = 1.6
		shooter.attack_lunge = 1.0
		shooter.last_attack_kind = 1

	world.projectiles.append(p)
	world.push_event(world.recent_ranged_shots, {"pos": start_pos, "kind": p.kind})
	shooter.attack_dir = aim_dir
	return true


func step_projectiles(world: Variant, dt: float, allow_damage: bool = true) -> void:
	var terrain: TerrainHeightField = world.terrain as TerrainHeightField
	var siege_layout: SiegeLayout = world.siege_layout as SiegeLayout
	var spatial: SpatialHashGrid = world.spatial_grid as SpatialHashGrid
	var rng: RandomNumberGenerator = world.rng as RandomNumberGenerator
	var has_forest: bool = terrain.has_forest_flag

	var kept: Array[ProjectileSim] = []
	for p_var in world.projectiles:
		var p: ProjectileSim = p_var as ProjectileSim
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

		var ground_y: float = terrain.get_height(p.pos.x, p.pos.z)

		# Check soldier collision along prev_pos -> pos segment with per-soldier ground elevation check (SIM-05)
		var hit_soldier: SoldierSim = null
		if allow_damage:
			var max_g: float = maxf(ground_y, terrain.get_height(p.prev_pos.x, p.prev_pos.z))
			if siege_layout != null:
				max_g = maxf(max_g, siege_layout.wall_top_y)
			if minf(p.prev_pos.y, p.pos.y) <= max_g + 2.55:
				hit_soldier = spatial.check_projectile_hit(p, terrain)

		if hit_soldier != null:
			var def_sq: SquadSim = world.get_squad(hit_soldier.squad_id)
			var src_sq: SquadSim = world.get_squad(p.source_squad_id)
			var src_soldier: SoldierSim = world.soldier_by_id.get(p.source_soldier_id, null) as SoldierSim
			if def_sq != null:
				_ensure_cached(hit_soldier, def_sq)
				var def_ground_y: float = terrain.get_height(hit_soldier.pos.x, hit_soldier.pos.y)
				var incoming_2d: Vector2 = Vector2(-p.vel.x, -p.vel.z).normalized()
				# Forest canopy cover intercepts incoming bolts/arrows and softens glancing hits
				var def_forest_cov: float = terrain.get_forest_cover(hit_soldier.pos.x, hit_soldier.pos.y) if has_forest else 0.0
				if def_forest_cov >= 0.25 and rng.randf() < (0.35 * def_forest_cov):
					world.push_event(world.recent_melee_hits, {
						"pos": p.pos,
						"dir": -incoming_2d,
						"blocked": true,
						"canopy_blocked": true,
						"ranged": true,
						"heavy": false,
						"team": p.team,
					})
					p.alive = false
					continue

				var dot_front: float = hit_soldier.facing.dot(incoming_2d)
				var is_frontal: bool = dot_front >= 0.25
				# Merlons: most missiles fired up at the wall walk strike stone, not the man behind it.
				if siege_layout != null and is_frontal and siege_layout.is_on_rampart(hit_soldier.pos) \
						and p.launch_y < def_ground_y - 1.0 and rng.randf() < RAMPART_MERLON_BLOCK_CHANCE:
					world.push_event(world.recent_melee_hits, {
						"pos": p.pos,
						"dir": -incoming_2d,
						"blocked": true,
						"ranged": true,
						"heavy": false,
						"team": p.team,
					})
					p.alive = false
					continue
				var dir_mult: float = 1.0 if is_frontal else (1.35 if dot_front >= -0.35 else 1.6)
				var ranged_vuln: float = float(def_sq.formation_def.get("ranged_vuln_mult", 1.0))
				var raw_dmg: float = p.damage * dir_mult * ranged_vuln
				if hit_soldier.mounted and p.anti_cavalry_mult > 1.0:
					raw_dmg *= p.anti_cavalry_mult
				if def_forest_cov >= 0.25:
					raw_dmg *= lerpf(1.0, 0.82, def_forest_cov)
				# Siege rampart crenellations cover the wall walk against frontal missiles
				if siege_layout != null and is_frontal and siege_layout.is_on_rampart(hit_soldier.pos):
					raw_dmg *= RAMPART_RANGED_COVER_MULT
				# Plunging fire + throwing-weapon shield penetration partially bypasses frontal shields
				var dh_plunge: float = p.launch_y - def_ground_y
				var plunge_shield_pen: float = clampf((dh_plunge - 3.0) / 10.0 * 0.14, 0.0, 0.14) if dh_plunge > 3.0 else 0.0
				var total_shield_pen: float = plunge_shield_pen + p.shield_pen
				var hp_before: float = hit_soldier.hp
				var blocked: bool = apply_damage(world, src_soldier, src_sq, hit_soldier, def_sq, raw_dmg, p.armor_pierce, is_frontal, true, dir_mult, total_shield_pen)
				if not blocked:
					var shock_add: float = 1.8 if p.kind == "throwing_axe" else (1.5 if p.kind == "javelin" else 1.2)
					# Morale shock scales with how much the hit actually hurt: a bolt glancing off plate
					# barely shakes armoured knights, while one that guts a levy is as frightening as ever.
					var max_hp: float = hit_soldier.cached_base_hp
					var hurt: float = (hp_before - hit_soldier.hp) / max_hp
					shock_add *= clampf(hurt / 0.16, 0.3, 1.4)
					# Missiles alone can shake a squad but not break fresh troops (melee/casualty shock can go higher).
					if def_sq.shock_penalty < RANGED_SHOCK_CAP:
						def_sq.shock_penalty = minf(RANGED_SHOCK_CAP, def_sq.shock_penalty + shock_add)
				world.push_event(world.recent_melee_hits, {
					"pos": p.pos,
					"dir": -incoming_2d,
					"blocked": blocked,
					"ranged": true,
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

	world.projectiles = kept


func apply_damage(
	world: Variant,
	attacker: SoldierSim,
	_atk_sq: SquadSim,
	defender: SoldierSim,
	def_sq: SquadSim,
	raw_damage: float,
	armor_pierce: float,
	is_frontal: bool,
	is_ranged: bool,
	_dir_mult: float,
	plunge_shield_pen: float = 0.0,
	allow_hero_evasion: bool = false
) -> bool:
	if not defender.alive:
		return false
	_ensure_cached(defender, def_sq)

	var rng: RandomNumberGenerator = world.rng as RandomNumberGenerator
	var form_def_mult: float = float(def_sq.formation_def.get("defense_mult", 1.0))
	if def_sq.hold_buff_timer > 0.0:
		form_def_mult *= 1.25

	# Romance Hero melee evasion/parry against surrounding crowd blows (does not apply to arrows or braced pikes)
	if allow_hero_evasion and defender.is_hero and not is_ranged:
		var hero_evasion: float = clampf(0.16 + float(defender.cached_cleave_targets) * 0.14, 0.16, 0.58)
		if attacker != null and attacker.is_hero:
			hero_evasion *= 0.50
		if rng.randf() < hero_evasion:
			defender.hit_flash = 0.35
			return true

	# Frontal Shield Block check (Romance Heroes also guard flanks/rear at 65% effectiveness in melee)
	var shield_block: float = defender.cached_shield_block
	var hero_melee_guard: bool = defender.is_hero and not is_ranged and not is_frontal
	if (is_frontal or hero_melee_guard) and shield_block > 0.01:
		var guard_scale: float = 0.65 if hero_melee_guard else 1.0
		var effective_block: float = clampf(shield_block * guard_scale * (0.85 + 0.25 * form_def_mult) - plunge_shield_pen, 0.0, 0.85)
		if is_ranged:
			if rng.randf() < effective_block:
				defender.hit_flash = 0.35
				return true
		else:
			if rng.randf() < effective_block * 0.45:
				defender.hit_flash = 0.35
				return true
			raw_damage *= (1.0 - effective_block * 0.38)

	# Armor + Armor Pierce calculation
	var armor: float = defender.cached_armor * clampf(form_def_mult, 0.8, 1.45)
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


static func get_directional_multiplier(dot_front: float) -> float:
	if dot_front >= 0.35:
		return 1.0
	elif dot_front >= -0.35:
		return 1.5
	else:
		return 2.1
