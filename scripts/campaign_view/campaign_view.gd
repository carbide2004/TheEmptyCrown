class_name CampaignView
extends Node3D
## Main 3D Rotatable Overworld Sandbox Map controller for Calardia v0.9 Mercenary Campaign.
## Bridges pure CampaignWorld simulation with 3D tabletop continental diorama, 36 settlement miniatures,
## animated party tokens, Warband time flow, and seamless transitions into/out of 3D BattleView.

const HUD_REFRESH_INTERVAL: float = 0.14
const ROUTE_REFRESH_INTERVAL: float = 0.08
const TOKEN_META_REFRESH_INTERVAL: float = 0.15
const BATTLE_SCENE_PATH: String = "res://scenes/battle.tscn"
const MAIN_MENU_SCENE_PATH: String = "res://scenes/main_menu.tscn"

var campaign: CampaignWorld
var map_mesh: CampaignMapMesh
var cam_rig: CampaignCamera
var hud: CampaignHUD

var _world_env: WorldEnvironment
var _sky_mat: ProceduralSkyMaterial
var _sun_light: DirectionalLight3D

var _parties_root: Node3D
var _unit_textures: Dictionary = {} # unit_id -> Texture2D
var _player_token: Dictionary = {} # {root, sprite, label, base_disc}
var _bandit_tokens: Dictionary = {} # bandit_id -> Dictionary
var _lord_tokens: Dictionary = {} # lord_id -> Dictionary
var _caravan_tokens: Dictionary = {} # caravan_id -> Dictionary
var _battle_markers: Dictionary = {} # overworld_battle_id -> Dictionary
var _waypoint_ring: MeshInstance3D
var _path_line_mi: MeshInstance3D
var _path_line_mesh: ImmediateMesh
var _path_mat: StandardMaterial3D
var _route_timer: float = 0.0
var _route_start: Vector2
var _route_end: Vector2
var _route_waypoints: Array[Vector2] = []

var _hud_timer: float = 0.0
var _token_meta_timer: float = 0.0
var _anim_clock: float = 0.0
var _last_lighting_hour: float = -1.0
var _was_full_screen_modal_open: bool = false
var _space_camp_held: bool = false
var _encyclopedia_pointer_captured: bool = false
var _token_mesh_player: CylinderMesh = null
var _token_mesh_lord: CylinderMesh = null
var _token_mesh_other: CylinderMesh = null
var _faction_sec_colors: Dictionary = {} # faction_id -> Color
var _tut_cam_init_focus: Vector2 = Vector2.ZERO
var _tut_cam_init_yaw: float = 0.0
var _tut_cam_init_dist: float = 54.0
var _autosave_path_override: String = ""
var _idle_not_camping_sec: float = 0.0
var _idle_hint_eval_done: bool = false
var _hint_pause_active: bool = false
var _hint_saved_paused: bool = false
var _in_battle_transition: bool = false
var _bgm_refresh_timer: float = 0.0
var _active_settlement_kind: String = ""
## Automated showcase render (GameSession.showcase_mode, captured at _ready): no welcome banner,
## tutorial, contextual hints or autosave; real mouse & keyboard are ignored and the ShowcaseDirector
## drives the map through get_campaign()/get_hud()/get_camera_rig() and showcase_pointer.
var _showcase: bool = false
## Virtual cursor position (screen px) used for settlement hover while _showcase; off-screen by default.
var showcase_pointer: Vector2 = Vector2(-10000.0, -10000.0)
## Showcase-only display override of the map token vision radius (e.g. a whole-continent panorama).
var showcase_vision_radius: float = -1.0


func _ready() -> void:
	_showcase = GameSession.showcase_mode
	GameSettings.ensure_loaded_and_applied(get_tree())
	_setup_environment()
	_setup_scene_nodes()

	if GameSession.active_campaign != null and GameSession.active_campaign is CampaignWorld:
		campaign = GameSession.active_campaign as CampaignWorld
	else:
		campaign = CampaignWorld.new()
		if not campaign.start_new_campaign("aurelia", "穹下自由佣兵团"):
			push_error("CampaignView: Failed to start default campaign.")
			return
		GameSession.start_campaign_mode(campaign)
	campaign.set_battle_size_limit(GameSession.get_battle_size_limit())
	_in_battle_transition = false
	if _showcase:
		# Never read the author's hint prefs; no contextual hints / welcome banner in showcase renders.
		campaign.hints.apply_prefs(HintPrefsStore.default_prefs())
		campaign.hints.enabled = false
		campaign.welcome_shown = true
		GameSession.tutorial.stop_tutorial(false)
	else:
		campaign.hints.apply_prefs(HintPrefsStore.load_prefs())
	_sync_hints_with_tutorial(false)
	hud.configure_hint_labels(campaign.hints.micro_hints)

	_preload_unit_textures()
	map_mesh.build_world_map(campaign)
	cam_rig.configure_bounds(campaign.terrain)

	if GameSession.has_saved_camera:
		cam_rig.reset_to(
			GameSession.saved_camera_focus,
			GameSession.saved_camera_distance,
			GameSession.saved_camera_yaw,
			GameSession.saved_camera_pitch
		)
	else:
		cam_rig.reset_to(campaign.player.pos, 54.0, 0.0)

	_spawn_player_token()

	if GameSession.mode == "campaign_return":
		_apply_battle_return()
		return
	_sync_all_overworld_tokens(0.0)
	_reset_tutorial_camera_baseline()
	hud.tutorial_panel.bind_state(GameSession.tutorial)
	hud.refresh_hud(campaign, cam_rig.focus_xz)
	if campaign.last_load_recovered_from_backup:
		campaign.last_load_recovered_from_backup = false
		hud.show_callout("主存档损坏或缺失，已从备份 (.bak) 恢复进度。", Color(0.98, 0.78, 0.36), 4.8)
	elif GameSession.tutorial.active and GameSession.tutorial.track == "campaign":
		hud.show_callout("新手引导已开启，可按右上角目标熟悉大地图操作。", Color(0.66, 0.96, 0.68), 4.0)
	elif not campaign.welcome_shown:
		# Shown once per campaign (saved), dismissable by clicking the banner
		campaign.welcome_shown = true
		hud.show_callout("右键行军、进城或追击，左键拖拽或 Q/E 旋转视角。（点击关闭 · Esc 战役菜单）", UITheme.GOLD, 8.0)

	if not _showcase:
		_refresh_campaign_bgm(1.5)
	else:
		var init_bgm: String = "crown_triumph" if (hud != null and hud.ending_modal != null and hud.ending_modal.visible) else "campaign_field"
		_play_bgm_context(init_bgm, 1.5)
	_check_pending_campaign_triggers()


func _notification(what: int) -> void:
	# Only a reused scene has a campaign before its first _ready() on this tree entry.
	if what == NOTIFICATION_POST_ENTER_TREE and campaign != null and GameSession.mode == "campaign_return":
		_apply_battle_return()


func _apply_battle_return() -> void:
	_in_battle_transition = false
	campaign.set_battle_size_limit(GameSession.get_battle_size_limit())
	var battle_return: Dictionary = GameSession.consume_battle_return()
	var battle_result: BattleResult = battle_return.get("result") as BattleResult
	var battle_retreated: bool = bool(battle_return.get("retreated", false))
	var battle_won: bool = (not battle_retreated) and battle_result != null and battle_result.winner_team == 0
	GameSession.tutorial.on_return_to_campaign_from_battle(battle_won, battle_retreated)
	_sync_hints_with_tutorial(true)
	var pos_before: Vector2 = campaign.player.pos
	var debrief: Dictionary = campaign.apply_battle_result(battle_result, battle_retreated)
	if bool(debrief.get("regrouped", false)) or campaign.player.pos.distance_to(pos_before) > 8.0:
		cam_rig.snap_focus_to(campaign.player.pos)
	_sync_all_overworld_tokens(0.0)
	_sync_path_visuals()
	_reset_tutorial_camera_baseline()
	map_mesh.refresh_settlement_badges(campaign)
	_try_autosave()
	hud.tutorial_panel.bind_state(GameSession.tutorial)
	hud.refresh_hud(campaign, cam_rig.focus_xz)
	if not debrief.is_empty():
		hud.show_post_battle_debrief(debrief)
	hud.sync_tutorial_overlay()
	if not _showcase:
		_refresh_campaign_bgm(1.5)
	else:
		var ret_bgm: String = "crown_triumph" if (hud != null and hud.ending_modal != null and hud.ending_modal.visible) else "campaign_field"
		_play_bgm_context(ret_bgm, 1.5)


func _setup_environment() -> void:
	var env: Environment = Environment.new()
	var sky: Sky = Sky.new()
	_sky_mat = ProceduralSkyMaterial.new()
	_sky_mat.sky_top_color = Color(0.32, 0.46, 0.62)
	_sky_mat.sky_horizon_color = Color(0.78, 0.75, 0.66)
	_sky_mat.ground_horizon_color = Color(0.28, 0.34, 0.38)
	_sky_mat.ground_bottom_color = Color(0.12, 0.16, 0.20)
	sky.sky_material = _sky_mat

	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.62
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.05
	env.fog_enabled = true
	env.fog_light_color = Color(0.72, 0.72, 0.66)
	env.fog_density = 0.0009
	env.fog_sky_affect = 0.35
	# Diorama depth: contact shadows under miniatures + a gritty, slightly warm illustration grade
	env.ssao_enabled = true
	env.ssao_radius = 1.6
	env.ssao_intensity = 1.8
	env.ssao_power = 1.4
	env.adjustment_enabled = true
	env.adjustment_saturation = 0.94
	env.adjustment_contrast = 1.08

	_world_env = WorldEnvironment.new()
	_world_env.name = "CampaignWorldEnv"
	_world_env.environment = env
	add_child(_world_env)

	_sun_light = DirectionalLight3D.new()
	_sun_light.name = "SunLight"
	_sun_light.light_color = Color(1.0, 0.92, 0.78)
	_sun_light.light_energy = 1.75
	_sun_light.shadow_enabled = true
	_sun_light.shadow_bias = 0.06
	_sun_light.directional_shadow_max_distance = 380.0
	_sun_light.rotation_degrees = Vector3(-36.0, -35.0, 0.0)
	add_child(_sun_light)


func _setup_scene_nodes() -> void:
	map_mesh = CampaignMapMesh.new()
	map_mesh.name = "CampaignMapMesh"
	add_child(map_mesh)

	cam_rig = CampaignCamera.new()
	cam_rig.name = "CampaignCamera"
	add_child(cam_rig)

	_parties_root = Node3D.new()
	_parties_root.name = "PartiesRoot"
	add_child(_parties_root)

	# Glowing waypoint target ring on ground
	_waypoint_ring = MeshInstance3D.new()
	_waypoint_ring.name = "WaypointRing"
	_waypoint_ring.mesh = GroundMarkerKit.flat_ring_mesh()
	_waypoint_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_waypoint_ring.material_override = GroundMarkerKit.make_material(GroundMarkerKit.TEX_STROKE, Color(0.42, 0.26, 0.12, 0.9), 1)
	_waypoint_ring.visible = false
	add_child(_waypoint_ring)

	# Marching route indicator ribbon
	_path_line_mesh = ImmediateMesh.new()
	_path_line_mi = MeshInstance3D.new()
	_path_line_mi.name = "PathLine"
	_path_line_mi.mesh = _path_line_mesh
	_path_line_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Pale snowy/steppe map: route in dark map ink instead of chalk.
	_path_mat = GroundMarkerKit.make_material(GroundMarkerKit.TEX_CHEVRON, Color(0.24, 0.16, 0.10, 0.85), 1)
	add_child(_path_line_mi)

	hud = CampaignHUD.new()
	hud.name = "CampaignHUD"
	add_child(hud)
	hud.pause_toggled.connect(_on_pause_toggled)
	hud.speed_toggled.connect(_on_speed_toggled)
	hud.camp_toggled.connect(_on_camp_toggled)
	hud.stop_rest_requested.connect(_on_stop_rest_requested)
	hud.party_modal_requested.connect(_open_party_modal)
	hud.kingdom_modal_requested.connect(_open_kingdom_modal)
	hud.encyclopedia_requested.connect(_on_encyclopedia_requested)
	hud.character_modal_requested.connect(_open_character_modal)
	hud.focus_player_requested.connect(_focus_on_player)
	hud.save_requested.connect(_on_save_requested)
	hud.save_load_modal_requested.connect(_on_save_load_modal_requested)
	hud.save_to_slot_requested.connect(_on_save_to_slot_requested)
	hud.load_from_slot_requested.connect(_on_load_from_slot_requested)
	hud.delete_save_slot_requested.connect(_on_delete_save_slot_requested)
	hud.tutorial_save_slot_confirmed.connect(_on_tutorial_save_slot_confirmed)
	hud.tutorial_save_formal_confirmed.connect(_on_tutorial_save_formal_confirmed)
	hud.pause_menu_requested.connect(_open_pause_menu)
	hud.battle_size_changed.connect(func(lim: int) -> void:
		if campaign != null:
			campaign.set_battle_size_limit(lim)
	)
	hud.main_menu_requested.connect(_on_main_menu_requested)
	hud.force_main_menu_requested.connect(func() -> void: _on_main_menu_requested(true))
	hud.minimap_clicked.connect(func(xz: Vector2) -> void: cam_rig.focus_on(xz))
	hud.encounter_fight_requested.connect(_on_encounter_fight)
	hud.encounter_auto_requested.connect(_on_encounter_auto_resolve)
	hud.encounter_retreat_requested.connect(_on_encounter_retreat)
	hud.encounter_rearguard_requested.connect(_on_encounter_rearguard)
	hud.join_fight_requested.connect(_on_join_battle_fight)
	hud.join_auto_requested.connect(_on_join_battle_auto_resolve)
	hud.join_decline_requested.connect(_on_join_battle_decline)
	hud.siege_attack_requested.connect(_on_siege_attack_requested)
	hud.siege_lift_requested.connect(_on_siege_lift_requested)
	hud.siege_fight_requested.connect(_on_siege_fight)
	hud.siege_auto_requested.connect(_on_siege_auto)
	hud.siege_quick_resolve_requested.connect(func(siege_id: String) -> void: _on_siege_auto(siege_id))
	hud.settlement_rest_started.connect(_on_settlement_rest_started)
	hud.modal_state_changed.connect(_on_modal_state_changed)
	hud.tutorial_toggle_requested.connect(_on_tutorial_toggle)
	hud.tutorial_helper_requested.connect(_on_tutorial_helper)
	hud.tutorial_finished.connect(_on_tutorial_finished)
	hud.bounty_abandon_requested.connect(_on_bounty_abandon_requested)
	if hud.ending_modal != null:
		hud.ending_modal.finished.connect(_on_ending_modal_finished)
	if hud.hint_card != null:
		hud.hint_card.encyclopedia_requested.connect(_on_hint_encyclopedia_requested)
		hud.hint_card.action_requested.connect(_on_hint_action_requested)
		hud.hint_card.dismissed.connect(_on_hint_dismissed)
		hud.hint_card.muted.connect(_on_hint_muted)
		hud.hint_card.pause_state_requested.connect(_on_hint_pause_state_requested)
	if hud.settlement_modal != null:
		hud.settlement_modal.hint_encyclopedia_requested.connect(_on_hint_encyclopedia_requested)
		hud.settlement_modal.hint_action_requested.connect(_on_hint_action_requested)
		hud.settlement_modal.hint_dismissed.connect(_on_hint_dismissed)
		hud.settlement_modal.hint_muted.connect(_on_hint_muted)
	if hud.pause_menu_modal != null:
		hud.pause_menu_modal.hints_prefs_changed.connect(_on_hints_prefs_changed)


func _on_ending_modal_finished() -> void:
	_refresh_campaign_bgm(1.8)


func _play_bgm_context(context_id: String, fade_sec: float) -> void:
	var tree: SceneTree = get_tree()
	var bgm: Node = tree.root.get_node_or_null("BgmManager") if (tree != null and tree.root != null) else null
	if bgm != null:
		bgm.call("play_context", context_id, fade_sec)


func _play_ui_sfx(cue_id: String, gain_db: float = 0.0) -> void:
	if _showcase:
		return
	var tree: SceneTree = get_tree()
	var ua: Node = tree.root.get_node_or_null("UIAudio") if (tree != null and tree.root != null) else null
	if ua != null:
		ua.call("play_sfx", cue_id, gain_db)


func _resolve_campaign_bgm_context(bgm: Node) -> String:
	if hud != null and hud.ending_modal != null and hud.ending_modal.visible:
		return "crown_triumph"
	if hud != null and hud.lord_dialogue_modal != null and hud.lord_dialogue_modal.visible:
		return "court_diplomacy"
	if hud != null and hud.settlement_modal != null and hud.settlement_modal.visible:
		if _active_settlement_kind == "town":
			return "town_tavern"
		if _active_settlement_kind == "village":
			return "village_peace"
		if _active_settlement_kind == "castle":
			return "court_diplomacy"
		return "town_tavern"
	if campaign == null or campaign.player == null:
		return "campaign_field"
	var at_war_or_siege: bool = false
	if campaign.sieges != null and not campaign.sieges.get_player_siege(campaign).is_empty():
		at_war_or_siege = true
	elif campaign.diplomacy != null and not campaign.diplomacy.player_liege.is_empty():
		at_war_or_siege = not campaign.diplomacy.get_enemies(campaign.diplomacy.player_liege).is_empty()
	if at_war_or_siege and bgm != null and bool(bgm.call("has_dedicated_track", "campaign_war")):
		return "campaign_war"
	var hr: float = fposmod(campaign.campaign_hours, 24.0)
	if (hr < 5.5 or hr >= 20.5) and bgm != null and bool(bgm.call("has_dedicated_track", "campaign_night")):
		return "campaign_night"
	if campaign.terrain != null:
		var region_fid: String = campaign.terrain.get_region_faction(campaign.player.pos.x, campaign.player.pos.y)
		if not region_fid.is_empty():
			return "region_" + region_fid
	return "campaign_field"


func _refresh_campaign_bgm(fade_sec: float = 1.6) -> void:
	if _showcase:
		return
	var tree: SceneTree = get_tree()
	var bgm: Node = tree.root.get_node_or_null("BgmManager") if (tree != null and tree.root != null) else null
	if bgm == null:
		return
	var ctx: String = _resolve_campaign_bgm_context(bgm)
	bgm.call("play_context", ctx, fade_sec)


func _preload_unit_textures() -> void:
	_unit_textures.clear()
	for uid in campaign.registry.get_all_unit_ids():
		var udef: Dictionary = campaign.registry.get_unit(uid)
		var spath: String = String(udef.get("sprite_path", ""))
		var tex: Texture2D = ViewAssetUtils.load_texture(spath) if not spath.is_empty() else null
		if tex != null:
			_unit_textures[uid] = tex


func _process(delta: float) -> void:
	if campaign == null or campaign.player == null:
		return
	var modal_open: bool = hud.is_any_modal_open()
	var full_modal_open: bool = hud.is_full_screen_modal_open()
	cam_rig.input_enabled = not modal_open and not _showcase
	if _space_camp_held and not Input.is_physical_key_pressed(KEY_SPACE):
		_space_camp_held = false
		campaign.set_waiting_in_camp(false)

	if not modal_open:
		campaign.step(delta)
		_check_pending_campaign_triggers()
		if not _showcase:
			_poll_tutorial_camera_action()
			_update_idle_hint_tracker(delta)
			_bgm_refresh_timer += delta
			if _bgm_refresh_timer >= 1.5:
				_bgm_refresh_timer = 0.0
				_refresh_campaign_bgm(2.2)
	elif hud.hint_card != null and hud.hint_card.is_expanded():
		hud.hint_card.collapse_to_bookmark()

	_poll_contextual_hints(hud.is_any_modal_open())

	_anim_clock += delta * (campaign.time_speed if campaign.is_time_flowing() else 0.35)
	if not full_modal_open:
		_update_day_night_lighting()
		_sync_all_overworld_tokens(delta)
		_sync_path_visuals(delta)

	if _was_full_screen_modal_open and not full_modal_open:
		_hud_timer = 0.0
		hud.refresh_hud(campaign, cam_rig.focus_xz)
		map_mesh.refresh_settlement_badges(campaign)
		_update_settlement_hover()
	elif not full_modal_open:
		_hud_timer += delta
		if _hud_timer >= HUD_REFRESH_INTERVAL:
			_hud_timer = 0.0
			hud.refresh_hud(campaign, cam_rig.focus_xz)
			map_mesh.refresh_settlement_badges(campaign)
			_update_settlement_hover()
	_was_full_screen_modal_open = full_modal_open
	hud.update_siege_markers(cam_rig.camera, campaign.terrain)


func _update_settlement_hover() -> void:
	var vp: Viewport = get_viewport()
	var cursor: Vector2 = showcase_pointer if _showcase else vp.get_mouse_position()
	var hovered: CampaignSettlement = null
	if _showcase:
		if not hud.is_any_modal_open() and vp.get_visible_rect().has_point(cursor):
			hovered = _pick_settlement_near_screen_scored(cursor, 28.0).get("target") as CampaignSettlement
		hud.update_settlement_hover(campaign, hovered, cursor)
		return
	if not hud.is_any_modal_open() and vp.gui_get_hovered_control() == null and vp.get_visible_rect().has_point(cursor) \
		and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) and not Input.is_mouse_button_pressed(MOUSE_BUTTON_MIDDLE):
		hovered = _pick_settlement_near_screen_scored(cursor, 28.0).get("target") as CampaignSettlement
	if _encyclopedia_pointer_captured and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		_encyclopedia_pointer_captured = false
	hud.update_settlement_hover(campaign, hovered, cursor)


func _input(event: InputEvent) -> void:
	if _showcase:
		return
	if _encyclopedia_pointer_captured and event is InputEventMouseButton:
		var mouse: InputEventMouseButton = event as InputEventMouseButton
		if mouse.button_index == MOUSE_BUTTON_LEFT and not mouse.pressed:
			_encyclopedia_pointer_captured = false
			get_viewport().set_input_as_handled()
			return
	# Always release hold-to-camp even if a modal opened (e.g., ambush) while Space was held
	if _space_camp_held and event is InputEventKey:
		var kev: InputEventKey = event as InputEventKey
		if kev.keycode == KEY_SPACE and not kev.pressed:
			_space_camp_held = false
			if campaign != null:
				campaign.set_waiting_in_camp(false)


func _is_text_input_focused() -> bool:
	var vp: Viewport = get_viewport()
	if vp == null:
		return false
	var focus_owner: Control = vp.gui_get_focus_owner()
	if focus_owner is LineEdit or focus_owner is TextEdit:
		return true
	if hud.encyclopedia_modal != null and hud.encyclopedia_modal.visible and hud.encyclopedia_modal.is_text_input_focused():
		return true
	if hud.save_load_modal != null and hud.save_load_modal.visible and hud.save_load_modal.is_text_input_focused():
		return true
	return false


func _can_use_management_hotkeys() -> bool:
	return not hud.are_management_screens_blocked()


func _is_debrief_only_blocking_modal() -> bool:
	return (
		hud.is_debrief_open()
		and not hud.encyclopedia_modal.visible
		and not (hud.settlement_modal != null and hud.settlement_modal.visible)
		and not (hud.lord_dialogue_modal != null and hud.lord_dialogue_modal.visible)
		and not (hud.battle_group_modal != null and hud.battle_group_modal.visible)
		and not (hud.ending_modal != null and hud.ending_modal.visible)
		and not (hud.pause_menu_modal != null and hud.pause_menu_modal.visible)
		and not (hud.save_load_modal != null and hud.save_load_modal.visible)
		and not hud.is_save_confirm_open()
	)


func _unhandled_input(event: InputEvent) -> void:
	if campaign == null or campaign.player == null or _showcase:
		return

	if event is InputEventKey:
		var kev: InputEventKey = event as InputEventKey
		if kev.keycode == KEY_SPACE and not hud.is_any_modal_open() and not _is_text_input_focused():
			if kev.pressed and not kev.echo:
				_space_camp_held = true
				campaign.set_waiting_in_camp(true)
				campaign.time_paused = false
				hud.refresh_hud(campaign, cam_rig.focus_xz)
			elif not kev.pressed and _space_camp_held:
				_space_camp_held = false
				campaign.set_waiting_in_camp(false)
				hud.refresh_hud(campaign, cam_rig.focus_xz)
			return
		if not kev.pressed or kev.echo:
			return
		# Esc always follows visual Z-order: confirm/save -> top overlay (encyclopedia/ending) -> pause menu -> active modals/hints -> open pause menu.
		if kev.keycode == KEY_ESCAPE:
			if hud.is_save_confirm_open():
				hud.close_tutorial_save_confirm()
			elif hud.save_load_modal != null and hud.save_load_modal.visible:
				hud.save_load_modal.close_modal()
			elif hud.encyclopedia_modal.visible:
				hud.encyclopedia_modal.close_modal()
			elif hud.ending_modal.visible:
				hud.ending_modal.continue_campaign()
			elif hud.pause_menu_modal != null and hud.pause_menu_modal.visible:
				hud.pause_menu_modal.handle_escape()
			elif hud.is_controls_hint_open():
				hud.close_controls_hint()
			elif hud.lord_dialogue_modal.visible:
				hud.lord_dialogue_modal.close_modal()
			elif hud.party_modal.visible:
				hud.party_modal.close_modal()
			elif hud.character_modal.visible:
				hud.character_modal.close_modal()
			elif hud.kingdom_modal.visible:
				hud.kingdom_modal.close_modal()
			elif hud.settlement_modal.visible:
				hud.settlement_modal.close_modal()
			elif hud.battle_group_modal.is_siege_assault_open():
				hud.battle_group_modal.close_modal()
			elif hud.is_debrief_open():
				hud.close_debrief()
			elif not hud.is_any_modal_open():
				hud.dismiss_callout()
				_open_pause_menu()
			get_viewport().set_input_as_handled()
			return

		if _is_text_input_focused():
			return
		if hud.ending_modal.visible or (hud.pause_menu_modal != null and hud.pause_menu_modal.visible) or (hud.save_load_modal != null and hud.save_load_modal.visible) or hud.is_save_confirm_open():
			return

		var plain_key: bool = not kev.alt_pressed and not kev.ctrl_pressed and not kev.meta_pressed
		match kev.keycode:
			KEY_P:
				if plain_key:
					if hud.party_modal.visible and not hud.encyclopedia_modal.visible:
						hud.party_modal.close_modal()
					elif _is_debrief_only_blocking_modal():
						hud.close_debrief()
						hud.switch_management_screen(CampaignTopNav.TAB_PARTY)
					elif _can_use_management_hotkeys():
						hud.switch_management_screen(CampaignTopNav.TAB_PARTY)
					get_viewport().set_input_as_handled()
			KEY_C:
				if plain_key:
					if hud.character_modal.visible and not hud.encyclopedia_modal.visible:
						hud.character_modal.close_modal()
					elif _is_debrief_only_blocking_modal():
						hud.close_debrief()
						hud.switch_management_screen(CampaignTopNav.TAB_CHARACTER)
					elif _can_use_management_hotkeys():
						hud.switch_management_screen(CampaignTopNav.TAB_CHARACTER)
					get_viewport().set_input_as_handled()
			KEY_K:
				if plain_key:
					if hud.kingdom_modal.visible and not hud.encyclopedia_modal.visible and hud.kingdom_modal.current_tab() != CampaignKingdomModal.TAB_JOURNAL:
						hud.kingdom_modal.close_modal()
					elif _can_use_management_hotkeys():
						hud.switch_management_screen(CampaignTopNav.TAB_KINGDOM)
					get_viewport().set_input_as_handled()
			KEY_J:
				if plain_key:
					if hud.kingdom_modal.visible and not hud.encyclopedia_modal.visible and hud.kingdom_modal.current_tab() == CampaignKingdomModal.TAB_JOURNAL:
						hud.kingdom_modal.close_modal()
					elif _can_use_management_hotkeys():
						hud.switch_management_screen(CampaignTopNav.TAB_JOURNAL)
					get_viewport().set_input_as_handled()
			KEY_N:
				if plain_key:
					if hud.encyclopedia_modal.visible:
						hud.encyclopedia_modal.close_modal()
					elif not hud.is_any_modal_open():
						hud.switch_management_screen(CampaignTopNav.TAB_ENCYCLOPEDIA)
					get_viewport().set_input_as_handled()
			KEY_F:
				if plain_key and not hud.is_any_modal_open():
					_focus_on_player()
			KEY_F5:
				if not hud.is_any_modal_open():
					_on_save_requested()
			KEY_H:
				if plain_key and not hud.is_any_modal_open():
					hud.toggle_controls_hint()

	if hud.is_any_modal_open():
		return

	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.alt_pressed:
			cam_rig.consume_lmb_map_click()
			if mb.pressed:
				_encyclopedia_pointer_captured = true
				_open_map_encyclopedia(mb.position)
			get_viewport().set_input_as_handled()
			return
		if mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			_handle_order_click(mb.position, mb.ctrl_pressed, mb.alt_pressed)
		elif mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed:
			# Short left-click that began on the map (not HUD) without rotating drag stops the warband cleanly
			if cam_rig.consume_lmb_map_click():
				campaign.stop_player()
				campaign.set_waiting_in_camp(false)
				campaign.stop_resting()


func _handle_order_click(screen_pos: Vector2, force_attack: bool = false, parley: bool = false) -> void:
	# Closest screen-space hit among spotted battles, bandits, allies, and settlements,
	# with a gentle priority bias toward active battles/bandits when overlapping tightly.
	var vision_r: float = campaign.get_player_vision_radius()
	var battle_hit: Dictionary = _pick_overworld_battle_near_screen_scored(screen_pos, 48.0, vision_r)
	var bandit_hit: Dictionary = _pick_bandit_near_screen_scored(screen_pos, 42.0, vision_r)
	var ally_hit: Dictionary = _pick_friendly_party_near_screen_scored(screen_pos, 42.0, vision_r)
	var settle_hit: Dictionary = _pick_settlement_near_screen_scored(screen_pos, 46.0)

	var best_kind: String = ""
	var best_score: float = INF
	if battle_hit["target"] != null:
		var sc_ob: float = float(battle_hit["dist"]) - 12.0
		if sc_ob < best_score:
			best_score = sc_ob
			best_kind = "battle"
	if bandit_hit["target"] != null:
		var sc_b: float = float(bandit_hit["dist"]) - 6.0
		if sc_b < best_score:
			best_score = sc_b
			best_kind = "bandit"
	if settle_hit["target"] != null:
		# Settlements take priority over non-fighting friendly parties passing near the gates
		var sc_s: float = float(settle_hit["dist"]) - 2.0
		var fort: CampaignSettlement = settle_hit["target"] as CampaignSettlement
		var siege: Dictionary = campaign.sieges.get_for_settlement(fort.id)
		if not force_attack and siege.get("attacker_faction", "") == campaign.diplomacy.player_liege and not siege.is_empty():
			sc_s -= 8.0
		if sc_s < best_score:
			best_score = sc_s
			best_kind = "settlement"
	if ally_hit["target"] != null:
		var ally_p: CampaignParty = ally_hit["target"] as CampaignParty
		var sc_a: float = float(ally_hit["dist"]) - (8.0 if ally_p.is_in_overworld_battle() else 0.0)
		if sc_a < best_score:
			best_score = sc_a
			best_kind = "ally"

	if best_kind == "battle":
		var picked_battle: OverworldBattle = battle_hit["target"] as OverworldBattle
		campaign.order_join_overworld_battle(picked_battle.id)
		_play_ui_sfx("sfx_map_march_order")
		_report_tutorial_action("camp_march")
		hud.show_callout("赶往助战：%s" % picked_battle.label_zh, Color(1.0, 0.78, 0.34), 2.4)
		_check_pending_campaign_triggers()
		return

	if best_kind == "bandit":
		var picked_bandit: CampaignParty = bandit_hit["target"] as CampaignParty
		if picked_bandit.is_in_overworld_battle():
			if not campaign.player.has_combat_capable_forces():
				hud.show_callout("战团无可战兵力且将领均在重伤休养，请先回城休整。", UITheme.ACCENT_BAD, 3.0)
				return
			campaign.order_join_overworld_battle(picked_bandit.active_battle_id)
			_play_ui_sfx("sfx_map_march_order")
			hud.show_callout("赶往拦截交战中的 %s" % picked_bandit.name_zh, Color(1.0, 0.78, 0.34), 2.2)
		else:
			var ir_b: Dictionary = campaign.order_intercept_party(picked_bandit.id, true)
			if not bool(ir_b.get("ok", false)):
				hud.show_callout(String(ir_b.get("reason", "当前无法出击，请先前往城镇休整")), UITheme.ACCENT_BAD, 3.0)
				return
			_play_ui_sfx("sfx_map_march_order")
			hud.show_callout("追击拦截：%s（%d 人）" % [picked_bandit.name_zh, picked_bandit.get_total_troops()], Color(0.98, 0.72, 0.36), 2.0)
		_check_pending_campaign_triggers()
		_report_tutorial_action("camp_march")
		return

	if best_kind == "ally":
		var picked_ally: CampaignParty = ally_hit["target"] as CampaignParty
		if picked_ally.is_in_overworld_battle():
			if not campaign.player.has_combat_capable_forces():
				hud.show_callout("战团无可战兵力且将领均在重伤休养，请先回城休整。", UITheme.ACCENT_BAD, 3.0)
				return
			campaign.order_join_overworld_battle(picked_ally.active_battle_id)
			_report_tutorial_action("camp_march")
			hud.show_callout("前往支援 %s" % picked_ally.name_zh, Color(0.58, 0.94, 0.86), 2.4)
			_check_pending_campaign_triggers()
			return
		# Hostile lord / caravan (or Ctrl+right-click on a neutral): intercept and attack
		var hostile_p: bool = campaign.is_party_hostile_to_player(picked_ally)
		if picked_ally.kind == "lord" and not force_attack and (parley or (not hostile_p and not campaign.is_tutorial_campaign)):
			var audience: Dictionary = campaign.order_talk_to_lord(picked_ally.id)
			if bool(audience["ok"]):
				if not bool(audience["arrived"]):
					hud.show_callout("前往与%s交谈" % picked_ally.name_zh.trim_suffix("的部队"), UITheme.GOLD, 2.2)
				_check_pending_campaign_triggers()
			else:
				hud.show_callout(String(audience["reason_zh"]), UITheme.GOLD, 2.2)
			return
		if hostile_p or force_attack:
			var ir: Dictionary = campaign.order_intercept_party(picked_ally.id, force_attack)
			if bool(ir.get("ok", false)) and not bool(ir.get("needs_force", false)):
				hud.show_callout("⚔ 截击：%s（%d 人）%s" % [
					picked_ally.name_zh, picked_ally.get_total_troops() + picked_ally.get_living_heroes().size(),
					"" if hostile_p else "（强攻中立方）"
				], Color(1.0, 0.52, 0.40), 2.4)
				_report_tutorial_action("camp_march")
				_check_pending_campaign_triggers()
				return
			hud.show_callout(String(ir.get("reason", "无法攻击该目标")), Color(1.0, 0.70, 0.45), 3.2)
			if hostile_p:
				return
		campaign.order_follow_party(picked_ally.id)
		_report_tutorial_action("camp_march")
		var fdef: Dictionary = campaign.registry.get_faction(picked_ally.faction_id)
		var fname: String = String(fdef.get("name_zh", picked_ally.faction_id))
		var rel: int = campaign.get_faction_relation(picked_ally.faction_id)
		if picked_ally.kind == "lord":
			var st_zh: String = String({
				"hunt": "追剿盗匪中", "replenish": "回城补员中", "siege_march": "正赶往围城",
				"besiege": "在围城营地", "relieve": "正赶往解围", "defend": "驻守城防",
			}.get(picked_ally.ai_state, "巡防领地中"))
			hud.show_callout("▲ 跟随 %s [%s · 关系 %+d] — 兵力 %d 人（%s）%s" % [
				picked_ally.name_zh, fname, rel, picked_ally.get_total_troops() + picked_ally.get_living_heroes().size(), st_zh,
				"" if picked_ally.faction_id == campaign.diplomacy.player_liege else "  · Ctrl+右键 强行攻击"
			], Color(0.76, 0.90, 0.98), 3.0)
		else:
			var dst: CampaignSettlement = campaign.get_settlement(picked_ally.caravan_dest_id)
			var dst_s: String = ("前往 %s" % dst.name_zh) if dst != null else "商路途中"
			var cargo_n: int = picked_ally.get_total_cargo_units(campaign.item_catalog)
			hud.show_callout("◆ 护送跟随 %s [%s · 关系 %+d] — 护卫 %d 人 · 载货 %d 份（%s）" % [
				picked_ally.name_zh, fname, rel, picked_ally.get_total_troops(), cargo_n, dst_s
			], Color(0.98, 0.90, 0.62), 3.0)
		return

	if best_kind == "settlement":
		var picked_settlement: CampaignSettlement = settle_hit["target"] as CampaignSettlement
		campaign.order_interact_settlement(picked_settlement.id)
		_play_ui_sfx("sfx_map_march_order")
		_report_tutorial_action("camp_march")
		_check_pending_campaign_triggers()
		return

	# 5. Check click on any of the 7 outdoor historical landmarks
	var lm_hit: Dictionary = _pick_landmark_near_screen(screen_pos, 32.0)
	if not lm_hit.is_empty():
		var lm_name: String = String(lm_hit.get("name_zh", ""))
		var lm_year: String = String(lm_hit.get("year_zh", ""))
		var lm_desc: String = String(lm_hit.get("desc_zh", ""))
		var lm_pos: Vector2 = lm_hit.get("pos", Vector2.ZERO)
		hud.show_callout("★ %s [%s] — %s" % [lm_name, lm_year, lm_desc], Color(0.96, 0.86, 0.56), 4.2)
		campaign.order_move_to(lm_pos)
		_play_ui_sfx("sfx_map_march_order")
		_report_tutorial_action("camp_march")
		return

	# 6. Otherwise raycast to 3D continental ground (snap to settlement if click lands on its miniature footprint)
	var hit: Dictionary = cam_rig.screen_to_ground(screen_pos)
	if bool(hit.get("hit", false)):
		var hit_pos: Vector3 = hit["pos"] as Vector3
		var target_xz: Vector2 = Vector2(hit_pos.x, hit_pos.z)
		var foot_s: CampaignSettlement = _find_settlement_at_footprint(target_xz)
		if foot_s != null:
			campaign.order_interact_settlement(foot_s.id)
			_play_ui_sfx("sfx_map_march_order")
			_report_tutorial_action("camp_march")
			_check_pending_campaign_triggers()
			return
		if campaign.terrain.is_in_sea(target_xz.x, target_xz.y):
			hud.show_callout("海域无法通行。", Color(0.65, 0.82, 0.96), 1.6)
			return
		var blk: int = campaign.terrain.get_block_reason(target_xz.x, target_xz.y)
		if blk == CampaignTerrain.BLOCK_MOUNTAIN:
			hud.show_callout("山脉阻挡，已改道绕行隘口。", Color(0.90, 0.80, 0.62), 2.0)
		elif blk == CampaignTerrain.BLOCK_RIVER:
			hud.show_callout("大河阻隔，已改道前往桥梁或渡口。", Color(0.66, 0.86, 0.96), 2.0)
		elif blk == CampaignTerrain.BLOCK_LAKE:
			hud.show_callout("湖泊阻挡，已规划绕行路线。", Color(0.66, 0.86, 0.96), 2.0)
		campaign.order_move_to(target_xz)
		_play_ui_sfx("sfx_map_march_order")
		_report_tutorial_action("camp_march")


func _pick_landmark_near_screen(screen_pos: Vector2, max_px: float) -> Dictionary:
	if cam_rig == null or cam_rig.camera == null or campaign == null:
		return {}
	var best: Dictionary = {}
	var best_d: float = max_px
	for lm_var in campaign.terrain.landmarks:
		var lm: Dictionary = lm_var as Dictionary
		var lpos: Vector2 = lm.get("pos", Vector2.ZERO)
		var wpos: Vector3 = Vector3(lpos.x, campaign.terrain.get_height(lpos.x, lpos.y) + 2.0, lpos.y)
		if cam_rig.camera.is_position_behind(wpos):
			continue
		var spos: Vector2 = cam_rig.camera.unproject_position(wpos)
		var d: float = spos.distance_to(screen_pos)
		if d < best_d:
			best_d = d
			best = lm
	return best


func _check_pending_campaign_triggers() -> void:
	if hud.is_any_modal_open():
		return
	if not campaign.crown.ending.is_empty() and not campaign.crown.ending_seen:
		hud.dismiss_callout()
		hud.ending_modal.present(campaign)
		_play_bgm_context("crown_triumph", 1.4)
		return
	if not campaign.pending_join_battle_id.is_empty():
		var ob: OverworldBattle = campaign.get_overworld_battle(campaign.pending_join_battle_id)
		if ob != null:
			hud.battle_group_modal.open_join_battle(campaign, ob, _unit_textures)
			hud.sync_tutorial_overlay()
			return
		campaign.pending_join_battle_id = ""
	if not campaign.pending_encounter_bandit_id.is_empty():
		var b: CampaignParty = campaign.get_ai_party(campaign.pending_encounter_bandit_id)
		if b != null:
			hud.battle_group_modal.open_encounter(campaign, b, _unit_textures)
			_report_tutorial_action("camp_intercept")
			hud.sync_tutorial_overlay()
			return
		campaign.pending_encounter_bandit_id = ""
	if not campaign.lord_relations.pending_lord_id.is_empty():
		var lord: CampaignParty = campaign.get_lord(campaign.lord_relations.pending_lord_id)
		campaign.lord_relations.pending_lord_id = ""
		if lord != null and lord.is_active_on_map():
			hud.dismiss_callout()
			hud.lord_dialogue_modal.open_for_lord(campaign, lord, _unit_textures)
			_refresh_campaign_bgm(1.4)
			return
	if not campaign.pending_settlement_id.is_empty():
		var s: CampaignSettlement = campaign.get_settlement(campaign.pending_settlement_id)
		campaign.pending_settlement_id = ""
		if s != null:
			_active_settlement_kind = s.kind
			campaign.notify_settlement_entered(s.id)
			hud.settlement_modal.open_for_settlement(campaign, s, _unit_textures)
			_refresh_campaign_bgm(1.4)
			_report_tutorial_action("camp_settlement")
			hud.sync_tutorial_overlay()


func _screen_dist_to_vertical_span(world_xz: Vector2, low_y: float, high_y: float, screen_pos: Vector2) -> float:
	## Measures screen-space distance to the vertical 3D column spanning from base to floating nameplate,
	## so clicking a party/settlement's base, miniature body, OR floating Label3D always registers at any zoom.
	var p_low: Vector3 = Vector3(world_xz.x, low_y, world_xz.y)
	var p_high: Vector3 = Vector3(world_xz.x, high_y, world_xz.y)
	var behind_low: bool = cam_rig.camera.is_position_behind(p_low)
	var behind_high: bool = cam_rig.camera.is_position_behind(p_high)
	if behind_low and behind_high:
		return INF
	if behind_low:
		return cam_rig.camera.unproject_position(p_high).distance_to(screen_pos)
	if behind_high:
		return cam_rig.camera.unproject_position(p_low).distance_to(screen_pos)
	var s_low: Vector2 = cam_rig.camera.unproject_position(p_low)
	var s_high: Vector2 = cam_rig.camera.unproject_position(p_high)
	return Geometry2D.get_closest_point_to_segment(screen_pos, s_low, s_high).distance_to(screen_pos)


func _find_settlement_at_footprint(world_xz: Vector2) -> CampaignSettlement:
	var best: CampaignSettlement = null
	var best_d2: float = INF
	for s in campaign.settlements:
		var r: float = 4.4 if s.kind == "town" else (3.5 if s.kind == "castle" else 2.8)
		var d2: float = world_xz.distance_squared_to(s.pos)
		if d2 <= r * r and d2 < best_d2:
			best_d2 = d2
			best = s
	return best


func _pick_overworld_battle_near_screen_scored(screen_pos: Vector2, max_px: float, vision_radius_override: float = -1.0) -> Dictionary:
	var best: OverworldBattle = null
	var best_d: float = max_px
	for ob in campaign.overworld_battles:
		if not campaign.is_battle_spotted(ob, vision_radius_override):
			continue
		var gy: float = campaign.terrain.get_height(ob.pos.x, ob.pos.y)
		var d: float = _screen_dist_to_vertical_span(ob.pos, gy + 0.5, gy + 5.5, screen_pos)
		if d < best_d:
			best_d = d
			best = ob
	return {"target": best, "dist": best_d}


func _pick_friendly_party_near_screen_scored(screen_pos: Vector2, max_px: float, vision_radius_override: float = -1.0) -> Dictionary:
	var best: CampaignParty = null
	var best_d: float = max_px
	for l in campaign.lords:
		if not l.is_active_on_map() or l.rest_timer_hours > 0.0 or not campaign.is_party_spotted(l, vision_radius_override):
			continue
		var gy: float = campaign.terrain.get_height(l.pos.x, l.pos.y)
		var d: float = _screen_dist_to_vertical_span(l.pos, gy + 0.4, gy + 4.9, screen_pos)
		if d < best_d:
			best_d = d
			best = l
	for c in campaign.caravans:
		if not c.is_active_on_map() or c.rest_timer_hours > 0.0 or not campaign.is_party_spotted(c, vision_radius_override):
			continue
		var gy_c: float = campaign.terrain.get_height(c.pos.x, c.pos.y)
		var d_c: float = _screen_dist_to_vertical_span(c.pos, gy_c + 0.4, gy_c + 4.5, screen_pos)
		if d_c < best_d:
			best_d = d_c
			best = c
	return {"target": best, "dist": best_d}


func _pick_bandit_near_screen_scored(screen_pos: Vector2, max_px: float, vision_radius_override: float = -1.0) -> Dictionary:
	var best: CampaignParty = null
	var best_d: float = max_px
	for b in campaign.bandits:
		if not campaign.is_bandit_spotted(b, vision_radius_override):
			continue
		var gy: float = campaign.terrain.get_height(b.pos.x, b.pos.y)
		var d: float = _screen_dist_to_vertical_span(b.pos, gy + 0.4, gy + 4.5, screen_pos)
		if d < best_d:
			best_d = d
			best = b
	return {"target": best, "dist": best_d}


func _pick_settlement_near_screen_scored(screen_pos: Vector2, max_px: float) -> Dictionary:
	var best: CampaignSettlement = null
	var best_d: float = max_px
	for s in campaign.settlements:
		var gy: float = campaign.terrain.get_height(s.pos.x, s.pos.y)
		var top_y: float = 6.3 if s.kind == "town" else (6.1 if s.kind == "castle" else 4.4)
		var d: float = _screen_dist_to_vertical_span(s.pos, gy + 0.4, gy + top_y, screen_pos)
		if d < best_d:
			best_d = d
			best = s
	return {"target": best, "dist": best_d}


# =========================================================================
# 3D Party Tokens, Waypoint & Day/Night Lighting
# =========================================================================

func _spawn_player_token() -> void:
	if _player_token.has("root") and is_instance_valid(_player_token["root"]):
		(_player_token["root"] as Node).queue_free()
	var token: Dictionary = _create_party_token_node(campaign.player, true)
	_player_token = token


func _get_token_base_mesh(is_player: bool, is_lord: bool) -> CylinderMesh:
	if is_player:
		if _token_mesh_player == null:
			_token_mesh_player = CylinderMesh.new()
			_token_mesh_player.top_radius = 1.45
			_token_mesh_player.bottom_radius = 1.60
			_token_mesh_player.height = 0.28
			_token_mesh_player.radial_segments = 16
		return _token_mesh_player
	if is_lord:
		if _token_mesh_lord == null:
			_token_mesh_lord = CylinderMesh.new()
			_token_mesh_lord.top_radius = 1.34
			_token_mesh_lord.bottom_radius = 1.48
			_token_mesh_lord.height = 0.28
			_token_mesh_lord.radial_segments = 16
		return _token_mesh_lord
	if _token_mesh_other == null:
		_token_mesh_other = CylinderMesh.new()
		_token_mesh_other.top_radius = 1.15
		_token_mesh_other.bottom_radius = 1.28
		_token_mesh_other.height = 0.28
		_token_mesh_other.radial_segments = 16
	return _token_mesh_other


func _get_faction_label_color(faction_id: String) -> Color:
	if _faction_sec_colors.has(faction_id):
		return _faction_sec_colors[faction_id] as Color
	var fdef: Dictionary = campaign.registry.get_faction(faction_id)
	var c: Color = Color.from_string(String(fdef.get("secondary_color", "#D4A338")), UITheme.GOLD).lightened(0.18)
	_faction_sec_colors[faction_id] = c
	return c


func _create_party_token_node(party: CampaignParty, is_player: bool) -> Dictionary:
	var root: Node3D = Node3D.new()
	root.name = "Token_" + party.id
	_parties_root.add_child(root)

	# Tabletop brass/iron miniature base disc (shared mesh across 100+ tokens)
	var base: MeshInstance3D = MeshInstance3D.new()
	var is_lord_p: bool = (party.kind == "lord")
	base.mesh = _get_token_base_mesh(is_player, is_lord_p)
	base.position = Vector3(0.0, 0.14, 0.0)
	var bmat: StandardMaterial3D = StandardMaterial3D.new()
	# Painted wooden base (matte, desaturated faction tint) rather than glossy coloured plastic.
	bmat.albedo_color = _token_base_color(party, is_player)
	bmat.albedo_texture = ViewAssetUtils.load_texture(PaintedPanelStyle.GRAIN_PATH)
	bmat.metallic = 0.0
	bmat.roughness = 1.0
	base.material_override = bmat
	root.add_child(base)

	# Billboard hand-painted miniature soldier sprite
	var sp: Sprite3D = Sprite3D.new()
	var lead_uid: String = party.get_leader_unit_id(campaign.registry)
	var tex: Texture2D = _unit_textures.get(lead_uid, null) as Texture2D
	sp.texture = tex
	sp.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	sp.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
	sp.alpha_scissor_threshold = 0.4
	sp.centered = false
	var target_h: float = 3.8 if is_player else (3.55 if is_lord_p else 3.1)
	if tex != null and tex.get_height() > 0:
		sp.pixel_size = target_h / float(tex.get_height())
		sp.offset = Vector2(-float(tex.get_width()) * 0.5, 0.0)
	sp.position = Vector3(0.0, 0.26, 0.0)
	root.add_child(sp)

	# Floating Label3D nameplate
	var lbl: Label3D = Label3D.new()
	lbl.position = Vector3(0.0, target_h + 1.25, 0.0)
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.no_depth_test = true
	lbl.fixed_size = true # screen-space: ≈16 / 13 px regardless of zoom
	lbl.pixel_size = 0.00038 if is_player else 0.00039
	lbl.font_size = 38 if is_player else 30
	lbl.outline_size = 8
	lbl.outline_modulate = Color(0.06, 0.05, 0.04, 0.95)
	lbl.modulate = Color(1.0, 0.90, 0.46) if is_player else Color(0.95, 0.85, 0.78)
	if not is_player:
		lbl.visibility_range_end = 115.0
		lbl.visibility_range_end_margin = 16.0
		lbl.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	root.add_child(lbl)

	return {
		"root": root,
		"sprite": sp,
		"label": lbl,
		"base_material": bmat,
		"color_hex": party.color_hex,
		"lead_uid": lead_uid,
	}


static func _token_base_color(party: CampaignParty, is_player: bool) -> Color:
	var fallback: Color = Color(0.62, 0.48, 0.24) if is_player else Color(0.50, 0.38, 0.34)
	var color: Color = Color.from_string(party.color_hex, fallback)
	var max_s: float = 0.68 if is_player else (0.55 if party.kind == "lord" else 0.45)
	var v_mult: float = 0.92 if is_player else 0.85
	var v_min: float = 0.24 if is_player else 0.20
	var v_max: float = 0.78 if is_player else 0.68
	return Color.from_hsv(color.h, minf(color.s, max_s), clampf(color.v * v_mult, v_min, v_max))


static func _sync_token_base_color(party: CampaignParty, token: Dictionary, is_player: bool = false) -> bool:
	if String(token["color_hex"]) == party.color_hex:
		return false
	token["color_hex"] = party.color_hex
	var material: StandardMaterial3D = token["base_material"] as StandardMaterial3D
	material.albedo_color = _token_base_color(party, is_player)
	return true


func _sync_player_token(_delta: float, refresh_meta: bool = true) -> void:
	if _player_token.is_empty():
		return
	var p: CampaignParty = campaign.player
	if _sync_token_base_color(p, _player_token, true):
		_faction_sec_colors.erase(CampaignCrown.REALM_ID)
	var root: Node3D = _player_token["root"] as Node3D
	var sp: Sprite3D = _player_token["sprite"] as Sprite3D
	var lbl: Label3D = _player_token["label"] as Label3D

	var gy: float = campaign.terrain.get_height(p.pos.x, p.pos.y)
	var bob: float = absf(sin(_anim_clock * 9.0)) * 0.32 if p.is_moving else 0.0
	root.position = Vector3(p.pos.x, gy, p.pos.y)
	sp.position.y = 0.26 + bob
	var cam_right_xz: Vector2 = Vector2(cos(cam_rig.yaw_rad), -sin(cam_rig.yaw_rad))
	var screen_dx: float = p.facing.dot(cam_right_xz)
	if absf(screen_dx) > 0.08:
		sp.flip_h = screen_dx < 0.0

	var lead_uid: String = p.get_leader_unit_id(campaign.registry)
	if lead_uid != String(_player_token.get("lead_uid", "")):
		_player_token["lead_uid"] = lead_uid
		var tex: Texture2D = _unit_textures.get(lead_uid, null) as Texture2D
		if tex != null and tex.get_height() > 0:
			sp.texture = tex
			sp.pixel_size = 3.8 / float(tex.get_height())
			sp.offset = Vector2(-float(tex.get_width()) * 0.5, 0.0)

	if refresh_meta or lbl.text.is_empty():
		var status_tag: String = " [休养]" if not campaign.resting_settlement_id.is_empty() else (" [扎营]" if campaign.waiting_in_camp else "")
		var p_terr: float = campaign.terrain.get_move_speed_mult(p.pos.x, p.pos.y)
		var p_spd: float = p.get_map_speed(campaign.registry, p_terr, campaign.item_catalog, campaign.get_player_modifiers(), {}, campaign.rules)
		var next_p_txt: String = "★ %s (%d · 速%.1f)%s" % [p.name_zh, p.get_total_troops(), p_spd, status_tag]
		if lbl.text != next_p_txt:
			lbl.text = next_p_txt


func _sync_party_token_transform(party: CampaignParty, rec: Dictionary, bob: float, cam_right_xz: Vector2) -> void:
	var root: Node3D = rec["root"] as Node3D
	var sp: Sprite3D = rec["sprite"] as Sprite3D
	var gy: float = campaign.terrain.get_height(party.pos.x, party.pos.y)
	root.position = Vector3(party.pos.x, gy, party.pos.y)
	sp.position.y = 0.26 + bob
	var screen_dx: float = party.facing.dot(cam_right_xz)
	if absf(screen_dx) > 0.08:
		sp.flip_h = screen_dx < 0.0


func _remove_stale_party_tokens(tokens: Dictionary, alive_ids: Dictionary) -> void:
	for id_var in tokens.keys():
		var party_id: String = String(id_var)
		if alive_ids.has(party_id):
			continue
		var rec: Dictionary = tokens[party_id] as Dictionary
		if rec.has("root") and is_instance_valid(rec["root"]):
			(rec["root"] as Node).queue_free()
		tokens.erase(party_id)


func _sync_bandit_tokens(_delta: float, vision_radius_override: float = -1.0, refresh_meta: bool = true) -> void:
	var alive_ids: Dictionary = {}
	var cam_right_xz: Vector2 = Vector2(cos(cam_rig.yaw_rad), -sin(cam_rig.yaw_rad))
	var p_str: float = maxf(10.0, campaign.player.get_combat_strength(campaign.registry, campaign.hero_rules)) if refresh_meta else 0.0

	for b in campaign.bandits:
		alive_ids[b.id] = true
		var newly_created: bool = false
		if not _bandit_tokens.has(b.id):
			_bandit_tokens[b.id] = _create_party_token_node(b, false)
			newly_created = true
		var rec: Dictionary = _bandit_tokens[b.id] as Dictionary
		var root: Node3D = rec["root"] as Node3D
		var lbl: Label3D = rec["label"] as Label3D

		var spotted: bool = campaign.is_bandit_spotted(b, vision_radius_override)
		var became_visible: bool = spotted and not root.visible
		root.visible = spotted
		if not spotted:
			continue

		var bob: float = absf(sin(_anim_clock * 7.5 + float(b.id.hash() % 17))) * 0.22 if b.is_moving else 0.0
		_sync_party_token_transform(b, rec, bob, cam_right_xz)

		if refresh_meta or newly_created or became_visible:
			if p_str <= 0.0:
				p_str = maxf(10.0, campaign.player.get_combat_strength(campaign.registry, campaign.hero_rules))
			var b_str: float = b.get_combat_strength(campaign.registry, campaign.hero_rules)
			var state_tag: String = ""
			if b.is_in_overworld_battle():
				state_tag = " [交战中]"
				lbl.modulate = Color(1.0, 0.56, 0.28)
			elif b.ai_state == "chase":
				state_tag = " [追击]"
				lbl.modulate = Color(1.0, 0.42, 0.36)
			elif b.ai_state == "flee":
				state_tag = " [逃窜]"
				lbl.modulate = Color(0.58, 0.94, 0.64)
			elif b_str >= p_str * 1.15:
				lbl.modulate = Color(1.0, 0.60, 0.42)
			elif p_str >= b_str * 1.25:
				lbl.modulate = Color(0.70, 0.92, 0.72)
			else:
				lbl.modulate = Color(0.96, 0.86, 0.62)

			var b_terr: float = campaign.terrain.get_move_speed_mult(b.pos.x, b.pos.y)
			var b_spd: float = b.get_map_speed_fast(campaign, b_terr)
			if campaign.is_tutorial_campaign and b.id == "bandit_tutorial_0":
				b_spd *= 0.45
			var p_tag: String = (" [俘%d]" % b.get_total_prisoners()) if b.get_total_prisoners() > 0 else ""
			var next_txt: String = "%s (%d · 速%.1f)%s%s" % [b.name_zh, b.get_total_troops() + b.get_living_heroes().size(), b_spd, p_tag, state_tag]
			if lbl.text != next_txt:
				lbl.text = next_txt

	_remove_stale_party_tokens(_bandit_tokens, alive_ids)


func _sync_all_overworld_tokens(delta: float) -> void:
	_token_meta_timer -= delta
	var refresh_meta: bool = (delta <= 0.0) or (_token_meta_timer <= 0.0)
	if refresh_meta:
		_token_meta_timer = TOKEN_META_REFRESH_INTERVAL
	var vision_r: float = campaign.get_player_vision_radius()
	if _showcase and showcase_vision_radius >= 0.0:
		vision_r = showcase_vision_radius
	_sync_player_token(delta, refresh_meta)
	_sync_bandit_tokens(delta, vision_r, refresh_meta)
	_sync_lord_tokens(delta, vision_r, refresh_meta)
	_sync_caravan_tokens(delta, vision_r, refresh_meta)
	_sync_overworld_battle_markers(delta, vision_r, refresh_meta)


func _sync_lord_tokens(_delta: float, vision_radius_override: float = -1.0, refresh_meta: bool = true) -> void:
	var alive_ids: Dictionary = {}
	var cam_right_xz: Vector2 = Vector2(cos(cam_rig.yaw_rad), -sin(cam_rig.yaw_rad))
	for l in campaign.lords:
		alive_ids[l.id] = true
		var newly_created: bool = false
		if not _lord_tokens.has(l.id):
			_lord_tokens[l.id] = _create_party_token_node(l, false)
			newly_created = true
		var rec: Dictionary = _lord_tokens[l.id] as Dictionary
		var root: Node3D = rec["root"] as Node3D
		var lbl: Label3D = rec["label"] as Label3D

		var visible_now: bool = l.is_active_on_map() and l.rest_timer_hours <= 0.0 and campaign.is_party_spotted(l, vision_radius_override)
		var became_visible: bool = visible_now and not root.visible
		root.visible = visible_now
		if not visible_now:
			continue

		var bob: float = absf(sin(_anim_clock * 7.8 + float(l.id.hash() % 13))) * 0.24 if l.is_moving else 0.0
		_sync_party_token_transform(l, rec, bob, cam_right_xz)

		if refresh_meta or newly_created or became_visible:
			_sync_token_base_color(l, rec)
			var fcol: Color = _get_faction_label_color(l.faction_id)
			var l_hostile: bool = campaign.is_party_hostile_to_player(l)
			lbl.modulate = Color(1.0, 0.72, 0.34) if l.is_in_overworld_battle() else (Color(1.0, 0.40, 0.34) if l_hostile else fcol)
			var tag: String = ""
			if l.is_in_overworld_battle():
				tag = " [交战中]"
			elif l.ai_state == "hunt" and l.target_party_id == "player":
				tag = " [追击你]"
			elif l.ai_state == "hunt":
				var hunted: CampaignParty = campaign.get_ai_party(l.target_party_id)
				tag = " [征讨]" if hunted != null and hunted.kind != "bandit" else " [清匪]"
			elif l.ai_state == "siege_march":
				tag = " [进军]"
			elif l.ai_state == "besiege":
				tag = " [围城]"
			elif l.ai_state == "relieve":
				tag = " [解围]"
			elif l.ai_state == "defend":
				tag = " [守城]"
			elif l.ai_state == "raiding":
				tag = " [劫掠中]"
			elif l.ai_state == "raid_march":
				tag = " [奔袭]"
			elif l_hostile:
				tag = " [敌]"
			elif l.ai_state == "replenish":
				tag = " [补员]"
			var l_terr: float = campaign.terrain.get_move_speed_mult(l.pos.x, l.pos.y)
			var l_spd: float = l.get_map_speed_fast(campaign, l_terr)
			if l.ai_state == "patrol":
				l_spd *= 0.78
			var next_txt: String = "▲ %s (%d · 速%.1f)%s" % [l.name_zh, l.get_total_troops() + l.get_living_heroes().size(), l_spd, tag]
			if lbl.text != next_txt:
				lbl.text = next_txt
			if _showcase:
				# Showcase renders: army members march and camp on top of their marshal, and lords in a
				# field battle stand under its battle marker, so only the marshal / the marker keeps a
				# nameplate (stacked plates are unreadable on video).
				var army: Dictionary = campaign.armies.army_for_party(l.id)
				var in_army_shadow: bool = not army.is_empty() and String(army.get("leader_party_id", "")) != l.id
				lbl.visible = not l.is_in_overworld_battle() and not in_army_shadow

	_remove_stale_party_tokens(_lord_tokens, alive_ids)


func _sync_caravan_tokens(_delta: float, vision_radius_override: float = -1.0, refresh_meta: bool = true) -> void:
	var alive_ids: Dictionary = {}
	var cam_right_xz: Vector2 = Vector2(cos(cam_rig.yaw_rad), -sin(cam_rig.yaw_rad))
	for c in campaign.caravans:
		alive_ids[c.id] = true
		var newly_created: bool = false
		if not _caravan_tokens.has(c.id):
			_caravan_tokens[c.id] = _create_party_token_node(c, false)
			newly_created = true
		var rec: Dictionary = _caravan_tokens[c.id] as Dictionary
		var root: Node3D = rec["root"] as Node3D
		var lbl: Label3D = rec["label"] as Label3D

		var visible_now: bool = c.is_active_on_map() and c.rest_timer_hours <= 0.0 and campaign.is_party_spotted(c, vision_radius_override)
		var became_visible: bool = visible_now and not root.visible
		root.visible = visible_now
		if not visible_now:
			continue

		var bob: float = absf(sin(_anim_clock * 6.8 + float(c.id.hash() % 11))) * 0.18 if c.is_moving else 0.0
		_sync_party_token_transform(c, rec, bob, cam_right_xz)

		if refresh_meta or newly_created or became_visible:
			_sync_token_base_color(c, rec)
			var tag: String = ""
			if c.is_in_overworld_battle():
				tag = " [遇袭]"
				lbl.modulate = Color(1.0, 0.45, 0.34)
			elif c.ai_state == "flee":
				tag = " [躲避敌袭]"
				lbl.modulate = Color(1.0, 0.78, 0.42)
			elif campaign.is_party_hostile_to_player(c):
				tag = " [敌国商队]"
				lbl.modulate = Color(1.0, 0.46, 0.38)
			elif c.rest_timer_hours > 0.0:
				tag = " [市集装卸]"
				lbl.modulate = Color(0.92, 0.88, 0.72)
			else:
				var dst: CampaignSettlement = campaign.get_settlement(c.caravan_dest_id)
				tag = (" [→%s]" % dst.name_zh) if dst != null else ""
				lbl.modulate = Color(0.98, 0.90, 0.60)
			var c_terr: float = campaign.terrain.get_move_speed_mult(c.pos.x, c.pos.y)
			var c_spd: float = c.get_map_speed_fast(campaign, c_terr, campaign.item_catalog)
			if c.ai_state == "flee":
				c_spd *= 1.08
			var next_txt: String = "◆ %s (%d · 速%.1f)%s" % [c.name_zh, c.get_total_troops(), c_spd, tag]
			if lbl.text != next_txt:
				lbl.text = next_txt

	_remove_stale_party_tokens(_caravan_tokens, alive_ids)


func _sync_overworld_battle_markers(_delta: float, vision_radius_override: float = -1.0, refresh_meta: bool = true) -> void:
	if campaign.overworld_battles.is_empty() and _battle_markers.is_empty():
		return
	var alive_ids: Dictionary = {}
	for ob in campaign.overworld_battles:
		alive_ids[ob.id] = true
		var newly_created: bool = false
		if not _battle_markers.has(ob.id):
			_battle_markers[ob.id] = _create_overworld_battle_marker(ob)
			newly_created = true
		var rec: Dictionary = _battle_markers[ob.id] as Dictionary
		var root: Node3D = rec["root"] as Node3D
		var ring: MeshInstance3D = rec["ring"] as MeshInstance3D
		var lbl: Label3D = rec["label"] as Label3D

		var spotted: bool = campaign.is_battle_spotted(ob, vision_radius_override)
		var became_visible: bool = spotted and not root.visible
		root.visible = spotted
		if not spotted:
			continue

		var gy: float = campaign.terrain.get_height(ob.pos.x, ob.pos.y)
		root.position = Vector3(ob.pos.x, gy, ob.pos.y)
		var pulse: float = 1.0 + sin(_anim_clock * 7.0) * 0.22
		ring.scale = Vector3(2.8 * pulse, 1.0, 2.8 * pulse)
		ring.rotation.y = _anim_clock * 1.4

		if refresh_meta or newly_created or became_visible:
			var a_n: int = 0
			for aid in ob.side_a_ids:
				var pa: CampaignParty = campaign.get_ai_party(aid)
				if pa != null:
					a_n += pa.get_ready_troops() + pa.get_living_heroes().size()
			var b_n: int = 0
			for bid in ob.side_b_ids:
				var pb: CampaignParty = campaign.get_ai_party(bid)
				if pb != null:
					b_n += pb.get_ready_troops() + pb.get_living_heroes().size()
			var next_txt: String = "%s (%d vs %d)\n[右键助战]" % [ob.label_zh, a_n, b_n]
			if lbl.text != next_txt:
				lbl.text = next_txt

	var to_remove: Array[String] = []
	for oid_var in _battle_markers.keys():
		if not alive_ids.has(String(oid_var)):
			to_remove.append(String(oid_var))
	for oid in to_remove:
		var rec: Dictionary = _battle_markers[oid] as Dictionary
		if rec.has("root") and is_instance_valid(rec["root"]):
			(rec["root"] as Node).queue_free()
		_battle_markers.erase(oid)


func _create_overworld_battle_marker(ob: OverworldBattle) -> Dictionary:
	var root: Node3D = Node3D.new()
	root.name = "OBattle_" + ob.id
	_parties_root.add_child(root)

	var ring: MeshInstance3D = MeshInstance3D.new()
	ring.mesh = GroundMarkerKit.flat_ring_mesh()
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ring.material_override = GroundMarkerKit.make_material(GroundMarkerKit.TEX_STROKE, Color(0.98, 0.36, 0.16, 0.92), 2)
	ring.position = Vector3(0.0, 0.34, 0.0)
	root.add_child(ring)

	var lbl: Label3D = Label3D.new()
	lbl.position = Vector3(0.0, 5.4, 0.0)
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.no_depth_test = true
	lbl.fixed_size = true
	lbl.pixel_size = 0.00037
	lbl.font_size = 34
	lbl.outline_size = 9
	lbl.outline_modulate = Color(0.12, 0.04, 0.02, 0.96)
	lbl.modulate = Color(1.0, 0.82, 0.36)
	root.add_child(lbl)

	return {"root": root, "ring": ring, "label": lbl}


func _sync_path_visuals(delta: float = 0.0) -> void:
	var p: CampaignParty = campaign.player
	if not p.is_moving:
		if _waypoint_ring.visible:
			_path_line_mesh.clear_surfaces()
		_waypoint_ring.visible = false
		return

	var tgt: Vector2 = p.nav_path.back() if not p.nav_path.is_empty() else p.target_pos
	var new_target: bool = not _waypoint_ring.visible or tgt != _route_end
	if new_target:
		var ty: float = campaign.terrain.get_height(tgt.x, tgt.y)
		_waypoint_ring.position = Vector3(tgt.x, ty + 0.28, tgt.y)
	_waypoint_ring.visible = true
	var pulse: float = 1.0 + sin(_anim_clock * 5.0) * 0.14
	_waypoint_ring.scale = Vector3(1.2 * pulse, 1.0, 1.2 * pulse)
	_path_mat.uv1_offset.x = fposmod(-_anim_clock * 0.8, 1.0)

	_route_timer -= delta
	if not new_target and delta > 0.0 and _route_timer > 0.0:
		return
	_route_timer = ROUTE_REFRESH_INTERVAL
	if not new_target and _route_start == p.pos and _route_waypoints == p.nav_path:
		return
	_route_end = tgt
	_route_start = p.pos
	_route_waypoints.assign(p.nav_path)
	var route: Array[Vector2] = [p.pos]
	if p.nav_path.is_empty():
		route.append(tgt)
	else:
		route.append_array(p.nav_path)
	_path_line_mesh.clear_surfaces()
	# Painted chevron route along the actual A* waypoints (curves around mountain ridges & over bridges).
	GroundMarkerKit.add_ribbon(_path_line_mesh, _path_mat, route, 1.3, 2.0, campaign.terrain.get_height, 0.3, 1.0)


func _update_day_night_lighting() -> void:
	if _sun_light == null or _world_env == null or _world_env.environment == null:
		return
	var h: float = campaign.get_current_hour_of_day()
	if h == _last_lighting_hour:
		return
	_last_lighting_hour = h
	# Smooth daylight factor: bright midday (12h), warm dusk/dawn (6h/18h), readable moonlight night (0h)
	var day_t: float = clampf(sin((h - 5.0) / 14.0 * PI), 0.0, 1.0) if (h >= 5.0 and h <= 19.0) else 0.0
	var twilight: float = exp(-pow((h - 6.5) / 2.2, 2.0)) + exp(-pow((h - 18.0) / 2.2, 2.0))
	var sun_col: Color = Color(0.56, 0.66, 0.86).lerp(Color(1.0, 0.93, 0.80), day_t)
	sun_col = sun_col.lerp(Color(1.0, 0.72, 0.44), clampf(twilight * 0.55, 0.0, 0.6))

	_sun_light.light_color = sun_col
	_sun_light.light_energy = lerpf(0.72, 1.56, day_t)
	_world_env.environment.ambient_light_energy = lerpf(0.52, 0.80, day_t)
	_sun_light.rotation_degrees = Vector3(lerpf(-32.0, -52.0, day_t), lerpf(-68.0, 36.0, h / 24.0), 0.0)


# =========================================================================
# HUD Signal Handlers & Scene Transitions
# =========================================================================

func _on_pause_toggled() -> void:
	_hint_pause_active = false
	campaign.time_paused = not campaign.time_paused
	hud.refresh_hud(campaign, cam_rig.focus_xz)


func _on_speed_toggled() -> void:
	campaign.time_speed = 2.5 if campaign.time_speed < 1.5 else 1.0
	hud.refresh_hud(campaign, cam_rig.focus_xz)


func _on_camp_toggled() -> void:
	var next_camp: bool = not campaign.waiting_in_camp
	campaign.set_waiting_in_camp(next_camp)
	if next_camp:
		campaign.time_paused = false
		_play_ui_sfx("sfx_camp_fire")
	hud.refresh_hud(campaign, cam_rig.focus_xz)


func _on_bounty_abandon_requested() -> void:
	var res: Dictionary = campaign.abandon_bounty()
	if bool(res.get("ok", false)):
		hud.show_callout(String(res.get("msg", "已放弃悬赏")), Color(0.95, 0.78, 0.42), 2.4)
		hud.refresh_hud(campaign, cam_rig.focus_xz)


func _on_stop_rest_requested() -> void:
	campaign.stop_resting()
	hud.refresh_hud(campaign, cam_rig.focus_xz)


func _open_party_modal() -> void:
	hud.party_modal.open_modal(campaign, _unit_textures)
	_report_tutorial_action("camp_party")
	hud.sync_tutorial_overlay()


func _open_kingdom_modal(tab: String = CampaignKingdomModal.TAB_REALM) -> void:
	hud.kingdom_modal.open_modal(campaign, tab)
	hud.sync_tutorial_overlay()


func _on_encyclopedia_requested(entry_key: String) -> void:
	if not hud.is_any_modal_open():
		hud.open_encyclopedia(entry_key)
		hud.sync_tutorial_overlay()


func _open_map_encyclopedia(pos: Vector2) -> void:
	var site_hit: Dictionary = _pick_settlement_near_screen_scored(pos, 35.0)
	var site: CampaignSettlement = site_hit.get("target") as CampaignSettlement
	var best: float = float(site_hit.get("dist", INF)) if site != null else INF
	var vision: float = campaign.get_player_vision_radius()
	if _showcase and showcase_vision_radius >= 0.0:
		vision = showcase_vision_radius
	var key: String = "settlement:" + site.id if site != null else ""
	for hit: Dictionary in [
		_pick_friendly_party_near_screen_scored(pos, 30.0, vision),
		_pick_bandit_near_screen_scored(pos, 30.0, vision),
	]:
		var party: CampaignParty = hit.get("target") as CampaignParty
		var distance: float = float(hit.get("dist", INF))
		if party == null or distance >= best:
			continue
		var hero: CampaignHero = party.get_primary_lord_hero()
		var party_key: String = "hero:" + hero.id if hero != null else ""
		if not campaign.is_encyclopedia_ref(party_key):
			party_key = "unit:" + party.get_leader_unit_id(campaign.registry)
		if campaign.is_encyclopedia_ref(party_key):
			key = party_key
			best = distance
	var player_pos: Vector2 = campaign.player.pos
	var height: float = campaign.terrain.get_height(player_pos.x, player_pos.y)
	var player_distance: float = _screen_dist_to_vertical_span(player_pos, height + 0.4, height + 4.9, pos)
	if player_distance < minf(best, 24.0):
		key = campaign.chronicle_party_ref(campaign.player.id)
	if not key.is_empty():
		hud.open_encyclopedia(key)


func _open_character_modal(hero_id: String = "") -> void:
	hud.character_modal.open_modal(campaign, _unit_textures, hero_id)
	hud.sync_tutorial_overlay()


func _focus_on_player() -> void:
	if campaign != null and campaign.player != null:
		cam_rig.focus_on(campaign.player.pos)


## --- Showcase director hooks -------------------------------------------------
func get_campaign() -> CampaignWorld:
	return campaign


func get_hud() -> CampaignHUD:
	return hud


func get_camera_rig() -> CampaignCamera:
	return cam_rig


func is_showcase() -> bool:
	return _showcase


## Showcase only: replays a map click at a screen position through the same handlers as real input
## (right = march / visit / intercept picking, alt_left = map encyclopedia, left = halt).
func showcase_map_click(button: String, screen_pos: Vector2, force_attack: bool = false) -> void:
	if not _showcase or campaign == null or hud.is_any_modal_open():
		return
	match button:
		"right":
			_handle_order_click(screen_pos, force_attack, false)
		"alt_left":
			_open_map_encyclopedia(screen_pos)
		"left":
			campaign.stop_player()
			campaign.set_waiting_in_camp(false)
			campaign.stop_resting()


func _try_autosave() -> bool:
	if campaign == null or campaign.is_tutorial_campaign or _showcase:
		return true
	var save_path: String = _autosave_path_override if not _autosave_path_override.is_empty() else CampaignWorld.DEFAULT_SAVE_PATH
	if campaign.save_to_file(save_path):
		return true
	var detail: String = ("：%s" % campaign.last_save_error) if not campaign.last_save_error.is_empty() else ""
	hud.show_callout("⚠ 自动存档写入失败%s" % detail, Color(0.98, 0.50, 0.40), 3.4)
	return false


func _save_tutorial_slot(save_path: String = CampaignWorld.TUTORIAL_SAVE_PATH) -> bool:
	if campaign == null:
		return false
	if campaign.save_to_file(save_path):
		campaign.hints.record_activity("manual_saved", true)
		_play_ui_sfx("sfx_save_quill")
		hud.show_callout("已保存至独立教程存档槽（未改动正式档）。", Color(0.60, 0.95, 0.62), 2.6)
		if hud.pause_menu_modal != null and hud.pause_menu_modal.visible:
			hud.pause_menu_modal.set_status_message("已保存至独立教程存档槽。")
		hud.refresh_hud(campaign, cam_rig.focus_xz)
		return true
	var detail: String = ("：%s" % campaign.last_save_error) if not campaign.last_save_error.is_empty() else ""
	hud.show_callout("⚠ 教程存档写入失败%s" % detail, Color(0.98, 0.50, 0.40), 3.0)
	if hud.pause_menu_modal != null and hud.pause_menu_modal.visible:
		hud.pause_menu_modal.set_status_message("⚠ 教程存档写入失败%s" % detail, true)
	hud.refresh_hud(campaign, cam_rig.focus_xz)
	return false


func _save_campaign_manual(save_path: String = CampaignWorld.DEFAULT_SAVE_PATH) -> bool:
	var prev_tut: Dictionary = {}
	if campaign.is_tutorial_campaign:
		prev_tut = campaign.promote_tutorial_to_formal()
	if campaign.save_to_file(save_path):
		campaign.hints.record_activity("manual_saved", true)
		_play_ui_sfx("sfx_save_quill")
		hud.show_callout("战役进度已保存。", Color(0.60, 0.95, 0.62), 2.2)
		if hud.pause_menu_modal != null and hud.pause_menu_modal.visible:
			hud.pause_menu_modal.set_status_message("已快速保存。")
		hud.refresh_hud(campaign, cam_rig.focus_xz)
		return true
	if not prev_tut.is_empty():
		campaign.rollback_tutorial_promotion(prev_tut)
	var detail: String = ("（%s）" % campaign.last_save_error) if not campaign.last_save_error.is_empty() else "（请检查目录写入权限）"
	hud.show_callout("⚠ 存档写入失败%s" % detail, Color(0.98, 0.50, 0.40), 3.0)
	if hud.pause_menu_modal != null and hud.pause_menu_modal.visible:
		hud.pause_menu_modal.set_status_message("⚠ 存档写入失败%s" % detail, true)
	hud.refresh_hud(campaign, cam_rig.focus_xz)
	return false


func _open_pause_menu() -> void:
	if campaign == null or hud == null or hud.pause_menu_modal == null:
		return
	if hud.is_any_modal_open():
		return
	hud.pause_menu_modal.open_modal(campaign)
	hud.sync_tutorial_overlay()


func _on_save_requested() -> void:
	if campaign == null:
		return
	if campaign.is_tutorial_campaign:
		hud.open_tutorial_save_confirm(CampaignWorld.has_save_file(CampaignWorld.DEFAULT_SAVE_PATH))
		return
	_save_campaign_manual()


func _on_save_load_modal_requested() -> void:
	if campaign == null:
		return
	var from_pause_menu: bool = hud.pause_menu_modal != null and hud.pause_menu_modal.visible
	if hud.is_any_modal_open() and not from_pause_menu:
		return
	hud.save_load_modal.open_modal(CampaignSaveLoadModal.MODE_SAVE_LOAD, campaign.registry, campaign)
	hud.sync_tutorial_overlay()


func _on_save_to_slot_requested(slot_id: String, note_zh: String) -> void:
	if campaign == null:
		return
	var prev_tut: Dictionary = {}
	if campaign.is_tutorial_campaign:
		prev_tut = campaign.promote_tutorial_to_formal()
	var res: Dictionary = CampaignSaveStore.save_world_to_slot(campaign, slot_id, note_zh)
	var title_zh: String = CampaignSaveStore.get_slot_title_zh(slot_id)
	if bool(res.get("ok", false)):
		campaign.hints.record_activity("manual_saved", true)
		_play_ui_sfx("sfx_save_quill")
		hud.save_load_modal.clear_note_input()
		hud.save_load_modal.refresh_slots("已保存至 %s。" % title_zh)
		hud.show_callout("已保存至 %s。" % title_zh, Color(0.60, 0.95, 0.62), 2.4)
	else:
		if not prev_tut.is_empty():
			campaign.rollback_tutorial_promotion(prev_tut)
		var err_s: String = String(res.get("error", campaign.last_save_error))
		if err_s.is_empty():
			err_s = "请检查目录写入权限"
		hud.save_load_modal.refresh_slots("⚠ 保存失败：%s" % err_s, true)
		hud.show_callout("⚠ 存档写入失败（%s）" % err_s, Color(0.98, 0.50, 0.40), 3.0)
	hud.refresh_hud(campaign, cam_rig.focus_xz)


func _on_load_from_slot_requested(slot_id: String) -> void:
	var slot_path: String = CampaignSaveStore.get_slot_path(slot_id)
	var loaded_cw: CampaignWorld = CampaignWorld.new()
	var reg: DataRegistry = campaign.registry if campaign != null else null
	if not loaded_cw.load_from_file(slot_path, reg):
		hud.save_load_modal.refresh_slots(
			"⚠ 读取 %s 失败（存档缺失或已损坏）。" % CampaignSaveStore.get_slot_title_zh(slot_id),
			true
		)
		return
	loaded_cw.set_battle_size_limit(GameSession.get_battle_size_limit())
	hud.save_load_modal.close_modal()
	if hud.pause_menu_modal != null and hud.pause_menu_modal.visible:
		hud.pause_menu_modal.close_modal()
	GameSession.tutorial.stop_tutorial(false)
	GameSession.start_campaign_mode(loaded_cw)
	get_tree().change_scene_to_file("res://scenes/campaign.tscn")


func _on_delete_save_slot_requested(slot_id: String) -> void:
	var title_zh: String = CampaignSaveStore.get_slot_title_zh(slot_id)
	if CampaignSaveStore.delete_slot(slot_id):
		hud.save_load_modal.refresh_slots("已删除 %s。" % title_zh)
		hud.show_callout("已删除 %s" % title_zh, Color(0.96, 0.78, 0.42), 2.0)
	else:
		hud.save_load_modal.refresh_slots("未能删除 %s（存档可能已不存在）。" % title_zh, true)


func _on_tutorial_save_slot_confirmed() -> void:
	_save_tutorial_slot()


func _on_tutorial_save_formal_confirmed() -> void:
	_save_campaign_manual(CampaignWorld.DEFAULT_SAVE_PATH)


func _on_main_menu_requested(force_without_save: bool = false) -> void:
	if not force_without_save and not _try_autosave():
		var err_detail: String = campaign.last_save_error if campaign != null else ""
		if hud != null and hud.pause_menu_modal != null:
			if not hud.pause_menu_modal.visible:
				hud.pause_menu_modal.open_modal(campaign)
			hud.pause_menu_modal.arm_force_main_menu(err_detail)
		return
	if hud != null and hud.pause_menu_modal != null and hud.pause_menu_modal.visible:
		hud.pause_menu_modal.close_modal()
	get_tree().change_scene_to_file(MAIN_MENU_SCENE_PATH)


func _on_modal_state_changed() -> void:
	if hud.settlement_modal == null or not hud.settlement_modal.visible:
		_active_settlement_kind = ""
	if not _showcase:
		_refresh_campaign_bgm(1.5)
	if hud.is_full_screen_modal_open():
		hud.refresh_nav_badges_only(campaign)
		hud.sync_tutorial_overlay()
		return
	hud.refresh_hud(campaign, cam_rig.focus_xz)
	map_mesh.refresh_settlement_badges(campaign)


func _on_settlement_rest_started(_settlement_id: String) -> void:
	campaign.time_paused = false
	hud.refresh_hud(campaign, cam_rig.focus_xz)
	hud.show_callout("正在城中旅店休养（点击底部「结束休养 · 离城」可随时出发）", UITheme.GOLD, 3.0)


func _on_siege_lift_requested(siege_id: String) -> void:
	var siege: Dictionary = campaign.sieges.get_by_id(siege_id)
	var allied: bool = not siege.is_empty() and (siege["attacker_party_ids"] as Array).front() != campaign.player.id
	var result: Dictionary = campaign.sieges.lift(campaign, siege_id)
	if bool(result["ok"]):
		hud.show_callout("已退出围城。友军将继续行动。" if allied else "已撤围。", UITheme.GOLD)
	else:
		hud.show_callout(String(result["reason_zh"]), UITheme.ACCENT_BAD)
	hud.refresh_hud(campaign, cam_rig.focus_xz)


func _on_siege_attack_requested(siege_id: String) -> void:
	var preview: Dictionary = campaign.sieges.get_assault_preview(campaign, siege_id)
	if not bool(preview["ok"]):
		hud.show_callout(String(preview["reason_zh"]), UITheme.ACCENT_BAD)
		return
	hud.battle_group_modal.open_siege_assault(campaign, siege_id, _unit_textures)
	hud.sync_tutorial_overlay()


func _on_siege_fight(siege_id: String, groups: Array[Dictionary], hero_ids: Array[String], commander_hero_id: String) -> void:
	campaign.set_battle_size_limit(GameSession.get_battle_size_limit())
	var setup: BattleSetup = campaign.prepare_siege_assault(siege_id, groups, hero_ids, commander_hero_id, true)
	if setup == null:
		hud.show_callout("无法总攻。至少需要一支可战部队或一名英雄。", UITheme.ACCENT_BAD)
		return
	hud.battle_group_modal.close_modal()
	var name_zh: String = String(setup.team_display_names[1])
	GameSession.tutorial.on_enter_battle_from_campaign()
	GameSession.enter_campaign_battle(
		campaign, setup, name_zh, "攻城总攻 · %s" % name_zh,
		cam_rig.focus_xz, cam_rig.distance, cam_rig.yaw_rad, cam_rig.pitch_offset_deg, siege_id
	)
	_enter_tactical_battle()


func _on_siege_auto(
	siege_id: String,
	groups: Array[Dictionary] = [],
	hero_ids: Array[String] = [],
	commander_hero_id: String = ""
) -> void:
	var before: Vector2 = campaign.player.pos
	var explicit_heroes: bool = not hero_ids.is_empty() or not commander_hero_id.is_empty() or not groups.is_empty()
	var preview: Dictionary = campaign.sieges.get_assault_preview(campaign, siege_id)
	if not bool(preview["ok"]):
		hud.show_callout(String(preview["reason_zh"]), UITheme.ACCENT_BAD)
		return
	var debrief: Dictionary = campaign.resolve_auto_siege(siege_id, groups, hero_ids, commander_hero_id, explicit_heroes)
	if debrief.is_empty():
		hud.show_callout("无法自动结算。至少需要一支可战部队或一名英雄。", UITheme.ACCENT_BAD)
		return
	hud.battle_group_modal.close_modal()
	_finish_auto_resolve(debrief, before)


func _on_encounter_fight(
	bandit_id: String,
	groups: Array[Dictionary],
	hero_ids: Array[String] = [],
	commander_hero_id: String = ""
) -> void:
	campaign.set_battle_size_limit(GameSession.get_battle_size_limit())
	var b: CampaignParty = campaign.get_ai_party(bandit_id)
	var enemy_name: String = b.name_zh if b != null else "盗匪"
	var use_explicit: bool = (not hero_ids.is_empty() or not commander_hero_id.is_empty() or not groups.is_empty())
	var setup: BattleSetup = campaign.prepare_encounter_battle(bandit_id, groups, hero_ids, commander_hero_id, use_explicit)
	if setup == null:
		if b == null:
			campaign.pending_encounter_bandit_id = ""
			hud.battle_group_modal.close_modal()
		hud.show_callout("⚠ 无法发起战斗（请确保敌军有效且至少编入 1 名英雄或 1 支健康部队）", Color(0.98, 0.48, 0.38), 2.6)
		return
	hud.battle_group_modal.close_modal()
	var title: String = "%s vs %s" % [campaign.player.name_zh, enemy_name]
	GameSession.tutorial.on_enter_battle_from_campaign()
	GameSession.enter_campaign_battle(
		campaign,
		setup,
		enemy_name,
		title,
		cam_rig.focus_xz,
		cam_rig.distance,
		cam_rig.yaw_rad,
		cam_rig.pitch_offset_deg
	)
	_enter_tactical_battle()


func _on_encounter_auto_resolve(
	bandit_id: String,
	groups: Array[Dictionary],
	hero_ids: Array[String] = [],
	commander_hero_id: String = ""
) -> void:
	if campaign == null or campaign.player == null:
		return
	var pos_before: Vector2 = campaign.player.pos
	var use_explicit: bool = (not hero_ids.is_empty() or not commander_hero_id.is_empty() or not groups.is_empty())
	var debrief: Dictionary = campaign.resolve_auto_battle(bandit_id, groups, hero_ids, commander_hero_id, use_explicit)
	if debrief.is_empty():
		if campaign.get_ai_party(bandit_id) == null:
			campaign.pending_encounter_bandit_id = ""
			hud.battle_group_modal.close_modal()
		hud.show_callout("⚠ 无法自动结算（请确保敌军有效且至少编入 1 名英雄或 1 支健康部队）", Color(0.98, 0.48, 0.38), 2.6)
		hud.refresh_hud(campaign, cam_rig.focus_xz)
		return
	hud.battle_group_modal.close_modal()
	_finish_auto_resolve(debrief, pos_before, "camp_auto_resolved")


func _on_encounter_retreat(bandit_id: String) -> void:
	var res: Dictionary = campaign.attempt_retreat_from_encounter(bandit_id)
	if bool(res.get("caught", false)):
		hud.battle_group_modal.refresh_retreat_state()
		hud.show_callout("撤退失败，敌军追上了后队。", Color(0.98, 0.48, 0.38), 2.6)
	else:
		hud.battle_group_modal.close_modal()
	_sync_all_overworld_tokens(0.0)
	hud.refresh_hud(campaign, cam_rig.focus_xz)


func _on_encounter_rearguard(bandit_id: String) -> void:
	var res: Dictionary = campaign.retreat_with_rearguard(bandit_id)
	if bool(res.get("ok", false)):
		hud.battle_group_modal.close_modal()
		hud.show_callout("留下 %d 人断后，主力已脱离追击" % int(res.get("lost", 0)), Color(0.98, 0.70, 0.42), 2.6)
	else:
		if campaign.get_ai_party(bandit_id) == null:
			campaign.pending_encounter_bandit_id = ""
			hud.battle_group_modal.close_modal()
		hud.show_callout("⚠ %s" % String(res.get("msg", "无法留下断后")), Color(0.98, 0.48, 0.38), 2.6)
	_sync_all_overworld_tokens(0.0)
	hud.refresh_hud(campaign, cam_rig.focus_xz)


func _on_join_battle_fight(
	battle_id: String,
	groups: Array[Dictionary],
	hero_ids: Array[String] = [],
	commander_hero_id: String = ""
) -> void:
	campaign.set_battle_size_limit(GameSession.get_battle_size_limit())
	var ob: OverworldBattle = campaign.get_overworld_battle(battle_id)
	var battle_label: String = ob.label_zh if ob != null else "联军助战"
	var use_explicit: bool = (not hero_ids.is_empty() or not commander_hero_id.is_empty() or not groups.is_empty())
	var setup: BattleSetup = campaign.prepare_join_battle(battle_id, groups, hero_ids, commander_hero_id, use_explicit)
	if setup == null:
		if ob == null:
			campaign.pending_join_battle_id = ""
			hud.battle_group_modal.close_modal()
		hud.show_callout("⚠ 无法介入战斗（前方战事可能已结束或我方无健康战力）", Color(0.98, 0.48, 0.38), 2.6)
		return
	hud.battle_group_modal.close_modal()
	var title: String = "联军助战 · %s" % battle_label
	GameSession.tutorial.on_enter_battle_from_campaign()
	GameSession.enter_campaign_battle(
		campaign,
		setup,
		battle_label,
		title,
		cam_rig.focus_xz,
		cam_rig.distance,
		cam_rig.yaw_rad,
		cam_rig.pitch_offset_deg
	)
	_enter_tactical_battle()


func _enter_tactical_battle() -> void:
	_in_battle_transition = true
	if hud != null and hud.hint_card != null and hud.hint_card.is_expanded():
		hud.hint_card.collapse_to_bookmark()
	if _space_camp_held:
		_space_camp_held = false
		campaign.set_waiting_in_camp(false)
	# Clear held drag input and snap interpolation targets to the camera pose stored in GameSession.
	cam_rig.reset_to(GameSession.saved_camera_focus, GameSession.saved_camera_distance,
		GameSession.saved_camera_yaw, GameSession.saved_camera_pitch)
	CampaignSceneFlow.enter_battle(self)


func _finish_auto_resolve(debrief: Dictionary, pos_before: Vector2, tutorial_action: String = "") -> void:
	if bool(debrief.get("regrouped", false)) or campaign.player.pos.distance_to(pos_before) > 8.0:
		cam_rig.snap_focus_to(campaign.player.pos)
	_sync_all_overworld_tokens(0.0)
	_sync_path_visuals()
	map_mesh.refresh_settlement_badges(campaign)
	_try_autosave()
	if not tutorial_action.is_empty():
		_report_tutorial_action(tutorial_action)
	hud.refresh_hud(campaign, cam_rig.focus_xz)
	hud.show_post_battle_debrief(debrief)
	hud.sync_tutorial_overlay()


func _on_join_battle_auto_resolve(
	battle_id: String,
	groups: Array[Dictionary],
	hero_ids: Array[String] = [],
	commander_hero_id: String = ""
) -> void:
	if campaign == null or campaign.player == null:
		return
	var pos_before: Vector2 = campaign.player.pos
	var use_explicit: bool = (not hero_ids.is_empty() or not commander_hero_id.is_empty() or not groups.is_empty())
	var debrief: Dictionary = campaign.resolve_auto_join_battle(battle_id, groups, hero_ids, commander_hero_id, use_explicit)
	if debrief.is_empty():
		if campaign.get_overworld_battle(battle_id) == null:
			campaign.pending_join_battle_id = ""
			hud.battle_group_modal.close_modal()
		hud.show_callout("⚠ 无法自动助战结算（前方战事可能已结束或我方无健康战力）", Color(0.98, 0.48, 0.38), 2.6)
		hud.refresh_hud(campaign, cam_rig.focus_xz)
		return
	hud.battle_group_modal.close_modal()
	_finish_auto_resolve(debrief, pos_before, "camp_auto_resolved")


func _on_join_battle_decline(battle_id: String) -> void:
	campaign.decline_join_overworld_battle(battle_id)
	_sync_all_overworld_tokens(0.0)
	hud.refresh_hud(campaign, cam_rig.focus_xz)


# =========================================================================
# Beginner Tutorial Integration
# =========================================================================

func _reset_tutorial_camera_baseline() -> void:
	if cam_rig == null:
		return
	_tut_cam_init_focus = cam_rig.target_focus_xz
	_tut_cam_init_yaw = cam_rig.target_yaw_rad
	_tut_cam_init_dist = cam_rig.target_distance


func _poll_tutorial_camera_action() -> void:
	if not GameSession.tutorial.active or GameSession.tutorial.track != "campaign":
		return
	if GameSession.tutorial.get_current_step_id() != "camp_camera":
		return
	if cam_rig == null:
		return
	var moved: bool = cam_rig.target_focus_xz.distance_to(_tut_cam_init_focus) >= 4.5
	var rotated: bool = absf(cam_rig.target_yaw_rad - _tut_cam_init_yaw) >= 0.14
	var zoomed: bool = absf(cam_rig.target_distance - _tut_cam_init_dist) >= 5.0
	if moved or rotated or zoomed:
		_report_tutorial_action("camp_camera")


func _report_tutorial_action(action_id: String) -> void:
	if not GameSession.tutorial.active or GameSession.tutorial.track != "campaign":
		return
	var res: Dictionary = GameSession.tutorial.report_action(action_id)
	if bool(res.get("matched", false)):
		hud.tutorial_panel.notify_action_result(res)
		_sync_hints_with_tutorial(true)


func _on_tutorial_toggle() -> void:
	if GameSession.tutorial.active and GameSession.tutorial.track == "campaign":
		GameSession.tutorial.stop_tutorial(false)
		hud.sync_tutorial_overlay()
		hud.show_callout("已关闭战役新手引导（随时可再点右上角「教程」开启）", UITheme.TEXT_MAIN, 2.2)
	else:
		GameSession.tutorial.start_campaign_tutorial()
		_reset_tutorial_camera_baseline()
		hud.tutorial_panel.bind_state(GameSession.tutorial)
		hud.sync_tutorial_overlay()
		hud.show_callout("新手引导已开启，可按右上角指引熟悉操作。", Color(0.66, 0.96, 0.68), 2.8)


func _on_tutorial_helper(action_id: String) -> void:
	if campaign == null or campaign.player == null:
		return
	match action_id:
		"focus_nearest_settlement":
			var s: CampaignSettlement = campaign.find_nearest_settlement(campaign.player.pos, true)
			if s != null:
				cam_rig.focus_on(s.pos)
				hud.show_callout("已定位城镇「%s」，右键点击即可进城。" % s.name_zh, UITheme.GOLD, 3.0)
		"open_party_modal":
			if not hud.is_any_modal_open():
				_open_party_modal()
		"focus_nearest_bandit":
			var b: CampaignParty = campaign.find_nearest_weak_bandit(campaign.player.pos)
			if b != null:
				cam_rig.focus_on(b.pos)
				hud.show_callout("已定位「%s」（%d 人），右键点击即可追击。" % [b.name_zh, b.get_total_troops()], Color(0.98, 0.78, 0.40), 3.0)
			else:
				hud.show_callout("⚠ 附近暂无盗匪，可先按住 Space 扎营推进时间等待刷新。", UITheme.TEXT_MAIN, 2.4)
		"launch_battle_tutorial":
			if hud.battle_group_modal != null and hud.battle_group_modal.visible:
				hud.show_callout("已处于战前编组界面，点击「亲自指挥」即可开战。", UITheme.GOLD, 2.8)
				return
			if hud.is_any_modal_open():
				return
			var pending_b: CampaignParty = campaign.get_ai_party(campaign.pending_encounter_bandit_id) if not campaign.pending_encounter_bandit_id.is_empty() else null
			if pending_b != null:
				hud.battle_group_modal.open_encounter(campaign, pending_b, _unit_textures)
				hud.sync_tutorial_overlay()
				return
			var target_b: CampaignParty = campaign.find_nearest_weak_bandit(campaign.player.pos)
			if target_b == null or (campaign.is_tutorial_campaign and target_b.id != "tutorial_bandits" and target_b.pos.distance_to(campaign.player.pos) > 24.0):
				var spawned_b: CampaignParty = campaign._spawn_tutorial_bandit_near_player()
				if spawned_b != null:
					target_b = spawned_b
					_sync_all_overworld_tokens(0.0)
			if target_b == null:
				hud.show_callout("⚠ 附近暂无可迎战盗匪，请先按住 Space 扎营推进时间等待刷新。", UITheme.TEXT_MAIN, 2.6)
				return
			target_b.encounter_cooldown = 0.0
			if target_b.id == "tutorial_bandits" or target_b.pos.distance_to(campaign.player.pos) <= 24.0:
				campaign.stop_player()
				campaign.pending_encounter_bandit_id = target_b.id
				cam_rig.focus_on(target_b.pos)
				hud.battle_group_modal.open_encounter(campaign, target_b, _unit_textures)
				hud.sync_tutorial_overlay()
				hud.show_callout("已打开「%s」战前编组，点击「亲自指挥」即可开战。" % target_b.name_zh, UITheme.GOLD, 3.0)
			else:
				campaign.order_intercept_bandit(target_b.id)
				campaign.time_paused = false
				cam_rig.focus_on(target_b.pos)
				hud.show_callout("已下令追击「%s」（%d 人），接触后即可排兵开战。" % [target_b.name_zh, target_b.get_total_troops()], UITheme.GOLD, 3.0)
				_check_pending_campaign_triggers()


func _on_tutorial_finished(_track: String) -> void:
	_sync_hints_with_tutorial(true)
	hud.show_callout("新手引导已完成，现可在穹下大陆自由行动。", Color(0.66, 0.98, 0.68), 3.8)


# =========================================================================
# Just-in-Time Contextual Hints Integration
# =========================================================================

func _sync_hints_with_tutorial(save_if_changed: bool = true) -> void:
	if campaign == null:
		return
	var before_n: int = campaign.hints.seen.size()
	campaign.hints.sync_tutorial_steps(GameSession.tutorial.completed_steps)
	if save_if_changed and not _showcase and campaign.hints.seen.size() != before_n:
		HintPrefsStore.save_prefs(campaign.hints.export_prefs())


func _update_idle_hint_tracker(delta: float) -> void:
	if campaign == null or campaign.player == null:
		return
	var moving_or_resting: bool = campaign.player.is_moving or campaign.waiting_in_camp or not campaign.resting_settlement_id.is_empty()
	if moving_or_resting:
		if _idle_not_camping_sec > 0.0:
			_idle_not_camping_sec = 0.0
			_idle_hint_eval_done = false
			campaign.hints.record_activity("idle_not_camping_sec", 0.0)
		return
	if campaign.time_paused:
		return
	_idle_not_camping_sec += maxf(0.0, delta)
	campaign.hints.record_activity("idle_not_camping_sec", _idle_not_camping_sec)
	var idle_req: float = campaign.hints.get_rule_float("camp_idle_sec", 30.0)
	if not _idle_hint_eval_done and _idle_not_camping_sec >= idle_req:
		_idle_hint_eval_done = true
		campaign.hints.evaluate_state(campaign)


func _has_pending_campaign_triggers() -> bool:
	if campaign == null:
		return false
	if not campaign.crown.ending.is_empty() and not campaign.crown.ending_seen:
		return true
	if not campaign.pending_join_battle_id.is_empty():
		return true
	if not campaign.pending_encounter_bandit_id.is_empty():
		return true
	if not campaign.lord_relations.pending_lord_id.is_empty():
		return true
	if not campaign.pending_settlement_id.is_empty():
		return true
	return false


func _poll_contextual_hints(modal_open: bool) -> void:
	if campaign == null or hud == null or _in_battle_transition or _showcase:
		return
	if not campaign.hints.enabled:
		return
	if _has_pending_campaign_triggers():
		return
	var tut_active: bool = GameSession.tutorial.active and GameSession.tutorial.track == "campaign"
	if tut_active:
		return
	if (
		(hud.ending_modal != null and hud.ending_modal.visible)
		or (hud.pause_menu_modal != null and hud.pause_menu_modal.visible)
		or (hud.battle_group_modal != null and hud.battle_group_modal.visible)
		or (hud.lord_dialogue_modal != null and hud.lord_dialogue_modal.visible)
		or (hud.save_load_modal != null and hud.save_load_modal.visible)
		or (hud.encyclopedia_modal != null and hud.encyclopedia_modal.visible)
		or hud.is_debrief_open()
		or hud.is_save_confirm_open()
	):
		return

	var ctx: String = ""
	if hud.settlement_modal != null and hud.settlement_modal.visible:
		ctx = "settlement"
	elif hud.party_modal != null and hud.party_modal.visible:
		ctx = "party_modal"
	elif not modal_open:
		ctx = "map"
	if ctx.is_empty():
		return

	var now_ms: int = Time.get_ticks_msec()
	if ctx == "settlement":
		if hud.settlement_modal.has_active_inline_hint():
			return
		var s_hint: Dictionary = campaign.hints.pop_ready(now_ms, ctx, campaign, tut_active)
		if not s_hint.is_empty():
			hud.settlement_modal.present_inline_hint(s_hint)
			var s_hl: String = String(s_hint.get("highlight", ""))
			if not s_hl.is_empty():
				hud.call_deferred("pulse_hint_anchor", s_hl)
		return

	if hud.hint_card == null or hud.hint_card.is_expanded():
		return
	var m_hint: Dictionary = campaign.hints.pop_ready(now_ms, ctx, campaign, tut_active)
	if not m_hint.is_empty():
		var auto_hide: float = campaign.hints.get_rule_float("card_auto_hide_sec", 14.0)
		hud.hint_card.present(m_hint, auto_hide)
		var m_hl: String = String(m_hint.get("highlight", ""))
		if not m_hl.is_empty() and m_hl != "party.upgrade_button":
			hud.call_deferred("pulse_hint_anchor", m_hl)


func _dismiss_hint_and_save(hint_id: String) -> void:
	if campaign == null or hint_id.is_empty():
		return
	campaign.hints.dismiss(hint_id, campaign.get_current_day())
	if _showcase:
		return
	HintPrefsStore.save_prefs(campaign.hints.export_prefs())


func _restore_hint_pause_if_needed() -> void:
	if not _hint_pause_active or campaign == null:
		return
	_hint_pause_active = false
	campaign.time_paused = _hint_saved_paused
	hud.refresh_hud(campaign, cam_rig.focus_xz)


func _on_hint_pause_state_requested(should_pause: bool) -> void:
	if campaign == null:
		return
	if should_pause:
		if not _hint_pause_active:
			_hint_saved_paused = campaign.time_paused
			_hint_pause_active = true
			campaign.time_paused = true
			hud.refresh_hud(campaign, cam_rig.focus_xz)
	else:
		_restore_hint_pause_if_needed()


func _on_hint_encyclopedia_requested(concept_key: String, hint_id: String) -> void:
	_dismiss_hint_and_save(hint_id)
	_restore_hint_pause_if_needed()
	if not concept_key.is_empty():
		if campaign != null:
			campaign.hints.record_activity("opened_encyclopedia", true)
		hud.open_encyclopedia(concept_key)
		hud.sync_tutorial_overlay()


func _on_hint_action_requested(action: Dictionary, highlight_id: String, hint_id: String) -> void:
	_dismiss_hint_and_save(hint_id)
	_restore_hint_pause_if_needed()
	if campaign == null:
		return
	var act_type: String = String(action.get("type", "none"))
	var act_arg: String = String(action.get("arg", ""))
	match act_type:
		"open_encyclopedia":
			if not act_arg.is_empty():
				campaign.hints.record_activity("opened_encyclopedia", true)
				hud.open_encyclopedia(act_arg)
				hud.sync_tutorial_overlay()
		"focus_nearest":
			var kind: String = act_arg if not act_arg.is_empty() else "town"
			var target_s: CampaignSettlement = _find_nearest_settlement_of_kind(kind)
			if target_s != null:
				cam_rig.focus_on(target_s.pos)
				hud.show_callout("已定位最近据点「%s」" % target_s.name_zh, UITheme.GOLD, 2.4)
		"focus_settlement":
			var specific_s: CampaignSettlement = _resolve_settlement_target(act_arg)
			if specific_s != null:
				cam_rig.focus_on(specific_s.pos)
				hud.show_callout("已定位「%s」" % specific_s.name_zh, UITheme.GOLD, 2.4)
		"open_party":
			if not hud.are_management_screens_blocked():
				hud.switch_management_screen(CampaignTopNav.TAB_PARTY)
			if not highlight_id.is_empty():
				hud.call_deferred("pulse_hint_anchor", highlight_id)
				return
		"open_character":
			if not hud.are_management_screens_blocked():
				hud.switch_management_screen(CampaignTopNav.TAB_CHARACTER)
		"open_quests":
			if not hud.are_management_screens_blocked():
				hud.switch_management_screen(CampaignTopNav.TAB_JOURNAL)
		"open_kingdom":
			if not hud.are_management_screens_blocked():
				hud.switch_management_screen(CampaignTopNav.TAB_KINGDOM)
		_:
			pass
	if not highlight_id.is_empty():
		hud.call_deferred("pulse_hint_anchor", highlight_id)


func _on_hint_dismissed(hint_id: String) -> void:
	_dismiss_hint_and_save(hint_id)
	_restore_hint_pause_if_needed()


func _on_hint_muted(group_id: String, hint_id: String) -> void:
	if campaign != null and not group_id.is_empty():
		campaign.hints.mute(group_id)
	_dismiss_hint_and_save(hint_id)
	_restore_hint_pause_if_needed()


func _on_hints_prefs_changed() -> void:
	if campaign == null or hud == null:
		return
	if not campaign.hints.enabled:
		if hud.hint_card != null:
			hud.hint_card.clear_without_dismiss()
		if hud.settlement_modal != null:
			hud.settlement_modal.clear_inline_hint()


func _find_nearest_settlement_of_kind(kind: String) -> CampaignSettlement:
	if campaign == null or campaign.player == null:
		return null
	var best: CampaignSettlement = null
	var best_d: float = INF
	var fallback: CampaignSettlement = null
	var fb_d: float = INF
	for s: CampaignSettlement in campaign.settlements:
		if s.kind != kind:
			continue
		var d: float = s.pos.distance_squared_to(campaign.player.pos)
		if d < fb_d:
			fb_d = d
			fallback = s
		if not campaign.is_faction_hostile_to_player(s.faction_id) and d < best_d:
			best_d = d
			best = s
	return best if best != null else fallback


func _resolve_settlement_target(arg: String) -> CampaignSettlement:
	if campaign == null:
		return null
	if not arg.is_empty():
		var by_id: CampaignSettlement = campaign.get_settlement(arg)
		if by_id != null:
			return by_id
		for s: CampaignSettlement in campaign.settlements:
			if s.name_zh == arg:
				return s
	var nearest_v: CampaignSettlement = _find_nearest_settlement_of_kind("village")
	return nearest_v if nearest_v != null else _find_nearest_settlement_of_kind("town")
