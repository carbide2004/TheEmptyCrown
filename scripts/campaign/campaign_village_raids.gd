class_name CampaignVillageRaids
extends RefCounted
## Short border raids for lords who do not have a siege mission.

var _active: Dictionary = {} # lord id -> {village_id, deadline, ignored}
var _next_day: Dictionary = {} # attacker kingdom -> earliest next assignment
var offered_lord_id: String = ""


func reset() -> void:
	_active.clear()
	_next_day.clear()
	offered_lord_id = ""


func has_mission(lord_id: String) -> bool:
	return _active.has(lord_id)


func village_for_lord(world: CampaignWorld, lord_id: String) -> CampaignSettlement:
	var record: Dictionary = _active.get(lord_id, {}) as Dictionary
	return world.get_settlement(String(record.get("village_id", "")))


func defense_village(world: CampaignWorld, lord_id: String) -> CampaignSettlement:
	return village_for_lord(world, lord_id) if offered_lord_id == lord_id else null


func is_under_raid(village_id: String) -> bool:
	for row: Dictionary in _active.values():
		if row["village_id"] == village_id and float(row["deadline"]) > 0.0:
			return true
	return false


func daily_tick(world: CampaignWorld) -> void:
	if not world.diplomacy.enabled:
		return
	var cfg: Dictionary = world.rules["village_raids"] as Dictionary
	var day: int = world.get_current_day()
	var busy: Dictionary = {}
	for lord_id: String in _active.keys():
		var lord: CampaignParty = world.get_lord(lord_id)
		var village: CampaignSettlement = village_for_lord(world, lord_id)
		if not _valid(world, lord, village, _active[lord_id] as Dictionary):
			_clear(world, lord_id)
		else:
			busy[lord.faction_id] = true
	var search: float = float(cfg["search_radius"])
	for faction: String in world.diplomacy.kingdoms:
		if busy.has(faction) or day < int(_next_day.get(faction, 0)):
			continue
		var foes: Array[String] = []
		for enemy: String in world.diplomacy.get_enemies(faction):
			var war: Dictionary = world.diplomacy.get_war(faction, enemy)
			if day - int(war["start_day"]) >= int(cfg["min_war_days"]) and world.diplomacy.shares_border(faction, enemy):
				foes.append(enemy)
		if foes.is_empty():
			continue
		var nearest_lord: CampaignParty = null
		var nearest_village: CampaignSettlement = null
		var distance: float = search * search
		for lord: CampaignParty in world.lords:
			if lord.faction_id != faction or not _available(world, lord) or lord.get_ready_troops() < int(cfg["min_raiders"]):
				continue
			for village: CampaignSettlement in world.settlements:
				if village.kind != "village" or not foes.has(village.faction_id) or world.is_settlement_raided(village) or _has_target(village.id):
					continue
				var dist: float = lord.pos.distance_squared_to(village.pos)
				if dist < distance:
					distance = dist
					nearest_lord = lord
					nearest_village = village
		if nearest_lord != null:
			_active[nearest_lord.id] = {"village_id": nearest_village.id, "deadline": 0.0,
				"attacker_faction": nearest_lord.faction_id, "defender_faction": nearest_village.faction_id,
				"march_until": world.campaign_hours + float(cfg["max_march_hours"]), "ignored": false}
			_next_day[faction] = day + int(cfg["kingdom_cooldown_days"])


func step_lord(world: CampaignWorld, lord: CampaignParty, hours: float) -> bool:
	if not _active.has(lord.id):
		return false
	var village: CampaignSettlement = village_for_lord(world, lord.id)
	var record: Dictionary = _active[lord.id] as Dictionary
	if not _valid(world, lord, village, record):
		_clear(world, lord.id)
		return false
	var cfg: Dictionary = world.rules["village_raids"] as Dictionary
	var deadline: float = float(record["deadline"])
	if deadline > 0.0:
		if world.campaign_hours >= deadline:
			_resolve_unopposed(world, lord, village)
			return true
		return true
	if world.campaign_hours >= float(record["march_until"]):
		_clear(world, lord.id)
		return false
	if world._is_directly_reachable(lord.pos, village.pos, float(world.rules["settlement_interact_radius"])):
		world._set_lord_navigation_intent(lord, "raiding", village.id)
		lord.is_moving = false
		record["deadline"] = world.campaign_hours + float(cfg["raid_hours"])
		world._log_event("%s 开始劫掠 %s；附近战团可以驰援。" % [lord.name_zh, village.name_zh], "warn")
		if village.faction_id == world.diplomacy.player_liege or world.is_party_spotted(lord):
			world.hints.notify("village_raided_seen", {"village": village.name_zh, "village_id": village.id, "raider": lord.name_zh}, world)
	else:
		world._set_lord_navigation_intent(lord, "raid_march", village.id)
		lord.target_pos = village.pos
		var move_speed: float = lord.get_map_speed(world.registry, world.terrain.get_move_speed_mult(lord.pos.x, lord.pos.y), null, {}, {}, world.rules)
		lord.is_moving = world._move_party_along_path(lord, village.pos, move_speed * hours, 4.0, hours) > 0.01
	return true


func offer_nearby(world: CampaignWorld) -> void:
	if not offered_lord_id.is_empty() or world.diplomacy.player_liege.is_empty() or not world.sieges.get_player_siege(world).is_empty() or not world.pending_join_battle_id.is_empty() \
		or not world.lord_relations.pending_lord_id.is_empty() or not world.resting_settlement_id.is_empty():
		return
	var radius: float = float(world.rules["village_raids"]["defense_radius"])
	for lord_id: String in _active:
		var record: Dictionary = _active[lord_id] as Dictionary
		if bool(record["ignored"]) or float(record["deadline"]) <= world.campaign_hours:
			continue
		var village: CampaignSettlement = village_for_lord(world, lord_id)
		var lord: CampaignParty = world.get_lord(lord_id)
		if village == null or not _valid(world, lord, village, record) or village.faction_id != world.diplomacy.player_liege \
			or not world._is_directly_reachable(world.player.pos, village.pos, radius):
			continue
		if not world.pending_encounter_bandit_id.is_empty() and world.pending_encounter_bandit_id != lord_id:
			continue
		if not world.pending_settlement_id.is_empty() and world.pending_settlement_id != village.id:
			continue
		offered_lord_id = lord_id
		world.pending_encounter_bandit_id = lord_id
		world.encounter_initiator = "ai"
		world.pending_settlement_id = ""
		world.stop_player()
		world.hints.notify("village_raided_seen", {"village": village.name_zh, "village_id": village.id, "raider": lord.name_zh}, world)
		return


func decline(world: CampaignWorld, lord_id: String) -> bool:
	if lord_id.is_empty() or offered_lord_id != lord_id:
		return false
	(_active[lord_id] as Dictionary)["ignored"] = true
	offered_lord_id = ""
	world.pending_encounter_bandit_id = ""
	world.encounter_initiator = "player"
	world._log_event("战团选择不驰援，村民仍在抵抗。", "warn")
	return true


func finish_player_defense(world: CampaignWorld, lord_id: String, defended: bool, village: CampaignSettlement = null) -> void:
	if village == null:
		village = defense_village(world, lord_id)
	if village == null:
		return
	var lord: CampaignParty = world.get_lord(lord_id)
	if defended:
		var line: String = "驰援成功，%s 保住了家园。" % village.name_zh
		world._battle_notes.append(line)
		world._log_event(line, "good")
	elif lord != null and lord.get_ready_troops() > 0 and _active.has(lord_id) and _valid(world, lord, village, _active[lord_id] as Dictionary):
		_burn(world, lord, village)
	_clear(world, lord_id)


func to_dict() -> Dictionary:
	return {"active": _active.duplicate(true), "next_day": _next_day.duplicate(true)}


func load_from_dict(world: CampaignWorld, payload: Dictionary) -> void:
	reset()
	_active = (payload.get("active", {}) as Dictionary).duplicate(true)
	_next_day = (payload.get("next_day", {}) as Dictionary).duplicate(true)
	cancel_invalid(world)
	offer_nearby(world)


func cancel_lord(world: CampaignWorld, lord_id: String) -> void:
	if _active.has(lord_id):
		_clear(world, lord_id)


func cancel_invalid(world: CampaignWorld) -> void:
	for lord_id: String in _active.keys():
		var record: Variant = _active[lord_id]
		if not record is Dictionary or not _valid(world, world.get_lord(lord_id), village_for_lord(world, lord_id), record):
			_clear(world, lord_id)


func _available(world: CampaignWorld, lord: CampaignParty) -> bool:
	return lord != null and lord.is_active_on_map() and not lord.is_in_overworld_battle() and not world.war_ai.has_mission(lord.id) \
		and not world.armies.is_assigned(lord.id) \
		and lord.rest_timer_hours <= 0.0 and not world._lord_needs_replenish(lord)


func _valid(world: CampaignWorld, lord: CampaignParty, village: CampaignSettlement, record: Dictionary) -> bool:
	return village != null and village.kind == "village" and _available(world, lord) and not world.is_settlement_raided(village) \
		and lord.faction_id == String(record.get("attacker_faction", lord.faction_id)) \
		and village.faction_id == String(record.get("defender_faction", village.faction_id)) \
		and world.diplomacy.is_at_war(lord.faction_id, village.faction_id) \
		and (float(record.get("deadline", 0.0)) <= 0.0 or world._is_directly_reachable(lord.pos, village.pos, float(world.rules["settlement_interact_radius"])))


func _has_target(village_id: String) -> bool:
	for row: Dictionary in _active.values():
		if row["village_id"] == village_id:
			return true
	return false


func _clear(world: CampaignWorld, lord_id: String) -> void:
	_active.erase(lord_id)
	if offered_lord_id == lord_id:
		offered_lord_id = ""
	if world.pending_encounter_bandit_id == lord_id:
		world.pending_encounter_bandit_id = ""
		world.encounter_initiator = "player"
	if world.retreat_failed_bandit_id == lord_id:
		world.retreat_failed_bandit_id = ""
	var lord: CampaignParty = world.get_lord(lord_id)
	if lord != null and lord.ai_state in ["raiding", "raid_march"]:
		world._set_lord_navigation_intent(lord, "patrol")
		lord.is_moving = false
		lord.target_pos = lord.pos


func _resolve_unopposed(world: CampaignWorld, raider: CampaignParty, village: CampaignSettlement) -> void:
	var militia: CampaignParty = world.build_village_militia(village)
	var params: BattleSceneParams = BattleSceneParams.create_for_settlement(village, world.terrain)
	var setup: BattleSetup = BattleSetup.create_campaign_battle(world.registry, params, raider.faction_id,
		raider.build_default_battle_groups(world.registry), village.faction_id, militia.build_default_battle_groups(world.registry), true)
	var local_rng: RandomNumberGenerator = RandomNumberGenerator.new()
	local_rng.seed = world.world_seed ^ village.id.hash() ^ world.get_current_day()
	var result: BattleResult = CampaignAutoResolver.simulate(setup, world.registry, {}, raider.morale, local_rng)
	for row: Dictionary in result.squad_results:
		if int(row["team"]) == 0:
			raider.remove_troops(String(row["unit_id"]), int(row["casualties"]), true)
	if result.winner_team == 0:
		_burn(world, raider, village)
	else:
		world._log_event("%s 的民兵击退了 %s。" % [village.name_zh, raider.name_zh], "good")
	_clear(world, raider.id)
	if raider.get_ready_troops() <= 0:
		world._defeat_lord(raider)


func _burn(world: CampaignWorld, raider: CampaignParty, village: CampaignSettlement) -> void:
	world.apply_village_raid_damage(village, raider.faction_id, raider.id)
	var line: String = "%s 劫掠了 %s，村庄暂时无法征募。" % [raider.name_zh, village.name_zh]
	world._log_event(line, "warn")
	if offered_lord_id == raider.id:
		world._battle_notes.append(line)
