class_name GameSettings
extends RefCounted
## Persistent Audio, Video, and Battle Scale settings manager (user://empty_crown_settings.json).
## Headless-safe: display/window mutations are skipped under DisplayServer "headless".

const SETTINGS_PATH: String = "user://empty_crown_settings.json"
const SILENT_DB: float = -80.0

const WINDOW_MODES: Array[String] = ["windowed", "borderless", "fullscreen"]
const RESOLUTIONS: Array[String] = ["1280x720", "1600x900", "1920x1080", "2560x1440"]
const FPS_LIMITS: Array[int] = [0, 60, 120, 144]

static var _loaded: bool = false
static var master_volume: float = 1.0
static var bgm_volume: float = 0.85
static var bgm_muted: bool = false
static var sfx_volume: float = 0.85
static var sfx_muted: bool = false
static var window_mode: String = "windowed"
static var resolution: String = "1280x720"
static var vsync_enabled: bool = true
static var max_fps: int = 0
static var battle_size_limit: int = 600
static var npc_ai_difficulty: int = GameSession.NPC_AI_DIFFICULTY_AUTO


static func ensure_loaded(tree: SceneTree = null) -> void:
	if _loaded:
		return
	_loaded = true
	if GameSession.showcase_mode:
		# Showcase renders use built-in defaults so the author's prefs never alter (or get written by) a render.
		battle_size_limit = GameSession.get_battle_size_limit()
		npc_ai_difficulty = GameSession.NPC_AI_DIFFICULTY_AUTO
		GameSession.set_npc_ai_difficulty(npc_ai_difficulty)
		return
	_sync_from_bgm_autoload(tree)
	battle_size_limit = GameSession.get_battle_size_limit()
	npc_ai_difficulty = GameSession.get_npc_ai_difficulty()
	if not FileAccess.file_exists(SETTINGS_PATH):
		return
	var txt: String = FileAccess.get_file_as_string(SETTINGS_PATH)
	if txt.is_empty():
		return
	var parsed: Variant = JSON.parse_string(txt)
	if not (parsed is Dictionary):
		return
	var d: Dictionary = parsed as Dictionary
	master_volume = clampf(float(d.get("master_volume", master_volume)), 0.0, 1.0)
	bgm_volume = clampf(float(d.get("bgm_volume", bgm_volume)), 0.0, 1.0)
	bgm_muted = bool(d.get("bgm_muted", bgm_muted))
	sfx_volume = clampf(float(d.get("sfx_volume", sfx_volume)), 0.0, 1.0)
	sfx_muted = bool(d.get("sfx_muted", sfx_muted))
	var wm: String = String(d.get("window_mode", window_mode))
	if WINDOW_MODES.has(wm):
		window_mode = wm
	var res_s: String = String(d.get("resolution", resolution))
	if RESOLUTIONS.has(res_s):
		resolution = res_s
	vsync_enabled = bool(d.get("vsync_enabled", vsync_enabled))
	var fps_i: int = int(d.get("max_fps", max_fps))
	if FPS_LIMITS.has(fps_i):
		max_fps = fps_i
	var bsz: int = int(d.get("battle_size_limit", battle_size_limit))
	GameSession.set_battle_size_limit(bsz)
	battle_size_limit = GameSession.get_battle_size_limit()
	var ai_diff: int = int(d.get("npc_ai_difficulty", npc_ai_difficulty))
	GameSession.set_npc_ai_difficulty(ai_diff)
	npc_ai_difficulty = GameSession.get_npc_ai_difficulty()


static func ensure_loaded_and_applied(tree: SceneTree = null) -> void:
	ensure_loaded(tree)
	apply_audio(tree)
	apply_video()


static func save() -> void:
	if DisplayServer.get_name() == "headless" or GameSession.showcase_mode:
		return
	var f: FileAccess = FileAccess.open(SETTINGS_PATH, FileAccess.WRITE)
	if f == null:
		return
	var payload: Dictionary = {
		"master_volume": master_volume,
		"bgm_volume": bgm_volume,
		"bgm_muted": bgm_muted,
		"sfx_volume": sfx_volume,
		"sfx_muted": sfx_muted,
		"window_mode": window_mode,
		"resolution": resolution,
		"vsync_enabled": vsync_enabled,
		"max_fps": max_fps,
		"battle_size_limit": battle_size_limit,
		"npc_ai_difficulty": npc_ai_difficulty,
	}
	f.store_string(JSON.stringify(payload, "\t"))
	f.close()


static func reset_audio_defaults(tree: SceneTree = null) -> void:
	ensure_loaded(tree)
	master_volume = 1.0
	bgm_volume = 0.85
	bgm_muted = false
	sfx_volume = 0.85
	sfx_muted = false
	apply_audio(tree)
	save()


static func reset_video_defaults(tree: SceneTree = null) -> void:
	ensure_loaded(tree)
	window_mode = "windowed"
	resolution = "1280x720"
	vsync_enabled = true
	max_fps = 0
	GameSession.set_battle_size_limit(600)
	battle_size_limit = GameSession.get_battle_size_limit()
	apply_video()
	save()


static func set_master_volume(vol: float, tree: SceneTree = null) -> void:
	ensure_loaded(tree)
	master_volume = clampf(vol, 0.0, 1.0)
	apply_audio(tree)
	save()


static func set_bgm_volume(vol: float, tree: SceneTree = null) -> void:
	ensure_loaded(tree)
	bgm_volume = clampf(vol, 0.0, 1.0)
	apply_audio(tree)
	save()


static func set_bgm_muted(muted: bool, tree: SceneTree = null) -> void:
	ensure_loaded(tree)
	bgm_muted = muted
	apply_audio(tree)
	save()


static func set_sfx_volume(vol: float, tree: SceneTree = null) -> void:
	ensure_loaded(tree)
	sfx_volume = clampf(vol, 0.0, 1.0)
	apply_audio(tree)
	save()


static func set_sfx_muted(muted: bool, tree: SceneTree = null) -> void:
	ensure_loaded(tree)
	sfx_muted = muted
	apply_audio(tree)
	save()


static func set_window_mode(mode_id: String, tree: SceneTree = null) -> void:
	ensure_loaded(tree)
	if not WINDOW_MODES.has(mode_id):
		return
	window_mode = mode_id
	apply_video()
	save()


static func set_resolution(res_id: String, tree: SceneTree = null) -> void:
	ensure_loaded(tree)
	if not RESOLUTIONS.has(res_id):
		return
	resolution = res_id
	apply_video()
	save()


static func set_vsync(enabled: bool, tree: SceneTree = null) -> void:
	ensure_loaded(tree)
	vsync_enabled = enabled
	apply_video()
	save()


static func set_max_fps(limit: int, tree: SceneTree = null) -> void:
	ensure_loaded(tree)
	if not FPS_LIMITS.has(limit):
		return
	max_fps = limit
	apply_video()
	save()


static func reset_difficulty_defaults(tree: SceneTree = null) -> void:
	ensure_loaded(tree)
	GameSession.set_npc_ai_difficulty(GameSession.NPC_AI_DIFFICULTY_AUTO)
	npc_ai_difficulty = GameSession.get_npc_ai_difficulty()
	save()


static func set_npc_ai_difficulty(tier: int, tree: SceneTree = null) -> void:
	ensure_loaded(tree)
	GameSession.set_npc_ai_difficulty(tier)
	npc_ai_difficulty = GameSession.get_npc_ai_difficulty()
	save()


static func get_npc_ai_difficulty_label(tier: int) -> String:
	var clamped: int = clampi(tier, GameSession.NPC_AI_DIFFICULTY_AUTO, 5)
	if clamped == GameSession.NPC_AI_DIFFICULTY_AUTO:
		return "动态匹配（默认）"
	var prof: Dictionary = DataRegistry.load_ai_profile_by_tier(clamped)
	if not prof.is_empty():
		return String(prof.get("name_zh", "%d档" % clamped))
	return "%d档" % clamped


static func get_npc_ai_difficulty_desc(tier: int) -> String:
	var clamped: int = clampi(tier, GameSession.NPC_AI_DIFFICULTY_AUTO, 5)
	if clamped == GameSession.NPC_AI_DIFFICULTY_AUTO:
		return "按敌军身份自动分级：民兵与流寇为 1–2 档，常规领主与城防为 3 档，名将与君主高达 4–5 档。"
	var prof: Dictionary = DataRegistry.load_ai_profile_by_tier(clamped)
	if not prof.is_empty():
		return "锁定全部敌军 AI 为 %s：%s" % [String(prof.get("name_zh", "%d档" % clamped)), String(prof.get("desc_zh", ""))]
	return "锁定全部敌军战术 AI 为 %d 档。" % clamped


static func set_battle_size_limit(limit: int, tree: SceneTree = null) -> void:
	ensure_loaded(tree)
	GameSession.set_battle_size_limit(limit)
	battle_size_limit = GameSession.get_battle_size_limit()
	save()


static func get_sfx_volume_db_offset() -> float:
	if sfx_muted or sfx_volume <= 0.001:
		return SILENT_DB
	return linear_to_db(clampf(sfx_volume, 0.001, 1.0))


static func is_sfx_audible() -> bool:
	return (not sfx_muted) and sfx_volume > 0.001


static func apply_audio(tree: SceneTree = null) -> void:
	var master_db: float = SILENT_DB if master_volume <= 0.001 else linear_to_db(master_volume)
	if AudioServer.bus_count > 0:
		AudioServer.set_bus_volume_db(0, master_db)
	var bgm: Node = _get_autoload(tree, "BgmManager")
	if bgm != null:
		if bgm.has_method("set_bgm_volume_linear"):
			bgm.call("set_bgm_volume_linear", bgm_volume)
		if bgm.has_method("set_bgm_muted"):
			bgm.call("set_bgm_muted", bgm_muted)
	var ui_audio: Node = _get_autoload(tree, "UIAudio")
	if ui_audio != null and ui_audio.has_method("set_sfx_volume_linear"):
		ui_audio.call("set_sfx_volume_linear", 0.0 if sfx_muted else sfx_volume)


static func apply_video() -> void:
	if GameSession.showcase_mode:
		return # Movie Maker owns the window size & frame pacing during showcase renders.
	Engine.max_fps = max_fps
	if DisplayServer.get_name() == "headless":
		return
	DisplayServer.window_set_vsync_mode(
		DisplayServer.VSYNC_ENABLED if vsync_enabled else DisplayServer.VSYNC_DISABLED
	)
	match window_mode:
		"fullscreen":
			DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, false)
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN)
		"borderless":
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
		_:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
			DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, false)
			var sz: Vector2i = _parse_resolution(resolution)
			if sz.x >= 640 and sz.y >= 480:
				var screen_idx: int = DisplayServer.window_get_current_screen()
				var usable: Rect2i = DisplayServer.screen_get_usable_rect(screen_idx)
				var clamped: Vector2i = Vector2i(mini(sz.x, usable.size.x), mini(sz.y, usable.size.y))
				DisplayServer.window_set_size(clamped)
				var centered: Vector2i = usable.position + (usable.size - clamped) / 2
				DisplayServer.window_set_position(centered)


static func _parse_resolution(res_s: String) -> Vector2i:
	var parts: PackedStringArray = res_s.split("x")
	if parts.size() != 2:
		return Vector2i(1280, 720)
	return Vector2i(int(parts[0]), int(parts[1]))


static func _sync_from_bgm_autoload(tree: SceneTree) -> void:
	var bgm: Node = _get_autoload(tree, "BgmManager")
	if bgm == null:
		return
	if bgm.has_method("get_bgm_volume_linear"):
		bgm_volume = clampf(float(bgm.call("get_bgm_volume_linear")), 0.0, 1.0)
	if bgm.has_method("is_bgm_muted"):
		bgm_muted = bool(bgm.call("is_bgm_muted"))


static func _get_autoload(tree: SceneTree, node_name: String) -> Node:
	var st: SceneTree = tree
	if st == null:
		st = Engine.get_main_loop() as SceneTree
	if st == null or st.root == null:
		return null
	return st.root.get_node_or_null(node_name)
