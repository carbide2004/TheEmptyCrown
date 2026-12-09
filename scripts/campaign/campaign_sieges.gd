class_name CampaignSieges
extends RefCounted
## Overworld siege records and the bridge between a fort roster and the tactical battle.

var _records: Dictionary[String, Dictionary] = {}
var _next_id: int = 1


func reset() -> void:
	_records.clear()
	_next_id = 1


func get_by_id(siege_id: String) -> Dictionary:
	return _records.get(siege_id, {}) as Dictionary


func active_sieges() -> Array[Dictionary]:
	var active: Array[Dictionary] = []
	for siege in _records.values():
		if _is_active(siege):
			active.append(siege)
	return active


func is_target_available(settlement_id: String, hour: float, retry_days: int) -> bool:
	for siege in _records.values():
		if String(siege["settlement_id"]) != settlement_id:
			continue
		if _is_active(siege):
			return false
		if String(siege["state"]) == "lifted" and hour - float(siege.get("ended_hour", -INF)) < retry_days * 24.0:
			return false
	return true


func get_for_settlement(settlement_id: String) -> Dictionary:
	for siege in _records.values():
		if String(siege["settlement_id"]) == settlement_id and _is_active(siege):
			return siege
	return {}


func blocks_reinforcement(settlement_id: String) -> bool:
	return String(get_for_settlement(settlement_id).get("state", "")) in ["camp", "assault_ready", "assaulting"]


func get_player_siege(world: CampaignWorld) -> Dictionary:
	for siege in _records.values():
		if _is_active(siege) and (siege["attacker_party_ids"] as Array).has(world.player.id):
			return siege
	return {}


func progress_ratio(siege: Dictionary) -> float:
	return clampf(float(siege["prep_progress"]) / float(siege["prep_hours_required"]), 0.0, 1.0)


func start_check(world: CampaignWorld, settlement_id: String) -> Dictionary:
	var fort: CampaignSettlement = world.get_settlement(settlement_id)
	var attacker: String = world.diplomacy.player_liege
	if fort == null or fort.kind == "village" or not world.diplomacy.is_kingdom(fort.faction_id):
		return _denied("该据点不可围攻。")
	if world.is_tutorial_campaign or not world.diplomacy.is_kingdom(attacker):
		return _denied("须受一个参战王国雇佣或册封，才能发动围城。")
	if not world.diplomacy.is_at_war(attacker, fort.faction_id):
		return _denied("只有交战国的城镇或城堡可以围攻。")
	if not get_player_siege(world).is_empty() or not get_for_settlement(settlement_id).is_empty():
		return _denied("已有围城正在进行。")
	var minimum: int = int(_rules(world)["min_attackers"])
	if world.player.get_ready_troops() < minimum:
		return _denied("围城至少需要 %d 名可战士兵。" % minimum)
	if not world._is_directly_reachable(world.player.pos, fort.pos, float(world.rules["settlement_interact_radius"])):
		return _denied("接近据点后才能扎营。")
	return {"ok": true, "reason_zh": ""}


func start(world: CampaignWorld, settlement_id: String) -> Dictionary:
	var check: Dictionary = start_check(world, settlement_id)
	if not bool(check["ok"]):
		return check
	var fort: CampaignSettlement = world.get_settlement(settlement_id)
	var siege: Dictionary = _create_record(world, fort, world.diplomacy.player_liege, [world.player.id], "camp")
	_enter_camp(world, fort)
	_sync_player_army(world, siege, fort)
	var note: String = "战团在%s城外扎营，开始打造攻城梯。" % fort.name_zh
	world._log_event(note, "warn")
	_record_siege(world, siege, "siege_started", note)
	world.hints.notify("siege_available", {"settlement": fort.name_zh, "settlement_id": fort.id}, world)
	return {"ok": true, "reason_zh": "", "siege_id": String(siege["id"])}


func start_ai_march(world: CampaignWorld, settlement_id: String, attackers: Array[String]) -> Dictionary:
	var fort: CampaignSettlement = world.get_settlement(settlement_id)
	var leader: CampaignParty = world.get_lord(attackers[0]) if not attackers.is_empty() else null
	if leader == null or fort == null or fort.kind == "village" or not world.diplomacy.is_kingdom(fort.faction_id) \
		or not world.diplomacy.is_at_war(leader.faction_id, fort.faction_id) or not get_for_settlement(settlement_id).is_empty():
		return {}
	var siege: Dictionary = _create_record(world, fort, leader.faction_id, attackers, "march")
	world.war_ai.remember_operation(siege)
	return siege


func join_check(world: CampaignWorld, siege_id: String) -> Dictionary:
	var siege: Dictionary = get_by_id(siege_id)
	if siege.is_empty() or String(siege["state"]) not in ["camp", "assault_ready"]:
		return _denied("攻城部队尚未扎营，或围城已经结束。")
	if world.diplomacy.player_liege != String(siege["attacker_faction"]):
		return _denied("只能加入所属王国的围城。")
	if not get_player_siege(world).is_empty():
		return _denied("战团已参与围城。")
	if siege.has("relief_battle_id") and not String(siege["relief_battle_id"]).is_empty():
		return _denied("营地正在交战，可前往附近战场助战。")
	var fort: CampaignSettlement = world.get_settlement(String(siege["settlement_id"]))
	if not _at_war(world, siege, fort):
		return _denied("交战条件已变，围城无法继续。")
	if not world._is_directly_reachable(world.player.pos, fort.pos, float(world.rules["settlement_interact_radius"])):
		return _denied("先前往围城营地。")
	if world.player == null or not world.player.has_combat_capable_forces():
		return _denied("战团已无可战之兵且英雄均在重伤休养，无法加入围城。")
	return {"ok": true, "reason_zh": ""}


func join(world: CampaignWorld, siege_id: String) -> Dictionary:
	var check: Dictionary = join_check(world, siege_id)
	if not bool(check["ok"]):
		return check
	var siege: Dictionary = get_by_id(siege_id)
	var fort: CampaignSettlement = world.get_settlement(String(siege["settlement_id"]))
	(siege["attacker_party_ids"] as Array).append(world.player.id)
	_enter_camp(world, fort)
	world._log_event("战团加入了%s的围城。" % fort.name_zh, "info")
	world.hints.notify("siege_available", {"settlement": fort.name_zh, "settlement_id": fort.id}, world)
	return {"ok": true, "reason_zh": "", "siege_id": siege_id}


func _enter_camp(world: CampaignWorld, fort: CampaignSettlement) -> void:
	# Settlement interactions stop slightly outside the camp radius; advance along that clear approach.
	var advance: float = world.player.pos.distance_to(fort.pos) - float(_rules(world)["camp_radius"])
	if advance >= 0.0:
		world.player.pos = world.player.pos.move_toward(fort.pos, advance + 0.05)
	world.set_waiting_in_camp(false)
	world.stop_resting()
	world.stop_player()
	world.pending_settlement_id = ""
	world.time_paused = false


func lift(world: CampaignWorld, siege_id: String) -> Dictionary:
	var siege: Dictionary = get_player_siege(world)
	if siege.is_empty() or String(siege["id"]) != siege_id or String(siege["state"]) == "assaulting":
		return _denied("当前没有可撤销的围城。")
	_leave_player(world, siege, "战团主动离开围城营地。")
	return {"ok": true, "reason_zh": ""}


func validate_player_camp(world: CampaignWorld) -> Dictionary:
	var siege: Dictionary = get_player_siege(world)
	if siege.is_empty() or String(siege["state"]) == "assaulting":
		return {}
	var fort: CampaignSettlement = world.get_settlement(String(siege["settlement_id"]))
	if fort == null or not _at_war(world, siege, fort):
		_end_siege(world, siege, "交战条件已变，围城解除。")
		return {}
	if world.diplomacy.player_liege != String(siege["attacker_faction"]):
		_leave_player(world, siege, "战团不再与围城军并肩作战，已退出围城。")
		return {}
	if world.player.pos.distance_to(fort.pos) > float(_rules(world)["camp_radius"]):
		_leave_player(world, siege, "战团已离开围城营地。")
		return {}
	if _is_player_leader(world, siege):
		_sync_player_army(world, siege, fort)
		if _ready_attackers(world, siege) < int(_rules(world)["min_attackers"]):
			_leave_player(world, siege, "可战兵力不足，战团已撤围。")
			return {}
	return siege


func step(world: CampaignWorld, hours: float) -> void:
	validate_player_camp(world)
	for siege in active_sieges():
		_step_operation(world, siege, hours)


func _step_operation(world: CampaignWorld, siege: Dictionary, hours: float) -> void:
	var state: String = String(siege["state"])
	if state == "assaulting":
		return
	var fort: CampaignSettlement = world.get_settlement(String(siege["settlement_id"]))
	if fort == null or not _at_war(world, siege, fort):
		_end_siege(world, siege, "交战条件已变，围城解除。")
		return
	var cfg: Dictionary = _rules(world)
	var radius: float = float(cfg["camp_radius"])
	var ai_led: bool = not _is_player_leader(world, siege)
	var player_here: bool = (siege["attacker_party_ids"] as Array).has(world.player.id)
	if not String(siege.get("relief_battle_id", "")).is_empty():
		return
	var ready: int = _ready_attackers(world, siege)
	if ai_led:
		var parties: Array[CampaignParty] = _attacking_lords(world, siege)
		if parties.is_empty() or parties[0].id != String(siege["attacker_party_ids"][0]) or (state != "march" and ready < int(cfg["min_attackers"])):
			_end_siege(world, siege, "围城军已退散。")
			return
		if state == "march":
			if world.campaign_hours - float(siege["started_hour"]) >= float(world.rules["war_ai"]["march_timeout_hours"]):
				_end_siege(world, siege, "围城部队未能会合，行动取消。")
				return
			for lord in parties:
				if not world._is_directly_reachable(lord.pos, fort.pos, radius) or lord.is_in_overworld_battle():
					return
			siege["state"] = "camp"
			siege["camp_elapsed_hours"] = 0.0
			siege["assault_ready_hours"] = 0.0
			_announce_ai_camp(world, siege, fort)
			state = "camp"
		if state in ["camp", "assault_ready"]:
			siege["camp_elapsed_hours"] = float(siege.get("camp_elapsed_hours", 0.0)) + hours
			var camp_max: float = float(cfg.get("ai_camp_max_hours", 96.0))
			if camp_max > 0.0 and float(siege["camp_elapsed_hours"]) >= camp_max:
				if state == "assault_ready":
					_launch_timed_out_ai_assault(world, siege, fort, player_here)
				else:
					_end_siege(world, siege, "围城久攻不下，粮草消耗殆尽，围城军撤围而去。")
				return
		for lord in parties:
			if lord.is_in_overworld_battle() or not world._is_directly_reachable(lord.pos, fort.pos, radius + 0.5):
				return
	elif _try_player_relief(world, siege, fort, radius):
		return
	if state == "camp":
		var needed: float = float(siege["prep_hours_required"])
		var speed: float = 1.0 + float(ready) * float(cfg["prep_speed_per_100_troops"]) / 100.0
		siege["prep_progress"] = minf(needed, float(siege["prep_progress"]) + hours * speed)
		if float(siege["prep_progress"]) < needed:
			return
		siege["state"] = "assault_ready"
		siege["assault_ready_hours"] = 0.0
		if player_here:
			world._log_event("攻城梯已造好，可向%s发起总攻。" % fort.name_zh, "good")
			if ai_led:
				return
	if ai_led:
		if not player_here:
			_resolve_ai_assault(world, siege, fort)
		else:
			siege["assault_ready_hours"] = float(siege.get("assault_ready_hours", 0.0)) + hours
			var wait_hours: float = float(cfg.get("ai_assault_wait_player_hours", 12.0))
			if float(siege["assault_ready_hours"]) >= wait_hours:
				_launch_timed_out_ai_assault(world, siege, fort, true)


func try_start_ai_relief(world: CampaignWorld, siege: Dictionary, defender: CampaignParty, attacker: CampaignParty) -> bool:
	if not String(siege.get("relief_battle_id", "")).is_empty() or attacker.is_in_overworld_battle() \
		or not attacker.is_active_on_map() or defender.encounter_cooldown > 0.0:
		return false
	var encounter: float = float(world.rules["encounter_radius"])
	if not world._is_directly_reachable(defender.pos, attacker.pos, encounter):
		return false
	var battle: OverworldBattle = world.start_overworld_battle(attacker, defender)
	if battle == null:
		return false
	for lord in _attacking_lords(world, siege):
		if lord != attacker and lord.pos.distance_to(battle.pos) <= float(world.rules["ai_battle_join_radius"]):
			world._join_party_to_overworld_battle(battle, lord, "a")
	siege["relief_battle_id"] = battle.id
	var name: String = world.get_settlement(String(siege["settlement_id"])).name_zh
	battle.label_zh = "%s解围战" % name
	world.diplomacy.log_event(world.get_current_day(), "%s率军驰援%s，营地爆发解围战。" % [defender.name_zh, name], "warn")
	return true


func finish_overworld_relief(world: CampaignWorld, battle: OverworldBattle, winner_side: String) -> void:
	for siege in active_sieges():
		if String(siege.get("relief_battle_id", "")) == battle.id:
			siege["relief_battle_id"] = ""
			if winner_side != "a":
				_end_siege(world, siege, "援军冲破了包围，围城解除。")
			return


func can_interrupt_player_for_battle(world: CampaignWorld, battle: OverworldBattle) -> bool:
	for siege in _records.values():
		if String(siege.get("relief_battle_id", "")) == battle.id and _is_active(siege):
			return (siege["attacker_party_ids"] as Array).has(world.player.id)
	return true


func _try_player_relief(world: CampaignWorld, siege: Dictionary, fort: CampaignSettlement, radius: float) -> bool:
	if not world.pending_encounter_bandit_id.is_empty() or not world.pending_join_battle_id.is_empty() or not world.pending_settlement_id.is_empty():
		return false
	for lord in world.lords:
		if lord.faction_id != fort.faction_id or not lord.is_active_on_map() or lord.is_in_overworld_battle() or lord.encounter_cooldown > 0.0:
			continue
		if lord.get_ready_troops() > 0 and not _stationed(lord, fort) and world._is_directly_reachable(lord.pos, fort.pos, radius):
			siege["relief_party_id"] = lord.id
			world.stop_player()
			world.set_waiting_in_camp(false)
			world.pending_encounter_bandit_id = lord.id
			world.encounter_initiator = "ai"
			world._log_event("%s率军赶来解救%s，围城营地遭到袭击！" % [lord.name_zh, fort.name_zh], "danger")
			return true
	return false


func estimate_defender_strength(world: CampaignWorld, fort: CampaignSettlement) -> float:
	var power: float = 0.0
	for stack in fort.garrison_troops:
		power += DataRegistry.estimate_troop_strength(world.registry.get_unit(String(stack["unit_id"])), int(stack["count"]) - int(stack["wounded"]))
	for lord in world.lords:
		if _stationed(lord, fort) and lord.is_active_on_map() and not lord.is_in_overworld_battle() \
			and world._is_directly_reachable(lord.pos, fort.pos, float(world.rules["settlement_interact_radius"])):
			power += lord.get_combat_strength(world.registry, world.hero_rules)
	return power * world.fief_economy.building_effect(fort, "siege_defender_mult", 1.0)


func daily_tick(world: CampaignWorld) -> void:
	validate_player_camp(world)
	var scfg: Dictionary = _rules(world)
	var skirmish_ratio: float = float(scfg.get("defender_attrition_per_day", 0.005))
	var starvation_ratio: float = float(scfg.get("starvation_attrition_per_day", 0.08))
	for siege in _records.values():
		if String(siege["state"]) not in ["camp", "assault_ready"]:
			continue
		var fort: CampaignSettlement = world.get_settlement(String(siege["settlement_id"]))
		if not _at_war(world, siege, fort):
			_end_siege(world, siege, "交战条件已变，围城解除。")
			continue
		world.garrison.ensure_granary(world, fort)
		var starving: bool = fort.food_store <= 0.01
		var ratio: float = starvation_ratio if starving else skirmish_ratio
		if starving and not bool(siege.get("starvation_logged", false)) and fort.get_garrison_total() > 0:
			siege["starvation_logged"] = true
			var s_msg: String = "⚠ %s粮仓告罄！守军陷入饥荒，开始大量减员！" % fort.name_zh
			world._log_event(s_msg, "warn")
			world.diplomacy.log_event(world.get_current_day(), s_msg, "warn")
		var roster: Array[Dictionary] = fort.garrison_troops.duplicate()
		var running: int = 0
		var casualties: int = 0
		for stack in roster:
			running += int(stack["count"])
			var quota: int = ceili(float(running) * ratio)
			var delta: int = quota - casualties
			casualties = quota
			if delta <= 0:
				continue
			var uid: String = String(stack["unit_id"])
			if starving:
				var lost: int = maxi(1, ceili(float(delta) * 0.6))
				var wound_n: int = maxi(0, delta - lost)
				CampaignParty.remove_from_troop_stacks(fort.garrison_troops, uid, lost)
				if wound_n > 0:
					var cur_st: Dictionary = CampaignParty.find_troop_stack(fort.garrison_troops, uid)
					if not cur_st.is_empty():
						cur_st["wounded"] = clampi(int(cur_st.get("wounded", 0)) + wound_n, 0, int(cur_st.get("count", 0)))
			else:
				CampaignParty.remove_from_troop_stacks(fort.garrison_troops, uid, delta)
		if world.player != null and (siege["attacker_party_ids"] as Array).has(world.player.id):
			world._grant_skill_xp_with_log(world.player.get_role_holder("engineer"), "engineering", 14.0)
			world._grant_party_skill_xp("tactics", 4.0)
			world._grant_party_skill_xp("leadership", 4.0)


func finish_relief(world: CampaignWorld, party_id: String, player_won: bool) -> void:
	var siege: Dictionary = get_player_siege(world)
	if siege.is_empty() or party_id.is_empty() or String(siege.get("relief_party_id", "")) != party_id:
		return
	siege["relief_party_id"] = ""
	if not player_won:
		_end_siege(world, siege, "援军冲破了包围，围城解除。")


func cancel_for_kingdom(world: CampaignWorld, fid: String) -> void:
	for siege in _records.values():
		if not _is_active(siege):
			continue
		if fid in [String(siege["attacker_faction"]), String(siege.get("defender_faction", ""))]:
			_end_siege(world, siege, "参战王国已经灭亡，围城解除。")


func cancel_between(world: CampaignWorld, a: String, b: String) -> void:
	for siege in active_sieges():
		var sides: Array = [String(siege["attacker_faction"]), String(siege["defender_faction"])]
		if sides.has(a) and sides.has(b):
			_end_siege(world, siege, "双方已停战，围城解除。")


func detach_lord(world: CampaignWorld, lord_id: String) -> void:
	for siege in active_sieges():
		var attackers: Array = siege["attacker_party_ids"] as Array
		if String(siege["state"]) != "assaulting" and attackers.has(lord_id):
			if String(attackers[0]) == lord_id:
				_end_siege(world, siege, "围城主将已离队，围城解除。")
				continue
			attackers.erase(lord_id)
		for field: String in ["relief_candidate_id", "defend_party_id", "relief_party_id"]:
			if String(siege.get(field, "")) == lord_id:
				siege[field] = ""
				if field == "relief_party_id" and world.pending_encounter_bandit_id == lord_id:
					world.pending_encounter_bandit_id = ""
					world.retreat_failed_bandit_id = ""
					world.encounter_initiator = "player"
	world.war_ai.release_lord(world, lord_id)


func note_lord_attack(world: CampaignWorld, lord: CampaignParty) -> void:
	var siege: Dictionary = get_player_siege(world)
	if not siege.is_empty() and _is_player_leader(world, siege) and String(siege["defender_faction"]) == lord.faction_id:
		siege["relief_party_id"] = lord.id


func get_assault_preview(world: CampaignWorld, siege_id: String) -> Dictionary:
	var siege: Dictionary = get_by_id(siege_id)
	if siege.is_empty():
		return _denied("围城已经结束。")
	var fort: CampaignSettlement = world.get_settlement(String(siege["settlement_id"]))
	var preview: Dictionary = _assault_check(world, siege, fort)
	var defense: Dictionary = _build_defenders(world, fort)
	var allies: Array[Dictionary] = _build_attacking_lords(world, siege)
	var ally_count: int = 0
	var ally_strength: float = 0.0
	for entry in allies:
		ally_count += int(entry["count"])
		ally_strength += _entry_strength(world, entry)
	preview["settlement_name_zh"] = fort.name_zh
	preview["defender_count"] = defense["count"]
	preview["reserve_count"] = defense["reserves"]
	preview["defender_strength"] = float(defense.get("total_strength", defense["strength"])) * auto_resolve_defender_mult(world, fort)
	preview["ally_count"] = ally_count
	preview["ally_strength"] = ally_strength
	var template: Dictionary = SiegeLayout.get_template(fort.battle_template)
	preview["terrain_zh"] = "%s · %s" % [String(template.get("name_zh", "城堡")),
		"夺取城墙 → 攻占市集；亦可派步兵破门" if fort.kind == "town" else "云梯登城 → 夺取主堡"]
	preview["defender_intel_zh"] = world.garrison.intel_text(world, fort)
	return preview


func prepare_assault(
	world: CampaignWorld,
	siege_id: String,
	groups: Array[Dictionary],
	heroes: Array[String],
	commander_id: String,
	use_explicit_heroes: bool
) -> BattleSetup:
	var siege: Dictionary = get_by_id(siege_id)
	if siege.is_empty():
		return null
	var fort: CampaignSettlement = world.get_settlement(String(siege["settlement_id"]))
	if not bool(_assault_check(world, siege, fort)["ok"]):
		return null
	var bonuses: Dictionary = world.get_player_modifiers().get("battle_bonuses", {}) as Dictionary
	var attackers: Dictionary = world._prepare_player_battle_entries(groups, heroes, commander_id, use_explicit_heroes, bonuses)
	if attackers.is_empty():
		return null
	var entries: Array[Dictionary] = attackers["entries"] as Array[Dictionary]
	var supports: Array[CampaignParty] = _local_attacking_lords(world, siege)
	if not supports.is_empty():
		world.armies.reserve_player_slots(world, entries, supports.size())
		entries.append_array(world.armies.build_entries(world, supports, world.get_max_battle_squads() - world.armies.regular_squads(entries), true))
	var defense: Dictionary = _build_defenders(world, fort)
	var setup: BattleSetup = _build_assault_setup(world, siege, fort, entries, defense, bonuses, String(attackers["commander_id"]), world.get_battle_size_limit())
	world.apply_player_battle_colors(setup)
	world.active_battle_context = {
		"mode": "siege",
		"siege_id": siege_id,
		"bandit_name_zh": setup.team_display_names[1],
		"bandit_strength": defense.get("total_strength", defense["strength"]),
		"player_strength": world.player.get_combat_strength(world.registry, world.hero_rules),
		"commander_hero_id": attackers["commander_id"],
		"army_battle": not supports.is_empty(),
	}
	siege["state"] = "assaulting"
	return setup


func _build_assault_setup(world: CampaignWorld, siege: Dictionary, fort: CampaignSettlement, entries: Array[Dictionary],
	defense: Dictionary, bonuses: Dictionary, commander_id: String = "", size_limit: int = -1) -> BattleSetup:
	var params: BattleSceneParams = BattleSceneParams.create_for_settlement(fort, world.terrain)
	params.base_team1_ai_tier = clampi(params.team1_ai_tier, 1, 5)
	if not world.is_tutorial_campaign:
		params.team1_ai_tier = GameSession.resolve_enemy_ai_tier(params.base_team1_ai_tier)
	world._apply_commander_ai_takeover_to_params(params, commander_id)
	var setup: BattleSetup = BattleSetup.create_campaign_battle(
		world.registry, params, String(siege["attacker_faction"]), entries,
		fort.faction_id, defense["entries"] as Array[Dictionary], false
	)
	setup.team_modifiers[0] = bonuses.duplicate(true)
	setup.team_modifiers[1] = {"army_morale_add": float((_rules(world)["assault_defender_bonus"] as Dictionary)["morale"])}
	setup.team_display_names = {0: world.player.name_zh, 1: "%s守军" % fort.name_zh}
	var eff_limit: int = size_limit if size_limit > 0 else world.get_battle_size_limit()
	setup.battle_size_limit = eff_limit
	world._apply_battle_size_and_reinforcements(setup, true, eff_limit)
	var res_entries: Array[Dictionary] = defense.get("reserve_entries", []) as Array[Dictionary]
	if not res_entries.is_empty():
		var combined_res: Array[Dictionary] = []
		var existing_t1_waves: Array = setup.reinforcement_waves.get(1, []) as Array
		for w_var in existing_t1_waves:
			if w_var is Array:
				for sp_var in w_var as Array:
					if sp_var is Dictionary:
						combined_res.append((sp_var as Dictionary).duplicate(true))
		setup.reinforcement_waves[1] = []
		for re: Dictionary in res_entries:
			var rspec: Dictionary = re.duplicate(true)
			rspec["team"] = 1
			rspec["is_commander"] = false
			rspec["is_allied_ai"] = false
			rspec["facing"] = Vector2(0.0, 1.0)
			combined_res.append(rspec)
		var wave_cap: int = mini(140, maxi(20, eff_limit / 2))
		for wave_var: Variant in BattleSetup.chunk_reinforcement_specs(combined_res, wave_cap):
			setup.add_reinforcement_wave(1, wave_var as Array[Dictionary])
	return setup


func _launch_timed_out_ai_assault(world: CampaignWorld, siege: Dictionary, fort: CampaignSettlement, detach_player: bool) -> void:
	if detach_player and world.player != null:
		(siege["attacker_party_ids"] as Array).erase(world.player.id)
		world.war_ai.release_lord(world, world.player.id, String(siege["id"]))
		var faction: String = String(siege["attacker_faction"])
		var fname: String = String(world.registry.get_faction(faction).get("name_zh", faction))
		world._log_event("等待超时，%s围城主将自行向%s发起总攻（你的战团已退出本次总攻）。" % [fname, fort.name_zh], "warn")
	_resolve_ai_assault(world, siege, fort)


func _resolve_ai_assault(world: CampaignWorld, siege: Dictionary, fort: CampaignSettlement) -> void:
	var attackers: Array[Dictionary] = _build_attacking_lords(world, siege)
	var lords: Array[CampaignParty] = _attacking_lords(world, siege)
	if attackers.is_empty():
		_end_siege(world, siege, "围城部队无力攻城，已撤围。")
		return
	attackers[0]["is_commander"] = true
	var setup: BattleSetup = _build_assault_setup(world, siege, fort, attackers, _build_defenders(world, fort), {}, "", 600)
	siege["state"] = "assaulting"
	var result: BattleResult = CampaignAutoResolver.simulate(setup, world.registry, {}, lords[0].morale, world.rng, auto_resolve_defender_mult(world, fort))
	finish_assault(world, String(siege["id"]), CampaignWorld._aggregate_battle_squads(result), result.winner_team == 0)


func finish_assault(world: CampaignWorld, siege_id: String, squads: Dictionary, attacker_won: bool) -> int:
	var siege: Dictionary = get_by_id(siege_id)
	if siege.is_empty() or String(siege["state"]) != "assaulting":
		return 0
	var fort: CampaignSettlement = world.get_settlement(String(siege["settlement_id"]))
	if fort == null:
		_end_siege(world, siege, "据点已失效，围城解除。")
		return 0
	var participants: Dictionary[String, CampaignParty] = {}
	var knocked_out: Dictionary[String, bool] = {}
	var enemies: Dictionary = squads["enemy_units_by_party"] as Dictionary
	var lord_heroes: Dictionary = squads["enemy_heroes_by_party"] as Dictionary
	for owner in enemies:
		var units: Dictionary = enemies[owner] as Dictionary
		if String(owner) == fort.id:
			for uid in units:
				var unit: Dictionary = units[uid] as Dictionary
				# Surviving assault detachments retreat from a fallen fort; reserves never take battle losses.
				var lost: int = int(unit["initial"] if attacker_won else unit["casualties"])
				CampaignParty.remove_from_troop_stacks(fort.garrison_troops, String(uid), lost, true)
		else:
			var lord: CampaignParty = world.get_lord(String(owner))
			if lord != null:
				participants[lord.id] = lord
				for uid in units:
					lord.remove_troops(String(uid), int((units[uid] as Dictionary)["casualties"]), true)
	for owner in lord_heroes:
		var lord: CampaignParty = world.get_lord(String(owner))
		if lord == null:
			continue
		participants[lord.id] = lord
		for row in (lord_heroes[owner] as Array):
			var hero: CampaignHero = lord.get_hero(String((row as Dictionary)["hero_id"]))
			if hero != null and int((row as Dictionary)["casualties"]) > 0:
				hero.apply_knockout(world.hero_rules, world.rng, 0.0)
				if hero == lord.get_primary_lord_hero():
					knocked_out[lord.id] = true
	var allies: Dictionary = squads["ally_units_by_party"] as Dictionary
	var allied_heroes: Dictionary = squads["ally_heroes_by_party"] as Dictionary
	var ally_casualties: int = 0
	for lord in _attacking_lords(world, siege):
		var records: Dictionary = allies.get(lord.id, {}) as Dictionary
		var hero_rows: Array = allied_heroes.get(lord.id, []) as Array
		if records.is_empty() and hero_rows.is_empty():
			continue
		participants[lord.id] = lord
		for uid: String in records:
			ally_casualties += lord.remove_troops(uid, int(records[uid]["casualties"]), true)
		for row: Dictionary in hero_rows:
			var hero: CampaignHero = lord.get_hero(String(row["hero_id"]))
			if hero != null and int(row["casualties"]) > 0:
				hero.apply_knockout(world.hero_rules, world.rng, 0.0)
				if hero == lord.get_primary_lord_hero():
					knocked_out[lord.id] = true
				ally_casualties += 1
	for lord in participants.values():
		if lord.get_ready_troops() <= 0:
			world._defeat_lord(lord, knocked_out.has(lord.id))
	var player_in_assault: bool = world.player != null and (siege["attacker_party_ids"] as Array).has(world.player.id)
	if attacker_won:
		if player_in_assault:
			var eng_xp: float = 48.0 if fort.kind == "town" else 36.0
			world._grant_skill_xp_with_log(world.player.get_role_holder("engineer"), "engineering", eng_xp)
		_capture_fort(world, siege, fort)
	elif not _is_player_leader(world, siege):
		if player_in_assault:
			world._grant_skill_xp_with_log(world.player.get_role_holder("engineer"), "engineering", 14.0)
		_end_siege(world, siege, "%s守军击退进攻，围城军退去。" % fort.name_zh)
	else:
		if player_in_assault:
			world._grant_skill_xp_with_log(world.player.get_role_holder("engineer"), "engineering", 14.0)
		siege["state"] = "camp"
		siege["prep_progress"] = float(siege["prep_progress"]) * float(_rules(world)["failed_assault_prep_ratio"])
		if not validate_player_camp(world).is_empty():
			world._log_event("总攻未能拿下%s，战团回到营地重整攻城器具。" % fort.name_zh, "warn")
	return ally_casualties


func prep_hours(world: CampaignWorld, fort: CampaignSettlement) -> float:
	return float(_rules(world)["prep_hours"][fort.kind]) \
		* float(SiegeLayout.get_template(fort.battle_template).get("prep_hours_mult", 1.0)) \
		* world.fief_economy.building_effect(fort, "siege_prep_hours_mult", 1.0)


func auto_resolve_defender_mult(world: CampaignWorld, fort: CampaignSettlement = null) -> float:
	return float(_rules(world)["auto_resolve_defender_mult"]) * world.fief_economy.building_effect(fort, "siege_defender_mult", 1.0)


func to_dict() -> Dictionary:
	return {"records": _records.duplicate(true), "next_id": _next_id}


func load_from_dict(world: CampaignWorld, saved: Dictionary) -> void:
	reset()
	_next_id = maxi(1, int(saved.get("next_id", 1)))
	var records: Variant = saved.get("records", {})
	if not records is Dictionary:
		return
	for key: Variant in records:
		var id: String = String(key)
		var content: Variant = records[key]
		if not content is Dictionary or not id.begins_with("siege_") or not id.trim_prefix("siege_").is_valid_int():
			continue
		_next_id = maxi(_next_id, int(id.trim_prefix("siege_")) + 1)
		var siege: Dictionary = (content as Dictionary).duplicate(true)
		var state: String = String(siege.get("state", ""))
		var fort: CampaignSettlement = world.get_settlement(String(siege.get("settlement_id", "")))
		if state not in ["march", "camp", "assault_ready", "assaulting", "lifted", "fallen"] or not siege.get("attacker_party_ids", []) is Array:
			continue
		siege["id"] = id
		siege["attacker_faction"] = String(siege.get("attacker_faction", ""))
		siege["defender_faction"] = String(siege.get("defender_faction", fort.faction_id if fort != null else ""))
		siege["settlement_id"] = fort.id if fort != null else ""
		var original: Array = siege.get("attacker_party_ids", []) as Array
		var leader: String = String(original[0]) if not original.is_empty() else ""
		var attackers: Array[String] = _restore_attackers(world, siege, original)
		siege["attacker_party_ids"] = attackers
		if _is_active(siege) and (fort == null or fort.kind == "village" or not _at_war(world, siege, fort) \
				or attackers.is_empty() or attackers[0] != leader):
			# Only a relief battle with the saved leader on its assault side belongs to this record.
			var battle: OverworldBattle = world.get_overworld_battle(String(siege.get("relief_battle_id", "")))
			if battle == null or not battle.side_a_ids.has(leader):
				siege["relief_battle_id"] = ""
			_end_siege(world, siege, "", true)
			if fort != null and fort.kind != "village":
				_records[id] = siege
			continue
		if fort == null or fort.kind == "village" or (_is_active(siege) and not get_for_settlement(fort.id).is_empty()):
			continue
		siege["started_hour"] = float(siege.get("started_hour", world.campaign_hours))
		siege["camp_elapsed_hours"] = maxf(0.0, float(siege.get("camp_elapsed_hours", 0.0)))
		siege["assault_ready_hours"] = maxf(0.0, float(siege.get("assault_ready_hours", 0.0)))
		var hours: float = float(siege.get("prep_hours_required", 0.0))
		siege["prep_hours_required"] = hours if hours > 0.0 else prep_hours(world, fort)
		siege["prep_progress"] = clampf(float(siege.get("prep_progress", 0.0)), 0.0, float(siege["prep_hours_required"]))
		if state == "assaulting":
			siege["state"] = "assault_ready" # Tactical scenes are not serialized.
		if _is_active(siege):
			for field: String in ["relief_candidate_id", "defend_party_id", "relief_party_id"]:
				var defender: CampaignParty = world.get_lord(String(siege.get(field, "")))
				var invalid_battle: bool = (field == "relief_party_id" and defender != null and defender.is_in_overworld_battle())
				if defender == null or not defender.is_active_on_map() or defender.faction_id != String(siege["defender_faction"]) or invalid_battle or defender.get_ready_troops() <= 0:
					siege[field] = ""
			var relief_battle: OverworldBattle = world.get_overworld_battle(String(siege.get("relief_battle_id", "")))
			if relief_battle == null or not relief_battle.side_a_ids.has(leader):
				siege["relief_battle_id"] = ""
		else:
			siege["relief_candidate_id"] = ""
			siege["defend_party_id"] = ""
			siege["relief_party_id"] = ""
			siege["relief_battle_id"] = ""
		_records[id] = siege


func restore_player_relief(world: CampaignWorld) -> void:
	var active: Dictionary = validate_player_camp(world)
	if active.is_empty():
		return
	var relief_id: String = String(active.get("relief_party_id", ""))
	if not relief_id.is_empty():
		world.pending_encounter_bandit_id = relief_id
		world.encounter_initiator = "ai"


func _restore_attackers(world: CampaignWorld, siege: Dictionary, source: Array) -> Array[String]:
	var attackers: Array[String] = []
	var faction: String = String(siege["attacker_faction"])
	for entry: Variant in source:
		var id: String = String(entry)
		var lord: CampaignParty = world.get_lord(id)
		if attackers.has(id):
			continue
		if id == world.player.id and world.diplomacy.player_liege == faction:
			attackers.append(id)
		elif lord != null and lord.faction_id == faction and lord.is_active_on_map() and lord.get_ready_troops() > 0:
			attackers.append(id)
	return attackers


func _assault_check(world: CampaignWorld, siege: Dictionary, fort: CampaignSettlement) -> Dictionary:
	if String(siege["state"]) != "assault_ready":
		return _denied("攻城梯尚未就绪。")
	if not (siege["attacker_party_ids"] as Array).has(world.player.id) or world.diplomacy.player_liege != String(siege["attacker_faction"]) or not _at_war(world, siege, fort):
		return _denied("当前战团无法发起这次总攻。")
	if world.player.pos.distance_to(fort.pos) > float(_rules(world)["camp_radius"]):
		return _denied("战团已离开围城营地。")
	var minimum: int = int(_rules(world)["min_attackers"])
	if _ready_attackers(world, siege) < minimum:
		return _denied("发起总攻至少需要 %d 名可战士兵。" % minimum)
	if not String(siege.get("relief_battle_id", "")).is_empty():
		return _denied("营地正在进行解围战。")
	for lord in _attacking_lords(world, siege):
		if lord.is_in_overworld_battle() or not _is_lord_in_siege_range(world, siege, fort, lord):
			return _denied("等待友军返回围城营地。")
	if not world.pending_encounter_bandit_id.is_empty() or not world.pending_join_battle_id.is_empty():
		return _denied("先处理眼前的战斗。")
	return {"ok": true, "reason_zh": ""}


func _build_defenders(world: CampaignWorld, fort: CampaignSettlement) -> Dictionary:
	var roster: Array[Dictionary] = []
	_append_stacks(world.registry, roster, fort.garrison_troops, fort.id)
	for lord in world.lords:
		if not _stationed(lord, fort) or not lord.is_active_on_map() or lord.is_in_overworld_battle():
			continue
		if not world._is_directly_reachable(lord.pos, fort.pos, float(world.rules["settlement_interact_radius"])):
			continue
		_append_lord(world, roster, lord, false)
	var total: int = 0
	for entry in roster:
		total += int(entry["count"])
	var template: Dictionary = SiegeLayout.get_template(fort.battle_template)
	var count: int = mini(total, int(template.get("max_defenders", _rules(world)["max_assault_defenders"])))
	var scale: float = float(count) / float(maxi(1, total))
	var running: int = 0
	var deployed: int = 0
	var entries: Array[Dictionary] = []
	var reserve_entries: Array[Dictionary] = []
	var strength: float = 0.0
	var reserve_strength: float = 0.0
	for entry in roster:
		var orig_count: int = int(entry["count"])
		running += orig_count
		var quota: int = roundi(float(running) * scale)
		var take: int = quota - deployed
		deployed = quota
		var excess: int = orig_count - take
		if take > 0:
			var init_entry: Dictionary = entry.duplicate(true)
			init_entry["count"] = take
			init_entry["is_commander"] = entries.is_empty()
			entries.append(init_entry)
			strength += _entry_strength(world, init_entry)
		if excess > 0:
			var res_entry: Dictionary = entry.duplicate(true)
			res_entry["count"] = excess
			res_entry["is_commander"] = false
			reserve_entries.append(res_entry)
			reserve_strength += _entry_strength(world, res_entry)
	return {
		"entries": entries,
		"reserve_entries": reserve_entries,
		"strength": strength,
		"total_strength": strength + reserve_strength,
		"count": count,
		"reserves": total - count,
	}


func _entry_strength(world: CampaignWorld, entry: Dictionary) -> float:
	var unit: Dictionary = entry.get("unit_def_override", {}) as Dictionary
	if unit.is_empty():
		var strength: float = 0.0
		for stack in CampaignParty.get_group_members(entry):
			strength += DataRegistry.estimate_troop_strength(world.registry.get_unit(String(stack["unit_id"])), int(stack["count"]))
		return strength
	return CampaignHero.estimate_combat_strength(
		float(unit["hp"]), float(unit["attack_damage"]), float(unit["armor"]),
		int(unit.get("cleave_targets", 0)), bool(unit.get("mounted", false)), float(entry["start_hp_ratio"])
	)


func _build_attacking_lords(world: CampaignWorld, siege: Dictionary) -> Array[Dictionary]:
	return world.armies.build_entries(world, _local_attacking_lords(world, siege), world.get_max_battle_squads(), true)


func _is_lord_in_siege_range(world: CampaignWorld, siege: Dictionary, fort: CampaignSettlement, lord: CampaignParty) -> bool:
	if fort == null or lord == null:
		return false
	if lord.pos.distance_to(fort.pos) <= float(_rules(world)["camp_radius"]) + 0.5:
		return true
	if _is_player_leader(world, siege) and world.player != null:
		return world._is_directly_reachable(lord.pos, world.player.pos, float(world.rules["ai_battle_join_radius"]))
	return false


func _local_attacking_lords(world: CampaignWorld, siege: Dictionary) -> Array[CampaignParty]:
	var lords: Array[CampaignParty] = []
	var fort: CampaignSettlement = world.get_settlement(String(siege["settlement_id"]))
	for lord in _attacking_lords(world, siege):
		if not lord.is_in_overworld_battle() and _is_lord_in_siege_range(world, siege, fort, lord):
			lords.append(lord)
	return lords


func _sync_player_army(world: CampaignWorld, siege: Dictionary, fort: CampaignSettlement) -> void:
	var members: Array[String] = [world.player.id]
	var seen: Dictionary[String, bool] = {world.player.id: true}
	for origin: Vector2 in [fort.pos, world.player.pos]:
		for lord in world.armies.nearby_lords(world, world.player, origin):
			if seen.has(lord.id):
				continue
			if _is_lord_in_siege_range(world, siege, fort, lord):
				seen[lord.id] = true
				members.append(lord.id)
	for id: String in (siege["attacker_party_ids"] as Array):
		if not members.has(id):
			world.war_ai.release_lord(world, id, String(siege["id"]))
	siege["attacker_party_ids"] = members


func _append_stacks(registry: DataRegistry, roster: Array[Dictionary], stacks: Array[Dictionary], owner: String) -> void:
	for stack in stacks:
		var ready: int = int(stack["count"]) - int(stack["wounded"])
		if ready > 0:
			var uid: String = String(stack["unit_id"])
			roster.append({"unit_id": uid, "count": ready, "owner_party_id": owner,
				"formation_id": DataRegistry.default_formation_for(registry.get_unit(uid))})


func _append_lord(world: CampaignWorld, roster: Array[Dictionary], lord: CampaignParty, allied: bool) -> void:
	var hero: CampaignHero = lord.get_primary_lord_hero()
	if hero != null and hero.alive and hero.hp_ratio > 0.05:
		var unit: Dictionary = hero.to_battle_unit_def(world.registry, world.hero_rules)
		roster.append({
			"unit_id": String(unit["id"]), "count": 1, "owner_party_id": lord.id,
			"unit_def_override": unit, "hero_id": hero.id, "is_hero": true,
			"start_hp_ratio": hero.get_deploy_start_hp_ratio(world.hero_rules), "formation_id": "line",
			"is_allied_ai": allied,
		})
	if not allied:
		_append_stacks(world.registry, roster, lord.troops, lord.id)
		return
	for group in lord.build_role_mixed_battle_groups(world.registry, world.get_max_battle_squads()):
		group["owner_party_id"] = lord.id
		group["is_allied_ai"] = true
		group["is_commander"] = false
		roster.append(group)


func _stationed(lord: CampaignParty, fort: CampaignSettlement) -> bool:
	return lord.faction_id == fort.faction_id and lord.target_settlement_id == fort.id \
		and (lord.rest_timer_hours > 0.0 or lord.ai_state == "defend")


func _capture_fort(world: CampaignWorld, siege: Dictionary, fort: CampaignSettlement) -> void:
	var attackers: Array = siege["attacker_party_ids"] as Array
	var leader: String = String(attackers[0])
	var player_led: bool = leader == world.player.id
	var owner: String = "" if player_led and not world.diplomacy.has_fief_rights() else leader
	siege["state"] = "fallen"
	siege["ended_hour"] = world.campaign_hours
	siege["relief_battle_id"] = ""
	siege["relief_party_id"] = ""
	siege["relief_candidate_id"] = ""
	siege["defend_party_id"] = ""
	world.war_ai.release_operation(world, siege)
	var capture: Dictionary = world.transfer_settlement(fort.id, String(siege["attacker_faction"]), owner, "player_siege" if player_led else "siege")
	if bool(capture["ok"]):
		if attackers.has(world.player.id):
			world._battle_notes.append(String(capture["message_zh"]))
			world._add_merit(int(world.rules["army"]["siege_victory_merit"]), "攻陷%s" % fort.name_zh)
	else:
		_end_siege(world, siege, String(capture["reason_zh"]))


func _at_war(world: CampaignWorld, siege: Dictionary, fort: CampaignSettlement) -> bool:
	var attacker: String = String(siege["attacker_faction"])
	return fort != null and fort.faction_id == String(siege["defender_faction"]) \
		and world.diplomacy.is_at_war(attacker, fort.faction_id)


func is_active_operation(siege: Dictionary) -> bool:
	return _is_active(siege)


func _is_active(siege: Dictionary) -> bool:
	return String(siege.get("state", "")) in ["march", "camp", "assault_ready", "assaulting"]


func _end_siege(world: CampaignWorld, siege: Dictionary, message: String, silent: bool = false) -> void:
	var fort: CampaignSettlement = world.get_settlement(String(siege.get("settlement_id", "")))
	if not silent and String(siege.get("state", "")) != "march":
		_record_siege(world, siege, "siege_lifted", "%s：%s" % [fort.name_zh, message] if fort != null else message)
	siege["state"] = "lifted"
	siege["ended_hour"] = float(siege.get("ended_hour", world.campaign_hours)) if silent else world.campaign_hours
	var battle: OverworldBattle = world.get_overworld_battle(String(siege.get("relief_battle_id", "")))
	if battle != null:
		for party_id: String in battle.side_a_ids + battle.side_b_ids:
			var party: CampaignParty = world.get_ai_party(party_id)
			if party == null or party.active_battle_id != battle.id:
				continue
			party.active_battle_id = ""
			if party.kind == "lord" and party.get_ready_troops() <= 0:
				world._defeat_lord(party)
			elif party.kind == "lord":
				world._set_lord_navigation_intent(party, "patrol")
				party.target_pos = party.pos
				party.is_moving = false
			else:
				party.ai_state = "trade" if party.kind == "caravan" else "patrol"
		world._remove_overworld_battle_by_id(battle.id)
		if world.pending_join_battle_id == battle.id:
			world.pending_join_battle_id = ""
		if world.player.target_battle_id == battle.id:
			world.stop_player()
	siege["relief_battle_id"] = ""
	var relief_id: String = String(siege.get("relief_party_id", ""))
	if not relief_id.is_empty() and relief_id == world.pending_encounter_bandit_id:
		world.pending_encounter_bandit_id = ""
		world.retreat_failed_bandit_id = ""
		world.encounter_initiator = "player"
	siege["relief_party_id"] = ""
	siege["relief_candidate_id"] = ""
	siege["defend_party_id"] = ""
	world.war_ai.release_operation(world, siege)
	if not silent and ((siege["attacker_party_ids"] as Array).has(world.player.id) or message.ends_with("围城军退去。")):
		world._log_event(message, "warn")


func _leave_player(world: CampaignWorld, siege: Dictionary, message: String) -> void:
	if _is_player_leader(world, siege):
		_end_siege(world, siege, message)
	else:
		(siege["attacker_party_ids"] as Array).erase(world.player.id)
		world.war_ai.release_lord(world, world.player.id, String(siege["id"]))
		world._log_event(message, "info")


func _is_player_leader(world: CampaignWorld, siege: Dictionary) -> bool:
	var attackers: Array = siege["attacker_party_ids"] as Array
	return not attackers.is_empty() and String(attackers[0]) == world.player.id


func _attacking_lords(world: CampaignWorld, siege: Dictionary) -> Array[CampaignParty]:
	var lords: Array[CampaignParty] = []
	for id: String in (siege["attacker_party_ids"] as Array):
		var lord: CampaignParty = world.get_lord(id)
		if lord != null and lord.is_active_on_map() and lord.faction_id == String(siege["attacker_faction"]):
			lords.append(lord)
	return lords


func _ready_attackers(world: CampaignWorld, siege: Dictionary) -> int:
	var count: int = world.player.get_ready_troops() if (siege["attacker_party_ids"] as Array).has(world.player.id) else 0
	for lord in _attacking_lords(world, siege):
		count += lord.get_ready_troops()
	return count


func _create_record(world: CampaignWorld, fort: CampaignSettlement, attacker: String, attackers: Array, state: String) -> Dictionary:
	var id: String = "siege_%d" % _next_id
	_next_id += 1
	var siege: Dictionary = {
		"id": id, "settlement_id": fort.id, "attacker_faction": attacker, "defender_faction": fort.faction_id,
		"attacker_party_ids": attackers.duplicate(), "started_hour": world.campaign_hours,
		"prep_hours_required": prep_hours(world, fort),
		"prep_progress": 0.0, "camp_elapsed_hours": 0.0, "assault_ready_hours": 0.0,
		"state": state, "relief_party_id": "", "relief_battle_id": "",
		"relief_candidate_id": "", "defend_party_id": "",
	}
	_records[id] = siege
	return siege


func _announce_ai_camp(world: CampaignWorld, siege: Dictionary, fort: CampaignSettlement) -> void:
	var faction: String = String(siege["attacker_faction"])
	var name: String = String(world.registry.get_faction(faction).get("name_zh", faction))
	var text: String = "%s在%s城外扎营，开始围城。" % [name, fort.name_zh]
	_record_siege(world, siege, "siege_started", text)
	world.diplomacy.log_event(world.get_current_day(), text, "warn")
	if faction == world.diplomacy.player_liege or fort.faction_id == world.diplomacy.player_liege:
		world._log_event(text, "warn")


func _record_siege(world: CampaignWorld, siege: Dictionary, kind: String, message: String) -> void:
	var refs: Array[String] = ["settlement:" + String(siege.get("settlement_id", "")),
		"kingdom:" + String(siege.get("attacker_faction", "")), "kingdom:" + String(siege.get("defender_faction", ""))]
	for party_id: String in (siege.get("attacker_party_ids", []) as Array):
		refs.append(world.chronicle_party_ref(party_id))
	world.record_chronicle(kind, message, refs)


func _rules(world: CampaignWorld) -> Dictionary:
	return world.rules["siege"] as Dictionary


func _denied(reason: String) -> Dictionary:
	return {"ok": false, "reason_zh": reason}
