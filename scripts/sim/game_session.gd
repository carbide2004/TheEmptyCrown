class_name GameSession
extends RefCounted
## Lightweight cross-scene session state bridging Main Menu, Overworld Campaign, and Tactical Battle.
## Pure data/reference holder; works cleanly both in interactive Godot scenes and headless tests.

const DEFAULT_SAVE_PATH: String = "user://empty_crown_campaign_save.json"
const BATTLE_SIZE_PRESETS: Array[int] = [400, 600, 800, 1000]
const NPC_AI_DIFFICULTY_AUTO: int = 0
const NPC_AI_DIFFICULTY_OPTIONS: Array[int] = [0, 1, 2, 3, 4, 5]

## Configurable maximum soldiers on the 3D battlefield simultaneously (400 / 600 / 800 / 1000).
static var battle_size_limit: int = 600
## Configurable NPC tactical AI difficulty: 0 = dynamic per enemy leader/party, 1..5 = fixed tier.
static var npc_ai_difficulty: int = NPC_AI_DIFFICULTY_AUTO

## "skirmish" | "campaign" | "campaign_battle" | "campaign_return"
static var mode: String = "skirmish"
static var active_campaign: RefCounted = null # CampaignWorld instance when in campaign flow
static var pending_battle_setup: BattleSetup = null
static var pending_battle_title: String = ""
static var pending_enemy_name: String = ""
static var pending_siege_id: String = ""
static var last_battle_result: BattleResult = null
static var last_battle_retreated: bool = false
static var saved_camera_focus: Vector2 = Vector2(-30.0, 2.0)
static var saved_camera_distance: float = 52.0
static var saved_camera_yaw: float = 0.0
static var saved_camera_pitch: float = 0.0
static var has_saved_camera: bool = false
static var is_tutorial_skirmish: bool = false
## True when the prologue cinematic is replayed from the main menu (returns to the menu afterwards).
static var intro_replay: bool = false
## Automated gameplay showcase render (tools/render_showcase_movie.gd): never read or write user:// prefs/saves.
static var showcase_mode: bool = false
static var tutorial: TutorialState = TutorialState.new()


static func set_battle_size_limit(val: int) -> void:
	var best: int = BATTLE_SIZE_PRESETS[0]
	var best_diff: int = absi(val - best)
	for preset: int in BATTLE_SIZE_PRESETS:
		var d: int = absi(val - preset)
		if d < best_diff:
			best_diff = d
			best = preset
	battle_size_limit = best


static func get_battle_size_limit() -> int:
	return battle_size_limit


static func set_npc_ai_difficulty(val: int) -> void:
	npc_ai_difficulty = clampi(val, NPC_AI_DIFFICULTY_AUTO, 5)


static func get_npc_ai_difficulty() -> int:
	return npc_ai_difficulty


static func resolve_enemy_ai_tier(base_tier: int) -> int:
	if npc_ai_difficulty > NPC_AI_DIFFICULTY_AUTO:
		return clampi(npc_ai_difficulty, 1, 5)
	return clampi(base_tier, 1, 5)


static func start_skirmish_mode() -> void:
	mode = "skirmish"
	is_tutorial_skirmish = false
	pending_battle_setup = null
	pending_battle_title = ""
	pending_enemy_name = ""
	pending_siege_id = ""
	last_battle_result = null
	last_battle_retreated = false
	tutorial.stop_tutorial(false)


static func start_tutorial_skirmish_mode() -> void:
	mode = "skirmish"
	is_tutorial_skirmish = true
	pending_battle_setup = null
	pending_battle_title = "新手战场指挥演练"
	pending_enemy_name = "阿什兰劫掠队"
	pending_siege_id = ""
	last_battle_result = null
	last_battle_retreated = false
	tutorial.start_battle_tutorial()


static func start_campaign_mode(campaign_world: RefCounted) -> void:
	mode = "campaign"
	is_tutorial_skirmish = false
	active_campaign = campaign_world
	pending_battle_setup = null
	pending_battle_title = ""
	pending_enemy_name = ""
	pending_siege_id = ""
	last_battle_result = null
	last_battle_retreated = false
	saved_camera_pitch = 0.0
	has_saved_camera = false


static func enter_campaign_battle(
	campaign_world: RefCounted,
	setup: BattleSetup,
	enemy_name: String,
	battle_title: String,
	cam_focus: Vector2,
	cam_dist: float,
	cam_yaw: float,
	cam_pitch: float = 0.0,
	siege_id: String = ""
) -> void:
	mode = "campaign_battle"
	is_tutorial_skirmish = false
	active_campaign = campaign_world
	pending_battle_setup = setup
	pending_enemy_name = enemy_name
	pending_battle_title = battle_title
	pending_siege_id = siege_id
	last_battle_result = null
	last_battle_retreated = false
	saved_camera_focus = cam_focus
	saved_camera_distance = cam_dist
	saved_camera_yaw = cam_yaw
	saved_camera_pitch = cam_pitch
	has_saved_camera = true


static func complete_campaign_battle(result: BattleResult, retreated: bool = false) -> void:
	mode = "campaign_return"
	last_battle_result = result
	last_battle_retreated = retreated
	pending_battle_setup = null


static func is_campaign_battle() -> bool:
	return mode == "campaign_battle" and pending_battle_setup != null


static func consume_battle_return() -> Dictionary:
	if mode != "campaign_return":
		return {}
	var payload: Dictionary = {"result": last_battle_result, "retreated": last_battle_retreated, "siege_id": pending_siege_id}
	mode = "campaign"
	pending_siege_id = ""
	last_battle_result = null
	last_battle_retreated = false
	return payload


static func clear_active_campaign() -> void:
	if mode != "skirmish":
		mode = "skirmish"
	active_campaign = null
	pending_battle_setup = null
	pending_battle_title = ""
	pending_enemy_name = ""
	pending_siege_id = ""
	last_battle_result = null
	last_battle_retreated = false
	saved_camera_focus = Vector2(-30.0, 2.0)
	saved_camera_distance = 52.0
	saved_camera_yaw = 0.0
	saved_camera_pitch = 0.0
	has_saved_camera = false


static func clear_all() -> void:
	clear_active_campaign()
	mode = "skirmish"
	is_tutorial_skirmish = false
	intro_replay = false
	tutorial.stop_tutorial(false)
