extends SceneTree

var _failed: int = 0


func _initialize() -> void:
	_test_camp_and_save()
	_test_assault()
	_test_automatic_assault()
	_test_relief()
	_test_player_army_save_and_attrition()
	_test_depleted_siege_participants()
	_test_cancelled_relief()
	print("Campaign siege summary: %d failed" % _failed)
	quit(0 if _failed == 0 else 1)


func _check(ok: bool, label: String) -> void:
	if ok:
		print("PASS: ", label)
	else:
		_failed += 1
		printerr("FAIL: ", label)


func _world() -> CampaignWorld:
	var world: CampaignWorld = CampaignWorld.new()
	world.start_new_campaign("aurelia", "围城测试", 424242)
	world.player.add_troops("aurelia_levy", 95)
	world.diplomacy.set_status("vassal", "aurelia", world.get_current_day())
	world.player.pos = world.get_kingdom_capital("frostmarch").pos
	world.bandits.clear()
	return world


func _begin_war(world: CampaignWorld) -> void:
	world.diplomacy.declare_war("aurelia", "frostmarch", world.get_current_day(), "测试战争")


func _test_camp_and_save() -> void:
	var world: CampaignWorld = _world()
	var target: CampaignSettlement = world.get_kingdom_capital("frostmarch")
	_check(not bool(world.sieges.start(world, target.id).get("ok", false)), "Peacetime siege is refused")
	_begin_war(world)
	for s: CampaignSettlement in world.settlements:
		if s.kind != "village" and s.faction_id in ["crownlands", "whitegull"]:
			world.player.pos = s.pos
			_check(not bool(world.sieges.start_check(world, s.id).get("ok", false)),
				"Non-kingdom fort is protected: %s" % s.id)
	world.lords.clear()
	world.player.pos = target.pos
	world.pending_settlement_id = target.id
	var launched: Dictionary = world.sieges.start(world, target.id)
	if not bool(launched.get("ok", false)):
		_check(false, "Wartime siege starts from an open settlement: %s" % str(launched))
		return
	var id: String = String(launched["siege_id"])
	world.step(0.1)
	var camp: Dictionary = world.sieges.get_by_id(id)
	_check(camp.get("state") == "camp" and float(camp.get("prep_progress", 0.0)) > 0.0,
		"The camp advances game time and preparation without movement")
	_check(world.prepare_siege_assault(id) == null, "The attack is unavailable before preparation completes")
	var garrison_before: int = target.get_garrison_total()
	world._process_daily_tick(world.get_current_day())
	_check(target.get_garrison_total() < garrison_before, "A besieged garrison loses troops and receives no daily recruits")
	var save: Dictionary = JSON.parse_string(JSON.stringify(world.to_dict())) as Dictionary
	var loaded: CampaignWorld = CampaignWorld.new()
	_check(loaded.load_from_dict(save, world.registry), "Current siege save loads")
	var restored: Dictionary = loaded.sieges.get_by_id(id)
	_check(restored.get("settlement_id") == target.id and restored.get("state") == "camp"
		and is_equal_approx(float(restored.get("prep_progress", 0.0)), float(camp.get("prep_progress", 0.0))),
		"Camp state and preparation round-trip through JSON")
	var legacy: Dictionary = save.duplicate(true)
	legacy["schema_version"] = 5
	legacy.erase("sieges")
	_check(loaded.load_from_dict(legacy, world.registry) and loaded.sieges.get_player_siege(loaded).is_empty()
		and loaded.player.get_total_troops() == world.player.get_total_troops(),
		"Pre-siege save preserves the party and starts without an active siege")
	world.player.pos = target.pos + Vector2(8.0, 0.0)
	world.step(0.1)
	_check(world.sieges.get_player_siege(world).is_empty(), "Leaving the camp radius lifts the siege")


func _test_assault() -> void:
	var world: CampaignWorld = _world()
	_begin_war(world)
	var target: CampaignSettlement = world.get_kingdom_capital("frostmarch")
	var stationed: CampaignParty = _active_lord(world, target.faction_id)
	if stationed == null:
		_check(false, "Assault fixture includes a defender to station in the fort")
		return
	world.lords = [stationed]
	stationed.pos = target.pos
	stationed.target_settlement_id = target.id
	stationed.rest_timer_hours = 12.0
	stationed.ai_state = "rest"
	var cap: int = int(SiegeLayout.get_template(target.battle_template)["max_defenders"])
	var opener: Dictionary = world.sieges.start(world, target.id)
	if not bool(opener.get("ok", false)):
		_check(false, "Assault fixture siege starts: %s" % str(opener))
		return
	var siege_id: String = String(opener["siege_id"])
	target.garrison_troops = [
		{"unit_id": "frostmarch_recruit", "count": cap + 21, "wounded": 7, "xp": 0},
		{"unit_id": "frostmarch_longbowman", "count": 14, "wounded": 0, "xp": 0},
	]
	var camp: Dictionary = world.sieges.get_by_id(siege_id)
	_ready(world, camp)
	var setup: BattleSetup = world.prepare_siege_assault(siege_id)
	if setup == null:
		_check(false, "Ready camp builds an assault")
		return
	var defended: int = 0
	var sources: Dictionary = {}
	for spec: Dictionary in setup.squads:
		if int(spec["team"]) == 1:
			defended += int(spec["count"])
			sources[spec.get("owner_party_id", "")] = true
	_check(setup.scene_params.is_siege() and defended == cap and sources.size() == 2
		and sources.has(target.id) and sources.has(stationed.id),
		"The garrison and stationed lord share the tactical defense cap")
	var before: int = target.get_garrison_total()
	var defeat: BattleResult = _result(1, target.id, 5)
	world.apply_battle_result(defeat)
	_check(target.get_garrison_total() == before - 5 and target.faction_id == "frostmarch"
		and camp.get("state") == "camp", "Defeat deducts actual casualties, preserves reserves, and requires re-preparation")
	_ready(world, camp)
	var second_setup: BattleSetup = world.prepare_siege_assault(siege_id)
	_check(second_setup != null, "A recovered camp can launch a second assault")
	if second_setup == null:
		return
	GameSession.enter_campaign_battle(world, second_setup, target.name_zh, "围城", world.player.pos, 40.0, 0.0, 0.0, siege_id)
	GameSession.complete_campaign_battle(_result(0, target.id, 12))
	var payload: Dictionary = GameSession.consume_battle_return()
	_check(payload.get("siege_id") == siege_id, "Tactical return preserves the siege ID")
	world.apply_battle_result(payload.get("result") as BattleResult)
	_check(target.faction_id == "aurelia" and world.sieges.get_player_siege(world).is_empty(),
		"A tactical victory transfers the fort and ends the siege")
	GameSession.clear_all()


func _ready(world: CampaignWorld, camp: Dictionary) -> void:
	camp["prep_progress"] = float(camp["prep_hours_required"]) - 0.0001
	world.time_paused = false
	world.step(0.1)
	_check(camp.get("state") == "assault_ready", "Prepared camp makes the assault available")


func _test_automatic_assault() -> void:
	var world: CampaignWorld = _world()
	_begin_war(world)
	world.lords.clear()
	var target: CampaignSettlement = world.get_kingdom_capital("frostmarch")
	target.garrison_troops = [{"unit_id": "frostmarch_recruit", "count": 2, "wounded": 0, "xp": 0}]
	var opener: Dictionary = world.sieges.start(world, target.id)
	if not bool(opener.get("ok", false)):
		_check(false, "Automatic assault fixture starts: %s" % str(opener))
		return
	var id: String = String(opener["siege_id"])
	_ready(world, world.sieges.get_by_id(id))
	var debrief: Dictionary = world.resolve_auto_siege(id)
	_check(bool(debrief.get("victory", false)) and target.faction_id == "aurelia",
		"Automatic assault follows the same siege result and transfer path")


func _result(winner: int, defender_id: String, casualties: int = 0) -> BattleResult:
	var result: BattleResult = BattleResult.new()
	result.finished = true
	result.winner_team = winner
	if casualties > 0:
		result.squad_results.append({
			"team": 1, "owner_party_id": defender_id, "unit_id": "frostmarch_recruit",
			"initial": 15, "casualties": casualties,
		})
	return result


func _test_relief() -> void:
	var world: CampaignWorld = _world()
	_begin_war(world)
	var target: CampaignSettlement = world.get_kingdom_capital("frostmarch")
	var helper: CampaignParty = _active_lord(world, target.faction_id)
	if helper == null:
		_check(false, "Relief fixture includes an active lord")
		return
	world.lords = [helper]
	var result: Dictionary = world.sieges.start(world, target.id)
	if not bool(result.get("ok", false)):
		_check(false, "Relief fixture siege starts: %s" % str(result))
		return
	helper.pos = target.pos + Vector2(1.0, 0.0)
	world.step(0.1)
	_check(world.pending_encounter_bandit_id == helper.id, "A nearby defender cuts off the camp with a field encounter")
	if world.pending_encounter_bandit_id != helper.id:
		return
	var setup: BattleSetup = world.prepare_encounter_battle(helper.id, world.get_initial_battle_groups_for_player())
	_check(setup != null and not setup.scene_params.is_siege(), "Relief uses the existing field battle setup")
	world.apply_battle_result(_result(1, helper.id))
	_check(world.sieges.get_player_siege(world).is_empty(), "Losing the relief battle lifts the siege")


func _test_player_army_save_and_attrition() -> void:
	var world: CampaignWorld = _world()
	_begin_war(world)
	var fort: CampaignSettlement = world.get_kingdom_capital("frostmarch")
	var ally: CampaignParty = _active_lord(world, "aurelia")
	world.player.renown = int(world.rules["army"]["min_renown"])
	world.armies.influence = 100
	ally.pos = fort.pos
	ally.rest_timer_hours = 0.0
	world.lord_relations.change_relation(ally.id, 100)
	var invite: Dictionary = world.armies.invite(world, ally.id)
	var camp: Dictionary = world.sieges.start(world, fort.id)
	if not bool(invite["ok"]) or not bool(camp["ok"]):
		_check(false, "Player army and siege fixtures start")
		return
	var id: String = String(camp["siege_id"])
	var saved: Dictionary = JSON.parse_string(JSON.stringify(world.to_dict())) as Dictionary
	var record: Dictionary = saved["sieges"]["records"][id]
	record.erase("relief_party_id")
	record["attacker_party_ids"].append("missing_lord")
	var player_army: Dictionary = saved["armies"]["armies"]["army_player"]
	player_army["member_party_ids"].append("missing_lord")
	player_army["member_party_ids"].append(ally.id)
	player_army["siege_id"] = "siege_missing"
	var loaded: CampaignWorld = CampaignWorld.new()
	if not loaded.load_from_dict(saved, world.registry):
		_check(false, "Player army and siege load")
		return
	var restored: Dictionary = loaded.sieges.get_by_id(id)
	_check((restored["attacker_party_ids"] as Array).size() == 2
		and loaded.armies.get_player_army(loaded)["member_party_ids"].size() == 1
		and not loaded.armies.get_player_army(loaded).has("siege_id")
		and not loaded.war_ai.has_mission(ally.id) and not loaded.war_ai.has_mission(loaded.player.id),
		"Loading a player-led siege cleans missing/duplicate IDs and leaves the army under player control")
	loaded.armies.dismiss_member(loaded, ally.id)
	_check(not restored["attacker_party_ids"].has(ally.id) and not loaded.war_ai.has_mission(ally.id),
		"Dismissing a siege escort releases its campaign assignment immediately")
	var defending: CampaignSettlement = loaded.get_settlement(fort.id)
	var size: int = defending.get_garrison_total()
	loaded.player.troops.clear()
	loaded.player.add_troops("aurelia_levy", 1)
	loaded.sieges.daily_tick(loaded)
	_check(loaded.sieges.get_player_siege(loaded).is_empty() and defending.get_garrison_total() == size,
		"A siege below minimum strength lifts before inflicting daily attrition")
	saved["diplomacy"]["wars"].clear()
	_check(loaded.load_from_dict(saved, world.registry) and loaded.sieges.get_player_siege(loaded).is_empty()
		and not loaded.war_ai.has_mission(ally.id), "A save may not restore a siege between kingdoms at peace")


func _test_depleted_siege_participants() -> void:
	var world: CampaignWorld = _world()
	_begin_war(world)
	var fort: CampaignSettlement = world.get_kingdom_capital("frostmarch")
	var ally: CampaignParty = _active_lord(world, "aurelia")
	var enemy: CampaignParty = _active_lord(world, "frostmarch")
	for lord: CampaignParty in [ally, enemy]:
		lord.pos = fort.pos
		lord.troops.clear()
		lord.rest_timer_hours = 0.0
	ally.add_troops("aurelia_levy", 3)
	enemy.add_troops("frostmarch_recruit", 3)
	enemy.target_settlement_id = fort.id
	enemy.ai_state = "defend"
	var opened: Dictionary = world.sieges.start(world, fort.id)
	if not bool(opened["ok"]):
		_check(false, "Assault casualties fixture starts")
		return
	var id: String = String(opened["siege_id"])
	var camp: Dictionary = world.sieges.get_by_id(id)
	camp["attacker_party_ids"].append(ally.id)
	camp["state"] = "assaulting"
	world.active_battle_context = {"mode": "encounter", "siege_id": id, "bandit_id": "", "bandit_name_zh": fort.name_zh}
	var result: BattleResult = _result(1, enemy.id, 3)
	result.squad_results.append({"team": 0, "owner_party_id": ally.id, "is_allied_ai": true,
		"unit_id": "aurelia_levy", "initial": 3, "casualties": 3})
	var debrief: Dictionary = world.apply_battle_result(result)
	_check(int(debrief.get("ally_casualties", 0)) == 3 and not ally.is_active_on_map() and not enemy.is_active_on_map()
		and ally.respawn_timer_hours > 0.0 and enemy.respawn_timer_hours > 0.0,
		"Assault records three allied casualties and sends both exhausted lords through the defeat pipeline")


func _test_cancelled_relief() -> void:
	var world: CampaignWorld = _world()
	_begin_war(world)
	var fort: CampaignSettlement = world.get_kingdom_capital("frostmarch")
	var attacker: CampaignParty = _active_lord(world, "aurelia")
	var defender: CampaignParty = _active_lord(world, "frostmarch")
	attacker.pos = fort.pos
	defender.pos = fort.pos
	var siege: Dictionary = world.sieges.start_ai_march(world, fort.id, [attacker.id])
	if siege.is_empty() or not world.sieges.try_start_ai_relief(world, siege, defender, attacker):
		_check(false, "Cancelled relief fixture starts")
		return
	var battle_id: String = String(siege["relief_battle_id"])
	var attack_renown: int = attacker.renown
	var defense_renown: int = defender.renown
	var saved: Dictionary = JSON.parse_string(JSON.stringify(world.to_dict())) as Dictionary
	saved["diplomacy"]["wars"].clear()
	var restored: CampaignWorld = CampaignWorld.new()
	_check(restored.load_from_dict(saved, world.registry) and restored.sieges.get_for_settlement(fort.id).is_empty()
		and restored.get_overworld_battle(battle_id) == null and not restored.war_ai.has_mission(attacker.id)
		and restored.get_lord(attacker.id).renown == attack_renown and restored.get_lord(defender.id).renown == defense_renown,
		"Loading a stale peacetime siege cancels relief without granting renown")
	var terms: Dictionary = world.diplomacy.make_peace("aurelia", "frostmarch", world.get_current_day())
	world.announce_peace("aurelia", "frostmarch", terms)
	_check(world.get_overworld_battle(battle_id) == null and attacker.active_battle_id.is_empty() and defender.active_battle_id.is_empty()
		and attacker.renown == attack_renown and defender.renown == defense_renown and not world.war_ai.has_mission(attacker.id),
		"Stopping an active relief battle clears references without treating either side as the winner")
	# Renouncing vassalage immediately invalidates an assault-ready player siege camp
	var w2: CampaignWorld = _world()
	_begin_war(w2)
	var f2: CampaignSettlement = w2.get_kingdom_capital("frostmarch")
	w2.player.pos = f2.pos
	var s2: Dictionary = w2.sieges.start(w2, f2.id)
	var s2_id: String = String(s2.get("siege_id", ""))
	if not s2_id.is_empty():
		var rec2: Dictionary = w2.sieges.get_by_id(s2_id)
		rec2["state"] = "assault_ready"
		w2.renounce_vassal()
		_check(w2.sieges.get_player_siege(w2).is_empty() and w2.sieges.prepare_assault(w2, s2_id, w2.get_initial_battle_groups_for_player(), [], "", false) == null,
			"Renouncing vassalage immediately lifts the player's siege camp and blocks assault")


func _active_lord(world: CampaignWorld, faction_id: String) -> CampaignParty:
	for lord: CampaignParty in world.lords:
		if lord.faction_id == faction_id and lord.is_active_on_map():
			return lord
	return null
