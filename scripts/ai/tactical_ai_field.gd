class_name TacticalAIField
extends RefCounted
## Field-battle tactical doctrine for BattleAI (all 5 tiers).
## Zero stat cheating: tiers differ only in reaction time, hesitation and which doctrine
## pieces they know. Every piece is built around the simulation's real combat rules:
##   * flank x1.5 / rear x2.1 melee damage plus flank/rear morale pressure  -> concentrate & envelop
##   * foot archers only shoot while (nearly) stationary, no friendly fire    -> keep them planted, in range
##   * lance damage scales with charge momentum, braced pikes impale horses -> pick safe targets, cycle-charge
##   * fatigue + piecemeal arrival lose fights                                -> advance as one line
## The plan layer (posture + battle line) is recomputed every decision tick and kept in ai.plan_state.

const ENGAGE_RADIUS: float = 16.5
const LINE_SPACING: float = 15.5
const RANGED_BEHIND_LINE: float = 9.0


static func update(ai: Variant, world: Variant, intel: AITacticalIntel, profile: Dictionary) -> void:
	var k: Dictionary = _read_knobs(profile)
	var plan: Dictionary = _update_plan(ai, world, intel, k)

	# Melee squads that form the battle line: shield/shock infantry plus pikes not needed on anti-cavalry duty.
	var line_squads: Array[SquadSim] = []
	for isq in intel.own_infantry:
		line_squads.append(isq)
	var guard_pikes: Array[SquadSim] = _assign_pike_guards(intel, k)
	for psq in intel.own_pikes:
		if not guard_pikes.has(psq):
			line_squads.append(psq)

	var claims: Dictionary = {} # enemy squad id -> number of our melee squads committed
	_step_pike_guards(ai, world, intel, k, plan, guard_pikes, claims)
	_step_line(ai, world, intel, k, plan, line_squads, claims)
	_step_ranged(ai, world, intel, k, plan)
	_step_cavalry(ai, world, intel, k, plan)
	_step_horse_archers(ai, world, intel, k)


# ---------------------------------------------------------------------------
# Knobs & plan
# ---------------------------------------------------------------------------

static func _read_knobs(profile: Dictionary) -> Dictionary:
	return {
		"form": int(profile.get("formation_skill", 2)),
		"cohesion": int(profile.get("line_cohesion", 1)),
		"conc": int(profile.get("concentration_skill", 1)),
		"posture": int(profile.get("posture_skill", 1)),
		"focus": int(profile.get("ranged_focus_fire", 2)),
		"kite": int(profile.get("ranged_kite_skill", 2)),
		"cav": int(profile.get("cavalry_tactic_tier", 2)),
		"cycle": bool(profile.get("cycle_charge", false)),
		"pike": int(profile.get("pike_intercept_skill", 2)),
		"ha": int(profile.get("horse_archer_skill", 2)),
		"terrain": int(profile.get("terrain_awareness", 2)),
		"high_ground": bool(profile.get("high_ground_search", false)),
		"shatter": bool(profile.get("pursue_shatter", false)),
		"reserve_loose": bool(profile.get("reserve_loose", false)),
		"ha_orbit": bool(profile.get("ha_duel_orbit", false)),
	}


static func _update_plan(ai: Variant, world: Variant, intel: AITacticalIntel, k: Dictionary) -> Dictionary:
	var ps: Dictionary = ai.plan_state
	# Lock the battle axis: line slots and flank stages are laid out along it, so letting it follow
	# our own moving squads creates a feedback loop that walks the whole army in circles.
	# Re-anchor only when the enemy has genuinely ended up somewhere else (>60 degrees off).
	if not ps.has("axis") or (ps["axis"] as Vector2).dot(intel.front_dir) < 0.5:
		ps["axis"] = intel.front_dir
		ps.erase("hold_f")
	intel.front_dir = ps["axis"] as Vector2
	intel.right_vec = Vector2(-intel.front_dir.y, intel.front_dir.x)
	var fwd: Vector2 = intel.front_dir
	var right: Vector2 = intel.right_vec

	var own_rp: float = 0.0
	for rsq in intel.team_ranged:
		own_rp += AITacticalIntel.ranged_power(rsq)
	for hsq in intel.team_horse_archers:
		own_rp += AITacticalIntel.ranged_power(hsq) * 0.6
	var en_rp: float = 0.0
	for esq in intel.enemy_ranged:
		en_rp += AITacticalIntel.ranged_power(esq) * (0.6 if esq.is_mounted() else 1.0)

	# Closest enemy ground-holding body (horse archers excluded: they never hold ground)
	var enemy_front_f: float = INF
	var enemy_lat_sum: float = 0.0
	var enemy_lat_n: int = 0
	for esq in intel.enemy_all:
		if esq.is_horse_archer():
			continue
		var ec: Vector2 = esq.get_centroid()
		enemy_front_f = minf(enemy_front_f, ec.dot(fwd))
		enemy_lat_sum += ec.dot(right)
		enemy_lat_n += 1
	if enemy_lat_n == 0:
		enemy_front_f = intel.enemy_center.dot(fwd)
		enemy_lat_sum = intel.enemy_center.dot(right)
		enemy_lat_n = 1

	# Posture: who should cross the field? The side that loses the missile exchange must close in.
	var posture: String = "advance"
	var t: float = world.elapsed_time
	var gap: float = enemy_front_f - intel.own_center.dot(fwd)
	var prev_gap: float = float(ps.get("prev_gap", gap))
	var stall_t: float = float(ps.get("stall_time", 0.0))
	if absf(gap - prev_gap) < 1.2 * ai.decision_interval:
		stall_t += ai.decision_interval
	else:
		stall_t = maxf(0.0, stall_t - ai.decision_interval * 2.0)
	ps["prev_gap"] = gap
	ps["stall_time"] = stall_t

	var p_skill: int = int(k["posture"])
	if p_skill <= 0:
		posture = "hold" if t < 10.0 else "advance"
	else:
		# Defending is the default: the attacker fights tired, inside the defender's arrow zone.
		posture = "hold"
		var outgunned: bool = en_rp > own_rp * 1.3 + 40.0
		if outgunned:
			posture = "advance"
		elif p_skill >= 2:
			# Attacking a prepared line is a losing trade, so only go when it pays:
			# a real strength edge, empty quivers, or (last resort) a long standoff.
			var ammo_left: float = _own_ranged_ammo_ratio(intel) if not intel.team_ranged.is_empty() else 1.0
			var own_cv: float = 0.0
			for osq in intel.team_all:
				own_cv += AITacticalIntel.combat_value(osq)
			var en_cv: float = 0.0
			for esq in intel.enemy_all:
				en_cv += AITacticalIntel.combat_value(esq)
			# The more missile power the enemy has, the bigger the edge we need before crossing its arrow zone.
			var en_share: float = en_rp / maxf(1.0, own_rp + en_rp)
			var stronger: bool = own_cv > en_cv * (1.5 + 1.0 * en_share) and t > 6.0
			if stronger or ammo_left < 0.2 or (stall_t > 30.0 and t > 60.0):
				ps["committed"] = true # decision made: do not drift back into the hold once the gap starts closing
				posture = "advance"
		elif t > 28.0:
			posture = "advance"
	# Once the battle lines are locked foot-against-foot there is no going back to the hold.
	# (Fending off a cavalry raid or skirmishers does not count.)
	if not bool(ps.get("committed", false)):
		for osq in intel.team_melee_foot():
			if not osq.engaged_in_melee:
				continue
			var foe: SquadSim = intel.find_nearest_squad(osq.get_centroid(), intel.enemy_all)
			if foe != null and foe.engaged_in_melee and not foe.is_mounted() and not (foe.is_ranged() and foe.has_ammo()) and foe.get_centroid().distance_to(osq.get_centroid()) < 9.0:
				ps["committed"] = true
				break
	if bool(ps.get("committed", false)):
		posture = "advance"

	# Lateral centre of our line: foot army only (parked cavalry on a wing must not drag the line sideways)
	var own_foot_c: Vector2 = AITacticalIntel.foot_center(intel.team_all, intel.own_center)
	var lat_center: float = lerpf(own_foot_c.dot(right), enemy_lat_sum / float(enemy_lat_n), 0.55)
	var plan: Dictionary = {
		"posture": posture,
		"own_rp": own_rp,
		"en_rp": en_rp,
		"enemy_front_f": enemy_front_f,
		"lat_center": lat_center,
	}
	return plan


static func _own_ranged_ammo_ratio(intel: AITacticalIntel) -> float:
	var cur: float = 0.0
	var mx: float = 0.0
	for rsq in intel.team_ranged:
		cur += rsq.get_average_ammo()
		mx += float(maxi(1, rsq.get_max_ammo()))
	return cur / mx if mx > 0.0 else 0.0


# ---------------------------------------------------------------------------
# Battle line (shield / shock infantry + free pikes)
# ---------------------------------------------------------------------------

static func _step_line(
	ai: Variant,
	world: Variant,
	intel: AITacticalIntel,
	k: Dictionary,
	plan: Dictionary,
	line_squads: Array[SquadSim],
	claims: Dictionary
) -> void:
	if line_squads.is_empty():
		return
	var terrain: TerrainHeightField = world.terrain as TerrainHeightField
	var fwd: Vector2 = intel.front_dir
	var right: Vector2 = intel.right_vec
	var form: int = int(k["form"])
	var conc: int = int(k["conc"])
	var cohesion: int = int(k["cohesion"])

	# --- Tier 1: everybody runs at the nearest enemy -----------------------
	if conc <= 0 and cohesion <= 0:
		for sq in line_squads:
			if ai.should_hesitate():
				continue
			ai.ensure_formation(sq, world, "line")
			var ne: SquadSim = intel.find_nearest_squad(sq.get_centroid(), intel.enemy_all)
			sq.issue_attack(ne.id, false)
		return

	# --- Line geometry -------------------------------------------------------
	var sorted_line: Array[SquadSim] = line_squads.duplicate()
	sorted_line.sort_custom(func(a: SquadSim, b: SquadSim) -> bool: return a.get_centroid().dot(right) < b.get_centroid().dot(right))
	var n: int = sorted_line.size()
	var min_f: float = INF
	var avg_f: float = 0.0
	var unengaged_n: int = 0
	for sq in sorted_line:
		if sq.engaged_in_melee:
			continue
		var f: float = sq.get_centroid().dot(fwd)
		min_f = minf(min_f, f)
		avg_f += f
		unengaged_n += 1
	if unengaged_n > 0:
		avg_f /= float(unengaged_n)
	else:
		min_f = intel.own_center.dot(fwd)
		avg_f = min_f

	var enemy_front_f: float = float(plan["enemy_front_f"])
	var line_f: float
	if String(plan["posture"]) == "hold":
		# Hold ground in front of our archers and make the enemy walk to us.
		var hf: float = float(ai.plan_state.get("hold_f", INF))
		if hf == INF:
			hf = avg_f
			if not intel.team_ranged.is_empty():
				var rf: float = 0.0
				for rsq in intel.team_ranged:
					rf += rsq.get_centroid().dot(fwd)
				hf = rf / float(intel.team_ranged.size()) + RANGED_BEHIND_LINE
			ai.plan_state["hold_f"] = hf
		line_f = minf(hf, enemy_front_f - 18.0)
	else:
		# Advance at the pace of the slowest squad so the line arrives as one.
		var step: float = 6.5 if cohesion >= 2 else 9.0
		line_f = (min_f if cohesion >= 1 else avg_f) + step
	plan["line_f"] = line_f
	var lat_c: float = float(plan["lat_center"])

	# --- Threats to our archers (guard duty) ---------------------------------
	var guard_target: Dictionary = {} # own squad id -> enemy squad
	if conc >= 1 and not intel.team_ranged.is_empty():
		for esq in intel.enemy_all:
			if esq.is_ranged() and esq.has_ammo():
				continue
			if esq.engaged_in_melee and not _is_engaging_any(esq, intel.team_ranged):
				continue
			var threat: bool = false
			for rsq in intel.team_ranged:
				if rsq.get_centroid().distance_to(esq.get_centroid()) < 15.0:
					threat = true
					break
			if not threat:
				continue
			var best_g: SquadSim = null
			var best_gd: float = 30.0
			for sq in sorted_line:
				if guard_target.has(sq.id) or (sq.engaged_in_melee and sq.get_centroid().distance_to(esq.get_centroid()) > 6.0):
					continue
				if esq.is_mounted() and float(sq.unit_def.get("anti_cavalry_mult", 1.0)) < 1.3 and not esq.engaged_in_melee:
					continue # plain infantry cannot catch free-running horsemen
				var gd: float = sq.get_centroid().distance_to(esq.get_centroid())
				if gd < best_gd:
					best_gd = gd
					best_g = sq
			if best_g != null:
				guard_target[best_g.id] = esq

	# --- Per squad -------------------------------------------------------------
	for i in range(n):
		var sq: SquadSim = sorted_line[i]
		if ai.should_hesitate():
			continue
		var pos: Vector2 = sq.get_centroid()
		var nearest: SquadSim = intel.find_nearest_squad(pos, intel.enemy_all)
		var d_near: float = pos.distance_to(nearest.get_centroid())
		# Do not let kiting horse archers bait holding infantry out of formation when ground/melee foes exist (AI-07)
		var d_engage: float = INF
		for esq in intel.enemy_all:
			if esq.is_horse_archer() and esq.has_ammo():
				continue
			var d_e: float = pos.distance_to(esq.get_centroid())
			if d_e < d_engage:
				d_engage = d_e
		if d_engage == INF:
			d_engage = d_near
		var has_shield: bool = float(sq.unit_def.get("shield_block_front", 0.0)) >= 0.35

		_line_formation(ai, world, sq, intel, form, has_shield, d_near)

		# Thrown weapons (throwing axes / javelins) pick their own priority target.
		if sq.has_thrown_weapon() and sq.has_thrown_ammo() and int(k["focus"]) >= 2:
			var tf: SquadSim = intel.pick_focus_fire_target(sq, world, int(k["focus"]), sq.get_thrown_weapon_kind() == "javelin")
			sq.set_focus_target(tf.id if tf != null else -1)

		if guard_target.has(sq.id):
			var gt: SquadSim = guard_target[sq.id] as SquadSim
			sq.issue_attack(gt.id, false)
			claims[gt.id] = int(claims.get(gt.id, 0)) + 1
			continue

		var fragile: bool = conc >= 2 and float(sq.unit_def.get("morale_base", 75.0)) < 62.0 and not intel.main_line_engaged
		var released: bool = (
			sq.engaged_in_melee
			or d_engage < (8.0 if fragile else ENGAGE_RADIUS)
			or intel.main_line_engaged and d_engage < ENGAGE_RADIUS + 10.0
			or _enemy_has_no_melee(intel)
			or cohesion <= 0 and world.elapsed_time > 8.0
		)
		if released:
			var tgt: SquadSim = _pick_melee_target(sq, intel, conc, claims)
			if tgt == null:
				tgt = nearest
			# Do not let a squad that is locked in melee turn away from its current foe.
			if sq.engaged_in_melee and sq.order == SquadSim.Order.ATTACK_SQUAD:
				var cur: SquadSim = world.get_squad(sq.target_squad_id)
				if cur != null and cur.get_fighting_count() > 0 and cur.get_centroid().distance_to(pos) < 9.0:
					tgt = cur
			if bool(k["shatter"]) and not sq.engaged_in_melee and d_near > 24.0:
				var rout_sq: SquadSim = intel.find_best_shatter_target(pos, 14.0)
				if rout_sq != null and rout_sq.get_alive_count() >= 8:
					sq.issue_attack(rout_sq.id, false, true)
					continue
			sq.issue_attack(tgt.id, false)
			claims[tgt.id] = int(claims.get(tgt.id, 0)) + 1
			continue

		# Keep the line: slot i along the frontage.
		var lat: float = lat_c + (float(i) - float(n - 1) * 0.5) * LINE_SPACING
		var slot: Vector2 = fwd * line_f + right * lat
		slot = terrain.clamp_position(slot, 9.0)
		if int(k["terrain"]) >= 2 and terrain.is_in_water(slot.x, slot.y):
			slot = terrain.clamp_position(slot - fwd * 5.0, 9.0)
		var face: Vector2 = (nearest.get_centroid() - slot).normalized() if int(k["form"]) >= 2 else fwd
		ai.move_or_hold(sq, slot, face, 3.0, true)


static func _line_formation(ai: Variant, world: Variant, sq: SquadSim, intel: AITacticalIntel, form: int, has_shield: bool, d_near: float) -> void:
	if not has_shield or form <= 0:
		ai.ensure_formation(sq, world, "line")
		return
	if form >= 3:
		# March fast in line; lock shields once arrows can reach us or contact is near.
		var arrows_in_reach: bool = false
		for esq in intel.enemy_ranged:
			if esq.get_centroid().distance_to(sq.get_centroid()) < float(esq.unit_def.get("attack_range", 36.0)) + 8.0:
				arrows_in_reach = true
				break
		if arrows_in_reach or d_near < 18.0 or sq.engaged_in_melee or _cav_near(intel, sq.get_centroid(), 24.0):
			ai.ensure_formation(sq, world, "shield_wall")
		else:
			ai.ensure_formation(sq, world, "line")
		return
	ai.ensure_formation(sq, world, "shield_wall")


static func _pick_melee_target(sq: SquadSim, intel: AITacticalIntel, conc: int, claims: Dictionary) -> SquadSim:
	var pos: Vector2 = sq.get_centroid()
	var is_pike: bool = float(sq.unit_def.get("anti_cavalry_mult", 1.0)) >= CombatResolver.PIKE_BRACE_ANTI_CAV_THRESHOLD
	var best: SquadSim = null
	var best_s: float = -INF
	for esq in intel.enemy_all:
		var ep: Vector2 = esq.get_centroid()
		var d: float = pos.distance_to(ep)
		var s: float = -d * 1.15
		if d > 45.0:
			s -= 25.0
		if esq.is_mounted():
			if esq.engaged_in_melee or esq.get_average_speed() < 2.5:
				s += 22.0 if is_pike else 4.0
			else:
				s -= 30.0 # cannot catch free horsemen on foot
		if conc >= 1:
			s += maxf(0.0, 55.0 - esq.morale) * 0.45
			if esq.is_ranged() and esq.has_ammo() and not esq.is_mounted():
				s += 6.0
		if conc >= 2:
			var cnt: int = int(claims.get(esq.id, 0))
			if esq.engaged_in_melee:
				s += 9.0
				var approach: Vector2 = (pos - ep).normalized()
				var dotf: float = intel.get_squad_facing(esq).dot(approach)
				if dotf < 0.3:
					s += 12.0 # we hit an already-pinned enemy in the flank
				if dotf < -0.35:
					s += 8.0
			if cnt >= 2:
				s -= float(cnt - 1) * 16.0
			# Shock infantry without shields is wasted against a frontal shield wall
			if float(sq.unit_def.get("shield_block_front", 0.0)) < 0.3 and esq.formation_id == "shield_wall" and not esq.engaged_in_melee:
				s -= 6.0
		if s > best_s:
			best_s = s
			best = esq
	return best


static func _enemy_has_no_melee(intel: AITacticalIntel) -> bool:
	for esq in intel.enemy_all:
		if not (esq.is_ranged() and esq.has_ammo()):
			return false
	return true


static func _is_engaging_any(esq: SquadSim, own: Array[SquadSim]) -> bool:
	for o in own:
		if o.engaged_in_melee and o.get_centroid().distance_to(esq.get_centroid()) < 7.0:
			return true
	return false


static func _cav_near(intel: AITacticalIntel, p: Vector2, r: float) -> bool:
	for ecav in intel.enemy_cav:
		if ecav.get_centroid().distance_to(p) < r:
			return true
	return false


# ---------------------------------------------------------------------------
# Pikes: anti-cavalry guard duty
# ---------------------------------------------------------------------------

static func _assign_pike_guards(intel: AITacticalIntel, k: Dictionary) -> Array[SquadSim]:
	var out: Array[SquadSim] = []
	if int(k["pike"]) <= 0 or intel.enemy_cav.is_empty() or intel.own_pikes.is_empty():
		return out
	# One pike squad per enemy heavy-cavalry squad (max = all pikes).
	var need: int = mini(intel.enemy_cav.size(), intel.own_pikes.size())
	if int(k["pike"]) <= 1:
		need = mini(need, 1)
	for i in range(need):
		out.append(intel.own_pikes[i])
	return out


static func _pair_guards_with_cavalry(intel: AITacticalIntel, guards: Array[SquadSim]) -> Dictionary:
	## Each guard covers a different enemy horse squad. When there are fewer pikes than enemy cavalry
	## squads, the most dangerous ones (closest to our archers / army) are covered first.
	var out: Dictionary = {} # guard id -> enemy cavalry squad
	if guards.is_empty() or intel.enemy_cav.is_empty():
		return out
	var threats: Array[SquadSim] = intel.enemy_cav.duplicate()
	var assets: Array[SquadSim] = intel.own_ranged if not intel.own_ranged.is_empty() else intel.own_all
	var danger: Dictionary = {}
	for ecav in threats:
		var ep: Vector2 = ecav.get_centroid()
		var d: float = ep.distance_to(intel.find_nearest_squad(ep, assets).get_centroid())
		danger[ecav.id] = d - float(ecav.get_fighting_count()) * 0.25
	threats.sort_custom(func(a: SquadSim, b: SquadSim) -> bool: return float(danger[a.id]) < float(danger[b.id]))
	var free: Array[SquadSim] = guards.duplicate()
	for ecav in threats:
		if free.is_empty():
			break
		var best: SquadSim = intel.find_nearest_squad(ecav.get_centroid(), free)
		out[best.id] = ecav
		free.erase(best)
	return out


static func _step_pike_guards(
	ai: Variant,
	world: Variant,
	intel: AITacticalIntel,
	k: Dictionary,
	plan: Dictionary,
	guards: Array[SquadSim],
	claims: Dictionary
) -> void:
	var terrain: TerrainHeightField = world.terrain as TerrainHeightField
	var pike: int = int(k["pike"])
	var cover: Dictionary = _pair_guards_with_cavalry(intel, guards)
	for idx in range(guards.size()):
		var psq: SquadSim = guards[idx]
		if ai.should_hesitate():
			continue
		ai.ensure_formation(psq, world, "line")
		var ppos: Vector2 = psq.get_centroid()

		# Stuck horses next to us are free kills (anti-cavalry multiplier applies in melee too).
		var stuck_cav: SquadSim = null
		for ecav in intel.enemy_cav:
			if (ecav.engaged_in_melee or ecav.get_average_speed() < 2.0) and ecav.get_centroid().distance_to(ppos) < (16.0 if pike >= 3 else 10.0):
				stuck_cav = ecav
				break
		if stuck_cav != null:
			psq.issue_attack(stuck_cav.id, false)
			claims[stuck_cav.id] = int(claims.get(stuck_cav.id, 0)) + 1
			continue

		var tcav: SquadSim = cover.get(psq.id, null) as SquadSim
		if tcav == null:
			tcav = intel.find_nearest_squad(ppos, intel.enemy_cav)
		var cav_pos: Vector2 = tcav.get_centroid()
		var d_cav: float = ppos.distance_to(cav_pos)
		var face_cav: Vector2 = (cav_pos - ppos).normalized()
		if face_cav.length_squared() < 0.001:
			face_cav = intel.front_dir

		var brace_d: float = 15.0 if pike <= 2 else 19.0
		if d_cav < brace_d:
			# Brace: HOLD order + low speed = braced; turn to meet the horses.
			var aligned: bool = psq.order == SquadSim.Order.HOLD and psq.target_facing.dot(face_cav) >= 0.85
			psq.order = SquadSim.Order.HOLD
			psq.target_facing = face_cav
			if not aligned:
				psq.target_pos = ppos
				psq.assign_slots_to_soldiers()
			continue

		# Interpose between the enemy cavalry and what it wants (our archers, else our line flank).
		var lead: float = 0.0 if pike <= 2 else 1.0
		var cav_pred: Vector2 = intel.predict_squad_pos(tcav, lead) if lead > 0.0 else cav_pos
		var asset: Vector2 = intel.own_center
		if not intel.team_ranged.is_empty():
			asset = intel.find_nearest_squad(cav_pred, intel.team_ranged).get_centroid()
		var dir: Vector2 = (cav_pred - asset).normalized()
		if dir.length_squared() < 0.001:
			dir = intel.front_dir
		var stand: float = clampf(asset.distance_to(cav_pred) * 0.35, 6.0, 14.0)
		var guard_pos: Vector2 = terrain.clamp_position(asset + dir * stand, 9.0)
		ai.move_or_hold(psq, guard_pos, (cav_pos - guard_pos).normalized(), 3.0, true)


# ---------------------------------------------------------------------------
# Foot ranged
# ---------------------------------------------------------------------------

static func _step_ranged(ai: Variant, world: Variant, intel: AITacticalIntel, k: Dictionary, plan: Dictionary) -> void:
	var terrain: TerrainHeightField = world.terrain as TerrainHeightField
	var fwd: Vector2 = intel.front_dir
	var right: Vector2 = intel.right_vec
	var focus: int = int(k["focus"])
	var kite: int = int(k["kite"])
	var form: int = int(k["form"])
	var n: int = intel.own_ranged.size()
	var line_f: float = float(plan.get("line_f", intel.own_center.dot(fwd) + RANGED_BEHIND_LINE))
	var lat_c: float = float(plan["lat_center"])
	var focus_counts: Dictionary = {}

	var sorted_r: Array[SquadSim] = intel.own_ranged.duplicate()
	sorted_r.sort_custom(func(a: SquadSim, b: SquadSim) -> bool: return a.get_centroid().dot(right) < b.get_centroid().dot(right))

	for i in range(n):
		var rsq: SquadSim = sorted_r[i]
		if ai.should_hesitate():
			continue
		var rpos: Vector2 = rsq.get_centroid()
		var st: Dictionary = ai.get_squad_state(rsq.id)
		var rng_r: float = float(rsq.unit_def.get("attack_range", 36.0))

		# Formation: loose only pays off against missiles and is deadly against horses.
		var horse_near: bool = _cav_near(intel, rpos, 26.0)
		if form >= 2 and not intel.enemy_ranged.is_empty() and not horse_near:
			ai.ensure_formation(rsq, world, "loose")
		else:
			ai.ensure_formation(rsq, world, "line")

		# Target
		var tgt: SquadSim = intel.pick_ranged_target(rsq, world, focus, focus_counts) # null at focus 0
		rsq.set_focus_target(tgt.id if tgt != null else -1)
		if tgt != null:
			focus_counts[tgt.id] = int(focus_counts.get(tgt.id, 0)) + 1
		var nearest: SquadSim = intel.find_nearest_squad(rpos, intel.enemy_all)
		var aim: SquadSim = tgt if tgt != null else nearest
		var face: Vector2 = (aim.get_centroid() - rpos).normalized()
		if face.length_squared() < 0.001:
			face = fwd
		var in_range: bool = intel.any_enemy_in_range(rsq, world, 0.97)

		# Threat response (kiting) -- only when it buys real safety.
		var kite_cd: float = maxf(0.0, float(st.get("kite_cd", 0.0)) - ai.decision_interval)
		st["kite_cd"] = kite_cd
		if kite >= 1 and kite_cd <= 0.0 and not rsq.engaged_in_melee:
			var threat: SquadSim = null
			var td: float = INF
			for esq in intel.enemy_all:
				if esq.is_ranged() and esq.has_ammo():
					continue
				if esq.engaged_in_melee and esq.get_centroid().distance_to(rpos) > 7.0:
					continue
				var dd: float = rpos.distance_to(esq.get_centroid())
				if dd < td:
					td = dd
					threat = esq
			var kite_r: float = 9.0 if kite <= 1 else 12.0
			if threat != null and td < kite_r and not threat.is_mounted():
				var away: Vector2 = (rpos - threat.get_centroid()).normalized()
				if away.length_squared() < 0.001:
					away = -fwd
				var dest: Vector2 = rpos + away * 9.0
				if kite >= 3:
					var screen: SquadSim = intel.find_nearest_squad(rpos, intel.team_melee_foot())
					if screen != null and screen.get_centroid().distance_to(rpos) < 24.0:
						var behind: Vector2 = screen.get_centroid() - fwd * 9.0
						dest = rpos + (away * 0.5 + (behind - rpos).normalized() * 0.5).normalized() * 9.0
				dest = terrain.clamp_position(dest, 9.0)
				if int(k["terrain"]) >= 2 and terrain.is_in_water(dest.x, dest.y):
					dest = terrain.clamp_position(rpos + Vector2(-away.y, away.x) * 9.0, 9.0)
				rsq.issue_move(dest, face)
				st["kite_cd"] = 1.8 if kite >= 3 else 1.0
				continue

		# Planted shooters: if something worth shooting is in range, stand still and shoot.
		if in_range:
			ai.move_or_hold(rsq, rpos, face, 99.0, false)
			continue

		# Opening high-ground pick (only if it is close: walking costs volleys)
		if bool(k["high_ground"]) and world.elapsed_time < 6.0 and not st.has("hg_done"):
			st["hg_done"] = true
			var z_min: float = -54.0 if ai.team == 1 else 10.0
			var z_max: float = -10.0 if ai.team == 1 else 54.0
			var hg: Vector2 = intel.find_tactical_ranged_position(rsq, world, z_min, z_max, int(k["terrain"]))
			if hg.distance_to(rpos) < 11.0 and terrain.get_height(hg.x, hg.y) > terrain.get_height(rpos.x, rpos.y) + 0.8:
				st["hg_pos"] = hg
		if st.has("hg_pos") and world.elapsed_time < 12.0 and not in_range:
			var hgp: Vector2 = st["hg_pos"] as Vector2
			if rpos.distance_to(hgp) > 2.5:
				rsq.issue_move(hgp, face)
				continue

		# Nothing in range: move up behind the battle line toward the nearest enemy.
		var desired: Vector2
		if focus <= 0 or n == 0:
			desired = rpos.lerp(nearest.get_centroid(), 0.3)
		else:
			var lat: float = lat_c + (float(i) - float(n - 1) * 0.5) * (LINE_SPACING * 1.15)
			var post_f: float = line_f - RANGED_BEHIND_LINE
			desired = fwd * post_f + right * lat
			# If even the post is out of range, close toward the nearest enemy but stay behind the line.
			var ne_c: Vector2 = nearest.get_centroid()
			var need: float = desired.distance_to(ne_c) - rng_r * 0.9
			if need > 0.0:
				desired = desired + (ne_c - desired).normalized() * minf(need, 10.0)
			if _enemy_has_no_melee(intel):
				desired = rpos.lerp(ne_c, 0.35)
			elif not intel.team_melee_foot().is_empty():
				var max_f: float = line_f - 4.0
				var df: float = desired.dot(fwd)
				if df > max_f:
					desired -= fwd * (df - max_f)
		desired = terrain.clamp_position(desired, 9.0)
		if world.elapsed_time < (8.0 if kite <= 1 else 0.0) and focus <= 1:
			ai.move_or_hold(rsq, rpos, face, 99.0, false)
			continue
		ai.move_or_hold(rsq, desired, face, 3.5, false)


# ---------------------------------------------------------------------------
# Heavy cavalry
# ---------------------------------------------------------------------------

static func _step_cavalry(ai: Variant, world: Variant, intel: AITacticalIntel, k: Dictionary, plan: Dictionary) -> void:
	var terrain: TerrainHeightField = world.terrain as TerrainHeightField
	var cav: int = int(k["cav"])
	var cycle: bool = bool(k["cycle"])
	var fwd: Vector2 = intel.front_dir
	var right: Vector2 = intel.right_vec
	var cav_claims: Dictionary = {}

	for ci in range(intel.own_cavalry.size()):
		var csq: SquadSim = intel.own_cavalry[ci]
		if ai.should_hesitate():
			continue
		var cpos: Vector2 = csq.get_centroid()
		ai.ensure_formation(csq, world, _cavalry_formation(ai, csq, k))

		if cav <= 0:
			csq.issue_attack(intel.find_nearest_squad(cpos, intel.enemy_all).id, true)
			continue

		var st: Dictionary = ai.get_squad_state(csq.id)
		var phase: String = String(st.get("cav_phase", "reserve"))

		# --- Pullout phase (cycle charge): ride clear, rebuild momentum, hit again ---
		if phase == "pullout":
			var pt: float = float(st.get("pullout_time", 0.0)) + ai.decision_interval
			st["pullout_time"] = pt
			var dest_p: Vector2 = st.get("pullout_dest", cpos) as Vector2
			if cpos.distance_to(dest_p) > 3.5 and pt < 2.6:
				csq.issue_move(dest_p, (dest_p - cpos).normalized())
				continue
			phase = "charge"
			st["pullout_time"] = 0.0
			st["melee_time"] = 0.0

		# --- Rest when blown (fatigued horses hit like ponies) ---
		if cav >= 3 and not csq.engaged_in_melee and csq.get_average_stamina() < 22.0:
			st["resting"] = true
		if bool(st.get("resting", false)):
			if csq.get_average_stamina() > 55.0 or csq.engaged_in_melee:
				st["resting"] = false
				st.erase("rest_pos")
			else:
				# Rest in place (HOLD recovers fastest); only drift back if enemy missiles can reach us.
				if not st.has("rest_pos"):
					var back: Vector2 = cpos - fwd * (10.0 if _enemy_ranged_near(intel, cpos, 40.0) else 0.0)
					st["rest_pos"] = terrain.clamp_position(back, 9.0)
				var threat_c: SquadSim = intel.find_nearest_squad(cpos, intel.enemy_cav)
				if threat_c == null or threat_c.get_centroid().distance_to(cpos) > 14.0:
					ai.move_or_hold(csq, st["rest_pos"] as Vector2, fwd, 5.0, false)
					st["cav_phase"] = "reserve"
					continue
				st["resting"] = false

		# Meet a charge with a charge: horses caught standing or trotting lose the clash badly.
		if cav >= 2 and not csq.engaged_in_melee:
			var incoming: SquadSim = _incoming_cavalry(intel, csq)
			if incoming != null:
				csq.issue_attack(incoming.id, true)
				st["cav_phase"] = "charge"
				continue

		var tgt: SquadSim = _pick_cavalry_target(csq, intel, cav, cav_claims, st)
		if tgt == null:
			tgt = intel.find_nearest_squad(cpos, intel.enemy_all)

		# Only horse archers left: lances cannot catch them. Wait (and recover) until one halts nearby.
		if cav >= 2 and not csq.engaged_in_melee and _enemy_only_horse_archers(intel):
			var prey: SquadSim = null
			for ehs in intel.enemy_horse_archers:
				if (ehs.engaged_in_melee or ehs.get_average_speed() < 2.5) and ehs.get_centroid().distance_to(cpos) < 30.0:
					prey = ehs
					break
			if prey != null:
				csq.issue_attack(prey.id, true)
				st["cav_phase"] = "charge"
			else:
				# Shadow our own horse archers: enemy archers that halt to duel them come into lance reach.
				var wait_p: Vector2 = cpos
				if not intel.own_horse_archers.is_empty() and cav >= 3:
					var hc: Vector2 = Vector2.ZERO
					for ohs in intel.own_horse_archers:
						hc += ohs.get_centroid()
					hc /= float(intel.own_horse_archers.size())
					wait_p = terrain.clamp_position(hc - fwd * 7.0 + right * (6.0 if ci % 2 == 0 else -6.0), 9.0)
				ai.move_or_hold(csq, wait_p, fwd, 9.0, false)
				st["cav_phase"] = "reserve"
			continue

		# Bodyguard our horse archers: hit enemy horsemen that commit onto them (from their flank).
		if cav >= 3 and not csq.engaged_in_melee and not intel.team_horse_archers.is_empty():
			var raider: SquadSim = null
			for ecav in intel.enemy_cav:
				for ohs in intel.team_horse_archers:
					if ecav.get_centroid().distance_to(ohs.get_centroid()) < 16.0 and cpos.distance_to(ecav.get_centroid()) < 34.0:
						raider = ecav
						break
				if raider != null:
					break
			if raider != null:
				csq.issue_attack(raider.id, true)
				st["cav_phase"] = "charge"
				continue
		var tpos: Vector2 = tgt.get_centroid()
		var dist_t: float = cpos.distance_to(tpos)
		var tval: float = float(st.get("last_target_score", 0.0))

		# --- Reserve / timing (tier 4+): wait for the anvil unless a juicy target is exposed ---
		if cav >= 3 and not csq.engaged_in_melee and phase != "charge":
			var juicy: bool = tval >= 30.0 and not _free_enemy_cav_near(intel, tpos, 30.0) and not _screened(intel, tgt, 15.0)
			var enemy_no_foot: bool = true # a pure horse horde (foot archers count as foot: they are an anvil target)
			for esq in intel.enemy_all:
				if not esq.is_mounted():
					enemy_no_foot = false
					break
			var lines_locked: bool = intel.main_line_engaged or _enemy_line_engaged(intel)
			if enemy_no_foot:
				# Versus horse hordes there is no anvil to wait for, and waiting only hands them the first charge.
				lines_locked = true
			var cmd_hold: bool = cav >= 4 and csq.is_commander_squad and world.elapsed_time < 14.0 and not lines_locked
			if (not juicy and not lines_locked and world.elapsed_time < 60.0) or cmd_hold:
				var side: float = float(st.get("flank_side", 0.0))
				if absf(side) < 0.5:
					side = 1.0 if (cpos - intel.own_center).dot(right) >= 0.0 else -1.0
					st["flank_side"] = side
				var foot: Array[SquadSim] = intel.team_melee_foot()
				var base_c: Vector2 = intel.own_center
				if not foot.is_empty():
					base_c = Vector2.ZERO
					for fsq in foot:
						base_c += fsq.get_centroid()
					base_c /= float(foot.size())
				var stage: Vector2 = base_c + right * (side * 24.0) - fwd * 2.0
				if foot.is_empty():
					stage = base_c - fwd * 8.0 + right * (side * 8.0)
				# Keep the stage point fixed unless the army it is anchored on actually moves.
				if st.has("stage_pos") and (st["stage_base"] as Vector2).distance_to(base_c) < 8.0:
					stage = st["stage_pos"] as Vector2
				else:
					st["stage_pos"] = stage
					st["stage_base"] = base_c
				# Counter an enemy cavalry squad that commits into our half while we wait.
				# Counter-charge enemy horsemen only once they are stuck in melee (a joust is a coin flip).
				var diver: SquadSim = null
				for ecav in intel.enemy_cav:
					if ecav.engaged_in_melee and cpos.distance_to(ecav.get_centroid()) < 40.0 and not intel.is_segment_blocked_by_pikes(cpos, ecav.get_centroid(), 12.0):
						diver = ecav
						break
				if diver != null:
					csq.issue_attack(diver.id, true)
					st["cav_phase"] = "charge"
					continue
				ai.move_or_hold(csq, terrain.clamp_position(stage, 9.0), fwd, 6.0, false)
				st["cav_phase"] = "reserve"
				continue

		cav_claims[tgt.id] = int(cav_claims.get(tgt.id, 0)) + 1

		if cav == 1:
			# Basic discipline: do not ride out alone before the infantry is moving / in contact.
			if not csq.engaged_in_melee and not intel.main_line_engaged and world.elapsed_time < 10.0 and dist_t > 22.0 					and not intel.own_infantry.is_empty() and not tgt.is_mounted():
				ai.move_or_hold(csq, cpos, fwd, 6.0, false)
				st["cav_phase"] = "reserve"
				continue
			csq.issue_attack(tgt.id, true)
			st["cav_phase"] = "charge"
			continue

		# --- Melee bookkeeping & cycle-charge pullout ---
		var mt: float = float(st.get("melee_time", 0.0))
		if csq.engaged_in_melee:
			mt += ai.decision_interval
		else:
			mt = maxf(0.0, mt - ai.decision_interval)
		st["melee_time"] = mt
		var near_braced: bool = intel.is_near_braced_pikes(cpos, 11.0)
		if (cycle or near_braced) and csq.engaged_in_melee:
			var foe: SquadSim = intel.find_nearest_squad(cpos, intel.enemy_all)
			var foe_is_foot: bool = not foe.is_mounted()
			var foe_tough: bool = foe.morale > 28.0 and foe.get_fighting_count() >= 5
			var foe_archers: bool = foe.is_ranged() and foe.has_ammo()
			var stay_t: float = 2.0 if cav >= 4 else 2.8
			if near_braced or (cycle and foe_is_foot and foe_tough and not foe_archers and mt >= stay_t and csq.get_average_stamina() > 28.0):
				var away: Vector2 = (cpos - foe.get_centroid()).normalized()
				if away.length_squared() < 0.001:
					away = -fwd
				var fs: float = intel.pick_best_flank_side(cpos, foe.get_centroid(), world, int(k["terrain"]))
				var pdir: Vector2 = (away * 0.8 + right * (fs * 0.4)).normalized()
				var pdest: Vector2 = terrain.clamp_position(cpos + pdir * 15.0, 9.0)
				var clear: bool = true
				for oe in intel.enemy_all:
					if oe.id != foe.id and oe.get_centroid().distance_to(pdest) < 9.0:
						clear = false
						break
				if clear or near_braced:
					st["cav_phase"] = "pullout"
					st["pullout_dest"] = pdest
					st["pullout_time"] = 0.0
					st["melee_time"] = 0.0
					csq.issue_move(pdest, pdir)
					continue

		if csq.engaged_in_melee:
			# Stay on whatever we are carving up; switching mid-scrum wastes the swing.
			var cur: SquadSim = world.get_squad(csq.target_squad_id)
			if cur != null and cur.get_fighting_count() > 0 and cur.get_centroid().distance_to(cpos) < 10.0:
				st["cav_phase"] = "charge"
				continue
			csq.issue_attack(tgt.id, true)
			st["cav_phase"] = "charge"
			continue

		# --- Approach: hit flank/rear, route around pikes ---
		var facing_t: Vector2 = intel.get_squad_facing(tgt)
		var from_t: Vector2 = (cpos - tpos).normalized()
		var frontal: bool = facing_t.dot(from_t) > 0.35 and not (tgt.is_ranged() and tgt.has_ammo())
		var shield_front: bool = frontal and float(tgt.unit_def.get("shield_block_front", 0.0)) >= 0.35
		var pike_clear: float = 15.0 if cav >= 3 else 12.0
		var blocked: bool = intel.is_segment_blocked_by_pikes(cpos, tpos, pike_clear, tgt.id)
		var need_flank: bool = blocked or ((shield_front or tgt.is_braced()) and frontal and dist_t > 12.0 and cav >= 2 and not tgt.is_mounted())
		if not need_flank:
			csq.issue_attack(tgt.id, true)
			st["cav_phase"] = "charge"
			continue
		var side_f: float = float(st.get("flank_side", 0.0))
		if absf(side_f) < 0.5 or phase != "flank":
			side_f = intel.pick_best_flank_side(cpos, tpos, world, int(k["terrain"]))
			st["flank_side"] = side_f
		var t_right: Vector2 = Vector2(-facing_t.y, facing_t.x)
		if t_right.dot(right) < 0.0:
			t_right = -t_right
		var wp: Vector2 = tpos - facing_t * 11.0 + t_right * (side_f * 13.0)
		wp = terrain.clamp_position(wp, 8.0)
		if cpos.distance_to(wp) < 7.0 or (not blocked and facing_t.dot(from_t) < 0.2):
			csq.issue_attack(tgt.id, true)
			st["cav_phase"] = "charge"
		else:
			csq.issue_move(wp, (tpos - wp).normalized())
			st["cav_phase"] = "flank"

	# The state machine above can change phase after the formation was picked this tick.
	# Settle each squad on the formation of its new phase now, so reserves never sit
	# in wedge for a decision interval and never flip wedge <-> loose twice per tick.
	if bool(k["reserve_loose"]):
		for csq in intel.own_cavalry:
			ai.ensure_formation(csq, world, _cavalry_formation(ai, csq, k))


## Shock cavalry charges in wedge but waits in loose order: loose takes ~half the missile
## damage of wedge (formations.json ranged_vuln_mult), and reserves mostly stand under fire.
static func _cavalry_formation(ai: Variant, csq: SquadSim, k: Dictionary) -> String:
	var charge_form: String = "wedge" if int(k["form"]) >= 1 else "line"
	if not bool(k["reserve_loose"]) or csq.has_ammo() or csq.engaged_in_melee:
		return charge_form
	var phase: String = String(ai.get_squad_state(csq.id).get("cav_phase", ""))
	return "loose" if phase == "reserve" else charge_form


static func _incoming_cavalry(intel: AITacticalIntel, csq: SquadSim) -> SquadSim:
	var cpos: Vector2 = csq.get_centroid()
	for ecav in intel.enemy_cav:
		if ecav.engaged_in_melee:
			continue
		var ep: Vector2 = ecav.get_centroid()
		var d: float = cpos.distance_to(ep)
		if d > 24.0:
			continue
		var v: Vector2 = intel.predict_squad_pos(ecav, 1.0) - ep
		if v.length() < 4.0:
			continue
		if v.normalized().dot((cpos - ep).normalized()) > 0.55:
			return ecav
	return null


static func _screened(intel: AITacticalIntel, tgt: SquadSim, r: float) -> bool:
	for esq in intel.enemy_all:
		if esq.id == tgt.id or esq.is_mounted() or esq.engaged_in_melee or (esq.is_ranged() and esq.has_ammo()):
			continue
		if esq.get_centroid().distance_to(tgt.get_centroid()) < r:
			return true
	return false


static func _enemy_only_horse_archers(intel: AITacticalIntel) -> bool:
	if intel.enemy_horse_archers.is_empty():
		return false
	return intel.enemy_all.size() == intel.enemy_horse_archers.size()


static func _enemy_ranged_near(intel: AITacticalIntel, p: Vector2, r: float) -> bool:
	for esq in intel.enemy_ranged:
		if esq.get_centroid().distance_to(p) < r:
			return true
	return false


static func _free_enemy_cav_near(intel: AITacticalIntel, p: Vector2, r: float) -> bool:
	for ecav in intel.enemy_cav:
		if not ecav.engaged_in_melee and ecav.get_centroid().distance_to(p) < r:
			return true
	return false


static func _enemy_line_engaged(intel: AITacticalIntel) -> bool:
	for esq in intel.enemy_infantry:
		if esq.engaged_in_melee:
			return true
	return false


static func _pick_cavalry_target(csq: SquadSim, intel: AITacticalIntel, cav: int, cav_claims: Dictionary, st: Dictionary) -> SquadSim:
	var cpos: Vector2 = csq.get_centroid()
	var best: SquadSim = null
	var best_s: float = -INF
	for esq in intel.enemy_all:
		var ep: Vector2 = esq.get_centroid()
		var d: float = cpos.distance_to(ep)
		var s: float = 40.0 - d * 0.55
		var anti_cav: float = float(esq.unit_def.get("anti_cavalry_mult", 1.0))
		var facing: Vector2 = intel.get_squad_facing(esq)
		var dot_front: float = facing.dot((cpos - ep).normalized())

		if esq.is_horse_archer():
			if esq.engaged_in_melee or esq.get_average_speed() < 2.5:
				s += 18.0 # halted to shoot: loose formation, no momentum -> ride them down
			else:
				s -= 28.0
		elif esq.is_ranged() and esq.has_ammo():
			s += 34.0
			if cav >= 2:
				for einf in intel.enemy_infantry:
					if not einf.engaged_in_melee and einf.get_centroid().distance_to(ep) < 9.0:
						s -= 14.0
						break
		elif esq.is_mounted():
			if esq.engaged_in_melee:
				s += 22.0
			elif cav >= 3:
				s -= 6.0
		elif anti_cav >= CombatResolver.PIKE_BRACE_ANTI_CAV_THRESHOLD:
			if cav >= 2:
				if esq.is_braced() and dot_front > 0.1:
					s -= 70.0
				elif not esq.engaged_in_melee:
					s -= 36.0
				elif dot_front < 0.0:
					s += 14.0
				else:
					s -= 20.0
		else:
			if esq.engaged_in_melee and cav >= 2:
				s += 26.0
				if dot_front < 0.2:
					s += 14.0
			elif cav >= 2 and esq.formation_id == "shield_wall" and dot_front > 0.3:
				s -= 10.0

		if cav >= 2:
			s += maxf(0.0, 50.0 - esq.morale) * 0.6
			# Threat to our archers
			for orsq in intel.team_ranged:
				if orsq.get_centroid().distance_to(ep) < 12.0 and not esq.is_ranged():
					s += 16.0
					break
			# Targets surrounded by unengaged pikes are traps
			if anti_cav < CombatResolver.PIKE_BRACE_ANTI_CAV_THRESHOLD:
				for psq in intel.enemy_pikes:
					if psq.get_fighting_count() < 4 or psq.engaged_in_melee:
						continue
					var dp: float = ep.distance_to(psq.get_centroid())
					if dp < 15.0:
						s -= (15.0 - dp) * 3.0
			if intel.is_segment_blocked_by_pikes(cpos, ep, 13.0, esq.id):
				s -= 18.0
		if cav >= 3:
			s -= float(cav_claims.get(esq.id, 0)) * 10.0
			if esq.is_commander_squad and anti_cav < CombatResolver.PIKE_BRACE_ANTI_CAV_THRESHOLD:
				s += 8.0
		if s > best_s:
			best_s = s
			best = esq
	if best != null:
		# Distance-free value of the chosen target (used by the reserve logic to decide on early strikes)
		st["last_target_score"] = best_s - (40.0 - cpos.distance_to(best.get_centroid()) * 0.55)
	return best


# ---------------------------------------------------------------------------
# Horse archers (Cantabrian circle skirmishing; proven doctrine kept from the previous AI)
# ---------------------------------------------------------------------------

static func _step_horse_archers(ai: Variant, world: Variant, intel: AITacticalIntel, k: Dictionary) -> void:
	_step_horse_archer_squads(ai, world, intel, int(k["form"]), int(k["ha"]), int(k["focus"]), int(k["terrain"]), bool(k["ha_orbit"]))


static func _step_horse_archer_squads(
	ai: Variant,
	world: Variant,
	intel: AITacticalIntel,
	form_skill: int,
	ha_skill: int,
	focus_skill: int,
	_terrain_skill: int,
	ha_orbit: bool = false
) -> void:
	var terrain: TerrainHeightField = world.terrain as TerrainHeightField
	var ha_idx: int = 0

	# Tier 4 & 5: pick a single shared priority focus target for all horse archers to melt 1 enemy squad at a time!
	var shared_ha_tgt: SquadSim = null
	if focus_skill >= 3 and not intel.own_horse_archers.is_empty():
		shared_ha_tgt = intel.pick_focus_fire_target(intel.own_horse_archers[0], world, focus_skill)

	for hasq in intel.own_horse_archers:
		if ai.should_hesitate():
			ha_idx += 1
			continue

		if form_skill >= 2:
			ai.ensure_formation(hasq, world, "loose")
		else:
			ai.ensure_formation(hasq, world, "line")

		var ha_pos: Vector2 = hasq.get_centroid()
		var nearest_threat: SquadSim = intel.find_nearest_squad(ha_pos, intel.enemy_all)
		var threat_pos: Vector2 = nearest_threat.get_centroid()
		var dist_threat: float = ha_pos.distance_to(threat_pos)

		# Separate true melee/cavalry pursuer threat from ranged-only enemies
		var melee_pursuer: SquadSim = null
		var dist_melee_pursuer: float = INF
		for esq in intel.enemy_all:
			if esq.is_ranged() and esq.has_ammo():
				continue
			var dm: float = ha_pos.distance_to(esq.get_centroid())
			if dm < dist_melee_pursuer:
				dist_melee_pursuer = dm
				melee_pursuer = esq

		# Tier 1 Easy: clumsy stop-and-shoot in tight line without proper Cantabrian kiting or focus fire
		if ha_skill == 0:
			hasq.set_focus_target(-1)
			var face_e: Vector2 = (threat_pos - ha_pos).normalized()
			if dist_threat > 30.0:
				hasq.issue_move(terrain.clamp_position(ha_pos.lerp(threat_pos, 0.35), 9.0), face_e)
			else:
				ai.move_or_hold(hasq, ha_pos, face_e, 4.0, false)
			ha_idx += 1
			continue

		if not ai.ha_orbit_signs.has(hasq.id):
			ai.ha_orbit_signs[hasq.id] = 1.0 if (ha_idx % 2 == 0) else -1.0
		var orbit_sign: float = float(ai.ha_orbit_signs[hasq.id])

		# Priority focus-fire target for Tier 3..5 horse archers
		var focus_tgt: SquadSim = intel.pick_focus_fire_target(hasq, world, focus_skill)
		if focus_skill >= 4 and shared_ha_tgt != null and ha_pos.distance_to(shared_ha_tgt.get_centroid()) <= float(hasq.unit_def.get("attack_range", 36.0)) + 4.0:
			focus_tgt = shared_ha_tgt
		hasq.set_focus_target(focus_tgt.id if focus_tgt != null else -1)

		var eff_range: float = float(hasq.unit_def.get("attack_range", 36.0))
		var aim_tgt: SquadSim = focus_tgt if focus_tgt != null else nearest_threat
		var dist_aim: float = ha_pos.distance_to(aim_tgt.get_centroid())

		# Tier 3..5 Stamina & Accuracy Mastery:
		# In a pure archer/horse-archer duel (aiming at enemy ranged with no melee pursuer within 25m),
		# halt in loose formation for maximum accuracy & stamina conservation; vs infantry/lancers, keep Cantabrian orbit!
		if ha_skill >= 2 and aim_tgt.is_ranged() and dist_melee_pursuer >= 25.0 and dist_threat >= 16.0 and dist_aim <= eff_range * 0.90:
			var aim_dir: Vector2 = (aim_tgt.get_centroid() - ha_pos).normalized()
			if ha_orbit and focus_tgt != null and _duel_orbit_step(ai, terrain, hasq, ha_pos, focus_tgt):
				ha_idx += 1
				continue
			ai.move_or_hold(hasq, ha_pos, aim_dir, 4.0, false)
			ha_idx += 1
			continue

		var harass_target: SquadSim = nearest_threat
		if dist_melee_pursuer < 22.0 and melee_pursuer != null:
			harass_target = melee_pursuer
		elif dist_threat > 21.0:
			if ha_skill >= 3 and focus_tgt != null:
				harass_target = focus_tgt
			elif not intel.enemy_infantry.is_empty():
				harass_target = intel.find_nearest_squad(ha_pos, intel.enemy_infantry)

		var active_threat_pos: Vector2 = melee_pursuer.get_centroid() if (melee_pursuer != null and dist_melee_pursuer < 22.0) else threat_pos
		var active_threat_dist: float = dist_melee_pursuer if (melee_pursuer != null and dist_melee_pursuer < 22.0) else dist_threat
		var tgt_pos: Vector2 = harass_target.get_centroid()
		var dist_tgt: float = ha_pos.distance_to(tgt_pos)
		var min_standoff: float = clampf(eff_range * (0.42 if ha_skill == 1 else 0.50), 15.0, 22.0)
		var max_standoff: float = clampf(eff_range * 0.80, 24.0, 32.0)
		var ideal_r: float = 0.5 * (min_standoff + max_standoff)
		var default_away_y: float = -1.0 if ai.team == 1 else 1.0

		var res: Dictionary = SquadSim.compute_horse_archer_skirmish_steer(
			ha_pos,
			active_threat_pos,
			tgt_pos,
			active_threat_dist < min_standoff,
			dist_tgt,
			max_standoff,
			ideal_r,
			orbit_sign,
			default_away_y,
			18.0,
			18.0,
			14.0,
			0.52
		)
		ai.ha_orbit_signs[hasq.id] = float(res["orbit_sign"])
		var steer_dir: Vector2 = res["steer"] as Vector2
		var step_dist: float = float(res["step"])

		var dest: Vector2 = terrain.clamp_position(ha_pos + steer_dir * step_dist, 9.0)
		hasq.issue_move(dest, steer_dir)
		ha_idx += 1


## Stationary archer duels hand the enemy predictable aimed volleys. Drift tangentially at
## the same standoff instead; when blown, stand and recover to 55 stamina before moving again.
## Returns false when the squad should simply hold this tick.
static func _duel_orbit_step(ai: Variant, terrain: TerrainHeightField, hasq: SquadSim, ha_pos: Vector2, target: SquadSim) -> bool:
	var st: Dictionary = ai.get_squad_state(hasq.id)
	var stamina: float = hasq.get_average_stamina()
	if stamina < 25.0:
		st["duel_rest"] = true
	if bool(st.get("duel_rest", false)):
		if stamina < 55.0:
			return false
		st["duel_rest"] = false
	var away: Vector2 = (ha_pos - target.get_centroid()).normalized()
	var tangent: Vector2 = Vector2(-away.y, away.x)
	var sign_value: float = float(ai.ha_orbit_signs.get(hasq.id, 1.0))
	var dest: Vector2 = terrain.clamp_position(ha_pos + tangent * sign_value * 10.0, 9.0)
	if dest.distance_to(ha_pos) < 6.0:
		sign_value = -sign_value
		dest = terrain.clamp_position(ha_pos + tangent * sign_value * 10.0, 9.0)
	ai.ha_orbit_signs[hasq.id] = sign_value
	hasq.issue_move(dest, tangent * sign_value)
	return true
