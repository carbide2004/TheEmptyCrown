class_name SiegeLayout
extends RefCounted
## Pure simulation geometry, collision, dynamic 4-Ladder assault routing,
## symmetric inner courtyard stairs, and Keep Flag capture objective for Calardia's Siege Mode.
## Zero dependencies on visual or UI nodes.

# Elevation profile
const SOUTH_APPROACH_MIN_Z: float = 2.0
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

# Sealed Fortified Main Gatehouse (x in [-5.0, 5.0], z in [-21.0, -15.0], permanently impassable)
var gate_half_width: float = 5.0
var gate_passage_half_width: float = 4.4
var gate_z: float = -15.5
var gate_pos: Vector2 = Vector2(0.0, -15.5)

# Symmetric Inner Courtyard Stone Stairs (West: x in [-24.5, -15.5], East: x in [15.5, 24.5], z in [-28.0, -21.0])
var west_ramp_x_min: float = -24.5
var west_ramp_x_max: float = -15.5
var west_ramp_center_x: float = -20.0
var east_ramp_x_min: float = 15.5
var east_ramp_x_max: float = 24.5
var east_ramp_center_x: float = 20.0
var ramp_inner_z: float = -28.0

# 4 Symmetric Assault Ladders along front curtain wall foot (z = -12.0)
var ladder_approach_outer_z: float = -10.5
var ladder_corridor_half_width: float = 2.2
var ladder_xs: Array[float] = [-23.0, -17.0, 17.0, 23.0]
var ladder_raised: Array[bool] = [false, false, false, false]
var ladders_raised_count: int = 0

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
	ladder_xs = [-23.0, -17.0, 17.0, 23.0]
	ladder_raised = [false, false, false, false]
	ladders_raised_count = 0

	capture_progress = 0.0
	capture_contested = false
	capture_attacker_count = 0
	capture_defender_count = 0


func create_default_engines() -> Array[SiegeEngineSim]:
	var engines: Array[SiegeEngineSim] = []
	var specs: Array[Array] = [
		[1, "西云梯·左", -23.0, 0],
		[2, "西云梯·右", -17.0, 1],
		[3, "东云梯·左", 17.0, 2],
		[4, "东云梯·右", 23.0, 3],
	]

	for sp in specs:
		var lad: SiegeEngineSim = SiegeEngineSim.new()
		lad.id = int(sp[0])
		lad.kind = SiegeEngineSim.Kind.LADDER
		lad.team = 0
		lad.name_zh = String(sp[1])
		var lx: float = float(sp[2])
		lad.start_pos = Vector2(lx, -12.0)
		lad.pos = lad.start_pos
		lad.dock_pos = lad.start_pos
		lad.facing = Vector2(0.0, -1.0)
		lad.max_hp = 600.0
		lad.hp = 600.0
		lad.radius = 2.2
		lad.raised_progress = 0.0
		lad.docked = false
		lad.ladder_slot_index = int(sp[3])
		engines.append(lad)

	return engines


func sync_engine_access(engines: Array[SiegeEngineSim]) -> void:
	## Synchronizes live Assault Ladder access corridors from engine states.
	ladder_raised = [false, false, false, false]
	var raised_cnt: int = 0

	for eng in engines:
		if not eng.alive or eng.kind != SiegeEngineSim.Kind.LADDER:
			continue
		if eng.is_ladder_raised():
			raised_cnt += 1
			if eng.ladder_slot_index >= 0 and eng.ladder_slot_index < ladder_raised.size():
				ladder_raised[eng.ladder_slot_index] = true

	ladders_raised_count = raised_cnt


func is_any_ladder_raised() -> bool:
	return ladders_raised_count > 0


func is_wing_ladder_raised(is_west: bool) -> bool:
	var start_idx: int = 0 if is_west else 2
	var end_idx: int = 2 if is_west else 4
	for i in range(start_idx, mini(end_idx, ladder_raised.size())):
		if ladder_raised[i]:
			return true
	return false


func is_on_rampart(pos: Vector2) -> bool:
	## True when standing on the elevated West or East front curtain wall deck.
	var ax: float = absf(pos.x)
	if ax < gate_half_width or ax > wall_half_width:
		return false
	return pos.y >= wall_back_z and pos.y <= wall_front_z


func is_climbing_ladder(pos: Vector2) -> bool:
	## True when climbing an actively raised Assault Ladder (|x - lx| <= 2.2, z in [-15.2, -10.5]).
	if not is_any_ladder_raised():
		return false
	if pos.y < -15.2 or pos.y > ladder_approach_outer_z:
		return false
	return _is_near_raised_ladder_x(pos.x, ladder_corridor_half_width)


func is_in_ramp_corridor(pos: Vector2) -> bool:
	## True on a raised Assault Ladder climb or West/East inner courtyard stairs.
	return is_climbing_ladder(pos) or _is_on_inner_stair(pos)


func is_inside_courtyard(pos: Vector2) -> bool:
	## True inside the walled castle courtyard (north of front wall, inside side/rear walls).
	return absf(pos.x) < 41.5 and pos.y < wall_back_z and pos.y > -47.0


func get_ladder_top_pos(lx: float) -> Vector2:
	## Battlement landing/push-back coordinate immediately behind a ladder's top lip.
	return Vector2(lx, wall_front_z - 1.0)


static func is_in_prop_exclusion(x: float, z: float, margin: float = 0.0) -> bool:
	## Single-source-of-truth clear zone around the fortress, glacis, and southern assault approach.
	return absf(x) < (49.0 + margin) and z > (-54.0 - margin) and z < (36.0 + margin * 1.5)


static func is_in_structure_footprint(x: float, z: float) -> bool:
	## Footprint of stone castle walls, courtyard paving, gate passage, and assault ramps/stairs.
	if absf(x) <= 47.0 and z >= -51.0 and z <= -14.0:
		return true
	if (x >= -25.5 and x <= -15.5) or (x >= 15.5 and x <= 25.5):
		if z >= -29.0 and z <= -1.0:
			return true
	if absf(x) <= 6.5 and z >= -16.0 and z <= 2.0:
		return true
	return false


func clamp_order_anchor(pos: Vector2, mounted: bool) -> Vector2:
	## Projects a tactical move anchor out of solid walls and the sealed gatehouse
	## into the nearest walkable zone (rampart, courtyard, or outer battlefield).
	var p: Vector2 = pos
	if mounted:
		return _resolve_mounted_movement(p, p)
	if is_on_rampart(p) or is_inside_courtyard(p) or _is_on_inner_stair(p) or is_climbing_ladder(p):
		return p
	# Sealed main gatehouse (x in [-5.0, 5.0], z in [-21.5, -14.8]): snap to front or courtyard side
	if absf(p.x) < gate_half_width and p.y > -21.5 and p.y < -14.8:
		return Vector2(p.x, -14.2 if p.y >= wall_center_z else -21.8)
	# Outer curtain wall wings or side/rear solid wall boxes
	p = _push_out_of_box(p, p, -46.2, -41.5, -50.2, -14.8)
	p = _push_out_of_box(p, p, 41.5, 46.2, -50.2, -14.8)
	p = _push_out_of_box(p, p, -46.2, 46.2, -50.2, -45.8)
	if absf(p.x) <= 46.2 and p.y > -21.5 and p.y < -14.8 and not is_on_rampart(p):
		p = _push_out_of_box(p, p, -46.2, 46.2, -21.5, -14.8)
	return p


func project_formation_slot(anchor: Vector2, slot: Vector2, mounted: bool) -> Vector2:
	## Zone-safe projection of a formation slot relative to a clamped order anchor.
	## Unlike single-step resolve_movement(), deep formations (e.g. wedge/column) can never
	## tunnel across the solid curtain wall into the courtyard or spill off a rampart deck.
	var p: Vector2 = slot
	if mounted:
		if is_inside_courtyard(anchor):
			p.x = clampf(p.x, -41.2, 41.2)
			p.y = clampf(p.y, -45.6, -21.2)
			p = _push_out_of_box(anchor, p, west_ramp_x_min - 0.2, west_ramp_x_max + 0.2, -27.2, -20.8)
			p = _push_out_of_box(anchor, p, east_ramp_x_min - 0.2, east_ramp_x_max + 0.2, -27.2, -20.8)
			return p
		return _push_out_of_box(anchor, p, -46.2, 46.2, -50.2, -14.8)

	if is_on_rampart(anchor):
		var is_west: bool = anchor.x < 0.0
		p.x = clampf(p.x, -43.2, -5.2) if is_west else clampf(p.x, 5.2, 43.2)
		p.y = clampf(p.y, -20.8, -15.2)
		return p

	if is_inside_courtyard(anchor):
		p.x = clampf(p.x, -41.4, 41.4)
		p.y = clampf(p.y, -45.8, -21.2)
		if p.y > -25.8 and p.y < -21.0:
			p = _push_out_of_box(anchor, p, west_ramp_x_min, west_ramp_x_max, -25.8, -20.8)
			p = _push_out_of_box(anchor, p, east_ramp_x_min, east_ramp_x_max, -25.8, -20.8)
		return p

	if _is_on_inner_stair(anchor):
		var is_west_s: bool = anchor.x < 0.0
		var s_min: float = west_ramp_x_min if is_west_s else east_ramp_x_min
		var s_max: float = west_ramp_x_max if is_west_s else east_ramp_x_max
		p.x = clampf(p.x, s_min + 0.4, s_max - 0.4)
		p.y = clampf(p.y, ramp_inner_z, wall_back_z)
		return p

	if is_climbing_ladder(anchor):
		var lx: float = _find_nearest_ladder_x(anchor.x, true)
		p.x = clampf(p.x, lx - (ladder_corridor_half_width - 0.1), lx + (ladder_corridor_half_width - 0.1))
		p.y = clampf(p.y, -15.2, ladder_approach_outer_z)
		return p

	# Outer battlefield: keep every slot strictly outside the entire castle perimeter box
	return _push_out_of_box(anchor, p, -46.2, 46.2, -50.2, -14.8)


func resolve_movement(prev_pos: Vector2, next_pos: Vector2, mounted: bool) -> Vector2:
	## Enforces solid stone curtain walls, sealed fortified main gatehouse,
	## raised Assault Ladder corridors, and symmetric West/East inner courtyard stairs.
	var p: Vector2 = next_pos

	if mounted:
		return _resolve_mounted_movement(prev_pos, p)

	var prev_on_rampart: bool = is_on_rampart(prev_pos)
	var prev_on_ladder: bool = is_climbing_ladder(prev_pos)
	var prev_on_inner_stair: bool = _is_on_inner_stair(prev_pos)
	var prev_in_courtyard: bool = is_inside_courtyard(prev_pos)

	# 1. Started on elevated Front Rampart (West or East wing)
	if prev_on_rampart:
		var is_west: bool = prev_pos.x < 0.0
		p.x = clampf(p.x, -43.2, -5.2) if is_west else clampf(p.x, 5.2, 43.2)
		var in_ladder_exit: bool = _is_near_raised_ladder_x(p.x, ladder_corridor_half_width)
		var r_min: float = west_ramp_x_min if is_west else east_ramp_x_min
		var r_max: float = west_ramp_x_max if is_west else east_ramp_x_max
		var in_inner_exit: bool = p.x >= (r_min + 0.4) and p.x <= (r_max - 0.4)
		if p.y > -15.2 and not in_ladder_exit:
			p.y = -15.2
		if p.y < -20.8 and not in_inner_exit:
			p.y = -20.8
		return p

	# 2. Started climbing an actively raised Assault Ladder (z in [-15.2, -10.5])
	if prev_on_ladder:
		if p.y < -10.8 and p.y > -15.2:
			var lx: float = _find_nearest_ladder_x(prev_pos.x, true)
			p.x = clampf(p.x, lx - (ladder_corridor_half_width - 0.1), lx + (ladder_corridor_half_width - 0.1))
		if p.y <= -15.0:
			p.x = clampf(p.x, -43.2, -5.2) if prev_pos.x < 0.0 else clampf(p.x, 5.2, 43.2)
		return p

	# 3. Started on West or East Inner Courtyard Stone Stair (z in [-28.0, -21.0])
	if prev_on_inner_stair:
		var is_west_s: bool = prev_pos.x < 0.0
		if p.y > -26.0 and p.y < -20.8:
			var s_min: float = west_ramp_x_min if is_west_s else east_ramp_x_min
			var s_max: float = west_ramp_x_max if is_west_s else east_ramp_x_max
			p.x = clampf(p.x, s_min + 0.4, s_max - 0.4)
		if p.y >= -21.0:
			p.x = clampf(p.x, -43.2, -5.2) if is_west_s else clampf(p.x, 5.2, 43.2)
		return p

	# 4. Started inside Courtyard
	if prev_in_courtyard:
		p.x = clampf(p.x, -41.4, 41.4)
		p.y = maxf(p.y, -45.8)

		# Prevent clipping sideways into elevated inner stair side walls (z in [-25.8, -21.0])
		if p.y > -25.8 and p.y < -21.0:
			p = _push_out_of_box(prev_pos, p, west_ramp_x_min, west_ramp_x_max, -25.8, -20.8)
			p = _push_out_of_box(prev_pos, p, east_ramp_x_min, east_ramp_x_max, -25.8, -20.8)

		# Front wall & sealed gatehouse are solid except inner stair bottom apron
		if p.y > -21.2:
			if _is_in_inner_stair_walkable_x(p.x) and prev_pos.y <= -25.0:
				pass
			else:
				p.y = -21.2
		return p

	# 5. Started on Outer Battlefield (South, Flanks, or North outside castle)
	# Block against solid Side & Rear curtain walls
	p = _push_out_of_box(prev_pos, p, -46.2, -41.5, -50.2, -14.8)
	p = _push_out_of_box(prev_pos, p, 41.5, 46.2, -50.2, -14.8)
	p = _push_out_of_box(prev_pos, p, -46.2, 46.2, -50.2, -45.8)

	# Block Front Curtain Wall & Sealed Gatehouse (z in [-21.5, -14.8]) except actively raised ladders!
	if absf(p.x) <= 46.2 and p.y < -14.8 and p.y > -21.5:
		if prev_pos.y >= -15.0 and _is_near_raised_ladder_x(p.x, ladder_corridor_half_width):
			pass
		else:
			p = _push_out_of_box(prev_pos, p, -46.2, 46.2, -21.5, -14.8)

	return p


func _resolve_mounted_movement(prev_pos: Vector2, p: Vector2) -> Vector2:
	# Mounted units cannot climb ladders or enter the sealed fortress
	p = _push_out_of_box(prev_pos, p, -46.2, -41.5, -50.2, -14.8)
	p = _push_out_of_box(prev_pos, p, 41.5, 46.2, -50.2, -14.8)
	p = _push_out_of_box(prev_pos, p, -46.2, 46.2, -50.2, -45.8)
	p = _push_out_of_box(prev_pos, p, -46.2, 46.2, -21.5, -14.8)
	p = _push_out_of_box(prev_pos, p, west_ramp_x_min - 0.2, west_ramp_x_max + 0.2, -27.2, -20.8)
	p = _push_out_of_box(prev_pos, p, east_ramp_x_min - 0.2, east_ramp_x_max + 0.2, -27.2, -20.8)
	if is_inside_courtyard(prev_pos):
		p.x = clampf(p.x, -41.2, 41.2)
		p.y = maxf(p.y, -45.6)
	return p


func get_assault_waypoint(from_pos: Vector2, target_pos: Vector2, mounted: bool) -> Vector2:
	## Smooth dynamic waypoint routing through the 4 Assault Ladders and symmetric Inner Courtyard Stairs.
	## Attackers targeting any enemy on the battlements or courtyard automatically route to the
	## nearest raised (or nearest raisable) ladder!

	# Case 1: Unit is south of wall (or climbing a ladder) trying to reach battlements or courtyard
	if (from_pos.y > -15.0 or is_climbing_ladder(from_pos)) and not is_on_rampart(from_pos) and target_pos.y < -15.2:
		if mounted:
			return Vector2(clampf(from_pos.x, -26.0, 26.0), -11.5)

		# Already climbing a raised ladder -> push cleanly onto battlements!
		if is_climbing_ladder(from_pos):
			var climb_lx: float = _find_nearest_ladder_x(from_pos.x, true)
			if is_on_rampart(target_pos) and (from_pos.x * target_pos.x > 0.0) and from_pos.y < -13.2:
				return target_pos
			return Vector2(climb_lx, -17.5)

		# Target is on West or East Front Rampart -> prefer nearest raised ladder on that wing, else nearest raisable ladder on that wing
		if is_on_rampart(target_pos):
			var target_west: bool = target_pos.x < 0.0
			var wing_filter: int = -1 if target_west else 1
			if is_wing_ladder_raised(target_west):
				var lx: float = _find_nearest_ladder_x(from_pos.x, true, wing_filter)
				if from_pos.y > -9.2 or absf(from_pos.x - lx) > 2.0:
					return Vector2(lx, -9.8)
				return Vector2(lx, -17.5)
			return Vector2(_find_nearest_ladder_x(from_pos.x, false, wing_filter), -11.4)

		# Target is inside Courtyard (or behind wall) -> route via best raised ladder, else nearest raisable ladder
		if is_any_ladder_raised():
			var best_lx: float = _best_raised_ladder_for_courtyard(from_pos, target_pos)
			if from_pos.y > -9.2 or absf(from_pos.x - best_lx) > 2.0:
				return Vector2(best_lx, -9.8)
			return Vector2(best_lx, -17.5)

		return Vector2(_find_nearest_ladder_x(from_pos.x, false), -11.4)

	# Case 2: Infantry currently on Rampart trying to reach Courtyard, South, or Opposite Rampart
	if not mounted and is_on_rampart(from_pos):
		var is_west: bool = from_pos.x < 0.0
		var wing_x: float = west_ramp_center_x if is_west else east_ramp_center_x
		var target_opposite_rampart: bool = is_on_rampart(target_pos) and (from_pos.x * target_pos.x < 0.0)
		if target_pos.y < -21.2 or target_opposite_rampart:
			if absf(from_pos.x - wing_x) > 2.8:
				return Vector2(wing_x, -19.5)
			return Vector2(wing_x, -29.2)
		if target_pos.y > -14.5:
			if is_wing_ladder_raised(is_west):
				var lx: float = _find_nearest_ladder_x(from_pos.x, true, -1 if is_west else 1)
				if absf(from_pos.x - lx) > 2.0:
					return Vector2(lx, -16.2)
				return Vector2(lx, -9.8)
			if is_wing_ladder_raised(not is_west):
				if absf(from_pos.x - wing_x) > 2.8:
					return Vector2(wing_x, -19.5)
				return Vector2(wing_x, -29.2)
			return Vector2(clampf(target_pos.x, -42.0, -5.5) if is_west else clampf(target_pos.x, 5.5, 42.0), -16.0)

	# Case 3: Infantry currently on Inner Courtyard Stone Stair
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
			if from_pos.y < -28.6 or absf(from_pos.x - stair_x) > 3.2:
				return Vector2(stair_x, -29.4)
			return Vector2(stair_x, -18.0)
		if target_pos.y > -14.5 and not mounted:
			var target_west: bool = from_pos.x < 0.0
			if is_wing_ladder_raised(true) and not is_wing_ladder_raised(false):
				target_west = true
			elif is_wing_ladder_raised(false) and not is_wing_ladder_raised(true):
				target_west = false
			var exit_stair_x: float = west_ramp_center_x if target_west else east_ramp_center_x
			if from_pos.y < -28.6 or absf(from_pos.x - exit_stair_x) > 3.2:
				return Vector2(exit_stair_x, -29.4)
			return Vector2(exit_stair_x, -18.0)

	return target_pos


func get_height_override(x: float, z: float, base_h: float) -> float:
	## Baked static castle plateau, glacis slope, elevated battlements (10.6m),
	## gate causeway, and symmetric West/East inner courtyard stone stairs.
	## Dynamic raised Assault Ladders are applied live in get_walkable_height_at()!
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

	# Gentle stone approach causeway leading up to the fortified Gatehouse
	if ax <= 7.5 and z > wall_front_z and z <= 4.0:
		var road_x_t: float = 1.0 - clampf((ax - 4.2) / 3.3, 0.0, 1.0)
		var road_z_t: float = 1.0 - clampf((z - wall_front_z) / 19.0, 0.0, 1.0)
		var road_blend: float = road_x_t * road_z_t * road_z_t
		plateau_h = lerpf(plateau_h, courtyard_y, road_blend)

	# 2. Fortified Gatehouse Floor (flat stone road at courtyard_y beneath archway)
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

	# 5. Symmetric West & East Inner Courtyard Stone Stairs (z = -21.0 wall_top_y -> z = -28.0 courtyard_y)
	if _is_in_inner_stair_x(x, 0.0) and z >= ramp_inner_z and z < wall_back_z:
		var t_stair: float = clampf((z - ramp_inner_z) / (wall_back_z - ramp_inner_z), 0.0, 1.0)
		return lerpf(courtyard_y, wall_top_y, t_stair)

	# 6. Flat Stone Courtyard Interior
	if ax < side_wall_inner_x and z > rear_wall_front_z and z < wall_back_z:
		return courtyard_y

	return plateau_h


func get_walkable_height_at(x: float, z: float, baked_h: float) -> float:
	## Dynamic live elevation override called by TerrainHeightField.get_height()
	## so each raised Assault Ladder smoothly interpolates ground elevation up to 10.6m battlements.
	if is_any_ladder_raised():
		if z >= -15.2 and z <= ladder_approach_outer_z and _is_near_raised_ladder_x(x, ladder_corridor_half_width):
			var t_ld: float = clampf((ladder_approach_outer_z - z) / (ladder_approach_outer_z - wall_front_z), 0.0, 1.0)
			return lerpf(baked_h, wall_top_y, t_ld)
	return baked_h


func _is_near_raised_ladder_x(x: float, half_w: float = 2.2) -> bool:
	for i in range(mini(ladder_xs.size(), ladder_raised.size())):
		if ladder_raised[i] and absf(x - ladder_xs[i]) <= half_w:
			return true
	return false


func _find_nearest_ladder_x(x: float, raised_only: bool = false, wing_filter: int = 0) -> float:
	## wing_filter: -1 = west (indices 0..1), 1 = east (indices 2..3), 0 = all ladders
	var start_idx: int = 2 if wing_filter > 0 else 0
	var end_idx: int = 2 if wing_filter < 0 else ladder_xs.size()
	var count: int = mini(end_idx, mini(ladder_xs.size(), ladder_raised.size()))
	var best_x: float = west_ramp_center_x if (wing_filter < 0 or (wing_filter == 0 and x < 0.0)) else east_ramp_center_x
	var best_d: float = INF
	for i in range(start_idx, count):
		if raised_only and not ladder_raised[i]:
			continue
		var d: float = absf(x - ladder_xs[i])
		if d < best_d:
			best_d = d
			best_x = ladder_xs[i]
	return best_x


func _best_raised_ladder_for_courtyard(from_pos: Vector2, target_pos: Vector2) -> float:
	var best_lx: float = _find_nearest_ladder_x(from_pos.x, true)
	var best_cost: float = INF
	for i in range(mini(ladder_xs.size(), ladder_raised.size())):
		if not ladder_raised[i]:
			continue
		var lx: float = ladder_xs[i]
		var stair_x: float = west_ramp_center_x if lx < 0.0 else east_ramp_center_x
		var cost: float = from_pos.distance_to(Vector2(lx, -10.0)) + Vector2(stair_x, -28.0).distance_to(target_pos)
		if cost < best_cost:
			best_cost = cost
			best_lx = lx
	return best_lx


func _is_in_inner_stair_x(x: float, inset: float = 0.0) -> bool:
	var in_west: bool = x >= (west_ramp_x_min + inset) and x <= (west_ramp_x_max - inset)
	var in_east: bool = x >= (east_ramp_x_min + inset) and x <= (east_ramp_x_max - inset)
	return in_west or in_east


func _is_in_inner_stair_walkable_x(x: float) -> bool:
	return _is_in_inner_stair_x(x, 0.5)


func _is_on_inner_stair(pos: Vector2) -> bool:
	return _is_in_inner_stair_x(pos.x, 0.0) and pos.y >= ramp_inner_z and pos.y <= wall_back_z


func _push_out_of_box(prev_pos: Vector2, p: Vector2, x_min: float, x_max: float, z_min: float, z_max: float) -> Vector2:
	if p.x <= x_min or p.x >= x_max or p.y <= z_min or p.y >= z_max:
		return p
	if prev_pos.y >= z_max:
		return Vector2(p.x, z_max)
	if prev_pos.y <= z_min:
		return Vector2(p.x, z_min)
	if prev_pos.x <= x_min:
		return Vector2(x_min, p.y)
	if prev_pos.x >= x_max:
		return Vector2(x_max, p.y)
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
