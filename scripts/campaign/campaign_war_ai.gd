class_name CampaignWarAI
extends RefCounted
## Chooses one siege operation per available kingdom and gives its lords map orders.

var _mission_by_lord: Dictionary[String, String] = {}


func reset() -> void:
	_mission_by_lord.clear()


func restore_missions(world: CampaignWorld) -> void:
	reset()
	for siege in world.sieges.active_sieges():
		var attackers: Array = siege["attacker_party_ids"] as Array
		if not attackers.is_empty() and String(attackers[0]) == world.player.id:
			# Player army movement is owned by CampaignArmies; still preserve assigned AI defenders across save/load.
			_remember_defenders(siege)
			continue
		remember_operation(siege)
	for lord in world.lords:
		if not has_mission(lord.id):
			release_lord(world, lord.id)


func _remember_defenders(siege: Dictionary) -> void:
	var id: String = String(siege["id"])
	for field: String in ["relief_candidate_id", "defend_party_id"]:
		var pid: String = String(siege.get(field, ""))
		if not pid.is_empty():
			_mission_by_lord[pid] = id


func remember_operation(siege: Dictionary) -> void:
	var id: String = String(siege["id"])
	for pid: String in (siege["attacker_party_ids"] as Array):
		if pid != "player":
			_mission_by_lord[pid] = id
	_remember_defenders(siege)


func release_operation(world: CampaignWorld, siege: Dictionary) -> void:
	var id: String = String(siege["id"])
	for pid: String in _mission_by_lord.keys():
		if _mission_by_lord[pid] != id:
			continue
		release_lord(world, pid, id)
	if not (siege["attacker_party_ids"] as Array).is_empty():
		world.armies.finish_ai_operation(world, siege)


func release_lord(world: CampaignWorld, lord_id: String, siege_id: String = "") -> void:
	if not siege_id.is_empty() and _mission_by_lord.get(lord_id, "") != siege_id:
		return
	_mission_by_lord.erase(lord_id)
	var lord: CampaignParty = world.get_lord(lord_id)
	if lord != null and lord.ai_state in ["siege_march", "besiege", "defend", "relieve"]:
		world._set_lord_navigation_intent(lord, "patrol")
		lord.target_pos = lord.pos
		lord.is_moving = false


func has_mission(lord_id: String) -> bool:
	return _mission_by_lord.has(lord_id)


func daily_tick(world: CampaignWorld) -> void:
	if not world.diplomacy.enabled:
		return
	var active: Array[Dictionary] = world.sieges.active_sieges()
	var counts: Dictionary = {}
	for siege in active:
		var attacker: String = String(siege["attacker_faction"])
		counts[attacker] = int(counts.get(attacker, 0)) + 1
		_assign_defense(world, siege)
	var cfg: Dictionary = world.rules["war_ai"] as Dictionary
	for faction in world.diplomacy.kingdoms:
		if not world.diplomacy.is_kingdom(faction) or int(counts.get(faction, 0)) >= int(cfg["max_concurrent_sieges_per_kingdom"]):
			continue
		var plan: Dictionary = _choose_plan(world, faction, cfg)
		if plan.is_empty():
			continue
		var siege: Dictionary = world.sieges.start_ai_march(world, String(plan["target_id"]), plan["attacker_ids"] as Array[String])
		if not siege.is_empty():
			world.armies.create_ai_army(world, plan["attacker_ids"] as Array[String], String(siege["id"]))
			_assign_defense(world, siege)


func step_lord(world: CampaignWorld, lord: CampaignParty, hours: float) -> bool:
	if not has_mission(lord.id):
		return false
	var siege: Dictionary = world.sieges.get_by_id(_mission_by_lord[lord.id])
	var fort: CampaignSettlement = world.get_settlement(String(siege.get("settlement_id", "")))
	if fort == null or not world.sieges.is_active_operation(siege):
		release_lord(world, lord.id)
		return false
	var radius: float = float(world.rules["siege"]["camp_radius"])
	if String(siege.get("relief_candidate_id", "")) == lord.id:
		var attackers: Array = siege["attacker_party_ids"] as Array
		var leader: CampaignParty = world.get_lord(String(attackers[0]))
		var destination: Vector2 = fort.pos
		if leader != null and String(siege["state"]) != "march":
			destination = leader.pos
			if world.sieges.try_start_ai_relief(world, siege, lord, leader):
				return true
		_walk(world, lord, fort.id, "relieve", destination, hours)
		return true
	if String(siege.get("defend_party_id", "")) == lord.id:
		if world._is_directly_reachable(lord.pos, fort.pos, radius):
			_hold(world, lord, fort.id, "defend")
		else:
			_walk(world, lord, fort.id, "defend", fort.pos, hours)
		return true
	if world.armies.step_lord(world, lord, hours, fort):
		return true
	if world._is_directly_reachable(lord.pos, fort.pos, radius):
		_hold(world, lord, fort.id, "besiege")
	else:
		_walk(world, lord, fort.id, "siege_march", fort.pos, hours)
	return true


func _choose_plan(world: CampaignWorld, faction: String, cfg: Dictionary) -> Dictionary:
	var own_lords: Array[CampaignParty] = _available_lords(world, faction)
	if own_lords.is_empty():
		return {}
	var day: int = world.get_current_day()
	var candidates: Array[String] = []
	for enemy in world.diplomacy.get_enemies(faction):
		var war: Dictionary = world.diplomacy.get_war(faction, enemy)
		if day - int(war["start_day"]) >= int(cfg["min_war_days"]) and world.diplomacy.shares_border(faction, enemy):
			candidates.append(enemy)
	if candidates.is_empty():
		return {}
	var props: Dictionary = {}
	for lord in own_lords:
		props[lord.id] = lord.get_combat_strength(world.registry, world.hero_rules)
	var best: Dictionary = {}
	var best_score: float = 0.0
	var search: float = float(cfg["siege_search_radius"])
	var lords_range: Array = world.rules["army"]["ai_lords"] as Array
	var minimum: int = int(lords_range[0])
	var maximum: int = int(lords_range[1])
	var monarch: CampaignParty = world.get_kingdom_ruler(faction)
	for fort in world.settlements:
		if fort.kind == "village" or not candidates.has(fort.faction_id):
			continue
		if fort.last_capture_day >= 0 and day - fort.last_capture_day < int(cfg["recapture_cooldown_days"]):
			continue
		if not world.sieges.is_target_available(fort.id, world.campaign_hours, int(cfg["failed_siege_retry_days"])):
			continue
		var distance: float = 0.0
		var attackers: Array[String] = []
		var power: float = 0.0
		var ready: int = 0
		var local: Array[CampaignParty] = _nearby_lords(own_lords, fort.pos, search)
		var defense: float = world.sieges.estimate_defender_strength(world, fort)
		var required: float = defense * float(cfg["siege_strength_ratio"])
		for lord in local:
			if attackers.size() >= maximum:
				break
			attackers.append(lord.id)
			power += float(props[lord.id])
			ready += lord.get_ready_troops()
			distance = maxf(distance, lord.pos.distance_to(fort.pos))
			if attackers.size() >= minimum and power >= required and ready >= int(world.rules["siege"]["min_attackers"]):
				break
		if attackers.size() < minimum or power < required or ready < int(world.rules["siege"]["min_attackers"]):
			continue
		var value: float = fort.prosperity * (float(cfg["town_value_mult"]) if fort.kind == "town" else 1.0)
		if fort == world.get_kingdom_capital(fort.faction_id):
			value *= float(cfg["capital_score_mult"])
		var score: float = value / ((defense + 1.0) * (1.0 + distance / search))
		if score > best_score:
			best_score = score
			if monarch != null and attackers.has(monarch.id):
				attackers.erase(monarch.id)
				attackers.push_front(monarch.id)
			best = {"target_id": fort.id, "attacker_ids": attackers}
	return best


func _assign_defense(world: CampaignWorld, siege: Dictionary) -> void:
	for field: String in ["relief_candidate_id", "defend_party_id"]:
		var assigned: CampaignParty = world.get_lord(String(siege.get(field, "")))
		if assigned != null and assigned.is_active_on_map():
			return
		if assigned != null:
			_mission_by_lord.erase(assigned.id)
		siege[field] = ""
	var fort: CampaignSettlement = world.get_settlement(String(siege["settlement_id"]))
	if fort == null or fort.faction_id != String(siege["defender_faction"]):
		return
	var cfg: Dictionary = world.rules["war_ai"] as Dictionary
	var candidates: Array[CampaignParty] = _nearby_lords(_available_lords(world, fort.faction_id), fort.pos, float(cfg["relief_radius"]))
	if candidates.is_empty():
		return
	var power: float = 0.0
	for pid: String in (siege["attacker_party_ids"] as Array):
		var attacker: CampaignParty = world.player if pid == world.player.id else world.get_lord(pid)
		if attacker != null:
			power += attacker.get_combat_strength(world.registry, world.hero_rules)
	var relief_threshold: float = power * float(cfg["relief_min_strength_ratio"])
	for lord in candidates:
		if lord.get_combat_strength(world.registry, world.hero_rules) >= relief_threshold:
			_set_defender(world, siege, lord, "relief_candidate_id", "relieve", fort)
			return
	_set_defender(world, siege, candidates[0], "defend_party_id", "defend", fort)


func _set_defender(world: CampaignWorld, siege: Dictionary, lord: CampaignParty, field: String, state: String, fort: CampaignSettlement) -> void:
	siege[field] = lord.id
	_mission_by_lord[lord.id] = String(siege["id"])
	world._set_lord_navigation_intent(lord, state, fort.id)
	lord.target_pos = fort.pos


func _available_lords(world: CampaignWorld, faction: String) -> Array[CampaignParty]:
	var available: Array[CampaignParty] = []
	for lord in world.lords:
		if lord.faction_id == faction and lord.is_active_on_map() and not lord.is_in_overworld_battle() \
			and not has_mission(lord.id) and not world.armies.is_assigned(lord.id) and not world.village_raids.has_mission(lord.id) \
			and lord.rest_timer_hours <= 0.0 and not world._lord_needs_replenish(lord):
			available.append(lord)
	return available


func _nearby_lords(lords: Array[CampaignParty], target: Vector2, radius: float) -> Array[CampaignParty]:
	var out: Array[CampaignParty] = []
	var radius_squared: float = radius * radius
	for lord in lords:
		if lord.pos.distance_squared_to(target) <= radius_squared:
			out.append(lord)
	out.sort_custom(func(a: CampaignParty, b: CampaignParty) -> bool:
		return a.pos.distance_squared_to(target) < b.pos.distance_squared_to(target)
	)
	return out


func _walk(world: CampaignWorld, lord: CampaignParty, fort_id: String, state: String, destination: Vector2, hours: float) -> void:
	world._set_lord_navigation_intent(lord, state, fort_id)
	lord.target_pos = destination
	var mobility: float = world.terrain.get_move_speed_mult(lord.pos.x, lord.pos.y)
	var travelled: float = world._move_party_along_path(lord, destination, lord.get_map_speed(world.registry, mobility, null, {}, {}, world.rules) * hours, 4.0, hours)
	lord.is_moving = travelled > 0.01


func _hold(world: CampaignWorld, lord: CampaignParty, fort_id: String, state: String) -> void:
	world._set_lord_navigation_intent(lord, state, fort_id)
	lord.nav_path.clear()
	lord.target_pos = lord.pos
	lord.is_moving = false
