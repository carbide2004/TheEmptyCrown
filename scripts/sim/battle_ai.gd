class_name BattleAI
extends RefCounted
## Tactical AI Commander for Greystone Republic (or any AI-controlled team).
## Core doctrine:
## 1. Deploy ranged sharpshooters on high ground in loose formation.
## 2. Screen ranged with heavy shield sergeants in shield_wall; counter-engage when enemy closes.
## 3. Dynamically pivot pikemen to intercept flanking enemy cavalry head-on (braced anti-cav!).
## 4. Trigger commander abilities (Hold the Line / Charge) at decisive moments.

var team: int = 1
var decision_interval: float = 0.65
var _timer: float = 0.2
var _ranged_anchors: Dictionary = {} # squad_id -> Vector2


func _init(p_team: int = 1) -> void:
	team = p_team


func update(world: Variant, dt: float) -> void:
	_timer -= dt
	if _timer > 0.0:
		return
	_timer = decision_interval

	var own_ranged: Array[SquadSim] = []
	var own_pikes: Array[SquadSim] = []
	var own_infantry: Array[SquadSim] = []
	var own_cavalry: Array[SquadSim] = []

	var enemy_all: Array[SquadSim] = []
	var enemy_cav: Array[SquadSim] = []
	var enemy_ranged: Array[SquadSim] = []
	var enemy_infantry: Array[SquadSim] = []

	for sq_var in world.squads:
		var sq: SquadSim = sq_var as SquadSim
		if sq.get_fighting_count() <= 0:
			continue
		if sq.team == team:
			if sq.is_mounted():
				own_cavalry.append(sq)
			elif sq.is_ranged() and sq.has_ammo():
				own_ranged.append(sq)
			elif float(sq.unit_def.get("anti_cavalry_mult", 1.0)) >= 1.8:
				own_pikes.append(sq)
			else:
				own_infantry.append(sq)
		else:
			enemy_all.append(sq)
			if sq.is_mounted():
				enemy_cav.append(sq)
			elif sq.is_ranged():
				enemy_ranged.append(sq)
			else:
				enemy_infantry.append(sq)

	if enemy_all.is_empty():
		return

	# Compute enemy center of mass
	var enemy_center: Vector2 = Vector2.ZERO
	for esq in enemy_all:
		enemy_center += esq.get_centroid()
	enemy_center /= float(enemy_all.size())

	# Preferred defensive Z band (North for team 1, South for team 0)
	var home_z_sign: float = -1.0 if team == 1 else 1.0
	var z_min: float = -52.0 if team == 1 else 10.0
	var z_max: float = -10.0 if team == 1 else 52.0

	# 1. Ranged Sharpshooters: take high ground crest, kite back if enemy melee gets too close
	var ranged_center: Vector2 = Vector2.ZERO
	for rsq in own_ranged:
		if not _ranged_anchors.has(rsq.id):
			var crest: Vector2 = world.terrain.find_high_ground_near(rsq.get_centroid(), 16.0, z_min, z_max)
			_ranged_anchors[rsq.id] = crest

		var anchor: Vector2 = _ranged_anchors[rsq.id] as Vector2
		var nearest_enemy: SquadSim = _find_nearest_squad(rsq.get_centroid(), enemy_all)
		var face_dir: Vector2 = (nearest_enemy.get_centroid() - rsq.get_centroid()).normalized()
		if face_dir.length_squared() < 0.001:
			face_dir = Vector2(0.0, -home_z_sign)

		var dist_threat: float = rsq.get_centroid().distance_to(nearest_enemy.get_centroid())
		if dist_threat < 12.0 and not rsq.engaged_in_melee:
			# Step back toward home edge behind screen
			var retreat_pos: Vector2 = world.terrain.clamp_position(rsq.get_centroid() - face_dir * 10.0, 9.0)
			if rsq.formation_id != "loose":
				rsq.set_formation("loose", world.registry.get_formation("loose"))
			rsq.issue_move(retreat_pos, face_dir)
		elif dist_threat > 48.0 and world.elapsed_time > 22.0:
			# Advance slightly toward ridge edge if enemy stays out of crossbow range
			var advance_pos: Vector2 = world.terrain.clamp_position(rsq.get_centroid().lerp(nearest_enemy.get_centroid(), 0.28), 9.0)
			rsq.issue_move(advance_pos, face_dir)
		else:
			if rsq.formation_id != "loose":
				rsq.set_formation("loose", world.registry.get_formation("loose"))
			if rsq.get_centroid().distance_to(anchor) > 4.0:
				rsq.issue_move(anchor, face_dir)
			else:
				rsq.target_facing = face_dir
				rsq.order = SquadSim.Order.HOLD
		ranged_center += rsq.get_centroid()

	if not own_ranged.is_empty():
		ranged_center /= float(own_ranged.size())
	else:
		ranged_center = Vector2(0.0, home_z_sign * 26.0)

	# 2. Shield Sergeants (Main Line): screen ranged units in shield_wall, engage close threats
	var screen_idx: int = 0
	for isq in own_infantry:
		var nearest_e: SquadSim = _find_nearest_squad(isq.get_centroid(), enemy_all)
		var dist_e: float = isq.get_centroid().distance_to(nearest_e.get_centroid())
		var to_e: Vector2 = (nearest_e.get_centroid() - isq.get_centroid()).normalized()

		if isq.engaged_in_melee or dist_e < 15.0:
			if isq.formation_id != "shield_wall":
				isq.set_formation("shield_wall", world.registry.get_formation("shield_wall"))
			isq.issue_attack(nearest_e.id, false)
		elif own_ranged.is_empty() or (dist_e > 44.0 and world.elapsed_time > 25.0):
			# No ranged left or stalemate: advance steadily to engage
			if isq.formation_id != "shield_wall":
				isq.set_formation("shield_wall", world.registry.get_formation("shield_wall"))
			isq.issue_attack(nearest_e.id, false)
		else:
			# Screen 12m in front of ranged center, spaced left/right
			var to_enemy_center: Vector2 = (enemy_center - ranged_center).normalized()
			var right_vec: Vector2 = Vector2(-to_enemy_center.y, to_enemy_center.x)
			var lateral: float = (float(screen_idx) - float(own_infantry.size() - 1) * 0.5) * 21.0
			var screen_pos: Vector2 = ranged_center + to_enemy_center * 13.0 + right_vec * lateral
			screen_pos = world.terrain.clamp_position(screen_pos, 9.0)
			if isq.formation_id != "shield_wall":
				isq.set_formation("shield_wall", world.registry.get_formation("shield_wall"))
			if isq.get_centroid().distance_to(screen_pos) > 3.5:
				isq.issue_move(screen_pos, to_e)
			else:
				isq.target_pos = screen_pos
				isq.target_facing = to_e
				isq.order = SquadSim.Order.HOLD
				isq.assign_slots_to_soldiers()
		screen_idx += 1

	# 3. Pikemen: Anti-cavalry interceptors! Pivot and brace directly facing approaching cavalry
	var pike_idx: int = 0
	for psq in own_pikes:
		if not enemy_cav.is_empty():
			# Pick the enemy cavalry squad closest to this pikeman squad (or threatening our flank)
			var target_cav: SquadSim = _find_nearest_squad(psq.get_centroid(), enemy_cav)
			var cav_pos: Vector2 = target_cav.get_centroid()
			var protect_anchor: Vector2 = ranged_center if not own_ranged.is_empty() else Vector2(0.0, home_z_sign * 20.0)
			var dist_cav: float = psq.get_centroid().distance_to(cav_pos)
			var face_cav: Vector2 = (cav_pos - psq.get_centroid()).normalized()

			if psq.formation_id != "line":
				psq.set_formation("line", world.registry.get_formation("line"))

			if dist_cav < 18.0:
				# BRACE! Hold ground facing straight into the incoming knights without shuffling slots!
				var already_aligned: bool = (
					psq.order == SquadSim.Order.HOLD
					and psq.target_facing.dot(face_cav) >= 0.85
				)
				if not already_aligned:
					psq.target_pos = psq.get_centroid()
					psq.target_facing = face_cav
					psq.order = SquadSim.Order.HOLD
					psq.assign_slots_to_soldiers()
				else:
					psq.target_facing = face_cav
					psq.order = SquadSim.Order.HOLD
			else:
				# Position along the intercept line between enemy cavalry and our vulnerable ranged/flank
				var intercept_dir: Vector2 = (cav_pos - protect_anchor).normalized()
				var intercept_pos: Vector2 = protect_anchor + intercept_dir * clampf(protect_anchor.distance_to(cav_pos) * 0.45, 13.0, 26.0)
				# Slight lateral offset if multiple pike squads target same cavalry
				var side_vec: Vector2 = Vector2(-intercept_dir.y, intercept_dir.x)
				intercept_pos += side_vec * ((float(pike_idx) - float(own_pikes.size() - 1) * 0.5) * 9.0)
				intercept_pos = world.terrain.clamp_position(intercept_pos, 9.0)
				var face_from_intercept: Vector2 = (cav_pos - intercept_pos).normalized()
				if psq.get_centroid().distance_to(intercept_pos) > 3.5:
					psq.issue_move(intercept_pos, face_from_intercept)
				else:
					psq.target_pos = intercept_pos
					psq.target_facing = face_from_intercept
					psq.order = SquadSim.Order.HOLD
					psq.assign_slots_to_soldiers()
		else:
			# No enemy cavalry left -> flank or attack nearest enemy infantry/ranged
			var target_e: SquadSim = _find_nearest_squad(psq.get_centroid(), enemy_all)
			if psq.formation_id != "line":
				psq.set_formation("line", world.registry.get_formation("line"))
			psq.issue_attack(target_e.id, false)
		pike_idx += 1

	# 4. AI Cavalry (if any in custom setups): flank toward enemy ranged or rear
	for csq in own_cavalry:
		var target_pool: Array[SquadSim] = enemy_ranged if not enemy_ranged.is_empty() else enemy_all
		var target_e: SquadSim = _find_nearest_squad(csq.get_centroid(), target_pool)
		if csq.formation_id != "wedge":
			csq.set_formation("wedge", world.registry.get_formation("wedge"))
		csq.issue_attack(target_e.id, true)

	# 5. AI Commander Skills
	var low_morale_engaged: bool = false
	var any_engaged: bool = false
	for sq_var in world.squads:
		var sq: SquadSim = sq_var as SquadSim
		if sq.team == team and sq.get_fighting_count() > 0:
			if sq.engaged_in_melee:
				any_engaged = true
				if sq.morale < 58.0:
					low_morale_engaged = true
	if low_morale_engaged:
		world.trigger_commander_skill(team, "hold")
	elif any_engaged and world.elapsed_time > 18.0:
		world.trigger_commander_skill(team, "charge")


func _find_nearest_squad(origin: Vector2, candidates: Array[SquadSim]) -> SquadSim:
	var best: SquadSim = candidates[0]
	var best_d2: float = origin.distance_squared_to(best.get_centroid())
	for i in range(1, candidates.size()):
		var d2: float = origin.distance_squared_to(candidates[i].get_centroid())
		if d2 < best_d2:
			best_d2 = d2
			best = candidates[i]
	return best
