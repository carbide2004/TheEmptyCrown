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
var _ha_orbit_signs: Dictionary = {} # squad_id -> float (+1.0 or -1.0)


func _init(p_team: int = 1) -> void:
	team = p_team


func update(world: Variant, dt: float) -> void:
	_timer -= dt
	if _timer > 0.0:
		return
	_timer = decision_interval

	var own_ranged: Array[SquadSim] = []
	var own_horse_archers: Array[SquadSim] = []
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
			if sq.is_horse_archer() and sq.has_ammo():
				own_horse_archers.append(sq)
			elif sq.is_mounted():
				own_cavalry.append(sq)
			elif sq.is_ranged() and sq.has_ammo():
				own_ranged.append(sq)
			elif float(sq.unit_def.get("anti_cavalry_mult", 1.0)) >= 1.8:
				own_pikes.append(sq)
			else:
				own_infantry.append(sq)
		else:
			enemy_all.append(sq)
			if sq.is_mounted() and not (sq.is_horse_archer() and sq.has_ammo()):
				enemy_cav.append(sq)
			elif sq.is_ranged():
				enemy_ranged.append(sq)
			else:
				enemy_infantry.append(sq)

	if enemy_all.is_empty():
		return

	# Branch into Siege AI or Field AI
	if world.siege_layout != null:
		if team == 1:
			_update_siege_defense(world, own_ranged, own_horse_archers, own_pikes, own_infantry, own_cavalry, enemy_all)
		else:
			_update_siege_assault(world, own_ranged, own_horse_archers, own_pikes, own_infantry, own_cavalry, enemy_all)
	else:
		_update_field_battle(world, own_ranged, own_horse_archers, own_pikes, own_infantry, own_cavalry, enemy_all, enemy_cav, enemy_ranged, enemy_infantry)

	_trigger_commander_skills(world)


func _update_field_battle(
	world: Variant,
	own_ranged: Array[SquadSim],
	own_horse_archers: Array[SquadSim],
	own_pikes: Array[SquadSim],
	own_infantry: Array[SquadSim],
	own_cavalry: Array[SquadSim],
	enemy_all: Array[SquadSim],
	enemy_cav: Array[SquadSim],
	enemy_ranged: Array[SquadSim],
	enemy_infantry: Array[SquadSim]
) -> void:
	var enemy_center: Vector2 = Vector2.ZERO
	for esq in enemy_all:
		enemy_center += esq.get_centroid()
	enemy_center /= float(enemy_all.size())

	var home_z_sign: float = -1.0 if team == 1 else 1.0
	var z_min: float = -52.0 if team == 1 else 10.0
	var z_max: float = -10.0 if team == 1 else 52.0

	# 1. Ranged Sharpshooters: take high ground crest, kite back if enemy melee gets too close
	var ranged_center: Vector2 = Vector2.ZERO
	for rsq in own_ranged:
		if not _ranged_anchors.has(rsq.id):
			_ranged_anchors[rsq.id] = world.terrain.find_high_ground_near(rsq.get_centroid(), 16.0, z_min, z_max)

		var anchor: Vector2 = _ranged_anchors[rsq.id] as Vector2
		var nearest_enemy: SquadSim = _find_nearest_squad(rsq.get_centroid(), enemy_all)
		var face_dir: Vector2 = (nearest_enemy.get_centroid() - rsq.get_centroid()).normalized()
		if face_dir.length_squared() < 0.001:
			face_dir = Vector2(0.0, -home_z_sign)

		var eff_range: float = float(rsq.unit_def.get("attack_range", 36.0)) * 0.90
		var dist_threat: float = rsq.get_centroid().distance_to(nearest_enemy.get_centroid())
		_ensure_formation(rsq, world, "loose")
		if dist_threat < 12.0 and not rsq.engaged_in_melee:
			var retreat_pos: Vector2 = world.terrain.clamp_position(rsq.get_centroid() - face_dir * 10.0, 9.0)
			rsq.issue_move(retreat_pos, face_dir)
		elif dist_threat > eff_range and world.elapsed_time > 20.0:
			var advance_pos: Vector2 = world.terrain.clamp_position(rsq.get_centroid().lerp(nearest_enemy.get_centroid(), 0.35), 9.0)
			_ranged_anchors[rsq.id] = advance_pos
			rsq.issue_move(advance_pos, face_dir)
		else:
			_move_or_hold(rsq, anchor, face_dir, 4.0, false)
		ranged_center += rsq.get_centroid()

	ranged_center = (ranged_center / float(own_ranged.size())) if not own_ranged.is_empty() else Vector2(0.0, home_z_sign * 26.0)

	# 2. Shield Sergeants (Main Line): screen ranged units in shield_wall, engage close threats
	var screen_idx: int = 0
	for isq in own_infantry:
		var nearest_e: SquadSim = _find_nearest_squad(isq.get_centroid(), enemy_all)
		var dist_e: float = isq.get_centroid().distance_to(nearest_e.get_centroid())
		var to_e: Vector2 = (nearest_e.get_centroid() - isq.get_centroid()).normalized()
		_ensure_formation(isq, world, "shield_wall")

		var commit_attack: bool = (
			isq.engaged_in_melee
			or dist_e < 15.0
			or own_ranged.is_empty()
			or (world.elapsed_time > 25.0 and (dist_e > 34.0 or isq.order == SquadSim.Order.ATTACK_SQUAD))
		)
		if commit_attack:
			isq.issue_attack(nearest_e.id, false)
		else:
			var to_enemy_center: Vector2 = (enemy_center - ranged_center).normalized()
			var right_vec: Vector2 = Vector2(-to_enemy_center.y, to_enemy_center.x)
			var lateral: float = (float(screen_idx) - float(own_infantry.size() - 1) * 0.5) * 21.0
			var screen_pos: Vector2 = world.terrain.clamp_position(ranged_center + to_enemy_center * 13.0 + right_vec * lateral, 9.0)
			_move_or_hold(isq, screen_pos, to_e, 3.5, true)
		screen_idx += 1

	# 3. Pikemen: Anti-cavalry interceptors! Pivot and brace directly facing approaching cavalry
	var pike_idx: int = 0
	for psq in own_pikes:
		_ensure_formation(psq, world, "line")
		if not enemy_cav.is_empty():
			var target_cav: SquadSim = _find_nearest_squad(psq.get_centroid(), enemy_cav)
			var cav_pos: Vector2 = target_cav.get_centroid()
			var protect_anchor: Vector2 = ranged_center if not own_ranged.is_empty() else Vector2(0.0, home_z_sign * 20.0)
			var dist_cav: float = psq.get_centroid().distance_to(cav_pos)
			var face_cav: Vector2 = (cav_pos - psq.get_centroid()).normalized()

			if dist_cav < 18.0:
				# BRACE! Hold ground facing straight into incoming knights without shuffling slots
				var already_aligned: bool = (psq.order == SquadSim.Order.HOLD and psq.target_facing.dot(face_cav) >= 0.85)
				psq.target_facing = face_cav
				psq.order = SquadSim.Order.HOLD
				if not already_aligned:
					psq.target_pos = psq.get_centroid()
					psq.assign_slots_to_soldiers()
			else:
				var intercept_dir: Vector2 = (cav_pos - protect_anchor).normalized()
				var side_vec: Vector2 = Vector2(-intercept_dir.y, intercept_dir.x)
				var intercept_pos: Vector2 = protect_anchor + intercept_dir * clampf(protect_anchor.distance_to(cav_pos) * 0.45, 13.0, 26.0)
				intercept_pos += side_vec * ((float(pike_idx) - float(own_pikes.size() - 1) * 0.5) * 9.0)
				intercept_pos = world.terrain.clamp_position(intercept_pos, 9.0)
				_move_or_hold(psq, intercept_pos, (cav_pos - intercept_pos).normalized(), 3.5, true)
		else:
			var target_e: SquadSim = _find_nearest_squad(psq.get_centroid(), enemy_all)
			psq.issue_attack(target_e.id, false)
		pike_idx += 1

	# 4. AI Heavy Cavalry: flank toward enemy ranged or rear
	for csq in own_cavalry:
		var target_pool: Array[SquadSim] = enemy_ranged if not enemy_ranged.is_empty() else enemy_all
		var target_e: SquadSim = _find_nearest_squad(csq.get_centroid(), target_pool)
		_ensure_formation(csq, world, "wedge")
		csq.issue_attack(target_e.id, true)

	# 5. AI Horse Archers: dedicated Steppe Cantabrian-circle skirmishing & kiting!
	var ha_idx: int = 0
	for hasq in own_horse_archers:
		_step_horse_archer_skirmish(hasq, ha_idx, world, enemy_all, enemy_infantry)
		ha_idx += 1


func _step_horse_archer_skirmish(
	hasq: SquadSim,
	ha_idx: int,
	world: Variant,
	enemy_all: Array[SquadSim],
	enemy_infantry: Array[SquadSim]
) -> void:
	_ensure_formation(hasq, world, "loose")
	if not _ha_orbit_signs.has(hasq.id):
		_ha_orbit_signs[hasq.id] = 1.0 if (ha_idx % 2 == 0) else -1.0
	var orbit_sign: float = float(_ha_orbit_signs[hasq.id])

	var ha_pos: Vector2 = hasq.get_centroid()
	var nearest_threat: SquadSim = _find_nearest_squad(ha_pos, enemy_all)
	var threat_pos: Vector2 = nearest_threat.get_centroid()
	var dist_threat: float = ha_pos.distance_to(threat_pos)

	# Harass slow infantry when safe, otherwise kite the closest immediate threat
	var harass_target: SquadSim = nearest_threat
	if dist_threat > 22.0 and not enemy_infantry.is_empty():
		harass_target = _find_nearest_squad(ha_pos, enemy_infantry)

	var tgt_pos: Vector2 = harass_target.get_centroid()
	var dist_tgt: float = ha_pos.distance_to(tgt_pos)
	var eff_range: float = float(hasq.unit_def.get("attack_range", 36.0))
	var min_standoff: float = clampf(eff_range * 0.48, 16.0, 21.0)
	var max_standoff: float = clampf(eff_range * 0.80, 24.0, 32.0)

	# Flip orbit direction if hugging the map edge so horse archers wheel smoothly instead of cornering
	var near_edge: bool = absf(ha_pos.x) > 54.0 or absf(ha_pos.y) > 54.0
	var away_threat: Vector2 = (ha_pos - threat_pos).normalized()
	if away_threat.length_squared() < 0.001:
		away_threat = Vector2(0.0, -1.0 if team == 1 else 1.0)
	var away_tgt: Vector2 = (ha_pos - tgt_pos).normalized()
	if away_tgt.length_squared() < 0.001:
		away_tgt = away_threat

	var tangent: Vector2 = Vector2(-away_threat.y, away_threat.x) * orbit_sign
	var inward: Vector2 = (-ha_pos).normalized() if near_edge else Vector2.ZERO
	if near_edge:
		if tangent.dot(inward) < 0.0:
			orbit_sign = -orbit_sign
			_ha_orbit_signs[hasq.id] = orbit_sign
			tangent = -tangent

	var steer_dir: Vector2
	var step_dist: float = 15.0
	if dist_threat < min_standoff:
		# Enemy closing in: kite away + laterally at full gallop while firing Parthian shots
		steer_dir = (away_threat * 0.72 + tangent * 0.68).normalized()
		step_dist = 18.0
	elif dist_tgt > max_standoff:
		# Out of optimal volley band: swoop in diagonally on the flank
		var tang_t: Vector2 = Vector2(-away_tgt.y, away_tgt.x) * orbit_sign
		steer_dir = (-away_tgt * 0.68 + tang_t * 0.72).normalized()
		step_dist = 18.0
	else:
		# Optimal skirmish band: Cantabrian circle orbit at gallop!
		var tang_t: Vector2 = Vector2(-away_tgt.y, away_tgt.x) * orbit_sign
		var ideal_r: float = 0.5 * (min_standoff + max_standoff)
		var radial_bias: float = clampf((ideal_r - dist_tgt) / 10.0, -0.30, 0.45)
		steer_dir = (tang_t * 0.88 + away_tgt * radial_bias).normalized()
		step_dist = 14.0

	if near_edge:
		if dist_threat < min_standoff and inward.dot(away_threat) < 0.0:
			# Threat is between horse archers and center: peel tangentially along border rather than riding into them
			steer_dir = (tangent * 0.86 + away_threat * 0.34 + inward * 0.22).normalized()
		else:
			steer_dir = (steer_dir * 0.52 + inward * 0.85).normalized()

	var dest: Vector2 = world.terrain.clamp_position(ha_pos + steer_dir * step_dist, 9.0)
	hasq.issue_move(dest, steer_dir)


func _update_siege_defense(
	world: Variant,
	own_ranged: Array[SquadSim],
	own_horse_archers: Array[SquadSim],
	own_pikes: Array[SquadSim],
	own_infantry: Array[SquadSim],
	own_cavalry: Array[SquadSim],
	enemy_all: Array[SquadSim]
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

		_ensure_formation(rsq, world, "line")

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
		_ensure_formation(isq, world, "shield_wall")

		if not wing_threats.is_empty():
			var threat: SquadSim = _find_nearest_squad(ipos, wing_threats)
			var tpos: Vector2 = threat.get_centroid()
			var face_t: Vector2 = (tpos - ipos).normalized()
			if ipos.distance_to(tpos) < 9.0 and tpos.y <= -12.5:
				isq.issue_attack(threat.id, false)
			else:
				_move_or_hold(isq, choke, face_t if face_t.length_squared() > 0.001 else Vector2(0.0, 1.0), 3.2, true)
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
		elif not courtyard_enemies.is_empty():
			isq.issue_attack(_find_nearest_squad(ipos, courtyard_enemies).id, false)
		else:
			_move_or_hold(isq, choke, Vector2(0.0, 1.0), 3.2, true)

	# 3. Pikemen: guard the symmetric inner courtyard stairs & Courtyard Keep Flag!
	var pike_idx: int = 0
	for psq in own_pikes:
		var ppos: Vector2 = psq.get_centroid()
		_ensure_formation(psq, world, "line")

		if not courtyard_enemies.is_empty():
			psq.issue_attack(_find_nearest_squad(ppos, courtyard_enemies).id, false)
		else:
			var desired_post: Vector2 = Vector2(0.0, -28.0) if pike_idx == 0 else Vector2(0.0, -34.5)
			if pike_idx == 0 and not west_wall_enemies.is_empty() and east_wall_enemies.is_empty():
				desired_post = Vector2(siege.west_ramp_center_x, -28.6)
			elif pike_idx == 0 and not east_wall_enemies.is_empty() and west_wall_enemies.is_empty():
				desired_post = Vector2(siege.east_ramp_center_x, -28.6)
			_move_or_hold(psq, desired_post, Vector2(0.0, 1.0), 3.2, true)
		pike_idx += 1

	# 4. Defending horse archers hold courtyard & shoot rampart/courtyard intruders
	for hasq in own_horse_archers:
		var hpos: Vector2 = hasq.get_centroid()
		var nearest_e: SquadSim = _find_nearest_squad(hpos, enemy_all)
		var face_e: Vector2 = (nearest_e.get_centroid() - hpos).normalized()
		_move_or_hold(hasq, Vector2(clampf(hpos.x, -18.0, 18.0), -32.0), face_e if face_e.length_squared() > 0.001 else Vector2(0.0, 1.0), 4.0, false)

	# 5. Any defending cavalry counter-charges courtyard intruders
	for csq in own_cavalry:
		if not courtyard_enemies.is_empty():
			var tgt: SquadSim = _find_nearest_squad(csq.get_centroid(), courtyard_enemies)
			csq.issue_attack(tgt.id, true)


func _update_siege_assault(
	world: Variant,
	own_ranged: Array[SquadSim],
	own_horse_archers: Array[SquadSim],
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

	# 2. Horse archers skirmish & suppress wall defenders from south approach; melee cavalry waits outside walls
	for hasq in own_horse_archers:
		var hpos: Vector2 = hasq.get_centroid()
		var nearest_e: SquadSim = _find_nearest_squad(hpos, enemy_all)
		var epos: Vector2 = nearest_e.get_centroid()
		var desired_h: Vector2 = Vector2(clampf(epos.x * 0.7, -26.0, 26.0), 8.0)
		var face_e: Vector2 = (epos - hpos).normalized()
		if hpos.distance_to(desired_h) > 4.0:
			hasq.issue_move(desired_h, face_e if face_e.length_squared() > 0.001 else Vector2(0.0, -1.0))
		else:
			hasq.target_facing = face_e if face_e.length_squared() > 0.001 else Vector2(0.0, -1.0)
			hasq.order = SquadSim.Order.HOLD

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
	var fatigued_engaged: bool = false
	var any_rallyable: bool = false
	var any_engaged: bool = false
	for sq_var in world.squads:
		var sq: SquadSim = sq_var as SquadSim
		if sq.team != team:
			continue
		if sq.can_rally():
			any_rallyable = true
		elif sq.get_fighting_count() > 0:
			if sq.engaged_in_melee:
				any_engaged = true
				if sq.morale < 58.0:
					low_morale_engaged = true
				if sq.cached_avg_stamina < 30.0:
					fatigued_engaged = true
	if low_morale_engaged or any_rallyable or fatigued_engaged:
		world.trigger_commander_skill(team, "hold")
	elif any_engaged and world.elapsed_time > 18.0:
		world.trigger_commander_skill(team, "charge")


func _ensure_formation(sq: SquadSim, world: Variant, form_id: String) -> void:
	if sq.formation_id != form_id:
		sq.set_formation(form_id, world.registry.get_formation(form_id))


func _move_or_hold(sq: SquadSim, dst: Vector2, face: Vector2, tol: float, reassign_slots: bool) -> void:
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


func _find_nearest_squad(origin: Vector2, candidates: Array[SquadSim]) -> SquadSim:
	var best: SquadSim = candidates[0]
	var best_d2: float = origin.distance_squared_to(best.get_centroid())
	for i in range(1, candidates.size()):
		var d2: float = origin.distance_squared_to(candidates[i].get_centroid())
		if d2 < best_d2:
			best_d2 = d2
			best = candidates[i]
	return best
