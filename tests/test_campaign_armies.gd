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
	_test_enemy_army()
	_test_joined_army(0)
	_test_joined_army(1)
	_test_leave_fealty()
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
	var ready_cap: int = int(world.rules["army"]["max_troops_per_squad"])
	var initial_troops: int = ready_cap + 30
	first.troops.clear()
	first.add_troops("aurelia_knight", initial_troops)
	var bandit: CampaignParty = world.bandits[0]
	bandit.pos = site
	var prep: BattleSetup = world.prepare_encounter_battle(bandit.id, world.get_initial_battle_groups_for_player())
	if prep == null:
		_check(false, "Army field encounter prepares")
		return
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
	_check(first.get_total_troops() == initial_troops - 9 and first.get_ready_troops() == initial_troops - 12,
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

func _field_result(setup: BattleSetup, winner: int, wipe_enemies: bool) -> BattleResult:
	var result: BattleResult = BattleResult.new()
	result.finished = true
	result.winner_team = winner
	for entry: Dictionary in setup.squads:
		var team: int = int(entry["team"])
		var count: int = int(entry["count"])
		result.squad_results.append({
			"team": team, "unit_id": String(entry["unit_id"]), "initial": count,
			"casualties": count if team == 1 and wipe_enemies else 0,
			"hero_id": String(entry.get("hero_id", "")), "owner_party_id": String(entry.get("owner_party_id", "")),
			"is_allied_ai": bool(entry.get("is_allied_ai", false)),
		})
	return result


func _test_enemy_army() -> void:
	var world: CampaignWorld = CampaignWorld.new()
	world.start_new_campaign("aurelia", "军团结算测试", 1234)
	world.diplomacy.set_status("vassal", "aurelia", world.get_current_day())
	world.diplomacy.declare_war("aurelia", "frostmarch", world.get_current_day())
	var leader: CampaignParty = world.get_lord("lord_frostmarch_1")
	var escort: CampaignParty = world.get_lord("lord_frostmarch_2")
	world.armies.create_ai_army(world, [leader.id, escort.id], "test_army")
	leader.pos = world.player.pos
	escort.pos = world.player.pos
	for lord: CampaignParty in [leader, escort]:
		lord.troops.clear()
		lord.get_primary_lord_hero().hp_ratio = 0.0
	var gold: int = world.player.gold
	var renown: int = world.player.renown
	var morale: float = world.player.morale
	var blocked: Dictionary = world.resolve_auto_battle(leader.id, world.get_initial_battle_groups_for_player())
	_check(blocked.is_empty() and world.active_battle_context.is_empty() and world.player.gold == gold
		and world.player.renown == renown and world.player.morale == morale, "An empty enemy army cannot start or reward a battle")
	for lord: CampaignParty in [leader, escort]:
		lord.add_troops(lord.get_leader_unit_id(world.registry), 10)
		lord.get_primary_lord_hero().hp_ratio = 1.0

	world.player.add_item("grain", 250)
	var loss_setup: BattleSetup = world.prepare_encounter_battle(leader.id, world.get_initial_battle_groups_for_player())
	if loss_setup == null:
		_check(false, "Army encounter prepares with a valid enemy roster")
		return
	var lost: Dictionary = world.apply_battle_result(_field_result(loss_setup, 1, false))
	_check(not (lost["lost_items"] as Array).is_empty() and world.player.encounter_cooldown > 0.0
		and leader.encounter_cooldown > 0.0 and world.player.pos.distance_to(leader.pos) > 2.0,
		"Enemy army victory takes supplies and separates the parties with encounter cooldowns")

	var issuer: CampaignSettlement = world.get_kingdom_capital("aurelia")
	var bounty: Dictionary = {"id": "test_hunt", "title_zh": "战时委托", "type": "war_hunt_lord",
		"giver_settlement_id": issuer.id, "giver_faction_id": issuer.faction_id, "enemy_faction_id": "frostmarch",
		"qty": 3, "progress": 0}
	world.quests.active.append(bounty)
	var unit: String = CampaignSettlement._find_faction_t1_unit(world.registry, "aurelia")
	leader.add_prisoners(unit, 1, 100)
	escort.add_prisoners(unit, 1, 100)
	escort.add_item("grain", 100)
	var capture: Dictionary = world.diplomacy.cfg("captivity")
	capture["base_capture_chance"] = 1.0
	var score_before: int = world.diplomacy.get_score_for("aurelia", "frostmarch")
	var merit_before: int = world.diplomacy.total_merit
	var enemy_renown: int = escort.renown
	var win_setup: BattleSetup = world.prepare_encounter_battle(leader.id, world.get_initial_battle_groups_for_player())
	if win_setup == null:
		_check(false, "Army rematch prepares with both parties")
		return
	var won: Dictionary = world.apply_battle_result(_field_result(win_setup, 0, true))
	_check(not leader.is_active_on_map() and not escort.is_active_on_map() and not world.armies.is_assigned(leader.id)
		and world.prepare_encounter_battle(leader.id, world.get_initial_battle_groups_for_player()) == null
		and escort.renown == enemy_renown, "Both defeated lords leave the map, disband and gain no victory renown")
	_check(int(won["rescued_troops"]) > 0 and not (won["captured_items"] as Array).is_empty()
		and world.diplomacy.captive_lords.size() == 2 and int(bounty["progress"]) == 2
		and world.diplomacy.get_score_for("aurelia", "frostmarch") > score_before
		and world.diplomacy.total_merit > merit_before and world.lord_relations.get_relation(leader.id) < 0,
		"Army rewards include prisoner rescue, inventory, lord captivity, quests, relation, score and merit")


func _test_leave_fealty() -> void:
	var world: CampaignWorld = CampaignWorld.new()
	world.start_new_campaign("aurelia", "效忠测试", 1234)
	var ally: CampaignParty = world.get_lord("lord_aurelia_2")
	ally.pos = world.player.pos
	world.player.renown = 240
	world.faction_relations["aurelia"] = 60
	world.swear_vassal_oath("aurelia")
	var fort: CampaignSettlement = world.get_kingdom_capital("aurelia")
	world.conquest.grant_player_fief(world, fort)
	world.armies._create(world.player.id, "aurelia", [ally.id])
	_check(bool(world.renounce_vassal()["ok"]) and not world.armies.is_assigned(ally.id) and fort.owner_lord_id != world.player.id,
		"Renouncing immediately disbands the army and releases the fief")
	world.diplomacy.set_status("vassal", "aurelia", world.get_current_day())
	world.conquest.grant_player_fief(world, fort)
	world.armies._create(world.player.id, "aurelia", [ally.id])
	var battle: BattleSetup = world.prepare_encounter_battle(ally.id, world.get_initial_battle_groups_for_player())
	var double_deploy: bool = false
	if battle != null:
		for entry: Dictionary in battle.squads:
			if int(entry["team"]) == 0 and String(entry.get("owner_party_id", "")) == ally.id:
				double_deploy = true
	_check(battle != null and not double_deploy and world.diplomacy.player_status == "free"
		and not world.armies.is_assigned(ally.id) and fort.owner_lord_id != world.player.id,
		"Attacking a former ally breaks the oath before team selection and leaves no player-owned fief")

func _test_joined_army(winner: int) -> void:
	var world: CampaignWorld = CampaignWorld.new()
	world.start_new_campaign("aurelia", "助战测试", 1234)
	world.diplomacy.set_status("vassal", "aurelia", world.get_current_day())
	world.diplomacy.declare_war("aurelia", "frostmarch", world.get_current_day())
	var ally: CampaignParty = world.get_lord("lord_aurelia_2")
	var enemy: CampaignParty = world.get_lord("lord_frostmarch_2")
	var extra: CampaignParty = world.get_lord("lord_frostmarch_3" if winner == 0 else "lord_aurelia_3")
	for lord: CampaignParty in [ally, enemy, extra]:
		lord.pos = world.player.pos
	world.armies.create_ai_army(world, [enemy.id if winner == 0 else ally.id, extra.id], "test_army")
	var battle: OverworldBattle = world.start_overworld_battle(ally, enemy)
	var pre_renown: int = extra.renown
	var setup: BattleSetup = world.prepare_join_battle(battle.id, world.get_initial_battle_groups_for_player())
	if setup == null:
		_check(false, "Joined army battle prepares")
		return
	var res: BattleResult = _field_result(setup, winner, false)
	for row: Dictionary in res.squad_results:
		if String(row["owner_party_id"]) == extra.id:
			row["casualties"] = row["initial"]
	world.apply_battle_result(res)
	_check(not extra.is_active_on_map() and extra.renown == pre_renown and not extra.is_in_overworld_battle(),
		"The defeated army member gets no victory credit when the player %s a joined battle" % ("wins" if winner == 0 else "loses"))
	# Joining an overworld battle with an exhausted 0-troop neutral foe must not trigger aggression or pull allies
	if winner == 0:
		var w3: CampaignWorld = CampaignWorld.new()
		w3.start_new_campaign("aurelia", "空敌助战测试", 4321)
		w3.diplomacy.set_status("vassal", "aurelia", w3.get_current_day())
		var a3: CampaignParty = w3.get_lord("lord_aurelia_2")
		var e3: CampaignParty = w3.get_lord("lord_greystone_2")
		var sup3: CampaignParty = w3.get_lord("lord_aurelia_3")
		for l3: CampaignParty in [a3, e3, sup3]:
			l3.pos = w3.player.pos
		w3.armies._create(w3.player.id, "aurelia", [sup3.id])
		e3.troops.clear()
		for eh3: CampaignHero in e3.heroes:
			eh3.hp_ratio = 0.0
		var b3: OverworldBattle = w3.start_overworld_battle(a3, e3)
		var rel_before: int = w3.get_faction_relation("greystone")
		var setup3: BattleSetup = w3.prepare_join_battle(b3.id, w3.get_initial_battle_groups_for_player())
		_check(setup3 == null and w3.get_faction_relation("greystone") == rel_before and not b3.side_a_ids.has(sup3.id),
			"prepare_join_battle against exhausted foes returns null without applying aggression or pulling army support")
