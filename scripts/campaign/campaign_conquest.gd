class_name CampaignConquest
extends RefCounted
## Settlement ownership, attached villages, and the fallout when a kingdom loses its last fort.


func initialize_owners(world: CampaignWorld) -> void:
	for lord in world.lords:
		if lord.ai_state == "exile":
			continue
		var home: CampaignSettlement = world.get_settlement(lord.home_settlement_id)
		if home != null and home.faction_id != lord.faction_id:
			_move_home(lord, _nearest_fort(world, home.pos, lord.faction_id))
		var target: CampaignSettlement = world.get_settlement(lord.target_settlement_id)
		if lord.ai_state == "replenish" and target != null and target.faction_id != lord.faction_id:
			lord.rest_timer_hours = 0.0
			world._set_lord_replenish_target(lord)
	for fort in world.settlements:
		if fort.kind != "village" and fort.owner_lord_id.is_empty() and world.diplomacy.is_kingdom(fort.faction_id):
			var lord: CampaignParty = world.find_lord_for_settlement(fort)
			if lord != null:
				fort.owner_lord_id = lord.id
	for village in world.settlements:
		if village.kind == "village" and village.owner_lord_id.is_empty():
			var fort: CampaignSettlement = world.get_settlement(village.bound_to)
			if fort != null and fort.faction_id == village.faction_id:
				village.owner_lord_id = fort.owner_lord_id
	for sid in world.diplomacy.fief_ids:
		world.get_settlement(sid).owner_lord_id = world.player.id
	if world.diplomacy.has_fief_rights():
		for settlement in world.settlements:
			if settlement.owner_lord_id == world.player.id and settlement.faction_id == world.diplomacy.player_liege:
				world.diplomacy.add_fief(settlement.id)


func grant_player_fief(world: CampaignWorld, settlement: CampaignSettlement) -> void:
	settlement.owner_lord_id = world.player.id
	world.diplomacy.add_fief(settlement.id)
	world.hints.notify("fief_granted", {"settlement": settlement.name_zh, "settlement_id": settlement.id}, world)


func release_player_fiefs(world: CampaignWorld) -> void:
	for sid in world.diplomacy.fief_ids:
		var settlement: CampaignSettlement = world.get_settlement(sid)
		if settlement != null and settlement.owner_lord_id == world.player.id:
			settlement.owner_lord_id = _owner_for(world, settlement.faction_id, "")
			settlement.building_queue.clear()
	world.diplomacy.fief_ids.clear()


func owner_name(world: CampaignWorld, settlement: CampaignSettlement) -> String:
	if settlement.owner_lord_id == world.player.id:
		var player_hero: CampaignHero = world.player.get_player_hero()
		return player_hero.name_zh if player_hero != null else world.player.name_zh
	var lord: CampaignParty = world.get_lord(settlement.owner_lord_id)
	if lord != null:
		var hero: CampaignHero = lord.get_primary_lord_hero()
		return hero.name_zh if hero != null else lord.name_zh.trim_suffix("的部队")
	return "王国直辖" if world.diplomacy.is_kingdom(settlement.faction_id) else ""


func transfer_settlement(
	world: CampaignWorld,
	settlement_id: String,
	new_faction: String,
	new_owner_lord_id: String,
	cause: String
) -> Dictionary:
	var fort: CampaignSettlement = world.get_settlement(settlement_id)
	if fort == null or fort.kind == "village" or not world.diplomacy.is_kingdom(fort.faction_id):
		return {"ok": false, "reason_zh": "这处据点不可易主。"}
	if not world.diplomacy.is_kingdom(new_faction) or fort.faction_id == new_faction:
		return {"ok": false, "reason_zh": "没有可以接管此据点的敌国。"}
	var old_faction: String = fort.faction_id
	var new_owner: String = _owner_for(world, new_faction, new_owner_lord_id)
	var cfg: Dictionary = world.rules["conquest"] as Dictionary
	# Undeployed defenders and the wounded only evacuate with their own lord if that lord is nearby, capped to target_troop_count.
	var former_lord: CampaignParty = world.find_lord_for_settlement(fort)
	var evacuate_radius: float = float(cfg.get("lord_evacuate_radius", 4.5))
	if fort.owner_lord_id != world.player.id and former_lord != null and former_lord.is_active_on_map() \
			and former_lord.pos.distance_to(fort.pos) <= evacuate_radius:
		var cap_room: int = maxi(0, former_lord.target_troop_count - former_lord.get_total_troops())
		for stack in fort.garrison_troops:
			if cap_room <= 0:
				break
			var scount: int = int(stack["count"])
			if scount <= 0:
				continue
			var take: int = mini(scount, cap_room)
			var swound: int = mini(int(stack["wounded"]), take)
			var sxp: int = int(round(float(int(stack["xp"])) * float(take) / float(scount)))
			former_lord.add_troops(String(stack["unit_id"]), take, swound, sxp)
			cap_room -= take

	_take_ownership(world, fort, new_faction, new_owner)
	fort.last_capture_day = world.get_current_day()
	fort.prosperity *= 1.0 - float(cfg["prosperity_loss_on_capture"])
	var left_ratio: float = float(cfg.get("player_capture_garrison_ratio", 0.0)) if new_owner == world.player.id else float(cfg["garrison_left_ratio"])
	var garrison_size: int = roundi(float(world.garrison.capacity(world, fort)) * left_ratio)
	world.garrison.reseed(world, fort, garrison_size)
	var victor_is_player: bool = (cause == "player_siege" or new_owner == world.player.id)
	var liberated: Dictionary = world.garrison.liberate_dungeon(world, fort, new_faction, victor_is_player)
	var villages: int = 0
	for village in world.settlements:
		if village.kind == "village" and village.bound_to == fort.id:
			_take_ownership(world, village, new_faction, new_owner)
			world.fief_economy.on_settlement_captured(world, village)
			villages += 1

	_relocate_lords(world, fort, old_faction)
	world.diplomacy.add_war_score(new_faction, old_faction, int((cfg["war_score_capture"] as Dictionary)[fort.kind]))
	if cause == "player_siege":
		world.change_faction_relation(old_faction, int(cfg["relation_penalty_capture"]))
	world.fief_economy.on_settlement_captured(world, fort)
	world.stop_hostile_town_rest(fort)
	world.village_raids.cancel_invalid(world)
	world.quests.cancel_invalid(world, world.get_current_day())
	var name_zh: String = String(world.registry.get_faction(new_faction).get("name_zh", new_faction))
	var village_note: String = "，%d 座附属村庄一同易主" % villages if villages > 0 else ""
	var owner_note: String = "，封给你管辖" if new_owner == world.player.id else ""
	var freed_n: int = int(liberated.get("freed_troops", 0))
	var freed_lords: Array = liberated.get("freed_lords", []) as Array
	var lib_note: String = ""
	if freed_n > 0 or not freed_lords.is_empty():
		var parts: PackedStringArray = PackedStringArray()
		if freed_n > 0:
			parts.append("解救 %d 名俘虏" % freed_n)
		if not freed_lords.is_empty():
			parts.append("释放 %s" % "、".join(freed_lords))
		lib_note = "（%s）" % "，".join(parts)
	var message: String = "%s攻陷了%s%s%s%s！" % [name_zh, fort.name_zh, village_note, owner_note, lib_note]
	world.diplomacy.log_event(world.get_current_day(), message, "good")
	world._log_event(message, "gold")
	if not daily_tick(world, old_faction, new_faction):
		world.diplomacy.compute_borders(world.settlements)
	return {"ok": true, "message_zh": message, "owner_lord_id": new_owner, "villages": villages, "liberated": liberated}


func daily_tick(world: CampaignWorld, captured_from: String = "", captor: String = "") -> bool:
	var fort_factions: Dictionary = {}
	for settlement in world.settlements:
		if settlement.kind != "village":
			fort_factions[settlement.faction_id] = true
	var changed: bool = false
	for fid in world.diplomacy.kingdoms:
		if world.diplomacy.is_kingdom(fid) and not fort_factions.has(fid):
			_eliminate(world, fid, captor if fid == captured_from else "")
			changed = true
	if changed:
		world.diplomacy.compute_borders(world.settlements)
	return changed


func _owner_for(world: CampaignWorld, fid: String, preferred_id: String) -> String:
	if preferred_id == world.player.id and world.diplomacy.player_liege == fid and world.diplomacy.has_fief_rights():
		return preferred_id
	var preferred: CampaignParty = world.get_lord(preferred_id)
	if preferred != null and preferred.faction_id == fid and preferred.ai_state != "exile":
		return preferred.id
	var ruler: CampaignParty = world.get_kingdom_ruler(fid)
	return ruler.id if ruler != null else ""


func _take_ownership(world: CampaignWorld, settlement: CampaignSettlement, faction: String, owner: String) -> void:
	if owner == world.player.id:
		grant_player_fief(world, settlement)
	else:
		if world.diplomacy.fief_ids.has(settlement.id):
			world.diplomacy.fief_ids.erase(settlement.id)
			world._log_event("你失去了封地「%s」。" % settlement.name_zh, "warn")
		settlement.owner_lord_id = owner
	var former: String = settlement.faction_id
	settlement.change_faction(world.registry, faction)
	if former != faction and settlement.kind != "village":
		var name: String = String(world.registry.get_faction(faction).get("name_zh", faction))
		world.record_chronicle("settlement_taken", "%s易主，现归%s管辖。" % [settlement.name_zh, name],
			["settlement:" + settlement.id, "kingdom:" + former, "kingdom:" + faction, world.chronicle_party_ref(owner)],
			{"former_faction": former, "new_faction": faction})
	world.quests.offers.erase(settlement.id)
	if settlement.kind == "town":
		# A new regional equilibrium develops over time without destroying the current inventory.
		settlement.market_target_stock.clear()
		settlement.tavern_mercenaries.clear()
		settlement.offered_bounty.clear()


func _relocate_lords(world: CampaignWorld, fallen: CampaignSettlement, old_faction: String) -> void:
	var home: CampaignSettlement = _nearest_fort(world, fallen.pos, old_faction)
	if home == null:
		return # The remaining court leaves the map when the kingdom is declared extinct.
	for lord in world.lords:
		if lord.faction_id != old_faction:
			continue
		if lord.home_settlement_id == fallen.id:
			_move_home(lord, home)
		if lord.target_settlement_id == fallen.id:
			lord.rest_timer_hours = 0.0
			world._set_lord_replenish_target(lord)


func _eliminate(world: CampaignWorld, fid: String, conqueror: String) -> void:
	if world.diplomacy.player_liege == fid:
		world.armies.disband_player(world)
	world.diplomacy.eliminate_kingdom(fid)
	for i: int in range(world.diplomacy.captive_lords.size() - 1, -1, -1):
		if String(world.diplomacy.captive_lords[i].get("faction_id", "")) == fid:
			world.diplomacy.captive_lords.remove_at(i)
	for settlement in world.settlements:
		for j: int in range(settlement.dungeon_lords.size() - 1, -1, -1):
			if String(settlement.dungeon_lords[j].get("faction_id", "")) == fid:
				settlement.dungeon_lords.remove_at(j)
	for village in world.settlements:
		if village.faction_id != fid or village.kind != "village":
			continue
		var nearest: CampaignSettlement = _nearest_fort(world, village.pos)
		if nearest != null:
			village.bound_to = nearest.id
			_take_ownership(world, village, nearest.faction_id, nearest.owner_lord_id)
			world.fief_economy.on_settlement_captured(world, village)
	for party: CampaignParty in world.lords + world.caravans:
		if party.faction_id == fid and not party.is_player_caravan():
			if party.kind == "lord":
				world.clear_lord_campaign_operations(party.id)
				var lord_hero: CampaignHero = party.get_primary_lord_hero()
				var lord_label: String = lord_hero.name_zh if lord_hero != null else party.name_zh
				world.record_chronicle("hero_exiled", "%s在王国灭亡后流亡。" % lord_label,
					[world.chronicle_party_ref(party.id), "kingdom:" + fid])
			party.ai_state = "exile"
			party.home_settlement_id = ""
			party.active_battle_id = ""
			party.target_settlement_id = ""
			party.target_party_id = ""
			party.is_moving = false
			party.nav_path.clear()
	for battle: OverworldBattle in world.overworld_battles.duplicate():
		world._prune_stale_battle_parties(battle)
		if battle.side_a_ids.is_empty() or battle.side_b_ids.is_empty():
			world._finalize_overworld_battle(battle)
	var foe: CampaignParty = world.get_ai_party(world.pending_encounter_bandit_id)
	if foe != null and foe.faction_id == fid:
		world.pending_encounter_bandit_id = ""
		world.retreat_failed_bandit_id = ""
		world.encounter_initiator = "player"
	world.sieges.cancel_for_kingdom(world, fid)
	world.village_raids.cancel_invalid(world)
	world.quests.cancel_invalid(world, world.get_current_day())
	world.quests.on_kingdom_extinct(world, fid, world.get_current_day())
	if world.diplomacy.player_liege == fid:
		world._pay_out_merit()
		release_player_fiefs(world)
		world.diplomacy.set_status("free", "", world.get_current_day())
		if world.player.faction_id == fid and fid == CampaignCrown.REALM_ID:
			world.player.faction_id = world.registry.faction_culture(fid)
			world.player.color_hex = String(world.registry.get_faction(world.player.faction_id).get("secondary_color", world.player.color_hex))
		world.sync_player_caravan_allegiance()
		world._log_event("效忠的王国已经灭亡，战团恢复自由身。", "warn")
	var faction_name: String = String(world.registry.get_faction(fid).get("name_zh", fid))
	var message: String = "%s失去最后一处城池，领主流亡，王国灭亡。" % faction_name
	world.diplomacy.log_event(world.get_current_day(), message, "danger")
	world._log_event(message, "danger")
	var refs: Array[String] = ["kingdom:" + fid]
	if not conqueror.is_empty():
		refs.append("kingdom:" + conqueror)
	world.record_chronicle("kingdom_extinct", message, refs, {"extinct_faction": fid, "conqueror": conqueror})


func _move_home(lord: CampaignParty, home: CampaignSettlement) -> void:
	if home != null:
		lord.home_settlement_id = home.id
		lord.home_pos = home.pos


func _nearest_fort(world: CampaignWorld, origin: Vector2, faction: String = "") -> CampaignSettlement:
	var nearest: CampaignSettlement = null
	var best_distance: float = INF
	for fort in world.settlements:
		if fort.kind == "village" or not world.diplomacy.is_kingdom(fort.faction_id):
			continue
		if not faction.is_empty() and fort.faction_id != faction:
			continue
		var distance: float = fort.pos.distance_squared_to(origin)
		if distance < best_distance:
			best_distance = distance
			nearest = fort
	return nearest
