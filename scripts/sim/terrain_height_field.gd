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

const ARCHETYPE_OPEN_PLAINS: String = "open_plains"
const ARCHETYPE_CENTRAL_HILL: String = "central_hill"
const ARCHETYPE_FLANK_RIDGES: String = "flank_ridges"
const ARCHETYPE_SINGLE_SLOPE: String = "single_slope"
const ARCHETYPE_TWIN_RIDGES: String = "twin_ridges"
const ARCHETYPE_TUTORIAL_RIDGE: String = "tutorial_ridge"

var terrain_seed: int = 104729
var params: BattleSceneParams = null
var siege_layout: SiegeLayout = null
var village_layout: VillageLayout = null
## Selected tactical battlefield topology archetype for this seed.
var archetype: String = ARCHETYPE_CENTRAL_HILL

# Deterministic seeded phase offsets & procedural hill descriptors
var _phase_a: float = 0.0
var _phase_b: float = 0.0
var _phase_c: float = 0.0
var _river_z_offset: float = 0.0
## Each hill: {"center": Vector2, "sx": float, "sz": float, "amp": float, "crest": float}
var _hills: Array[Dictionary] = []
var _valley_amp: float = 0.0
var _north_ridge_center: Vector2 = Vector2(-12.0, -34.0)
var _south_ridge_center: Vector2 = Vector2(24.0, 30.0)
var _west_knoll_center: Vector2 = Vector2(-42.0, 4.0)
var _east_knoll_center: Vector2 = Vector2(44.0, -14.0)
var _ridge_shoulder_offset: Vector2 = Vector2(30.0, -2.0)
## Field battles only: when true asymmetric hill layouts are point-reflected through the map centre,
## so neither deployment side gets the high ground systematically.
var sides_flipped: bool = false
var _height_grid: PackedFloat32Array = PackedFloat32Array()
## Cached biome/feature fast flags for hot simulation loops (updated in init_seed / forest mutations).
var has_river_flag: bool = false
var has_forest_flag: bool = false
var is_snow_biome: bool = false
var is_desert_biome: bool = false
## Deterministic tactical forest copses (pure simulation source of truth, rendered 1:1 by TerrainMeshView).
## Each entry: {"center": Vector2, "radius": float, "density": float}
var forest_zones: Array[Dictionary] = []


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
		siege_layout = SiegeLayout.for_params(params)
	else:
		siege_layout = null
	village_layout = VillageLayout.for_params(params) if params.is_village() else null

	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value
	_phase_a = rng.randf_range(0.0, TAU)
	_phase_b = rng.randf_range(0.0, TAU)
	_phase_c = rng.randf_range(0.0, TAU)
	_river_z_offset = rng.randf_range(-2.5, 2.5) if siege_layout == null else rng.randf_range(8.5, 11.5)

	sides_flipped = false
	if siege_layout == null:
		var side_rng: RandomNumberGenerator = RandomNumberGenerator.new()
		side_rng.seed = seed_value * 53 + 11
		sides_flipped = side_rng.randf() < 0.5

	_hills.clear()
	_valley_amp = 0.0
	var rug: float = clampf(params.ruggedness, 0.0, 1.0) if params != null else 0.65
	var biome: String = params.biome if params != null else "temperate"
	var has_riv: bool = params != null and params.has_river
	has_river_flag = has_riv
	is_snow_biome = (biome == "snow")
	is_desert_biome = (biome == "desert")
	archetype = _pick_archetype(seed_value, rug, biome, has_riv)
	_build_archetype_hills(rng, archetype)

	if sides_flipped and archetype != ARCHETYPE_TUTORIAL_RIDGE:
		for h in _hills:
			h["center"] = -(h["center"] as Vector2)
	if archetype == ARCHETYPE_TUTORIAL_RIDGE and sides_flipped:
		_north_ridge_center = -_north_ridge_center
		_south_ridge_center = -_south_ridge_center
		_west_knoll_center = -_west_knoll_center
		_east_knoll_center = -_east_knoll_center
		_ridge_shoulder_offset = -_ridge_shoulder_offset

	_bake_height_grid()
	_generate_forest_zones()
	if village_layout != null and not village_layout.woods.is_empty():
		for center: Vector2 in village_layout.woods:
			add_forest_zone(center, village_layout.wood_radius, village_layout.wood_density)


func get_archetype_label_zh() -> String:
	match archetype:
		ARCHETYPE_OPEN_PLAINS:
			return "开阔缓原"
		ARCHETYPE_CENTRAL_HILL:
			return "中央争山"
		ARCHETYPE_FLANK_RIDGES:
			return "两翼高地"
		ARCHETYPE_SINGLE_SLOPE:
			return "单坡对阵"
		ARCHETYPE_TWIN_RIDGES, ARCHETYPE_TUTORIAL_RIDGE:
			return "双岭夹谷"
		_:
			return "野战丘陵"


func _pick_archetype(seed_value: int, rug: float, biome: String, has_riv: bool) -> String:
	if siege_layout != null:
		return ARCHETYPE_TUTORIAL_RIDGE
	# Preserve exact staged tutorial battle ridge at [2.0, 31.0] (data/tutorial_battle.json)
	if seed_value == 202601:
		return ARCHETYPE_TUTORIAL_RIDGE

	var arng: RandomNumberGenerator = RandomNumberGenerator.new()
	arng.seed = seed_value * 7919 + 137
	var r: float = arng.randf()

	# Low-ruggedness plains / steppes / deserts strongly favor open flat ground & gentle flank rises
	if rug < 0.32 or ((biome == "steppe" or biome == "desert") and rug < 0.48):
		if r < 0.56:
			return ARCHETYPE_OPEN_PLAINS
		if r < 0.78:
			return ARCHETYPE_FLANK_RIDGES
		if (not has_riv) and r < 0.92:
			return ARCHETYPE_CENTRAL_HILL
		return ARCHETYPE_SINGLE_SLOPE

	# Medium-ruggedness (0.32..0.52): balanced mix including open plains, central hill, flank ridges, single slope
	if rug < 0.52:
		if r < 0.28:
			return ARCHETYPE_OPEN_PLAINS
		if (not has_riv) and r < 0.56:
			return ARCHETYPE_CENTRAL_HILL
		if r < 0.78:
			return ARCHETYPE_FLANK_RIDGES
		if r < 0.92:
			return ARCHETYPE_SINGLE_SLOPE
		return ARCHETYPE_TWIN_RIDGES

	# Hilly / Highland terrain (rug >= 0.52): commanding tactical hills, rarely placing BOTH spawns on summits
	if (not has_riv) and r < 0.34:
		return ARCHETYPE_CENTRAL_HILL
	if r < 0.66:
		return ARCHETYPE_FLANK_RIDGES
	if r < 0.86:
		return ARCHETYPE_SINGLE_SLOPE
	return ARCHETYPE_TWIN_RIDGES


func _build_archetype_hills(rng: RandomNumberGenerator, arch: String) -> void:
	if arch == ARCHETYPE_TUTORIAL_RIDGE:
		# Exact legacy geometry for siege exterior & tutorial seed 202601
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
		_ridge_shoulder_offset = Vector2(30.0, -2.0)
		_valley_amp = -1.7
		return

	var x_sign: float = -1.0 if rng.randf() < 0.5 else 1.0
	match arch:
		ARCHETYPE_OPEN_PLAINS:
			# Broad, gentle medieval pasture swells (never spawns armies atop a steep hill)
			_hills.append({
				"center": Vector2(x_sign * rng.randf_range(28.0, 50.0), rng.randf_range(-18.0, 18.0)),
				"sx": rng.randf_range(24.0, 32.0),
				"sz": rng.randf_range(20.0, 28.0),
				"amp": rng.randf_range(3.2, 4.4),
				"crest": 0.15,
			})
			_hills.append({
				"center": Vector2(-x_sign * rng.randf_range(30.0, 52.0), rng.randf_range(-34.0, 34.0)),
				"sx": rng.randf_range(22.0, 30.0),
				"sz": rng.randf_range(18.0, 26.0),
				"amp": rng.randf_range(2.4, 3.6),
				"crest": 0.1,
			})
			_valley_amp = 0.0

		ARCHETYPE_CENTRAL_HILL:
			# Iconic Total War King-of-the-Hill: both armies spawn on flat low ground (z=+-30)
			# and contest a commanding central crest near the midfield
			var cx: float = x_sign * rng.randf_range(4.0, 18.0)
			var cz: float = rng.randf_range(-7.0, 7.0)
			_hills.append({
				"center": Vector2(cx, cz),
				"sx": rng.randf_range(21.0, 27.0),
				"sz": rng.randf_range(12.5, 15.5),
				"amp": rng.randf_range(10.0, 11.2),
				"crest": 1.05,
			})
			# Secondary lower spur offset to the far wing so the hill has an organic silhouette
			_hills.append({
				"center": Vector2(-x_sign * rng.randf_range(40.0, 52.0), rng.randf_range(-14.0, 14.0)),
				"sx": rng.randf_range(16.0, 21.0),
				"sz": rng.randf_range(16.0, 22.0),
				"amp": rng.randf_range(4.6, 6.2),
				"crest": 0.35,
			})
			_valley_amp = 0.0

		ARCHETYPE_FLANK_RIDGES:
			# Flat central clash corridor; commanding ridges rise on the east/west wings
			_hills.append({
				"center": Vector2(x_sign * rng.randf_range(40.0, 50.0), rng.randf_range(-14.0, 14.0)),
				"sx": rng.randf_range(17.5, 21.5),
				"sz": rng.randf_range(23.0, 30.0),
				"amp": rng.randf_range(9.8, 11.0),
				"crest": 0.95,
			})
			_hills.append({
				"center": Vector2(-x_sign * rng.randf_range(42.0, 52.0), rng.randf_range(-20.0, 20.0)),
				"sx": rng.randf_range(16.0, 20.0),
				"sz": rng.randf_range(19.0, 26.0),
				"amp": rng.randf_range(6.8, 8.2),
				"crest": 0.55,
			})
			_valley_amp = -0.55

		ARCHETYPE_SINGLE_SLOPE:
			# True asymmetric hill battle: ONE side has a commanding rear-flank ridge (50/50 flipped),
			# while the opposite deployment zone sits on open flat ground
			var main_x: float = x_sign * rng.randf_range(10.0, 26.0)
			var main_z: float = rng.randf_range(-44.0, -34.0)
			_hills.append({
				"center": Vector2(main_x, main_z),
				"sx": rng.randf_range(24.0, 30.0),
				"sz": rng.randf_range(14.5, 17.5),
				"amp": rng.randf_range(10.0, 11.2),
				"crest": 0.95,
			})
			# Gentle forward shoulder + minor opposite flank knoll (kept away from opposite spawn center)
			_hills.append({
				"center": Vector2(-x_sign * rng.randf_range(38.0, 50.0), rng.randf_range(-8.0, 16.0)),
				"sx": rng.randf_range(15.0, 19.0),
				"sz": rng.randf_range(15.0, 20.0),
				"amp": rng.randf_range(4.4, 5.8),
				"crest": 0.30,
			})
			_valley_amp = -0.75

		_: # ARCHETYPE_TWIN_RIDGES (classic opposing ridges, offset toward rear-flanks so armies aren't glued to summits)
			_hills.append({
				"center": Vector2(x_sign * rng.randf_range(14.0, 28.0), rng.randf_range(-45.0, -37.0)),
				"sx": rng.randf_range(24.0, 29.0),
				"sz": rng.randf_range(14.0, 16.5),
				"amp": rng.randf_range(9.8, 11.0),
				"crest": 0.95,
			})
			_hills.append({
				"center": Vector2(-x_sign * rng.randf_range(18.0, 32.0), rng.randf_range(35.0, 44.0)),
				"sx": rng.randf_range(22.0, 27.0),
				"sz": rng.randf_range(14.0, 16.5),
				"amp": rng.randf_range(7.8, 9.2),
				"crest": 0.70,
			})
			_hills.append({
				"center": Vector2(-x_sign * rng.randf_range(42.0, 52.0), rng.randf_range(-10.0, 10.0)),
				"sx": 16.5,
				"sz": 18.5,
				"amp": 5.4,
				"crest": 0.35,
			})
			_valley_amp = -1.35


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
	# GRID_RES == int(SIZE) == 150, so world meters map 1:1 to grid cells.
	var u: float = clampf(x + HALF_SIZE, 0.0, 149.9999)
	var v: float = clampf(z + HALF_SIZE, 0.0, 149.9999)
	var ix: int = int(u)
	var iz: int = int(v)
	var fx: float = u - float(ix)
	var fz: float = v - float(iz)
	var row0: int = iz * 151 + ix
	var row1: int = row0 + 151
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


func has_side_river() -> bool:
	return siege_layout != null and siege_layout.side_river_x != 0.0


func river_center_x(z: float) -> float:
	return siege_layout.side_river_x + 1.8 * sin(z * 0.075 + _phase_a)


func distance_to_river(x: float, z: float) -> float:
	return absf(x - river_center_x(z)) if has_side_river() else absf(z - river_center_z(x))


func get_water_level() -> float:
	return WATER_LEVEL


func is_in_water(x: float, z: float) -> bool:
	if params == null or not params.has_river:
		return false
	if siege_layout != null and not has_side_river() and z < siege_layout.approach_min_z - 3.0:
		return false
	return get_height(x, z) < (WATER_LEVEL - 0.04)


func get_snow_depth(x: float, z: float) -> float:
	## Returns snow cover depth in [0.0, 1.0]. 0.0 outside snow biome or in river water.
	if params == null or params.biome != "snow":
		return 0.0
	if is_in_water(x, z):
		return 0.0
	if siege_layout != null and siege_layout.is_on_rampart(Vector2(x, z)):
		return 0.35
	return clampf(0.82 + 0.14 * sin(x * 0.06 + _phase_a) * cos(z * 0.06 + _phase_b), 0.65, 1.0)


func is_in_snow(x: float, z: float) -> bool:
	return get_snow_depth(x, z) >= 0.50


func get_desert_heat(x: float, z: float) -> float:
	## Returns desert sand/heat intensity in [0.0, 1.0]. 0.0 outside desert biome or in oasis water.
	if params == null or params.biome != "desert":
		return 0.0
	if is_in_water(x, z):
		return 0.0
	if siege_layout != null and siege_layout.is_on_rampart(Vector2(x, z)):
		return 0.45
	return clampf(0.84 + 0.12 * sin(x * 0.05 + _phase_b) * cos(z * 0.05 + _phase_c), 0.70, 1.0)


func is_in_desert(x: float, z: float) -> bool:
	return get_desert_heat(x, z) >= 0.50


func get_forest_cover(x: float, z: float) -> float:
	## Returns canopy/woods cover intensity in [0.0, 1.0] at world XZ position.
	if forest_zones.is_empty():
		return 0.0
	if is_in_water(x, z):
		return 0.0
	if siege_layout != null:
		var p2: Vector2 = Vector2(x, z)
		if siege_layout.is_on_rampart(p2) or siege_layout.is_inside_courtyard(p2):
			return 0.0
	var p: Vector2 = Vector2(x, z)
	var best_cover: float = 0.0
	for zone in forest_zones:
		var c: Vector2 = zone["center"] as Vector2
		var r: float = float(zone["radius"])
		var d2: float = p.distance_squared_to(c)
		if d2 >= r * r:
			continue
		var dist: float = sqrt(d2)
		var dens: float = float(zone.get("density", 1.0))
		var cover: float = dens
		var core_r: float = r * 0.72
		if dist > core_r:
			var edge_t: float = clampf((dist - core_r) / maxf(0.01, r - core_r), 0.0, 1.0)
			cover = dens * lerpf(1.0, 0.35, edge_t)
		if cover > best_cover:
			best_cover = cover
	return clampf(best_cover, 0.0, 1.0)


func is_in_forest(x: float, z: float) -> bool:
	return get_forest_cover(x, z) >= 0.25


func add_forest_zone(center: Vector2, radius: float, density_val: float = 1.0) -> void:
	forest_zones.append({
		"center": center,
		"radius": maxf(1.5, radius),
		"density": clampf(density_val, 0.25, 1.0),
	})
	has_forest_flag = true


func clear_forest_zones() -> void:
	forest_zones.clear()
	has_forest_flag = false


func get_forest_zones() -> Array[Dictionary]:
	return forest_zones


func _generate_forest_zones() -> void:
	forest_zones.clear()
	has_forest_flag = false
	if params == null:
		return
	var density: float = clampf(params.forest_density, 0.0, 1.0)
	if density <= 0.01:
		return
	var biome: String = params.biome
	var biome_tree_mult: float = 1.0
	if biome == "steppe":
		biome_tree_mult = 0.36
	elif biome == "desert":
		biome_tree_mult = 0.18
	var is_siege: bool = (siege_layout != null)
	var target_copses: int = int(round((2.0 + density * 6.5) * biome_tree_mult))
	if is_siege:
		target_copses = mini(target_copses, 4)
	if target_copses <= 0:
		return

	var f_rng: RandomNumberGenerator = RandomNumberGenerator.new()
	f_rng.seed = terrain_seed * 41 + 29

	var max_attempts: int = target_copses * 8
	for _attempt in range(max_attempts):
		if forest_zones.size() >= target_copses:
			break
		var cx: float = f_rng.randf_range(-58.0, 58.0)
		var cz: float = f_rng.randf_range(-56.0, 56.0)
		if not is_siege and absf(cx) < 28.0 and absf(cz) < 24.0:
			cx = (35.0 + f_rng.randf_range(0.0, 21.0)) * (-1.0 if f_rng.randf() < 0.5 else 1.0)
		if _is_blocked_for_forest_zone(cx, cz, is_siege):
			continue
		var cand: Vector2 = Vector2(cx, cz)
		var too_close: bool = false
		for existing in forest_zones:
			var ec: Vector2 = existing["center"] as Vector2
			if cand.distance_squared_to(ec) < 100.0:
				too_close = true
				break
		if too_close:
			continue
		var rad: float = f_rng.randf_range(7.0, 10.2) * lerpf(0.86, 1.12, density)
		var zone_dens: float = clampf(0.55 + density * 0.45, 0.55, 1.0)
		forest_zones.append({
			"center": cand,
			"radius": rad,
			"density": zone_dens,
		})
	has_forest_flag = not forest_zones.is_empty()


func _is_blocked_for_forest_zone(x: float, z: float, is_siege: bool) -> bool:
	if village_layout != null and village_layout.street_bounds.grow(9.0).has_point(Vector2(x, z)):
		return true
	if params != null and params.has_river and distance_to_river(x, z) < 9.5:
		return true
	if is_siege:
		if siege_layout.is_in_prop_exclusion(x, z, 2.0):
			return true
	else:
		# Keep spawn rectangles and central clash corridor clear of dense forest copses
		# (symmetric for both deployment sides)
		if absf(x) < 43.0 and absf(z) > 13.0 and absf(z) < 48.0:
			return true
		if absf(x) < 26.0 and absf(z) <= 17.0:
			return true
	return false


func _eval_height_exact(x: float, z: float) -> float:
	var rug: float = clampf(params.ruggedness, 0.0, 1.0) if params != null else 0.65
	var biome: String = params.biome if params != null else "temperate"
	var is_legacy_layout: bool = (archetype == ARCHETYPE_TUTORIAL_RIDGE)
	var rug_scale: float = (0.35 + rug * 1.15) if is_legacy_layout else (0.14 + rug * 1.26)
	if biome == "highland":
		rug_scale *= 1.12
	elif biome == "steppe":
		rug_scale *= 0.65
	elif biome == "desert":
		rug_scale *= 0.82
	elif biome == "snow":
		rug_scale *= 1.05

	var h_hills: float = 0.0
	if is_legacy_layout:
		# Legacy ridge layout preserved for siege exteriors & staged tutorial (seed=202601)
		var h_north: float = _gaussian_ridge(x, z, _north_ridge_center, 27.0, 14.5, 9.6)
		var h_north_east: float = _gaussian_ridge(
			x, z,
			_north_ridge_center + _ridge_shoulder_offset,
			18.0, 13.5, 7.0
		)
		var h_north_combined: float = maxf(h_north, h_north_east) + minf(h_north, h_north_east) * 0.25
		var north_crest: float = pow(clampf(h_north / 9.6, 0.0, 1.0), 1.85) * 0.9
		var h_south: float = _gaussian_ridge(x, z, _south_ridge_center, 23.0, 15.5, 7.6)
		var south_crest: float = pow(clampf(h_south / 7.6, 0.0, 1.0), 1.9) * 0.65
		var h_west: float = _gaussian_ridge(x, z, _west_knoll_center, 16.5, 20.0, 6.4)
		var h_east: float = _gaussian_ridge(x, z, _east_knoll_center, 16.0, 17.5, 5.8)
		h_hills = (h_north_combined + north_crest + h_south + south_crest + h_west + h_east) * rug_scale
	else:
		# Multi-archetype procedural hills (smooth-blended to prevent unnatural peak double-stacking)
		var best_h: float = 0.0
		var sum_extra: float = 0.0
		for hill in _hills:
			var hc: Vector2 = hill["center"] as Vector2
			var amp: float = float(hill["amp"])
			var gh: float = _gaussian_ridge(x, z, hc, float(hill["sx"]), float(hill["sz"]), amp)
			var crest_amp: float = float(hill.get("crest", 0.0))
			if crest_amp > 0.01 and amp > 0.01:
				gh += pow(clampf(gh / amp, 0.0, 1.0), 1.85) * crest_amp
			if gh > best_h:
				sum_extra += best_h * 0.35
				best_h = gh
			else:
				sum_extra += gh * 0.35
		h_hills = (best_h + sum_extra) * rug_scale

	# Subtle monotonic terraced rocky strata on steeper elevated slopes
	var terrace_strength: float = 0.14 + rug * 0.18 + (0.08 if biome == "highland" else 0.0)
	if h_hills > 2.2:
		var step_h: float = 3.5
		var phase: float = (h_hills - 2.2) / step_h
		var terrace_wave: float = sin(phase * TAU) * (step_h / TAU)
		h_hills -= terrace_wave * terrace_strength

	# 4. Optional valley depression (only on valley/slope archetypes, zero on open plains / central hill!)
	var h_valley: float = 0.0
	if absf(_valley_amp) > 0.01:
		var valley_z: float = z - 4.0 * sin(x * 0.045 + _phase_a)
		h_valley = _valley_amp * clampf(0.75 + rug * 0.35, 0.75, 1.15) * exp(-(valley_z * valley_z) / (2.0 * 13.5 * 13.5))

	# 5. Rolling medieval pasture undulations (or wind-sculpted sand dunes in desert biome)
	var undul_scale: float = (0.65 + rug * 0.55) if is_legacy_layout else (0.42 + rug * 0.68)
	var undul_1: float = 0.72 * undul_scale * sin(x * 0.055 + _phase_a) * cos(z * 0.05 + _phase_b)
	var undul_2: float = 0.42 * undul_scale * sin((x * 0.09 - z * 0.08) + _phase_c)
	var undul_3: float = 0.22 * undul_scale * cos(x * 0.17 + z * 0.15 + _phase_a * 1.7)
	if biome == "desert":
		# Sweeping asymmetric wind-sculpted dune ridges across the sun-baked sands
		var dune_wave: float = sin(x * 0.068 + z * 0.028 + _phase_a)
		undul_1 = (0.95 * dune_wave + 0.26 * sin(dune_wave * 2.1)) * undul_scale
		undul_2 = 0.48 * undul_scale * cos(z * 0.075 - x * 0.022 + _phase_b)

	# 6. Natural basin rim rise near extreme battlefield outskirts
	var edge_dist: float = maxf(absf(x), absf(z))
	var edge_rise: float = 0.0
	if edge_dist > 58.0:
		var t: float = clampf((edge_dist - 58.0) / 17.0, 0.0, 1.0)
		edge_rise = t * t * (2.6 + rug * 2.2)

	var h: float = h_hills + h_valley + undul_1 + undul_2 + undul_3 + edge_rise

	# 7. Optional Fordable Valley River carving (~8m wide shallow riverbed at WATER_LEVEL = -1.6m)
	if params != null and params.has_river and not has_side_river():
		var dist_river: float = distance_to_river(x, z)
		if dist_river < 8.5:
			var bank_t: float = clampf((dist_river - 2.4) / 4.6, 0.0, 1.0)
			bank_t = bank_t * bank_t * (3.0 - 2.0 * bank_t)
			var bed_y: float = WATER_LEVEL - 0.72 + 0.10 * sin(x * 0.18 + _phase_c)
			h = lerpf(bed_y, h, bank_t)

	# 8. Siege fortress plateau, elevated battlements, gate causeway, and assault ramps
	if siege_layout != null:
		h = siege_layout.get_height_override(x, z, h)
		if has_side_river() and params.has_river:
			var bank: float = smoothstep(2.0, 7.8, distance_to_river(x, z))
			h = lerpf(WATER_LEVEL - 1.2, h, bank)

	if village_layout != null:
		var clear: Rect2 = village_layout.street_bounds.grow(7.0)
		var center: Vector2 = clear.get_center()
		var uv: Vector2 = (Vector2(x, z) - center) / (clear.size * 0.5)
		var flat: float = 1.0 - smoothstep(0.5, 1.25, maxf(absf(uv.x), absf(uv.y)))
		h = lerpf(h, 0.5, flat * 0.86)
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


func get_directional_slope_unit(x: float, z: float, unit_dir_2d: Vector2) -> float:
	## Fast variant when unit_dir_2d is already normalized (avoids redundant length_squared + normalized).
	const STEP: float = 0.6
	var h0: float = get_height(x, z)
	var h1: float = get_height(x + unit_dir_2d.x * STEP, z + unit_dir_2d.y * STEP)
	return (h1 - h0) * (1.0 / STEP)


func clamp_position(pos: Vector2, margin: float = 3.5) -> Vector2:
	var limit: float = HALF_SIZE - margin
	return Vector2(clampf(pos.x, -limit, limit), clampf(pos.y, -limit, limit))


func is_outside_bounds(pos: Vector2, margin: float = 1.0) -> bool:
	var limit: float = HALF_SIZE - margin
	return absf(pos.x) >= limit or absf(pos.y) >= limit


func find_high_ground_near(origin: Vector2, search_radius: float, z_min: float = -65.0, z_max: float = 65.0) -> Vector2:
	## Samples concentric rings to find the highest tactical crest near origin.
	var best_pos: Vector2 = clamp_position(origin, 6.0)
	best_pos.y = clampf(best_pos.y, z_min, z_max)
	var best_h: float = -INF if is_in_water(best_pos.x, best_pos.y) else get_height(best_pos.x, best_pos.y)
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
