class_name PlaytestPersona
extends RefCounted
## Human-like play preferences for the headless playtest bot, loaded from data/playtest_personas.json.
## A persona is the file's "defaults" block overlaid with one entry of "personas". Pure data: no Nodes.

const DATA_PATH: String = "res://data/playtest_personas.json"

var id: String = ""
var params: Dictionary = {}


static func list_ids(path: String = DATA_PATH) -> Array[String]:
	var out: Array[String] = []
	var d: Dictionary = DataRegistry._load_json_dict(path)
	for k: Variant in (d.get("personas", {}) as Dictionary).keys():
		out.append(String(k))
	out.sort()
	return out


## Returns null when the file or the persona id is missing.
static func load_persona(persona_id: String, path: String = DATA_PATH) -> PlaytestPersona:
	var d: Dictionary = DataRegistry._load_json_dict(path)
	var personas: Dictionary = d.get("personas", {}) as Dictionary
	if not personas.has(persona_id):
		return null
	var p: PlaytestPersona = PlaytestPersona.new()
	p.id = persona_id
	p.params = (d.get("defaults", {}) as Dictionary).duplicate(true)
	var own: Dictionary = personas[persona_id] as Dictionary
	for k: Variant in own.keys():
		p.params[k] = own[k]
	return p


func f(key: String, fallback: float = 0.0) -> float:
	return float(params.get(key, fallback))


func i(key: String, fallback: int = 0) -> int:
	return int(params.get(key, fallback))


func b(key: String, fallback: bool = false) -> bool:
	return bool(params.get(key, fallback))


func s(key: String, fallback: String = "") -> String:
	return String(params.get(key, fallback))


func strings(key: String) -> Array[String]:
	var out: Array[String] = []
	for v: Variant in (params.get(key, []) as Array):
		out.append(String(v))
	return out


func dict(key: String) -> Dictionary:
	return params.get(key, {}) as Dictionary
