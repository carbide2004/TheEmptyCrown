extends SceneTree

const TEMPLATES: Array[String] = ["village_farm", "village_forest_edge"]
var _registry: DataRegistry = DataRegistry.new()
var _failures: int = 0


func _initialize() -> void:
	if not _registry.load_all():
		quit(1)
		return
	_test_real_raid_and_legacy_save()
	for id: String in TEMPLATES:
		_test_village(id)
	print("Village battles: %d failures" % _failures)
	quit(int(_failures > 0))


func _test_real_raid_and_legacy_save() -> void:
	var campaign: CampaignWorld = CampaignWorld.new()
	campaign.start_new_campaign("aurelia", "测试村战", 424242)
	campaign.diplomacy.set_status("vassal", "aurelia", campaign.get_current_day())
	campaign.diplomacy.declare_war("aurelia", "greystone", campaign.get_current_day(), "验证劫掠")
	var examples: Dictionary = {}
	for settlement: CampaignSettlement in campaign.settlements:
		if settlement.kind == "village":
			examples[settlement.battle_template] = true
	_check(examples.size() == 2 and examples.has("village_farm") and examples.has("village_forest_edge"), "Campaign selects both village maps")
	var village: CampaignSettlement = campaign.get_settlement("greystone_vil_1")
	campaign.player.pos = village.pos
	var raid: Dictionary = campaign.start_village_raid(village.id)
	_check(bool(raid.get("ok", false)), "Enemy village raises existing militia")
	var setup: BattleSetup = campaign.prepare_encounter_battle(String(raid.get("party_id", "")), campaign.get_initial_battle_groups_for_player())
	_check(setup != null and setup.scene_params.is_village() and setup.scene_params.battle_template_id == village.battle_template,
		"Raid uses village tactical setup through existing battle grouping")
	var saved: Dictionary = campaign.to_dict()
	for row: Dictionary in saved["settlements"]:
		row.erase("battle_template")
	var loaded: CampaignWorld = CampaignWorld.new()
	_check(loaded.load_from_dict(saved, _registry) and loaded.get_settlement(village.id).battle_template == village.battle_template,
		"Old campaign saves choose the same village layout")


func _test_village(id: String) -> void:
	var params: BattleSceneParams = BattleSceneParams.create_field_default(204811)
	params.battle_mode = "village"
	params.battle_template_id = id
	params.village_attacker_team = 1
	var setup: BattleSetup = _setup(params)
	_check(float(setup.squads[0]["start_pos"].y) < 0.0 and float(setup.squads.back()["start_pos"].y) > 0.0,
		"%s swaps attacker lanes when player defends" % id)
	var world: BattleWorld = BattleWorld.new()
	world.initialize(setup, _registry, false)
	var village: VillageLayout = world.village_layout
	var obstacle: VillageLayout.Barricade = village.barricades[0]
	var pos: Vector2 = obstacle.bounds.get_center()
	var from: Vector2 = Vector2(pos.x, obstacle.bounds.end.y + 0.9)
	var to: Vector2 = Vector2(pos.x, obstacle.bounds.position.y - 3.0)
	_check(village.resolve_movement(from, pos) != pos and village.waypoint(from, to, false).x != from.x,
		"%s barricade blocks soldiers or can be bypassed" % id)
	for soldier: SoldierSim in world.all_soldiers:
		soldier.pos = from if soldier.team == 1 else Vector2(36.0, -32.0)
	village.step(5.0, world.all_soldiers)
	_check(obstacle.destroyed and village.resolve_movement(from, pos) == pos, "%s infantry opens the road" % id)
	var house: Rect2 = village.houses[0]["bounds"] as Rect2
	_check(not house.has_point(village.resolve_movement(house.position - Vector2.ONE, house.get_center())),
		"%s buildings block movement" % id)
	for soldier: SoldierSim in world.all_soldiers:
		if soldier.team == 1:
			soldier.pos = village.goal
	village.step(village.hold_seconds - 0.1, world.all_soldiers)
	world._check_battle_end()
	_check(not world.battle_over, "%s must hold the objective for the full duration" % id)
	village.step(0.2, world.all_soldiers)
	world._check_battle_end()
	_check(world.battle_over and world.winner_team == 1 and world.get_team_fighting_count(0) > 0,
		"%s hold makes team 1 win without routing the defenders" % id)

	params.village_attacker_team = 0
	params.team0_ai_tier = 3
	params.team1_ai_tier = 3
	world.initialize(_setup(params), _registry, true)
	var start: Vector2 = world.squads[0].get_centroid()
	for _tick in range(1500):
		world.step(0.05)
		world.clear_visual_events()
		if world.battle_over:
			break
	_check(world.battle_over and world.squads[0].get_centroid().distance_to(start) > 12.0,
		"%s campaign-sized AI match ends in %.1f s" % [id, world.elapsed_time])


func _setup(params: BattleSceneParams) -> BattleSetup:
	return BattleSetup.create_campaign_battle(_registry, params, "aurelia", [
		{"unit_id": "aurelia_footman", "count": 24, "is_commander": true},
		{"unit_id": "aurelia_crossbowman", "count": 12},
	], "greystone", [
		{"unit_id": "greystone_tribesman", "count": 15, "is_commander": true},
		{"unit_id": "greystone_crossbowman", "count": 10},
	])


func _check(ok: bool, text: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + text)
	if not ok:
		_failures += 1
