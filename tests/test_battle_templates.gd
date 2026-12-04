extends SceneTree

const TOWN_IDS: Array[String] = ["town_walled_plain", "town_walled_river"]
const FORT_IDS: Array[String] = [
	"castle_stone_standard", "castle_timber_standard", "castle_timber_frontier", "castle_hill",
	"town_walled_plain", "town_walled_river",
]

var _registry: DataRegistry = DataRegistry.new()
var _failures: int = 0


func _initialize() -> void:
	if not _registry.load_all():
		quit(1)
		return
	_test_selection()
	for id: String in TOWN_IDS:
		_test_town(id)
	for id: String in FORT_IDS:
		_test_ai_battle(id)
	print("Battle templates: %d failures" % _failures)
	quit(1 if _failures > 0 else 0)


func _test_selection() -> void:
	var campaign: CampaignWorld = CampaignWorld.new()
	campaign.start_new_campaign("aurelia", "战场测试", 424242)
	var counts: Dictionary = {}
	for settlement: CampaignSettlement in campaign.settlements:
		if settlement.kind == "village":
			continue
		var params: BattleSceneParams = BattleSceneParams.create_for_settlement(settlement, campaign.terrain)
		var kinds: Array = SiegeLayout.get_template(params.battle_template_id).get("settlement_kinds", []) as Array
		if not kinds.has(settlement.kind):
			_check(false, "Incorrect template kind: %s" % settlement.id)
		counts[params.battle_template_id] = int(counts.get(params.battle_template_id, 0)) + 1
	_check(counts.has("castle_hill") and counts.has("castle_timber_frontier") and counts.has("castle_stone_standard")
		and counts.has("town_walled_plain") and counts.has("town_walled_river"), "Campaign uses all five playable variants: %s" % counts)
	var town: CampaignSettlement = campaign.get_settlement("greystone_city")
	var saved: Dictionary = campaign.to_dict()
	for row: Dictionary in saved["settlements"]:
		row.erase("battle_template")
	var loaded: CampaignWorld = CampaignWorld.new()
	_check(loaded.load_from_dict(saved, _registry), "Legacy settlement save without template loads")
	var restored: CampaignSettlement = loaded.get_settlement(town.id)
	var old_params: BattleSceneParams = BattleSceneParams.create_for_settlement(restored, loaded.terrain)
	restored.prosperity *= 0.5
	var new_params: BattleSceneParams = BattleSceneParams.create_for_settlement(restored, loaded.terrain)
	_check(old_params.battle_template_id == "town_walled_river" and old_params.seed == new_params.seed
		and old_params.battle_template_id == new_params.battle_template_id
		and restored.get_garrison_total() == town.get_garrison_total(),
		"Author override, repeatable terrain and garrison survive legacy load")


func _params(id: String) -> BattleSceneParams:
	var params: BattleSceneParams = BattleSceneParams.create_siege_default(204811)
	params.battle_template_id = id
	params.has_river = id == "town_walled_river"
	return params


func _test_town(id: String) -> void:
	var params: BattleSceneParams = _params(id)
	var setup: BattleSetup = BattleSetup.create_from_params(params)
	setup.add_squad(0, "aurelia_knight", 6, Vector2(0.0, 4.0), Vector2.UP)
	var world: BattleWorld = BattleWorld.new()
	world.initialize(setup, _registry, false)
	var siege: SiegeLayout = world.siege_layout
	var gate_from: Vector2 = siege.get_gate_attack_pos()
	var cavalry: SquadSim = world.squads.back()
	var gate_column: Vector2 = Vector2(siege.gate_pos.x, siege.wall_front_z - 1.0)
	var pre: Vector2 = siege.resolve_movement(gate_from, gate_column, true)
	_check(not siege.can_capture_keep() and world.siege_engines.size() == 6 and pre != gate_column,
		"%s starts with six ladders, a sealed gate and a locked market" % id)

	var battlement: Vector2 = siege.wall_objectives[0]["center"] as Vector2
	for soldier: SoldierSim in world.all_soldiers:
		soldier.pos = Vector2(-45.0, 18.0) if soldier.team == 1 else siege.flag_pos
	world._step_siege_capture(30.0)
	_check(not siege.wall_taken and siege.capture_progress == 0.0, "%s market cannot be rushed before the wall" % id)
	for soldier: SoldierSim in world.all_soldiers:
		if soldier.team == 0:
			soldier.pos = battlement
	world._step_siege_capture(6.1)
	_check(siege.wall_taken and siege.capture_progress == 0.0, "%s wall control activates the market" % id)
	for soldier: SoldierSim in world.all_soldiers:
		if soldier.team == 0:
			soldier.pos = Vector2(0.0, 1.0) if soldier.mounted else gate_from
	world._step_siege_gate(10.0)
	_check(siege.is_gate_breached() and siege.resolve_movement(gate_from, gate_column, true) == gate_column,
		"%s melee breach opens the ground gate to cavalry" % id)
	cavalry.issue_move(siege.flag_pos, Vector2.UP)
	for _i in range(240):
		world.step(0.05)
		world.clear_visual_events()
		if siege.is_inside_courtyard(cavalry.get_centroid()):
			break
	_check(siege.is_inside_courtyard(cavalry.get_centroid()), "%s cavalry traverses the breached gate on a movement order" % id)
	for soldier: SoldierSim in world.all_soldiers:
		if soldier.team == 0:
			soldier.pos = siege.flag_pos
	world._step_siege_capture(11.0)
	world._check_battle_end()
	_check(world.battle_over and world.winner_team == 0, "%s market hold wins the battle" % id)
	var first_house: Rect2 = siege.house_blockers[0]
	var center: Vector2 = first_house.get_center()
	var from: Vector2 = Vector2(center.x, first_house.end.y + 1.0)
	_check(not first_house.has_point(siege.resolve_movement(from, center, false)), "%s houses stop infantry crossing walls" % id)
	if id == "town_walled_river":
		var river_x: float = world.terrain.river_center_x(-33.0)
		_check(world.terrain.is_in_water(river_x, -33.0) and not world.terrain.is_in_water(0.0, -33.0),
			"River variant leaves water on the perimeter and the market road dry")


func _test_ai_battle(id: String) -> void:
	var params: BattleSceneParams = _params(id)
	params.team0_ai_tier = 4
	params.team1_ai_tier = 2
	var setup: BattleSetup = BattleSetup.create_campaign_battle(_registry, params, "aurelia", [
		{"unit_id": "aurelia_sergeant", "count": 22, "is_commander": true},
		{"unit_id": "aurelia_sergeant", "count": 22},
		{"unit_id": "aurelia_sergeant", "count": 22},
		{"unit_id": "aurelia_crossbowman", "count": 12},
	], "greystone", [
		{"unit_id": "greystone_spearman", "count": 12, "is_commander": true},
		{"unit_id": "greystone_crossbowman", "count": 10},
	], false)
	var world: BattleWorld = BattleWorld.new()
	world.initialize(setup, _registry, true)
	var start: Vector2 = world.all_soldiers[0].pos
	var advanced: bool = false
	for _i in range(1600):
		world.step(0.05)
		advanced = advanced or world.all_soldiers[0].pos.distance_to(start) > 12.0
		world.clear_visual_events()
		if world.battle_over:
			break
	var town_stages: bool = not world.siege_layout.has_wall_stage() or (world.siege_layout.wall_taken
		and world.siege_layout.is_gate_breached() and world.siege_layout.capture_progress >= 1.0)
	_check(world.battle_over and advanced and town_stages, "%s AI battle: %.1fs, winner %d, wall=%s, breach=%s" % [
		id, world.elapsed_time, world.winner_team, world.siege_layout.wall_taken, world.siege_layout.is_gate_breached(),
	])


func _check(ok: bool, text: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + text)
	if not ok:
		_failures += 1
