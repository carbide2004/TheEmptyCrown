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


func get_for_settlement(settlement_id: String) -> Dictionary:
	for siege in _records.values():
		if String(siege["settlement_id"]) == settlement_id and _is_active(siege):
			return siege
	return {}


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
	var cfg: Dictionary = _rules(world)
	var id: String = "siege_%d" % _next_id
	_next_id += 1
	_records[id] = {
		"id": id,
		"settlement_id": settlement_id,
		"attacker_faction": world.diplomacy.player_liege,
		"defender_faction": fort.faction_id,
		"attacker_party_ids": [world.player.id],
		"started_hour": world.campaign_hours,
		"prep_hours_required": float((cfg["prep_hours"] as Dictionary)[fort.kind]),
		"prep_progress": 0.0,
		"state": "camp",
		"relief_party_id": "",
	}
	# Settlement interactions stop slightly outside the camp radius; advance along that clear approach.
	var advance: float = world.player.pos.distance_to(fort.pos) - float(cfg["camp_radius"])
	if advance >= 0.0:
		world.player.pos = world.player.pos.move_toward(fort.pos, advance + 0.05)
	world.set_waiting_in_camp(false)
	world.stop_resting()
	world.stop_player()
	world.pending_settlement_id = ""
	world.time_paused = false
	world._log_event("战团在%s城外扎营，开始打造攻城梯。" % fort.name_zh, "warn")
	return {"ok": true, "reason_zh": "", "siege_id": id}


func lift(world: CampaignWorld, siege_id: String) -> Dictionary:
	var siege: Dictionary = get_player_siege(world)
	if siege.is_empty() or String(siege["id"]) != siege_id or String(siege["state"]) == "assaulting":
		return _denied("当前没有可撤销的围城。")
	_end_siege(world, siege, "战团主动撤围。")
	return {"ok": true, "reason_zh": ""}


func validate_player_camp(world: CampaignWorld) -> Dictionary:
	var siege: Dictionary = get_player_siege(world)
	if siege.is_empty() or String(siege["state"]) == "assaulting":
		return {}
	var fort: CampaignSettlement = world.get_settlement(String(siege["settlement_id"]))
	if fort == null or not _at_war(world, siege, fort):
		_end_siege(world, siege, "交战条件已变，围城解除。")
		return {}
	if world.player.pos.distance_to(fort.pos) > float(_rules(world)["camp_radius"]):
		_end_siege(world, siege, "战团已离开营地，围城解除。")
		return {}
	return siege


func step(world: CampaignWorld, hours: float) -> void:
	var siege: Dictionary = validate_player_camp(world)
	if siege.is_empty():
		return
	if not world.pending_encounter_bandit_id.is_empty() or not world.pending_join_battle_id.is_empty():
		return
	var fort: CampaignSettlement = world.get_settlement(String(siege["settlement_id"]))
	var cfg: Dictionary = _rules(world)
	var radius: float = float(cfg["camp_radius"])
	for lord in world.lords:
		if lord.faction_id != fort.faction_id or not lord.is_active_on_map() or lord.is_in_overworld_battle() or lord.encounter_cooldown > 0.0:
			continue
		if lord.get_ready_troops() > 0 and not _stationed(lord, fort) and world._is_directly_reachable(lord.pos, fort.pos, radius):
			siege["relief_party_id"] = lord.id
			world.stop_player()
			world.set_waiting_in_camp(false)
			world.pending_encounter_bandit_id = lord.id
			world._log_event("%s率军赶来解救%s，围城营地遭到袭击！" % [lord.name_zh, fort.name_zh], "danger")
			return
	if String(siege["state"]) == "camp":
		var needed: float = float(siege["prep_hours_required"])
		var speed: float = 1.0 + float(world.player.get_ready_troops()) * float(cfg["prep_speed_per_100_troops"]) / 100.0
		siege["prep_progress"] = minf(needed, float(siege["prep_progress"]) + hours * speed)
		if float(siege["prep_progress"]) >= needed:
			siege["state"] = "assault_ready"
			world._log_event("攻城梯已造好，可向%s发起总攻。" % fort.name_zh, "good")


func daily_tick(world: CampaignWorld) -> void:
	var ratio: float = float(_rules(world)["defender_attrition_per_day"])
	for siege in _records.values():
		if not _is_active(siege) or String(siege["state"]) == "assaulting":
			continue
		var fort: CampaignSettlement = world.get_settlement(String(siege["settlement_id"]))
		var roster: Array[Dictionary] = fort.garrison_troops.duplicate()
		var running: int = 0
		var casualties: int = 0
		for stack in roster:
			running += int(stack["count"])
			var quota: int = ceili(float(running) * ratio)
			CampaignParty.remove_from_troop_stacks(fort.garrison_troops, String(stack["unit_id"]), quota - casualties)
			casualties = quota


func finish_relief(world: CampaignWorld, party_id: String, player_won: bool) -> void:
	var siege: Dictionary = get_player_siege(world)
	if siege.is_empty() or party_id.is_empty() or String(siege["relief_party_id"]) != party_id:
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


func note_lord_attack(world: CampaignWorld, lord: CampaignParty) -> void:
	var siege: Dictionary = get_player_siege(world)
	if not siege.is_empty() and world.get_settlement(String(siege["settlement_id"])).faction_id == lord.faction_id:
		siege["relief_party_id"] = lord.id


func get_assault_preview(world: CampaignWorld, siege_id: String) -> Dictionary:
	var siege: Dictionary = get_by_id(siege_id)
	if siege.is_empty():
		return _denied("围城已经结束。")
	var fort: CampaignSettlement = world.get_settlement(String(siege["settlement_id"]))
	var preview: Dictionary = _assault_check(world, siege, fort)
	var defense: Dictionary = _build_defenders(world, fort)
	preview["settlement_name_zh"] = fort.name_zh
	preview["defender_count"] = defense["count"]
	preview["reserve_count"] = defense["reserves"]
	preview["defender_strength"] = float(defense["strength"]) * auto_resolve_defender_mult(world)
	preview["terrain_zh"] = "城墙 · 云梯登城 · 夺取内院"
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
	var defense: Dictionary = _build_defenders(world, fort)
	var params: BattleSceneParams = BattleSceneParams.create_siege_default(maxi(1, fort.id.hash() & 0x7fffffff))
	world._apply_commander_ai_takeover_to_params(params, String(attackers["commander_id"]))
	var setup: BattleSetup = BattleSetup.create_campaign_battle(
		world.registry, params, String(siege["attacker_faction"]), attackers["entries"] as Array[Dictionary],
		fort.faction_id, defense["entries"] as Array[Dictionary], false
	)
	setup.team_modifiers[0] = bonuses.duplicate(true)
	setup.team_modifiers[1] = {"army_morale_add": float((_rules(world)["assault_defender_bonus"] as Dictionary)["morale"])}
	setup.team_display_names = {0: world.player.name_zh, 1: "%s守军" % fort.name_zh}
	world.active_battle_context = {
		"mode": "siege",
		"siege_id": siege_id,
		"bandit_name_zh": setup.team_display_names[1],
		"bandit_strength": defense["strength"],
		"player_strength": world.player.get_combat_strength(world.registry, world.hero_rules),
		"commander_hero_id": attackers["commander_id"],
	}
	siege["state"] = "assaulting"
	return setup


func finish_assault(world: CampaignWorld, siege_id: String, squads: Dictionary, player_won: bool) -> void:
	var siege: Dictionary = get_by_id(siege_id)
	if siege.is_empty() or String(siege["state"]) != "assaulting":
		return
	var fort: CampaignSettlement = world.get_settlement(String(siege["settlement_id"]))
	var enemies: Dictionary = squads["enemy_units_by_party"] as Dictionary
	var lord_heroes: Dictionary = squads["enemy_heroes_by_party"] as Dictionary
	for owner in enemies:
		var units: Dictionary = enemies[owner] as Dictionary
		if String(owner) == fort.id:
			for uid in units:
				var unit: Dictionary = units[uid] as Dictionary
				# Surviving assault detachments retreat from a fallen fort; reserves never take battle losses.
				var lost: int = int(unit["initial"] if player_won else unit["casualties"])
				CampaignParty.remove_from_troop_stacks(fort.garrison_troops, String(uid), lost, true)
		else:
			var lord: CampaignParty = world.get_lord(String(owner))
			if lord != null:
				for uid in units:
					lord.remove_troops(String(uid), int((units[uid] as Dictionary)["casualties"]), true)
	for owner in lord_heroes:
		var lord: CampaignParty = world.get_lord(String(owner))
		if lord == null:
			continue
		for row in (lord_heroes[owner] as Array):
			var hero: CampaignHero = lord.get_hero(String((row as Dictionary)["hero_id"]))
			if hero != null and int((row as Dictionary)["casualties"]) > 0:
				hero.apply_knockout(world.hero_rules, world.rng, 0.0)
	if player_won:
		_capture_fort(world, siege, fort)
	else:
		siege["state"] = "camp"
		siege["prep_progress"] = float(siege["prep_progress"]) * float(_rules(world)["failed_assault_prep_ratio"])
		if not validate_player_camp(world).is_empty():
			world._log_event("总攻未能拿下%s，战团回到营地重整攻城器具。" % fort.name_zh, "warn")


func auto_resolve_defender_mult(world: CampaignWorld) -> float:
	return float(_rules(world)["auto_resolve_defender_mult"])


func to_dict() -> Dictionary:
	return {"records": _records.duplicate(true), "next_id": _next_id}


func load_from_dict(world: CampaignWorld, saved: Dictionary) -> void:
	_next_id = int(saved.get("next_id", 1))
	_records.assign((saved.get("records", {}) as Dictionary).duplicate(true))
	for siege in _records.values():
		if not siege.has("defender_faction"):
			var fort: CampaignSettlement = world.get_settlement(String(siege["settlement_id"]))
			siege["defender_faction"] = fort.faction_id if fort != null else ""
		if String(siege["state"]) == "assaulting":
			siege["state"] = "assault_ready" # Tactical scenes are not part of a campaign save.
	var active: Dictionary = get_player_siege(world)
	if not active.is_empty() and not String(active["relief_party_id"]).is_empty():
		var relief: CampaignParty = world.get_lord(String(active["relief_party_id"]))
		if relief != null and relief.is_active_on_map():
			world.pending_encounter_bandit_id = relief.id
		else:
			active["relief_party_id"] = ""


func _assault_check(world: CampaignWorld, siege: Dictionary, fort: CampaignSettlement) -> Dictionary:
	if String(siege["state"]) != "assault_ready":
		return _denied("攻城梯尚未就绪。")
	if not (siege["attacker_party_ids"] as Array).has(world.player.id) or not _at_war(world, siege, fort):
		return _denied("当前战团无法发起这次总攻。")
	if world.player.pos.distance_to(fort.pos) > float(_rules(world)["camp_radius"]):
		return _denied("战团已离开围城营地。")
	var minimum: int = int(_rules(world)["min_attackers"])
	if world.player.get_ready_troops() < minimum:
		return _denied("发起总攻至少需要 %d 名可战士兵。" % minimum)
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
		var hero: CampaignHero = lord.get_primary_lord_hero()
		if hero != null and hero.alive and hero.hp_ratio > 0.05:
			var unit: Dictionary = hero.to_battle_unit_def(world.registry, world.hero_rules)
			roster.append({
				"unit_id": String(unit["id"]), "count": 1, "owner_party_id": lord.id,
				"unit_def_override": unit, "hero_id": hero.id, "is_hero": true,
				"start_hp_ratio": hero.get_deploy_start_hp_ratio(world.hero_rules), "formation_id": "line",
			})
		_append_stacks(world.registry, roster, lord.troops, lord.id)
	var total: int = 0
	for entry in roster:
		total += int(entry["count"])
	var count: int = mini(total, int(_rules(world)["max_assault_defenders"]))
	var scale: float = float(count) / float(maxi(1, total))
	var running: int = 0
	var deployed: int = 0
	var entries: Array[Dictionary] = []
	var strength: float = 0.0
	for entry in roster:
		running += int(entry["count"])
		var quota: int = roundi(float(running) * scale)
		var take: int = quota - deployed
		deployed = quota
		if take <= 0:
			continue
		entry["count"] = take
		entry["is_commander"] = entries.is_empty()
		entries.append(entry)
		var hero_unit: Dictionary = entry.get("unit_def_override", {}) as Dictionary
		if hero_unit.is_empty():
			strength += DataRegistry.estimate_troop_strength(world.registry.get_unit(String(entry["unit_id"])), take)
		else:
			strength += CampaignHero.estimate_combat_strength(
				float(hero_unit["hp"]), float(hero_unit["attack_damage"]), float(hero_unit["armor"]),
				int(hero_unit.get("cleave_targets", 0)), bool(hero_unit.get("mounted", false)), float(entry["start_hp_ratio"])
			)
	return {"entries": entries, "strength": strength, "count": count, "reserves": total - count}


func _append_stacks(registry: DataRegistry, roster: Array[Dictionary], stacks: Array[Dictionary], owner: String) -> void:
	for stack in stacks:
		var ready: int = int(stack["count"]) - int(stack["wounded"])
		if ready > 0:
			var uid: String = String(stack["unit_id"])
			roster.append({"unit_id": uid, "count": ready, "owner_party_id": owner,
				"formation_id": DataRegistry.default_formation_for(registry.get_unit(uid))})


func _stationed(lord: CampaignParty, fort: CampaignSettlement) -> bool:
	return lord.faction_id == fort.faction_id and lord.target_settlement_id == fort.id \
		and (lord.rest_timer_hours > 0.0 or lord.ai_state == "defend")


func _capture_fort(world: CampaignWorld, siege: Dictionary, fort: CampaignSettlement) -> void:
	var attackers: Array = siege["attacker_party_ids"] as Array
	var leader: String = String(attackers[0])
	var player_led: bool = leader == world.player.id
	var owner: String = "" if player_led and world.diplomacy.player_status != "vassal" else leader
	siege["state"] = "fallen"
	var capture: Dictionary = world.transfer_settlement(fort.id, String(siege["attacker_faction"]), owner, "player_siege" if player_led else "siege")
	if bool(capture["ok"]):
		if attackers.has(world.player.id):
			world._battle_notes.append(String(capture["message_zh"]))
	else:
		_end_siege(world, siege, String(capture["reason_zh"]))


func _at_war(world: CampaignWorld, siege: Dictionary, fort: CampaignSettlement) -> bool:
	var attacker: String = String(siege["attacker_faction"])
	return world.diplomacy.player_liege == attacker and fort.faction_id == String(siege["defender_faction"]) \
		and world.diplomacy.is_at_war(attacker, fort.faction_id)


func _is_active(siege: Dictionary) -> bool:
	return String(siege["state"]) in ["camp", "assault_ready", "assaulting"]


func _end_siege(world: CampaignWorld, siege: Dictionary, message: String) -> void:
	siege["state"] = "lifted"
	world._log_event(message, "warn")


func _rules(world: CampaignWorld) -> Dictionary:
	return world.rules["siege"] as Dictionary


func _denied(reason: String) -> Dictionary:
	return {"ok": false, "reason_zh": reason}
