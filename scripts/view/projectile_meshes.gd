class_name ProjectileMeshes
extends RefCounted
## Procedural multi-part projectile models for the battle view (view layer only).
## Local frame: +Y is the flight direction (tip), the Y-Z plane is the vertical tumble plane used by
## BattleVfxView for spinning throwing axes, origin = projectile position.
## Each kind has a "flight" mesh (with a faint additive motion trail) and a "stuck" mesh (no trail).

const IRON_DARK: Color = Color(0.27, 0.28, 0.30)
const IRON: Color = Color(0.46, 0.47, 0.49)
const IRON_EDGE: Color = Color(0.90, 0.91, 0.92)
const LEATHER: Color = Color(0.30, 0.19, 0.11)
const SINEW: Color = Color(0.20, 0.15, 0.11)

static var _mats: Dictionary = {}


## Returns {"flight": ArrayMesh, "stuck": ArrayMesh} for a projectile kind ("arrow", "bolt", "javelin", "throwing_axe").
static func build(kind: String) -> Dictionary:
	match kind:
		"arrow":
			return _build_arrow()
		"javelin":
			return _build_javelin()
		"throwing_axe":
			return _build_axe()
	return _build_bolt()


# -------------------------------------------------------------------------
# Kinds
# -------------------------------------------------------------------------

static func _build_arrow() -> Dictionary:
	var wood: SurfaceTool = _begin()
	var iron: SurfaceTool = _begin()
	var feather: SurfaceTool = _begin()
	var shaft: Color = Color(0.70, 0.57, 0.38)
	_loft(wood, [Vector3(-0.47, 0.013, 0.013), Vector3(0.0, 0.0145, 0.0145), Vector3(0.40, 0.013, 0.013)], [shaft, shaft.lightened(0.06), shaft], 6, true)
	# Horn nock with the string slot, sinew bindings at both ends of the fletching
	_loft(wood, [Vector3(-0.505, 0.010, 0.010), Vector3(-0.49, 0.017, 0.017), Vector3(-0.47, 0.015, 0.015)], [SINEW, SINEW, SINEW], 6, true)
	_loft(wood, [Vector3(-0.455, 0.0165, 0.0165), Vector3(-0.44, 0.0165, 0.0165)], [SINEW, SINEW], 6, true)
	_loft(wood, [Vector3(-0.255, 0.0165, 0.0165), Vector3(-0.24, 0.0165, 0.0165)], [SINEW, SINEW], 6, true)
	# Three shield-cut fletchings; the cock feather is dyed red
	var goose: Color = Color(0.88, 0.86, 0.80)
	var cock: Color = Color(0.66, 0.17, 0.12)
	for i in range(3):
		var ang: float = float(i) * TAU / 3.0 + PI * 0.5
		_vane(feather, ang, -0.445, -0.25, 0.012, 0.052, cock if i == 0 else goose)
	# Socketed broadhead with swept barbs
	_loft(iron, [Vector3(0.385, 0.016, 0.016), Vector3(0.43, 0.012, 0.012)], [IRON_DARK, IRON_DARK], 6, true)
	_loft(iron, [Vector3(0.405, 0.004, 0.004), Vector3(0.425, 0.060, 0.010), Vector3(0.45, 0.040, 0.010), Vector3(0.56, 0.0, 0.0)],
		[IRON, IRON_EDGE, IRON_EDGE, IRON_EDGE], 4, false)
	return _finish([[wood, "wood"], [iron, "iron"], [feather, "feather"]], -0.50, 2.6, 0.045)


static func _build_bolt() -> Dictionary:
	var wood: SurfaceTool = _begin()
	var iron: SurfaceTool = _begin()
	var feather: SurfaceTool = _begin()
	var oak: Color = Color(0.52, 0.37, 0.23)
	_loft(wood, [Vector3(-0.31, 0.019, 0.019), Vector3(-0.05, 0.024, 0.024), Vector3(0.24, 0.021, 0.021)], [oak, oak.lightened(0.08), oak], 6, true)
	_loft(wood, [Vector3(-0.33, 0.012, 0.012), Vector3(-0.31, 0.020, 0.020)], [SINEW, SINEW], 6, true)
	# Stiff parchment/leather vanes (two, crossbow-style, plus a short guide vane)
	var vane_c: Color = Color(0.76, 0.62, 0.42)
	for i in range(3):
		_vane(feather, float(i) * TAU / 3.0 + PI * 0.5, -0.31, -0.18, 0.018, 0.040, vane_c.darkened(0.25) if i == 0 else vane_c)
	# Heavy square quarrel head: socket, collar ring, pyramidal armour-piercing point
	_loft(iron, [Vector3(0.22, 0.025, 0.025), Vector3(0.29, 0.024, 0.024)], [IRON_DARK, IRON_DARK], 6, true)
	_loft(iron, [Vector3(0.275, 0.029, 0.029), Vector3(0.29, 0.029, 0.029)], [IRON, IRON], 6, true)
	_loft(iron, [Vector3(0.285, 0.020, 0.020), Vector3(0.31, 0.034, 0.034), Vector3(0.40, 0.0, 0.0)], [IRON, IRON_EDGE, IRON_EDGE], 4, false)
	return _finish([[wood, "wood"], [iron, "iron"], [feather, "feather"]], -0.33, 1.9, 0.055)


static func _build_javelin() -> Dictionary:
	var wood: SurfaceTool = _begin()
	var iron: SurfaceTool = _begin()
	var ash: Color = Color(0.68, 0.55, 0.36)
	_loft(wood, [Vector3(-0.86, 0.017, 0.017), Vector3(0.0, 0.023, 0.023), Vector3(0.62, 0.021, 0.021)], [ash.darkened(0.08), ash, ash.lightened(0.05)], 7, true)
	# Leather grip wrap with raised turns at the balance point, plus a throwing-thong loop
	for k in range(6):
		var y0: float = -0.08 + float(k) * 0.04
		_loft(wood, [Vector3(y0, 0.0265, 0.0265), Vector3(y0 + 0.03, 0.0275, 0.0275), Vector3(y0 + 0.04, 0.025, 0.025)], [LEATHER, LEATHER.lightened(0.12), LEATHER], 7, true)
	_loft(wood, [Vector3(0.18, 0.030, 0.030), Vector3(0.20, 0.030, 0.030)], [LEATHER.darkened(0.2), LEATHER.darkened(0.2)], 7, true)
	# Iron butt spike
	_loft(iron, [Vector3(-0.92, 0.0, 0.0), Vector3(-0.88, 0.016, 0.016), Vector3(-0.85, 0.019, 0.019)], [IRON_DARK, IRON, IRON_DARK], 6, false)
	# Long socket with two ferrule rings, then a leaf-shaped blade with a raised midrib
	_loft(iron, [Vector3(0.58, 0.025, 0.025), Vector3(0.70, 0.018, 0.018)], [IRON_DARK, IRON], 7, true)
	_loft(iron, [Vector3(0.595, 0.029, 0.029), Vector3(0.61, 0.029, 0.029)], [IRON, IRON], 7, true)
	_loft(iron, [Vector3(0.655, 0.024, 0.024), Vector3(0.67, 0.024, 0.024)], [IRON, IRON], 7, true)
	_loft(iron, [Vector3(0.69, 0.016, 0.012), Vector3(0.76, 0.056, 0.012), Vector3(0.84, 0.050, 0.011), Vector3(0.93, 0.020, 0.008), Vector3(1.0, 0.0, 0.0)],
		[IRON, IRON_EDGE, IRON_EDGE, IRON_EDGE, IRON_EDGE], 4, false)
	return _finish([[wood, "wood"], [iron, "iron"]], -0.92, 1.8, 0.06)


static func _build_axe() -> Dictionary:
	var wood: SurfaceTool = _begin()
	var iron: SurfaceTool = _begin()
	var haft: Color = Color(0.50, 0.33, 0.20)
	# Slightly curved-looking haft (swells under the head), leather-wrapped grip and a knob
	_loft(wood, [Vector3(-0.32, 0.024, 0.024), Vector3(-0.10, 0.020, 0.020), Vector3(0.18, 0.023, 0.023), Vector3(0.32, 0.021, 0.021)],
		[haft.darkened(0.1), haft, haft.lightened(0.06), haft], 7, true)
	for k in range(4):
		var y0: float = -0.30 + float(k) * 0.035
		_loft(wood, [Vector3(y0, 0.027, 0.027), Vector3(y0 + 0.026, 0.028, 0.028), Vector3(y0 + 0.035, 0.026, 0.026)], [LEATHER, LEATHER.lightened(0.1), LEATHER], 7, true)
	_loft(wood, [Vector3(-0.345, 0.018, 0.018), Vector3(-0.33, 0.030, 0.030), Vector3(-0.315, 0.026, 0.026)], [LEATHER.darkened(0.2), LEATHER, LEATHER], 7, true)
	# Socket collar around the haft
	_loft(iron, [Vector3(0.15, 0.034, 0.034), Vector3(0.18, 0.031, 0.031), Vector3(0.27, 0.031, 0.031), Vector3(0.30, 0.035, 0.035)], [IRON, IRON_DARK, IRON_DARK, IRON], 8, false)
	# Bearded blade (Y-Z plane, cutting edge toward +Z), thick at the neck, thinning toward the edge
	var blade: PackedVector2Array = PackedVector2Array([
		Vector2(0.025, 0.285), Vector2(0.09, 0.290), Vector2(0.16, 0.330), Vector2(0.205, 0.360), Vector2(0.232, 0.338),
		Vector2(0.250, 0.270), Vector2(0.252, 0.190), Vector2(0.240, 0.110), Vector2(0.215, 0.045), Vector2(0.188, 0.030),
		Vector2(0.170, 0.070), Vector2(0.130, 0.140), Vector2(0.075, 0.170), Vector2(0.025, 0.175)])
	_extrude(iron, blade, 0.020, 0.006, 0.17, 0.235)
	# Back spur (poll) behind the eye
	var spur: PackedVector2Array = PackedVector2Array([
		Vector2(-0.028, 0.270), Vector2(-0.075, 0.250), Vector2(-0.085, 0.225), Vector2(-0.070, 0.205), Vector2(-0.028, 0.190)])
	_extrude(iron, spur, 0.018, 0.012, 1.0, 1.0)
	return _finish([[wood, "wood"], [iron, "iron"]], 0.0, 0.0, 0.0)


# -------------------------------------------------------------------------
# Geometry helpers
# -------------------------------------------------------------------------

static func _begin() -> SurfaceTool:
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	return st


## Lofts a closed tube along +Y. Each station is (y, radius_z, radius_x); a zero radius closes the end to a point.
## `sides` = 4 gives a diamond cross-section (blades, quarrel heads). Smooth tubes use radial normals,
## faceted ones use face normals.
static func _loft(st: SurfaceTool, stations: Array, colors: Array, sides: int, smooth: bool) -> void:
	for i in range(stations.size() - 1):
		var s0: Vector3 = stations[i] as Vector3
		var s1: Vector3 = stations[i + 1] as Vector3
		var c0: Color = colors[i] as Color
		var c1: Color = colors[i + 1] as Color
		for j in range(sides):
			var a0: float = TAU * float(j) / float(sides)
			var a1: float = TAU * float(j + 1) / float(sides)
			var p00: Vector3 = Vector3(cos(a0) * s0.z, s0.x, sin(a0) * s0.y)
			var p01: Vector3 = Vector3(cos(a1) * s0.z, s0.x, sin(a1) * s0.y)
			var p10: Vector3 = Vector3(cos(a0) * s1.z, s1.x, sin(a0) * s1.y)
			var p11: Vector3 = Vector3(cos(a1) * s1.z, s1.x, sin(a1) * s1.y)
			var am: float = (a0 + a1) * 0.5
			var outward: Vector3 = Vector3(cos(am), 0.0, sin(am))
			var n00: Vector3 = Vector3(cos(a0), 0.0, sin(a0))
			var n01: Vector3 = Vector3(cos(a1), 0.0, sin(a1))
			if smooth:
				_tri(st, p00, p01, p11, outward, [n00, n01, n01], [c0, c0, c1])
				_tri(st, p00, p11, p10, outward, [n00, n01, n00], [c0, c1, c1])
			else:
				_tri(st, p00, p01, p11, outward, [], [c0, c0, c1])
				_tri(st, p00, p11, p10, outward, [], [c0, c1, c1])
		# Flat caps where a station ends with a non-zero radius
		if i == 0 and s0.y > 0.0:
			_cap(st, s0, sides, -1.0, c0)
		if i == stations.size() - 2 and s1.y > 0.0:
			_cap(st, s1, sides, 1.0, c1)


static func _cap(st: SurfaceTool, s: Vector3, sides: int, dir: float, c: Color) -> void:
	var center: Vector3 = Vector3(0.0, s.x, 0.0)
	var out: Vector3 = Vector3(0.0, dir, 0.0)
	for j in range(sides):
		var a0: float = TAU * float(j) / float(sides)
		var a1: float = TAU * float(j + 1) / float(sides)
		_tri(st, center, Vector3(cos(a0) * s.z, s.x, sin(a0) * s.y), Vector3(cos(a1) * s.z, s.x, sin(a1) * s.y), out, [out, out, out], [c, c, c])


## Emits one triangle wound so that its front face looks along `outward` (Godot: clockwise = front).
static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, outward: Vector3, normals: Array, cols: Array) -> void:
	var face: Vector3 = (b - a).cross(c - a)
	if face.length_squared() < 1e-14:
		return
	var verts: Array[Vector3] = [a, b, c]
	var ns: Array = normals.duplicate()
	var cs: Array = cols.duplicate()
	if face.dot(outward) > 0.0:
		verts = [a, c, b]
		if ns.size() == 3:
			ns = [ns[0], ns[2], ns[1]]
		cs = [cs[0], cs[2], cs[1]]
	var fn: Vector3 = face.normalized()
	if fn.dot(outward) < 0.0:
		fn = -fn
	for k in range(3):
		st.set_color(cs[k] as Color)
		st.set_normal((ns[k] as Vector3).normalized() if ns.size() == 3 else fn)
		st.add_vertex(verts[k])


## Flat fletching vane in the plane containing the shaft axis at angle `ang`: shield-cut profile,
## tall at the back, low at the front. Double-sided material.
static func _vane(st: SurfaceTool, ang: float, y0: float, y1: float, r0: float, h: float, col: Color) -> void:
	var d: Vector3 = Vector3(cos(ang), 0.0, sin(ang))
	var n: Vector3 = Vector3(-sin(ang), 0.0, cos(ang))
	var prof: Array[Vector2] = [Vector2(y0, 0.0), Vector2(y0 + 0.01, h), Vector2(y0 + (y1 - y0) * 0.45, h * 0.92), Vector2(y1, 0.0)]
	var base: Vector3 = d * r0
	var pts: Array[Vector3] = []
	for p in prof:
		pts.append(base + d * p.y + Vector3(0.0, p.x, 0.0))
	var dark: Color = col.darkened(0.18)
	_tri(st, pts[0], pts[1], pts[2], n, [n, n, n], [dark, col, col])
	_tri(st, pts[0], pts[2], pts[3], n, [n, n, n], [dark, col, dark])


## Extrudes a 2D (z, y) outline across X. Thickness tapers from `thick_in` near z <= z_in to `thick_edge`
## at z >= z_edge; vertex colours brighten toward the edge (honed steel).
static func _extrude(st: SurfaceTool, outline: PackedVector2Array, thick_in: float, thick_edge: float, z_in: float, z_edge: float) -> void:
	var idx: PackedInt32Array = Geometry2D.triangulate_polygon(outline)
	var half: PackedFloat32Array = PackedFloat32Array()
	var cols: Array[Color] = []
	for p in outline:
		var t: float = clampf((p.x - z_in) / maxf(0.001, z_edge - z_in), 0.0, 1.0) if z_edge > z_in else 0.0
		half.append(lerpf(thick_in, thick_edge, t) * 0.5)
		cols.append(IRON_DARK.lerp(IRON, 0.5).lerp(IRON_EDGE, smoothstep(0.55, 1.0, t)))
	for side in [1.0, -1.0]:
		var out: Vector3 = Vector3(float(side), 0.0, 0.0)
		for k in range(0, idx.size(), 3):
			var i0: int = idx[k]
			var i1: int = idx[k + 1]
			var i2: int = idx[k + 2]
			_tri(st,
				Vector3(half[i0] * float(side), outline[i0].y, outline[i0].x),
				Vector3(half[i1] * float(side), outline[i1].y, outline[i1].x),
				Vector3(half[i2] * float(side), outline[i2].y, outline[i2].x),
				out, [], [cols[i0], cols[i1], cols[i2]])
	var center: Vector2 = Vector2.ZERO
	for p in outline:
		center += p
	center /= float(outline.size())
	for i in range(outline.size()):
		var j: int = (i + 1) % outline.size()
		var a: Vector2 = outline[i]
		var b: Vector2 = outline[j]
		var mid: Vector2 = (a + b) * 0.5
		var out_e: Vector3 = Vector3(0.0, mid.y - center.y, mid.x - center.x)
		var pa0: Vector3 = Vector3(half[i], a.y, a.x)
		var pa1: Vector3 = Vector3(-half[i], a.y, a.x)
		var pb0: Vector3 = Vector3(half[j], b.y, b.x)
		var pb1: Vector3 = Vector3(-half[j], b.y, b.x)
		var ce: Color = cols[i].lightened(0.15)
		var cf: Color = cols[j].lightened(0.15)
		_tri(st, pa0, pb0, pb1, out_e, [], [ce, cf, cf])
		_tri(st, pa0, pb1, pa1, out_e, [], [ce, cf, ce])


## Commits the parts into a stuck mesh and a flight mesh (= parts + crossed additive trail behind `tail_y`).
static func _finish(parts: Array, tail_y: float, trail_len: float, trail_w: float) -> Dictionary:
	var stuck: ArrayMesh = ArrayMesh.new()
	var flight: ArrayMesh = ArrayMesh.new()
	for part_var in parts:
		var part: Array = part_var as Array
		var st: SurfaceTool = part[0] as SurfaceTool
		var mat: Material = _material(String(part[1]))
		var arrays: Array = st.commit_to_arrays()
		if (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).is_empty():
			continue
		stuck.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		stuck.surface_set_material(stuck.get_surface_count() - 1, mat)
		flight.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		flight.surface_set_material(flight.get_surface_count() - 1, mat)
	if trail_len > 0.0:
		var tr: SurfaceTool = _begin()
		var head_c: Color = Color(1.0, 0.94, 0.82, 0.16)
		var tail_c: Color = Color(1.0, 0.94, 0.82, 0.0)
		for plane in [Vector3(1.0, 0.0, 0.0), Vector3(0.0, 0.0, 1.0)]:
			var w: Vector3 = (plane as Vector3) * trail_w
			var a: Vector3 = Vector3(0.0, tail_y, 0.0)
			var b: Vector3 = Vector3(0.0, tail_y - trail_len, 0.0)
			var nrm: Vector3 = Vector3(0.0, 0.0, 1.0) if (plane as Vector3).x > 0.5 else Vector3(1.0, 0.0, 0.0)
			_tri(tr, a - w, a + w, b, nrm, [nrm, nrm, nrm], [head_c, head_c, tail_c])
		flight.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, tr.commit_to_arrays())
		flight.surface_set_material(flight.get_surface_count() - 1, _material("trail"))
	return {"flight": flight, "stuck": stuck}


static func _material(id: String) -> Material:
	if _mats.has(id):
		return _mats[id] as Material
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	match id:
		"iron":
			m.metallic = 0.7
			m.roughness = 0.36
			m.metallic_specular = 0.7
			m.rim_enabled = true
			m.rim = 0.35
			m.rim_tint = 0.6
		"wood":
			m.roughness = 0.78
			m.rim_enabled = true
			m.rim = 0.25
			m.rim_tint = 0.4
		"feather":
			m.roughness = 0.9
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
			m.backlight_enabled = true
			m.backlight = Color(0.35, 0.32, 0.28)
		"trail":
			m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mats[id] = m
	return m
