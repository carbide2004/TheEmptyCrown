class_name BattleAI
extends RefCounted
## Tactical AI Commander for Greystone Republic (or any AI-controlled team).
## Field doctrine:
## 1. Deploy ranged sharpshooters on high ground in loose formation.
## 2. Screen ranged with heavy shield sergeants in shield_wall; counter-engage when enemy closes.
## 3. Dynamically pivot pikemen to intercept flanking enemy cavalry head-on (braced anti-cav!).
## 4. Trigger commander abilities (Hold the Line / Charge) at decisive moments.
## Siege doctrine (when world.siege_layout != null):
## - Defenders hold battlements with sharpshooters, block West/East ladder landing zones with
##   shield sergeants (pushing back uncontested ladders), and guard inner stairs & Keep Flag with pikemen.

var team: int = 1
var decision_interval: float = 0.65
var _timer: float = 0.2
var _ranged_anchors: Dictionary = {} # squad_id -> Vector2
var _ramp_anchors: Dictionary = {} # squad_id -> Vector2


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

	# Branch into Siege AI when a SiegeLayout is active
	if world.siege_layout != null:
		if team == 1:
			_update_siege_defense(world, own_ranged, own_pikes, own_infantry, own_cavalry, enemy_all, enemy_cav)
		else:
			_update_siege_assault(world, own_ranged, own_pikes, own_infantry, own_cavalry, enemy_all)
		_trigger_commander_skills(world)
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
	_trigger_commander_skills(world)


func _update_siege_defense(
	world: Variant,
	own_ranged: Array[SquadSim],
	own_pikes: Array[SquadSim],
	own_infantry: Array[SquadSim],
	own_cavalry: Array[SquadSim],
	enemy_all: Array[SquadSim],
	_enemy_cav: Array[SquadSim]
) -> void:
	var siege: SiegeLayout = world.siege_layout as SiegeLayout

	# Classify attacker threats across Courtyard, West Rampart/Ladders, and East Rampart/Ladders
	var courtyard_enemies: Array[SquadSim] = []
	var west_wall_enemies: Array[SquadSim] = []
	var east_wall_enemies: Array[SquadSim] = []

	for esq in enemy_all:
		var ec: Vector2 = esq.get_centroid()
		if siege.is_inside_courtyard(ec):
			courtyard_enemies.append(esq)
		elif ec.y <= -8.0 and ec.x < -5.0:
			west_wall_enemies.append(esq)
		elif ec.y <= -8.0 and ec.x > 5.0:
			east_wall_enemies.append(esq)

	# 1. Sharpshooters: hold elevated battlements behind crenellations, rain AP bolts down!
	for rsq in own_ranged:
		var rpos: Vector2 = rsq.get_centroid()
		if not _ranged_anchors.has(rsq.id):
			_ranged_anchors[rsq.id] = Vector2(clampf(rpos.x, -14.0, 14.0), siege.wall_center_z)
		var post: Vector2 = _ranged_anchors[rsq.id] as Vector2
		var nearest_e: SquadSim = _find_nearest_squad(rpos, enemy_all)
		var face_dir: Vector2 = (nearest_e.get_centroid() - rpos).normalized()
		if face_dir.length_squared() < 0.001:
			face_dir = Vector2(0.0, 1.0)

		if rsq.formation_id != "line":
			rsq.set_formation("line", world.registry.get_formation("line"))

		var e_pos: Vector2 = nearest_e.get_centroid()
		var enemy_on_same_wall: bool = (
			siege.is_on_rampart(e_pos)
			and (e_pos.x * rpos.x > 0.0)
			and rpos.distance_to(e_pos) < 8.5
		)
		if enemy_on_same_wall and not rsq.engaged_in_melee:
			var fallback_pt: Vector2 = Vector2(11.0 if rpos.x >= 0.0 else -11.0, -33.0)
			rsq.issue_move(fallback_pt, Vector2(0.0, 1.0))
		elif rpos.distance_to(post) > 3.5 and siege.is_on_rampart(rpos):
			rsq.issue_move(post, face_dir)
		else:
			rsq.target_facing = face_dir
			rsq.order = SquadSim.Order.HOLD

	# 2. Shield Sergeants: hold West & East ladder landing zones, push back uncontested raised ladders!
	for isq in own_infantry:
		var ipos: Vector2 = isq.get_centroid()
		if not _ramp_anchors.has(isq.id):
			var ramp_x: float = siege.west_ramp_center_x if ipos.x < 0.0 else siege.east_ramp_center_x
			_ramp_anchors[isq.id] = Vector2(ramp_x, -17.6)
		var choke: Vector2 = _ramp_anchors[isq.id] as Vector2
		var is_west: bool = choke.x < 0.0
		var wing_threats: Array[SquadSim] = west_wall_enemies if is_west else east_wall_enemies

		if isq.formation_id != "shield_wall":
			isq.set_formation("shield_wall", world.registry.get_formation("shield_wall"))

		# Priority A: Attackers actually on this rampart wing or cresting its ladders
		if not wing_threats.is_empty():
			var threat: SquadSim = _find_nearest_squad(ipos, wing_threats)
			var tpos: Vector2 = threat.get_centroid()
			var face_t: Vector2 = (tpos - ipos).normalized()
			if ipos.distance_to(tpos) < 9.0 and tpos.y <= -12.5:
				isq.issue_attack(threat.id, false)
			elif ipos.distance_to(choke) > 3.2:
				isq.issue_move(choke, Vector2(0.0, 1.0))
			else:
				isq.target_pos = choke
				isq.target_facing = face_t if face_t.length_squared() > 0.001 else Vector2(0.0, 1.0)
				isq.order = SquadSim.Order.HOLD
				isq.assign_slots_to_soldiers()
		# Priority B: Step onto an uncontested raised ladder top on this wing to push it back down!
		elif siege.is_wing_ladder_raised(is_west):
			var start_i: int = 0 if is_west else 2
			var lad_x: float = siege.ladder_xs[start_i] if siege.ladder_raised[start_i] else siege.ladder_xs[start_i + 1]
			var lad_top: Vector2 = Vector2(lad_x, -16.0)
			if ipos.distance_to(lad_top) > 2.0:
				isq.issue_move(lad_top, Vector2(0.0, 1.0))
			else:
				isq.target_pos = lad_top
				isq.target_facing = Vector2(0.0, 1.0)
				isq.order = SquadSim.Order.HOLD
		# Priority C: Courtyard intruders when this rampart wing is clear
		elif not courtyard_enemies.is_empty():
			var intruder: SquadSim = _find_nearest_squad(ipos, courtyard_enemies)
			isq.issue_attack(intruder.id, false)
		else:
			if ipos.distance_to(choke) > 3.2:
				isq.issue_move(choke, Vector2(0.0, 1.0))
			else:
				isq.target_pos = choke
				isq.target_facing = Vector2(0.0, 1.0)
				isq.order = SquadSim.Order.HOLD
				isq.assign_slots_to_soldiers()

	# 3. Pikemen: guard the symmetric inner courtyard stairs & Courtyard Keep Flag!
	var pike_idx: int = 0
	for psq in own_pikes:
		var ppos: Vector2 = psq.get_centroid()
		if psq.formation_id != "line":
			psq.set_formation("line", world.registry.get_formation("line"))

		var desired_post: Vector2 = Vector2(0.0, -28.0) if pike_idx == 0 else Vector2(0.0, -34.5)
		var desired_face: Vector2 = Vector2(0.0, 1.0)
		var handled: bool = false

		if not courtyard_enemies.is_empty():
			var tgt: SquadSim = _find_nearest_squad(ppos, courtyard_enemies)
			psq.issue_attack(tgt.id, false)
			handled = true
		elif pike_idx == 0 and not west_wall_enemies.is_empty() and east_wall_enemies.is_empty():
			desired_post = Vector2(siege.west_ramp_center_x, -28.6)
		elif pike_idx == 0 and not east_wall_enemies.is_empty() and west_wall_enemies.is_empty():
			desired_post = Vector2(siege.east_ramp_center_x, -28.6)

		if not handled:
			if ppos.distance_to(desired_post) > 3.2:
				psq.issue_move(desired_post, desired_face)
			else:
				psq.target_pos = desired_post
				psq.target_facing = desired_face
				psq.order = SquadSim.Order.HOLD
				psq.assign_slots_to_soldiers()
		pike_idx += 1

	# 4. Any defending cavalry counter-charges courtyard intruders
	for csq in own_cavalry:
		if not courtyard_enemies.is_empty():
			var tgt: SquadSim = _find_nearest_squad(csq.get_centroid(), courtyard_enemies)
			csq.issue_attack(tgt.id, true)


func _update_siege_assault(
	world: Variant,
	own_ranged: Array[SquadSim],
	own_pikes: Array[SquadSim],
	own_infantry: Array[SquadSim],
	own_cavalry: Array[SquadSim],
	enemy_all: Array[SquadSim]
) -> void:
	## Attacker AI (used when Team 0 AI is enabled in headless automated siege tests).
	## Raises West & East Assault Ladders, storms the battlements, descends the inner stairs,
	## and seizes the Courtyard Keep Flag!
	var siege: SiegeLayout = world.siege_layout as SiegeLayout
	var west_ladders: Array[SiegeEngineSim] = []
	var east_ladders: Array[SiegeEngineSim] = []
	for eng_var in world.siege_engines:
		var eng: SiegeEngineSim = eng_var as SiegeEngineSim
		if not eng.alive or eng.team != team or eng.kind != SiegeEngineSim.Kind.LADDER:
			continue
		if eng.pos.x < 0.0:
			west_ladders.append(eng)
		else:
			east_ladders.append(eng)

	# 1. Crossbowmen advance to effective suppression range toward wall defenders;
	#    if all friendly melee squads are gone, join the assault so no stalemate occurs!
	var no_melee_left: bool = own_infantry.is_empty() and own_pikes.is_empty()
	for rsq in own_ranged:
		var rpos: Vector2 = rsq.get_centroid()
		var nearest_e: SquadSim = _find_nearest_squad(rpos, enemy_all)
		var epos: Vector2 = nearest_e.get_centroid()
		if no_melee_left:
			if siege.is_inside_courtyard(rpos):
				rsq.issue_attack(nearest_e.id, false)
			elif siege.is_any_ladder_raised():
				rsq.issue_move(siege.flag_pos, Vector2(0.0, -1.0))
			elif not west_ladders.is_empty():
				world.command_squad_to_engine(rsq.id, west_ladders[0].id)
			elif not east_ladders.is_empty():
				world.command_squad_to_engine(rsq.id, east_ladders[0].id)
		else:
			var desired_r: Vector2 = Vector2(clampf(epos.x * 0.65, -20.0, 20.0), 6.0)
			var face_e: Vector2 = (epos - rpos).normalized()
			if face_e.length_squared() < 0.001:
				face_e = Vector2(0.0, -1.0)
			if rpos.distance_to(desired_r) > 3.5:
				rsq.issue_move(desired_r, face_e)
			else:
				rsq.target_facing = face_e
				rsq.order = SquadSim.Order.HOLD

	# 2. Any mounted units wait outside the sealed castle walls
	for csq in own_cavalry:
		csq.order = SquadSim.Order.HOLD

	# 3. Infantry & Pikes: raise West/East ladders, clear battlements, descend inner stairs to Keep Flag!
	var melee_squads: Array[SquadSim] = []
	melee_squads.append_array(own_infantry)
	melee_squads.append_array(own_pikes)

	for msq in melee_squads:
		var mpos: Vector2 = msq.get_centroid()
		if siege.is_inside_courtyard(mpos):
			var tgt: SquadSim = _find_nearest_squad(mpos, enemy_all)
			if mpos.distance_to(tgt.get_centroid()) < 14.0 and siege.is_inside_courtyard(tgt.get_centroid()):
				msq.issue_attack(tgt.id, false)
			else:
				msq.issue_move(siege.flag_pos, Vector2(0.0, -1.0))
			continue

		if siege.is_on_rampart(mpos):
			var tgt: SquadSim = _find_nearest_squad(mpos, enemy_all)
			var tpos: Vector2 = tgt.get_centroid()
			if siege.is_on_rampart(tpos) and (mpos.x * tpos.x > 0.0) and mpos.distance_to(tpos) < 16.0:
				msq.issue_attack(tgt.id, false)
			else:
				msq.issue_move(siege.flag_pos, Vector2(0.0, -1.0))
			continue

		# South of wall: assign to West or East wing ladders
		var go_west: bool = mpos.x < 0.0
		var wing_lads: Array[SiegeEngineSim] = west_ladders if go_west else east_ladders
		if not siege.is_wing_ladder_raised(go_west) and not wing_lads.is_empty():
			var best_lad: SiegeEngineSim = wing_lads[0]
			var best_d: float = mpos.distance_to(best_lad.pos)
			for i in range(1, wing_lads.size()):
				var d: float = mpos.distance_to(wing_lads[i].pos)
				if d < best_d:
					best_d = d
					best_lad = wing_lads[i]
			world.command_squad_to_engine(msq.id, best_lad.id)
		else:
			msq.issue_move(siege.flag_pos, Vector2(0.0, -1.0))


func _trigger_commander_skills(world: Variant) -> void:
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
