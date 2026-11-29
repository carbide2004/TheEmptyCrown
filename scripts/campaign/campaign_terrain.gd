class_name CampaignTerrain
extends RefCounted
## Pure headless-safe 6-kingdom continental heightfield, biome map, river/forest lookup,
## and tactical BattleSceneParams generator for Calardia's overworld sandbox map.
## Zero dependencies on Godot visual/Node3D/UI classes.

var half_x: float = 135.0
var half_z: float = 100.0
var continent_rx: float = 116.0
var continent_rz: float = 82.0
var sea_level: float = 0.0

var _settlement_pads: Array[Vector2] = []


func configure(bounds_dict: Dictionary, settlement_positions: Array[Vector2]) -> void:
	half_x = float(bounds_dict.get("half_x", 135.0))
	half_z = float(bounds_dict.get("half_z", 100.0))
	continent_rx = float(bounds_dict.get("continent_rx", 116.0))
	continent_rz = float(bounds_dict.get("continent_rz", 82.0))
	sea_level = float(bounds_dict.get("sea_level", 0.0))
	_settlement_pads = settlement_positions.duplicate()


func get_height(x: float, z: float) -> float:
	## Deterministic sculpted continental relief:
	## sea (< 0), beaches & fertile plains (1.2..3.6), hills & plateaus (3.6..7.5), mountain peaks (8..13.5).
	var coast_val: float = _sample_coast_mask(x, z)
	if coast_val <= 0.0:
		# Ocean floor dropping gently away from coast
		var depth_t: float = clampf(-coast_val * 2.2, 0.0, 1.0)
		return lerpf(-0.35, -4.2, depth_t)

	var land_t: float = clampf(coast_val, 0.0, 1.0)
	var base_h: float = lerpf(0.25, 2.25, smoothstep(0.0, 0.22, land_t))

	# Broad gentle macro undulation
	var rolling: float = (
		sin(x * 0.045 + 0.4) * cos(z * 0.052 - 0.3) * 1.15
		+ sin((x + z) * 0.031) * 0.75
		+ cos((x * 0.08 - z * 0.07) + 1.2) * 0.45
	)

	# Regional mountain ranges (sculpted ridges between & around kingdoms, clear of settlements)
	var mountains: float = 0.0
	# 1. Greystone SW spine
	mountains += _ridge_bump(x, z, -66.0, 38.0, 22.0, 16.0, 4.4)
	mountains += _ridge_bump(x, z, -52.0, 58.0, 20.0, 14.0, 3.8)
	# 2. Central-North Alpine Divide (between Valgard & Frostmarch)
	mountains += _ridge_bump(x, z, -4.0, -52.0, 16.0, 22.0, 7.6)
	# 3. Frostmarch NE high peaks
	mountains += _ridge_bump(x, z, 64.0, -38.0, 20.0, 18.0, 5.4)
	# 4. East-Central Steppe/Aurelia mountain wall with passes
	mountains += _ridge_bump(x, z, 14.0, 14.0, 12.0, 16.0, 5.6)
	# 5. Greystone / Solari Southern Divide
	mountains += _ridge_bump(x, z, -10.0, 52.0, 15.0, 18.0, 6.2)
	# 6. Solari desert canyons & mesas
	mountains += _ridge_bump(x, z, 62.0, 34.0, 18.0, 12.0, 3.2)

	# Add subtle craggy ridge detail on mountain slopes
	if mountains > 0.35:
		var crag: float = absf(sin(x * 0.19 + z * 0.13) * cos(x * 0.14 - z * 0.21))
		mountains += crag * mountains * 0.38

	# Carve shallow river valleys
	var river_d: float = get_river_distance(x, z)
	var river_carve: float = 0.0
	if river_d < 7.5:
		river_carve = (1.0 - smoothstep(1.2, 7.5, river_d)) * 1.15

	var h: float = base_h + (rolling * 0.55 + 0.65) * smoothstep(0.05, 0.35, land_t) + mountains * smoothstep(0.08, 0.30, land_t) - river_carve

	# Flatten gentle habitable pads around every settlement so towns/castles/villages always sit cleanly
	for pad in _settlement_pads:
		var d: float = Vector2(x, z).distance_to(pad)
		if d < 10.5:
			var pad_t: float = 1.0 - smoothstep(3.5, 10.5, d)
			var target_pad_h: float = clampf(h, 1.85, 5.2)
			h = lerpf(h, target_pad_h, pad_t * 0.85)

	return maxf(0.15, h) if land_t > 0.02 else h


func get_normal(x: float, z: float) -> Vector3:
	const EPS: float = 1.2
	var hx0: float = get_height(x - EPS, z)
	var hx1: float = get_height(x + EPS, z)
	var hz0: float = get_height(x, z - EPS)
	var hz1: float = get_height(x, z + EPS)
	return Vector3(hx0 - hx1, 2.0 * EPS, hz0 - hz1).normalized()


func get_slope(x: float, z: float) -> float:
	var n: Vector3 = get_normal(x, z)
	return clampf(1.0 - n.y, 0.0, 1.0)


func is_in_sea(x: float, z: float) -> bool:
	return _sample_coast_mask(x, z) <= 0.02


func is_passable(x: float, z: float) -> bool:
	if absf(x) > half_x - 6.0 or absf(z) > half_z - 6.0:
		return false
	if is_in_sea(x, z):
		return false
	var h: float = get_height(x, z)
	# Only sheer alpine peaks (> 10.8) block marching; normal passes stay open
	return h <= 10.8


func clamp_to_passable(pos: Vector2) -> Vector2:
	var clamped: Vector2 = Vector2(
		clampf(pos.x, -half_x + 8.0, half_x - 8.0),
		clampf(pos.y, -half_z + 8.0, half_z - 8.0)
	)
	if is_passable(clamped.x, clamped.y):
		return clamped
	# Pull inward toward continental heartland until passable
	var best: Vector2 = clamped
	for step_i in range(1, 24):
		var t: float = float(step_i) / 24.0
		var cand: Vector2 = clamped.lerp(Vector2(-10.0, 4.0), t)
		if is_passable(cand.x, cand.y):
			return cand
	return best


func get_river_distance(x: float, z: float) -> float:
	## Two scenic continental rivers:
	## 1) Aurelian Silver River flowing N->S through central-west heartland
	## 2) Steppe Oasis River winding near Ashland/Solari border
	var best: float = 999.0
	if z >= -44.0 and z <= 64.0:
		var r1_x: float = -8.0 + sin(z * 0.075) * 9.5 + cos(z * 0.032) * 4.0
		best = minf(best, absf(x - r1_x))
	if x >= 24.0 and x <= 86.0:
		var r2_z: float = 24.0 + sin(x * 0.09) * 6.5
		best = minf(best, absf(z - r2_z))
	return best


func get_forest_density(x: float, z: float) -> float:
	if is_in_sea(x, z):
		return 0.0
	var biome: String = get_biome(x, z)
	if biome == "desert":
		return 0.04
	if biome == "steppe":
		return 0.14
	var h: float = get_height(x, z)
	if h > 7.8:
		return 0.08
	var n: float = (
		sin(x * 0.09 + 0.8) * cos(z * 0.085 - 0.5) * 0.5
		+ sin((x * 0.05 - z * 0.06) + 2.1) * 0.5
	)
	var base: float = clampf(0.45 + n * 0.45, 0.05, 0.92)
	if biome == "snow" or biome == "highland":
		return clampf(base * 0.88, 0.08, 0.85)
	return base


func get_biome(x: float, z: float) -> String:
	## Maps continental coordinates cleanly to the 5 tactical battle biomes across the 6 kingdoms:
	## NW Valgard -> highland/snow edge, NE Frostmarch -> snow, Center-W Aurelia -> temperate,
	## SW Greystone -> highland, Center-E Ashland -> steppe, SE Solari -> desert.
	var warp_x: float = x + sin(z * 0.06) * 7.0
	var warp_z: float = z + cos(x * 0.05) * 6.0

	if warp_x >= 4.0 and warp_z <= -16.0:
		return "snow"
	if warp_x >= 4.0 and warp_z >= 27.0:
		return "desert"
	if warp_x >= 16.0 and warp_z > -16.0 and warp_z < 27.0:
		return "steppe"
	if warp_x < 4.0 and warp_z >= 22.0:
		return "highland"
	if warp_x < -12.0 and warp_z <= -22.0:
		# Valgard: rugged pine-clad coastal highlands with snowy northern crest
		return "snow" if warp_z <= -60.0 else "highland"
	return "temperate"


func get_biome_weights(x: float, z: float) -> Dictionary:
	## Smooth multi-biome blend weights used for painting the 3D tabletop continent mesh.
	var w_temp: float = _region_weight(x, z, -28.0, 2.0, 44.0, 32.0)
	var w_high_sw: float = _region_weight(x, z, -56.0, 46.0, 42.0, 30.0)
	var w_valgard: float = _region_weight(x, z, -60.0, -46.0, 40.0, 28.0)
	var w_snow: float = _region_weight(x, z, 48.0, -44.0, 48.0, 32.0)
	var w_steppe: float = _region_weight(x, z, 56.0, 6.0, 44.0, 28.0)
	var w_desert: float = _region_weight(x, z, 46.0, 48.0, 46.0, 28.0)

	var total: float = w_temp + w_high_sw + w_valgard + w_snow + w_steppe + w_desert
	if total <= 0.0001:
		return {"temperate": 1.0, "highland": 0.0, "valgard": 0.0, "snow": 0.0, "steppe": 0.0, "desert": 0.0}
	return {
		"temperate": w_temp / total,
		"highland": w_high_sw / total,
		"valgard": w_valgard / total,
		"snow": w_snow / total,
		"steppe": w_steppe / total,
		"desert": w_desert / total,
	}


func get_region_faction(x: float, z: float) -> String:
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


func get_terrain_features(x: float, z: float) -> Dictionary:
	var h: float = get_height(x, z)
	var slope: float = get_slope(x, z)
	var biome: String = get_biome(x, z)
	var forest: float = get_forest_density(x, z)
	var river_d: float = get_river_distance(x, z)
	var near_river: bool = river_d <= 6.2
	var ruggedness: float = clampf(0.25 + (h - 2.0) * 0.09 + slope * 1.8, 0.15, 0.95)
	if biome == "steppe" or biome == "desert":
		ruggedness = clampf(ruggedness * 0.72, 0.12, 0.75)
	elif biome == "highland":
		ruggedness = clampf(ruggedness + 0.18, 0.35, 0.95)

	var move_mult: float = 1.0
	if h > 6.5:
		move_mult *= 0.72
	elif h > 4.6:
		move_mult *= 0.86
	if forest > 0.62:
		move_mult *= 0.88
	if biome == "snow":
		move_mult *= 0.88
	elif biome == "desert":
		move_mult *= 0.92

	return {
		"biome": biome,
		"height": h,
		"slope": slope,
		"ruggedness": ruggedness,
		"forest_density": forest,
		"has_river": near_river,
		"is_water": is_in_sea(x, z),
		"is_mountain": h > 7.0,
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


func _sample_coast_mask(x: float, z: float) -> float:
	# Organic continental outline with fjord indentations & southern gulf
	var angle: float = atan2(z, x)
	var wobble: float = (
		sin(angle * 3.0 + 0.5) * 0.065
		+ cos(angle * 5.0 - 0.8) * 0.04
		+ sin(angle * 7.0 + 1.4) * 0.025
	)
	var nx: float = x / (continent_rx * (1.0 + wobble))
	var nz: float = z / (continent_rz * (1.0 - wobble * 0.7))
	var dist_sq: float = nx * nx + nz * nz

	# Carve a scenic northern bay between Valgard and Frostmarch
	var north_bay: float = exp(-pow((x + 6.0) / 18.0, 2.0) - pow((z + 82.0) / 14.0, 2.0)) * 0.28
	# Carve a gentle southern gulf between Greystone and Solari
	var south_gulf: float = exp(-pow((x + 4.0) / 20.0, 2.0) - pow((z - 82.0) / 14.0, 2.0)) * 0.25

	return 1.0 - (dist_sq + north_bay + south_gulf)


func _ridge_bump(x: float, z: float, cx: float, cz: float, rx: float, rz: float, amp: float) -> float:
	var dx: float = (x - cx) / rx
	var dz: float = (z - cz) / rz
	var d2: float = dx * dx + dz * dz
	if d2 > 6.0:
		return 0.0
	return amp * exp(-d2)


func _region_weight(x: float, z: float, cx: float, cz: float, rx: float, rz: float) -> float:
	var dx: float = (x - cx) / rx
	var dz: float = (z - cz) / rz
	return exp(-1.25 * (dx * dx + dz * dz))
