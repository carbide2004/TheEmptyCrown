class_name TacticalAISiege
extends RefCounted
## 5-Tier Siege Defense & Siege Assault Tactical AI Doctrine for Calardia.
## Scales cleanly from uncoordinated Tier 1 waves to synchronized Tier 4-5 multi-ladder
## assaults, focus-fire rampart suppression, dynamic wing reinforcement, and Keep Flag defense.


static func update_defense(ai: Variant, world: Variant, intel: AITacticalIntel, profile: Dictionary) -> void:
	var siege: SiegeLayout = world.siege_layout as SiegeLayout
	var siege_skill: int = int(profile.get("siege_coordination", 2))
	var form_skill: int = int(profile.get("formation_skill", 2))
	var focus_skill: int = int(profile.get("ranged_focus_fire", 2))

	if siege.has_wall_stage() and siege.wall_taken:
		_defend_market(ai, intel, siege)
		return

	# Classify attacker threats across Courtyard, West Rampart/Ladders, and East Rampart/Ladders
	var courtyard_enemies: Array[SquadSim] = []
	var west_wall_enemies: Array[SquadSim] = []
	var east_wall_enemies: Array[SquadSim] = []
	var west_pressure: int = 0
	var east_pressure: int = 0

	for esq in intel.enemy_all:
		var ec: Vector2 = esq.get_centroid()
		var cnt: int = esq.get_fighting_count()
		if siege.is_inside_courtyard(ec):
			courtyard_enemies.append(esq)
		elif ec.y <= siege.ladder_approach_outer_z + 2.5 and ec.x < siege.gate_pos.x - siege.gate_half_width:
			west_wall_enemies.append(esq)
			west_pressure += cnt
		elif ec.y <= siege.ladder_approach_outer_z + 2.5 and ec.x > siege.gate_pos.x + siege.gate_half_width:
			east_wall_enemies.append(esq)
			east_pressure += cnt

	# 1. Rampart Sharpshooters / Archers
	var r_idx: int = 0
	for rsq in intel.own_ranged:
		if ai.should_hesitate():
			r_idx += 1
			continue
		var rpos: Vector2 = rsq.get_centroid()
		if not ai.ranged_anchors.has(rsq.id):
			# Keep ranged anchors outside the gatehouse and away from rampart ends.
			var on_west: bool = (rpos.x < siege.gate_pos.x) if absf(rpos.x - siege.gate_pos.x) > 0.5 else (r_idx % 2 == 0)
			var rampart_end: float = siege.wall_half_width - 10.0
			var gate_edge: float = siege.gate_half_width + 2.5
			var ax: float = clampf(rpos.x, -rampart_end, siege.gate_pos.x - gate_edge) if on_west else clampf(rpos.x, siege.gate_pos.x + gate_edge, rampart_end)
			ai.ranged_anchors[rsq.id] = Vector2(ax, siege.wall_center_z)
		var post: Vector2 = ai.ranged_anchors[rsq.id] as Vector2
		var nearest_e: SquadSim = intel.find_nearest_squad(rpos, intel.enemy_all)

		# Tier 3..5 focus-fire priority: punish ladder climbers & unshielded assault squads!
		var focus_sq: SquadSim = _pick_siege_defense_ranged_target(rsq, world, intel, focus_skill, siege_skill)
		rsq.set_focus_target(focus_sq.id if focus_sq != null else -1)
		var aim_sq: SquadSim = focus_sq if focus_sq != null else nearest_e
		var face_dir: Vector2 = (aim_sq.get_centroid() - rpos).normalized()
		if face_dir.length_squared() < 0.001:
			face_dir = Vector2(0.0, 1.0)

		if form_skill >= 1:
			ai.ensure_formation(rsq, world, "line")

		var e_pos: Vector2 = nearest_e.get_centroid()
		var enemy_on_same_wall: bool = (
			siege.is_on_rampart(e_pos)
			and ((e_pos.x - siege.gate_pos.x) * (rpos.x - siege.gate_pos.x) > 0.0)
			and rpos.distance_to(e_pos) < (9.5 if siege_skill >= 3 else 8.5)
		)
		if siege_skill >= 1 and enemy_on_same_wall and not rsq.engaged_in_melee:
			var fallback_pt: Vector2 = siege.flag_pos + Vector2(11.0 if rpos.x >= siege.gate_pos.x else -11.0, 1.0)
			rsq.issue_move(fallback_pt, Vector2(0.0, 1.0))
		elif rpos.distance_to(post) > 3.5 and siege.is_on_rampart(rpos):
			rsq.issue_move(post, face_dir)
		else:
			ai.move_or_hold(rsq, rpos, face_dir, 4.0, false)
		r_idx += 1

	# 2. Shield Sergeants & Wall Infantry: hold West/East ladder landing zones & push back ladders
	# For non-pike factions with >=2 infantry squads, reserve one courtyard squad to guard the Keep Flag (AI-05).
	var keep_reserve_id: int = -1
	if intel.own_pikes.is_empty() and intel.own_infantry.size() >= 2:
		var best_keep_d: float = INF
		for cand_i in intel.own_infantry:
			var dk: float = cand_i.get_centroid().distance_to(siege.flag_pos)
			if dk < best_keep_d:
				best_keep_d = dk
				keep_reserve_id = cand_i.id

	var inf_idx: int = 0
	for isq in intel.own_infantry:
		if ai.should_hesitate():
			inf_idx += 1
			continue
		var ipos: Vector2 = isq.get_centroid()
		if form_skill >= 1:
			ai.ensure_formation(isq, world, "shield_wall")
		if isq.id == keep_reserve_id:
			if not courtyard_enemies.is_empty():
				isq.issue_attack(intel.find_nearest_squad(ipos, courtyard_enemies).id, false)
			else:
				var keep_post: Vector2 = siege.flag_pos + Vector2(0.0, 2.0)
				if siege_skill >= 1 and not west_wall_enemies.is_empty() and east_wall_enemies.is_empty():
					keep_post = Vector2(siege.west_ramp_center_x, siege.ramp_inner_z - 1.0)
				elif siege_skill >= 1 and not east_wall_enemies.is_empty() and west_wall_enemies.is_empty():
					keep_post = Vector2(siege.east_ramp_center_x, siege.ramp_inner_z - 1.0)
				ai.move_or_hold(isq, keep_post, Vector2(0.0, 1.0), 3.2, true)
			inf_idx += 1
			continue
		if not ai.ramp_anchors.has(isq.id):
			var assign_west: bool = (ipos.x < siege.gate_pos.x) if absf(ipos.x - siege.gate_pos.x) > 0.5 else (inf_idx % 2 == 0)
			var ramp_x: float = siege.west_ramp_center_x if assign_west else siege.east_ramp_center_x
			ai.ramp_anchors[isq.id] = Vector2(ramp_x, siege.wall_center_z + 0.4)
		var choke: Vector2 = ai.ramp_anchors[isq.id] as Vector2
		var is_west: bool = choke.x < siege.gate_pos.x
		var wing_threats: Array[SquadSim] = west_wall_enemies if is_west else east_wall_enemies

		if not wing_threats.is_empty():
			var threat: SquadSim = intel.find_nearest_squad(ipos, wing_threats)
			var tpos: Vector2 = threat.get_centroid()
			var face_t: Vector2 = (tpos - ipos).normalized()
			# Only fight what has reached the wall walk (or got inside): never climb down to the ladder
			# foot and give up the wall. Tier 1 garrisons still sally out blindly.
			var on_our_side: bool = tpos.y <= siege.wall_front_z - 0.6
			if ipos.distance_to(tpos) < (10.5 if siege_skill >= 3 else 9.0) and (on_our_side or (siege_skill <= 0 and tpos.y <= siege.ladder_start_z - 0.5)):
				isq.issue_attack(threat.id, false)
			else:
				ai.move_or_hold(isq, choke, face_t if face_t.length_squared() > 0.001 else Vector2(0.0, 1.0), 3.2, true)
		elif siege_skill >= 1 and siege.is_wing_ladder_raised(is_west):
			var lad_x: float = siege.ladder_xs[siege.get_raised_ladder_index(is_west)]
			var lad_top: Vector2 = siege.get_ladder_top_pos(lad_x)
			ai.move_or_hold(isq, lad_top, Vector2(0.0, 1.0), 2.0, true)
		elif not courtyard_enemies.is_empty():
			isq.issue_attack(intel.find_nearest_squad(ipos, courtyard_enemies).id, false)
		else:
			ai.move_or_hold(isq, choke, Vector2(0.0, 1.0), 3.2, true)
		inf_idx += 1

	# 3. Pikemen: guard inner courtyard stairs & Keep Flag; Tier 4..5 dynamically shift to heavier threatened wing!
	var pike_idx: int = 0
	for psq in intel.own_pikes:
		if ai.should_hesitate():
			pike_idx += 1
			continue
		var ppos: Vector2 = psq.get_centroid()
		if form_skill >= 1:
			ai.ensure_formation(psq, world, "line")

		if not courtyard_enemies.is_empty():
			psq.issue_attack(intel.find_nearest_squad(ppos, courtyard_enemies).id, false)
		elif siege_skill >= 3 and pike_idx == 0 and (west_pressure > 0 or east_pressure > 0):
			# Actively reinforce the wing stair under heavier assault!
			var heavy_west: bool = west_pressure >= east_pressure
			var stair_post: Vector2 = Vector2(siege.west_ramp_center_x if heavy_west else siege.east_ramp_center_x, siege.ramp_inner_z + 1.2)
			ai.move_or_hold(psq, stair_post, Vector2(0.0, 1.0), 3.0, true)
		else:
			var desired_post: Vector2 = Vector2(siege.flag_pos.x, siege.ramp_inner_z) if pike_idx == 0 else siege.flag_pos - Vector2(0.0, 0.5)
			if siege_skill >= 1 and pike_idx == 0 and not west_wall_enemies.is_empty() and east_wall_enemies.is_empty():
				desired_post = Vector2(siege.west_ramp_center_x, siege.ramp_inner_z - 0.6)
			elif siege_skill >= 1 and pike_idx == 0 and not east_wall_enemies.is_empty() and west_wall_enemies.is_empty():
				desired_post = Vector2(siege.east_ramp_center_x, siege.ramp_inner_z - 0.6)
			ai.move_or_hold(psq, desired_post, Vector2(0.0, 1.0), 3.2, true)
		pike_idx += 1

	# 4. Defending horse archers hold courtyard & shoot rampart/courtyard intruders
	for hasq in intel.own_horse_archers:
		var hpos: Vector2 = hasq.get_centroid()
		var nearest_e: SquadSim = intel.find_nearest_squad(hpos, intel.enemy_all)
		var face_e: Vector2 = (nearest_e.get_centroid() - hpos).normalized()
		ai.move_or_hold(hasq, Vector2(clampf(hpos.x, -18.0, 18.0), siege.flag_pos.y + 2.0), face_e if face_e.length_squared() > 0.001 else Vector2(0.0, 1.0), 4.0, false)

	# 5. Any defending cavalry counter-charges courtyard intruders; hold courtyard when clear (AI-05)
	for csq in intel.own_cavalry:
		if not courtyard_enemies.is_empty():
			var tgt: SquadSim = intel.find_nearest_squad(csq.get_centroid(), courtyard_enemies)
			csq.issue_attack(tgt.id, true)
		else:
			var hold_c: Vector2 = Vector2(clampf(csq.get_centroid().x, -16.0, 16.0), siege.flag_pos.y)
			ai.move_or_hold(csq, hold_c, Vector2(0.0, 1.0), 4.0, false)

	# 6. Keep guard (tier 2+): the keep falls only when nobody contests it, so as soon as intruders
	# head for the flag and the zone is empty, the nearest free squad (melee first) goes to stand on it.
	if siege_skill >= 1 and not courtyard_enemies.is_empty():
		_ensure_keep_guard(world, intel, siege, courtyard_enemies)


static func _defend_market(ai: Variant, intel: AITacticalIntel, siege: SiegeLayout) -> void:
	var ground_targets: Array[SquadSim] = _courtyard_ground_targets(intel, siege)
	for i in range(intel.own_all.size()):
		var squad: SquadSim = intel.own_all[i]
		var pos: Vector2 = squad.get_centroid()
		var armed_ranged: bool = squad.fire_at_will and squad.has_ammo()
		var enemy: SquadSim = intel.find_nearest_squad(pos, ground_targets if squad.is_mounted() else intel.enemy_all)
		var post: Vector2 = siege.flag_pos + Vector2((float(i % 3) - 1.0) * 6.0, -float(i / 3) * 3.0)
		if armed_ranged:
			squad.set_focus_target(enemy.id if enemy != null else -1)
			if squad.is_horse_archer() and enemy != null and siege.is_inside_courtyard(pos) \
					and pos.distance_to(enemy.get_centroid()) < float(squad.unit_def["attack_range"]):
				squad.issue_attack(enemy.id)
			else:
				var face: Vector2 = pos.direction_to(enemy.get_centroid()) if enemy != null else Vector2.DOWN
				ai.move_or_hold(squad, post + Vector2.UP * 5.0, face, 3.0, true)
		elif enemy != null and siege.is_inside_courtyard(pos) and siege.is_inside_courtyard(enemy.get_centroid()) \
				and pos.distance_to(enemy.get_centroid()) < 12.0:
			squad.issue_attack(enemy.id)
		else:
			ai.move_or_hold(squad, post, Vector2.DOWN, 3.0, true)


static func _courtyard_ground_targets(intel: AITacticalIntel, siege: SiegeLayout) -> Array[SquadSim]:
	var targets: Array[SquadSim] = []
	for enemy: SquadSim in intel.enemy_all:
		var pos: Vector2 = enemy.get_centroid()
		if siege.is_inside_courtyard(pos) and not siege.is_in_ramp_corridor(pos):
			targets.append(enemy)
	return targets


static func _ensure_keep_guard(world: Variant, intel: AITacticalIntel, siege: SiegeLayout, intruders: Array[SquadSim]) -> void:
	var threat_r: float = siege.capture_radius + 10.0
	var threat: SquadSim = null
	for esq in intruders:
		if esq.get_centroid().distance_to(siege.flag_pos) < threat_r:
			threat = esq
			break
	if threat == null:
		return
	var hold_r: float = siege.capture_radius - 2.5
	for osq in intel.team_all:
		if osq.get_fighting_count() > 0 and osq.get_centroid().distance_to(siege.flag_pos) < hold_r:
			return # already contested
	var best: SquadSim = null
	var best_d: float = INF
	for pass_i in range(2):
		for osq in intel.own_all:
			if osq.get_fighting_count() <= 0 or osq.engaged_in_melee:
				continue
			if pass_i == 0 and osq.is_ranged():
				continue # melee first; archers only if nothing else is free
			var d: float = osq.get_centroid().distance_to(siege.flag_pos)
			if d < best_d:
				best_d = d
				best = osq
		if best != null:
			break
	if best == null:
		return
	var dest: Vector2 = siege.flag_pos + (threat.get_centroid() - siege.flag_pos).normalized() * 2.5
	best.issue_move(dest, (threat.get_centroid() - dest).normalized())


static func capture_empty_town(world: Variant, intel: AITacticalIntel, siege: SiegeLayout) -> void:
	for squad: SquadSim in intel.own_all:
		if not siege.can_capture_keep():
			if not squad.has_fighting_infantry():
				continue
			var pos: Vector2 = Vector2.ZERO
			var infantry_count: int = 0
			for soldier: SoldierSim in squad.soldiers:
				if soldier.is_fighting() and not soldier.mounted:
					pos += soldier.pos
					infantry_count += 1
			pos /= float(infantry_count)
			if siege.is_gate_breached() or siege.is_any_ladder_raised() \
					or siege.is_inside_courtyard(pos) or siege.is_on_rampart(pos):
				squad.issue_move(siege.get_wall_post(pos.x), Vector2.UP)
			else:
				var nearest: SiegeEngineSim = null
				var best_distance: float = INF
				for engine: SiegeEngineSim in world.siege_engines:
					if engine.alive and engine.kind == SiegeEngineSim.Kind.LADDER and engine.team == squad.team:
						var distance: float = pos.distance_squared_to(engine.pos)
						if distance < best_distance:
							best_distance = distance
							nearest = engine
				if nearest != null:
					world.command_squad_to_engine(squad.id, nearest.id)
		else:
			squad.issue_move(siege.flag_pos, Vector2.UP)


static func update_assault(ai: Variant, world: Variant, intel: AITacticalIntel, profile: Dictionary) -> void:
	var siege: SiegeLayout = world.siege_layout as SiegeLayout
	var siege_skill: int = int(profile.get("siege_coordination", 2))
	var form_skill: int = int(profile.get("formation_skill", 2))
	var focus_skill: int = int(profile.get("ranged_focus_fire", 2))

	var west_ladders: Array[SiegeEngineSim] = []
	var east_ladders: Array[SiegeEngineSim] = []
	var all_ladders: Array[SiegeEngineSim] = []
	for eng_var in world.siege_engines:
		var eng: SiegeEngineSim = eng_var as SiegeEngineSim
		if not eng.alive or eng.team != ai.team or eng.kind != SiegeEngineSim.Kind.LADDER:
			continue
		all_ladders.append(eng)
		if eng.pos.x < siege.gate_pos.x:
			west_ladders.append(eng)
		else:
			east_ladders.append(eng)

	var melee_squads: Array[SquadSim] = []
	melee_squads.append_array(intel.own_infantry)
	melee_squads.append_array(intel.own_pikes)
	var no_melee_left: bool = melee_squads.is_empty()

	# 1. Ranged Suppression -> Rampart Assault if melee exhausted
	for rsq in intel.own_ranged:
		if ai.should_hesitate():
			continue
		var rpos: Vector2 = rsq.get_centroid()
		var nearest_e: SquadSim = intel.find_nearest_squad(rpos, intel.enemy_all)
		var focus_e: SquadSim = intel.pick_focus_fire_target(rsq, world, focus_skill)
		rsq.set_focus_target(focus_e.id if focus_e != null else -1)
		var aim_sq: SquadSim = focus_e if focus_e != null else nearest_e
		var epos: Vector2 = aim_sq.get_centroid()

		if form_skill >= 1:
			ai.ensure_formation(rsq, world, "loose")

		if no_melee_left:
			if siege.is_inside_courtyard(rpos):
				rsq.issue_attack(nearest_e.id, false)
			elif siege.is_on_rampart(rpos):
				# Already atop the wall: fight wall defenders or push into courtyard instead of backtracking to ladders (AI-05)
				if rpos.distance_to(nearest_e.get_centroid()) < 14.0 and (siege.is_on_rampart(nearest_e.get_centroid()) or siege.is_inside_courtyard(nearest_e.get_centroid())):
					rsq.issue_attack(nearest_e.id, false)
				else:
					var rampart_obj: Vector2 = siege.flag_pos if siege.can_capture_keep() else siege.get_wall_post(rpos.x)
					rsq.issue_move(rampart_obj, Vector2(0.0, -1.0))
			elif siege.is_any_ladder_raised() or siege.is_gate_breached():
				var objective: Vector2 = siege.flag_pos if siege.can_capture_keep() else siege.get_wall_post(rpos.x)
				rsq.issue_move(objective, Vector2.UP)
			elif not west_ladders.is_empty():
				world.command_squad_to_engine(rsq.id, west_ladders[0].id)
			elif not east_ladders.is_empty():
				world.command_squad_to_engine(rsq.id, east_ladders[0].id)
		else:
			var desired_r: Vector2 = Vector2(clampf(epos.x * 0.65, -20.0, 20.0), siege.approach_min_z + (4.0 if siege_skill >= 2 else 9.0))
			var face_e: Vector2 = (epos - rpos).normalized()
			if face_e.length_squared() < 0.001:
				face_e = Vector2(0.0, -1.0)
			ai.move_or_hold(rsq, desired_r, face_e, 3.5, false)

	# 2. Horse archers suppress wall defenders from open south approach; melee cavalry holds outside walls
	for hasq in intel.own_horse_archers:
		var hpos: Vector2 = hasq.get_centroid()
		var nearest_e: SquadSim = intel.find_nearest_squad(hpos, intel.enemy_all)
		var focus_e: SquadSim = intel.pick_focus_fire_target(hasq, world, focus_skill)
		hasq.set_focus_target(focus_e.id if focus_e != null else -1)
		var epos: Vector2 = (focus_e if focus_e != null else nearest_e).get_centroid()
		var desired_h: Vector2 = Vector2(clampf(epos.x * 0.7, -26.0, 26.0), siege.approach_min_z + 6.0)
		var face_e: Vector2 = (epos - hpos).normalized()
		ai.move_or_hold(hasq, desired_h, face_e if face_e.length_squared() > 0.001 else Vector2(0.0, -1.0), 4.0, false)

	var ground_targets: Array[SquadSim] = _courtyard_ground_targets(intel, siege)
	for csq in intel.own_cavalry:
		var pos: Vector2 = csq.get_centroid()
		if siege.is_gate_breached():
			var target: SquadSim = intel.find_nearest_squad(pos, ground_targets) if siege.is_inside_courtyard(pos) else null
			if target != null:
				csq.issue_attack(target.id, true)
			else:
				ai.move_or_hold(csq, siege.flag_pos, Vector2.UP, 3.0, true)
		else:
			ai.move_or_hold(csq, pos, Vector2.UP, 4.0, false)

	# 3. Infantry & Pikes: Ladder Assault -> Rampart Clearance -> Courtyard Keep Capture
	var m_idx: int = 0
	for msq in melee_squads:
		if ai.should_hesitate():
			m_idx += 1
			continue
		var mpos: Vector2 = msq.get_centroid()
		if m_idx == 0 and melee_squads.size() > 1 and siege.gate_hp > 0.0 and mpos.y > siege.wall_front_z and not siege.is_climbing_ladder(mpos):
			msq.issue_move(siege.get_gate_attack_pos(), Vector2.UP)
			m_idx += 1
			continue
		var objective: Vector2 = siege.flag_pos if siege.can_capture_keep() else siege.get_wall_post(mpos.x)
		if form_skill >= 2 and msq.get_effective_shield_block() >= 0.35 and mpos.y > siege.wall_front_z + 1.0:
			# Raise shield wall while approaching through defender crossbow volleys!
			ai.ensure_formation(msq, world, "shield_wall")
		elif form_skill >= 2 and siege.is_on_rampart(mpos):
			ai.ensure_formation(msq, world, "line")

		if siege.is_inside_courtyard(mpos):
			var tgt: SquadSim = intel.find_nearest_squad(mpos, intel.enemy_all)
			if mpos.distance_to(tgt.get_centroid()) < 14.0 and siege.is_inside_courtyard(tgt.get_centroid()):
				msq.issue_attack(tgt.id, false)
			else:
				msq.issue_move(objective, Vector2.UP)
			m_idx += 1
			continue

		if siege.is_on_rampart(mpos):
			var tgt: SquadSim = intel.find_nearest_squad(mpos, intel.enemy_all)
			var tpos: Vector2 = tgt.get_centroid()
			# Tier 4..5: vanguard dives toward Keep Flag while trailing squad clears local wall defenders
			var dive_flag: bool = (siege_skill >= 3 and m_idx % 2 == 0 and mpos.distance_to(tpos) > 7.5)
			if not dive_flag and siege.is_on_rampart(tpos) and ((mpos.x - siege.gate_pos.x) * (tpos.x - siege.gate_pos.x) > 0.0) and mpos.distance_to(tpos) < 16.0:
				msq.issue_attack(tgt.id, false)
			else:
				msq.issue_move(objective, Vector2.UP)
			m_idx += 1
			continue

		# South of wall: assign assault ladders according to coordination tier
		if siege_skill == 0 and not all_ladders.is_empty():
			# Tier 1 Easy: funnels everyone toward ladder 0 (easy to defend)
			if not siege.is_any_ladder_raised():
				world.command_squad_to_engine(msq.id, all_ladders[0].id)
			else:
				msq.issue_move(objective, Vector2.UP)
		elif siege_skill >= 3 and all_ladders.size() == siege.ladder_xs.size():
			# Tier 4–5 spread the first wave across the full ladder line.
			var target_lad: SiegeEngineSim = all_ladders[m_idx % all_ladders.size()]
			if not target_lad.is_ladder_raised():
				world.command_squad_to_engine(msq.id, target_lad.id)
			else:
				msq.issue_move(objective, Vector2.UP)
		else:
			var go_west: bool = mpos.x < siege.gate_pos.x
			var wing_lads: Array[SiegeEngineSim] = west_ladders if go_west else east_ladders
			var wing_ready: bool = siege.is_wing_ladder_raised(go_west)
			if wing_lads.is_empty():
				wing_lads = all_ladders
				wing_ready = siege.is_any_ladder_raised()
			if not wing_ready and not wing_lads.is_empty():
				var best_lad: SiegeEngineSim = wing_lads[0]
				var best_d: float = mpos.distance_to(best_lad.pos)
				for i in range(1, wing_lads.size()):
					var d: float = mpos.distance_to(wing_lads[i].pos)
					if d < best_d:
						best_d = d
						best_lad = wing_lads[i]
				world.command_squad_to_engine(msq.id, best_lad.id)
			else:
				msq.issue_move(objective, Vector2.UP)
		m_idx += 1


static func _pick_siege_defense_ranged_target(
	rsq: SquadSim,
	world: Variant,
	intel: AITacticalIntel,
	focus_skill: int,
	siege_skill: int
) -> SquadSim:
	if focus_skill <= 0:
		return null
	if siege_skill < 3:
		return intel.pick_focus_fire_target(rsq, world, focus_skill)

	# Tier 4..5 siege defense: strongly prioritize ladder raisers/climbers and unshielded attackers!
	var rpos: Vector2 = rsq.get_centroid()
	var siege: SiegeLayout = world.siege_layout as SiegeLayout
	var best: SquadSim = null
	var best_score: float = -INF
	for esq in intel.enemy_all:
		var ep: Vector2 = esq.get_centroid()
		var dist: float = rpos.distance_to(ep)
		if dist > 48.0:
			continue
		var score: float = 40.0 - dist * 0.45
		var shield: float = esq.get_effective_shield_block()
		if shield < 0.30:
			score += 22.0
		if ep.y <= siege.ladder_approach_outer_z + 2.5 and ep.y >= siege.wall_center_z:
			score += 26.0 # Climbing or raising ladders!
		if esq.morale < 42.0:
			score += (42.0 - esq.morale) * 1.0
		if score > best_score:
			best_score = score
			best = esq
	return best
