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
	var enemy: CampaignSettlement = world.get_kingdom_capital("frostmarch")
	world.player.pos = enemy.pos
	var enemy_uid: String = String(enemy.garrison_troops[0]["unit_id"])
	_check(not bool(world.garrison.deposit(world, enemy.id, uid, 1).get("ok", false))
		and not bool(world.garrison.withdraw(world, enemy.id, enemy_uid, 1).get("ok", false)),
		"Another kingdom's garrison rejects both transfers")
	world.player.pos = town.pos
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
