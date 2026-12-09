class_name CampaignMapMesh
extends Node3D
## Builds the 3D tabletop war-table diorama for the 480x350 Empty Crown continent (view layer only):
## - High-resolution sculpted terrain with a painterly world-space shader driven by two baked maps
##   (biome colour + height/coast/river/forest fields): mottled meadows, rock strata, snow caps,
##   beaches, riverbanks, visible sea floor and faint cartographic contour lines
## - Animated sea (depth-coloured shelves + shoreline foam), flowing river ribbons and still lakes
## - Terrain-hugging trade roads (cobbled trunk highways, rutted tracks) + arched stone bridges
## - Patchwork farmland around towns and villages
## - Batched 3D miniature vegetation (pines, snow pines, broadleaf with autumn accents, oasis palms),
##   boulders and mountain crags with per-instance tint and wind sway
## - Procedural biome-styled miniatures for all settlements (walled towns, motte castles, villages)
##   with waving faction banners and LOD nameplates
## - Historical landmarks + realm / sea / mountain cartographic watermarks

const GRID_X: int = 448
const GRID_Z: int = 328
const SEA_Y: float = 0.16
const VEGETATION_EXCLUSION_CELL: float = 12.0

const TERRAIN_SHADER_PATH: String = "res://assets/shaders/campaign_terrain.gdshader"
const WATER_SHADER_PATH: String = "res://assets/shaders/campaign_water.gdshader"
const FOLIAGE_SHADER_PATH: String = "res://assets/shaders/campaign_foliage.gdshader"
const ROAD_SHADER_PATH: String = "res://assets/shaders/campaign_road.gdshader"
const BANNER_SHADER_PATH: String = "res://assets/shaders/banner_cloth.gdshader"
const BANNER_TEX_DIR: String = "res://assets/textures/cinematic/banner_"
const TEX_STONE_PATH: String = "res://assets/textures/castle_stone.png"
const TEX_WOOD_PATH: String = "res://assets/textures/castle_wood.png"

var settlement_nodes: Dictionary = {} # settlement_id -> Dictionary {root, label, faction_id}
var landmark_nodes: Dictionary = {} # landmark_id -> Dictionary {root, label, data}
var _realm_labels: Dictionary[String, Label3D] = {}
var _stone_mat: StandardMaterial3D
var _wood_mat: StandardMaterial3D
var _gold_mat: StandardMaterial3D
var _field_tex: ImageTexture
var _biome_tex: ImageTexture
var _mini_mat: ShaderMaterial
var _field_plots: Array[Vector3] = [] # (x, z, radius) of farmland plots, to keep trees off the fields
var _field_plot_cells: Dictionary = {} # Vector2i -> Array[Vector3]

static var _menu_diorama_cache: Dictionary = {}


func build_world_map(campaign: CampaignWorld) -> void:
	for ch in get_children():
		remove_child(ch)
		ch.queue_free()
	settlement_nodes.clear()
	landmark_nodes.clear()
	_field_plots.clear()
	_field_plot_cells.clear()

	_init_shared_materials()
	_bake_map_textures(campaign.terrain)

	# 1. Sculpted continent terrain (painterly shader)
	var terrain_mi: MeshInstance3D = MeshInstance3D.new()
	terrain_mi.name = "ContinentTerrainMesh"
	terrain_mi.mesh = _build_continent_mesh(campaign.terrain)
	var t_mat: ShaderMaterial = ShaderMaterial.new()
	t_mat.shader = load(TERRAIN_SHADER_PATH) as Shader
	t_mat.set_shader_parameter("biome_tex", _biome_tex)
	t_mat.set_shader_parameter("field_tex", _field_tex)
	t_mat.set_shader_parameter("map_half", Vector2(campaign.terrain.half_x, campaign.terrain.half_z))
	t_mat.set_shader_parameter("sea_y", SEA_Y)
	terrain_mi.material_override = t_mat
	terrain_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(terrain_mi)

	# 2. Water: sea, lakes, rivers
	_build_sea_plane(campaign.terrain)
	_build_lakes(campaign.terrain)
	_build_rivers(campaign.terrain)

	# 3. Carved dark-oak tabletop border
	_build_sandbox_table_frame(campaign.terrain)

	# 4. Roads + bridges
	_build_trade_roads(campaign)
	_build_stone_bridges(campaign)

	# 5. Farmland, then vegetation (which avoids the fields)
	_build_farmland(campaign)
	_build_vegetation(campaign)

	# 6. Settlement miniatures + nameplates
	_build_settlement_miniatures(campaign)

	# 7. Landmarks + cartographic labels
	_build_outdoor_landmarks(campaign)
	_build_kingdom_realm_labels(campaign)
	refresh_settlement_badges(campaign)


func build_menu_diorama(registry: DataRegistry) -> void:
	## Lightweight, statically-cached 3D continent tabletop backdrop for Main Menu.
	## Avoids instantiating a full CampaignWorld, A* navgrid, 48k trees, or 102 village details.
	for ch in get_children():
		remove_child(ch)
		ch.queue_free()
	settlement_nodes.clear()
	landmark_nodes.clear()
	_field_plots.clear()
	_field_plot_cells.clear()

	_init_shared_materials()

	var terrain: CampaignTerrain
	var terrain_mesh: ArrayMesh
	if _menu_diorama_cache.is_empty():
		terrain = CampaignTerrain.new()
		terrain.configure_preview_only(5.0)
		var baked_tex: Dictionary = _bake_map_texture_buffers(terrain, 241, 176, 161, 118)
		var baked_mesh: Dictionary = _build_continent_mesh_arrays(terrain, 160, 120)
		_menu_diorama_cache = {
			"half_x": terrain.half_x,
			"half_z": terrain.half_z,
			"fw": baked_tex["fw"],
			"fh": baked_tex["fh"],
			"fbytes": baked_tex["fbytes"],
			"bw": baked_tex["bw"],
			"bh": baked_tex["bh"],
			"bbytes": baked_tex["bbytes"],
			"positions": baked_mesh["positions"],
			"normals": baked_mesh["normals"],
			"indices": baked_mesh["indices"],
		}
	else:
		terrain = CampaignTerrain.new()
		terrain.configure_preview_only(5.0)

	var fimg_c: Image = Image.create_from_data(
		int(_menu_diorama_cache["fw"]),
		int(_menu_diorama_cache["fh"]),
		false,
		Image.FORMAT_RGBAF,
		_menu_diorama_cache["fbytes"] as PackedByteArray
	)
	_field_tex = ImageTexture.create_from_image(fimg_c)
	var bimg_c: Image = Image.create_from_data(
		int(_menu_diorama_cache["bw"]),
		int(_menu_diorama_cache["bh"]),
		false,
		Image.FORMAT_RGBA8,
		_menu_diorama_cache["bbytes"] as PackedByteArray
	)
	_biome_tex = ImageTexture.create_from_image(bimg_c)
	terrain_mesh = ArrayMesh.new()
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _menu_diorama_cache["positions"] as PackedVector3Array
	arrays[Mesh.ARRAY_NORMAL] = _menu_diorama_cache["normals"] as PackedVector3Array
	arrays[Mesh.ARRAY_INDEX] = _menu_diorama_cache["indices"] as PackedInt32Array
	terrain_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)

	var terrain_mi: MeshInstance3D = MeshInstance3D.new()
	terrain_mi.name = "ContinentTerrainMesh"
	terrain_mi.mesh = terrain_mesh
	var t_mat: ShaderMaterial = ShaderMaterial.new()
	t_mat.shader = load(TERRAIN_SHADER_PATH) as Shader
	t_mat.set_shader_parameter("biome_tex", _biome_tex)
	t_mat.set_shader_parameter("field_tex", _field_tex)
	t_mat.set_shader_parameter("map_half", Vector2(terrain.half_x, terrain.half_z))
	t_mat.set_shader_parameter("sea_y", SEA_Y)
	terrain_mi.material_override = t_mat
	terrain_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(terrain_mi)

	_build_sea_plane(terrain)
	_build_lakes(terrain)
	_build_rivers(terrain)
	_build_sandbox_table_frame(terrain)
	_build_kingdom_realm_labels_from_terrain(terrain, registry)


func refresh_settlement_badges(campaign: CampaignWorld) -> void:
	for fid in _realm_labels:
		_realm_labels[fid].visible = not campaign.diplomacy.is_extinct(fid)
	var quest_target_ids: Dictionary = {}
	if campaign.quests != null:
		for q in campaign.quests.active:
			var t_sid: String = String(q.get("target_settlement_id", ""))
			if not t_sid.is_empty():
				quest_target_ids[t_sid] = true
			var g_sid: String = String(q.get("giver_settlement_id", ""))
			if not g_sid.is_empty() and int(q.get("progress", 0)) >= int(q.get("qty", 1)):
				quest_target_ids[g_sid] = true

	# Only mark the single nearest non-hostile town with an open bounty (within local range)
	# so the overworld map isn't flooded with 20 "!" markers simultaneously.
	var nearest_bounty_town_id: String = ""
	if campaign.active_bounty.is_empty() and campaign.player != null:
		var best_dist: float = 68.0
		for ts in campaign.settlements:
			if ts.kind != "town" or ts.offered_bounty.is_empty():
				continue
			if campaign.is_faction_hostile_to_player(ts.faction_id):
				continue
			var d: float = ts.pos.distance_to(campaign.player.pos)
			if d < best_dist:
				best_dist = d
				nearest_bounty_town_id = ts.id

	for s in campaign.settlements:
		if not settlement_nodes.has(s.id):
			continue
		var rec: Dictionary = settlement_nodes[s.id] as Dictionary
		var cur_fdef: Dictionary = campaign.registry.get_faction(s.faction_id)
		var cur_color_hex: String = String(cur_fdef.get("primary_color", "#9E2A2B"))
		if rec["faction_id"] != s.faction_id or String(rec.get("color_hex", "")) != cur_color_hex:
			var old: Node3D = rec["root"] as Node3D
			var parent: Node = old.get_parent()
			parent.remove_child(old)
			old.queue_free()
			_build_settlement_miniature(campaign, s, parent, load(BANNER_SHADER_PATH) as Shader)
			rec = settlement_nodes[s.id] as Dictionary
		var lbl: Label3D = rec["label"] as Label3D
		if s.kind == "village":
			var r_tag: String = " [招%d]" % s.recruits_available if s.recruits_available > 0 else ""
			var raid_tag: String = " · 遭劫" if campaign.village_raids.is_under_raid(s.id) else (" · 已遭洗劫" if campaign.is_settlement_raided(s) else "")
			var q_tag_v: String = " ★任务" if quest_target_ids.has(s.id) else ""
			lbl.text = "%s%s%s%s" % [s.name_zh, r_tag, raid_tag, q_tag_v]
		elif s.kind == "town":
			var has_turnin: bool = (
				not campaign.active_bounty.is_empty()
				and String(campaign.active_bounty.get("issuer_settlement_id", "")) == s.id
				and int(campaign.active_bounty.get("progress", 0)) >= int(campaign.active_bounty.get("required", 1))
			)
			var b_tag: String = ""
			if has_turnin:
				b_tag = " ★领赏"
			elif quest_target_ids.has(s.id):
				b_tag = " ★任务"
			elif s.id == nearest_bounty_town_id:
				b_tag = " !"
			lbl.text = "%s%s" % [s.name_zh, b_tag]
		elif s.kind == "castle":
			var q_tag_c: String = " ★任务" if quest_target_ids.has(s.id) else ""
			lbl.text = "%s%s" % [s.name_zh, q_tag_c]


func _init_shared_materials() -> void:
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

	_mini_mat = _foliage_material(0.0, false, 0.0)


func _foliage_material(sway: float, tint: bool, stripes: float) -> ShaderMaterial:
	var m: ShaderMaterial = ShaderMaterial.new()
	m.shader = load(FOLIAGE_SHADER_PATH) as Shader
	m.set_shader_parameter("sway", sway)
	m.set_shader_parameter("use_instance_tint", tint)
	m.set_shader_parameter("stripes", stripes)
	return m


# =========================================================================
# Baked map textures
# =========================================================================

func _bake_map_texture_buffers(
	terrain: CampaignTerrain,
	fw_override: int = -1,
	fh_override: int = -1,
	bw_override: int = -1,
	bh_override: int = -1
) -> Dictionary:
	## field_tex (1 u/px default, RGBAF): height, coast mask, river distance / 32, forest density.
	## biome_tex (2 u/px default, RGBA8 sRGB): biome base colour + rock tint selector.
	var fw: int = fw_override if fw_override > 1 else (int(terrain.half_x * 2.0) + 1)
	var fh: int = fh_override if fh_override > 1 else (int(terrain.half_z * 2.0) + 1)
	var fdata: PackedFloat32Array = PackedFloat32Array()
	fdata.resize(fw * fh * 4)
	var i: int = 0
	for pz in range(fh):
		var z: float = -terrain.half_z + float(pz) * (terrain.half_z * 2.0) / float(fh - 1)
		for px in range(fw):
			var x: float = -terrain.half_x + float(px) * (terrain.half_x * 2.0) / float(fw - 1)
			fdata[i] = terrain.get_height(x, z)
			var coast: float = terrain.get_coast_value(x, z)
			fdata[i + 1] = coast
			fdata[i + 2] = clampf(terrain.get_river_distance(x, z) / 32.0, 0.0, 1.0)
			fdata[i + 3] = 0.0 if coast <= 0.02 else terrain.get_forest_density(x, z)
			i += 4

	var bw: int = bw_override if bw_override > 1 else (int(terrain.half_x) + 1)
	var bh: int = bh_override if bh_override > 1 else (int(terrain.half_z) + 1)
	var bdata: PackedByteArray = PackedByteArray()
	bdata.resize(bw * bh * 4)
	var j: int = 0
	for pz in range(bh):
		var z: float = -terrain.half_z + float(pz) * (terrain.half_z * 2.0) / float(bh - 1)
		for px in range(bw):
			var x: float = -terrain.half_x + float(px) * (terrain.half_x * 2.0) / float(bw - 1)
			var c: Color = _biome_color(terrain, x, z)
			bdata[j] = int(clampf(c.r, 0.0, 1.0) * 255.0)
			bdata[j + 1] = int(clampf(c.g, 0.0, 1.0) * 255.0)
			bdata[j + 2] = int(clampf(c.b, 0.0, 1.0) * 255.0)
			bdata[j + 3] = int(clampf(c.a, 0.0, 1.0) * 255.0)
			j += 4
	return {
		"fw": fw, "fh": fh, "fbytes": fdata.to_byte_array(),
		"bw": bw, "bh": bh, "bbytes": bdata,
	}


func _bake_map_textures(
	terrain: CampaignTerrain,
	fw_override: int = -1,
	fh_override: int = -1,
	bw_override: int = -1,
	bh_override: int = -1
) -> void:
	var bufs: Dictionary = _bake_map_texture_buffers(terrain, fw_override, fh_override, bw_override, bh_override)
	var fimg: Image = Image.create_from_data(int(bufs["fw"]), int(bufs["fh"]), false, Image.FORMAT_RGBAF, bufs["fbytes"] as PackedByteArray)
	_field_tex = ImageTexture.create_from_image(fimg)
	var bimg: Image = Image.create_from_data(int(bufs["bw"]), int(bufs["bh"]), false, Image.FORMAT_RGBA8, bufs["bbytes"] as PackedByteArray)
	_biome_tex = ImageTexture.create_from_image(bimg)


func _biome_color(terrain: CampaignTerrain, x: float, z: float) -> Color:
	## Painterly desaturated medieval palette per realm (sRGB). Alpha = rock tint selector.
	var w: Dictionary = terrain.get_biome_weights(x, z)
	var c_temp: Color = Color(0.44, 0.53, 0.27) # Aurelia & Crownlands lush meadow
	var c_high: Color = Color(0.40, 0.46, 0.31) # Greystone moss highland
	var c_valg: Color = Color(0.33, 0.43, 0.37) # Valgard misty frost-pine coast
	var c_snow: Color = Color(0.86, 0.88, 0.91) # Frostmarch snowfield
	var c_step: Color = Color(0.67, 0.55, 0.32) # Ashland warm ochre steppe
	var c_dese: Color = Color(0.83, 0.70, 0.45) # Solari golden sand sea
	var col: Color = (
		c_temp * float(w["temperate"])
		+ c_high * float(w["highland"])
		+ c_valg * float(w["valgard"])
		+ c_snow * float(w["snow"])
		+ c_step * float(w["steppe"])
		+ c_dese * float(w["desert"])
	)
	var lake_kind: String = terrain.get_lake_kind_at(x, z)
	if not lake_kind.is_empty():
		col = col.lerp(Color(0.30, 0.34, 0.30), 0.5)
	var rock_sel: float = 0.0
	if x >= -42.0 and x <= 32.0 and z >= 56.0 and z <= 122.0:
		rock_sel = 0.5 # Redridge sandstone
	elif float(w["desert"]) > 0.42:
		rock_sel = 1.0
	return Color(col.r, col.g, col.b, rock_sel)


# =========================================================================
# Terrain mesh
# =========================================================================

func _build_continent_mesh_arrays(terrain: CampaignTerrain, grid_x: int = GRID_X, grid_z: int = GRID_Z) -> Dictionary:
	var vx: int = grid_x + 1
	var vz: int = grid_z + 1
	var hx: float = terrain.half_x
	var hz: float = terrain.half_z
	var sx: float = (hx * 2.0) / float(grid_x)
	var sz: float = (hz * 2.0) / float(grid_z)

	var heights: PackedFloat32Array = PackedFloat32Array()
	heights.resize(vx * vz)
	for gz in range(vz):
		var z: float = -hz + float(gz) * sz
		for gx in range(vx):
			heights[gz * vx + gx] = terrain.get_height(-hx + float(gx) * sx, z)

	var positions: PackedVector3Array = PackedVector3Array()
	var normals: PackedVector3Array = PackedVector3Array()
	positions.resize(vx * vz)
	normals.resize(vx * vz)
	for gz in range(vz):
		var z: float = -hz + float(gz) * sz
		for gx in range(vx):
			var k: int = gz * vx + gx
			positions[k] = Vector3(-hx + float(gx) * sx, heights[k], z)
			var hl: float = heights[gz * vx + maxi(gx - 1, 0)]
			var hr: float = heights[gz * vx + mini(gx + 1, vx - 1)]
			var hd: float = heights[maxi(gz - 1, 0) * vx + gx]
			var hu: float = heights[mini(gz + 1, vz - 1) * vx + gx]
			normals[k] = Vector3(hl - hr, 2.0 * sx, hd - hu).normalized()

	var indices: PackedInt32Array = PackedInt32Array()
	indices.resize(grid_x * grid_z * 6)
	var ti: int = 0
	for gz in range(grid_z):
		for gx in range(grid_x):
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
	return {"positions": positions, "normals": normals, "indices": indices}


func _build_continent_mesh(terrain: CampaignTerrain, grid_x: int = GRID_X, grid_z: int = GRID_Z) -> ArrayMesh:
	var built: Dictionary = _build_continent_mesh_arrays(terrain, grid_x, grid_z)
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = built["positions"] as PackedVector3Array
	arrays[Mesh.ARRAY_NORMAL] = built["normals"] as PackedVector3Array
	arrays[Mesh.ARRAY_INDEX] = built["indices"] as PackedInt32Array
	var mesh: ArrayMesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


# =========================================================================
# Water
# =========================================================================

func _water_material(mode: int, shallow: Color, deep: Color, flow: float) -> ShaderMaterial:
	var m: ShaderMaterial = ShaderMaterial.new()
	m.shader = load(WATER_SHADER_PATH) as Shader
	m.set_shader_parameter("mode", mode)
	m.set_shader_parameter("field_tex", _field_tex)
	m.set_shader_parameter("water_y", SEA_Y)
	m.set_shader_parameter("shallow_color", shallow)
	m.set_shader_parameter("deep_color", deep)
	m.set_shader_parameter("flow_speed", flow)
	return m


func _build_sea_plane(terrain: CampaignTerrain) -> void:
	var sea: MeshInstance3D = MeshInstance3D.new()
	sea.name = "SeaPlane"
	var pm: PlaneMesh = PlaneMesh.new()
	pm.size = Vector2(terrain.half_x * 2.04, terrain.half_z * 2.04)
	sea.mesh = pm
	sea.position = Vector3(0.0, SEA_Y, 0.0)
	var mat: ShaderMaterial = _water_material(0, Color(0.38, 0.62, 0.60), Color(0.10, 0.22, 0.33), 0.0)
	mat.set_shader_parameter("map_half", Vector2(terrain.half_x, terrain.half_z))
	sea.material_override = mat
	sea.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(sea)


func _build_lakes(terrain: CampaignTerrain) -> void:
	for lk_var in terrain.lakes:
		var lk: Dictionary = lk_var as Dictionary
		var cx: float = float(lk.get("x", 0.0))
		var cz: float = float(lk.get("z", 0.0))
		var rx: float = float(lk.get("rx", 4.0))
		var rz: float = float(lk.get("rz", 3.0))
		var kind: String = String(lk.get("kind", "alpine"))
		var wy: float = -INF
		for sx in range(-2, 3):
			for sz in range(-2, 3):
				wy = maxf(wy, terrain.get_height(cx + rx * 0.4 * float(sx), cz + rz * 0.4 * float(sz)))
		wy += 0.08
		var st: SurfaceTool = SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		const SEG: int = 28
		var scale_out: float = 1.18
		for i in range(SEG):
			var a0: float = TAU * float(i) / float(SEG)
			var a1: float = TAU * float(i + 1) / float(SEG)
			var wob0: float = 1.0 + 0.08 * sin(a0 * 3.0 + cx)
			var wob1: float = 1.0 + 0.08 * sin(a1 * 3.0 + cx)
			var p0: Vector2 = Vector2(cos(a0) * wob0, sin(a0) * wob0)
			var p1: Vector2 = Vector2(cos(a1) * wob1, sin(a1) * wob1)
			for v in [Vector2.ZERO, p1, p0]:
				var vv: Vector2 = v as Vector2
				st.set_uv(Vector2(0.5, 0.5) + vv * 0.5)
				st.set_normal(Vector3.UP)
				st.add_vertex(Vector3(cx + vv.x * rx * scale_out, wy, cz + vv.y * rz * scale_out))
		var mi: MeshInstance3D = MeshInstance3D.new()
		mi.name = "Lake_" + String(lk.get("id", "lake"))
		mi.mesh = st.commit()
		var shallow: Color = Color(0.34, 0.56, 0.62)
		var deep: Color = Color(0.10, 0.24, 0.36)
		if kind == "salt":
			shallow = Color(0.80, 0.88, 0.86)
			deep = Color(0.46, 0.70, 0.72)
		elif kind == "oasis":
			shallow = Color(0.36, 0.66, 0.58)
			deep = Color(0.12, 0.36, 0.38)
		mi.material_override = _water_material(2, shallow, deep, 0.0)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)


func _build_rivers(terrain: CampaignTerrain) -> void:
	## Split impassable major rivers (wide deep teal, bridges required) from shallow fordable creeks
	## (slim translucent aqua) so navigability is visually unmistakable at a glance.
	var st_major: SurfaceTool = SurfaceTool.new()
	var st_creek: SurfaceTool = SurfaceTool.new()
	st_major.begin(Mesh.PRIMITIVE_TRIANGLES)
	st_creek.begin(Mesh.PRIMITIVE_TRIANGLES)
	var any_major: bool = false
	var any_creek: bool = false
	for r in terrain.get_river_splines():
		var pts: PackedVector2Array = r.get("pts", PackedVector2Array())
		if pts.size() < 2:
			continue
		var is_blocking: bool = bool(r.get("blocks_movement", false))
		var st: SurfaceTool = st_major if is_blocking else st_creek
		var w0: float = float(r.get("start_width", 1.5))
		var w1: float = float(r.get("end_width", w0))
		var samples: PackedVector2Array = _resample_polyline(pts, 1.2)
		var total: float = 0.0
		for i in range(1, samples.size()):
			total += samples[i].distance_to(samples[i - 1])
		var dist: float = 0.0
		var prev_l: Vector3 = Vector3.ZERO
		var prev_r: Vector3 = Vector3.ZERO
		var prev_u: float = 0.0
		for i in range(samples.size()):
			var p: Vector2 = samples[i]
			if i > 0:
				dist += p.distance_to(samples[i - 1])
			var dir: Vector2 = (samples[mini(i + 1, samples.size() - 1)] - samples[maxi(i - 1, 0)]).normalized()
			var side: Vector2 = Vector2(-dir.y, dir.x)
			var w_here: float = lerpf(w0, w1, dist / maxf(total, 0.01))
			var half_w: float = (w_here * 0.55 + 0.72) if is_blocking else (w_here * 0.34 + 0.16)
			var y_off: float = 0.32 if is_blocking else 0.22
			var y: float = maxf(terrain.get_height(p.x, p.y) + y_off, SEA_Y + 0.02)
			var l: Vector3 = Vector3(p.x - side.x * half_w, y, p.y - side.y * half_w)
			var rr: Vector3 = Vector3(p.x + side.x * half_w, y, p.y + side.y * half_w)
			if i > 0:
				_ribbon_quad(st, prev_l, prev_r, l, rr, prev_u, dist)
				if is_blocking:
					any_major = true
				else:
					any_creek = true
			prev_l = l
			prev_r = rr
			prev_u = dist
	if any_major:
		var mi_m: MeshInstance3D = MeshInstance3D.new()
		mi_m.name = "Rivers"
		mi_m.mesh = st_major.commit()
		var rmat_m: ShaderMaterial = _water_material(1, Color(0.22, 0.38, 0.42), Color(0.08, 0.18, 0.27), 0.94)
		rmat_m.set_shader_parameter("map_half", Vector2(terrain.half_x, terrain.half_z))
		mi_m.material_override = rmat_m
		mi_m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi_m)
	if any_creek:
		var mi_c: MeshInstance3D = MeshInstance3D.new()
		mi_c.name = "ShallowCreeks"
		mi_c.mesh = st_creek.commit()
		var rmat_c: ShaderMaterial = _water_material(1, Color(0.42, 0.58, 0.56), Color(0.24, 0.42, 0.46), 0.66)
		rmat_c.set_shader_parameter("map_half", Vector2(terrain.half_x, terrain.half_z))
		mi_c.material_override = rmat_c
		mi_c.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi_c)


## Emits a ribbon quad (two triangles, clockwise from above) with UV.x = distance, UV.y = 0 (left) .. 1 (right).
static func _ribbon_quad(st: SurfaceTool, l0: Vector3, r0: Vector3, l1: Vector3, r1: Vector3, u0: float, u1: float) -> void:
	var verts: Array[Vector3] = [l0, r0, r1, l0, r1, l1]
	var uvs: Array[Vector2] = [Vector2(u0, 0.0), Vector2(u0, 1.0), Vector2(u1, 1.0), Vector2(u0, 0.0), Vector2(u1, 1.0), Vector2(u1, 0.0)]
	# Keep the front face up (Godot: clockwise seen from the front).
	var face: Vector3 = (r0 - l0).cross(r1 - l0)
	if face.y > 0.0:
		verts = [l0, r1, r0, l0, l1, r1]
		uvs = [Vector2(u0, 0.0), Vector2(u1, 1.0), Vector2(u0, 1.0), Vector2(u0, 0.0), Vector2(u1, 0.0), Vector2(u1, 1.0)]
	for k in range(6):
		st.set_uv(uvs[k])
		st.set_normal(Vector3.UP)
		st.add_vertex(verts[k])


static func _resample_polyline(pts: PackedVector2Array, step: float) -> PackedVector2Array:
	var out: PackedVector2Array = PackedVector2Array()
	out.append(pts[0])
	var carry: float = 0.0
	for i in range(pts.size() - 1):
		var a: Vector2 = pts[i]
		var b: Vector2 = pts[i + 1]
		var seg: float = a.distance_to(b)
		if seg < 0.0001:
			continue
		var t: float = step - carry
		while t < seg:
			out.append(a.lerp(b, t / seg))
			t += step
		carry = seg - (t - step)
	if out[out.size() - 1].distance_to(pts[pts.size() - 1]) > 0.05:
		out.append(pts[pts.size() - 1])
	return out


func _build_sandbox_table_frame(terrain: CampaignTerrain) -> void:
	## Physical medieval war-room wooden diorama frame around the 6-kingdom sea border.
	var frame_root: Node3D = Node3D.new()
	frame_root.name = "SandboxTableFrame"
	add_child(frame_root)

	var wood_frame_mat: StandardMaterial3D = StandardMaterial3D.new()
	wood_frame_mat.albedo_color = Color(0.34, 0.24, 0.16)
	wood_frame_mat.albedo_texture = ViewAssetUtils.load_texture(TEX_WOOD_PATH)
	wood_frame_mat.uv1_triplanar = true
	wood_frame_mat.uv1_scale = Vector3(0.12, 0.12, 0.12)
	wood_frame_mat.roughness = 0.62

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

	# The war-room table top continues beyond the frame (instead of an empty void)
	var table_mat: StandardMaterial3D = StandardMaterial3D.new()
	table_mat.albedo_color = Color(0.22, 0.15, 0.10)
	table_mat.albedo_texture = ViewAssetUtils.load_texture(TEX_WOOD_PATH)
	table_mat.uv1_triplanar = true
	table_mat.uv1_scale = Vector3(0.05, 0.05, 0.05)
	table_mat.roughness = 0.55
	var top_y: float = rim_y + rim_h * 0.5 - 0.35
	var far: float = 900.0
	var outer_x: float = hx + rim_w * 0.5
	var outer_z: float = hz + rim_w * 0.5
	var slabs: Array[Array] = [
		[Vector3(0.0, top_y, -outer_z - far * 0.5), Vector3(far * 2.0, 0.6, far)],
		[Vector3(0.0, top_y, outer_z + far * 0.5), Vector3(far * 2.0, 0.6, far)],
		[Vector3(-outer_x - far * 0.5, top_y, 0.0), Vector3(far, 0.6, outer_z * 2.0)],
		[Vector3(outer_x + far * 0.5, top_y, 0.0), Vector3(far, 0.6, outer_z * 2.0)],
	]
	for spec_t in slabs:
		var ti: MeshInstance3D = MeshInstance3D.new()
		var tb: BoxMesh = BoxMesh.new()
		tb.size = spec_t[1] as Vector3
		ti.mesh = tb
		ti.position = spec_t[0] as Vector3
		ti.material_override = table_mat
		ti.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		frame_root.add_child(ti)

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


# =========================================================================
# Roads & bridges
# =========================================================================

func _build_trade_roads(campaign: CampaignWorld) -> void:
	## Terrain-hugging road ribbons: cobbled trunk highways and rutted secondary tracks.
	var terrain: CampaignTerrain = campaign.terrain
	var road_splines: Array[Dictionary] = terrain.get_road_splines()
	if road_splines.is_empty():
		return
	var st_trunk: SurfaceTool = SurfaceTool.new()
	st_trunk.begin(Mesh.PRIMITIVE_TRIANGLES)
	var st_sec: SurfaceTool = SurfaceTool.new()
	st_sec.begin(Mesh.PRIMITIVE_TRIANGLES)
	var has_trunk: bool = false
	var has_sec: bool = false
	for r in road_splines:
		var pts: PackedVector2Array = r.get("pts", PackedVector2Array())
		if pts.size() < 2:
			continue
		var is_trunk: bool = bool(r.get("is_trunk", false))
		var half_w: float = 1.25 if is_trunk else 0.8
		var st: SurfaceTool = st_trunk if is_trunk else st_sec
		var samples: PackedVector2Array = _resample_polyline(pts, 1.0)
		var dist: float = 0.0
		var prev_l: Vector3 = Vector3.ZERO
		var prev_r: Vector3 = Vector3.ZERO
		for i in range(samples.size()):
			var p: Vector2 = samples[i]
			if i > 0:
				dist += p.distance_to(samples[i - 1])
			var dir: Vector2 = (samples[mini(i + 1, samples.size() - 1)] - samples[maxi(i - 1, 0)]).normalized()
			var side: Vector2 = Vector2(-dir.y, dir.x) * half_w
			var lp: Vector2 = p - side
			var rp: Vector2 = p + side
			var l: Vector3 = Vector3(lp.x, maxf(SEA_Y, terrain.get_height(lp.x, lp.y)) + 0.13, lp.y)
			var rr: Vector3 = Vector3(rp.x, maxf(SEA_Y, terrain.get_height(rp.x, rp.y)) + 0.13, rp.y)
			if i > 0:
				_ribbon_quad(st, prev_l, prev_r, l, rr, dist - p.distance_to(samples[i - 1]), dist)
				if is_trunk:
					has_trunk = true
				else:
					has_sec = true
			prev_l = l
			prev_r = rr

	var mats: Array = [[st_trunk, has_trunk, "TradeRoads", 1.0, 0.92], [st_sec, has_sec, "SecondaryRoads", 0.0, 0.8]]
	for spec_var in mats:
		var spec: Array = spec_var as Array
		if not bool(spec[1]):
			continue
		var mi: MeshInstance3D = MeshInstance3D.new()
		mi.name = String(spec[2])
		mi.mesh = (spec[0] as SurfaceTool).commit()
		var m: ShaderMaterial = ShaderMaterial.new()
		m.shader = load(ROAD_SHADER_PATH) as Shader
		m.set_shader_parameter("cobbled", float(spec[3]))
		m.set_shader_parameter("opacity", float(spec[4]))
		mi.material_override = m
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)


func _build_stone_bridges(campaign: CampaignWorld) -> void:
	## Arched stone bridges marking the legal crossings over major rivers.
	if campaign.terrain.bridges.is_empty():
		return
	var b_root: Node3D = Node3D.new()
	b_root.name = "StoneBridgesRoot"
	add_child(b_root)
	for br in campaign.terrain.bridges:
		var bx: float = float(br.get("x", 0.0))
		var bz: float = float(br.get("z", 0.0))
		var ang_deg: float = float(br.get("angle_deg", 0.0))
		var length: float = clampf(float(br.get("radius", 6.0)) * 1.35, 6.5, 9.5)
		var dir: Vector2 = Vector2(cos(deg_to_rad(-ang_deg)), sin(deg_to_rad(-ang_deg)))
		var bank: float = maxf(
			campaign.terrain.get_height(bx + dir.x * length * 0.5, bz + dir.y * length * 0.5),
			campaign.terrain.get_height(bx - dir.x * length * 0.5, bz - dir.y * length * 0.5))
		var mi: MeshInstance3D = MeshInstance3D.new()
		mi.name = "Bridge_" + String(br.get("id", "b"))
		mi.mesh = MapMiniatures.build_bridge(length, 2.4, Color(0.66, 0.63, 0.57))
		mi.material_override = _mini_mat
		mi.position = Vector3(bx, maxf(bank, SEA_Y + 0.3) - 0.4, bz)
		mi.rotation_degrees = Vector3(0.0, ang_deg, 0.0)
		b_root.add_child(mi)


# =========================================================================
# Farmland
# =========================================================================

func _build_farmland(campaign: CampaignWorld) -> void:
	var terrain: CampaignTerrain = campaign.terrain
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var any: bool = false
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	for s in campaign.settlements:
		if s.kind == "castle":
			continue
		rng.seed = hash(s.id) + 77
		var biome: String = terrain.get_biome(s.pos.x, s.pos.y)
		var crops: Array[Color] = _crop_palette(biome)
		if crops.is_empty():
			continue
		# Contiguous patchwork: a lattice of strips aligned to one local axis, filled with gaps
		var grid_ang: float = rng.randf() * PI
		var ax: Vector2 = Vector2(cos(grid_ang), sin(grid_ang))
		var az: Vector2 = Vector2(-ax.y, ax.x)
		var cell_w: float = rng.randf_range(2.8, 3.6)
		var cell_d: float = rng.randf_range(1.7, 2.3)
		var reach: float = 14.0 if s.kind == "town" else 10.5
		var inner: float = 7.0 if s.kind == "town" else 5.4
		var fill: float = 0.86 if s.kind == "town" else 0.74
		var ni: int = int(reach / cell_w)
		var nj: int = int(reach / cell_d)
		for i in range(-ni, ni + 1):
			for j in range(-nj, nj + 1):
				var c: Vector2 = s.pos + ax * (float(i) * cell_w) + az * (float(j) * cell_d)
				var dist: float = c.distance_to(s.pos)
				if dist < inner or dist > reach:
					continue
				if rng.randf() > fill * (1.0 - smoothstep(reach * 0.6, reach, dist) * 0.7):
					continue
				var w: float = cell_w * rng.randf_range(0.92, 1.0)
				var d: float = cell_d * rng.randf_range(0.88, 0.98)
				var rad: float = Vector2(w, d).length() * 0.5
				if not _plot_ok(campaign, c, rad, s):
					continue
				var plot_v: Vector3 = Vector3(c.x, c.y, rad)
				_field_plots.append(plot_v)
				var pcell: Vector2i = Vector2i(int(floor(c.x / 6.0)), int(floor(c.y / 6.0)))
				if not _field_plot_cells.has(pcell):
					_field_plot_cells[pcell] = []
				(_field_plot_cells[pcell] as Array).append(plot_v)
				_emit_field(st, terrain, c, w, d, grid_ang, crops[rng.randi() % crops.size()].darkened(rng.randf_range(0.0, 0.08)))
				any = true
	if not any:
		return
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.name = "Farmland"
	mi.mesh = st.commit()
	mi.material_override = _foliage_material(0.0, false, 7.0)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


static func _crop_palette(biome: String) -> Array[Color]:
	match biome:
		"desert":
			return []
		"snow":
			return []
		"steppe":
			return [Color(0.64, 0.56, 0.34), Color(0.52, 0.52, 0.32), Color(0.48, 0.40, 0.29)]
		"valgard", "highland":
			return [Color(0.46, 0.52, 0.31), Color(0.58, 0.54, 0.34), Color(0.43, 0.36, 0.27)]
	return [Color(0.70, 0.60, 0.33), Color(0.64, 0.55, 0.30), Color(0.47, 0.53, 0.28), Color(0.47, 0.37, 0.26), Color(0.55, 0.57, 0.33)]


func _plot_ok(campaign: CampaignWorld, c: Vector2, rad: float, owner: CampaignSettlement) -> bool:
	var terrain: CampaignTerrain = campaign.terrain
	for off in [Vector2.ZERO, Vector2(rad, 0.0), Vector2(-rad, 0.0), Vector2(0.0, rad), Vector2(0.0, -rad)]:
		var p: Vector2 = c + (off as Vector2)
		if terrain.get_coast_value(p.x, p.y) <= 0.06 or terrain.get_height(p.x, p.y) < 0.7:
			return false
		if terrain.get_river_distance(p.x, p.y) < 3.0 or terrain.get_road_distance(p.x, p.y) < 1.6:
			return false
		if terrain.get_slope(p.x, p.y) > 0.07 or not terrain.get_lake_kind_at(p.x, p.y).is_empty():
			return false
	for s in campaign.settlements:
		var keep_out: float = 6.8 if s.kind == "town" else 5.2
		if s.pos.distance_to(c) < keep_out + rad * 0.6 and (s != owner or s.pos.distance_to(c) < keep_out):
			return false
	var cx_cell: int = int(floor(c.x / 6.0))
	var cz_cell: int = int(floor(c.y / 6.0))
	for oz in range(-1, 2):
		for ox in range(-1, 2):
			var bucket: Variant = _field_plot_cells.get(Vector2i(cx_cell + ox, cz_cell + oz), null)
			if bucket == null:
				continue
			for f_var in (bucket as Array):
				var f: Vector3 = f_var as Vector3
				var min_d: float = (f.z + rad) * 0.45
				var dx: float = f.x - c.x
				var dz: float = f.y - c.y
				if dx * dx + dz * dz < min_d * min_d:
					return false
	return true


func _emit_field(st: SurfaceTool, terrain: CampaignTerrain, c: Vector2, w: float, d: float, ang: float, col: Color) -> void:
	const N: int = 3
	var ax: Vector2 = Vector2(cos(ang), sin(ang))
	var az: Vector2 = Vector2(-ax.y, ax.x)
	var grid: Array[Vector3] = []
	var uvs: Array[Vector2] = []
	for j in range(N + 1):
		for i in range(N + 1):
			var u: float = float(i) / float(N)
			var v: float = float(j) / float(N)
			var p: Vector2 = c + ax * (u - 0.5) * w + az * (v - 0.5) * d
			grid.append(Vector3(p.x, terrain.get_height(p.x, p.y) + 0.07, p.y))
			uvs.append(Vector2(u, v))
	for j in range(N):
		for i in range(N):
			var k0: int = j * (N + 1) + i
			var ids: Array[int] = [k0, k0 + 1, k0 + N + 2, k0, k0 + N + 2, k0 + N + 1]
			var face: Vector3 = (grid[ids[1]] - grid[ids[0]]).cross(grid[ids[2]] - grid[ids[0]])
			if face.y > 0.0:
				ids = [k0, k0 + N + 2, k0 + 1, k0, k0 + N + 1, k0 + N + 2]
			for k in ids:
				st.set_color(col)
				st.set_uv(uvs[k])
				st.set_normal(Vector3.UP)
				st.add_vertex(grid[k])


# =========================================================================
# Vegetation & rocks
# =========================================================================

func _build_vegetation(campaign: CampaignWorld) -> void:
	var terrain: CampaignTerrain = campaign.terrain
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 987651
	var sets: Dictionary = {
		"pine": [], "snowpine": [], "broadleaf": [], "palm": [], "rock": [], "crag": [],
	}
	# Index each exclusion circle in the cells it overlaps, then check exact distance.
	var exclusions: Dictionary[Vector2i, Array] = {}
	for s in campaign.settlements:
		var radius: float = 7.2 if s.kind == "town" else (5.6 if s.kind == "castle" else 4.9)
		_add_vegetation_exclusion(exclusions, s.pos, radius)
	for f in _field_plots:
		_add_vegetation_exclusion(exclusions, Vector2(f.x, f.y), f.z)
	var hx: float = terrain.half_x - 12.0
	var hz: float = terrain.half_z - 12.0
	var oases: Array[Vector2] = []
	for lk_var in terrain.lakes:
		var lk: Dictionary = lk_var as Dictionary
		if String(lk.get("kind", "")) == "oasis":
			oases.append(Vector2(float(lk.get("x", 0.0)), float(lk.get("z", 0.0))))

	for _i in range(48000):
		var x: float = rng.randf_range(-hx, hx)
		var z: float = rng.randf_range(-hz, hz)
		if terrain.is_in_sea(x, z) or not terrain.get_lake_kind_at(x, z).is_empty():
			continue
		var y: float = terrain.get_height(x, z)
		if y < 0.95 or terrain.get_river_distance(x, z) < 3.0 or terrain.get_road_distance(x, z) < 2.0:
			continue
		if _near_vegetation_exclusion(exclusions, Vector2(x, z)):
			continue
		var biome: String = terrain.get_biome(x, z)
		var slope: float = terrain.get_slope(x, z)
		var yaw: float = rng.randf() * TAU
		# Rocky high ground and slopes
		if y > 6.0 or slope > 0.16:
			if rng.randf() < 0.42:
				var tall: bool = y > 7.4 and rng.randf() < 0.6
				var s: float = rng.randf_range(2.2, 3.8) if tall else rng.randf_range(1.6, 2.8)
				(sets["crag" if tall else "rock"] as Array).append([Vector3(x, y - 0.1, z), yaw, Vector3(s, s * rng.randf_range(0.9, 1.4), s), _rock_tint(biome, rng)])
			continue
		if biome == "highland" and rng.randf() < 0.05:
			var sr: float = rng.randf_range(1.2, 2.2)
			(sets["rock"] as Array).append([Vector3(x, y - 0.08, z), yaw, Vector3(sr, sr, sr), _rock_tint(biome, rng)])
			continue
		# Desert: only palms around oases
		if biome == "desert":
			for o in oases:
				if o.distance_to(Vector2(x, z)) < 13.0 and rng.randf() < 0.55:
					var ps: float = rng.randf_range(2.0, 2.8)
					(sets["palm"] as Array).append([Vector3(x, y - 0.05, z), yaw, Vector3(ps, ps, ps), Color(0.62, 0.64, 0.50)])
					break
			continue
		var fd: float = terrain.get_forest_density(x, z)
		var lone: bool = fd <= 0.05 and (biome == "temperate" or biome == "highland") and rng.randf() < 0.035
		if not lone and (fd <= 0.05 or rng.randf() > fd * 0.95):
			continue
		var ts: float = rng.randf_range(1.9, 3.0)
		var kind: String = "broadleaf"
		if biome == "snow":
			kind = "snowpine"
		elif biome == "valgard" or (biome == "highland" and rng.randf() < 0.75):
			kind = "pine"
		elif rng.randf() < 0.3:
			kind = "pine"
		if biome == "steppe" and rng.randf() < 0.5:
			continue
		(sets[kind] as Array).append([Vector3(x, y - 0.05, z), yaw, Vector3(ts, ts * rng.randf_range(0.9, 1.15), ts), _tree_tint(kind, biome, rng)])

	_add_mountain_crags(terrain, rng, sets["crag"] as Array, exclusions)

	var meshes: Dictionary = {
		"pine": MapMiniatures.tree_pine(false),
		"snowpine": MapMiniatures.tree_pine(true),
		"broadleaf": MapMiniatures.tree_broadleaf(),
		"palm": MapMiniatures.tree_palm(),
		"rock": MapMiniatures.rock_cluster(11, false),
		"crag": MapMiniatures.rock_cluster(23, true),
	}
	for kind_var in sets.keys():
		var kind_s: String = String(kind_var)
		var is_rock: bool = kind_s == "rock" or kind_s == "crag"
		_spawn_multimesh(kind_s, meshes[kind_s] as Mesh, sets[kind_s] as Array, 0.0 if is_rock else 0.035, not is_rock)


func _add_mountain_crags(terrain: CampaignTerrain, rng: RandomNumberGenerator, out: Array,
		exclusions: Dictionary[Vector2i, Array]) -> void:
	## Jagged crag clusters along every mountain range spine for strong silhouettes.
	for m_var in terrain.mountains:
		var md: Dictionary = m_var as Dictionary
		var raw: Array = md.get("points", []) as Array
		var hw: float = float(md.get("half_width", 8.0))
		for i in range(raw.size() - 1):
			var a: Vector2 = Vector2(float((raw[i] as Array)[0]), float((raw[i] as Array)[1]))
			var b: Vector2 = Vector2(float((raw[i + 1] as Array)[0]), float((raw[i + 1] as Array)[1]))
			var n: int = int(a.distance_to(b) / 3.2)
			for k in range(n):
				var p: Vector2 = a.lerp(b, (float(k) + rng.randf()) / float(maxi(n, 1)))
				p += Vector2(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0)) * hw * 0.55
				var y: float = terrain.get_height(p.x, p.y)
				if y < 4.0 or terrain.is_in_sea(p.x, p.y) or _near_vegetation_exclusion(exclusions, p):
					continue
				var s: float = rng.randf_range(2.6, 4.6) * clampf(y / 7.0, 0.6, 1.25)
				out.append([Vector3(p.x, y - 0.35, p.y), rng.randf() * TAU, Vector3(s * 1.2, s * rng.randf_range(0.75, 1.15), s * 1.2), _rock_tint(terrain.get_biome(p.x, p.y), rng)])


static func _add_vegetation_exclusion(cells: Dictionary[Vector2i, Array], center: Vector2, radius: float) -> void:
	var low: Vector2i = Vector2i(((center - Vector2.ONE * radius) / VEGETATION_EXCLUSION_CELL).floor())
	var high: Vector2i = Vector2i(((center + Vector2.ONE * radius) / VEGETATION_EXCLUSION_CELL).floor())
	var circle: Vector3 = Vector3(center.x, center.y, radius * radius)
	for z in range(low.y, high.y + 1):
		for x in range(low.x, high.x + 1):
			var cell: Vector2i = Vector2i(x, z)
			if not cells.has(cell):
				cells[cell] = []
			cells[cell].append(circle)


static func _near_vegetation_exclusion(cells: Dictionary[Vector2i, Array], p: Vector2) -> bool:
	var cell: Vector2i = Vector2i((p / VEGETATION_EXCLUSION_CELL).floor())
	if not cells.has(cell):
		return false
	for circle: Vector3 in cells[cell]:
		if p.distance_squared_to(Vector2(circle.x, circle.y)) < circle.z:
			return true
	return false


static func _tree_tint(kind: String, biome: String, rng: RandomNumberGenerator) -> Color:
	var v: float = rng.randf_range(-0.06, 0.06)
	if kind == "broadleaf" and biome == "temperate" and rng.randf() < 0.14:
		# Autumn accents: gold, russet, amber
		var autumn: Array[Color] = [Color(0.95, 0.72, 0.30), Color(0.86, 0.46, 0.24), Color(0.92, 0.62, 0.22)]
		return autumn[rng.randi() % autumn.size()] * 0.78
	if kind == "pine" or kind == "snowpine":
		return Color(0.46 + v, 0.53 + v, 0.50 + v)
	if biome == "steppe":
		return Color(0.64 + v, 0.60 + v, 0.42 + v)
	return Color(0.52 + v, 0.57 + v * 1.4, 0.44 + v)


static func _rock_tint(biome: String, rng: RandomNumberGenerator) -> Color:
	var v: float = rng.randf_range(-0.05, 0.05)
	match biome:
		"desert", "steppe":
			return Color(0.66 + v, 0.54 + v, 0.42 + v)
		"snow":
			return Color(0.52 + v, 0.54 + v, 0.58 + v)
	return Color(0.50 + v, 0.49 + v, 0.47 + v)


func _spawn_multimesh(node_name: String, mesh: Mesh, items: Array, sway: float, shadows: bool) -> void:
	if items.is_empty():
		return
	var mm: MultiMesh = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = mesh
	mm.instance_count = items.size()
	for i in range(items.size()):
		var it: Array = items[i] as Array
		var b: Basis = Basis(Vector3.UP, float(it[1])).scaled(it[2] as Vector3)
		mm.set_instance_transform(i, Transform3D(b, it[0] as Vector3))
		mm.set_instance_custom_data(i, it[3] as Color)
	var mmi: MultiMeshInstance3D = MultiMeshInstance3D.new()
	mmi.name = "Veg_" + node_name
	mmi.multimesh = mm
	mmi.material_override = _foliage_material(sway, true, 0.0)
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)


# =========================================================================
# Settlements
# =========================================================================

func _build_settlement_miniatures(campaign: CampaignWorld) -> void:
	var s_root: Node3D = Node3D.new()
	s_root.name = "SettlementsRoot"
	add_child(s_root)
	var banner_shader: Shader = load(BANNER_SHADER_PATH) as Shader

	for s in campaign.settlements:
		_build_settlement_miniature(campaign, s, s_root, banner_shader)


func _build_settlement_miniature(campaign: CampaignWorld, s: CampaignSettlement, s_root: Node, banner_shader: Shader) -> void:
	var node: Node3D = Node3D.new()
	node.name = "Settlement_" + s.id
	var gy: float = campaign.terrain.get_height(s.pos.x, s.pos.y)
	node.position = Vector3(s.pos.x, gy, s.pos.y)
	s_root.add_child(node)

	var fdef: Dictionary = campaign.registry.get_faction(s.faction_id)
	var f_pri: Color = Color.from_string(String(fdef.get("primary_color", "#9E2A2B")), Color(0.62, 0.16, 0.17))
	var f_sec: Color = Color.from_string(String(fdef.get("secondary_color", "#D4A338")), Color(0.90, 0.78, 0.42))
	var biome: String = campaign.terrain.get_biome(s.pos.x, s.pos.y)
	var seed_v: int = hash(s.id)
	# Face the gate / village square roughly toward the map centre
	var yaw: float = atan2(-s.pos.x, -s.pos.y) + float(seed_v % 7) * 0.05

	var mesh: ArrayMesh
	var label_y: float = 3.2
	var banner_at: Vector3 = Vector3.ZERO
	var pole_h: float = 1.6
	if s.kind == "town":
		mesh = MapMiniatures.build_town(f_pri, biome, seed_v)
		label_y = 6.2
		banner_at = Vector3(0.75, 0.0, 0.35)
		pole_h = 3.1
	elif s.kind == "castle":
		mesh = MapMiniatures.build_castle(f_pri, biome, seed_v)
		label_y = 6.0
		banner_at = Vector3(-0.15, 2.7, -0.2)
		pole_h = 1.4
	else:
		mesh = MapMiniatures.build_village(f_pri, biome, seed_v)
		label_y = 4.3
		banner_at = Vector3(0.35, 0.0, 0.35)
		pole_h = 1.7
	var model: MeshInstance3D = MeshInstance3D.new()
	model.name = "Miniature"
	model.mesh = mesh
	model.material_override = _mini_mat
	model.rotation.y = yaw
	model.scale = Vector3.ONE * (1.2 if s.kind == "town" else (1.25 if s.kind == "castle" else 1.55))
	node.add_child(model)
	_add_banner(node, model.transform * banner_at, pole_h, s.faction_id, f_pri, banner_shader, float(seed_v % 100) * 0.07)

	var lbl: Label3D = Label3D.new()
	lbl.name = "NameLabel"
	lbl.text = s.name_zh
	lbl.position = Vector3(0.0, label_y, 0.0)
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.no_depth_test = true
	# Screen-space size (≈19 / 16 / 14 px at 900p) so names stay readable at every zoom;
	# the visibility ranges below still thin them out on the zoomed-out overview.
	lbl.fixed_size = true
	lbl.pixel_size = 0.00039 if s.kind == "town" else (0.00040 if s.kind == "castle" else 0.00038)
	lbl.font_size = 44 if s.kind == "town" else (34 if s.kind == "castle" else 26)
	lbl.outline_size = 9
	lbl.outline_modulate = Color(0.06, 0.05, 0.04, 0.95)
	lbl.modulate = f_sec.lerp(Color.WHITE, 0.35) if s.kind != "village" else Color(0.92, 0.90, 0.82)
	lbl.render_priority = 4 if s.kind == "town" else (2 if s.kind == "castle" else 0)
	lbl.outline_render_priority = lbl.render_priority - 1
	# Distance-based LOD so town labels stay crisp and uncluttered even at 720p
	lbl.visibility_range_end = 560.0 if s.kind == "town" else (165.0 if s.kind == "castle" else 92.0)
	lbl.visibility_range_end_margin = 20.0
	lbl.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	node.add_child(lbl)

	settlement_nodes[s.id] = {
		"root": node,
		"label": lbl,
		"faction_id": s.faction_id,
		"color_hex": String(fdef.get("primary_color", "#9E2A2B")),
	}



var _shared_pole_meshes: Dictionary = {} # pole_h_key -> CylinderMesh
var _shared_finial_mesh: SphereMesh = null
var _shared_flag_mesh: PlaneMesh = null


func _add_banner(parent: Node3D, base: Vector3, pole_h: float, faction_id: String, f_pri: Color, banner_shader: Shader, phase: float) -> void:
	var ph_key: int = int(round(pole_h * 100.0))
	if not _shared_pole_meshes.has(ph_key):
		var pm: CylinderMesh = CylinderMesh.new()
		pm.top_radius = 0.035
		pm.bottom_radius = 0.045
		pm.height = pole_h
		pm.radial_segments = 6
		_shared_pole_meshes[ph_key] = pm
	var pole: MeshInstance3D = MeshInstance3D.new()
	pole.mesh = _shared_pole_meshes[ph_key] as CylinderMesh
	pole.position = base + Vector3(0.0, pole_h * 0.5, 0.0)
	pole.material_override = _wood_mat
	parent.add_child(pole)

	if _shared_finial_mesh == null:
		_shared_finial_mesh = SphereMesh.new()
		_shared_finial_mesh.radius = 0.07
		_shared_finial_mesh.height = 0.14
		_shared_finial_mesh.radial_segments = 8
		_shared_finial_mesh.rings = 4
	var fin: MeshInstance3D = MeshInstance3D.new()
	fin.mesh = _shared_finial_mesh
	fin.position = base + Vector3(0.0, pole_h + 0.04, 0.0)
	fin.material_override = _gold_mat
	parent.add_child(fin)

	var bw: float = 0.5
	var bh: float = 0.85
	if _shared_flag_mesh == null:
		_shared_flag_mesh = PlaneMesh.new()
		_shared_flag_mesh.size = Vector2(bw, bh)
		_shared_flag_mesh.orientation = PlaneMesh.FACE_Z
		_shared_flag_mesh.subdivide_width = 4
		_shared_flag_mesh.subdivide_depth = 10
	var flag: MeshInstance3D = MeshInstance3D.new()
	flag.mesh = _shared_flag_mesh
	var mat: ShaderMaterial = ShaderMaterial.new()
	mat.shader = banner_shader
	var tex_path: String = BANNER_TEX_DIR + faction_id + ".png"
	var tex: Texture2D = ViewAssetUtils.load_texture(tex_path) if ResourceLoader.exists(tex_path) else null
	if tex == null:
		var img: Image = Image.create(4, 8, false, Image.FORMAT_RGBA8)
		img.fill(f_pri)
		tex = ImageTexture.create_from_image(img)
	mat.set_shader_parameter("banner_tex", tex)
	mat.set_shader_parameter("phase", phase)
	mat.set_shader_parameter("wave_amp", 0.08)
	mat.set_shader_parameter("swing", 0.05)
	flag.material_override = mat
	flag.position = base + Vector3(0.0, pole_h - 0.08 - bh * 0.5, 0.05)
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
	_build_kingdom_realm_labels_from_terrain(campaign.terrain, campaign.registry)


func _build_kingdom_realm_labels_from_terrain(terrain: CampaignTerrain, registry: DataRegistry) -> void:
	## Cartographic map-style watermarks for Realms, Seas, Mountain Ranges & Major Rivers.
	_realm_labels.clear()
	var labels_cfg: Dictionary = terrain.map_labels
	var realms: Array = labels_cfg.get("realms", []) as Array
	for r_var in realms:
		var r: Dictionary = r_var as Dictionary
		var fid: String = String(r.get("faction_id", ""))
		var fdef: Dictionary = registry.get_faction(fid) if registry != null else {}
		var lx: float = float(r.get("x", 0.0))
		var lz: float = float(r.get("z", 0.0))
		var sc: float = float(r.get("scale", 1.0))
		var max_gy: float = _sample_label_footprint_height(terrain, lx, lz, 12.0, 3.5)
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
		_realm_labels[fid] = lbl

	var seas: Array = labels_cfg.get("seas", []) as Array
	for s_var in seas:
		var sd: Dictionary = s_var as Dictionary
		var sx: float = float(sd.get("x", 0.0))
		var sz: float = float(sd.get("z", 0.0))
		var gy_s: float = maxf(0.18, terrain.get_height(sx, sz))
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
		var max_gy_g: float = _sample_label_footprint_height(terrain, gx, gz, 8.0, 2.5)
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
