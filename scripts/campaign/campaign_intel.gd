class_name CampaignIntel
extends RefCounted
## Snapshots of information the player has actually encountered. No live enemy position is returned.

var _last_seen: Dictionary[String, Dictionary] = {}
var _settlement_intel: Dictionary[String, Dictionary] = {}
var _met_heroes: Dictionary[String, bool] = {}
var _hero_by_lord: Dictionary[String, String] = {}
var _lord_by_hero: Dictionary[String, String] = {}
var _trait_relation: int = 20
var _sighting_interval: float = 1.5
var _sighting_distance_squared: float = 36.0


func reset(settings: Dictionary) -> void:
	_last_seen.clear()
	_settlement_intel.clear()
	_met_heroes.clear()
	_hero_by_lord.clear()
	_lord_by_hero.clear()
	_trait_relation = int(settings.get("personality_reveal_relation", 20))
	_sighting_interval = float(settings.get("last_seen_interval_hours", 1.5))
	var distance: float = float(settings.get("last_seen_move_distance", 6.0))
	_sighting_distance_squared = distance * distance


func observe_lord(world: CampaignWorld, lord: CampaignParty, vision: float) -> void:
	if world.player == null or lord == null or lord.rest_timer_hours > 0.0 \
			or not lord.is_active_on_map() or not world.is_party_spotted(lord, vision):
		return
	var earlier: Dictionary = _last_seen.get(lord.id, {}) as Dictionary
	if not earlier.is_empty():
		var xy: Array = earlier.get("pos", [0.0, 0.0]) as Array
		var old_pos: Vector2 = Vector2(float(xy[0]), float(xy[1]))
		var old_hour: float = (int(earlier.get("day", 1)) - 1) * 24.0 + float(earlier.get("hour", 0.0))
		if world.campaign_hours - old_hour < _sighting_interval \
				and lord.pos.distance_squared_to(old_pos) < _sighting_distance_squared:
			return
	_index_lord(lord)
	var nearby: CampaignSettlement = world.find_nearest_settlement(lord.pos, false)
	_last_seen[lord.id] = {"pos": [lord.pos.x, lord.pos.y], "settlement_near": nearby.id if nearby != null else "",
		"day": world.get_current_day(), "hour": world.get_current_hour_of_day(), "count": lord.get_total_troops()}


func record_settlement_intel(world: CampaignWorld, site: CampaignSettlement) -> void:
	if site == null or site.kind == "village":
		return
	_settlement_intel[site.id] = {"day": world.get_current_day(), "hour": world.get_current_hour_of_day(),
		"count": site.get_garrison_total(), "faction_at_visit": site.faction_id}


func record_met(hero_id: String) -> void:
	if not hero_id.is_empty():
		_met_heroes[hero_id] = true


func reveal_traits(lord_id: String, relation: int) -> bool:
	return relation >= _trait_relation or _met_heroes.has(lord_id) \
		or _met_heroes.has(String(_hero_by_lord.get(lord_id, ""))) \
		or _met_heroes.has(String(_lord_by_hero.get(lord_id, "")))


func lord_sighting(id: String) -> Dictionary:
	var lord_id: String = String(_lord_by_hero.get(id, id))
	return (_last_seen.get(lord_id, {}) as Dictionary).duplicate(true)


func settlement_report(id: String) -> Dictionary:
	return (_settlement_intel.get(id, {}) as Dictionary).duplicate(true)


func to_dict() -> Dictionary:
	return {"last_seen": _last_seen.duplicate(true), "settlement_intel": _settlement_intel.duplicate(true),
		"met_heroes": _met_heroes.keys()}


func load_from_dict(world: CampaignWorld, raw: Variant, settings: Dictionary) -> void:
	reset(settings)
	var current_lords: Dictionary[String, bool] = {}
	for lord in world.lords:
		current_lords[lord.id] = true
		_index_lord(lord)
	if not raw is Dictionary:
		return
	var saved: Dictionary = raw as Dictionary
	var sightings: Variant = saved.get("last_seen")
	if sightings is Dictionary:
		for key: Variant in sightings:
			if not key is String or not sightings[key] is Dictionary:
				continue
			var id: String = String(_lord_by_hero.get(key, key))
			if not current_lords.has(id):
				continue
			var item: Dictionary = sightings[key] as Dictionary
			var row: Dictionary = _restore_observation(world, item)
			var pos: Variant = item.get("pos")
			if row.is_empty() or not (pos is Array and pos.size() == 2 and _is_number(pos[0]) and _is_number(pos[1])):
				continue
			var site: String = String(item.get("settlement_near", ""))
			row["pos"] = [float(pos[0]), float(pos[1])]
			row["settlement_near"] = site if world.get_settlement(site) != null else ""
			_last_seen[id] = row
	var reports: Variant = saved.get("settlement_intel")
	if reports is Dictionary:
		for key: Variant in reports:
			if not key is String or not reports[key] is Dictionary:
				continue
			var site: CampaignSettlement = world.get_settlement(String(key))
			if site == null or site.kind == "village":
				continue
			var item: Dictionary = reports[key] as Dictionary
			var faction: String = String(item.get("faction_at_visit", ""))
			var row: Dictionary = _restore_observation(world, item)
			if row.is_empty() or world.registry.get_faction(faction).is_empty():
				continue
			row["faction_at_visit"] = faction
			_settlement_intel[String(key)] = row
	var meetings: Variant = saved.get("met_heroes")
	if meetings is Array:
		var actors: Dictionary[String, bool] = _known_heroes(world)
		for id: Variant in meetings:
			if id is String and actors.has(id):
				_met_heroes[String(id)] = true


func _index_lord(lord: CampaignParty) -> void:
	var hero: CampaignHero = lord.get_primary_lord_hero()
	if hero != null:
		_hero_by_lord[lord.id] = hero.id
		_lord_by_hero[hero.id] = lord.id


func _known_heroes(world: CampaignWorld) -> Dictionary[String, bool]:
	var ids: Dictionary[String, bool] = {}
	for group: String in ["kingdom_lords", "tavern_companions", "neutral_dignitaries", "bandit_bosses"]:
		for spec: Dictionary in world.hero_data.get(group, []):
			var id: String = String(spec.get("id", ""))
			if not id.is_empty():
				ids[id] = true
	for lord in world.lords:
		ids[lord.id] = true
		for hero in lord.heroes:
			ids[hero.id] = true
	if world.player != null:
		for hero in world.player.heroes:
			ids[hero.id] = true
	for site in world.settlements:
		if not site.notable.is_empty():
			ids["notable_" + site.id] = true
	return ids


func _restore_observation(world: CampaignWorld, row: Dictionary) -> Dictionary:
	var day: Variant = row.get("day")
	var hour: Variant = row.get("hour")
	var count: Variant = row.get("count")
	if not (_is_number(day) and _is_number(hour) and _is_number(count)):
		return {}
	if int(day) < 1 or int(day) > world.get_current_day() or float(hour) < 0.0 or float(hour) >= 24.0 or int(count) < 0:
		return {}
	return {"day": int(day), "hour": float(hour), "count": int(count)}


func _is_number(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value))
