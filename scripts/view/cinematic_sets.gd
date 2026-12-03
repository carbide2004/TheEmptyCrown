class_name CinematicSets
extends RefCounted
## Procedural 3D set pieces for the campaign prologue: wind-blown heraldic banners, the crown, torches,
## fires, the outdoor coronation dais and the moonlit throne hall of Caelis (empty throne, abandoned feast).
## Pure view code: builds Node3D trees from primitive meshes plus textures from
## tools/generate_cinematic_textures.py; animated lights carry the "flicker" meta for the director.

const TEX_DIR: String = "res://assets/textures/cinematic/"
const STONE_TEX_PATH: String = "res://assets/textures/castle_stone.png"
const WOOD_TEX_PATH: String = "res://assets/textures/castle_wood.png"
const CLOTH_SHADER_PATH: String = "res://assets/shaders/banner_cloth.gdshader"

static var _mats: Dictionary = {}


static func clear_cache() -> void:
	_mats.clear()


# =========================================================================
# Materials
# =========================================================================

static func tex(name: String) -> Texture2D:
	return ViewAssetUtils.load_texture(TEX_DIR + name + ".png")


static func stone_mat(tint: Color = Color(0.78, 0.74, 0.68), uv_scale: float = 0.25) -> StandardMaterial3D:
	var key: String = "stone_%s_%.2f" % [tint.to_html(), uv_scale]
	if _mats.has(key):
		return _mats[key] as StandardMaterial3D
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.albedo_texture = ViewAssetUtils.load_texture(STONE_TEX_PATH)
	m.albedo_color = tint
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3(uv_scale, uv_scale, uv_scale)
	m.roughness = 0.95
	_mats[key] = m
	return m


static func wood_mat(tint: Color = Color(0.62, 0.50, 0.38)) -> StandardMaterial3D:
	var key: String = "wood_" + tint.to_html()
	if _mats.has(key):
		return _mats[key] as StandardMaterial3D
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.albedo_texture = ViewAssetUtils.load_texture(WOOD_TEX_PATH)
	m.albedo_color = tint
	m.uv1_triplanar = true
	m.uv1_scale = Vector3(0.6, 0.6, 0.6)
	m.roughness = 0.85
	_mats[key] = m
	return m


static func cloth_mat(tex_name: String, tint: Color = Color.WHITE, uv_scale: float = 1.0) -> StandardMaterial3D:
	var key: String = "cloth_%s_%s_%.2f" % [tex_name, tint.to_html(), uv_scale]
	if _mats.has(key):
		return _mats[key] as StandardMaterial3D
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.albedo_texture = tex(tex_name)
	m.albedo_color = tint
	m.uv1_triplanar = true
	m.uv1_scale = Vector3(uv_scale, uv_scale, uv_scale)
	m.roughness = 0.9
	_mats[key] = m
	return m


static func gold_mat(emission: float = 0.0) -> StandardMaterial3D:
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.albedo_color = Color(0.86, 0.66, 0.30)
	m.metallic = 0.95
	m.roughness = 0.28
	if emission > 0.0:
		m.emission_enabled = true
		m.emission = Color(1.0, 0.70, 0.30)
		m.emission_energy_multiplier = emission
	return m


static func iron_mat() -> StandardMaterial3D:
	if _mats.has("iron"):
		return _mats["iron"] as StandardMaterial3D
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.albedo_color = Color(0.16, 0.15, 0.14)
	m.metallic = 0.7
	m.roughness = 0.55
	_mats["iron"] = m
	return m


static func box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material, rot_deg: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	var bm: BoxMesh = BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	mi.rotation_degrees = rot_deg
	parent.add_child(mi)
	return mi


static func cylinder(parent: Node3D, r_top: float, r_bot: float, h: float, pos: Vector3, mat: Material, segments: int = 16) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	var cm: CylinderMesh = CylinderMesh.new()
	cm.top_radius = r_top
	cm.bottom_radius = r_bot
	cm.height = h
	cm.radial_segments = segments
	mi.mesh = cm
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


static func sphere(parent: Node3D, r: float, pos: Vector3, mat: Material, squash: float = 1.0) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	var sm: SphereMesh = SphereMesh.new()
	sm.radius = r
	sm.height = r * 2.0 * squash
	sm.radial_segments = 16
	sm.rings = 8
	mi.mesh = sm
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


# =========================================================================
# Banners
# =========================================================================

## A wind-blown heraldic banner hanging from its top edge (local origin = top-centre of the cloth).
static func make_banner(faction_id: String, width: float, height: float, phase: float = 0.0, wind: float = 1.0) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	var pm: PlaneMesh = PlaneMesh.new()
	pm.size = Vector2(width, height)
	pm.orientation = PlaneMesh.FACE_Z
	pm.subdivide_width = 8
	pm.subdivide_depth = 24
	mi.mesh = pm
	var sm: ShaderMaterial = ShaderMaterial.new()
	sm.shader = load(CLOTH_SHADER_PATH) as Shader
	sm.set_shader_parameter("banner_tex", tex("banner_" + faction_id))
	sm.set_shader_parameter("phase", phase)
	sm.set_shader_parameter("wind_strength", wind)
	sm.set_shader_parameter("wave_amp", 0.10 * height)
	mi.material_override = sm
	mi.position = Vector3(0.0, -height * 0.5, 0.0)
	return mi


## A war-banner pole: dark wood pole, iron crossbar, gilded finial, banner hanging from the crossbar.
static func make_banner_pole(faction_id: String, pole_h: float = 7.0, banner_w: float = 1.5, banner_h: float = 3.2, phase: float = 0.0) -> Node3D:
	var root: Node3D = Node3D.new()
	root.name = "BannerPole_" + faction_id
	cylinder(root, 0.07, 0.09, pole_h, Vector3(0.0, pole_h * 0.5, 0.0), wood_mat(Color(0.36, 0.27, 0.20)), 8)
	box(root, Vector3(banner_w + 0.3, 0.07, 0.07), Vector3(0.0, pole_h - 0.35, 0.0), iron_mat())
	sphere(root, 0.13, Vector3(0.0, pole_h + 0.08, 0.0), gold_mat())
	var b: MeshInstance3D = make_banner(faction_id, banner_w, banner_h, phase)
	b.position = Vector3(0.0, pole_h - 0.35 - banner_h * 0.5, 0.04)
	root.add_child(b)
	return root


# =========================================================================
# Crown
# =========================================================================

## Gilded eight-point crown. Returns the root; its "glow" meta holds the material/light used by set_crown_glow().
static func make_crown(scale_f: float = 1.0) -> Node3D:
	var root: Node3D = Node3D.new()
	root.name = "Crown"
	var body: Node3D = Node3D.new()
	body.name = "Body"
	body.scale = Vector3.ONE * scale_f
	root.add_child(body)
	var gold: StandardMaterial3D = gold_mat(1.0)
	var band: MeshInstance3D = MeshInstance3D.new()
	var torus: TorusMesh = TorusMesh.new()
	torus.inner_radius = 1.32
	torus.outer_radius = 1.66
	torus.rings = 48
	torus.ring_segments = 12
	band.mesh = torus
	band.scale = Vector3(1.0, 1.7, 1.0)
	band.material_override = gold
	body.add_child(band)
	var rim: MeshInstance3D = MeshInstance3D.new()
	var rim_t: TorusMesh = TorusMesh.new()
	rim_t.inner_radius = 1.44
	rim_t.outer_radius = 1.58
	rim_t.rings = 48
	rim.mesh = rim_t
	rim.position = Vector3(0.0, 0.36, 0.0)
	rim.material_override = gold
	body.add_child(rim)
	var velvet: StandardMaterial3D = cloth_mat("velvet", Color(0.9, 0.9, 0.9), 2.0)
	sphere(body, 1.30, Vector3(0.0, 0.55, 0.0), velvet, 0.55)
	var gem_red: StandardMaterial3D = StandardMaterial3D.new()
	gem_red.albedo_color = Color(0.55, 0.05, 0.08)
	gem_red.roughness = 0.08
	gem_red.metallic = 0.3
	gem_red.emission_enabled = true
	gem_red.emission = Color(0.9, 0.10, 0.10)
	gem_red.emission_energy_multiplier = 0.5
	var gem_blue: StandardMaterial3D = gem_red.duplicate() as StandardMaterial3D
	gem_blue.albedo_color = Color(0.06, 0.14, 0.50)
	gem_blue.emission = Color(0.20, 0.35, 1.0)
	for i in range(8):
		var ang: float = TAU * float(i) / 8.0
		var dir: Vector3 = Vector3(sin(ang), 0.0, cos(ang))
		var tall: bool = i % 2 == 0
		var spike: MeshInstance3D = MeshInstance3D.new()
		var pm: PrismMesh = PrismMesh.new()
		pm.size = Vector3(0.62, 1.4 if tall else 0.85, 0.16)
		spike.mesh = pm
		spike.material_override = gold
		spike.position = dir * 1.49 + Vector3(0.0, 0.40 + pm.size.y * 0.5, 0.0)
		spike.rotation.y = ang
		body.add_child(spike)
		sphere(body, 0.13 if tall else 0.10, dir * 1.49 + Vector3(0.0, 0.48 + pm.size.y, 0.0), gold)
		sphere(body, 0.17, dir * 1.66 + Vector3(0.0, 0.02, 0.0), gem_red if tall else gem_blue, 0.9)
	sphere(body, 0.22, Vector3(0.0, 1.32, 0.0), gold)
	box(body, Vector3(0.12, 0.6, 0.12), Vector3(0.0, 1.62, 0.0), gold)
	box(body, Vector3(0.42, 0.12, 0.12), Vector3(0.0, 1.70, 0.0), gold)
	var light: OmniLight3D = OmniLight3D.new()
	light.omni_range = 14.0 * maxf(0.4, scale_f)
	light.light_color = Color(1.0, 0.78, 0.42)
	light.position = Vector3(0.0, 0.8 * scale_f, 0.0)
	root.add_child(light)
	root.set_meta("gold", gold)
	root.set_meta("light", light)
	set_crown_glow(root, 1.0)
	return root


static func set_crown_glow(crown: Node3D, glow: float) -> void:
	var gold: StandardMaterial3D = crown.get_meta("gold") as StandardMaterial3D
	var light: OmniLight3D = crown.get_meta("light") as OmniLight3D
	gold.emission_energy_multiplier = lerpf(0.0, 0.9, glow)
	light.light_energy = lerpf(0.0, 3.0, glow)


# =========================================================================
# Fire, torches, candles
# =========================================================================

static func _particle_quad(tex_name: String, additive: bool) -> QuadMesh:
	var q: QuadMesh = QuadMesh.new()
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD if additive else BaseMaterial3D.BLEND_MODE_MIX
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = tex(tex_name)
	m.disable_receive_shadows = true
	q.material = m
	return q


static func _ramp(points: Array) -> Gradient:
	var g: Gradient = Gradient.new()
	g.offsets = PackedFloat32Array()
	g.colors = PackedColorArray()
	for p_var in points:
		var p: Array = p_var as Array
		g.add_point(float(p[0]), p[1] as Color)
	return g


## A living fire: flame tongues, rising smoke, sparks and a flickering light. size ~ 1 for a torch, 4+ for a burning house.
static func make_fire(size: float, with_smoke: bool = true, light_energy: float = 3.0) -> Node3D:
	var root: Node3D = Node3D.new()
	root.name = "Fire"
	var flames: CPUParticles3D = CPUParticles3D.new()
	flames.mesh = _particle_quad("flame", true)
	flames.amount = int(clampf(24.0 * size, 14.0, 160.0))
	flames.lifetime = 0.55 + 0.12 * size
	flames.preprocess = 1.0
	flames.local_coords = false
	flames.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	flames.emission_sphere_radius = 0.18 * size
	flames.direction = Vector3(0.0, 1.0, 0.0)
	flames.spread = 10.0
	flames.gravity = Vector3(0.0, 1.5 * size, 0.0)
	flames.initial_velocity_min = 0.4 * size
	flames.initial_velocity_max = 1.1 * size
	flames.scale_amount_min = 0.55 * size
	flames.scale_amount_max = 1.05 * size
	var sc: Curve = Curve.new()
	sc.add_point(Vector2(0.0, 0.7))
	sc.add_point(Vector2(0.3, 1.0))
	sc.add_point(Vector2(1.0, 0.15))
	flames.scale_amount_curve = sc
	flames.color_ramp = _ramp([[0.0, Color(1.0, 0.95, 0.75, 0.0)], [0.12, Color(1.0, 0.85, 0.55, 0.95)], [0.55, Color(1.0, 0.45, 0.15, 0.7)], [1.0, Color(0.5, 0.1, 0.02, 0.0)]])
	root.add_child(flames)

	var sparks: CPUParticles3D = CPUParticles3D.new()
	sparks.mesh = _particle_quad("spark", true)
	sparks.amount = int(clampf(10.0 * size, 6.0, 80.0))
	sparks.lifetime = 2.2
	sparks.preprocess = 2.0
	sparks.local_coords = false
	sparks.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	sparks.emission_sphere_radius = 0.3 * size
	sparks.direction = Vector3(0.0, 1.0, 0.0)
	sparks.spread = 35.0
	sparks.gravity = Vector3(0.4, 1.2, 0.0)
	sparks.initial_velocity_min = 1.0 * size
	sparks.initial_velocity_max = 2.4 * size
	sparks.scale_amount_min = 0.05 * size
	sparks.scale_amount_max = 0.12 * size
	sparks.color_ramp = _ramp([[0.0, Color(1.0, 0.85, 0.5, 1.0)], [1.0, Color(1.0, 0.3, 0.05, 0.0)]])
	root.add_child(sparks)

	if with_smoke:
		var smoke: CPUParticles3D = CPUParticles3D.new()
		smoke.mesh = _particle_quad("smoke", false)
		smoke.amount = int(clampf(10.0 * size, 8.0, 70.0))
		smoke.lifetime = 5.0 + size
		smoke.preprocess = 6.0
		smoke.local_coords = false
		smoke.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
		smoke.emission_sphere_radius = 0.3 * size
		smoke.position = Vector3(0.0, 1.2 * size, 0.0)
		smoke.direction = Vector3(0.0, 1.0, 0.0)
		smoke.spread = 12.0
		smoke.gravity = Vector3(0.6, 0.5, 0.15)
		smoke.initial_velocity_min = 0.8 * size
		smoke.initial_velocity_max = 1.5 * size
		smoke.scale_amount_min = 1.2 * size
		smoke.scale_amount_max = 2.4 * size
		var ssc: Curve = Curve.new()
		ssc.add_point(Vector2(0.0, 0.4))
		ssc.add_point(Vector2(1.0, 1.6))
		smoke.scale_amount_curve = ssc
		smoke.color_ramp = _ramp([[0.0, Color(0.10, 0.08, 0.07, 0.0)], [0.15, Color(0.13, 0.10, 0.09, 0.55)], [1.0, Color(0.25, 0.22, 0.21, 0.0)]])
		root.add_child(smoke)

	if light_energy > 0.0:
		var l: OmniLight3D = OmniLight3D.new()
		l.light_color = Color(1.0, 0.56, 0.24)
		l.omni_range = 4.0 + 3.0 * size
		l.light_energy = light_energy
		l.position = Vector3(0.0, 0.6 * size, 0.0)
		l.set_meta("flicker", light_energy)
		root.add_child(l)
	return root


static func make_torch() -> Node3D:
	var root: Node3D = Node3D.new()
	root.name = "Torch"
	cylinder(root, 0.06, 0.04, 0.9, Vector3(0.0, 0.0, 0.0), wood_mat(Color(0.30, 0.22, 0.16)), 6)
	cylinder(root, 0.11, 0.07, 0.22, Vector3(0.0, 0.5, 0.0), iron_mat(), 8)
	var f: Node3D = make_fire(0.9, true, 2.4)
	f.position = Vector3(0.0, 0.62, 0.0)
	root.add_child(f)
	return root


static func make_candle(height: float = 0.32) -> Node3D:
	var root: Node3D = Node3D.new()
	var wax: StandardMaterial3D = StandardMaterial3D.new()
	wax.albedo_color = Color(0.92, 0.88, 0.76)
	wax.roughness = 0.6
	wax.subsurf_scatter_enabled = true
	wax.subsurf_scatter_strength = 0.6
	cylinder(root, 0.045, 0.05, height, Vector3(0.0, height * 0.5, 0.0), wax, 8)
	var flame: CPUParticles3D = CPUParticles3D.new()
	flame.mesh = _particle_quad("flame", true)
	flame.amount = 6
	flame.lifetime = 0.35
	flame.preprocess = 0.5
	flame.position = Vector3(0.0, height + 0.06, 0.0)
	flame.gravity = Vector3(0.0, 0.6, 0.0)
	flame.initial_velocity_min = 0.05
	flame.initial_velocity_max = 0.15
	flame.scale_amount_min = 0.055
	flame.scale_amount_max = 0.075
	flame.color_ramp = _ramp([[0.0, Color(1.0, 0.9, 0.6, 0.9)], [1.0, Color(1.0, 0.5, 0.2, 0.0)]])
	root.add_child(flame)
	var l: OmniLight3D = OmniLight3D.new()
	l.light_color = Color(1.0, 0.68, 0.36)
	l.omni_range = 3.2
	l.light_energy = 0.9
	l.position = Vector3(0.0, height + 0.15, 0.0)
	l.set_meta("flicker", 0.9)
	root.add_child(l)
	return root


static func make_goblet(tipped: bool = false) -> Node3D:
	var root: Node3D = Node3D.new()
	var g: StandardMaterial3D = gold_mat()
	cylinder(root, 0.09, 0.05, 0.14, Vector3(0.0, 0.20, 0.0), g, 10)
	cylinder(root, 0.015, 0.015, 0.12, Vector3(0.0, 0.08, 0.0), g, 6)
	cylinder(root, 0.06, 0.07, 0.02, Vector3(0.0, 0.01, 0.0), g, 10)
	if tipped:
		root.rotation_degrees = Vector3(0.0, 35.0, 90.0)
	return root


# =========================================================================
# Sets
# =========================================================================

## Stone dais with three steps, a gilded throne and velvet canopy pennants. Origin = floor centre at the front step.
static func make_dais_and_throne(with_throne: bool = true) -> Node3D:
	var root: Node3D = Node3D.new()
	root.name = "DaisThrone"
	var stone: StandardMaterial3D = stone_mat(Color(0.82, 0.78, 0.72), 0.35)
	var steps: Array = [[9.0, 7.0, 0.35], [7.2, 5.6, 0.35], [5.4, 4.2, 0.35]]
	var y: float = 0.0
	var z: float = -3.5
	for st_var in steps:
		var st: Array = st_var as Array
		box(root, Vector3(float(st[0]), float(st[2]), float(st[1])), Vector3(0.0, y + float(st[2]) * 0.5, z), stone)
		y += float(st[2])
	# Red carpet down the steps
	var velvet: StandardMaterial3D = cloth_mat("velvet", Color.WHITE, 1.5)
	box(root, Vector3(1.8, 0.04, 7.4), Vector3(0.0, 0.37, -3.6), velvet)
	box(root, Vector3(1.8, 0.04, 9.0), Vector3(0.0, 0.02, 3.5), velvet)
	root.set_meta("seat_height", y)
	if not with_throne:
		return root
	var throne: Node3D = Node3D.new()
	throne.name = "Throne"
	throne.position = Vector3(0.0, y, -4.6)
	root.add_child(throne)
	var dark_wood: StandardMaterial3D = wood_mat(Color(0.34, 0.22, 0.15))
	var gold: StandardMaterial3D = gold_mat()
	box(throne, Vector3(1.9, 0.9, 1.4), Vector3(0.0, 0.45, 0.0), dark_wood)
	box(throne, Vector3(1.6, 0.18, 1.2), Vector3(0.0, 0.99, 0.08), velvet)
	box(throne, Vector3(1.9, 3.2, 0.28), Vector3(0.0, 1.6, -0.62), dark_wood)
	box(throne, Vector3(1.4, 2.4, 0.08), Vector3(0.0, 1.95, -0.46), velvet)
	var spire: MeshInstance3D = MeshInstance3D.new()
	var pm: PrismMesh = PrismMesh.new()
	pm.size = Vector3(1.9, 1.1, 0.28)
	spire.mesh = pm
	spire.material_override = dark_wood
	spire.position = Vector3(0.0, 3.75, -0.62)
	throne.add_child(spire)
	for sx in [-1.0, 1.0]:
		box(throne, Vector3(0.24, 0.55, 1.3), Vector3(0.95 * sx, 1.15, 0.05), dark_wood)
		sphere(throne, 0.14, Vector3(0.95 * sx, 1.5, 0.66), gold)
		cylinder(throne, 0.09, 0.12, 3.9, Vector3(1.02 * sx, 1.95, -0.62), dark_wood, 8)
		sphere(throne, 0.16, Vector3(1.02 * sx, 4.0, -0.62), gold)
	box(throne, Vector3(1.95, 0.08, 0.32), Vector3(0.0, 3.2, -0.45), gold)
	box(throne, Vector3(1.95, 0.08, 0.32), Vector3(0.0, 0.92, 0.72), gold)
	throne.set_meta("seat_y", y + 1.08)
	root.set_meta("throne", throne)
	return root


## Moonlit throne hall of Caelis with the abandoned feast of 606. Returns the root; metas:
## "crown" (Node3D on the throne seat), "throne_pos" (Vector3), "table_head" (Vector3), "table_foot" (Vector3).
static func build_throne_hall(banner_factions: Array) -> Node3D:
	var root: Node3D = Node3D.new()
	root.name = "ThroneHall"
	var stone: StandardMaterial3D = stone_mat(Color(0.70, 0.66, 0.62), 0.22)
	var floor_mat: StandardMaterial3D = StandardMaterial3D.new()
	floor_mat.albedo_texture = tex("floor")
	floor_mat.uv1_scale = Vector3(7.0, 16.0, 1.0)
	floor_mat.roughness = 0.75
	floor_mat.metallic_specular = 0.6
	var hall_w: float = 26.0
	var hall_l: float = 70.0
	var hall_h: float = 17.0
	var floor_mi: MeshInstance3D = box(root, Vector3(hall_w, 0.4, hall_l), Vector3(0.0, -0.2, -hall_l * 0.5 + 6.0), floor_mat)
	floor_mi.name = "Floor"
	# Side walls with tall arched window recesses
	for sx in [-1.0, 1.0]:
		var wx: float = sx * hall_w * 0.5
		box(root, Vector3(1.2, hall_h, hall_l), Vector3(wx, hall_h * 0.5, -hall_l * 0.5 + 6.0), stone)
		for k in range(6):
			var wz: float = -6.0 - float(k) * 10.0
			box(root, Vector3(0.3, 6.5, 2.2), Vector3(wx - sx * 0.5, 9.5, wz), _dark_mat())
	# Back wall with the great window behind the throne (3.2m opening centered at x=0, VIEW-01)
	var back_z: float = -hall_l + 6.0
	var win_w: float = 3.2
	var side_w: float = (hall_w - win_w) * 0.5
	var side_cx: float = (win_w + side_w) * 0.5
	box(root, Vector3(side_w, hall_h, 1.4), Vector3(-side_cx, hall_h * 0.5, back_z), stone)
	box(root, Vector3(side_w, hall_h, 1.4), Vector3(side_cx, hall_h * 0.5, back_z), stone)
	box(root, Vector3(win_w, 5.0, 1.4), Vector3(0.0, 2.5, back_z), stone)
	box(root, Vector3(win_w, 2.2, 1.4), Vector3(0.0, hall_h - 1.1, back_z), stone)
	# Mullions in the great window
	for mx in [-0.8, 0.8]:
		box(root, Vector3(0.18, 9.8, 0.3), Vector3(mx, 9.9, back_z), stone)
	box(root, Vector3(3.2, 0.18, 0.3), Vector3(0.0, 9.6, back_z), stone)
	# Ceiling beams and roof
	box(root, Vector3(hall_w, 1.0, hall_l), Vector3(0.0, hall_h + 0.5, -hall_l * 0.5 + 6.0), _dark_mat())
	for k in range(14):
		box(root, Vector3(hall_w, 0.55, 0.45), Vector3(0.0, hall_h - 0.3, 4.0 - float(k) * 5.0), wood_mat(Color(0.26, 0.18, 0.12)))
	# Pillars + hanging banners + torches
	var pillar_mat: StandardMaterial3D = stone_mat(Color(0.80, 0.76, 0.70), 0.4)
	var fi: int = 0
	for k in range(5):
		var pz: float = -6.0 - float(k) * 11.0
		for sx2 in [-1.0, 1.0]:
			var px: float = sx2 * 8.2
			cylinder(root, 0.75, 0.85, hall_h, Vector3(px, hall_h * 0.5, pz), pillar_mat, 12)
			box(root, Vector3(2.1, 0.6, 2.1), Vector3(px, 0.3, pz), pillar_mat)
			box(root, Vector3(2.0, 0.7, 2.0), Vector3(px, hall_h - 1.0, pz), pillar_mat)
			if fi < banner_factions.size():
				var b: MeshInstance3D = make_banner(String(banner_factions[fi]), 2.2, 6.4, float(fi) * 0.9, 0.18)
				var bh: Node3D = Node3D.new()
				bh.position = Vector3(px - sx2 * 0.9, hall_h - 2.4, pz)
				bh.rotation_degrees = Vector3(0.0, -90.0 * sx2, 0.0)
				b.position = Vector3(0.0, -3.2, 0.0)
				bh.add_child(b)
				root.add_child(bh)
				box(root, Vector3(0.8, 0.06, 2.6), Vector3(px - sx2 * 0.9, hall_h - 2.4, pz), iron_mat())
				fi += 1
			var torch: Node3D = make_torch()
			torch.position = Vector3(px - sx2 * 0.95, 5.2, pz + 1.0)
			torch.rotation_degrees = Vector3(0.0, 0.0, 22.0 * sx2)
			root.add_child(torch)
	# Dais + throne + crown on the seat
	var dais: Node3D = make_dais_and_throne(true)
	dais.position = Vector3(0.0, 0.0, back_z + 9.0)
	root.add_child(dais)
	var throne: Node3D = dais.get_meta("throne") as Node3D
	var crown: Node3D = make_crown(0.24)
	crown.position = Vector3(0.0, float(throne.get_meta("seat_y")) + 0.05, dais.position.z - 4.6 + 0.12)
	crown.rotation_degrees = Vector3(-6.0, 20.0, 4.0)
	root.add_child(crown)
	root.set_meta("crown", crown)
	root.set_meta("throne_pos", Vector3(0.0, float(throne.get_meta("seat_y")), dais.position.z - 4.6))
	var crownlands_banner: MeshInstance3D = make_banner("crownlands", 3.6, 8.0, 0.4, 0.12)
	var cb: Node3D = Node3D.new()
	cb.position = Vector3(0.0, 0.0, back_z + 1.0)
	root.add_child(cb)
	crownlands_banner.position = Vector3(-6.0, 9.5, 0.0)
	cb.add_child(crownlands_banner)
	var cb2: MeshInstance3D = make_banner("crownlands", 3.6, 8.0, 1.4, 0.12)
	cb2.position = Vector3(6.0, 9.5, 0.0)
	cb.add_child(cb2)
	# The abandoned feast
	var feast: Node3D = _build_feast_table(-6.0, back_z + 16.0)
	root.add_child(feast)
	root.set_meta("table_head", feast.get_meta("head") as Vector3)
	root.set_meta("table_foot", feast.get_meta("foot") as Vector3)
	# Moonlight through the great window (volumetric shafts when fog is on)
	var moon: SpotLight3D = SpotLight3D.new()
	moon.name = "MoonShaft"
	moon.light_color = Color(0.62, 0.72, 1.0)
	moon.light_energy = 9.0
	moon.light_volumetric_fog_energy = 3.5
	moon.spot_range = 60.0
	moon.spot_angle = 16.0
	moon.spot_attenuation = 0.6
	moon.shadow_enabled = true
	moon.position = Vector3(0.0, 19.0, back_z - 8.0)
	root.add_child(moon)
	moon.look_at_from_position(moon.position, Vector3(0.0, 0.0, back_z + 14.0), Vector3.UP)
	# Dust motes drifting in the moonbeam
	var motes: CPUParticles3D = CPUParticles3D.new()
	motes.mesh = _particle_quad("spark", true)
	# Fade motes out right in front of the lens (the title dolly flies through the beam)
	var mote_mat: StandardMaterial3D = (motes.mesh as QuadMesh).material as StandardMaterial3D
	mote_mat.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA
	mote_mat.distance_fade_min_distance = 1.2
	mote_mat.distance_fade_max_distance = 4.5
	motes.amount = 70
	motes.lifetime = 9.0
	motes.preprocess = 9.0
	motes.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	motes.emission_box_extents = Vector3(2.5, 5.0, 7.0)
	motes.position = Vector3(0.0, 6.0, back_z + 9.0)
	motes.gravity = Vector3(0.02, -0.03, 0.0)
	motes.initial_velocity_min = 0.02
	motes.initial_velocity_max = 0.08
	motes.scale_amount_min = 0.012
	motes.scale_amount_max = 0.024
	motes.color_ramp = _ramp([[0.0, Color(0.8, 0.86, 1.0, 0.0)], [0.5, Color(0.8, 0.86, 1.0, 0.35)], [1.0, Color(0.8, 0.86, 1.0, 0.0)]])
	root.add_child(motes)
	return root


static func _dark_mat() -> StandardMaterial3D:
	if _mats.has("dark"):
		return _mats["dark"] as StandardMaterial3D
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.albedo_color = Color(0.05, 0.045, 0.04)
	m.roughness = 1.0
	_mats["dark"] = m
	return m


static func _build_feast_table(z_start: float, z_end: float) -> Node3D:
	var root: Node3D = Node3D.new()
	root.name = "Feast"
	var length: float = absf(z_end - z_start)
	var cz: float = (z_start + z_end) * 0.5
	var wood: StandardMaterial3D = wood_mat(Color(0.40, 0.28, 0.19))
	var linen: StandardMaterial3D = cloth_mat("linen", Color.WHITE, 1.2)
	box(root, Vector3(2.6, 0.12, length), Vector3(0.0, 0.98, cz), wood)
	box(root, Vector3(2.75, 0.02, length + 0.2), Vector3(0.0, 1.05, cz), linen)
	box(root, Vector3(0.04, 0.42, length + 0.2), Vector3(1.37, 0.85, cz), linen)
	box(root, Vector3(0.04, 0.42, length + 0.2), Vector3(-1.37, 0.85, cz), linen)
	var nlegs: int = int(length / 5.0) + 1
	for i in range(nlegs):
		var lz: float = z_start - float(i) * length / float(maxi(1, nlegs - 1))
		for sx in [-1.0, 1.0]:
			box(root, Vector3(0.16, 0.95, 0.16), Vector3(1.05 * sx, 0.47, lz), wood)
	for sx in [-1.0, 1.0]:
		box(root, Vector3(0.55, 0.08, length - 1.0), Vector3(2.0 * sx, 0.55, cz), wood)
		box(root, Vector3(0.12, 0.5, length - 1.0), Vector3(2.0 * sx, 0.27, cz), wood)
	var plate_mat: StandardMaterial3D = StandardMaterial3D.new()
	plate_mat.albedo_color = Color(0.62, 0.60, 0.56)
	plate_mat.metallic = 0.6
	plate_mat.roughness = 0.35
	var bread: StandardMaterial3D = StandardMaterial3D.new()
	bread.albedo_color = Color(0.62, 0.42, 0.20)
	bread.roughness = 0.9
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 606
	var seats: int = int(length / 1.6)
	for i in range(seats):
		var sz: float = z_start - 0.8 - float(i) * 1.6
		for sx in [-1.0, 1.0]:
			cylinder(root, 0.26, 0.24, 0.03, Vector3(0.75 * sx, 1.08, sz), plate_mat, 14)
			var gob: Node3D = make_goblet(false)
			gob.position = Vector3(0.45 * sx, 1.06, sz - 0.35)
			root.add_child(gob)
			if rng.randf() < 0.35:
				sphere(root, 0.16, Vector3(0.75 * sx + rng.randf_range(-0.05, 0.05), 1.15, sz), bread, 0.6)
		if i % 3 == 1:
			var candle: Node3D = make_candle(0.28 + rng.randf() * 0.12)
			candle.position = Vector3(0.0, 1.06, sz)
			root.add_child(candle)
		if i % 4 == 2:
			cylinder(root, 0.42, 0.36, 0.06, Vector3(0.0, 1.09, sz - 0.8), gold_mat(), 16)
	# Head of the table: the Protector's chair overturned, a spilled goblet, wine on the cloth
	var head_z: float = z_end + 0.4
	var chair: Node3D = Node3D.new()
	chair.position = Vector3(0.6, 0.3, head_z - 1.4)
	chair.rotation_degrees = Vector3(0.0, 25.0, 82.0)
	box(chair, Vector3(0.9, 0.12, 0.9), Vector3(0.0, 0.5, 0.0), wood)
	box(chair, Vector3(0.9, 1.4, 0.12), Vector3(0.0, 1.2, -0.42), wood)
	root.add_child(chair)
	var spilled: Node3D = make_goblet(true)
	spilled.position = Vector3(0.25, 1.14, head_z + 0.5)
	root.add_child(spilled)
	var wine: StandardMaterial3D = StandardMaterial3D.new()
	wine.albedo_color = Color(0.30, 0.02, 0.05)
	wine.roughness = 0.12
	wine.metallic_specular = 0.9
	var spill: MeshInstance3D = cylinder(root, 0.55, 0.55, 0.005, Vector3(0.05, 1.062, head_z + 0.25), wine, 20)
	spill.scale = Vector3(1.0, 1.0, 1.55)
	var drip: MeshInstance3D = box(root, Vector3(0.22, 0.4, 0.015), Vector3(0.05, 0.86, z_end - 0.11), wine)
	drip.rotation_degrees = Vector3(0.0, 0.0, 0.0)
	root.set_meta("head", Vector3(0.0, 1.1, head_z))
	root.set_meta("foot", Vector3(0.0, 1.1, z_start))
	return root


## Outdoor coronation dais for the battlefield terrain: steps, carpet, avenue of realm banners, hovering crown.
static func build_coronation_set(banner_factions: Array) -> Node3D:
	var root: Node3D = Node3D.new()
	root.name = "CoronationSet"
	var dais: Node3D = make_dais_and_throne(true)
	root.add_child(dais)
	var throne: Node3D = dais.get_meta("throne") as Node3D
	var crown: Node3D = make_crown(0.55)
	crown.position = Vector3(0.0, float(throne.get_meta("seat_y")) + 4.5, -4.6)
	root.add_child(crown)
	root.set_meta("crown", crown)
	for i in range(banner_factions.size()):
		var side: float = -1.0 if i % 2 == 0 else 1.0
		var row: int = i / 2
		var pole: Node3D = make_banner_pole(String(banner_factions[i]), 7.5, 1.6, 3.4, float(i) * 1.3)
		pole.position = Vector3(side * 4.2, 0.0, 3.0 + float(row) * 6.0)
		pole.rotation_degrees = Vector3(0.0, -90.0 * side + 90.0, 0.0)
		root.add_child(pole)
		var brazier: Node3D = Node3D.new()
		brazier.position = Vector3(side * 3.0, 0.0, 6.0 + float(row) * 6.0)
		cylinder(brazier, 0.35, 0.18, 0.5, Vector3(0.0, 1.05, 0.0), iron_mat(), 10)
		cylinder(brazier, 0.05, 0.08, 0.8, Vector3(0.0, 0.4, 0.0), iron_mat(), 6)
		var f: Node3D = make_fire(1.0, true, 2.0)
		f.position = Vector3(0.0, 1.25, 0.0)
		brazier.add_child(f)
		root.add_child(brazier)
	return root
