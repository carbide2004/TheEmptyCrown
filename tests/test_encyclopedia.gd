extends SceneTree

var _failed: int = 0


func _initialize() -> void:
	var registry: DataRegistry = DataRegistry.new()
	var model: CampaignEncyclopedia = CampaignEncyclopedia.new()
	_check(registry.load_all(), "Static registry loads independently of a campaign")
	_check(model.configure(registry), "Encyclopedia data is valid: %s" % str(model.get_diagnostics()))
	_check_coverage(model, registry)
	_check_pages(model)
	_check_search(model)
	_check_dynamic_pages(model)
	_check_troop_tree(model)
	_check_filters(model)
	_check_intel_and_chronicle(model)
	print("Encyclopedia summary: %d failures" % _failed)
	quit(0 if _failed == 0 else 1)


func _check(ok: bool, message: String) -> void:
	if not ok:
		_failed += 1
		printerr("[FAIL] ", message)
	else:
		print("[PASS] ", message)


func _check_coverage(model: CampaignEncyclopedia, registry: DataRegistry) -> void:
	var missing: PackedStringArray = []
	for id: String in registry.units:
		if not model.has_entry("unit:" + id):
			missing.append("unit:" + id)
	for id: String in registry.factions:
		if not model.has_entry("kingdom:" + id):
			missing.append("kingdom:" + id)
	var heroes: Dictionary = DataRegistry._load_json_dict("res://data/heroes.json")
	for group: String in ["kingdom_lords", "tavern_companions", "neutral_dignitaries", "bandit_bosses"]:
		for hero: Dictionary in (heroes.get(group, []) as Array):
			var key: String = "hero:" + String(hero.get("id", ""))
			if not model.has_entry(key):
				missing.append(key)
	var world_data: Dictionary = DataRegistry._load_json_dict("res://data/campaign_world.json")
	for site: Dictionary in (world_data.get("settlements", []) as Array):
		var id: String = String(site.get("id", ""))
		if not model.has_entry("settlement:" + id):
			missing.append("settlement:" + id)
		var notable: Dictionary = site.get("notable", {}) as Dictionary
		if not notable.is_empty() and not model.has_entry("hero:notable_" + id):
			missing.append("hero:notable_" + id)
	_check(missing.is_empty(), "All authored units, factions, settlements and people are indexed: %s" % str(missing))
	var lore_entries: Array[Dictionary] = model.get_entries("lore")
	var mech_entries: Array[Dictionary] = model.get_entries("mechanic")
	var lore_pure: bool = true
	for entry: Dictionary in lore_entries:
		if entry.get("group", "") != "lore" or entry.get("category", "") != "lore":
			lore_pure = false
	var mech_pure: bool = true
	for entry: Dictionary in mech_entries:
		if entry.get("group", "") != "mechanic" or entry.get("category", "") != "mechanic":
			mech_pure = false
	var cat_ids: Array[String] = []
	for cat: Dictionary in model.get_categories():
		cat_ids.append(String(cat.get("id", "")))
	_check(lore_pure and mech_pure and cat_ids.has("lore") and cat_ids.has("mechanic") and not cat_ids.has("concept")
		and lore_entries.size() >= 15 and lore_entries.size() <= 25 and mech_entries.size() == 25,
		"History (lore) and twenty-five game mechanics are split into separate categories offline")


func _check_pages(model: CampaignEncyclopedia) -> void:
	var errors: Array[String] = []
	var links: int = 0
	for entry: Dictionary in model.get_entries():
		var key: String = String(entry.get("key", ""))
		var page: Dictionary = model.get_page(key)
		if String(page.get("title", "")).is_empty():
			errors.append("Empty page: " + key)
		links += _check_content(model, page, key, errors)
	_check(errors.is_empty() and links > 0, "All static pages resolve %d internal links: %s" % [links, str(errors)])


func _check_content(model: CampaignEncyclopedia, node: Variant, key: String, errors: Array[String]) -> int:
	var total: int = 0
	if node is Dictionary:
		if node.has("link"):
			var link: String = String(node.get("link", ""))
			if not model.has_entry(link):
				errors.append("%s links to %s" % [key, link])
			total += 1
		for part: Variant in (node as Dictionary).values():
			total += _check_content(model, part, key, errors)
	elif node is Array:
		for part: Variant in (node as Array):
			total += _check_content(model, part, key, errors)
	elif node is String and ("{rules." in node or "[[" in node):
		errors.append("Unresolved markup in " + key)
	return total


func _check_search(model: CampaignEncyclopedia) -> void:
	_check(_matches(model, "奥瑞恩", "kingdom:aurelia"), "Chinese substring lookup")
	_check(_matches(model, "AURELIA", "kingdom:aurelia"), "Case-insensitive English lookup")
	_check(_matches(model, "金狮王国", "kingdom:aurelia"), "Familiar short names resolve through the alias index")


func _matches(model: CampaignEncyclopedia, query: String, key: String) -> bool:
	for entry: Dictionary in model.get_entries("", query):
		if String(entry.get("key", "")) == key:
			return true
	return false

func _check_dynamic_pages(model: CampaignEncyclopedia) -> void:
	var world: CampaignWorld = CampaignWorld.new()
	if not world.start_new_campaign("aurelia", "百科动态测试", 3141):
		_check(false, "Dynamic encyclopedia test campaign starts")
		return
	var capital: CampaignSettlement = world.get_kingdom_capital("frostmarch")
	if capital == null:
		_check(false, "Dynamic encyclopedia test capital exists")
		return
	var key: String = "settlement:" + capital.id
	var before: Dictionary = model.get_page(key, world)
	_check(_has_field(before, "所属势力", "kingdom:frostmarch"), "The settlement page initially shows its authored realm")
	var taken: Dictionary = world.transfer_settlement(capital.id, "aurelia")
	var after: Dictionary = model.get_page(key, world)
	_check(bool(taken.get("ok", false)) and _has_field(after, "所属势力", "kingdom:aurelia")
		and not _has_field(after, "所属势力", "kingdom:frostmarch"), "A capture immediately updates the settlement's allegiance")
	var new_realm: Dictionary = model.get_page("kingdom:aurelia", world)
	var old_realm: Dictionary = model.get_page("kingdom:frostmarch", world)
	_check(_has_field(new_realm, "", key) and not _has_field(old_realm, "", key), "Both kingdom pages immediately reflect captured holdings")

	var lord: CampaignParty = world.get_lord("lord_aurelia_3")
	world.diplomacy.captive_lords.append({"party_id": lord.id, "faction_id": lord.faction_id})
	_check(_has_field(model.get_page("hero:" + lord.id, world), "当前状态", "", "被俘"), "Lives outside the map still render as captive")
	world.diplomacy.captive_lords.clear()
	lord.ai_state = "exile"
	lord.troops.clear()
	_check(_has_field(model.get_page("hero:" + lord.id, world), "当前状态", "", "流亡"), "An exiled zero-troop lord renders safely")
	lord.ai_state = "patrol"

	var owned: CampaignSettlement = world.get_settlement("aurelia_capital")
	world.diplomacy.set_status("vassal", "aurelia", world.get_current_day())
	world.conquest.grant_player_fief(world, owned)
	var founded: Dictionary = world.crown.found(world, "百科测试", Color("#3f8587"))
	var realm_key: String = "kingdom:" + CampaignCrown.REALM_ID
	var split_clan: String = ""
	for row: Dictionary in world.lord_templates:
		if String(row.get("id", "")) == lord.id:
			split_clan = String(row.get("clan_id", ""))
			break
	lord.faction_id = CampaignCrown.REALM_ID
	var mixed: Dictionary = model.get_page("clan:" + split_clan, world)
	_check(bool(founded.get("ok", false)) and model.has_entry(realm_key, world)
		and not model.get_page(realm_key, world).is_empty() and not model.has_entry(realm_key),
		"A runtime kingdom is available only to its owning campaign")
	_check(_has_field(mixed, "所属势力", realm_key) and _has_field(mixed, "所属势力", "kingdom:aurelia"),
		"A split clan lists the allegiances of its different members")

	for fort: CampaignSettlement in world.settlements:
		if fort.faction_id == "frostmarch" and fort.kind != "village":
			world.transfer_settlement(fort.id, "aurelia")
	var extinguished: Dictionary = model.get_page("kingdom:frostmarch", world)
	_check(bool(extinguished.get("extinct", false)), "An extinct kingdom retains an explicitly marked article")
	var unremarkable: String = ""
	for village: CampaignSettlement in world.settlements:
		if village.kind == "village" and village.notable.is_empty():
			unremarkable = village.id
			break
	_check(not unremarkable.is_empty() and not model.get_page("settlement:" + unremarkable, world).is_empty(),
		"A settlement with no notable is still inspectable")


func _has_field(page: Dictionary, label: String, link: String, text_contains: String = "") -> bool:
	for section: Dictionary in (page.get("sections", []) as Array):
		for field: Dictionary in (section.get("fields", []) as Array):
			if (label.is_empty() or String(field.get("label", "")).begins_with(label)) \
				and (link.is_empty() or String(field.get("link", "")) == link) \
				and (text_contains.is_empty() or String(field.get("text", "")).contains(text_contains)):
				return true
	return false


func _check_troop_tree(model: CampaignEncyclopedia) -> void:
	var page: Dictionary = model.get_page("unit:aurelia_levy")
	var graph: Dictionary = page.get("troop_tree", {}) as Dictionary
	var nodes: Array = graph.get("nodes", []) as Array
	var edges: Array = graph.get("edges", []) as Array
	var keys: Array[String] = []
	for node: Dictionary in nodes:
		keys.append(String(node.get("key", "")))
	var valid: bool = keys.has("unit:aurelia_levy") and not edges.is_empty()
	for edge: Dictionary in edges:
		valid = valid and keys.has(String(edge.get("from", ""))) and keys.has(String(edge.get("to", "")))
	var data: Dictionary = model.get_page("kingdom:aurelia")
	var faction_tree: Dictionary = data.get("troop_tree", {}) as Dictionary
	_check(valid and (faction_tree.get("nodes", []) as Array).size() >= nodes.size(),
		"Unit and kingdom troop trees connect real unit pages")
	_check((page.get("stats", []) as Array).size() == 9, "All nine requested troop attributes are comparable")

func _check_intel_and_chronicle(model: CampaignEncyclopedia) -> void:
	var world: CampaignWorld = CampaignWorld.new()
	if not world.start_new_campaign("aurelia", "情报档案测试", 528):
		_check(false, "Campaign for intelligence tests starts")
		return
	var lord: CampaignParty = world.get_lord("lord_frostmarch_1")
	var hero_key: String = "hero:" + lord.id
	var first: Vector2 = world.player.pos
	lord.pos = first + Vector2(100.0, 0.0)
	lord.rest_timer_hours = 0.0
	world.intel.observe_lord(world, lord, 15.0)
	var unseen: Dictionary = model.get_page(hero_key, world)
	_check(world.intel.lord_sighting(lord.id).is_empty() and not _has_field(unseen, "最后出现", "")
		and not _has_field(unseen, "当前位置", "") and not _has_field(unseen, "特质", ""),
		"An unseen non-allied lord exposes neither position nor traits")
	lord.pos = first
	world.intel.observe_lord(world, lord, 15.0)
	var glimpse: Dictionary = world.intel.lord_sighting(lord.id)
	lord.pos += Vector2(1.0, 0.0)
	world.intel.observe_lord(world, lord, 15.0)
	_check(not glimpse.is_empty() and glimpse == world.intel.lord_sighting(lord.id),
		"Nearby settlement and force estimate are not refreshed on every campaign frame")
	lord.pos = first + Vector2(100.0, 0.0)
	lord.troops.clear()
	world.campaign_hours += 3.0
	world.intel.observe_lord(world, lord, 15.0)
	var sighted: Dictionary = model.get_page(hero_key, world)
	_check(glimpse == world.intel.lord_sighting(lord.id) and _has_field(sighted, "最后出现", "")
		and not _has_field(sighted, "当前位置", "") and not _has_field(sighted, "兵力", "", "0 人"),
		"Outside vision the encyclopedia keeps the old sighting and does not reveal live forces")
	lord.pos = first
	world.lord_relations.approach_id = lord.id
	_check(world.lord_relations.try_arrival(world, lord) and _has_field(model.get_page(hero_key, world), "特质", ""),
		"Meeting a lord reveals known traits")

	var fort: CampaignSettlement = world.get_kingdom_capital("frostmarch")
	var report: Dictionary = world.lord_relations.rumor(world, lord.id)
	_check(bool(report.get("ok", false)) and not (world.intel.to_dict().get("settlement_intel", {}) as Dictionary).is_empty(),
		"Lord rumors create a structured garrison record")
	var site_key: String = "settlement:" + fort.id
	world.notify_settlement_entered(fort.id)
	_check(_has_field(model.get_page(site_key, world), "驻军情报", ""), "A visited neutral fort displays a dated garrison report")

	var old: Dictionary = JSON.parse_string(JSON.stringify(world.to_dict())) as Dictionary
	old["schema_version"] = 11
	old.erase("campaign_intel")
	old.erase("campaign_chronicle")
	old.erase("encyclopedia_bookmarks")
	world.diplomacy.set_status("vassal", "aurelia", world.get_current_day())
	world.conquest.grant_player_fief(world, world.get_settlement("aurelia_capital"))
	var founded: Dictionary = world.crown.found(world, "编年史测试王国", Color("#3f8587"))
	var realm: String = CampaignCrown.REALM_ID
	var capital_id: String = fort.id
	for site: CampaignSettlement in world.settlements:
		if site.faction_id == "frostmarch" and site.kind != "village":
			world.transfer_settlement(site.id, realm)
	var captures: Array[Dictionary] = world.chronicle.get_events(site_key, 1, -1, "", "settlement_taken")
	var demise: Array[Dictionary] = world.chronicle.get_events("kingdom:frostmarch", 1, -1, "", "kingdom_extinct")
	_check(bool(founded.get("ok", false)) and not captures.is_empty() and not demise.is_empty()
		and (captures[0].get("refs", []) as Array).has("kingdom:" + realm)
		and (demise[0].get("refs", []) as Array).has("kingdom:" + realm)
		and _has_field(model.get_page("kingdom:frostmarch", world), "征服方", "kingdom:" + realm),
		"Capture and extinction retain typed refs and display the conqueror")
	_check(not (model.get_chronicle_page(world, 612, realm).get("events", []) as Array).is_empty()
		and (model.get_chronicle_page(world, 611, realm).get("events", []) as Array).is_empty(),
		"Chronicle filters use imperial year and kingdom references")

	var rolling: CampaignChronicle = CampaignChronicle.new()
	rolling.reset({"chronicle_max": 2})
	rolling.record(1, "kingdom_founded", "Founding", ["kingdom:aurelia"])
	rolling.record(2, "settlement_taken", "Capture", ["settlement:" + capital_id])
	for i: int in range(3, 9):
		rolling.record(i, "war_declared", "Routine", ["kingdom:aurelia"])
	var left: Array[Dictionary] = rolling.get_events("", -1)
	_check(left.size() == 4 and int(left[1].get("day", 0)) == 7
		and not rolling.get_events("", -1, -1, "", "kingdom_founded").is_empty()
		and not rolling.get_events("", -1, -1, "", "settlement_taken").is_empty(),
		"The chronicle evicts the oldest routine records while keeping major events")

	var royal_article: String = "kingdom:" + realm
	_check(world.toggle_encyclopedia_bookmark(royal_article) and world.toggle_encyclopedia_bookmark(site_key)
		and not world.toggle_encyclopedia_bookmark("unit:removed") and not world.toggle_encyclopedia_bookmark("chronicle:all"),
		"Only real entries can be bookmarked, including the runtime kingdom")
	var home: Dictionary = model.get_home_page(world, [hero_key])
	_check(_has_field(home, "", royal_article) and _has_field(home, "", hero_key)
		and (home.get("events", []) as Array).size() == 5, "Home links to the realm, recent reading and five current events")
	var snapshot: Dictionary = JSON.parse_string(JSON.stringify(world.to_dict())) as Dictionary
	var raw_bookmarks: Array = snapshot.get("encyclopedia_bookmarks", []) as Array
	raw_bookmarks.append_array(["unit:removed", royal_article, "chronicle:all"])
	var intel_dump: Dictionary = snapshot.get("campaign_intel", {}) as Dictionary
	var raw_sightings: Dictionary = intel_dump.get("last_seen", {}) as Dictionary
	raw_sightings["removed_lord"] = glimpse
	var malformed_site: Dictionary = (raw_sightings.get(lord.id, {}) as Dictionary).duplicate()
	malformed_site["settlement_near"] = "removed_site"
	raw_sightings[lord.id] = malformed_site
	(intel_dump.get("met_heroes", []) as Array).append("removed_hero")
	var raw_events: Dictionary = snapshot.get("campaign_chronicle", {}) as Dictionary
	(raw_events.get("records", []) as Array).append({"day": 1, "kind": "war_declared", "text_zh": "bad", "refs": ["hero:removed_hero"]})
	var expected: int = world.chronicle.get_events("", -1).size()
	_check(world.load_from_dict(snapshot, world.registry) and world.intel.lord_sighting("removed_lord").is_empty()
		and String(world.intel.lord_sighting(lord.id).get("settlement_near", "missing")) == ""
		and not world.intel.settlement_report(capital_id).is_empty()
		and world.intel.reveal_traits(lord.id, 0) and not world.intel.reveal_traits("removed_hero", 0)
		and world.chronicle.get_events("", -1).size() == expected
		and world.encyclopedia_bookmarks == [royal_article, site_key], "Round-trip keeps valid historical state and cleans removed IDs")
	_check(world.load_from_dict(old, world.registry) and world.intel.lord_sighting(lord.id).is_empty()
		and world.intel.settlement_report(capital_id).is_empty() and not world.intel.reveal_traits(lord.id, 0)
		and world.chronicle.get_events("", -1).is_empty() and world.encyclopedia_bookmarks.is_empty(),
		"Version 11 on the same world has no intelligence, chronicle or bookmark carryover")
	_check(world.load_from_dict(snapshot, world.registry)
		and world.start_new_campaign("greystone", "新档", 529, world.registry)
		and world.intel.lord_sighting(lord.id).is_empty() and world.chronicle.get_events("", -1).is_empty()
		and world.encyclopedia_bookmarks.is_empty() and not model.has_entry("kingdom:" + realm, world),
		"A new campaign removes encyclopedic state and the runtime realm from the previous save")

func _check_filters(model: CampaignEncyclopedia) -> void:
	var notables: Array[Dictionary] = model.get_entries("hero", "", null, {"group": "notable"})
	var towns: Array[Dictionary] = model.get_entries("settlement", "", null, {"faction_id": "aurelia", "group": "town"})
	var specialists: Array[Dictionary] = model.get_entries("unit", "", null, {"faction_id": "aurelia", "tier": "3", "role": "crossbowman"})
	_check(notables.size() == 20 and towns.size() == 3 and not specialists.is_empty(),
		"Independent notable, realm, settlement type, tier and role filters compose")
	var world: CampaignWorld = CampaignWorld.new()
	world.start_new_campaign("aurelia", "筛选测试", 224)
	var captive: CampaignParty = world.get_lord("lord_aurelia_3")
	world.diplomacy.captive_lords.append({"party_id": captive.id, "faction_id": captive.faction_id})
	var prisoners: Array[Dictionary] = model.get_entries("hero", "", world, {"status": "captured"})
	_check(prisoners.size() == 1 and String(prisoners[0].get("key", "")) == "hero:" + captive.id,
		"The captive filter follows the current campaign rather than the static roster")
	world.lord_relations.change_relation(captive.id, 75)
	var ranked: Array[Dictionary] = model.get_entries("hero", "", world, {"group": "lord"}, "relation")
	_check(not ranked.is_empty() and String(ranked[0].get("key", "")) == "hero:" + captive.id,
		"Relation sorting uses the campaign's actual standing")
	# Regression: hostile lord rumor without scouting does not leak exact garrison headcount
	world.faction_relations["frostmarch"] = -50
	var foe_lord: CampaignParty = world.get_lord("lord_frostmarch_1")
	var foe_fort: CampaignSettlement = world.get_kingdom_capital("frostmarch")
	_check(foe_lord != null and foe_fort != null, "Frostmarch lord and capital exist for intel regression")
	if foe_lord != null and foe_fort != null:
		foe_lord.pos = world.player.pos
		world.intel.reset({})
		var foe_rumor: Dictionary = world.lord_relations.rumor(world, foe_lord.id)
		_check(bool(foe_rumor.get("ok", false)) and world.intel.settlement_report(foe_fort.id).is_empty(),
			"Hostile lord rumor without high scouting does not record exact garrison headcount")
	# Regression: notable follows town conquest and fort capture does not flood village settlement_taken records
	var notable_key: String = "hero:notable_" + foe_fort.id
	world.chronicle.reset({})
	world.transfer_settlement(foe_fort.id, "aurelia")
	var notable_page: Dictionary = model.get_page(notable_key, world)
	var taken_events: Array[Dictionary] = world.chronicle.get_events("", -1, -1, "", "settlement_taken")
	_check(String(notable_page.get("faction_id", "")) == "aurelia"
		and _has_field(notable_page, "所属势力", "kingdom:aurelia") and taken_events.size() == 1,
		"Town notable updates faction on conquest and fort capture logs one major settlement_taken event")
	# Regression: dead companion recorded in chronicle shows dead instead of available
	var comp_id: String = "comp_yusuf"
	world.record_chronicle("hero_died", "优素福在战场上力竭阵亡。", ["hero:" + comp_id])
	var dead_entries: Array[Dictionary] = model.get_entries("hero", "", world, {"status": "dead"})
	var found_dead: bool = false
	for de: Dictionary in dead_entries:
		if String(de.get("key", "")) == "hero:" + comp_id:
			found_dead = true
			break
	_check(found_dead, "A companion killed in battle is reported as dead rather than available")
	# Regression: captive lord page hides stale sighting troop count and last-seen location
	captive.pos = world.player.pos
	world.intel.observe_lord(world, captive, world.get_player_vision_radius())
	var cap_page: Dictionary = model.get_page("hero:" + captive.id, world)
	_check(not _has_field(cap_page, "最后出现", "") and not _has_field(cap_page, "兵力", ""),
		"A captured lord hides stale last-seen location and sighting troop estimates")
