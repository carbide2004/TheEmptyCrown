class_name DataRegistry
extends RefCounted
## Pure simulation data loader & cache for factions, formations, and units.
## Reads exclusively from JSON tables in data/ (never hardcodes stats or colors).

const AI_PROFILES_PATH: String = "res://data/ai_profiles.json"

var factions: Dictionary = {}
var formations: Dictionary = {}
var battle_rules: Dictionary = {}
var units: Dictionary = {}
var ai_profiles: Dictionary = {}
var hints_data: Dictionary = {}
var _loaded: bool = false
var _static_source: DataRegistry


func load_all(base_dir: String = "res://data") -> bool:
	factions.clear()
	formations.clear()
	battle_rules.clear()
	units.clear()
	ai_profiles.clear()
	hints_data.clear()
	_loaded = false

	var factions_root: Dictionary = _load_json_dict(base_dir.path_join("factions.json"))
	var formations_root: Dictionary = _load_json_dict(base_dir.path_join("formations.json"))
	var units_root: Dictionary = _load_json_dict(base_dir.path_join("units.json"))
	var ai_root: Dictionary = _load_json_dict(base_dir.path_join("ai_profiles.json"))
	var hints_path: String = base_dir.path_join("hints.json")
	if FileAccess.file_exists(hints_path):
		hints_data = _load_json_dict(hints_path)

	if factions_root.has("factions") and factions_root["factions"] is Dictionary:
		factions = factions_root["factions"]
	if formations_root.has("formations") and formations_root["formations"] is Dictionary:
		formations = formations_root["formations"]
	if formations_root.has("battle_rules") and formations_root["battle_rules"] is Dictionary:
		battle_rules = formations_root["battle_rules"]
	if units_root.has("units") and units_root["units"] is Dictionary:
		units = units_root["units"]
	if ai_root.has("ai_profiles") and ai_root["ai_profiles"] is Dictionary:
		ai_profiles = ai_root["ai_profiles"]

	_loaded = (not factions.is_empty()) and (not formations.is_empty()) and (not units.is_empty())
	return _loaded


func is_loaded() -> bool:
	return _loaded


func get_faction(faction_id: String) -> Dictionary:
	if factions.has(faction_id):
		return factions[faction_id] as Dictionary
	return {}


func with_runtime_faction(faction: Dictionary) -> DataRegistry:
	var scoped: DataRegistry = DataRegistry.new()
	scoped.factions = factions.duplicate()
	scoped.factions[String(faction["id"])] = faction.duplicate()
	scoped.formations = formations
	scoped.battle_rules = battle_rules
	scoped.units = units
	scoped.ai_profiles = ai_profiles
	scoped.hints_data = hints_data
	scoped._loaded = _loaded
	scoped._static_source = static_source()
	return scoped


func static_source() -> DataRegistry:
	return _static_source if _static_source != null else self


func faction_culture(faction_id: String) -> String:
	return String(get_faction(faction_id).get("culture_id", faction_id))


func get_formation(formation_id: String) -> Dictionary:
	if formations.has(formation_id):
		return formations[formation_id] as Dictionary
	if formations.has("line"):
		return formations["line"] as Dictionary
	return {}


func get_battle_rule_float(key: String, default_val: float) -> float:
	if battle_rules.has(key):
		return float(battle_rules[key])
	return default_val


func get_unit(unit_id: String) -> Dictionary:
	if units.has(unit_id):
		return units[unit_id] as Dictionary
	return {}


func has_unit(unit_id: String) -> bool:
	return units.has(unit_id)


static func default_formation_for(unit_def: Dictionary) -> String:
	if bool(unit_def.get("mounted", false)):
		return "loose" if int(unit_def.get("ammo", 0)) > 0 else "wedge"
	if int(unit_def.get("ammo", 0)) > 0:
		return "loose"
	if float(unit_def.get("shield_block_front", 0.0)) >= 0.45:
		return "shield_wall"
	return "line"


static func estimate_troop_strength(unit_def: Dictionary, count: int) -> float:
	var tier: float = float(unit_def.get("tier", 1))
	var mounted_bonus: float = 1.28 if bool(unit_def.get("mounted", false)) else 1.0
	return float(count) * (8.0 + tier * tier * 4.5) * mounted_bonus


func get_all_faction_ids(include_minor: bool = false) -> Array[String]:
	const PREFERRED_ORDER: Array[String] = ["aurelia", "greystone", "valgard", "frostmarch", "ashland", "solari"]
	const MINOR_ORDER: Array[String] = ["crownlands", "whitegull", "mercenaries", "outlaws"]
	var out: Array[String] = []
	for fid in PREFERRED_ORDER:
		if factions.has(fid):
			var fd: Dictionary = factions[fid] as Dictionary
			if include_minor or bool(fd.get("is_major_kingdom", true)):
				out.append(fid)
	if include_minor:
		for mfid in MINOR_ORDER:
			if factions.has(mfid) and not out.has(mfid):
				out.append(mfid)
	for key in factions.keys():
		var s: String = String(key)
		if out.has(s):
			continue
		var fd: Dictionary = factions[key] as Dictionary
		if include_minor or bool(fd.get("is_major_kingdom", true)):
			out.append(s)
	return out


func get_units_by_faction(faction_id: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var culture: String = faction_culture(faction_id)
	for key in units.keys():
		var u: Dictionary = units[key] as Dictionary
		if String(u.get("faction", "")) == culture:
			out.append(u)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var ta: int = int(a.get("tier", 1))
		var tb: int = int(b.get("tier", 1))
		if ta != tb:
			return ta < tb
		return String(a.get("id", "")) < String(b.get("id", ""))
	)
	return out


func get_all_unit_ids() -> Array[String]:
	var out: Array[String] = []
	for key in units.keys():
		out.append(String(key))
	out.sort()
	return out


func get_all_formation_ids() -> Array[String]:
	var out: Array[String] = []
	for key in formations.keys():
		out.append(String(key))
	return out


func get_ai_profile(profile_id: String) -> Dictionary:
	if ai_profiles.has(profile_id):
		return ai_profiles[profile_id] as Dictionary
	return {}


func get_ai_profile_by_tier(tier: int) -> Dictionary:
	return _find_ai_profile_by_tier(ai_profiles, tier)


static func load_ai_profile_by_tier(tier: int) -> Dictionary:
	## Also supports standalone BattleAI callers without loading unrelated registry tables.
	if not FileAccess.file_exists(AI_PROFILES_PATH):
		return {}
	var root: Dictionary = _load_json_dict(AI_PROFILES_PATH)
	var profiles_var: Variant = root.get("ai_profiles", {})
	if not (profiles_var is Dictionary):
		return {}
	return _find_ai_profile_by_tier(profiles_var as Dictionary, tier)


static func _find_ai_profile_by_tier(profiles: Dictionary, tier: int) -> Dictionary:
	var clamped: int = clampi(tier, 1, 5)
	for key in profiles.keys():
		var p: Dictionary = profiles[key] as Dictionary
		if int(p.get("tier", 0)) == clamped:
			return p
	return {}


func get_all_ai_profiles_sorted() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for key in ai_profiles.keys():
		out.append(ai_profiles[key] as Dictionary)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a.get("tier", 0)) < int(b.get("tier", 0))
	)
	return out


static func _load_json_dict(file_path: String) -> Dictionary:
	if not FileAccess.file_exists(file_path):
		push_error("DataRegistry: Missing JSON file at %s" % file_path)
		return {}
	var file: FileAccess = FileAccess.open(file_path, FileAccess.READ)
	if file == null:
		push_error("DataRegistry: Failed to open %s" % file_path)
		return {}
	var text: String = file.get_as_text()
	file.close()
	var parsed: Variant = JSON.parse_string(text)
	if parsed is Dictionary:
		return parsed as Dictionary
	push_error("DataRegistry: Invalid JSON root in %s" % file_path)
	return {}
