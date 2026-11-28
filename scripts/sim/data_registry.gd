class_name DataRegistry
extends RefCounted
## Pure simulation data loader & cache for factions, formations, and units.
## Reads exclusively from JSON tables in data/ (never hardcodes stats or colors).

var factions: Dictionary = {}
var formations: Dictionary = {}
var units: Dictionary = {}
var _loaded: bool = false


func load_all(base_dir: String = "res://data") -> bool:
	factions.clear()
	formations.clear()
	units.clear()
	_loaded = false

	var factions_root: Dictionary = _load_json_dict(base_dir.path_join("factions.json"))
	var formations_root: Dictionary = _load_json_dict(base_dir.path_join("formations.json"))
	var units_root: Dictionary = _load_json_dict(base_dir.path_join("units.json"))

	if factions_root.has("factions") and factions_root["factions"] is Dictionary:
		factions = factions_root["factions"]
	if formations_root.has("formations") and formations_root["formations"] is Dictionary:
		formations = formations_root["formations"]
	if units_root.has("units") and units_root["units"] is Dictionary:
		units = units_root["units"]

	_loaded = (not factions.is_empty()) and (not formations.is_empty()) and (not units.is_empty())
	return _loaded


func is_loaded() -> bool:
	return _loaded


func get_faction(faction_id: String) -> Dictionary:
	if factions.has(faction_id):
		return factions[faction_id] as Dictionary
	return {}


func get_formation(formation_id: String) -> Dictionary:
	if formations.has(formation_id):
		return formations[formation_id] as Dictionary
	if formations.has("line"):
		return formations["line"] as Dictionary
	return {}


func get_unit(unit_id: String) -> Dictionary:
	if units.has(unit_id):
		return units[unit_id] as Dictionary
	return {}


func has_unit(unit_id: String) -> bool:
	return units.has(unit_id)


func get_all_faction_ids() -> Array[String]:
	const PREFERRED_ORDER: Array[String] = ["aurelia", "greystone", "valgard", "frostmarch", "ashland", "solari"]
	var out: Array[String] = []
	for fid in PREFERRED_ORDER:
		if factions.has(fid):
			out.append(fid)
	for key in factions.keys():
		var s: String = String(key)
		if not out.has(s):
			out.append(s)
	return out


func get_units_by_faction(faction_id: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for key in units.keys():
		var u: Dictionary = units[key] as Dictionary
		if String(u.get("faction", "")) == faction_id:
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


func _load_json_dict(file_path: String) -> Dictionary:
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
