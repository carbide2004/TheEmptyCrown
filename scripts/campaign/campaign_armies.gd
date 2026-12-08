class_name CampaignArmies
extends RefCounted
## Persistent army membership. Parties keep their own soldiers, inventories and casualties.

var influence: int = 0
var _armies: Dictionary[String, Dictionary] = {}
var _army_by_party: Dictionary[String, String] = {}
var _last_invite_day: Dictionary[String, int] = {}


func reset() -> void:
	influence = 0
	_armies.clear()
	_army_by_party.clear()
	_last_invite_day.clear()


func army_for_party(party_id: String) -> Dictionary:
	return _armies.get(_army_by_party.get(party_id, ""), {}) as Dictionary


func get_player_army(world: CampaignWorld) -> Dictionary:
	return army_for_party(world.player.id)


func is_assigned(party_id: String) -> bool:
	return _army_by_party.has(party_id)


func contains_members(party_ids: Array[String]) -> bool:
	for id in party_ids:
		if is_assigned(id):
			return true
	return false


func rank_check(world: CampaignWorld) -> Dictionary:
	var cfg: Dictionary = _rules(world)
	var status: String = world.diplomacy.player_status
	if world.is_tutorial_campaign or world.diplomacy.player_liege.is_empty():
		return _denied("须先取得王国的召集权。")
	if status != "king" and status != String(cfg["min_rank"]):
		return _denied("须为资深封臣或国王才能召集军团。")
	if world.player.renown < int(cfg["min_renown"]):
		return _denied("召集军团需要 %d 点声望。" % int(cfg["min_renown"]))
	return {"ok": true, "reason_zh": ""}


func invite_check(world: CampaignWorld, lord: CampaignParty) -> Dictionary:
	var rank: Dictionary = rank_check(world)
	var cfg: Dictionary = _rules(world)
	var distance: float = world.player.pos.distance_to(lord.pos)
	var relation: int = world.lord_relations.get_relation(lord.id)
	var cost: int = int(cfg["summon_base_cost"]) + ceili(distance * float(cfg["summon_cost_per_distance"]))
	var probability: float = clampf(float(cfg["summon_base_chance"]) + float(relation) * float(cfg["summon_relation_factor"])
		- distance / float(cfg["summon_max_distance"]) * float(cfg["summon_distance_penalty"]), 0.0, 1.0)
	var reason: String = String(rank["reason_zh"])
	if bool(rank["ok"]):
		if lord.faction_id != world.diplomacy.player_liege:
			reason = "只能召集同一王国的领主。"
		elif is_assigned(lord.id) or world.war_ai.has_mission(lord.id) or world.village_raids.has_mission(lord.id):
			reason = "该领主正在执行其他军务。"
		elif not lord.is_active_on_map() or lord.is_in_overworld_battle() or lord.rest_timer_hours > 0.0:
			reason = "该领主无法响应召集。"
		elif distance > float(cfg["summon_max_distance"]):
			reason = "相距太远，无法及时会合。"
		elif _members(get_player_army(world)).size() >= int(cfg["player_max_lords"]):
			reason = "军团已达召集上限。"
		elif influence < cost:
			reason = "影响力不足。"
		elif int(_last_invite_day.get(lord.id, -int(cfg["invite_cooldown_days"]))) + int(cfg["invite_cooldown_days"]) > world.get_current_day():
			reason = "领主刚收到过召集令，请等待其重新考虑。"
	return {"ok": reason.is_empty(), "reason_zh": reason, "cost": cost, "chance": probability, "distance": distance, "relation": relation}


func invite(world: CampaignWorld, lord_id: String) -> Dictionary:
	var lord: CampaignParty = world.get_lord(lord_id)
	if lord == null:
		return _denied("找不到该领主。")
	var check: Dictionary = invite_check(world, lord)
	if not bool(check["ok"]):
		return check
	_last_invite_day[lord.id] = world.get_current_day()
	if world.rng.randf() >= float(check["chance"]):
		return _denied("%s谢绝了召集，没有花费影响力。" % _lord_name(lord))
	influence -= int(check["cost"])
	var army: Dictionary = get_player_army(world)
	if army.is_empty():
		army = _create(world.player.id, world.diplomacy.player_liege, [] as Array[String])
		world.record_chronicle("army_formed", "战团召集%s，组建军团。" % _lord_name(lord),
			[world.chronicle_party_ref(world.player.id), world.chronicle_party_ref(lord.id), "kingdom:" + lord.faction_id])
	_add_member(army, lord)
	var message: String = "%s响应了军团召集，正在赶来会合。" % _lord_name(lord)
	world._log_event(message, "good")
	return {"ok": true, "text_zh": message}


func dismiss_member(world: CampaignWorld, lord_id: String) -> Dictionary:
	var army: Dictionary = get_player_army(world)
	if not _members(army).has(lord_id):
		return _denied("该领主不在你的军团中。")
	world.sieges.detach_lord(world, lord_id)
	detach_lord(world, lord_id)
	return {"ok": true, "text_zh": "已解除该领主的召集。"}


func disband_player(world: CampaignWorld) -> Dictionary:
	var army: Dictionary = get_player_army(world)
	if army.is_empty():
		return _denied("当前没有军团。")
	for id: String in _members(army).duplicate():
		world.sieges.detach_lord(world, id)
	_disband(world, army)
	world._log_event("你的军团已经解散。", "info")
	return {"ok": true, "text_zh": "军团已解散。"}


func create_ai_army(world: CampaignWorld, attacker_ids: Array[String], siege_id: String) -> void:
	var leader: CampaignParty = world.get_lord(attacker_ids[0])
	var members: Array[String] = attacker_ids.slice(1)
	var army: Dictionary = _create(leader.id, leader.faction_id, members)
	army["siege_id"] = siege_id
	var faction: String = String(world.registry.get_faction(leader.faction_id).get("name_zh", leader.faction_id))
	var note: String = "%s委任%s为元帅，集结 %d 支领主部队。" % [faction, _lord_name(leader), attacker_ids.size()]
	world.diplomacy.log_event(world.get_current_day(), note, "info")
	var refs: Array[String] = ["kingdom:" + leader.faction_id]
	for id: String in attacker_ids:
		refs.append(world.chronicle_party_ref(id))
	world.record_chronicle("army_formed", note, refs)


func finish_ai_operation(world: CampaignWorld, siege: Dictionary) -> void:
	var attackers: Array = siege["attacker_party_ids"] as Array
	if attackers.is_empty():
		return
	var army: Dictionary = army_for_party(String(attackers[0]))
	if not army.is_empty() and String(army.get("siege_id", "")) == String(siege["id"]):
		_disband(world, army)


func step_lord(world: CampaignWorld, lord: CampaignParty, hours: float, target: CampaignSettlement = null) -> bool:
	var army: Dictionary = army_for_party(lord.id)
	if army.is_empty() or String(army["leader_party_id"]) == lord.id:
		return false
	var leader: CampaignParty = _get_party(world, String(army["leader_party_id"]))
	if leader == null or not leader.is_active_on_map():
		return false
	var destination: Vector2 = leader.pos
	var join_radius: float = float(world.rules["ai_battle_join_radius"])
	if leader.is_in_overworld_battle():
		var battle: OverworldBattle = world.get_overworld_battle(leader.active_battle_id)
		if battle != null:
			destination = battle.pos
			if world._is_directly_reachable(lord.pos, destination, join_radius):
				world._join_party_to_overworld_battle(battle, lord, battle.get_side_of(leader.id))
				return true
	var gathering: bool = not world._is_directly_reachable(lord.pos, destination, join_radius)
	if target != null and world._is_directly_reachable(leader.pos, target.pos, float(world.rules["siege"]["camp_radius"]) + 0.1):
		destination = target.pos
		gathering = not world._is_directly_reachable(lord.pos, destination, float(world.rules["siege"]["camp_radius"]))
	var state: String = "army_gather" if gathering else "army_follow"
	world._set_lord_navigation_intent(lord, state, target.id if target != null else "", leader.id)
	lord.target_pos = destination
	var distance: float = lord.pos.distance_to(destination)
	var trail: float = float(_rules(world)["follow_distance"])
	if distance <= trail:
		lord.is_moving = false
		return true
	var mobility: float = world.terrain.get_move_speed_mult(lord.pos.x, lord.pos.y)
	var pace: float = lord.get_map_speed(world.registry, mobility, null, {}, {}, world.rules) * float(_rules(world)["follow_speed_mult"])
	lord.is_moving = world._move_party_along_path(lord, destination, minf(distance - trail, hours * pace), 3.0, hours) > 0.01
	return true


func nearby_lords(world: CampaignWorld, party: CampaignParty, origin: Vector2) -> Array[CampaignParty]:
	var nearby: Array[CampaignParty] = []
	var army: Dictionary = army_for_party(party.id)
	if army.is_empty():
		return nearby
	var ids: Array = [String(army["leader_party_id"])] + _members(army)
	for id: String in ids:
		if id == party.id or id == world.player.id:
			continue
		var lord: CampaignParty = world.get_lord(id)
		if lord != null and lord.faction_id == String(army["faction_id"]) and lord.is_active_on_map() and not lord.is_in_overworld_battle() \
			and world._is_directly_reachable(lord.pos, origin, float(world.rules["ai_battle_join_radius"])):
			nearby.append(lord)
	return nearby


func nearby_battle_allies(
	world: CampaignWorld,
	party: CampaignParty,
	foe_parties: Array[CampaignParty],
	origin: Vector2,
	exclude_ids: Array[String] = []
) -> Array[CampaignParty]:
	## Returns nearby reinforcement parties for `party`'s side against `foe_parties`:
	## 1) Formal army members within join radius (highest priority), followed by
	## 2) Standalone same-faction or friendly-faction parties within join radius (sorted by distance).
	var nearby: Array[CampaignParty] = []
	if party == null or world == null:
		return nearby
	var seen: Dictionary = {}
	seen[party.id] = true
	for eid: String in exclude_ids:
		seen[eid] = true
	for fp: CampaignParty in foe_parties:
		if fp != null:
			seen[fp.id] = true

	# 1. Formal army members first (preserves existing army reinforcement priority)
	for lord: CampaignParty in nearby_lords(world, party, origin):
		if not seen.has(lord.id):
			seen[lord.id] = true
			nearby.append(lord)

	if world.is_tutorial_campaign or party.kind == "militia":
		return nearby

	# Require at least one combat-capable foe before pulling standalone nearby allies
	var foe_has_forces: bool = false
	for fp: CampaignParty in foe_parties:
		if fp == null or (fp != world.player and not fp.is_active_on_map()):
			continue
		if fp.get_ready_troops() > 0:
			foe_has_forces = true
			break
		for fh: CampaignHero in fp.heroes:
			if fh.alive and fh.hp_ratio > 0.05:
				foe_has_forces = true
				break
		if foe_has_forces:
			break
	if not foe_has_forces:
		return nearby

	var side_parties: Array[CampaignParty] = [party]
	side_parties.append_array(nearby)
	var join_r: float = float(world.rules.get("ai_battle_join_radius", 7.5))
	var extras: Array[CampaignParty] = []

	for cand: CampaignParty in world.lords:
		if seen.has(cand.id):
			continue
		if not _is_standalone_ally_willing(world, cand, side_parties, foe_parties):
			continue
		if world._is_directly_reachable(cand.pos, origin, join_r):
			seen[cand.id] = true
			extras.append(cand)

	extras.sort_custom(func(a: CampaignParty, b: CampaignParty) -> bool:
		return a.pos.distance_squared_to(origin) < b.pos.distance_squared_to(origin)
	)
	nearby.append_array(extras)
	return nearby


func _is_standalone_ally_willing(
	world: CampaignWorld,
	cand: CampaignParty,
	side_parties: Array[CampaignParty],
	foe_parties: Array[CampaignParty]
) -> bool:
	if cand == null or not cand.is_active_on_map() or cand.is_in_overworld_battle():
		return false
	if cand.rest_timer_hours > 0.0 or cand.encounter_cooldown > 0.0 or cand.ai_state == "exile":
		return false
	if cand.get_ready_troops() <= 0:
		return false
	# Do not pull a lord away from another active army it is already marching with
	var cand_army: Dictionary = army_for_party(cand.id)
	if not cand_army.is_empty():
		var same_army: bool = false
		for sp: CampaignParty in side_parties:
			if sp != null and army_for_party(sp.id) == cand_army:
				same_army = true
				break
		if not same_army:
			return false

	if cand.kind == "bandit":
		if cand.id == "tutorial_bandits" or cand.ai_state == "flee":
			return false
		var has_same_bandit: bool = false
		for sp: CampaignParty in side_parties:
			if sp != null and sp.kind == "bandit" and sp.faction_id == cand.faction_id:
				has_same_bandit = true
				break
		if not has_same_bandit:
			return false
		for fp: CampaignParty in foe_parties:
			if fp != null and fp.kind == "bandit":
				return false
		return true

	# Kingdom lord: never side with bandits, never fight own faction, never side with a war enemy
	var likes_side: bool = false
	for sp: CampaignParty in side_parties:
		if sp == null:
			continue
		if sp.kind == "bandit" or sp.kind == "militia":
			return false
		if sp == world.player:
			if world.is_party_hostile_to_player(cand):
				return false
			if (not world.diplomacy.player_liege.is_empty() and cand.faction_id == world.diplomacy.player_liege) \
				or world.get_faction_relation(cand.faction_id) >= 10:
				likes_side = true
		else:
			if world.diplomacy.is_at_war(cand.faction_id, sp.faction_id):
				return false
			if sp.faction_id == cand.faction_id:
				likes_side = true
			elif not world.diplomacy.is_at_war(cand.faction_id, sp.faction_id):
				likes_side = true
	if not likes_side:
		return false

	var hates_foe: bool = false
	for fp: CampaignParty in foe_parties:
		if fp == null:
			continue
		if fp == world.player:
			if not world.diplomacy.player_liege.is_empty() and cand.faction_id == world.diplomacy.player_liege:
				return false
			var defending_fellow: bool = false
			for sp: CampaignParty in side_parties:
				if sp != null and sp != world.player and sp.faction_id == cand.faction_id:
					defending_fellow = true
					break
			if world.is_party_hostile_to_player(cand) or defending_fellow:
				hates_foe = true
		elif fp.kind == "bandit":
			hates_foe = true
		else:
			if fp.faction_id == cand.faction_id:
				return false
			if world.diplomacy.is_at_war(cand.faction_id, fp.faction_id):
				hates_foe = true
	return hates_foe


func add_nearby_support(world: CampaignWorld, battle: OverworldBattle, party: CampaignParty, side: String) -> void:
	if battle == null or party == null:
		return
	var foe_ids: Array[String] = battle.side_b_ids if side == "a" else battle.side_a_ids
	var foe_parties: Array[CampaignParty] = []
	for fid: String in foe_ids:
		var fp: CampaignParty = world.get_ai_party(fid)
		if fp != null:
			foe_parties.append(fp)
	var exclude_ids: Array[String] = []
	exclude_ids.append_array(battle.side_a_ids)
	exclude_ids.append_array(battle.side_b_ids)
	for ally: CampaignParty in nearby_battle_allies(world, party, foe_parties, battle.pos, exclude_ids):
		world._join_party_to_overworld_battle(battle, ally, side)


func pull_nearby_battle_reinforcements(world: CampaignWorld, battle: OverworldBattle) -> void:
	## Automatically joins nearby same-faction or friendly parties into an ongoing OverworldBattle.
	if battle == null or world == null or world.is_tutorial_campaign:
		return
	if battle.side_a_ids.is_empty() or battle.side_b_ids.is_empty():
		return
	var lead_a: CampaignParty = world.get_ai_party(battle.side_a_ids[0])
	var lead_b: CampaignParty = world.get_ai_party(battle.side_b_ids[0])
	if lead_a != null:
		add_nearby_support(world, battle, lead_a, "a")
	if lead_b != null:
		add_nearby_support(world, battle, lead_b, "b")


func daily_cost(world: CampaignWorld) -> int:
	var count: int = _members(get_player_army(world)).size()
	return count * int(_rules(world)["daily_upkeep_per_lord"])


func daily_tick(world: CampaignWorld) -> void:
	for army: Dictionary in _armies.values():
		var leader: CampaignParty = _get_party(world, String(army["leader_party_id"]))
		if leader == null or (leader == world.player and world.diplomacy.player_liege != String(army["faction_id"])) \
			or (leader != world.player and (not leader.is_active_on_map() or leader.faction_id != String(army["faction_id"]))):
			_disband(world, army)
			continue
		for id: String in _members(army).duplicate():
			var member: CampaignParty = world.get_lord(id)
			if member == null or not member.is_active_on_map() or member.faction_id != String(army["faction_id"]):
				world.sieges.detach_lord(world, id)
				_remove_member(world, army, id)
	var player_army: Dictionary = get_player_army(world)
	if player_army.is_empty():
		return
	var cost: int = daily_cost(world)
	if influence >= cost:
		influence -= cost
		return
	influence = 0
	var members: Array = _members(player_army)
	var leaving: String = String(members.back())
	var lord: CampaignParty = world.get_lord(leaving)
	world.sieges.detach_lord(world, leaving)
	_remove_member(world, player_army, leaving)
	world._log_event("军团影响力不足，%s率部离队。" % _lord_name(lord), "warn")


func weekly_income(world: CampaignWorld) -> void:
	if world.diplomacy.player_status != "free":
		influence += int(_rules(world)["weekly_influence"])


func add_merit(world: CampaignWorld, points: int) -> void:
	influence += roundi(float(points) * float(_rules(world)["influence_per_merit"]))


func regular_squads(entries: Array[Dictionary]) -> int:
	var count: int = 0
	for entry in entries:
		count += int(not bool(entry.get("is_hero", false)))
	return count


func reserve_player_slots(world: CampaignWorld, entries: Array[Dictionary], supports: int) -> void:
	var cap: int = world.get_max_battle_squads()
	var extra: int = regular_squads(entries) - maxi(1, cap - mini(supports, cap / 2))
	for i: int in range(entries.size() - 1, -1, -1):
		if extra <= 0:
			return
		if not bool(entries[i].get("is_hero", false)) and not bool(entries[i].get("is_commander", false)):
			entries.remove_at(i)
			extra -= 1


func build_entries(world: CampaignWorld, parties: Array[CampaignParty], slots: int, allied: bool) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var hero_slots: int = world.get_max_deployed_heroes()
	var cap: int = int(_rules(world)["max_troops_per_squad"])
	for party in parties:
		if slots <= 0:
			break
		var group: Dictionary = _regular_group(world.registry, party, cap)
		var hero: CampaignHero = party.get_primary_lord_hero()
		if hero == null:
			for h_cand: CampaignHero in party.heroes:
				if h_cand.alive and h_cand.hp_ratio > 0.05:
					hero = h_cand
					break
		if hero_slots > 0 and hero != null and hero.hp_ratio > 0.05:
			var unit: Dictionary = hero.to_battle_unit_def(world.registry, world.hero_rules)
			result.append({"unit_id": String(unit["id"]), "count": 1, "is_hero": true, "formation_id": "line",
				"owner_party_id": party.id, "is_allied_ai": allied, "hero_id": hero.id,
				"start_hp_ratio": hero.get_deploy_start_hp_ratio(world.hero_rules), "unit_def_override": unit})
			hero_slots -= 1
		if not group.is_empty():
			group["owner_party_id"] = party.id
			group["is_allied_ai"] = allied
			result.append(group)
			slots -= 1
	if not allied and not result.is_empty():
		result[0]["is_commander"] = true
	return result


func apply_field_allies(world: CampaignWorld, squads: Dictionary, won: bool) -> int:
	var ally_losses: Dictionary = squads["ally_units_by_party"] as Dictionary
	var ally_heroes: Dictionary = squads["ally_heroes_by_party"] as Dictionary
	var losses: int = _apply_units(world, ally_losses, 0.45 if won else 0.25)
	_apply_heroes(world, ally_heroes)
	var participants: Dictionary = ally_losses.duplicate()
	participants.merge(ally_heroes)
	for id: String in participants:
		var ally_p: CampaignParty = world.get_ai_party(id)
		if ally_p != null and ally_p.get_ready_troops() <= 0:
			if ally_p.kind == "lord":
				world._defeat_lord(ally_p, _hero_fell(ally_heroes, id))
			else:
				world.overworld_battle_sim._finish_npc_battle_defeat(world, ally_p, null, _hero_fell(ally_heroes, id))
	return losses


func field_enemy_parties(world: CampaignWorld, squads: Dictionary) -> Array[CampaignParty]:
	var participants: Dictionary = (squads["enemy_units_by_party"] as Dictionary).duplicate()
	participants.merge(squads["enemy_heroes_by_party"] as Dictionary)
	var parties: Array[CampaignParty] = []
	for id: String in participants:
		var enemy: CampaignParty = world.get_ai_party(id)
		if enemy != null:
			parties.append(enemy)
	return parties


func apply_field_enemies(world: CampaignWorld, squads: Dictionary) -> void:
	_apply_units(world, squads["enemy_units_by_party"] as Dictionary, 0.0)
	var heroes: Dictionary = squads["enemy_heroes_by_party"] as Dictionary
	_apply_heroes(world, heroes)
	for enemy: CampaignParty in field_enemy_parties(world, squads):
		if enemy.get_ready_troops() <= 0:
			if enemy.kind == "lord":
				world._defeat_lord(enemy, _hero_fell(heroes, enemy.id))
			elif enemy.kind == "bandit":
				if enemy.get_living_heroes().is_empty():
					world.quests.on_party_defeated(world, enemy.id, "bandit", enemy.faction_id, world.get_current_day())
					world._check_bounty_progress(enemy.faction_id, enemy.template_id)
					world.npc_sim._remove_bandit_by_id(world, enemy.id)
			else:
				world.overworld_battle_sim._finish_npc_battle_defeat(world, enemy, null, _hero_fell(heroes, enemy.id))


func _hero_fell(heroes: Dictionary, id: String) -> bool:
	for row: Dictionary in (heroes.get(id, []) as Array):
		if int(row.get("casualties", 0)) > 0:
			return true
	return false


func to_dict() -> Dictionary:
	return {"influence": influence, "armies": _armies.duplicate(true), "last_invite_day": _last_invite_day.duplicate()}


func load_from_dict(saved: Dictionary) -> void:
	reset()
	influence = int(saved.get("influence", 0))
	for row: Variant in (saved.get("armies", {}) as Dictionary).values():
		if not row is Dictionary:
			continue
		var army: Dictionary = row as Dictionary
		var members: Array[String] = []
		var saved_members: Variant = army.get("member_party_ids", [])
		if saved_members is Array:
			for member: Variant in saved_members:
				if member is String:
					members.append(member)
		var restored: Dictionary = _create(String(army.get("leader_party_id", "")), String(army.get("faction_id", "")), members)
		restored["siege_id"] = String(army.get("siege_id", ""))
	var invitations: Dictionary = saved.get("last_invite_day", {}) as Dictionary
	for id: String in invitations:
		_last_invite_day[id] = int(invitations[id])


func sanitize_loaded(world: CampaignWorld) -> void:
	_army_by_party.clear()
	for army: Dictionary in _armies.values():
		var id: String = String(army["id"])
		var leader_id: String = String(army["leader_party_id"])
		var faction: String = String(army["faction_id"])
		var player_led: bool = leader_id == world.player.id
		var leader: CampaignParty = _get_party(world, leader_id)
		var siege_id: String = String(army.get("siege_id", ""))
		var siege: Dictionary = world.sieges.get_by_id(siege_id)
		var attackers: Array = siege.get("attacker_party_ids", []) as Array
		var siege_attached: bool = world.sieges.is_active_operation(siege) and attackers.has(leader_id) \
			and String(siege.get("attacker_faction", "")) == faction
		var expected_faction: String = world.diplomacy.player_liege if player_led else (leader.faction_id if leader != null else "")
		if leader == null or not leader.is_active_on_map() or faction != expected_faction \
			or not world.diplomacy.is_kingdom(faction) or _army_by_party.has(leader_id) \
			or (player_led and not world.diplomacy.has_fief_rights()) or (not player_led and not siege_attached):
			_armies.erase(id)
			continue
		var members: Array[String] = []
		for member_id: String in _members(army):
			var lord: CampaignParty = world.get_lord(member_id)
			if lord != null and lord.is_active_on_map() and lord.faction_id == faction \
				and member_id != leader_id and not members.has(member_id) and not _army_by_party.has(member_id) \
				and (player_led or attackers.has(member_id)):
				members.append(member_id)
		if player_led and members.is_empty():
			_armies.erase(id)
			continue
		var restored: Dictionary = _create(leader_id, faction, members)
		if siege_attached:
			restored["siege_id"] = siege_id


func detach_lord(world: CampaignWorld, lord_id: String) -> void:
	var army: Dictionary = army_for_party(lord_id)
	if army.is_empty():
		return
	if String(army["leader_party_id"]) == lord_id:
		_disband(world, army)
	else:
		_remove_member(world, army, lord_id)


func _create(leader: String, faction: String, members: Array[String]) -> Dictionary:
	var id: String = "army_" + leader
	var army: Dictionary = {"id": id, "leader_party_id": leader, "faction_id": faction, "member_party_ids": members}
	_armies[id] = army
	_army_by_party[leader] = id
	for member in members:
		_army_by_party[member] = id
	return army


func _add_member(army: Dictionary, lord: CampaignParty) -> void:
	_members(army).append(lord.id)
	_army_by_party[lord.id] = String(army["id"])


func _remove_member(world: CampaignWorld, army: Dictionary, id: String) -> void:
	_members(army).erase(id)
	_release_lord(world, id)
	if _members(army).is_empty() and String(army["leader_party_id"]) == world.player.id:
		_disband(world, army)


func _disband(world: CampaignWorld, army: Dictionary) -> void:
	var fid: String = String(army.get("faction_id", ""))
	var leader: String = String(army.get("leader_party_id", ""))
	var refs: Array[String] = ["kingdom:" + fid, world.chronicle_party_ref(leader)]
	for id: String in _members(army):
		refs.append(world.chronicle_party_ref(id))
		_release_lord(world, id)
	_release_lord(world, leader)
	_armies.erase(String(army["id"]))
	var name: String = String(world.registry.get_faction(fid).get("name_zh", fid))
	world.record_chronicle("army_disbanded", "%s的一支军团已解散。" % name, refs)


func _release_lord(world: CampaignWorld, id: String) -> void:
	_army_by_party.erase(id)
	world.war_ai.release_lord(world, id)
	var lord: CampaignParty = world.get_lord(id)
	if lord != null and lord.ai_state in ["army_gather", "army_follow"]:
		world._set_lord_navigation_intent(lord, "patrol")
		lord.target_pos = lord.pos
		lord.ai_rethink_timer = 0.0


func _regular_group(registry: DataRegistry, party: CampaignParty, cap: int) -> Dictionary:
	var total: int = party.get_ready_troops()
	if total <= 0:
		return {}
	var composition: Array[Dictionary] = []
	var running: int = 0
	var deployed: int = 0
	var limit: int = mini(cap, total)
	var dominant: String = ""
	var largest: int = 0
	for stack in party.troops:
		running += int(stack["count"]) - int(stack["wounded"])
		var quota: int = roundi(float(running) * float(limit) / float(total))
		var take: int = quota - deployed
		deployed = quota
		if take <= 0:
			continue
		var uid: String = String(stack["unit_id"])
		composition.append({"unit_id": uid, "count": take})
		if take > largest:
			dominant = uid
			largest = take
	return {"unit_id": dominant, "count": deployed, "composition": composition,
		"formation_id": DataRegistry.default_formation_for(registry.get_unit(dominant)), "is_commander": false}


func _apply_units(world: CampaignWorld, results: Dictionary, wound_ratio: float) -> int:
	var losses: int = 0
	for id: String in results:
		var party: CampaignParty = world.get_ai_party(id)
		if party == null:
			continue
		var units: Dictionary = results[id] as Dictionary
		for uid: String in units:
			var count: int = int(units[uid]["casualties"])
			var wounds: int = roundi(float(count) * wound_ratio)
			party.remove_troops(uid, count - wounds, true)
			party.wound_troops(uid, wounds)
			losses += count
	return losses


func _apply_heroes(world: CampaignWorld, results: Dictionary) -> void:
	for id: String in results:
		var party: CampaignParty = world.get_ai_party(id)
		if party == null:
			continue
		for row: Dictionary in (results[id] as Array):
			if int(row["casualties"]) <= 0:
				continue
			var hid: String = String(row["hero_id"])
			if party.kind == "bandit":
				for hi: int in range(party.heroes.size() - 1, -1, -1):
					if party.heroes[hi].id == hid:
						party.heroes.remove_at(hi)
				if party.heroes.is_empty():
					party.name_zh = party.name_zh.replace("【匪首】", "")
					party.loot_mult = maxf(1.0, party.loot_mult / 1.35)
			else:
				var hero: CampaignHero = party.get_hero(hid)
				if hero != null:
					hero.apply_knockout(world.hero_rules, world.rng, 0.0)


func _get_party(world: CampaignWorld, id: String) -> CampaignParty:
	return world.player if id == world.player.id else world.get_lord(id)


func _members(army: Dictionary) -> Array:
	return army.get("member_party_ids", []) as Array


func _lord_name(lord: CampaignParty) -> String:
	return lord.name_zh.trim_suffix("的部队")


func _rules(world: CampaignWorld) -> Dictionary:
	return world.rules["army"] as Dictionary


func _denied(reason: String) -> Dictionary:
	return {"ok": false, "reason_zh": reason}
