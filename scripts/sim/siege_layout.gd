class_name SiegeLayout
extends RefCounted
## Pure simulation geometry, collision, path routing, gate state, and capture objective
## for Calardia's northern fortress Siege Battle mode.
## Zero dependencies on visual or UI nodes.

# Elevation profile
var siege_tier: int = 2 # 1 = timber fort, 2 = stone castle
var courtyard_y: float = 5.5
var wall_top_y: float = 10.6

# Front curtain wall & walkable battlements (centered at z = -18.0, 6m deep)
var wall_front_z: float = -15.0
var wall_back_z: float = -21.0
var wall_center_z: float = -18.0
var wall_half_width: float = 44.0

# Side and rear perimeter walls
var side_wall_inner_x: float = 42.0
var side_wall_outer_x: float = 46.0
var rear_wall_z: float = -48.0
var rear_wall_front_z: float = -46.0
var rear_wall_back_z: float = -50.0

# Main Gatehouse (x in [-5.0, 5.0], z in [-21.0, -15.0])
var gate_half_width: float = 5.0
var gate_passage_half_width: float = 4.4
var gate_walkable_half_width: float = 3.9
var gate_z: float = -15.5
var gate_pos: Vector2 = Vector2(0.0, -15.5)
var gate_hp: float = 1800.0
var gate_max_hp: float = 1800.0
var gate_breached: bool = false

# Two symmetric sloped siege ramps + inner courtyard stone stairs
var west_ramp_x_min: float = -24.5
var west_ramp_x_max: float = -16.5
var east_ramp_x_min: float = 16.5
var east_ramp_x_max: float = 24.5
var west_ramp_center_x: float = -20.5
var east_ramp_center_x: float = 20.5
var ramp_outer_z: float = -2.0
var ramp_inner_z: float = -28.0

# Courtyard Capture Objective
var flag_pos: Vector2 = Vector2(0.0, -34.0)
var capture_radius: float = 12.0
var capture_progress: float = 0.0 # 0.0 .. 1.0 (attacker captures at 1.0)
var capture_contested: bool = false
var capture_attacker_count: int = 0
var capture_defender_count: int = 0


func _init(p_siege_tier: int = 2) -> void:
	configure_tier(p_siege_tier)


func configure_tier(p_tier: int) -> void:
	siege_tier = clampi(p_tier, 1, 2)
	gate_max_hp = 1350.0 if siege_tier == 1 else 1800.0
	gate_hp = gate_max_hp
	gate_breached = false
	capture_progress = 0.0
	capture_contested = false
	capture_attacker_count = 0
	capture_defender_count = 0


func damage_gate(amount: float) -> bool:
	## Applies melee/ram damage to the oak-and-iron main gate.
	## Returns true ONLY on the hit that breaches the gate.
	if gate_breached or amount <= 0.0:
		return false
	gate_hp = maxf(0.0, gate_hp - amount)
	if gate_hp <= 0.0:
		gate_breached = true
		return true
	return false


func get_gate_hp_ratio() -> float:
	if gate_max_hp <= 0.0:
		return 0.0
	return clampf(gate_hp / gate_max_hp, 0.0, 1.0)


func is_on_rampart(pos: Vector2) -> bool:
	## True when on walkable front wall deck outside the gate gap.
	var ax: float = absf(pos.x)
	return ax >= gate_half_width and ax <= wall_half_width and pos.y >= wall_back_z and pos.y <= wall_front_z


func is_in_ramp_corridor(pos: Vector2) -> bool:
	## True on West/East outer assault ramps or inner courtyard stairs.
	if not _is_in_ramp_x(pos.x, 0.0):
		return false
	var on_outer: bool = pos.y >= wall_front_z and pos.y <= ramp_outer_z
	var on_inner: bool = pos.y >= ramp_inner_z and pos.y <= wall_back_z
	return on_outer or on_inner


func is_in_gate_passage(pos: Vector2) -> bool:
	## True in main gate corridor |x| <= 4.4, z in [-22.0, -14.0].
	return absf(pos.x) <= gate_passage_half_width and pos.y >= -22.0 and pos.y <= -14.0


func is_inside_courtyard(pos: Vector2) -> bool:
	## True inside the walled castle courtyard (north of front wall, inside side/rear walls).
	return absf(pos.x) < 41.5 and pos.y < wall_back_z and pos.y > -47.0


func resolve_movement(prev_pos: Vector2, next_pos: Vector2, mounted: bool) -> Vector2:
	## Enforces solid stone curtain walls, intact gate barrier, and elevated rampart/ramp parapets.
	## Infantry can walk freely up/down the 2 siege ramps, along ramparts, and through the breached gate.
	## Mounted cavalry stay off narrow ramps/ramparts and storm through the breached main gate.
	var p: Vector2 = next_pos

	if mounted:
		return _resolve_mounted_movement(prev_pos, p)

	# Determine which walkable elevation level the infantryman started on
	var prev_on_rampart: bool = is_on_rampart(prev_pos)
	var prev_on_outer_ramp: bool = _is_on_outer_ramp(prev_pos)
	var prev_on_inner_stair: bool = _is_on_inner_stair(prev_pos)
	var prev_in_gate: bool = is_in_gate_passage(prev_pos)
	var prev_in_courtyard: bool = is_inside_courtyard(prev_pos)

	# 1. Started on elevated Front Rampart (West or East wing)
	if prev_on_rampart:
		if prev_pos.x < 0.0:
			p.x = clampf(p.x, -43.2, -5.2)
			var in_west_exit: bool = p.x >= -23.9 and p.x <= -17.1
			if p.y > -15.2 and not in_west_exit:
				p.y = -15.2
			if p.y < -20.8 and not in_west_exit:
				p.y = -20.8
		else:
			p.x = clampf(p.x, 5.2, 43.2)
			var in_east_exit: bool = p.x >= 17.1 and p.x <= 23.9
			if p.y > -15.2 and not in_east_exit:
				p.y = -15.2
			if p.y < -20.8 and not in_east_exit:
				p.y = -20.8
		return p

	# 2. Started on West or East Outer Assault Ramp (z in [-15.0, -2.0])
	if prev_on_outer_ramp:
		# Funnel smoothly inside side parapets once climbing above apron (z < -4.8)
		if p.y < -4.8 and p.y > -15.2:
			if prev_pos.x < 0.0:
				p.x = clampf(p.x, -23.8, -17.2)
			else:
				p.x = clampf(p.x, 17.2, 23.8)
		# Once reaching rampart (z <= -15.0), keep inside rampart bounds
		if p.y <= -15.0:
			if prev_pos.x < 0.0:
				p.x = clampf(p.x, -43.2, -5.2)
			else:
				p.x = clampf(p.x, 5.2, 43.2)
		return p

	# 3. Started on West or East Inner Courtyard Stair (z in [-28.0, -21.0])
	if prev_on_inner_stair:
		if p.y > -26.0 and p.y < -20.8:
			if prev_pos.x < 0.0:
				p.x = clampf(p.x, -23.8, -17.2)
			else:
				p.x = clampf(p.x, 17.2, 23.8)
		if p.y >= -21.0:
			if prev_pos.x < 0.0:
				p.x = clampf(p.x, -43.2, -5.2)
			else:
				p.x = clampf(p.x, 5.2, 43.2)
		return p

	# 4. Started in Gate Passage
	if prev_in_gate:
		if p.y >= -21.2 and p.y <= -14.8:
			p.x = clampf(p.x, -gate_walkable_half_width, gate_walkable_half_width)
		if not gate_breached:
			if prev_pos.y >= gate_z:
				p.y = maxf(p.y, -14.7)
			else:
				p.y = minf(p.y, -16.3)
		return p

	# 5. Started inside Courtyard
	if prev_in_courtyard:
		# Keep inside West, East, and Rear curtain walls
		p.x = clampf(p.x, -41.4, 41.4)
		p.y = maxf(p.y, -45.8)

		# Prevent clipping sideways into elevated inner stair side walls (z in [-25.8, -21.0])
		if p.y > -25.8 and p.y < -21.0:
			p = _push_out_of_box(prev_pos, p, -24.5, -16.5, -25.8, -20.8)
			p = _push_out_of_box(prev_pos, p, 16.5, 24.5, -25.8, -20.8)

		# Moving south into front wall line (z > -21.2)
		if p.y > -21.2:
			if absf(p.x) <= gate_walkable_half_width:
				if not gate_breached:
					p.y = minf(p.y, -16.3)
				p.x = clampf(p.x, -gate_walkable_half_width, gate_walkable_half_width)
			elif _is_in_ramp_walkable_x(p.x) and prev_pos.y <= -25.0:
				# Entering inner stair from bottom apron is handled cleanly
				pass
			else:
				p.y = -21.2
		return p

	# 6. Started on Outer Battlefield (South, Flanks, or North outside castle)
	# Block against solid Side & Rear curtain walls and Front Wall outside gate/ramps
	p = _push_out_of_box(prev_pos, p, -46.2, -41.5, -50.2, -14.8)
	p = _push_out_of_box(prev_pos, p, 41.5, 46.2, -50.2, -14.8)
	p = _push_out_of_box(prev_pos, p, -46.2, 46.2, -50.2, -45.8)

	# Prevent walking sideways into the tall elevated flanks of the outer ramps (z in [-15.0, -5.0])
	if p.y < -5.0 and p.y > -15.2:
		p = _push_out_of_box(prev_pos, p, -24.5, -16.5, -15.2, -5.0)
		p = _push_out_of_box(prev_pos, p, 16.5, 24.5, -15.2, -5.0)

	# Block Front Curtain Wall (z in [-21.2, -14.8], |x| <= 46.2)
	if absf(p.x) <= 46.2 and p.y < -14.8 and p.y > -21.5:
		if absf(p.x) <= gate_walkable_half_width:
			if not gate_breached:
				p.y = maxf(p.y, -14.7)
			p.x = clampf(p.x, -gate_walkable_half_width, gate_walkable_half_width)
		else:
			p = _push_out_of_box(prev_pos, p, -46.2, 46.2, -21.5, -14.8)

	return p


func _resolve_mounted_movement(prev_pos: Vector2, p: Vector2) -> Vector2:
	# Mounted cavalry cannot climb siege ramps or stand on ramparts!
	# Block perimeter walls (West, East, Rear)
	p = _push_out_of_box(prev_pos, p, -46.2, -41.5, -50.2, -14.8)
	p = _push_out_of_box(prev_pos, p, 41.5, 46.2, -50.2, -14.8)
	p = _push_out_of_box(prev_pos, p, -46.2, 46.2, -50.2, -45.8)

	# Keep horses off outer ramps (z in [-15.2, -3.8]) and inner stairs (z in [-27.2, -20.8])
	p = _push_out_of_box(prev_pos, p, -24.6, -16.4, -15.2, -3.8)
	p = _push_out_of_box(prev_pos, p, 16.4, 24.6, -15.2, -3.8)
	p = _push_out_of_box(prev_pos, p, -24.6, -16.4, -27.2, -20.8)
	p = _push_out_of_box(prev_pos, p, 16.4, 24.6, -27.2, -20.8)

	# Front wall wings outside gate passage are always solid to mounted units
	p = _push_out_of_box(prev_pos, p, -46.2, -gate_walkable_half_width, -21.4, -14.8)
	p = _push_out_of_box(prev_pos, p, gate_walkable_half_width, 46.2, -21.4, -14.8)

	# Gate passage: solid when intact, freely passable when breached
	if absf(p.x) <= gate_passage_half_width and p.y >= -21.5 and p.y <= -14.5:
		p.x = clampf(p.x, -gate_walkable_half_width, gate_walkable_half_width)
		if not gate_breached:
			if prev_pos.y >= gate_z:
				p.y = maxf(p.y, -14.6)
			else:
				p.y = minf(p.y, -16.4)

	# If started inside courtyard, keep strictly inside perimeter
	if is_inside_courtyard(prev_pos):
		p.x = clampf(p.x, -41.2, 41.2)
		p.y = maxf(p.y, -45.6)

	return p


func get_assault_waypoint(from_pos: Vector2, target_pos: Vector2, mounted: bool) -> Vector2:
	## Smooth multi-stage waypoint routing across castle walls, siege ramps, inner stairs, and main gate.
	# Case 1: Unit is south of the wall trying to reach the wall or courtyard
	if from_pos.y > -14.5 and target_pos.y < -15.5:
		if mounted:
			# Mounted units always route via Main Gate
			if gate_breached:
				if absf(from_pos.x) > 3.2 and from_pos.y > -12.5:
					return Vector2(0.0, -10.5)
				return Vector2(0.0, -23.5)
			return Vector2(0.0, -13.2)

		# Infantry already climbing West or East outer ramp -> push straight to ramp top!
		if _is_on_outer_ramp(from_pos):
			var ramp_x: float = west_ramp_center_x if from_pos.x < 0.0 else east_ramp_center_x
			if is_on_rampart(target_pos) and (target_pos.x * ramp_x > 0.0) and from_pos.y < -12.0:
				return target_pos
			return Vector2(ramp_x, -17.5)

		# Target is directly at the gate passage
		if absf(target_pos.x) <= gate_half_width and target_pos.y >= -21.5:
			if gate_breached:
				if absf(from_pos.x) > 3.4 and from_pos.y > -12.5:
					return Vector2(0.0, -10.5)
				return target_pos
			return Vector2(0.0, -13.4)

		# Target is on the front ramparts -> MUST climb the ramp on that wing!
		if is_on_rampart(target_pos):
			var wing_ramp_x: float = west_ramp_center_x if target_pos.x < 0.0 else east_ramp_center_x
			if from_pos.y > -2.6 or absf(from_pos.x - wing_ramp_x) > 3.4:
				return Vector2(wing_ramp_x, -1.2)
			return Vector2(wing_ramp_x, -17.5)

		# Target is inside the courtyard -> choose best entry (breached gate or nearest outer ramp)
		var d_west: float = from_pos.distance_to(Vector2(west_ramp_center_x, -1.5)) + Vector2(west_ramp_center_x, -28.0).distance_to(target_pos)
		var d_east: float = from_pos.distance_to(Vector2(east_ramp_center_x, -1.5)) + Vector2(east_ramp_center_x, -28.0).distance_to(target_pos)
		var best_ramp_x: float = west_ramp_center_x if d_west <= d_east else east_ramp_center_x
		var best_ramp_cost: float = minf(d_west, d_east)

		if gate_breached:
			# Strong preference for flat open gate breach
			var gate_cost: float = from_pos.distance_to(Vector2(0.0, -12.0)) + Vector2(0.0, -23.0).distance_to(target_pos) - 14.0
			if gate_cost <= best_ramp_cost:
				if absf(from_pos.x) > 3.4 and from_pos.y > -12.0:
					return Vector2(0.0, -10.5)
				return Vector2(0.0, -23.5)

		if from_pos.y > -2.6 or absf(from_pos.x - best_ramp_x) > 3.4:
			return Vector2(best_ramp_x, -1.2)
		return Vector2(best_ramp_x, -17.5)

	# Case 2: Infantry currently on Rampart trying to reach Courtyard, South, or Opposite Rampart
	if not mounted and is_on_rampart(from_pos):
		var wing_x: float = west_ramp_center_x if from_pos.x < 0.0 else east_ramp_center_x
		var target_opposite_rampart: bool = is_on_rampart(target_pos) and (from_pos.x * target_pos.x < 0.0)
		if target_pos.y < -21.2 or target_opposite_rampart:
			# Descend inner courtyard stair
			if absf(from_pos.x - wing_x) > 3.0:
				return Vector2(wing_x, -19.5)
			return Vector2(wing_x, -29.2)
		if target_pos.y > -14.5:
			# Descend outer siege ramp
			if absf(from_pos.x - wing_x) > 3.0:
				return Vector2(wing_x, -16.2)
			return Vector2(wing_x, -1.2)

	# Case 3: Infantry currently on Inner Courtyard Stair
	if not mounted and _is_on_inner_stair(from_pos):
		var stair_x: float = west_ramp_center_x if from_pos.x < 0.0 else east_ramp_center_x
		if target_pos.y >= -21.0:
			return Vector2(stair_x, -18.0)
		if target_pos.y < -28.0 and absf(target_pos.x - stair_x) > 4.2:
			return Vector2(stair_x, -29.2)

	# Case 4: Unit currently inside Courtyard trying to reach Rampart or South of Wall
	if is_inside_courtyard(from_pos):
		if is_on_rampart(target_pos) and not mounted:
			var stair_x: float = west_ramp_center_x if target_pos.x < 0.0 else east_ramp_center_x
			if from_pos.y < -28.6 or absf(from_pos.x - stair_x) > 3.4:
				return Vector2(stair_x, -29.4)
			return Vector2(stair_x, -18.0)
		if target_pos.y > -14.5:
			if gate_breached:
				if absf(from_pos.x) > 3.4 and from_pos.y < -23.0:
					return Vector2(0.0, -24.5)
				return Vector2(0.0, -12.0)
			if mounted:
				return Vector2(0.0, -23.5)
			var near_stair_x: float = west_ramp_center_x if from_pos.x < 0.0 else east_ramp_center_x
			if from_pos.y < -28.6 or absf(from_pos.x - near_stair_x) > 3.4:
				return Vector2(near_stair_x, -29.4)
			return Vector2(near_stair_x, -18.0)

	# Case 5: In gate passage moving north or south
	if is_in_gate_passage(from_pos) and gate_breached:
		if target_pos.y < -22.0 and absf(target_pos.x) > 5.0 and from_pos.y > -21.5:
			return Vector2(0.0, -23.5)
		if target_pos.y > -13.5 and absf(target_pos.x) > 5.0 and from_pos.y < -14.5:
			return Vector2(0.0, -12.0)

	return target_pos


func get_height_override(x: float, z: float, base_h: float) -> float:
	## Smoothly embeds the raised castle plateau, glacis slope, elevated battlements (10.6m),
	## main gate causeway, and West/East assault ramps + inner stairs into TerrainHeightField.
	var ax: float = absf(x)

	# 1. Compute rocky fortress plateau + outer glacis skirt
	var dx_box: float = maxf(0.0, ax - side_wall_outer_x)
	var dz_box: float = 0.0
	if z > wall_front_z:
		dz_box = z - wall_front_z
	elif z < rear_wall_back_z:
		dz_box = rear_wall_back_z - z
	var box_dist: float = sqrt(dx_box * dx_box + dz_box * dz_box)

	var damped_base: float = clampf(base_h * 0.55, -2.5, 4.2)
	var t_glacis: float = clampf(box_dist / 24.0, 0.0, 1.0)
	t_glacis = t_glacis * t_glacis * (3.0 - 2.0 * t_glacis)
	var plateau_h: float = lerpf(courtyard_y, damped_base, t_glacis)

	# Gentle stone approach causeway leading up to the Main Gate
	if ax <= 7.5 and z > wall_front_z and z <= 4.0:
		var road_x_t: float = 1.0 - clampf((ax - 4.2) / 3.3, 0.0, 1.0)
		var road_z_t: float = 1.0 - clampf((z - wall_front_z) / 19.0, 0.0, 1.0)
		var road_blend: float = road_x_t * road_z_t * road_z_t
		plateau_h = lerpf(plateau_h, courtyard_y, road_blend)

	# 2. Main Gate Passage (flat stone road at courtyard_y through the front wall)
	if ax <= gate_passage_half_width and z >= wall_back_z and z <= wall_front_z:
		return courtyard_y

	# 3. Front Curtain Wall / Walkable Battlements (wall_top_y = 10.6m)
	if ax > gate_passage_half_width and ax <= side_wall_outer_x and z >= wall_back_z and z <= wall_front_z:
		return wall_top_y

	# 4. Side Curtain Walls & Rear Curtain Wall (10.6m stone perimeter)
	if ax >= side_wall_inner_x and ax <= side_wall_outer_x and z >= rear_wall_back_z and z <= wall_center_z:
		return wall_top_y
	if ax <= side_wall_outer_x and z >= rear_wall_back_z and z <= rear_wall_front_z:
		return wall_top_y

	# 5. West & East Outer Assault Ramps (z = -2.0 glacis -> z = -15.0 wall_top_y)
	if _is_in_ramp_x(x, 0.0) and z > wall_front_z and z <= ramp_outer_z:
		var t_ramp: float = clampf((ramp_outer_z - z) / (ramp_outer_z - wall_front_z), 0.0, 1.0)
		return lerpf(plateau_h, wall_top_y, t_ramp)

	# 6. West & East Inner Courtyard Stairs (z = -21.0 wall_top_y -> z = -28.0 courtyard_y)
	if _is_in_ramp_x(x, 0.0) and z >= ramp_inner_z and z < wall_back_z:
		var t_stair: float = clampf((z - ramp_inner_z) / (wall_back_z - ramp_inner_z), 0.0, 1.0)
		return lerpf(courtyard_y, wall_top_y, t_stair)

	# 7. Flat Stone Courtyard Interior
	if ax < side_wall_inner_x and z > rear_wall_front_z and z < wall_back_z:
		return courtyard_y

	return plateau_h


func _is_in_ramp_x(x: float, inset: float = 0.0) -> bool:
	var in_west: bool = x >= (west_ramp_x_min + inset) and x <= (west_ramp_x_max - inset)
	var in_east: bool = x >= (east_ramp_x_min + inset) and x <= (east_ramp_x_max - inset)
	return in_west or in_east


func _is_in_ramp_walkable_x(x: float) -> bool:
	return _is_in_ramp_x(x, 0.6)


func _is_on_outer_ramp(pos: Vector2) -> bool:
	return _is_in_ramp_x(pos.x, 0.0) and pos.y >= wall_front_z and pos.y <= ramp_outer_z


func _is_on_inner_stair(pos: Vector2) -> bool:
	return _is_in_ramp_x(pos.x, 0.0) and pos.y >= ramp_inner_z and pos.y <= wall_back_z


func _push_out_of_box(prev_pos: Vector2, p: Vector2, x_min: float, x_max: float, z_min: float, z_max: float) -> Vector2:
	if p.x <= x_min or p.x >= x_max or p.y <= z_min or p.y >= z_max:
		return p
	# Push out along the axis that prev_pos approached from (prevents corner-snagging)
	if prev_pos.y >= z_max:
		return Vector2(p.x, z_max)
	if prev_pos.y <= z_min:
		return Vector2(p.x, z_min)
	if prev_pos.x <= x_min:
		return Vector2(x_min, p.y)
	if prev_pos.x >= x_max:
		return Vector2(x_max, p.y)
	# Fallback: shortest exit edge
	var d_left: float = absf(p.x - x_min)
	var d_right: float = absf(x_max - p.x)
	var d_top: float = absf(p.y - z_min)
	var d_bot: float = absf(z_max - p.y)
	var m: float = minf(minf(d_left, d_right), minf(d_top, d_bot))
	if m == d_bot:
		return Vector2(p.x, z_max)
	elif m == d_top:
		return Vector2(p.x, z_min)
	elif m == d_left:
		return Vector2(x_min, p.y)
	return Vector2(x_max, p.y)
