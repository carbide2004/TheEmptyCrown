class_name BattleView
extends Node3D
## Main 2.5D Battlefield controller for Calardia.
## Bridges pure BattleWorld simulation with 3D sloped terrain, Billboard paper-soldier sprites,
## Layer-1 procedural paper-puppet animations, floating 3D squad banners, Total War drag-formation controls, and HUD.

const FIXED_SIM_DT: float = 1.0 / 30.0
const HUD_REFRESH_INTERVAL: float = 0.10
const RIGHT_DRAG_THRESHOLD_PX: float = 18.0
const LEFT_DRAG_THRESHOLD_PX: float = 10.0

var registry: DataRegistry
var world: BattleWorld
var current_params: BattleSceneParams = BattleSceneParams.create_field_default(104729)
var terrain_view: TerrainMeshView
var siege_castle_view: SiegeCastleView = null
var rts_camera: RTSCamera
var hud: BattleHUD
var audio_view: BattleAudioView

var _world_env: WorldEnvironment
var _sky_mat: ProceduralSkyMaterial
var _sun_light: DirectionalLight3D

var paused: bool = false
var time_scale: float = 1.0
var _sim_accumulator: float = 0.0
var _hud_refresh_timer: float = 0.0
var _hud_dirty: bool = true
var _result_shown: bool = false
var _paused_before_setup: bool = false
var _suppress_start_horn: bool = false

# Custom pre-battle faction & roster state
var _has_custom_roster: bool = false
var _team0_faction: String = "aurelia"
var _team1_faction: String = "greystone"
var _team0_roster: Array[Dictionary] = []
var _team1_roster: Array[Dictionary] = []

# Visual containers
var _soldiers_root: Node3D
var _banners_root: Node3D
var _projectiles_root: Node3D
var _preview_root: Node3D
var _vfx_root: Node3D
var _shadows_mmi: MultiMeshInstance3D
var _shadows_mm: MultiMesh

# Caches & per-entity visual state
var _unit_textures: Dictionary = {} # unit_id -> Texture2D
var _unit_is_fallback_tex: Dictionary = {} # unit_id -> bool
var _soldier_visuals: Dictionary = {} # soldier_id -> Dictionary
var _squad_banners: Dictionary = {} # squad_id -> Dictionary
var _projectile_nodes: Dictionary = {} # projectile_id -> MeshInstance3D
var _vfx_items: Array[Dictionary] = []

# Shared procedural meshes & materials
var _shadow_mesh: QuadMesh
var _shadow_mat: StandardMaterial3D
var _bolt_mesh: CylinderMesh
var _bolt_mat: StandardMaterial3D
var _arrow_mesh: CylinderMesh
var _arrow_mat: StandardMaterial3D
var _axe_mesh: BoxMesh
var _axe_mat: StandardMaterial3D
var _javelin_mesh: CylinderMesh
var _javelin_mat: StandardMaterial3D
var _slash_mesh: QuadMesh
var _dust_mesh: SphereMesh
var _ring_mesh: TorusMesh
var _preview_dot_mesh: CylinderMesh
var _preview_dot_mat: StandardMaterial3D
var _preview_arrow_mesh: PrismMesh
var _preview_arrow_mat: StandardMaterial3D

# Selection & Total War mouse state
var selected_squad_ids: Array[int] = []
var _lmb_down: bool = false
var _lmb_dragging: bool = false
var _lmb_start_screen: Vector2 = Vector2.ZERO
var _rmb_down: bool = false
var _rmb_dragging: bool = false
var _rmb_start_screen: Vector2 = Vector2.ZERO
var _rmb_start_ground: Vector2 = Vector2.ZERO
var _rmb_current_ground: Vector2 = Vector2.ZERO

# Preview pools
var _preview_dots: Array[MeshInstance3D] = []
var _preview_arrows: Array[MeshInstance3D] = []
var _waypoint_dots: Array[MeshInstance3D] = []
var _waypoint_mat: StandardMaterial3D
var _selection_rings: Dictionary = {} # squad_id -> MeshInstance3D


func _ready() -> void:
	_setup_environment()
	_setup_shared_resources()
	_setup_scene_roots()

	registry = DataRegistry.new()
	if not registry.load_all():
		push_error("BattleView: Could not load data/*.json!")
		return

	_preload_unit_textures()
	hud.init_pre_battle(registry)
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
	# Soft dark elliptical ground shadow texture
	var sh_img: Image = Image.create(64, 64, false, Image.FORMAT_RGBA8)
	for y in range(64):
		for x in range(64):
			var nx: float = (float(x) - 31.5) / 30.0
			var ny: float = (float(y) - 31.5) / 30.0
			var d: float = sqrt(nx * nx + ny * ny)
			var a: float = clampf(1.0 - smoothstep(0.15, 0.95, d), 0.0, 1.0) * 0.56
			sh_img.set_pixel(x, y, Color(0.05, 0.04, 0.03, a))
	var sh_tex: ImageTexture = ImageTexture.create_from_image(sh_img)

	_shadow_mesh = QuadMesh.new()
	_shadow_mesh.size = Vector2(1.45, 0.95)
	_shadow_mesh.orientation = PlaneMesh.FACE_Y
	_shadow_mat = StandardMaterial3D.new()
	_shadow_mat.albedo_texture = sh_tex
	_shadow_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_shadow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_shadow_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED

	# Projectile meshes & materials (crossbow bolt, bow arrow, spinning throwing axe, desert javelin)
	_bolt_mesh = CylinderMesh.new()
	_bolt_mesh.top_radius = 0.025
	_bolt_mesh.bottom_radius = 0.04
	_bolt_mesh.height = 0.95
	_bolt_mesh.radial_segments = 5
	_bolt_mat = StandardMaterial3D.new()
	_bolt_mat.albedo_color = Color(0.92, 0.85, 0.66)
	_bolt_mat.emission_enabled = true
	_bolt_mat.emission = Color(0.75, 0.62, 0.35)
	_bolt_mat.emission_energy_multiplier = 0.6

	_arrow_mesh = CylinderMesh.new()
	_arrow_mesh.top_radius = 0.020
	_arrow_mesh.bottom_radius = 0.032
	_arrow_mesh.height = 1.10
	_arrow_mesh.radial_segments = 5
	_arrow_mat = StandardMaterial3D.new()
	_arrow_mat.albedo_color = Color(0.96, 0.92, 0.80)
	_arrow_mat.emission_enabled = true
	_arrow_mat.emission = Color(0.78, 0.72, 0.54)
	_arrow_mat.emission_energy_multiplier = 0.55

	_axe_mesh = BoxMesh.new()
	_axe_mesh.size = Vector3(0.10, 0.56, 0.34)
	_axe_mat = StandardMaterial3D.new()
	_axe_mat.albedo_color = Color(0.78, 0.84, 0.90)
	_axe_mat.metallic = 0.75
	_axe_mat.roughness = 0.35
	_axe_mat.emission_enabled = true
	_axe_mat.emission = Color(0.55, 0.68, 0.80)
	_axe_mat.emission_energy_multiplier = 0.65

	_javelin_mesh = CylinderMesh.new()
	_javelin_mesh.top_radius = 0.024
	_javelin_mesh.bottom_radius = 0.042
	_javelin_mesh.height = 1.75
	_javelin_mesh.radial_segments = 6
	_javelin_mat = StandardMaterial3D.new()
	_javelin_mat.albedo_color = Color(0.94, 0.74, 0.42)
	_javelin_mat.emission_enabled = true
	_javelin_mat.emission = Color(0.86, 0.62, 0.28)
	_javelin_mat.emission_energy_multiplier = 0.65

	# Slash arc & dust meshes
	_slash_mesh = QuadMesh.new()
	_slash_mesh.size = Vector2(1.4, 0.38)
	_dust_mesh = SphereMesh.new()
	_dust_mesh.radius = 0.45
	_dust_mesh.height = 0.75
	_dust_mesh.radial_segments = 7
	_dust_mesh.rings = 4

	# Ground ring mesh for selection & shockwaves
	_ring_mesh = TorusMesh.new()
	_ring_mesh.inner_radius = 0.88
	_ring_mesh.outer_radius = 1.0
	_ring_mesh.rings = 24
	_ring_mesh.ring_segments = 6

	# Formation drag preview dot & facing arrow
	_preview_dot_mesh = CylinderMesh.new()
	_preview_dot_mesh.top_radius = 0.42
	_preview_dot_mesh.bottom_radius = 0.48
	_preview_dot_mesh.height = 0.14
	_preview_dot_mesh.radial_segments = 10
	_preview_dot_mat = StandardMaterial3D.new()
	_preview_dot_mat.albedo_color = Color(0.95, 0.82, 0.36, 0.88)
	_preview_dot_mat.emission_enabled = true
	_preview_dot_mat.emission = Color(0.95, 0.78, 0.25)
	_preview_dot_mat.emission_energy_multiplier = 1.25
	_preview_dot_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_preview_dot_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

	_preview_arrow_mesh = PrismMesh.new()
	_preview_arrow_mesh.size = Vector3(2.2, 2.4, 0.25)
	_preview_arrow_mat = StandardMaterial3D.new()
	_preview_arrow_mat.albedo_color = Color(1.0, 0.88, 0.42, 0.94)
	_preview_arrow_mat.emission_enabled = true
	_preview_arrow_mat.emission = Color(1.0, 0.80, 0.28)
	_preview_arrow_mat.emission_energy_multiplier = 1.5
	_preview_arrow_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_preview_arrow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

	_waypoint_mat = StandardMaterial3D.new()
	_waypoint_mat.albedo_color = Color(0.45, 0.88, 0.82, 0.88)
	_waypoint_mat.emission_enabled = true
	_waypoint_mat.emission = Color(0.36, 0.82, 0.76)
	_waypoint_mat.emission_energy_multiplier = 1.25
	_waypoint_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_waypoint_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED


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

	_projectiles_root = Node3D.new()
	_projectiles_root.name = "ProjectilesRoot"
	add_child(_projectiles_root)

	_preview_root = Node3D.new()
	_preview_root.name = "FormationPreviewRoot"
	add_child(_preview_root)

	_vfx_root = Node3D.new()
	_vfx_root.name = "VFXRoot"
	add_child(_vfx_root)

	audio_view = BattleAudioView.new()
	audio_view.name = "BattleAudioView"
	add_child(audio_view)

	hud = BattleHUD.new()
	hud.name = "BattleHUD"
	add_child(hud)
	hud.squad_card_clicked.connect(_on_hud_squad_card_clicked)
	hud.formation_requested.connect(_apply_formation_to_selected)
	hud.pause_toggled.connect(_toggle_pause)
	hud.speed_toggled.connect(_toggle_speed)
	hud.mute_toggled.connect(_toggle_mute)
	hud.restart_requested.connect(_start_new_battle)
	hud.regenerate_requested.connect(_start_battle_with_params)
	hud.setup_requested.connect(func() -> void: _open_pre_battle_setup(true))
	hud.custom_battle_requested.connect(_on_custom_battle_configured)
	hud.setup_cancelled.connect(_on_pre_battle_cancelled)


func _open_pre_battle_setup(allow_cancel: bool) -> void:
	_paused_before_setup = paused
	paused = true
	_hud_dirty = true
	hud.open_pre_battle(current_params, _team0_faction, _team0_roster, _team1_faction, _team1_roster, allow_cancel)


func _on_pre_battle_cancelled() -> void:
	paused = _paused_before_setup
	_hud_dirty = true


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
	_has_custom_roster = true
	_start_battle_with_params(p_params)


func _start_new_battle() -> void:
	_start_battle_with_params(current_params)


func _start_battle_with_params(p_params: BattleSceneParams) -> void:
	if p_params != null:
		current_params = p_params.duplicate_params()
	else:
		current_params = BattleSceneParams.create_field_default(104729)

	paused = false
	time_scale = 1.0
	_sim_accumulator = 0.0
	_result_shown = false
	selected_squad_ids.clear()
	_clear_drag_preview()

	# Clear dynamic visual nodes & previous siege fortress
	for root_n in [_soldiers_root, _banners_root, _projectiles_root, _vfx_root]:
		for ch in root_n.get_children():
			ch.queue_free()
	if siege_castle_view != null:
		siege_castle_view.queue_free()
		siege_castle_view = null

	_shadows_mmi = null
	_shadows_mm = null
	_soldier_visuals.clear()
	_squad_banners.clear()
	_projectile_nodes.clear()
	_selection_rings.clear()
	_vfx_items.clear()
	_hud_dirty = true
	_hud_refresh_timer = 0.0

	var setup: BattleSetup
	if _has_custom_roster:
		setup = BattleSetup.create_custom_battle(registry, current_params, _team0_faction, _team0_roster, _team1_faction, _team1_roster)
	else:
		setup = BattleSetup.create_from_params(current_params)
	world = BattleWorld.new()
	if not world.initialize(setup, registry, true):
		push_error("BattleView: BattleWorld failed to initialize.")
		return

	_apply_biome_atmosphere(current_params.biome)
	terrain_view.build_from_heightfield(world.terrain)

	if world.siege_layout != null:
		siege_castle_view = SiegeCastleView.new()
		siege_castle_view.name = "SiegeCastleView"
		add_child(siege_castle_view)
		siege_castle_view.build_castle(world.siege_layout, world.terrain)

	rts_camera.terrain_ref = world.terrain
	if world.siege_layout != null:
		rts_camera.reset_to_overview(Vector2(0.0, 2.0), 46.0, 0.0)
	else:
		rts_camera.reset_to_overview(Vector2(0.0, 22.0), 42.0, 0.0)

	_spawn_all_visuals()
	hud.setup_for_battle(world, _unit_textures)
	hud.sync_scene_params(current_params)
	if audio_view != null:
		audio_view.start_battle(current_params.biome, not _suppress_start_horn)

	# Select all player squads initially so player can command right away
	for sq in world.squads:
		if sq.team == 0:
			selected_squad_ids.append(sq.id)

	var f0_name: String = String(registry.get_faction(String(setup.team_factions.get(0, "aurelia"))).get("name_zh", "奥瑞恩王国"))
	var f1_name: String = String(registry.get_faction(String(setup.team_factions.get(1, "greystone"))).get("name_zh", "格雷石共和国"))
	if world.siege_layout != null:
		hud.show_callout("🏰 云梯攻城战 — %s 攻打 %s" % [f0_name, f1_name], Color(0.98, 0.80, 0.36), 3.6)
	else:
		hud.show_callout("⚔ 野外遭遇战 — %s vs %s" % [f0_name, f1_name], Color(0.95, 0.82, 0.40), 3.0)


func _preload_unit_textures() -> void:
	_unit_textures.clear()
	_unit_is_fallback_tex.clear()

	for uid in registry.get_all_unit_ids():
		var udef: Dictionary = registry.get_unit(uid)
		var spath: String = String(udef.get("sprite_path", ""))
		var loaded_tex: Texture2D = null

		if not spath.is_empty():
			if ResourceLoader.exists(spath):
				loaded_tex = ResourceLoader.load(spath) as Texture2D
			if loaded_tex == null:
				var abs_path: String = ProjectSettings.globalize_path(spath)
				if FileAccess.file_exists(abs_path):
					var img: Image = Image.new()
					if img.load(abs_path) == OK:
						loaded_tex = ImageTexture.create_from_image(img)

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
	# Create a single batched MultiMeshInstance3D for all soldier ground shadows (1 draw call vs 224)
	_shadows_mm = MultiMesh.new()
	_shadows_mm.transform_format = MultiMesh.TRANSFORM_3D
	_shadows_mm.mesh = _shadow_mesh
	_shadows_mm.instance_count = world.all_soldiers.size()
	_shadows_mmi = MultiMeshInstance3D.new()
	_shadows_mmi.name = "SoldierShadowsMultiMesh"
	_shadows_mmi.multimesh = _shadows_mm
	_shadows_mmi.material_override = _shadow_mat
	_shadows_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_soldiers_root.add_child(_shadows_mmi)

	var shadow_idx: int = 0
	for sq in world.squads:
		var fdef: Dictionary = registry.get_faction(String(sq.unit_def.get("faction", "aurelia")))
		var f_primary: Color = Color.from_string(String(fdef.get("primary_color", "#9E2A2B")), Color(0.62, 0.16, 0.17))
		var f_secondary: Color = Color.from_string(String(fdef.get("secondary_color", "#D4A338")), Color(0.83, 0.64, 0.22))

		var tex: Texture2D = _unit_textures.get(sq.unit_id, null) as Texture2D
		var is_fallback: bool = bool(_unit_is_fallback_tex.get(sq.unit_id, false))
		var world_h: float = float(sq.unit_def.get("sprite_world_height", 2.6 if sq.is_mounted() else 2.0))

		# Spawn each soldier paper-puppet node
		for s in sq.soldiers:
			_spawn_soldier_visual(s, tex, world_h, is_fallback, f_secondary, shadow_idx)
			shadow_idx += 1

		# Spawn floating 3D Squad Banner
		_spawn_squad_banner(sq, f_primary, f_secondary)

		# Spawn selection ring under player squads
		if sq.team == 0:
			var ring: MeshInstance3D = MeshInstance3D.new()
			ring.mesh = _ring_mesh
			var rmat: StandardMaterial3D = StandardMaterial3D.new()
			rmat.albedo_color = Color(0.95, 0.80, 0.32, 0.82)
			rmat.emission_enabled = true
			rmat.emission = Color(0.92, 0.74, 0.24)
			rmat.emission_energy_multiplier = 1.1
			rmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			rmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			ring.material_override = rmat
			ring.visible = false
			_banners_root.add_child(ring)
			_selection_rings[sq.id] = ring


func _spawn_soldier_visual(
	s: SoldierSim,
	tex: Texture2D,
	world_h: float,
	is_fallback: bool,
	commander_gold: Color,
	shadow_idx: int
) -> void:
	var root: Node3D = Node3D.new()
	root.name = "Soldier_%d" % s.id
	var y: float = world.terrain.get_height(s.pos.x, s.pos.y)
	root.position = Vector3(s.pos.x, y, s.pos.y)
	_soldiers_root.add_child(root)

	# Batched ground contact shadow in MultiMesh
	var sh_scale: float = 1.65 if s.mounted else 1.0
	var sh_basis: Basis = Basis.from_scale(Vector3(sh_scale, 1.0, sh_scale))
	if _shadows_mm != null and shadow_idx < _shadows_mm.instance_count:
		_shadows_mm.set_instance_transform(shadow_idx, Transform3D(sh_basis, Vector3(s.pos.x, y + 0.04, s.pos.y)))

	# Paper-soldier Sprite3D anchored cleanly at feet (single-pass ALPHA_CUT_DISCARD + contact shadow = 5x faster GPU)
	var sprite: Sprite3D = Sprite3D.new()
	sprite.texture = tex
	sprite.centered = true
	sprite.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	sprite.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
	sprite.alpha_scissor_threshold = 0.42
	sprite.shaded = true
	sprite.double_sided = true
	sprite.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	sprite.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var tex_h: float = float(tex.get_height()) if tex != null else 512.0
	var bottom_margin_px: float = 14.0 if is_fallback else 28.0
	var cmd_boost: float = 1.12 if s.is_commander else 1.0
	# Normalize pixels-per-meter against process_sprites.py CATEGORY_SPECS so all unit classes
	# (512px infantry/archer/pikeman, 640px cavalry) keep exact human/horse proportions.
	var ref_body_px: float = tex_h
	if not is_fallback:
		ref_body_px = 500.0 if s.mounted else 360.0
	sprite.pixel_size = (world_h * cmd_boost) / maxf(64.0, ref_body_px)
	sprite.offset = Vector2(0.0, tex_h * 0.5 - bottom_margin_px)
	root.add_child(sprite)

	# Commander golden halo crown disc beneath feet
	if s.is_commander:
		var cmd_ring: MeshInstance3D = MeshInstance3D.new()
		cmd_ring.mesh = _ring_mesh
		cmd_ring.scale = Vector3(1.15, 0.35, 1.15)
		cmd_ring.position = Vector3(0.0, 0.06, 0.0)
		cmd_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var cmat: StandardMaterial3D = StandardMaterial3D.new()
		cmat.albedo_color = commander_gold
		cmat.emission_enabled = true
		cmat.emission = commander_gold
		cmat.emission_energy_multiplier = 1.4
		cmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		cmd_ring.material_override = cmat
		root.add_child(cmd_ring)

	_soldier_visuals[s.id] = {
		"root": root,
		"sprite": sprite,
		"shadow_idx": shadow_idx,
		"shadow_basis": sh_basis,
		"flip_x": 1.0,
		"target_flip": 1.0,
		"dead_switched": false,
		"dead_settled": false,
		"dust_timer": 0.0,
		"base_modulate": Color(1.06, 1.02, 0.94, 1.0) if s.is_commander else Color.WHITE,
	}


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
	label.outline_size = 10
	label.outline_modulate = Color(0.06, 0.05, 0.04, 0.95)
	label.modulate = secondary if sq.team == 0 else Color(0.76, 0.92, 0.80)
	label.pixel_size = 0.0115
	label.position = Vector3(0.0, 0.90 + y_shift, 0.0)
	root.add_child(label)

	# Stacked floating bar plate: Red Strength + Gold Morale + Teal Stamina (+ Blue/Amber Ammo if ranged/thrown)
	var bg_h: float = 0.75 if has_ammo_bar else 0.59
	var bar_bg: MeshInstance3D = _make_banner_quad(Vector2(2.68, bg_h), Color(0.08, 0.07, 0.06, 0.88), true, 0)
	bar_bg.position = Vector3(0.0, 0.31 if has_ammo_bar else 0.27, 0.0)
	root.add_child(bar_bg)

	var strength_fg: MeshInstance3D = _make_banner_quad(Vector2(2.52, 0.15), Color(0.86, 0.26, 0.23, 1.0), false, 1)
	strength_fg.position = Vector3(0.0, 0.44 + y_shift, 0.0)
	root.add_child(strength_fg)

	var morale_fg: MeshInstance3D = _make_banner_quad(Vector2(2.52, 0.13), Color(0.90, 0.74, 0.30, 1.0), false, 1)
	morale_fg.position = Vector3(0.0, 0.26 + y_shift, 0.0)
	root.add_child(morale_fg)

	var stamina_fg: MeshInstance3D = _make_banner_quad(Vector2(2.52, 0.12), Color(0.32, 0.78, 0.62, 1.0), false, 1)
	stamina_fg.position = Vector3(0.0, 0.09 + y_shift, 0.0)
	root.add_child(stamina_fg)

	var ammo_fg: MeshInstance3D = null
	var ammo_fg_mat: StandardMaterial3D = null
	if has_ammo_bar:
		var init_ammo_col: Color = Color(0.45, 0.74, 0.96, 1.0) if has_ranged else Color(0.90, 0.68, 0.34, 1.0)
		ammo_fg = _make_banner_quad(Vector2(2.52, 0.12), init_ammo_col, false, 1)
		ammo_fg.position = Vector3(0.0, 0.05, 0.0)
		root.add_child(ammo_fg)
		ammo_fg_mat = ammo_fg.material_override as StandardMaterial3D

	# Faction crest diamond badge
	var crest: MeshInstance3D = _make_banner_quad(Vector2(0.55, 0.68), primary, false, 1)
	crest.position = Vector3(0.0, 1.50 + y_shift, 0.0)
	root.add_child(crest)

	_squad_banners[sq.id] = {
		"root": root,
		"label": label,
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

	# Step simulation at fixed 30Hz substeps respecting pause & time_scale
	if not paused:
		_sim_accumulator += delta * time_scale
		var max_steps: int = 3
		var steps_done: int = 0
		while _sim_accumulator >= FIXED_SIM_DT and steps_done < max_steps:
			world.step(FIXED_SIM_DT)
			_sim_accumulator -= FIXED_SIM_DT
			steps_done += 1

	_consume_sim_events()
	_sync_soldier_visuals(delta)
	_sync_squad_banners()
	_sync_projectiles(delta)
	if siege_castle_view != null and world.siege_layout != null:
		siege_castle_view.sync_from_layout(world.siege_layout, delta)
		siege_castle_view.sync_engines(world.siege_engines, world.terrain, delta)
	_update_vfx(delta)
	if audio_view != null:
		audio_view.update_continuous(world, rts_camera.distance, paused, delta)

	if _rmb_dragging:
		_update_formation_drag_preview()
	_sync_waypoint_paths()

	_hud_refresh_timer += delta
	if _hud_dirty or _hud_refresh_timer >= HUD_REFRESH_INTERVAL:
		_hud_refresh_timer = 0.0
		_hud_dirty = false
		hud.refresh_state(world, selected_squad_ids, paused, time_scale)

	if world.battle_over and not _result_shown:
		_result_shown = true
		var res: BattleResult = world.build_result()
		if audio_view != null:
			audio_view.play_battle_end(res.winner_team == 0)
		hud.show_result_modal(res, registry)


func _unhandled_input(event: InputEvent) -> void:
	if world == null:
		return
	if hud != null and hud.is_pre_battle_open():
		if event is InputEventKey:
			var k_pre: InputEventKey = event as InputEventKey
			if k_pre.pressed and not k_pre.echo and k_pre.physical_keycode == KEY_ESCAPE:
				hud.close_pre_battle()
				_on_pre_battle_cancelled()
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
				if bool(pick["hit"]):
					var gp: Vector3 = pick["pos"] as Vector3
					_rmb_down = true
					_rmb_dragging = false
					_rmb_start_screen = mb.position
					_rmb_start_ground = Vector2(gp.x, gp.z)
					_rmb_current_ground = _rmb_start_ground
			else:
				if _rmb_down:
					if _rmb_dragging:
						_commit_formation_drag_order(mb.shift_pressed)
					else:
						_handle_right_click(mb.position, mb.shift_pressed)
				_rmb_down = false
				_rmb_dragging = false
				_clear_drag_preview()

	elif event is InputEventMouseMotion:
		var mm: InputEventMouseMotion = event as InputEventMouseMotion
		if _lmb_down:
			if not _lmb_dragging and mm.position.distance_to(_lmb_start_screen) >= LEFT_DRAG_THRESHOLD_PX:
				_lmb_dragging = true
			if _lmb_dragging:
				var min_p: Vector2 = Vector2(minf(_lmb_start_screen.x, mm.position.x), minf(_lmb_start_screen.y, mm.position.y))
				var size_p: Vector2 = Vector2(absf(mm.position.x - _lmb_start_screen.x), absf(mm.position.y - _lmb_start_screen.y))
				hud.set_box_select(true, Rect2(min_p, size_p))

		if _rmb_down and not selected_squad_ids.is_empty():
			var pick: Dictionary = rts_camera.screen_to_ground(mm.position)
			if bool(pick["hit"]):
				var gp: Vector3 = pick["pos"] as Vector3
				_rmb_current_ground = Vector2(gp.x, gp.z)
			if not _rmb_dragging and mm.position.distance_to(_rmb_start_screen) >= RIGHT_DRAG_THRESHOLD_PX:
				_rmb_dragging = true


func _handle_key_press(keycode: int, shift_held: bool) -> void:
	match keycode:
		KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6:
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
			hud.toggle_scene_generator()
		KEY_B:
			_open_pre_battle_setup(true)
		KEY_M:
			_toggle_mute()
		KEY_R:
			_start_new_battle()


func _get_player_squads() -> Array[SquadSim]:
	var out: Array[SquadSim] = []
	for sq in world.squads:
		if sq.team == 0:
			out.append(sq)
	return out


func _on_hud_squad_card_clicked(squad_id: int, shift_held: bool, double_click: bool) -> void:
	_hud_dirty = true
	if shift_held:
		if selected_squad_ids.has(squad_id):
			selected_squad_ids.erase(squad_id)
		else:
			selected_squad_ids.append(squad_id)
	else:
		selected_squad_ids = [squad_id]

	if double_click:
		var sq: SquadSim = world.get_squad(squad_id)
		if sq != null and sq.get_alive_count() > 0:
			rts_camera.focus_on(sq.get_centroid())


func _apply_formation_to_selected(form_id: String) -> void:
	_hud_dirty = true
	var form_def: Dictionary = registry.get_formation(form_id)
	if form_def.is_empty():
		return
	var applied_any: bool = false
	for sq_id in selected_squad_ids:
		var sq: SquadSim = world.get_squad(sq_id)
		if sq != null and sq.team == 0 and sq.get_fighting_count() > 0:
			sq.set_formation(form_id, form_def)
			applied_any = true
	if applied_any:
		if audio_view != null:
			audio_view.play_command("formation")
		hud.show_callout("变阵：%s" % String(form_def.get("name_zh", form_id)), Color(0.92, 0.80, 0.42), 1.4)


func _toggle_mute() -> void:
	if audio_view == null:
		return
	var m: bool = audio_view.toggle_mute()
	hud.set_muted(m)


func _toggle_pause() -> void:
	paused = not paused
	_hud_dirty = true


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
		if sq.team != 0 or sq.get_alive_count() <= 0:
			continue
		var c2: Vector2 = sq.get_centroid()
		var c3: Vector3 = Vector3(c2.x, world.terrain.get_height(c2.x, c2.y) + 1.2, c2.y)
		if rts_camera.camera.is_position_behind(c3):
			continue
		var sp: Vector2 = rts_camera.camera.unproject_position(c3)
		if box.has_point(sp):
			if not selected_squad_ids.has(sq.id):
				selected_squad_ids.append(sq.id)


func _handle_right_click(screen_pos: Vector2, shift_held: bool = false) -> void:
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
				_spawn_ground_ring_vfx(Vector3(clicked_eng.pos.x, ey, clicked_eng.pos.y), Color(1.0, 0.84, 0.32), 4.6, 0.65)
				var act_str: String = "攀登" if clicked_eng.is_ladder_raised() else "架设"
				if audio_view != null:
					audio_view.play_command("move")
				hud.show_callout("🪜 部队前往%s：%s" % [act_str, clicked_eng.name_zh], Color(0.98, 0.86, 0.38), 2.2)
				return

	# 1. Check if clicking an enemy squad -> ATTACK / CHARGE (supports Shift queueing!)
	var enemy_sq: SquadSim = _pick_squad_near_screen(screen_pos, 1, 58.0)
	if enemy_sq == null and has_ground:
		enemy_sq = _pick_squad_near_world(ground_xz, 1, 7.0)

	if enemy_sq != null:
		var pursue_routed: bool = (enemy_sq.order == SquadSim.Order.ROUTING)
		for sq in active_selected:
			# Horse archers with ammo skirmish-orbit on attack click instead of suicidal lance charging
			var do_charge: bool = sq.is_mounted() and not (sq.is_horse_archer() and sq.has_ammo())
			if shift_held:
				sq.queue_attack(enemy_sq.id, do_charge, pursue_routed)
			else:
				sq.issue_attack(enemy_sq.id, do_charge, pursue_routed)
		var ec: Vector2 = enemy_sq.get_centroid()
		if audio_view != null:
			audio_view.play_command("attack")
		_spawn_ground_ring_vfx(Vector3(ec.x, world.terrain.get_height(ec.x, ec.y) + 0.12, ec.y), Color(0.95, 0.28, 0.22), 4.5, 0.55)
		return

	# 2. Otherwise Right-Click Ground -> Move (or Shift+RMB Waypoint Queue) preserving relative formation
	if not has_ground:
		return
	var dest_2d: Vector2 = world.terrain.clamp_position(ground_xz, 5.0)
	var move_plan: Dictionary = _compute_preserved_group_move(active_selected, dest_2d, shift_held)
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
		_spawn_ground_ring_vfx(Vector3(sq_dest.x, world.terrain.get_height(sq_dest.x, sq_dest.y) + 0.12, sq_dest.y), ring_col, ring_r, 0.45)
	if audio_view != null:
		audio_view.play_command("move")


func _compute_preserved_group_move(
	squads_sel: Array[SquadSim],
	dest_2d: Vector2,
	shift_held: bool
) -> Dictionary:
	## Preserves relative offsets between selected squads (soft-compressing overly scattered groups
	## and gently separating squads that have collapsed on top of each other).
	var n: int = squads_sel.size()
	var origins: Array[Vector2] = []
	var group_origin: Vector2 = Vector2.ZERO
	for sq in squads_sel:
		var orig: Vector2 = sq.get_last_planned_pos() if shift_held else sq.get_centroid()
		origins.append(orig)
		group_origin += orig
	group_origin /= float(maxi(1, n))

	var face: Vector2 = (dest_2d - group_origin).normalized()
	if face.length_squared() < 0.001:
		face = squads_sel[0].target_facing if n > 0 else Vector2(0.0, -1.0)
	var right_vec: Vector2 = Vector2(-face.y, face.x)

	if n == 1:
		var single_dests: Array[Vector2] = [dest_2d]
		return {"dests": single_dests, "facing": face}

	var max_rad: float = 0.0
	var rels: Array[Vector2] = []
	for orig in origins:
		var r: Vector2 = orig - group_origin
		rels.append(r)
		max_rad = maxf(max_rad, r.length())

	# Soft-compress only if squads are scattered very far apart so destinations stay near the clicked area
	var compress: float = 26.0 / max_rad if max_rad > 26.0 else 1.0
	var dests: Array[Vector2] = []
	for i in range(n):
		dests.append(dest_2d + rels[i] * compress)

	# Gentle anti-overlap pass so stacked squads (< 8.5m) don't pile onto the exact same spot
	var min_sep: float = 8.5
	for _pass in range(2):
		for i in range(n):
			for j in range(i + 1, n):
				var diff: Vector2 = dests[j] - dests[i]
				var dist: float = diff.length()
				if dist < min_sep:
					var push_dir: Vector2 = (diff / dist) if dist > 0.05 else right_vec
					if dist <= 0.05 and squads_sel[i].is_ranged() != squads_sel[j].is_ranged():
						# Keep melee ahead of ranged if both squads were completely overlapping
						push_dir = -face if squads_sel[j].is_ranged() else face
					var half_push: float = (min_sep - dist) * 0.5
					dests[i] -= push_dir * half_push
					dests[j] += push_dir * half_push

	for i in range(n):
		dests[i] = world.terrain.clamp_position(dests[i], 5.0)
	return {"dests": dests, "facing": face}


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


func _compute_drag_plan() -> Array[Dictionary]:
	## Computes per-squad {squad, center, facing, columns, slots} from right-click drag A -> B.
	var active_selected: Array[SquadSim] = _get_active_selected_squads()
	var plan: Array[Dictionary] = []
	if active_selected.is_empty():
		return plan

	var a: Vector2 = world.terrain.clamp_position(_rmb_start_ground, 5.0)
	var b: Vector2 = world.terrain.clamp_position(_rmb_current_ground, 5.0)
	var drag_vec: Vector2 = b - a
	var drag_len: float = drag_vec.length()
	if drag_len < 1.0:
		drag_vec = Vector2(1.0, 0.0)
		drag_len = 8.0

	var right_dir: Vector2 = drag_vec / drag_len
	# Classic Total War left-to-right drag faces forward: (-right.y, right.x)? Let's verify:
	# If right_dir = (+1, 0), facing North is (0, -1) => (right_dir.y, -right_dir.x)!
	var facing_dir: Vector2 = Vector2(right_dir.y, -right_dir.x).normalized()

	var n: int = active_selected.size()
	var shift_held: bool = Input.is_key_pressed(KEY_SHIFT)
	# Sort squads left-to-right along the drag line so units never cross paths unnecessarily
	var ordered: Array[SquadSim] = active_selected.duplicate()
	ordered.sort_custom(func(sa: SquadSim, sb: SquadSim) -> bool:
		var pa: Vector2 = sa.get_last_planned_pos() if shift_held else sa.get_centroid()
		var pb: Vector2 = sb.get_last_planned_pos() if shift_held else sb.get_centroid()
		return (pa - a).dot(right_dir) < (pb - a).dot(right_dir)
	)

	var gap_between_squads: float = 2.6
	var usable_len: float = maxf(float(n) * 3.0, drag_len - gap_between_squads * float(maxi(0, n - 1)))
	var seg_len: float = usable_len / float(n)

	for i in range(n):
		var sq: SquadSim = ordered[i]
		var alive_n: int = sq.get_alive_count()
		var sx: float = float(sq.formation_def.get("spacing_x", 1.65)) * (1.24 if sq.is_mounted() else 1.0)
		var desired_cols: int = clampi(int(round(seg_len / maxf(0.8, sx))) + 1, 2, maxi(2, alive_n))
		var t_center: float = (float(i) + 0.5) / float(n)
		var center: Vector2 = world.terrain.clamp_position(a.lerp(b, t_center), 5.0)
		var slots: Array[Vector2] = sq.compute_formation_slots(center, facing_dir, desired_cols, sq.formation_def, alive_n)
		plan.append({
			"squad": sq,
			"center": center,
			"facing": facing_dir,
			"columns": desired_cols,
			"slots": slots,
		})

	return plan


func _update_formation_drag_preview() -> void:
	var plan: Array[Dictionary] = _compute_drag_plan()
	var dot_idx: int = 0
	var arrow_idx: int = 0

	for item in plan:
		var slots: Array[Vector2] = item["slots"] as Array[Vector2]
		var center: Vector2 = item["center"] as Vector2
		var facing: Vector2 = item["facing"] as Vector2

		for slot in slots:
			var clamped: Vector2 = world.terrain.clamp_position(slot, 2.5)
			var dot: MeshInstance3D = _get_or_create_preview_dot(dot_idx)
			dot.visible = true
			dot.position = Vector3(clamped.x, world.terrain.get_height(clamped.x, clamped.y) + 0.14, clamped.y)
			dot_idx += 1

		# Facing arrow hovering slightly ahead of squad center
		var arrow: MeshInstance3D = _get_or_create_preview_arrow(arrow_idx)
		arrow.visible = true
		var arrow_p: Vector2 = world.terrain.clamp_position(center + facing * 3.8, 3.0)
		arrow.position = Vector3(arrow_p.x, world.terrain.get_height(arrow_p.x, arrow_p.y) + 0.35, arrow_p.y)
		# Orient PrismMesh flat on ground pointing toward facing
		var yaw: float = atan2(facing.x, facing.y)
		arrow.rotation = Vector3(PI * 0.5, yaw, 0.0)
		arrow_idx += 1

	for i in range(dot_idx, _preview_dots.size()):
		_preview_dots[i].visible = false
	for j in range(arrow_idx, _preview_arrows.size()):
		_preview_arrows[j].visible = false

	# Update floating HUD elevation & terrain pill for the dragged formation midpoint
	if not plan.is_empty():
		var mid_xz: Vector2 = world.terrain.clamp_position(_rmb_start_ground.lerp(_rmb_current_ground, 0.5), 5.0)
		var mid_h: float = world.terrain.get_height(mid_xz.x, mid_xz.y)
		hud.set_drag_elevation_pill(true, get_viewport().get_mouse_position(), mid_h, _format_drag_terrain_tag(mid_xz, mid_h))
	else:
		hud.set_drag_elevation_pill(false)


func _format_drag_terrain_tag(pos_xz: Vector2, elev_m: float) -> String:
	var tag: String = ""
	if world.siege_layout != null and world.siege_layout.is_on_rampart(pos_xz):
		return "🏰 城墙之上"
	if world.terrain.is_in_water(pos_xz.x, pos_xz.y):
		return "🌊 浅滩涉水"
	if world.terrain.is_in_forest(pos_xz.x, pos_xz.y):
		tag = "🌲 密林掩护"
	elif elev_m >= 6.5:
		tag = "▲ 高地优势"
	elif elev_m <= -0.5:
		tag = "▼ 河谷低地"
	if world.terrain.is_in_snow(pos_xz.x, pos_xz.y):
		tag = (tag + " · ❄雪地") if not tag.is_empty() else "❄ 雪地减速"
	elif world.terrain.is_in_desert(pos_xz.x, pos_xz.y):
		tag = (tag + " · ☀沙漠") if not tag.is_empty() else "☀ 沙漠热浪"
	return tag


func _commit_formation_drag_order(shift_held: bool = false) -> void:
	var plan: Array[Dictionary] = _compute_drag_plan()
	for item in plan:
		var sq: SquadSim = item["squad"] as SquadSim
		if shift_held:
			sq.queue_move(item["center"] as Vector2, item["facing"] as Vector2, int(item["columns"]))
		else:
			sq.issue_move(item["center"] as Vector2, item["facing"] as Vector2, int(item["columns"]))


	if not plan.is_empty() and audio_view != null:
		audio_view.play_command("move")


func _sync_waypoint_paths() -> void:
	## Draws terrain-hugging route breadcrumbs & waypoint nodes for selected squads with active/queued waypoints.
	var dot_idx: int = 0
	for sq_id in selected_squad_ids:
		var sq: SquadSim = world.get_squad(sq_id)
		if sq == null or sq.team != 0 or sq.get_fighting_count() <= 0:
			continue
		if sq.order != SquadSim.Order.MOVE and sq.order_queue.is_empty():
			continue

		var pts: Array[Vector2] = [sq.get_centroid()]
		if sq.order == SquadSim.Order.MOVE:
			pts.append(sq.target_pos)
		elif (sq.order == SquadSim.Order.ATTACK_SQUAD or sq.order == SquadSim.Order.CHARGE) and sq.target_squad_id > 0:
			var tsq: SquadSim = world.get_squad(sq.target_squad_id)
			if tsq != null and tsq.get_alive_count() > 0:
				pts.append(tsq.get_centroid())

		for q_item in sq.order_queue:
			var q_type: String = String(q_item.get("type", ""))
			if q_type == "move":
				pts.append(q_item["pos"] as Vector2)
			elif q_type == "attack":
				var q_sq: SquadSim = world.get_squad(int(q_item.get("target_squad_id", -1)))
				if q_sq != null and q_sq.get_alive_count() > 0:
					pts.append(q_sq.get_centroid())

		if pts.size() < 2:
			continue

		for leg in range(pts.size() - 1):
			var a: Vector2 = pts[leg]
			var b: Vector2 = pts[leg + 1]
			var leg_len: float = a.distance_to(b)
			var steps: int = clampi(int(leg_len / 3.4), 1, 16)
			for s_i in range(1, steps + 1):
				var t: float = float(s_i) / float(steps)
				var p: Vector2 = a.lerp(b, t)
				var is_node: bool = (s_i == steps)
				var dot: MeshInstance3D = _get_or_create_waypoint_dot(dot_idx)
				dot.visible = true
				dot.position = Vector3(p.x, world.terrain.get_height(p.x, p.y) + 0.16, p.y)
				var sc: float = 1.55 if is_node else 0.52
				dot.scale = Vector3(sc, 1.0, sc)
				dot_idx += 1

	for i in range(dot_idx, _waypoint_dots.size()):
		_waypoint_dots[i].visible = false


func _get_or_create_waypoint_dot(idx: int) -> MeshInstance3D:
	while _waypoint_dots.size() <= idx:
		var m: MeshInstance3D = MeshInstance3D.new()
		m.mesh = _preview_dot_mesh
		m.material_override = _waypoint_mat
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_preview_root.add_child(m)
		_waypoint_dots.append(m)
	return _waypoint_dots[idx]


func _clear_drag_preview() -> void:
	for d in _preview_dots:
		d.visible = false
	for a in _preview_arrows:
		a.visible = false
	if hud != null:
		hud.set_drag_elevation_pill(false)


func _get_or_create_preview_dot(idx: int) -> MeshInstance3D:
	while _preview_dots.size() <= idx:
		var m: MeshInstance3D = MeshInstance3D.new()
		m.mesh = _preview_dot_mesh
		m.material_override = _preview_dot_mat
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_preview_root.add_child(m)
		_preview_dots.append(m)
	return _preview_dots[idx]


func _get_or_create_preview_arrow(idx: int) -> MeshInstance3D:
	while _preview_arrows.size() <= idx:
		var m: MeshInstance3D = MeshInstance3D.new()
		m.mesh = _preview_arrow_mesh
		m.material_override = _preview_arrow_mat
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_preview_root.add_child(m)
		_preview_arrows.append(m)
	return _preview_arrows[idx]


func _get_active_selected_squads() -> Array[SquadSim]:
	var out: Array[SquadSim] = []
	for sq_id in selected_squad_ids:
		var sq: SquadSim = world.get_squad(sq_id)
		if sq != null and sq.team == 0 and sq.get_fighting_count() > 0:
			out.append(sq)
	return out


func _pick_squad_near_screen(screen_pos: Vector2, team: int, max_px: float) -> SquadSim:
	var best: SquadSim = null
	var best_d: float = max_px
	for sq in world.squads:
		if sq.team != team or sq.get_alive_count() <= 0:
			continue
		var c2: Vector2 = sq.get_centroid()
		var c3: Vector3 = Vector3(c2.x, world.terrain.get_height(c2.x, c2.y) + 2.2, c2.y)
		if rts_camera.camera.is_position_behind(c3):
			continue
		var sp: Vector2 = rts_camera.camera.unproject_position(c3)
		var d: float = sp.distance_to(screen_pos)
		if d < best_d:
			best_d = d
			best = sq
	return best


func _pick_squad_near_world(world_xz: Vector2, team: int, max_dist: float) -> SquadSim:
	var best: SquadSim = null
	var best_d: float = max_dist
	for sq in world.squads:
		if sq.team != team or sq.get_alive_count() <= 0:
			continue
		var d: float = sq.get_centroid().distance_to(world_xz)
		if d < best_d:
			best_d = d
			best = sq
	return best


func _sync_soldier_visuals(delta: float) -> void:
	var cam_right_2d: Vector2 = rts_camera.get_camera_right_2d()
	var hidden_shadow_xf: Transform3D = Transform3D(Basis.from_scale(Vector3.ZERO), Vector3(0.0, -50.0, 0.0))

	for s in world.all_soldiers:
		if not _soldier_visuals.has(s.id):
			continue
		var v: Dictionary = _soldier_visuals[s.id] as Dictionary
		if bool(v["dead_settled"]):
			continue

		var root: Node3D = v["root"] as Node3D
		var sprite: Sprite3D = v["sprite"] as Sprite3D
		var sh_idx: int = int(v["shadow_idx"])

		if s.exited_map:
			root.visible = false
			if _shadows_mm != null:
				_shadows_mm.set_instance_transform(sh_idx, hidden_shadow_xf)
			v["dead_settled"] = true
			continue
		root.visible = true

		var ground_y: float = world.terrain.get_height(s.pos.x, s.pos.y)
		root.position = Vector3(s.pos.x, ground_y, s.pos.y)

		if not s.alive:
			# Death flop: switch off billboard and flatten onto terrain slope!
			if not bool(v["dead_switched"]):
				v["dead_switched"] = true
				sprite.billboard = BaseMaterial3D.BILLBOARD_DISABLED
				if _shadows_mm != null:
					_shadows_mm.set_instance_transform(sh_idx, hidden_shadow_xf)

			var fall_t: float = clampf(s.death_time / 0.34, 0.0, 1.0)
			var ease_fall: float = 1.0 - pow(1.0 - fall_t, 3.0)
			var n: Vector3 = world.terrain.get_normal(s.pos.x, s.pos.y)
			var slope_pitch: float = atan2(n.z, n.y)
			var slope_roll: float = -atan2(n.x, n.y)

			sprite.position = Vector3(0.0, lerpf(0.0, 0.07, ease_fall), 0.0)
			sprite.rotation = Vector3(
				lerpf(0.0, -PI * 0.48 + slope_pitch, ease_fall),
				s.death_fall_dir * 0.35,
				lerpf(0.0, slope_roll, ease_fall)
			)
			var flip_last: float = float(v["flip_x"])
			sprite.flip_h = (flip_last < 0.0)
			sprite.scale = Vector3(1.0, 1.0, 1.0)
			sprite.modulate = Color.WHITE.lerp(Color(0.50, 0.46, 0.44, 0.90), ease_fall)
			if fall_t >= 1.0:
				v["dead_settled"] = true
			continue

		if _shadows_mm != null:
			_shadows_mm.set_instance_transform(
				sh_idx,
				Transform3D(v["shadow_basis"] as Basis, Vector3(s.pos.x, ground_y + 0.04, s.pos.y))
			)

		# Living soldier Layer-1 Paper-Puppet Procedural Animations
		# 1. Smooth 0.12s 3D paper-flip turn across camera plane.
		# NOTE: Godot 4 BILLBOARD_FIXED_Y ignores negative scale.x (uses length of basis axis),
		# so horizontal mirroring MUST drive sprite.flip_h while abs(safe_flip) drives the card-turn width!
		var speed: float = s.vel.length()
		var target_flip: float = float(v.get("target_flip", 1.0))
		var move_right: float = cam_right_2d.dot(s.vel)
		if speed > 0.35 and absf(move_right) > 0.18:
			# Flip immediately whenever movement direction has a leftward/rightward screen component
			target_flip = -1.0 if move_right < 0.0 else 1.0
		else:
			var face_right: float = cam_right_2d.dot(s.facing)
			if absf(face_right) > 0.08:
				target_flip = -1.0 if face_right < 0.0 else 1.0
		v["target_flip"] = target_flip

		var flip_x: float = move_toward(float(v["flip_x"]), target_flip, delta / 0.06)
		v["flip_x"] = flip_x
		var safe_flip: float = flip_x if absf(flip_x) >= 0.06 else (0.06 if flip_x >= 0.0 else -0.06)
		sprite.flip_h = (flip_x < 0.0)

		var breath: float = sin(s.anim_phase * 0.9) * 0.024
		var bob_y: float = 0.0
		var tilt_z: float = 0.0

		if s.mounted:
			# Cavalry gallop bounce & aggressive charge lean
			if speed > 0.4:
				bob_y = absf(sin(s.anim_phase * 2.3)) * clampf(speed * 0.055, 0.0, 0.36)
				tilt_z = sin(s.anim_phase * 2.3) * 0.06 - safe_flip * clampf(s.charge_momentum * 0.18, 0.0, 0.18)
			# Spawn hoof dust (snow puffs in snow, golden sand in desert) while galloping/charging fast
			var dtimer: float = float(v["dust_timer"]) - delta
			if (s.charge_momentum > 0.48 or speed > 7.8) and dtimer <= 0.0:
				dtimer = 0.14
				var puff_col: Color = Color(0.68, 0.62, 0.50, 0.55)
				if world.terrain.is_in_snow(s.pos.x, s.pos.y):
					puff_col = Color(0.86, 0.91, 0.96, 0.62)
				elif world.terrain.is_in_desert(s.pos.x, s.pos.y):
					puff_col = Color(0.88, 0.74, 0.46, 0.58)
				_spawn_dust_puff(Vector3(s.pos.x, ground_y + 0.25, s.pos.y), 0.55, puff_col)
			v["dust_timer"] = dtimer
		else:
			# Infantry marching bob + playful side-tilt wobble
			if speed > 0.35:
				bob_y = absf(sin(s.anim_phase * 2.15)) * clampf(speed * 0.052, 0.0, 0.22)
				tilt_z = sin(s.anim_phase * 2.15) * clampf(speed * 0.030, 0.0, 0.12)

		# Melee attack lunge offset + snap lean
		var lunge_offset: Vector3 = Vector3.ZERO
		if s.attack_lunge > 0.01:
			var l_amt: float = sin(s.attack_lunge * PI) * (0.48 if s.mounted else 0.34)
			lunge_offset = Vector3(s.attack_dir.x * l_amt, 0.0, s.attack_dir.y * l_amt)
			tilt_z -= safe_flip * s.attack_lunge * 0.20

		# Stunned (Breach Shock / Boulder Knockback) fast dizzy side-wobble + amber daze tint
		var base_mod: Color = v["base_modulate"] as Color
		if s.stun_timer > 0.01:
			var stun_t: float = Time.get_ticks_msec() * 0.028 + float(s.id) * 1.7
			tilt_z += sin(stun_t) * 0.26
			bob_y += absf(cos(stun_t)) * 0.08
			base_mod = base_mod.lerp(Color(1.42, 1.04, 0.42, 1.0), 0.65)

		sprite.position = Vector3(lunge_offset.x, bob_y, lunge_offset.z)
		sprite.scale = Vector3(absf(safe_flip) * (1.0 - breath * 0.5), 1.0 + breath, 1.0)
		sprite.rotation = Vector3(0.0, 0.0, tilt_z)

		# Hit flash modulate (bright warm flash on taking damage)
		if s.hit_flash > 0.01:
			sprite.modulate = base_mod.lerp(Color(2.4, 2.1, 1.7, 1.0), clampf(s.hit_flash, 0.0, 1.0))
		else:
			sprite.modulate = base_mod


func _sync_squad_banners() -> void:
	var pulse: float = 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.008)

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
		var is_sel: bool = selected_squad_ids.has(sq.id)
		var next_text: String = _format_squad_banner_text(sq, alive_n, c, gy)
		if is_routing:
			if sq.shattered:
				label.modulate = Color(0.72, 0.42, 0.42)
				crest_mat.albedo_color = Color(0.45, 0.45, 0.45)
			else:
				label.modulate = Color(1.0, 0.96, 0.92).lerp(Color(1.0, 0.45, 0.42), pulse)
				crest_mat.albedo_color = Color(0.95, 0.95, 0.95).lerp(Color(0.75, 0.75, 0.75), pulse)
		else:
			label.modulate = Color(1.0, 0.92, 0.50) if is_sel else ((b["secondary"] as Color) if sq.team == 0 else Color(0.74, 0.92, 0.78))
			crest_mat.albedo_color = Color(1.0, 0.85, 0.35) if is_sel else (b["primary"] as Color)

		if next_text != String(b["last_text"]):
			b["last_text"] = next_text
			label.text = next_text

		var hp_ratio: float = clampf(float(alive_n) / float(maxi(1, sq.initial_count)), 0.02, 1.0)
		strength_fg.scale = Vector3(hp_ratio, 1.0, 1.0)

		var m_ratio: float = clampf(sq.morale / 100.0, 0.02, 1.0)
		morale_fg.scale = Vector3(m_ratio, 1.0, 1.0)
		if sq.morale > 55.0:
			morale_fg_mat.albedo_color = Color(0.90, 0.74, 0.30)
		elif sq.morale > 28.0:
			morale_fg_mat.albedo_color = Color(0.95, 0.58, 0.20)
		else:
			morale_fg_mat.albedo_color = Color(0.94, 0.32, 0.22)

		var s_ratio: float = clampf(sq.cached_avg_stamina / 100.0, 0.0, 1.0)
		stamina_fg.visible = s_ratio > 0.015
		if stamina_fg.visible:
			stamina_fg.scale = Vector3(s_ratio, 1.0, 1.0)
			var f_tier: int = sq.get_fatigue_tier()
			if f_tier >= SoldierSim.FatigueTier.VERY_TIRED:
				stamina_fg_mat.albedo_color = Color(0.90, 0.32, 0.26)
			elif f_tier >= SoldierSim.FatigueTier.TIRED:
				stamina_fg_mat.albedo_color = Color(0.92, 0.68, 0.24)
			else:
				stamina_fg_mat.albedo_color = Color(0.32, 0.78, 0.62)

		if ammo_fg != null and ammo_fg_mat != null:
			var thrown_only: bool = bool(b["ammo_is_thrown_only"])
			var max_a: float = float(maxi(1, sq.get_max_thrown_ammo() if thrown_only else sq.get_max_ammo()))
			var avg_a: float = sq.get_average_thrown_ammo() if thrown_only else sq.get_average_ammo()
			var a_ratio: float = clampf(avg_a / max_a, 0.0, 1.0)
			ammo_fg.visible = a_ratio > 0.015
			if ammo_fg.visible:
				ammo_fg.scale = Vector3(a_ratio, 1.0, 1.0)
				if a_ratio <= 0.25:
					ammo_fg_mat.albedo_color = Color(0.95, 0.56, 0.24)
				elif thrown_only:
					ammo_fg_mat.albedo_color = Color(0.90, 0.68, 0.34)
				else:
					ammo_fg_mat.albedo_color = Color(0.45, 0.74, 0.96)

		if _selection_rings.has(sq.id):
			var ring: MeshInstance3D = _selection_rings[sq.id] as MeshInstance3D
			ring.visible = is_sel and not is_routing
			if ring.visible:
				var ring_r: float = clampf(sqrt(float(alive_n)) * (1.35 if sq.is_mounted() else 1.05), 2.4, 8.5)
				ring.position = Vector3(c.x, gy + 0.12, c.y)
				ring.scale = Vector3(ring_r, 0.25, ring_r)


func _format_squad_banner_text(sq: SquadSim, alive_n: int, c: Vector2, gy: float) -> String:
	var unit_name: String = String(sq.unit_def.get("name_zh", sq.unit_id))
	if sq.order == SquadSim.Order.ROUTING:
		return ("💀 %s (%d) 溃散!" if sq.shattered else "🏳 %s (%d) 溃逃!") % [unit_name, alive_n]
	var star: String = "★ " if sq.is_commander_squad else ""
	var braced_tag: String = " [架枪]" if (sq.is_braced() and float(sq.unit_def.get("anti_cavalry_mult", 1.0)) >= 1.8) else ""
	var terrain_tag: String = ""
	if world.siege_layout != null and world.siege_layout.is_on_rampart(c):
		terrain_tag = " 🏰城头"
	elif world.terrain.is_in_water(c.x, c.y):
		terrain_tag = " 🌊涉水"
	elif world.terrain.is_in_forest(c.x, c.y):
		terrain_tag = " 🌲密林"
	elif world.siege_layout == null and gy >= 6.5:
		terrain_tag = " ▲高地"
	elif world.terrain.is_in_snow(c.x, c.y):
		terrain_tag = " ❄雪地"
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
	return "%s%s (%d)%s%s%s%s" % [star, unit_name, alive_n, braced_tag, terrain_tag, fatigue_tag, ammo_tag]


func _sync_projectiles(_delta: float) -> void:
	var active_ids: Dictionary = {}
	for p in world.projectiles:
		active_ids[p.id] = true
		var mesh_inst: MeshInstance3D
		if _projectile_nodes.has(p.id):
			mesh_inst = _projectile_nodes[p.id] as MeshInstance3D
		else:
			mesh_inst = MeshInstance3D.new()
			match p.kind:
				"throwing_axe":
					mesh_inst.mesh = _axe_mesh
					mesh_inst.material_override = _axe_mat
				"javelin":
					mesh_inst.mesh = _javelin_mesh
					mesh_inst.material_override = _javelin_mat
				"arrow":
					mesh_inst.mesh = _arrow_mesh
					mesh_inst.material_override = _arrow_mat
				_:
					mesh_inst.mesh = _bolt_mesh
					mesh_inst.material_override = _bolt_mat
			mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_projectiles_root.add_child(mesh_inst)
			_projectile_nodes[p.id] = mesh_inst

		mesh_inst.position = p.pos
		if p.vel.length_squared() > 0.1:
			var dir: Vector3 = p.vel.normalized()
			var up_ref: Vector3 = Vector3.UP if absf(dir.y) < 0.96 else Vector3.RIGHT
			var x_axis: Vector3 = up_ref.cross(dir).normalized()
			var z_axis: Vector3 = x_axis.cross(dir).normalized()
			var basis_flight: Basis = Basis(x_axis, dir, z_axis)
			if p.spin_rate > 0.01 and not p.stuck:
				basis_flight = basis_flight * Basis(Vector3.RIGHT, p.age * p.spin_rate)
			mesh_inst.transform.basis = basis_flight

	var to_remove: Array[int] = []
	for pid_var in _projectile_nodes.keys():
		var pid: int = int(pid_var)
		if not active_ids.has(pid):
			(_projectile_nodes[pid] as MeshInstance3D).queue_free()
			to_remove.append(pid)
	for pid in to_remove:
		_projectile_nodes.erase(pid)


func _consume_sim_events() -> void:
	for hit in world.recent_melee_hits:
		var pos: Vector3 = hit["pos"] as Vector3
		var blocked: bool = bool(hit.get("blocked", false))
		var canopy_blocked: bool = bool(hit.get("canopy_blocked", false))
		var heavy: bool = bool(hit.get("heavy", false))
		var col: Color = Color(0.45, 0.78, 0.36, 0.92) if canopy_blocked else (Color(1.0, 0.85, 0.35, 0.95) if blocked else (Color(1.0, 0.45, 0.30, 0.95) if heavy else Color(0.95, 0.94, 0.86, 0.85)))
		_spawn_slash_vfx(pos, col, 1.35 if heavy else 0.95)

	for ch in world.recent_charge_impacts:
		var pos: Vector3 = ch["pos"] as Vector3
		var countered: bool = bool(ch.get("countered", false))
		if countered:
			_spawn_ground_ring_vfx(Vector3(pos.x, pos.y - 0.85, pos.z), Color(0.38, 0.90, 0.55), 3.6, 0.5)
			_spawn_slash_vfx(pos, Color(0.85, 1.0, 0.72), 1.8)
		else:
			_spawn_ground_ring_vfx(Vector3(pos.x, pos.y - 0.85, pos.z), Color(1.0, 0.65, 0.24), 4.2, 0.55)
			_spawn_dust_puff(pos, 1.15)
			_spawn_dust_puff(pos + Vector3(0.7, 0.1, -0.5), 0.9)

	# Consume Assault Ladder siege events
	for sev in world.recent_siege_events:
		var ev_type: String = String(sev.get("type", ""))
		var pos: Vector3 = sev.get("pos", Vector3.ZERO) as Vector3
		match ev_type:
			"ladder_raised":
				_spawn_ground_ring_vfx(Vector3(pos.x, pos.y + 0.18, pos.z), Color(1.0, 0.84, 0.32), 4.6, 0.78)
				hud.show_callout("🪜 云梯已搭上城墙！步兵开始登城！", Color(1.0, 0.86, 0.36), 3.0)
			"ladder_pushed":
				_spawn_ground_ring_vfx(Vector3(pos.x, pos.y + 0.18, pos.z), Color(1.0, 0.48, 0.26), 4.6, 0.78)
				hud.show_callout("⚠ 守军推倒了一架云梯！", Color(1.0, 0.52, 0.28), 3.0)

	for rev in world.recent_rally_events:
		var r_team: int = int(rev.get("team", 0))
		var r_pos: Vector3 = rev.get("pos", Vector3.ZERO) as Vector3
		var r_name: String = String(rev.get("name_zh", "部队"))
		var r_cnt: int = int(rev.get("alive_count", 0))
		var ring_col: Color = Color(0.98, 0.86, 0.36) if r_team == 0 else Color(0.50, 0.88, 0.56)
		_spawn_ground_ring_vfx(r_pos, ring_col, 7.2, 0.90)
		if r_team == 0:
			hud.show_callout("📯 部队重整！%s (%d人) 重返战阵！" % [r_name, r_cnt], Color(0.98, 0.86, 0.38), 2.6)
		else:
			hud.show_callout("⚠ 敌军重整：%s (%d人) 停止溃逃！" % [r_name, r_cnt], Color(0.96, 0.64, 0.32), 2.4)

	for sk in world.recent_skill_events:
		var t: int = int(sk.get("team", 0))
		var skill_name: String = String(sk.get("skill", "hold"))
		var col: Color = Color(0.98, 0.86, 0.35) if skill_name == "hold" else Color(1.0, 0.45, 0.25)
		for sq in world.squads:
			if sq.team == t and sq.get_fighting_count() > 0:
				var c: Vector2 = sq.get_centroid()
				_spawn_ground_ring_vfx(Vector3(c.x, world.terrain.get_height(c.x, c.y) + 0.15, c.y), col, 6.5, 0.75)

	if audio_view != null:
		audio_view.consume_world_events(world)
	world.clear_visual_events()


func _spawn_slash_vfx(pos: Vector3, color: Color, scale_mult: float) -> void:
	if _vfx_items.size() > 70:
		return
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.mesh = _slash_mesh
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = color
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = 1.8
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = pos
	mi.scale = Vector3.ONE * scale_mult
	_vfx_root.add_child(mi)
	_vfx_items.append({
		"node": mi,
		"mat": mat,
		"kind": "slash",
		"age": 0.0,
		"life": 0.18,
		"start_scale": scale_mult,
	})


func _spawn_dust_puff(pos: Vector3, scale_mult: float, puff_color: Color = Color(0.68, 0.62, 0.50, 0.55)) -> void:
	if _vfx_items.size() > 85:
		return
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.mesh = _dust_mesh
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = puff_color
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = pos
	mi.scale = Vector3.ONE * scale_mult
	_vfx_root.add_child(mi)
	_vfx_items.append({
		"node": mi,
		"mat": mat,
		"kind": "dust",
		"age": 0.0,
		"life": 0.55,
		"start_scale": scale_mult,
	})


func _spawn_ground_ring_vfx(pos: Vector3, color: Color, max_radius: float, life: float) -> void:
	if _vfx_items.size() > 80:
		return
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.mesh = _ring_mesh
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = color
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = 1.4
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = pos
	mi.scale = Vector3(0.6, 0.2, 0.6)
	_vfx_root.add_child(mi)
	_vfx_items.append({
		"node": mi,
		"mat": mat,
		"kind": "ring",
		"age": 0.0,
		"life": life,
		"max_radius": max_radius,
	})


func _update_vfx(delta: float) -> void:
	var kept: Array[Dictionary] = []
	for item in _vfx_items:
		var age: float = float(item["age"]) + delta
		var life: float = float(item["life"])
		var node: MeshInstance3D = item["node"] as MeshInstance3D
		if age >= life:
			node.queue_free()
			continue
		item["age"] = age
		var t: float = age / life
		var mat: StandardMaterial3D = item["mat"] as StandardMaterial3D
		var kind: String = String(item["kind"])

		if kind == "slash":
			var sc: float = float(item["start_scale"]) * (1.0 + t * 0.5)
			node.scale = Vector3(sc, sc * (1.0 - t * 0.4), sc)
			mat.albedo_color.a = 1.0 - t
		elif kind == "dust":
			node.position.y += delta * 1.4
			var sc: float = float(item["start_scale"]) * (1.0 + t * 1.4)
			node.scale = Vector3.ONE * sc
			mat.albedo_color.a = 0.55 * (1.0 - t)
		elif kind == "ring":
			var r: float = lerpf(0.7, float(item["max_radius"]), 1.0 - pow(1.0 - t, 2.0))
			node.scale = Vector3(r, 0.25, r)
			mat.albedo_color.a = 0.9 * (1.0 - t)

		kept.append(item)
	_vfx_items = kept
