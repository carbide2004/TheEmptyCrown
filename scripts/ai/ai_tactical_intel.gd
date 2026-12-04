class_name AITacticalIntel
extends RefCounted
## Pure read-only battlefield intelligence snapshot (tactical blackboard) for BattleAI.
## Classifies forces, evaluates threats/focus-fire priority, terrain quality,
## flanking corridors, and siege sector pressure without mutating simulation state.

var team: int = 1
var own_all: Array[SquadSim] = []
var own_ranged: Array[SquadSim] = []
var own_horse_archers: Array[SquadSim] = []
var own_pikes: Array[SquadSim] = []
var own_shield_inf: Array[SquadSim] = []
var own_shock_inf: Array[SquadSim] = []
var own_infantry: Array[SquadSim] = [] # shield_inf + shock_inf combined
var own_cavalry: Array[SquadSim] = []
var own_commander: SquadSim = null

# Full-team awareness (includes player squads when allied_only=true so allied AI coordinates without commanding them, AI-06)
var team_all: Array[SquadSim] = []
var team_ranged: Array[SquadSim] = []
var team_horse_archers: Array[SquadSim] = []

var enemy_all: Array[SquadSim] = []
var enemy_cav: Array[SquadSim] = []
var enemy_horse_archers: Array[SquadSim] = []
var enemy_ranged: Array[SquadSim] = []
var enemy_pikes: Array[SquadSim] = []
var enemy_infantry: Array[SquadSim] = []
var enemy_routing_rallyable: Array[SquadSim] = []
var enemy_commander: SquadSim = null

var own_center: Vector2 = Vector2.ZERO
var enemy_center: Vector2 = Vector2.ZERO
var front_dir: Vector2 = Vector2(0.0, 1.0) # From own army toward enemy army
var right_vec: Vector2 = Vector2(-1.0, 0.0)
var main_line_engaged: bool = false
var own_fighting_total: int = 0
var enemy_fighting_total: int = 0
var _facing_cache: Dictionary = {} # squad id -> Vector2 (average soldier facing)


static func build(world: Variant, p_team: int, allied_only: bool = false) -> AITacticalIntel:
	var intel: AITacticalIntel = AITacticalIntel.new()
	intel.team = p_team
	var team_pos_sum: Vector2 = Vector2.ZERO
	var enemy_pos_sum: Vector2 = Vector2.ZERO

	for sq_var in world.squads:
		var sq: SquadSim = sq_var as SquadSim
		var fighting: int = sq.get_fighting_count()
		if fighting <= 0:
			if sq.team != p_team and sq.can_rally():
				intel.enemy_routing_rallyable.append(sq)
			continue

		if sq.team == p_team:
			# Always record team-wide battlefield state (AI-06)
			intel.team_all.append(sq)
			intel.own_fighting_total += fighting
			team_pos_sum += sq.get_centroid()
			if sq.is_commander_squad and (intel.own_commander == null or (allied_only and sq.is_allied_ai)):
				intel.own_commander = sq
			if sq.is_horse_archer() and sq.has_ammo():
				intel.team_horse_archers.append(sq)
			elif sq.is_ranged() and not sq.is_mounted() and sq.has_ammo():
				intel.team_ranged.append(sq)
			if sq.engaged_in_melee and not sq.is_ranged() and not sq.is_mounted():
				intel.main_line_engaged = true

			# Only append controllable squads to own_* lists so allied AI never commands player squads
			if allied_only and not sq.is_allied_ai:
				continue
			intel.own_all.append(sq)

			if sq.is_horse_archer() and sq.has_ammo():
				intel.own_horse_archers.append(sq)
			elif sq.is_mounted():
				intel.own_cavalry.append(sq)
			elif sq.is_ranged() and sq.has_ammo():
				intel.own_ranged.append(sq)
			elif sq.get_effective_anti_cavalry() >= CombatResolver.PIKE_BRACE_ANTI_CAV_THRESHOLD:
				intel.own_pikes.append(sq)
			else:
				intel.own_infantry.append(sq)
				if sq.get_effective_shield_block() >= 0.35:
					intel.own_shield_inf.append(sq)
				else:
					intel.own_shock_inf.append(sq)
		else:
			intel.enemy_all.append(sq)
			intel.enemy_fighting_total += fighting
			enemy_pos_sum += sq.get_centroid()
			if sq.is_commander_squad:
				intel.enemy_commander = sq

			if sq.is_horse_archer() and sq.has_ammo():
				intel.enemy_horse_archers.append(sq)
				intel.enemy_ranged.append(sq)
			elif sq.is_mounted():
				intel.enemy_cav.append(sq)
			elif sq.is_ranged() and sq.has_ammo():
				intel.enemy_ranged.append(sq)
			elif sq.get_effective_anti_cavalry() >= CombatResolver.PIKE_BRACE_ANTI_CAV_THRESHOLD:
				intel.enemy_pikes.append(sq)
				intel.enemy_infantry.append(sq)
			else:
				intel.enemy_infantry.append(sq)

	var default_fwd: Vector2 = Vector2(0.0, 1.0 if p_team == 1 else -1.0)
	if not intel.team_all.is_empty():
		intel.own_center = team_pos_sum / float(intel.team_all.size())
	if not intel.enemy_all.is_empty():
		intel.enemy_center = enemy_pos_sum / float(intel.enemy_all.size())

	# The battle axis is anchored on the foot armies when they exist: fast-moving horsemen must not
	# swing it around (that made "stage on the flank" points chase the cavalry in circles).
	var own_axis: Vector2 = foot_center(intel.team_all, intel.own_center)
	var enemy_axis: Vector2 = foot_center(intel.enemy_all, intel.enemy_center)
	var diff: Vector2 = enemy_axis - own_axis
	intel.front_dir = diff.normalized() if diff.length_squared() > 1.0 else default_fwd
	intel.right_vec = Vector2(-intel.front_dir.y, intel.front_dir.x)
	return intel


static func foot_center(squads: Array[SquadSim], fallback: Vector2) -> Vector2:
	var sum: Vector2 = Vector2.ZERO
	var n: int = 0
	for sq in squads:
		if not sq.is_mounted():
			sum += sq.get_centroid()
			n += 1
	return sum / float(n) if n > 0 else fallback


func find_nearest_squad(origin: Vector2, candidates: Array[SquadSim]) -> SquadSim:
	if candidates.is_empty():
		return null
	var best: SquadSim = candidates[0]
	var best_d2: float = origin.distance_squared_to(best.get_centroid())
	for i in range(1, candidates.size()):
		var d2: float = origin.distance_squared_to(candidates[i].get_centroid())
		if d2 < best_d2:
			best_d2 = d2
			best = candidates[i]
	return best


func predict_squad_pos(sq: SquadSim, lead_sec: float) -> Vector2:
	var sum_vel: Vector2 = Vector2.ZERO
	var count: int = 0
	for s in sq.soldiers:
		if s.alive and not s.exited_map and not s.routing:
			sum_vel += s.vel
			count += 1
	var avg_vel: Vector2 = (sum_vel / float(count)) if count > 0 else Vector2.ZERO
	return sq.get_centroid() + avg_vel * lead_sec


func is_near_braced_pikes(pos: Vector2, radius: float) -> bool:
	var r2: float = radius * radius
	for psq in enemy_pikes:
		if psq.is_braced() and psq.get_centroid().distance_squared_to(pos) <= r2:
			return true
	return false


func is_segment_blocked_by_pikes(a: Vector2, b: Vector2, clearance: float = 11.0, ignore_id: int = -1) -> bool:
	var ab: Vector2 = b - a
	var ab_len2: float = ab.length_squared()
	if ab_len2 < 1.0:
		return is_near_braced_pikes(b, clearance)
	var c2: float = clearance * clearance
	for psq in enemy_pikes:
		if psq.get_fighting_count() < 4 or psq.id == ignore_id:
			continue
		var pp: Vector2 = psq.get_centroid()
		var t: float = clampf((pp - a).dot(ab) / ab_len2, 0.02, 0.96)
		var closest: Vector2 = a + ab * t
		if pp.distance_squared_to(closest) <= c2:
			# Any unengaged or front-facing pikeman squad along the charge corridor is lethal to horses
			if not psq.engaged_in_melee or psq.is_braced() or psq.target_facing.dot((a - pp).normalized()) >= 0.0:
				return true
	return false


func pick_focus_fire_target(
	shooter_sq: SquadSim,
	world: Variant,
	focus_skill: int,
	prefer_anti_cav: bool = false
) -> SquadSim:
	## Evaluates enemy squads in or near effective range and returns the highest-value target.
	if enemy_all.is_empty() or focus_skill <= 0:
		return null

	var terrain: TerrainHeightField = world.terrain as TerrainHeightField
	var s_pos: Vector2 = shooter_sq.get_centroid()
	var s_y: float = terrain.get_height(s_pos.x, s_pos.y)
	var base_range: float = float(shooter_sq.unit_def.get("attack_range", 36.0))
	if prefer_anti_cav and shooter_sq.has_thrown_weapon() and not shooter_sq.is_ranged():
		base_range = shooter_sq.get_effective_thrown_range()
	var ap: float = float(shooter_sq.unit_def.get("armor_pierce", 0.35))

	var best: SquadSim = null
	var best_score: float = -INF
	for esq in enemy_all:
		if not esq.has_unengaged_targets():
			continue
		var e_pos: Vector2 = esq.get_centroid()
		var dh: float = s_y - terrain.get_height(e_pos.x, e_pos.y)
		var eff_range: float = base_range + clampf(dh * 1.6, -4.0, 12.0)
		var dist: float = s_pos.distance_to(e_pos)
		if dist > eff_range + 4.5:
			continue

		var shield: float = esq.get_effective_shield_block()
		var armor: float = esq.get_effective_armor()
		var score: float = 50.0 - dist * 0.45

		# Penalize frontal shield wall; reward flanking shots into shield side/rear
		var to_shooter: Vector2 = (s_pos - e_pos).normalized()
		var dot_front: float = esq.target_facing.dot(to_shooter)
		var shielded_front: bool = (dot_front >= 0.25 and shield >= 0.35)
		if shielded_front:
			score -= shield * (22.0 if focus_skill == 1 else 46.0)
		elif dot_front < 0.15 and focus_skill >= 2:
			score += 20.0 # Enfilade / rear fire bypasses shields!

		# Armor efficiency: high-AP crossbows melt heavy armor; low-AP bows punish unarmored/ranged
		if ap < 0.35:
			score -= armor * 0.45
		elif focus_skill >= 2 and armor >= 30.0 and not shielded_front:
			score += 12.0

		# Role priority: winning the ranged duel & deleting unshielded pikemen wins battles!
		if esq.is_ranged() and esq.has_ammo():
			score += 14.0 if focus_skill == 1 else (28.0 if focus_skill == 2 else 36.0)
		elif esq.is_mounted():
			if prefer_anti_cav:
				score += 38.0
			elif focus_skill >= 2 and dist < 26.0:
				score += 22.0
		elif esq.get_effective_anti_cavalry() >= CombatResolver.PIKE_BRACE_ANTI_CAV_THRESHOLD and not own_cavalry.is_empty() and focus_skill >= 2:
			score += 28.0

		# Wavering / low-morale execution (Tier 4 & 5 force chain routs!)
		if focus_skill >= 3:
			if esq.morale < 46.0:
				score += (46.0 - esq.morale) * 1.35
			if esq.is_commander_squad and not shielded_front:
				score += 16.0
			if esq.engaged_in_melee and not shielded_front:
				score += 12.0

		if score > best_score:
			best_score = score
			best = esq

	return best


func pick_best_flank_side(
	cav_pos: Vector2,
	target_pos: Vector2,
	world: Variant,
	terrain_skill: int
) -> float:
	## Returns +1.0 (right flank) or -1.0 (left flank) choosing the clearest corridor around pikes & hazards.
	var terrain: TerrainHeightField = world.terrain as TerrainHeightField
	var best_side: float = 1.0
	var best_score: float = -INF

	for side in [-1.0, 1.0]:
		var mid_pt: Vector2 = cav_pos.lerp(target_pos, 0.5) + right_vec * (side * 22.0)
		var clamped: Vector2 = terrain.clamp_position(mid_pt, 8.0)
		var score: float = 0.0
		# Prefer the flank we're already closer to
		score -= cav_pos.distance_to(clamped) * 0.45
		# Penalize cramped map edge
		if absf(mid_pt.x) > 58.0 or absf(mid_pt.y) > 58.0:
			score -= 22.0
		# Strongly avoid enemy pikemen on that flank
		for psq in enemy_pikes:
			var d_pike: float = clamped.distance_to(psq.get_centroid())
			if d_pike < 24.0:
				score -= (24.0 - d_pike) * 2.2
		# Terrain awareness: avoid dense forest and river for cavalry flanks
		if terrain_skill >= 2:
			if terrain.is_in_water(clamped.x, clamped.y):
				score -= 18.0
			score -= terrain.get_forest_cover(clamped.x, clamped.y) * 26.0
		if score > best_score:
			best_score = score
			best_side = side

	return best_side


func find_tactical_ranged_position(
	rsq: SquadSim,
	world: Variant,
	z_min: float,
	z_max: float,
	terrain_skill: int
) -> Vector2:
	var terrain: TerrainHeightField = world.terrain as TerrainHeightField
	var origin: Vector2 = rsq.get_centroid()
	# Keep search radius tight (13m) so archers open fire quickly without marching away from battle!
	var search_r: float = 13.0 if terrain_skill >= 3 else 15.0
	var best_pos: Vector2 = terrain.find_high_ground_near(origin, search_r, z_min, z_max)
	if terrain_skill < 3:
		return best_pos

	var best_score: float = _score_ranged_spot(terrain, best_pos, origin)
	for r_step in range(1, 4):
		var rad: float = float(r_step) * 4.0
		for a_i in range(8):
			var ang: float = TAU * float(a_i) / 8.0
			var cand: Vector2 = terrain.clamp_position(origin + Vector2(cos(ang), sin(ang)) * rad, 9.0)
			if cand.y < z_min or cand.y > z_max:
				continue
			if terrain.is_in_water(cand.x, cand.y):
				continue
			var sc: float = _score_ranged_spot(terrain, cand, origin)
			if sc > best_score:
				best_score = sc
				best_pos = cand
	return best_pos


func _score_ranged_spot(terrain: TerrainHeightField, pos: Vector2, origin: Vector2) -> float:
	var h: float = terrain.get_height(pos.x, pos.y)
	var cover: float = terrain.get_forest_cover(pos.x, pos.y)
	var dist_pen: float = origin.distance_to(pos) * 0.28
	return h * 1.45 + cover * 1.4 - dist_pen


func find_best_shatter_target(origin: Vector2, max_dist: float) -> SquadSim:
	var best: SquadSim = null
	var best_d: float = max_dist
	for rsq in enemy_routing_rallyable:
		var d: float = origin.distance_to(rsq.get_centroid())
		if d < best_d:
			best_d = d
			best = rsq
	return best


# ---------------------------------------------------------------------------
# Helpers for the field doctrine
# ---------------------------------------------------------------------------

func own_melee_foot() -> Array[SquadSim]:
	var out: Array[SquadSim] = []
	out.append_array(own_infantry)
	out.append_array(own_pikes)
	return out


func team_melee_foot() -> Array[SquadSim]:
	var out: Array[SquadSim] = []
	for sq in team_all:
		if not sq.is_mounted() and not (sq.is_ranged() and sq.has_ammo()):
			out.append(sq)
	return out


static func ranged_power(sq: SquadSim) -> float:
	## Rough missile damage output per second (zero once the quivers are empty).
	if sq.is_mixed:
		var total_rp: float = 0.0
		for s in sq.soldiers:
			if s.is_active() and s.ammo > 0:
				var sd: Dictionary = s.unit_def if not s.unit_def.is_empty() else sq.unit_def
				total_rp += float(sd.get("attack_damage", 20.0)) / maxf(0.4, float(sd.get("attack_cooldown", 2.0)))
		return total_rp
	if not sq.has_ammo():
		return 0.0
	var dmg: float = float(sq.unit_def.get("attack_damage", 20.0))
	var cd: float = maxf(0.4, float(sq.unit_def.get("attack_cooldown", 2.0)))
	return float(sq.get_fighting_count()) * dmg / cd


static func combat_value(sq: SquadSim) -> float:
	## Lanchester-style fighting worth: men x toughness x damage output (melee or missile).
	if sq.is_mixed:
		var sum_val: float = 0.0
		for s in sq.soldiers:
			if not s.is_active():
				continue
			var su: Dictionary = s.unit_def if not s.unit_def.is_empty() else sq.unit_def
			var s_tough: float = float(su.get("hp", 100.0)) * (1.0 + float(su.get("armor", 15.0)) / 40.0)
			var s_dps: float = float(su.get("attack_damage", 15.0)) / maxf(0.4, float(su.get("attack_cooldown", 1.2)))
			if s.mounted:
				s_dps += float(su.get("charge_bonus", 0.0)) * 0.25
			sum_val += sqrt(s_tough * s_dps)
		return sum_val * clampf(sq.morale / 70.0, 0.4, 1.3)
	var u: Dictionary = sq.unit_def
	var tough: float = float(u.get("hp", 100.0)) * (1.0 + float(u.get("armor", 15.0)) / 40.0)
	var dps: float = float(u.get("attack_damage", 15.0)) / maxf(0.4, float(u.get("attack_cooldown", 1.2)))
	if sq.is_mounted():
		dps += float(u.get("charge_bonus", 0.0)) * 0.25
	return float(sq.get_fighting_count()) * sqrt(tough * dps) * clampf(sq.morale / 70.0, 0.4, 1.3)


func get_squad_facing(sq: SquadSim) -> Vector2:
	## Average facing of the squad's fighting soldiers: unlike target_facing this follows a squad
	## that has turned to fight someone, so flank/rear checks match what CombatResolver sees.
	if _facing_cache.has(sq.id):
		return _facing_cache[sq.id] as Vector2
	var sum: Vector2 = Vector2.ZERO
	for s in sq.soldiers:
		if s.alive and not s.exited_map and not s.routing:
			sum += s.facing
	var f: Vector2 = sum.normalized() if sum.length_squared() > 0.01 else sq.target_facing
	_facing_cache[sq.id] = f
	return f


func any_enemy_in_range(shooter_sq: SquadSim, world: Variant, frac: float) -> bool:
	var terrain: TerrainHeightField = world.terrain as TerrainHeightField
	var s_pos: Vector2 = shooter_sq.get_centroid()
	var s_y: float = terrain.get_height(s_pos.x, s_pos.y)
	var base_range: float = float(shooter_sq.unit_def.get("attack_range", 36.0))
	for esq in enemy_all:
		if not esq.has_unengaged_targets():
			continue
		var e_pos: Vector2 = esq.get_centroid()
		var dh: float = s_y - terrain.get_height(e_pos.x, e_pos.y)
		var eff: float = (base_range + clampf(dh * 1.6, -4.0, 12.0)) * frac
		if s_pos.distance_to(e_pos) <= eff:
			return true
	return false


func pick_ranged_target(shooter_sq: SquadSim, world: Variant, focus_skill: int, focus_counts: Dictionary) -> SquadSim:
	## Expected-kill-value targeting: models the same shield/armor/facing/formation maths as CombatResolver,
	## then weights by how much removing that squad helps (enemy missiles, cavalry, wavering morale).
	if enemy_all.is_empty() or focus_skill <= 0:
		return null
	if focus_skill <= 1:
		return pick_focus_fire_target(shooter_sq, world, 1, false)
	var terrain: TerrainHeightField = world.terrain as TerrainHeightField
	var s_pos: Vector2 = shooter_sq.get_centroid()
	var s_y: float = terrain.get_height(s_pos.x, s_pos.y)
	var udef: Dictionary = shooter_sq.unit_def
	var base_range: float = float(udef.get("attack_range", 36.0))
	var dmg: float = float(udef.get("attack_damage", 20.0))
	var ap: float = float(udef.get("armor_pierce", 0.35))
	var acc: float = float(udef.get("ranged_accuracy", 0.72))

	var best: SquadSim = null
	var best_score: float = -INF
	for esq in enemy_all:
		if not esq.has_unengaged_targets():
			continue
		var e_pos: Vector2 = esq.get_centroid()
		var dh: float = s_y - terrain.get_height(e_pos.x, e_pos.y)
		var eff_range: float = base_range + clampf(dh * 1.6, -4.0, 12.0)
		var dist: float = s_pos.distance_to(e_pos)
		if dist > eff_range + 3.0:
			continue
		var edef: Dictionary = esq.unit_def
		var to_shooter: Vector2 = (s_pos - e_pos).normalized()
		var dot_front: float = get_squad_facing(esq).dot(to_shooter)
		var frontal: bool = dot_front >= 0.25
		var dir_mult: float = 1.0 if frontal else (1.35 if dot_front >= -0.35 else 1.6)
		var form_def_mult: float = float(esq.formation_def.get("defense_mult", 1.0))
		var block: float = 0.0
		if frontal:
			block = clampf(esq.get_effective_shield_block() * (0.85 + 0.25 * form_def_mult), 0.0, 0.85)
		var armor: float = esq.get_effective_armor() * clampf(form_def_mult, 0.8, 1.45)
		var armor_factor: float = 100.0 / (100.0 + armor * (1.0 - clampf(ap, 0.0, 0.92)) * 1.85)
		var vuln: float = float(esq.formation_def.get("ranged_vuln_mult", 1.0))
		var elev: float = 1.0 + clampf((dh / 3.0) * 0.15, 0.0, 0.45) if dh > 0.3 else 1.0
		var per_hit: float = dmg * dir_mult * vuln * armor_factor * elev * (1.0 - block)
		if terrain.get_forest_cover(e_pos.x, e_pos.y) >= 0.25:
			per_hit *= 0.7
		# Hit probability falls with distance (spread grows linearly) and bigger/looser formations soak misses
		var spread: float = (1.0 - acc) * dist * 0.095
		var hit_p: float = clampf(1.0 / (1.0 + spread * 0.55), 0.2, 1.0)
		var kills: float = per_hit * hit_p / maxf(30.0, float(edef.get("hp", 100.0)))

		var value: float = 1.0
		if esq.is_ranged() and esq.has_ammo():
			value += 0.55 # winning the missile duel compounds
		if esq.is_mounted():
			value += 0.35
			if esq.get_centroid().distance_to(own_center) < 28.0:
				value += 0.35
		if focus_skill >= 3:
			if esq.morale < 50.0:
				value += (50.0 - esq.morale) / 50.0 * 0.9
			if esq.engaged_in_melee:
				value += 0.25 # keeps pressure where our infantry already fights
			if esq.is_commander_squad and esq.has_living_commander():
				value += 0.2
			if esq.get_effective_anti_cavalry() >= CombatResolver.PIKE_BRACE_ANTI_CAV_THRESHOLD and not own_cavalry.is_empty():
				value += 0.25
		if focus_skill >= 4:
			# concentrate volleys: two squads on one target break it far sooner than two half-hurt squads
			value += 0.18 * float(mini(2, int(focus_counts.get(esq.id, 0))))
		var score: float = kills * value - maxf(0.0, dist - eff_range) * 0.02
		if score > best_score:
			best_score = score
			best = esq
	return best
