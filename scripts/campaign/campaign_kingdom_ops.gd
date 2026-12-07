class_name CampaignKingdomOps
extends RefCounted
## Kingdom diplomacy glue, player standing ladder, captive lords, village raids, and quest/state helpers.


func _is_protected_npc_party(_world: CampaignWorld, b: CampaignParty) -> bool:
	## Parties the map AI must leave alone so player quests stay completable.
	return b.kind == "militia" or b.template_id == "story_courier" or b.template_id.begins_with("quest_")


func is_party_hostile_to_player(world: CampaignWorld, p: CampaignParty) -> bool:
	if p == null or p.kind == "player" or p.is_player_caravan():
		return false
	if p.kind == "bandit" or p.kind == "militia":
		return true
	if world.is_tutorial_campaign:
		return false
	return world.diplomacy.is_faction_hostile_to_player(p.faction_id, world.get_faction_relation(p.faction_id), world.get_current_day())


func is_faction_hostile_to_player(world: CampaignWorld, fid: String) -> bool:
	return not world.is_tutorial_campaign and world.diplomacy.is_faction_hostile_to_player(fid, world.get_faction_relation(fid), world.get_current_day())


func _is_war_hostility_only(world: CampaignWorld, fid: String) -> bool:
	## True when the faction is hostile purely because it is at war with the player's liege (no personal feud).
	var hostile_rel: int = int(world.diplomacy.cfg("player_hostility").get("hostile_relation", -30))
	return world.get_faction_relation(fid) > hostile_rel and not world.diplomacy.player_liege.is_empty() \
		and world.diplomacy.is_at_war(world.diplomacy.player_liege, fid)


func get_kingdom_capital(world: CampaignWorld, fid: String) -> CampaignSettlement:
	if fid == CampaignCrown.REALM_ID:
		return world.crown.capital(world)
	for spec: Dictionary in (world.campaign_data.get("settlements", []) as Array):
		if String(spec["kind"]) == "town" and String(spec["faction_id"]) == fid:
			var original: CampaignSettlement = world.get_settlement(String(spec["id"]))
			if original != null and original.faction_id == fid:
				return original
			break
	var seat: CampaignSettlement = null
	for s in world.settlements:
		if s.kind == "town" and s.faction_id == fid and (seat == null or s.prosperity > seat.prosperity):
			seat = s
	return seat


func get_kingdom_ruler(world: CampaignWorld, fid: String) -> CampaignParty:
	if fid == CampaignCrown.REALM_ID:
		return null
	for spec: Dictionary in world.lord_templates:
		if String(spec["faction_id"]) == fid:
			var ruler: CampaignParty = world.get_lord(String(spec["id"]))
			if ruler != null and ruler.faction_id == fid and ruler.ai_state != "exile":
				return ruler
			break
	for lord in world.lords:
		if lord.faction_id == fid and lord.ai_state != "exile":
			return lord
	return null


func find_lord_for_settlement(world: CampaignWorld, s: CampaignSettlement) -> CampaignParty:
	if s == null:
		return null
	var owner: CampaignParty = world.get_lord(s.owner_lord_id)
	if owner != null and owner.faction_id == s.faction_id and owner.ai_state != "exile":
		return owner
	var nearest: CampaignParty = null
	var best_distance: float = INF
	for l in world.lords:
		if l.faction_id != s.faction_id or l.ai_state == "exile":
			continue
		if l.home_settlement_id == s.id:
			return l
		var d2: float = l.home_pos.distance_squared_to(s.pos)
		if d2 < best_distance:
			nearest = l
			best_distance = d2
	return nearest


func get_kingdom_strengths(world: CampaignWorld) -> Dictionary:
	var out: Dictionary = {}
	for k in world.diplomacy.kingdoms:
		out[k] = 0.0
	for l in world.lords:
		if out.has(l.faction_id) and l.is_active_on_map():
			out[l.faction_id] = float(out[l.faction_id]) + l.get_combat_strength(world.registry, world.hero_rules)
	if world.player != null and out.has(world.diplomacy.player_liege):
		var liege: String = world.diplomacy.player_liege
		out[liege] = float(out[liege]) + world.player.get_combat_strength(world.registry, world.hero_rules)
	return out


func get_kingdom_overview(world: CampaignWorld) -> Array[Dictionary]:
	## UI rows for the kingdom panel: relation, wars, strength, lords on the field.
	var strengths: Dictionary = get_kingdom_strengths(world)
	var out: Array[Dictionary] = []
	var day: int = world.get_current_day()
	for k in world.diplomacy.kingdoms:
		var fdef: Dictionary = world.registry.get_faction(k)
		var town_count: int = 0
		var castle_count: int = 0
		for s in world.settlements:
			if s.faction_id == k:
				town_count += int(s.kind == "town")
				castle_count += int(s.kind == "castle")
		var active_lords: int = 0
		var total_lords: int = 0
		for l in world.lords:
			if l.faction_id == k:
				total_lords += 1
				if l.is_active_on_map():
					active_lords += 1
		var wars_zh: PackedStringArray = PackedStringArray()
		for e in world.diplomacy.get_enemies(k):
			var w: Dictionary = world.diplomacy.get_war(k, e)
			wars_zh.append("%s（%d 天，战绩 %d:%d）" % [
				String(world.registry.get_faction(e).get("name_zh", e)), maxi(0, day - int(w.get("start_day", day))),
				world.diplomacy.get_score_for(k, e), world.diplomacy.get_score_for(e, k),
			])
		out.append({
			"faction_id": k,
			"name_zh": String(fdef.get("name_zh", k)),
			"color": String(fdef.get("primary_color", "#888888")),
			"relation": world.get_faction_relation(k),
			"hostile": is_faction_hostile_to_player(world, k),
			"strength": float(strengths.get(k, 0.0)),
			"lords_active": active_lords,
			"lords_total": total_lords,
			"settlement_count": town_count + castle_count,
			"town_count": town_count,
			"castle_count": castle_count,
			"extinct": world.diplomacy.is_extinct(k),
			"wars_zh": wars_zh,
			"is_liege": k == world.diplomacy.player_liege,
		})
	return out


func announce_war(world: CampaignWorld, aggressor: String, defender: String, why_zh: String) -> void:
	world.quests.cancel_invalid(world, world.get_current_day())
	var an: String = String(world.registry.get_faction(aggressor).get("name_zh", aggressor))
	var dn: String = String(world.registry.get_faction(defender).get("name_zh", defender))
	var msg: String = "⚔ %s向%s宣战！（%s）" % [an, dn, why_zh if not why_zh.is_empty() else "边境摩擦"]
	world.diplomacy.log_event(world.get_current_day(), msg, "danger")
	world.record_chronicle("war_declared", msg, ["kingdom:" + aggressor, "kingdom:" + defender])
	var liege: String = world.diplomacy.player_liege
	if liege == aggressor or liege == defender:
		var foe_n: String = dn if liege == aggressor else an
		var kingdom_n: String = an if liege == aggressor else dn
		msg += " 你效忠的王国已与%s开战，其领主与商队现为你的敌人。" % foe_n
		world.hints.notify("faction_war_involving_player", {"kingdom": kingdom_n, "enemy": foe_n}, world)
	world._log_event(msg, "danger")


func announce_peace(world: CampaignWorld, a: String, b: String, res: Dictionary) -> void:
	world.sieges.cancel_between(world, a, b)
	world.garrison.release_dungeon_lords_on_peace(world, a, b)
	world.village_raids.cancel_invalid(world)
	world.quests.cancel_invalid(world, world.get_current_day())
	var an: String = String(world.registry.get_faction(a).get("name_zh", a))
	var bn: String = String(world.registry.get_faction(b).get("name_zh", b))
	var payer: String = String(res.get("payer", ""))
	var tribute: int = int(res.get("tribute", 0))
	var tail: String = ""
	if tribute > 0 and not payer.is_empty():
		tail = "，%s赔付 %d 第纳尔" % [String(world.registry.get_faction(payer).get("name_zh", payer)), tribute]
	var msg: String = "☮ %s与%s议和停战%s。" % [an, bn, tail]
	world.diplomacy.log_event(world.get_current_day(), msg, "good")
	world._log_event(msg, "good")
	world.record_chronicle("peace_signed", msg, ["kingdom:" + a, "kingdom:" + b])


func _add_war_score_for_defeat(world: CampaignWorld, winner_fid: String, loser: CampaignParty) -> void:
	if loser == null or not world.diplomacy.is_at_war(winner_fid, loser.faction_id):
		return
	var dc: Dictionary = world.diplomacy.cfg("diplomacy")
	var pts: int = int(dc.get("score_lord_defeated", 10)) if loser.kind == "lord" else int(dc.get("score_caravan_defeated", 4))
	world.diplomacy.add_war_score(winner_fid, loser.faction_id, pts)


func _on_war_battle_started(world: CampaignWorld, attacker: CampaignParty, defender: CampaignParty, ob: OverworldBattle) -> void:
	ob.label_zh = "⚔ %s vs %s" % [attacker.name_zh, defender.name_zh]
	var liege: String = world.diplomacy.player_liege
	if not liege.is_empty() and (attacker.faction_id == liege or defender.faction_id == liege) and not world.is_battle_spotted(ob):
		world._log_event("战报：%s 与 %s 在远方交锋。" % [attacker.name_zh, defender.name_zh], "info")


func _process_kingdom_daily(world: CampaignWorld) -> void:
	var day: int = world.get_current_day()
	if world.diplomacy.enabled:
		var events: Array[Dictionary] = world.diplomacy.evaluate(world.rng, day, get_kingdom_strengths(world))
		for ev in events:
			if String(ev.get("kind", "")) == "war":
				announce_war(world, String(ev["a"]), String(ev["b"]), String(ev.get("why_zh", "")))
			else:
				announce_peace(world, String(ev["a"]), String(ev["b"]), ev)

	# Captive lords may slip away
	var esc_p: float = float(world.diplomacy.cfg("captivity").get("daily_escape_chance", 0.025))
	for i in range(world.diplomacy.captive_lords.size() - 1, -1, -1):
		if world.rng.randf() < esc_p:
			var c: Dictionary = world.diplomacy.captive_lords[i]
			_free_captive(world, i, 30.0, true)
			world._log_event("被俘的 %s 趁夜色逃出了营地！" % String(c.get("name_zh", "领主")), "warn")

	# Standing upkeep: served days, contract renewal (with penalty-free grace window)
	if world.diplomacy.player_status != "free" and not world.diplomacy.player_liege.is_empty():
		var lg: String = world.diplomacy.player_liege
		world.diplomacy.served_days[lg] = int(world.diplomacy.served_days.get(lg, 0)) + 1
		if world.diplomacy.player_status == "mercenary":
			var mc: Dictionary = world.diplomacy.rank_cfg("mercenary")
			var grace_days: int = maxi(0, int(mc.get("contract_renewal_grace_days", 3)))
			var lg_name: String = String(world.registry.get_faction(lg).get("name_zh", lg))
			if grace_days > 0 and day == world.diplomacy.contract_until_day:
				world._log_event("与%s的雇佣合同已期满，进入 %d 天无损解约宽限期（期满后将自动续约）。" % [
					lg_name, grace_days
				], "gold")
			elif day >= world.diplomacy.contract_until_day + grace_days:
				var cdays: int = int(mc.get("contract_days", 30))
				world.diplomacy.contract_until_day = day + cdays
				world._log_event("与%s的雇佣合同宽限期已过，自动续约 %d 天。" % [
					lg_name, cdays
				], "info")

	world.quests.daily_tick(world, day)
	world.crown.check_ending(world)


func get_standing_weekly_income(world: CampaignWorld) -> Dictionary:
	## Preview of next payday's mercenary pay / fief income (UI + payroll).
	var out: Dictionary = {"pay": 0, "fief": 0, "merit_gold": 0, "garrison_wage": world.garrison.player_weekly_wage(world)}
	if world.diplomacy.player_status == "mercenary":
		var mc: Dictionary = world.diplomacy.rank_cfg("mercenary")
		out["pay"] = int(mc.get("weekly_base_pay", 60)) + int(mc.get("weekly_pay_per_soldier", 6)) * world.player.get_total_troops()
		out["merit_gold"] = world.diplomacy.merit * int(mc.get("merit_gold_per_point", 4))
	elif world.diplomacy.has_fief_rights():
		for sid in world.diplomacy.fief_ids:
			out["fief"] = int(out["fief"]) + world.fief_economy.fief_tax(world, world.get_settlement(sid))
		out["merit_gold"] = world.diplomacy.merit * int(world.diplomacy.rank_cfg("mercenary").get("merit_gold_per_point", 4))
	return out


func _process_kingdom_payroll(world: CampaignWorld) -> void:
	if world.diplomacy.player_status == "free":
		return
	var inc: Dictionary = get_standing_weekly_income(world)
	var total: int = int(inc["pay"]) + int(inc["fief"]) + int(inc["merit_gold"])
	if total <= 0:
		return
	world.player.gold += total
	var parts: PackedStringArray = PackedStringArray()
	if int(inc["pay"]) > 0:
		parts.append("军饷 %d" % int(inc["pay"]))
	if int(inc["fief"]) > 0:
		parts.append("封地收入 %d" % int(inc["fief"]))
	if int(inc["merit_gold"]) > 0:
		parts.append("战功赏金 %d（%d 点）" % [int(inc["merit_gold"]), world.diplomacy.merit])
	world.diplomacy.merit = 0
	world._log_event("%s发放：%s，共 +%d 第纳尔。" % [
		String(world.registry.get_faction(world.diplomacy.player_liege).get("name_zh", "")), "、".join(parts), total
	], "gold")


func get_rank_check(world: CampaignWorld, rank: String, fid: String) -> Dictionary:
	## {"ok", "reason"} for joining fid as "mercenary" or swearing fealty as "vassal".
	if world.is_tutorial_campaign:
		return {"ok": false, "reason": "演练模式中不可效忠王国"}
	if not world.diplomacy.is_kingdom(fid):
		return {"ok": false, "reason": "只有六大王国招募佣兵与封臣"}
	var fname: String = String(world.registry.get_faction(fid).get("name_zh", fid))
	var rel: int = world.get_faction_relation(fid)
	var rc: Dictionary = world.diplomacy.rank_cfg(rank)
	if world.diplomacy.has_fief_rights():
		return {"ok": false, "reason": "你已有封地或王国。"}
	if rank == "mercenary":
		if world.diplomacy.player_status == "mercenary":
			return {"ok": false, "reason": "已与%s签有雇佣合同" % String(world.registry.get_faction(world.diplomacy.player_liege).get("name_zh", ""))}
		if world.player.renown < int(rc.get("min_renown", 40)):
			return {"ok": false, "reason": "声望不足（%d/%d）" % [world.player.renown, int(rc.get("min_renown", 40))]}
		if rel < int(rc.get("min_relation", -10)):
			return {"ok": false, "reason": "与%s关系太差（%d）" % [fname, rel]}
		if bool(rc.get("requires_war", true)) and world.diplomacy.get_enemies(fid).is_empty():
			return {"ok": false, "reason": "%s眼下没有战事，不雇佣兵" % fname}
		return {"ok": true}
	if rank == "vassal":
		if world.diplomacy.player_status == "mercenary" and world.diplomacy.player_liege != fid:
			return {"ok": false, "reason": "需先解除与%s的雇佣合同" % String(world.registry.get_faction(world.diplomacy.player_liege).get("name_zh", ""))}
		if world.player.renown < int(rc.get("min_renown", 150)):
			return {"ok": false, "reason": "声望不足（%d/%d）" % [world.player.renown, int(rc.get("min_renown", 150))]}
		if rel < int(rc.get("min_relation", 20)):
			return {"ok": false, "reason": "与%s关系不足（%d/%d）" % [fname, rel, int(rc.get("min_relation", 20))]}
		var alt: Array = rc.get("min_days_served_or_relation", [14, 40]) as Array
		var need_days: int = int(alt[0]) if alt.size() > 0 else 14
		var alt_rel: int = int(alt[1]) if alt.size() > 1 else 40
		var served: int = int(world.diplomacy.served_days.get(fid, 0))
		if served < need_days and rel < alt_rel:
			return {"ok": false, "reason": "需为%s效力满 %d 天（当前 %d），或关系达到 %d" % [fname, need_days, served, alt_rel]}
		return {"ok": true}
	return {"ok": false, "reason": "未知身份"}


func set_player_banner_color(world: CampaignWorld, hex: String) -> Dictionary:
	if world.player == null:
		return {"ok": false, "reason_zh": "尚未初始化玩家战团。"}
	var norm_hex: String = BattleSetup.normalize_color_hex(hex)
	if norm_hex.is_empty():
		return {"ok": false, "reason_zh": "无效的旗帜颜色代码。"}
	world.player.color_hex = norm_hex
	if world.diplomacy.player_status == "king" and not world.crown.faction.is_empty():
		world.crown.faction["primary_color"] = norm_hex
		world.crown.faction["secondary_color"] = BattleSetup.derive_secondary_hex(norm_hex)
		world.crown._install_faction(world)
		for lord: CampaignParty in world.lords:
			if lord.faction_id == CampaignCrown.REALM_ID:
				lord.color_hex = norm_hex
	sync_player_caravan_allegiance(world)
	return {"ok": true, "color_hex": norm_hex, "message_zh": "战团旗帜色已更新。"}


func apply_player_battle_colors(world: CampaignWorld, setup: BattleSetup) -> void:
	if setup == null or world.player == null:
		return
	var pri_hex: String = BattleSetup.normalize_color_hex(world.player.color_hex)
	if pri_hex.is_empty():
		return
	setup.team_colors[0] = {
		"primary": pri_hex,
		"secondary": BattleSetup.derive_secondary_hex(pri_hex),
	}


func sync_player_caravan_allegiance(world: CampaignWorld) -> void:
	var faction: String = world.fief_economy.caravan_faction(world)
	var color: String = world.fief_economy.caravan_color(world)
	for caravan: CampaignParty in world.caravans:
		if caravan.is_player_caravan():
			caravan.faction_id = faction
			caravan.color_hex = color


func sign_mercenary_contract(world: CampaignWorld, fid: String) -> Dictionary:
	var chk: Dictionary = get_rank_check(world, "mercenary", fid)
	if not bool(chk.get("ok", false)):
		return chk
	var day: int = world.get_current_day()
	world.diplomacy.set_status("mercenary", fid, day)
	sync_player_caravan_allegiance(world)
	world.sieges.validate_player_camp(world)
	world.quests.cancel_invalid(world, day)
	world.diplomacy.contract_until_day = day + int(world.diplomacy.rank_cfg("mercenary").get("contract_days", 30))
	var enemies: PackedStringArray = PackedStringArray()
	for e in world.diplomacy.get_enemies(fid):
		enemies.append(String(world.registry.get_faction(e).get("name_zh", e)))
	var fname_k: String = String(world.registry.get_faction(fid).get("name_zh", fid))
	world._log_event("与%s签订雇佣合同！按周领取军饷与战功赏金。当前敌国：%s。" % [
		fname_k, "、".join(enemies) if not enemies.is_empty() else "无"
	], "gold")
	if not enemies.is_empty():
		world.hints.notify("faction_war_involving_player", {"kingdom": fname_k, "enemy": String(enemies[0])}, world)
	return {"ok": true}


func end_mercenary_contract(world: CampaignWorld) -> Dictionary:
	if world.diplomacy.player_status != "mercenary":
		return {"ok": false, "reason": "当前没有雇佣合同"}
	var fid: String = world.diplomacy.player_liege
	var pen: int = int(world.diplomacy.rank_cfg("mercenary").get("cancel_relation_penalty", 5))
	var early: bool = world.get_current_day() < world.diplomacy.contract_until_day
	_pay_out_merit(world)
	world.diplomacy.set_status("free", "", world.get_current_day())
	sync_player_caravan_allegiance(world)
	world.sieges.validate_player_camp(world)
	if early and pen > 0:
		world.change_faction_relation(fid, -pen)
	world.quests.cancel_invalid(world, world.get_current_day())
	world._log_event("解除了与%s的雇佣合同%s。" % [
		String(world.registry.get_faction(fid).get("name_zh", fid)),
		("（提前解约，关系 -%d）" % pen) if early else "（期满宽限期无损解约）",
	], "info")
	return {"ok": true}


func swear_vassal_oath(world: CampaignWorld, fid: String) -> Dictionary:
	var chk: Dictionary = get_rank_check(world, "vassal", fid)
	if not bool(chk.get("ok", false)):
		return chk
	var day: int = world.get_current_day()
	_pay_out_merit(world)
	world.diplomacy.set_status("vassal", fid, day)
	sync_player_caravan_allegiance(world)
	world.sieges.validate_player_camp(world)
	world.quests.cancel_invalid(world, day)
	# Fief: the healthiest village of the realm, nearest the capital
	var cap: CampaignSettlement = get_kingdom_capital(world, fid)
	var best: CampaignSettlement = null
	var best_d: float = INF
	for s in world.settlements:
		if s.faction_id != fid or s.kind != "village":
			continue
		var d: float = s.pos.distance_to(cap.pos) if cap != null else 0.0
		if d < best_d:
			best_d = d
			best = s
	if best != null:
		world.conquest.grant_player_fief(world, best)
	var fname: String = String(world.registry.get_faction(fid).get("name_zh", fid))
	world._log_event("★ 你向%s宣誓效忠，成为王国封臣！受封采邑「%s」，获得封地权、扩编上限与更高领主赎金。" % [
		fname, best.name_zh if best != null else "（无）"
	], "gold")
	return {"ok": true, "fief": best.id if best != null else ""}


func renounce_vassal(world: CampaignWorld) -> Dictionary:
	if world.diplomacy.player_status != "vassal":
		return {"ok": false, "reason": "你不是封臣"}
	var fid: String = world.diplomacy.player_liege
	var pen: int = int(world.diplomacy.rank_cfg("vassal").get("renounce_relation_penalty", 20))
	_pay_out_merit(world)
	world.armies.disband_player(world)
	world.conquest.release_player_fiefs(world)
	world.diplomacy.set_status("free", "", world.get_current_day())
	sync_player_caravan_allegiance(world)
	world.sieges.validate_player_camp(world)
	world.change_faction_relation(fid, -pen)
	world.quests.cancel_invalid(world, world.get_current_day())
	world._log_event("你背弃誓言，交还采邑，脱离了%s（关系 -%d）。" % [String(world.registry.get_faction(fid).get("name_zh", fid)), pen], "warn")
	return {"ok": true}


func _pay_out_merit(world: CampaignWorld) -> void:
	if world.diplomacy.merit <= 0:
		return
	var g: int = world.diplomacy.merit * int(world.diplomacy.rank_cfg("mercenary").get("merit_gold_per_point", 4))
	world.player.gold += g
	world._log_event("结清未发放的战功赏金 +%d 第纳尔。" % g, "gold")
	world.diplomacy.merit = 0


func _add_merit(world: CampaignWorld, pts: int, why_zh: String) -> void:
	if pts <= 0 or world.diplomacy.player_status == "free":
		return
	world.diplomacy.merit += pts
	world.diplomacy.total_merit += pts
	world.armies.add_merit(world, pts)
	world._battle_notes.append("%s，战功 +%d" % [why_zh, pts])


func _on_player_attacked_party(world: CampaignWorld, p: CampaignParty) -> void:
	## Attacking a non-hostile lord/caravan immediately turns that faction hostile to the player;
	## attacking as an independent king starts a formal kingdom war; striking your own liege breaks the oath.
	if p == null or p.kind == "bandit" or p.kind == "militia" or world.is_tutorial_campaign:
		return
	var fid: String = p.faction_id
	var day: int = world.get_current_day()
	var ph: Dictionary = world.diplomacy.cfg("player_hostility")
	var hostile_rel: int = int(ph.get("hostile_relation", -30))
	var fname: String = String(world.registry.get_faction(fid).get("name_zh", fid))
	var king_starts_war: bool = world.diplomacy.player_status == "king" and world.diplomacy.is_kingdom(fid) \
		and fid != world.diplomacy.player_liege and not world.diplomacy.is_at_war(world.diplomacy.player_liege, fid)
	var already_hostile: bool = is_party_hostile_to_player(world, p)
	if already_hostile and not king_starts_war:
		return
	if fid == world.diplomacy.player_liege:
		var bpen: int = int(ph.get("betray_liege_relation_penalty", 40))
		world.armies.disband_player(world)
		world.conquest.release_player_fiefs(world)
		world.diplomacy.set_status("free", "", day)
		sync_player_caravan_allegiance(world)
		world.sieges.validate_player_camp(world)
		var b_now: int = world.change_faction_relation(fid, -bpen)
		if b_now > hostile_rel:
			world.change_faction_relation(fid, hostile_rel - b_now)
		world.quests.cancel_invalid(world, day)
		world._log_event("⚠ 你对自己效忠的%s拔剑相向！誓约破裂，该国已视你为敌。" % fname, "danger")
		return
	var pen: int = int(ph.get("attack_neutral_relation_penalty", 25))
	var now_rel: int = world.get_faction_relation(fid)
	if not already_hostile:
		now_rel = world.change_faction_relation(fid, -pen)
		if now_rel > hostile_rel:
			now_rel = world.change_faction_relation(fid, hostile_rel - now_rel)
	if king_starts_war:
		var war_why: String = "背弃停战协定" if world.diplomacy.truce_days_left(world.diplomacy.player_liege, fid, day) > 0 else "不宣而战"
		if world.diplomacy.declare_war(world.diplomacy.player_liege, fid, day, war_why):
			announce_war(world, world.diplomacy.player_liege, fid, war_why)
	world.quests.cancel_invalid(world, day)
	var tail_zh: String = "，双方已正式开战" if king_starts_war else ("，该国已视你为敌" if is_faction_hostile_to_player(world, fid) else "")
	world._log_event("⚠ 你攻击了%s的%s，关系降至 %d%s。" % [fname, p.name_zh, now_rel, tail_zh], "danger")


func _defeat_party_after_player_battle(world: CampaignWorld, p: CampaignParty) -> void:
	## The player beat this map party. Idempotent: a party already defeated / removed is skipped.
	if p == null:
		return
	var day: int = world.get_current_day()
	var fid: String = p.faction_id
	var mc: Dictionary = world.diplomacy.cfg("merit")
	match p.kind:
		"bandit":
			world.quests.on_party_defeated(world, p.id, "bandit", fid, day)
			world.npc_sim._remove_bandit_by_id(world, p.id)
		"militia":
			_complete_village_raid(world, p)
			world.npc_sim._remove_bandit_by_id(world, p.id)
		"lord":
			if p.respawn_timer_hours > 0.001:
				return
			var at_war: bool = not world.diplomacy.player_liege.is_empty() and world.diplomacy.is_at_war(world.diplomacy.player_liege, fid)
			var lh: CampaignHero = p.get_primary_lord_hero()
			var captured: bool = false
			var can_capture: bool = world.diplomacy.has_fief_rights() or (world.diplomacy.player_status == "mercenary" and at_war)
			if can_capture and lh != null and world.diplomacy.is_kingdom(fid):
				var cc: Dictionary = world.diplomacy.cfg("captivity")
				var chance: float = float(cc.get("base_capture_chance", 0.4)) + (float(cc.get("vassal_capture_bonus", 0.15)) if world.diplomacy.has_fief_rights() else 0.0)
				captured = world.rng.randf() < chance
			world.lord_relations.note_defeated(p.id, captured)
			world.overworld_battle_sim._defeat_lord(world, p, false)
			world.player.renown += 4
			if at_war:
				world.diplomacy.add_war_score(world.diplomacy.player_liege, fid, int(world.diplomacy.cfg("diplomacy").get("score_lord_defeated", 10)))
				_add_merit(world, int(mc.get("lord_defeated", 12)), "击败敌国领主 %s" % p.name_zh)
			if captured:
				world.diplomacy.captive_lords.append({
					"party_id": p.id, "hero_id": lh.id, "name_zh": lh.name_zh,
					"faction_id": fid, "level": lh.level, "day": day,
				})
				if at_war:
					world.diplomacy.add_war_score(world.diplomacy.player_liege, fid, int(world.diplomacy.cfg("diplomacy").get("score_lord_captured", 8)))
					_add_merit(world, int(mc.get("lord_captured", 10)), "俘获 %s" % lh.name_zh)
				world._battle_notes.append("俘获了 %s！可在「王国」面板索取赎金（约 %d 第纳尔）或释放以换取好感。" % [lh.name_zh, get_captive_ransom(world, world.diplomacy.captive_lords.size() - 1)])
				world._log_event("★ 俘获敌国领主 %s！" % lh.name_zh, "gold")
				world.record_chronicle("hero_captured", "战团俘获了%s。" % lh.name_zh,
					["hero:" + lh.id, world.chronicle_party_ref(world.player.id), "kingdom:" + fid])
			else:
				world._battle_notes.append("%s 负伤败走，退回领地重整。" % p.name_zh)
			world.quests.on_party_defeated(world, p.id, "lord", fid, day)
		"caravan":
			if p.respawn_timer_hours > 0.001:
				return
			world.overworld_battle_sim._defeat_caravan(world, p)
			if not world.diplomacy.player_liege.is_empty() and world.diplomacy.is_at_war(world.diplomacy.player_liege, fid):
				world.diplomacy.add_war_score(world.diplomacy.player_liege, fid, int(world.diplomacy.cfg("diplomacy").get("score_caravan_defeated", 4)))
				_add_merit(world, int(mc.get("caravan_defeated", 5)), "劫掠敌国商队 %s" % p.name_zh)
			world._battle_notes.append("%s 溃散，货物尽归你手。" % p.name_zh)
			world.quests.on_party_defeated(world, p.id, "caravan", fid, day)


func get_captive_ransom(world: CampaignWorld, idx: int) -> int:
	if idx < 0 or idx >= world.diplomacy.captive_lords.size():
		return 0
	var c: Dictionary = world.diplomacy.captive_lords[idx]
	var cc: Dictionary = world.diplomacy.cfg("captivity")
	var base: float = float(cc.get("ransom_gold_base", 400)) + float(cc.get("ransom_gold_per_level", 70)) * float(int(c.get("level", 1)))
	if world.diplomacy.has_fief_rights():
		base *= float(world.diplomacy.rank_cfg("vassal").get("lord_ransom_mult", 1.5))
	return int(round(base))


func _free_captive(world: CampaignWorld, idx: int, respawn_hours: float, escaped: bool = false) -> Dictionary:
	if idx < 0 or idx >= world.diplomacy.captive_lords.size():
		return {}
	var c: Dictionary = world.diplomacy.captive_lords[idx]
	world.diplomacy.captive_lords.remove_at(idx)
	var lord: CampaignParty = world.get_lord(String(c.get("party_id", "")))
	if lord != null:
		lord.respawn_timer_hours = maxf(1.0, respawn_hours)
		var note_zh: String = "%s趁夜逃脱了战团的拘押。" if escaped else "%s离开战团的拘押，获准回国。"
		world.record_chronicle("hero_released", note_zh % String(c.get("name_zh", lord.name_zh)),
			[world.chronicle_party_ref(lord.id), world.chronicle_party_ref(world.player.id), "kingdom:" + lord.faction_id])
	return c


func ransom_captive_lord(world: CampaignWorld, idx: int) -> Dictionary:
	if idx < 0 or idx >= world.diplomacy.captive_lords.size():
		return {"ok": false, "reason": "没有这名俘虏"}
	var gold: int = get_captive_ransom(world, idx)
	var c: Dictionary = _free_captive(world, idx, 36.0)
	var fid: String = String(c.get("faction_id", ""))
	var pen: int = int(world.diplomacy.cfg("player_hostility").get("ransom_lord_relation_penalty", 4))
	world.player.gold += gold
	if pen > 0:
		world.change_faction_relation(fid, -pen)
	world._log_event("%s 的家族付清赎金 %d 第纳尔，领主被护送回国（关系 -%d）。" % [String(c.get("name_zh", "")), gold, pen], "gold")
	return {"ok": true, "gold": gold}


func release_captive_lord(world: CampaignWorld, idx: int) -> Dictionary:
	if idx < 0 or idx >= world.diplomacy.captive_lords.size():
		return {"ok": false, "reason": "没有这名俘虏"}
	var c: Dictionary = _free_captive(world, idx, 12.0)
	world.lord_relations.note_released(String(c["party_id"]))
	var fid: String = String(c.get("faction_id", ""))
	var gain: int = int(world.diplomacy.cfg("player_hostility").get("release_lord_relation_gain", 12))
	var now_rel: int = world.change_faction_relation(fid, gain)
	world.player.renown += 3
	world._log_event("你以礼释放了 %s，%s上下感念你的骑士风度（关系 +%d → %d，声望 +3）。" % [
		String(c.get("name_zh", "")), String(world.registry.get_faction(fid).get("name_zh", fid)), gain, now_rel
	], "good")
	return {"ok": true, "relation": now_rel}


func is_settlement_raided(world: CampaignWorld, s: CampaignSettlement) -> bool:
	return s != null and s.raided_until_hour > world.campaign_hours


func get_raid_check(world: CampaignWorld, settlement_id: String) -> Dictionary:
	var s: CampaignSettlement = world.get_settlement(settlement_id)
	if s == null or s.kind != "village":
		return {"ok": false, "reason": "只能劫掠村庄"}
	if world.is_tutorial_campaign:
		return {"ok": false, "reason": "演练模式中不可劫掠"}
	if is_settlement_raided(world, s):
		return {"ok": false, "reason": "这里刚被洗劫过，已无可抢之物"}
	if not is_faction_hostile_to_player(world, s.faction_id):
		return {"ok": false, "reason": "只能劫掠敌对王国的村庄"}
	if world.player.get_ready_troops() < 4:
		return {"ok": false, "reason": "至少需要 4 名健康士兵"}
	return {"ok": true, "militia": _village_militia_count(world, s)}


func _village_militia_count(world: CampaignWorld, s: CampaignSettlement) -> int:
	var rc: Dictionary = world.diplomacy.cfg("raid")
	return int(rc["militia_base"]) + roundi(float(rc["militia_per_prosperity"]) * s.prosperity)


func start_village_raid(world: CampaignWorld, settlement_id: String) -> Dictionary:
	## Raises the village militia as an encounter; beating it completes the raid (_complete_village_raid).
	var chk: Dictionary = get_raid_check(world, settlement_id)
	if not bool(chk.get("ok", false)):
		return chk
	var s: CampaignSettlement = world.get_settlement(settlement_id)
	_cleanup_raid_militia(world)
	var m: CampaignParty = build_village_militia(world, s)
	if m.get_total_troops() <= 0:
		return {"ok": false, "reason": "村庄无人防守（数据缺失）"}
	world.bandits.append(m)
	world.bandit_by_id[m.id] = m
	world.pending_settlement_id = ""
	world.stop_player()
	world.pending_encounter_bandit_id = m.id
	world.encounter_initiator = "player"
	world._aggression_applied_for = m.id
	world._log_event("你下令劫掠 %s！%d 名民兵抄起草叉列阵抵抗。" % [s.name_zh, m.get_total_troops()], "danger")
	return {"ok": true, "party_id": m.id}


func build_village_militia(world: CampaignWorld, s: CampaignSettlement) -> CampaignParty:
	var m: CampaignParty = CampaignParty.new()
	m.id = "militia_%s" % s.id
	m.name_zh = "%s民兵" % s.name_zh
	m.kind = "militia"
	m.template_id = "village_militia"
	m.faction_id = s.faction_id
	m.color_hex = String(world.registry.get_faction(s.faction_id).get("primary_color", "#7D6B5D"))
	m.ai_tier = 1
	m.home_settlement_id = s.id
	m.pos = world.terrain.clamp_to_passable(s.pos + Vector2(1.6, 0.0))
	m.home_pos = m.pos
	m.target_pos = m.pos
	m.patrol_radius = 0.0
	var n: int = _village_militia_count(world, s)
	var t1: String = s.recruits_unit_id if world.registry.has_unit(s.recruits_unit_id) else CampaignSettlement._find_faction_t1_unit(world.registry, s.faction_id)
	var t0: String = CampaignSettlement._find_faction_t1_unit(world.registry, s.faction_id)
	if world.registry.has_unit(t1):
		m.add_troops(t1, maxi(1, n - n / 3))
	if world.registry.has_unit(t0):
		m.add_troops(t0, maxi(1, n / 3))
	return m


func _complete_village_raid(world: CampaignWorld, m: CampaignParty) -> void:
	var s: CampaignSettlement = world.get_settlement(m.home_settlement_id)
	if s == null:
		return
	var rc: Dictionary = world.diplomacy.cfg("raid")
	var loot: int = int(round(float(rc.get("loot_gold_base", 140)) + float(rc.get("loot_gold_per_prosperity", 120)) * s.prosperity))
	world.player.gold += loot
	var packs_arr: Array = rc.get("loot_food_packs", [2, 5]) as Array
	var packs: int = world.rng.randi_range(int(packs_arr[0]), int(packs_arr[1])) if packs_arr.size() >= 2 else 3
	var food_id: String = world.npc_sim._pick_regional_food_id(world, s.faction_id)
	if not food_id.is_empty():
		world.player.add_item(food_id, packs)
	apply_village_raid_damage(world, s, world.diplomacy.player_liege, world.player.id)
	var pen: int = int(world.diplomacy.cfg("player_hostility").get("raid_relation_penalty", 10))
	world.change_faction_relation(s.faction_id, -pen)
	if not world.diplomacy.player_liege.is_empty() and world.diplomacy.is_at_war(world.diplomacy.player_liege, s.faction_id):
		_add_merit(world, int(world.diplomacy.cfg("merit").get("village_raided", 4)), "焚掠 %s" % s.name_zh)
	world.quests.on_village_raided(world, s.faction_id, world.get_current_day())
	var food_name: String = String(world.item_catalog.get_item(food_id).get("name_zh", food_id)) if not food_id.is_empty() else ""
	var msg: String = "劫掠 %s 得手：+%d 第纳尔%s，关系 -%d。" % [s.name_zh, loot, ("、%s ×%d" % [food_name, packs]) if not food_name.is_empty() else "", pen]
	world._battle_notes.append(msg)
	world._log_event(msg, "warn")


func apply_village_raid_damage(world: CampaignWorld, s: CampaignSettlement, attacker_faction: String, raider_id: String = "") -> void:
	var rc: Dictionary = world.diplomacy.cfg("raid")
	s.raided_until_hour = world.campaign_hours + float(rc["raided_hours"])
	s.prosperity = maxf(0.3, s.prosperity * (1.0 - float(rc["prosperity_loss"])))
	s.recruits_available = 0
	var refs: Array[String] = ["settlement:" + s.id, "kingdom:" + s.faction_id, world.chronicle_party_ref(raider_id)]
	if not attacker_faction.is_empty():
		refs.append("kingdom:" + attacker_faction)
	world.record_chronicle("village_raided", "%s遭到劫掠。" % s.name_zh, refs)
	if world.diplomacy.is_at_war(attacker_faction, s.faction_id):
		world.diplomacy.add_war_score(attacker_faction, s.faction_id, int(world.diplomacy.cfg("diplomacy").get("score_village_raided", 3)))


func _cleanup_raid_militia(world: CampaignWorld) -> void:
	for i in range(world.bandits.size() - 1, -1, -1):
		if world.bandits[i].kind == "militia" and world.bandits[i].id != world.pending_encounter_bandit_id:
			world.bandit_by_id.erase(world.bandits[i].id)
			world.bandits.remove_at(i)


func notify_settlement_entered(world: CampaignWorld, settlement_id: String) -> void:
	var site: CampaignSettlement = world.get_settlement(settlement_id)
	if site != null and not is_faction_hostile_to_player(world, site.faction_id):
		world.intel.record_settlement_intel(world, site)
	world.quests.on_settlement_entered(world, settlement_id, world.get_current_day())


func pick_bandit_template_for_region(world: CampaignWorld, fid: String) -> Dictionary:
	var matches: Array[Dictionary] = []
	for t_var in world.bandit_templates:
		var t: Dictionary = t_var as Dictionary
		if String(t.get("region_faction", "")) == fid:
			matches.append(t)
	if matches.is_empty():
		for t_var2 in world.bandit_templates:
			matches.append(t_var2 as Dictionary)
	if matches.is_empty():
		return {}
	return matches[world.rng.randi_range(0, matches.size() - 1)]


func spawn_quest_bandits(world: CampaignWorld, template_id: String, near: CampaignSettlement, q: Dictionary) -> CampaignParty:
	if near == null:
		return null
	var tmpl: Dictionary = {}
	for t_var in world.bandit_templates:
		if String((t_var as Dictionary).get("id", "")) == template_id:
			tmpl = (t_var as Dictionary).duplicate(true)
	if tmpl.is_empty():
		return null
	var qt: Dictionary = world.quests.templates().get(String(q.get("type", "bandit_lair")), {}) as Dictionary
	var dist_arr: Array = qt.get("spawn_distance", [10.0, 18.0]) as Array
	var dist: float = world.rng.randf_range(float(dist_arr[0]), float(dist_arr[1])) if dist_arr.size() >= 2 else 14.0
	var ang: float = world.rng.randf_range(0.0, TAU)
	var spot: Vector2 = world.terrain.clamp_to_passable(near.pos + Vector2(cos(ang), sin(ang)) * dist)
	tmpl["spawn_center"] = [spot.x, spot.y]
	tmpl["spawn_radius"] = 3.0
	tmpl["patrol_radius"] = 6.0
	var b: CampaignParty = world.npc_sim._spawn_bandit_from_template(world, tmpl)
	if b == null:
		return null
	b.template_id = "quest_%s" % template_id
	b.pos = world._pick_passable_point_near(spot, 3.0)
	b.home_pos = spot
	b.name_zh = "【委托】%s" % b.name_zh
	b.encounter_cooldown = 2.0
	world.bandits.append(b)
	world.bandit_by_id[b.id] = b
	return b


func despawn_quest_party(world: CampaignWorld, party_id: String) -> void:
	var b: CampaignParty = world.get_bandit(party_id)
	if b != null and not b.is_in_overworld_battle() and world.pending_encounter_bandit_id != party_id:
		world.npc_sim._remove_bandit_by_id(world, party_id)


func ensure_story_courier(world: CampaignWorld) -> CampaignParty:
	var cc: Dictionary = world.quests.main_cfg().get("courier", {}) as Dictionary
	var pid: String = String(cc.get("party_id", "story_blackfeather"))
	var existing: CampaignParty = world.get_bandit(pid)
	if existing != null:
		return existing
	var center_arr: Array = cc.get("center", [30.0, -48.0]) as Array
	var center: Vector2 = Vector2(float(center_arr[0]), float(center_arr[1])) if center_arr.size() >= 2 else Vector2.ZERO
	var b: CampaignParty = CampaignParty.new()
	b.id = pid
	b.name_zh = String(cc.get("name_zh", "黑羽密使"))
	b.kind = "bandit"
	b.template_id = "story_courier"
	b.faction_id = "crownlands" if world.registry.get_all_faction_ids().has("crownlands") else "outlaws"
	b.color_hex = "#2B2B33"
	b.ai_tier = 3
	b.loot_mult = 1.6
	b.home_pos = world.terrain.clamp_to_passable(center)
	b.patrol_radius = float(cc.get("radius", 10.0))
	b.pos = world._pick_passable_point_near(b.home_pos, b.patrol_radius * 0.5)
	b.target_pos = b.pos
	for t_var in (cc.get("troops", []) as Array):
		var t: Dictionary = t_var as Dictionary
		if world.registry.has_unit(String(t.get("unit_id", ""))):
			b.add_troops(String(t["unit_id"]), int(t.get("count", 1)))
	var boss_id: String = String(cc.get("boss_template_id", ""))
	for bt_var in world.bandit_boss_templates:
		if String((bt_var as Dictionary).get("id", "")) == boss_id:
			b.heroes.append(CampaignHero.create_from_template(bt_var as Dictionary, true, "boss_%s" % pid))
			break
	if b.get_total_troops() <= 0:
		return null
	world.npc_sim._seed_npc_party_supplies(world, b, true)
	world.bandits.append(b)
	world.bandit_by_id[b.id] = b
	return b


func sanitize_kingdom_state(world: CampaignWorld) -> void:
	## Post-load consistency: captive lords must exist & stay off the map; fief must belong to the liege.
	for i in range(world.diplomacy.captive_lords.size() - 1, -1, -1):
		var c: Dictionary = world.diplomacy.captive_lords[i]
		var lord: CampaignParty = world.get_lord(String(c.get("party_id", "")))
		if lord == null or world.diplomacy.is_extinct(lord.faction_id) or lord.ai_state == "exile":
			world.diplomacy.captive_lords.remove_at(i)
		elif lord.respawn_timer_hours <= 0.001:
			lord.respawn_timer_hours = float(world.rules.get("lord_respawn_hours", 60.0))
			lord.troops.clear()
	for site_d: CampaignSettlement in world.settlements:
		world.garrison.ensure_granary(world, site_d)
		for j in range(site_d.dungeon_lords.size() - 1, -1, -1):
			var dl: Dictionary = site_d.dungeon_lords[j]
			var dlord: CampaignParty = world.get_lord(String(dl.get("lord_id", "")))
			if dlord == null or world.diplomacy.is_extinct(dlord.faction_id) or dlord.ai_state == "exile":
				site_d.dungeon_lords.remove_at(j)
			elif dlord.respawn_timer_hours <= 0.001:
				dlord.respawn_timer_hours = float(world.rules.get("lord_respawn_hours", 60.0))
				dlord.troops.clear()
	var liege: String = world.diplomacy.player_liege if world.diplomacy.has_fief_rights() else ""
	for sid: String in world.diplomacy.fief_ids.duplicate():
		var fief: CampaignSettlement = world.get_settlement(sid)
		if fief == null or liege.is_empty() or fief.faction_id != liege:
			world.diplomacy.fief_ids.erase(sid)
	# Old betrayal saves could lose the list but retain direct ownership on settlement records.
	for site: CampaignSettlement in world.settlements:
		if site.owner_lord_id == world.player.id and (liege.is_empty() or site.faction_id != liege):
			site.owner_lord_id = ""
			site.building_queue.clear()
	if world.get_ai_party(world.intercept_target_id) == null:
		world.intercept_target_id = ""
	for i in range(world.bandits.size() - 1, -1, -1):
		if world.bandits[i].kind == "militia" and world.bandits[i].id != world.pending_encounter_bandit_id:
			world.bandit_by_id.erase(world.bandits[i].id)
			world.bandits.remove_at(i)
