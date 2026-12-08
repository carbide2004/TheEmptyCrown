class_name CampaignOverworldBattles
extends RefCounted
## AI-vs-AI overworld battles, round resolution, NPC defeat handling, and join-side queries.


func start_overworld_battle(world: CampaignWorld, side_a_party: CampaignParty, side_b_party: CampaignParty) -> OverworldBattle:
	if side_a_party == null or side_b_party == null:
		return null
	if side_a_party.is_in_overworld_battle() or side_b_party.is_in_overworld_battle():
		return null
	var ob: OverworldBattle = OverworldBattle.new()
	ob.id = "obattle_%d" % world._next_obattle_seq
	world._next_obattle_seq += 1
	ob.pos = world.terrain.clamp_to_passable((side_a_party.pos + side_b_party.pos) * 0.5)
	ob.started_hour = world.campaign_hours
	ob.max_rounds = int(world.rules.get("ai_battle_max_rounds", 8))
	ob.add_party(side_a_party.id, "a")
	ob.add_party(side_b_party.id, "b")
	ob.side_a_initial_troops = side_a_party.get_ready_troops() + side_a_party.get_living_heroes().size()
	ob.side_b_initial_troops = side_b_party.get_ready_troops() + side_b_party.get_living_heroes().size()
	ob.label_zh = "%s vs %s" % [side_a_party.name_zh, side_b_party.name_zh]

	side_a_party.active_battle_id = ob.id
	if side_a_party.kind == "lord":
		world.village_raids.cancel_lord(world, side_a_party.id)
		world.npc_sim._set_lord_navigation_intent(world, side_a_party, "battle")
	else:
		side_a_party.ai_state = "battle"
	side_a_party.is_moving = false
	side_a_party.pos = world.terrain.clamp_to_passable(ob.pos + Vector2(-0.9, 0.0))

	side_b_party.active_battle_id = ob.id
	if side_b_party.kind == "lord":
		world.village_raids.cancel_lord(world, side_b_party.id)
	side_b_party.ai_state = "battle"
	side_b_party.is_moving = false
	side_b_party.pos = world.terrain.clamp_to_passable(ob.pos + Vector2(0.9, 0.0))

	world.overworld_battles.append(ob)
	world.armies.add_nearby_support(world, ob, side_a_party, "a")
	world.armies.add_nearby_support(world, ob, side_b_party, "b")
	if world.is_battle_spotted(ob) or side_a_party.kind == "caravan":
		world._log_event("⚠ %s 与 %s 爆发激战！可右键前往助战。" % [side_a_party.name_zh, side_b_party.name_zh], "warn")
	return ob


func _join_party_to_overworld_battle(world: CampaignWorld, ob: OverworldBattle, party: CampaignParty, side: String) -> void:
	if ob == null or party == null or party.is_in_overworld_battle():
		return
	ob.add_party(party.id, side)
	party.active_battle_id = ob.id
	if party.kind == "lord":
		world.village_raids.cancel_lord(world, party.id)
		world.npc_sim._set_lord_navigation_intent(world, party, "battle")
	else:
		party.ai_state = "battle"
	party.is_moving = false
	party.pos = world.terrain.clamp_to_passable(ob.pos + Vector2(-1.2 if side == "a" else 1.2, 0.7))
	if side == "a":
		ob.side_a_initial_troops += party.get_ready_troops() + party.get_living_heroes().size()
	else:
		ob.side_b_initial_troops += party.get_ready_troops() + party.get_living_heroes().size()
	if world.is_battle_spotted(ob):
		world._log_event("战报：%s 驰援加入 %s 的战斗！" % [party.name_zh, ob.label_zh], "info")


func _step_overworld_battles(world: CampaignWorld, dh: float) -> void:
	var round_h: float = maxf(0.5, float(world.rules.get("ai_battle_round_hours", 3.0)))
	var player_safe: bool = (not world.resting_settlement_id.is_empty()) or (not world.pending_settlement_id.is_empty())

	for i in range(world.overworld_battles.size() - 1, -1, -1):
		var ob: OverworldBattle = world.overworld_battles[i]
		_prune_stale_battle_parties(world, ob)
		if ob.side_a_ids.is_empty() or ob.side_b_ids.is_empty():
			_finalize_overworld_battle(world, ob)
			continue
		world.armies.pull_nearby_battle_reinforcements(world, ob)

		# Check if player marched into this active battle (explicit target_battle_id ignores encounter_cooldown)
		if not player_safe:
			var is_ordered_ob: bool = (world.player.target_battle_id == ob.id)
			if is_ordered_ob or (world.player.encounter_cooldown <= 0.0 and world.sieges.can_interrupt_player_for_battle(world, ob)):
				var trigger_r: float = float(world.rules.get("ai_battle_join_radius", 4.4)) if is_ordered_ob else 2.5
				if world._is_directly_reachable(world.player.pos, ob.pos, trigger_r):
					world.stop_player()
					world.waiting_in_camp = false
					world.pending_join_battle_id = ob.id
					return

		ob.elapsed_hours += dh
		ob.round_accum += dh
		var ended: bool = false
		while ob.round_accum >= round_h and not ended:
			ob.round_accum -= round_h
			ended = _tick_overworld_battle_round(world, ob)
		if ended:
			_finalize_overworld_battle(world, ob)


func _prune_stale_battle_parties(world: CampaignWorld, ob: OverworldBattle) -> void:
	for ai in range(ob.side_a_ids.size() - 1, -1, -1):
		var p: CampaignParty = world.get_ai_party(ob.side_a_ids[ai])
		if p == null or p.respawn_timer_hours > 0.001 or p.active_battle_id != ob.id:
			ob.side_a_ids.remove_at(ai)
	for bi in range(ob.side_b_ids.size() - 1, -1, -1):
		var p: CampaignParty = world.get_ai_party(ob.side_b_ids[bi])
		if p == null or p.respawn_timer_hours > 0.001 or p.active_battle_id != ob.id:
			ob.side_b_ids.remove_at(bi)


func _tick_overworld_battle_round(world: CampaignWorld, ob: OverworldBattle) -> bool:
	var str_a: float = _get_battle_side_strength(world, ob.side_a_ids)
	var str_b: float = _get_battle_side_strength(world, ob.side_b_ids)
	if str_a <= 0.01 or str_b <= 0.01:
		return true

	ob.rounds_fought += 1
	var roll_a: float = str_a * world.rng.randf_range(0.84, 1.16)
	var roll_b: float = str_b * world.rng.randf_range(0.84, 1.16)
	var total_r: float = maxf(1.0, roll_a + roll_b)

	# Disadvantaged side takes heavier casualties each skirmish round
	var loss_frac_a: float = clampf((roll_b / total_r) * 0.42, 0.06, 0.34)
	var loss_frac_b: float = clampf((roll_a / total_r) * 0.46, 0.08, 0.38)

	ob.side_a_casualties += _apply_overworld_round_losses(world, ob.side_a_ids, loss_frac_a, true)
	ob.side_b_casualties += _apply_overworld_round_losses(world, ob.side_b_ids, loss_frac_b, false)

	var rem_a: float = _get_battle_side_strength(world, ob.side_a_ids)
	var rem_b: float = _get_battle_side_strength(world, ob.side_b_ids)
	return rem_a <= 0.01 or rem_b <= 0.01 or ob.rounds_fought >= ob.max_rounds


func _apply_overworld_round_losses(world: CampaignWorld, party_ids: Array[String], loss_frac: float, allow_wounding: bool) -> int:
	var total_loss: int = 0
	for pid in party_ids:
		var p: CampaignParty = world.get_ai_party(pid)
		if p == null:
			continue
		var ready_n: int = p.get_ready_troops()
		if ready_n > 0:
			var want_loss: int = maxi(1, int(round(float(ready_n) * loss_frac)))
			want_loss = mini(want_loss, ready_n)
			for _k in range(want_loss):
				var uid: String = _pick_random_ready_unit_id(world, p)
				if uid.is_empty():
					break
				if allow_wounding and world.rng.randf() < 0.42:
					p.wound_troops(uid, 1)
				else:
					p.remove_troops(uid, 1, true)
				total_loss += 1
		else:
			# Troops exhausted -> heroes take direct battle attrition; KO'd heroes sit at hp_ratio=0
			# and receive a single apply_knockout() when the battle finalizes (prevents multi-round repeat KO).
			for h in p.heroes:
				if not h.alive or h.hp_ratio <= 0.05:
					continue
				h.hp_ratio = maxf(0.0, h.hp_ratio - world.rng.randf_range(0.32, 0.58))
				if h.hp_ratio <= 0.05:
					h.hp_ratio = 0.0
					if h.is_enemy_boss:
						h.alive = false
					total_loss += 1
	return total_loss


func _finalize_overworld_battle(world: CampaignWorld, ob: OverworldBattle) -> void:
	var str_a: float = _get_battle_side_strength(world, ob.side_a_ids)
	var str_b: float = _get_battle_side_strength(world, ob.side_b_ids)
	var a_wins: bool = (str_b <= 0.01 and str_a > 0.01) or (str_a >= str_b and str_a > 0.01)
	if str_a <= 0.01 and str_b <= 0.01:
		a_wins = ob.side_b_ids.is_empty()
	var spotted_now: bool = world.is_battle_spotted(ob)

	var side_a_parties: Array[CampaignParty] = []
	for aid in ob.side_a_ids:
		var pa: CampaignParty = world.get_ai_party(aid)
		if pa != null:
			pa.active_battle_id = ""
			side_a_parties.append(pa)

	var side_b_parties: Array[CampaignParty] = []
	for bid in ob.side_b_ids:
		var pb: CampaignParty = world.get_ai_party(bid)
		if pb != null:
			pb.active_battle_id = ""
			side_b_parties.append(pb)

	var names_a: PackedStringArray = PackedStringArray()
	for pa in side_a_parties:
		names_a.append(pa.name_zh)
	var names_b: PackedStringArray = PackedStringArray()
	for pb in side_b_parties:
		names_b.append(pb.name_zh)
	var label_a: String = "、".join(names_a) if not names_a.is_empty() else "王国部队"
	var label_b: String = "、".join(names_b) if not names_b.is_empty() else "盗匪"

	var winners: Array[CampaignParty] = side_a_parties if a_wins else side_b_parties
	var losers: Array[CampaignParty] = side_b_parties if a_wins else side_a_parties
	var label_w: String = label_a if a_wins else label_b
	var label_l: String = label_b if a_wins else label_a
	var lead_w: CampaignParty = winners[0] if not winners.is_empty() else null
	var is_war_battle: bool = false
	for pl in losers:
		if lead_w != null and pl.kind != "bandit" and world.diplomacy.is_at_war(lead_w.faction_id, pl.faction_id):
			is_war_battle = true
			world.kingdom_ops._add_war_score_for_defeat(world, lead_w.faction_id, pl)
		if pl.kind == "bandit" or pl.kind == "militia":
			if lead_w != null and lead_w.kind == "lord":
				world.encounter_bridge._loot_party_inventory(world, lead_w, pl, 0.55)
				_capture_realistic_prisoners(world, pl, lead_w, 2, 5)
			world.npc_sim._remove_bandit_by_id(world, pl.id)
		else:
			var stolen: Array[Dictionary] = _finish_npc_battle_defeat(world, pl, lead_w)
			if pl.kind == "caravan" and (lead_w == null or lead_w.kind == "bandit"):
				var raided_txt: String = ""
				var st_s: String = world.encounter_bridge._format_captured_items_zh(world, stolen, 3)
				if not st_s.is_empty():
					raided_txt = "（劫走 %s）" % st_s
				world._log_event("⚠ 商道遇袭：%s 遭 %s 劫掠覆灭%s！" % [pl.name_zh, label_w, raided_txt], "danger")
			elif pl.kind == "lord" and not is_war_battle:
				world._log_event("战报：%s 败于 %s 负伤退守领地重整军马！" % [pl.name_zh, label_w], "warn")
	for pw in winners:
		_finish_npc_battle_victory(world, pw, 4.5 if pw.kind == "bandit" else 5.0)
		if pw.kind == "lord":
			for st in pw.troops:
				st["xp"] = int(st.get("xp", 0)) + 45
			var lh: CampaignHero = pw.get_primary_lord_hero()
			if lh != null and lh.alive:
				lh.battles_fought += 1
				if lh.hp_ratio <= 0.05:
					lh.apply_knockout(world.hero_rules, world.rng, 0.0)
				else:
					lh.add_xp(45, world.hero_rules)
	if is_war_battle:
		var msg: String = "⚔ 战报：%s 击溃了 %s！" % [label_w, label_l]
		world.diplomacy.log_event(world.get_current_day(), msg, "warn")
		var involves_player_side: bool = not world.diplomacy.player_liege.is_empty() and (
			(lead_w != null and lead_w.faction_id == world.diplomacy.player_liege)
			or (not losers.is_empty() and losers[0].faction_id == world.diplomacy.player_liege))
		if spotted_now or involves_player_side:
			world._log_event(msg, "good" if (lead_w != null and lead_w.faction_id == world.diplomacy.player_liege) else "warn")
	elif a_wins and spotted_now:
		world._log_event("战报：%s 击溃了 %s！" % [label_a, label_b], "good")

	world.sieges.finish_overworld_relief(world, ob, "a" if a_wins else "b")
	_remove_overworld_battle_by_id(world, ob.id)
	if world.pending_join_battle_id == ob.id:
		world.pending_join_battle_id = ""
	if world.player != null and world.player.target_battle_id == ob.id:
		world.player.target_battle_id = ""


func _finish_npc_battle_victory(world: CampaignWorld, party: CampaignParty, bandit_cooldown: float = 5.0) -> void:
	if party.kind == "lord" and party.get_ready_troops() <= 0:
		_defeat_lord(world, party)
		return
	party.active_battle_id = ""
	match party.kind:
		"lord":
			world.crown.note_lord_victory(party)
			party.encounter_cooldown = 12.0
			world.npc_sim._set_lord_navigation_intent(world, party, "patrol")
			party.ai_rethink_timer = 0.0
		"caravan":
			party.encounter_cooldown = 5.0
			_ensure_surviving_caravan_escort(world, party)
			party.ai_state = "trade"
		"bandit":
			party.encounter_cooldown = bandit_cooldown
			party.ai_state = "patrol"


func _finish_npc_battle_defeat(world: CampaignWorld, party: CampaignParty, victor: CampaignParty, hero_already_ko: bool = false) -> Array[Dictionary]:
	var stolen: Array[Dictionary] = []
	if party.kind == "caravan":
		if victor != null:
			var cap_n: int = mini(6, maxi(2, party.get_total_troops()))
			var g_uid: String = party.get_leader_unit_id(world.registry)
			victor.add_prisoners(g_uid, cap_n, 35)
			victor.loot_mult = minf(2.4, victor.loot_mult + 0.35)
			stolen = world.encounter_bridge._loot_party_inventory(world, victor, party, 0.72)
		_defeat_caravan(world, party)
	elif party.kind == "lord":
		if victor != null:
			world.encounter_bridge._loot_party_inventory(world, victor, party, 0.45)
			if victor.kind == "lord":
				var cap_cfg: Dictionary = world.rules.get("ai_lord_capture_prisoners", {}) as Dictionary
				_capture_realistic_prisoners(
					world,
					party,
					victor,
					int(cap_cfg.get("min", 3)),
					int(cap_cfg.get("max", 7))
				)
		_defeat_lord(world, party, hero_already_ko)
	return stolen


func _capture_realistic_prisoners(
	world: CampaignWorld,
	defeated: CampaignParty,
	victor: CampaignParty,
	min_count: int,
	max_count: int
) -> void:
	if defeated == null or victor == null:
		return
	var cap_cfg: Dictionary = world.rules.get("ai_lord_capture_prisoners", {}) as Dictionary
	var max_tier: int = int(cap_cfg.get("max_tier", 3))
	var pris_cap: int = int(cap_cfg.get("prisoner_cap", 30))
	var tier_weights: Dictionary = cap_cfg.get("tier_weights", {"1": 3.0, "2": 2.4, "3": 1.0}) as Dictionary

	var unit_ids: Array[String] = []
	var weights: PackedFloat32Array = PackedFloat32Array()
	for st in defeated.troops:
		var cnt: int = int(st.get("count", 0))
		if cnt <= 0:
			continue
		var uid: String = String(st.get("unit_id", ""))
		var udef: Dictionary = world.registry.get_unit(uid)
		if udef.is_empty():
			continue
		var tier: int = int(udef.get("tier", 1))
		if tier > max_tier:
			continue
		var tw: float = float(tier_weights.get(str(tier), 0.5))
		if tw > 0.0:
			unit_ids.append(uid)
			weights.append(float(cnt) * tw)

	if unit_ids.is_empty() and not defeated.lord_retinue_pool.is_empty():
		for rp in defeated.lord_retinue_pool:
			var uid: String = String(rp.get("unit_id", ""))
			var udef: Dictionary = world.registry.get_unit(uid)
			if udef.is_empty():
				continue
			var tier: int = int(udef.get("tier", 1))
			if tier > max_tier:
				continue
			var tw: float = float(tier_weights.get(str(tier), 0.5))
			var rw: float = maxf(0.1, float(rp.get("weight", 1.0))) * tw
			if rw > 0.0:
				unit_ids.append(uid)
				weights.append(rw)

	if unit_ids.is_empty():
		for udef in world.registry.get_units_by_faction(defeated.faction_id):
			var tier: int = int(udef.get("tier", 1))
			if tier <= mini(2, max_tier):
				var uid: String = String(udef.get("id", ""))
				if not uid.is_empty():
					unit_ids.append(uid)
					weights.append(float(tier_weights.get(str(tier), 1.0)))

	if unit_ids.is_empty():
		return
	var take_total: int = world.rng.randi_range(maxi(1, min_count), maxi(min_count, max_count))
	for _i in range(take_total):
		var pick_idx: int = world.rng.rand_weighted(weights)
		if pick_idx >= 0 and pick_idx < unit_ids.size():
			victor.add_prisoners(unit_ids[pick_idx], 1, pris_cap)


func _ensure_surviving_caravan_escort(world: CampaignWorld, caravan: CampaignParty) -> void:
	## Keeps a victorious/rescued caravan active & visible on the map with at least 1 wounded escort so it can limp to town.
	if caravan == null or caravan.kind != "caravan" or caravan.get_total_troops() > 0:
		return
	var g_uid: String = caravan.get_leader_unit_id(world.registry)
	if not g_uid.is_empty():
		caravan.add_troops(g_uid, 1, 1, 0)


func clear_lord_campaign_operations(world: CampaignWorld, lord_id: String) -> void:
	world.village_raids.cancel_lord(world, lord_id)
	world.sieges.detach_lord(world, lord_id)
	world.armies.detach_lord(world, lord_id)


func _defeat_lord(world: CampaignWorld, lord: CampaignParty, hero_already_ko: bool = false) -> void:
	if lord == null or lord.respawn_timer_hours > 0.001:
		return
	clear_lord_campaign_operations(world, lord.id)
	lord.active_battle_id = ""
	lord.troops.clear()
	lord.prisoners.clear()
	lord.is_moving = false
	world.npc_sim._set_lord_navigation_intent(world, lord, "replenish")
	lord.respawn_timer_hours = float(world.rules.get("lord_respawn_hours", 60.0))
	var lh: CampaignHero = lord.get_primary_lord_hero()
	if lh != null and not hero_already_ko:
		lh.apply_knockout(world.hero_rules, world.rng, 0.0)
	var home_s: CampaignSettlement = world.get_settlement(lord.home_settlement_id)
	if home_s == null:
		home_s = world._find_faction_town(lord.faction_id)
	if home_s != null:
		lord.pos = home_s.pos
		lord.target_pos = home_s.pos


func _defeat_caravan(world: CampaignWorld, caravan: CampaignParty) -> void:
	if caravan == null:
		return
	caravan.active_battle_id = ""
	caravan.troops.clear()
	caravan.inventory.clear()
	caravan.inventory_avg_cost.clear()
	caravan.is_moving = false
	if caravan.is_player_caravan():
		world.fief_economy.retire_caravan(world, caravan)
		return
	caravan.ai_state = "rest"
	caravan.respawn_timer_hours = float(world.rules.get("caravan_respawn_hours", 72.0))
	var home_s: CampaignSettlement = world.get_settlement(caravan.home_settlement_id)
	if home_s == null:
		home_s = world._find_faction_town(caravan.faction_id)
	if home_s != null:
		caravan.pos = home_s.pos
		caravan.target_pos = home_s.pos


func _get_battle_side_strength(world: CampaignWorld, party_ids: Array[String]) -> float:
	var total: float = 0.0
	for pid in party_ids:
		var p: CampaignParty = world.get_ai_party(pid)
		if p == null or p.respawn_timer_hours > 0.001:
			continue
		for st in p.troops:
			var ready: int = maxi(0, int(st.get("count", 0)) - int(st.get("wounded", 0)))
			if ready <= 0:
				continue
			var udef: Dictionary = world.registry.get_unit(String(st.get("unit_id", "")))
			total += DataRegistry.estimate_troop_strength(udef, ready)
		for h in p.heroes:
			if h.alive and h.hp_ratio > 0.05:
				total += h.get_combat_strength(world.hero_rules)
	return total


func _pick_random_ready_unit_id(world: CampaignWorld, p: CampaignParty) -> String:
	var ready_uids: Array[String] = []
	for st in p.troops:
		var uid: String = String(st.get("unit_id", ""))
		if int(st.get("count", 0)) - int(st.get("wounded", 0)) > 0:
			ready_uids.append(uid)
	if ready_uids.is_empty():
		return ""
	return ready_uids[world.rng.randi_range(0, ready_uids.size() - 1)]


func _remove_overworld_battle_by_id(world: CampaignWorld, battle_id: String) -> void:
	for i in range(world.overworld_battles.size() - 1, -1, -1):
		if world.overworld_battles[i].id == battle_id:
			world.overworld_battles.remove_at(i)
			return


func _overworld_side_of(_world: CampaignWorld, ob: OverworldBattle, party_id: String) -> String:
	if ob == null:
		return ""
	if ob.side_a_ids.has(party_id):
		return "a"
	if ob.side_b_ids.has(party_id):
		return "b"
	return ""


func _side_attitude(world: CampaignWorld, ids: Array[String]) -> Dictionary:
	var hostile: bool = false
	var friendly: bool = false
	var bandit: bool = false
	for pid in ids:
		var p: CampaignParty = world.get_ai_party(pid)
		if p == null:
			continue
		if p.kind == "bandit" or p.kind == "militia":
			bandit = true
		if world.is_party_hostile_to_player(p):
			hostile = true
		elif not world.diplomacy.player_liege.is_empty() and p.faction_id == world.diplomacy.player_liege:
			friendly = true
	return {"hostile": hostile, "friendly": friendly, "bandit": bandit}


func _side_label(world: CampaignWorld, ids: Array[String]) -> String:
	var names: PackedStringArray = PackedStringArray()
	for pid in ids:
		var p: CampaignParty = world.get_ai_party(pid)
		if p != null:
			names.append(p.name_zh)
	return "、".join(names)


func get_join_side_info(world: CampaignWorld, ob: OverworldBattle) -> Dictionary:
	## {"side": "a"|"b"|"" (auto choice), "can_join", "needs_choice", "label_a", "label_b", "reason"}
	var info: Dictionary = {"side": "", "can_join": true, "needs_choice": false, "reason": ""}
	if ob == null:
		info["can_join"] = false
		return info
	if world.player == null or not world.player.has_combat_capable_forces():
		info["can_join"] = false
		info["reason"] = "战团已无可战之兵且英雄均在重伤休养，无法介入会战，请先前往城镇休整"
		return info
	info["label_a"] = _side_label(world, ob.side_a_ids)
	info["label_b"] = _side_label(world, ob.side_b_ids)
	var att_a: Dictionary = _side_attitude(world, ob.side_a_ids)
	var att_b: Dictionary = _side_attitude(world, ob.side_b_ids)
	var ha: bool = bool(att_a["hostile"])
	var hb: bool = bool(att_b["hostile"])
	if bool(att_a["bandit"]) and bool(att_b["bandit"]):
		info["can_join"] = false
		info["reason"] = "两伙盗匪火并，与你无关"
	elif ha and hb:
		# Both sides hate us: help whoever is not bandits, else stay out
		if bool(att_b["bandit"]):
			info["side"] = "a" if not bool(att_a["bandit"]) and not ha else ""
		info["can_join"] = not String(info["side"]).is_empty()
		if not bool(info["can_join"]):
			info["reason"] = "交战双方都与你为敌"
	elif hb:
		info["side"] = "a"
	elif ha:
		info["side"] = "b"
	elif bool(att_a["friendly"]) != bool(att_b["friendly"]):
		info["side"] = "a" if bool(att_a["friendly"]) else "b"
	else:
		info["needs_choice"] = true
	return info
