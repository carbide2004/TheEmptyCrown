class_name FormationGizmoView
extends Node3D
## Total War-style 3D formation drag-preview gizmos, preserved group-move planner,
## and terrain-hugging Shift+RMB waypoint breadcrumb paths.

var _preview_dot_mesh: CylinderMesh
var _preview_dot_mat: StandardMaterial3D
var _preview_arrow_mesh: PrismMesh
var _preview_arrow_mat: StandardMaterial3D
var _waypoint_mat: StandardMaterial3D

var _preview_dots: Array[MeshInstance3D] = []
var _preview_arrows: Array[MeshInstance3D] = []
var _waypoint_dots: Array[MeshInstance3D] = []
var _initialized: bool = false


func _ready() -> void:
	ensure_initialized()


func ensure_initialized() -> void:
	if _initialized:
		return
	_initialized = true

	_preview_dot_mesh = CylinderMesh.new()
	_preview_dot_mesh.top_radius = 0.42
	_preview_dot_mesh.bottom_radius = 0.48
	_preview_dot_mesh.height = 0.14
	_preview_dot_mesh.radial_segments = 10
	_preview_dot_mat = StandardMaterial3D.new()
	_preview_dot_mat.albedo_color = Color(0.95, 0.82, 0.36, 0.88)
	_preview_dot_mat.emission_enabled = true
	_preview_dot_mat.emission = Color(0.95, 0.78, 0.25)
	_preview_dot_mat.emission_energy_multiplier = 1.25
	_preview_dot_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_preview_dot_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

	_preview_arrow_mesh = PrismMesh.new()
	_preview_arrow_mesh.size = Vector3(2.2, 2.4, 0.25)
	_preview_arrow_mat = StandardMaterial3D.new()
	_preview_arrow_mat.albedo_color = Color(1.0, 0.88, 0.42, 0.94)
	_preview_arrow_mat.emission_enabled = true
	_preview_arrow_mat.emission = Color(1.0, 0.80, 0.28)
	_preview_arrow_mat.emission_energy_multiplier = 1.5
	_preview_arrow_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_preview_arrow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

	_waypoint_mat = StandardMaterial3D.new()
	_waypoint_mat.albedo_color = Color(0.45, 0.88, 0.82, 0.88)
	_waypoint_mat.emission_enabled = true
	_waypoint_mat.emission = Color(0.36, 0.82, 0.76)
	_waypoint_mat.emission_energy_multiplier = 1.25
	_waypoint_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_waypoint_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED


func compute_preserved_group_move(
	world: BattleWorld,
	squads_sel: Array[SquadSim],
	dest_2d: Vector2,
	shift_held: bool
) -> Dictionary:
	## Preserves relative offsets between selected squads (soft-compressing overly scattered groups
	## and gently separating squads that have collapsed on top of each other).
	var n: int = squads_sel.size()
	var origins: Array[Vector2] = []
	var group_origin: Vector2 = Vector2.ZERO
	for sq in squads_sel:
		var orig: Vector2 = sq.get_last_planned_pos() if shift_held else sq.get_centroid()
		origins.append(orig)
		group_origin += orig
	group_origin /= float(maxi(1, n))

	var face: Vector2 = (dest_2d - group_origin).normalized()
	if face.length_squared() < 0.001:
		face = squads_sel[0].target_facing if n > 0 else Vector2(0.0, -1.0)
	var right_vec: Vector2 = Vector2(-face.y, face.x)

	if n == 1:
		var single_dests: Array[Vector2] = [dest_2d]
		return {"dests": single_dests, "facing": face}

	var max_rad: float = 0.0
	var rels: Array[Vector2] = []
	for orig in origins:
		var r: Vector2 = orig - group_origin
		rels.append(r)
		max_rad = maxf(max_rad, r.length())

	# Soft-compress only if squads are scattered very far apart so destinations stay near the clicked area
	var compress: float = 26.0 / max_rad if max_rad > 26.0 else 1.0
	var dests: Array[Vector2] = []
	for i in range(n):
		dests.append(dest_2d + rels[i] * compress)

	# Gentle anti-overlap pass so stacked squads (< 8.5m) don't pile onto the exact same spot
	var min_sep: float = 8.5
	for _pass in range(2):
		for i in range(n):
			for j in range(i + 1, n):
				var diff: Vector2 = dests[j] - dests[i]
				var dist: float = diff.length()
				if dist < min_sep:
					var push_dir: Vector2 = (diff / dist) if dist > 0.05 else right_vec
					if dist <= 0.05 and squads_sel[i].is_ranged() != squads_sel[j].is_ranged():
						# Keep melee ahead of ranged if both squads were completely overlapping
						push_dir = -face if squads_sel[j].is_ranged() else face
					var half_push: float = (min_sep - dist) * 0.5
					dests[i] -= push_dir * half_push
					dests[j] += push_dir * half_push

	for i in range(n):
		dests[i] = world.terrain.clamp_position(dests[i], 5.0)
	return {"dests": dests, "facing": face}


func compute_drag_plan(
	world: BattleWorld,
	active_selected: Array[SquadSim],
	start_ground: Vector2,
	current_ground: Vector2,
	shift_held: bool
) -> Array[Dictionary]:
	## Computes per-squad {squad, center, facing, columns, slots} from right-click drag A -> B.
	var plan: Array[Dictionary] = []
	if active_selected.is_empty():
		return plan

	var a: Vector2 = world.terrain.clamp_position(start_ground, 5.0)
	var b: Vector2 = world.terrain.clamp_position(current_ground, 5.0)
	var drag_vec: Vector2 = b - a
	var drag_len: float = drag_vec.length()
	if drag_len < 1.0:
		drag_vec = Vector2(1.0, 0.0)
		drag_len = 8.0

	var right_dir: Vector2 = drag_vec / drag_len
	var facing_dir: Vector2 = Vector2(right_dir.y, -right_dir.x).normalized()

	var n: int = active_selected.size()
	# Sort squads left-to-right along the drag line so units never cross paths unnecessarily
	var ordered: Array[SquadSim] = active_selected.duplicate()
	ordered.sort_custom(func(sa: SquadSim, sb: SquadSim) -> bool:
		var pa: Vector2 = sa.get_last_planned_pos() if shift_held else sa.get_centroid()
		var pb: Vector2 = sb.get_last_planned_pos() if shift_held else sb.get_centroid()
		return (pa - a).dot(right_dir) < (pb - a).dot(right_dir)
	)

	var gap_between_squads: float = 2.6
	var usable_len: float = maxf(float(n) * 3.0, drag_len - gap_between_squads * float(maxi(0, n - 1)))
	var seg_len: float = usable_len / float(n)

	for i in range(n):
		var sq: SquadSim = ordered[i]
		var alive_n: int = sq.get_alive_count()
		var sx: float = float(sq.formation_def.get("spacing_x", 1.65)) * (1.24 if sq.is_mounted() else 1.0)
		var desired_cols: int = clampi(int(round(seg_len / maxf(0.8, sx))) + 1, 2, maxi(2, alive_n))
		var t_center: float = (float(i) + 0.5) / float(n)
		var center: Vector2 = world.terrain.clamp_position(a.lerp(b, t_center), 5.0)
		var slots: Array[Vector2] = sq.compute_formation_slots(center, facing_dir, desired_cols, sq.formation_def, alive_n)
		plan.append({
			"squad": sq,
			"center": center,
			"facing": facing_dir,
			"columns": desired_cols,
			"slots": slots,
		})

	return plan


func update_drag_preview(
	world: BattleWorld,
	hud: BattleHUD,
	mouse_pos: Vector2,
	active_selected: Array[SquadSim],
	start_ground: Vector2,
	current_ground: Vector2,
	shift_held: bool
) -> void:
	ensure_initialized()
	var plan: Array[Dictionary] = compute_drag_plan(world, active_selected, start_ground, current_ground, shift_held)
	var dot_idx: int = 0
	var arrow_idx: int = 0

	for item in plan:
		var slots: Array[Vector2] = item["slots"] as Array[Vector2]
		var center: Vector2 = item["center"] as Vector2
		var facing: Vector2 = item["facing"] as Vector2

		for slot in slots:
			var clamped: Vector2 = world.terrain.clamp_position(slot, 2.5)
			var dot: MeshInstance3D = _get_or_create_preview_dot(dot_idx)
			dot.visible = true
			dot.position = Vector3(clamped.x, world.terrain.get_height(clamped.x, clamped.y) + 0.14, clamped.y)
			dot_idx += 1

		# Facing arrow hovering slightly ahead of squad center
		var arrow: MeshInstance3D = _get_or_create_preview_arrow(arrow_idx)
		arrow.visible = true
		var arrow_p: Vector2 = world.terrain.clamp_position(center + facing * 3.8, 3.0)
		arrow.position = Vector3(arrow_p.x, world.terrain.get_height(arrow_p.x, arrow_p.y) + 0.35, arrow_p.y)
		var yaw: float = atan2(facing.x, facing.y)
		arrow.rotation = Vector3(PI * 0.5, yaw, 0.0)
		arrow_idx += 1

	for i in range(dot_idx, _preview_dots.size()):
		_preview_dots[i].visible = false
	for j in range(arrow_idx, _preview_arrows.size()):
		_preview_arrows[j].visible = false

	# Update floating HUD elevation & terrain pill for the dragged formation midpoint
	if hud != null:
		if not plan.is_empty():
			var mid_xz: Vector2 = world.terrain.clamp_position(start_ground.lerp(current_ground, 0.5), 5.0)
			var mid_h: float = world.terrain.get_height(mid_xz.x, mid_xz.y)
			var tag_info: Dictionary = format_drag_terrain_info(world, mid_xz, mid_h)
			hud.set_drag_elevation_pill(true, mouse_pos, mid_h, String(tag_info["text"]), tag_info["color"] as Color)
		else:
			hud.set_drag_elevation_pill(false)


func format_drag_terrain_info(world: BattleWorld, pos_xz: Vector2, elev_m: float) -> Dictionary:
	if world.siege_layout != null and world.siege_layout.is_on_rampart(pos_xz):
		return {"text": "🏰 城墙之上", "color": Color(0.98, 0.84, 0.36)}
	if world.terrain.is_in_water(pos_xz.x, pos_xz.y):
		return {"text": "🌊 浅滩涉水", "color": Color(0.42, 0.78, 0.96)}

	var tag: String = ""
	var col: Color = Color(0.92, 0.88, 0.78)
	if world.terrain.is_in_forest(pos_xz.x, pos_xz.y):
		tag = "🌲 密林掩护"
		col = Color(0.55, 0.86, 0.50)
	elif elev_m >= 6.5:
		tag = "▲ 高地优势"
		col = Color(0.98, 0.84, 0.36)
	elif elev_m <= -0.5:
		tag = "▼ 河谷低地"
		col = Color(0.76, 0.78, 0.82)

	if world.terrain.is_in_snow(pos_xz.x, pos_xz.y):
		tag = (tag + " · ❄雪地") if not tag.is_empty() else "❄ 雪地减速"
		if col == Color(0.92, 0.88, 0.78):
			col = Color(0.74, 0.88, 0.98)
	elif world.terrain.is_in_desert(pos_xz.x, pos_xz.y):
		tag = (tag + " · ☀沙漠") if not tag.is_empty() else "☀ 沙漠热浪"
		if col == Color(0.92, 0.88, 0.78):
			col = Color(0.96, 0.80, 0.44)
	return {"text": tag, "color": col}


func sync_waypoint_paths(world: BattleWorld, selected_squad_ids: Array[int]) -> void:
	## Draws terrain-hugging route breadcrumbs & waypoint nodes for selected squads with active/queued waypoints.
	ensure_initialized()
	var dot_idx: int = 0
	for sq_id in selected_squad_ids:
		var sq: SquadSim = world.get_squad(sq_id)
		if sq == null or sq.team != 0 or sq.get_fighting_count() <= 0:
			continue
		if sq.order != SquadSim.Order.MOVE and sq.order_queue.is_empty():
			continue

		var pts: Array[Vector2] = [sq.get_centroid()]
		if sq.order == SquadSim.Order.MOVE:
			pts.append(sq.target_pos)
		elif (sq.order == SquadSim.Order.ATTACK_SQUAD or sq.order == SquadSim.Order.CHARGE) and sq.target_squad_id > 0:
			var tsq: SquadSim = world.get_squad(sq.target_squad_id)
			if tsq != null and tsq.get_alive_count() > 0:
				pts.append(tsq.get_centroid())

		for q_item in sq.order_queue:
			var q_type: String = String(q_item.get("type", ""))
			if q_type == "move":
				pts.append(q_item["pos"] as Vector2)
			elif q_type == "attack":
				var q_sq: SquadSim = world.get_squad(int(q_item.get("target_squad_id", -1)))
				if q_sq != null and q_sq.get_alive_count() > 0:
					pts.append(q_sq.get_centroid())

		if pts.size() < 2:
			continue

		for leg in range(pts.size() - 1):
			var a: Vector2 = pts[leg]
			var b: Vector2 = pts[leg + 1]
			var leg_len: float = a.distance_to(b)
			var steps: int = clampi(int(leg_len / 3.4), 1, 16)
			for s_i in range(1, steps + 1):
				var t: float = float(s_i) / float(steps)
				var p: Vector2 = a.lerp(b, t)
				var is_node: bool = (s_i == steps)
				var dot: MeshInstance3D = _get_or_create_waypoint_dot(dot_idx)
				dot.visible = true
				dot.position = Vector3(p.x, world.terrain.get_height(p.x, p.y) + 0.16, p.y)
				var sc: float = 1.55 if is_node else 0.52
				dot.scale = Vector3(sc, 1.0, sc)
				dot_idx += 1

	for i in range(dot_idx, _waypoint_dots.size()):
		_waypoint_dots[i].visible = false


func clear_preview(hud: BattleHUD = null) -> void:
	for d in _preview_dots:
		d.visible = false
	for a in _preview_arrows:
		a.visible = false
	if hud != null:
		hud.set_drag_elevation_pill(false)


func _get_or_create_waypoint_dot(idx: int) -> MeshInstance3D:
	while _waypoint_dots.size() <= idx:
		var m: MeshInstance3D = MeshInstance3D.new()
		m.mesh = _preview_dot_mesh
		m.material_override = _waypoint_mat
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(m)
		_waypoint_dots.append(m)
	return _waypoint_dots[idx]


func _get_or_create_preview_dot(idx: int) -> MeshInstance3D:
	while _preview_dots.size() <= idx:
		var m: MeshInstance3D = MeshInstance3D.new()
		m.mesh = _preview_dot_mesh
		m.material_override = _preview_dot_mat
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(m)
		_preview_dots.append(m)
	return _preview_dots[idx]


func _get_or_create_preview_arrow(idx: int) -> MeshInstance3D:
	while _preview_arrows.size() <= idx:
		var m: MeshInstance3D = MeshInstance3D.new()
		m.mesh = _preview_arrow_mesh
		m.material_override = _preview_arrow_mat
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(m)
		_preview_arrows.append(m)
	return _preview_arrows[idx]
