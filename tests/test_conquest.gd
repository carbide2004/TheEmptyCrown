extends SceneTree

const PLAYER_REALM: String = "aurelia"
const OPPONENT: String = "frostmarch"
var _failed: int = 0


func _initialize() -> void:
	_test_capture()
	_test_extinction()
	_test_legacy_save()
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
	_check(int(new_income["fief"]) > previous_income and int(new_income["garrison_wage"]) > 0,
		"The new fiefs add tax income and the fortified fief adds a garrison wage")
	var recaptured: Dictionary = world.transfer_settlement(fort.id, OPPONENT)
	_check(bool(recaptured.get("ok", false)) and not world.diplomacy.fief_ids.has(fort.id)
		and int(world.get_standing_weekly_income()["fief"]) == previous_income,
		"Recapture removes only the lost fiefs and their taxes")


func _test_extinction() -> void:
	var world: CampaignWorld = _world()
	var key: String = CampaignDiplomacy.pair_key(PLAYER_REALM, "greystone")
	world.diplomacy.truces[key] = world.get_current_day() + 10
	for fort: CampaignSettlement in world.settlements:
		if fort.faction_id == PLAYER_REALM and fort.kind != "village":
			world.transfer_settlement(fort.id, OPPONENT)
	_check(world.diplomacy.is_extinct(PLAYER_REALM) and not world.diplomacy.is_at_war(PLAYER_REALM, OPPONENT)
		and not world.diplomacy.truces.has(key) and world.diplomacy.player_status == "free"
		and world.diplomacy.fief_ids.is_empty(), "The last fort's fall dissolves standing, wars, and truces")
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
