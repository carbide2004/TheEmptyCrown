class_name ItemCatalog
extends RefCounted
## Pure headless-safe loader & query helper for Calardia's Bannerlord-inspired strategic item catalog.
## Categories: "food" (non-alcoholic rations), "trade" (regional goods incl. alcohol), "mount" (pack/riding/warhorses).
## Zero dependencies on Godot visual/UI/Audio nodes.

const ITEMS_DATA_PATH: String = "res://data/items.json"
const LEGACY_ITEM_IDS: Dictionary = {
	"desert_camel": "pack_mule",
	"steppe_pony": "riding_horse",
	"aurelia_warhorse": "riding_horse",
	"solari_charger": "riding_horse",
	"spiced_wine": "spiced_ale",
}

var rules: Dictionary = {}
var categories: Array[Dictionary] = []
var items_list: Array[Dictionary] = []
var items_by_id: Dictionary = {} # item_id -> Dictionary
var by_category: Dictionary = {
	"food": [],
	"trade": [],
	"mount": [],
}
var _loaded: bool = false


static func resolve_legacy_item_id(item_id: String) -> String:
	return String(LEGACY_ITEM_IDS.get(item_id, item_id))


func load_from_file(path: String = ITEMS_DATA_PATH) -> bool:
	rules.clear()
	categories.clear()
	items_list.clear()
	items_by_id.clear()
	by_category = {"food": [], "trade": [], "mount": []}
	_loaded = false

	if not FileAccess.file_exists(path):
		push_error("ItemCatalog: Missing JSON file at %s" % path)
		return false
	var f: FileAccess = FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_error("ItemCatalog: Failed to open %s" % path)
		return false
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if not (parsed is Dictionary):
		push_error("ItemCatalog: Invalid JSON root in %s" % path)
		return false

	var root: Dictionary = parsed as Dictionary
	rules = (root.get("rules", {}) as Dictionary).duplicate(true)

	for c_var in (root.get("categories", []) as Array):
		if c_var is Dictionary:
			categories.append((c_var as Dictionary).duplicate(true))

	for it_var in (root.get("items", []) as Array):
		if not (it_var is Dictionary):
			continue
		var it: Dictionary = (it_var as Dictionary).duplicate(true)
		var iid: String = String(it.get("id", ""))
		var cat: String = String(it.get("category", ""))
		if iid.is_empty() or not by_category.has(cat):
			continue
		items_list.append(it)
		items_by_id[iid] = it
		var cat_arr: Array = by_category[cat] as Array
		cat_arr.append(it)

	_loaded = not items_list.is_empty()
	return _loaded


func is_loaded() -> bool:
	return _loaded


func has_item(item_id: String) -> bool:
	return items_by_id.has(item_id)


func get_item(item_id: String) -> Dictionary:
	if items_by_id.has(item_id):
		return items_by_id[item_id] as Dictionary
	return {}


func get_items_by_category(cat: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if cat.is_empty() or cat == "all":
		for it in items_list:
			out.append(it)
		return out
	if by_category.has(cat):
		for it_var in (by_category[cat] as Array):
			out.append(it_var as Dictionary)
	return out


func get_food_items() -> Array[Dictionary]:
	return get_items_by_category("food")


func get_trade_items() -> Array[Dictionary]:
	return get_items_by_category("trade")


func get_mount_items() -> Array[Dictionary]:
	return get_items_by_category("mount")


func get_category_label_zh(cat: String) -> String:
	for c in categories:
		if String(c.get("id", "")) == cat:
			return String(c.get("name_zh", cat))
	match cat:
		"food":
			return "军粮"
		"trade":
			return "特产"
		"mount":
			return "坐骑"
		_:
			return cat


static func get_subkind_label_zh(subkind: String) -> String:
	match subkind:
		"staple":
			return "主粮"
		"protein":
			return "肉食"
		"delicacy":
			return "精食"
		"alcohol":
			return "酒类"
		"material":
			return "原料"
		"luxury":
			return "珍品"
		"pack":
			return "驮畜"
		"riding":
			return "乘马"
		"warhorse":
			return "战马"
		_:
			return subkind
