class_name BattleVfxView
extends Node3D
## Visual layer for 3D ballistic projectiles (bolts, arrows, spinning axes, javelins)
## and lightweight procedural battle VFX (slash arcs, hoof dust puffs, ground shockwave rings).

var _projectiles_root: Node3D
var _vfx_root: Node3D

var _projectile_nodes: Dictionary = {} # projectile_id -> MeshInstance3D
var _vfx_items: Array[Dictionary] = []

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
var _initialized: bool = false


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

	# Slash arc, hoof dust & ground shockwave ring meshes
	_slash_mesh = QuadMesh.new()
	_slash_mesh.size = Vector2(1.4, 0.38)
	_dust_mesh = SphereMesh.new()
	_dust_mesh.radius = 0.45
	_dust_mesh.height = 0.75
	_dust_mesh.radial_segments = 7
	_dust_mesh.rings = 4

	_ring_mesh = TorusMesh.new()
	_ring_mesh.inner_radius = 0.88
	_ring_mesh.outer_radius = 1.0
	_ring_mesh.rings = 24
	_ring_mesh.ring_segments = 6


func get_ring_mesh() -> TorusMesh:
	ensure_initialized()
	return _ring_mesh


func clear_all() -> void:
	ensure_initialized()
	for root_n in [_projectiles_root, _vfx_root]:
		for ch in root_n.get_children():
			ch.queue_free()
	_projectile_nodes.clear()
	_vfx_items.clear()


func sync_projectiles(world: BattleWorld) -> void:
	ensure_initialized()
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


func spawn_slash(pos: Vector3, color: Color, scale_mult: float) -> void:
	ensure_initialized()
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


func spawn_dust_puff(pos: Vector3, scale_mult: float, puff_color: Color = Color(0.68, 0.62, 0.50, 0.55)) -> void:
	ensure_initialized()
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


func spawn_ground_ring(pos: Vector3, color: Color, max_radius: float, life: float) -> void:
	ensure_initialized()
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


func update_vfx(delta: float) -> void:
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
