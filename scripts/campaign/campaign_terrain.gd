class_name CampaignTerrain
extends RefCounted
## Pure headless-safe v0.11.0 continental heightfield, hydrology, biome map,
## mountain/river strategic blocking, AStarGrid2D pathfinding, and BattleSceneParams generator.
## Loads all geography from data/world_geography.json with zero Node/Visual/UI dependencies.

const GEO_DATA_PATH: String = "res://data/world_geography.json"

const BLOCK_NONE: int = 0
const BLOCK_SEA: int = 1
const BLOCK_MOUNTAIN: int = 2
const BLOCK_RIVER: int = 3
const BLOCK_LAKE: int = 4

static var _baked_cache: Dictionary = {} # cache_key -> Dictionary
static var _preview_cache: Dictionary = {} # cell_size_key -> Dictionary

var half_x: float = 240.0
var half_z: float = 175.0
var continent_rx: float = 202.0
var continent_rz: float = 144.0
var sea_level: float = 0.0

var cell_size: float = 2.5
var nav_w: int = 192
var nav_h: int = 140
var grid_w: int = 193
var grid_h: int = 141

# Loaded geography tables (read by both sim & CampaignMapMesh)
var geo_data: Dictionary = {}
var mountains: Array[Dictionary] = []
var rivers: Array[Dictionary] = []
var lakes: Array[Dictionary] = []
var forest_zones: Array[Dictionary] = []
var roads: Array[Dictionary] = []
var bridges: Array[Dictionary] = []
var landmarks: Array[Dictionary] = []
var map_labels: Dictionary = {}

# Pre-sampled spline polylines + AABBs for fast spatial queries & view rendering
var _mountain_splines: Array[Dictionary] = []
var _river_splines: Array[Dictionary] = []
var _road_splines: Array[Dictionary] = []
var _bays: Array[Dictionary] = []
var _bulges: Array[Dictionary] = []
var _skerries: Array[Dictionary] = []
var _settlement_pads: Array[Vector2] = []
var _geo_signature: String = ""

const BIOME_NAMES: Array[String] = ["temperate", "highland", "snow", "steppe", "desert"]

# Pre-baked grids (shared read-only across campaigns with identical geography & settlement pads)
var _heights: PackedFloat32Array = PackedFloat32Array()
var _coast: PackedFloat32Array = PackedFloat32Array()
var _river_dist: PackedFloat32Array = PackedFloat32Array()
var _major_river_dist: PackedFloat32Array = PackedFloat32Array()
var _forest_grid: PackedFloat32Array = PackedFloat32Array()
var _road_dist: PackedFloat32Array = PackedFloat32Array()
var _mtn_env_grid: PackedFloat32Array = PackedFloat32Array()
var _biome_grid: PackedByteArray = PackedByteArray()
var _passable_cells: PackedByteArray = PackedByteArray()
var _block_reason_cells: PackedByteArray = PackedByteArray()
var _astar: AStarGrid2D = null
var _is_baked: bool = false


func load_geography_data(path: String = GEO_DATA_PATH) -> bool:
	if not FileAccess.file_exists(path):
		push_error("CampaignTerrain: Missing %s" % path)
		return false
	var f: FileAccess = FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_error("CampaignTerrain: Failed to open %s" % path)
		return false
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if not (parsed is Dictionary):
		push_error("CampaignTerrain: Invalid JSON in %s" % path)
		return false
	geo_data = parsed as Dictionary
	_refresh_geo_tables()
	return true


func configure(bounds_dict: Dictionary, settlement_positions: Array[Vector2]) -> void:
	if geo_data.is_empty():
		load_geography_data()
	else:
		_refresh_geo_tables()

	var geo_bounds: Dictionary = geo_data.get("map_bounds", {}) as Dictionary
	half_x = float(bounds_dict.get("half_x", geo_bounds.get("half_x", 240.0)))
	half_z = float(bounds_dict.get("half_z", geo_bounds.get("half_z", 175.0)))
	continent_rx = float(bounds_dict.get("continent_rx", geo_bounds.get("continent_rx", 202.0)))
	continent_rz = float(bounds_dict.get("continent_rz", geo_bounds.get("continent_rz", 144.0)))
	sea_level = float(bounds_dict.get("sea_level", geo_bounds.get("sea_level", 0.0)))
	_settlement_pads = settlement_positions.duplicate()

	var nav_cfg: Dictionary = geo_data.get("navigation", {}) as Dictionary
	cell_size = maxf(1.5, float(nav_cfg.get("cell_size", 2.5)))
	nav_w = maxi(16, int(round((half_x * 2.0) / cell_size)))
	nav_h = maxi(16, int(round((half_z * 2.0) / cell_size)))
	grid_w = nav_w + 1
	grid_h = nav_h + 1

	var cache_key: String = _make_cache_key()
	if _baked_cache.has(cache_key):
		var cached: Dictionary = _baked_cache[cache_key] as Dictionary
		_heights = cached["heights"] as PackedFloat32Array
		_coast = cached["coast"] as PackedFloat32Array
		_river_dist = cached["river_dist"] as PackedFloat32Array
		_major_river_dist = cached["major_river_dist"] as PackedFloat32Array
		_forest_grid = cached["forest_grid"] as PackedFloat32Array
		_road_dist = cached["road_dist"] as PackedFloat32Array
		_mtn_env_grid = cached["mtn_env_grid"] as PackedFloat32Array
		_biome_grid = cached["biome_grid"] as PackedByteArray
		_passable_cells = cached["passable_cells"] as PackedByteArray
		_block_reason_cells = cached["block_reason_cells"] as PackedByteArray
		_astar = cached["astar"] as AStarGrid2D
		_is_baked = true
		return

	_bake_terrain_and_nav(nav_cfg)
	_baked_cache[cache_key] = {
		"heights": _heights,
		"coast": _coast,
		"river_dist": _river_dist,
		"major_river_dist": _major_river_dist,
		"forest_grid": _forest_grid,
		"road_dist": _road_dist,
		"mtn_env_grid": _mtn_env_grid,
		"biome_grid": _biome_grid,
		"passable_cells": _passable_cells,
		"block_reason_cells": _block_reason_cells,
		"astar": _astar,
	}
	_is_baked = true


func configure_preview_only(preview_cell_size: float = 5.0) -> void:
	## Lightweight read-only terrain bake for Main Menu 3D diorama backdrop:
	## skips AStarGrid2D navigation & uses a coarser grid (cached statically).
	if geo_data.is_empty():
		load_geography_data()
	else:
		_refresh_geo_tables()

	var geo_bounds: Dictionary = geo_data.get("map_bounds", {}) as Dictionary
	half_x = float(geo_bounds.get("half_x", 240.0))
	half_z = float(geo_bounds.get("half_z", 175.0))
	continent_rx = float(geo_bounds.get("continent_rx", 202.0))
	continent_rz = float(geo_bounds.get("continent_rz", 144.0))
	sea_level = float(geo_bounds.get("sea_level", 0.0))
	_settlement_pads.clear()

	cell_size = maxf(2.5, preview_cell_size)
	nav_w = maxi(16, int(round((half_x * 2.0) / cell_size)))
	nav_h = maxi(16, int(round((half_z * 2.0) / cell_size)))
	grid_w = nav_w + 1
	grid_h = nav_h + 1

	var pkey: String = "%s:%.2f" % [_geo_signature, cell_size]
	if _preview_cache.has(pkey):
		var cached: Dictionary = _preview_cache[pkey] as Dictionary
		_heights = cached["heights"] as PackedFloat32Array
		_coast = cached["coast"] as PackedFloat32Array
		_river_dist = cached["river_dist"] as PackedFloat32Array
		_major_river_dist = cached["major_river_dist"] as PackedFloat32Array
		_forest_grid = cached["forest_grid"] as PackedFloat32Array
		_road_dist = cached["road_dist"] as PackedFloat32Array
		_mtn_env_grid = cached["mtn_env_grid"] as PackedFloat32Array
		_is_baked = true
		return

	_bake_terrain_fields_only()
	_preview_cache[pkey] = {
		"heights": _heights,
		"coast": _coast,
		"river_dist": _river_dist,
		"major_river_dist": _major_river_dist,
		"forest_grid": _forest_grid,
		"road_dist": _road_dist,
		"mtn_env_grid": _mtn_env_grid,
	}
	_is_baked = true


# =========================================================================
# Fast O(1) Baked Field Queries
# =========================================================================

func get_height(x: float, z: float) -> float:
	if _is_baked:
		return _sample_bilinear(_heights, x, z)
	return _eval_height_raw(x, z)


func get_normal(x: float, z: float) -> Vector3:
	const EPS: float = 1.6
	var hx0: float = get_height(x - EPS, z)
	var hx1: float = get_height(x + EPS, z)
	var hz0: float = get_height(x, z - EPS)
	var hz1: float = get_height(x, z + EPS)
	return Vector3(hx0 - hx1, 2.0 * EPS, hz0 - hz1).normalized()


func get_slope(x: float, z: float) -> float:
	var n: Vector3 = get_normal(x, z)
	return clampf(1.0 - n.y, 0.0, 1.0)


func get_coast_value(x: float, z: float) -> float:
	if _is_baked:
		return _sample_bilinear(_coast, x, z)
	return _sample_coast_mask(x, z)


func is_in_sea(x: float, z: float) -> bool:
	return get_coast_value(x, z) <= 0.02


func get_river_distance(x: float, z: float) -> float:
	if _is_baked:
		return _sample_bilinear(_river_dist, x, z)
	return _eval_polyline_min_dist(x, z, _river_splines, false)


func get_major_river_distance(x: float, z: float) -> float:
	if _is_baked:
		return _sample_bilinear(_major_river_dist, x, z)
	return _eval_polyline_min_dist(x, z, _river_splines, true)


func get_road_distance(x: float, z: float) -> float:
	if _is_baked:
		return _sample_bilinear(_road_dist, x, z)
	return _eval_polyline_min_dist(x, z, _road_splines, false)


func is_on_road(x: float, z: float) -> bool:
	return get_road_distance(x, z) <= 3.2 or is_near_bridge(x, z)


func is_near_bridge(x: float, z: float) -> bool:
	## Oriented corridor aligned with each arched stone bridge deck so A* crosses ON the bridge
	## rather than wading through open water 5m beside it.
	var p: Vector2 = Vector2(x, z)
	for br in bridges:
		var bp: Vector2 = Vector2(float(br["x"]), float(br["z"]))
		var r: float = float(br.get("radius", 6.0))
		var rel: Vector2 = p - bp
		if rel.length_squared() > (r + 1.5) * (r + 1.5):
			continue
		var ang_rad: float = deg_to_rad(-float(br.get("angle_deg", 0.0)))
		var dir: Vector2 = Vector2(cos(ang_rad), sin(ang_rad))
		var perp: Vector2 = Vector2(-dir.y, dir.x)
		var half_len: float = maxf(r, clampf(r * 1.35, 6.5, 9.5) * 0.5 + 1.5)
		var half_w: float = maxf(2.4, cell_size * 0.96)
		if absf(rel.dot(dir)) <= half_len and absf(rel.dot(perp)) <= half_w:
			return true
	return false


func get_forest_density(x: float, z: float) -> float:
	if is_in_sea(x, z):
		return 0.0
	if _is_baked:
		return _sample_bilinear(_forest_grid, x, z)
	return _eval_forest_raw(x, z, get_height(x, z))


func get_lake_kind_at(x: float, z: float) -> String:
	for lk in lakes:
		var lx: float = float(lk["x"])
		var lz: float = float(lk["z"])
		var rx: float = maxf(0.5, float(lk["rx"]))
		var rz: float = maxf(0.5, float(lk["rz"]))
		var dx: float = (x - lx) / rx
		var dz: float = (z - lz) / rz
		if dx * dx + dz * dz <= 1.0:
			return String(lk.get("kind", "alpine"))
	return ""


func get_block_reason(x: float, z: float) -> int:
	if absf(x) > half_x - 6.0 or absf(z) > half_z - 6.0 or is_in_sea(x, z):
		return BLOCK_SEA
	if not _is_baked:
		return BLOCK_NONE
	var cell: Vector2i = world_to_cell(Vector2(x, z))
	return int(_block_reason_cells[cell.y * nav_w + cell.x])


func is_blocked_by_mountain(x: float, z: float) -> bool:
	return get_block_reason(x, z) == BLOCK_MOUNTAIN


func is_blocked_by_major_river(x: float, z: float) -> bool:
	return get_block_reason(x, z) == BLOCK_RIVER


func is_passable(x: float, z: float) -> bool:
	if absf(x) > half_x - 6.0 or absf(z) > half_z - 6.0:
		return false
	if is_in_sea(x, z):
		return false
	if not _is_baked:
		return true
	var cell: Vector2i = world_to_cell(Vector2(x, z))
	return _passable_cells[cell.y * nav_w + cell.x] == 1


func world_to_cell(pos: Vector2) -> Vector2i:
	var gx: int = clampi(int(floor((pos.x + half_x) / cell_size)), 0, nav_w - 1)
	var gz: int = clampi(int(floor((pos.y + half_z) / cell_size)), 0, nav_h - 1)
	return Vector2i(gx, gz)


func cell_to_world(cell: Vector2i) -> Vector2:
	return Vector2(
		-half_x + (float(cell.x) + 0.5) * cell_size,
		-half_z + (float(cell.y) + 0.5) * cell_size
	)


func clamp_to_passable(pos: Vector2) -> Vector2:
	var clamped: Vector2 = Vector2(
		clampf(pos.x, -half_x + 7.0, half_x - 7.0),
		clampf(pos.y, -half_z + 7.0, half_z - 7.0)
	)
	if is_passable(clamped.x, clamped.y):
		return clamped
	if _is_baked:
		var start_c: Vector2i = world_to_cell(clamped)
		var best_c: Vector2i = _find_nearest_passable_cell(start_c, 16)
		if best_c.x >= 0:
			var cw_pos: Vector2 = cell_to_world(best_c)
			if is_passable(cw_pos.x, cw_pos.y):
				return cw_pos
	for step_i in range(1, 32):
		var t: float = float(step_i) / 32.0
		var cand: Vector2 = clamped.lerp(Vector2(-4.0, -6.0), t)
		if is_passable(cand.x, cand.y):
			return cand
	return Vector2(-4.0, -6.0)


func is_segment_clear(a: Vector2, b: Vector2) -> bool:
	var d: float = a.distance_to(b)
	if d <= 0.25:
		return is_passable(b.x, b.y)
	var steps: int = maxi(2, int(ceil(d / (cell_size * 0.56))))
	for i in range(1, steps + 1):
		var t: float = float(i) / float(steps)
		var p: Vector2 = a.lerp(b, t)
		if not is_passable(p.x, p.y):
			return false
	return true


func find_path(from_xz: Vector2, to_xz: Vector2) -> Array[Vector2]:
	## Returns an obstacle-avoiding waypoint path (excluding start, ending at reachable destination)
	## routed around solid mountain ridges and across bridges/fords via AStarGrid2D.
	var goal: Vector2 = clamp_to_passable(to_xz)
	if not _is_baked or _astar == null:
		return [goal]

	var start_c: Vector2i = world_to_cell(from_xz)
	if _passable_cells[start_c.y * nav_w + start_c.x] == 0:
		start_c = _find_nearest_passable_cell(start_c, 12)
	var end_c: Vector2i = world_to_cell(goal)
	if _passable_cells[end_c.y * nav_w + end_c.x] == 0:
		end_c = _find_nearest_passable_cell(end_c, 12)
		if end_c.x >= 0:
			goal = cell_to_world(end_c)

	if start_c.x < 0 or end_c.x < 0:
		return [goal]
	if start_c == end_c:
		return [goal]

	var raw_pts: PackedVector2Array = _astar.get_point_path(start_c, end_c)
	if raw_pts.is_empty():
		return []

	var world_pts: Array[Vector2] = []
	world_pts.append(from_xz)
	for i in range(1, raw_pts.size() - 1):
		world_pts.append(raw_pts[i])
	world_pts.append(goal)

	var smoothed: Array[Vector2] = _smooth_path(world_pts)
	if smoothed.size() > 1:
		smoothed.remove_at(0)
	return smoothed


func _smooth_path(pts: Array[Vector2]) -> Array[Vector2]:
	if pts.size() <= 2:
		return pts.duplicate()
	var out: Array[Vector2] = [pts[0]]
	var cur: int = 0
	var n: int = pts.size()
	while cur < n - 1:
		var max_look: int = mini(n - 1, cur + 24)
		var furthest: int = cur + 1
		if max_look > cur + 1 and is_segment_clear(pts[cur], pts[max_look]):
			furthest = max_look
		else:
			# Binary search highest clear look-ahead in [cur + 1, max_look - 1]
			var lo: int = cur + 1
			var hi: int = max_look - 1
			while lo <= hi:
				var mid: int = (lo + hi) >> 1
				if is_segment_clear(pts[cur], pts[mid]):
					furthest = mid
					lo = mid + 1
				else:
					hi = mid - 1
		out.append(pts[furthest])
		cur = furthest
	return out


func _find_nearest_passable_cell(center: Vector2i, max_radius: int) -> Vector2i:
	if center.x >= 0 and center.x < nav_w and center.y >= 0 and center.y < nav_h:
		if _passable_cells[center.y * nav_w + center.x] == 1:
			return center
	for r in range(1, max_radius + 1):
		var best: Vector2i = Vector2i(-1, -1)
		var best_d2: int = 999999
		for dz in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if abs(dx) != r and abs(dz) != r:
					continue
				var nx: int = center.x + dx
				var nz: int = center.y + dz
				if nx < 0 or nx >= nav_w or nz < 0 or nz >= nav_h:
					continue
				if _passable_cells[nz * nav_w + nx] == 1:
					var d2: int = dx * dx + dz * dz
					if d2 < best_d2:
						best_d2 = d2
						best = Vector2i(nx, nz)
		if best.x >= 0:
			return best
	return Vector2i(-1, -1)


# =========================================================================
# Biome, Region & Tactical Battle Generation
# =========================================================================

func get_biome_weights(x: float, z: float) -> Dictionary:
	## Exact v3 organic warped biome weights matching world_map_preview_v3.png.
	var wx: float = x + 14.0 * _fbm(x, z, 36.0, 2, 71)
	var wz: float = z + 14.0 * _fbm(x, z, 36.0, 2, 83)

	var w_val: float = smoothstep(-18.0, -56.0, wx) * smoothstep(-34.0, -68.0, wz)
	var w_fro: float = smoothstep(-22.0, 18.0, wx) * smoothstep(-26.0, -64.0, wz)
	var w_gry: float = smoothstep(-20.0, -56.0, wx) * smoothstep(38.0, 72.0, wz)
	var w_ash: float = smoothstep(42.0, 74.0, wx) * smoothstep(-52.0, -24.0, wz) * smoothstep(54.0, 32.0, wz)
	var w_sol: float = smoothstep(4.0, 44.0, wx) * smoothstep(40.0, 68.0, wz)

	var non_temp: float = clampf(w_val + w_fro + w_gry + w_ash + w_sol, 0.0, 1.0)
	var w_temp: float = 1.0 - non_temp
	var total: float = w_temp + w_val + w_fro + w_gry + w_ash + w_sol
	if total <= 0.0001:
		return {"temperate": 1.0, "highland": 0.0, "valgard": 0.0, "snow": 0.0, "steppe": 0.0, "desert": 0.0}
	return {
		"temperate": w_temp / total,
		"highland": w_gry / total,
		"valgard": w_val / total,
		"snow": w_fro / total,
		"steppe": w_ash / total,
		"desert": w_sol / total,
	}


func get_biome(x: float, z: float) -> String:
	var w: Dictionary = get_biome_weights(x, z)
	var w_snow: float = float(w["snow"])
	var w_des: float = float(w["desert"])
	var w_stp: float = float(w["steppe"])
	var w_gry: float = float(w["highland"])
	var w_val: float = float(w["valgard"])

	if w_snow >= 0.45:
		return "snow"
	if w_des >= 0.45:
		return "desert"
	if w_stp >= 0.45:
		return "steppe"
	if w_gry >= 0.45:
		return "highland"
	if w_val >= 0.45:
		return "snow" if z <= -122.0 else "highland"
	return "temperate"


func get_region_faction(x: float, z: float) -> String:
	if Vector2(x, z).distance_to(Vector2(-4.0, -6.0)) <= 26.0:
		return "crownlands"
	var w: Dictionary = get_biome_weights(x, z)
	var mapping: Array[Array] = [
		["temperate", "aurelia"],
		["highland", "greystone"],
		["valgard", "valgard"],
		["snow", "frostmarch"],
		["steppe", "ashland"],
		["desert", "solari"],
	]
	var best_fid: String = "aurelia"
	var best_w: float = -1.0
	for pair in mapping:
		var val: float = float(w.get(String(pair[0]), 0.0))
		if val > best_w:
			best_w = val
			best_fid = String(pair[1])
	return best_fid


func get_biome_fast(x: float, z: float) -> String:
	## O(1) lookup against the baked dominant biome grid (zero fBm calls per tick).
	if not _is_baked or _biome_grid.is_empty():
		return get_biome(x, z)
	var gx: int = clampi(int(round((x + half_x) / cell_size)), 0, grid_w - 1)
	var gz: int = clampi(int(round((z + half_z) / cell_size)), 0, grid_h - 1)
	var bid: int = int(_biome_grid[gz * grid_w + gx])
	return BIOME_NAMES[clampi(bid, 0, BIOME_NAMES.size() - 1)]


func get_move_speed_mult(x: float, z: float) -> float:
	## Fast O(1) movement speed multiplier for overworld AI parties (zero fBm, zero dictionary allocs).
	var h: float = get_height(x, z)
	var on_road: bool = is_on_road(x, z)
	var forest: float = get_forest_density(x, z)
	var biome: String = get_biome_fast(x, z)
	var move_mult: float = 1.0
	if on_road:
		move_mult *= 1.12
	if h > 5.8:
		move_mult *= 0.76
	elif h > 4.2:
		move_mult *= 0.88
	if forest > 0.58 and not on_road:
		move_mult *= 0.88
	if biome == "snow":
		move_mult *= 0.90
	elif biome == "desert":
		move_mult *= 0.92
	return move_mult


func get_terrain_features(x: float, z: float) -> Dictionary:
	var h: float = get_height(x, z)
	var slope: float = get_slope(x, z)
	var biome: String = get_biome(x, z)
	var forest: float = get_forest_density(x, z)
	var river_d: float = get_river_distance(x, z)
	var near_river: bool = river_d <= 6.5
	var on_road: bool = is_on_road(x, z)
	var ruggedness: float = clampf(0.24 + (h - 2.0) * 0.09 + slope * 1.8, 0.14, 0.95)
	if biome == "steppe" or biome == "desert":
		ruggedness = clampf(ruggedness * 0.72, 0.12, 0.75)
	elif biome == "highland":
		ruggedness = clampf(ruggedness + 0.18, 0.35, 0.95)

	var move_mult: float = 1.0
	if on_road:
		move_mult *= 1.12
	if h > 5.8:
		move_mult *= 0.76
	elif h > 4.2:
		move_mult *= 0.88
	if forest > 0.58 and not on_road:
		move_mult *= 0.88
	if biome == "snow":
		move_mult *= 0.90
	elif biome == "desert":
		move_mult *= 0.92

	return {
		"biome": biome,
		"height": h,
		"slope": slope,
		"ruggedness": ruggedness,
		"forest_density": forest,
		"has_river": near_river,
		"on_road": on_road,
		"is_water": is_in_sea(x, z),
		"is_mountain": h > 5.5,
		"move_speed_mult": move_mult,
		"region_faction": get_region_faction(x, z),
	}


func build_battle_scene_params(pos: Vector2, ai_tier: int = 2, seed_override: int = 0) -> BattleSceneParams:
	var feat: Dictionary = get_terrain_features(pos.x, pos.y)
	var p: BattleSceneParams = BattleSceneParams.new()
	var derived_seed: int = seed_override
	if derived_seed <= 0:
		var ix: int = int(round(pos.x * 13.0))
		var iz: int = int(round(pos.y * 29.0))
		derived_seed = abs((ix * 73856093) ^ (iz * 19349663) ^ 104729) % 899999 + 100000
	p.seed = derived_seed
	p.battle_mode = "field"
	p.biome = String(feat["biome"])
	p.ruggedness = float(feat["ruggedness"])
	p.forest_density = float(feat["forest_density"])
	p.has_river = bool(feat["has_river"])
	p.team0_ai_tier = 0
	p.team1_ai_tier = clampi(ai_tier, 1, 5)
	return p


func get_road_splines() -> Array[Dictionary]:
	return _road_splines


func get_river_splines() -> Array[Dictionary]:
	return _river_splines


# =========================================================================
# Geography Parsing & Grid Baking
# =========================================================================

func _refresh_geo_tables() -> void:
	# Sort dictionary keys, preserve array order, and keep full numeric precision.
	var signature: String = JSON.stringify(geo_data, "", true, true).sha256_text()
	if signature != _geo_signature:
		_parse_geo_tables()
		_geo_signature = signature


func _parse_geo_tables() -> void:
	mountains.clear()
	rivers.clear()
	lakes.clear()
	forest_zones.clear()
	roads.clear()
	bridges.clear()
	landmarks.clear()
	_mountain_splines.clear()
	_river_splines.clear()
	_road_splines.clear()
	_bays.clear()
	_bulges.clear()
	_skerries.clear()

	var coast_cfg: Dictionary = geo_data.get("coastline", {}) as Dictionary
	for b_var in (coast_cfg.get("bays", []) as Array):
		if b_var is Dictionary:
			_bays.append((b_var as Dictionary).duplicate(true))
	for bg_var in (coast_cfg.get("bulges", []) as Array):
		if bg_var is Dictionary:
			_bulges.append((bg_var as Dictionary).duplicate(true))
	for sk_var in (coast_cfg.get("skerries", []) as Array):
		if sk_var is Dictionary:
			_skerries.append((sk_var as Dictionary).duplicate(true))

	for m_var in (geo_data.get("mountains", []) as Array):
		if m_var is Dictionary:
			var md: Dictionary = m_var as Dictionary
			mountains.append(md)
			var pts: Array[Vector2] = _parse_pts(md.get("points", []) as Array)
			var spts: PackedVector2Array = catmull_rom_spline(pts, 6)
			_mountain_splines.append(_make_polyline_record(md, spts, float(md.get("half_width", 8.0)) * 3.5))

	for r_var in (geo_data.get("rivers", []) as Array):
		if r_var is Dictionary:
			var rd: Dictionary = r_var as Dictionary
			rivers.append(rd)
			var pts: Array[Vector2] = _parse_pts(rd.get("points", []) as Array)
			var spts: PackedVector2Array = catmull_rom_spline(pts, 8)
			_river_splines.append(_make_polyline_record(rd, spts, 10.0))

	for l_var in (geo_data.get("lakes", []) as Array):
		if l_var is Dictionary:
			lakes.append(l_var as Dictionary)

	for f_var in (geo_data.get("forest_zones", []) as Array):
		if f_var is Dictionary:
			forest_zones.append(f_var as Dictionary)

	for rd_var in (geo_data.get("roads", []) as Array):
		if rd_var is Dictionary:
			var rspec: Dictionary = rd_var as Dictionary
			roads.append(rspec)
			var pts: Array[Vector2] = _parse_pts(rspec.get("points", []) as Array)
			var spts: PackedVector2Array = catmull_rom_spline(pts, 8)
			_road_splines.append(_make_polyline_record(rspec, spts, 8.0))

	for br_var in (geo_data.get("bridges", []) as Array):
		if br_var is Dictionary:
			bridges.append(br_var as Dictionary)

	for lm_var in (geo_data.get("landmarks", []) as Array):
		if lm_var is Dictionary:
			var lmd: Dictionary = (lm_var as Dictionary).duplicate(true)
			lmd["pos"] = Vector2(float(lmd.get("x", 0.0)), float(lmd.get("z", 0.0)))
			landmarks.append(lmd)

	var ml: Variant = geo_data.get("map_labels", {})
	map_labels = (ml as Dictionary).duplicate(true) if ml is Dictionary else {}


func _make_cache_key() -> String:
	var bake_inputs: Array = [half_x, half_z, continent_rx, continent_rz, sea_level, cell_size, _settlement_pads]
	return "%s:%s" % [_geo_signature, var_to_bytes(bake_inputs).hex_encode().sha256_text()]


func _bake_terrain_fields_only() -> void:
	var total_v: int = grid_w * grid_h
	_heights = PackedFloat32Array()
	_coast = PackedFloat32Array()
	_river_dist = PackedFloat32Array()
	_major_river_dist = PackedFloat32Array()
	_forest_grid = PackedFloat32Array()
	_road_dist = PackedFloat32Array()
	_mtn_env_grid = PackedFloat32Array()

	_heights.resize(total_v)
	_coast.resize(total_v)
	_river_dist.resize(total_v)
	_major_river_dist.resize(total_v)
	_forest_grid.resize(total_v)
	_road_dist.resize(total_v)
	_mtn_env_grid.resize(total_v)
	_biome_grid = PackedByteArray()
	_biome_grid.resize(total_v)

	# Pass 1: evaluate exact v3 terrain heightfield & distances on grid vertices
	var idx: int = 0
	for gz in range(grid_h):
		var z: float = -half_z + float(gz) * cell_size
		for gx in range(grid_w):
			var x: float = -half_x + float(gx) * cell_size
			var c_val: float = _sample_coast_mask(x, z)
			_coast[idx] = c_val

			var rd_all: float = _eval_polyline_min_dist(x, z, _river_splines, false)
			var rd_maj: float = _eval_polyline_min_dist(x, z, _river_splines, true)
			var road_d: float = _eval_polyline_min_dist(x, z, _road_splines, false)
			_river_dist[idx] = rd_all
			_major_river_dist[idx] = rd_maj
			_road_dist[idx] = road_d

			var m_res: Vector2 = _eval_mountain_envelopes(x, z)
			var m_env: float = m_res.x
			_mtn_env_grid[idx] = m_res.y

			var h_val: float = _eval_height_from_parts(x, z, c_val, m_env, rd_all)
			_heights[idx] = h_val
			_forest_grid[idx] = _eval_forest_raw(x, z, h_val) if c_val > 0.02 else 0.0
			var bname: String = get_biome(x, z)
			var bid: int = 0
			match bname:
				"highland": bid = 1
				"snow": bid = 2
				"steppe": bid = 3
				"desert": bid = 4
				_: bid = 0
			_biome_grid[idx] = bid
			idx += 1


func _bake_terrain_and_nav(nav_cfg: Dictionary) -> void:
	_bake_terrain_fields_only()

	# Pass 2: build navigation cell passability & AStarGrid2D
	var total_c: int = nav_w * nav_h
	_passable_cells = PackedByteArray()
	_block_reason_cells = PackedByteArray()
	_passable_cells.resize(total_c)
	_block_reason_cells.resize(total_c)

	var mtn_block_thresh: float = float(nav_cfg.get("mountain_block_env", 4.4))
	var riv_block_hw: float = float(nav_cfg.get("major_river_block_half_width", 2.6))
	var settle_clear_r: float = float(nav_cfg.get("settlement_pad_clear_radius", 5.0))
	var settle_clear_r2: float = settle_clear_r * settle_clear_r
	var road_clear_r: float = float(nav_cfg.get("road_pass_clear_radius", 3.0))
	var road_cost_mult: float = float(nav_cfg.get("road_cost_mult", 0.62))

	# Pre-stamp settlement pad clearance in local AABBs (~4k checks instead of 2.74M)
	var pad_mask: PackedByteArray = PackedByteArray()
	pad_mask.resize(total_c)
	var r_cells: int = int(ceil(settle_clear_r / cell_size)) + 1
	for pad in _settlement_pads:
		var pcx: int = int(floor((pad.x + half_x) / cell_size))
		var pcz: int = int(floor((pad.y + half_z) / cell_size))
		var x0: int = maxi(0, pcx - r_cells)
		var x1: int = mini(nav_w - 1, pcx + r_cells)
		var z0: int = maxi(0, pcz - r_cells)
		var z1: int = mini(nav_h - 1, pcz + r_cells)
		for cz_p in range(z0, z1 + 1):
			var wz_p: float = -half_z + (float(cz_p) + 0.5) * cell_size
			var dz_p: float = wz_p - pad.y
			var row_off: int = cz_p * nav_w
			for cx_p in range(x0, x1 + 1):
				var wx_p: float = -half_x + (float(cx_p) + 0.5) * cell_size
				var dx_p: float = wx_p - pad.x
				var d2_pad: float = dx_p * dx_p + dz_p * dz_p
				if d2_pad <= settle_clear_r2:
					var ci_p: int = row_off + cx_p
					if d2_pad <= 4.84:
						pad_mask[ci_p] = 2
					elif pad_mask[ci_p] == 0:
						pad_mask[ci_p] = 1

	_astar = AStarGrid2D.new()
	_astar.region = Rect2i(0, 0, nav_w, nav_h)
	_astar.cell_size = Vector2(cell_size, cell_size)
	_astar.offset = Vector2(-half_x + cell_size * 0.5, -half_z + cell_size * 0.5)
	_astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	_astar.default_compute_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	_astar.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	_astar.update()

	var cidx: int = 0
	for cz in range(nav_h):
		var wz: float = -half_z + (float(cz) + 0.5) * cell_size
		for cx in range(nav_w):
			var wx: float = -half_x + (float(cx) + 0.5) * cell_size

			var c_val: float = _sample_grid_cell_avg(_coast, cx, cz)
			var h_val: float = _sample_grid_cell_avg(_heights, cx, cz)
			var m_blk: float = _sample_grid_cell_avg(_mtn_env_grid, cx, cz)
			var maj_rd: float = _sample_grid_cell_min(_major_river_dist, cx, cz)
			var road_d: float = _sample_grid_cell_min(_road_dist, cx, cz)
			var fd: float = _sample_grid_cell_avg(_forest_grid, cx, cz)

			var pflag: int = pad_mask[cidx]
			var near_settle: bool = (pflag >= 1)
			var near_settle_core: bool = (pflag >= 2)
			var near_br: bool = is_near_bridge(wx, wz)
			var on_road_pass: bool = (road_d <= road_clear_r) or near_br

			var reason: int = BLOCK_NONE
			if absf(wx) > half_x - 6.0 or absf(wz) > half_z - 6.0 or c_val <= 0.02:
				reason = BLOCK_SEA
			elif _is_in_blocking_lake(wx, wz) and not near_settle:
				reason = BLOCK_LAKE
			elif m_blk > mtn_block_thresh and not near_settle and not on_road_pass:
				reason = BLOCK_MOUNTAIN
			elif maj_rd < riv_block_hw and not near_br and not near_settle_core:
				reason = BLOCK_RIVER

			_block_reason_cells[cidx] = reason
			var is_open: bool = (reason == BLOCK_NONE)
			_passable_cells[cidx] = 1 if is_open else 0
			var cell_v: Vector2i = Vector2i(cx, cz)
			if not is_open:
				_astar.set_point_solid(cell_v, true)
			else:
				var w_scale: float = 1.0
				if on_road_pass:
					w_scale = road_cost_mult
				else:
					if h_val > 4.2:
						w_scale += 0.35
					if fd > 0.55:
						w_scale += 0.22
					var bm: String = get_biome(wx, wz)
					if bm == "snow" or bm == "desert":
						w_scale += 0.16
				_astar.set_point_weight_scale(cell_v, w_scale)
			cidx += 1

	# Flood-fill from Caelis (-4, -6) to seal tiny disconnected offshore skerries (DATA-02)
	_prune_disconnected_passable_cells(Vector2(-4.0, -6.0))


func _prune_disconnected_passable_cells(anchor_world: Vector2) -> void:
	var start: Vector2i = world_to_cell(anchor_world)
	var start_idx: int = start.y * nav_w + start.x
	if start_idx < 0 or start_idx >= _passable_cells.size() or _passable_cells[start_idx] != 1:
		return
	var total_cells: int = nav_w * nav_h
	var visited: PackedByteArray = PackedByteArray()
	visited.resize(total_cells)
	visited.fill(0)
	var queue: PackedInt32Array = PackedInt32Array()
	queue.resize(total_cells)
	var head: int = 0
	var tail: int = 0
	visited[start_idx] = 1
	queue[tail] = start_idx
	tail += 1
	while head < tail:
		var cur: int = queue[head]
		head += 1
		var cx: int = cur % nav_w
		var cz: int = cur / nav_w
		if cx > 0:
			var n0: int = cur - 1
			if visited[n0] == 0 and _passable_cells[n0] == 1:
				visited[n0] = 1
				queue[tail] = n0
				tail += 1
		if cx + 1 < nav_w:
			var n1: int = cur + 1
			if visited[n1] == 0 and _passable_cells[n1] == 1:
				visited[n1] = 1
				queue[tail] = n1
				tail += 1
		if cz > 0:
			var n2: int = cur - nav_w
			if visited[n2] == 0 and _passable_cells[n2] == 1:
				visited[n2] = 1
				queue[tail] = n2
				tail += 1
		if cz + 1 < nav_h:
			var n3: int = cur + nav_w
			if visited[n3] == 0 and _passable_cells[n3] == 1:
				visited[n3] = 1
				queue[tail] = n3
				tail += 1

	for i in range(total_cells):
		if _passable_cells[i] == 1 and visited[i] == 0:
			_passable_cells[i] = 0
			_block_reason_cells[i] = BLOCK_SEA
			_astar.set_point_solid(Vector2i(i % nav_w, i / nav_w), true)


func _is_in_blocking_lake(x: float, z: float) -> bool:
	for lk in lakes:
		if not bool(lk.get("blocks_movement", false)):
			continue
		var lx: float = float(lk["x"])
		var lz: float = float(lk["z"])
		var rx: float = maxf(0.5, float(lk["rx"]))
		var rz: float = maxf(0.5, float(lk["rz"]))
		var dx: float = (x - lx) / rx
		var dz: float = (z - lz) / rz
		if dx * dx + dz * dz <= 0.85:
			return true
	return false


func _sample_grid_cell_avg(arr: PackedFloat32Array, cx: int, cz: int) -> float:
	var i00: int = cz * grid_w + cx
	var i10: int = i00 + 1
	var i01: int = i00 + grid_w
	var i11: int = i01 + 1
	return (arr[i00] + arr[i10] + arr[i01] + arr[i11]) * 0.25


func _sample_grid_cell_min(arr: PackedFloat32Array, cx: int, cz: int) -> float:
	var i00: int = cz * grid_w + cx
	var i10: int = i00 + 1
	var i01: int = i00 + grid_w
	var i11: int = i01 + 1
	return minf(minf(arr[i00], arr[i10]), minf(arr[i01], arr[i11]))


func _sample_bilinear(arr: PackedFloat32Array, x: float, z: float) -> float:
	var fx: float = clampf((x + half_x) / cell_size, 0.0, float(grid_w - 1) - 0.0001)
	var fz: float = clampf((z + half_z) / cell_size, 0.0, float(grid_h - 1) - 0.0001)
	var ix: int = int(floor(fx))
	var iz: int = int(floor(fz))
	var tx: float = fx - float(ix)
	var tz: float = fz - float(iz)
	var i00: int = iz * grid_w + ix
	var v00: float = arr[i00]
	var v10: float = arr[i00 + 1]
	var v01: float = arr[i00 + grid_w]
	var v11: float = arr[i00 + grid_w + 1]
	var nx0: float = v00 + (v10 - v00) * tx
	var nx1: float = v01 + (v11 - v01) * tx
	return nx0 + (nx1 - nx0) * tz


# =========================================================================
# Exact v3 Procedural Math (matching render_world_preview_v2.py)
# =========================================================================

func _sample_coast_mask(x: float, z: float) -> float:
	var nx: float = x / continent_rx
	var nz: float = z / continent_rz
	var ang: float = atan2(nz, nx)

	var wobble: float = (
		0.055 * sin(ang * 3.0 + 0.5)
		+ 0.042 * cos(ang * 5.0 - 0.8)
		+ 0.026 * sin(ang * 7.0 + 1.4)
		+ 0.016 * cos(ang * 11.0 - 0.3)
	)
	var coast_detail: float = 0.028 * _fbm(x, z, 22.0, 3, 409)

	var bay_sum: float = 0.0
	for b in _bays:
		var dx: float = (x - float(b["x"])) / float(b["rx"])
		var dz: float = (z - float(b["z"])) / float(b["rz"])
		var d2: float = dx * dx + dz * dz
		if d2 < 9.0:
			bay_sum += float(b["amp"]) * exp(-0.5 * d2)

	var nw_mask: float = smoothstep(-48.0, -108.0, x) * smoothstep(-42.0, -88.0, z)
	var fjords: float = nw_mask * (0.055 * sin(ang * 21.0 + 0.9) + 0.025 * cos(ang * 37.0))

	var bulge_sum: float = 0.0
	for bg in _bulges:
		var dx: float = (x - float(bg["x"])) / float(bg["rx"])
		var dz: float = (z - float(bg["z"])) / float(bg["rz"])
		var d2: float = dx * dx + dz * dz
		if d2 < 9.0:
			bulge_sum += float(bg["amp"]) * exp(-0.5 * d2)

	var skerry_sum: float = 0.0
	for sk in _skerries:
		var dx: float = (x - float(sk["x"])) / float(sk["rx"])
		var dz: float = (z - float(sk["z"])) / float(sk["rz"])
		var d2: float = dx * dx + dz * dz
		if d2 < 8.0:
			skerry_sum += float(sk["amp"]) * exp(-0.5 * d2)
	if skerry_sum > 0.005:
		skerry_sum += 0.045 * _fbm(x, z, 10.0, 3, 911)

	var dist: float = sqrt(nx * nx + nz * nz)
	var mask: float = (1.0 + wobble + coast_detail + fjords + bulge_sum - bay_sum) - dist
	if skerry_sum > 0.005:
		mask = maxf(mask, skerry_sum - 0.088)
	return mask


func _eval_mountain_envelopes(x: float, z: float) -> Vector2:
	## Returns Vector2(visual_mtn_env, blocking_mtn_env).
	var env_all: float = 0.0
	var env_blk: float = 0.0
	for rec in _mountain_splines:
		if x < float(rec["min_x"]) or x > float(rec["max_x"]) or z < float(rec["min_z"]) or z > float(rec["max_z"]):
			continue
		var d: float = _polyline_dist_pts(x, z, rec["pts"] as PackedVector2Array)
		var hw: float = float(rec["half_width"])
		var u: float = d / hw
		if u > 3.5:
			continue
		var val: float = float(rec["peak_height"]) * exp(-0.5 * u * u)
		env_all = maxf(env_all, val)
		if bool(rec.get("blocks_movement", false)):
			env_blk = maxf(env_blk, val)
	return Vector2(env_all, env_blk)


func _eval_height_raw(x: float, z: float) -> float:
	var c_val: float = _sample_coast_mask(x, z)
	var m_env: float = _eval_mountain_envelopes(x, z).x
	var rd: float = _eval_polyline_min_dist(x, z, _river_splines, false)
	return _eval_height_from_parts(x, z, c_val, m_env, rd)


func _eval_height_from_parts(x: float, z: float, coast_val: float, mtn_env: float, river_d: float) -> float:
	if coast_val <= 0.0:
		var depth_t: float = clampf(-coast_val * 2.5, 0.0, 1.0)
		return -0.35 - 3.8 * depth_t

	var coast_s: float = smoothstep(0.0, 0.16, coast_val)
	var base_h: float = 0.45 + 1.8 * coast_s
	var rolling: float = _fbm(x, z, 38.0, 3, 101) * 1.45

	var mtn: float = 0.0
	if mtn_env > 0.05:
		var ridge_tex: float = _ridged_fbm(x, z, 14.0, 3, 211)
		mtn = mtn_env * (0.48 + 0.88 * ridge_tex) * smoothstep(0.02, 0.16, coast_val)

	var river_carve: float = 0.0
	if river_d < 7.0:
		river_carve = (1.0 - smoothstep(1.2, 7.0, river_d)) * 1.05

	var h: float = base_h + rolling * smoothstep(0.02, 0.22, coast_val) + mtn - river_carve

	# Flatten gentle habitable pads around settlements
	var p: Vector2 = Vector2(x, z)
	for pad in _settlement_pads:
		var d2: float = p.distance_squared_to(pad)
		if d2 < 90.25: # 9.5^2
			var d: float = sqrt(d2)
			var pad_t: float = 1.0 - smoothstep(3.0, 9.5, d)
			var target_pad_h: float = clampf(h, 1.5, 4.4)
			h = lerpf(h, target_pad_h, pad_t * 0.85)

	return maxf(0.18, h)


func _eval_forest_raw(x: float, z: float, h: float) -> float:
	if h > 6.2:
		return 0.0
	var best: float = 0.0
	var noise_w: float = 0.22 * _fbm(x, z, 14.0, 2, 719)
	for fz in forest_zones:
		var fx: float = float(fz["cx"])
		var fcz: float = float(fz["cz"])
		var rx: float = float(fz["rx"])
		var rz: float = float(fz["rz"])
		var dx: float = (x - fx) / rx
		var dz: float = (z - fcz) / rz
		if dx * dx + dz * dz > 1.8:
			continue
		var fd: float = sqrt(dx * dx + dz * dz) + noise_w
		var fm: float = (1.0 - smoothstep(0.55, 1.05, fd)) * float(fz.get("density", 0.8))
		best = maxf(best, fm)
	best *= (1.0 - smoothstep(4.2, 6.2, h))
	return clampf(best, 0.0, 1.0)


func _eval_polyline_min_dist(x: float, z: float, list: Array[Dictionary], major_only: bool) -> float:
	var best: float = 9999.0
	for rec in list:
		if major_only and not bool(rec.get("blocks_movement", false)):
			continue
		if x < float(rec["min_x"]) or x > float(rec["max_x"]) or z < float(rec["min_z"]) or z > float(rec["max_z"]):
			continue
		var d: float = _polyline_dist_pts(x, z, rec["pts"] as PackedVector2Array)
		if d < best:
			best = d
	return best


static func _polyline_dist_pts(x: float, z: float, pts: PackedVector2Array) -> float:
	var n: int = pts.size()
	if n < 2:
		return 9999.0
	var best_sq: float = 99999999.0
	for i in range(n - 1):
		var a: Vector2 = pts[i]
		var b: Vector2 = pts[i + 1]
		var dx: float = b.x - a.x
		var dz: float = b.y - a.y
		var l2: float = dx * dx + dz * dz + 0.00001
		var t: float = clampf(((x - a.x) * dx + (z - a.y) * dz) / l2, 0.0, 1.0)
		var cx: float = a.x + t * dx
		var cz: float = a.y + t * dz
		var ex: float = x - cx
		var ez: float = z - cz
		var d2: float = ex * ex + ez * ez
		if d2 < best_sq:
			best_sq = d2
	return sqrt(best_sq)


static func _parse_pts(raw_pts: Array) -> Array[Vector2]:
	var out: Array[Vector2] = []
	for p_var in raw_pts:
		if p_var is Array and (p_var as Array).size() >= 2:
			var pa: Array = p_var as Array
			out.append(Vector2(float(pa[0]), float(pa[1])))
	return out


static func _make_polyline_record(meta: Dictionary, pts: PackedVector2Array, pad: float) -> Dictionary:
	var min_x: float = 99999.0
	var max_x: float = -99999.0
	var min_z: float = 99999.0
	var max_z: float = -99999.0
	for p in pts:
		min_x = minf(min_x, p.x)
		max_x = maxf(max_x, p.x)
		min_z = minf(min_z, p.y)
		max_z = maxf(max_z, p.y)
	var rec: Dictionary = meta.duplicate(false)
	rec["pts"] = pts
	rec["min_x"] = min_x - pad
	rec["max_x"] = max_x + pad
	rec["min_z"] = min_z - pad
	rec["max_z"] = max_z + pad
	return rec


static func catmull_rom_spline(pts: Array[Vector2], samples_per_seg: int = 8) -> PackedVector2Array:
	var out: PackedVector2Array = PackedVector2Array()
	if pts.size() < 2:
		for p in pts:
			out.append(p)
		return out
	var ext: Array[Vector2] = [pts[0]]
	for p in pts:
		ext.append(p)
	ext.append(pts[pts.size() - 1])
	for i in range(1, ext.size() - 2):
		var p0: Vector2 = ext[i - 1]
		var p1: Vector2 = ext[i]
		var p2: Vector2 = ext[i + 1]
		var p3: Vector2 = ext[i + 2]
		for s in range(samples_per_seg):
			var t: float = float(s) / float(samples_per_seg)
			var t2: float = t * t
			var t3: float = t2 * t
			var x: float = 0.5 * (
				(2.0 * p1.x)
				+ (-p0.x + p2.x) * t
				+ (2.0 * p0.x - 5.0 * p1.x + 4.0 * p2.x - p3.x) * t2
				+ (-p0.x + 3.0 * p1.x - 3.0 * p2.x + p3.x) * t3
			)
			var z: float = 0.5 * (
				(2.0 * p1.y)
				+ (-p0.y + p2.y) * t
				+ (2.0 * p0.y - 5.0 * p1.y + 4.0 * p2.y - p3.y) * t2
				+ (-p0.y + 3.0 * p1.y - 3.0 * p2.y + p3.y) * t3
			)
			out.append(Vector2(x, z))
	out.append(pts[pts.size() - 1])
	return out


static func _hash2(ix: int, iz: int, seed_val: int) -> float:
	var n: int = ((ix * 374761393) + (iz * 668265263) + (seed_val * 1442695041)) & 0x7FFFFFFF
	n = ((n ^ (n >> 13)) * 1274126177) & 0x7FFFFFFF
	n = n ^ (n >> 16)
	return (float(n & 0x00FFFFFF) / 8388608.0) - 1.0


static func _value_noise_2d(x: float, z: float, scale: float, seed_val: int) -> float:
	var gx: float = x / scale
	var gz: float = z / scale
	var ix: int = int(floor(gx))
	var iz: int = int(floor(gz))
	var fx: float = gx - float(ix)
	var fz: float = gz - float(iz)
	var ux: float = fx * fx * (3.0 - 2.0 * fx)
	var uz: float = fz * fz * (3.0 - 2.0 * fz)
	var v00: float = _hash2(ix, iz, seed_val)
	var v10: float = _hash2(ix + 1, iz, seed_val)
	var v01: float = _hash2(ix, iz + 1, seed_val)
	var v11: float = _hash2(ix + 1, iz + 1, seed_val)
	var nx0: float = v00 + (v10 - v00) * ux
	var nx1: float = v01 + (v11 - v01) * ux
	return nx0 + (nx1 - nx0) * uz


static func _fbm(x: float, z: float, base_scale: float, octaves: int, seed_val: int) -> float:
	var val: float = 0.0
	var amp: float = 0.55
	var sc: float = base_scale
	for o in range(octaves):
		val += amp * _value_noise_2d(x, z, sc, seed_val + o * 97)
		sc *= 0.52
		amp *= 0.50
	return val


static func _ridged_fbm(x: float, z: float, base_scale: float, octaves: int, seed_val: int) -> float:
	var val: float = 0.0
	var amp: float = 0.58
	var sc: float = base_scale
	for o in range(octaves):
		var n: float = 1.0 - absf(_value_noise_2d(x, z, sc, seed_val + o * 131))
		val += amp * (n * n)
		sc *= 0.52
		amp *= 0.52
	return val
