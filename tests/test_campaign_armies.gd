extends SceneTree

var _failed: int = 0


func _initialize() -> void:
	var world: CampaignWorld = CampaignWorld.new()
	if not world.start_new_campaign("aurelia", "军团测试", 424242):
		quit(1)
		return
	var first: CampaignParty = world.get_lord("lord_aurelia_2")
	var second: CampaignParty = world.get_lord("lord_aurelia_3")
	var site: CampaignSettlement = world.get_kingdom_capital("aurelia")
	world.player.pos = site.pos
	first.pos = site.pos
	second.pos = site.pos
	var armies: CampaignArmies = world.armies
	_check(not bool(armies.rank_check(world)["ok"]), "Free companies cannot call a kingdom army")
	world.diplomacy.set_status("vassal", "aurelia", world.get_current_day())
	world.player.renown = int(world.rules["army"]["min_renown"])
	world._process_weekly_payroll()
	world._add_merit(70, "测试战功")
	var stock: int = armies.influence
	_check(stock == int(world.rules["army"]["weekly_influence"]) + 70, "Weekly payroll and war merit provide influence")
	world.lord_relations.change_relation(first.id, 99)
	world.lord_relations.change_relation(second.id, 99)
	var cost: int = int(armies.invite_check(world, first)["cost"])
	_check(bool(armies.invite(world, first.id)["ok"]) and armies.influence == stock - cost
		and armies.get_player_army(world)["leader_party_id"] == world.player.id, "A nearby trusted lord responds and costs influence")
	_check(bool(armies.invite(world, second.id)["ok"]), "The leader can add another party to the same army")
	_test_follow(world, first)
	_test_tactical_reserve(world, first, second, site.pos)
	_test_save(world, first)
	armies.influence = 0
	armies.daily_tick(world)
	_check(armies.get_player_army(world)["member_party_ids"].size() == 1, "Missing upkeep sends one lord home")
	armies.daily_tick(world)
	_check(armies.get_player_army(world).is_empty(), "Unfunded army gradually disbands")
	print("Campaign army summary: %d failed" % _failed)
	quit(0 if _failed == 0 else 1)


func _check(ok: bool, what: String) -> void:
	if ok:
		print("PASS: ", what)
	else:
		_failed += 1
		printerr("FAIL: ", what)


func _test_follow(world: CampaignWorld, first: CampaignParty) -> void:
	var old_position: Vector2 = first.pos
	world.player.pos = world.terrain.clamp_to_passable(first.pos + Vector2(8.0, 0.0))
	var gap: float = first.pos.distance_to(world.player.pos)
	_check(world.armies.step_lord(world, first, 0.5) and first.pos.distance_to(world.player.pos) < gap,
		"An appointed lord approaches its moving leader along the map")
	first.pos = old_position


func _test_tactical_reserve(world: CampaignWorld, first: CampaignParty, second: CampaignParty, site: Vector2) -> void:
	world.player.pos = site
	first.pos = site
	second.pos = site
	first.troops.clear()
	first.add_troops("aurelia_knight", 85)
	var bandit: CampaignParty = world.bandits[0]
	bandit.pos = site
	var prep: BattleSetup = world.prepare_encounter_battle(bandit.id, world.get_initial_battle_groups_for_player())
	if prep == null:
		_check(false, "Army field encounter prepares")
		return
	var ready_cap: int = int(world.rules["army"]["max_troops_per_squad"])
	var squads: int = 0
	var first_lord_deployed: int = 0
	for entry in prep.squads:
		if int(entry["team"]) != 0 or bool(entry.get("is_hero", false)):
			continue
		squads += 1
		if String(entry.get("owner_party_id", "")) == first.id:
			first_lord_deployed += int(entry["count"])
	_check(first_lord_deployed == ready_cap and squads <= world.get_max_battle_squads(),
		"Owner-tagged army detachments obey per-squad and tactical squad limits")
	var res: BattleResult = BattleResult.new()
	res.finished = true
	res.winner_team = 1
	res.squad_results.append({"team": 0, "is_allied_ai": true, "owner_party_id": first.id, "unit_id": "aurelia_knight",
		"initial": first_lord_deployed, "casualties": 12, "kills": 0})
	world.apply_battle_result(res)
	_check(first.get_total_troops() == 76 and first.get_ready_troops() == 73,
		"Only casualties in the deployed lord's own detachment affect his roster")


func _test_save(world: CampaignWorld, first: CampaignParty) -> void:
	var saved: Dictionary = JSON.parse_string(JSON.stringify(world.to_dict())) as Dictionary
	var loaded: CampaignWorld = CampaignWorld.new()
	_check(loaded.load_from_dict(saved, world.registry) and loaded.armies.is_assigned(first.id)
		and loaded.armies.influence == world.armies.influence, "Army composition and influence survive a save round-trip")
	saved["schema_version"] = 9
	saved.erase("armies")
	_check(loaded.load_from_dict(saved, world.registry) and loaded.armies.get_player_army(loaded).is_empty()
		and loaded.armies.influence == 0, "Old campaign loads without invented troops or influence")
