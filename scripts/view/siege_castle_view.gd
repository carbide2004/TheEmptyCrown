class_name SiegeCastleView
extends Node3D
## Playable 3D Medieval Stone Castle renderer for Calardia's Siege Assault Mode.
## Matches SiegeLayout coordinates and elevations 1:1 with hand-painted triplanar stone,
## 4 watchtowers with fluttering pennants, sloped timber assault ramps, inner stone stairs,
## destructible oak-and-iron main gate, and interactive courtyard keep capture banner.

const CASTLE_STONE_TEX_PATH: String = "res://assets/textures/castle_stone.png"
const GREYSTONE_GREEN: Color = Color(0.18, 0.35, 0.24)
const GREYSTONE_TRIM: Color = Color(0.55, 0.62, 0.64)
const AURELIA_CRIMSON: Color = Color(0.62, 0.16, 0.17)
const AURELIA_GOLD: Color = Color(0.83, 0.64, 0.22)

var _stone_mat: StandardMaterial3D
var _stone_dark_mat: StandardMaterial3D
var _timber_mat: StandardMaterial3D
var _iron_mat: StandardMaterial3D

# Animated / interactive components
var _tower_pennants: Array[Node3D] = []
var _gate_left_pivot: Node3D
var _gate_right_pivot: Node3D
var _gate_rubble_root: Node3D
var _gate_wood_mat: StandardMaterial3D
var _gate_label: Label3D
var _last_gate_text: String = ""
var _gate_shake_timer: float = 0.0
var _gate_flash_timer: float = 0.0
var _gate_collapse_t: float = 0.0

var _keep_flag_pivot: Node3D
var _keep_flag_mat: StandardMaterial3D
var _keep_ring_mesh: MeshInstance3D
var _keep_ring_mat: StandardMaterial3D
var _keep_label: Label3D
var _last_keep_text: String = ""
var _keep_flag_base_y: float = 0.0
var _keep_capture_radius: float = 12.0
var _anim_time: float = 0.0


func build_castle(siege: SiegeLayout, terrain: TerrainHeightField) -> void:
	for child in get_children():
		child.queue_free()

	_tower_pennants.clear()
	_last_gate_text = ""
	_last_keep_text = ""
	_gate_shake_timer = 0.0
	_gate_flash_timer = 0.0
	_gate_collapse_t = 0.0
	_anim_time = 0.0
	_keep_capture_radius = siege.capture_radius

	_init_materials()

	var wall_top: float = siege.wall_top_y + 0.04
	var court_y: float = siege.courtyard_y
	var base_y: float = -3.0

	var merlon_transforms: Array[Transform3D] = []

	# 1. Front Stone Curtain Wall (West & East wings flanking central gate archway [-4.6, 4.6])
	_add_stone_box("FrontWallWest", Vector3(-24.3, 0.5 * (base_y + wall_top), -18.0), Vector3(39.4, wall_top - base_y, 6.0), _stone_mat, true)
	_add_stone_box("FrontWallEast", Vector3(24.3, 0.5 * (base_y + wall_top), -18.0), Vector3(39.4, wall_top - base_y, 6.0), _stone_mat, true)

	# Gatehouse overhead stone bridge/archway (clearance 4.8m above courtyard for knights)
	var arch_bot: float = court_y + 4.8
	var arch_top: float = wall_top + 1.55
	_add_stone_box("GatehouseLintel", Vector3(0.0, 0.5 * (arch_bot + arch_top), -18.0), Vector3(10.6, arch_top - arch_bot, 6.4), _stone_mat, true)
	_add_stone_box("GatehouseArchTrim", Vector3(0.0, arch_bot + 0.22, -14.85), Vector3(9.8, 0.55, 0.55), _stone_dark_mat, false)

	# Low parapet waist curbing along front wall outer edge (leaves open openings at ramps & gatehouse)
	_add_stone_box("ParapetFrontWestOuter", Vector3(-34.0, wall_top + 0.26, -15.25), Vector3(18.6, 0.52, 0.55), _stone_dark_mat, false)
	_add_stone_box("ParapetFrontWestInner", Vector3(-13.1, wall_top + 0.26, -15.25), Vector3(7.0, 0.52, 0.55), _stone_dark_mat, false)
	_add_stone_box("ParapetFrontEastInner", Vector3(13.1, wall_top + 0.26, -15.25), Vector3(7.0, 0.52, 0.55), _stone_dark_mat, false)
	_add_stone_box("ParapetFrontEastOuter", Vector3(34.0, wall_top + 0.26, -15.25), Vector3(18.6, 0.52, 0.55), _stone_dark_mat, false)

	# Front curtain wall crenellations / merlons
	var mx: float = -41.5
	while mx <= 41.5:
		var in_gate: bool = absf(mx) < 9.4
		var in_west_ramp: bool = mx > -25.0 and mx < -16.0
		var in_east_ramp: bool = mx > 16.0 and mx < 25.0
		if not in_gate and not in_west_ramp and not in_east_ramp:
			merlon_transforms.append(Transform3D(Basis.IDENTITY, Vector3(mx, wall_top + 0.72, -15.30)))
		mx += 2.6

	# Gatehouse bridge top merlons
	for gx in [-3.4, -1.1, 1.1, 3.4]:
		merlon_transforms.append(Transform3D(Basis.IDENTITY, Vector3(float(gx), arch_top + 0.58, -15.10)))

	# 2. Side & Rear Stone Curtain Walls enclosing courtyard
	_add_stone_box("WestCurtainWall", Vector3(-44.0, 0.5 * (base_y + wall_top), -34.0), Vector3(4.0, wall_top - base_y, 32.0), _stone_mat, true)
	_add_stone_box("EastCurtainWall", Vector3(44.0, 0.5 * (base_y + wall_top), -34.0), Vector3(4.0, wall_top - base_y, 32.0), _stone_mat, true)
	_add_stone_box("RearCurtainWall", Vector3(0.0, 0.5 * (base_y + wall_top), -48.0), Vector3(92.0, wall_top - base_y, 4.0), _stone_mat, true)

	# Side & rear wall crenellations
	var mz: float = -46.5
	while mz <= -22.5:
		merlon_transforms.append(Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(-45.65, wall_top + 0.65, mz)))
		merlon_transforms.append(Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(45.65, wall_top + 0.65, mz)))
		mz += 3.0

	var rmx: float = -41.5
	while rmx <= 41.5:
		merlon_transforms.append(Transform3D(Basis.IDENTITY, Vector3(rmx, wall_top + 0.65, -49.65)))
		rmx += 3.0

	# Courtyard stone paving & Main Gate stone causeway
	_add_stone_box("CourtyardPaving", Vector3(0.0, court_y - 0.17, -33.5), Vector3(84.4, 0.40, 25.4), _stone_dark_mat, false)
	_add_stone_box("GateCauseway", Vector3(0.0, court_y - 0.16, -17.5), Vector3(9.8, 0.40, 7.6), _stone_dark_mat, false)

	# 3. Four Towering Watchtowers (2 flanking Main Gate at x=±7.2, 2 front corners at x=±44.0)
	var tower_top: float = wall_top + 3.8
	_build_watchtower("GateTowerWest", Vector3(-7.2, 0.0, -17.6), Vector2(4.8, 7.0), base_y, tower_top, merlon_transforms)
	_build_watchtower("GateTowerEast", Vector3(7.2, 0.0, -17.6), Vector2(4.8, 7.0), base_y, tower_top, merlon_transforms)
	_build_watchtower("CornerTowerWest", Vector3(-44.0, 0.0, -18.0), Vector2(6.4, 6.8), base_y, tower_top, merlon_transforms)
	_build_watchtower("CornerTowerEast", Vector3(44.0, 0.0, -18.0), Vector2(6.4, 6.8), base_y, tower_top, merlon_transforms)

	# Commit all merlons in 1 single MultiMesh draw call
	_build_merlons_multimesh(merlon_transforms)

	# 4. West & East Sloped Wooden Siege Assault Ramps (z = -2.0 .. -15.0)
	_build_outer_siege_ramp("WestAssaultRamp", siege.west_ramp_center_x, siege.ramp_outer_z, siege.wall_front_z, wall_top, terrain)
	_build_outer_siege_ramp("EastAssaultRamp", siege.east_ramp_center_x, siege.ramp_outer_z, siege.wall_front_z, wall_top, terrain)

	# 5. West & East Inner Courtyard Stone Stairs (z = -28.0 .. -21.0)
	_build_inner_courtyard_stairs("WestInnerStairs", siege.west_ramp_center_x, siege.ramp_inner_z, siege.wall_back_z, court_y, wall_top)
	_build_inner_courtyard_stairs("EastInnerStairs", siege.east_ramp_center_x, siege.ramp_inner_z, siege.wall_back_z, court_y, wall_top)

	# 6. Destructible Oak-and-Iron Main Gate (x in [-4.5, 4.5], z = -15.5)
	_build_main_gate(siege, court_y, arch_top)

	# 7. Courtyard Keep Capture Banner & Glowing Capture Zone (siege.flag_pos)
	_build_keep_capture_objective(siege, court_y)


func trigger_gate_hit_vfx() -> void:
	_gate_shake_timer = 0.26
	_gate_flash_timer = 0.16


func sync_from_layout(siege: SiegeLayout, delta: float) -> void:
	if siege == null:
		return
	_anim_time += delta

	# 1. Fluttering Watchtower Pennants
	for i in range(_tower_pennants.size()):
		var p: Node3D = _tower_pennants[i]
		if is_instance_valid(p):
			p.rotation.y = sin(_anim_time * 3.1 + float(i) * 1.45) * 0.22
			p.rotation.z = cos(_anim_time * 2.4 + float(i) * 0.9) * 0.06

	# 2. Destructible Main Gate animation & 3D HP Label
	if _gate_shake_timer > 0.0:
		_gate_shake_timer = maxf(0.0, _gate_shake_timer - delta)
	if _gate_flash_timer > 0.0:
		_gate_flash_timer = maxf(0.0, _gate_flash_timer - delta)
		if _gate_wood_mat != null:
			var f_t: float = clampf(_gate_flash_timer / 0.16, 0.0, 1.0)
			_gate_wood_mat.albedo_color = Color(0.32, 0.22, 0.13).lerp(Color(0.95, 0.70, 0.36), f_t)
	elif _gate_wood_mat != null:
		_gate_wood_mat.albedo_color = Color(0.32, 0.22, 0.13)

	if siege.gate_breached:
		_gate_collapse_t = minf(1.0, _gate_collapse_t + delta * 2.4)
		var ease_c: float = 1.0 - pow(1.0 - _gate_collapse_t, 3.0)
		if _gate_left_pivot != null:
			# Swing & collapse shattered left door inward/flat so passage is wide open
			_gate_left_pivot.rotation = Vector3(-PI * 0.48 * ease_c, -1.15 * ease_c, 0.0)
			_gate_left_pivot.position.y = lerpf(siege.courtyard_y, siege.courtyard_y - 0.18, ease_c)
		if _gate_right_pivot != null:
			_gate_right_pivot.rotation = Vector3(-PI * 0.48 * ease_c, 1.15 * ease_c, 0.0)
			_gate_right_pivot.position.y = lerpf(siege.courtyard_y, siege.courtyard_y - 0.18, ease_c)
		if _gate_rubble_root != null:
			_gate_rubble_root.visible = true

		var broken_txt: String = "💥 城门已破"
		if broken_txt != _last_gate_text and _gate_label != null:
			_last_gate_text = broken_txt
			_gate_label.text = broken_txt
			_gate_label.modulate = Color(1.0, 0.62, 0.30)
	else:
		var shake_z: float = sin(_anim_time * 58.0) * 0.14 * (_gate_shake_timer / 0.26) if _gate_shake_timer > 0.0 else 0.0
		if _gate_left_pivot != null:
			_gate_left_pivot.rotation = Vector3(shake_z, 0.0, 0.0)
		if _gate_right_pivot != null:
			_gate_right_pivot.rotation = Vector3(-shake_z, 0.0, 0.0)

		var hp_int: int = int(ceil(siege.gate_hp))
		var max_int: int = int(round(siege.gate_max_hp))
		var g_txt: String = "🚪 城门 %d/%d" % [hp_int, max_int]
		if g_txt != _last_gate_text and _gate_label != null:
			_last_gate_text = g_txt
			_gate_label.text = g_txt
			var ratio: float = siege.get_gate_hp_ratio()
			if ratio > 0.5:
				_gate_label.modulate = Color(0.96, 0.90, 0.72)
			elif ratio > 0.25:
				_gate_label.modulate = Color(1.0, 0.72, 0.30)
			else:
				_gate_label.modulate = Color(1.0, 0.42, 0.32)

	# 3. Courtyard Keep Capture Banner & Pulsing Circle
	var prog: float = clampf(siege.capture_progress, 0.0, 1.0)
	if _keep_flag_pivot != null:
		# Lower Greystone flag down to halfway at 50%, then hoist Aurelia banner to top at 100%
		var hoist_factor: float = absf(prog * 2.0 - 1.0)
		_keep_flag_pivot.position.y = _keep_flag_base_y + lerpf(3.4, 8.2, hoist_factor)
		_keep_flag_pivot.rotation.y = sin(_anim_time * 3.4) * 0.24
	if _keep_flag_mat != null:
		var flag_c: Color = GREYSTONE_GREEN.lerp(AURELIA_GOLD, clampf(prog * 2.0, 0.0, 1.0)) if prog < 0.5 else AURELIA_GOLD.lerp(AURELIA_CRIMSON, clampf((prog - 0.5) * 2.0, 0.0, 1.0))
		_keep_flag_mat.albedo_color = flag_c

	var pulse: float = 0.5 + 0.5 * sin(_anim_time * 4.2)
	if _keep_ring_mat != null:
		var ring_col: Color = GREYSTONE_GREEN.lerp(Color(0.36, 0.80, 0.50), 0.45)
		if siege.capture_contested:
			ring_col = Color(1.0, 0.70, 0.22)
		elif prog > 0.02:
			ring_col = Color(0.36, 0.80, 0.50).lerp(Color(0.98, 0.32, 0.24), prog)
		_keep_ring_mat.albedo_color = Color(ring_col.r, ring_col.g, ring_col.b, 0.52 + pulse * 0.34)
		_keep_ring_mat.emission = ring_col
		_keep_ring_mat.emission_energy_multiplier = 1.0 + pulse * 0.75
	if _keep_ring_mesh != null:
		var r_pulse: float = _keep_capture_radius * (1.0 + pulse * 0.015)
		_keep_ring_mesh.scale = Vector3(r_pulse, 0.32, r_pulse)

	var pct: int = int(round(prog * 100.0))
	var keep_txt: String = "⚔ 主堡争夺中 %d%%" % pct if siege.capture_contested else ("👑 主堡已占领!" if pct >= 100 else "🚩 主堡旗帜 %d%%" % pct)
	if keep_txt != _last_keep_text and _keep_label != null:
		_last_keep_text = keep_txt
		_keep_label.text = keep_txt
		if siege.capture_contested:
			_keep_label.modulate = Color(1.0, 0.80, 0.34)
		elif prog >= 0.5:
			_keep_label.modulate = Color(1.0, 0.76, 0.42)
		else:
			_keep_label.modulate = Color(0.76, 0.94, 0.80)


func _init_materials() -> void:
	var stone_tex: Texture2D = _load_texture_safe(CASTLE_STONE_TEX_PATH)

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
	_timber_mat.albedo_color = Color(0.31, 0.22, 0.14)
	_timber_mat.roughness = 0.92
	_timber_mat.metallic = 0.0

	_iron_mat = StandardMaterial3D.new()
	_iron_mat.albedo_color = Color(0.20, 0.21, 0.23)
	_iron_mat.roughness = 0.54
	_iron_mat.metallic = 0.55


func _load_texture_safe(res_path: String) -> Texture2D:
	var tex: Texture2D = null
	if ResourceLoader.exists(res_path):
		tex = ResourceLoader.load(res_path) as Texture2D
	if tex == null:
		var abs_path: String = ProjectSettings.globalize_path(res_path)
		if FileAccess.file_exists(abs_path):
			var img: Image = Image.new()
			if img.load(abs_path) == OK:
				if not img.has_mipmaps():
					img.generate_mipmaps()
				tex = ImageTexture.create_from_image(img)
	return tex


func _add_stone_box(node_name: String, center: Vector3, size: Vector3, mat: StandardMaterial3D, cast_sh: bool) -> MeshInstance3D:
	var bm: BoxMesh = BoxMesh.new()
	bm.size = size
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = bm
	mi.material_override = mat
	mi.position = center
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_sh else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return mi


func _build_watchtower(
	node_name: String,
	pos_xz: Vector3,
	footprint: Vector2,
	base_y: float,
	top_y: float,
	merlon_transforms: Array[Transform3D]
) -> void:
	# Main stone shaft
	_add_stone_box(node_name, Vector3(pos_xz.x, 0.5 * (base_y + top_y), pos_xz.z), Vector3(footprint.x, top_y - base_y, footprint.y), _stone_mat, true)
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

	# Tall flagpole + fluttering Greystone forest-green pennant
	var pole_h: float = 6.2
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
	pennant_pivot.position = Vector3(pos_xz.x, top_y + 0.6 + pole_h - 0.85, pos_xz.z)
	add_child(pennant_pivot)

	var flag_mesh: BoxMesh = BoxMesh.new()
	flag_mesh.size = Vector3(2.9, 1.15, 0.08)
	var flag_mat: StandardMaterial3D = StandardMaterial3D.new()
	flag_mat.albedo_color = GREYSTONE_GREEN
	flag_mat.roughness = 0.85
	var flag_mi: MeshInstance3D = MeshInstance3D.new()
	flag_mi.mesh = flag_mesh
	flag_mi.material_override = flag_mat
	flag_mi.position = Vector3(1.5, 0.0, 0.0)
	flag_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	pennant_pivot.add_child(flag_mi)

	var trim_mesh: BoxMesh = BoxMesh.new()
	trim_mesh.size = Vector3(2.92, 0.22, 0.10)
	var trim_mat: StandardMaterial3D = StandardMaterial3D.new()
	trim_mat.albedo_color = GREYSTONE_TRIM
	trim_mat.roughness = 0.85
	var trim_mi: MeshInstance3D = MeshInstance3D.new()
	trim_mi.mesh = trim_mesh
	trim_mi.material_override = trim_mat
	trim_mi.position = Vector3(1.5, 0.0, 0.0)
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
	mmi.material_override = _stone_mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)


func _build_outer_siege_ramp(
	node_name: String,
	center_x: float,
	outer_z: float,
	inner_z: float,
	wall_top_y: float,
	terrain: TerrainHeightField
) -> void:
	## Constructs a sturdy sloped dark-timber assault ramp matching SiegeLayout's exact outer ramp slope.
	var ramp_root: Node3D = Node3D.new()
	ramp_root.name = node_name
	add_child(ramp_root)

	var ramp_w: float = 8.0
	var y_outer: float = terrain.get_height(center_x, outer_z + 0.15)
	var y_inner: float = wall_top_y
	var dz: float = outer_z - inner_z # 13.0m
	var dy: float = y_inner - y_outer
	var slope_len: float = sqrt(dz * dz + dy * dy)
	var pitch: float = atan2(dy, dz) # Positive pitch lifts the -Z end upward to wall_top_y

	var mid_z: float = 0.5 * (outer_z + inner_z)
	var mid_y: float = 0.5 * (y_outer + y_inner)

	# Main timber plank deck (top surface sits ~0.04m above exact linear slope)
	var deck_mesh: BoxMesh = BoxMesh.new()
	deck_mesh.size = Vector3(ramp_w, 0.36, slope_len + 0.3)
	var deck: MeshInstance3D = MeshInstance3D.new()
	deck.mesh = deck_mesh
	deck.material_override = _timber_mat
	deck.position = Vector3(center_x, mid_y - 0.14, mid_z)
	deck.rotation = Vector3(pitch, 0.0, 0.0)
	deck.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ramp_root.add_child(deck)

	# Side wooden railings / siege shields along left & right ramp edges
	var rail_mesh: BoxMesh = BoxMesh.new()
	rail_mesh.size = Vector3(0.32, 0.95, slope_len + 0.2)
	for side_x in [-ramp_w * 0.5 + 0.16, ramp_w * 0.5 - 0.16]:
		var rail: MeshInstance3D = MeshInstance3D.new()
		rail.mesh = rail_mesh
		rail.material_override = _timber_mat
		rail.position = Vector3(center_x + float(side_x), mid_y + 0.42, mid_z)
		rail.rotation = Vector3(pitch, 0.0, 0.0)
		rail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		ramp_root.add_child(rail)

	# Horizontal timber traction cleats along the sloped ramp deck
	var cleat_mesh: BoxMesh = BoxMesh.new()
	cleat_mesh.size = Vector3(ramp_w - 0.65, 0.10, 0.24)
	for step_i in range(1, 10):
		var t: float = float(step_i) / 10.0
		var cz: float = lerpf(outer_z, inner_z, t)
		var cy: float = lerpf(y_outer, y_inner, t)
		var cleat: MeshInstance3D = MeshInstance3D.new()
		cleat.mesh = cleat_mesh
		cleat.material_override = _iron_mat
		cleat.position = Vector3(center_x, cy + 0.05, cz)
		cleat.rotation = Vector3(pitch, 0.0, 0.0)
		cleat.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		ramp_root.add_child(cleat)

	# Heavy vertical timber trestle supports underneath ramp
	for post_t in [0.35, 0.68, 0.92]:
		var pz: float = lerpf(outer_z, inner_z, float(post_t))
		var top_p: float = lerpf(y_outer, y_inner, float(post_t)) - 0.2
		var post_h: float = maxf(1.5, top_p - (y_outer - 2.5))
		var post_mesh: BoxMesh = BoxMesh.new()
		post_mesh.size = Vector3(0.45, post_h, 0.45)
		for side_x in [-ramp_w * 0.44, ramp_w * 0.44]:
			var post: MeshInstance3D = MeshInstance3D.new()
			post.mesh = post_mesh
			post.material_override = _timber_mat
			post.position = Vector3(center_x + float(side_x), top_p - post_h * 0.5, pz)
			post.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			ramp_root.add_child(post)


func _build_inner_courtyard_stairs(
	node_name: String,
	center_x: float,
	inner_z: float,
	wall_back_z: float,
	court_y: float,
	wall_top_y: float
) -> void:
	## Constructs stepped stone stairs inside the courtyard ascending from z=-28 to z=-21.
	var stair_root: Node3D = Node3D.new()
	stair_root.name = node_name
	add_child(stair_root)

	var stair_w: float = 8.0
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


func _build_main_gate(siege: SiegeLayout, court_y: float, arch_top: float) -> void:
	_gate_wood_mat = StandardMaterial3D.new()
	_gate_wood_mat.albedo_color = Color(0.32, 0.22, 0.13)
	_gate_wood_mat.roughness = 0.90

	var door_w: float = 4.50
	var door_h: float = 4.78
	var door_d: float = 0.55

	# Left hinged oak-and-iron gate leaf (pivot at x = -4.52)
	_gate_left_pivot = Node3D.new()
	_gate_left_pivot.name = "MainGateLeftPivot"
	_gate_left_pivot.position = Vector3(-4.52, court_y, siege.gate_z)
	add_child(_gate_left_pivot)
	_populate_gate_door(_gate_left_pivot, door_w * 0.5, door_w, door_h, door_d)

	# Right hinged oak-and-iron gate leaf (pivot at x = +4.52)
	_gate_right_pivot = Node3D.new()
	_gate_right_pivot.name = "MainGateRightPivot"
	_gate_right_pivot.position = Vector3(4.52, court_y, siege.gate_z)
	add_child(_gate_right_pivot)
	_populate_gate_door(_gate_right_pivot, -door_w * 0.5, door_w, door_h, door_d)

	# Shattered rubble piles revealed along jambs when gate breaches
	_gate_rubble_root = Node3D.new()
	_gate_rubble_root.name = "MainGateRubble"
	_gate_rubble_root.visible = false
	add_child(_gate_rubble_root)
	var plank_offsets: Array[Vector3] = [
		Vector3(-3.8, court_y + 0.14, siege.gate_z - 1.2),
		Vector3(-3.2, court_y + 0.10, siege.gate_z + 0.7),
		Vector3(3.6, court_y + 0.14, siege.gate_z - 1.4),
		Vector3(3.1, court_y + 0.10, siege.gate_z + 0.5),
	]
	for idx in range(plank_offsets.size()):
		var pm: BoxMesh = BoxMesh.new()
		pm.size = Vector3(1.6, 0.16, 0.55)
		var pmi: MeshInstance3D = MeshInstance3D.new()
		pmi.mesh = pm
		pmi.material_override = _timber_mat
		pmi.position = plank_offsets[idx]
		pmi.rotation = Vector3(0.08, 0.45 * float(idx + 1), 0.12)
		pmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_gate_rubble_root.add_child(pmi)

	# Floating 3D Gate HP Label above gatehouse archway
	_gate_label = Label3D.new()
	_gate_label.name = "GateHPLabel"
	_gate_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_gate_label.no_depth_test = true
	_gate_label.font_size = 42
	_gate_label.outline_size = 11
	_gate_label.outline_modulate = Color(0.06, 0.05, 0.04, 0.95)
	_gate_label.modulate = Color(0.96, 0.90, 0.72)
	_gate_label.pixel_size = 0.013
	_gate_label.position = Vector3(0.0, arch_top + 2.25, siege.gate_z + 0.4)
	_gate_label.text = "🚪 城门 %d/%d" % [int(round(siege.gate_hp)), int(round(siege.gate_max_hp))]
	_last_gate_text = _gate_label.text
	add_child(_gate_label)


func _populate_gate_door(pivot: Node3D, x_offset: float, door_w: float, door_h: float, door_d: float) -> void:
	var panel_m: BoxMesh = BoxMesh.new()
	panel_m.size = Vector3(door_w, door_h, door_d)
	var panel: MeshInstance3D = MeshInstance3D.new()
	panel.mesh = panel_m
	panel.material_override = _gate_wood_mat
	panel.position = Vector3(x_offset, door_h * 0.5, 0.0)
	panel.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	pivot.add_child(panel)

	# 3 Horizontal wrought-iron crossbars
	for bar_y in [0.95, 2.35, 3.80]:
		var bar_m: BoxMesh = BoxMesh.new()
		bar_m.size = Vector3(door_w + 0.04, 0.24, door_d + 0.14)
		var bar: MeshInstance3D = MeshInstance3D.new()
		bar.mesh = bar_m
		bar.material_override = _iron_mat
		bar.position = Vector3(x_offset, float(bar_y), 0.0)
		bar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		pivot.add_child(bar)

	# Vertical iron reinforcement seam
	var seam_m: BoxMesh = BoxMesh.new()
	seam_m.size = Vector3(0.20, door_h - 0.1, door_d + 0.12)
	var seam: MeshInstance3D = MeshInstance3D.new()
	seam.mesh = seam_m
	seam.material_override = _iron_mat
	seam.position = Vector3(x_offset, door_h * 0.5, 0.0)
	seam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	pivot.add_child(seam)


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
	orb_mat.albedo_color = AURELIA_GOLD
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
	_keep_flag_mat.albedo_color = GREYSTONE_GREEN
	_keep_flag_mat.roughness = 0.80
	var banner_mi: MeshInstance3D = MeshInstance3D.new()
	banner_mi.mesh = banner_m
	banner_mi.material_override = _keep_flag_mat
	banner_mi.position = Vector3(2.15, 0.0, 0.0)
	banner_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_keep_flag_pivot.add_child(banner_mi)

	# Glowing Ground Capture Ring matching siege.capture_radius
	var ring_t: TorusMesh = TorusMesh.new()
	ring_t.inner_radius = 0.94
	ring_t.outer_radius = 1.0
	ring_t.rings = 36
	ring_t.ring_segments = 6

	_keep_ring_mat = StandardMaterial3D.new()
	_keep_ring_mat.albedo_color = Color(0.36, 0.80, 0.50, 0.72)
	_keep_ring_mat.emission_enabled = true
	_keep_ring_mat.emission = Color(0.36, 0.80, 0.50)
	_keep_ring_mat.emission_energy_multiplier = 1.25
	_keep_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_keep_ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

	_keep_ring_mesh = MeshInstance3D.new()
	_keep_ring_mesh.name = "KeepCaptureRing"
	_keep_ring_mesh.mesh = ring_t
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
	_keep_label.text = "🚩 主堡旗帜 0%"
	_last_keep_text = _keep_label.text
	add_child(_keep_label)
