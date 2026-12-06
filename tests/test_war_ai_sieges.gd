extends SceneTree

const ATK: String = "aurelia"
const DEF: String = "frostmarch"
var _failed: int = 0


func _initialize() -> void:
	var long_run: bool = OS.get_cmdline_user_args().has("--year")
	if long_run:
		_test_year()
	else:
		_test_campaign_operation()
	print("War AI siege summary: %d failed" % _failed)
	quit(0 if _failed == 0 else 1)


func _check(ok: bool, label: String) -> void:
	if ok:
		print("PASS: ", label)
	else:
		_failed += 1
		printerr("FAIL: ", label)


func _test_campaign_operation() -> void:
	var world: CampaignWorld = CampaignWorld.new()
	world.start_new_campaign(ATK, "围城战略测试", 424242)
	var target: CampaignSettlement = world.get_settlement("frostmarch_keep_2")
	var home: CampaignSettlement = world.get_kingdom_capital(ATK)
	world.player.pos = home.pos
	world.waiting_in_camp = true
	world.time_speed = 2.5
	world.diplomacy.declare_war(ATK, DEF, 1, "边境围城测试")
	var cfg: Dictionary = world.rules["war_ai"] as Dictionary
	world.campaign_hours = (float(cfg["min_war_days"]) + 1.0) * 24.0
	world.last_daily_tick_day = world.get_current_day() - 1
	world.diplomacy.borders[CampaignDiplomacy.pair_key(ATK, DEF)] = 1
	var roster: Array[CampaignParty] = []
	for fid: String in [ATK, DEF]:
		var count: int = 0
		for lord: CampaignParty in world.lords:
			if lord.faction_id != fid or not lord.is_active_on_map():
				continue
			lord.pos = world.terrain.clamp_to_passable(target.pos + Vector2(-5.0 if fid == ATK else 6.0, 0.0))
			lord.rest_timer_hours = 0.0
			lord.troops.clear()
			var troop_n: int = maxi(50 if fid == ATK else 35, lord.target_troop_count)
			lord.add_troops("aurelia_knight" if fid == ATK else "frostmarch_knight", troop_n)
			roster.append(lord)
			count += 1
			if count == (3 if fid == ATK else 1):
				break
	world.lords = roster
	world.bandits.clear()
	target.garrison_troops = [{"unit_id": "frostmarch_recruit", "count": 12, "wounded": 0, "xp": 0}]
	world.war_ai.daily_tick(world)
	var siege: Dictionary = world.sieges.get_for_settlement(target.id)
	_check(not siege.is_empty() and siege.get("attacker_faction") == ATK and siege["attacker_party_ids"].size() == 3,
		"The marshal gathers three lords to march on a vulnerable adjacent fort")
	if siege.is_empty():
		return
	var id: String = String(siege["id"])
	var had_defender: bool = _has_defending_lord(siege)
	for _i: int in range(60):
		world.step(0.1)
		had_defender = had_defender or _has_defending_lord(siege)
		if not String(siege.get("relief_battle_id", "")).is_empty():
			break
	_check(had_defender,
		"A nearby defending lord receives a relief or fort defense objective")
	_check(world.sieges.get_player_siege(world).is_empty(), "An unjoined AI siege does not acquire the player")
	var payload: Dictionary = JSON.parse_string(JSON.stringify(world.to_dict())) as Dictionary
	var loaded: CampaignWorld = CampaignWorld.new()
	_check(loaded.load_from_dict(payload, world.registry) and not loaded.sieges.get_by_id(id).is_empty(),
		"AI siege survives a save round-trip")
	var old: Dictionary = payload.duplicate(true)
	old["schema_version"] = 7
	old.erase("war_ai")
	for site: Dictionary in old["settlements"]:
		site.erase("last_capture_day")
	_check(loaded.load_from_dict(old, world.registry) and loaded.get_settlement(target.id).faction_id == target.faction_id,
		"Pre-war-AI snapshots load without capture cooldown fields")


func _has_defending_lord(siege: Dictionary) -> bool:
	return not String(siege.get("relief_candidate_id", "")).is_empty() \
		or not String(siege.get("defend_party_id", "")).is_empty() \
		or not String(siege.get("relief_battle_id", "")).is_empty()


func _test_year() -> void:
	var seed: int = 424242
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--seed="):
			seed = int(arg.trim_prefix("--seed="))
	var world: CampaignWorld = CampaignWorld.new()
	world.start_new_campaign(ATK, "无人战役观测", seed)
	world.time_speed = 2.5
	world.player.pos = world.get_settlement("caelis_capital").pos
	world.stop_player()
	var ownership: Dictionary = {}
	for settlement: CampaignSettlement in world.settlements:
		if settlement.kind != "village":
			ownership[settlement.id] = settlement.faction_id
	var first_extinction: int = 0
	var captures: int = 0
	var last_raid_by_village: Dictionary = {}
	var raids: int = 0
	var last_day: int = 0
	print("Day,", ",".join(world.diplomacy.kingdoms), ",Captures")
	for _step_index: int in range(23000):
		world.waiting_in_camp = true
		world.player.encounter_cooldown = 10.0
		world.pending_encounter_bandit_id = ""
		world.pending_join_battle_id = ""
		world.step(0.1)
		var day: int = world.get_current_day()
		if day <= last_day:
			continue
		last_day = day
		if first_extinction == 0 and not world.diplomacy.extinct_kingdoms.is_empty():
			first_extinction = day
		var counts: Dictionary = {}
		for settlement: CampaignSettlement in world.settlements:
			if settlement.kind == "village":
				if settlement.raided_until_hour > float(last_raid_by_village.get(settlement.id, 0.0)):
					raids += 1
					last_raid_by_village[settlement.id] = settlement.raided_until_hour
				continue
			counts[settlement.faction_id] = int(counts.get(settlement.faction_id, 0)) + 1
			if ownership[settlement.id] != settlement.faction_id:
				captures += 1
				print("[capture] day=%d fort=%s %s>%s" % [day, settlement.id, ownership[settlement.id], settlement.faction_id])
				ownership[settlement.id] = settlement.faction_id
		var row: PackedStringArray = [str(day)]
		for fid: String in world.diplomacy.kingdoms:
			row.append(str(counts.get(fid, 0)))
		row.append(str(captures))
		print(",".join(row))
		if day >= 365:
			break
	_check(last_day == 365, "No-player simulation reaches day 365")
	_check(captures >= 3, "At least three forts change hands in one year (%d, seed %d)" % [captures, seed])
	_check(raids > 0, "Idle lords complete border raids during the year (%d)" % raids)
	_check(first_extinction == 0 or first_extinction >= 60, "No kingdom dies before day 60 (first=%d)" % first_extinction)
