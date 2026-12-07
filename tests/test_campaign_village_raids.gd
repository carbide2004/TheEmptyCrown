extends SceneTree

const RAIDERS: String = "greystone"
const DEFENDERS: String = "aurelia"
var _failures: int = 0
var _world: CampaignWorld
var _village: CampaignSettlement
var _raider: CampaignParty


func _initialize() -> void:
	_fixture()
	_test_timing_and_save()
	_fixture()
	_test_player_defense(true)
	_fixture()
	_test_player_defense(false)
	_fixture()
	_test_interrupted_raid()
	_fixture()
	_test_peace_and_capture_cancel_raids()
	print("Campaign village raids: %d failures" % _failures)
	quit(int(_failures > 0))


func _fixture() -> void:
	_world = CampaignWorld.new()
	_world.start_new_campaign(DEFENDERS, "守村战略测试", 424242)
	_world.bandits.clear()
	_world.caravans.clear()
	_world.diplomacy.set_status("vassal", DEFENDERS, _world.get_current_day())
	_village = _world.get_settlement("aurelia_vil_1")
	for lord: CampaignParty in _world.lords:
		if lord.faction_id == RAIDERS and lord.is_active_on_map():
			_raider = lord
			break
	_world.lords = [_raider]
	_raider.pos = _village.pos
	_raider.troops.clear()
	_raider.add_troops("greystone_sergeant", maxi(48, _raider.target_troop_count))
	_raider.rest_timer_hours = 0.0
	_world.player.pos = _world.get_settlement("caelis_capital").pos
	_world.diplomacy.declare_war(RAIDERS, DEFENDERS, 1, "验证村庄劫掠")
	_world.diplomacy.borders[CampaignDiplomacy.pair_key(RAIDERS, DEFENDERS)] = 1


func _start() -> void:
	_world.campaign_hours += float(_world.rules["village_raids"]["min_war_days"] + 1) * 24.0
	_world.village_raids.daily_tick(_world)
	_world.village_raids.step_lord(_world, _raider, 0.1)


func _test_timing_and_save() -> void:
	_world.village_raids.daily_tick(_world)
	_check(_world.village_raids.village_for_lord(_world, _raider.id) == null, "Fresh wars do not immediately dispatch raids")
	_start()
	_check(_world.village_raids.is_under_raid(_village.id) and not _world.is_settlement_raided(_village),
		"An idle enemy starts a timed raid without instantly burning the village")
	_world.player.pos = _village.pos
	_world.village_raids.offer_nearby(_world)
	_check(_world.pending_encounter_bandit_id == _raider.id, "Nearby liege forces receive a defense choice")
	var save: Dictionary = JSON.parse_string(JSON.stringify(_world.to_dict())) as Dictionary
	var loaded: CampaignWorld = CampaignWorld.new()
	_check(loaded.load_from_dict(save, _world.registry) and loaded.pending_encounter_bandit_id == _raider.id,
		"Saved active raid restores the pending defense offer")
	var old: Dictionary = save.duplicate(true)
	old.erase("village_raids")
	_check(loaded.load_from_dict(old, _world.registry) and not loaded.village_raids.is_under_raid(_village.id),
		"Old save opens without phantom raids")
	var ignored: Dictionary = _world.attempt_retreat_from_encounter(_raider.id)
	_world.village_raids.offer_nearby(_world)
	_check(bool(ignored.get("ok", false)) and _world.pending_encounter_bandit_id.is_empty() and _world.village_raids.is_under_raid(_village.id),
		"Declining does not immediately burn the village or reopen the prompt")
	_world.campaign_hours += float(_world.rules["village_raids"]["raid_hours"]) + 0.1
	_world.village_raids.step_lord(_world, _raider, 0.1)
	_check(_world.is_settlement_raided(_village) and _village.recruits_available == 0 and _raider.ai_state == "patrol",
		"An ignored successful raid applies shared village losses and releases the raider")


func _test_player_defense(player_won: bool) -> void:
	_start()
	_world.player.pos = _village.pos
	_world.village_raids.offer_nearby(_world)
	var setup: BattleSetup = _world.prepare_encounter_battle(_raider.id, [])
	if setup == null:
		_check(false, "Defense starts through existing encounter grouping")
		return
	var militia: bool = false
	for spec: Dictionary in setup.squads:
		if int(spec["team"]) == 0 and bool(spec["is_allied_ai"]) and spec["owner_party_id"] == _village.id:
			militia = true
	_check(setup.scene_params.is_village() and setup.scene_params.village_attacker_team == 1 and militia,
		"Player and militia share the defending side of the real village setup")
	var result: BattleResult = BattleResult.new()
	result.finished = true
	result.winner_team = 0 if player_won else 1
	_world.apply_battle_result(result)
	_check(not _world.village_raids.is_under_raid(_village.id) and _world.is_settlement_raided(_village) != player_won,
		"Defense %s resolves the raid and updates the village" % ("victory" if player_won else "defeat"))


func _test_interrupted_raid() -> void:
	_start()
	_world.player.pos = _village.pos
	_world.village_raids.offer_nearby(_world)
	_world.player.add_troops("aurelia_knight", 300)
	var response: Dictionary = _world.lord_relations.challenge(_world, _raider.id)
	_check(not bool(response["ok"]) and _world.village_raids.has_mission(_raider.id)
		and _world.pending_encounter_bandit_id == _raider.id,
		"Hostile raider on active raid refuses passage challenge and keeps the raid active")
	_world.clear_lord_campaign_operations(_raider.id)
	_check(not _world.village_raids.has_mission(_raider.id) and _world.pending_encounter_bandit_id.is_empty(),
		"Clearing campaign operations cancels the raid and its pending encounter")
	_world.campaign_hours += float(_world.rules["village_raids"]["raid_hours"]) + 1.0
	_world.village_raids.step_lord(_world, _raider, 0.1)
	_check(not _world.is_settlement_raided(_village), "A repelled raider cannot burn the village from a distance")


func _test_peace_and_capture_cancel_raids() -> void:
	_start()
	_world.player.pos = _village.pos
	_world.village_raids.offer_nearby(_world)
	var terms: Dictionary = _world.diplomacy.make_peace(RAIDERS, DEFENDERS, _world.get_current_day())
	_world.announce_peace(RAIDERS, DEFENDERS, terms)
	_check(not _world.village_raids.has_mission(_raider.id) and _world.pending_encounter_bandit_id.is_empty(),
		"A truce immediately removes both the raid and its defense encounter")

	_fixture()
	_start()
	_world.player.pos = _village.pos
	_world.village_raids.offer_nearby(_world)
	var parent: CampaignSettlement = _world.get_settlement(_village.bound_to)
	_world.diplomacy.declare_war(RAIDERS, "frostmarch", _world.get_current_day(), "另有交战")
	var capture: Dictionary = _world.transfer_settlement(parent.id, "frostmarch")
	_check(bool(capture["ok"]) and _village.faction_id == "frostmarch" and not _world.village_raids.has_mission(_raider.id)
		and _world.pending_encounter_bandit_id.is_empty(), "A border raid expires when its village changes hands, even if both owners are enemies")


func _check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		_failures += 1
