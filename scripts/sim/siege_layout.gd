class_name SiegeLayout
extends RefCounted
## Fortress geometry and live ladder access shared by battle simulation, AI and rendering.

const TEMPLATES_PATH: String = "res://data/battle_templates.json"
const STONE_STANDARD: String = "castle_stone_standard"
const TIMBER_STANDARD: String = "castle_timber_standard"
static var _templates: Dictionary = {}

var fort_material: String
var courtyard_y: float
var wall_top_y: float
var wall_front_z: float
var wall_back_z: float
var wall_center_z: float
var wall_half_width: float
var side_wall_inner_x: float
var side_wall_outer_x: float
var rear_wall_z: float
var rear_wall_front_z: float
var rear_wall_back_z: float
var gate_half_width: float
var gate_passage_half_width: float
var gate_pos: Vector2
var west_ramp_x_min: float
var west_ramp_x_max: float
var west_ramp_center_x: float
var east_ramp_x_min: float
var east_ramp_x_max: float
var east_ramp_center_x: float
var ramp_inner_z: float
var ladder_start_z: float
var ladder_approach_outer_z: float
var ladder_corridor_half_width: float
var ladder_hp: float
var ladder_xs: Array[float] = []
var ladder_names: Array[String] = []
var ladder_raised: Array[bool] = []
var ladders_raised_count: int = 0
var approach_min_z: float
var prop_exclusion: Rect2
var deploy: Dictionary
var props: Dictionary
var objectives: Array
var flag_pos: Vector2
var capture_radius: float
var capture_hold_seconds: float
var capture_decay_seconds: float
var capture_progress: float = 0.0
var capture_contested: bool = false
var capture_attacker_count: int = 0
var capture_defender_count: int = 0


static func for_params(params: BattleSceneParams) -> SiegeLayout:
	if _templates.is_empty():
		_templates = JSON.parse_string(FileAccess.get_file_as_string(TEMPLATES_PATH)) as Dictionary
	var fallback: String = TIMBER_STANDARD if params.siege_tier == 1 else STONE_STANDARD
	var data: Dictionary = _templates.get(params.battle_template_id, _templates[fallback]) as Dictionary
	if data.has("extends"):
		var parent: Dictionary = (_templates[String(data["extends"])] as Dictionary).duplicate()
		parent.merge(data, true)
		data = parent
	return from_template(data)


static func from_template(data: Dictionary) -> SiegeLayout:
	var layout: SiegeLayout = SiegeLayout.new()
	var walls: Dictionary = data["walls"] as Dictionary
	layout.wall_front_z = float(walls["front_z"])
	layout.wall_back_z = float(walls["back_z"])
	layout.wall_center_z = (layout.wall_front_z + layout.wall_back_z) * 0.5
	layout.wall_half_width = float(walls["half_width"])
	layout.wall_top_y = float(walls["top_y"])
	layout.courtyard_y = float(walls["courtyard_y"])
	layout.side_wall_inner_x = float(walls["side_inner_x"])
	layout.side_wall_outer_x = float(walls["side_outer_x"])
	layout.rear_wall_front_z = float(walls["rear_front_z"])
	layout.rear_wall_back_z = float(walls["rear_back_z"])
	layout.rear_wall_z = (layout.rear_wall_front_z + layout.rear_wall_back_z) * 0.5
	var gate: Dictionary = data["gate"] as Dictionary
	layout.gate_pos = Vector2(float(gate["x"]), float(gate["z"]))
	layout.gate_half_width = float(gate["half_width"])
	layout.gate_passage_half_width = float(gate["passage_half_width"])
	var stairs: Array = data["inner_stairs"] as Array
	layout.west_ramp_x_min = float(stairs[0]["x_min"])
	layout.west_ramp_x_max = float(stairs[0]["x_max"])
	layout.west_ramp_center_x = (layout.west_ramp_x_min + layout.west_ramp_x_max) * 0.5
	layout.east_ramp_x_min = float(stairs[1]["x_min"])
	layout.east_ramp_x_max = float(stairs[1]["x_max"])
	layout.east_ramp_center_x = (layout.east_ramp_x_min + layout.east_ramp_x_max) * 0.5
	layout.ramp_inner_z = float(data["stair_inner_z"])
	var access: Dictionary = data["ladder_access"] as Dictionary
	layout.ladder_start_z = float(access["start_z"])
	layout.ladder_approach_outer_z = float(access["approach_z"])
	layout.ladder_corridor_half_width = float(access["half_width"])
	layout.ladder_hp = float(access["hp"])
	for ladder: Dictionary in data["ladders"] as Array:
		layout.ladder_xs.append(float(ladder["x"]))
		layout.ladder_names.append(String(ladder["name_zh"]))
	layout.ladder_raised.resize(layout.ladder_xs.size())
	layout.ladder_raised.fill(false)
	var approach: Dictionary = data["approach"] as Dictionary
	var bounds: Array = approach["prop_exclusion"] as Array
	var origin: Vector2 = Vector2(float(bounds[0]), float(bounds[1]))
	layout.prop_exclusion = Rect2(origin, Vector2(float(bounds[2]), float(bounds[3])) - origin)
	layout.approach_min_z = float(approach["min_order_z"])
	layout.deploy = data["deploy"] as Dictionary
	layout.props = data["props"] as Dictionary
	layout.fort_material = String(data["fort_material"])
	layout.objectives = data["objectives"] as Array
	var objective: Dictionary = layout.objectives[0] as Dictionary
	var pos: Array = objective["pos"] as Array
	layout.flag_pos = Vector2(float(pos[0]), float(pos[1]))
	layout.capture_radius = float(objective["radius"])
	layout.capture_hold_seconds = float(objective["hold_seconds"])
	layout.capture_decay_seconds = float(objective["decay_seconds"])
	return layout


func get_deployment_slots(team: int, role: String) -> Array[Vector2]:
	var slots: Array[Vector2] = []
	for pos: Array in deploy["attacker" if team == 0 else "defender"][role] as Array:
		slots.append(Vector2(float(pos[0]), float(pos[1])))
	return slots


func create_default_engines() -> Array[SiegeEngineSim]:
	var engines: Array[SiegeEngineSim] = []
	for i in range(ladder_xs.size()):
		var lad: SiegeEngineSim = SiegeEngineSim.new()
		lad.id = i + 1
		lad.kind = SiegeEngineSim.Kind.LADDER
		lad.team = 0
		lad.name_zh = ladder_names[i]
		lad.start_pos = Vector2(ladder_xs[i], ladder_start_z)
		lad.pos = lad.start_pos
		lad.dock_pos = lad.start_pos
		lad.facing = Vector2(0.0, -1.0)
		lad.max_hp = ladder_hp
		lad.hp = ladder_hp
		lad.radius = ladder_corridor_half_width
		lad.ladder_slot_index = i
		engines.append(lad)
	return engines


func sync_engine_access(engines: Array[SiegeEngineSim]) -> void:
	## Synchronizes live Assault Ladder access corridors from engine states.
	ladder_raised.fill(false)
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
	return get_raised_ladder_index(is_west) >= 0


func get_raised_ladder_index(is_west: bool) -> int:
	for i in range(ladder_xs.size()):
		if ladder_raised[i] and (ladder_xs[i] < gate_pos.x) == is_west:
			return i
	return -1


func is_on_rampart(pos: Vector2) -> bool:
	## True when standing on the elevated West or East front curtain wall deck.
	var ax: float = absf(pos.x)
	if absf(pos.x - gate_pos.x) < gate_half_width or ax > wall_half_width:
		return false
	return pos.y >= wall_back_z and pos.y <= wall_front_z


func is_climbing_ladder(pos: Vector2) -> bool:
	## True when standing in the approach corridor of a raised ladder.
	if not is_any_ladder_raised():
		return false
	if pos.y < wall_front_z - 0.2 or pos.y > ladder_approach_outer_z:
		return false
	return _is_near_raised_ladder_x(pos.x, ladder_corridor_half_width)


func is_in_ramp_corridor(pos: Vector2) -> bool:
	## True on a raised Assault Ladder climb or West/East inner courtyard stairs.
	return is_climbing_ladder(pos) or _is_on_inner_stair(pos)


func is_inside_courtyard(pos: Vector2) -> bool:
	## True inside the walled castle courtyard (north of front wall, inside side/rear walls).
	return absf(pos.x) < side_wall_inner_x - 0.5 and pos.y < wall_back_z and pos.y > rear_wall_front_z - 1.0


func get_ladder_top_pos(lx: float) -> Vector2:
	## Battlement landing/push-back coordinate immediately behind a ladder's top lip.
	return Vector2(lx, wall_front_z - 1.0)


func is_in_prop_exclusion(x: float, z: float, margin: float = 0.0) -> bool:
	## Single-source-of-truth clear zone around the fortress, glacis, and southern assault approach.
	return (x > prop_exclusion.position.x - margin and x < prop_exclusion.end.x + margin
		and z > prop_exclusion.position.y - margin and z < prop_exclusion.end.y + margin * 1.5)


func is_in_structure_footprint(x: float, z: float) -> bool:
	## Footprint of stone castle walls, courtyard paving, gate passage, and assault ramps/stairs.
	if absf(x) <= side_wall_outer_x + 1.0 and z >= rear_wall_back_z - 1.0 and z <= wall_front_z + 1.0:
		return true
	if z >= ramp_inner_z - 1.0 and z <= approach_min_z - 3.0:
		if (x >= west_ramp_x_min - 1.0 and x <= west_ramp_x_max) or (x >= east_ramp_x_min and x <= east_ramp_x_max + 1.0):
			return true
	if absf(x - gate_pos.x) <= gate_half_width + 1.5 and z >= wall_front_z - 1.0 and z <= approach_min_z:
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
	# Snap gatehouse orders to the nearer walkable side.
	if absf(p.x - gate_pos.x) < gate_half_width and p.y > wall_back_z - 0.5 and p.y < wall_front_z + 0.2:
		return Vector2(p.x, wall_front_z + 0.8 if p.y >= wall_center_z else wall_back_z - 0.8)
	# Outer curtain wall wings or side/rear solid wall boxes
	p = _push_out_of_box(p, p, -side_wall_outer_x - 0.2, -side_wall_inner_x + 0.5, rear_wall_back_z - 0.2, wall_front_z + 0.2)
	p = _push_out_of_box(p, p, side_wall_inner_x - 0.5, side_wall_outer_x + 0.2, rear_wall_back_z - 0.2, wall_front_z + 0.2)
	p = _push_out_of_box(p, p, -side_wall_outer_x - 0.2, side_wall_outer_x + 0.2, rear_wall_back_z - 0.2, rear_wall_front_z + 0.2)
	if absf(p.x) <= side_wall_outer_x + 0.2 and p.y > wall_back_z - 0.5 and p.y < wall_front_z + 0.2 and not is_on_rampart(p):
		p = _push_out_of_box(p, p, -side_wall_outer_x - 0.2, side_wall_outer_x + 0.2, wall_back_z - 0.5, wall_front_z + 0.2)
	return p


func project_formation_slot(anchor: Vector2, slot: Vector2, mounted: bool) -> Vector2:
	## Zone-safe projection of a formation slot relative to a clamped order anchor.
	## Unlike single-step resolve_movement(), deep formations (e.g. wedge/column) can never
	## tunnel across the solid curtain wall into the courtyard or spill off a rampart deck.
	var p: Vector2 = slot
	if mounted:
		if is_inside_courtyard(anchor):
			p.x = clampf(p.x, -side_wall_inner_x + 0.8, side_wall_inner_x - 0.8)
			p.y = clampf(p.y, rear_wall_front_z + 0.4, wall_back_z - 0.2)
			p = _push_out_of_box(anchor, p, west_ramp_x_min - 0.2, west_ramp_x_max + 0.2, ramp_inner_z + 0.8, wall_back_z + 0.2)
			p = _push_out_of_box(anchor, p, east_ramp_x_min - 0.2, east_ramp_x_max + 0.2, ramp_inner_z + 0.8, wall_back_z + 0.2)
			return p
		return _push_out_of_box(anchor, p, -side_wall_outer_x - 0.2, side_wall_outer_x + 0.2, rear_wall_back_z - 0.2, wall_front_z + 0.2)

	if is_on_rampart(anchor):
		var is_west: bool = anchor.x < gate_pos.x
		p.x = clampf(p.x, -wall_half_width + 0.8, gate_pos.x - gate_half_width - 0.2) if is_west else clampf(p.x, gate_pos.x + gate_half_width + 0.2, wall_half_width - 0.8)
		p.y = clampf(p.y, wall_back_z + 0.2, wall_front_z - 0.2)
		return p

	if is_inside_courtyard(anchor):
		p.x = clampf(p.x, -side_wall_inner_x + 0.6, side_wall_inner_x - 0.6)
		p.y = clampf(p.y, rear_wall_front_z + 0.2, wall_back_z - 0.2)
		if p.y > ramp_inner_z + 2.2 and p.y < wall_back_z:
			p = _push_out_of_box(anchor, p, west_ramp_x_min, west_ramp_x_max, ramp_inner_z + 2.2, wall_back_z + 0.2)
			p = _push_out_of_box(anchor, p, east_ramp_x_min, east_ramp_x_max, ramp_inner_z + 2.2, wall_back_z + 0.2)
		return p

	if _is_on_inner_stair(anchor):
		var is_west_s: bool = anchor.x < gate_pos.x
		var s_min: float = west_ramp_x_min if is_west_s else east_ramp_x_min
		var s_max: float = west_ramp_x_max if is_west_s else east_ramp_x_max
		p.x = clampf(p.x, s_min + 0.4, s_max - 0.4)
		p.y = clampf(p.y, ramp_inner_z, wall_back_z)
		return p

	if is_climbing_ladder(anchor):
		var lx: float = _find_nearest_ladder_x(anchor.x, true)
		p.x = clampf(p.x, lx - (ladder_corridor_half_width - 0.1), lx + (ladder_corridor_half_width - 0.1))
		p.y = clampf(p.y, wall_front_z - 0.2, ladder_approach_outer_z)
		return p

	# Outer battlefield: keep every slot strictly outside the entire castle perimeter box
	return _push_out_of_box(anchor, p, -side_wall_outer_x - 0.2, side_wall_outer_x + 0.2, rear_wall_back_z - 0.2, wall_front_z + 0.2)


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
		var is_west: bool = prev_pos.x < gate_pos.x
		p.x = clampf(p.x, -wall_half_width + 0.8, gate_pos.x - gate_half_width - 0.2) if is_west else clampf(p.x, gate_pos.x + gate_half_width + 0.2, wall_half_width - 0.8)
		var in_ladder_exit: bool = _is_near_raised_ladder_x(p.x, ladder_corridor_half_width)
		var r_min: float = west_ramp_x_min if is_west else east_ramp_x_min
		var r_max: float = west_ramp_x_max if is_west else east_ramp_x_max
		var in_inner_exit: bool = p.x >= (r_min + 0.4) and p.x <= (r_max - 0.4)
		if p.y > wall_front_z - 0.2 and not in_ladder_exit:
			p.y = wall_front_z - 0.2
		if p.y < wall_back_z + 0.2 and not in_inner_exit:
			p.y = wall_back_z + 0.2
		return p

	# 2. Started climbing an actively raised ladder
	if prev_on_ladder:
		if p.y < ladder_approach_outer_z - 0.3 and p.y > wall_front_z - 0.2:
			var lx: float = _find_nearest_ladder_x(prev_pos.x, true)
			p.x = clampf(p.x, lx - (ladder_corridor_half_width - 0.1), lx + (ladder_corridor_half_width - 0.1))
		if p.y <= wall_front_z:
			p.x = clampf(p.x, -wall_half_width + 0.8, gate_pos.x - gate_half_width - 0.2) if prev_pos.x < gate_pos.x else clampf(p.x, gate_pos.x + gate_half_width + 0.2, wall_half_width - 0.8)
		return p

	# 3. Started on an inner courtyard stair
	if prev_on_inner_stair:
		var is_west_s: bool = prev_pos.x < gate_pos.x
		if p.y > ramp_inner_z + 2.0 and p.y < wall_back_z + 0.2:
			var s_min: float = west_ramp_x_min if is_west_s else east_ramp_x_min
			var s_max: float = west_ramp_x_max if is_west_s else east_ramp_x_max
			p.x = clampf(p.x, s_min + 0.4, s_max - 0.4)
		if p.y >= wall_back_z:
			p.x = clampf(p.x, -wall_half_width + 0.8, gate_pos.x - gate_half_width - 0.2) if is_west_s else clampf(p.x, gate_pos.x + gate_half_width + 0.2, wall_half_width - 0.8)
		return p

	# 4. Started inside Courtyard
	if prev_in_courtyard:
		p.x = clampf(p.x, -side_wall_inner_x + 0.6, side_wall_inner_x - 0.6)
		p.y = maxf(p.y, rear_wall_front_z + 0.2)

		# Prevent clipping sideways into the walls of the inner stairs.
		if p.y > ramp_inner_z + 2.2 and p.y < wall_back_z:
			p = _push_out_of_box(prev_pos, p, west_ramp_x_min, west_ramp_x_max, ramp_inner_z + 2.2, wall_back_z + 0.2)
			p = _push_out_of_box(prev_pos, p, east_ramp_x_min, east_ramp_x_max, ramp_inner_z + 2.2, wall_back_z + 0.2)

		# Front wall & sealed gatehouse are solid except inner stair bottom apron
		if p.y > wall_back_z - 0.2:
			if _is_in_inner_stair_walkable_x(p.x) and prev_pos.y <= ramp_inner_z + 3.0:
				pass
			else:
				p.y = wall_back_z - 0.2
		return p

	# 5. Started on Outer Battlefield (South, Flanks, or North outside castle)
	# Block against solid Side & Rear curtain walls
	p = _push_out_of_box(prev_pos, p, -side_wall_outer_x - 0.2, -side_wall_inner_x + 0.5, rear_wall_back_z - 0.2, wall_front_z + 0.2)
	p = _push_out_of_box(prev_pos, p, side_wall_inner_x - 0.5, side_wall_outer_x + 0.2, rear_wall_back_z - 0.2, wall_front_z + 0.2)
	p = _push_out_of_box(prev_pos, p, -side_wall_outer_x - 0.2, side_wall_outer_x + 0.2, rear_wall_back_z - 0.2, rear_wall_front_z + 0.2)

	# Block the front wall and sealed gatehouse except along raised ladders.
	if absf(p.x) <= side_wall_outer_x + 0.2 and p.y < wall_front_z + 0.2 and p.y > wall_back_z - 0.5:
		if prev_pos.y >= wall_front_z and _is_near_raised_ladder_x(p.x, ladder_corridor_half_width):
			pass
		else:
			p = _push_out_of_box(prev_pos, p, -side_wall_outer_x - 0.2, side_wall_outer_x + 0.2, wall_back_z - 0.5, wall_front_z + 0.2)

	return p


func _resolve_mounted_movement(prev_pos: Vector2, p: Vector2) -> Vector2:
	# Mounted units cannot climb ladders or enter the sealed fortress
	p = _push_out_of_box(prev_pos, p, -side_wall_outer_x - 0.2, -side_wall_inner_x + 0.5, rear_wall_back_z - 0.2, wall_front_z + 0.2)
	p = _push_out_of_box(prev_pos, p, side_wall_inner_x - 0.5, side_wall_outer_x + 0.2, rear_wall_back_z - 0.2, wall_front_z + 0.2)
	p = _push_out_of_box(prev_pos, p, -side_wall_outer_x - 0.2, side_wall_outer_x + 0.2, rear_wall_back_z - 0.2, rear_wall_front_z + 0.2)
	p = _push_out_of_box(prev_pos, p, -side_wall_outer_x - 0.2, side_wall_outer_x + 0.2, wall_back_z - 0.5, wall_front_z + 0.2)
	p = _push_out_of_box(prev_pos, p, west_ramp_x_min - 0.2, west_ramp_x_max + 0.2, ramp_inner_z + 0.8, wall_back_z + 0.2)
	p = _push_out_of_box(prev_pos, p, east_ramp_x_min - 0.2, east_ramp_x_max + 0.2, ramp_inner_z + 0.8, wall_back_z + 0.2)
	if is_inside_courtyard(prev_pos):
		p.x = clampf(p.x, -side_wall_inner_x + 0.8, side_wall_inner_x - 0.8)
		p.y = maxf(p.y, rear_wall_front_z + 0.4)
	return p


func get_assault_waypoint(from_pos: Vector2, target_pos: Vector2, mounted: bool) -> Vector2:
	## Routes around the curtain wall via live ladders and courtyard stairs.
	## Attackers targeting any enemy on the battlements or courtyard automatically route to the
	## nearest raised (or nearest raisable) ladder!

	# Case 1: Unit is south of wall (or climbing a ladder) trying to reach battlements or courtyard
	if (from_pos.y > wall_front_z or is_climbing_ladder(from_pos)) and not is_on_rampart(from_pos) and target_pos.y < wall_front_z - 0.2:
		if mounted:
			return Vector2(clampf(from_pos.x, ramp_inner_z + 2.0, 26.0), ladder_start_z + 0.5)

		# Already climbing a raised ladder -> push cleanly onto battlements!
		if is_climbing_ladder(from_pos):
			var climb_lx: float = _find_nearest_ladder_x(from_pos.x, true)
			if is_on_rampart(target_pos) and ((from_pos.x - gate_pos.x) * (target_pos.x - gate_pos.x) > 0.0) and from_pos.y < wall_front_z + 1.8:
				return target_pos
			return Vector2(climb_lx, wall_center_z + 0.5)

		# Target is on West or East Front Rampart -> prefer nearest raised ladder on that wing, else nearest raisable ladder on that wing
		if is_on_rampart(target_pos):
			var target_west: bool = target_pos.x < gate_pos.x
			var wing_filter: int = -1 if target_west else 1
			if is_wing_ladder_raised(target_west):
				var lx: float = _find_nearest_ladder_x(from_pos.x, true, wing_filter)
				if from_pos.y > ladder_approach_outer_z + 1.3 or absf(from_pos.x - lx) > 2.0:
					return Vector2(lx, ladder_approach_outer_z + 0.7)
				return Vector2(lx, wall_center_z + 0.5)
			return Vector2(_find_nearest_ladder_x(from_pos.x, false, wing_filter), ladder_start_z + 0.6)

		# Target is inside Courtyard (or behind wall) -> route via best raised ladder, else nearest raisable ladder
		if is_any_ladder_raised():
			var best_lx: float = _best_raised_ladder_for_courtyard(from_pos, target_pos)
			if from_pos.y > ladder_approach_outer_z + 1.3 or absf(from_pos.x - best_lx) > 2.0:
				return Vector2(best_lx, ladder_approach_outer_z + 0.7)
			return Vector2(best_lx, wall_center_z + 0.5)

		return Vector2(_find_nearest_ladder_x(from_pos.x, false), ladder_start_z + 0.6)

	# Case 2: Infantry currently on Rampart trying to reach Courtyard, South, or Opposite Rampart
	if not mounted and is_on_rampart(from_pos):
		var is_west: bool = from_pos.x < gate_pos.x
		var wing_x: float = west_ramp_center_x if is_west else east_ramp_center_x
		var target_opposite_rampart: bool = is_on_rampart(target_pos) and ((from_pos.x - gate_pos.x) * (target_pos.x - gate_pos.x) < 0.0)
		if target_pos.y < wall_back_z - 0.2 or target_opposite_rampart:
			if absf(from_pos.x - wing_x) > 2.8:
				return Vector2(wing_x, wall_center_z - 1.5)
			return Vector2(wing_x, ramp_inner_z - 1.2)
		if target_pos.y > wall_front_z + 0.5:
			if is_wing_ladder_raised(is_west):
				var lx: float = _find_nearest_ladder_x(from_pos.x, true, -1 if is_west else 1)
				if absf(from_pos.x - lx) > 2.0:
					return Vector2(lx, wall_front_z - 1.2)
				return Vector2(lx, ladder_approach_outer_z + 0.7)
			if is_wing_ladder_raised(not is_west):
				if absf(from_pos.x - wing_x) > 2.8:
					return Vector2(wing_x, wall_center_z - 1.5)
				return Vector2(wing_x, ramp_inner_z - 1.2)
			return Vector2(clampf(target_pos.x, -side_wall_inner_x, gate_pos.x - gate_half_width - 0.5) if is_west else clampf(target_pos.x, gate_pos.x + gate_half_width + 0.5, side_wall_inner_x), wall_front_z - 1.0)

	# Case 3: Infantry currently on Inner Courtyard Stone Stair
	if not mounted and _is_on_inner_stair(from_pos):
		var stair_x: float = west_ramp_center_x if from_pos.x < gate_pos.x else east_ramp_center_x
		if target_pos.y >= wall_back_z:
			return Vector2(stair_x, wall_center_z)
		if target_pos.y < ramp_inner_z and absf(target_pos.x - stair_x) > 4.2:
			return Vector2(stair_x, ramp_inner_z - 1.2)

	# Case 4: Unit currently inside Courtyard trying to reach Rampart or South of Wall
	if is_inside_courtyard(from_pos):
		if is_on_rampart(target_pos) and not mounted:
			var stair_x: float = west_ramp_center_x if target_pos.x < gate_pos.x else east_ramp_center_x
			if from_pos.y < ramp_inner_z - 0.6 or absf(from_pos.x - stair_x) > 3.2:
				return Vector2(stair_x, ramp_inner_z - 1.4)
			return Vector2(stair_x, wall_center_z)
		if target_pos.y > wall_front_z + 0.5 and not mounted:
			var target_west: bool = from_pos.x < gate_pos.x
			if is_wing_ladder_raised(true) and not is_wing_ladder_raised(false):
				target_west = true
			elif is_wing_ladder_raised(false) and not is_wing_ladder_raised(true):
				target_west = false
			var exit_stair_x: float = west_ramp_center_x if target_west else east_ramp_center_x
			if from_pos.y < ramp_inner_z - 0.6 or absf(from_pos.x - exit_stair_x) > 3.2:
				return Vector2(exit_stair_x, ramp_inner_z - 1.4)
			return Vector2(exit_stair_x, wall_center_z)

	return target_pos


func get_height_override(x: float, z: float, base_h: float) -> float:
	## Baked static castle plateau, glacis slope, elevated battlements (10.6m),
	## gate causeway, and symmetric West/East inner courtyard stone stairs.
	## Dynamic raised Assault Ladders are applied live in get_walkable_height_at()!
	var ax: float = absf(x)
	var gate_dx: float = absf(x - gate_pos.x)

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
	if gate_dx <= gate_half_width + 2.5 and z > wall_front_z and z <= approach_min_z + 2.0:
		var road_x_t: float = 1.0 - clampf((gate_dx - (gate_passage_half_width - 0.2)) / 3.3, 0.0, 1.0)
		var road_z_t: float = 1.0 - clampf((z - wall_front_z) / 19.0, 0.0, 1.0)
		var road_blend: float = road_x_t * road_z_t * road_z_t
		plateau_h = lerpf(plateau_h, courtyard_y, road_blend)

	# 2. Fortified Gatehouse Floor (flat stone road at courtyard_y beneath archway)
	if gate_dx <= gate_passage_half_width and z >= wall_back_z and z <= wall_front_z:
		return courtyard_y

	# 3. Front Curtain Wall / Walkable Battlements (wall_top_y = 10.6m)
	if gate_dx > gate_passage_half_width and ax <= side_wall_outer_x and z >= wall_back_z and z <= wall_front_z:
		return wall_top_y

	# 4. Side Curtain Walls & Rear Curtain Wall (10.6m stone perimeter)
	if ax >= side_wall_inner_x and ax <= side_wall_outer_x and z >= rear_wall_back_z and z <= wall_center_z:
		return wall_top_y
	if ax <= side_wall_outer_x and z >= rear_wall_back_z and z <= rear_wall_front_z:
		return wall_top_y

	# 5. Inner courtyard stairs blend uphill to the rampart.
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
		if z >= wall_front_z - 0.2 and z <= ladder_approach_outer_z and _is_near_raised_ladder_x(x, ladder_corridor_half_width):
			var t_ld: float = clampf((ladder_approach_outer_z - z) / (ladder_approach_outer_z - wall_front_z), 0.0, 1.0)
			return lerpf(baked_h, wall_top_y, t_ld)
	return baked_h


func _is_near_raised_ladder_x(x: float, half_w: float) -> bool:
	for i in range(ladder_xs.size()):
		if ladder_raised[i] and absf(x - ladder_xs[i]) <= half_w:
			return true
	return false


func _find_nearest_ladder_x(x: float, raised_only: bool = false, wing_filter: int = 0) -> float:
	var best_x: float = x
	var best_d: float = INF
	for i in range(ladder_xs.size()):
		var lx: float = ladder_xs[i]
		if raised_only and not ladder_raised[i]:
			continue
		if wing_filter != 0 and (lx < gate_pos.x) != (wing_filter < 0):
			continue
		var d: float = absf(x - lx)
		if d < best_d:
			best_d = d
			best_x = lx
	if best_d == INF and wing_filter != 0:
		return _find_nearest_ladder_x(x, raised_only)
	return best_x


func _best_raised_ladder_for_courtyard(from_pos: Vector2, target_pos: Vector2) -> float:
	var best_lx: float = _find_nearest_ladder_x(from_pos.x, true)
	var best_cost: float = INF
	for i in range(ladder_xs.size()):
		if not ladder_raised[i]:
			continue
		var lx: float = ladder_xs[i]
		var stair_x: float = west_ramp_center_x if lx < gate_pos.x else east_ramp_center_x
		var cost: float = from_pos.distance_to(Vector2(lx, ladder_approach_outer_z + 0.5)) + Vector2(stair_x, ramp_inner_z).distance_to(target_pos)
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
