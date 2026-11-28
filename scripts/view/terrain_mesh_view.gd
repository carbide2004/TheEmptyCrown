class_name TerrainMeshView
extends Node3D
## Builds the 3D sloped medieval terrain mesh from TerrainHeightField,
## optional shimmering valley river water mesh, and high-FPS batched
## hand-painted 2.5D props (trees, boulders, grass tufts, palisades) via MultiMeshInstance3D.

const SUBDIVISIONS: int = 112

const TEX_GRASS_PATH: String = "res://assets/textures/terrain_grass.png"
const TEX_MUD_PATH: String = "res://assets/textures/terrain_mud.png"
const TEX_ROCK_PATH: String = "res://assets/textures/terrain_rock.png"

const PROP_PINE_PATH: String = "res://assets/sprites/props/pine_tree.png"
const PROP_OAK_PATH: String = "res://assets/sprites/props/oak_tree.png"
const PROP_ROCK_PATH: String = "res://assets/sprites/props/rock_boulder.png"
const PROP_PALISADE_PATH: String = "res://assets/sprites/props/palisade_stake.png"
const PROP_GRASS_PATH: String = "res://assets/sprites/props/grass_tuft.png"

var terrain_mesh_instance: MeshInstance3D
var river_mesh_instance: MeshInstance3D
var props_root: Node3D

var _tex_cache: Dictionary = {} # res_path -> Texture2D
var _shadow_tex: ImageTexture = null


func build_from_heightfield(terrain: TerrainHeightField) -> void:
	# Clean previous children if rebuilding on restart / scene regeneration
	for child in get_children():
		child.queue_free()

	var params: BattleSceneParams = terrain.params
	if params == null:
		params = BattleSceneParams.create_field_default(terrain.terrain_seed)

	terrain_mesh_instance = MeshInstance3D.new()
	terrain_mesh_instance.name = "TerrainMesh"
	terrain_mesh_instance.mesh = _generate_terrain_mesh(terrain)
	terrain_mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var mat: ShaderMaterial = ShaderMaterial.new()
	var shader: Shader = load("res://assets/shaders/terrain.gdshader") as Shader
	if shader != null:
		mat.shader = shader
		mat.set_shader_parameter("arena_half_size", TerrainHeightField.HALF_SIZE)
		mat.set_shader_parameter("noise_tex", _build_terrain_noise_texture(terrain.terrain_seed))
		mat.set_shader_parameter("biome_id", _biome_to_id(params.biome))
		mat.set_shader_parameter("has_river", 1.0 if params.has_river else 0.0)
		mat.set_shader_parameter("water_level", terrain.get_water_level())

		var grass_t: Texture2D = _load_texture_safe(TEX_GRASS_PATH, true)
		var mud_t: Texture2D = _load_texture_safe(TEX_MUD_PATH, true)
		var rock_t: Texture2D = _load_texture_safe(TEX_ROCK_PATH, true)
		if grass_t != null:
			mat.set_shader_parameter("grass_tex", grass_t)
		if mud_t != null:
			mat.set_shader_parameter("mud_tex", mud_t)
		if rock_t != null:
			mat.set_shader_parameter("rock_tex", rock_t)
		terrain_mesh_instance.material_override = mat
	else:
		var fallback: StandardMaterial3D = StandardMaterial3D.new()
		fallback.albedo_color = Color(0.36, 0.42, 0.25)
		fallback.roughness = 0.92
		terrain_mesh_instance.material_override = fallback

	add_child(terrain_mesh_instance)

	# Optional shimmering medieval valley river water mesh
	if params.has_river:
		river_mesh_instance = _build_river_water_mesh(terrain, params.biome)
		add_child(river_mesh_instance)
	else:
		river_mesh_instance = null

	props_root = Node3D.new()
	props_root.name = "BattlefieldProps"
	add_child(props_root)
	_scatter_batched_props(terrain, params)


func _biome_to_id(biome: String) -> int:
	match biome:
		"highland":
			return 1
		"snow":
			return 2
		"steppe":
			return 3
		"desert":
			return 4
		_:
			return 0


func _load_texture_safe(res_path: String, generate_mips: bool = true) -> Texture2D:
	if _tex_cache.has(res_path):
		return _tex_cache[res_path] as Texture2D

	var tex: Texture2D = null
	if ResourceLoader.exists(res_path):
		tex = ResourceLoader.load(res_path) as Texture2D
	if tex == null:
		var abs_path: String = ProjectSettings.globalize_path(res_path)
		if FileAccess.file_exists(abs_path):
			var img: Image = Image.new()
			if img.load(abs_path) == OK:
				if generate_mips and not img.has_mipmaps():
					img.generate_mipmaps()
				tex = ImageTexture.create_from_image(img)

	if tex != null:
		_tex_cache[res_path] = tex
	return tex


func _generate_terrain_mesh(terrain: TerrainHeightField) -> ArrayMesh:
	var verts_per_side: int = SUBDIVISIONS + 1
	var half: float = TerrainHeightField.HALF_SIZE
	var step_size: float = TerrainHeightField.SIZE / float(SUBDIVISIONS)

	var positions: PackedVector3Array = PackedVector3Array()
	var normals: PackedVector3Array = PackedVector3Array()
	var uvs: PackedVector2Array = PackedVector2Array()
	var indices: PackedInt32Array = PackedInt32Array()

	positions.resize(verts_per_side * verts_per_side)
	normals.resize(verts_per_side * verts_per_side)
	uvs.resize(verts_per_side * verts_per_side)

	var idx: int = 0
	for gz in range(verts_per_side):
		var z: float = -half + float(gz) * step_size
		var v: float = float(gz) / float(SUBDIVISIONS)
		for gx in range(verts_per_side):
			var x: float = -half + float(gx) * step_size
			var u: float = float(gx) / float(SUBDIVISIONS)
			var y: float = terrain.get_height(x, z)
			positions[idx] = Vector3(x, y, z)
			normals[idx] = terrain.get_normal(x, z)
			uvs[idx] = Vector2(u, v)
			idx += 1

	indices.resize(SUBDIVISIONS * SUBDIVISIONS * 6)
	var tri_idx: int = 0
	for gz in range(SUBDIVISIONS):
		for gx in range(SUBDIVISIONS):
			var i0: int = gz * verts_per_side + gx
			var i1: int = i0 + 1
			var i2: int = i0 + verts_per_side
			var i3: int = i2 + 1
			indices[tri_idx] = i0
			indices[tri_idx + 1] = i1
			indices[tri_idx + 2] = i2
			indices[tri_idx + 3] = i1
			indices[tri_idx + 4] = i3
			indices[tri_idx + 5] = i2
			tri_idx += 6

	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = positions
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices

	var mesh: ArrayMesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func _build_river_water_mesh(terrain: TerrainHeightField, biome: String) -> MeshInstance3D:
	## Builds a sinuous horizontal ribbon following terrain.river_center_z(x) at water_level.
	var segs_x: int = 64
	var segs_z: int = 4
	var half_x: float = TerrainHeightField.HALF_SIZE
	var ribbon_half_w: float = 11.5
	var water_y: float = terrain.get_water_level()

	var verts_x: int = segs_x + 1
	var verts_z: int = segs_z + 1
	var positions: PackedVector3Array = PackedVector3Array()
	var normals: PackedVector3Array = PackedVector3Array()
	var uvs: PackedVector2Array = PackedVector2Array()
	var indices: PackedInt32Array = PackedInt32Array()

	positions.resize(verts_x * verts_z)
	normals.resize(verts_x * verts_z)
	uvs.resize(verts_x * verts_z)

	var idx: int = 0
	for iz in range(verts_z):
		var v: float = float(iz) / float(segs_z)
		var local_z: float = lerpf(-ribbon_half_w, ribbon_half_w, v)
		for ix in range(verts_x):
			var u: float = float(ix) / float(segs_x)
			var wx: float = lerpf(-half_x, half_x, u)
			var wz: float = terrain.river_center_z(wx) + local_z
			positions[idx] = Vector3(wx, water_y, wz)
			normals[idx] = Vector3.UP
			uvs[idx] = Vector2(u * 12.0, v)
			idx += 1

	indices.resize(segs_x * segs_z * 6)
	var tri: int = 0
	for iz in range(segs_z):
		for ix in range(segs_x):
			var i0: int = iz * verts_x + ix
			var i1: int = i0 + 1
			var i2: int = i0 + verts_x
			var i3: int = i2 + 1
			indices[tri] = i0
			indices[tri + 1] = i1
			indices[tri + 2] = i2
			indices[tri + 3] = i1
			indices[tri + 4] = i3
			indices[tri + 5] = i2
			tri += 6

	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = positions
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices

	var arr_mesh: ArrayMesh = ArrayMesh.new()
	arr_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)

	var water_shader: Shader = Shader.new()
	water_shader.code = """
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, diffuse_burley;

uniform vec3 shallow_col : source_color = vec3(0.32, 0.45, 0.49);
uniform vec3 deep_col : source_color = vec3(0.16, 0.27, 0.34);
uniform float base_alpha = 0.72;

void fragment() {
	float edge_t = abs(UV.y - 0.5) * 2.0;
	vec3 col = mix(deep_col, shallow_col, smoothstep(0.12, 0.78, edge_t));
	ALBEDO = col;
	ROUGHNESS = 0.22;
	SPECULAR = 0.48;
	ALPHA = base_alpha * (1.0 - smoothstep(0.80, 1.0, edge_t));
}
"""
	var wmat: ShaderMaterial = ShaderMaterial.new()
	wmat.shader = water_shader
	match biome:
		"snow":
			wmat.set_shader_parameter("shallow_col", Color(0.42, 0.54, 0.62))
			wmat.set_shader_parameter("deep_col", Color(0.18, 0.30, 0.42))
		"steppe":
			wmat.set_shader_parameter("shallow_col", Color(0.42, 0.45, 0.38))
			wmat.set_shader_parameter("deep_col", Color(0.22, 0.30, 0.30))
		"desert":
			wmat.set_shader_parameter("shallow_col", Color(0.28, 0.56, 0.54))
			wmat.set_shader_parameter("deep_col", Color(0.14, 0.34, 0.38))
		"highland":
			wmat.set_shader_parameter("shallow_col", Color(0.26, 0.40, 0.44))
			wmat.set_shader_parameter("deep_col", Color(0.13, 0.23, 0.30))
		_:
			wmat.set_shader_parameter("shallow_col", Color(0.32, 0.45, 0.49))
			wmat.set_shader_parameter("deep_col", Color(0.16, 0.27, 0.34))

	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.name = "RiverWaterMesh"
	mi.mesh = arr_mesh
	mi.material_override = wmat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


func _scatter_batched_props(terrain: TerrainHeightField, params: BattleSceneParams) -> void:
	## Deterministically scatters hand-painted 2.5D billboard props into 6 MultiMesh draw calls
	## (Pine trees, Oak trees, Boulders, Grass tufts, Palisades, + 1 shared Ground Shadow MultiMesh).
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = params.seed * 37 + 13

	var is_siege: bool = terrain.siege_layout != null
	var biome: String = params.biome
	var density: float = clampf(params.forest_density, 0.0, 1.0)
	var half: float = TerrainHeightField.HALF_SIZE - 3.5

	var pine_transforms: Array[Transform3D] = []
	var oak_transforms: Array[Transform3D] = []
	var boulder_transforms: Array[Transform3D] = []
	var grass_transforms: Array[Transform3D] = []
	var palisade_transforms: Array[Transform3D] = []
	var shadow_transforms: Array[Transform3D] = []

	var pine_ratio: float = 0.45
	var steppe_tree_mult: float = 1.0
	if biome == "snow":
		pine_ratio = 0.88
	elif biome == "highland":
		pine_ratio = 0.78
	elif biome == "steppe":
		pine_ratio = 0.10
		steppe_tree_mult = 0.36
	elif biome == "desert":
		pine_ratio = 0.05
		steppe_tree_mult = 0.16

	# 1. Outer Scenic Horizon Trees (pushed onto outer basin rim >= 65.5m so playable tactical woods match forest_zones 1:1)
	var outer_tree_attempts: int = int(round((115.0 + density * 120.0) * steppe_tree_mult))
	for _i in range(outer_tree_attempts):
		var x: float = rng.randf_range(-half, half)
		var z: float = rng.randf_range(-half, half)
		var dist_edge: float = maxf(absf(x), absf(z))
		if dist_edge < 65.5:
			continue
		if _is_blocked_for_tree(terrain, params, x, z, is_siege):
			continue
		_append_tree_instance(terrain, rng, x, z, pine_ratio, pine_transforms, oak_transforms, shadow_transforms)

	# 2. Interior Hillside Copses (1:1 synced to TerrainHeightField.forest_zones simulation source of truth!)
	for zone in terrain.get_forest_zones():
		var zc: Vector2 = zone["center"] as Vector2
		var zr: float = float(zone["radius"])
		var zdens: float = float(zone.get("density", 1.0))
		var trees_in_copse: int = maxi(5, int(round(5.0 + zr * 1.15 * zdens)))
		# Place a core canopy tree near center so every simulation forest zone is unmistakably readable
		_append_tree_instance(terrain, rng, clampf(zc.x, -half, half), clampf(zc.y, -half, half), pine_ratio, pine_transforms, oak_transforms, shadow_transforms)
		for _t in range(trees_in_copse - 1):
			var ang: float = rng.randf_range(0.0, TAU)
			var rad: float = sqrt(rng.randf()) * (zr * 0.92)
			var tx: float = clampf(zc.x + cos(ang) * rad, -half, half)
			var tz: float = clampf(zc.y + sin(ang) * rad, -half, half)
			if terrain.is_in_water(tx, tz):
				continue
			_append_tree_instance(terrain, rng, tx, tz, pine_ratio, pine_transforms, oak_transforms, shadow_transforms)

	# 3. Steep Slope & Ridge Escarpment Boulders (reinforces 10-16m rock cliff feel!)
	var boulder_target: int = 105 if biome == "highland" else (94 if biome == "desert" else 76)
	var boulder_attempts: int = boulder_target * 6
	for _b in range(boulder_attempts):
		if boulder_transforms.size() >= boulder_target:
			break
		var bx: float = rng.randf_range(-half, half)
		var bz: float = rng.randf_range(-half, half)
		if _is_blocked_for_boulder(terrain, params, bx, bz, is_siege):
			continue
		var slope: float = terrain.get_slope(bx, bz)
		var is_outer: bool = maxf(absf(bx), absf(bz)) > 48.0
		var near_river_bank: bool = params.has_river and absf(bz - terrain.river_center_z(bx)) >= 5.2 and absf(bz - terrain.river_center_z(bx)) <= 9.2
		if slope < 0.14 and not is_outer and not near_river_bank:
			continue
		var by: float = terrain.get_height(bx, bz)
		var bw: float = rng.randf_range(2.3, 4.4)
		var bh: float = bw * rng.randf_range(0.85, 1.08)
		boulder_transforms.append(Transform3D(Basis.from_scale(Vector3(bw, bh, bw)), Vector3(bx, by - 0.14, bz)))
		shadow_transforms.append(_make_slope_shadow_transform(terrain, bx, bz, bw * 0.85, bw * 0.62))

	# 4. Wild Meadow Grass Tufts (240-380 low tufts in 1 single MultiMesh draw call!)
	var grass_target: int = 350 if biome != "steppe" else 255
	if biome == "snow":
		grass_target = 245
	elif biome == "desert":
		grass_target = 135
	var grass_attempts: int = grass_target * 3
	for _g in range(grass_attempts):
		if grass_transforms.size() >= grass_target:
			break
		var gx: float = rng.randf_range(-half + 1.0, half - 1.0)
		var gz: float = rng.randf_range(-half + 1.0, half - 1.0)
		if params.has_river and absf(gz - terrain.river_center_z(gx)) < 5.6:
			continue
		if is_siege and _is_inside_siege_structure(gx, gz):
			continue
		if terrain.get_slope(gx, gz) > 0.30:
			continue
		var gy: float = terrain.get_height(gx, gz)
		var gw: float = rng.randf_range(1.15, 2.05)
		var gh: float = gw * rng.randf_range(0.85, 1.12)
		grass_transforms.append(Transform3D(Basis.from_scale(Vector3(gw, gh, gw)), Vector3(gx, gy - 0.04, gz)))

	# 5. Wooden Palisade Stakes (defender high-ground flanks or siege outer approach barricades)
	if is_siege:
		# Siege outer barricades flanking the main gate causeway and outer wall approaches
		# Strictly clear of gate road [-7..7] and ramps [-25..-16] & [16..25]!
		_add_palisade_row(terrain, params, Vector2(-13.5, -5.5), Vector2(-8.0, -7.2), 4, palisade_transforms, shadow_transforms)
		_add_palisade_row(terrain, params, Vector2(8.0, -7.2), Vector2(13.5, -5.5), 4, palisade_transforms, shadow_transforms)
		_add_palisade_row(terrain, params, Vector2(-39.0, -7.8), Vector2(-28.0, -6.4), 6, palisade_transforms, shadow_transforms)
		_add_palisade_row(terrain, params, Vector2(28.0, -6.4), Vector2(39.0, -7.8), 6, palisade_transforms, shadow_transforms)
	else:
		# Field mode: tactical defensive stakes on northern defender ridge shoulders (outside spawn overlap)
		_add_palisade_row(terrain, params, Vector2(-42.0, -18.5), Vector2(-33.5, -16.5), 5, palisade_transforms, shadow_transforms)
		_add_palisade_row(terrain, params, Vector2(33.5, -16.5), Vector2(42.0, -18.5), 5, palisade_transforms, shadow_transforms)

	# Build batched MultiMeshInstance3D layers (5 prop draw calls + 1 shadow draw call)
	var tree_tint: Color = Color.WHITE
	var grass_tint: Color = Color(0.96, 0.98, 0.90)
	var rock_tint: Color = Color(0.95, 0.96, 0.95)
	match biome:
		"highland":
			tree_tint = Color(0.88, 0.96, 0.90)
			grass_tint = Color(0.82, 0.95, 0.84)
			rock_tint = Color(0.88, 0.91, 0.94)
		"snow":
			tree_tint = Color(0.86, 0.92, 0.98)
			grass_tint = Color(0.86, 0.91, 0.95)
			rock_tint = Color(0.76, 0.80, 0.86)
		"steppe":
			tree_tint = Color(1.06, 0.95, 0.78)
			grass_tint = Color(1.12, 0.96, 0.66)
			rock_tint = Color(1.10, 0.97, 0.80)
		"desert":
			tree_tint = Color(0.96, 0.92, 0.72)
			grass_tint = Color(1.16, 1.00, 0.64)
			rock_tint = Color(1.18, 0.92, 0.68)

	_add_billboard_prop_multimesh("PineTrees", PROP_PINE_PATH, pine_transforms, tree_tint)
	_add_billboard_prop_multimesh("OakTrees", PROP_OAK_PATH, oak_transforms, tree_tint)
	_add_billboard_prop_multimesh("HillBoulders", PROP_ROCK_PATH, boulder_transforms, rock_tint)
	_add_billboard_prop_multimesh("MeadowGrassTufts", PROP_GRASS_PATH, grass_transforms, grass_tint)
	_add_billboard_prop_multimesh("WoodenPalisades", PROP_PALISADE_PATH, palisade_transforms, Color(0.96, 0.93, 0.88))
	_add_prop_shadows_multimesh(shadow_transforms)


func _append_tree_instance(
	terrain: TerrainHeightField,
	rng: RandomNumberGenerator,
	x: float,
	z: float,
	pine_ratio: float,
	pine_transforms: Array[Transform3D],
	oak_transforms: Array[Transform3D],
	shadow_transforms: Array[Transform3D]
) -> void:
	var y: float = terrain.get_height(x, z)
	var use_pine: bool = rng.randf() < pine_ratio
	var h: float = rng.randf_range(6.2, 10.2) if use_pine else rng.randf_range(6.0, 9.6)
	var w: float = h * (rng.randf_range(0.86, 1.04) if use_pine else rng.randf_range(0.95, 1.14))
	var xf: Transform3D = Transform3D(Basis.from_scale(Vector3(w, h, w)), Vector3(x, y - 0.10, z))
	if use_pine:
		pine_transforms.append(xf)
	else:
		oak_transforms.append(xf)
	shadow_transforms.append(_make_slope_shadow_transform(terrain, x, z, w * 0.72, w * 0.56))


func _add_palisade_row(
	terrain: TerrainHeightField,
	params: BattleSceneParams,
	start_p: Vector2,
	end_p: Vector2,
	count: int,
	palisade_transforms: Array[Transform3D],
	shadow_transforms: Array[Transform3D]
) -> void:
	if count <= 0:
		return
	for i in range(count):
		var t: float = float(i) / float(maxi(1, count - 1)) if count > 1 else 0.5
		var p: Vector2 = start_p.lerp(end_p, t)
		if params.has_river and absf(p.y - terrain.river_center_z(p.x)) < 5.5:
			continue
		var y: float = terrain.get_height(p.x, p.y)
		# palisade_stake is prop_medium (370/512 ~= 0.72 height) -> 3.05m canvas = ~2.2m visual height
		var h: float = 3.05
		var w: float = 2.85
		palisade_transforms.append(Transform3D(Basis.from_scale(Vector3(w, h, w)), Vector3(p.x, y - 0.06, p.y)))
		shadow_transforms.append(_make_slope_shadow_transform(terrain, p.x, p.y, 2.2, 1.5))


func _is_blocked_for_tree(terrain: TerrainHeightField, params: BattleSceneParams, x: float, z: float, is_siege: bool) -> bool:
	if params.has_river and absf(z - terrain.river_center_z(x)) < 7.8:
		return true
	if is_siege:
		# Keep entire castle, courtyard, glacis, ramps, and southern attacker approach open
		if absf(x) < 51.0 and z > -56.0 and z < 39.0:
			return true
	else:
		# Keep player & AI spawn zones and central clash corridor clear
		if absf(x) < 44.0 and z > 15.0 and z < 48.0:
			return true
		if absf(x) < 42.0 and z > -44.0 and z < -13.0:
			return true
		if absf(x) < 28.0 and absf(z) <= 18.0:
			return true
	return false


func _is_blocked_for_boulder(terrain: TerrainHeightField, params: BattleSceneParams, x: float, z: float, is_siege: bool) -> bool:
	if params.has_river and absf(z - terrain.river_center_z(x)) < 5.0:
		return true
	if is_siege:
		if absf(x) < 49.0 and z > -54.0 and z < 36.0:
			return true
	else:
		if absf(x) < 40.0 and z > 18.0 and z < 46.0:
			return true
		if absf(x) < 38.0 and z > -40.0 and z < -16.0:
			return true
		if absf(x) < 20.0 and absf(z) < 12.0:
			return true
	return false


func _is_inside_siege_structure(x: float, z: float) -> bool:
	# Exclude stone castle walls, courtyard paving, gate passage, and wooden assault ramps
	if absf(x) <= 47.0 and z >= -51.0 and z <= -14.0:
		return true
	if (x >= -25.5 and x <= -15.5) or (x >= 15.5 and x <= 25.5):
		if z >= -29.0 and z <= -1.0:
			return true
	if absf(x) <= 6.5 and z >= -16.0 and z <= 2.0:
		return true
	return false


func _make_slope_shadow_transform(terrain: TerrainHeightField, x: float, z: float, sx: float, sz: float) -> Transform3D:
	var y: float = terrain.get_height(x, z)
	var n: Vector3 = terrain.get_normal(x, z)
	var x_axis: Vector3 = Vector3.FORWARD.cross(n)
	if x_axis.length_squared() < 0.001:
		x_axis = Vector3.RIGHT
	else:
		x_axis = x_axis.normalized()
	var z_axis: Vector3 = x_axis.cross(n).normalized()
	var basis: Basis = Basis(x_axis * sx, n, z_axis * sz)
	return Transform3D(basis, Vector3(x, y + 0.06, z))


func _add_billboard_prop_multimesh(
	node_name: String,
	tex_path: String,
	transforms: Array[Transform3D],
	tint: Color
) -> void:
	if transforms.is_empty():
		return
	var tex: Texture2D = _load_texture_safe(tex_path, true)
	if tex == null:
		return

	var quad: QuadMesh = QuadMesh.new()
	quad.size = Vector2(1.0, 1.0)
	# Props have 16-18px bottom margin on 512px canvas (~3.3%) -> center_offset 0.468 grounds feet cleanly at y=0
	quad.center_offset = Vector3(0.0, 0.468, 0.0)

	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_texture = tex
	mat.albedo_color = tint
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
	mat.billboard_keep_scale = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	mat.alpha_scissor_threshold = 0.42
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.roughness = 0.92
	mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED

	var mm: MultiMesh = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = quad
	mm.instance_count = transforms.size()
	for i in range(transforms.size()):
		mm.set_instance_transform(i, transforms[i])

	var mmi: MultiMeshInstance3D = MultiMeshInstance3D.new()
	mmi.name = node_name
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	props_root.add_child(mmi)


func _add_prop_shadows_multimesh(transforms: Array[Transform3D]) -> void:
	if transforms.is_empty():
		return
	if _shadow_tex == null:
		var sh_img: Image = Image.create(64, 64, false, Image.FORMAT_RGBA8)
		for py in range(64):
			for px in range(64):
				var nx: float = (float(px) - 31.5) / 30.0
				var ny: float = (float(py) - 31.5) / 30.0
				var d: float = sqrt(nx * nx + ny * ny)
				var a: float = clampf(1.0 - smoothstep(0.18, 0.96, d), 0.0, 1.0) * 0.48
				sh_img.set_pixel(px, py, Color(0.05, 0.04, 0.03, a))
		_shadow_tex = ImageTexture.create_from_image(sh_img)

	var quad: QuadMesh = QuadMesh.new()
	quad.size = Vector2(1.0, 1.0)
	quad.orientation = PlaneMesh.FACE_Y

	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_texture = _shadow_tex
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED

	var mm: MultiMesh = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = quad
	mm.instance_count = transforms.size()
	for i in range(transforms.size()):
		mm.set_instance_transform(i, transforms[i])

	var mmi: MultiMeshInstance3D = MultiMeshInstance3D.new()
	mmi.name = "PropGroundShadows"
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	props_root.add_child(mmi)


func _build_terrain_noise_texture(seed_value: int) -> ImageTexture:
	## Pre-bakes seamless C++ FastNoiseLite channels into a 256x256 RGB texture so the
	## terrain fragment shader runs fast mipmapped lookups instead of per-pixel FBM loops.
	var n_macro: FastNoiseLite = FastNoiseLite.new()
	n_macro.seed = seed_value
	n_macro.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n_macro.frequency = 0.018
	n_macro.fractal_octaves = 3
	var img_r: Image = n_macro.get_seamless_image(256, 256)

	var n_mid: FastNoiseLite = FastNoiseLite.new()
	n_mid.seed = seed_value + 911
	n_mid.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n_mid.frequency = 0.048
	n_mid.fractal_octaves = 3
	var img_g: Image = n_mid.get_seamless_image(256, 256)

	var packed: Image = Image.create(256, 256, true, Image.FORMAT_RGB8)
	for y in range(256):
		for x in range(256):
			var r: float = img_r.get_pixel(x, y).r
			var g: float = img_g.get_pixel(x, y).r
			packed.set_pixel(x, y, Color(r, g, 0.5 * (r + g)))
	packed.generate_mipmaps()
	return ImageTexture.create_from_image(packed)
