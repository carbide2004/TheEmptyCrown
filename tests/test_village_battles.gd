extends SceneTree

const TEMPLATES: Array[String] = ["village_farm", "village_forest_edge"]
var _registry: DataRegistry = DataRegistry.new()
var _failures: int = 0


func _initialize() -> void:
	if not _registry.load_all():
		quit(1)
		return
	_test_real_raid_and_legacy_save()
	_test_prop_material()
	for id: String in TEMPLATES:
		_test_village(id)
		_test_retreat_paths(id)
	_test_ranged_roles()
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


func _test_prop_material() -> void:
	var view: VillageBattleView = VillageBattleView.new()
	view._terrain = TerrainHeightField.new()
	view._sprite(null, Vector2.ZERO, 4.0)
	_check(view.get_child_count() == 0, "Village skips a missing prop texture")
	var texture: ImageTexture = ImageTexture.create_from_image(Image.create_empty(2, 2, false, Image.FORMAT_RGBA8))
	view._sprite(texture, Vector2.ZERO, 4.0)
	view._sprite(texture, Vector2.ONE, 4.0)
	var first: Sprite3D = view.get_child(0) as Sprite3D
	var second: Sprite3D = view.get_child(1) as Sprite3D
	_check(first.billboard == BaseMaterial3D.BILLBOARD_DISABLED and first.material_override is ShaderMaterial
		and first.material_override == second.material_override, "Village paper props use shared shader billboards")
	view.free()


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


func _test_retreat_paths(id: String) -> void:
	var params: BattleSceneParams = BattleSceneParams.create_field_default(204811)
	params.battle_mode = "village"
	params.battle_template_id = id
	for attacker in range(2):
		params.village_attacker_team = attacker
		var world: BattleWorld = BattleWorld.new()
		world.initialize(_setup(params), _registry, false)
		var village: VillageLayout = world.village_layout
		var obstacles: Array[Rect2] = [
			village.houses[0]["bounds"] as Rect2, village.fences[0], village.barricades[0].bounds,
		]
		for team in range(2):
			var squad: SquadSim = world.squads[0 if team == 0 else 2]
			var soldier: SoldierSim = squad.soldiers[0]
			var direction: float = 1.0 if team == attacker else -1.0
			for rect: Rect2 in obstacles:
				soldier.pos = Vector2(rect.get_center().x, rect.get_center().y - direction * (rect.size.y * 0.5 + 2.0))
				soldier.vel = Vector2.ZERO
				soldier.stamina = 100.0
				soldier.exited_map = false
				for _tick in range(1000):
					world._step_routing_soldier(soldier, squad, 0.05, 4.0, 1.0, false, 0.0, 0.0)
					if soldier.exited_map:
						break
				_check(soldier.exited_map and soldier.pos.y * direction >= TerrainHeightField.HALF_SIZE - 1.5,
					"%s team %d (attacker %d) retreats around %s to its own edge: %s" %
					[id, team, attacker, rect, soldier.pos])
		_check(not village.barricades[0].destroyed, "%s routing units leave barricades intact" % id)


func _test_ranged_roles() -> void:
	var params: BattleSceneParams = BattleSceneParams.create_field_default(204811)
	params.battle_mode = "village"
	params.battle_template_id = "village_farm"
	var setup: BattleSetup = BattleSetup.new()
	setup.scene_params = params
	setup.add_squad(0, "aurelia_crossbowman", 3, Vector2(-4.0, 6.0), Vector2.UP)
	setup.add_squad(0, "ashland_horse_archer", 3, Vector2(5.0, 4.0), Vector2.UP)
	setup.add_squad(1, "aurelia_footman", 3, Vector2.ZERO, Vector2.DOWN)
	var world: BattleWorld = BattleWorld.new()
	world.initialize(setup, _registry, false)
	var ai: BattleAI = BattleAI.new(0, 3, _registry)
	ai._update_village(world.village_layout, AITacticalIntel.build(world, 0, false))
	var crossbows: SquadSim = world.squads[0]
	var horse_archers: SquadSim = world.squads[1]
	var enemy: SquadSim = world.squads[2]
	_check(crossbows.order == SquadSim.Order.ATTACK_SQUAD and crossbows.focus_target_squad_id == enemy.id,
		"Village attacking crossbows are ordered to fire without charging")
	_check(horse_archers.order == SquadSim.Order.ATTACK_SQUAD and horse_archers.target_squad_id == enemy.id,
		"Village horse archers skirmish while carrying ammo")
	for soldier: SoldierSim in horse_archers.soldiers:
		soldier.ammo = 0
	ai._update_village(world.village_layout, AITacticalIntel.build(world, 0, false))
	_check(horse_archers.order == SquadSim.Order.CHARGE, "Village horse archers can charge after using their ammo")


func _check(ok: bool, text: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + text)
	if not ok:
		_failures += 1
