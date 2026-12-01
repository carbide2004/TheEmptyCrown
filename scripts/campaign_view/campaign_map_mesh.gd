class_name CampaignMapMesh
extends Node3D
## Builds the 3D rotatable tabletop sandbox diorama for Calardia's 6-kingdom continent:
## - Sculpted vertex-colored 6-biome terrain mesh + shallow shoreline & river tints
## - Medieval sea plane + carved dark-oak tabletop sandbox border frame
## - Batched hand-painted pine/oak forests & rocky crags via MultiMeshInstance3D
## - Trade road ribbons connecting major towns & castles
## - Distinct 3D miniatures & faction banners for all 36 settlements (Towns, Castles, Villages)

const GRID_X: int = 144
const GRID_Z: int = 108

const PROP_PINE_PATH: String = "res://assets/sprites/props/pine_tree.png"
const PROP_OAK_PATH: String = "res://assets/sprites/props/oak_tree.png"
const PROP_ROCK_PATH: String = "res://assets/sprites/props/rock_boulder.png"
const TEX_STONE_PATH: String = "res://assets/textures/castle_stone.png"
const TEX_WOOD_PATH: String = "res://assets/textures/castle_wood.png"

var settlement_nodes: Dictionary = {} # settlement_id -> Dictionary {root, label, recruit_badge}
var _stone_mat: StandardMaterial3D
var _wood_mat: StandardMaterial3D
var _roof_mats: Dictionary = {} # faction_id -> StandardMaterial3D
var _trim_mats: Dictionary = {} # faction_id -> StandardMaterial3D


func build_world_map(campaign: CampaignWorld) -> void:
	for ch in get_children():
		ch.queue_free()
	settlement_nodes.clear()
	_roof_mats.clear()
	_trim_mats.clear()

	_init_shared_materials(campaign.registry)

	# 1. Sculpted 6-kingdom continent terrain mesh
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

	# 4. Trade roads connecting the 6 kingdom towns & key castles
	_build_trade_roads(campaign)

	# 5. Batched 2.5D hand-painted forests & mountain crags
	_build_batched_props(campaign)

	# 6. 3D miniatures + floating nameplates for all 36 settlements
	_build_settlement_miniatures(campaign)

	# 7. Subtle 3D Kingdom Territory watermarks floating gently above each realm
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
		return Color(0.24, 0.30, 0.34) # submerged sea floor

	var w: Dictionary = terrain.get_biome_weights(x, z)
	# Painterly desaturated medieval tabletop palette per realm
	var c_temp: Color = Color(0.42, 0.50, 0.28) # Aurelia lush meadow green
	var c_high: Color = Color(0.35, 0.43, 0.31) # Greystone moss highland
	var c_valg: Color = Color(0.32, 0.42, 0.38) # Valgard misty frost-pine coast
	var c_snow: Color = Color(0.84, 0.87, 0.90) # Frostmarch snowfield
	var c_step: Color = Color(0.66, 0.50, 0.30) # Ashland terracotta ochre steppe
	var c_dese: Color = Color(0.80, 0.67, 0.42) # Solari warm golden desert

	var col: Color = (
		c_temp * float(w["temperate"])
		+ c_high * float(w["highland"])
		+ c_valg * float(w["valgard"])
		+ c_snow * float(w["snow"])
		+ c_step * float(w["steppe"])
		+ c_dese * float(w["desert"])
	)

	# Subtle organic ground grain variation
	var grain: float = sin(x * 0.27 + z * 0.19) * cos(x * 0.14 - z * 0.23) * 0.045
	col = Color(clampf(col.r + grain, 0.0, 1.0), clampf(col.g + grain, 0.0, 1.0), clampf(col.b + grain * 0.7, 0.0, 1.0))

	# Sandy / pebbled coastal beach rim
	if y < 1.15:
		var beach_t: float = 1.0 - smoothstep(0.25, 1.15, y)
		var beach_col: Color = Color(0.68, 0.63, 0.48)
		col = col.lerp(beach_col, beach_t * 0.78)

	# Rocky slopes & snowy alpine summits
	var slope: float = terrain.get_slope(x, z)
	if slope > 0.10 or y > 5.8:
		var rock_t: float = clampf((slope - 0.08) * 3.8 + maxf(0.0, (y - 5.4) * 0.22), 0.0, 0.88)
		var rock_col: Color = Color(0.45, 0.43, 0.40) if float(w["desert"]) < 0.45 else Color(0.60, 0.48, 0.34)
		col = col.lerp(rock_col, rock_t)
	if y > 8.2:
		var cap_t: float = clampf((y - 8.2) / 3.0, 0.0, 0.92)
		col = col.lerp(Color(0.92, 0.94, 0.97), cap_t)

	# Scenic blue-slate river channels
	var rd: float = terrain.get_river_distance(x, z)
	if rd < 3.6 and y > 0.35:
		var riv_t: float = 1.0 - smoothstep(0.8, 3.6, rd)
		col = col.lerp(Color(0.22, 0.42, 0.54), riv_t * 0.85)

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
	## Subtle dirt road ribbons connecting major towns & neighboring castles.
	var road_pairs: Array[Array] = [
		["aurelia_capital", "aurelia_keep_1"],
		["aurelia_capital", "aurelia_keep_2"],
		["aurelia_capital", "greystone_city"],
		["aurelia_capital", "valgard_harbor"],
		["aurelia_keep_2", "ashland_keep_1"],
		["aurelia_keep_2", "frostmarch_keep_1"],
		["ashland_keep_1", "ashland_ordu"],
		["frostmarch_keep_1", "frostmarch_citadel"],
		["greystone_city", "greystone_keep_2"],
		["greystone_keep_2", "solari_keep_1"],
		["solari_keep_1", "solari_oasis"],
		["ashland_ordu", "solari_oasis"],
		["valgard_harbor", "valgard_keep_2"],
		["valgard_keep_2", "frostmarch_keep_1"],
	]

	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half_w: float = 0.75

	for pair in road_pairs:
		var s0: CampaignSettlement = campaign.get_settlement(String(pair[0]))
		var s1: CampaignSettlement = campaign.get_settlement(String(pair[1]))
		if s0 == null or s1 == null:
			continue
		var steps: int = 18
		var dir2: Vector2 = (s1.pos - s0.pos).normalized()
		var perp: Vector2 = Vector2(-dir2.y, dir2.x)
		for i in range(steps):
			var t0: float = float(i) / float(steps)
			var t1: float = float(i + 1) / float(steps)
			var bend0: float = sin(t0 * PI) * 2.8
			var bend1: float = sin(t1 * PI) * 2.8
			var p0: Vector2 = s0.pos.lerp(s1.pos, t0) + perp * bend0
			var p1: Vector2 = s0.pos.lerp(s1.pos, t1) + perp * bend1
			var seg_d: Vector2 = (p1 - p0).normalized()
			var seg_r: Vector2 = Vector2(-seg_d.y, seg_d.x) * half_w

			var a0: Vector2 = p0 - seg_r
			var b0: Vector2 = p0 + seg_r
			var a1: Vector2 = p1 - seg_r
			var b1: Vector2 = p1 + seg_r

			var va0: Vector3 = Vector3(a0.x, campaign.terrain.get_height(a0.x, a0.y) + 0.14, a0.y)
			var vb0: Vector3 = Vector3(b0.x, campaign.terrain.get_height(b0.x, b0.y) + 0.14, b0.y)
			var va1: Vector3 = Vector3(a1.x, campaign.terrain.get_height(a1.x, a1.y) + 0.14, a1.y)
			var vb1: Vector3 = Vector3(b1.x, campaign.terrain.get_height(b1.x, b1.y) + 0.14, b1.y)

			st.set_normal(Vector3.UP)
			st.add_vertex(va0)
			st.add_vertex(vb0)
			st.add_vertex(va1)
			st.add_vertex(vb0)
			st.add_vertex(vb1)
			st.add_vertex(va1)

	var road_mi: MeshInstance3D = MeshInstance3D.new()
	road_mi.name = "TradeRoads"
	road_mi.mesh = st.commit()
	var rmat: StandardMaterial3D = StandardMaterial3D.new()
	rmat.albedo_color = Color(0.56, 0.48, 0.34, 0.85)
	rmat.roughness = 0.96
	rmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	road_mi.material_override = rmat
	road_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(road_mi)


func _build_batched_props(campaign: CampaignWorld) -> void:
	## Scatters batched hand-painted pine trees, oak trees, and boulders cleanly across the 6 kingdoms.
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 987651

	var pine_xforms: Array[Transform3D] = []
	var oak_xforms: Array[Transform3D] = []
	var rock_xforms: Array[Transform3D] = []

	for _i in range(950):
		var x: float = rng.randf_range(-112.0, 112.0)
		var z: float = rng.randf_range(-80.0, 80.0)
		if campaign.terrain.is_in_sea(x, z):
			continue
		var y: float = campaign.terrain.get_height(x, z)
		if y < 1.2 or campaign.terrain.get_river_distance(x, z) < 4.0:
			continue

		# Keep clear of all 36 settlements
		var near_s: bool = false
		for s in campaign.settlements:
			if Vector2(x, z).distance_squared_to(s.pos) < 30.0:
				near_s = true
				break
		if near_s:
			continue

		var biome: String = campaign.terrain.get_biome(x, z)
		if y > 6.2 or (biome == "highland" and rng.randf() < 0.25):
			var rs: float = rng.randf_range(1.6, 3.0)
			rock_xforms.append(Transform3D(Basis.from_scale(Vector3(rs, rs, rs)), Vector3(x, y + rs * 0.35, z)))
			continue

		var fd: float = campaign.terrain.get_forest_density(x, z)
		if rng.randf() > fd * 0.72:
			continue

		var ts: float = rng.randf_range(2.1, 3.4)
		var xf: Transform3D = Transform3D(Basis.from_scale(Vector3(ts, ts, ts)), Vector3(x, y + ts * 0.45, z))
		if biome == "snow" or biome == "highland":
			pine_xforms.append(xf)
		else:
			if rng.randf() < 0.65:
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


func _build_kingdom_realm_labels(campaign: CampaignWorld) -> void:
	## Soft map-style kingdom titles laid flat across each of the 6 realms (visible when zoomed out).
	var realm_centers: Dictionary = {
		"aurelia": Vector2(-28.0, -1.0),
		"greystone": Vector2(-56.0, 48.0),
		"valgard": Vector2(-60.0, -45.0),
		"frostmarch": Vector2(52.0, -44.0),
		"ashland": Vector2(58.0, 8.0),
		"solari": Vector2(46.0, 48.0),
	}
	for fid in realm_centers.keys():
		var fdef: Dictionary = campaign.registry.get_faction(String(fid))
		var c: Vector2 = realm_centers[fid] as Vector2
		var lx: float = c.x
		var lz: float = c.y + 11.5
		# Sample max terrain height across the actual label footprint so hills/ridges never bury the text
		var max_gy: float = campaign.terrain.get_height(lx, lz)
		for ox in [-8.0, 0.0, 8.0]:
			for oz in [-2.5, 2.5]:
				max_gy = maxf(max_gy, campaign.terrain.get_height(lx + ox, lz + oz))
		var lbl: Label3D = Label3D.new()
		lbl.text = String(fdef.get("name_zh", fid))
		lbl.position = Vector3(lx, max_gy + 0.75, lz)
		lbl.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
		lbl.pixel_size = 0.042
		lbl.font_size = 64
		lbl.outline_size = 10
		lbl.outline_modulate = Color(0.08, 0.07, 0.05, 0.72)
		var fcol: Color = Color.from_string(String(fdef.get("secondary_color", "#D4A338")), Color(0.92, 0.84, 0.58))
		lbl.modulate = Color(fcol.r, fcol.g, fcol.b, 0.62)
		add_child(lbl)
