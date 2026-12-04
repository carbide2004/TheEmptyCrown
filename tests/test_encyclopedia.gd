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
	_check(model.get_entries("concept").size() >= 10, "History and game mechanics are both available offline")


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
