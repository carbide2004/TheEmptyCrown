class_name BattleView
extends Node3D
## Main 2.5D Battlefield controller for Calardia.
## Bridges pure BattleWorld simulation with 3D sloped terrain, Billboard paper-soldier sprites,
## Layer-1 procedural paper-puppet animations, floating 3D squad banners, Total War drag-formation controls, and HUD.

const FIXED_SIM_DT: float = 1.0 / 30.0
const HUD_REFRESH_INTERVAL: float = 0.10
const RIGHT_DRAG_THRESHOLD_PX: float = 18.0
const LEFT_DRAG_THRESHOLD_PX: float = 10.0
const SOLDIER_BATCH_INIT_CAP: int = 64
const BATTLEFIELD_MM_AABB: AABB = AABB(Vector3(-90.0, -24.0, -90.0), Vector3(180.0, 72.0, 180.0))

const _SOLDIER_MM_SHADER_CODE: String = """
shader_type spatial;
render_mode cull_disabled, depth_draw_opaque, diffuse_lambert, specular_disabled;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_disable;
uniform vec4 tint_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform float alpha_scissor : hint_range(0.0, 1.0) = 0.5;

varying vec3 v_face_normal_view;

void vertex() {
	if (INSTANCE_CUSTOM.x < 0.0) {
		UV.x = 1.0 - UV.x;
	}
	// Living soldiers (INSTANCE_CUSTOM.z >= 0.0): cylindrical Y-axis billboard + local Z card lean (INSTANCE_CUSTOM.y)
	// Dead soldiers (INSTANCE_CUSTOM.z < 0.0): render directly with exact 3D slope-aligned instance Transform3D
	if (INSTANCE_CUSTOM.z >= 0.0) {
		vec3 cam_z = vec3(MAIN_CAM_INV_VIEW_MATRIX[2].x, 0.0, MAIN_CAM_INV_VIEW_MATRIX[2].z);
		float cam_z_len = length(cam_z);
		vec3 fwd_z = cam_z_len > 0.0001 ? (cam_z / cam_z_len) : vec3(0.0, 0.0, 1.0);
		vec3 up_y = vec3(0.0, 1.0, 0.0);
		vec3 right_x = normalize(cross(up_y, fwd_z));
		float tilt = INSTANCE_CUSTOM.y;
		float ct = cos(tilt);
		float st = sin(tilt);
		vec3 r_tilted = right_x * ct + up_y * st;
		vec3 u_tilted = -right_x * st + up_y * ct;
		float sx = length(MODEL_MATRIX[0].xyz);
		float sy = length(MODEL_MATRIX[1].xyz);
		float sz = length(MODEL_MATRIX[2].xyz);
		MODELVIEW_MATRIX = VIEW_MATRIX * mat4(
			vec4(r_tilted * sx, 0.0),
			vec4(u_tilted * sy, 0.0),
			vec4(fwd_z * sz, 0.0),
			MODEL_MATRIX[3]
		);
		MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
	}
	v_face_normal_view = normalize(MODELVIEW_NORMAL_MATRIX * NORMAL);
}

void fragment() {
	vec4 tex = texture(albedo_tex, UV);
	vec4 col = tex * tint_color * COLOR;
	ALPHA = col.a;
	ALPHA_SCISSOR_THRESHOLD = alpha_scissor;
	ALBEDO = col.rgb;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
	// Point normal to world-up in view space so sky ambient is uniform across 0..360 camera yaw.
	NORMAL = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
}

void light() {
	float ndl_up = clamp(dot(NORMAL, LIGHT), 0.0, 1.0);
	float ndl_face = dot(normalize(v_face_normal_view), LIGHT) * 0.5 + 0.5;
	float wrap = mix(0.48 + ndl_up * 0.42, ndl_face, 0.14);
	DIFFUSE_LIGHT += wrap * ATTENUATION * LIGHT_COLOR / PI;
}
"""

static var _soldier_mm_shader: Shader = null


class SoldierVisRec extends RefCounted:
	var soldier: SoldierSim
	var mm: MultiMesh
	var inst_idx: int = 0
	var shadow_idx: int = -1
	var shadow_basis: Basis = Basis.IDENTITY
	var cmd_ring: MeshInstance3D = null
	var base_h: float = 2.0
	var flip_x: float = 1.0
	var target_flip: float = 1.0
	var dead_switched: bool = false
	var dead_settled: bool = false
	var dead_yaw: float = 0.0
	var dust_timer: float = 0.0
	var streak_timer: float = 0.0
	var prev_pos: Vector2 = Vector2.ZERO
	var prev_anim_phase: float = 0.0
	var base_modulate: Color = Color.WHITE
	var last_modulate: Color = Color.WHITE

var registry: DataRegistry
var world: BattleWorld
var current_params: BattleSceneParams = BattleSceneParams.create_field_default(104729)
var terrain_view: TerrainMeshView
var siege_castle_view: SiegeCastleView = null
var village_view: VillageBattleView = null
var rts_camera: RTSCamera
var hud: BattleHUD
var audio_view: BattleAudioView
var vfx_view: BattleVfxView
var gizmo_view: FormationGizmoView
var tutorial_director: TutorialDirector

var _world_env: WorldEnvironment
var _sky_mat: ProceduralSkyMaterial
var _sun_light: DirectionalLight3D

var paused: bool = false
var time_scale: float = 1.0
## Cinematic mode (campaign prologue): no HUD, banners, rings, input or result modal. Both armies are AI-driven,
## the camera is owned by the director and battles are started with start_cinematic_battle().
var cinematic_mode: bool = false
## Count of cavalry charge impacts seen so far (cinematic director uses it to trigger slow motion).
var cinematic_impacts: int = 0
var _sim_accumulator: float = 0.0
var _hud_refresh_timer: float = 0.0
var _hud_dirty: bool = true
var _result_shown: bool = false
var _last_battle_result: BattleResult = null
var _reopen_result_on_setup_cancel: bool = false
var _paused_before_setup: bool = false
var _paused_before_settings: bool = false
var _suppress_start_horn: bool = false

# Custom pre-battle faction & roster state
var _is_campaign_battle: bool = false
var _campaign_setup: BattleSetup = null
var _is_tutorial_skirmish: bool = false
var _tutorial_setup: BattleSetup = null
var _tut_cam_init_focus: Vector2 = Vector2.ZERO
var _tut_cam_init_yaw: float = 0.0
var _tut_cam_init_dist: float = 42.0
var _has_custom_roster: bool = false
var _team0_faction: String = "aurelia"
var _team1_faction: String = "greystone"
var _team0_roster: Array[Dictionary] = []
var _team1_roster: Array[Dictionary] = []

# Visual containers
var _soldiers_root: Node3D
var _banners_root: Node3D
var _shadows_mmi: MultiMeshInstance3D
var _shadows_mm: MultiMesh

# Caches & per-entity visual state
var _unit_textures: Dictionary = {} # unit_id -> Texture2D
var _unit_is_fallback_tex: Dictionary = {} # unit_id -> bool
var _soldier_batches: Dictionary = {} # tex_key: String -> {mmi, mm, material, capacity, count, pixel_h, aspect}
var _soldier_visuals: Dictionary = {} # soldier_id -> SoldierVisRec
var _soldier_vis_list: Array[SoldierVisRec] = []
var _squad_banners: Dictionary = {} # squad_id -> Dictionary
var _resolved_team_colors: Dictionary = {} # team_id -> {"primary": Color, "secondary": Color}

# Shared ground shadow mesh & material
var _shadow_mesh: QuadMesh
var _shadow_mat: StandardMaterial3D

# Selection & Total War mouse state
var selected_squad_ids: Array[int] = []
var _lmb_down: bool = false
var _lmb_dragging: bool = false
var _lmb_start_screen: Vector2 = Vector2.ZERO
var _rmb_down: bool = false
var _rmb_dragging: bool = false
var _rmb_has_ground: bool = false
var _rmb_start_screen: Vector2 = Vector2.ZERO
var _rmb_start_ground: Vector2 = Vector2.ZERO
var _rmb_current_ground: Vector2 = Vector2.ZERO
var _visual_time: float = 0.0
const SHADOW_SPARE_CAPACITY: int = 240
var _next_shadow_idx: int = 0
var _selection_rings: Dictionary = {} # squad_id -> MeshInstance3D (ImmediateMesh ring)
var _sel_ring_state: Dictionary = {} # squad_id -> Vector3(cx, cz, radius) dirty cache
var _sel_ring_mat: StandardMaterial3D = null
## Showcase HUD view (GameSession.showcase_mode at _ready, non-cinematic): the director starts battles
## with start_showcase_battle(), real mouse/keyboard input is ignored and the camera is scripted.
var _showcase: bool = false


func _ready() -> void:
	_setup_environment()
	_setup_shared_resources()
	_setup_scene_roots()
	GameSettings.ensure_loaded_and_applied(get_tree())
	if not cinematic_mode and not GameSession.showcase_mode:
		if audio_view != null:
			audio_view.set_muted(GameSettings.sfx_muted)
		if hud != null:
			hud.set_muted(GameSettings.sfx_muted)

	var campaign: CampaignWorld = GameSession.active_campaign as CampaignWorld if GameSession.is_campaign_battle() else null
	registry = campaign.registry if campaign != null else DataRegistry.new()
	if not registry.is_loaded() and not registry.load_all():
		push_error("BattleView: Could not load data/*.json!")
		return

	_preload_unit_textures()
	if cinematic_mode:
		rts_camera.input_enabled = false
		rts_camera.set_process(false)
		rts_camera.set_process_unhandled_input(false)
		return
	hud.init_pre_battle(registry)
	if GameSession.showcase_mode:
		# Showcase director drives this view: no auto-started battle, setup modal, horn or BGM changes.
		_showcase = true
		rts_camera.input_enabled = false
		return
	if GameSession.is_campaign_battle():
		_is_campaign_battle = true
		_campaign_setup = GameSession.pending_battle_setup
		_is_tutorial_skirmish = false
		_tutorial_setup = null
		current_params = _campaign_setup.scene_params.duplicate_params()
		hud.set_campaign_battle_mode(true)
		_start_battle_with_params(current_params)
	elif GameSession.is_tutorial_skirmish:
		_is_campaign_battle = false
		_campaign_setup = null
		_is_tutorial_skirmish = true
		_tutorial_setup = BattleSetup.create_tutorial_battle(registry)
		current_params = _tutorial_setup.scene_params.duplicate_params()
		hud.set_campaign_battle_mode(false)
		_team0_roster = BattleSetup.create_default_faction_roster(registry, _team0_faction, false)
		_team1_roster = BattleSetup.create_default_faction_roster(registry, _team1_faction, false)
		_start_battle_with_params(current_params)
	else:
		_is_campaign_battle = false
		_campaign_setup = null
		_is_tutorial_skirmish = false
		_tutorial_setup = null
		current_params.base_team1_ai_tier = clampi(current_params.team1_ai_tier, 1, 5)
		current_params.team1_ai_tier = GameSession.resolve_enemy_ai_tier(current_params.base_team1_ai_tier)
		hud.set_campaign_battle_mode(false)
		_team0_roster = BattleSetup.create_default_faction_roster(registry, _team0_faction, current_params.is_siege())
		_team1_roster = BattleSetup.create_default_faction_roster(registry, _team1_faction, current_params.is_siege())
		_suppress_start_horn = true
		_start_new_battle()
		_suppress_start_horn = false
		_open_pre_battle_setup(true)


func _setup_environment() -> void:
	# Dramatic golden-hour medieval lighting + biome-adaptive sky & fog + ACES tone map
	var env: Environment = Environment.new()
	var sky: Sky = Sky.new()
	_sky_mat = ProceduralSkyMaterial.new()
	_sky_mat.sun_angle_max = 18.0
	sky.sky_material = _sky_mat

	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.72
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.06
	env.fog_enabled = true
	env.fog_density = 0.0026
	env.fog_sky_affect = 0.35

	_world_env = WorldEnvironment.new()
	_world_env.name = "WorldEnvironment"
	_world_env.environment = env
	add_child(_world_env)

	_sun_light = DirectionalLight3D.new()
	_sun_light.name = "SunLight"
	_sun_light.light_color = Color(1.0, 0.91, 0.76)
	_sun_light.light_energy = 1.56
	_sun_light.shadow_enabled = true
	_sun_light.shadow_bias = 0.04
	_sun_light.directional_shadow_max_distance = 175.0
	# Lower golden-hour sun angle creates crisp sunlit vs cool shadowed hillside relief
	_sun_light.rotation_degrees = Vector3(-28.0, -38.0, 0.0)
	add_child(_sun_light)

	_apply_biome_atmosphere("temperate")


func _apply_biome_atmosphere(biome: String) -> void:
	if _world_env == null or _world_env.environment == null or _sky_mat == null or _sun_light == null:
		return
	var env: Environment = _world_env.environment
	match biome:
		"highland":
			_sky_mat.sky_top_color = Color(0.36, 0.48, 0.56)
			_sky_mat.sky_horizon_color = Color(0.68, 0.74, 0.72)
			_sky_mat.ground_horizon_color = Color(0.42, 0.48, 0.42)
			_sky_mat.ground_bottom_color = Color(0.20, 0.24, 0.20)
			env.fog_light_color = Color(0.65, 0.71, 0.70)
			env.fog_density = 0.0033
			env.ambient_light_energy = 0.74
			_sun_light.light_color = Color(0.98, 0.92, 0.82)
			_sun_light.light_energy = 1.48
		"snow":
			_sky_mat.sky_top_color = Color(0.52, 0.64, 0.78)
			_sky_mat.sky_horizon_color = Color(0.84, 0.89, 0.94)
			_sky_mat.ground_horizon_color = Color(0.72, 0.77, 0.82)
			_sky_mat.ground_bottom_color = Color(0.46, 0.50, 0.56)
			env.fog_light_color = Color(0.82, 0.87, 0.92)
			env.fog_density = 0.0030
			env.ambient_light_energy = 0.80
			_sun_light.light_color = Color(0.96, 0.96, 1.0)
			_sun_light.light_energy = 1.46
		"steppe":
			_sky_mat.sky_top_color = Color(0.52, 0.58, 0.66)
			_sky_mat.sky_horizon_color = Color(0.88, 0.78, 0.60)
			_sky_mat.ground_horizon_color = Color(0.66, 0.54, 0.36)
			_sky_mat.ground_bottom_color = Color(0.38, 0.30, 0.18)
			env.fog_light_color = Color(0.84, 0.74, 0.56)
			env.fog_density = 0.0028
			env.ambient_light_energy = 0.72
			_sun_light.light_color = Color(1.0, 0.86, 0.64)
			_sun_light.light_energy = 1.66
		"desert":
			_sky_mat.sky_top_color = Color(0.38, 0.62, 0.84)
			_sky_mat.sky_horizon_color = Color(0.95, 0.84, 0.62)
			_sky_mat.ground_horizon_color = Color(0.82, 0.68, 0.44)
			_sky_mat.ground_bottom_color = Color(0.54, 0.40, 0.22)
			env.fog_light_color = Color(0.93, 0.82, 0.60)
			env.fog_density = 0.0029
			env.ambient_light_energy = 0.76
			_sun_light.light_color = Color(1.0, 0.90, 0.70)
			_sun_light.light_energy = 1.72
		_:
			# Temperate golden-hour
			_sky_mat.sky_top_color = Color(0.42, 0.55, 0.70)
			_sky_mat.sky_horizon_color = Color(0.82, 0.77, 0.66)
			_sky_mat.ground_horizon_color = Color(0.54, 0.50, 0.38)
			_sky_mat.ground_bottom_color = Color(0.26, 0.25, 0.19)
			env.fog_light_color = Color(0.78, 0.74, 0.64)
			env.fog_density = 0.0026
			env.ambient_light_energy = 0.72
			_sun_light.light_color = Color(1.0, 0.91, 0.76)
			_sun_light.light_energy = 1.56


func _setup_shared_resources() -> void:
	_shadow_mesh = QuadMesh.new()
	_shadow_mesh.size = Vector2(1.45, 0.95)
	_shadow_mesh.orientation = PlaneMesh.FACE_Y
	_shadow_mat = StandardMaterial3D.new()
	_shadow_mat.albedo_texture = ViewAssetUtils.get_soft_shadow_texture()
	_shadow_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_shadow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_shadow_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED


func _setup_scene_roots() -> void:
	terrain_view = TerrainMeshView.new()
	terrain_view.name = "TerrainMeshView"
	add_child(terrain_view)

	rts_camera = RTSCamera.new()
	rts_camera.name = "RTSCamera"
	add_child(rts_camera)

	_soldiers_root = Node3D.new()
	_soldiers_root.name = "SoldiersRoot"
	add_child(_soldiers_root)

	_banners_root = Node3D.new()
	_banners_root.name = "BannersRoot"
	add_child(_banners_root)

	vfx_view = BattleVfxView.new()
	vfx_view.name = "BattleVfxView"
	vfx_view.cinematic = cinematic_mode
	add_child(vfx_view)

	audio_view = BattleAudioView.new()
	audio_view.name = "BattleAudioView"
	add_child(audio_view)
	if cinematic_mode:
		return

	gizmo_view = FormationGizmoView.new()
	gizmo_view.name = "FormationGizmoView"
	add_child(gizmo_view)

	tutorial_director = TutorialDirector.new()
	tutorial_director.name = "TutorialDirector"
	add_child(tutorial_director)
	tutorial_director.squad_spawned.connect(spawn_squad_visuals)
	tutorial_director.camera_repositioned.connect(_reset_tutorial_camera_baseline)

	hud = BattleHUD.new()
	hud.name = "BattleHUD"
	add_child(hud)
	hud.squad_card_clicked.connect(_on_hud_squad_card_clicked)
	hud.formation_requested.connect(_apply_formation_to_selected)
	hud.pause_toggled.connect(_toggle_pause)
	hud.speed_toggled.connect(_toggle_speed)
	hud.conclude_pursuit_requested.connect(func() -> void:
		if world != null and world.conclude_pursuit_victory():
			_hud_dirty = true
	)
	hud.mute_toggled.connect(_toggle_mute)
	hud.restart_requested.connect(_start_new_battle)
	hud.setup_requested.connect(func() -> void: _open_pre_battle_setup(true))
	hud.custom_battle_requested.connect(_on_custom_battle_configured)
	hud.setup_cancelled.connect(_on_pre_battle_cancelled)
	hud.minimap_camera_requested.connect(_on_minimap_camera_focus)
	hud.minimap_order_requested.connect(_on_minimap_tactical_order)
	hud.return_to_campaign_requested.connect(_on_return_to_campaign)
	hud.retreat_to_campaign_requested.connect(_on_retreat_to_campaign)
	hud.main_menu_requested.connect(_on_main_menu_requested)
	hud.ai_takeover_toggled.connect(_toggle_ai_takeover)
	hud.tutorial_toggle_requested.connect(_on_tutorial_toggle)
	hud.tutorial_finished.connect(_on_tutorial_finished)
	hud.settings_requested.connect(_open_settings_modal)
	hud.settings_closed.connect(_on_settings_closed)
	hud.sfx_mute_changed.connect(_on_settings_sfx_mute_changed)
	hud.npc_ai_difficulty_changed.connect(_on_settings_npc_ai_difficulty_changed)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_cancel_mouse_drags()


func _cancel_mouse_drags() -> void:
	_lmb_down = false
	_lmb_dragging = false
	_rmb_down = false
	_rmb_dragging = false
	if hud != null:
		hud.set_box_select(false)
	if gizmo_view != null:
		gizmo_view.clear_preview(hud)
	if rts_camera != null:
		rts_camera.cancel_mouse_drag()


func _open_pre_battle_setup(allow_cancel: bool) -> void:
	_cancel_mouse_drags()
	_reopen_result_on_setup_cancel = (world != null and world.battle_over and _result_shown)
	_paused_before_setup = paused
	paused = true
	_hud_dirty = true
	hud.open_pre_battle(current_params, _team0_faction, _team0_roster, _team1_faction, _team1_roster, allow_cancel)


func _on_pre_battle_cancelled() -> void:
	paused = _paused_before_setup
	_hud_dirty = true
	if _reopen_result_on_setup_cancel or (world != null and world.battle_over and _result_shown):
		_reopen_result_on_setup_cancel = false
		if hud != null and world != null:
			var res: BattleResult = _last_battle_result if _last_battle_result != null else world.build_result()
			hud.show_result_modal(res, registry)


func _open_settings_modal() -> void:
	if hud == null or hud.is_settings_open():
		return
	_cancel_mouse_drags()
	_paused_before_settings = paused
	paused = true
	_hud_dirty = true
	hud.open_settings_modal()


func _on_settings_closed() -> void:
	paused = _paused_before_settings
	_hud_dirty = true


func _on_settings_sfx_mute_changed(m: bool) -> void:
	if audio_view != null:
		audio_view.set_muted(m)
	if hud != null:
		hud.set_muted(m)


func _on_settings_npc_ai_difficulty_changed(_tier: int) -> void:
	if cinematic_mode or _is_tutorial_skirmish or world == null or current_params == null:
		return
	var camp: CampaignWorld = GameSession.active_campaign as CampaignWorld if _is_campaign_battle else null
	if camp != null and camp.is_tutorial_campaign:
		return
	var base_tier: int = current_params.base_team1_ai_tier if current_params.base_team1_ai_tier > 0 else current_params.team1_ai_tier
	var resolved_tier: int = GameSession.resolve_enemy_ai_tier(base_tier)
	current_params.team1_ai_tier = resolved_tier
	if world.scene_params != null:
		world.scene_params.team1_ai_tier = resolved_tier
	world.enable_ai_for_team(1, true, resolved_tier)
	_hud_dirty = true
	if hud != null:
		hud.show_callout("敌军 AI 难度已调整为：%s" % world.get_ai_difficulty_label(1), Color(0.94, 0.84, 0.58), 2.4)


func _on_return_to_campaign() -> void:
	if world != null:
		GameSession.complete_campaign_battle(world.build_result(), false)
	CampaignSceneFlow.return_to_map(get_tree())


func _on_retreat_to_campaign() -> void:
	if world != null:
		if world.battle_over:
			_on_return_to_campaign()
			return
		if not world.get_withdraw_block_reason(0).is_empty():
			return
		GameSession.complete_campaign_battle(world.build_result(), true)
	CampaignSceneFlow.return_to_map(get_tree())


func _on_main_menu_requested() -> void:
	GameSession.start_skirmish_mode()
	get_tree().change_scene_to_file("res://scenes/main_menu.tscn")


func _on_custom_battle_configured(
	p_params: BattleSceneParams,
	f0: String,
	r0: Array[Dictionary],
	f1: String,
	r1: Array[Dictionary]
) -> void:
	_team0_faction = f0
	_team1_faction = f1
	_team0_roster = r0
	_team1_roster = r1
	_is_tutorial_skirmish = false
	_tutorial_setup = null
	GameSession.is_tutorial_skirmish = false
	_has_custom_roster = true
	_start_battle_with_params(p_params)


## Installs a director-prepared battlefield, including any simulation pre-roll.
func start_cinematic_battle(prepared_world: BattleWorld, terrain_bake: TerrainMeshView.TerrainBake) -> void:
	cinematic_mode = true
	cinematic_impacts = 0
	_sim_accumulator = 0.0
	_start_battle_with_params(prepared_world.scene_params, prepared_world, terrain_bake)
	paused = false


## Showcase HUD view: installs a director-prepared battlefield with the full tactical HUD, banners and
## gizmos (no start horn, callout or music change). Only valid when GameSession.showcase_mode was set.
func start_showcase_battle(prepared_world: BattleWorld, terrain_bake: TerrainMeshView.TerrainBake) -> void:
	if not _showcase:
		push_error("BattleView.start_showcase_battle needs GameSession.showcase_mode at _ready.")
		return
	_suppress_start_horn = true
	_start_battle_with_params(prepared_world.scene_params, prepared_world, terrain_bake)
	_suppress_start_horn = false
	paused = false


## Showcase director input hooks (same code paths as the real mouse/keyboard handlers).
func showcase_select(squad_ids: Array[int]) -> void:
	selected_squad_ids = squad_ids.duplicate()
	_hud_dirty = true


func showcase_box_select(p0: Vector2, p1: Vector2, shift_held: bool = false) -> void:
	if _showcase:
		_finish_box_select(p0, p1, shift_held)


func showcase_click(button: String, screen_pos: Vector2, shift_held: bool = false) -> void:
	if not _showcase:
		return
	if button == "right":
		_handle_right_click(screen_pos, shift_held)
	else:
		_handle_left_click(screen_pos, shift_held)


func showcase_key(keycode: int, shift_held: bool = false) -> void:
	if _showcase:
		_handle_key_press(keycode, shift_held)


func sync_cinematic_soldiers() -> void:
	_snapshot_soldier_prev_state()
	_sync_soldier_visuals(0.0)


func _snapshot_soldier_prev_state() -> void:
	for rec: SoldierVisRec in _soldier_vis_list:
		var s: SoldierSim = rec.soldier
		rec.prev_pos = s.pos
		rec.prev_anim_phase = s.anim_phase


## Shows/hides the whole battlefield (terrain, armies, sun) and pauses it while hidden.
func set_cinematic_active(active: bool) -> void:
	visible = active
	set_process(active)
	paused = not active
	if not active and audio_view != null:
		_stop_audio_recursive(audio_view)


static func _stop_audio_recursive(n: Node) -> void:
	for ch in n.get_children():
		if ch is AudioStreamPlayer:
			(ch as AudioStreamPlayer).stop()
		elif ch is AudioStreamPlayer3D:
			(ch as AudioStreamPlayer3D).stop()
		_stop_audio_recursive(ch)


## Shows/hides the tactical HUD (no-op in cinematic mode, which never builds one).
func set_hud_visible(v: bool) -> void:
	if hud != null:
		hud.visible = v


func get_world_environment() -> Environment:
	return _world_env.environment if _world_env != null else null


func get_sun_light() -> DirectionalLight3D:
	return _sun_light


func get_sky_material() -> ProceduralSkyMaterial:
	return _sky_mat


func _start_new_battle() -> void:
	_start_battle_with_params(current_params)


func _start_battle_with_params(p_params: BattleSceneParams, prepared_world: BattleWorld = null,
		terrain_bake: TerrainMeshView.TerrainBake = null) -> void:
	if p_params != null:
		current_params = p_params.duplicate_params()
	else:
		current_params = BattleSceneParams.create_field_default(104729)
	if current_params.base_team1_ai_tier <= 0:
		current_params.base_team1_ai_tier = clampi(current_params.team1_ai_tier, 1, 5)

	var start_tut_paused: bool = GameSession.tutorial.active and GameSession.tutorial.track == "battle" and GameSession.tutorial.step_index == 0
	paused = start_tut_paused
	time_scale = 1.0
	_sim_accumulator = 0.0
	_result_shown = false
	_last_battle_result = null
	_reopen_result_on_setup_cancel = false
	_cancel_mouse_drags()
	selected_squad_ids.clear()

	# Clear dynamic visual nodes & previous siege fortress
	for root_n in [_soldiers_root, _banners_root]:
		for ch in root_n.get_children():
			ch.queue_free()
	vfx_view.clear_all()
	if siege_castle_view != null:
		siege_castle_view.queue_free()
		siege_castle_view = null
	if village_view != null:
		village_view.queue_free()
		village_view = null

	_shadows_mmi = null
	_shadows_mm = null
	_soldier_batches.clear()
	_soldier_visuals.clear()
	_soldier_vis_list.clear()
	_squad_banners.clear()
	_selection_rings.clear()
	_sel_ring_state.clear()
	_hud_dirty = true
	_hud_refresh_timer = 0.0

	var setup: BattleSetup
	if prepared_world != null:
		world = prepared_world
		setup = world.setup
	else:
		if _is_campaign_battle and _campaign_setup != null:
			setup = _campaign_setup
		elif _is_tutorial_skirmish:
			_tutorial_setup = BattleSetup.create_tutorial_battle(registry)
			_tutorial_setup.battle_size_limit = GameSession.get_battle_size_limit()
			setup = _tutorial_setup
		elif _has_custom_roster:
			setup = BattleSetup.create_custom_battle(registry, current_params, _team0_faction, _team0_roster, _team1_faction, _team1_roster, GameSession.get_battle_size_limit())
		else:
			setup = BattleSetup.create_from_params(current_params)
			setup.battle_size_limit = GameSession.get_battle_size_limit()
		world = BattleWorld.new()
		if not world.initialize(setup, registry, true):
			push_error("BattleView: BattleWorld failed to initialize.")
			return

	_apply_biome_atmosphere(current_params.biome)
	terrain_view.build_from_heightfield(world.terrain, terrain_bake)

	_resolved_team_colors = BattleSetup.resolve_team_colors(registry, world.setup)
	var c0_dict: Dictionary = _resolved_team_colors[0] as Dictionary
	var c1_dict: Dictionary = _resolved_team_colors[1] as Dictionary
	var c0_pri: Color = c0_dict["primary"] as Color
	var c0_sec: Color = c0_dict["secondary"] as Color
	var c1_pri: Color = c1_dict["primary"] as Color
	var c1_sec: Color = c1_dict["secondary"] as Color

	if world.siege_layout != null:
		siege_castle_view = SiegeCastleView.new()
		siege_castle_view.name = "SiegeCastleView"
		siege_castle_view.labels_hidden = cinematic_mode
		add_child(siege_castle_view)
		siege_castle_view.build_castle(world.siege_layout, world.terrain, c0_pri, c0_sec, c1_pri, c1_sec,
			String(setup.team_factions.get(1, "greystone")))

	if world.village_layout != null:
		village_view = VillageBattleView.new()
		village_view.name = "VillageBattleView"
		village_view.labels_hidden = cinematic_mode
		add_child(village_view)
		village_view.build(world.terrain)

	rts_camera.terrain_ref = world.terrain
	if world.siege_layout != null:
		if world.siege_layout.has_wall_stage():
			rts_camera.reset_to_overview(Vector2(0.0, -8.0), 60.0, 0.0)
		else:
			rts_camera.reset_to_overview(Vector2(0.0, 2.0), 46.0, 0.0)
	elif world.village_layout != null:
		rts_camera.reset_to_overview(Vector2(0.0, 7.0), 49.0, 0.0)
	else:
		rts_camera.reset_to_overview(Vector2(0.0, 22.0), 42.0, 0.0)
	if cinematic_mode:
		_spawn_all_visuals()
		audio_view.start_battle(current_params.biome, false)
		return
	_reset_tutorial_camera_baseline()

	_spawn_all_visuals()
	hud.setup_for_battle(world, _unit_textures)
	hud.tutorial_panel.bind_state(GameSession.tutorial)
	hud.sync_tutorial_overlay()
	tutorial_director.begin(self, world, hud, rts_camera, _is_tutorial_skirmish)
	if audio_view != null:
		audio_view.start_battle(current_params.biome, not _suppress_start_horn)
		if hud != null:
			hud.set_muted(audio_view.muted)
	if not cinematic_mode and not _showcase:
		var bgm_ctx: String = "battle_siege" if world.siege_layout != null else "battle_field"
		var tree: SceneTree = get_tree()
		var bgm: Node = tree.root.get_node_or_null("BgmManager") if (tree != null and tree.root != null) else null
		if bgm != null:
			bgm.call("play_context", bgm_ctx, 1.2)

	# Select all player squads initially so player can command right away
	for sq in world.squads:
		if sq.team == 0 and not sq.is_allied_ai:
			selected_squad_ids.append(sq.id)

	if _showcase:
		return
	var f0_def: Dictionary = registry.get_faction(String(setup.team_factions.get(0, "aurelia")))
	var f1_def: Dictionary = registry.get_faction(String(setup.team_factions.get(1, "greystone")))
	var f0_name: String = String(f0_def.get("name_zh", "奥瑞恩王国"))
	var f1_name: String = String(f1_def.get("name_zh", "格雷石共和国"))
	var ai_badge: String = ""
	if world.get_ai_difficulty(0) > 0:
		ai_badge = " [AI观战: %s vs %s]" % [world.get_ai_difficulty_label(0), world.get_ai_difficulty_label(1)]
	else:
		ai_badge = " [敌AI: %s]" % world.get_ai_difficulty_label(1)
	if _is_tutorial_skirmish:
		var pause_tip: String = "（已暂停，按 Space 开始）" if paused else ""
		hud.show_callout("战场指挥演练%s" % pause_tip, Color(0.66, 0.96, 0.68), 4.2)
	elif _is_campaign_battle and not GameSession.pending_battle_title.is_empty():
		var camp_tut_tip: String = "（已暂停，按 Space 开始）" if (paused and GameSession.tutorial.active) else ""
		var mode_name: String = "攻城战" if world.siege_layout != null else "遭遇战"
		if world.village_layout != null:
			mode_name = world.village_layout.name_zh
		hud.show_callout("%s — %s%s%s" % [mode_name, GameSession.pending_battle_title, ai_badge, camp_tut_tip], Color(0.98, 0.84, 0.38), 3.8)
	elif world.siege_layout != null:
		hud.show_callout("云梯攻城战 — %s 攻打 %s%s" % [f0_name, f1_name, ai_badge], Color(0.98, 0.80, 0.36), 3.6)
	else:
		hud.show_callout("野外遭遇战 — %s vs %s%s" % [f0_name, f1_name, ai_badge], Color(0.95, 0.82, 0.40), 3.2)


func _preload_unit_textures() -> void:
	_unit_textures.clear()
	_unit_is_fallback_tex.clear()

	for uid in registry.get_all_unit_ids():
		var udef: Dictionary = registry.get_unit(uid)
		var spath: String = String(udef.get("sprite_path", ""))
		var loaded_tex: Texture2D = ViewAssetUtils.load_texture(spath) if not spath.is_empty() else null

		if loaded_tex != null:
			_unit_textures[uid] = loaded_tex
			_unit_is_fallback_tex[uid] = false
		else:
			_unit_textures[uid] = _generate_fallback_unit_texture(udef)
			_unit_is_fallback_tex[uid] = true


func _generate_fallback_unit_texture(udef: Dictionary) -> ImageTexture:
	## Compact dark-ink silhouette fallback if a unit PNG sprite is missing on disk.
	var img: Image = Image.create(128, 128, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var fdef: Dictionary = registry.get_faction(String(udef.get("faction", "aurelia")))
	var primary: Color = Color.from_string(String(fdef.get("primary_color", "#9E2A2B")), Color(0.62, 0.16, 0.17))
	var secondary: Color = Color.from_string(String(fdef.get("secondary_color", "#D4A338")), Color(0.83, 0.64, 0.22))
	var ink: Color = Color(0.10, 0.09, 0.08, 1.0)
	var mounted: bool = bool(udef.get("mounted", false))
	var x0: int = 24 if mounted else 40
	var x1: int = 104 if mounted else 88
	var y0: int = 26 if mounted else 32
	var y1: int = 120
	for y in range(y0, y1):
		for x in range(x0, x1):
			var is_border: bool = (x - x0 < 3) or (x1 - 1 - x < 3) or (y - y0 < 3) or (y1 - 1 - y < 3)
			var is_stripe: bool = (y >= 72 and y <= 84)
			img.set_pixel(x, y, ink if is_border else (secondary if is_stripe else primary))
	return ImageTexture.create_from_image(img)


func _spawn_all_visuals() -> void:
	# Create a single batched MultiMeshInstance3D for all soldier ground shadows (1 draw call).
	# Capacity grows dynamically when mid-battle reinforcement waves arrive.
	_shadows_mm = MultiMesh.new()
	_shadows_mm.transform_format = MultiMesh.TRANSFORM_3D
	_shadows_mm.mesh = _shadow_mesh
	_shadows_mm.instance_count = maxi(64, world.all_soldiers.size() + SHADOW_SPARE_CAPACITY)
	_shadows_mm.visible_instance_count = 0
	_next_shadow_idx = 0
	_shadows_mmi = MultiMeshInstance3D.new()
	_shadows_mmi.name = "SoldierShadowsMultiMesh"
	_shadows_mmi.multimesh = _shadows_mm
	_shadows_mmi.material_override = _shadow_mat
	_shadows_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_shadows_mmi.custom_aabb = BATTLEFIELD_MM_AABB
	_soldiers_root.add_child(_shadows_mmi)

	for sq in world.squads:
		spawn_squad_visuals(sq)


func _ensure_shadow_capacity(needed: int) -> void:
	if _shadows_mm == null or needed <= _shadows_mm.instance_count:
		return
	var old_count: int = _next_shadow_idx
	var new_cap: int = maxi(needed + SHADOW_SPARE_CAPACITY, _shadows_mm.instance_count * 2)
	var saved_xfs: Array[Transform3D] = []
	saved_xfs.resize(old_count)
	for i in range(old_count):
		saved_xfs[i] = _shadows_mm.get_instance_transform(i)
	_shadows_mm.instance_count = new_cap
	for i in range(old_count):
		_shadows_mm.set_instance_transform(i, saved_xfs[i])
	_shadows_mm.visible_instance_count = old_count


func _get_or_create_soldier_batch(tex: Texture2D, is_fallback: bool) -> Dictionary:
	var tex_id: int = tex.get_instance_id() if tex != null else 0
	var tex_key: String = "%d_%d" % [tex_id, 1 if is_fallback else 0]
	if _soldier_batches.has(tex_key):
		return _soldier_batches[tex_key] as Dictionary

	if _soldier_mm_shader == null:
		_soldier_mm_shader = Shader.new()
		_soldier_mm_shader.code = _SOLDIER_MM_SHADER_CODE

	var tex_w: float = float(tex.get_width()) if tex != null else 512.0
	var tex_h: float = float(tex.get_height()) if tex != null else 512.0
	var aspect: float = tex_w / maxf(1.0, tex_h)
	var bottom_margin_px: float = 14.0 if is_fallback else 28.0
	var pivot_y: float = 0.5 - (bottom_margin_px / maxf(1.0, tex_h))

	# Unit-height QuadMesh with exact bottom-center foot pivot at local (0, 0, 0)
	var quad: QuadMesh = QuadMesh.new()
	quad.size = Vector2(aspect, 1.0)
	quad.center_offset = Vector3(0.0, pivot_y, 0.0)

	var mat: ShaderMaterial = ShaderMaterial.new()
	mat.shader = _soldier_mm_shader
	mat.set_shader_parameter("albedo_tex", tex)
	mat.set_shader_parameter("tint_color", Color.WHITE)
	mat.set_shader_parameter("alpha_scissor", 0.5)

	var mm: MultiMesh = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = quad
	mm.instance_count = SOLDIER_BATCH_INIT_CAP
	mm.visible_instance_count = 0

	var mmi: MultiMeshInstance3D = MultiMeshInstance3D.new()
	mmi.name = "SoldierBatch_%s" % tex_key
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.custom_aabb = BATTLEFIELD_MM_AABB
	_soldiers_root.add_child(mmi)

	var batch: Dictionary = {
		"mmi": mmi,
		"mm": mm,
		"material": mat,
		"capacity": SOLDIER_BATCH_INIT_CAP,
		"count": 0,
		"pixel_h": tex_h,
		"aspect": aspect,
	}
	_soldier_batches[tex_key] = batch
	return batch


func _grow_soldier_batch(batch: Dictionary, min_capacity: int) -> void:
	var mm: MultiMesh = batch["mm"] as MultiMesh
	var old_count: int = int(batch["count"])
	var old_cap: int = int(batch["capacity"])
	var new_cap: int = maxi(min_capacity, old_cap * 2)

	var saved_xfs: Array[Transform3D] = []
	var saved_cols: Array[Color] = []
	var saved_cust: Array[Color] = []
	saved_xfs.resize(old_count)
	saved_cols.resize(old_count)
	saved_cust.resize(old_count)
	for i in range(old_count):
		saved_xfs[i] = mm.get_instance_transform(i)
		saved_cols[i] = mm.get_instance_color(i)
		saved_cust[i] = mm.get_instance_custom_data(i)

	mm.instance_count = new_cap
	for i in range(old_count):
		mm.set_instance_transform(i, saved_xfs[i])
		mm.set_instance_color(i, saved_cols[i])
		mm.set_instance_custom_data(i, saved_cust[i])
	mm.visible_instance_count = old_count
	batch["capacity"] = new_cap


## Builds batched MultiMesh soldier puppets, banner and (for the player) selection ring for one squad.
## Called for the starting roster and for squads spawned mid-battle (reinforcements, tutorials).
func spawn_squad_visuals(sq: SquadSim) -> void:
	if _resolved_team_colors.is_empty():
		_resolved_team_colors = BattleSetup.resolve_team_colors(registry, world.setup)
	var tc_dict: Dictionary = _resolved_team_colors.get(sq.team, {}) as Dictionary
	var f_primary: Color = tc_dict.get("primary", Color(0.62, 0.16, 0.17) if sq.team == 0 else Color(0.18, 0.35, 0.24)) as Color
	var f_secondary: Color = tc_dict.get("secondary", Color(0.83, 0.64, 0.22) if sq.team == 0 else Color(0.75, 0.82, 0.78)) as Color

	var tex: Texture2D = _resolve_squad_texture(sq)
	var is_fallback: bool = bool(_unit_is_fallback_tex.get(sq.unit_id, false))
	var world_h: float = float(sq.unit_def.get("sprite_world_height", 2.6 if sq.is_mounted() else 2.0))

	if _shadows_mm != null:
		_ensure_shadow_capacity(_next_shadow_idx + sq.soldiers.size())

	# Spawn each soldier into its per-texture MultiMesh batch (mixed squads use each soldier's own sprite & scale!)
	for s in sq.soldiers:
		if _soldier_visuals.has(s.id):
			continue
		var shadow_idx: int = -1
		if _shadows_mm != null and _next_shadow_idx < _shadows_mm.instance_count:
			shadow_idx = _next_shadow_idx
			_next_shadow_idx += 1
			_shadows_mm.visible_instance_count = _next_shadow_idx
		var s_tex: Texture2D = tex
		var s_fallback: bool = is_fallback
		var s_world_h: float = world_h
		if sq.is_mixed and not s.unit_id.is_empty():
			var s_udef: Dictionary = s.unit_def if not s.unit_def.is_empty() else sq.unit_def
			s_tex = _resolve_unit_texture(s.unit_id, s_udef)
			s_fallback = bool(_unit_is_fallback_tex.get(s.unit_id, false))
			s_world_h = float(s_udef.get("sprite_world_height", 2.6 if s.mounted else 2.0))
		_spawn_soldier_visual(s, s_tex, s_world_h, s_fallback, f_secondary, shadow_idx)

	# The cinematic camera never shows the tactical banners.
	if not cinematic_mode and not _squad_banners.has(sq.id):
		_spawn_squad_banner(sq, f_primary, f_secondary)

	# Spawn selection ring under player-controllable squads
	if sq.team == 0 and not sq.is_allied_ai and not cinematic_mode and not _selection_rings.has(sq.id):
		# Terrain-hugging brushed ring, rebuilt each frame while selected (see _sync_squad_banners).
		if _sel_ring_mat == null:
			_sel_ring_mat = GroundMarkerKit.make_material(GroundMarkerKit.TEX_STROKE, GroundMarkerKit.COLOR_SELECT, 1)
		var ring: MeshInstance3D = GroundMarkerKit.make_instance(_banners_root, "SelRing_%d" % sq.id)
		ring.visible = false
		_selection_rings[sq.id] = ring


func _spawn_soldier_visual(
	s: SoldierSim,
	tex: Texture2D,
	world_h: float,
	is_fallback: bool,
	commander_gold: Color,
	shadow_idx: int
) -> void:
	var y: float = world.terrain.get_height(s.pos.x, s.pos.y)

	# Batched ground contact shadow in MultiMesh
	var sh_scale: float = 1.65 if s.mounted else 1.0
	var sh_basis: Basis = Basis.from_scale(Vector3(sh_scale, 1.0, sh_scale))
	if _shadows_mm != null and shadow_idx >= 0 and shadow_idx < _shadows_mm.instance_count:
		_shadows_mm.set_instance_transform(shadow_idx, Transform3D(sh_basis, Vector3(s.pos.x, y + 0.04, s.pos.y)))

	# Allocate instance slot in per-texture MultiMesh batch
	var batch: Dictionary = _get_or_create_soldier_batch(tex, is_fallback)
	var inst_idx: int = int(batch["count"])
	if inst_idx >= int(batch["capacity"]):
		_grow_soldier_batch(batch, inst_idx + 1)
	var mm: MultiMesh = batch["mm"] as MultiMesh
	batch["count"] = inst_idx + 1
	mm.visible_instance_count = inst_idx + 1

	var tex_h: float = float(batch["pixel_h"])
	var cmd_boost: float = 1.15 if (s.is_hero and s.is_commander) else (1.10 if (s.is_hero or s.is_commander) else 1.0)
	var ref_body_px: float = tex_h if is_fallback else (500.0 if s.mounted else 360.0)
	var pixel_size: float = (world_h * cmd_boost) / maxf(64.0, ref_body_px)
	var base_h: float = tex_h * pixel_size
	var base_mod_init: Color = Color(1.06, 1.02, 0.94, 1.0) if s.is_commander else Color.WHITE

	mm.set_instance_transform(
		inst_idx,
		Transform3D(Basis(Vector3(base_h, 0.0, 0.0), Vector3(0.0, base_h, 0.0), Vector3(0.0, 0.0, base_h)), Vector3(s.pos.x, y, s.pos.y))
	)
	mm.set_instance_color(inst_idx, base_mod_init)
	mm.set_instance_custom_data(inst_idx, Color(1.0, 0.0, 1.0, 0.0))

	# Commander / Hero halo crown disc beneath feet (only ~1-6 lightweight nodes total)
	var cmd_ring: MeshInstance3D = null
	if (s.is_commander or s.is_hero) and not cinematic_mode:
		cmd_ring = MeshInstance3D.new()
		cmd_ring.name = "CmdRing_%d" % s.id
		cmd_ring.mesh = GroundMarkerKit.flat_ring_mesh()
		var cr: float = 1.15 if s.is_commander else 0.95
		cmd_ring.scale = Vector3(cr, 1.0, cr)
		cmd_ring.position = Vector3(s.pos.x, y + 0.08, s.pos.y)
		cmd_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var ring_col: Color = Color(commander_gold.r, commander_gold.g, commander_gold.b, 0.92) if s.is_commander else Color(0.86, 0.84, 0.78, 0.85)
		cmd_ring.material_override = GroundMarkerKit.make_material(GroundMarkerKit.TEX_STROKE, ring_col, 1)
		_soldiers_root.add_child(cmd_ring)

	var rec: SoldierVisRec = SoldierVisRec.new()
	rec.soldier = s
	rec.mm = mm
	rec.inst_idx = inst_idx
	rec.shadow_idx = shadow_idx
	rec.shadow_basis = sh_basis
	rec.cmd_ring = cmd_ring
	rec.base_h = base_h
	rec.prev_pos = s.pos
	rec.prev_anim_phase = s.anim_phase
	rec.base_modulate = base_mod_init
	rec.last_modulate = base_mod_init
	_soldier_visuals[s.id] = rec
	_soldier_vis_list.append(rec)


func _spawn_squad_banner(sq: SquadSim, primary: Color, secondary: Color) -> void:
	var root: Node3D = Node3D.new()
	root.name = "Banner_%d" % sq.id
	_banners_root.add_child(root)

	var has_ranged: bool = sq.is_ranged()
	var has_thrown: bool = sq.has_thrown_weapon()
	var has_ammo_bar: bool = has_ranged or has_thrown
	var y_shift: float = 0.12 if has_ammo_bar else 0.0

	# Billboarded label for unit name, headcount & remaining ammo
	var label: Label3D = Label3D.new()
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.font_size = 38
	label.outline_modulate = Color(0.06, 0.05, 0.04, 0.95)
	label.modulate = BattleMinimap.ALLIED_SEC_COLOR if (sq.team == 0 and sq.is_allied_ai) else (secondary if sq.team == 0 else secondary.lerp(Color.WHITE, 0.25))
	label.pixel_size = 0.014
	label.outline_size = 8
	label.render_priority = 4
	label.outline_render_priority = 3
	label.position = Vector3(0.0, 1.07 + y_shift, 0.0)
	root.add_child(label)

	# Dark painted name plate behind the label: keeps the name legible over selection rings,
	# routes and busy terrain (sized to the text in _sync_squad_banners).
	var name_plate: MeshInstance3D = _make_banner_quad(Vector2(1.0, 0.66), Color(0.09, 0.075, 0.06, 0.82), true, 2)
	name_plate.position = label.position
	root.add_child(name_plate)

	# Stacked floating bar plate: Red Strength + Gold Morale + Teal Stamina (+ Blue/Amber Ammo if ranged/thrown)
	var bg_h: float = 0.75 if has_ammo_bar else 0.59
	var bar_bg: MeshInstance3D = _make_banner_quad(Vector2(2.68, bg_h), Color(0.08, 0.07, 0.06, 0.88), true, 0)
	bar_bg.position = Vector3(0.0, 0.31 if has_ammo_bar else 0.27, 0.0)
	root.add_child(bar_bg)

	var strength_fg: MeshInstance3D = _make_banner_quad(Vector2(2.52, 0.15), Color(0.70, 0.22, 0.18, 1.0), false, 1)
	strength_fg.position = Vector3(0.0, 0.44 + y_shift, 0.0)
	root.add_child(strength_fg)

	var morale_fg: MeshInstance3D = _make_banner_quad(Vector2(2.52, 0.13), Color(0.80, 0.64, 0.30, 1.0), false, 1)
	morale_fg.position = Vector3(0.0, 0.26 + y_shift, 0.0)
	root.add_child(morale_fg)

	var stamina_fg: MeshInstance3D = _make_banner_quad(Vector2(2.52, 0.12), Color(0.42, 0.62, 0.52, 1.0), false, 1)
	stamina_fg.position = Vector3(0.0, 0.09 + y_shift, 0.0)
	root.add_child(stamina_fg)

	var ammo_fg: MeshInstance3D = null
	var ammo_fg_mat: StandardMaterial3D = null
	if has_ammo_bar:
		var init_ammo_col: Color = Color(0.52, 0.64, 0.76, 1.0) if has_ranged else Color(0.76, 0.58, 0.34, 1.0)
		ammo_fg = _make_banner_quad(Vector2(2.52, 0.12), init_ammo_col, false, 1)
		ammo_fg.position = Vector3(0.0, 0.05, 0.0)
		root.add_child(ammo_fg)
		ammo_fg_mat = ammo_fg.material_override as StandardMaterial3D

	# Faction crest diamond badge
	var init_crest_col: Color = BattleMinimap.ALLIED_PRI_COLOR if (sq.team == 0 and sq.is_allied_ai) else primary
	var crest: MeshInstance3D = _make_banner_quad(Vector2(0.55, 0.68), init_crest_col, false, 1)
	crest.position = Vector3(0.0, 1.66 + y_shift, 0.0)
	root.add_child(crest)

	_squad_banners[sq.id] = {
		"root": root,
		"label": label,
		"name_plate": name_plate,
		"strength_fg": strength_fg,
		"morale_fg": morale_fg,
		"morale_fg_mat": morale_fg.material_override as StandardMaterial3D,
		"stamina_fg": stamina_fg,
		"stamina_fg_mat": stamina_fg.material_override as StandardMaterial3D,
		"ammo_fg": ammo_fg,
		"ammo_fg_mat": ammo_fg_mat,
		"ammo_is_thrown_only": (not has_ranged and has_thrown),
		"crest_mat": crest.material_override as StandardMaterial3D,
		"primary": primary,
		"secondary": secondary,
		"last_text": "",
	}


## Approximate world-space width of a Label3D string (CJK glyphs ~1 em, Latin/digits ~0.56 em).
func _estimate_label3d_width(text: String, label: Label3D) -> float:
	var em: float = 0.0
	for i in range(text.length()):
		em += 1.0 if text.unicode_at(i) >= 0x2E80 else 0.56
	return em * float(label.font_size) * label.pixel_size


func _make_banner_quad(size: Vector2, color: Color, use_alpha: bool, prio: int) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	var q: QuadMesh = QuadMesh.new()
	q.size = size
	mi.mesh = q
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = color
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.billboard_keep_scale = true
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.no_depth_test = true
	mat.render_priority = prio
	if use_alpha:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mi.material_override = mat
	return mi


func _process(delta: float) -> void:
	if world == null:
		return

	if rts_camera != null and hud != null and not cinematic_mode and not _showcase:
		rts_camera.input_enabled = not (hud.is_pre_battle_open() or hud.is_result_modal_open())
		if rts_camera.input_enabled:
			_poll_tutorial_camera_action()

	# Step simulation at fixed 30Hz substeps respecting pause & time_scale
	if not paused:
		var max_steps: int = 3
		_sim_accumulator = minf(_sim_accumulator + delta * time_scale, FIXED_SIM_DT * float(max_steps))
		_visual_time += delta * time_scale
		var steps_done: int = 0
		while _sim_accumulator >= FIXED_SIM_DT and steps_done < max_steps:
			_snapshot_soldier_prev_state()
			world.step(FIXED_SIM_DT)
			_sim_accumulator -= FIXED_SIM_DT
			steps_done += 1

	var vfx_dt: float = 0.0 if paused else delta * time_scale
	_consume_sim_events()
	_sync_soldier_visuals(delta)
	if not cinematic_mode:
		_sync_squad_banners()
	vfx_view.sync_projectiles(world)
	if village_view != null:
		village_view.sync_objective()
	if siege_castle_view != null and world.siege_layout != null:
		siege_castle_view.sync_from_layout(world.siege_layout, vfx_dt)
		siege_castle_view.sync_engines(world.siege_engines, world.terrain, vfx_dt)
	vfx_view.update_vfx(vfx_dt)
	if audio_view != null:
		audio_view.update_continuous(world, rts_camera.distance, paused, delta)

	if cinematic_mode:
		return

	if _rmb_dragging:
		preview_formation_drag(selected_squad_ids, _rmb_start_ground, _rmb_current_ground,
			Input.is_key_pressed(KEY_SHIFT), get_viewport().get_mouse_position())
	gizmo_view.sync_waypoint_paths(world, selected_squad_ids)
	hud.refresh_minimap(world, rts_camera, selected_squad_ids)

	_hud_refresh_timer += delta
	if _hud_dirty or _hud_refresh_timer >= HUD_REFRESH_INTERVAL:
		_hud_refresh_timer = 0.0
		_hud_dirty = false
		hud.refresh_state(world, selected_squad_ids, paused, time_scale)
		if _is_campaign_battle and not world.battle_over:
			hud.set_campaign_withdraw_block(world.get_withdraw_block_reason(0))

	if world.battle_over and not _result_shown and not _showcase:
		_result_shown = true
		_cancel_mouse_drags()
		var res: BattleResult = world.build_result()
		_last_battle_result = res
		_report_tutorial_action("battle_victory" if res.winner_team == 0 else "battle_defeat")
		if not cinematic_mode:
			var tree: SceneTree = get_tree()
			var bgm: Node = tree.root.get_node_or_null("BgmManager") if (tree != null and tree.root != null) else null
			if bgm != null:
				bgm.call("stop_bgm", 1.2)
		if audio_view != null:
			audio_view.play_battle_end(res.winner_team == 0)
		hud.show_result_modal(res, registry)


func _input(event: InputEvent) -> void:
	if world == null or cinematic_mode or _showcase:
		return
	if not (_lmb_down or _rmb_down):
		return
	if hud != null and (hud.is_pre_battle_open() or hud.is_result_modal_open()):
		_cancel_mouse_drags()
		return
	if event is InputEventMouseMotion:
		var mm: InputEventMouseMotion = event as InputEventMouseMotion
		if _lmb_down:
			if not _lmb_dragging and mm.position.distance_to(_lmb_start_screen) >= LEFT_DRAG_THRESHOLD_PX:
				_lmb_dragging = true
			if _lmb_dragging and hud != null:
				var min_p: Vector2 = Vector2(minf(_lmb_start_screen.x, mm.position.x), minf(_lmb_start_screen.y, mm.position.y))
				var size_p: Vector2 = Vector2(absf(mm.position.x - _lmb_start_screen.x), absf(mm.position.y - _lmb_start_screen.y))
				hud.set_box_select(true, Rect2(min_p, size_p))
		if _rmb_down and _rmb_has_ground and not selected_squad_ids.is_empty() and world.get_ai_difficulty(0) == 0:
			var pick: Dictionary = rts_camera.screen_to_ground(mm.position)
			if bool(pick["hit"]):
				var gp: Vector3 = pick["pos"] as Vector3
				_rmb_current_ground = Vector2(gp.x, gp.z)
			if not _rmb_dragging and mm.position.distance_to(_rmb_start_screen) >= RIGHT_DRAG_THRESHOLD_PX:
				_rmb_dragging = true
		return
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		# LMB press cancels an active RMB formation drag cleanly (Total War RTS standard)
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed and _rmb_dragging:
			_rmb_down = false
			_rmb_dragging = false
			_rmb_has_ground = false
			if gizmo_view != null:
				gizmo_view.clear_preview(hud)
			get_viewport().set_input_as_handled()
			return
		if mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed and _lmb_down:
			if _lmb_dragging:
				_finish_box_select(_lmb_start_screen, mb.position, mb.shift_pressed)
				_lmb_down = false
				_lmb_dragging = false
				if hud != null:
					hud.set_box_select(false)
				get_viewport().set_input_as_handled()
			elif get_viewport().gui_get_hovered_control() != null:
				_lmb_down = false
				_lmb_dragging = false
				if hud != null:
					hud.set_box_select(false)
		elif mb.button_index == MOUSE_BUTTON_RIGHT and not mb.pressed and _rmb_down:
			if _rmb_dragging:
				_commit_formation_drag_order(mb.shift_pressed)
				_rmb_down = false
				_rmb_dragging = false
				if gizmo_view != null:
					gizmo_view.clear_preview(hud)
				get_viewport().set_input_as_handled()
			elif get_viewport().gui_get_hovered_control() != null:
				_rmb_down = false
				_rmb_dragging = false
				if gizmo_view != null:
					gizmo_view.clear_preview(hud)


func _unhandled_input(event: InputEvent) -> void:
	if world == null or cinematic_mode or _showcase:
		return
	if hud != null and hud.is_settings_open():
		if event is InputEventKey:
			var k_set: InputEventKey = event as InputEventKey
			if k_set.pressed and not k_set.echo and k_set.physical_keycode == KEY_ESCAPE:
				hud.close_settings_modal()
		return
	if hud != null and hud.is_pre_battle_open():
		if event is InputEventKey:
			var k_pre: InputEventKey = event as InputEventKey
			if k_pre.pressed and not k_pre.echo and k_pre.physical_keycode == KEY_ESCAPE:
				hud.close_pre_battle()
				_on_pre_battle_cancelled()
		return
	if hud != null and hud.is_result_modal_open():
		if event is InputEventKey:
			var k_res: InputEventKey = event as InputEventKey
			if k_res.pressed and not k_res.echo:
				match k_res.physical_keycode:
					KEY_R:
						if not _is_campaign_battle:
							_start_new_battle()
					KEY_B:
						if not _is_campaign_battle:
							_open_pre_battle_setup(true)
					KEY_M:
						_toggle_mute()
		return

	if event is InputEventKey:
		var kev: InputEventKey = event as InputEventKey
		if kev.pressed and not kev.echo:
			_handle_key_press(kev.physical_keycode, kev.shift_pressed)
		return

	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_lmb_down = true
				_lmb_dragging = false
				_lmb_start_screen = mb.position
			else:
				if _lmb_down:
					if _lmb_dragging:
						_finish_box_select(_lmb_start_screen, mb.position, mb.shift_pressed)
					else:
						_handle_left_click(mb.position, mb.shift_pressed)
				_lmb_down = false
				_lmb_dragging = false
				hud.set_box_select(false)

		elif mb.button_index == MOUSE_BUTTON_RIGHT:
			if mb.pressed:
				var pick: Dictionary = rts_camera.screen_to_ground(mb.position)
				_rmb_down = true
				_rmb_dragging = false
				_rmb_has_ground = bool(pick["hit"])
				_rmb_start_screen = mb.position
				if _rmb_has_ground:
					var gp: Vector3 = pick["pos"] as Vector3
					_rmb_start_ground = Vector2(gp.x, gp.z)
					_rmb_current_ground = _rmb_start_ground
			else:
				if _rmb_down:
					if _rmb_dragging and _rmb_has_ground:
						_commit_formation_drag_order(mb.shift_pressed)
					else:
						_handle_right_click(mb.position, mb.shift_pressed)
				_rmb_down = false
				_rmb_dragging = false
				_rmb_has_ground = false
				gizmo_view.clear_preview(hud)


func _resolve_unit_texture(uid: String, udef: Dictionary) -> Texture2D:
	if _unit_textures.has(uid):
		return _unit_textures[uid] as Texture2D
	var spath: String = String(udef.get("sprite_path", ""))
	if not spath.is_empty():
		var loaded: Texture2D = ViewAssetUtils.load_texture(spath)
		if loaded != null:
			_unit_textures[uid] = loaded
			_unit_is_fallback_tex[uid] = false
			return loaded
	var fb: ImageTexture = _generate_fallback_unit_texture(udef)
	_unit_textures[uid] = fb
	_unit_is_fallback_tex[uid] = true
	return fb


func _resolve_squad_texture(sq: SquadSim) -> Texture2D:
	return _resolve_unit_texture(sq.unit_id, sq.unit_def)


func _handle_key_press(keycode: int, shift_held: bool) -> void:
	match keycode:
		KEY_0, KEY_KP_0:
			var all_player: Array[SquadSim] = _get_player_squads()
			var picked: Array[int] = []
			for sq in all_player:
				if sq.get_alive_count() > 0 and sq.order != SquadSim.Order.ROUTING:
					picked.append(sq.id)
			if picked.is_empty():
				for sq in all_player:
					if sq.get_alive_count() > 0:
						picked.append(sq.id)
			if not picked.is_empty():
				selected_squad_ids = picked
				_hud_dirty = true
				_report_tutorial_action("battle_select")
		KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6, KEY_7, KEY_8, KEY_9:
			var idx: int = keycode - KEY_1
			var player_squads: Array[SquadSim] = _get_player_squads()
			if idx >= 0 and idx < player_squads.size():
				var sq: SquadSim = player_squads[idx]
				_hud_dirty = true
				if shift_held:
					if selected_squad_ids.has(sq.id):
						selected_squad_ids.erase(sq.id)
					else:
						selected_squad_ids.append(sq.id)
				else:
					selected_squad_ids = [sq.id]
				_report_tutorial_action("battle_select")
		KEY_F1:
			_apply_formation_to_selected("line")
		KEY_F2:
			_apply_formation_to_selected("shield_wall")
		KEY_F3:
			_apply_formation_to_selected("loose")
		KEY_F4:
			_apply_formation_to_selected("wedge")
		KEY_SPACE:
			_toggle_pause()
		KEY_TAB:
			_toggle_speed()
		KEY_H:
			hud.toggle_help()
		KEY_G:
			_toggle_ai_takeover()
		KEY_N:
			hud.toggle_minimap()
		KEY_B:
			if not _is_campaign_battle:
				_open_pre_battle_setup(true)
		KEY_M:
			_toggle_mute()
		KEY_R:
			if not _is_campaign_battle:
				_start_new_battle()
		KEY_X:
			_issue_hold_to_selected()
		KEY_F:
			_focus_camera_on_selected()
		KEY_ESCAPE:
			if _lmb_down or _rmb_down:
				_cancel_mouse_drags()
			elif hud != null and hud.is_help_open():
				hud.toggle_help()
			elif not selected_squad_ids.is_empty():
				selected_squad_ids.clear()
				_hud_dirty = true
			else:
				_open_settings_modal()


func _issue_hold_to_selected() -> void:
	if world == null:
		return
	if world.get_ai_difficulty(0) > 0:
		hud.show_callout("当前由 AI 接管，按 G 或点「取消接管」收回指挥。", Color(0.76, 0.86, 0.96), 2.0)
		return
	var active_selected: Array[SquadSim] = _get_active_selected_squads()
	if active_selected.is_empty():
		return
	for sq in active_selected:
		sq.issue_hold()
	_hud_dirty = true
	if audio_view != null:
		audio_view.play_command("formation")
	hud.show_callout("原地坚守", Color(0.92, 0.84, 0.50), 1.3)


func _focus_camera_on_selected() -> void:
	if world == null or rts_camera == null:
		return
	var acc: Vector2 = Vector2.ZERO
	var cnt: int = 0
	for sq_id in selected_squad_ids:
		var sq: SquadSim = world.get_squad(sq_id)
		if sq != null and sq.get_alive_count() > 0:
			acc += sq.get_centroid()
			cnt += 1
	if cnt > 0:
		rts_camera.focus_on(acc / float(cnt))


func _get_player_squads() -> Array[SquadSim]:
	var out: Array[SquadSim] = []
	for sq in world.squads:
		if sq.team == 0 and not sq.is_allied_ai:
			out.append(sq)
	return out


func _on_hud_squad_card_clicked(squad_id: int, shift_held: bool, double_click: bool) -> void:
	var sq_target: SquadSim = world.get_squad(squad_id) if world != null else null
	if sq_target == null or sq_target.team != 0 or sq_target.is_allied_ai:
		return
	_hud_dirty = true
	if shift_held:
		if selected_squad_ids.has(squad_id):
			selected_squad_ids.erase(squad_id)
		else:
			selected_squad_ids.append(squad_id)
	else:
		selected_squad_ids = [squad_id]

	if double_click:
		if sq_target.get_alive_count() > 0:
			rts_camera.focus_on(sq_target.get_centroid())
	_report_tutorial_action("battle_select")


func _on_minimap_camera_focus(world_xz: Vector2) -> void:
	if rts_camera != null:
		rts_camera.focus_on(world_xz)
		_report_tutorial_action("battle_minimap_ai")


func _on_minimap_tactical_order(world_xz: Vector2, shift_held: bool) -> void:
	if world == null:
		return
	if world.get_ai_difficulty(0) > 0:
		hud.show_callout("当前由 AI 接管，按 G 或点「取消接管」收回指挥。", Color(0.76, 0.86, 0.96), 2.0)
		return
	var active_selected: Array[SquadSim] = _get_active_selected_squads()
	if active_selected.is_empty():
		return
	_hud_dirty = true

	var enemy_sq: SquadSim = _pick_squad_near_world(world_xz, 1, 9.0)
	if enemy_sq != null:
		_execute_attack_order(active_selected, enemy_sq, shift_held)
	else:
		_execute_group_move(active_selected, world_xz, shift_held)
	_report_tutorial_action("battle_minimap_ai")


func _execute_attack_order(squads: Array[SquadSim], enemy_sq: SquadSim, queued: bool) -> void:
	var pursue_routed: bool = (enemy_sq.order == SquadSim.Order.ROUTING)
	for sq in squads:
		# Horse archers with ammo skirmish instead of lance charging.
		var do_charge: bool = sq.is_mounted() and not (sq.is_horse_archer() and sq.has_ammo())
		if queued:
			sq.queue_attack(enemy_sq.id, do_charge, pursue_routed)
		else:
			sq.issue_attack(enemy_sq.id, do_charge, pursue_routed)
	var ec: Vector2 = enemy_sq.get_centroid()
	if audio_view != null:
		audio_view.play_command("attack")
	vfx_view.spawn_ground_ring(Vector3(ec.x, world.terrain.get_height(ec.x, ec.y) + 0.12, ec.y), Color(0.95, 0.28, 0.22), 4.5, 0.55)
	_report_tutorial_action("battle_attack")


func _execute_group_move(active_selected: Array[SquadSim], destination: Vector2, shift_held: bool) -> void:
	var dest_2d: Vector2 = world.terrain.clamp_position(destination, 5.0)
	var move_plan: Dictionary = gizmo_view.compute_preserved_group_move(world, active_selected, dest_2d, shift_held)
	var dests: Array[Vector2] = move_plan["dests"] as Array[Vector2]
	var face: Vector2 = move_plan["facing"] as Vector2
	var ring_col: Color = Color(0.42, 0.88, 0.82) if shift_held else Color(0.95, 0.82, 0.36)
	for i in range(active_selected.size()):
		var sq: SquadSim = active_selected[i]
		var sq_dest: Vector2 = dests[i]
		if shift_held:
			sq.queue_move(sq_dest, face)
		else:
			sq.issue_move(sq_dest, face)
		var ring_r: float = 3.2 if active_selected.size() == 1 else 2.2
		vfx_view.spawn_ground_ring(Vector3(sq_dest.x, world.terrain.get_height(sq_dest.x, sq_dest.y) + 0.12, sq_dest.y), ring_col, ring_r, 0.45)
	if audio_view != null:
		audio_view.play_command("move")


func _apply_formation_to_selected(form_id: String) -> void:
	if world != null and world.get_ai_difficulty(0) > 0:
		hud.show_callout("当前由 AI 接管，按 G 或点「取消接管」收回指挥。", Color(0.76, 0.86, 0.96), 2.0)
		return
	_hud_dirty = true
	var form_def: Dictionary = registry.get_formation(form_id)
	if form_def.is_empty():
		return
	var applied_any: bool = false
	for sq_id in selected_squad_ids:
		var sq: SquadSim = world.get_squad(sq_id)
		if sq != null and sq.team == 0 and not sq.is_allied_ai and sq.get_fighting_count() > 0:
			sq.set_formation(form_id, form_def)
			applied_any = true
	if applied_any:
		if audio_view != null:
			audio_view.play_command("formation")
		hud.show_callout("变阵：%s" % String(form_def.get("name_zh", form_id)), Color(0.92, 0.80, 0.42), 1.4)
		_report_tutorial_action("battle_formation")


func _toggle_ai_takeover() -> void:
	if world == null or world.battle_over:
		return
	_hud_dirty = true
	if world.get_ai_difficulty(0) > 0:
		world.enable_ai_for_team(0, false)
		hud.show_callout("已收回手动指挥权。", Color(0.95, 0.84, 0.38), 2.4)
		_report_tutorial_action("battle_minimap_ai")
	else:
		var tier: int = 4
		if current_params != null:
			if current_params.team0_ai_tier > 0:
				tier = current_params.team0_ai_tier
			else:
				tier = current_params.team0_ai_takeover_tier
		if tier <= 0:
			var reason: String = String(current_params.team0_ai_lock_reason_zh) if current_params != null else ""
			if reason.is_empty():
				var s_rules: Dictionary = {}
				if GameSession.active_campaign != null and GameSession.active_campaign is CampaignWorld:
					s_rules = (GameSession.active_campaign as CampaignWorld).skill_rules
				var unlock_info: Dictionary = SkillSystem.get_ai_takeover_unlock_info(0, s_rules)
				var req_lv: int = int(unlock_info.get("min_unlock_level", 20))
				reason = "需主帅战术达到 %d 级解锁" % req_lv
			hud.show_callout("AI 接管未解锁：%s" % reason, Color(0.98, 0.72, 0.36), 3.0)
			return
		world.enable_ai_for_team(0, true, clampi(tier, 1, 5))
		_rmb_down = false
		_rmb_dragging = false
		gizmo_view.clear_preview(hud)
		hud.show_callout("我方部队已交由 AI 接管（%s），按 G 收回指挥。" % world.get_ai_difficulty_label(0), Color(0.76, 0.88, 0.98), 2.8)
		_report_tutorial_action("battle_minimap_ai")


func _toggle_mute() -> void:
	if audio_view == null:
		return
	var m: bool = audio_view.toggle_mute()
	GameSettings.set_sfx_muted(m, get_tree())
	hud.set_muted(m)


func _toggle_pause() -> void:
	paused = not paused
	_hud_dirty = true
	_report_tutorial_action("battle_camera_pause")


func _toggle_speed() -> void:
	time_scale = 2.0 if time_scale < 1.5 else 1.0
	_hud_dirty = true


func _handle_left_click(screen_pos: Vector2, shift_held: bool) -> void:
	_hud_dirty = true
	var pick_ground: Dictionary = rts_camera.screen_to_ground(screen_pos)
	var ground_xz: Vector2 = Vector2.INF
	if bool(pick_ground["hit"]):
		var gp: Vector3 = pick_ground["pos"] as Vector3
		ground_xz = Vector2(gp.x, gp.z)

	var picked_sq: SquadSim = _pick_squad_near_screen(screen_pos, 0, 56.0)
	if picked_sq == null and ground_xz != Vector2.INF:
		picked_sq = _pick_squad_near_world(ground_xz, 0, 7.5)

	if picked_sq != null:
		if shift_held:
			if selected_squad_ids.has(picked_sq.id):
				selected_squad_ids.erase(picked_sq.id)
			else:
				selected_squad_ids.append(picked_sq.id)
		else:
			selected_squad_ids = [picked_sq.id]
		_report_tutorial_action("battle_select")
	elif not shift_held:
		selected_squad_ids.clear()


func _finish_box_select(p0: Vector2, p1: Vector2, shift_held: bool) -> void:
	_hud_dirty = true
	var min_p: Vector2 = Vector2(minf(p0.x, p1.x), minf(p0.y, p1.y))
	var max_p: Vector2 = Vector2(maxf(p0.x, p1.x), maxf(p0.y, p1.y))
	var box: Rect2 = Rect2(min_p, max_p - min_p)

	if not shift_held:
		selected_squad_ids.clear()

	for sq in world.squads:
		if sq.team != 0 or sq.is_allied_ai or sq.get_alive_count() <= 0:
			continue
		var matched: bool = false
		var c2: Vector2 = sq.get_centroid()
		var c3: Vector3 = Vector3(c2.x, world.terrain.get_height(c2.x, c2.y) + 1.2, c2.y)
		if not rts_camera.camera.is_position_behind(c3) and box.has_point(rts_camera.camera.unproject_position(c3)):
			matched = true
		else:
			# Also test living soldiers so wide/stretched lines get selected even when centroid falls outside
			var stride: int = 2 if sq.soldiers.size() > 10 else 1
			for si in range(0, sq.soldiers.size(), stride):
				var s: SoldierSim = sq.soldiers[si]
				if not s.alive or s.exited_map:
					continue
				var s3: Vector3 = Vector3(s.pos.x, world.terrain.get_height(s.pos.x, s.pos.y) + 1.0, s.pos.y)
				if not rts_camera.camera.is_position_behind(s3) and box.has_point(rts_camera.camera.unproject_position(s3)):
					matched = true
					break
		if matched:
			if not selected_squad_ids.has(sq.id):
				selected_squad_ids.append(sq.id)
	if not selected_squad_ids.is_empty():
		_report_tutorial_action("battle_select")


func _handle_right_click(screen_pos: Vector2, shift_held: bool = false) -> void:
	if world != null and world.get_ai_difficulty(0) > 0:
		hud.show_callout("当前由 AI 接管，按 G 或点「取消接管」收回指挥。", Color(0.76, 0.86, 0.96), 2.0)
		return
	var pick_g: Dictionary = rts_camera.screen_to_ground(screen_pos)
	var has_ground: bool = bool(pick_g["hit"])
	var ground_xz: Vector2 = Vector2.ZERO
	if has_ground:
		var gp0: Vector3 = pick_g["pos"] as Vector3
		ground_xz = Vector2(gp0.x, gp0.z)

	var active_selected: Array[SquadSim] = _get_active_selected_squads()
	if active_selected.is_empty():
		return

	# 0. Total War RTS Ladder Assault Order: Right-Click any Assault Ladder with Infantry!
	if world.siege_layout != null and not shift_held:
		var clicked_eng: SiegeEngineSim = _pick_operational_siege_engine(screen_pos, ground_xz, has_ground)
		if clicked_eng != null:
			var assigned_any: bool = false
			for sq in active_selected:
				if not sq.is_mounted():
					if world.command_squad_to_engine(sq.id, clicked_eng.id):
						assigned_any = true
			if assigned_any:
				_hud_dirty = true
				var ey: float = world.terrain.get_baked_height(clicked_eng.pos.x, clicked_eng.pos.y) + 0.16
				vfx_view.spawn_ground_ring(Vector3(clicked_eng.pos.x, ey, clicked_eng.pos.y), Color(1.0, 0.84, 0.32), 4.6, 0.65)
				var act_str: String = "攀登" if clicked_eng.is_ladder_raised() else "架设"
				if audio_view != null:
					audio_view.play_command("move")
				hud.show_callout("部队前往%s：%s" % [act_str, clicked_eng.name_zh], Color(0.98, 0.86, 0.38), 2.2)
				return

	# 1. Check if clicking an enemy squad -> ATTACK / CHARGE (supports Shift queueing!)
	var enemy_sq: SquadSim = _pick_squad_near_screen(screen_pos, 1, 58.0)
	if enemy_sq == null and has_ground:
		enemy_sq = _pick_squad_near_world(ground_xz, 1, 7.0)

	if enemy_sq != null:
		_execute_attack_order(active_selected, enemy_sq, shift_held)
		return

	# 2. Otherwise Right-Click Ground -> Move (or Shift+RMB Waypoint Queue) preserving relative formation
	if not has_ground:
		return
	_execute_group_move(active_selected, ground_xz, shift_held)
	_report_tutorial_action("battle_move_click")


func _pick_operational_siege_engine(screen_pos: Vector2, ground_xz: Vector2, has_ground: bool) -> SiegeEngineSim:
	var best_eng: SiegeEngineSim = null
	var best_score: float = INF
	for eng in world.siege_engines:
		if not eng.is_operational() or eng.team != 0 or eng.kind != SiegeEngineSim.Kind.LADDER:
			continue
		var matched: bool = false
		var score: float = INF
		if has_ground:
			var wd: float = ground_xz.distance_to(eng.pos)
			if wd < 5.2:
				matched = true
				score = minf(score, wd)
		var hover_y: float = world.terrain.get_baked_height(eng.pos.x, eng.pos.y) + (3.8 if eng.is_ladder_raised() else 1.4)
		var e3: Vector3 = Vector3(eng.pos.x, hover_y, eng.pos.y)
		if not rts_camera.camera.is_position_behind(e3):
			var sd: float = rts_camera.camera.unproject_position(e3).distance_to(screen_pos)
			if sd < 58.0:
				matched = true
				score = minf(score, sd * 0.12)
		if matched and score < best_score:
			best_score = score
			best_eng = eng
	return best_eng


func _commit_formation_drag_order(shift_held: bool = false) -> void:
	commit_formation_drag(selected_squad_ids, _rmb_start_ground, _rmb_current_ground, shift_held)


## Right-drag formation line (Total War style) from ground point `from_xz` to `to_xz` for the given
## player squads: paints the real ground gizmo (slot dabs + facing arrows) and the HUD terrain pill at
## `pill_screen_pos`. Shared by the mouse path and the showcase director. Returns the per-squad plan.
func preview_formation_drag(squad_ids: Array[int], from_xz: Vector2, to_xz: Vector2, shift_held: bool = false,
		pill_screen_pos: Vector2 = Vector2.ZERO) -> Array[Dictionary]:
	var squads: Array[SquadSim] = _active_player_squads(squad_ids)
	return gizmo_view.update_drag_preview(world, hud, pill_screen_pos, squads, from_xz, to_xz, shift_held)


## Commits a formation drag: every squad gets its slot centre, facing and frontage (queued with Shift).
## Same orders as releasing the right mouse button after a drag. Returns the committed plan.
func commit_formation_drag(squad_ids: Array[int], from_xz: Vector2, to_xz: Vector2, shift_held: bool = false) -> Array[Dictionary]:
	if world != null and world.get_ai_difficulty(0) > 0:
		hud.show_callout("当前由 AI 接管，按 G 或点「取消接管」收回指挥。", Color(0.76, 0.86, 0.96), 2.0)
		return []
	var plan: Array[Dictionary] = gizmo_view.compute_drag_plan(world, _active_player_squads(squad_ids), from_xz, to_xz, shift_held)
	for item in plan:
		var sq: SquadSim = item["squad"] as SquadSim
		if shift_held:
			sq.queue_move(item["center"] as Vector2, item["facing"] as Vector2, int(item["columns"]))
		else:
			sq.issue_move(item["center"] as Vector2, item["facing"] as Vector2, int(item["columns"]))

	if not plan.is_empty():
		_hud_dirty = true
		if audio_view != null:
			audio_view.play_command("move")
		_report_tutorial_action("battle_drag_formation")
	return plan


func clear_formation_drag_preview() -> void:
	if gizmo_view != null:
		gizmo_view.clear_preview(hud)


func _get_active_selected_squads() -> Array[SquadSim]:
	return _active_player_squads(selected_squad_ids)


func _active_player_squads(squad_ids: Array[int]) -> Array[SquadSim]:
	var out: Array[SquadSim] = []
	for sq_id in squad_ids:
		var sq: SquadSim = world.get_squad(sq_id)
		if sq != null and sq.team == 0 and not sq.is_allied_ai and sq.get_fighting_count() > 0:
			out.append(sq)
	return out


func _pick_squad_near_screen(screen_pos: Vector2, team: int, max_px: float) -> SquadSim:
	var best: SquadSim = null
	var best_score: float = INF
	var cam_pos: Vector3 = rts_camera.camera.global_position
	for sq in world.squads:
		if sq.team != team or sq.get_alive_count() <= 0:
			continue
		if team == 0 and sq.is_allied_ai:
			continue
		var c2: Vector2 = sq.get_centroid()
		var gy: float = world.terrain.get_height(c2.x, c2.y)
		var body_3d: Vector3 = Vector3(c2.x, gy + 1.8, c2.y)
		var hover_h: float = 4.4 if sq.is_mounted() else 3.6
		var banner_3d: Vector3 = Vector3(c2.x, gy + hover_h + 0.72, c2.y)
		if _squad_banners.has(sq.id):
			var b_root: Node3D = (_squad_banners[sq.id] as Dictionary)["root"] as Node3D
			if b_root != null:
				banner_3d = b_root.global_position + Vector3(0.0, 0.72, 0.0)
		var dist_cam: float = maxf(10.0, cam_pos.distance_to(banner_3d))
		var scale_px: float = clampf(36.0 / dist_cam, 0.85, 2.25)
		var body_lim: float = max_px * scale_px
		var banner_half_w: float = maxf(44.0, 52.0 * scale_px)
		var banner_half_h: float = maxf(30.0, 38.0 * scale_px)

		var hit_score: float = INF
		if not rts_camera.camera.is_position_behind(body_3d):
			var d_body: float = rts_camera.camera.unproject_position(body_3d).distance_to(screen_pos)
			if d_body < body_lim:
				hit_score = minf(hit_score, d_body / scale_px)
		if not rts_camera.camera.is_position_behind(banner_3d):
			var sp_b: Vector2 = rts_camera.camera.unproject_position(banner_3d)
			var dx: float = absf(screen_pos.x - sp_b.x)
			var dy: float = absf(screen_pos.y - sp_b.y)
			if dx <= banner_half_w and dy <= banner_half_h:
				hit_score = minf(hit_score, Vector2(dx / banner_half_w, dy / banner_half_h).length() * max_px * 0.7)
		if hit_score < best_score:
			best_score = hit_score
			best = sq
	return best


func _pick_squad_near_world(world_xz: Vector2, team: int, max_dist: float) -> SquadSim:
	var best: SquadSim = null
	var best_d: float = max_dist
	for sq in world.squads:
		if sq.team != team or sq.get_alive_count() <= 0:
			continue
		if team == 0 and sq.is_allied_ai:
			continue
		var d: float = sq.get_centroid().distance_to(world_xz)
		if d < best_d:
			best_d = d
			best = sq
	return best


func _sync_soldier_visuals(delta: float) -> void:
	var cam_right_2d: Vector2 = rts_camera.get_camera_right_2d()
	var cam_yaw_y: float = 0.0
	if rts_camera != null and rts_camera.camera != null:
		var cbz: Vector3 = rts_camera.camera.global_basis.z
		cam_yaw_y = atan2(cbz.x, cbz.z)
	var braced_pike_squads: Dictionary = {}
	var ranged_squads: Dictionary = {}
	for sq in world.squads:
		if sq.is_braced() and float(sq.unit_def.get("anti_cavalry_mult", 1.0)) >= 1.65:
			braced_pike_squads[sq.id] = true
		if sq.is_ranged() and sq.has_ammo():
			ranged_squads[sq.id] = true
	var hidden_xf: Transform3D = Transform3D(Basis.from_scale(Vector3.ZERO), Vector3(0.0, -50.0, 0.0))
	var interp_alpha: float = 1.0 if paused else clampf(_sim_accumulator / FIXED_SIM_DT, 0.0, 1.0)
	var sim_dt: float = 0.0 if paused else delta * time_scale
	var flip_step: float = delta / 0.06
	var terrain: TerrainHeightField = world.terrain
	var shadows_mm: MultiMesh = _shadows_mm
	var is_snow_map: bool = terrain.is_snow_biome
	var is_desert_map: bool = terrain.is_desert_biome
	var has_braced_pikes: bool = not braced_pike_squads.is_empty()
	var has_ranged_sq: bool = not ranged_squads.is_empty()

	for rec: SoldierVisRec in _soldier_vis_list:
		if rec.dead_settled:
			continue

		var s: SoldierSim = rec.soldier
		var mm: MultiMesh = rec.mm
		var idx: int = rec.inst_idx
		var sh_idx: int = rec.shadow_idx

		if s.exited_map:
			mm.set_instance_transform(idx, hidden_xf)
			if shadows_mm != null and sh_idx >= 0:
				shadows_mm.set_instance_transform(sh_idx, hidden_xf)
			if rec.cmd_ring != null:
				rec.cmd_ring.visible = false
			rec.dead_settled = true
			continue

		var vis_pos: Vector2 = rec.prev_pos.lerp(s.pos, interp_alpha) if s.alive else s.pos
		var vis_anim: float = lerpf(rec.prev_anim_phase, s.anim_phase, interp_alpha)
		var ground_y: float = terrain.get_height(vis_pos.x, vis_pos.y)
		var base_h: float = rec.base_h

		if not s.alive:
			# Death flop: disable shader billboard (custom.z = -1.0), hide commander halo & shadow, flatten onto slope!
			if not rec.dead_switched:
				rec.dead_switched = true
				rec.dead_yaw = cam_yaw_y
				if rec.cmd_ring != null:
					rec.cmd_ring.visible = false
				if shadows_mm != null and sh_idx >= 0:
					shadows_mm.set_instance_transform(sh_idx, hidden_xf)

			var fall_t: float = clampf(s.death_time / 0.34, 0.0, 1.0)
			var ease_fall: float = 1.0 - pow(1.0 - fall_t, 3.0)
			var n: Vector3 = terrain.get_normal(s.pos.x, s.pos.y)
			var slope_pitch: float = atan2(n.z, n.y)
			var slope_roll: float = -atan2(n.x, n.y)
			var dead_rot: Vector3 = Vector3(
				lerpf(0.0, -PI * 0.48 + slope_pitch, ease_fall),
				rec.dead_yaw + s.death_fall_dir * 0.35,
				lerpf(0.0, slope_roll, ease_fall)
			)
			var dead_basis: Basis = Basis.from_euler(dead_rot).scaled_local(Vector3(base_h, base_h, base_h))
			mm.set_instance_transform(idx, Transform3D(dead_basis, Vector3(s.pos.x, ground_y + lerpf(0.0, 0.07, ease_fall), s.pos.y)))
			var flip_sign_dead: float = -1.0 if rec.flip_x < 0.0 else 1.0
			mm.set_instance_custom_data(idx, Color(flip_sign_dead, 0.0, -1.0, 0.0))
			var dead_col: Color = Color.WHITE.lerp(Color(0.50, 0.46, 0.44, 0.90), ease_fall)
			if not dead_col.is_equal_approx(rec.last_modulate):
				rec.last_modulate = dead_col
				mm.set_instance_color(idx, dead_col)
			if fall_t >= 1.0:
				rec.dead_settled = true
			continue

		if shadows_mm != null and sh_idx >= 0:
			shadows_mm.set_instance_transform(
				sh_idx,
				Transform3D(rec.shadow_basis, Vector3(vis_pos.x, ground_y + 0.04, vis_pos.y))
			)
		if rec.cmd_ring != null:
			rec.cmd_ring.position = Vector3(vis_pos.x, ground_y + 0.08, vis_pos.y)

		# Living soldier Layer-1 Paper-Puppet Procedural Animations
		var speed: float = s.vel.length()
		var target_flip: float = rec.target_flip
		var move_right: float = cam_right_2d.dot(s.vel)
		if speed > 0.35 and absf(move_right) > 0.18:
			target_flip = -1.0 if move_right < 0.0 else 1.0
		else:
			var face_right: float = cam_right_2d.dot(s.facing)
			if absf(face_right) > 0.08:
				target_flip = -1.0 if face_right < 0.0 else 1.0
		rec.target_flip = target_flip

		var flip_x: float = move_toward(rec.flip_x, target_flip, flip_step)
		rec.flip_x = flip_x
		var safe_flip: float = flip_x if absf(flip_x) >= 0.06 else (0.06 if flip_x >= 0.0 else -0.06)

		var breath: float = sin(vis_anim * 0.9) * 0.024
		var bob_y: float = 0.0
		var tilt_z: float = 0.0
		var sx_mult: float = 1.0 - breath * 0.5
		var sy_mult: float = 1.0 + breath

		if s.mounted:
			if speed > 0.4:
				var cav_cyc: float = vis_anim * 0.62
				bob_y = absf(sin(cav_cyc)) * clampf(speed * 0.040, 0.0, 0.34)
				tilt_z = sin(cav_cyc) * clampf(speed * 0.0055, 0.0, 0.045)
			if s.charge_momentum > 0.18:
				var cm: float = clampf(s.charge_momentum, 0.0, 1.0)
				tilt_z -= safe_flip * cm * 0.24
				sx_mult *= (1.0 + cm * 0.07)
				sy_mult *= (1.0 - cm * 0.04)
			if not paused:
				var dtimer: float = rec.dust_timer - sim_dt
				if (s.charge_momentum > 0.25 or speed > 5.8) and dtimer <= 0.0:
					dtimer = 0.10 if s.charge_momentum > 0.55 else 0.15
					var puff_col: Color = Color(0.68, 0.62, 0.50, 0.58)
					if is_snow_map and terrain.is_in_snow(vis_pos.x, vis_pos.y):
						puff_col = Color(0.86, 0.91, 0.96, 0.64)
					elif is_desert_map and terrain.is_in_desert(vis_pos.x, vis_pos.y):
						puff_col = Color(0.88, 0.74, 0.46, 0.60)
					vfx_view.spawn_dust_puff(Vector3(vis_pos.x, ground_y + 0.26, vis_pos.y), 0.68 if s.charge_momentum > 0.55 else 0.52, puff_col)
				rec.dust_timer = dtimer
				if not cinematic_mode:
					var stimer: float = rec.streak_timer - sim_dt
					if s.charge_momentum > 0.55 and speed > 6.0 and stimer <= 0.0:
						stimer = 0.22
						var vdir: Vector2 = s.vel / speed
						var trail_pos: Vector3 = Vector3(vis_pos.x - vdir.x * 0.7, ground_y + 1.25, vis_pos.y - vdir.y * 0.7)
						var streak_col: Color = Color(0.96, 0.90, 0.72, 0.72) if s.team == 0 else Color(0.96, 0.78, 0.62, 0.68)
						vfx_view.spawn_charge_streak(trail_pos, vdir, streak_col, 0.92)
					rec.streak_timer = stimer
		else:
			if speed > 0.35:
				var inf_cyc: float = vis_anim * 0.62
				bob_y = absf(sin(inf_cyc)) * clampf(speed * 0.036, 0.0, 0.16)
				tilt_z = sin(inf_cyc) * clampf(speed * 0.015, 0.0, 0.065)
			elif has_braced_pikes and braced_pike_squads.has(s.squad_id):
				sy_mult *= 0.93
				sx_mult *= 1.05
				tilt_z -= safe_flip * 0.11

		var lunge_x: float = 0.0
		var lunge_z: float = 0.0
		if s.attack_lunge > 0.01:
			var hero_m: float = 1.22 if (s.is_hero or s.is_commander) else 1.0
			if s.last_attack_kind == 1:
				if s.attack_lunge > 0.30:
					var rt: float = (s.attack_lunge - 0.30) / 0.70
					var kick: float = sin(rt * PI)
					var kick_d: float = -0.32 * kick * hero_m
					lunge_x = s.attack_dir.x * kick_d
					lunge_z = s.attack_dir.y * kick_d
					tilt_z += safe_flip * kick * 0.25
					bob_y += kick * 0.13 * hero_m
					sy_mult *= (1.0 + kick * 0.09)
					sx_mult *= (1.0 - kick * 0.06)
				else:
					var settle_r: float = s.attack_lunge / 0.30
					tilt_z += safe_flip * settle_r * 0.06
			elif s.last_attack_kind == 2:
				if s.attack_lunge > 0.74:
					var tw: float = sin(((1.0 - s.attack_lunge) / 0.26) * PI)
					tilt_z += safe_flip * tw * 0.24
					lunge_x = -s.attack_dir.x * 0.16 * tw
					lunge_z = -s.attack_dir.y * 0.16 * tw
				elif s.attack_lunge > 0.18:
					var tp: float = sin(((s.attack_lunge - 0.18) / 0.56) * PI)
					var throw_d: float = tp * 0.58 * hero_m
					lunge_x = s.attack_dir.x * throw_d
					lunge_z = s.attack_dir.y * throw_d
					tilt_z -= safe_flip * tp * 0.32
					bob_y += tp * 0.16 * hero_m
					sx_mult *= (1.0 + tp * 0.08)
					sy_mult *= (1.0 - tp * 0.05)
			else:
				if s.attack_lunge > 0.76:
					var wu: float = (1.0 - s.attack_lunge) / 0.24
					var wu_arc: float = sin(wu * PI)
					var pull_d: float = -0.18 * wu_arc * hero_m
					lunge_x = s.attack_dir.x * pull_d
					lunge_z = s.attack_dir.y * pull_d
					tilt_z += safe_flip * wu_arc * (0.28 if s.mounted else 0.24)
					bob_y += wu_arc * (0.32 if s.mounted else 0.08) * hero_m
					sy_mult *= (1.0 + wu_arc * 0.07)
				elif s.attack_lunge > 0.16:
					var st_t: float = (s.attack_lunge - 0.16) / 0.60
					var peak: float = sin(st_t * PI)
					var l_amt: float = peak * (1.08 if s.mounted else 0.72) * hero_m
					lunge_x = s.attack_dir.x * l_amt
					lunge_z = s.attack_dir.y * l_amt
					tilt_z -= safe_flip * peak * (0.42 if s.mounted else 0.38)
					bob_y += peak * (0.28 if s.mounted else 0.16) * hero_m
					sx_mult *= (1.0 + peak * 0.11)
					sy_mult *= (1.0 - peak * 0.07)
				else:
					var set_t: float = s.attack_lunge / 0.16
					var l_res: float = set_t * 0.14
					lunge_x = s.attack_dir.x * l_res
					lunge_z = s.attack_dir.y * l_res
					tilt_z -= safe_flip * set_t * 0.08
		elif has_ranged_sq and s.recent_fire_timer > 0.0 and (not s.in_melee) and speed < 0.5 and s.attack_timer > 0.0 and s.attack_timer < 0.45 and ranged_squads.has(s.squad_id):
			var draw_t: float = clampf(1.0 - s.attack_timer / 0.45, 0.0, 1.0)
			tilt_z -= safe_flip * draw_t * 0.09
			sx_mult *= (1.0 + draw_t * 0.04)
			sy_mult *= (1.0 - draw_t * 0.03)

		if s.hit_flash > 0.05:
			var hf: float = clampf(s.hit_flash, 0.0, 1.0)
			tilt_z += safe_flip * hf * 0.24
			sx_mult *= (1.0 + hf * 0.10)
			sy_mult *= (1.0 - hf * 0.10)

		var base_mod: Color = rec.base_modulate
		if s.stun_timer > 0.01:
			var stun_t: float = _visual_time * 28.0 + float(s.id) * 1.7
			tilt_z += sin(stun_t) * 0.26
			bob_y += absf(cos(stun_t)) * 0.08
			base_mod = base_mod.lerp(Color(1.42, 1.04, 0.42, 1.0), 0.65)

		var inst_sx: float = base_h * absf(safe_flip) * sx_mult
		var inst_sy: float = base_h * sy_mult
		mm.set_instance_transform(
			idx,
			Transform3D(
				Basis(Vector3(inst_sx, 0.0, 0.0), Vector3(0.0, inst_sy, 0.0), Vector3(0.0, 0.0, base_h)),
				Vector3(vis_pos.x + lunge_x, ground_y + bob_y, vis_pos.y + lunge_z)
			)
		)
		var flip_sign: float = -1.0 if flip_x < 0.0 else 1.0
		mm.set_instance_custom_data(idx, Color(flip_sign, tilt_z, 1.0, 0.0))

		var final_mod: Color = BattleVfxView.hit_flash_modulate(base_mod, s.hit_flash) if s.hit_flash > 0.01 else base_mod
		if not final_mod.is_equal_approx(rec.last_modulate):
			rec.last_modulate = final_mod
			mm.set_instance_color(idx, final_mod)


func _sync_squad_banners() -> void:
	var pulse: float = 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.008)
	var cam_right: Vector3 = rts_camera.camera.global_basis.x if (rts_camera != null and rts_camera.camera != null) else Vector3.RIGHT

	for sq in world.squads:
		if not _squad_banners.has(sq.id):
			continue
		var b: Dictionary = _squad_banners[sq.id] as Dictionary
		var root: Node3D = b["root"] as Node3D
		var label: Label3D = b["label"] as Label3D
		var strength_fg: MeshInstance3D = b["strength_fg"] as MeshInstance3D
		var morale_fg: MeshInstance3D = b["morale_fg"] as MeshInstance3D
		var morale_fg_mat: StandardMaterial3D = b["morale_fg_mat"] as StandardMaterial3D
		var stamina_fg: MeshInstance3D = b["stamina_fg"] as MeshInstance3D
		var stamina_fg_mat: StandardMaterial3D = b["stamina_fg_mat"] as StandardMaterial3D
		var ammo_fg: MeshInstance3D = b["ammo_fg"] as MeshInstance3D
		var ammo_fg_mat: StandardMaterial3D = b["ammo_fg_mat"] as StandardMaterial3D
		var crest_mat: StandardMaterial3D = b["crest_mat"] as StandardMaterial3D

		var alive_n: int = sq.get_alive_count()
		if alive_n <= 0:
			root.visible = false
			if _selection_rings.has(sq.id):
				(_selection_rings[sq.id] as MeshInstance3D).visible = false
			continue

		root.visible = true
		var c: Vector2 = sq.get_centroid()
		var gy: float = world.terrain.get_height(c.x, c.y)
		var hover_h: float = 4.4 if sq.is_mounted() else 3.6
		root.position = Vector3(c.x, gy + hover_h, c.y)

		var is_routing: bool = (sq.order == SquadSim.Order.ROUTING)
		var is_sel: bool = (sq.team == 0 and not sq.is_allied_ai and selected_squad_ids.has(sq.id))
		var next_text: String = _format_squad_banner_text(sq, alive_n, c, gy)
		if is_routing:
			if sq.shattered:
				label.modulate = Color(0.72, 0.42, 0.42)
				crest_mat.albedo_color = Color(0.45, 0.45, 0.45)
			else:
				label.modulate = Color(1.0, 0.96, 0.92).lerp(Color(1.0, 0.45, 0.42), pulse)
				crest_mat.albedo_color = Color(0.95, 0.95, 0.95).lerp(Color(0.75, 0.75, 0.75), pulse)
		else:
			var sec_col: Color = b["secondary"] as Color
			if sq.team == 0 and sq.is_allied_ai:
				label.modulate = BattleMinimap.ALLIED_SEC_COLOR
				crest_mat.albedo_color = BattleMinimap.ALLIED_PRI_COLOR
			else:
				label.modulate = Color(0.98, 0.86, 0.55) if is_sel else (sec_col if sq.team == 0 else sec_col.lerp(Color.WHITE, 0.25))
				crest_mat.albedo_color = Color(1.0, 0.85, 0.35) if is_sel else (b["primary"] as Color)

		if next_text != String(b["last_text"]):
			b["last_text"] = next_text
			label.text = next_text
			var plate: MeshInstance3D = b["name_plate"] as MeshInstance3D
			plate.scale = Vector3(_estimate_label3d_width(next_text, label) + 0.34, 1.0, 1.0)

		var hp_ratio: float = clampf(sq.get_hero_hp_ratio(), 0.02, 1.0) if sq.is_hero_squad else clampf(float(alive_n) / float(maxi(1, sq.initial_count)), 0.02, 1.0)
		strength_fg.scale = Vector3(hp_ratio, 1.0, 1.0)
		var hp_shift: Vector3 = cam_right * (-(1.0 - hp_ratio) * 1.26)
		strength_fg.position = Vector3(hp_shift.x, strength_fg.position.y, hp_shift.z)

		var m_ratio: float = clampf(sq.morale / 100.0, 0.02, 1.0)
		morale_fg.scale = Vector3(m_ratio, 1.0, 1.0)
		var m_shift: Vector3 = cam_right * (-(1.0 - m_ratio) * 1.26)
		morale_fg.position = Vector3(m_shift.x, morale_fg.position.y, m_shift.z)
		if sq.morale > 55.0:
			morale_fg_mat.albedo_color = Color(0.80, 0.64, 0.30)
		elif sq.morale > 28.0:
			morale_fg_mat.albedo_color = Color(0.78, 0.48, 0.22)
		else:
			morale_fg_mat.albedo_color = Color(0.70, 0.26, 0.18)

		var s_ratio: float = clampf(sq.cached_avg_stamina / 100.0, 0.0, 1.0)
		stamina_fg.visible = s_ratio > 0.015
		if stamina_fg.visible:
			stamina_fg.scale = Vector3(s_ratio, 1.0, 1.0)
			var s_shift: Vector3 = cam_right * (-(1.0 - s_ratio) * 1.26)
			stamina_fg.position = Vector3(s_shift.x, stamina_fg.position.y, s_shift.z)
			var f_tier: int = sq.get_fatigue_tier()
			if f_tier >= SoldierSim.FatigueTier.VERY_TIRED:
				stamina_fg_mat.albedo_color = Color(0.66, 0.24, 0.18)
			elif f_tier >= SoldierSim.FatigueTier.TIRED:
				stamina_fg_mat.albedo_color = Color(0.72, 0.54, 0.24)
			else:
				stamina_fg_mat.albedo_color = Color(0.42, 0.62, 0.52)

		if ammo_fg != null and ammo_fg_mat != null:
			var thrown_only: bool = bool(b["ammo_is_thrown_only"])
			var max_a: float = float(maxi(1, sq.get_max_thrown_ammo() if thrown_only else sq.get_max_ammo()))
			var avg_a: float = sq.get_average_thrown_ammo() if thrown_only else sq.get_average_ammo()
			var a_ratio: float = clampf(avg_a / max_a, 0.0, 1.0)
			ammo_fg.visible = a_ratio > 0.015
			if ammo_fg.visible:
				ammo_fg.scale = Vector3(a_ratio, 1.0, 1.0)
				var a_shift: Vector3 = cam_right * (-(1.0 - a_ratio) * 1.26)
				ammo_fg.position = Vector3(a_shift.x, ammo_fg.position.y, a_shift.z)
				if a_ratio <= 0.25:
					ammo_fg_mat.albedo_color = Color(0.76, 0.48, 0.22)
				elif thrown_only:
					ammo_fg_mat.albedo_color = Color(0.76, 0.58, 0.34)
				else:
					ammo_fg_mat.albedo_color = Color(0.52, 0.64, 0.76)

		if _selection_rings.has(sq.id):
			var ring: MeshInstance3D = _selection_rings[sq.id] as MeshInstance3D
			var was_vis: bool = ring.visible
			ring.visible = is_sel and not is_routing
			if ring.visible:
				var ring_r: float = clampf(sqrt(float(alive_n)) * (1.35 if sq.is_mounted() else 1.05), 2.4, 8.5)
				var cur_state: Vector3 = Vector3(c.x, c.y, ring_r)
				var prev_state: Vector3 = _sel_ring_state.get(sq.id, Vector3(INF, INF, -1.0)) as Vector3
				if (not was_vis) or prev_state.distance_squared_to(cur_state) > 0.015:
					_sel_ring_state[sq.id] = cur_state
					var rim: ImmediateMesh = ring.mesh as ImmediateMesh
					rim.clear_surfaces()
					GroundMarkerKit.add_ring(rim, _sel_ring_mat, c, ring_r, 0.6, world.terrain.get_height, 0.12)


func _format_squad_banner_text(sq: SquadSim, alive_n: int, c: Vector2, gy: float) -> String:
	var unit_name: String = sq.get_display_name_zh()
	var ally_tag: String = "[友军] " if sq.is_allied_ai else ""
	if sq.is_hero_squad:
		var h_prefix: String = "%s★ " % ally_tag if sq.is_commander_squad else ally_tag
		if sq.order == SquadSim.Order.ROUTING:
			return "%s%s 撤退中" % [h_prefix, unit_name]
		return "%s%s HP %.0f/%.0f" % [h_prefix, unit_name, sq.get_hero_hp(), sq.get_hero_max_hp()]
	if sq.order == SquadSim.Order.ROUTING:
		return ("%s%s (%d) 溃散" if sq.shattered else "%s%s (%d) 溃逃") % [ally_tag, unit_name, alive_n]
	var star: String = "★ " if sq.is_commander_squad else ""
	var braced_tag: String = " [架枪]" if (sq.is_braced() and sq.has_pike_weapons()) else ""
	var terrain_tag: String = ""
	if world.siege_layout != null and world.siege_layout.is_on_rampart(c):
		terrain_tag = " 城头"
	elif world.terrain.is_in_water(c.x, c.y):
		terrain_tag = " 涉水"
	elif world.terrain.is_in_forest(c.x, c.y):
		terrain_tag = " 密林"
	elif world.siege_layout == null and gy >= 6.5:
		terrain_tag = " ▲高地"
	elif world.terrain.is_in_snow(c.x, c.y):
		terrain_tag = " 雪地"
	elif world.terrain.is_in_desert(c.x, c.y):
		terrain_tag = " ☀沙漠"
	var fatigue_tag: String = (" [%s]" % sq.get_fatigue_label_zh()) if sq.get_fatigue_tier() >= SoldierSim.FatigueTier.TIRED else ""
	var ammo_tag: String = ""
	if sq.is_ranged():
		var avg_a: int = int(round(sq.get_average_ammo()))
		var max_a: int = sq.get_max_ammo()
		ammo_tag = " [弹尽]" if not sq.has_ammo() else (" 箭%d/%d" % [avg_a, max_a])
		if sq.has_thrown_weapon() and sq.has_thrown_ammo():
			var t_ch: String = "斧" if sq.get_thrown_weapon_kind() == "throwing_axe" else "标"
			ammo_tag += "·%s%d" % [t_ch, int(round(sq.get_average_thrown_ammo()))]
	elif sq.has_thrown_weapon():
		var t_ch: String = "斧" if sq.get_thrown_weapon_kind() == "throwing_axe" else "标"
		ammo_tag = " [掷尽]" if not sq.has_thrown_ammo() else (" %s%d/%d" % [t_ch, int(round(sq.get_average_thrown_ammo())), sq.get_max_thrown_ammo()])
	return "%s%s%s (%d)%s%s%s%s" % [ally_tag, star, unit_name, alive_n, braced_tag, terrain_tag, fatigue_tag, ammo_tag]


func _consume_sim_events() -> void:
	# Spawn visuals & HUD cards for any newly arrived real-time reinforcement waves
	for reinf in world.recent_reinforcement_events:
		var r_team: int = int(reinf.get("team", 0))
		var r_cnt: int = int(reinf.get("count", 0))
		var r_ids: Array = reinf.get("squad_ids", []) as Array
		var spawned_squads: Array[SquadSim] = []
		for sid_var in r_ids:
			var sq: SquadSim = world.get_squad(int(sid_var))
			if sq != null:
				spawn_squad_visuals(sq)
				spawned_squads.append(sq)
		if not cinematic_mode and hud != null:
			if r_team == 0:
				hud.add_reinforcement_squad_cards(world, spawned_squads, _unit_textures)
				hud.show_callout("我军援军抵达（+%d 人）。" % r_cnt, Color(0.66, 0.96, 0.68), 3.6)
			else:
				hud.show_callout("敌军援军抵达（+%d 人）。" % r_cnt, Color(0.98, 0.56, 0.34), 3.6)
			_hud_dirty = true

	for hit in world.recent_melee_hits:
		var pos: Vector3 = hit["pos"] as Vector3
		var hit_dir: Vector2 = hit.get("dir", Vector2.RIGHT) as Vector2
		var blocked: bool = bool(hit.get("blocked", false))
		var canopy_blocked: bool = bool(hit.get("canopy_blocked", false))
		var heavy: bool = bool(hit.get("heavy", false))
		var style: String = String(hit.get("style", "slash"))
		vfx_view.spawn_melee_hit(pos, hit_dir, blocked, canopy_blocked, heavy, style)

	for ch in world.recent_charge_impacts:
		var pos: Vector3 = ch["pos"] as Vector3
		var cdir: Vector2 = ch.get("dir", Vector2.RIGHT) as Vector2
		var countered: bool = bool(ch.get("countered", false))
		if cinematic_mode:
			cinematic_impacts += 1
			vfx_view.spawn_dust_puff(pos, 1.6)
			vfx_view.spawn_dust_puff(pos + Vector3(0.75, 0.12, -0.55), 1.3)
			vfx_view.spawn_dust_puff(pos + Vector3(-0.65, 0.10, 0.50), 1.2)
		else:
			vfx_view.spawn_charge_impact(pos, cdir, countered)

	# Consume Assault Ladder siege events
	for sev in world.recent_siege_events:
		var ev_type: String = String(sev.get("type", ""))
		var pos: Vector3 = sev.get("pos", Vector3.ZERO) as Vector3
		match ev_type:
			"village_barricade_broken":
				hud.show_callout("木栅路障已破，村道开放。", UITheme.GOLD, 3.3)
			"wall_taken":
				hud.show_callout("城墙已夺取，守军退向市集，占领市集即可攻克城镇。", UITheme.GOLD, 3.6)
			"gate_breached":
				hud.show_callout("城门已破，步骑可由城门突入。", UITheme.GOLD, 3.3)
			"ladder_raised":
				vfx_view.spawn_ground_ring(Vector3(pos.x, pos.y + 0.18, pos.z), Color(1.0, 0.84, 0.32), 4.6, 0.78)
				if hud != null:
					hud.show_callout("云梯已架上城墙，步兵开始登城。", Color(1.0, 0.86, 0.36), 3.0)
			"ladder_pushed":
				vfx_view.spawn_ground_ring(Vector3(pos.x, pos.y + 0.18, pos.z), Color(1.0, 0.48, 0.26), 4.6, 0.78)
				if hud != null:
					hud.show_callout("守军推倒了一架云梯。", Color(1.0, 0.52, 0.28), 3.0)

	if cinematic_mode:
		if audio_view != null:
			audio_view.consume_world_events(world)
		world.clear_visual_events()
		return

	for rev in world.recent_rally_events:
		var r_team: int = int(rev.get("team", 0))
		var r_pos: Vector3 = rev.get("pos", Vector3.ZERO) as Vector3
		var r_name: String = String(rev.get("name_zh", "部队"))
		var r_cnt: int = int(rev.get("alive_count", 0))
		var r_tc: Dictionary = _resolved_team_colors.get(r_team, {}) as Dictionary
		var ring_col: Color = (r_tc.get("secondary", Color(0.98, 0.86, 0.36)) as Color).lerp(Color.WHITE, 0.18)
		vfx_view.spawn_ground_ring(r_pos, ring_col, 7.2, 0.90)
		if r_team == 0:
			hud.show_callout("%s (%d人) 已重整旗鼓，重返战线。" % [r_name, r_cnt], Color(0.98, 0.86, 0.38), 2.6)
		else:
			hud.show_callout("敌军 %s (%d人) 停止溃逃，重新集结。" % [r_name, r_cnt], Color(0.96, 0.64, 0.32), 2.4)

	for sk in world.recent_skill_events:
		var t: int = int(sk.get("team", 0))
		var skill_name: String = String(sk.get("skill", "hold"))
		var col: Color = Color(0.98, 0.86, 0.35) if skill_name == "hold" else Color(1.0, 0.45, 0.25)
		for sq in world.squads:
			if sq.team == t and sq.get_fighting_count() > 0:
				var c: Vector2 = sq.get_centroid()
				vfx_view.spawn_ground_ring(Vector3(c.x, world.terrain.get_height(c.x, c.y) + 0.15, c.y), col, 6.5, 0.75)

	if audio_view != null:
		audio_view.consume_world_events(world)
	world.clear_visual_events()


# =========================================================================
# Beginner Tutorial Integration
# =========================================================================

func _reset_tutorial_camera_baseline() -> void:
	if rts_camera == null:
		return
	_tut_cam_init_focus = rts_camera.target_focus_xz
	_tut_cam_init_yaw = rts_camera.target_yaw_rad
	_tut_cam_init_dist = rts_camera.target_distance


func _poll_tutorial_camera_action() -> void:
	if not GameSession.tutorial.active or GameSession.tutorial.track != "battle":
		return
	if GameSession.tutorial.get_current_step_id() != "battle_camera_pause":
		return
	if rts_camera == null:
		return
	var moved: bool = rts_camera.target_focus_xz.distance_to(_tut_cam_init_focus) >= 3.5
	var rotated: bool = absf(rts_camera.target_yaw_rad - _tut_cam_init_yaw) >= 0.12
	var zoomed: bool = absf(rts_camera.target_distance - _tut_cam_init_dist) >= 4.0
	if moved or rotated or zoomed:
		_report_tutorial_action("battle_camera_pause")


func _report_tutorial_action(action_id: String) -> void:
	if not GameSession.tutorial.active or GameSession.tutorial.track != "battle":
		return
	var res: Dictionary = GameSession.tutorial.report_action(action_id)
	if bool(res.get("matched", false)):
		hud.tutorial_panel.notify_action_result(res)
		if action_id == "battle_attack" and bool(res.get("completed_step", false)) and paused:
			paused = false
			_hud_dirty = true
			hud.show_callout("进攻命令已下达，暂停已解除。", Color(0.98, 0.84, 0.38), 2.8)


func _on_tutorial_toggle() -> void:
	if GameSession.tutorial.active and GameSession.tutorial.track == "battle":
		GameSession.tutorial.stop_tutorial(false)
		hud.sync_tutorial_overlay()
		hud.show_callout("已关闭战场教程，可点右上角「教程」重新开启。", UITheme.TEXT_MAIN, 2.2)
	else:
		GameSession.tutorial.start_battle_tutorial(_is_campaign_battle)
		_reset_tutorial_camera_baseline()
		hud.tutorial_panel.bind_state(GameSession.tutorial)
		hud.sync_tutorial_overlay()
		hud.show_callout("战场教程已开启，请按右上角步骤操作。", Color(0.66, 0.96, 0.68), 2.8)


func _on_tutorial_finished(_track: String) -> void:
	if _is_campaign_battle:
		hud.show_callout("战场教程已完成，击败敌军后点击「返回大地图」结算战果。", Color(0.66, 0.98, 0.68), 3.6)
	else:
		hud.show_callout("战场教程已完成。可继续演练，或点右上角「主菜单」返回。", Color(0.66, 0.98, 0.68), 7.0)
		hud.pulse_main_menu_button(12.0)
