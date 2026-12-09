class_name CampaignEncounterBridge
extends RefCounted
## Encounter preview, retreat, tactical battle setup, aftermath application, auto-resolve, and loot formatting.


func get_encounter_terrain_preview(world: CampaignWorld, at_pos_override: Variant = null) -> Dictionary:
	if at_pos_override is Vector2:
		var p: Vector2 = at_pos_override as Vector2
		return world.terrain.get_terrain_features(p.x, p.y)
	if world.player == null:
		return {}
	return world.terrain.get_terrain_features(world.player.pos.x, world.player.pos.y)


func get_initial_battle_groups_for_player(world: CampaignWorld) -> Array[Dictionary]:
	if world.player == null:
		return []
	var max_sq: int = world.get_max_battle_squads()
	if not world.player.battle_groups_pref.is_empty():
		var topped: Array[Dictionary] = world.player.top_up_battle_groups_with_unassigned(world.player.battle_groups_pref, world.registry, max_sq)
		if not topped.is_empty():
			return topped
	return world.player.build_default_battle_groups(world.registry, max_sq)


func get_initial_battle_heroes_for_player(world: CampaignWorld) -> Dictionary:
	if world.player == null:
		return {"hero_ids": [], "commander_id": ""}
	var max_h: int = world.get_max_deployed_heroes()
	if not world.player.battle_heroes_pref.is_empty():
		var sanitized: Dictionary = world.player.validate_deployed_heroes(world.player.battle_heroes_pref, world.player.battle_commander_hero_id, max_h, false)
		var h_ids: Array[String] = sanitized["hero_ids"] as Array[String]
		if not h_ids.is_empty():
			return sanitized
	return world.player.build_default_deployed_heroes(max_h)


func get_retreat_preview(world: CampaignWorld, bandit_id: String) -> Dictionary:
	## What a retreat from this encounter would look like (UI preview + the roll in attempt_retreat_from_encounter).
	## Keys: pursuit (enemy gives chase), chance (0..1), faster (we out-run them), caught (already failed once),
	## helpless (nothing fit to fight), rearguard_n / can_rearguard (troops a rearguard would cost).
	var b: CampaignParty = world.get_ai_party(bandit_id)
	if b == null or world.player == null:
		return {"pursuit": false, "chance": 1.0, "faster": true, "caught": false, "helpless": false, "rearguard_n": 0, "can_rearguard": false}
	var rr: Dictionary = world.rules.get("retreat", {}) as Dictionary
	var mods: Dictionary = world.get_player_modifiers()
	var feat: Dictionary = world.terrain.get_terrain_features(world.player.pos.x, world.player.pos.y)
	var p_spd: float = world.player.get_map_speed(world.registry, float(feat["move_speed_mult"]), world.item_catalog, mods, feat, world.rules) + float(mods.get("retreat_escape_bonus", 0.0))
	var b_spd: float = maxf(0.1, b.get_map_speed(world.registry, float(feat["move_speed_mult"]), null, {}, {}, world.rules))
	var p_str: float = world.player.get_combat_strength(world.registry, world.hero_rules)
	var b_str: float = b.get_combat_strength(world.registry, world.hero_rules)
	var pursuit: bool = b_str >= p_str * float(rr.get("no_pursuit_strength_ratio", 0.7)) and b.kind != "militia"
	var men: int = world.player.get_ready_troops() + world.player.get_living_heroes().size()
	var chance: float = float(rr.get("base_chance", 0.5)) 		+ (p_spd / b_spd - 1.0) * float(rr.get("speed_weight", 1.6)) 		+ float(feat.get("forest_density", 0.0)) * float(rr.get("forest_bonus", 0.25)) 		- float(men) / 10.0 * float(rr.get("size_penalty_per_10", 0.03))
	chance = clampf(chance, float(rr.get("min_chance", 0.12)), float(rr.get("max_chance", 0.95)))
	if not pursuit:
		chance = 1.0
	var enemy_men: int = b.get_total_troops() + b.get_living_heroes().size()
	var rg_n: int = maxi(int(rr.get("rearguard_min", 2)), int(ceil(float(enemy_men) * float(rr.get("rearguard_ratio", 0.25)))))
	var ready: int = world.player.get_ready_troops()
	# No healthy soldiers: heroes alone cannot hold a line, so the warband scatters instead of being caught.
	var helpless: bool = ready <= 0
	return {
		"pursuit": pursuit,
		"chance": chance,
		"faster": p_spd >= b_spd,
		"caught": world.retreat_failed_bandit_id == bandit_id,
		"helpless": helpless,
		"rearguard_n": mini(rg_n, ready),
		"can_rearguard": ready > 0,
	}


func attempt_retreat_from_encounter(world: CampaignWorld, bandit_id: String) -> Dictionary:
	## One retreat attempt per encounter. On failure the encounter stays pending (the enemy caught up):
	## the player must fight or leave a rearguard (retreat_with_rearguard).
	if world.village_raids.decline(world, bandit_id):
		return {"ok": true, "cost_gold": 0}
	var b: CampaignParty = world.get_ai_party(bandit_id)
	if b == null:
		world.pending_encounter_bandit_id = ""
		world.retreat_failed_bandit_id = ""
		world.encounter_initiator = "player"
		return {"ok": true, "cost_gold": 0}
	var pv: Dictionary = get_retreat_preview(world, bandit_id)
	var rr: Dictionary = world.rules.get("retreat", {}) as Dictionary
	if bool(pv["caught"]) and not bool(pv["helpless"]):
		world.pending_encounter_bandit_id = bandit_id
		return {"ok": false, "caught": true, "reason": "已被敌军咬住，无法再次撤退"}

	if bool(pv["helpless"]):
		# Nothing fit to fight: scatter and abandon baggage rather than surrender.
		var g_loss: int = int(round(float(world.player.gold) * float(rr.get("helpless_gold_loss_ratio", 0.2))))
		world.player.gold -= g_loss
		var lost: Array[Dictionary] = _loot_party_inventory(world, b, world.player, float(rr.get("helpless_item_loss_prob", 0.35)), 1, true)
		world.player.morale = world._morale_after_penalty(6.0, 10.0)
		_break_away_from(world, b)
		world._log_event("战团无力迎战，丢下辎重四散突围（-%d 第纳尔%s）。" % [g_loss, ("，失落 %s" % _format_captured_items_zh(world, lost, 3)) if not lost.is_empty() else ""], "danger")
		return {"ok": true, "cost_gold": g_loss, "helpless": true}

	if bool(pv["pursuit"]) and world.rng.randf() >= float(pv["chance"]):
		world.retreat_failed_bandit_id = bandit_id
		world.pending_encounter_bandit_id = bandit_id
		world.player.morale = world._morale_after_penalty(2.0, 10.0)
		world._log_event("撤退失败，%s 追上了我军后队。" % b.name_zh, "danger")
		return {"ok": false, "caught": true, "chance": float(pv["chance"]), "reason": "撤退失败，被敌军追上"}

	var toll: int = 0
	if not bool(pv["pursuit"]):
		world._log_event("%s 自知不敌，未敢追击，战团从容离开。" % b.name_zh, "info")
	elif not bool(pv["faster"]):
		toll = mini(world.player.gold, int(rr.get("slower_toll_gold", 35)))
		world.player.gold -= toll
		world.player.morale = world._morale_after_penalty(4.0, 10.0)
		world._log_event("舍弃部分辎重（-%d 第纳尔）摆脱了 %s 的追击。" % [toll, b.name_zh], "warn")
	else:
		world.player.morale = world._morale_after_penalty(1.5, 10.0)
		world._grant_skill_xp_with_log(world.player.get_role_holder("scout"), "scouting", 4.0)
		world._log_event("凭借更高机动成功甩开了 %s。" % b.name_zh, "info")
	_break_away_from(world, b)
	return {"ok": true, "cost_gold": toll}


func retreat_with_rearguard(world: CampaignWorld, bandit_id: String) -> Dictionary:
	## Leave the cheapest ready troops behind to hold the enemy (they are captured) so the rest escape for sure.
	var b: CampaignParty = world.get_ai_party(bandit_id)
	if b == null:
		world.pending_encounter_bandit_id = ""
		world.retreat_failed_bandit_id = ""
		world.encounter_initiator = "player"
		return {"ok": true, "lost": 0}
	var pv: Dictionary = get_retreat_preview(world, bandit_id)
	if not bool(pv["can_rearguard"]):
		return {"ok": false, "reason": "没有可以断后的健康士兵"}
	var need: int = int(pv["rearguard_n"])
	# Cheapest first: lowest tier, then lowest wage
	var order: Array[Dictionary] = []
	for st in world.player.troops:
		var uid: String = String(st.get("unit_id", ""))
		var ready_n: int = world.player.get_ready_count_for(uid)
		if ready_n <= 0:
			continue
		var udef: Dictionary = world.registry.get_unit(uid)
		order.append({"uid": uid, "ready": ready_n, "key": int(udef.get("tier", 1)) * 1000 + CampaignParty.get_unit_weekly_wage(udef, world.rules)})
	order.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return int(x["key"]) < int(y["key"]))
	var lost: int = 0
	var parts: PackedStringArray = PackedStringArray()
	for o in order:
		if lost >= need:
			break
		var uid2: String = String(o["uid"])
		var take: int = mini(int(o["ready"]), need - lost)
		var removed: int = world.player.remove_troops(uid2, take, true)
		if removed > 0:
			b.add_prisoners(uid2, removed, 40, "player")
			lost += removed
			parts.append("%s ×%d" % [String(world.registry.get_unit(uid2).get("name_zh", uid2)), removed])
	var rr: Dictionary = world.rules.get("retreat", {}) as Dictionary
	world.player.morale = world._morale_after_penalty(float(rr.get("rearguard_morale_penalty", 6.0)), 5.0)
	_break_away_from(world, b)
	world._log_event("留下 %s 断后，主力脱离了 %s 的追击（断后者被俘）。" % ["、".join(parts), b.name_zh], "warn")
	return {"ok": true, "lost": lost}


func _break_away_from(world: CampaignWorld, b: CampaignParty) -> void:
	world.sieges.finish_relief(world, b.id, false)
	world.pending_encounter_bandit_id = ""
	world.retreat_failed_bandit_id = ""
	world.encounter_initiator = "player"
	world._aggression_applied_for = ""
	world.intercept_target_id = ""
	if b.kind == "militia":
		world.npc_sim._remove_bandit_by_id(world, b.id) # raid called off: the levy goes home
		world.player.encounter_cooldown = 2.0
		world.stop_player()
		return
	var away: Vector2 = (world.player.pos - b.pos).normalized() if world.player.pos.distance_to(b.pos) > 0.05 else Vector2(0.0, 1.0)
	world.player.pos = world._step_safely_from(world.player.pos, away, 3.8)
	b.pos = world._step_safely_from(b.pos, -away, 2.5)
	world.player.encounter_cooldown = 3.8
	b.encounter_cooldown = 4.2
	world.stop_player()


func _prepare_player_battle_entries(
	world: CampaignWorld,
	player_groups_raw: Array[Dictionary],
	deployed_hero_ids_raw: Array[String],
	commander_hero_id_raw: String,
	use_explicit_heroes: bool,
	battle_bonuses: Dictionary
) -> Dictionary:
	var max_sq: int = world.get_max_battle_squads()
	var max_h: int = world.get_max_deployed_heroes()
	var valid_p_groups: Array[Dictionary] = world.player.validate_battle_groups(player_groups_raw, world.registry, max_sq)
	if valid_p_groups.is_empty() and player_groups_raw.is_empty() and not use_explicit_heroes:
		valid_p_groups = world.player.build_default_battle_groups(world.registry, max_sq)

	var hero_sel: Dictionary
	if use_explicit_heroes or not deployed_hero_ids_raw.is_empty():
		hero_sel = world.player.validate_deployed_heroes(deployed_hero_ids_raw, commander_hero_id_raw, max_h)
	else:
		hero_sel = get_initial_battle_heroes_for_player(world)

	var valid_hero_ids: Array[String] = hero_sel["hero_ids"] as Array[String]
	var cmd_hero_id: String = String(hero_sel["commander_id"])

	if valid_p_groups.is_empty() and valid_hero_ids.is_empty():
		return {}

	world.player.battle_groups_pref = valid_p_groups.duplicate(true)
	world.player.battle_heroes_pref = valid_hero_ids.duplicate()
	world.player.battle_commander_hero_id = cmd_hero_id

	var team0_entries: Array[Dictionary] = []
	var extra_aura: float = float(battle_bonuses.get("commander_aura_add", 0.0))
	for hid in valid_hero_ids:
		var h: CampaignHero = world.player.get_hero(hid)
		if h == null or not h.alive:
			continue
		var h_udef: Dictionary = h.to_battle_unit_def(world.registry, world.hero_rules, extra_aura)
		var start_hp_r: float = h.get_deploy_start_hp_ratio(world.hero_rules)
		team0_entries.append({
			"unit_id": String(h_udef["id"]),
			"count": 1,
			"is_commander": (h.id == cmd_hero_id),
			"formation_id": "line",
			"is_hero": true,
			"hero_id": h.id,
			"start_hp_ratio": start_hp_r,
			"unit_def_override": h_udef,
		})
	var has_hero_cmd: bool = not cmd_hero_id.is_empty()
	for gi in range(valid_p_groups.size()):
		var reg_entry: Dictionary = valid_p_groups[gi].duplicate(true)
		reg_entry["is_commander"] = (not has_hero_cmd and gi == 0)
		team0_entries.append(reg_entry)

	return {
		"groups": valid_p_groups,
		"hero_ids": valid_hero_ids,
		"commander_id": cmd_hero_id,
		"entries": team0_entries,
	}


func prepare_encounter_battle(
	world: CampaignWorld,
	bandit_id: String,
	player_groups_raw: Array[Dictionary],
	deployed_hero_ids_raw: Array[String] = [],
	commander_hero_id_raw: String = "",
	use_explicit_heroes: bool = false
) -> BattleSetup:
	var b: CampaignParty = world.get_ai_party(bandit_id)
	if b == null or world.player == null or not b.is_active_on_map():
		return null
	var mods: Dictionary = world.get_player_modifiers()
	var battle_bonuses: Dictionary = mods.get("battle_bonuses", {}) as Dictionary
	var player_entries: Dictionary = _prepare_player_battle_entries(
		world,
		player_groups_raw, deployed_hero_ids_raw, commander_hero_id_raw, use_explicit_heroes, battle_bonuses
	)
	if player_entries.is_empty():
		return null
	var valid_p_groups: Array[Dictionary] = player_entries["groups"] as Array[Dictionary]
	var valid_hero_ids: Array[String] = player_entries["hero_ids"] as Array[String]
	var cmd_hero_id: String = String(player_entries["commander_id"])
	var team0_entries: Array[Dictionary] = player_entries["entries"] as Array[Dictionary]

	var enemy_groups: Array[Dictionary] = b.build_default_battle_groups(world.registry, 6)
	var team1_entries: Array[Dictionary] = []
	for bh in b.heroes:
		if not bh.alive or bh.hp_ratio <= 0.05:
			continue
		var b_udef: Dictionary = bh.to_battle_unit_def(world.registry, world.hero_rules)
		team1_entries.append({
			"unit_id": String(b_udef["id"]),
			"count": 1,
			"is_commander": true,
			"formation_id": "line",
			"is_hero": true,
			"hero_id": bh.id,
			"start_hp_ratio": clampf(bh.hp_ratio, 0.35, 1.0),
			"unit_def_override": b_udef,
		})
		break
	for eg in enemy_groups:
		var e_entry: Dictionary = eg.duplicate(true)
		e_entry["is_commander"] = false
		team1_entries.append(e_entry)
	var enemy_support: Array[CampaignParty] = []
	var b_army: Dictionary = world.armies.army_for_party(b.id)
	var same_as_player_army: bool = (not b_army.is_empty()) and b_army == world.armies.get_player_army(world)
	if b.kind != "militia" and not same_as_player_army:
		enemy_support = world.armies.nearby_battle_allies(world, b, [world.player], b.pos)
	if not enemy_support.is_empty():
		enemy_support.push_front(b)
		team1_entries = world.armies.build_entries(world, enemy_support, world.get_max_battle_squads(), false)
	if team1_entries.is_empty():
		return null

	if world._aggression_applied_for != b.id:
		world._aggression_applied_for = b.id
		if world.encounter_initiator != "ai":
			world.kingdom_ops._on_player_attacked_party(world, b)

	var foe_for_allies: Array[CampaignParty] = []
	if not enemy_support.is_empty():
		foe_for_allies.append_array(enemy_support)
	else:
		foe_for_allies.append(b)
	var ally_support: Array[CampaignParty] = world.armies.nearby_battle_allies(world, world.player, foe_for_allies, world.player.pos)
	if not ally_support.is_empty():
		world.armies.reserve_player_slots(world, team0_entries, ally_support.size())
		team0_entries.append_array(world.armies.build_entries(world, ally_support, world.get_max_battle_squads() - world.armies.regular_squads(team0_entries), true))

	var defense: CampaignSettlement = world.village_raids.defense_village(world, b.id)
	var resolved_ai_tier: int = clampi(b.ai_tier, 1, 5) if world.is_tutorial_campaign else GameSession.resolve_enemy_ai_tier(b.ai_tier)
	var params: BattleSceneParams = world.terrain.build_battle_scene_params(world.player.pos, resolved_ai_tier)
	if defense != null:
		params = BattleSceneParams.create_for_settlement(defense, world.terrain)
		params.village_attacker_team = 1
		params.team1_ai_tier = resolved_ai_tier
		for militia: Dictionary in world.build_village_militia(defense).build_default_battle_groups(world.registry):
			militia["is_allied_ai"] = true
			militia["owner_party_id"] = defense.id
			team0_entries.append(militia)
	if b.kind == "militia":
		var village: CampaignSettlement = world.get_settlement(b.home_settlement_id)
		if village != null:
			params = BattleSceneParams.create_for_settlement(village, world.terrain)
			params.team1_ai_tier = resolved_ai_tier
	params.base_team1_ai_tier = clampi(b.ai_tier, 1, 5)
	_apply_commander_ai_takeover_to_params(world, params, cmd_hero_id)
	var setup: BattleSetup = BattleSetup.create_campaign_battle(
		world.registry,
		params,
		world.player.faction_id,
		team0_entries,
		b.faction_id,
		team1_entries,
		false
	)
	setup.team_modifiers[0] = battle_bonuses.duplicate(true)
	world.apply_player_battle_colors(setup)
	setup.team_display_names = {
		0: world.player.name_zh,
		1: b.name_zh,
	}
	world._apply_battle_size_and_reinforcements(setup, false)

	var total_enemy_str: float = 0.0
	for ep_s: CampaignParty in foe_for_allies:
		total_enemy_str += ep_s.get_combat_strength(world.registry, world.hero_rules)
	var ally_support_str: float = 0.0
	var ally_support_names: PackedStringArray = PackedStringArray()
	for ap_s: CampaignParty in ally_support:
		ally_support_str += ap_s.get_combat_strength(world.registry, world.hero_rules)
		ally_support_names.append(ap_s.name_zh)

	world.active_battle_context = {
		"mode": "encounter",
		"army_battle": not ally_support.is_empty() or not enemy_support.is_empty(),
		"army_field_enemy": not enemy_support.is_empty(),
		"has_field_allies": not ally_support.is_empty(),
		"ally_strength": ally_support_str,
		"ally_name_zh": "、".join(ally_support_names),
		"bandit_id": b.id,
		"village_defense": defense != null,
		"bandit_name_zh": b.name_zh,
		"bandit_template_id": b.template_id,
		"bandit_region_faction": b.faction_id,
		"bandit_loot_mult": b.loot_mult,
		"bandit_strength": total_enemy_str,
		"enemy_kind": b.kind,
		"player_strength": world.player.get_combat_strength(world.registry, world.hero_rules),
		"player_groups": valid_p_groups.duplicate(true),
		"player_heroes": valid_hero_ids.duplicate(),
		"commander_hero_id": cmd_hero_id,
		"enemy_groups": enemy_groups.duplicate(true),
		"biome": params.biome,
	}
	return setup


func get_commander_ai_takeover_info(world: CampaignWorld, commander_hero_id: String = "", strict_deployed: bool = false) -> Dictionary:
	## Computes the Battle AI takeover unlock tier for the chosen battle commander's Tactics skill.
	## Data-driven thresholds live in data/skills.json (20->T2, 40->T3, 65->T4, 82->T5).
	var cmd_hero: CampaignHero = null
	if world.player != null:
		if not commander_hero_id.is_empty():
			var h_req: CampaignHero = world.player.get_hero(commander_hero_id)
			if h_req != null and h_req.alive:
				cmd_hero = h_req
		elif not strict_deployed:
			if not world.player.battle_commander_hero_id.is_empty():
				var h_pref: CampaignHero = world.player.get_hero(world.player.battle_commander_hero_id)
				if h_pref != null and h_pref.alive:
					cmd_hero = h_pref
			if cmd_hero == null:
				var h_pl: CampaignHero = world.player.get_player_hero()
				if h_pl != null and h_pl.alive:
					cmd_hero = h_pl

	var tactics_lv: int = cmd_hero.get_skill("tactics") if cmd_hero != null else 0
	var info: Dictionary = SkillSystem.get_ai_takeover_unlock_info(tactics_lv, world.skill_rules)
	var tier: int = int(info.get("tier", 0))
	var default_min_req: int = int(SkillSystem.get_ai_takeover_unlock_info(0).get("min_unlock_level", 20))
	var min_req: int = int(info.get("min_unlock_level", default_min_req))
	var next_tier: int = int(info.get("next_tier", 0))
	var next_req: int = int(info.get("next_req_level", 0))
	var tutorial_override: bool = false
	if world.is_tutorial_campaign and tier == 0:
		tier = 2
		tutorial_override = true
		info["tier"] = tier
		info["unlocked"] = true

	var tier_label: String = ""
	if tier > 0 and world.registry != null:
		var prof: Dictionary = world.registry.get_ai_profile_by_tier(tier)
		tier_label = String(prof.get("name_zh", "T%d" % tier))
	elif tier > 0:
		tier_label = "T%d" % tier

	var next_tier_label: String = ""
	if next_tier > 0 and world.registry != null:
		var nprof: Dictionary = world.registry.get_ai_profile_by_tier(next_tier)
		next_tier_label = String(nprof.get("name_zh", "T%d" % next_tier))
	elif next_tier > 0:
		next_tier_label = "T%d" % next_tier

	var cmd_name: String = cmd_hero.name_zh if cmd_hero != null else ""
	var lock_reason: String = ""
	var summary: String = ""
	if tier <= 0:
		if cmd_hero == null:
			lock_reason = "本场未派出战场主帅（需派出战术 ≥ Lv.%d 的主帅解锁）" % min_req
			summary = "未派主帅 · AI接管：未解锁（需战术 Lv.%d）" % min_req
		else:
			lock_reason = "主帅「%s」战术 Lv.%d，需达到 Lv.%d 解锁战场 AI 接管" % [cmd_name, tactics_lv, min_req]
			summary = "主帅「%s」战术 Lv.%d · AI接管：未解锁（需 Lv.%d）" % [cmd_name, tactics_lv, min_req]
	elif tutorial_override:
		summary = "新手演练临时开放 AI接管：%s（正式战役需主帅战术 Lv.%d 解锁）" % [tier_label, min_req]
	else:
		var next_s: String = ("（Lv.%d 升至 %s）" % [next_req, next_tier_label]) if next_tier > 0 else "（已满级）"
		summary = "主帅「%s」战术 Lv.%d · AI接管：%s%s" % [cmd_name, tactics_lv, tier_label, next_s]

	info["commander_name_zh"] = cmd_name
	info["tier_label_zh"] = tier_label
	info["next_tier_label_zh"] = next_tier_label
	info["lock_reason_zh"] = lock_reason
	info["summary_zh"] = summary
	info["tutorial_override"] = tutorial_override
	return info


func _apply_commander_ai_takeover_to_params(world: CampaignWorld, params: BattleSceneParams, cmd_hero_id: String) -> void:
	if params == null:
		return
	var info: Dictionary = get_commander_ai_takeover_info(world, cmd_hero_id, true)
	params.team0_ai_takeover_tier = clampi(int(info.get("tier", 0)), 0, 5)
	params.team0_ai_lock_reason_zh = String(info.get("lock_reason_zh", ""))
	params.team0_ai_commander_hint_zh = String(info.get("summary_zh", ""))


func prepare_join_battle(
	world: CampaignWorld,
	battle_id: String,
	player_groups_raw: Array[Dictionary],
	deployed_hero_ids_raw: Array[String] = [],
	commander_hero_id_raw: String = "",
	use_explicit_heroes: bool = false
) -> BattleSetup:
	## Prepares a 3D tactical battle (or auto-resolve setup) where the player intervenes on Side A
	## alongside active Allied Lords / Caravans against Side B Bandits.
	var ob: OverworldBattle = world.get_overworld_battle(battle_id)
	if ob == null or world.player == null:
		return null
	world.overworld_battle_sim._prune_stale_battle_parties(world, ob)
	if ob.side_a_ids.is_empty() or ob.side_b_ids.is_empty():
		return null
	# Which side does the player fight on? (kingdom wars can put the player's friends on side B)
	var join_info: Dictionary = world.get_join_side_info(ob)
	var my_side: String = String(join_info.get("side", ""))
	if my_side.is_empty():
		my_side = world.join_side_override if (world.join_side_override == "a" or world.join_side_override == "b") else ""
	if my_side.is_empty():
		if not bool(join_info.get("can_join", true)):
			return null
		my_side = "a"
	var my_ids: Array[String] = ob.side_a_ids if my_side == "a" else ob.side_b_ids
	var foe_ids: Array[String] = ob.side_b_ids if my_side == "a" else ob.side_a_ids

	var mods: Dictionary = world.get_player_modifiers()
	var battle_bonuses: Dictionary = mods.get("battle_bonuses", {}) as Dictionary
	var player_entries: Dictionary = _prepare_player_battle_entries(
		world,
		player_groups_raw, deployed_hero_ids_raw, commander_hero_id_raw, use_explicit_heroes, battle_bonuses
	)
	if player_entries.is_empty():
		return null
	var has_deployable_foe: bool = false
	for bid_chk in foe_ids:
		var en_chk: CampaignParty = world.get_ai_party(bid_chk)
		if en_chk == null or not en_chk.is_active_on_map():
			continue
		if en_chk.get_ready_troops() > 0:
			has_deployable_foe = true
			break
		for eh_chk in en_chk.heroes:
			if eh_chk.alive and eh_chk.hp_ratio > 0.05:
				has_deployable_foe = true
				break
		if has_deployable_foe:
			break
	if not has_deployable_foe:
		return null
	if world._aggression_applied_for != ob.id:
		world._aggression_applied_for = ob.id
		var hit_factions: Dictionary = {}
		for fid_p in foe_ids:
			var fp: CampaignParty = world.get_ai_party(fid_p)
			if fp != null and not hit_factions.has(fp.faction_id):
				hit_factions[fp.faction_id] = true
				world.kingdom_ops._on_player_attacked_party(world, fp)
	var valid_p_groups: Array[Dictionary] = player_entries["groups"] as Array[Dictionary]
	var valid_hero_ids: Array[String] = player_entries["hero_ids"] as Array[String]
	var cmd_hero_id: String = String(player_entries["commander_id"])
	var team0_entries: Array[Dictionary] = player_entries["entries"] as Array[Dictionary]
	# Player entries stay first to preserve hotkeys [1]..[N].
	for entry in team0_entries:
		entry["is_allied_ai"] = false
		entry["owner_party_id"] = "player"
	world.armies.add_nearby_support(world, ob, world.player, my_side)
	world.armies.pull_nearby_battle_reinforcements(world, ob)
	var army_battle: bool = world.armies.contains_members(my_ids) or world.armies.contains_members(foe_ids)
	var army_allies: Array[CampaignParty] = []
	var army_enemies: Array[CampaignParty] = []

	# Team 0 Allies (AI-controlled): Side A Lords / Caravans
	var ally_ids: Array[String] = []
	var ally_names: PackedStringArray = PackedStringArray()
	var ally_faction_id: String = ""
	var ally_factions: Dictionary = {} # faction_id -> {"has_caravan": bool, "has_lord": bool}
	var has_caravan_ally: bool = false
	var has_lord_ally: bool = false
	var ally_strength: float = 0.0
	var ally_squad_budget: int = 5
	for aid in my_ids:
		var ally: CampaignParty = world.get_ai_party(aid)
		if ally == null or not ally.is_active_on_map():
			continue
		ally_ids.append(ally.id)
		ally_names.append(ally.name_zh)
		if ally_faction_id.is_empty():
			ally_faction_id = ally.faction_id
		if not ally_factions.has(ally.faction_id):
			ally_factions[ally.faction_id] = {"has_caravan": false, "has_lord": false}
		var af_rec: Dictionary = ally_factions[ally.faction_id] as Dictionary
		if ally.kind == "caravan":
			has_caravan_ally = true
			af_rec["has_caravan"] = true
		elif ally.kind == "lord":
			has_lord_ally = true
			af_rec["has_lord"] = true
		ally_factions[ally.faction_id] = af_rec
		ally_strength += ally.get_combat_strength(world.registry, world.hero_rules)
		if army_battle:
			army_allies.append(ally)
			continue
		for ah in ally.heroes:
			if not ah.alive or ah.hp_ratio <= 0.05:
				continue
			var a_udef: Dictionary = ah.to_battle_unit_def(world.registry, world.hero_rules)
			team0_entries.append({
				"unit_id": String(a_udef["id"]),
				"count": 1,
				"is_commander": false,
				"formation_id": "line",
				"is_hero": true,
				"hero_id": ah.id,
				"start_hp_ratio": clampf(ah.hp_ratio, 0.35, 1.0),
				"unit_def_override": a_udef,
				"is_allied_ai": true,
				"owner_party_id": ally.id,
			})
			break
		var a_cap: int = maxi(1, mini(4, ally_squad_budget))
		var a_groups: Array[Dictionary] = ally.build_default_battle_groups(world.registry, a_cap)
		for ag in a_groups:
			var a_entry: Dictionary = ag.duplicate(true)
			a_entry["is_commander"] = false
			a_entry["is_allied_ai"] = true
			a_entry["owner_party_id"] = ally.id
			team0_entries.append(a_entry)
		ally_squad_budget = maxi(1, ally_squad_budget - a_groups.size())

	# Team 1 Enemies: Side B Bandits
	var team1_entries: Array[Dictionary] = []
	var enemy_ids: Array[String] = []
	var enemy_names: PackedStringArray = PackedStringArray()
	var primary_enemy: CampaignParty = null
	var enemy_strength: float = 0.0
	var max_enemy_ai_tier: int = 2
	var enemy_loot_mult: float = 1.0
	for bid in foe_ids:
		var en: CampaignParty = world.get_ai_party(bid)
		if en == null or not en.is_active_on_map():
			continue
		if primary_enemy == null:
			primary_enemy = en
		enemy_ids.append(en.id)
		enemy_names.append(en.name_zh)
		enemy_strength += en.get_combat_strength(world.registry, world.hero_rules)
		max_enemy_ai_tier = maxi(max_enemy_ai_tier, en.ai_tier)
		enemy_loot_mult = maxf(enemy_loot_mult, en.loot_mult)
		if army_battle:
			army_enemies.append(en)
			continue
		for eh in en.heroes:
			if not eh.alive or eh.hp_ratio <= 0.05:
				continue
			var e_udef: Dictionary = eh.to_battle_unit_def(world.registry, world.hero_rules)
			team1_entries.append({
				"unit_id": String(e_udef["id"]),
				"count": 1,
				"is_commander": (team1_entries.is_empty()),
				"formation_id": "line",
				"is_hero": true,
				"hero_id": eh.id,
				"start_hp_ratio": clampf(eh.hp_ratio, 0.35, 1.0),
				"unit_def_override": e_udef,
				"is_allied_ai": false,
				"owner_party_id": en.id,
			})
			break
		var e_groups: Array[Dictionary] = en.build_default_battle_groups(world.registry, 5)
		for eg in e_groups:
			var e_entry: Dictionary = eg.duplicate(true)
			e_entry["is_commander"] = false
			e_entry["is_allied_ai"] = false
			e_entry["owner_party_id"] = en.id
			team1_entries.append(e_entry)

	if army_battle:
		world.armies.reserve_player_slots(world, team0_entries, army_allies.size())
		team0_entries.append_array(world.armies.build_entries(world, army_allies, world.get_max_battle_squads() - world.armies.regular_squads(team0_entries), true))
		team1_entries = world.armies.build_entries(world, army_enemies, world.get_max_battle_squads(), false)
	if team1_entries.is_empty() or primary_enemy == null:
		return null

	var resolved_enemy_ai: int = clampi(max_enemy_ai_tier, 1, 5) if world.is_tutorial_campaign else GameSession.resolve_enemy_ai_tier(max_enemy_ai_tier)
	var params: BattleSceneParams = world.terrain.build_battle_scene_params(ob.pos, resolved_enemy_ai)
	params.base_team1_ai_tier = clampi(max_enemy_ai_tier, 1, 5)
	_apply_commander_ai_takeover_to_params(world, params, cmd_hero_id)
	var setup: BattleSetup = BattleSetup.create_campaign_battle(
		world.registry,
		params,
		world.player.faction_id,
		team0_entries,
		primary_enemy.faction_id,
		team1_entries,
		false
	)
	setup.team_modifiers[0] = battle_bonuses.duplicate(true)
	world.apply_player_battle_colors(setup)
	var t0_disp: String = world.player.name_zh
	if ally_names.size() == 1:
		t0_disp = "%s · %s" % [world.player.name_zh, ally_names[0]]
	elif ally_names.size() > 1:
		t0_disp = "%s 等联军" % world.player.name_zh
	var t1_disp: String = primary_enemy.name_zh if enemy_names.size() <= 1 else ("%s 等%d部" % [enemy_names[0], enemy_names.size()])
	setup.team_display_names = {
		0: t0_disp,
		1: t1_disp,
	}
	world._apply_battle_size_and_reinforcements(setup, false)

	world.active_battle_context = {
		"mode": "join_battle",
		"army_battle": army_battle,
		"overworld_battle_id": ob.id,
		"player_side": my_side,
		"enemy_kind": primary_enemy.kind,
		"bandit_id": primary_enemy.id,
		"bandit_name_zh": "、".join(enemy_names),
		"bandit_template_id": primary_enemy.template_id,
		"bandit_region_faction": primary_enemy.faction_id,
		"bandit_loot_mult": enemy_loot_mult,
		"bandit_strength": enemy_strength,
		"player_strength": world.player.get_combat_strength(world.registry, world.hero_rules),
		"ally_ids": ally_ids,
		"enemy_ids": enemy_ids,
		"ally_name_zh": "、".join(ally_names),
		"ally_faction_id": ally_faction_id,
		"ally_factions": ally_factions.duplicate(true),
		"ally_strength": ally_strength,
		"has_caravan_ally": has_caravan_ally,
		"has_lord_ally": has_lord_ally,
		"player_groups": valid_p_groups.duplicate(true),
		"player_heroes": valid_hero_ids.duplicate(),
		"commander_hero_id": cmd_hero_id,
		"biome": params.biome,
	}
	return setup


func resolve_auto_join_battle(
	world: CampaignWorld,
	battle_id: String,
	player_groups_raw: Array[Dictionary],
	deployed_hero_ids_raw: Array[String] = [],
	commander_hero_id_raw: String = "",
	use_explicit_heroes: bool = false
) -> Dictionary:
	## Auto-resolve for player intervention in an active OverworldBattle using the shared BattleResult pipeline.
	var setup: BattleSetup = prepare_join_battle(
		world,
		battle_id,
		player_groups_raw,
		deployed_hero_ids_raw,
		commander_hero_id_raw,
		use_explicit_heroes
	)
	if setup == null:
		return {}
	return _execute_auto_resolve_setup(world, setup)


func apply_battle_result(world: CampaignWorld, result: BattleResult, player_retreated: bool = false) -> Dictionary:
	var ctx: Dictionary = world.active_battle_context.duplicate(true)
	var prev_initiator: String = world.encounter_initiator
	world.active_battle_context.clear()
	world.pending_encounter_bandit_id = ""
	world.pending_join_battle_id = ""
	world.retreat_failed_bandit_id = ""
	world.encounter_initiator = "player"
	world.stop_player()
	if result == null:
		return {}
	world.crown.battle_count += 1

	var is_join_battle: bool = (String(ctx.get("mode", "encounter")) == "join_battle")
	var defending_village: bool = bool(ctx.get("village_defense", false))
	var defense_village: CampaignSettlement = world.village_raids.defense_village(world, String(ctx["bandit_id"])) if defending_village else null
	var siege_id: String = String(ctx.get("siege_id", ""))
	var army_battle: bool = bool(ctx.get("army_battle", false))
	var mods: Dictionary = world.get_player_modifiers()
	var bandit_party: CampaignParty = world.get_ai_party(String(ctx.get("bandit_id", "")))
	var prisoners_before: int = world.player.get_total_prisoners() if world.player != null else 0
	world._battle_notes.clear()
	var player_won: bool = result.winner_team == 0 and not player_retreated
	var is_draw: bool = (result.winner_team == -1) and not player_retreated
	var effective_retreat: bool = player_retreated
	var squads: Dictionary = _aggregate_battle_squads(result)
	var heroes_res: Dictionary = _apply_hero_battle_results(world, squads["player_heroes"] as Array[Dictionary], player_won, effective_retreat, mods, is_draw)
	var losses: Dictionary = _apply_troop_battle_results(world, squads["player_units"] as Dictionary, bandit_party, player_won, effective_retreat, mods, army_battle, is_draw)
	if siege_id.is_empty():
		world.sieges.finish_relief(world, String(ctx.get("bandit_id", "")), player_won)
	var aftermath: Dictionary = _apply_enemy_battle_results(world, ctx, squads, losses, bandit_party, player_won, effective_retreat, mods, is_draw)
	var siege_ally_casualties: int = 0
	if not siege_id.is_empty():
		siege_ally_casualties = world.sieges.finish_assault(world, siege_id, squads, player_won)
	if defending_village:
		world.village_raids.finish_player_defense(world, String(ctx["bandit_id"]), player_won, defense_village)
	var ally_aftermath: Dictionary = {}
	if is_join_battle:
		ally_aftermath = _apply_allied_join_battle_aftermath(world, ctx, squads, player_won, effective_retreat, mods, is_draw)
	elif army_battle and siege_id.is_empty():
		ally_aftermath["ally_casualties"] = world.armies.apply_field_allies(world, squads, player_won)
		if bool(ctx.get("has_field_allies", false)):
			ally_aftermath["aid_msg_zh"] = "友军并肩参战，战利品与声望按参战比例分配。" if player_won else "友军同袍协同参战。"
	world.lord_relations.note_battle(world, squads, player_won, effective_retreat or is_draw, not siege_id.is_empty())

	# Learn-by-doing Army Command & Tactics skill XP from battle outcomes
	_award_battle_command_skill_xp(world, ctx, squads, losses, player_won, effective_retreat)
	world.kingdom_ops._cleanup_raid_militia(world)
	world._aggression_applied_for = ""
	world.intercept_target_id = ""
	world.join_side_override = ""

	# Bannerlord rule: walking off the battlefield does not end the encounter. The enemy is still on the map
	# next to us, so the player must fight on or buy the escape with a rearguard (no free "attack, then
	# instantly withdraw" escape). Draws are NOT retreats — neither side pursues (P1-11).
	var still_engaged: bool = false
	if effective_retreat and not is_draw and not is_join_battle and not defending_village and not bool(aftermath["regrouped"]):
		var foe: CampaignParty = world.get_ai_party(String(ctx.get("bandit_id", "")))
		if foe != null and foe.is_active_on_map() and foe.kind != "militia" and not foe.is_in_overworld_battle():
			var pv: Dictionary = get_retreat_preview(world, foe.id)
			if bool(pv.get("pursuit", false)) and not bool(pv.get("helpless", false)):
				still_engaged = true
				world.pending_encounter_bandit_id = foe.id
				world.retreat_failed_bandit_id = foe.id
				world.encounter_initiator = prev_initiator
				world._aggression_applied_for = foe.id # no second attack penalty for the same fight
				foe.pos = world.terrain.clamp_to_passable(world.player.pos + (foe.pos - world.player.pos).normalized() * 3.6) if foe.pos.distance_to(world.player.pos) > 0.05 else foe.pos
				world._log_event("撤出战场，但 %s 紧追不舍：必须再战，或留下断后部队才能脱身。" % foe.name_zh, "danger")
			else:
				world._log_event("%s 无意追击，战团撤出战场。" % foe.name_zh, "info")

	var mods_after: Dictionary = world.get_player_modifiers()
	world.last_debrief = {
		"victory": player_won,
		"retreated": effective_retreat,
		"draw": is_draw,
		"draw_msg_zh": "惨烈平局：双方均无力再战，各自脱离接触" if is_draw else "",
		"regrouped": aftermath["regrouped"],
		"regroup_town_zh": aftermath["regroup_town_zh"],
		"enemy_name_zh": String(ctx.get("bandit_name_zh", "盗匪")),
		"player_killed": losses["killed"],
		"player_wounded": losses["wounded"],
		"player_captured": losses["captured"],
		"player_deserted": losses["deserted"],
		"rescued_troops": aftermath["rescued_troops"],
		"enemy_casualties": squads["enemy_casualties"],
		"xp_total": int(heroes_res["xp"]) + int(losses["xp"]),
		"gold_loot": int(aftermath["gold_loot"]) + int(ally_aftermath.get("aid_bonus_gold", 0)),
		"captured_items": aftermath.get("captured_items", []),
		"captured_items_value": int(aftermath.get("captured_items_value", 0)),
		"lost_items": aftermath.get("lost_items", []),
		"prisoners_captured": aftermath["prisoners_captured"],
		"renown_gain": int(aftermath["renown_gain"]) + int(ally_aftermath.get("aid_bonus_renown", 0)),
		"bounty_msg": aftermath["bounty_msg"],
		"has_upgrades": world.player.has_any_upgradable_troops(world.registry, world.rules, mods_after),
		"has_hero_points": world.player.has_any_hero_progression_pending(world.skill_data),
		"hero_reports": heroes_res["reports"],
		"per_unit": losses["per_unit"],
		"is_allied_battle": is_join_battle or bool(ctx.get("has_field_allies", false)),
		"siege_id": siege_id,
		"ally_name_zh": String(ctx.get("ally_name_zh", "")),
		"ally_casualties": siege_ally_casualties + int(ally_aftermath.get("ally_casualties", 0)),
		"aid_bonus_gold": int(ally_aftermath.get("aid_bonus_gold", 0)),
		"aid_bonus_renown": int(ally_aftermath.get("aid_bonus_renown", 0)),
		"aid_relation_gain": int(ally_aftermath.get("aid_relation_gain", 0)),
		"aid_faction_name_zh": String(ally_aftermath.get("aid_faction_name_zh", "")),
		"aid_msg_zh": String(ally_aftermath.get("aid_msg_zh", "")),
		"kingdom_notes": world._battle_notes.duplicate(),
		"still_engaged": still_engaged,
	}
	world.crown.check_ending(world)
	if world.player != null:
		var prisoners_after: int = world.player.get_total_prisoners()
		if prisoners_before == 0 and prisoners_after > 0:
			var ransom_val: int = world.player.get_total_prisoner_ransom(world.registry, world.rules, mods_after)
			world.hints.notify("prisoners_gained", {"count": str(prisoners_after), "value": str(ransom_val)}, world)
		var total_after: int = world.player.get_total_troops()
		var wounded_after: int = world.player.get_wounded_troops()
		var wounded_ratio: float = float(wounded_after) / float(maxi(1, total_after)) if total_after > 0 else 0.0
		world.hints.notify("battle_returned", {
			"n": str(wounded_after),
			"total": str(total_after),
			"wounded_ratio": wounded_ratio,
		}, world)
	return world.last_debrief


func _apply_allied_join_battle_aftermath(
	world: CampaignWorld,
	ctx: Dictionary,
	squads: Dictionary,
	player_won: bool,
	player_retreated: bool,
	mods: Dictionary,
	is_draw: bool = false
) -> Dictionary:
	var ob_id: String = String(ctx.get("overworld_battle_id", ""))
	var ob: OverworldBattle = world.get_overworld_battle(ob_id)
	var ally_ids: Array = ctx.get("ally_ids", []) as Array
	var enemy_ids: Array = ctx.get("enemy_ids", []) as Array
	var ally_units_by_party: Dictionary = squads.get("ally_units_by_party", {}) as Dictionary
	var ally_heroes_by_party: Dictionary = squads.get("ally_heroes_by_party", {}) as Dictionary

	var total_ally_casualties: int = 0
	var ally_hero_ko_map: Dictionary = {} # party_id -> bool (prevents double apply_knockout on combined defeat)
	for aid_var in ally_ids:
		var aid: String = String(aid_var)
		var ally: CampaignParty = world.get_ai_party(aid)
		if ally == null:
			continue
		var a_units: Dictionary = ally_units_by_party.get(aid, {}) as Dictionary
		for uid_var in a_units.keys():
			var uid: String = String(uid_var)
			var cas_n: int = int((a_units[uid_var] as Dictionary).get("casualties", 0))
			if cas_n <= 0:
				continue
			total_ally_casualties += cas_n
			var wound_n: int = int(round(float(cas_n) * 0.45)) if player_won else int(round(float(cas_n) * 0.25))
			var kill_n: int = maxi(0, cas_n - wound_n)
			if kill_n > 0:
				ally.remove_troops(uid, kill_n, true)
			if wound_n > 0:
				ally.wound_troops(uid, wound_n)

		var a_heroes: Array = ally_heroes_by_party.get(aid, []) as Array
		for ah_var in a_heroes:
			var ah_res: Dictionary = ah_var as Dictionary
			var ah: CampaignHero = ally.get_hero(String(ah_res.get("hero_id", "")))
			if ah == null:
				continue
			ah.battles_fought += 1
			ah.total_kills += int(ah_res.get("kills", 0))
			if int(ah_res.get("casualties", 0)) > 0:
				if player_retreated or is_draw:
					# Defer apply_knockout to _finalize_overworld_battle so KO'd heroes neither count as strength nor get knocked out twice
					ah.hp_ratio = 0.0
				else:
					ah.apply_knockout(world.hero_rules, world.rng, 0.0)
					ally_hero_ko_map[aid] = true
			else:
				var hp_m: float = maxf(1.0, float(ah_res.get("max_hp", ah.get_computed_max_hp(world.hero_rules))))
				var hp_r: float = float(ah_res.get("hp_remaining", hp_m))
				ah.hp_ratio = clampf(hp_r / hp_m, 0.25, 1.0)
				if player_won:
					ah.add_xp(45 + int(ah_res.get("kills", 0)) * 20, world.hero_rules)

	var aid_bonus_gold: int = 0
	var aid_bonus_renown: int = 0
	var aid_rel_gain: int = 0
	var ally_fid: String = String(ctx.get("ally_faction_id", ""))
	var fdef: Dictionary = world.registry.get_faction(ally_fid)
	var ally_fac_zh: String = String(fdef.get("name_zh", ally_fid))
	var aid_msg_zh: String = ""

	if player_won:
		for aid_var in ally_ids:
			var ally: CampaignParty = world.get_ai_party(String(aid_var))
			if ally == null:
				continue
			if ally.kind == "lord" and ally.get_ready_troops() <= 0:
				world.overworld_battle_sim._defeat_lord(world, ally, bool(ally_hero_ko_map.get(ally.id, false)))
			else:
				world.overworld_battle_sim._finish_npc_battle_victory(world, ally)
		if ob != null:
			world.sieges.finish_overworld_relief(world, ob, String(ctx.get("player_side", "a")))
			world.overworld_battle_sim._remove_overworld_battle_by_id(world, ob.id)

		var has_car: bool = bool(ctx.get("has_caravan_ally", false))
		var has_lord: bool = bool(ctx.get("has_lord_ally", false))
		aid_bonus_gold = CampaignBattleRewards.aid_bonus_gold(world.rules, has_car, has_lord, float(mods.get("victory_gold_mult", 1.0)))
		aid_bonus_renown = CampaignBattleRewards.aid_bonus_renown(world.rules, has_car, has_lord, float(mods.get("renown_gain_mult", 1.0)))

		world.player.gold += aid_bonus_gold
		world.player.renown += aid_bonus_renown

		# Award relation to EVERY distinct aided faction according to its own aided caravans/lords
		var ally_factions_map: Dictionary = ctx.get("ally_factions", {}) as Dictionary
		if ally_factions_map.is_empty() and not ally_fid.is_empty():
			ally_factions_map = {ally_fid: {"has_caravan": has_car, "has_lord": has_lord}}
		var rel_notes: PackedStringArray = PackedStringArray()
		for fid_var in ally_factions_map.keys():
			var fid_s: String = String(fid_var)
			if fid_s.is_empty():
				continue
			var af_info: Dictionary = ally_factions_map[fid_var] as Dictionary
			var rel_delta: int = (8 if bool(af_info.get("has_caravan", false)) else 0) + (6 if bool(af_info.get("has_lord", false)) else 0)
			if rel_delta <= 0:
				continue
			var new_r: int = world.change_faction_relation(fid_s, rel_delta)
			aid_rel_gain += rel_delta
			var fname_s: String = String(world.registry.get_faction(fid_s).get("name_zh", fid_s))
			rel_notes.append("「%s」+%d（当前 %d）" % [fname_s, rel_delta, new_r])

		if not world.diplomacy.player_liege.is_empty() and ally_factions_map.has(world.diplomacy.player_liege):
			var m_pts: int = int(world.diplomacy.cfg("merit").get("join_battle_won", 6))
			world.kingdom_ops._add_merit(world, m_pts, "随%s军作战获胜" % String(world.registry.get_faction(world.diplomacy.player_liege).get("name_zh", "")))
		var morale_cap: float = world.get_player_morale_cap(mods)
		world.player.morale = clampf(world.player.morale + CampaignBattleRewards.aid_morale(world.rules), 0.0, morale_cap)
		world._grant_party_skill_xp("leadership", 10.0)
		if has_car:
			world._grant_party_skill_xp("trade", 8.0)

		var ally_label: String = String(ctx.get("ally_name_zh", "友军"))
		var kind_txt: String = "成功解围商队" if has_car else "驰援王国领主获胜"
		var rel_summary: String = ("，关系 " + "、".join(rel_notes)) if not rel_notes.is_empty() else ""
		aid_msg_zh = "%s（%s），获赠谢礼 %d 第纳尔、声望 +%d%s。" % [
			kind_txt, ally_label, aid_bonus_gold, aid_bonus_renown, rel_summary
		]
		world._log_event("联军助战：%s" % aid_msg_zh, "gold")
	elif player_retreated or is_draw:
		# Player pulled out or mutual stalemate: keep OverworldBattle alive if both sides still stand, else finalize cleanly
		for aid: String in ally_ids:
			var ally: CampaignParty = world.get_ai_party(aid)
			if ally != null and ally.get_ready_troops() <= 0:
				if ally.kind == "lord":
					world.overworld_battle_sim._defeat_lord(world, ally)
				else:
					world.overworld_battle_sim._finish_npc_battle_defeat(world, ally, null, false)
		var ob_still_open: bool = false
		if ob != null:
			world.overworld_battle_sim._prune_stale_battle_parties(world, ob)
			if ob.side_a_ids.is_empty() or ob.side_b_ids.is_empty() or world.overworld_battle_sim._get_battle_side_strength(world, ob.side_a_ids) <= 0.01 or world.overworld_battle_sim._get_battle_side_strength(world, ob.side_b_ids) <= 0.01:
				world.overworld_battle_sim._finalize_overworld_battle(world, ob)
			else:
				ob_still_open = true
		if is_draw:
			aid_msg_zh = "惨烈平局：双方均无力再战，各自脱离接触。"
		else:
			aid_msg_zh = "战团撤出混战，友军仍在原地与敌周旋。" if ob_still_open else "战团撤出后，前方战局随即分出胜负。"
	else:
		# Combined defeat: preserve surviving bandits & award caravan raid spoils consistently
		var lead_enemy: CampaignParty = null
		for eid_var in enemy_ids:
			var en: CampaignParty = world.get_ai_party(String(eid_var))
			if en != null and en.is_active_on_map():
				if lead_enemy == null:
					lead_enemy = en
				world.overworld_battle_sim._finish_npc_battle_victory(world, en)
		for aid_var in ally_ids:
			var aid_s: String = String(aid_var)
			var ally: CampaignParty = world.get_ai_party(aid_s)
			if ally == null:
				continue
			world.overworld_battle_sim._finish_npc_battle_defeat(world, ally, lead_enemy, bool(ally_hero_ko_map.get(aid_s, false)))
		if ob != null:
			world.sieges.finish_overworld_relief(world, ob, "b" if String(ctx.get("player_side", "a")) == "a" else "a")
			world.overworld_battle_sim._remove_overworld_battle_by_id(world, ob.id)
		aid_msg_zh = "联军失利，友军被迫溃退重整。"

	return {
		"ally_casualties": total_ally_casualties,
		"aid_bonus_gold": aid_bonus_gold,
		"aid_bonus_renown": aid_bonus_renown,
		"aid_relation_gain": aid_rel_gain,
		"aid_faction_name_zh": ally_fac_zh,
		"aid_msg_zh": aid_msg_zh,
	}


static func _aggregate_battle_squads(result: BattleResult) -> Dictionary:
	var enemy_casualties_total: int = 0
	var p_by_unit: Dictionary = {}
	var e_by_unit: Dictionary = {}
	var e_units_by_party: Dictionary = {}
	var p_hero_res: Array[Dictionary] = []
	var e_hero_res: Array[Dictionary] = []
	var e_heroes_by_party: Dictionary = {}
	var ally_units_by_party: Dictionary = {}
	var ally_heroes_by_party: Dictionary = {}

	for sq_res in result.squad_results:
		var team: int = int(sq_res.get("team", 0))
		var is_ally: bool = bool(sq_res.get("is_allied_ai", false))
		var owner_pid: String = String(sq_res.get("owner_party_id", ""))
		var is_h: bool = bool(sq_res.get("is_hero", false)) or not String(sq_res.get("hero_id", "")).is_empty()
		if is_h:
			if team == 0:
				if is_ally:
					if not ally_heroes_by_party.has(owner_pid):
						ally_heroes_by_party[owner_pid] = []
					(ally_heroes_by_party[owner_pid] as Array).append(sq_res)
				else:
					p_hero_res.append(sq_res)
			elif team == 1:
				e_hero_res.append(sq_res)
				if not owner_pid.is_empty():
					if not e_heroes_by_party.has(owner_pid):
						e_heroes_by_party[owner_pid] = []
					(e_heroes_by_party[owner_pid] as Array).append(sq_res)
				enemy_casualties_total += int(sq_res.get("casualties", 0))
			continue

		var uid: String = String(sq_res.get("unit_id", ""))
		var init_c: int = int(sq_res.get("initial", 0))
		var cas_c: int = clampi(int(sq_res.get("casualties", 0)), 0, init_c)
		var routed_c: int = clampi(int(sq_res.get("routed", 0)), 0, maxi(0, init_c - cas_c))
		var kills_c: int = int(sq_res.get("kills", 0))
		var xp_c: int = int(sq_res.get("xp", 0))

		if team == 0:
			if is_ally:
				if not ally_units_by_party.has(owner_pid):
					ally_units_by_party[owner_pid] = {}
				var pmap: Dictionary = ally_units_by_party[owner_pid] as Dictionary
				var arec: Dictionary = pmap.get(uid, {"deployed": 0, "casualties": 0, "kills": 0}) as Dictionary
				arec["deployed"] = int(arec["deployed"]) + init_c
				arec["casualties"] = int(arec["casualties"]) + cas_c
				arec["kills"] = int(arec["kills"]) + kills_c
				pmap[uid] = arec
				ally_units_by_party[owner_pid] = pmap
			else:
				var rec: Dictionary = p_by_unit.get(uid, {"deployed": 0, "casualties": 0, "routed": 0, "kills": 0, "xp": 0}) as Dictionary
				rec["deployed"] = int(rec["deployed"]) + init_c
				rec["casualties"] = int(rec["casualties"]) + cas_c
				rec["routed"] = int(rec["routed"]) + routed_c
				rec["kills"] = int(rec["kills"]) + kills_c
				rec["xp"] = int(rec["xp"]) + xp_c
				p_by_unit[uid] = rec
		elif team == 1:
			var erec: Dictionary = e_by_unit.get(uid, {"initial": 0, "casualties": 0}) as Dictionary
			erec["initial"] = int(erec["initial"]) + init_c
			erec["casualties"] = int(erec["casualties"]) + cas_c
			e_by_unit[uid] = erec
			if not owner_pid.is_empty():
				if not e_units_by_party.has(owner_pid):
					e_units_by_party[owner_pid] = {}
				var emap: Dictionary = e_units_by_party[owner_pid] as Dictionary
				var eprec: Dictionary = emap.get(uid, {"initial": 0, "casualties": 0}) as Dictionary
				eprec["initial"] = int(eprec["initial"]) + init_c
				eprec["casualties"] = int(eprec["casualties"]) + cas_c
				emap[uid] = eprec
				e_units_by_party[owner_pid] = emap
			enemy_casualties_total += cas_c
	return {
		"player_units": p_by_unit, "enemy_units": e_by_unit,
		"enemy_units_by_party": e_units_by_party,
		"player_heroes": p_hero_res, "enemy_heroes": e_hero_res,
		"enemy_heroes_by_party": e_heroes_by_party,
		"ally_units_by_party": ally_units_by_party,
		"ally_heroes_by_party": ally_heroes_by_party,
		"enemy_casualties": enemy_casualties_total,
	}


func _apply_hero_battle_results(
	world: CampaignWorld,
	p_hero_res: Array[Dictionary],
	player_won: bool,
	player_retreated: bool,
	mods: Dictionary,
	is_draw: bool = false
) -> Dictionary:
	var total_xp: int = 0
	var hero_reports: Array[Dictionary] = []
	var kia_mult: float = float(mods.get("companion_kia_mult", 1.0))

	for hres in p_hero_res:
		var hid: String = String(hres.get("hero_id", ""))
		var h: CampaignHero = world.player.get_hero(hid)
		if h == null:
			continue
		var h_kills: int = int(hres.get("kills", 0))
		var h_ko: bool = int(hres.get("casualties", 0)) > 0
		var hp_rem: float = float(hres.get("hp_remaining", h.get_computed_max_hp(world.hero_rules)))
		var hp_max: float = maxf(1.0, float(hres.get("max_hp", h.get_computed_max_hp(world.hero_rules))))

		h.battles_fought += 1
		h.total_kills += h_kills

		var h_xp: int = 0
		if player_retreated:
			h_xp = h_kills * 28
		elif player_won:
			h_xp = h_kills * 32 + 55
		elif is_draw:
			h_xp = h_kills * 26 + 20
		elif h_kills > 0 or h_ko:
			h_xp = h_kills * 24 + 20

		var outcome: String = "survived"
		var died_flag: bool = false
		var w_days: float = 0.0
		if h_ko:
			var ko_res: Dictionary = h.apply_knockout(world.hero_rules, world.rng, kia_mult)
			outcome = String(ko_res.get("outcome", "wounded"))
			died_flag = bool(ko_res.get("died", false))
			w_days = float(ko_res.get("wounded_days", 0.0))
			if died_flag:
				world.player.clear_roles_for_hero(h.id)
				world.player.battle_heroes_pref.erase(h.id)
				if world.player.battle_commander_hero_id == h.id:
					var ph_f: CampaignHero = world.player.get_player_hero()
					world.player.battle_commander_hero_id = ph_f.id if ph_f != null else ""
				world.record_chronicle("hero_died", "%s在战场上力竭阵亡。" % h.name_zh,
					["hero:" + h.id, world.chronicle_party_ref(world.player.id)])
				world._log_event("%s 带伤出战，力竭阵亡。" % h.name_zh, "danger")
			else:
				world._log_event("%s 重伤退出战斗，需休养约 %d 天。" % [h.name_zh, maxi(1, int(ceil(w_days)))], "warn")
		else:
			h.hp_ratio = clampf(hp_rem / hp_max, 0.20, 1.0)

		var base_lv_up: int = 0
		var skill_lv_up: int = 0
		if h.alive and h_xp > 0:
			base_lv_up = h.add_xp(h_xp, world.hero_rules)
			total_xp += h_xp
			# Learn-by-doing personal combat skill XP (Prowess / Riding / Ranged)
			var is_ranged_h: bool = (h.role == "archer" or h.role == "crossbowman" or h.role == "horse_archer")
			var combat_raw: float = float(h_kills) * 14.0 + (12.0 if player_won else (6.0 if not player_retreated else 0.0))
			if combat_raw > 0.0:
				var r_prow: Dictionary = world._grant_skill_xp_with_log(h, "prowess", combat_raw * (0.65 if is_ranged_h else 1.0))
				skill_lv_up += int(r_prow.get("hero_levels_gained", 0))
				if h.mounted:
					var r_rid: Dictionary = world._grant_skill_xp_with_log(h, "riding_combat", combat_raw * 0.55)
					skill_lv_up += int(r_rid.get("hero_levels_gained", 0))
				if is_ranged_h:
					var r_rng: Dictionary = world._grant_skill_xp_with_log(h, "ranged_command", combat_raw * 0.85)
					skill_lv_up += int(r_rng.get("hero_levels_gained", 0))
			if base_lv_up > 0:
				world._log_event("%s 升至 Lv.%d，获得专注点%s（按 C 分配）。" % [
					h.name_zh, h.level,
					"与属性点" if h.attribute_points > 0 else "",
				], "gold")
		var lv_up: int = base_lv_up + skill_lv_up

		hero_reports.append({
			"hero_id": h.id,
			"name_zh": h.name_zh,
			"is_player": h.is_player,
			"level": h.level,
			"kills": h_kills,
			"xp": h_xp,
			"levels_gained": lv_up,
			"outcome": outcome,
			"died": died_flag,
			"wounded_days": w_days,
			"hp_ratio": h.hp_ratio,
			"resilient": h.resilient,
		})

	for hi in range(world.player.heroes.size() - 1, -1, -1):
		if not world.player.heroes[hi].alive and not world.player.heroes[hi].is_player:
			world.player.clear_roles_for_hero(world.player.heroes[hi].id)
			world.player.heroes.remove_at(hi)
	return {"reports": hero_reports, "xp": total_xp}


func _apply_troop_battle_results(
	world: CampaignWorld,
	p_by_unit: Dictionary,
	bandit_party: CampaignParty,
	player_won: bool,
	player_retreated: bool,
	mods: Dictionary,
	protect_reserves: bool = false,
	is_draw: bool = false
) -> Dictionary:
	var total_killed: int = 0
	var total_wounded: int = 0
	var total_captured_by_enemy: int = 0
	var total_deserted: int = 0
	var total_xp: int = 0
	var per_unit_report: Array[Dictionary] = []

	var med_save_bonus: float = float(mods.get("wound_save_bonus", 0.0))
	var med_save_cap: float = float(mods.get("wound_save_cap", 0.82))
	var retreat_loss_mult: float = float(mods.get("retreat_loss_mult", 1.0))
	var troop_xp_mult: float = float(mods.get("battle_troop_xp_mult", 1.0))
	var cav_xp_mult: float = float(mods.get("battle_cavalry_xp_mult", 1.0))
	var defeated_flag: bool = (not player_won and not player_retreated and not is_draw)
	var draw_cfg: Dictionary = world.rules.get("battle_draw", {}) as Dictionary
	var draw_loss_mult: float = clampf(float(draw_cfg.get("loss_mult", 0.5)), 0.0, 1.0)
	## Troops left in camp (never deployed), measured BEFORE any battle losses are applied, so the
	## camp-overrun roll on defeat never re-rolls battle-wounded survivors nor miscounts breakout losses.
	var camp_by_unit: Dictionary = {}

	for uid_var in p_by_unit.keys():
		var uid: String = String(uid_var)
		var rec: Dictionary = p_by_unit[uid] as Dictionary
		var udef: Dictionary = world.registry.get_unit(uid)
		var dep_n: int = int(rec["deployed"])
		var cas: int = int(rec["casualties"])
		var routed_n: int = int(rec["routed"])
		var kills_u: int = int(rec["kills"])
		var tier_u: int = int(udef.get("tier", 1))
		camp_by_unit[uid] = maxi(0, int(world.player.get_troop_stack(uid).get("count", 0)) - dep_n)

		var xp_gain: int = int(rec["xp"])
		if player_retreated:
			xp_gain = kills_u * (20 + tier_u * 4)
		elif not player_won and kills_u <= 0 and cas <= 0:
			xp_gain = 0
		if xp_gain > 0:
			var eff_xp_m: float = troop_xp_mult * (cav_xp_mult if bool(udef.get("mounted", false)) else 1.0)
			xp_gain = maxi(1, int(round(float(xp_gain) * eff_xp_m)))

		var armor: float = float(udef.get("armor", 10.0))
		var base_wound_c: float = (0.36 if defeated_flag else (0.42 if is_draw else 0.48)) + armor * 0.0045 + med_save_bonus
		var wound_chance: float = clampf(base_wound_c, 0.34, med_save_cap)

		var wounded_n: int = 0
		var killed_n: int = 0
		for _k in range(cas):
			if world.rng.randf() < wound_chance:
				wounded_n += 1
			else:
				killed_n += 1

		var ready_now: int = world.player.get_ready_count_for(uid)
		var clamped_total_loss: int = mini(cas, ready_now)
		if clamped_total_loss < cas:
			wounded_n = mini(wounded_n, clamped_total_loss)
			killed_n = clamped_total_loss - wounded_n

		if killed_n > 0:
			world.player.remove_troops(uid, killed_n, true)
		if wounded_n > 0:
			world.player.wound_troops(uid, wounded_n)

		var captured_u: int = 0
		var deserted_u: int = 0
		var surv_deployed: int = maxi(0, dep_n - cas)
		var avail_for_loss: int = mini(surv_deployed, world.player.get_ready_count_for(uid))
		if defeated_flag and avail_for_loss > 0:
			var cap_p: float = 0.45 * retreat_loss_mult
			var des_p: float = 0.25 * retreat_loss_mult
			var breakout_wounded: int = 0
			for _s_i in range(avail_for_loss):
				var r_f: float = world.rng.randf()
				if r_f < cap_p:
					captured_u += 1
				elif r_f < cap_p + des_p:
					deserted_u += 1
				elif r_f < cap_p + des_p + 0.16:
					breakout_wounded += 1
			if captured_u + deserted_u > 0:
				world.player.remove_troops(uid, captured_u + deserted_u, true)
			if captured_u > 0 and bandit_party != null:
				bandit_party.add_prisoners(uid, captured_u, 40, "player")
			if breakout_wounded > 0:
				wounded_n += world.player.wound_troops(uid, breakout_wounded)
		elif is_draw and avail_for_loss > 0:
			# Mutual stalemate (P1-11): neither side controls the field to pursue or take prisoners;
			# apply half of normal defeat straggler/exhaustion losses without camp overrun.
			var d_des_p: float = 0.25 * draw_loss_mult * retreat_loss_mult
			var d_wnd_p: float = 0.16 * draw_loss_mult
			var draw_wounded: int = 0
			for _d_i in range(avail_for_loss):
				var dr: float = world.rng.randf()
				if dr < d_des_p:
					deserted_u += 1
				elif dr < d_des_p + d_wnd_p:
					draw_wounded += 1
			if deserted_u > 0:
				world.player.remove_troops(uid, deserted_u, true)
			if draw_wounded > 0:
				wounded_n += world.player.wound_troops(uid, draw_wounded)
		elif player_retreated and avail_for_loss > 0:
			var routed_pool: int = mini(routed_n, avail_for_loss)
			var r_cap_p: float = 0.25 * retreat_loss_mult
			var r_des_p: float = 0.15 * retreat_loss_mult
			for _r_i in range(routed_pool):
				var rr: float = world.rng.randf()
				if rr < r_cap_p:
					captured_u += 1
				elif rr < r_cap_p + r_des_p:
					deserted_u += 1
			if captured_u + deserted_u > 0:
				world.player.remove_troops(uid, captured_u + deserted_u, true)
			if captured_u > 0 and bandit_party != null:
				bandit_party.add_prisoners(uid, captured_u, 40, "player")

		if xp_gain > 0:
			world.player.add_xp(uid, xp_gain, world.registry, world.rules)

		total_killed += killed_n
		total_wounded += wounded_n
		total_captured_by_enemy += captured_u
		total_deserted += deserted_u
		total_xp += xp_gain
		per_unit_report.append({
			"unit_id": uid,
			"name_zh": String(udef.get("name_zh", uid)),
			"deployed": dep_n,
			"killed": killed_n,
			"wounded": wounded_n,
			"captured": captured_u,
			"deserted": deserted_u,
			"kills": kills_u,
			"xp": xp_gain,
		})

	if defeated_flag and not protect_reserves:
		var snapshot_troops: Array[Dictionary] = world.player.troops.duplicate(true)
		var camp_cap_p: float = 0.30 * retreat_loss_mult
		var camp_des_p: float = 0.18 * retreat_loss_mult
		for st in snapshot_troops:
			var r_uid: String = String(st.get("unit_id", ""))
			var cur_cnt: int = int(st.get("count", 0))
			var camp_cnt: int = mini(cur_cnt, int(camp_by_unit.get(r_uid, cur_cnt)))
			if camp_cnt <= 0:
				continue
			var camp_cap: int = 0
			var camp_des: int = 0
			for _ci in range(camp_cnt):
				var rc: float = world.rng.randf()
				if rc < camp_cap_p:
					camp_cap += 1
				elif rc < camp_cap_p + camp_des_p:
					camp_des += 1
			if camp_cap + camp_des > 0:
				world.player.remove_troops(r_uid, camp_cap + camp_des, false)
				total_captured_by_enemy += camp_cap
				total_deserted += camp_des
				if camp_cap > 0 and bandit_party != null:
					bandit_party.add_prisoners(r_uid, camp_cap, 40, "player")
	return {
		"killed": total_killed, "wounded": total_wounded,
		"captured": total_captured_by_enemy, "deserted": total_deserted,
		"xp": total_xp, "per_unit": per_unit_report,
	}


func _apply_enemy_battle_results(
	world: CampaignWorld,
	ctx: Dictionary,
	squads: Dictionary,
	losses: Dictionary,
	bandit_party: CampaignParty,
	player_won: bool,
	player_retreated: bool,
	mods: Dictionary,
	is_draw: bool = false
) -> Dictionary:
	var is_join_battle: bool = (String(ctx.get("mode", "encounter")) == "join_battle")
	var bandit_id: String = String(ctx.get("bandit_id", ""))
	var bandit_name: String = String(ctx.get("bandit_name_zh", "盗匪"))
	var e_by_unit: Dictionary = squads["enemy_units"] as Dictionary
	var e_units_by_party: Dictionary = squads.get("enemy_units_by_party", {}) as Dictionary
	var e_hero_res: Array[Dictionary] = squads["enemy_heroes"] as Array[Dictionary]
	var e_heroes_by_party: Dictionary = squads.get("enemy_heroes_by_party", {}) as Dictionary
	var total_killed: int = int(losses["killed"])
	var total_wounded: int = int(losses["wounded"])
	var total_captured_by_enemy: int = int(losses["captured"])
	var total_deserted: int = int(losses["deserted"])

	var gold_loot: int = 0
	var captured_prisoners: int = 0
	var rescued_troops: int = 0
	var renown_gain: int = 0
	var bounty_msg: String = ""
	var regrouped: bool = false
	var regroup_town_zh: String = ""
	var captured_items: Array[Dictionary] = []
	var captured_items_value: int = 0
	var lost_items: Array[Dictionary] = []

	if player_won:
		var l_mult: float = float(ctx.get("bandit_loot_mult", 1.0))
		var gold_mult: float = float(mods.get("victory_gold_mult", 1.0))
		var army_field: bool = bool(ctx.get("army_field_enemy", false))
		var enemy_tier_sum: int = 0
		var defeated_tier_sum: int = 0
		var mounted_defeated: int = 0
		var max_pris: int = world.player.get_prisoner_limit(world.rules, mods)
		var cap_chance: float = CampaignBattleRewards.prisoner_capture_chance(world.rules, float(mods.get("prisoner_capture_bonus", 0.0)))

		for e_uid_var in e_by_unit.keys():
			var e_uid: String = String(e_uid_var)
			var erec: Dictionary = e_by_unit[e_uid] as Dictionary
			var e_init: int = int(erec["initial"])
			var e_udef: Dictionary = world.registry.get_unit(e_uid)
			var e_tier: int = int(e_udef.get("tier", 1))
			enemy_tier_sum += e_tier * e_init
			# Army field battles only overrun the soldiers actually beaten; elsewhere the whole force falls.
			var e_defeated: int = int(erec["casualties"]) if army_field else e_init
			defeated_tier_sum += e_tier * e_defeated
			if bool(e_udef.get("mounted", false)):
				mounted_defeated += e_defeated

			var cap_n: int = 0
			for _m in range(e_defeated):
				if world.rng.randf() < cap_chance:
					cap_n += 1
			if cap_n > 0:
				captured_prisoners += world.player.add_prisoners(e_uid, cap_n, max_pris)

		var has_boss: bool = not e_hero_res.is_empty()

		var defeated: Array[CampaignParty] = []
		if bool(ctx.get("army_field_enemy", false)):
			for ep: CampaignParty in world.armies.field_enemy_parties(world, squads):
				defeated.append(ep)
			if bandit_party != null and bandit_party.get_ready_troops() == 0 and not defeated.has(bandit_party):
				defeated.append(bandit_party)
		elif is_join_battle:
			for eid: String in (ctx.get("enemy_ids", []) as Array):
				var ep: CampaignParty = world.get_ai_party(eid)
				if ep != null:
					defeated.append(ep)
		elif bandit_party != null:
			defeated.append(bandit_party)

		var p_cap: int = world.player.get_party_limit(world.rules, mods)
		var released_rescued: int = 0
		var released_hostile_prisoners: int = 0
		for ep in defeated:
			if ep.prisoners.is_empty():
				continue
			for pr in ep.prisoners:
				var pr_uid: String = String(pr.get("unit_id", ""))
				var pr_cnt: int = int(pr.get("count", 0))
				if pr_uid.is_empty() or pr_cnt <= 0:
					continue
				var pr_origin: String = String(pr.get("origin", ""))
				var pr_udef: Dictionary = world.registry.get_unit(pr_uid)
				var pr_faction: String = String(pr_udef.get("faction", ""))
				var is_hostile_captive: bool = (pr_origin != "player") and (
					pr_faction == "outlaws" or world.is_faction_hostile_to_player(pr_faction)
				)
				if is_hostile_captive:
					var taken_p: int = world.player.add_prisoners(pr_uid, pr_cnt, max_pris)
					captured_prisoners += taken_p
					released_hostile_prisoners += maxi(0, pr_cnt - taken_p)
				else:
					var free_slots: int = maxi(0, p_cap - world.player.get_total_troops())
					var rescue_n: int = mini(pr_cnt, free_slots)
					if rescue_n > 0:
						world.player.clamp_troop_xp(pr_uid, world.registry, world.rules)
						world.player.add_troops(pr_uid, rescue_n, 0, 0)
						rescued_troops += rescue_n
					released_rescued += maxi(0, pr_cnt - rescue_n)
			ep.prisoners.clear()
		if released_rescued > 0:
			world._log_event("战团编制已满，另有 %d 名获救士兵就地遣返离去。" % released_rescued, "info")
		if released_hostile_prisoners > 0:
			world._log_event("俘虏押解上限已满，另有 %d 名敌方俘虏就地释放。" % released_hostile_prisoners, "info")

		# Victory rewards (data: rules.battle_rewards): a modest purse of direct gold plus battlefield spoils
		# (regional goods / rations / mounts) on top of whatever the defeated parties actually carried.
		# In allied join or field-reinforcement battles the player takes their fair strength share.
		var has_allies: bool = is_join_battle or bool(ctx.get("has_field_allies", false))
		var p_str_ctx: float = maxf(40.0, float(ctx.get("player_strength", 100.0)))
		var ally_str_ctx: float = maxf(0.0, float(ctx.get("ally_strength", 0.0))) if has_allies else 0.0
		var combined_str: float = maxf(40.0, p_str_ctx + ally_str_ctx)
		var loot_share: float = clampf(p_str_ctx / combined_str, 0.30, 1.0) if has_allies else 1.0
		gold_loot = CampaignBattleRewards.purse_gold(world.rules, enemy_tier_sum, l_mult, has_boss, loot_share, gold_mult)
		world.player.gold += gold_loot

		var ratio: float = float(ctx.get("bandit_strength", 100.0)) / combined_str
		renown_gain = CampaignBattleRewards.victory_renown(world.rules, ratio, has_boss, loot_share, float(mods.get("renown_gain_mult", 1.0)))
		world.player.renown += renown_gain
		var morale_cap: float = world.get_player_morale_cap(mods)
		world.player.morale = clampf(world.player.morale + CampaignBattleRewards.victory_morale(world.rules), 0.0, morale_cap)

		var item_capture_prob: float = CampaignBattleRewards.inventory_capture_chance(world.rules, loot_share)
		var captured_map: Dictionary = {} # item_id -> int
		for ep in defeated:
			var got_ep: Array[Dictionary] = _loot_party_inventory(world, world.player, ep, item_capture_prob)
			for g_it in got_ep:
				var gid: String = String(g_it.get("item_id", ""))
				captured_map[gid] = int(captured_map.get(gid, 0)) + int(g_it.get("count", 0))
		var spoils_budget: float = CampaignBattleRewards.spoils_budget(world.rules, defeated_tier_sum, l_mult, loot_share, gold_mult)
		var spoils: Dictionary = CampaignBattleRewards.roll_spoils(world, spoils_budget, _spoils_region_faction(world, ctx, e_by_unit), mounted_defeated)
		_grant_spoils_to_player(world, spoils)
		for sid_var in spoils.keys():
			var sid: String = String(sid_var)
			captured_map[sid] = int(captured_map.get(sid, 0)) + int(spoils[sid_var])
		captured_items = _build_item_summary_array(world, captured_map)
		captured_items_value = CampaignBattleRewards.estimate_sale_value(world.item_catalog, captured_map)

		for ep: CampaignParty in defeated:
			var was_bandit: bool = ep.kind == "bandit"
			world.kingdom_ops._defeat_party_after_player_battle(world, ep)
			if was_bandit:
				var progress: String = world._check_bounty_progress(ep.faction_id, ep.template_id)
				if not progress.is_empty():
					bounty_msg = progress

		var rescue_tag: String = ("，解救被俘士兵 %d 人" % rescued_troops) if rescued_troops > 0 else ""
		var items_s: String = _format_captured_items_zh(world, captured_items, 4)
		var items_tag: String = ("，缴获物资 %s（约值 %d 第纳尔）" % [items_s, captured_items_value]) if not items_s.is_empty() else ""
		world._log_event("击败 %s，缴获 %d 第纳尔%s，俘虏 %d 人%s，声望 +%d。" % [
			bandit_name, gold_loot, items_tag, captured_prisoners, rescue_tag, renown_gain
		], "gold")
	else:
		if is_join_battle:
			var enemy_ids_arr: Array = ctx.get("enemy_ids", []) as Array
			for eid_var in enemy_ids_arr:
				var eid_s: String = String(eid_var)
				var ep: CampaignParty = world.get_ai_party(eid_s)
				if ep == null:
					continue
				var ep_units: Dictionary = e_units_by_party.get(eid_s, {}) as Dictionary
				for e_uid_var in ep_units.keys():
					var e_uid: String = String(e_uid_var)
					var e_cas: int = int((ep_units[e_uid_var] as Dictionary).get("casualties", 0))
					if e_cas > 0:
						ep.remove_troops(e_uid, e_cas, true)
				for eh_var in (e_heroes_by_party.get(eid_s, []) as Array):
					var eh_res: Dictionary = eh_var as Dictionary
					var eh_id: String = String(eh_res.get("hero_id", ""))
					if int(eh_res.get("casualties", 0)) > 0 and ep.kind != "bandit":
						var ko_h: CampaignHero = ep.get_hero(eh_id)
						if ko_h != null:
							ko_h.hp_ratio = 0.0
					elif int(eh_res.get("casualties", 0)) > 0:
						var removed_boss: bool = false
						for bi in range(ep.heroes.size() - 1, -1, -1):
							if ep.heroes[bi].id == eh_id:
								ep.heroes.remove_at(bi)
								removed_boss = true
						if removed_boss and ep.heroes.is_empty():
							ep.name_zh = ep.name_zh.replace("【匪首】", "")
							ep.loot_mult = maxf(1.0, ep.loot_mult / 1.35)
					else:
						var eh_obj: CampaignHero = ep.get_hero(eh_id)
						if eh_obj != null:
							var eh_max: float = maxf(1.0, float(eh_res.get("max_hp", eh_obj.get_computed_max_hp(world.hero_rules))))
							var eh_rem: float = float(eh_res.get("hp_remaining", eh_max))
							eh_obj.hp_ratio = clampf(eh_rem / eh_max, 0.20, 1.0)
				if ep.kind != "bandit" and ep.get_ready_troops() <= 0:
					world.overworld_battle_sim._finish_npc_battle_defeat(world, ep, null, false)
					if ep == bandit_party:
						bandit_party = null
				elif ep.get_total_troops() <= 0 and ep.get_living_heroes().is_empty():
					if ep.kind == "bandit":
						world.quests.on_party_defeated(world, ep.id, "bandit", ep.faction_id, world.get_current_day())
						var b_prog_j: String = world._check_bounty_progress(ep.faction_id, ep.template_id)
						if not b_prog_j.is_empty():
							bounty_msg = b_prog_j
					world.npc_sim._remove_bandit_by_id(world, eid_s)
					if ep == bandit_party:
						bandit_party = null
				elif not player_retreated:
					ep.encounter_cooldown = 5.0
		elif bool(ctx.get("army_field_enemy", false)):
			var enemies: Array[CampaignParty] = world.armies.field_enemy_parties(world, squads)
			world.armies.apply_field_enemies(world, squads)
			var surviving_lead: CampaignParty = null
			for ep: CampaignParty in enemies:
				if ep.is_active_on_map():
					if not player_retreated:
						ep.encounter_cooldown = 5.0
					if surviving_lead == null or ep == bandit_party:
						surviving_lead = ep
			bandit_party = surviving_lead
		elif bandit_party != null:
			for e_uid_var in e_by_unit.keys():
				var e_uid: String = String(e_uid_var)
				var erec: Dictionary = e_by_unit[e_uid] as Dictionary
				var e_cas: int = int(erec["casualties"])
				if e_cas > 0:
					bandit_party.remove_troops(e_uid, e_cas, true)
			for eh_res in e_hero_res:
				var eh_id: String = String(eh_res.get("hero_id", ""))
				if int(eh_res.get("casualties", 0)) > 0 and bandit_party.kind != "bandit":
					var ko_h2: CampaignHero = bandit_party.get_hero(eh_id)
					if ko_h2 != null:
						ko_h2.hp_ratio = 0.0
				elif int(eh_res.get("casualties", 0)) > 0:
					var removed_boss: bool = false
					for bi in range(bandit_party.heroes.size() - 1, -1, -1):
						if bandit_party.heroes[bi].id == eh_id:
							bandit_party.heroes.remove_at(bi)
							removed_boss = true
					if removed_boss and bandit_party.heroes.is_empty():
						bandit_party.name_zh = bandit_party.name_zh.replace("【匪首】", "")
						bandit_party.loot_mult = maxf(1.0, bandit_party.loot_mult / 1.35)
				else:
					var eh_obj: CampaignHero = bandit_party.get_hero(eh_id)
					if eh_obj != null:
						var eh_max: float = maxf(1.0, float(eh_res.get("max_hp", eh_obj.get_computed_max_hp(world.hero_rules))))
						var eh_rem: float = float(eh_res.get("hp_remaining", eh_max))
						eh_obj.hp_ratio = clampf(eh_rem / eh_max, 0.20, 1.0)
			if bandit_party.kind != "bandit" and bandit_party.kind != "militia" and bandit_party.get_ready_troops() <= 0:
				world.overworld_battle_sim._finish_npc_battle_defeat(world, bandit_party, null, false)
				bandit_party = null
			elif bandit_party.get_total_troops() <= 0 and bandit_party.get_living_heroes().is_empty():
				if bandit_party.kind == "bandit":
					world.quests.on_party_defeated(world, bandit_party.id, "bandit", bandit_party.faction_id, world.get_current_day())
					var b_prog_s: String = world._check_bounty_progress(bandit_party.faction_id, bandit_party.template_id)
					if not b_prog_s.is_empty():
						bounty_msg = b_prog_s
				world.npc_sim._remove_bandit_by_id(world, bandit_id)
				bandit_party = null
			else:
				bandit_party.encounter_cooldown = 5.0

		world.player.encounter_cooldown = 4.8
		var draw_morale_pen: float = float((world.rules.get("battle_draw", {}) as Dictionary).get("morale_penalty", 4.0))
		world.player.morale = world._morale_after_penalty(draw_morale_pen if is_draw else (4.5 if player_retreated else 11.0), 8.0)

		# On full defeat (not orderly retreat or mutual draw), victorious bandit loots a portion of baggage food/trade goods
		if not player_retreated and not is_draw and bandit_party != null:
			lost_items = _loot_party_inventory(world, bandit_party, world.player, 0.25, 1, true)

		if world.player.get_total_troops() <= 0:
			regrouped = true
			var safe_town: CampaignSettlement = world._find_nearest_town(world.player.pos, true)
			if safe_town != null:
				regroup_town_zh = safe_town.name_zh
				world.player.pos = world.terrain.clamp_to_passable(safe_town.pos + Vector2(0.0, 5.0))
				world.player.target_pos = world.player.pos
			var bcfg: Dictionary = world.rules.get("bailout", {}) as Dictionary
			var cd_days: int = maxi(0, int(bcfg.get("cooldown_days", 7)))
			var cur_day: int = world.get_current_day()
			if (cur_day - world.last_bailout_day) >= cd_days:
				world.last_bailout_day = cur_day
				var b_troops: int = maxi(1, int(bcfg.get("troop_count", 4)))
				var b_wounded: int = clampi(int(bcfg.get("troop_wounded", 2)), 0, b_troops)
				var b_gold: int = maxi(0, int(bcfg.get("min_gold", 120)))
				var t1_uid: String = CampaignSettlement._find_faction_t1_unit(world.registry, world.player.faction_id)
				world.player.add_troops(t1_uid, b_troops, b_wounded, 0)
				world.player.gold = maxi(world.player.gold, b_gold)
				world._log_event("战团溃败，你率部突围至 %s 附近，收拢 %d 名残部（%d 人被俘）。" % [
					regroup_town_zh if not regroup_town_zh.is_empty() else "附近城镇",
					b_troops,
					total_captured_by_enemy,
				], "danger")
			else:
				var remain_d: int = maxi(1, cd_days - (cur_day - world.last_bailout_day))
				world._log_event("战团再次全军覆没，主帅孤身突围至 %s 附近（收拢残部冷却中，%d 天后可再获援助；%d 人被敌俘虏）。" % [
					regroup_town_zh if not regroup_town_zh.is_empty() else "附近城镇",
					remain_d,
					total_captured_by_enemy,
				], "danger")
		else:
			if is_join_battle:
				var ob_ref: OverworldBattle = world.get_overworld_battle(String(ctx.get("overworld_battle_id", "")))
				var anchor: Vector2 = ob_ref.pos if ob_ref != null else (bandit_party.pos if bandit_party != null else world.player.pos)
				var sep_j: Vector2 = (world.player.pos - anchor).normalized() if world.player.pos.distance_to(anchor) > 0.05 else Vector2(0.0, 1.0)
				world.player.pos = world.terrain.clamp_to_passable(anchor + sep_j * 3.8)
				world.player.target_pos = world.player.pos
			elif bandit_party != null:
				var sep: Vector2 = (world.player.pos - bandit_party.pos).normalized() if world.player.pos.distance_to(bandit_party.pos) > 0.05 else Vector2(0.0, 1.0)
				world.player.pos = world.terrain.clamp_to_passable(world.player.pos + sep * 3.2)
				world.player.target_pos = world.player.pos
				bandit_party.pos = world.terrain.clamp_to_passable(bandit_party.pos - sep * 2.4)
			var loss_extra: String = ""
			if total_captured_by_enemy > 0 or total_deserted > 0:
				loss_extra = "，被俘 %d、逃散 %d" % [total_captured_by_enemy, total_deserted]
			var lost_s: String = _format_captured_items_zh(world, lost_items, 3)
			if not lost_s.is_empty():
				loss_extra += "，被劫物资 %s" % lost_s
			if is_draw:
				world._log_event("惨烈平局：与 %s 双方均无力再战，各自脱离接触（阵亡 %d、负伤 %d%s）。" % [
					bandit_name, total_killed, total_wounded, loss_extra
				], "warn")
			else:
				world._log_event("%s：与 %s 交战阵亡 %d、负伤 %d%s。" % [
					"撤出战场" if player_retreated else "战败突围",
					bandit_name, total_killed, total_wounded, loss_extra
				], "warn")
	return {
		"gold_loot": gold_loot, "prisoners_captured": captured_prisoners,
		"rescued_troops": rescued_troops, "renown_gain": renown_gain, "bounty_msg": bounty_msg,
		"regrouped": regrouped, "regroup_town_zh": regroup_town_zh,
		"captured_items": captured_items, "captured_items_value": captured_items_value, "lost_items": lost_items,
	}


static func _diminishing_battle_xp(count: float, base_per_unit: float, soft_knee: float) -> float:
	if count <= 0.0 or base_per_unit <= 0.0:
		return 0.0
	if count <= soft_knee:
		return count * base_per_unit
	return (soft_knee + sqrt((count - soft_knee) * soft_knee) * 0.75) * base_per_unit


func _award_battle_command_skill_xp(
	world: CampaignWorld,
	ctx: Dictionary,
	squads: Dictionary,
	losses: Dictionary,
	player_won: bool,
	player_retreated: bool
) -> void:
	var leader: CampaignHero = world.player.get_player_hero()
	var living: Array[CampaignHero] = world.player.get_living_heroes()
	var p_by_unit: Dictionary = squads["player_units"] as Dictionary
	var inf_kills: int = 0
	var cav_kills: int = 0
	var rng_kills: int = 0
	for uid_var in p_by_unit.keys():
		var uid: String = String(uid_var)
		var udef: Dictionary = world.registry.get_unit(uid)
		var kills_u: int = int((p_by_unit[uid] as Dictionary).get("kills", 0))
		if kills_u <= 0:
			continue
		var role: String = String(udef.get("role", ""))
		if bool(udef.get("mounted", false)):
			cav_kills += kills_u
		if int(udef.get("ammo", 0)) > 0 or int(udef.get("thrown_ammo", 0)) > 0:
			rng_kills += kills_u
		if role == "levy" or role == "shield_infantry" or role == "pikeman":
			inf_kills += kills_u

	if inf_kills > 0:
		var inf_xp: float = _diminishing_battle_xp(float(inf_kills), 2.6, 25.0)
		world._grant_skill_xp_with_log(leader, "infantry_tactics", inf_xp)
		var inf_cap: CampaignHero = SkillSystem._best_hero_for_skill(living, "infantry_tactics", leader)
		if inf_cap != null and inf_cap != leader:
			world._grant_skill_xp_with_log(inf_cap, "infantry_tactics", inf_xp)
	if cav_kills > 0:
		var cav_xp: float = _diminishing_battle_xp(float(cav_kills), 2.6, 25.0)
		world._grant_skill_xp_with_log(leader, "riding_combat", cav_xp)
		var rid_cap: CampaignHero = SkillSystem._best_hero_for_skill(living, "riding_combat", leader)
		if rid_cap != null and rid_cap != leader:
			world._grant_skill_xp_with_log(rid_cap, "riding_combat", cav_xp)
	if rng_kills > 0:
		var rng_xp: float = _diminishing_battle_xp(float(rng_kills), 2.6, 25.0)
		world._grant_skill_xp_with_log(leader, "ranged_command", rng_xp)
		var rng_cap: CampaignHero = SkillSystem._best_hero_for_skill(living, "ranged_command", leader)
		if rng_cap != null and rng_cap != leader:
			world._grant_skill_xp_with_log(rng_cap, "ranged_command", rng_xp)

	var total_e_cas: int = int(squads.get("enemy_casualties", 0))
	var eff_e_cas: float = _diminishing_battle_xp(float(total_e_cas), 1.0, 35.0)
	var b_str: float = float(ctx.get("bandit_strength", 100.0))
	var ally_str_xp: float = maxf(0.0, float(ctx.get("ally_strength", 0.0))) if String(ctx.get("mode", "encounter")) == "join_battle" else 0.0
	var p_str: float = maxf(40.0, float(ctx.get("player_strength", 100.0)) + ally_str_xp)
	var outnumbered_mult: float = clampf(b_str / p_str, 0.75, 2.2)
	if player_won:
		world._grant_party_skill_xp("tactics", (10.0 + eff_e_cas * 0.9) * outnumbered_mult)
		world._grant_party_skill_xp("leadership", 8.0 + eff_e_cas * 0.6)
	elif player_retreated and total_e_cas > 0:
		world._grant_party_skill_xp("tactics", 3.5 + eff_e_cas * 0.4)
	elif total_e_cas > 0:
		world._grant_party_skill_xp("tactics", 5.0 + eff_e_cas * 0.5)

	var saved_wounded: int = int(losses.get("wounded", 0))
	if saved_wounded > 0:
		world._grant_skill_xp_with_log(world.player.get_role_holder("surgeon"), "medicine", _diminishing_battle_xp(float(saved_wounded), 4.6, 20.0))


func resolve_auto_battle(
	world: CampaignWorld,
	bandit_id: String,
	player_groups_raw: Array[Dictionary],
	deployed_hero_ids_raw: Array[String] = [],
	commander_hero_id_raw: String = "",
	use_explicit_heroes: bool = false
) -> Dictionary:
	## Fast "坐镇指挥" auto-resolve using the exact same BattleResult -> apply_battle_result pipeline.
	var setup: BattleSetup = prepare_encounter_battle(
		world,
		bandit_id,
		player_groups_raw,
		deployed_hero_ids_raw,
		commander_hero_id_raw,
		use_explicit_heroes
	)
	if setup == null:
		return {}
	return _execute_auto_resolve_setup(world, setup)


func prepare_siege_assault(
	world: CampaignWorld,
	siege_id: String,
	player_groups_raw: Array[Dictionary] = [],
	deployed_hero_ids_raw: Array[String] = [],
	commander_hero_id_raw: String = "",
	use_explicit_heroes: bool = false
) -> BattleSetup:
	return world.sieges.prepare_assault(world, siege_id, player_groups_raw, deployed_hero_ids_raw, commander_hero_id_raw, use_explicit_heroes)


func resolve_auto_siege(
	world: CampaignWorld,
	siege_id: String,
	player_groups_raw: Array[Dictionary] = [],
	deployed_hero_ids_raw: Array[String] = [],
	commander_hero_id_raw: String = "",
	use_explicit_heroes: bool = false
) -> Dictionary:
	var setup: BattleSetup = prepare_siege_assault(world, siege_id, player_groups_raw, deployed_hero_ids_raw, commander_hero_id_raw, use_explicit_heroes)
	if setup == null:
		return {}
	var target: CampaignSettlement = world.get_settlement(String(world.sieges.get_by_id(siege_id).get("settlement_id", "")))
	return _execute_auto_resolve_setup(world, setup, world.sieges.auto_resolve_defender_mult(world, target))


func _execute_auto_resolve_setup(world: CampaignWorld, setup: BattleSetup, defender_mult: float = 1.0) -> Dictionary:
	var res: BattleResult = CampaignAutoResolver.simulate(
		setup,
		world.registry,
		world.get_player_modifiers(),
		world.player.morale if world.player != null else 60.0,
		world.rng,
		defender_mult
	)
	return apply_battle_result(world, res, false)


func _spoils_region_faction(world: CampaignWorld, ctx: Dictionary, e_by_unit: Dictionary) -> String:
	## Spoils come from the defeated side's home region: a bandit's operating region or a lord/caravan's
	## realm; sieges (no party context) fall back to the faction fielding most of the beaten soldiers.
	var region: String = String(ctx.get("bandit_region_faction", ""))
	if not region.is_empty():
		return region
	var by_faction: Dictionary = {}
	var best: String = ""
	for uid_var in e_by_unit.keys():
		var fac: String = String(world.registry.get_unit(String(uid_var)).get("faction", ""))
		if fac.is_empty() or fac == "outlaws":
			continue
		by_faction[fac] = int(by_faction.get(fac, 0)) + int((e_by_unit[uid_var] as Dictionary).get("initial", 0))
		if best.is_empty() or int(by_faction[fac]) > int(by_faction[best]):
			best = fac
	return best


func _grant_spoils_to_player(world: CampaignWorld, spoils: Dictionary) -> void:
	## Spoils enter the baggage like looted cargo: cost basis = base price, so they never farm Trade XP.
	for sid_var in spoils.keys():
		var sid: String = String(sid_var)
		var qty: int = int(spoils[sid_var])
		if qty <= 0:
			continue
		var base_p: float = CampaignBattleRewards.item_price(world.item_catalog, sid)
		world.player.record_item_purchase(sid, qty, int(round(base_p * float(qty))), base_p)
		world.player.add_item(sid, qty)


func _loot_party_inventory(
	world: CampaignWorld,
	winner: CampaignParty,
	loser: CampaignParty,
	capture_prob: float,
	preserve_min_food: int = 0,
	exclude_mounts: bool = false
) -> Array[Dictionary]:
	## Transfers real surviving items from loser.inventory to winner.inventory.
	## Preserves base_price cost basis on player so looted items never break Trade XP anti-exploit.
	if winner == null or loser == null or world.item_catalog == null or loser.inventory.is_empty():
		return []
	var prob: float = clampf(capture_prob, 0.0, 1.0)
	var food_left: int = 0
	if preserve_min_food > 0:
		for fid_var in loser.inventory.keys():
			var fspec: Dictionary = world.item_catalog.get_item(String(fid_var))
			if String(fspec.get("category", "")) == "food":
				food_left += loser.get_item_count(String(fid_var))

	var taken_map: Dictionary = {} # item_id -> int
	var keys_snap: Array = loser.inventory.keys()
	for iid_var in keys_snap:
		var iid: String = String(iid_var)
		var spec: Dictionary = world.item_catalog.get_item(iid)
		if spec.is_empty():
			continue
		var cat: String = String(spec.get("category", ""))
		if exclude_mounts and cat == "mount":
			continue
		var qty: int = loser.get_item_count(iid)
		if qty <= 0:
			continue
		var taken: int = 0
		for _u in range(qty):
			if cat == "food" and preserve_min_food > 0 and (food_left - taken) <= preserve_min_food:
				break
			if world.rng.randf() < prob:
				taken += 1
		if taken <= 0:
			continue
		var removed: int = loser.remove_item(iid, taken)
		if removed <= 0:
			continue
		if cat == "food":
			food_left = maxi(0, food_left - removed)
		if winner == world.player:
			var base_p: float = float(spec.get("base_price", 30))
			winner.record_item_purchase(iid, removed, int(round(base_p * float(removed))), base_p)
		winner.add_item(iid, removed)
		taken_map[iid] = int(taken_map.get(iid, 0)) + removed

	return _build_item_summary_array(world, taken_map)


func _build_item_summary_array(world: CampaignWorld, item_counts: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if world.item_catalog == null:
		return out
	# Keep stable order: trade goods -> mounts -> food
	var cat_order: Dictionary = {"trade": 0, "mount": 1, "food": 2}
	for iid_var in item_counts.keys():
		var iid: String = String(iid_var)
		var cnt: int = int(item_counts[iid])
		if cnt <= 0:
			continue
		var spec: Dictionary = world.item_catalog.get_item(iid)
		if spec.is_empty():
			continue
		out.append({
			"item_id": iid,
			"name_zh": String(spec.get("name_zh", iid)),
			"category": String(spec.get("category", "food")),
			"count": cnt,
		})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var oa: int = int(cat_order.get(String(a["category"]), 9))
		var ob: int = int(cat_order.get(String(b["category"]), 9))
		if oa != ob:
			return oa < ob
		return int(a["count"]) > int(b["count"])
	)
	return out


func _format_captured_items_zh(_world: CampaignWorld, items: Array[Dictionary], max_show: int = 4) -> String:
	if items.is_empty():
		return ""
	var parts: PackedStringArray = PackedStringArray()
	var lim: int = mini(max_show, items.size())
	for i in range(lim):
		var it: Dictionary = items[i]
		parts.append("%s ×%d" % [String(it.get("name_zh", it.get("item_id", ""))), int(it.get("count", 0))])
	if items.size() > lim:
		parts.append("等%d种" % items.size())
	return "、".join(parts)


func format_party_inventory_preview(world: CampaignWorld, party: CampaignParty, max_show: int = 3) -> String:
	if party == null or party.inventory.is_empty():
		return ""
	return _format_captured_items_zh(world, _build_item_summary_array(world, party.inventory), max_show)
