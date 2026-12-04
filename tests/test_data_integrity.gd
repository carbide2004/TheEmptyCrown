extends SceneTree

const FACTIONS_PATH: String = "res://data/factions.json"
const FORMATIONS_PATH: String = "res://data/formations.json"
const UNITS_PATH: String = "res://data/units.json"
const CAMPAIGN_PATH: String = "res://data/campaign_world.json"

const REQUIRED_FACTIONS: Array[String] = [
	"aurelia",
	"greystone",
	"valgard",
	"frostmarch",
	"ashland",
	"solari",
]

const REQUIRED_FORMATIONS: Array[String] = [
	"line",
	"shield_wall",
	"loose",
	"wedge",
]

const VALID_ROLES: Array[String] = [
	"levy",
	"shield_infantry",
	"pikeman",
	"crossbowman",
	"archer",
	"heavy_cavalry",
	"horse_archer",
]

const RANGED_ROLES: Array[String] = [
	"crossbowman",
	"archer",
	"horse_archer",
]

const MOUNTED_ROLES: Array[String] = [
	"heavy_cavalry",
	"horse_archer",
]

const FACTION_REQUIRED_KEYS: Array[String] = [
	"id",
	"name_zh",
	"name_en",
	"primary_color",
	"secondary_color",
	"archetype",
	"description_zh",
]

const FORMATION_REQUIRED_KEYS: Array[String] = [
	"id",
	"name_zh",
	"spacing_x",
	"spacing_z",
	"default_columns",
	"defense_mult",
	"move_speed_mult",
	"charge_resist_mult",
	"ranged_vuln_mult",
	"charge_damage_mult",
	"shape",
]

const UNIT_REQUIRED_KEYS: Array[String] = [
	"id",
	"name_zh",
	"name_en",
	"faction",
	"tier",
	"role",
	"mounted",
	"upgrade_to",
	"wage",
	"hp",
	"armor",
	"move_speed",
	"attack_damage",
	"attack_cooldown",
	"attack_range",
	"shield_block_front",
	"anti_cavalry_mult",
	"charge_bonus",
	"mass",
	"morale_base",
	"ammo",
	"projectile_speed",
	"ranged_accuracy",
	"armor_pierce",
	"default_squad_size",
	"sprite_path",
	"sprite_world_height",
]

const MVP_UNIT_SPECS: Dictionary = {
	"aurelia_levy": {
		"sprite_path": "res://assets/sprites/units/aurelia_levy.png",
		"sprite_world_height": 1.95,
		"mounted": false,
	},
	"aurelia_sergeant": {
		"sprite_path": "res://assets/sprites/units/aurelia_sergeant.png",
		"sprite_world_height": 2.10,
		"mounted": false,
	},
	"aurelia_crossbowman": {
		"sprite_path": "res://assets/sprites/units/aurelia_crossbowman.png",
		"sprite_world_height": 2.05,
		"mounted": false,
	},
	"aurelia_knight": {
		"sprite_path": "res://assets/sprites/units/aurelia_knight.png",
		"sprite_world_height": 2.95,
		"mounted": true,
	},
	"greystone_sergeant": {
		"sprite_path": "res://assets/sprites/units/greystone_sergeant.png",
		"sprite_world_height": 2.15,
		"mounted": false,
	},
	"greystone_pikeman": {
		"sprite_path": "res://assets/sprites/units/greystone_pikeman.png",
		"sprite_world_height": 2.15,
		"mounted": false,
	},
	"greystone_sharpshooter": {
		"sprite_path": "res://assets/sprites/units/greystone_sharpshooter.png",
		"sprite_world_height": 2.10,
		"mounted": false,
	},
}

var _errors: Array[String] = []


func _init() -> void:
	print("=== Calardia Data Integrity Test ===")
	var factions_root: Dictionary = _load_json_dict(FACTIONS_PATH)
	var formations_root: Dictionary = _load_json_dict(FORMATIONS_PATH)
	var units_root: Dictionary = _load_json_dict(UNITS_PATH)

	var factions: Dictionary = _extract_subdict(factions_root, "factions", FACTIONS_PATH)
	var formations: Dictionary = _extract_subdict(formations_root, "formations", FORMATIONS_PATH)
	var units: Dictionary = _extract_subdict(units_root, "units", UNITS_PATH)

	if not factions.is_empty():
		_validate_factions(factions)
	if not formations.is_empty():
		_validate_formations(formations)
	if not units.is_empty():
		_validate_units(units, factions)
	var campaign: Dictionary = _load_json_dict(CAMPAIGN_PATH)
	var rules: Dictionary = _extract_subdict(campaign, "rules", CAMPAIGN_PATH)
	_validate_garrison(_extract_subdict(rules, "garrison", CAMPAIGN_PATH), units)
	_validate_siege(_extract_subdict(rules, "siege", CAMPAIGN_PATH))
	_validate_conquest(_extract_subdict(rules, "conquest", CAMPAIGN_PATH), campaign.get("settlements", []) as Array)
	_validate_war_ai(_extract_subdict(rules, "war_ai", CAMPAIGN_PATH))
	_validate_battle_templates()
	var raids: Dictionary = _extract_subdict(rules, "village_raids", CAMPAIGN_PATH)
	for key: String in ["min_war_days", "kingdom_cooldown_days", "search_radius", "max_march_hours", "raid_hours", "defense_radius", "min_raiders"]:
		if float(raids.get(key, 0.0)) <= 0.0:
			_add_error("rules.village_raids.%s must be positive." % key)
	_validate_campaign_endings()
	_validate_lord_dialogue()
	_validate_army(_extract_subdict(rules, "army", CAMPAIGN_PATH))
	_validate_fief_economy(rules, units)
	var registry: DataRegistry = DataRegistry.new()
	var encyclopedia: CampaignEncyclopedia = CampaignEncyclopedia.new()
	if not registry.load_all() or not encyclopedia.configure(registry):
		_add_error("Invalid encyclopedia content: %s" % str(encyclopedia.get_diagnostics()))

	if _errors.is_empty():
		_print_troop_tree_summary(factions, units)
		print("\n[PASS] All data integrity checks succeeded (%d factions, %d formations, %d units)." % [
			factions.size(),
			formations.size(),
			units.size(),
		])
		quit(0)
	else:
		printerr("\n[FAIL] %d data integrity error(s) found:" % _errors.size())
		for err: String in _errors:
			printerr("  - %s" % err)
		quit(1)


func _add_error(msg: String) -> void:
	_errors.append(msg)


func _load_json_dict(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		_add_error("Missing JSON file: %s" % path)
		return {}
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		_add_error("Failed to open JSON file: %s" % path)
		return {}
	var raw_text: String = file.get_as_text()
	file.close()

	var json: JSON = JSON.new()
	var parse_err: Error = json.parse(raw_text)
	if parse_err != OK:
		_add_error("JSON parse error in %s (line %d): %s" % [path, json.get_error_line(), json.get_error_message()])
		return {}
	if typeof(json.data) != TYPE_DICTIONARY:
		_add_error("Root JSON element in %s must be a Dictionary." % path)
		return {}
	return json.data as Dictionary


func _extract_subdict(root: Dictionary, key: String, source_path: String) -> Dictionary:
	if root.is_empty():
		return {}
	if not root.has(key):
		_add_error("Missing root key '%s' in %s" % [key, source_path])
		return {}
	if typeof(root[key]) != TYPE_DICTIONARY:
		_add_error("Root key '%s' in %s must map to a Dictionary." % [key, source_path])
		return {}
	return root[key] as Dictionary


func _is_number(value: Variant) -> bool:
	var t: int = typeof(value)
	return t == TYPE_INT or t == TYPE_FLOAT


func _is_whole_int(value: Variant) -> bool:
	var t: int = typeof(value)
	if t == TYPE_INT:
		return true
	if t == TYPE_FLOAT:
		var f: float = float(value)
		return is_equal_approx(f, roundf(f))
	return false


func _validate_battle_templates() -> void:
	var path: String = SiegeLayout.TEMPLATES_PATH
	var templates: Dictionary = _load_json_dict(path)
	for standard_id: String in [SiegeLayout.STONE_STANDARD, SiegeLayout.TIMBER_STANDARD, "village_farm", "village_forest_edge"]:
		if not templates.has(standard_id):
			_add_error("Missing standard battle template: %s" % standard_id)
	for template_id: String in templates:
		var template: Dictionary = _extract_subdict(templates, template_id, path).duplicate()
		if template.has("extends"):
			var parent: Dictionary = _extract_subdict(templates, String(template["extends"]), path).duplicate()
			parent.merge(template, true)
			template = parent
		if template.get("battle_mode", "") == "village":
			_validate_village_template(template, template_id)
			continue
		if String(template.get("battle_mode", "")) != "siege" or (template.get("settlement_kinds", []) as Array).is_empty():
			_add_error("Battle template %s must specify siege mode and settlement kinds." % template_id)
		var walls: Dictionary = _extract_subdict(template, "walls", path)
		if float(walls.get("front_z", 0.0)) <= float(walls.get("back_z", 0.0)) or float(walls.get("top_y", 0.0)) <= float(walls.get("courtyard_y", 0.0)):
			_add_error("Invalid wall bounds in %s." % template_id)
		var gate: Dictionary = _extract_subdict(template, "gate", path)
		if float(gate.get("half_width", 0.0)) <= 0.0:
			_add_error("Invalid gate width in %s." % template_id)
		var ladders: Array = template.get("ladders", []) as Array
		var access: Dictionary = _extract_subdict(template, "ladder_access", path)
		if ladders.is_empty() or float(access.get("half_width", 0.0)) <= 0.0 or float(access.get("hp", 0.0)) <= 0.0:
			_add_error("Missing ladder slots or invalid ladder access in %s." % template_id)
		for ladder: Dictionary in ladders:
			var x: float = float(ladder.get("x", 0.0))
			if absf(x - float(gate.get("x", 0.0))) <= float(gate.get("half_width", 0.0)) or absf(x) >= float(walls.get("half_width", 0.0)):
				_add_error("Ladder slot %s in %s must land on a rampart." % [x, template_id])
		var stairs: Array = template.get("inner_stairs", []) as Array
		if stairs.size() != 2:
			_add_error("Battle template %s needs an inner stair for each wing." % template_id)
		var objectives: Array = template.get("objectives", []) as Array
		if objectives.is_empty():
			_add_error("Missing capture objective in %s." % template_id)
		var wall_count: int = 0
		var capture_count: int = 0
		for objective: Dictionary in objectives:
			if objective.get("kind", "") == "capture":
				capture_count += 1
			elif objective.get("kind", "") == "wall":
				wall_count += 1
			for field: String in ["radius", "hold_seconds", "decay_seconds"]:
				if float(objective.get(field, 0.0)) <= 0.0:
					_add_error("Invalid objective %s in %s." % [field, template_id])
		if capture_count != 1 or int(template.get("max_defenders", 0)) <= 0:
			_add_error("Template %s needs a single final objective and a positive defender cap." % template_id)
		if (template.get("settlement_kinds", []) as Array).has("town"):
			if wall_count < 2 or ladders.size() < 6 or not bool(gate.get("breachable", false)):
				_add_error("Town %s needs two wall sections, six ladders, and a breachable gate." % template_id)
			for field: String in ["hp", "attack_radius", "damage_per_infantry_second"]:
				if float(gate.get(field, 0.0)) <= 0.0:
					_add_error("Invalid town gate field %s in %s." % [field, template_id])
		var deploy: Dictionary = _extract_subdict(template, "deploy", path)
		for side: String in ["attacker", "defender"]:
			var side_slots: Dictionary = _extract_subdict(deploy, side, path)
			for role: String in ["melee", "ranged", "mounted", "demo"]:
				var slots: Array = side_slots.get(role, []) as Array
				if slots.is_empty():
					_add_error("Missing %s %s deployment slots in %s." % [side, role, template_id])
				for pos: Array in slots:
					if pos.size() != 2 or not _is_number(pos[0]) or not _is_number(pos[1]):
						_add_error("Invalid %s %s deployment position in %s." % [side, role, template_id])
	if not _errors.is_empty():
		return
	var template: Dictionary = (templates[SiegeLayout.STONE_STANDARD] as Dictionary).duplicate()
	template["ladders"] = [{"x": 17.0, "name_zh": "东云梯"}]
	var layout: SiegeLayout = SiegeLayout.from_template(template)
	var engines: Array[SiegeEngineSim] = layout.create_default_engines()
	engines[0].raised_progress = 1.0
	layout.sync_engine_access(engines)
	if engines.size() != 1 or layout.get_raised_ladder_index(true) != -1 or layout.get_raised_ladder_index(false) != 0:
		_add_error("An east-only ladder template must expose exactly one live east access slot.")
	engines[0].raised_progress = 0.0
	layout.sync_engine_access(engines)
	if layout.is_any_ladder_raised() or layout.get_raised_ladder_index(false) >= 0:
		_add_error("Lowering a ladder must close its template access slot.")


func _validate_village_template(template: Dictionary, template_id: String) -> void:
	var kinds: Array = template.get("settlement_kinds", []) as Array
	var objectives: Array = template.get("objectives", []) as Array
	if kinds != ["village"] or objectives.size() != 1 or objectives[0].get("kind", "") != "capture":
		_add_error("Village %s needs a single capture objective and village kind." % template_id)
		return
	var objective: Dictionary = objectives[0] as Dictionary
	for field: String in ["radius", "hold_seconds", "decay_seconds"]:
		if float(objective.get(field, 0)) <= 0.0:
			_add_error("Invalid village %s objective %s." % [template_id, field])
	var deploy: Dictionary = _extract_subdict(template, "deploy", SiegeLayout.TEMPLATES_PATH)
	for side: String in ["attacker", "defender"]:
		var slots: Array = deploy.get(side, []) as Array
		if slots.is_empty():
			_add_error("Village %s needs %s deployment slots." % [template_id, side])
		for point: Array in slots:
			if point.size() != 2:
				_add_error("Village %s has a non-planar deployment coordinate." % template_id)
	for key: String in ["houses", "barricades"]:
		var rows: Array = template.get(key, []) as Array
		if rows.is_empty():
			_add_error("Village %s needs %s." % [template_id, key])
		for row: Dictionary in rows:
			var rect: Array = row.get("rect", []) as Array
			if rect.size() != 4 or float(rect[2]) <= 0.0 or float(rect[3]) <= 0.0 or float(row.get("height" if key == "houses" else "hp", 0.0)) <= 0.0:
				_add_error("Village %s has invalid %s dimensions or durability." % [template_id, key])
	if not (0.0 < float(template.get("mounted_speed_mult", 0.0)) and float(template["mounted_speed_mult"]) < 1.0):
		_add_error("Village %s must slow mounted troops in its streets." % template_id)


func _validate_garrison(garrison: Dictionary, units: Dictionary) -> void:
	if garrison.is_empty():
		_add_error("Missing rules.garrison in campaign_world.json.")
		return
	var initial: Dictionary = _extract_subdict(garrison, "initial", CAMPAIGN_PATH)
	var caps: Dictionary = _extract_subdict(garrison, "cap", CAMPAIGN_PATH)
	var regen: Dictionary = _extract_subdict(garrison, "daily_regen", CAMPAIGN_PATH)
	for kind: String in ["town", "castle"]:
		var size_range: Variant = initial.get(kind)
		var cap: Variant = caps.get(kind)
		var daily: Variant = regen.get(kind)
		if not _is_whole_int(cap) or int(cap) <= 0:
			_add_error("Garrison cap.%s must be a positive integer." % kind)
		elif not (size_range is Array and size_range.size() == 2
				and _is_whole_int(size_range[0]) and _is_whole_int(size_range[1])
				and 0 < int(size_range[0]) and int(size_range[0]) <= int(size_range[1])
				and int(size_range[1]) <= int(cap)):
			_add_error("Garrison initial.%s must be a positive min–max range within the cap." % kind)
		if not _is_whole_int(daily) or int(daily) < 0:
			_add_error("Garrison daily_regen.%s must be a nonnegative integer." % kind)
	for key: String in ["regen_cap_ratio", "wage_mult", "daily_heal_ratio"]:
		var value: Variant = garrison.get(key)
		if not _is_number(value) or float(value) <= 0.0 or float(value) > 1.0:
			_add_error("Garrison %s must be in (0, 1]." % key)
	var weights: Dictionary = _extract_subdict(garrison, "tier_weights", CAMPAIGN_PATH)
	var total_weight: float = 0.0
	for tier: String in ["1", "2", "3", "4"]:
		var weight: Variant = weights.get(tier)
		if not _is_number(weight) or float(weight) <= 0.0 or float(weight) > 1.0:
			_add_error("Garrison tier_weights.%s must be in (0, 1]." % tier)
		else:
			total_weight += float(weight)
	if not is_equal_approx(total_weight, 1.0):
		_add_error("Garrison tier weights must add up to 1.")
	var scout_min: Variant = garrison.get("intel_scouting_min")
	if not _is_whole_int(scout_min) or int(scout_min) <= 0:
		_add_error("Garrison intel_scouting_min must be a positive skill threshold.")
	var intel: Variant = garrison.get("intel_tier_ratios")
	if not (intel is Array and intel.size() == 2 and _is_number(intel[0]) and _is_number(intel[1])
			and 0.0 < float(intel[0]) and float(intel[0]) < float(intel[1]) and float(intel[1]) < 1.0):
		_add_error("Garrison intel_tier_ratios must be two increasing fractions in (0, 1).")
	var rosters: Dictionary = _extract_subdict(garrison, "roster_factions", CAMPAIGN_PATH)
	for sid: String in rosters:
		var found: bool = false
		for unit: Dictionary in units.values():
			if unit.get("faction") == rosters[sid] and weights.has(str(int(unit["tier"]))):
				found = true
				break
		if not found:
			_add_error("Garrison roster override '%s' must have troops in a configured tier." % sid)


func _validate_siege(siege: Dictionary) -> void:
	if siege.is_empty():
		_add_error("Missing rules.siege in campaign_world.json.")
		return
	for key: String in ["camp_radius", "prep_speed_per_100_troops", "auto_resolve_defender_mult"]:
		var value: Variant = siege.get(key)
		if not _is_number(value) or float(value) <= 0.0:
			_add_error("Siege %s must be positive." % key)
	for key: String in ["defender_attrition_per_day", "failed_assault_prep_ratio"]:
		var value: Variant = siege.get(key)
		if not _is_number(value) or float(value) < 0.0 or float(value) >= 1.0:
			_add_error("Siege %s must be a fraction in [0, 1)." % key)
	for key: String in ["min_attackers", "max_assault_defenders"]:
		var value: Variant = siege.get(key)
		if not _is_whole_int(value) or int(value) <= 0:
			_add_error("Siege %s must be a positive integer." % key)
	var prep_hours: Dictionary = _extract_subdict(siege, "prep_hours", CAMPAIGN_PATH)
	for kind: String in ["town", "castle"]:
		var hours: Variant = prep_hours.get(kind)
		if not _is_number(hours) or float(hours) <= 0.0:
			_add_error("Siege prep_hours.%s must be positive." % kind)
	var bonus: Dictionary = _extract_subdict(siege, "assault_defender_bonus", CAMPAIGN_PATH)
	var morale: Variant = bonus.get("morale")
	if not _is_number(morale) or float(morale) < 0.0:
		_add_error("Siege defender morale bonus must be nonnegative.")



func _validate_fief_economy(rules: Dictionary, units: Dictionary) -> void:
	var path: String = CampaignFiefEconomy.DATA_PATH
	var raw: Dictionary = _load_json_dict(path)
	var buildings: Dictionary = _extract_subdict(raw, "buildings", path)
	var workshops: Dictionary = _extract_subdict(raw, "workshops", path)
	var economy: Dictionary = _extract_subdict(rules, "fief_economy", CAMPAIGN_PATH)
	var max_prosperity: Variant = economy.get("prosperity_cap")
	var reserve: Variant = economy.get("workshop_reserve_ratio")
	if not _is_number(max_prosperity) or float(max_prosperity) < 1.0 or not _is_number(reserve) or float(reserve) <= 0.0 or float(reserve) >= 1.0:
		_add_error("Invalid prosperity cap or workshop stock reserve.")
	var caravan: Dictionary = _extract_subdict(economy, "caravan", CAMPAIGN_PATH)
	for key: String in ["cost", "working_capital", "limit", "guards", "pack_animals", "guard_hire_cost", "guard_cash_reserve"]:
		if not _is_whole_int(caravan.get(key)) or int(caravan[key]) < 1:
			_add_error("rules.fief_economy.caravan.%s must be a positive integer." % key)
	if int(caravan.get("cost", 0)) <= int(caravan.get("working_capital", 0)) or int(caravan.get("working_capital", 0)) <= int(caravan.get("guard_cash_reserve", 0)):
		_add_error("Caravan cost must cover working capital, which must exceed the guard hiring reserve.")
	if int(caravan.get("guards", 0)) < 10 or int(caravan.get("pack_animals", 0)) < 2:
		_add_error("Caravan crew and animals must meet the minimums of the shared factory.")
	var pool: Variant = caravan.get("guard_pool")
	if not pool is Array or pool.is_empty():
		_add_error("Player caravan needs a nonempty guard pool.")
	else:
		for guard: Variant in pool:
			if not guard is Dictionary or not units.has(guard.get("unit_id")) or not _is_whole_int(guard.get("weight")) or int(guard["weight"]) < 1:
				_add_error("Invalid player caravan guard entry.")
	var all_kinds: Array[String] = ["town", "castle", "village"]
	for id: String in ["mill", "market", "barracks", "walls", "granary"]:
		if not buildings.has(id):
			_add_error("Missing fief building %s." % id)
	for id: String in buildings:
		if not buildings[id] is Dictionary:
			_add_error("Invalid building %s." % id)
			continue
		var spec: Dictionary = buildings[id]
		var kinds: Variant = spec.get("kinds")
		var effects: Variant = spec.get("effects")
		if not _is_whole_int(spec.get("cost")) or int(spec["cost"]) < 1 or not _is_whole_int(spec.get("days")) or int(spec["days"]) < 1 or String(spec.get("name_zh", "")).is_empty():
			_add_error("Invalid name, cost or duration for building %s." % id)
		if not kinds is Array or kinds.is_empty() or not kinds.all(func(kind: Variant) -> bool: return all_kinds.has(kind)):
			_add_error("Invalid settlement kinds for building %s." % id)
		if not effects is Dictionary or effects.is_empty():
			_add_error("Missing effects for building %s." % id)
			continue
		for key: String in effects:
			var value: Variant = effects[key]
			var valid: bool = _is_whole_int(value) and float(value) > 0.0 if key == "garrison_cap" else (
				key in ["prosperity_growth", "tax_mult", "siege_prep_hours_mult", "siege_defender_mult"] and _is_number(value) and float(value) > 0.0 and float(value) <= 1.0)
			if not valid:
				_add_error("Invalid effect %s in building %s." % [key, id])
			if key in ["garrison_cap", "siege_prep_hours_mult", "siege_defender_mult"] and kinds is Array and kinds.has("village"):
				_add_error("Building %s applies a fortification effect to a village." % id)
	var catalog: ItemCatalog = ItemCatalog.new()
	if not catalog.load_from_file() or workshops.is_empty():
		_add_error("No valid item catalog or workshops.")
		return
	for id: String in workshops:
		if not workshops[id] is Dictionary:
			_add_error("Invalid workshop %s." % id)
			continue
		var spec: Dictionary = workshops[id]
		var input: String = String(spec.get("input", ""))
		var output: String = String(spec.get("output", ""))
		if input == output or not catalog.has_item(input) or not catalog.has_item(output) or String(spec.get("name_zh", "")).is_empty():
			_add_error("Invalid workshop recipe %s." % id)
		for key: String in ["cost", "batch_units"]:
			if not _is_whole_int(spec.get(key)) or int(spec[key]) <= 0:
				_add_error("Invalid %s for workshop %s." % [key, id])



func _validate_conquest(conquest: Dictionary, settlements: Array) -> void:
	for key: String in ["prosperity_loss_on_capture", "garrison_left_ratio"]:
		var value: Variant = conquest.get(key)
		if not _is_number(value) or float(value) <= 0.0 or float(value) >= 1.0:
			_add_error("Conquest %s must be in (0, 1)." % key)
	var penalty: Variant = conquest.get("relation_penalty_capture")
	if not _is_whole_int(penalty) or int(penalty) >= 0 or int(penalty) < -100:
		_add_error("Conquest relation_penalty_capture must be a negative relation adjustment.")
	if conquest.get("owner_pick") != "attacker_lord_or_king":
		_add_error("Conquest must allocate captured forts to the attacker or ruler.")
	var scores: Dictionary = _extract_subdict(conquest, "war_score_capture", CAMPAIGN_PATH)
	for kind: String in ["town", "castle"]:
		var score: Variant = scores.get(kind)
		if not _is_whole_int(score) or int(score) <= 0:
			_add_error("Conquest war_score_capture.%s must be a positive integer." % kind)
	var forts: Dictionary = {}
	var bindings: Dictionary = {}
	for site: Dictionary in settlements:
		if site["kind"] in ["town", "castle"]:
			forts[site["id"]] = site
	for site: Dictionary in settlements:
		if site["kind"] != "village":
			continue
		var fort_id: String = String(site.get("bound_to", ""))
		var fort: Dictionary = forts.get(fort_id, {}) as Dictionary
		if fort.is_empty() or fort["faction_id"] != site["faction_id"]:
			_add_error("Village %s must be bound to a fort of its own faction." % site["id"])
			continue
		bindings[fort_id] = int(bindings.get(fort_id, 0)) + 1
		if int(bindings[fort_id]) > (3 if fort["kind"] == "town" else 2):
			_add_error("Fort %s has too many bound villages." % fort_id)


func _validate_war_ai(cfg: Dictionary) -> void:
	for key: String in ["siege_strength_ratio", "town_value_mult", "siege_search_radius", "relief_radius", "march_timeout_hours"]:
		var value: Variant = cfg.get(key)
		if not _is_number(value) or float(value) <= 0.0:
			_add_error("War AI %s must be positive." % key)
	for key: String in ["capital_score_mult", "relief_min_strength_ratio"]:
		var value: Variant = cfg.get(key)
		if not _is_number(value) or float(value) <= 0.0 or float(value) > 1.0:
			_add_error("War AI %s must be in (0, 1]." % key)
	for key: String in ["max_concurrent_sieges_per_kingdom", "min_war_days", "recapture_cooldown_days", "failed_siege_retry_days"]:
		var value: Variant = cfg.get(key)
		if not _is_whole_int(value) or int(value) <= 0:
			_add_error("War AI %s must be a positive integer." % key)


func _validate_army(army: Dictionary) -> void:
	var size: Array = army.get("ai_lords", []) as Array
	if size.size() != 2 or int(size[0]) < 3 or int(size[1]) > 5 or int(size[0]) > int(size[1]):
		_errors.append("Campaign army.ai_lords must describe a range within [3, 5].")
	if String(army.get("min_rank", "")) not in ["vassal", "king"]:
		_errors.append("Campaign army.min_rank must be vassal or king.")
	for key: String in ["min_renown", "weekly_influence", "influence_per_merit", "siege_victory_merit", "daily_upkeep_per_lord", "player_max_lords", "summon_base_cost", "summon_max_distance", "invite_cooldown_days", "follow_distance", "follow_speed_mult", "max_troops_per_squad", "defeat_disengage_hours"]:
		if float(army.get(key, 0.0)) <= 0.0:
			_errors.append("Campaign army.%s must be positive." % key)
	for key: String in ["summon_base_chance", "summon_relation_factor", "summon_distance_penalty", "summon_cost_per_distance"]:
		if float(army.get(key, -1.0)) < 0.0 or float(army.get(key, 2.0)) > 1.0:
			_errors.append("Campaign army.%s must be in [0, 1]." % key)


func _validate_lord_dialogue() -> void:
	var heroes: Dictionary = _load_json_dict("res://data/heroes.json")
	var traits: Array[String] = ["honor", "valor", "greed", "mercy"]
	for lord: Dictionary in (heroes.get("kingdom_lords", []) as Array):
		var persona: Dictionary = lord.get("personality", {}) as Dictionary
		for trait_id in traits:
			var score: Variant = persona.get(trait_id)
			if (not (score is float or score is int)) or float(score) < -2.0 or float(score) > 2.0 or float(score) != roundf(float(score)):
				_errors.append("Lord %s personality.%s must be an integer in [-2, 2]." % [lord["id"], trait_id])
	var dialogue: Dictionary = _load_json_dict("res://data/lord_dialogue.json")
	var rules: Dictionary = _extract_subdict(dialogue, "rules", "lord_dialogue.json")
	for key: String in ["gift_gold", "gift_cooldown_days", "battle_ally_win", "released", "quest_done", "challenge_power_ratio", "exchange_price_mult"]:
		if float(rules.get(key, 0.0)) <= 0.0:
			_errors.append("lord_dialogue rules.%s must be positive." % key)
	for section: String in ["labels", "greetings", "rumors", "orders", "responses", "reasons"]:
		_extract_subdict(dialogue, section, "lord_dialogue.json")


func _validate_campaign_endings() -> void:
	const PATH: String = "res://data/campaign_endings.json"
	var data: Dictionary = _load_json_dict(PATH)
	var diplomacy: Dictionary = _extract_subdict(_load_json_dict("res://data/diplomacy.json"), "diplomacy", "diplomacy.json")
	for key: String in ["royal_peace_base_tribute", "royal_truce_relation_margin"]:
		if not _is_whole_int(diplomacy.get(key)) or int(diplomacy[key]) <= 0:
			_add_error("Diplomacy %s must be a positive integer." % key)
	var founding: Dictionary = _extract_subdict(data, "founding", PATH)
	var color: String = String(founding.get("default_color", ""))
	if String(founding.get("default_name_zh", "")).is_empty() or not Color.html_is_valid(color):
		_add_error("The player kingdom requires a default name and color.")
	for key: String in ["name_max_length", "companion_retinue", "companion_ai_tier", "companion_patrol_radius"]:
		var value: Variant = founding.get(key)
		if not _is_number(value) or float(value) <= 0.0:
			_add_error("Campaign founding.%s must be positive." % key)
	var renown: Dictionary = _extract_subdict(data, "renown", PATH)
	for key: String in ["lord_per_level", "lord_battle_victory"]:
		var value: Variant = renown.get(key)
		if not _is_whole_int(value) or int(value) <= 0:
			_add_error("Campaign renown.%s must be a positive integer." % key)
	var endings: Dictionary = _extract_subdict(data, "endings", PATH)
	for eid: String in ["unify", "support", "council"]:
		var end: Dictionary = _extract_subdict(endings, eid, PATH)
		if String(end.get("title_zh", "")).is_empty() or String(end.get("description_zh", "")).is_empty():
			_add_error("Campaign ending %s requires a title and description." % eid)
		if eid != "council":
			var share: Variant = end.get("town_share")
			if not _is_number(share) or float(share) <= 0.0 or float(share) > 1.0:
				_add_error("Campaign ending %s town_share must be in (0, 1]." % eid)
		else:
			for key: String in ["friendly_realms", "min_relation", "fort_count"]:
				var value: Variant = end.get(key)
				if not _is_whole_int(value) or int(value) <= 0:
					_add_error("Council ending %s must be a positive integer." % key)


func _validate_factions(factions: Dictionary) -> void:
	for req_id: String in REQUIRED_FACTIONS:
		if not factions.has(req_id):
			_add_error("factions.json missing required faction '%s'." % req_id)

	for faction_key: Variant in factions.keys():
		var fid: String = str(faction_key)
		if typeof(factions[faction_key]) != TYPE_DICTIONARY:
			_add_error("Faction '%s' entry must be a Dictionary." % fid)
			continue
		var fdata: Dictionary = factions[faction_key] as Dictionary
		for req_key: String in FACTION_REQUIRED_KEYS:
			if not fdata.has(req_key):
				_add_error("Faction '%s' missing required field '%s'." % [fid, req_key])
			elif typeof(fdata[req_key]) != TYPE_STRING or str(fdata[req_key]).strip_edges().is_empty():
				_add_error("Faction '%s' field '%s' must be a non-empty String." % [fid, req_key])

		if fdata.has("id") and str(fdata["id"]) != fid:
			_add_error("Faction key '%s' does not match internal id '%s'." % [fid, str(fdata["id"])])
		if fdata.has("primary_color") and not Color.html_is_valid(str(fdata["primary_color"])):
			_add_error("Faction '%s' has invalid primary_color '%s'." % [fid, str(fdata["primary_color"])])
		if fdata.has("secondary_color") and not Color.html_is_valid(str(fdata["secondary_color"])):
			_add_error("Faction '%s' has invalid secondary_color '%s'." % [fid, str(fdata["secondary_color"])])


func _validate_formations(formations: Dictionary) -> void:
	for req_id: String in REQUIRED_FORMATIONS:
		if not formations.has(req_id):
			_add_error("formations.json missing required formation '%s'." % req_id)

	for form_key: Variant in formations.keys():
		var fid: String = str(form_key)
		if typeof(formations[form_key]) != TYPE_DICTIONARY:
			_add_error("Formation '%s' entry must be a Dictionary." % fid)
			continue
		var fdata: Dictionary = formations[form_key] as Dictionary
		for req_key: String in FORMATION_REQUIRED_KEYS:
			if not fdata.has(req_key):
				_add_error("Formation '%s' missing required field '%s'." % [fid, req_key])

		if fdata.has("id") and str(fdata["id"]) != fid:
			_add_error("Formation key '%s' does not match internal id '%s'." % [fid, str(fdata["id"])])
		if fdata.has("name_zh") and (typeof(fdata["name_zh"]) != TYPE_STRING or str(fdata["name_zh"]).is_empty()):
			_add_error("Formation '%s' field 'name_zh' must be a non-empty String." % fid)

		var shape_val: String = str(fdata.get("shape", ""))
		if shape_val != "rect" and shape_val != "wedge":
			_add_error("Formation '%s' has invalid shape '%s' (expected 'rect' or 'wedge')." % [fid, shape_val])

		var positive_floats: Array[String] = [
			"spacing_x",
			"spacing_z",
			"defense_mult",
			"move_speed_mult",
			"charge_resist_mult",
			"ranged_vuln_mult",
			"charge_damage_mult",
		]
		for num_key: String in positive_floats:
			if fdata.has(num_key):
				if not _is_number(fdata[num_key]) or float(fdata[num_key]) <= 0.0:
					_add_error("Formation '%s' field '%s' must be a positive number." % [fid, num_key])

		if fdata.has("default_columns"):
			if not _is_whole_int(fdata["default_columns"]) or int(fdata["default_columns"]) < 1:
				_add_error("Formation '%s' field 'default_columns' must be an integer >= 1." % fid)


func _validate_units(units: Dictionary, factions: Dictionary) -> void:
	if units.size() < 30:
		_add_error("units.json has only %d units; expected at least 30 across 6 factions." % units.size())

	# Check required MVP unit IDs and exact sprite specs
	for mvp_id: Variant in MVP_UNIT_SPECS.keys():
		var uid: String = str(mvp_id)
		if not units.has(uid):
			_add_error("units.json missing required MVP unit '%s'." % uid)
			continue
		var udata: Dictionary = units[uid] as Dictionary
		var spec: Dictionary = MVP_UNIT_SPECS[uid] as Dictionary
		if str(udata.get("sprite_path", "")) != str(spec["sprite_path"]):
			_add_error("MVP unit '%s' sprite_path mismatch: got '%s', expected '%s'." % [
				uid,
				str(udata.get("sprite_path", "")),
				str(spec["sprite_path"]),
			])
		var expected_height: float = float(spec["sprite_world_height"])
		if not is_equal_approx(float(udata.get("sprite_world_height", 0.0)), expected_height):
			_add_error("MVP unit '%s' sprite_world_height mismatch: got %.2f, expected %.2f." % [
				uid,
				float(udata.get("sprite_world_height", 0.0)),
				expected_height,
			])
		if bool(udata.get("mounted", false)) != bool(spec["mounted"]):
			_add_error("MVP unit '%s' mounted mismatch: expected %s." % [uid, str(spec["mounted"])])

	var incoming_counts: Dictionary = {}
	var faction_unit_counts: Dictionary = {}
	var faction_tier1_counts: Dictionary = {}
	var faction_tier5_counts: Dictionary = {}

	for unit_key: Variant in units.keys():
		var uid: String = str(unit_key)
		if typeof(units[unit_key]) != TYPE_DICTIONARY:
			_add_error("Unit '%s' entry must be a Dictionary." % uid)
			continue
		var u: Dictionary = units[unit_key] as Dictionary

		# Required keys check
		var missing_any: bool = false
		for req_key: String in UNIT_REQUIRED_KEYS:
			if not u.has(req_key):
				_add_error("Unit '%s' missing required field '%s'." % [uid, req_key])
				missing_any = true
		if missing_any:
			continue

		if str(u["id"]) != uid:
			_add_error("Unit key '%s' does not match internal id '%s'." % [uid, str(u["id"])])
		if typeof(u["name_zh"]) != TYPE_STRING or str(u["name_zh"]).strip_edges().is_empty():
			_add_error("Unit '%s' field 'name_zh' must be a non-empty String." % uid)
		if typeof(u["name_en"]) != TYPE_STRING or str(u["name_en"]).strip_edges().is_empty():
			_add_error("Unit '%s' field 'name_en' must be a non-empty String." % uid)

		var faction_id: String = str(u["faction"])
		if not factions.has(faction_id):
			_add_error("Unit '%s' references unknown faction '%s'." % [uid, faction_id])
		else:
			faction_unit_counts[faction_id] = int(faction_unit_counts.get(faction_id, 0)) + 1

		# Tier validation
		if not _is_whole_int(u["tier"]):
			_add_error("Unit '%s' field 'tier' must be an integer." % uid)
			continue
		var tier: int = int(u["tier"])
		if tier < 1 or tier > 5:
			_add_error("Unit '%s' tier %d out of range [1..5]." % [uid, tier])
		if tier == 1:
			faction_tier1_counts[faction_id] = int(faction_tier1_counts.get(faction_id, 0)) + 1
		if tier == 5:
			faction_tier5_counts[faction_id] = int(faction_tier5_counts.get(faction_id, 0)) + 1

		# Role & mounted validation
		var role: String = str(u["role"])
		if not VALID_ROLES.has(role):
			_add_error("Unit '%s' has invalid role '%s'." % [uid, role])
		if typeof(u["mounted"]) != TYPE_BOOL:
			_add_error("Unit '%s' field 'mounted' must be a bool." % uid)
		else:
			var is_mounted: bool = bool(u["mounted"])
			var should_be_mounted: bool = MOUNTED_ROLES.has(role)
			if is_mounted != should_be_mounted:
				_add_error("Unit '%s' role '%s' expects mounted=%s but got %s." % [
					uid,
					role,
					str(should_be_mounted),
					str(is_mounted),
				])

		# Upgrade path validation
		if typeof(u["upgrade_to"]) != TYPE_ARRAY:
			_add_error("Unit '%s' field 'upgrade_to' must be an Array." % uid)
		else:
			var upgrades: Array = u["upgrade_to"] as Array
			if tier == 5 and not upgrades.is_empty():
				_add_error("Tier 5 unit '%s' must have empty 'upgrade_to'." % uid)
			for target_var: Variant in upgrades:
				var target_id: String = str(target_var)
				if not units.has(target_id):
					_add_error("Unit '%s' upgrade target '%s' does not exist in units.json." % [uid, target_id])
					continue
				var target_u: Dictionary = units[target_id] as Dictionary
				var target_tier: int = int(target_u.get("tier", -1))
				if target_tier != tier + 1:
					_add_error("Unit '%s' (T%d) upgrades to '%s' (T%d); expected tier %d." % [
						uid,
						tier,
						target_id,
						target_tier,
						tier + 1,
					])
				if str(target_u.get("faction", "")) != faction_id:
					_add_error("Unit '%s' (%s) upgrades across faction to '%s' (%s)." % [
						uid,
						faction_id,
						target_id,
						str(target_u.get("faction", "")),
					])
				incoming_counts[target_id] = int(incoming_counts.get(target_id, 0)) + 1

		# Numeric range validation
		_validate_unit_numbers(uid, u, role)

		# Sprite path validation (format + on-disk existence)
		var sprite_path: String = str(u["sprite_path"])
		if not sprite_path.begins_with("res://assets/sprites/units/") or not sprite_path.ends_with(".png"):
			_add_error("Unit '%s' has invalid sprite_path '%s'." % [uid, sprite_path])
		elif not FileAccess.file_exists(sprite_path):
			_add_error("Unit '%s' sprite_path does not exist on disk: '%s'." % [uid, sprite_path])

		# Outlaws troop tree design rule: capped at Tier 4 (Mount & Blade 1 grey-track style)
		if faction_id == "outlaws" and tier > 4:
			_add_error("Outlaw unit '%s' has tier %d; outlaw troop tree must cap at Tier 4." % [uid, tier])

	# Verify every major faction has units from T1 to T5 and no orphaned non-root units
	for fid: String in REQUIRED_FACTIONS:
		if int(faction_unit_counts.get(fid, 0)) < 5:
			_add_error("Faction '%s' has fewer than 5 units." % fid)
		if int(faction_tier1_counts.get(fid, 0)) < 1:
			_add_error("Faction '%s' has no Tier 1 starting recruit unit." % fid)
		if int(faction_tier5_counts.get(fid, 0)) < 1:
			_add_error("Faction '%s' has no Tier 5 elite unit." % fid)

	for unit_key: Variant in units.keys():
		var uid: String = str(unit_key)
		var u: Dictionary = units[unit_key] as Dictionary
		var tier: int = int(u.get("tier", 0))
		var fid: String = str(u.get("faction", ""))
		var is_minor_root: bool = (not REQUIRED_FACTIONS.has(fid)) and bool(u.get("is_tree_root", false))
		if tier > 1 and int(incoming_counts.get(uid, 0)) == 0 and not is_minor_root:
			_add_error("Orphan unit '%s' (T%d): no lower-tier unit upgrades into it." % [uid, tier])


func _validate_unit_numbers(uid: String, u: Dictionary, role: String) -> void:
	if not _is_whole_int(u["wage"]) or int(u["wage"]) <= 0:
		_add_error("Unit '%s' wage must be an integer > 0." % uid)
	if not _is_number(u["hp"]) or float(u["hp"]) <= 0.0:
		_add_error("Unit '%s' hp must be > 0." % uid)
	if not _is_number(u["armor"]) or float(u["armor"]) < 0.0:
		_add_error("Unit '%s' armor must be >= 0." % uid)
	if not _is_number(u["move_speed"]) or float(u["move_speed"]) <= 0.0:
		_add_error("Unit '%s' move_speed must be > 0." % uid)
	if not _is_number(u["attack_damage"]) or float(u["attack_damage"]) <= 0.0:
		_add_error("Unit '%s' attack_damage must be > 0." % uid)
	if not _is_number(u["attack_cooldown"]) or float(u["attack_cooldown"]) <= 0.0:
		_add_error("Unit '%s' attack_cooldown must be > 0." % uid)
	if not _is_number(u["attack_range"]) or float(u["attack_range"]) <= 0.0:
		_add_error("Unit '%s' attack_range must be > 0." % uid)

	var shield_block: float = float(u["shield_block_front"])
	if not _is_number(u["shield_block_front"]) or shield_block < 0.0 or shield_block > 0.85:
		_add_error("Unit '%s' shield_block_front (%.2f) must be in [0.0, 0.85]." % [uid, shield_block])

	var anti_cav: float = float(u["anti_cavalry_mult"])
	if not _is_number(u["anti_cavalry_mult"]) or anti_cav < 1.0:
		_add_error("Unit '%s' anti_cavalry_mult (%.2f) must be >= 1.0." % [uid, anti_cav])

	if not _is_number(u["charge_bonus"]) or float(u["charge_bonus"]) < 0.0:
		_add_error("Unit '%s' charge_bonus must be >= 0." % uid)
	if not _is_number(u["mass"]) or float(u["mass"]) <= 0.0:
		_add_error("Unit '%s' mass must be > 0." % uid)

	var morale: float = float(u["morale_base"])
	if not _is_number(u["morale_base"]) or morale < 10.0 or morale > 100.0:
		_add_error("Unit '%s' morale_base (%.2f) must be in [10.0, 100.0]." % [uid, morale])

	var armor_pierce: float = float(u["armor_pierce"])
	if not _is_number(u["armor_pierce"]) or armor_pierce < 0.0 or armor_pierce > 0.75:
		_add_error("Unit '%s' armor_pierce (%.2f) must be in [0.0, 0.75]." % [uid, armor_pierce])

	if not _is_whole_int(u["default_squad_size"]) or int(u["default_squad_size"]) < 4:
		_add_error("Unit '%s' default_squad_size must be an integer >= 4." % uid)

	var world_h: float = float(u["sprite_world_height"])
	if not _is_number(u["sprite_world_height"]) or world_h < 1.2 or world_h > 4.0:
		_add_error("Unit '%s' sprite_world_height (%.2f) must be in [1.2, 4.0]." % [uid, world_h])

	# Ranged vs Melee invariants
	var ammo: int = int(u["ammo"])
	var proj_speed: float = float(u["projectile_speed"])
	var accuracy: float = float(u["ranged_accuracy"])
	var atk_range: float = float(u["attack_range"])

	if RANGED_ROLES.has(role):
		if not _is_whole_int(u["ammo"]) or ammo < 24 or ammo > 36:
			_add_error("Ranged unit '%s' ammo (%d) must be in [24, 36]." % [uid, ammo])
		if not _is_number(u["projectile_speed"]) or proj_speed < 32.0 or proj_speed > 44.0:
			_add_error("Ranged unit '%s' projectile_speed (%.1f) must be in [32.0, 44.0]." % [uid, proj_speed])
		if not _is_number(u["ranged_accuracy"]) or accuracy <= 0.0 or accuracy > 1.0:
			_add_error("Ranged unit '%s' ranged_accuracy (%.2f) must be in (0.0, 1.0]." % [uid, accuracy])
		if atk_range < 20.0:
			_add_error("Ranged unit '%s' attack_range (%.1f) must be >= 20.0." % [uid, atk_range])
	else:
		if not _is_whole_int(u["ammo"]) or ammo != 0:
			_add_error("Melee unit '%s' ammo (%d) must be 0." % [uid, ammo])
		if not _is_number(u["projectile_speed"]) or not is_equal_approx(proj_speed, 0.0):
			_add_error("Melee unit '%s' projectile_speed (%.1f) must be 0.0." % [uid, proj_speed])
		if not _is_number(u["ranged_accuracy"]) or not is_equal_approx(accuracy, 0.0):
			_add_error("Melee unit '%s' ranged_accuracy (%.2f) must be 0.0." % [uid, accuracy])
		if atk_range > 5.0:
			_add_error("Melee unit '%s' attack_range (%.1f) must be <= 5.0." % [uid, atk_range])


func _print_troop_tree_summary(factions: Dictionary, units: Dictionary) -> void:
	print("\n--- Calardia Faction Troop Trees ---")
	var print_order: Array[String] = []
	for fid: String in REQUIRED_FACTIONS:
		if factions.has(fid):
			print_order.append(fid)
	for fk: Variant in factions.keys():
		var s: String = str(fk)
		if not print_order.has(s):
			print_order.append(s)
	for fid: String in print_order:
		var fdata: Dictionary = factions[fid] as Dictionary
		var faction_units: Array[Dictionary] = []
		var root_ids: Array[String] = []
		for uid_var: Variant in units.keys():
			var u: Dictionary = units[uid_var] as Dictionary
			if str(u["faction"]) == fid:
				faction_units.append(u)
				if int(u["tier"]) == 1 or bool(u.get("is_tree_root", false)):
					root_ids.append(str(u["id"]))
		root_ids.sort()
		print("\n[%s] %s (%s) - %d units" % [
			fid,
			str(fdata["name_zh"]),
			str(fdata["name_en"]),
			faction_units.size(),
		])
		for root_id: String in root_ids:
			_print_unit_branch(root_id, units, "  ", true)


func _print_unit_branch(uid: String, units: Dictionary, prefix: String, is_last: bool) -> void:
	var u: Dictionary = units[uid] as Dictionary
	var connector: String = "`-- " if is_last else "|-- "
	var mounted_tag: String = " [Mounted]" if bool(u["mounted"]) else ""
	print("%s%sT%d %s (%s) | %s%s | HP:%.0f ARM:%.0f DMG:%.0f WAGE:%d" % [
		prefix,
		connector,
		int(u["tier"]),
		uid,
		str(u["name_zh"]),
		str(u["role"]),
		mounted_tag,
		float(u["hp"]),
		float(u["armor"]),
		float(u["attack_damage"]),
		int(u["wage"]),
	])
	var upgrades: Array = u["upgrade_to"] as Array
	var child_prefix: String = prefix + ("    " if is_last else "|   ")
	for i: int in range(upgrades.size()):
		var next_id: String = str(upgrades[i])
		_print_unit_branch(next_id, units, child_prefix, i == upgrades.size() - 1)
