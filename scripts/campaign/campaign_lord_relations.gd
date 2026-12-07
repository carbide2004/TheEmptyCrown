class_name CampaignLordRelations
extends RefCounted
## Personal ties, dialogue and diplomatic choices. Keys are campaign lord party IDs.

const DATA_PATH: String = "res://data/lord_dialogue.json"

var data: Dictionary = {}
var approach_id: String = ""
var pending_lord_id: String = ""
var _personalities: Dictionary[String, Dictionary] = {}
var _relations: Dictionary[String, int] = {}
var _gift_days: Dictionary[String, int] = {}


func load_data(lord_templates: Array) -> bool:
	if data.is_empty():
		data = DataRegistry._load_json_dict(DATA_PATH)
	if data.is_empty():
		return false
	_personalities.clear()
	for spec: Dictionary in lord_templates:
		_personalities[String(spec["id"])] = spec.get("personality", {}) as Dictionary
	return true


func reset() -> void:
	_relations.clear()
	_gift_days.clear()
	approach_id = ""
	pending_lord_id = ""


func get_relation(lord_id: String) -> int:
	return int(_relations.get(lord_id, 0))


func get_personality(lord_id: String) -> Dictionary:
	return _personalities.get(lord_id, {}) as Dictionary


func change_relation(lord_id: String, delta: int) -> int:
	if lord_id.is_empty() or delta == 0:
		return 0
	var before: int = get_relation(lord_id)
	var after: int = clampi(before + delta, -100, 100)
	_relations[lord_id] = after
	return after - before


func note_battle(world: CampaignWorld, squads: Dictionary, won: bool, retreated: bool, siege: bool) -> void:
	if retreated:
		return
	for lord_id in _battle_lords(world, squads, "ally"):
		change_relation(lord_id, _value("battle_ally_win" if won else "battle_ally_loss"))
	if siege and won:
		for lord_id in _battle_lords(world, squads, "enemy"):
			note_defeated(lord_id, false)


func _battle_lords(world: CampaignWorld, squads: Dictionary, side: String) -> Array[String]:
	var owners: Array = (squads[side + "_units_by_party"] as Dictionary).keys() + (squads[side + "_heroes_by_party"] as Dictionary).keys()
	var ids: Array[String] = []
	for id: String in owners:
		if not ids.has(id) and world.get_lord(id) != null:
			ids.append(id)
	return ids


func note_defeated(lord_id: String, captured: bool) -> void:
	change_relation(lord_id, _value("defeated") + (_value("captured") if captured else 0))


func note_released(lord_id: String) -> void:
	change_relation(lord_id, _value("released") + _trait(lord_id, "mercy") * _value("released_mercy_factor"))


func note_quest(lord_id: String) -> void:
	change_relation(lord_id, _value("quest_done"))


func approach_check(world: CampaignWorld, lord_id: String) -> Dictionary:
	if world.is_tutorial_campaign:
		return _denied("tutorial")
	var lord: CampaignParty = world.get_lord(lord_id)
	if lord == null or not lord.is_active_on_map():
		return _denied("absent")
	if lord.is_in_overworld_battle():
		return _denied("engaged")
	return {"ok": true, "reason_zh": ""}


func try_arrival(world: CampaignWorld, lord: CampaignParty) -> bool:
	if approach_id != lord.id or not _in_range(world, lord):
		return false
	world.stop_player()
	pending_lord_id = lord.id
	world.intel.record_met(lord.id)
	return true


func greeting(world: CampaignWorld, lord: CampaignParty) -> String:
	var voice: String = "hostile" if world.is_party_hostile_to_player(lord) else _voice(lord.id)
	return _text("greetings", voice)


func option_label(key: String, values: Dictionary = {}) -> String:
	if key == "gift" and int(values.get("gold", 0)) <= 0:
		return _fill(_text("labels", key), {"gold": _value("gift_gold")})
	if key == "exchange" and int(values.get("gold", 0)) <= 0:
		return _text("labels", "exchange_unavailable")
	return _fill(_text("labels", key), values)


func rumor(world: CampaignWorld, lord_id: String) -> Dictionary:
	var check: Dictionary = _nearby_check(world, lord_id)
	if not bool(check["ok"]):
		return check
	var lord: CampaignParty = world.get_lord(lord_id)
	world.intel.record_met(lord_id)
	var report: PackedStringArray = [_text("rumors", _voice(lord_id))]
	var enemies: PackedStringArray = []
	for fid in world.diplomacy.get_enemies(lord.faction_id):
		enemies.append(String(world.registry.get_faction(fid).get("name_zh", fid)))
	report.append(_text("rumors", "peace") if enemies.is_empty() else _fill(_text("rumors", "war"), {"enemies": "、".join(enemies)}))
	var order: String = _text("orders", lord.ai_state)
	var target: CampaignSettlement = world.get_settlement(lord.target_settlement_id)
	if target != null:
		order += " · %s" % target.name_zh
	report.append(_fill(_text("rumors", "current_order"), {"order": order}))
	var fort: CampaignSettlement = world._find_nearest_faction_settlement(lord.faction_id, lord.pos)
	if fort != null:
		if world.garrison.can_estimate_exact(world, fort):
			world.intel.record_settlement_intel(world, fort)
		report.append(_fill(_text("rumors", "fort"), {"settlement": fort.name_zh, "intel": world.garrison.intel_text(world, fort)}))
	else:
		report.append(_text("rumors", "no_fort"))
	for battle in world.overworld_battles:
		if battle.pos.distance_to(lord.pos) <= float(world.rules["lord_vision_radius"]):
			report.append(_fill(_text("rumors", "nearby_battle"), {"battle": battle.label_zh}))
			break
	return {"ok": true, "text_zh": "\n".join(report)}


func gift_check(world: CampaignWorld, lord_id: String) -> Dictionary:
	var check: Dictionary = _nearby_check(world, lord_id)
	if not bool(check["ok"]):
		return check
	if world.is_party_hostile_to_player(world.get_lord(lord_id)):
		return _denied("hostile_gift")
	var price: int = _value("gift_gold")
	if get_relation(lord_id) == 100:
		return _denied("bond_max", {}, price)
	var ready_day: int = int(_gift_days.get(lord_id, -_value("gift_cooldown_days"))) + _value("gift_cooldown_days")
	var remaining: int = ready_day - world.get_current_day()
	if remaining > 0:
		return _denied("gift_cooldown", {"days": remaining}, price)
	if world.player.gold < price:
		return _denied("no_gold", {}, price)
	return {"ok": true, "reason_zh": "", "gold": price}


func give_gift(world: CampaignWorld, lord_id: String) -> Dictionary:
	var check: Dictionary = gift_check(world, lord_id)
	if not bool(check["ok"]):
		return check
	world.player.gold -= int(check["gold"])
	_gift_days[lord_id] = world.get_current_day()
	var delta: int = change_relation(lord_id, _value("gift_relation") + _trait(lord_id, "greed") * _value("gift_greed_factor"))
	var voice: String = _voice(lord_id)
	var key: String = "gift_" + voice if voice in ["honor", "greed"] else "gift"
	var response: String = _fill(_text("responses", key), {"relation": delta})
	return {"ok": true, "text_zh": response, "relation": delta}


func _is_lord_on_operation(world: CampaignWorld, lord_id: String) -> bool:
	if world.war_ai.has_mission(lord_id):
		return true
	if world.armies.is_assigned(lord_id) or not world.armies.army_for_party(lord_id).is_empty():
		return true
	if world.village_raids.has_mission(lord_id):
		return true
	for siege: Dictionary in world.sieges.active_sieges():
		if (siege.get("attacker_party_ids", []) as Array).has(lord_id):
			return true
		if String(siege.get("defend_party_id", "")) == lord_id \
			or String(siege.get("relief_candidate_id", "")) == lord_id \
			or String(siege.get("relief_party_id", "")) == lord_id:
			return true
	return false


func _lord_group_power(world: CampaignWorld, lord: CampaignParty) -> float:
	var total: float = lord.get_combat_strength(world.registry, world.hero_rules)
	var army: Dictionary = world.armies.army_for_party(lord.id)
	if army.is_empty():
		return total
	var seen: Dictionary = {lord.id: true}
	var ids: Array = [String(army.get("leader_party_id", ""))] + (army.get("member_party_ids", []) as Array)
	for pid_var in ids:
		var pid: String = String(pid_var)
		if pid.is_empty() or seen.has(pid) or pid == world.player.id:
			continue
		seen[pid] = true
		var member: CampaignParty = world.get_lord(pid)
		if member != null and member.is_active_on_map() and member.faction_id == String(army.get("faction_id", lord.faction_id)):
			total += member.get_combat_strength(world.registry, world.hero_rules)
	return total


func challenge_check(world: CampaignWorld, lord_id: String) -> Dictionary:
	var check: Dictionary = _nearby_check(world, lord_id)
	if not bool(check["ok"]):
		return check
	var lord: CampaignParty = world.get_lord(lord_id)
	if world.is_party_hostile_to_player(lord):
		return _denied("challenge_hostile")
	if _is_lord_on_operation(world, lord_id):
		return _denied("challenge_busy")
	var intercept: Dictionary = world.get_intercept_check(lord_id)
	var tip: String = String(intercept.get("reason", ""))
	if bool(intercept.get("ok", false)) and bool(intercept.get("needs_force", false)):
		tip = _fill(_text("responses", "neutral_challenge"), {"intercept": tip})
	return {"ok": bool(intercept.get("ok", false)), "reason_zh": tip}


func challenge(world: CampaignWorld, lord_id: String) -> Dictionary:
	var check: Dictionary = challenge_check(world, lord_id)
	if not bool(check["ok"]):
		return check
	var lord: CampaignParty = world.get_lord(lord_id)
	var was_neutral: bool = not world.is_party_hostile_to_player(lord)
	var own_power: float = world.player.get_combat_strength(world.registry, world.hero_rules)
	var their_power: float = _lord_group_power(world, lord)
	var cfg: Dictionary = data["rules"] as Dictionary
	var threshold: float = float(cfg["challenge_power_ratio"]) + float(_trait(lord_id, "valor")) * float(cfg["challenge_valor_factor"])
	if own_power > their_power * threshold:
		world.clear_lord_campaign_operations(lord_id)
		var away: Vector2 = world.player.pos.direction_to(lord.pos)
		if away.is_zero_approx():
			away = world.player.facing
		lord.pos = world._step_safely_from(lord.pos, away, float(cfg["challenge_disengage_distance"]))
		lord.encounter_cooldown = float(cfg["challenge_disengage_hours"])
		lord.target_pos = lord.pos
		lord.nav_path.clear()
		world._set_lord_navigation_intent(lord, "patrol")
		lord.ai_rethink_timer = 0.0
		change_relation(lord_id, _value("challenge_relation"))
		if was_neutral:
			world.kingdom_ops._on_player_attacked_party(world, lord)
		return {"ok": true, "fight": false, "text_zh": _text("responses", "challenge_yield")}
	var order: Dictionary = world.order_intercept_party(lord_id, true)
	return {"ok": bool(order.get("ok", false)), "fight": bool(order.get("engaged", false)),
		"reason_zh": String(order.get("reason", "")), "text_zh": _text("responses", "challenge_fight")}


func exchange_check(world: CampaignWorld, lord_id: String) -> Dictionary:
	var check: Dictionary = _nearby_check(world, lord_id)
	if not bool(check["ok"]):
		return check
	var faction: String = world.get_lord(lord_id).faction_id
	for i: int in range(world.diplomacy.captive_lords.size()):
		var captive: Dictionary = world.diplomacy.captive_lords[i]
		if String(captive["faction_id"]) == faction:
			var price: int = roundi(float(world.get_captive_ransom(i)) * float(data["rules"]["exchange_price_mult"]))
			return {"ok": true, "gold": price, "index": i, "captive": String(captive["name_zh"]), "reason_zh": _text("responses", "vassal_captive")}
	return _denied("no_captive")


func exchange(world: CampaignWorld, lord_id: String) -> Dictionary:
	var offer: Dictionary = exchange_check(world, lord_id)
	if not bool(offer["ok"]):
		return offer
	var captive: Dictionary = world._free_captive(int(offer["index"]), float(data["rules"]["exchange_return_hours"]))
	var amount: int = int(offer["gold"])
	world.player.gold += amount
	change_relation(lord_id, _value("exchange_relation"))
	change_relation(String(captive["party_id"]), _value("exchange_relation"))
	var response: String = _fill(_text("responses", "exchange"), {"captive": String(offer["captive"]), "gold": amount})
	world._log_event(response, "gold")
	return {"ok": true, "gold": amount, "text_zh": response}


func defection_check(world: CampaignWorld, lord_id: String) -> Dictionary:
	var lord: CampaignParty = world.get_lord(lord_id)
	if lord == null or not lord.is_active_on_map() or lord.faction_id == world.diplomacy.player_liege or not world.diplomacy.is_kingdom(lord.faction_id):
		return _denied("cannot_defect")
	if world.get_kingdom_ruler(lord.faction_id) == lord:
		return _denied("ruler")
	var required: int = _value("defection_min_relation") + _trait(lord_id, "honor") * _value("defection_honor_factor")
	if get_relation(lord_id) < required:
		return _denied("defection_relation", {"relation": required})
	return {"ok": true, "reason_zh": ""}


func to_dict() -> Dictionary:
	return {"relations": _relations.duplicate(), "gift_days": _gift_days.duplicate()}


func load_from_dict(saved: Dictionary) -> void:
	reset()
	var relations: Dictionary = saved.get("relations", {}) as Dictionary
	for id: String in relations:
		_relations[id] = clampi(int(relations[id]), -100, 100)
	var gifts: Dictionary = saved.get("gift_days", {}) as Dictionary
	for id: String in gifts:
		_gift_days[id] = int(gifts[id])


func _nearby_check(world: CampaignWorld, lord_id: String) -> Dictionary:
	var check: Dictionary = approach_check(world, lord_id)
	if bool(check["ok"]) and not _in_range(world, world.get_lord(lord_id)):
		return _denied("range")
	return check


func _in_range(world: CampaignWorld, lord: CampaignParty) -> bool:
	return world._is_directly_reachable(world.player.pos, lord.pos, float(world.rules["encounter_radius"]))


func _voice(lord_id: String) -> String:
	var loudest: String = "default"
	var best: int = 0
	for name: String in ["honor", "valor", "greed", "mercy"]:
		var score: int = _trait(lord_id, name)
		if score > best:
			best = score
			loudest = name
	return loudest


func _trait(lord_id: String, key: String) -> int:
	return int(get_personality(lord_id).get(key, 0))


func _value(key: String) -> int:
	return int(data["rules"][key])


func _text(section: String, key: String) -> String:
	var pool: Dictionary = data[section] as Dictionary
	return String(pool.get(key, pool.get("default", "")))


func _fill(phrase: String, values: Dictionary) -> String:
	for key in values:
		phrase = phrase.replace("{%s}" % String(key), str(values[key]))
	return phrase


func _denied(key: String, values: Dictionary = {}, gold: int = 0) -> Dictionary:
	return {"ok": false, "reason_zh": _fill(_text("reasons", key), values), "gold": gold}
