extends SceneTree

var _failed: int = 0


func _initialize() -> void:
	var world: CampaignWorld = CampaignWorld.new()
	if not world.start_new_campaign("greystone", "领主关系测试", 424242):
		quit(1)
		return
	var lord: CampaignParty = world.get_lord("lord_aurelia_7")
	var site: CampaignSettlement = world.get_kingdom_capital("greystone")
	world.player.pos = site.pos
	lord.pos = site.pos
	_test_dialogue_and_gift(world, lord)
	_test_captivity_and_quest(world, lord)
	_test_challenge(world, lord, site.pos)
	print("Lord relations summary: %d failed" % _failed)
	quit(0 if _failed == 0 else 1)


func _expect(ok: bool, label: String) -> void:
	if ok:
		print("PASS: ", label)
	else:
		_failed += 1
		printerr("FAIL: ", label)


func _test_dialogue_and_gift(world: CampaignWorld, lord: CampaignParty) -> void:
	var lr: CampaignLordRelations = world.lord_relations
	var original: int = world.player.gold
	_expect(bool(world.order_talk_to_lord(lord.id)["arrived"]) and lr.pending_lord_id == lord.id
		and not world.is_time_flowing() and world.pending_encounter_bandit_id.is_empty(),
		"A peaceful lord opens dialogue without starting an encounter")
	lr.pending_lord_id = ""
	_expect(String(lr.rumor(world, lord.id)["text_zh"]).contains("驻军"),
		"Rumor uses the existing garrison intelligence and reports the lord's current order")
	var gift: Dictionary = lr.give_gift(world, lord.id)
	_expect(bool(gift["ok"]) and int(gift["relation"]) > int(lr.data["rules"]["gift_relation"])
		and world.player.gold == original - int(lr.data["rules"]["gift_gold"])
		and not bool(lr.give_gift(world, lord.id)["ok"]), "Greedy lord favors a paid gift and refuses repeat gifts")
	var saved: Dictionary = JSON.parse_string(JSON.stringify(world.to_dict())) as Dictionary
	var reloaded: CampaignWorld = CampaignWorld.new()
	var read: bool = reloaded.load_from_dict(saved, world.registry)
	_expect(read and reloaded.lord_relations.get_relation(lord.id) == int(gift["relation"])
		and not bool(reloaded.lord_relations.gift_check(reloaded, lord.id)["ok"]),
		"Save preserves personal relation and gift cooldown")
	saved["schema_version"] = 7
	saved.erase("lord_relations")
	_expect(reloaded.load_from_dict(saved, world.registry)
		and reloaded.lord_relations.get_relation(lord.id) == 0
		and not reloaded.lord_relations.get_personality(lord.id).is_empty(),
		"An earlier save starts at neutral relations with authored personalities")


func _test_captivity_and_quest(world: CampaignWorld, lord: CampaignParty) -> void:
	var lr: CampaignLordRelations = world.lord_relations
	var captive: CampaignParty = world.get_lord("lord_aurelia_3")
	var before: int = lr.get_relation(captive.id)
	world._defeat_party_after_player_battle(captive)
	_expect(lr.get_relation(captive.id) < before, "Defeating an enemy lord reduces personal relations")
	var hero: CampaignHero = captive.get_primary_lord_hero()
	var row: Dictionary = {"party_id": captive.id, "hero_id": hero.id, "faction_id": captive.faction_id, "name_zh": hero.name_zh, "level": hero.level}
	world.diplomacy.captive_lords.append(row)
	var gold: int = world.player.gold
	var deal: Dictionary = lr.exchange(world, lord.id)
	_expect(bool(deal["ok"]) and world.diplomacy.captive_lords.is_empty() and world.player.gold == gold + int(deal["gold"]),
		"An audience with the same kingdom's lord trades the captive for coin")
	world.diplomacy.captive_lords.append(row)
	before = lr.get_relation(captive.id)
	world.release_captive_lord(0)
	_expect(lr.get_relation(captive.id) > before + int(lr.data["rules"]["released"]),
		"Free release earns extra goodwill from a compassionate lord")

	var fort: CampaignSettlement = world.get_settlement("aurelia_keep_1")
	var quest: Dictionary = world.quests._build_quest(world, "lord_prisoners", fort, world.get_current_day())
	var giver: String = String(quest["giver_lord_id"])
	before = lr.get_relation(giver)
	world.quests.active.append(quest)
	world.player.add_prisoners("outlaw_looter", int(quest["qty"]), 30)
	_expect(bool(world.quests.turn_in(world, String(quest["id"]), fort.id, world.get_current_day())["ok"])
		and not giver.is_empty() and lr.get_relation(giver) > before,
		"Completing a lord's quest improves the actual giver's personal relationship")


func _test_challenge(world: CampaignWorld, lord: CampaignParty, location: Vector2) -> void:
	var lr: CampaignLordRelations = world.lord_relations
	world.player.pos = location
	lord.pos = location
	var before: int = lr.get_relation(lord.id)
	var demand: Dictionary = lr.challenge(world, lord.id)
	_expect(bool(demand["ok"]) and bool(demand["fight"]) and world.pending_encounter_bandit_id == lord.id,
		"A strong lord refuses passage and the regular encounter opens")
	world.pending_encounter_bandit_id = ""
	world.player.add_troops("greystone_pikeman", 200)
	var stronger: Dictionary = lr.challenge(world, lord.id)
	_expect(bool(stronger["ok"]) and not bool(stronger["fight"]) and world.pending_encounter_bandit_id.is_empty()
		and lord.encounter_cooldown > 0.0 and lr.get_relation(lord.id) < before,
		"An overwhelming force can demand passage at a personal relation cost")
