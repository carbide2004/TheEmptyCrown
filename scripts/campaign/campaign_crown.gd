class_name CampaignCrown
extends RefCounted
## Independence, royal privileges, and the first campaign ending reached.

const REALM_ID: String = "player_realm"
const DATA_PATH: String = "res://data/campaign_endings.json"

var data: Dictionary = {}
var faction: Dictionary = {}
var ending: Dictionary = {}
var ending_seen: bool = false
var battle_count: int = 0
var pre_war_relations: Dictionary = {}


func load_data() -> bool:
	if data.is_empty():
		data = JSON.parse_string(FileAccess.get_file_as_string(DATA_PATH)) as Dictionary
	return not data.is_empty()


func reset() -> void:
	faction.clear()
	ending.clear()
	ending_seen = false
	battle_count = 0
	pre_war_relations.clear()


func founding_check(world: CampaignWorld) -> Dictionary:
	if world.is_tutorial_campaign or not faction.is_empty():
		return _denied("此战役已无可用的建国名额。")
	var holdings: Array[CampaignSettlement] = owned_forts(world)
	if holdings.is_empty():
		return _denied("拥有至少一座城镇或城堡后才能自立。")
	if not world.sieges.get_player_siege(world).is_empty() or not world.active_battle_context.is_empty() \
			or not world.pending_encounter_bandit_id.is_empty() or not world.pending_join_battle_id.is_empty():
		return _denied("先结束眼前的战事。")
	return {"ok": true}


func found(world: CampaignWorld, requested_name: String, flag: Color) -> Dictionary:
	var check: Dictionary = founding_check(world)
	if not bool(check["ok"]):
		return check
	var name_zh: String = requested_name.strip_edges()
	var cfg: Dictionary = data["founding"] as Dictionary
	if name_zh.is_empty() or name_zh.length() > int(cfg["name_max_length"]) or "\n" in name_zh:
		return _denied("国号须为 1 至 %d 个字符。" % int(cfg["name_max_length"]))
	for fid: String in world.diplomacy.kingdoms:
		if String(world.registry.get_faction(fid).get("name_zh", "")) == name_zh:
			return _denied("这个国号已被使用。")
	var former_liege: String = world.diplomacy.player_liege
	var culture: String = world.player.faction_id
	var forts: Array[CampaignSettlement] = owned_forts(world)
	var fort_ids: Array[String] = []
	for fort: CampaignSettlement in forts:
		fort_ids.append(fort.id)
	faction = {"id": REALM_ID, "name_zh": name_zh, "name_en": name_zh,
		"primary_color": flag.to_html(false), "secondary_color": flag.lightened(0.35).to_html(false),
		"culture_id": culture, "is_major_kingdom": true, "seat_id": forts[0].id}
	_install_faction(world)
	world._pay_out_merit()
	if not world.armies.get_player_army(world).is_empty():
		world.armies.disband_player(world)
	world.diplomacy.fief_ids.clear()
	world.diplomacy.set_status("king", REALM_ID, world.get_current_day())
	world.player.faction_id = REALM_ID
	world.player.color_hex = String(faction["primary_color"])
	world.sync_player_caravan_allegiance()
	for site: CampaignSettlement in world.settlements:
		if fort_ids.has(site.id) or fort_ids.has(site.bound_to):
			site.change_faction(world.registry, REALM_ID)
			world.conquest.grant_player_fief(world, site)
			world.quests.offers.erase(site.id)
		elif site.owner_lord_id == world.player.id:
			var home: CampaignSettlement = world.get_settlement(site.bound_to)
			site.owner_lord_id = home.owner_lord_id if home != null else ""
			site.building_queue.clear()
	world.conquest.initialize_owners(world)
	world.conquest.daily_tick(world)
	world.diplomacy.compute_borders(world.settlements)
	world._log_event("★ %s宣布独立，你成为新王国的君主！" % name_zh, "gold")
	var refs: Array[String] = ["kingdom:" + REALM_ID, world.chronicle_party_ref(world.player.id)]
	if not former_liege.is_empty():
		refs.append("kingdom:" + former_liege)
	for fort_id: String in fort_ids:
		refs.append("settlement:" + fort_id)
	world.record_chronicle("kingdom_founded", "%s宣布独立建国。" % name_zh, refs)
	if world.diplomacy.declare_war(REALM_ID, former_liege, world.get_current_day(), "封臣宣布独立"):
		world.announce_war(REALM_ID, former_liege, "封臣宣布独立")
	world.quests.cancel_invalid(world, world.get_current_day())
	check_ending(world)
	return {"ok": true, "message_zh": "%s正式立国。" % name_zh}


func owned_forts(world: CampaignWorld) -> Array[CampaignSettlement]:
	var forts: Array[CampaignSettlement] = []
	for site: CampaignSettlement in world.settlements:
		if site.owner_lord_id == world.player.id and site.kind in ["town", "castle"]:
			forts.append(site)
	return forts


func grant_companion_fief(world: CampaignWorld, hero_id: String, fort_id: String) -> Dictionary:
	var hero: CampaignHero = world.player.get_hero(hero_id)
	var fort: CampaignSettlement = world.get_settlement(fort_id)
	if world.diplomacy.player_status != "king" or hero == null or hero.is_player or not hero.alive:
		return _denied("只有君主才能册封健在的同伴。")
	if fort == null or not owned_forts(world).has(fort):
		return _denied("只能授予你自己的城镇或城堡。")
	var cfg: Dictionary = data["founding"] as Dictionary
	var lord: CampaignParty = CampaignParty.new()
	lord.id = "vassal_" + hero.id
	lord.template_id = lord.id
	lord.kind = "lord"
	lord.name_zh = "%s的部队" % hero.name_zh
	lord.faction_id = REALM_ID
	lord.color_hex = String(faction["primary_color"])
	lord.ai_tier = int(cfg["companion_ai_tier"])
	lord.patrol_radius = float(cfg["companion_patrol_radius"])
	lord.target_troop_count = int(cfg["companion_retinue"])
	lord.pos = fort.pos
	lord.target_pos = fort.pos
	lord.home_pos = fort.pos
	lord.home_settlement_id = fort.id
	lord.ai_state = "patrol"
	lord.renown = initial_lord_renown(hero)
	lord.lord_retinue_pool = [{"unit_id": fort.recruits_unit_id, "weight": 1}]
	lord.add_troops(fort.recruits_unit_id, lord.target_troop_count)
	world.player.heroes.erase(hero)
	world.player.clear_roles_for_hero(hero_id)
	world.player.battle_heroes_pref.erase(hero_id)
	if world.player.battle_commander_hero_id == hero_id:
		world.player.battle_commander_hero_id = world.player.get_player_hero().id
	hero.is_lord = true
	hero.faction_id = REALM_ID
	lord.heroes.append(hero)
	world._seed_npc_party_supplies(lord)
	world.lords.append(lord)
	for site: CampaignSettlement in world.settlements:
		if (site == fort or site.bound_to == fort.id) and site.owner_lord_id == world.player.id:
			site.owner_lord_id = lord.id
			world.diplomacy.fief_ids.erase(site.id)
	var message: String = "%s获封%s，率领自己的部队效忠王国。" % [hero.name_zh, fort.name_zh]
	world._log_event(message, "gold")
	return {"ok": true, "message_zh": message}


func invite_lord(world: CampaignWorld, lord_id: String) -> Dictionary:
	if world.diplomacy.player_status != "king":
		return _denied("你需要自己的王国才能招揽领主。")
	var check: Dictionary = world.lord_relations.defection_check(world, lord_id)
	if not bool(check["ok"]):
		return check
	check = world.lord_relations._nearby_check(world, lord_id)
	if not bool(check["ok"]):
		return check
	var lord: CampaignParty = world.get_lord(lord_id)
	var home: CampaignSettlement = capital(world)
	if home == null or lord.is_in_overworld_battle() or world.war_ai.has_mission(lord_id) \
			or not world.armies.army_for_party(lord_id).is_empty() or world.village_raids.has_mission(lord_id):
		return _denied("这位领主正在执行军务，稍后再谈。")
	var old_faction: String = lord.faction_id
	for site: CampaignSettlement in world.settlements:
		if site.owner_lord_id == lord.id and site.faction_id == old_faction:
			site.owner_lord_id = ""
	lord.faction_id = REALM_ID
	lord.color_hex = String(faction["primary_color"])
	lord.home_settlement_id = home.id
	lord.home_pos = home.pos
	lord.rest_timer_hours = 0.0
	lord.get_primary_lord_hero().faction_id = REALM_ID
	world._set_lord_navigation_intent(lord, "patrol")
	lord.target_pos = lord.pos
	world.conquest.initialize_owners(world)
	var message: String = "%s接受邀请，转而效忠%s。" % [lord.get_primary_lord_hero().name_zh, String(faction["name_zh"])]
	world._log_event(message, "gold")
	return {"ok": true, "message_zh": message}


func set_war(world: CampaignWorld, other: String, at_war: bool) -> Dictionary:
	if world.diplomacy.player_status != "king" or other == REALM_ID or not world.diplomacy.is_kingdom(other):
		return _denied("无法向该势力提出外交决定。")
	var day: int = world.get_current_day()
	if at_war:
		if world.diplomacy.truce_days_left(REALM_ID, other, day) > 0:
			return _denied("停战尚未到期。")
		var rel_before: int = world.get_faction_relation(other)
		if not world.diplomacy.declare_war(REALM_ID, other, day, "新王国宣战"):
			return _denied("双方已经交战。")
		pre_war_relations[other] = rel_before
		var war_pen: int = maxi(0, int(world.diplomacy.cfg("diplomacy").get("declare_war_relation_penalty", 20)))
		if war_pen > 0:
			world.change_faction_relation(other, -war_pen)
		world.announce_war(REALM_ID, other, "新王国宣战")
	else:
		var terms: Dictionary = world.diplomacy.propose_royal_peace(other, day, world.player.gold)
		if not bool(terms["ok"]):
			return terms
		world.player.gold -= int(terms["tribute"])
		world.diplomacy.store_truce(REALM_ID, other, day)
		var relation: int = world.get_faction_relation(other)
		var threshold: int = int(world.diplomacy.cfg("player_hostility")["hostile_relation"])
		var floor: int = threshold + int(world.diplomacy.cfg("diplomacy")["royal_truce_relation_margin"])
		var has_baseline: bool = pre_war_relations.has(other)
		var baseline: int = int(pre_war_relations.get(other, floor))
		pre_war_relations.erase(other)
		if (not has_baseline) or baseline > threshold:
			var target_floor: int = mini(floor, baseline) if has_baseline else floor
			if relation < target_floor:
				world.change_faction_relation(other, target_floor - relation)
		world.announce_peace(REALM_ID, other, terms)
	return {"ok": true, "message_zh": "已宣战。" if at_war else "已达成停战。"}


func capital(world: CampaignWorld) -> CampaignSettlement:
	var seat: CampaignSettlement = world.get_settlement(String(faction.get("seat_id", "")))
	if seat != null and seat.faction_id == REALM_ID:
		return seat
	for site: CampaignSettlement in world.settlements:
		if site.faction_id == REALM_ID and site.kind in ["town", "castle"]:
			return site
	return null


func check_ending(world: CampaignWorld) -> void:
	if world.is_tutorial_campaign or not ending.is_empty():
		return
	var liege: String = world.diplomacy.player_liege
	var all_towns: int = 0
	var controlled_towns: int = 0
	var controlled_forts: int = 0
	var personal_forts: int = 0
	var standing: String = world.diplomacy.player_status
	for site: CampaignSettlement in world.settlements:
		if site.kind == "town" and world.diplomacy.is_kingdom(site.faction_id):
			all_towns += 1
			if site.faction_id == liege:
				controlled_towns += 1
		if site.kind in ["town", "castle"] and site.faction_id == liege:
			controlled_forts += 1
			if standing == "king" or (standing == "vassal" and site.owner_lord_id == world.player.id):
				personal_forts += 1
	var id: String = ""
	var conditions: Dictionary = data["endings"] as Dictionary
	var town_share: float = float(controlled_towns) / float(maxi(1, all_towns))
	if standing == "king" and town_share >= float(conditions["unify"]["town_share"]):
		id = "unify"
	elif standing == "vassal" and town_share >= float(conditions["support"]["town_share"]) and _leads_renown(world, liege):
		id = "support"
	elif world.quests.is_main_done():
		var friends: int = 0
		for fid: String in world.diplomacy.kingdoms:
			if fid != REALM_ID and world.diplomacy.is_kingdom(fid) and world.get_faction_relation(fid) >= int(conditions["council"]["min_relation"]):
				friends += 1
		if friends >= int(conditions["council"]["friendly_realms"]) or personal_forts >= int(conditions["council"]["fort_count"]):
			id = "council"
	if id.is_empty():
		return
	ending = {"id": id, "day": world.get_current_day(), "battles": battle_count,
		"towns": controlled_towns, "forts": controlled_forts, "all_towns": all_towns,
		"title_zh": conditions[id]["title_zh"], "description_zh": conditions[id]["description_zh"]}
	var message: String = "★ 达成战役终局：%s。" % String(ending["title_zh"])
	world._log_event(message, "gold")
	var refs: Array[String] = [world.chronicle_party_ref(world.player.id)]
	if not liege.is_empty():
		refs.append("kingdom:" + liege)
	world.record_chronicle("campaign_ending", message, refs)


func _leads_renown(world: CampaignWorld, fid: String) -> bool:
	for lord: CampaignParty in world.lords:
		if lord.faction_id == fid and lord.renown > world.player.renown:
			return false
	return true


func initial_lord_renown(hero: CampaignHero) -> int:
	return hero.level * int(data["renown"]["lord_per_level"])


func note_lord_victory(lord: CampaignParty) -> void:
	lord.renown += int(data["renown"]["lord_battle_victory"])


func to_dict() -> Dictionary:
	return {
		"faction": faction.duplicate(),
		"ending": ending.duplicate(),
		"ending_seen": ending_seen,
		"battle_count": battle_count,
		"pre_war_relations": pre_war_relations.duplicate(true),
	}


func load_from_dict(world: CampaignWorld, saved: Dictionary) -> void:
	reset()
	faction = (saved.get("faction", {}) as Dictionary).duplicate()
	ending = (saved.get("ending", {}) as Dictionary).duplicate()
	ending_seen = bool(saved.get("ending_seen", false))
	battle_count = int(saved.get("battle_count", 0))
	var raw_pre: Variant = saved.get("pre_war_relations", {})
	if raw_pre is Dictionary:
		for k_var in (raw_pre as Dictionary).keys():
			pre_war_relations[String(k_var)] = int((raw_pre as Dictionary)[k_var])
	if not faction.is_empty():
		_install_faction(world)


func _install_faction(world: CampaignWorld) -> void:
	world.registry = world.registry.with_runtime_faction(faction)
	if not world.diplomacy.kingdoms.has(REALM_ID):
		world.diplomacy.kingdoms.append(REALM_ID)


func _denied(reason: String) -> Dictionary:
	return {"ok": false, "reason_zh": reason}
