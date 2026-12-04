class_name CampaignChronicle
extends RefCounted
## Structured campaign records. Major events are outside the rolling history budget.

const MAJOR: Array[String] = ["settlement_taken", "kingdom_extinct", "kingdom_founded", "hero_died"]

var _records: Array[Dictionary] = []
var _ordinary_count: int = 0
var _max_ordinary: int = 600
var _start_year: int = 612
var _days_per_year: int = 365


func reset(settings: Dictionary) -> void:
	_records.clear()
	_ordinary_count = 0
	_max_ordinary = maxi(1, int(settings.get("chronicle_max", 600)))
	_start_year = int(settings.get("calendar_start_year", 612))
	_days_per_year = maxi(1, int(settings.get("calendar_days_per_year", 365)))


func date_year(day: int) -> int:
	return _start_year + int(floor(float(maxi(0, day - 1)) / _days_per_year))


func date_zh(day: int) -> String:
	return "帝历 %d 年 · 第 %d 日" % [date_year(day), posmod(day - 1, _days_per_year) + 1]


func record(day: int, kind: String, text_zh: String, refs: Array[String], details: Dictionary = {}) -> void:
	if day < 1 or kind.is_empty() or text_zh.is_empty():
		return
	var keys: Array[String] = []
	for key: String in refs:
		if not key.get_slice(":", 1).is_empty() and not keys.has(key):
			keys.append(key)
	_records.append({"day": day, "kind": kind, "text_zh": text_zh, "refs": keys, "details": details.duplicate(true)})
	if kind in MAJOR:
		return
	_ordinary_count += 1
	if _ordinary_count > _max_ordinary:
		for i: int in range(_records.size()):
			if String(_records[i].get("kind", "")) not in MAJOR:
				_records.remove_at(i)
				_ordinary_count -= 1
				break


func get_events(ref: String = "", limit: int = 10, year: int = -1, kingdom_id: String = "", kind: String = "") -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for i: int in range(_records.size() - 1, -1, -1):
		var event: Dictionary = _records[i]
		var refs: Array = event.get("refs", []) as Array
		if not ref.is_empty() and not refs.has(ref):
			continue
		if year >= 0 and date_year(int(event.get("day", 1))) != year:
			continue
		if not kingdom_id.is_empty() and not refs.has("kingdom:" + kingdom_id):
			continue
		if not kind.is_empty() and String(event.get("kind", "")) != kind:
			continue
		result.append(event.duplicate(true))
		if limit > 0 and result.size() >= limit:
			break
	return result


func to_dict() -> Dictionary:
	return {"records": _records.duplicate(true)}


func load_from_dict(saved: Variant, settings: Dictionary, valid_ref: Callable) -> void:
	reset(settings)
	if not saved is Dictionary:
		return
	var records: Variant = (saved as Dictionary).get("records", [])
	if not records is Array:
		return
	for entry: Variant in records:
		if not entry is Dictionary:
			continue
		var row: Dictionary = entry as Dictionary
		var saved_day: Variant = row.get("day", 0)
		var saved_kind: Variant = row.get("kind", "")
		var saved_text: Variant = row.get("text_zh", "")
		if not (saved_day is int or saved_day is float) or not saved_kind is String or not saved_text is String:
			continue
		var day: int = int(saved_day)
		var kind: String = String(saved_kind)
		var refs: Variant = row.get("refs", [])
		var details: Variant = row.get("details", {})
		var keys: Array[String] = []
		if refs is Array:
			for ref: Variant in refs:
				if ref is String and bool(valid_ref.call(ref)):
					keys.append(ref)
		if not keys.is_empty():
			var metadata: Dictionary = details.duplicate() if details is Dictionary else {}
			for field: String in ["extinct_faction", "conqueror", "former_faction", "new_faction"]:
				if metadata.has(field) and not keys.has("kingdom:" + String(metadata.get(field, ""))):
					metadata.erase(field)
			record(day, kind, String(saved_text), keys, metadata)
