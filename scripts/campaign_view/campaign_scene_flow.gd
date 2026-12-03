class_name CampaignSceneFlow
extends Node
## Owns the detached campaign scene for the duration of a tactical battle.

const BATTLE_PATH: String = "res://scenes/battle.tscn"
const CAMPAIGN_PATH: String = "res://scenes/campaign.tscn"

var _parked_map: Node
var _transitioning: bool = false


func _ready() -> void:
	get_tree().scene_changed.connect(_on_scene_changed)


static func enter_battle(map: Node) -> void:
	var tree: SceneTree = map.get_tree()
	var flow: CampaignSceneFlow = tree.root.get_node_or_null("CampaignFlow") as CampaignSceneFlow
	if flow != null and flow._transitioning:
		return
	if flow == null or tree.current_scene != map:
		if flow != null:
			flow._transitioning = true
		if tree.change_scene_to_file(BATTLE_PATH) != OK and flow != null:
			flow._transitioning = false
		return
	flow._park_and_enter(map)


static func return_to_map(tree: SceneTree) -> void:
	var flow: CampaignSceneFlow = tree.root.get_node_or_null("CampaignFlow") as CampaignSceneFlow
	if flow != null and flow._transitioning:
		return
	if flow != null:
		flow._transitioning = true
	if flow != null and is_instance_valid(flow._parked_map):
		var map: Node = flow._parked_map
		flow._parked_map = null
		if tree.change_scene_to_node(map) == OK:
			return
		map.free()
	if tree.change_scene_to_file(CAMPAIGN_PATH) != OK and flow != null:
		flow._transitioning = false


func _park_and_enter(map: Node) -> void:
	var tree: SceneTree = get_tree()
	var packed: PackedScene = load(BATTLE_PATH) as PackedScene
	if packed == null:
		push_error("CampaignSceneFlow: Could not load the tactical battle scene.")
		return
	_transitioning = true
	_release_map()
	_parked_map = map
	tree.current_scene = null
	tree.root.remove_child(map)
	if tree.change_scene_to_packed(packed) != OK:
		_transitioning = false
		_parked_map = null
		tree.root.add_child(map)
		tree.current_scene = map


func _release_map() -> void:
	if is_instance_valid(_parked_map):
		_parked_map.free()
	_parked_map = null


func _on_scene_changed() -> void:
	_transitioning = false
	var cur: Node = get_tree().current_scene
	if _parked_map != null and (cur == null or cur.scene_file_path != BATTLE_PATH):
		_release_map()


func _exit_tree() -> void:
	_release_map()
