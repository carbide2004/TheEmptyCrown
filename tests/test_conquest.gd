extends SceneTree

const PLAYER_REALM: String = "aurelia"
const OPPONENT: String = "frostmarch"
var _failed: int = 0


func _initialize() -> void:
	_test_capture()
	_test_extinction()
	_test_legacy_save()
	_test_caravan_routes()
	_test_player_realm_economy()
	print("Conquest summary: %d failed" % _failed)
	quit(0 if _failed == 0 else 1)


func _check(ok: bool, label: String) -> void:
	if not ok:
		_failed += 1
		printerr("FAIL: ", label)
	else:
		print("PASS: ", label)


func _world() -> CampaignWorld:
	var world: CampaignWorld = CampaignWorld.new()
	world.start_new_campaign(PLAYER_REALM, "易主测试", 18006)
	world.player.renown = 240
	world.faction_relations[PLAYER_REALM] = 45
	world.swear_vassal_oath(PLAYER_REALM)
	world.diplomacy.declare_war(PLAYER_REALM, OPPONENT, world.get_current_day(), "测试战争")
	return world


func _test_capture() -> void:
	var world: CampaignWorld = _world()
	var fort: CampaignSettlement = world.get_kingdom_capital(OPPONENT)
	var former_lord: CampaignParty = world.find_lord_for_settlement(fort)
	former_lord.home_settlement_id = fort.id
	var linked: Array[CampaignSettlement] = []
	for site: CampaignSettlement in world.settlements:
		if site.bound_to == fort.id:
			linked.append(site)
	var treaty_relation: int = world.get_faction_relation(OPPONENT)
	var prosperity: float = fort.prosperity
	var previous_income: int = int(world.get_standing_weekly_income()["fief"])
	var outcome: Dictionary = world.transfer_settlement(fort.id, PLAYER_REALM, world.player.id, "player_siege")
	_check(bool(outcome.get("ok", false)) and fort.owner_lord_id == world.player.id
		and fort.faction_id == PLAYER_REALM and fort.prosperity < prosperity,
		"The conquering vassal receives the damaged fort")
	var linked_ok: bool = not linked.is_empty()
	for village: CampaignSettlement in linked:
		var recruit: Dictionary = world.registry.get_unit(village.recruits_unit_id)
		linked_ok = linked_ok and village.faction_id == PLAYER_REALM and recruit.get("faction") == PLAYER_REALM \
			and village.owner_lord_id == world.player.id
	_check(linked_ok, "Attached villages, their owners, and recruiting rosters transfer together")
	var home: CampaignSettlement = world.get_settlement(former_lord.home_settlement_id)
	_check(home != null and home.id != fort.id and home.faction_id == OPPONENT,
		"The displaced lord gets a valid home fort in his own kingdom")
	var rules: Dictionary = world.rules["conquest"] as Dictionary
	_check(world.diplomacy.get_score_for(PLAYER_REALM, OPPONENT) == int(rules["war_score_capture"][fort.kind])
		and world.get_faction_relation(OPPONENT) == treaty_relation + int(rules["relation_penalty_capture"]),
		"Capture adds its configured war score and changes relations")
	var new_income: Dictionary = world.get_standing_weekly_income()
	_check(int(new_income["fief"]) > previous_income and fort.get_garrison_total() == 0 and int(new_income["garrison_wage"]) == 0,
		"The new fiefs add tax income and player-captured fort starts with no free garrison")
	world.player.pos = fort.pos
	var dep_uid: String = String(world.player.troops[0]["unit_id"])
	_check(bool(world.garrison.deposit(world, fort.id, dep_uid, 2).get("ok", false))
		and int(world.get_standing_weekly_income()["garrison_wage"]) > 0,
		"Depositing player troops into the captured fort adds a garrison wage")
	world.player.morale = 40.0
	world.start_resting_in_town(fort.id)
	var proxy: CampaignParty = world.find_lord_for_settlement(fort)
	var proxy_count: int = proxy.get_total_troops()
	var recaptured: Dictionary = world.transfer_settlement(fort.id, OPPONENT)
	_check(world.resting_settlement_id.is_empty() and world.player.pos.distance_to(fort.pos) > 0.5
		and proxy.get_total_troops() == proxy_count, "Losing a personal fort ends hostile rest and does not hand its garrison to an AI lord")
	_check(bool(recaptured.get("ok", false)) and not world.diplomacy.fief_ids.has(fort.id)
		and int(world.get_standing_weekly_income()["fief"]) == previous_income,
		"Recapture removes only the lost fiefs and their taxes")


func _test_extinction() -> void:
	var world: CampaignWorld = _world()
	var key: String = CampaignDiplomacy.pair_key(PLAYER_REALM, "greystone")
	world.diplomacy.truces[key] = world.get_current_day() + 10
	var allied_lord: CampaignParty = world.get_lord("lord_aurelia_2")
	world.armies._create(world.player.id, PLAYER_REALM, [allied_lord.id])
	world.diplomacy.captive_lords.append({"party_id": allied_lord.id, "faction_id": PLAYER_REALM})
	for fort: CampaignSettlement in world.settlements:
		if fort.faction_id == PLAYER_REALM and fort.kind != "village":
			world.transfer_settlement(fort.id, OPPONENT)
	_check(world.diplomacy.is_extinct(PLAYER_REALM) and not world.diplomacy.is_at_war(PLAYER_REALM, OPPONENT)
		and not world.diplomacy.truces.has(key) and world.diplomacy.player_status == "free"
		and world.diplomacy.fief_ids.is_empty(), "The last fort's fall dissolves standing, wars, and truces")
	_check(world.armies.get_player_army(world).is_empty() and world.diplomacy.captive_lords.is_empty(),
		"Extinction removes the former liege's army assignment and captive records")
	_check(not world.diplomacy.declare_war(PLAYER_REALM, "solari", world.get_current_day()),
		"An extinct kingdom cannot start another war")
	var payload: Dictionary = JSON.parse_string(JSON.stringify(world.to_dict())) as Dictionary
	var loaded: CampaignWorld = CampaignWorld.new()
	_check(loaded.load_from_dict(payload, world.registry) and loaded.diplomacy.is_extinct(PLAYER_REALM),
		"Kingdom extinction survives a save round-trip")
	var lords: int = 0
	var exiled: int = 0
	for lord: CampaignParty in loaded.lords:
		if lord.faction_id == PLAYER_REALM:
			lords += 1
			if not lord.is_active_on_map() and lord.home_settlement_id.is_empty():
				exiled += 1
	_check(lords > 0 and exiled == lords, "The extinct kingdom's lords remain in exile with no stale home")


func _test_legacy_save() -> void:
	var world: CampaignWorld = _world()
	var fief: String = world.diplomacy.fief_ids[0]
	var legacy: Dictionary = JSON.parse_string(JSON.stringify(world.to_dict())) as Dictionary
	legacy["schema_version"] = 6
	var standing: Dictionary = legacy["diplomacy"] as Dictionary
	standing.erase("fief_ids")
	standing.erase("extinct_kingdoms")
	standing["fief_settlement_id"] = fief
	for settlement: Dictionary in legacy["settlements"]:
		settlement.erase("bound_to")
		settlement.erase("owner_lord_id")
	var loaded: CampaignWorld = CampaignWorld.new()
	_check(loaded.load_from_dict(legacy, world.registry), "Pre-conquest saves still load")
	var restored: CampaignSettlement = loaded.get_settlement(fief)
	_check(loaded.diplomacy.fief_ids == [fief] and restored.owner_lord_id == loaded.player.id
		and not restored.bound_to.is_empty(), "Legacy fief and authored village binding are preserved")

	var fort: CampaignSettlement = world.get_kingdom_capital(PLAYER_REALM)
	world.conquest.grant_player_fief(world, fort)
	fort.building_queue.append({"building_id": "test", "days_left": 2})
	world.diplomacy.set_status("free", "", world.get_current_day())
	var betrayed: Dictionary = JSON.parse_string(JSON.stringify(world.to_dict())) as Dictionary
	_check(loaded.load_from_dict(betrayed, world.registry), "Old betrayal save loads with an empty fief index")
	var cleaned_fort: CampaignSettlement = loaded.get_settlement(fort.id)
	loaded.player.pos = cleaned_fort.pos
	_check(cleaned_fort.owner_lord_id != loaded.player.id and cleaned_fort.building_queue.is_empty()
		and not bool(loaded.garrison.transfer_check(loaded, cleaned_fort)["ok"]),
		"Unindexed former fiefs cannot retain player ownership or garrison access")


func _test_caravan_routes() -> void:
	var world: CampaignWorld = CampaignWorld.new()
	world.start_new_campaign(PLAYER_REALM, "商队测试", 10003)
	var town: CampaignSettlement = world.get_kingdom_capital(PLAYER_REALM)
	var caravan: CampaignParty = CampaignParty.new()
	caravan.id = "test_player_caravan"
	caravan.kind = "caravan"
	caravan.owner = "player"
	caravan.pos = town.pos
	caravan.caravan_origin_id = town.id
	caravan.gold = 3500
	caravan.add_troops(CampaignSettlement._find_faction_t1_unit(world.registry, PLAYER_REALM), 12)
	world.caravans.append(caravan)
	world.player.renown = 240
	world.faction_relations[PLAYER_REALM] = 75
	world.diplomacy.declare_war(PLAYER_REALM, OPPONENT, world.get_current_day())
	var joined: bool = bool(world.sign_mercenary_contract(PLAYER_REALM)["ok"])
	_check(joined and caravan.faction_id == PLAYER_REALM
		and caravan.color_hex == String(world.registry.get_faction(PLAYER_REALM)["primary_color"])
		and bool(world.end_mercenary_contract()["ok"]) and caravan.faction_id == "mercenaries",
		"Signing and cancelling a mercenary contract updates owned caravan faction and tint")
	var vowed: bool = bool(world.swear_vassal_oath(PLAYER_REALM)["ok"])
	_check(vowed and caravan.faction_id == PLAYER_REALM and bool(world.renounce_vassal()["ok"])
		and caravan.faction_id == "mercenaries", "Swearing and renouncing vassalage update the same caravan")

	for site: CampaignSettlement in world.settlements:
		if site.kind == "town" and site != town:
			site.change_faction(world.registry, OPPONENT)
	world.faction_relations[OPPONENT] = -100
	var cash: int = caravan.gold
	var acquired: Dictionary = world.caravan_buy_cargo_at_town(caravan, town)
	for i: int in range(3):
		world._step_caravans(1.0)
	_check(int(acquired["bought_units"]) == 0 and caravan.gold == cash
		and caravan.caravan_dest_id.is_empty(), "Owned caravans wait without buying and reselling in the only friendly market")

func _test_player_realm_economy() -> void:
	var world: CampaignWorld = _world()
	var town: CampaignSettlement = world.get_kingdom_capital(PLAYER_REALM)
	world.conquest.grant_player_fief(world, town)
	var caravan: CampaignParty = CampaignParty.new()
	caravan.id = "test_royal_caravan"
	caravan.kind = "caravan"
	caravan.owner = "player"
	caravan.pos = town.pos
	world.caravans.append(caravan)
	var item: Dictionary = world.item_catalog.get_item("grain")
	var price: float = town.get_item_local_price_float(item, world.item_catalog)
	var realm: String = CampaignCrown.REALM_ID
	var banner: Color = Color("#3F8587")
	var founding: Dictionary = world.crown.found(world, "谷地王国", banner)
	var strength: float = float(world.get_kingdom_strengths().get(realm, 0.0))
	_check(bool(founding["ok"]) and caravan.faction_id == realm and caravan.color_hex == banner.to_html(false)
		and is_equal_approx(strength, world.player.get_combat_strength(world.registry, world.hero_rules))
		and is_equal_approx(price, town.get_item_local_price_float(item, world.item_catalog)),
		"The new realm carries over regional prices and counts its own army, with matching caravan colours")
	var loaded: CampaignWorld = CampaignWorld.new()
	var snapshot: Dictionary = JSON.parse_string(JSON.stringify(world.to_dict())) as Dictionary
	_check(loaded.load_from_dict(snapshot, world.registry), "Custom realm economy round-trip loads")
	var restored: CampaignSettlement = loaded.get_settlement(town.id)
	_check(restored != null and is_equal_approx(price, restored.get_item_local_price_float(item, loaded.item_catalog))
		and loaded.get_caravan(caravan.id).faction_id == realm, "Market culture and caravan allegiance survive a load")
	world.transfer_settlement(town.id, PLAYER_REALM)
	_check(world.diplomacy.is_extinct(realm) and world.player.faction_id == PLAYER_REALM
		and caravan.faction_id == "mercenaries", "A fallen player kingdom restores the starting culture and free trade banner")
