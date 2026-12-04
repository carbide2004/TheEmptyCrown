class_name CampaignEncyclopedia
extends RefCounted
## Static encyclopedia index and structured pages; no dependency on the scene tree.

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
const CONCEPT_LABELS: Dictionary = {"mechanic": "机制", "lore": "史料"}
const STAT_LABELS: Dictionary = {
	"hp": "生命", "armor": "护甲", "attack_damage": "攻击", "attack_range": "射程",
	"move_speed": "速度", "morale_base": "士气", "anti_cavalry_mult": "反骑",
	"charge_bonus": "冲锋", "armor_pierce": "破甲",
}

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
	for table: String in HERO_GROUPS:
		for hero: Dictionary in hero_data.get(table, []):
			_add_hero(hero, String(HERO_GROUPS[table]))
	var player: Dictionary = (hero_data.get("player_defaults", {}) as Dictionary).duplicate()
	if not player.is_empty():
		player["name_zh"] = "玩家"
		_add_hero(player, "player")
	for site: Dictionary in campaign_data.get("settlements", []):
		var site_id: String = String(site.get("id", ""))
		var faction_id: String = String(site.get("faction_id", ""))
		var kind: String = String(site.get("kind", ""))
		if _add_entry("settlement", site_id, site, faction_id, kind, "region_zh"):
			_append_to(_sites_by_faction, faction_id, site_id)
			_append_to(_villages_by_seat, String(site.get("bound_to", "")), site_id)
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
		if _add_entry("concept", id, concept, "", group, "", "", "title_zh"):
			_index["concept:" + id]["subtitle"] = String(CONCEPT_LABELS.get(group, ""))

	_validate_keys("unit_notes", "unit")
	_validate_keys("kingdom_lore", "kingdom")
	_validate_keys("aliases", "")
	# E1 pages are static, so validate every generated link while building the reusable cache.
	for key: String in _index:
		_pages[key] = _build_page(key)
	return _diagnostics.is_empty()


func has_entry(key: String) -> bool:
	return _index.has(key)


func get_diagnostics() -> Array[String]:
	return _diagnostics.duplicate()


func get_categories() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var counts: Dictionary[String, int] = {}
	for row: Dictionary in _index.values():
		var id: String = String(row.get("category", ""))
		counts[id] = counts.get(id, 0) + 1
	for category: Dictionary in _data.get("categories", []):
		var id: String = String(category.get("id", ""))
		var count: int = counts.get(id, 0)
		if count > 0:
			var record: Dictionary = category.duplicate()
			record["count"] = count
			out.append(record)
	return out


func get_entries(category: String = "", query: String = "", _world: CampaignWorld = null) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var words: PackedStringArray = query.strip_edges().to_lower().replace("　", " ").replace("\t", " ").split(" ", false)
	for key: String in _index:
		var row: Dictionary = _index[key]
		if not category.is_empty() and String(row.get("category", "")) != category:
			continue
		var searchable: String = _search.get(key, "")
		var matches: bool = true
		for word: String in words:
			if not searchable.contains(word):
				matches = false
				break
		if matches:
			out.append(row.duplicate())
	out.sort_custom(_entry_before)
	return out


func get_page(key: String, _world: CampaignWorld = null) -> Dictionary:
	return _pages.get(key, {}).duplicate(true)


func _add_hero(hero: Dictionary, group: String) -> void:
	var id: String = String(hero.get("id", ""))
	var faction_id: String = String(hero.get("faction_id", ""))
	var portrait: String = String(hero.get("sprite_unit_id", ""))
	if _add_entry("hero", id, hero, faction_id, group, "title_zh", portrait):
		_append_to(_heroes_by_faction, faction_id, id)


func _add_entry(
	category: String, id: String, row: Dictionary, faction_id: String, group: String, subtitle_field: String,
	portrait_unit: String = "", title_field: String = "name_zh"
) -> bool:
	var key: String = category + ":" + id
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
		"concept":
			searchable.append(String(CONCEPT_LABELS.get(group, "")))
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
		"settlement":
			_build_settlement(sections, page, row)
		"unit":
			_build_unit(sections, page, row)
		"concept":
			_add_section(sections, key, String(page.get("subtitle", "")), [], String(row.get("body_zh", "")))
	page["sections"] = sections
	return page


func _build_hero(sections: Array[Dictionary], page: Dictionary, row: Dictionary) -> void:
	var key: String = String(page.get("key", ""))
	var group: String = String(page.get("group", ""))
	var fields: Array[Dictionary] = []
	_add_field(fields, key, "身份", String(HERO_LABELS.get(group, "")))
	_add_field(fields, key, "所属势力", "", _entity_key("kingdom", String(page.get("faction_id", ""))))
	_add_field(fields, key, "家族", String(row.get("clan_zh", "")))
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
	_add_labeled_values(sections, key, "战斗属性", row, STAT_LABELS)
	var links: Array[Dictionary] = []
	for parent: String in _unit_parents.get(id, []):
		_add_field(links, key, "由此进阶", "", "unit:" + parent)
	for successor: String in row.get("upgrade_to", []):
		_add_field(links, key, "可进阶为", "", "unit:" + successor)
	_add_section(sections, key, "兵种进阶", links)


func _add_labeled_values(
	sections: Array[Dictionary], key: String, title: String, values: Dictionary, labels: Dictionary
) -> void:
	var fields: Array[Dictionary] = []
	for id: String in labels:
		if values.has(id):
			_add_field(fields, key, String(labels.get(id, id)), _format_value(values.get(id)))
	_add_section(sections, key, title, fields)


func _add_field(fields: Array[Dictionary], source: String, label: String, value: String, link: String = "") -> void:
	var field: Dictionary = {"label": label}
	if not link.is_empty():
		if has_entry(link):
			field["link"] = link
			if value.is_empty():
				value = String(_index[link].get("title", ""))
		else:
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
