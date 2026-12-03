class_name BattleVfxView
extends Node3D
## Visual layer for 3D ballistic projectiles (bolts, arrows, spinning axes, javelins)
## and lightweight procedural battle VFX (crescent sword slashes, spear/lance thrust flashes,
## shield-block golden sparks, cavalry charge speed streaks, hoof dust puffs, shockwave rings).

static var _shared_proj_meshes: Dictionary = {} # kind -> {"flight": ArrayMesh, "stuck": ArrayMesh}
static var _shared_vfx_meshes: Dictionary = {}
static var _shared_vfx_textures: Dictionary = {}

var _projectiles_root: Node3D
var _vfx_root: Node3D

var _projectile_nodes: Dictionary = {} # projectile_id -> MeshInstance3D
var _proj_pool: Array[MeshInstance3D] = []
var _vfx_items: Array[Dictionary] = []
var _vfx_pools: Dictionary = {} # kind -> Array[{"node": MeshInstance3D, "mat": StandardMaterial3D}]

var _proj_meshes: Dictionary = {} # kind -> {"flight": ArrayMesh, "stuck": ArrayMesh}
var _proj_stuck: Dictionary = {} # projectile_id -> bool (mesh variant currently shown)
var _proj_settled: Dictionary = {} # projectile_id -> bool (stuck transform already finalized)

var _slash_mesh: QuadMesh
var _thrust_mesh: ArrayMesh
var _spark_mesh: QuadMesh
var _streak_mesh: QuadMesh
var _dust_mesh: QuadMesh
var _ring_mesh: TorusMesh

var _slash_arc_tex: ImageTexture
var _thrust_tex: ImageTexture
var _spark_tex: ImageTexture
var _streak_tex: ImageTexture
var _dust_tex: ImageTexture
var _initialized: bool = false
## Cinematics: drop gameplay-readability flourishes (block-spark rings).
var cinematic: bool = false


func _ready() -> void:
	ensure_initialized()


func ensure_initialized() -> void:
	if _initialized:
		return
	_initialized = true

	_projectiles_root = Node3D.new()
	_projectiles_root.name = "ProjectilesRoot"
	add_child(_projectiles_root)

	_vfx_root = Node3D.new()
	_vfx_root.name = "VFXRoot"
	add_child(_vfx_root)

	# Static-cached projectile models, textures & meshes across repeated battles / intro cuts
	if _shared_proj_meshes.is_empty():
		for kind in ["arrow", "bolt", "javelin", "throwing_axe"]:
			_shared_proj_meshes[kind] = ProjectileMeshes.build(kind)
	_proj_meshes = _shared_proj_meshes

	if _shared_vfx_textures.is_empty():
		_shared_vfx_textures["slash"] = _build_slash_arc_texture()
		_shared_vfx_textures["thrust"] = _build_thrust_texture()
		_shared_vfx_textures["spark"] = _build_spark_texture()
		_shared_vfx_textures["streak"] = _build_streak_texture()
		_shared_vfx_textures["dust"] = _build_dust_texture()
	_slash_arc_tex = _shared_vfx_textures["slash"] as ImageTexture
	_thrust_tex = _shared_vfx_textures["thrust"] as ImageTexture
	_spark_tex = _shared_vfx_textures["spark"] as ImageTexture
	_streak_tex = _shared_vfx_textures["streak"] as ImageTexture
	_dust_tex = _shared_vfx_textures["dust"] as ImageTexture

	if _shared_vfx_meshes.is_empty():
		var m_slash: QuadMesh = QuadMesh.new()
		m_slash.size = Vector2(2.35, 1.75)
		var m_spark: QuadMesh = QuadMesh.new()
		m_spark.size = Vector2(1.55, 1.55)
		var m_streak: QuadMesh = QuadMesh.new()
		m_streak.size = Vector2(2.6, 0.52)
		var m_dust: QuadMesh = QuadMesh.new()
		m_dust.size = Vector2(1.35, 1.15)
		var m_ring: TorusMesh = TorusMesh.new()
		m_ring.inner_radius = 0.88
		m_ring.outer_radius = 1.0
		m_ring.rings = 24
		m_ring.ring_segments = 6
		_shared_vfx_meshes = {
			"slash": m_slash,
			"thrust": _build_crossed_thrust_mesh(2.55, 0.74),
			"spark": m_spark,
			"streak": m_streak,
			"dust": m_dust,
			"ring": m_ring,
		}
	_slash_mesh = _shared_vfx_meshes["slash"] as QuadMesh
	_thrust_mesh = _shared_vfx_meshes["thrust"] as ArrayMesh
	_spark_mesh = _shared_vfx_meshes["spark"] as QuadMesh
	_streak_mesh = _shared_vfx_meshes["streak"] as QuadMesh
	_dust_mesh = _shared_vfx_meshes["dust"] as QuadMesh
	_ring_mesh = _shared_vfx_meshes["ring"] as TorusMesh


func get_ring_mesh() -> TorusMesh:
	ensure_initialized()
	return _ring_mesh


func clear_all() -> void:
	ensure_initialized()
	for pid_var in _projectile_nodes.keys():
		var pm: MeshInstance3D = _projectile_nodes[pid_var] as MeshInstance3D
		pm.visible = false
		_proj_pool.append(pm)
	_projectile_nodes.clear()
	_proj_stuck.clear()
	_proj_settled.clear()
	for item in _vfx_items:
		_release_vfx_slot(String(item["kind"]), item["node"] as MeshInstance3D, item["mat"] as StandardMaterial3D)
	_vfx_items.clear()


func _acquire_vfx_slot(kind: String, mesh: Mesh, tex: Texture2D, billboard: bool) -> Dictionary:
	var pool: Array = _vfx_pools.get(kind, []) as Array
	if not pool.is_empty():
		var rec: Dictionary = pool.pop_back() as Dictionary
		var n: MeshInstance3D = rec["node"] as MeshInstance3D
		n.visible = true
		return rec
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.mesh = mesh
	var mat: StandardMaterial3D = _make_vfx_mat(tex, Color.WHITE, billboard)
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_vfx_root.add_child(mi)
	return {"node": mi, "mat": mat}


func _release_vfx_slot(kind: String, node: MeshInstance3D, mat: StandardMaterial3D) -> void:
	node.visible = false
	if not _vfx_pools.has(kind):
		_vfx_pools[kind] = []
	var pool: Array = _vfx_pools[kind] as Array
	if pool.size() < 96:
		pool.append({"node": node, "mat": mat})
	else:
		_vfx_root.remove_child(node)
		node.queue_free()


func sync_projectiles(world: BattleWorld) -> void:
	ensure_initialized()
	var active_ids: Dictionary = {}
	for p in world.projectiles:
		active_ids[p.id] = true
		var mesh_inst: MeshInstance3D
		var is_new: bool = false
		if _projectile_nodes.has(p.id):
			mesh_inst = _projectile_nodes[p.id] as MeshInstance3D
		else:
			is_new = true
			if not _proj_pool.is_empty():
				mesh_inst = _proj_pool.pop_back() as MeshInstance3D
				mesh_inst.visible = true
			else:
				mesh_inst = MeshInstance3D.new()
				mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				_projectiles_root.add_child(mesh_inst)
			mesh_inst.mesh = _projectile_mesh(p.kind, p.stuck)
			_proj_stuck[p.id] = p.stuck
			_proj_settled.erase(p.id)
			_projectile_nodes[p.id] = mesh_inst

		var stuck_changed: bool = bool(_proj_stuck.get(p.id, false)) != p.stuck
		if stuck_changed:
			_proj_stuck[p.id] = p.stuck
			mesh_inst.mesh = _projectile_mesh(p.kind, p.stuck)
			_proj_settled.erase(p.id)

		if p.stuck and not is_new and not stuck_changed and _proj_settled.has(p.id):
			continue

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
		if p.stuck:
			_proj_settled[p.id] = true

	var to_remove: Array[int] = []
	for pid_var in _projectile_nodes.keys():
		var pid: int = int(pid_var)
		if not active_ids.has(pid):
			var dead_m: MeshInstance3D = _projectile_nodes[pid] as MeshInstance3D
			dead_m.visible = false
			if _proj_pool.size() < 260:
				_proj_pool.append(dead_m)
			else:
				_projectiles_root.remove_child(dead_m)
				dead_m.queue_free()
			to_remove.append(pid)
	for pid in to_remove:
		_projectile_nodes.erase(pid)
		_proj_stuck.erase(pid)
		_proj_settled.erase(pid)


func _projectile_mesh(kind: String, stuck: bool) -> Mesh:
	var set_d: Dictionary = (_proj_meshes.get(kind, _proj_meshes["bolt"])) as Dictionary
	return set_d["stuck" if stuck else "flight"] as Mesh


func spawn_slash(
	pos: Vector3,
	color: Color,
	scale_mult: float,
	dir_2d: Vector2 = Vector2.RIGHT,
	style: String = "slash"
) -> void:
	ensure_initialized()
	if _vfx_items.size() > 140:
		return
	var dir_n: Vector2 = dir_2d.normalized() if dir_2d.length_squared() > 0.001 else Vector2.RIGHT
	var yaw: float = atan2(dir_n.x, dir_n.y)

	if style == "block":
		if cinematic:
			return
		var slot_b: Dictionary = _acquire_vfx_slot("spark", _spark_mesh, _spark_tex, true)
		var mi_b: MeshInstance3D = slot_b["node"] as MeshInstance3D
		var mat_b: StandardMaterial3D = slot_b["mat"] as StandardMaterial3D
		mat_b.albedo_color = color
		mi_b.position = pos
		mi_b.rotation = Vector3.ZERO
		mi_b.scale = Vector3.ONE * (scale_mult * 0.72)
		_vfx_items.append({
			"node": mi_b,
			"mat": mat_b,
			"kind": "spark",
			"age": 0.0,
			"life": 0.22,
			"start_scale": scale_mult,
		})
		return

	if style == "thrust":
		var slot_t: Dictionary = _acquire_vfx_slot("thrust", _thrust_mesh, _thrust_tex, false)
		var mi_t: MeshInstance3D = slot_t["node"] as MeshInstance3D
		var mat_t: StandardMaterial3D = slot_t["mat"] as StandardMaterial3D
		mat_t.albedo_color = color
		mi_t.position = pos - Vector3(dir_n.x * 0.45, 0.0, dir_n.y * 0.45)
		mi_t.rotation = Vector3(0.0, yaw, 0.0)
		mi_t.scale = Vector3(scale_mult * 0.85, scale_mult * 0.85, scale_mult * 0.65)
		_vfx_items.append({
			"node": mi_t,
			"mat": mat_t,
			"kind": "thrust",
			"age": 0.0,
			"life": 0.22,
			"start_scale": scale_mult,
			"dir3": Vector3(dir_n.x, 0.0, dir_n.y),
		})
		return

	# Sweeping 3D crescent blade arc ("slash" / "cleave"), readable from both high RTS & close angles
	var slot_s: Dictionary = _acquire_vfx_slot("slash", _slash_mesh, _slash_arc_tex, false)
	var mi: MeshInstance3D = slot_s["node"] as MeshInstance3D
	var mat: StandardMaterial3D = slot_s["mat"] as StandardMaterial3D
	mat.albedo_color = color
	mi.position = pos
	var roll_sign: float = -1.0 if ((int(pos.x * 13.0 + pos.z * 7.0) & 1) == 0) else 1.0
	var start_yaw: float = yaw - roll_sign * 0.55
	mi.rotation = Vector3(-0.78, start_yaw, roll_sign * 0.32)
	var sc0: float = scale_mult * (1.28 if style == "cleave" else 0.96)
	mi.scale = Vector3.ONE * sc0
	_vfx_items.append({
		"node": mi,
		"mat": mat,
		"kind": "slash",
		"age": 0.0,
		"life": 0.25 if style == "cleave" else 0.22,
		"start_scale": sc0,
		"base_pitch": -0.78,
		"start_yaw": start_yaw,
		"sweep_yaw": roll_sign * 1.15,
		"base_roll": roll_sign * 0.32,
	})


func spawn_charge_streak(pos: Vector3, dir_2d: Vector2, color: Color, scale_mult: float = 1.0) -> void:
	## Fast wind/lance speed streak behind galloping cavalry or bursting forward on charge impact.
	ensure_initialized()
	if _vfx_items.size() > 155:
		return
	var dir_n: Vector2 = dir_2d.normalized() if dir_2d.length_squared() > 0.001 else Vector2.RIGHT
	var yaw: float = atan2(dir_n.x, dir_n.y)
	var slot: Dictionary = _acquire_vfx_slot("streak", _streak_mesh, _streak_tex, false)
	var mi: MeshInstance3D = slot["node"] as MeshInstance3D
	var mat: StandardMaterial3D = slot["mat"] as StandardMaterial3D
	mat.albedo_color = color
	mi.position = pos
	mi.rotation = Vector3(-PI * 0.44, yaw - PI * 0.5, 0.0)
	mi.scale = Vector3(scale_mult, scale_mult * 0.85, scale_mult)
	_vfx_items.append({
		"node": mi,
		"mat": mat,
		"kind": "streak",
		"age": 0.0,
		"life": 0.24,
		"start_scale": scale_mult,
		"dir3": Vector3(dir_n.x, 0.0, dir_n.y),
	})


func spawn_dust_puff(pos: Vector3, scale_mult: float, puff_color: Color = Color(0.68, 0.62, 0.50, 0.55)) -> void:
	ensure_initialized()
	if _vfx_items.size() > 165:
		return
	var slot: Dictionary = _acquire_vfx_slot("dust", _dust_mesh, _dust_tex, true)
	var mi: MeshInstance3D = slot["node"] as MeshInstance3D
	var mat: StandardMaterial3D = slot["mat"] as StandardMaterial3D
	mat.albedo_color = puff_color
	mi.position = pos
	mi.rotation = Vector3.ZERO
	mi.scale = Vector3.ONE * scale_mult
	_vfx_items.append({
		"node": mi,
		"mat": mat,
		"kind": "dust",
		"age": 0.0,
		"life": 0.52,
		"start_scale": scale_mult,
		"start_alpha": puff_color.a,
	})


func spawn_ground_ring(pos: Vector3, color: Color, max_radius: float, life: float) -> void:
	ensure_initialized()
	if _vfx_items.size() > 155:
		return
	var slot: Dictionary = _acquire_vfx_slot("ring", _ring_mesh, null, false)
	var mi: MeshInstance3D = slot["node"] as MeshInstance3D
	var mat: StandardMaterial3D = slot["mat"] as StandardMaterial3D
	mat.albedo_color = color
	mi.position = pos
	mi.rotation = Vector3.ZERO
	mi.scale = Vector3(0.6, 0.2, 0.6)
	_vfx_items.append({
		"node": mi,
		"mat": mat,
		"kind": "ring",
		"age": 0.0,
		"life": life,
		"max_radius": max_radius,
	})


func update_vfx(delta: float) -> void:
	var kept: Array[Dictionary] = []
	for item in _vfx_items:
		var age: float = float(item["age"]) + delta
		var life: float = float(item["life"])
		var node: MeshInstance3D = item["node"] as MeshInstance3D
		var mat: StandardMaterial3D = item["mat"] as StandardMaterial3D
		var kind: String = String(item["kind"])
		if age >= life:
			_release_vfx_slot(kind, node, mat)
			continue
		item["age"] = age
		var t: float = age / life
		var ease_out: float = 1.0 - pow(1.0 - t, 2.2)

		if kind == "slash":
			var sc: float = float(item["start_scale"]) * (0.85 + ease_out * 0.52)
			node.scale = Vector3(sc, sc * (1.0 - t * 0.22), sc)
			node.rotation = Vector3(
				float(item["base_pitch"]),
				float(item["start_yaw"]) + float(item["sweep_yaw"]) * ease_out,
				float(item["base_roll"])
			)
			mat.albedo_color.a = clampf((1.0 - t * t) * 0.96, 0.0, 1.0)
		elif kind == "thrust":
			var d3: Vector3 = item["dir3"] as Vector3
			var sc_t: float = float(item["start_scale"])
			node.position += d3 * (delta * 7.5 * (1.0 - t * 0.5))
			node.scale = Vector3(sc_t * (1.0 - t * 0.28), sc_t * (1.0 - t * 0.28), sc_t * (0.75 + ease_out * 0.72))
			mat.albedo_color.a = clampf((1.0 - t) * 0.98, 0.0, 1.0)
		elif kind == "spark":
			var sc_s: float = float(item["start_scale"]) * (0.65 + ease_out * 0.92)
			node.scale = Vector3.ONE * sc_s
			mat.albedo_color.a = clampf((1.0 - t * t) * 0.98, 0.0, 1.0)
		elif kind == "streak":
			var d3s: Vector3 = item["dir3"] as Vector3
			var sc_k: float = float(item["start_scale"])
			node.position += d3s * (delta * 5.2)
			node.scale = Vector3(sc_k * (0.9 + ease_out * 0.65), sc_k * (0.85 - t * 0.4), sc_k)
			mat.albedo_color.a = clampf((1.0 - t) * 0.78, 0.0, 1.0)
		elif kind == "dust":
			node.position.y += delta * 1.15
			var sc_d: float = float(item["start_scale"]) * (0.85 + t * 1.35)
			node.scale = Vector3.ONE * sc_d
			mat.albedo_color.a = float(item.get("start_alpha", 0.55)) * pow(1.0 - t, 1.35)
		elif kind == "ring":
			var r: float = lerpf(0.7, float(item["max_radius"]), 1.0 - pow(1.0 - t, 2.0))
			node.scale = Vector3(r, 0.25, r)
			mat.albedo_color.a = 0.9 * (1.0 - t)

		kept.append(item)
	_vfx_items = kept


func _make_vfx_mat(tex: Texture2D, color: Color, billboard: bool) -> StandardMaterial3D:
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	if tex != null:
		mat.albedo_texture = tex
	mat.albedo_color = color
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.no_depth_test = false
	if billboard:
		mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		mat.billboard_keep_scale = true
	return mat


static func _build_crossed_thrust_mesh(length: float, width: float) -> ArrayMesh:
	## Two crossed quads along +Z so spear/lance thrusts are crisp from both overhead & low RTS angles.
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hw: float = width * 0.5
	var z0: float = 0.0
	var z1: float = length

	# Horizontal plane (visible from overhead RTS camera)
	_add_quad(st, Vector3(-hw, 0.0, z0), Vector3(hw, 0.0, z0), Vector3(hw, 0.0, z1), Vector3(-hw, 0.0, z1))
	# Vertical plane (visible from low side camera)
	_add_quad(st, Vector3(0.0, -hw, z0), Vector3(0.0, hw, z0), Vector3(0.0, hw, z1), Vector3(0.0, -hw, z1))
	return st.commit()


static func _add_quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	st.set_uv(Vector2(0.0, 0.0))
	st.add_vertex(a)
	st.set_uv(Vector2(1.0, 0.0))
	st.add_vertex(b)
	st.set_uv(Vector2(1.0, 1.0))
	st.add_vertex(c)
	st.set_uv(Vector2(0.0, 0.0))
	st.add_vertex(a)
	st.set_uv(Vector2(1.0, 1.0))
	st.add_vertex(c)
	st.set_uv(Vector2(0.0, 1.0))
	st.add_vertex(d)


static func _build_slash_arc_texture() -> ImageTexture:
	## Painterly crescent sword-arc texture (bright white core + tapered razor tips).
	const SZ: int = 64
	var img: Image = Image.create(SZ, SZ, false, Image.FORMAT_RGBA8)
	for py in range(SZ):
		var v: float = (float(py) + 0.5) / float(SZ) * 2.0 - 1.0
		for px in range(SZ):
			var u: float = (float(px) + 0.5) / float(SZ) * 2.0 - 1.0
			# Upper crescent arc centered slightly below origin
			var dx: float = u
			var dy: float = v + 0.35
			var r: float = sqrt(dx * dx + dy * dy)
			# Focus arc on top half (v < 0.35)
			var ang_top: float = atan2(-dy, dx) # 0..PI across top
			if ang_top < 0.12 or ang_top > PI - 0.12:
				img.set_pixel(px, py, Color(1.0, 1.0, 1.0, 0.0))
				continue
			var arch_t: float = sin(clampf((ang_top - 0.12) / (PI - 0.24), 0.0, 1.0) * PI)
			var target_r: float = 0.84
			var half_thick: float = 0.06 + arch_t * 0.22
			var dr: float = absf(r - target_r)
			var a: float = clampf(1.0 - dr / maxf(0.02, half_thick), 0.0, 1.0)
			a = pow(a, 1.25) * pow(arch_t, 0.65)
			# Brighter leading outer edge
			var edge_bright: float = clampf(0.75 + (r - target_r) * 1.4, 0.65, 1.0)
			img.set_pixel(px, py, Color(edge_bright, edge_bright, edge_bright, a))
	return ImageTexture.create_from_image(img)


static func _build_thrust_texture() -> ImageTexture:
	## Sharp tapered lance/spear thrust flash (v=0 base -> v=1 spear tip).
	const SZ: int = 64
	var img: Image = Image.create(SZ, SZ, false, Image.FORMAT_RGBA8)
	for py in range(SZ):
		var v: float = (float(py) + 0.5) / float(SZ) # 0=tail, 1=tip
		# Taper width: narrow tail, sharpest bright tip at v~0.82, pointed end at v=1.0
		var profile: float = sin(pow(v, 0.72) * PI)
		var half_w: float = 0.05 + profile * 0.36
		for px in range(SZ):
			var u: float = absf((float(px) + 0.5) / float(SZ) * 2.0 - 1.0)
			var a: float = clampf(1.0 - u / maxf(0.02, half_w), 0.0, 1.0)
			a = pow(a, 1.3) * clampf(v * 2.4, 0.0, 1.0) * clampf((1.0 - v) * 5.0 + 0.2, 0.0, 1.0)
			var core: float = clampf(0.78 + (1.0 - u / maxf(0.02, half_w)) * 0.22, 0.72, 1.0)
			img.set_pixel(px, py, Color(core, core, core, a))
	return ImageTexture.create_from_image(img)


static func _build_spark_texture() -> ImageTexture:
	## Crisp 6-ray metallic shield-block star flash with subtle ring.
	const SZ: int = 64
	var img: Image = Image.create(SZ, SZ, false, Image.FORMAT_RGBA8)
	for py in range(SZ):
		var v: float = (float(py) + 0.5) / float(SZ) * 2.0 - 1.0
		for px in range(SZ):
			var u: float = (float(px) + 0.5) / float(SZ) * 2.0 - 1.0
			var r: float = sqrt(u * u + v * v)
			var ang: float = atan2(v, u)
			var rays: float = pow(absf(cos(ang * 3.0)), 6.0) * clampf(1.0 - r * 1.05, 0.0, 1.0)
			var core: float = clampf(1.0 - r * 2.3, 0.0, 1.0)
			var ring: float = clampf(1.0 - absf(r - 0.58) * 9.0, 0.0, 1.0) * 0.65
			var a: float = clampf(maxf(core, maxf(rays, ring)), 0.0, 1.0)
			img.set_pixel(px, py, Color(1.0, 1.0, 1.0, a))
	return ImageTexture.create_from_image(img)


static func _build_streak_texture() -> ImageTexture:
	## Tapered speed/wind ribbon for galloping cavalry charge trails.
	const SZ: int = 64
	var img: Image = Image.create(SZ, SZ, false, Image.FORMAT_RGBA8)
	for py in range(SZ):
		var v: float = absf((float(py) + 0.5) / float(SZ) * 2.0 - 1.0)
		for px in range(SZ):
			var u: float = (float(px) + 0.5) / float(SZ)
			var along: float = sin(u * PI)
			var across: float = clampf(1.0 - v / maxf(0.06, along * 0.68), 0.0, 1.0)
			var a: float = pow(across, 1.5) * along
			img.set_pixel(px, py, Color(1.0, 1.0, 1.0, a))
	return ImageTexture.create_from_image(img)


static func _build_dust_texture() -> ImageTexture:
	## Soft painterly multi-lobe cloud puff for hoof dust (replaces hard low-poly heptagon spheres).
	const SZ: int = 64
	var img: Image = Image.create(SZ, SZ, false, Image.FORMAT_RGBA8)
	var lobes: Array[Vector3] = [
		Vector3(0.0, 0.05, 0.58),
		Vector3(-0.28, 0.14, 0.44),
		Vector3(0.30, 0.12, 0.46),
		Vector3(-0.12, -0.18, 0.42),
		Vector3(0.16, -0.15, 0.40),
	]
	for py in range(SZ):
		var v: float = (float(py) + 0.5) / float(SZ) * 2.0 - 1.0
		for px in range(SZ):
			var u: float = (float(px) + 0.5) / float(SZ) * 2.0 - 1.0
			var a: float = 0.0
			for lb in lobes:
				var dx: float = u - lb.x
				var dy: float = v - lb.y
				var d: float = sqrt(dx * dx + dy * dy) / lb.z
				if d < 1.0:
					var w: float = pow(1.0 - d * d, 1.8)
					a = maxf(a, w)
			var shade: float = clampf(0.86 - v * 0.14, 0.72, 1.0)
			img.set_pixel(px, py, Color(shade, shade, shade, clampf(a * 0.92, 0.0, 1.0)))
	return ImageTexture.create_from_image(img)
