class_name CampaignNpcSim
extends RefCounted
## Kingdom lords, caravans, roaming bandits, NPC resupply/respawn, and tavern companions.

const FLEE_ESCAPE_ANGLES_DEG: Array[float] = [
	0.0, 22.0, -22.0, 45.0, -45.0, 68.0, -68.0,
	90.0, -90.0, 112.0, -112.0, 132.0, -132.0, 150.0, -150.0,
]


func compute_flee_target(world: CampaignWorld, party: CampaignParty, threat_pos: Vector2, step_dist: float = 18.0) -> Vector2:
	## Computes a passable flee waypoint that steers cleanly around coastlines, mountains, rivers,
	## and map corners — allowing lateral & obtuse-angle breakouts (>90 deg from pursuit vector)
	## whenever running straight away is blocked, while maintaining heading continuity to avoid jitter.
	var origin: Vector2 = party.pos
	var rel: Vector2 = origin - threat_pos
	var cur_threat_dist: float = rel.length()
	var away: Vector2 = (rel / cur_threat_dist) if cur_threat_dist > 0.05 else Vector2(1.0, 0.0)

	var prev_dir: Vector2 = Vector2.ZERO
	if party.is_moving and party.target_pos.distance_squared_to(origin) > 0.36:
		prev_dir = (party.target_pos - origin).normalized()
	elif party.facing.length_squared() > 0.01:
		prev_dir = party.facing.normalized()

	var best_pos: Vector2 = Vector2.ZERO
	var best_score: float = -INF
	var ray_step: float = 2.0
	var max_steps: int = maxi(2, int(ceil(step_dist / ray_step)))

	for ang_deg: float in FLEE_ESCAPE_ANGLES_DEG:
		var dir: Vector2 = away.rotated(deg_to_rad(ang_deg))
		var clear_dist: float = 0.0
		var last_clear: Vector2 = origin
		for s_i: int in range(1, max_steps + 1):
			var d_probe: float = minf(step_dist, float(s_i) * ray_step)
			var probe: Vector2 = origin + dir * d_probe
			if not world.terrain.is_passable(probe.x, probe.y):
				break
			clear_dist = d_probe
			last_clear = probe
		if clear_dist < 1.5:
			continue

		# Measure closest approach to the pursuer along this escape segment so we avoid
		# cutting directly across the pursuer's face unless it is the only open way out.
		var min_t_dist: float = last_clear.distance_to(threat_pos)
		for frac: float in [0.35, 0.68]:
			var mid_p: Vector2 = origin.lerp(last_clear, frac)
			min_t_dist = minf(min_t_dist, mid_p.distance_to(threat_pos))

		# Count open neighboring directions around destination so open terrain beats tight corners.
		var open_n: int = 0
		for off: Vector2 in [Vector2(3.5, 0.0), Vector2(-3.5, 0.0), Vector2(0.0, 3.5), Vector2(0.0, -3.5)]:
			var np: Vector2 = last_clear + off
			if world.terrain.is_passable(np.x, np.y):
				open_n += 1

		var forward_dot: float = dir.dot(away) # +1 = straight away, 0 = 90 deg, -0.7 = 135 deg obtuse breakout
		var dist_gain: float = last_clear.distance_to(threat_pos) - cur_threat_dist
		var score: float = clear_dist * 1.65 + dist_gain * 0.55 + forward_dot * 4.5 + float(open_n) * 1.15
		if prev_dir != Vector2.ZERO:
			score += prev_dir.dot(dir) * 2.6
		var safe_floor: float = maxf(2.6, cur_threat_dist * 0.55)
		if min_t_dist < safe_floor:
			score -= (safe_floor - min_t_dist) * 3.8

		if score > best_score:
			best_score = score
			best_pos = last_clear

	if best_score > -INF:
		return best_pos
	return world.terrain.clamp_to_passable(origin + away * step_dist)


func _apply_flee_target(world: CampaignWorld, party: CampaignParty, threat_pos: Vector2, step_dist: float) -> void:
	party.target_pos = compute_flee_target(world, party, threat_pos, step_dist)
	if not party.nav_path.is_empty() and world.terrain.is_segment_clear(party.pos, party.target_pos):
		party.nav_path.clear()


func _get_lord_daily_food_need(world: CampaignWorld, lord: CampaignParty) -> float:
	if lord == null:
		return 0.4
	return maxf(0.4, lord.get_daily_food_need(world.rules) * 0.65)


func _get_lord_food_days_remaining(world: CampaignWorld, lord: CampaignParty) -> float:
	if lord == null:
		return 99.0
	var daily: float = _get_lord_daily_food_need(world, lord)
	if daily <= 0.001:
		return 99.0
	return lord.get_total_food_rations(world.item_catalog) / daily


func _lord_needs_replenish(world: CampaignWorld, lord: CampaignParty) -> bool:
	# Once returning, stay committed until _replenish_lord_troops finishes the town stop.
	if lord.ai_state == "replenish":
		return true
	var replenish_ratio: float = float(world.rules.get("lord_replenish_ratio", 0.68))
	var lord_hero: CampaignHero = lord.get_primary_lord_hero()
	var ready: int = lord.get_ready_troops()
	return (
		ready < maxi(12, int(round(float(lord.target_troop_count) * replenish_ratio)))
		or (lord_hero != null and lord_hero.is_wounded() and ready < int(round(float(lord.target_troop_count) * 0.82)))
		or _get_lord_food_days_remaining(world, lord) < 2.0
	)


func _set_lord_navigation_intent(_world: CampaignWorld, lord: CampaignParty, state: String, settlement_id: String = "", party_id: String = "") -> bool:
	if lord.ai_state == state and lord.target_settlement_id == settlement_id and lord.target_party_id == party_id:
		return false
	lord.ai_state = state
	lord.target_settlement_id = settlement_id
	lord.target_party_id = party_id
	lord.nav_path.clear()
	lord.nav_repath_timer = 0.0
	return true


func _set_lord_replenish_target(world: CampaignWorld, lord: CampaignParty) -> CampaignSettlement:
	var low_food: bool = _get_lord_food_days_remaining(world, lord) < 2.0
	var town: CampaignSettlement = world.get_settlement(lord.target_settlement_id)
	if town == null or town.faction_id != lord.faction_id or town.kind == "village" or (low_food and town.kind != "town"):
		town = _find_nearest_faction_settlement(world, lord.faction_id, lord.pos, lord.home_settlement_id, low_food)
	if town != null:
		world.village_raids.cancel_lord(world, lord.id)
		_set_lord_navigation_intent(world, lord, "replenish", town.id)
		lord.target_pos = town.pos
	return town


func _step_lords(world: CampaignWorld, dh: float) -> void:
	var vision_r: float = float(world.rules.get("lord_vision_radius", 20.0))
	var vision_r2: float = vision_r * vision_r
	var enc_r: float = float(world.rules.get("encounter_radius", 3.4))
	var bandit_str_cache: Dictionary = {}

	var player_safe: bool = (not world.resting_settlement_id.is_empty()) or (not world.pending_settlement_id.is_empty())
	var player_str: float = -1.0
	var war_str_cache: Dictionary = {}
	var player_vision: float = world.get_player_vision_radius()

	var dungeon_lord_set: Dictionary = {}
	for s_d in world.settlements:
		for dl_entry in s_d.dungeon_lords:
			var dl_id: String = String(dl_entry.get("lord_id", ""))
			if not dl_id.is_empty():
				dungeon_lord_set[dl_id] = true

	for l in world.lords:
		world.intel.observe_lord(world, l, player_vision)
		if l.ai_state == "exile":
			continue
		if l.respawn_timer_hours > 0.0:
			if world.diplomacy.is_lord_captive(l.id) or dungeon_lord_set.has(l.id):
				continue # held for ransom in player camp or a settlement dungeon
			l.respawn_timer_hours = maxf(0.0, l.respawn_timer_hours - dh)
			if l.respawn_timer_hours <= 0.0:
				_respawn_lord_at_home(world, l)
			continue

		if l.is_in_overworld_battle():
			_set_lord_navigation_intent(world, l, "battle")
			l.is_moving = false
			continue
		if world.war_ai.step_lord(world, l, dh) or world.village_raids.step_lord(world, l, dh):
			continue
		var army_target: CampaignSettlement = null
		var lord_army: Dictionary = world.armies.army_for_party(l.id)
		if not lord_army.is_empty() and String(lord_army.get("leader_party_id", "")) == world.player.id:
			var p_siege: Dictionary = world.sieges.get_player_siege(world)
			if not p_siege.is_empty():
				army_target = world.get_settlement(String(p_siege.get("settlement_id", "")))
		if world.armies.step_lord(world, l, dh, army_target):
			continue

		# Resting & recruiting at own faction settlement
		if l.rest_timer_hours > 0.0:
			l.rest_timer_hours = maxf(0.0, l.rest_timer_hours - dh)
			_set_lord_navigation_intent(world, l, "replenish", l.target_settlement_id)
			l.is_moving = false
			if l.rest_timer_hours <= 0.0:
				_replenish_lord_troops(world, l)
			continue

		if _lord_needs_replenish(world, l):
			var home_s: CampaignSettlement = _set_lord_replenish_target(world, l)
			if home_s != null and world._is_directly_reachable(l.pos, home_s.pos, float(world.rules.get("settlement_interact_radius", 4.2))):
				l.rest_timer_hours = 10.0
				l.is_moving = false
				l.nav_path.clear()
				l.nav_repath_timer = 0.0
				continue
		else:
			l.ai_scan_cooldown_hours = maxf(0.0, l.ai_scan_cooldown_hours - dh)
			var keep_tracked_hunt: bool = false
			if l.ai_scan_cooldown_hours > 0.0 and l.ai_state == "hunt" and not l.target_party_id.is_empty():
				if l.encounter_cooldown > 0.0:
					l.ai_scan_cooldown_hours = 0.0
				elif l.target_party_id == "player":
					if not player_safe and world.player.encounter_cooldown <= 0.0 and world.lord_relations.approach_id != l.id \
						and world.is_party_hostile_to_player(l) and l.pos.distance_squared_to(world.player.pos) <= vision_r2 * 1.32:
						l.target_pos = world.player.pos
						keep_tracked_hunt = true
						if world._is_directly_reachable(l.pos, world.player.pos, enc_r):
							world.stop_player()
							world.waiting_in_camp = false
							world.pending_encounter_bandit_id = l.id
							world.encounter_initiator = "ai"
							world.sieges.note_lord_attack(world, l)
							world._log_event("⚠ %s 向我军发起攻击！" % l.name_zh, "danger")
							return
					else:
						l.ai_scan_cooldown_hours = 0.0
				else:
					var cur_t: CampaignParty = world.get_ai_party(l.target_party_id)
					var valid_t: bool = cur_t != null and cur_t.is_active_on_map() and cur_t.encounter_cooldown <= 0.0 \
						and l.pos.distance_squared_to(cur_t.pos) <= vision_r2 * 1.32
					if valid_t and cur_t.kind != "bandit":
						valid_t = world.diplomacy.is_at_war(l.faction_id, cur_t.faction_id)
					if valid_t and l.restrict_to_home_realm and cur_t.kind == "bandit" and cur_t.pos.distance_to(l.home_pos) > l.patrol_radius + 8.0:
						valid_t = false
					if valid_t:
						l.target_pos = cur_t.pos
						keep_tracked_hunt = true
						if world._is_directly_reachable(l.pos, cur_t.pos, enc_r):
							if cur_t.is_in_overworld_battle():
								var existing_ob: OverworldBattle = world.get_overworld_battle(cur_t.active_battle_id)
								if existing_ob != null:
									var tgt_side: String = world.overworld_battle_sim._overworld_side_of(world, existing_ob, cur_t.id)
									if not tgt_side.is_empty():
										world.overworld_battle_sim._join_party_to_overworld_battle(world, existing_ob, l, "b" if tgt_side == "a" else "a")
							else:
								var ob_new: OverworldBattle = world.start_overworld_battle(l, cur_t)
								if ob_new != null and cur_t.kind != "bandit" and world.diplomacy.is_at_war(l.faction_id, cur_t.faction_id):
									world.kingdom_ops._on_war_battle_started(world, l, cur_t, ob_new)
							continue
					else:
						l.ai_scan_cooldown_hours = 0.0

			if l.ai_scan_cooldown_hours <= 0.0:
				l.ai_scan_cooldown_hours = 0.25
				# Hunt nearby bandits (respecting home-realm guard for Crownlands Halberdiers!)
				var l_str: float = -1.0
				var best_b: CampaignParty = null
				var best_score: float = INF
				for b in world.bandits:
					if b.id == "tutorial_bandits" or not b.is_active_on_map() or world.kingdom_ops._is_protected_npc_party(world, b):
						continue
					if b.encounter_cooldown > 0.0:
						continue
					if l.restrict_to_home_realm and b.pos.distance_to(l.home_pos) > l.patrol_radius + 8.0:
						continue
					var d2_b: float = l.pos.distance_squared_to(b.pos)
					if d2_b > vision_r2:
						continue
					var d_b: float = sqrt(d2_b)
					if b.faction_id != l.faction_id and not b.is_in_overworld_battle() and l.target_party_id != b.id and d_b > vision_r * 0.70:
						continue
					if l_str < 0.0:
						l_str = l.get_combat_strength(world.registry, world.hero_rules)
					var b_str: float = 0.0
					if bandit_str_cache.has(b.id):
						b_str = float(bandit_str_cache[b.id])
					else:
						b_str = b.get_combat_strength(world.registry, world.hero_rules)
						bandit_str_cache[b.id] = b_str
					if l_str < b_str * 0.85:
						continue
					# Prefer bandits inside own realm or currently raiding a caravan
					var score: float = d_b
					if b.faction_id == l.faction_id:
						score *= 0.78
					if b.is_in_overworld_battle():
						var ob_chk: OverworldBattle = world.get_overworld_battle(b.active_battle_id)
						if ob_chk != null and ob_chk.side_a_ids.size() <= 1:
							score *= 0.72
						else:
							continue
					if score < best_score:
						best_score = score
						best_b = b

				# Kingdom war: enemy lords & caravans compete with bandits for the lord's attention
				if l.encounter_cooldown <= 0.0 and world.diplomacy.is_kingdom(l.faction_id) and world.diplomacy.count_wars(l.faction_id) > 0:
					if l_str < 0.0:
						l_str = l.get_combat_strength(world.registry, world.hero_rules)
					for other_list in [world.lords, world.caravans]:
						for o in (other_list as Array[CampaignParty]):
							if o == l or not o.is_active_on_map() or o.encounter_cooldown > 0.0:
								continue
							if not world.diplomacy.is_at_war(l.faction_id, o.faction_id):
								continue
							var d2_o: float = l.pos.distance_squared_to(o.pos)
							if d2_o > vision_r2:
								continue
							var o_str: float = 0.0
							if war_str_cache.has(o.id):
								o_str = float(war_str_cache[o.id])
							else:
								o_str = o.get_combat_strength(world.registry, world.hero_rules)
								war_str_cache[o.id] = o_str
							if o.is_in_overworld_battle():
								var ob_o: OverworldBattle = world.get_overworld_battle(o.active_battle_id)
								var o_side: String = world.overworld_battle_sim._overworld_side_of(world, ob_o, o.id)
								if ob_o == null or o_side.is_empty():
									continue
								# Never side with bandits just to hit a rival lord who is clearing them
								if bool(world.overworld_battle_sim._side_attitude(world, ob_o.side_b_ids if o_side == "a" else ob_o.side_a_ids)["bandit"]):
									continue
							elif l_str < o_str * (0.8 if o.kind == "lord" else 0.6):
								continue
							var score_o: float = sqrt(d2_o) * (0.62 if o.kind == "caravan" else 0.7)
							if score_o < best_score:
								best_score = score_o
								best_b = o
					# A hostile player warband is fair game too
					if not player_safe and world.player.encounter_cooldown <= 0.0 and world.lord_relations.approach_id != l.id and world.is_party_hostile_to_player(l):
						var d2_p: float = l.pos.distance_squared_to(world.player.pos)
						if d2_p <= vision_r2:
							if player_str < 0.0:
								player_str = maxf(10.0, world.player.get_combat_strength(world.registry, world.hero_rules))
							if l_str >= player_str * 1.05 and sqrt(d2_p) * 0.66 < best_score:
								best_b = null
								best_score = sqrt(d2_p) * 0.66
								_set_lord_navigation_intent(world, l, "hunt", "", "player")
								l.target_pos = world.player.pos
								if world._is_directly_reachable(l.pos, world.player.pos, enc_r):
									world.stop_player()
									world.waiting_in_camp = false
									world.pending_encounter_bandit_id = l.id
									world.encounter_initiator = "ai"
									world.sieges.note_lord_attack(world, l)
									world._log_event("⚠ %s 向我军发起攻击！" % l.name_zh, "danger")
									return

				if l.target_party_id == "player" and best_b == null and best_score < INF:
					pass # keep chasing the player (target_pos already set above)
				elif best_b != null and l.encounter_cooldown <= 0.0:
					_set_lord_navigation_intent(world, l, "hunt", "", best_b.id)
					l.target_pos = best_b.pos
					if world._is_directly_reachable(l.pos, best_b.pos, enc_r):
						if best_b.is_in_overworld_battle():
							var existing_ob: OverworldBattle = world.get_overworld_battle(best_b.active_battle_id)
							if existing_ob != null:
								var tgt_side: String = world.overworld_battle_sim._overworld_side_of(world, existing_ob, best_b.id)
								if not tgt_side.is_empty():
									world.overworld_battle_sim._join_party_to_overworld_battle(world, existing_ob, l, "b" if tgt_side == "a" else "a")
						else:
							var ob_new: OverworldBattle = world.start_overworld_battle(l, best_b)
							if ob_new != null and best_b.kind != "bandit" and world.diplomacy.is_at_war(l.faction_id, best_b.faction_id):
								world.kingdom_ops._on_war_battle_started(world, l, best_b, ob_new)
						continue
				else:
					var changed: bool = _set_lord_navigation_intent(world, l, "patrol")
					l.ai_rethink_timer -= dh
					if changed or l.ai_rethink_timer <= 0.0 or l.pos.distance_to(l.target_pos) < 2.2:
						l.ai_rethink_timer = world.rng.randf_range(6.0, 14.0)
						l.target_pos = _pick_lord_patrol_target(world, l)
						l.nav_path.clear()
						l.nav_repath_timer = 0.0
			elif not keep_tracked_hunt:
				var changed_p: bool = _set_lord_navigation_intent(world, l, "patrol")
				l.ai_rethink_timer -= dh
				if changed_p or l.ai_rethink_timer <= 0.0 or l.pos.distance_to(l.target_pos) < 2.2:
					l.ai_rethink_timer = world.rng.randf_range(6.0, 14.0)
					l.target_pos = _pick_lord_patrol_target(world, l)
					l.nav_path.clear()
					l.nav_repath_timer = 0.0

		var l_spd_mult: float = world.terrain.get_move_speed_mult(l.pos.x, l.pos.y)
		var l_spd: float = l.get_map_speed_fast(world, l_spd_mult)
		if l.ai_state == "patrol":
			l_spd *= 0.78
		elif l.ai_state == "hunt":
			l_spd *= 1.04
		var d_tgt: float = l.pos.distance_to(l.target_pos)
		if d_tgt > 0.45:
			var repath_i: float = 2.0 if l.ai_state == "hunt" else 7.0
			var moved: float = world._move_party_along_path(l, l.target_pos, minf(d_tgt, l_spd * dh), repath_i, dh)
			l.is_moving = moved > 0.01
		else:
			l.is_moving = false


func _step_caravans(world: CampaignWorld, dh: float) -> void:
	var vision_r: float = float(world.rules.get("caravan_vision_radius", 21.0))
	var vision_r2: float = vision_r * vision_r
	var interact_r: float = float(world.rules.get("settlement_interact_radius", 4.2))
	var rest_h: float = float(world.rules.get("caravan_rest_hours", 6.0))
	var bandit_str_cache: Dictionary = {}

	for c in world.caravans:
		if c.ai_state == "exile":
			continue
		if c.respawn_timer_hours > 0.0:
			c.respawn_timer_hours = maxf(0.0, c.respawn_timer_hours - dh)
			if c.respawn_timer_hours <= 0.0:
				_respawn_caravan_at_home(world, c)
			continue

		if c.is_in_overworld_battle():
			c.ai_state = "battle"
			c.is_moving = false
			continue

		var owned: bool = c.is_player_caravan()
		if c.rest_timer_hours > 0.0:
			c.rest_timer_hours = maxf(0.0, c.rest_timer_hours - dh)
			c.ai_state = "rest"
			c.is_moving = false
			if c.rest_timer_hours <= 0.0:
				var cur_town: CampaignSettlement = world.get_settlement(c.caravan_origin_id)
				if not owned and (cur_town == null or cur_town.kind != "town"):
					cur_town = world._find_nearest_town(c.pos)
				if cur_town != null and (not owned or world.fief_economy.caravan_can_visit(world, cur_town)):
					caravan_buy_cargo_at_town(world, c, cur_town)
			continue

		var dest_town: CampaignSettlement = world.get_settlement(c.caravan_dest_id)
		if owned and not world.fief_economy.caravan_can_visit(world, dest_town):
			# When the route closes, move the real cargo to a safe market instead of trading at a distance.
			dest_town = world.fief_economy.nearest_caravan_town(world, c.pos)
			if dest_town != null and dest_town.id == c.caravan_origin_id \
				and world._is_directly_reachable(c.pos, dest_town.pos, interact_r):
				caravan_buy_cargo_at_town(world, c, dest_town)
				continue
			c.caravan_dest_id = dest_town.id if dest_town != null else ""
			c.target_settlement_id = c.caravan_dest_id
			c.nav_path.clear()
		elif not owned and (dest_town == null or dest_town.kind != "town"):
			var near_t: CampaignSettlement = world._find_nearest_town(c.pos)
			if near_t != null:
				c.caravan_origin_id = near_t.id
				caravan_buy_cargo_at_town(world, c, near_t)
				dest_town = world.get_settlement(c.caravan_dest_id)
		if dest_town == null:
			c.is_moving = false
			continue

		# Check for arriving at destination town
		if world._is_directly_reachable(c.pos, dest_town.pos, interact_r):
			caravan_sell_cargo_at_town(world, c, dest_town)
			c.caravan_origin_id = dest_town.id
			c.caravan_dest_id = ""
			c.target_settlement_id = ""
			c.nav_path.clear()
			c.rest_timer_hours = rest_h
			c.ai_state = "rest"
			c.is_moving = false
			continue

		# Flee from stronger bandits spotted nearby (throttled perception scan at 0.25h)
		c.ai_scan_cooldown_hours = maxf(0.0, c.ai_scan_cooldown_hours - dh)
		var prev_c_state: String = c.ai_state
		var handled_tracked_c: bool = false
		if c.ai_scan_cooldown_hours > 0.0:
			if c.ai_state == "flee" and not c.target_party_id.is_empty():
				var cur_threat: CampaignParty = world.player if c.target_party_id == "player" else world.get_ai_party(c.target_party_id)
				var threat_ok: bool = false
				if cur_threat == world.player:
					threat_ok = world.resting_settlement_id.is_empty() and world.pending_settlement_id.is_empty() \
						and world.is_party_hostile_to_player(c) and c.pos.distance_squared_to(world.player.pos) < vision_r2
				elif cur_threat != null:
					threat_ok = cur_threat.is_active_on_map() and not cur_threat.is_in_overworld_battle() \
						and cur_threat.encounter_cooldown <= 0.0 and c.pos.distance_squared_to(cur_threat.pos) < vision_r2
				if threat_ok:
					_apply_flee_target(world, c, cur_threat.pos, 16.0)
					handled_tracked_c = true
				else:
					c.target_party_id = ""
					c.ai_scan_cooldown_hours = 0.0
			else:
				c.ai_state = "trade"
				c.target_pos = dest_town.pos
				handled_tracked_c = true

		if not handled_tracked_c:
			c.ai_scan_cooldown_hours = 0.25
			var c_str: float = -1.0
			var threat_b: CampaignParty = null
			var threat_d: float = vision_r
			for b in world.bandits:
				if b.id == "tutorial_bandits" or b.is_in_overworld_battle() or not b.is_active_on_map():
					continue
				if b.encounter_cooldown > 0.0:
					continue
				var d2_b: float = c.pos.distance_squared_to(b.pos)
				if d2_b >= vision_r2:
					continue
				var d_b: float = sqrt(d2_b)
				if d_b >= threat_d:
					continue
				if c_str < 0.0:
					c_str = c.get_combat_strength(world.registry, world.hero_rules)
				var b_str: float = 0.0
				if bandit_str_cache.has(b.id):
					b_str = float(bandit_str_cache[b.id])
				else:
					b_str = b.get_combat_strength(world.registry, world.hero_rules)
					bandit_str_cache[b.id] = b_str
				if b_str >= c_str * 0.88:
					threat_d = d_b
					threat_b = b
			# Kingdom war: enemy lords hunt caravans, so they run (a hostile player warband too)
			if world.diplomacy.count_wars(c.faction_id) > 0:
				for l in world.lords:
					if not l.is_active_on_map() or l.is_in_overworld_battle() or not world.diplomacy.is_at_war(c.faction_id, l.faction_id):
						continue
					var d_l: float = c.pos.distance_to(l.pos)
					if d_l < threat_d * 0.9:
						threat_d = d_l
						threat_b = l
			if (world.resting_settlement_id.is_empty() and world.pending_settlement_id.is_empty()) and world.is_party_hostile_to_player(c):
				var d_pl: float = c.pos.distance_to(world.player.pos)
				if d_pl < minf(threat_d, vision_r * 0.8):
					threat_d = d_pl
					threat_b = world.player

			if threat_b != null:
				c.ai_state = "flee"
				c.target_party_id = threat_b.id
				_apply_flee_target(world, c, threat_b.pos, 16.0)
			else:
				c.ai_state = "trade"
				c.target_party_id = ""
				c.target_pos = dest_town.pos
		if c.ai_state != prev_c_state:
			c.nav_path.clear()
			c.nav_repath_timer = 0.0

		var c_spd_mult: float = world.terrain.get_move_speed_mult(c.pos.x, c.pos.y)
		var c_spd: float = c.get_map_speed_fast(world, c_spd_mult, world.item_catalog)
		if c.ai_state == "flee":
			c_spd *= 1.08
		var d_tgt: float = c.pos.distance_to(c.target_pos)
		if d_tgt > 0.4:
			var repath_i: float = 1.5 if c.ai_state == "flee" else 10.0
			var moved: float = world._move_party_along_path(c, c.target_pos, minf(d_tgt, c_spd * dh), repath_i, dh)
			c.is_moving = moved > 0.01
		else:
			c.is_moving = false


func caravan_sell_cargo_at_town(world: CampaignWorld, caravan: CampaignParty, town: CampaignSettlement) -> Dictionary:
	## Genuinely delivers caravan cargo into town market_stock, lowering local prices & earning profit.
	if caravan == null or town == null or town.kind != "town" or world.item_catalog == null:
		return {"ok": false, "sold_units": 0, "gold_earned": 0, "profit": 0}
	if caravan.is_player_caravan() and not world.fief_economy.caravan_can_visit(world, town):
		return {"ok": false, "sold_units": 0, "gold_earned": 0, "profit": 0}
	var sold_units: int = 0
	var gold_earned: int = 0
	var total_cost_basis: float = 0.0
	var sold_names: PackedStringArray = PackedStringArray()

	var inv_keys: Array = caravan.inventory.keys()
	for iid_var in inv_keys:
		var iid: String = String(iid_var)
		var spec: Dictionary = world.item_catalog.get_item(iid)
		if spec.is_empty() or String(spec.get("category", "")) == "mount":
			continue
		var qty: int = caravan.get_item_count(iid)
		if qty <= 0:
			continue
		var base_p: float = float(spec.get("base_price", 30))
		var avg_c: float = caravan.get_item_avg_cost(iid, base_p)
		var stock: int = town.get_market_stock(iid)
		for _k in range(qty):
			var local_p: float = town.get_item_local_price_float(spec, world.item_catalog, stock + 1)
			var unit_p: int = maxi(5, int(round(local_p * 0.94)))
			gold_earned += unit_p
			stock += 1
			town.market_stock[iid] = stock
		total_cost_basis += avg_c * float(qty)
		sold_units += qty
		caravan.remove_item(iid, qty)
		if sold_names.size() < 2:
			sold_names.append(String(spec.get("name_zh", iid)))

	var profit: int = int(round(float(gold_earned) - total_cost_basis))
	if caravan.is_player_caravan():
		world.fief_economy.settle_caravan_sale(world, caravan, town, gold_earned, profit)
	else:
		caravan.gold = clampi(caravan.gold + gold_earned, 200, 6000)
	caravan.caravan_last_profit = profit
	if sold_units > 0:
		caravan.caravan_trips_completed += 1
		if world.is_party_spotted(caravan) or caravan.caravan_trips_completed <= 1:
			var goods_s: String = "、".join(sold_names)
			world._log_event("商队动态：%s 抵达 %s 卸货 %d 份（%s等），带动当地市价回落。" % [
				caravan.name_zh, town.name_zh, sold_units, goods_s
			], "info")
	return {"ok": true, "sold_units": sold_units, "gold_earned": gold_earned, "profit": profit}


func caravan_buy_cargo_at_town(world: CampaignWorld, caravan: CampaignParty, town: CampaignSettlement) -> Dictionary:
	## Genuinely buys abundant/cheap regional goods from town market_stock and picks the most profitable destination town.
	if caravan == null or town == null or town.kind != "town" or world.item_catalog == null:
		return {"ok": false, "bought_units": 0, "gold_spent": 0, "dest_town_id": ""}

	var owned: bool = caravan.is_player_caravan()
	if owned and not world.fief_economy.caravan_can_visit(world, town):
		return {"ok": false, "bought_units": 0, "gold_spent": 0, "dest_town_id": ""}

	var destinations: Array[CampaignSettlement] = []
	for candidate: CampaignSettlement in world.settlements:
		if candidate.kind == "town" and candidate != town and (not owned or world.fief_economy.caravan_can_visit(world, candidate)):
			destinations.append(candidate)
	if owned and destinations.is_empty():
		caravan.caravan_dest_id = ""
		caravan.target_settlement_id = ""
		caravan.is_moving = false
		return {"ok": true, "bought_units": 0, "gold_spent": 0, "dest_town_id": ""}

	# Replenish wounded/missing escort guards while in town
	caravan.heal_wounded(caravan.get_wounded_troops())
	var missing_g: int = maxi(0, caravan.target_troop_count - caravan.get_total_troops())
	if missing_g > 0 and not caravan.lord_retinue_pool.is_empty():
		var hire_n: int = mini(missing_g, maxi(2, caravan.gold / 90))
		if owned:
			var cost: int = int(world.fief_economy.caravan_rules(world)["guard_hire_cost"])
			hire_n = mini(hire_n, maxi(0, caravan.gold - int(world.fief_economy.caravan_rules(world)["guard_cash_reserve"])) / cost)
			caravan.gold -= hire_n * cost
		else:
			caravan.gold = maxi(350, caravan.gold - hire_n * 35)
		_add_weighted_troops_from_pool(world, caravan, caravan.lord_retinue_pool, hire_n)

	# Rank locally abundant / producer items (trade goods preferred, plus surplus food)
	var candidates: Array[Dictionary] = []
	for item in world.item_catalog.items_list:
		var iid: String = String(item.get("id", ""))
		var cat: String = String(item.get("category", "food"))
		if cat == "mount":
			continue
		var stock: int = town.get_market_stock(iid)
		if stock < 4:
			continue
		var target_s: int = maxi(1, int(town.market_target_stock.get(iid, 8)))
		var producers: Array = item.get("producer_factions", []) as Array
		var is_prod: bool = producers.has(world.registry.faction_culture(town.faction_id))
		var base_p: float = maxf(1.0, float(item.get("base_price", 30)))
		var local_p: float = town.get_item_local_price_float(item, world.item_catalog, stock)
		var score: float = (float(stock) / float(target_s)) * (base_p / maxf(1.0, local_p))
		if is_prod:
			score *= 1.45
		if cat == "trade":
			score *= 1.25
		if caravan.preferred_goods.has(iid):
			score *= 1.22
		candidates.append({"id": iid, "spec": item, "score": score})

	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["score"]) > float(b["score"])
	)

	var budget: int = maxi(180, int(round(float(caravan.gold) * 0.68)))
	var max_units: int = 12
	var bought_total: int = 0
	var spent_total: int = 0

	for cand in candidates:
		if bought_total >= max_units or budget < 18:
			break
		var iid: String = String(cand["id"])
		var spec: Dictionary = cand["spec"] as Dictionary
		var stock: int = town.get_market_stock(iid)
		var max_take: int = mini(4, mini(max_units - bought_total, maxi(0, stock - 2)))
		var bought_i: int = 0
		var spent_i: int = 0
		for _u in range(max_take):
			var local_p: float = town.get_item_local_price_float(spec, world.item_catalog, stock)
			var unit_p: int = maxi(5, int(round(local_p * 0.98)))
			if unit_p > budget or unit_p > caravan.gold:
				break
			caravan.gold -= unit_p
			budget -= unit_p
			spent_i += unit_p
			stock -= 1
			town.market_stock[iid] = stock
			bought_i += 1
		if bought_i > 0:
			caravan.record_item_purchase(iid, bought_i, spent_i, float(spec.get("base_price", 30)))
			caravan.add_item(iid, bought_i)
			bought_total += bought_i
			spent_total += spent_i

	# Choose best destination town among the other kingdom towns
	var best_town: CampaignSettlement = null
	var best_val: float = -INF
	for s: CampaignSettlement in destinations:
		var est_val: float = 0.0
		for iid_var in caravan.inventory.keys():
			var iid: String = String(iid_var)
			var spec: Dictionary = world.item_catalog.get_item(iid)
			if spec.is_empty() or String(spec.get("category", "")) == "mount":
				continue
			var cnt: int = caravan.get_item_count(iid)
			if cnt <= 0:
				continue
			est_val += s.get_item_local_price_float(spec, world.item_catalog) * float(cnt)
		# Small distance & variety modulation so caravans visit neighboring & cross-kingdom towns organically
		var dist_f: float = town.pos.distance_to(s.pos)
		var score_t: float = est_val * world.rng.randf_range(0.92, 1.08) - dist_f * 0.42
		if score_t > best_val:
			best_val = score_t
			best_town = s

	if best_town != null:
		caravan.caravan_origin_id = town.id
		caravan.caravan_dest_id = best_town.id
		caravan.target_settlement_id = best_town.id
		caravan.target_pos = best_town.pos
		caravan.nav_path.clear()
		caravan.ai_state = "trade"
	_top_up_caravan_travel_rations(world, caravan)

	return {
		"ok": true,
		"bought_units": bought_total,
		"gold_spent": spent_total,
		"dest_town_id": best_town.id if best_town != null else "",
	}


func _step_bandits(world: CampaignWorld, dh: float) -> void:
	var vision_r: float = float(world.rules.get("bandit_vision_radius", 24.0))
	var enc_r: float = float(world.rules.get("encounter_radius", 3.4))
	var player_str: float = maxf(10.0, world.player.get_combat_strength(world.registry, world.hero_rules))
	var player_safe: bool = (not world.resting_settlement_id.is_empty()) or (not world.pending_settlement_id.is_empty())
	var lord_str_cache: Dictionary = {}
	var caravan_str_cache: Dictionary = {}

	for b in world.bandits:
		if b.kind == "militia":
			b.is_moving = false
			continue # village levy raised against a raid: holds the village, no roaming AI
		if b.is_in_overworld_battle():
			b.ai_state = "battle"
			b.is_moving = false
			continue

		var to_player: Vector2 = world.player.pos - b.pos
		var d_player: float = to_player.length()

		var is_ordered_bandit: bool = (world.player.target_party_id == b.id)
		if not player_safe and (is_ordered_bandit or (world.player.encounter_cooldown <= 0.0 and b.encounter_cooldown <= 0.0)) and world._is_directly_reachable(b.pos, world.player.pos, enc_r):
			world.stop_player()
			world.waiting_in_camp = false
			world.pending_encounter_bandit_id = b.id
			world.encounter_initiator = "player" if is_ordered_bandit else "ai"
			return

		var prev_b_state: String = b.ai_state
		var is_tut_bandit: bool = (b.id == "tutorial_bandits")
		b.ai_scan_cooldown_hours = maxf(0.0, b.ai_scan_cooldown_hours - dh)
		var b_str: float = -1.0
		var reacted_to_player: bool = false
		if is_tut_bandit:
			b.ai_state = "patrol"
			b.target_party_id = ""
		elif not player_safe and d_player <= vision_r and b.encounter_cooldown <= 0.0:
			b_str = b.get_combat_strength(world.registry, world.hero_rules)
			if b_str >= player_str * 1.06:
				b.ai_state = "chase"
				b.target_party_id = "player"
				b.target_pos = world.player.pos
				reacted_to_player = true
			elif player_str >= b_str * 1.22:
				b.ai_state = "flee"
				b.target_party_id = "player"
				_apply_flee_target(world, b, world.player.pos, 18.0)
				reacted_to_player = true
			else:
				if b.target_party_id == "player":
					b.target_party_id = ""
					b.ai_state = "patrol"
		elif b.target_party_id == "player":
			b.target_party_id = ""
			b.ai_state = "patrol"
			b.ai_scan_cooldown_hours = 0.0

		# Secondary overworld AI awareness (O(L+C) lord/caravan scan throttled to 0.25h)
		if not is_tut_bandit and not reacted_to_player:
			if b.encounter_cooldown > 0.0:
				b.ai_state = "patrol"
				b.target_party_id = ""
			else:
				var handled_tracked_b: bool = false
				if b.ai_scan_cooldown_hours > 0.0:
					if (b.ai_state == "chase" or b.ai_state == "flee") and not b.target_party_id.is_empty():
						var cur_t: CampaignParty = world.get_ai_party(b.target_party_id)
						var valid_bt: bool = cur_t != null and cur_t.is_active_on_map() and not cur_t.is_in_overworld_battle() and cur_t.rest_timer_hours <= 0.0
						if valid_bt and b.ai_state == "chase":
							valid_bt = cur_t.encounter_cooldown <= 0.0 and b.pos.distance_squared_to(cur_t.pos) <= vision_r * vision_r * 0.85
							if valid_bt:
								b.target_pos = cur_t.pos
								handled_tracked_b = true
								if world._is_directly_reachable(b.pos, cur_t.pos, enc_r):
									world.start_overworld_battle(cur_t, b)
									continue
						elif valid_bt and b.ai_state == "flee":
							valid_bt = b.pos.distance_squared_to(cur_t.pos) <= vision_r * vision_r
							if valid_bt:
								_apply_flee_target(world, b, cur_t.pos, 18.0)
								handled_tracked_b = true
						if not valid_bt:
							b.target_party_id = ""
							b.ai_state = "patrol"
							b.ai_scan_cooldown_hours = 0.0
					else:
						handled_tracked_b = true

				if not handled_tracked_b:
					b.ai_scan_cooldown_hours = 0.25
					if b_str < 0.0:
						b_str = b.get_combat_strength(world.registry, world.hero_rules)
					var scary_lord: CampaignParty = null
					var scary_d: float = vision_r * 0.85
					var scary_d2: float = scary_d * scary_d
					for l in world.lords:
						if not l.is_active_on_map() or l.is_in_overworld_battle() or l.rest_timer_hours > 0.0:
							continue
						var dl2: float = b.pos.distance_squared_to(l.pos)
						if dl2 >= scary_d2:
							continue
						var dl: float = sqrt(dl2)
						if not lord_str_cache.has(l.id):
							lord_str_cache[l.id] = l.get_combat_strength(world.registry, world.hero_rules)
						if dl < scary_d and float(lord_str_cache[l.id]) >= b_str * 1.15:
							scary_d = dl
							scary_d2 = dl2
							scary_lord = l
					if scary_lord != null:
						b.ai_state = "flee"
						b.target_party_id = scary_lord.id
						_apply_flee_target(world, b, scary_lord.pos, 18.0)
					else:
						var prey_c: CampaignParty = null
						var prey_d: float = vision_r * 0.78
						var prey_d2: float = prey_d * prey_d
						for c in world.caravans:
							if not c.is_active_on_map() or c.is_in_overworld_battle() or c.rest_timer_hours > 0.0:
								continue
							if c.encounter_cooldown > 0.0:
								continue
							var dc2: float = b.pos.distance_squared_to(c.pos)
							if dc2 >= prey_d2:
								continue
							var dc: float = sqrt(dc2)
							if not caravan_str_cache.has(c.id):
								caravan_str_cache[c.id] = c.get_combat_strength(world.registry, world.hero_rules)
							if dc < prey_d and b_str >= float(caravan_str_cache[c.id]) * 1.04:
								prey_d = dc
								prey_d2 = dc2
								prey_c = c
						if prey_c != null:
							b.ai_state = "chase"
							b.target_party_id = prey_c.id
							b.target_pos = prey_c.pos
							if world._is_directly_reachable(b.pos, prey_c.pos, enc_r):
								world.start_overworld_battle(prey_c, b)
								continue
						else:
							b.ai_state = "patrol"
							b.target_party_id = ""

		if b.ai_state != prev_b_state:
			b.nav_path.clear()
			b.nav_repath_timer = 0.0

		b.ai_rethink_timer -= dh
		if b.ai_state == "patrol":
			if b.ai_rethink_timer <= 0.0 or b.pos.distance_to(b.target_pos) < 1.8:
				b.ai_rethink_timer = world.rng.randf_range(5.0, 14.0)
				b.target_pos = world._pick_passable_point_near(b.home_pos, b.patrol_radius)
				b.nav_path.clear()

		var b_spd_mult: float = world.terrain.get_move_speed_mult(b.pos.x, b.pos.y)
		var b_spd: float = b.get_map_speed_fast(world, b_spd_mult)
		if is_tut_bandit:
			b_spd *= 0.45
		elif b.ai_state == "patrol":
			b_spd *= 0.62
		var d_tgt: float = b.pos.distance_to(b.target_pos)
		if d_tgt > 0.35:
			var repath_i: float = 1.6 if (b.ai_state == "chase" or b.ai_state == "flee") else 7.0
			var moved: float = world._move_party_along_path(b, b.target_pos, minf(d_tgt, b_spd * dh), repath_i, dh)
			b.is_moving = moved > 0.01
		else:
			b.is_moving = false


func _spawn_kingdom_lords(world: CampaignWorld) -> void:
	world.lords.clear()
	world.lord_by_id.clear()
	for spec_var in world.lord_templates:
		if not (spec_var is Dictionary):
			continue
		var created_l: CampaignParty = _create_lord_from_spec(world, spec_var as Dictionary)
		world.lords.append(created_l)
		world.lord_by_id[created_l.id] = created_l


func _create_lord_from_spec(world: CampaignWorld, spec: Dictionary) -> CampaignParty:
	var fid: String = String(spec.get("faction_id", "aurelia"))
	var fdef: Dictionary = world.registry.get_faction(fid)
	var home_sid: String = String(spec.get("home_settlement_id", ""))
	var home_s: CampaignSettlement = world.get_settlement(home_sid)
	if home_s == null:
		home_s = world._find_faction_town(fid)
	var home_pos: Vector2 = home_s.pos if home_s != null else Vector2.ZERO
	# Offset slightly from player spawn so Test 6 & fresh start never collide immediately
	var spawn_pos: Vector2 = world._pick_passable_point_near(home_pos, 11.0, 15.0)

	var l: CampaignParty = CampaignParty.new()
	l.id = String(spec.get("id", "lord_%s" % fid))
	l.name_zh = "%s的部队" % String(spec.get("name_zh", "领主"))
	l.kind = "lord"
	l.template_id = l.id
	l.faction_id = fid
	l.color_hex = String(fdef.get("primary_color", "#D4A338"))
	l.ai_tier = clampi(int(spec.get("ai_tier", 3)), 2, 5)
	l.pos = spawn_pos
	l.home_pos = home_pos
	l.home_settlement_id = home_s.id if home_s != null else ""
	l.patrol_radius = float(spec.get("patrol_radius", 32.0))
	l.target_troop_count = maxi(24, int(spec.get("target_troops", 40)))
	l.restrict_to_home_realm = bool(spec.get("restrict_to_home_realm", false))
	l.ai_state = "patrol"
	l.ai_rethink_timer = world.rng.randf_range(3.0, 9.0)
	l.target_pos = _pick_lord_patrol_target(world, l)
	l.gold = maxi(2400, l.target_troop_count * 24)

	var lh: CampaignHero = CampaignHero.create_lord_hero(spec)
	l.heroes.append(lh)
	l.renown = world.crown.initial_lord_renown(lh)

	l.lord_retinue_pool.clear()
	for rp_var in (spec.get("retinue_pool", []) as Array):
		if rp_var is Dictionary:
			l.lord_retinue_pool.append((rp_var as Dictionary).duplicate(true))
	_add_weighted_troops_from_pool(world, l, l.lord_retinue_pool, l.target_troop_count)
	_seed_npc_party_supplies(world, l)
	return l


func _spawn_kingdom_caravans(world: CampaignWorld) -> void:
	world.caravans.clear()
	world.caravan_by_id.clear()
	var start_gold: int = int(world.rules.get("caravan_starting_gold", 1200))
	for spec_var in world.caravan_templates:
		if not (spec_var is Dictionary):
			continue
		var created_c: CampaignParty = _create_caravan_from_spec(world, spec_var as Dictionary, start_gold)
		world.caravans.append(created_c)
		world.caravan_by_id[created_c.id] = created_c


func _create_caravan_from_spec(world: CampaignWorld, spec: Dictionary, start_gold: int) -> CampaignParty:
	var fid: String = String(spec.get("faction_id", "aurelia"))
	var home_sid: String = String(spec.get("home_settlement_id", ""))
	var home_s: CampaignSettlement = world.get_settlement(home_sid)
	if home_s == null:
		home_s = world._find_faction_town(fid)
	var home_pos: Vector2 = home_s.pos if home_s != null else Vector2.ZERO
	var spawn_pos: Vector2 = world.terrain.clamp_to_passable(home_pos + Vector2(2.6, -2.2))

	var c: CampaignParty = CampaignParty.new()
	c.id = String(spec.get("id", "caravan_%s" % fid))
	c.name_zh = String(spec.get("name_zh", "王国商队"))
	c.kind = "caravan"
	c.template_id = c.id
	c.faction_id = fid
	c.color_hex = String(spec.get("color_hex", "#D9B46A"))
	c.ai_tier = int(spec.get("ai_tier", 2))
	c.pos = spawn_pos
	c.home_pos = home_pos
	c.home_settlement_id = home_s.id if home_s != null else ""
	c.caravan_origin_id = c.home_settlement_id
	c.target_troop_count = maxi(10, int(spec.get("target_guards", 14)))
	c.gold = start_gold
	c.ai_state = "rest"
	# Brief initial loading rest so fresh-start market snapshots remain untouched until time flows
	c.rest_timer_hours = world.rng.randf_range(1.5, 4.5)
	c.target_pos = spawn_pos

	var pack_n: int = maxi(2, int(spec.get("pack_animals", 4)))
	if world.item_catalog.has_item("pack_mule"):
		c.add_item("pack_mule", pack_n)

	c.lord_retinue_pool.clear()
	for gp_var in (spec.get("guard_pool", []) as Array):
		if gp_var is Dictionary:
			c.lord_retinue_pool.append((gp_var as Dictionary).duplicate(true))
	c.preferred_goods.clear()
	for pg_var in (spec.get("preferred_goods", []) as Array):
		c.preferred_goods.append(String(pg_var))
	_add_weighted_troops_from_pool(world, c, c.lord_retinue_pool, c.target_troop_count)
	_top_up_caravan_travel_rations(world, c)
	return c


func _replenish_lord_troops(world: CampaignWorld, lord: CampaignParty) -> void:
	if lord == null:
		return
	var visit_s: CampaignSettlement = world.get_settlement(lord.target_settlement_id)
	if visit_s == null or visit_s.faction_id != lord.faction_id or visit_s.kind == "village":
		visit_s = _find_nearest_faction_settlement(world, lord.faction_id, lord.pos, lord.home_settlement_id)
	lord.heal_wounded(lord.get_wounded_troops())
	for lh in lord.heroes:
		lh.tick_daily_recovery(2.2)
	var need: int = maxi(0, lord.target_troop_count - lord.get_total_troops())
	if need > 0:
		var recruit_n: int = mini(need, maxi(6, int(ceil(float(need) * 0.70))))
		_add_weighted_troops_from_pool(world, lord, lord.lord_retinue_pool, recruit_n)
	if visit_s != null and visit_s.faction_id == lord.faction_id:
		world.garrison.transfer_npc_prisoners(world, lord, visit_s)
	_lord_trade_and_resupply(world, lord, visit_s)
	_set_lord_navigation_intent(world, lord, "patrol")
	lord.target_pos = _pick_lord_patrol_target(world, lord)


func _lord_trade_and_resupply(world: CampaignWorld, lord: CampaignParty, visit_s: CampaignSettlement) -> void:
	if lord == null or world.item_catalog == null or not world.item_catalog.is_loaded():
		return
	var daily_need: float = _get_lord_daily_food_need(world, lord)
	if visit_s != null and visit_s.kind == "town" and visit_s.faction_id == lord.faction_id:
		# 1. Sell non-food war loot into the town market
		for iid_var in lord.inventory.keys().duplicate():
			var iid: String = String(iid_var)
			var qty: int = lord.get_item_count(iid)
			if qty <= 0:
				continue
			var spec: Dictionary = world.item_catalog.get_item(iid)
			var cat: String = String(spec.get("category", ""))
			var sell_qty: int = 0
			if cat == "trade":
				sell_qty = qty
			elif cat == "mount":
				var keep_n: int = 2 if iid == "pack_mule" else (1 if iid == "riding_horse" else 0)
				sell_qty = maxi(0, qty - keep_n)
			for _sq in range(sell_qty):
				var sell_p: int = visit_s.get_item_sell_price(spec, world.item_catalog)
				visit_s.market_stock[iid] = visit_s.get_market_stock(iid) + 1
				lord.remove_item(iid, 1)
				lord.gold += sell_p

		# 2. Modest feudal stipend only if nearly bankrupt so lords can keep participating in the economy
		if lord.gold < 250:
			lord.gold += maxi(450, lord.target_troop_count * 6)

		# 3. Buy real food from the town market up to ~12 days of rations
		var target_rations: float = 12.0 * daily_need
		var cur_rations: float = lord.get_total_food_rations(world.item_catalog)
		var guard_buys: int = 0
		while cur_rations < target_rations and guard_buys < 40:
			guard_buys += 1
			var best_fid: String = ""
			var best_price: int = 999999
			var best_rations: float = 14.0
			for fspec in world.item_catalog.get_food_items():
				var fid: String = String(fspec.get("id", ""))
				var target_s: int = visit_s.get_market_target_stock(fid, 8)
				var keep_floor: int = maxi(2, ceili(float(target_s) * 0.55))
				if visit_s.get_market_stock(fid) <= keep_floor:
					continue
				var buy_p: int = visit_s.get_item_buy_price(fspec, world.item_catalog)
				if buy_p <= lord.gold and buy_p < best_price:
					best_price = buy_p
					best_fid = fid
					best_rations = maxf(1.0, float(fspec.get("rations", 14.0)))
			if best_fid.is_empty():
				break
			lord.gold -= best_price
			visit_s.market_stock[best_fid] = maxi(0, visit_s.get_market_stock(best_fid) - 1)
			lord.add_item(best_fid, 1)
			cur_rations += best_rations

		# Emergency fallback only if town market had almost no food so lords never deadlock
		if cur_rations < 3.0 * daily_need:
			var need_em: float = 4.0 * daily_need - cur_rations
			var em_fid: String = _pick_regional_food_id(world, lord.faction_id)
			if not em_fid.is_empty() and need_em > 0.1:
				lord.add_food_rations(em_fid, need_em, world.item_catalog)
	elif visit_s != null and visit_s.kind == "castle" and visit_s.faction_id == lord.faction_id:
		world.garrison.ensure_granary(world, visit_s)
		var min_reserve: float = visit_s.food_store_max * 0.40
		var cur_rations: float = lord.get_total_food_rations(world.item_catalog)
		var target_rations: float = 8.0 * daily_need
		if visit_s.food_store > min_reserve and cur_rations < target_rations:
			var take_r: float = minf(visit_s.food_store - min_reserve, target_rations - cur_rations)
			if take_r > 0.5:
				visit_s.food_store = maxf(0.0, visit_s.food_store - take_r)
				var rfid: String = _pick_regional_food_id(world, lord.faction_id)
				if not rfid.is_empty():
					lord.add_food_rations(rfid, take_r, world.item_catalog)
					cur_rations += take_r
		if cur_rations < 3.0 * daily_need:
			var need_em: float = 4.0 * daily_need - cur_rations
			var em_fid: String = _pick_regional_food_id(world, lord.faction_id)
			if not em_fid.is_empty() and need_em > 0.1:
				lord.add_food_rations(em_fid, need_em, world.item_catalog)
	else:
		_seed_npc_party_supplies(world, lord)
		return

	var msum: Dictionary = lord.get_mount_summary(world.registry, world.item_catalog)
	var cur_pack: int = int(msum.get("pack_count", 0))
	if cur_pack < 2 and world.item_catalog.has_item("pack_mule"):
		lord.add_item("pack_mule", 2 - cur_pack)
	if int(msum.get("total_riding", 0)) < 1 and world.item_catalog.has_item("riding_horse"):
		lord.add_item("riding_horse", 1)


func _respawn_lord_at_home(world: CampaignWorld, lord: CampaignParty) -> void:
	if lord == null:
		return
	lord.respawn_timer_hours = 0.0
	lord.active_battle_id = ""
	var home_s: CampaignSettlement = world.get_settlement(lord.home_settlement_id)
	if home_s == null:
		home_s = world._find_faction_town(lord.faction_id)
	var base_p: Vector2 = home_s.pos if home_s != null else lord.home_pos
	lord.pos = world._pick_passable_point_near(base_p, 8.0, 10.0)
	lord.troops.clear()
	lord.inventory.clear()
	lord.food_partial_rations.clear()
	for lh in lord.heroes:
		lh.alive = true
		lh.resilient = true
		lh.wounded_days = 0.0
		lh.hp_ratio = 1.0
	var start_n: int = maxi(18, int(round(float(lord.target_troop_count) * 0.78)))
	_add_weighted_troops_from_pool(world, lord, lord.lord_retinue_pool, start_n)
	_seed_npc_party_supplies(world, lord)
	_set_lord_navigation_intent(world, lord, "patrol")
	lord.target_pos = _pick_lord_patrol_target(world, lord)
	world._log_event("领主动态：%s 重整旗鼓，率 %d 人重新出征巡防！" % [lord.name_zh, lord.get_total_troops()], "info")


func _respawn_caravan_at_home(world: CampaignWorld, caravan: CampaignParty) -> void:
	if caravan == null:
		return
	caravan.respawn_timer_hours = 0.0
	caravan.active_battle_id = ""
	var home_s: CampaignSettlement = world.get_settlement(caravan.home_settlement_id)
	if home_s == null:
		home_s = world._find_faction_town(caravan.faction_id)
	var base_p: Vector2 = home_s.pos if home_s != null else caravan.home_pos
	caravan.pos = world.terrain.clamp_to_passable(base_p + Vector2(2.6, -2.2))
	caravan.caravan_origin_id = home_s.id if home_s != null else ""
	caravan.caravan_dest_id = ""
	caravan.gold = int(world.rules.get("caravan_starting_gold", 1200))
	caravan.troops.clear()
	caravan.inventory.clear()
	caravan.inventory_avg_cost.clear()
	caravan.food_partial_rations.clear()
	if world.item_catalog.has_item("pack_mule"):
		caravan.add_item("pack_mule", 4)
	_add_weighted_troops_from_pool(world, caravan, caravan.lord_retinue_pool, caravan.target_troop_count)
	_top_up_caravan_travel_rations(world, caravan)
	caravan.rest_timer_hours = 2.0
	caravan.ai_state = "rest"
	world._log_event("商道重开：%s 在 %s 整备完毕，即将再度启程！" % [
		caravan.name_zh, home_s.name_zh if home_s != null else "主城"
	], "info")


func _auto_upgrade_lord_troops(world: CampaignWorld, lord: CampaignParty, max_upgrades: int) -> void:
	var left: int = max_upgrades
	for st in lord.troops.duplicate(true):
		if left <= 0:
			break
		var uid: String = String(st.get("unit_id", ""))
		var can_n: int = lord.get_upgradable_count(uid, world.registry, world.rules)
		if can_n <= 0:
			continue
		var udef: Dictionary = world.registry.get_unit(uid)
		var ups: Array = udef.get("upgrade_to", []) as Array
		if ups.is_empty():
			continue
		var pick_to: String = String(ups[world.rng.randi_range(0, ups.size() - 1)])
		var do_n: int = mini(left, can_n)
		lord.gold = maxi(lord.gold, 500)
		var res: Dictionary = lord.upgrade_troop(uid, pick_to, do_n, world.registry, world.rules)
		if bool(res.get("ok", false)):
			left -= int(res.get("upgraded", 0))


func _add_weighted_troops_from_pool(world: CampaignWorld, party: CampaignParty, pool: Array[Dictionary], total_count: int) -> void:
	if party == null or total_count <= 0:
		return
	var valid_pool: Array[Dictionary] = []
	var weight_sum: int = 0
	for entry in pool:
		var uid: String = String(entry.get("unit_id", ""))
		var w: int = maxi(1, int(entry.get("weight", 1)))
		if world.registry.has_unit(uid):
			valid_pool.append({"unit_id": uid, "weight": w})
			weight_sum += w
	if valid_pool.is_empty():
		var t1: String = CampaignSettlement._find_faction_t1_unit(world.registry, party.faction_id)
		party.add_troops(t1, total_count)
		return
	for _i in range(total_count):
		var roll: int = world.rng.randi_range(1, weight_sum)
		var acc: int = 0
		for vp in valid_pool:
			acc += int(vp["weight"])
			if roll <= acc:
				party.add_troops(String(vp["unit_id"]), 1)
				break


func _find_nearest_faction_settlement(world: CampaignWorld, fid: String, from_pos: Vector2, fallback_id: String = "", prefer_town: bool = false) -> CampaignSettlement:
	var best: CampaignSettlement = null
	var best_d: float = INF
	var best_town: CampaignSettlement = null
	var best_town_d: float = INF
	for s in world.settlements:
		if s.faction_id != fid or s.kind == "village":
			continue
		var d: float = s.pos.distance_to(from_pos)
		if d < best_d:
			best_d = d
			best = s
		if prefer_town and s.kind == "town" and d < best_town_d:
			best_town_d = d
			best_town = s
	if prefer_town and best_town != null:
		return best_town
	if best != null:
		return best
	var fallback: CampaignSettlement = world.get_settlement(fallback_id)
	return fallback if fallback != null and fallback.faction_id == fid and fallback.kind != "village" else null


func _pick_lord_patrol_target(world: CampaignWorld, lord: CampaignParty) -> Vector2:
	var own_s: Array[CampaignSettlement] = []
	for s in world.settlements:
		if s.faction_id == lord.faction_id:
			own_s.append(s)
	if not own_s.is_empty() and world.rng.randf() < 0.65:
		var chosen: CampaignSettlement = own_s[world.rng.randi_range(0, own_s.size() - 1)]
		return world._pick_passable_point_near(chosen.pos, 10.0)
	return world._pick_passable_point_near(lord.home_pos, lord.patrol_radius)


func _replenish_bandits(world: CampaignWorld, initial_fill: bool) -> void:
	var max_total: int = int(world.rules.get("max_bandits_on_map", 22))
	var base_daily_cap: int = maxi(2, int(world.rules.get("daily_bandit_respawn_cap", 3)))
	var daily_cap: int = base_daily_cap + 2 if world.bandits.size() < int(max_total * 0.55) else base_daily_cap
	var spawned_this_tick: int = 0
	var tmpl_n: int = world.bandit_templates.size()
	if tmpl_n <= 0:
		return
	var start_idx: int = 0 if initial_fill else (world.last_daily_tick_day % tmpl_n)
	for step_i in range(tmpl_n):
		var tmpl: Dictionary = world.bandit_templates[(start_idx + step_i) % tmpl_n] as Dictionary
		var tid: String = String(tmpl.get("id", ""))
		var want: int = int(tmpl.get("target_count", 3))
		var cur: int = 0
		for b in world.bandits:
			if b.template_id == tid:
				cur += 1
		while cur < want and world.bandits.size() < max_total:
			var b: CampaignParty = _spawn_bandit_from_template(world, tmpl)
			if b != null:
				world.bandits.append(b)
				world.bandit_by_id[b.id] = b
				cur += 1
				spawned_this_tick += 1
				if not initial_fill and spawned_this_tick >= daily_cap:
					return
			else:
				break


func _spawn_bandit_from_template(world: CampaignWorld, tmpl: Dictionary) -> CampaignParty:
	var center_arr: Array = tmpl.get("spawn_center", [0.0, 0.0]) as Array
	var center: Vector2 = Vector2(float(center_arr[0]), float(center_arr[1])) if center_arr.size() >= 2 else Vector2.ZERO
	var spawn_r: float = float(tmpl.get("spawn_radius", 26.0))
	var spawn_pos: Vector2 = world._pick_passable_point_near(center, spawn_r, 17.0)

	var b: CampaignParty = CampaignParty.new()
	b.id = "bandit_%d" % world._next_bandit_seq
	world._next_bandit_seq += 1
	b.name_zh = String(tmpl.get("name_zh", "强盗"))
	b.kind = "bandit"
	b.template_id = String(tmpl.get("id", "looters"))
	b.faction_id = String(tmpl.get("region_faction", "aurelia"))
	b.color_hex = String(tmpl.get("color_hex", "#7D6B5D"))
	b.ai_tier = int(tmpl.get("ai_tier", 2))
	b.loot_mult = float(tmpl.get("loot_mult", 1.0))
	b.pos = spawn_pos
	b.home_pos = center
	b.patrol_radius = float(tmpl.get("patrol_radius", 22.0))
	b.target_pos = world._pick_passable_point_near(center, b.patrol_radius)
	b.ai_rethink_timer = world.rng.randf_range(3.0, 10.0)

	var pool: Array = tmpl.get("troop_pool", []) as Array
	for entry_var in pool:
		var entry: Dictionary = entry_var as Dictionary
		var uid: String = String(entry.get("unit_id", ""))
		if not world.registry.has_unit(uid):
			continue
		var lo: int = int(entry.get("min", 4))
		var hi: int = int(entry.get("max", 8))
		b.add_troops(uid, world.rng.randi_range(lo, maxi(lo, hi)))

	if b.get_total_troops() <= 0:
		return null

	var max_bosses: int = int(world.hero_rules.get("max_bandit_bosses_on_map", 4))
	var boss_chance: float = float(world.hero_rules.get("bandit_boss_spawn_chance", 0.14))
	if not world.bandit_boss_templates.is_empty() and _count_bandit_bosses_on_map(world) < max_bosses and b.get_total_troops() >= 12:
		if world.rng.randf() < boss_chance:
			var boss_tmpl: Dictionary = _pick_bandit_boss_template(world, b.faction_id, b.template_id)
			if not boss_tmpl.is_empty():
				var boss_h: CampaignHero = CampaignHero.create_from_template(boss_tmpl, true, "boss_%s_%d" % [b.id, world._next_bandit_seq])
				b.heroes.append(boss_h)
				if boss_tmpl.has("boss_retinue") and boss_tmpl["boss_retinue"] is Array:
					var b_ret: Array = boss_tmpl["boss_retinue"] as Array
					if not b_ret.is_empty():
						b.troops.clear()
						for r_var in b_ret:
							var r_entry: Dictionary = r_var as Dictionary
							var r_uid: String = String(r_entry.get("unit_id", ""))
							if not world.registry.has_unit(r_uid):
								continue
							var r_lo: int = int(r_entry.get("min", 8))
							var r_hi: int = int(r_entry.get("max", 12))
							b.add_troops(r_uid, world.rng.randi_range(r_lo, maxi(r_lo, r_hi)))
				b.ai_tier = int(boss_tmpl.get("ai_tier", b.ai_tier))
				b.name_zh = "【匪首】%s" % b.name_zh
				b.loot_mult *= float(boss_tmpl.get("loot_mult_bonus", 1.6))
	_seed_npc_party_supplies(world, b, not b.heroes.is_empty())
	return b


func _pick_regional_food_id(world: CampaignWorld, region_faction: String) -> String:
	if world.item_catalog == null or not world.item_catalog.is_loaded():
		return ""
	var matches: Array[String] = []
	var all_food: Array[String] = []
	for fspec in world.item_catalog.get_food_items():
		var fid: String = String(fspec.get("id", ""))
		if fid.is_empty():
			continue
		all_food.append(fid)
		var prods: Array = fspec.get("producer_factions", []) as Array
		if prods.has(world.registry.faction_culture(region_faction)):
			matches.append(fid)
	if not matches.is_empty():
		return matches[world.rng.randi_range(0, matches.size() - 1)]
	if not all_food.is_empty():
		return all_food[world.rng.randi_range(0, all_food.size() - 1)]
	return ""


func _pick_regional_trade_id(world: CampaignWorld, region_faction: String) -> String:
	if world.item_catalog == null or not world.item_catalog.is_loaded():
		return ""
	var matches: Array[String] = []
	var all_trade: Array[String] = []
	for tspec in world.item_catalog.get_items_by_category("trade"):
		var tid: String = String(tspec.get("id", ""))
		if tid.is_empty():
			continue
		all_trade.append(tid)
		var prods: Array = tspec.get("producer_factions", []) as Array
		if prods.has(world.registry.faction_culture(region_faction)):
			matches.append(tid)
	if not matches.is_empty():
		return matches[world.rng.randi_range(0, matches.size() - 1)]
	if not all_trade.is_empty():
		return all_trade[world.rng.randi_range(0, all_trade.size() - 1)]
	return ""


func _top_up_caravan_travel_rations(world: CampaignWorld, caravan: CampaignParty) -> void:
	## Keeps open travel rations on caravans without polluting sellable cargo counts.
	if caravan == null or world.item_catalog == null or not world.item_catalog.has_item("grain"):
		return
	var cur_open: float = float(caravan.food_partial_rations.get("grain", 0.0))
	if cur_open < 12.0:
		caravan.food_partial_rations["grain"] = 14.0


func _seed_npc_party_supplies(world: CampaignWorld, party: CampaignParty, is_boss: bool = false) -> void:
	## Gives every NPC party real food, regional goods, and mounts matching its role & faction.
	if party == null or world.item_catalog == null or not world.item_catalog.is_loaded():
		return
	var fid: String = party.faction_id
	var troops_n: int = party.get_total_troops()

	if party.kind == "lord":
		# Lords carry ~12 days of varied regional military rations + baggage animals
		var target_days: float = 12.0
		var daily_need: float = _get_lord_daily_food_need(world, party)
		var cur_rations: float = party.get_total_food_rations(world.item_catalog)
		var need_rations: float = maxf(0.0, target_days * daily_need - cur_rations)
		var packs_needed: int = mini(24, int(ceil(need_rations / 15.0)))
		for _p in range(packs_needed):
			var food_id: String = _pick_regional_food_id(world, fid)
			if not food_id.is_empty():
				party.add_item(food_id, 1)
		var msum: Dictionary = party.get_mount_summary(world.registry, world.item_catalog)
		var cur_pack: int = int(msum.get("pack_count", 0))
		if cur_pack < 2 and world.item_catalog.has_item("pack_mule"):
			party.add_item("pack_mule", 2 - cur_pack)
		if int(msum.get("total_riding", 0)) < 1 and world.item_catalog.has_item("riding_horse"):
			party.add_item("riding_horse", 1)
		return

	if party.kind == "bandit":
		# Regional food packs scaled to band size (1-3 packs)
		var food_packs: int = clampi(1 + troops_n / 10, 1, 3) + (1 if is_boss else 0)
		for _f in range(food_packs):
			var food_id: String = _pick_regional_food_id(world, fid)
			if not food_id.is_empty():
				party.add_item(food_id, 1)
		# Stolen trade goods (always on bosses or high-loot bands; ~48% on regular raiders)
		var trade_chance: float = 1.0 if (is_boss or party.loot_mult >= 1.25) else 0.48
		if world.rng.randf() < trade_chance:
			var trade_id: String = _pick_regional_trade_id(world, fid)
			if not trade_id.is_empty():
				var t_qty: int = world.rng.randi_range(1, 3 if is_boss else 2)
				party.add_item(trade_id, t_qty)
		# Mounts / pack animals (mounted steppe/desert raiders or larger bands/bosses)
		var has_mounted_troops: bool = false
		for st in party.troops:
			var udef: Dictionary = world.registry.get_unit(String(st.get("unit_id", "")))
			if bool(udef.get("mounted", false)):
				has_mounted_troops = true
				break
		if has_mounted_troops and (is_boss or world.rng.randf() < 0.45):
			if world.item_catalog.has_item("riding_horse"):
				party.add_item("riding_horse", 1)
		elif (is_boss or troops_n >= 12) and world.rng.randf() < 0.35 and world.item_catalog.has_item("pack_mule"):
			party.add_item("pack_mule", 1)


func _count_bandit_bosses_on_map(world: CampaignWorld) -> int:
	var n: int = 0
	for b in world.bandits:
		if not b.get_living_heroes().is_empty():
			n += 1
	return n


func _pick_bandit_boss_template(world: CampaignWorld, region_faction: String, bandit_template_id: String = "") -> Dictionary:
	if not bandit_template_id.is_empty():
		var exact_matches: Array[Dictionary] = []
		for tmpl_var in world.bandit_boss_templates:
			var tmpl: Dictionary = tmpl_var as Dictionary
			var bts: Array = tmpl.get("bandit_templates", []) as Array
			if bts.has(bandit_template_id):
				exact_matches.append(tmpl)
		if not exact_matches.is_empty():
			return exact_matches[world.rng.randi_range(0, exact_matches.size() - 1)]
	var matches: Array[Dictionary] = []
	for tmpl_var in world.bandit_boss_templates:
		var tmpl: Dictionary = tmpl_var as Dictionary
		var regs: Array = tmpl.get("region_factions", []) as Array
		if regs.has(region_faction):
			matches.append(tmpl)
	if not matches.is_empty():
		return matches[world.rng.randi_range(0, matches.size() - 1)]
	if not world.bandit_boss_templates.is_empty():
		return world.bandit_boss_templates[world.rng.randi_range(0, world.bandit_boss_templates.size() - 1)] as Dictionary
	return {}


func _populate_tavern_companions(world: CampaignWorld) -> void:
	var towns: Array[CampaignSettlement] = []
	for s in world.settlements:
		if s.kind == "town":
			s.tavern_companions.clear()
			towns.append(s)
	if towns.is_empty():
		return
	var town_idx: int = 0
	for tmpl_var in world.companion_templates:
		var tmpl: Dictionary = tmpl_var as Dictionary
		var h: CampaignHero = CampaignHero.create_from_template(tmpl, false)
		var target_town: CampaignSettlement = null
		if not h.home_town_id.is_empty():
			var ht: CampaignSettlement = world.get_settlement(h.home_town_id)
			if ht != null and ht.kind == "town":
				target_town = ht
		if target_town == null:
			target_town = world._find_faction_town(h.faction_id)
		if target_town == null:
			target_town = towns[town_idx % towns.size()]
		target_town.tavern_companions.append(h)
		town_idx += 1


func _remove_bandit_by_id(world: CampaignWorld, bandit_id: String) -> void:
	world.bandit_by_id.erase(bandit_id)
	for i in range(world.bandits.size() - 1, -1, -1):
		if world.bandits[i].id == bandit_id:
			world.bandits.remove_at(i)
			return
