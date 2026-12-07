class_name CampaignFiefEconomy
extends RefCounted
## Fief construction, workshop production, and ownership of existing map caravans.

const DATA_PATH: String = "res://data/buildings.json"

var buildings: Dictionary = {}
var workshops: Dictionary = {}


func load_data() -> bool:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(DATA_PATH))
	if not parsed is Dictionary or not parsed.get("buildings") is Dictionary or not parsed.get("workshops") is Dictionary:
		push_error("CampaignFiefEconomy: Invalid data at %s" % DATA_PATH)
		return false
	buildings = parsed["buildings"]
	workshops = parsed["workshops"]
	return true


func building_effect(fief: CampaignSettlement, effect: String, base: float = 0.0) -> float:
	if fief != null:
		for id in fief.completed_buildings:
			base += float((buildings.get(id, {}) as Dictionary).get("effects", {}).get(effect, 0.0))
	return base


func fief_tax(world: CampaignWorld, fief: CampaignSettlement) -> int:
	if fief == null or world.is_settlement_raided(fief):
		return 0
	var base: float = float(world.diplomacy.rank_cfg("vassal").get("fief_weekly_income_base", 120))
	var cap: float = float(world.rules["fief_economy"]["prosperity_cap"])
	return roundi(base * clampf(fief.prosperity, 0.3, cap) * building_effect(fief, "tax_mult", 1.0))


func building_check(world: CampaignWorld, fief: CampaignSettlement, id: String) -> Dictionary:
	var spec: Dictionary = buildings.get(id, {}) as Dictionary
	if fief == null or spec.is_empty() or not (spec["kinds"] as Array).has(fief.kind):
		return _denied("此处不能建造该建筑。")
	if world.player == null or world.is_tutorial_campaign or fief.owner_lord_id != world.player.id:
		return _denied("只能在自己管辖的封地建设。")
	if fief.completed_buildings.has(id):
		return _denied("该建筑已完工。")
	for order in fief.building_queue:
		if order["building_id"] == id:
			return _denied("该建筑已在建造队列。")
	if _work_paused(world, fief):
		return _denied("围城或劫掠期间暂停建设。")
	if not _is_present(world, fief):
		return _denied("抵达封地后才能下达建造命令。")
	if world.player.gold < int(spec["cost"]):
		return _denied("第纳尔不足。")
	return {"ok": true}


func queue_building(world: CampaignWorld, fief: CampaignSettlement, id: String) -> Dictionary:
	var check: Dictionary = building_check(world, fief, id)
	if not bool(check["ok"]):
		return check
	var spec: Dictionary = buildings[id]
	world.player.gold -= int(spec["cost"])
	fief.building_queue.append({"building_id": id, "days_left": int(spec["days"])})
	return {"ok": true}


func daily_tick(world: CampaignWorld) -> void:
	var cap: float = float(world.rules["fief_economy"]["prosperity_cap"])
	var active_player_projects: int = 0
	for fief in world.settlements:
		if (fief.completed_buildings.is_empty() and fief.building_queue.is_empty()) or _work_paused(world, fief):
			continue
		# A project takes full days. Its effect starts once complete.
		var growth: float = building_effect(fief, "prosperity_growth")
		if growth > 0.0 and fief.prosperity < cap:
			fief.prosperity = minf(cap, fief.prosperity + growth)
		if fief.building_queue.is_empty():
			continue
		var head: Dictionary = fief.building_queue[0]
		var id: String = String(head["building_id"])
		if not buildings.has(id):
			fief.building_queue.pop_front()
			continue
		if world.player != null and fief.owner_lord_id == world.player.id:
			active_player_projects += 1
		head["days_left"] = int(head["days_left"]) - 1
		if int(head["days_left"]) <= 0:
			fief.building_queue.pop_front()
			fief.completed_buildings.append(id)
			if world.player != null and fief.owner_lord_id == world.player.id:
				world._log_event("%s的%s已完工。" % [fief.name_zh, buildings[id]["name_zh"]], "good")
				world._grant_skill_xp_with_log(world.player.get_role_holder("engineer"), "engineering", 24.0)
				world._grant_skill_xp_with_log(world.player.get_role_holder("quartermaster"), "steward", 18.0)
	if active_player_projects > 0 and world.player != null:
		world._grant_skill_xp_with_log(world.player.get_role_holder("engineer"), "engineering", minf(10.5, float(active_player_projects) * 3.5))


func _work_paused(world: CampaignWorld, fief: CampaignSettlement) -> bool:
	return world.is_settlement_raided(fief) or not world.sieges.get_for_settlement(fief.id).is_empty()


func on_settlement_captured(world: CampaignWorld, fief: CampaignSettlement) -> void:
	# Completed buildings belong to the land. A conquest cancels unfinished work.
	fief.building_queue.clear()
	if not fief.workshop_id.is_empty() and world.is_faction_hostile_to_player(fief.faction_id):
		world._log_event("%s易主，你的%s被充公。" % [fief.name_zh, workshops.get(fief.workshop_id, {}).get("name_zh", "工坊")], "danger")
		fief.workshop_id = ""
		fief.workshop_last_profit = 0


func workshop_check(world: CampaignWorld, town: CampaignSettlement, id: String) -> Dictionary:
	var spec: Dictionary = workshops.get(id, {}) as Dictionary
	if spec.is_empty():
		return _denied("没有这类工坊。")
	var check: Dictionary = _business_check(world, town)
	if not bool(check["ok"]):
		return check
	if not town.workshop_id.is_empty():
		return _denied("每城只能持有一间工坊。")
	if world.player.gold < int(spec["cost"]):
		return _denied("第纳尔不足。")
	return {"ok": true}


func buy_workshop(world: CampaignWorld, town: CampaignSettlement, id: String) -> Dictionary:
	var check: Dictionary = workshop_check(world, town, id)
	if not bool(check["ok"]):
		return check
	world.player.gold -= int(workshops[id]["cost"])
	town.workshop_id = id
	town.workshop_last_profit = 0
	return {"ok": true}


func workshop_preview(world: CampaignWorld, town: CampaignSettlement, id: String) -> Dictionary:
	var spec: Dictionary = workshops.get(id, {}) as Dictionary
	if spec.is_empty() or not caravan_can_visit(world, town) or _work_paused(world, town):
		return {"units": 0, "profit": 0}
	var input_id: String = String(spec["input"])
	var output_id: String = String(spec["output"])
	var input: Dictionary = world.item_catalog.get_item(input_id)
	var output: Dictionary = world.item_catalog.get_item(output_id)
	var available: int = town.get_market_stock(input_id)
	var offered: int = town.get_market_stock(output_id)
	var reserve: int = ceili(float(town.get_market_target_stock(input_id, 1)) * float(world.rules["fief_economy"]["workshop_reserve_ratio"]))
	var units: int = 0
	var profit: int = 0
	while units < int(spec["batch_units"]) and available - units > reserve:
		var cost: int = roundi(town.get_item_local_price_float(input, world.item_catalog, available - units))
		var revenue: int = roundi(town.get_item_local_price_float(output, world.item_catalog, offered + units + 1))
		if revenue <= cost:
			break
		profit += revenue - cost
		units += 1
	return {"units": units, "profit": profit}


func weekly_tick(world: CampaignWorld) -> void:
	for town in world.settlements:
		if town.workshop_id.is_empty():
			continue
		var preview: Dictionary = workshop_preview(world, town, town.workshop_id)
		var units: int = int(preview["units"])
		var profit: int = int(preview["profit"])
		town.workshop_last_profit = profit
		if units > 0:
			var spec: Dictionary = workshops[town.workshop_id]
			var input: String = String(spec["input"])
			var output: String = String(spec["output"])
			town.market_stock[input] = town.get_market_stock(input) - units
			town.market_stock[output] = town.get_market_stock(output) + units
			world.player.gold += profit
			if profit > 0:
				world._grant_party_skill_xp("trade", clampf(float(profit) * 0.06, 2.5, 16.0))
			world._log_event("%s的%s售出 %d 份成品，净赚 %d 第纳尔。" % [town.name_zh, spec["name_zh"], units, profit], "gold")


func owned_caravans(world: CampaignWorld) -> Array[CampaignParty]:
	var owned: Array[CampaignParty] = []
	for caravan in world.caravans:
		if caravan.is_player_caravan() and caravan.ai_state != "exile":
			owned.append(caravan)
	return owned


func caravan_rules(world: CampaignWorld) -> Dictionary:
	return world.rules["fief_economy"]["caravan"] as Dictionary


func caravan_check(world: CampaignWorld, town: CampaignSettlement) -> Dictionary:
	var check: Dictionary = _business_check(world, town)
	if not bool(check["ok"]):
		return check
	var cfg: Dictionary = caravan_rules(world)
	if owned_caravans(world).size() >= int(cfg["limit"]):
		return _denied("已达到商队数量上限。")
	if world.player.gold < int(cfg["cost"]):
		return _denied("第纳尔不足。")
	return {"ok": true}


func launch_caravan(world: CampaignWorld, town: CampaignSettlement) -> Dictionary:
	var check: Dictionary = caravan_check(world, town)
	if not bool(check["ok"]):
		return check
	var cfg: Dictionary = caravan_rules(world)
	var id: String = ""
	var retired: CampaignParty = null
	for slot in range(1, int(cfg["limit"]) + 1):
		id = "caravan_player_%d" % slot
		var existing: CampaignParty = world.get_caravan(id)
		if existing == null or existing.ai_state == "exile":
			retired = existing
			break
	if retired != null:
		world.caravans.erase(retired)
		world.caravan_by_id.erase(retired.id)
	var caravan: CampaignParty = world._create_caravan_from_spec({
		"id": id,
		"name_zh": "你的商队 %s" % id.get_slice("_", 2),
		"faction_id": caravan_faction(world),
		"color_hex": caravan_color(world),
		"home_settlement_id": town.id,
		"target_guards": int(cfg["guards"]),
		"pack_animals": int(cfg["pack_animals"]),
		"guard_pool": cfg["guard_pool"],
	}, int(cfg["working_capital"]))
	caravan.owner = world.player.id
	world.player.gold -= int(cfg["cost"])
	world.caravans.append(caravan)
	world.caravan_by_id[caravan.id] = caravan
	world._log_event("%s在%s完成备货准备，即将出发。" % [caravan.name_zh, town.name_zh], "good")
	return {"ok": true, "caravan_id": caravan.id}


func caravan_faction(world: CampaignWorld) -> String:
	var liege: String = world.diplomacy.player_liege
	return liege if world.diplomacy.is_kingdom(liege) else "mercenaries"


func caravan_color(world: CampaignWorld) -> String:
	var fid: String = caravan_faction(world)
	if fid == "mercenaries":
		return world.player.color_hex
	return String(world.registry.get_faction(fid).get("primary_color", world.player.color_hex))


func caravan_can_visit(world: CampaignWorld, town: CampaignSettlement) -> bool:
	return town != null and town.kind == "town" and not world.is_faction_hostile_to_player(town.faction_id)


func nearest_caravan_town(world: CampaignWorld, pos: Vector2) -> CampaignSettlement:
	var closest: CampaignSettlement = null
	var distance: float = INF
	for town in world.settlements:
		if caravan_can_visit(world, town) and town.pos.distance_squared_to(pos) < distance:
			closest = town
			distance = town.pos.distance_squared_to(pos)
	return closest


func settle_caravan_sale(world: CampaignWorld, caravan: CampaignParty, town: CampaignSettlement, proceeds: int, profit: int) -> void:
	caravan.gold += proceeds
	# Keep trading capital and pay profits only after recovering past losses or escort expenses.
	var payout: int = mini(maxi(0, profit), maxi(0, caravan.gold - int(caravan_rules(world)["working_capital"])))
	if payout > 0:
		caravan.gold -= payout
		world.player.gold += payout
		world._grant_party_skill_xp("trade", clampf(float(payout) * 0.05, 2.0, 14.0))
		world._log_event("%s在%s结算，交来 %d 第纳尔。" % [caravan.name_zh, town.name_zh, payout], "gold")


func retire_caravan(world: CampaignWorld, caravan: CampaignParty) -> void:
	caravan.ai_state = "exile"
	caravan.gold = 0
	caravan.caravan_dest_id = ""
	caravan.target_settlement_id = ""
	caravan.nav_path.clear()
	world._log_event("%s被击溃，商队解散，本金与剩余货物尽失。" % caravan.name_zh, "danger")


func _business_check(world: CampaignWorld, town: CampaignSettlement) -> Dictionary:
	if town == null or town.kind != "town" or world.player == null or world.is_tutorial_campaign:
		return _denied("只能在城镇开办商号。")
	if not caravan_can_visit(world, town):
		return _denied("敌对城镇拒绝经商。")
	if _work_paused(world, town):
		return _denied("这座城镇正在遭受围城。")
	if not _is_present(world, town):
		return _denied("抵达城镇后才能投资。")
	return {"ok": true}


func _is_present(world: CampaignWorld, settlement: CampaignSettlement) -> bool:
	return world._is_directly_reachable(world.player.pos, settlement.pos, float(world.rules["settlement_interact_radius"]))


func _denied(reason: String) -> Dictionary:
	return {"ok": false, "reason_zh": reason}
