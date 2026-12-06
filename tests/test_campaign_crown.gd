extends SceneTree

const REALM: String = CampaignCrown.REALM_ID
var _failed: int = 0


func _initialize() -> void:
	_test_sovereignty()
	_test_royal_peace()
	_test_endings()
	print("Campaign crown summary: %d failed" % _failed)
	quit(0 if _failed == 0 else 1)


func _check(ok: bool, label: String) -> void:
	if ok:
		print("PASS: ", label)
	else:
		_failed += 1
		printerr("FAIL: ", label)


func _world() -> CampaignWorld:
	var world: CampaignWorld = CampaignWorld.new()
	world.start_new_campaign("aurelia", "护冕测试", 3141)
	world.player.renown = 250
	world.faction_relations["aurelia"] = 45
	world.swear_vassal_oath("aurelia")
	return world


func _test_sovereignty() -> void:
	var world: CampaignWorld = _world()
	_check(not bool(world.crown.founding_check(world)["ok"]), "A village fief alone cannot found a kingdom")
	var abandoned_village: CampaignSettlement = world.get_settlement(world.diplomacy.fief_ids[0])
	abandoned_village.building_queue.append({"building_id": "mill", "days_left": 1})
	var fort: CampaignSettlement = world.get_settlement("frostmarch_keep_2")
	world.transfer_settlement(fort.id, "aurelia", world.player.id)
	var base: DataRegistry = world.registry
	var old: Dictionary = JSON.parse_string(JSON.stringify(world.to_dict())) as Dictionary
	old.erase("crown")
	var found: Dictionary = world.crown.found(world, "海岬王国", Color("#3F8587"))
	_check(bool(found["ok"]) and world.diplomacy.is_kingdom(REALM) and world.diplomacy.player_status == "king"
		and world.diplomacy.is_at_war(REALM, "aurelia"), "Founding registers a kingdom and starts the war of independence")
	_check(fort.faction_id == REALM and not world.registry.get_units_by_faction(REALM).is_empty()
		and base.get_faction(REALM).is_empty(), "The capital and its recruits use the runtime kingdom without mutating the shared roster")
	var connected: bool = false
	for site: CampaignSettlement in world.settlements:
		if site.bound_to == fort.id and site.faction_id == REALM and site.owner_lord_id == world.player.id:
			connected = true
	_check(connected, "Attached villages follow the independent capital")
	_check(abandoned_village.owner_lord_id != world.player.id and abandoned_village.building_queue.is_empty(),
		"An abandoned village gives up the unfinished building queue when the player leaves")
	var hero: CampaignHero = CampaignHero.create_from_template(world.companion_templates[0] as Dictionary)
	world.player.heroes.append(hero)
	var grant: Dictionary = world.crown.grant_companion_fief(world, hero.id, fort.id)
	var vassal: CampaignParty = world.get_lord("vassal_" + hero.id)
	_check(bool(grant["ok"]) and vassal != null and vassal.get_primary_lord_hero() == hero
		and world.player.get_hero(hero.id) == null and fort.owner_lord_id == vassal.id,
		"A landed companion becomes a real kingdom lord with their own party")
	for lord: CampaignParty in world.lords:
		if lord.faction_id != "solari" or lord == world.get_kingdom_ruler("solari"):
			continue
		lord.pos = world.player.pos
		world.lord_relations.change_relation(lord.id, 100)
		_check(bool(world.crown.invite_lord(world, lord.id)["ok"]) and lord.faction_id == REALM
			and lord.home_settlement_id == fort.id, "A friendly non-ruler can defect during a conversation")
		break
	var snapshot: Dictionary = JSON.parse_string(JSON.stringify(world.to_dict())) as Dictionary
	var loaded: CampaignWorld = CampaignWorld.new()
	_check(loaded.load_from_dict(snapshot, world.registry) and loaded.diplomacy.player_status == "king"
		and loaded.registry.get_faction(REALM).get("name_zh") == "海岬王国"
		and loaded.diplomacy.is_at_war(REALM, "aurelia") and loaded.get_lord(vassal.id) != null,
		"Save/load restores custom faction, ruler standing, war and companion vassal")
	_check(loaded.load_from_dict(old, world.registry) and not loaded.diplomacy.is_kingdom(REALM)
		and loaded.registry.get_faction(REALM).is_empty() and loaded.diplomacy.player_status == "vassal",
		"Loading a pre-crown save does not leak the previous runtime kingdom")


func _test_royal_peace() -> void:
	var world: CampaignWorld = _world()
	var own_fort: CampaignSettlement = world.get_kingdom_capital("aurelia")
	world.conquest.grant_player_fief(world, own_fort)
	world.crown.found(world, "海岬王国", Color("#3F8587"))
	var dip: CampaignDiplomacy = world.diplomacy
	var rules: Dictionary = dip.cfg("diplomacy")
	var relation_floor: int = int(dip.cfg("player_hostility")["hostile_relation"]) + int(rules["royal_truce_relation_margin"])
	var foe: String = "aurelia"
	world.player.gold = 0
	_check(not world.crown.set_war(world, foe, false)["ok"] and dip.is_at_war(REALM, foe)
		and dip.truce_days_left(REALM, foe, world.get_current_day()) == 0, "The war of independence cannot end the day it begins")
	var winning_score: int = 30
	dip.add_war_score(REALM, foe, winning_score)
	world.player.gold = 10000
	_check(not world.crown.set_war(world, foe, false)["ok"] and world.player.gold == 10000 and dip.is_at_war(REALM, foe),
		"Early captures cannot buy or collect an immediate truce, regardless of gold")
	world.campaign_hours += float(rules["min_war_days"]) * 24.0
	world.player.gold = 0
	var offer: Dictionary = dip.propose_royal_peace(foe, world.get_current_day(), world.player.gold)
	var minimum: int = int(rules["royal_peace_base_tribute"])
	_check(not world.crown.set_war(world, foe, false)["ok"] and int(offer["tribute"]) == minimum and dip.is_at_war(REALM, foe),
		"A mature winning war still requires a funded offer from the king")
	world.faction_relations[foe] = -100
	world.player.gold = minimum
	_check(world.crown.set_war(world, foe, false)["ok"] and world.player.gold == 0
		and not dip.is_at_war(REALM, foe) and not world.crown.set_war(world, foe, true)["ok"]
		and world.get_faction_relation(foe) == relation_floor and not world.is_faction_hostile_to_player(foe),
		"The king pays real treasury gold and the truce ends hostility for the former enemy")
	var truced_lord: CampaignParty = null
	for l: CampaignParty in world.lords:
		if l.faction_id == foe and l.is_active_on_map():
			truced_lord = l
			break
	if truced_lord != null:
		world._on_player_attacked_party(truced_lord)
		_check(dip.truce_days_left(REALM, foe, world.get_current_day()) == 0
			and dip.is_at_war(REALM, foe) and world.is_faction_hostile_to_player(foe),
			"Attacking a truced kingdom breaks the royal truce and restores war hostility")
	var peaceful_lord: CampaignParty = null
	for l2: CampaignParty in world.lords:
		if l2.faction_id == "solari" and l2.is_active_on_map():
			peaceful_lord = l2
			break
	if peaceful_lord != null:
		world.faction_relations["solari"] = 0
		world._on_player_attacked_party(peaceful_lord)
		_check(dip.is_at_war(REALM, "solari") and world.is_faction_hostile_to_player("solari"),
			"Attacking a peaceful kingdom's lord as king immediately declares formal war")
	var prehostile_lord: CampaignParty = null
	for l3: CampaignParty in world.lords:
		if l3.faction_id == "valgard" and l3.is_active_on_map():
			prehostile_lord = l3
			break
	if prehostile_lord != null:
		world.faction_relations["valgard"] = -50
		world._on_player_attacked_party(prehostile_lord)
		_check(dip.is_at_war(REALM, "valgard"),
			"Attacking a personally hostile kingdom's lord as king still declares formal kingdom war")
	_check(world.crown.set_war(world, "greystone", true)["ok"], "The sovereign can declare war")
	world.campaign_hours += float(rules["min_war_days"]) * 24.0
	dip.add_war_score("greystone", REALM, winning_score)
	var losing: Dictionary = dip.propose_royal_peace("greystone", world.get_current_day(), 10000)
	_check(int(losing["tribute"]) == minimum + winning_score * int(rules["tribute_per_score_point"]),
		"An opponent with a war-score advantage demands a larger payment")


func _test_endings() -> void:
	var world: CampaignWorld = _world()
	var fort: CampaignSettlement = world.get_kingdom_capital("aurelia")
	world.conquest.grant_player_fief(world, fort)
	world.crown.found(world, "护冕王国", Color("#3F8587"))
	for site: CampaignSettlement in world.settlements:
		if site.kind == "town" and world.diplomacy.is_kingdom(site.faction_id):
			world.transfer_settlement(site.id, REALM, world.player.id)
	_check(world.crown.ending.get("id") == "unify" and not world.crown.ending_seen,
		"A sovereign controlling the configured share of towns reaches unification")
	world.crown.ending_seen = true
	var snapshot: Dictionary = JSON.parse_string(JSON.stringify(world.to_dict())) as Dictionary
	var loaded: CampaignWorld = CampaignWorld.new()
	_check(loaded.load_from_dict(snapshot, world.registry) and loaded.crown.ending.get("id") == "unify" and loaded.crown.ending_seen,
		"Continuing after an ending keeps the receipt in the save without replaying it")
	var support: CampaignWorld = _world()
	var rival: CampaignParty = support.get_kingdom_ruler("aurelia")
	rival.renown = support.player.renown + 1
	for site: CampaignSettlement in support.settlements:
		if site.kind == "town" and support.diplomacy.is_kingdom(site.faction_id) and site.faction_id != "aurelia":
			support.transfer_settlement(site.id, "aurelia")
	_check(support.crown.ending.is_empty(), "A more renowned lord blocks the support ending")
	support.player.renown = rival.renown + 1
	support.crown.check_ending(support)
	_check(support.crown.ending.get("id") == "support", "A leading vassal reaches the allied unification ending")
	var council: CampaignWorld = _world()
	council.quests.main_stage = council.quests.main_stages().size()
	council.crown.check_ending(council)
	_check(council.crown.ending.is_empty(), "A vassal without a single fort cannot claim the kingdom's forts for the council ending")
	var needed: int = int(council.crown.data["endings"]["council"]["fort_count"])
	for site: CampaignSettlement in council.settlements:
		if needed > 0 and site.faction_id == "aurelia" and site.kind != "village":
			council.conquest.grant_player_fief(council, site)
			needed -= 1
	council.crown.check_ending(council)
	_check(council.crown.ending.get("id") == "council", "The completed council and personally held forts unlock the protector ending")

	var sovereign: CampaignWorld = _world()
	var capital: CampaignSettlement = sovereign.get_kingdom_capital("aurelia")
	sovereign.conquest.grant_player_fief(sovereign, capital)
	sovereign.crown.found(sovereign, "海岬王国", Color("#3F8587"))
	for i: int in range(sovereign.quests.main_stages().size()):
		var stage: Dictionary = sovereign.quests.main_stages()[i] as Dictionary
		if String(stage["kind"]) == "present":
			sovereign.quests.main_stage = i
			break
	sovereign.quests.main_flags["letter"] = true
	_check(not sovereign.quests.can_present_letter_at(sovereign, capital)
		and sovereign.quests.can_present_letter_at(sovereign, sovereign.get_kingdom_capital("greystone")),
		"The black-feather letter must be shown at an existing foreign capital, never the player's own court")
	sovereign.quests.main_stage = sovereign.quests.main_stages().size()
	sovereign.faction_relations[REALM] = 100
	sovereign.faction_relations["aurelia"] = 0
	sovereign.faction_relations["ashland"] = 75
	sovereign.faction_relations["greystone"] = 75
	sovereign.crown.check_ending(sovereign)
	_check(sovereign.crown.ending.is_empty(), "A sovereign cannot count their own realm as the third council ally")
	sovereign.faction_relations["solari"] = 75
	sovereign.crown.check_ending(sovereign)
	_check(sovereign.crown.ending.get("id") == "council", "Three foreign allies satisfy the council relationship condition")
