extends SceneTree

const REALM: String = CampaignCrown.REALM_ID
var _failed: int = 0


func _initialize() -> void:
	_test_sovereignty()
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
	_check(bool(world.crown.set_war(world, "greystone", true)["ok"]) and world.diplomacy.is_at_war(REALM, "greystone")
		and bool(world.crown.set_war(world, "greystone", false)["ok"]) and not world.diplomacy.is_at_war(REALM, "greystone")
		and not bool(world.crown.set_war(world, "greystone", true)["ok"]), "The sovereign can declare war and make a binding truce")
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
	_check(council.crown.ending.get("id") == "council", "The completed council and territory condition unlock the protector ending")
