class_name CampaignEncyclopedia
extends RefCounted
## Cached static index with read-only campaign overlays; no dependency on the scene tree.

const DATA_PATH: String = "res://data"
const HERO_GROUPS: Dictionary = {
	"kingdom_lords": "lord", "tavern_companions": "companion",
	"neutral_dignitaries": "dignitary", "bandit_bosses": "boss",
}
const HERO_LABELS: Dictionary = {
	"lord": "领主", "companion": "酒馆同伴", "dignitary": "要人", "boss": "匪首",
	"notable": "名人", "player": "玩家",
}
const SITE_LABELS: Dictionary = {"town": "城镇", "castle": "城堡", "village": "村庄"}
const ROLE_LABELS: Dictionary = {
	"levy": "征召兵", "shield_infantry": "持盾步兵", "pikeman": "长枪兵", "crossbowman": "弩手",
	"archer": "弓手", "heavy_cavalry": "重骑兵", "horse_archer": "骑射手",
}
const CONCEPT_LABELS: Dictionary = {"mechanic": "游戏机制", "lore": "史料"}
const STAT_LABELS: Dictionary = {
	"hp": "生命", "armor": "护甲", "attack_damage": "攻击", "attack_range": "射程",
	"move_speed": "速度", "morale_base": "士气", "anti_cavalry_mult": "反骑",
	"charge_bonus": "冲锋", "armor_pierce": "破甲",
}
const STAT_FORMATS: Dictionary = {"anti_cavalry_mult": "multiplier", "armor_pierce": "percent"}
const RANK_LABELS: Dictionary = {"mercenary": "受雇佣兵", "vassal": "效忠封臣", "king": "君主"}
const UNKNOWN_INTEL: String = "情报未知"
const GARRISON_LABELS: Array[String] = ["少", "中", "多", "很多"]
const CHRONICLE_KEY: String = "chronicle:all"
const RELATED_EVENTS_LIMIT: int = 10
const EVENT_LABELS: Dictionary = {
	"war_declared": "宣战", "peace_signed": "议和", "siege_started": "围城开始", "siege_lifted": "解围",
	"settlement_taken": "据点易主", "kingdom_extinct": "王国灭亡", "kingdom_founded": "独立建国",
	"hero_captured": "领主被俘", "hero_released": "领主获释", "hero_exiled": "领主流亡", "hero_died": "人物阵亡",
	"army_formed": "军团成立", "army_disbanded": "军团解散", "village_raided": "村庄遭劫",
	"campaign_ending": "达成终局",
}
const HERO_STATES: Dictionary = {
	"active": "在活动中", "seen": "曾见其部队", "resting": "休整中", "wounded": "负伤", "captured": "被俘",
	"exiled": "流亡", "dead": "阵亡", "available": "尚未招募", "unknown": "未曾谋面",
}
const SORT_LABELS: Dictionary = {"title": "名称", "relation": "关系", "strength": "兵力", "prosperity": "繁荣度"}

var _registry: DataRegistry
var _data: Dictionary = {}
var _rule_sources: Dictionary = {}
var _attribute_labels: Dictionary = {}
var _skill_labels: Dictionary = {}
var _index: Dictionary[String, Dictionary] = {}
var _rows: Dictionary[String, Dictionary] = {}
var _search: Dictionary[String, String] = {}
var _pages: Dictionary[String, Dictionary] = {}
var _category_order: Dictionary[String, int] = {}
var _unit_parents: Dictionary[String, Array] = {}
var _heroes_by_faction: Dictionary[String, Array] = {}
var _sites_by_faction: Dictionary[String, Array] = {}
var _villages_by_seat: Dictionary[String, Array] = {}
var _villages_by_recruit: Dictionary[String, Array] = {}
var _clan_members: Dictionary[String, Array] = {}
var _tier_averages: Dictionary[int, Dictionary] = {}
var _diagnostics: Array[String] = []
var _tokens: RegEx = RegEx.new()


func configure(registry: DataRegistry) -> bool:
	_registry = registry.static_source() if registry != null else null
	_data.clear()
	_rule_sources.clear()
	_attribute_labels.clear()
	_skill_labels.clear()
	_index.clear()
	_rows.clear()
	_search.clear()
	_pages.clear()
	_category_order.clear()
	_unit_parents.clear()
	_heroes_by_faction.clear()
	_sites_by_faction.clear()
	_villages_by_seat.clear()
	_villages_by_recruit.clear()
	_clan_members.clear()
	_tier_averages.clear()
	_diagnostics.clear()
	if _registry == null or not _registry.is_loaded():
		_diagnostics.append("百科需要已加载的数据表。")
		return false
	_data = _load_table("encyclopedia.json")
	var hero_data: Dictionary = _load_table("heroes.json")
	var campaign_data: Dictionary = _load_table("campaign_world.json")
	var skills_data: Dictionary = _load_table("skills.json")
	_rule_sources = {"rules": campaign_data.get("rules", {}), "hero_rules": hero_data.get("hero_rules", {}),
		"skill_rules": skills_data.get("rules", {}), "encyclopedia_rules": _data.get("rules", {})}
	for attr: Dictionary in skills_data.get("attributes", []):
		_attribute_labels[String(attr.get("id", ""))] = String(attr.get("name_zh", ""))
	var skills: Dictionary = skills_data.get("skills", {}) as Dictionary
	for id: String in skills:
		var skill: Dictionary = skills[id] as Dictionary
		_skill_labels[id] = String(skill.get("name_zh", id))
	if _tokens.compile(r"\[\[([^\r\n]+?)\]\]|\{([a-z_]+\.[^{}\r\n]+)\}") != OK:
		_diagnostics.append("无法初始化百科链接解析器。")
		return false
	if int(_data.get("schema_version", 0)) != 1:
		_diagnostics.append("百科数据版本应为 1。")
	for category: Dictionary in _data.get("categories", []):
		var id: String = String(category.get("id", ""))
		if id.is_empty() or _category_order.has(id):
			_diagnostics.append("重复或无效的百科分类：%s。" % id)
		else:
			_category_order[id] = _category_order.size()

	for faction_id: String in _registry.get_all_faction_ids(true):
		_add_entry("kingdom", faction_id, _registry.get_faction(faction_id),
			faction_id, "", "government_zh")
	for unit_id: String in _registry.get_all_unit_ids():
		var unit: Dictionary = _registry.get_unit(unit_id)
		var faction_id: String = String(unit.get("faction", ""))
		var role: String = String(unit.get("role", ""))
		if not _add_entry("unit", unit_id, unit, faction_id, role, "", unit_id):
			continue
		_index["unit:" + unit_id]["subtitle"] = "%d 阶 · %s" % [int(unit.get("tier", 1)), _role_name(role)]
		for successor: String in unit.get("upgrade_to", []):
			_append_to(_unit_parents, successor, unit_id)
	_compute_tier_averages()
	for table: String in HERO_GROUPS:
		for hero: Dictionary in hero_data.get(table, []):
			_add_hero(hero, String(HERO_GROUPS[table]))
			if table == "kingdom_lords":
				_index_clan(hero)
	var player: Dictionary = (hero_data.get("player_defaults", {}) as Dictionary).duplicate()
	if not player.is_empty():
		player["name_zh"] = "玩家"
		_add_hero(player, "player")
	var recruitment: Dictionary[String, String] = {}
	for site: Dictionary in campaign_data.get("settlements", []):
		var site_id: String = String(site.get("id", ""))
		var faction_id: String = String(site.get("faction_id", ""))
		var kind: String = String(site.get("kind", ""))
		if _add_entry("settlement", site_id, site, faction_id, kind, "region_zh"):
			_append_to(_sites_by_faction, faction_id, site_id)
			_append_to(_villages_by_seat, String(site.get("bound_to", "")), site_id)
			if kind == "village":
				if not recruitment.has(faction_id):
					recruitment[faction_id] = CampaignSettlement._find_faction_t1_unit(_registry, faction_id)
				_append_to(_villages_by_recruit, recruitment[faction_id], site_id)
			var notable: Dictionary = _dictionary(site.get("notable"))
			if not notable.is_empty() and not String(notable.get("name_zh", "")).is_empty():
				_add_hero({
					"id": "notable_" + site_id, "name_zh": notable.get("name_zh", ""),
					"title_zh": notable.get("role_zh", ""), "faction_id": faction_id,
					"settlement_id": site_id, "bio_zh": notable.get("rumor_zh", ""),
				}, "notable")
	for concept: Dictionary in _data.get("concepts", []):
		var id: String = String(concept.get("id", ""))
		var group: String = String(concept.get("group", "lore"))
		var cat: String = "mechanic" if group == "mechanic" else "lore"
		if _add_entry(cat, id, concept, "", group, "", "", "title_zh", "concept"):
			_index["concept:" + id]["subtitle"] = String(CONCEPT_LABELS.get(group, ""))

	_validate_keys("unit_notes", "unit")
	_validate_keys("kingdom_lore", "kingdom")
	_validate_keys("clan_lore", "clan")
	_validate_keys("aliases", "")
	# E1 pages are static, so validate every generated link while building the reusable cache.
	for key: String in _index:
		_pages[key] = _build_page(key)
	return _diagnostics.is_empty()


func has_entry(key: String, world: CampaignWorld = null) -> bool:
	return _index.has(key) or (key == _realm_key() and not _runtime_faction(world).is_empty()) \
		or (key == CHRONICLE_KEY and world != null)


func get_diagnostics() -> Array[String]:
	return _diagnostics.duplicate()


func get_categories(world: CampaignWorld = null) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var counts: Dictionary[String, int] = {}
	for row: Dictionary in _index.values():
		var id: String = String(row.get("category", ""))
		counts[id] = counts.get(id, 0) + 1
	if has_entry(_realm_key(), world):
		counts["kingdom"] = counts.get("kingdom", 0) + 1
	for category: Dictionary in _data.get("categories", []):
		var id: String = String(category.get("id", ""))
		var count: int = counts.get(id, 0)
		if count > 0:
			var record: Dictionary = category.duplicate()
			record["count"] = count
			out.append(record)
	if world != null:
		out.append({"id": "chronicle", "name_zh": "编年史", "count": 1})
		out.append({"id": "bookmarks", "name_zh": "收藏", "count": world.encyclopedia_bookmarks.size()})
	return out


func get_entries(
	category: String = "", query: String = "", world: CampaignWorld = null, filters: Dictionary = {}, sort_by: String = "title"
) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var words: PackedStringArray = query.strip_edges().to_lower().replace("　", " ").replace("\t", " ").split(" ", false)
	if category == "chronicle":
		if world != null and _matches_search("编年史 帝历 " + CHRONICLE_KEY, words):
			out.append(_chronicle_entry())
		return out
	if category == "bookmarks" and world == null:
		return out
	var keys: Array[String] = world.encyclopedia_bookmarks.duplicate() if category == "bookmarks" else _index.keys()
	if (category.is_empty() or category == "kingdom") and has_entry(_realm_key(), world):
		keys.append(_realm_key())
	var live_lords: Dictionary[String, CampaignParty] = {}
	if world != null and (category.is_empty() or category in ["hero", "bookmarks"]):
		for lord: CampaignParty in world.lords:
			live_lords[lord.id] = lord
			var hero: CampaignHero = lord.get_primary_lord_hero()
			if hero != null:
				live_lords[hero.id] = lord
	var metrics: Dictionary[String, float] = {}
	for key: String in keys:
		var row: Dictionary = _index.get(key, {})
		var realm: bool = key == _realm_key()
		var row_cat: String = String(row.get("category", ""))
		var cat_match: bool = row_cat == category or (category == "concept" and (row_cat == "lore" or row_cat == "mechanic"))
		if not category.is_empty() and category != "bookmarks" and not realm and not cat_match:
			continue
		var entry: Dictionary = _runtime_entry(world) if realm else row.duplicate()
		if entry.is_empty():
			continue
		var lord: CampaignParty = live_lords.get(key.trim_prefix("hero:")) if entry.get("category") == "hero" else null
		_apply_live_entry(entry, world, lord)
		_apply_entry_metadata(entry, world, lord)
		if not _entry_matches_filters(entry, category, filters):
			continue
		var searchable: String = _search.get(key, "")
		if not words.is_empty():
			searchable += "\n" + ("%s %s %s %s" % [key, entry.get("title", ""), entry.get("subtitle", ""), entry.get("faction_title", "")]).to_lower()
		if _matches_search(searchable, words):
			out.append(entry)
			var metric: Variant = _entry_metric(entry, sort_by, world, lord)
			if metric is float or metric is int:
				metrics[key] = float(metric)
	if metrics.is_empty():
		out.sort_custom(_entry_before)
	else:
		out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			var left: float = metrics.get(String(a.get("key", "")), -INF)
			var right: float = metrics.get(String(b.get("key", "")), -INF)
			return left > right if left != right else _entry_before(a, b)
		)
	return out


func get_filters(category: String, world: CampaignWorld = null) -> Dictionary:
	var filters: Dictionary = {}
	if category in ["hero", "settlement", "unit"]:
		var factions: Dictionary = {}
		var tiers: Array[int] = []
		for entry: Dictionary in get_entries(category, "", world, {"group": "all"}):
			var fid: String = String(entry.get("faction_id", ""))
			if not fid.is_empty():
				factions[fid] = String(entry.get("faction_title", fid))
			if category == "unit":
				var tier: int = int(entry.get("tier", 0))
				if tier > 0 and not tiers.has(tier):
					tiers.append(tier)
		filters["faction_id"] = _options(factions, "所有势力")
		if category == "unit":
			var tier_options: Array[Dictionary] = [{"id": "", "title": "所有阶级"}]
			tiers.sort()
			for tier: int in tiers:
				tier_options.append({"id": tier, "title": "%d 阶" % tier})
			filters["tier"] = tier_options
			filters["role"] = _options(ROLE_LABELS, "所有定位")
	if category == "hero":
		var groups: Array[Dictionary] = _options(HERO_LABELS, "主要人物")
		groups.insert(1, {"id": "all", "title": "所有人物"})
		filters["group"] = groups
		if world != null:
			filters["status"] = _options(HERO_STATES, "所有状态")
	elif category == "settlement":
		filters["group"] = _options(SITE_LABELS, "所有类型")
	return filters


func get_sorts(category: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = [{"id": "title", "title": SORT_LABELS["title"]}]
	if category in ["hero", "kingdom", "clan"]:
		out.append({"id": "relation", "title": SORT_LABELS["relation"]})
		out.append({"id": "strength", "title": SORT_LABELS["strength"]})
	elif category == "settlement":
		out.append({"id": "prosperity", "title": SORT_LABELS["prosperity"]})
	return out


func get_home_page(world: CampaignWorld, recent_keys: Array[String] = []) -> Dictionary:
	var sections: Array[Dictionary] = []
	var recent: Array[Dictionary] = _home_links(recent_keys, world)
	_add_section(sections, "", "最近浏览", recent, "暂无浏览记录。" if recent.is_empty() else "")
	if world != null:
		var bookmarks: Array[Dictionary] = _home_links(world.encyclopedia_bookmarks, world)
		_add_section(sections, "", "收藏", bookmarks, "暂无收藏。" if bookmarks.is_empty() else "")
		var realm: Array[Dictionary] = []
		_add_field(realm, "", "查看", "", _entity_key("kingdom", world.diplomacy.player_liege), world)
		_add_section(sections, "", "你的王国", realm)
	return {
		"key": "", "title": "穹下百科", "subtitle": "人物、王国与战役见闻", "sections": sections, "color": Color.WHITE,
		"events": _present_events(world.chronicle.get_events("", 5), world) if world != null else [],
	}


func get_page(key: String, world: CampaignWorld = null) -> Dictionary:
	if key == CHRONICLE_KEY:
		return get_chronicle_page(world)
	var page: Dictionary = _pages.get(key, {}).duplicate(true)
	if page.is_empty() and key == _realm_key():
		page = _runtime_entry(world)
		if not page.is_empty():
			var realm_sections: Array[Dictionary] = []
			var spec: Dictionary = _runtime_faction(world)
			_add_section(realm_sections, key, "势力概况", [], String(spec.get("description_zh", "")))
			page["sections"] = realm_sections
			page["troop_tree"] = _faction_tree(String(spec.get("culture_id", "")))
	if page.is_empty() or world == null:
		return page
	var lord: CampaignParty = _find_lord_for_hero(key.trim_prefix("hero:"), world) if page.get("category") == "hero" else null
	_apply_live_entry(page, world, lord)
	var sections: Array[Dictionary] = page.get("sections", [])
	match String(page.get("category", "")):
		"hero":
			_show_live_hero(sections, page, world, lord)
		"kingdom":
			_show_live_kingdom(sections, page, world)
		"settlement":
			_show_live_settlement(sections, page, world)
		"clan":
			_show_live_clan(sections, page, world)
		"unit":
			_remove_sections(sections, ["招募来源"])
			var village_ids: Array = []
			for site: CampaignSettlement in world.settlements:
				if site.kind == "village" and site.recruits_unit_id == key.trim_prefix("unit:"):
					village_ids.append(site.id)
			_add_recruitment(sections, key, village_ids, String(page.get("faction_id", "")), world)
	page["events"] = _present_events(_related_events(key, world), world)
	return page


func get_chronicle_page(
	world: CampaignWorld, year: int = -1, kingdom_id: String = "", kind: String = ""
) -> Dictionary:
	if world == null:
		return {}
	var page: Dictionary = _chronicle_entry()
	var all_records: Array[Dictionary] = world.chronicle.get_events("", -1)
	var records: Array[Dictionary] = all_records if year <= 0 and kingdom_id.is_empty() and kind.is_empty() \
		else world.chronicle.get_events("", -1, year if year > 0 else -1, kingdom_id, kind)
	page["events"] = _present_events(records, world)
	page["sections"] = []
	page["filters"] = _chronicle_filters(all_records, world)
	return page


func _apply_entry_metadata(entry: Dictionary, world: CampaignWorld, lord: CampaignParty) -> void:
	var id: String = String(entry.get("key", "")).get_slice(":", 1)
	var faction: String = String(entry.get("faction_id", ""))
	entry["faction_title"] = _entry_title(_entity_key("kingdom", faction), world)
	match String(entry.get("category", "")):
		"hero":
			if world == null:
				return
			var group: String = String(entry.get("group", ""))
			var party: CampaignParty = lord
			var hero: CampaignHero = party.get_primary_lord_hero() if party != null else null
			if party == null and world.player != null and group in ["player", "companion"]:
				hero = world.player.get_hero(id)
				if hero != null:
					party = world.player
			var state: String = _hero_state(group, hero, party, world, id)
			entry["status"] = state
			entry["status_zh"] = _hero_state_label(state, group)
			if group == "lord":
				entry["relation"] = world.lord_relations.get_relation(party.id if party != null else id)
		"unit":
			var unit: Dictionary = _registry.get_unit(id)
			entry["tier"] = int(unit.get("tier", 0))
			entry["role"] = String(unit.get("role", ""))
		"kingdom":
			if world != null:
				entry["relation"] = world.get_faction_relation(faction)
		"clan":
			if world != null:
				var relation_sum: float = 0.0
				var members: int = 0
				for lord_id: String in _clan_members.get(id, []):
					if world.get_lord(lord_id) != null:
						relation_sum += float(world.lord_relations.get_relation(lord_id))
						members += 1
				if members > 0:
					entry["relation"] = roundi(relation_sum / float(members))
		"settlement":
			var site: CampaignSettlement = world.get_settlement(id) if world != null else null
			var spec: Dictionary = _rows.get("settlement:" + id, {})
			entry["prosperity_zh"] = _prosperity_label(site.prosperity if site != null else float(spec.get("prosperity", 1.0)))


func _entry_metric(entry: Dictionary, sort_by: String, world: CampaignWorld, lord: CampaignParty) -> Variant:
	var category: String = String(entry.get("category", ""))
	var id: String = String(entry.get("key", "")).get_slice(":", 1)
	if sort_by == "relation":
		return entry.get("relation")
	if sort_by == "prosperity" and category == "settlement":
		var site: CampaignSettlement = world.get_settlement(id) if world != null else null
		var spec: Dictionary = _rows.get("settlement:" + id, {})
		return site.prosperity if site != null else spec.get("prosperity")
	if sort_by != "strength" or world == null:
		return null
	if category == "hero":
		if entry.get("group") == "player" and world.player != null:
			return world.player.get_ready_troops()
		if entry.get("group") != "lord" or entry.get("status") == "captured":
			return null
		if lord != null and _party_is_known(world, lord):
			return lord.get_ready_troops()
		# Keep equal historical bands exactly tied. An enemy's current troops never enter the comparator.
		var seen: Dictionary = world.intel.lord_sighting(lord.id if lord != null else id)
		var count: int = int(seen.get("count", -1))
		return _strength_band_floor(count) if count >= 0 else null
	if category == "kingdom" and _same_realm(world, id) and not bool(entry.get("extinct", false)):
		var ready: int = world.player.get_ready_troops() if world.player != null else 0
		for party: CampaignParty in world.lords:
			if party.faction_id == id and party.is_active_on_map():
				ready += party.get_ready_troops()
		return ready
	if category == "clan":
		var members: Array = _clan_members.get(id, [])
		if members.is_empty():
			return null
		var total: int = 0
		for member_id: String in members:
			var member: CampaignParty = world.get_lord(member_id)
			if member == null or not _party_is_known(world, member):
				return null
			if member.is_active_on_map():
				total += member.get_ready_troops()
		return total
	return null


func _home_links(keys: Array[String], world: CampaignWorld) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var seen: Dictionary[String, bool] = {}
	for key: String in keys:
		if not seen.has(key) and has_entry(key, world):
			seen[key] = true
			_add_field(out, "", "查看", "", key, world)
	return out


static func _entry_matches_filters(entry: Dictionary, category: String, filters: Dictionary) -> bool:
	var faction: String = String(filters.get("faction_id", ""))
	if not faction.is_empty() and entry.get("faction_id") != faction:
		return false
	var group: String = String(filters.get("group", ""))
	if group.is_empty() and category == "hero" and entry.get("group") == "notable":
		return false
	if not group.is_empty() and group != "all" and entry.get("group") != group:
		return false
	var status: String = String(filters.get("status", ""))
	if not status.is_empty() and status != "all" and entry.get("status") != status:
		return false
	var tier: int = int(filters.get("tier", 0))
	if tier > 0 and int(entry.get("tier", 0)) != tier:
		return false
	var role: String = String(filters.get("role", ""))
	return role.is_empty() or role == "all" or entry.get("role") == role


static func _options(labels: Dictionary, all_title: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = [{"id": "", "title": all_title}]
	for id: String in labels:
		out.append({"id": id, "title": String(labels.get(id, id))})
	return out


static func _find_lord_for_hero(id: String, world: CampaignWorld) -> CampaignParty:
	var lord: CampaignParty = world.get_lord(id)
	if lord != null:
		return lord
	lord = world.get_lord("vassal_" + id)
	if lord != null:
		return lord
	return null


static func _hero_state(group: String, hero: CampaignHero, party: CampaignParty, world: CampaignWorld, id: String) -> String:
	var exact: bool = party != null and _party_is_known(world, party)
	var party_id: String = party.id if party != null else id
	if group == "lord":
		for record: Dictionary in world.diplomacy.captive_lords:
			if String(record.get("party_id", "")) == party_id or String(record.get("hero_id", "")) == id:
				return "captured"
		if world.garrison != null and world.garrison.is_lord_in_any_dungeon(world, party_id):
			return "captured"
	if hero != null and not hero.alive:
		return "dead"
	if group == "companion" and hero == null and party == null and world != null and world.chronicle != null:
		for ev: Dictionary in world.chronicle.get_events("hero:" + id, -1):
			if String(ev.get("kind", "")) == "hero_died":
				return "dead"
	if party != null and party.ai_state == "exile":
		return "exiled"
	if hero != null and hero.wounded_days > 0.0 and exact:
		return "wounded"
	if party != null and (exact or group != "lord"):
		return "active" if party.is_active_on_map() else "resting"
	if group == "lord" and not world.intel.lord_sighting(party_id).is_empty():
		return "seen"
	return "available" if group == "companion" else "unknown"


static func _find_lord_dungeon(world: CampaignWorld, lord_id: String) -> CampaignSettlement:
	if world == null or lord_id.is_empty():
		return null
	for site: CampaignSettlement in world.settlements:
		for entry: Dictionary in site.dungeon_lords:
			if String(entry.get("lord_id", "")) == lord_id:
				return site
	return null


static func _hero_state_label(state: String, group: String) -> String:
	if state == "active":
		return "同行" if group == "companion" else "统领部队"
	return String(HERO_STATES.get(state, ""))


static func _prosperity_label(prosperity: float) -> String:
	return "富庶" if prosperity >= 1.15 else ("凋敝" if prosperity < 0.80 else "平稳")


func _add_hero(hero: Dictionary, group: String) -> void:
	var id: String = String(hero.get("id", ""))
	var faction_id: String = String(hero.get("faction_id", ""))
	var portrait: String = String(hero.get("sprite_unit_id", ""))
	if _add_entry("hero", id, hero, faction_id, group, "title_zh", portrait):
		_append_to(_heroes_by_faction, faction_id, id)


func _index_clan(hero: Dictionary) -> void:
	var id: String = String(hero.get("clan_id", ""))
	var name_zh: String = String(hero.get("clan_zh", ""))
	if id.is_empty() or name_zh.is_empty():
		return
	var faction_id: String = String(hero.get("faction_id", ""))
	var key: String = "clan:" + id
	if not _index.has(key):
		var row: Dictionary = {"id": id, "name_zh": name_zh}
		_add_entry("clan", id, row, faction_id, "", "")
		_index[key]["subtitle"] = String(_registry.get_faction(faction_id).get("name_zh", ""))
	elif _index[key].get("title") != name_zh or _index[key].get("faction_id") != faction_id:
		_diagnostics.append("家族 %s 的初始名称或势力不一致。" % id)
		return
	_append_to(_clan_members, id, String(hero.get("id", "")))


func _add_entry(
	category: String, id: String, row: Dictionary, faction_id: String, group: String, subtitle_field: String,
	portrait_unit: String = "", title_field: String = "name_zh", key_prefix: String = ""
) -> bool:
	var prefix: String = category if key_prefix.is_empty() else key_prefix
	var key: String = prefix + ":" + id
	if id.is_empty() or id.contains(":") or _index.has(key):
		_diagnostics.append("重复或无效的百科条目：%s" % key)
		return false
	var title: String = String(row.get(title_field, id))
	var subtitle: String = String(row.get(subtitle_field, ""))
	var faction: Dictionary = _registry.get_faction(faction_id)
	_index[key] = {
		"key": key, "category": category, "title": title, "subtitle": subtitle, "group": group,
		"faction_id": faction_id, "portrait_unit_id": portrait_unit,
		"color": Color.from_string(String(faction.get("primary_color", "")), Color.WHITE),
	}
	_rows[key] = row
	var searchable: Array[String] = [key, title, subtitle, String(row.get("name_en", "")),
		String(row.get("clan_zh", "")), String(faction.get("name_zh", ""))]
	match category:
		"hero":
			searchable.append(String(HERO_LABELS.get(group, "")))
		"settlement":
			searchable.append(String(SITE_LABELS.get(group, "")))
		"unit":
			searchable.append(_role_name(group))
		"lore", "mechanic", "concept":
			searchable.append(String(CONCEPT_LABELS.get(group, "")))
			if group == "mechanic":
				searchable.append("机制")
	var aliases: Dictionary = _data.get("aliases", {}) as Dictionary
	for alias_source: Variant in [row.get("aliases", []), aliases.get(key, [])]:
		if alias_source is String:
			searchable.append(String(alias_source))
		elif alias_source is Array:
			for alias: String in alias_source:
				searchable.append(alias)
	_search[key] = "\n".join(searchable).to_lower()
	return true


func _build_page(key: String) -> Dictionary:
	var page: Dictionary = _index[key].duplicate()
	var row: Dictionary = _rows[key]
	var sections: Array[Dictionary] = []
	match String(page.get("category", "")):
		"hero":
			_build_hero(sections, page, row)
		"kingdom":
			_build_kingdom(sections, page, row)
			page["troop_tree"] = _faction_tree(String(page.get("faction_id", "")))
		"settlement":
			_build_settlement(sections, page, row)
		"unit":
			_build_unit(sections, page, row)
			page["troop_tree"] = _unit_tree(key.trim_prefix("unit:"))
			page["stats"] = _unit_stats(row)
		"clan":
			_build_clan(sections, page)
		"lore", "mechanic", "concept":
			_add_section(sections, key, String(page.get("subtitle", "")), [], String(row.get("body_zh", "")))
	page["sections"] = sections
	return page


func _build_hero(sections: Array[Dictionary], page: Dictionary, row: Dictionary) -> void:
	var key: String = String(page.get("key", ""))
	var group: String = String(page.get("group", ""))
	var fields: Array[Dictionary] = []
	_add_field(fields, key, "身份", String(HERO_LABELS.get(group, "")))
	_add_field(fields, key, "所属势力", "", _entity_key("kingdom", String(page.get("faction_id", ""))))
	_add_field(fields, key, "家族", String(row.get("clan_zh", "")), _entity_key("clan", String(row.get("clan_id", ""))))
	var home: String = String(row.get("home_settlement_id", row.get("home_town_id", row.get("settlement_id", ""))))
	_add_field(fields, key, "故乡" if group == "companion" else "据点", "", _entity_key("settlement", home))
	if group == "companion":
		_add_field(fields, key, "周薪", _format_value(row.get("weekly_wage")))
		_add_field(fields, key, "相熟", "", _entity_key("hero", String(row.get("ally_id", ""))))
		_add_field(fields, key, "对头", "", _entity_key("hero", String(row.get("rival_id", ""))))
	_add_section(sections, key, "人物小传" if group != "notable" else "地方见闻", fields, String(row.get("bio_zh", "")))
	if group == "companion":
		_add_labeled_values(sections, key, "属性", row.get("attributes", {}) as Dictionary, _attribute_labels)
		_add_labeled_values(sections, key, "技能", row.get("skills", {}) as Dictionary, _skill_labels)


func _build_kingdom(sections: Array[Dictionary], page: Dictionary, row: Dictionary) -> void:
	var key: String = String(page.get("key", ""))
	var faction_id: String = String(page.get("faction_id", ""))
	var fields: Array[Dictionary] = []
	_add_field(fields, key, "政体", String(row.get("government_zh", "")))
	var ruler: String = String(row.get("ruler_zh", ""))
	if not ruler.is_empty():
		_add_field(fields, key, "君主或首领", ruler, _ruler_key(faction_id, ruler, bool(row.get("is_major_kingdom", false))))
	_add_field(fields, key, "信仰", String(row.get("faith_zh", "")))
	_add_field(fields, key, "格言", String(row.get("motto_zh", "")))
	_add_section(sections, key, "势力概况", fields, String(row.get("description_zh", "")))
	var lore: Dictionary = _data.get("kingdom_lore", {}) as Dictionary
	var lore_record: Dictionary = lore.get(faction_id, {}) as Dictionary
	for section: Dictionary in lore_record.get("sections", []):
		_add_section(sections, key, String(section.get("title_zh", "史料")), [], String(section.get("body_zh", "")))
	var settlements: Array[Dictionary] = []
	for site_id: String in _sites_by_faction.get(faction_id, []):
		var site: Dictionary = _index.get("settlement:" + site_id, {})
		_add_field(settlements, key, String(SITE_LABELS.get(String(site.get("group", "")), "据点")), "", "settlement:" + site_id)
	_add_section(sections, key, "据点", settlements)
	var clans: Array[Dictionary] = []
	for clan_key: String in _index:
		var clan: Dictionary = _index[clan_key]
		if clan.get("category") == "clan" and clan.get("faction_id") == faction_id:
			_add_field(clans, key, "家族", "", clan_key)
	_add_section(sections, key, "家族", clans)
	var troops: Array[Dictionary] = []
	for unit: Dictionary in _registry.get_units_by_faction(faction_id):
		_add_field(troops, key, "%d 阶" % int(unit.get("tier", 1)), "", _entity_key("unit", String(unit.get("id", ""))))
	_add_section(sections, key, "兵种", troops)


func _build_settlement(sections: Array[Dictionary], page: Dictionary, row: Dictionary) -> void:
	var key: String = String(page.get("key", ""))
	var id: String = String(row.get("id", ""))
	var fields: Array[Dictionary] = []
	_add_field(fields, key, "类型", String(SITE_LABELS.get(String(page.get("group", "")), "")))
	_add_field(fields, key, "地区", String(row.get("region_zh", "")))
	_add_field(fields, key, "所属势力", "", _entity_key("kingdom", String(page.get("faction_id", ""))))
	_add_field(fields, key, "隶属据点", "", _entity_key("settlement", String(row.get("bound_to", ""))))
	var template_id: String = String(row.get("battle_template", ""))
	if not template_id.is_empty():
		var template: Dictionary = SiegeLayout.get_template(template_id)
		_add_field(fields, key, "战场模板", String(template.get("name_zh", "")))
	for village_id: String in _villages_by_seat.get(id, []):
		_add_field(fields, key, "下辖村庄", "", "settlement:" + village_id)
	var notable_key: String = "hero:notable_" + id
	if has_entry(notable_key):
		_add_field(fields, key, "当地名人", "", notable_key)
	_add_section(sections, key, "地方志", fields, String(row.get("description_zh", "")))
	var notable: Dictionary = _dictionary(row.get("notable"))
	_add_section(sections, key, "地方见闻", [], String(notable.get("rumor_zh", "")))


func _build_unit(sections: Array[Dictionary], page: Dictionary, row: Dictionary) -> void:
	var key: String = String(page.get("key", ""))
	var id: String = key.trim_prefix("unit:")
	var fields: Array[Dictionary] = []
	_add_field(fields, key, "所属势力", "", _entity_key("kingdom", String(page.get("faction_id", ""))))
	var role: String = _role_name(String(page.get("group", "")))
	_add_field(fields, key, "定位", role)
	_add_field(fields, key, "周薪", _format_value(row.get("wage")))
	var notes: Dictionary = _data.get("unit_notes", {}) as Dictionary
	var note: String = String(notes.get(id, ""))
	if note.is_empty():
		note = "%d 阶%s。" % [int(row.get("tier", 1)), role]
	_add_section(sections, key, "兵种概况", fields, note)
	var stat_fields: Array[Dictionary] = []
	for stat: Dictionary in _unit_stats(row):
		_add_field(stat_fields, key, String(stat.get("label", "")), String(stat.get("text", "")))
	_add_section(sections, key, "战斗属性", stat_fields)
	if not stat_fields.is_empty():
		sections.back()["kind"] = "unit_stats"
	var links: Array[Dictionary] = []
	for parent: String in _unit_parents.get(id, []):
		_add_field(links, key, "由此进阶", "", "unit:" + parent)
	for successor: String in row.get("upgrade_to", []):
		_add_field(links, key, "可进阶为", "", "unit:" + successor)
	_add_section(sections, key, "兵种进阶", links)
	_add_recruitment(sections, key, _villages_by_recruit.get(id, []), String(page.get("faction_id", "")))


func _build_clan(sections: Array[Dictionary], page: Dictionary) -> void:
	var key: String = String(page.get("key", ""))
	var id: String = key.trim_prefix("clan:")
	var faction_id: String = String(page.get("faction_id", ""))
	var fields: Array[Dictionary] = []
	var members: Array = _clan_members.get(id, [])
	_add_field(fields, key, "所属势力", "", _entity_key("kingdom", faction_id))
	_add_field(fields, key, "代表人物", "", _clan_representative(members, faction_id, null))
	var lore: Dictionary = _dictionary(_dictionary(_data.get("clan_lore")).get(id))
	_add_section(sections, key, "家族概况", fields, String(lore.get("body_zh", "")))
	var member_fields: Array[Dictionary] = []
	for hero_id: String in members:
		_add_field(member_fields, key, "成员", "", "hero:" + hero_id)
	_add_section(sections, key, "成员", member_fields)


func _add_recruitment(
	sections: Array[Dictionary], key: String, villages: Array, faction_id: String, world: CampaignWorld = null
) -> void:
	var fields: Array[Dictionary] = []
	for site_id: String in villages:
		_add_field(fields, key, "可招募村庄", "", "settlement:" + site_id, world)
	if fields.is_empty():
		var id: String = key.trim_prefix("unit:")
		var source: String = "暂无常规招募地"
		if _unit_parents.has(id):
			source = "由前置兵种进阶获得"
		elif faction_id == "mercenaries":
			source = "酒馆雇佣"
		elif faction_id == "outlaws":
			source = "匪帮部伍"
		_add_field(fields, key, "取得方式", source)
	_add_section(sections, key, "招募来源", fields)


func _show_live_hero(sections: Array[Dictionary], page: Dictionary, world: CampaignWorld, lord: CampaignParty) -> void:
	var key: String = String(page.get("key", ""))
	var id: String = key.trim_prefix("hero:")
	var group: String = String(page.get("group", ""))
	if group == "notable":
		_remove_fields(sections, ["所属势力"])
		var n_fields: Array[Dictionary] = []
		_add_field(n_fields, key, "所属势力", "", _entity_key("kingdom", String(page.get("faction_id", ""))), world)
		if not n_fields.is_empty():
			_prepend_live_section(sections, key, "当前归属", n_fields)
		return
	if not group in ["lord", "player", "companion"]:
		return
	var hero: CampaignHero = null
	var party: CampaignParty = lord
	if lord != null:
		hero = lord.get_primary_lord_hero()
	elif world.player != null and group in ["player", "companion"]:
		hero = world.player.get_hero(id)
		if hero != null:
			party = world.player
	var fields: Array[Dictionary] = []
	_remove_fields(sections, ["所属势力"])
	_add_field(fields, key, "所属势力", "", _entity_key("kingdom", String(page.get("faction_id", ""))), world)
	var party_id: String = party.id if party != null else id
	var state: String = _hero_state(group, hero, party, world, id)
	var captive: bool = state == "captured"
	var off_map_known: bool = captive or state == "exiled" or state == "dead"
	var sighting: Dictionary = world.intel.lord_sighting(party_id) if group == "lord" else {}
	var exact: bool = party != null and _party_is_known(world, party)
	if lord != null and _index.get(key, {}).get("group") != "lord":
		_remove_fields(sections, ["身份"])
		_add_field(fields, key, "身份", "领主")
	if captive:
		var dungeon_site: CampaignSettlement = _find_lord_dungeon(world, party_id)
		if dungeon_site != null:
			_add_field(fields, key, "关押地牢", dungeon_site.name_zh, "settlement:" + dungeon_site.id, world)
		else:
			_add_field(fields, key, "俘获者", "", _party_hero_key(world, world.player.id if world.player != null else ""), world)
	_add_field(fields, key, "当前状态", _hero_state_label(state, group))
	if group == "lord":
		var relation: int = world.lord_relations.get_relation(party_id)
		_add_field(fields, key, "与玩家关系", "%+d · %s" % [relation, _relation_label(relation)])
		if not off_map_known:
			if exact:
				_add_field(fields, key, "兵力", "%d 人" % party.get_ready_troops())
			elif not sighting.is_empty():
				var estimate: String = _strength_estimate(int(sighting.get("count", -1)))
				_add_field(fields, key, "兵力", "%s（目击估计）" % estimate if not estimate.is_empty() else UNKNOWN_INTEL)
			else:
				_add_field(fields, key, "兵力", UNKNOWN_INTEL)
		if world.intel.reveal_traits(party_id, relation):
			var traits: PackedStringArray = _revealed_traits(world.lord_relations.get_personality(party_id))
			_add_field(fields, key, "特质", " · ".join(traits))
		if not off_map_known and not sighting.is_empty() and (not exact or party == null or not party.is_active_on_map()):
			var last_site: String = String(sighting.get("settlement_near", ""))
			var last_day: int = int(sighting.get("day", world.get_current_day()))
			var age: int = maxi(0, world.get_current_day() - last_day)
			var text: String = _intel_age(age)
			var site_title: String = _entry_title(_entity_key("settlement", last_site), world)
			if not site_title.is_empty():
				text += " · %s附近" % site_title
			if age >= int(_dictionary(_data.get("rules")).get("last_seen_stale_days", 7)):
				text += "（旧情报）"
			_add_field(fields, key, "最后出现", text, _entity_key("settlement", last_site), world)
	if exact and party.is_active_on_map() and not off_map_known and group in ["lord", "player"]:
		var current: CampaignSettlement = world.find_nearest_settlement(party.pos, false)
		if current != null:
			_add_field(fields, key, "当前位置", "%s附近" % current.name_zh, "settlement:" + current.id, world)
	if party != null and (group == "lord" or group == "player"):
		if group == "player":
			_add_field(fields, key, "兵力", "%d 人" % party.get_ready_troops())
		if exact:
			var army: Dictionary = world.armies.army_for_party(party.id)
			_add_field(fields, key, "所在军团", "", _party_hero_key(world, String(army.get("leader_party_id", ""))), world)
		for site: CampaignSettlement in world.settlements:
			if site.owner_lord_id == party.id:
				_add_field(fields, key, "封地", site.name_zh, "settlement:" + site.id, world)
	if hero != null and (group == "companion" or String(_index.get(key, {}).get("group", "")) == "companion"):
		_remove_sections(sections, ["属性", "技能"])
		_add_labeled_values(sections, key, "属性", hero.attributes, _attribute_labels)
		_add_labeled_values(sections, key, "技能", hero.skills, _skill_labels)
	_prepend_live_section(sections, key, "当前状态", fields)


func _show_live_kingdom(sections: Array[Dictionary], page: Dictionary, world: CampaignWorld) -> void:
	var key: String = String(page.get("key", ""))
	var faction: String = String(page.get("faction_id", ""))
	var fields: Array[Dictionary] = []
	if world.diplomacy.kingdoms.has(faction) or faction == CampaignCrown.REALM_ID:
		_remove_fields(sections, ["君主或首领"])
		var extinct: bool = bool(page.get("extinct", false))
		var ruler: CampaignParty = world.player if faction == CampaignCrown.REALM_ID and world.diplomacy.player_liege == faction \
			else world.get_kingdom_ruler(faction)
		if ruler != null and not extinct:
			_add_field(fields, key, "君主或首领", "", _party_hero_key(world, ruler.id), world)
		_add_field(fields, key, "当前状态", "已灭亡" if extinct else "存续")
		if extinct:
			_describe_extinction(fields, key, faction, world)
		if not extinct:
			var army_size: int = 0
			if _same_realm(world, faction):
				for lord: CampaignParty in world.lords:
					if lord.faction_id == faction and lord.is_active_on_map():
						army_size += lord.get_ready_troops()
				if world.player != null:
					army_size += world.player.get_ready_troops()
			_add_field(fields, key, "总兵力", "%d 人" % army_size if _same_realm(world, faction) else UNKNOWN_INTEL)
			var seen_armies: Dictionary[String, bool] = {}
			var known_realm: bool = _same_realm(world, faction)
			for lord: CampaignParty in world.lords:
				if lord.faction_id == faction and (known_realm or _party_is_known(world, lord)):
					_add_army_field(fields, key, world, lord.id, seen_armies)
			if world.player != null and known_realm:
				_add_army_field(fields, key, world, world.player.id, seen_armies)
			if not known_realm and seen_armies.is_empty():
				_add_field(fields, key, "军团情报", "未目击 / 情报不足")
			var current_day: int = world.get_current_day()
			for other: String in world.diplomacy.kingdoms:
				if other == faction or world.diplomacy.is_extinct(other):
					continue
				var other_key: String = "kingdom:" + other
				if world.diplomacy.is_at_war(faction, other):
					_add_field(fields, key, "交战", "", other_key, world)
				else:
					var days: int = world.diplomacy.truce_days_left(faction, other, current_day)
					if days > 0:
						var other_title: String = _entry_title(other_key, world)
						_add_field(fields, key, "和约", "%s（剩余 %d 天）" % [other_title, days], other_key, world)
		var relation: int = world.get_faction_relation(faction)
		_add_field(fields, key, "与玩家关系", "%+d · %s" % [relation, _relation_label(relation)])
		if _same_realm(world, faction):
			_add_field(fields, key, "玩家身份", String(RANK_LABELS.get(world.diplomacy.player_status, "")))
	_remove_sections(sections, ["据点", "家族"])
	var holdings: Array[Dictionary] = []
	var counts: Dictionary[String, int] = {}
	for site: CampaignSettlement in world.settlements:
		if site.faction_id != faction:
			continue
		counts[site.kind] = counts.get(site.kind, 0) + 1
		_add_field(holdings, key, String(SITE_LABELS.get(site.kind, "据点")), site.name_zh, "settlement:" + site.id, world)
	_add_field(fields, key, "据点", "%d 城镇 · %d 城堡 · %d 村庄" % [counts.get("town", 0), counts.get("castle", 0), counts.get("village", 0)])
	_add_section(sections, key, "据点", holdings)
	var clans: Array[Dictionary] = []
	for id: String in _clan_members:
		for lord_id: String in _clan_members.get(id, []):
			var lord: CampaignParty = world.get_lord(lord_id)
			if lord != null and lord.faction_id == faction:
				_add_field(clans, key, "家族", "", "clan:" + id, world)
				break
	_add_section(sections, key, "家族", clans)
	_prepend_live_section(sections, key, "当前政局", fields)


func _add_army_field(
	fields: Array[Dictionary], key: String, world: CampaignWorld, party_id: String, seen: Dictionary[String, bool]
) -> void:
	var army: Dictionary = world.armies.army_for_party(party_id)
	var army_id: String = String(army.get("id", ""))
	if not army_id.is_empty() and not seen.has(army_id):
		seen[army_id] = true
		_add_field(fields, key, "军团领袖", "", _party_hero_key(world, String(army.get("leader_party_id", ""))), world)


func _show_live_settlement(sections: Array[Dictionary], page: Dictionary, world: CampaignWorld) -> void:
	var key: String = String(page.get("key", ""))
	var site: CampaignSettlement = world.get_settlement(key.trim_prefix("settlement:"))
	if site == null:
		return
	_remove_fields(sections, ["所属势力", "战场模板", "隶属据点", "下辖村庄"])
	var fields: Array[Dictionary] = []
	_add_field(fields, key, "所属势力", "", _entity_key("kingdom", site.faction_id), world)
	if world.player != null:
		_add_field(fields, key, "领主", world.get_settlement_owner_name(site), _party_hero_key(world, site.owner_lord_id), world)
	_add_field(fields, key, "隶属据点", "", _entity_key("settlement", site.bound_to), world)
	for village: CampaignSettlement in world.settlements:
		if village.bound_to == site.id:
			_add_field(fields, key, "下辖村庄", village.name_zh, "settlement:" + village.id, world)
	_add_field(fields, key, "繁荣度", _prosperity_label(site.prosperity))
	var siege: Dictionary = world.sieges.get_for_settlement(site.id)
	if not siege.is_empty():
		_add_field(fields, key, "当前状态", "被围攻")
		_add_field(fields, key, "围城方", "", _entity_key("kingdom", String(siege.get("attacker_faction", ""))), world)
	elif site.raided_until_hour > world.campaign_hours:
		_add_field(fields, key, "当前状态", "被劫掠（剩余 %d 天）" % ceili((site.raided_until_hour - world.campaign_hours) / 24.0))
	else:
		_add_field(fields, key, "当前状态", "和平")
	if site.kind == "village":
		_add_field(fields, key, "征募兵种", "", _entity_key("unit", site.recruits_unit_id), world)
	else:
		var direct: bool = world.player != null and site.owner_lord_id == world.player.id \
			and not world.is_faction_hostile_to_player(site.faction_id)
		var own: bool = _same_realm(world, site.faction_id) or direct
		var garrison: int = site.get_garrison_total()
		_add_field(fields, key, "驻军", "%d 人" % garrison if own else _garrison_band(garrison))
		if not own:
			var report: Dictionary = world.intel.settlement_report(site.id)
			var reported_count: int = int(report.get("count", -1))
			if reported_count >= 0:
				var age: int = maxi(0, world.get_current_day() - int(report.get("day", world.get_current_day())))
				var note: String = "%s记录：%d 人" % [_intel_age(age), reported_count]
				var recorded_faction: String = String(report.get("faction_at_visit", ""))
				if not recorded_faction.is_empty() and recorded_faction != site.faction_id:
					note += "（易主前的旧情报）"
				else:
					note += "（历史情报）"
				_add_field(fields, key, "驻军情报", note)
	for id: String in site.completed_buildings:
		var building: Dictionary = _dictionary(world.fief_economy.buildings.get(id))
		_add_field(fields, key, "已建建筑", String(building.get("name_zh", "")))
	var template: Dictionary = SiegeLayout.get_template(site.battle_template) if not site.battle_template.is_empty() else {}
	if template.is_empty() and world.terrain != null:
		var params: BattleSceneParams = BattleSceneParams.create_for_settlement(site, world.terrain)
		template = SiegeLayout.get_template(params.battle_template_id)
	_add_field(fields, key, "战场模板", String(template.get("name_zh", "")))
	_prepend_live_section(sections, key, "当前据点", fields)


func _show_live_clan(sections: Array[Dictionary], page: Dictionary, world: CampaignWorld) -> void:
	var key: String = String(page.get("key", ""))
	var members: Array = _clan_members.get(key.trim_prefix("clan:"), [])
	var fields: Array[Dictionary] = []
	var factions: Array[String] = []
	var known: bool = not members.is_empty()
	var soldiers: int = 0
	var relation_sum: float = 0.0
	var live_members: int = 0
	for id: String in members:
		var lord: CampaignParty = world.get_lord(id)
		if lord == null:
			known = false
			continue
		live_members += 1
		relation_sum += float(world.lord_relations.get_relation(id))
		if not factions.has(lord.faction_id) and not lord.faction_id.is_empty():
			factions.append(lord.faction_id)
		if _party_is_known(world, lord):
			if lord.is_active_on_map():
				soldiers += lord.get_ready_troops()
		else:
			known = false
	if live_members == 0:
		return
	_remove_fields(sections, ["所属势力", "代表人物"])
	for faction: String in factions:
		_add_field(fields, key, "所属势力", "", "kingdom:" + faction, world)
	_add_field(fields, key, "代表人物", "", _clan_representative(members, String(page.get("faction_id", "")), world), world)
	_add_field(fields, key, "总兵力", "%d 人" % soldiers if known else UNKNOWN_INTEL)
	var mean_relation: int = roundi(relation_sum / float(live_members))
	_add_field(fields, key, "平均关系", "%+d · %s" % [mean_relation, _relation_label(mean_relation)])
	for site: CampaignSettlement in world.settlements:
		if members.has(site.owner_lord_id):
			_add_field(fields, key, "封地", site.name_zh, "settlement:" + site.id, world)
	_prepend_live_section(sections, key, "当前家族", fields)


func _clan_representative(members: Array, faction: String, world: CampaignWorld) -> String:
	var first_known: String = ""
	for id: String in members:
		if world != null:
			var lord: CampaignParty = world.get_lord(id)
			if lord == null:
				continue
			if first_known.is_empty():
				first_known = id
			var ruler: CampaignParty = world.get_kingdom_ruler(lord.faction_id)
			if ruler != null and ruler.id == id and not world.diplomacy.is_extinct(lord.faction_id):
				return "hero:" + id
		else:
			if first_known.is_empty():
				first_known = id
			var faction_row: Dictionary = _registry.get_faction(faction)
			if _ruler_key(faction, String(faction_row.get("ruler_zh", "")), bool(faction_row.get("is_major_kingdom", false))) == "hero:" + id:
				return "hero:" + id
	return _entity_key("hero", first_known)


func _apply_live_entry(entry: Dictionary, world: CampaignWorld, lord: CampaignParty = null) -> void:
	if world == null:
		return
	var key: String = String(entry.get("key", ""))
	var faction: String = String(entry.get("faction_id", ""))
	match String(entry.get("category", "")):
		"hero":
			if lord != null:
				faction = lord.faction_id
				var hero: CampaignHero = lord.get_primary_lord_hero()
				if hero != null:
					entry["title"] = hero.name_zh
					entry["subtitle"] = hero.title_zh
					entry["portrait_unit_id"] = hero.sprite_unit_id
				if entry.get("group") == "companion":
					entry["group"] = "lord"
			elif entry.get("group") == "player" and world.player != null:
				faction = world.diplomacy.player_liege
				var hero: CampaignHero = world.player.get_player_hero()
				if hero != null:
					entry["title"] = hero.name_zh
					entry["subtitle"] = hero.title_zh
					entry["portrait_unit_id"] = hero.sprite_unit_id
			elif entry.get("group") == "notable":
				var notable_site: CampaignSettlement = world.get_settlement(key.trim_prefix("hero:notable_"))
				if notable_site != null:
					faction = notable_site.faction_id
		"settlement":
			var site: CampaignSettlement = world.get_settlement(key.trim_prefix("settlement:"))
			if site != null:
				faction = site.faction_id
				entry["title"] = site.name_zh
				entry["subtitle"] = site.region_zh
		"kingdom":
			entry["extinct"] = world.diplomacy.is_extinct(faction)
	entry["faction_id"] = faction
	var spec: Dictionary = world.registry.get_faction(faction) if world.registry != null else {}
	var color: Color = Color.from_string(String(spec.get("primary_color", "")), entry.get("color", Color.WHITE))
	entry["color"] = color.lerp(Color.GRAY, 0.75) if bool(entry.get("extinct", false)) else color


func _runtime_entry(world: CampaignWorld) -> Dictionary:
	var spec: Dictionary = _runtime_faction(world)
	if spec.is_empty():
		return {}
	var row: Dictionary = {
		"key": _realm_key(), "title": String(spec.get("name_zh", "玩家王国")), "category": "kingdom",
		"subtitle": String(spec.get("government_zh", "")), "faction_id": CampaignCrown.REALM_ID, "group": "",
		"color": Color.from_string(String(spec.get("primary_color", "")), Color.WHITE), "portrait_unit_id": "",
	}
	_apply_live_entry(row, world)
	return row


func _entry_title(key: String, world: CampaignWorld) -> String:
	if key == CHRONICLE_KEY:
		return "帝历编年史"
	if key == _realm_key():
		return String(_runtime_faction(world).get("name_zh", ""))
	var entry: Dictionary = _index.get(key, {})
	if entry.get("group") == "player" and world != null and world.player != null:
		var hero: CampaignHero = world.player.get_player_hero()
		if hero != null:
			return hero.name_zh
	return String(entry.get("title", ""))


func _party_hero_key(world: CampaignWorld, party_id: String) -> String:
	if party_id.is_empty():
		return ""
	var canonical: String = world.chronicle_party_ref(party_id)
	return canonical if has_entry(canonical, world) else ""


func _garrison_band(count: int) -> String:
	var bands: Array = _dictionary(_data.get("rules")).get("intel_garrison_bands", [])
	if bands.size() != GARRISON_LABELS.size() - 1:
		return UNKNOWN_INTEL
	var rank: int = 0
	for threshold: Variant in bands:
		rank += int(count >= int(threshold))
	return GARRISON_LABELS[rank]


func _revealed_traits(personality: Dictionary) -> PackedStringArray:
	var out: PackedStringArray = []
	var labels: Dictionary = _dictionary(_data.get("trait_labels"))
	for id: String in labels:
		var score: int = int(personality.get(id, 0))
		var label: String = String(_dictionary(labels.get(id)).get(str(score), ""))
		if not label.is_empty():
			out.append(label)
	return out


static func _strength_estimate(count: int) -> String:
	match _strength_band_floor(count):
		0:
			return "不足十人"
		10:
			return "数十人"
		100:
			return "百余人"
		200:
			return "数百人"
		_:
			return ""


static func _strength_band_floor(count: int) -> int:
	for floor_value: int in [200, 100, 10, 0]:
		if count >= floor_value:
			return floor_value
	return -1


static func _intel_age(days: int) -> String:
	return "当日" if days <= 0 else "%d 天前" % days


func _describe_extinction(fields: Array[Dictionary], key: String, extinct_id: String, world: CampaignWorld) -> void:
	for event: Dictionary in world.chronicle.get_events(key, -1, -1, "", "kingdom_extinct"):
		var details: Dictionary = _dictionary(event.get("details"))
		if String(details.get("extinct_faction", "")) != extinct_id:
			continue
		_add_field(fields, key, "灭亡时间", world.chronicle.date_zh(int(event.get("day", 1))))
		var conqueror: String = String(details.get("conqueror", ""))
		_add_field(fields, key, "征服方", "", _entity_key("kingdom", conqueror), world)
		return


func _related_events(key: String, world: CampaignWorld) -> Array[Dictionary]:
	if not key.begins_with("clan:"):
		return world.chronicle.get_events(key, RELATED_EVENTS_LIMIT)
	var clan_refs: Dictionary[String, bool] = {key: true}
	for member_id: String in _clan_members.get(key.trim_prefix("clan:"), []):
		clan_refs["hero:" + member_id] = true
	var records: Array[Dictionary] = []
	for event: Dictionary in world.chronicle.get_events("", -1):
		for ref: String in event.get("refs", []):
			if clan_refs.has(ref):
				records.append(event)
				break
		if records.size() >= RELATED_EVENTS_LIMIT:
			break
	return records


func _present_events(events: Array[Dictionary], world: CampaignWorld) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for event: Dictionary in events:
		var relevant: Array[Dictionary] = []
		for ref: String in event.get("refs", []):
			if has_entry(ref, world):
				relevant.append({"link": ref, "text": _entry_title(ref, world)})
		out.append({
			"date": world.chronicle.date_zh(int(event.get("day", 1))), "text": String(event.get("text_zh", "")),
			"kind": String(event.get("kind", "")), "refs": relevant,
		})
	return out


func _chronicle_filters(records: Array[Dictionary], world: CampaignWorld) -> Dictionary:
	var year_ids: Dictionary[int, bool] = {}
	var kingdom_ids: Dictionary[String, bool] = {}
	var kinds: Dictionary[String, bool] = {}
	for event: Dictionary in records:
		var year: int = world.chronicle.date_year(int(event.get("day", 1)))
		year_ids[year] = true
		var kind: String = String(event.get("kind", ""))
		if EVENT_LABELS.has(kind):
			kinds[kind] = true
		for ref: String in event.get("refs", []):
			if ref.begins_with("kingdom:") and has_entry(ref, world):
				kingdom_ids[ref.trim_prefix("kingdom:")] = true
	var years: Array[int] = year_ids.keys()
	years.sort()
	years.reverse()
	var kingdom_keys: Array[String] = kingdom_ids.keys()
	kingdom_keys.sort()
	var kingdoms: Array[Dictionary] = []
	for kingdom: String in kingdom_keys:
		kingdoms.append({"id": kingdom, "title": _entry_title("kingdom:" + kingdom, world)})
	var filters: Array[Dictionary] = []
	for kind: String in EVENT_LABELS:
		if kinds.has(kind):
			filters.append({"id": kind, "title": EVENT_LABELS.get(kind, "")})
	return {"years": years, "kingdoms": kingdoms, "kinds": filters}


static func _chronicle_entry() -> Dictionary:
	return {
		"key": CHRONICLE_KEY, "category": "chronicle", "title": "帝历编年史", "subtitle": "战役大事",
		"group": "", "faction_id": "", "portrait_unit_id": "", "color": Color.WHITE,
	}


func _compute_tier_averages() -> void:
	var sums: Dictionary[int, Dictionary] = {}
	var counts: Dictionary[int, Dictionary] = {}
	for unit: Dictionary in _registry.units.values():
		var tier: int = int(unit.get("tier", 1))
		if not sums.has(tier):
			sums[tier] = {}
			counts[tier] = {}
		var tier_sum: Dictionary = sums[tier]
		var tier_count: Dictionary = counts[tier]
		for stat_id: String in STAT_LABELS:
			if unit.has(stat_id):
				tier_sum[stat_id] = float(tier_sum.get(stat_id, 0.0)) + float(unit.get(stat_id, 0.0))
				tier_count[stat_id] = int(tier_count.get(stat_id, 0)) + 1
	for tier: int in sums:
		var averages: Dictionary = {}
		for stat_id: String in sums[tier]:
			averages[stat_id] = float(sums[tier].get(stat_id, 0.0)) / float(counts[tier].get(stat_id, 1))
		_tier_averages[tier] = averages


func _unit_stats(unit: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var averages: Dictionary = _tier_averages.get(int(unit.get("tier", 1)), {})
	for stat_id: String in STAT_LABELS:
		if unit.has(stat_id):
			var value: float = float(unit.get(stat_id, 0.0))
			var average: float = float(averages.get(stat_id, value))
			var format: String = String(STAT_FORMATS.get(stat_id, "number"))
			out.append({
				"label": String(STAT_LABELS.get(stat_id, "")), "format": format, "value": value, "average": average,
				"text": _format_stat(value, format), "average_text": _format_stat(average, format),
			})
	return out


func _faction_tree(faction: String) -> Dictionary:
	var members: Dictionary[String, bool] = {}
	for unit: Dictionary in _registry.get_units_by_faction(faction):
		var id: String = String(unit.get("id", ""))
		if not id.is_empty():
			members[id] = true
	return _build_tree(members)


func _unit_tree(id: String) -> Dictionary:
	var members: Dictionary[String, bool] = {}
	_collect_branch(id, true, members)
	_collect_branch(id, false, members)
	return _build_tree(members, id)


func _collect_branch(id: String, upward: bool, members: Dictionary[String, bool]) -> void:
	var stack: Array[String] = [id]
	var visited: Dictionary[String, bool] = {}
	while not stack.is_empty():
		var next_id: String = stack.pop_back()
		if visited.has(next_id) or not _registry.has_unit(next_id):
			continue
		visited[next_id] = true
		members[next_id] = true
		var next: Array = _unit_parents.get(next_id, []) if upward else _registry.get_unit(next_id).get("upgrade_to", [])
		for child_id: String in next:
			stack.append(child_id)


func _build_tree(members: Dictionary[String, bool], highlighted: String = "") -> Dictionary:
	var nodes: Array[Dictionary] = []
	var edges: Array[Dictionary] = []
	var unit_ids: Array[String] = members.keys()
	unit_ids.sort_custom(_unit_before)
	for id: String in unit_ids:
		var unit: Dictionary = _registry.get_unit(id)
		var key: String = "unit:" + id
		nodes.append({
			"key": key, "title": _entry_title(key, null), "tier": int(unit.get("tier", 1)),
			"portrait_unit_id": id, "highlighted": id == highlighted,
		})
		for child_id: String in unit.get("upgrade_to", []):
			if members.has(child_id):
				edges.append({"from": key, "to": "unit:" + child_id})
	return {"nodes": nodes, "edges": edges}


func _unit_before(a: String, b: String) -> bool:
	var tier_a: int = int(_registry.get_unit(a).get("tier", 1))
	var tier_b: int = int(_registry.get_unit(b).get("tier", 1))
	return tier_a < tier_b if tier_a != tier_b else a < b


func _prepend_live_section(sections: Array[Dictionary], key: String, title: String, fields: Array[Dictionary]) -> void:
	var current: Array[Dictionary] = []
	_add_section(current, key, title, fields)
	if not current.is_empty():
		sections.push_front(current[0])


static func _remove_fields(sections: Array[Dictionary], labels: Array[String]) -> void:
	for section: Dictionary in sections:
		var fields: Array = section.get("fields", [])
		for i in range(fields.size() - 1, -1, -1):
			var field: Dictionary = fields[i] as Dictionary
			if labels.has(String(field.get("label", ""))):
				fields.remove_at(i)
	for i in range(sections.size() - 1, -1, -1):
		var section: Dictionary = sections[i]
		if (section.get("fields", []) as Array).is_empty() and (section.get("paragraphs", []) as Array).is_empty():
			sections.remove_at(i)


static func _remove_sections(sections: Array[Dictionary], titles: Array[String]) -> void:
	for i in range(sections.size() - 1, -1, -1):
		if titles.has(String(sections[i].get("title", ""))):
			sections.remove_at(i)


static func _realm_key() -> String:
	return "kingdom:" + CampaignCrown.REALM_ID


static func _runtime_faction(world: CampaignWorld) -> Dictionary:
	if world == null:
		return {}
	if not world.crown.faction.is_empty():
		return world.crown.faction
	return world.registry.get_faction(CampaignCrown.REALM_ID) if world.registry != null else {}


static func _same_realm(world: CampaignWorld, faction: String) -> bool:
	return not faction.is_empty() and faction == world.diplomacy.player_liege


static func _party_is_known(world: CampaignWorld, party: CampaignParty) -> bool:
	if _same_realm(world, party.faction_id) or party == world.player:
		return true
	if world.player == null:
		return false
	var player_army: Dictionary = world.armies.get_player_army(world)
	return not player_army.is_empty() and world.armies.army_for_party(party.id).get("id") == player_army.get("id")


static func _relation_label(relation: int) -> String:
	if relation >= 50:
		return "亲近"
	if relation >= 20:
		return "友善"
	if relation <= -50:
		return "仇视"
	if relation <= -20:
		return "冷淡"
	return "平常"


static func _format_stat(value: float, format: String) -> String:
	if format == "percent":
		return "%.1f%%" % (value * 100.0)
	if format == "multiplier":
		return "×%.2f" % value
	return str(int(value)) if value == floorf(value) else "%.2f" % value


static func _matches_search(searchable: String, words: PackedStringArray) -> bool:
	for word: String in words:
		if not searchable.contains(word):
			return false
	return true


func _add_labeled_values(
	sections: Array[Dictionary], key: String, title: String, values: Dictionary, labels: Dictionary
) -> void:
	var fields: Array[Dictionary] = []
	for id: String in labels:
		if values.has(id):
			_add_field(fields, key, String(labels.get(id, id)), _format_value(values.get(id)))
	_add_section(sections, key, title, fields)


func _add_field(
	fields: Array[Dictionary], source: String, label: String, value: String, link: String = "", world: CampaignWorld = null
) -> void:
	var field: Dictionary = {"label": label}
	if not link.is_empty():
		if has_entry(link, world):
			field["link"] = link
			if value.is_empty():
				value = _entry_title(link, world)
		elif world == null:
			_diagnostics.append("%s → %s：无效引用。" % [source, link])
	if not value.is_empty():
		field["text"] = value
		fields.append(field)


func _add_section(sections: Array[Dictionary], source: String, title: String, fields: Array[Dictionary], body: String = "") -> void:
	var paragraphs: Array[Array] = []
	for raw_line: String in body.split("\n", false):
		var line: String = raw_line.strip_edges()
		if not line.is_empty():
			paragraphs.append(_parse_line(source, line))
	if not fields.is_empty() or not paragraphs.is_empty():
		sections.append({"title": title, "fields": fields, "paragraphs": paragraphs})


func _parse_line(source: String, line: String) -> Array[Dictionary]:
	var segments: Array[Dictionary] = []
	var offset: int = 0
	for pair: RegExMatch in _tokens.search_all(line):
		var start: int = pair.get_start()
		if start > offset:
			segments.append({"text": line.substr(offset, start - offset)})
		offset = pair.get_end()
		if pair.get_start(1) >= 0:
			var link_spec: String = pair.get_string(1)
			var parts: PackedStringArray = link_spec.split("|", true, 1)
			var link: String = parts[0].strip_edges()
			var label: String = parts[1].strip_edges() if parts.size() > 1 else ""
			if has_entry(link):
				segments.append({"text": label if not label.is_empty() else String(_index[link].get("title", "")), "link": link})
			else:
				_diagnostics.append("%s → %s：无效正文链接。" % [source, link])
				segments.append({"text": label if not label.is_empty() else link})
		else:
			var path: String = pair.get_string(2)
			var value: Variant = _rule_value(path)
			var resolved: String = _format_value(value)
			if value == null or resolved.is_empty():
				_diagnostics.append("%s：无效规则占位符 {%s}。" % [source, path])
				resolved = pair.get_string()
			segments.append({"text": resolved})
	if offset < line.length():
		segments.append({"text": line.substr(offset)})
	return segments


func _rule_value(path: String) -> Variant:
	var cursor: Variant = _rule_sources
	for part: String in path.split("."):
		if not cursor is Dictionary:
			return null
		cursor = (cursor as Dictionary).get(part)
	return cursor


func _ruler_key(faction_id: String, ruler: String, major: bool) -> String:
	for id: String in _heroes_by_faction.get(faction_id, []):
		var hero: Dictionary = _index.get("hero:" + id, {})
		var group: String = String(hero.get("group", ""))
		if major and group == "lord":
			# CampaignWorld also treats the first lord authored for a major kingdom as its initial ruler.
			return "hero:" + id
		if group == "dignitary" and ruler.contains(String(hero.get("title", ""))):
			return "hero:" + id
	return ""


func _load_table(filename: String) -> Dictionary:
	var path: String = DATA_PATH.path_join(filename)
	var doc: JSON = JSON.new()
	if not FileAccess.file_exists(path) or doc.parse(FileAccess.get_file_as_string(path)) != OK or not doc.data is Dictionary:
		_diagnostics.append("无法读取百科来源：%s。" % filename)
		return {}
	return doc.data as Dictionary


func _validate_keys(table: String, category: String) -> void:
	var values: Dictionary = _data.get(table, {}) as Dictionary
	for key: String in values:
		if not has_entry(_entity_key(category, key) if not category.is_empty() else key):
			_diagnostics.append("%s：未知条目 %s。" % [table, key])


static func _entity_key(category: String, id: String) -> String:
	return category + ":" + id if not id.is_empty() else ""


static func _dictionary(value: Variant) -> Dictionary:
	return value as Dictionary if value is Dictionary else {}


static func _append_to(mapping: Dictionary[String, Array], key: String, id: String) -> void:
	if not key.is_empty():
		if not mapping.has(key):
			mapping[key] = []
		mapping[key].append(id)


static func _role_name(role: String) -> String:
	return String(ROLE_LABELS.get(role, "部队"))


static func _format_value(value: Variant) -> String:
	if value is float:
		var number: float = float(value)
		return str(int(number)) if number == floorf(number) else str(number)
	if value is bool:
		return "是" if bool(value) else "否"
	return str(value) if value is String or value is int else ""


func _entry_before(a: Dictionary, b: Dictionary) -> bool:
	var left_category: int = _category_order.get(String(a.get("category", "")), _category_order.size())
	var right_category: int = _category_order.get(String(b.get("category", "")), _category_order.size())
	if left_category != right_category:
		return left_category < right_category
	var left_group: String = String(a.get("group", ""))
	var right_group: String = String(b.get("group", ""))
	if (left_group == "notable") != (right_group == "notable"):
		return right_group == "notable"
	var left_title: String = String(a.get("title", ""))
	var right_title: String = String(b.get("title", ""))
	if left_title != right_title:
		return left_title.naturalnocasecmp_to(right_title) < 0
	return String(a.get("key", "")) < String(b.get("key", ""))
