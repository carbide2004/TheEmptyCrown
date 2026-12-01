class_name CampaignMapMesh
extends Node3D
## Builds the 3D rotatable tabletop sandbox diorama for Calardia's 480x350 continent (v0.11.0):
## - Sculpted vertex-colored 6-biome terrain mesh + alpine/salt lakes, oases, rivers, redridge cliffs
## - Medieval sea plane + carved dark-oak tabletop sandbox border frame
## - Data-driven curved trade roads (trunk & secondary) + 3D stone bridges/fords
## - Batched hand-painted pine/oak forests & rocky crags via MultiMeshInstance3D
## - Distinct 3D miniatures & LOD nameplates for all 102 settlements (Towns, Castles, Villages)
## - 7 outdoor historical landmark obelisks + realm/sea/mountain cartographic watermarks

const GRID_X: int = 224
const GRID_Z: int = 164

const PROP_PINE_PATH: String = "res://assets/sprites/props/pine_tree.png"
const PROP_OAK_PATH: String = "res://assets/sprites/props/oak_tree.png"
const PROP_ROCK_PATH: String = "res://assets/sprites/props/rock_boulder.png"
const TEX_STONE_PATH: String = "res://assets/textures/castle_stone.png"
const TEX_WOOD_PATH: String = "res://assets/textures/castle_wood.png"

var settlement_nodes: Dictionary = {} # settlement_id -> Dictionary {root, label}
var landmark_nodes: Dictionary = {} # landmark_id -> Dictionary {root, label, data}
var _stone_mat: StandardMaterial3D
var _wood_mat: StandardMaterial3D
var _gold_mat: StandardMaterial3D
var _roof_mats: Dictionary = {} # faction_id -> StandardMaterial3D
var _trim_mats: Dictionary = {} # faction_id -> StandardMaterial3D


func build_world_map(campaign: CampaignWorld) -> void:
	for ch in get_children():
		ch.queue_free()
	settlement_nodes.clear()
	landmark_nodes.clear()
	_roof_mats.clear()
	_trim_mats.clear()

	_init_shared_materials(campaign.registry)

	# 1. Sculpted 480x350 continent terrain mesh
	var terrain_mi: MeshInstance3D = MeshInstance3D.new()
	terrain_mi.name = "ContinentTerrainMesh"
	terrain_mi.mesh = _build_continent_mesh(campaign.terrain)
	var t_mat: StandardMaterial3D = StandardMaterial3D.new()
	t_mat.vertex_color_use_as_albedo = true
	t_mat.roughness = 0.92
	t_mat.metallic = 0.0
	terrain_mi.material_override = t_mat
	terrain_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(terrain_mi)

	# 2. Medieval sea surface plane
	_build_sea_plane(campaign.terrain)

	# 3. Carved dark-oak tabletop sandbox border plinth (makes rotating feel like a physical war-table!)
	_build_sandbox_table_frame(campaign.terrain)

	# 4. Data-driven curved trade roads + 3D stone bridges / fords
	_build_trade_roads(campaign)
	_build_stone_bridges(campaign)

	# 5. Batched 2.5D hand-painted forests & mountain crags
	_build_batched_props(campaign)

	# 6. 3D miniatures + floating LOD nameplates for all 102 settlements
	_build_settlement_miniatures(campaign)

	# 7. 7 outdoor historical landmarks
	_build_outdoor_landmarks(campaign)

	# 8. Cartographic Realm, Sea, Mountain & River watermarks
	_build_kingdom_realm_labels(campaign)


func refresh_settlement_badges(campaign: CampaignWorld) -> void:
	for s in campaign.settlements:
		if not settlement_nodes.has(s.id):
			continue
		var rec: Dictionary = settlement_nodes[s.id] as Dictionary
		var lbl: Label3D = rec["label"] as Label3D
		if s.kind == "village":
			var r_tag: String = " [招%d]" % s.recruits_available if s.recruits_available > 0 else ""
			lbl.text = "%s%s" % [s.name_zh, r_tag]
		elif s.kind == "town":
			var has_turnin: bool = (
				not campaign.active_bounty.is_empty()
				and String(campaign.active_bounty.get("issuer_settlement_id", "")) == s.id
				and int(campaign.active_bounty.get("progress", 0)) >= int(campaign.active_bounty.get("required", 1))
			)
			var b_tag: String = " ★领赏" if has_turnin else (" !" if (campaign.active_bounty.is_empty() and not s.offered_bounty.is_empty()) else "")
			lbl.text = "%s%s" % [s.name_zh, b_tag]


func _init_shared_materials(registry: DataRegistry) -> void:
	_stone_mat = StandardMaterial3D.new()
	_stone_mat.albedo_color = Color(0.76, 0.73, 0.68)
	_stone_mat.albedo_texture = ViewAssetUtils.load_texture(TEX_STONE_PATH)
	_stone_mat.roughness = 0.88

	_wood_mat = StandardMaterial3D.new()
	_wood_mat.albedo_color = Color(0.62, 0.46, 0.30)
	_wood_mat.albedo_texture = ViewAssetUtils.load_texture(TEX_WOOD_PATH)
	_wood_mat.roughness = 0.90

	_gold_mat = StandardMaterial3D.new()
	_gold_mat.albedo_color = Color(0.84, 0.68, 0.30)
	_gold_mat.metallic = 0.55
	_gold_mat.roughness = 0.38

	for fid in registry.get_all_faction_ids(true):
		var fdef: Dictionary = registry.get_faction(fid)
		var pri: Color = Color.from_string(String(fdef.get("primary_color", "#9E2A2B")), Color(0.62, 0.16, 0.17))
		var sec: Color = Color.from_string(String(fdef.get("secondary_color", "#D4A338")), Color(0.83, 0.64, 0.22))
		var rmat: StandardMaterial3D = StandardMaterial3D.new()
		rmat.albedo_color = pri
		rmat.roughness = 0.78
		_roof_mats[fid] = rmat

		var tmat: StandardMaterial3D = StandardMaterial3D.new()
		tmat.albedo_color = sec
		tmat.roughness = 0.55
		tmat.metallic = 0.2
		_trim_mats[fid] = tmat


func _build_continent_mesh(terrain: CampaignTerrain) -> ArrayMesh:
	var vx: int = GRID_X + 1
	var vz: int = GRID_Z + 1
	var hx: float = terrain.half_x
	var hz: float = terrain.half_z
	var sx: float = (hx * 2.0) / float(GRID_X)
	var sz: float = (hz * 2.0) / float(GRID_Z)

	var positions: PackedVector3Array = PackedVector3Array()
	var normals: PackedVector3Array = PackedVector3Array()
	var colors: PackedColorArray = PackedColorArray()
	var indices: PackedInt32Array = PackedInt32Array()

	positions.resize(vx * vz)
	normals.resize(vx * vz)
	colors.resize(vx * vz)

	var idx: int = 0
	for gz in range(vz):
		var z: float = -hz + float(gz) * sz
		for gx in range(vx):
			var x: float = -hx + float(gx) * sx
			var y: float = terrain.get_height(x, z)
			positions[idx] = Vector3(x, y, z)
			normals[idx] = terrain.get_normal(x, z)
			colors[idx] = _sample_terrain_color(terrain, x, z, y)
			idx += 1

	indices.resize(GRID_X * GRID_Z * 6)
	var ti: int = 0
	for gz in range(GRID_Z):
		for gx in range(GRID_X):
			var i0: int = gz * vx + gx
			var i1: int = i0 + 1
			var i2: int = i0 + vx
			var i3: int = i2 + 1
			indices[ti] = i0
			indices[ti + 1] = i1
			indices[ti + 2] = i2
			indices[ti + 3] = i1
			indices[ti + 4] = i3
			indices[ti + 5] = i2
			ti += 6

	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = positions
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices

	var mesh: ArrayMesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func _sample_terrain_color(terrain: CampaignTerrain, x: float, z: float, y: float) -> Color:
	if y <= 0.12:
		return Color(0.20, 0.28, 0.34) # submerged sea floor

	# Check named lakes & oases first
	var lake_kind: String = terrain.get_lake_kind_at(x, z)
	if lake_kind == "alpine":
		return Color(0.18, 0.36, 0.48)
	elif lake_kind == "salt":
		return Color(0.68, 0.78, 0.78) # 咸湖 pale turquoise salt pan
	elif lake_kind == "oasis":
		return Color(0.24, 0.52, 0.46) # 绿洲泉水

	var w: Dictionary = terrain.get_biome_weights(x, z)
	# Painterly desaturated medieval tabletop palette per realm (v3 cartography)
	var c_temp: Color = Color(0.41, 0.50, 0.28) # Aurelia & Crownlands lush meadow
	var c_high: Color = Color(0.35, 0.43, 0.30) # Greystone moss highland
	var c_valg: Color = Color(0.31, 0.41, 0.37) # Valgard misty frost-pine coast
	var c_snow: Color = Color(0.84, 0.87, 0.91) # Frostmarch snowfield
	var c_step: Color = Color(0.66, 0.51, 0.31) # Ashland warm ochre steppe
	var c_dese: Color = Color(0.82, 0.69, 0.44) # Solari golden sand sea

	var col: Color = (
		c_temp * float(w["temperate"])
		+ c_high * float(w["highland"])
		+ c_valg * float(w["valgard"])
		+ c_snow * float(w["snow"])
		+ c_step * float(w["steppe"])
		+ c_dese * float(w["desert"])
	)

	# Forest canopy undertone so wooded regions read clearly even at high zoom
	var fd: float = terrain.get_forest_density(x, z)
	if fd > 0.12:
		var canopy_col: Color = Color(0.22, 0.32, 0.19) if float(w["snow"]) < 0.45 else Color(0.25, 0.36, 0.33)
		col = col.lerp(canopy_col, clampf(fd * 0.42, 0.0, 0.38))

	# Subtle organic ground grain variation + desert dune ripple
	var grain: float = sin(x * 0.21 + z * 0.17) * cos(x * 0.11 - z * 0.19) * 0.042
	if float(w["desert"]) > 0.45:
		grain += sin((x * 0.32 + z * 0.14) * 1.1) * 0.032
	col = Color(clampf(col.r + grain, 0.0, 1.0), clampf(col.g + grain, 0.0, 1.0), clampf(col.b + grain * 0.7, 0.0, 1.0))

	# Sandy / pebbled coastal beach rim
	if y < 1.15:
		var beach_t: float = 1.0 - smoothstep(0.22, 1.15, y)
		var beach_col: Color = Color(0.68, 0.63, 0.48)
		col = col.lerp(beach_col, beach_t * 0.76)

	# Rocky mountain ridges (Redridge gets warm rust-red sandstone tint!) & snowy alpine summits
	var slope: float = terrain.get_slope(x, z)
	if slope > 0.09 or y > 5.4:
		var rock_t: float = clampf((slope - 0.07) * 3.6 + maxf(0.0, (y - 5.2) * 0.20), 0.0, 0.90)
		var is_redridge: bool = (x >= -42.0 and x <= 32.0 and z >= 56.0 and z <= 122.0)
		var rock_col: Color = Color(0.45, 0.43, 0.40)
		if is_redridge:
			rock_col = Color(0.56, 0.36, 0.27)
		elif float(w["desert"]) > 0.42:
			rock_col = Color(0.62, 0.49, 0.35)
		col = col.lerp(rock_col, rock_t)
	if y > 8.6:
		var cap_t: float = clampf((y - 8.6) / 3.2, 0.0, 0.92)
		col = col.lerp(Color(0.92, 0.94, 0.97), cap_t)

	# Scenic blue-slate river channels (major trunks visibly wider & deeper)
	var mrd: float = terrain.get_major_river_distance(x, z)
	var rd: float = terrain.get_river_distance(x, z)
	if mrd < 4.2 and y > 0.25:
		var mr_t: float = 1.0 - smoothstep(0.9, 4.2, mrd)
		col = col.lerp(Color(0.16, 0.36, 0.50), mr_t * 0.92)
	elif rd < 2.8 and y > 0.30:
		var riv_t: float = 1.0 - smoothstep(0.6, 2.8, rd)
		col = col.lerp(Color(0.22, 0.42, 0.54), riv_t * 0.82)

	return col


func _build_sea_plane(terrain: CampaignTerrain) -> void:
	var sea: MeshInstance3D = MeshInstance3D.new()
	sea.name = "SeaPlane"
	var pm: PlaneMesh = PlaneMesh.new()
	pm.size = Vector2(terrain.half_x * 2.04, terrain.half_z * 2.04)
	sea.mesh = pm
	sea.position = Vector3(0.0, 0.16, 0.0)

	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = Color(0.16, 0.29, 0.38, 0.92)
	mat.roughness = 0.28
	mat.metallic = 0.14
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sea.material_override = mat
	sea.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(sea)


func _build_sandbox_table_frame(terrain: CampaignTerrain) -> void:
	## Physical medieval war-room wooden diorama frame around the 6-kingdom sea border.
	var frame_root: Node3D = Node3D.new()
	frame_root.name = "SandboxTableFrame"
	add_child(frame_root)

	var wood_frame_mat: StandardMaterial3D = StandardMaterial3D.new()
	wood_frame_mat.albedo_color = Color(0.24, 0.16, 0.10)
	wood_frame_mat.roughness = 0.72

	var brass_mat: StandardMaterial3D = StandardMaterial3D.new()
	brass_mat.albedo_color = Color(0.76, 0.60, 0.26)
	brass_mat.metallic = 0.65
	brass_mat.roughness = 0.36

	var hx: float = terrain.half_x + 3.0
	var hz: float = terrain.half_z + 3.0
	var rim_w: float = 6.5
	var rim_h: float = 5.4
	var rim_y: float = -1.2

	var sides: Array[Array] = [
		[Vector3(0.0, rim_y, -hz), Vector3(hx * 2.0 + rim_w, rim_h, rim_w)],
		[Vector3(0.0, rim_y, hz), Vector3(hx * 2.0 + rim_w, rim_h, rim_w)],
		[Vector3(-hx, rim_y, 0.0), Vector3(rim_w, rim_h, hz * 2.0)],
		[Vector3(hx, rim_y, 0.0), Vector3(rim_w, rim_h, hz * 2.0)],
	]
	for spec in sides:
		var mi: MeshInstance3D = MeshInstance3D.new()
		var bm: BoxMesh = BoxMesh.new()
		bm.size = spec[1] as Vector3
		mi.mesh = bm
		mi.position = spec[0] as Vector3
		mi.material_override = wood_frame_mat
		frame_root.add_child(mi)

	# 4 antique brass corner studs
	for cx in [-hx, hx]:
		for cz in [-hz, hz]:
			var stud: MeshInstance3D = MeshInstance3D.new()
			var bm_s: BoxMesh = BoxMesh.new()
			bm_s.size = Vector3(8.2, rim_h + 0.6, 8.2)
			stud.mesh = bm_s
			stud.position = Vector3(cx, rim_y + 0.15, cz)
			stud.material_override = brass_mat
			frame_root.add_child(stud)


func _build_trade_roads(campaign: CampaignWorld) -> void:
	## Curved data-driven trade road ribbons (trunk stone highways & secondary trails) from world_geography.json.
	var road_splines: Array[Dictionary] = campaign.terrain.get_road_splines()
	if road_splines.is_empty():
		return

	var st_trunk: SurfaceTool = SurfaceTool.new()
	st_trunk.begin(Mesh.PRIMITIVE_TRIANGLES)
	var st_sec: SurfaceTool = SurfaceTool.new()
	st_sec.begin(Mesh.PRIMITIVE_TRIANGLES)
	var trunk_tris: int = 0
	var sec_tris: int = 0

	for r in road_splines:
		var pts: PackedVector2Array = r.get("pts", PackedVector2Array())
		if pts.size() < 2:
			continue
		var is_trunk: bool = bool(r.get("is_trunk", false))
		var half_w: float = 1.05 if is_trunk else 0.62
		var st: SurfaceTool = st_trunk if is_trunk else st_sec
		for i in range(pts.size() - 1):
			var p0: Vector2 = pts[i]
			var p1: Vector2 = pts[i + 1]
			var seg_v: Vector2 = p1 - p0
			var seg_len: float = seg_v.length()
			if seg_len < 0.05:
				continue
			var seg_d: Vector2 = seg_v / seg_len
			var seg_r: Vector2 = Vector2(-seg_d.y, seg_d.x) * half_w

			var a0: Vector2 = p0 - seg_r
			var b0: Vector2 = p0 + seg_r
			var a1: Vector2 = p1 - seg_r
			var b1: Vector2 = p1 + seg_r

			var y_off: float = 0.19 if is_trunk else 0.15
			var va0: Vector3 = Vector3(a0.x, maxf(0.22, campaign.terrain.get_height(a0.x, a0.y)) + y_off, a0.y)
			var vb0: Vector3 = Vector3(b0.x, maxf(0.22, campaign.terrain.get_height(b0.x, b0.y)) + y_off, b0.y)
			var va1: Vector3 = Vector3(a1.x, maxf(0.22, campaign.terrain.get_height(a1.x, a1.y)) + y_off, a1.y)
			var vb1: Vector3 = Vector3(b1.x, maxf(0.22, campaign.terrain.get_height(b1.x, b1.y)) + y_off, b1.y)

			st.set_normal(Vector3.UP)
			st.add_vertex(va0)
			st.add_vertex(vb0)
			st.add_vertex(va1)
			st.add_vertex(vb0)
			st.add_vertex(vb1)
			st.add_vertex(va1)
			if is_trunk:
				trunk_tris += 2
			else:
				sec_tris += 2

	if trunk_tris > 0:
		var trunk_mi: MeshInstance3D = MeshInstance3D.new()
		trunk_mi.name = "TradeRoads"
		trunk_mi.mesh = st_trunk.commit()
		var tmat: StandardMaterial3D = StandardMaterial3D.new()
		tmat.albedo_color = Color(0.64, 0.56, 0.41, 0.90)
		tmat.roughness = 0.94
		tmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		trunk_mi.material_override = tmat
		trunk_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(trunk_mi)

	if sec_tris > 0:
		var sec_mi: MeshInstance3D = MeshInstance3D.new()
		sec_mi.name = "SecondaryRoads"
		sec_mi.mesh = st_sec.commit()
		var smat: StandardMaterial3D = StandardMaterial3D.new()
		smat.albedo_color = Color(0.55, 0.47, 0.34, 0.78)
		smat.roughness = 0.96
		smat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		sec_mi.material_override = smat
		sec_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(sec_mi)


func _build_stone_bridges(campaign: CampaignWorld) -> void:
	## 3D medieval arched stone bridges / timber fords marking legal crossings over major rivers.
	if campaign.terrain.bridges.is_empty():
		return
	var b_root: Node3D = Node3D.new()
	b_root.name = "StoneBridgesRoot"
	add_child(b_root)

	for br in campaign.terrain.bridges:
		var bx: float = float(br.get("x", 0.0))
		var bz: float = float(br.get("z", 0.0))
		var ang_deg: float = float(br.get("angle_deg", 0.0))
		var gy: float = maxf(0.45, campaign.terrain.get_height(bx, bz))

		var bnode: Node3D = Node3D.new()
		bnode.name = "Bridge_" + String(br.get("id", "b"))
		bnode.position = Vector3(bx, gy + 0.18, bz)
		bnode.rotation_degrees = Vector3(0.0, ang_deg, 0.0)
		b_root.add_child(bnode)

		# Stone deck spanning the river
		var deck: MeshInstance3D = MeshInstance3D.new()
		var dm: BoxMesh = BoxMesh.new()
		dm.size = Vector3(7.6, 0.55, 2.35)
		deck.mesh = dm
		deck.position = Vector3(0.0, 0.38, 0.0)
		deck.material_override = _stone_mat
		bnode.add_child(deck)

		# Two low stone parapets + corner bollards
		for pz in [-1.02, 1.02]:
			var rail: MeshInstance3D = MeshInstance3D.new()
			var rm: BoxMesh = BoxMesh.new()
			rm.size = Vector3(7.4, 0.52, 0.28)
			rail.mesh = rm
			rail.position = Vector3(0.0, 0.85, pz)
			rail.material_override = _stone_mat
			bnode.add_child(rail)

		for px in [-3.4, 3.4]:
			var pier: MeshInstance3D = MeshInstance3D.new()
			var pm: BoxMesh = BoxMesh.new()
			pm.size = Vector3(0.75, 1.25, 2.6)
			pier.mesh = pm
			pier.position = Vector3(px, 0.2, 0.0)
			pier.material_override = _stone_mat
			bnode.add_child(pier)


func _build_batched_props(campaign: CampaignWorld) -> void:
	## Scatters batched hand-painted pine trees, oak trees, and boulders cleanly across the 480x350 continent.
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 987651

	var pine_xforms: Array[Transform3D] = []
	var oak_xforms: Array[Transform3D] = []
	var rock_xforms: Array[Transform3D] = []
	var hx: float = campaign.terrain.half_x - 14.0
	var hz: float = campaign.terrain.half_z - 14.0

	for _i in range(4200):
		var x: float = rng.randf_range(-hx, hx)
		var z: float = rng.randf_range(-hz, hz)
		if campaign.terrain.is_in_sea(x, z):
			continue
		if not campaign.terrain.get_lake_kind_at(x, z).is_empty():
			continue
		var y: float = campaign.terrain.get_height(x, z)
		if y < 1.15 or campaign.terrain.get_river_distance(x, z) < 3.4 or campaign.terrain.get_road_distance(x, z) < 2.2:
			continue

		# Keep clear of all 102 settlements
		var near_s: bool = false
		for s in campaign.settlements:
			var dx: float = x - s.pos.x
			var dz: float = z - s.pos.y
			if dx * dx + dz * dz < 25.0:
				near_s = true
				break
		if near_s:
			continue

		var biome: String = campaign.terrain.get_biome(x, z)
		if y > 6.4 or (biome == "highland" and rng.randf() < 0.18):
			if rng.randf() < 0.65:
				var rs: float = rng.randf_range(1.7, 3.2)
				rock_xforms.append(Transform3D(Basis.from_scale(Vector3(rs, rs, rs)), Vector3(x, y + rs * 0.35, z)))
			continue

		var fd: float = campaign.terrain.get_forest_density(x, z)
		if fd <= 0.05 or rng.randf() > fd * 0.85:
			continue

		var ts: float = rng.randf_range(2.2, 3.6)
		var xf: Transform3D = Transform3D(Basis.from_scale(Vector3(ts, ts, ts)), Vector3(x, y + ts * 0.45, z))
		if biome == "snow" or biome == "highland" or biome == "valgard":
			pine_xforms.append(xf)
		else:
			if rng.randf() < 0.68:
				oak_xforms.append(xf)
			else:
				pine_xforms.append(xf)

	_spawn_billboard_multimesh("PineForests", PROP_PINE_PATH, pine_xforms, Color(0.92, 0.96, 0.94))
	_spawn_billboard_multimesh("OakForests", PROP_OAK_PATH, oak_xforms, Color(0.95, 0.94, 0.88))
	_spawn_billboard_multimesh("MountainRocks", PROP_ROCK_PATH, rock_xforms, Color(0.88, 0.86, 0.82))


func _spawn_billboard_multimesh(node_name: String, tex_path: String, xforms: Array[Transform3D], tint: Color) -> void:
	if xforms.is_empty():
		return
	var tex: Texture2D = ViewAssetUtils.load_texture(tex_path)
	if tex == null:
		return
	var qm: QuadMesh = QuadMesh.new()
	qm.size = Vector2(1.0, 1.0)
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_texture = tex
	mat.albedo_color = tint
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	mat.alpha_scissor_threshold = 0.42
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
	mat.billboard_keep_scale = true
	mat.roughness = 0.95

	var mm: MultiMesh = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = qm
	mm.instance_count = xforms.size()
	for i in range(xforms.size()):
		mm.set_instance_transform(i, xforms[i])

	var mmi: MultiMeshInstance3D = MultiMeshInstance3D.new()
	mmi.name = node_name
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)


func _build_settlement_miniatures(campaign: CampaignWorld) -> void:
	var s_root: Node3D = Node3D.new()
	s_root.name = "SettlementsRoot"
	add_child(s_root)

	for s in campaign.settlements:
		var node: Node3D = Node3D.new()
		node.name = "Settlement_" + s.id
		var gy: float = campaign.terrain.get_height(s.pos.x, s.pos.y)
		node.position = Vector3(s.pos.x, gy, s.pos.y)
		s_root.add_child(node)

		var roof_mat: StandardMaterial3D = _roof_mats.get(s.faction_id, _stone_mat) as StandardMaterial3D
		var trim_mat: StandardMaterial3D = _trim_mats.get(s.faction_id, _wood_mat) as StandardMaterial3D
		var fdef: Dictionary = campaign.registry.get_faction(s.faction_id)
		var f_sec: Color = Color.from_string(String(fdef.get("secondary_color", "#D4A338")), Color(0.90, 0.78, 0.42))

		var label_y: float = 4.6
		if s.kind == "town":
			_add_town_miniature(node, roof_mat, trim_mat)
			label_y = 6.8
		elif s.kind == "castle":
			_add_castle_miniature(node, roof_mat, trim_mat)
			label_y = 5.6
		else:
			_add_village_miniature(node, roof_mat, trim_mat)
			label_y = 3.8

		var lbl: Label3D = Label3D.new()
		lbl.name = "NameLabel"
		lbl.text = s.name_zh
		lbl.position = Vector3(0.0, label_y, 0.0)
		lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lbl.no_depth_test = true
		lbl.fixed_size = false
		lbl.pixel_size = 0.017 if s.kind == "town" else (0.0135 if s.kind == "castle" else 0.0115)
		lbl.font_size = 44 if s.kind == "town" else (34 if s.kind == "castle" else 28)
		lbl.outline_size = 9
		lbl.outline_modulate = Color(0.06, 0.05, 0.04, 0.95)
		lbl.modulate = f_sec.lerp(Color.WHITE, 0.35) if s.kind != "village" else Color(0.92, 0.90, 0.82)
		# Distance-based LOD so zoomed-out continental overview stays uncluttered across 102 settlements
		lbl.visibility_range_end = 560.0 if s.kind == "town" else (275.0 if s.kind == "castle" else 175.0)
		lbl.visibility_range_end_margin = 24.0
		lbl.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		node.add_child(lbl)

		settlement_nodes[s.id] = {
			"root": node,
			"label": lbl,
		}

	refresh_settlement_badges(campaign)


func _add_town_miniature(parent: Node3D, roof_mat: Material, trim_mat: Material) -> void:
	# Octagonal stone curtain wall ring
	var wall: MeshInstance3D = MeshInstance3D.new()
	var w_cyl: CylinderMesh = CylinderMesh.new()
	w_cyl.top_radius = 2.65
	w_cyl.bottom_radius = 2.90
	w_cyl.height = 1.45
	w_cyl.radial_segments = 8
	wall.mesh = w_cyl
	wall.position = Vector3(0.0, 0.65, 0.0)
	wall.material_override = _stone_mat
	parent.add_child(wall)

	# Central citadel keep + pointed colored roof
	var keep: MeshInstance3D = MeshInstance3D.new()
	var k_box: BoxMesh = BoxMesh.new()
	k_box.size = Vector3(2.0, 3.0, 2.0)
	keep.mesh = k_box
	keep.position = Vector3(0.0, 1.5, 0.0)
	keep.material_override = _stone_mat
	parent.add_child(keep)

	var spire: MeshInstance3D = MeshInstance3D.new()
	var s_cone: CylinderMesh = CylinderMesh.new()
	s_cone.top_radius = 0.08
	s_cone.bottom_radius = 1.55
	s_cone.height = 1.6
	s_cone.radial_segments = 4
	spire.mesh = s_cone
	spire.position = Vector3(0.0, 3.75, 0.0)
	spire.rotation_degrees = Vector3(0.0, 45.0, 0.0)
	spire.material_override = roof_mat
	parent.add_child(spire)

	# 3 surrounding corner watchtowers
	for ang_deg in [30.0, 150.0, 270.0]:
		var rad: float = deg_to_rad(ang_deg)
		var tx: float = cos(rad) * 2.25
		var tz: float = sin(rad) * 2.25
		var tow: MeshInstance3D = MeshInstance3D.new()
		var tc: CylinderMesh = CylinderMesh.new()
		tc.top_radius = 0.55
		tc.bottom_radius = 0.62
		tc.height = 2.1
		tc.radial_segments = 6
		tow.mesh = tc
		tow.position = Vector3(tx, 1.05, tz)
		tow.material_override = _stone_mat
		parent.add_child(tow)

		var cap: MeshInstance3D = MeshInstance3D.new()
		var cc: CylinderMesh = CylinderMesh.new()
		cc.top_radius = 0.05
		cc.bottom_radius = 0.68
		cc.height = 0.85
		cc.radial_segments = 6
		cap.mesh = cc
		cap.position = Vector3(tx, 2.45, tz)
		cap.material_override = roof_mat
		parent.add_child(cap)

	_add_banner_pole(parent, Vector3(0.0, 4.5, 0.0), 1.7, roof_mat, trim_mat)


func _add_castle_miniature(parent: Node3D, roof_mat: Material, trim_mat: Material) -> void:
	var base: MeshInstance3D = MeshInstance3D.new()
	var bm: BoxMesh = BoxMesh.new()
	bm.size = Vector3(2.8, 1.5, 2.5)
	base.mesh = bm
	base.position = Vector3(0.0, 0.72, 0.0)
	base.material_override = _stone_mat
	parent.add_child(base)

	var tower: MeshInstance3D = MeshInstance3D.new()
	var tm: CylinderMesh = CylinderMesh.new()
	tm.top_radius = 0.92
	tm.bottom_radius = 1.02
	tm.height = 2.7
	tm.radial_segments = 8
	tower.mesh = tm
	tower.position = Vector3(-0.35, 1.4, -0.25)
	tower.material_override = _stone_mat
	parent.add_child(tower)

	var roof: MeshInstance3D = MeshInstance3D.new()
	var rm: CylinderMesh = CylinderMesh.new()
	rm.top_radius = 0.06
	rm.bottom_radius = 1.1
	rm.height = 1.05
	rm.radial_segments = 8
	roof.mesh = rm
	roof.position = Vector3(-0.35, 3.22, -0.25)
	roof.material_override = roof_mat
	parent.add_child(roof)

	_add_banner_pole(parent, Vector3(0.75, 1.5, 0.55), 2.1, roof_mat, trim_mat)


func _add_village_miniature(parent: Node3D, roof_mat: Material, trim_mat: Material) -> void:
	var offsets: Array[Vector3] = [
		Vector3(-0.85, 0.0, -0.45),
		Vector3(0.82, 0.0, -0.35),
		Vector3(0.05, 0.0, 0.82),
	]
	for off in offsets:
		var hut: MeshInstance3D = MeshInstance3D.new()
		var hb: BoxMesh = BoxMesh.new()
		hb.size = Vector3(0.95, 0.72, 0.82)
		hut.mesh = hb
		hut.position = off + Vector3(0.0, 0.36, 0.0)
		hut.material_override = _wood_mat
		parent.add_child(hut)

		var rf: MeshInstance3D = MeshInstance3D.new()
		var rc: CylinderMesh = CylinderMesh.new()
		rc.top_radius = 0.06
		rc.bottom_radius = 0.72
		rc.height = 0.58
		rc.radial_segments = 4
		rf.mesh = rc
		rf.position = off + Vector3(0.0, 0.98, 0.0)
		rf.rotation_degrees = Vector3(0.0, 45.0, 0.0)
		rf.material_override = roof_mat
		parent.add_child(rf)

	_add_banner_pole(parent, Vector3(0.0, 0.2, 0.0), 1.9, roof_mat, trim_mat)


func _add_banner_pole(parent: Node3D, base_pos: Vector3, pole_h: float, flag_mat: Material, trim_mat: Material) -> void:
	var pole: MeshInstance3D = MeshInstance3D.new()
	var pm: CylinderMesh = CylinderMesh.new()
	pm.top_radius = 0.06
	pm.bottom_radius = 0.07
	pm.height = pole_h
	pole.mesh = pm
	pole.position = base_pos + Vector3(0.0, pole_h * 0.5, 0.0)
	pole.material_override = trim_mat
	parent.add_child(pole)

	var flag: MeshInstance3D = MeshInstance3D.new()
	var fm: BoxMesh = BoxMesh.new()
	fm.size = Vector3(1.1, 0.58, 0.08)
	flag.mesh = fm
	flag.position = base_pos + Vector3(0.55, pole_h - 0.32, 0.0)
	flag.material_override = flag_mat
	parent.add_child(flag)


func _build_outdoor_landmarks(campaign: CampaignWorld) -> void:
	## 7 outdoor historical landmarks from the worldbuilding bible (golden stone obelisks + gold plaques).
	if campaign.terrain.landmarks.is_empty():
		return
	var l_root: Node3D = Node3D.new()
	l_root.name = "LandmarksRoot"
	add_child(l_root)

	for lm_var in campaign.terrain.landmarks:
		var lm: Dictionary = lm_var as Dictionary
		var lid: String = String(lm.get("id", "lm"))
		var lpos: Vector2 = lm.get("pos", Vector2.ZERO)
		var gy: float = maxf(0.35, campaign.terrain.get_height(lpos.x, lpos.y))

		var node: Node3D = Node3D.new()
		node.name = "Landmark_" + lid
		node.position = Vector3(lpos.x, gy, lpos.y)
		l_root.add_child(node)

		# Tiered stone plinth + gilded obelisk spire
		var plinth: MeshInstance3D = MeshInstance3D.new()
		var pm: CylinderMesh = CylinderMesh.new()
		pm.top_radius = 1.25
		pm.bottom_radius = 1.55
		pm.height = 0.75
		pm.radial_segments = 6
		plinth.mesh = pm
		plinth.position = Vector3(0.0, 0.35, 0.0)
		plinth.material_override = _stone_mat
		node.add_child(plinth)

		var spire: MeshInstance3D = MeshInstance3D.new()
		var sm: CylinderMesh = CylinderMesh.new()
		sm.top_radius = 0.14
		sm.bottom_radius = 0.65
		sm.height = 3.2
		sm.radial_segments = 4
		spire.mesh = sm
		spire.position = Vector3(0.0, 2.25, 0.0)
		spire.rotation_degrees = Vector3(0.0, 45.0, 0.0)
		spire.material_override = _gold_mat
		node.add_child(spire)

		var lbl: Label3D = Label3D.new()
		lbl.name = "LandmarkLabel"
		lbl.text = "★ %s" % String(lm.get("name_zh", lid))
		lbl.position = Vector3(0.0, 4.75, 0.0)
		lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lbl.no_depth_test = true
		lbl.pixel_size = 0.0125
		lbl.font_size = 30
		lbl.outline_size = 8
		lbl.outline_modulate = Color(0.07, 0.05, 0.03, 0.94)
		lbl.modulate = Color(0.96, 0.86, 0.56, 0.96)
		lbl.visibility_range_end = 260.0
		lbl.visibility_range_end_margin = 24.0
		lbl.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		node.add_child(lbl)

		landmark_nodes[lid] = {
			"root": node,
			"label": lbl,
			"data": lm,
		}


func _build_kingdom_realm_labels(campaign: CampaignWorld) -> void:
	## Cartographic map-style watermarks for Realms, Seas, Mountain Ranges & Major Rivers.
	var labels_cfg: Dictionary = campaign.terrain.map_labels
	var realms: Array = labels_cfg.get("realms", []) as Array
	for r_var in realms:
		var r: Dictionary = r_var as Dictionary
		var fid: String = String(r.get("faction_id", ""))
		var fdef: Dictionary = campaign.registry.get_faction(fid)
		var lx: float = float(r.get("x", 0.0))
		var lz: float = float(r.get("z", 0.0))
		var sc: float = float(r.get("scale", 1.0))
		var max_gy: float = _sample_label_footprint_height(campaign.terrain, lx, lz, 12.0, 3.5)
		var lbl: Label3D = Label3D.new()
		lbl.text = String(r.get("name_zh", fdef.get("name_zh", fid)))
		lbl.position = Vector3(lx, max_gy + 1.05, lz)
		lbl.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
		lbl.pixel_size = 0.052 * sc
		lbl.font_size = 68
		lbl.outline_size = 12
		lbl.outline_modulate = Color(0.08, 0.07, 0.05, 0.74)
		var fcol: Color = Color.from_string(String(fdef.get("secondary_color", "#D4A338")), Color(0.92, 0.84, 0.58))
		lbl.modulate = Color(fcol.r, fcol.g, fcol.b, 0.66)
		add_child(lbl)

	var seas: Array = labels_cfg.get("seas", []) as Array
	for s_var in seas:
		var sd: Dictionary = s_var as Dictionary
		var sx: float = float(sd.get("x", 0.0))
		var sz: float = float(sd.get("z", 0.0))
		var gy_s: float = maxf(0.18, campaign.terrain.get_height(sx, sz))
		var slbl: Label3D = Label3D.new()
		slbl.text = String(sd.get("name_zh", ""))
		slbl.position = Vector3(sx, gy_s + 0.85, sz)
		slbl.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
		slbl.pixel_size = 0.046
		slbl.font_size = 58
		slbl.outline_size = 8
		slbl.outline_modulate = Color(0.05, 0.11, 0.16, 0.65)
		slbl.modulate = Color(0.66, 0.80, 0.88, 0.55)
		add_child(slbl)

	var geos: Array = labels_cfg.get("geography", []) as Array
	for g_var in geos:
		var gd: Dictionary = g_var as Dictionary
		var gx: float = float(gd.get("x", 0.0))
		var gz: float = float(gd.get("z", 0.0))
		var gkind: String = String(gd.get("kind", "mountain"))
		var max_gy_g: float = _sample_label_footprint_height(campaign.terrain, gx, gz, 8.0, 2.5)
		var glbl: Label3D = Label3D.new()
		glbl.text = String(gd.get("name_zh", ""))
		glbl.position = Vector3(gx, max_gy_g + 1.15, gz)
		glbl.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
		glbl.pixel_size = 0.030
		glbl.font_size = 44
		glbl.outline_size = 8
		glbl.outline_modulate = Color(0.06, 0.06, 0.05, 0.78)
		glbl.modulate = Color(0.56, 0.78, 0.90, 0.72) if gkind == "river" else Color(0.86, 0.82, 0.74, 0.72)
		add_child(glbl)


func _sample_label_footprint_height(terrain: CampaignTerrain, lx: float, lz: float, half_w: float, half_d: float) -> float:
	var max_gy: float = maxf(0.18, terrain.get_height(lx, lz))
	for ox in [-half_w, 0.0, half_w]:
		for oz in [-half_d, 0.0, half_d]:
			max_gy = maxf(max_gy, terrain.get_height(lx + ox, lz + oz))
	return max_gy
