class_name TerrainMeshView
extends Node3D
## Builds the 3D sloped medieval terrain mesh from TerrainHeightField
## and scatters stylized low-poly trees & rocks around the battlefield outskirts.

const SUBDIVISIONS: int = 96

var terrain_mesh_instance: MeshInstance3D
var props_root: Node3D


func build_from_heightfield(terrain: TerrainHeightField) -> void:
	# Clean previous children if rebuilding on restart
	for child in get_children():
		child.queue_free()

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
		terrain_mesh_instance.material_override = mat
	else:
		var fallback: StandardMaterial3D = StandardMaterial3D.new()
		fallback.albedo_color = Color(0.36, 0.42, 0.25)
		fallback.roughness = 0.92
		terrain_mesh_instance.material_override = fallback

	add_child(terrain_mesh_instance)

	props_root = Node3D.new()
	props_root.name = "OutskirtProps"
	add_child(props_root)
	_scatter_outskirt_props(terrain)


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
			# Upward-facing winding (clockwise in Godot front-face? Let's verify: (i0, i1, i2) -> (+X) x (+Z) = -Y, so (i0, i2, i1) is +Y? Wait: in Godot clockwise is front-facing!
			# Let's verify cross product: in Godot right-handed coords, +X right, +Y up, +Z toward viewer.
			# Clockwise looking from +Y down onto XZ plane: i0(-x,-z) -> i1(+x,-z) -> i2(-x,+z) goes clockwise!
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


func _scatter_outskirt_props(terrain: TerrainHeightField) -> void:
	## Scatters stylized medieval pines & mossy boulders around the perimeter so sightlines remain clean.
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = terrain.terrain_seed * 19 + 7

	var tree_transforms: Array[Transform3D] = []
	var trunk_transforms: Array[Transform3D] = []
	var rock_transforms: Array[Transform3D] = []

	var half: float = TerrainHeightField.HALF_SIZE - 4.0

	# Collect tree positions along the outer perimeter ring (never blocking center tactical zone)
	for _i in range(110):
		var x: float = rng.randf_range(-half, half)
		var z: float = rng.randf_range(-half, half)
		var dist_edge: float = maxf(absf(x), absf(z))
		# Keep core combat rectangle [-54..54, -52..52] clear
		if dist_edge < 53.0:
			continue
		var y: float = terrain.get_height(x, z)
		var sc: float = rng.randf_range(0.85, 1.55)
		var yaw: float = rng.randf_range(0.0, TAU)
		var basis: Basis = Basis(Vector3.UP, yaw).scaled(Vector3(sc, sc * rng.randf_range(0.95, 1.25), sc))

		trunk_transforms.append(Transform3D(basis, Vector3(x, y + 0.9 * sc, z)))
		tree_transforms.append(Transform3D(basis, Vector3(x, y + 3.1 * sc, z)))

	# Collect mossy boulders along outer ridges & extreme flanks
	for _j in range(65):
		var rx: float = rng.randf_range(-half, half)
		var rz: float = rng.randf_range(-half, half)
		if absf(rx) < 44.0 and absf(rz) < 46.0:
			continue
		var ry: float = terrain.get_height(rx, rz)
		var sx: float = rng.randf_range(0.7, 1.8)
		var sy: float = rng.randf_range(0.45, 1.15)
		var sz: float = rng.randf_range(0.7, 1.7)
		var r_basis: Basis = Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3(sx, sy, sz))
		rock_transforms.append(Transform3D(r_basis, Vector3(rx, ry + sy * 0.35, rz)))

	# 1. Tree trunks MultiMesh
	var trunk_mesh: CylinderMesh = CylinderMesh.new()
	trunk_mesh.top_radius = 0.16
	trunk_mesh.bottom_radius = 0.28
	trunk_mesh.height = 1.9
	trunk_mesh.radial_segments = 6
	var trunk_mat: StandardMaterial3D = StandardMaterial3D.new()
	trunk_mat.albedo_color = Color(0.28, 0.21, 0.15)
	trunk_mat.roughness = 0.95
	trunk_mesh.material = trunk_mat
	_add_multimesh("TreeTrunks", trunk_mesh, trunk_transforms)

	# 2. Tree foliage cones (gritty desaturated medieval pine)
	var crown_mesh: CylinderMesh = CylinderMesh.new()
	crown_mesh.top_radius = 0.05
	crown_mesh.bottom_radius = 1.45
	crown_mesh.height = 4.2
	crown_mesh.radial_segments = 7
	var crown_mat: StandardMaterial3D = StandardMaterial3D.new()
	crown_mat.albedo_color = Color(0.21, 0.29, 0.18)
	crown_mat.roughness = 0.9
	crown_mesh.material = crown_mat
	_add_multimesh("TreeCrowns", crown_mesh, tree_transforms)

	# 3. Highland boulders MultiMesh
	var rock_mesh: SphereMesh = SphereMesh.new()
	rock_mesh.radius = 0.85
	rock_mesh.height = 1.4
	rock_mesh.radial_segments = 7
	rock_mesh.rings = 4
	var rock_mat: StandardMaterial3D = StandardMaterial3D.new()
	rock_mat.albedo_color = Color(0.39, 0.39, 0.37)
	rock_mat.roughness = 0.92
	rock_mesh.material = rock_mat
	_add_multimesh("HighlandRocks", rock_mesh, rock_transforms)


func _add_multimesh(node_name: String, mesh: Mesh, transforms: Array[Transform3D]) -> void:
	if transforms.is_empty():
		return
	var mm: MultiMesh = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = transforms.size()
	for i in range(transforms.size()):
		mm.set_instance_transform(i, transforms[i])
	var mmi: MultiMeshInstance3D = MultiMeshInstance3D.new()
	mmi.name = node_name
	mmi.multimesh = mm
	props_root.add_child(mmi)


func _build_terrain_noise_texture(seed_value: int) -> ImageTexture:
	## Pre-bakes seamless C++ FastNoiseLite channels into a 256x256 RGB texture so the
	## terrain fragment shader runs in 2 texture lookups instead of per-pixel FBM loops.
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
