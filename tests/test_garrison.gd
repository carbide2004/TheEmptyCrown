extends SceneTree

var _failures: int = 0


func _initialize() -> void:
	var world: CampaignWorld = CampaignWorld.new()
	world.start_new_campaign("aurelia", "驻军测试", 424242)
	var town: CampaignSettlement = world.get_kingdom_capital("aurelia")
	_test_initial(world)
	_test_transfer(world, town)
	_test_saves(world, town)
	_test_payroll(world, town)
	_test_daily(world, town)
	_test_economy(world.registry)
	print("Garrison summary: %d failed" % _failures)
	quit(0 if _failures == 0 else 1)


func _check(condition: bool, message: String) -> void:
	if condition:
		print("PASS: ", message)
	else:
		_failures += 1
		printerr("FAIL: ", message)


func _test_initial(world: CampaignWorld) -> void:
	var initial: Dictionary = world.rules["garrison"]["initial"] as Dictionary
	var invalid: Array[String] = []
	for settlement: CampaignSettlement in world.settlements:
		var bounds: Array = initial.get(settlement.kind, [0, 0]) as Array
		var size: int = settlement.get_garrison_total()
		if size < int(bounds[0]) or size > int(bounds[1]):
			invalid.append(settlement.id)
	_check(invalid.is_empty(), "Initial garrisons respect settlement type: %s" % str(invalid))


func _test_transfer(world: CampaignWorld, town: CampaignSettlement) -> void:
	var uid: String = "outlaw_looter"
	world.player.add_troops(uid, 4, 2, 80)
	world.player.pos = town.pos
	_check(not bool(world.garrison.deposit(world, town.id, uid, 2).get("ok", false)),
		"A free company has no access, even in its starting kingdom")
	world.diplomacy.set_status("vassal", "aurelia", world.get_current_day())
	var owned_by_lord: String = town.owner_lord_id
	var initial_npc: int = town.get_garrison_total()
	var player_before: int = world.player.get_total_troops()
	var npc_unit: String = String(town.garrison_troops[0]["unit_id"])
	_check(not world.garrison.deposit(world, town.id, uid, 2)["ok"]
		and not world.garrison.withdraw(world, town.id, npc_unit, 1)["ok"]
		and town.get_garrison_total() == initial_npc and world.player.get_total_troops() == player_before,
		"A vassal cannot withdraw or park troops at an NPC fort in the same kingdom")
	world.diplomacy.set_status("king", "aurelia", world.get_current_day())
	_check(not world.garrison.deposit(world, town.id, uid, 2)["ok"]
		and not world.garrison.withdraw(world, town.id, npc_unit, 1)["ok"],
		"A king cannot withdraw or park troops at somebody else's fief")
	world.diplomacy.set_status("vassal", "aurelia", world.get_current_day())
	var enemy: CampaignSettlement = world.get_kingdom_capital("frostmarch")
	world.player.pos = enemy.pos
	var enemy_uid: String = String(enemy.garrison_troops[0]["unit_id"])
	_check(not bool(world.garrison.deposit(world, enemy.id, uid, 1).get("ok", false))
		and not bool(world.garrison.withdraw(world, enemy.id, enemy_uid, 1).get("ok", false)),
		"Another kingdom's garrison rejects both transfers")
	world.player.pos = town.pos
	town.owner_lord_id = world.player.id
	var initial: int = town.get_garrison_total()
	var party_before: int = world.player.get_total_troops()
	_check(bool(world.garrison.deposit(world, town.id, uid, 2).get("ok", false))
		and world.player.get_total_troops() == party_before - 2
		and town.get_garrison_total() == initial + 2 and town.get_garrison_ready() == initial,
		"Depositing conserves headcount and transfers wounded troops")
	_check(bool(world.garrison.withdraw(world, town.id, uid, 2).get("ok", false))
		and world.player.get_troop_stack(uid) == {"unit_id": uid, "count": 4, "wounded": 2, "xp": 80}
		and town.get_garrison_total() == initial,
		"Withdrawing restores the original troop stack and XP")
	var original: Array[Dictionary] = town.garrison_troops.duplicate(true)
	var cap: int = world.garrison.capacity(world, town)
	town.garrison_troops = [{"unit_id": uid, "count": cap, "wounded": 0, "xp": 0}]
	_check(not bool(world.garrison.deposit(world, town.id, uid, 1).get("ok", false))
		and town.get_garrison_total() == cap and world.player.get_total_troops() == party_before,
		"Depositing at capacity leaves both sides unchanged")
	var party_cap: int = world.player.get_party_limit(world.rules, world.get_player_modifiers())
	world.player.add_troops(uid, party_cap - party_before)
	_check(not bool(world.garrison.withdraw(world, town.id, uid, 1).get("ok", false))
		and town.get_garrison_total() == cap,
		"A full party cannot withdraw more troops")
	world.player.remove_troops(uid, party_cap - party_before, true)
	town.garrison_troops = original
	town.owner_lord_id = owned_by_lord


func _test_saves(world: CampaignWorld, town: CampaignSettlement) -> void:
	var empty: CampaignSettlement = world.get_kingdom_capital("greystone")
	empty.garrison_troops.clear()
	town.owner_lord_id = world.player.id
	var save: Dictionary = JSON.parse_string(JSON.stringify(world.to_dict())) as Dictionary
	var loaded: CampaignWorld = CampaignWorld.new()
	_check(loaded.load_from_dict(save, world.registry), "Current save loads")
	var loaded_town: CampaignSettlement = loaded.get_settlement(town.id)
	_check(loaded_town.to_dict()["garrison_troops"] == town.to_dict()["garrison_troops"]
		and loaded_town.owner_lord_id == town.owner_lord_id
		and loaded.get_settlement(empty.id).get_garrison_total() == 0,
		"Save keeps troops, ownership, and intentionally empty garrisons")
	var old: Dictionary = save.duplicate(true)
	old["schema_version"] = 4
	for row: Dictionary in old["settlements"]:
		row.erase("garrison_troops")
		row.erase("owner_lord_id")
	_check(loaded.load_from_dict(old, world.registry), "Pre-garrison save loads")
	_check(loaded.get_settlement(town.id).get_garrison_total() > 0
		and loaded.get_settlement(empty.id).get_garrison_total() > 0
		and loaded.player.get_troop_stack("outlaw_looter") == world.player.get_troop_stack("outlaw_looter"),
		"Legacy migration generates missing garrisons and keeps player troops")
	town.owner_lord_id = ""


func _test_payroll(world: CampaignWorld, town: CampaignSettlement) -> void:
	var other: CampaignSettlement = world.get_kingdom_capital("frostmarch")
	town.owner_lord_id = world.player.id
	world.player.gold = 10000
	var party_wage: int = world.player.get_weekly_wage(world.registry, world.rules, world.get_player_modifiers())
	world._process_weekly_payroll()
	_check(town.garrison_last_weekly_wage > 0 and other.garrison_last_weekly_wage > 0
		and world.player.gold == 10000 - party_wage - town.garrison_last_weekly_wage,
		"Player pays for owned garrisons while NPC wages are only recorded")
	town.owner_lord_id = ""


func _test_daily(world: CampaignWorld, town: CampaignSettlement) -> void:
	var rules: Dictionary = world.rules["garrison"] as Dictionary
	var ratio: float = float(rules["regen_cap_ratio"])
	for settlement: CampaignSettlement in world.settlements:
		settlement.garrison_troops.clear()
	town.garrison_troops = [{"unit_id": "aurelia_levy", "count": 55, "wounded": 10, "xp": 0}]
	for day: int in range(1, 31):
		world.campaign_hours += 24.0
		world._process_daily_tick(day)
	var over_cap: Array[String] = []
	for settlement: CampaignSettlement in world.settlements:
		if settlement.get_garrison_total() > floori(world.garrison.capacity(world, settlement) * ratio):
			over_cap.append(settlement.id)
	_check(over_cap.is_empty(), "Thirty daily ticks respect replenishment caps: %s" % str(over_cap))
	_check(town.get_garrison_total() > 55 and town.get_garrison_ready() == town.get_garrison_total(),
		"Daily processing replaces losses and heals wounded defenders")


func _test_economy(registry: DataRegistry) -> void:
	var world: CampaignWorld = CampaignWorld.new()
	_check(world.start_new_campaign("aurelia", "封地经济测试", 3221, registry), "Economy fixture starts")
	var town: CampaignSettlement = world.get_kingdom_capital("aurelia")
	var enemy: CampaignSettlement = world.get_kingdom_capital("frostmarch")
	var economy: CampaignFiefEconomy = world.fief_economy
	world.diplomacy.player_status = "vassal"
	world.diplomacy.player_liege = "aurelia"
	world.diplomacy.declare_war("aurelia", "frostmarch", 1, "封地测试")
	world.player.gold = 10000
	world.player.pos = town.pos
	_check(not economy.queue_building(world, town, "walls")["ok"], "Only the fief owner builds")
	world.conquest.grant_player_fief(world, town)
	world.player.pos = enemy.pos
	_check(not economy.queue_building(world, town, "walls")["ok"], "Construction requires a visit")
	world.player.pos = town.pos

	var base_tax: int = economy.fief_tax(world, town)
	var base_capacity: int = world.garrison.capacity(world, town)
	var prep: float = world.sieges.prep_hours(world, town)
	var defense: float = world.sieges.auto_resolve_defender_mult(world, town)
	var cost: int = 0
	for id: String in ["walls", "barracks", "market", "mill"]:
		cost += int(economy.buildings[id]["cost"])
		_check(economy.queue_building(world, town, id)["ok"], "Queues %s" % id)
	_check(world.player.gold == 10000 - cost and not economy.queue_building(world, town, "walls")["ok"],
		"All projects are paid once, duplicate purchase is rejected")
	var wall_days: int = int(economy.buildings["walls"]["days"])
	town.raided_until_hour = world.campaign_hours + 1.0
	economy.daily_tick(world)
	_check(int(town.building_queue[0]["days_left"]) == wall_days, "Construction pauses during a raid")
	town.raided_until_hour = 0.0
	world._process_daily_tick(1)
	for _d in range(wall_days - 1):
		economy.daily_tick(world)
	_check(is_equal_approx(world.sieges.prep_hours(world, town), prep * 1.25)
		and is_equal_approx(world.sieges.auto_resolve_defender_mult(world, town), defense * 1.18)
		and int(town.building_queue[0]["days_left"]) == int(economy.buildings["barracks"]["days"]),
		"Wall completion hardens siege and only the first project progresses")

	var brewery: Dictionary = economy.workshops["brewery"]
	var spending: int = world.player.gold
	_check(economy.buy_workshop(world, town, "brewery")["ok"] and world.player.gold == spending - int(brewery["cost"])
		and not economy.buy_workshop(world, town, "bakery")["ok"]
		and not economy.buy_workshop(world, enemy, "bakery")["ok"],
		"Workshop purchase charges once and rejects duplicate or hostile investments")
	town.market_stock["grain"] = 0
	_check(int(economy.workshop_preview(world, town, "brewery")["profit"]) == 0, "Raw material shortage stops the workshop")
	town.market_stock["grain"] = 90
	town.market_stock["spiced_ale"] = 0
	var preview: Dictionary = economy.workshop_preview(world, town, "brewery")
	var units: int = int(preview["units"])
	var treasury: int = world.player.gold
	var standing: Dictionary = world.get_standing_weekly_income()
	var wages: int = world.player.get_weekly_wage(world.registry, world.rules, world.get_player_modifiers()) + int(standing["garrison_wage"])
	world._process_weekly_payroll()
	_check(units > 0 and int(preview["profit"]) > 0 and town.get_market_stock("grain") == 90 - units
		and town.get_market_stock("spiced_ale") == units and town.workshop_last_profit == int(preview["profit"])
		and world.player.gold == treasury + int(standing["fief"]) + int(preview["profit"]) - wages,
		"Payday deposits actual workshop profit before wages and updates local supply")

	world.player.gold = 10000
	var purchase: Dictionary = economy.launch_caravan(world, town)
	var caravan: CampaignParty = world.get_caravan(String(purchase.get("caravan_id", "")))
	var capital: int = int(economy.caravan_rules(world)["working_capital"])
	_check(caravan != null and caravan.is_player_caravan() and caravan.get_total_troops() == int(economy.caravan_rules(world)["guards"])
		and caravan.gold == capital and world.player.gold == 10000 - int(economy.caravan_rules(world)["cost"])
		and not world.get_intercept_check(caravan.id)["ok"],
		"Player buys a real caravan with guards and working capital; own parties cannot attack it")
	if caravan == null:
		return
	for item_id: String in town.market_stock:
		town.market_stock[item_id] = 90
	var bought: Dictionary = world.caravan_buy_cargo_at_town(caravan, town)
	var dest: CampaignSettlement = world.get_settlement(caravan.caravan_dest_id)
	_check(int(bought["bought_units"]) > 0 and dest != null and not world.is_faction_hostile_to_player(dest.faction_id),
		"Trade uses real cargo and avoids hostile towns")
	if dest == null:
		return
	for item_id: String in caravan.inventory:
		dest.market_stock[item_id] = 0
	treasury = world.player.gold
	var sold: Dictionary = world.caravan_sell_cargo_at_town(caravan, dest)
	_check(int(sold["profit"]) > 0 and world.player.gold == treasury + int(sold["profit"]) and caravan.gold == capital
		and caravan.get_total_cargo_units(world.item_catalog) == 0,
		"Caravan deposits positive sale margin and retains its working capital")

	var loaded: CampaignWorld = CampaignWorld.new()
	var current: Dictionary = world.to_dict()
	var saved: bool = loaded.load_from_dict(JSON.parse_string(JSON.stringify(current)), registry)
	var restored_town: CampaignSettlement = loaded.get_settlement(town.id)
	var restored_caravan: CampaignParty = loaded.get_caravan(caravan.id)
	_check(saved and restored_town != null and restored_caravan != null
		and restored_town.completed_buildings == town.completed_buildings and restored_town.building_queue == town.building_queue
		and restored_town.workshop_id == town.workshop_id and restored_town.workshop_last_profit == town.workshop_last_profit
		and restored_caravan.is_player_caravan() and restored_caravan.caravan_trips_completed == caravan.caravan_trips_completed,
		"JSON save roundtrip retains completed buildings, ordered queue, workshop and caravan")
	var legacy: Dictionary = current.duplicate(true)
	legacy["caravans"].pop_back()
	for row: Dictionary in legacy["caravans"]:
		row.erase("owner")
	for row: Dictionary in legacy["settlements"]:
		for key: String in ["completed_buildings", "building_queue", "workshop_id", "workshop_last_profit"]:
			row.erase(key)
	_check(loaded.load_from_dict(legacy, registry) and loaded.get_settlement(town.id).building_queue.is_empty()
		and loaded.get_settlement(town.id).completed_buildings.is_empty() and loaded.get_settlement(town.id).workshop_id.is_empty()
		and loaded.fief_economy.owned_caravans(loaded).is_empty()
		and loaded.player.gold == world.player.gold and loaded.diplomacy.fief_ids.has(town.id),
		"Legacy saves start with empty economy records and preserve the player's treasury and fiefs")

	var prosperity: float = town.prosperity
	for _d in range(25):
		economy.daily_tick(world)
	_check(world.garrison.capacity(world, town) == base_capacity + 30
		and economy.fief_tax(world, town) > roundi(float(base_tax) * 1.3)
		and town.prosperity > prosperity, "Other finished projects increase capacity, taxes and prosperity")
	_check(economy.queue_building(world, town, "granary")["ok"], "A final project is underway at conquest")
	_check(world.conquest.transfer_settlement(world, town.id, "frostmarch", "", "ai_siege")["ok"]
		and town.workshop_id.is_empty() and town.building_queue.is_empty() and town.completed_buildings.has("walls"),
		"Hostile conquest confiscates workshop and cancels work but keeps finished structures")

	treasury = world.player.gold
	world._finish_npc_battle_defeat(caravan, world.bandits[0])
	_check(caravan.ai_state == "exile" and not caravan.is_active_on_map() and caravan.respawn_timer_hours == 0.0
		and caravan.inventory.is_empty() and caravan.gold == 0 and world.player.gold == treasury
		and economy.owned_caravans(world).is_empty(),
		"A defeated player caravan loses its capital, clears its slot and cannot respawn")
