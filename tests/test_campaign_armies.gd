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
	_test_standalone_friendly_reinforcements()
	_test_corner_escape_flee_steering()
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


func _test_standalone_friendly_reinforcements() -> void:
	# 1. Standalone same-faction lord (not in player's army) auto-joins player vs war enemy,
	#    and standalone enemy same-faction lord auto-joins enemy side.
	var world: CampaignWorld = CampaignWorld.new()
	world.start_new_campaign("aurelia", "友军自动参战测试", 7788)
	world.diplomacy.set_status("vassal", "aurelia", world.get_current_day())
	world.diplomacy.declare_war("aurelia", "frostmarch", world.get_current_day())
	var open_pt: Vector2 = world.get_kingdom_capital("aurelia").pos + Vector2(10.0, 0.0)
	open_pt = world.terrain.clamp_to_passable(open_pt)
	# Move all other lords far away so only our test actors are within join radius
	for l_all: CampaignParty in world.lords:
		l_all.pos = world.get_kingdom_capital("solari").pos
	var ally_l: CampaignParty = world.get_lord("lord_aurelia_2")
	var foe_main: CampaignParty = world.get_lord("lord_frostmarch_1")
	var foe_ally: CampaignParty = world.get_lord("lord_frostmarch_2")
	world.player.pos = open_pt
	ally_l.pos = world.terrain.clamp_to_passable(open_pt + Vector2(-4.5, 0.0))
	foe_main.pos = world.terrain.clamp_to_passable(open_pt + Vector2(2.0, 0.0))
	foe_ally.pos = world.terrain.clamp_to_passable(open_pt + Vector2(6.0, 0.0))
	var setup: BattleSetup = world.prepare_encounter_battle(foe_main.id, world.get_initial_battle_groups_for_player())
	var ally_joined: bool = false
	var foe_ally_joined: bool = false
	if setup != null:
		var all_entries: Array = setup.squads.duplicate()
		for wv: Variant in setup.reinforcement_waves.values():
			for wave: Variant in (wv as Array):
				all_entries.append_array(wave as Array)
		for entry: Dictionary in all_entries:
			if int(entry["team"]) == 0 and String(entry.get("owner_party_id", "")) == ally_l.id:
				ally_joined = true
			if int(entry["team"]) == 1 and String(entry.get("owner_party_id", "")) == foe_ally.id:
				foe_ally_joined = true
	_check(setup != null and ally_joined and foe_ally_joined,
		"Standalone nearby same-faction lords auto-join both player and enemy sides without formal army (ally=%s foe_ally=%s d_a=%.1f d_f=%.1f)" % [
			str(ally_joined), str(foe_ally_joined), ally_l.pos.distance_to(world.player.pos), foe_ally.pos.distance_to(foe_main.pos)
		])

	# 2. Free company player fighting bandits gets automatic help from a nearby friendly (relation >= 10) kingdom lord.
	var w2: CampaignWorld = CampaignWorld.new()
	w2.start_new_campaign("aurelia", "自由佣兵友军驰援", 7789)
	w2.faction_relations["aurelia"] = 15
	for l_all: CampaignParty in w2.lords:
		l_all.pos = w2.get_kingdom_capital("solari").pos
	var friendly_l: CampaignParty = w2.get_lord("lord_aurelia_2")
	var bandit: CampaignParty = w2.bandits[0]
	w2.player.pos = open_pt
	friendly_l.pos = w2.terrain.clamp_to_passable(open_pt + Vector2(-4.0, 0.0))
	bandit.pos = w2.terrain.clamp_to_passable(open_pt + Vector2(2.0, 0.0))
	var b_setup: BattleSetup = w2.prepare_encounter_battle(bandit.id, w2.get_initial_battle_groups_for_player())
	var friendly_joined: bool = false
	if b_setup != null:
		for entry: Dictionary in b_setup.squads:
			if int(entry["team"]) == 0 and String(entry.get("owner_party_id", "")) == friendly_l.id:
				friendly_joined = true
	_check(b_setup != null and friendly_joined,
		"Nearby friendly kingdom lord automatically joins free-company player against bandits")

	# 2b. P1-3: Field-reinforcing ally is recorded in active_battle_context & debrief and shares loot fairly
	var ctx_ally: Dictionary = w2.active_battle_context
	_check(
		bool(ctx_ally.get("has_field_allies", false))
		and float(ctx_ally.get("ally_strength", 0.0)) > 0.0
		and String(ctx_ally.get("ally_name_zh", "")).contains(friendly_l.name_zh),
		"Field-reinforcing ally records ally_strength & ally_name_zh in active_battle_context"
	)

	# 2c. P1-2: Neutral (relation=0) 3rd-party lord does NOT piggyback on player's army vs bandits,
	#     and a lord busy with a village raid or war-AI siege is never pulled away.
	var w2c: CampaignWorld = CampaignWorld.new()
	w2c.start_new_campaign("aurelia", "中立与任务领主保护", 7791)
	w2c.diplomacy.set_status("vassal", "aurelia", w2c.get_current_day())
	w2c.faction_relations["valgard"] = 0
	for l_all2: CampaignParty in w2c.lords:
		l_all2.pos = w2c.get_kingdom_capital("solari").pos
	var own_follower: CampaignParty = w2c.get_lord("lord_aurelia_2")
	var neutral_l: CampaignParty = w2c.get_lord("lord_valgard_1")
	var busy_ally: CampaignParty = w2c.get_lord("lord_aurelia_3")
	var b_c: CampaignParty = w2c.bandits[0]
	w2c.player.pos = open_pt
	own_follower.pos = w2c.terrain.clamp_to_passable(open_pt + Vector2(-2.0, 0.0))
	neutral_l.pos = w2c.terrain.clamp_to_passable(open_pt + Vector2(-3.0, 1.0))
	busy_ally.pos = w2c.terrain.clamp_to_passable(open_pt + Vector2(-3.0, -1.0))
	b_c.pos = w2c.terrain.clamp_to_passable(open_pt + Vector2(2.0, 0.0))
	w2c.armies._create(w2c.player.id, "aurelia", [own_follower.id])
	w2c.war_ai._mission_by_lord[busy_ally.id] = "frostmarch_capital"
	var allies_c: Array[CampaignParty] = w2c.armies.nearby_battle_allies(w2c, w2c.player, [b_c], w2c.player.pos)
	_check(
		allies_c.has(own_follower) and (not allies_c.has(neutral_l)) and (not allies_c.has(busy_ally)),
		"P1-2: Army follower joins, neutral 3rd-party lord (rel=0) & war-AI mission lord are excluded (got %d)" % allies_c.size()
	)

	# 3. Ongoing OverworldBattle automatically pulls in a nearby same-faction lord on step.
	var w3: CampaignWorld = CampaignWorld.new()
	w3.start_new_campaign("aurelia", "大地图会战自动增援", 7790)
	w3.diplomacy.declare_war("aurelia", "frostmarch", w3.get_current_day())
	for l_all: CampaignParty in w3.lords:
		l_all.pos = w3.get_kingdom_capital("solari").pos
	var la: CampaignParty = w3.get_lord("lord_aurelia_2")
	var lb: CampaignParty = w3.get_lord("lord_frostmarch_1")
	var reinforce_a: CampaignParty = w3.get_lord("lord_aurelia_3")
	la.pos = open_pt
	lb.pos = world.terrain.clamp_to_passable(open_pt + Vector2(1.5, 0.0))
	reinforce_a.pos = w3.get_kingdom_capital("solari").pos
	var ob: OverworldBattle = w3.start_overworld_battle(la, lb)
	_check(ob != null and not ob.side_a_ids.has(reinforce_a.id), "Distant lord is not in overworld battle yet")
	reinforce_a.pos = w3.terrain.clamp_to_passable(ob.pos + Vector2(-5.0, 0.0))
	w3.overworld_battle_sim._step_overworld_battles(w3, 0.1)
	_check(ob != null and ob.side_a_ids.has(reinforce_a.id) and reinforce_a.active_battle_id == ob.id,
		"Nearby same-faction lord automatically joins an ongoing OverworldBattle")


func _test_corner_escape_flee_steering() -> void:
	var world: CampaignWorld = CampaignWorld.new()
	world.start_new_campaign("aurelia", "逃跑转向测试", 8899)
	# Locate a genuine terrain corner (coast/border/mountain) where straight-away & +-45 deg are blocked
	# but an obtuse-angle lateral escape (>90 deg from pursuit direction) is passable.
	var corner_pos: Vector2 = Vector2.ZERO
	var threat_pos: Vector2 = Vector2.ZERO
	var found: bool = false
	for gx: int in range(6, world.terrain.nav_w - 6, 3):
		if found:
			break
		for gz: int in range(6, world.terrain.nav_h - 6, 3):
			var p: Vector2 = world.terrain.cell_to_world(Vector2i(gx, gz))
			if not world.terrain.is_passable(p.x, p.y):
				continue
			for base_deg: float in [0.0, 45.0, 90.0, 135.0, 180.0, -135.0, -90.0, -45.0]:
				var away: Vector2 = Vector2.RIGHT.rotated(deg_to_rad(base_deg))
				var t_cand: Vector2 = p - away * 5.0
				if not world.terrain.is_passable(t_cand.x, t_cand.y):
					continue
				# Forward cone (-60..+60 deg around away) blocked within 3.0m
				var fwd_blocked: bool = true
				for f_deg: float in [-60.0, -30.0, 0.0, 30.0, 60.0]:
					var fp: Vector2 = p + away.rotated(deg_to_rad(f_deg)) * 3.5
					if world.terrain.is_passable(fp.x, fp.y):
						fwd_blocked = false
						break
				if not fwd_blocked:
					continue
				# Check that an obtuse breakout angle (112 deg or -112 deg from away) has clear land
				var has_obtuse_exit: bool = false
				for o_deg: float in [112.0, -112.0, 132.0, -132.0]:
					var op: Vector2 = p + away.rotated(deg_to_rad(o_deg)) * 8.0
					if world.terrain.is_segment_clear(p, op):
						has_obtuse_exit = true
						break
				if has_obtuse_exit:
					corner_pos = p
					threat_pos = t_cand
					found = true
					break
			if found:
				break
	if not found:
		_check(false, "Found a passable terrain corner for obtuse-angle flee test")
		return
	var runner: CampaignParty = world.bandits[0]
	runner.pos = corner_pos
	runner.is_moving = false
	runner.facing = Vector2.ZERO
	var flee_tgt: Vector2 = world.npc_sim.compute_flee_target(world, runner, threat_pos, 18.0)
	var move_vec: Vector2 = flee_tgt - corner_pos
	var away_dir: Vector2 = (corner_pos - threat_pos).normalized()
	var move_dist: float = move_vec.length()
	var obtuse_or_lateral: bool = move_dist >= 4.0 and move_vec.normalized().dot(away_dir) < 0.1
	_check(world.terrain.is_passable(flee_tgt.x, flee_tgt.y) and obtuse_or_lateral,
		"Cornered fleeing NPC picks an unobstructed obtuse-angle escape waypoint (dist=%.1f, dot=%.2f)" % [
			move_dist, move_vec.normalized().dot(away_dir) if move_dist > 0.01 else 1.0
		])
