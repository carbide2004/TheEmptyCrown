class_name GroundMarkerKit
extends RefCounted
## Painted ground markers (selection rings, route lines, formation slot dabs, facing arrows).
## Everything is built as terrain-hugging ImmediateMesh strips textured with hand-brushed
## alpha textures (tools/gen_ui_textures.py) instead of glowing primitive meshes, so markers
## read like ink/chalk on a campaign map rather than plastic gizmos.

const TEX_STROKE: String = "res://assets/ui/marker_stroke.png"
const TEX_CHEVRON: String = "res://assets/ui/marker_chevron.png"
const TEX_BLOB: String = "res://assets/ui/marker_blob.png"
const TEX_ARROW: String = "res://assets/ui/marker_arrow.png"

# Marker pigments: chalk/parchment for movement, ochre for selection, red ochre for attacks.
const COLOR_MOVE: Color = Color(0.93, 0.87, 0.70, 0.85)
const COLOR_ATTACK: Color = Color(0.80, 0.32, 0.22, 0.88)
const COLOR_SELECT: Color = Color(0.90, 0.74, 0.40, 0.88)
const COLOR_PREVIEW: Color = Color(0.94, 0.88, 0.70, 0.72)

static var _flat_ring: ArrayMesh = null


static func make_material(tex_path: String, color: Color, priority: int = 0) -> StandardMaterial3D:
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_texture = ViewAssetUtils.load_texture(tex_path)
	mat.albedo_color = color
	mat.texture_repeat = true
	mat.render_priority = priority
	return mat


static func make_instance(parent: Node, node_name: String) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = ImmediateMesh.new()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


## Terrain-hugging brushed ring. height_fn: Callable(x: float, z: float) -> float.
static func add_ring(im: ImmediateMesh, mat: Material, center: Vector2, radius: float, width: float, height_fn: Callable, lift: float = 0.12) -> void:
	var segs: int = clampi(int(radius * 7.0), 24, 72)
	var circ: float = TAU * radius
	var tiles: float = maxf(1.0, roundf(circ / 8.0))
	im.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP, mat)
	for i in range(segs + 1):
		var t: float = float(i) / float(segs)
		var ang: float = t * TAU
		var d: Vector2 = Vector2(cos(ang), sin(ang))
		var pin: Vector2 = center + d * (radius - width * 0.5)
		var pout: Vector2 = center + d * (radius + width * 0.5)
		im.surface_set_uv(Vector2(t * tiles, 0.0))
		im.surface_add_vertex(Vector3(pin.x, float(height_fn.call(pin.x, pin.y)) + lift, pin.y))
		im.surface_set_uv(Vector2(t * tiles, 1.0))
		im.surface_add_vertex(Vector3(pout.x, float(height_fn.call(pout.x, pout.y)) + lift, pout.y))
	im.surface_end()


## Terrain-hugging ribbon along a polyline. U advances by distance / tile_len (texture repeats).
static func add_ribbon(im: ImmediateMesh, mat: Material, pts: Array[Vector2], width: float, tile_len: float, height_fn: Callable, lift: float = 0.14, step: float = 1.5, u_offset: float = 0.0) -> void:
	if pts.size() < 2:
		return
	# Resample so the strip follows the terrain between sparse waypoints.
	var samples: Array[Vector2] = [pts[0]]
	for i in range(pts.size() - 1):
		var a: Vector2 = pts[i]
		var b: Vector2 = pts[i + 1]
		var n: int = maxi(1, int(ceil(a.distance_to(b) / step)))
		for k in range(1, n + 1):
			samples.append(a.lerp(b, float(k) / float(n)))
	im.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP, mat)
	var dist: float = 0.0
	for i in range(samples.size()):
		var p: Vector2 = samples[i]
		var tan_v: Vector2
		if i == 0:
			tan_v = samples[1] - samples[0]
		elif i == samples.size() - 1:
			tan_v = samples[i] - samples[i - 1]
		else:
			tan_v = samples[i + 1] - samples[i - 1]
		tan_v = tan_v.normalized() if tan_v.length_squared() > 0.0001 else Vector2(1.0, 0.0)
		if i > 0:
			dist += p.distance_to(samples[i - 1])
		var side: Vector2 = Vector2(-tan_v.y, tan_v.x) * (width * 0.5)
		var l: Vector2 = p + side
		var r: Vector2 = p - side
		var u: float = u_offset + dist / maxf(0.01, tile_len)
		im.surface_set_uv(Vector2(u, 0.0))
		im.surface_add_vertex(Vector3(l.x, float(height_fn.call(l.x, l.y)) + lift, l.y))
		im.surface_set_uv(Vector2(u, 1.0))
		im.surface_add_vertex(Vector3(r.x, float(height_fn.call(r.x, r.y)) + lift, r.y))
	im.surface_end()


## One textured quad per point (e.g. formation slot dabs). Points are 3D ground positions.
static func add_dabs(im: ImmediateMesh, mat: Material, pts: PackedVector3Array, size: float) -> void:
	if pts.is_empty():
		return
	var h: float = size * 0.5
	im.surface_begin(Mesh.PRIMITIVE_TRIANGLES, mat)
	for p in pts:
		var c00: Vector3 = p + Vector3(-h, 0.0, -h)
		var c10: Vector3 = p + Vector3(h, 0.0, -h)
		var c01: Vector3 = p + Vector3(-h, 0.0, h)
		var c11: Vector3 = p + Vector3(h, 0.0, h)
		for v in [[c00, Vector2(0, 0)], [c10, Vector2(1, 0)], [c11, Vector2(1, 1)], [c00, Vector2(0, 0)], [c11, Vector2(1, 1)], [c01, Vector2(0, 1)]]:
			im.surface_set_uv(v[1] as Vector2)
			im.surface_add_vertex(v[0] as Vector3)
	im.surface_end()


## Shared flat unit-radius brushed ring (for small markers on flat-ish ground; scale the instance).
static func flat_ring_mesh() -> ArrayMesh:
	if _flat_ring != null:
		return _flat_ring
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var segs: int = 40
	var w: float = 0.16
	for i in range(segs):
		var t0: float = float(i) / float(segs)
		var t1: float = float(i + 1) / float(segs)
		var d0: Vector2 = Vector2(cos(t0 * TAU), sin(t0 * TAU))
		var d1: Vector2 = Vector2(cos(t1 * TAU), sin(t1 * TAU))
		var a: Vector3 = Vector3(d0.x * (1.0 - w), 0.0, d0.y * (1.0 - w))
		var b: Vector3 = Vector3(d0.x * (1.0 + w), 0.0, d0.y * (1.0 + w))
		var c: Vector3 = Vector3(d1.x * (1.0 - w), 0.0, d1.y * (1.0 - w))
		var d: Vector3 = Vector3(d1.x * (1.0 + w), 0.0, d1.y * (1.0 + w))
		var u0: float = t0 * 3.0
		var u1: float = t1 * 3.0
		for v in [[a, Vector2(u0, 0)], [b, Vector2(u0, 1)], [d, Vector2(u1, 1)], [a, Vector2(u0, 0)], [d, Vector2(u1, 1)], [c, Vector2(u1, 0)]]:
			st.set_uv(v[1] as Vector2)
			st.add_vertex(v[0] as Vector3)
	_flat_ring = st.commit()
	return _flat_ring
