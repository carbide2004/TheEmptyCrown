class_name MapMiniatures
extends RefCounted
## Procedural tabletop-miniature geometry for the campaign overworld (view layer only).
## Flat-shaded, vertex-coloured meshes (colours authored in sRGB; the map shaders linearise them).
## Vertex colour alpha is the instance-tint mask used by campaign_foliage.gdshader (1 = foliage/rock body).
##
## Builders: trees (pine / snow pine / broadleaf / palm), rocks & crags, and settlement models
## (town / castle / village) styled per biome and faction.

var st: SurfaceTool
var color: Color = Color.WHITE


func _init() -> void:
	st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)


func commit() -> ArrayMesh:
	return st.commit()


# =========================================================================
# Primitive emitters (all flat shaded, wound so the front face looks away from `center`)
# =========================================================================

func tri(a: Vector3, b: Vector3, c: Vector3, outward: Vector3) -> void:
	var face: Vector3 = (b - a).cross(c - a)
	if face.length_squared() < 1e-12:
		return
	var n: Vector3 = face.normalized()
	if n.dot(outward) < 0.0:
		n = -n
	else:
		var t: Vector3 = b
		b = c
		c = t
	# Godot: clockwise winding = front face. Per-face weathering jitter (deterministic) breaks up flat colour.
	var mid: Vector3 = (a + b + c) / 3.0
	var j: float = fposmod(sin(mid.x * 12.9898 + mid.y * 78.233 + mid.z * 37.719) * 43758.5453, 1.0)
	var fc: Color = color.darkened(j * 0.12) if j < 0.5 else color.lightened((j - 0.5) * 0.08)
	fc.a = color.a
	st.set_color(fc)
	st.set_normal(n)
	st.add_vertex(a)
	st.set_color(fc)
	st.set_normal(n)
	st.add_vertex(b)
	st.set_color(fc)
	st.set_normal(n)
	st.add_vertex(c)


func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, center: Vector3) -> void:
	var mid: Vector3 = (a + b + c + d) * 0.25
	var out: Vector3 = mid - center
	tri(a, b, c, out)
	tri(a, c, d, out)


## Axis-aligned box (rotated by `rot_y` around its own centre). `pos` is the centre of the bottom face.
func box(pos: Vector3, size: Vector3, rot_y: float = 0.0, skip_bottom: bool = true) -> void:
	var hx: float = size.x * 0.5
	var hz: float = size.z * 0.5
	var b: Basis = Basis(Vector3.UP, rot_y)
	var c: Vector3 = pos + Vector3(0.0, size.y * 0.5, 0.0)
	var p: Array[Vector3] = []
	for y in [0.0, size.y]:
		for k in range(4):
			var lx: float = hx if (k == 1 or k == 2) else -hx
			var lz: float = hz if k >= 2 else -hz
			p.append(pos + b * Vector3(lx, float(y), lz))
	quad(p[4], p[5], p[6], p[7], c - Vector3(0.0, size.y, 0.0)) # top
	if not skip_bottom:
		quad(p[0], p[1], p[2], p[3], c + Vector3(0.0, size.y, 0.0))
	for k in range(4):
		var k2: int = (k + 1) % 4
		quad(p[k], p[k2], p[k2 + 4], p[k + 4], c)


## Gable (pitched) roof prism over a w x d footprint; ridge runs along local X.
func gable_roof(pos: Vector3, w: float, d: float, h: float, rot_y: float = 0.0, overhang: float = 0.06) -> void:
	var b: Basis = Basis(Vector3.UP, rot_y)
	var hx: float = w * 0.5 + overhang
	var hz: float = d * 0.5 + overhang
	var c: Vector3 = pos + Vector3(0.0, h * 0.3, 0.0)
	var a0: Vector3 = pos + b * Vector3(-hx, 0.0, -hz)
	var a1: Vector3 = pos + b * Vector3(hx, 0.0, -hz)
	var a2: Vector3 = pos + b * Vector3(hx, 0.0, hz)
	var a3: Vector3 = pos + b * Vector3(-hx, 0.0, hz)
	var r0: Vector3 = pos + b * Vector3(-hx, h, 0.0)
	var r1: Vector3 = pos + b * Vector3(hx, h, 0.0)
	quad(a0, a1, r1, r0, c)
	quad(a3, a2, r1, r0, c)
	var gable_col: Color = color
	color = color.darkened(0.12)
	tri(a0, a3, r0, b * Vector3(-1.0, 0.0, 0.0))
	tri(a1, a2, r1, b * Vector3(1.0, 0.0, 0.0))
	color = gable_col
	tri(a0, a1, a2, Vector3.DOWN)
	tri(a0, a2, a3, Vector3.DOWN)


## Truncated cone / cylinder / cone (r_top = 0). `pos` = base centre.
func cylinder(pos: Vector3, r_bottom: float, r_top: float, h: float, sides: int, cap_top: bool = true, rot: float = 0.0) -> void:
	var c: Vector3 = pos + Vector3(0.0, h * 0.5, 0.0)
	for i in range(sides):
		var a0: float = rot + TAU * float(i) / float(sides)
		var a1: float = rot + TAU * float(i + 1) / float(sides)
		var b0: Vector3 = pos + Vector3(cos(a0) * r_bottom, 0.0, sin(a0) * r_bottom)
		var b1: Vector3 = pos + Vector3(cos(a1) * r_bottom, 0.0, sin(a1) * r_bottom)
		var t0: Vector3 = pos + Vector3(cos(a0) * r_top, h, sin(a0) * r_top)
		var t1: Vector3 = pos + Vector3(cos(a1) * r_top, h, sin(a1) * r_top)
		var out: Vector3 = Vector3(cos((a0 + a1) * 0.5), 0.0, sin((a0 + a1) * 0.5))
		if r_top <= 0.0001:
			tri(b0, b1, t0, out + Vector3(0.0, r_bottom / maxf(h, 0.01), 0.0))
		else:
			tri(b0, b1, t1, out)
			tri(b0, t1, t0, out)
			if cap_top:
				tri(pos + Vector3(0.0, h, 0.0), t0, t1, Vector3.UP)


## Flattened ellipsoid-ish dome (low-poly), used for canopies, domes, haystacks.
func dome(pos: Vector3, r: float, h: float, sides: int = 8, rings: int = 3) -> void:
	var prev: Array[Vector3] = []
	for k in range(rings + 1):
		var t: float = float(k) / float(rings)
		var ang: float = t * PI * 0.5
		var rr: float = cos(ang) * r
		var yy: float = sin(ang) * h
		var ring: Array[Vector3] = []
		for i in range(sides):
			var a: float = TAU * float(i) / float(sides) + float(k) * 0.3
			ring.append(pos + Vector3(cos(a) * rr, yy, sin(a) * rr))
		if k > 0:
			for i in range(sides):
				var i2: int = (i + 1) % sides
				if k == rings:
					tri(prev[i], prev[i2], ring[0], (prev[i] + prev[i2]) * 0.5 - pos)
				else:
					quad(prev[i], prev[i2], ring[i2], ring[i], pos)
		prev = ring


## Irregular low-poly rock: an octahedron subdivided once and jittered (seeded).
func rock(pos: Vector3, radius: float, height: float, rng: RandomNumberGenerator) -> void:
	var base: Array[Vector3] = [Vector3(1, 0, 0), Vector3(-1, 0, 0), Vector3(0, 1, 0), Vector3(0, -1, 0), Vector3(0, 0, 1), Vector3(0, 0, -1)]
	var faces: Array[Vector3i] = [Vector3i(0, 2, 4), Vector3i(4, 2, 1), Vector3i(1, 2, 5), Vector3i(5, 2, 0),
		Vector3i(4, 3, 0), Vector3i(1, 3, 4), Vector3i(5, 3, 1), Vector3i(0, 3, 5)]
	var verts: Array[Vector3] = base.duplicate()
	var mids: Dictionary = {}
	var subfaces: Array[Vector3i] = []
	for f in faces:
		var ids: Array[int] = [f.x, f.y, f.z]
		var m: Array[int] = []
		for e in range(3):
			var ia: int = ids[e]
			var ib: int = ids[(e + 1) % 3]
			var key: int = mini(ia, ib) * 64 + maxi(ia, ib)
			if not mids.has(key):
				mids[key] = verts.size()
				verts.append(((verts[ia] + verts[ib]) * 0.5).normalized())
			m.append(int(mids[key]))
		subfaces.append(Vector3i(ids[0], m[0], m[2]))
		subfaces.append(Vector3i(m[0], ids[1], m[1]))
		subfaces.append(Vector3i(m[2], m[1], ids[2]))
		subfaces.append(Vector3i(m[0], m[1], m[2]))
	var jit: Array[Vector3] = []
	for v in verts:
		var s: float = rng.randf_range(0.78, 1.18)
		var p: Vector3 = Vector3(v.x * radius * s, maxf(v.y, -0.25) * height * s, v.z * radius * s)
		jit.append(pos + p)
	var col0: Color = color
	for f in subfaces:
		var a: Vector3 = jit[f.x]
		var b: Vector3 = jit[f.y]
		var c: Vector3 = jit[f.z]
		var mid: Vector3 = (a + b + c) / 3.0
		# Lighter on top faces (weathered), darker in crevices
		var up: float = ((verts[f.x] + verts[f.y] + verts[f.z]) / 3.0).y
		color = col0.lightened(clampf(up * 0.12, 0.0, 0.12)) if up > 0.0 else col0.darkened(0.1)
		color.a = col0.a
		tri(a, b, c, mid - pos)
	color = col0


## Crenellated straight wall segment from a to b (on the ground at a.y).
func wall(a: Vector3, b: Vector3, h: float, thick: float, merlon_step: float = 0.32) -> void:
	var d: Vector3 = b - a
	var length: float = Vector2(d.x, d.z).length()
	if length < 0.01:
		return
	var ang: float = -atan2(d.z, d.x)
	var mid: Vector3 = (a + b) * 0.5
	box(mid, Vector3(length, h, thick), ang)
	var n: int = maxi(1, int(length / merlon_step))
	var dir: Vector3 = d / length
	var col0: Color = color
	color = col0.lightened(0.05)
	for i in range(n):
		if i % 2 == 1:
			continue
		var t: float = (float(i) + 0.5) / float(n)
		box(a + dir * (length * t) + Vector3(0.0, h, 0.0), Vector3(length / float(n) * 0.9, h * 0.22, thick * 1.05), ang)
	color = col0


## Flag cloth quad (for the banner shader): local +X = fly, +Y = up, origin at the hoist top.
static func flag_mesh(w: float, h: float) -> PlaneMesh:
	var pm: PlaneMesh = PlaneMesh.new()
	pm.size = Vector2(w, h)
	pm.orientation = PlaneMesh.FACE_Z
	pm.subdivide_width = 6
	pm.subdivide_depth = 3
	pm.center_offset = Vector3(w * 0.5, -h * 0.5, 0.0)
	return pm


# =========================================================================
# Vegetation (unit scale: about 1 tall; scaled per instance)
# =========================================================================

static func tree_pine(snowy: bool) -> ArrayMesh:
	var m: MapMiniatures = MapMiniatures.new()
	m.color = Color(0.36, 0.25, 0.16, 0.0)
	m.cylinder(Vector3.ZERO, 0.06, 0.045, 0.26, 5)
	var tiers: Array[Vector3] = [Vector3(0.18, 0.44, 0.46), Vector3(0.44, 0.34, 0.38), Vector3(0.68, 0.23, 0.34)]
	for i in range(tiers.size()):
		var t: Vector3 = tiers[i]
		m.color = Color(0.30, 0.42, 0.30, 1.0).darkened(0.08 * float(2 - i))
		m.cylinder(Vector3(0.0, t.x, 0.0), t.y, 0.0, t.z, 7, false, float(i) * 0.4)
		if snowy:
			m.color = Color(0.93, 0.95, 0.97, 0.0)
			m.cylinder(Vector3(0.0, t.x + t.z * 0.55, 0.0), t.y * 0.47, 0.0, t.z * 0.47, 7, false, float(i) * 0.4)
	return m.commit()


static func tree_broadleaf() -> ArrayMesh:
	var m: MapMiniatures = MapMiniatures.new()
	m.color = Color(0.38, 0.27, 0.17, 0.0)
	m.cylinder(Vector3.ZERO, 0.075, 0.05, 0.42, 5)
	m.cylinder(Vector3(0.0, 0.30, 0.0), 0.035, 0.02, 0.2, 4, true, 0.8)
	var blobs: Array[Vector4] = [Vector4(0.0, 0.40, 0.0, 0.40), Vector4(0.2, 0.52, 0.08, 0.28), Vector4(-0.18, 0.54, -0.06, 0.27), Vector4(0.02, 0.66, -0.12, 0.25)]
	for i in range(blobs.size()):
		var bl: Vector4 = blobs[i]
		m.color = Color(0.42, 0.52, 0.30, 1.0).lightened(0.04 * float(i))
		m.dome(Vector3(bl.x, bl.y - bl.w * 0.35, bl.z), bl.w, bl.w * 1.05, 7, 3)
		m.color = Color(0.42, 0.52, 0.30, 1.0).darkened(0.25)
		m.cylinder(Vector3(bl.x, bl.y - bl.w * 0.35, bl.z), bl.w, bl.w * 0.7, -bl.w * 0.25, 7, false)
	return m.commit()


static func tree_palm() -> ArrayMesh:
	var m: MapMiniatures = MapMiniatures.new()
	m.color = Color(0.52, 0.40, 0.26, 0.0)
	var p: Vector3 = Vector3.ZERO
	for k in range(5):
		var np: Vector3 = p + Vector3(0.035, 0.18, 0.0)
		m.cylinder(p, 0.05 - float(k) * 0.005, 0.045 - float(k) * 0.005, 0.19, 5, false)
		p = np
	m.color = Color(0.36, 0.50, 0.26, 1.0)
	for i in range(7):
		var a: float = TAU * float(i) / 7.0
		var dir: Vector3 = Vector3(cos(a), 0.0, sin(a))
		var side: Vector3 = Vector3(-dir.z, 0.0, dir.x) * 0.07
		var mid: Vector3 = p + dir * 0.22 + Vector3(0.0, 0.05, 0.0)
		var tip: Vector3 = p + dir * 0.46 - Vector3(0.0, 0.16, 0.0)
		m.tri(p, mid + side, mid - side, Vector3.UP)
		m.tri(mid + side, tip, mid - side, Vector3.UP)
		m.tri(p, mid - side, mid + side, Vector3.DOWN)
		m.tri(mid + side, mid - side, tip, Vector3.DOWN)
	return m.commit()


static func rock_cluster(seed_v: int, tall: bool) -> ArrayMesh:
	var m: MapMiniatures = MapMiniatures.new()
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_v
	m.color = Color(0.56, 0.54, 0.50, 1.0)
	if tall:
		m.rock(Vector3(0.0, 0.0, 0.0), 0.34, 1.0, rng)
		m.rock(Vector3(0.28, 0.0, 0.12), 0.24, 0.62, rng)
		m.rock(Vector3(-0.22, 0.0, -0.16), 0.22, 0.5, rng)
	else:
		m.rock(Vector3(0.0, 0.0, 0.0), 0.42, 0.36, rng)
		m.rock(Vector3(0.36, 0.0, 0.18), 0.22, 0.22, rng)
		m.rock(Vector3(-0.3, 0.0, -0.1), 0.18, 0.18, rng)
	return m.commit()


# =========================================================================
# Settlements
# =========================================================================

## Style palette per biome: walls, roofs, stone, timber.
static func style_for(biome: String) -> Dictionary:
	match biome:
		"desert":
			return {"wall": [Color(0.90, 0.84, 0.70), Color(0.84, 0.74, 0.56), Color(0.94, 0.90, 0.80)], "roof": [Color(0.80, 0.70, 0.52)],
				"stone": Color(0.82, 0.72, 0.54), "flat_roofs": true, "dome": true, "thatch": Color(0.74, 0.62, 0.40)}
		"steppe":
			return {"wall": [Color(0.78, 0.66, 0.48), Color(0.70, 0.58, 0.42)], "roof": [Color(0.62, 0.44, 0.30), Color(0.70, 0.56, 0.36)],
				"stone": Color(0.70, 0.60, 0.48), "flat_roofs": false, "dome": false, "thatch": Color(0.70, 0.58, 0.36)}
		"snow", "valgard":
			return {"wall": [Color(0.42, 0.32, 0.24), Color(0.50, 0.40, 0.30), Color(0.74, 0.70, 0.62)], "roof": [Color(0.30, 0.30, 0.32), Color(0.40, 0.32, 0.26)],
				"stone": Color(0.58, 0.60, 0.62), "flat_roofs": false, "dome": false, "thatch": Color(0.56, 0.48, 0.34)}
		"highland":
			return {"wall": [Color(0.66, 0.64, 0.58), Color(0.78, 0.74, 0.64)], "roof": [Color(0.34, 0.36, 0.38), Color(0.46, 0.40, 0.34)],
				"stone": Color(0.60, 0.60, 0.56), "flat_roofs": false, "dome": false, "thatch": Color(0.60, 0.50, 0.32)}
	return {"wall": [Color(0.88, 0.82, 0.68), Color(0.80, 0.70, 0.54), Color(0.62, 0.48, 0.34)], "roof": [Color(0.66, 0.34, 0.24), Color(0.56, 0.40, 0.30), Color(0.40, 0.38, 0.38)],
		"stone": Color(0.70, 0.67, 0.61), "flat_roofs": false, "dome": false, "thatch": Color(0.66, 0.54, 0.32)}


func house(pos: Vector3, w: float, d: float, h: float, rot: float, wall_c: Color, roof_c: Color, flat_roof: bool) -> void:
	color = wall_c
	box(pos, Vector3(w, h, d), rot)
	if flat_roof:
		color = wall_c.darkened(0.08)
		box(pos + Vector3(0.0, h, 0.0), Vector3(w + 0.04, 0.05, d + 0.04), rot)
	else:
		color = roof_c
		gable_roof(pos + Vector3(0.0, h, 0.0), w, d, minf(w, d) * 0.62, rot)


func tower(pos: Vector3, r: float, h: float, stone: Color, roof_c: Color, conical: bool) -> void:
	color = stone
	cylinder(pos, r * 1.08, r, h, 8)
	if conical:
		color = roof_c
		cylinder(pos + Vector3(0.0, h, 0.0), r * 1.22, 0.0, r * 1.9, 8)
	else:
		color = stone.lightened(0.05)
		for i in range(8):
			if i % 2 == 0:
				var a: float = TAU * float(i) / 8.0
				box(pos + Vector3(cos(a) * r * 0.9, h, sin(a) * r * 0.9), Vector3(r * 0.42, r * 0.36, r * 0.42), -a)


static func build_town(faction_roof: Color, biome: String, seed_v: int) -> ArrayMesh:
	var m: MapMiniatures = MapMiniatures.new()
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_v
	var sty: Dictionary = style_for(biome)
	var stone: Color = sty["stone"] as Color
	var flat: bool = bool(sty["flat_roofs"])
	var walls: Array = sty["wall"] as Array
	var roofs: Array = (sty["roof"] as Array).duplicate()
	roofs.append(faction_roof)
	# Packed-earth town ground
	m.color = Color(0.56, 0.48, 0.36)
	m.cylinder(Vector3(0.0, -0.3, 0.0), 3.5, 3.35, 0.38, 14)
	# Curtain wall ring with a gate gap toward +Z
	const N: int = 12
	const R: float = 3.05
	var corners: Array[Vector3] = []
	for i in range(N):
		var a: float = TAU * float(i) / float(N) + PI * 0.5 + PI / float(N)
		corners.append(Vector3(cos(a) * R, 0.0, sin(a) * R))
	for i in range(N):
		if i == N - 1:
			continue # gate gap (between the last and first corner, facing +Z)
		m.color = stone
		m.wall(corners[i], corners[(i + 1) % N], 0.78, 0.26)
	for i in range(N):
		if i % 3 == 0 or i == N - 1:
			m.tower(corners[i], 0.36, 1.25, stone, faction_roof, not flat)
	# Gatehouse
	var g0: Vector3 = corners[N - 1]
	var g1: Vector3 = corners[0]
	var gmid: Vector3 = (g0 + g1) * 0.5
	var gang: float = -atan2(g1.z - g0.z, g1.x - g0.x)
	m.color = stone.darkened(0.05)
	m.box(gmid, Vector3(0.95, 1.15, 0.55), gang)
	m.color = Color(0.18, 0.14, 0.10)
	m.box(gmid + Vector3(0.0, 0.0, 0.2), Vector3(0.34, 0.56, 0.24), gang)
	m.tower(g1, 0.36, 1.25, stone, faction_roof, not flat)
	# Houses packed inside the walls
	var placed: Array[Vector3] = []
	var tries: int = 0
	while placed.size() < 22 and tries < 300:
		tries += 1
		var a2: float = rng.randf() * TAU
		var rr: float = sqrt(rng.randf()) * 2.35
		var p: Vector3 = Vector3(cos(a2) * rr, 0.0, sin(a2) * rr)
		if p.length() < 0.95 or (p.z > 1.6 and absf(p.x) < 0.5):
			continue
		var ok: bool = true
		for q in placed:
			if q.distance_to(p) < 0.5:
				ok = false
				break
		if not ok:
			continue
		placed.append(p)
		var w: float = rng.randf_range(0.36, 0.58)
		var dd: float = rng.randf_range(0.3, 0.42)
		var hh: float = rng.randf_range(0.32, 0.58)
		var rot: float = -a2 + PI * 0.5 + rng.randf_range(-0.2, 0.2)
		m.house(p, w, dd, hh, rot, walls[rng.randi() % walls.size()] as Color, roofs[rng.randi() % roofs.size()] as Color, flat)
	# Cathedral / great hall with spire (or domed palace in the desert)
	if bool(sty["dome"]):
		m.color = (walls[2] as Color)
		m.box(Vector3(0.0, 0.0, -0.1), Vector3(1.3, 0.95, 1.3))
		m.color = faction_roof.lightened(0.1)
		m.dome(Vector3(0.0, 0.95, -0.1), 0.6, 0.62, 10, 4)
		m.color = walls[2] as Color
		for sx in [-0.75, 0.75]:
			m.cylinder(Vector3(float(sx), 0.0, -0.75), 0.13, 0.1, 2.0, 8)
			m.color = faction_roof
			m.cylinder(Vector3(float(sx), 2.0, -0.75), 0.15, 0.0, 0.36, 8)
			m.color = walls[2] as Color
	else:
		m.color = stone.lightened(0.06)
		m.box(Vector3(0.0, 0.0, 0.0), Vector3(1.5, 0.95, 0.7), 0.0)
		m.color = Color(0.32, 0.32, 0.36) if biome != "temperate" else faction_roof.darkened(0.15)
		m.gable_roof(Vector3(0.0, 0.95, 0.0), 1.5, 0.7, 0.55, 0.0)
		m.color = stone.lightened(0.06)
		m.box(Vector3(-0.85, 0.0, 0.0), Vector3(0.5, 1.9, 0.5), 0.0)
		m.color = faction_roof
		m.cylinder(Vector3(-0.85, 1.9, 0.0), 0.4, 0.0, 1.25, 4, false, PI * 0.25)
	return m.commit()


static func build_castle(faction_roof: Color, biome: String, seed_v: int) -> ArrayMesh:
	var m: MapMiniatures = MapMiniatures.new()
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_v
	var sty: Dictionary = style_for(biome)
	var stone: Color = sty["stone"] as Color
	var conical: bool = not bool(sty["flat_roofs"])
	# Earthen motte
	m.color = Color(0.46, 0.42, 0.32)
	m.cylinder(Vector3(0.0, -0.35, 0.0), 2.9, 2.3, 0.75, 12)
	var top: float = 0.4
	const HW: float = 1.45
	var c: Array[Vector3] = [Vector3(-HW, top, -HW), Vector3(HW, top, -HW), Vector3(HW, top, HW), Vector3(-HW, top, HW)]
	for i in range(4):
		m.color = stone
		if i == 2:
			# front wall with gatehouse
			m.wall(c[2], Vector3(0.35, top, HW), 0.85, 0.28)
			m.wall(Vector3(-0.35, top, HW), c[3], 0.85, 0.28)
			m.color = stone.darkened(0.06)
			m.box(Vector3(0.0, top, HW), Vector3(0.8, 1.2, 0.6))
			m.color = Color(0.16, 0.12, 0.09)
			m.box(Vector3(0.0, top, HW + 0.22), Vector3(0.32, 0.6, 0.2))
		else:
			m.wall(c[i], c[(i + 1) % 4], 0.85, 0.28)
	for p in c:
		m.tower(p, 0.42, 1.45, stone, faction_roof, conical)
	# Keep with corner turret
	m.color = stone.lightened(0.04)
	m.box(Vector3(-0.15, top, -0.2), Vector3(1.25, 2.3, 1.15))
	m.color = stone.lightened(0.08)
	for i in range(8):
		var t: float = float(i) / 8.0
		var edge: Array[Vector3] = [Vector3(-0.775 + 1.25 * t, 0.0, -0.775), Vector3(0.475, 0.0, -0.775 + 1.15 * t), Vector3(0.475 - 1.25 * t, 0.0, 0.375), Vector3(-0.775, 0.0, 0.375 - 1.15 * t)]
		for e in edge:
			if i % 2 == 0:
				m.box(Vector3(e.x + 0.07, top + 2.3, e.z), Vector3(0.14, 0.2, 0.14))
	m.tower(Vector3(0.45, top + 1.2, -0.75), 0.24, 1.55, stone, faction_roof, conical)
	# A few lean-to buildings in the bailey
	var walls: Array = sty["wall"] as Array
	for k in range(3):
		var px: float = rng.randf_range(-1.0, 1.0)
		m.house(Vector3(px, top, 0.85), 0.42, 0.32, 0.34, rng.randf_range(-0.2, 0.2), walls[k % walls.size()] as Color, (sty["roof"] as Array)[0] as Color, bool(sty["flat_roofs"]))
	return m.commit()


static func build_village(faction_roof: Color, biome: String, seed_v: int) -> ArrayMesh:
	var m: MapMiniatures = MapMiniatures.new()
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_v
	var sty: Dictionary = style_for(biome)
	var walls: Array = sty["wall"] as Array
	var thatch: Color = sty["thatch"] as Color
	var flat: bool = bool(sty["flat_roofs"])
	m.color = Color(0.52, 0.45, 0.33)
	m.cylinder(Vector3(0.0, -0.25, 0.0), 1.9, 1.75, 0.3, 10)
	var n: int = rng.randi_range(6, 9)
	for i in range(n):
		var a: float = TAU * float(i) / float(n) + rng.randf_range(-0.25, 0.25)
		var rr: float = rng.randf_range(0.8, 1.5)
		var p: Vector3 = Vector3(cos(a) * rr, 0.0, sin(a) * rr)
		var roof_c: Color = faction_roof if i == 0 else thatch.darkened(rng.randf_range(0.0, 0.15))
		var long: bool = biome == "snow" or biome == "valgard"
		m.house(p, rng.randf_range(0.55, 0.8) * (1.35 if long else 1.0), rng.randf_range(0.38, 0.5), rng.randf_range(0.3, 0.42), -a + PI * 0.5, walls[rng.randi() % walls.size()] as Color, roof_c, flat)
		# Garden fence behind some cottages
		if rng.randf() < 0.5 and not flat:
			m.color = Color(0.42, 0.32, 0.22)
			var out_dir: Vector3 = Vector3(cos(a), 0.0, sin(a))
			var side: Vector3 = Vector3(-out_dir.z, 0.0, out_dir.x)
			var f0: Vector3 = p + out_dir * 0.55 - side * 0.35
			for k in range(5):
				m.box(f0 + side * (0.17 * float(k)), Vector3(0.035, 0.14, 0.035))
			m.box(f0 + side * 0.34 + Vector3(0.0, 0.08, 0.0), Vector3(0.7, 0.03, 0.025), -atan2(side.z, side.x))
	# Well
	m.color = Color(0.60, 0.58, 0.54)
	m.cylinder(Vector3(0.0, 0.0, 0.0), 0.16, 0.16, 0.16, 8)
	m.color = Color(0.40, 0.30, 0.20)
	m.box(Vector3(0.0, 0.16, 0.0), Vector3(0.36, 0.04, 0.06))
	# Haystacks
	if biome != "desert":
		m.color = Color(0.78, 0.66, 0.36)
		for k in range(rng.randi_range(2, 4)):
			var ha: float = rng.randf() * TAU
			m.dome(Vector3(cos(ha) * 1.95, -0.02, sin(ha) * 1.95), 0.17, 0.24, 7, 2)
	# Windmill on the outskirts (temperate / steppe)
	if (biome == "temperate" or biome == "steppe" or biome == "highland") and rng.randf() < 0.55:
		var wa: float = rng.randf() * TAU
		var wp: Vector3 = Vector3(cos(wa) * 2.3, 0.0, sin(wa) * 2.3)
		m.color = Color(0.84, 0.80, 0.70)
		m.cylinder(wp, 0.26, 0.17, 0.95, 8)
		m.color = Color(0.40, 0.28, 0.20)
		m.cylinder(wp + Vector3(0.0, 0.95, 0.0), 0.22, 0.0, 0.3, 8)
		var face: Vector3 = Vector3(cos(wa), 0.0, sin(wa))
		var hub: Vector3 = wp + Vector3(0.0, 0.82, 0.0) + face * 0.24
		var side: Vector3 = Vector3(-face.z, 0.0, face.x)
		m.color = Color(0.90, 0.88, 0.82)
		for b in range(4):
			var ang: float = float(b) * PI * 0.5 + 0.35
			var dirv: Vector3 = side * cos(ang) + Vector3.UP * sin(ang)
			var perp: Vector3 = side * cos(ang + PI * 0.5) + Vector3.UP * sin(ang + PI * 0.5)
			var p0: Vector3 = hub + dirv * 0.08
			var p1: Vector3 = hub + dirv * 0.62
			m.quad(p0, p1, p1 + perp * 0.12, p0 + perp * 0.12, hub - face)
	return m.commit()


## Arched stone bridge: deck along local X (length), parapets, piers with cutwaters.
static func build_bridge(length: float, width: float, stone: Color) -> ArrayMesh:
	var m: MapMiniatures = MapMiniatures.new()
	m.color = stone
	var segs: int = 10
	var hx: float = length * 0.5
	var prev_top: Vector3 = Vector3.ZERO
	for i in range(segs + 1):
		var t: float = float(i) / float(segs)
		var x: float = -hx + length * t
		var y: float = 0.45 + sin(t * PI) * 0.35
		var top: Vector3 = Vector3(x, y, 0.0)
		if i > 0:
			var mid: Vector3 = (prev_top + top) * 0.5
			# deck slab
			m.color = stone
			var dx: float = top.x - prev_top.x
			m.box(Vector3(mid.x, mid.y - 0.22, 0.0), Vector3(dx * 1.02, 0.3, width), 0.0)
			# parapets
			m.color = stone.lightened(0.06)
			for side in [-1.0, 1.0]:
				m.box(Vector3(mid.x, mid.y + 0.06, float(side) * (width * 0.5 - 0.08)), Vector3(dx * 1.02, 0.22, 0.14), 0.0)
		prev_top = top
	# piers with pointed cutwaters
	m.color = stone.darkened(0.12)
	for px in [-length * 0.22, length * 0.22]:
		m.box(Vector3(float(px), -0.8, 0.0), Vector3(0.5, 1.35, width * 0.9))
		m.cylinder(Vector3(float(px), -0.8, width * 0.45), 0.25, 0.25, 1.35, 4, true, PI * 0.25)
		m.cylinder(Vector3(float(px), -0.8, -width * 0.45), 0.25, 0.25, 1.35, 4, true, PI * 0.25)
	# abutments
	m.color = stone.darkened(0.05)
	for ax in [-hx - 0.3, hx + 0.3]:
		m.box(Vector3(float(ax), -0.6, 0.0), Vector3(0.9, 1.05, width * 1.15))
	return m.commit()
