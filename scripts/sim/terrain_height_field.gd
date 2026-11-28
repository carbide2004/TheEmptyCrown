class_name TerrainHeightField
extends RefCounted
## Pure mathematical 150x150m seeded medieval battlefield heightfield.
## Centered at (0, 0) spanning [-75, 75] on X and Z axes.
## Supports dramatic terraced hills/ridges, optional fordable valley river,
## and embedded SiegeLayout fortress geometry in siege mode.

const HALF_SIZE: float = 75.0
const SIZE: float = 150.0
const GRID_RES: int = 150 # 1.0m cell resolution -> 151x151 baked height LUT
const WATER_LEVEL: float = -1.6
const RIVER_HALF_WIDTH: float = 4.0

var terrain_seed: int = 104729
var params: BattleSceneParams = null
var siege_layout: SiegeLayout = null

# Deterministic seeded phase offsets & ridge tweaks
var _phase_a: float = 0.0
var _phase_b: float = 0.0
var _phase_c: float = 0.0
var _river_z_offset: float = 0.0
var _north_ridge_center: Vector2 = Vector2(-12.0, -34.0)
var _south_ridge_center: Vector2 = Vector2(24.0, 30.0)
var _west_knoll_center: Vector2 = Vector2(-42.0, 4.0)
var _east_knoll_center: Vector2 = Vector2(44.0, -14.0)
var _height_grid: PackedFloat32Array = PackedFloat32Array()


func _init(seed_value: int = 104729, p_params: BattleSceneParams = null) -> void:
	if p_params != null:
		params = p_params.duplicate_params()
		terrain_seed = params.seed
	else:
		params = BattleSceneParams.create_field_default(seed_value)
		terrain_seed = seed_value
	init_seed(terrain_seed)


func init_from_params(p_params: BattleSceneParams) -> void:
	if p_params == null:
		params = BattleSceneParams.create_field_default(terrain_seed)
	else:
		params = p_params.duplicate_params()
	init_seed(params.seed)


func init_seed(seed_value: int) -> void:
	terrain_seed = seed_value
	if params == null:
		params = BattleSceneParams.create_field_default(seed_value)
	else:
		params.seed = seed_value

	if params.battle_mode == "siege":
		siege_layout = SiegeLayout.new(params.siege_tier)
	else:
		siege_layout = null

	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value
	_phase_a = rng.randf_range(0.0, TAU)
	_phase_b = rng.randf_range(0.0, TAU)
	_phase_c = rng.randf_range(0.0, TAU)
	_river_z_offset = rng.randf_range(-2.5, 2.5) if siege_layout == null else rng.randf_range(8.5, 11.5)

	# Keep tactical hills near iconic positions while varying naturally per seed
	_north_ridge_center = Vector2(
		rng.randf_range(-18.0, -4.0),
		rng.randf_range(-38.0, -31.0)
	)
	_south_ridge_center = Vector2(
		rng.randf_range(16.0, 30.0),
		rng.randf_range(26.0, 35.0)
	)
	_west_knoll_center = Vector2(
		rng.randf_range(-48.0, -36.0),
		rng.randf_range(-6.0, 12.0)
	)
	_east_knoll_center = Vector2(
		rng.randf_range(38.0, 49.0),
		rng.randf_range(-20.0, -6.0)
	)
	_bake_height_grid()


func _bake_height_grid() -> void:
	var stride: int = GRID_RES + 1
	_height_grid.resize(stride * stride)
	var step_m: float = SIZE / float(GRID_RES)
	var idx: int = 0
	for gz in range(stride):
		var z: float = -HALF_SIZE + float(gz) * step_m
		for gx in range(stride):
			var x: float = -HALF_SIZE + float(gx) * step_m
			_height_grid[idx] = _eval_height_exact(x, z)
			idx += 1


func get_baked_height(x: float, z: float) -> float:
	if _height_grid.is_empty():
		return _eval_height_exact(x, z)
	var u: float = clampf((x + HALF_SIZE) / SIZE * float(GRID_RES), 0.0, float(GRID_RES) - 0.0001)
	var v: float = clampf((z + HALF_SIZE) / SIZE * float(GRID_RES), 0.0, float(GRID_RES) - 0.0001)
	var ix: int = int(u)
	var iz: int = int(v)
	var fx: float = u - float(ix)
	var fz: float = v - float(iz)
	var stride: int = GRID_RES + 1
	var row0: int = iz * stride + ix
	var row1: int = row0 + stride
	var h00: float = _height_grid[row0]
	var h10: float = _height_grid[row0 + 1]
	var h01: float = _height_grid[row1]
	var h11: float = _height_grid[row1 + 1]
	var hx0: float = h00 + (h10 - h00) * fx
	var hx1: float = h01 + (h11 - h01) * fx
	return hx0 + (hx1 - hx0) * fz


func get_height(x: float, z: float) -> float:
	var baked_h: float = get_baked_height(x, z)
	if siege_layout != null:
		return siege_layout.get_walkable_height_at(x, z, baked_h)
	return baked_h


func river_center_z(x: float) -> float:
	## Winding centerline Z coordinate of the optional fordable valley river.
	return _river_z_offset + 5.2 * sin(x * 0.042 + _phase_a) + 2.0 * cos(x * 0.092 + _phase_b)


func get_water_level() -> float:
	return WATER_LEVEL


func is_in_water(x: float, z: float) -> bool:
	if params == null or not params.has_river:
		return false
	if siege_layout != null and z < -1.0:
		return false
	return get_height(x, z) < (WATER_LEVEL - 0.04)


func _eval_height_exact(x: float, z: float) -> float:
	var rug: float = clampf(params.ruggedness, 0.0, 1.0) if params != null else 0.65
	var biome: String = params.biome if params != null else "temperate"
	var rug_scale: float = 0.35 + rug * 1.15
	if biome == "highland":
		rug_scale *= 1.12
	elif biome == "steppe":
		rug_scale *= 0.65
	elif biome == "snow":
		rug_scale *= 1.05

	# 1. Tactical Northern Ridge (commanding high-ground crossbow crest: ~12-13m at rug=0.65, ~16m at rug=1.0)
	var h_north: float = _gaussian_ridge(x, z, _north_ridge_center, 27.0, 14.5, 9.6)
	# Secondary eastern shoulder of northern ridge (smooth-blended to avoid double-stacking peak)
	var h_north_east: float = _gaussian_ridge(
		x, z,
		Vector2(_north_ridge_center.x + 30.0, _north_ridge_center.y - 2.0),
		18.0, 13.5, 7.0
	)
	var h_north_combined: float = maxf(h_north, h_north_east) + minf(h_north, h_north_east) * 0.25
	# Sharpened ridge spine crest
	var north_crest: float = pow(clampf(h_north / 9.6, 0.0, 1.0), 1.85) * 0.9

	# 2. Tactical Southern-East Hill (high-ground option for attacker)
	var h_south: float = _gaussian_ridge(x, z, _south_ridge_center, 23.0, 15.5, 7.6)
	var south_crest: float = pow(clampf(h_south / 7.6, 0.0, 1.0), 1.9) * 0.65

	# 3. Flanking knolls framing the valley
	var h_west: float = _gaussian_ridge(x, z, _west_knoll_center, 16.5, 20.0, 6.4)
	var h_east: float = _gaussian_ridge(x, z, _east_knoll_center, 16.0, 17.5, 5.8)

	var h_hills: float = (h_north_combined + north_crest + h_south + south_crest + h_west + h_east) * rug_scale

	# Subtle monotonic terraced rocky strata on steeper elevated slopes
	var terrace_strength: float = 0.14 + rug * 0.18 + (0.08 if biome == "highland" else 0.0)
	if h_hills > 2.2:
		var step_h: float = 3.5
		var phase: float = (h_hills - 2.2) / step_h
		var terrace_wave: float = sin(phase * TAU) * (step_h / TAU)
		h_hills -= terrace_wave * terrace_strength

	# 4. Central valley depression running roughly east-west around z = 0
	var valley_z: float = z - 4.0 * sin(x * 0.045 + _phase_a)
	var h_valley: float = -1.7 * clampf(0.75 + rug * 0.35, 0.75, 1.15) * exp(-(valley_z * valley_z) / (2.0 * 13.5 * 13.5))

	# 5. Rolling medieval pasture undulations
	var undul_scale: float = 0.65 + rug * 0.55
	var undul_1: float = 0.72 * undul_scale * sin(x * 0.055 + _phase_a) * cos(z * 0.05 + _phase_b)
	var undul_2: float = 0.42 * undul_scale * sin((x * 0.09 - z * 0.08) + _phase_c)
	var undul_3: float = 0.22 * undul_scale * cos(x * 0.17 + z * 0.15 + _phase_a * 1.7)

	# 6. Natural basin rim rise near extreme battlefield outskirts
	var edge_dist: float = maxf(absf(x), absf(z))
	var edge_rise: float = 0.0
	if edge_dist > 58.0:
		var t: float = clampf((edge_dist - 58.0) / 17.0, 0.0, 1.0)
		edge_rise = t * t * (2.6 + rug * 2.2)

	var h: float = h_hills + h_valley + undul_1 + undul_2 + undul_3 + edge_rise

	# 7. Optional Fordable Valley River carving (~8m wide shallow riverbed at WATER_LEVEL = -1.6m)
	if params != null and params.has_river:
		var r_z: float = river_center_z(x)
		var dist_river: float = absf(z - r_z)
		if dist_river < 8.5:
			var bank_t: float = clampf((dist_river - 2.4) / 4.6, 0.0, 1.0)
			bank_t = bank_t * bank_t * (3.0 - 2.0 * bank_t)
			var bed_y: float = WATER_LEVEL - 0.72 + 0.10 * sin(x * 0.18 + _phase_c)
			h = lerpf(bed_y, h, bank_t)

	# 8. Siege fortress plateau, elevated battlements, gate causeway, and assault ramps
	if siege_layout != null:
		h = siege_layout.get_height_override(x, z, h)

	return h


func get_normal(x: float, z: float) -> Vector3:
	const EPS: float = 0.45
	var h_l: float = get_height(x - EPS, z)
	var h_r: float = get_height(x + EPS, z)
	var h_d: float = get_height(x, z - EPS)
	var h_u: float = get_height(x, z + EPS)
	var dx: float = (h_r - h_l) / (2.0 * EPS)
	var dz: float = (h_u - h_d) / (2.0 * EPS)
	return Vector3(-dx, 1.0, -dz).normalized()


func get_slope(x: float, z: float) -> float:
	## Returns terrain inclination angle in radians [0, PI/2].
	var n: Vector3 = get_normal(x, z)
	return acos(clampf(n.y, -1.0, 1.0))


func get_directional_slope(x: float, z: float, move_dir_2d: Vector2) -> float:
	## Positive when moving uphill, negative when moving downhill.
	if move_dir_2d.length_squared() < 0.0001:
		return 0.0
	var dir: Vector2 = move_dir_2d.normalized()
	const STEP: float = 0.6
	var h0: float = get_height(x, z)
	var h1: float = get_height(x + dir.x * STEP, z + dir.y * STEP)
	return (h1 - h0) / STEP


func clamp_position(pos: Vector2, margin: float = 3.5) -> Vector2:
	var limit: float = HALF_SIZE - margin
	return Vector2(clampf(pos.x, -limit, limit), clampf(pos.y, -limit, limit))


func is_outside_bounds(pos: Vector2, margin: float = 1.0) -> bool:
	var limit: float = HALF_SIZE - margin
	return absf(pos.x) >= limit or absf(pos.y) >= limit


func find_high_ground_near(origin: Vector2, search_radius: float, z_min: float = -65.0, z_max: float = 65.0) -> Vector2:
	## Samples concentric rings to find the highest tactical crest near origin.
	var best_pos: Vector2 = clamp_position(origin, 6.0)
	var best_h: float = get_height(best_pos.x, best_pos.y)
	var rings: int = 4
	var samples_per_ring: int = 12
	for r_idx in range(1, rings + 1):
		var rad: float = search_radius * (float(r_idx) / float(rings))
		for s_idx in range(samples_per_ring):
			var ang: float = TAU * float(s_idx) / float(samples_per_ring)
			var cand: Vector2 = origin + Vector2(cos(ang), sin(ang)) * rad
			cand = clamp_position(cand, 8.0)
			if cand.y < z_min or cand.y > z_max:
				continue
			if is_in_water(cand.x, cand.y):
				continue
			var h: float = get_height(cand.x, cand.y)
			if h > best_h:
				best_h = h
				best_pos = cand
	return best_pos


func _gaussian_ridge(x: float, z: float, center: Vector2, sigma_x: float, sigma_z: float, amp: float) -> float:
	var dx: float = x - center.x
	var dz: float = z - center.y
	var e: float = -0.5 * ((dx * dx) / (sigma_x * sigma_x) + (dz * dz) / (sigma_z * sigma_z))
	return amp * exp(e)
