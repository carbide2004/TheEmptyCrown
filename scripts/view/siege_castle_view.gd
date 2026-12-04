class_name SiegeCastleView
extends Node3D
## Playable 2.5D/3D Medieval fortress and ladder assault renderer for Calardia.
## Matches SiegeLayout coordinates and elevations 1:1 with hand-painted triplanar stone & oak timber,
## seamless stone curtain walls, 4 watchtowers with Greystone pennants, sealed dark-oak iron-bound Main Gate,
## symmetric inner courtyard stone stairs, living courtyard houses & southern Aurelia camp,
## 4 detailed 3D wooden assault ladders, and the Courtyard Keep Capture Flag.

const CASTLE_STONE_TEX_PATH: String = "res://assets/textures/castle_stone.png"
const CASTLE_WOOD_TEX_PATH: String = "res://assets/textures/castle_wood.png"

const HOUSE_SPRITE_PATH: String = "res://assets/sprites/siege/medieval_house.png"
const TENT_SPRITE_PATH: String = "res://assets/sprites/siege/war_tent.png"
const PALISADE_SPRITE_PATH: String = "res://assets/sprites/props/palisade_stake.png"

const DEFAULT_DEF_PRIMARY: Color = Color(0.18, 0.35, 0.24)
const DEFAULT_DEF_SECONDARY: Color = Color(0.55, 0.62, 0.64)
const DEFAULT_ATT_PRIMARY: Color = Color(0.62, 0.16, 0.17)
const DEFAULT_ATT_SECONDARY: Color = Color(0.83, 0.64, 0.22)

var _def_primary: Color = DEFAULT_DEF_PRIMARY
var _def_secondary: Color = DEFAULT_DEF_SECONDARY
var _att_primary: Color = DEFAULT_ATT_PRIMARY
var _att_secondary: Color = DEFAULT_ATT_SECONDARY

var _stone_mat: StandardMaterial3D
var _stone_dark_mat: StandardMaterial3D
var _outer_mat: StandardMaterial3D
var _timber_mat: StandardMaterial3D
var _gate_wood_mat: StandardMaterial3D
var _iron_mat: StandardMaterial3D
var _shadow_mesh: QuadMesh
var _shadow_mat: StandardMaterial3D
var _ring_mesh: TorusMesh

var _tex_house: Texture2D
var _tex_tent: Texture2D
var _tex_palisade: Texture2D
var _prop_sprite_mats: Dictionary = {} # Texture2D -> ShaderMaterial

var _wall_top_y: float = 10.6
var _courtyard_y: float = 5.5

# Animated castle components
var _tower_pennants: Array[Node3D] = []

var _gate_doors: Node3D
var _wall_posts: Array[Label3D] = []
var _keep_flag_pivot: Node3D
var _keep_flag_mat: StandardMaterial3D
var _keep_ring_mesh: MeshInstance3D
var _keep_ring_mat: StandardMaterial3D
var _keep_label: Label3D
var _last_keep_text: String = ""
var _keep_flag_base_y: float = 0.0
var _keep_capture_radius: float = 12.0

# Ladders
var _engines_root: Node3D
var _engine_visuals: Dictionary = {} # engine_id -> Dictionary

var _anim_time: float = 0.0
## Cinematics: hide gameplay read-outs (capture label/ring, ladder labels).
var labels_hidden: bool = false


func build_castle(
	siege: SiegeLayout,
	terrain: TerrainHeightField,
	att_primary: Color = DEFAULT_ATT_PRIMARY,
	att_secondary: Color = DEFAULT_ATT_SECONDARY,
	def_primary: Color = DEFAULT_DEF_PRIMARY,
	def_secondary: Color = DEFAULT_DEF_SECONDARY,
	defender_id: String = ""
) -> void:
	for child in get_children():
		child.queue_free()

	_att_primary = att_primary
	_att_secondary = att_secondary
	_def_primary = def_primary
	_def_secondary = def_secondary
	_tower_pennants.clear()
	_wall_posts.clear()
	_engine_visuals.clear()
	_last_keep_text = ""
	_anim_time = 0.0
	_keep_capture_radius = siege.capture_radius
	_wall_top_y = siege.wall_top_y
	_courtyard_y = siege.courtyard_y

	_init_materials_and_assets()
	var palette: Dictionary = siege.props.get("faction_stone_tints", {}) as Dictionary
	if palette.has(defender_id):
		var faction_tint: Color = Color(String(palette[defender_id]))
		_stone_mat.albedo_color *= faction_tint
		_stone_dark_mat.albedo_color *= faction_tint
	_outer_mat = _timber_mat if siege.wall_surface == "timber" else _stone_mat

	var wall_top: float = siege.wall_top_y + 0.04
	var court_y: float = siege.courtyard_y
	var base_y: float = -3.0

	var merlon_transforms: Array[Transform3D] = []
	var wall_depth: float = siege.wall_front_z - siege.wall_back_z
	var wall_y: float = (base_y + wall_top) * 0.5
	var wall_height: float = wall_top - base_y
	var gate_x: float = siege.gate_pos.x
	var gate_edge: float = siege.gate_passage_half_width + 0.2
	for side: float in [-1.0, 1.0]:
		var wall_name: String = "West" if side < 0.0 else "East"
		var inside: float = gate_x + side * gate_edge
		var outer: float = side * siege.wall_half_width
		_add_stone_box("FrontWall" + wall_name, Vector3((inside + outer) * 0.5, wall_y, siege.wall_center_z),
			Vector3(absf(outer - inside), wall_height, wall_depth), _outer_mat, true)
		var deck_inner: float = gate_x + side * (siege.gate_half_width + 2.5)
		var deck_outer: float = outer - side * 3.5
		_add_stone_box(wall_name + "WallTimberDeck", Vector3((deck_inner + deck_outer) * 0.5, wall_top + 0.03, siege.wall_center_z - 0.2),
			Vector3(absf(deck_outer - deck_inner), 0.08, wall_depth - 2.4), _timber_mat, false)
	_build_wall_parapets(siege, wall_top)

	var arch_bot: float = siege.wall_top_y - 0.3
	var arch_top: float = wall_top + 1.55
	_add_stone_box("GatehouseLintel", Vector3(gate_x, (arch_bot + arch_top) * 0.5, siege.wall_center_z),
		Vector3(siege.gate_half_width * 2.0 + 0.6, arch_top - arch_bot, wall_depth + 0.4), _outer_mat, true)
	_add_stone_box("GatehouseArchTrim", Vector3(gate_x, arch_bot + 0.22, siege.wall_front_z + 0.15),
		Vector3(gate_edge * 2.0 + 0.6, 0.55, 0.55), _stone_dark_mat, false)

	var mx: float = -siege.wall_half_width + 2.5
	while mx <= siege.wall_half_width - 2.5:
		var near_ladder: bool = false
		for lx in siege.ladder_xs:
			if absf(mx - lx) < 1.55:
				near_ladder = true
				break
		if absf(mx - gate_x) >= siege.gate_half_width + 5.2 and not near_ladder:
			merlon_transforms.append(Transform3D(Basis.IDENTITY, Vector3(mx, wall_top + 0.72, siege.wall_front_z - 0.3)))
		mx += 2.6
	for gx: float in [-3.4, -1.1, 1.1, 3.4]:
		merlon_transforms.append(Transform3D(Basis.IDENTITY, Vector3(gate_x + gx, arch_top + 0.58, siege.wall_front_z - 0.1)))

	var side_x: float = (siege.side_wall_inner_x + siege.side_wall_outer_x) * 0.5
	var side_z: float = (siege.rear_wall_back_z + siege.wall_center_z) * 0.5
	var side_size: Vector3 = Vector3(siege.side_wall_outer_x - siege.side_wall_inner_x, wall_height, siege.wall_center_z - siege.rear_wall_back_z)
	_add_stone_box("WestCurtainWall", Vector3(-side_x, wall_y, side_z), side_size, _outer_mat, true)
	_add_stone_box("EastCurtainWall", Vector3(side_x, wall_y, side_z), side_size, _outer_mat, true)
	_add_stone_box("RearCurtainWall", Vector3(0.0, wall_y, siege.rear_wall_z),
		Vector3(2.0 * siege.side_wall_outer_x, wall_height, siege.rear_wall_front_z - siege.rear_wall_back_z), _outer_mat, true)

	var mz: float = siege.rear_wall_back_z + 3.5
	var side_merlon_x: float = siege.side_wall_outer_x - 0.35
	while mz <= siege.wall_back_z - 1.5:
		merlon_transforms.append(Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(-side_merlon_x, wall_top + 0.65, mz)))
		merlon_transforms.append(Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(side_merlon_x, wall_top + 0.65, mz)))
		mz += 3.0
	var rmx: float = -siege.side_wall_inner_x + 0.5
	while rmx <= siege.side_wall_inner_x - 0.5:
		merlon_transforms.append(Transform3D(Basis.IDENTITY, Vector3(rmx, wall_top + 0.65, siege.rear_wall_back_z + 0.35)))
		rmx += 3.0

	_add_stone_box("CourtyardPaving", Vector3(0.0, court_y - 0.17, (siege.rear_wall_front_z + siege.wall_back_z) * 0.5),
		Vector3(siege.side_wall_inner_x * 2.0 + 0.4, 0.40, siege.wall_back_z - siege.rear_wall_front_z + 0.4), _stone_dark_mat, false)
	_add_stone_box("GateCauseway", Vector3(gate_x, court_y - 0.16, siege.wall_center_z + 0.5),
		Vector3(siege.gate_passage_half_width * 2.0 + 1.0, 0.40, wall_depth + 1.6), _stone_dark_mat, false)

	var tower_top: float = wall_top + 3.8
	var gate_tower_offset: float = siege.gate_half_width + 2.5
	var gate_tower_size: Vector2 = Vector2(4.8, wall_depth + 0.8)
	var corner_tower_size: Vector2 = Vector2(side_size.x + 2.4, wall_depth + 0.8)
	_build_watchtower("GateTowerWest", Vector3(gate_x - gate_tower_offset, 0.0, siege.wall_center_z + 0.2), gate_tower_size, base_y, tower_top, merlon_transforms, true)
	_build_watchtower("GateTowerEast", Vector3(gate_x + gate_tower_offset, 0.0, siege.wall_center_z + 0.2), gate_tower_size, base_y, tower_top, merlon_transforms, true)
	_build_watchtower("CornerTowerWest", Vector3(-side_x, 0.0, siege.wall_center_z), corner_tower_size, base_y, tower_top, merlon_transforms, false)
	_build_watchtower("CornerTowerEast", Vector3(side_x, 0.0, siege.wall_center_z), corner_tower_size, base_y, tower_top, merlon_transforms, false)
	_build_merlons_multimesh(merlon_transforms)

	_build_inner_courtyard_stairs("WestInnerStairs", siege.west_ramp_center_x, siege.west_ramp_x_max - siege.west_ramp_x_min - 0.6,
		siege.ramp_inner_z, siege.wall_back_z, court_y, wall_top)
	_build_inner_courtyard_stairs("EastInnerStairs", siege.east_ramp_center_x, siege.east_ramp_x_max - siege.east_ramp_x_min - 0.6,
		siege.ramp_inner_z, siege.wall_back_z, court_y, wall_top)
	_build_sealed_main_gate(siege, court_y)
	_build_keep_capture_objective(siege, court_y)
	for zone: Dictionary in siege.wall_objectives:
		var pos: Vector2 = zone["center"] as Vector2
		var label: Label3D = Label3D.new()
		label.position = Vector3(pos.x, wall_top + 4.8, pos.y)
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.no_depth_test = true
		label.font_size = 41
		label.outline_size = 12
		label.fixed_size = true
		label.pixel_size = 0.00045
		label.modulate = Color(1.0, 0.80, 0.45)
		add_child(label)
		_wall_posts.append(label)
	_build_courtyard_houses(siege.props["houses"] as Array, court_y)
	_build_siege_camp_props(siege.props, terrain)

	_engines_root = Node3D.new()
	_engines_root.name = "AssaultLaddersRoot"
	add_child(_engines_root)


func _build_wall_parapets(siege: SiegeLayout, wall_top: float) -> void:
	var ladder_xs: Array[float] = siege.ladder_xs.duplicate()
	ladder_xs.sort()
	for is_west: bool in [true, false]:
		var wall_edge: float = siege.wall_half_width - 1.7
		var gate_edge: float = siege.gate_half_width + 5.1
		var left: float = -wall_edge if is_west else siege.gate_pos.x + gate_edge
		var right: float = siege.gate_pos.x - gate_edge if is_west else wall_edge
		for i in range(ladder_xs.size()):
			var lx: float = ladder_xs[i]
			if lx <= left or lx >= right:
				continue
			var gap_left: float = 1.5 if i % 2 == 0 else 1.4
			_add_parapet(left, lx - gap_left, siege.wall_front_z, wall_top)
			left = lx + 2.9 - gap_left
		_add_parapet(left, right, siege.wall_front_z, wall_top)


func _add_parapet(left: float, right: float, front_z: float, wall_top: float) -> void:
	if right > left:
		_add_stone_box("Parapet", Vector3((left + right) * 0.5, wall_top + 0.26, front_z - 0.25),
			Vector3(right - left, 0.52, 0.55), _stone_dark_mat, false)


func sync_from_layout(siege: SiegeLayout, delta: float) -> void:
	if siege == null:
		return
	_anim_time += delta
	if _gate_doors != null:
		_gate_doors.visible = not siege.is_gate_breached()
	for i in range(_wall_posts.size()):
		_wall_posts[i].visible = not siege.wall_taken and not labels_hidden
		var section: String = String(siege.wall_objectives[i]["name_zh"])
		_wall_posts[i].text = "%s %d%%" % [section, roundi(siege.wall_capture_progress[i] * 100.0)]
	if _keep_ring_mesh != null:
		_keep_ring_mesh.visible = siege.can_capture_keep() and not labels_hidden

	# 1. Fluttering Watchtower Pennants
	for i in range(_tower_pennants.size()):
		var p: Node3D = _tower_pennants[i]
		if is_instance_valid(p):
			p.rotation.y = sin(_anim_time * 3.1 + float(i) * 1.45) * 0.22
			p.rotation.z = cos(_anim_time * 2.4 + float(i) * 0.9) * 0.06

	# 2. Courtyard Keep Capture Banner & Pulsing Circle
	var pulse: float = 0.5 + 0.5 * sin(_anim_time * 4.2)
	var prog: float = clampf(siege.capture_progress, 0.0, 1.0)
	if _keep_flag_pivot != null:
		var hoist_factor: float = absf(prog * 2.0 - 1.0)
		_keep_flag_pivot.position.y = _keep_flag_base_y + lerpf(3.4, 8.2, hoist_factor)
		_keep_flag_pivot.rotation.y = sin(_anim_time * 3.4) * 0.24
	if _keep_flag_mat != null:
		var flag_c: Color = _def_primary.lerp(_att_secondary, clampf(prog * 2.0, 0.0, 1.0)) if prog < 0.5 else _att_secondary.lerp(_att_primary, clampf((prog - 0.5) * 2.0, 0.0, 1.0))
		_keep_flag_mat.albedo_color = flag_c

	if _keep_ring_mat != null:
		var def_glow: Color = _def_primary.lerp(Color(0.85, 0.90, 0.85), 0.32)
		var att_glow: Color = _att_primary.lerp(Color(1.0, 0.85, 0.55), 0.25)
		var ring_col: Color = def_glow
		if siege.capture_contested:
			ring_col = Color(1.0, 0.70, 0.22)
		elif prog > 0.02:
			ring_col = def_glow.lerp(att_glow, prog)
		_keep_ring_mat.albedo_color = Color(ring_col.r, ring_col.g, ring_col.b, 0.52 + pulse * 0.34)
		_keep_ring_mat.emission = ring_col
		_keep_ring_mat.emission_energy_multiplier = 1.0 + pulse * 0.75
	if _keep_ring_mesh != null:
		var r_pulse: float = _keep_capture_radius * (1.0 + pulse * 0.015)
		_keep_ring_mesh.scale = Vector3(r_pulse, 0.32, r_pulse)

	var pct: int = int(round(prog * 100.0))
	var label_name: String = siege.objective_name_zh
	var keep_txt: String = "%s旗帜 %d%%" % [label_name, pct]
	if not siege.can_capture_keep():
		keep_txt = "市集 · 先夺取城墙"
	elif siege.capture_contested:
		keep_txt = "%s争夺中 %d%%" % [label_name, pct]
	elif pct >= 100:
		keep_txt = "%s已占领!" % label_name
	if keep_txt != _last_keep_text and _keep_label != null:
		_last_keep_text = keep_txt
		_keep_label.text = keep_txt
		if siege.capture_contested:
			_keep_label.modulate = Color(1.0, 0.80, 0.34)
		elif prog >= 0.5:
			_keep_label.modulate = _att_secondary.lerp(Color.WHITE, 0.2)
		else:
			_keep_label.modulate = _def_secondary.lerp(Color.WHITE, 0.35)


func sync_engines(
	engines: Array[SiegeEngineSim],
	terrain: TerrainHeightField,
	_delta: float
) -> void:
	if _engines_root == null or terrain == null:
		return

	for eng in engines:
		if eng.kind != SiegeEngineSim.Kind.LADDER:
			continue
		if not _engine_visuals.has(eng.id):
			_spawn_ladder_visual(eng, terrain)

		var ev: Dictionary = _engine_visuals[eng.id] as Dictionary
		var root: Node3D = ev["root"] as Node3D
		var lbl: Label3D = ev["label"] as Label3D

		if not eng.alive:
			root.visible = false
			continue
		root.visible = true

		var base_gy: float = float(ev["base_gy"])
		root.position = Vector3(eng.pos.x, base_gy, eng.pos.y)

		var ladder_pivot: Node3D = ev["ladder_pivot"] as Node3D
		var lean_angle: float = float(ev["lean_angle"])
		var raise_t: float = clampf(eng.raised_progress, 0.0, 1.0)
		var ease_r: float = raise_t * raise_t * (3.0 - 2.0 * raise_t)
		ladder_pivot.rotation = Vector3(lerpf(PI * 0.48, lean_angle, ease_r), 0.0, 0.0)

		var next_txt: String = ""
		var next_col: Color = Color(0.92, 0.88, 0.76)
		if eng.is_ladder_raised():
			next_txt = "已架设 · 攀登中"
			next_col = Color(1.0, 0.86, 0.34)
			lbl.position = Vector3(0.0, (_wall_top_y - base_gy) + 1.4, -2.5)
		elif raise_t > 0.02:
			next_txt = "%s · 架设中 %d%%" % [eng.name_zh, int(round(raise_t * 100.0))]
			next_col = Color(1.0, 0.76, 0.34)
			lbl.position = Vector3(0.0, lerpf(2.8, (_wall_top_y - base_gy) + 1.4, ease_r), lerpf(1.2, -2.5, ease_r))
		else:
			next_txt = "云梯 [右键架设]"
			next_col = Color(0.92, 0.88, 0.76)
			lbl.position = Vector3(0.0, 2.8, 1.8)

		if next_txt != String(ev["last_text"]):
			ev["last_text"] = next_txt
			lbl.text = next_txt
			lbl.modulate = next_col


func _init_materials_and_assets() -> void:
	var stone_tex: Texture2D = ViewAssetUtils.load_texture(CASTLE_STONE_TEX_PATH)
	var wood_tex: Texture2D = ViewAssetUtils.load_texture(CASTLE_WOOD_TEX_PATH)

	_tex_house = ViewAssetUtils.load_texture(HOUSE_SPRITE_PATH)
	_tex_tent = ViewAssetUtils.load_texture(TENT_SPRITE_PATH)
	_tex_palisade = ViewAssetUtils.load_texture(PALISADE_SPRITE_PATH)

	_stone_mat = StandardMaterial3D.new()
	_stone_mat.albedo_texture = stone_tex
	_stone_mat.albedo_color = Color(0.92, 0.89, 0.84)
	_stone_mat.uv1_triplanar = true
	_stone_mat.uv1_scale = Vector3(0.16, 0.16, 0.16)
	_stone_mat.roughness = 0.90
	_stone_mat.metallic = 0.0

	_stone_dark_mat = StandardMaterial3D.new()
	_stone_dark_mat.albedo_texture = stone_tex
	_stone_dark_mat.albedo_color = Color(0.76, 0.74, 0.70)
	_stone_dark_mat.uv1_triplanar = true
	_stone_dark_mat.uv1_scale = Vector3(0.18, 0.18, 0.18)
	_stone_dark_mat.roughness = 0.92
	_stone_dark_mat.metallic = 0.0

	_timber_mat = StandardMaterial3D.new()
	_timber_mat.albedo_texture = wood_tex
	_timber_mat.albedo_color = Color(0.86, 0.78, 0.68) if wood_tex != null else Color(0.31, 0.22, 0.14)
	_timber_mat.uv1_triplanar = true
	_timber_mat.uv1_scale = Vector3(0.30, 0.30, 0.30)
	_timber_mat.roughness = 0.90
	_timber_mat.metallic = 0.0

	_gate_wood_mat = StandardMaterial3D.new()
	_gate_wood_mat.albedo_texture = wood_tex
	_gate_wood_mat.albedo_color = Color(0.58, 0.46, 0.36) if wood_tex != null else Color(0.24, 0.16, 0.10)
	_gate_wood_mat.uv1_triplanar = true
	_gate_wood_mat.uv1_scale = Vector3(0.34, 0.34, 0.34)
	_gate_wood_mat.roughness = 0.88

	_iron_mat = StandardMaterial3D.new()
	_iron_mat.albedo_color = Color(0.20, 0.21, 0.23)
	_iron_mat.roughness = 0.54
	_iron_mat.metallic = 0.55

	# Soft elliptical ground contact shadow for ladders, houses, and camp tents (cached via ViewAssetUtils)
	var sh_tex: ImageTexture = ViewAssetUtils.get_soft_shadow_texture()

	_shadow_mesh = QuadMesh.new()
	_shadow_mesh.size = Vector2(1.0, 1.0)
	_shadow_mesh.orientation = PlaneMesh.FACE_Y
	_shadow_mat = StandardMaterial3D.new()
	_shadow_mat.albedo_texture = sh_tex
	_shadow_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_shadow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_shadow_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED

	_ring_mesh = TorusMesh.new()
	_ring_mesh.inner_radius = 0.91
	_ring_mesh.outer_radius = 1.0
	_ring_mesh.rings = 32
	_ring_mesh.ring_segments = 6


func _add_stone_box(
	node_name: String,
	center: Vector3,
	size: Vector3,
	mat: StandardMaterial3D,
	cast_sh: bool,
	parent_node: Node3D = null
) -> MeshInstance3D:
	var bm: BoxMesh = BoxMesh.new()
	bm.size = size
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = bm
	mi.material_override = mat
	mi.position = center
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_sh else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if parent_node != null:
		parent_node.add_child(mi)
	else:
		add_child(mi)
	return mi


func _add_ground_shadow(parent_node: Node3D, local_pos: Vector3, size_xz: Vector2) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.mesh = _shadow_mesh
	mi.material_override = _shadow_mat
	mi.position = local_pos
	mi.scale = Vector3(size_xz.x, 1.0, size_xz.y)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent_node.add_child(mi)
	return mi


func _create_prop_sprite(
	tex: Texture2D,
	world_h: float,
	bottom_margin_px: float,
	flip_h: bool = false
) -> Sprite3D:
	var spr: Sprite3D = Sprite3D.new()
	spr.texture = tex
	spr.centered = true
	spr.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	spr.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
	spr.alpha_scissor_threshold = 0.42
	spr.shaded = true
	spr.double_sided = true
	spr.flip_h = flip_h
	spr.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	spr.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if not _prop_sprite_mats.has(tex):
		_prop_sprite_mats[tex] = ViewAssetUtils.make_paper_sprite_material(tex, Color.WHITE, true, 0.42)
	spr.material_override = _prop_sprite_mats[tex] as ShaderMaterial
	var tex_h: float = float(tex.get_height()) if tex != null else 512.0
	var body_px: float = maxf(64.0, tex_h - bottom_margin_px * 2.0)
	spr.pixel_size = world_h / body_px
	spr.offset = Vector2(0.0, tex_h * 0.5 - bottom_margin_px)
	return spr


func _build_watchtower(
	node_name: String,
	pos_xz: Vector3,
	footprint: Vector2,
	base_y: float,
	top_y: float,
	merlon_transforms: Array[Transform3D],
	is_gate_tower: bool
) -> void:
	# Main stone shaft
	_add_stone_box(node_name, Vector3(pos_xz.x, 0.5 * (base_y + top_y), pos_xz.z), Vector3(footprint.x, top_y - base_y, footprint.y), _outer_mat, true)
	# Overhanging stone parapet cornice cap
	var cap_w: float = footprint.x + 0.75
	var cap_d: float = footprint.y + 0.75
	_add_stone_box(node_name + "_Cap", Vector3(pos_xz.x, top_y + 0.30, pos_xz.z), Vector3(cap_w, 0.60, cap_d), _stone_dark_mat, false)

	# 4 Corner merlons on watchtower crown
	var hx: float = cap_w * 0.42
	var hz: float = cap_d * 0.42
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			merlon_transforms.append(Transform3D(Basis.IDENTITY, Vector3(pos_xz.x + float(sx) * hx, top_y + 1.15, pos_xz.z + float(sz) * hz)))

	# Tall flagpole + fluttering Greystone pennant
	var pole_h: float = 7.0 if is_gate_tower else 6.2
	var pole_mesh: CylinderMesh = CylinderMesh.new()
	pole_mesh.top_radius = 0.07
	pole_mesh.bottom_radius = 0.11
	pole_mesh.height = pole_h
	pole_mesh.radial_segments = 6
	var pole: MeshInstance3D = MeshInstance3D.new()
	pole.name = node_name + "_Flagpole"
	pole.mesh = pole_mesh
	pole.material_override = _timber_mat
	pole.position = Vector3(pos_xz.x, top_y + 0.6 + pole_h * 0.5, pos_xz.z)
	pole.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(pole)

	var pennant_pivot: Node3D = Node3D.new()
	pennant_pivot.name = node_name + "_PennantPivot"
	pennant_pivot.position = Vector3(pos_xz.x, top_y + 0.6 + pole_h - 0.95, pos_xz.z)
	add_child(pennant_pivot)

	var flag_mesh: BoxMesh = BoxMesh.new()
	flag_mesh.size = Vector3(3.2 if is_gate_tower else 2.9, 1.25 if is_gate_tower else 1.15, 0.08)
	var flag_mat: StandardMaterial3D = StandardMaterial3D.new()
	flag_mat.albedo_color = _def_primary
	flag_mat.roughness = 0.82
	var flag_mi: MeshInstance3D = MeshInstance3D.new()
	flag_mi.mesh = flag_mesh
	flag_mi.material_override = flag_mat
	flag_mi.position = Vector3(1.65 if is_gate_tower else 1.5, 0.0, 0.0)
	flag_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	pennant_pivot.add_child(flag_mi)

	var trim_mesh: BoxMesh = BoxMesh.new()
	trim_mesh.size = Vector3(3.24 if is_gate_tower else 2.92, 0.24, 0.10)
	var trim_mat: StandardMaterial3D = StandardMaterial3D.new()
	trim_mat.albedo_color = _def_secondary
	trim_mat.roughness = 0.80
	var trim_mi: MeshInstance3D = MeshInstance3D.new()
	trim_mi.mesh = trim_mesh
	trim_mi.material_override = trim_mat
	trim_mi.position = Vector3(1.65 if is_gate_tower else 1.5, 0.0, 0.0)
	trim_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	pennant_pivot.add_child(trim_mi)

	_tower_pennants.append(pennant_pivot)


func _build_merlons_multimesh(transforms: Array[Transform3D]) -> void:
	if transforms.is_empty():
		return
	var bm: BoxMesh = BoxMesh.new()
	bm.size = Vector3(1.35, 1.22, 0.62)

	var mm: MultiMesh = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = bm
	mm.instance_count = transforms.size()
	for i in range(transforms.size()):
		mm.set_instance_transform(i, transforms[i])

	var mmi: MultiMeshInstance3D = MultiMeshInstance3D.new()
	mmi.name = "CastleMerlonsMultiMesh"
	mmi.multimesh = mm
	mmi.material_override = _outer_mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)


func _build_inner_courtyard_stairs(
	node_name: String,
	center_x: float,
	stair_w: float,
	inner_z: float,
	wall_back_z: float,
	court_y: float,
	wall_top_y: float
) -> void:
	## Constructs stepped stairs from the courtyard to the wall walk.
	var stair_root: Node3D = Node3D.new()
	stair_root.name = node_name
	add_child(stair_root)

	var steps: int = 10
	var total_z: float = wall_back_z - inner_z # 7.0m
	var step_d: float = total_z / float(steps)

	for i in range(steps):
		var t_top: float = float(i + 1) / float(steps)
		var step_top_y: float = lerpf(court_y, wall_top_y, t_top)
		var h: float = maxf(0.3, step_top_y - (court_y - 0.5))
		var sz: float = inner_z + (float(i) + 0.5) * step_d
		var bm: BoxMesh = BoxMesh.new()
		bm.size = Vector3(stair_w, h, step_d + 0.08)
		var mi: MeshInstance3D = MeshInstance3D.new()
		mi.mesh = bm
		mi.material_override = _stone_dark_mat
		mi.position = Vector3(center_x, step_top_y - h * 0.5, sz)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		stair_root.add_child(mi)

	# Sloped low stone side banisters
	var dy: float = wall_top_y - court_y
	var slen: float = sqrt(total_z * total_z + dy * dy)
	var pitch: float = -atan2(dy, total_z)
	var mid_z: float = 0.5 * (inner_z + wall_back_z)
	var mid_y: float = 0.5 * (court_y + wall_top_y)
	var ban_mesh: BoxMesh = BoxMesh.new()
	ban_mesh.size = Vector3(0.45, 0.85, slen)
	for side_x in [-stair_w * 0.5 + 0.22, stair_w * 0.5 - 0.22]:
		var ban: MeshInstance3D = MeshInstance3D.new()
		ban.mesh = ban_mesh
		ban.material_override = _stone_mat
		ban.position = Vector3(center_x + float(side_x), mid_y + 0.45, mid_z)
		ban.rotation = Vector3(pitch, 0.0, 0.0)
		ban.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		stair_root.add_child(ban)


func _build_sealed_main_gate(siege: SiegeLayout, court_y: float) -> void:
	## Solid sealed dark-oak iron-bound Main Gate inside the stone gatehouse archway.
	var gate_root: Node3D = Node3D.new()
	gate_root.name = "SealedMainGate"
	gate_root.position = Vector3(siege.gate_pos.x, court_y, siege.gate_pos.y)
	add_child(gate_root)
	_gate_doors = gate_root

	var door_w: float = siege.gate_passage_half_width + 0.12
	var door_h: float = siege.wall_top_y - court_y - 0.28
	var door_d: float = 0.62

	_populate_gate_door(gate_root, -door_w * 0.5, door_w, door_h, door_d)
	_populate_gate_door(gate_root, door_w * 0.5, door_w, door_h, door_d)

	# Heavy central iron lock beam & portcullis teeth
	_add_stone_box("GateCenterLockBeam", Vector3(0.0, door_h * 0.5, 0.0), Vector3(0.32, door_h, door_d + 0.18), _iron_mat, false, gate_root)


func _populate_gate_door(parent_node: Node3D, x_offset: float, door_w: float, door_h: float, door_d: float) -> void:
	var panel_m: BoxMesh = BoxMesh.new()
	panel_m.size = Vector3(door_w, door_h, door_d)
	var panel: MeshInstance3D = MeshInstance3D.new()
	panel.mesh = panel_m
	panel.material_override = _gate_wood_mat
	panel.position = Vector3(x_offset, door_h * 0.5, 0.0)
	panel.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent_node.add_child(panel)

	# 3 Horizontal wrought-iron crossbars
	for bar_y in [0.95, 2.38, 3.82]:
		var bar_m: BoxMesh = BoxMesh.new()
		bar_m.size = Vector3(door_w + 0.04, 0.24, door_d + 0.14)
		var bar: MeshInstance3D = MeshInstance3D.new()
		bar.mesh = bar_m
		bar.material_override = _iron_mat
		bar.position = Vector3(x_offset, float(bar_y), 0.0)
		bar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent_node.add_child(bar)

	# Vertical iron reinforcement seam
	var seam_m: BoxMesh = BoxMesh.new()
	seam_m.size = Vector3(0.20, door_h - 0.1, door_d + 0.12)
	var seam: MeshInstance3D = MeshInstance3D.new()
	seam.mesh = seam_m
	seam.material_override = _iron_mat
	seam.position = Vector3(x_offset, door_h * 0.5, 0.0)
	seam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent_node.add_child(seam)


func _build_keep_capture_objective(siege: SiegeLayout, court_y: float) -> void:
	var fp: Vector2 = siege.flag_pos
	_keep_flag_base_y = court_y + 0.55

	# Stepped stone dais
	_add_stone_box("KeepDaisLower", Vector3(fp.x, court_y + 0.22, fp.y), Vector3(7.6, 0.44, 7.6), _stone_mat, false)
	_add_stone_box("KeepDaisUpper", Vector3(fp.x, court_y + 0.54, fp.y), Vector3(4.6, 0.28, 4.6), _stone_dark_mat, false)

	# Tall central flagpole
	var pole_h: float = 9.4
	var pole_m: CylinderMesh = CylinderMesh.new()
	pole_m.top_radius = 0.09
	pole_m.bottom_radius = 0.14
	pole_m.height = pole_h
	pole_m.radial_segments = 8
	var pole: MeshInstance3D = MeshInstance3D.new()
	pole.name = "KeepFlagpole"
	pole.mesh = pole_m
	pole.material_override = _timber_mat
	pole.position = Vector3(fp.x, _keep_flag_base_y + pole_h * 0.5, fp.y)
	pole.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(pole)

	# Golden finial orb at top of pole
	var orb_m: SphereMesh = SphereMesh.new()
	orb_m.radius = 0.28
	orb_m.height = 0.56
	var orb_mat: StandardMaterial3D = StandardMaterial3D.new()
	orb_mat.albedo_color = _att_secondary
	orb_mat.metallic = 0.4
	orb_mat.roughness = 0.35
	var orb: MeshInstance3D = MeshInstance3D.new()
	orb.mesh = orb_m
	orb.material_override = orb_mat
	orb.position = Vector3(fp.x, _keep_flag_base_y + pole_h + 0.15, fp.y)
	orb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(orb)

	# Animated Keep Capture Flag
	_keep_flag_pivot = Node3D.new()
	_keep_flag_pivot.name = "KeepFlagPivot"
	_keep_flag_pivot.position = Vector3(fp.x, _keep_flag_base_y + 8.2, fp.y)
	add_child(_keep_flag_pivot)

	var banner_m: BoxMesh = BoxMesh.new()
	banner_m.size = Vector3(4.2, 1.85, 0.10)
	_keep_flag_mat = StandardMaterial3D.new()
	_keep_flag_mat.albedo_color = _def_primary
	_keep_flag_mat.roughness = 0.80
	var banner_mi: MeshInstance3D = MeshInstance3D.new()
	banner_mi.mesh = banner_m
	banner_mi.material_override = _keep_flag_mat
	banner_mi.position = Vector3(2.15, 0.0, 0.0)
	banner_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_keep_flag_pivot.add_child(banner_mi)

	# Glowing Ground Capture Ring matching siege.capture_radius
	_keep_ring_mat = StandardMaterial3D.new()
	_keep_ring_mat.albedo_color = Color(0.36, 0.80, 0.50, 0.72)
	_keep_ring_mat.emission_enabled = true
	_keep_ring_mat.emission = Color(0.36, 0.80, 0.50)
	_keep_ring_mat.emission_energy_multiplier = 1.25
	_keep_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_keep_ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

	_keep_ring_mesh = MeshInstance3D.new()
	_keep_ring_mesh.name = "KeepCaptureRing"
	_keep_ring_mesh.mesh = _ring_mesh
	_keep_ring_mesh.material_override = _keep_ring_mat
	_keep_ring_mesh.position = Vector3(fp.x, court_y + 0.14, fp.y)
	_keep_ring_mesh.scale = Vector3(siege.capture_radius, 0.32, siege.capture_radius)
	_keep_ring_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_keep_ring_mesh)

	# Floating 3D Keep Capture Label
	_keep_label = Label3D.new()
	_keep_label.name = "KeepCaptureLabel"
	_keep_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_keep_label.no_depth_test = true
	_keep_label.font_size = 44
	_keep_label.outline_size = 11
	_keep_label.outline_modulate = Color(0.06, 0.05, 0.04, 0.95)
	_keep_label.modulate = Color(0.76, 0.94, 0.80)
	_keep_label.pixel_size = 0.014
	_keep_label.position = Vector3(fp.x, _keep_flag_base_y + pole_h + 1.4, fp.y)
	_keep_label.text = "%s旗帜 0%%" % siege.objective_name_zh
	_last_keep_text = _keep_label.text
	add_child(_keep_label)
	_keep_label.visible = not labels_hidden
	_keep_ring_mesh.visible = not labels_hidden


func _build_courtyard_houses(specs: Array, court_y: float) -> void:
	## Places 6 hand-painted medieval houses along the west & east courtyard perimeter
	## (safely outside inner stairs and central Keep capture circle, zero gameplay blocking).
	if _tex_house == null:
		return
	var houses_root: Node3D = Node3D.new()
	houses_root.name = "CourtyardHousesRoot"
	add_child(houses_root)

	for i in range(specs.size()):
		var s: Array = specs[i]
		var p: Vector2 = Vector2(float(s[0]), float(s[1]))
		var h: float = float(s[2])
		var flip_h: bool = bool(s[3])
		var h_node: Node3D = Node3D.new()
		h_node.name = "MedievalHouse_%d" % i
		h_node.position = Vector3(p.x, court_y, p.y)
		houses_root.add_child(h_node)

		_add_ground_shadow(h_node, Vector3(0.0, 0.05, 0.0), Vector2(h * 1.12, h * 0.72))
		var spr: Sprite3D = _create_prop_sprite(_tex_house, h, 16.0, flip_h)
		h_node.add_child(spr)


func _build_siege_camp_props(props: Dictionary, terrain: TerrainHeightField) -> void:
	## Places 3 Aurelia war tents at the southern siege camp + forward arrow barricades in front of crossbowmen.
	var camp_root: Node3D = Node3D.new()
	camp_root.name = "AureliaSiegeCampRoot"
	add_child(camp_root)

	if _tex_tent != null:
		var tent_specs: Array = props["tents"] as Array
		for i in range(tent_specs.size()):
			var ts: Array = tent_specs[i]
			var p: Vector2 = Vector2(float(ts[0]), float(ts[1]))
			var h: float = float(ts[2])
			var flip_h: bool = bool(ts[3])
			var gy: float = terrain.get_baked_height(p.x, p.y)
			var t_node: Node3D = Node3D.new()
			t_node.name = "WarTent_%d" % i
			t_node.position = Vector3(p.x, gy, p.y)
			camp_root.add_child(t_node)

			_add_ground_shadow(t_node, Vector3(0.0, 0.05, 0.0), Vector2(h * 1.35, h * 0.90))
			var spr: Sprite3D = _create_prop_sprite(_tex_tent, h, 18.0, flip_h)
			t_node.add_child(spr)

	if _tex_palisade != null:
		# Forward wooden arrow barricades shielding Team 0 crossbowmen (leaves West/East ladder lanes wide open)
		var stakes: Array = props["palisades"] as Array
		for i in range(stakes.size()):
			var sx: float = float(stakes[i][0])
			var sz: float = float(stakes[i][1])
			var gy: float = terrain.get_baked_height(sx, sz)
			var p_node: Node3D = Node3D.new()
			p_node.name = "PalisadeBarricade_%d" % i
			p_node.position = Vector3(sx, gy, sz)
			camp_root.add_child(p_node)

			_add_ground_shadow(p_node, Vector3(0.0, 0.04, 0.0), Vector2(2.6, 1.3))
			var spr: Sprite3D = _create_prop_sprite(_tex_palisade, 2.25, 18.0, (i % 2 == 1))
			p_node.add_child(spr)


func _spawn_ladder_visual(eng: SiegeEngineSim, terrain: TerrainHeightField) -> void:
	var root: Node3D = Node3D.new()
	root.name = "AssaultLadder_%d" % eng.id
	var base_gy: float = terrain.get_baked_height(eng.pos.x, eng.pos.y)
	root.position = Vector3(eng.pos.x, base_gy, eng.pos.y)
	_engines_root.add_child(root)

	_add_ground_shadow(root, Vector3(0.0, 0.05, 0.5), Vector2(2.8, 2.2))

	var ladder_pivot: Node3D = Node3D.new()
	ladder_pivot.name = "AssaultLadderPivot"
	ladder_pivot.position = Vector3(0.0, 0.14, 0.0)
	root.add_child(ladder_pivot)

	# Match the ladder body to the template wall lip.
	var dy_wall: float = maxf(3.2, _wall_top_y - base_gy)
	var dz_wall: float = eng.pos.y - terrain.siege_layout.wall_front_z
	var lean_angle: float = -atan2(dz_wall, dy_wall)
	var ladder_len: float = sqrt(dy_wall * dy_wall + dz_wall * dz_wall) + 0.45

	# Twin hand-painted oak rails (castle_wood.png) + wooden rungs + iron grappling hooks & iron braces
	_add_stone_box("RailL", Vector3(-0.92, ladder_len * 0.5, 0.0), Vector3(0.20, ladder_len, 0.24), _timber_mat, false, ladder_pivot)
	_add_stone_box("RailR", Vector3(0.92, ladder_len * 0.5, 0.0), Vector3(0.20, ladder_len, 0.24), _timber_mat, false, ladder_pivot)

	var rung_count: int = maxi(8, int(floor((ladder_len - 0.8) / 0.62)))
	for r_i in range(rung_count):
		var ry: float = 0.55 + float(r_i) * ((ladder_len - 1.0) / float(maxi(1, rung_count - 1)))
		_add_stone_box("Rung_%d" % r_i, Vector3(0.0, ry, 0.0), Vector3(1.90, 0.14, 0.16), _timber_mat, false, ladder_pivot)

	# Iron base shoes & top parapet grappling hooks
	_add_stone_box("ShoeL", Vector3(-0.92, 0.18, 0.0), Vector3(0.24, 0.36, 0.28), _iron_mat, false, ladder_pivot)
	_add_stone_box("ShoeR", Vector3(0.92, 0.18, 0.0), Vector3(0.24, 0.36, 0.28), _iron_mat, false, ladder_pivot)
	_add_stone_box("HookL", Vector3(-0.92, ladder_len - 0.12, -0.38), Vector3(0.16, 0.24, 0.76), _iron_mat, false, ladder_pivot)
	_add_stone_box("HookR", Vector3(0.92, ladder_len - 0.12, -0.38), Vector3(0.16, 0.24, 0.76), _iron_mat, false, ladder_pivot)

	var lbl: Label3D = Label3D.new()
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.no_depth_test = true
	lbl.font_size = 34
	lbl.outline_size = 9
	lbl.outline_modulate = Color(0.06, 0.05, 0.04, 0.95)
	lbl.modulate = Color(0.92, 0.88, 0.76)
	lbl.pixel_size = 0.0115
	lbl.position = Vector3(0.0, 2.8, 1.8)
	root.add_child(lbl)
	lbl.visible = not labels_hidden

	_engine_visuals[eng.id] = {
		"root": root,
		"label": lbl,
		"ladder_pivot": ladder_pivot,
		"base_gy": base_gy,
		"lean_angle": lean_angle,
		"last_text": "",
	}
