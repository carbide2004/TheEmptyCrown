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
